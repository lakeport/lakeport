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
///   with strict RFC 8259 JSON token parsing (bypassing `JSONSerialization`/`NSNumber` integer coercion),
///   native signed 64-bit V1 (`v1IntegerDomain: "int64"`), V2 lossless signed 64-bit canonical decimal integer
///   wire encoding, parameterized bindings, WAL mode, atomic transactions, and `PRAGMA user_version` migrations.
public final class StoragePlugin: LakeportNativePlugin {
    public static let shared = StoragePlugin()
    public let pluginId = "dev.lakeport.storage"

    private static let jsSafeIntMin: Int64 = -9_007_199_254_740_991
    private static let jsSafeIntMax: Int64 =  9_007_199_254_740_991
    private static let maxSqlBytes = 262_144
    private static let maxParams = 256
    private static let maxTxStatements = 256
    private static let maxMigrations = 256
    private static let maxMigrationVersion: Int64 = 2_147_483_647
    private static let maxBusyTimeoutMs: Int64 = 60_000

    private struct DbEntry {
        let db: OpaquePointer
        let readOnly: Bool
    }

    private let sqliteQueue = DispatchQueue(label: "dev.lakeport.storage.sqlite", qos: .userInitiated)
    private var dbs: [String: DbEntry] = [:]
    private var dbSeq: UInt64 = 0

    public init() {}

    public static func register() {
        LakeportPluginRegistry.shared.register(plugin: shared)
    }

    // MARK: - Strict RFC 8259 JSON & Canonical Int64 Codec

    private enum StrictJson {
        case null
        case bool(Bool)
        case number(String)
        case string(String)
        case array([StrictJson])
        case object([String: StrictJson])

        var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        var boolValue: Bool? {
            if case .bool(let b) = self { return b }
            return nil
        }

        var numberToken: String? {
            if case .number(let n) = self { return n }
            return nil
        }

        var arrayValue: [StrictJson]? {
            if case .array(let a) = self { return a }
            return nil
        }

        var objectValue: [String: StrictJson]? {
            if case .object(let o) = self { return o }
            return nil
        }
    }

    private struct StrictJsonParser {
        private let bytes: [UInt8]
        private var pos: Int = 0

        init(_ s: String) {
            self.bytes = Array(s.utf8)
        }

        mutating func parseDocument() -> StrictJson? {
            guard let val = parseValue(depth: 0) else { return nil }
            skipWs()
            return pos == bytes.count ? val : nil
        }

        private mutating func skipWs() {
            while pos < bytes.count {
                let b = bytes[pos]
                if b == 0x20 || b == 0x09 || b == 0x0D || b == 0x0A {
                    pos += 1
                } else {
                    break
                }
            }
        }

        private mutating func parseValue(depth: Int) -> StrictJson? {
            guard depth <= 32 else { return nil }
            skipWs()
            guard pos < bytes.count else { return nil }
            let b = bytes[pos]
            switch b {
            case 0x22: // '"'
                guard let s = parseString() else { return nil }
                return .string(s)
            case 0x7B: // '{'
                return parseObject(depth: depth + 1)
            case 0x5B: // '['
                return parseArray(depth: depth + 1)
            case 0x74: // 't'
                guard matchLiteral([0x74, 0x72, 0x75, 0x65]) else { return nil }
                return .bool(true)
            case 0x66: // 'f'
                guard matchLiteral([0x66, 0x61, 0x6C, 0x73, 0x65]) else { return nil }
                return .bool(false)
            case 0x6E: // 'n'
                guard matchLiteral([0x6E, 0x75, 0x6C, 0x6C]) else { return nil }
                return .null
            case 0x2D, 0x30...0x39:
                guard let tok = parseNumberToken() else { return nil }
                return .number(tok)
            default:
                return nil
            }
        }

        private mutating func matchLiteral(_ lit: [UInt8]) -> Bool {
            guard pos + lit.count <= bytes.count else { return false }
            for i in 0..<lit.count {
                if bytes[pos + i] != lit[i] { return false }
            }
            pos += lit.count
            return true
        }

