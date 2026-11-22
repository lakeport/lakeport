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

static bool nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static bool is_in_host_tree(const LpLayoutNode *root, const LpLayoutNode *target) {
    if (!root || !target) return false;
    if (root == target) return true;
    for (size_t i = 0; i < root->host_child_count; i++) {
        if (is_in_host_tree(root->host_children[i], target)) return true;
    }
    return false;
}

static bool is_rendered(const LpNativeFrame *frame, const LpLayoutNode *target) {
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    if (!doc || !target) return false;
    if (is_in_host_tree(doc->root, target)) return true;
    for (size_t i = 0; i < doc->fixed_count; i++) {
        if (is_in_host_tree(doc->fixed_layer[i], target)) return true;
    }
    return false;
}

static LpNativeFrame *build_frame_checked(LpNativeEngine *engine, LpNativeStylesheet *styles,
                                          const LpViewMirror *m, float vw, float vh,
                                          uint32_t *out_unresolved) {
    LpViewport vp = lp_viewport_make(vw, vh, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport report;
    memset(&report, 0, sizeof(report));
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeFrameRequest req = {
        .host_epoch = { 10, 1, 1 },
        .mirror = m,
        .stylesheet = styles,
        .viewport = vp,
        .interaction = &inter,
        .sample_time_ms = 0,
        .motion_policy = LP_NATIVE_MOTION_AT_REST
    };
    LpNativeStatus st = lp_native_frame_build(engine, &req, &frame, &report, &err);
    assert(st == LP_NATIVE_READY);
    assert(frame != NULL);
    if (out_unresolved) *out_unresolved = report.unresolved_css_count;
    return frame;
}

static void test_supports_and_cascade_validation(void) {
    assert(lpcss_supports_declaration("anchor-name", "--a") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-name", "--a, --b") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-name", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-name", "--a --b") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("anchor-name", "foo") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("anchor-scope", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-scope", "all") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-scope", "--a, --b") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("anchor-scope", "foo") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-anchor", "auto") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-anchor", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-anchor", "--hero") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-anchor", "hero") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-area", "top") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-area", "top left") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-area", "bottom span-right") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-area", "block-start inline-end") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-area", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-area", "top bottom") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("position-area", "top inline-start") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-try-fallbacks", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-fallbacks", "flip-block") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-fallbacks", "flip-block flip-inline, bottom span-right") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-fallbacks", "flip-block flip-block") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-try-order", "normal") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-order", "most-height") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-order", "most-width") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-order", "most-block-size") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-order", "most-inline-size") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try-order", "most-bogus") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-try", "most-height flip-block, bottom") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try", "flip-inline") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-try", "bogus") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("position-visibility", "always") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-visibility", "anchors-visible") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-visibility", "anchors-valid no-overflow") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("position-visibility", "always no-overflow") == LP_SUPPORTS_FALSE);

    assert(lpcss_supports_declaration("justify-self", "anchor-center") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("align-self", "anchor-center") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("place-self", "anchor-center") == LP_SUPPORTS_TRUE);

    assert(lpcss_supports_declaration("top", "anchor(bottom)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("top", "anchor(--a bottom, 12px)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("top", "anchor(bottom --a)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("left", "anchor(top, 25px)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("top", "calc(anchor(bottom) + 8px)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("inset", "anchor(bottom) auto auto anchor(left)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("width", "anchor(right)") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("width", "anchor-size(width)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("width", "anchor-size(--a)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("height", "calc(anchor-size(--a width) * 0.5 + 4px)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("margin-left", "anchor-size(width)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("padding-left", "anchor-size(width)") == LP_SUPPORTS_FALSE);

    printf("  [PASS] @supports & syntax validation\n");
}

static void test_anchor_and_anchor_size(LpNativeEngine *engine, LpNativeStylesheet *styles) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "stage");
    add_el(&m, 2, 1, "anc");
    add_el(&m, 3, 1, "t-basic");
    add_el(&m, 4, 1, "t-calc");
    add_el(&m, 5, 1, "t-pct");
    add_el(&m, 6, 1, "t-inout");
    add_el(&m, 7, 1, "t-order");
    add_el(&m, 8, 1, "t-fb-miss");
    add_el(&m, 9, 1, "t-fb-axis");
    add_el(&m, 10, 1, "t-size");
    add_el(&m, 11, 1, "t-size-cross");
    add_el(&m, 12, 1, "t-size-margin");

    uint32_t unres = 0;
    LpNativeFrame *frame = build_frame_checked(engine, styles, &m, 600.0f, 400.0f, &unres);
    assert(unres == 0);

    const LpLayoutNode *st = lp_native_frame_find(frame, 1);
    const LpLayoutNode *a  = lp_native_frame_find(frame, 2);
    assert(st && a);
    assert(nearf(a->abs_x - st->abs_x, 100.0f, 0.5f));
    assert(nearf(a->abs_y - st->abs_y, 80.0f, 0.5f));
    assert(nearf(a->width, 80.0f, 0.5f));
    assert(nearf(a->height, 40.0f, 0.5f));

    const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
    assert(nearf(n3->x, 100.0f, 0.5f) && nearf(n3->y, 120.0f, 0.5f));

    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    assert(nearf(n4->x, 186.0f, 0.5f) && nearf(n4->y, 128.0f, 0.5f));

    const LpLayoutNode *n5 = lp_native_frame_find(frame, 5);
    assert(nearf(n5->x, 120.0f, 0.5f) && nearf(n5->y, 100.0f, 0.5f));

    const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
    assert(nearf(n6->x, 130.0f, 0.5f) && nearf(n6->y, 60.0f, 0.5f));

    const LpLayoutNode *n7 = lp_native_frame_find(frame, 7);
    assert(nearf(n7->x, 140.0f, 0.5f) && nearf(n7->y, 120.0f, 0.5f));

    const LpLayoutNode *n8 = lp_native_frame_find(frame, 8);
    assert(nearf(n8->x, 25.0f, 0.5f) && nearf(n8->y, 15.0f, 0.5f));

    const LpLayoutNode *n9 = lp_native_frame_find(frame, 9);
    assert(nearf(n9->x, 33.0f, 0.5f) && nearf(n9->y, 44.0f, 0.5f));

    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->width, 80.0f, 0.5f) && nearf(n10->height, 40.0f, 0.5f));

    const LpLayoutNode *n11 = lp_native_frame_find(frame, 11);
    assert(nearf(n11->width, 80.0f, 0.5f) && nearf(n11->height, 80.0f, 0.5f));

    const LpLayoutNode *n12 = lp_native_frame_find(frame, 12);
    assert(nearf(n12->x, 50.0f, 0.5f));

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    printf("  [PASS] anchor() & anchor-size() geometry\n");
}

