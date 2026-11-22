package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Turns the winning declarations of one element into computed values: {@code var()} substitution and deferred
 * shorthand expansion, CSS-wide keywords, inheritance from the parent's computed style, unit resolution
 * ({@code color} and {@code font-size} first so {@code currentColor} and {@code em} are known), used border widths,
 * blockification of flex/grid items and out-of-flow boxes, and text-decoration propagation.
 */
final class StyleComputer {
    final ComputedStyle cs;
    final ComputedStyle parent;
    final ViewportContext vp;
    final Map<String, CssCascadeResolver.Declared> declared;
    OracleCssParse.UnitContext ctx;
    private final boolean[] borderColorCurrent = {true, true, true, true};
    private boolean outlineColorCurrent = true;
    private final ComputedStyle initial;
    private boolean colorDeclared;
    private List<String> trProps = Collections.singletonList("all");
    private List<Float> trDurs = Collections.singletonList(0f);
    private List<CssAnimation.Easing> trEasings = Collections.singletonList(CssAnimation.Easing.EASE);
    private List<Float> trDelays = Collections.singletonList(0f);
    private List<String> anNames = Collections.emptyList();
    private List<Float> anDurs = Collections.singletonList(0f);
    private List<CssAnimation.Easing> anEasings = Collections.singletonList(CssAnimation.Easing.EASE);
    private List<Float> anDelays = Collections.singletonList(0f);
    private List<Float> anIters = Collections.singletonList(1f);
    private List<Integer> anDirs = Collections.singletonList(CssAnimation.DIR_NORMAL);
    private List<Integer> anFills = Collections.singletonList(CssAnimation.FILL_NONE);

    StyleComputer(ComputedStyle cs, ComputedStyle parent, ViewportContext vp, Map<String, CssCascadeResolver.Declared> declared) {
        this.cs = cs;
        this.parent = parent;
        this.vp = vp;
        this.declared = declared;
        this.initial = new ComputedStyle();
    }

    void run() {
        if (parent != null) for (String p : INHERITED_FIELDS) copy(p, parent, cs);
        apply("color");
        apply("font-size");
        cs.rootFontSize = (parent == null || cs.tagKind == TagKind.DOCUMENT) ? cs.fontSize : parent.rootFontSize;
        ctx = new OracleCssParse.UnitContext(cs.fontSize, cs.rootFontSize, vp.widthDp, vp.heightDp);
        List<String> props = new ArrayList<String>(declared.keySet());
        Collections.sort(props); // deterministic application order (no property depends on another's raw order)
        for (String p : props) {
            if (p.startsWith("--") || p.equals("color") || p.equals("font-size")) continue;
            apply(p);
        }
        finish();
    }

    void applyKeyProp(String prop) { apply(prop); composeTransform(); }

    private void composeTransform() {
        cs.transform = CssTransform.compose(cs.individualTranslate, cs.individualRotate, cs.individualScale, cs.transformList);
    }

    static final String[] INHERITED_FIELDS = {"color", "font-size", "font-weight", "font-style", "font-family",
            "line-height", "letter-spacing", "word-spacing", "text-align", "text-transform", "white-space",
            "overflow-wrap", "word-break", "text-indent", "visibility", "pointer-events"};

    private void apply(String prop) {
        CssCascadeResolver.Declared d = declared.get(prop);
        if (d == null) return;
        if(prop.equals("color")) cs.placeholderColorSpecified=d.author;
        String v = d.value;
        if (d.pending) {
            String sub = ValueParser.substitute(v, cs.custom::get);
            if (sub == null) {
                unset(prop);
                return;
            }
            if (d.shorthand != null) {
                Map<String, String> ex = CssProperties.expand(d.shorthand, sub);
                if (ex == null || ex.get(prop) == null) {
                    unset(prop);
                    return;
                }
                v = ex.get(prop);
            } else {
                v = sub;
            }
        }
        String kw = CssParse.lower(v.trim());
        switch (kw) {
            case "inherit": inherit(prop); return;
            case "initial": copy(prop, initial, cs); markInitial(prop); return;
            case "unset": unset(prop); return;
            case "revert": case "revert-layer": if(prop.equals("color")) cs.placeholderColorSpecified=false; unset(prop); return;
            default: break;
        }
        if (ctx == null) {
            float rem = (parent == null || cs.tagKind == TagKind.DOCUMENT) ? OracleCssParse.REM_DP : parent.rootFontSize;
            ctx = new OracleCssParse.UnitContext(parent != null ? parent.fontSize : 16f, rem, vp.widthDp, vp.heightDp);
        }
        if (!applyValue(prop, v)) {
            unset(prop); // invalid at computed-value time (only reachable through var())
            return;
        }
        if (prop.equals("color")) colorDeclared = true;
        if (d.author && isPaint(prop)) cs.authorPaint = true;
    }

    static boolean isPaint(String p) {
        return p.equals("background-color") || p.equals("background-image")
                || (p.startsWith("border-") && (p.endsWith("-width") || p.endsWith("-style") || p.endsWith("-color")));
    }

    private void unset(String prop) {
        if (CssProperties.isInherited(prop)) inherit(prop);
        else {
            copy(prop, initial, cs);
            markInitial(prop);
        }
    }

    private void inherit(String prop) {
        if (parent == null) {
            copy(prop, initial, cs);
            markInitial(prop);
            return;
        }
        copy(prop, parent, cs);
        if (parent.fontSize != cs.fontSize) bindEmField(prop, cs, parent.fontSize);
        int side = borderSide(prop, "-color");
        if (side >= 0) borderColorCurrent[side] = false;
        if (prop.equals("outline-color")) outlineColorCurrent = false;
    }

    private void markInitial(String prop) {
        int side = borderSide(prop, "-color");
        if (side >= 0) borderColorCurrent[side] = true;
        if (prop.equals("outline-color")) outlineColorCurrent = true;
        if (prop.equals("display")) cs.display = ComputedStyle.D_INLINE;
        if (prop.equals("color")) cs.color = 0xff000000;
    }

    static void bindEmField(String p, ComputedStyle t, float emPx) {
        switch (p) {
            case "width": t.width = t.width.bindInheritedEm(emPx); break;
            case "height": t.height = t.height.bindInheritedEm(emPx); break;
            case "min-width": t.minWidth = t.minWidth.bindInheritedEm(emPx); break;
            case "min-height": t.minHeight = t.minHeight.bindInheritedEm(emPx); break;
            case "max-width": t.maxWidth = t.maxWidth.bindInheritedEm(emPx); break;
            case "max-height": t.maxHeight = t.maxHeight.bindInheritedEm(emPx); break;
            case "margin-top": t.marginTop = t.marginTop.bindInheritedEm(emPx); break;
            case "margin-right": t.marginRight = t.marginRight.bindInheritedEm(emPx); break;
            case "margin-bottom": t.marginBottom = t.marginBottom.bindInheritedEm(emPx); break;
            case "margin-left": t.marginLeft = t.marginLeft.bindInheritedEm(emPx); break;
            case "padding-top": t.paddingTop = t.paddingTop.bindInheritedEm(emPx); break;
            case "padding-right": t.paddingRight = t.paddingRight.bindInheritedEm(emPx); break;
            case "padding-bottom": t.paddingBottom = t.paddingBottom.bindInheritedEm(emPx); break;
            case "padding-left": t.paddingLeft = t.paddingLeft.bindInheritedEm(emPx); break;
            case "top": t.top = t.top.bindInheritedEm(emPx); break;
            case "right": t.right = t.right.bindInheritedEm(emPx); break;
            case "bottom": t.bottom = t.bottom.bindInheritedEm(emPx); break;
            case "left": t.left = t.left.bindInheritedEm(emPx); break;
            case "flex-basis": t.flexBasis = t.flexBasis.bindInheritedEm(emPx); break;
            case "row-gap": if (t.rowGap != null) t.rowGap = t.rowGap.bindInheritedEm(emPx); break;
            case "column-gap": if (t.columnGap != null) t.columnGap = t.columnGap.bindInheritedEm(emPx); break;
            case "text-indent": t.textIndent = t.textIndent.bindInheritedEm(emPx); break;
            default: break;
        }
    }

