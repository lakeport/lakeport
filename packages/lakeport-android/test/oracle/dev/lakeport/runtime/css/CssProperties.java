package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Native property registry (docs 136 §2.1 Lynx-style subset v1 plus the logical and Tailwind CSS v4 forms that
 * lower to it): supported longhands, inheritance, logical-to-physical aliases (LTR) and shorthand expansion.
 * Shorthands expand to longhands before the cascade compares them, so {@code padding} and {@code padding-top}
 * compete exactly as in a browser; a shorthand containing {@code var()} is expanded after substitution
 * (pending-substitution value, CSS Variables 1 §3.2).
 */
public final class CssProperties {
    private CssProperties() {}

    static final String[] SIDES = {"top", "right", "bottom", "left"};
    static final String[] CORNERS = {"top-left", "top-right", "bottom-right", "bottom-left"};

    private static final Set<String> LONGHANDS = new HashSet<String>(Arrays.asList(
            "display", "position", "box-sizing", "aspect-ratio", "appearance",
            "width", "height", "min-width", "min-height", "max-width", "max-height",
            "margin-top", "margin-right", "margin-bottom", "margin-left",
            "padding-top", "padding-right", "padding-bottom", "padding-left",
            "border-top-width", "border-right-width", "border-bottom-width", "border-left-width",
            "border-top-style", "border-right-style", "border-bottom-style", "border-left-style",
            "border-top-color", "border-right-color", "border-bottom-color", "border-left-color",
            "border-top-left-radius", "border-top-right-radius", "border-bottom-right-radius", "border-bottom-left-radius",
            "outline-width", "outline-style", "outline-color", "outline-offset",
            "top", "right", "bottom", "left", "z-index",
            "flex-direction", "flex-wrap", "justify-content", "align-items", "align-self", "align-content",
            "justify-items", "justify-self", "flex-grow", "flex-shrink", "flex-basis", "order", "row-gap", "column-gap",
            "grid-template-columns", "grid-template-rows", "grid-template-areas", "grid-auto-rows", "grid-auto-flow",
            "grid-column-start", "grid-column-end", "grid-row-start", "grid-row-end",
            "overflow-x", "overflow-y", "visibility", "opacity", "pointer-events",
            "background-color", "background-image", "box-shadow",
            "color", "font-size", "font-weight", "font-style", "font-family", "line-height", "letter-spacing", "word-spacing",
            "text-align", "text-transform", "text-decoration-line", "white-space", "overflow-wrap", "word-break", "text-indent",
            "text-overflow", "-webkit-line-clamp",
            "content", "transform", "transform-origin", "translate", "rotate", "scale",
            "transition-property", "transition-duration", "transition-timing-function", "transition-delay",
            "animation-name", "animation-duration", "animation-timing-function", "animation-delay",
            "animation-iteration-count", "animation-direction", "animation-fill-mode"));

    /** Inherited longhands (CSS definitions; custom properties are always inherited). */
    private static final Set<String> INHERITED = new HashSet<String>(Arrays.asList(
            "color", "font-size", "font-weight", "font-style", "font-family", "line-height", "letter-spacing", "word-spacing",
            "text-align", "text-transform", "white-space", "overflow-wrap", "word-break", "text-indent",
            "visibility", "pointer-events"));

    /** Logical properties mapped to physical ones (horizontal-tb, ltr). */
    private static final Map<String, String> ALIASES = new HashMap<String, String>();

    /** Recognized syntax without native effect; resolver reports these as unsupported. */
    private static final Set<String> IGNORED = new HashSet<String>(Arrays.asList(
            "cursor", "user-select", "-webkit-user-select", "-webkit-tap-highlight-color", "-webkit-font-smoothing",
            "-moz-osx-font-smoothing", "text-rendering", "-webkit-text-size-adjust", "text-size-adjust",
            "font-feature-settings", "font-variation-settings", "tab-size", "-moz-tab-size",
            "will-change", "-webkit-box-orient", "scroll-behavior", "caret-color", "accent-color",
            "list-style", "list-style-type", "vertical-align", "border-collapse",
            "-webkit-text-decoration", "text-decoration-color", "text-decoration-style", "text-decoration-thickness",
            "text-underline-offset", "hyphens", "isolation",
            "font-display", "src", "color-scheme", "contain", "touch-action", "background-repeat",
            "background-position", "background-size", "background-clip", "background-origin", "background-attachment",
            "-webkit-background-clip", "resize", "object-fit", "object-position",
            "animation-play-state", "backface-visibility", "perspective", "backdrop-filter", "-webkit-backdrop-filter"));

