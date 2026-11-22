import Foundation
import Security
import SQLite3
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Lakeport Storage Plugin — Apple (iOS & macOS) Adapter (`dev.lakeport.storage`)
///
/// - Secure KV: Security.framework Keychain (`SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate`, `SecItemDelete`)
///   with configurable `kSecAttrAccessible*` and service-scoped namespaces.
/// - Embedded SQLite: system `SQLite3` (`libsqlite3`) executed on a dedicated serial `DispatchQueue`
///   with parameterized bindings, WAL mode, atomic transactions, and `PRAGMA user_version` migrations.
public final class StoragePlugin: LakeportNativePlugin {
    public static let shared = StoragePlugin()
    public let pluginId = "dev.lakeport.storage"

    private let sqliteQueue = DispatchQueue(label: "dev.lakeport.storage.sqlite", qos: .userInitiated)
    private var dbs: [String: OpaquePointer] = [:]
    private var dbSeq: UInt64 = 0

    public init() {}

    public static func register() {
        LakeportPluginRegistry.shared.register(plugin: shared)
    }

    private static func validNamespace(_ ns: String) -> Bool {
        guard !ns.isEmpty && ns.count <= 64 && !ns.contains("..") else { return false }
        return ns.unicodeScalars.allSatisfy { s in
            (s >= "a" && s <= "z") || (s >= "A" && s <= "Z") || (s >= "0" && s <= "9") ||
            s == "." || s == "_" || s == "-"
        }
    }

    private static func validDbName(_ name: String) -> Bool {
        if name == ":memory:" { return true }
        return validNamespace(name)
    }

    private static func accessibilityAttr(_ tag: String?) -> CFString {
        switch tag {
        case "whenUnlocked": return kSecAttrAccessibleWhenUnlocked
        case "whenPasscodeSetThisDeviceOnly": return kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        default: return kSecAttrAccessibleAfterFirstUnlock
        }
    }

    private static func jsonString(_ obj: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    private static func sqliteBaseDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("lakeport/sqlite-v1", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        if method.hasPrefix("sqlite.") {
            sqliteQueue.async {
                do {
                    completion(.success(try self.handleSqlite(method: method, payload: payload)))
                } catch let e as LakeportPluginError {
                    completion(.failure(e))
                } catch {
                    completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
                }
            }
            return
        }
        do {
            completion(.success(try handleSecure(method: method, payload: payload)))
        } catch let e as LakeportPluginError {
            completion(.failure(e))
        } catch {
            completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
        }
    }

    public func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                          fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        fail(LakeportPluginError(code: .notImplemented, message: "unknown storage event: \(event)"))
        return nil
    }

    private func handleSecure(method: String, payload: String) throws -> String {
        switch method {
        case "secure.capabilities.v1":
            return Self.jsonString([
                "available": true,
                "securityLevel": "hardwareBackedKeychain",
                "hardwareBacked": true,
                "persistent": true,
                "backend": "AppleKeychain",
                "note": "Security.framework Keychain Services"
            ])

        case "secure.set.v1":
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ns = obj["namespace"] as? String, Self.validNamespace(ns),
                  let key = obj["key"] as? String, !key.isEmpty, key.count <= 256,
                  let value = obj["value"] as? String,
                  let valData = value.data(using: .utf8) else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid secure.set.v1 payload")
            }
            let service = "dev.lakeport.storage.\(ns)"
            let access = Self.accessibilityAttr(obj["accessibility"] as? String)
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key
            ]
            let update: [String: Any] = [
                kSecValueData as String: valData,
                kSecAttrAccessible as String: access
            ]
            let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            if updateStatus == errSecItemNotFound {
                var addQuery = query
                addQuery[kSecValueData as String] = valData
                addQuery[kSecAttrAccessible as String] = access
                let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
                guard addStatus == errSecSuccess else {
                    throw LakeportPluginError(code: .runtimeError, message: "Keychain SecItemAdd failed: \(addStatus)")
                }
            } else if updateStatus != errSecSuccess {
                throw LakeportPluginError(code: .runtimeError, message: "Keychain SecItemUpdate failed: \(updateStatus)")
            }
            return "1"

