package dev.lakeport.runtime.layout;

import android.content.res.AssetManager;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.os.Build;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;

import dev.lakeport.runtime.css.ComputedStyle;

import java.io.File;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * {@link TextMeasurer} over Android {@link StaticLayout} using exactly the paint configuration the renderer gives
 * its {@code TextView}s ({@link #configure}): px size = CSS px x density x font scale, CSS weight/italic/family
 * (including bundled custom {@code .ttf} fonts from assets or a configured {@code fontsDir}), letter-spacing in em,
 * CSS line height as line-spacing extra, simple break strategy, no hyphenation, no font padding.
 */
public final class AndroidTextMeasurer implements TextMeasurer {
    private static volatile AssetManager assetManager;
    private static volatile File fontsDir;
    private static final Map<String, Typeface> customFontCache = new ConcurrentHashMap<String, Typeface>();
    private static final Map<String, Boolean> missingFontCache = new ConcurrentHashMap<String, Boolean>();

    private final float density, fontScale;
    private final TextPaint paint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    /** Bounded 2,048-entry LRU (pure {@link TextMeasureCache}; hit/miss counters exposed for diagnostics). */
    private final TextMeasureCache<Size> cache = new TextMeasureCache<Size>(TextMeasureCache.DEFAULT_CAPACITY);
    private final TextMeasureCache<Float> minCache = new TextMeasureCache<Float>(TextMeasureCache.DEFAULT_CAPACITY);

    public AndroidTextMeasurer(float density, float fontScale) {
        this.density = density;
        this.fontScale = fontScale;
    }

    /** Configures Android {@code AssetManager} and/or filesystem {@code fontsDir} for custom {@code font-family} resolution. */
    public static void configureFonts(AssetManager assets, File dir) {
        assetManager = assets;
        fontsDir = dir;
        customFontCache.clear();
        missingFontCache.clear();
    }

    public float density() { return density; }

    public float fontScale() { return fontScale; }

    public float fontPx(ComputedStyle s) { return s.fontSize * density * fontScale; }

    /** Typeface for a CSS font-family list + weight + style (custom bundled .ttf first; API 28+ exact weights). */
    public static Typeface typeface(ComputedStyle s) {
        boolean bold = s.fontWeight >= 600;
        Typeface family = Typeface.SANS_SERIF;
        for (String f : s.fontFamily.split(",")) {
            String n = f.trim();
            if (n.isEmpty()) continue;
            Typeface custom = loadBundledFamily(n, bold);
            if (custom != null) {
                return weightedCustom(custom, n, s.fontWeight, s.italic);
            }
            if (n.equals("serif") || n.equals("ui-serif") || n.equals("georgia") || n.contains("times")) { family = Typeface.SERIF; break; }
            if (n.equals("monospace") || n.equals("ui-monospace") || n.contains("mono") || n.equals("menlo") || n.equals("consolas")
                    || n.equals("courier new")) { family = Typeface.MONOSPACE; break; }
            if (n.equals("sans-serif") || n.equals("system-ui") || n.equals("ui-sans-serif") || n.equals("-apple-system")
                    || n.equals("roboto") || n.equals("inter")) { family = Typeface.SANS_SERIF; break; }
        }
        return weighted(family, s.fontWeight, s.italic);
    }

    private static Typeface loadBundledFamily(String lowerFamily, boolean bold) {
        String[] candidates;
        if (lowerFamily.equals("ahem")) {
            candidates = new String[] {"Ahem.ttf", "ahem.ttf"};
        } else if (lowerFamily.equals("lakeportsans") || lowerFamily.equals("lakeport sans") || lowerFamily.equals("lakeport-sans")) {
            candidates = bold
                    ? new String[] {"LakeportSans-Bold.ttf", "LakeportSans-Regular.ttf", "LakeportSans.ttf"}
                    : new String[] {"LakeportSans-Regular.ttf", "LakeportSans.ttf"};
        } else if (lowerFamily.equals("inter")) {
            candidates = bold
                    ? new String[] {"Inter-Bold.ttf", "Inter-Regular.ttf", "Inter.ttf"}
                    : new String[] {"Inter-Regular.ttf", "Inter.ttf"};
        } else if (isGenericFamily(lowerFamily)) {
            return null;
        } else {
            String title = Character.toUpperCase(lowerFamily.charAt(0)) + lowerFamily.substring(1);
            candidates = bold
                    ? new String[] {title + "-Bold.ttf", title + "-Regular.ttf", title + ".ttf", lowerFamily + ".ttf"}
                    : new String[] {title + "-Regular.ttf", title + ".ttf", lowerFamily + ".ttf"};
        }
        for (String fileName : candidates) {
            Typeface tf = loadFontFile(fileName);
            if (tf != null) return tf;
        }
        return null;
    }

    private static boolean isGenericFamily(String n) {
        return n.equals("sans-serif") || n.equals("serif") || n.equals("monospace") || n.equals("system-ui")
                || n.equals("ui-sans-serif") || n.equals("ui-serif") || n.equals("ui-monospace")
                || n.equals("-apple-system") || n.equals("roboto") || n.equals("georgia")
                || n.equals("menlo") || n.equals("consolas") || n.equals("courier new") || n.contains("times");
    }

    private static Typeface loadFontFile(String fileName) {
        Typeface cached = customFontCache.get(fileName);
        if (cached != null) return cached;
        if (missingFontCache.containsKey(fileName)) return null;
        File dir = fontsDir;
        if (dir != null) {
            File f = new File(dir, fileName);
            if (f.isFile()) {
                try {
                    Typeface tf = Typeface.createFromFile(f);
                    if (tf != null) {
                        customFontCache.put(fileName, tf);
                        return tf;
                    }
                } catch (RuntimeException ignored) {
                }
            }
        }
        AssetManager am = assetManager;
        if (am != null) {
            for (String path : new String[] {"fonts/" + fileName, fileName}) {
                try {
                    Typeface tf = Typeface.createFromAsset(am, path);
                    if (tf != null) {
                        customFontCache.put(fileName, tf);
                        return tf;
                    }
                } catch (RuntimeException ignored) {
                }
            }
        }
        missingFontCache.put(fileName, Boolean.TRUE);
        return null;
    }

    static Typeface weightedCustom(Typeface base, String lowerFamily, int weight, boolean italic) {
        if (lowerFamily.equals("ahem") && !italic) return base;
        return weighted(base, weight, italic);
    }

    static Typeface weighted(Typeface family, int weight, boolean italic) {
        if (Build.VERSION.SDK_INT >= 28) return Typeface.create(family, Math.max(1, Math.min(1000, weight)), italic);
        int style = (weight >= 600 ? Typeface.BOLD : Typeface.NORMAL) | (italic ? Typeface.ITALIC : 0);
        return Typeface.create(family, style);
    }

    /** Applies the CSS text metrics to a paint (shared with TextView configuration). */
    public void configure(TextPaint p, ComputedStyle s) {
        float px = fontPx(s);
        p.setTextSize(px);
        p.setTypeface(typeface(s));
        p.setLetterSpacing(s.fontSize > 0 ? s.letterSpacing / s.fontSize : 0);
        p.setUnderlineText((s.decorationsInEffect & ComputedStyle.TD_UNDERLINE) != 0);
        p.setStrikeThruText((s.decorationsInEffect & ComputedStyle.TD_LINE_THROUGH) != 0);
    }

    /** Line-spacing extra (px) that turns the font's natural line into the CSS line height. */
    public float spacingAdd(TextPaint p, ComputedStyle s) {
        return s.lineHeightPx(fontPx(s)) - p.getFontMetricsInt(null);
    }

    /** Cache key: (text, family, size, weight, letter-spacing, width bucket) + the other measurement inputs. */
    static TextMeasureCache.Key key(String text, ComputedStyle s, float bucket, int maxLines) {
        String variant = (s.italic ? "i" : "n") + s.lineHeightKind + ":" + s.lineHeight + ":" + s.whiteSpace + ":" + maxLines
                + (s.textOverflowEllipsis ? ":e" : "")
                + (s.wordSpacing != 0f ? ":ws" + s.wordSpacing : "")
                + (s.overflowWrap != ComputedStyle.OW_NORMAL ? ":ow" + s.overflowWrap : "")
                + (s.wordBreak != ComputedStyle.WB_NORMAL ? ":wb" + s.wordBreak : "");
        return new TextMeasureCache.Key(text, s.fontFamily, s.fontSize, s.fontWeight, s.letterSpacing, bucket, variant);
    }

    public TextMeasureCache<Size> cache() { return cache; }

    public long cacheHits() { return cache.hits() + minCache.hits(); }

    public long cacheMisses() { return cache.misses() + minCache.misses(); }

    @Override
    public float lineHeight(ComputedStyle s) { return s.lineHeightPx(fontPx(s)) / density; }

    @Override
    public float fontAscent(ComputedStyle s) {
        configure(paint, s);
        Paint.FontMetrics fm = paint.getFontMetrics();
        return Math.max(0f, -fm.ascent) / density;
    }

    @Override
    public float fontDescent(ComputedStyle s) {
        configure(paint, s);
        Paint.FontMetrics fm = paint.getFontMetrics();
        return Math.max(0f, fm.descent) / density;
    }

    private static int countSpaces(CharSequence cs, int start, int end) {
        int n = 0;
        for (int i = start; i < end; i++) if (cs.charAt(i) == ' ') n++;
        return n;
    }

    @Override
    public float measureRun(String run, ComputedStyle s) {
        if (run == null || run.isEmpty()) return 0f;
        configure(paint, s);
        float px = paint.measureText(run) + countSpaces(run, 0, run.length()) * s.wordSpacing * density * fontScale;
        return Math.max(0f, px / density);
    }

    @Override
    public Size measure(String text, ComputedStyle s, float maxWidth, int maxLines) {
        if (text.isEmpty()) return new Size(0, 0, 0);
        boolean nowrap = s.whiteSpace == ComputedStyle.WS_NOWRAP || s.whiteSpace == ComputedStyle.WS_PRE;
        float effWidth = TextMeasureCache.bucket(nowrap ? Float.POSITIVE_INFINITY : maxWidth); // lay out at the bucket
        int effLines = maxLines > 0 ? maxLines : (nowrap && s.textOverflowEllipsis ? 1 : 0);
        TextMeasureCache.Key k = key(text, s, effWidth, effLines);
        Size c = cache.get(k);
        if (c != null) return c;
        configure(paint, s);
        float wsPx = s.wordSpacing * density * fontScale;
        int widthPx;
        if (Float.isInfinite(effWidth)) {
            float desired = Layout.getDesiredWidth(text, paint) + countSpaces(text, 0, text.length()) * wsPx;
            widthPx = Math.max(1, (int) Math.ceil(desired) + 1);
        } else {
            widthPx = Math.max(1, (int) Math.floor(effWidth * density + 1e-3f));
        }
        StaticLayout l = StaticLayout.Builder.obtain(text, 0, text.length(), paint, widthPx)
                .setIncludePad(false)
                .setLineSpacing(spacingAdd(paint, s), 1f)
                .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE)
                .setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
                .setMaxLines(effLines > 0 ? effLines : Integer.MAX_VALUE)
                .build();
        float w = 0;
        int lines = l.getLineCount();
        for (int i = 0; i < lines; i++) {
            int ls = l.getLineStart(i), le = l.getLineEnd(i);
            while (le > ls && (text.charAt(le - 1) == ' ' || text.charAt(le - 1) == '\n')) le--;
            float lw = l.getLineWidth(i) + (wsPx != 0f ? countSpaces(text, ls, le) * wsPx : 0f);
            w = Math.max(w, lw);
        }
        float h = Math.max(l.getHeight(), lines * s.lineHeightPx(fontPx(s)));
        float reportedW = (nowrap && s.textOverflowEllipsis && !Float.isInfinite(maxWidth))
                ? Math.min((float) Math.ceil(w + 1f) / density, maxWidth)
                : (float) Math.ceil(w + 1f) / density;
        Size out = new Size(reportedW, h / density, lines);
        cache.put(k, out);
        return out;
    }

    @Override
    public float minContentWidth(String text, ComputedStyle s) {
        if (s.whiteSpace == ComputedStyle.WS_NOWRAP || s.whiteSpace == ComputedStyle.WS_PRE) {
            return s.textOverflowEllipsis ? 0f : measure(text, s, Float.POSITIVE_INFINITY, 0).width;
        }
        TextMeasureCache.Key k = key(text, s, -1f, 0);
        Float hit = minCache.get(k);
        if (hit != null) return hit;
        configure(paint, s);
        float m = 0;
        if (s.wordBreak == ComputedStyle.WB_BREAK_ALL
                || s.wordBreak == ComputedStyle.WB_BREAK_WORD
                || s.overflowWrap == ComputedStyle.OW_ANYWHERE) {
            for (int i = 0; i < text.length(); ) {
                int cp = text.codePointAt(i);
                int n = Character.charCount(cp);
                if (cp != ' ' && cp != '\n' && cp != '\t') m = Math.max(m, paint.measureText(text, i, i + n));
                i += n;
            }
        } else {
            for (String w : text.split("[ \n]")) if (!w.isEmpty()) m = Math.max(m, paint.measureText(w));
        }
        float out = m == 0f ? 0f : (float) Math.ceil(m + 1) / density;
        minCache.put(k, out);
        return out;
    }

    public void clear() {
        cache.clear();
        minCache.clear();
    }
}