    static {
        String[][] a = {
                {"padding-inline-start", "padding-left"}, {"padding-inline-end", "padding-right"},
                {"padding-block-start", "padding-top"}, {"padding-block-end", "padding-bottom"},
                {"margin-inline-start", "margin-left"}, {"margin-inline-end", "margin-right"},
                {"margin-block-start", "margin-top"}, {"margin-block-end", "margin-bottom"},
                {"inset-inline-start", "left"}, {"inset-inline-end", "right"},
                {"inset-block-start", "top"}, {"inset-block-end", "bottom"},
                {"border-inline-start-width", "border-left-width"}, {"border-inline-end-width", "border-right-width"},
                {"border-block-start-width", "border-top-width"}, {"border-block-end-width", "border-bottom-width"},
                {"border-inline-start-style", "border-left-style"}, {"border-inline-end-style", "border-right-style"},
                {"border-block-start-style", "border-top-style"}, {"border-block-end-style", "border-bottom-style"},
                {"border-inline-start-color", "border-left-color"}, {"border-inline-end-color", "border-right-color"},
                {"border-block-start-color", "border-top-color"}, {"border-block-end-color", "border-bottom-color"},
                {"border-start-start-radius", "border-top-left-radius"}, {"border-start-end-radius", "border-top-right-radius"},
                {"border-end-end-radius", "border-bottom-right-radius"}, {"border-end-start-radius", "border-bottom-left-radius"},
                {"grid-row-gap", "row-gap"}, {"grid-column-gap", "column-gap"}, {"line-clamp", "-webkit-line-clamp"},
                {"inline-size", "width"}, {"block-size", "height"}, {"min-inline-size", "min-width"},
                {"min-block-size", "min-height"}, {"max-inline-size", "max-width"}, {"max-block-size", "max-height"},
                {"-webkit-transform", "transform"}, {"-webkit-appearance", "appearance"}, {"-moz-appearance", "appearance"},
                {"word-wrap", "overflow-wrap"},
        };
        for (String[] p : a) ALIASES.put(p[0], p[1]);
    }

    private static final Map<String, String[]> SHORTHANDS = new HashMap<String, String[]>();

