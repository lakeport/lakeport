import Foundation

/// Native CSS property registry: supported longhands, inheritance, logical-to-physical aliases (LTR),
/// and shorthand expansion.
public enum CssProperties {
    static let SIDES = ["top", "right", "bottom", "left"]
    static let CORNERS = ["top-left", "top-right", "bottom-right", "bottom-left"]

    static let LONGHANDS: Set<String> = [
        "display", "position", "box-sizing", "aspect-ratio", "appearance",
        "width", "height", "min-width", "min-height", "max-width", "max-height",
        "margin-top", "margin-right", "margin-bottom", "margin-left",
        "padding-top", "padding-right", "padding-bottom", "padding-left",
        "border-top-width", "border-right-width", "border-bottom-width", "border-left-width",
        "border-top-style", "border-right-style", "border-bottom-style", "border-left-style",
        "border-top-color", "border-right-color", "border-bottom-color", "border-left-color",
        "border-top-left-radius", "border-top-right-radius", "border-bottom-right-radius", "border-bottom-left-radius",
        "outline-width", "outline-style", "outline-color", "outline-offset",
        "top", "right", "bottom", "left", "z-index",
        "flex-direction", "flex-wrap", "justify-content", "align-items", "align-self", "align-content",
        "justify-items", "justify-self", "flex-grow", "flex-shrink", "flex-basis", "order", "row-gap", "column-gap",
        "grid-template-columns", "grid-template-rows", "grid-template-areas", "grid-auto-rows", "grid-auto-flow",
        "grid-column-start", "grid-column-end", "grid-row-start", "grid-row-end",
        "overflow-x", "overflow-y", "visibility", "opacity", "pointer-events",
        "background-color", "background-image", "box-shadow",
        "color", "font-size", "font-weight", "font-style", "font-family", "line-height", "letter-spacing", "word-spacing",
        "text-indent", "text-align", "text-transform", "text-decoration-line", "white-space",
        "overflow-wrap", "word-break", "text-overflow", "-webkit-line-clamp",
        "content", "transform", "transform-origin", "translate", "rotate", "scale",
        "transition-property", "transition-duration", "transition-timing-function", "transition-delay",
        "animation-name", "animation-duration", "animation-timing-function", "animation-delay",
        "animation-iteration-count", "animation-direction", "animation-fill-mode"
    ]

    /// Inherited longhands (custom properties are always inherited separately).
    static let INHERITED: Set<String> = [
        "color", "font-size", "font-weight", "font-style", "font-family", "line-height", "letter-spacing", "word-spacing",
        "text-indent", "text-align", "text-transform", "white-space", "overflow-wrap", "word-break",
        "visibility", "pointer-events"
    ]

    /// Logical properties mapped to physical ones (`horizontal-tb`, `ltr`).
    static let ALIASES: [String: String] = [
        "padding-inline-start": "padding-left",
        "padding-inline-end": "padding-right",
        "padding-block-start": "padding-top",
        "padding-block-end": "padding-bottom",
        "margin-inline-start": "margin-left",
        "margin-inline-end": "margin-right",
        "margin-block-start": "margin-top",
        "margin-block-end": "margin-bottom",
        "inset-inline-start": "left",
        "inset-inline-end": "right",
        "inset-block-start": "top",
        "inset-block-end": "bottom",
        "border-inline-start-width": "border-left-width",
        "border-inline-end-width": "border-right-width",
        "border-block-start-width": "border-top-width",
        "border-block-end-width": "border-bottom-width",
        "border-inline-start-style": "border-left-style",
        "border-inline-end-style": "border-right-style",
        "border-block-start-style": "border-top-style",
        "border-block-end-style": "border-bottom-style",
        "border-inline-start-color": "border-left-color",
        "border-inline-end-color": "border-right-color",
        "border-block-start-color": "border-top-color",
        "border-block-end-color": "border-bottom-color",
        "border-start-start-radius": "border-top-left-radius",
        "border-start-end-radius": "border-top-right-radius",
        "border-end-end-radius": "border-bottom-right-radius",
        "border-end-start-radius": "border-bottom-left-radius",
        "grid-row-gap": "row-gap",
        "grid-column-gap": "column-gap",
        "line-clamp": "-webkit-line-clamp",
        "word-wrap": "overflow-wrap",
        "inline-size": "width",
        "block-size": "height",
        "min-inline-size": "min-width",
        "min-block-size": "min-height",
        "max-inline-size": "max-width",
        "max-block-size": "max-height",
        "-webkit-transform": "transform",
        "-webkit-appearance": "appearance",
        "-moz-appearance": "appearance"
    ]

