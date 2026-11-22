package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;
import dev.lakeport.runtime.css.CssLength;
import dev.lakeport.runtime.css.GridAreas;
import dev.lakeport.runtime.css.GridTemplate;
import dev.lakeport.runtime.css.TagKind;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * Pure, deterministic Lynx-style CSS layout over {@link LayoutNode} (dp == CSS px):
 * <ul>
 * <li><b>block</b> flow (block-level children stacked, adjacent sibling margins collapsed, auto horizontal margins
 *     centring) with <b>inline runs</b> (consecutive inline-level children flow in wrapping lines aligned by
 *     {@code text-align});</li>
 * <li><b>flex</b> (CSS Flexbox 1 §9: flex base / hypothetical sizes, automatic minimum size, line breaking,
 *     the iterative freeze loop of §9.7, align-content / stretch, auto margins, justify-content, reverse
 *     directions, {@code order}, gaps, {@code aspect-ratio});</li>
 * <li><b>grid</b> (track list with fixed / % / fr / auto / min|max-content / minmax / fit-content / repeat incl.
 *     auto-fill, row/column + sparse/dense auto-placement with spans and positive/negative explicit lines,
 *     intrinsic contributions, maximize, "find the size of an fr", justify/align-content, justify/align-items/self,
 *     {@code aspect-ratio});</li>
 * <li><b>positioned</b> boxes: {@code relative} offsets, {@code absolute} against the nearest positioned ancestor's
 *     padding box, {@code fixed} against the viewport on an overlay layer, insets, z-index paint order;</li>
 * <li><b>scroll</b> containers ({@code overflow-x/y: auto|scroll}) with content extents; the document element is
 *     the vertically scrolling viewport.</li>
 * </ul>
 * No android.* dependency: text goes through {@link TextMeasurer}.
 */
public final class FlexGridLayoutEngine {
    private final TextMeasurer tm;
    private float vw, vh;
    private int order;
    /** {@code position: fixed} nodes in paint order (the overlay layer). */
    public final List<LayoutNode> fixedLayer = new ArrayList<LayoutNode>();
    public int layoutCalls, cacheHits;

    public FlexGridLayoutEngine(TextMeasurer tm) { this.tm = tm; }

    public TextMeasurer measurer() { return tm; }

    /* ================================================================== entry */

    /** Lays out the document element (the synthetic {@code :root}) for a viewport of {@code w x h} dp. */
    public void layout(LayoutNode doc, float w, float h) {
        vw = w;
        vh = h;
        order = 0;
        fixedLayer.clear();
        layoutCalls = cacheHits = 0;
        reset(doc);
        order = 0;
        sequence(doc);
        layoutAt(doc, w, h, w, h, true);
        doc.x = doc.y = 0;
        doc.hostParent = null;
        doc.scrollY = true;
        position(doc);
        sortHostChildren(doc);
        Collections.sort(fixedLayer, Z_ORDER);
    }

    /**
     * Order-modified document order (CSS Flexbox 1 §5.4 / Grid 1 §9): flex and grid items (including children
     * promoted through {@code display: contents}) are painted in {@code order} order (stable by tree order), which
     * is the tie-break of the z-order paint sort.
     */
    private void sequence(LayoutNode n) {
        if (n.paintSeq < 0) n.paintSeq = order++;
        if (n.style != null && (n.style.isFlex() || n.style.isGrid())) {
            for (LayoutNode item : byOrder(inFlow(n))) sequence(item);
        }
        for (LayoutNode c : n.children) {
            if (c.paintSeq < 0) sequence(c);
        }
    }

    private void reset(LayoutNode n) {
        n.resetPass();
        n.treeOrder = order++;
        for (LayoutNode c : n.children) reset(c);
    }

    /* ================================================================== box model helpers */

    static float nz(float v) { return Float.isNaN(v) ? 0 : v; }

    float r(CssLength l, float basis, float fontSize) {
        return l.isValue() ? nz(l.resolve(basis, fontSize, vw, vh)) : 0;
    }

    /** Padding {t, r, b, l}; percentages resolve against the containing block width (CSS Box 3). */
    float[] padding(LayoutNode n, float cbW) {
        ComputedStyle s = n.style;
        float fs = s.fontSize;
        return new float[] {Math.max(0, r(s.paddingTop, cbW, fs)), Math.max(0, r(s.paddingRight, cbW, fs)),
                Math.max(0, r(s.paddingBottom, cbW, fs)), Math.max(0, r(s.paddingLeft, cbW, fs))};
    }

    static float[] border(LayoutNode n) {
        ComputedStyle s = n.style;
        return new float[] {s.borderTop, s.borderRight, s.borderBottom, s.borderLeft};
    }

    /** Margins {t, r, b, l} with auto as 0; percentages resolve against containing block width (CSS Box 3). */
    float[] margins(LayoutNode n, float cbW) {
        ComputedStyle s = n.style;
        float fs = s.fontSize;
        return new float[] {r(s.marginTop, cbW, fs), r(s.marginRight, cbW, fs),
                r(s.marginBottom, cbW, fs), r(s.marginLeft, cbW, fs)};
    }

    float padBorderH(LayoutNode n, float cbW) {
        float[] p = padding(n, cbW);
        return p[1] + p[3] + n.style.borderLeft + n.style.borderRight;
    }

    float padBorderV(LayoutNode n, float cbW) {
        float[] p = padding(n, cbW);
        return p[0] + p[2] + n.style.borderTop + n.style.borderBottom;
    }

    /** Converts a width/height value to border-box per box-sizing. */
    float toBorderBox(LayoutNode n, float v, boolean horizontal, float cbW) {
        float pb = horizontal ? padBorderH(n, cbW) : padBorderV(n, cbW);
        return n.style.borderBox ? Math.max(v, pb) : v + pb;
    }

