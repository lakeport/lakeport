package dev.lakeport.runtime.ui;

import java.util.Arrays;

/**
 * Pure SVG path-data parser (SVG 2 §9.3 grammar) producing absolute commands, host-testable and free of
 * {@code android.*}. Supported: {@code M m L l H h V v C c S s Q q T t A a Z z} (absolute and relative, implicit
 * repeats after the first pair, {@code M} followed by implicit line-tos, compact numbers such as {@code 1.5.5} and
 * {@code 1-2}, compact arc flags {@code a4 4 0 100-8}, exponents). Anything malformed fails closed: {@link #parse}
 * returns {@code null} and the caller skips the shape.
 *
 * <p>Output: {@link Path#ops} holds {@link #MOVE}, {@link #LINE}, {@link #QUAD}, {@link #CUBIC}, {@link #CLOSE}; each
 * op consumes 2, 2, 4, 6 or 0 coordinates from {@link Path#coords} (absolute user units). {@code H}/{@code V} become
 * {@link #LINE}, {@code S}/{@code T} become {@link #CUBIC}/{@link #QUAD} with the reflected control point, and
 * {@code A}/{@code a} elliptical arcs are converted via exact SVG F.6.5 / F.6.6 center parameterization into cubic
 * Bézier segments (or {@link #LINE} when {@code rx == 0 || ry == 0}).
 */
public final class SvgPathParser {
    private SvgPathParser() {}

    public static final byte MOVE = 0, LINE = 1, QUAD = 2, CUBIC = 3, CLOSE = 4;

    /** Parsed absolute path. */
    public static final class Path {
        public final byte[] ops;
        public final float[] coords;

        Path(byte[] ops, float[] coords) {
            this.ops = ops;
            this.coords = coords;
        }

        public int size() { return ops.length; }

        /** Compact textual form ("M0,0 L10,0 Z") for tests and diagnostics. */
        @Override
        public String toString() {
            StringBuilder b = new StringBuilder();
            int k = 0;
            for (byte op : ops) {
                if (b.length() > 0) b.append(' ');
                int n;
                switch (op) {
                    case MOVE: b.append('M'); n = 2; break;
                    case LINE: b.append('L'); n = 2; break;
                    case QUAD: b.append('Q'); n = 4; break;
                    case CUBIC: b.append('C'); n = 6; break;
                    default: b.append('Z'); n = 0; break;
                }
                for (int i = 0; i < n; i++) {
                    if (i > 0) b.append(',');
                    b.append(fmt(coords[k++]));
                }
            }
            return b.toString();
        }

        static String fmt(float v) {
            if (v == Math.rint(v)) return Long.toString((long) v);
            return Float.toString(v);
        }
    }

    private static final class Builder {
        byte[] ops = new byte[16];
        float[] coords = new float[64];
        int nOps, nCoords;

        void op(byte o, float... c) {
            if (nOps == ops.length) ops = Arrays.copyOf(ops, nOps * 2);
            ops[nOps++] = o;
            while (nCoords + c.length > coords.length) coords = Arrays.copyOf(coords, coords.length * 2);
            System.arraycopy(c, 0, coords, nCoords, c.length);
            nCoords += c.length;
        }

        Path build() { return new Path(Arrays.copyOf(ops, nOps), Arrays.copyOf(coords, nCoords)); }
    }

    private static final class Scanner {
        final String s;
        int i;

        Scanner(String s) { this.s = s; }

        void skipSep() {
            while (i < s.length()) {
                char c = s.charAt(i);
                if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == ',') i++;
                else break;
            }
        }

        boolean atEnd() {
            skipSep();
            return i >= s.length();
        }

