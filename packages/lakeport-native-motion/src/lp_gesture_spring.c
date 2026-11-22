/*
 * Lakeport Native Motion — 120Hz UI-Thread Gesture & Spring Physics Engine (C11)
 */
#include "../include/lp_gesture_spring.h"

#include <math.h>
#include <string.h>

#define LP_MAX_DT_SEC       0.050   /* Clamp frame spikes to 50ms to prevent numerical blowup */
#define LP_SPRING_SUBSTEP   0.002   /* 500Hz internal RK4 substep => exact stability at 60/120/240Hz */
#define LP_EPSILON          1e-9

static double lp_clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void lp_push_event(LpMotionEngine *engine, LpDiscreteEvent ev) {
    if (!engine) return;
    engine->discrete_event_total++;
    if (engine->event_count >= LP_MOTION_MAX_EVENTS) {
        /* Drop oldest event to keep ring buffer bounded without allocation. */
        engine->event_head = (engine->event_head + 1) % LP_MOTION_MAX_EVENTS;
        engine->event_count--;
    }
    uint32_t tail = (engine->event_head + engine->event_count) % LP_MOTION_MAX_EVENTS;
    engine->events[tail] = ev;
    engine->event_count++;
}

static LpSharedValue *lp_sv_find(LpMotionEngine *engine, uint32_t id) {
    if (!engine || id == 0) return NULL;
    for (uint32_t i = 0; i < LP_MOTION_MAX_SHARED_VALUES; i++) {
        if (engine->values[i].active && engine->values[i].id == id) {
            return &engine->values[i];
        }
    }
    return NULL;
}

static const LpSharedValue *lp_sv_find_const(const LpMotionEngine *engine, uint32_t id) {
    if (!engine || id == 0) return NULL;
    for (uint32_t i = 0; i < LP_MOTION_MAX_SHARED_VALUES; i++) {
        if (engine->values[i].active && engine->values[i].id == id) {
            return &engine->values[i];
        }
    }
    return NULL;
}

static LpGestureInstance *lp_gesture_find(LpMotionEngine *engine, uint32_t id) {
    if (!engine || id == 0) return NULL;
    for (uint32_t i = 0; i < LP_MOTION_MAX_GESTURES; i++) {
        if (engine->gestures[i].active && engine->gestures[i].cfg.id == id) {
            return &engine->gestures[i];
        }
    }
    return NULL;
}

static void lp_check_threshold(LpMotionEngine *engine, LpSharedValue *sv) {
    if (!sv->has_threshold) return;
    bool now_crossed = (sv->value >= sv->threshold_value);
    if (now_crossed != sv->threshold_crossed) {
        sv->threshold_crossed = now_crossed;
        LpDiscreteEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.kind = LP_EVENT_SNAP_THRESHOLD_CROSSED;
        ev.source_id = sv->id;
        ev.int_arg = now_crossed ? 1 : 0;
        ev.value = sv->value;
        ev.velocity = sv->velocity;
        lp_push_event(engine, ev);
    }
}

void lp_motion_init(LpMotionEngine *engine) {
    if (!engine) return;
    memset(engine, 0, sizeof(*engine));
}

void lp_motion_set_reduced_motion(LpMotionEngine *engine, bool reduced_motion) {
    if (!engine) return;
    engine->reduced_motion = reduced_motion;
}

LpSpringConfig lp_spring_default(void) {
    LpSpringConfig c;
    c.stiffness = 180.0;
    c.damping = 20.0;
    c.mass = 1.0;
    c.initial_velocity = 0.0;
    c.rest_displacement_threshold = 0.5;
    c.rest_speed_threshold = 0.5;
    c.overshoot_clamping = false;
    return c;
}

LpSpringConfig lp_spring_bouncy(void) {
    LpSpringConfig c = lp_spring_default();
    c.stiffness = 260.0;
    c.damping = 14.0;
    c.mass = 1.0;
    return c;
}

LpSpringConfig lp_spring_snappy(void) {
    LpSpringConfig c = lp_spring_default();
    c.stiffness = 380.0;
    c.damping = 30.0;
    c.mass = 0.9;
    return c;
}

LpSpringConfig lp_spring_gentle(void) {
    LpSpringConfig c = lp_spring_default();
    c.stiffness = 120.0;
    c.damping = 18.0;
    c.mass = 1.2;
    return c;
}

LpTimingConfig lp_timing_default(double duration_ms) {
    LpTimingConfig c;
    c.duration_ms = duration_ms > 0.0 ? duration_ms : 250.0;
    c.easing = LP_EASE_IN_OUT;
    c.x1 = 0.42;
    c.y1 = 0.0;
    c.x2 = 0.58;
    c.y2 = 1.0;
    return c;
}

static LpSpringConfig lp_sanitize_spring(LpSpringConfig cfg) {
    if (!(cfg.stiffness > 0.0) || !isfinite(cfg.stiffness)) cfg.stiffness = 180.0;
    if (!(cfg.damping >= 0.0) || !isfinite(cfg.damping)) cfg.damping = 20.0;
    if (!(cfg.mass > 0.0) || !isfinite(cfg.mass)) cfg.mass = 1.0;
    if (!isfinite(cfg.initial_velocity)) cfg.initial_velocity = 0.0;
    if (!(cfg.rest_displacement_threshold > 0.0) || !isfinite(cfg.rest_displacement_threshold)) {
        cfg.rest_displacement_threshold = 0.5;
    }
    if (!(cfg.rest_speed_threshold > 0.0) || !isfinite(cfg.rest_speed_threshold)) {
        cfg.rest_speed_threshold = 0.5;
    }
    return cfg;
}

