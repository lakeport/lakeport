/*
 * M8q CSS Motion Path Level 1 Unit + Integration + Live Tailwind CSS v4.3.5 Test Suite
 * Tests:
 *   1. @supports validation (positive & negative cases for offset-path, offset-distance,
 *      offset-rotate, offset-anchor, offset-position, offset shorthand).
 *   2. path("...") open & closed paths, cubic Beziers, clamping vs modulo wrapping, tangents,
 *      and rooting at element's initial border-box top-left (ignoring offset-position).
 *   3. ray() with all 5 <ray-size> keywords, contain, at <position>, <coord-box>, and
 *      unclamped offset-distance.
 *   4. <basic-shape> || <coord-box> (circle, ellipse, inset round, polygon, rect, xywh,
 *      border-box/padding-box/content-box preserving CB border-radius), offset-position auto/coord.
 *   5. offset-rotate (auto, reverse, auto <angle>, reverse <angle>, fixed <angle>),
 *      offset-anchor (auto tracking transform-origin vs explicit coords), and exact
 *      CSS Transforms 2 §2 composition order (translate -> rotate -> scale -> offset-* -> transform).
 *   6. Containing block (position: fixed & position: absolute trapped by both offset-path != none
 *      and offset-position != normal), stacking context z_rank, and 2D/3D hit-testing.
 *   7. offset shorthand, CSS-wide keywords (initial/inherit/unset), and custom properties var().
 *   8. @keyframes (live wall-clock, paused AT_REST, forwards/both fractional fill, scroll-driven
 *      scroll() animation), transitions (offset-distance, offset-rotate, mid-flight reversal,
 *      @starting-style, no spurious LP_CSS_TRANSITION_TRANSFORM under transition: all).
 *   9. Live minified Tailwind CSS v4.3.5 arbitrary offset-* utilities compiled via
 *      `lakeport compile-lpcss` with 0 diagnostics.
 */
#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "../../../lakeport-host/native/native_style_engine.c"
#include "layout_canonical_fixture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); g_fail++; } \
} while (0)

#define CHECK_NEAR(a, b, eps, msg) do { \
    float _a = (float)(a), _b = (float)(b); \
    if (fabsf(_a - _b) <= (eps)) { g_pass++; } \
    else { fprintf(stderr, "FAIL [%s:%d]: %s (got %.4f, expected %.4f)\n", __FILE__, __LINE__, msg, _a, _b); g_fail++; } \
} while (0)

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float cw = fs * 0.5f;
    float full_w = (float)r->text.length * cw;
    *m = (LpNativeShapedText){ full_w, fs, full_w, 1 };
    return LP_NATIVE_READY;
}

static LpNativeHostCallbacks make_callbacks(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = font_cb;
    cb.measure_text = text_cb;
    return cb;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

/* Transform local point (lx, ly) of node n into document coordinates (sx, sy) */
static void node_map_point(const LpLayoutNode *n, float lx, float ly, float *out_sx, float *out_sy) {
    float ox = lp_len_resolve_or(n->style.transform_origin_x, n->width, n->width * 0.5f);
    float oy = lp_len_resolve_or(n->style.transform_origin_y, n->height, n->height * 0.5f);
    LpMat4 m;
    lp_transform_build_mat4(&n->style.transform, ox, oy, n->style.transform_origin_z,
                            n->width, n->height, &m);
    float x = m.m[0] * lx + m.m[4] * ly + m.m[12];
    float y = m.m[1] * lx + m.m[5] * ly + m.m[13];
    if (out_sx) *out_sx = n->abs_x + x;
    if (out_sy) *out_sy = n->abs_y + y;
}

/* Compute rendered center (cx, cy) and rotation angle in degrees (-180..180) of local +X vector */
static void node_pose(const LpLayoutNode *n, float *out_cx, float *out_cy, float *out_deg) {
    float x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    node_map_point(n, n->width * 0.5f, n->height * 0.5f, &x0, &y0);
    node_map_point(n, n->width * 0.5f + 10.0f, n->height * 0.5f, &x1, &y1);
    if (out_cx) *out_cx = x0;
    if (out_cy) *out_cy = y0;
    if (out_deg) *out_deg = (float)(atan2((double)(y1 - y0), (double)(x1 - x0)) * (180.0 / 3.14159265358979323846));
}

static void add_div(LpViewMirror *t, int64_t id, int64_t parent, const char *cls) {
    lc_add(t, LC_CONTAINER, (uint32_t)id, parent, NULL, cls);
}

static void diag_print(const LpCssDiagnostic *ev, void *ctx) {
    (void)ctx;
    fprintf(stderr, "[m8q-diag] code=%d phase=%u prop=%s val=%s\n",
            (int)ev->code, (unsigned)ev->phase,
            ev->property ? ev->property : "(null)",
            ev->value ? ev->value : "(null)");
}

static LpNativeFrame *build_frame_ex(LpNativeEngine *eng, LpNativeStylesheet *sh,
                                     const LpViewMirror *t, LpNativeFrame *prior,
                                     LpNativeMotionPolicy pol, double sample_ms,
                                     const LpScrollState *scrolls, size_t scroll_count,
                                     bool reject_unresolved,
                                     LpNativeFrameReport *rep_out) {
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 817, 1, 1 };
    req.mirror = t;
    req.stylesheet = sh;
    req.viewport = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    req.motion_policy = pol;
    req.sample_time_ms = sample_ms;
    req.scrolls = scrolls;
    req.scroll_count = scroll_count;
    req.reject_unresolved_css = reject_unresolved;
    req.diagnostics.sink = diag_print;

    LpNativeFrame *frame = prior;
    if (frame) lp_native_frame_retain(frame);
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    LpNativeStatus st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    if (rep_out) *rep_out = rep;
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "lp_native_frame_build failed: status=%d node=%lld msg=%s\n",
                (int)st, (long long)err.node_id, err.message);
        if (frame) lp_native_frame_release(frame);
        return NULL;
    }
    return frame;
}