        boolean nextIsNumber() {
            skipSep();
            if (i >= s.length()) return false;
            char c = s.charAt(i);
            return (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '+';
        }

        /** Reads one SVG arc flag ('0' or '1'); -1 when invalid or absent. */
        int flag() {
            skipSep();
            if (i >= s.length()) return -1;
            char c = s.charAt(i);
            if (c == '0' || c == '1') {
                i++;
                return c - '0';
            }
            return -1;
        }

        /** Reads one SVG number; NaN when none is present. */
        float number() {
            skipSep();
            int start = i, n = s.length();
            if (i < n && (s.charAt(i) == '+' || s.charAt(i) == '-')) i++;
            boolean digits = false, dot = false;
            while (i < n) {
                char c = s.charAt(i);
                if (c >= '0' && c <= '9') {
                    digits = true;
                    i++;
                } else if (c == '.' && !dot) {
                    dot = true;
                    i++;
                } else break;
            }
            if (!digits) {
                i = start;
                return Float.NaN;
            }
            if (i < n && (s.charAt(i) == 'e' || s.charAt(i) == 'E')) {
                int save = i;
                i++;
                if (i < n && (s.charAt(i) == '+' || s.charAt(i) == '-')) i++;
                int expStart = i;
                while (i < n && s.charAt(i) >= '0' && s.charAt(i) <= '9') i++;
                if (i == expStart) i = save; // "1e" is the number 1 followed by garbage
            }
            try {
                float v = Float.parseFloat(s.substring(start, i));
                return Float.isInfinite(v) ? Float.NaN : v;
            } catch (NumberFormatException e) {
                i = start;
                return Float.NaN;
            }
        }
    }