    static int borderSide(String prop, String suffix) {
        if (!prop.startsWith("border-") || !prop.endsWith(suffix)) return -1;
        String s = prop.substring(7, prop.length() - suffix.length());
        for (int i = 0; i < 4; i++) if (CssProperties.SIDES[i].equals(s)) return i;
        return -1;
    }

    /* ------------------------------------------------------------------ field copy (inherit / initial) */

    static void copy(String p, ComputedStyle f, ComputedStyle t) {
        switch (p) {
            case "display": t.display = f.display; break;
            case "position": t.position = f.position; break;
            case "box-sizing": t.borderBox = f.borderBox; t.boxSizing = f.boxSizing; break;
            case "aspect-ratio": t.aspectRatio = f.aspectRatio; break;
            case "appearance": t.appearance = f.appearance; break;
            case "width": t.width = f.width; break;
            case "height": t.height = f.height; break;
            case "min-width": t.minWidth = f.minWidth; break;
            case "min-height": t.minHeight = f.minHeight; break;
            case "max-width": t.maxWidth = f.maxWidth; break;
            case "max-height": t.maxHeight = f.maxHeight; break;
            case "margin-top": t.marginTop = f.marginTop; break;
            case "margin-right": t.marginRight = f.marginRight; break;
            case "margin-bottom": t.marginBottom = f.marginBottom; break;
            case "margin-left": t.marginLeft = f.marginLeft; break;
            case "padding-top": t.paddingTop = f.paddingTop; break;
            case "padding-right": t.paddingRight = f.paddingRight; break;
            case "padding-bottom": t.paddingBottom = f.paddingBottom; break;
            case "padding-left": t.paddingLeft = f.paddingLeft; break;
            case "border-top-width": t.borderTop = f.borderTop; break;
            case "border-right-width": t.borderRight = f.borderRight; break;
            case "border-bottom-width": t.borderBottom = f.borderBottom; break;
            case "border-left-width": t.borderLeft = f.borderLeft; break;
            case "border-top-style": t.borderTopStyle = f.borderTopStyle; break;
            case "border-right-style": t.borderRightStyle = f.borderRightStyle; break;
            case "border-bottom-style": t.borderBottomStyle = f.borderBottomStyle; break;
            case "border-left-style": t.borderLeftStyle = f.borderLeftStyle; break;
            case "border-top-color": t.borderTopColor = f.borderTopColor; break;
            case "border-right-color": t.borderRightColor = f.borderRightColor; break;
            case "border-bottom-color": t.borderBottomColor = f.borderBottomColor; break;
            case "border-left-color": t.borderLeftColor = f.borderLeftColor; break;
            case "border-top-left-radius": t.radii[0] = f.radii[0]; t.radii[1] = f.radii[1]; break;
            case "border-top-right-radius": t.radii[2] = f.radii[2]; t.radii[3] = f.radii[3]; break;
            case "border-bottom-right-radius": t.radii[4] = f.radii[4]; t.radii[5] = f.radii[5]; break;
            case "border-bottom-left-radius": t.radii[6] = f.radii[6]; t.radii[7] = f.radii[7]; break;
            case "outline-width": t.outlineWidth = f.outlineWidth; break;
            case "outline-style": t.outlineStyle = f.outlineStyle; break;
            case "outline-color": t.outlineColor = f.outlineColor; break;
            case "outline-offset": t.outlineOffset = f.outlineOffset; break;
            case "top": t.top = f.top; break;
            case "right": t.right = f.right; break;
            case "bottom": t.bottom = f.bottom; break;
            case "left": t.left = f.left; break;
            case "z-index": t.zIndex = f.zIndex; t.zIndexAuto = f.zIndexAuto; break;
            case "flex-direction": t.flexDirection = f.flexDirection; break;
            case "flex-wrap": t.flexWrap = f.flexWrap; break;
            case "justify-content": t.justifyContent = f.justifyContent; break;
            case "align-items": t.alignItems = f.alignItems; break;
            case "align-self": t.alignSelf = f.alignSelf; break;
            case "align-content": t.alignContent = f.alignContent; break;
            case "justify-items": t.justifyItems = f.justifyItems; break;
            case "justify-self": t.justifySelf = f.justifySelf; break;
            case "flex-grow": t.flexGrow = f.flexGrow; break;
            case "flex-shrink": t.flexShrink = f.flexShrink; break;
            case "flex-basis": t.flexBasis = f.flexBasis; break;
            case "order": t.order = f.order; break;
            case "row-gap": t.rowGap = f.rowGap; break;
            case "column-gap": t.columnGap = f.columnGap; break;
            case "grid-template-columns": t.gridTemplateColumns = f.gridTemplateColumns; break;
            case "grid-template-rows": t.gridTemplateRows = f.gridTemplateRows; break;
            case "grid-template-areas": t.gridTemplateAreas = f.gridTemplateAreas; break;
            case "grid-auto-rows": t.gridAutoRows = f.gridAutoRows; break;
            case "grid-auto-flow": t.gridAutoFlowColumn = f.gridAutoFlowColumn; t.gridAutoFlowDense = f.gridAutoFlowDense; break;
            case "grid-column-start": t.gridColumnStart = f.gridColumnStart; t.gridColumnStartIdent = f.gridColumnStartIdent; spanFrom(f, t, true); break;
            case "grid-column-end": t.gridColumnEnd = f.gridColumnEnd; t.gridColumnEndIdent = f.gridColumnEndIdent; spanFrom(f, t, true); break;
            case "grid-row-start": t.gridRowStart = f.gridRowStart; t.gridRowStartIdent = f.gridRowStartIdent; spanFrom(f, t, false); break;
            case "grid-row-end": t.gridRowEnd = f.gridRowEnd; t.gridRowEndIdent = f.gridRowEndIdent; spanFrom(f, t, false); break;
            case "overflow-x": t.overflowX = f.overflowX; break;
            case "overflow-y": t.overflowY = f.overflowY; break;
            case "visibility": t.visible = f.visible; break;
            case "opacity": t.opacity = f.opacity; break;
            case "pointer-events": t.pointerEventsNone = f.pointerEventsNone; break;
            case "background-color": t.backgroundColor = f.backgroundColor; break;
            case "background-image": t.backgroundImage = f.backgroundImage; break;
            case "box-shadow": t.boxShadow = f.boxShadow; break;
            case "color": t.color = f.color; break;
            case "font-size": t.fontSize = f.fontSize; break;
            case "font-weight": t.fontWeight = f.fontWeight; break;
            case "font-style": t.italic = f.italic; break;
            case "font-family": t.fontFamily = f.fontFamily; break;
            case "line-height": t.lineHeightKind = f.lineHeightKind; t.lineHeight = f.lineHeight; break;
            case "letter-spacing": t.letterSpacing = f.letterSpacing; break;
            case "word-spacing": t.wordSpacing = f.wordSpacing; break;
            case "text-align": t.textAlign = f.textAlign; break;
            case "text-transform": t.textTransform = f.textTransform; break;
            case "text-decoration-line": t.textDecoration = f.textDecoration; break;
            case "white-space": t.whiteSpace = f.whiteSpace; break;
            case "overflow-wrap": t.overflowWrap = f.overflowWrap; break;
            case "word-break": t.wordBreak = f.wordBreak; break;
            case "text-indent": t.textIndent = f.textIndent; break;
            case "text-overflow": t.textOverflowEllipsis = f.textOverflowEllipsis; break;
            case "-webkit-line-clamp": t.lineClamp = f.lineClamp; break;
            case "content": t.content = f.content; break;
            case "transform": t.transformList = f.transformList; break;
            case "translate": t.individualTranslate = f.individualTranslate; break;
            case "rotate": t.individualRotate = f.individualRotate; break;
            case "scale": t.individualScale = f.individualScale; break;
            case "transform-origin": t.transformOriginX = f.transformOriginX; t.transformOriginY = f.transformOriginY; break;
            default: break;
        }
    }

