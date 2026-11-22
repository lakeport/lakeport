/*
 * M8p CSS Intrinsic Sizing & Keyword Interpolation Unit + Live Tailwind CSS v4.3.5 Test Suite
 * Tests:
 *   1. @supports validation (positive & negative cases for calc-size(), interpolate-size, stretch, content).
 *   2. calc-size() layout across width, height, min-*, max-*, flex-basis, box-sizing (border-box vs
 *      content-box), nested calc-size(), indefinite %, stretch, block/inline-block/flex/grid/abspos.
 *   3. interpolate-size inheritance (numeric-only vs allow-keywords, override back to numeric-only).
 *   4. Sizing @keyframes (paused fractional AT_REST + LIVE stepping + scroll-driven sizing animation).
 *   5. Live sizing transitions (numeric-only snap vs allow-keywords smooth, calc-size() under numeric-only,
 *      mid-flight reversal, @starting-style entry sizing transition, logical block-size alias).
 *   6. Live minified Tailwind CSS v4.3.5 compiled utilities (including unspaced `size+20px`) with 0 diagnostics.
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
    else { fprintf(stderr, "FAIL [%s:%d]: %s (got %.3f, expected %.3f)\n", __FILE__, __LINE__, msg, _a, _b); g_fail++; } \
} while (0)

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

/* Deterministic monospace 10px/char at 20px font-size (0.5 * fs per char) */
static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float cw = fs * 0.5f;
    float full_w = (float)r->text.length * cw;
    float max_w = r->max_width_css_px;
    if (!isfinite(max_w) || max_w <= 0.0f || full_w <= max_w + 0.01f) {
        *m = (LpNativeShapedText){ full_w, fs, full_w, 1 };
    } else {
        int lines = (int)ceilf(full_w / fmaxf(cw, max_w));
        if (lines < 1) lines = 1;
        *m = (LpNativeShapedText){ fminf(full_w, max_w), fs * (float)lines, fminf(full_w, max_w), (uint32_t)lines };
    }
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

static void add_box(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
}

static void add_text(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls, const char *text) {
    lc_add(m, LC_TEXT, id, parent, text, cls);
}

static void set_cls(LpViewMirror *m, uint32_t id, const char *cls) {
    lc_install(m, id, lc_content(LC_CONTAINER, NULL), cls, NULL, NULL, 0, 0, 0, true);
    m->generation++;
}

static void diag_counter(const LpCssDiagnostic *ev, void *ctx) {
    fprintf(stderr, "[diag] code=%d phase=%u prop=%s val=%s\n",
            (int)ev->code, (unsigned)ev->phase,
            ev->property ? ev->property : "(null)",
            ev->value ? ev->value : "(null)");
    int *cnt = (int *)ctx;
    (*cnt)++;
}

static LpNativeFrame *build_frame(LpNativeEngine *eng, LpNativeStylesheet *ss, LpViewMirror *mirror,
                                  LpNativeMotionPolicy policy, double t_ms,
                                  const LpScrollState *scrolls, size_t scroll_count,
                                  LpNativeFrame *prior, int *diag_cnt) {
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = mirror;
    req.stylesheet = ss;
    req.viewport = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    req.motion_policy = policy;
    req.sample_time_ms = t_ms;
    req.scrolls = scrolls;
    req.scroll_count = scroll_count;
    if (diag_cnt) {
        req.diagnostics.sink = diag_counter;
        req.diagnostics.context = diag_cnt;
    }
    LpNativeFrame *frame = prior;
    LpNativeError err = {0};
    LpNativeFrameReport rep = {0};
    LpNativeStatus st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "frame build failed: status=%d node=%lld msg=%s\n",
                (int)st, (long long)err.node_id, err.message);
        assert(st == LP_NATIVE_READY);
    }
    return frame;
}

