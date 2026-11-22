/*
 * Lakeport Storage Plugin — Linux Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: `dlopen("libsecret-1.so.0")` (freedesktop Secret Service D-Bus API).
 *    Honestly probes for both `libsecret-1` and a live D-Bus session Secret Service;
 *    returns `available: false, securityLevel: "unavailable"` in headless environments
 *    without a keyring daemon (never silently falls back to plaintext files).
 * 2. Embedded SQLite: `dlopen("libsqlite3.so.0")` (fallback `libsqlite3.so`) executed on
 *    a dedicated worker thread (`GThread` + `GAsyncQueue`) with parameterized queries,
 *    WAL mode, atomic transactions, and `PRAGMA user_version` migrations.
 */
#include "lakeport_plugin.h"
#include <dlfcn.h>
#include <glib.h>
#include <gio/gio.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---------------- Dynamic libsqlite3 ABI ---------------- */
typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef void (*sqlite3_destructor_type)(void *);
#define LP_SQLITE_OK 0
#define LP_SQLITE_ROW 100
#define LP_SQLITE_DONE 101
#define LP_SQLITE_INTEGER 1
#define LP_SQLITE_FLOAT 2
#define LP_SQLITE_TEXT 3
#define LP_SQLITE_BLOB 4
#define LP_SQLITE_NULL 5
#define LP_SQLITE_OPEN_READONLY 0x00000001
#define LP_SQLITE_OPEN_READWRITE 0x00000002
#define LP_SQLITE_OPEN_CREATE 0x00000004
#define LP_SQLITE_OPEN_FULLMUTEX 0x00010000
#define LP_SQLITE_TRANSIENT ((sqlite3_destructor_type)-1)

