package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Pure CSS Transitions 1 and CSS Animations 1 value types, shorthand expansion, and cubic-bezier / steps easing.
 * Free of {@code android.*} dependencies so the host JVM suite validates parsing, cascade, and interpolation.
 */
public final class CssAnimation {
    private CssAnimation() {}

    public static final int DIR_NORMAL = 0, DIR_REVERSE = 1, DIR_ALTERNATE = 2, DIR_ALTERNATE_REVERSE = 3;
    public static final int FILL_NONE = 0, FILL_FORWARDS = 1, FILL_BACKWARDS = 2, FILL_BOTH = 3;

    /** Pure CSS easing function ({@code cubic-bezier} or {@code steps}). */
    public static final class Easing {
        public final boolean steps;
        public final float x1, y1, x2, y2;
        public final int stepCount;
        public final boolean jumpStart;

        private Easing(boolean steps, float x1, float y1, float x2, float y2, int stepCount, boolean jumpStart) {
            this.steps = steps;
            this.x1 = x1;
            this.y1 = y1;
            this.x2 = x2;
            this.y2 = y2;
            this.stepCount = stepCount;
            this.jumpStart = jumpStart;
        }

        public static final Easing LINEAR = new Easing(false, 0f, 0f, 1f, 1f, 0, false);
        public static final Easing EASE = new Easing(false, 0.25f, 0.1f, 0.25f, 1f, 0, false);
        public static final Easing EASE_IN = new Easing(false, 0.42f, 0f, 1f, 1f, 0, false);
        public static final Easing EASE_OUT = new Easing(false, 0f, 0f, 0.58f, 1f, 0, false);
        public static final Easing EASE_IN_OUT = new Easing(false, 0.42f, 0f, 0.58f, 1f, 0, false);

        public static Easing cubic(float x1, float y1, float x2, float y2) {
            return new Easing(false, x1, y1, x2, y2, 0, false);
        }

        public static Easing steps(int count, boolean jumpStart) {
            return new Easing(true, 0f, 0f, 1f, 1f, count, jumpStart);
        }

        /** Evaluates progress for {@code t} in [0, 1] (overshoot y1/y2 supported for spring-like curves). */
        public float sample(float t) {
            if (t <= 0f) return 0f;
            if (t >= 1f) return 1f;
            if (steps) {
                double scaled = t * stepCount;
                double idx = jumpStart ? Math.ceil(scaled) : Math.floor(scaled);
                return (float) Math.max(0.0, Math.min(1.0, idx / stepCount));
            }
            if (x1 == y1 && x2 == y2) return t;
            // Solve B_x(u) = t on [0, 1] via Newton-Raphson + bisection fallback.
            double u = t, lo = 0.0, hi = 1.0;
            for (int i = 0; i < 8; i++) {
                double x = bezier(u, x1, x2) - t;
                if (Math.abs(x) < 1e-5) break;
                double dx = bezierDeriv(u, x1, x2);
                if (Math.abs(dx) < 1e-6) break;
                if (x > 0) hi = u;
                else lo = u;
                double next = u - x / dx;
                u = (next <= lo || next >= hi) ? 0.5 * (lo + hi) : next;
            }
            for (int i = 0; i < 8; i++) {
                double x = bezier(u, x1, x2) - t;
                if (Math.abs(x) < 1e-5) break;
                if (x > 0) hi = u;
                else lo = u;
                u = 0.5 * (lo + hi);
            }
            return (float) bezier(u, y1, y2);
        }

        private static double bezier(double u, double p1, double p2) {
            double inv = 1.0 - u;
            return 3.0 * inv * inv * u * p1 + 3.0 * inv * u * u * p2 + u * u * u;
        }

