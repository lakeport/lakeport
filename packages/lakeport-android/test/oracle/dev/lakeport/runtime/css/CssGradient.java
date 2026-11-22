package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.List;

/**
 * {@code linear-gradient(...)} / {@code radial-gradient(...)} background images. Angles follow CSS: 0deg points
 * up, 90deg right, 180deg (the default) down; {@code to <corner>} depends on the box aspect ratio and is kept
 * symbolic ({@link #cornerX}/{@link #cornerY}). Radial gradients retain circle vs ellipse shape and {@code at X Y}
 * center coordinates. Stop colors may be {@link CssColor#CURRENT} until computed.
 */
public final class CssGradient {
    public static final int LINEAR = 0, RADIAL = 1;

    public final int type;
    public final float angleDeg;
    public final int cornerX, cornerY; // -1/0/1 for "to left|right" x "to top|bottom" corners; 0,0 = angle
    public final boolean radialCircle;
    public final CssLength radialCenterX, radialCenterY;
    public final long[] colors;
    public final CssLength[] positions; // null entry = auto (distributed per CSS Images 3 §3.5.3)
    /** Radial ending-shape size (CSS Images 3 §3.2.2): an extent keyword or explicit radii. */
    public static final int EXT_FARTHEST_CORNER = 0, EXT_CLOSEST_SIDE = 1, EXT_FARTHEST_SIDE = 2, EXT_CLOSEST_CORNER = 3,
            EXT_EXPLICIT = 4;
    public final int radialExtent;
    /** Explicit radii (EXT_EXPLICIT); {@code radialSizeY == null} for a circle. */
    public final CssLength radialSizeX, radialSizeY;

    CssGradient(int type, float angleDeg, int cornerX, int cornerY, long[] colors, CssLength[] positions) {
        this(type, angleDeg, cornerX, cornerY, false, CssLength.percent(50), CssLength.percent(50), colors, positions);
    }

    CssGradient(int type, float angleDeg, int cornerX, int cornerY, boolean radialCircle,
            CssLength radialCenterX, CssLength radialCenterY, long[] colors, CssLength[] positions) {
        this(type, angleDeg, cornerX, cornerY, radialCircle, radialCenterX, radialCenterY, colors, positions, EXT_FARTHEST_CORNER,
                null, null);
    }

    CssGradient(int type, float angleDeg, int cornerX, int cornerY, boolean radialCircle, CssLength radialCenterX,
            CssLength radialCenterY, long[] colors, CssLength[] positions, int radialExtent, CssLength radialSizeX,
            CssLength radialSizeY) {
        this.type = type;
        this.angleDeg = angleDeg;
        this.cornerX = cornerX;
        this.cornerY = cornerY;
        this.radialCircle = radialCircle;
        this.radialCenterX = radialCenterX != null ? radialCenterX : CssLength.percent(50);
        this.radialCenterY = radialCenterY != null ? radialCenterY : CssLength.percent(50);
        this.colors = colors;
        this.positions = positions;
        this.radialExtent = radialExtent;
        this.radialSizeX = radialSizeX;
        this.radialSizeY = radialSizeY;
    }

    public CssGradient withCurrentColor(int current) {
        long[] c = colors.clone();
        for (int i = 0; i < c.length; i++) if (c[i] == CssColor.CURRENT) c[i] = current & 0xffffffffL;
        return new CssGradient(type, angleDeg, cornerX, cornerY, radialCircle, radialCenterX, radialCenterY, c, positions,
                radialExtent, radialSizeX, radialSizeY);
    }

    public int[] argb() {
        int[] out = new int[colors.length];
        for (int i = 0; i < out.length; i++) out[i] = CssColor.argb(colors[i]);
        return out;
    }

    /** Effective angle in degrees for a box of the given size (resolves corner keywords). */
    public float angleFor(float w, float h) {
        if (cornerX == 0 && cornerY == 0) return angleDeg;
        if (cornerX == 0) return cornerY < 0 ? 0 : 180;
        if (cornerY == 0) return cornerX > 0 ? 90 : 270;
        double a = Math.toDegrees(Math.atan2(h, w));
        if (cornerX > 0 && cornerY < 0) return (float) a;           // to top right
        if (cornerX > 0) return (float) (180 - a);                   // to bottom right
        if (cornerY < 0) return (float) (360 - a);                   // to top left
        return (float) (180 + a);                                    // to bottom left
    }