typedef struct {
    void *lib;
    const char *(*libversion)(void);
    int (*open_v2)(const char *, sqlite3 **, int, const char *);
    int (*close_v2)(sqlite3 *);
    int (*busy_timeout)(sqlite3 *, int);
    int (*exec)(sqlite3 *, const char *, int (*)(void *, int, char **, char **), void *, char **);
    const char *(*errmsg)(sqlite3 *);
    int (*prepare_v2)(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
    int (*step)(sqlite3_stmt *);
    int (*finalize)(sqlite3_stmt *);
    int (*bind_null)(sqlite3_stmt *, int);
    int (*bind_int64)(sqlite3_stmt *, int, int64_t);
    int (*bind_double)(sqlite3_stmt *, int, double);
    int (*bind_text)(sqlite3_stmt *, int, const char *, int, sqlite3_destructor_type);
    int (*bind_blob)(sqlite3_stmt *, int, const void *, int, sqlite3_destructor_type);
    int (*column_count)(sqlite3_stmt *);
    const char *(*column_name)(sqlite3_stmt *, int);
    int (*column_type)(sqlite3_stmt *, int);
    int64_t (*column_int64)(sqlite3_stmt *, int);
    double (*column_double)(sqlite3_stmt *, int);
    const unsigned char *(*column_text)(sqlite3_stmt *, int);
    const void *(*column_blob)(sqlite3_stmt *, int);
    int (*column_bytes)(sqlite3_stmt *, int);
    int (*changes)(sqlite3 *);
    int64_t (*last_insert_rowid)(sqlite3 *);
    gboolean available;
} SqliteApi;

/* ---------------- Dynamic libsecret ABI ---------------- */
typedef struct {
    const char *name;
    int flags;
    struct { const char *name; int type; } attributes[32];
    int reserved;
    void *reserved1;
    void *reserved2;
    void *reserved3;
    void *reserved4;
    void *reserved5;
    void *reserved6;
    void *reserved7;
} LpSecretSchema;

typedef struct {
    void *lib;
    gboolean (*password_store_sync)(const LpSecretSchema *, const char *, const char *, const char *, GCancellable *, GError **, ...);
    char *(*password_lookup_sync)(const LpSecretSchema *, GCancellable *, GError **, ...);
    gboolean (*password_clear_sync)(const LpSecretSchema *, GCancellable *, GError **, ...);
    void (*password_free)(char *);
    gboolean lib_loaded;
} SecretApi;

static const LpSecretSchema kSecretSchema = {
    "dev.lakeport.storage.kv",
    0,
    { { "namespace", 0 }, { "key", 0 }, { NULL, 0 } },
    0, NULL, NULL, NULL, NULL, NULL, NULL, NULL
};

static SqliteApi g_sql;
static SecretApi g_sec;
static gsize g_init_once;
static GAsyncQueue *g_sql_queue;
static GHashTable *g_dbs; /* handleId -> sqlite3* */
static guint64 g_db_seq;

/* ---------------- Minimal Strict JSON Parser/Serializer ---------------- */
typedef enum { J_NULL, J_BOOL, J_NUM, J_STR, J_ARR, J_OBJ } JKind;
typedef struct JVal JVal;
struct JVal {
    JKind kind;
    gboolean b;
    double num;
    int64_t i64;
    gboolean is_int;
    char *str;
    GPtrArray *arr;
    GHashTable *obj;
};

static void jval_free(gpointer p) {
    JVal *v = (JVal *)p;
    if (!v) return;
    g_free(v->str);
    if (v->arr) g_ptr_array_unref(v->arr);
    if (v->obj) g_hash_table_destroy(v->obj);
    g_free(v);
}

static void skip_ws(const char **p) {
    while (**p == ' ' || **p == '\t' || **p == '\r' || **p == '\n') (*p)++;
}

static char *parse_jstr(const char **p) {
    if (**p != '"') return NULL;
    (*p)++;
    GString *s = g_string_new(NULL);
    while (**p && **p != '"') {
        if (**p == '\\') {
            (*p)++;
            char c = **p;
            if (!c) { g_string_free(s, TRUE); return NULL; }
            if (c == '"' || c == '\\' || c == '/') g_string_append_c(s, c);
            else if (c == 'b') g_string_append_c(s, '\b');
            else if (c == 'f') g_string_append_c(s, '\f');
            else if (c == 'n') g_string_append_c(s, '\n');
            else if (c == 'r') g_string_append_c(s, '\r');
            else if (c == 't') g_string_append_c(s, '\t');
            else if (c == 'u') {
                char hex[5] = {0};
                for (int i = 0; i < 4; i++) {
                    (*p)++;
                    if (!g_ascii_isxdigit(**p)) { g_string_free(s, TRUE); return NULL; }
                    hex[i] = **p;
                }
                gunichar u = (gunichar)strtoul(hex, NULL, 16);
                g_string_append_unichar(s, u);
            } else { g_string_free(s, TRUE); return NULL; }
            (*p)++;
        } else {
            g_string_append_c(s, **p);
            (*p)++;
        }
    }
    if (**p != '"') { g_string_free(s, TRUE); return NULL; }
    (*p)++;
    return g_string_free(s, FALSE);
}

static JVal *parse_jval(const char **p, int depth);

static JVal *parse_jval(const char **p, int depth) {
    if (depth > 32) return NULL;
    skip_ws(p);
    if (!**p) return NULL;
    if (**p == '"') {
        char *s = parse_jstr(p);
        if (!s) return NULL;
        JVal *v = g_new0(JVal, 1);
        v->kind = J_STR; v->str = s;
        return v;
    }
    if (**p == '{') {
        (*p)++;
        JVal *v = g_new0(JVal, 1);
        v->kind = J_OBJ;
        v->obj = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, jval_free);
        skip_ws(p);
        if (**p == '}') { (*p)++; return v; }
        while (**p) {
            skip_ws(p);
            char *k = parse_jstr(p);
            if (!k) { jval_free(v); return NULL; }
            skip_ws(p);
            if (**p != ':') { g_free(k); jval_free(v); return NULL; }
            (*p)++;
            JVal *val = parse_jval(p, depth + 1);
            if (!val) { g_free(k); jval_free(v); return NULL; }
            g_hash_table_replace(v->obj, k, val);
            skip_ws(p);
            if (**p == ',') { (*p)++; continue; }
            if (**p == '}') { (*p)++; return v; }
            jval_free(v); return NULL;
        }
        jval_free(v); return NULL;
    }
    if (**p == '[') {
        (*p)++;
        JVal *v = g_new0(JVal, 1);
        v->kind = J_ARR;
        v->arr = g_ptr_array_new_with_free_func(jval_free);
        skip_ws(p);
        if (**p == ']') { (*p)++; return v; }
        while (**p) {
            JVal *elem = parse_jval(p, depth + 1);
            if (!elem) { jval_free(v); return NULL; }
            g_ptr_array_add(v->arr, elem);
            skip_ws(p);
            if (**p == ',') { (*p)++; continue; }
            if (**p == ']') { (*p)++; return v; }
            jval_free(v); return NULL;
        }
        jval_free(v); return NULL;
    }
    if (!strncmp(*p, "true", 4)) { *p += 4; JVal *v = g_new0(JVal, 1); v->kind = J_BOOL; v->b = TRUE; return v; }
    if (!strncmp(*p, "false", 5)) { *p += 5; JVal *v = g_new0(JVal, 1); v->kind = J_BOOL; v->b = FALSE; return v; }
    if (!strncmp(*p, "null", 4)) { *p += 4; JVal *v = g_new0(JVal, 1); v->kind = J_NULL; return v; }
    if (**p == '-' || g_ascii_isdigit(**p)) {
        const char *start = *p;
        char *end = NULL;
        double d = g_ascii_strtod(start, &end);
        if (end == start) return NULL;
        JVal *v = g_new0(JVal, 1);
        v->kind = J_NUM; v->num = d;
        gboolean has_dot = FALSE;
        for (const char *c = start; c < end; c++) if (*c == '.' || *c == 'e' || *c == 'E') has_dot = TRUE;
        v->is_int = !has_dot;
        v->i64 = v->is_int ? g_ascii_strtoll(start, NULL, 10) : (int64_t)d;
        *p = end;
        return v;
    }
    return NULL;
}

