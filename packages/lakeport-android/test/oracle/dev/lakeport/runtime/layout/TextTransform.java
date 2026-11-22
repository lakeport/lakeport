package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;

import java.util.Locale;

/** {@code text-transform} and {@code white-space} collapsing, shared by measurement and native drawing. */
public final class TextTransform {
    private TextTransform() {}

    public static String apply(String text, ComputedStyle s) {
        if (text == null) return "";
        String t = text;
        if (s.whiteSpace == ComputedStyle.WS_NORMAL || s.whiteSpace == ComputedStyle.WS_NOWRAP) t = collapse(t, false);
        else if (s.whiteSpace == ComputedStyle.WS_PRE_LINE) t = collapse(t, true);
        switch (s.textTransform) {
            case ComputedStyle.TT_UPPERCASE: return t.toUpperCase(Locale.ROOT);
            case ComputedStyle.TT_LOWERCASE: return t.toLowerCase(Locale.ROOT);
            case ComputedStyle.TT_CAPITALIZE: return capitalize(t);
            default: return t;
        }
    }

    /** CSS white-space collapsing: runs of spaces/tabs (and newlines unless kept) become one space; trimmed. */
    static String collapse(String t, boolean keepNewlines) {
        StringBuilder b = new StringBuilder(t.length());
        boolean space = false;
        for (int i = 0; i < t.length(); i++) {
            char c = t.charAt(i);
            if (c == '\n' && keepNewlines) {
                while (b.length() > 0 && b.charAt(b.length() - 1) == ' ') b.deleteCharAt(b.length() - 1);
                b.append('\n');
                space = false;
            } else if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f') {
                space = true;
            } else {
                if (space && b.length() > 0 && b.charAt(b.length() - 1) != '\n') b.append(' ');
                space = false;
                b.append(c);
            }
        }
        return b.toString();
    }

    static String capitalize(String t) {
        StringBuilder b = new StringBuilder(t.length());
        boolean start = true;
        for (int i = 0; i < t.length(); ) {
            int cp = t.codePointAt(i);
            i += Character.charCount(cp);
            if (start && Character.isLetter(cp)) {
                b.appendCodePoint(Character.toTitleCase(cp));
                start = false;
            } else {
                b.appendCodePoint(cp);
                if (Character.isWhitespace(cp)) start = true;
                else if (Character.isLetterOrDigit(cp)) start = false;
            }
        }
        return b.toString();
    }
}
