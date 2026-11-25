import Foundation

// MARK: - TagKind

/// Element kinds shared by `.lpcss` v1 selector `tagMatch` and the `LPST` v1 `tagKind` byte (0 = div .. 15 = a),
/// plus selector-only codes `0xFE` (`:root`) and `0xFF` (`*`), and runtime-only kinds `RAW_TEXT` (-1) and `DOCUMENT` (-2).
public enum TagKind {
    public static let DIV = 0
    public static let SPAN = 1
    public static let HEADER = 2
    public static let SECTION = 3
    public static let MAIN = 4
    public static let ASIDE = 5
    public static let FOOTER = 6
    public static let NAV = 7
    public static let H1 = 8
    public static let H2 = 9
    public static let H3 = 10
    public static let P = 11
    public static let BUTTON = 12
    public static let INPUT = 13
    public static let TEXTAREA = 14
    public static let A = 15

    public static let COUNT = 16
    public static let MATCH_ROOT = 0xFE
    public static let MATCH_ANY = 0xFF
    public static let RAW_TEXT = -1
    public static let DOCUMENT = -2

    public static let NAMES = [
        "div", "span", "header", "section", "main", "aside", "footer", "nav",
        "h1", "h2", "h3", "p", "button", "input", "textarea", "a"
    ]

    public static func isWire(_ k: Int) -> Bool { k >= 0 && k < COUNT }
    public static func isValidMatch(_ m: Int) -> Bool { isWire(m) || m == MATCH_ROOT || m == MATCH_ANY }

    public static func name(_ k: Int) -> String {
        if isWire(k) { return NAMES[k] }
        if k == MATCH_ROOT { return ":root" }
        if k == MATCH_ANY { return "*" }
        if k == RAW_TEXT { return "#text" }
        if k == DOCUMENT { return "#document" }
        return "tag\(k)"
    }

    public static func fromName(_ n: String) -> Int {
        NAMES.firstIndex(of: n) ?? -1
    }

    public static func isHeading(_ k: Int) -> Bool { k == H1 || k == H2 || k == H3 }
    public static func isFormControl(_ k: Int) -> Bool { k == BUTTON || k == INPUT || k == TEXTAREA }
}

// MARK: - StyledNode

public enum PseudoBits {
    public static let HOVER = 1
    public static let FOCUS = 2
    public static let ACTIVE = 4
    public static let DISABLED = 8
    public static let BEFORE = 0x10
    public static let AFTER = 0x20
    public static let PLACEHOLDER = 0x40
    public static let CLASS_MASK = 0x0F
    public static let ELEMENT_MASK = 0x70
}

public enum StandardAttributeValue: Equatable, Sendable {
    case unknown
    case absent
    case present(String)
}

public protocol StyledNode: AnyObject {
    func tagKind() -> Int
    func styleParent() -> StyledNode?
    func selectorOrigin() -> StyledNode
    func styleChildren() -> [StyledNode]
    func hasClass(_ name: String) -> Bool
    func classList() -> [String]
    func standardAttribute(_ name: String) -> StandardAttributeValue
    func dataAttr(_ name: String) -> String?
    func pseudoState() -> Int
    /// Element-attached custom properties: `(name: "--x", value: raw)` pairs in LPST order (later wins).
    func inlineCustomProperties() -> [(String, String)]?
}

public extension StyledNode {
    func standardAttribute(_ name: String) -> StandardAttributeValue { .unknown }
    func selectorOrigin() -> StyledNode { self }
    func styleChildren() -> [StyledNode] { [] }
}

// MARK: - ViewportContext

public struct ViewportContext: Equatable, Sendable {
    public let widthDp: Float
    public let heightDp: Float
    public let density: Float
    public let dark: Bool
    public let fontScale: Float
    public let print: Bool
    public let reducedMotion: Bool
    public let pointer: Int // 0 none, 1 coarse, 2 fine
    public let anyHover: Bool
    public let anyPointer: Int // bit0 coarse, bit1 fine
    public let hoverCapable: Bool

