package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Authored paint syntax tokenization; no cascade or layout value evaluation. */
public final class CssParse {
    private CssParse() {}

    /* ------------------------------------------------------------------ tokenizing */

    /** Split at {@code sep} outside parentheses / quotes; parts are trimmed (empty parts kept). */
    public static List<String> splitTopLevel(String s, char sep) {
        List<String> out = new ArrayList<String>();
        int depth = 0, start = 0;
        char quote = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (quote != 0) {
                if (c == '\\') i++;
                else if (c == quote) quote = 0;
            } else if (c == '"' || c == '\'') quote = c;
            else if (c == '(') depth++;
            else if (c == ')') depth--;
            else if (c == sep && depth == 0) {
                out.add(s.substring(start, i).trim());
                start = i + 1;
            }
        }
        out.add(s.substring(start).trim());
        return out;
    }

    /** Whitespace-separated components outside parentheses / quotes; a top-level "/" is its own token. */
    public static List<String> splitSpaces(String s) {
        List<String> out = new ArrayList<String>();
        StringBuilder cur = new StringBuilder();
        int depth = 0;
        char quote = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (quote != 0) {
                cur.append(c);
                if (c == '\\' && i + 1 < s.length()) cur.append(s.charAt(++i));
                else if (c == quote) quote = 0;
                continue;
            }
            if (c == '"' || c == '\'') {
                quote = c;
                cur.append(c);
            } else if (c == '(') {
                depth++;
                cur.append(c);
            } else if (c == ')') {
                depth--;
                cur.append(c);
            } else if (depth == 0 && Character.isWhitespace(c)) {
                if (cur.length() > 0) out.add(cur.toString());
                cur.delete(0, cur.length());
            } else if (depth == 0 && c == '/') {
                if (cur.length() > 0) out.add(cur.toString());
                cur.delete(0, cur.length());
                out.add("/");
            } else {
                cur.append(c);
            }
        }
        if (cur.length() > 0) out.add(cur.toString());
        return out;
    }

    public static String lower(String s) { return s.toLowerCase(Locale.ROOT); }

    /** Function name of a {@code name(...)} token (lowercase), or null. */
    public static String functionName(String tok) {
        int p = tok.indexOf('(');
        if (p <= 0 || !tok.endsWith(")")) return null;
        for (int i = 0; i < p; i++) {
            char c = tok.charAt(i);
            if (!(Character.isLetterOrDigit(c) || c == '-' || c == '_')) return null;
        }
        return lower(tok.substring(0, p));
    }

    public static String functionArgs(String tok) {
        int p = tok.indexOf('(');
        return tok.substring(p + 1, tok.length() - 1).trim();
    }

    /** Parses a whole CSS number token; NaN when invalid. */
    public static double number(String s) {
        int[] end = {0};
        double v = scanNumber(s, 0, end);
        if (Double.isNaN(v) || end[0] != s.length()) return Double.NaN;
        return v;
    }

    /** Scans a CSS number at {@code i}; end[0] receives the index after it. NaN if none. */
    static double scanNumber(String s, int i, int[] end) {
        int n = s.length(), j = i;
        if (j < n && (s.charAt(j) == '+' || s.charAt(j) == '-')) j++;
        int digits = 0;
        while (j < n && Character.isDigit(s.charAt(j))) { j++; digits++; }
        if (j < n && s.charAt(j) == '.') {
            int k = j + 1, frac = 0;
            while (k < n && Character.isDigit(s.charAt(k))) { k++; frac++; }
            if (frac > 0) { j = k; digits += frac; }
        }
        if (digits == 0) return Double.NaN;
        if (j < n && (s.charAt(j) == 'e' || s.charAt(j) == 'E')) {
            int k = j + 1;
            if (k < n && (s.charAt(k) == '+' || s.charAt(k) == '-')) k++;
            int ed = 0;
            while (k < n && Character.isDigit(s.charAt(k))) { k++; ed++; }
            if (ed > 0) j = k;
        }
        try {
            double v = Double.parseDouble(s.substring(i, j));
            end[0] = j;
            return v;
        } catch (NumberFormatException e) {
            return Double.NaN;
        }
    }

    /** Angle in degrees ({@code deg rad grad turn}; a bare 0 is allowed); NaN if invalid. */
    public static float angleDeg(String tok) {
        String t = lower(tok.trim());
        int[] end = {0};
        double v = scanNumber(t, 0, end);
        if (Double.isNaN(v)) return Float.NaN;
        String unit = t.substring(end[0]);
        switch (unit) {
            case "deg": return (float) v;
            case "rad": return (float) Math.toDegrees(v);
            case "grad": return (float) (v * 0.9);
            case "turn": return (float) (v * 360.0);
            case "": return v == 0 ? 0f : Float.NaN;
            default: return Float.NaN;
        }
    }

    /* ------------------------------------------------------------------ lengths */

    /** px per unit, or NaN (percent handled separately). */
}
