import Foundation

/// Deterministic host text measurer: every Unicode code point advances `0.5em + letter-spacing`;
/// greedy wrapping at spaces; over-long words overflow (`overflow-wrap: normal`); line height is
/// the computed CSS line height. Matches `MonospaceTextMeasurer.java` metrics identically.
public final class MonospaceTextMeasurer: TextMeasurer {
    private let fontScale: Float

    public init() {
        self.fontScale = 1.0
    }

    public init(fontScale: Float) {
        self.fontScale = fontScale
    }

    func fontPx(_ s: ComputedStyle) -> Float {
        s.fontSize * fontScale
    }

    func advance(_ s: ComputedStyle) -> Float {
        0.5 * fontPx(s) + s.letterSpacing
    }

    static func cps(_ w: String) -> Int {
        w.unicodeScalars.count
    }

    public func lineHeight(_ style: ComputedStyle) -> Float {
        style.lineHeightPx(fontPx(style))
    }

    public func fontMetrics(_ style: ComputedStyle) -> (ascent: Float, descent: Float, lineHeight: Float) {
        let px = fontPx(style)
        return (0.8 * px, 0.2 * px, lineHeight(style))
    }

    public func measureFragment(_ text: String, style: ComputedStyle) -> Float {
        if text.isEmpty { return 0 }
        let adv = advance(style)
        var spaces = 0
        var count = 0
        for cp in text.unicodeScalars {
            count += 1
            if cp == " " { spaces += 1 }
        }
        return Swift.max(0, Float(count) * adv + Float(spaces) * style.wordSpacing)
    }

    public func measure(_ text: String, style: ComputedStyle, maxWidth: Float, maxLines: Int) -> TextMeasurementSize {
        let lh = lineHeight(style)
        if text.isEmpty {
            return TextMeasurementSize(width: 0, height: 0, lines: 0)
        }
        let adv = advance(style)
        let spaceAdv = Swift.max(0, adv + style.wordSpacing)
        let wrap = style.whiteSpace != ComputedStyle.WS_NOWRAP && style.whiteSpace != ComputedStyle.WS_PRE
        let breakChars = wrap && (
            style.wordBreak == ComputedStyle.WB_BREAK_ALL
            || style.overflowWrap == ComputedStyle.OW_ANYWHERE
            || style.overflowWrap == ComputedStyle.OW_BREAK_WORD
        )
        var widest: Float = 0
        var lines = 0
        for para in Self.splitKeepingEmpty(text, by: "\n") {
            var line: Float = 0
            var empty = true
            lines += 1
            for word in Self.splitKeepingEmpty(para, by: " ") {
                let w = Float(Self.cps(word)) * adv
                if breakChars && maxWidth.isFinite && w > maxWidth + 0.001 && adv > 0 {
                    if !empty && style.wordBreak != ComputedStyle.WB_BREAK_ALL {
                        widest = Swift.max(widest, line)
                        lines += 1
                        line = 0
                        empty = true
                    }
                    for _ in word.unicodeScalars {
                        if !empty && line + adv > maxWidth + 0.001 {
                            widest = Swift.max(widest, line)
                            lines += 1
                            line = adv
                        } else {
                            line += adv
                            empty = false
                        }
                    }
                } else if empty {
                    line = w
                    empty = false
                } else if wrap && line + spaceAdv + w > maxWidth + 0.001 {
                    widest = Swift.max(widest, line)
                    lines += 1
                    line = w
                } else {
                    line += spaceAdv + w
                }
            }
            widest = Swift.max(widest, line)
        }
        if maxLines > 0 && lines > maxLines {
            lines = maxLines
        }
        let finalW: Float
        if maxWidth.isInfinite {
            finalW = widest
        } else if breakChars {
            finalW = Swift.min(widest, Swift.max(maxWidth, adv))
        } else {
            finalW = Swift.min(widest, Swift.max(maxWidth, Self.longestWord(text, adv: adv)))
        }
        return TextMeasurementSize(width: finalW, height: Float(lines) * lh, lines: lines)
    }

    static func longestWord(_ text: String, adv: Float) -> Float {
        var best: Float = 0
        var cur = 0
        for cp in text.unicodeScalars {
            if cp == " " || cp == "\n" {
                best = Swift.max(best, Float(cur) * adv)
                cur = 0
            } else {
                cur += 1
            }
        }
        best = Swift.max(best, Float(cur) * adv)
        return best
    }

    public func minContentWidth(_ text: String, style: ComputedStyle) -> Float {
        if text.isEmpty { return 0 }
        if style.whiteSpace == ComputedStyle.WS_NOWRAP || style.whiteSpace == ComputedStyle.WS_PRE {
            return measure(text, style: style, maxWidth: .infinity, maxLines: 0).width
        }
        if style.overflowWrap == ComputedStyle.OW_ANYWHERE || style.wordBreak == ComputedStyle.WB_BREAK_ALL {
            return advance(style)
        }
        return Self.longestWord(text, adv: advance(style))
    }

    private static func splitKeepingEmpty(_ s: String, by sep: UnicodeScalar) -> [String] {
        var out: [String] = []
        var cur = String.UnicodeScalarView()
        for cp in s.unicodeScalars {
            if cp == sep {
                out.append(String(cur))
                cur = String.UnicodeScalarView()
            } else {
                cur.append(cp)
            }
        }
        out.append(String(cur))
        return out
    }
}
