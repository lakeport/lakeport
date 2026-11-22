#define _POSIX_C_SOURCE 199309L
#include "lp_gesture_spring.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int g_passed = 0;

static void check_near(double actual, double expected, double eps, const char *label) {
    if (fabs(actual - expected) > eps) {
        fprintf(stderr, "FAIL [%s]: got %.6f expected %.6f (eps=%.6f)\n", label, actual, expected, eps);
        assert(0);
    }
}

static void test_spring_convergence_120hz(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);

    /* Underdamped bouncy spring */
    assert(lp_sv_create(&eng, 1, 0.0));
    LpSpringConfig bouncy = lp_spring_bouncy();
    assert(lp_sv_with_spring(&eng, 1, 300.0, bouncy));

    double max_val = 0.0;
    double t_ms = 0.0;
    const double dt = 1.0 / 120.0;
    int frames = 0;
    while (lp_motion_tick(&eng, dt, t_ms) && frames < 1200) {
        double v = 0.0;
        assert(lp_sv_get(&eng, 1, &v));
        if (v > max_val) max_val = v;
        t_ms += dt * 1000.0;
        frames++;
    }
    double final_val = 0.0;
    assert(lp_sv_get(&eng, 1, &final_val));
    check_near(final_val, 300.0, 1e-6, "bouncy spring settles at exact target");
    assert(max_val > 300.0); /* underdamped must overshoot */
    assert(frames < 600);    /* settles within 5s */
    assert(lp_motion_event_count(&eng) == 1); /* ONLY 1 discrete event across hundreds of 120Hz frames! */

    LpDiscreteEvent ev;
    assert(lp_motion_pop_event(&eng, &ev));
    assert(ev.kind == LP_EVENT_SPRING_SETTLED);
    assert(ev.source_id == 1);

    /* Overdamped spring with overshoot_clamping must never exceed target */
    assert(lp_sv_create(&eng, 2, 0.0));
    LpSpringConfig clamped = lp_spring_bouncy();
    clamped.overshoot_clamping = true;
    assert(lp_sv_with_spring(&eng, 2, 200.0, clamped));
    while (lp_motion_tick(&eng, dt, t_ms)) {
        double v = 0.0;
        assert(lp_sv_get(&eng, 2, &v));
        assert(v <= 200.0001);
        t_ms += dt * 1000.0;
    }
    assert(lp_sv_get(&eng, 2, &final_val));
    check_near(final_val, 200.0, 1e-6, "clamped spring settles at target");

    /* Critically damped spring converges cleanly without oscillation */
    assert(lp_sv_create(&eng, 3, 100.0));
    LpSpringConfig crit = lp_spring_default();
    crit.stiffness = 100.0;
    crit.mass = 1.0;
    crit.damping = 20.0; /* 2*sqrt(k*m) = 20 */
    assert(lp_sv_with_spring(&eng, 3, 0.0, crit));
    double prev = 100.0;
    while (lp_motion_tick(&eng, dt, t_ms)) {
        double v = 0.0;
        assert(lp_sv_get(&eng, 3, &v));
        assert(v <= prev + 1e-6); /* monotonic decrease */
        assert(v >= -1e-4);
        prev = v;
        t_ms += dt * 1000.0;
    }
    assert(lp_sv_get(&eng, 3, &final_val));
    check_near(final_val, 0.0, 1e-6, "critically damped converges to 0");

    g_passed++;
}

