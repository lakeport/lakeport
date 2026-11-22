package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;

/**
 * Text measurement port of the layout engine (dp in, dp out). The Android implementation uses
 * {@code StaticLayout} with the same paint the {@code TextView} draws with; host tests use the deterministic
 * {@link MonospaceTextMeasurer}. Text arrives already transformed ({@link TextTransform}).
 */
public interface TextMeasurer {
    /** Result of one measurement. */
    final class Size {
        public final float width, height;
        public final int lines;

        public Size(float width, float height, int lines) {
            this.width = width;
            this.height = height;
            this.lines = lines;
        }
    }

    /**
     * Lays {@code text} out with {@code style} in at most {@code maxWidth} dp ({@link Float#POSITIVE_INFINITY} =
     * unconstrained, i.e. max-content); {@code maxLines} 0 = unlimited.
     */
    Size measure(String text, ComputedStyle style, float maxWidth, int maxLines);

    /** Width of the longest unbreakable segment (CSS min-content of the text run). */
    float minContentWidth(String text, ComputedStyle style);

    /** Used line height (dp) for this style (one empty line, e.g. an empty input). */
    float lineHeight(ComputedStyle style);

    /** Typographic ascent above baseline (dp) for {@code style} (CSS 2.1 §10.8.1). */
    default float fontAscent(ComputedStyle style) {
        return style.fontSize * 0.8f;
    }

    /** Typographic descent below baseline (dp, positive downward) for {@code style} (CSS 2.1 §10.8.1). */
    default float fontDescent(ComputedStyle style) {
        return style.fontSize * 0.2f;
    }

    /** Exact advance width (dp) of a single-line pre-normalized run (including letter-spacing and word-spacing). */
    default float measureRun(String run, ComputedStyle style) {
        if (run == null || run.isEmpty()) return 0f;
        return measure(run, style, Float.POSITIVE_INFINITY, 0).width;
    }
}
