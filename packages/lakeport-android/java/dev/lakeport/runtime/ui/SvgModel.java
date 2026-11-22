package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.NativeFrameSnapshot;
import dev.lakeport.runtime.css.CssColor;
import dev.lakeport.runtime.css.CssParse;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** SVG painter model over typed semantic properties. Unsupported drawing features remain rendering gates. */
public final class SvgModel {
    // Historical standalone layout-oracle fixture keys; live UI does not read these.
    public static final String ATTR_SVG="lp-svg", ATTR_SHAPE="lp-svg-shape";
    private SvgModel() {}



    public static final int SHAPE_PATH = 0;
    public static final int SHAPE_CIRCLE = 1;
    public static final int SHAPE_RECT = 2;
    public static final int SHAPE_ELLIPSE = 3;
    public static final int SHAPE_LINE = 4;
    public static final int SHAPE_POLYLINE = 5;
    public static final int SHAPE_POLYGON = 6;

    /** Paint value: no paint ({@code none}). */
    public static final long PAINT_NONE = -2L;
    /** Paint value: paint server reference ({@code url(#id)}). */
    public static final long PAINT_URL = -3L;

    public static final int CAP_BUTT = 0, CAP_ROUND = 1, CAP_SQUARE = 2;
    public static final int JOIN_MITER = 0, JOIN_ROUND = 1, JOIN_BEVEL = 2;
    public static final int RULE_NONZERO = 0, RULE_EVENODD = 1;
    public static final int UNITS_OBJECT_BBOX = 0, UNITS_USER_SPACE = 1;

    /** Paint-only semantic source. It supplies authored SVG attributes and final color. */
    public interface PaintSource {
        String kind();
        String attribute(String name);
        List<? extends PaintSource> children();
        int color();
        boolean displayNone();
        default NativePaintStyle cssStyle() { return null; }
    }

    /** Parses a viewBox ("0 0 24 24", commas allowed); null when malformed or width/height <= 0. */
    public static float[] parseViewBox(String raw) {
        if (raw == null) return null;
        String[] parts = raw.trim().split("[\\s,]+");
        if (parts.length != 4) return null;
        float[] v = new float[4];
        for (int i = 0; i < 4; i++) {
            try {
                v[i] = Float.parseFloat(parts[i]);
            } catch (NumberFormatException e) {
                return null;
            }
            if (Float.isNaN(v[i]) || Float.isInfinite(v[i])) return null;
        }
        return v[2] > 0 && v[3] > 0 ? v : null;
    }

    /** Parses an intrinsic width/height attribute ("120" or "120px"); returns {@code Float.NaN} when absent or <= 0. */
    public static float parseDimension(String raw) {
        if (raw == null) return Float.NaN;
        String s = raw.trim();
        if (s.isEmpty()) return Float.NaN;
        if (s.length() > 2 && CssParse.lower(s).endsWith("px")) {
            s = s.substring(0, s.length() - 2).trim();
        }
        try {
            float v = Float.parseFloat(s);
            return (!Float.isNaN(v) && !Float.isInfinite(v) && v > 0f) ? v : Float.NaN;
        } catch (NumberFormatException e) {
            return Float.NaN;
        }
    }

    /**
     * {@code xMidYMid meet} viewBox -> content-box mapping: {@code {scale, tx, ty}} so that a user-space point
     * (x, y) paints at (tx + x * scale, ty + y * scale) relative to the content box origin.
     */
    public static float[] meet(float[] vb, float contentW, float contentH) {
        float scale = Math.max(0f, Math.min(contentW / vb[2], contentH / vb[3]));
        float tx = (contentW - vb[2] * scale) / 2f - vb[0] * scale;
        float ty = (contentH - vb[3] * scale) / 2f - vb[1] * scale;
        return new float[] {scale, tx, ty};
    }

    /** One gradient color stop. */
    public static final class GradientStop {
        public final float offset; // 0..1
        public final int argb;     // premultiplied stop-opacity into alpha

        GradientStop(float offset, int argb) {
            this.offset = offset;
            this.argb = argb;
        }
    }

    /** Resolved {@code <linearGradient>} definition. */
    public static final class LinearGrad {
        public final String id;
        public final float x1, y1, x2, y2;
        public final int units; // UNITS_OBJECT_BBOX or UNITS_USER_SPACE
        public final float[] transform; // null or float[6] {a, b, c, d, e, f}
        public final List<GradientStop> stops;

        LinearGrad(String id, float x1, float y1, float x2, float y2, int units,
                float[] transform, List<GradientStop> stops) {
            this.id = id;
            this.x1 = x1;
            this.y1 = y1;
            this.x2 = x2;
            this.y2 = y2;
            this.units = units;
            this.transform = transform;
            this.stops = Collections.unmodifiableList(stops);
        }
    }

    /** Resolved {@code <radialGradient>} definition. */
    public static final class RadialGrad {
        public final String id;
        public final float cx, cy, r, fx, fy;
        public final int units; // UNITS_OBJECT_BBOX or UNITS_USER_SPACE
        public final float[] transform; // null or float[6] {a, b, c, d, e, f}
        public final List<GradientStop> stops;