        private mutating func parseString() -> String? {
            guard pos < bytes.count && bytes[pos] == 0x22 else { return nil }
            pos += 1
            var out: [UInt8] = []
            while pos < bytes.count {
                let b = bytes[pos]
                if b == 0x22 {
                    pos += 1
                    return String(bytes: out, encoding: .utf8)
                }
                if b < 0x20 { return nil }
                if b == 0x5C { // '\\'
                    pos += 1
                    guard pos < bytes.count else { return nil }
                    let esc = bytes[pos]
                    pos += 1
                    switch esc {
                    case 0x22: out.append(0x22)
                    case 0x5C: out.append(0x5C)
                    case 0x2F: out.append(0x2F)
                    case 0x62: out.append(0x08)
                    case 0x66: out.append(0x0C)
                    case 0x6E: out.append(0x0A)
                    case 0x72: out.append(0x0D)
                    case 0x74: out.append(0x09)
                    case 0x75:
                        guard let cp = parseHex4() else { return nil }
                        if cp >= 0xD800 && cp <= 0xDBFF {
                            guard pos + 2 <= bytes.count && bytes[pos] == 0x5C && bytes[pos + 1] == 0x75 else { return nil }
                            pos += 2
                            guard let low = parseHex4(), low >= 0xDC00 && low <= 0xDFFF else { return nil }
                            let scalarVal = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                            guard let scalar = UnicodeScalar(scalarVal) else { return nil }
                            out.append(contentsOf: String(scalar).utf8)
                        } else if cp >= 0xDC00 && cp <= 0xDFFF {
                            return nil
                        } else {
                            guard let scalar = UnicodeScalar(cp) else { return nil }
                            out.append(contentsOf: String(scalar).utf8)
                        }
                    default:
                        return nil
                    }
                } else {
                    out.append(b)
                    pos += 1
                }
            }
            return nil
        }

        private mutating func parseHex4() -> UInt32? {
            guard pos + 4 <= bytes.count else { return nil }
            var val: UInt32 = 0
            for _ in 0..<4 {
                let c = bytes[pos]
                pos += 1
                val <<= 4
                if c >= 0x30 && c <= 0x39 { val |= UInt32(c - 0x30) }
                else if c >= 0x61 && c <= 0x66 { val |= UInt32(c - 0x61 + 10) }
                else if c >= 0x41 && c <= 0x46 { val |= UInt32(c - 0x41 + 10) }
                else { return nil }
            }
            return val
        }

        private mutating func parseNumberToken() -> String? {
            let start = pos
            if pos < bytes.count && bytes[pos] == 0x2D { pos += 1 }
            guard pos < bytes.count else { return nil }
            if bytes[pos] == 0x30 {
                pos += 1
                if pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 { return nil }
            } else if bytes[pos] >= 0x31 && bytes[pos] <= 0x39 {
                while pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 { pos += 1 }
            } else {
                return nil
            }
            if pos < bytes.count && bytes[pos] == 0x2E {
                pos += 1
                guard pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 else { return nil }
                while pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 { pos += 1 }
            }
            if pos < bytes.count && (bytes[pos] == 0x65 || bytes[pos] == 0x45) {
                pos += 1
                if pos < bytes.count && (bytes[pos] == 0x2B || bytes[pos] == 0x2D) { pos += 1 }
                guard pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 else { return nil }
                while pos < bytes.count && bytes[pos] >= 0x30 && bytes[pos] <= 0x39 { pos += 1 }
            }
            return String(bytes: bytes[start..<pos], encoding: .utf8)
        }

        private mutating func parseArray(depth: Int) -> StrictJson? {
            pos += 1 // '['
            skipWs()
            if pos < bytes.count && bytes[pos] == 0x5D {
                pos += 1
                return .array([])
            }
            var items: [StrictJson] = []
            while pos < bytes.count {
                guard let elem = parseValue(depth: depth) else { return nil }
                items.append(elem)
                skipWs()
                guard pos < bytes.count else { return nil }
                if bytes[pos] == 0x2C { pos += 1; continue }
                if bytes[pos] == 0x5D { pos += 1; return .array(items) }
                return nil
            }
            return nil
        }

        private mutating func parseObject(depth: Int) -> StrictJson? {
            pos += 1 // '{'
            skipWs()
            if pos < bytes.count && bytes[pos] == 0x7D {
                pos += 1
                return .object([:])
            }
            var map: [String: StrictJson] = [:]
            while pos < bytes.count {
                skipWs()
                guard let key = parseString() else { return nil }
                guard map[key] == nil else { return nil }
                skipWs()
                guard pos < bytes.count && bytes[pos] == 0x3A else { return nil }
                pos += 1
                guard let val = parseValue(depth: depth) else { return nil }
                map[key] = val
                skipWs()
                guard pos < bytes.count else { return nil }
                if bytes[pos] == 0x2C { pos += 1; continue }
                if bytes[pos] == 0x7D { pos += 1; return .object(map) }
                return nil
            }
            return nil
        }
    }

