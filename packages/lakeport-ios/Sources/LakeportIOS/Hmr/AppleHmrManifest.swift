import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Signed Mach-O HMR generation manifest (`lakeport.native-dev/1`) and verifier
/// for iOS Simulator and macOS native development sessions.
///
/// Verifies:
/// 1. Schema, ABI (`runtimeAbi == 5`, `wireSchema == 3`, `moduleAbi == 2`), and platform match.
/// 2. Strictly monotonic `sequence` and anti-replay `nonce` uniqueness + timestamp freshness.
/// 3. P-256 ECDSA signature over canonical manifest fields (DER or raw 64-byte IEEE P1363).
/// 4. Optional (or required) HMAC-SHA256 authentication tag using constant-time comparison.
/// 5. Exact SHA-256 digests of the Mach-O `.dylib` and `.lpcss` stylesheet bytes.
/// 6. Mach-O 64-bit / universal binary magic header validation before staging read-only (`0o500`).
public struct AppleHmrManifest: Decodable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case module
        case styles
    }

    public let schema: String
    public let platform: NativeAppConfiguration.Platform
    public let kind: Kind
    public let sequence: UInt64
    public let nonce: String
    public let issuedAtEpochSeconds: Int64
    public let runtimeAbi: UInt32
    public let wireSchema: UInt32
    public let moduleAbi: UInt32
    public let stylePath: String
    public let styleSha256: String
    public let modulePath: String?
    public let moduleSha256: String?
    public let baseModuleSha256: String?
    public let ecdsaSignature: String
    public let hmacSha256: String?

    public struct Failure: Error, CustomStringConvertible, Sendable {
        public let description: String
        public init(_ description: String) { self.description = description }
    }

    /// Canonical signing string bound to every security-relevant manifest field.
    /// Both P-256 ECDSA and HMAC-SHA256 sign/authenticate these exact UTF-8 bytes.
    public var canonicalSignedBytes: Data {
        let fields: [String] = [
            "lakeport.native-dev/1",
            platform.rawValue,
            kind.rawValue,
            String(sequence),
            nonce,
            String(issuedAtEpochSeconds),
            String(runtimeAbi),
            String(wireSchema),
            String(moduleAbi),
            stylePath,
            styleSha256.lowercased(),
            modulePath ?? "",
            (moduleSha256 ?? "").lowercased(),
            (baseModuleSha256 ?? "").lowercased()
        ]
        return Data(fields.joined(separator: "\n").utf8)
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 64 * 1024 else {
            throw Failure("Apple HMR manifest exceeds 64 KiB budget")
        }
        let manifest: Self
        do {
            manifest = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw Failure("malformed Apple HMR manifest JSON: \(error)")
        }
        try manifest.validateStructure()
        return manifest
    }

    private static func isSha256Hex(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    private func validateStructure() throws {
        guard schema == "lakeport.native-dev/1",
              runtimeAbi == 5, wireSchema == 3, moduleAbi == 2 else {
            throw Failure("unsupported Apple HMR manifest schema or ABI contract")
        }
        guard sequence > 0 else {
            throw Failure("Apple HMR manifest sequence must be positive")
        }
        guard nonce.utf8.count >= 16, nonce.utf8.count <= 128,
              nonce.utf8.allSatisfy({ $0 >= 33 && $0 <= 126 }) else {
            throw Failure("Apple HMR manifest nonce must be 16..128 printable ASCII bytes")
        }
        guard NativeAppConfiguration.validRelativeAsset(stylePath),
              Self.isSha256Hex(styleSha256) else {
            throw Failure("invalid stylesheet path or sha256 in Apple HMR manifest")
        }
        switch kind {
        case .module:
            guard let mPath = modulePath, NativeAppConfiguration.validRelativeAsset(mPath),
                  let mSha = moduleSha256, Self.isSha256Hex(mSha) else {
                throw Failure("module HMR manifest requires valid modulePath and moduleSha256")
            }
        case .styles:
            guard let base = baseModuleSha256, Self.isSha256Hex(base) else {
                throw Failure("styles HMR manifest requires valid baseModuleSha256")
            }
        }
        guard !ecdsaSignature.isEmpty, ecdsaSignature.utf8.count <= 512 else {
            throw Failure("missing or oversized ECDSA signature in Apple HMR manifest")
        }
        if let hmac = hmacSha256 {
            guard Self.isSha256Hex(hmac) else {
                throw Failure("malformed hmacSha256 hex digest in Apple HMR manifest")
            }
        }
    }
}