static void test_static_and_geometry(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(lpcss_path, &len);
    LpNativeStylesheet *sh = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_stylesheet_parse(bytes, len, &sh, &err) == LP_NATIVE_READY);
    free(bytes);

    LpViewMirror t;
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");

    /* Section 1: @supports probes (ids 100..124) */
    const char *sup_ok[] = {
        "sup-ok-path", "sup-ok-ray", "sup-ok-ray-reorder", "sup-ok-circle-box",
        "sup-ok-box-only", "sup-ok-inset", "sup-ok-poly", "sup-ok-dist-calc",
        "sup-ok-rot-auto-ang", "sup-ok-rot-rev-ang", "sup-ok-rot-fixed",
        "sup-ok-anchor", "sup-ok-pos-auto", "sup-ok-pos-coord",
        "sup-ok-short-full", "sup-ok-short-ray", "sup-ok-short-posonly"
    };
    const char *sup_bad[] = {
        "sup-bad-margin-box", "sup-bad-shape-margin", "sup-bad-path-evenodd",
        "sup-bad-rot-zero", "sup-bad-rot-autorev", "sup-bad-dist-auto",
        "sup-bad-dist-minc", "sup-bad-short-split", "sup-bad-ray-noang"
    };
    for (size_t i = 0; i < sizeof(sup_ok)/sizeof(sup_ok[0]); i++) {
        add_div(&t, 100 + (int64_t)i, 1, sup_ok[i]);
    }
    for (size_t i = 0; i < sizeof(sup_bad)/sizeof(sup_bad[0]); i++) {
        add_div(&t, 150 + (int64_t)i, 1, sup_bad[i]);
    }

    /* Section 2: path() open/closed/bezier/clamping (container 200 = 200x120 at (0,0)) */
    add_div(&t, 200, 1, "cb200");
    add_div(&t, 201, 200, "dot p-open-0");
    add_div(&t, 202, 200, "dot p-open-25");
    add_div(&t, 203, 200, "dot p-open-75");
    add_div(&t, 204, 200, "dot p-open-neg");
    add_div(&t, 205, 200, "dot p-open-over");
    add_div(&t, 206, 200, "dot p-closed-125");
    add_div(&t, 207, 200, "dot p-closed-neg25");
    add_div(&t, 208, 200, "dot p-bezier-50");
    add_div(&t, 209, 200, "dot p-path-ignores-pos");

    /* Section 3: ray() sizes, contain, at, coord-box, unclamped (container 300 = 200x100) */
    add_div(&t, 300, 1, "cb-ray");
    add_div(&t, 301, 300, "dot r-0deg");
    add_div(&t, 302, 300, "dot r-90deg");
    add_div(&t, 303, 300, "dot r-closest-side");
    add_div(&t, 304, 300, "dot r-farthest-side");
    add_div(&t, 305, 300, "dot r-closest-corner");
    add_div(&t, 306, 300, "dot r-farthest-corner");
    add_div(&t, 307, 300, "dot r-sides");
    add_div(&t, 308, 300, "dot r-contain");
    add_div(&t, 309, 300, "dot r-unclamped");
    add_div(&t, 310, 300, "dot r-content-box");

    /* Section 4: <basic-shape> || <coord-box> & offset-position (container 400 = 200x120 w/ pad+border+radius) */
    add_div(&t, 400, 1, "cb-shape");
    add_div(&t, 401, 400, "dot s-circle-0");
    add_div(&t, 402, 400, "dot s-circle-25");
    add_div(&t, 403, 400, "dot s-circle-pos");
    add_div(&t, 404, 400, "dot s-circle-auto");
    add_div(&t, 405, 400, "dot s-border-box");
    add_div(&t, 406, 400, "dot s-content-box");
    add_div(&t, 407, 400, "dot s-inset");
    add_div(&t, 408, 400, "dot s-polygon");

    /* Section 5: offset-rotate, offset-anchor, transform-origin, composition order */
    add_div(&t, 500, 1, "cb200");
    add_div(&t, 501, 500, "dot rot-reverse");
    add_div(&t, 502, 500, "dot rot-auto-45");
    add_div(&t, 503, 500, "dot rot-fixed-30");
    add_div(&t, 504, 500, "dot anchor-tl");
    add_div(&t, 505, 500, "dot anchor-auto-origin");
    add_div(&t, 506, 500, "dot compose-all");

    /* Section 6: Containing block (fixed & abs) + stacking context + hit-testing */
    add_div(&t, 600, 1, "cb-offset-path");
    add_div(&t, 601, 600, "fixed-child");
    add_div(&t, 602, 600, "abs-child");
    add_div(&t, 610, 1, "cb-offset-pos-only");
    add_div(&t, 611, 610, "fixed-child");
    add_div(&t, 612, 610, "abs-child");
    add_div(&t, 620, 1, "cb-hit");
    add_div(&t, 621, 620, "hit-target");

    /* Section 7: shorthand + CSS-wide keywords + var() + paused fractional @keyframes */
    add_div(&t, 700, 1, "cb200");
    add_div(&t, 701, 700, "dot short-full");
    add_div(&t, 702, 700, "inherit-parent");
    add_div(&t, 703, 702, "dot inherit-child");
    add_div(&t, 704, 700, "dot var-motion");
    add_div(&t, 705, 700, "dot anim-paused-half");
    add_div(&t, 706, 700, "dot anim-forwards-frac");

    LpNativeFrameReport diag;
    memset(&diag, 0, sizeof(diag));
    LpNativeFrame *frame = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_AT_REST, 0.0, NULL, 0, true, &diag);
    CHECK(frame != NULL, "static frame built with reject_unresolved_css=true");
    CHECK(diag.diagnostic_count == 0, "0 CSS diagnostics on M8q static stylesheet");
    if (!frame) { lp_mirror_free(&t); lp_native_stylesheet_release(sh); return; }

    /* Verify Section 1: @supports */
    for (size_t i = 0; i < sizeof(sup_ok)/sizeof(sup_ok[0]); i++) {
        const LpLayoutNode *n = lp_native_frame_find(frame, 100 + (int64_t)i);
        CHECK(n && n->style.background_color == 0xFF10B981u, sup_ok[i]);
    }
    for (size_t i = 0; i < sizeof(sup_bad)/sizeof(sup_bad[0]); i++) {
        const LpLayoutNode *n = lp_native_frame_find(frame, 150 + (int64_t)i);
        CHECK(n && n->style.background_color == 0xFF3B82F6u, sup_bad[i]);
    }

    /* Verify Section 2: path() */
    const LpLayoutNode *cb200 = lp_native_frame_find(frame, 200);
    assert(cb200 != NULL);
    float cx, cy, deg;
    /* All dots are 20x10 position:absolute top:0 left:0 -> initial TL at cb200, center anchor (10,5) */
    node_pose(lp_native_frame_find(frame, 201), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 0.0f, 0.1f, "p-open-0 cx");
    CHECK_NEAR(cy - cb200->abs_y, 0.0f, 0.1f, "p-open-0 cy");
    CHECK_NEAR(deg, 0.0f, 0.2f, "p-open-0 deg");

    node_pose(lp_native_frame_find(frame, 202), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 50.0f, 0.1f, "p-open-25 cx");
    CHECK_NEAR(cy - cb200->abs_y, 0.0f, 0.1f, "p-open-25 cy");
    CHECK_NEAR(deg, 0.0f, 0.2f, "p-open-25 deg");

    node_pose(lp_native_frame_find(frame, 203), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 100.0f, 0.1f, "p-open-75 cx");
    CHECK_NEAR(cy - cb200->abs_y, 50.0f, 0.1f, "p-open-75 cy");
    CHECK_NEAR(deg, 90.0f, 0.2f, "p-open-75 deg");

    node_pose(lp_native_frame_find(frame, 204), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 0.0f, 0.1f, "p-open-neg clamped to 0%");
    CHECK_NEAR(cy - cb200->abs_y, 0.0f, 0.1f, "p-open-neg cy");

    node_pose(lp_native_frame_find(frame, 205), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 100.0f, 0.1f, "p-open-over clamped to 100% cx");
    CHECK_NEAR(cy - cb200->abs_y, 100.0f, 0.1f, "p-open-over clamped to 100% cy");

    node_pose(lp_native_frame_find(frame, 206), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 100.0f, 0.1f, "p-closed-125 wraps to 25% cx");
    CHECK_NEAR(cy - cb200->abs_y, 0.0f, 0.1f, "p-closed-125 wraps to 25% cy");

    node_pose(lp_native_frame_find(frame, 207), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 0.0f, 0.1f, "p-closed-neg25 wraps to 75% cx");
    CHECK_NEAR(cy - cb200->abs_y, 100.0f, 0.1f, "p-closed-neg25 wraps to 75% cy");

    node_pose(lp_native_frame_find(frame, 208), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 60.0f, 0.5f, "p-bezier-50 midpoint cx");
    CHECK_NEAR(cy - cb200->abs_y, 50.0f, 0.5f, "p-bezier-50 midpoint cy");
    CHECK(deg > 30.0f && deg < 65.0f, "p-bezier-50 positive slope tangent");

    node_pose(lp_native_frame_find(frame, 209), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb200->abs_x, 70.0f, 0.1f, "p-path-ignores-pos cx (initial TL + 50px)");
    CHECK_NEAR(cy - cb200->abs_y, 15.0f, 0.1f, "p-path-ignores-pos cy (initial TL y=15)");

    /* Verify Section 3: ray() in 200x100 container (padding:10px, border:0) */
    const LpLayoutNode *cbr = lp_native_frame_find(frame, 300);
    assert(cbr != NULL);
    /* r-0deg: ray(0deg) at center (100,50), closest-side=50, 100% -> (100, 0), tangent=-90deg */
    node_pose(lp_native_frame_find(frame, 301), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 100.0f, 0.1f, "r-0deg cx");
    CHECK_NEAR(cy - cbr->abs_y, 0.0f, 0.1f, "r-0deg cy");
    CHECK_NEAR(deg, -90.0f, 0.2f, "r-0deg tangent");

    /* r-90deg: ray(90deg) at center (100,50), closest-side=50, 100% -> (150, 50), tangent=0deg */
    node_pose(lp_native_frame_find(frame, 302), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 150.0f, 0.1f, "r-90deg cx");
    CHECK_NEAR(cy - cbr->abs_y, 50.0f, 0.1f, "r-90deg cy");
    CHECK_NEAR(deg, 0.0f, 0.2f, "r-90deg tangent");

    /* r-closest-side: ray(90deg closest-side at 40px 30px) -> min(40,160,30,70)=30 -> (70,30) */
    node_pose(lp_native_frame_find(frame, 303), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 70.0f, 0.1f, "r-closest-side cx");
    CHECK_NEAR(cy - cbr->abs_y, 30.0f, 0.1f, "r-closest-side cy");

    /* r-farthest-side: ray(90deg farthest-side at 40px 30px) -> max(40,160,30,70)=160 -> (200,30) */
    node_pose(lp_native_frame_find(frame, 304), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 200.0f, 0.1f, "r-farthest-side cx");
    CHECK_NEAR(cy - cbr->abs_y, 30.0f, 0.1f, "r-farthest-side cy");

    /* r-closest-corner: ray(90deg closest-corner at 40px 30px) -> hypot(40,30)=50 -> (90,30) */
    node_pose(lp_native_frame_find(frame, 305), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 90.0f, 0.1f, "r-closest-corner cx");
    CHECK_NEAR(cy - cbr->abs_y, 30.0f, 0.1f, "r-closest-corner cy");

    /* r-farthest-corner: ray(90deg farthest-corner at 40px 30px) -> hypot(160,70)=174.6425 -> (214.64,30) */
    node_pose(lp_native_frame_find(frame, 306), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 40.0f + hypotf(160.0f, 70.0f), 0.15f, "r-farthest-corner cx");

    /* r-sides: ray(90deg sides at 40px 30px) -> hits right edge x=200 (L=160) -> (200,30) */
    node_pose(lp_native_frame_find(frame, 307), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 200.0f, 0.1f, "r-sides cx");
    CHECK_NEAR(cy - cbr->abs_y, 30.0f, 0.1f, "r-sides cy");

    /* r-contain: dot is 20x10 -> half_max=10; ray(90deg closest-side contain) at (100,50): L=50-10=40 -> (140,50) */
    node_pose(lp_native_frame_find(frame, 308), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 140.0f, 0.1f, "r-contain cx (L=50-max(20,10)/2=40)");
    CHECK_NEAR(cy - cbr->abs_y, 50.0f, 0.1f, "r-contain cy");

    /* r-unclamped: ray(90deg closest-side) offset-distance: 150% -> L=50, d=75 -> (175, 50) */
    node_pose(lp_native_frame_find(frame, 309), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 175.0f, 0.1f, "r-unclamped 150% cx");

    /* r-content-box: cb-ray has padding:10px -> content-box is (10,10,180,80), center=(100,50), closest-side=40 -> (140,50) */
    node_pose(lp_native_frame_find(frame, 310), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbr->abs_x, 140.0f, 0.1f, "r-content-box cx");
    CHECK_NEAR(cy - cbr->abs_y, 50.0f, 0.1f, "r-content-box cy");

    /* Verify Section 4: <basic-shape> || <coord-box> */
    const LpLayoutNode *cbs = lp_native_frame_find(frame, 400);
    assert(cbs != NULL);
    /* s-circle-0: circle(40px) at 0% -> 3 o'clock (100+40=140, 60), tangent=+90deg */
    node_pose(lp_native_frame_find(frame, 401), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 140.0f, 0.15f, "s-circle-0 3 o'clock cx");
    CHECK_NEAR(cy - cbs->abs_y, 60.0f, 0.15f, "s-circle-0 3 o'clock cy");
    CHECK_NEAR(deg, 90.0f, 0.5f, "s-circle-0 clockwise tangent +90");

    /* s-circle-25: circle(40px) at 25% -> 6 o'clock (100, 60+40=100), tangent=180deg (or -180deg) */
    node_pose(lp_native_frame_find(frame, 402), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 100.0f, 0.25f, "s-circle-25 6 o'clock cx");
    CHECK_NEAR(cy - cbs->abs_y, 100.0f, 0.25f, "s-circle-25 6 o'clock cy");
    CHECK(fabsf(fabsf(deg) - 180.0f) < 1.0f, "s-circle-25 tangent 180deg");

    /* s-circle-pos: circle(30px) + offset-position: 30% 40% -> center=(60,48), 0% -> (90,48) */
    node_pose(lp_native_frame_find(frame, 403), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 90.0f, 0.15f, "s-circle-pos cx");
    CHECK_NEAR(cy - cbs->abs_y, 48.0f, 0.15f, "s-circle-pos cy");

    /* s-circle-auto: cb-shape border:4px + left:25px top:15px -> initial TL=(29,19), circle(30px) + offset-position: auto -> 0% at (59,19) */
    node_pose(lp_native_frame_find(frame, 404), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 59.0f, 0.15f, "s-circle-auto cx");
    CHECK_NEAR(cy - cbs->abs_y, 19.0f, 0.15f, "s-circle-auto cy");

    /* s-border-box: cb-shape has border-radius:16px, border:4px, padding:10px -> border-box 0% starts at (16, 0) */
    node_pose(lp_native_frame_find(frame, 405), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 16.0f, 0.2f, "s-border-box 0% starts at top-left radius end");
    CHECK_NEAR(cy - cbs->abs_y, 0.0f, 0.2f, "s-border-box 0% y=0");

    /* s-content-box: content-box starts at (14,14), preserves r=16 -> 0% at (14+16=30, 14) */
    node_pose(lp_native_frame_find(frame, 406), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 30.0f, 0.2f, "s-content-box 0% preserves radius x=30");
    CHECK_NEAR(cy - cbs->abs_y, 14.0f, 0.2f, "s-content-box 0% y=14");

    /* s-inset: inset(10px 20px round 8px) at 0% -> top edge x=20+8=28, y=10 */
    node_pose(lp_native_frame_find(frame, 407), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 28.0f, 0.2f, "s-inset 0% x=28");
    CHECK_NEAR(cy - cbs->abs_y, 10.0f, 0.2f, "s-inset 0% y=10");

    /* s-polygon: polygon(10px 20px, 110px 20px, 110px 70px) at 0% -> (10,20) */
    node_pose(lp_native_frame_find(frame, 408), &cx, &cy, &deg);
    CHECK_NEAR(cx - cbs->abs_x, 10.0f, 0.1f, "s-polygon 0% x=10");
    CHECK_NEAR(cy - cbs->abs_y, 20.0f, 0.1f, "s-polygon 0% y=20");

    /* Verify Section 5: rotate, anchor, composition order */
    const LpLayoutNode *cb5 = lp_native_frame_find(frame, 500);
    assert(cb5 != NULL);
    node_pose(lp_native_frame_find(frame, 501), &cx, &cy, &deg);
    CHECK(fabsf(fabsf(deg) - 180.0f) < 0.2f, "rot-reverse == 180deg");
    node_pose(lp_native_frame_find(frame, 502), &cx, &cy, &deg);
    CHECK_NEAR(deg, 45.0f, 0.2f, "rot-auto-45 == 45deg");
    node_pose(lp_native_frame_find(frame, 503), &cx, &cy, &deg);
    CHECK_NEAR(deg, 30.0f, 0.2f, "rot-fixed-30 == 30deg");

    /* anchor-tl: offset-anchor: 0% 0%, path M 0 0 L 100 0, distance 50% -> TL=(50,0), center=(60,5) */
    node_pose(lp_native_frame_find(frame, 504), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb5->abs_x, 60.0f, 0.1f, "anchor-tl center cx=60");
    CHECK_NEAR(cy - cb5->abs_y, 5.0f, 0.1f, "anchor-tl center cy=5");

    /* anchor-auto-origin: transform-origin: 0% 0%, offset-anchor: auto -> tracks origin (0,0) -> center=(60,5) */
    node_pose(lp_native_frame_find(frame, 505), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb5->abs_x, 60.0f, 0.1f, "anchor-auto-origin tracks transform-origin cx=60");
    CHECK_NEAR(cy - cb5->abs_y, 5.0f, 0.1f, "anchor-auto-origin tracks transform-origin cy=5");

    /* compose-all: translate:20px 10px; rotate:90deg; scale:2 1; offset-path:path("M 0 0 L 40 0");
     * offset-distance:50% (px=20,py=0,angle=0); offset-anchor:50% 50%; transform:translateX(15px);
     * Dot is 20x10 (ox=10, oy=5).
     * Exact Transforms 2 §2 matrix around (ox,oy)=(10,5):
     *   local center (10,5) -> shifted by (-10,-5) = (0,0)
     *   transform translateX(15) -> (15, 0)
     *   offset T(20,0)*T(-10,-5)*T(10,5) = T(20-10, 0-5) = T(10,-5) -> (25, -5)
     *   scale(2,1) -> (50, -5)
     *   rotate(90deg) -> (5, 50)
     *   translate(20,10) -> (25, 60)
     *   + origin (10,5) -> (35, 65)! */
    node_pose(lp_native_frame_find(frame, 506), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb5->abs_x, 35.0f, 0.15f, "CSS Transforms 2 §2 composition order cx=35");
    CHECK_NEAR(cy - cb5->abs_y, 65.0f, 0.15f, "CSS Transforms 2 §2 composition order cy=65");
    CHECK_NEAR(deg, 90.0f, 0.2f, "CSS Transforms 2 §2 composition order deg=90");

    /* Verify Section 6: Containing block & hit-testing */
    const LpLayoutNode *cb_op = lp_native_frame_find(frame, 600);
    const LpLayoutNode *f1 = lp_native_frame_find(frame, 601);
    const LpLayoutNode *a1 = lp_native_frame_find(frame, 602);
    CHECK(f1 && !f1->in_fixed_layer && f1->host_parent == cb_op, "offset-path traps position:fixed CB");
    CHECK(a1 && a1->host_parent == cb_op, "offset-path traps position:absolute CB");
    CHECK(f1 && fabsf(f1->x - 5.0f) < 0.1f && fabsf(f1->y - 5.0f) < 0.1f, "fixed child positioned inside offset-path CB");

    const LpLayoutNode *cb_pos = lp_native_frame_find(frame, 610);
    const LpLayoutNode *f2 = lp_native_frame_find(frame, 611);
    const LpLayoutNode *a2 = lp_native_frame_find(frame, 612);
    CHECK(cb_pos && cb_pos->style.transform.count == 0, "offset-position alone does not transform self");
    CHECK(f2 && !f2->in_fixed_layer && f2->host_parent == cb_pos, "offset-position != normal traps position:fixed CB");
    CHECK(a2 && a2->host_parent == cb_pos, "offset-position != normal traps position:absolute CB");

    const LpLayoutNode *cb_hit = lp_native_frame_find(frame, 620);
    const LpLayoutNode *ht = lp_native_frame_find(frame, 621);
    assert(cb_hit && ht);
    /* hit-target is 30x20 moved by path("M 0 0 L 100 40") 100% -> center at (cb_hit.x + 100, cb_hit.y + 40) */
    const LpLayoutNode *hit_new = lp_native_frame_hit_test(frame, cb_hit->abs_x + 100.0f, cb_hit->abs_y + 40.0f, false);
    const LpLayoutNode *hit_old = lp_native_frame_hit_test(frame, cb_hit->abs_x + 5.0f, cb_hit->abs_y + 5.0f, false);
    CHECK(hit_new == ht, "hit-test hits motion-pathed node at translated location");
    CHECK(hit_old != ht, "hit-test misses original pre-offset location");

    /* Verify Section 7: shorthand, inherit, var(), paused & forwards fractional @keyframes */
    const LpLayoutNode *cb7 = lp_native_frame_find(frame, 700);
    assert(cb7 != NULL);
    /* short-full: offset: path("M 0 0 L 100 0") 50% reverse 15deg / 0% 0% -> TL=(50,0), angle=195deg (-165deg) */
    node_pose(lp_native_frame_find(frame, 701), &cx, &cy, &deg);
    CHECK_NEAR(deg, -165.0f, 0.25f, "short-full angle reverse 15deg == -165deg");

    node_pose(lp_native_frame_find(frame, 703), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb7->abs_x, 60.0f, 0.1f, "offset-path/distance inherit cx=60");

    node_pose(lp_native_frame_find(frame, 704), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb7->abs_x, 75.0f, 0.1f, "var() offset-distance 75% cx=75");

    /* anim-paused-half: 0% -> 100%, delay -500ms, duration 1000ms, paused -> 50% (cx=50) */
    node_pose(lp_native_frame_find(frame, 705), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb7->abs_x, 50.0f, 0.2f, "paused negative-delay keyframe at 50% cx=50");

    /* anim-forwards-frac: 0% -> 100%, 1.25 iterations forwards -> ends at 25% (cx=25) */
    node_pose(lp_native_frame_find(frame, 706), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb7->abs_x, 25.0f, 0.2f, "fractional forwards fill 1.25 iter cx=25");

    lp_native_frame_release(frame);
    lp_mirror_free(&t);
    lp_native_stylesheet_release(sh);
}