    private static void spanFrom(ComputedStyle f, ComputedStyle t, boolean col) {
        if (col) t.gridColumnSpan = f.gridColumnSpan;
        else t.gridRowSpan = f.gridRowSpan;
    }

    /* ------------------------------------------------------------------ value parsing */

    private CssLength len(String v, boolean pct, boolean neg) { return OracleCssParse.length(v, ctx, pct, neg); }

    private CssLength size(String v) {
        String l = CssParse.lower(v.trim());
        switch (l) {
            case "auto": return CssLength.AUTO_LENGTH;
            case "min-content": return CssLength.MIN_CONTENT_LENGTH;
            case "max-content": return CssLength.MAX_CONTENT_LENGTH;
            case "fit-content": return CssLength.FIT_CONTENT_LENGTH;
            case "stretch": case "-webkit-fill-available": case "fill-available": return CssLength.percent(100);
            default: break;
        }
        if (l.startsWith("fit-content(")) return CssLength.FIT_CONTENT_LENGTH;
        return len(v, true, false);
    }

    private static int align(String v, boolean allowAuto) {
        String l = v.trim();
        if (l.startsWith("safe ")) l = l.substring(5).trim();
        if (l.startsWith("unsafe ")) l = l.substring(7).trim();
        switch (l) {
            case "auto": return allowAuto ? ComputedStyle.A_AUTO : -1;
            case "normal": return ComputedStyle.A_NORMAL;
            case "flex-start": case "start": case "self-start": case "left": return ComputedStyle.A_FLEX_START;
            case "flex-end": case "end": case "self-end": case "right": return ComputedStyle.A_FLEX_END;
            case "center": return ComputedStyle.A_CENTER;
            case "space-between": return ComputedStyle.A_SPACE_BETWEEN;
            case "space-around": return ComputedStyle.A_SPACE_AROUND;
            case "space-evenly": return ComputedStyle.A_SPACE_EVENLY;
            case "stretch": return ComputedStyle.A_STRETCH;
            case "baseline": case "first baseline": case "last baseline": return ComputedStyle.A_BASELINE;
            case "legacy": return ComputedStyle.A_NORMAL;
            default: return -1;
        }
    }

    private static int borderStyle(String l) {
        switch (l) {
            case "none": case "hidden": return ComputedStyle.BS_NONE;
            case "solid": case "double": case "groove": case "ridge": case "inset": case "outset": return ComputedStyle.BS_SOLID;
            case "dashed": return ComputedStyle.BS_DASHED;
            case "dotted": return ComputedStyle.BS_DOTTED;
            default: return -1;
        }
    }

    private float borderWidth(String v) {
        switch (CssParse.lower(v.trim())) {
            case "thin": return 1;
            case "medium": return 3;
            case "thick": return 5;
            default: break;
        }
        CssLength l = len(v, false, false);
        return l == null ? Float.NaN : Math.max(0, l.resolve(0, cs.fontSize, vp.widthDp, vp.heightDp));
    }

    private static int overflow(String l) {
        switch (l) {
            case "visible": return ComputedStyle.O_VISIBLE;
            case "hidden": return ComputedStyle.O_HIDDEN;
            case "clip": return ComputedStyle.O_CLIP;
            case "auto": return ComputedStyle.O_AUTO;
            case "scroll": return ComputedStyle.O_SCROLL;
            default: return -1;
        }
    }

    /** Grid line: {line, span}: "auto" {0,0}, "n" {n,0}, "span n" {0,n}; null if invalid. */
    private static int[] gridLine(String v) {
        String l = CssParse.lower(v.trim());
        if (l.equals("auto")) return new int[] {0, 0};
        List<String> t = CssParse.splitSpaces(l);
        if (t.size() == 2 && t.get(0).equals("span")) {
            double n = CssParse.number(t.get(1));
            if (Double.isNaN(n) || n < 1 || n != Math.floor(n)) return null;
            return new int[] {0, (int) n};
        }
        if (t.size() == 1) {
            double n = CssParse.number(t.get(0));
            if (Double.isNaN(n) || n == 0 || n != Math.floor(n)) return null;
            return new int[] {(int) n, 0};
        }
        return null;
    }

    private static int fontWeight(String l, int parentWeight) {
        switch (l) {
            case "normal": case "regular": return 400;
            case "bold": return 700;
            case "thin": case "hairline": return 100;
            case "extralight": case "ultralight": return 200;
            case "light": return 300;
            case "medium": return 500;
            case "semibold": case "demibold": return 600;
            case "extrabold": case "ultrabold": return 800;
            case "black": case "heavy": return 900;
            case "bolder": return parentWeight < 350 ? 400 : parentWeight < 550 ? 700 : 900;
            case "lighter": return parentWeight < 550 ? 100 : parentWeight < 750 ? 400 : 700;
            default: break;
        }
        double n = CssParse.number(l);
        if (Double.isNaN(n) || n < 1 || n > 1000) return -1;
        return (int) Math.round(n);
    }