    /// Recognized syntax without native effect; resolver reports these as unsupported.
    static let IGNORED: Set<String> = [
        "cursor", "user-select", "-webkit-user-select", "-webkit-tap-highlight-color", "-webkit-font-smoothing",
        "-moz-osx-font-smoothing", "text-rendering", "-webkit-text-size-adjust", "text-size-adjust",
        "font-feature-settings", "font-variation-settings", "tab-size", "-moz-tab-size",
        "will-change", "-webkit-box-orient", "scroll-behavior", "caret-color", "accent-color",
        "list-style", "list-style-type", "vertical-align", "border-collapse",
        "-webkit-text-decoration", "text-decoration-color", "text-decoration-style", "text-decoration-thickness",
        "text-underline-offset", "hyphens", "isolation",
        "font-display", "src", "color-scheme", "contain", "touch-action", "background-repeat",
        "background-position", "background-size", "background-clip", "background-origin", "background-attachment",
        "-webkit-background-clip", "resize", "object-fit", "object-position",
        "animation-play-state", "backface-visibility", "perspective", "backdrop-filter", "-webkit-backdrop-filter"
    ]

    static let SHORTHANDS: [String: [String]] = {
        func sides(_ pre: String, _ post: String) -> [String] {
            SIDES.map { "\(pre)\($0)\(post)" }
        }
        var m: [String: [String]] = [:]
        m["padding"] = sides("padding-", "")
        m["margin"] = sides("margin-", "")
        m["inset"] = ["top", "right", "bottom", "left"]
        m["padding-inline"] = ["padding-left", "padding-right"]
        m["padding-block"] = ["padding-top", "padding-bottom"]
        m["margin-inline"] = ["margin-left", "margin-right"]
        m["margin-block"] = ["margin-top", "margin-bottom"]
        m["inset-inline"] = ["left", "right"]
        m["inset-block"] = ["top", "bottom"]
        m["gap"] = ["row-gap", "column-gap"]
        m["grid-gap"] = ["row-gap", "column-gap"]
        m["border-width"] = sides("border-", "-width")
        m["border-style"] = sides("border-", "-style")
        m["border-color"] = sides("border-", "-color")
        m["border-inline-width"] = ["border-left-width", "border-right-width"]
        m["border-block-width"] = ["border-top-width", "border-bottom-width"]
        m["border-inline-style"] = ["border-left-style", "border-right-style"]
        m["border-block-style"] = ["border-top-style", "border-bottom-style"]
        m["border-inline-color"] = ["border-left-color", "border-right-color"]
        m["border-block-color"] = ["border-top-color", "border-bottom-color"]

        var allBorder = Array(repeating: "", count: 12)
        for i in 0..<4 {
            let s = SIDES[i]
            m["border-\(s)"] = ["border-\(s)-width", "border-\(s)-style", "border-\(s)-color"]
            allBorder[i] = "border-\(s)-width"
            allBorder[4 + i] = "border-\(s)-style"
            allBorder[8 + i] = "border-\(s)-color"
        }
        m["border"] = allBorder
        m["border-inline"] = [
            "border-left-width", "border-left-style", "border-left-color",
            "border-right-width", "border-right-style", "border-right-color"
        ]
        m["border-block"] = [
            "border-top-width", "border-top-style", "border-top-color",
            "border-bottom-width", "border-bottom-style", "border-bottom-color"
        ]
        m["border-inline-start"] = ["border-left-width", "border-left-style", "border-left-color"]
        m["border-inline-end"] = ["border-right-width", "border-right-style", "border-right-color"]
        m["border-block-start"] = ["border-top-width", "border-top-style", "border-top-color"]
        m["border-block-end"] = ["border-bottom-width", "border-bottom-style", "border-bottom-color"]
        m["border-radius"] = [
            "border-top-left-radius", "border-top-right-radius",
            "border-bottom-right-radius", "border-bottom-left-radius"
        ]
        m["outline"] = ["outline-width", "outline-style", "outline-color"]
        m["flex"] = ["flex-grow", "flex-shrink", "flex-basis"]
        m["flex-flow"] = ["flex-direction", "flex-wrap"]
        m["background"] = ["background-color", "background-image"]
        m["overflow"] = ["overflow-x", "overflow-y"]
        m["grid-column"] = ["grid-column-start", "grid-column-end"]
        m["grid-row"] = ["grid-row-start", "grid-row-end"]
        m["grid-area"] = ["grid-row-start", "grid-column-start", "grid-row-end", "grid-column-end"]
        m["place-items"] = ["align-items", "justify-items"]
        m["place-self"] = ["align-self", "justify-self"]
        m["place-content"] = ["align-content", "justify-content"]
        m["text-decoration"] = ["text-decoration-line"]
        m["transition"] = [
            "transition-property", "transition-duration", "transition-timing-function", "transition-delay"
        ]
        m["animation"] = [
            "animation-name", "animation-duration", "animation-timing-function",
            "animation-delay", "animation-iteration-count", "animation-direction", "animation-fill-mode"
        ]
        return m
    }()

