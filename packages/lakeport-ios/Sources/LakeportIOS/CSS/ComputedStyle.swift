import Foundation

/// Computed values of one element (lengths in pt == CSS px; percentages stay symbolic in `CssLength`
/// until layout).
public final class ComputedStyle: CustomStringConvertible {
    public var placeholderStyle: ComputedStyle? = nil
    public var placeholderColorSpecified: Bool = false
    public func placeholderTextColor(_ nativeColor: UInt32) -> UInt32 {
        let base=placeholderColorSpecified ? color : nativeColor
        let alpha=UInt32((Float(base >> 24) * Swift.max(0,Swift.min(1,opacity))).rounded())
        return (base & 0x00ffffff) | (alpha << 24)
    }
    /* display */
    public static let D_BLOCK = 0
    public static let D_INLINE = 1
    public static let D_INLINE_BLOCK = 2
    public static let D_FLEX = 3
    public static let D_INLINE_FLEX = 4
    public static let D_GRID = 5
    public static let D_INLINE_GRID = 6
    public static let D_NONE = 7
    public static let D_CONTENTS = 8

    /* position */
    public static let P_STATIC = 0
    public static let P_RELATIVE = 1
    public static let P_ABSOLUTE = 2
    public static let P_FIXED = 3
    /// `position: sticky` (CSS Positioned Layout 3, section 3.4): laid out in-flow exactly like `relative` with a zero
    /// offset; the paint-time offset against the nearest scrollport comes from `StickyPosition`.
    public static let P_STICKY = 4

    /* flex-direction */
    public static let FD_ROW = 0
    public static let FD_ROW_REVERSE = 1
    public static let FD_COLUMN = 2
    public static let FD_COLUMN_REVERSE = 3

    /* alignment (justify-content / align-* / justify-*) */
    public static let A_AUTO = 0
    public static let A_FLEX_START = 1
    public static let A_CENTER = 2
    public static let A_FLEX_END = 3
    public static let A_SPACE_BETWEEN = 4
    public static let A_SPACE_AROUND = 5
    public static let A_SPACE_EVENLY = 6
    public static let A_STRETCH = 7
    public static let A_BASELINE = 8
    public static let A_NORMAL = 9

    /* overflow */
    public static let O_VISIBLE = 0
    public static let O_HIDDEN = 1
    public static let O_AUTO = 2
    public static let O_SCROLL = 3
    public static let O_CLIP = 4

    /* appearance */
    public static let AP_AUTO = 0
    public static let AP_NONE = 1
    public static let APPEARANCE_AUTO = 0
    public static let APPEARANCE_NONE = 1

    /* box-sizing */
    public static let BOX_CONTENT_BOX = 0
    public static let BOX_BORDER_BOX = 1

    /* border-style */
    public static let BS_NONE = 0
    public static let BS_SOLID = 1
    public static let BS_DASHED = 2
    public static let BS_DOTTED = 3

    /* text */
    public static let TA_START = 0
    public static let TA_LEFT = 1
    public static let TA_CENTER = 2
    public static let TA_RIGHT = 3
    public static let TA_END = 4
    public static let TA_JUSTIFY = 5

    public static let TT_NONE = 0
    public static let TT_UPPERCASE = 1
    public static let TT_LOWERCASE = 2
    public static let TT_CAPITALIZE = 3

    public static let TD_UNDERLINE = 1
    public static let TD_LINE_THROUGH = 2
    public static let TD_OVERLINE = 4

    public static let WS_NORMAL = 0
    public static let WS_NOWRAP = 1
    public static let WS_PRE = 2
    public static let WS_PRE_WRAP = 3
    public static let WS_PRE_LINE = 4

    public static let OW_NORMAL = 0
    public static let OW_BREAK_WORD = 1
    public static let OW_ANYWHERE = 2

    public static let WB_NORMAL = 0
    public static let WB_BREAK_ALL = 1
    public static let WB_KEEP_ALL = 2

    public static let LH_NORMAL = 0
    public static let LH_NUMBER = 1
    public static let LH_PX = 2
    public static let LINE_HEIGHT_NORMAL: Float = 1.2

    public var tagKind: Int = TagKind.DIV

