package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;

/**
 * Pure {@code text-overflow: ellipsis} semantics (CSS Overflow 3 §3.2 / CSS UI 4): it takes effect only for
 * unwrapped text ({@code white-space: nowrap|pre}) whose block container clips ({@code overflow} other than
 * {@code visible}); the overflowing end is replaced by U+2026 "…" so that the rendered string fits. Renderers use
 * the platform ellipsizer under exactly {@link #applies}; {@link #truncate} is the shared reference semantics.
 */
public final class TextEllipsis {
    private TextEllipsis() {}

    public static final String ELLIPSIS = "…";

    /** Width of a string in the measurer's units. */
    public interface Width {
        float of(String s);
    }

    /**
     * Whether ellipsis applies to text styled {@code text} inside block container {@code container} (for anonymous
     * text, its parent; for a text element, the element itself).
     */
    public static boolean applies(ComputedStyle text, ComputedStyle container) {
        if (text == null || container == null || !text.textOverflowEllipsis) return false;
        boolean nowrap = text.whiteSpace == ComputedStyle.WS_NOWRAP || text.whiteSpace == ComputedStyle.WS_PRE;
        return nowrap && container.overflowX != ComputedStyle.O_VISIBLE;
    }

    /** {@code text} if it fits in {@code maxWidth}, else the longest code-point prefix + "…" that fits (or "…"). */
    public static String truncate(String text, float maxWidth, Width w) {
        if (text.isEmpty() || w.of(text) <= maxWidth + 1e-3f) return text;
        int cps = text.codePointCount(0, text.length());
        int lo = 0, hi = cps - 1; // number of code points kept
        while (lo < hi) {
            int mid = (lo + hi + 1) >>> 1;
            String cand = text.substring(0, text.offsetByCodePoints(0, mid)) + ELLIPSIS;
            if (w.of(cand) <= maxWidth + 1e-3f) lo = mid;
            else hi = mid - 1;
        }
        String kept = text.substring(0, text.offsetByCodePoints(0, lo));
        int end = kept.length();
        while (end > 0 && kept.charAt(end - 1) == ' ') end--;
        return kept.substring(0, end) + ELLIPSIS;
    }
}
