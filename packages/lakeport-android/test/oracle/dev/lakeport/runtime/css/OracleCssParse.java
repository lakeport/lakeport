package dev.lakeport.runtime.css;
import java.util.*;
import static dev.lakeport.runtime.css.CssParse.*;
/** Independent legacy length evaluation oracle; paint tokenization stays production-owned. */
public final class OracleCssParse {
    public static final float REM_DP = 16f;

    /** Unit resolution context for one property computation. */
    public static final class UnitContext {
        public final float em, rem, vw, vh;

        public UnitContext(float em, float viewportWidth, float viewportHeight) {
            this(em, REM_DP, viewportWidth, viewportHeight);
        }

        public UnitContext(float em, float rem, float viewportWidth, float viewportHeight) {
            this.em = em;
            this.rem = rem;
            this.vw = viewportWidth / 100f;
            this.vh = viewportHeight / 100f;
        }

        /** Validation-only context (unit types never depend on it). */
        public static final UnitContext NEUTRAL = new UnitContext(16f, REM_DP, 1000f, 1000f);
    }

    static double unitPx(String unit, UnitContext c) {
        switch (unit) {
            case "px": return 1;
            case "rem": return c.rem;
            case "em": return c.em;
            case "ex": case "ch": return c.em * 0.5;
            case "lh": return c.em * 1.2;
            case "rlh": return c.rem * 1.2;
            case "vw": case "svw": case "lvw": case "dvw": return c.vw;
            case "vh": case "svh": case "lvh": case "dvh": return c.vh;
            case "vmin": return Math.min(c.vw, c.vh);
            case "vmax": return Math.max(c.vw, c.vh);
            case "pt": return 96.0 / 72.0;
            case "pc": return 16;
            case "in": return 96;
            case "cm": return 96 / 2.54;
            case "mm": return 96 / 25.4;
            case "q": return 96 / 101.6;
            default: return Double.NaN;
        }
    }

    /**
     * A length-percentage token ({@code 12px}, {@code 1.5rem}, {@code 50%}, unitless {@code 0}, {@code calc(...)},
     * {@code min/max/clamp(...)}); null when invalid. Negative values are rejected unless {@code allowNegative}.
     */
    public static CssLength length(String tok, UnitContext c, boolean allowPercent, boolean allowNegative) {
        if (tok == null) return null;
        String t = tok.trim();
        if (t.isEmpty()) return null;
        String fn = functionName(t);
        CssLength out;
        if (fn != null) {
            if (!fn.equals("calc") && !fn.equals("min") && !fn.equals("max") && !fn.equals("clamp")) return null;
            CssMathEvaluator.Expr expr = CssMathEvaluator.parse(t);
            if (expr == null) return null;
            if (expr.isNumber()) {
                double n = expr.eval(0, c.em, c.rem, c.vw * 100.0, c.vh * 100.0);
                return n == 0.0 ? CssLength.ZERO : null;
            }
            if (!allowPercent && expr.dependsOnPercent()) return null;
            out = CssLength.fromExpr(expr, c);
            if (out == null) return null;
        } else {
            String l = lower(t);
            int[] end = {0};
            double n = scanNumber(l, 0, end);
            if (Double.isNaN(n)) return null;
            String unit = l.substring(end[0]);
            if (unit.equals("%")) {
                if (!allowPercent) return null;
                if (!allowNegative && n < 0) return null;
                out = CssLength.percent((float) n);
            } else if (unit.isEmpty()) {
                if (n != 0) return null;
                out = CssLength.ZERO;
            } else {
                if (!allowNegative && n < 0) return null;
                CssMathEvaluator.Expr expr = CssMathEvaluator.parse(l);
                if (expr == null || expr.isNumber()) return null;
                out = CssLength.fromExpr(expr, c);
                if (out == null) return null;
            }
        }
        return out;
    }

    /* ------------------------------------------------------------------ calc() */

    /** A calc() operand: a number, or a length {@code px + pct%} (optionally a deferred min/max/clamp). */
    static final class Term {
        final boolean num;
        final double n, px, pct;
        final CssLength deferred; // pct-bearing min/max/clamp kept for layout time

        Term(double n) {
            num = true;
            this.n = n;
            px = 0;
            pct = 0;
            deferred = null;
        }

        Term(double px, double pct) {
            num = false;
            n = 0;
            this.px = px;
            this.pct = pct;
            deferred = null;
        }

        Term(CssLength deferred) {
            num = false;
            n = 0;
            px = 0;
            pct = 0;
            this.deferred = deferred;
        }

        boolean dependsOnPercent() { return deferred != null ? deferred.dependsOnBasis() : pct != 0; }

        CssLength toLength() { return deferred != null ? deferred : CssLength.linear((float) px, (float) pct); }
    }

    static final class Calc {
        final String s;
        final UnitContext c;
        int i;

        Calc(String s, UnitContext c) {
            this.s = s;
            this.c = c;
        }

        Term parseWhole() {
            Term t = primary();
            skip();
            return i == s.length() ? t : null;
        }

        void skip() { while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++; }

        boolean eat(char ch) {
            skip();
            if (i < s.length() && s.charAt(i) == ch) {
                i++;
                return true;
            }
            return false;
        }