    private static func parseStrictJsonObject(_ raw: String) -> [String: StrictJson]? {
        var parser = StrictJsonParser(raw)
        return parser.parseDocument()?.objectValue
    }

    private static func isJsSafeInt64(_ v: Int64) -> Bool {
        return v >= jsSafeIntMin && v <= jsSafeIntMax
    }

    private static func parseCanonicalInt64(_ s: String) -> Int64? {
        let bytes = Array(s.utf8)
        guard !bytes.isEmpty else { return nil }
        if bytes[0] == 0x30 {
            return bytes.count == 1 ? 0 : nil
        }
        var idx = 0
        var neg = false
        if bytes[idx] == 0x2D {
            neg = true
            idx += 1
        }
        guard idx < bytes.count && bytes[idx] >= 0x31 && bytes[idx] <= 0x39 else { return nil }
        let maxPos: UInt64 = UInt64(Int64.max)
        let limit: UInt64 = neg ? (maxPos &+ 1) : maxPos
        var acc: UInt64 = 0
        var digits = 0
        while idx < bytes.count {
            let b = bytes[idx]
            idx += 1
            guard b >= 0x30 && b <= 0x39 else { return nil }
            digits += 1
            guard digits <= 19 else { return nil }
            let d = UInt64(b - 0x30)
            guard acc <= (limit - d) / 10 else { return nil }
            acc = acc * 10 + d
        }
        if neg {
            return acc == (maxPos &+ 1) ? Int64.min : -Int64(acc)
        }
        return Int64(acc)
    }

    private static func decodeStrictBase64(_ s: String) -> Data? {
        if s.isEmpty { return Data() }
        let bytes = Array(s.utf8)
        guard bytes.count % 4 == 0 else { return nil }
        var pad = 0
        if bytes[bytes.count - 1] == 0x3D { pad += 1 }
        if bytes.count >= 2 && bytes[bytes.count - 2] == 0x3D { pad += 1 }
        func b64Val(_ c: UInt8) -> Int? {
            if c >= 0x41 && c <= 0x5A { return Int(c - 0x41) }
            if c >= 0x61 && c <= 0x7A { return Int(c - 0x61) + 26 }
            if c >= 0x30 && c <= 0x39 { return Int(c - 0x30) + 52 }
            if c == 0x2B { return 62 }
            if c == 0x2F { return 63 }
            return nil
        }
        for i in 0..<(bytes.count - pad) {
            if b64Val(bytes[i]) == nil { return nil }
        }
        if pad == 1 {
            guard let v = b64Val(bytes[bytes.count - 2]), (v & 0x03) == 0 else { return nil }
        } else if pad == 2 {
            guard let v = b64Val(bytes[bytes.count - 3]), (v & 0x0F) == 0 else { return nil }
        }
        return Data(base64Encoded: s)
    }