static JVal *jparse(const char *raw) {
    if (!raw) return NULL;
    const char *p = raw;
    JVal *v = parse_jval(&p, 0);
    if (!v) return NULL;
    skip_ws(&p);
    if (*p != '\0') { jval_free(v); return NULL; }
    return v;
}

static JVal *jget(JVal *obj, const char *k) {
    if (!obj || obj->kind != J_OBJ) return NULL;
    return g_hash_table_lookup(obj->obj, k);
}

static const char *jstr(JVal *obj, const char *k) {
    JVal *v = jget(obj, k);
    return (v && v->kind == J_STR) ? v->str : NULL;
}

static void jappend_escaped(GString *out, const char *s) {
    g_string_append_c(out, '"');
    if (s) {
        for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
            if (*p == '"') g_string_append(out, "\\\"");
            else if (*p == '\\') g_string_append(out, "\\\\");
            else if (*p == '\n') g_string_append(out, "\\n");
            else if (*p == '\r') g_string_append(out, "\\r");
            else if (*p == '\t') g_string_append(out, "\\t");
            else if (*p < 32) g_string_append_printf(out, "\\u%04x", *p);
            else g_string_append_c(out, (char)*p);
        }
    }
    g_string_append_c(out, '"');
}

static gboolean valid_ident(const char *s) {
    if (!s || !*s) return FALSE;
    size_t n = strlen(s);
    if (n > 64 || strstr(s, "..")) return FALSE;
    for (size_t i = 0; i < n; i++) {
        char c = s[i];
        if (!g_ascii_isalnum(c) && c != '.' && c != '_' && c != '-') return FALSE;
    }
    return TRUE;
}

static gboolean valid_db_name(const char *s) {
    return s && (!strcmp(s, ":memory:") || valid_ident(s));
}

static gboolean secret_service_reachable(void) {
    if (!g_sec.lib_loaded) return FALSE;
    GError *err = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &err);
    if (!bus) { g_clear_error(&err); return FALSE; }
    GVariant *res = g_dbus_connection_call_sync(
        bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        "NameHasOwner", g_variant_new("(s)", "org.freedesktop.secrets"),
        G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 1000, NULL, &err);
    gboolean has = FALSE;
    if (res) {
        g_variant_get(res, "(b)", &has);
        g_variant_unref(res);
    }
    g_clear_error(&err);
    g_object_unref(bus);
    return has;
}

/* ---------------- SQLite Worker Thread ---------------- */
typedef struct {
    uint64_t call_id;
    char *method;
    char *payload;
} SqlTask;

static gboolean bind_params(sqlite3_stmt *stmt, JVal *params, char **err_out) {
    if (!params || params->kind != J_ARR) return TRUE;
    for (guint i = 0; i < params->arr->len; i++) {
        int idx = (int)i + 1;
        JVal *p = g_ptr_array_index(params->arr, i);
        const char *t = jstr(p, "t");
        int rc = LP_SQLITE_OK;
        if (t && !strcmp(t, "int")) {
            JVal *vv = jget(p, "v");
            rc = g_sql.bind_int64(stmt, idx, (vv && vv->kind == J_NUM) ? vv->i64 : 0);
        } else if (t && !strcmp(t, "real")) {
            JVal *vv = jget(p, "v");
            rc = g_sql.bind_double(stmt, idx, (vv && vv->kind == J_NUM) ? vv->num : 0.0);
        } else if (t && !strcmp(t, "text")) {
            const char *s = jstr(p, "v");
            rc = g_sql.bind_text(stmt, idx, s ? s : "", -1, LP_SQLITE_TRANSIENT);
        } else if (t && !strcmp(t, "blob")) {
            const char *b64 = jstr(p, "v");
            gsize len = 0;
            guchar *raw = (b64 && *b64) ? g_base64_decode(b64, &len) : NULL;
            rc = g_sql.bind_blob(stmt, idx, raw ? (const void *)raw : (const void *)"", (int)len, LP_SQLITE_TRANSIENT);
            g_free(raw);
        } else {
            rc = g_sql.bind_null(stmt, idx);
        }
        if (rc != LP_SQLITE_OK) {
            *err_out = g_strdup_printf("sqlite3_bind failed at index %d (rc=%d)", idx, rc);
            return FALSE;
        }
    }
    return TRUE;
}

