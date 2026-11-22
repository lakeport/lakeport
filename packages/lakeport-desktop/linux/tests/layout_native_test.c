#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
/*
 * Lakeport Desktop (Linux C11) — standalone test harness for the GTK-free pure helpers
 * (lp_native_pure.c) and the cascade + layout engine (lpcss_native.c, layout_native.c).
 *
 * Builds real LPCS v1 stylesheets with a small in-test encoder (same binary layout lpcss_parse
 * reads, keyframes table included) and real canonical ViewMirror trees (complete typed element props).
 * Links PangoCairo for text measurement; never links or initialises GTK.
 *
 * These are unit/integration checks of layout math. They are NOT runtime visual conformance.
 */

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../lp2_wire_native.h"
#include "../lp_native_pure.h"
#include "../lpcss_native.h"
#include "layout_canonical_fixture.h"

/* ---- Minimal TAP-style harness --------------------------------------------------------------- */
static int g_pass = 0, g_fail = 0;

#define CHECK(cond, name) do { \
    if (cond) { g_pass++; printf("ok %d - %s\n", g_pass + g_fail, name); } \
    else { g_fail++; printf("not ok %d - %s  (%s:%d)\n", g_pass + g_fail, name, __FILE__, __LINE__); } \
} while (0)

#define CHECK_NEAR(a, b, eps, name) do { \
    double _a = (double)(a), _b = (double)(b); \
    if (fabs(_a - _b) <= (eps)) { g_pass++; printf("ok %d - %s\n", g_pass + g_fail, name); } \
    else { g_fail++; printf("not ok %d - %s  got %.4f want %.4f (%s:%d)\n", g_pass + g_fail, name, _a, _b, __FILE__, __LINE__); } \
} while (0)

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1e6;
}

/* ==============================================================================================
 * 1. Pure helper unit tests
 * ============================================================================================== */

static LpTextKey key_for(const char *text, float bucket) {
    LpTextKey k;
    memset(&k, 0, sizeof(k));
    k.text = text;
    k.font_family = "sans-serif";
    k.font_size = 16.0f;
    k.font_weight = 400;
    k.max_width_bucket = bucket;
    return k;
}

static void test_lru(void) {
    CHECK_NEAR(lp_text_width_bucket(100.1f), 100.0f, 1e-6, "bucket: round(100.1*4)/4 = 100");
    CHECK_NEAR(lp_text_width_bucket(100.2f), 100.25f, 1e-6, "bucket: round(100.2*4)/4 = 100.25");
    CHECK(isinf(lp_text_width_bucket(INFINITY)), "bucket: +inf stays unbounded");
    CHECK(isinf(lp_text_width_bucket(NAN)), "bucket: NaN -> unbounded");

    LpTextLru c;
    CHECK(lp_text_lru_init(&c, 0) && c.capacity == 2048u, "LRU default capacity is 2,048 slots");
    LpTextVal v = { 10, 20, 1, 0.5f }, out;
    LpTextKey k1 = key_for("alpha", INFINITY);
    CHECK(!lp_text_lru_get(&c, &k1, &out) && c.misses == 1, "LRU miss counted");
    lp_text_lru_put(&c, &k1, &v);
    CHECK(lp_text_lru_get(&c, &k1, &out) && c.hits == 1 && out.width == 10.0f && out.height == 20.0f,
          "LRU hit returns stored metrics");
    LpTextKey k2 = key_for("alpha", 100.0f);
    CHECK(!lp_text_lru_get(&c, &k2, &out), "LRU key includes max-width bucket");
    LpTextKey k3 = key_for("alpha", INFINITY);
    k3.font_weight = 700;
    CHECK(!lp_text_lru_get(&c, &k3, &out), "LRU key includes font weight");
    LpTextKey k4 = key_for("alpha", INFINITY);
    k4.letter_spacing = 1.0f;
    CHECK(!lp_text_lru_get(&c, &k4, &out), "LRU key includes letter spacing");
    LpTextKey k5 = key_for("alpha", INFINITY);
    k5.font_family = "serif";
    CHECK(!lp_text_lru_get(&c, &k5, &out), "LRU key includes font family");
    LpTextKey k6 = key_for("alpha", INFINITY);
    k6.font_size = 17.0f;
    CHECK(!lp_text_lru_get(&c, &k6, &out), "LRU key includes font size");

    /* Fill to capacity, touch k1, insert one more: least-recently-used (not k1) is evicted */
    char buf[64];
    for (int i = 0; i < 2047; i++) {
        snprintf(buf, sizeof(buf), "w%d", i);
        LpTextKey k = key_for(buf, INFINITY);
        lp_text_lru_put(&c, &k, &v);
    }
    CHECK(c.count == 2048u, "LRU holds exactly 2,048 entries at capacity");
    CHECK(lp_text_lru_get(&c, &k1, &out), "LRU k1 still resident before overflow");
    LpTextKey kx = key_for("overflow", INFINITY);
    lp_text_lru_put(&c, &kx, &v);
    LpTextKey w0 = key_for("w0", INFINITY);
    CHECK(c.count == 2048u && c.evictions == 1, "LRU bounded: one eviction on overflow");
    CHECK(!lp_text_lru_get(&c, &w0, &out), "LRU evicted the least-recently-used entry (w0)");
    CHECK(lp_text_lru_get(&c, &k1, &out), "LRU kept recently-touched entry (k1)");
    CHECK(lp_text_lru_get(&c, &kx, &out), "LRU contains newest entry");
    /* Heavy churn keeps the bound and hash chains consistent */
    for (int i = 0; i < 10000; i++) {
        snprintf(buf, sizeof(buf), "churn%d", i);
        LpTextKey k = key_for(buf, INFINITY);
        lp_text_lru_put(&c, &k, &v);
    }
    int found = 0;
    for (int i = 10000 - 2048; i < 10000; i++) {
        snprintf(buf, sizeof(buf), "churn%d", i);
        LpTextKey k = key_for(buf, INFINITY);
        if (lp_text_lru_get(&c, &k, &out)) found++;
    }
    CHECK(c.count == 2048u && found == 2048, "LRU after 10k churn: last 2,048 keys all resident");
    lp_text_lru_free(&c);
}

static void test_order(void) {
    int32_t ord[7] = { 2, 0, 1, 0, -1, 2, 0 };
    size_t perm[7];
    lp_stable_order_perm(ord, 7, perm);
    size_t want[7] = { 4, 1, 3, 6, 2, 0, 5 };
    bool ok = true;
    for (int i = 0; i < 7; i++) if (perm[i] != want[i]) ok = false;
    CHECK(ok, "order: stable sort by order value, DOM order for ties");
    int32_t many[100];
    size_t pm[100];
    for (int i = 0; i < 100; i++) many[i] = (i % 3 == 0) ? 1 : 0;
    lp_stable_order_perm(many, 100, pm);
    bool stable = true;
    for (int i = 1; i < 100; i++) {
        if (many[pm[i - 1]] == many[pm[i]] && pm[i - 1] > pm[i]) stable = false;
        if (many[pm[i - 1]] > many[pm[i]]) stable = false;
    }
    CHECK(stable, "order: merge-sort stability over 100 items");
}

static void test_sticky_pure(void) {
    CHECK_NEAR(lp_sticky_clamp_start(100, 0, 0, 600, 40), 100, 1e-6, "sticky: scroll 0 -> in-flow");
    CHECK_NEAR(lp_sticky_clamp_start(100, 50, 0, 600, 40), 100, 1e-6, "sticky: not yet reached -> in-flow");
    CHECK_NEAR(lp_sticky_clamp_start(100, 250, 10, 600, 40), 260, 1e-6, "sticky: sticks at scroll + top");
    CHECK_NEAR(lp_sticky_clamp_start(100, 900, 0, 600, 40), 560, 1e-6, "sticky: clamped to parent content bottom - h");
    CHECK_NEAR(lp_sticky_clamp_end(500, 0, 300, 0, 0, 40), 260, 1e-6, "sticky bottom: pinned to viewport bottom");
    CHECK_NEAR(lp_sticky_clamp_end(100, 0, 300, 0, 0, 40), 100, 1e-6, "sticky bottom: in view -> in-flow");
}