    public static func isCustom(_ p: String) -> Bool { p.hasPrefix("--") }
    public static func isInherited(_ p: String) -> Bool { INHERITED.contains(p) }
    public static func isLonghand(_ p: String) -> Bool { LONGHANDS.contains(p) }
    public static func isShorthand(_ p: String) -> Bool { SHORTHANDS[p] != nil }
    public static func isIgnored(_ p: String) -> Bool { IGNORED.contains(p) }

    /// Physical longhand for a supported longhand or logical alias, else `nil`.
    public static func physical(_ p: String) -> String? {
        if LONGHANDS.contains(p) { return p }
        return ALIASES[p]
    }

    public static func longhandsOf(_ shorthand: String) -> [String]? {
        SHORTHANDS[shorthand]
    }

    public static func supportedLonghands() -> Set<String> {
        LONGHANDS
    }

    // MARK: - Shorthand Expansion

    static let BORDER_STYLES: Set<String> = [
        "none", "hidden", "solid", "dashed", "dotted", "double", "groove", "ridge", "inset", "outset"
    ]

    static func isLength(_ t: String, pct: Bool, neg: Bool) -> Bool {
        CssParse.length(t, .NEUTRAL, allowPercent: pct, allowNegative: neg) != nil
    }

    static func isGlobalKeyword(_ t: String) -> Bool {
        let l = CssParse.lower(t)
        return l == "inherit" || l == "initial" || l == "unset" || l == "revert" || l == "revert-layer"
    }

    static func isBorderWidth(_ t: String) -> Bool {
        let l = CssParse.lower(t)
        return l == "thin" || l == "medium" || l == "thick" || isLength(t, pct: false, neg: false)
    }

    static func box4(_ v: [String]) -> [String]? {
        switch v.count {
        case 1: return [v[0], v[0], v[0], v[0]]
        case 2: return [v[0], v[1], v[0], v[1]]
        case 3: return [v[0], v[1], v[2], v[1]]
        case 4: return [v[0], v[1], v[2], v[3]]
        default: return nil
        }
    }

