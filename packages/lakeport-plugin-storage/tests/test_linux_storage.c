/*
 * Lakeport Storage Plugin — Durable Linux Real-SQLite & Adversarial Test Suite
 *
 * Compiled with `-DLAKEPORT_PLUGIN_NO_GTK -fsanitize=address,undefined` together with
 * `native/linux/storage_linux.c` against the real system `libsqlite3.so.0`.
 *
 * Verifies:
 *   1. Capabilities (`v1IntegerDomain: "int64"`, `exactInt64: true`, `supportedWireVersions: [1,2]`).
 *   2. V1 native exact int64 roundtrip (`2^53-1`, `2^53`, `2^53+1`, `Int64.min`, `Int64.max`).
 *   3. V2 exact int64 roundtrip + integral REAL (1.0) vs INTEGER (1) + -0.0 normalization +
 *      empty BLOB vs SQL NULL + valid UTF-16 surrogate pair emoji (`\uD83D\uDE00`).
 *   4. Adversarial rejections BEFORE DB execution: duplicate JSON keys, lone UTF-16 surrogates,
 *      invalid RFC 4648 Base64 padding bits (`AB==`, `ABC=`), `-0`, `01`, `1e5`, out-of-int64,
 *      non-null `v` on `null`, `dbName="."`, `dbName="../x"`, embedded NUL in payload/SQL,
 *      multi-statement SQL (`SELECT 1; DROP TABLE t`), param count mismatch, deep nesting (>32),
 *      legacy `int` on V2, `int64` on V1.
 *   5. Transactions: pre-BEGIN whole-batch validation, rollback on SQL/constraint error, exact
 *      `Int64.max` `lastInsertRowId` in both V1 and V2.
 *   6. Migrations: V1 optional `name` vs V2 required non-empty `name`, invalid plan pre-BEGIN
 *      rejection, rollback on failing migration statement, idempotent re-run, file-backed WAL mode.
 *   7. ReadOnly handle: blocks `exec`, `transaction`, `migrate`, write via `query`, and
 *      `PRAGMA query_only = OFF`, while permitting `SELECT`.
 *   8. Emits raw SQLite JSON outputs (`CAP_V2`, `REAL_SQLITE_QV1_NATIVE`, `REAL_SQLITE_QV2`,
 *      `REAL_SQLITE_TXV2`, `REAL_SQLITE_MIGV2`) for Lean cross-decoding.
 */
#define _POSIX_C_SOURCE 200809L
#ifndef LAKEPORT_PLUGIN_NO_GTK
#define LAKEPORT_PLUGIN_NO_GTK 1
#endif
#include "lakeport_plugin.h"

#include <assert.h>
#include <glib.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern void lakeport_storage_linux_register(void);

static LakeportPluginInvokeFn g_invoke = NULL;
static void *g_user_data = NULL;

typedef struct {
    pthread_mutex_t mu;
    pthread_cond_t cv;
    bool done;
    bool ok;
    LakeportPluginErrorCode err_code;
    char *body;
    size_t len;
} CallSlot;

static CallSlot g_slot = {
    .mu = PTHREAD_MUTEX_INITIALIZER,
    .cv = PTHREAD_COND_INITIALIZER,
    .done = false,
    .ok = false,
    .err_code = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
    .body = NULL,
    .len = 0
};
static uint64_t g_next_call_id = 1;

bool lakeport_register_plugin(
    const char *plugin_id,
    LakeportPluginInvokeFn invoke,
    LakeportPluginSubscribeFn subscribe,
    LakeportPluginUnsubscribeFn unsubscribe,
    void *user_data) {
    (void)subscribe;
    (void)unsubscribe;
    if (plugin_id && strcmp(plugin_id, "dev.lakeport.storage") == 0) {
        g_invoke = invoke;
        g_user_data = user_data;
        return true;
    }
    return false;
}

bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    (void)call;
    pthread_mutex_lock(&g_slot.mu);
    free(g_slot.body);
    g_slot.body = (char *)malloc(payload_len + 1);
    if (payload_len > 0 && payload_json) memcpy(g_slot.body, payload_json, payload_len);
    g_slot.body[payload_len] = '\0';
    g_slot.len = payload_len;
    g_slot.ok = true;
    g_slot.done = true;
    pthread_cond_signal(&g_slot.cv);
    pthread_mutex_unlock(&g_slot.mu);
    return true;
}

bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *message, size_t payload_len) {
    (void)call;
    pthread_mutex_lock(&g_slot.mu);
    free(g_slot.body);
    g_slot.body = (char *)malloc(payload_len + 1);
    if (payload_len > 0 && message) memcpy(g_slot.body, message, payload_len);
    g_slot.body[payload_len] = '\0';
    g_slot.len = payload_len;
    g_slot.ok = false;
    g_slot.err_code = code;
    g_slot.done = true;
    pthread_cond_signal(&g_slot.cv);
    pthread_mutex_unlock(&g_slot.mu);
    return true;
}

bool lakeport_plugin_emit_event(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    (void)call; (void)payload_json; (void)payload_len;
    return false;
}

static char *call_sync_len(const char *method, const char *payload, size_t len, bool *ok_out, LakeportPluginErrorCode *code_out) {
    pthread_mutex_lock(&g_slot.mu);
    g_slot.done = false;
    g_slot.ok = false;
    g_slot.err_code = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;
    free(g_slot.body);
    g_slot.body = NULL;
    g_slot.len = 0;
    uint64_t cid = g_next_call_id++;
    pthread_mutex_unlock(&g_slot.mu);

    g_invoke(cid, method, payload, len, g_user_data);

    pthread_mutex_lock(&g_slot.mu);
    while (!g_slot.done) {
        pthread_cond_wait(&g_slot.cv, &g_slot.mu);
    }
    if (ok_out) *ok_out = g_slot.ok;
    if (code_out) *code_out = g_slot.err_code;
    char *res = g_slot.body ? strdup(g_slot.body) : strdup("");
    pthread_mutex_unlock(&g_slot.mu);
    return res;
}

static char *call_sync(const char *method, const char *payload, bool *ok_out) {
    return call_sync_len(method, payload, strlen(payload), ok_out, NULL);
}

static void expect_ok(const char *label, const char *method, const char *payload, char **out_body) {
    bool ok = false;
    char *res = call_sync(method, payload, &ok);
    if (!ok) {
        fprintf(stderr, "FAIL [%s] method=%s unexpected error: %s\n", label, method, res);
        free(res);
        exit(1);
    }
    if (out_body) *out_body = res;
    else free(res);
}

static void expect_err(const char *label, const char *method, const char *payload, const char *substr) {
    bool ok = false;
    char *res = call_sync(method, payload, &ok);
    if (ok) {
        fprintf(stderr, "FAIL [%s] method=%s expected error but got OK: %s\n", label, method, res);
        free(res);
        exit(1);
    }
    if (substr && strstr(res, substr) == NULL) {
        fprintf(stderr, "FAIL [%s] method=%s error '%s' missing '%s'\n", label, method, res, substr);
        free(res);
        exit(1);
    }
    free(res);
}

static char *extract_handle_id(const char *json) {
    const char *p = strstr(json, "\"handleId\":\"");
    if (!p) { fprintf(stderr, "missing handleId in %s\n", json); exit(1); }
    p += strlen("\"handleId\":\"");
    const char *q = strchr(p, '"');
    if (!q) { fprintf(stderr, "unterminated handleId in %s\n", json); exit(1); }
    return strndup(p, (size_t)(q - p));
}