bool lp_sv_create(LpMotionEngine *engine, uint32_t id, double initial_value) {
    if (!engine || id == 0 || !isfinite(initial_value)) return false;
    LpSharedValue *existing = lp_sv_find(engine, id);
    if (existing) {
        existing->value = initial_value;
        existing->target = initial_value;
        existing->velocity = 0.0;
        existing->mode = LP_ANIM_IDLE;
        return true;
    }
    for (uint32_t i = 0; i < LP_MOTION_MAX_SHARED_VALUES; i++) {
        if (!engine->values[i].active) {
            LpSharedValue *sv = &engine->values[i];
            memset(sv, 0, sizeof(*sv));
            sv->id = id;
            sv->active = true;
            sv->value = initial_value;
            sv->target = initial_value;
            sv->mode = LP_ANIM_IDLE;
            sv->spring = lp_spring_default();
            return true;
        }
    }
    return false;
}

bool lp_sv_set(LpMotionEngine *engine, uint32_t id, double value) {
    if (!isfinite(value)) return false;
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;
    sv->value = value;
    sv->target = value;
    sv->velocity = 0.0;
    sv->mode = LP_ANIM_IDLE;
    lp_check_threshold(engine, sv);
    return true;
}

bool lp_sv_get(const LpMotionEngine *engine, uint32_t id, double *out_value) {
    const LpSharedValue *sv = lp_sv_find_const(engine, id);
    if (!sv || !out_value) return false;
    *out_value = sv->value;
    return true;
}

bool lp_sv_get_velocity(const LpMotionEngine *engine, uint32_t id, double *out_velocity) {
    const LpSharedValue *sv = lp_sv_find_const(engine, id);
    if (!sv || !out_velocity) return false;
    *out_velocity = sv->velocity;
    return true;
}

bool lp_sv_set_threshold(LpMotionEngine *engine, uint32_t id, double threshold) {
    if (!isfinite(threshold)) return false;
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;
    sv->has_threshold = true;
    sv->threshold_value = threshold;
    sv->threshold_crossed = (sv->value >= threshold);
    return true;
}

bool lp_sv_with_spring(LpMotionEngine *engine, uint32_t id, double target, LpSpringConfig cfg) {
    if (!isfinite(target)) return false;
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;
    cfg = lp_sanitize_spring(cfg);

    if (engine->reduced_motion) {
        sv->value = target;
        sv->target = target;
        sv->velocity = 0.0;
        sv->mode = LP_ANIM_IDLE;
        lp_check_threshold(engine, sv);
        LpDiscreteEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.kind = LP_EVENT_SPRING_SETTLED;
        ev.source_id = sv->id;
        ev.value = target;
        lp_push_event(engine, ev);
        return true;
    }

    sv->target = target;
    sv->spring = cfg;
    if (fabs(cfg.initial_velocity) > LP_EPSILON) {
        sv->velocity = cfg.initial_velocity;
    }
    sv->mode = LP_ANIM_SPRING;
    return true;
}

bool lp_sv_with_timing(LpMotionEngine *engine, uint32_t id, double target, LpTimingConfig cfg) {
    if (!isfinite(target)) return false;
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;

    if (engine->reduced_motion || !(cfg.duration_ms > 0.0) || !isfinite(cfg.duration_ms)) {
        sv->value = target;
        sv->target = target;
        sv->velocity = 0.0;
        sv->mode = LP_ANIM_IDLE;
        lp_check_threshold(engine, sv);
        LpDiscreteEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.kind = LP_EVENT_SPRING_SETTLED;
        ev.source_id = sv->id;
        ev.value = target;
        lp_push_event(engine, ev);
        return true;
    }

    sv->timing = cfg;
    sv->timing_start_value = sv->value;
    sv->timing_elapsed_ms = 0.0;
    sv->target = target;
    sv->velocity = 0.0;
    sv->mode = LP_ANIM_TIMING;
    return true;
}

bool lp_sv_with_decay(LpMotionEngine *engine, uint32_t id, LpDecayConfig cfg) {
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;
    if (!isfinite(cfg.velocity)) cfg.velocity = 0.0;
    if (!(cfg.deceleration > 0.0 && cfg.deceleration < 1.0)) cfg.deceleration = 0.998;
    if (engine->reduced_motion) {
        sv->velocity = 0.0;
        sv->mode = LP_ANIM_IDLE;
        return true;
    }
    sv->decay = cfg;
    sv->velocity = cfg.velocity;
    sv->mode = LP_ANIM_DECAY;
    return true;
}

bool lp_sv_cancel(LpMotionEngine *engine, uint32_t id) {
    LpSharedValue *sv = lp_sv_find(engine, id);
    if (!sv) return false;
    sv->mode = LP_ANIM_IDLE;
    sv->velocity = 0.0;
    sv->target = sv->value;
    return true;
}

/* ---- Pure Math: Cubic Bezier Easing & Interpolation ----------------------------------------- */

