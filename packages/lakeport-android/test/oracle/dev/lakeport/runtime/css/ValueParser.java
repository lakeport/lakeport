package dev.lakeport.runtime.css;

import java.util.HashMap;

/**
 * {@code var()} substitution (CSS Variables 1 §3) and parse-time validation of declarations. Validation uses the
 * same code path as computation ({@link StyleComputer#applyValue}) against a neutral context, so a value the
 * engine accepts at parse time is exactly a value it can compute.
 */
public final class ValueParser {
    private ValueParser() {}

    /** Resolves a custom property reference; null means missing or guaranteed-invalid. */
    public interface Lookup {
        String get(String name);
    }

    public static boolean hasVar(String raw) { return indexOfVar(raw, 0) >= 0; }

    public static boolean isGlobalKeyword(String raw) { return CssProperties.isGlobalKeyword(raw.trim()); }

    static int indexOfVar(String s, int from) {
        for (int i = from; i + 4 <= s.length(); i++) {
            char c = s.charAt(i);
            if ((c == 'v' || c == 'V') && (s.charAt(i + 1) == 'a' || s.charAt(i + 1) == 'A')
                    && (s.charAt(i + 2) == 'r' || s.charAt(i + 2) == 'R') && s.charAt(i + 3) == '(') {
                if (i > 0) {
                    char p = s.charAt(i - 1);
                    if (Character.isLetterOrDigit(p) || p == '-' || p == '_') continue;
                }
                return i;
            }
        }
        return -1;
    }

    static int matchParen(String s, int open) {
        int depth = 0;
        char quote = 0;
        for (int i = open; i < s.length(); i++) {
            char c = s.charAt(i);
            if (quote != 0) {
                if (c == '\\') i++;
                else if (c == quote) quote = 0;
                continue;
            }
            if (c == '"' || c == '\'') quote = c;
            else if (c == '(') depth++;
            else if (c == ')' && --depth == 0) return i;
        }
        return -1;
    }

    static int topLevelComma(String s) {
        int depth = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '(') depth++;
            else if (c == ')') depth--;
            else if (c == ',' && depth == 0) return i;
        }
        return -1;
    }

    /**
     * Replaces every {@code var(--name[, fallback])}; a missing reference uses its (recursively substituted)
     * fallback; with no fallback the whole value is invalid at computed-value time (returns null).
     */
    public static String substitute(String s, Lookup lk) {
        int i = indexOfVar(s, 0);
        if (i < 0) return s;
        StringBuilder out = new StringBuilder();
        int pos = 0;
        while (i >= 0) {
            out.append(s, pos, i);
            int open = i + 3;
            int close = matchParen(s, open);
            if (close < 0) return null;
            String inner = s.substring(open + 1, close);
            int comma = topLevelComma(inner);
            String name = (comma < 0 ? inner : inner.substring(0, comma)).trim();
            if (!name.startsWith("--") || name.length() < 3) return null;
            String val = lk.get(name);
            if (val == null) {
                if (comma < 0) return null;
                String fb = substitute(inner.substring(comma + 1), lk);
                if (fb == null) return null;
                val = fb.trim();
            }
            out.append(val);
            pos = close + 1;
            i = indexOfVar(s, pos);
        }
        out.append(s.substring(pos));
        return out.toString();
    }

    private static final ViewportContext NEUTRAL_VP = new ViewportContext(1000, 1000, 1, false);

    /** True when {@code raw} (var()-free) is a valid value of longhand {@code prop}. */
    static boolean validate(String prop, String raw) {
        ComputedStyle scratch = new ComputedStyle();
        StyleComputer sc = new StyleComputer(scratch, null, NEUTRAL_VP, new HashMap<String, CssCascadeResolver.Declared>());
        sc.ctx = OracleCssParse.UnitContext.NEUTRAL;
        return sc.applyValue(prop, raw);
    }
}