    static {
        SHORTHANDS.put("padding", sides("padding-", ""));
        SHORTHANDS.put("margin", sides("margin-", ""));
        SHORTHANDS.put("inset", new String[] {"top", "right", "bottom", "left"});
        SHORTHANDS.put("padding-inline", new String[] {"padding-left", "padding-right"});
        SHORTHANDS.put("padding-block", new String[] {"padding-top", "padding-bottom"});
        SHORTHANDS.put("margin-inline", new String[] {"margin-left", "margin-right"});
        SHORTHANDS.put("margin-block", new String[] {"margin-top", "margin-bottom"});
        SHORTHANDS.put("inset-inline", new String[] {"left", "right"});
        SHORTHANDS.put("inset-block", new String[] {"top", "bottom"});
        SHORTHANDS.put("gap", new String[] {"row-gap", "column-gap"});
        SHORTHANDS.put("grid-gap", new String[] {"row-gap", "column-gap"});
        SHORTHANDS.put("border-width", sides("border-", "-width"));
        SHORTHANDS.put("border-style", sides("border-", "-style"));
        SHORTHANDS.put("border-color", sides("border-", "-color"));
        SHORTHANDS.put("border-inline-width", new String[] {"border-left-width", "border-right-width"});
        SHORTHANDS.put("border-block-width", new String[] {"border-top-width", "border-bottom-width"});
        SHORTHANDS.put("border-inline-style", new String[] {"border-left-style", "border-right-style"});
        SHORTHANDS.put("border-block-style", new String[] {"border-top-style", "border-bottom-style"});
        SHORTHANDS.put("border-inline-color", new String[] {"border-left-color", "border-right-color"});
        SHORTHANDS.put("border-block-color", new String[] {"border-top-color", "border-bottom-color"});
        String[] all = new String[12];
        for (int i = 0; i < 4; i++) {
            String s = SIDES[i];
            SHORTHANDS.put("border-" + s, new String[] {"border-" + s + "-width", "border-" + s + "-style", "border-" + s + "-color"});
            all[i] = "border-" + s + "-width";
            all[4 + i] = "border-" + s + "-style";
            all[8 + i] = "border-" + s + "-color";
        }
        SHORTHANDS.put("border", all);
        SHORTHANDS.put("outline", new String[] {"outline-width", "outline-style", "outline-color"});
        SHORTHANDS.put("border-inline", new String[] {"border-left-width", "border-left-style", "border-left-color",
                "border-right-width", "border-right-style", "border-right-color"});
        SHORTHANDS.put("border-block", new String[] {"border-top-width", "border-top-style", "border-top-color",
                "border-bottom-width", "border-bottom-style", "border-bottom-color"});
        SHORTHANDS.put("border-inline-start", new String[] {"border-left-width", "border-left-style", "border-left-color"});
        SHORTHANDS.put("border-inline-end", new String[] {"border-right-width", "border-right-style", "border-right-color"});
        SHORTHANDS.put("border-block-start", new String[] {"border-top-width", "border-top-style", "border-top-color"});
        SHORTHANDS.put("border-block-end", new String[] {"border-bottom-width", "border-bottom-style", "border-bottom-color"});
        SHORTHANDS.put("border-radius", new String[] {"border-top-left-radius", "border-top-right-radius",
                "border-bottom-right-radius", "border-bottom-left-radius"});
        SHORTHANDS.put("flex", new String[] {"flex-grow", "flex-shrink", "flex-basis"});
        SHORTHANDS.put("flex-flow", new String[] {"flex-direction", "flex-wrap"});
        SHORTHANDS.put("background", new String[] {"background-color", "background-image"});
        SHORTHANDS.put("overflow", new String[] {"overflow-x", "overflow-y"});
        SHORTHANDS.put("grid-column", new String[] {"grid-column-start", "grid-column-end"});
        SHORTHANDS.put("grid-row", new String[] {"grid-row-start", "grid-row-end"});
        SHORTHANDS.put("grid-area", new String[] {"grid-row-start", "grid-column-start", "grid-row-end", "grid-column-end"});
        SHORTHANDS.put("place-items", new String[] {"align-items", "justify-items"});
        SHORTHANDS.put("place-self", new String[] {"align-self", "justify-self"});
        SHORTHANDS.put("place-content", new String[] {"align-content", "justify-content"});
        SHORTHANDS.put("text-decoration", new String[] {"text-decoration-line"});
        SHORTHANDS.put("transition", new String[] {"transition-property", "transition-duration", "transition-timing-function",
                "transition-delay"});
        SHORTHANDS.put("animation", new String[] {"animation-name", "animation-duration", "animation-timing-function",
                "animation-delay", "animation-iteration-count", "animation-direction", "animation-fill-mode"});
    }

    private static String[] sides(String pre, String post) {
        String[] o = new String[4];
        for (int i = 0; i < 4; i++) o[i] = pre + SIDES[i] + post;
        return o;
    }

    public static boolean isCustom(String p) { return p.startsWith("--"); }

    public static boolean isInherited(String p) { return INHERITED.contains(p); }

    public static boolean isLonghand(String p) { return LONGHANDS.contains(p); }

    public static boolean isShorthand(String p) { return SHORTHANDS.containsKey(p); }

    public static boolean isIgnored(String p) { return IGNORED.contains(p); }

    /** Physical longhand for a supported longhand or logical alias, else null. */
    public static String physical(String p) {
        if (LONGHANDS.contains(p)) return p;
        return ALIASES.get(p);
    }

    public static String[] longhandsOf(String shorthand) { return SHORTHANDS.get(shorthand); }

    public static Set<String> supportedLonghands() { return LONGHANDS; }

    /* ------------------------------------------------------------------ expansion */

    static final OracleCssParse.UnitContext N = OracleCssParse.UnitContext.NEUTRAL;

    static boolean isLength(String t, boolean pct, boolean neg) { return OracleCssParse.length(t, N, pct, neg) != null; }

    static boolean isGlobalKeyword(String t) {
        String l = CssParse.lower(t);
        return l.equals("inherit") || l.equals("initial") || l.equals("unset") || l.equals("revert") || l.equals("revert-layer");
    }

    static final Set<String> BORDER_STYLES = new HashSet<String>(Arrays.asList("none", "hidden", "solid", "dashed",
            "dotted", "double", "groove", "ridge", "inset", "outset"));

    static boolean isBorderWidth(String t) {
        String l = CssParse.lower(t);
        return l.equals("thin") || l.equals("medium") || l.equals("thick") || isLength(t, false, false);
    }

