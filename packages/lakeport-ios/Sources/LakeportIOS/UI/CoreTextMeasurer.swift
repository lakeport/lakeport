#if canImport(UIKit)
import UIKit
import CoreText
import Foundation

public typealias CoreTextMeasurer = UIKitTextMeasurer

/// `TextMeasurer` backed by CoreText (`CTFramesetter`) + UIKit `UIFont` / `NSAttributedString` metrics.
/// Coordinates match CSS px / UIKit points (`1 pt == 1 CSS px`), with subpixel widths snapped upward to the
/// display pixel grid (`density` = `UIScreen` / `UITraitCollection.displayScale`) and cached in an O(1) LRU map.
public final class UIKitTextMeasurer: TextMeasurer {
    public let density: Float
    public let fontScale: Float
    /// Shared bounded LRU (2,048 entries by default) with hit / miss / eviction counters.
    public let cache: TextMeasureCache

    public init(density: Float = 1.0, fontScale: Float = 1.0, maxCacheEntries: Int = TextMeasureCache.defaultCapacity) {
        self.density = density > 0 ? density : 1.0
        self.fontScale = fontScale > 0 ? fontScale : 1.0
        self.cache = TextMeasureCache(capacity: max(1, maxCacheEntries))
    }

    public var cacheHits: Int { cache.hits }
    public var cacheMisses: Int { cache.misses }
    public var cacheCount: Int { cache.count }

    private func cacheKey(_ text: String, _ style: ComputedStyle, fontPt: Float, lineH: Float, maxWidth: Float, maxLines: Int, kind: UInt8) -> TextMeasureKey {
        TextMeasureKey(
            text: text,
            fontFamily: style.fontFamily,
            fontSize: fontPt,
            fontWeight: style.fontWeight,
            letterSpacing: style.letterSpacing * fontScale,
            wordSpacing: style.wordSpacing * fontScale,
            maxWidthBucket: maxWidth,
            italic: style.italic,
            lineHeight: lineH,
            whiteSpace: style.whiteSpace,
            maxLines: maxLines,
            kind: kind
        )
    }

    public func clear() {
        cache.clear()
    }

    public func fontPoints(_ style: ComputedStyle) -> CGFloat {
        CGFloat(max(1.0, style.fontSize * fontScale))
    }

    public static func fontWeight(_ weight: Int) -> UIFont.Weight {
        switch weight {
        case ..<150: return .ultraLight
        case 150..<250: return .thin
        case 250..<350: return .light
        case 350..<450: return .regular
        case 450..<550: return .medium
        case 550..<650: return .semibold
        case 650..<750: return .bold
        case 750..<850: return .heavy
        default: return .black
        }
    }

    public static func font(for style: ComputedStyle, fontScale: Float = 1.0) -> UIFont {
        let pt = CGFloat(max(1.0, style.fontSize * (fontScale > 0 ? fontScale : 1.0)))
        if let registered = CoreTextFontRegistry.shared.ctFont(
            familyList: style.fontFamily,
            weight: style.fontWeight,
            italic: style.italic,
            size: pt
        ) {
            return registered as UIFont
        }
        let weight = fontWeight(style.fontWeight)
        var base = UIFont.systemFont(ofSize: pt, weight: weight)

        for raw in style.fontFamily.split(separator: ",") {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            let name = trimmed.lowercased()
            if name.isEmpty { continue }
            if name == "monospace" || name == "ui-monospace" || name.contains("mono")
                || name == "menlo" || name == "consolas" || name == "courier new" || name == "courier" {
                base = UIFont.monospacedSystemFont(ofSize: pt, weight: weight)
                break
            }
            if name == "serif" || name == "ui-serif" || name == "georgia" || name.contains("times") {
                if let desc = base.fontDescriptor.withDesign(.serif) {
                    base = UIFont(descriptor: desc, size: pt)
                } else if let georgia = UIFont(name: "Georgia", size: pt) {
                    base = georgia
                }
                break
            }
            if name == "ui-rounded" {
                if let desc = base.fontDescriptor.withDesign(.rounded) {
                    base = UIFont(descriptor: desc, size: pt)
                }
                break
            }
            if name == "sans-serif" || name == "system-ui" || name == "ui-sans-serif"
                || name == "-apple-system" || name == "sf pro" || name == "inter" || name == "roboto" {
                base = UIFont.systemFont(ofSize: pt, weight: weight)
                break
            }
            if let custom = UIFont(name: trimmed, size: pt) {
                base = custom
                break
            }
        }

        if style.italic {
            let traits = base.fontDescriptor.symbolicTraits.union(.traitItalic)
            if let italicDesc = base.fontDescriptor.withSymbolicTraits(traits) {
                return UIFont(descriptor: italicDesc, size: pt)
            }
        }
        return base
    }

