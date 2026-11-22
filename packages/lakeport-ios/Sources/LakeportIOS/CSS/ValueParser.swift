import Foundation

/// `var()` substitution (CSS Variables 1 §3) and parse-time validation of declarations.
public enum ValueParser {
    private static let NEUTRAL_VP = ViewportContext(widthDp: 1000, heightDp: 1000, density: 1, dark: false)

    public static func hasVar(_ raw: String) -> Bool {
        indexOfVar(Array(raw.utf8), from: 0) >= 0
    }

    public static func isGlobalKeyword(_ raw: String) -> Bool {
        CssProperties.isGlobalKeyword(CssParse.trim(raw))
    }

    static func indexOfVar(_ bytes: [UInt8], from: Int) -> Int {
        if bytes.count < 4 { return -1 }
        var i = from
        while i + 4 <= bytes.count {
            let b0 = bytes[i]
            let b1 = bytes[i + 1]
            let b2 = bytes[i + 2]
            let b3 = bytes[i + 3]
            if (b0 == 0x76 || b0 == 0x56)
                && (b1 == 0x61 || b1 == 0x41)
                && (b2 == 0x72 || b2 == 0x52)
                && b3 == 0x28 {
                if i > 0 && CssParse.isIdentChar(bytes[i - 1]) {
                    i += 1
                    continue
                }
                return i
            }
            i += 1
        }
        return -1
    }

    static func matchParen(_ bytes: [UInt8], open: Int) -> Int {
        var depth = 0
        var quote: UInt8 = 0
        var i = open
        while i < bytes.count {
            let c = bytes[i]
            if quote != 0 {
                if c == 0x5C {
                    i += 2
                    continue
                }
                if c == quote {
                    quote = 0
                }
                i += 1
                continue
            }
            if c == 0x22 || c == 0x27 {
                quote = c
            } else if c == 0x28 {
                depth += 1
            } else if c == 0x29 {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return -1
    }

    static func topLevelComma(_ bytes: [UInt8], from: Int, to: Int) -> Int {
        var depth = 0
        var quote: UInt8 = 0
        var i = from
        while i < to {
            let c = bytes[i]
            if quote != 0 {
                if c == 0x5C {
                    i += 2
                    continue
                }
                if c == quote { quote = 0 }
                i += 1
                continue
            }
            if c == 0x22 || c == 0x27 {
                quote = c
            } else if c == 0x28 {
                depth += 1
            } else if c == 0x29 {
                depth -= 1
            } else if c == 0x2C && depth == 0 {
                return i
            }
            i += 1
        }
        return -1
    }

    /// Replaces every `var(--name[, fallback])`; a missing reference uses its recursively substituted fallback;
    /// with no fallback, returns `nil` (invalid at computed-value time).
    public static func substitute(_ s: String, lookup: (String) -> String?) -> String? {
        let bytes = Array(s.utf8)
        var i = indexOfVar(bytes, from: 0)
        if i < 0 { return s }
        var out = ""
        var pos = 0
        while i >= 0 {
            if i > pos {
                out += String(decoding: bytes[pos..<i], as: UTF8.self)
            }
            let open = i + 3
            let close = matchParen(bytes, open: open)
            if close < 0 { return nil }
            let innerStart = open + 1
            let innerEnd = close
            let comma = topLevelComma(bytes, from: innerStart, to: innerEnd)
            let nameEnd = comma < 0 ? innerEnd : comma
            let name = CssParse.trim(String(decoding: bytes[innerStart..<nameEnd], as: UTF8.self))
            if !name.hasPrefix("--") || name.utf8.count < 3 { return nil }
            let resolved: String
            if let v = lookup(name) {
                resolved = v
            } else {
                if comma < 0 { return nil }
                let fbRaw = String(decoding: bytes[(comma + 1)..<innerEnd], as: UTF8.self)
                guard let fb = substitute(fbRaw, lookup: lookup) else { return nil }
                resolved = CssParse.trim(fb)
            }
            out += resolved
            pos = close + 1
            i = indexOfVar(bytes, from: pos)
        }
        if pos < bytes.count {
            out += String(decoding: bytes[pos..<bytes.count], as: UTF8.self)
        }
        return out
    }
}