    /**
     * Linear gradient line for a {@code w x h} box (CSS Images 3 §3.1.1), box-relative:
     * {@code {x0, y0, x1, y1, length}} where length = |w sin a| + |h cos a| and the line passes through the centre.
     */
    public float[] linearLine(float w, float h) {
        double a = Math.toRadians(angleFor(w, h));
        double dx = Math.sin(a), dy = -Math.cos(a);
        double len = Math.abs(w * Math.sin(a)) + Math.abs(h * Math.cos(a));
        double cx = w / 2.0, cy = h / 2.0;
        return new float[] {(float) (cx - dx * len / 2), (float) (cy - dy * len / 2), (float) (cx + dx * len / 2),
                (float) (cy + dy * len / 2), (float) len};
    }

    /**
     * Radial ending shape for a {@code w x h} box (CSS Images 3 §3.2.2), box-relative: {@code {cx, cy, rx, ry}}
     * (rx == ry for a circle). Stop positions resolve along the horizontal gradient ray of length {@code rx}.
     */
    public float[] radialShape(float w, float h) {
        float cx = radialCenterX.resolveOrZero(w), cy = radialCenterY.resolveOrZero(h);
        float minX = Math.min(Math.abs(cx), Math.abs(w - cx)), maxX = Math.max(Math.abs(cx), Math.abs(w - cx));
        float minY = Math.min(Math.abs(cy), Math.abs(h - cy)), maxY = Math.max(Math.abs(cy), Math.abs(h - cy));
        float rx, ry;
        float root2 = (float) Math.sqrt(2);
        switch (radialExtent) {
            case EXT_EXPLICIT:
                rx = Math.max(0f, radialSizeX.resolveOrZero(w));
                ry = radialCircle || radialSizeY == null ? rx : Math.max(0f, radialSizeY.resolveOrZero(h));
                break;
            case EXT_CLOSEST_SIDE:
                if (radialCircle) rx = ry = Math.min(minX, minY);
                else { rx = minX; ry = minY; }
                break;
            case EXT_FARTHEST_SIDE:
                if (radialCircle) rx = ry = Math.max(maxX, maxY);
                else { rx = maxX; ry = maxY; }
                break;
            case EXT_CLOSEST_CORNER:
                if (radialCircle) rx = ry = (float) Math.hypot(minX, minY);
                else { rx = minX * root2; ry = minY * root2; }
                break;
            default: // farthest-corner
                if (radialCircle) rx = ry = (float) Math.hypot(maxX, maxY);
                else { rx = maxX * root2; ry = maxY * root2; }
                break;
        }
        return new float[] {cx, cy, rx, ry};
    }

    /** Stop offsets 0..1 for a gradient line of {@code lineLength} px (CSS fix-up of auto/out-of-order stops). */
    public float[] offsets(float lineLength) {
        int n = colors.length;
        float[] p = new float[n];
        boolean[] set = new boolean[n];
        for (int i = 0; i < n; i++) {
            CssLength l = positions[i];
            if (l != null) {
                float v = l.resolve(lineLength);
                if (!Float.isNaN(v) && lineLength > 0) {
                    p[i] = v / lineLength;
                    set[i] = true;
                }
            }
        }
        if (!set[0]) { p[0] = 0; set[0] = true; }
        if (!set[n - 1]) { p[n - 1] = Math.max(1, maxSet(p, set)); set[n - 1] = true; }
        float run = p[0];
        for (int i = 1; i < n; i++) if (set[i]) { if (p[i] < run) p[i] = run; run = p[i]; }
        for (int i = 1; i < n; ) {
            if (set[i]) { i++; continue; }
            int j = i;
            while (!set[j]) j++;
            float a = p[i - 1], b = p[j];
            for (int k = i; k < j; k++) p[k] = a + (b - a) * (k - i + 1) / (j - i + 1);
            i = j;
        }
        return p;
    }

    private static float maxSet(float[] p, boolean[] set) {
        float m = 0;
        for (int i = 0; i < p.length; i++) if (set[i]) m = Math.max(m, p[i]);
        return m;
    }

    /** Resolved colour stops ready for a platform shader: ascending positions inside [0, 1]. */
    public static final class Stops {
        public final int[] colors;
        public final float[] positions;

        Stops(int[] colors, float[] positions) {
            this.colors = colors;
            this.positions = positions;
        }
    }