        RadialGrad(String id, float cx, float cy, float r, float fx, float fy, int units,
                float[] transform, List<GradientStop> stops) {
            this.id = id;
            this.cx = cx;
            this.cy = cy;
            this.r = r;
            this.fx = fx;
            this.fy = fy;
            this.units = units;
            this.transform = transform;
            this.stops = Collections.unmodifiableList(stops);
        }
    }

    /** Resolved {@code <clipPath>} definition. */
    public static final class ClipDef {
        public final String id;
        public final int units; // UNITS_USER_SPACE (default) or UNITS_OBJECT_BBOX
        public final float[] transform; // null or float[6]
        public final List<Shape> shapes;

        ClipDef(String id, int units, float[] transform, List<Shape> shapes) {
            this.id = id;
            this.units = units;
            this.transform = transform;
            this.shapes = Collections.unmodifiableList(shapes);
        }
    }

    /** One resolved shape in user units with resolved paints, opacity, rules, clips, and transform. */
    public static final class Shape {
        public final int kind;
        public final String id;
        public final SvgPathParser.Path path; // SHAPE_PATH
        public final float cx, cy, r; // SHAPE_CIRCLE, SHAPE_ELLIPSE (cx, cy)
        public final float x, y, w, h, rx, ry; // SHAPE_RECT, SHAPE_ELLIPSE (rx, ry), SHAPE_LINE (x=x1,y=y1,w=x2,h=y2)
        public final float[] points; // SHAPE_POLYLINE, SHAPE_POLYGON
        public final long fill, stroke;
        public final long fillFallback, strokeFallback;
        public final String fillUrlId, strokeUrlId;
        public final float strokeWidth;
        public final int strokeLinecap, strokeLinejoin;
        public final float strokeMiterlimit;
        public final float opacity, fillOpacity, strokeOpacity;
        public final int fillRule, clipRule;
        public final List<String> clipPathIds;
        public final float[] transform; // null (identity) or float[6] {a, b, c, d, e, f}

        Shape(int kind, String id, SvgPathParser.Path path, float cx, float cy, float r,
                float x, float y, float w, float h, float rx, float ry, float[] points,
                long fill, String fillUrlId, long fillFallback,
                long stroke, String strokeUrlId, long strokeFallback,
                float strokeWidth, int strokeLinecap, int strokeLinejoin, float strokeMiterlimit,
                float opacity, float fillOpacity, float strokeOpacity,
                int fillRule, int clipRule, List<String> clipPathIds, float[] transform) {
            this.kind = kind;
            this.id = id;
            this.path = path;
            this.cx = cx;
            this.cy = cy;
            this.r = r;
            this.x = x;
            this.y = y;
            this.w = w;
            this.h = h;
            this.rx = rx;
            this.ry = ry;
            this.points = points;
            this.fill = fill;
            this.fillUrlId = fillUrlId;
            this.fillFallback = fillFallback;
            this.stroke = stroke;
            this.strokeUrlId = strokeUrlId;
            this.strokeFallback = strokeFallback;
            this.strokeWidth = strokeWidth;
            this.strokeLinecap = strokeLinecap;
            this.strokeLinejoin = strokeLinejoin;
            this.strokeMiterlimit = strokeMiterlimit;
            this.opacity = opacity;
            this.fillOpacity = fillOpacity;
            this.strokeOpacity = strokeOpacity;
            this.fillRule = fillRule;
            this.clipRule = clipRule;
            this.clipPathIds = clipPathIds == null || clipPathIds.isEmpty()
                    ? Collections.<String>emptyList() : Collections.unmodifiableList(clipPathIds);
            this.transform = transform;
        }

        public boolean filled() {
            if (kind == SHAPE_LINE) return false;
            if (opacity <= 0f || fillOpacity <= 0f) return false;
            if (fill == PAINT_URL) return (fillUrlId != null && !fillUrlId.isEmpty()) || (fillFallback != PAINT_NONE && ((fillFallback >>> 24) & 0xff) != 0);
            return fill != PAINT_NONE && ((fill >>> 24) & 0xff) != 0;
        }

        public boolean stroked() {
            if (strokeWidth <= 0f || opacity <= 0f || strokeOpacity <= 0f) return false;
            if (stroke == PAINT_URL) return (strokeUrlId != null && !strokeUrlId.isEmpty()) || (strokeFallback != PAINT_NONE && ((strokeFallback >>> 24) & 0xff) != 0);
            return stroke != PAINT_NONE && ((stroke >>> 24) & 0xff) != 0;
        }
    }

    /** Result of resolving an SVG container's definitions and drawable shape list. */
    public static final class Drawing {
        public final float[] viewBox;
        public final List<Shape> shapes;
        public final Map<String, LinearGrad> linearGradients;
        public final Map<String, RadialGrad> radialGradients;
        public final Map<String, ClipDef> clipPaths;
        public final int skipped;

        Drawing(float[] viewBox, List<Shape> shapes,
                Map<String, LinearGrad> linearGradients,
                Map<String, RadialGrad> radialGradients,
                Map<String, ClipDef> clipPaths,
                int skipped) {
            this.viewBox = viewBox;
            this.shapes = Collections.unmodifiableList(shapes);
            this.linearGradients = Collections.unmodifiableMap(linearGradients);
            this.radialGradients = Collections.unmodifiableMap(radialGradients);
            this.clipPaths = Collections.unmodifiableMap(clipPaths);
            this.skipped = skipped;
        }
    }