static void test_grid_pure(void) {
    CHECK(lp_grid_auto_repeat_count(1000, 0, 0, 0, 200, 1, 512) == 5, "auto-repeat: floor((1000+0)/(200+0)) = 5");
    CHECK(lp_grid_auto_repeat_count(1000, 10, 0, 0, 200, 1, 512) == 4, "auto-repeat: floor((1000+10)/(200+10)) = 4");
    CHECK(lp_grid_auto_repeat_count(150, 10, 0, 0, 200, 1, 512) == 1, "auto-repeat: never below 1");
    CHECK(lp_grid_auto_repeat_count(NAN, 10, 0, 0, 200, 1, 512) == 1, "auto-repeat: indefinite -> 1");
    CHECK(lp_grid_auto_repeat_count(1000, 0, 0, 0, 200, 1, 3) == 3, "auto-repeat: capped");
    CHECK(lp_grid_auto_repeat_count(630, 10, 0, 0, 200, 1, 512) == 3, "auto-repeat: exact fit (630+10)/(210) = 3");
    bool occ[5] = { true, true, false, false, false };
    bool ina[5] = { true, true, true, true, true };
    int map[5];
    size_t nc = lp_grid_autofit_compact(occ, ina, 5, map);
    CHECK(nc == 2 && map[0] == 0 && map[1] == 1 && map[2] == -1 && map[4] == -1, "auto-fit: empty tracks collapse");
    bool none[3] = { false, false, false }, all[3] = { true, true, true };
    int m3[3];
    CHECK(lp_grid_autofit_compact(none, all, 3, m3) == 1 && m3[0] == 0, "auto-fit: keeps one track when all empty");
    bool fx[3] = { false, false, false };
    CHECK(lp_grid_autofit_compact(none, fx, 3, m3) == 3, "auto-fit: explicit (non-repeat) tracks never collapse");
}

static void test_align_content_pure(void) {
    float s, b, st;
    lp_align_content_distribute(LP_AC_CENTER, 100, 2, &s, &b, &st);
    CHECK(s == 50 && b == 0 && st == 0, "align-content center");
    lp_align_content_distribute(LP_AC_END, 100, 2, &s, &b, &st);
    CHECK(s == 100 && b == 0, "align-content end");
    lp_align_content_distribute(LP_AC_SPACE_BETWEEN, 100, 3, &s, &b, &st);
    CHECK(s == 0 && b == 50, "align-content space-between");
    lp_align_content_distribute(LP_AC_SPACE_AROUND, 100, 2, &s, &b, &st);
    CHECK(s == 25 && b == 50, "align-content space-around");
    lp_align_content_distribute(LP_AC_SPACE_EVENLY, 90, 2, &s, &b, &st);
    CHECK(s == 30 && b == 30, "align-content space-evenly");
    lp_align_content_distribute(LP_AC_STRETCH, 100, 4, &s, &b, &st);
    CHECK(s == 0 && b == 0 && st == 25, "align-content stretch");
    lp_align_content_distribute(LP_AC_SPACE_BETWEEN, -20, 2, &s, &b, &st);
    CHECK(s == 0 && b == 0, "align-content space-between overflow falls back to start");
    lp_align_content_distribute(LP_AC_SPACE_AROUND, -20, 2, &s, &b, &st);
    CHECK(s == -10, "align-content space-around overflow falls back to center");
}

static void test_cull_pure(void) {
    LpCullRect r = lp_cull_rect(0, 1000, 400, 600);
    CHECK(r.y0 == 400 && r.y1 == 2200 && r.x0 == -400 && r.x1 == 800, "cull rect = visible +/- one viewport");
    CHECK(lp_cull_intersects(&r, 0, 2190, 100, 30), "cull: row overlapping overscan is painted");
    CHECK(!lp_cull_intersects(&r, 0, 2300, 100, 30), "cull: row below overscan skipped");
    CHECK(!lp_cull_intersects(&r, 0, 300, 100, 30), "cull: row above overscan skipped");
}

static void test_gradient_pure(void) {
    bool has[3] = { false, false, false };
    float fr[3] = { 0, 0, 0 }, out[3];
    lp_gradient_fixup(has, fr, 3, out);
    CHECK(out[0] == 0.0f && out[1] == 0.5f && out[2] == 1.0f, "gradient: unpositioned stops evenly distributed");
    bool h5[5] = { false, true, false, true, false };
    float f5[5] = { 0, 0.4f, 0, 0.2f, 0 }, o5[5];
    lp_gradient_fixup(h5, f5, 5, o5);
    CHECK_NEAR(o5[1], 0.4, 1e-6, "gradient: positioned stop kept");
    CHECK_NEAR(o5[3], 0.4, 1e-6, "gradient: out-of-order stop clamped monotone");
    CHECK_NEAR(o5[2], 0.4, 1e-6, "gradient: stop between equal neighbours");
    CHECK_NEAR(o5[4], 1.0, 1e-6, "gradient: last unpositioned -> 100%");
    bool h2[2] = { true, true };
    float f2[2] = { -0.25f, 1.25f }, o2[2] = { 0, 0 };
    lp_gradient_fixup(h2, f2, 2, o2);
    float t0, t1;
    lp_gradient_normalize(o2, 2, &t0, &t1);
    CHECK(t0 == -0.25f && t1 == 1.25f && o2[0] == 0.0f && o2[1] == 1.0f, "gradient: out-of-range stops extend line");
}

static void test_timing_pure(void) {
    LpTimingFn lin = lp_timing_linear(), ease = lp_timing_ease();
    CHECK_NEAR(lp_timing_eval(&lin, 0.3f), 0.3, 1e-6, "timing: linear");
    CHECK_NEAR(lp_timing_eval(&ease, 0.5f), 0.8024, 2e-3, "timing: ease(0.5) ~= 0.8024");
    CHECK_NEAR(lp_timing_eval(&ease, 0.0f), 0.0, 1e-6, "timing: ease(0) = 0");
    CHECK_NEAR(lp_timing_eval(&ease, 1.0f), 1.0, 1e-6, "timing: ease(1) = 1");
    LpTimingFn st = lin;
    st.kind = LP_TF_STEPS; st.steps = 4; st.step_pos = 0;
    CHECK_NEAR(lp_timing_eval(&st, 0.3f), 0.25, 1e-6, "timing: steps(4, end)");
    st.step_pos = 1;
    CHECK_NEAR(lp_timing_eval(&st, 0.3f), 0.5, 1e-6, "timing: steps(4, start)");

    LpAnimTiming t = { 1000, 500, 1, LP_ANIM_DIR_NORMAL, LP_ANIM_FILL_NONE };
    float p;
    LpAnimPhase ph;
    CHECK(!lp_anim_progress(&t, 100, &p, &ph) && ph == LP_ANIM_PHASE_BEFORE, "anim: delay without backwards -> no effect");
    t.fill = LP_ANIM_FILL_BOTH;
    CHECK(lp_anim_progress(&t, 100, &p, &ph) && p == 0.0f, "anim: backwards/both applies 0% during delay");
    CHECK(lp_anim_progress(&t, 1000, &p, &ph) && ph == LP_ANIM_PHASE_ACTIVE && fabsf(p - 0.5f) < 1e-6f, "anim: active progress");
    CHECK(lp_anim_progress(&t, 5000, &p, &ph) && ph == LP_ANIM_PHASE_AFTER && p == 1.0f, "anim: forwards/both holds 100%");
    t.fill = LP_ANIM_FILL_NONE;
    CHECK(!lp_anim_progress(&t, 5000, &p, &ph), "anim: after-phase without forwards -> no effect");
    LpAnimTiming alt = { 1000, 0, 2, LP_ANIM_DIR_ALTERNATE, LP_ANIM_FILL_FORWARDS };
    CHECK(lp_anim_progress(&alt, 1250, &p, &ph) && fabsf(p - 0.75f) < 1e-5f, "anim: alternate reverses odd iterations");
    CHECK(lp_anim_final_progress(&alt) == 0.0f, "anim: 2x alternate ends at 0%");
    LpAnimTiming half = { 1000, 0, 1.5f, LP_ANIM_DIR_NORMAL, LP_ANIM_FILL_FORWARDS };
    CHECK_NEAR(lp_anim_final_progress(&half), 0.5, 1e-6, "anim: 1.5 iterations end at 50%");
    LpAnimTiming inf = { 1000, 0, INFINITY, LP_ANIM_DIR_NORMAL, LP_ANIM_FILL_NONE };
    CHECK(lp_anim_progress(&inf, 123456, &p, &ph) && ph == LP_ANIM_PHASE_ACTIVE, "anim: infinite stays active");

    float offs[3] = { 0.0f, 0.5f, 1.0f };
    size_t lo, hi;
    float lt;
    CHECK(lp_keyframe_locate(offs, 3, 0.75f, &lo, &hi, &lt) && lo == 1 && hi == 2 && fabsf(lt - 0.5f) < 1e-6f,
          "keyframes: segment locate");
    uint32_t c = lp_color_lerp(0x00000000u, 0xFFFF0000u, 0.5f);
    CHECK(((c >> 24) & 0xFF) == 128 && ((c >> 16) & 0xFF) == 255 && (c & 0xFFFF) == 0,
          "color lerp is premultiplied (transparent -> red keeps red hue)");
}