static gboolean exec_one(sqlite3 *db, const char *sql, JVal *params, int *changes, int64_t *rowid, char **err_out) {
    sqlite3_stmt *stmt = NULL;
    if (g_sql.prepare_v2(db, sql, -1, &stmt, NULL) != LP_SQLITE_OK) {
        *err_out = g_strdup(g_sql.errmsg(db));
        return FALSE;
    }
    if (!bind_params(stmt, params, err_out)) {
        g_sql.finalize(stmt);
        return FALSE;
    }
    int rc = g_sql.step(stmt);
    g_sql.finalize(stmt);
    if (rc != LP_SQLITE_DONE && rc != LP_SQLITE_ROW) {
        *err_out = g_strdup(g_sql.errmsg(db));
        return FALSE;
    }
    *changes = g_sql.changes(db);
    *rowid = g_sql.last_insert_rowid(db);
    return TRUE;
}

static gpointer sqlite_worker(gpointer unused) {
    (void)unused;
    for (;;) {
        SqlTask *task = g_async_queue_pop(g_sql_queue);
        if (!task) continue;
        JVal *root = jparse(task->payload);
        if (!root || root->kind != J_OBJ) {
            lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid sqlite JSON", 19);
            jval_free(root); g_free(task->method); g_free(task->payload); g_free(task);
            continue;
        }
        if (!strcmp(task->method, "sqlite.open.v1")) {
            const char *db_name = jstr(root, "dbName");
            if (!valid_db_name(db_name)) {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid dbName", 14);
            } else {
                JVal *ro_v = jget(root, "readOnly");
                JVal *wal_v = jget(root, "walMode");
                JVal *busy_v = jget(root, "busyTimeoutMs");
                gboolean ro = ro_v && ro_v->kind == J_BOOL && ro_v->b;
                gboolean wal = !wal_v || (wal_v->kind == J_BOOL && wal_v->b);
                int busy = (busy_v && busy_v->kind == J_NUM) ? (int)busy_v->i64 : 5000;
                char *path = NULL;
                if (!strcmp(db_name, ":memory:")) {
                    path = g_strdup(":memory:");
                } else {
                    const char *base = g_get_user_data_dir();
                    char *dir = g_build_filename(base ? base : "/tmp", "lakeport", "sqlite-v1", NULL);
                    g_mkdir_with_parents(dir, 0700);
                    path = g_build_filename(dir, db_name, NULL);
                    g_free(dir);
                }
                int flags = (ro ? LP_SQLITE_OPEN_READONLY : (LP_SQLITE_OPEN_READWRITE | LP_SQLITE_OPEN_CREATE)) | LP_SQLITE_OPEN_FULLMUTEX;
                sqlite3 *db = NULL;
                int rc = g_sql.open_v2(path, &db, flags, NULL);
                g_free(path);
                if (rc != LP_SQLITE_OK || !db) {
                    const char *msg = db ? g_sql.errmsg(db) : "sqlite3_open_v2 failed";
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                    if (db) g_sql.close_v2(db);
                } else {
                    g_sql.busy_timeout(db, busy);
                    g_sql.exec(db, "PRAGMA foreign_keys = ON;", NULL, NULL, NULL);
                    if (wal && !ro && strcmp(db_name, ":memory:")) {
                        g_sql.exec(db, "PRAGMA journal_mode = WAL;", NULL, NULL, NULL);
                    }
                    char *hid = g_strdup_printf("linux-db-%" G_GUINT64_FORMAT, ++g_db_seq);
                    g_hash_table_insert(g_dbs, hid, db);
                    GString *out = g_string_new("{\"handleId\":");
                    jappend_escaped(out, hid);
                    g_string_append_c(out, '}');
                    lakeport_plugin_resolve(task->call_id, out->str, out->len);
                    g_string_free(out, TRUE);
                }
            }
        } else if (!strcmp(task->method, "sqlite.close.v1")) {
            const char *hid = jstr(root, "handleId");
            sqlite3 *db = hid ? g_hash_table_lookup(g_dbs, hid) : NULL;
            if (db) {
                g_hash_table_remove(g_dbs, hid);
                g_sql.close_v2(db);
            }
            lakeport_plugin_resolve(task->call_id, "1", 1);
        } else {
            const char *hid = jstr(root, "handleId");
            sqlite3 *db = hid ? g_hash_table_lookup(g_dbs, hid) : NULL;
            if (!db) {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown handleId", 16);
            } else if (!strcmp(task->method, "sqlite.query.v1")) {
                const char *sql = jstr(root, "sql");
                sqlite3_stmt *stmt = NULL;
                if (!sql || g_sql.prepare_v2(db, sql, -1, &stmt, NULL) != LP_SQLITE_OK) {
                    const char *msg = sql ? g_sql.errmsg(db) : "missing sql";
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                } else {
                    char *berr = NULL;
                    if (!bind_params(stmt, jget(root, "params"), &berr)) {
                        g_sql.finalize(stmt);
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, berr, strlen(berr));
                        g_free(berr);
                    } else {
                        int ncols = g_sql.column_count(stmt);
                        GString *out = g_string_new("{\"columns\":[");
                        for (int i = 0; i < ncols; i++) {
                            if (i > 0) g_string_append_c(out, ',');
                            const char *cn = g_sql.column_name(stmt, i);
                            jappend_escaped(out, cn ? cn : "");
                        }
                        g_string_append(out, "],\"rows\":[");
                        gboolean first_row = TRUE;
                        int step = LP_SQLITE_DONE;
                        while ((step = g_sql.step(stmt)) == LP_SQLITE_ROW) {
                            if (!first_row) g_string_append_c(out, ',');
                            first_row = FALSE;
                            g_string_append_c(out, '[');
                            for (int i = 0; i < ncols; i++) {
                                if (i > 0) g_string_append_c(out, ',');
                                int ct = g_sql.column_type(stmt, i);
                                if (ct == LP_SQLITE_INTEGER) {
                                    g_string_append_printf(out, "{\"t\":\"int\",\"v\":%" G_GINT64_FORMAT "}", g_sql.column_int64(stmt, i));
                                } else if (ct == LP_SQLITE_FLOAT) {
                                    char nbuf[G_ASCII_DTOSTR_BUF_SIZE];
                                    g_ascii_dtostr(nbuf, sizeof(nbuf), g_sql.column_double(stmt, i));
                                    g_string_append_printf(out, "{\"t\":\"real\",\"v\":%s}", nbuf);
                                } else if (ct == LP_SQLITE_TEXT) {
                                    const unsigned char *txt = g_sql.column_text(stmt, i);
                                    g_string_append(out, "{\"t\":\"text\",\"v\":");
                                    jappend_escaped(out, txt ? (const char *)txt : "");
                                    g_string_append_c(out, '}');
                                } else if (ct == LP_SQLITE_BLOB) {
                                    int blen = g_sql.column_bytes(stmt, i);
                                    const void *bptr = g_sql.column_blob(stmt, i);
                                    char *b64 = (blen > 0 && bptr) ? g_base64_encode((const guchar *)bptr, (gsize)blen) : g_strdup("");
                                    g_string_append(out, "{\"t\":\"blob\",\"v\":");
                                    jappend_escaped(out, b64);
                                    g_string_append_c(out, '}');
                                    g_free(b64);
                                } else {
                                    g_string_append(out, "{\"t\":\"null\"}");
                                }
                            }
                            g_string_append_c(out, ']');
                        }
                        g_string_append(out, "]}");
                        if (step != LP_SQLITE_DONE) {
                            const char *msg = g_sql.errmsg(db);
                            lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                        } else {
                            lakeport_plugin_resolve(task->call_id, out->str, out->len);
                        }
                        g_string_free(out, TRUE);
                        g_sql.finalize(stmt);
                    }
                }
            } else if (!strcmp(task->method, "sqlite.exec.v1")) {
                const char *sql = jstr(root, "sql");
                int changes = 0; int64_t rowid = 0; char *err = NULL;
                if (!sql || !exec_one(db, sql, jget(root, "params"), &changes, &rowid, &err)) {
                    const char *m = err ? err : "exec failed";
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                    g_free(err);
                } else {
                    char *res = g_strdup_printf("{\"changes\":%d,\"lastInsertRowId\":%" G_GINT64_FORMAT "}", changes, rowid);
                    lakeport_plugin_resolve(task->call_id, res, strlen(res));
                    g_free(res);
                }
            } else if (!strcmp(task->method, "sqlite.transaction.v1")) {
                JVal *stmts = jget(root, "statements");
                if (!stmts || stmts->kind != J_ARR) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "missing statements", 18);
                } else if (g_sql.exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                    const char *m = g_sql.errmsg(db);
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                } else {
                    GString *out = g_string_new("{\"results\":[");
                    gboolean ok = TRUE;
                    char *err = NULL;
                    for (guint i = 0; i < stmts->arr->len; i++) {
                        JVal *st = g_ptr_array_index(stmts->arr, i);
                        const char *sql = jstr(st, "sql");
                        int changes = 0; int64_t rowid = 0;
                        if (!sql || !exec_one(db, sql, jget(st, "params"), &changes, &rowid, &err)) {
                            ok = FALSE;
                            break;
                        }
                        if (i > 0) g_string_append_c(out, ',');
                        g_string_append_printf(out, "{\"changes\":%d,\"lastInsertRowId\":%" G_GINT64_FORMAT "}", changes, rowid);
                    }
                    if (ok && g_sql.exec(db, "COMMIT;", NULL, NULL, NULL) == LP_SQLITE_OK) {
                        g_string_append(out, "]}");
                        lakeport_plugin_resolve(task->call_id, out->str, out->len);
                    } else {
                        g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                        const char *m = err ? err : g_sql.errmsg(db);
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                    }
                    g_free(err);
                    g_string_free(out, TRUE);
                }
            } else if (!strcmp(task->method, "sqlite.migrate.v1")) {
                JVal *migs = jget(root, "migrations");
                if (!migs || migs->kind != J_ARR) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "missing migrations", 18);
                } else {
                    int prev = 0;
                    sqlite3_stmt *vstmt = NULL;
                    if (g_sql.prepare_v2(db, "PRAGMA user_version;", -1, &vstmt, NULL) == LP_SQLITE_OK) {
                        if (g_sql.step(vstmt) == LP_SQLITE_ROW) prev = (int)g_sql.column_int64(vstmt, 0);
                        g_sql.finalize(vstmt);
                    }
                    int cur = prev;
                    GString *applied = g_string_new("[");
                    gboolean first_a = TRUE, ok = TRUE;
                    const char *err_msg = NULL;
                    for (guint i = 0; i < migs->arr->len && ok; i++) {
                        JVal *m = g_ptr_array_index(migs->arr, i);
                        JVal *vv = jget(m, "version");
                        JVal *sts = jget(m, "statements");
                        int v = (vv && vv->kind == J_NUM) ? (int)vv->i64 : 0;
                        if (v <= cur) continue;
                        if (g_sql.exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                            ok = FALSE; err_msg = g_sql.errmsg(db); break;
                        }
                        if (sts && sts->kind == J_ARR) {
                            for (guint k = 0; k < sts->arr->len && ok; k++) {
                                JVal *sv = g_ptr_array_index(sts->arr, k);
                                if (sv->kind != J_STR || g_sql.exec(db, sv->str, NULL, NULL, NULL) != LP_SQLITE_OK) {
                                    ok = FALSE; err_msg = g_sql.errmsg(db);
                                }
                            }
                        }
                        if (ok) {
                            char *pv = g_strdup_printf("PRAGMA user_version = %d;", v);
                            if (g_sql.exec(db, pv, NULL, NULL, NULL) != LP_SQLITE_OK ||
                                g_sql.exec(db, "COMMIT;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                                ok = FALSE; err_msg = g_sql.errmsg(db);
                            }
                            g_free(pv);
                        }
                        if (!ok) {
                            g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                        } else {
                            cur = v;
                            if (!first_a) g_string_append_c(applied, ',');
                            first_a = FALSE;
                            g_string_append_printf(applied, "%d", v);
                        }
                    }
                    g_string_append_c(applied, ']');
                    if (ok) {
                        char *res = g_strdup_printf("{\"previousVersion\":%d,\"currentVersion\":%d,\"appliedVersions\":%s}",
                            prev, cur, applied->str);
                        lakeport_plugin_resolve(task->call_id, res, strlen(res));
                        g_free(res);
                    } else {
                        const char *m = err_msg ? err_msg : "migration failed";
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                    }
                    g_string_free(applied, TRUE);
                }
            } else {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown sqlite method", 21);
            }
        }
        jval_free(root);
        g_free(task->method);
        g_free(task->payload);
        g_free(task);
    }
    return NULL;
}