    private static final class InheritedState {
        String fillRaw;
        String strokeRaw;
        String strokeWidthRaw;
        int linecap = CAP_BUTT;
        int linejoin = JOIN_MITER;
        float miterlimit = 4f;
        float opacity = 1f;
        float fillOpacity = 1f;
        float strokeOpacity = 1f;
        int fillRule = RULE_NONZERO;
        int clipRule = RULE_NONZERO;
        List<String> clipPathIds = Collections.emptyList();
        float[] transform; // null = identity

        InheritedState copy() {
            InheritedState c = new InheritedState();
            c.fillRaw = fillRaw;
            c.strokeRaw = strokeRaw;
            c.strokeWidthRaw = strokeWidthRaw;
            c.linecap = linecap;
            c.linejoin = linejoin;
            c.miterlimit = miterlimit;
            c.opacity = opacity;
            c.fillOpacity = fillOpacity;
            c.strokeOpacity = strokeOpacity;
            c.fillRule = fillRule;
            c.clipRule = clipRule;
            c.clipPathIds = clipPathIds;
            c.transform = transform;
            return c;
        }
    }

    private static final class BuildCtx {
        final PaintLookup colorLookup;
        final float[] viewBox;
        final List<Shape> shapes = new ArrayList<Shape>();
        final Map<String, LinearGrad> linearGradients = new LinkedHashMap<String, LinearGrad>();
        final Map<String, RadialGrad> radialGradients = new LinkedHashMap<String, RadialGrad>();
        final Map<String, ClipDef> clipPaths = new LinkedHashMap<String, ClipDef>();
        int skipped;

        BuildCtx(PaintLookup colorLookup, float[] viewBox) {
            this.colorLookup = colorLookup;
            this.viewBox = viewBox;
        }
    }

    private interface PaintLookup { int colorOf(PaintSource node); }
    /** Uses the shared painter for a platform frame. */
    public static Drawing resolveTree(NativeDocument.Element root) {
        return root == null ? null : resolveTree(new NativeSource(root));
    }
    public static Drawing resolveTree(PaintSource root) {
        return root == null ? null : resolveWithLookup(root, root.color(), root.children(), n -> n.color());
    }
    private static final class NativeSource implements PaintSource {
        private final NativeDocument.Element element;
        NativeSource(NativeDocument.Element element) { this.element = element; }
        public String kind() {
            return NativeSemantic.is(element,NativeSemantic.Kind.SVG) ? NativeSemantic.svgKind(element).xmlName : null;
        }
        public String attribute(String name) {
            for (NativeSemantic.SvgAttribute a : NativeSemantic.SvgAttribute.values())
                if (a.xmlName.equals(name)) return NativeSemantic.svg(element,a);
            throw new IllegalArgumentException("unknown SVG attribute: " + name);
        }
        public List<PaintSource> children() {
            List<PaintSource> result = new ArrayList<>();
            for (NativeDocument.Element child : element.children()) result.add(new NativeSource(child));
            return result;
        }
        public int color() { return element.paint.finalColor("color"); }
        public boolean displayNone() { return "LP_DISP_NONE".equals(element.paint.finalDisplay()); }
        @Override public NativePaintStyle cssStyle() { return element.paint; }
    }
    private static List<? extends PaintSource> children(PaintSource n) { return n.children(); }
    private static String kind(PaintSource n) { return n.kind(); }
    private static String attribute(PaintSource n, String name) { return n.attribute(name); }

    private static Drawing resolveWithLookup(PaintSource svg, final int svgColor,
            List<? extends PaintSource> topChildren, PaintLookup lookup) {
        if (svg == null) return null;
        float[] vb = parseViewBox(attribute(svg,"viewBox"));
        if (vb == null) return null;
        PaintLookup effLookup = lookup != null ? lookup : new PaintLookup() {
            @Override
            public int colorOf(PaintSource node) { return svgColor; }
        };
        InheritedState root = new InheritedState();
        root.fillRaw = attribute(svg, "fill");
        root.strokeRaw = attribute(svg, "stroke");
        root.strokeWidthRaw = attribute(svg, "stroke-width");
        root.linecap = parseLinecap(attribute(svg, "stroke-linecap"), CAP_BUTT);
        root.linejoin = parseLinejoin(attribute(svg, "stroke-linejoin"), JOIN_MITER);
        root.opacity = parseUnitAlpha(attribute(svg, "opacity"), 1f);

        BuildCtx ctx = new BuildCtx(effLookup, vb);
        if (topChildren != null) {
            for (PaintSource child : topChildren) {
                visitNode(child, root, false, ctx, ctx.shapes);
            }
        }
        return new Drawing(vb, ctx.shapes, ctx.linearGradients, ctx.radialGradients, ctx.clipPaths, ctx.skipped);
    }

