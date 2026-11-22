package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.List;

/**
 * One {@code box-shadow} layer (px). Native mapping: the outer (non-inset) layers become an Android elevation
 * ({@link #elevationDp}) with the strongest layer alpha as the shadow color; inset layers are not drawn.
 */
public final class CssShadow {
    public final float x, y, blur, spread;
    public final long color; // may be CssColor.CURRENT until computed
    public final boolean inset;

    CssShadow(float x, float y, float blur, float spread, long color, boolean inset) {
        this.x = x;
        this.y = y;
        this.blur = blur;
        this.spread = spread;
        this.color = color;
        this.inset = inset;
    }

    CssShadow withColor(long c) { return new CssShadow(x, y, blur, spread, c, inset); }

    /** {@code none} -> empty list; null if invalid. Default color is currentColor. */
    public static List<CssShadow> parseList(String raw, OracleCssParse.UnitContext c) {
        List<CssShadow> out = new ArrayList<CssShadow>();
        String v = raw.trim();
        if (CssParse.lower(v).equals("none")) return out;
        for (String layer : CssParse.splitTopLevel(v, ',')) {
            boolean inset = false;
            long color = CssColor.CURRENT;
            boolean colorSet = false;
            List<Float> lens = new ArrayList<Float>();
            for (String t : CssParse.splitSpaces(layer)) {
                if (CssParse.lower(t).equals("inset")) {
                    if (inset) return null;
                    inset = true;
                    continue;
                }
                CssLength l = OracleCssParse.length(t, c, false, true);
                if (l != null && l.isAbsolute()) {
                    lens.add(l.resolve(0));
                    continue;
                }
                long col = CssColor.parse(t);
                if (col == CssColor.INVALID || colorSet) return null;
                color = col;
                colorSet = true;
            }
            if (lens.size() < 2 || lens.size() > 4) return null;
            float blur = lens.size() > 2 ? lens.get(2) : 0, spread = lens.size() > 3 ? lens.get(3) : 0;
            if (blur < 0) return null;
            out.add(new CssShadow(lens.get(0), lens.get(1), blur, spread, color, inset));
        }
        return out;
    }

    /**
     * Elevation approximation: Android's key light sits above the screen, so a CSS shadow of offset y and blur b
     * maps to elevation ~ (y + b / 2) / 2 (Material's 1dp..24dp shadow ramp), capped at 24dp.
     */
    public static float elevationDp(List<CssShadow> layers) {
        float e = 0;
        if (layers == null) return 0;
        for (CssShadow s : layers) {
            if (s.inset || CssColor.argb(s.color) >>> 24 == 0) continue;
            e = Math.max(e, (Math.max(0, s.y) + s.blur / 2f + Math.max(0, s.spread)) / 2f);
        }
        return Math.min(24f, e);
    }

    /** Strongest non-inset layer color (shadow tint for API 28+), or 0. */
    public static int shadowColor(List<CssShadow> layers) {
        int best = 0, alpha = -1;
        if (layers == null) return 0;
        for (CssShadow s : layers) {
            int a = CssColor.argb(s.color) >>> 24;
            if (!s.inset && a > alpha) {
                alpha = a;
                best = CssColor.argb(s.color);
            }
        }
        return best;
    }

    @Override
    public boolean equals(Object o) {
        if (!(o instanceof CssShadow)) return false;
        CssShadow s = (CssShadow) o;
        return s.x == x && s.y == y && s.blur == blur && s.spread == spread && s.color == color && s.inset == inset;
    }

    @Override
    public int hashCode() { return Float.floatToIntBits(y) * 31 + Float.floatToIntBits(blur) + (int) color; }
}
