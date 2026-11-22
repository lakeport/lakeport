import CoreGraphics
import CoreText
import Foundation

/// Cross-platform (`iOS` + `macOS`) registry for bundled or directory-loaded `.ttf` / `.otf` fonts,
/// backed by `CTFontManagerRegisterFontsForURL` and `CTFontManagerCreateFontDescriptorsFromURL`.
public final class CoreTextFontRegistry: @unchecked Sendable {
    public static let shared = CoreTextFontRegistry()

    private struct FamilyVariants {
        var regular: CTFontDescriptor?
        var bold: CTFontDescriptor?
        var italic: CTFontDescriptor?
        var boldItalic: CTFontDescriptor?

        func best(bold wantBold: Bool, italic wantItalic: Bool) -> CTFontDescriptor? {
            if wantBold && wantItalic {
                return boldItalic ?? bold ?? italic ?? regular
            }
            if wantBold {
                return bold ?? regular ?? boldItalic ?? italic
            }
            if wantItalic {
                return italic ?? regular ?? boldItalic ?? bold
            }
            return regular ?? bold ?? italic ?? boldItalic
        }

        mutating func insert(_ desc: CTFontDescriptor, isBold: Bool, isItalic: Bool) {
            if isBold && isItalic {
                if boldItalic == nil { boldItalic = desc }
            } else if isBold {
                if bold == nil { bold = desc }
            } else if isItalic {
                if italic == nil { italic = desc }
            } else {
                if regular == nil { regular = desc }
            }
        }
    }

    private let lock = NSLock()
    private var registeredPaths: Set<String> = []
    private var families: [String: FamilyVariants] = [:]

    public init() {}