static double lp_bezier_sample(double a1, double a2, double t) {
    double c = 3.0 * a1;
    double b = 3.0 * (a2 - a1) - c;
    double a = 1.0 - c - b;
    return ((a * t + b) * t + c) * t;
}

static double lp_bezier_slope(double a1, double a2, double t) {
    double c = 3.0 * a1;
    double b = 3.0 * (a2 - a1) - c;
    double a = 1.0 - c - b;
    return (3.0 * a * t + 2.0 * b) * t + c;
}

static double lp_solve_cubic_bezier(double x1, double y1, double x2, double y2, double x) {
    x = lp_clamp_d(x, 0.0, 1.0);
    if (x <= 0.0) return 0.0;
    if (x >= 1.0) return 1.0;

    double t = x;
    /* Newton-Raphson refinement */
    for (int i = 0; i < 8; i++) {
        double err = lp_bezier_sample(x1, x2, t) - x;
        if (fabs(err) < 1e-6) break;
        double d = lp_bezier_slope(x1, x2, t);
        if (fabs(d) < 1e-6) break;
        t = lp_clamp_d(t - err / d, 0.0, 1.0);
    }
    /* Bisection fallback if needed */
    double lo = 0.0, hi = 1.0;
    if (fabs(lp_bezier_sample(x1, x2, t) - x) >= 1e-5) {
        for (int i = 0; i < 20; i++) {
            double mid = 0.5 * (lo + hi);
            if (lp_bezier_sample(x1, x2, mid) < x) lo = mid;
            else hi = mid;
        }
        t = 0.5 * (lo + hi);
    }
    return lp_bezier_sample(y1, y2, t);
}

double lp_eval_easing(LpTimingConfig cfg, double t) {
    t = lp_clamp_d(t, 0.0, 1.0);
    switch (cfg.easing) {
        case LP_EASE_LINEAR: return t;
        case LP_EASE_IN:     return lp_solve_cubic_bezier(0.42, 0.0, 1.0, 1.0, t);
        case LP_EASE_OUT:    return lp_solve_cubic_bezier(0.0, 0.0, 0.58, 1.0, t);
        case LP_EASE_IN_OUT: return lp_solve_cubic_bezier(0.42, 0.0, 0.58, 1.0, t);
        case LP_EASE_CUBIC_BEZIER:
            return lp_solve_cubic_bezier(
                lp_clamp_d(cfg.x1, 0.0, 1.0), cfg.y1,
                lp_clamp_d(cfg.x2, 0.0, 1.0), cfg.y2, t);
    }
    return t;
}

double lp_interpolate(double value, const LpInterpolation *interp) {
    if (!interp || interp->stop_count < 2) return value;
    uint32_t n = interp->stop_count;
    if (n > LP_MOTION_MAX_INTERP_STOPS) n = LP_MOTION_MAX_INTERP_STOPS;

    if (value < interp->input_range[0]) {
        if (interp->extrapolate_left == LP_EXTRAPOLATE_CLAMP) {
            return interp->output_range[0];
        }
        if (interp->extrapolate_left == LP_EXTRAPOLATE_IDENTITY) {
            return value;
        }
        double dx = interp->input_range[1] - interp->input_range[0];
        if (fabs(dx) < LP_EPSILON) return interp->output_range[0];
        double t = (value - interp->input_range[0]) / dx;
        return interp->output_range[0] + t * (interp->output_range[1] - interp->output_range[0]);
    }

    if (value > interp->input_range[n - 1]) {
        if (interp->extrapolate_right == LP_EXTRAPOLATE_CLAMP) {
            return interp->output_range[n - 1];
        }
        if (interp->extrapolate_right == LP_EXTRAPOLATE_IDENTITY) {
            return value;
        }
        double dx = interp->input_range[n - 1] - interp->input_range[n - 2];
        if (fabs(dx) < LP_EPSILON) return interp->output_range[n - 1];
        double t = (value - interp->input_range[n - 2]) / dx;
        return interp->output_range[n - 2] + t * (interp->output_range[n - 1] - interp->output_range[n - 2]);
    }

    for (uint32_t i = 0; i + 1 < n; i++) {
        double x0 = interp->input_range[i];
        double x1 = interp->input_range[i + 1];
        if (value >= x0 && value <= x1) {
            double dx = x1 - x0;
            if (fabs(dx) < LP_EPSILON) return interp->output_range[i];
            double t = (value - x0) / dx;
            return interp->output_range[i] + t * (interp->output_range[i + 1] - interp->output_range[i]);
        }
    }
    return interp->output_range[n - 1];
}

double lp_rubber_band(double overscroll, double dimension, double factor) {
    if (dimension <= 0.0 || factor <= 0.0) return 0.0;
    double sign = overscroll < 0.0 ? -1.0 : 1.0;
    double d = fabs(overscroll);
    double res = (1.0 - (1.0 / ((d * factor / dimension) + 1.0))) * dimension;
    return sign * res;
}

int32_t lp_project_detent(double pos, double velocity, const double *detents, uint32_t count, double decel_sec) {
    if (!detents || count == 0) return -1;
    double projected = pos + velocity * decel_sec;
    int32_t best = 0;
    double best_dist = fabs(projected - detents[0]);
    for (uint32_t i = 1; i < count; i++) {
        double d = fabs(projected - detents[i]);
        if (d < best_dist) {
            best_dist = d;
            best = (int32_t)i;
        }
    }
    return best;
}

