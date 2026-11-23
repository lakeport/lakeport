import Foundation

/// Lakeport Storage Plugin — Durable Apple Real-SQLite & Adversarial Test Harness
///
/// Compiled directly with:
///   packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportPluginRegistry.swift
///   packages/lakeport-plugin-storage/native/apple/StoragePlugin.swift
///   -lsqlite3
///
/// Exercises real Apple system `libsqlite3` and emits raw JSON outputs (`CAP_V2`,
/// `REAL_SQLITE_QV1_NATIVE`, `REAL_SQLITE_QV2`, `REAL_SQLITE_TXV2`, `REAL_SQLITE_MIGV2`)
/// for Lean cross-decoding.

func invokeSync(_ plugin: StoragePlugin, method: String, payload: String) -> Result<String, LakeportPluginError> {
    let sem = DispatchSemaphore(value: 0)
    var out: Result<String, LakeportPluginError> = .failure(LakeportPluginError(code: .runtimeError, message: "timeout"))
    plugin.invoke(method: method, payload: payload) { res in
        out = res
        sem.signal()
    }
    sem.wait()
    return out
}

func expectOk(_ label: String, _ plugin: StoragePlugin, _ method: String, _ payload: String) -> String {
    switch invokeSync(plugin, method: method, payload: payload) {
    case .success(let s):
        return s
    case .failure(let e):
        fputs("FAIL [\(label)] \(method) unexpected error (\(e.code)): \(e.message)\n", stderr)
        exit(1)
    }
}

func expectErr(_ label: String, _ plugin: StoragePlugin, _ method: String, _ payload: String, contains: String? = nil) {
    switch invokeSync(plugin, method: method, payload: payload) {
    case .success(let s):
        fputs("FAIL [\(label)] \(method) expected error but got OK: \(s)\n", stderr)
        exit(1)
    case .failure(let e):
        if let sub = contains, !e.message.contains(sub) {
            fputs("FAIL [\(label)] \(method) error '\(e.message)' missing '\(sub)'\n", stderr)
            exit(1)
        }
    }
}

func extractHandleId(_ json: String) -> String {
    guard let data = json.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let hid = obj["handleId"] as? String else {
        fputs("FAIL: missing handleId in \(json)\n", stderr)
        exit(1)
    }
    return hid
}