    /// Expands `shorthand: value` (`var()`-free) to its longhands, or `nil` when invalid.
    public static func expand(_ shorthand: String, _ value: String) -> [String: String]? {
        guard let longs = SHORTHANDS[shorthand] else { return nil }
        let v = CssParse.trim(value)
        var out: [String: String] = [:]
        if isGlobalKeyword(v) {
            let kw = CssParse.lower(v)
            for l in longs { out[l] = kw }
            return out
        }
        let t = CssParse.splitSpaces(v)
        if t.isEmpty { return nil }
        switch shorthand {
        case "padding", "margin", "inset", "border-width", "border-style", "border-color":
            guard let b = box4(t) else { return nil }
            for x in b {
                let ok: Bool
                if shorthand == "padding" {
                    ok = isLength(x, pct: true, neg: false)
                } else if shorthand == "margin" || shorthand == "inset" {
                    ok = isLength(x, pct: true, neg: true) || CssParse.lower(x) == "auto"
                } else if shorthand == "border-width" {
                    ok = isBorderWidth(x)
                } else if shorthand == "border-style" {
                    ok = BORDER_STYLES.contains(CssParse.lower(x))
                } else {
                    ok = CssColor.parse(x) != CssColor.INVALID
                }
                if !ok { return nil }
            }
            for i in 0..<4 { out[longs[i]] = b[i] }
            return out

        case "padding-inline", "padding-block", "margin-inline", "margin-block", "inset-inline", "inset-block",
             "border-inline-width", "border-block-width", "border-inline-style", "border-block-style",
             "border-inline-color", "border-block-color":
            if t.count > 2 { return nil }
            let a = t[0]
            let b = t.count > 1 ? t[1] : t[0]
            for x in [a, b] {
                let ok: Bool
                if shorthand.hasPrefix("padding") {
                    ok = isLength(x, pct: true, neg: false)
                } else if shorthand.hasSuffix("-width") {
                    ok = isBorderWidth(x)
                } else if shorthand.hasSuffix("-style") {
                    ok = BORDER_STYLES.contains(CssParse.lower(x))
                } else if shorthand.hasSuffix("-color") {
                    ok = CssColor.parse(x) != CssColor.INVALID
                } else {
                    ok = isLength(x, pct: true, neg: true) || CssParse.lower(x) == "auto"
                }
                if !ok { return nil }
            }
            out[longs[0]] = a
            out[longs[1]] = b
            return out

        case "gap", "grid-gap":
            if t.count > 2 { return nil }
            for x in t {
                if !(isLength(x, pct: true, neg: false) || CssParse.lower(x) == "normal") { return nil }
            }
            out["row-gap"] = t[0]
            out["column-gap"] = t.count > 1 ? t[1] : t[0]
            return out

        case "border", "border-top", "border-right", "border-bottom", "border-left",
             "border-inline", "border-block", "border-inline-start", "border-inline-end",
             "border-block-start", "border-block-end":
            var w: String? = nil
            var s: String? = nil
            var c: String? = nil
            for x in t {
                let l = CssParse.lower(x)
                if s == nil && BORDER_STYLES.contains(l) {
                    s = l
                } else if w == nil && isBorderWidth(x) {
                    w = x
                } else if c == nil && CssColor.parse(x) != CssColor.INVALID {
                    c = x
                } else {
                    return nil
                }
            }
            let rw = w ?? "medium"
            let rs = s ?? "none"
            let rc = c ?? "currentcolor"
            for l in longs {
                if l.hasSuffix("-width") {
                    out[l] = rw
                } else if l.hasSuffix("-style") {
                    out[l] = rs
                } else {
                    out[l] = rc
                }
            }
            return out

        case "border-radius":
            let slash = t.firstIndex(of: "/")
            let h = slash == nil ? t : Array(t[0..<slash!])
            let vv: [String]? = slash == nil ? nil : Array(t[(slash! + 1)..<t.count])
            guard let hb = box4(h) else { return nil }
            let vb: [String]?
            if let vv = vv {
                guard let parsedVb = box4(vv) else { return nil }
                vb = parsedVb
            } else {
                vb = nil
            }
            for i in 0..<4 {
                if !isLength(hb[i], pct: true, neg: false) { return nil }
                if let vb = vb, !isLength(vb[i], pct: true, neg: false) { return nil }
                out[longs[i]] = vb == nil ? hb[i] : "\(hb[i]) \(vb![i])"
            }
            return out

        case "outline":
            if t.count == 1 && (CssParse.lower(t[0]) == "none" || CssParse.lower(t[0]) == "0") {
                out["outline-width"] = "0px"
                out["outline-style"] = "none"
                out["outline-color"] = "currentcolor"
                return out
            }
            var w: String? = nil
            var s: String? = nil
            var c: String? = nil
            for x in t {
                let l = CssParse.lower(x)
                if s == nil && (BORDER_STYLES.contains(l) || l == "auto") {
                    s = (l == "auto") ? "solid" : l
                } else if w == nil && isBorderWidth(x) {
                    w = x
                } else if c == nil && (l == "invert" || CssColor.parse(x) != CssColor.INVALID) {
                    c = (l == "invert") ? "currentcolor" : x
                } else {
                    return nil
                }
            }
            out["outline-width"] = w ?? "medium"
            out["outline-style"] = s ?? "none"
            out["outline-color"] = c ?? "currentcolor"
            return out

        case "flex":
            return expandFlex(t, into: &out)

        case "flex-flow":
            var d: String? = nil
            var w: String? = nil
            for x in t {
                let l = CssParse.lower(x)
                if d == nil && (l == "row" || l == "row-reverse" || l == "column" || l == "column-reverse") {
                    d = l
                } else if w == nil && (l == "nowrap" || l == "wrap" || l == "wrap-reverse") {
                    w = l
                } else {
                    return nil
                }
            }
            out["flex-direction"] = d ?? "row"
            out["flex-wrap"] = w ?? "nowrap"
            return out

        case "background":
            return expandBackground(v, into: &out)

        case "overflow":
            if t.count > 2 { return nil }
            for x in t where !isOverflow(x) { return nil }
            out["overflow-x"] = t[0]
            out["overflow-y"] = t.count > 1 ? t[1] : t[0]
            return out

        case "grid-column", "grid-row":
            let parts = v.split(separator: "/", omittingEmptySubsequences: false).map { CssParse.trim(String($0)) }
            if parts.isEmpty || parts.count > 2 { return nil }
            let sa = parts[0]
            let sb: String? = parts.count > 1 ? parts[1] : nil
            if !isGridLine(sa) { return nil }
            if let sb = sb, !isGridLine(sb) { return nil }
            out[longs[0]] = sa
            out[longs[1]] = sb ?? (isCustomGridIdent(sa) ? sa : "auto")
            return out

        case "grid-area":
            let parts = v.split(separator: "/", omittingEmptySubsequences: false).map { CssParse.trim(String($0)) }
            if parts.isEmpty || parts.count > 4 { return nil }
            for p in parts where !isGridLine(p) { return nil }
            let rStart = parts[0]
            let cStart = parts.count > 1 ? parts[1] : (isCustomGridIdent(parts[0]) ? parts[0] : "auto")
            let rEnd = parts.count > 2 ? parts[2] : (isCustomGridIdent(parts[0]) ? parts[0] : "auto")
            let cEnd: String
            if parts.count > 3 {
                cEnd = parts[3]
            } else if parts.count > 1 {
                cEnd = isCustomGridIdent(parts[1]) ? parts[1] : "auto"
            } else {
                cEnd = isCustomGridIdent(parts[0]) ? parts[0] : "auto"
            }
            out["grid-row-start"] = rStart
            out["grid-column-start"] = cStart
            out["grid-row-end"] = rEnd
            out["grid-column-end"] = cEnd
            return out

        case "place-items", "place-self", "place-content":
            if t.count > 2 { return nil }
            out[longs[0]] = CssParse.lower(t[0])
            out[longs[1]] = CssParse.lower(t.count > 1 ? t[1] : t[0])
            return out

        case "text-decoration":
            var lines: [String] = []
            for x in t {
                let l = CssParse.lower(x)
                if l == "underline" || l == "line-through" || l == "overline" {
                    lines.append(l)
                } else if l == "none" {
                    // line none
                } else if !(BORDER_STYLES.contains(l) || l == "wavy" || CssColor.parse(x) != CssColor.INVALID
                    || isLength(x, pct: true, neg: false) || l == "auto" || l == "from-font") {
                    return nil
                }
            }
            out["text-decoration-line"] = lines.isEmpty ? "none" : lines.joined(separator: " ")
            return out

        case "transition":
            return CssAnimation.expandTransition(v, into: &out)

        case "animation":
            return CssAnimation.expandAnimation(v, into: &out)

        default:
            return nil
        }
    }