    public var display: Int = ComputedStyle.D_INLINE
    public var position: Int = ComputedStyle.P_STATIC
    public var intrinsicAspectRatio: Bool = false
    public var borderBox: Bool = false
    public var boxSizing: Int {
        get { borderBox ? ComputedStyle.BOX_BORDER_BOX : ComputedStyle.BOX_CONTENT_BOX }
        set { borderBox = (newValue == ComputedStyle.BOX_BORDER_BOX) }
    }
    /// Preferred `width / height` ratio (`<= 0` means `auto` / none).
    public var aspectRatio: Float = 0
    public var appearance: Int = ComputedStyle.AP_AUTO
    public var appearanceNone: Bool {
        get { appearance == ComputedStyle.AP_NONE }
        set { appearance = newValue ? ComputedStyle.AP_NONE : ComputedStyle.AP_AUTO }
    }
    public var width: CssLength = .AUTO_LENGTH
    public var height: CssLength = .AUTO_LENGTH
    public var minWidth: CssLength = .AUTO_LENGTH
    public var minHeight: CssLength = .AUTO_LENGTH
    public var maxWidth: CssLength = .NONE_LENGTH
    public var maxHeight: CssLength = .NONE_LENGTH
    public var marginTop: CssLength = .ZERO
    public var marginRight: CssLength = .ZERO
    public var marginBottom: CssLength = .ZERO
    public var marginLeft: CssLength = .ZERO
    public var paddingTop: CssLength = .ZERO
    public var paddingRight: CssLength = .ZERO
    public var paddingBottom: CssLength = .ZERO
    public var paddingLeft: CssLength = .ZERO

    /// Used border widths (0 when the side's style is none/hidden).
    public var borderTop: Float = 0
    public var borderRight: Float = 0
    public var borderBottom: Float = 0
    public var borderLeft: Float = 0
    public var borderTopStyle: Int = 0
    public var borderRightStyle: Int = 0
    public var borderBottomStyle: Int = 0
    public var borderLeftStyle: Int = 0
    public var borderTopColor: UInt32 = 0
    public var borderRightColor: UInt32 = 0
    public var borderBottomColor: UInt32 = 0
    public var borderLeftColor: UInt32 = 0

    /// Non-layout outline properties.
    public var outlineWidth: Float = 0
    public var outlineStyle: Int = 0
    public var outlineColor: UInt32 = 0
    public var outlineOffset: Float = 0

    /// Corner radii `[tlX, tlY, trX, trY, brX, brY, blX, blY]`.
    public var radii: [CssLength] = Array(repeating: .ZERO, count: 8)
    public var top: CssLength = .AUTO_LENGTH
    public var right: CssLength = .AUTO_LENGTH
    public var bottom: CssLength = .AUTO_LENGTH
    public var left: CssLength = .AUTO_LENGTH
    public var zIndex: Int = 0
    public var zIndexAuto: Bool = true

    public var flexDirection: Int = ComputedStyle.FD_ROW
    public var flexWrap: Bool = false
    public var justifyContent: Int = ComputedStyle.A_NORMAL
    public var alignItems: Int = ComputedStyle.A_NORMAL
    public var alignSelf: Int = ComputedStyle.A_AUTO
    public var alignContent: Int = ComputedStyle.A_NORMAL
    public var justifyItems: Int = ComputedStyle.A_NORMAL
    public var justifySelf: Int = ComputedStyle.A_AUTO
    public var flexGrow: Float = 0
    public var flexShrink: Float = 1
    public var flexBasis: CssLength = .AUTO_LENGTH
    public var order: Int = 0

    /// `nil` == `normal` (0 for flex/grid).
    public var rowGap: CssLength? = nil
    public var columnGap: CssLength? = nil
    public var gridTemplateColumns: GridTemplate? = nil
    public var gridTemplateRows: GridTemplate? = nil
    public var gridTemplateAreas: GridAreas? = nil
    public var gridAutoRows: GridTemplate.Track? = nil
    public var gridAutoFlowColumn: Bool = false
    public var gridAutoFlowDense: Bool = false

    /// Grid line placement: start/end line numbers (0 = auto) or span counts, plus optional named grid areas.
    public var gridColumnStart: Int = 0
    public var gridColumnEnd: Int = 0
    public var gridColumnSpan: Int = 1
    public var gridRowStart: Int = 0
    public var gridRowEnd: Int = 0
    public var gridRowSpan: Int = 1
    public var gridColumnStartArea: String? = nil
    public var gridColumnEndArea: String? = nil
    public var gridRowStartArea: String? = nil
    public var gridRowEndArea: String? = nil

