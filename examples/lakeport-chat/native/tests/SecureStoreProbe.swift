import Foundation
import Security

@main struct SecureStoreProbe {
    static func main() throws {
        let store = HarborSecureStore(service: "dev.lakeport.harbor.secure-store.acceptance.v1")
        let account = "https://acceptance.invalid"
        let phase = CommandLine.arguments.dropFirst().first ?? ""
        switch phase {
        case "write":
            try store.remove(account: account)
            guard try store.read(account: account) == nil else { fatalError("missing fixture") }
            var secret = Data(count: 32)
            let result = secret.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
            guard result == errSecSuccess else { fatalError("random source") }
            try store.put(account: account, secret: secret)
            guard try store.read(account: account) == secret else { fatalError("roundtrip") }
            // Verify invalid inputs fail without touching the existing credential.
            do { try store.put(account: "", secret: secret); fatalError("invalid identity accepted") } catch {}
            do { try store.put(account: account, secret: Data()); fatalError("empty credential accepted") } catch {}
            print("PASS secure store write/read and invalid input rejection; secret redacted")
        case "restart":
            guard let secret = try store.read(account: account), secret.count == 32 else { fatalError("restart persistence") }
            var replacement = Data(count: 48)
            _ = replacement.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 48, $0.baseAddress!) }
            try store.put(account: account, secret: replacement)
            guard try store.read(account: account) == replacement else { fatalError("replacement") }
            try store.remove(account: account); try store.remove(account: account)
            guard try store.read(account: account) == nil else { fatalError("deletion") }
            print("PASS separate-process persistence, replacement and repeated deletion; secret redacted")
        default: fatalError("phase required")
        }
    }
}