        Term sum() {
            Term a = product();
            while (a != null) {
                skip();
                if (i >= s.length()) break;
                char ch = s.charAt(i);
                if (ch != '+' && ch != '-') break;
                i++;
                Term b = product();
                if (b == null) return null;
                a = add(a, b, ch == '-');
            }
            return a;
        }

        Term product() {
            Term a = unary();
            while (a != null) {
                skip();
                if (i >= s.length()) break;
                char ch = s.charAt(i);
                if (ch != '*' && ch != '/') break;
                i++;
                Term b = unary();
                if (b == null) return null;
                a = ch == '*' ? mul(a, b) : div(a, b);
            }
            return a;
        }

        Term unary() {
            skip();
            if (i < s.length() && s.charAt(i) == '-' && i + 1 < s.length() && !Character.isDigit(s.charAt(i + 1))
                    && s.charAt(i + 1) != '.') {
                i++;
                Term t = unary();
                return t == null ? null : mul(t, new Term(-1));
            }
            return primary();
        }

        Term primary() {
            skip();
            if (i >= s.length()) return null;
            char ch = s.charAt(i);
            if (ch == '(') {
                i++;
                Term t = sum();
                return eat(')') ? t : null;
            }
            if (Character.isLetter(ch)) {
                int st = i;
                while (i < s.length() && (Character.isLetter(s.charAt(i)) || s.charAt(i) == '-')) i++;
                String name = s.substring(st, i);
                if (!eat('(')) {
                    if (name.equals("pi")) return new Term(Math.PI);
                    if (name.equals("e")) return new Term(Math.E);
                    return null;
                }
                if (name.equals("calc")) {
                    Term t = sum();
                    return eat(')') ? t : null;
                }
                if (name.equals("min") || name.equals("max") || name.equals("clamp")) {
                    List<Term> args = new ArrayList<Term>();
                    do {
                        Term t = sum();
                        if (t == null) return null;
                        args.add(t);
                    } while (eat(','));
                    if (!eat(')')) return null;
                    return minMax(name, args);
                }
                return null;
            }
            int[] end = {0};
            double n = scanNumber(s, i, end);
            if (Double.isNaN(n)) return null;
            i = end[0];
            if (i < s.length() && s.charAt(i) == '%') {
                i++;
                return new Term(0, n);
            }
            int st = i;
            while (i < s.length() && Character.isLetter(s.charAt(i))) i++;
            String unit = s.substring(st, i);
            if (unit.isEmpty()) return new Term(n);
            double f = unitPx(unit, c);
            if (Double.isNaN(f)) return null;
            return new Term(n * f, 0);
        }

        static Term add(Term a, Term b, boolean sub) {
            double k = sub ? -1 : 1;
            if (a.num && b.num) return new Term(a.n + k * b.n);
            if (a.num || b.num || a.deferred != null || b.deferred != null) return null;
            return new Term(a.px + k * b.px, a.pct + k * b.pct);
        }

        static Term mul(Term a, Term b) {
            if (a.num && b.num) return new Term(a.n * b.n);
            if (a.num && b.deferred == null && !b.num) return new Term(b.px * a.n, b.pct * a.n);
            if (b.num && a.deferred == null && !a.num) return new Term(a.px * b.n, a.pct * b.n);
            return null;
        }

        static Term div(Term a, Term b) {
            if (!b.num || b.n == 0) return null;
            if (a.num) return new Term(a.n / b.n);
            if (a.deferred != null) return null;
            return new Term(a.px / b.n, a.pct / b.n);
        }

        static Term minMax(String name, List<Term> args) {
            if (name.equals("clamp") && args.size() != 3) return null;
            if (args.isEmpty()) return null;
            boolean anyNum = false, anyLen = false, anyPct = false;
            for (Term t : args) {
                if (t.num) anyNum = true;
                else anyLen = true;
                if (!t.num && t.dependsOnPercent()) anyPct = true;
            }
            if (anyNum && anyLen) return null;
            if (anyNum) {
                double v = args.get(0).n;
                if (name.equals("clamp")) return new Term(Math.max(args.get(0).n, Math.min(args.get(1).n, args.get(2).n)));
                for (Term t : args) v = name.equals("min") ? Math.min(v, t.n) : Math.max(v, t.n);
                return new Term(v);
            }
            if (!anyPct) {
                double[] v = new double[args.size()];
                for (int k = 0; k < v.length; k++) v[k] = args.get(k).px;
                if (name.equals("clamp")) return new Term(Math.max(v[0], Math.min(v[1], v[2])), 0);
                double r = v[0];
                for (double x : v) r = name.equals("min") ? Math.min(r, x) : Math.max(r, x);
                return new Term(r, 0);
            }
            CssLength[] ls = new CssLength[args.size()];
            for (int k = 0; k < ls.length; k++) ls[k] = args.get(k).toLength();
            int fn = name.equals("min") ? CssLength.FN_MIN : name.equals("max") ? CssLength.FN_MAX : CssLength.FN_CLAMP;
            return new Term(CssLength.function(fn, ls));
        }
    }
}
