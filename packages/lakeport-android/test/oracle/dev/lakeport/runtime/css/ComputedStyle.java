package dev.lakeport.runtime.css;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Computed values of one element (lengths in dp == CSS px; percentages stay symbolic in {@link CssLength} until
 * layout). Produced by {@link CssCascadeResolver}; immutable by convention once returned.
 */
public final class ComputedStyle {
    public ComputedStyle placeholderStyle;
    public boolean placeholderColorSpecified;
    public int placeholderTextColor(int nativeColor) {
        int base=placeholderColorSpecified ? color : nativeColor;
        int alpha=Math.round((base >>> 24) * Math.max(0f,Math.min(1f,opacity)));
        return (base & 0x00ffffff) | (alpha << 24);
    }

    /* display */
    public static final int D_BLOCK = 0, D_INLINE = 1, D_INLINE_BLOCK = 2, D_FLEX = 3, D_INLINE_FLEX = 4, D_GRID = 5,
            D_INLINE_GRID = 6, D_NONE = 7, D_CONTENTS = 8;
    /* position */
    public static final int P_STATIC = 0, P_RELATIVE = 1, P_ABSOLUTE = 2, P_FIXED = 3, P_STICKY = 4;
    /* box-sizing */
    public static final int BOX_CONTENT_BOX = 0, BOX_BORDER_BOX = 1;
    /* appearance */
    public static final int APPEARANCE_AUTO = 0, APPEARANCE_NONE = 1;
    /* flex-direction */
    public static final int FD_ROW = 0, FD_ROW_REVERSE = 1, FD_COLUMN = 2, FD_COLUMN_REVERSE = 3;
    /* alignment (justify-content / align-* / justify-*) */
    public static final int A_AUTO = 0, A_FLEX_START = 1, A_CENTER = 2, A_FLEX_END = 3, A_SPACE_BETWEEN = 4,
            A_SPACE_AROUND = 5, A_SPACE_EVENLY = 6, A_STRETCH = 7, A_BASELINE = 8, A_NORMAL = 9;
    /* overflow */
    public static final int O_VISIBLE = 0, O_HIDDEN = 1, O_AUTO = 2, O_SCROLL = 3, O_CLIP = 4;
    /* border-style */
    public static final int BS_NONE = 0, BS_SOLID = 1, BS_DASHED = 2, BS_DOTTED = 3;
    /* text */
    public static final int TA_START = 0, TA_LEFT = 1, TA_CENTER = 2, TA_RIGHT = 3, TA_END = 4, TA_JUSTIFY = 5;
    public static final int TT_NONE = 0, TT_UPPERCASE = 1, TT_LOWERCASE = 2, TT_CAPITALIZE = 3;
    public static final int TD_UNDERLINE = 1, TD_LINE_THROUGH = 2, TD_OVERLINE = 4;
    public static final int WS_NORMAL = 0, WS_NOWRAP = 1, WS_PRE = 2, WS_PRE_WRAP = 3, WS_PRE_LINE = 4;
    public static final int OW_NORMAL = 0, OW_BREAK_WORD = 1, OW_ANYWHERE = 2;
    public static final int WB_NORMAL = 0, WB_BREAK_ALL = 1, WB_KEEP_ALL = 2, WB_BREAK_WORD = 3;
    public static final int LH_NORMAL = 0, LH_NUMBER = 1, LH_PX = 2;
    public static final float LINE_HEIGHT_NORMAL = 1.2f;

    public int tagKind = TagKind.DIV;

    public int display = D_INLINE, position = P_STATIC;
    public boolean flexOrGridContext;
    public boolean borderBox;
    public int boxSizing = BOX_CONTENT_BOX;
    public float aspectRatio = Float.NaN;
    public int appearance = APPEARANCE_AUTO;
    public CssLength width = CssLength.AUTO_LENGTH, height = CssLength.AUTO_LENGTH;
    public CssLength minWidth = CssLength.AUTO_LENGTH, minHeight = CssLength.AUTO_LENGTH;
    public CssLength maxWidth = CssLength.NONE_LENGTH, maxHeight = CssLength.NONE_LENGTH;
    public CssLength marginTop = CssLength.ZERO, marginRight = CssLength.ZERO, marginBottom = CssLength.ZERO,
            marginLeft = CssLength.ZERO;
    public CssLength paddingTop = CssLength.ZERO, paddingRight = CssLength.ZERO, paddingBottom = CssLength.ZERO,
            paddingLeft = CssLength.ZERO;
    /** Used border widths (0 when the side's style is none/hidden). */
    public float borderTop, borderRight, borderBottom, borderLeft;
    public int borderTopStyle, borderRightStyle, borderBottomStyle, borderLeftStyle;
    public int borderTopColor, borderRightColor, borderBottomColor, borderLeftColor;
    /** Corner radii {tlX, tlY, trX, trY, brX, brY, blX, blY}. */
    public CssLength[] radii = {CssLength.ZERO, CssLength.ZERO, CssLength.ZERO, CssLength.ZERO, CssLength.ZERO,
            CssLength.ZERO, CssLength.ZERO, CssLength.ZERO};
    /** Outline (paint-only; never affects layout box geometry). */
    public float outlineWidth;
    public int outlineStyle = BS_NONE;
    public int outlineColor;
    public float outlineOffset;
    public CssLength top = CssLength.AUTO_LENGTH, right = CssLength.AUTO_LENGTH, bottom = CssLength.AUTO_LENGTH,
            left = CssLength.AUTO_LENGTH;
    public int zIndex;
    public boolean zIndexAuto = true;