    private static func isOverflow(_ x: String) -> Bool {
        let l = CssParse.lower(x)
        return l == "visible" || l == "hidden" || l == "clip" || l == "auto" || l == "scroll"
    }

    static func isCustomGridIdent(_ s: String) -> Bool {
        let trimmed = CssParse.trim(s)
        let bytes = Array(trimmed.utf8)
        guard !bytes.isEmpty else { return false }
        if CssParse.isASCIIDigit(bytes[0]) { return false }
        if bytes[0] == 0x2D && bytes.count > 1 && (CssParse.isASCIIDigit(bytes[1]) || bytes[1] == 0x2D) {
            return false
        }
        for b in bytes where !CssParse.isIdentChar(b) { return false }
        let l = CssParse.lower(trimmed)
        if l == "auto" || l == "span" || l == "none" || l == "default" || isGlobalKeyword(l) {
            return false
        }
        return true
    }

    private static func isGridLine(_ s: String) -> Bool {
        let trimmed = CssParse.trim(s)
        let l = CssParse.lower(trimmed)
        if l == "auto" { return true }
        let t = CssParse.splitSpaces(l)
        if t.count == 2 && t[0] == "span" {
            let n = CssParse.number(t[1])
            return !n.isNaN && n >= 1 && n == floor(n)
        }
        if t.count == 1 {
            let n = CssParse.number(t[0])
            if !n.isNaN && n != 0 && n == floor(n) { return true }
            return isCustomGridIdent(trimmed)
        }
        return false
    }

