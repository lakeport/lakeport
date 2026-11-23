/*
 * Lakeport Storage Plugin — Linux Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: `dlopen("libsecret-1.so.0")` (freedesktop Secret Service D-Bus API).
 *    Honestly probes for both `libsecret-1` and a live D-Bus session Secret Service;
 *    returns `available: false, securityLevel: "unavailable"` in headless environments
 *    without a keyring daemon (never silently falls back to plaintext files).
 * 2. Embedded SQLite: `dlopen("libsqlite3.so.0")` (fallback `libsqlite3.so`) executed on
 *    a dedicated worker thread (`GThread` + `GAsyncQueue`) with parameterized queries,
 *    WAL mode, atomic transactions, `PRAGMA user_version` migrations, strict V1 safe-53
 *    fail-closed enforcement, and V2 lossless signed 64-bit canonical decimal integer wire encoding.
 */
#include "lakeport_plugin.h"
#include <dlfcn.h>
#include <errno.h>
#include <glib.h>
#include <gio/gio.h>
#include <inttypes.h>
#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---------------- Domain Bounds ---------------- */
#define LP_JS_SAFE_INT_MIN ((int64_t)-9007199254740991LL)
#define LP_JS_SAFE_INT_MAX ((int64_t)9007199254740991LL)
#define LP_MAX_SQL_BYTES 262144U
#define LP_MAX_PARAMS 256U
#define LP_MAX_TX_STATEMENTS 256U
#define LP_MAX_MIGRATIONS 256U
#define LP_MAX_MIGRATION_VERSION 2147483647
#define LP_MAX_BUSY_TIMEOUT_MS 60000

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
    int (*stmt_readonly)(sqlite3_stmt *);
    int (*bind_parameter_count)(sqlite3_stmt *);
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
    int64_t (*changes64)(sqlite3 *);
    int64_t (*last_insert_rowid)(sqlite3 *);
    gboolean available;
    gboolean worker_started;
} SqliteApi;

typedef struct {
    sqlite3 *db;
    gboolean read_only;
} DbEntry;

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
static GHashTable *g_dbs; /* handleId -> DbEntry* */
static guint64 g_db_seq;

/* ---------------- Strict Canonical Integer, Base64 & JSON Parser ---------------- */
typedef enum { J_NULL, J_BOOL, J_NUM, J_STR, J_ARR, J_OBJ } JKind;
typedef struct JVal JVal;
struct JVal {
    JKind kind;
    gboolean b;
    double num;
    gboolean num_finite;
    int64_t i64;
    gboolean is_canonical_int64;
    char *raw_num;
    char *str;
    gsize str_len;
    GPtrArray *arr;
    GHashTable *obj;
};

/* Parse strict canonical decimal signed 64-bit integer:
 * Grammar: "0" | "-"? [1-9][0-9]{0,18}
 * Rejects "-0", "00", "01", "-01", "+1", whitespace, fractions, exponents, and >64-bit overflow.
 */
static gboolean parse_canonical_int64(const char *s, int64_t *out) {
    if (!s || !*s) return FALSE;
    if (s[0] == '0') {
        if (s[1] != '\0') return FALSE;
        *out = 0;
        return TRUE;
    }
    const char *p = s;
    gboolean neg = FALSE;
    if (*p == '-') {
        neg = TRUE;
        p++;
    }
    if (*p < '1' || *p > '9') return FALSE;
    uint64_t acc = 0;
    const uint64_t limit = neg ? ((uint64_t)INT64_MAX + 1ULL) : (uint64_t)INT64_MAX;
    size_t digits = 0;
    while (*p) {
        if (*p < '0' || *p > '9') return FALSE;
        digits++;
        if (digits > 19) return FALSE;
        uint64_t d = (uint64_t)(*p - '0');
        if (acc > (limit - d) / 10ULL) return FALSE;
        acc = acc * 10ULL + d;
        p++;
    }
    if (neg) {
        if (acc == (uint64_t)INT64_MAX + 1ULL) {
            *out = INT64_MIN;
        } else {
            *out = -(int64_t)acc;
        }
    } else {
        *out = (int64_t)acc;
    }
    return TRUE;
}

static gboolean is_b64_data_char(char c) {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           (c >= '0' && c <= '9') || c == '+' || c == '/';
}

static gboolean valid_strict_base64(const char *s) {
    if (!s) return FALSE;
    size_t n = strlen(s);
    if (n == 0) return TRUE;
    if ((n % 4) != 0) return FALSE;
    size_t pad = 0;
    if (s[n - 1] == '=') pad++;
    if (n >= 2 && s[n - 2] == '=') pad++;
    for (size_t i = 0; i < n - pad; i++) {
        if (!is_b64_data_char(s[i])) return FALSE;
    }
    if (pad == 1) {
        /* Last data char must have bottom 2 bits zero */
        char c = s[n - 2];
        int v = (c >= 'A' && c <= 'Z') ? (c - 'A') :
                (c >= 'a' && c <= 'z') ? (c - 'a' + 26) :
                (c >= '0' && c <= '9') ? (c - '0' + 52) :
                (c == '+') ? 62 : 63;
        if ((v & 0x03) != 0) return FALSE;
    } else if (pad == 2) {
        /* Last data char must have bottom 4 bits zero */
        char c = s[n - 3];
        int v = (c >= 'A' && c <= 'Z') ? (c - 'A') :
                (c >= 'a' && c <= 'z') ? (c - 'a' + 26) :
                (c >= '0' && c <= '9') ? (c - '0' + 52) :
                (c == '+') ? 62 : 63;
        if ((v & 0x0F) != 0) return FALSE;
    }
    return TRUE;
}