    public int flexDirection = FD_ROW;
    public boolean flexWrap;
    public int justifyContent = A_NORMAL, alignItems = A_NORMAL, alignSelf = A_AUTO, alignContent = A_NORMAL,
            justifyItems = A_NORMAL, justifySelf = A_AUTO;
    public float flexGrow = 0, flexShrink = 1;
    public CssLength flexBasis = CssLength.AUTO_LENGTH;
    public int order;
    /** null == normal (0 for flex/grid). */
    public CssLength rowGap, columnGap;
    public GridTemplate gridTemplateColumns, gridTemplateRows;
    public GridAreas gridTemplateAreas;
    public GridTemplate.Track gridAutoRows;
    public boolean gridAutoFlowColumn;
    public boolean gridAutoFlowDense;
    /** Grid line placement: start/end line numbers (0 = auto) or span counts, plus optional named line idents. */
    public int gridColumnStart, gridColumnEnd, gridColumnSpan = 1, gridRowStart, gridRowEnd, gridRowSpan = 1;
    public String gridColumnStartIdent, gridColumnEndIdent, gridRowStartIdent, gridRowEndIdent;

    public int overflowX = O_VISIBLE, overflowY = O_VISIBLE;
    public boolean visible = true;
    public float opacity = 1f;
    public boolean pointerEventsNone;

    public int backgroundColor;
    public CssGradient backgroundImage;
    public List<CssShadow> boxShadow = Collections.emptyList();
    /** True when an author/inline declaration painted background or border (native control look is replaced). */
    public boolean authorPaint;

    public int color = 0xff000000;
    public float fontSize = 16f;
    public float rootFontSize = OracleCssParse.REM_DP;
    public int fontWeight = 400;
    public boolean italic;
    public String fontFamily = "sans-serif";
    public int lineHeightKind = LH_NORMAL;
    public float lineHeight; // number (LH_NUMBER) or px (LH_PX)
    public float letterSpacing; // px
    public float wordSpacing; // px
    public int textAlign = TA_START, textTransform = TT_NONE;
    public int textDecoration; // own text-decoration-line bits
    public int decorationsInEffect; // propagated from block ancestors (CSS Text Decoration 3 §2)
    public int whiteSpace = WS_NORMAL;
    public int overflowWrap = OW_NORMAL;
    public int wordBreak = WB_NORMAL;
    public CssLength textIndent = CssLength.ZERO;
    public boolean textOverflowEllipsis;
    public int lineClamp; // 0 = none
    /** Generated content for {@code ::before} / {@code ::after} (null == normal / none, i.e. no box generated). */
    public String content;
    public CssTransform transform = CssTransform.NONE;
    public CssTransform transformList = CssTransform.NONE, individualTranslate = CssTransform.NONE,
            individualRotate = CssTransform.NONE, individualScale = CssTransform.NONE;
    /** {@code transform-origin} (initial 50% 50%), relative to the border box. */
    public CssLength transformOriginX = CssLength.percent(50), transformOriginY = CssLength.percent(50);
    public List<CssAnimation.Transition> transitions = Collections.emptyList();
    public List<CssAnimation.Animation> animations = Collections.emptyList();
    /**
     * The style before {@code animation-fill-mode: forwards|both} end-state declarations were applied at rest
     * (null when no fill was applied). Live animators interpolate from this underlying value.
     */
    public ComputedStyle animationBase;
    /** Names of {@code @keyframes} whose forwards fill was applied to this (at-rest) style. */
    public List<String> filledAnimations = Collections.emptyList();

    public CustomProperties custom = CustomProperties.EMPTY;

    /* ------------------------------------------------------------------ helpers */