    /** Parses {@code d}; null when empty or malformed. */
    public static Path parse(String d) {
        if (d == null) return null;
        Scanner sc = new Scanner(d);
        Builder b = new Builder();
        float cx = 0, cy = 0, sx = 0, sy = 0; // current point, subpath start
        float lcx = 0, lcy = 0; // last control point (for S / T reflection)
        char prev = 0;
        boolean any = false;
        while (!sc.atEnd()) {
            char c = sc.s.charAt(sc.i);
            if (!Character.isLetter(c)) return null;
            sc.i++;
            if (!any && c != 'M' && c != 'm') return null; // a path must start with moveto
            any = true;
            boolean rel = Character.isLowerCase(c);
            char cmd = Character.toUpperCase(c);
            if (cmd == 'Z') {
                b.op(CLOSE);
                cx = sx;
                cy = sy;
                lcx = cx;
                lcy = cy;
                prev = 'Z';
                continue;
            }
            if (cmd == 'A') {
                do {
                    float rx = sc.number();
                    float ry = sc.number();
                    float xAxisRot = sc.number();
                    int largeArc = sc.flag();
                    int sweep = sc.flag();
                    float ex = sc.number();
                    float ey = sc.number();
                    if (Float.isNaN(rx) || Float.isNaN(ry) || Float.isNaN(xAxisRot)
                            || largeArc < 0 || sweep < 0 || Float.isNaN(ex) || Float.isNaN(ey)) {
                        return null;
                    }
                    float x = rel ? cx + ex : ex;
                    float y = rel ? cy + ey : ey;
                    emitArc(b, cx, cy, rx, ry, xAxisRot, largeArc != 0, sweep != 0, x, y);
                    cx = x;
                    cy = y;
                    lcx = x;
                    lcy = y;
                    prev = 'A';
                } while (sc.nextIsNumber());
                continue;
            }
            int arity;
            switch (cmd) {
                case 'M': case 'L': case 'T': arity = 2; break;
                case 'H': case 'V': arity = 1; break;
                case 'Q': case 'S': arity = 4; break;
                case 'C': arity = 6; break;
                default: return null; // unknown command fails closed
            }
            boolean first = true;
            do {
                float[] a = new float[arity];
                for (int k = 0; k < arity; k++) {
                    a[k] = sc.number();
                    if (Float.isNaN(a[k])) return null;
                }
                char eff = cmd;
                if (cmd == 'M' && !first) eff = 'L'; // implicit lineto after the first moveto pair
                switch (eff) {
                    case 'M': {
                        float x = rel ? cx + a[0] : a[0], y = rel ? cy + a[1] : a[1];
                        b.op(MOVE, x, y);
                        cx = sx = x;
                        cy = sy = y;
                        lcx = cx;
                        lcy = cy;
                        break;
                    }
                    case 'L': {
                        float x = rel ? cx + a[0] : a[0], y = rel ? cy + a[1] : a[1];
                        b.op(LINE, x, y);
                        cx = x;
                        cy = y;
                        lcx = cx;
                        lcy = cy;
                        break;
                    }
                    case 'H': {
                        float x = rel ? cx + a[0] : a[0];
                        b.op(LINE, x, cy);
                        cx = x;
                        lcx = cx;
                        lcy = cy;
                        break;
                    }
                    case 'V': {
                        float y = rel ? cy + a[0] : a[0];
                        b.op(LINE, cx, y);
                        cy = y;
                        lcx = cx;
                        lcy = cy;
                        break;
                    }
                    case 'C': {
                        float x1 = rel ? cx + a[0] : a[0], y1 = rel ? cy + a[1] : a[1];
                        float x2 = rel ? cx + a[2] : a[2], y2 = rel ? cy + a[3] : a[3];
                        float x = rel ? cx + a[4] : a[4], y = rel ? cy + a[5] : a[5];
                        b.op(CUBIC, x1, y1, x2, y2, x, y);
                        lcx = x2;
                        lcy = y2;
                        cx = x;
                        cy = y;
                        break;
                    }
                    case 'S': {
                        boolean smooth = prev == 'C' || prev == 'S';
                        float x1 = smooth ? 2 * cx - lcx : cx, y1 = smooth ? 2 * cy - lcy : cy;
                        float x2 = rel ? cx + a[0] : a[0], y2 = rel ? cy + a[1] : a[1];
                        float x = rel ? cx + a[2] : a[2], y = rel ? cy + a[3] : a[3];
                        b.op(CUBIC, x1, y1, x2, y2, x, y);
                        lcx = x2;
                        lcy = y2;
                        cx = x;
                        cy = y;
                        break;
                    }
                    case 'Q': {
                        float x1 = rel ? cx + a[0] : a[0], y1 = rel ? cy + a[1] : a[1];
                        float x = rel ? cx + a[2] : a[2], y = rel ? cy + a[3] : a[3];
                        b.op(QUAD, x1, y1, x, y);
                        lcx = x1;
                        lcy = y1;
                        cx = x;
                        cy = y;
                        break;
                    }
                    default: { // 'T'
                        boolean smooth = prev == 'Q' || prev == 'T';
                        float x1 = smooth ? 2 * cx - lcx : cx, y1 = smooth ? 2 * cy - lcy : cy;
                        float x = rel ? cx + a[0] : a[0], y = rel ? cy + a[1] : a[1];
                        b.op(QUAD, x1, y1, x, y);
                        lcx = x1;
                        lcy = y1;
                        cx = x;
                        cy = y;
                        break;
                    }
                }
                prev = eff;
                first = false;
            } while (sc.nextIsNumber());
        }
        return any ? b.build() : null;
    }