static void test_supports_and_layout(LpNativeEngine *eng, LpNativeStylesheet *ss) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "root");

    /* Section 1: @supports checks */
    add_box(&m, 10, 1, "sup-ok-is");
    add_box(&m, 11, 1, "sup-ok-cs");
    add_box(&m, 12, 1, "sup-ok-stretch");
    add_box(&m, 13, 1, "sup-ok-fb-content");
    add_box(&m, 14, 1, "sup-ok-nested");
    add_box(&m, 15, 1, "sup-bad-margin");
    add_box(&m, 16, 1, "sup-bad-max-auto");
    add_box(&m, 17, 1, "sup-bad-any-size");
    add_box(&m, 18, 1, "sup-bad-1arg");
    add_box(&m, 19, 1, "sup-bad-flex-shorthand");
    add_box(&m, 20, 1, "sup-bad-is-kw");

    /* Section 2: calc-size() layout in 200px container */
    add_box(&m, 100, 1, "box200");
    add_box(&m, 101, 100, "cs-auto-half");
    add_box(&m, 102, 100, "cs-auto-cbox");
    add_box(&m, 103, 100, "cs-auto-bbox");
    add_box(&m, 104, 100, "cs-max-plus");
    add_text(&m, 1041, 104, "t10", "ABCDEFGH"); /* 8 chars * 10px = 80px */
    add_box(&m, 105, 100, "cs-min-times");
    add_text(&m, 1051, 105, "t10", "ABCD EFGH"); /* min-content = 4*10 = 40px */
    add_box(&m, 106, 100, "cs-nested");
    add_text(&m, 1061, 106, "t10", "ABCDEFGH"); /* max-content = 80px */
    add_box(&m, 107, 100, "cs-any");
    add_box(&m, 108, 100, "cs-len-basis");
    add_box(&m, 109, 100, "cs-pct-basis");
    add_box(&m, 110, 100, "cs-stretch");
    add_box(&m, 111, 100, "cs-minmax");
    add_text(&m, 1111, 111, "t10", "ABCDEFGH"); /* 80px */

    /* Height calc-size() + indefinite % fallback */
    add_box(&m, 120, 100, "cs-h-auto-plus");
    add_box(&m, 1201, 120, "h40");
    add_box(&m, 121, 100, "cs-h-cbox");
    add_box(&m, 1211, 121, "h40");
    add_box(&m, 122, 100, "cs-h-indef-pct");
    add_box(&m, 1221, 122, "h40");
    add_box(&m, 123, 100, "cs-h-def-box");
    add_box(&m, 124, 123, "cs-h-stretch");
    add_box(&m, 125, 100, "cs-h-max-intrinsic");
    add_box(&m, 1251, 125, "h40");
    add_box(&m, 1252, 125, "h40");

    /* Flex-basis calc-size() & content & stretch */
    add_box(&m, 130, 100, "flex-row");
    add_box(&m, 131, 130, "fb-content-plus");
    add_text(&m, 1311, 131, "t10", "ABCD"); /* 40px */
    add_box(&m, 132, 130, "fb-content-bare");
    add_text(&m, 1321, 132, "t10", "ABCDEF"); /* 60px */

    /* Grid + inline-block + abspos */
    add_box(&m, 140, 100, "grid-box");
    add_box(&m, 141, 140, "grid-cs");
    add_box(&m, 142, 100, "ib-cs");
    add_text(&m, 1421, 142, "t10", "ABCDEF"); /* 60px */
    add_box(&m, 143, 100, "abs-host");
    add_box(&m, 144, 143, "abs-cs");

    /* Section 3: interpolate-size inheritance */
    add_box(&m, 150, 1, "is-allow");
    add_box(&m, 151, 150, "is-inherit-child");
    add_box(&m, 152, 150, "is-reset-num");

    /* Section 4: paused fractional sizing @keyframes in AT_REST */
    add_box(&m, 160, 100, "is-allow");
    add_box(&m, 161, 160, "kf-allow-50");
    add_box(&m, 1611, 161, "h80");
    add_box(&m, 162, 100, "kf-num-25");
    add_box(&m, 1621, 162, "h80");
    add_box(&m, 163, 100, "kf-num-75");
    add_box(&m, 1631, 163, "h80");
    add_box(&m, 164, 100, "kf-cs-num-50");
    add_box(&m, 1641, 164, "h80");
    add_box(&m, 165, 160, "kf-mismatch-25");
    add_text(&m, 1651, 165, "t10", "ABCD EFGH"); /* min=40, max=90 */
    add_box(&m, 166, 160, "kf-mismatch-75");
    add_text(&m, 1661, 166, "t10", "ABCD EFGH");

    LpNativeFrame *frame = build_frame(eng, ss, &m, LP_NATIVE_MOTION_AT_REST, 0.0, NULL, 0, NULL, NULL);

    /* Check @supports results (green = 0xFF10B981, blue = 0xFF3B82F6) */
    CHECK(lp_native_frame_find(frame, 10)->style.background_color == 0xFF10B981u, "@supports (interpolate-size: allow-keywords) true");
    CHECK(lp_native_frame_find(frame, 11)->style.background_color == 0xFF10B981u, "@supports (height: calc-size(auto, size)) true");
    CHECK(lp_native_frame_find(frame, 12)->style.background_color == 0xFF10B981u, "@supports (width: stretch) true");
    CHECK(lp_native_frame_find(frame, 13)->style.background_color == 0xFF10B981u, "@supports (flex-basis: content) true");
    CHECK(lp_native_frame_find(frame, 14)->style.background_color == 0xFF10B981u, "@supports nested calc-size() true");
    CHECK(lp_native_frame_find(frame, 15)->style.background_color == 0xFF3B82F6u, "@supports (margin-left: calc-size(...)) false");
    CHECK(lp_native_frame_find(frame, 16)->style.background_color == 0xFF3B82F6u, "@supports (max-width: calc-size(auto, size)) false");
    CHECK(lp_native_frame_find(frame, 17)->style.background_color == 0xFF3B82F6u, "@supports (width: calc-size(any, size)) false");
    CHECK(lp_native_frame_find(frame, 18)->style.background_color == 0xFF3B82F6u, "@supports 1-arg calc-size(auto) false");
    CHECK(lp_native_frame_find(frame, 19)->style.background_color == 0xFF3B82F6u, "@supports (flex: 1 0 calc-size(...)) false");
    CHECK(lp_native_frame_find(frame, 20)->style.background_color == 0xFF3B82F6u, "@supports (interpolate-size: bogus) false");

    /* Check layout geometry */
    CHECK_NEAR(lp_native_frame_find(frame, 101)->width, 100.0f, 0.5f, "width: calc-size(auto, size * 0.5) in 200px = 100px");
    CHECK_NEAR(lp_native_frame_find(frame, 102)->width, 112.0f, 0.5f, "content-box pad10 border2 calc-size(auto, size*0.5) = 112px");
    CHECK_NEAR(lp_native_frame_find(frame, 103)->width, 100.0f, 0.5f, "border-box pad10 border2 calc-size(auto, size*0.5) = 100px");
    CHECK_NEAR(lp_native_frame_find(frame, 104)->width, 100.0f, 0.5f, "width: calc-size(max-content, size + 20px) = 80+20 = 100px");
    CHECK_NEAR(lp_native_frame_find(frame, 105)->width, 60.0f, 0.5f, "width: calc-size(min-content, size * 1.5) = 40*1.5 = 60px");
    CHECK_NEAR(lp_native_frame_find(frame, 106)->width, 110.0f, 0.5f, "nested calc-size(calc-size(max-content, size+20px), size+10px) = 110px");
    CHECK_NEAR(lp_native_frame_find(frame, 107)->width, 125.0f, 0.5f, "width: calc-size(any, 125px) = 125px");
    CHECK_NEAR(lp_native_frame_find(frame, 108)->width, 130.0f, 0.5f, "width: calc-size(60px, size * 2 + 10px) = 130px");
    CHECK_NEAR(lp_native_frame_find(frame, 109)->width, 115.0f, 0.5f, "width: calc-size(50%, size + 15px) in 200px = 115px");
    CHECK_NEAR(lp_native_frame_find(frame, 110)->width, 170.0f, 0.5f, "width: stretch with margin-inline: 15px in 200px = 170px");
    CHECK_NEAR(lp_native_frame_find(frame, 111)->width, 110.0f, 0.5f, "min-width: calc-size(max-content, size + 30px) clamps width 40px -> 110px");

    /* Height calc-size() */
    CHECK_NEAR(lp_native_frame_find(frame, 120)->height, 60.0f, 0.5f, "height: calc-size(auto, size + 20px) with 40px child = 60px");
    CHECK_NEAR(lp_native_frame_find(frame, 121)->height, 40.0f, 0.5f, "content-box pad10 height: calc-size(auto, size * 0.5) = 20+20 = 40px");
    CHECK_NEAR(lp_native_frame_find(frame, 122)->height, 40.0f, 0.5f, "indefinite % height: calc-size(50%, size + 20px) falls back to auto (40px)");
    CHECK_NEAR(lp_native_frame_find(frame, 124)->height, 80.0f, 0.5f, "height: stretch with margin-block: 10px in 100px = 80px");
    CHECK_NEAR(lp_native_frame_find(frame, 125)->height, 40.0f, 0.5f, "max-height: calc-size(fit-content, size * 0.5) clamps 80px -> 40px");

    /* Flex-basis */
    CHECK_NEAR(lp_native_frame_find(frame, 131)->width, 60.0f, 0.5f, "flex-basis: calc-size(content, size + 20px) = 40+20 = 60px");
    CHECK_NEAR(lp_native_frame_find(frame, 132)->width, 60.0f, 0.5f, "flex-basis: content (overrides width: 10px) = 60px");

    /* Grid, inline-block, abspos */
    CHECK_NEAR(lp_native_frame_find(frame, 141)->width, 150.0f, 0.5f, "grid item width: calc-size(auto, size * 0.75) in 200px = 150px");
    CHECK_NEAR(lp_native_frame_find(frame, 142)->width, 80.0f, 0.5f, "inline-block width: calc-size(auto, size + 20px) shrinks to 60+20 = 80px");
    CHECK_NEAR(lp_native_frame_find(frame, 144)->width, 90.0f, 0.5f, "abspos inset-inline: 10px width: calc-size(auto, size * 0.5) in 200px = 90px");
    CHECK_NEAR(lp_native_frame_find(frame, 144)->height, 40.0f, 0.5f, "abspos inset-block: 10px height: calc-size(auto, size * 0.5) in 100px = 40px");

    /* interpolate-size inheritance */
    CHECK(lp_native_frame_find(frame, 150)->style.interpolate_size == LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS, "interpolate-size: allow-keywords set");
    CHECK(lp_native_frame_find(frame, 151)->style.interpolate_size == LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS, "interpolate-size inherits allow-keywords");
    CHECK(lp_native_frame_find(frame, 152)->style.interpolate_size == LP_INTERPOLATE_SIZE_NUMERIC_ONLY, "interpolate-size overrides back to numeric-only");

    /* Paused fractional @keyframes in AT_REST */
    CHECK_NEAR(lp_native_frame_find(frame, 161)->height, 40.0f, 0.5f, "allow-keywords 0px->auto @keyframes at 50% = 40px");
    CHECK_NEAR(lp_native_frame_find(frame, 162)->height, 0.0f, 0.5f, "numeric-only 0px->auto @keyframes at 25% discrete = 0px");
    CHECK_NEAR(lp_native_frame_find(frame, 163)->height, 80.0f, 0.5f, "numeric-only 0px->auto @keyframes at 75% discrete = 80px");
    CHECK_NEAR(lp_native_frame_find(frame, 164)->height, 40.0f, 0.5f, "numeric-only 0px->calc-size(auto,size) @keyframes at 50% smooth = 40px");
    CHECK_NEAR(lp_native_frame_find(frame, 165)->width, 40.0f, 0.5f, "min-content->max-content @keyframes at 25% discrete = 40px");
    CHECK_NEAR(lp_native_frame_find(frame, 166)->width, 90.0f, 0.5f, "min-content->max-content @keyframes at 75% discrete = 90px");

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
}