static void test_svg_pure(void) {
    LpSvgPath p;
    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("M10 20 L30 40 H50 V60 Z", &p) && p.count == 5, "svg: absolute M/L/H/V/Z");
    CHECK(p.segs[2].kind == LP_SVG_LINE && p.segs[2].x == 50 && p.segs[2].y == 40, "svg: H keeps y");
    CHECK(p.segs[3].x == 50 && p.segs[3].y == 60, "svg: V keeps x");
    CHECK(p.segs[4].kind == LP_SVG_CLOSE && p.segs[4].x == 10 && p.segs[4].y == 20, "svg: Z returns to subpath start");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("m10,10 l5,5 h5 v-5 z m2 2 3 3", &p), "svg: relative commands parse");
    CHECK(p.count == 7 && p.segs[1].x == 15 && p.segs[1].y == 15 && p.segs[2].x == 20 && p.segs[3].y == 10,
          "svg: relative l/h/v resolved against current point");
    CHECK(p.segs[5].kind == LP_SVG_MOVE && p.segs[5].x == 12 && p.segs[5].y == 12, "svg: m after z is relative to subpath start");
    CHECK(p.segs[6].kind == LP_SVG_LINE && p.segs[6].x == 15 && p.segs[6].y == 15, "svg: implicit lineto after m");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("M0 0 Q 30 60 60 0", &p) && p.count == 2 && p.segs[1].kind == LP_SVG_CUBIC, "svg: Q -> cubic");
    CHECK_NEAR(p.segs[1].x1, 20, 1e-4, "svg: Q cp1.x = p0 + 2/3 (q - p0)");
    CHECK_NEAR(p.segs[1].y1, 40, 1e-4, "svg: Q cp1.y");
    CHECK_NEAR(p.segs[1].x2, 40, 1e-4, "svg: Q cp2.x = p + 2/3 (q - p)");
    CHECK_NEAR(p.segs[1].y2, 40, 1e-4, "svg: Q cp2.y");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("M1 1 q 2 2 4 0", &p) && p.segs[1].x == 5 && p.segs[1].y == 1, "svg: relative q end point");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("M0,0C1,2 3,4 5,6c1 1 2 2 3 3", &p) && p.count == 3, "svg: C / c");
    CHECK(p.segs[2].x1 == 6 && p.segs[2].x == 8 && p.segs[2].y == 9, "svg: relative c control + end points");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(lp_svg_parse_path("M.5.5L10-5", &p) && p.count == 2 && p.segs[0].x == 0.5f && p.segs[0].y == 0.5f &&
          p.segs[1].x == 10 && p.segs[1].y == -5, "svg: compact number syntax (.5.5, 10-5)");
    lp_svg_path_free(&p);

    lp_svg_path_init(&p);
    CHECK(!lp_svg_parse_path("M0 0 L10 10 X 5 5", &p) && p.count == 2, "svg: error keeps segments before error");
    lp_svg_path_free(&p);
    lp_svg_path_init(&p);
    CHECK(!lp_svg_parse_path("L10 10", &p) && p.count == 0, "svg: path must start with moveto");
    lp_svg_path_free(&p);

    float vb[4];
    CHECK(lp_svg_parse_viewbox("0 0 24 12", vb) && vb[2] == 24 && vb[3] == 12, "svg: viewBox parse");
    CHECK(lp_svg_parse_viewbox("-1,-2,10,20", vb) && vb[0] == -1 && vb[1] == -2, "svg: viewBox commas/negatives");
    CHECK(!lp_svg_parse_viewbox("0 0 0 10", vb), "svg: viewBox zero width rejected");
    float vb2[4] = { 0, 0, 24, 12 }, s, tx, ty;
    lp_svg_meet_transform(vb2, 0, 0, 48, 48, &s, &tx, &ty);
    CHECK(s == 2.0f && tx == 0.0f && ty == 12.0f, "svg: xMidYMid meet centres vertically");
    float vb3[4] = { 10, 10, 10, 10 };
    lp_svg_meet_transform(vb3, 5, 5, 20, 40, &s, &tx, &ty);
    CHECK(s == 2.0f && tx == 5.0f - 20.0f && ty == 5.0f + 10.0f - 20.0f, "svg: viewBox origin offset");
    float num = 0;
    CHECK(lp_svg_parse_number(" 2.5px ", &num) && num == 2.5f && !lp_svg_parse_number("abc", &num), "svg: attr number parse");
}

static void test_drag_pure(void) {
    LpDragTracker d;
    lp_drag_reset(&d);
    lp_drag_begin(&d, 91, 42, 100, 100, 90, 95);
    CHECK(d.candidate && !d.dragging && d.grab_dx == 10 && d.grab_dy == 5, "drag: begin records grab offset");
    CHECK(!lp_drag_update(&d, 102, 101, -1, 0) && !d.dragging, "drag: below 6px threshold is still a click");
    CHECK(lp_drag_update(&d, 120, 100, -1, 0) && d.dragging, "drag: past threshold starts drag (restyle)");
    CHECK(!lp_drag_update(&d, 125, 100, -1, 0), "drag: move without zone change -> no restyle");
    CHECK(lp_drag_update(&d, 300, 100, 90, 7) && d.over_zone_node == 90 && d.over_zone_id == 7, "drag: entering zone -> drag-over");
    uint32_t pay = 0, zone = 0;
    CHECK(lp_drag_end(&d, 90, 7, &pay, &zone) && pay == 42 && zone == 7, "drag: release over zone dispatches (payload, zone)");
    CHECK(!d.candidate && d.source_id == -1, "drag: tracker reset after release");
    lp_drag_begin(&d, 91, 42, 0, 0, 0, 0);
    lp_drag_update(&d, 50, 0, -1, 0);
    CHECK(!lp_drag_end(&d, -1, 0, &pay, &zone), "drag: release outside a zone dispatches nothing");
    lp_drag_begin(&d, 91, 42, 0, 0, 0, 0);
    CHECK(!lp_drag_end(&d, 90, 7, &pay, &zone), "drag: click without movement never dispatches");
}

/* ==============================================================================================
 * 2. In-test LPCS v1 encoder & ViewMirror builder
 * ============================================================================================== */

typedef struct {
    const char *strs[2048];
    uint32_t    nstr;
    LpByteBuf   rules;
    uint32_t    nrules;
    LpByteBuf   kfs;
    uint32_t    nkf;
} CssW;

static uint32_t sidx(CssW *w, const char *s) {
    for (uint32_t i = 0; i < w->nstr; i++) if (strcmp(w->strs[i], s) == 0) return i;
    w->strs[w->nstr] = strdup(s);
    return w->nstr++;
}

static void put_f32(LpByteBuf *b, float f) {
    uint32_t u;
    memcpy(&u, &f, 4);
    lp_buf_push_u32(b, u);
}

/* Encodes "prop: value; prop: value" declarations */
static void put_decls(CssW *w, LpByteBuf *b, const char *decls) {
    char *copy = strdup(decls);
    char *items[64];
    uint16_t n = 0;
    for (char *tok = strtok(copy, ";"); tok && n < 64; tok = strtok(NULL, ";")) {
        while (*tok == ' ') tok++;
        if (*tok) items[n++] = tok;
    }
    lp_buf_push_u16(b, n);
    for (uint16_t i = 0; i < n; i++) {
        char *colon = strchr(items[i], ':');
        *colon = '\0';
        char *prop = items[i], *val = colon + 1;
        while (*val == ' ') val++;
        size_t pl = strlen(prop);
        while (pl > 0 && prop[pl - 1] == ' ') prop[--pl] = '\0';
        lp_buf_push_u32(b, sidx(w, prop));
        lp_buf_push_u32(b, sidx(w, val));
        lp_buf_push_u8(b, 0);
    }
    free(copy);
}