    /** 1-4 value box expansion in CSS order (top, right, bottom, left). */
    static String[] box4(List<String> v) {
        switch (v.size()) {
            case 1: return new String[] {v.get(0), v.get(0), v.get(0), v.get(0)};
            case 2: return new String[] {v.get(0), v.get(1), v.get(0), v.get(1)};
            case 3: return new String[] {v.get(0), v.get(1), v.get(2), v.get(1)};
            case 4: return new String[] {v.get(0), v.get(1), v.get(2), v.get(3)};
            default: return null;
        }
    }

    /**
     * Expands {@code shorthand: value} (var()-free) to its longhands, or null when the value is invalid.
     * A CSS-wide keyword sets every longhand to that keyword.
     */
    public static Map<String, String> expand(String shorthand, String value) {
        String[] longs = SHORTHANDS.get(shorthand);
        if (longs == null) return null;
        String v = value.trim();
        Map<String, String> out = new LinkedHashMap<String, String>();
        if (isGlobalKeyword(v)) {
            for (String l : longs) out.put(l, CssParse.lower(v));
            return out;
        }
        List<String> t = CssParse.splitSpaces(v);
        if (t.isEmpty()) return null;
        switch (shorthand) {
            case "padding": case "margin": case "inset": case "border-width": case "border-style": case "border-color": {
                String[] b = box4(t);
                if (b == null) return null;
                for (String x : b) {
                    boolean ok;
                    if (shorthand.equals("padding")) ok = isLength(x, true, false);
                    else if (shorthand.equals("margin") || shorthand.equals("inset")) ok = isLength(x, true, true) || CssParse.lower(x).equals("auto");
                    else if (shorthand.equals("border-width")) ok = isBorderWidth(x);
                    else if (shorthand.equals("border-style")) ok = BORDER_STYLES.contains(CssParse.lower(x));
                    else ok = CssColor.parse(x) != CssColor.INVALID;
                    if (!ok) return null;
                }
                for (int i = 0; i < 4; i++) out.put(longs[i], b[i]);
                return out;
            }
            case "padding-inline": case "padding-block": case "margin-inline": case "margin-block": case "inset-inline":
            case "inset-block": case "border-inline-width": case "border-block-width": case "border-inline-style":
            case "border-block-style": case "border-inline-color": case "border-block-color": {
                if (t.size() > 2) return null;
                String a = t.get(0), b = t.size() > 1 ? t.get(1) : t.get(0);
                for (String x : new String[] {a, b}) {
                    boolean ok;
                    if (shorthand.startsWith("padding")) ok = isLength(x, true, false);
                    else if (shorthand.endsWith("-width")) ok = isBorderWidth(x);
                    else if (shorthand.endsWith("-style")) ok = BORDER_STYLES.contains(CssParse.lower(x));
                    else if (shorthand.endsWith("-color")) ok = CssColor.parse(x) != CssColor.INVALID;
                    else ok = isLength(x, true, true) || CssParse.lower(x).equals("auto");
                    if (!ok) return null;
                }
                out.put(longs[0], a);
                out.put(longs[1], b);
                return out;
            }
            case "gap": case "grid-gap": {
                if (t.size() > 2) return null;
                for (String x : t) if (!(isLength(x, true, false) || CssParse.lower(x).equals("normal"))) return null;
                out.put("row-gap", t.get(0));
                out.put("column-gap", t.size() > 1 ? t.get(1) : t.get(0));
                return out;
            }
            case "border": case "border-top": case "border-right": case "border-bottom": case "border-left":
            case "border-inline": case "border-block": case "border-inline-start": case "border-inline-end":
            case "border-block-start": case "border-block-end": case "outline": {
                String w = null, s = null, c = null;
                for (String x : t) {
                    String l = CssParse.lower(x);
                    if (s == null && (BORDER_STYLES.contains(l) || (shorthand.equals("outline") && l.equals("auto")))) {
                        s = l.equals("auto") ? "solid" : l;
                    } else if (w == null && isBorderWidth(x)) w = x;
                    else if (c == null && (CssColor.parse(x) != CssColor.INVALID || (shorthand.equals("outline") && l.equals("invert")))) {
                        c = l.equals("invert") ? "currentcolor" : x;
                    } else return null;
                }
                if (w == null) w = "medium";
                if (s == null) s = "none";
                if (c == null) c = "currentcolor";
                for (String l : longs) out.put(l, l.endsWith("-width") ? w : l.endsWith("-style") ? s : c);
                return out;
            }
            case "border-radius": {
                int slash = t.indexOf("/");
                List<String> h = slash < 0 ? t : t.subList(0, slash), vv = slash < 0 ? null : t.subList(slash + 1, t.size());
                String[] hb = box4(h), vb = vv == null ? null : box4(vv);
                if (hb == null || (vv != null && vb == null)) return null;
                for (int i = 0; i < 4; i++) {
                    if (!isLength(hb[i], true, false) || (vb != null && !isLength(vb[i], true, false))) return null;
                    out.put(longs[i], vb == null ? hb[i] : hb[i] + " " + vb[i]);
                }
                return out;
            }
            case "flex": return expandFlex(t, out);
            case "flex-flow": {
                String d = null, w = null;
                for (String x : t) {
                    String l = CssParse.lower(x);
                    if (d == null && (l.equals("row") || l.equals("row-reverse") || l.equals("column") || l.equals("column-reverse"))) d = l;
                    else if (w == null && (l.equals("nowrap") || l.equals("wrap") || l.equals("wrap-reverse"))) w = l;
                    else return null;
                }
                out.put("flex-direction", d == null ? "row" : d);
                out.put("flex-wrap", w == null ? "nowrap" : w);
                return out;
            }
            case "background": return expandBackground(v, out);
            case "overflow": {
                if (t.size() > 2) return null;
                for (String x : t) if (!isOverflow(x)) return null;
                out.put("overflow-x", t.get(0));
                out.put("overflow-y", t.size() > 1 ? t.get(1) : t.get(0));
                return out;
            }
            case "grid-column": case "grid-row": {
                int slash = t.indexOf("/");
                if (slash >= 0 && t.subList(slash + 1, t.size()).contains("/")) return null;
                List<String> a = slash < 0 ? t : t.subList(0, slash), b = slash < 0 ? null : t.subList(slash + 1, t.size());
                if (a.isEmpty() || (b != null && b.isEmpty())) return null;
                String sa = join(a), sb = b == null ? null : join(b);
                if (!isGridLine(sa) || (sb != null && !isGridLine(sb))) return null;
                out.put(longs[0], sa);
                // Per CSS Grid 1 §8.4: omitted end copies custom-ident start, else auto.
                out.put(longs[1], sb != null ? sb : (GridAreas.isCustomIdent(sa) ? sa : "auto"));
                return out;
            }
            case "grid-area": {
                List<String> parts = new ArrayList<String>(4);
                List<String> cur = new ArrayList<String>();
                for (String tok : t) {
                    if (tok.equals("/")) {
                        if (cur.isEmpty()) return null;
                        parts.add(join(cur));
                        cur.clear();
                    } else {
                        cur.add(tok);
                    }
                }
                if (cur.isEmpty()) return null;
                parts.add(join(cur));
                if (parts.size() > 4) return null;
                for (String p : parts) if (!isGridLine(p)) return null;
                String rs = parts.get(0);
                String cs = parts.size() >= 2 ? parts.get(1) : (GridAreas.isCustomIdent(rs) ? rs : "auto");
                String re = parts.size() >= 3 ? parts.get(2) : (GridAreas.isCustomIdent(rs) ? rs : "auto");
                String ce = parts.size() >= 4 ? parts.get(3) : (GridAreas.isCustomIdent(cs) ? cs : "auto");
                out.put("grid-row-start", rs);
                out.put("grid-column-start", cs);
                out.put("grid-row-end", re);
                out.put("grid-column-end", ce);
                return out;
            }
            case "place-items": case "place-self": case "place-content": {
                if (t.size() > 2) return null;
                out.put(longs[0], CssParse.lower(t.get(0)));
                out.put(longs[1], CssParse.lower(t.size() > 1 ? t.get(1) : t.get(0)));
                return out;
            }
            case "text-decoration": {
                StringBuilder lines = new StringBuilder();
                for (String x : t) {
                    String l = CssParse.lower(x);
                    if (l.equals("underline") || l.equals("line-through") || l.equals("overline")) lines.append(lines.length() > 0 ? " " : "").append(l);
                    else if (l.equals("none")) { /* line none */ }
                    else if (!(BORDER_STYLES.contains(l) || l.equals("wavy") || CssColor.parse(x) != CssColor.INVALID || isLength(x, true, false) || l.equals("auto") || l.equals("from-font"))) return null;
                }
                out.put("text-decoration-line", lines.length() == 0 ? "none" : lines.toString());
                return out;
            }
            case "transition": return CssAnimation.expandTransition(v, out);
            case "animation": return CssAnimation.expandAnimation(v, out);
            default: return null;
        }
    }