static void test_position_area_and_anchor_center(LpNativeEngine *engine, LpNativeStylesheet *styles) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 100, -1, "root");
    add_el(&m, 1, 100, "stage");
    add_el(&m, 2, 1, "anc");
    add_el(&m, 3, 1, "pa-top");
    add_el(&m, 4, 1, "pa-top-left");
    add_el(&m, 5, 1, "pa-bot-right");
    add_el(&m, 6, 1, "pa-bot-span-r");
    add_el(&m, 7, 1, "pa-top-span-l");
    add_el(&m, 8, 1, "pa-center");
    add_el(&m, 9, 1, "pa-spanall-r");
    add_el(&m, 10, 1, "ac-both");

    add_el(&m, 11, 100, "stage-clamp");
    add_el(&m, 12, 11, "anc-edge");
    add_el(&m, 13, 11, "ac-clamped");
    add_el(&m, 14, 11, "ac-oversized");

    add_el(&m, 15, 100, "stage-rtl");
    add_el(&m, 16, 15, "anc-rtl");
    add_el(&m, 17, 15, "pa-rtl-start");

    uint32_t unres = 0;
    LpNativeFrame *frame = build_frame_checked(engine, styles, &m, 600.0f, 800.0f, &unres);
    assert(unres == 0);

    const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
    assert(nearf(n3->x, 115.0f, 0.5f) && nearf(n3->y, 60.0f, 0.5f));
    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    assert(nearf(n4->x, 50.0f, 0.5f) && nearf(n4->y, 60.0f, 0.5f));
    const LpLayoutNode *n5 = lp_native_frame_find(frame, 5);
    assert(nearf(n5->x, 180.0f, 0.5f) && nearf(n5->y, 120.0f, 0.5f));
    const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
    assert(nearf(n6->x, 100.0f, 0.5f) && nearf(n6->y, 120.0f, 0.5f));
    const LpLayoutNode *n7 = lp_native_frame_find(frame, 7);
    assert(nearf(n7->x, 130.0f, 0.5f) && nearf(n7->y, 60.0f, 0.5f));
    const LpLayoutNode *n8 = lp_native_frame_find(frame, 8);
    assert(nearf(n8->x, 115.0f, 0.5f) && nearf(n8->y, 90.0f, 0.5f));
    const LpLayoutNode *n9 = lp_native_frame_find(frame, 9);
    assert(nearf(n9->x, 180.0f, 0.5f) && nearf(n9->y, 90.0f, 0.5f));
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    assert(nearf(n10->x, 115.0f, 0.5f) && nearf(n10->y, 90.0f, 0.5f));

    const LpLayoutNode *n13 = lp_native_frame_find(frame, 13);
    const LpLayoutNode *n14 = lp_native_frame_find(frame, 14);
    assert(nearf(n13->x, 0.0f, 0.5f));
    assert(nearf(n14->x, -100.0f, 0.5f));

    const LpLayoutNode *n17 = lp_native_frame_find(frame, 17);
    assert(nearf(n17->x, 180.0f, 0.5f) && nearf(n17->y, 90.0f, 0.5f));

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    printf("  [PASS] position-area & anchor-center clamping + RTL\n");
}