/* ---- Visual Property Bindings --------------------------------------------------------------- */

bool lp_binding_add(LpMotionEngine *engine, uint32_t surface_id, uint32_t shared_value_id,
                    LpVisualProp prop, const LpInterpolation *opt_interp) {
    if (!engine || surface_id == 0 || shared_value_id == 0) return false;
    for (uint32_t i = 0; i < LP_MOTION_MAX_BINDINGS; i++) {
        if (!engine->bindings[i].active) {
            LpVisualBinding *b = &engine->bindings[i];
            memset(b, 0, sizeof(*b));
            b->active = true;
            b->surface_id = surface_id;
            b->shared_value_id = shared_value_id;
            b->prop = prop;
            if (opt_interp) {
                b->use_interpolation = true;
                b->interp = *opt_interp;
            }
            return true;
        }
    }
    return false;
}

void lp_binding_clear_surface(LpMotionEngine *engine, uint32_t surface_id) {
    if (!engine) return;
    for (uint32_t i = 0; i < LP_MOTION_MAX_BINDINGS; i++) {
        if (engine->bindings[i].active && engine->bindings[i].surface_id == surface_id) {
            engine->bindings[i].active = false;
        }
    }
}

void lp_motion_eval_visual(const LpMotionEngine *engine, uint32_t surface_id, LpMotionVisualState *out) {
    if (!out) return;
    out->translate_x = 0.0;
    out->translate_y = 0.0;
    out->scale_x = 1.0;
    out->scale_y = 1.0;
    out->rotate_deg = 0.0;
    out->opacity = 1.0;
    out->clip_top = 0.0;
    out->clip_right = 0.0;
    out->clip_bottom = 0.0;
    out->clip_left = 0.0;
    out->border_radius = 0.0;
    out->backdrop_opacity = 0.0;
    if (!engine) return;

    for (uint32_t i = 0; i < LP_MOTION_MAX_BINDINGS; i++) {
        const LpVisualBinding *b = &engine->bindings[i];
        if (!b->active || b->surface_id != surface_id) continue;
        const LpSharedValue *sv = lp_sv_find_const(engine, b->shared_value_id);
        if (!sv) continue;
        double v = b->use_interpolation ? lp_interpolate(sv->value, &b->interp) : sv->value;
        switch (b->prop) {
            case LP_PROP_TRANSLATE_X:      out->translate_x = v; break;
            case LP_PROP_TRANSLATE_Y:      out->translate_y = v; break;
            case LP_PROP_SCALE:            out->scale_x = v; out->scale_y = v; break;
            case LP_PROP_SCALE_X:          out->scale_x = v; break;
            case LP_PROP_SCALE_Y:          out->scale_y = v; break;
            case LP_PROP_ROTATE_DEG:       out->rotate_deg = v; break;
            case LP_PROP_OPACITY:          out->opacity = lp_clamp_d(v, 0.0, 1.0); break;
            case LP_PROP_CLIP_TOP:         out->clip_top = v; break;
            case LP_PROP_CLIP_RIGHT:       out->clip_right = v; break;
            case LP_PROP_CLIP_BOTTOM:      out->clip_bottom = v; break;
            case LP_PROP_CLIP_LEFT:        out->clip_left = v; break;
            case LP_PROP_BORDER_RADIUS:    out->border_radius = v < 0.0 ? 0.0 : v; break;
            case LP_PROP_BACKDROP_OPACITY: out->backdrop_opacity = lp_clamp_d(v, 0.0, 1.0); break;
        }
    }
}

/* ---- Gesture Recognizer & Velocity Tracker -------------------------------------------------- */

static void lp_vel_record(LpGestureInstance *g, double x, double y, double t_ms) {
    uint32_t idx = (g->vel_head + g->vel_count) % LP_MOTION_VEL_HISTORY;
    if (g->vel_count == LP_MOTION_VEL_HISTORY) {
        g->vel_head = (g->vel_head + 1) % LP_MOTION_VEL_HISTORY;
    } else {
        g->vel_count++;
    }
    g->vel_ring[idx].x = x;
    g->vel_ring[idx].y = y;
    g->vel_ring[idx].t_ms = t_ms;
}

static void lp_vel_estimate(const LpGestureInstance *g, double *vx_out, double *vy_out) {
    *vx_out = 0.0;
    *vy_out = 0.0;
    if (g->vel_count < 2) return;
    uint32_t oldest_idx = g->vel_head;
    uint32_t newest_idx = (g->vel_head + g->vel_count - 1) % LP_MOTION_VEL_HISTORY;
    /* Prefer samples within the last 100ms */
    double newest_t = g->vel_ring[newest_idx].t_ms;
    for (uint32_t i = 0; i + 1 < g->vel_count; i++) {
        uint32_t cand = (g->vel_head + i) % LP_MOTION_VEL_HISTORY;
        if (newest_t - g->vel_ring[cand].t_ms <= 100.0) {
            oldest_idx = cand;
            break;
        }
    }
    double dt_sec = (newest_t - g->vel_ring[oldest_idx].t_ms) / 1000.0;
    if (dt_sec <= 1e-4) return;
    *vx_out = (g->vel_ring[newest_idx].x - g->vel_ring[oldest_idx].x) / dt_sec;
    *vy_out = (g->vel_ring[newest_idx].y - g->vel_ring[oldest_idx].y) / dt_sec;
}

