package dev.lakeport.runtime.layout;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Bounded LRU cache of text measurements (pure, no {@code android.*}, host-tested). The key is
 * {@code (text, fontFamily, fontSize, fontWeight, letterSpacing, maxWidthBucket)} plus a {@code variant} string for
 * the remaining inputs that change a measurement (italic, line height, white-space, line clamp, ellipsis), so a
 * hit is always exact. {@link #bucket} quantises the width constraint to quarter dp ({@code round(w * 4) / 4}, or
 * infinity); measurers lay out at the bucketed width so results never depend on cache state.
 */
public final class TextMeasureCache<V> {
    public static final int DEFAULT_CAPACITY = 2048;

    /** Cache key; immutable, value equality. */
    public static final class Key {
        public final String text, fontFamily, variant;
        public final float fontSize, letterSpacing, maxWidthBucket;
        public final int fontWeight;
        private final int hash;

        public Key(String text, String fontFamily, float fontSize, int fontWeight, float letterSpacing, float maxWidthBucket,
                String variant) {
            this.text = text;
            this.fontFamily = fontFamily;
            this.fontSize = fontSize;
            this.fontWeight = fontWeight;
            this.letterSpacing = letterSpacing;
            this.maxWidthBucket = maxWidthBucket;
            this.variant = variant == null ? "" : variant;
            int h = text.hashCode();
            h = h * 31 + fontFamily.hashCode();
            h = h * 31 + Float.floatToIntBits(fontSize);
            h = h * 31 + fontWeight;
            h = h * 31 + Float.floatToIntBits(letterSpacing);
            h = h * 31 + Float.floatToIntBits(maxWidthBucket);
            h = h * 31 + this.variant.hashCode();
            hash = h;
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Key)) return false;
            Key k = (Key) o;
            return hash == k.hash && fontWeight == k.fontWeight && Float.compare(fontSize, k.fontSize) == 0
                    && Float.compare(letterSpacing, k.letterSpacing) == 0 && Float.compare(maxWidthBucket, k.maxWidthBucket) == 0
                    && text.equals(k.text) && fontFamily.equals(k.fontFamily) && variant.equals(k.variant);
        }

        @Override
        public int hashCode() { return hash; }
    }

    /** Width-constraint bucket: {@code round(maxWidth * 4) / 4}; infinity for unconstrained / NaN. */
    public static float bucket(float maxWidth) {
        if (Float.isNaN(maxWidth) || Float.isInfinite(maxWidth)) return Float.POSITIVE_INFINITY;
        return Math.round(maxWidth * 4f) / 4f;
    }

    private final int capacity;
    private final LinkedHashMap<Key, V> map;
    private long hits, misses, evictions;

    public TextMeasureCache() { this(DEFAULT_CAPACITY); }

    public TextMeasureCache(final int capacity) {
        if (capacity < 1) throw new IllegalArgumentException("capacity " + capacity);
        this.capacity = capacity;
        this.map = new LinkedHashMap<Key, V>(Math.min(capacity, 1024) * 2, 0.75f, true) {
            private static final long serialVersionUID = 1L;

            @Override
            protected boolean removeEldestEntry(Map.Entry<Key, V> e) {
                if (size() > TextMeasureCache.this.capacity) {
                    evictions++;
                    return true;
                }
                return false;
            }
        };
    }

    /** Looks {@code k} up (refreshing its recency); counts a hit or a miss. */
    public V get(Key k) {
        V v = map.get(k);
        if (v != null) hits++;
        else misses++;
        return v;
    }

    /** Stores {@code v}, evicting the least recently used entry beyond capacity. */
    public void put(Key k, V v) { map.put(k, v); }

    public boolean contains(Key k) { return map.containsKey(k); }

    public int size() { return map.size(); }

    public int capacity() { return capacity; }

    public long hits() { return hits; }

    public long misses() { return misses; }

    public long evictions() { return evictions; }

    public void clear() { map.clear(); }

    /** Clears the entries and the counters. */
    public void reset() {
        map.clear();
        hits = misses = evictions = 0;
    }
}
