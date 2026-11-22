import Foundation
import Security

/// Secrets stay native; callers must never serialize them into Lakeport event/effect logs.
/// Device-only, unlocked access; no synchronizable keychain or shared access group.
public final class HarborSecureStore {
    private let service: String
    public init(service: String = (Bundle.main.bundleIdentifier ?? "dev.lakeport.harborchat") + ".credentials.v1") {
        self.service = service
    }
    private func query(_ account: String) throws -> [String: Any] {
        guard !account.isEmpty, account.utf8.count <= 512, !account.contains("\0") else {
            throw NSError(domain: "HarborSecureStore", code: Int(errSecParam))
        }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }
    public func put(account: String, secret: Data) throws {
        guard !secret.isEmpty, secret.count <= 16384 else { throw NSError(domain: "HarborSecureStore", code: Int(errSecParam)) }
        var q = try query(account)
        let attrs: [String: Any] = [kSecValueData as String: secret,
                                  kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let update = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw failure(update) }
        q.merge(attrs) { _, b in b }
        let result = SecItemAdd(q as CFDictionary, nil)
        guard result == errSecSuccess else { throw failure(result) }
    }
    public func read(account: String) throws -> Data? {
        var q = try query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw failure(status) }
        return data
    }
    public func remove(account: String) throws {
        let status = SecItemDelete(try query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }
    private func failure(_ status: OSStatus) -> Error {
        // Status code only: never include query, account or secret in diagnostics.
        NSError(domain: "HarborSecureStore", code: Int(status))
    }
}