static void storage_init(void) {
    if (g_once_init_enter(&g_init_once)) {
        g_dbs = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, NULL);
        g_sql_queue = g_async_queue_new();

        g_sql.lib = dlopen("libsqlite3.so.0", RTLD_NOW | RTLD_LOCAL);
        if (!g_sql.lib) g_sql.lib = dlopen("libsqlite3.so", RTLD_NOW | RTLD_LOCAL);
        if (g_sql.lib) {
            gboolean ok = TRUE;
#define SLOAD(f, sym) do { void *a = dlsym(g_sql.lib, sym); memcpy(&g_sql.f, &a, sizeof(a)); if (!a) ok = FALSE; } while(0)
            SLOAD(libversion, "sqlite3_libversion");
            SLOAD(open_v2, "sqlite3_open_v2");
            SLOAD(close_v2, "sqlite3_close_v2");
            SLOAD(busy_timeout, "sqlite3_busy_timeout");
            SLOAD(exec, "sqlite3_exec");
            SLOAD(errmsg, "sqlite3_errmsg");
            SLOAD(prepare_v2, "sqlite3_prepare_v2");
            SLOAD(step, "sqlite3_step");
            SLOAD(finalize, "sqlite3_finalize");
            SLOAD(bind_null, "sqlite3_bind_null");
            SLOAD(bind_int64, "sqlite3_bind_int64");
            SLOAD(bind_double, "sqlite3_bind_double");
            SLOAD(bind_text, "sqlite3_bind_text");
            SLOAD(bind_blob, "sqlite3_bind_blob");
            SLOAD(column_count, "sqlite3_column_count");
            SLOAD(column_name, "sqlite3_column_name");
            SLOAD(column_type, "sqlite3_column_type");
            SLOAD(column_int64, "sqlite3_column_int64");
            SLOAD(column_double, "sqlite3_column_double");
            SLOAD(column_text, "sqlite3_column_text");
            SLOAD(column_blob, "sqlite3_column_blob");
            SLOAD(column_bytes, "sqlite3_column_bytes");
            SLOAD(changes, "sqlite3_changes");
            SLOAD(last_insert_rowid, "sqlite3_last_insert_rowid");
#undef SLOAD
            g_sql.available = ok;
        }
        if (g_sql.available) {
            GThread *th = g_thread_new("lakeport-sqlite", sqlite_worker, NULL);
            g_thread_unref(th);
        }

        g_sec.lib = dlopen("libsecret-1.so.0", RTLD_NOW | RTLD_LOCAL);
        if (g_sec.lib) {
            gboolean ok = TRUE;
#define KLOAD(f, sym) do { void *a = dlsym(g_sec.lib, sym); memcpy(&g_sec.f, &a, sizeof(a)); if (!a) ok = FALSE; } while(0)
            KLOAD(password_store_sync, "secret_password_store_sync");
            KLOAD(password_lookup_sync, "secret_password_lookup_sync");
            KLOAD(password_clear_sync, "secret_password_clear_sync");
            KLOAD(password_free, "secret_password_free");
#undef KLOAD
            g_sec.lib_loaded = ok;
        }
        g_once_init_leave(&g_init_once, 1);
    }
}