    static String join(List<String> l) {
        StringBuilder b = new StringBuilder();
        for (String s : l) b.append(b.length() > 0 ? " " : "").append(s);
        return b.toString();
    }

    static boolean isOverflow(String x) {
        String l = CssParse.lower(x);
        return l.equals("visible") || l.equals("hidden") || l.equals("clip") || l.equals("auto") || l.equals("scroll");
    }

    static boolean isGridLine(String s) {
        String trimmed = s.trim();
        String l = CssParse.lower(trimmed);
        if (l.equals("auto")) return true;
        List<String> t = CssParse.splitSpaces(trimmed);
        if (t.size() == 2 && CssParse.lower(t.get(0)).equals("span")) {
            double n = CssParse.number(t.get(1));
            return !Double.isNaN(n) && n >= 1 && n == Math.floor(n);
        }
        if (t.size() == 1) {
            double n = CssParse.number(t.get(0));
            if (!Double.isNaN(n)) return n != 0 && n == Math.floor(n);
            return GridAreas.isCustomIdent(t.get(0));
        }
        return false;
    }

    static Map<String, String> expandFlex(List<String> t, Map<String, String> out) {
        if (t.size() == 1) {
            String l = CssParse.lower(t.get(0));
            if (l.equals("none")) return put3(out, "0", "0", "auto");
            if (l.equals("auto")) return put3(out, "1", "1", "auto");
            if (l.equals("initial")) return put3(out, "0", "1", "auto");
        }
        // [ <grow> <shrink>? || <basis> ]: the factors are contiguous; a unitless 0 after two factors is the basis.
        String grow = null, shrink = null, basis = null;
        boolean factorsClosed = false; // a basis interrupted the factor run
        for (String x : t) {
            double n = CssParse.number(x);
            if (!Double.isNaN(n)) {
                if (n < 0) return null;
                if (grow == null && !factorsClosed) grow = x;
                else if (grow != null && shrink == null && !factorsClosed && basis == null) shrink = x;
                else if (grow != null && shrink != null && basis == null && n == 0) basis = "0px";
                else return null;
                continue;
            }
            String l = CssParse.lower(x);
            if (basis == null && (l.equals("auto") || l.equals("content") || isLength(x, true, false))) {
                basis = x;
                if (grow != null) factorsClosed = true;
                continue;
            }
            return null;
        }
        // flex: <grow> [<shrink>] [<basis>] : omitted basis is 0%, omitted grow/shrink are 1.
        return put3(out, grow == null ? "1" : grow, shrink == null ? "1" : shrink, basis == null ? "0%" : basis);
    }

