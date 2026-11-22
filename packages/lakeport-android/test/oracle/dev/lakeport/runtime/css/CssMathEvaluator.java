package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Recursive-descent CSS Values 4 math expression parser and evaluator supporting {@code calc(...)},
 * {@code min(...)}, {@code max(...)}, {@code clamp(lo, val, hi)}, arbitrary nesting, parentheses,
 * unary {@code +}/{@code -}, and binary {@code +}, {@code -}, {@code *}, {@code /} over CSS units
 * ({@code px}, {@code rem}, {@code em}, {@code %}, {@code vw}, {@code vh}, {@code vmin}, {@code vmax},
 * {@code ex}, {@code ch}, {@code lh}, {@code rlh}, physical lengths, and unitless numbers).
 *
 * <p>Pure Java (zero {@code android.*} or {@code java.awt.*} imports).
 */
public final class CssMathEvaluator {
    private CssMathEvaluator() {}

    public static final int UNIT_PX = 0;
    public static final int UNIT_PERCENT = 1;
    public static final int UNIT_REM = 2;
    public static final int UNIT_EM = 3;
    public static final int UNIT_VW = 4;
    public static final int UNIT_VH = 5;
    public static final int UNIT_VMIN = 6;
    public static final int UNIT_VMAX = 7;
    public static final int UNIT_EX = 8;
    public static final int UNIT_CH = 9;
    public static final int UNIT_LH = 10;
    public static final int UNIT_RLH = 11;

    public static final int FN_CALC = 1;
    public static final int FN_MIN = 2;
    public static final int FN_MAX = 3;
    public static final int FN_CLAMP = 4;

    /** Immutable AST node for a CSS math expression. */
    public abstract static class Expr {
        /** True when this node has number dimension (not length/percentage). */
        public abstract boolean isNumber();

        /** True when this node is a bare {@code 0} literal (compatible with both number and 0px length). */
        public boolean isZeroLiteral() { return false; }

        /** True when this node can participate as a length/percentage operand. */
        public final boolean isLengthCompatible() { return !isNumber() || isZeroLiteral(); }

        /** True when evaluating this expression requires a definite percentage basis. */
        public abstract boolean dependsOnPercent();

        /** True when a percentage appears inside a non-linear function ({@code min}/{@code max}/{@code clamp}). */
        public abstract boolean hasNonLinearPercent();

        /** True when evaluating this expression reads {@code em}, {@code vw}, or {@code vh}. */
        public abstract boolean dependsOnContextUnits();

        /**
         * Evaluates this expression in CSS px (or unitless scalar when {@link #isNumber()}) with default 16px rem.
         */
        public final double eval(double percentBasisPx, double fontSizePx, double viewportW, double viewportH) {
            return eval(percentBasisPx, fontSizePx, OracleCssParse.REM_DP, viewportW, viewportH);
        }