    /**
     * Converts an SVG elliptical arc {@code (x1, y1) -> (x2, y2)} into cubic Bézier curves
     * per W3C SVG 2 / SVG 1.1 Appendix F.6.5 & F.6.6.
     */
    private static void emitArc(Builder b, float x1, float y1, float rawRx, float rawRy,
            float xAxisRotationDeg, boolean largeArcFlag, boolean sweepFlag, float x2, float y2) {
        if (x1 == x2 && y1 == y2) {
            return; // F.6.2: identical endpoints omit arc segment
        }
        double rx = Math.abs(rawRx);
        double ry = Math.abs(rawRy);
        if (rx == 0.0 || ry == 0.0) {
            b.op(LINE, x2, y2); // F.6.6 Step 1: zero radius -> straight line
            return;
        }
        double phi = Math.toRadians(xAxisRotationDeg % 360.0);
        double cosPhi = Math.cos(phi);
        double sinPhi = Math.sin(phi);

        // F.6.5.1: compute (x1', y1')
        double dx2 = (x1 - x2) * 0.5;
        double dy2 = (y1 - y2) * 0.5;
        double x1p = cosPhi * dx2 + sinPhi * dy2;
        double y1p = -sinPhi * dx2 + cosPhi * dy2;

        // F.6.6.3: ensure radii are large enough
        double rxSq = rx * rx;
        double rySq = ry * ry;
        double x1pSq = x1p * x1p;
        double y1pSq = y1p * y1p;
        double lambda = x1pSq / rxSq + y1pSq / rySq;
        if (lambda > 1.0) {
            double scale = Math.sqrt(lambda);
            rx *= scale;
            ry *= scale;
            rxSq = rx * rx;
            rySq = ry * ry;
        }

        // F.6.5.2: compute (cx', cy')
        double num = rxSq * rySq - rxSq * y1pSq - rySq * x1pSq;
        double den = rxSq * y1pSq + rySq * x1pSq;
        double rad = den > 0.0 ? Math.sqrt(Math.max(0.0, num / den)) : 0.0;
        if (largeArcFlag == sweepFlag) {
            rad = -rad;
        }
        double cxp = rad * (rx * y1p / ry);
        double cyp = rad * (-ry * x1p / rx);

        // F.6.5.3: compute (centerX, centerY)
        double centerX = cosPhi * cxp - sinPhi * cyp + (x1 + x2) * 0.5;
        double centerY = sinPhi * cxp + cosPhi * cyp + (y1 + y2) * 0.5;

        // F.6.5.5 & F.6.5.6: compute theta1 and deltaTheta
        double ux = (x1p - cxp) / rx;
        double uy = (y1p - cyp) / ry;
        double vx = (-x1p - cxp) / rx;
        double vy = (-y1p - cyp) / ry;
        double theta1 = Math.atan2(uy, ux);
        double dTheta = Math.atan2(ux * vy - uy * vx, ux * vx + uy * vy);
        if (!sweepFlag && dTheta > 0.0) {
            dTheta -= 2.0 * Math.PI;
        } else if (sweepFlag && dTheta < 0.0) {
            dTheta += 2.0 * Math.PI;
        }

        int segs = Math.max(1, (int) Math.ceil(Math.abs(dTheta) / (Math.PI * 0.5)));
        double step = dTheta / segs;
        double alpha = (4.0 / 3.0) * Math.tan(step * 0.25);

        double cos0 = Math.cos(theta1);
        double sin0 = Math.sin(theta1);
        for (int s = 0; s < segs; s++) {
            double a1 = theta1 + (s + 1) * step;
            double cos1 = Math.cos(a1);
            double sin1 = Math.sin(a1);

            double q1x = cos0 - alpha * sin0;
            double q1y = sin0 + alpha * cos0;
            double q2x = cos1 + alpha * sin1;
            double q2y = sin1 - alpha * cos1;

            float c1x = (float) (centerX + cosPhi * (rx * q1x) - sinPhi * (ry * q1y));
            float c1y = (float) (centerY + sinPhi * (rx * q1x) + cosPhi * (ry * q1y));
            float c2x = (float) (centerX + cosPhi * (rx * q2x) - sinPhi * (ry * q2y));
            float c2y = (float) (centerY + sinPhi * (rx * q2x) + cosPhi * (ry * q2y));
            float ex = (s == segs - 1) ? x2 : (float) (centerX + cosPhi * (rx * cos1) - sinPhi * (ry * sin1));
            float ey = (s == segs - 1) ? y2 : (float) (centerY + sinPhi * (rx * cos1) + cosPhi * (ry * sin1));

            b.op(CUBIC, c1x, c1y, c2x, c2y, ex, ey);
            cos0 = cos1;
            sin0 = sin1;
        }
    }
}