/* Single-compound fixture takes an authored data attribute; wire namespace0 uses its short name. */
static void css_rule(CssW *w, const char *cls, const char *attr, const char *decls) {
    LpByteBuf *b = &w->rules;
    lp_buf_push_u16(b, 0);                 /* layer */
    lp_buf_push_u32(b, w->nrules);         /* source order */
    lp_buf_push_u32(b, cls ? 0x100u : 0x100u);
    lp_buf_push_u8(b, 0);                  /* media flags */
    put_f32(b, 0.0f);
    put_f32(b, 0.0f);
    lp_buf_push_u8(b, 1);                  /* chain_len */
    lp_buf_push_u8(b, 0);                  /* combinator */
    lp_buf_push_u8(b, 0xFF);               /* tag any */
    lp_buf_push_u8(b, 0);                  /* pseudo */
    lp_buf_push_u8(b, cls ? 1 : 0);
    if (cls) lp_buf_push_u32(b, sidx(w, cls));
    lp_buf_push_u8(b, attr ? 1 : 0);
    if (attr) {
        lp_buf_push_u32(b, sidx(w, strncmp(attr,"data-",5)==0 ? attr+5 : attr));
        lp_buf_push_u8(b, 0);
        lp_buf_push_u32(b, sidx(w, ""));
    }
    put_decls(w, b, decls);
    w->nrules++;
}

static void css_keyframes(CssW *w, const char *name, int n, const float *offs, const char *const *decls) {
    LpByteBuf *b = &w->kfs;
    lp_buf_push_u32(b, sidx(w, name));
    lp_buf_push_u16(b, (uint16_t)n);
    for (int i = 0; i < n; i++) {
        put_f32(b, offs[i]);
        put_decls(w, b, decls[i]);
    }
    w->nkf++;
}

static bool css_build(CssW *w, LpCssStylesheet *out) {
    LpByteBuf all;
    lp_buf_init(&all);
    lp_buf_push_u32(&all, LPCSS_MAGIC);
    lp_buf_push_u16(&all, 1);
    lp_buf_push_u16(&all, 0);
    lp_buf_push_u32(&all, w->nstr);
    lp_buf_push_u32(&all, w->nrules);
    lp_buf_push_u32(&all, w->nkf);
    lp_buf_push_u32(&all, 0);
    for (uint32_t i = 0; i < w->nstr; i++) {
        size_t l = strlen(w->strs[i]);
        lp_buf_push_u16(&all, (uint16_t)l);
        lp_buf_push_bytes(&all, (const uint8_t *)w->strs[i], l);
    }
    lp_buf_push_bytes(&all, w->rules.data, w->rules.len);
    lp_buf_push_bytes(&all, w->kfs.data, w->kfs.len);
    char err[128] = {0};
    bool ok = lpcss_parse(all.data, all.len, out, err, sizeof(err));
    if (!ok) fprintf(stderr, "lpcss_parse failed: %s\n", err);
    lp_buf_free(&all);
    return ok;
}

static void css_free(CssW *w) {
    for (uint32_t i = 0; i < w->nstr; i++) free((void *)w->strs[i]);
    lp_buf_free(&w->rules);
    lp_buf_free(&w->kfs);
}

static void m_node(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent, const char *value) {
    lc_add(m,kind,id,parent,value,NULL);
}

static void m_group(LpViewMirror *m, uint32_t id, int64_t parent) { m_node(m, LC_CONTAINER, id, parent, NULL); }
static void m_text(LpViewMirror *m, uint32_t id, int64_t parent, const char *t) { m_node(m, LC_TEXT, id, parent, t); }

/* Exercise the canonical typed property decoder rather than retired style attributes. */
static void m_element(LpViewMirror *m,uint32_t id,int64_t parent,LpDataTerm *content,const char *name) {
    uint8_t family=3;LpDataTerm canonical=*content;canonical.nat_le=&family;canonical.nat_len=1;
    LpElementValue *v=NULL;LpElementDecodeContext dc={0};
    LpDataTerm *term=ct(4,0,R(&canonical,s(name),node(LP_TERM_BOOL_TRUE),empty(),none(),none(),R(s(""),empty(),empty()),none(),none()));
    assert(lp_element_props_decode(&dc,term,&v));term->a->a=NULL;tf(term);
    LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=id,.element=v};assert(lp_mirror_apply_op(m,&op,NULL,0));lp_element_value_free(v);
    if(parent>=0){const LpMirrorNode *p=lp_mirror_get(m,(uint32_t)parent);LpReplyOp place={.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=(uint32_t)parent,.index=(uint32_t)p->child_count};assert(lp_mirror_apply_op(m,&place,NULL,0));}
}
static void m_svg(LpViewMirror *m,uint32_t id,int64_t parent,unsigned kind,unsigned attribute,const char *value) {
    LpDataTerm *attr=pair(nat(attribute),s(value));
    LpDataTerm *content=ct(3,4,R(nat(kind),seq(&attr,1)));
    m_element(m,id,parent,content,"");tf(content);
}


/* kv: complete presentation data attributes, without the data- prefix. */
static void m_style(LpViewMirror *m, uint32_t id, const char *classes, const char *const *kv,
                    uint8_t flags, uint32_t payload, uint32_t zone) {
    const LpMirrorNode *n=lp_mirror_get(m,id);assert(n);
    LcContentKind kind=n->kind==LP_NODE_GROUP?LC_CONTAINER:n->kind==LP_NODE_INPUT?LC_INPUT:n->kind==LP_NODE_BUTTON?LC_BUTTON:LC_TEXT;
    LpDataTerm *content=lc_content(kind,n->value);LpElementContentKind ck;
    if(lp_element_props_kind(n->element,&ck)&&ck==LP_CONTENT_SVG) {
      tf(content);const LpElementValue *c=lp_element_value_at(lp_element_value_at(n->element,0),1),*attrs=lp_element_value_at(c,1);
      size_t count=attrs->as.vector.count;LpDataTerm **items=calloc(count,sizeof(*items));
      for(size_t i=0;i<count;i++){const LpElementValue *at=lp_element_value_at(attrs,i);items[i]=pair(nat(lp_element_value_at(at,0)->as.tag),s((char *)lp_element_value_at(at,1)->as.span.ptr));}
      content=ct(3,4,R(nat(lp_element_value_at(c,0)->as.tag),seq(items,count)));free(items);
    }
    lc_install(m,id,content,classes,n->label,kv,flags,payload,zone,true);
}

static void m_box(LpViewMirror *m, uint32_t id, int64_t parent, const char *classes) {
    m_group(m, id, parent);
    m_style(m, id, classes, NULL, 0, 0, 0);
}

static LpLayoutNode *N(LpStyledDocument *d, int64_t id) {
    LpLayoutNode *n = lp_styled_doc_find_by_id(d, id);
    if (!n) fprintf(stderr, "node %lld missing\n", (long long)id);
    return n;
}

/* ==============================================================================================
 * 3. Cascade + layout integration tests
 * ============================================================================================== */