        /**
         * Evaluates this expression in CSS px (or unitless scalar when {@link #isNumber()}).
         * Returns {@code Double.NaN} when a percentage is encountered with {@code Double.isNaN(percentBasisPx)}.
         */
        public abstract double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH);
    }

    static final class NumExpr extends Expr {
        final double value;
        final boolean zeroLit;

        NumExpr(double value, boolean zeroLit) {
            this.value = value;
            this.zeroLit = zeroLit;
        }

        @Override public boolean isNumber() { return true; }
        @Override public boolean isZeroLiteral() { return zeroLit; }
        @Override public boolean dependsOnPercent() { return false; }
        @Override public boolean hasNonLinearPercent() { return false; }
        @Override public boolean dependsOnContextUnits() { return false; }

        @Override
        public double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH) {
            return value;
        }

        @Override
        public boolean equals(Object o) {
            return o instanceof NumExpr && Double.compare(((NumExpr) o).value, value) == 0;
        }

        @Override
        public int hashCode() { return Double.hashCode(value); }

        @Override
        public String toString() { return CssLength.trim((float) value); }
    }

    static final class DimExpr extends Expr {
        final double value;
        final int unit;

        DimExpr(double value, int unit) {
            this.value = value;
            this.unit = unit;
        }

        @Override public boolean isNumber() { return false; }
        @Override public boolean dependsOnPercent() { return unit == UNIT_PERCENT; }
        @Override public boolean hasNonLinearPercent() { return false; }

        @Override
        public boolean dependsOnContextUnits() {
            return unit != UNIT_PX && unit != UNIT_PERCENT && unit != UNIT_REM && unit != UNIT_RLH;
        }

        @Override
        public double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH) {
            switch (unit) {
                case UNIT_PX: return value;
                case UNIT_PERCENT:
                    if (Double.isNaN(percentBasisPx)) return Double.NaN;
                    return value * percentBasisPx / 100.0;
                case UNIT_REM: return value * remPx;
                case UNIT_EM: return value * fontSizePx;
                case UNIT_EX:
                case UNIT_CH: return value * fontSizePx * 0.5;
                case UNIT_LH: return value * fontSizePx * 1.2;
                case UNIT_RLH: return value * remPx * 1.2;
                case UNIT_VW: return value * (viewportW / 100.0);
                case UNIT_VH: return value * (viewportH / 100.0);
                case UNIT_VMIN: return value * (Math.min(viewportW, viewportH) / 100.0);
                case UNIT_VMAX: return value * (Math.max(viewportW, viewportH) / 100.0);
                default: return Double.NaN;
            }
        }

        @Override
        public boolean equals(Object o) {
            if (!(o instanceof DimExpr)) return false;
            DimExpr d = (DimExpr) o;
            return unit == d.unit && Double.compare(value, d.value) == 0;
        }

        @Override
        public int hashCode() { return unit * 31 + Double.hashCode(value); }

        @Override
        public String toString() {
            String u;
            switch (unit) {
                case UNIT_PX: u = "px"; break;
                case UNIT_PERCENT: u = "%"; break;
                case UNIT_REM: u = "rem"; break;
                case UNIT_EM: u = "em"; break;
                case UNIT_VW: u = "vw"; break;
                case UNIT_VH: u = "vh"; break;
                case UNIT_VMIN: u = "vmin"; break;
                case UNIT_VMAX: u = "vmax"; break;
                default: u = "px"; break;
            }
            return CssLength.trim((float) value) + u;
        }
    }

    static final class UnaryNegExpr extends Expr {
        final Expr inner;

        UnaryNegExpr(Expr inner) { this.inner = inner; }

        @Override public boolean isNumber() { return inner.isNumber(); }
        @Override public boolean isZeroLiteral() { return inner.isZeroLiteral(); }
        @Override public boolean dependsOnPercent() { return inner.dependsOnPercent(); }
        @Override public boolean hasNonLinearPercent() { return inner.hasNonLinearPercent(); }
        @Override public boolean dependsOnContextUnits() { return inner.dependsOnContextUnits(); }

        @Override
        public double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH) {
            double v = inner.eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
            return Double.isNaN(v) ? Double.NaN : -v;
        }

        @Override
        public boolean equals(Object o) { return o instanceof UnaryNegExpr && inner.equals(((UnaryNegExpr) o).inner); }

        @Override
        public int hashCode() { return -inner.hashCode(); }

        @Override
        public String toString() { return "-(" + inner + ")"; }
    }

    static final class BinaryExpr extends Expr {
        final char op;
        final Expr left, right;
        final boolean numberResult;

        BinaryExpr(char op, Expr left, Expr right, boolean numberResult) {
            this.op = op;
            this.left = left;
            this.right = right;
            this.numberResult = numberResult;
        }

        @Override public boolean isNumber() { return numberResult; }
        @Override public boolean dependsOnPercent() { return left.dependsOnPercent() || right.dependsOnPercent(); }
        @Override public boolean hasNonLinearPercent() { return left.hasNonLinearPercent() || right.hasNonLinearPercent(); }
        @Override public boolean dependsOnContextUnits() { return left.dependsOnContextUnits() || right.dependsOnContextUnits(); }

        @Override
        public double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH) {
            double a = left.eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
            double b = right.eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
            if (Double.isNaN(a) || Double.isNaN(b)) return Double.NaN;
            switch (op) {
                case '+': return a + b;
                case '-': return a - b;
                case '*': return a * b;
                case '/': return b == 0.0 ? Double.NaN : a / b;
                default: return Double.NaN;
            }
        }

        @Override
        public boolean equals(Object o) {
            if (!(o instanceof BinaryExpr)) return false;
            BinaryExpr b = (BinaryExpr) o;
            return op == b.op && numberResult == b.numberResult && left.equals(b.left) && right.equals(b.right);
        }

        @Override
        public int hashCode() { return (left.hashCode() * 31 + right.hashCode()) * 17 + op; }

        @Override
        public String toString() { return "(" + left + " " + op + " " + right + ")"; }
    }

    static final class FuncExpr extends Expr {
        final int fn;
        final Expr[] args;
        final boolean numberResult;

        FuncExpr(int fn, Expr[] args, boolean numberResult) {
            this.fn = fn;
            this.args = args;
            this.numberResult = numberResult;
        }

        @Override public boolean isNumber() { return numberResult; }
        @Override public boolean isZeroLiteral() { return fn == FN_CALC && args[0].isZeroLiteral(); }

        @Override
        public boolean dependsOnPercent() {
            for (Expr a : args) if (a.dependsOnPercent()) return true;
            return false;
        }

        @Override
        public boolean hasNonLinearPercent() {
            if (fn == FN_CALC) return args[0].hasNonLinearPercent();
            return dependsOnPercent();
        }

        @Override
        public boolean dependsOnContextUnits() {
            for (Expr a : args) if (a.dependsOnContextUnits()) return true;
            return false;
        }

        @Override
        public double eval(double percentBasisPx, double fontSizePx, double remPx, double viewportW, double viewportH) {
            if (fn == FN_CALC) return args[0].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
            if (fn == FN_CLAMP) {
                double lo = args[0].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
                double val = args[1].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
                double hi = args[2].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
                if (Double.isNaN(lo) || Double.isNaN(val) || Double.isNaN(hi)) return Double.NaN;
                return Math.max(lo, Math.min(val, hi));
            }
            double acc = args[0].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
            if (Double.isNaN(acc)) return Double.NaN;
            for (int i = 1; i < args.length; i++) {
                double v = args[i].eval(percentBasisPx, fontSizePx, remPx, viewportW, viewportH);
                if (Double.isNaN(v)) return Double.NaN;
                acc = fn == FN_MIN ? Math.min(acc, v) : Math.max(acc, v);
            }
            return acc;
        }

        @Override
        public boolean equals(Object o) {
            if (!(o instanceof FuncExpr)) return false;
            FuncExpr f = (FuncExpr) o;
            return fn == f.fn && numberResult == f.numberResult && Arrays.equals(args, f.args);
        }

        @Override
        public int hashCode() { return fn * 31 + Arrays.hashCode(args); }

        @Override
        public String toString() {
            String name = fn == FN_CALC ? "calc(" : fn == FN_MIN ? "min(" : fn == FN_MAX ? "max(" : "clamp(";
            StringBuilder b = new StringBuilder(name);
            for (int i = 0; i < args.length; i++) {
                if (i > 0) b.append(", ");
                b.append(args[i]);
            }
            return b.append(')').toString();
        }
    }

    /** Parses a CSS math expression (optionally substituting {@code var(...)} first when {@code vars != null}). */
    public static Expr parse(String raw, ValueParser.Lookup vars) {
        if (raw == null) return null;
        String s = vars != null && ValueParser.hasVar(raw) ? ValueParser.substitute(raw, vars) : raw;
        if (s == null) return null;
        return parse(s);
    }

    /** Parses a CSS math expression or single length/number token into an {@link Expr}; null when invalid. */
    public static Expr parse(String raw) {
        if (raw == null) return null;
        String s = CssParse.lower(raw.trim());
        if (s.isEmpty()) return null;
        Parser p = new Parser(s);
        Expr e = p.parseSum();
        p.skipWs();
        return e != null && p.pos == s.length() ? e : null;
    }

    /** A finite unitless number literal or calc/min/max/clamp result; lengths/percentages never coerce. */
    public static double evaluateNumber(String raw) {
        if (raw == null) return Double.NaN;
        String s = raw.trim();
        double literal = CssParse.number(s);
        if (Double.isFinite(literal) && Math.abs(literal) <= Float.MAX_VALUE) return literal;
        String function = CssParse.functionName(s);
        if (!("calc".equals(function) || "min".equals(function) || "max".equals(function) || "clamp".equals(function))) return Double.NaN;
        Expr expr = parse(s);
        if (expr == null || !expr.isNumber()) return Double.NaN;
        double value = expr.eval(Double.NaN, 16, 0, 0);
        return Double.isFinite(value) && Math.abs(value) <= Float.MAX_VALUE ? value : Double.NaN;
    }

    /** Convenience one-shot evaluation in px; returns {@code Float.NaN} when invalid or percentage basis is NaN. */
    public static float evaluate(String raw, float percentBasisPx, float fontSizePx, float viewportW, float viewportH) {
        Expr e = parse(raw);
        if (e == null || !e.isLengthCompatible()) return Float.NaN;
        return (float) e.eval(percentBasisPx, fontSizePx, viewportW, viewportH);
    }

    public static float evaluate(String raw, ValueParser.Lookup vars, float percentBasisPx, float fontSizePx,
            float viewportW, float viewportH) {
        Expr e = parse(raw, vars);
        if (e == null || !e.isLengthCompatible()) return Float.NaN;
        return (float) e.eval(percentBasisPx, fontSizePx, viewportW, viewportH);
    }

    /** Replaces font-relative units ({@code em}, {@code ex}, {@code ch}, {@code lh}) with fixed {@code px} at {@code emPx}. */
    static Expr bindEm(Expr e, double emPx) {
        if (e == null || !e.dependsOnContextUnits()) return e;
        if (e instanceof DimExpr) {
            DimExpr d = (DimExpr) e;
            switch (d.unit) {
                case UNIT_EM: return new DimExpr(d.value * emPx, UNIT_PX);
                case UNIT_EX:
                case UNIT_CH: return new DimExpr(d.value * emPx * 0.5, UNIT_PX);
                case UNIT_LH: return new DimExpr(d.value * emPx * 1.2, UNIT_PX);
                default: return d;
            }
        }
        if (e instanceof UnaryNegExpr) return new UnaryNegExpr(bindEm(((UnaryNegExpr) e).inner, emPx));
        if (e instanceof BinaryExpr) {
            BinaryExpr b = (BinaryExpr) e;
            return new BinaryExpr(b.op, bindEm(b.left, emPx), bindEm(b.right, emPx), b.numberResult);
        }
        if (e instanceof FuncExpr) {
            FuncExpr f = (FuncExpr) e;
            Expr[] na = new Expr[f.args.length];
            for (int i = 0; i < na.length; i++) na[i] = bindEm(f.args[i], emPx);
            return new FuncExpr(f.fn, na, f.numberResult);
        }
        return e;
    }

    private static final class Parser {
        final String s;
        int pos;

        Parser(String s) { this.s = s; }

        void skipWs() {
            while (pos < s.length() && Character.isWhitespace(s.charAt(pos))) pos++;
        }

        boolean eat(char ch) {
            skipWs();
            if (pos < s.length() && s.charAt(pos) == ch) {
                pos++;
                return true;
            }
            return false;
        }

        Expr parseSum() {
            Expr a = parseProduct();
            while (a != null) {
                skipWs();
                if (pos >= s.length()) break;
                char op = s.charAt(pos);
                if (op != '+' && op != '-') break;
                pos++;
                Expr b = parseProduct();
                if (b == null) return null;
                a = combineAddSub(op, a, b);
            }
            return a;
        }

        Expr parseProduct() {
            Expr a = parseUnary();
            while (a != null) {
                skipWs();
                if (pos >= s.length()) break;
                char op = s.charAt(pos);
                if (op != '*' && op != '/') break;
                pos++;
                Expr b = parseUnary();
                if (b == null) return null;
                a = op == '*' ? combineMul(a, b) : combineDiv(a, b);
            }
            return a;
        }

        Expr parseUnary() {
            skipWs();
            if (pos >= s.length()) return null;
            char ch = s.charAt(pos);
            if (ch == '+' || ch == '-') {
                // If not directly starting a numeric literal (or even if followed by '(' / ident / space),
                // handle unary sign cleanly.
                if (pos + 1 < s.length()) {
                    char next = s.charAt(pos + 1);
                    if (!Character.isDigit(next) && next != '.') {
                        pos++;
                        Expr inner = parseUnary();
                        if (inner == null) return null;
                        return ch == '-' ? new UnaryNegExpr(inner) : inner;
                    }
                }
            }
            return parsePrimary();
        }

        Expr parsePrimary() {
            skipWs();
            if (pos >= s.length()) return null;
            char ch = s.charAt(pos);
            if (ch == '(') {
                pos++;
                Expr inner = parseSum();
                return eat(')') ? inner : null;
            }
            if (Character.isLetter(ch)) {
                int start = pos;
                while (pos < s.length() && (Character.isLetterOrDigit(s.charAt(pos)) || s.charAt(pos) == '-' || s.charAt(pos) == '_')) {
                    pos++;
                }
                String ident = s.substring(start, pos);
                if (!eat('(')) {
                    if ("pi".equals(ident)) return new NumExpr(Math.PI, false);
                    if ("e".equals(ident)) return new NumExpr(Math.E, false);
                    return null;
                }
                if ("calc".equals(ident)) {
                    Expr inner = parseSum();
                    if (inner == null || !eat(')')) return null;
                    return new FuncExpr(FN_CALC, new Expr[] {inner}, inner.isNumber());
                }
                if ("min".equals(ident) || "max".equals(ident) || "clamp".equals(ident)) {
                    List<Expr> args = new ArrayList<Expr>(3);
                    do {
                        Expr arg = parseSum();
                        if (arg == null) return null;
                        args.add(arg);
                    } while (eat(','));
                    if (!eat(')')) return null;
                    return buildMinMaxClamp(ident, args);
                }
                return null;
            }
            int[] end = {0};
            double n = CssParse.scanNumber(s, pos, end);
            if (Double.isNaN(n)) return null;
            pos = end[0];
            if (pos < s.length() && s.charAt(pos) == '%') {
                pos++;
                return new DimExpr(n, UNIT_PERCENT);
            }
            int uStart = pos;
            while (pos < s.length() && Character.isLetter(s.charAt(pos))) pos++;
            String unit = s.substring(uStart, pos);
            if (unit.isEmpty()) return new NumExpr(n, n == 0.0);
            return buildDimension(n, unit);
        }

        static Expr buildDimension(double n, String unit) {
            switch (unit) {
                case "px": return new DimExpr(n, UNIT_PX);
                case "rem": return new DimExpr(n, UNIT_REM);
                case "em": return new DimExpr(n, UNIT_EM);
                case "ex": return new DimExpr(n, UNIT_EX);
                case "ch": return new DimExpr(n, UNIT_CH);
                case "lh": return new DimExpr(n, UNIT_LH);
                case "rlh": return new DimExpr(n, UNIT_RLH);
                case "vw": case "svw": case "lvw": case "dvw": return new DimExpr(n, UNIT_VW);
                case "vh": case "svh": case "lvh": case "dvh": return new DimExpr(n, UNIT_VH);
                case "vmin": return new DimExpr(n, UNIT_VMIN);
                case "vmax": return new DimExpr(n, UNIT_VMAX);
                case "pt": return new DimExpr(n * (96.0 / 72.0), UNIT_PX);
                case "pc": return new DimExpr(n * 16.0, UNIT_PX);
                case "in": return new DimExpr(n * 96.0, UNIT_PX);
                case "cm": return new DimExpr(n * (96.0 / 2.54), UNIT_PX);
                case "mm": return new DimExpr(n * (96.0 / 25.4), UNIT_PX);
                case "q": return new DimExpr(n * (96.0 / 101.6), UNIT_PX);
                default: return null;
            }
        }

        static Expr combineAddSub(char op, Expr a, Expr b) {
            if (a.isNumber() && b.isNumber()) {
                return new BinaryExpr(op, a, b, true);
            }
            // Strict CSS Values 4: non-zero unitless numbers cannot be added to lengths; bare 0 can coerce cleanly.
            if (a.isLengthCompatible() && b.isLengthCompatible() && (!a.isNumber() || !b.isNumber())) {
                return new BinaryExpr(op, a, b, false);
            }
            return null;
        }

        static Expr combineMul(Expr a, Expr b) {
            if (a.isNumber() && b.isNumber()) return new BinaryExpr('*', a, b, true);
            if (a.isNumber() && !b.isNumber()) return new BinaryExpr('*', a, b, false);
            if (!a.isNumber() && b.isNumber()) return new BinaryExpr('*', a, b, false);
            return null;
        }

        static Expr combineDiv(Expr a, Expr b) {
            if (!b.isNumber()) return null;
            double bConst = b.eval(0, 16, 1000, 1000);
            if (bConst == 0.0) return null;
            return new BinaryExpr('/', a, b, a.isNumber());
        }

        static Expr buildMinMaxClamp(String name, List<Expr> args) {
            if ("clamp".equals(name) && args.size() != 3) return null;
            if (args.isEmpty()) return null;
            boolean allNum = true, allLen = true, anyStrictLen = false;
            for (Expr e : args) {
                if (!e.isNumber()) {
                    allNum = false;
                    anyStrictLen = true;
                }
                if (!e.isLengthCompatible()) allLen = false;
            }
            if (!allNum && !(allLen && anyStrictLen)) return null;
            int fn = "min".equals(name) ? FN_MIN : "max".equals(name) ? FN_MAX : FN_CLAMP;
            return new FuncExpr(fn, args.toArray(new Expr[0]), allNum && !anyStrictLen);
        }
    }
}