/// Verified, immutably staged HMR artifact ready for `NativeRuntimeSession`.
public struct VerifiedAppleHmrArtifact: Sendable {
    public let manifest: AppleHmrManifest
    public let stylesheet: Data
    public let stagedModuleURL: URL?
    public let moduleSha256: String?
}

/// Stateful verifier enforcing P-256 ECDSA + optional HMAC-SHA256 + anti-replay
/// monotonic sequence & nonce tracking + immutable read-only Mach-O staging.
public final class AppleHmrVerifier {
    public struct TrustPolicy: Sendable {
        public let expectedPlatform: NativeAppConfiguration.Platform
        /// P-256 public key in PEM, base64 DER (x9.63/SPKI), or base64 raw 64-byte form.
        public let ecdsaPublicKey: String
        /// Optional 32-byte lowercase hex HMAC-SHA256 key.
        public let hmacKeyHex: String?
        public let requireHmac: Bool
        /// Maximum allowed clock skew/age in seconds (0 disables wall-clock age check).
        public let maxAgeSeconds: Int64
        /// Private directory where verified Mach-O `.dylib` generations are staged read-only.
        public let stagingDirectory: URL

        public init(expectedPlatform: NativeAppConfiguration.Platform,
                    ecdsaPublicKey: String,
                    hmacKeyHex: String? = nil,
                    requireHmac: Bool = false,
                    maxAgeSeconds: Int64 = 300,
                    stagingDirectory: URL) {
            self.expectedPlatform = expectedPlatform
            self.ecdsaPublicKey = ecdsaPublicKey
            self.hmacKeyHex = hmacKeyHex
            self.requireHmac = requireHmac
            self.maxAgeSeconds = maxAgeSeconds
            self.stagingDirectory = stagingDirectory
        }
    }

    private let policy: TrustPolicy
    private let hmacKeyData: Data?
    #if canImport(CryptoKit)
    private let publicKey: P256.Signing.PublicKey
    #endif
    private var lastSequence: UInt64 = 0
    private var seenNonces: Set<String> = []
    private var nonceOrder: [String] = []
    private let maxTrackedNonces = 4096

    public init(policy: TrustPolicy) throws {
        self.policy = policy
        if let hex = policy.hmacKeyHex {
            guard let decoded = Self.decodeHex(hex), decoded.count == 32 else {
                throw AppleHmrManifest.Failure("HMAC key must be 64 lowercase hex characters (32 bytes)")
            }
            self.hmacKeyData = decoded
        } else if policy.requireHmac {
            throw AppleHmrManifest.Failure("TrustPolicy requires HMAC authentication but hmacKeyHex is nil")
        } else {
            self.hmacKeyData = nil
        }

        #if canImport(CryptoKit)
        self.publicKey = try Self.parseP256PublicKey(policy.ecdsaPublicKey)
        #else
        throw AppleHmrManifest.Failure("AppleHmrVerifier requires CryptoKit on Apple platforms")
        #endif

        try FileManager.default.createDirectory(at: policy.stagingDirectory, withIntermediateDirectories: true)
    }