static void build_sheet(CssW *w) {
    memset(w, 0, sizeof(*w));
    lp_buf_init(&w->rules);
    lp_buf_init(&w->kfs);
    /* box-sizing */
    css_rule(w, "cb", NULL, "width: 100px; height: 50px; padding: 10px; border: 1px solid black");
    css_rule(w, "bb", NULL, "box-sizing: border-box; width: 100px; height: 50px; padding: 10px; border: 1px solid black");
    css_rule(w, "mw", NULL, "width: 10px; min-width: 100px; padding: 5px; height: 5px");
    css_rule(w, "bbmax", NULL, "box-sizing: border-box; width: 300px; max-width: 120px; padding: 10px; height: 5px");
    /* flex order */
    css_rule(w, "row", NULL, "display: flex");
    css_rule(w, "o2", NULL, "order: 2; width: 10px; height: 10px");
    css_rule(w, "o1", NULL, "order: 1; width: 10px; height: 10px");
    css_rule(w, "o0", NULL, "width: 10px; height: 10px");
    /* align-content */
    css_rule(w, "wrap", NULL, "display: flex; flex-wrap: wrap; width: 100px; height: 200px");
    css_rule(w, "ac-center", NULL, "align-content: center");
    css_rule(w, "ac-between", NULL, "align-content: space-between");
    css_rule(w, "ac-evenly", NULL, "align-content: space-evenly");
    css_rule(w, "ac-start", NULL, "align-content: flex-start");
    css_rule(w, "cell", NULL, "width: 100px; height: 50px");
    css_rule(w, "halfcell", NULL, "width: 50px; height: 50px");
    css_rule(w, "scell", NULL, "width: 50px");
    /* negative margins */
    css_rule(w, "h20", NULL, "height: 20px");
    css_rule(w, "nm", NULL, "height: 20px; margin-top: -10px");
    css_rule(w, "w50", NULL, "width: 50px; height: 10px");
    css_rule(w, "nml", NULL, "width: 50px; height: 10px; margin-left: -20px");
    /* visibility */
    css_rule(w, "vh", NULL, "visibility: hidden; height: 30px");
    css_rule(w, "vv", NULL, "visibility: visible; width: 50px; height: 20px");
    css_rule(w, "h10", NULL, "height: 10px");
    /* grid auto-fill / auto-fit */
    css_rule(w, "gfill", NULL, "display: grid; width: 1000px; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr))");
    css_rule(w, "gfit", NULL, "display: grid; width: 1000px; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr))");
    css_rule(w, "gfillgap", NULL, "display: grid; width: 1000px; column-gap: 10px; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr))");
    css_rule(w, "gfitgap", NULL, "display: grid; width: 1000px; column-gap: 10px; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr))");
    css_rule(w, "gi", NULL, "height: 10px");
    /* sticky */
    css_rule(w, "scroller", NULL, "height: 300px; overflow-y: auto");
    css_rule(w, "sp100", NULL, "height: 100px");
    css_rule(w, "section", NULL, "height: 1000px");
    css_rule(w, "stick", NULL, "position: sticky; top: 0; height: 40px");
    css_rule(w, "filler", NULL, "height: 960px");
    css_rule(w, "sp500", NULL, "height: 500px");
    /* svg */
    css_rule(w, "svgw", NULL, "width: 48px");
    css_rule(w, "svgh", NULL, "height: 30px");
    css_rule(w, "big", NULL, "height: 500px; width: 500px");
    css_rule(w, "padsvg", NULL, "padding: 4px");
    /* ellipsis */
    css_rule(w, "ell", NULL, "width: 100px; overflow: hidden; white-space: nowrap; text-overflow: ellipsis");
    css_rule(w, "noclip", NULL, "width: 100px; white-space: nowrap; text-overflow: ellipsis");
    /* drag & drop */
    css_rule(w, "zone", NULL, "width: 100px; height: 100px");
    css_rule(w, "card", NULL, "width: 50px; height: 20px");
    css_rule(w, NULL, "data-drag-over", "background-color: #00ff00");
    /* gradients */
    css_rule(w, "grad", NULL, "background-image: linear-gradient(90deg, red, blue 30%, green 20px, white)");
    css_rule(w, "rgrad", NULL, "background-image: radial-gradient(circle closest-side, red, blue)");
    /* animations */
    css_rule(w, "anim1", NULL, "animation: fade 1s linear forwards");
    css_rule(w, "anim2", NULL, "animation: fade 1s linear 500ms both");
    css_rule(w, "anim3", NULL, "animation: fade 1s linear 500ms");
    css_rule(w, "anim4", NULL, "animation: fade 1s linear 2 alternate forwards");
    css_rule(w, "anim5", NULL, "animation: spin 1000ms linear infinite");
    css_rule(w, "anim6", NULL, "animation-name: fade; animation-duration: 1s; animation-fill-mode: forwards; "
                             "animation-iteration-count: 1.5; animation-timing-function: linear");
    css_rule(w, "anim7", NULL, "animation: fade 1s forwards; animation-duration: 2s");
    css_rule(w, "opq", NULL, "opacity: 0.9");
    /* 1,000-row list */
    css_rule(w, "list", NULL, "height: 600px; overflow-y: auto");
    css_rule(w, "lrow", NULL, "height: 30px");

    const float fo[2] = { 0.0f, 1.0f };
    const char *const fd[2] = { "opacity: 0", "opacity: 0.5; background-color: #ff0000" };
    css_keyframes(w, "fade", 2, fo, fd);
    const char *const sd[2] = { "transform: rotate(0deg)", "transform: rotate(360deg)" };
    css_keyframes(w, "spin", 2, fo, sd);
}

static LpViewport vp_default(float w, float h) {
    LpViewport vp = lp_viewport_make( w, h, 1.0f, 1.0f, false );
    return vp;
}