    public boolean isNone() { return display == D_NONE; }

    public boolean isContents() { return display == D_CONTENTS; }

    public boolean isFlex() { return display == D_FLEX || display == D_INLINE_FLEX; }

    public boolean isGrid() { return display == D_GRID || display == D_INLINE_GRID; }

    public boolean isInlineLevel() { return display == D_INLINE || display == D_INLINE_BLOCK || display == D_INLINE_FLEX || display == D_INLINE_GRID; }

    public boolean isOutOfFlow() { return position == P_ABSOLUTE || position == P_FIXED; }

    public boolean isPositioned() { return position != P_STATIC; }

    /** {@code position: sticky}: laid out in flow (like {@code relative} with offset 0); painted clamped on scroll. */
    public boolean isSticky() { return position == P_STICKY; }

    /** {@code visibility: hidden/collapse} (box keeps its space; no paint, no hit-testing). */
    public boolean isHidden() { return !visible; }

    public boolean isRow() { return flexDirection == FD_ROW || flexDirection == FD_ROW_REVERSE; }

    public boolean isReverse() { return flexDirection == FD_ROW_REVERSE || flexDirection == FD_COLUMN_REVERSE; }

    public boolean hasAspectRatio() { return !Float.isNaN(aspectRatio) && aspectRatio > 0f; }

    public boolean appearanceNone() { return appearance == APPEARANCE_NONE; }

    public boolean hasOutline() { return outlineStyle != BS_NONE && outlineWidth > 0f; }

    public boolean scrollsY() { return overflowY == O_AUTO || overflowY == O_SCROLL; }

    public boolean scrollsX() { return overflowX == O_AUTO || overflowX == O_SCROLL; }

    public boolean clips() { return overflowX != O_VISIBLE || overflowY != O_VISIBLE; }

    /** CSS Overflow 3 §2: {@code hidden / auto / scroll} on either axis establish a scroll container ({@code clip} does not). */
    public boolean isScrollContainer() { return scrollable(overflowX) || scrollable(overflowY); }

    static boolean scrollable(int o) { return o == O_HIDDEN || o == O_AUTO || o == O_SCROLL; }

    /** Used line height in px for a given (already scaled) font size. */
    public float lineHeightPx(float fontPx) {
        switch (lineHeightKind) {
            case LH_NUMBER: return lineHeight * fontPx;
            case LH_PX: return fontSize == 0 ? lineHeight : lineHeight * (fontPx / fontSize);
            default: return LINE_HEIGHT_NORMAL * fontPx;
        }
    }

    public float rowGapPx(float basis) {
        if (rowGap == null) return 0;
        float v = rowGap.resolve(basis);
        return Float.isNaN(v) ? 0 : Math.max(0, v);
    }

    public float rowGapPx(float basis, float viewportW, float viewportH) {
        if (rowGap == null) return 0;
        float v = rowGap.resolve(basis, fontSize, viewportW, viewportH);
        return Float.isNaN(v) ? 0 : Math.max(0, v);
    }

    public float columnGapPx(float basis) {
        if (columnGap == null) return 0;
        float v = columnGap.resolve(basis);
        return Float.isNaN(v) ? 0 : Math.max(0, v);
    }

    public float columnGapPx(float basis, float viewportW, float viewportH) {
        if (columnGap == null) return 0;
        float v = columnGap.resolve(basis, fontSize, viewportW, viewportH);
        return Float.isNaN(v) ? 0 : Math.max(0, v);
    }

    public boolean hasBorder() { return borderTop > 0 || borderRight > 0 || borderBottom > 0 || borderLeft > 0; }

    public boolean uniformBorder() {
        return borderTop == borderRight && borderTop == borderBottom && borderTop == borderLeft
                && borderTopColor == borderRightColor && borderTopColor == borderBottomColor && borderTopColor == borderLeftColor
                && borderTopStyle == borderRightStyle && borderTopStyle == borderBottomStyle && borderTopStyle == borderLeftStyle;
    }

    public boolean hasRadius() {
        for (CssLength r : radii) if (!(r.isAbsolute() && r.px == 0)) return true;
        return false;
    }