    public var overflowX: Int = ComputedStyle.O_VISIBLE
    public var overflowY: Int = ComputedStyle.O_VISIBLE
    public var visible: Bool = true
    public var opacity: Float = 1.0
    public var pointerEventsNone: Bool = false

    public var backgroundColor: UInt32 = 0
    public var backgroundImage: CssGradient? = nil
    public var boxShadow: [CssShadow] = []
    public var firstBoxShadow: CssShadow? { boxShadow.first }
    /// True when an author/inline declaration painted background or border (native control look is replaced).
    public var authorPaint: Bool = false

    public var color: UInt32 = 0xFF000000
    public var fontSize: Float = 16.0
    public var rootFontSize: Float = 16.0
    public var fontWeight: Int = 400
    public var italic: Bool = false
    public var fontFamily: String = "sans-serif"
    public var lineHeightKind: Int = ComputedStyle.LH_NORMAL
    public var lineHeight: Float = 0
    public var letterSpacing: Float = 0
    public var wordSpacing: Float = 0
    public var textIndent: CssLength = .ZERO
    public var textAlign: Int = ComputedStyle.TA_START
    public var textTransform: Int = ComputedStyle.TT_NONE
    public var textDecoration: Int = 0
    public var decorationsInEffect: Int = 0
    public var whiteSpace: Int = ComputedStyle.WS_NORMAL
    public var overflowWrap: Int = ComputedStyle.OW_NORMAL
    public var wordBreak: Int = ComputedStyle.WB_NORMAL
    public var textOverflowEllipsis: Bool = false
    public var lineClamp: Int = 0

    /// Generated content for `::before` / `::after` (`nil` == `normal` / `none`, i.e. no box generated).
    public var content: String? = nil
    public var transformOriginX: CssLength = .percent(50)
    public var transformOriginY: CssLength = .percent(50)
    public var transform: CssTransform = .NONE
    public var transformList: CssTransform = .NONE
    public var individualTranslate: CssTransform = .NONE
    public var individualRotate: CssTransform = .NONE
    public var individualScale: CssTransform = .NONE
    public var transitions: [CssAnimation.Transition] = []
    public var animations: [CssAnimation.Animation] = []

    public var custom: CustomProperties = .EMPTY

    /// Underlying (pre-`animation-fill-mode`) style when `@keyframes` `forwards`/`both` resting values were
    /// overlaid at rest; `nil` when no fill was applied. Live renderers
    /// sample implicit `0%`/`100%` keyframes from this base so a `to { ... }`-only animation still starts from the
    /// pre-animation value.
    public var animationBase: ComputedStyle? = nil

    public init() {}