    /// Normalizes a CSS font-family name token (trims whitespace & quotes, lowercases).
    public static func normalizeFamilyKey(_ raw: String) -> String {
        var s = CssParse.trim(raw)
        if s.count >= 2 {
            if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
                s = String(s.dropFirst().dropLast())
            }
        }
        return CssParse.lower(CssParse.trim(s))
    }

    /// Splits a CSS `font-family` list (`"'LakeportSans', Inter, sans-serif"`) into normalized tokens.
    public static func splitFontFamilies(_ raw: String) -> [String] {
        if raw.isEmpty { return [] }
        return CssParse.splitTopLevel(raw, 0x2C).compactMap { item in
            let k = normalizeFamilyKey(item)
            return k.isEmpty ? nil : k
        }
    }

    /// Registers a single `.ttf` or `.otf` font file URL into process scope and indexes its `CTFontDescriptor`s
    /// by internal family name, PostScript name, and filename stem (including `LakeportSans` -> `Inter` alias).
    @discardableResult
    public func registerFontURL(_ url: URL) -> Bool {
        let stdPath = url.standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: stdPath) else { return false }

        lock.lock()
        let alreadyRegistered = registeredPaths.contains(stdPath)
        lock.unlock()

        if !alreadyRegistered {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }

        guard let cfArray = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !cfArray.isEmpty else {
            return false
        }

        let stemRaw = url.deletingPathExtension().lastPathComponent
        let stemLower = CssParse.lower(stemRaw)
        let stemFamily = Self.stripVariantSuffix(stemLower)
        let fileHintsBold = stemLower.contains("bold") || stemLower.contains("-bd")
        let fileHintsItalic = stemLower.contains("italic") || stemLower.contains("oblique")

        lock.lock()
        defer { lock.unlock() }
        registeredPaths.insert(stdPath)

        for desc in cfArray {
            let familyName = (CTFontDescriptorCopyAttribute(desc, kCTFontFamilyNameAttribute) as? String) ?? ""
            let psName = (CTFontDescriptorCopyAttribute(desc, kCTFontNameAttribute) as? String) ?? ""
            let styleName = CssParse.lower((CTFontDescriptorCopyAttribute(desc, kCTFontStyleNameAttribute) as? String) ?? "")

            var isBold = fileHintsBold || styleName.contains("bold")
            var isItalic = fileHintsItalic || styleName.contains("italic") || styleName.contains("oblique")

            if let traits = CTFontDescriptorCopyAttribute(desc, kCTFontTraitsAttribute) as? [CFString: Any] {
                if let symRaw = traits[kCTFontSymbolicTrait] as? UInt32 {
                    let sym = CTFontSymbolicTraits(rawValue: symRaw)
                    if sym.contains(.traitBold) { isBold = true }
                    if sym.contains(.traitItalic) { isItalic = true }
                }
                if let w = traits[kCTFontWeightTrait] as? Double, w >= 0.2 {
                    isBold = true
                }
            }

            var keys: Set<String> = []
            let famKey = Self.normalizeFamilyKey(familyName)
            if !famKey.isEmpty {
                keys.insert(famKey)
                keys.insert(famKey.replacingOccurrences(of: " ", with: ""))
            }
            let psKey = Self.normalizeFamilyKey(psName)
            if !psKey.isEmpty {
                keys.insert(psKey)
                let strippedPs = Self.stripVariantSuffix(psKey)
                if !strippedPs.isEmpty { keys.insert(strippedPs) }
            }
            if !stemFamily.isEmpty {
                keys.insert(stemFamily)
                let spaced = Self.camelToSpaced(stemRaw)
                if !spaced.isEmpty {
                    keys.insert(spaced)
                }
            }

            // Map LakeportSans <-> Inter <-> Liberation Sans when LakeportSans.ttf is loaded.
            if keys.contains("lakeportsans") || keys.contains("lakeport sans") {
                keys.insert("lakeportsans")
                keys.insert("lakeport sans")
                keys.insert("inter")
            }

            for key in keys {
                var entry = families[key] ?? FamilyVariants()
                entry.insert(desc, isBold: isBold, isItalic: isItalic)
                families[key] = entry
            }
        }
        return true
    }

    /// Registers all `.ttf` and `.otf` files in `directory` (non-recursive).
    @discardableResult
    public func registerFonts(inDirectory directory: URL) -> Int {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var count = 0
        for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let ext = CssParse.lower(item.pathExtension)
            if ext == "ttf" || ext == "otf" {
                if registerFontURL(item) {
                    count += 1
                }
            }
        }
        return count
    }

    @discardableResult
    public func registerFonts(in directory: URL) -> Int {
        registerFonts(inDirectory: directory)
    }

    /// Registers all `.ttf` and `.otf` font resources inside a `Bundle` (root and `fonts/` subdirectory).
    @discardableResult
    public func registerFonts(inBundle bundle: Bundle) -> Int {
        var count = 0
        for ext in ["ttf", "otf"] {
            if let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil) {
                for u in urls where registerFontURL(u) { count += 1 }
            }
            if let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: "fonts") {
                for u in urls where registerFontURL(u) { count += 1 }
            }
        }
        return count
    }

    public func hasRegisteredFamily(_ family: String) -> Bool {
        let key = Self.normalizeFamilyKey(family)
        lock.lock()
        defer { lock.unlock() }
        return families[key] != nil
    }

    public func descriptor(forFamily family: String, weight: Int, italic: Bool) -> CTFontDescriptor? {
        let key = Self.normalizeFamilyKey(family)
        let wantBold = weight >= 600
        lock.lock()
        defer { lock.unlock() }
        return families[key]?.best(bold: wantBold, italic: italic)
    }

    /// Returns a `CTFont` if the first matching family in `familyList` is a registered `.ttf`/`.otf` font,
    /// or `nil` when falling back to system UIKit fonts.
    public func ctFont(
        familyList: String,
        weight: Int,
        italic: Bool,
        size: CGFloat
    ) -> CTFont? {
        let sz = max(size, 1.0)
        for fam in Self.splitFontFamilies(familyList) {
            if Self.isGenericSans(fam) || Self.isGenericSerif(fam) {
                return nil
            }
            if Self.isGenericMono(fam) {
                if let desc = descriptor(forFamily: "lakeportmono", weight: weight, italic: italic) {
                    return CTFontCreateWithFontDescriptor(desc, sz, nil)
                }
                return nil
            }
            if let desc = descriptor(forFamily: fam, weight: weight, italic: italic) {
                return CTFontCreateWithFontDescriptor(desc, sz, nil)
            }
        }
        return nil
    }

    /// Resolves a `CTFont` matching a CSS `font-family` list, `size`, numeric `weight` (`100..900`), and `italic` flag.
    /// If `defaultSansFamily` is provided (e.g. `"lakeportsans"` in the headless Oracle), empty or generic sans-serif
    /// stacks resolve deterministically to that registered font family when available.
    public func resolveCTFont(
        fontFamily: String,
        size: CGFloat,
        weight: Int,
        italic: Bool,
        defaultSansFamily: String? = nil
    ) -> CTFont {
        let sz = max(size, 1.0)
        let wantBold = weight >= 600
        let list = Self.splitFontFamilies(fontFamily)

        for fam in list {
            if Self.isGenericSans(fam) {
                if let def = defaultSansFamily, let desc = descriptor(forFamily: def, weight: weight, italic: italic) {
                    return CTFontCreateWithFontDescriptor(desc, sz, nil)
                }
                return Self.systemCTFont(kind: .sans, size: sz, bold: wantBold, italic: italic)
            }
            if Self.isGenericMono(fam) {
                if let desc = descriptor(forFamily: "lakeportmono", weight: weight, italic: italic) {
                    return CTFontCreateWithFontDescriptor(desc, sz, nil)
                }
                return Self.systemCTFont(kind: .mono, size: sz, bold: wantBold, italic: italic)
            }
            if Self.isGenericSerif(fam) {
                return Self.systemCTFont(kind: .serif, size: sz, bold: wantBold, italic: italic)
            }
            if let desc = descriptor(forFamily: fam, weight: weight, italic: italic) {
                return CTFontCreateWithFontDescriptor(desc, sz, nil)
            }
            // Check system-installed named font before falling through to next fallback in stack.
            if let named = Self.namedSystemCTFont(name: fam, size: sz, bold: wantBold, italic: italic) {
                return named
            }
        }

        if let def = defaultSansFamily, let desc = descriptor(forFamily: def, weight: weight, italic: italic) {
            return CTFontCreateWithFontDescriptor(desc, sz, nil)
        }
        return Self.systemCTFont(kind: .sans, size: sz, bold: wantBold, italic: italic)
    }

    // MARK: - Helpers

    private enum GenericKind {
        case sans
        case mono
        case serif
    }

    private static func isGenericSans(_ fam: String) -> Bool {
        switch fam {
        case "sans-serif", "ui-sans-serif", "system-ui", "-apple-system", "blinkmacsystemfont":
            return true
        default:
            return false
        }
    }

    private static func isGenericMono(_ fam: String) -> Bool {
        switch fam {
        case "monospace", "ui-monospace":
            return true
        default:
            return false
        }
    }

    private static func isGenericSerif(_ fam: String) -> Bool {
        switch fam {
        case "serif", "ui-serif":
            return true
        default:
            return false
        }
    }

    private static func namedSystemCTFont(name: String, size: CGFloat, bold: Bool, italic: Bool) -> CTFont? {
        let attrs: [CFString: Any] = [kCTFontFamilyNameAttribute: name]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, Set([kCTFontFamilyNameAttribute as CFString]) as CFSet) else {
            return nil
        }
        var font = CTFontCreateWithFontDescriptor(matched, size, nil)
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let styled = CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) {
            font = styled
        }
        return font
    }

    private static func systemCTFont(kind: GenericKind, size: CGFloat, bold: Bool, italic: Bool) -> CTFont {
        var base: CTFont
        switch kind {
        case .mono:
            base = CTFontCreateWithName("Menlo-Regular" as CFString, size, nil)
        case .serif:
            base = CTFontCreateWithName("TimesNewRomanPSMT" as CFString, size, nil)
        case .sans:
            base = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        }
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let styled = CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, traits) {
            base = styled
        }
        return base
    }

    private static func stripVariantSuffix(_ lowerStem: String) -> String {
        let suffixes = [
            "-bolditalic", "_bolditalic", "bolditalic",
            "-regular", "_regular",
            "-bold", "_bold",
            "-italic", "_italic",
            "-medium", "_medium",
            "-semibold", "_semibold",
            "-light", "_light"
        ]
        for suf in suffixes where lowerStem.hasSuffix(suf) && lowerStem.count > suf.count {
            return String(lowerStem.dropLast(suf.count))
        }
        return lowerStem
    }

    private static func camelToSpaced(_ raw: String) -> String {
        let base = stripVariantSuffix(CssParse.lower(raw))
        var out: [Character] = []
        let chars = Array(raw)
        for idx in chars.indices {
            let c = chars[idx]
            if c == "-" || c == "_" { break }
            if idx > 0 && c.isUppercase && chars[idx - 1].isLowercase {
                out.append(" ")
            }
            out.append(contentsOf: String(c).lowercased())
        }
        let s = CssParse.trim(String(out))
        return s.isEmpty ? base : s
    }
}
