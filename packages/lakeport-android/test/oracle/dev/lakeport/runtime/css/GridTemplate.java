package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * {@code grid-template-columns / -rows} track list: fixed length-percentages, {@code fr}, {@code auto},
 * {@code min-content}, {@code max-content}, {@code minmax(min, max)}, {@code fit-content(len)},
 * {@code repeat(N, ...)} (expanded) and one {@code repeat(auto-fill|auto-fit, ...)} (expanded at layout time).
 * Line names ({@code [name]}) are accepted and ignored.
 */
public final class GridTemplate {
    public static final class Track {
        public static final int FIXED = 0, FR = 1, AUTO = 2, MIN_CONTENT = 3, MAX_CONTENT = 4, MINMAX = 5, FIT_CONTENT = 6;
        public final int kind;
        public final CssLength length; // FIXED / FIT_CONTENT
        public final float fr;
        public final Track min, max; // MINMAX

        Track(int kind, CssLength length, float fr, Track min, Track max) {
            this.kind = kind;
            this.length = length;
            this.fr = fr;
            this.min = min;
            this.max = max;
        }

        /** Min sizing function (CSS Grid §7.2.4: a lone fr means minmax(auto, fr)). */
        public Track minFn() {
            if (kind == MINMAX) return min;
            if (kind == FR || kind == FIT_CONTENT) return AUTO_TRACK;
            return this;
        }

        public Track maxFn() {
            if (kind == MINMAX) return max;
            return this;
        }

        @Override
        public boolean equals(Object o) {
            if (!(o instanceof Track)) return false;
            Track t = (Track) o;
            return t.kind == kind && t.fr == fr && (length == null ? t.length == null : length.equals(t.length))
                    && (min == null ? t.min == null : min.equals(t.min)) && (max == null ? t.max == null : max.equals(t.max));
        }

        @Override
        public int hashCode() { return kind * 31 + Float.floatToIntBits(fr); }

        @Override
        public String toString() {
            switch (kind) {
                case FIXED: return length.toString();
                case FR: return CssLength.trim(fr) + "fr";
                case AUTO: return "auto";
                case MIN_CONTENT: return "min-content";
                case MAX_CONTENT: return "max-content";
                case MINMAX: return "minmax(" + min + ", " + max + ")";
                default: return "fit-content(" + length + ")";
            }
        }
    }

    static final Track AUTO_TRACK = new Track(Track.AUTO, null, 0, null, null);

    public static final int REPEAT_NONE = 0, REPEAT_AUTO_FILL = 1, REPEAT_AUTO_FIT = 2;

    public final List<Track> tracks;
    public final int autoRepeat;
    public final List<Track> autoTracks;
    public final int autoInsertAt;

    GridTemplate(List<Track> tracks, int autoRepeat, List<Track> autoTracks, int autoInsertAt) {
        this.tracks = Collections.unmodifiableList(tracks);
        this.autoRepeat = autoRepeat;
        this.autoTracks = autoTracks == null ? Collections.<Track>emptyList() : Collections.unmodifiableList(autoTracks);
        this.autoInsertAt = autoInsertAt;
    }

    public boolean isEmpty() { return tracks.isEmpty() && autoRepeat == REPEAT_NONE; }

    /** Explicit tracks for an available size: auto-fill/auto-fit repetitions expanded (fixed-size tracks only). */
    public List<Track> expand(float available, float gap) {
        if (autoRepeat == REPEAT_NONE) return tracks;
        int count = repetitions(available, gap);
        List<Track> out = new ArrayList<Track>(tracks.subList(0, autoInsertAt));
        for (int i = 0; i < count; i++) out.addAll(autoTracks);
        out.addAll(tracks.subList(autoInsertAt, tracks.size()));
        return out;
    }

    /**
     * Number of {@code repeat(auto-fill|auto-fit, ...)} repetitions for an available size (CSS Grid 1 §7.2.3.2):
     * the largest count that fits, at least 1; for {@code repeat(auto-fill, minmax(W, 1fr))} alone this is
     * {@code max(1, floor((avail + gap) / (W + gap)))}. 1 when the size is indefinite or there is no auto repeat.
     */
    public int repetitions(float available, float gap) {
        if (autoRepeat == REPEAT_NONE) return 0;
        float fixed = 0;
        int n = 0;
        for (Track t : tracks) {
            fixed += definite(t, available);
            n++;
        }
        float rep = 0;
        for (Track t : autoTracks) rep += definite(t, available);
        int count = 1;
        if (rep > 0 && !Float.isNaN(available)) {
            float room = available - fixed - Math.max(0, n) * gap;
            count = (int) Math.floor((room + gap) / (rep + gap * autoTracks.size()));
            if (count < 1) count = 1;
        }
        return count;
    }

    /** {start, length} of the auto-repeated tracks inside {@link #expand}, or null without an auto repeat. */
    public int[] autoRange(float available, float gap) {
        if (autoRepeat == REPEAT_NONE) return null;
        return new int[] {autoInsertAt, repetitions(available, gap) * autoTracks.size()};
    }