    /// Field-by-field copy (every computed field; `animationBase` is shared, not deep-copied).
    public func clone() -> ComputedStyle {
        let c = ComputedStyle()
        c.tagKind = tagKind
        c.display = display
        c.position = position
        c.intrinsicAspectRatio = intrinsicAspectRatio
        c.borderBox = borderBox
        c.aspectRatio = aspectRatio
        c.appearance = appearance
        c.width = width
        c.height = height
        c.minWidth = minWidth
        c.minHeight = minHeight
        c.maxWidth = maxWidth
        c.maxHeight = maxHeight
        c.marginTop = marginTop
        c.marginRight = marginRight
        c.marginBottom = marginBottom
        c.marginLeft = marginLeft
        c.paddingTop = paddingTop
        c.paddingRight = paddingRight
        c.paddingBottom = paddingBottom
        c.paddingLeft = paddingLeft
        c.borderTop = borderTop
        c.borderRight = borderRight
        c.borderBottom = borderBottom
        c.borderLeft = borderLeft
        c.borderTopStyle = borderTopStyle
        c.borderRightStyle = borderRightStyle
        c.borderBottomStyle = borderBottomStyle
        c.borderLeftStyle = borderLeftStyle
        c.borderTopColor = borderTopColor
        c.borderRightColor = borderRightColor
        c.borderBottomColor = borderBottomColor
        c.borderLeftColor = borderLeftColor
        c.outlineWidth = outlineWidth
        c.outlineStyle = outlineStyle
        c.outlineColor = outlineColor
        c.outlineOffset = outlineOffset
        c.radii = radii
        c.top = top
        c.right = right
        c.bottom = bottom
        c.left = left
        c.zIndex = zIndex
        c.zIndexAuto = zIndexAuto
        c.flexDirection = flexDirection
        c.flexWrap = flexWrap
        c.justifyContent = justifyContent
        c.alignItems = alignItems
        c.alignSelf = alignSelf
        c.alignContent = alignContent
        c.justifyItems = justifyItems
        c.justifySelf = justifySelf
        c.flexGrow = flexGrow
        c.flexShrink = flexShrink
        c.flexBasis = flexBasis
        c.order = order
        c.rowGap = rowGap
        c.columnGap = columnGap
        c.gridTemplateColumns = gridTemplateColumns
        c.gridTemplateRows = gridTemplateRows
        c.gridTemplateAreas = gridTemplateAreas
        c.gridAutoRows = gridAutoRows
        c.gridAutoFlowColumn = gridAutoFlowColumn
        c.gridAutoFlowDense = gridAutoFlowDense
        c.gridColumnStart = gridColumnStart
        c.gridColumnEnd = gridColumnEnd
        c.gridColumnSpan = gridColumnSpan
        c.gridRowStart = gridRowStart
        c.gridRowEnd = gridRowEnd
        c.gridRowSpan = gridRowSpan
        c.gridColumnStartArea = gridColumnStartArea
        c.gridColumnEndArea = gridColumnEndArea
        c.gridRowStartArea = gridRowStartArea
        c.gridRowEndArea = gridRowEndArea
        c.overflowX = overflowX
        c.overflowY = overflowY
        c.visible = visible
        c.opacity = opacity
        c.pointerEventsNone = pointerEventsNone
        c.backgroundColor = backgroundColor
        c.backgroundImage = backgroundImage
        c.boxShadow = boxShadow
        c.placeholderStyle = placeholderStyle
        c.placeholderColorSpecified = placeholderColorSpecified
        c.authorPaint = authorPaint
        c.color = color
        c.fontSize = fontSize
        c.rootFontSize = rootFontSize
        c.fontWeight = fontWeight
        c.italic = italic
        c.fontFamily = fontFamily
        c.lineHeightKind = lineHeightKind
        c.lineHeight = lineHeight
        c.letterSpacing = letterSpacing
        c.wordSpacing = wordSpacing
        c.textIndent = textIndent
        c.textAlign = textAlign
        c.textTransform = textTransform
        c.textDecoration = textDecoration
        c.decorationsInEffect = decorationsInEffect
        c.whiteSpace = whiteSpace
        c.overflowWrap = overflowWrap
        c.wordBreak = wordBreak
        c.textOverflowEllipsis = textOverflowEllipsis
        c.lineClamp = lineClamp
        c.content = content
        c.transformOriginX = transformOriginX
        c.transformOriginY = transformOriginY
        c.transform = transform
        c.transformList = transformList
        c.individualTranslate = individualTranslate
        c.individualRotate = individualRotate
        c.individualScale = individualScale
        c.transitions = transitions
        c.animations = animations
        c.custom = custom
        c.animationBase = animationBase
        return c
    }

    public func isSticky() -> Bool { position == ComputedStyle.P_STICKY }

    // MARK: - Helpers

    public func isNone() -> Bool { display == ComputedStyle.D_NONE }

    public func isContents() -> Bool { display == ComputedStyle.D_CONTENTS }

    public func isFlex() -> Bool { display == ComputedStyle.D_FLEX || display == ComputedStyle.D_INLINE_FLEX }

    public func isGrid() -> Bool { display == ComputedStyle.D_GRID || display == ComputedStyle.D_INLINE_GRID }

    public func isInlineLevel() -> Bool {
        display == ComputedStyle.D_INLINE
            || display == ComputedStyle.D_INLINE_BLOCK
            || display == ComputedStyle.D_INLINE_FLEX
            || display == ComputedStyle.D_INLINE_GRID
    }

    public func isOutOfFlow() -> Bool {
        position == ComputedStyle.P_ABSOLUTE || position == ComputedStyle.P_FIXED
    }

    public func isPositioned() -> Bool { position != ComputedStyle.P_STATIC }