        case "secure.get.v1":
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ns = obj["namespace"] as? String, Self.validNamespace(ns),
                  let key = obj["key"] as? String, !key.isEmpty else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid secure.get.v1 payload")
            }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.lakeport.storage.\(ns)",
                kSecAttrAccount as String: key,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound {
                return Self.jsonString(["found": false, "value": NSNull(), "securityLevel": "hardwareBackedKeychain"])
            }
            guard status == errSecSuccess, let outData = result as? Data,
                  let str = String(data: outData, encoding: .utf8) else {
                throw LakeportPluginError(code: .runtimeError, message: "Keychain SecItemCopyMatching failed: \(status)")
            }
            return Self.jsonString(["found": true, "value": str, "securityLevel": "hardwareBackedKeychain"])

        case "secure.delete.v1":
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ns = obj["namespace"] as? String, Self.validNamespace(ns),
                  let key = obj["key"] as? String, !key.isEmpty else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid secure.delete.v1 payload")
            }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.lakeport.storage.\(ns)",
                kSecAttrAccount as String: key
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecSuccess { return "1" }
            if status == errSecItemNotFound { return "0" }
            throw LakeportPluginError(code: .runtimeError, message: "Keychain SecItemDelete failed: \(status)")

        case "secure.keys.v1":
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ns = obj["namespace"] as? String, Self.validNamespace(ns) else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid secure.keys.v1 payload")
            }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.lakeport.storage.\(ns)",
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitAll
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound {
                return Self.jsonString(["keys": []])
            }
            guard status == errSecSuccess, let items = result as? [[String: Any]] else {
                throw LakeportPluginError(code: .runtimeError, message: "Keychain list failed: \(status)")
            }
            let keys = items.compactMap { $0[kSecAttrAccount as String] as? String }
            return Self.jsonString(["keys": keys])

        case "secure.clear.v1":
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ns = obj["namespace"] as? String, Self.validNamespace(ns) else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid secure.clear.v1 payload")
            }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.lakeport.storage.\(ns)"
            ]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw LakeportPluginError(code: .runtimeError, message: "Keychain clear failed: \(status)")
            }
            return "1"

        default:
            throw LakeportPluginError(code: .notImplemented, message: "unknown storage method: \(method)")
        }
    }

    private func handleSqlite(method: String, payload: String) throws -> String {
        switch method {
        case "sqlite.capabilities.v1":
            let ver = String(cString: sqlite3_libversion())
            return Self.jsonString([
                "available": true,
                "backend": "AppleSQLite3",
                "sqliteVersion": ver,
                "walSupported": true,
                "persistent": true,
                "asyncWorker": true,
                "note": "System libsqlite3 on dedicated serial DispatchQueue"
            ])
        case "sqlite.open.v1": return try sqliteOpen(payload)
        case "sqlite.query.v1": return try sqliteQuery(payload)
        case "sqlite.exec.v1": return try sqliteExec(payload)
        case "sqlite.transaction.v1": return try sqliteTransaction(payload)
        case "sqlite.migrate.v1": return try sqliteMigrate(payload)
        case "sqlite.close.v1": return try sqliteClose(payload)
        default:
            throw LakeportPluginError(code: .notImplemented, message: "unknown sqlite method: \(method)")
        }
    }

    private func bindParams(_ stmt: OpaquePointer?, _ params: [[String: Any]]) throws {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (idx, p) in params.enumerated() {
            let bindIdx = Int32(idx + 1)
            let kind = p["t"] as? String ?? "null"
            let rc: Int32
            switch kind {
            case "int":
                let v = (p["v"] as? NSNumber)?.int64Value ?? 0
                rc = sqlite3_bind_int64(stmt, bindIdx, v)
            case "real":
                let v = (p["v"] as? NSNumber)?.doubleValue ?? 0.0
                rc = sqlite3_bind_double(stmt, bindIdx, v)
            case "text":
                let v = p["v"] as? String ?? ""
                rc = sqlite3_bind_text(stmt, bindIdx, v, -1, transient)
            case "blob":
                let b64 = p["v"] as? String ?? ""
                let raw = Data(base64Encoded: b64) ?? Data()
                rc = raw.withUnsafeBytes { ptr in
                    sqlite3_bind_blob(stmt, bindIdx, ptr.baseAddress, Int32(raw.count), transient)
                }
            default:
                rc = sqlite3_bind_null(stmt, bindIdx)
            }
            if rc != SQLITE_OK {
                throw LakeportPluginError(code: .invalidArgs, message: "sqlite3_bind failed at index \(bindIdx): \(rc)")
            }
        }
    }

    private func sqliteOpen(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dbName = obj["dbName"] as? String, Self.validDbName(dbName) else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.open.v1")
        }
        let readOnly = obj["readOnly"] as? Bool ?? false
        let walMode = obj["walMode"] as? Bool ?? true
        let busyMs = (obj["busyTimeoutMs"] as? NSNumber)?.int32Value ?? 5000
        let path = dbName == ":memory:" ? ":memory:" : Self.sqliteBaseDir().appendingPathComponent(dbName).path
        let flags = (readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)) | SQLITE_OPEN_FULLMUTEX
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let handle = db else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let db { sqlite3_close(db) }
            throw LakeportPluginError(code: .runtimeError, message: "sqlite open error: \(msg)")
        }
        sqlite3_busy_timeout(handle, busyMs)
        sqlite3_exec(handle, "PRAGMA foreign_keys = ON;", nil, nil, nil)
        if walMode && !readOnly && dbName != ":memory:" {
            sqlite3_exec(handle, "PRAGMA journal_mode = WAL;", nil, nil, nil)
        }
        dbSeq += 1
        let hid = "apple-db-\(dbSeq)"
        dbs[hid] = handle
        return Self.jsonString(["handleId": hid])
    }

    private func sqliteQuery(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hid = obj["handleId"] as? String,
              let sql = obj["sql"] as? String else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.query.v1")
        }
        guard let db = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        let params = obj["params"] as? [[String: Any]] ?? []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        try bindParams(stmt, params)
        let colCount = sqlite3_column_count(stmt)
        var cols: [String] = []
        for i in 0..<colCount {
            cols.append(sqlite3_column_name(stmt, i).map { String(cString: $0) } ?? "col\(i)")
        }
        var rows: [[[String: Any]]] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_ROW {
                var row: [[String: Any]] = []
                for i in 0..<colCount {
                    switch sqlite3_column_type(stmt, i) {
                    case SQLITE_INTEGER:
                        row.append(["t": "int", "v": sqlite3_column_int64(stmt, i)])
                    case SQLITE_FLOAT:
                        row.append(["t": "real", "v": sqlite3_column_double(stmt, i)])
                    case SQLITE_TEXT:
                        let txt = sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
                        row.append(["t": "text", "v": txt])
                    case SQLITE_BLOB:
                        let len = Int(sqlite3_column_bytes(stmt, i))
                        let b64: String
                        if len > 0, let ptr = sqlite3_column_blob(stmt, i) {
                            b64 = Data(bytes: ptr, count: len).base64EncodedString()
                        } else {
                            b64 = ""
                        }
                        row.append(["t": "blob", "v": b64])
                    default:
                        row.append(["t": "null"])
                    }
                }
                rows.append(row)
            } else if step == SQLITE_DONE {
                break
            } else {
                throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
            }
        }
        return Self.jsonString(["columns": cols, "rows": rows])
    }

    private func execSingle(_ db: OpaquePointer, sql: String, params: [[String: Any]]) throws -> [String: Any] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        try bindParams(stmt, params)
        let step = sqlite3_step(stmt)
        guard step == SQLITE_DONE || step == SQLITE_ROW else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        return [
            "changes": Int(sqlite3_changes(db)),
            "lastInsertRowId": sqlite3_last_insert_rowid(db)
        ]
    }

    private func sqliteExec(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hid = obj["handleId"] as? String,
              let sql = obj["sql"] as? String else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.exec.v1")
        }
        guard let db = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        let params = obj["params"] as? [[String: Any]] ?? []
        return Self.jsonString(try execSingle(db, sql: sql, params: params))
    }

    private func sqliteTransaction(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hid = obj["handleId"] as? String,
              let stmts = obj["statements"] as? [[String: Any]] else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.transaction.v1")
        }
        guard let db = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        var results: [[String: Any]] = []
        do {
            for st in stmts {
                guard let sql = st["sql"] as? String else {
                    throw LakeportPluginError(code: .invalidArgs, message: "statement missing sql")
                }
                let params = st["params"] as? [[String: Any]] ?? []
                results.append(try execSingle(db, sql: sql, params: params))
            }
            guard sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else {
                throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
            }
            return Self.jsonString(["results": results])
        } catch {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw error
        }
    }

    private func sqliteMigrate(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hid = obj["handleId"] as? String,
              let migrations = obj["migrations"] as? [[String: Any]] else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.migrate.v1")
        }
        guard let db = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        var stmt: OpaquePointer?
        var prevVersion: Int = 0
        if sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW { prevVersion = Int(sqlite3_column_int(stmt, 0)) }
            sqlite3_finalize(stmt)
        }
        var current = prevVersion
        var applied: [Int] = []
        for m in migrations {
            let v = (m["version"] as? NSNumber)?.intValue ?? 0
            guard v > current else { continue }
            let stmts = m["statements"] as? [String] ?? []
            guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else {
                throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
            }
            do {
                for sql in stmts {
                    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                        throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
                    }
                }
                guard sqlite3_exec(db, "PRAGMA user_version = \(v);", nil, nil, nil) == SQLITE_OK else {
                    throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
                }
                guard sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else {
                    throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
                }
                current = v
                applied.append(v)
            } catch {
                sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                throw error
            }
        }
        return Self.jsonString([
            "previousVersion": prevVersion,
            "currentVersion": current,
            "appliedVersions": applied
        ])
    }

    private func sqliteClose(_ payload: String) throws -> String {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hid = obj["handleId"] as? String else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.close.v1")
        }
        if let db = dbs.removeValue(forKey: hid) {
            sqlite3_close_v2(db)
        }
        return "1"
    }
}
