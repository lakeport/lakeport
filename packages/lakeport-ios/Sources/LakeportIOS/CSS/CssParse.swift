import Foundation

/// Context-sensitive CSS value tokenizing and length/calc parsing.
public enum CssParse {
    public static let REM_DP: Float = 16.0

    public struct UnitContext: Equatable, Sendable {
        public let em: Float
        public let rem: Float
        public let vw: Float
        public let vh: Float

        public init(em: Float, rem: Float = CssParse.REM_DP, viewportWidth: Float, viewportHeight: Float) {
            self.em = em
            self.rem = rem
            self.vw = viewportWidth / 100.0
            self.vh = viewportHeight / 100.0
        }

        public static let NEUTRAL = UnitContext(em: 16.0, viewportWidth: 1000.0, viewportHeight: 1000.0)
    }

    // MARK: - ASCII helpers

    @inline(__always)
    static func isASCIIWhitespace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C
    }

    @inline(__always)
    static func isASCIIDigit(_ b: UInt8) -> Bool {
        b >= 0x30 && b <= 0x39
    }

    @inline(__always)
    static func isASCIILetter(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
    }

    @inline(__always)
    static func isIdentChar(_ b: UInt8) -> Bool {
        isASCIILetter(b) || isASCIIDigit(b) || b == 0x2D || b == 0x5F || b >= 0x80
    }

    public static func trim(_ s: String) -> String {
        let bytes = Array(s.utf8)
        var start = 0
        var end = bytes.count
        while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
        while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
        if start == 0 && end == bytes.count { return s }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    public static func lower(_ s: String) -> String {
        var bytes = Array(s.utf8)
        var changed = false
        for i in 0..<bytes.count {
            let b = bytes[i]
            if b >= 0x41 && b <= 0x5A {
                bytes[i] = b + 32
                changed = true
            }
        }
        return changed ? String(decoding: bytes, as: UTF8.self) : s
    }

    // MARK: - Tokenizing

    /// Split at `sep` (ASCII byte) outside parentheses and quotes; parts are trimmed (empty parts kept).
    public static func splitTopLevel(_ s: String, _ sep: UInt8) -> [String] {
        let bytes = Array(s.utf8)
        var out: [String] = []
        var depth = 0
        var start = 0
        var quote: UInt8 = 0
        var i = 0
        while i < bytes.count {
            let c = bytes[i]
            if quote != 0 {
                if c == 0x5C { // '\'
                    i += 1
                } else if c == quote {
                    quote = 0
                }
            } else if c == 0x22 || c == 0x27 { // '"' or '\''
                quote = c
            } else if c == 0x28 { // '('
                depth += 1
            } else if c == 0x29 { // ')'
                depth -= 1
            } else if c == sep && depth == 0 {
                out.append(trimSlice(bytes, start, i))
                start = i + 1
            }
            i += 1
        }
        out.append(trimSlice(bytes, start, bytes.count))
        return out
    }

    private static func trimSlice(_ bytes: [UInt8], _ from: Int, _ to: Int) -> String {
        var a = from
        var b = to
        while a < b && isASCIIWhitespace(bytes[a]) { a += 1 }
        while b > a && isASCIIWhitespace(bytes[b - 1]) { b -= 1 }
        if a >= b { return "" }
        return String(decoding: bytes[a..<b], as: UTF8.self)
    }

    /// Whitespace-separated components outside parentheses and quotes; a top-level `/` is its own token.
    public static func splitSpaces(_ s: String) -> [String] {
        let bytes = Array(s.utf8)
        var out: [String] = []
        var cur: [UInt8] = []
        var depth = 0
        var quote: UInt8 = 0
        var i = 0
        while i < bytes.count {
            let c = bytes[i]
            if quote != 0 {
                cur.append(c)
                if c == 0x5C && i + 1 < bytes.count {
                    i += 1
                    cur.append(bytes[i])
                } else if c == quote {
                    quote = 0
                }
                i += 1
                continue
            }
            if c == 0x22 || c == 0x27 {
                quote = c
                cur.append(c)
            } else if c == 0x28 {
                depth += 1
                cur.append(c)
            } else if c == 0x29 {
                depth -= 1
                cur.append(c)
            } else if depth == 0 && isASCIIWhitespace(c) {
                if !cur.isEmpty {
                    out.append(String(decoding: cur, as: UTF8.self))
                    cur.removeAll(keepingCapacity: true)
                }
            } else if depth == 0 && c == 0x2F { // '/'
                if !cur.isEmpty {
                    out.append(String(decoding: cur, as: UTF8.self))
                    cur.removeAll(keepingCapacity: true)
                }
                out.append("/")
            } else {
                cur.append(c)
            }
            i += 1
        }
        if !cur.isEmpty {
            out.append(String(decoding: cur, as: UTF8.self))
        }
        return out
    }

    /// Function name of a `name(...)` token (lowercase), or nil.
    public static func functionName(_ tok: String) -> String? {
        let bytes = Array(tok.utf8)
        guard bytes.count >= 3, bytes.last == 0x29 else { return nil } // ends with ')'
        guard let p = bytes.firstIndex(of: 0x28), p > 0 else { return nil }
        for i in 0..<p {
            if !isIdentChar(bytes[i]) { return nil }
        }
        // Verify the '(' at `p` matches the final ')' rather than closing early (e.g. "calc(1px) + calc(2px)").
        var depth = 0
        var quote: UInt8 = 0
        var i = p
        while i < bytes.count {
            let c = bytes[i]
            if quote != 0 {
                if c == 0x5C { i += 1 }
                else if c == quote { quote = 0 }
            } else if c == 0x22 || c == 0x27 {
                quote = c
            } else if c == 0x28 {
                depth += 1
            } else if c == 0x29 {
                depth -= 1
                if depth == 0 && i != bytes.count - 1 {
                    return nil
                }
            }
            i += 1
        }
        if depth != 0 { return nil }
        return lower(String(decoding: bytes[0..<p], as: UTF8.self))
    }

    public static func functionArgs(_ tok: String) -> String {
        let bytes = Array(tok.utf8)
        guard let p = bytes.firstIndex(of: 0x28), bytes.count > p + 1 else { return "" }
        return trimSlice(bytes, p + 1, bytes.count - 1)
    }

    // MARK: - Numbers & Angles

    public static func number(_ s: String) -> Double {
        let bytes = Array(s.utf8)
        var end = 0
        let v = scanNumber(bytes, 0, &end)
        if v.isNaN || end != bytes.count { return .nan }
        return v
    }

    static func scanNumber(_ bytes: [UInt8], _ i: Int, _ end: inout Int) -> Double {
        let n = bytes.count
        var j = i
        if j < n && (bytes[j] == 0x2B || bytes[j] == 0x2D) { j += 1 }
        var digits = 0
        while j < n && isASCIIDigit(bytes[j]) {
            j += 1
            digits += 1
        }
        if j < n && bytes[j] == 0x2E { // '.'
            var k = j + 1
            var frac = 0
            while k < n && isASCIIDigit(bytes[k]) {
                k += 1
                frac += 1
            }
            if frac > 0 {
                j = k
                digits += frac
            }
        }
        if digits == 0 { return .nan }
        if j < n && (bytes[j] == 0x65 || bytes[j] == 0x45) { // 'e' or 'E'
            var k = j + 1
            if k < n && (bytes[k] == 0x2B || bytes[k] == 0x2D) { k += 1 }
            var ed = 0
            while k < n && isASCIIDigit(bytes[k]) {
                k += 1
                ed += 1
            }
            if ed > 0 { j = k }
        }
        let sub = String(decoding: bytes[i..<j], as: UTF8.self)
        guard let v = Double(sub) else { return .nan }
        end = j
        return v
    }

    /// Angle in degrees (`deg`, `rad`, `grad`, `turn`; bare `0` allowed); `Float.nan` if invalid.
    public static func angleDeg(_ tok: String) -> Float {
        let t = lower(trim(tok))
        let bytes = Array(t.utf8)
        var end = 0
        let v = scanNumber(bytes, 0, &end)
        if v.isNaN { return .nan }
        let unit = String(decoding: bytes[end..<bytes.count], as: UTF8.self)
        switch unit {
        case "deg": return Float(v)
        case "rad": return Float(v * 180.0 / Double.pi)
        case "grad": return Float(v * 0.9)
        case "turn": return Float(v * 360.0)
        case "": return v == 0 ? 0.0 : .nan
        default: return .nan
        }
    }

    // MARK: - Lengths & calc()

    static func unitPx(_ unit: String, _ c: UnitContext) -> Double {
        switch unit {
        case "px": return 1.0
        case "rem": return Double(c.rem)
        case "em": return Double(c.em)
        case "ex", "ch": return Double(c.em) * 0.5
        case "lh": return Double(c.em) * 1.2
        case "rlh": return Double(c.rem) * 1.2
        case "vw", "svw", "lvw", "dvw": return Double(c.vw)
        case "vh", "svh", "lvh", "dvh": return Double(c.vh)
        case "vmin": return Double(Swift.min(c.vw, c.vh))
        case "vmax": return Double(Swift.max(c.vw, c.vh))
        case "pt": return 96.0 / 72.0
        case "pc": return 16.0
        case "in": return 96.0
        case "cm": return 96.0 / 2.54
        case "mm": return 96.0 / 25.4
        case "q": return 96.0 / 101.6
        default: return .nan
        }
    }

    public static func length(_ tok: String, _ c: UnitContext, allowPercent: Bool, allowNegative: Bool) -> CssLength? {
        let t = trim(tok)
        if t.isEmpty { return nil }
        if let fn = functionName(t) {
            if !CssMathEvaluator.isMathFunction(fn) { return nil }
            guard let rawExpr = CssMathEvaluator.parseMathFunction(t, context: c) else { return nil }
            if !allowPercent && rawExpr.dependsOnPercent { return nil }
            return CssLength.fromMath(raw: rawExpr, context: c, clampNonNegative: !allowNegative)
        }

        let l = lower(t)
        let bytes = Array(l.utf8)
        var end = 0
        let n = scanNumber(bytes, 0, &end)
        if n.isNaN { return nil }
        if !allowNegative && n < 0 { return nil }
        let unit = String(decoding: bytes[end..<bytes.count], as: UTF8.self)
        switch unit {
        case "%":
            if !allowPercent { return nil }
            return .percent(Float(n))
        case "":
            return n == 0 ? .ZERO : nil
        case "rem":
            return CssLength.fromMath(raw: .dim(px: 0, rem: n, em: 0, pct: 0, vw: 0, vh: 0), context: c)
        case "em":
            return CssLength.fromMath(raw: .dim(px: 0, rem: 0, em: n, pct: 0, vw: 0, vh: 0), context: c)
        case "vw", "svw", "lvw", "dvw":
            return CssLength.fromMath(raw: .dim(px: 0, rem: 0, em: 0, pct: 0, vw: n, vh: 0), context: c)
        case "vh", "svh", "lvh", "dvh":
            return CssLength.fromMath(raw: .dim(px: 0, rem: 0, em: 0, pct: 0, vw: 0, vh: n), context: c)
        default:
            let f = unitPx(unit, c)
            if f.isNaN { return nil }
            return .px(Float(n * f))
        }
    }
}