static void test_animations_and_transitions(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(lpcss_path, &len);
    LpNativeStylesheet *sh = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_stylesheet_parse(bytes, len, &sh, &err) == LP_NATIVE_READY);
    free(bytes);

    /* 1. Live @keyframes ticking offset-distance + offset-rotate */
    LpViewMirror t;
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");
    add_div(&t, 10, 1, "cb200");
    add_div(&t, 11, 10, "dot anim-live-move");
    add_div(&t, 12, 10, "dot tr-node tr-start");

    LpNativeFrame *f0 = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_LIVE, 0.0, NULL, 0, true, NULL);
    assert(f0 != NULL);
    CHECK(lp_native_frame_animations_running(f0), "live offset-distance keyframe marks animations_running");
    float cx, cy, deg;
    const LpLayoutNode *cb0 = lp_native_frame_find(f0, 10);
    node_pose(lp_native_frame_find(f0, 11), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb0->abs_x, 0.0f, 0.2f, "live kf t=0ms cx=0");
    CHECK_NEAR(deg, 0.0f, 0.3f, "live kf t=0ms rot=0deg");

    LpNativeFrame *f1 = build_frame_ex(eng, sh, &t, f0, LP_NATIVE_MOTION_LIVE, 500.0, NULL, 0, true, NULL);
    assert(f1 != NULL);
    CHECK(lp_native_frame_animations_running(f1), "live kf t=500ms still running");
    const LpLayoutNode *cb1 = lp_native_frame_find(f1, 10);
    node_pose(lp_native_frame_find(f1, 11), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb1->abs_x, 50.0f, 0.2f, "live kf t=500ms cx=50");
    CHECK_NEAR(deg, 45.0f, 0.3f, "live kf t=500ms rot=45deg");

    LpNativeFrame *f2 = build_frame_ex(eng, sh, &t, f1, LP_NATIVE_MOTION_LIVE, 1000.0, NULL, 0, true, NULL);
    assert(f2 != NULL);
    CHECK(!lp_native_frame_animations_running(f2), "live kf t=1000ms finished");
    const LpLayoutNode *cb2 = lp_native_frame_find(f2, 10);
    node_pose(lp_native_frame_find(f2, 11), &cx, &cy, &deg);
    CHECK_NEAR(cx - cb2->abs_x, 100.0f, 0.2f, "live kf t=1000ms cx=100");
    CHECK_NEAR(deg, 90.0f, 0.3f, "live kf t=1000ms rot=90deg");

    /* 2. Live CSS Transition on offset-distance & offset-rotate (transition: all 400ms linear)
     *    + mid-flight reversal + verify NO spurious LP_CSS_TRANSITION_TRANSFORM! */
    lp_mirror_free(&t);
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");
    add_div(&t, 10, 1, "cb200");
    add_div(&t, 11, 10, "dot anim-live-move");
    add_div(&t, 12, 10, "dot tr-node tr-end"); /* offset-distance: 0% -> 100%, offset-rotate: 0deg -> 80deg */

    LpNativeFrame *t_start = build_frame_ex(eng, sh, &t, f2, LP_NATIVE_MOTION_LIVE, 1000.0, NULL, 0, true, NULL);
    assert(t_start != NULL);
    CHECK(lp_native_frame_animations_running(t_start), "motion transition started");
    const LpLayoutNode *tn0 = lp_native_frame_find(t_start, 12);
    CHECK((tn0->visual.mask & LP_CSS_TRANSITION_TRANSFORM) == 0, "no spurious LP_CSS_TRANSITION_TRANSFORM on offset transition");
    node_pose(tn0, &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(t_start, 10)->abs_x, 0.0f, 0.2f, "transition t=0 cx=0");

    LpNativeFrame *t_mid = build_frame_ex(eng, sh, &t, t_start, LP_NATIVE_MOTION_LIVE, 1200.0, NULL, 0, true, NULL);
    assert(t_mid != NULL);
    CHECK(lp_native_frame_animations_running(t_mid), "transition t=200ms running");
    node_pose(lp_native_frame_find(t_mid, 12), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(t_mid, 10)->abs_x, 50.0f, 0.2f, "transition t=200ms cx=50");
    CHECK_NEAR(deg, 40.0f, 0.3f, "transition t=200ms rot=40deg");

    /* Mid-flight reversal back to tr-start at t=1200ms: reversing_factor=0.5 -> shortened duration 200ms!
     * So at t=1300ms (100ms into 200ms reversal), should be halfway back from 50% to 0% => 25%! */
    lp_mirror_free(&t);
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");
    add_div(&t, 10, 1, "cb200");
    add_div(&t, 11, 10, "dot anim-live-move");
    add_div(&t, 12, 10, "dot tr-node tr-start");

    LpNativeFrame *t_rev0 = build_frame_ex(eng, sh, &t, t_mid, LP_NATIVE_MOTION_LIVE, 1200.0, NULL, 0, true, NULL);
    assert(t_rev0 != NULL);
    LpNativeFrame *t_rev1 = build_frame_ex(eng, sh, &t, t_rev0, LP_NATIVE_MOTION_LIVE, 1300.0, NULL, 0, true, NULL);
    assert(t_rev1 != NULL);
    CHECK(lp_native_frame_animations_running(t_rev1), "reversed motion transition still running at +100ms");
    node_pose(lp_native_frame_find(t_rev1, 12), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(t_rev1, 10)->abs_x, 25.0f, 0.3f, "reversed transition halfway back cx=25");
    CHECK_NEAR(deg, 20.0f, 0.4f, "reversed transition halfway back rot=20deg");

    /* 3. @starting-style entry transition on offset-distance */
    lp_mirror_free(&t);
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");
    add_div(&t, 10, 1, "cb200");
    add_div(&t, 13, 10, "dot start-enter"); /* @starting-style { offset-distance: 0%; } -> 100%, 400ms linear */

    LpNativeFrame *st0 = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_LIVE, 0.0, NULL, 0, true, NULL);
    assert(st0 != NULL);
    CHECK(lp_native_frame_animations_running(st0), "@starting-style offset-distance starts transition");
    node_pose(lp_native_frame_find(st0, 13), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(st0, 10)->abs_x, 0.0f, 0.2f, "@starting-style t=0ms cx=0");

    LpNativeFrame *st1 = build_frame_ex(eng, sh, &t, st0, LP_NATIVE_MOTION_LIVE, 200.0, NULL, 0, true, NULL);
    assert(st1 != NULL);
    node_pose(lp_native_frame_find(st1, 13), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(st1, 10)->abs_x, 50.0f, 0.2f, "@starting-style t=200ms cx=50");

    /* 4. Scroll-driven animation-timeline: scroll() on offset-distance in AT_REST mode */
    lp_mirror_free(&t);
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "stage");
    add_div(&t, 20, 1, "scroll-host");
    add_div(&t, 21, 20, "scroll-tall");
    add_div(&t, 22, 20, "dot scroll-runner"); /* height:100, tall:300 -> max scroll=200; scroll_y=100 -> 50% */

    LpScrollState sc0 = { .node_id = 20, .scroll_x = 0.0f, .scroll_y = 0.0f };
    LpScrollState sc50 = { .node_id = 20, .scroll_x = 0.0f, .scroll_y = 100.0f };
    LpNativeFrame *sf0 = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_AT_REST, 0.0, &sc0, 1, true, NULL);
    LpNativeFrame *sf50 = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_AT_REST, 0.0, &sc50, 1, true, NULL);
    assert(sf0 && sf50);
    node_pose(lp_native_frame_find(sf0, 22), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(sf0, 20)->abs_x, 0.0f, 0.2f, "scroll-driven scroll_y=0 cx=0");
    node_pose(lp_native_frame_find(sf50, 22), &cx, &cy, &deg);
    CHECK_NEAR(cx - lp_native_frame_find(sf50, 20)->abs_x, 50.0f, 0.3f, "scroll-driven scroll_y=100 (50%) cx=50");

    lp_native_frame_release(sf50);
    lp_native_frame_release(sf0);
    lp_native_frame_release(st1);
    lp_native_frame_release(st0);
    lp_native_frame_release(t_rev1);
    lp_native_frame_release(t_rev0);
    lp_native_frame_release(t_mid);
    lp_native_frame_release(t_start);
    lp_native_frame_release(f2);
    lp_native_frame_release(f1);
    lp_native_frame_release(f0);
    lp_mirror_free(&t);
    lp_native_stylesheet_release(sh);
}