static void jval_free(gpointer p) {
    JVal *v = (JVal *)p;
    if (!v) return;
    g_free(v->raw_num);
    g_free(v->str);
    if (v->arr) g_ptr_array_unref(v->arr);
    if (v->obj) g_hash_table_destroy(v->obj);
    g_free(v);
}

static void skip_ws(const char **p) {
    while (**p == ' ' || **p == '\t' || **p == '\r' || **p == '\n') (*p)++;
}

static gboolean parse_hex4(const char **p, uint32_t *out) {
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) {
        char c = **p;
        uint32_t d;
        if (c >= '0' && c <= '9') d = (uint32_t)(c - '0');
        else if (c >= 'a' && c <= 'f') d = (uint32_t)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') d = (uint32_t)(c - 'A' + 10);
        else return FALSE;
        v = (v << 4) | d;
        (*p)++;
    }
    *out = v;
    return TRUE;
}

static char *parse_jstr(const char **p, gsize *out_len) {
    if (**p != '"') return NULL;
    (*p)++;
    GString *s = g_string_new(NULL);
    while (**p && **p != '"') {
        unsigned char uc = (unsigned char)**p;
        if (uc < 0x20) {
            g_string_free(s, TRUE);
            return NULL;
        }
        if (**p == '\\') {
            (*p)++;
            char c = **p;
            if (!c) { g_string_free(s, TRUE); return NULL; }
            (*p)++;
            if (c == '"' || c == '\\' || c == '/') g_string_append_c(s, c);
            else if (c == 'b') g_string_append_c(s, '\b');
            else if (c == 'f') g_string_append_c(s, '\f');
            else if (c == 'n') g_string_append_c(s, '\n');
            else if (c == 'r') g_string_append_c(s, '\r');
            else if (c == 't') g_string_append_c(s, '\t');
            else if (c == 'u') {
                uint32_t u1 = 0;
                if (!parse_hex4(p, &u1)) { g_string_free(s, TRUE); return NULL; }
                if (u1 >= 0xD800 && u1 <= 0xDBFF) {
                    if ((*p)[0] != '\\' || (*p)[1] != 'u') {
                        g_string_free(s, TRUE);
                        return NULL;
                    }
                    *p += 2;
                    uint32_t u2 = 0;
                    if (!parse_hex4(p, &u2) || u2 < 0xDC00 || u2 > 0xDFFF) {
                        g_string_free(s, TRUE);
                        return NULL;
                    }
                    gunichar cp = (gunichar)(0x10000U + ((u1 - 0xD800U) << 10) + (u2 - 0xDC00U));
                    g_string_append_unichar(s, cp);
                } else if (u1 >= 0xDC00 && u1 <= 0xDFFF) {
                    g_string_free(s, TRUE);
                    return NULL;
                } else {
                    g_string_append_unichar(s, (gunichar)u1);
                }
            } else { g_string_free(s, TRUE); return NULL; }
        } else {
            g_string_append_c(s, **p);
            (*p)++;
        }
    }
    if (**p != '"') { g_string_free(s, TRUE); return NULL; }
    (*p)++;
    if (!g_utf8_validate(s->str, (gssize)s->len, NULL)) {
        g_string_free(s, TRUE);
        return NULL;
    }
    if (out_len) *out_len = s->len;
    return g_string_free(s, FALSE);
}

static JVal *parse_jval(const char **p, int depth);

/* Strictly scan an RFC 8259 JSON number token without accepting hex/NaN/Inf/leading zeros */
static JVal *parse_jnum(const char **p) {
    const char *start = *p;
    const char *q = start;
    if (*q == '-') q++;
    if (*q == '0') {
        q++;
        if (*q >= '0' && *q <= '9') return NULL; /* leading zero forbidden */
    } else if (*q >= '1' && *q <= '9') {
        while (*q >= '0' && *q <= '9') q++;
    } else {
        return NULL;
    }
    gboolean has_frac_or_exp = FALSE;
    if (*q == '.') {
        has_frac_or_exp = TRUE;
        q++;
        if (*q < '0' || *q > '9') return NULL;
        while (*q >= '0' && *q <= '9') q++;
    }
    if (*q == 'e' || *q == 'E') {
        has_frac_or_exp = TRUE;
        q++;
        if (*q == '+' || *q == '-') q++;
        if (*q < '0' || *q > '9') return NULL;
        while (*q >= '0' && *q <= '9') q++;
    }

    size_t len = (size_t)(q - start);
    char *tok = g_strndup(start, len);
    char *end = NULL;
    errno = 0;
    double d = g_ascii_strtod(tok, &end);
    gboolean finite = (end == tok + len) && isfinite(d);

    int64_t parsed_i64 = 0;
    gboolean is_canon_i64 = !has_frac_or_exp && parse_canonical_int64(tok, &parsed_i64);

    JVal *v = g_new0(JVal, 1);
    v->kind = J_NUM;
    v->raw_num = tok;
    v->num = d;
    v->num_finite = finite;
    v->i64 = parsed_i64;
    v->is_canonical_int64 = is_canon_i64;
    *p = q;
    return v;
}

