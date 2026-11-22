#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "../../../lakeport-host/native/native_style_engine.c"
#include "layout_canonical_fixture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float w = (float)r->text.length * (fs * 0.5f);
    if (isfinite(r->max_width_css_px)) w = fminf(w, r->max_width_css_px);
    *m = (LpNativeShapedText){ w, fs, w, 1 };
    return LP_NATIVE_READY;
}

static LpNativeHostCallbacks make_callbacks(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = font_cb;
    cb.measure_text = text_cb;
    return cb;
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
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

static void add_el(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
}

static void set_cls(LpViewMirror *m, uint32_t id, const char *cls) {
    lc_install(m, id, lc_content(LC_CONTAINER, NULL), cls, NULL, NULL, 0, 0, 0, true);
    m->generation++;
}

static bool nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static int col_r(LpColor c) { return (int)((c >> 16) & 0xffu); }
static int col_g(LpColor c) { return (int)((c >> 8) & 0xffu); }
static int col_b(LpColor c) { return (int)(c & 0xffu); }

static void test_binary_flags_and_fail_closed(const char *m8l_lpcss_path, const char *combo_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(m8l_lpcss_path, &len);
    assert(len >= 28);
    uint16_t flags = (uint16_t)(bytes[6] | ((uint16_t)bytes[7] << 8));
    assert((flags & 0x8000u) != 0);

    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    assert(sheet.has_starting_style_rules);
    lpcss_stylesheet_free(&sheet);

    /* Clearing bit 15 (0x8000) must fail closed (trailing extension bytes) */
    uint8_t *bad1 = (uint8_t *)malloc(len);
    memcpy(bad1, bytes, len);
    bad1[7] &= (uint8_t)~0x80u;
    assert(!lpcss_parse(bad1, len, &sheet, err, sizeof(err)));
    free(bad1);

    /* Truncating payload must fail closed */
    assert(!lpcss_parse(bytes, len - 1, &sheet, err, sizeof(err)));

    /* Trailing junk byte must fail closed */
    uint8_t *bad2 = (uint8_t *)malloc(len + 1);
    memcpy(bad2, bytes, len);
    bad2[len] = 0x55u;
    assert(!lpcss_parse(bad2, len + 1, &sheet, err, sizeof(err)));
    free(bad2);

    /* Synthetic bit-15 extension checks */
    uint8_t synth[40];
    memset(synth, 0, sizeof(synth));
    memcpy(synth, "LPCS", 4);
    synth[4] = 1; synth[5] = 0; /* version 1 */
    synth[6] = 0x00; synth[7] = 0x80; /* flags = 0x8000 */
    /* ext_flags = 0 -> fail closed */
    synth[24] = 0x00;
    assert(!lpcss_parse(synth, 28, &sheet, err, sizeof(err)));
    /* ext_flags = 4 (unknown bit 2) -> fail closed */
    synth[24] = 0x04;
    assert(!lpcss_parse(synth, 32, &sheet, err, sizeof(err)));
    /* ext_flags = 2 truncated before starting_style_count -> fail closed */
    synth[24] = 0x02;
    assert(!lpcss_parse(synth, 28, &sheet, err, sizeof(err)));
    /* ext_flags = 2 with count = 0 -> fails closed (empty starting-style table disallowed) */
    assert(!lpcss_parse(synth, 32, &sheet, err, sizeof(err)));
    /* ext_flags = 2 with count = 1, rule_idx = 0 when rule_count = 0 -> fail closed */
    synth[28] = 1; /* count = 1 */
    synth[32] = 0; /* rule_idx = 0 out of range (rule_count == 0) */
    assert(!lpcss_parse(synth, 36, &sheet, err, sizeof(err)));

    /* Combined @scope + @starting-style (ext_flags = 3) */
    size_t clen = 0;
    uint8_t *cbytes = read_file_bytes(combo_lpcss_path, &clen);
    assert(clen >= 32);
    uint16_t cflags = (uint16_t)(cbytes[6] | ((uint16_t)cbytes[7] << 8));
    assert((cflags & 0x8000u) != 0);
    assert(lpcss_parse(cbytes, clen, &sheet, err, sizeof(err)));
    assert(sheet.scope_count > 0);
    assert(sheet.has_starting_style_rules);
    lpcss_stylesheet_free(&sheet);

    free(bytes);
    free(cbytes);
    printf("  [PASS] test_binary_flags_and_fail_closed\n");
}

static void test_cascade_and_supports(const char *m8l_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(m8l_lpcss_path, &len);
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *engine = NULL;
    LpNativeStylesheet *styles = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);
    assert(lp_native_stylesheet_parse(bytes, len, &styles, &err) == LP_NATIVE_READY);
    free(bytes);

    const LpCssStylesheet *sheet = lp_native_stylesheet_css(styles);
    LpViewport vp = lp_viewport_make(640, 480, 1, 1, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");
    add_el(&m, 10, 1, "ord-start-wins");
    add_el(&m, 11, 1, "ord-regular-wins");
    add_el(&m, 12, 1, "nested-start");
    add_el(&m, 13, 1, "cond-start");
    add_el(&m, 14, 1, "bad-prelude");
    add_el(&m, 15, 1, "sup-allow sup-normal sup-bad sup-list");
    add_el(&m, 16, 1, "scope-host");
    add_el(&m, 17, 16, "scoped-start");

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport report;
    memset(&report, 0, sizeof(report));
    LpNativeFrameRequest req = {
        .host_epoch = { 10, 1, 1 },
        .mirror = &m,
        .stylesheet = styles,
        .viewport = vp,
        .interaction = &inter,
        .sample_time_ms = 0,
        .motion_policy = LP_NATIVE_MOTION_AT_REST
    };
    assert(lp_native_frame_build(engine, &req, &frame, &report, &err) == LP_NATIVE_READY);
    assert(report.unresolved_css_count == 0);

    /* 1. Regular cascade ignores @starting-style */
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    const LpLayoutNode *n11 = lp_native_frame_find(frame, 11);
    const LpLayoutNode *n12 = lp_native_frame_find(frame, 12);
    const LpLayoutNode *n13 = lp_native_frame_find(frame, 13);
    const LpLayoutNode *n14 = lp_native_frame_find(frame, 14);
    const LpLayoutNode *n15 = lp_native_frame_find(frame, 15);
    const LpLayoutNode *n17 = lp_native_frame_find(frame, 17);
    assert(n10 && n11 && n12 && n13 && n14 && n15 && n17);

    assert(nearf(n10->style.opacity, 1.0f, 1e-4f));
    assert(nearf(n11->style.opacity, 1.0f, 1e-4f));
    assert(nearf(n12->style.opacity, 1.0f, 1e-4f));
    assert(nearf(n13->style.opacity, 1.0f, 1e-4f));
    assert(nearf(n14->style.opacity, 1.0f, 1e-4f));
    assert(nearf(n17->style.opacity, 1.0f, 1e-4f));

    /* @supports (transition-behavior: ...) checks */
    assert(n15->style.width.px == 120.0f);      /* @supports (transition-behavior: allow-discrete) */
    assert(n15->style.height.px == 40.0f);      /* @supports (transition-behavior: normal) */
    assert(n15->style.margin_left.px == 12.0f); /* @supports not (transition-behavior: bogus) */
    assert(n15->style.margin_top.px == 8.0f);   /* @supports (transition-behavior: allow-discrete, normal) */

    /* 2. Starting-style cascade includes @starting-style in source order */
    LpComputedStyle st10, st11, st12, st13, st14, st17;
    const LpLayoutNode *p1 = lp_native_frame_find(frame, 1);
    const LpLayoutNode *p16 = lp_native_frame_find(frame, 16);
    assert(n10->query_node && n11->query_node && n12->query_node && n13->query_node && n14->query_node && n17->query_node);

    lpcss_cascade_compute_starting_style(sheet, n10->query_node, &p1->style, vp, &st10);
    assert(nearf(st10.opacity, 0.2f, 1e-4f)); /* @starting-style came AFTER regular -> wins */

    lpcss_cascade_compute_starting_style(sheet, n11->query_node, &p1->style, vp, &st11);
    assert(nearf(st11.opacity, 1.0f, 1e-4f)); /* regular came AFTER @starting-style -> regular wins */

    lpcss_cascade_compute_starting_style(sheet, n12->query_node, &p1->style, vp, &st12);
    assert(nearf(st12.opacity, 0.0f, 1e-4f)); /* nested @starting-style inside selector */
    assert(st12.transform.count == 1 && nearf(st12.transform.ops[0].ty.px, 24.0f, 1e-3f));

    lpcss_cascade_compute_starting_style(sheet, n13->query_node, &p1->style, vp, &st13);
    assert(nearf(st13.opacity, 0.25f, 1e-4f)); /* inside @layer + @media + @supports */

    lpcss_cascade_compute_starting_style(sheet, n14->query_node, &p1->style, vp, &st14);
    assert(nearf(st14.opacity, 1.0f, 1e-4f)); /* invalid prelude @starting-style dropped */

    lpcss_cascade_compute_starting_style(sheet, n17->query_node, &p16->style, vp, &st17);
    assert(nearf(st17.opacity, 0.1f, 1e-4f)); /* @scope (.scope-host) { @starting-style { ... } } */

    lp_computed_style_free(&st10);
    lp_computed_style_free(&st11);
    lp_computed_style_free(&st12);
    lp_computed_style_free(&st13);
    lp_computed_style_free(&st14);
    lp_computed_style_free(&st17);
    lp_native_frame_release(frame);
    lp_native_stylesheet_release(styles);
    lp_native_engine_release(engine);
    lp_mirror_free(&m);
    printf("  [PASS] test_cascade_and_supports\n");
}

static void test_motion_starting_style_and_discrete(const char *m8l_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(m8l_lpcss_path, &len);
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *engine = NULL;
    LpNativeStylesheet *styles = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);
    assert(lp_native_stylesheet_parse(bytes, len, &styles, &err) == LP_NATIVE_READY);
    free(bytes);

    LpViewport vp = lp_viewport_make(640, 480, 1, 1, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "stage");
    add_el(&m, 10, 1, "entry-box");         /* initial mount @starting-style */
    add_el(&m, 20, 1, "disp-toggle is-none"); /* starts display:none */
    add_el(&m, 30, 1, "exit-disc");         /* block -> none with allow-discrete */
    add_el(&m, 31, 1, "exit-sibling");      /* sits directly under #30 */
    add_el(&m, 40, 1, "exit-norm");         /* block -> none with normal */
    add_el(&m, 41, 1, "exit-norm-sib");     /* sits directly under #40 */
    add_el(&m, 50, 1, "flip-disc");         /* block -> flex with allow-discrete */
    add_el(&m, 51, 50, "flip-child");
    add_el(&m, 52, 50, "flip-child");
    add_el(&m, 60, 1, "flip-norm");         /* block -> flex with normal */
    add_el(&m, 61, 60, "flip-child");
    add_el(&m, 62, 60, "flip-child");
    add_el(&m, 70, 1, "vis-norm");          /* visible -> hidden (normal!) */
    add_el(&m, 71, 1, "vis-show is-hidden");/* hidden -> visible (normal!) */
    add_el(&m, 80, 1, "bdr-disc");          /* border-style solid -> dashed (allow-discrete) */
    add_el(&m, 81, 1, "bdr-norm");          /* border-style solid -> dashed (normal) */
    add_el(&m, 90, 1, "inherit-parent");    /* parent @starting-style color inherited by child */
    add_el(&m, 91, 90, "inherit-child");
    add_el(&m, 95, 1, "delay-pos");         /* positive delay + @starting-style */
    add_el(&m, 96, 1, "delay-neg");         /* negative delay + @starting-style */

    LpNativeFrame *frame = NULL;
    LpNativeFrameRequest req = {
        .host_epoch = { 1, 1, 1 },
        .mirror = &m,
        .stylesheet = styles,
        .viewport = vp,
        .interaction = &inter,
        .sample_time_ms = 0,
        .motion_policy = LP_NATIVE_MOTION_LIVE
    };

    /* Frame 0 (t=0): initial mount @starting-style active */
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_animations_running(frame));
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    assert(n10 != NULL);
    assert(nearf(n10->visual.opacity, 0.0f, 1e-3f));
    assert(nearf(n10->visual.ty, 20.0f, 1e-2f));
    assert(col_r(n10->visual.background_color) == 239 && col_g(n10->visual.background_color) == 68); /* #ef4444 */
    /* Immutable computed style target is final value */
    assert(nearf(n10->style.opacity, 1.0f, 1e-4f));

    /* Parent starting-style inheritance at t=0: child color starts at parent's starting color #ef4444 */
    const LpLayoutNode *n91 = lp_native_frame_find(frame, 91);
    assert(n91 != NULL);
    assert(col_r(n91->visual.color) == 239 && col_g(n91->visual.color) == 68 && col_b(n91->visual.color) == 68);

    /* Positive delay (100ms) holds starting opacity=0 at t=0; negative delay (-100ms of 200ms) starts at opacity=0.5 */
    const LpLayoutNode *n95 = lp_native_frame_find(frame, 95);
    const LpLayoutNode *n96 = lp_native_frame_find(frame, 96);
    assert(n95 && nearf(n95->visual.opacity, 0.0f, 1e-3f));
    assert(n96 && nearf(n96->visual.opacity, 0.5f, 1e-2f));

    /* Record initial sibling y positions */
    const LpLayoutNode *n30_0 = lp_native_frame_find(frame, 30);
    const LpLayoutNode *n31_0 = lp_native_frame_find(frame, 31);
    const LpLayoutNode *n40_0 = lp_native_frame_find(frame, 40);
    const LpLayoutNode *n41_0 = lp_native_frame_find(frame, 41);
    assert(n30_0 && n31_0 && n40_0 && n41_0);
    assert(n30_0->laid_out && nearf(n30_0->height, 40.0f, 0.5f));
    float y31_open = n31_0->y;
    float y41_open = n41_0->y;

    /* Frame 1 (t=100): midpoint of 200ms entry transitions */
    req.sample_time_ms = 100;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->visual.opacity, 0.5f, 1e-2f));
    assert(nearf(n10->visual.ty, 10.0f, 0.2f));
    n91 = lp_native_frame_find(frame, 91);
    /* Midpoint between #ef4444 (239,68,68) and #22c55e (34,197,94) -> ~(136,132,81) */
    assert(abs(col_r(n91->visual.color) - 136) <= 2);
    assert(abs(col_g(n91->visual.color) - 132) <= 2);
    /* Positive delay (100ms) is still at 0 at t=100; negative delay (-100ms of 200ms) finished at 1.0 */
    n95 = lp_native_frame_find(frame, 95);
    n96 = lp_native_frame_find(frame, 96);
    assert(nearf(n95->visual.opacity, 0.0f, 1e-3f));
    assert(nearf(n96->visual.opacity, 1.0f, 1e-3f));

    /* Frame 2 (t=200): initial entries finish (delay-pos at 0.5) */
    req.sample_time_ms = 200;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->visual.opacity, 1.0f, 1e-3f));
    assert(nearf(n10->visual.ty, 0.0f, 1e-2f));
    n95 = lp_native_frame_find(frame, 95);
    assert(nearf(n95->visual.opacity, 0.5f, 1e-2f));

    /* Frame 3 (t=400): everything settled; now trigger mutations! */
    req.sample_time_ms = 400;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    assert(!lp_native_frame_animations_running(frame));

    /* Mutate at t=500:
     * - #20: display: none -> block (should trigger @starting-style entry)
     * - #30: display: block -> none (allow-discrete, 200ms) + opacity: 1 -> 0
     * - #40: display: block -> none (normal, 200ms) -> snaps to none immediately
     * - #50: display: block -> flex (allow-discrete, 200ms) -> flips at p=0.5 (t=600)
     * - #60: display: block -> flex (normal, 200ms) -> flips immediately
     * - #70: visibility: visible -> hidden (normal, 200ms) -> stays visible until p=1
     * - #71: visibility: hidden -> visible (normal, 200ms) -> becomes visible immediately when p>0
     * - #80: border-style: solid -> dashed (allow-discrete, 200ms) -> flips at p=0.5
     * - #81: border-style: solid -> dashed (normal, 200ms) -> flips immediately
     * - #99: newly mounted element with @starting-style
     */
    set_cls(&m, 20, "disp-toggle");
    set_cls(&m, 30, "exit-disc is-gone");
    set_cls(&m, 40, "exit-norm is-gone");
    set_cls(&m, 50, "flip-disc is-flex");
    set_cls(&m, 60, "flip-norm is-flex");
    set_cls(&m, 70, "vis-norm is-hidden");
    set_cls(&m, 71, "vis-show");
    set_cls(&m, 80, "bdr-disc is-dashed");
    set_cls(&m, 81, "bdr-norm is-dashed");
    add_el(&m, 99, 1, "entry-box");

    LpNativeFrameReport report;
    memset(&report, 0, sizeof(report));
    req.sample_time_ms = 500;
    assert(lp_native_frame_build(engine, &req, &frame, &report, &err) == LP_NATIVE_READY);
    /* Exactly 2 honesty approximations (transition:all on #80 & #81); proves ZERO diagnostics for
     * transition-behavior:allow-discrete/display/visibility/border-style AND no duplicate diagnostics on display-exit rebuild! */
    assert(report.unresolved_css_count == 2);

    /* At t=500 (p=0.0): */
    const LpLayoutNode *n20 = lp_native_frame_find(frame, 20);
    assert(n20 && lp_layout_used_display(n20) == LP_DISP_BLOCK && n20->laid_out);
    assert(nearf(n20->visual.opacity, 0.0f, 1e-3f)); /* @starting-style triggered on display:none->block! */
    assert(nearf(n20->visual.ty, 16.0f, 1e-2f));

    const LpLayoutNode *n99 = lp_native_frame_find(frame, 99);
    assert(n99 && nearf(n99->visual.opacity, 0.0f, 1e-3f)); /* newly mounted node @starting-style! */

    /* #30 (allow-discrete exit): STILL block & laid out; #31 does NOT collapse yet; #30->style.display is immutable NONE! */
    const LpLayoutNode *n30 = lp_native_frame_find(frame, 30);
    const LpLayoutNode *n31 = lp_native_frame_find(frame, 31);
    assert(n30 && n30->style.display == LP_DISP_NONE);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && n30->laid_out);
    assert(nearf(n30->visual.opacity, 1.0f, 1e-3f));
    /* #40 (normal exit): collapsed immediately! */
    const LpLayoutNode *n40 = lp_native_frame_find(frame, 40);
    const LpLayoutNode *n41 = lp_native_frame_find(frame, 41);
    assert(n40 && lp_layout_used_display(n40) == LP_DISP_NONE && !n40->laid_out);
    /* Because #20 appeared (+40px) above #30, #31 shifted by +40; #41 lost #40 (-40px) relative to #31! */
    assert(n31 && n41);
    assert(nearf(n31->y - y31_open, 40.0f, 0.5f)); /* #20 appeared above #30, #30 stayed open! */
    assert(nearf((n41->y - n31->y) - (y41_open - y31_open), -40.0f, 0.5f)); /* #40 collapsed immediately! */

    /* #50 (allow-discrete block->flex) still block at p=0; #60 (normal) already flex! */
    const LpLayoutNode *n50 = lp_native_frame_find(frame, 50);
    const LpLayoutNode *n51 = lp_native_frame_find(frame, 51);
    const LpLayoutNode *n52 = lp_native_frame_find(frame, 52);
    const LpLayoutNode *n60 = lp_native_frame_find(frame, 60);
    const LpLayoutNode *n61 = lp_native_frame_find(frame, 61);
    const LpLayoutNode *n62 = lp_native_frame_find(frame, 62);
    assert(lp_layout_used_display(n50) == LP_DISP_BLOCK);
    assert(n52->y > n51->y + 10.0f); /* stacked vertically */
    assert(lp_layout_used_display(n60) == LP_DISP_FLEX);
    assert(nearf(n62->y, n61->y, 0.5f) && n62->x > n61->x + 10.0f); /* side by side */

    /* #70 (visible->hidden, normal) still visible; #71 (hidden->visible, normal) still hidden at p=0 */
    const LpLayoutNode *n70 = lp_native_frame_find(frame, 70);
    const LpLayoutNode *n71 = lp_native_frame_find(frame, 71);
    assert(lp_layout_used_visible(n70) == true);
    assert(lp_layout_used_visible(n71) == false);

    /* #80 (allow-discrete border-style) still solid; #81 (normal) snapped to dashed */
    const LpLayoutNode *n80 = lp_native_frame_find(frame, 80);
    const LpLayoutNode *n81 = lp_native_frame_find(frame, 81);
    assert(n80->visual.border_styles[0] == LP_BORDER_SOLID);
    assert(n81->visual.border_styles[0] == LP_BORDER_DASHED);

    /* Frame at t=550 (p=0.25) */
    req.sample_time_ms = 550;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n20 = lp_native_frame_find(frame, 20);
    assert(nearf(n20->visual.opacity, 0.25f, 1e-2f));
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 0.75f, 1e-2f));
    n50 = lp_native_frame_find(frame, 50);
    n51 = lp_native_frame_find(frame, 51);
    n52 = lp_native_frame_find(frame, 52);
    assert(lp_layout_used_display(n50) == LP_DISP_BLOCK && n52->y > n51->y + 10.0f); /* p=0.25 < 0.5 -> still block */
    n70 = lp_native_frame_find(frame, 70);
    n71 = lp_native_frame_find(frame, 71);
    assert(lp_layout_used_visible(n70) == true);  /* visible->hidden stays visible while p<1 */
    assert(lp_layout_used_visible(n71) == true);  /* hidden->visible becomes visible for p>0! */
    /* Verify hit testing respects used_visible */
    const LpLayoutNode *hit71 = lp_native_frame_hit_test(frame, n71->x + 5.0f, n71->y + 5.0f, false);
    assert(hit71 != NULL && hit71->id == 71);
    n80 = lp_native_frame_find(frame, 80);
    assert(n80->visual.border_styles[0] == LP_BORDER_SOLID); /* p=0.25 < 0.5 -> still solid */

    /* Frame at t=650 (p=0.75) */
    req.sample_time_ms = 650;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n20 = lp_native_frame_find(frame, 20);
    assert(nearf(n20->visual.opacity, 0.75f, 1e-2f));
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 0.25f, 1e-2f));
    n50 = lp_native_frame_find(frame, 50);
    n51 = lp_native_frame_find(frame, 51);
    n52 = lp_native_frame_find(frame, 52);
    assert(lp_layout_used_display(n50) == LP_DISP_FLEX); /* p=0.75 >= 0.5 -> flipped to flex! */
    assert(nearf(n52->y, n51->y, 0.5f) && n52->x > n51->x + 10.0f);
    n80 = lp_native_frame_find(frame, 80);
    assert(n80->visual.border_styles[0] == LP_BORDER_DASHED); /* p=0.75 >= 0.5 -> flipped to dashed! */

    /* Frame at t=700 (p=1.0): exit finishes, #30 disappears and #31 collapses upward! */
    req.sample_time_ms = 700;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    n31 = lp_native_frame_find(frame, 31);
    assert(lp_layout_used_display(n30) == LP_DISP_NONE && !n30->laid_out);
    assert(nearf(n31->y - y31_open, 0.0f, 0.5f)); /* +40 from #20 minus -40 from #30 = 0 delta! */
    n70 = lp_native_frame_find(frame, 70);
    assert(lp_layout_used_visible(n70) == false);
    const LpLayoutNode *hit70 = lp_native_frame_hit_test(frame, n70->x + 5.0f, n70->y + 5.0f, false);
    assert(hit70 == NULL || hit70->id != 70);
    assert(!lp_native_frame_animations_running(frame));

    /* Mid-exit cancellation test: bring #30 back to block, let it settle, start exiting, cancel at 50% */
    set_cls(&m, 30, "exit-disc");
    req.sample_time_ms = 800;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    req.sample_time_ms = 1200;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 1.0f, 1e-3f));

    set_cls(&m, 30, "exit-disc is-gone");
    req.sample_time_ms = 1300;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    req.sample_time_ms = 1400; /* 50% through exit -> opacity=0.5, used_display=BLOCK */
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 0.5f, 1e-2f));

    /* Cancel exit back to block at t=1400! Must smoothly reverse opacity from 0.5 -> 1.0 without snapping! */
    set_cls(&m, 30, "exit-disc");
    req.sample_time_ms = 1400;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 0.5f, 1e-2f));
    /* CSS Transitions L1 reversing shortening factor: interrupted at p=0.5 -> reversed duration = 200ms * 0.5 = 100ms */
    req.sample_time_ms = 1450; /* halfway back: ~0.75 */
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 0.75f, 2e-2f));
    req.sample_time_ms = 1500; /* complete back to 1.0 */
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n30 = lp_native_frame_find(frame, 30);
    assert(lp_layout_used_display(n30) == LP_DISP_BLOCK && nearf(n30->visual.opacity, 1.0f, 1e-2f));

    /* LP_NATIVE_MOTION_AT_REST must disable @starting-style & discrete transitions */
    LpNativeFrame *rest_frame = NULL;
    LpNativeFrameRequest rest_req = req;
    rest_req.host_epoch = (LpEpoch){ 99, 1, 1 };
    rest_req.sample_time_ms = 0;
    rest_req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    assert(lp_native_frame_build(engine, &rest_req, &rest_frame, NULL, &err) == LP_NATIVE_READY);
    const LpLayoutNode *r10 = lp_native_frame_find(rest_frame, 10);
    assert(r10 && nearf(r10->visual.opacity, 1.0f, 1e-4f) && nearf(r10->visual.ty, 0.0f, 1e-3f));
    assert(!lp_native_frame_animations_running(rest_frame));
    lp_native_frame_release(rest_frame);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(styles);
    lp_native_engine_release(engine);
    lp_mirror_free(&m);
    printf("  [PASS] test_motion_starting_style_and_discrete\n");
}