    public func verifyAndStage(
        manifestBytes: Data,
        nowEpochSeconds: Int64 = Int64(Date().timeIntervalSince1970),
        fetchStylesheet: (String) throws -> Data,
        fetchModule: ((String) throws -> Data)? = nil
    ) throws -> VerifiedAppleHmrArtifact {
        let manifest = try AppleHmrManifest.decode(manifestBytes)
        guard manifest.platform == policy.expectedPlatform else {
            throw AppleHmrManifest.Failure("manifest platform \(manifest.platform.rawValue) does not match \(policy.expectedPlatform.rawValue)")
        }
        guard manifest.sequence > lastSequence else {
            throw AppleHmrManifest.Failure("replayed or out-of-order HMR sequence \(manifest.sequence) <= \(lastSequence)")
        }
        guard !seenNonces.contains(manifest.nonce) else {
            throw AppleHmrManifest.Failure("replayed HMR nonce rejected")
        }
        if policy.maxAgeSeconds > 0 {
            let delta = abs(nowEpochSeconds - manifest.issuedAtEpochSeconds)
            guard delta <= policy.maxAgeSeconds else {
                throw AppleHmrManifest.Failure("expired or future-dated HMR manifest (delta=\(delta)s)")
            }
        }

        let signedPayload = manifest.canonicalSignedBytes
        try verifyEcdsa(signatureString: manifest.ecdsaSignature, payload: signedPayload)
        if let hmacKey = hmacKeyData {
            guard let tagHex = manifest.hmacSha256 else {
                if policy.requireHmac {
                    throw AppleHmrManifest.Failure("missing required hmacSha256 authentication tag")
                }
                // If HMAC key is provided and tag is present we check it; if requireHmac is false and absent, allow.
                return try finishStaging(manifest: manifest, fetchStylesheet: fetchStylesheet, fetchModule: fetchModule)
            }
            try verifyHmac(expectedHex: tagHex, key: hmacKey, payload: signedPayload)
        } else if policy.requireHmac {
            throw AppleHmrManifest.Failure("missing required HMAC key")
        }

        return try finishStaging(manifest: manifest, fetchStylesheet: fetchStylesheet, fetchModule: fetchModule)
    }

    private func finishStaging(
        manifest: AppleHmrManifest,
        fetchStylesheet: (String) throws -> Data,
        fetchModule: ((String) throws -> Data)?
    ) throws -> VerifiedAppleHmrArtifact {
        let styleBytes = try fetchStylesheet(manifest.stylePath)
        let styleDigest = Self.sha256Hex(styleBytes)
        guard Self.constantTimeEqual(styleDigest, manifest.styleSha256.lowercased()) else {
            throw AppleHmrManifest.Failure("stylesheet sha256 mismatch")
        }

        var stagedURL: URL?
        if manifest.kind == .module {
            guard let mPath = manifest.modulePath, let mSha = manifest.moduleSha256,
                  let loader = fetchModule else {
                throw AppleHmrManifest.Failure("module loader required for module HMR manifest")
            }
            let moduleBytes = try loader(mPath)
            guard Self.isValidMachO(moduleBytes) else {
                throw AppleHmrManifest.Failure("candidate module is not a valid 64-bit/universal Mach-O binary")
            }
            let moduleDigest = Self.sha256Hex(moduleBytes)
            guard Self.constantTimeEqual(moduleDigest, mSha.lowercased()) else {
                throw AppleHmrManifest.Failure("module Mach-O sha256 mismatch")
            }
            stagedURL = try stageImmutableModule(moduleBytes, sequence: manifest.sequence, shaPrefix: String(moduleDigest.prefix(16)))
        }

        // Record anti-replay state ONLY after every cryptographic & integrity check succeeded.
        lastSequence = manifest.sequence
        seenNonces.insert(manifest.nonce)
        nonceOrder.append(manifest.nonce)
        if nonceOrder.count > maxTrackedNonces {
            let oldest = nonceOrder.removeFirst()
            seenNonces.remove(oldest)
        }

        return VerifiedAppleHmrArtifact(
            manifest: manifest,
            stylesheet: styleBytes,
            stagedModuleURL: stagedURL,
            moduleSha256: manifest.moduleSha256?.lowercased()
        )
    }