func runAppleStorageTests() {
    let plugin = StoragePlugin()
    StoragePlugin.register()
    guard LakeportPluginRegistry.shared.plugin(for: "dev.lakeport.storage") != nil else {
        fputs("FAIL: plugin registration missing\n", stderr)
        exit(1)
    }

    // 1. Capabilities
    let cap = expectOk("capabilities.v2", plugin, "sqlite.capabilities.v2", "{}")
    precondition(cap.contains("\"available\":true"))
    precondition(cap.contains("\"exactInt64\":true"))
    precondition(cap.contains("\"v1IntegerDomain\":\"int64\""))
    precondition(cap.contains("\"supportedWireVersions\":[1,2]"))
    print("CAP_V2=\(cap)")

    // 2. Reject bad dbNames
    expectErr("open dot", plugin, "sqlite.open.v2", "{\"dbName\":\".\"}")
    expectErr("open traversal", plugin, "sqlite.open.v2", "{\"dbName\":\"../evil.db\"}")
    expectErr("open empty", plugin, "sqlite.open.v2", "{\"dbName\":\"\"}")

    // 3. Open :memory:
    let openRes = expectOk("open memory", plugin, "sqlite.open.v2", "{\"dbName\":\":memory:\"}")
    let hid = extractHandleId(openRes)

    // 4. V1 native exact int64 roundtrip
    let qv1 = expectOk("v1 native int64", plugin, "sqlite.query.v1",
        "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5\",\"params\":[" +
        "{\"t\":\"int\",\"v\":9007199254740991}," +
        "{\"t\":\"int\",\"v\":9007199254740992}," +
        "{\"t\":\"int\",\"v\":9007199254740993}," +
        "{\"t\":\"int\",\"v\":-9223372036854775808}," +
        "{\"t\":\"int\",\"v\":9223372036854775807}]}")
    precondition(qv1.contains("9007199254740993"))
    precondition(qv1.contains("-9223372036854775808"))
    precondition(qv1.contains("9223372036854775807"))
    print("REAL_SQLITE_QV1_NATIVE=\(qv1)")

    // 5. V2 exact int64 + text + blob + real + null
    let qv2 = expectOk("v2 roundtrip", plugin, "sqlite.query.v2",
        "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9\",\"params\":[" +
        "{\"t\":\"int64\",\"v\":\"9007199254740991\"}," +
        "{\"t\":\"int64\",\"v\":\"9007199254740992\"}," +
        "{\"t\":\"int64\",\"v\":\"9007199254740993\"}," +
        "{\"t\":\"int64\",\"v\":\"-9223372036854775808\"}," +
        "{\"t\":\"int64\",\"v\":\"9223372036854775807\"}," +
        "{\"t\":\"text\",\"v\":\"hello\"}," +
        "{\"t\":\"blob\",\"v\":\"AQID\"}," +
        "{\"t\":\"real\",\"v\":3.5}," +
        "{\"t\":\"null\"}]}")
    print("REAL_SQLITE_QV2=\(qv2)")

    // 6. Empty BLOB vs NULL, integral REAL vs INTEGER, -0.0 normalization, emoji surrogate pair
    let fid = expectOk("type fidelity", plugin, "sqlite.query.v2",
        "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT typeof(?1), ?1, typeof(?2), ?2, typeof(?3), ?3, typeof(?4), ?4, ?5, ?6\",\"params\":[" +
        "{\"t\":\"int64\",\"v\":\"1\"}," +
        "{\"t\":\"real\",\"v\":1.0}," +
        "{\"t\":\"blob\",\"v\":\"\"}," +
        "{\"t\":\"null\"}," +
        "{\"t\":\"real\",\"v\":-0.0}," +
        "{\"t\":\"text\",\"v\":\"\\uD83D\\uDE00\"}]}")
    precondition(fid.contains("{\"t\":\"text\",\"v\":\"integer\"},{\"t\":\"int64\",\"v\":\"1\"}"))
    precondition(fid.contains("{\"t\":\"text\",\"v\":\"real\"},{\"t\":\"real\",\"v\":1.0}"))
    precondition(fid.contains("{\"t\":\"text\",\"v\":\"blob\"},{\"t\":\"blob\",\"v\":\"\"}"))
    precondition(fid.contains("{\"t\":\"text\",\"v\":\"null\"},{\"t\":\"null\"}"))
    precondition(fid.contains("{\"t\":\"real\",\"v\":0.0}"))
    precondition(fid.contains("😀"))

    // 7. Adversarial pre-DB rejections
    expectErr("dup key", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT 1\",\"sql\":\"SELECT 2\",\"params\":[]}")
    expectErr("lone high surrogate", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uD800\"}]}")
    expectErr("lone low surrogate", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"text\",\"v\":\"\\uDC00\"}]}")
    expectErr("bad b64 pad ==", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"AB==\"}]}")
    expectErr("bad b64 pad =", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"blob\",\"v\":\"ABC=\"}]}")
    expectErr("int64 overflow", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}")
    expectErr("int64 -0", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int64\",\"v\":\"-0\"}]}")
    expectErr("v1 overflow", plugin, "sqlite.query.v1", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"int\",\"v\":9223372036854775808}]}")
    expectErr("null with v", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?\",\"params\":[{\"t\":\"null\",\"v\":1}]}")
    expectErr("multi-stmt", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT 1; SELECT 2\",\"params\":[]}", contains: "multi-statement")
    expectErr("param mismatch", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT ?, ?\",\"params\":[{\"t\":\"int64\",\"v\":\"1\"}]}", contains: "mismatch")

    // 8. Transactions: Int64.max lastInsertRowId + pre-BEGIN validation + SQL rollback
    let txv2 = expectOk("tx v2", plugin, "sqlite.transaction.v2",
        "{\"handleId\":\"\(hid)\",\"statements\":[" +
        "{\"sql\":\"CREATE TABLE IF NOT EXISTS t_lean(id INTEGER PRIMARY KEY, val INTEGER)\",\"params\":[]}," +
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, ?)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775807\"},{\"t\":\"int64\",\"v\":\"9007199254740993\"}]}]}")
    print("REAL_SQLITE_TXV2=\(txv2)")

    expectErr("tx pre-begin", plugin, "sqlite.transaction.v2",
        "{\"handleId\":\"\(hid)\",\"statements\":[" +
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (1, 1)\",\"params\":[]}," +
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (?, 2)\",\"params\":[{\"t\":\"int64\",\"v\":\"9223372036854775808\"}]}]}")
    expectErr("tx rollback", plugin, "sqlite.transaction.v2",
        "{\"handleId\":\"\(hid)\",\"statements\":[" +
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (2, 2)\",\"params\":[]}," +
        "{\"sql\":\"INSERT INTO t_lean(id, val) VALUES (9223372036854775807, 3)\",\"params\":[]}]}")
    let cnt = expectOk("tx count", plugin, "sqlite.query.v2", "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT COUNT(*) FROM t_lean\",\"params\":[]}")
    precondition(cnt.contains("\"1\""))

    // 9. Migrations
    expectErr("mig v2 missing name", plugin, "sqlite.migrate.v2",
        "{\"handleId\":\"\(hid)\",\"migrations\":[{\"version\":1,\"statements\":[\"CREATE TABLE m_bad(x INT)\"]}]}")
    let mig = expectOk("mig v2", plugin, "sqlite.migrate.v2",
        "{\"handleId\":\"\(hid)\",\"migrations\":[" +
        "{\"version\":1,\"name\":\"m1\",\"statements\":[\"CREATE TABLE m_items(id INTEGER PRIMARY KEY, label TEXT)\"]}," +
        "{\"version\":2,\"name\":\"m2\",\"statements\":[\"INSERT INTO m_items(id, label) VALUES (42, 'ok')\"]}]} ")
    print("REAL_SQLITE_MIGV2=\(mig)")

    _ = expectOk("close mem", plugin, "sqlite.close.v2", "{\"handleId\":\"\(hid)\"}")

    // 10. File-backed WAL + readOnly enforcement
    let dbName = "apple_test_\(ProcessInfo.processInfo.processIdentifier).db"
    let fhid = extractHandleId(expectOk("open file rw", plugin, "sqlite.open.v2", "{\"dbName\":\"\(dbName)\",\"walMode\":true}"))
    let walRes = expectOk("wal check", plugin, "sqlite.query.v2", "{\"handleId\":\"\(fhid)\",\"sql\":\"PRAGMA journal_mode\",\"params\":[]}")
    precondition(walRes.contains("\"wal\""))
    _ = expectOk("create ro_tbl", plugin, "sqlite.exec.v2", "{\"handleId\":\"\(fhid)\",\"sql\":\"CREATE TABLE ro_tbl(x INTEGER)\",\"params\":[]}")
    _ = expectOk("insert ro_tbl", plugin, "sqlite.exec.v2", "{\"handleId\":\"\(fhid)\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (77)\",\"params\":[]}")
    _ = expectOk("close file rw", plugin, "sqlite.close.v2", "{\"handleId\":\"\(fhid)\"}")

    let rhid = extractHandleId(expectOk("open file ro", plugin, "sqlite.open.v2", "{\"dbName\":\"\(dbName)\",\"readOnly\":true}"))
    let roSel = expectOk("ro select", plugin, "sqlite.query.v2", "{\"handleId\":\"\(rhid)\",\"sql\":\"SELECT x FROM ro_tbl\",\"params\":[]}")
    precondition(roSel.contains("\"77\""))
    expectErr("ro exec", plugin, "sqlite.exec.v2", "{\"handleId\":\"\(rhid)\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88)\",\"params\":[]}", contains: "readOnly")
    expectErr("ro query write", plugin, "sqlite.query.v2", "{\"handleId\":\"\(rhid)\",\"sql\":\"INSERT INTO ro_tbl(x) VALUES (88) RETURNING x\",\"params\":[]}", contains: "readOnly")
    expectErr("ro query_only", plugin, "sqlite.query.v2", "{\"handleId\":\"\(rhid)\",\"sql\":\"PRAGMA query_only = OFF\",\"params\":[]}", contains: "readOnly")
    _ = expectOk("close file ro", plugin, "sqlite.close.v2", "{\"handleId\":\"\(rhid)\"}")

    // Cleanup test DB files
    if let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
        let dir = base.appendingPathComponent("lakeport/sqlite-v1", isDirectory: true)
        for ext in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(dbName + ext))
        }
    }

    print("APPLE_REAL_SQLITE_TESTS_ALL_PASSED")
}

@main
struct AppleStorageTestMain {
    static func main() {
        runAppleStorageTests()
    }
}