bool lp_gesture_register(LpMotionEngine *engine, LpGestureConfig cfg) {
    if (!engine || cfg.id == 0) return false;
    if (cfg.activation_slop_px <= 0.0) cfg.activation_slop_px = 6.0;
    if (cfg.edge_width_px <= 0.0) cfg.edge_width_px = 28.0;
    if (cfg.container_extent_px <= 0.0) cfg.container_extent_px = 400.0;
    if (cfg.velocity_threshold <= 0.0) cfg.velocity_threshold = 500.0;
    if (cfg.long_press_ms <= 0.0) cfg.long_press_ms = 450.0;
    if (cfg.rubber_band_factor <= 0.0) cfg.rubber_band_factor = 0.55;
    if (cfg.detent_count > LP_MOTION_MAX_DETENTS) cfg.detent_count = LP_MOTION_MAX_DETENTS;
    cfg.snap_spring = lp_sanitize_spring(cfg.snap_spring);

    LpGestureInstance *existing = lp_gesture_find(engine, cfg.id);
    if (existing) {
        existing->cfg = cfg;
        return true;
    }
    for (uint32_t i = 0; i < LP_MOTION_MAX_GESTURES; i++) {
        if (!engine->gestures[i].active) {
            LpGestureInstance *g = &engine->gestures[i];
            memset(g, 0, sizeof(*g));
            g->active = true;
            g->cfg = cfg;
            return true;
        }
    }
    return false;
}

bool lp_gesture_unregister(LpMotionEngine *engine, uint32_t gesture_id) {
    LpGestureInstance *g = lp_gesture_find(engine, gesture_id);
    if (!g) return false;
    g->active = false;
    return true;
}