    /** Definite size of a track for auto-repeat counting (min if fixed, else max if fixed, else 0). */
    static float definite(Track t, float basis) {
        Track mx = t.maxFn(), mn = t.minFn();
        float v = Float.NaN;
        if (mx.kind == Track.FIXED) v = mx.length.resolve(basis);
        if (mn.kind == Track.FIXED) {
            float m = mn.length.resolve(basis);
            if (!Float.isNaN(m)) v = Float.isNaN(v) ? m : Math.max(v, m);
        }
        return Float.isNaN(v) ? 0 : v;
    }

    public static GridTemplate parse(String raw, OracleCssParse.UnitContext c) {
        String v = raw.trim();
        if (CssParse.lower(v).equals("none")) return new GridTemplate(new ArrayList<Track>(), REPEAT_NONE, null, 0);
        List<Track> out = new ArrayList<Track>();
        int autoRepeat = REPEAT_NONE, insertAt = 0;
        List<Track> auto = null;
        for (String tok : CssParse.splitSpaces(v)) {
            if (tok.startsWith("[")) continue; // line names
            String fn = CssParse.functionName(tok);
            if ("repeat".equals(fn)) {
                List<String> args = CssParse.splitTopLevel(CssParse.functionArgs(tok), ',');
                if (args.size() != 2) return null;
                String count = CssParse.lower(args.get(0));
                List<Track> body = new ArrayList<Track>();
                for (String t : CssParse.splitSpaces(args.get(1))) {
                    if (t.startsWith("[")) continue;
                    Track tr = track(t, c);
                    if (tr == null) return null;
                    body.add(tr);
                }
                if (body.isEmpty()) return null;
                if (count.equals("auto-fill") || count.equals("auto-fit")) {
                    if (autoRepeat != REPEAT_NONE) return null;
                    for (Track t : body) if (definite(t, Float.NaN) <= 0 && t.minFn().kind != Track.FIXED && t.maxFn().kind != Track.FIXED) return null;
                    autoRepeat = count.equals("auto-fill") ? REPEAT_AUTO_FILL : REPEAT_AUTO_FIT;
                    auto = body;
                    insertAt = out.size();
                } else {
                    double n = CssParse.number(count);
                    if (Double.isNaN(n) || n < 1 || n != Math.floor(n) || n > 1000) return null;
                    for (int i = 0; i < (int) n; i++) out.addAll(body);
                }
                continue;
            }
            Track t = track(tok, c);
            if (t == null) return null;
            out.add(t);
        }
        if (out.isEmpty() && autoRepeat == REPEAT_NONE) return null;
        return new GridTemplate(out, autoRepeat, auto, insertAt);
    }

    static Track track(String tok, OracleCssParse.UnitContext c) {
        String l = CssParse.lower(tok.trim());
        String fn = CssParse.functionName(l);
        if ("minmax".equals(fn)) {
            List<String> a = CssParse.splitTopLevel(CssParse.functionArgs(l), ',');
            if (a.size() != 2) return null;
            Track mn = track(a.get(0), c), mx = track(a.get(1), c);
            if (mn == null || mx == null || mn.kind == Track.FR || mn.kind == Track.MINMAX || mx.kind == Track.MINMAX) return null;
            return new Track(Track.MINMAX, null, 0, mn, mx);
        }
        if ("fit-content".equals(fn)) {
            CssLength len = OracleCssParse.length(CssParse.functionArgs(l), c, true, false);
            return len == null ? null : new Track(Track.FIT_CONTENT, len, 0, null, null);
        }
        if (l.equals("auto")) return AUTO_TRACK;
        if (l.equals("min-content")) return new Track(Track.MIN_CONTENT, null, 0, null, null);
        if (l.equals("max-content")) return new Track(Track.MAX_CONTENT, null, 0, null, null);
        if (l.endsWith("fr")) {
            double n = CssParse.number(l.substring(0, l.length() - 2));
            if (Double.isNaN(n) || n < 0) return null;
            return new Track(Track.FR, null, (float) n, null, null);
        }
        CssLength len = OracleCssParse.length(l, c, true, false);
        return len == null ? null : new Track(Track.FIXED, len, 0, null, null);
    }

    @Override
    public boolean equals(Object o) {
        if (!(o instanceof GridTemplate)) return false;
        GridTemplate g = (GridTemplate) o;
        return g.autoRepeat == autoRepeat && g.autoInsertAt == autoInsertAt && g.tracks.equals(tracks) && g.autoTracks.equals(autoTracks);
    }

    @Override
    public int hashCode() { return tracks.hashCode() * 31 + autoRepeat; }

    @Override
    public String toString() {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < tracks.size(); i++) {
            if (autoRepeat != REPEAT_NONE && i == autoInsertAt) b.append(b.length() > 0 ? " " : "").append("repeat(auto, ").append(autoTracks).append(')');
            b.append(b.length() > 0 ? " " : "").append(tracks.get(i));
        }
        if (autoRepeat != REPEAT_NONE && autoInsertAt == tracks.size()) b.append(b.length() > 0 ? " " : "").append("repeat(auto, ").append(autoTracks).append(')');
        return b.toString();
    }
}