    float specWidth(LayoutNode n, float cbW) {
        CssLength l = n.style.width;
        if (!l.isValue()) return Float.NaN;
        float v = l.resolve(cbW, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? Float.NaN : toBorderBox(n, Math.max(0, v), true, cbW);
    }

    float specHeight(LayoutNode n, float cbW, float cbH) {
        CssLength l = n.style.height;
        if (!l.isValue()) return Float.NaN;
        float v = l.resolve(cbH, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? Float.NaN : toBorderBox(n, Math.max(0, v), false, cbW);
    }

    float minWidthOf(LayoutNode n, float cbW) {
        CssLength l = n.style.minWidth;
        if (l.kind == CssLength.MIN_CONTENT) return minContent(n);
        if (l.kind == CssLength.MAX_CONTENT) return maxContent(n);
        if (!l.isValue()) return 0;
        float v = l.resolve(cbW, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? 0 : toBorderBox(n, Math.max(0, v), true, cbW);
    }

    float maxWidthOf(LayoutNode n, float cbW) {
        CssLength l = n.style.maxWidth;
        if (l.kind == CssLength.MIN_CONTENT) return minContent(n);
        if (l.kind == CssLength.MAX_CONTENT) return maxContent(n);
        if (!l.isValue()) return Float.POSITIVE_INFINITY;
        float v = l.resolve(cbW, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? Float.POSITIVE_INFINITY : toBorderBox(n, Math.max(0, v), true, cbW);
    }

    float minHeightOf(LayoutNode n, float cbW, float cbH) {
        CssLength l = n.style.minHeight;
        if (!l.isValue()) return 0;
        float v = l.resolve(cbH, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? 0 : toBorderBox(n, Math.max(0, v), false, cbW);
    }

    float maxHeightOf(LayoutNode n, float cbW, float cbH) {
        CssLength l = n.style.maxHeight;
        if (!l.isValue()) return Float.POSITIVE_INFINITY;
        float v = l.resolve(cbH, n.style.fontSize, vw, vh);
        return Float.isNaN(v) ? Float.POSITIVE_INFINITY : toBorderBox(n, Math.max(0, v), false, cbW);
    }

    float clampW(LayoutNode n, float w, float cbW) {
        float mx = maxWidthOf(n, cbW), mn = minWidthOf(n, cbW);
        float v = Math.max(mn, Math.min(mx, w));
        return Math.max(v, padBorderH(n, cbW));
    }

    float clampH(LayoutNode n, float h, float cbW, float cbH) {
        float v = Math.max(minHeightOf(n, cbW, cbH), Math.min(maxHeightOf(n, cbW, cbH), h));
        return Math.max(v, padBorderV(n, cbW));
    }

    /** Computes border-box height from definite border-box width using {@code aspect-ratio}, respecting {@code box-sizing}. */
    float heightFromAspectRatio(LayoutNode n, float borderW, float cbW, float cbH) {
        ComputedStyle s = n.style;
        float ratio = s.aspectRatio;
        float rawBorderH;
        if (s.borderBox) {
            rawBorderH = borderW / ratio;
        } else {
            float contentW = Math.max(0, borderW - padBorderH(n, cbW));
            rawBorderH = contentW / ratio + padBorderV(n, cbW);
        }
        return clampH(n, rawBorderH, cbW, cbH);
    }

    /** Computes border-box width from definite border-box height using {@code aspect-ratio}, respecting {@code box-sizing}. */
    float widthFromAspectRatio(LayoutNode n, float borderH, float cbW) {
        ComputedStyle s = n.style;
        float ratio = s.aspectRatio;
        float rawBorderW;
        if (s.borderBox) {
            rawBorderW = borderH * ratio;
        } else {
            float contentH = Math.max(0, borderH - padBorderV(n, cbW));
            rawBorderW = contentH * ratio + padBorderH(n, cbW);
        }
        return clampW(n, rawBorderW, cbW);
    }

    /** Keyword widths (min-content / max-content / fit-content) or NaN. */
    float keywordWidth(LayoutNode n, float avail) {
        int k = n.style.width.kind;
        if (k == CssLength.MIN_CONTENT) return minContent(n);
        if (k == CssLength.MAX_CONTENT) return maxContent(n);
        if (k == CssLength.FIT_CONTENT) return fitContent(n, avail);
        return svgAutoWidth(n, Float.NaN);
    }

    /**
     * Border-box width of a replaced box ({@code lp-svg}, {@code lp-img}, {@code lp-native-view}) whose {@code width}
     * is auto: natural width, or (when height is definite and an intrinsic ratio exists) height x natural aspect ratio.
     * NaN for anything else (callers then use their normal auto rules).
     */
    float svgAutoWidth(LayoutNode n, float cbH) {
        if (!n.style.width.isAuto() || n.style.hasAspectRatio()) return Float.NaN;
        ComputedStyle s = n.style;
        float pbH = padBorderH(n, Float.NaN), pbV = padBorderV(n, Float.NaN);
        float ratio = n.naturalRatio();
        if (!Float.isNaN(ratio) && s.height.isValue()) {
            float hv = s.height.resolve(cbH, s.fontSize, vw, vh);
            if (!Float.isNaN(hv)) {
                float contentH = s.borderBox ? Math.max(0, hv - pbV) : Math.max(0, hv);
                float contentW = Float.isNaN(n.intrinsicRatio) && n.isSvg()
                        ? contentH * n.svgViewBox[2] / n.svgViewBox[3]
                        : contentH * ratio;
                return contentW + pbH;
            }
        }
        float nw = n.naturalWidth();
        return Float.isNaN(nw) ? Float.NaN : nw + pbH;
    }

    /** Border-box height of a replaced box with auto height for a border-box width (intrinsic ratio or natural height). */
    float svgAutoHeight(LayoutNode n, float borderW, float cbW) {
        float ratio = n.naturalRatio();
        if (!Float.isNaN(ratio)) {
            float contentW = Math.max(0, borderW - padBorderH(n, cbW));
            if (Float.isNaN(n.intrinsicRatio) && n.isSvg()) {
                return contentW * n.svgViewBox[3] / n.svgViewBox[2] + padBorderV(n, cbW);
            }
            return contentW / ratio + padBorderV(n, cbW);
        }
        float nh = n.naturalHeight();
        return Float.isNaN(nh) ? Float.NaN : nh + padBorderV(n, cbW);
    }

    float fitContent(LayoutNode n, float avail) {
        float mn = minContent(n), mx = maxContent(n);
        return Math.min(Math.max(mn, Float.isNaN(avail) ? mx : avail), mx);
    }

    static boolean isControl(LayoutNode n) { return n.kind == LayoutNode.BUTTON || n.kind == LayoutNode.INPUT; }

    static List<LayoutNode> inFlow(LayoutNode n) {
        List<LayoutNode> out = new ArrayList<LayoutNode>(n.children.size());
        collectInFlow(n, out);
        return out;
    }

    private static void collectInFlow(LayoutNode parent, List<LayoutNode> out) {
        for (LayoutNode c : parent.children) {
            if (!c.displayed()) continue;
            if (c.style.isContents()) {
                collectInFlow(c, out);
            } else if (!c.style.isOutOfFlow()) {
                out.add(c);
            }
        }
    }

    /** Nearest ancestor that generates a layout box (skipping {@code display: contents} wrappers). */
    static LayoutNode boxParent(LayoutNode c) {
        LayoutNode p = c.parent;
        while (p != null && p.style != null && p.style.isContents()) {
            p = p.parent;
        }
        return p;
    }

    static List<LayoutNode> byOrder(List<LayoutNode> items) {
        List<LayoutNode> s = new ArrayList<LayoutNode>(items);
        Collections.sort(s, new Comparator<LayoutNode>() {
            @Override
            public int compare(LayoutNode a, LayoutNode b) {
                if (a.style.order != b.style.order) return a.style.order < b.style.order ? -1 : 1;
                return Integer.compare(a.treeOrder, b.treeOrder);
            }
        });
        return s;
    }

    String displayText(LayoutNode n) { return TextTransform.apply(n.text, n.style); }

    boolean wraps(ComputedStyle s) { return s.whiteSpace != ComputedStyle.WS_NOWRAP && s.whiteSpace != ComputedStyle.WS_PRE; }

    /** Intrinsic content width of a form control (~ 20 characters at 0.5em, like size=20 / cols=20). */
    static float controlIntrinsic(LayoutNode n) { return 10f * n.style.fontSize; }

    /* ================================================================== intrinsic sizes (border box) */

    float minContent(LayoutNode n) {
        if (Float.isNaN(n.minContent)) n.minContent = intrinsic(n, false, true);
        return n.minContent;
    }

    /**
     * Content-based min-content size (border box) ignoring the box's own width/min/max: the "content size
     * suggestion" of the flex automatic minimum (CSS Flexbox 1 §4.5), so a fixed-width empty item still shrinks.
     */
    float minContentSize(LayoutNode n) {
        if (Float.isNaN(n.minContentSize)) n.minContentSize = intrinsic(n, false, false);
        return n.minContentSize;
    }

    float maxContent(LayoutNode n) {
        if (Float.isNaN(n.maxContent)) n.maxContent = intrinsic(n, true, true);
        return n.maxContent;
    }

    float outerIntrinsic(LayoutNode c, boolean max) {
        float[] m = margins(c, 0);
        return (max ? maxContent(c) : minContent(c)) + m[1] + m[3];
    }

    private float intrinsic(LayoutNode n, boolean max, boolean useOwnSize) {
        ComputedStyle s = n.style;
        float pb = padBorderH(n, Float.NaN);
        CssLength w = s.width;
        float content;
        if (useOwnSize && w.isAbsolute()) {
            content = toBorderBox(n, Math.max(0, w.resolve(0, s.fontSize, vw, vh)), true, 0) - pb;
        } else if (useOwnSize && w.isAuto() && s.hasAspectRatio() && s.height.isAbsolute()) {
            float bh = toBorderBox(n, Math.max(0, s.height.resolve(0, s.fontSize, vw, vh)), false, 0);
            content = widthFromAspectRatio(n, bh, 0) - pb;
        } else if (w.isAuto() && !s.hasAspectRatio() && !Float.isNaN(svgAutoWidth(n, Float.NaN))) {
            content = svgAutoWidth(n, Float.NaN) - pb;
        } else if (n.kind == LayoutNode.TEXT || n.kind == LayoutNode.BUTTON) {
            String t = displayText(n);
            content = t.isEmpty() ? 0 : max ? tm.measure(t, s, Float.POSITIVE_INFINITY, 0).width : tm.minContentWidth(t, s);
        } else if (n.kind == LayoutNode.INPUT) {
            content = controlIntrinsic(n);
        } else {
            List<LayoutNode> kids = inFlow(n);
            content = 0;
            if (s.isFlex()) {
                boolean row = s.isRow();
                float gap = s.columnGap != null && s.columnGap.isAbsolute() ? s.columnGap.resolve(0, s.fontSize, vw, vh) : 0;
                float sum = 0, best = 0;
                for (LayoutNode c : kids) {
                    float v = flexContribution(c, max);
                    sum += v;
                    best = Math.max(best, v);
                }
                if (row && !kids.isEmpty()) sum += gap * (kids.size() - 1);
                content = row ? (max || !s.flexWrap ? sum : best) : best;
            } else if (s.isGrid()) {
                content = gridIntrinsic(n, kids, max);
            } else {
                List<LayoutNode> inlineKids = new ArrayList<LayoutNode>();
                for (LayoutNode c : kids) {
                    if (c.style.isInlineLevel()) {
                        inlineKids.add(c);
                    } else {
                        if (!inlineKids.isEmpty()) {
                            content = Math.max(content, inlineRunIntrinsic(n, inlineKids, max));
                            inlineKids.clear();
                        }
                        content = Math.max(content, outerIntrinsic(c, max));
                    }
                }
                if (!inlineKids.isEmpty()) {
                    content = Math.max(content, inlineRunIntrinsic(n, inlineKids, max));
                }
            }
        }
        float bb = content + pb;
        if (!useOwnSize) return bb;
        float mn = s.minWidth.isAbsolute() ? toBorderBox(n, Math.max(0, s.minWidth.resolve(0, s.fontSize, vw, vh)), true, 0) : 0;
        float mx = s.maxWidth.isAbsolute() ? toBorderBox(n, Math.max(0, s.maxWidth.resolve(0, s.fontSize, vw, vh)), true, 0) : Float.POSITIVE_INFINITY;
        return Math.max(mn, Math.min(mx, bb));
    }

    private float inlineRunIntrinsic(LayoutNode n, List<LayoutNode> run, boolean max) {
        if (needsIfc(n, run)) {
            float cw = (max || !wraps(n.style)) ? Float.POSITIVE_INFINITY : 0f;
            float[] res = ifcLayout(n, run, 0f, 0f, cw, Float.NaN, false, max || !wraps(n.style));
            return res[0];
        }
        float acc = 0, best = 0;
        for (LayoutNode c : run) {
            float v = outerIntrinsic(c, max);
            acc += v;
            best = Math.max(best, v);
        }
        return (max || !wraps(n.style)) ? acc : best;
    }

    private float flexContribution(LayoutNode c, boolean max) {
        ComputedStyle s = c.style;
        float[] m = margins(c, 0);
        float v;
        LayoutNode bp = boxParent(c);
        if (s.flexBasis.isAbsolute() && bp != null && bp.style.isRow())
            v = toBorderBox(c, Math.max(0, s.flexBasis.resolve(0, s.fontSize, vw, vh)), true, 0);
        else v = max ? maxContent(c) : minContent(c);
        return v + m[1] + m[3];
    }

    /* ================================================================== core box layout */

    float layoutAt(LayoutNode n, float w, float forcedH, float cbW, float cbH, boolean perform) {
        if (!perform) {
            float c = n.cached(w, forcedH, cbW, cbH);
            if (!Float.isNaN(c)) {
                cacheHits++;
                return c;
            }
        }
        layoutCalls++;
        ComputedStyle s = n.style;
        float[] pad = padding(n, cbW), bd = border(n);
        float padH = pad[1] + pad[3], padV = pad[0] + pad[2], bH = bd[1] + bd[3], bV = bd[0] + bd[2];
        float h = forcedH;
        boolean forced = !Float.isNaN(h);
        if (!forced) {
            float sh = specHeight(n, cbW, cbH);
            if (!Float.isNaN(sh)) h = clampH(n, sh, cbW, cbH);
            else if (s.hasAspectRatio() && s.height.isAuto()) h = heightFromAspectRatio(n, w, cbW, cbH);
            else if (s.height.isAuto()) {
                float ah = svgAutoHeight(n, w, cbW);
                if (!Float.isNaN(ah)) h = clampH(n, ah, cbW, cbH);
            }
        }
        float errorH = 0;
        if (n.kind == LayoutNode.INPUT && n.errorText != null && !n.errorText.isEmpty()) errorH = errorHeight(n, w);
        float fieldH = Float.isNaN(h) ? Float.NaN : Math.max(0, h - errorH);
        float cw = Math.max(0, w - padH - bH);
        float ch = Float.isNaN(fieldH) ? Float.NaN : Math.max(0, fieldH - padV - bV);
        float ox = bd[3] + pad[3], oy = bd[0] + pad[0];
        float contentH;
        switch (n.kind) {
            case LayoutNode.TEXT: case LayoutNode.BUTTON: {
                String t = displayText(n);
                if (t.isEmpty()) contentH = n.kind == LayoutNode.BUTTON ? tm.lineHeight(s) : 0;
                else contentH = tm.measure(t, s, wraps(s) ? cw : Float.POSITIVE_INFINITY, s.lineClamp).height;
                break;
            }
            case LayoutNode.INPUT: {
                float lh = tm.lineHeight(s);
                if (n.multiline) {
                    float lines = Math.max(2, tm.measure(n.text.isEmpty() ? " " : n.text, s, cw, 0).lines);
                    contentH = lines * lh;
                } else contentH = lh;
                break;
            }
            default:
                if (s.isFlex()) {
                    float minCH = Math.max(0, minHeightOf(n, cbW, cbH) - padV - bV);
                    float maxCH = Math.max(0, maxHeightOf(n, cbW, cbH) - padV - bV);
                    contentH = flex(n, ox, oy, cw, ch, minCH, maxCH, perform);
                } else if (s.isGrid()) contentH = grid(n, ox, oy, cw, ch, perform);
                else contentH = block(n, ox, oy, cw, ch, perform);
        }
        float fh = Float.isNaN(fieldH) ? clampH(n, contentH + padV + bV, cbW, cbH) : fieldH;
        float total = fh + errorH;
        if (perform) {
            n.laidOut = true;
            n.width = w;
            n.height = total;
            n.errorHeight = errorH;
            n.padTop = oy;
            n.padLeft = ox;
            n.padRight = bd[1] + pad[1];
            n.padBottom = bd[2] + pad[2];
        } else {
            n.cache(w, forcedH, cbW, cbH, total);
        }
        return total;
    }

    float errorHeight(LayoutNode n, float w) {
        ComputedStyle s = n.style;
        float saved = s.fontSize;
        ComputedStyle e = errorStyle(s);
        float hgt = tm.measure(n.errorText, e, Math.max(1, w), 0).height + 4f;
        s.fontSize = saved;
        return hgt;
    }

    static ComputedStyle errorStyle(ComputedStyle s) {
        ComputedStyle e = new ComputedStyle();
        e.fontSize = s.fontSize * 0.8125f;
        e.fontWeight = 400;
        e.lineHeightKind = ComputedStyle.LH_NUMBER;
        e.lineHeight = 1.3f;
        e.fontFamily = s.fontFamily;
        return e;
    }

    /* ================================================================== block flow */

    static float collapse(float a, float b) {
        if (a >= 0 && b >= 0) return Math.max(a, b);
        if (a < 0 && b < 0) return Math.min(a, b);
        return a + b;
    }

    private boolean collapsesTopMarginBox(LayoutNode n) {
        if (n.kind != LayoutNode.BOX || n.parent == null || n.isReplaced()) return false;
        ComputedStyle s = n.style;
        if (s.tagKind == TagKind.DOCUMENT || s.display != ComputedStyle.D_BLOCK || s.isOutOfFlow() || s.flexOrGridContext) {
            return false;
        }
        if (s.overflowX != ComputedStyle.O_VISIBLE || s.overflowY != ComputedStyle.O_VISIBLE) return false;
        if (s.borderTop != 0f) return false;
        LayoutNode bp = boxParent(n);
        if (bp != null && (bp.style.isFlex() || bp.style.isGrid())) return false;
        return true;
    }

    private boolean collapsesTopMarginWithChildren(LayoutNode n, float cbW) {
        return collapsesTopMarginBox(n) && r(n.style.paddingTop, cbW, n.style.fontSize) <= 0f;
    }

    private float effectiveMarginTop(LayoutNode c, float cw, float ch) {
        float[] m = margins(c, cw);
        float mt = m[0];
        if (collapsesTopMarginWithChildren(c, cw)) {
            List<LayoutNode> kids = inFlow(c);
            if (!kids.isEmpty() && !kids.get(0).style.isInlineLevel()) {
                float w = blockChildWidth(c, cw, ch, m);
                float cCw = Math.max(0f, w - padBorderH(c, cw));
                float cCh = specHeight(c, cw, ch);
                if (!Float.isNaN(cCh)) cCh = Math.max(0f, clampH(c, cCh, cw, ch) - padBorderV(c, cw));
                return collapse(mt, effectiveMarginTop(kids.get(0), cCw, cCh));
            }
        }
        return mt;
    }

    float blockChildWidth(LayoutNode c, float cw, float ch, float[] m) {
        float spec = specWidth(c, cw);
        if (!Float.isNaN(spec)) return clampW(c, spec, cw);
        if (c.style.width.isAuto() && c.style.hasAspectRatio()) {
            float sh = specHeight(c, cw, ch);
            if (!Float.isNaN(sh)) return widthFromAspectRatio(c, clampH(c, sh, cw, ch), cw);
        }
        float avail = Math.max(0, cw - m[1] - m[3]);
        float kw = keywordWidth(c, avail);
        if (!Float.isNaN(kw)) return clampW(c, kw, cw);
        if (isControl(c)) return clampW(c, fitContent(c, avail), cw);
        return clampW(c, avail, cw);
    }

    private float block(LayoutNode n, float ox, float oy, float cw, float ch, boolean perform) {
        float y = 0, prevMB = 0;
        boolean any = false;
        boolean parentCollapsesTop = oy == 0f && collapsesTopMarginBox(n);
        List<LayoutNode> run = new ArrayList<LayoutNode>();
        for (LayoutNode c : inFlow(n)) {
            if (c.style.isInlineLevel()) {
                run.add(c);
                continue;
            }
            if (!run.isEmpty()) {
                y += prevMB;
                prevMB = 0;
                y += inlineRun(n, run, ox, oy + y, cw, ch, perform);
                run.clear();
                any = true;
            }
            float[] m = margins(c, cw);
            float w = blockChildWidth(c, cw, ch, m);
            float ml = m[3];
            boolean autoL = c.style.marginLeft.isAuto(), autoR = c.style.marginRight.isAuto();
            float free = cw - w - m[1] - m[3];
            if (free > 0 && (autoL || autoR)) ml = autoL && autoR ? m[3] + free / 2 : autoL ? m[3] + free : m[3];
            float effMT = effectiveMarginTop(c, cw, ch);
            if (any) {
                y += collapse(prevMB, effMT);
            } else if (!parentCollapsesTop) {
                y += effMT;
            }
            float h = layoutAt(c, w, Float.NaN, cw, ch, perform);
            if (perform) {
                c.x = ox + ml;
                c.y = oy + y;
            }
            y += h;
            prevMB = m[2];
            any = true;
        }
        if (!run.isEmpty()) {
            y += prevMB;
            prevMB = 0;
            y += inlineRun(n, run, ox, oy + y, cw, ch, perform);
        }
        return y + prevMB;
    }

    private boolean needsIfc(LayoutNode n, List<LayoutNode> run) {
        CssLength ti = n.style.textIndent;
        if (!ti.isAuto() && (ti.px != 0f || ti.pct != 0f || ti.expr != null)) {
            return true;
        }
        int textCount = 0;
        for (LayoutNode c : run) {
            if (c.kind == LayoutNode.TEXT) {
                textCount++;
                if (textCount > 1) return true;
            } else if (c.kind == LayoutNode.BOX && !c.isReplaced() && c.style.display == ComputedStyle.D_INLINE) {
                return true;
            }
        }
        return false;
    }

    private float inlineRun(LayoutNode n, List<LayoutNode> run, float ox, float oy, float cw, float ch, boolean perform) {
        if (needsIfc(n, run)) {
            return ifcLayout(n, run, ox, oy, cw, ch, perform, true)[1];
        }
        int ta = n.style.textAlign;
        float factor = ta == ComputedStyle.TA_CENTER ? 0.5f : (ta == ComputedStyle.TA_RIGHT || ta == ComputedStyle.TA_END) ? 1f : 0f;
        float strutLh = tm.lineHeight(n.style);
        float strutFs = n.style.fontSize;
        float strutBelow = Math.max(0f, Math.round(0.2f * strutFs) + (strutLh - strutFs) * 0.5f);
        float strutAbove = Math.max(0f, strutLh - strutBelow);

        float lineY = 0, lineX = 0, maxAbove = 0, maxBelow = 0;
        List<Object[]> line = new ArrayList<Object[]>();
        for (LayoutNode c : run) {
            float[] m = margins(c, cw);
            float avail = Math.max(0, cw - m[1] - m[3]);
            float spec = specWidth(c, cw);
            float w;
            if (!Float.isNaN(spec)) w = clampW(c, spec, cw);
            else if (c.style.width.isAuto() && c.style.hasAspectRatio() && !Float.isNaN(specHeight(c, cw, ch))) {
                w = widthFromAspectRatio(c, clampH(c, specHeight(c, cw, ch), cw, ch), cw);
            } else {
                float kw = keywordWidth(c, avail);
                w = clampW(c, Float.isNaN(kw) ? fitContent(c, avail) : kw, cw);
            }
            float h = layoutAt(c, w, Float.NaN, cw, ch, false);
            float ow = w + m[1] + m[3], oh = h + m[0] + m[2];
            boolean emptyAtomic = c.kind != LayoutNode.TEXT
                    && (c.text == null || c.text.isEmpty())
                    && inFlow(c).isEmpty();
            float itemBelow;
            float itemAbove;
            if (emptyAtomic) {
                itemBelow = (c.kind == LayoutNode.BUTTON && c.style.appearance != ComputedStyle.APPEARANCE_NONE)
                        ? Math.min(oh, 1f) : 0f;
                itemAbove = oh - itemBelow;
            } else {
                itemBelow = oh >= strutLh ? strutBelow : oh * 0.5f;
                itemAbove = oh - itemBelow;
            }
            if (!line.isEmpty() && lineX + ow > cw + 0.01f) {
                float lineH = Math.max(maxAbove + maxBelow, 0f);
                placeLine(line, ox, oy + lineY, cw, lineX, maxAbove, lineH, factor, ch, perform);
                lineY += lineH;
                lineX = 0;
                maxAbove = 0;
                maxBelow = 0;
                line.clear();
            }
            if (line.isEmpty() && emptyAtomic) {
                maxAbove = strutAbove;
                maxBelow = strutBelow;
            }
            line.add(new Object[] {c, lineX + m[3], w, h, m[0], oh, itemAbove, Boolean.valueOf(emptyAtomic)});
            lineX += ow;
            if (emptyAtomic) {
                maxAbove = Math.max(maxAbove, Math.max(strutAbove, itemAbove));
                maxBelow = Math.max(maxBelow, Math.max(strutBelow, itemBelow));
            } else {
                maxAbove = Math.max(maxAbove, itemAbove);
                maxBelow = Math.max(maxBelow, itemBelow);
            }
        }
        float finalLineH = line.isEmpty() ? 0f : Math.max(maxAbove + maxBelow, 0f);
        if (!line.isEmpty()) placeLine(line, ox, oy + lineY, cw, lineX, maxAbove, finalLineH, factor, ch, perform);
        return lineY + finalLineH;
    }

    private void placeLine(List<Object[]> line, float ox, float oy, float cw, float used, float maxAbove, float lineH,
            float factor, float ch, boolean perform) {
        if (!perform) return;
        float shift = Math.max(0, cw - used) * factor;
        for (Object[] it : line) {
            LayoutNode c = (LayoutNode) it[0];
            float x = (Float) it[1], w = (Float) it[2], mt = (Float) it[4], oh = (Float) it[5];
            float itemAbove = (Float) it[6];
            boolean emptyAtomic = ((Boolean) it[7]).booleanValue();
            layoutAt(c, w, Float.NaN, cw, ch, true);
            c.x = ox + shift + x;
            c.y = emptyAtomic ? (oy + (maxAbove - itemAbove) + mt) : (oy + (lineH - oh) / 2f + mt);
        }
    }

    /* ================================================================== inline formatting context */

    private static final class SpanBox {
        final LayoutNode node;
        final float ml, mr, bt, br, bb, bl, pt, pr, pb, pl;
        boolean hasFrag;
        float minX = Float.POSITIVE_INFINITY, minY = Float.POSITIVE_INFINITY;
        float maxX = Float.NEGATIVE_INFINITY, maxY = Float.NEGATIVE_INFINITY;
        float nRelX, nRelY;

        SpanBox(LayoutNode node, float[] m, float[] bd, float[] pad) {
            this.node = node;
            this.ml = m[3];
            this.mr = m[1];
            this.bt = bd[0];
            this.br = bd[1];
            this.bb = bd[2];
            this.bl = bd[3];
            this.pt = pad[0];
            this.pr = pad[1];
            this.pb = pad[2];
            this.pl = pad[3];
        }

        void addFragX(float x0, float x1) {
            hasFrag = true;
            if (x0 < minX) minX = x0;
            if (x1 > maxX) maxX = x1;
        }

        void addFragY(float y0, float y1) {
            hasFrag = true;
            if (y0 < minY) minY = y0;
            if (y1 > maxY) maxY = y1;
        }
    }

    private static final class TextLeafBounds {
        final LayoutNode node;
        boolean hasFrag;
        float minX = Float.POSITIVE_INFINITY, minY = Float.POSITIVE_INFINITY;
        float maxX = Float.NEGATIVE_INFINITY, maxY = Float.NEGATIVE_INFINITY;

        TextLeafBounds(LayoutNode node) { this.node = node; }

        void add(float x0, float y0, float x1, float y1) {
            hasFrag = true;
            if (x0 < minX) minX = x0;
            if (y0 < minY) minY = y0;
            if (x1 > maxX) maxX = x1;
            if (y1 > maxY) maxY = y1;
        }
    }

    private static final class IfcToken {
        static final int TOK_CHAR = 0;
        static final int TOK_SPACE = 1;
        static final int TOK_ATOMIC = 2;
        static final int TOK_NEWLINE = 3;
        static final int TOK_EMPTY_SPAN = 4;

        final int kind;
        final ComputedStyle style;
        final boolean wrapsHere;
        final boolean collapsibleSpace;
        final boolean breakAllChar;
        final boolean emergencyBreakable;
        final float glyphW;
        final List<SpanBox> activeSpans;
        final List<SpanBox> openSpans = new ArrayList<SpanBox>(2);
        final List<SpanBox> closeSpans = new ArrayList<SpanBox>(2);
        TextLeafBounds textLeaf;
        LayoutNode atomicNode;
        float atomicW, atomicH, atomicML, atomicMT, ascent, descent;

        IfcToken(int kind, ComputedStyle style, boolean wrapsHere, boolean collapsibleSpace,
                boolean breakAllChar, boolean emergencyBreakable, float glyphW, List<SpanBox> activeSpans) {
            this.kind = kind;
            this.style = style;
            this.wrapsHere = wrapsHere;
            this.collapsibleSpace = collapsibleSpace;
            this.breakAllChar = breakAllChar;
            this.emergencyBreakable = emergencyBreakable;
            this.glyphW = glyphW;
            this.activeSpans = activeSpans;
        }

        float openAdvance() {
            float s = 0f;
            for (SpanBox sb : openSpans) s += sb.ml + sb.bl + sb.pl;
            return s;
        }

        float closeAdvance() {
            float s = 0f;
            for (SpanBox sb : closeSpans) s += sb.pr + sb.br + sb.mr;
            return s;
        }

        float fullAdvance() { return openAdvance() + glyphW + closeAdvance(); }

        float trimmedSpaceAdvance() { return openAdvance() + closeAdvance(); }
    }

    private static final class IfcState {
        boolean prevWasSpace = true;
        boolean prevWasWord = false;
    }

    private void collectIfcItems(List<LayoutNode> nodes, List<SpanBox> spanStack, List<SpanBox> allSpans,
            List<TextLeafBounds> allLeaves, List<IfcToken> tokens, IfcState st,
            float cw, float ch, boolean allowBreakWord) {
        float basisCw = Float.isFinite(cw) ? cw : 0f;
        for (LayoutNode c : nodes) {
            if (!c.displayed() || c.style.isOutOfFlow()) continue;
            if (c.style.isContents()) {
                collectIfcItems(c.children, spanStack, allSpans, allLeaves, tokens, st, cw, ch, allowBreakWord);
                continue;
            }
            if (c.kind == LayoutNode.TEXT) {
                TextLeafBounds leaf = new TextLeafBounds(c);
                allLeaves.add(leaf);
                tokenizeText(c.text == null ? "" : c.text, c.style, leaf,
                        new ArrayList<SpanBox>(spanStack), tokens, st, allowBreakWord);
            } else if (c.kind == LayoutNode.BOX && !c.isReplaced() && c.style.display == ComputedStyle.D_INLINE) {
                float[] m = margins(c, basisCw);
                float[] bd = border(c);
                float[] pad = padding(c, basisCw);
                SpanBox sb = new SpanBox(c, m, bd, pad);
                allSpans.add(sb);
                int beforeIdx = tokens.size();
                spanStack.add(sb);
                collectIfcItems(c.children, spanStack, allSpans, allLeaves, tokens, st, cw, ch, allowBreakWord);
                spanStack.remove(spanStack.size() - 1);
                int afterIdx = tokens.size();
                if (afterIdx > beforeIdx) {
                    tokens.get(beforeIdx).openSpans.add(0, sb);
                    tokens.get(afterIdx - 1).closeSpans.add(sb);
                } else {
                    List<SpanBox> active = new ArrayList<SpanBox>(spanStack);
                    active.add(sb);
                    IfcToken emptyTok = new IfcToken(IfcToken.TOK_EMPTY_SPAN, c.style, wraps(c.style),
                            false, false, false, 0f, active);
                    emptyTok.openSpans.add(sb);
                    emptyTok.closeSpans.add(sb);
                    tokens.add(emptyTok);
                }
            } else {
                // Atomic inline-level box (inline-block, inline-flex, inline-grid, button, input, svg).
                float[] m = margins(c, basisCw);
                float w;
                if (!Float.isFinite(cw)) {
                    w = allowBreakWord ? maxContent(c) : minContent(c);
                } else {
                    float avail = Math.max(0f, cw - m[1] - m[3]);
                    float spec = specWidth(c, cw);
                    if (!Float.isNaN(spec)) w = clampW(c, spec, cw);
                    else if (c.style.width.isAuto() && c.style.hasAspectRatio() && !Float.isNaN(specHeight(c, cw, ch))) {
                        w = widthFromAspectRatio(c, clampH(c, specHeight(c, cw, ch), cw, ch), cw);
                    } else {
                        float kw = keywordWidth(c, avail);
                        w = clampW(c, Float.isNaN(kw) ? fitContent(c, avail) : kw, cw);
                    }
                }
                float h = layoutAt(c, w, Float.NaN, basisCw, ch, false);
                IfcToken tok = new IfcToken(IfcToken.TOK_ATOMIC, c.style, wraps(c.style),
                        false, false, false, w + m[1] + m[3], new ArrayList<SpanBox>(spanStack));
                tok.atomicNode = c;
                tok.atomicW = w;
                tok.atomicH = h;
                tok.atomicML = m[3];
                tok.atomicMT = m[0];
                tok.ascent = h + m[0] + m[2];
                tok.descent = 0f;
                tokens.add(tok);
                st.prevWasSpace = false;
                st.prevWasWord = false;
            }
        }
    }

    private void tokenizeText(String raw, ComputedStyle s, TextLeafBounds leaf, List<SpanBox> activeSpans,
            List<IfcToken> tokens, IfcState st, boolean allowBreakWord) {
        if (raw.isEmpty()) return;
        int ws = s.whiteSpace;
        boolean collapseWs = ws != ComputedStyle.WS_PRE && ws != ComputedStyle.WS_PRE_WRAP;
        boolean preserveNl = ws == ComputedStyle.WS_PRE || ws == ComputedStyle.WS_PRE_WRAP || ws == ComputedStyle.WS_PRE_LINE;
        boolean wrap = wraps(s);
        boolean breakAll = wrap && s.wordBreak == ComputedStyle.WB_BREAK_ALL;
        boolean emergency = wrap && (s.overflowWrap == ComputedStyle.OW_ANYWHERE
                || (allowBreakWord && (s.overflowWrap == ComputedStyle.OW_BREAK_WORD
                        || s.wordBreak == ComputedStyle.WB_BREAK_WORD)));
        int tt = s.textTransform;

        for (int i = 0; i < raw.length(); ) {
            int cp = raw.codePointAt(i);
            i += Character.charCount(cp);
            if (cp == '\r') continue;
            if (cp == '\n' && preserveNl) {
                IfcToken nl = new IfcToken(IfcToken.TOK_NEWLINE, s, wrap, false, false, false, 0f, activeSpans);
                nl.textLeaf = leaf;
                tokens.add(nl);
                st.prevWasSpace = collapseWs;
                st.prevWasWord = false;
                continue;
            }
            boolean isWs = cp == ' ' || cp == '\t' || cp == '\n';
            if (isWs) {
                st.prevWasWord = false;
                if (collapseWs) {
                    if (st.prevWasSpace) continue;
                    st.prevWasSpace = true;
                    float spW = tm.measureRun(" ", s);
                    IfcToken sp = new IfcToken(IfcToken.TOK_SPACE, s, wrap, true, false, false, spW, activeSpans);
                    sp.textLeaf = leaf;
                    tokens.add(sp);
                } else {
                    String sCh = cp == '\t' ? "    " : " ";
                    float spW = tm.measureRun(sCh, s);
                    IfcToken sp = new IfcToken(IfcToken.TOK_SPACE, s, wrap, false, false, false, spW, activeSpans);
                    sp.textLeaf = leaf;
                    tokens.add(sp);
                }
                continue;
            }
            st.prevWasSpace = false;
            boolean wordChar = Character.isLetterOrDigit(cp);
            int outCp = cp;
            if (tt == ComputedStyle.TT_UPPERCASE) {
                outCp = Character.toUpperCase(cp);
            } else if (tt == ComputedStyle.TT_LOWERCASE) {
                outCp = Character.toLowerCase(cp);
            } else if (tt == ComputedStyle.TT_CAPITALIZE && wordChar && !st.prevWasWord) {
                outCp = Character.toTitleCase(cp);
            }
            st.prevWasWord = wordChar;
            String chStr = new String(Character.toChars(outCp));
            float cw = tm.measureRun(chStr, s);
            IfcToken chTok = new IfcToken(IfcToken.TOK_CHAR, s, wrap, false, breakAll, emergency, cw, activeSpans);
            chTok.textLeaf = leaf;
            tokens.add(chTok);
        }
    }

    /** Returns {@code {maxLineWidth, totalHeight}} for an inline formatting context. */
    private float[] ifcLayout(LayoutNode n, List<LayoutNode> run, float ox, float oy, float cw, float ch,
            boolean perform, boolean allowBreakWord) {
        List<SpanBox> allSpans = new ArrayList<SpanBox>();
        List<TextLeafBounds> allLeaves = new ArrayList<TextLeafBounds>();
        List<IfcToken> tokens = new ArrayList<IfcToken>();
        IfcState st = new IfcState();
        collectIfcItems(run, new ArrayList<SpanBox>(), allSpans, allLeaves, tokens, st, cw, ch, allowBreakWord);
        if (tokens.isEmpty()) return new float[] {0f, 0f};

        float basisCw = Float.isFinite(cw) ? cw : 0f;
        float indentPx = n.style.textIndent.isAuto() ? 0f : r(n.style.textIndent, basisCw, n.style.fontSize);
        int ta = n.style.textAlign;
        int maxLines = n.style.lineClamp;

        float strutLh = tm.lineHeight(n.style);
        float strutAsc = tm.fontAscent(n.style);
        float strutDesc = tm.fontDescent(n.style);
        float strutHl = (strutLh - (strutAsc + strutDesc)) * 0.5f;
        float baseAsc = strutAsc + strutHl;
        float baseDesc = strutDesc + strutHl;

        float lineY = 0f;
        float maxLineW = 0f;
        int linesEmitted = 0;
        boolean firstLine = true;
        int N = tokens.size();
        int lineStart = 0;

        while (lineStart < N) {
            if (maxLines > 0 && linesEmitted >= maxLines) break;
            float indent = firstLine ? indentPx : 0f;
            if (tokens.get(lineStart).kind == IfcToken.TOK_NEWLINE) {
                float lh = Math.max(0f, baseAsc + baseDesc);
                lineY += lh;
                maxLineW = Math.max(maxLineW, indent);
                linesEmitted++;
                firstLine = false;
                lineStart++;
                continue;
            }

            float curW = indent;
            boolean hasContent = false;
            int lastBreak = -1;
            int lineEnd = N;
            int nextStart = N;
            boolean softWrap = false;

            for (int i = lineStart; i < N; i++) {
                IfcToken cur = tokens.get(i);
                if (cur.kind == IfcToken.TOK_NEWLINE) {
                    lineEnd = i;
                    nextStart = i + 1;
                    softWrap = false;
                    break;
                }
                if (hasContent && i > lineStart && !cur.collapsibleSpace) {
                    IfcToken prev = tokens.get(i - 1);
                    if ((prev.kind == IfcToken.TOK_SPACE && prev.wrapsHere)
                            || (prev.kind == IfcToken.TOK_ATOMIC && prev.wrapsHere)
                            || (cur.kind == IfcToken.TOK_ATOMIC && cur.wrapsHere)
                            || prev.breakAllChar || cur.breakAllChar) {
                        lastBreak = i;
                    }
                }
                if (cur.collapsibleSpace) {
                    curW += hasContent ? cur.fullAdvance() : cur.trimmedSpaceAdvance();
                    continue;
                }
                float adv = cur.fullAdvance();
                if (hasContent && curW + adv > cw + 0.01f) {
                    if (lastBreak > lineStart) {
                        lineEnd = lastBreak;
                        nextStart = lastBreak;
                        softWrap = true;
                        break;
                    }
                    if (cur.emergencyBreakable) {
                        lineEnd = i;
                        nextStart = i;
                        softWrap = true;
                        break;
                    }
                }
                curW += adv;
                hasContent = true;
            }

            // Identify leading and trailing collapsible spaces on [lineStart, lineEnd).
            int firstVis = lineStart;
            while (firstVis < lineEnd && tokens.get(firstVis).collapsibleSpace) firstVis++;
            int lastVis = lineEnd - 1;
            while (lastVis >= firstVis && tokens.get(lastVis).collapsibleSpace) lastVis--;

            float usedW = indent;
            int justifySpaces = 0;
            float lineAsc = baseAsc;
            float lineDesc = baseDesc;

            for (int i = lineStart; i < lineEnd; i++) {
                IfcToken tok = tokens.get(i);
                boolean trimmedSp = tok.collapsibleSpace && (i < firstVis || i > lastVis);
                usedW += trimmedSp ? tok.trimmedSpaceAdvance() : tok.fullAdvance();
                if (tok.kind == IfcToken.TOK_SPACE && !trimmedSp) justifySpaces++;

                if (tok.kind == IfcToken.TOK_ATOMIC) {
                    lineAsc = Math.max(lineAsc, tok.ascent);
                    lineDesc = Math.max(lineDesc, tok.descent);
                } else {
                    float lh = tm.lineHeight(tok.style);
                    float a = tm.fontAscent(tok.style);
                    float d = tm.fontDescent(tok.style);
                    float hl = (lh - (a + d)) * 0.5f;
                    lineAsc = Math.max(lineAsc, a + hl);
                    lineDesc = Math.max(lineDesc, d + hl);
                    for (SpanBox sb : tok.activeSpans) {
                        ComputedStyle ss = sb.node.style;
                        float slh = tm.lineHeight(ss);
                        float sa = tm.fontAscent(ss);
                        float sd = tm.fontDescent(ss);
                        float shl = (slh - (sa + sd)) * 0.5f;
                        lineAsc = Math.max(lineAsc, sa + shl);
                        lineDesc = Math.max(lineDesc, sd + shl);
                    }
                }
            }

            float lineH = Math.max(0f, lineAsc + lineDesc);
            float baseline = lineAsc;
            maxLineW = Math.max(maxLineW, usedW);

            if (perform && Float.isFinite(cw)) {
                float extraPerSpace = 0f;
                float shift = 0f;
                float free = cw - usedW;
                if (free > 0f) {
                    if (ta == ComputedStyle.TA_JUSTIFY && softWrap && nextStart < N && justifySpaces > 0) {
                        extraPerSpace = free / justifySpaces;
                    } else if (ta == ComputedStyle.TA_CENTER) {
                        shift = free * 0.5f;
                    } else if (ta == ComputedStyle.TA_RIGHT || ta == ComputedStyle.TA_END) {
                        shift = free;
                    }
                }
                float x = indent + shift;
                for (int i = lineStart; i < lineEnd; i++) {
                    IfcToken tok = tokens.get(i);
                    boolean trimmedSp = tok.collapsibleSpace && (i < firstVis || i > lastVis);
                    for (SpanBox sb : tok.openSpans) {
                        x += sb.ml;
                        float sa = tm.fontAscent(sb.node.style);
                        float sd = tm.fontDescent(sb.node.style);
                        sb.addFragX(x, x + sb.bl + sb.pl);
                        sb.addFragY(lineY + baseline - sa - sb.pt - sb.bt, lineY + baseline + sd + sb.pb + sb.bb);
                        x += sb.bl + sb.pl;
                    }
                    float gw = trimmedSp ? 0f : tok.glyphW;
                    if (tok.kind == IfcToken.TOK_SPACE && !trimmedSp) gw += extraPerSpace;
                    float x0 = x;
                    float x1 = x + gw;
                    if (!trimmedSp) {
                        for (SpanBox sb : tok.activeSpans) {
                            float sa = tm.fontAscent(sb.node.style);
                            float sd = tm.fontDescent(sb.node.style);
                            sb.addFragX(x0, x1);
                            sb.addFragY(lineY + baseline - sa - sb.pt - sb.bt, lineY + baseline + sd + sb.pb + sb.bb);
                        }
                        if (tok.textLeaf != null && gw > 0f) {
                            float taAsc = tm.fontAscent(tok.style);
                            float taDesc = tm.fontDescent(tok.style);
                            tok.textLeaf.add(x0, lineY + baseline - taAsc, x1, lineY + baseline + taDesc);
                        }
                        if (tok.kind == IfcToken.TOK_ATOMIC && tok.atomicNode != null) {
                            LayoutNode an = tok.atomicNode;
                            layoutAt(an, tok.atomicW, Float.NaN, cw, ch, true);
                            an.x = ox + x0 + tok.atomicML;
                            an.y = oy + lineY + baseline - tok.ascent + tok.atomicMT;
                        }
                    }
                    x = x1;
                    for (SpanBox sb : tok.closeSpans) {
                        x += sb.pr + sb.br;
                        float sa = tm.fontAscent(sb.node.style);
                        float sd = tm.fontDescent(sb.node.style);
                        sb.addFragX(x - sb.pr - sb.br, x);
                        sb.addFragY(lineY + baseline - sa - sb.pt - sb.bt, lineY + baseline + sd + sb.pb + sb.bb);
                        x += sb.mr;
                    }
                }
            }

            lineY += lineH;
            linesEmitted++;
            firstLine = false;
            lineStart = nextStart;
        }

        if (perform) {
            for (SpanBox sb : allSpans) {
                LayoutNode sn = sb.node;
                sn.laidOut = true;
                sn.x = ox + (sb.hasFrag ? sb.minX : 0f);
                sn.y = oy + (sb.hasFrag ? sb.minY : 0f);
                sb.nRelX = sn.x;
                sb.nRelY = sn.y;
                sn.width = sb.hasFrag ? Math.max(0f, sb.maxX - sb.minX) : (sb.bl + sb.pl + sb.pr + sb.br);
                sn.height = sb.hasFrag ? Math.max(0f, sb.maxY - sb.minY) : (sb.bt + sb.pt + sb.pb + sb.bb);
                sn.padLeft = sb.bl + sb.pl;
                sn.padRight = sb.br + sb.pr;
                sn.padTop = sb.bt + sb.pt;
                sn.padBottom = sb.bb + sb.pb;
            }
            // Convert nested inline children (spans, text leaves, atomic inlines) from block-relative to boxParent-relative.
            for (SpanBox sb : allSpans) {
                LayoutNode bp = boxParent(sb.node);
                if (bp != null && bp != n) {
                    SpanBox parentSb = findSpanBox(allSpans, bp);
                    if (parentSb != null) {
                        sb.node.x = sb.nRelX - parentSb.nRelX;
                        sb.node.y = sb.nRelY - parentSb.nRelY;
                    }
                }
            }
            for (TextLeafBounds lb : allLeaves) {
                LayoutNode ln = lb.node;
                ln.laidOut = true;
                float rx = ox + (lb.hasFrag ? lb.minX : 0f);
                float ry = oy + (lb.hasFrag ? lb.minY : 0f);
                ln.width = lb.hasFrag ? Math.max(0f, lb.maxX - lb.minX) : 0f;
                ln.height = lb.hasFrag ? Math.max(0f, lb.maxY - lb.minY) : 0f;
                LayoutNode bp = boxParent(ln);
                if (bp != null && bp != n) {
                    SpanBox parentSb = findSpanBox(allSpans, bp);
                    if (parentSb != null) {
                        rx -= parentSb.nRelX;
                        ry -= parentSb.nRelY;
                    }
                }
                ln.x = rx;
                ln.y = ry;
            }
            for (IfcToken tok : tokens) {
                if (tok.kind == IfcToken.TOK_ATOMIC && tok.atomicNode != null) {
                    LayoutNode bp = boxParent(tok.atomicNode);
                    if (bp != null && bp != n) {
                        SpanBox parentSb = findSpanBox(allSpans, bp);
                        if (parentSb != null) {
                            tok.atomicNode.x -= parentSb.nRelX;
                            tok.atomicNode.y -= parentSb.nRelY;
                        }
                    }
                }
            }
        }

        return new float[] {maxLineW, lineY};
    }

    private static SpanBox findSpanBox(List<SpanBox> spans, LayoutNode target) {
        for (SpanBox sb : spans) {
            if (sb.node == target) return sb;
        }
        return null;
    }

    /* ================================================================== flexbox */

    private int alignOf(LayoutNode c, ComputedStyle container) {
        int a = c.style.alignSelf == ComputedStyle.A_AUTO ? container.alignItems : c.style.alignSelf;
        if (a == ComputedStyle.A_NORMAL) a = ComputedStyle.A_STRETCH;
        if (a == ComputedStyle.A_BASELINE) a = ComputedStyle.A_FLEX_START;
        return a;
    }

    private float flex(LayoutNode n, float ox, float oy, float cw, float ch, float minCH, float maxCH, boolean perform) {
        ComputedStyle s = n.style;
        boolean row = s.isRow(), reverse = s.isReverse();
        List<LayoutNode> items = byOrder(inFlow(n));
        int count = items.size();
        if (count == 0) return 0;
        float mainGap = row ? s.columnGapPx(cw, vw, vh) : s.rowGapPx(ch, vw, vh);
        float crossGap = row ? s.rowGapPx(ch, vw, vh) : s.columnGapPx(cw, vw, vh);
        float[] base = new float[count], hypo = new float[count], minM = new float[count], maxM = new float[count];
        float[] target = new float[count], cross = new float[count], mainM = new float[count];
        float[][] mar = new float[count][];
        boolean[] stretched = new boolean[count];
        for (int i = 0; i < count; i++) {
            LayoutNode c = items.get(i);
            float[] m = margins(c, cw);
            mar[i] = m;
            mainM[i] = row ? m[1] + m[3] : m[0] + m[2];
            if (!row) {
                boolean autoCross = c.style.marginLeft.isAuto() || c.style.marginRight.isAuto();
                float spec = specWidth(c, cw);
                float avail = Math.max(0, cw - m[1] - m[3]);
                if (!Float.isNaN(spec)) cross[i] = clampW(c, spec, cw);
                else {
                    float kw = keywordWidth(c, avail);
                    if (!Float.isNaN(kw)) cross[i] = clampW(c, kw, cw);
                    else if (c.style.hasAspectRatio() && alignOf(c, s) != ComputedStyle.A_STRETCH
                            && !Float.isNaN(specHeight(c, cw, ch))) {
                        cross[i] = widthFromAspectRatio(c, clampH(c, specHeight(c, cw, ch), cw, ch), cw);
                    } else if (alignOf(c, s) == ComputedStyle.A_STRETCH && !autoCross) {
                        cross[i] = clampW(c, avail, cw);
                        stretched[i] = true;
                    } else cross[i] = clampW(c, fitContent(c, avail), cw);
                }
            }
            base[i] = flexBase(c, s, row, row ? cw : ch, cw, ch, cross[i], m);
            minM[i] = minMain(c, row, cw, ch, cross[i]);
            maxM[i] = row ? maxWidthOf(c, cw) : maxHeightOf(c, cw, ch);
            if (maxM[i] < minM[i]) maxM[i] = minM[i];
            hypo[i] = Math.max(minM[i], Math.min(maxM[i], base[i]));
        }
        float availMain = row ? cw : ch;
        float sumOuter = 0;
        for (int i = 0; i < count; i++) sumOuter += hypo[i] + mainM[i];
        sumOuter += mainGap * (count - 1);
        boolean indefinite = Float.isNaN(availMain);
        if (indefinite) availMain = Math.max(minCH, Math.min(maxCH, sumOuter));
        // Lines.
        List<int[]> lines = new ArrayList<int[]>();
        if (!s.flexWrap || indefinite) lines.add(new int[] {0, count});
        else {
            int start = 0;
            float used = 0;
            for (int i = 0; i < count; i++) {
                float ow = hypo[i] + mainM[i];
                if (i > start && used + mainGap + ow > availMain + 0.01f) {
                    lines.add(new int[] {start, i});
                    start = i;
                    used = ow;
                } else used += (i > start ? mainGap : 0) + ow;
            }
            lines.add(new int[] {start, count});
        }
        for (int[] l : lines) resolveFlexible(items, l[0], l[1], availMain, mainGap, base, hypo, minM, maxM, mainM, target);
        // Hypothetical cross sizes.
        for (int i = 0; i < count; i++) {
            LayoutNode c = items.get(i);
            if (row) {
                float sh = specHeight(c, cw, ch);
                cross[i] = !Float.isNaN(sh) ? clampH(c, sh, cw, ch) : layoutAt(c, target[i], Float.NaN, cw, ch, false);
            } else if (!stretched[i] && c.style.width.isAuto() && c.style.hasAspectRatio()) {
                cross[i] = widthFromAspectRatio(c, target[i], cw);
            }
        }
        // Line cross sizes.
        int L = lines.size();
        float[] lineCross = new float[L];
        for (int li = 0; li < L; li++) {
            float mx = 0;
            for (int i = lines.get(li)[0]; i < lines.get(li)[1]; i++) {
                float[] m = mar[i];
                mx = Math.max(mx, cross[i] + (row ? m[0] + m[2] : m[1] + m[3]));
            }
            lineCross[li] = mx;
        }
        float containerCross = row ? ch : cw;
        boolean multiLine = s.flexWrap; // CSS Flexbox 1 §6: a wrapping container is multi-line even with one line
        if (L == 1 && !multiLine && !Float.isNaN(containerCross)) lineCross[0] = containerCross;
        float crossStart = 0, crossBetween = crossGap;
        if ((L > 1 || multiLine) && !Float.isNaN(containerCross)) {
            float total = crossGap * (L - 1);
            for (float lc : lineCross) total += lc;
            float free = containerCross - total;
            int ac = s.alignContent;
            if ((ac == ComputedStyle.A_NORMAL || ac == ComputedStyle.A_STRETCH) && free > 0) {
                for (int li = 0; li < L; li++) lineCross[li] += free / L;
            } else if (ac == ComputedStyle.A_CENTER) crossStart = free / 2;
            else if (ac == ComputedStyle.A_FLEX_END) crossStart = free;
            else if (ac == ComputedStyle.A_SPACE_BETWEEN && free > 0) crossBetween += free / (L - 1);
            else if (ac == ComputedStyle.A_SPACE_AROUND && free > 0) {
                crossStart = free / L / 2;
                crossBetween += free / L;
            } else if (ac == ComputedStyle.A_SPACE_EVENLY && free > 0) {
                crossStart = free / (L + 1);
                crossBetween += free / (L + 1);
            } else if ((ac == ComputedStyle.A_SPACE_AROUND || ac == ComputedStyle.A_SPACE_EVENLY) && free < 0) {
                crossStart = free / 2; // CSS Flexbox 1 §8.4: negative free space falls back to center
            }
        }
        // Stretch (row: height; column handled above when the line cross equals the container width).
        for (int li = 0; li < L; li++) {
            for (int i = lines.get(li)[0]; i < lines.get(li)[1]; i++) {
                LayoutNode c = items.get(i);
                float[] m = mar[i];
                if (row) {
                    boolean autoCross = c.style.marginTop.isAuto() || c.style.marginBottom.isAuto();
                    int rawAlign = c.style.alignSelf == ComputedStyle.A_AUTO ? s.alignItems : c.style.alignSelf;
                    boolean allowStretch = alignOf(c, s) == ComputedStyle.A_STRETCH
                            && !(c.style.hasAspectRatio() && rawAlign == ComputedStyle.A_NORMAL && !c.style.width.isAuto());
                    if (allowStretch && c.style.height.isAuto() && !autoCross) {
                        cross[i] = clampH(c, Math.max(0, lineCross[li] - m[0] - m[2]), cw, ch);
                        stretched[i] = true;
                    }
                } else if (stretched[i] && (L > 1 || multiLine)) {
                    cross[i] = clampW(c, Math.max(0, lineCross[li] - m[1] - m[3]), cw);
                }
            }
        }
        // Main-axis placement + cross-axis alignment.
        float crossPos = crossStart;
        for (int li = 0; li < L; li++) {
            int a = lines.get(li)[0], b = lines.get(li)[1], k = b - a;
            float used = mainGap * (k - 1);
            int autoMargins = 0;
            for (int i = a; i < b; i++) {
                used += target[i] + mainM[i];
                LayoutNode c = items.get(i);
                if (row ? c.style.marginLeft.isAuto() : c.style.marginTop.isAuto()) autoMargins++;
                if (row ? c.style.marginRight.isAuto() : c.style.marginBottom.isAuto()) autoMargins++;
            }
            float free = availMain - used;
            float start = 0, between = mainGap, autoShare = 0;
            if (autoMargins > 0 && free > 0) autoShare = free / autoMargins;
            else {
                int jc = s.justifyContent;
                if (jc == ComputedStyle.A_FLEX_END) start = free;
                else if (jc == ComputedStyle.A_CENTER) start = free / 2;
                else if (jc == ComputedStyle.A_SPACE_BETWEEN) { if (free > 0 && k > 1) between += free / (k - 1); }
                else if (jc == ComputedStyle.A_SPACE_AROUND) {
                    if (free > 0) { start = free / k / 2; between += free / k; } else start = free / 2;
                } else if (jc == ComputedStyle.A_SPACE_EVENLY) {
                    if (free > 0) { start = free / (k + 1); between += free / (k + 1); } else start = free / 2;
                }
            }
            float pos = start;
            for (int idx = 0; idx < k; idx++) {
                int i = a + idx;
                LayoutNode c = items.get(i);
                float[] m = mar[i];
                float ms = row ? m[3] : m[0], me = row ? m[1] : m[2];
                if (row ? c.style.marginLeft.isAuto() : c.style.marginTop.isAuto()) ms += autoShare;
                if (row ? c.style.marginRight.isAuto() : c.style.marginBottom.isAuto()) me += autoShare;
                float mainOffset = pos + ms;
                pos += ms + target[i] + me + between;
                // Cross alignment within the line.
                float cs = row ? m[0] : m[3], ce = row ? m[2] : m[1];
                float outerCross = cross[i] + cs + ce;
                float crossOffset;
                boolean autoS = row ? c.style.marginTop.isAuto() : c.style.marginLeft.isAuto();
                boolean autoE = row ? c.style.marginBottom.isAuto() : c.style.marginRight.isAuto();
                float lfree = lineCross[li] - outerCross;
                if ((autoS || autoE) && lfree > 0) crossOffset = cs + (autoS && autoE ? lfree / 2 : autoS ? lfree : 0);
                else {
                    int al = alignOf(c, s);
                    if (al == ComputedStyle.A_FLEX_END) crossOffset = cs + lfree;
                    else if (al == ComputedStyle.A_CENTER) crossOffset = cs + lfree / 2;
                    else crossOffset = cs;
                }
                if (perform) {
                    float mainSize = target[i];
                    if (row) {
                        layoutAt(c, mainSize, stretched[i] ? cross[i] : Float.NaN, cw, ch, true);
                        float x = reverse ? availMain - mainOffset - mainSize : mainOffset;
                        c.x = ox + x;
                        c.y = oy + crossPos + crossOffset;
                    } else {
                        layoutAt(c, cross[i], mainSize, cw, ch, true);
                        float y = reverse ? availMain - mainOffset - mainSize : mainOffset;
                        c.x = ox + crossPos + crossOffset;
                        c.y = oy + y;
                    }
                }
            }
            crossPos += lineCross[li] + crossBetween;
        }
        if (row) {
            float total = crossGap * (L - 1);
            for (float lc : lineCross) total += lc;
            return L == 1 && !Float.isNaN(containerCross) ? containerCross : total;
        }
        return availMain;
    }

    private float flexBase(LayoutNode c, ComputedStyle container, boolean row, float availMain, float cw, float ch,
            float crossW, float[] m) {
        ComputedStyle s = c.style;
        CssLength b = s.flexBasis;
        if (b.isValue()) {
            float v = b.resolve(availMain, s.fontSize, vw, vh);
            if (!Float.isNaN(v)) return toBorderBox(c, Math.max(0, v), row, cw);
        }
        if (b.isAuto()) {
            float v = row ? specWidth(c, cw) : specHeight(c, cw, ch);
            if (!Float.isNaN(v)) return v;
            if (row) {
                if (s.width.isAuto() && s.hasAspectRatio()) {
                    float sh = specHeight(c, cw, ch);
                    if (!Float.isNaN(sh)) return widthFromAspectRatio(c, clampH(c, sh, cw, ch), cw);
                    if (!Float.isNaN(ch) && !container.flexWrap && alignOf(c, container) == ComputedStyle.A_STRETCH
                            && !s.marginTop.isAuto() && !s.marginBottom.isAuto()) {
                        float stretchedH = clampH(c, Math.max(0, ch - m[0] - m[2]), cw, ch);
                        return widthFromAspectRatio(c, stretchedH, cw);
                    }
                }
                float kw = keywordWidth(c, availMain);
                if (!Float.isNaN(kw)) return kw;
            } else if (s.height.isAuto() && s.hasAspectRatio() && !Float.isNaN(crossW) && crossW > 0) {
                return heightFromAspectRatio(c, crossW, cw, ch);
            }
        }
        if (row) return maxContent(c);
        return layoutAt(c, crossW, Float.NaN, cw, ch, false);
    }

    /** Minimum main size incl. the automatic minimum (CSS Flexbox 1 §4.5). */
    private float minMain(LayoutNode c, boolean row, float cw, float ch, float crossW) {
        ComputedStyle s = c.style;
        CssLength l = row ? s.minWidth : s.minHeight;
        float pb = row ? padBorderH(c, cw) : padBorderV(c, cw);
        if (l.isValue()) {
            float v = l.resolve(row ? cw : ch, s.fontSize, vw, vh);
            return Float.isNaN(v) ? pb : toBorderBox(c, Math.max(0, v), row, cw);
        }
        if (l.kind == CssLength.MIN_CONTENT && row) return minContent(c);
        if (l.kind == CssLength.MAX_CONTENT && row) return maxContent(c);
        if ((row ? s.overflowX : s.overflowY) != ComputedStyle.O_VISIBLE) return pb;
        float content;
        if (row && s.hasAspectRatio() && !Float.isNaN(specHeight(c, cw, ch))) {
            content = widthFromAspectRatio(c, clampH(c, specHeight(c, cw, ch), cw, ch), cw);
        } else {
            content = row ? minContentSize(c) : layoutAt(c, crossW, Float.NaN, cw, ch, false);
        }
        float spec = row ? specWidth(c, cw) : specHeight(c, cw, ch);
        float mx = row ? maxWidthOf(c, cw) : maxHeightOf(c, cw, ch);
        float v = Float.isNaN(spec) ? content : Math.min(content, spec);
        return Math.max(pb, Math.min(v, mx));
    }

    /** CSS Flexbox 1 §9.7 "Resolve the flexible lengths" for one line. */
    private void resolveFlexible(List<LayoutNode> items, int a, int b, float availMain, float gap, float[] base, float[] hypo,
            float[] minM, float[] maxM, float[] mainM, float[] target) {
        int k = b - a;
        float used = gap * (k - 1);
        for (int i = a; i < b; i++) used += hypo[i] + mainM[i];
        boolean growing = used < availMain;
        boolean[] frozen = new boolean[k];
        for (int j = 0; j < k; j++) {
            int i = a + j;
            ComputedStyle s = items.get(i).style;
            float f = growing ? s.flexGrow : s.flexShrink;
            if (f == 0 || (growing && base[i] > hypo[i]) || (!growing && base[i] < hypo[i])) {
                frozen[j] = true;
                target[i] = hypo[i];
            }
        }
        float initialFree = availMain - gap * (k - 1);
        for (int j = 0; j < k; j++) initialFree -= (frozen[j] ? target[a + j] : base[a + j]) + mainM[a + j];
        for (int iter = 0; iter <= k; iter++) {
            boolean all = true;
            for (boolean f : frozen) all &= f;
            if (all) break;
            float remaining = availMain - gap * (k - 1);
            float sumFlex = 0, sumScaled = 0;
            for (int j = 0; j < k; j++) {
                int i = a + j;
                remaining -= (frozen[j] ? target[i] : base[i]) + mainM[i];
                if (!frozen[j]) {
                    ComputedStyle s = items.get(i).style;
                    sumFlex += growing ? s.flexGrow : s.flexShrink;
                    sumScaled += s.flexShrink * base[i];
                }
            }
            if (sumFlex < 1) {
                float x = initialFree * sumFlex;
                if (Math.abs(x) < Math.abs(remaining)) remaining = x;
            }
            float totalViolation = 0;
            float[] viol = new float[k];
            for (int j = 0; j < k; j++) {
                if (frozen[j]) continue;
                int i = a + j;
                ComputedStyle s = items.get(i).style;
                float t;
                if (growing) t = sumFlex > 0 ? base[i] + remaining * s.flexGrow / sumFlex : base[i];
                else t = sumScaled > 0 ? base[i] + remaining * (s.flexShrink * base[i]) / sumScaled : base[i];
                float cl = Math.max(minM[i], Math.min(maxM[i], t));
                viol[j] = cl - t;
                target[i] = cl;
                totalViolation += viol[j];
            }
            for (int j = 0; j < k; j++) {
                if (frozen[j]) continue;
                if (Math.abs(totalViolation) < 1e-4f) frozen[j] = true;
                else if (totalViolation > 0 && viol[j] > 0) frozen[j] = true;
                else if (totalViolation < 0 && viol[j] < 0) frozen[j] = true;
            }
        }
    }

    /* ================================================================== grid */

    static final class Placement {
        int col, colSpan, row, rowSpan;
    }

    private List<GridTemplate.Track> columns(ComputedStyle s, float cw) {
        float gap = s.columnGapPx(cw, vw, vh);
        int minCols = Math.max(1, s.gridTemplateAreas != null ? s.gridTemplateAreas.cols : 0);
        List<GridTemplate.Track> t = s.gridTemplateColumns == null
                ? new ArrayList<GridTemplate.Track>(minCols)
                : new ArrayList<GridTemplate.Track>(s.gridTemplateColumns.expand(cw, gap));
        while (t.size() < minCols) t.add(null);
        return t;
    }

    static int lineIndex(int line, int count) { return line > 0 ? line - 1 : count + 1 + line; }

    private static int resolveGridLine(int explicitLine, String ident, GridAreas areas, boolean column, boolean isStart) {
        if (explicitLine != 0) return explicitLine;
        if (ident != null && areas != null) return areas.resolveLine(ident, column, isStart);
        return 0;
    }

    private List<Placement> place(List<LayoutNode> items, int explicitCols, int explicitRows, ComputedStyle gridStyle) {
        int n = items.size();
        Placement[] out = new Placement[n];
        int[] cStartArr = new int[n], cSpanArr = new int[n], rStartArr = new int[n], rSpanArr = new int[n];
        GridAreas areas = gridStyle.gridTemplateAreas;
        int C = Math.max(1, Math.max(explicitCols, areas != null ? areas.cols : 0));
        int rCount = Math.max(1, Math.max(explicitRows, areas != null ? areas.rows : 0));
        boolean flowCol = gridStyle.gridAutoFlowColumn;
        boolean dense = gridStyle.gridAutoFlowDense;

        for (int i = 0; i < n; i++) {
            ComputedStyle s = items.get(i).style;
            int csLine = resolveGridLine(s.gridColumnStart, s.gridColumnStartIdent, areas, true, true);
            int ceLine = resolveGridLine(s.gridColumnEnd, s.gridColumnEndIdent, areas, true, false);
            int cStart = -1, span = Math.max(1, s.gridColumnSpan);
            if (csLine != 0 && ceLine != 0) {
                int a = Math.max(0, lineIndex(csLine, C));
                int b = Math.max(0, lineIndex(ceLine, C));
                if (b < a) { int t = a; a = b; b = t; }
                cStart = a;
                span = Math.max(1, b - a);
            } else if (csLine != 0) {
                cStart = Math.max(0, lineIndex(csLine, C));
            } else if (ceLine != 0) {
                cStart = Math.max(0, lineIndex(ceLine, C) - span);
            }
            if (!flowCol) {
                if (span > C) span = C;
                if (cStart >= 0) cStart = Math.max(0, Math.min(C - span, cStart));
            }

            int rsLine = resolveGridLine(s.gridRowStart, s.gridRowStartIdent, areas, false, true);
            int reLine = resolveGridLine(s.gridRowEnd, s.gridRowEndIdent, areas, false, false);
            int rStart = -1, rSpan = Math.max(1, s.gridRowSpan);
            if (rsLine != 0 && reLine != 0) {
                int a = Math.max(0, lineIndex(rsLine, rCount));
                int b = Math.max(0, lineIndex(reLine, rCount));
                if (b < a) { int t = a; a = b; b = t; }
                rStart = a;
                rSpan = Math.max(1, b - a);
            } else if (rsLine != 0) {
                rStart = Math.max(0, lineIndex(rsLine, rCount));
            } else if (reLine != 0) {
                rStart = Math.max(0, lineIndex(reLine, rCount) - rSpan);
            }

            cStartArr[i] = cStart;
            cSpanArr[i] = span;
            rStartArr[i] = rStart;
            rSpanArr[i] = rSpan;
        }

        List<boolean[]> occ = new ArrayList<boolean[]>();

        // Step 1 (CSS Grid §8.5): Place all items with definite row AND definite column.
        for (int i = 0; i < n; i++) {
            if (rStartArr[i] >= 0 && cStartArr[i] >= 0) {
                Placement p = new Placement();
                p.row = rStartArr[i];
                p.col = cStartArr[i];
                p.colSpan = cSpanArr[i];
                p.rowSpan = rSpanArr[i];
                mark(occ, p.row, p.col, p.colSpan, p.rowSpan);
                out[i] = p;
            }
        }

        if (!flowCol) {
            // Step 2 (row auto-flow): place items locked to a definite row.
            int rowCursorCol = 0;
            int lastFixedRow = -1;
            for (int i = 0; i < n; i++) {
                if (out[i] != null || rStartArr[i] < 0) continue;
                int row = rStartArr[i], span = cSpanArr[i], rSpan = rSpanArr[i];
                int col = (!dense && row == lastFixedRow) ? rowCursorCol : 0;
                while (col + span <= C && !free(occ, row, col, span, rSpan)) col++;
                if (col + span > C) {
                    col = 0;
                    while (col + span <= C && !free(occ, row, col, span, rSpan)) col++;
                    if (col + span > C) col = 0;
                }
                mark(occ, row, col, span, rSpan);
                Placement p = new Placement();
                p.row = row; p.col = col; p.colSpan = span; p.rowSpan = rSpan;
                out[i] = p;
                lastFixedRow = row;
                rowCursorCol = col + span;
            }
            // Step 3 (row auto-flow): place remaining items (definite-column or fully auto).
            int curRow = 0, curCol = 0;
            for (int i = 0; i < n; i++) {
                if (out[i] != null) continue;
                if (dense) { curRow = 0; curCol = 0; }
                int cStart = cStartArr[i], span = cSpanArr[i], rSpan = rSpanArr[i];
                int row, col;
                if (cStart >= 0) {
                    row = cStart < curCol ? curRow + 1 : curRow;
                    while (!free(occ, row, cStart, span, rSpan)) row++;
                    col = cStart;
                } else {
                    row = curRow;
                    col = curCol;
                    while (true) {
                        if (col + span > C) {
                            row++;
                            col = 0;
                            continue;
                        }
                        if (free(occ, row, col, span, rSpan)) break;
                        col++;
                    }
                }
                mark(occ, row, col, span, rSpan);
                Placement p = new Placement();
                p.row = row; p.col = col; p.colSpan = span; p.rowSpan = rSpan;
                out[i] = p;
                if (!dense) {
                    curRow = row;
                    curCol = col + span;
                }
            }
        } else {
            // Column auto-flow: determine row bound R.
            int R = Math.max(1, explicitRows);
            for (int i = 0; i < n; i++) {
                R = Math.max(R, rStartArr[i] >= 0 ? rStartArr[i] + rSpanArr[i] : rSpanArr[i]);
            }
            // Place items locked to a definite column.
            int colCursorRow = 0, lastFixedCol = -1;
            for (int i = 0; i < n; i++) {
                if (out[i] != null || cStartArr[i] < 0) continue;
                int col = cStartArr[i], span = cSpanArr[i], rSpan = rSpanArr[i];
                int row = (!dense && col == lastFixedCol) ? colCursorRow : 0;
                while (row + rSpan <= R && !free(occ, row, col, span, rSpan)) row++;
                if (row + rSpan > R) {
                    row = 0;
                    while (!free(occ, row, col, span, rSpan)) row++;
                    R = Math.max(R, row + rSpan);
                }
                mark(occ, row, col, span, rSpan);
                Placement p = new Placement();
                p.row = row; p.col = col; p.colSpan = span; p.rowSpan = rSpan;
                out[i] = p;
                lastFixedCol = col;
                colCursorRow = row + rSpan;
            }
            // Place remaining items in column-major order.
            int curCol = 0, curRow = 0;
            for (int i = 0; i < n; i++) {
                if (out[i] != null) continue;
                if (dense) { curCol = 0; curRow = 0; }
                int rStart = rStartArr[i], span = cSpanArr[i], rSpan = rSpanArr[i];
                int row, col;
                if (rStart >= 0) {
                    col = rStart < curRow ? curCol + 1 : curCol;
                    while (!free(occ, rStart, col, span, rSpan)) col++;
                    row = rStart;
                } else {
                    col = curCol;
                    row = curRow;
                    while (true) {
                        if (row + rSpan > R) {
                            col++;
                            row = 0;
                            continue;
                        }
                        if (free(occ, row, col, span, rSpan)) break;
                        row++;
                    }
                }
                mark(occ, row, col, span, rSpan);
                Placement p = new Placement();
                p.row = row; p.col = col; p.colSpan = span; p.rowSpan = rSpan;
                out[i] = p;
                if (!dense) {
                    curCol = col;
                    curRow = row + rSpan;
                }
            }
        }
        return Arrays.asList(out);
    }

    private static boolean free(List<boolean[]> occ, int row, int col, int span, int rSpan) {
        for (int r = row; r < row + rSpan; r++) {
            if (r >= occ.size()) continue;
            boolean[] line = occ.get(r);
            for (int c = col; c < col + span; c++) if (c < line.length && line[c]) return false;
        }
        return true;
    }

    private static void mark(List<boolean[]> occ, int row, int col, int span, int rSpan) {
        int needCols = col + span;
        for (int r = row; r < row + rSpan; r++) {
            while (occ.size() <= r) occ.add(new boolean[Math.max(4, needCols)]);
            boolean[] line = occ.get(r);
            if (line.length < needCols) {
                line = Arrays.copyOf(line, Math.max(line.length * 2, needCols));
                occ.set(r, line);
            }
            for (int c = col; c < needCols; c++) line[c] = true;
        }
    }

    /** Column track sizes (CSS Grid 1 §11.3-11.8, single-span intrinsic contributions). */
    private float[] sizeColumns(ComputedStyle gridStyle, List<GridTemplate.Track> tracks, List<LayoutNode> items,
            List<Placement> pl, float cw, float gap, boolean intrinsicMax, boolean intrinsicMode) {
        int C = tracks.size();
        float fs = gridStyle.fontSize;
        float[] base = new float[C], limit = new float[C], fr = new float[C];
        boolean[] flex = new boolean[C], autoMax = new boolean[C];
        float[] minC = new float[C], maxC = new float[C];
        for (int i = 0; i < items.size(); i++) {
            Placement p = pl.get(i);
            if (p.colSpan != 1 || p.col >= C) continue;
            LayoutNode c = items.get(i);
            minC[p.col] = Math.max(minC[p.col], outerIntrinsic(c, false));
            maxC[p.col] = Math.max(maxC[p.col], outerIntrinsic(c, true));
        }
        for (int i = 0; i < C; i++) {
            GridTemplate.Track t = tracks.get(i);
            if (t == null) { // implicit auto column
                base[i] = minC[i];
                limit[i] = Math.max(base[i], maxC[i]);
                autoMax[i] = true;
                continue;
            }
            GridTemplate.Track mn = t.minFn(), mx = t.maxFn();
            switch (mn.kind) {
                case GridTemplate.Track.FIXED: base[i] = Math.max(0, nz(mn.length.resolve(cw, fs, vw, vh))); break;
                case GridTemplate.Track.MAX_CONTENT: base[i] = maxC[i]; break;
                default: base[i] = minC[i]; break; // auto / min-content
            }
            switch (mx.kind) {
                case GridTemplate.Track.FR: flex[i] = true; fr[i] = mx.fr; limit[i] = base[i]; break;
                case GridTemplate.Track.FIXED: limit[i] = Math.max(base[i], nz(mx.length.resolve(cw, fs, vw, vh))); break;
                case GridTemplate.Track.MIN_CONTENT: limit[i] = Math.max(base[i], minC[i]); break;
                case GridTemplate.Track.FIT_CONTENT:
                    limit[i] = Math.max(base[i], Math.min(maxC[i], nz(mx.length.resolve(cw, fs, vw, vh)))); break;
                default: limit[i] = Math.max(base[i], maxC[i]); autoMax[i] = mx.kind == GridTemplate.Track.AUTO; break;
            }
        }
        float[] size = base.clone();
        if (intrinsicMode) {
            float frUnit = 0;
            for (int i = 0; i < items.size(); i++) {
                Placement p = pl.get(i);
                if (p.colSpan == 1 && p.col < C && flex[p.col] && fr[p.col] > 0)
                    frUnit = Math.max(frUnit, (intrinsicMax ? outerIntrinsic(items.get(i), true) : outerIntrinsic(items.get(i), false)) / fr[p.col]);
            }
            for (int i = 0; i < C; i++) {
                if (flex[i]) size[i] = intrinsicMax ? Math.max(base[i], frUnit * fr[i]) : base[i];
                else size[i] = intrinsicMax ? limit[i] : base[i];
            }
            return size;
        }
        float avail = cw - gap * (C - 1);
        float sumBase = 0;
        for (float b : size) sumBase += b;
        float free = avail - sumBase;
        for (int iter = 0; iter < C && free > 0.001f; iter++) {
            int growable = 0;
            for (int i = 0; i < C; i++) if (!flex[i] && size[i] < limit[i]) growable++;
            if (growable == 0) break;
            float share = free / growable;
            for (int i = 0; i < C; i++) {
                if (flex[i] || size[i] >= limit[i]) continue;
                float g = Math.min(share, limit[i] - size[i]);
                size[i] += g;
                free -= g;
            }
        }
        boolean anyFlex = false;
        for (boolean f : flex) anyFlex |= f;
        if (anyFlex) {
            float leftover = avail;
            for (int i = 0; i < C; i++) if (!flex[i]) leftover -= size[i];
            boolean[] inflexible = new boolean[C];
            float hyp = 0;
            for (int iter = 0; iter <= C; iter++) {
                float sumFr = 0, space = leftover;
                for (int i = 0; i < C; i++) {
                    if (!flex[i]) continue;
                    if (inflexible[i]) space -= base[i];
                    else sumFr += fr[i];
                }
                hyp = sumFr > 0 ? Math.max(0, space) / Math.max(1f, sumFr) : 0;
                boolean changed = false;
                for (int i = 0; i < C; i++) {
                    if (flex[i] && !inflexible[i] && base[i] > hyp * fr[i]) {
                        inflexible[i] = true;
                        changed = true;
                    }
                }
                if (!changed) break;
            }
            for (int i = 0; i < C; i++) if (flex[i]) size[i] = inflexible[i] ? base[i] : Math.max(base[i], hyp * fr[i]);
        } else if (free > 0.001f
                && (gridStyle.justifyContent == ComputedStyle.A_NORMAL || gridStyle.justifyContent == ComputedStyle.A_STRETCH)) {
            int autos = 0;
            for (boolean a : autoMax) if (a) autos++;
            if (autos > 0) for (int i = 0; i < C; i++) if (autoMax[i]) size[i] += free / autos;
        }
        return size;
    }

    private float gridIntrinsic(LayoutNode n, List<LayoutNode> kids, boolean max) {
        ComputedStyle s = n.style;
        List<GridTemplate.Track> tracks = columns(s, Float.NaN);
        int areaRows = s.gridTemplateAreas != null ? s.gridTemplateAreas.rows : 0;
        int explicitRows = Math.max(areaRows, s.gridTemplateRows == null ? 0 : s.gridTemplateRows.expand(Float.NaN, 0).size());
        List<LayoutNode> items = byOrder(kids);
        List<Placement> pl = place(items, tracks.size(), explicitRows, s);
        for (Placement p : pl) while (tracks.size() < p.col + p.colSpan) tracks.add(null);
        float[] size = sizeColumns(s, tracks, items, pl, Float.NaN, 0, max, true);
        float gap = s.columnGap != null && s.columnGap.isAbsolute() ? s.columnGap.resolve(0, s.fontSize, vw, vh) : 0;
        float total = gap * (tracks.size() - 1);
        for (float v : size) total += v;
        return total;
    }

    /**
     * {@code repeat(auto-fit, ...)} (CSS Grid 1 §7.2.3.2): after placement, every repeated track that holds no item
     * collapses to 0 together with its gutters, so the remaining (e.g. 1fr) tracks share the space;
     * {@code auto-fill} keeps empty tracks. Collapsed tracks are removed and placements renumbered.
     */
    private List<GridTemplate.Track> collapseAutoFit(ComputedStyle s, List<GridTemplate.Track> tracks, List<Placement> pl,
            float cw, float gap) {
        GridTemplate g = s.gridTemplateColumns;
        if (g == null || g.autoRepeat != GridTemplate.REPEAT_AUTO_FIT) return tracks;
        int[] range = g.autoRange(cw, gap);
        int C = tracks.size();
        boolean[] used = new boolean[C];
        for (Placement p : pl) for (int k = p.col; k < Math.min(C, p.col + p.colSpan); k++) used[k] = true;
        int[] newIndex = new int[C + 1];
        List<GridTemplate.Track> out = new ArrayList<GridTemplate.Track>(C);
        for (int k = 0; k < C; k++) {
            newIndex[k] = out.size();
            boolean repeated = k >= range[0] && k < range[0] + range[1];
            if (repeated && !used[k]) continue;
            out.add(tracks.get(k));
        }
        newIndex[C] = out.size();
        if (out.size() == C) return tracks;
        for (Placement p : pl) p.col = newIndex[p.col];
        return out;
    }

    private float grid(LayoutNode n, float ox, float oy, float cw, float ch, boolean perform) {
        ComputedStyle s = n.style;
        float colGap = s.columnGapPx(cw, vw, vh), rowGap = s.rowGapPx(ch, vw, vh);
        List<GridTemplate.Track> tracks = columns(s, cw);
        List<GridTemplate.Track> rowTracks = s.gridTemplateRows == null ? new ArrayList<GridTemplate.Track>()
                : s.gridTemplateRows.expand(ch, rowGap);
        int areaRows = s.gridTemplateAreas != null ? s.gridTemplateAreas.rows : 0;
        int explicitRows = Math.max(areaRows, rowTracks.size());
        List<LayoutNode> items = byOrder(inFlow(n));
        List<Placement> pl = place(items, tracks.size(), explicitRows, s);
        for (Placement p : pl) while (tracks.size() < p.col + p.colSpan) tracks.add(null);
        tracks = collapseAutoFit(s, tracks, pl, cw, colGap);
        int C = tracks.size();
        float[] colW = sizeColumns(s, tracks, items, pl, cw, colGap, false, false);

        // Apply justify-content track distribution across columns.
        float usedColW = colGap * Math.max(0, C - 1);
        for (float w : colW) usedColW += w;
        float freeX = cw - usedColW;
        float colStart = 0, colBetween = colGap;
        if (freeX > 0 && C > 0) {
            int jc = s.justifyContent;
            if (jc == ComputedStyle.A_CENTER) colStart = freeX / 2f;
            else if (jc == ComputedStyle.A_FLEX_END) colStart = freeX;
            else if (jc == ComputedStyle.A_SPACE_BETWEEN && C > 1) colBetween += freeX / (C - 1);
            else if (jc == ComputedStyle.A_SPACE_AROUND) { colStart = freeX / C / 2f; colBetween += freeX / C; }
            else if (jc == ComputedStyle.A_SPACE_EVENLY) { colStart = freeX / (C + 1); colBetween += freeX / (C + 1); }
        }
        float[] colX = new float[C];
        if (C > 0) colX[0] = colStart;
        for (int i = 1; i < C; i++) colX[i] = colX[i - 1] + colW[i - 1] + colBetween;

        int R = 0;
        for (Placement p : pl) R = Math.max(R, p.row + p.rowSpan);
        R = Math.max(R, explicitRows);
        float[] rowH = new float[R];
        boolean[] rowFr = new boolean[R], rowAuto = new boolean[R];
        float[] rowFrF = new float[R];
        float[] itemW = new float[items.size()], itemH = new float[items.size()];
        for (int r = 0; r < R; r++) {
            GridTemplate.Track t = r < rowTracks.size() ? rowTracks.get(r) : s.gridAutoRows;
            if (t == null) { rowAuto[r] = true; continue; }
            GridTemplate.Track mn = t.minFn(), mx = t.maxFn();
            if (mn.kind == GridTemplate.Track.FIXED) rowH[r] = Math.max(0, nz(mn.length.resolve(ch, s.fontSize, vw, vh)));
            if (mx.kind == GridTemplate.Track.FR) { rowFr[r] = true; rowFrF[r] = mx.fr; }
            else if (mx.kind == GridTemplate.Track.FIXED) rowH[r] = Math.max(rowH[r], nz(mx.length.resolve(ch, s.fontSize, vw, vh)));
            else rowAuto[r] = true;
        }
        for (int i = 0; i < items.size(); i++) {
            LayoutNode c = items.get(i);
            Placement p = pl.get(i);
            float areaW = colBetween * (p.colSpan - 1);
            for (int k = p.col; k < p.col + p.colSpan; k++) areaW += colW[k];
            float[] m = margins(c, areaW);
            int jsRaw = c.style.justifySelf == ComputedStyle.A_AUTO ? s.justifyItems : c.style.justifySelf;
            int js = jsRaw == ComputedStyle.A_NORMAL
                    ? (c.style.hasAspectRatio() && !c.style.height.isAuto() ? ComputedStyle.A_FLEX_START : ComputedStyle.A_STRETCH)
                    : jsRaw;
            float spec = specWidth(c, areaW);
            float avail = Math.max(0, areaW - m[1] - m[3]);
            float w;
            if (!Float.isNaN(spec)) w = clampW(c, spec, areaW);
            else if (c.style.width.isAuto() && c.style.hasAspectRatio() && js != ComputedStyle.A_STRETCH
                    && !Float.isNaN(specHeight(c, areaW, Float.NaN))) {
                w = widthFromAspectRatio(c, clampH(c, specHeight(c, areaW, Float.NaN), areaW, Float.NaN), areaW);
            } else {
                float kw = keywordWidth(c, avail);
                if (!Float.isNaN(kw)) w = clampW(c, kw, areaW);
                else if (js == ComputedStyle.A_STRETCH && !c.style.marginLeft.isAuto() && !c.style.marginRight.isAuto())
                    w = clampW(c, avail, areaW);
                else w = clampW(c, fitContent(c, avail), areaW);
            }
            itemW[i] = w;
            float sh = specHeight(c, areaW, Float.NaN);
            itemH[i] = !Float.isNaN(sh) ? clampH(c, sh, areaW, Float.NaN) : layoutAt(c, w, Float.NaN, areaW, Float.NaN, false);
            float outer = itemH[i] + m[0] + m[2];
            int last = p.row + p.rowSpan - 1;
            if (p.rowSpan == 1) {
                if (rowAuto[p.row] || (rowFr[p.row] && Float.isNaN(ch))) rowH[p.row] = Math.max(rowH[p.row], outer);
            } else {
                float spanned = rowGap * (p.rowSpan - 1);
                for (int r = p.row; r <= last; r++) spanned += rowH[r];
                if (outer > spanned && (rowAuto[last] || rowFr[last])) rowH[last] += outer - spanned;
            }
        }
        float rowStart = 0, rowBetween = rowGap;
        if (!Float.isNaN(ch) && R > 0) {
            float used = rowGap * Math.max(0, R - 1);
            float sumFr = 0;
            for (int r = 0; r < R; r++) {
                if (rowFr[r]) sumFr += rowFrF[r];
                else used += rowH[r];
            }
            float free = ch - used;
            if (sumFr > 0) {
                float unit = Math.max(0, free) / Math.max(1f, sumFr);
                for (int r = 0; r < R; r++) if (rowFr[r]) rowH[r] = Math.max(rowH[r], unit * rowFrF[r]);
            } else if (free > 0) {
                int ac = s.alignContent;
                if (ac == ComputedStyle.A_NORMAL || ac == ComputedStyle.A_STRETCH) {
                    int autos = 0;
                    for (boolean a : rowAuto) if (a) autos++;
                    if (autos > 0) for (int r = 0; r < R; r++) if (rowAuto[r]) rowH[r] += free / autos;
                } else if (ac == ComputedStyle.A_CENTER) rowStart = free / 2f;
                else if (ac == ComputedStyle.A_FLEX_END) rowStart = free;
                else if (ac == ComputedStyle.A_SPACE_BETWEEN && R > 1) rowBetween += free / (R - 1);
                else if (ac == ComputedStyle.A_SPACE_AROUND) { rowStart = free / R / 2f; rowBetween += free / R; }
                else if (ac == ComputedStyle.A_SPACE_EVENLY) { rowStart = free / (R + 1); rowBetween += free / (R + 1); }
            }
        }
        float[] rowY = new float[Math.max(1, R)];
        if (R > 0) rowY[0] = rowStart;
        for (int r = 1; r < R; r++) rowY[r] = rowY[r - 1] + rowH[r - 1] + rowBetween;
        float total = R == 0 ? 0 : rowY[R - 1] + rowH[R - 1];
        if (perform) {
            for (int i = 0; i < items.size(); i++) {
                LayoutNode c = items.get(i);
                Placement p = pl.get(i);
                float areaW = colBetween * (p.colSpan - 1), areaH = rowBetween * (p.rowSpan - 1);
                for (int k = p.col; k < p.col + p.colSpan; k++) areaW += colW[k];
                for (int k = p.row; k < p.row + p.rowSpan; k++) areaH += rowH[k];
                float[] m = margins(c, areaW);
                int asRaw = c.style.alignSelf == ComputedStyle.A_AUTO ? s.alignItems : c.style.alignSelf;
                int as = asRaw == ComputedStyle.A_NORMAL
                        ? (c.style.hasAspectRatio() ? ComputedStyle.A_FLEX_START : ComputedStyle.A_STRETCH) : asRaw;
                int jsRaw = c.style.justifySelf == ComputedStyle.A_AUTO ? s.justifyItems : c.style.justifySelf;
                int js = jsRaw == ComputedStyle.A_NORMAL
                        ? (c.style.hasAspectRatio() && !c.style.height.isAuto() ? ComputedStyle.A_FLEX_START : ComputedStyle.A_STRETCH) : jsRaw;
                float w = itemW[i];
                float sh = specHeight(c, areaW, areaH);
                boolean stretchH = as == ComputedStyle.A_STRETCH && c.style.height.isAuto()
                        && !c.style.marginTop.isAuto() && !c.style.marginBottom.isAuto();
                float forcedItemH = Float.NaN;
                if (!Float.isNaN(sh)) forcedItemH = clampH(c, sh, areaW, areaH);
                else if (stretchH) forcedItemH = clampH(c, Math.max(0, areaH - m[0] - m[2]), areaW, areaH);
                if (!Float.isNaN(forcedItemH) && c.style.width.isAuto() && c.style.hasAspectRatio() && js != ComputedStyle.A_STRETCH) {
                    w = widthFromAspectRatio(c, forcedItemH, areaW);
                }
                layoutAt(c, w, forcedItemH, areaW, areaH, true);
                float fx = areaW - w - m[1] - m[3], fy = areaH - c.height - m[0] - m[2];
                float dx = js == ComputedStyle.A_CENTER ? fx / 2 : js == ComputedStyle.A_FLEX_END ? fx : 0;
                float dy = as == ComputedStyle.A_CENTER ? fy / 2 : as == ComputedStyle.A_FLEX_END ? fy : 0;
                if ((c.style.marginLeft.isAuto() || c.style.marginRight.isAuto()) && fx > 0) {
                    dx = c.style.marginLeft.isAuto() && c.style.marginRight.isAuto() ? fx / 2
                            : c.style.marginLeft.isAuto() ? fx : 0;
                }
                if ((c.style.marginTop.isAuto() || c.style.marginBottom.isAuto()) && fy > 0) {
                    dy = c.style.marginTop.isAuto() && c.style.marginBottom.isAuto() ? fy / 2
                            : c.style.marginTop.isAuto() ? fy : 0;
                }
                c.x = ox + colX[p.col] + m[3] + Math.max(0, dx);
                c.y = oy + rowY[p.row] + m[0] + Math.max(0, dy);
            }
        }
        return total;
    }

    /* ================================================================== positioning pass */

    private void position(LayoutNode n) {
        positionChildren(n, n);
        if (n.style.isScrollContainer() || n.parent == null) {
            extents(n); // hidden: programmatic scroll range
            // A sticky child of the scroller itself is bounded by the scrollable overflow area (its content box
            // grown to the scroll extent), not by the scroller's border box (Chromium / CSS Position 3 §3.4).
            ComputedStyle ns = n.style;
            for (LayoutNode c : n.hostChildren) {
                if (c.stickyScroller != n || boxParent(c) != n) continue;
                c.stickyBounds[0] = n.padLeft - ns.borderLeft;
                c.stickyBounds[1] = n.padTop - ns.borderTop;
                c.stickyBounds[2] = Math.max(n.width - ns.borderLeft - ns.borderRight, n.scrollWidth) - (n.padRight - ns.borderRight);
                c.stickyBounds[3] = Math.max(n.height - ns.borderTop - ns.borderBottom, n.scrollHeight) - (n.padBottom - ns.borderBottom);
            }
        }
    }

    private void positionChildren(LayoutNode parentNode, LayoutNode enclosingBox) {
        for (LayoutNode c : parentNode.children) {
            if (!c.displayed()) continue;
            ComputedStyle s = c.style;
            if (s.isContents()) {
                positionChildren(c, enclosingBox);
                continue;
            }
            if (s.isOutOfFlow()) placeOutOfFlow(c, enclosingBox);
            else c.hostParent = enclosingBox;
            if (s.position == ComputedStyle.P_RELATIVE) {
                LayoutNode cb = c.hostParent;
                float cbW = cb == null ? vw : cb.width - cb.style.borderLeft - cb.style.borderRight;
                float cbH = cb == null ? vh : cb.height - cb.style.borderTop - cb.style.borderBottom;
                float l = s.left.isAuto() ? Float.NaN : s.left.resolve(cbW, s.fontSize, vw, vh);
                float rr = s.right.isAuto() ? Float.NaN : s.right.resolve(cbW, s.fontSize, vw, vh);
                float t = s.top.isAuto() ? Float.NaN : s.top.resolve(cbH, s.fontSize, vw, vh);
                float b = s.bottom.isAuto() ? Float.NaN : s.bottom.resolve(cbH, s.fontSize, vw, vh);
                c.x += !Float.isNaN(l) ? l : !Float.isNaN(rr) ? -rr : 0;
                c.y += !Float.isNaN(t) ? t : !Float.isNaN(b) ? -b : 0;
            }
            if (c.fixedLayer) {
                c.absX = c.x;
                c.absY = c.y;
                fixedLayer.add(c);
            } else {
                c.absX = c.hostParent.absX + c.x;
                c.absY = c.hostParent.absY + c.y;
                c.hostParent.hostChildren.add(c);
            }
            if (s.isSticky()) recordSticky(c);
            position(c);
        }
    }

    /**
     * Records the {@code position: sticky} constraint data of an in-flow box (CSS Positioned Layout 3 §3.4) in its
     * nearest scroll container's scrollport coordinates; painting applies {@link LayoutNode#stickyOffset}.
     */
    private void recordSticky(LayoutNode c) {
        LayoutNode sc = null;
        for (LayoutNode p = boxParent(c); p != null; p = boxParent(p)) {
            if (p.parent == null || p.style.isScrollContainer()) {
                sc = p;
                break;
            }
        }
        if (sc == null) return;
        ComputedStyle s = c.style, ss = sc.style;
        float ox = sc.absX + ss.borderLeft, oy = sc.absY + ss.borderTop;
        float portW = sc.parent == null ? vw : Math.max(0, sc.width - ss.borderLeft - ss.borderRight);
        float portH = sc.parent == null ? vh : Math.max(0, sc.height - ss.borderTop - ss.borderBottom);
        c.stickyScroller = sc;
        c.stickyPortW = portW;
        c.stickyPortH = portH;
        c.stickyFlowX = c.absX - ox;
        c.stickyFlowY = c.absY - oy;
        c.stickyInsets[0] = s.top.isAuto() ? Float.NaN : nz(s.top.resolve(portH, s.fontSize, vw, vh));
        c.stickyInsets[1] = s.right.isAuto() ? Float.NaN : nz(s.right.resolve(portW, s.fontSize, vw, vh));
        c.stickyInsets[2] = s.bottom.isAuto() ? Float.NaN : nz(s.bottom.resolve(portH, s.fontSize, vw, vh));
        c.stickyInsets[3] = s.left.isAuto() ? Float.NaN : nz(s.left.resolve(portW, s.fontSize, vw, vh));
        LayoutNode p = boxParent(c);
        if (p == null) return;
        c.stickyBounds[0] = p.absX + p.padLeft - ox;
        c.stickyBounds[1] = p.absY + p.padTop - oy;
        c.stickyBounds[2] = p.absX + p.width - p.padRight - ox;
        c.stickyBounds[3] = p.absY + p.height - p.padBottom - oy;
    }

    private void extents(LayoutNode n) {
        ComputedStyle s = n.style;
        n.scrollX = s.scrollsX();
        n.scrollY = s.scrollsY() || n.parent == null;
        float bl = s.borderLeft, bt = s.borderTop;
        float clientW = n.width - bl - s.borderRight, clientH = n.height - bt - s.borderBottom;
        float right = 0, bottom = 0;
        for (LayoutNode c : n.hostChildren) {
            float[] m = margins(c, clientW);
            right = Math.max(right, c.x - bl + c.width + Math.max(0, m[1]));
            bottom = Math.max(bottom, c.y - bt + c.height + Math.max(0, m[2]));
        }
        float[] pad = padding(n, clientW);
        n.scrollWidth = Math.max(clientW, right + pad[1]);
        n.scrollHeight = Math.max(clientH, bottom + pad[2]);
    }

    private void placeOutOfFlow(LayoutNode c, LayoutNode enclosingBox) {
        ComputedStyle s = c.style;
        boolean fixed = s.position == ComputedStyle.P_FIXED;
        LayoutNode cb = null;
        if (!fixed) {
            for (LayoutNode p = enclosingBox; p != null; p = boxParent(p)) {
                if (p.parent == null || p.style.isPositioned()) {
                    cb = p;
                    break;
                }
            }
        }
        float cbX = cb == null ? 0 : cb.style.borderLeft, cbY = cb == null ? 0 : cb.style.borderTop;
        float cbW = cb == null ? vw : cb.width - cb.style.borderLeft - cb.style.borderRight;
        float cbH = cb == null ? vh : cb.height - cb.style.borderTop - cb.style.borderBottom;
        if (cb != null && cb.parent == null) {
            cbW = vw;
            cbH = vh;
        }
        float l = s.left.isAuto() ? Float.NaN : s.left.resolve(cbW, s.fontSize, vw, vh);
        float rr = s.right.isAuto() ? Float.NaN : s.right.resolve(cbW, s.fontSize, vw, vh);
        float t = s.top.isAuto() ? Float.NaN : s.top.resolve(cbH, s.fontSize, vw, vh);
        float b = s.bottom.isAuto() ? Float.NaN : s.bottom.resolve(cbH, s.fontSize, vw, vh);
        float[] m = margins(c, cbW);
        float sh = specHeight(c, cbW, cbH);
        float forcedH = Float.NaN;
        if (Float.isNaN(sh) && !Float.isNaN(t) && !Float.isNaN(b))
            forcedH = clampH(c, Math.max(0, cbH - t - b - m[0] - m[2]), cbW, cbH);
        float defH = !Float.isNaN(sh) ? clampH(c, sh, cbW, cbH) : forcedH;
        float w = specWidth(c, cbW);
        if (!Float.isNaN(w)) w = clampW(c, w, cbW);
        else if (!Float.isNaN(l) && !Float.isNaN(rr)) w = clampW(c, Math.max(0, cbW - l - rr - m[1] - m[3]), cbW);
        else if (s.width.isAuto() && s.hasAspectRatio() && !Float.isNaN(defH)) w = widthFromAspectRatio(c, defH, cbW);
        else {
            float avail = Math.max(0, cbW - nz(l) - nz(rr) - m[1] - m[3]);
            float kw = keywordWidth(c, avail);
            w = clampW(c, Float.isNaN(kw) ? fitContent(c, avail) : kw, cbW);
        }
        float h = layoutAt(c, w, forcedH, cbW, cbH, true);
        LayoutNode p = enclosingBox;
        float staticX = p.absX + p.padLeft - (cb == null ? 0 : cb.absX) - cbX;
        float staticY = p.absY + p.padTop - (cb == null ? 0 : cb.absY) - cbY;
        float x = !Float.isNaN(l) ? l + m[3] : !Float.isNaN(rr) ? cbW - rr - m[1] - w : staticX + m[3];
        float y = !Float.isNaN(t) ? t + m[0] : !Float.isNaN(b) ? cbH - b - m[2] - h : staticY + m[0];
        c.x = cbX + x;
        c.y = cbY + y;
        c.fixedLayer = fixed;
        c.hostParent = cb;
    }

    static final Comparator<LayoutNode> Z_ORDER = new Comparator<LayoutNode>() {
        @Override
        public int compare(LayoutNode a, LayoutNode b) {
            int ra = rank(a), rb = rank(b);
            if (ra != rb) return ra < rb ? -1 : 1;
            int za = a.style.isPositioned() && !a.style.zIndexAuto ? a.style.zIndex : 0;
            int zb = b.style.isPositioned() && !b.style.zIndexAuto ? b.style.zIndex : 0;
            if (za != zb) return za < zb ? -1 : 1;
            return Integer.compare(a.paintSeq, b.paintSeq);
        }

        int rank(LayoutNode n) {
            ComputedStyle s = n.style;
            if (!s.isPositioned()) return 1;
            if (!s.zIndexAuto && s.zIndex < 0) return 0;
            return 2;
        }
    };

    private void sortHostChildren(LayoutNode n) {
        Collections.sort(n.hostChildren, Z_ORDER);
        for (LayoutNode c : n.children) if (c.displayed()) sortHostChildren(c);
    }
}