bool lp_gesture_feed(LpMotionEngine *engine, uint32_t gesture_id, LpPointerSample s) {
    LpGestureInstance *g = lp_gesture_find(engine, gesture_id);
    if (!g) return false;

    if (s.phase == LP_PHASE_BEGAN) {
        /* Edge swipe-back only arms when starting within edge_width_px of the leading edge. */
        if (g->cfg.kind == LP_GESTURE_EDGE_SWIPE_BACK && s.x > g->cfg.edge_width_px) {
            g->tracking = false;
            g->activated = false;
            return true;
        }
        g->tracking = true;
        g->activated = false;
        g->long_press_fired = false;
        g->start_x = s.x;
        g->start_y = s.y;
        g->last_x = s.x;
        g->last_y = s.y;
        g->start_time_ms = s.timestamp_ms;
        g->vel_count = 0;
        g->vel_head = 0;
        lp_vel_record(g, s.x, s.y, s.timestamp_ms);

        double cur = 0.0;
        g->base_sv_x = lp_sv_get(engine, g->cfg.target_sv_x, &cur) ? cur : 0.0;
        g->base_sv_y = lp_sv_get(engine, g->cfg.target_sv_y, &cur) ? cur : 0.0;
        g->base_sv_scale = lp_sv_get(engine, g->cfg.target_sv_scale, &cur) ? cur : 1.0;
        g->base_sv_rotation = lp_sv_get(engine, g->cfg.target_sv_rotation, &cur) ? cur : 0.0;

        /* Interrupt any running spring immediately for 1:1 finger tracking. */
        if (g->cfg.target_sv_x) lp_sv_cancel(engine, g->cfg.target_sv_x);
        if (g->cfg.target_sv_y) lp_sv_cancel(engine, g->cfg.target_sv_y);
        if (g->cfg.target_sv_scale) lp_sv_cancel(engine, g->cfg.target_sv_scale);
        if (g->cfg.target_sv_rotation) lp_sv_cancel(engine, g->cfg.target_sv_rotation);
        return true;
    }

    if (!g->tracking) return true;

    double dx = s.x - g->start_x;
    double dy = s.y - g->start_y;
    double dist = hypot(dx, dy);

    if (s.phase == LP_PHASE_CHANGED) {
        g->last_x = s.x;
        g->last_y = s.y;
        lp_vel_record(g, s.x, s.y, s.timestamp_ms);

        if (g->cfg.kind == LP_GESTURE_LONG_PRESS) {
            if (dist > g->cfg.activation_slop_px) {
                g->tracking = false;
            }
            return true;
        }

        if (!g->activated) {
            bool should_activate = false;
            if (g->cfg.kind == LP_GESTURE_PINCH) {
                should_activate = fabs(s.scale - 1.0) > 0.02;
            } else if (g->cfg.kind == LP_GESTURE_ROTATION) {
                should_activate = fabs(s.rotation_deg) > 1.0;
            } else if (g->cfg.kind == LP_GESTURE_EDGE_SWIPE_BACK) {
                should_activate = (dx >= g->cfg.activation_slop_px && fabs(dx) >= fabs(dy));
            } else {
                should_activate = (dist >= g->cfg.activation_slop_px);
            }
            if (!should_activate) return true;
            g->activated = true;
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_GESTURE_START;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            lp_push_event(engine, ev);
        }

        /* Apply direct UI-thread shared value updates (zero Lean round-trip!). */
        if (g->cfg.kind == LP_GESTURE_PINCH) {
            if (g->cfg.target_sv_scale && isfinite(s.scale) && s.scale > 0.0) {
                lp_sv_set(engine, g->cfg.target_sv_scale, lp_clamp_d(g->base_sv_scale * s.scale, 0.25, 4.0));
            }
            return true;
        }
        if (g->cfg.kind == LP_GESTURE_ROTATION) {
            if (g->cfg.target_sv_rotation && isfinite(s.rotation_deg)) {
                lp_sv_set(engine, g->cfg.target_sv_rotation, g->base_sv_rotation + s.rotation_deg);
            }
            return true;
        }
        if (g->cfg.kind == LP_GESTURE_EDGE_SWIPE_BACK) {
            double clamped = lp_clamp_d(dx, 0.0, g->cfg.container_extent_px);
            if (g->cfg.target_sv_x) lp_sv_set(engine, g->cfg.target_sv_x, clamped);
            return true;
        }
        if (g->cfg.kind == LP_GESTURE_DRAG_TO_DISMISS) {
            double next_y = g->base_sv_y + dy;
            if (g->cfg.detent_count > 0) {
                double min_d = g->cfg.detents[0];
                if (next_y < min_d) {
                    next_y = min_d + lp_rubber_band(next_y - min_d, g->cfg.container_extent_px, g->cfg.rubber_band_factor);
                }
            } else if (next_y < 0.0) {
                next_y = lp_rubber_band(next_y, g->cfg.container_extent_px, g->cfg.rubber_band_factor);
            }
            if (g->cfg.target_sv_y) lp_sv_set(engine, g->cfg.target_sv_y, next_y);
            return true;
        }

        /* Standard PAN / SWIPE */
        if (g->cfg.target_sv_x && (g->cfg.axis == LP_AXIS_BOTH || g->cfg.axis == LP_AXIS_HORIZONTAL)) {
            lp_sv_set(engine, g->cfg.target_sv_x, g->base_sv_x + dx);
        }
        if (g->cfg.target_sv_y && (g->cfg.axis == LP_AXIS_BOTH || g->cfg.axis == LP_AXIS_VERTICAL)) {
            lp_sv_set(engine, g->cfg.target_sv_y, g->base_sv_y + dy);
        }
        return true;
    }

    /* ENDED or CANCELLED */
    double vx = 0.0, vy = 0.0;
    lp_vel_estimate(g, &vx, &vy);
    bool was_activated = g->activated;
    g->tracking = false;
    g->activated = false;

    if (!was_activated) return true;

    LpSpringConfig sp = g->cfg.snap_spring;

    if (g->cfg.kind == LP_GESTURE_EDGE_SWIPE_BACK) {
        double cur_x = 0.0;
        lp_sv_get(engine, g->cfg.target_sv_x, &cur_x);
        double progress = cur_x / g->cfg.container_extent_px;
        double threshold = g->cfg.dismiss_threshold > 0.0 ? g->cfg.dismiss_threshold : 0.35;
        bool commit = (s.phase == LP_PHASE_ENDED) &&
                      (progress >= threshold || vx >= g->cfg.velocity_threshold);
        sp.initial_velocity = vx;
        if (commit) {
            if (g->cfg.target_sv_x) lp_sv_with_spring(engine, g->cfg.target_sv_x, g->cfg.container_extent_px, sp);
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_SWIPE_BACK_COMMITTED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.value = progress;
            ev.velocity = vx;
            lp_push_event(engine, ev);
        } else {
            if (g->cfg.target_sv_x) lp_sv_with_spring(engine, g->cfg.target_sv_x, 0.0, sp);
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_SWIPE_BACK_CANCELLED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.value = progress;
            ev.velocity = vx;
            lp_push_event(engine, ev);
        }
        return true;
    }

    if (g->cfg.kind == LP_GESTURE_DRAG_TO_DISMISS) {
        double cur_y = 0.0;
        lp_sv_get(engine, g->cfg.target_sv_y, &cur_y);
        double dismiss_px = g->cfg.dismiss_threshold > 1.0
            ? g->cfg.dismiss_threshold
            : g->cfg.container_extent_px * (g->cfg.dismiss_threshold > 0.0 ? g->cfg.dismiss_threshold : 0.55);
        bool dismiss = g->cfg.dismissible && (s.phase == LP_PHASE_ENDED) &&
                       (cur_y >= dismiss_px || vy >= g->cfg.velocity_threshold);
        sp.initial_velocity = vy;
        if (dismiss) {
            if (g->cfg.target_sv_y) lp_sv_with_spring(engine, g->cfg.target_sv_y, g->cfg.container_extent_px, sp);
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_SHEET_DISMISSED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.value = cur_y;
            ev.velocity = vy;
            lp_push_event(engine, ev);
        } else if (g->cfg.detent_count > 0) {
            int32_t next_detent = lp_project_detent(cur_y, vy, g->cfg.detents, g->cfg.detent_count, 0.16);
            if (next_detent < 0) next_detent = 0;
            g->active_detent = next_detent;
            if (g->cfg.target_sv_y) lp_sv_with_spring(engine, g->cfg.target_sv_y, g->cfg.detents[next_detent], sp);
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_DETENT_CHANGED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.int_arg = next_detent;
            ev.value = g->cfg.detents[next_detent];
            ev.velocity = vy;
            lp_push_event(engine, ev);
        } else {
            if (g->cfg.target_sv_y) lp_sv_with_spring(engine, g->cfg.target_sv_y, 0.0, sp);
        }
        LpDiscreteEvent end_ev;
        memset(&end_ev, 0, sizeof(end_ev));
        end_ev.kind = LP_EVENT_GESTURE_END;
        end_ev.source_id = g->cfg.id;
        end_ev.surface_id = g->cfg.surface_id;
        end_ev.value = cur_y;
        end_ev.velocity = vy;
        lp_push_event(engine, end_ev);
        return true;
    }

    if (g->cfg.kind == LP_GESTURE_SWIPE && s.phase == LP_PHASE_ENDED) {
        double thresh = g->cfg.dismiss_threshold > 0.0 ? g->cfg.dismiss_threshold : 100.0;
        int32_t dir = 0;
        if (fabs(dx) >= fabs(dy)) {
            if (dx >= thresh || vx >= g->cfg.velocity_threshold) dir = 1;       /* right */
            else if (dx <= -thresh || vx <= -g->cfg.velocity_threshold) dir = -1; /* left */
        } else {
            if (dy >= thresh || vy >= g->cfg.velocity_threshold) dir = 2;       /* down */
            else if (dy <= -thresh || vy <= -g->cfg.velocity_threshold) dir = -2; /* up */
        }
        if (dir != 0) {
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_SWIPE_DETECTED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.int_arg = dir;
            ev.value = (dir == 1 || dir == -1) ? dx : dy;
            ev.velocity = (dir == 1 || dir == -1) ? vx : vy;
            lp_push_event(engine, ev);
        }
    }

    /* Spring back to rest (0,0 / scale 1 / rot 0) or emit gesture end */
    if (g->cfg.kind == LP_GESTURE_PAN || g->cfg.kind == LP_GESTURE_SWIPE) {
        if (g->cfg.target_sv_x) {
            sp.initial_velocity = vx;
            lp_sv_with_spring(engine, g->cfg.target_sv_x, 0.0, sp);
        }
        if (g->cfg.target_sv_y) {
            sp.initial_velocity = vy;
            lp_sv_with_spring(engine, g->cfg.target_sv_y, 0.0, sp);
        }
    } else if (g->cfg.kind == LP_GESTURE_PINCH) {
        if (g->cfg.target_sv_scale) lp_sv_with_spring(engine, g->cfg.target_sv_scale, 1.0, sp);
    } else if (g->cfg.kind == LP_GESTURE_ROTATION) {
        if (g->cfg.target_sv_rotation) lp_sv_with_spring(engine, g->cfg.target_sv_rotation, 0.0, sp);
    }

    LpDiscreteEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.kind = LP_EVENT_GESTURE_END;
    ev.source_id = g->cfg.id;
    ev.surface_id = g->cfg.surface_id;
    ev.value = dist;
    ev.velocity = hypot(vx, vy);
    lp_push_event(engine, ev);
    return true;
}