    /** Applies a var()-free, keyword-free value; false when invalid for {@code prop}. */
    boolean applyValue(String prop, String raw) {
        String v = raw.trim();
        String l = CssParse.lower(v);
        if (v.isEmpty()) return false;
        int side;
        switch (prop) {
            case "display": {
                int d;
                switch (l) {
                    case "block": case "flow-root": case "list-item": case "table": case "table-row":
                    case "table-cell": case "table-row-group": case "table-header-group": case "table-footer-group":
                    case "-webkit-box": case "flow": case "block flow": case "block flow-root":
                        d = ComputedStyle.D_BLOCK; break;
                    case "contents": d = ComputedStyle.D_CONTENTS; break;
                    case "inline": case "inline flow": d = ComputedStyle.D_INLINE; break;
                    case "inline-block": case "inline-table": case "inline flow-root": case "-webkit-inline-box":
                        d = ComputedStyle.D_INLINE_BLOCK; break;
                    case "flex": case "block flex": d = ComputedStyle.D_FLEX; break;
                    case "inline-flex": case "inline flex": d = ComputedStyle.D_INLINE_FLEX; break;
                    case "grid": case "block grid": d = ComputedStyle.D_GRID; break;
                    case "inline-grid": case "inline grid": d = ComputedStyle.D_INLINE_GRID; break;
                    case "none": d = ComputedStyle.D_NONE; break;
                    default: return false;
                }
                cs.display = d;
                return true;
            }
            case "position":
                switch (l) {
                    case "static": cs.position = ComputedStyle.P_STATIC; return true;
                    case "relative": cs.position = ComputedStyle.P_RELATIVE; return true;
                    case "sticky": case "-webkit-sticky": cs.position = ComputedStyle.P_STICKY; return true;
                    case "absolute": cs.position = ComputedStyle.P_ABSOLUTE; return true;
                    case "fixed": cs.position = ComputedStyle.P_FIXED; return true;
                    default: return false;
                }
            case "box-sizing":
                if (l.equals("border-box")) {
                    cs.borderBox = true;
                    cs.boxSizing = ComputedStyle.BOX_BORDER_BOX;
                } else if (l.equals("content-box")) {
                    cs.borderBox = false;
                    cs.boxSizing = ComputedStyle.BOX_CONTENT_BOX;
                } else return false;
                return true;
            case "aspect-ratio":
                return applyAspectRatio(l);
            case "appearance":
                if (l.equals("none")) cs.appearance = ComputedStyle.APPEARANCE_NONE;
                else if (l.equals("auto") || l.equals("button") || l.equals("textfield") || l.equals("menulist")
                        || l.equals("menulist-button") || l.equals("checkbox") || l.equals("radio")
                        || l.equals("searchfield") || l.equals("textarea") || l.equals("listbox")
                        || l.equals("meter") || l.equals("progress-bar") || l.equals("slider-horizontal")) {
                    cs.appearance = ComputedStyle.APPEARANCE_AUTO;
                } else return false;
                return true;
            case "outline-width": {
                float w = borderWidth(v);
                if (Float.isNaN(w)) return false;
                cs.outlineWidth = w;
                return true;
            }
            case "outline-style": {
                int s = l.equals("auto") ? ComputedStyle.BS_SOLID : borderStyle(l);
                if (s < 0) return false;
                cs.outlineStyle = s;
                return true;
            }
            case "outline-color": {
                if (l.equals("invert")) {
                    outlineColorCurrent = true;
                    cs.outlineColor = 0;
                    return true;
                }
                long c = CssColor.parse(v, cs.color);
                if (c == CssColor.INVALID) return false;
                outlineColorCurrent = c == CssColor.CURRENT;
                cs.outlineColor = CssColor.argb(c);
                return true;
            }
            case "outline-offset": {
                CssLength x = len(v, false, true);
                if (x == null) return false;
                float off = x.resolve(0, cs.fontSize, vp.widthDp, vp.heightDp);
                if (Float.isNaN(off)) return false;
                cs.outlineOffset = off;
                return true;
            }
            case "width": case "height": {
                CssLength s = size(v);
                if (s == null) return false;
                if (prop.equals("width")) cs.width = s;
                else cs.height = s;
                return true;
            }
            case "min-width": case "min-height": {
                CssLength s = size(v);
                if (s == null) return false;
                if (prop.equals("min-width")) cs.minWidth = s;
                else cs.minHeight = s;
                return true;
            }
            case "max-width": case "max-height": {
                CssLength s = l.equals("none") ? CssLength.NONE_LENGTH : size(v);
                if (s == null || s.isAuto()) return false;
                if (prop.equals("max-width")) cs.maxWidth = s;
                else cs.maxHeight = s;
                return true;
            }
            case "margin-top": case "margin-right": case "margin-bottom": case "margin-left": {
                CssLength m = l.equals("auto") ? CssLength.AUTO_LENGTH : len(v, true, true);
                if (m == null) return false;
                if (prop.equals("margin-top")) cs.marginTop = m;
                else if (prop.equals("margin-right")) cs.marginRight = m;
                else if (prop.equals("margin-bottom")) cs.marginBottom = m;
                else cs.marginLeft = m;
                return true;
            }
            case "padding-top": case "padding-right": case "padding-bottom": case "padding-left": {
                CssLength p = len(v, true, false);
                if (p == null) return false;
                if (prop.equals("padding-top")) cs.paddingTop = p;
                else if (prop.equals("padding-right")) cs.paddingRight = p;
                else if (prop.equals("padding-bottom")) cs.paddingBottom = p;
                else cs.paddingLeft = p;
                return true;
            }
            case "top": case "right": case "bottom": case "left": {
                CssLength p = l.equals("auto") ? CssLength.AUTO_LENGTH : len(v, true, true);
                if (p == null) return false;
                if (prop.equals("top")) cs.top = p;
                else if (prop.equals("right")) cs.right = p;
                else if (prop.equals("bottom")) cs.bottom = p;
                else cs.left = p;
                return true;
            }
            case "z-index": {
                if (l.equals("auto")) {
                    cs.zIndexAuto = true;
                    cs.zIndex = 0;
                    return true;
                }
                double n = CssParse.number(l);
                if (Double.isNaN(n) || n != Math.floor(n)) return false;
                cs.zIndexAuto = false;
                cs.zIndex = (int) Math.max(Integer.MIN_VALUE, Math.min(Integer.MAX_VALUE, n));
                return true;
            }
            case "flex-direction":
                switch (l) {
                    case "row": cs.flexDirection = ComputedStyle.FD_ROW; return true;
                    case "row-reverse": cs.flexDirection = ComputedStyle.FD_ROW_REVERSE; return true;
                    case "column": cs.flexDirection = ComputedStyle.FD_COLUMN; return true;
                    case "column-reverse": cs.flexDirection = ComputedStyle.FD_COLUMN_REVERSE; return true;
                    default: return false;
                }
            case "flex-wrap":
                if (l.equals("nowrap")) cs.flexWrap = false;
                else if (l.equals("wrap") || l.equals("wrap-reverse")) cs.flexWrap = true;
                else return false;
                return true;
            case "justify-content": case "align-items": case "align-self": case "align-content": case "justify-items":
            case "justify-self": {
                int a = align(l, prop.equals("align-self") || prop.equals("justify-self"));
                if (a < 0) return false;
                switch (prop) {
                    case "justify-content": cs.justifyContent = a; break;
                    case "align-items": cs.alignItems = a; break;
                    case "align-self": cs.alignSelf = a; break;
                    case "align-content": cs.alignContent = a; break;
                    case "justify-items": cs.justifyItems = a; break;
                    default: cs.justifySelf = a; break;
                }
                return true;
            }
            case "flex-grow": case "flex-shrink": {
                double n = CssMathEvaluator.evaluateNumber(l);
                if (Double.isNaN(n) || n < 0) return false;
                if (prop.equals("flex-grow")) cs.flexGrow = (float) n;
                else cs.flexShrink = (float) n;
                return true;
            }
            case "flex-basis": {
                CssLength b;
                if (l.equals("content")) b = CssLength.CONTENT_LENGTH;
                else b = size(v);
                if (b == null) return false;
                cs.flexBasis = b;
                return true;
            }
            case "order": {
                double n = CssParse.number(l);
                if (Double.isNaN(n) || n != Math.floor(n)) return false;
                cs.order = (int) n;
                return true;
            }
            case "row-gap": case "column-gap": {
                CssLength g = l.equals("normal") ? null : len(v, true, false);
                if (g == null && !l.equals("normal")) return false;
                if (prop.equals("row-gap")) cs.rowGap = g;
                else cs.columnGap = g;
                return true;
            }
            case "grid-template-columns": case "grid-template-rows": {
                GridTemplate g = GridTemplate.parse(v, ctx);
                if (g == null) return false;
                if (prop.equals("grid-template-columns")) cs.gridTemplateColumns = g.isEmpty() ? null : g;
                else cs.gridTemplateRows = g.isEmpty() ? null : g;
                return true;
            }
            case "grid-template-areas": {
                if (l.equals("none")) {
                    cs.gridTemplateAreas = null;
                    return true;
                }
                GridAreas ga = GridAreas.parse(v);
                if (ga == null) return false;
                cs.gridTemplateAreas = ga;
                return true;
            }
            case "grid-auto-rows": {
                List<String> t = CssParse.splitSpaces(v);
                if (t.isEmpty()) return false;
                GridTemplate.Track tr = GridTemplate.track(t.get(0), ctx);
                if (tr == null) return false;
                cs.gridAutoRows = tr;
                return true;
            }
            case "grid-auto-flow": {
                List<String> t = CssParse.splitSpaces(l);
                if (t.isEmpty() || t.size() > 2) return false;
                boolean hasRow = false, hasCol = false, hasDense = false;
                for (String w : t) {
                    if (w.equals("row") && !hasRow && !hasCol) hasRow = true;
                    else if (w.equals("column") && !hasRow && !hasCol) hasCol = true;
                    else if (w.equals("dense") && !hasDense) hasDense = true;
                    else return false;
                }
                cs.gridAutoFlowColumn = hasCol;
                cs.gridAutoFlowDense = hasDense;
                return true;
            }
            case "grid-column-start": case "grid-column-end": case "grid-row-start": case "grid-row-end": {
                boolean col = prop.startsWith("grid-column");
                boolean start = prop.endsWith("-start");
                int[] g = gridLine(v);
                if (g != null) {
                    if (col) {
                        if (start) { cs.gridColumnStart = g[0]; cs.gridColumnStartIdent = null; }
                        else { cs.gridColumnEnd = g[0]; cs.gridColumnEndIdent = null; }
                        if (g[1] > 0) cs.gridColumnSpan = g[1];
                    } else {
                        if (start) { cs.gridRowStart = g[0]; cs.gridRowStartIdent = null; }
                        else { cs.gridRowEnd = g[0]; cs.gridRowEndIdent = null; }
                        if (g[1] > 0) cs.gridRowSpan = g[1];
                    }
                    return true;
                }
                if (GridAreas.isCustomIdent(v)) {
                    String ident = v.trim();
                    if (col) {
                        if (start) { cs.gridColumnStart = 0; cs.gridColumnStartIdent = ident; }
                        else { cs.gridColumnEnd = 0; cs.gridColumnEndIdent = ident; }
                    } else {
                        if (start) { cs.gridRowStart = 0; cs.gridRowStartIdent = ident; }
                        else { cs.gridRowEnd = 0; cs.gridRowEndIdent = ident; }
                    }
                    return true;
                }
                return false;
            }
            case "overflow-x": case "overflow-y": {
                int o = overflow(l);
                if (o < 0) return false;
                if (prop.equals("overflow-x")) cs.overflowX = o;
                else cs.overflowY = o;
                return true;
            }
            case "visibility":
                if (l.equals("visible")) cs.visible = true;
                else if (l.equals("hidden") || l.equals("collapse")) cs.visible = false;
                else return false;
                return true;
            case "opacity": {
                double n = l.endsWith("%") ? CssParse.number(l.substring(0, l.length() - 1)) / 100.0 : CssMathEvaluator.evaluateNumber(l);
                if (!Double.isFinite(n)) return false;
                cs.opacity = (float) Math.max(0, Math.min(1, n));
                return true;
            }
            case "pointer-events":
                cs.pointerEventsNone = l.equals("none");
                return true;
            case "background-color": {
                long c = CssColor.parse(v, cs.color);
                if (c == CssColor.INVALID) return false;
                cs.backgroundColor = c == CssColor.CURRENT ? cs.color : CssColor.argb(c);
                return true;
            }
            case "background-image": {
                if (l.equals("none")) {
                    cs.backgroundImage = null;
                    return true;
                }
                CssGradient g = null;
                for (String layer : CssParse.splitTopLevel(v, ',')) {
                    String fn = CssParse.functionName(CssParse.lower(layer));
                    if (fn == null) {
                        if (CssParse.lower(layer).equals("none")) continue;
                        return false;
                    }
                    if (fn.equals("url") || fn.equals("image-set")) continue; // images are not supported natively
                    CssGradient x = CssGradient.parse(layer, ctx);
                    if (x == null) return false;
                    if (g == null) g = x;
                }
                cs.backgroundImage = g;
                return true;
            }
            case "box-shadow": {
                List<CssShadow> s = CssShadow.parseList(v, ctx);
                if (s == null) return false;
                cs.boxShadow = s;
                return true;
            }
            case "color": {
                long c = CssColor.parse(v, cs.color);
                if (c == CssColor.INVALID) return false;
                cs.color = c == CssColor.CURRENT ? (parent != null ? parent.color : 0xff000000) : CssColor.argb(c);
                return true;
            }
            case "font-size": {
                float pfs = parent != null ? parent.fontSize : 16f;
                float rem = (parent == null || cs.tagKind == TagKind.DOCUMENT) ? OracleCssParse.REM_DP : parent.rootFontSize;
                float fs;
                switch (l) {
                    case "xx-small": fs = 9; break;
                    case "x-small": fs = 10; break;
                    case "small": fs = 13; break;
                    case "medium": fs = 16; break;
                    case "large": fs = 18; break;
                    case "x-large": fs = 24; break;
                    case "xx-large": fs = 32; break;
                    case "xxx-large": fs = 48; break;
                    case "smaller": fs = pfs / 1.2f; break;
                    case "larger": fs = pfs * 1.2f; break;
                    default: {
                        CssLength x = OracleCssParse.length(v, new OracleCssParse.UnitContext(pfs, rem, vp.widthDp, vp.heightDp), true, false);
                        if (x == null) return false;
                        fs = x.resolve(pfs, pfs, vp.widthDp, vp.heightDp);
                        if (Float.isNaN(fs)) return false;
                    }
                }
                cs.fontSize = Math.max(0, fs);
                return true;
            }
            case "font-weight": {
                int w = fontWeight(l, parent != null ? parent.fontWeight : 400);
                if (w < 0) return false;
                cs.fontWeight = w;
                return true;
            }
            case "font-style":
                if (l.equals("normal")) cs.italic = false;
                else if (l.equals("italic") || l.startsWith("oblique")) cs.italic = true;
                else return false;
                return true;
            case "font-family": {
                StringBuilder b = new StringBuilder();
                for (String f : CssParse.splitTopLevel(v, ',')) {
                    String n = f.trim();
                    if (n.length() >= 2 && (n.charAt(0) == '"' || n.charAt(0) == '\'')) n = n.substring(1, n.length() - 1);
                    if (n.isEmpty()) return false;
                    b.append(b.length() > 0 ? "," : "").append(CssParse.lower(n));
                }
                cs.fontFamily = b.toString();
                return true;
            }
            case "line-height": {
                if (l.equals("normal")) {
                    cs.lineHeightKind = ComputedStyle.LH_NORMAL;
                    cs.lineHeight = 0;
                    return true;
                }
                double n = CssMathEvaluator.evaluateNumber(l);
                if (!Double.isNaN(n)) {
                    if (n < 0) return false;
                    cs.lineHeightKind = ComputedStyle.LH_NUMBER;
                    cs.lineHeight = (float) n;
                    return true;
                }
                CssLength x = len(v, true, false);
                if (x == null) return false;
                float px = x.resolve(cs.fontSize, cs.fontSize, vp.widthDp, vp.heightDp);
                if (!Float.isFinite(px)) return false;
                cs.lineHeightKind = ComputedStyle.LH_PX;
                cs.lineHeight = px;
                return true;
            }
            case "letter-spacing": {
                if (l.equals("normal")) {
                    cs.letterSpacing = 0;
                    return true;
                }
                CssLength x = len(v, false, true);
                if (x == null) return false;
                cs.letterSpacing = x.resolve(0, cs.fontSize, vp.widthDp, vp.heightDp);
                return true;
            }
            case "word-spacing": {
                if (l.equals("normal")) {
                    cs.wordSpacing = 0;
                    return true;
                }
                CssLength x = len(v, false, true);
                if (x == null) return false;
                cs.wordSpacing = x.resolve(0, cs.fontSize, vp.widthDp, vp.heightDp);
                return !Float.isNaN(cs.wordSpacing);
            }
            case "text-align":
                switch (l) {
                    case "start": case "match-parent": cs.textAlign = ComputedStyle.TA_START; return true;
                    case "left": case "-webkit-left": cs.textAlign = ComputedStyle.TA_LEFT; return true;
                    case "center": case "-webkit-center": cs.textAlign = ComputedStyle.TA_CENTER; return true;
                    case "right": case "-webkit-right": cs.textAlign = ComputedStyle.TA_RIGHT; return true;
                    case "end": cs.textAlign = ComputedStyle.TA_END; return true;
                    case "justify": cs.textAlign = ComputedStyle.TA_JUSTIFY; return true;
                    default: return false;
                }
            case "text-transform":
                switch (l) {
                    case "none": cs.textTransform = ComputedStyle.TT_NONE; return true;
                    case "uppercase": cs.textTransform = ComputedStyle.TT_UPPERCASE; return true;
                    case "lowercase": cs.textTransform = ComputedStyle.TT_LOWERCASE; return true;
                    case "capitalize": cs.textTransform = ComputedStyle.TT_CAPITALIZE; return true;
                    default: return false;
                }
            case "text-decoration-line": {
                if (l.equals("none")) {
                    cs.textDecoration = 0;
                    return true;
                }
                int bits = 0;
                for (String t : CssParse.splitSpaces(l)) {
                    if (t.equals("underline")) bits |= ComputedStyle.TD_UNDERLINE;
                    else if (t.equals("line-through")) bits |= ComputedStyle.TD_LINE_THROUGH;
                    else if (t.equals("overline")) bits |= ComputedStyle.TD_OVERLINE;
                    else return false;
                }
                cs.textDecoration = bits;
                return true;
            }
            case "white-space":
                switch (l) {
                    case "normal": cs.whiteSpace = ComputedStyle.WS_NORMAL; return true;
                    case "nowrap": cs.whiteSpace = ComputedStyle.WS_NOWRAP; return true;
                    case "pre": cs.whiteSpace = ComputedStyle.WS_PRE; return true;
                    case "pre-wrap": case "break-spaces": cs.whiteSpace = ComputedStyle.WS_PRE_WRAP; return true;
                    case "pre-line": cs.whiteSpace = ComputedStyle.WS_PRE_LINE; return true;
                    default: return false;
                }
            case "overflow-wrap":
                switch (l) {
                    case "normal": cs.overflowWrap = ComputedStyle.OW_NORMAL; return true;
                    case "break-word": cs.overflowWrap = ComputedStyle.OW_BREAK_WORD; return true;
                    case "anywhere": cs.overflowWrap = ComputedStyle.OW_ANYWHERE; return true;
                    default: return false;
                }
            case "word-break":
                switch (l) {
                    case "normal": cs.wordBreak = ComputedStyle.WB_NORMAL; return true;
                    case "break-all": cs.wordBreak = ComputedStyle.WB_BREAK_ALL; return true;
                    case "keep-all": cs.wordBreak = ComputedStyle.WB_KEEP_ALL; return true;
                    case "break-word": cs.wordBreak = ComputedStyle.WB_BREAK_WORD; return true;
                    default: return false;
                }
            case "text-indent": {
                CssLength x = len(v, true, true);
                if (x == null) return false;
                cs.textIndent = x;
                return true;
            }
            case "text-overflow":
                if (l.equals("ellipsis")) cs.textOverflowEllipsis = true;
                else if (l.equals("clip")) cs.textOverflowEllipsis = false;
                else return false;
                return true;
            case "-webkit-line-clamp": {
                if (l.equals("none")) {
                    cs.lineClamp = 0;
                    return true;
                }
                double n = CssParse.number(l);
                if (Double.isNaN(n) || n < 1 || n != Math.floor(n)) return false;
                cs.lineClamp = (int) n;
                return true;
            }
            case "content": {
                if (l.equals("normal") || l.equals("none")) {
                    cs.content = null;
                    return true;
                }
                String parsed = parseContentString(v);
                if (parsed == null) return false;
                cs.content = parsed;
                return true;
            }
            case "transform": {
                CssTransform tr = CssTransform.parse(v, ctx);
                if (tr == null) return false;
                cs.transformList = tr;
                return true;
            }
            case "translate": case "rotate": case "scale": {
                CssTransform tr = CssTransform.parseIndividual(prop, v, ctx);
                if (tr == null) return false;
                if (prop.equals("translate")) cs.individualTranslate = tr;
                else if (prop.equals("rotate")) cs.individualRotate = tr;
                else cs.individualScale = tr;
                return true;
            }
            case "transform-origin": {
                CssLength[] o = transformOrigin(l);
                if (o == null) return false;
                cs.transformOriginX = o[0];
                cs.transformOriginY = o[1];
                return true;
            }
            case "transition-property": {
                List<String> ps = new ArrayList<String>();
                for (String x : CssParse.splitTopLevel(l, ',')) {
                    if (x.isEmpty() || !CssAnimation.isIdent(x)) return false;
                    ps.add(x);
                }
                if (ps.isEmpty()) return false;
                trProps = ps;
                return true;
            }
            case "transition-duration": case "animation-duration": {
                List<Float> ts = parseTimeList(v, false);
                if (ts == null) return false;
                if (prop.startsWith("transition")) trDurs = ts;
                else anDurs = ts;
                return true;
            }
            case "transition-delay": case "animation-delay": {
                List<Float> ts = parseTimeList(v, true);
                if (ts == null) return false;
                if (prop.startsWith("transition")) trDelays = ts;
                else anDelays = ts;
                return true;
            }
            case "transition-timing-function": case "animation-timing-function": {
                List<CssAnimation.Easing> es = new ArrayList<CssAnimation.Easing>();
                for (String x : CssParse.splitTopLevel(v, ',')) {
                    CssAnimation.Easing e = CssAnimation.parseEasing(x);
                    if (e == null) return false;
                    es.add(e);
                }
                if (es.isEmpty()) return false;
                if (prop.startsWith("transition")) trEasings = es;
                else anEasings = es;
                return true;
            }
            case "animation-name": {
                List<String> ns = new ArrayList<String>();
                for (String x : CssParse.splitTopLevel(v, ',')) {
                    String n = x.trim();
                    if (n.length() >= 2 && (n.charAt(0) == '"' || n.charAt(0) == '\'') && n.charAt(n.length() - 1) == n.charAt(0))
                        n = n.substring(1, n.length() - 1);
                    if (n.isEmpty() || !CssAnimation.isIdent(n)) return false;
                    ns.add(n);
                }
                if (ns.isEmpty()) return false;
                anNames = ns;
                return true;
            }
            case "animation-iteration-count": {
                List<Float> its = new ArrayList<Float>();
                for (String x : CssParse.splitTopLevel(v, ',')) {
                    float it = CssAnimation.parseIterations(x);
                    if (Float.isNaN(it)) return false;
                    its.add(it);
                }
                if (its.isEmpty()) return false;
                anIters = its;
                return true;
            }
            case "animation-direction": {
                List<Integer> ds = new ArrayList<Integer>();
                for (String x : CssParse.splitTopLevel(v, ',')) {
                    int d = CssAnimation.parseDirection(x);
                    if (d < 0) return false;
                    ds.add(d);
                }
                if (ds.isEmpty()) return false;
                anDirs = ds;
                return true;
            }
            case "animation-fill-mode": {
                List<Integer> fs = new ArrayList<Integer>();
                for (String x : CssParse.splitTopLevel(v, ',')) {
                    int f = CssAnimation.parseFillMode(x);
                    if (f < 0) return false;
                    fs.add(f);
                }
                if (fs.isEmpty()) return false;
                anFills = fs;
                return true;
            }
            default:
                break;
        }
        if ((side = borderSide(prop, "-width")) >= 0) {
            float w = borderWidth(v);
            if (Float.isNaN(w)) return false;
            if (side == 0) cs.borderTop = w;
            else if (side == 1) cs.borderRight = w;
            else if (side == 2) cs.borderBottom = w;
            else cs.borderLeft = w;
            return true;
        }
        if ((side = borderSide(prop, "-style")) >= 0) {
            int s = borderStyle(l);
            if (s < 0) return false;
            if (side == 0) cs.borderTopStyle = s;
            else if (side == 1) cs.borderRightStyle = s;
            else if (side == 2) cs.borderBottomStyle = s;
            else cs.borderLeftStyle = s;
            return true;
        }
        if ((side = borderSide(prop, "-color")) >= 0) {
            long c = CssColor.parse(v, cs.color);
            if (c == CssColor.INVALID) return false;
            borderColorCurrent[side] = c == CssColor.CURRENT;
            int argb = CssColor.argb(c);
            if (side == 0) cs.borderTopColor = argb;
            else if (side == 1) cs.borderRightColor = argb;
            else if (side == 2) cs.borderBottomColor = argb;
            else cs.borderLeftColor = argb;
            return true;
        }
        if (prop.endsWith("-radius")) {
            int corner = -1;
            for (int i = 0; i < 4; i++) if (prop.equals("border-" + CssProperties.CORNERS[i] + "-radius")) corner = i;
            if (corner < 0) return false;
            List<String> t = CssParse.splitSpaces(v);
            if (t.isEmpty() || t.size() > 2) return false;
            CssLength h = len(t.get(0), true, false), vv = t.size() > 1 ? len(t.get(1), true, false) : h;
            if (h == null || vv == null) return false;
            cs.radii[2 * corner] = h;
            cs.radii[2 * corner + 1] = vv;
            return true;
        }
        return false;
    }