static void test_timing_and_interpolation(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);

    assert(lp_sv_create(&eng, 10, 0.0));
    LpTimingConfig tc = lp_timing_default(200.0);
    tc.easing = LP_EASE_IN_OUT;
    assert(lp_sv_with_timing(&eng, 10, 100.0, tc));

    /* Halfway through symmetric ease-in-out should be near 50 */
    double t_ms = 0.0;
    for (int i = 0; i < 12; i++) {
        lp_motion_tick(&eng, 1.0 / 120.0, t_ms);
        t_ms += 1000.0 / 120.0;
    }
    double mid = 0.0;
    assert(lp_sv_get(&eng, 10, &mid));
    check_near(mid, 50.0, 2.0, "ease-in-out midpoint");

    while (lp_motion_tick(&eng, 1.0 / 120.0, t_ms)) {
        t_ms += 1000.0 / 120.0;
    }
    double end_v = 0.0;
    assert(lp_sv_get(&eng, 10, &end_v));
    check_near(end_v, 100.0, 1e-6, "timing reaches exact target");

    /* Piecewise-linear interpolation with CLAMP / EXTEND / IDENTITY */
    LpInterpolation interp;
    memset(&interp, 0, sizeof(interp));
    interp.stop_count = 3;
    interp.input_range[0] = 0.0;   interp.output_range[0] = 1.0;
    interp.input_range[1] = 100.0; interp.output_range[1] = 0.5;
    interp.input_range[2] = 200.0; interp.output_range[2] = 0.0;
    interp.extrapolate_left = LP_EXTRAPOLATE_CLAMP;
    interp.extrapolate_right = LP_EXTRAPOLATE_EXTEND;

    check_near(lp_interpolate(-50.0, &interp), 1.0, 1e-6, "interp clamp left");
    check_near(lp_interpolate(50.0, &interp), 0.75, 1e-6, "interp mid seg 0");
    check_near(lp_interpolate(150.0, &interp), 0.25, 1e-6, "interp mid seg 1");
    check_near(lp_interpolate(300.0, &interp), -0.5, 1e-6, "interp extend right");

    interp.extrapolate_left = LP_EXTRAPOLATE_IDENTITY;
    check_near(lp_interpolate(-25.0, &interp), -25.0, 1e-6, "interp identity left");

    g_passed++;
}

static void test_drag_to_dismiss_and_detents(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);

    assert(lp_sv_create(&eng, 1, 200.0)); /* sheet starts at middle detent (y=200px) */

    /* Bind sheet translateY + backdrop opacity interpolation */
    assert(lp_binding_add(&eng, 100, 1, LP_PROP_TRANSLATE_Y, NULL));
    LpInterpolation backdrop;
    memset(&backdrop, 0, sizeof(backdrop));
    backdrop.stop_count = 2;
    backdrop.input_range[0] = 0.0;   backdrop.output_range[0] = 0.6;
    backdrop.input_range[1] = 500.0; backdrop.output_range[1] = 0.0;
    backdrop.extrapolate_left = LP_EXTRAPOLATE_CLAMP;
    backdrop.extrapolate_right = LP_EXTRAPOLATE_CLAMP;
    assert(lp_binding_add(&eng, 100, 1, LP_PROP_BACKDROP_OPACITY, &backdrop));

    LpGestureConfig gc;
    memset(&gc, 0, sizeof(gc));
    gc.id = 1;
    gc.surface_id = 100;
    gc.kind = LP_GESTURE_DRAG_TO_DISMISS;
    gc.axis = LP_AXIS_VERTICAL;
    gc.target_sv_y = 1;
    gc.container_extent_px = 500.0;
    gc.dismiss_threshold = 360.0;
    gc.velocity_threshold = 900.0;
    gc.detent_count = 3;
    gc.detents[0] = 40.0;  /* expanded */
    gc.detents[1] = 200.0; /* half */
    gc.detents[2] = 320.0; /* collapsed */
    gc.dismissible = true;
    gc.snap_spring = lp_spring_snappy();
    assert(lp_gesture_register(&eng, gc));

    /* Drag upward to expand (y=200 -> y=70) */
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 300, 1, 0, 0.0, LP_PHASE_BEGAN});
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 260, 1, 0, 16.0, LP_PHASE_CHANGED});
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 170, 1, 0, 40.0, LP_PHASE_CHANGED});

    LpMotionVisualState vis;
    lp_motion_eval_visual(&eng, 100, &vis);
    check_near(vis.translate_y, 70.0, 1e-6, "sheet tracks finger directly on UI thread");
    assert(vis.backdrop_opacity > 0.45 && vis.backdrop_opacity < 0.6);

    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 170, 1, 0, 56.0, LP_PHASE_ENDED});

    /* Should snap to detent 0 (40.0px) */
    bool saw_start = false, saw_detent0 = false;
    LpDiscreteEvent ev;
    while (lp_motion_pop_event(&eng, &ev)) {
        if (ev.kind == LP_EVENT_GESTURE_START) saw_start = true;
        if (ev.kind == LP_EVENT_DETENT_CHANGED && ev.int_arg == 0) saw_detent0 = true;
    }
    assert(saw_start && saw_detent0);

    double t_ms = 60.0;
    while (lp_motion_tick(&eng, 1.0 / 120.0, t_ms)) t_ms += 8.33;
    lp_motion_eval_visual(&eng, 100, &vis);
    check_near(vis.translate_y, 40.0, 1e-6, "sheet settled at expanded detent");

    /* Now fling downward past dismiss velocity threshold */
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 100, 1, 0, 1000.0, LP_PHASE_BEGAN});
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 140, 1, 0, 1016.0, LP_PHASE_CHANGED});
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 220, 1, 0, 1040.0, LP_PHASE_CHANGED});
    lp_gesture_feed(&eng, 1, (LpPointerSample){100, 280, 1, 0, 1056.0, LP_PHASE_ENDED});

    bool saw_dismissed = false;
    while (lp_motion_pop_event(&eng, &ev)) {
        if (ev.kind == LP_EVENT_SHEET_DISMISSED) saw_dismissed = true;
    }
    assert(saw_dismissed);

    g_passed++;
}