        private static double bezierDeriv(double u, double p1, double p2) {
            double inv = 1.0 - u;
            return 3.0 * inv * inv * p1 + 6.0 * inv * u * (p2 - p1) + 3.0 * u * u * (1.0 - p2);
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Easing)) return false;
            Easing e = (Easing) o;
            return steps == e.steps && stepCount == e.stepCount && jumpStart == e.jumpStart
                    && Float.compare(x1, e.x1) == 0 && Float.compare(y1, e.y1) == 0
                    && Float.compare(x2, e.x2) == 0 && Float.compare(y2, e.y2) == 0;
        }

        @Override
        public int hashCode() {
            return (steps ? 1 : 0) * 31 + Float.floatToIntBits(x1) * 17 + Float.floatToIntBits(y1) * 13
                    + Float.floatToIntBits(x2) * 7 + Float.floatToIntBits(y2) + stepCount;
        }
    }

    public static final class Transition {
        public final String property;
        public final float durationMs, delayMs;
        public final Easing easing;

        public Transition(String property, float durationMs, float delayMs, Easing easing) {
            this.property = property;
            this.durationMs = durationMs;
            this.delayMs = delayMs;
            this.easing = easing;
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Transition)) return false;
            Transition t = (Transition) o;
            return property.equals(t.property) && Float.compare(durationMs, t.durationMs) == 0
                    && Float.compare(delayMs, t.delayMs) == 0 && easing.equals(t.easing);
        }

        @Override
        public int hashCode() {
            return property.hashCode() * 31 + Float.floatToIntBits(durationMs) * 17 + Float.floatToIntBits(delayMs) + easing.hashCode();
        }
    }

    public static final class Animation {
        public final String name;
        public final float durationMs, delayMs, iterations; // Float.POSITIVE_INFINITY for infinite
        public final Easing easing;
        public final int direction, fillMode;

        public Animation(String name, float durationMs, float delayMs, Easing easing, float iterations, int direction, int fillMode) {
            this.name = name;
            this.durationMs = durationMs;
            this.delayMs = delayMs;
            this.easing = easing;
            this.iterations = iterations;
            this.direction = direction;
            this.fillMode = fillMode;
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Animation)) return false;
            Animation a = (Animation) o;
            return name.equals(a.name) && Float.compare(durationMs, a.durationMs) == 0
                    && Float.compare(delayMs, a.delayMs) == 0 && Float.compare(iterations, a.iterations) == 0
                    && direction == a.direction && fillMode == a.fillMode && easing.equals(a.easing);
        }

        @Override
        public int hashCode() {
            return name.hashCode() * 31 + Float.floatToIntBits(durationMs) * 17 + direction * 7 + fillMode;
        }
    }

    /** Parses a CSS time ({@code ms} or {@code s}, or unitless {@code 0}); returns NaN if invalid. */
    public static float parseTimeMs(String raw, boolean allowNegative) {
        String t = CssParse.lower(raw.trim());
        if (t.isEmpty()) return Float.NaN;
        int[] end = {0};
        double v = CssParse.scanNumber(t, 0, end);
        if (Double.isNaN(v)) return Float.NaN;
        String unit = t.substring(end[0]);
        double ms;
        if (unit.equals("ms")) ms = v;
        else if (unit.equals("s")) ms = v * 1000.0;
        else if (unit.isEmpty() && v == 0) ms = 0.0;
        else return Float.NaN;
        if (!allowNegative && ms < 0) return Float.NaN;
        return (float) ms;
    }

    public static Easing parseEasing(String raw) {
        String t = CssParse.lower(raw.trim());
        switch (t) {
            case "linear": return Easing.LINEAR;
            case "ease": return Easing.EASE;
            case "ease-in": return Easing.EASE_IN;
            case "ease-out": return Easing.EASE_OUT;
            case "ease-in-out": return Easing.EASE_IN_OUT;
            case "step-start": return Easing.steps(1, true);
            case "step-end": return Easing.steps(1, false);
            default: break;
        }
        String fn = CssParse.functionName(t);
        if ("cubic-bezier".equals(fn)) {
            List<String> a = CssParse.splitTopLevel(CssParse.functionArgs(t), ',');
            if (a.size() != 4) return null;
            double x1 = CssParse.number(a.get(0)), y1 = CssParse.number(a.get(1));
            double x2 = CssParse.number(a.get(2)), y2 = CssParse.number(a.get(3));
            if (Double.isNaN(x1) || Double.isNaN(y1) || Double.isNaN(x2) || Double.isNaN(y2)) return null;
            if (x1 < 0 || x1 > 1 || x2 < 0 || x2 > 1) return null;
            return Easing.cubic((float) x1, (float) y1, (float) x2, (float) y2);
        }
        if ("steps".equals(fn)) {
            List<String> a = CssParse.splitTopLevel(CssParse.functionArgs(t), ',');
            if (a.isEmpty() || a.size() > 2) return null;
            double n = CssParse.number(a.get(0));
            if (Double.isNaN(n) || n < 1 || n != Math.floor(n)) return null;
            boolean start = false;
            if (a.size() == 2) {
                String p = CssParse.lower(a.get(1));
                if (p.equals("start") || p.equals("jump-start")) start = true;
                else if (p.equals("end") || p.equals("jump-end") || p.equals("jump-none") || p.equals("jump-both")) start = false;
                else return null;
            }
            return Easing.steps((int) n, start);
        }
        return null;
    }

    public static int parseDirection(String raw) {
        switch (CssParse.lower(raw.trim())) {
            case "normal": return DIR_NORMAL;
            case "reverse": return DIR_REVERSE;
            case "alternate": return DIR_ALTERNATE;
            case "alternate-reverse": return DIR_ALTERNATE_REVERSE;
            default: return -1;
        }
    }

    public static int parseFillMode(String raw) {
        switch (CssParse.lower(raw.trim())) {
            case "none": return FILL_NONE;
            case "forwards": return FILL_FORWARDS;
            case "backwards": return FILL_BACKWARDS;
            case "both": return FILL_BOTH;
            default: return -1;
        }
    }

    public static float parseIterations(String raw) {
        String l = CssParse.lower(raw.trim());
        if (l.equals("infinite")) return Float.POSITIVE_INFINITY;
        double n = CssParse.number(l);
        if (Double.isNaN(n) || n < 0) return Float.NaN;
        return (float) n;
    }

    /** Expands {@code transition} shorthand (comma-separated items) into parallel longhands, or null. */
    public static Map<String, String> expandTransition(String raw, Map<String, String> out) {
        List<String> items = CssParse.splitTopLevel(raw.trim(), ',');
        if (items.isEmpty()) return null;
        List<String> props = new ArrayList<String>(), durs = new ArrayList<String>(),
                easings = new ArrayList<String>(), delays = new ArrayList<String>();
        for (String item : items) {
            List<String> toks = CssParse.splitSpaces(item);
            if (toks.isEmpty()) return null;
            if (toks.size() == 1 && CssParse.lower(toks.get(0)).equals("none")) {
                props.add("none");
                durs.add("0s");
                easings.add("ease");
                delays.add("0s");
                continue;
            }
            String prop = null, dur = null, ease = null, delay = null;
            for (String tok : toks) {
                if (!Float.isNaN(parseTimeMs(tok, true))) {
                    if (dur == null) {
                        if (Float.isNaN(parseTimeMs(tok, false))) return null;
                        dur = tok;
                    } else if (delay == null) delay = tok;
                    else return null;
                } else if (ease == null && parseEasing(tok) != null) {
                    ease = tok;
                } else if (prop == null && isIdent(tok)) {
                    prop = CssParse.lower(tok);
                } else {
                    return null;
                }
            }
            props.add(prop == null ? "all" : prop);
            durs.add(dur == null ? "0s" : dur);
            easings.add(ease == null ? "ease" : ease);
            delays.add(delay == null ? "0s" : delay);
        }
        out.put("transition-property", joinComma(props));
        out.put("transition-duration", joinComma(durs));
        out.put("transition-timing-function", joinComma(easings));
        out.put("transition-delay", joinComma(delays));
        return out;
    }

    /** Expands {@code animation} shorthand (comma-separated items) into parallel longhands, or null. */
    public static Map<String, String> expandAnimation(String raw, Map<String, String> out) {
        List<String> items = CssParse.splitTopLevel(raw.trim(), ',');
        if (items.isEmpty()) return null;
        List<String> names = new ArrayList<String>(), durs = new ArrayList<String>(), easings = new ArrayList<String>(),
                delays = new ArrayList<String>(), iters = new ArrayList<String>(), dirs = new ArrayList<String>(),
                fills = new ArrayList<String>();
        for (String item : items) {
            List<String> toks = CssParse.splitSpaces(item);
            if (toks.isEmpty()) return null;
            String name = null, dur = null, ease = null, delay = null, iter = null, dir = null, fill = null;
            for (String tok : toks) {
                String l = CssParse.lower(tok);
                if (l.equals("running") || l.equals("paused")) continue;
                if (!Float.isNaN(parseTimeMs(tok, true))) {
                    if (dur == null) {
                        if (Float.isNaN(parseTimeMs(tok, false))) return null;
                        dur = tok;
                    } else if (delay == null) delay = tok;
                    else return null;
                } else if (ease == null && parseEasing(tok) != null) ease = tok;
                else if (dir == null && parseDirection(l) >= 0) dir = l;
                else if (fill == null && (!l.equals("none") || name != null) && parseFillMode(l) >= 0) fill = l;
                else if (iter == null && !Float.isNaN(parseIterations(l))) iter = l;
                else if (name == null && isIdent(tok)) name = tok;
                else if (fill == null && l.equals("none")) fill = "none";
                else return null;
            }
            names.add(name == null ? "none" : name);
            durs.add(dur == null ? "0s" : dur);
            easings.add(ease == null ? "ease" : ease);
            delays.add(delay == null ? "0s" : delay);
            iters.add(iter == null ? "1" : iter);
            dirs.add(dir == null ? "normal" : dir);
            fills.add(fill == null ? "none" : fill);
        }
        out.put("animation-name", joinComma(names));
        out.put("animation-duration", joinComma(durs));
        out.put("animation-timing-function", joinComma(easings));
        out.put("animation-delay", joinComma(delays));
        out.put("animation-iteration-count", joinComma(iters));
        out.put("animation-direction", joinComma(dirs));
        out.put("animation-fill-mode", joinComma(fills));
        return out;
    }

    public static List<Transition> buildTransitions(List<String> props, List<Float> durs, List<Easing> easings, List<Float> delays) {
        if (props.isEmpty() || (props.size() == 1 && "none".equals(props.get(0)))) return Collections.emptyList();
        List<Transition> out = new ArrayList<Transition>(props.size());
        for (int i = 0; i < props.size(); i++) {
            String p = props.get(i);
            if ("none".equals(p)) continue;
            float dur = durs.isEmpty() ? 0f : durs.get(i % durs.size());
            float del = delays.isEmpty() ? 0f : delays.get(i % delays.size());
            Easing e = easings.isEmpty() ? Easing.EASE : easings.get(i % easings.size());
            if (dur > 0f || del > 0f) out.add(new Transition(p, dur, del, e));
        }
        return out;
    }

    public static List<Animation> buildAnimations(List<String> names, List<Float> durs, List<Easing> easings, List<Float> delays,
            List<Float> iters, List<Integer> dirs, List<Integer> fills) {
        if (names.isEmpty()) return Collections.emptyList();
        List<Animation> out = new ArrayList<Animation>(names.size());
        for (int i = 0; i < names.size(); i++) {
            String nm = names.get(i);
            if ("none".equalsIgnoreCase(nm)) continue;
            float dur = durs.isEmpty() ? 0f : durs.get(i % durs.size());
            float del = delays.isEmpty() ? 0f : delays.get(i % delays.size());
            Easing e = easings.isEmpty() ? Easing.EASE : easings.get(i % easings.size());
            float it = iters.isEmpty() ? 1f : iters.get(i % iters.size());
            int dir = dirs.isEmpty() ? DIR_NORMAL : dirs.get(i % dirs.size());
            int fill = fills.isEmpty() ? FILL_NONE : fills.get(i % fills.size());
            out.add(new Animation(nm, dur, del, e, it, dir, fill));
        }
        return out;
    }

    public static Transition findTransition(List<Transition> list, String prop) {
        Transition best = null;
        for (Transition t : list) {
            if (t.property.equals(prop) || t.property.equals("all")) best = t;
        }
        return best;
    }

    static boolean isIdent(String s) {
        if (s.isEmpty()) return false;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (!(Character.isLetterOrDigit(c) || c == '-' || c == '_')) return false;
        }
        return true;
    }

    static String joinComma(List<String> xs) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < xs.size(); i++) {
            if (i > 0) b.append(", ");
            b.append(xs.get(i));
        }
        return b.toString();
    }

    /* ------------------------------------------------------------------ timing model (pure; host-tested) */

    /** Phases of CSS Animations 1 / Web Animations 1 §4.6 for one animation at a local time. */
    public static final int PHASE_BEFORE = 0, PHASE_ACTIVE = 1, PHASE_AFTER = 2;

    /** Active duration in ms ({@code duration x iteration-count}; infinite for {@code infinite}). */
    public static float activeDurationMs(Animation a) {
        if (Float.isInfinite(a.iterations)) return a.durationMs > 0f ? Float.POSITIVE_INFINITY : 0f;
        return Math.max(0f, a.durationMs) * Math.max(0f, a.iterations);
    }

    /** Phase at local time {@code tMs} (ms since the animation was applied, so the delay counts from 0). */
    public static int phase(Animation a, float tMs) {
        float start = a.delayMs;
        float end = start + activeDurationMs(a);
        if (tMs < start) return PHASE_BEFORE;
        if (tMs >= end) return PHASE_AFTER;
        return PHASE_ACTIVE;
    }

    /**
     * Directed iteration progress in [0, 1] at local time {@code tMs} (Web Animations 1 §4.8 - §4.10: overall
     * progress, simple iteration progress with the end-of-iteration rule, current iteration, playback direction),
     * or NaN when the animation has no effect: the before phase (delay) without {@code backwards|both}, or the after
     * phase without {@code forwards|both}. Keyframe easing is applied per keyframe interval by the caller
     * ({@link #segment}), as CSS Animations 1 §3.9 requires.
     */
    public static float directedProgress(Animation a, float tMs) {
        int ph = phase(a, tMs);
        float iterations = Math.max(0f, a.iterations);
        double overall;
        if (ph == PHASE_BEFORE) {
            if (a.fillMode != FILL_BACKWARDS && a.fillMode != FILL_BOTH) return Float.NaN;
            overall = 0;
        } else if (ph == PHASE_AFTER) {
            if (a.fillMode != FILL_FORWARDS && a.fillMode != FILL_BOTH) return Float.NaN;
            if (Float.isInfinite(iterations)) return Float.NaN; // never reached for a running infinite animation
            overall = iterations;
        } else {
            overall = a.durationMs > 0f ? (tMs - a.delayMs) / a.durationMs : iterations;
        }
        double simple = overall - Math.floor(overall);
        long current = (long) Math.floor(overall);
        if (simple == 0 && ph == PHASE_AFTER && overall != 0) {
            simple = 1;
            current -= 1;
        }
        boolean forward;
        switch (a.direction) {
            case DIR_REVERSE: forward = false; break;
            case DIR_ALTERNATE: forward = (current % 2) == 0; break;
            case DIR_ALTERNATE_REVERSE: forward = (current % 2) != 0; break;
            default: forward = true; break;
        }
        double p = forward ? simple : 1 - simple;
        return (float) Math.max(0.0, Math.min(1.0, p));
    }

    /**
     * The directed progress an animation holds at rest after it finished ({@code forwards|both}, finite
     * iteration count), or NaN when it has no rest state. Static (oracle) layout applies the keyframe at this
     * offset to the computed style.
     */
    public static float restProgress(Animation a) {
        if (a.fillMode != FILL_FORWARDS && a.fillMode != FILL_BOTH) return Float.NaN;
        if (Float.isInfinite(a.iterations) || "none".equalsIgnoreCase(a.name)) return Float.NaN;
        return directedProgress(a, a.delayMs + activeDurationMs(a));
    }

    /**
     * Keyframe interval for directed progress {@code t} over ascending stop {@code offsets}: returns
     * {@code {lowerIndex, upperIndex, easedLocalProgress}} with {@code easing} applied inside the interval.
     */
    public static float[] segment(float[] offsets, float t, Easing easing) {
        int n = offsets.length;
        if (n == 0) return new float[] {0, 0, 0};
        if (n == 1 || t <= offsets[0]) return new float[] {0, 0, 0};
        int hi = n - 1;
        for (int i = 1; i < n; i++) {
            if (t <= offsets[i]) {
                hi = i;
                break;
            }
        }
        int lo = Math.max(0, hi - 1);
        float span = offsets[hi] - offsets[lo];
        float local = span <= 1e-6f ? 1f : Math.max(0f, Math.min(1f, (t - offsets[lo]) / span));
        return new float[] {lo, hi, (easing == null ? Easing.LINEAR : easing).sample(local)};
    }

    /** True for properties CSS Animations ignores inside {@code @keyframes} (animation-* / transition-*). */
    public static boolean ignoredInKeyframes(String prop) {
        String p = CssParse.lower(prop);
        return p.startsWith("animation") || p.startsWith("transition");
    }
}