    /**
     * Multi-stop resolution for a gradient line of {@code lineLength} px: the CSS fix-up of {@link #offsets}
     * (unpositioned stops evenly distributed, positions clamped monotone), then stops outside [0, 1] are cut at
     * the line ends with the colour interpolated there, so platform shaders (which require 0..1) paint exactly the
     * CSS colour line, and CLAMP extends the end colours.
     */
    public Stops resolveStops(float lineLength) {
        float[] p = offsets(lineLength);
        int[] c = argb();
        List<Integer> oc = new ArrayList<Integer>();
        List<Float> op = new ArrayList<Float>();
        int n = p.length;
        if (p[0] > 0f) { oc.add(c[0]); op.add(0f); }
        for (int i = 0; i < n; i++) {
            if (p[i] < 0f) {
                if (i + 1 < n && p[i + 1] > 0f) { oc.add(lerp(c[i], c[i + 1], (0f - p[i]) / (p[i + 1] - p[i]))); op.add(0f); }
                else if (i + 1 == n) { oc.add(c[i]); op.add(0f); }
                continue;
            }
            if (p[i] > 1f) {
                if (i > 0 && p[i - 1] < 1f) { oc.add(lerp(c[i - 1], c[i], (1f - p[i - 1]) / (p[i] - p[i - 1]))); op.add(1f); }
                else if (i == 0) { oc.add(c[i]); op.add(1f); }
                break;
            }
            oc.add(c[i]);
            op.add(p[i]);
        }
        if (op.get(op.size() - 1) < 1f) { oc.add(oc.get(oc.size() - 1)); op.add(1f); }
        if (op.size() == 1) { oc.add(oc.get(0)); op.add(1f); }
        int[] rc = new int[oc.size()];
        float[] rp = new float[op.size()];
        for (int i = 0; i < rc.length; i++) { rc[i] = oc.get(i); rp[i] = op.get(i); }
        return new Stops(rc, rp);
    }

    static int lerp(int c0, int c1, float t) {
        float u = Math.max(0f, Math.min(1f, Float.isNaN(t) ? 0f : t));
        int out = 0;
        for (int sh = 0; sh <= 24; sh += 8) {
            int a = (c0 >>> sh) & 0xff, b = (c1 >>> sh) & 0xff;
            out |= (Math.round(a + (b - a) * u) & 0xff) << sh;
        }
        return out;
    }

    /** Parses one gradient function token; null if invalid or unsupported (repeating-*, conic). */
    public static CssGradient parse(String tok, OracleCssParse.UnitContext c) {
        String fn = CssParse.functionName(tok);
        if (fn == null || !(fn.equals("linear-gradient") || fn.equals("radial-gradient"))) return null;
        List<String> args = CssParse.splitTopLevel(CssParse.functionArgs(tok), ',');
        if (args.isEmpty()) return null;
        int type = fn.equals("linear-gradient") ? LINEAR : RADIAL;
        float angle = 180;
        int cx = 0, cy = 0;
        boolean radialCircle = false;
        int extent = EXT_FARTHEST_CORNER;
        List<CssLength> sizes = new ArrayList<CssLength>();
        CssLength rcx = CssLength.percent(50), rcy = CssLength.percent(50);
        int first = 0;
        String head = CssParse.lower(args.get(0).trim());
        if (type == LINEAR) {
            float a = CssParse.angleDeg(head);
            if (!Float.isNaN(a) && !head.isEmpty() && !Character.isLetter(head.charAt(0))) {
                angle = a;
                first = 1;
            } else if (head.startsWith("to ")) {
                for (String w : CssParse.splitSpaces(head.substring(3))) {
                    if (w.equals("left")) cx = -1;
                    else if (w.equals("right")) cx = 1;
                    else if (w.equals("top")) cy = -1;
                    else if (w.equals("bottom")) cy = 1;
                    else return null;
                }
                if (cx == 0 && cy == 0) return null;
                first = 1;
            }
        } else {
            List<String> headParts = CssParse.splitSpaces(head);
            if (!headParts.isEmpty() && CssColor.parse(headParts.get(0)) == CssColor.INVALID) {
                first = 1;
                int atIdx = headParts.indexOf("at");
                List<String> shapePart = atIdx < 0 ? headParts : headParts.subList(0, atIdx);
                int lenCount = 0;
                for (String sp : shapePart) {
                    if (sp.equals("circle")) radialCircle = true;
                    else if (sp.equals("ellipse")) radialCircle = false;
                    else if (sp.equals("closest-side")) extent = EXT_CLOSEST_SIDE;
                    else if (sp.equals("farthest-side")) extent = EXT_FARTHEST_SIDE;
                    else if (sp.equals("closest-corner")) extent = EXT_CLOSEST_CORNER;
                    else if (sp.equals("farthest-corner")) extent = EXT_FARTHEST_CORNER;
                    else if (OracleCssParse.length(sp, c, true, false) != null) {
                        lenCount++;
                        sizes.add(OracleCssParse.length(sp, c, true, false));
                    } else {
                        return null;
                    }
                }
                if (lenCount == 1 && !shapePart.contains("ellipse")) radialCircle = true;
                if (lenCount > 2 || (lenCount == 2 && radialCircle) || (lenCount == 1 && !radialCircle)) return null;
                if (lenCount > 0) extent = EXT_EXPLICIT;
                if (atIdx >= 0) {
                    List<String> posPart = headParts.subList(atIdx + 1, headParts.size());
                    CssLength[] parsedPos = parsePosition2D(posPart, c);
                    if (parsedPos == null) return null;
                    rcx = parsedPos[0];
                    rcy = parsedPos[1];
                }
            }
        }
        List<Long> colors = new ArrayList<Long>();
        List<CssLength> pos = new ArrayList<CssLength>();
        for (int i = first; i < args.size(); i++) {
            List<String> parts = CssParse.splitSpaces(args.get(i));
            if (parts.isEmpty()) return null;
            long col = CssColor.parse(parts.get(0));
            if (col == CssColor.INVALID) {
                if (parts.size() == 1 && OracleCssParse.length(parts.get(0), c, true, true) != null) continue; // color hint
                return null;
            }
            if (parts.size() == 1) {
                colors.add(col);
                pos.add(null);
            } else {
                for (int k = 1; k < parts.size() && k <= 2; k++) {
                    CssLength l = OracleCssParse.length(parts.get(k), c, true, true);
                    if (l == null) return null;
                    colors.add(col);
                    pos.add(l);
                }
                if (parts.size() > 3) return null;
            }
        }
        if (colors.size() < 2) {
            if (colors.size() == 1) { colors.add(colors.get(0)); pos.add(null); }
            else return null;
        }
        long[] cs = new long[colors.size()];
        for (int i = 0; i < cs.length; i++) cs[i] = colors.get(i);
        return new CssGradient(type, angle, cx, cy, radialCircle, rcx, rcy, cs, pos.toArray(new CssLength[0]), extent,
                sizes.isEmpty() ? null : sizes.get(0), sizes.size() > 1 ? sizes.get(1) : null);
    }