static void test_edge_swipe_back_and_pinch_longpress(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);

    assert(lp_sv_create(&eng, 1, 0.0)); /* swipe-back tx */
    assert(lp_sv_create(&eng, 2, 1.0)); /* pinch scale */
    assert(lp_sv_create(&eng, 3, 0.0)); /* rotation deg */

    LpGestureConfig edge;
    memset(&edge, 0, sizeof(edge));
    edge.id = 10;
    edge.surface_id = 10;
    edge.kind = LP_GESTURE_EDGE_SWIPE_BACK;
    edge.target_sv_x = 1;
    edge.edge_width_px = 28.0;
    edge.container_extent_px = 390.0;
    edge.dismiss_threshold = 0.35;
    edge.velocity_threshold = 700.0;
    edge.snap_spring = lp_spring_snappy();
    assert(lp_gesture_register(&eng, edge));

    /* Starting away from edge (x=80) must NOT arm edge swipe-back */
    lp_gesture_feed(&eng, 10, (LpPointerSample){80, 200, 1, 0, 0, LP_PHASE_BEGAN});
    lp_gesture_feed(&eng, 10, (LpPointerSample){260, 200, 1, 0, 50, LP_PHASE_CHANGED});
    lp_gesture_feed(&eng, 10, (LpPointerSample){260, 200, 1, 0, 66, LP_PHASE_ENDED});
    assert(lp_motion_event_count(&eng) == 0);

    /* Starting within 28px edge and dragging 50% commits swipe-back */
    lp_gesture_feed(&eng, 10, (LpPointerSample){12, 200, 1, 0, 100, LP_PHASE_BEGAN});
    lp_gesture_feed(&eng, 10, (LpPointerSample){212, 202, 1, 0, 200, LP_PHASE_CHANGED});
    lp_gesture_feed(&eng, 10, (LpPointerSample){212, 202, 1, 0, 216, LP_PHASE_ENDED});
    bool committed = false;
    LpDiscreteEvent ev;
    while (lp_motion_pop_event(&eng, &ev)) {
        if (ev.kind == LP_EVENT_SWIPE_BACK_COMMITTED) committed = true;
    }
    assert(committed);

    /* Long-press triggers after 450ms hold */
    LpGestureConfig lp;
    memset(&lp, 0, sizeof(lp));
    lp.id = 11;
    lp.surface_id = 11;
    lp.kind = LP_GESTURE_LONG_PRESS;
    lp.long_press_ms = 450.0;
    assert(lp_gesture_register(&eng, lp));
    lp_gesture_feed(&eng, 11, (LpPointerSample){50, 50, 1, 0, 1000.0, LP_PHASE_BEGAN});
    lp_motion_tick(&eng, 0.016, 1200.0);
    assert(lp_motion_event_count(&eng) == 0);
    lp_motion_tick(&eng, 0.016, 1460.0);
    assert(lp_motion_pop_event(&eng, &ev));
    assert(ev.kind == LP_EVENT_LONG_PRESS_TRIGGERED);

    /* Pinch + rotation update shared values */
    LpGestureConfig pinch;
    memset(&pinch, 0, sizeof(pinch));
    pinch.id = 12; pinch.surface_id = 12;
    pinch.kind = LP_GESTURE_PINCH; pinch.target_sv_scale = 2;
    assert(lp_gesture_register(&eng, pinch));
    lp_gesture_feed(&eng, 12, (LpPointerSample){100, 100, 1.0, 0, 2000.0, LP_PHASE_BEGAN});
    lp_gesture_feed(&eng, 12, (LpPointerSample){100, 100, 1.8, 0, 2016.0, LP_PHASE_CHANGED});
    double sc = 0.0;
    assert(lp_sv_get(&eng, 2, &sc));
    check_near(sc, 1.8, 1e-6, "pinch updates scale");

    g_passed++;
}

