package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Pure 2D CSS {@code transform} list ({@code translate}, {@code translateX}, {@code translateY}, {@code translate3d},
 * {@code scale}, {@code scaleX}, {@code scaleY}, {@code scale3d}, {@code rotate}, {@code rotateZ}).
 * Percentage translations resolve against the element's border-box width / height (CSS Transforms 1 §6).
 * No {@code android.*} imports so host JVM layout & cascade suites exercise identical transform math.
 */
public final class CssTransform {
    public static final int OP_TRANSLATE = 1, OP_SCALE = 2, OP_ROTATE = 3;

    public static final class Op {
        public final int kind;
        public final CssLength tx, ty;
        public final float sx, sy, deg;

        private Op(int kind, CssLength tx, CssLength ty, float sx, float sy, float deg) {
            this.kind = kind;
            this.tx = tx;
            this.ty = ty;
            this.sx = sx;
            this.sy = sy;
            this.deg = deg;
        }

        public static Op translate(CssLength x, CssLength y) {
            return new Op(OP_TRANSLATE, x, y, 1f, 1f, 0f);
        }

        public static Op scale(float sx, float sy) {
            return new Op(OP_SCALE, CssLength.ZERO, CssLength.ZERO, sx, sy, 0f);
        }

        public static Op rotate(float deg) {
            return new Op(OP_ROTATE, CssLength.ZERO, CssLength.ZERO, 1f, 1f, deg);
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Op)) return false;
            Op x = (Op) o;
            return kind == x.kind && tx.equals(x.tx) && ty.equals(x.ty)
                    && Float.compare(sx, x.sx) == 0 && Float.compare(sy, x.sy) == 0 && Float.compare(deg, x.deg) == 0;
        }

        @Override
        public int hashCode() {
            int h = kind * 31 + tx.hashCode();
            h = h * 31 + ty.hashCode();
            h = h * 31 + Float.floatToIntBits(sx);
            h = h * 31 + Float.floatToIntBits(sy);
            return h * 31 + Float.floatToIntBits(deg);
        }
    }

    public static final CssTransform NONE = new CssTransform(new Op[0]);

    public final Op[] ops;

    public CssTransform(Op[] ops) {
        this.ops = ops;
    }

    /** Individual 2D transform property, or null for unsupported 3D axes/components. */
    public static CssTransform parseIndividual(String property, String raw, OracleCssParse.UnitContext ctx) {
        if (CssParse.lower(raw.trim()).equals("none")) return NONE;
        List<String> p = CssParse.splitSpaces(raw);
        if (property.equals("rotate")) {
            if (p.size() == 1) return parse("rotate(" + p.get(0) + ")", ctx);
            if (p.size() == 2 && p.get(0).equals("z")) return parse("rotate(" + p.get(1) + ")", ctx);
            return null;
        }
        if ((!property.equals("translate") && !property.equals("scale")) || p.isEmpty() || p.size() > 2) return null;
        return parse(property + "(" + (p.get(0) + (p.size() == 2 ? "," + p.get(1) : "")) + ")", ctx);
    }

    public static CssTransform compose(CssTransform translate, CssTransform rotate, CssTransform scale, CssTransform list) {
        List<Op> result = new ArrayList<Op>();
        for (CssTransform t : new CssTransform[] {translate, rotate, scale, list}) result.addAll(Arrays.asList(t.ops));
        return new CssTransform(result.toArray(new Op[0]));
    }

    public boolean isIdentity() { return ops.length == 0; }

    /** Resolved {translateXDp, translateYDp, scaleX, scaleY, rotateDeg} for a box of {@code boxW x boxH} dp. */
    public float[] resolve(float boxW, float boxH) {
        return resolve(boxW, boxH, 16f, 0f, 0f);
    }

    public float[] resolve(float boxW, float boxH, float fontSizePx, float vw, float vh) {
        float tx = 0f, ty = 0f, sx = 1f, sy = 1f, rot = 0f;
        for (Op op : ops) {
            switch (op.kind) {
                case OP_TRANSLATE: {
                    float rx = op.tx.resolve(boxW, fontSizePx, vw, vh);
                    float ry = op.ty.resolve(boxH, fontSizePx, vw, vh);
                    if (!Float.isNaN(rx)) tx += rx;
                    if (!Float.isNaN(ry)) ty += ry;
                    break;
                }
                case OP_SCALE:
                    sx *= op.sx;
                    sy *= op.sy;
                    break;
                case OP_ROTATE:
                    rot += op.deg;
                    break;
                default:
                    break;
            }
        }
        return new float[] {tx, ty, sx, sy, rot};
    }

    public static CssTransform parse(String raw, OracleCssParse.UnitContext ctx) {
        String v = raw.trim();
        if (v.isEmpty()) return null;
        if (CssParse.lower(v).equals("none")) return NONE;
        List<String> tokens = CssParse.splitSpaces(v);
        if (tokens.isEmpty()) return null;
        List<Op> out = new ArrayList<Op>(tokens.size());
        for (String tok : tokens) {
            String fn = CssParse.functionName(tok);
            if (fn == null) return null;
            List<String> args = CssParse.splitTopLevel(CssParse.functionArgs(tok), ',');
            switch (fn) {
                case "translate": {
                    if (args.size() < 1 || args.size() > 2) return null;
                    CssLength lx = OracleCssParse.length(args.get(0), ctx, true, true);
                    CssLength ly = args.size() == 2 ? OracleCssParse.length(args.get(1), ctx, true, true) : CssLength.ZERO;
                    if (lx == null || ly == null) return null;
                    out.add(Op.translate(lx, ly));
                    break;
                }
                case "translatex": {
                    if (args.size() != 1) return null;
                    CssLength lx = OracleCssParse.length(args.get(0), ctx, true, true);
                    if (lx == null) return null;
                    out.add(Op.translate(lx, CssLength.ZERO));
                    break;
                }
                case "translatey": {
                    if (args.size() != 1) return null;
                    CssLength ly = OracleCssParse.length(args.get(0), ctx, true, true);
                    if (ly == null) return null;
                    out.add(Op.translate(CssLength.ZERO, ly));
                    break;
                }
                case "translate3d": {
                    if (args.size() != 3) return null;
                    CssLength lx = OracleCssParse.length(args.get(0), ctx, true, true);
                    CssLength ly = OracleCssParse.length(args.get(1), ctx, true, true);
                    CssLength lz = OracleCssParse.length(args.get(2), ctx, false, true);
                    if (lx == null || ly == null || lz == null) return null;
                    out.add(Op.translate(lx, ly));
                    break;
                }
                case "scale": {
                    if (args.size() < 1 || args.size() > 2) return null;
                    float sx = scaleArg(args.get(0));
                    float sy = args.size() == 2 ? scaleArg(args.get(1)) : sx;
                    if (Float.isNaN(sx) || Float.isNaN(sy)) return null;
                    out.add(Op.scale(sx, sy));
                    break;
                }
                case "scalex": {
                    if (args.size() != 1) return null;
                    float sx = scaleArg(args.get(0));
                    if (Float.isNaN(sx)) return null;
                    out.add(Op.scale(sx, 1f));
                    break;
                }
                case "scaley": {
                    if (args.size() != 1) return null;
                    float sy = scaleArg(args.get(0));
                    if (Float.isNaN(sy)) return null;
                    out.add(Op.scale(1f, sy));
                    break;
                }
                case "scale3d": {
                    if (args.size() != 3) return null;
                    float sx = scaleArg(args.get(0)), sy = scaleArg(args.get(1)), sz = scaleArg(args.get(2));
                    if (Float.isNaN(sx) || Float.isNaN(sy) || Float.isNaN(sz)) return null;
                    out.add(Op.scale(sx, sy));
                    break;
                }
                case "rotate": case "rotatez": {
                    if (args.size() != 1) return null;
                    float deg = CssParse.angleDeg(args.get(0));
                    if (Float.isNaN(deg)) return null;
                    out.add(Op.rotate(deg));
                    break;
                }
                default:
                    return null;
            }
        }
        return out.isEmpty() ? NONE : new CssTransform(out.toArray(new Op[0]));
    }

    private static float scaleArg(String raw) {
        String s = raw.trim();
        if (s.endsWith("%")) {
            double p = CssParse.number(s.substring(0, s.length() - 1).trim());
            return !Double.isFinite(p) || Math.abs(p / 100.0) > Float.MAX_VALUE ? Float.NaN : (float) (p / 100.0);
        }
        double n = CssMathEvaluator.evaluateNumber(s);
        return Double.isNaN(n) ? Float.NaN : (float) n;
    }

    @Override
    public boolean equals(Object o) {
        return this == o || (o instanceof CssTransform && Arrays.equals(ops, ((CssTransform) o).ops));
    }

    @Override
    public int hashCode() { return Arrays.hashCode(ops); }
}