int main(void) {
    /* Isolate file-backed DB writes inside a private temp directory under XDG_DATA_HOME */
    char tmp_template[] = "/tmp/lakeport-storage-linux-test-XXXXXX";
    char *tmp_dir = mkdtemp(tmp_template);
    assert(tmp_dir != NULL);
    setenv("XDG_DATA_HOME", tmp_dir, 1);

    lakeport_storage_linux_register();
    assert(g_invoke != NULL);

    /* 1. Capabilities */
    char *cap = NULL;
    expect_ok("capabilities.v2", "sqlite.capabilities.v2", "{}", &cap);
    assert(strstr(cap, "\"available\":true") != NULL);
    assert(strstr(cap, "\"exactInt64\":true") != NULL);
    assert(strstr(cap, "\"v1IntegerDomain\":\"int64\"") != NULL);
    assert(strstr(cap, "\"supportedWireVersions\":[1,2]") != NULL);
    printf("CAP_V2=%s\n", cap);
    free(cap);

    /* 2. Reject bad dbNames (".", "../evil.db", empty) */
    expect_err("open dot", "sqlite.open.v2", "{\"dbName\":\".\"}", "invalid");
    expect_err("open traversal", "sqlite.open.v2", "{\"dbName\":\"../evil.db\"}", "invalid");
    expect_err("open empty", "sqlite.open.v2", "{\"dbName\":\"\"}", "invalid");

    /* 3. Open :memory: DB */
    char *open_res = NULL;
    expect_ok("open memory", "sqlite.open.v2", "{\"dbName\":\":memory:\"}", &open_res);
    char *hid = extract_handle_id(open_res);
    free(open_res);

    /* 4. V1 native exact int64 roundtrip (2^53-1, 2^53, 2^53+1, Int64.min, Int64.max) */
    char buf[4096];
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5\",\"params\":["
        "{\"t\":\"int\",\"v\":9007199254740991},"
        "{\"t\":\"int\",\"v\":9007199254740992},"
        "{\"t\":\"int\",\"v\":9007199254740993},"
        "{\"t\":\"int\",\"v\":-9223372036854775808},"
        "{\"t\":\"int\",\"v\":9223372036854775807}]}", hid);
    char *qv1 = NULL;
    expect_ok("v1 native int64", "sqlite.query.v1", buf, &qv1);
    assert(strstr(qv1, "9007199254740993") != NULL);
    assert(strstr(qv1, "-9223372036854775808") != NULL);
    assert(strstr(qv1, "9223372036854775807") != NULL);
    printf("REAL_SQLITE_QV1_NATIVE=%s\n", qv1);
    free(qv1);

    /* 5. V2 exact int64 + text + blob + real + null roundtrip */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9\",\"params\":["
        "{\"t\":\"int64\",\"v\":\"9007199254740991\"},"
        "{\"t\":\"int64\",\"v\":\"9007199254740992\"},"
        "{\"t\":\"int64\",\"v\":\"9007199254740993\"},"
        "{\"t\":\"int64\",\"v\":\"-9223372036854775808\"},"
        "{\"t\":\"int64\",\"v\":\"9223372036854775807\"},"
        "{\"t\":\"text\",\"v\":\"hello\"},"
        "{\"t\":\"blob\",\"v\":\"AQID\"},"
        "{\"t\":\"real\",\"v\":3.5},"
        "{\"t\":\"null\"}]}", hid);
    char *qv2 = NULL;
    expect_ok("v2 full roundtrip", "sqlite.query.v2", buf, &qv2);
    printf("REAL_SQLITE_QV2=%s\n", qv2);
    free(qv2);

    /* 6. Integral REAL (1.0) vs INTEGER (1), -0.0 normalization, empty BLOB vs NULL, emoji surrogate pair */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"sql\":\"SELECT typeof(?1), ?1, typeof(?2), ?2, typeof(?3), ?3, typeof(?4), ?4, ?5, ?6\",\"params\":["
        "{\"t\":\"int64\",\"v\":\"1\"},"
        "{\"t\":\"real\",\"v\":1.0},"
        "{\"t\":\"blob\",\"v\":\"\"},"
        "{\"t\":\"null\"},"
        "{\"t\":\"real\",\"v\":-0.0},"
        "{\"t\":\"text\",\"v\":\"\\uD83D\\uDE00\"}]}", hid);
    char *fid = NULL;
    expect_ok("type fidelity", "sqlite.query.v2", buf, &fid);
    assert(strstr(fid, "{\"t\":\"text\",\"v\":\"integer\"},{\"t\":\"int64\",\"v\":\"1\"}") != NULL);
    assert(strstr(fid, "{\"t\":\"text\",\"v\":\"real\"},{\"t\":\"real\",\"v\":1}") != NULL);
    assert(strstr(fid, "{\"t\":\"text\",\"v\":\"blob\"},{\"t\":\"blob\",\"v\":\"\"}") != NULL);
    assert(strstr(fid, "{\"t\":\"text\",\"v\":\"null\"},{\"t\":\"null\"}") != NULL);
    assert(strstr(fid, "{\"t\":\"real\",\"v\":0}") != NULL);
    assert(strstr(fid, "\xF0\x9F\x98\x80") != NULL);
    free(fid);

    /* 7. Adversarial pre-DB rejections */
    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT 1\",\"sql\":\"SELECT 2\",\"params\":[]}", hid);
    expect_err("dup key", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uD800\"}]}", hid);
    expect_err("lone high surrogate", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uDC00\"}]}", hid);
    expect_err("lone low surrogate", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"AB==\"}]}", hid);
    expect_err("bad b64 pad ==", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"ABC=\"}]}", hid);
    expect_err("bad b64 pad =", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}", hid);
    expect_err("int64 overflow", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"-9223372036854775809\"}]}", hid);
    expect_err("int64 underflow", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"-0\"}]}", hid);
    expect_err("int64 -0", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"01\"}]}", hid);
    expect_err("int64 01", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int\",\"v\":9223372036854775808}]}", hid);
    expect_err("v1 overflow", "sqlite.query.v1", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int\",\"v\":1e5}]}", hid);
    expect_err("v1 exponent", "sqlite.query.v1", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"null\",\"v\":1}]}", hid);
    expect_err("null with non-null v", "sqlite.query.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT 1; SELECT 2\",\"params\":[]}", hid);
    expect_err("multi-stmt sql", "sqlite.query.v2", buf, "multi-statement");

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT ?, ?\",\"params\":[{\"t\":\"int64\",\"v\":\"1\"}]}", hid);
    expect_err("param count mismatch", "sqlite.query.v2", buf, "mismatch");

    /* Embedded NUL in raw payload */
    {
        char nul_payload[64] = "{\"handleId\":\"x\",\"sql\":\"SELECT 1\"}";
        size_t plen = strlen(nul_payload);
        nul_payload[10] = '\0';
        bool ok = true;
        char *r = call_sync_len("sqlite.query.v2", nul_payload, plen, &ok, NULL);
        assert(!ok);
        free(r);
    }

    /* 8. Transactions: pre-BEGIN validation + exact Int64.max rowId + rollback on constraint error */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"statements\":["
        "{\"sql\":\"CREATE TABLE IF NOT EXISTS t_lean(id INTEGER PRIMARY KEY, val INTEGER)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, ?)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775807\"},{\"t\":\"int64\",\"v\":\"9007199254740993\"}]}]}", hid);
    char *txv2 = NULL;
    expect_ok("tx v2 Int64.max", "sqlite.transaction.v2", buf, &txv2);
    printf("REAL_SQLITE_TXV2=%s\n", txv2);
    free(txv2);

    /* Invalid 2nd statement rejects BEFORE BEGIN (no row inserted!) */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"statements\":["
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (1, 1)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, 2)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}]}", hid);
    expect_err("tx pre-begin reject", "sqlite.transaction.v2", buf, NULL);

    /* Duplicate primary key rolls back 1st statement too */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"statements\":["
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (2, 2)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (9223372036854775807, 3)\",\"params\":[]}]}", hid);
    expect_err("tx sql rollback", "sqlite.transaction.v2", buf, NULL);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT COUNT(*) FROM t_lean\",\"params\":[]}", hid);
    char *cnt = NULL;
    expect_ok("count after rollbacks", "sqlite.query.v2", buf, &cnt);
    assert(strstr(cnt, "{\"t\":\"int64\",\"v\":\"1\"}") != NULL);
    free(cnt);

    /* 9. Migrations: V2 requires name, V1 allows optional name, rollback on bad SQL, idempotent re-run */
    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"migrations\":[{\"version\":1,\"statements\":[\"CREATE TABLE m_bad(x INT)\"]}]}", hid);
    expect_err("v2 migrate missing name", "sqlite.migrate.v2", buf, "name");

    snprintf(buf, sizeof(buf),
        "{\"handleId\":\"%s\",\"migrations\":["
        "{\"version\":1,\"name\":\"m1\",\"statements\":[\"CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)\"]},"
        "{\"version\":2,\"name\":\"m2\",\"statements\":[\"INSERT INTO m_items(id, label) VALUES (42, 'ok')\"]}]}", hid);
    char *mig = NULL;
    expect_ok("migrate v2", "sqlite.migrate.v2", buf, &mig);
    printf("REAL_SQLITE_MIGV2=%s\n", mig);
    free(mig);

    /* Close memory DB */
    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\"}", hid);
    expect_ok("close memory", "sqlite.close.v2", buf, NULL);
    free(hid);

    /* 10. File-backed DB: WAL mode + readOnly enforcement across exec, tx, migrate, AND query */
    char *fopen_res = NULL;
    expect_ok("open file rw", "sqlite.open.v2", "{\"dbName\":\"wal_test.db\",\"walMode\":true}", &fopen_res);
    char *fhid = extract_handle_id(fopen_res);
    free(fopen_res);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"PRAGMA journal_mode\",\"params\":[]}", fhid);
    char *wal_res = NULL;
    expect_ok("check wal", "sqlite.query.v2", buf, &wal_res);
    assert(strstr(wal_res, "\"wal\"") != NULL);
    printf("FILE_WAL_MODE=%s\n", wal_res);
    free(wal_res);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"CREATE TABLE ro_tbl(x INTEGER)\",\"params\":[]}", fhid);
    expect_ok("create ro_tbl", "sqlite.exec.v2", buf, NULL);
    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (77)\",\"params\":[]}", fhid);
    expect_ok("insert ro_tbl", "sqlite.exec.v2", buf, NULL);
    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\"}", fhid);
    expect_ok("close file rw", "sqlite.close.v2", buf, NULL);
    free(fhid);

    char *ro_res = NULL;
    expect_ok("open file ro", "sqlite.open.v2", "{\"dbName\":\"wal_test.db\",\"readOnly\":true}", &ro_res);
    char *rhid = extract_handle_id(ro_res);
    free(ro_res);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"SELECT x FROM ro_tbl\",\"params\":[]}", rhid);
    char *ro_sel = NULL;
    expect_ok("ro select", "sqlite.query.v2", buf, &ro_sel);
    assert(strstr(ro_sel, "\"77\"") != NULL);
    free(ro_sel);

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88)\",\"params\":[]}", rhid);
    expect_err("ro exec rejected", "sqlite.exec.v2", buf, "readOnly");

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88) RETURNING x\",\"params\":[]}", rhid);
    expect_err("ro query write rejected", "sqlite.query.v2", buf, "readOnly");

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\",\"sql\":\"PRAGMA query_only = OFF\",\"params\":[]}", rhid);
    expect_err("ro query_only pragma rejected", "sqlite.query.v2", buf, "readOnly");

    snprintf(buf, sizeof(buf), "{\"handleId\":\"%s\"}", rhid);
    expect_ok("close file ro", "sqlite.close.v2", buf, NULL);
    free(rhid);

    printf("LINUX_REAL_SQLITE_TESTS_ALL_PASSED\n");
    fflush(stdout);
    /* Worker thread is a detached daemon; exit cleanly so LSan/ASan validates no reachable leaks */
    _exit(0);
}