    private static func expandFlex(_ t: [String], into out: inout [String: String]) -> [String: String]? {
        func put3(_ g: String, _ s: String, _ b: String) -> [String: String] {
            out["flex-grow"] = g
            out["flex-shrink"] = s
            out["flex-basis"] = b
            return out
        }
        if t.count == 1 {
            let l = CssParse.lower(t[0])
            if l == "none" { return put3("0", "0", "auto") }
            if l == "auto" { return put3("1", "1", "auto") }
            if l == "initial" { return put3("0", "1", "auto") }
        }
        var grow: String? = nil
        var shrink: String? = nil
        var basis: String? = nil
        var factorsClosed = false
        for x in t {
            let n = CssParse.number(x)
            if !n.isNaN {
                if n < 0 { return nil }
                if grow == nil && !factorsClosed {
                    grow = x
                } else if grow != nil && shrink == nil && !factorsClosed && basis == nil {
                    shrink = x
                } else if grow != nil && shrink != nil && basis == nil && n == 0 {
                    basis = "0px"
                } else {
                    return nil
                }
                continue
            }
            let l = CssParse.lower(x)
            if basis == nil && (l == "auto" || l == "content" || isLength(x, pct: true, neg: false)) {
                basis = x
                if grow != nil { factorsClosed = true }
                continue
            }
            return nil
        }
        return put3(grow ?? "1", shrink ?? "1", basis ?? "0%")
    }

    private static func expandBackground(_ v: String, into out: inout [String: String]) -> [String: String]? {
        let layers = CssParse.splitTopLevel(v, 0x2C)
        var color: String? = nil
        var image: String? = nil
        for li in 0..<layers.count {
            for x in CssParse.splitSpaces(layers[li]) {
                let l = CssParse.lower(x)
                let fn = CssParse.functionName(l)
                if let fn = fn, fn.hasSuffix("gradient") {
                    if image == nil { image = x }
                    continue
                }
                if let fn = fn, fn == "url" || fn == "image-set" {
                    continue
                }
                if l == "none" || l == "/" || isPositionOrRepeatKeyword(l) || isLength(x, pct: true, neg: true) {
                    continue
                }
                let c = CssColor.parse(x)
                if c != CssColor.INVALID {
                    if li != layers.count - 1 || color != nil { return nil }
                    color = x
                    continue
                }
                return nil
            }
        }
        out["background-color"] = color ?? "transparent"
        out["background-image"] = image ?? "none"
        return out
    }

    private static func isPositionOrRepeatKeyword(_ l: String) -> Bool {
        switch l {
        case "left", "right", "top", "bottom", "center", "repeat", "no-repeat",
             "repeat-x", "repeat-y", "space", "round", "cover", "contain", "fixed",
             "scroll", "local", "border-box", "padding-box", "content-box", "auto":
            return true
        default:
            return false
        }
    }
}
