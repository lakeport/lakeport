import Foundation

/// `text-transform` and `white-space` collapsing shared by text measurement and native rendering.
public enum TextTransform {
    public static func apply(_ text: String, style: ComputedStyle) -> String {
        var t = text
        if style.whiteSpace == ComputedStyle.WS_NORMAL || style.whiteSpace == ComputedStyle.WS_NOWRAP {
            t = collapse(t, keepNewlines: false)
        } else if style.whiteSpace == ComputedStyle.WS_PRE_LINE {
            t = collapse(t, keepNewlines: true)
        }
        switch style.textTransform {
        case ComputedStyle.TT_UPPERCASE:
            return t.uppercased()
        case ComputedStyle.TT_LOWERCASE:
            return t.lowercased()
        case ComputedStyle.TT_CAPITALIZE:
            return capitalize(t)
        default:
            return t
        }
    }

    public static func apply(_ text: String, _ style: ComputedStyle) -> String {
        apply(text, style: style)
    }

    /// CSS `white-space` collapsing: runs of spaces/tabs (and newlines unless kept) become one space; trimmed.
    static func collapse(_ t: String, keepNewlines: Bool) -> String {
        var out: [UnicodeScalar] = []
        out.reserveCapacity(t.unicodeScalars.count)
        var space = false
        for c in t.unicodeScalars {
            if c == "\n" && keepNewlines {
                while let last = out.last, last == " " {
                    out.removeLast()
                }
                out.append("\n")
                space = false
            } else if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}" {
                space = true
            } else {
                if space, let last = out.last, last != "\n" {
                    out.append(" ")
                }
                space = false
                out.append(c)
            }
        }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: out)
        return String(view)
    }

    static func capitalize(_ t: String) -> String {
        var out = ""
        out.reserveCapacity(t.utf8.count)
        var start = true
        for cp in t.unicodeScalars {
            if start && cp.properties.isAlphabetic {
                out += cp.properties.titlecaseMapping
                start = false
            } else {
                out.unicodeScalars.append(cp)
                if cp.properties.isWhitespace {
                    start = true
                } else if cp.properties.isAlphabetic || cp.properties.numericType != nil {
                    start = false
                }
            }
        }
        return out
    }
}