/* ---- RK4 Damped Harmonic Oscillator Spring Step --------------------------------------------- */

static void lp_spring_rk4_step(double *x, double *v, double target, const LpSpringConfig *c, double h) {
    double k = c->stiffness;
    double d = c->damping;
    double inv_m = 1.0 / c->mass;

    double x1 = *x - target;
    double v1 = *v;
    double a1 = (-k * x1 - d * v1) * inv_m;

    double x2 = x1 + 0.5 * h * v1;
    double v2 = v1 + 0.5 * h * a1;
    double a2 = (-k * x2 - d * v2) * inv_m;

    double x3 = x1 + 0.5 * h * v2;
    double v3 = v1 + 0.5 * h * a2;
    double a3 = (-k * x3 - d * v3) * inv_m;

    double x4 = x1 + h * v3;
    double v4 = v1 + h * a3;
    double a4 = (-k * x4 - d * v4) * inv_m;

    *x = target + x1 + (h / 6.0) * (v1 + 2.0 * v2 + 2.0 * v3 + v4);
    *v = v1 + (h / 6.0) * (a1 + 2.0 * a2 + 2.0 * a3 + a4);
}

bool lp_motion_has_active_animations(const LpMotionEngine *engine) {
    if (!engine) return false;
    for (uint32_t i = 0; i < LP_MOTION_MAX_SHARED_VALUES; i++) {
        if (engine->values[i].active && engine->values[i].mode != LP_ANIM_IDLE) {
            return true;
        }
    }
    for (uint32_t i = 0; i < LP_MOTION_MAX_GESTURES; i++) {
        const LpGestureInstance *g = &engine->gestures[i];
        if (g->active && g->tracking && g->cfg.kind == LP_GESTURE_LONG_PRESS && !g->long_press_fired) {
            return true;
        }
    }
    return false;
}