    /** Equality of everything that affects layout (geometry/text metrics). */
    public boolean sameLayout(ComputedStyle o) {
        return o != null && display == o.display && position == o.position && borderBox == o.borderBox
                && boxSizing == o.boxSizing && Float.compare(aspectRatio, o.aspectRatio) == 0 && appearance == o.appearance
                && width.equals(o.width) && height.equals(o.height) && minWidth.equals(o.minWidth) && minHeight.equals(o.minHeight)
                && maxWidth.equals(o.maxWidth) && maxHeight.equals(o.maxHeight)
                && marginTop.equals(o.marginTop) && marginRight.equals(o.marginRight) && marginBottom.equals(o.marginBottom)
                && marginLeft.equals(o.marginLeft) && paddingTop.equals(o.paddingTop) && paddingRight.equals(o.paddingRight)
                && paddingBottom.equals(o.paddingBottom) && paddingLeft.equals(o.paddingLeft)
                && borderTop == o.borderTop && borderRight == o.borderRight && borderBottom == o.borderBottom && borderLeft == o.borderLeft
                && top.equals(o.top) && right.equals(o.right) && bottom.equals(o.bottom) && left.equals(o.left)
                && zIndex == o.zIndex && zIndexAuto == o.zIndexAuto && flexDirection == o.flexDirection && flexWrap == o.flexWrap
                && justifyContent == o.justifyContent && alignItems == o.alignItems && alignSelf == o.alignSelf
                && alignContent == o.alignContent && justifyItems == o.justifyItems && justifySelf == o.justifySelf
                && flexGrow == o.flexGrow && flexShrink == o.flexShrink && flexBasis.equals(o.flexBasis) && order == o.order
                && eq(rowGap, o.rowGap) && eq(columnGap, o.columnGap) && eq(gridTemplateColumns, o.gridTemplateColumns)
                && eq(gridTemplateRows, o.gridTemplateRows) && eq(gridTemplateAreas, o.gridTemplateAreas) && eq(gridAutoRows, o.gridAutoRows)
                && gridAutoFlowColumn == o.gridAutoFlowColumn && gridAutoFlowDense == o.gridAutoFlowDense
                && gridColumnStart == o.gridColumnStart && gridColumnEnd == o.gridColumnEnd && gridColumnSpan == o.gridColumnSpan
                && gridRowStart == o.gridRowStart && gridRowEnd == o.gridRowEnd && gridRowSpan == o.gridRowSpan
                && eq(gridColumnStartIdent, o.gridColumnStartIdent) && eq(gridColumnEndIdent, o.gridColumnEndIdent)
                && eq(gridRowStartIdent, o.gridRowStartIdent) && eq(gridRowEndIdent, o.gridRowEndIdent)
                && overflowX == o.overflowX && overflowY == o.overflowY && fontSize == o.fontSize && rootFontSize == o.rootFontSize
                && fontWeight == o.fontWeight && italic == o.italic && fontFamily.equals(o.fontFamily) && lineHeightKind == o.lineHeightKind
                && lineHeight == o.lineHeight && letterSpacing == o.letterSpacing && wordSpacing == o.wordSpacing
                && textTransform == o.textTransform && whiteSpace == o.whiteSpace && overflowWrap == o.overflowWrap
                && wordBreak == o.wordBreak && textIndent.equals(o.textIndent)
                && lineClamp == o.lineClamp && textAlign == o.textAlign && eq(content, o.content);
    }

    /** Equality of paint-only properties. */
    public boolean samePaint(ComputedStyle o) {
        return o != null && visible == o.visible && opacity == o.opacity && pointerEventsNone == o.pointerEventsNone
                && backgroundColor == o.backgroundColor && eq(backgroundImage, o.backgroundImage) && boxShadow.equals(o.boxShadow)
                && authorPaint == o.authorPaint && color == o.color && textDecoration == o.textDecoration
                && decorationsInEffect == o.decorationsInEffect && textOverflowEllipsis == o.textOverflowEllipsis
                && borderTopStyle == o.borderTopStyle && borderRightStyle == o.borderRightStyle
                && borderBottomStyle == o.borderBottomStyle && borderLeftStyle == o.borderLeftStyle
                && borderTopColor == o.borderTopColor && borderRightColor == o.borderRightColor
                && borderBottomColor == o.borderBottomColor && borderLeftColor == o.borderLeftColor
                && outlineWidth == o.outlineWidth && outlineStyle == o.outlineStyle
                && outlineColor == o.outlineColor && outlineOffset == o.outlineOffset
                && Arrays.equals(radii, o.radii) && transformOriginX.equals(o.transformOriginX)
                && transformOriginY.equals(o.transformOriginY) && transform.equals(o.transform);
    }

    static boolean eq(Object a, Object b) { return a == null ? b == null : a.equals(b); }

    @Override
    public String toString() {
        return TagKind.name(tagKind) + "{display=" + display + " pos=" + position + " w=" + width + " h=" + height
                + " color=" + CssColor.toHex(color) + " bg=" + CssColor.toHex(backgroundColor) + " font=" + fontSize + "/"
                + fontWeight + "}";
    }
}
