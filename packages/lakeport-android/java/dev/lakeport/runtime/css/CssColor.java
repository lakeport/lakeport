package dev.lakeport.runtime.css;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * CSS color parsing to ARGB: {@code #rgb #rgba #rrggbb #rrggbbaa}, {@code rgb()/rgba()} (legacy comma and modern
 * space/slash syntax), {@code hsl()/hsla()}, {@code hwb()}, {@code oklab()/oklch()} (Tailwind CSS v4 palette),
 * {@code color(srgb ...)}, {@code color-mix(in srgb|oklab|oklch, ...)} with premultiplied interpolation,
 * {@code transparent}, {@code currentColor}, the 148 CSS named colors and the Canvas system colors.
 * {@link #parse} returns {@link #INVALID}, {@link #CURRENT} or an ARGB value in the low 32 bits.
 */
public final class CssColor {
    private CssColor() {}

    public static final long INVALID = -1L;
    public static final long CURRENT = 1L << 32;

    public static boolean isCurrent(long v) { return v == CURRENT; }

    public static int argb(long v) { return (int) (v & 0xffffffffL); }

    private static final Map<String, Integer> NAMED = new HashMap<String, Integer>();

    static {
        String t = "aliceblue:f0f8ff,antiquewhite:faebd7,aqua:00ffff,aquamarine:7fffd4,azure:f0ffff,beige:f5f5dc,"
                + "bisque:ffe4c4,black:000000,blanchedalmond:ffebcd,blue:0000ff,blueviolet:8a2be2,brown:a52a2a,"
                + "burlywood:deb887,cadetblue:5f9ea0,chartreuse:7fff00,chocolate:d2691e,coral:ff7f50,"
                + "cornflowerblue:6495ed,cornsilk:fff8dc,crimson:dc143c,cyan:00ffff,darkblue:00008b,darkcyan:008b8b,"
                + "darkgoldenrod:b8860b,darkgray:a9a9a9,darkgreen:006400,darkgrey:a9a9a9,darkkhaki:bdb76b,"
                + "darkmagenta:8b008b,darkolivegreen:556b2f,darkorange:ff8c00,darkorchid:9932cc,darkred:8b0000,"
                + "darksalmon:e9967a,darkseagreen:8fbc8f,darkslateblue:483d8b,darkslategray:2f4f4f,"
                + "darkslategrey:2f4f4f,darkturquoise:00ced1,darkviolet:9400d3,deeppink:ff1493,deepskyblue:00bfff,"
                + "dimgray:696969,dimgrey:696969,dodgerblue:1e90ff,firebrick:b22222,floralwhite:fffaf0,"
                + "forestgreen:228b22,fuchsia:ff00ff,gainsboro:dcdcdc,ghostwhite:f8f8ff,gold:ffd700,"
                + "goldenrod:daa520,gray:808080,green:008000,greenyellow:adff2f,grey:808080,honeydew:f0fff0,"
                + "hotpink:ff69b4,indianred:cd5c5c,indigo:4b0082,ivory:fffff0,khaki:f0e68c,lavender:e6e6fa,"
                + "lavenderblush:fff0f5,lawngreen:7cfc00,lemonchiffon:fffacd,lightblue:add8e6,lightcoral:f08080,"
                + "lightcyan:e0ffff,lightgoldenrodyellow:fafad2,lightgray:d3d3d3,lightgreen:90ee90,"
                + "lightgrey:d3d3d3,lightpink:ffb6c1,lightsalmon:ffa07a,lightseagreen:20b2aa,lightskyblue:87cefa,"
                + "lightslategray:778899,lightslategrey:778899,lightsteelblue:b0c4de,lightyellow:ffffe0,lime:00ff00,"
                + "limegreen:32cd32,linen:faf0e6,magenta:ff00ff,maroon:800000,mediumaquamarine:66cdaa,"
                + "mediumblue:0000cd,mediumorchid:ba55d3,mediumpurple:9370db,mediumseagreen:3cb371,"
                + "mediumslateblue:7b68ee,mediumspringgreen:00fa9a,mediumturquoise:48d1cc,mediumvioletred:c71585,"
                + "midnightblue:191970,mintcream:f5fffa,mistyrose:ffe4e1,moccasin:ffe4b5,navajowhite:ffdead,"
                + "navy:000080,oldlace:fdf5e6,olive:808000,olivedrab:6b8e23,orange:ffa500,orangered:ff4500,"
                + "orchid:da70d6,palegoldenrod:eee8aa,palegreen:98fb98,paleturquoise:afeeee,palevioletred:db7093,"
                + "papayawhip:ffefd5,peachpuff:ffdab9,peru:cd853f,pink:ffc0cb,plum:dda0dd,powderblue:b0e0e6,"
                + "purple:800080,rebeccapurple:663399,red:ff0000,rosybrown:bc8f8f,royalblue:4169e1,"
                + "saddlebrown:8b4513,salmon:fa8072,sandybrown:f4a460,seagreen:2e8b57,seashell:fff5ee,"
                + "sienna:a0522d,silver:c0c0c0,skyblue:87ceeb,slateblue:6a5acd,slategray:708090,slategrey:708090,"
                + "snow:fffafa,springgreen:00ff7f,steelblue:4682b4,tan:d2b48c,teal:008080,thistle:d8bfd8,"
                + "tomato:ff6347,turquoise:40e0d0,violet:ee82ee,wheat:f5deb3,white:ffffff,whitesmoke:f5f5f5,"
                + "yellow:ffff00,yellowgreen:9acd32,canvas:ffffff,canvastext:000000,buttonface:efefef,"
                + "buttontext:000000,buttonborder:767676,field:ffffff,fieldtext:000000,graytext:6d6d6d,"
                + "highlight:3390ff,highlighttext:ffffff,linktext:0000ee,accentcolor:2563eb,accentcolortext:ffffff";
        for (String kv : t.split(",")) {
            int c = kv.indexOf(':');
            NAMED.put(kv.substring(0, c), 0xff000000 | Integer.parseInt(kv.substring(c + 1), 16));
        }
    }

    public static int namedCount() { return NAMED.size(); }

    public static long parse(String raw) { return parseDepth(raw, 0, CURRENT); }

    /** Resolves currentColor inside nested color functions; top-level currentColor retains its marker. */
    public static long parse(String raw, int currentColor) {
        if (raw != null && CssParse.lower(raw.trim()).equals("currentcolor")) return CURRENT;
        return parseDepth(raw, 0, currentColor & 0xffffffffL);
    }

    private static long parseDepth(String raw, int depth, long currentColor) {
        if (depth > 32) return INVALID;
        if (raw == null) return INVALID;
        String s = CssParse.lower(raw.trim());
        if (s.isEmpty()) return INVALID;
        if (s.equals("transparent")) return 0L;
        if (s.equals("currentcolor")) return currentColor;
        if (s.charAt(0) == '#') return hex(s.substring(1));
        Integer named = NAMED.get(s);
        if (named != null) return named & 0xffffffffL;
        String fn = CssParse.functionName(s);
        if (fn == null) return INVALID;
        String args = CssParse.functionArgs(s);
        try {
            switch (fn) {
                case "rgb": case "rgba": return rgbFn(args);
                case "hsl": case "hsla": return hslFn(args);
                case "hwb": return hwbFn(args);
                case "oklab": return oklabFn(args, false);
                case "oklch": return oklabFn(args, true);
                case "color": return colorFn(args);
                case "lab": return labFn(args, false);
                case "lch": return labFn(args, true);
                case "color-mix": return colorMix(args, depth, currentColor);
                default: return INVALID;
            }
        } catch (RuntimeException e) {
            return INVALID;
        }
    }

    static long hex(String h) {
        for (int i = 0; i < h.length(); i++) if (Character.digit(h.charAt(i), 16) < 0) return INVALID;
        int r, g, b, a = 255;
        switch (h.length()) {
            case 3: case 4:
                r = Character.digit(h.charAt(0), 16) * 17;
                g = Character.digit(h.charAt(1), 16) * 17;
                b = Character.digit(h.charAt(2), 16) * 17;
                if (h.length() == 4) a = Character.digit(h.charAt(3), 16) * 17;
                break;
            case 6: case 8:
                r = Integer.parseInt(h.substring(0, 2), 16);
                g = Integer.parseInt(h.substring(2, 4), 16);
                b = Integer.parseInt(h.substring(4, 6), 16);
                if (h.length() == 8) a = Integer.parseInt(h.substring(6, 8), 16);
                break;
            default: return INVALID;
        }
        return pack(a, r, g, b);
    }

    static long pack(int a, int r, int g, int b) {
        return (((long) clamp255(a) << 24) | (clamp255(r) << 16) | (clamp255(g) << 8) | clamp255(b)) & 0xffffffffL;
    }

    static int clamp255(int v) { return v < 0 ? 0 : v > 255 ? 255 : v; }

    static int to255(double unit) { return (int) Math.round(Math.max(0, Math.min(1, unit)) * 255.0); }

    /** Channel components + alpha: legacy commas or modern spaces with "/ alpha". */
    static String[] components(String args, int n) {
        List<String> parts;
        String alpha = null;
        if (args.indexOf(',') >= 0) {
            parts = CssParse.splitTopLevel(args, ',');
            if (parts.size() == n + 1) alpha = parts.remove(n);
            if (parts.size() != n) throw new IllegalArgumentException();
        } else {
            parts = CssParse.splitSpaces(args);
            int slash = parts.indexOf("/");
            if (slash >= 0) {
                if (slash != n || parts.size() != n + 2) throw new IllegalArgumentException();
                alpha = parts.get(n + 1);
                parts = parts.subList(0, n);
            }
            if (parts.size() != n) throw new IllegalArgumentException();
        }
        String[] out = new String[n + 1];
        for (int i = 0; i < n; i++) out[i] = parts.get(i);
        out[n] = alpha;
        return out;
    }

    /** number or percentage scaled so that 100% == {@code full}; "none" == 0. */
    static double numPct(String t, double full) {
        if (t.equals("none")) return 0;
        if (t.endsWith("%")) {
            double v = CssParse.number(t.substring(0, t.length() - 1));
            if (!Double.isFinite(v)) throw new IllegalArgumentException();
            return v / 100.0 * full;
        }
        double v = CssParse.number(t);
        if (!Double.isFinite(v)) throw new IllegalArgumentException();
        return v;
    }

    static double alpha(String t) { return t == null ? 1.0 : Math.max(0, Math.min(1, numPct(t, 1.0))); }

    static double hue(String t) {
        if (t.equals("none")) return 0;
        double v = CssParse.number(t);
        if (!Double.isNaN(v)) return v;
        float d = CssParse.angleDeg(t);
        if (Float.isNaN(d)) throw new IllegalArgumentException();
        return d;
    }

    static long rgbFn(String args) {
        String[] c = components(args, 3);
        int r = (int) Math.round(numPct(c[0], 255)), g = (int) Math.round(numPct(c[1], 255)),
                b = (int) Math.round(numPct(c[2], 255));
        return pack(to255(alpha(c[3])), r, g, b);
    }

    static long hslFn(String args) {
        String[] c = components(args, 3);
        double h = hue(c[0]), s = numPct(c[1], 100) / 100.0, l = numPct(c[2], 100) / 100.0;
        double[] rgb = hslToRgb(h, Math.max(0, Math.min(1, s)), Math.max(0, Math.min(1, l)));
        return pack(to255(alpha(c[3])), to255(rgb[0]), to255(rgb[1]), to255(rgb[2]));
    }

    static double[] hslToRgb(double h, double s, double l) {
        h = ((h % 360) + 360) % 360;
        double[] out = new double[3];
        int[] ns = {0, 8, 4};
        for (int i = 0; i < 3; i++) {
            double k = (ns[i] + h / 30.0) % 12;
            double a = s * Math.min(l, 1 - l);
            out[i] = l - a * Math.max(-1, Math.min(Math.min(k - 3, 9 - k), 1));
        }
        return out;
    }

    static long hwbFn(String args) {
        String[] c = components(args, 3);
        double h = hue(c[0]), w = numPct(c[1], 100) / 100.0, bl = numPct(c[2], 100) / 100.0;
        double[] rgb;
        if (w + bl >= 1) {
            double g = w / (w + bl);
            rgb = new double[] {g, g, g};
        } else {
            rgb = hslToRgb(h, 1, 0.5);
            for (int i = 0; i < 3; i++) rgb[i] = rgb[i] * (1 - w - bl) + w;
        }
        return pack(to255(alpha(c[3])), to255(rgb[0]), to255(rgb[1]), to255(rgb[2]));
    }

    static long oklabFn(String args, boolean lch) {
        String[] c = components(args, 3);
        double L = Math.max(0, Math.min(1, numPct(c[0], 1.0)));
        double a, b;
        if (lch) {
            double C = Math.max(0, numPct(c[1], 0.4)), H = Math.toRadians(hue(c[2]));
            a = C * Math.cos(H);
            b = C * Math.sin(H);
        } else {
            a = numPct(c[1], 0.4);
            b = numPct(c[2], 0.4);
        }
        double[] rgb = oklabToSrgb(L, a, b);
        for (double v : rgb) if (!Double.isFinite(v)) return INVALID;
        return pack(to255(alpha(c[3])), to255(rgb[0]), to255(rgb[1]), to255(rgb[2]));
    }

    static long labFn(String args, boolean lch) {
        String[] c = components(args, 3);
        double L = Math.max(0, Math.min(100, numPct(c[0], 100)));
        double a = numPct(c[1], lch ? 150 : 125), b;
        if (lch) { double h = Math.toRadians(hue(c[2])), C = Math.max(0, a); a = C * Math.cos(h); b = C * Math.sin(h); }
        else b = numPct(c[2], 125);
        double[] rgb = labToSrgb(L, a, b);
        if (!Double.isFinite(rgb[0]) || !Double.isFinite(rgb[1]) || !Double.isFinite(rgb[2])) return INVALID;
        return pack(to255(alpha(c[3])), to255(rgb[0]), to255(rgb[1]), to255(rgb[2]));
    }

    static double[] labToSrgb(double L, double a, double b) {
        double fy = (L + 16) / 116;
        double[] f = {fy + a / 500, fy, fy - b / 200};
        for (int i = 0; i < 3; i++) f[i] = f[i] > 6.0 / 29 ? f[i]*f[i]*f[i] : (116*f[i]-16)/(24389.0/27);
        double x = f[0]*.9642956764, y = f[1], z = f[2]*.8251046025;
        double X = .9554734527*x-.0230985369*y+.0632593087*z;
        double Y = -.0283697069*x+1.0099954580*y+.02104139897*z;
        double Z = .0123140017*x-.0205076964*y+1.3303659366*z;
        double r = gamma(3.2409699419*X-1.5373831776*Y-.4986107603*Z);
        double g = gamma(-.9692436363*X+1.8759675015*Y+.0415550574*Z);
        double bb = gamma(.0556300797*X-.2039769589*Y+1.0569715142*Z);
        return new double[] {r, g, bb};
    }

    static double[] srgbToLab(double r, double g, double b) {
        r=linear(r); g=linear(g); b=linear(b);
        double X=.4123907993*r+.3575843394*g+.1804807884*b;
        double Y=.2126390059*r+.7151686788*g+.07219231536*b;
        double Z=.01933081872*r+.11919477979*g+.95053215225*b;
        double[] f={(1.0479298208*X+.0229467933*Y-.05019222954*Z)/.9642956764,
            .02962781569*X+.99043448457*Y-.01707382503*Z,
            (-.00924305815*X+.0150551449*Y+.7518742814*Z)/.8251046025};
        for(int i=0;i<3;i++) f[i]=f[i]>216.0/24389 ? Math.cbrt(f[i]) : ((24389.0/27)*f[i]+16)/116;
        return new double[] {116*f[1]-16,500*(f[0]-f[1]),200*(f[1]-f[2])};
    }

    static long colorFn(String args) {
        List<String> parts = CssParse.splitSpaces(args);
        if (parts.isEmpty()) return INVALID;
        String space = parts.get(0);
        if (!space.equals("srgb") && !space.equals("display-p3") && !space.equals("srgb-linear")) return INVALID;
        StringBuilder rest = new StringBuilder();
        for (int i = 1; i < parts.size(); i++) rest.append(i > 1 ? " " : "").append(parts.get(i));
        String[] c = components(rest.toString(), 3);
        double[] v = {numPct(c[0], 1), numPct(c[1], 1), numPct(c[2], 1)};
        if (space.equals("srgb-linear")) for (int i = 0; i < 3; i++) v[i] = gamma(v[i]);
        else if (space.equals("display-p3")) {
            double r = linear(v[0]), g = linear(v[1]), b = linear(v[2]);
            v = new double[] {gamma(1.2249401763*r-.2249401763*g), gamma(-.0420569547*r+1.0420569547*g),
                gamma(-.0196375546*r-.0786360456*g+1.0982736001*b)};
        }
        return pack(to255(alpha(c[3])), to255(v[0]), to255(v[1]), to255(v[2]));
    }

    /* OKLab <-> sRGB (Björn Ottosson's reference matrices), simple gamut clip. */
    static double[] oklabToSrgb(double L, double a, double b) {
        double l_ = L + 0.3963377774 * a + 0.2158037573 * b;
        double m_ = L - 0.1055613458 * a - 0.0638541728 * b;
        double s_ = L - 0.0894841775 * a - 1.2914855480 * b;
        double l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_;
        double r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
        double g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
        double bb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
        return new double[] {gamma(r), gamma(g), gamma(bb)};
    }

    static double[] srgbToOklab(double r, double g, double b) {
        r = linear(r);
        g = linear(g);
        b = linear(b);
        double l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
        double m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
        double s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
        return new double[] {0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s};
    }

    static double gamma(double x) {
        double v = x <= 0.0031308 ? 12.92 * x : 1.055 * Math.pow(Math.max(x, 0), 1 / 2.4) - 0.055;
        return Math.max(0, Math.min(1, v));
    }

    static double linear(double x) { return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); }

    /** color-mix(in srgb|oklab|oklch [hue-method], c1 [p1], c2 [p2]) with premultiplied alpha. */
    static long colorMix(String args, int depth, long currentColor) {
        List<String> parts = CssParse.splitTopLevel(args, ',');
        if (parts.size() != 3) return INVALID;
        List<String> in = CssParse.splitSpaces(parts.get(0));
        if (in.size() < 2 || !in.get(0).equals("in")) return INVALID;
        String space = in.get(1);
        if (!space.equals("srgb") && !space.equals("oklab") && !space.equals("oklch") && !space.equals("srgb-linear") && !space.equals("lab") && !space.equals("lch"))
            return INVALID;
        boolean polar = space.equals("oklch") || space.equals("lch");
        String method = "shorter";
        if (in.size() != 2) {
            if (!polar || in.size() != 4 || !in.get(3).equals("hue")) return INVALID;
            method = in.get(2);
            if (!method.equals("shorter") && !method.equals("longer") && !method.equals("increasing") && !method.equals("decreasing")) return INVALID;
        }
        double[] p = new double[2];
        long[] col = new long[2];
        boolean[] hasP = new boolean[2];
        for (int i = 0; i < 2; i++) {
            List<String> t = CssParse.splitSpaces(parts.get(i + 1));
            String colorTok = null;
            for (String x : t) {
                if (x.endsWith("%") && !Double.isNaN(CssParse.number(x.substring(0, x.length() - 1)))) {
                    if (hasP[i]) return INVALID;
                    p[i] = CssParse.number(x.substring(0, x.length() - 1)) / 100.0;
                    if (!Double.isFinite(p[i]) || p[i] < 0 || p[i] > 1) return INVALID;
                    hasP[i] = true;
                } else if (colorTok == null) colorTok = x;
                else return INVALID;
            }
            col[i] = colorTok == null ? INVALID : parseDepth(colorTok, depth + 1, currentColor);
            if (col[i] == INVALID || col[i] == CURRENT) return INVALID;
        }
        if (!hasP[0] && !hasP[1]) { p[0] = 0.5; p[1] = 0.5; }
        else if (!hasP[0]) p[0] = 1 - p[1];
        else if (!hasP[1]) p[1] = 1 - p[0];
        double sum = p[0] + p[1];
        if (sum <= 0) return INVALID;
        double mult = Math.min(sum, 1.0);
        double w0 = p[0] / sum, w1 = p[1] / sum;
        double[][] c = new double[2][];
        double[] a = new double[2];
        for (int i = 0; i < 2; i++) {
            int v = argb(col[i]);
            a[i] = ((v >>> 24) & 0xff) / 255.0;
            double r = ((v >> 16) & 0xff) / 255.0, g = ((v >> 8) & 0xff) / 255.0, b = (v & 0xff) / 255.0;
            if (space.equals("srgb")) c[i] = new double[] {r, g, b};
            else if (space.equals("srgb-linear")) c[i] = new double[] {linear(r), linear(g), linear(b)};
            else if(space.equals("lab") || space.equals("lch")) c[i] = srgbToLab(r, g, b);
            else c[i] = srgbToOklab(r, g, b);
            if (polar) {
                double C = Math.hypot(c[i][1], c[i][2]), H = Math.toDegrees(Math.atan2(c[i][2], c[i][1]));
                c[i][1] = C; c[i][2] = H < 0 ? H + 360 : H;
            }
        }
        if (polar) {
            if (c[0][1] < .00001 || a[0] == 0) c[0][2] = c[1][2];
            if (c[1][1] < .00001 || a[1] == 0) c[1][2] = c[0][2];
            double delta = c[1][2] - c[0][2];
            if (method.equals("shorter")) { if (delta > 180) c[0][2] += 360; else if (delta < -180) c[1][2] += 360; }
            else if (method.equals("longer")) { if (delta > 0 && delta < 180) c[0][2] += 360; else if (delta <= 0 && delta > -180) c[1][2] += 360; }
            else if (method.equals("increasing") && delta < 0) c[1][2] += 360;
            else if (method.equals("decreasing") && delta > 0) c[0][2] += 360;
        }
        double alpha = a[0] * w0 + a[1] * w1;
        double[] out = new double[3];
        for (int k = 0; k < 3; k++) {
            double pre = c[0][k] * a[0] * w0 + c[1][k] * a[1] * w1;
            out[k] = alpha > 0 ? pre / alpha : 0;
        }
        if (polar) {
            double h = Math.toRadians(c[0][2]*w0 + c[1][2]*w1), C = out[1];
            out[1] = C*Math.cos(h); out[2] = C*Math.sin(h);
        }
        double[] rgb;
        if (space.equals("srgb")) rgb = out;
        else if (space.equals("srgb-linear")) rgb = new double[] {gamma(out[0]), gamma(out[1]), gamma(out[2])};
        else if(space.equals("lab") || space.equals("lch")) rgb = labToSrgb(out[0], out[1], out[2]);
        else rgb = oklabToSrgb(out[0], out[1], out[2]);
        return pack(to255(alpha * mult), to255(rgb[0]), to255(rgb[1]), to255(rgb[2]));
    }

    public static String toHex(int argb) {
        return String.format("#%02x%02x%02x%02x", (argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff, (argb >>> 24) & 0xff);
    }

    /** Relative luminance (sRGB) of an opaque color, for status-bar icon contrast. */
    public static double luminance(int argb) {
        double r = linear(((argb >> 16) & 0xff) / 255.0), g = linear(((argb >> 8) & 0xff) / 255.0),
                b = linear((argb & 0xff) / 255.0);
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
}
