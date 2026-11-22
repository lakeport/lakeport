package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;

/**
 * Deterministic host measurer: every code point advances {@code 0.5em + letter-spacing}; greedy wrapping at
 * spaces; an over-long word overflows (CSS {@code overflow-wrap: normal}); line height is the computed CSS line
 * height. It exists so layout results are exact and reproducible on the host JVM; it is not a font model.
 */
public final class MonospaceTextMeasurer implements TextMeasurer {
    private final float fontScale;

    public MonospaceTextMeasurer() { this(1f); }

    public MonospaceTextMeasurer(float fontScale) { this.fontScale = fontScale; }

    float fontPx(ComputedStyle s) { return s.fontSize * fontScale; }

    float advance(ComputedStyle s) { return 0.5f * fontPx(s) + s.letterSpacing; }

    float spaceAdvance(ComputedStyle s) { return advance(s) + s.wordSpacing * fontScale; }

    static int cps(String w) { return w.codePointCount(0, w.length()); }

    @Override
    public float lineHeight(ComputedStyle s) { return s.lineHeightPx(fontPx(s)); }

    @Override
    public float fontAscent(ComputedStyle s) { return fontPx(s) * 0.8f; }

    @Override
    public float fontDescent(ComputedStyle s) { return fontPx(s) * 0.2f; }

    @Override
    public float measureRun(String run, ComputedStyle s) {
        if (run == null || run.isEmpty()) return 0f;
        float adv = advance(s), spAdv = spaceAdvance(s), sum = 0f;
        for (int i = 0; i < run.length(); ) {
            int cp = run.codePointAt(i);
            i += Character.charCount(cp);
            sum += cp == ' ' ? spAdv : adv;
        }
        return Math.max(0f, sum);
    }

    @Override
    public Size measure(String text, ComputedStyle s, float maxWidth, int maxLines) {
        float lh = lineHeight(s);
        if (text.isEmpty()) return new Size(0, 0, 0);
        float adv = advance(s), spAdv = spaceAdvance(s);
        boolean wrap = s.whiteSpace != ComputedStyle.WS_NOWRAP && s.whiteSpace != ComputedStyle.WS_PRE;
        boolean breakAll = wrap && s.wordBreak == ComputedStyle.WB_BREAK_ALL;
        boolean emergencyBreak = wrap && (s.overflowWrap == ComputedStyle.OW_ANYWHERE
                || s.overflowWrap == ComputedStyle.OW_BREAK_WORD
                || s.wordBreak == ComputedStyle.WB_BREAK_WORD);
        float widest = 0;
        int lines = 0;
        for (String para : text.split("\n", -1)) {
            if (!wrap || Float.isInfinite(maxWidth)) {
                widest = Math.max(widest, measureRun(para, s));
                lines++;
                continue;
            }
            if (breakAll) {
                lines++;
                float line = 0;
                for (int i = 0; i < para.length(); ) {
                    int cp = para.codePointAt(i);
                    i += Character.charCount(cp);
                    float cw = cp == ' ' ? spAdv : adv;
                    if (line > 0 && line + cw > maxWidth + 0.001f) {
                        widest = Math.max(widest, line);
                        lines++;
                        line = cw == spAdv && cp == ' ' ? 0 : cw;
                    } else {
                        line += cw;
                    }
                }
                widest = Math.max(widest, line);
                continue;
            }
            float line = 0;
            boolean empty = true;
            lines++;
            for (String word : para.split(" ", -1)) {
                float w = cps(word) * adv;
                if (!empty && line + spAdv + w > maxWidth + 0.001f) {
                    widest = Math.max(widest, line);
                    lines++;
                    line = 0;
                    empty = true;
                }
                if (empty) {
                    if (emergencyBreak && adv > 0 && w > maxWidth + 0.001f) {
                        int perLine = Math.max(1, (int) Math.floor((maxWidth + 0.001f) / adv));
                        int rem = cps(word);
                        while (rem > perLine) {
                            widest = Math.max(widest, perLine * adv);
                            lines++;
                            rem -= perLine;
                        }
                        line = rem * adv;
                    } else {
                        line = w;
                    }
                    empty = false;
                } else {
                    line += spAdv + w;
                }
            }
            widest = Math.max(widest, line);
        }
        if (maxLines > 0 && lines > maxLines) lines = maxLines;
        float minFloor = (breakAll || emergencyBreak) ? Math.min(widest, adv) : longestWord(text, adv);
        float w = Float.isInfinite(maxWidth) ? widest : Math.min(widest, Math.max(maxWidth, minFloor));
        return new Size(w, lines * lh, lines);
    }

    static float longestWord(String text, float adv) {
        float m = 0;
        for (String w : text.split("[ \n]")) m = Math.max(m, cps(w) * adv);
        return m;
    }

    @Override
    public float minContentWidth(String text, ComputedStyle s) {
        if (text.isEmpty()) return 0;
        if (s.whiteSpace == ComputedStyle.WS_NOWRAP || s.whiteSpace == ComputedStyle.WS_PRE) {
            return measure(text, s, Float.POSITIVE_INFINITY, 0).width;
        }
        if (s.wordBreak == ComputedStyle.WB_BREAK_ALL
                || s.wordBreak == ComputedStyle.WB_BREAK_WORD
                || s.overflowWrap == ComputedStyle.OW_ANYWHERE) {
            return Math.max(0f, advance(s));
        }
        return longestWord(text, advance(s));
    }
}