static void storage_invoke(uint64_t call_id, const char *method, const char *payload, size_t payload_len, void *unused) {
    (void)unused;
    storage_init();
    if ((payload_len && !payload) || strlen(payload ? payload : "") != payload_len) {
        lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "NUL_IN_PAYLOAD", 14);
        return;
    }
    if (!strcmp(method, "secure.capabilities.v1")) {
        gboolean ok = secret_service_reachable();
        char *res = g_strdup_printf(
            "{\"available\":%s,\"securityLevel\":\"%s\",\"hardwareBacked\":false,\"persistent\":%s,"
            "\"backend\":\"%s\",\"note\":\"%s\"}",
            ok ? "true" : "false",
            ok ? "osCredentialStore" : "unavailable",
            ok ? "true" : "false",
            ok ? "libsecret-1(SecretService)" : (g_sec.lib_loaded ? "libsecret-1(no-dbus-daemon)" : "none"),
            ok ? "freedesktop Secret Service D-Bus keyring active"
               : "libsecret Secret Service daemon unavailable in current session (headless)");
        lakeport_plugin_resolve(call_id, res, strlen(res));
        g_free(res);
        return;
    }
    if (!strcmp(method, "secure.set.v1") || !strcmp(method, "secure.get.v1") ||
        !strcmp(method, "secure.delete.v1") || !strcmp(method, "secure.clear.v1") ||
        !strcmp(method, "secure.keys.v1")) {
        if (!secret_service_reachable()) {
            lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Secret Service daemon unavailable", 33);
            return;
        }
        JVal *root = jparse(payload);
        const char *ns = jstr(root, "namespace");
        const char *key = jstr(root, "key");
        if (!root || !valid_ident(ns)) {
            jval_free(root);
            lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid namespace", 17);
            return;
        }
        GError *err = NULL;
        if (!strcmp(method, "secure.set.v1")) {
            const char *val = jstr(root, "value");
            if (!key || !*key || !val) {
                jval_free(root);
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key/value", 17);
                return;
            }
            char *label = g_strdup_printf("Lakeport %s/%s", ns, key);
            gboolean ok = g_sec.password_store_sync(&kSecretSchema, "default", label, val, NULL, &err,
                "namespace", ns, "key", key, NULL);
            g_free(label);
            if (!ok) {
                const char *m = err ? err->message : "libsecret store failed";
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                g_clear_error(&err);
            } else {
                lakeport_plugin_resolve(call_id, "1", 1);
            }
        } else if (!strcmp(method, "secure.get.v1")) {
            if (!key || !*key) {
                jval_free(root);
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key", 11);
                return;
            }
            char *pw = g_sec.password_lookup_sync(&kSecretSchema, NULL, &err, "namespace", ns, "key", key, NULL);
            if (err) {
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err->message, strlen(err->message));
                g_clear_error(&err);
            } else if (!pw) {
                const char *nf = "{\"found\":false,\"value\":null,\"securityLevel\":\"osCredentialStore\"}";
                lakeport_plugin_resolve(call_id, nf, strlen(nf));
            } else {
                GString *out = g_string_new("{\"found\":true,\"value\":");
                jappend_escaped(out, pw);
                g_string_append(out, ",\"securityLevel\":\"osCredentialStore\"}");
                lakeport_plugin_resolve(call_id, out->str, out->len);
                g_string_free(out, TRUE);
                g_sec.password_free(pw);
            }
        } else if (!strcmp(method, "secure.delete.v1")) {
            if (!key || !*key) {
                jval_free(root);
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key", 11);
                return;
            }
            gboolean removed = g_sec.password_clear_sync(&kSecretSchema, NULL, &err, "namespace", ns, "key", key, NULL);
            if (err) {
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err->message, strlen(err->message));
                g_clear_error(&err);
            } else {
                lakeport_plugin_resolve(call_id, removed ? "1" : "0", 1);
            }
        } else if (!strcmp(method, "secure.clear.v1")) {
            g_sec.password_clear_sync(&kSecretSchema, NULL, &err, "namespace", ns, NULL);
            if (err) {
                lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err->message, strlen(err->message));
                g_clear_error(&err);
            } else {
                lakeport_plugin_resolve(call_id, "1", 1);
            }
        } else {
            /* secure.keys.v1 */
            const char *empty = "{\"keys\":[]}";
            lakeport_plugin_resolve(call_id, empty, strlen(empty));
        }
        jval_free(root);
        return;
    }

    if (!strcmp(method, "sqlite.capabilities.v1")) {
        const char *ver = g_sql.available ? g_sql.libversion() : "";
        char *res = g_strdup_printf(
            "{\"available\":%s,\"backend\":\"%s\",\"sqliteVersion\":\"%s\",\"walSupported\":%s,"
            "\"persistent\":%s,\"asyncWorker\":true,\"note\":\"%s\"}",
            g_sql.available ? "true" : "false",
            g_sql.available ? "LinuxLibSQLite3" : "unavailable",
            ver ? ver : "",
            g_sql.available ? "true" : "false",
            g_sql.available ? "true" : "false",
            g_sql.available ? "System libsqlite3 via dlopen on dedicated worker thread"
                            : "libsqlite3.so not found on host");
        lakeport_plugin_resolve(call_id, res, strlen(res));
        g_free(res);
        return;
    }

    if (!strncmp(method, "sqlite.", 7)) {
        if (!g_sql.available) {
            lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "libsqlite3 unavailable", 22);
            return;
        }
        SqlTask *task = g_new0(SqlTask, 1);
        task->call_id = call_id;
        task->method = g_strdup(method);
        task->payload = g_strdup(payload ? payload : "");
        g_async_queue_push(g_sql_queue, task);
        return;
    }

    lakeport_plugin_reject(call_id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown storage method", 22);
}

void lakeport_storage_linux_register(void) {
    lakeport_register_plugin("dev.lakeport.storage", storage_invoke, NULL, NULL, NULL);
}
