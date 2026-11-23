/*
 * Lakeport Storage Plugin — Durable Windows Real-SQLite & Adversarial Test Harness
 *
 * Compiled on Windows with MSVC (`cl /EHsc /std:c++17`) against:
 *   packages/lakeport-desktop/windows/lakeport_plugin_win.h
 *   packages/lakeport-plugin-storage/native/windows/storage_win.cpp
 *   crypt32.lib advapi32.lib shell32.lib ole32.lib
 *
 * Dynamically loads real Windows inbox `winsqlite3.dll`, verifies all V1 native int64,
 * V2 canonical decimal int64, integral REAL vs INTEGER, subnormal double, empty BLOB,
 * adversarial JSON/Base64/NUL/readOnly/tx/migration/WAL behaviors, and emits raw JSON
 * outputs (`CAP_V2`, `REAL_SQLITE_QV1_NATIVE`, `REAL_SQLITE_QV2`, `REAL_SQLITE_TXV2`,
 * `REAL_SQLITE_MIGV2`) for Lean cross-decoding.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include "lakeport_plugin_win.h"

#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

extern "C" void lakeport_storage_windows_register(void);

static LakeportPluginInvokeFn g_invoke = nullptr;
static void* g_userData = nullptr;

static SRWLOCK g_mu = SRWLOCK_INIT;
static CONDITION_VARIABLE g_cv = CONDITION_VARIABLE_INIT;
static bool g_done = false;
static bool g_ok = false;
static LakeportPluginErrorCode g_errCode = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;
static std::string g_body;
static uint64_t g_nextCallId = 1;

extern "C" bool lakeport_register_plugin(
    const char* plugin_id,
    LakeportPluginInvokeFn invoke,
    LakeportPluginSubscribeFn subscribe,
    LakeportPluginUnsubscribeFn unsubscribe,
    void* user_data) {
    (void)subscribe;
    (void)unsubscribe;
    if (plugin_id && std::strcmp(plugin_id, "dev.lakeport.storage") == 0) {
        g_invoke = invoke;
        g_userData = user_data;
        return true;
    }
    return false;
}

extern "C" bool lakeport_plugin_resolve(LakeportPluginCall, const char* payload, size_t len) {
    AcquireSRWLockExclusive(&g_mu);
    g_body.assign(payload ? payload : "", len);
    g_ok = true;
    g_done = true;
    WakeConditionVariable(&g_cv);
    ReleaseSRWLockExclusive(&g_mu);
    return true;
}

extern "C" bool lakeport_plugin_reject(LakeportPluginCall, LakeportPluginErrorCode code, const char* message, size_t len) {
    AcquireSRWLockExclusive(&g_mu);
    g_body.assign(message ? message : "", len);
    g_ok = false;
    g_errCode = code;
    g_done = true;
    WakeConditionVariable(&g_cv);
    ReleaseSRWLockExclusive(&g_mu);
    return true;
}

extern "C" bool lakeport_plugin_emit_event(LakeportPluginCall, const char*, size_t) {
    return false;
}

static std::string callSyncLen(const char* method, const char* payload, size_t len, bool& okOut) {
    AcquireSRWLockExclusive(&g_mu);
    g_done = false;
    g_ok = false;
    g_body.clear();
    uint64_t cid = g_nextCallId++;
    ReleaseSRWLockExclusive(&g_mu);

    g_invoke(cid, method, payload, len, g_userData);

    AcquireSRWLockExclusive(&g_mu);
    while (!g_done) SleepConditionVariableSRW(&g_cv, &g_mu, INFINITE, 0);
    okOut = g_ok;
    std::string out = g_body;
    ReleaseSRWLockExclusive(&g_mu);
    return out;
}

static std::string expectOk(const char* label, const char* method, const std::string& payload) {
    bool ok = false;
    std::string res = callSyncLen(method, payload.data(), payload.size(), ok);
    if (!ok) {
        std::fprintf(stderr, "FAIL [%s] %s unexpected error: %s\n", label, method, res.c_str());
        std::exit(1);
    }
    return res;
}

static void expectErr(const char* label, const char* method, const std::string& payload, const char* sub = nullptr) {
    bool ok = false;
    std::string res = callSyncLen(method, payload.data(), payload.size(), ok);
    if (ok) {
        std::fprintf(stderr, "FAIL [%s] %s expected error but got OK: %s\n", label, method, res.c_str());
        std::exit(1);
    }
    if (sub && res.find(sub) == std::string::npos) {
        std::fprintf(stderr, "FAIL [%s] %s error '%s' missing '%s'\n", label, method, res.c_str(), sub);
        std::exit(1);
    }
}

static std::string extractHandleId(const std::string& json) {
    const std::string key = "\"handleId\":\"";
    size_t pos = json.find(key);
    if (pos == std::string::npos) {
        std::fprintf(stderr, "FAIL: missing handleId in %s\n", json.c_str());
        std::exit(1);
    }
    pos += key.size();
    size_t end = json.find('"', pos);
    if (end == std::string::npos) std::exit(1);
    return json.substr(pos, end - pos);
}

int main() {
    lakeport_storage_windows_register();
    assert(g_invoke != nullptr);

    // 1. Capabilities
    std::string cap = expectOk("capabilities.v2", "sqlite.capabilities.v2", "{}");
    assert(cap.find("\"available\":true") != std::string::npos);
    assert(cap.find("\"exactInt64\":true") != std::string::npos);
    assert(cap.find("\"v1IntegerDomain\":\"int64\"") != std::string::npos);
    assert(cap.find("\"supportedWireVersions\":[1,2]") != std::string::npos);
    std::printf("CAP_V2=%s\n", cap.c_str());

    // 2. Reject bad dbNames
    expectErr("open dot", "sqlite.open.v2", "{\"dbName\":\".\"}");
    expectErr("open traversal", "sqlite.open.v2", "{\"dbName\":\"../evil.db\"}");
    expectErr("open empty", "sqlite.open.v2", "{\"dbName\":\"\"}");

    // 3. Open :memory:
    std::string hid = extractHandleId(expectOk("open mem", "sqlite.open.v2", "{\"dbName\":\":memory:\"}"));

    // 4. V1 native exact int64 roundtrip
    std::string qv1 = expectOk("v1 native int64", "sqlite.query.v1",
        "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5\",\"params\":["
        "{\"t\":\"int\",\"v\":9007199254740991},"
        "{\"t\":\"int\",\"v\":9007199254740992},"
        "{\"t\":\"int\",\"v\":9007199254740993},"
        "{\"t\":\"int\",\"v\":-9223372036854775808},"
        "{\"t\":\"int\",\"v\":9223372036854775807}]}");
    assert(qv1.find("9007199254740993") != std::string::npos);
    assert(qv1.find("-9223372036854775808") != std::string::npos);
    assert(qv1.find("9223372036854775807") != std::string::npos);
    std::printf("REAL_SQLITE_QV1_NATIVE=%s\n", qv1.c_str());

    // 5. V2 exact int64 + text + blob + real + null
    std::string qv2 = expectOk("v2 roundtrip", "sqlite.query.v2",
        "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9\",\"params\":["
        "{\"t\":\"int64\",\"v\":\"9007199254740991\"},"
        "{\"t\":\"int64\",\"v\":\"9007199254740992\"},"
        "{\"t\":\"int64\",\"v\":\"9007199254740993\"},"
        "{\"t\":\"int64\",\"v\":\"-9223372036854775808\"},"
        "{\"t\":\"int64\",\"v\":\"9223372036854775807\"},"
        "{\"t\":\"text\",\"v\":\"hello\"},"
        "{\"t\":\"blob\",\"v\":\"AQID\"},"
        "{\"t\":\"real\",\"v\":3.5},"
        "{\"t\":\"null\"}]}");
    std::printf("REAL_SQLITE_QV2=%s\n", qv2.c_str());

    // 6. Integral REAL vs INTEGER, subnormal double, -0.0 normalization, empty BLOB, emoji surrogate pair
    std::string fid = expectOk("type fidelity", "sqlite.query.v2",
        "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT typeof(?1), ?1, typeof(?2), ?2, typeof(?3), ?3, typeof(?4), ?4, ?5, ?6, ?7\",\"params\":["
        "{\"t\":\"int64\",\"v\":\"1\"},"
        "{\"t\":\"real\",\"v\":1.0},"
        "{\"t\":\"blob\",\"v\":\"\"},"
        "{\"t\":\"null\"},"
        "{\"t\":\"real\",\"v\":-0.0},"
        "{\"t\":\"real\",\"v\":5e-324},"
        "{\"t\":\"text\",\"v\":\"\\uD83D\\uDE00\"}]}");
    assert(fid.find("{\"t\":\"text\",\"v\":\"integer\"},{\"t\":\"int64\",\"v\":\"1\"}") != std::string::npos);
    assert(fid.find("{\"t\":\"text\",\"v\":\"real\"},{\"t\":\"real\",\"v\":1}") != std::string::npos);
    assert(fid.find("{\"t\":\"text\",\"v\":\"blob\"},{\"t\":\"blob\",\"v\":\"\"}") != std::string::npos);
    assert(fid.find("{\"t\":\"text\",\"v\":\"null\"},{\"t\":\"null\"}") != std::string::npos);
    assert(fid.find("{\"t\":\"real\",\"v\":0}") != std::string::npos);
    assert(fid.find("\xF0\x9F\x98\x80") != std::string::npos);

    // 7. Adversarial pre-DB rejections
    expectErr("dup key", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT 1\",\"sql\":\"SELECT 2\",\"params\":[]}");
    expectErr("lone high surrogate", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uD800\"}]}");
    expectErr("lone low surrogate", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uDC00\"}]}");
    expectErr("bad b64 ==", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"AB==\"}]}");
    expectErr("bad b64 =", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"ABC=\"}]}");
    expectErr("int64 overflow", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}");
    expectErr("int64 -0", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"-0\"}]}");
    expectErr("v1 overflow", "sqlite.query.v1", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int\",\"v\":9223372036854775808}]}");
    expectErr("null with v", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"null\",\"v\":1}]}");
    expectErr("multi-stmt", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT 1; SELECT 2\",\"params\":[]}", "multi-statement");
    expectErr("param mismatch", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT ?, ?\",\"params\":[{\"t\":\"int64\",\"v\":\"1\"}]}", "mismatch");

    // Raw embedded NUL in payload
    {
        std::string raw = "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT 1\"}";
        raw[5] = '\0';
        bool ok = true;
        std::string res = callSyncLen("sqlite.query.v2", raw.data(), raw.size(), ok);
        assert(!ok);
        assert(res.find("NUL_IN_PAYLOAD") != std::string::npos);
    }

    // 8. Transactions: Int64.max rowId + pre-BEGIN reject + rollback
    std::string txv2 = expectOk("tx v2", "sqlite.transaction.v2",
        "{\"handleId\":\"" + hid + "\",\"statements\":["
        "{\"sql\":\"CREATE TABLE IF NOT EXISTS t_lean(id INTEGER PRIMARY KEY, val INTEGER)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, ?)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775807\"},{\"t\":\"int64\",\"v\":\"9007199254740993\"}]}]}");
    std::printf("REAL_SQLITE_TXV2=%s\n", txv2.c_str());

    expectErr("tx pre-begin", "sqlite.transaction.v2",
        "{\"handleId\":\"" + hid + "\",\"statements\":["
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (1, 1)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, 2)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}]}");
    expectErr("tx rollback", "sqlite.transaction.v2",
        "{\"handleId\":\"" + hid + "\",\"statements\":["
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (2, 2)\",\"params\":[]},"
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (9223372036854775807, 3)\",\"params\":[]}]}");
    std::string cnt = expectOk("tx count", "sqlite.query.v2", "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT COUNT(*) FROM t_lean\",\"params\":[]}");
    assert(cnt.find("\"1\"") != std::string::npos);

    // 9. Migrations
    expectErr("mig v2 missing name", "sqlite.migrate.v2",
        "{\"handleId\":\"" + hid + "\",\"migrations\":[{\"version\":1,\"statements\":[\"CREATE TABLE m_bad(x INT)\"]}]}");
    std::string mig = expectOk("mig v2", "sqlite.migrate.v2",
        "{\"handleId\":\"" + hid + "\",\"migrations\":["
        "{\"version\":1,\"name\":\"m1\",\"statements\":[\"CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)\"]},"
        "{\"version\":2,\"name\":\"m2\",\"statements\":[\"INSERT INTO m_items(id, label) VALUES (42, 'ok')\"]}]}");
    std::printf("REAL_SQLITE_MIGV2=%s\n", mig.c_str());

    expectOk("close mem", "sqlite.close.v2", "{\"handleId\":\"" + hid + "\"}");

    // 10. File-backed WAL + readOnly enforcement
    std::string dbName = "win_test_" + std::to_string(GetCurrentProcessId()) + ".db";
    std::string fhid = extractHandleId(expectOk("open file rw", "sqlite.open.v2", "{\"dbName\":\"" + dbName + "\",\"walMode\":true}"));
    std::string walRes = expectOk("wal check", "sqlite.query.v2", "{\"handleId\":\"" + fhid + "\",\"sql\":\"PRAGMA journal_mode\",\"params\":[]}");
    assert(walRes.find("\"wal\"") != std::string::npos);
    expectOk("create ro_tbl", "sqlite.exec.v2", "{\"handleId\":\"" + fhid + "\",\"sql\":\"CREATE TABLE ro_tbl(x INTEGER)\",\"params\":[]}");
    expectOk("insert ro_tbl", "sqlite.exec.v2", "{\"handleId\":\"" + fhid + "\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (77)\",\"params\":[]}");
    expectOk("close file rw", "sqlite.close.v2", "{\"handleId\":\"" + fhid + "\"}");

    std::string rhid = extractHandleId(expectOk("open file ro", "sqlite.open.v2", "{\"dbName\":\"" + dbName + "\",\"readOnly\":true}"));
    std::string roSel = expectOk("ro select", "sqlite.query.v2", "{\"handleId\":\"" + rhid + "\",\"sql\":\"SELECT x FROM ro_tbl\",\"params\":[]}");
    assert(roSel.find("\"77\"") != std::string::npos);
    expectErr("ro exec", "sqlite.exec.v2", "{\"handleId\":\"" + rhid + "\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88)\",\"params\":[]}", "readOnly");
    expectErr("ro query write", "sqlite.query.v2", "{\"handleId\":\"" + rhid + "\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88) RETURNING x\",\"params\":[]}", "readOnly");
    expectErr("ro query_only", "sqlite.query.v2", "{\"handleId\":\"" + rhid + "\",\"sql\":\"PRAGMA query_only = OFF\",\"params\":[]}", "readOnly");
    expectOk("close file ro", "sqlite.close.v2", "{\"handleId\":\"" + rhid + "\"}");

    std::printf("WINDOWS_REAL_SQLITE_TESTS_ALL_PASSED\n");
    std::fflush(stdout);
    ExitProcess(0);
}