    static Map<String, String> put3(Map<String, String> out, String g, String s, String b) {
        out.put("flex-grow", g);
        out.put("flex-shrink", s);
        out.put("flex-basis", b);
        return out;
    }

    /** background: final layer color + first gradient image; url()/position/size/repeat parts are ignored. */
    static Map<String, String> expandBackground(String v, Map<String, String> out) {
        List<String> layers = CssParse.splitTopLevel(v, ',');
        String color = null, image = null;
        for (int li = 0; li < layers.size(); li++) {
            for (String x : CssParse.splitSpaces(layers.get(li))) {
                String l = CssParse.lower(x);
                String fn = CssParse.functionName(l);
                if (fn != null && fn.endsWith("gradient")) {
                    if (image == null) image = x;
                    continue;
                }
                if (fn != null && (fn.equals("url") || fn.equals("image-set"))) continue;
                if (l.equals("none") || l.equals("/") || isPositionOrRepeatKeyword(l) || isLength(x, true, true)) continue;
                long c = CssColor.parse(x);
                if (c != CssColor.INVALID) {
                    if (li != layers.size() - 1 || color != null) return null;
                    color = x;
                    continue;
                }
                return null;
            }
        }
        out.put("background-color", color == null ? "transparent" : color);
        out.put("background-image", image == null ? "none" : image);
        return out;
    }

    static boolean isPositionOrRepeatKeyword(String l) {
        switch (l) {
            case "left": case "right": case "top": case "bottom": case "center": case "repeat": case "no-repeat":
            case "repeat-x": case "repeat-y": case "space": case "round": case "cover": case "contain": case "fixed":
            case "scroll": case "local": case "border-box": case "padding-box": case "content-box": case "auto":
                return true;
            default:
                return false;
        }
    }
}
