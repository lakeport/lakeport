import Foundation

/// Current native app bootstrap contract. This config never selects a semantic
/// implementation or fallback; the executable links its actual Lean runtime.
public struct NativeAppConfiguration: Decodable, Sendable {
    public enum Platform: String, Decodable, Sendable { case ios, macos }
    public struct Window: Decodable, Sendable { public let width: Float, height: Float }
    public struct Asset: Decodable, Sendable { public let path: String, sha256: String }
    public struct Font: Decodable, Sendable {
        public let path: String, sha256: String
        public let families: [String]
        public let weight: Int
        public let italic: Bool
    }
    public struct Buffers: Decodable, Sendable {
        public let input: UInt32, publicBytes: UInt32, held: UInt32
        private enum CodingKeys: String, CodingKey { case input, publicBytes = "public", held }
    }
    public struct DevTransport: Decodable, Sendable {
        public let url: String
        public let publicKey: String
        public let hmacKey: String?
        public let requireHmac: Bool?
    }
    public let schema: String
    public let platform: Platform
    public let name: String, title: String, bundleId: String
    public let runtimeAbi: UInt32, wireSchema: UInt32, moduleAbi: UInt32
    public let hostEpoch: [UInt32]
    public let nodeCapacity: UInt32
    public let window: Window
    public let stylesheet: Asset
    public let fonts: [Font]
    public let fallbackFamily: String
    public let systemFonts: Bool
    public let bufferLimits: Buffers
    public let requirements: [String]
    public let development: Bool?
    public let devTransport: DevTransport?

    public struct Failure: Error, CustomStringConvertible, Sendable {
        public let description: String
        public init(_ description: String) { self.description = description }
    }
    public static let supportedRequirements: Set<String> = ["native-runtime/5", "wire/3", "native-frame/1"]

    public static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= 128*1024 else { throw Failure("native app configuration exceeds its byte budget") }
        let object = try JSONSerialization.jsonObject(with: bytes)
        try keys(object, allowed: ["schema","platform","name","title","bundleId","runtimeAbi","wireSchema","moduleAbi",
                                   "hostEpoch","nodeCapacity","window","stylesheet","fonts","fallbackFamily","systemFonts","bufferLimits","requirements","development","devTransport"])
        guard let root = object as? [String: Any] else { throw Failure("native app configuration must be an object") }
        try keys(root["window"], allowed: ["width","height"])
        try keys(root["stylesheet"], allowed: ["path","sha256"])
        try keys(root["bufferLimits"], allowed: ["input","public","held"])
        if let devTransportObj = root["devTransport"], !(devTransportObj is NSNull) {
            try keys(devTransportObj, allowed: ["url","publicKey","hmacKey","requireHmac"])
        }
        guard let fonts = root["fonts"] as? [Any] else { throw Failure("native app fonts must be an array") }
        for font in fonts { try keys(font,allowed: ["path","sha256","families","weight","italic"]) }
        let value = try JSONDecoder().decode(Self.self,from: bytes)
        try value.validate(); return value
    }
    private static func keys(_ object: Any?, allowed: Set<String>) throws {
        guard let object = object as? [String: Any], Set(object.keys).isSubset(of: allowed) else {
            throw Failure("native app configuration has unsupported fields or a malformed object")
        }
    }
    public static func validRelativeAsset(_ value: String) -> Bool {
        let parts = value.split(separator: "/",omittingEmptySubsequences: false)
        return !value.isEmpty && value.utf8.count <= 512 && !value.contains("\\") && !value.contains(":") &&
            !value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 } &&
            !parts.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }
    private static func hash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    private static func string(_ value: String, max: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= max && !value.utf8.contains(0)
    }
    private func validate() throws {
        guard schema == "lakeport.apple-app/2", runtimeAbi == 5, wireSchema == 3, moduleAbi == 2 else {
            throw Failure("native app schema/runtime/wire/module contract is unsupported")
        }
        guard Self.string(name,max: 128), Self.validRelativeAsset(name), !name.contains("/"),
              Self.string(title,max: 1024), Self.string(bundleId,max: 255),
              bundleId.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 }),
              bundleId.split(separator: ".",omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty }) else { throw Failure("invalid native app identity") }
        guard hostEpoch.count == 3, hostEpoch.allSatisfy({ $0 > 0 }), nodeCapacity > 0, nodeCapacity <= 16_777_216,
              window.width.isFinite, window.height.isFinite, window.width >= 1, window.height >= 1,
              window.width <= 8192, window.height <= 8192 else { throw Failure("invalid native epoch/capacity/window") }
        guard Self.validRelativeAsset(stylesheet.path), stylesheet.path == "bundle.lpcss", Self.hash(stylesheet.sha256),
              fonts.count <= 128, Self.string(fallbackFamily,max: 512), !fonts.isEmpty || systemFonts else { throw Failure("invalid native stylesheet/font configuration") }
        var paths = Set<String>()
        for font in fonts {
            guard Self.validRelativeAsset(font.path), font.path.hasPrefix("fonts/"),
                  font.path.lowercased().hasSuffix(".ttf") || font.path.lowercased().hasSuffix(".otf"),
                  Self.hash(font.sha256), (1...1000).contains(font.weight), !font.families.isEmpty, font.families.count <= 16,
                  font.families.allSatisfy({ Self.string($0,max: 512) }), paths.insert(font.path.lowercased()).inserted else {
                throw Failure("invalid/duplicate immutable font asset")
            }
        }
        guard bufferLimits.input >= 128, bufferLimits.publicBytes >= 56, bufferLimits.held >= 56,
              bufferLimits.input <= UInt32(Int32.max), bufferLimits.publicBytes <= UInt32(Int32.max), bufferLimits.held <= UInt32(Int32.max),
              Set(requirements).count == requirements.count, Set(requirements).isSubset(of: Self.supportedRequirements) else {
            throw Failure("unsupported native buffer/required capability contract")
        }
        if development == true {
            guard let transport = devTransport,
                  Self.string(transport.url, max: 2048),
                  let parsedUrl = URL(string: transport.url),
                  let scheme = parsedUrl.scheme?.lowercased(),
                  (scheme == "https" || (scheme == "http" && (parsedUrl.host == "127.0.0.1" || parsedUrl.host == "localhost" || parsedUrl.host == "::1"))),
                  Self.string(transport.publicKey, max: 4096) else {
                throw Failure("signed native development transport must be configured before enabling development")
            }
            if let hmac = transport.hmacKey {
                guard Self.hash(hmac) else { throw Failure("invalid native development HMAC key") }
            } else if transport.requireHmac == true {
                throw Failure("signed native development transport requires an HMAC key when requireHmac is true")
            }
        } else if devTransport != nil {
            throw Failure("devTransport requires development=true")
        }
    }
}