static void test_try_fallbacks_order_and_visibility(LpNativeEngine *engine, LpNativeStylesheet *styles) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 100, -1, "root");

    add_el(&m, 1, 100, "stage-fb");
    add_el(&m, 2, 1, "anc-bot");
    add_el(&m, 3, 1, "fb-block");
    add_el(&m, 4, 1, "fb-calc");
    add_el(&m, 5, 1, "fb-pa-list");

    add_el(&m, 6, 100, "stage-fi");
    add_el(&m, 7, 6, "anc-right");
    add_el(&m, 8, 6, "fb-inline");
    add_el(&m, 9, 6, "fb-start");

    add_el(&m, 10, 100, "stage-ord");
    add_el(&m, 11, 10, "anc-high");
    add_el(&m, 12, 10, "fb-most-h");

    add_el(&m, 13, 100, "stage-vis");
    add_el(&m, 14, 13, "anc-tiny");
    add_el(&m, 15, 13, "vis-no-ov");
    add_el(&m, 16, 13, "vis-valid");
    add_el(&m, 17, 13, "anc-hid");
    add_el(&m, 18, 13, "vis-ah");
    add_el(&m, 19, 13, "clip-box");
    add_el(&m, 20, 19, "anc-off");
    add_el(&m, 21, 13, "vis-clip");
    add_el(&m, 22, 13, "vis-ok");

    uint32_t unres = 0;
    LpNativeFrame *frame = build_frame_checked(engine, styles, &m, 600.0f, 1000.0f, &unres);
    assert(unres == 0);

    const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
    assert(nearf(n3->y, 110.0f, 0.5f));
    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    assert(nearf(n4->y, 112.0f, 0.5f));
    const LpLayoutNode *n5 = lp_native_frame_find(frame, 5);
    assert(nearf(n5->y, 120.0f, 0.5f));

    const LpLayoutNode *n8 = lp_native_frame_find(frame, 8);
    assert(nearf(n8->x, 190.0f, 0.5f));
    const LpLayoutNode *n9 = lp_native_frame_find(frame, 9);
    assert(nearf(n9->y, 120.0f, 0.5f));
    assert(nearf(n9->width, 30.0f, 0.5f) && nearf(n9->height, 60.0f, 0.5f));

    const LpLayoutNode *n12 = lp_native_frame_find(frame, 12);
    assert(nearf(n12->y, 80.0f, 0.5f));

    const LpLayoutNode *n15 = lp_native_frame_find(frame, 15);
    const LpLayoutNode *n16 = lp_native_frame_find(frame, 16);
    const LpLayoutNode *n18 = lp_native_frame_find(frame, 18);
    const LpLayoutNode *n21 = lp_native_frame_find(frame, 21);
    const LpLayoutNode *n22 = lp_native_frame_find(frame, 22);
    assert(n15 && n15->style.visible && !is_rendered(frame, n15));
    assert(n16 && n16->style.visible && !is_rendered(frame, n16));
    assert(n18 && n18->style.visible && !is_rendered(frame, n18));
    assert(n21 && n21->style.visible && !is_rendered(frame, n21));
    assert(n22 && n22->style.visible && is_rendered(frame, n22));

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    printf("  [PASS] position-try-fallbacks, position-try-order, position-visibility\n");
}