static void test_tailwind_v4_live(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss_path, &len);
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *engine = NULL;
    LpNativeStylesheet *styles = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);
    assert(lp_native_stylesheet_parse(bytes, len, &styles, &err) == LP_NATIVE_READY);
    free(bytes);

    assert(lp_native_stylesheet_css(styles)->has_starting_style_rules);

    LpViewport vp = lp_viewport_make(640, 480, 1, 1, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "w-64");
    add_el(&m, 10, 1, "w-32 h-10 bg-emerald-500 opacity-100 translate-y-0 starting:opacity-0 starting:translate-y-4 starting:bg-rose-500 transition-all duration-200 ease-linear transition-discrete");
    add_el(&m, 20, 1, "w-32 h-10 bg-sky-500 opacity-100 transition-all duration-200 ease-linear transition-discrete");

    LpNativeFrameReport report;
    memset(&report, 0, sizeof(report));
    LpNativeFrame *frame = NULL;
    LpNativeFrameRequest req = {
        .host_epoch = { 7, 1, 1 },
        .mirror = &m,
        .stylesheet = styles,
        .viewport = vp,
        .interaction = &inter,
        .sample_time_ms = 0,
        .motion_policy = LP_NATIVE_MOTION_LIVE
    };

    /* t=0: starting:opacity-0 + starting:translate-y-4 (16px) + starting:bg-rose-500 */
    assert(lp_native_frame_build(engine, &req, &frame, &report, &err) == LP_NATIVE_READY);
    /* Exactly 2 honesty approximations from transition-all on #10 and #20; 0 from starting:* or transition-discrete */
    assert(report.unresolved_css_count == 2);
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    assert(n10 && nearf(n10->visual.opacity, 0.0f, 1e-3f));
    assert(nearf(n10->visual.ty, 16.0f, 0.5f));
    /* rose-500 is reddish (r > 200, g < 100) */
    assert(col_r(n10->visual.background_color) > 200 && col_g(n10->visual.background_color) < 100);

    /* t=100 (50%): opacity ~0.5, ty ~8px */
    req.sample_time_ms = 100;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->visual.opacity, 0.5f, 2e-2f));
    assert(nearf(n10->visual.ty, 8.0f, 0.5f));

    /* t=200 (100%): opacity 1.0, ty 0, emerald-500 (g > 150, r < 60) */
    req.sample_time_ms = 200;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->visual.opacity, 1.0f, 1e-3f));
    assert(nearf(n10->visual.ty, 0.0f, 1e-2f));
    assert(col_g(n10->visual.background_color) > 150 && col_r(n10->visual.background_color) < 60);

    /* Toggle #20 to hidden + opacity-0 with transition-discrete -> stays block at t=300 (50%) */
    set_cls(&m, 20, "w-32 h-10 bg-sky-500 hidden opacity-0 transition-all duration-200 ease-linear transition-discrete");
    req.sample_time_ms = 200;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    req.sample_time_ms = 300;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpLayoutNode *n20 = lp_native_frame_find(frame, 20);
    assert(n20 && lp_layout_used_display(n20) == LP_DISP_BLOCK && nearf(n20->visual.opacity, 0.5f, 2e-2f));
    req.sample_time_ms = 400;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    n20 = lp_native_frame_find(frame, 20);
    assert(n20 && lp_layout_used_display(n20) == LP_DISP_NONE && !n20->laid_out);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(styles);
    lp_native_engine_release(engine);
    lp_mirror_free(&m);
    printf("  [PASS] test_tailwind_v4_live\n");
}

int main(int argc, char **argv) {
    assert(argc == 4);
    printf("=== M8l @starting-style + transition-behavior: allow-discrete C11 Tests ===\n");
    test_binary_flags_and_fail_closed(argv[1], argv[2]);
    test_cascade_and_supports(argv[1]);
    test_motion_starting_style_and_discrete(argv[1]);
    test_tailwind_v4_live(argv[3]);
    printf("ALL M8L TESTS PASSED!\n");
    return 0;
}