static void test_live_transitions_and_scroll_anim(LpNativeEngine *eng, LpNativeStylesheet *ss) {
    /* 1. Live sizing transitions: numeric-only snap vs allow-keywords smooth + reversal + calc-size() + logical alias */
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "root");
    add_box(&m, 2, 1, "box200 is-allow");
    add_box(&m, 10, 2, "tr-allow collapsed");
    add_box(&m, 101, 10, "h80");
    add_box(&m, 11, 2, "tr-num collapsed");
    add_box(&m, 111, 11, "h80");
    add_box(&m, 12, 2, "tr-cs-num collapsed");
    add_box(&m, 121, 12, "h80");
    add_box(&m, 13, 2, "tr-logical collapsed");
    add_box(&m, 131, 13, "h80");
    /* @starting-style sizing entry transition */
    add_box(&m, 14, 2, "tr-starting");
    add_box(&m, 141, 14, "h80");

    /* Frame 0 at t = 0ms: collapsed = 0px, tr-starting starts at 0px -> auto (80px) */
    LpNativeFrame *f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 0.0, NULL, 0, NULL, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 0.0f, 0.5f, "t=0 collapsed allow = 0px");
    CHECK_NEAR(lp_native_frame_find(f, 11)->height, 0.0f, 0.5f, "t=0 collapsed num = 0px");
    CHECK_NEAR(lp_native_frame_find(f, 14)->height, 0.0f, 0.5f, "t=0 @starting-style entry = 0px");
    CHECK(lp_native_frame_animations_running(f), "t=0 @starting-style entry is running");

    /* Step to t = 500ms: @starting-style entry should be at 40px! */
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 500.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 14)->height, 40.0f, 0.5f, "t=500ms @starting-style entry = 40px");

    /* Step to t = 1000ms: @starting-style finished at 80px */
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 1000.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 14)->height, 80.0f, 0.5f, "t=1000ms @starting-style finished = 80px");
    CHECK(!lp_native_frame_animations_running(f), "t=1000ms no active animations");

    /* Toggle open at t = 1000ms */
    set_cls(&m, 10, "tr-allow open");
    set_cls(&m, 11, "tr-num open");
    set_cls(&m, 12, "tr-cs-num open-cs");
    set_cls(&m, 13, "tr-logical open");

    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 1000.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 0.0f, 0.5f, "open t=0ms allow-keywords starts at 0px");
    CHECK_NEAR(lp_native_frame_find(f, 11)->height, 80.0f, 0.5f, "open t=0ms numeric-only snaps immediately to 80px");
    CHECK_NEAR(lp_native_frame_find(f, 12)->height, 0.0f, 0.5f, "open t=0ms calc-size() under numeric-only starts at 0px");
    CHECK_NEAR(lp_native_frame_find(f, 13)->height, 0.0f, 0.5f, "open t=0ms logical block-size transition starts at 0px");
    CHECK(lp_native_frame_animations_running(f), "open t=0ms animations_running true");

    /* Advance to t = 1500ms (50% of 1000ms linear transition) */
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 1500.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 40.0f, 0.5f, "open t=500ms allow-keywords = 40px");
    CHECK_NEAR(lp_native_frame_find(f, 12)->height, 40.0f, 0.5f, "open t=500ms calc-size() under numeric-only = 40px");
    CHECK_NEAR(lp_native_frame_find(f, 13)->height, 40.0f, 0.5f, "open t=500ms logical block-size = 40px");

    /* Mid-flight reversal on node 10 back to collapsed at t = 1500ms (reversing factor = 0.5 -> 500ms return) */
    set_cls(&m, 10, "tr-allow collapsed");
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 1500.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 40.0f, 0.5f, "reverse t=0ms stays at 40px");

    /* t = 1750ms (halfway through 500ms reversed transition -> 20px; node 12 at 75% -> 60px) */
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 1750.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 20.0f, 0.5f, "reverse t=250ms = 20px");
    CHECK_NEAR(lp_native_frame_find(f, 12)->height, 60.0f, 0.5f, "open t=750ms calc-size() = 60px");

    /* t = 2000ms: both finished */
    f = build_frame(eng, ss, &m, LP_NATIVE_MOTION_LIVE, 2000.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 10)->height, 0.0f, 0.5f, "reverse t=500ms finished = 0px");
    CHECK_NEAR(lp_native_frame_find(f, 12)->height, 80.0f, 0.5f, "open t=1000ms finished = 80px");
    CHECK(!lp_native_frame_animations_running(f), "t=2000ms all sizing transitions finished");

    lp_native_frame_release(f);
    lp_mirror_free(&m);

    /* 2. Scroll-driven sizing @keyframes in AT_REST mode */
    LpViewMirror ms;
    lp_mirror_init(&ms);
    add_box(&ms, 1, -1, "root");
    add_box(&ms, 20, 1, "scroller");
    add_box(&ms, 21, 20, "sda-bar");
    add_box(&ms, 22, 20, "tall-spacer");

    LpScrollState sc0 = { .node_id = 20, .scroll_x = 0.0f, .scroll_y = 0.0f };
    LpScrollState sc50 = { .node_id = 20, .scroll_x = 0.0f, .scroll_y = 100.0f };
    LpScrollState sc100 = { .node_id = 20, .scroll_x = 0.0f, .scroll_y = 200.0f };

    LpNativeFrame *fs0 = build_frame(eng, ss, &ms, LP_NATIVE_MOTION_AT_REST, 0.0, &sc0, 1, NULL, NULL);
    CHECK_NEAR(lp_native_frame_find(fs0, 21)->width, 20.0f, 0.5f, "scroll-driven width at 0% = 20px");
    lp_native_frame_release(fs0);

    LpNativeFrame *fs50 = build_frame(eng, ss, &ms, LP_NATIVE_MOTION_AT_REST, 0.0, &sc50, 1, NULL, NULL);
    CHECK_NEAR(lp_native_frame_find(fs50, 21)->width, 110.0f, 0.5f, "scroll-driven width at 50% = 110px");
    lp_native_frame_release(fs50);

    LpNativeFrame *fs100 = build_frame(eng, ss, &ms, LP_NATIVE_MOTION_AT_REST, 0.0, &sc100, 1, NULL, NULL);
    CHECK_NEAR(lp_native_frame_find(fs100, 21)->width, 200.0f, 0.5f, "scroll-driven width at 100% = 200px");
    lp_native_frame_release(fs100);

    lp_mirror_free(&ms);
}