    public func isRow() -> Bool {
        flexDirection == ComputedStyle.FD_ROW || flexDirection == ComputedStyle.FD_ROW_REVERSE
    }

    public func isReverse() -> Bool {
        flexDirection == ComputedStyle.FD_ROW_REVERSE || flexDirection == ComputedStyle.FD_COLUMN_REVERSE
    }

    public func scrollsY() -> Bool {
        overflowY == ComputedStyle.O_AUTO || overflowY == ComputedStyle.O_SCROLL
    }

    public func scrollsX() -> Bool {
        overflowX == ComputedStyle.O_AUTO || overflowX == ComputedStyle.O_SCROLL
    }

    public func clips() -> Bool {
        overflowX != ComputedStyle.O_VISIBLE || overflowY != ComputedStyle.O_VISIBLE
    }

    public func hasAspectRatio() -> Bool {
        !aspectRatio.isNaN && aspectRatio > 0
    }

    public func hasOutline() -> Bool {
        outlineStyle != ComputedStyle.BS_NONE && outlineWidth > 0 && (outlineColor >> 24) != 0
    }

    /// Used line height in pt/px for a given (already scaled) font size.
    public func lineHeightPx(_ fontPx: Float) -> Float {
        switch lineHeightKind {
        case ComputedStyle.LH_NUMBER:
            return lineHeight * fontPx
        case ComputedStyle.LH_PX:
            return fontSize == 0 ? lineHeight : lineHeight * (fontPx / fontSize)
        default:
            return ComputedStyle.LINE_HEIGHT_NORMAL * fontPx
        }
    }

    /// CSS Inline Layout 3 half-leading above the natural font line height.
    public func halfLeading(fontPx: Float, naturalLineHeight: Float) -> Float {
        Swift.max(0, (lineHeightPx(fontPx) - naturalLineHeight) * 0.5)
    }

    public func rowGapPx(_ basis: Float) -> Float {
        guard let rowGap = rowGap else { return 0 }
        let v = rowGap.resolve(basis)
        return v.isNaN ? 0 : Swift.max(0, v)
    }