    private static void visitNode(PaintSource n, InheritedState parentState, boolean inDefs,
            BuildCtx ctx, List<Shape> targetShapes) {
        if (n == null) return;
        String rawKind = kind(n);
        if (rawKind == null) return;
        String kind = CssParse.lower(rawKind.trim());
        switch (kind) {
            case "defs": {
                for (PaintSource c : children(n)) {
                    visitNode(c, parentState, true, ctx, targetShapes);
                }
                return;
            }
            case "lineargradient": {
                LinearGrad lg = parseLinearGradient(n, ctx);
                if (lg == null) ctx.skipped++;
                else ctx.linearGradients.put(lg.id, lg);
                return;
            }
            case "radialgradient": {
                RadialGrad rg = parseRadialGradient(n, ctx);
                if (rg == null) ctx.skipped++;
                else ctx.radialGradients.put(rg.id, rg);
                return;
            }
            case "clippath": {
                ClipDef cd = parseClipPath(n, parentState, ctx);
                if (cd == null) ctx.skipped++;
                else ctx.clipPaths.put(cd.id, cd);
                return;
            }
            case "stop":
            case "mask":
            case "filter":
            case "fegaussianblur": case "feoffset": case "fecolormatrix": case "fedropshadow":
            case "feflood": case "fecomposite": case "feblend": case "femerge": case "femergenode":
            case "fecomponenttransfer": case "fefuncr": case "fefuncg": case "fefuncb": case "fefunca":
            case "femorphology":
                // Non-rendered definition/filter elements do not render directly as SVG shapes.
                return;
            case "group": case "g": {
                if (!inDefs && isDisplayNoneElement(n)) return;
                InheritedState gs = deriveState(n, parentState);
                if (gs == null) {
                    ctx.skipped++;
                    return;
                }
                for (PaintSource c : children(n)) {
                    visitNode(c, gs, inDefs, ctx, targetShapes);
                }
                return;
            }
            default: {
                if (inDefs || isDisplayNoneElement(n)) return; // Shapes inside <defs> or display:none do not render
                Shape s = buildLeafShape(n, kind, parentState, ctx.colorLookup.colorOf(n), ctx.viewBox);
                if (s == null) ctx.skipped++;
                else targetShapes.add(s);
            }
        }
    }

    private static boolean isDisplayNoneElement(PaintSource n) {
        return n.displayNone();
    }

    private static InheritedState deriveState(PaintSource n, InheritedState parent) {
        InheritedState st = parent.copy();
        if (attribute(n, "fill") != null) st.fillRaw = attribute(n, "fill");
        if (attribute(n, "stroke") != null) st.strokeRaw = attribute(n, "stroke");
        if (attribute(n, "stroke-width") != null) st.strokeWidthRaw = attribute(n, "stroke-width");
        st.linecap = parseLinecap(attribute(n, "stroke-linecap"), st.linecap);
        st.linejoin = parseLinejoin(attribute(n, "stroke-linejoin"), st.linejoin);
        if (attribute(n, "opacity") != null) {
            float op = parseUnitAlpha(attribute(n, "opacity"), Float.NaN);
            if (Float.isNaN(op)) return null;
            st.opacity *= op;
        }
        NativePaintStyle cs = n.cssStyle();
        if (cs != null && Double.isFinite(cs.opacity)) {
            st.opacity *= (float) Math.max(0.0, Math.min(1.0, cs.opacity));
        }
        if (attribute(n, "fill-opacity") != null) {
            float fop = parseUnitAlpha(attribute(n, "fill-opacity"), Float.NaN);
            if (Float.isNaN(fop)) return null;
            st.fillOpacity = fop;
        }
        if (attribute(n, "stroke-opacity") != null) {
            float sop = parseUnitAlpha(attribute(n, "stroke-opacity"), Float.NaN);
            if (Float.isNaN(sop)) return null;
            st.strokeOpacity = sop;
        }
        st.fillRule = parseRule(attribute(n, "fill-rule"), st.fillRule);
        st.clipRule = parseRule(attribute(n, "clip-rule"), st.clipRule);

        String cpAttr = attribute(n, "clip-path");
        if (cpAttr != null && !cpAttr.trim().isEmpty()) {
            String cpLower = CssParse.lower(cpAttr.trim());
            if (!"none".equals(cpLower)) {
                String cpId = parseUrlRef(cpAttr);
                if (cpId == null) return null;
                List<String> merged = new ArrayList<String>(st.clipPathIds.size() + 1);
                merged.addAll(st.clipPathIds);
                merged.add(cpId);
                st.clipPathIds = merged;
            }
        }

        String tfAttr = attribute(n, "transform");
        if (tfAttr != null && !tfAttr.trim().isEmpty()) {
            float[] localTf = parseTransform(tfAttr);
            if (localTf == null) return null;
            st.transform = st.transform == null ? localTf : multiplyAffine(st.transform, localTf);
        }
        return st;
    }

    private static void decodeCssSvgPaint(NativeFrameSnapshot.Record paintRec, int currentColor,
            long[] outPaint, String[] outUrl, long[] outFallback) {
        String kind = NativePaintStyle.symbol(paintRec, "kind",
                "LP_SVG_PAINT_NONE", "LP_SVG_PAINT_COLOR", "LP_SVG_PAINT_CURRENT_COLOR", "LP_SVG_PAINT_URL");
        outUrl[0] = null;
        outFallback[0] = PAINT_NONE;
        if ("LP_SVG_PAINT_NONE".equals(kind)) {
            outPaint[0] = PAINT_NONE;
        } else if ("LP_SVG_PAINT_CURRENT_COLOR".equals(kind)) {
            outPaint[0] = currentColor & 0xffffffffL;
        } else if ("LP_SVG_PAINT_URL".equals(kind)) {
            outPaint[0] = PAINT_URL;
            outUrl[0] = String.valueOf(NativePaintStyle.required(paintRec, "url_id"));
            if (NativePaintStyle.flag(paintRec, "has_fallback")) {
                outFallback[0] = NativePaintStyle.flag(paintRec, "fallback_current_color")
                        ? (currentColor & 0xffffffffL)
                        : (NativePaintStyle.integer(paintRec, "color") & 0xffffffffL);
            }
        } else {
            outPaint[0] = NativePaintStyle.integer(paintRec, "color") & 0xffffffffL;
        }
    }