    private static CssLength[] parsePosition2D(List<String> p, OracleCssParse.UnitContext c) {
        if (p.isEmpty() || p.size() > 2) return null;
        if (p.size() == 1) {
            String a = p.get(0);
            if (a.equals("center")) return new CssLength[] {CssLength.percent(50), CssLength.percent(50)};
            if (a.equals("left")) return new CssLength[] {CssLength.percent(0), CssLength.percent(50)};
            if (a.equals("right")) return new CssLength[] {CssLength.percent(100), CssLength.percent(50)};
            if (a.equals("top")) return new CssLength[] {CssLength.percent(50), CssLength.percent(0)};
            if (a.equals("bottom")) return new CssLength[] {CssLength.percent(50), CssLength.percent(100)};
            CssLength lx = OracleCssParse.length(a, c, true, true);
            return lx == null ? null : new CssLength[] {lx, CssLength.percent(50)};
        }
        String a = p.get(0), b = p.get(1);
        if ((a.equals("top") || a.equals("bottom")) && (b.equals("left") || b.equals("right") || b.equals("center"))) {
            String tmp = a; a = b; b = tmp;
        }
        CssLength lx = posAxis(a, true, c);
        CssLength ly = posAxis(b, false, c);
        return lx == null || ly == null ? null : new CssLength[] {lx, ly};
    }

    private static CssLength posAxis(String tok, boolean horiz, OracleCssParse.UnitContext c) {
        if (tok.equals("center")) return CssLength.percent(50);
        if (horiz && tok.equals("left")) return CssLength.percent(0);
        if (horiz && tok.equals("right")) return CssLength.percent(100);
        if (!horiz && tok.equals("top")) return CssLength.percent(0);
        if (!horiz && tok.equals("bottom")) return CssLength.percent(100);
        return OracleCssParse.length(tok, c, true, true);
    }

    @Override
    public boolean equals(Object o) {
        if (!(o instanceof CssGradient)) return false;
        CssGradient g = (CssGradient) o;
        if (g.type != type || g.angleDeg != angleDeg || g.cornerX != cornerX || g.cornerY != cornerY
                || g.radialCircle != radialCircle || !g.radialCenterX.equals(radialCenterX)
                || !g.radialCenterY.equals(radialCenterY) || g.radialExtent != radialExtent
                || !ComputedStyle.eq(g.radialSizeX, radialSizeX) || !ComputedStyle.eq(g.radialSizeY, radialSizeY)) return false;
        if (!java.util.Arrays.equals(g.colors, colors) || g.positions.length != positions.length) return false;
        for (int i = 0; i < positions.length; i++) {
            if (positions[i] == null ? g.positions[i] != null : !positions[i].equals(g.positions[i])) return false;
        }
        return true;
    }

    @Override
    public int hashCode() { return java.util.Arrays.hashCode(colors) * 31 + Float.floatToIntBits(angleDeg) + type; }
}