    public func rowGapPx(_ basis: Float, viewportWidth: Float, viewportHeight: Float) -> Float {
        guard let rowGap = rowGap else { return 0 }
        let v = rowGap.resolve(percentBasisPx: basis, emPx: fontSize, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        return v.isNaN ? 0 : Swift.max(0, v)
    }

    public func columnGapPx(_ basis: Float) -> Float {
        guard let columnGap = columnGap else { return 0 }
        let v = columnGap.resolve(basis)
        return v.isNaN ? 0 : Swift.max(0, v)
    }

    public func columnGapPx(_ basis: Float, viewportWidth: Float, viewportHeight: Float) -> Float {
        guard let columnGap = columnGap else { return 0 }
        let v = columnGap.resolve(percentBasisPx: basis, emPx: fontSize, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        return v.isNaN ? 0 : Swift.max(0, v)
    }

    public func hasBorder() -> Bool {
        borderTop > 0 || borderRight > 0 || borderBottom > 0 || borderLeft > 0
    }

    public func uniformBorder() -> Bool {
        borderTop == borderRight && borderTop == borderBottom && borderTop == borderLeft
            && borderTopColor == borderRightColor && borderTopColor == borderBottomColor && borderTopColor == borderLeftColor
            && borderTopStyle == borderRightStyle && borderTopStyle == borderBottomStyle && borderTopStyle == borderLeftStyle
    }

    public func hasRadius() -> Bool {
        for r in radii where !(r.isAbsolute && r.px == 0) {
            return true
        }
        return false
    }

    /// Equality of everything that affects layout (geometry / text metrics).
    public func sameLayout(_ o: ComputedStyle?) -> Bool {
        guard let o = o else { return false }
        return display == o.display
            && position == o.position
            && intrinsicAspectRatio == o.intrinsicAspectRatio
            && borderBox == o.borderBox
            && aspectRatio == o.aspectRatio
            && appearance == o.appearance
            && width == o.width
            && height == o.height
            && minWidth == o.minWidth
            && minHeight == o.minHeight
            && maxWidth == o.maxWidth
            && maxHeight == o.maxHeight
            && marginTop == o.marginTop
            && marginRight == o.marginRight
            && marginBottom == o.marginBottom
            && marginLeft == o.marginLeft
            && paddingTop == o.paddingTop
            && paddingRight == o.paddingRight
            && paddingBottom == o.paddingBottom
            && paddingLeft == o.paddingLeft
            && borderTop == o.borderTop
            && borderRight == o.borderRight
            && borderBottom == o.borderBottom
            && borderLeft == o.borderLeft
            && top == o.top
            && right == o.right
            && bottom == o.bottom
            && left == o.left
            && zIndex == o.zIndex
            && zIndexAuto == o.zIndexAuto
            && flexDirection == o.flexDirection
            && flexWrap == o.flexWrap
            && justifyContent == o.justifyContent
            && alignItems == o.alignItems
            && alignSelf == o.alignSelf
            && alignContent == o.alignContent
            && justifyItems == o.justifyItems
            && justifySelf == o.justifySelf
            && flexGrow == o.flexGrow
            && flexShrink == o.flexShrink
            && flexBasis == o.flexBasis
            && order == o.order
            && rowGap == o.rowGap
            && columnGap == o.columnGap
            && gridTemplateColumns == o.gridTemplateColumns
            && gridTemplateRows == o.gridTemplateRows
            && gridTemplateAreas == o.gridTemplateAreas
            && gridAutoRows == o.gridAutoRows
            && gridAutoFlowColumn == o.gridAutoFlowColumn
            && gridAutoFlowDense == o.gridAutoFlowDense
            && gridColumnStart == o.gridColumnStart
            && gridColumnEnd == o.gridColumnEnd
            && gridColumnSpan == o.gridColumnSpan
            && gridRowStart == o.gridRowStart
            && gridRowEnd == o.gridRowEnd
            && gridRowSpan == o.gridRowSpan
            && gridColumnStartArea == o.gridColumnStartArea
            && gridColumnEndArea == o.gridColumnEndArea
            && gridRowStartArea == o.gridRowStartArea
            && gridRowEndArea == o.gridRowEndArea
            && overflowX == o.overflowX
            && overflowY == o.overflowY
            && fontSize == o.fontSize
            && rootFontSize == o.rootFontSize
            && fontWeight == o.fontWeight
            && italic == o.italic
            && fontFamily == o.fontFamily
            && lineHeightKind == o.lineHeightKind
            && lineHeight == o.lineHeight
            && letterSpacing == o.letterSpacing
            && wordSpacing == o.wordSpacing
            && textIndent == o.textIndent
            && textTransform == o.textTransform
            && whiteSpace == o.whiteSpace
            && overflowWrap == o.overflowWrap
            && wordBreak == o.wordBreak
            && lineClamp == o.lineClamp
            && textAlign == o.textAlign
            && content == o.content
    }

    /// Equality of paint-only and motion properties.
    public func samePaint(_ o: ComputedStyle?) -> Bool {
        guard let o = o else { return false }
        return visible == o.visible
            && opacity == o.opacity
            && pointerEventsNone == o.pointerEventsNone
            && backgroundColor == o.backgroundColor
            && backgroundImage == o.backgroundImage
            && boxShadow == o.boxShadow
            && authorPaint == o.authorPaint
            && color == o.color
            && textDecoration == o.textDecoration
            && decorationsInEffect == o.decorationsInEffect
            && textOverflowEllipsis == o.textOverflowEllipsis
            && borderTopStyle == o.borderTopStyle
            && borderRightStyle == o.borderRightStyle
            && borderBottomStyle == o.borderBottomStyle
            && borderLeftStyle == o.borderLeftStyle
            && borderTopColor == o.borderTopColor
            && borderRightColor == o.borderRightColor
            && borderBottomColor == o.borderBottomColor
            && borderLeftColor == o.borderLeftColor
            && outlineWidth == o.outlineWidth
            && outlineStyle == o.outlineStyle
            && outlineColor == o.outlineColor
            && outlineOffset == o.outlineOffset
            && radii == o.radii
            && transformOriginX == o.transformOriginX && transformOriginY == o.transformOriginY
            && transform == o.transform
            && transitions == o.transitions
            && animations == o.animations
    }

    public var description: String {
        "\(TagKind.name(tagKind)){display=\(display) pos=\(position) w=\(width) h=\(height) color=\(CssColor.toHex(color)) bg=\(CssColor.toHex(backgroundColor)) font=\(fontSize)/\(fontWeight)}"
    }
}
