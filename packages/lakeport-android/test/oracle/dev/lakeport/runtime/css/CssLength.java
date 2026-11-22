package dev.lakeport.runtime.css;

/**
 * A computed length: {@code px + pct% of a basis}, an arbitrary {@link CssMathEvaluator.Expr} AST
 * ({@code calc()/min()/max()/clamp()} with nested expressions and relative/viewport units), or a sizing keyword.
 * CSS px == Android dp. Percentages are resolved at layout time against the containing block; an indefinite basis
 * makes a percentage-bearing length indefinite.
 */
public final class CssLength {
    public static final int AUTO = 0, VALUE = 1, NONE = 2, MIN_CONTENT = 3, MAX_CONTENT = 4, FIT_CONTENT = 5, CONTENT = 6;
    public static final int KIND_EXPR = VALUE;
    static final int FN_NONE = 0, FN_MIN = 1, FN_MAX = 2, FN_CLAMP = 3, FN_EXPR = 4;

    public final int kind;
    public final float px, pct;
    final int fn;
    final CssLength[] args;
    public final CssMathEvaluator.Expr expr;
    final float defaultEm, defaultRem, defaultVw, defaultVh;

    public static final CssLength AUTO_LENGTH = new CssLength(AUTO, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength NONE_LENGTH = new CssLength(NONE, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength ZERO = new CssLength(VALUE, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength MIN_CONTENT_LENGTH = new CssLength(MIN_CONTENT, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength MAX_CONTENT_LENGTH = new CssLength(MAX_CONTENT, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength FIT_CONTENT_LENGTH = new CssLength(FIT_CONTENT, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    public static final CssLength CONTENT_LENGTH = new CssLength(CONTENT, 0, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);

    private CssLength(int kind, float px, float pct, int fn, CssLength[] args, CssMathEvaluator.Expr expr,
            float defaultEm, float defaultRem, float defaultVw, float defaultVh) {
        this.kind = kind;
        this.px = px;
        this.pct = pct;
        this.fn = fn;
        this.args = args;
        this.expr = expr;
        this.defaultEm = defaultEm;
        this.defaultRem = defaultRem;
        this.defaultVw = defaultVw;
        this.defaultVh = defaultVh;
    }

    public static CssLength px(float px) {
        return px == 0 ? ZERO : new CssLength(VALUE, px, 0, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    }

    public static CssLength percent(float pct) {
        return new CssLength(VALUE, 0, pct, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    }

    public static CssLength linear(float px, float pct) {
        return px == 0 && pct == 0 ? ZERO : new CssLength(VALUE, px, pct, FN_NONE, null, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    }

    static CssLength function(int fn, CssLength[] args) {
        return new CssLength(VALUE, 0, 0, fn, args, null, 16f, OracleCssParse.REM_DP, 1000f, 1000f);
    }

    /** Wraps a parsed {@link CssMathEvaluator.Expr} with optional computed-time {@link OracleCssParse.UnitContext} defaults. */
    public static CssLength fromExpr(CssMathEvaluator.Expr e, OracleCssParse.UnitContext ctx) {
        if (e == null || !e.isLengthCompatible()) return null;
        float em = ctx != null ? ctx.em : 16f;
        float rem = ctx != null ? ctx.rem : OracleCssParse.REM_DP;
        float vw = ctx != null ? ctx.vw * 100f : 1000f;
        float vh = ctx != null ? ctx.vh * 100f : 1000f;
        if (!e.hasNonLinearPercent()) {
            double p0 = e.eval(0.0, em, rem, vw, vh);
            double p100 = e.dependsOnPercent() ? e.eval(100.0, em, rem, vw, vh) : p0;
            if (Double.isNaN(p0) || Double.isNaN(p100)) return null;
            float pxVal = (float) p0;
            float pctVal = e.dependsOnPercent() ? (float) (p100 - p0) : 0f;
            if (!e.dependsOnContextUnits()) {
                return linear(pxVal, pctVal);
            }
            return new CssLength(VALUE, pxVal, pctVal, FN_NONE, null, e, em, rem, vw, vh);
        }
        return new CssLength(VALUE, 0f, 0f, FN_EXPR, null, e, em, rem, vw, vh);
    }

    /** Parses a standalone length/keyword/math expression (e.g. {@code calc(...)}, {@code clamp(...)}, {@code auto}). */
    public static CssLength parse(String raw) {
        if (raw == null) return null;
        String l = CssParse.lower(raw.trim());
        switch (l) {
            case "": return null;
            case "auto": return AUTO_LENGTH;
            case "none": return NONE_LENGTH;
            case "min-content": return MIN_CONTENT_LENGTH;
            case "max-content": return MAX_CONTENT_LENGTH;
            case "fit-content": return FIT_CONTENT_LENGTH;
            case "content": return CONTENT_LENGTH;
            default: break;
        }
        if (l.startsWith("fit-content(")) return FIT_CONTENT_LENGTH;
        CssMathEvaluator.Expr e = CssMathEvaluator.parse(raw);
        return fromExpr(e, null);
    }

    /** Parses a length/keyword/math expression after substituting {@code var(--...)} via {@code vars}. */
    public static CssLength parse(String raw, ValueParser.Lookup vars) {
        if (raw == null) return null;
        String sub = vars != null && ValueParser.hasVar(raw) ? ValueParser.substitute(raw, vars) : raw;
        return sub == null ? null : parse(sub);
    }

    /** Freezes {@code em}-relative units at {@code emPx} when inherited onto a child with a different font-size. */
    CssLength bindInheritedEm(float parentEmPx) {
        if (expr == null || !expr.dependsOnContextUnits()) return this;
        if (fn == FN_NONE) {
            // Re-evaluate at current defaultVw/defaultVh with parentEmPx; only vw/vh would still vary if viewport changes,
            // and in a single cascade pass viewport is constant across parent and child.
            return linear(px, pct);
        }
        CssMathEvaluator.Expr bound = CssMathEvaluator.bindEm(expr, parentEmPx);
        return new CssLength(kind, px, pct, fn, args, bound, parentEmPx, defaultRem, defaultVw, defaultVh);
    }

    public boolean isAuto() { return kind == AUTO; }

    public boolean isNone() { return kind == NONE; }

    /** A length value (possibly percentage-bearing), not a keyword. */
    public boolean isValue() { return kind == VALUE; }

    public boolean dependsOnBasis() {
        if (kind != VALUE) return false;
        if (fn == FN_EXPR) return expr.dependsOnPercent();
        if (fn == FN_NONE) return pct != 0 || (expr != null && expr.dependsOnPercent());
        for (CssLength a : args) if (a.dependsOnBasis()) return true;
        return false;
    }

    /** True when the value resolves without a basis (no percentage). */
    public boolean isAbsolute() { return kind == VALUE && !dependsOnBasis(); }

    /** Resolved px for a VALUE using parse-time unit defaults; NaN for keywords or indefinite percentage basis. */
    public float resolve(float basis) {
        if (kind != VALUE) return Float.NaN;
        if (fn == FN_EXPR) {
            return (float) expr.eval(basis, defaultEm, defaultRem, defaultVw, defaultVh);
        }
        if (fn == FN_NONE) {
            if (pct == 0) return px;
            if (Float.isNaN(basis)) return Float.NaN;
            return px + pct * basis / 100f;
        }
        float a = args[0].resolve(basis);
        if (fn == FN_CLAMP) {
            float v = args[1].resolve(basis), b = args[2].resolve(basis);
            if (Float.isNaN(a) || Float.isNaN(v) || Float.isNaN(b)) return Float.NaN;
            return Math.max(a, Math.min(v, b));
        }
        for (int i = 1; i < args.length; i++) {
            float x = args[i].resolve(basis);
            if (Float.isNaN(a) || Float.isNaN(x)) return Float.NaN;
            a = fn == FN_MIN ? Math.min(a, x) : Math.max(a, x);
        }
        return a;
    }

    /**
     * Resolved px for a VALUE against explicit {@code (percentBasisPx, fontSizePx, viewportW, viewportH)};
     * returns {@code Float.NaN} for keywords or when a percentage meets an indefinite ({@code NaN}) basis.
     */
    public float resolve(float percentBasisPx, float fontSizePx, float viewportW, float viewportH) {
        if (kind != VALUE) return Float.NaN;
        if (expr != null) {
            return (float) expr.eval(percentBasisPx, fontSizePx, defaultRem, viewportW, viewportH);
        }
        if (fn == FN_NONE) {
            if (pct == 0) return px;
            if (Float.isNaN(percentBasisPx)) return Float.NaN;
            return px + pct * percentBasisPx / 100f;
        }
        float a = args[0].resolve(percentBasisPx, fontSizePx, viewportW, viewportH);
        if (fn == FN_CLAMP) {
            float v = args[1].resolve(percentBasisPx, fontSizePx, viewportW, viewportH);
            float b = args[2].resolve(percentBasisPx, fontSizePx, viewportW, viewportH);
            if (Float.isNaN(a) || Float.isNaN(v) || Float.isNaN(b)) return Float.NaN;
            return Math.max(a, Math.min(v, b));
        }
        for (int i = 1; i < args.length; i++) {
            float x = args[i].resolve(percentBasisPx, fontSizePx, viewportW, viewportH);
            if (Float.isNaN(a) || Float.isNaN(x)) return Float.NaN;
            a = fn == FN_MIN ? Math.min(a, x) : Math.max(a, x);
        }
        return a;
    }

    /** Resolve treating an indefinite percentage basis as 0 (used for padding/margins/borders of intrinsic sizes). */
    public float resolveOrZero(float basis) {
        float v = resolve(Float.isNaN(basis) ? 0f : basis);
        return Float.isNaN(v) ? 0f : v;
    }

    public float resolveOrZero(float percentBasisPx, float fontSizePx, float viewportW, float viewportH) {
        float v = resolve(Float.isNaN(percentBasisPx) ? 0f : percentBasisPx, fontSizePx, viewportW, viewportH);
        return Float.isNaN(v) ? 0f : v;
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (!(o instanceof CssLength)) return false;
        CssLength l = (CssLength) o;
        if (kind != l.kind || px != l.px || pct != l.pct || fn != l.fn) return false;
        if (fn == FN_EXPR) return expr.equals(l.expr) && defaultRem == l.defaultRem;
        if (expr != null && l.expr != null && defaultRem != l.defaultRem) return false;
        if (args == null || l.args == null) return args == l.args;
        if (args.length != l.args.length) return false;
        for (int i = 0; i < args.length; i++) if (!args[i].equals(l.args[i])) return false;
        return true;
    }

    @Override
    public int hashCode() {
        int h = kind * 31 + Float.floatToIntBits(px) * 17 + Float.floatToIntBits(pct) + fn;
        return fn == FN_EXPR && expr != null ? h * 31 + expr.hashCode() : h;
    }

    @Override
    public String toString() {
        switch (kind) {
            case AUTO: return "auto";
            case NONE: return "none";
            case MIN_CONTENT: return "min-content";
            case MAX_CONTENT: return "max-content";
            case FIT_CONTENT: return "fit-content";
            case CONTENT: return "content";
            default: break;
        }
        if (fn == FN_EXPR) return expr.toString();
        if (fn != FN_NONE) {
            StringBuilder b = new StringBuilder(fn == FN_MIN ? "min(" : fn == FN_MAX ? "max(" : "clamp(");
            for (int i = 0; i < args.length; i++) b.append(i > 0 ? ", " : "").append(args[i]);
            return b.append(')').toString();
        }
        if (pct == 0) return trim(px) + "px";
        if (px == 0) return trim(pct) + "%";
        return "calc(" + trim(px) + "px + " + trim(pct) + "%)";
    }

    static String trim(float f) {
        if (f == Math.rint(f)) return String.valueOf((long) f);
        return String.valueOf(f);
    }
}