    /** CSS Transforms 1 §8 {@code transform-origin}: 1-3 values (keywords / length-percentages; z ignored). */
    private CssLength[] transformOrigin(String l) {
        List<String> t = CssParse.splitSpaces(l);
        if (t.isEmpty() || t.size() > 3) return null;
        CssLength x = null, y = null;
        List<String> xy = t.size() == 3 ? t.subList(0, 2) : t;
        if (t.size() == 3 && len(t.get(2), false, true) == null) return null;
        if (xy.size() == 1) {
            String a = xy.get(0);
            if (a.equals("top") || a.equals("bottom")) { x = CssLength.percent(50); y = originKw(a, false); }
            else { x = originKw(a, true); y = CssLength.percent(50); }
        } else {
            String a = xy.get(0), b = xy.get(1);
            if (a.equals("top") || a.equals("bottom") || b.equals("left") || b.equals("right")) { String s = a; a = b; b = s; }
            x = originKw(a, true);
            y = originKw(b, false);
        }
        return x == null || y == null ? null : new CssLength[] {x, y};
    }

    private CssLength originKw(String a, boolean horizontal) {
        if (a.equals("center")) return CssLength.percent(50);
        if (horizontal && a.equals("left") || !horizontal && a.equals("top")) return CssLength.percent(0);
        if (horizontal && a.equals("right") || !horizontal && a.equals("bottom")) return CssLength.percent(100);
        if (a.equals("left") || a.equals("right") || a.equals("top") || a.equals("bottom")) return null;
        return len(a, true, true);
    }

