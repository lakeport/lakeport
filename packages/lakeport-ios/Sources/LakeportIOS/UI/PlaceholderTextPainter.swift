#if canImport(UIKit)
import UIKit

/// Placeholder-only attributes; the control's entered text and normal typing attributes remain unchanged.
public enum PlaceholderTextPainter {
    public static func attributed(_ text: String, style: ComputedStyle, measurer: UIKitTextMeasurer, traits: UITraitCollection) -> NSAttributedString {
        let font=measurer.resolvedFont(style)
        let nativeColor=UIColor.placeholderText.resolvedColor(with:traits)
        let color=style.placeholderColorSpecified ? CssLayerDecorations.uiColor(style.color) : nativeColor
        let faded=color.withAlphaComponent(color.cgColor.alpha * CGFloat(style.opacity))
        let alignment: NSTextAlignment
        switch style.textAlign {
        case ComputedStyle.TA_CENTER: alignment = .center
        case ComputedStyle.TA_RIGHT,ComputedStyle.TA_END: alignment = .right
        case ComputedStyle.TA_JUSTIFY: alignment = .justified
        case ComputedStyle.TA_LEFT: alignment = .left
        default: alignment = .natural
        }
        var attributes=measurer.attributes(for:style,font:font,alignment:alignment,lineBreakMode:.byWordWrapping)
        attributes[.foregroundColor]=faded
        return NSAttributedString(string:TextTransform.apply(text,style:style),attributes:attributes)
    }
    public static func updateVisibility(_ label: UILabel, textView: UITextView, multiline: Bool) {
        label.isHidden = !multiline || !(textView.text ?? "").isEmpty || (label.attributedText?.string ?? "").isEmpty
    }
}
#endif