bool lp_motion_tick(LpMotionEngine *engine, double dt_sec, double now_ms) {
    if (!engine) return false;
    if (!isfinite(dt_sec) || dt_sec < 0.0) dt_sec = 0.0;
    if (dt_sec > LP_MAX_DT_SEC) dt_sec = LP_MAX_DT_SEC;

    engine->frame_count++;
    bool any_active = false;

    /* Check long-press timers */
    for (uint32_t i = 0; i < LP_MOTION_MAX_GESTURES; i++) {
        LpGestureInstance *g = &engine->gestures[i];
        if (!g->active || !g->tracking || g->cfg.kind != LP_GESTURE_LONG_PRESS || g->long_press_fired) {
            continue;
        }
        if (now_ms - g->start_time_ms >= g->cfg.long_press_ms) {
            g->long_press_fired = true;
            g->activated = true;
            LpDiscreteEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.kind = LP_EVENT_LONG_PRESS_TRIGGERED;
            ev.source_id = g->cfg.id;
            ev.surface_id = g->cfg.surface_id;
            ev.value = now_ms - g->start_time_ms;
            lp_push_event(engine, ev);
        } else {
            any_active = true;
        }
    }

    /* Advance all active shared values */
    for (uint32_t i = 0; i < LP_MOTION_MAX_SHARED_VALUES; i++) {
        LpSharedValue *sv = &engine->values[i];
        if (!sv->active || sv->mode == LP_ANIM_IDLE) continue;

        if (sv->mode == LP_ANIM_SPRING) {
            double before_sign = sv->value - sv->target;
            double rem = dt_sec;
            while (rem > LP_EPSILON) {
                double h = rem > LP_SPRING_SUBSTEP ? LP_SPRING_SUBSTEP : rem;
                lp_spring_rk4_step(&sv->value, &sv->velocity, sv->target, &sv->spring, h);
                rem -= h;
            }
            double after_sign = sv->value - sv->target;
            bool overshot = sv->spring.overshoot_clamping &&
                            ((before_sign < 0.0 && after_sign > 0.0) || (before_sign > 0.0 && after_sign < 0.0));

            double disp = fabs(sv->target - sv->value);
            double spd = fabs(sv->velocity);
            if (overshot || (disp <= sv->spring.rest_displacement_threshold &&
                             spd <= sv->spring.rest_speed_threshold)) {
                sv->value = sv->target;
                sv->velocity = 0.0;
                sv->mode = LP_ANIM_IDLE;
                lp_check_threshold(engine, sv);
                LpDiscreteEvent ev;
                memset(&ev, 0, sizeof(ev));
                ev.kind = LP_EVENT_SPRING_SETTLED;
                ev.source_id = sv->id;
                ev.value = sv->value;
                lp_push_event(engine, ev);
            } else {
                lp_check_threshold(engine, sv);
                any_active = true;
            }
        } else if (sv->mode == LP_ANIM_TIMING) {
            sv->timing_elapsed_ms += dt_sec * 1000.0;
            double progress = sv->timing.duration_ms > 0.0
                ? sv->timing_elapsed_ms / sv->timing.duration_ms
                : 1.0;
            if (progress >= 1.0) {
                sv->value = sv->target;
                sv->velocity = 0.0;
                sv->mode = LP_ANIM_IDLE;
                lp_check_threshold(engine, sv);
                LpDiscreteEvent ev;
                memset(&ev, 0, sizeof(ev));
                ev.kind = LP_EVENT_SPRING_SETTLED;
                ev.source_id = sv->id;
                ev.value = sv->value;
                lp_push_event(engine, ev);
            } else {
                double eased = lp_eval_easing(sv->timing, progress);
                double prev = sv->value;
                sv->value = sv->timing_start_value + eased * (sv->target - sv->timing_start_value);
                if (dt_sec > LP_EPSILON) sv->velocity = (sv->value - prev) / dt_sec;
                lp_check_threshold(engine, sv);
                any_active = true;
            }
        } else if (sv->mode == LP_ANIM_DECAY) {
            double dt_ms = dt_sec * 1000.0;
            double factor = pow(sv->decay.deceleration, dt_ms);
            double prev_v = sv->velocity;
            sv->velocity *= factor;
            /* Integrate exponential decay accurately: integral v0 * r^t dt */
            double ln_r = log(sv->decay.deceleration);
            double delta = (fabs(ln_r) > LP_EPSILON)
                ? (prev_v * (factor - 1.0)) / (ln_r * 1000.0)
                : prev_v * dt_sec;
            sv->value += delta;
            bool clamped = false;
            if (sv->decay.clamp_enabled) {
                if (sv->value <= sv->decay.clamp_min) {
                    sv->value = sv->decay.clamp_min;
                    clamped = true;
                } else if (sv->value >= sv->decay.clamp_max) {
                    sv->value = sv->decay.clamp_max;
                    clamped = true;
                }
            }
            if (clamped || fabs(sv->velocity) < 5.0) {
                sv->velocity = 0.0;
                sv->mode = LP_ANIM_IDLE;
                lp_check_threshold(engine, sv);
                LpDiscreteEvent ev;
                memset(&ev, 0, sizeof(ev));
                ev.kind = LP_EVENT_SPRING_SETTLED;
                ev.source_id = sv->id;
                ev.value = sv->value;
                lp_push_event(engine, ev);
            } else {
                lp_check_threshold(engine, sv);
                any_active = true;
            }
        }
    }

    return any_active;
}

uint32_t lp_motion_event_count(const LpMotionEngine *engine) {
    return engine ? engine->event_count : 0;
}

bool lp_motion_pop_event(LpMotionEngine *engine, LpDiscreteEvent *out) {
    if (!engine || !out || engine->event_count == 0) return false;
    *out = engine->events[engine->event_head];
    engine->event_head = (engine->event_head + 1) % LP_MOTION_MAX_EVENTS;
    engine->event_count--;
    return true;
}