    private static List<Float> parseTimeList(String raw, boolean allowNegative) {
        List<Float> out = new ArrayList<Float>();
        for (String x : CssParse.splitTopLevel(raw, ',')) {
            float ms = CssAnimation.parseTimeMs(x, allowNegative);
            if (Float.isNaN(ms)) return null;
            out.add(ms);
        }
        return out.isEmpty() ? null : out;
    }

    /** Parses CSS {@code content} string concatenation ({@code ""} or {@code "foo" "bar"}); null if invalid. */
    private static String parseContentString(String raw) {
        StringBuilder out = new StringBuilder();
        int i = 0, n = raw.length();
        boolean any = false;
        while (i < n) {
            while (i < n && Character.isWhitespace(raw.charAt(i))) i++;
            if (i >= n) break;
            char q = raw.charAt(i);
            if (q != '"' && q != '\'') return null;
            any = true;
            i++;
            while (i < n && raw.charAt(i) != q) {
                char c = raw.charAt(i++);
                if (c == '\\' && i < n) {
                    char esc = raw.charAt(i++);
                    int hex = Character.digit(esc, 16);
                    if (hex >= 0) {
                        int code = hex, digits = 1;
                        while (i < n && digits < 6) {
                            int d = Character.digit(raw.charAt(i), 16);
                            if (d < 0) break;
                            code = (code << 4) | d;
                            i++;
                            digits++;
                        }
                        if (i < n && Character.isWhitespace(raw.charAt(i))) i++;
                        out.appendCodePoint(code);
                    } else {
                        out.append(esc);
                    }
                } else {
                    out.append(c);
                }
            }
            if (i >= n || raw.charAt(i) != q) return null;
            i++;
        }
        return any ? out.toString() : null;
    }

