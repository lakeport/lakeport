#if canImport(CoreText) && canImport(CoreGraphics)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation

/// A font snapshot backed by copied data, never a path that can change during
/// reload. No process-global CTFontManager registration is needed.
@MainActor
public struct NativeCoreTextFontFace {
    fileprivate let template: CTFont
    fileprivate let aliases: [String]
    fileprivate let weight: Int
    fileprivate let italic: Bool

    public init(data: Data, aliases: [String], weight: Int = 400, italic: Bool = false) throws {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024, (1...1000).contains(weight) else {
            throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid immutable font data/weight")
        }
        let snapshot = data.withUnsafeBytes { Data(bytes: $0.baseAddress!, count: $0.count) }
        guard let provider = CGDataProvider(data: snapshot as CFData), let graphics = CGFont(provider) else {
            throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid immutable font data/weight")
        }
        let font = CTFontCreateWithGraphicsFont(graphics, 16, nil, nil)
        self.init(template: font, aliases: aliases, weight: weight, italic: italic)
    }

    fileprivate init(template: CTFont, aliases: [String], weight: Int, italic: Bool) {
        self.template = template; self.weight = weight; self.italic = italic
        self.aliases = aliases + [CTFontCopyFamilyName(template) as String, CTFontCopyPostScriptName(template) as String]
    }
}

/// All available faces and generic fallbacks are captured at construction. Old
/// frame leases keep this environment alive through their text provider. Asset
/// or system-font configuration changes create a new provider/environment ID;
/// replacing files underneath an installed frame cannot change its font data.
@MainActor
public final class NativeCoreTextFonts {
    private let families: [String: [NativeCoreTextFontFace]]
    private let fallback: [NativeCoreTextFontFace]

    /// Bundled aliases win over the explicitly selected system families. System
    /// generic fonts are opt-in, with an explicit fallback family either way.
    public init(faces: [NativeCoreTextFontFace], systemFamilies: [String] = [],
                includeSystemGenerics: Bool = true, fallbackFamily: String = "system-ui") throws {
        var indexed: [String: [NativeCoreTextFontFace]] = [:]
        func insert(_ face: NativeCoreTextFontFace) {
            for alias in Set(face.aliases.map { $0.lowercased() }) where !alias.isEmpty { indexed[alias, default: []].append(face) }
        }
        for face in faces { insert(face) }
        var requests = systemFamilies.map { ($0, $0) }
        if includeSystemGenerics {
            guard let system = CTFontCreateUIFontForLanguage(.system, 16, nil),
                  let mono = CTFontCreateUIFontForLanguage(.userFixedPitch, 16, nil) else {
                throw NativeTextFailure(LP_NATIVE_MEASUREMENT_FAILED, "system generic font snapshot unavailable")
            }
            let systemName = CTFontCopyFamilyName(system) as String, monoName = CTFontCopyFamilyName(mono) as String
            requests += ["system-ui", "sans-serif", "ui-sans-serif", "-apple-system"].map { ($0, systemName) }
            requests += ["monospace", "ui-monospace"].map { ($0, monoName) }
            requests += ["serif", "ui-serif"].map { ($0, "Times New Roman") }
        }
        let weights: [(Int, Double)] = [(100,-0.8),(200,-0.6),(300,-0.4),(400,0),(500,0.23),(600,0.3),(700,0.4),(800,0.56),(900,0.62)]
        for (alias, family) in requests {
            // An application-provided family remains authoritative.
            if indexed[alias.lowercased()] != nil { continue }
            var captured: [NativeCoreTextFontFace] = []
            for (weight, trait) in weights {
                for italic in [false, true] {
                    let traits: [CFString: Any] = [kCTFontWeightTrait: NSNumber(value: trait),
                        kCTFontSymbolicTrait: NSNumber(value: italic ? CTFontSymbolicTraits.traitItalic.rawValue : 0)]
                    let descriptor = CTFontDescriptorCreateWithAttributes([
                        kCTFontFamilyNameAttribute: family, kCTFontTraitsAttribute: traits
                    ] as CFDictionary)
                    guard let match = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, nil) else { continue }
                    let font = CTFontCreateWithFontDescriptor(match, 16, nil)
                    guard (CTFontCopyFamilyName(font) as String).caseInsensitiveCompare(family) == .orderedSame else { continue }
                    captured.append(.init(template: font, aliases: [alias], weight: weight, italic: italic))
                }
            }
            guard !captured.isEmpty else { throw NativeTextFailure(LP_NATIVE_MEASUREMENT_FAILED, "selected system font family unavailable: \(family)") }
            // Index only this explicit alias. Internal family aliases of system
            // faces must not replace bundled families or earlier list choices.
            indexed[alias.lowercased()] = captured
        }
        guard let fallback = indexed[fallbackFamily.lowercased()], !fallback.isEmpty else {
            throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "explicit fallback font family unavailable")
        }
        self.families = indexed; self.fallback = fallback
    }

    public func resolve(_ request: NativeCoreTextFontRequest) throws -> CTFont {
        guard request.size.isFinite, request.size > 0 else { throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid font resolution size") }
        let choices = try NativeFontFamilies.decode(request.families)
        let faces = choices.lazy.compactMap { self.families[$0.lowercased()] }.first ?? fallback
        // Prefer the requested slant before CSS weight matching, retaining source
        // order for equally suitable explicit faces. No synthetic font mutation.
        let slant = faces.filter { $0.italic == request.italic }
        let candidates = slant.isEmpty ? faces : slant
        let target = max(1, min(1000, request.weight))
        let selected = candidates[NativeFontFamilies.preferredWeight(in: candidates.map(\.weight), target: target)!]
        return CTFontCreateCopyWithAttributes(selected.template, request.size, nil, nil)
    }

    public func backend(limits: NativeCoreTextBackend.Limits = .init()) throws -> NativeCoreTextBackend {
        try NativeCoreTextBackend(limits: limits) { [self] in try resolve($0) }
    }
}
#endif