static void test_tailwind_v4(LpNativeEngine *eng, LpNativeStylesheet *tw_ss) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "w-[200px] [interpolate-size:allow-keywords]");
    add_box(&m, 2, 1, "h-[calc-size(auto,size_+_20px)] bg-blue-600");
    add_box(&m, 21, 2, "h-[40px]");
    add_box(&m, 3, 1, "w-[calc-size(max-content,size*1.5)] bg-emerald-500");
    add_text(&m, 31, 3, "text-[20px]", "ABCDEFGH"); /* 8*10 = 80px -> 120px */
    add_box(&m, 4, 1, "w-[stretch] mx-[15px] h-[20px] bg-amber-500");
    add_box(&m, 5, 1, "flex");
    add_box(&m, 51, 5, "basis-[calc-size(content,size_+_16px)] h-[20px]");
    add_text(&m, 511, 51, "text-[20px]", "ABCD"); /* 40 + 16 = 56px */
    add_box(&m, 6, 1, "transition-[height] duration-500 ease-linear h-[0px] overflow-hidden");
    add_box(&m, 61, 6, "h-[60px]");

    int diags = 0;
    LpNativeFrame *f = build_frame(eng, tw_ss, &m, LP_NATIVE_MOTION_LIVE, 0.0, NULL, 0, NULL, &diags);
    CHECK(diags == 0, "Tailwind CSS v4.3.5 M8p sheet produces 0 diagnostics");
    CHECK(lp_native_frame_find(f, 1)->style.interpolate_size == LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS, "TW4 [interpolate-size:allow-keywords]");
    CHECK_NEAR(lp_native_frame_find(f, 2)->height, 60.0f, 0.5f, "TW4 h-[calc-size(auto,size_+_20px)] = 60px");
    CHECK_NEAR(lp_native_frame_find(f, 3)->width, 120.0f, 0.5f, "TW4 w-[calc-size(max-content,size*1.5)] = 120px");
    CHECK_NEAR(lp_native_frame_find(f, 4)->width, 170.0f, 0.5f, "TW4 w-[stretch] mx-[15px] = 170px");
    CHECK_NEAR(lp_native_frame_find(f, 51)->width, 56.0f, 0.5f, "TW4 basis-[calc-size(content,size_+_16px)] = 56px");

    /* Verify live TW4 transition-[height] duration-500 ease-linear h-[0px] -> h-auto */
    set_cls(&m, 6, "transition-[height] duration-500 ease-linear h-auto overflow-hidden");
    f = build_frame(eng, tw_ss, &m, LP_NATIVE_MOTION_LIVE, 0.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 6)->height, 0.0f, 0.5f, "TW4 transition-[height] h-[0px]->h-auto t=0ms = 0px");
    f = build_frame(eng, tw_ss, &m, LP_NATIVE_MOTION_LIVE, 250.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 6)->height, 30.0f, 0.5f, "TW4 transition-[height] h-[0px]->h-auto t=250ms = 30px");
    f = build_frame(eng, tw_ss, &m, LP_NATIVE_MOTION_LIVE, 500.0, NULL, 0, f, NULL);
    CHECK_NEAR(lp_native_frame_find(f, 6)->height, 60.0f, 0.5f, "TW4 transition-[height] h-[0px]->h-auto t=500ms = 60px");

    lp_native_frame_release(f);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <m8p_cases.lpcss> <m8p_tw4.lpcss>\n", argv[0]);
        return 2;
    }
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    size_t len1 = 0, len2 = 0;
    uint8_t *b1 = read_file_all(argv[1], &len1);
    uint8_t *b2 = read_file_all(argv[2], &len2);
    LpNativeStylesheet *ss1 = NULL, *ss2 = NULL;
    assert(lp_native_stylesheet_parse(b1, len1, &ss1, &err) == LP_NATIVE_READY);
    assert(lp_native_stylesheet_parse(b2, len2, &ss2, &err) == LP_NATIVE_READY);
    free(b1);
    free(b2);

    test_supports_and_layout(eng, ss1);
    test_live_transitions_and_scroll_anim(eng, ss1);
    test_tailwind_v4(eng, ss2);

    lp_native_stylesheet_release(ss1);
    lp_native_stylesheet_release(ss2);
    lp_native_engine_release(eng);

    printf("M8p tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