    private boolean applyAspectRatio(String l) {
        List<String> t = CssParse.splitSpaces(l);
        if (t.isEmpty()) return false;
        List<String> rem = new ArrayList<String>(t.size());
        int autos = 0;
        for (String w : t) {
            if (w.equals("auto")) autos++;
            else rem.add(w);
        }
        if (autos > 1) return false;
        if (rem.isEmpty()) {
            cs.aspectRatio = Float.NaN;
            return true;
        }
        if (rem.size() == 1) {
            double r = CssParse.number(rem.get(0));
            if (Double.isNaN(r) || r <= 0) return false;
            cs.aspectRatio = (float) r;
            return true;
        }
        if (rem.size() == 3 && rem.get(1).equals("/")) {
            double w = CssParse.number(rem.get(0)), h = CssParse.number(rem.get(2));
            if (Double.isNaN(w) || Double.isNaN(h) || w <= 0 || h <= 0) return false;
            cs.aspectRatio = (float) (w / h);
            return true;
        }
        return false;
    }

    private boolean isUaOnly(String prop) {
        CssCascadeResolver.Declared d = declared.get(prop);
        return d != null && !d.author;
    }

    /* ------------------------------------------------------------------ finish */

    private void finish() {
        composeTransform();
        if (!colorDeclared && parent == null) cs.color = cs.color == 0 ? 0xff000000 : cs.color;
        if (cs.appearance == ComputedStyle.APPEARANCE_NONE
                && (cs.tagKind == TagKind.BUTTON || cs.tagKind == TagKind.INPUT || cs.tagKind == TagKind.TEXTAREA)) {
            cs.authorPaint = true;
            if (isUaOnly("padding-top")) cs.paddingTop = CssLength.ZERO;
            if (isUaOnly("padding-right")) cs.paddingRight = CssLength.ZERO;
            if (isUaOnly("padding-bottom")) cs.paddingBottom = CssLength.ZERO;
            if (isUaOnly("padding-left")) cs.paddingLeft = CssLength.ZERO;
            if (isUaOnly("border-top-width")) cs.borderTop = 0;
            if (isUaOnly("border-right-width")) cs.borderRight = 0;
            if (isUaOnly("border-bottom-width")) cs.borderBottom = 0;
            if (isUaOnly("border-left-width")) cs.borderLeft = 0;
            if (isUaOnly("min-width")) cs.minWidth = CssLength.AUTO_LENGTH;
            if (isUaOnly("min-height")) cs.minHeight = CssLength.AUTO_LENGTH;
        }
        int[] cols = {cs.borderTopColor, cs.borderRightColor, cs.borderBottomColor, cs.borderLeftColor};
        for (int i = 0; i < 4; i++) if (borderColorCurrent[i]) cols[i] = cs.color;
        cs.borderTopColor = cols[0];
        cs.borderRightColor = cols[1];
        cs.borderBottomColor = cols[2];
        cs.borderLeftColor = cols[3];
        if (cs.borderTopStyle == ComputedStyle.BS_NONE) cs.borderTop = 0;
        if (cs.borderRightStyle == ComputedStyle.BS_NONE) cs.borderRight = 0;
        if (cs.borderBottomStyle == ComputedStyle.BS_NONE) cs.borderBottom = 0;
        if (cs.borderLeftStyle == ComputedStyle.BS_NONE) cs.borderLeft = 0;
        if (outlineColorCurrent) cs.outlineColor = cs.color;
        if (cs.outlineStyle == ComputedStyle.BS_NONE) cs.outlineWidth = 0;
        if (cs.backgroundImage != null) cs.backgroundImage = cs.backgroundImage.withCurrentColor(cs.color);
        if (!cs.boxShadow.isEmpty()) {
            List<CssShadow> s = new ArrayList<CssShadow>(cs.boxShadow.size());
            for (CssShadow x : cs.boxShadow) s.add(x.color == CssColor.CURRENT ? x.withColor(cs.color & 0xffffffffL) : x);
            cs.boxShadow = s;
        }
        if (cs.tagKind == TagKind.DOCUMENT && cs.display == ComputedStyle.D_CONTENTS) {
            cs.display = ComputedStyle.D_BLOCK;
        }
        boolean parentFlexOrGrid = parent != null
                && (parent.isFlex() || parent.isGrid() || (parent.isContents() && parent.flexOrGridContext));
        if (cs.tagKind == TagKind.DOCUMENT || cs.isOutOfFlow() || parentFlexOrGrid) {
            if (cs.display == ComputedStyle.D_INLINE || cs.display == ComputedStyle.D_INLINE_BLOCK) cs.display = ComputedStyle.D_BLOCK;
            else if (cs.display == ComputedStyle.D_INLINE_FLEX) cs.display = ComputedStyle.D_FLEX;
            else if (cs.display == ComputedStyle.D_INLINE_GRID) cs.display = ComputedStyle.D_GRID;
        }
        cs.flexOrGridContext = cs.isFlex() || cs.isGrid() || (cs.isContents() && parentFlexOrGrid);
        if ((cs.gridColumnStart != 0 || cs.gridColumnStartIdent != null)
                && (cs.gridColumnEnd != 0 || cs.gridColumnEndIdent != null)) cs.gridColumnSpan = 0; // span from explicit lines
        if ((cs.gridRowStart != 0 || cs.gridRowStartIdent != null)
                && (cs.gridRowEnd != 0 || cs.gridRowEndIdent != null)) cs.gridRowSpan = 0;
        int inheritedDeco = parent != null && !cs.isOutOfFlow() ? parent.decorationsInEffect : 0;
        cs.decorationsInEffect = cs.textDecoration | inheritedDeco;
        cs.transitions = CssAnimation.buildTransitions(trProps, trDurs, trEasings, trDelays);
        cs.animations = CssAnimation.buildAnimations(anNames, anDurs, anEasings, anDelays, anIters, anDirs, anFills);
    }
}