    private static Shape buildLeafShape(PaintSource n, String kind, InheritedState parentState, int color, float[] viewBox) {
        InheritedState st = deriveState(n, parentState);
        if (st == null) return null;

        long fill, stroke;
        long fillFallback = PAINT_NONE, strokeFallback = PAINT_NONE;
        String fillUrlId, strokeUrlId;
        float sw;
        int linecap, linejoin, fillRule;
        float fillOpacity, strokeOpacity, miterlimit;

        NativePaintStyle cs = n.cssStyle();
        if (cs != null) {
            long[] pOut = new long[1];
            String[] uOut = new String[1];
            long[] fOut = new long[1];
            decodeCssSvgPaint(cs.svg_fill, color, pOut, uOut, fOut);
            fill = "line".equals(kind) ? PAINT_NONE : pOut[0];
            fillUrlId = "line".equals(kind) ? null : uOut[0];
            fillFallback = "line".equals(kind) ? PAINT_NONE : fOut[0];

            decodeCssSvgPaint(cs.svg_stroke, color, pOut, uOut, fOut);
            stroke = pOut[0];
            strokeUrlId = uOut[0];
            strokeFallback = fOut[0];

            sw = cs.resolveSvgStrokeWidth(viewBox);
            fillOpacity = (float) Math.max(0.0, Math.min(1.0, cs.svg_fill_opacity));
            strokeOpacity = (float) Math.max(0.0, Math.min(1.0, cs.svg_stroke_opacity));
            fillRule = "LP_SVG_FILL_RULE_EVENODD".equals(cs.svg_fill_rule) ? RULE_EVENODD : RULE_NONZERO;
            linecap = "LP_SVG_LINECAP_ROUND".equals(cs.svg_stroke_linecap) ? CAP_ROUND
                    : ("LP_SVG_LINECAP_SQUARE".equals(cs.svg_stroke_linecap) ? CAP_SQUARE : CAP_BUTT);
            linejoin = "LP_SVG_LINEJOIN_ROUND".equals(cs.svg_stroke_linejoin) ? JOIN_ROUND
                    : ("LP_SVG_LINEJOIN_BEVEL".equals(cs.svg_stroke_linejoin) ? JOIN_BEVEL : JOIN_MITER);
            miterlimit = (Double.isFinite(cs.svg_stroke_miterlimit) && cs.svg_stroke_miterlimit >= 1.0)
                    ? (float) cs.svg_stroke_miterlimit : 4f;
        } else {
            // SVG 2 §13: fill initial black (except <line>, which has no interior), stroke initial none, stroke-width initial 1.
            fillUrlId = parseUrlRef(st.fillRaw);
            if (fillUrlId != null) {
                fill = PAINT_URL;
            } else {
                fill = paint(st.fillRaw, color, "line".equals(kind) ? PAINT_NONE : 0xff000000L);
            }

            strokeUrlId = parseUrlRef(st.strokeRaw);
            if (strokeUrlId != null) {
                stroke = PAINT_URL;
            } else {
                stroke = paint(st.strokeRaw, color, PAINT_NONE);
            }

            if (fill == Long.MIN_VALUE || stroke == Long.MIN_VALUE) return null;
            sw = st.strokeWidthRaw == null ? 1f : num(st.strokeWidthRaw);
            if (Float.isNaN(sw) || sw < 0f) return null;
            linecap = st.linecap;
            linejoin = st.linejoin;
            miterlimit = st.miterlimit;
            fillOpacity = st.fillOpacity;
            strokeOpacity = st.strokeOpacity;
            fillRule = st.fillRule;
        }
        String id = attribute(n, "id");

        switch (kind) {
            case "path": {
                SvgPathParser.Path p = SvgPathParser.parse(attribute(n, "d"));
                if (p == null) return null;
                return new Shape(SHAPE_PATH, id, p, 0, 0, 0, 0, 0, 0, 0, 0, 0, null,
                        fill, fillUrlId, fillFallback, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            case "circle": {
                float cx = optNum(attribute(n, "cx"), 0f);
                float cy = optNum(attribute(n, "cy"), 0f);
                float r = num(attribute(n, "r"));
                if (Float.isNaN(cx) || Float.isNaN(cy) || Float.isNaN(r) || r < 0f) return null;
                return new Shape(SHAPE_CIRCLE, id, null, cx, cy, r, 0, 0, 0, 0, 0, 0, null,
                        fill, fillUrlId, fillFallback, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            case "ellipse": {
                float cx = optNum(attribute(n, "cx"), 0f);
                float cy = optNum(attribute(n, "cy"), 0f);
                float rx = num(attribute(n, "rx"));
                float ry = num(attribute(n, "ry"));
                if (Float.isNaN(cx) || Float.isNaN(cy) || Float.isNaN(rx) || Float.isNaN(ry)
                        || rx < 0f || ry < 0f) return null;
                return new Shape(SHAPE_ELLIPSE, id, null, cx, cy, 0f, 0, 0, 0, 0, rx, ry, null,
                        fill, fillUrlId, fillFallback, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            case "rect": {
                float x = optNum(attribute(n, "x"), 0f);
                float y = optNum(attribute(n, "y"), 0f);
                float w = num(attribute(n, "width"));
                float h = num(attribute(n, "height"));
                float rx = optNum(attribute(n, "rx"), 0f);
                float ry = optNum(attribute(n, "ry"), rx);
                if (Float.isNaN(x) || Float.isNaN(y) || Float.isNaN(w) || Float.isNaN(h)
                        || w < 0f || h < 0f || Float.isNaN(rx) || Float.isNaN(ry)
                        || rx < 0f || ry < 0f) return null;
                return new Shape(SHAPE_RECT, id, null, 0, 0, 0,
                        x, y, w, h, Math.min(rx, w / 2f), Math.min(ry, h / 2f), null,
                        fill, fillUrlId, fillFallback, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            case "line": {
                float x1 = optNum(attribute(n, "x1"), 0f);
                float y1 = optNum(attribute(n, "y1"), 0f);
                float x2 = optNum(attribute(n, "x2"), 0f);
                float y2 = optNum(attribute(n, "y2"), 0f);
                if (Float.isNaN(x1) || Float.isNaN(y1) || Float.isNaN(x2) || Float.isNaN(y2)) return null;
                return new Shape(SHAPE_LINE, id, null, 0, 0, 0,
                        x1, y1, x2, y2, 0, 0, null,
                        PAINT_NONE, null, PAINT_NONE, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            case "polyline":
            case "polygon": {
                float[] pts = parsePoints(attribute(n, "points"));
                if (pts == null || pts.length < 2) return null;
                int sk = "polygon".equals(kind) ? SHAPE_POLYGON : SHAPE_POLYLINE;
                return new Shape(sk, id, null, 0, 0, 0, 0, 0, 0, 0, 0, 0, pts,
                        fill, fillUrlId, fillFallback, stroke, strokeUrlId, strokeFallback,
                        sw, linecap, linejoin, miterlimit,
                        st.opacity, fillOpacity, strokeOpacity, fillRule, st.clipRule,
                        st.clipPathIds, st.transform);
            }
            default:
                return null;
        }
    }

    private static LinearGrad parseLinearGradient(PaintSource n, BuildCtx ctx) {
        String id = attribute(n, "id");
        if (id == null || id.trim().isEmpty()) return null;
        int units = parseUnits(attribute(n, "gradientUnits"), UNITS_OBJECT_BBOX);
        float x1 = parseCoordOrPercent(attribute(n, "x1"), 0f);
        float y1 = parseCoordOrPercent(attribute(n, "y1"), 0f);
        float x2 = parseCoordOrPercent(attribute(n, "x2"), 1f);
        float y2 = parseCoordOrPercent(attribute(n, "y2"), 0f);
        if (Float.isNaN(x1) || Float.isNaN(y1) || Float.isNaN(x2) || Float.isNaN(y2)) return null;
        float[] tf = null;
        String tfAttr = attribute(n, "gradientTransform");
        if (tfAttr != null && !tfAttr.trim().isEmpty()) {
            tf = parseTransform(tfAttr);
            if (tf == null) return null;
        }
        List<GradientStop> stops = parseStops(children(n), ctx);
        return new LinearGrad(id.trim(), x1, y1, x2, y2, units, tf, stops);
    }

    private static RadialGrad parseRadialGradient(PaintSource n, BuildCtx ctx) {
        String id = attribute(n, "id");
        if (id == null || id.trim().isEmpty()) return null;
        int units = parseUnits(attribute(n, "gradientUnits"), UNITS_OBJECT_BBOX);
        float cx = parseCoordOrPercent(attribute(n, "cx"), 0.5f);
        float cy = parseCoordOrPercent(attribute(n, "cy"), 0.5f);
        float r = parseCoordOrPercent(attribute(n, "r"), 0.5f);
        if (Float.isNaN(cx) || Float.isNaN(cy) || Float.isNaN(r) || r < 0f) return null;
        float fx = parseCoordOrPercent(attribute(n, "fx"), cx);
        float fy = parseCoordOrPercent(attribute(n, "fy"), cy);
        if (Float.isNaN(fx) || Float.isNaN(fy)) return null;
        float[] tf = null;
        String tfAttr = attribute(n, "gradientTransform");
        if (tfAttr != null && !tfAttr.trim().isEmpty()) {
            tf = parseTransform(tfAttr);
            if (tf == null) return null;
        }
        List<GradientStop> stops = parseStops(children(n), ctx);
        return new RadialGrad(id.trim(), cx, cy, r, fx, fy, units, tf, stops);
    }

    private static List<GradientStop> parseStops(List<? extends PaintSource> children, BuildCtx ctx) {
        List<GradientStop> stops = new ArrayList<GradientStop>();
        float maxOff = 0f;
        for (PaintSource c : children) {
            String k = kind(c);
            if (k == null || !"stop".equals(CssParse.lower(k.trim()))) continue;
            float off = parseCoordOrPercent(attribute(c, "offset"), 0f);
            if (Float.isNaN(off)) {
                ctx.skipped++;
                continue;
            }
            off = Math.max(maxOff, Math.min(1f, Math.max(0f, off)));
            maxOff = off;
            int curColor = ctx.colorLookup.colorOf(c);
            long col = paint(attribute(c, "stop-color"), curColor, 0xff000000L);
            if (col == Long.MIN_VALUE || col == PAINT_NONE) col = 0xff000000L;
            float sop = parseUnitAlpha(attribute(c, "stop-opacity"), 1f);
            if (Float.isNaN(sop)) sop = 1f;
            int baseA = (int) ((col >>> 24) & 0xffL);
            int finalA = Math.max(0, Math.min(255, Math.round(baseA * sop)));
            int argb = (finalA << 24) | ((int) col & 0x00ffffff);
            stops.add(new GradientStop(off, argb));
        }
        return stops;
    }

    private static ClipDef parseClipPath(PaintSource n, InheritedState parentState, BuildCtx ctx) {
        String id = attribute(n, "id");
        if (id == null || id.trim().isEmpty()) return null;
        int units = parseUnits(attribute(n, "clipPathUnits"), UNITS_USER_SPACE);
        float[] tf = null;
        String tfAttr = attribute(n, "transform");
        if (tfAttr != null && !tfAttr.trim().isEmpty()) {
            tf = parseTransform(tfAttr);
            if (tf == null) return null;
        }
        InheritedState base = new InheritedState();
        base.clipRule = parentState.clipRule;
        List<Shape> clipShapes = new ArrayList<Shape>();
        for (PaintSource c : children(n)) {
            visitNode(c, base, false, ctx, clipShapes);
        }
        return new ClipDef(id.trim(), units, tf, clipShapes);
    }

    /** Parses {@code points="x1,y1 x2,y2 ..."} into an even-length float array, or {@code null} if malformed. */
    public static float[] parsePoints(String raw) {
        if (raw == null) return null;
        String trimmed = raw.trim();
        if (trimmed.isEmpty()) return null;
        String[] tokens = trimmed.split("[\\s,]+");
        if (tokens.length < 2 || (tokens.length & 1) != 0) return null;
        float[] out = new float[tokens.length];
        for (int i = 0; i < tokens.length; i++) {
            try {
                float v = Float.parseFloat(tokens[i]);
                if (Float.isNaN(v) || Float.isInfinite(v)) return null;
                out[i] = v;
            } catch (NumberFormatException e) {
                return null;
            }
        }
        return out;
    }

    /**
     * Parses an SVG {@code transform} attribute ({@code translate}, {@code scale}, {@code rotate},
     * {@code matrix}, {@code skewX}, {@code skewY}) into a 6-element 2D affine matrix
     * {@code {a, b, c, d, e, f}} representing {@code [a c e; b d f; 0 0 1]}, or {@code null} if malformed.
     */
    public static float[] parseTransform(String raw) {
        if (raw == null) return null;
        String s = raw.trim();
        if (s.isEmpty() || "none".equalsIgnoreCase(s)) return new float[] {1f, 0f, 0f, 1f, 0f, 0f};
        float[] acc = new float[] {1f, 0f, 0f, 1f, 0f, 0f};
        int i = 0;
        int n = s.length();
        while (i < n) {
            while (i < n && (Character.isWhitespace(s.charAt(i)) || s.charAt(i) == ',')) i++;
            if (i >= n) break;
            int nameStart = i;
            while (i < n && Character.isLetter(s.charAt(i))) i++;
            if (i == nameStart) return null;
            String fn = CssParse.lower(s.substring(nameStart, i));
            while (i < n && Character.isWhitespace(s.charAt(i))) i++;
            if (i >= n || s.charAt(i) != '(') return null;
            int close = s.indexOf(')', i + 1);
            if (close < 0) return null;
            String argsStr = s.substring(i + 1, close).trim();
            i = close + 1;
            if (argsStr.isEmpty()) return null;
            String[] toks = argsStr.split("[\\s,]+");
            float[] args = new float[toks.length];
            for (int k = 0; k < toks.length; k++) {
                float v = num(toks[k]);
                if (Float.isNaN(v) || Float.isInfinite(v)) return null;
                args[k] = v;
            }
            float[] step;
            switch (fn) {
                case "translate": {
                    if (args.length != 1 && args.length != 2) return null;
                    float tx = args[0];
                    float ty = args.length == 2 ? args[1] : 0f;
                    step = new float[] {1f, 0f, 0f, 1f, tx, ty};
                    break;
                }
                case "scale": {
                    if (args.length != 1 && args.length != 2) return null;
                    float sx = args[0];
                    float sy = args.length == 2 ? args[1] : sx;
                    step = new float[] {sx, 0f, 0f, sy, 0f, 0f};
                    break;
                }
                case "rotate": {
                    if (args.length != 1 && args.length != 3) return null;
                    double rad = Math.toRadians(args[0]);
                    float cos = (float) Math.cos(rad);
                    float sin = (float) Math.sin(rad);
                    step = new float[] {cos, sin, -sin, cos, 0f, 0f};
                    if (args.length == 3) {
                        float cx = args[1], cy = args[2];
                        step = multiplyAffine(new float[] {1f, 0f, 0f, 1f, cx, cy},
                                multiplyAffine(step, new float[] {1f, 0f, 0f, 1f, -cx, -cy}));
                    }
                    break;
                }
                case "matrix": {
                    if (args.length != 6) return null;
                    step = Arrays.copyOf(args, 6);
                    break;
                }
                case "skewx": {
                    if (args.length != 1) return null;
                    float tan = (float) Math.tan(Math.toRadians(args[0]));
                    step = new float[] {1f, 0f, tan, 1f, 0f, 0f};
                    break;
                }
                case "skewy": {
                    if (args.length != 1) return null;
                    float tan = (float) Math.tan(Math.toRadians(args[0]));
                    step = new float[] {1f, tan, 0f, 1f, 0f, 0f};
                    break;
                }
                default:
                    return null;
            }
            acc = multiplyAffine(acc, step);
        }
        return acc;
    }

    /** Multiplies two 2D affine matrices {@code m1 * m2} where each is {@code {a, b, c, d, e, f}}. */
    public static float[] multiplyAffine(float[] m1, float[] m2) {
        return new float[] {
            m1[0] * m2[0] + m1[2] * m2[1],
            m1[1] * m2[0] + m1[3] * m2[1],
            m1[0] * m2[2] + m1[2] * m2[3],
            m1[1] * m2[2] + m1[3] * m2[3],
            m1[0] * m2[4] + m1[2] * m2[5] + m1[4],
            m1[1] * m2[4] + m1[3] * m2[5] + m1[5]
        };
    }

    /** Extracts {@code id} from {@code url(#id)} / {@code url("#id")} / {@code url('#id')}, or {@code null}. */
    public static String parseUrlRef(String raw) {
        if (raw == null) return null;
        String s = raw.trim();
        if (s.length() >= 6 && s.regionMatches(true, 0, "url(", 0, 4) && s.endsWith(")")) {
            String inner = s.substring(4, s.length() - 1).trim();
            if ((inner.startsWith("\"") && inner.endsWith("\""))
                    || (inner.startsWith("'") && inner.endsWith("'"))) {
                if (inner.length() < 2) return null;
                inner = inner.substring(1, inner.length() - 1).trim();
            }
            if (inner.startsWith("#") && inner.length() > 1) {
                return inner.substring(1).trim();
            }
        }
        return null;
    }

    private static int parseLinecap(String raw, int def) {
        if (raw == null) return def;
        switch (CssParse.lower(raw.trim())) {
            case "butt": return CAP_BUTT;
            case "round": return CAP_ROUND;
            case "square": return CAP_SQUARE;
            default: return def;
        }
    }

    private static int parseLinejoin(String raw, int def) {
        if (raw == null) return def;
        switch (CssParse.lower(raw.trim())) {
            case "miter": return JOIN_MITER;
            case "round": return JOIN_ROUND;
            case "bevel": return JOIN_BEVEL;
            default: return def;
        }
    }

    private static int parseRule(String raw, int def) {
        if (raw == null) return def;
        switch (CssParse.lower(raw.trim())) {
            case "evenodd": return RULE_EVENODD;
            case "nonzero": return RULE_NONZERO;
            default: return def;
        }
    }

    private static int parseUnits(String raw, int def) {
        if (raw == null) return def;
        switch (CssParse.lower(raw.trim())) {
            case "userspaceonuse": return UNITS_USER_SPACE;
            case "objectboundingbox": return UNITS_OBJECT_BBOX;
            default: return def;
        }
    }

    private static float parseUnitAlpha(String raw, float def) {
        if (raw == null) return def;
        float v = parseCoordOrPercent(raw, Float.NaN);
        if (Float.isNaN(v)) return Float.NaN;
        return Math.max(0f, Math.min(1f, v));
    }

    private static float parseCoordOrPercent(String raw, float def) {
        if (raw == null) return def;
        String t = raw.trim();
        if (t.isEmpty()) return Float.NaN;
        if (t.endsWith("%")) {
            float p = num(t.substring(0, t.length() - 1));
            return Float.isNaN(p) ? Float.NaN : (p / 100f);
        }
        return num(t);
    }

    /** Paint: null -> {@code def}; none; currentColor -> {@code color}; a CSS colour; Long.MIN_VALUE when invalid. */
    static long paint(String raw, int color, long def) {
        if (raw == null) return def;
        String l = CssParse.lower(raw.trim());
        if (l.equals("none")) return PAINT_NONE;
        if (l.equals("currentcolor")) return color & 0xffffffffL;
        long c = CssColor.parse(raw.trim());
        if (c == CssColor.INVALID) return Long.MIN_VALUE;
        if (c == CssColor.CURRENT) return color & 0xffffffffL;
        return CssColor.argb(c) & 0xffffffffL;
    }

    static float num(String raw) {
        if (raw == null) return Float.NaN;
        String t = raw.trim();
        if (t.endsWith("px")) t = t.substring(0, t.length() - 2);
        try {
            float v = Float.parseFloat(t);
            return Float.isInfinite(v) ? Float.NaN : v;
        } catch (NumberFormatException e) {
            return Float.NaN;
        }
    }

    static float optNum(String raw, float def) { return raw == null ? def : num(raw); }
}