    private func stageImmutableModule(_ bytes: Data, sequence: UInt64, shaPrefix: String) throws -> URL {
        let unique = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)
        let tmpURL = policy.stagingDirectory.appendingPathComponent(".tmp-gen-\(sequence)-\(unique).dylib")
        let finalURL = policy.stagingDirectory.appendingPathComponent("gen-\(sequence)-\(shaPrefix)-\(unique).dylib")
        try bytes.write(to: tmpURL, options: .atomic)
        // Lock permissions to owner read+execute (0o500) so the staged Mach-O is immutable while dlopen'd.
        guard chmod(tmpURL.path, 0o500) == 0 else {
            try? FileManager.default.removeItem(at: tmpURL)
            throw AppleHmrManifest.Failure("failed to chmod staged Mach-O dylib to 0500")
        }
        try FileManager.default.moveItem(at: tmpURL, to: finalURL)
        return finalURL
    }

    public static func isValidMachO(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let magic = data.withUnsafeBytes { raw -> UInt32 in
            raw.load(as: UInt32.self)
        }
        // MH_MAGIC_64 (0xfeedfacf), MH_CIGAM_64 (0xcffaedfe), FAT_MAGIC/FAT_CIGAM (0xcafebabe/0xbebafeca), FAT_MAGIC_64 (0xcafebabf/0xbfbafeca)
        return magic == 0xfeedfacf || magic == 0xcffaedfe || magic == 0xcafebabe || magic == 0xbebafeca || magic == 0xcafebabf || magic == 0xbfbafeca
    }

    #if canImport(CryptoKit)
    private static func parseP256PublicKey(_ raw: String) throws -> P256.Signing.PublicKey {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("BEGIN PUBLIC KEY") {
            return try P256.Signing.PublicKey(pemRepresentation: trimmed)
        }
        guard let decoded = Data(base64Encoded: trimmed) else {
            throw AppleHmrManifest.Failure("invalid base64/PEM P-256 public key")
        }
        if decoded.count == 64 {
            return try P256.Signing.PublicKey(rawRepresentation: decoded)
        }
        if decoded.count == 65, decoded[0] == 0x04 {
            return try P256.Signing.PublicKey(x963Representation: decoded)
        }
        return try P256.Signing.PublicKey(derRepresentation: decoded)
    }

    private func verifyEcdsa(signatureString: String, payload: Data) throws {
        guard let sigBytes = Data(base64Encoded: signatureString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AppleHmrManifest.Failure("invalid base64 ECDSA signature")
        }
        let signature: P256.Signing.ECDSASignature
        if sigBytes.count == 64 {
            signature = try P256.Signing.ECDSASignature(rawRepresentation: sigBytes)
        } else {
            signature = try P256.Signing.ECDSASignature(derRepresentation: sigBytes)
        }
        guard publicKey.isValidSignature(signature, for: payload) else {
            throw AppleHmrManifest.Failure("P-256 ECDSA signature verification failed")
        }
    }

    private func verifyHmac(expectedHex: String, key: Data, payload: Data) throws {
        let symKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: payload, using: symKey)
        let computedHex = mac.map { String(format: "%02x", $0) }.joined()
        guard Self.constantTimeEqual(computedHex, expectedHex.lowercased()) else {
            throw AppleHmrManifest.Failure("HMAC-SHA256 authentication tag mismatch")
        }
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Helper for dev tools & tests to sign a manifest with a P-256 private key + optional HMAC key.
    public static func signCanonicalPayload(
        _ payload: Data,
        privateKey: P256.Signing.PrivateKey,
        hmacKeyHex: String? = nil
    ) throws -> (ecdsaBase64: String, hmacHex: String?) {
        let sig = try privateKey.signature(for: payload)
        let ecdsaB64 = sig.derRepresentation.base64EncodedString()
        var hmacOut: String?
        if let hex = hmacKeyHex {
            guard let keyData = decodeHex(hex), keyData.count == 32 else {
                throw AppleHmrManifest.Failure("HMAC key must be 32 bytes hex")
            }
            let mac = HMAC<SHA256>.authenticationCode(for: payload, using: SymmetricKey(data: keyData))
            hmacOut = mac.map { String(format: "%02x", $0) }.joined()
        }
        return (ecdsaB64, hmacOut)
    }
    #else
    private func verifyEcdsa(signatureString: String, payload: Data) throws {
        throw AppleHmrManifest.Failure("CryptoKit unavailable")
    }
    private func verifyHmac(expectedHex: String, key: Data, payload: Data) throws {
        throw AppleHmrManifest.Failure("CryptoKit unavailable")
    }
    public static func sha256Hex(_ data: Data) -> String { "" }
    #endif

    public static func decodeHex(_ hex: String) -> Data? {
        let bytes = Array(hex.utf8)
        guard bytes.count % 2 == 0 else { return nil }
        var out = Data(capacity: bytes.count / 2)
        for i in stride(from: 0, to: bytes.count, by: 2) {
            guard let hi = hexNibble(bytes[i]), let lo = hexNibble(bytes[i + 1]) else { return nil }
            out.append((hi << 4) | lo)
        }
        return out
    }

    private static func hexNibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: return c - 48
        case 97...102: return c - 87
        case 65...70: return c - 55
        default: return nil
        }
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }
}