static void test_layout_features(LpTextMeasurer *tm, const LpCssStylesheet *sheet) {
    LpViewMirror m;
    lp_mirror_init(&m);
    /* box-sizing */
    m_box(&m, 1, -1, "cb");
    m_box(&m, 2, -1, "bb");
    m_box(&m, 3, -1, "mw");
    m_box(&m, 4, -1, "bbmax");
    /* flex order */
    m_box(&m, 10, -1, "row");
    m_box(&m, 11, 10, "o2");
    m_box(&m, 12, 10, "o1");
    m_box(&m, 13, 10, "o0");
    m_box(&m, 14, 10, "o0");
    /* align-content */
    const char *acs[5] = { "wrap ac-center", "wrap ac-between", "wrap ac-evenly", "wrap", "wrap ac-start" };
    for (int i = 0; i < 5; i++) {
        uint32_t base = 20 + (uint32_t)i * 3;
        m_box(&m, base, -1, acs[i]);
        m_box(&m, base + 1, base, i == 4 ? "scell" : "cell");
        m_box(&m, base + 2, base, i == 4 ? "halfcell" : "cell");
    }
    /* negative margins */
    m_box(&m, 40, -1, "");
    m_box(&m, 41, 40, "h20");
    m_box(&m, 42, 40, "nm");
    m_box(&m, 43, -1, "row");
    m_box(&m, 44, 43, "w50");
    m_box(&m, 45, 43, "nml");
    /* visibility */
    m_box(&m, 50, -1, "vh");
    m_box(&m, 51, 50, "vv");
    m_box(&m, 52, -1, "h10");
    /* grid */
    const char *gs[4] = { "gfill", "gfit", "gfillgap", "gfitgap" };
    for (int i = 0; i < 4; i++) {
        uint32_t base = 60 + (uint32_t)i * 3;
        m_box(&m, base, -1, gs[i]);
        m_box(&m, base + 1, base, "gi");
        m_box(&m, base + 2, base, "gi");
    }
    /* sticky */
    m_box(&m, 80, -1, "scroller");
    m_box(&m, 81, 80, "sp100");
    m_box(&m, 82, 80, "section");
    m_box(&m, 83, 82, "stick");
    m_box(&m, 84, 82, "filler");
    m_box(&m, 85, 80, "sp500");
    /* Typed SVG geometry retains the same intrinsic-size assertions. */
    m_svg(&m,90,-1,0,0,"0 0 24 12");m_style(&m,90,"",NULL,0,0,0);
    m_svg(&m,91,-1,0,0,"0 0 24 12");m_style(&m,91,"svgw",NULL,0,0,0);
    m_svg(&m,92,91,1,1,"M0 0 L24 12");m_style(&m,92,"big",NULL,0,0,0);
    m_box(&m,93,-1,"row");
    m_svg(&m,94,93,0,0,"0 0 10 20");m_style(&m,94,"svgh",NULL,0,0,0);
    m_svg(&m,95,-1,0,0,"0 0 24 12");m_style(&m,95,"padsvg",NULL,0,0,0);
    /* ellipsis */
    m_box(&m, 100, -1, "ell");
    m_text(&m, 101, 100, "This is a very long line of text that will certainly not fit in 100px");
    m_box(&m, 102, -1, "noclip");
    m_text(&m, 103, 102, "This is a very long line of text that will certainly not fit in 100px");
    /* drag & drop */
    m_group(&m, 110, -1);
    m_style(&m, 110, "zone", NULL, LP_LPST_FLAG_DROP_TARGET, 0, 7);
    m_group(&m, 111, -1);
    m_style(&m, 111, "card", NULL, LP_LPST_FLAG_DRAGGABLE, 42, 0);
    /* gradients */
    m_box(&m, 120, -1, "grad h10");
    m_box(&m, 121, -1, "rgrad h10");

    LpDataTerm button_unit={.tag=LP_TERM_UNIT};
    LpDataTerm button_content={.tag=LP_TERM_CTOR,.nat_le=(uint8_t[]){1},.nat_len=1,
        .nat2_le=(uint8_t[]){1},.nat2_len=1,.a=&button_unit};
    m_element(&m,140,-1,&button_content,"Accessible name, not painted content");
    m_style(&m,140,"row",NULL,0,0,0);
    m_svg(&m,141,140,0,0,"0 0 24 12");
    m_text(&m,142,140,"Visible child");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_styled_doc_build_and_layout(&doc, &m, sheet, tm, vp_default(1280, 4000), &inter);

    /* box-sizing (initial content-box) */
    CHECK_NEAR(N(&doc, 1)->width, 122, 0.5, "box-sizing content-box: width 100 + 2*10 + 2*1 = 122");
    CHECK_NEAR(N(&doc, 1)->height, 72, 0.5, "box-sizing content-box: height 50 + 22 = 72");
    CHECK_NEAR(N(&doc, 2)->width, 100, 0.5, "box-sizing border-box: width 100");
    CHECK_NEAR(N(&doc, 2)->height, 50, 0.5, "box-sizing border-box: height 50");
    CHECK_NEAR(N(&doc, 3)->width, 110, 0.5, "content-box min-width 100 + padding 10");
    CHECK_NEAR(N(&doc, 4)->width, 120, 0.5, "border-box max-width 120 caps width");

    /* flex order: layout + paint order */
    CHECK_NEAR(N(&doc, 13)->x, 0, 0.01, "flex order: order 0 (1st DOM) first");
    CHECK_NEAR(N(&doc, 14)->x, 10, 0.01, "flex order: order 0 (2nd DOM) stable second");
    CHECK_NEAR(N(&doc, 12)->x, 20, 0.01, "flex order: order 1 third");
    CHECK_NEAR(N(&doc, 11)->x, 30, 0.01, "flex order: order 2 last");
    LpLayoutNode *row = N(&doc, 10);
    CHECK(row->host_child_count == 4 && row->host_children[0]->id == 13 && row->host_children[1]->id == 14 &&
          row->host_children[2]->id == 12 && row->host_children[3]->id == 11, "flex order: paint/hit order follows order");

    /* align-content */
    CHECK_NEAR(N(&doc, 21)->y, 50, 0.01, "align-content center: line 1 at 50");
    CHECK_NEAR(N(&doc, 22)->y, 100, 0.01, "align-content center: line 2 at 100");
    CHECK_NEAR(N(&doc, 24)->y, 0, 0.01, "align-content space-between: first at 0");
    CHECK_NEAR(N(&doc, 25)->y, 150, 0.01, "align-content space-between: last at 150");
    CHECK_NEAR(N(&doc, 27)->y, 100.0 / 3.0, 0.01, "align-content space-evenly: first at 33.3");
    CHECK_NEAR(N(&doc, 28)->y, 50 + 200.0 / 3.0, 0.01, "align-content space-evenly: second at 116.7");
    CHECK_NEAR(N(&doc, 31)->y, 100, 0.01, "align-content normal (stretch): lines share free space");
    CHECK_NEAR(N(&doc, 33)->height, 50, 0.01, "align-content flex-start: stretched item sized to line (50), not container");

    /* negative margins */
    CHECK_NEAR(N(&doc, 42)->y - N(&doc, 41)->y, 10, 0.01, "negative margin-top pulls block up by 10");
    CHECK_NEAR(N(&doc, 40)->height, 30, 0.01, "negative margin shrinks auto height (20 + 20 - 10)");
    CHECK_NEAR(N(&doc, 45)->x - N(&doc, 44)->x, 30, 0.01, "negative margin-left in flex row overlaps by 20");

    /* visibility: hidden */
    LpLayoutNode *vh = N(&doc, 50), *vv = N(&doc, 51), *after = N(&doc, 52);
    CHECK(!vh->style.visible && vv->style.visible, "visibility: hidden inherited, descendant visible re-shows");
    CHECK_NEAR(after->abs_y, vh->abs_y + vh->height, 0.01, "visibility: hidden keeps its layout space");
    LpLayoutNode *hit = lp_styled_doc_hit_test(&doc, vv->abs_x + 10, vv->abs_y + 10, false);
    CHECK(hit && hit->id == 51, "visibility: visible descendant of hidden box is hit-testable");
    hit = lp_styled_doc_hit_test(&doc, vh->abs_x + 600, vh->abs_y + 25, false);
    CHECK(hit == NULL, "visibility: hidden box itself is not hit-testable");

    /* grid repeat(auto-fill | auto-fit, minmax(200px, 1fr)) */
    CHECK(N(&doc, 60)->style.grid_cols.auto_mode == LP_GRID_AUTO_FILL, "grid: auto-fill parsed");
    CHECK(N(&doc, 63)->style.grid_cols.auto_mode == LP_GRID_AUTO_FIT, "grid: auto-fit parsed");
    CHECK_NEAR(N(&doc, 61)->width, 200, 0.01, "auto-fill: 5 tracks of 200, item 1 width 200");
    CHECK_NEAR(N(&doc, 62)->x - N(&doc, 60)->x, 200, 0.01, "auto-fill: empty tracks kept, item 2 at 200");
    CHECK_NEAR(N(&doc, 64)->width, 500, 0.01, "auto-fit: empty tracks collapse, 1fr items expand to 500");
    CHECK_NEAR(N(&doc, 65)->x - N(&doc, 63)->x, 500, 0.01, "auto-fit: item 2 at 500");
    CHECK_NEAR(N(&doc, 67)->width, 242.5, 0.01, "auto-fill + gap: 4 tracks (1000-30)/4 = 242.5");
    CHECK_NEAR(N(&doc, 68)->x - N(&doc, 66)->x, 252.5, 0.01, "auto-fill + gap: item 2 at 252.5");
    CHECK_NEAR(N(&doc, 70)->width, 495, 0.01, "auto-fit + gap: collapsed gutters, (1000-10)/2 = 495");
    CHECK_NEAR(N(&doc, 71)->x - N(&doc, 69)->x, 505, 0.01, "auto-fit + gap: item 2 at 505");

    /* position: sticky */
    LpLayoutNode *st = N(&doc, 83), *fil = N(&doc, 84);
    CHECK(st->style.position == LP_POS_STICKY, "sticky: position parsed as LP_POS_STICKY");
    float in_y = st->y, fil_y = fil->y, dx = 0, dy = 0;
    lp_styled_doc_set_scroll(&doc, 80, 0, 0);
    lp_styled_doc_sticky_offset(st, &dx, &dy);
    CHECK(dx == 0 && dy == 0, "sticky: scroll 0 -> in-flow (offset 0)");
    lp_styled_doc_set_scroll(&doc, 80, 0, 50);
    lp_styled_doc_sticky_offset(st, &dx, &dy);
    CHECK_NEAR(dy, 0, 0.01, "sticky: before threshold -> in-flow");
    lp_styled_doc_set_scroll(&doc, 80, 0, 250);
    lp_styled_doc_sticky_offset(st, &dx, &dy);
    CHECK_NEAR(dy, 150, 0.01, "sticky: scrollTop 250 -> painted at 250 (dy 150)");
    lp_styled_doc_set_scroll(&doc, 80, 0, 1200);
    lp_styled_doc_sticky_offset(st, &dx, &dy);
    CHECK_NEAR(dy, 960, 0.01, "sticky: clamped at parent content bottom (1100 - 40 - 100)");
    CHECK(st->y == in_y && fil->y == fil_y, "sticky: never changes own/sibling layout");
    float ox = 0, oy = 0;
    lp_styled_doc_set_scroll(&doc, 80, 0, 250);
    lp_styled_doc_viewport_origin(st, &ox, &oy);
    CHECK_NEAR(oy, N(&doc, 80)->abs_y, 0.01, "sticky: viewport origin pinned to scroller top");

    /* Typed SVG properties */
    LpLayoutNode *s1 = N(&doc, 90), *s2 = N(&doc, 91), *sh = N(&doc, 92), *s3 = N(&doc, 94), *s4 = N(&doc, 95);
    CHECK(s1->svg_container && s1->width == 24 && s1->height == 12, "svg: auto size = viewBox (24x12)");
    CHECK_NEAR(s2->height, 24, 0.01, "svg: width 48 -> height 24 via viewBox aspect ratio");
    CHECK(sh->svg_shape && !sh->laid_out && s2->host_child_count == 0, "svg: shape children take no part in box layout");
    CHECK_NEAR(s3->width, 15, 0.01, "svg: height 30 in flex row -> width 15 (aspect 10:20)");
    CHECK(s4->width == 32 && s4->height == 20, "svg: intrinsic size is content-box (+ padding)");
    CHECK(N(&doc,140)->display_text == NULL, "typed button: accessible label is not painted text");
    CHECK(N(&doc,141)->laid_out && N(&doc,141)->width == 24 && N(&doc,141)->height == 12,
          "typed button: SVG child receives intrinsic layout");
    CHECK(N(&doc,142)->laid_out && N(&doc,142)->height > 0,
          "typed button: text child participates in layout");

    /* text-overflow: ellipsis */
    LpLayoutNode *et = N(&doc, 101), *nt = N(&doc, 103);
    CHECK(et->style.text_overflow_ellipsis && et->width <= 100.01f, "ellipsis: text clipped to 100px line box");
    CHECK(!nt->style.text_overflow_ellipsis, "ellipsis: requires overflow != visible");
    {
        cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 8, 8);
        cairo_t *cr = cairo_create(surf);
        PangoLayout *pl = lp_measurer_pango_layout(tm);
        assert(lp_measurer_configure_pango(tm, pl, et->display_text, strlen(et->display_text), &et->style, 100.0f, 0, NULL, NULL,NULL)==LP_NATIVE_READY);
        PangoRectangle lg;
        pango_layout_get_extents(pl, NULL, &lg);
        const char *ptxt = pango_layout_get_text(pl);
        bool ell = pango_layout_is_ellipsized(pl);
        CHECK(ell && (float)lg.width / PANGO_SCALE <= 100.5f, "ellipsis: Pango renders '…' within 100px");
        CHECK(ptxt && strcmp(ptxt, et->display_text) == 0, "ellipsis: source text unchanged (ellipsis is paint-time)");
        g_object_unref(pl);
        cairo_destroy(cr);
        cairo_surface_destroy(surf);
    }

    /* drag & drop: [data-drag-over] styling, drop-zone hit test, Named payload */
    LpLayoutNode *zone = N(&doc, 110), *card = N(&doc, 111);
    CHECK(zone->drop_target && zone->drop_zone_id == 7 && card->draggable && card->drag_payload_id == 42,
          "dnd: LPST draggable / dropTarget plumbing");
    CHECK((zone->style.background_color >> 24) == 0, "dnd: zone unstyled when not hovered");
    LpLayoutNode *dzh = lp_styled_doc_hit_drop_zone(&doc, zone->abs_x + 50, zone->abs_y + 50);
    CHECK(dzh && dzh->id == 110, "dnd: drop-zone hit test");
    LpDragTracker d;
    float cvx, cvy;
    lp_styled_doc_viewport_origin(card, &cvx, &cvy);
    lp_drag_begin(&d, card->id, card->drag_payload_id, cvx + 25, cvy + 10, cvx, cvy);
    lp_drag_update(&d, zone->abs_x + 50, zone->abs_y + 50, dzh->id, dzh->drop_zone_id);
    LpInteractionState over = inter;
    over.dragging_id = card->id;
    over.drop_over_id = d.over_zone_node;
    LpStyledDocument doc2;
    lp_styled_doc_init(&doc2);
    lp_styled_doc_build_and_layout(&doc2, &m, sheet, tm, vp_default(1280, 4000), &over);
    CHECK(N(&doc2, 110)->style.background_color == 0xFF00FF00u, "dnd: [data-drag-over] styles the hovered zone");
    uint32_t pay = 0, zid = 0;
    CHECK(lp_drag_end(&d, dzh->id, dzh->drop_zone_id, &pay, &zid) && pay == 42 && zid == 7, "dnd: release dispatch (42, 7)");
    LpByteBuf nb;
    lp_buf_init(&nb);
    CHECK(lp_codec_encode_drag_drop(pay, zid, &nb) && nb.len > 0, "dnd: Named dragDropId=2 payload encodes");
    lp_buf_free(&nb);
    lp_styled_doc_free(&doc2);

    /* gradients */
    LpPreparedGradient *g=NULL;
    bool prepared=N(&doc,120)->style.has_gradient&&lp_gradient_prepare(N(&doc,120)->style.precise_gradient,200,100,&g)==LP_VALUE_OK;
    CHECK(prepared&&lp_gradient_prepared_stop_count(g)==4,"gradient: four authoritative precise stops");
    double positions[4]={0};LpColorValue colors[4];bool stop_ok=prepared;
    for(size_t i=0;i<4&&stop_ok;i++)stop_ok=lp_gradient_prepared_stop(g,i,&colors[i],&positions[i])==LP_VALUE_OK;
    CHECK(stop_ok&&positions[0]==0&&fabs(positions[1]-.3)<1e-6&&fabs(positions[2]-.3)<1e-6&&positions[3]==1,
          "gradient: resolved20px after30percent clamps monotonically");
    LpColorValue sampled={0};
    CHECK(prepared&&lp_gradient_sample(g,positions[2],&sampled)==LP_VALUE_OK&&sampled.space==LP_COLOR_SRGB&&fabs(sampled.c[0])<1e-6&&fabs(sampled.c[1]-128./255)<1e-6&&fabs(sampled.c[2])<1e-6,
          "gradient: coincident boundary samples later green stop using independent named-colour vector");
    lp_gradient_prepared_free(g);g=NULL;
    CHECK(lp_gradient_prepare(N(&doc,121)->style.precise_gradient,200,100,&g)==LP_VALUE_OK&&lp_gradient_prepared_stop_count(g)==2&&fabs(lp_gradient_parameter(g,100,50))<1e-6&&fabs(lp_gradient_parameter(g,150,50)-1)<1e-6,
          "gradient: radial circle closest-side actual parameter geometry");
    lp_gradient_prepared_free(g);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