static void test_scoping_ordering_chaining_and_wide_kw(LpNativeEngine *engine, LpNativeStylesheet *styles) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 100, -1, "root");

    add_el(&m, 1, 100, "stage-scope");
    add_el(&m, 2, 1, "card-scoped");
    add_el(&m, 3, 2, "sc-anc-1");
    add_el(&m, 4, 2, "sc-tip");
    add_el(&m, 5, 1, "card-scoped");
    add_el(&m, 6, 5, "sc-anc-2");
    add_el(&m, 7, 5, "sc-tip");

    add_el(&m, 8, 100, "stage-misc");
    add_el(&m, 9, 8, "tip-before-sib");
    add_el(&m, 10, 8, "anc-dup-1");
    add_el(&m, 11, 8, "anc-dup-2");
    add_el(&m, 12, 8, "tip-dup");
    add_el(&m, 13, 8, "anc-multi");
    add_el(&m, 14, 8, "tip-m2");
    add_el(&m, 15, 8, "tip-chain");
    add_el(&m, 16, 8, "tip-wide-reset");

    uint32_t unres = 0;
    LpNativeFrame *frame = build_frame_checked(engine, styles, &m, 600.0f, 800.0f, &unres);
    assert(unres == 0);

    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    const LpLayoutNode *n7 = lp_native_frame_find(frame, 7);
    assert(nearf(n4->x, 20.0f, 0.5f));
    assert(nearf(n7->x, 140.0f, 0.5f));

    const LpLayoutNode *n9 = lp_native_frame_find(frame, 9);
    const LpLayoutNode *n12 = lp_native_frame_find(frame, 12);
    assert(nearf(n9->x, 130.0f, 0.5f));
    assert(nearf(n12->x, 90.0f, 0.5f));

    const LpLayoutNode *n13 = lp_native_frame_find(frame, 13);
    const LpLayoutNode *n14 = lp_native_frame_find(frame, 14);
    const LpLayoutNode *n15 = lp_native_frame_find(frame, 15);
    assert(nearf(n13->x, 20.0f, 0.5f));
    assert(nearf(n14->x, 80.0f, 0.5f) && nearf(n14->y, n13->y, 0.5f));
    assert(nearf(n15->x, 120.0f, 0.5f) && nearf(n15->y, n14->y + 20.0f, 0.5f));

    const LpLayoutNode *n16 = lp_native_frame_find(frame, 16);
    assert(!n16->style.anchor_props || n16->style.anchor_props->exprs[LP_ANC_EXPR_TOP] == NULL);

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    printf("  [PASS] anchor-scope, duplicate/multi-name, later sibling, OOF chaining, wide keywords\n");
}

static void test_live_tailwind_v4(LpNativeEngine *engine, const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss_path, &len);
    LpNativeStylesheet *styles = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_stylesheet_parse(bytes, len, &styles, &err) == LP_NATIVE_READY);
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "relative flow-root w-[300px] h-[200px]");
    add_el(&m, 2, 1, "ml-[100px] mt-[80px] w-[80px] h-[40px] [anchor-name:--tw-btn]");
    add_el(&m, 3, 1, "absolute [position-anchor:--tw-btn] [position-area:bottom_span-right] [position-try-fallbacks:flip-block,flip-inline] [position-visibility:no-overflow] w-[anchor-size(width)] h-[24px]");
    add_el(&m, 4, 1, "absolute [position-anchor:--tw-btn] top-[anchor(bottom)] left-[calc(anchor(right)+8px)] w-[50px] h-[20px]");

    uint32_t unres = 0;
    LpNativeFrame *frame = build_frame_checked(engine, styles, &m, 600.0f, 400.0f, &unres);
    assert(unres == 0);

    const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    assert(n3 && n4);
    assert(nearf(n3->x, 100.0f, 0.5f) && nearf(n3->y, 120.0f, 0.5f));
    assert(nearf(n3->width, 80.0f, 0.5f) && nearf(n3->height, 24.0f, 0.5f));
    assert(nearf(n4->x, 188.0f, 0.5f) && nearf(n4->y, 120.0f, 0.5f));

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(styles);
    printf("  [PASS] live Tailwind CSS v4.3.5 anchor utilities (0 diagnostics)\n");
}

int main(int argc, char **argv) {
    assert(argc >= 3);
    test_supports_and_cascade_validation();

    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    size_t len = 0;
    uint8_t *bytes = read_file_bytes(argv[1], &len);
    LpNativeStylesheet *styles = NULL;
    assert(lp_native_stylesheet_parse(bytes, len, &styles, &err) == LP_NATIVE_READY);
    free(bytes);

    test_anchor_and_anchor_size(engine, styles);
    test_position_area_and_anchor_center(engine, styles);
    test_try_fallbacks_order_and_visibility(engine, styles);
    test_scoping_ordering_chaining_and_wide_kw(engine, styles);
    lp_native_stylesheet_release(styles);

    test_live_tailwind_v4(engine, argv[2]);
    lp_native_engine_release(engine);

    printf("ALL_M8M_ANCHOR_TESTS_PASS\n");
    return 0;
}