    private static func jsonEscape(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x00..<0x20:
                out += String(format: "\\u%04x", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }

    private static func validNamespace(_ ns: String) -> Bool {
        guard !ns.isEmpty && ns != "." && ns.count <= 64 && !ns.contains("..") else { return false }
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

    // MARK: - Secure KV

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

    // MARK: - SQLite V1 (Native Int64) & V2 (Lossless Canonical Decimal Int64)

    private enum BoundParam {
        case null
        case int64(Int64)
        case real(Double)
        case text(String)
        case blob(Data)
    }

    private func decodeParamsChecked(_ raw: StrictJson?, wireVersion: Int) throws -> [BoundParam] {
        guard let raw else { return [] }
        guard let arr = raw.arrayValue else {
            throw LakeportPluginError(code: .invalidArgs, message: "params must be a JSON array")
        }
        guard arr.count <= Self.maxParams else {
            throw LakeportPluginError(code: .invalidArgs, message: "params exceeds maximum count (256)")
        }
        var out: [BoundParam] = []
        out.reserveCapacity(arr.count)
        for (idx, elem) in arr.enumerated() {
            guard let obj = elem.objectValue, let tag = obj["t"]?.stringValue else {
                throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) missing object/tag 't'")
            }
            switch tag {
            case "null":
                if let vv = obj["v"] {
                    if case .null = vv {} else {
                        throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) null tag must not carry non-null value")
                    }
                }
                out.append(.null)
            case "int":
                guard wireVersion == 1 else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) uses legacy 'int' tag on v2 wire; use 'int64'")
                }
                guard let tok = obj["v"]?.numberToken, let val = Self.parseCanonicalInt64(tok) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) 'int' requires canonical signed 64-bit JSON integer token")
                }
                // Native Apple preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
                out.append(.int64(val))
            case "int64":
                guard wireVersion == 2 else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) uses 'int64' tag on v1 wire; negotiate v2 wire")
                }
                guard let str = obj["v"]?.stringValue, !str.utf8.contains(0), let val = Self.parseCanonicalInt64(str) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) 'int64' requires canonical signed 64-bit decimal string")
                }
                out.append(.int64(val))
            case "real":
                guard let tok = obj["v"]?.numberToken, let d = Double(tok), d.isFinite else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) 'real' requires finite JSON number")
                }
                out.append(.real(d))
            case "text":
                guard let s = obj["v"]?.stringValue else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) 'text' requires string 'v'")
                }
                out.append(.text(s))
            case "blob":
                guard let b64 = obj["v"]?.stringValue, !b64.utf8.contains(0), let data = Self.decodeStrictBase64(b64) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) 'blob' requires valid base64 string 'v'")
                }
                out.append(.blob(data))
            default:
                throw LakeportPluginError(code: .invalidArgs, message: "param \(idx) unknown SQL value tag '\(tag)'")
            }
        }
        return out
    }

    private func bindValidatedParams(_ stmt: OpaquePointer?, _ params: [BoundParam]) throws {
        let expected = Int(sqlite3_bind_parameter_count(stmt))
        guard expected == params.count else {
            throw LakeportPluginError(
                code: .invalidArgs,
                message: "SQLite parameter count mismatch: statement expects \(expected), got \(params.count)"
            )
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var emptyByte: UInt8 = 0
        for (idx, p) in params.enumerated() {
            let bindIdx = Int32(idx + 1)
            let rc: Int32
            switch p {
            case .null:
                rc = sqlite3_bind_null(stmt, bindIdx)
            case .int64(let v):
                rc = sqlite3_bind_int64(stmt, bindIdx, v)
            case .real(let v):
                rc = sqlite3_bind_double(stmt, bindIdx, v)
            case .text(let v):
                let utf8 = Array(v.utf8)
                if utf8.isEmpty {
                    var emptyCChar: CChar = 0
                    rc = withUnsafePointer(to: &emptyCChar) { p in
                        sqlite3_bind_text(stmt, bindIdx, p, 0, transient)
                    }
                } else {
                    rc = utf8.withUnsafeBytes { ptr in
                        let base = ptr.baseAddress!.assumingMemoryBound(to: CChar.self)
                        return sqlite3_bind_text(stmt, bindIdx, base, Int32(utf8.count), transient)
                    }
                }
            case .blob(let raw):
                if raw.isEmpty {
                    // Pass non-nil pointer with length 0 so SQLite binds a 0-byte BLOB rather than SQL NULL.
                    rc = withUnsafePointer(to: &emptyByte) { p in
                        sqlite3_bind_blob(stmt, bindIdx, UnsafeRawPointer(p), 0, transient)
                    }
                } else {
                    rc = raw.withUnsafeBytes { ptr in
                        sqlite3_bind_blob(stmt, bindIdx, ptr.baseAddress, Int32(raw.count), transient)
                    }
                }
            }
            if rc != SQLITE_OK {
                throw LakeportPluginError(code: .invalidArgs, message: "sqlite3_bind failed at index \(bindIdx): \(rc)")
            }
        }
    }

    private func validateSqlText(_ sql: String) throws {
        guard !sql.isEmpty else {
            throw LakeportPluginError(code: .invalidArgs, message: "sql must be non-empty")
        }
        guard !sql.utf8.contains(0) else {
            throw LakeportPluginError(code: .invalidArgs, message: "sql must not contain NUL bytes")
        }
        guard sql.utf8.count <= Self.maxSqlBytes else {
            throw LakeportPluginError(code: .invalidArgs, message: "sql exceeds maximum byte size")
        }
    }

    private static func sqlContainsQueryOnlyPragma(_ sql: String) -> Bool {
        return sql.lowercased().contains("query_only")
    }

    private static func tailIsEmpty(_ tail: UnsafePointer<CChar>?) -> Bool {
        guard var p = tail else { return true }
        while p.pointee != 0 {
            let c = p.pointee
            if c != 0x20 && c != 0x09 && c != 0x0D && c != 0x0A && c != 0x3B {
                return false
            }
            p = p.advanced(by: 1)
        }
        return true
    }

    private func prepareSingleStmt(_ db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        var tail: UnsafePointer<CChar>?
        let rc = sql.withCString { csql in
            sqlite3_prepare_v2(db, csql, -1, &stmt, &tail)
        }
        guard rc == SQLITE_OK else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        guard let prepared = stmt else {
            throw LakeportPluginError(code: .invalidArgs, message: "empty SQL statement")
        }
        guard Self.tailIsEmpty(tail) else {
            sqlite3_finalize(prepared)
            throw LakeportPluginError(code: .invalidArgs, message: "multi-statement SQL is not permitted in single-statement query/exec")
        }
        return prepared
    }

    private func formatExecResultJson(wireVersion: Int, changes: Int64, rowId: Int64) throws -> String {
        guard changes >= 0 else {
            throw LakeportPluginError(code: .runtimeError, message: "SQLite reported negative changes count")
        }
        if wireVersion == 1 {
            // Native Apple preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
            return "{\"changes\":\(changes),\"lastInsertRowId\":\(rowId)}"
        }
        return "{\"changes\":\"\(changes)\",\"lastInsertRowId\":\"\(rowId)\"}"
    }

    private func handleSqlite(method: String, payload: String) throws -> String {
        switch method {
        case "sqlite.capabilities.v1", "sqlite.capabilities.v2":
            let ver = String(cString: sqlite3_libversion())
            return "{\"available\":true,\"backend\":\"AppleSQLite3\",\"sqliteVersion\":\(Self.jsonEscape(ver))," +
                "\"walSupported\":true,\"persistent\":true,\"asyncWorker\":true,\"exactInt64\":true," +
                "\"v1IntegerDomain\":\"int64\"," +
                "\"supportedWireVersions\":[1,2],\"capabilityProvenance\":\"native_linked_sqlite3\"," +
                "\"unavailabilityReason\":\"\",\"note\":\"System libsqlite3 on dedicated serial DispatchQueue (v1 native int64 + v2 exact int64)\"}"
        case "sqlite.open.v1": return try sqliteOpen(payload, wireVersion: 1)
        case "sqlite.open.v2": return try sqliteOpen(payload, wireVersion: 2)
        case "sqlite.query.v1": return try sqliteQuery(payload, wireVersion: 1)
        case "sqlite.query.v2": return try sqliteQuery(payload, wireVersion: 2)
        case "sqlite.exec.v1": return try sqliteExec(payload, wireVersion: 1)
        case "sqlite.exec.v2": return try sqliteExec(payload, wireVersion: 2)
        case "sqlite.transaction.v1": return try sqliteTransaction(payload, wireVersion: 1)
        case "sqlite.transaction.v2": return try sqliteTransaction(payload, wireVersion: 2)
        case "sqlite.migrate.v1": return try sqliteMigrate(payload, wireVersion: 1)
        case "sqlite.migrate.v2": return try sqliteMigrate(payload, wireVersion: 2)
        case "sqlite.close.v1", "sqlite.close.v2": return try sqliteClose(payload)
        default:
            throw LakeportPluginError(code: .notImplemented, message: "unknown sqlite method: \(method)")
        }
    }

    private func sqliteOpen(_ payload: String, wireVersion: Int) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let dbName = obj["dbName"]?.stringValue, Self.validDbName(dbName) else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.open.v\(wireVersion)")
        }
        let readOnly: Bool
        if let ro = obj["readOnly"] {
            guard let b = ro.boolValue else {
                throw LakeportPluginError(code: .invalidArgs, message: "readOnly must be boolean")
            }
            readOnly = b
        } else {
            readOnly = false
        }
        let walMode: Bool
        if let wal = obj["walMode"] {
            guard let b = wal.boolValue else {
                throw LakeportPluginError(code: .invalidArgs, message: "walMode must be boolean")
            }
            walMode = b
        } else {
            walMode = true
        }
        let busyMs: Int32
        if let bm = obj["busyTimeoutMs"] {
            guard let tok = bm.numberToken, let v = Self.parseCanonicalInt64(tok), v >= 0 && v <= Self.maxBusyTimeoutMs else {
                throw LakeportPluginError(code: .invalidArgs, message: "busyTimeoutMs must be integer in 0..60000")
            }
            busyMs = Int32(v)
        } else {
            busyMs = 5000
        }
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
        if readOnly {
            sqlite3_exec(handle, "PRAGMA query_only = ON;", nil, nil, nil)
        } else if walMode && dbName != ":memory:" {
            sqlite3_exec(handle, "PRAGMA journal_mode = WAL;", nil, nil, nil)
        }
        dbSeq += 1
        let hid = "apple-db-\(dbSeq)"
        dbs[hid] = DbEntry(db: handle, readOnly: readOnly)
        return "{\"handleId\":\(Self.jsonEscape(hid))}"
    }

    private func sqliteQuery(_ payload: String, wireVersion: Int) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let hid = obj["handleId"]?.stringValue, !hid.isEmpty,
              let sql = obj["sql"]?.stringValue else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.query.v\(wireVersion)")
        }
        try validateSqlText(sql)
        guard let entry = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        let db = entry.db
        let params = try decodeParamsChecked(obj["params"], wireVersion: wireVersion)
        if entry.readOnly && Self.sqlContainsQueryOnlyPragma(sql) {
            throw LakeportPluginError(code: .runtimeError, message: "readOnly handle rejected query_only PRAGMA")
        }
        let stmt = try prepareSingleStmt(db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        if entry.readOnly && sqlite3_stmt_readonly(stmt) == 0 {
            throw LakeportPluginError(code: .runtimeError, message: "readOnly handle rejected non-readonly SQL statement")
        }
        try bindValidatedParams(stmt, params)
        let colCount = sqlite3_column_count(stmt)
        var out = "{\"columns\":["
        for i in 0..<colCount {
            if i > 0 { out += "," }
            let name = sqlite3_column_name(stmt, i).map { String(cString: $0) } ?? "col\(i)"
            out += Self.jsonEscape(name)
        }
        out += "],\"rows\":["
        var firstRow = true
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_ROW {
                if !firstRow { out += "," }
                firstRow = false
                out += "["
                for i in 0..<colCount {
                    if i > 0 { out += "," }
                    switch sqlite3_column_type(stmt, i) {
                    case SQLITE_INTEGER:
                        let iv = sqlite3_column_int64(stmt, i)
                        if wireVersion == 1 {
                            // Native Apple preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
                            out += "{\"t\":\"int\",\"v\":\(iv)}"
                        } else {
                            out += "{\"t\":\"int64\",\"v\":\"\(iv)\"}"
                        }
                    case SQLITE_FLOAT:
                        let dv = sqlite3_column_double(stmt, i)
                        guard dv.isFinite else {
                            throw LakeportPluginError(
                                code: .runtimeError,
                                message: "SQLite returned non-finite REAL value unrepresentable in JSON"
                            )
                        }
                        let norm = (dv == 0.0) ? 0.0 : dv
                        out += "{\"t\":\"real\",\"v\":\(String(norm))}"
                    case SQLITE_TEXT:
                        let len = Int(sqlite3_column_bytes(stmt, i))
                        let txt: String
                        if len > 0, let ptr = sqlite3_column_text(stmt, i) {
                            txt = String(decoding: UnsafeBufferPointer(start: ptr, count: len), as: UTF8.self)
                        } else {
                            txt = ""
                        }
                        out += "{\"t\":\"text\",\"v\":\(Self.jsonEscape(txt))}"
                    case SQLITE_BLOB:
                        let len = Int(sqlite3_column_bytes(stmt, i))
                        let b64: String
                        if len > 0, let ptr = sqlite3_column_blob(stmt, i) {
                            b64 = Data(bytes: ptr, count: len).base64EncodedString()
                        } else {
                            b64 = ""
                        }
                        out += "{\"t\":\"blob\",\"v\":\(Self.jsonEscape(b64))}"
                    default:
                        out += "{\"t\":\"null\"}"
                    }
                }
                out += "]"
            } else if step == SQLITE_DONE {
                break
            } else {
                throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
            }
        }
        out += "]}"
        return out
    }

    private func execValidated(_ db: OpaquePointer, sql: String, params: [BoundParam]) throws -> (Int64, Int64) {
        let stmt = try prepareSingleStmt(db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        try bindValidatedParams(stmt, params)
        var step = sqlite3_step(stmt)
        while step == SQLITE_ROW {
            step = sqlite3_step(stmt)
        }
        guard step == SQLITE_DONE else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        return (Int64(sqlite3_changes(db)), sqlite3_last_insert_rowid(db))
    }

    private func sqliteExec(_ payload: String, wireVersion: Int) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let hid = obj["handleId"]?.stringValue, !hid.isEmpty,
              let sql = obj["sql"]?.stringValue else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.exec.v\(wireVersion)")
        }
        try validateSqlText(sql)
        guard let entry = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        let params = try decodeParamsChecked(obj["params"], wireVersion: wireVersion)
        if entry.readOnly {
            throw LakeportPluginError(code: .runtimeError, message: "attempt to execute write on readOnly sqlite handle")
        }
        let (changes, rowId) = try execValidated(entry.db, sql: sql, params: params)
        do {
            return try formatExecResultJson(wireVersion: wireVersion, changes: changes, rowId: rowId)
        } catch let e as LakeportPluginError {
            throw LakeportPluginError(
                code: .runtimeError,
                message: "EFFECT_OUTCOME_UNKNOWN_OR_COMMITTED: statement executed, but result formatting failed (\(e.message))"
            )
        }
    }

    private func sqliteTransaction(_ payload: String, wireVersion: Int) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let hid = obj["handleId"]?.stringValue, !hid.isEmpty,
              let stmts = obj["statements"]?.arrayValue, stmts.count <= Self.maxTxStatements else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.transaction.v\(wireVersion)")
        }
        guard let entry = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        if entry.readOnly {
            throw LakeportPluginError(code: .runtimeError, message: "attempt to execute transaction on readOnly sqlite handle")
        }
        let db = entry.db

        // Pre-validate EVERY statement and parameter BEFORE BEGIN IMMEDIATE.
        var decoded: [(String, [BoundParam])] = []
        decoded.reserveCapacity(stmts.count)
        for st in stmts {
            guard let stObj = st.objectValue, let sql = stObj["sql"]?.stringValue else {
                throw LakeportPluginError(code: .invalidArgs, message: "statement missing sql")
            }
            try validateSqlText(sql)
            let params = try decodeParamsChecked(stObj["params"], wireVersion: wireVersion)
            decoded.append((sql, params))
        }

        guard sqlite3_exec(db, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK else {
            throw LakeportPluginError(code: .runtimeError, message: String(cString: sqlite3_errmsg(db)))
        }
        var results: [String] = []
        do {
            for (sql, params) in decoded {
                let (changes, rowId) = try execValidated(db, sql: sql, params: params)
                results.append(try formatExecResultJson(wireVersion: wireVersion, changes: changes, rowId: rowId))
            }
            // Build complete response payload BEFORE COMMIT so serialization cannot fail after commit.
            let responseJson = "{\"results\":[\(results.joined(separator: ","))]}"
            if sqlite3_exec(db, "COMMIT;", nil, nil, nil) != SQLITE_OK {
                let commitErr = String(cString: sqlite3_errmsg(db))
                let rbRc = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                let suffix = rbRc == SQLITE_OK ? " (rollback succeeded)" : " (rollback failed)"
                throw LakeportPluginError(
                    code: .runtimeError,
                    message: "EFFECT_OUTCOME_UNKNOWN: COMMIT failed: \(commitErr)\(suffix)"
                )
            }
            return responseJson
        } catch let e as LakeportPluginError {
            if e.message.hasPrefix("EFFECT_OUTCOME_UNKNOWN:") {
                throw e
            }
            let rbRc = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            if rbRc != SQLITE_OK {
                throw LakeportPluginError(
                    code: .runtimeError,
                    message: "EFFECT_OUTCOME_UNKNOWN: \(e.message) (ROLLBACK failed: \(String(cString: sqlite3_errmsg(db))))"
                )
            }
            throw e
        } catch {
            let rbRc = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            if rbRc != SQLITE_OK {
                throw LakeportPluginError(
                    code: .runtimeError,
                    message: "EFFECT_OUTCOME_UNKNOWN: \(error) (ROLLBACK failed: \(String(cString: sqlite3_errmsg(db))))"
                )
            }
            throw error
        }
    }

    private func sqliteMigrate(_ payload: String, wireVersion: Int) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let hid = obj["handleId"]?.stringValue, !hid.isEmpty,
              let migrations = obj["migrations"]?.arrayValue, migrations.count <= Self.maxMigrations else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.migrate.v\(wireVersion)")
        }
        guard let entry = dbs[hid] else { throw LakeportPluginError(code: .unavailable, message: "unknown handleId") }
        if entry.readOnly {
            throw LakeportPluginError(code: .runtimeError, message: "attempt to run migrations on readOnly sqlite handle")
        }
        let db = entry.db

        // Pre-validate migration plan before executing anything.
        var plan: [(Int, [String])] = []
        var lastVer: Int64 = 0
        for m in migrations {
            guard let mObj = m.objectValue,
                  let verTok = mObj["version"]?.numberToken,
                  let v64 = Self.parseCanonicalInt64(verTok),
                  v64 > 0 && v64 <= Self.maxMigrationVersion && v64 > lastVer,
                  let stArr = mObj["statements"]?.arrayValue, !stArr.isEmpty else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid migration plan")
            }
            if let nameVal = mObj["name"] {
                guard let nameStr = nameVal.stringValue else {
                    throw LakeportPluginError(code: .invalidArgs, message: "migration name must be a string")
                }
                if wireVersion >= 2 && nameStr.isEmpty {
                    throw LakeportPluginError(code: .invalidArgs, message: "migration name must be non-empty on v2")
                }
            } else if wireVersion >= 2 {
                throw LakeportPluginError(code: .invalidArgs, message: "migration name is required on v2")
            }
            lastVer = v64
            var sqls: [String] = []
            for st in stArr {
                guard let sql = st.stringValue else {
                    throw LakeportPluginError(code: .invalidArgs, message: "migration statement must be string")
                }
                try validateSqlText(sql)
                sqls.append(sql)
            }
            plan.append((Int(v64), sqls))
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK, let vs = stmt else {
            throw LakeportPluginError(code: .runtimeError, message: "failed to read PRAGMA user_version: \(String(cString: sqlite3_errmsg(db)))")
        }
        let stepRc = sqlite3_step(vs)
        let prevVersion = (stepRc == SQLITE_ROW) ? Int(sqlite3_column_int(vs, 0)) : 0
        sqlite3_finalize(vs)
        guard stepRc == SQLITE_ROW else {
            throw LakeportPluginError(code: .runtimeError, message: "PRAGMA user_version did not return a row")
        }

        var current = prevVersion
        var applied: [Int] = []
        for (v, stmts) in plan {
            guard v > current else { continue }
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
                if sqlite3_exec(db, "COMMIT;", nil, nil, nil) != SQLITE_OK {
                    let commitErr = String(cString: sqlite3_errmsg(db))
                    let rbRc = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                    let suffix = rbRc == SQLITE_OK ? " (rollback succeeded)" : " (rollback failed)"
                    throw LakeportPluginError(
                        code: .runtimeError,
                        message: "EFFECT_OUTCOME_UNKNOWN: migration COMMIT failed: \(commitErr)\(suffix)"
                    )
                }
                current = v
                applied.append(v)
            } catch let e as LakeportPluginError {
                if e.message.hasPrefix("EFFECT_OUTCOME_UNKNOWN:") {
                    throw e
                }
                let rbRc = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                if rbRc != SQLITE_OK {
                    throw LakeportPluginError(
                        code: .runtimeError,
                        message: "EFFECT_OUTCOME_UNKNOWN: \(e.message) (ROLLBACK failed: \(String(cString: sqlite3_errmsg(db))))"
                    )
                }
                throw e
            }
        }
        let appliedStr = applied.map(String.init).joined(separator: ",")
        return "{\"previousVersion\":\(prevVersion),\"currentVersion\":\(current),\"appliedVersions\":[\(appliedStr)]}"
    }

    private func sqliteClose(_ payload: String) throws -> String {
        guard let obj = Self.parseStrictJsonObject(payload),
              let hid = obj["handleId"]?.stringValue, !hid.isEmpty else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid sqlite.close")
        }
        if let entry = dbs.removeValue(forKey: hid) {
            sqlite3_close_v2(entry.db)
        }
        return "1"
    }
}