static void test_animations(LpTextMeasurer *tm, const LpCssStylesheet *sheet) {
    LpViewMirror m;
    lp_mirror_init(&m);
    const char *cls[8] = { "anim1 h10", "anim2 h10", "anim3 h10", "anim4 h10", "anim5 h10", "anim6 h10", "anim7 h10",
                           "anim1 opq h10" };
    for (uint32_t i = 0; i < 8; i++) m_box(&m, 200 + i, -1, cls[i]);
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    LpViewport vp = vp_default(800, 600);
    lp_styled_doc_build_and_layout(&doc, &m, sheet, tm, vp, &inter);
    LpAnimSample s;

    const LpComputedStyle *a1 = &N(&doc, 200)->style;
    CHECK(a1->anim_name && strcmp(a1->anim_name, "fade") == 0 && a1->anim_duration_ms == 1000.0f &&
          a1->anim_fill == LP_ANIM_FILL_FORWARDS && a1->anim_timing.kind == LP_TF_LINEAR, "keyframes: shorthand parsed");
    CHECK(a1->anim_fill_applied && fabsf(a1->opacity - 0.5f) < 1e-3f && a1->background_color == 0xFFFF0000u,
          "keyframes: forwards applies 100% declarations at rest");
    CHECK(lpcss_animation_sample(sheet, a1, vp, 100, 10, 500.0, &s) && s.applies && s.has_opacity &&
          fabsf(s.opacity - 0.25f) < 1e-3f, "keyframes tick: opacity 0 -> 0.5 at t=0.5 is 0.25");
    CHECK(s.has_bg && ((s.bg >> 24) & 0xFF) >= 127 && ((s.bg >> 24) & 0xFF) <= 128 && ((s.bg >> 16) & 0xFF) == 255,
          "keyframes tick: background-color from implicit underlying (transparent) premultiplied");
    CHECK(lpcss_animation_sample(sheet, a1, vp, 100, 10, 5000.0, &s) && s.finished && fabsf(s.opacity - 0.5f) < 1e-3f,
          "keyframes tick: t >= duration holds forwards value");

    const LpComputedStyle *a2 = &N(&doc, 201)->style;
    CHECK(lpcss_animation_sample(sheet, a2, vp, 100, 10, 250.0, &s) && s.applies && s.has_opacity && s.opacity == 0.0f,
          "keyframes: both applies 0% during delay");
    const LpComputedStyle *a3 = &N(&doc, 202)->style;
    CHECK(fabsf(a3->opacity - 1.0f) < 1e-6f && !a3->anim_fill_applied, "keyframes: fill none leaves computed style at rest");
    CHECK(lpcss_animation_sample(sheet, a3, vp, 100, 10, 250.0, &s) && !s.applies && !s.has_opacity,
          "keyframes: no backwards fill -> no effect during delay");
    const LpComputedStyle *a4 = &N(&doc, 203)->style;
    CHECK(a4->anim_fill_applied && a4->opacity == 0.0f && (a4->background_color >> 24) == 0,
          "keyframes: 2x alternate forwards rests on 0% keyframe");
    const LpComputedStyle *a5 = &N(&doc, 204)->style;
    CHECK(lpcss_animation_sample(sheet, a5, vp, 100, 10, 250.0, &s) && s.has_transform && fabsf(s.deg - 90.0f) < 1e-3f &&
          !s.finished, "keyframes tick: rotate 0 -> 360deg linear at 250ms = 90deg (infinite)");
    CHECK(lpcss_animation_sample(sheet, a5, vp, 100, 10, 1250.0, &s) && fabsf(s.deg - 90.0f) < 1e-3f,
          "keyframes tick: infinite iteration wraps");
    const LpComputedStyle *a6 = &N(&doc, 205)->style;
    CHECK(a6->anim_iterations == 1.5f && fabsf(a6->opacity - 0.25f) < 1e-3f,
          "keyframes: longhands; 1.5 iterations forwards rests at interpolated 50%");
    const LpComputedStyle *a7 = &N(&doc, 206)->style;
    CHECK(a7->anim_duration_ms == 2000.0f && a7->anim_timing.kind == LP_TF_CUBIC,
          "keyframes: later longhand overrides shorthand; default timing ease");
    const LpComputedStyle *a8 = &N(&doc, 207)->style;
    CHECK(fabsf(a8->anim_under_opacity - 0.9f) < 0.01f && fabsf(a8->opacity - 0.5f) < 1e-3f,
          "keyframes: underlying value kept for implicit keyframes, animation origin overrides author");
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

static void test_thousand_rows(LpTextMeasurer *tm, const LpCssStylesheet *sheet) {
    LpViewMirror m;
    lp_mirror_init(&m);
    m_box(&m, 1, -1, "list");
    char buf[64];
    for (uint32_t i = 0; i < 1000; i++) {
        m_box(&m, 10 + i * 2, 1, "lrow");
        snprintf(buf, sizeof(buf), "Row %u — lorem ipsum", i);
        m_text(&m, 11 + i * 2, 10 + i * 2, buf);
    }
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_measurer_cache_reset(tm);
    double t0 = now_ms();
    lp_styled_doc_build_and_layout(&doc, &m, sheet, tm, vp_default(800, 700), &inter);
    double t1 = now_ms();
    LpTextCacheStats cold;
    lp_measurer_cache_stats(tm, &cold);
    lp_styled_doc_build_and_layout(&doc, &m, sheet, tm, vp_default(800, 700), &inter);
    double t2 = now_ms();
    LpTextCacheStats warm;
    lp_measurer_cache_stats(tm, &warm);
    printf("# 1000-row build+layout: cold %.2f ms (cache misses %llu), warm %.2f ms (+%llu hits, +%llu misses)\n",
           t1 - t0, (unsigned long long)cold.misses, t2 - t1,
           (unsigned long long)(warm.hits - cold.hits), (unsigned long long)(warm.misses - cold.misses));
    CHECK(warm.misses == cold.misses && warm.hits > cold.hits, "1000 rows: warm relayout served entirely by LRU");
    CHECK(warm.entries <= 2048u, "1000 rows: text cache stays bounded");

    LpLayoutNode *list = N(&doc, 1);
    CHECK(list->host_child_count == 1000, "1000 rows: all rows laid out");
    bool exact = true;
    float ys[1000];
    for (uint32_t i = 0; i < 1000; i++) {
        LpLayoutNode *r = N(&doc, 10 + i * 2);
        ys[i] = r->y;
        if (fabsf(r->y - (float)i * 30.0f) > 0.01f || fabsf(r->height - 30.0f) > 0.01f) exact = false;
    }
    CHECK(exact, "1000 rows: row i at y = 30*i, height 30");
    size_t idx[1000];
    double c0 = now_ms();
    size_t n0 = lp_styled_doc_cull_children(list, idx, 1000);
    double c1 = now_ms();
    CHECK(n0 == 41 && idx[0] == 0 && idx[40] == 40, "culling at scroll 0: rows 0..40 (visible 600px + 600px overscan)");
    lp_styled_doc_set_scroll(&doc, 1, 0, 15000);
    CHECK_NEAR(list->scroll_offset_y, 15000, 0.01, "culling: scroll offset applied");
    size_t n1 = lp_styled_doc_cull_children(list, idx, 1000);
    CHECK(n1 == 62 && idx[0] == 479 && idx[61] == 540, "culling at scroll 15000: rows 479..540 only");
    lp_styled_doc_set_scroll(&doc, 1, 0, 1e9f);
    CHECK_NEAR(list->scroll_offset_y, 30000 - 600, 0.01, "culling: scroll clamps to max (30000 - 600)");
    size_t n2 = lp_styled_doc_cull_children(list, idx, 1000);
    CHECK(n2 == 41 && idx[n2 - 1] == 999, "culling at bottom: last rows painted");
    bool unchanged = true;
    for (uint32_t i = 0; i < 1000; i++) if (N(&doc, 10 + i * 2)->y != ys[i]) unchanged = false;
    CHECK(unchanged, "culling: layout unaffected by scroll / culling");
    double c2 = now_ms();
    for (int k = 0; k < 1000; k++) {
        lp_styled_doc_set_scroll(&doc, 1, 0, (float)(k * 29));
        n2 = lp_styled_doc_cull_children(list, idx, 1000);
    }
    double c3 = now_ms();
    printf("# culling: single pass %.4f ms; 1000 scroll+cull steps %.3f ms (%.4f ms/frame)\n",
           c1 - c0, c3 - c2, (c3 - c2) / 1000.0);
    CHECK((c3 - c2) / 1000.0 < 1.0, "culling: < 1 ms per frame for 1000 rows (CPU-side, excludes painting)");

    /* Scroll containers at or below 64 children are never culled */
    LpViewMirror m2;
    lp_mirror_init(&m2);
    m_box(&m2, 1, -1, "list");
    for (uint32_t i = 0; i < 64; i++) m_box(&m2, 10 + i, 1, "lrow");
    LpStyledDocument d2;
    lp_styled_doc_init(&d2);
    lp_styled_doc_build_and_layout(&d2, &m2, sheet, tm, vp_default(800, 700), &inter);
    CHECK(lp_styled_doc_cull_children(N(&d2, 1), idx, 1000) == 64, "culling: threshold — 64 children all painted");
    lp_styled_doc_free(&d2);
    lp_mirror_free(&m2);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

static void test_measurer_cache(LpTextMeasurer *tm) {
    lp_measurer_cache_reset(tm);
    LpComputedStyle cs;
    lp_computed_style_init(&cs);
    LpTextMetrics a, b, c;
    lp_measurer_measure(tm, "Hello cache", &cs, INFINITY, 0, &a);
    lp_measurer_measure(tm, "Hello cache", &cs, INFINITY, 0, &b);
    LpTextCacheStats st;
    lp_measurer_cache_stats(tm, &st);
    CHECK(st.hits == 1 && st.misses == 1 && st.capacity == 2048u, "measurer: second identical measure is an LRU hit");
    CHECK(a.width == b.width && a.height == b.height && a.width > 0, "measurer: cached metrics identical");
    lp_measurer_measure(tm, "Hello cache Hello cache Hello cache", &cs, 60.0f, 0, &a);
    lp_measurer_measure(tm, "Hello cache Hello cache Hello cache", &cs, 60.1f, 0, &c);
    lp_measurer_cache_stats(tm, &st);
    CHECK(st.hits >= 2 && a.lines == c.lines && a.lines > 1, "measurer: 60.0 and 60.1 share the 0.25px bucket");
    lp_measurer_measure(tm, "Hello cache Hello cache Hello cache", &cs, 400.0f, 0, &c);
    CHECK(c.lines == 1, "measurer: different bucket re-measures (no stale wrap)");
    cs.white_space = LP_WS_NOWRAP;
    lp_measurer_measure(tm, "nowrap text", &cs, 30.0f, 0, &a);
    lp_measurer_measure(tm, "nowrap text", &cs, 90.0f, 0, &b);
    lp_measurer_cache_stats(tm, &st);
    CHECK(st.hits >= 3, "measurer: nowrap without ellipsis ignores max width (shared +inf bucket)");
    CHECK(b.width > a.width && a.width == 30.0f, "measurer: finite nowrap request never poisons intrinsic cache width");
    lp_measurer_measure(tm, "nowrap text", &cs, INFINITY, 0, &c);
    CHECK(c.width >= b.width, "measurer: intrinsic width preserved after clipped nowrap requests");
    lp_computed_style_free(&cs);
}

int main(void) {
    printf("# Lakeport Linux native layout tests\n");
    test_lru();
    CHECK_NEAR(lp_box_outer_size(100, 22, false), 122, 0, "pure content-box adds padding and border");
    CHECK_NEAR(lp_box_outer_size(10, 22, true), 22, 0, "pure border-box floors at padding and border");
    test_order();
    test_sticky_pure();
    test_grid_pure();
    test_align_content_pure();
    test_cull_pure();
    test_gradient_pure();
    test_timing_pure();
    test_svg_pure();
    test_drag_pure();

    CssW w;
    build_sheet(&w);
    LpCssStylesheet sheet;
    bool parsed = css_build(&w, &sheet);
    CHECK(parsed, "LPCS v1 encoder output parses (rules + keyframes table)");
    if (parsed) {
        CHECK(lpcss_find_keyframes(&sheet, "fade") && lpcss_find_keyframes(&sheet, "spin"), "LPCS v1 keyframes table decoded");
        LpTextMeasurer *tm = test_pango_create(1.0f, 1.0f);
        test_measurer_cache(tm);
        test_layout_features(tm, &sheet);
        test_animations(tm, &sheet);
        test_thousand_rows(tm, &sheet);
        lp_measurer_destroy(tm);
        lpcss_stylesheet_free(&sheet);
    }
    css_free(&w);

    printf("1..%d\n# pass %d, fail %d\n", g_pass + g_fail, g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