    public init(widthDp: Float, heightDp: Float, density: Float = 1.0, dark: Bool = false, fontScale: Float = 1.0, hoverCapable: Bool? = nil, print: Bool = false, reducedMotion: Bool = false, pointer: Int? = nil, anyHover: Bool? = nil, anyPointer: Int? = nil) {
        #if os(macOS)
        self.hoverCapable = hoverCapable ?? true
        #else
        self.hoverCapable = hoverCapable ?? false
        #endif
        self.print = print; self.reducedMotion = reducedMotion
        self.pointer = pointer ?? (self.hoverCapable ? 2 : 1)
        self.anyHover = anyHover ?? self.hoverCapable
        self.anyPointer = anyPointer ?? (self.pointer == 0 ? 0 : self.pointer == 1 ? 1 : 2)
        self.widthDp = widthDp
        self.heightDp = heightDp
        self.density = density
        self.dark = dark
        self.fontScale = fontScale > 0 ? fontScale : 1.0
    }

    public func withSize(_ w: Float, _ h: Float) -> ViewportContext {
        ViewportContext(widthDp: w, heightDp: h, density: density, dark: dark, fontScale: fontScale, hoverCapable: hoverCapable, print: print, reducedMotion: reducedMotion, pointer: pointer, anyHover: anyHover, anyPointer: anyPointer)
    }

    public func withDark(_ d: Bool) -> ViewportContext {
        ViewportContext(widthDp: widthDp, heightDp: heightDp, density: density, dark: d, fontScale: fontScale, hoverCapable: hoverCapable, print: print, reducedMotion: reducedMotion, pointer: pointer, anyHover: anyHover, anyPointer: anyPointer)
    }

    public func matchesRequirements(_ mask: Int) -> Bool {
        let values = [!print, print, reducedMotion, !reducedMotion, hoverCapable, !hoverCapable,
                      pointer == 0, pointer == 1, pointer == 2, anyHover, !anyHover,
                      anyPointer == 0, anyPointer & 1 != 0, anyPointer & 2 != 0]
        if mask & ~0x3fff != 0 { return false }
        for i in values.indices where mask & (1 << i) != 0 && !values[i] { return false }
        return true
    }

    public func sameMedia(_ other: ViewportContext?) -> Bool {
        guard let o = other else { return false }
        return o.widthDp == widthDp && o.heightDp == heightDp && o.dark == dark && o.fontScale == fontScale && o.hoverCapable == hoverCapable && o.print == print && o.reducedMotion == reducedMotion
            && o.pointer == pointer && o.anyHover == anyHover && o.anyPointer == anyPointer
    }
}

// MARK: - TextMeasurementResult & TextMeasurer

public struct TextMeasurementSize: Equatable, Sendable {
    public let width: Float
    public let height: Float
    public let lines: Int

    public init(width: Float, height: Float, lines: Int) {
        self.width = width
        self.height = height
        self.lines = lines
    }
}

public protocol TextMeasurer: AnyObject {
    func measure(_ text: String, style: ComputedStyle, maxWidth: Float, maxLines: Int) -> TextMeasurementSize
    func minContentWidth(_ text: String, style: ComputedStyle) -> Float
    func lineHeight(_ style: ComputedStyle) -> Float
    func measureFragment(_ text: String, style: ComputedStyle) -> Float
    func fontMetrics(_ style: ComputedStyle) -> (ascent: Float, descent: Float, lineHeight: Float)
}

public extension TextMeasurer {
    func measureFragment(_ text: String, style: ComputedStyle) -> Float {
        if text.isEmpty { return 0 }
        let wsStyle: ComputedStyle
        if style.whiteSpace == ComputedStyle.WS_PRE {
            wsStyle = style
        } else {
            wsStyle = style.clone()
            wsStyle.whiteSpace = ComputedStyle.WS_PRE
        }
        var w = measure(text, style: wsStyle, maxWidth: .infinity, maxLines: 1).width
        if style.wordSpacing != 0 {
            let spaces = text.unicodeScalars.reduce(0) { $0 + ($1 == " " ? 1 : 0) }
            w += Float(spaces) * style.wordSpacing
        }
        return Swift.max(0, w)
    }

    func fontMetrics(_ style: ComputedStyle) -> (ascent: Float, descent: Float, lineHeight: Float) {
        let lh = lineHeight(style)
        let fs = Swift.max(0, style.fontSize)
        return (ascent: fs * 0.8, descent: fs * 0.2, lineHeight: lh)
    }
}