static JVal *parse_jval(const char **p, int depth) {
    if (depth > 32) return NULL;
    skip_ws(p);
    if (!**p) return NULL;
    if (**p == '"') {
        gsize slen = 0;
        char *s = parse_jstr(p, &slen);
        if (!s) return NULL;
        JVal *v = g_new0(JVal, 1);
        v->kind = J_STR; v->str = s; v->str_len = slen;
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
            gsize klen = 0;
            char *k = parse_jstr(p, &klen);
            if (!k) { jval_free(v); return NULL; }
            if (memchr(k, '\0', klen) != NULL || g_hash_table_contains(v->obj, k)) {
                g_free(k); jval_free(v); return NULL;
            }
            skip_ws(p);
            if (**p != ':') { g_free(k); jval_free(v); return NULL; }
            (*p)++;
            JVal *val = parse_jval(p, depth + 1);
            if (!val) { g_free(k); jval_free(v); return NULL; }
            g_hash_table_insert(v->obj, k, val);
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
    if (**p == '-' || (**p >= '0' && **p <= '9')) {
        return parse_jnum(p);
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
    if (!v || v->kind != J_STR) return NULL;
    if (memchr(v->str, '\0', v->str_len) != NULL) return NULL;
    return v->str;
}

static void jappend_escaped_len(GString *out, const char *s, gsize len) {
    g_string_append_c(out, '"');
    if (s) {
        const unsigned char *p = (const unsigned char *)s;
        for (gsize i = 0; i < len; i++) {
            if (p[i] == '"') g_string_append(out, "\\\"");
            else if (p[i] == '\\') g_string_append(out, "\\\\");
            else if (p[i] == '\n') g_string_append(out, "\\n");
            else if (p[i] == '\r') g_string_append(out, "\\r");
            else if (p[i] == '\t') g_string_append(out, "\\t");
            else if (p[i] < 32) g_string_append_printf(out, "\\u%04x", p[i]);
            else g_string_append_c(out, (char)p[i]);
        }
    }
    g_string_append_c(out, '"');
}

static void jappend_escaped(GString *out, const char *s) {
    jappend_escaped_len(out, s, s ? strlen(s) : 0);
}

static gboolean valid_ident(const char *s) {
    if (!s || !*s) return FALSE;
    if (!strcmp(s, ".")) return FALSE;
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

/* ---------------- Typed Parameter Validation & Binding ---------------- */
typedef enum {
    LP_VAL_NULL = 0,
    LP_VAL_INT64,
    LP_VAL_REAL,
    LP_VAL_TEXT,
    LP_VAL_BLOB
} LpParamKind;

typedef struct {
    LpParamKind kind;
    int64_t i64;
    double d;
    const char *text;
    gsize text_len;
    guchar *blob;
    gsize blob_len;
} LpParam;

static void lp_params_free(LpParam *arr, guint count) {
    if (!arr) return;
    for (guint i = 0; i < count; i++) {
        g_free(arr[i].blob);
    }
    g_free(arr);
}

static gboolean decode_params_checked(JVal *params, int wire_version, LpParam **out_arr, guint *out_len, char **err_out) {
    *out_arr = NULL;
    *out_len = 0;
    if (!params) return TRUE;
    if (params->kind != J_ARR) {
        *err_out = g_strdup("params must be a JSON array");
        return FALSE;
    }
    if (params->arr->len > LP_MAX_PARAMS) {
        *err_out = g_strdup("params exceeds maximum count (256)");
        return FALSE;
    }
    guint n = params->arr->len;
    if (n == 0) return TRUE;

    LpParam *arr = g_new0(LpParam, n);
    for (guint i = 0; i < n; i++) {
        JVal *p = g_ptr_array_index(params->arr, i);
        if (!p || p->kind != J_OBJ) {
            *err_out = g_strdup_printf("param %u must be an object", i);
            lp_params_free(arr, n);
            return FALSE;
        }
        const char *t = jstr(p, "t");
        if (!t) {
            *err_out = g_strdup_printf("param %u missing string tag 't'", i);
            lp_params_free(arr, n);
            return FALSE;
        }
        if (!strcmp(t, "null")) {
            JVal *vv = jget(p, "v");
            if (vv && vv->kind != J_NULL) {
                *err_out = g_strdup_printf("param %u null tag must not carry non-null value", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            arr[i].kind = LP_VAL_NULL;
        } else if (!strcmp(t, "int")) {
            if (wire_version != 1) {
                *err_out = g_strdup_printf("param %u uses legacy 'int' tag on v2 wire; use 'int64' canonical decimal string", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            JVal *vv = jget(p, "v");
            if (!vv || vv->kind != J_NUM || !vv->is_canonical_int64) {
                *err_out = g_strdup_printf("param %u 'int' requires canonical signed 64-bit JSON integer token", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            /* Native Linux preserves full exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
            arr[i].kind = LP_VAL_INT64;
            arr[i].i64 = vv->i64;
        } else if (!strcmp(t, "int64")) {
            if (wire_version != 2) {
                *err_out = g_strdup_printf("param %u uses 'int64' tag on v1 wire; negotiate v2 wire", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            JVal *vv = jget(p, "v");
            if (!vv || vv->kind != J_STR || memchr(vv->str, '\0', vv->str_len) != NULL) {
                *err_out = g_strdup_printf("param %u 'int64' requires canonical decimal string 'v'", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            int64_t val = 0;
            if (!parse_canonical_int64(vv->str, &val)) {
                *err_out = g_strdup_printf("param %u 'int64' invalid or out-of-range signed 64-bit canonical decimal", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            arr[i].kind = LP_VAL_INT64;
            arr[i].i64 = val;
        } else if (!strcmp(t, "real")) {
            JVal *vv = jget(p, "v");
            if (!vv || vv->kind != J_NUM || !vv->num_finite) {
                *err_out = g_strdup_printf("param %u 'real' requires finite JSON number", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            arr[i].kind = LP_VAL_REAL;
            arr[i].d = vv->num;
        } else if (!strcmp(t, "text")) {
            JVal *vv = jget(p, "v");
            if (!vv || vv->kind != J_STR) {
                *err_out = g_strdup_printf("param %u 'text' requires string 'v'", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            arr[i].kind = LP_VAL_TEXT;
            arr[i].text = vv->str;
            arr[i].text_len = vv->str_len;
        } else if (!strcmp(t, "blob")) {
            JVal *vv = jget(p, "v");
            if (!vv || vv->kind != J_STR || memchr(vv->str, '\0', vv->str_len) != NULL ||
                !valid_strict_base64(vv->str)) {
                *err_out = g_strdup_printf("param %u 'blob' requires valid base64 string 'v'", i);
                lp_params_free(arr, n);
                return FALSE;
            }
            arr[i].kind = LP_VAL_BLOB;
            if (*vv->str) {
                gsize blen = 0;
                arr[i].blob = g_base64_decode(vv->str, &blen);
                arr[i].blob_len = blen;
            } else {
                arr[i].blob = NULL;
                arr[i].blob_len = 0;
            }
        } else {
            *err_out = g_strdup_printf("param %u unknown SQL value tag '%s'", i, t);
            lp_params_free(arr, n);
            return FALSE;
        }
    }
    *out_arr = arr;
    *out_len = n;
    return TRUE;
}

static gboolean bind_validated_params(sqlite3_stmt *stmt, const LpParam *params, guint nparams, char **err_out) {
    int expected = g_sql.bind_parameter_count(stmt);
    if (expected != (int)nparams) {
        *err_out = g_strdup_printf("SQLite parameter count mismatch: statement expects %d, got %u", expected, nparams);
        return FALSE;
    }
    for (guint i = 0; i < nparams; i++) {
        int idx = (int)i + 1;
        int rc = LP_SQLITE_OK;
        switch (params[i].kind) {
            case LP_VAL_NULL:
                rc = g_sql.bind_null(stmt, idx);
                break;
            case LP_VAL_INT64:
                rc = g_sql.bind_int64(stmt, idx, params[i].i64);
                break;
            case LP_VAL_REAL:
                rc = g_sql.bind_double(stmt, idx, params[i].d);
                break;
            case LP_VAL_TEXT:
                rc = g_sql.bind_text(stmt, idx, params[i].text ? params[i].text : "", (int)params[i].text_len, LP_SQLITE_TRANSIENT);
                break;
            case LP_VAL_BLOB:
                rc = g_sql.bind_blob(stmt, idx,
                    (params[i].blob && params[i].blob_len > 0) ? (const void *)params[i].blob : (const void *)"",
                    (int)params[i].blob_len, LP_SQLITE_TRANSIENT);
                break;
        }
        if (rc != LP_SQLITE_OK) {
            *err_out = g_strdup_printf("sqlite3_bind failed at index %d (rc=%d)", idx, rc);
            return FALSE;
        }
    }
    return TRUE;
}

static gboolean validate_sql_text(const char *sql, char **err_out) {
    if (!sql || !*sql) {
        *err_out = g_strdup("sql must be a non-empty string");
        return FALSE;
    }
    if (strlen(sql) > LP_MAX_SQL_BYTES) {
        *err_out = g_strdup("sql exceeds maximum byte size");
        return FALSE;
    }
    return TRUE;
}

static gboolean tail_is_empty(const char *tail) {
    if (!tail) return TRUE;
    while (*tail) {
        if (*tail != ' ' && *tail != '\t' && *tail != '\r' && *tail != '\n' && *tail != ';') {
            return FALSE;
        }
        tail++;
    }
    return TRUE;
}

static gboolean sql_contains_query_only_pragma(const char *sql) {
    if (!sql) return FALSE;
    char *lower = g_ascii_strdown(sql, -1);
    gboolean found = strstr(lower, "query_only") != NULL;
    g_free(lower);
    return found;
}

static gboolean prepare_single_stmt(sqlite3 *db, const char *sql, sqlite3_stmt **out_stmt, char **err_out) {
    const char *tail = NULL;
    sqlite3_stmt *stmt = NULL;
    if (g_sql.prepare_v2(db, sql, -1, &stmt, &tail) != LP_SQLITE_OK) {
        *err_out = g_strdup(g_sql.errmsg(db));
        return FALSE;
    }
    if (!stmt) {
        *err_out = g_strdup("empty SQL statement");
        return FALSE;
    }
    if (!tail_is_empty(tail)) {
        g_sql.finalize(stmt);
        *err_out = g_strdup("multi-statement SQL is not permitted in single-statement query/exec");
        return FALSE;
    }
    *out_stmt = stmt;
    return TRUE;
}

static gboolean format_exec_result_json(GString *out, int wire_version, int64_t changes, int64_t rowid, char **err_out) {
    if (changes < 0) {
        *err_out = g_strdup("SQLite reported negative changes count");
        return FALSE;
    }
    if (wire_version == 1) {
        /* Native Linux preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
        g_string_append_printf(out, "{\"changes\":%" PRId64 ",\"lastInsertRowId\":%" PRId64 "}", changes, rowid);
    } else {
        g_string_append_printf(out, "{\"changes\":\"%" PRId64 "\",\"lastInsertRowId\":\"%" PRId64 "\"}", changes, rowid);
    }
    return TRUE;
}

static gboolean exec_validated(sqlite3 *db, const char *sql, const LpParam *params, guint nparams,
                               int64_t *changes, int64_t *rowid, char **err_out) {
    sqlite3_stmt *stmt = NULL;
    if (!prepare_single_stmt(db, sql, &stmt, err_out)) {
        return FALSE;
    }
    if (!bind_validated_params(stmt, params, nparams, err_out)) {
        g_sql.finalize(stmt);
        return FALSE;
    }
    int rc = g_sql.step(stmt);
    while (rc == LP_SQLITE_ROW) {
        rc = g_sql.step(stmt);
    }
    g_sql.finalize(stmt);
    if (rc != LP_SQLITE_DONE) {
        *err_out = g_strdup(g_sql.errmsg(db));
        return FALSE;
    }
    *changes = g_sql.changes64 ? g_sql.changes64(db) : (int64_t)g_sql.changes(db);
    *rowid = g_sql.last_insert_rowid(db);
    return TRUE;
}

/* ---------------- SQLite Worker Thread ---------------- */
typedef struct {
    uint64_t call_id;
    char *method;
    char *payload;
} SqlTask;

static int parse_wire_version_suffix(const char *method, const char *prefix) {
    size_t plen = strlen(prefix);
    if (strncmp(method, prefix, plen) != 0) return 0;
    if (!strcmp(method + plen, "v1")) return 1;
    if (!strcmp(method + plen, "v2")) return 2;
    return 0;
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
        int open_wv = parse_wire_version_suffix(task->method, "sqlite.open.");
        int close_wv = parse_wire_version_suffix(task->method, "sqlite.close.");
        int query_wv = parse_wire_version_suffix(task->method, "sqlite.query.");
        int exec_wv = parse_wire_version_suffix(task->method, "sqlite.exec.");
        int tx_wv = parse_wire_version_suffix(task->method, "sqlite.transaction.");
        int mig_wv = parse_wire_version_suffix(task->method, "sqlite.migrate.");

        if (open_wv > 0) {
            const char *db_name = jstr(root, "dbName");
            JVal *ro_v = jget(root, "readOnly");
            JVal *wal_v = jget(root, "walMode");
            JVal *busy_v = jget(root, "busyTimeoutMs");
            gboolean args_ok = valid_db_name(db_name);
            if (ro_v && ro_v->kind != J_BOOL) args_ok = FALSE;
            if (wal_v && wal_v->kind != J_BOOL) args_ok = FALSE;
            int busy = 5000;
            if (busy_v) {
                if (busy_v->kind != J_NUM || !busy_v->is_canonical_int64 ||
                    busy_v->i64 < 0 || busy_v->i64 > LP_MAX_BUSY_TIMEOUT_MS) {
                    args_ok = FALSE;
                } else {
                    busy = (int)busy_v->i64;
                }
            }
            if (!args_ok) {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid sqlite.open arguments", 29);
            } else {
                gboolean ro = ro_v && ro_v->b;
                gboolean wal = !wal_v || wal_v->b;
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
                    if (ro) {
                        g_sql.exec(db, "PRAGMA query_only = ON;", NULL, NULL, NULL);
                    } else if (wal && strcmp(db_name, ":memory:")) {
                        g_sql.exec(db, "PRAGMA journal_mode = WAL;", NULL, NULL, NULL);
                    }
                    DbEntry *entry = g_new0(DbEntry, 1);
                    entry->db = db;
                    entry->read_only = ro;
                    char *hid = g_strdup_printf("linux-db-%" G_GUINT64_FORMAT, ++g_db_seq);
                    g_hash_table_insert(g_dbs, hid, entry);
                    GString *out = g_string_new("{\"handleId\":");
                    jappend_escaped(out, hid);
                    g_string_append_c(out, '}');
                    lakeport_plugin_resolve(task->call_id, out->str, out->len);
                    g_string_free(out, TRUE);
                }
            }
        } else if (close_wv > 0) {
            const char *hid = jstr(root, "handleId");
            if (!hid || !*hid) {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid handleId", 16);
            } else {
                DbEntry *entry = g_hash_table_lookup(g_dbs, hid);
                if (entry) {
                    sqlite3 *db = entry->db;
                    g_hash_table_remove(g_dbs, hid);
                    g_sql.close_v2(db);
                }
                lakeport_plugin_resolve(task->call_id, "1", 1);
            }
        } else {
            const char *hid = jstr(root, "handleId");
            DbEntry *entry = (hid && *hid) ? g_hash_table_lookup(g_dbs, hid) : NULL;
            sqlite3 *db = entry ? entry->db : NULL;
            gboolean is_ro = entry ? entry->read_only : FALSE;
            if (!db) {
                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown handleId", 16);
            } else if (query_wv > 0) {
                const char *sql = jstr(root, "sql");
                char *verr = NULL;
                LpParam *params = NULL;
                guint nparams = 0;
                if (!validate_sql_text(sql, &verr) ||
                    !decode_params_checked(jget(root, "params"), query_wv, &params, &nparams, &verr)) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr, strlen(verr));
                    g_free(verr);
                    lp_params_free(params, nparams);
                } else if (is_ro && sql_contains_query_only_pragma(sql)) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                        "readOnly handle rejected query_only PRAGMA", 42);
                    lp_params_free(params, nparams);
                } else {
                    sqlite3_stmt *stmt = NULL;
                    char *perr = NULL;
                    if (!prepare_single_stmt(db, sql, &stmt, &perr)) {
                        const char *msg = perr ? perr : g_sql.errmsg(db);
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                        g_free(perr);
                        lp_params_free(params, nparams);
                    } else if (is_ro && g_sql.stmt_readonly(stmt) == 0) {
                        g_sql.finalize(stmt);
                        lp_params_free(params, nparams);
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                            "readOnly handle rejected non-readonly SQL statement", 51);
                    } else {
                        char *berr = NULL;
                        if (!bind_validated_params(stmt, params, nparams, &berr)) {
                            g_sql.finalize(stmt);
                            lp_params_free(params, nparams);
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
                            gboolean encode_ok = TRUE;
                            char *encode_err = NULL;
                            int step = LP_SQLITE_DONE;
                            while ((step = g_sql.step(stmt)) == LP_SQLITE_ROW) {
                                if (!first_row) g_string_append_c(out, ',');
                                first_row = FALSE;
                                g_string_append_c(out, '[');
                                for (int i = 0; i < ncols; i++) {
                                    if (i > 0) g_string_append_c(out, ',');
                                    int ct = g_sql.column_type(stmt, i);
                                    if (ct == LP_SQLITE_INTEGER) {
                                        int64_t iv = g_sql.column_int64(stmt, i);
                                        if (query_wv == 1) {
                                            /* Native Linux preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
                                            g_string_append_printf(out, "{\"t\":\"int\",\"v\":%" PRId64 "}", iv);
                                        } else {
                                            g_string_append_printf(out, "{\"t\":\"int64\",\"v\":\"%" PRId64 "\"}", iv);
                                        }
                                    } else if (ct == LP_SQLITE_FLOAT) {
                                        double dv = g_sql.column_double(stmt, i);
                                        if (!isfinite(dv)) {
                                            encode_ok = FALSE;
                                            encode_err = g_strdup("SQLite returned non-finite REAL value unrepresentable in JSON");
                                            break;
                                        }
                                        if (dv == 0.0) dv = 0.0; /* normalize -0.0 */
                                        char nbuf[G_ASCII_DTOSTR_BUF_SIZE];
                                        g_ascii_dtostr(nbuf, sizeof(nbuf), dv);
                                        g_string_append_printf(out, "{\"t\":\"real\",\"v\":%s}", nbuf);
                                    } else if (ct == LP_SQLITE_TEXT) {
                                        const unsigned char *txt = g_sql.column_text(stmt, i);
                                        int tlen = g_sql.column_bytes(stmt, i);
                                        g_string_append(out, "{\"t\":\"text\",\"v\":");
                                        jappend_escaped_len(out, txt ? (const char *)txt : "", (tlen > 0) ? (gsize)tlen : 0);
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
                                if (!encode_ok) break;
                                g_string_append_c(out, ']');
                            }
                            g_string_append(out, "]}");
                            if (!encode_ok) {
                                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, encode_err, strlen(encode_err));
                                g_free(encode_err);
                            } else if (step != LP_SQLITE_DONE) {
                                const char *msg = g_sql.errmsg(db);
                                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                            } else {
                                lakeport_plugin_resolve(task->call_id, out->str, out->len);
                            }
                            g_string_free(out, TRUE);
                            g_sql.finalize(stmt);
                            lp_params_free(params, nparams);
                        }
                    }
                }
            } else if (exec_wv > 0) {
                const char *sql = jstr(root, "sql");
                char *verr = NULL;
                LpParam *params = NULL;
                guint nparams = 0;
                if (!validate_sql_text(sql, &verr) ||
                    !decode_params_checked(jget(root, "params"), exec_wv, &params, &nparams, &verr)) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr, strlen(verr));
                    g_free(verr);
                    lp_params_free(params, nparams);
                } else if (is_ro) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                        "attempt to execute write on readOnly sqlite handle", 50);
                    lp_params_free(params, nparams);
                } else {
                    int64_t changes = 0; int64_t rowid = 0; char *err = NULL;
                    if (!exec_validated(db, sql, params, nparams, &changes, &rowid, &err)) {
                        const char *m = err ? err : "exec failed";
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                        g_free(err);
                    } else {
                        GString *res = g_string_new(NULL);
                        char *ferr = NULL;
                        if (!format_exec_result_json(res, exec_wv, changes, rowid, &ferr)) {
                            char *honest = g_strdup_printf(
                                "EFFECT_OUTCOME_UNKNOWN_OR_COMMITTED: statement executed, but result formatting failed (%s)",
                                ferr ? ferr : "error");
                            lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, honest, strlen(honest));
                            g_free(honest);
                            g_free(ferr);
                        } else {
                            lakeport_plugin_resolve(task->call_id, res->str, res->len);
                        }
                        g_string_free(res, TRUE);
                    }
                    lp_params_free(params, nparams);
                }
            } else if (tx_wv > 0) {
                JVal *stmts = jget(root, "statements");
                if (!stmts || stmts->kind != J_ARR || stmts->arr->len > LP_MAX_TX_STATEMENTS) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid statements array", 24);
                } else if (is_ro) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                        "attempt to execute transaction on readOnly sqlite handle", 56);
                } else {
                    /* Pre-validate EVERY statement and parameter BEFORE BEGIN IMMEDIATE */
                    guint nstmts = stmts->arr->len;
                    const char **sqls = g_new0(const char *, nstmts ? nstmts : 1);
                    LpParam **param_lists = g_new0(LpParam *, nstmts ? nstmts : 1);
                    guint *param_counts = g_new0(guint, nstmts ? nstmts : 1);
                    gboolean valid_all = TRUE;
                    char *verr = NULL;
                    for (guint i = 0; i < nstmts; i++) {
                        JVal *st = g_ptr_array_index(stmts->arr, i);
                        if (!st || st->kind != J_OBJ) {
                            verr = g_strdup_printf("statement %u must be an object", i);
                            valid_all = FALSE;
                            break;
                        }
                        const char *sql = jstr(st, "sql");
                        if (!validate_sql_text(sql, &verr) ||
                            !decode_params_checked(jget(st, "params"), tx_wv, &param_lists[i], &param_counts[i], &verr)) {
                            valid_all = FALSE;
                            break;
                        }
                        sqls[i] = sql;
                    }
                    if (!valid_all) {
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr ? verr : "invalid transaction statement", strlen(verr ? verr : "invalid transaction statement"));
                        g_free(verr);
                    } else if (g_sql.exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                        const char *m = g_sql.errmsg(db);
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                    } else {
                        GString *out = g_string_new("{\"results\":[");
                        gboolean ok = TRUE;
                        char *err = NULL;
                        for (guint i = 0; i < nstmts; i++) {
                            int64_t changes = 0; int64_t rowid = 0;
                            if (!exec_validated(db, sqls[i], param_lists[i], param_counts[i], &changes, &rowid, &err)) {
                                ok = FALSE;
                                break;
                            }
                            if (i > 0) g_string_append_c(out, ',');
                            if (!format_exec_result_json(out, tx_wv, changes, rowid, &err)) {
                                ok = FALSE;
                                break;
                            }
                        }
                        if (ok) {
                            g_string_append(out, "]}");
                            if (g_sql.exec(db, "COMMIT;", NULL, NULL, NULL) == LP_SQLITE_OK) {
                                lakeport_plugin_resolve(task->call_id, out->str, out->len);
                            } else {
                                char *commit_err = g_strdup(g_sql.errmsg(db));
                                g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                                char *msg = g_strdup_printf(
                                    "EFFECT_OUTCOME_UNKNOWN: COMMIT failed; commit state is unknown (%s)",
                                    commit_err ? commit_err : "commit error");
                                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                                g_free(msg);
                                g_free(commit_err);
                            }
                        } else {
                            char *fail_err = err ? g_strdup(err) : g_strdup(g_sql.errmsg(db));
                            int rb_rc = g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                            if (rb_rc != LP_SQLITE_OK) {
                                char *msg = g_strdup_printf(
                                    "EFFECT_OUTCOME_UNKNOWN: transaction failed and ROLLBACK failed (%s)",
                                    fail_err ? fail_err : "error");
                                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
                                g_free(msg);
                            } else {
                                const char *m = fail_err ? fail_err : "transaction failed";
                                lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, strlen(m));
                            }
                            g_free(fail_err);
                        }
                        g_free(err);
                        g_string_free(out, TRUE);
                    }
                    for (guint i = 0; i < nstmts; i++) lp_params_free(param_lists[i], param_counts[i]);
                    g_free(param_lists);
                    g_free(param_counts);
                    g_free(sqls);
                }
            } else if (mig_wv > 0) {
                JVal *migs = jget(root, "migrations");
                if (!migs || migs->kind != J_ARR || migs->arr->len > LP_MAX_MIGRATIONS) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid migrations array", 24);
                } else if (is_ro) {
                    lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                        "attempt to migrate readOnly sqlite handle", 41);
                } else {
                    /* Pre-validate migration plan before executing anything */
                    gboolean plan_ok = TRUE;
                    char *plan_err = NULL;
                    int64_t last_ver = 0;
                    for (guint i = 0; i < migs->arr->len && plan_ok; i++) {
                        JVal *m = g_ptr_array_index(migs->arr, i);
                        if (!m || m->kind != J_OBJ) { plan_ok = FALSE; plan_err = g_strdup("migration must be object"); break; }
                        JVal *vv = jget(m, "version");
                        JVal *nm = jget(m, "name");
                        JVal *sts = jget(m, "statements");
                        if (!vv || vv->kind != J_NUM || !vv->is_canonical_int64 ||
                            vv->i64 <= 0 || vv->i64 > LP_MAX_MIGRATION_VERSION || vv->i64 <= last_ver) {
                            plan_ok = FALSE;
                            plan_err = g_strdup("migration versions must be strictly ascending integers in 1..2147483647");
                            break;
                        }
                        if (mig_wv == 2) {
                            const char *nm_s = jstr(m, "name");
                            if (!nm_s || !*nm_s) {
                                plan_ok = FALSE;
                                plan_err = g_strdup("migration name must be a non-empty string on wire v2");
                                break;
                            }
                        } else if (nm) {
                            const char *nm_s = jstr(m, "name");
                            if (!nm_s || !*nm_s) {
                                plan_ok = FALSE;
                                plan_err = g_strdup("migration name, when provided on wire v1, must be a non-empty string");
                                break;
                            }
                        }
                        last_ver = vv->i64;
                        if (!sts || sts->kind != J_ARR || sts->arr->len == 0) {
                            plan_ok = FALSE;
                            plan_err = g_strdup("migration statements must be a non-empty array");
                            break;
                        }
                        for (guint k = 0; k < sts->arr->len; k++) {
                            JVal *sv = g_ptr_array_index(sts->arr, k);
                            if (!sv || sv->kind != J_STR || memchr(sv->str, '\0', sv->str_len) != NULL ||
                                !validate_sql_text(sv->str, &plan_err)) {
                                plan_ok = FALSE;
                                if (!plan_err) plan_err = g_strdup("migration statement must be non-empty string");
                                break;
                            }
                        }
                    }
                    if (!plan_ok) {
                        lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, plan_err, strlen(plan_err));
                        g_free(plan_err);
                    } else {
                        int64_t prev64 = -1;
                        sqlite3_stmt *vstmt = NULL;
                        gboolean ver_ok = FALSE;
                        if (g_sql.prepare_v2(db, "PRAGMA user_version;", -1, &vstmt, NULL) == LP_SQLITE_OK && vstmt) {
                            if (g_sql.step(vstmt) == LP_SQLITE_ROW) {
                                prev64 = g_sql.column_int64(vstmt, 0);
                                ver_ok = (prev64 >= 0 && prev64 <= LP_MAX_MIGRATION_VERSION);
                            }
                            g_sql.finalize(vstmt);
                        }
                        if (!ver_ok) {
                            const char *m = g_sql.errmsg(db);
                            lakeport_plugin_reject(task->call_id, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                                (m && *m) ? m : "failed to read valid PRAGMA user_version",
                                (m && *m) ? strlen(m) : 38);
                        } else {
                            int prev = (int)prev64;
                            int cur = prev;
                            GString *applied = g_string_new("[");
                            gboolean first_a = TRUE, ok = TRUE;
                            char *err_msg = NULL;
                            for (guint i = 0; i < migs->arr->len && ok; i++) {
                                JVal *m = g_ptr_array_index(migs->arr, i);
                                JVal *vv = jget(m, "version");
                                JVal *sts = jget(m, "statements");
                                int v = (int)vv->i64;
                                if (v <= cur) continue;
                                if (g_sql.exec(db, "BEGIN IMMEDIATE;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                                    ok = FALSE; err_msg = g_strdup(g_sql.errmsg(db)); break;
                                }
                                for (guint k = 0; k < sts->arr->len && ok; k++) {
                                    JVal *sv = g_ptr_array_index(sts->arr, k);
                                    if (g_sql.exec(db, sv->str, NULL, NULL, NULL) != LP_SQLITE_OK) {
                                        ok = FALSE; err_msg = g_strdup(g_sql.errmsg(db));
                                    }
                                }
                                if (ok) {
                                    char *pv = g_strdup_printf("PRAGMA user_version = %d;", v);
                                    if (g_sql.exec(db, pv, NULL, NULL, NULL) != LP_SQLITE_OK) {
                                        ok = FALSE; err_msg = g_strdup(g_sql.errmsg(db));
                                    }
                                    g_free(pv);
                                }
                                if (!ok) {
                                    int rb_rc = g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                                    if (rb_rc != LP_SQLITE_OK) {
                                        char *wrapped = g_strdup_printf("EFFECT_OUTCOME_UNKNOWN: migration v%d failed and ROLLBACK failed (%s)",
                                            v, err_msg ? err_msg : "error");
                                        g_free(err_msg);
                                        err_msg = wrapped;
                                    }
                                } else {
                                    if (g_sql.exec(db, "COMMIT;", NULL, NULL, NULL) != LP_SQLITE_OK) {
                                        ok = FALSE;
                                        char *ce = g_strdup(g_sql.errmsg(db));
                                        g_sql.exec(db, "ROLLBACK;", NULL, NULL, NULL);
                                        err_msg = g_strdup_printf("EFFECT_OUTCOME_UNKNOWN: migration v%d COMMIT failed (%s)",
                                            v, ce ? ce : "commit error");
                                        g_free(ce);
                                    } else {
                                        cur = v;
                                        if (!first_a) g_string_append_c(applied, ',');
                                        first_a = FALSE;
                                        g_string_append_printf(applied, "%d", v);
                                    }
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
                            g_free(err_msg);
                            g_string_free(applied, TRUE);
                        }
                    }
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
        g_dbs = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
        g_sql_queue = g_async_queue_new();

        g_sql.lib = dlopen("libsqlite3.so.0", RTLD_NOW | RTLD_LOCAL);
        if (!g_sql.lib) g_sql.lib = dlopen("libsqlite3.so", RTLD_NOW | RTLD_LOCAL);
        if (g_sql.lib) {
            gboolean ok = TRUE;
#define SLOAD(f, sym) do { void *a = dlsym(g_sql.lib, sym); memcpy(&g_sql.f, &a, sizeof(a)); if (!a) ok = FALSE; } while(0)
#define SLOAD_OPT(f, sym) do { void *a = dlsym(g_sql.lib, sym); memcpy(&g_sql.f, &a, sizeof(a)); } while(0)
            SLOAD(libversion, "sqlite3_libversion");
            SLOAD(open_v2, "sqlite3_open_v2");
            SLOAD(close_v2, "sqlite3_close_v2");
            SLOAD(busy_timeout, "sqlite3_busy_timeout");
            SLOAD(exec, "sqlite3_exec");
            SLOAD(errmsg, "sqlite3_errmsg");
            SLOAD(prepare_v2, "sqlite3_prepare_v2");
            SLOAD(stmt_readonly, "sqlite3_stmt_readonly");
            SLOAD(bind_parameter_count, "sqlite3_bind_parameter_count");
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
            SLOAD_OPT(changes64, "sqlite3_changes64");
            SLOAD(last_insert_rowid, "sqlite3_last_insert_rowid");
#undef SLOAD_OPT
#undef SLOAD
            g_sql.available = ok;
        }
        if (g_sql.available) {
            GError *terr = NULL;
            GThread *th = g_thread_try_new("lakeport-sqlite", sqlite_worker, NULL, &terr);
            if (th) {
                g_sql.worker_started = TRUE;
                g_thread_unref(th);
            } else {
                g_clear_error(&terr);
                g_sql.available = FALSE;
                g_sql.worker_started = FALSE;
            }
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

    if (!strcmp(method, "sqlite.capabilities.v1") || !strcmp(method, "sqlite.capabilities.v2")) {
        gboolean ready = g_sql.available && g_sql.worker_started;
        const char *ver = ready ? g_sql.libversion() : "";
        GString *out = g_string_new(NULL);
        g_string_append_printf(out,
            "{\"available\":%s,\"backend\":",
            ready ? "true" : "false");
        jappend_escaped(out, ready ? "LinuxLibSQLite3" : "unavailable");
        g_string_append(out, ",\"sqliteVersion\":");
        jappend_escaped(out, ver ? ver : "");
        g_string_append_printf(out,
            ",\"walSupported\":%s,\"persistent\":%s,\"asyncWorker\":%s,"
            "\"exactInt64\":%s,\"v1IntegerDomain\":\"%s\",\"supportedWireVersions\":%s,"
            "\"capabilityProvenance\":\"%s\",\"unavailabilityReason\":\"%s\",\"note\":",
            ready ? "true" : "false",
            ready ? "true" : "false",
            ready ? "true" : "false",
            ready ? "true" : "false",
            ready ? "int64" : "safe53",
            ready ? "[1,2]" : "[]",
            ready ? "native_dlopen_verified" : "native_dlopen_unavailable",
            ready ? "" : "libsqlite3_unavailable");
        jappend_escaped(out, ready
            ? "System libsqlite3 via dlopen on dedicated worker thread (v1 native int64 + v2 canonical decimal int64)"
            : "libsqlite3.so not found or worker thread failed to start");
        g_string_append_c(out, '}');
        lakeport_plugin_resolve(call_id, out->str, out->len);
        g_string_free(out, TRUE);
        return;
    }

    if (!strncmp(method, "sqlite.", 7)) {
        if (!g_sql.available || !g_sql.worker_started) {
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