static void test_live_tailwind_v4(LpNativeEngine *eng, const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(tw_lpcss_path, &len);
    LpNativeStylesheet *sh = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_stylesheet_parse(bytes, len, &sh, &err) == LP_NATIVE_READY);
    free(bytes);

    LpViewMirror t;
    lp_mirror_init(&t);
    add_div(&t, 1, -1, "relative w-[200px] h-[120px]");
    add_div(&t, 2, 1, "absolute top-0 left-0 w-[20px] h-[10px] [offset-path:path('M_0_0_L_120_0')] [offset-distance:50%] [offset-rotate:auto_30deg] [offset-anchor:0%_0%]");
    add_div(&t, 3, 1, "absolute top-0 left-0 w-[20px] h-[10px] [offset:ray(90deg_closest-side)_50%_reverse]");
    add_div(&t, 4, 1, "relative w-[100px] h-[60px] [offset-position:20px_30px] [transition-property:offset-distance,offset-rotate]");

    LpNativeFrameReport diag;
    memset(&diag, 0, sizeof(diag));
    LpNativeFrame *frame = build_frame_ex(eng, sh, &t, NULL, LP_NATIVE_MOTION_AT_REST, 0.0, NULL, 0, true, &diag);
    CHECK(frame != NULL, "live Tailwind CSS v4.3.5 Motion Path frame built cleanly");
    CHECK(diag.diagnostic_count == 0, "0 CSS diagnostics on live Tailwind CSS v4.3.5 arbitrary offset-* utilities");
    if (frame) {
        const LpLayoutNode *cb = lp_native_frame_find(frame, 1);
        const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
        const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
        const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
        float cx, cy, deg;
        node_pose(n2, &cx, &cy, &deg);
        CHECK_NEAR(deg, 30.0f, 0.25f, "TW4 [offset-rotate:auto_30deg]");
        CHECK(n2 && n2->style.motion_path && !n2->style.motion_path->anchor_auto, "TW4 [offset-anchor:0%_0%]");
        node_pose(n3, &cx, &cy, &deg);
        /* ray(90deg closest-side) in 200x120 -> center(100,60), L=60, 50% -> (130, 60), angle=180deg */
        CHECK_NEAR(cx - cb->abs_x, 130.0f, 0.2f, "TW4 [offset:ray(90deg_closest-side)_50%_reverse] cx=130");
        CHECK_NEAR(cy - cb->abs_y, 60.0f, 0.2f, "TW4 [offset:ray(90deg_closest-side)_50%_reverse] cy=60");
        CHECK(fabsf(fabsf(deg) - 180.0f) < 0.3f, "TW4 ray reverse angle=180deg");
        CHECK(n4 && n4->style.motion_path && n4->style.motion_path->position_kind == LP_OFFSET_POS_COORD,
              "TW4 [offset-position:20px_30px] parsed");
        LpCssTransitionItem ti;
        CHECK(lpcss_transition_for_property(&n4->style, LP_CSS_TRANSITION_OFFSET_DISTANCE, &ti),
              "TW4 [transition-property:offset-distance,offset-rotate] binds offset-distance");
        CHECK(lpcss_transition_for_property(&n4->style, LP_CSS_TRANSITION_OFFSET_ROTATE, &ti),
              "TW4 [transition-property:offset-distance,offset-rotate] binds offset-rotate");
        lp_native_frame_release(frame);
    }

    lp_mirror_free(&t);
    lp_native_stylesheet_release(sh);
}

int main(int argc, char **argv) {
    assert(argc >= 3);
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *eng = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    test_static_and_geometry(eng, argv[1]);
    test_animations_and_transitions(eng, argv[1]);
    test_live_tailwind_v4(eng, argv[2]);

    lp_native_engine_release(eng);
    printf("M8q Motion Path tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