static void test_reduced_motion_and_threshold(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);
    lp_motion_set_reduced_motion(&eng, true);

    assert(lp_sv_create(&eng, 1, 0.0));
    assert(lp_sv_set_threshold(&eng, 1, 50.0));
    assert(lp_sv_with_spring(&eng, 1, 100.0, lp_spring_bouncy()));

    double v = 0.0;
    assert(lp_sv_get(&eng, 1, &v));
    check_near(v, 100.0, 1e-6, "reduced motion snaps immediately");
    assert(!lp_motion_has_active_animations(&eng));

    bool crossed = false, settled = false;
    LpDiscreteEvent ev;
    while (lp_motion_pop_event(&eng, &ev)) {
        if (ev.kind == LP_EVENT_SNAP_THRESHOLD_CROSSED && ev.int_arg == 1) crossed = true;
        if (ev.kind == LP_EVENT_SPRING_SETTLED) settled = true;
    }
    assert(crossed && settled);

    g_passed++;
}

static void benchmark_120hz_throughput(void) {
    LpMotionEngine eng;
    lp_motion_init(&eng);
    for (uint32_t i = 1; i <= 32; i++) {
        assert(lp_sv_create(&eng, i, 0.0));
        assert(lp_sv_with_spring(&eng, i, (double)(i * 25), lp_spring_bouncy()));
    }

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    double now_ms = 0.0;
    const int kFrames = 10000;
    for (int f = 0; f < kFrames; f++) {
        lp_motion_tick(&eng, 1.0 / 120.0, now_ms);
        now_ms += 1000.0 / 120.0;
        if (f % 200 == 199) {
            for (uint32_t i = 1; i <= 32; i++) {
                lp_sv_with_spring(&eng, i, (f % 400 == 199) ? 0.0 : (double)(i * 25), lp_spring_bouncy());
            }
        }
    }
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double elapsed_us = (double)(t1.tv_sec - t0.tv_sec) * 1e6 + (double)(t1.tv_nsec - t0.tv_nsec) / 1e3;
    double us_per_frame = elapsed_us / (double)kFrames;
    printf("[BENCH] 32 active RK4 springs x %d frames (120Hz): total=%.2f ms, avg=%.3f us/frame (budget=8333 us)\n",
           kFrames, elapsed_us / 1000.0, us_per_frame);
    assert(us_per_frame < 500.0); /* Must stay far below 8.33ms 120Hz budget */
    g_passed++;
}

int main(void) {
    test_spring_convergence_120hz();
    test_timing_and_interpolation();
    test_drag_to_dismiss_and_detents();
    test_edge_swipe_back_and_pinch_longpress();
    test_reduced_motion_and_threshold();
    benchmark_120hz_throughput();
    printf("[PASS] test_lp_gesture_spring: %d/6 suites passed\n", g_passed);
    return 0;
}