    public func resolvedFont(_ style: ComputedStyle) -> UIFont {
        Self.font(for: style, fontScale: fontScale)
    }

    public func lineHeight(_ style: ComputedStyle) -> Float {
        let pt = Float(fontPoints(style))
        return style.lineHeightPx(pt)
    }

    public func fontMetrics(_ style: ComputedStyle) -> (ascent: Float, descent: Float, lineHeight: Float) {
        let f = resolvedFont(style)
        let asc = Float(max(0, f.ascender))
        let desc = Float(max(0, -f.descender))
        let lh = max(Float(f.lineHeight), lineHeight(style))
        return (asc, desc, lh)
    }

    public func measureFragment(_ text: String, style: ComputedStyle) -> Float {
        if text.isEmpty { return 0 }
        let f = resolvedFont(style)
        let ctFont = f as CTFont
        let attrs: [CFString: Any] = [kCTFontAttributeName: ctFont]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
        let ctLine = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        var adv = Double(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
        if style.letterSpacing != 0 {
            adv += Double(text.unicodeScalars.count) * Double(style.letterSpacing * fontScale)
        }
        if style.wordSpacing != 0 {
            let spaces = text.unicodeScalars.filter { $0 == " " }.count
            adv += Double(spaces) * Double(style.wordSpacing * fontScale)
        }
        return Float(max(0.0, adv))
    }

    public func attributes(for style: ComputedStyle, font: UIFont? = nil, alignment: NSTextAlignment = .natural, lineBreakMode: NSLineBreakMode? = nil) -> [NSAttributedString.Key: Any] {
        let f = font ?? resolvedFont(style)
        let pt = Float(f.pointSize)
        let cssLineH = CGFloat(max(Float(f.lineHeight), style.lineHeightPx(pt)))
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = cssLineH
        paragraph.maximumLineHeight = cssLineH
        paragraph.alignment = alignment
        if let lbm = lineBreakMode {
            paragraph.lineBreakMode = lbm
        } else {
            let nowrap = style.whiteSpace == ComputedStyle.WS_NOWRAP || style.whiteSpace == ComputedStyle.WS_PRE
            paragraph.lineBreakMode = nowrap ? .byClipping : .byWordWrapping
        }

        var attrs: [NSAttributedString.Key: Any] = [
            .font: f,
            .paragraphStyle: paragraph
        ]
        if style.letterSpacing != 0 {
            attrs[.kern] = NSNumber(value: Double(style.letterSpacing * fontScale))
        }
        if (style.decorationsInEffect & ComputedStyle.TD_UNDERLINE) != 0 {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if (style.decorationsInEffect & ComputedStyle.TD_LINE_THROUGH) != 0 {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attrs
    }

    public func measure(_ text: String, style: ComputedStyle, maxWidth: Float, maxLines: Int) -> TextMeasurementSize {
        if text.isEmpty {
            return TextMeasurementSize(width: 0, height: 0, lines: 0)
        }

        let fontPt = Float(fontPoints(style))
        let cssLineH = style.lineHeightPx(fontPt)
        let nowrap = style.whiteSpace == ComputedStyle.WS_NOWRAP || style.whiteSpace == ComputedStyle.WS_PRE
        let effectiveMaxLines = maxLines > 0 ? maxLines : (nowrap ? 1 : 0)
        let effectiveMaxWidth: Float = (nowrap || maxWidth.isInfinite || maxWidth.isNaN)
            ? Float.infinity
            : max(1.0, TextMeasureKey.bucket(maxWidth))

        let key = cacheKey(text, style, fontPt: fontPt, lineH: cssLineH, maxWidth: effectiveMaxWidth, maxLines: effectiveMaxLines, kind: TextMeasureKey.KIND_MEASURE)
        if let cached = cache.get(key) {
            return cached
        }

        let f = resolvedFont(style)
        let attrs = attributes(for: style, font: f)
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr as CFAttributedString)

        let constraintW: CGFloat = effectiveMaxWidth.isInfinite ? 10_000_000 : CGFloat(effectiveMaxWidth)
        let framePath = CGPath(rect: CGRect(x: 0, y: 0, width: constraintW, height: 10_000_000), transform: nil)
        let ctFrame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrStr.length), framePath, nil)
        let ctLines = CTFrameGetLines(ctFrame) as? [CTLine] ?? []

        let preserveSpaces = style.whiteSpace == ComputedStyle.WS_PRE || style.whiteSpace == ComputedStyle.WS_PRE_WRAP
        var lineCount = ctLines.count
        if preserveSpaces && text.hasSuffix("\n") {
            lineCount += 1
        }
        if lineCount == 0 {
            lineCount = 1
        }
        if effectiveMaxLines > 0 && lineCount > effectiveMaxLines {
            lineCount = effectiveMaxLines
        }

        var maxLineW: CGFloat = 0
        let inspectCount = min(ctLines.count, lineCount)
        for i in 0..<inspectCount {
            let line = ctLines[i]
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            var w = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            if !preserveSpaces {
                w = max(0, w - CGFloat(CTLineGetTrailingWhitespaceWidth(line)))
            }
            if w > maxLineW {
                maxLineW = w
            }
        }

        let singleLineH = max(Float(f.lineHeight), cssLineH)

        // Cross-check against UIKit's NSString boundingRect so UILabel / UIButton TextKit wrapping never exceeds CTFramesetter lineCount or width.
        let boundSize = CGSize(width: constraintW, height: 10_000_000)
        let rect = (text as NSString).boundingRect(
            with: boundSize,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        if !effectiveMaxWidth.isInfinite && singleLineH > 0 {
            let uiLines = max(1, Int(ceil(rect.height / CGFloat(singleLineH) - 0.1)))
            if effectiveMaxLines > 0 {
                lineCount = min(effectiveMaxLines, max(lineCount, uiLines))
            } else {
                lineCount = max(lineCount, uiLines)
            }
        }
        if lineCount == 1 {
            maxLineW = max(maxLineW, min(constraintW, rect.width))
        }

        let scale = CGFloat(max(1.0, density))
        let snappedWidth = Float(ceil(maxLineW * scale + 1.0) / scale)
        let clampedWidth = effectiveMaxWidth.isInfinite ? snappedWidth : min(effectiveMaxWidth, snappedWidth)
        let totalHeight = Float(lineCount) * singleLineH

        let result = TextMeasurementSize(width: clampedWidth, height: totalHeight, lines: lineCount)
        cache.put(key, result)
        return result
    }

    public func minContentWidth(_ text: String, style: ComputedStyle) -> Float {
        if text.isEmpty { return 0 }
        if style.whiteSpace == ComputedStyle.WS_NOWRAP || style.whiteSpace == ComputedStyle.WS_PRE {
            return measure(text, style: style, maxWidth: .infinity, maxLines: 0).width
        }
        let minKey = cacheKey(
            text, style, fontPt: Float(fontPoints(style)), lineH: 0, maxWidth: .infinity, maxLines: 0,
            kind: TextMeasureKey.KIND_MIN_CONTENT
        )
        if let cached = cache.get(minKey) {
            return cached.width
        }
        let f = resolvedFont(style)
        let attrs = attributes(for: style, font: f, lineBreakMode: .byClipping)
        var maxWordW: CGFloat = 0
        for part in text.components(separatedBy: CharacterSet(charactersIn: " \t\n\r")) where !part.isEmpty {
            let w = (part as NSString).size(withAttributes: attrs).width
            if w > maxWordW {
                maxWordW = w
            }
        }
        let scale = CGFloat(max(1.0, density))
        let minW = Float(ceil(maxWordW * scale + 1.0) / scale)
        cache.put(minKey, TextMeasurementSize(width: minW, height: 0, lines: 0))
        return minW
    }
}
#endif
