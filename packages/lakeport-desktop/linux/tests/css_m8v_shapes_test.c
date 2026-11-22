/*
 * M8v CSS Shapes Level 1 (shape-outside, shape-margin, shape-image-threshold)
 * Unit + Geometry Oracle + Cascade + Layout + Live Tailwind CSS v4.3.5 Suite.
 */
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#include "layout_canonical_fixture.h"

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, fmt, ...) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: " fmt "\n", __FILE__, __LINE__, ##__VA_ARGS__); } \
} while (0)

#define CHECK_NEAR(actual, expect, tol, label) do { \
    double _a = (double)(actual), _e = (double)(expect), _t = (double)(tol); \
    if (isfinite(_a) && fabs(_a - _e) <= _t) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s got %.3f expected %.3f (tol %.3f)\n", \
                           __FILE__, __LINE__, (label), _a, _e, _t); } \
} while (0)

static void add_box(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, "", cls ? cls : "");
}

static void add_txt(LpViewMirror *m, uint32_t id, int64_t parent, const char *text) {
    lc_add(m, LC_TEXT, id, parent, text ? text : "", "");
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    *out_len = n;
    return buf;
}

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = px * 0.8f;
    out->descent_css_px = px * 0.2f;
    return LP_NATIVE_READY;
}

/* Deterministic monospace wrapping measurer (char_w = 0.5 * font_size) */
static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    float cw = px * 0.5f;
    float glyph_h = px; /* ascent (0.8*px) + descent (0.2*px); native_text.c adds 2*half_lead */
    const char *s = req->text.data ? (const char *)req->text.data : "";
    size_t len = req->text.length;
    float maxw = req->max_width_css_px;
    if (!isfinite(maxw) || maxw <= 0.0f) {
        out->logical_width_css_px = (float)len * cw;
        out->logical_height_css_px = glyph_h;
        out->last_line_width_css_px = out->logical_width_css_px;
        out->lines = 1;
        return LP_NATIVE_READY;
    }
    int lines = 1;
    float cur_w = 0.0f, widest = 0.0f;
    size_t i = 0;
    while (i < len) {
        while (i < len && s[i] == ' ') i++;
        if (i >= len) break;
        size_t ws = i;
        while (i < len && s[i] != ' ') i++;
        float ww = (float)(i - ws) * cw;
        float sp = cur_w > 0.0f ? cw : 0.0f;
        if (cur_w > 0.0f && cur_w + sp + ww > maxw + 0.01f) {
            if (cur_w > widest) widest = cur_w;
            lines++;
            cur_w = ww;
        } else {
            cur_w += sp + ww;
        }
    }
    if (cur_w > widest) widest = cur_w;
    out->logical_width_css_px = widest;
    out->logical_height_css_px = (float)lines * glyph_h;
    out->last_line_width_css_px = cur_w;
    out->lines = lines;
    return LP_NATIVE_READY;
}

static LpTextMeasurer *make_mock_measurer(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
}

static bool build_doc_w(LpStyledDocument *doc, const LpViewMirror *m, const LpCssStylesheet *sh,
                        LpTextMeasurer *tm, float vw, LpNativeFrameReport *out_rep) {
    LpViewport vp = lp_viewport_make(vw, 900.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeError err;
    memset(out_rep, 0, sizeof(*out_rep));
    memset(&err, 0, sizeof(err));
    lp_styled_doc_init(doc);
    LpNativeStatus st = lp_styled_doc_build_checked(doc, m, sh, tm, vp, &inter,
                                                    NULL, 0,
                                                    NULL, false, out_rep, &err);
    CHECK(st == LP_NATIVE_READY, "doc build ready (got %d: %s)", (int)st, err.message);
    return st == LP_NATIVE_READY;
}

/* ---- 1. Pure Geometry Engine vs Chrome 159 Empirical Ground Truth ---------------------------- */

static void test_pure_shape_geometry(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "stage");
    add_box(&m, 2, 1, "g-circle-default");
    add_box(&m, 3, 1, "g-circle-bb");
    add_box(&m, 4, 1, "g-tri-sm20");
    add_box(&m, 5, 1, "g-tri-bb-sm20");
    add_box(&m, 6, 1, "g-box-content");
    add_box(&m, 7, 1, "g-box-padding");
    add_box(&m, 8, 1, "g-box-border");
    add_box(&m, 9, 1, "g-box-margin");
    add_box(&m, 10, 1, "g-inset-top40");
    add_box(&m, 11, 1, "g-grad-half");
    add_box(&m, 12, 1, "g-grad-thr1");
    add_box(&m, 13, 1, "g-path-tri");

    LpStyledDocument doc;
    LpNativeFrameReport rep;
    if (!build_doc_w(&doc, &m, sh, tm, 640.0f, &rep)) {
        lp_mirror_free(&m);
        return;
    }
    CHECK(rep.diagnostic_count == 0, "pure geometry sheet has 0 diagnostics (got %zu)", rep.diagnostic_count);

    /* (a) circle(50%) default ref box = margin-box: 100x100 + margin:20px => 140x140 circle r=70 */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 2);
        CHECK(n && lp_shape_outside_is_active(n->style.shape_outside), "g-circle-default active");
        CHECK(n->style.shape_outside->ref_box == LP_CLIP_BOX_MARGIN, "circle default ref_box is margin-box");
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100,
                                   .margin_top = 20, .margin_right = 20, .margin_bottom = 20, .margin_left = 20 };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "circle default shape built");
        float x0 = 0, x1 = 0;
        CHECK(lp_float_shape_band_x(fs, 0.0f, 20.0f, &x0, &x1), "circle row 0..20 hits");
        CHECK_NEAR(x1, 118.99f, 0.25f, "circle default row 0..20 x1 (Chrome=119.0)");
        CHECK(lp_float_shape_band_x(fs, 60.0f, 80.0f, &x0, &x1), "circle equator hits");
        CHECK_NEAR(x0, 0.0f, 0.1f, "circle equator x0");
        CHECK_NEAR(x1, 140.0f, 0.1f, "circle equator x1");
        lp_float_shape_free(fs);
    }

    /* (b) circle(50%) border-box: 100x100 + margin:20px => circle center (70,70), r=50; row [0,20] misses! */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 3);
        CHECK(n && n->style.shape_outside && n->style.shape_outside->ref_box == LP_CLIP_BOX_BORDER,
              "g-circle-bb ref_box is border-box");
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100,
                                   .margin_top = 20, .margin_right = 20, .margin_bottom = 20, .margin_left = 20 };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "circle border-box built");
        float x0 = 0, x1 = 0;
        CHECK(!lp_float_shape_band_x(fs, 0.0f, 19.5f, &x0, &x1), "circle border-box top margin misses");
        CHECK(lp_float_shape_band_x(fs, 60.0f, 80.0f, &x0, &x1), "circle border-box equator hits");
        CHECK_NEAR(x0, 20.0f, 0.1f, "circle border-box equator x0");
        CHECK_NEAR(x1, 120.0f, 0.1f, "circle border-box equator x1");
        lp_float_shape_free(fs);
    }

    /* (c) polygon(0 0, 100% 0, 0 100%) + shape-margin: 20px on 100x100 (Chrome 159: 88.3, 68.3, 48.3) */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 4);
        CHECK(n && lp_shape_outside_is_active(n->style.shape_outside), "g-tri-sm20 active");
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100, .shape_margin_px = 20.0f };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "tri sm20 built");
        float x0 = 0, x1 = 0;
        CHECK(lp_float_shape_band_x(fs, 40.0f, 60.0f, &x0, &x1), "tri sm20 [40,60]");
        CHECK_NEAR(x1, 88.28f, 0.25f, "tri sm20 [40,60] x1 (Chrome=88.3)");
        CHECK(lp_float_shape_band_x(fs, 60.0f, 80.0f, &x0, &x1), "tri sm20 [60,80]");
        CHECK_NEAR(x1, 68.28f, 0.25f, "tri sm20 [60,80] x1 (Chrome=68.3)");
        CHECK(lp_float_shape_band_x(fs, 80.0f, 100.0f, &x0, &x1), "tri sm20 [80,100]");
        CHECK_NEAR(x1, 48.28f, 0.25f, "tri sm20 [80,100] x1 (Chrome=48.3)");
        lp_float_shape_free(fs);
    }

    /* (d) polygon(0 0, 100% 0, 0 100%) border-box + margin:30px + shape-margin:20px
     * Chrome 159 exact rows [0..20]=147.3, [20..40]=150.0, [40..60]=147.3, [60..80]=128.3 */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 5);
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100,
                                   .margin_top = 30, .margin_right = 30, .margin_bottom = 30, .margin_left = 30,
                                   .shape_margin_px = 20.0f };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "tri bb m30 sm20 built");
        float x0 = 0, x1 = 0;
        CHECK(lp_float_shape_band_x(fs, 0.0f, 20.0f, &x0, &x1), "tri bb [0,20]");
        CHECK_NEAR(x1, 147.32f, 0.3f, "tri bb [0,20] x1 (Chrome=147.3)");
        CHECK(lp_float_shape_band_x(fs, 20.0f, 40.0f, &x0, &x1), "tri bb [20,40]");
        CHECK_NEAR(x1, 150.0f, 0.2f, "tri bb [20,40] x1 (Chrome=150.0)");
        CHECK(lp_float_shape_band_x(fs, 40.0f, 60.0f, &x0, &x1), "tri bb [40,60]");
        CHECK_NEAR(x1, 147.32f, 0.3f, "tri bb [40,60] x1 (Chrome=147.3)");
        CHECK(lp_float_shape_band_x(fs, 60.0f, 80.0f, &x0, &x1), "tri bb [60,80]");
        CHECK_NEAR(x1, 128.28f, 0.3f, "tri bb [60,80] x1 (Chrome=128.3)");
        lp_float_shape_free(fs);
    }

    /* (e) <shape-box> with border-radius:40px (100x100 border-box, border:10, pad:10, margin:20) */
    {
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100,
                                   .margin_top = 20, .margin_right = 20, .margin_bottom = 20, .margin_left = 20,
                                   .border_top = 10, .border_right = 10, .border_bottom = 10, .border_left = 10,
                                   .padding_top = 10, .padding_right = 10, .padding_bottom = 10, .padding_left = 10,
                                   .radii = { 40, 40, 40, 40 } };
        float x0 = 0, x1 = 0;

        LpFloatShape *fc = lp_float_shape_build(lp_styled_doc_find_by_id(&doc, 6)->style.shape_outside, &sm);
        CHECK(fc && !lp_float_shape_band_x(fc, 0.0f, 40.0f, &x0, &x1), "content-box misses [0,40]");
        CHECK(lp_float_shape_band_x(fc, 40.0f, 60.0f, &x0, &x1), "content-box hits [40,60]");
        CHECK_NEAR(x1, 98.28f, 0.5f, "content-box br40 [40,60] x1");
        lp_float_shape_free(fc);

        LpFloatShape *fp = lp_float_shape_build(lp_styled_doc_find_by_id(&doc, 7)->style.shape_outside, &sm);
        CHECK(fp && lp_float_shape_band_x(fp, 20.0f, 40.0f, &x0, &x1), "padding-box hits [20,40]");
        CHECK_NEAR(x1, 96.46f, 0.5f, "padding-box br40 [20,40] x1 (Chrome=76.5+20)");
        lp_float_shape_free(fp);

        LpFloatShape *fb = lp_float_shape_build(lp_styled_doc_find_by_id(&doc, 8)->style.shape_outside, &sm);
        CHECK(fb && lp_float_shape_band_x(fb, 20.0f, 40.0f, &x0, &x1), "border-box hits [20,40]");
        CHECK_NEAR(x1, 114.64f, 0.5f, "border-box br40 [20,40] x1 (Chrome=94.6+20)");
        lp_float_shape_free(fb);

        LpFloatShape *fm_s = lp_float_shape_build(lp_styled_doc_find_by_id(&doc, 9)->style.shape_outside, &sm);
        CHECK(fm_s && lp_float_shape_band_x(fm_s, 0.0f, 20.0f, &x0, &x1), "margin-box hits [0,20]");
        CHECK_NEAR(x1, 134.64f, 0.5f, "margin-box br40 [0,20] x1 (Chrome=134.6)");
        lp_float_shape_free(fm_s);
    }

    /* (f) inset(40px 0 0 0): rows [0,40] empty, rows [40,100] full width */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 10);
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100 };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "inset top40 built");
        float x0 = 0, x1 = 0;
        CHECK(!lp_float_shape_band_x(fs, 0.0f, 20.0f, &x0, &x1), "inset top40 [0,20] empty");
        CHECK(!lp_float_shape_band_x(fs, 20.0f, 39.5f, &x0, &x1), "inset top40 [20,39.5] empty");
        CHECK(lp_float_shape_band_x(fs, 40.0f, 60.0f, &x0, &x1), "inset top40 [40,60] hits");
        CHECK_NEAR(x0, 0.0f, 0.1f, "inset top40 x0");
        CHECK_NEAR(x1, 100.0f, 0.1f, "inset top40 x1");
        lp_float_shape_free(fs);
    }

    /* (g) <image> linear-gradient in content-box with padding:20px, threshold 0.5 vs 1.0 */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 11);
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100,
                                   .padding_top = 20, .padding_right = 20, .padding_bottom = 20, .padding_left = 20,
                                   .image_threshold = 0.5f };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "grad half built");
        float x0 = 0, x1 = 0;
        CHECK(!lp_float_shape_band_x(fs, 0.0f, 19.0f, &x0, &x1), "grad in content-box misses top padding");
        CHECK(lp_float_shape_band_x(fs, 30.0f, 50.0f, &x0, &x1), "grad in content-box hits middle");
        CHECK_NEAR(x0, 20.0f, 1.5f, "grad half x0=20");
        CHECK_NEAR(x1, 50.0f, 1.5f, "grad half x1=50");
        lp_float_shape_free(fs);

        const LpLayoutNode *n1 = lp_styled_doc_find_by_id(&doc, 12);
        sm.image_threshold = n1->style.shape_image_threshold;
        CHECK_NEAR(sm.image_threshold, 1.0f, 0.001f, "grad thr1 clamped to 1.0");
        LpFloatShape *fe = lp_float_shape_build(n1->style.shape_outside, &sm);
        CHECK(fe != NULL, "grad thr1 returns non-NULL empty shape");
        CHECK(!lp_float_shape_band_x(fe, 0.0f, 100.0f, &x0, &x1), "grad thr1 excludes 0px");
        lp_float_shape_free(fe);
    }

    /* (h) path("M 0 0 L 100 0 L 0 100 Z") */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 13);
        LpFloatShapeMetrics sm = { .border_w = 100, .border_h = 100 };
        LpFloatShape *fs = lp_float_shape_build(n->style.shape_outside, &sm);
        CHECK(fs != NULL, "path tri built");
        float x0 = 0, x1 = 0;
        CHECK(lp_float_shape_band_x(fs, 40.0f, 60.0f, &x0, &x1), "path tri [40,60]");
        CHECK_NEAR(x1, 60.0f, 0.5f, "path tri [40,60] x1=60");
        lp_float_shape_free(fs);
    }

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* ---- 2. Cascade, Phase-1 Non-Clobber, CSS-Wide Keywords, @supports, Clone/OOM ---------------- */

static void test_cascade_supports_and_clone(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "stage");
    add_box(&m, 2, 1, "c-init");
    add_box(&m, 3, 1, "c-box-before-shape");
    add_box(&m, 4, 1, "c-bad-nonclobber");
    add_box(&m, 5, 1, "c-thr-clamp");
    add_box(&m, 6, 1, "c-parent");
    add_box(&m, 7, 6, "c-child-default");
    add_box(&m, 8, 6, "c-child-inherit");
    add_box(&m, 9, 6, "c-child-initial");
    add_box(&m, 10, 1, "c-supports-ok");
    add_box(&m, 11, 1, "c-supports-no");
    add_box(&m, 12, 1, "c-var-calc");
    add_box(&m, 13, 1, "c-none-reset");

    LpStyledDocument doc;
    LpNativeFrameReport rep;
    if (!build_doc_w(&doc, &m, sh, tm, 640.0f, &rep)) {
        lp_mirror_free(&m);
        return;
    }

    const LpLayoutNode *n2 = lp_styled_doc_find_by_id(&doc, 2);
    CHECK(n2 && n2->style.shape_outside == NULL, "initial shape-outside is NULL");
    CHECK_NEAR(n2->style.shape_margin.px, 0.0f, 0.001f, "initial shape-margin is 0px");
    CHECK_NEAR(n2->style.shape_image_threshold, 0.0f, 0.001f, "initial shape-image-threshold is 0");

    const LpLayoutNode *n3 = lp_styled_doc_find_by_id(&doc, 3);
    CHECK(n3 && n3->style.shape_outside &&
          n3->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n3->style.shape_outside->ref_box == LP_CLIP_BOX_PADDING &&
          n3->style.shape_outside->shape.shape == LP_CLIP_SHAPE_ELLIPSE,
          "padding-box ellipse(...) parsed in reverse order");

    const LpLayoutNode *n4 = lp_styled_doc_find_by_id(&doc, 4);
    CHECK(n4 && n4->style.shape_outside &&
          n4->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n4->style.shape_outside->shape.shape == LP_CLIP_SHAPE_CIRCLE,
          "invalid shape-outside values did not clobber circle()");
    CHECK_NEAR(n4->style.shape_margin.px, 14.0f, 0.01f, "invalid shape-margin did not clobber 14px");
    CHECK_NEAR(n4->style.shape_image_threshold, 0.4f, 0.01f, "invalid threshold did not clobber 0.4");

    const LpLayoutNode *n5 = lp_styled_doc_find_by_id(&doc, 5);
    CHECK(n5 != NULL, "c-thr-clamp exists");
    CHECK_NEAR(n5->style.shape_image_threshold, 1.0f, 0.001f, "threshold 1.5 clamps to 1.0");
    CHECK_NEAR(n5->style.shape_margin.pct, 10.0f, 0.001f, "shape-margin 10pct stored as pct");

    const LpLayoutNode *n6 = lp_styled_doc_find_by_id(&doc, 6);
    const LpLayoutNode *n7 = lp_styled_doc_find_by_id(&doc, 7);
    const LpLayoutNode *n8 = lp_styled_doc_find_by_id(&doc, 8);
    const LpLayoutNode *n9 = lp_styled_doc_find_by_id(&doc, 9);
    CHECK(n6 && n6->style.shape_outside != NULL, "c-parent has shape-outside");
    CHECK(n7 && n7->style.shape_outside == NULL, "shape-outside not inherited by default");
    CHECK_NEAR(n7->style.shape_margin.px, 0.0f, 0.001f, "shape-margin not inherited by default");
    CHECK_NEAR(n7->style.shape_image_threshold, 0.0f, 0.001f, "shape-image-threshold not inherited by default");
    CHECK(n8 && n8->style.shape_outside != NULL && n8->style.shape_outside != n6->style.shape_outside,
          "shape-outside: inherit deep-copies pointer");
    CHECK_NEAR(n8->style.shape_margin.px, 18.0f, 0.01f, "shape-margin: inherit copies 18px");
    CHECK_NEAR(n8->style.shape_image_threshold, 0.65f, 0.01f, "shape-image-threshold: inherit copies 0.65");
    CHECK(n9 && n9->style.shape_outside == NULL, "shape-outside: initial resets to NULL");
    CHECK_NEAR(n9->style.shape_margin.px, 0.0f, 0.001f, "shape-margin: initial resets to 0");
    CHECK_NEAR(n9->style.shape_image_threshold, 0.0f, 0.001f, "shape-image-threshold: initial resets to 0");

    const LpLayoutNode *n10 = lp_styled_doc_find_by_id(&doc, 10);
    const LpLayoutNode *n11 = lp_styled_doc_find_by_id(&doc, 11);
    CHECK(n10 && n10->style.color == 0xFF16A34Au, "@supports valid shape rules applied");
    CHECK(n11 && n11->style.color != 0xFFDC2626u, "@supports invalid shape rules rejected");

    const LpLayoutNode *n12 = lp_styled_doc_find_by_id(&doc, 12);
    CHECK(n12 && n12->style.shape_outside &&
          n12->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n12->style.shape_outside->shape.shape == LP_CLIP_SHAPE_INSET,
          "var() shape-outside resolved to inset()");
    CHECK_NEAR(n12->style.shape_margin.px, 12.0f, 0.01f, "calc(8px + 4px) shape-margin = 12px");
    CHECK_NEAR(n12->style.shape_image_threshold, 0.5f, 0.01f, "50pct shape-image-threshold = 0.5");

    const LpLayoutNode *n13 = lp_styled_doc_find_by_id(&doc, 13);
    CHECK(n13 && n13->style.shape_outside == NULL, "shape-outside: none resets to NULL");

    LpComputedStyle cloned;
    memset(&cloned, 0, sizeof(cloned));
    CHECK(lp_computed_style_clone(&n6->style, &cloned), "lp_computed_style_clone succeeds");
    CHECK(cloned.shape_outside != NULL && cloned.shape_outside != n6->style.shape_outside,
          "cloned shape_outside is distinct heap object");
    CHECK(cloned.shape_outside->kind == n6->style.shape_outside->kind, "cloned kind matches");
    lp_computed_style_free(&cloned);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* ---- 3. Full End-to-End Layout Wrapping Tests ------------------------------------------------ */

static void collect_text_lines(const LpLayoutNode *n, float base_x, float base_y,
                               float *xs, float *ys, float *ws, size_t *cnt, size_t cap) {
    if (!n || n->style.display == LP_DISP_NONE) return;
    float ax = base_x + n->x;
    float ay = base_y + n->y;
    if (n->kind == LP_LN_TEXT && n->display_text && *n->display_text && n->width > 0.1f) {
        if (*cnt < cap) {
            xs[*cnt] = ax;
            ys[*cnt] = ay;
            ws[*cnt] = n->width;
            (*cnt)++;
        }
        return;
    }
    for (size_t i = 0; i < n->child_count; i++) {
        collect_text_lines(n->children[i], ax, ay, xs, ys, ws, cnt, cap);
    }
}

static void test_layout_wrapping(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    const char *para = "aa bb cc dd ee ff gg hh ii jj kk ll mm nn oo pp qq rr ss tt uu vv ww xx yy zz "
                       "aa bb cc dd ee ff gg hh ii jj kk ll mm nn oo pp qq rr ss tt uu vv ww xx yy zz";

    /* (a) Triangle polygon(0 0, 100% 0, 0 100%) inside container with non-BFC block sibling */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-tri");
        add_box(&m, 3, 1, "p-flow");
        add_txt(&m, 4, 3, para);

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            CHECK(rep.diagnostic_count == 0, "layout tri 0 diagnostics");
            const LpLayoutNode *p = lp_styled_doc_find_by_id(&doc, 3);
            float xs[32], ys[32], ws[32];
            size_t cnt = 0;
            collect_text_lines(p, 0, 0, xs, ys, ws, &cnt, 32);
            CHECK(cnt >= 6, "tri non-BFC block wrapped into >=6 lines (got %zu)", cnt);
            if (cnt >= 6) {
                CHECK_NEAR(xs[0], 100.0f, 1.0f, "tri row0 x=100");
                CHECK_NEAR(xs[1], 80.0f, 1.0f, "tri row1 x=80");
                CHECK_NEAR(xs[2], 60.0f, 1.0f, "tri row2 x=60");
                CHECK_NEAR(xs[3], 40.0f, 1.0f, "tri row3 x=40");
                CHECK_NEAR(xs[4], 20.0f, 1.0f, "tri row4 x=20");
                CHECK_NEAR(xs[5], 0.0f, 1.0f, "tri row5 x=0");
            }
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (b) Zero-exclusion top band: inset(40px 0 0 0) -> rows 0 & 1 at x=0, rows 2..4 at x=100, row 5 at x=0 */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-inset40");
        add_txt(&m, 3, 1, para);

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *box = lp_styled_doc_find_by_id(&doc, 1);
            float xs[32], ys[32], ws[32];
            size_t cnt = 0;
            collect_text_lines(box, 0, 0, xs, ys, ws, &cnt, 32);
            CHECK(cnt >= 6, "inset40 wrapped into >=6 lines (got %zu)", cnt);
            if (cnt >= 6) {
                CHECK_NEAR(xs[0], 0.0f, 0.5f, "inset40 row0 x=0 (above inset)");
                CHECK_NEAR(xs[1], 0.0f, 0.5f, "inset40 row1 x=0 (above inset)");
                CHECK_NEAR(xs[2], 100.0f, 0.5f, "inset40 row2 x=100 (inside inset)");
                CHECK_NEAR(xs[3], 100.0f, 0.5f, "inset40 row3 x=100");
                CHECK_NEAR(xs[4], 100.0f, 0.5f, "inset40 row4 x=100");
                CHECK_NEAR(xs[5], 0.0f, 0.5f, "inset40 row5 x=0 (below float)");
            }
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (c) shape-margin: 10% resolves against containing block width (300px => 30px!), NOT float width (100px) */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-circle-pct");
        add_txt(&m, 3, 1, para);

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *box = lp_styled_doc_find_by_id(&doc, 1);
            float xs[32], ys[32], ws[32];
            size_t cnt = 0;
            collect_text_lines(box, 0, 0, xs, ys, ws, &cnt, 32);
            CHECK(cnt >= 5, "circle pct wrapped into >=5 lines (got %zu)", cnt);
            if (cnt >= 5) {
                CHECK_NEAR(xs[4], 170.0f, 1.0f, "circle shape-margin:10pct equator x=170 (not 150)");
            }
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (d) BFC child (overflow: hidden) avoids float MARGIN BOX, NOT shape-outside */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-inset40");
        add_box(&m, 3, 1, "bfc-child");
        add_txt(&m, 4, 3, "BFC box");

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *bfc = lp_styled_doc_find_by_id(&doc, 3);
            CHECK(bfc != NULL, "bfc child found");
            CHECK_NEAR(bfc->x, 100.0f, 0.5f, "BFC avoids float margin box (x=100, not 0)");
            CHECK_NEAR(bfc->width, 200.0f, 0.5f, "BFC width = 200px");
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (e) Float-to-float placement uses margin boxes, NOT shape-outside */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-inset40");
        add_box(&m, 3, 1, "fl-second");

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *f2 = lp_styled_doc_find_by_id(&doc, 3);
            CHECK(f2 != NULL, "second float found");
            CHECK_NEAR(f2->x, 100.0f, 0.5f, "second float placed at x=100 (margin box, not inset shape)");
            CHECK_NEAR(f2->y, 0.0f, 0.5f, "second float placed at y=0");
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (f) float: right + circle(50%) right-side exclusion */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-right-circle");
        add_txt(&m, 3, 1, para);

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *box = lp_styled_doc_find_by_id(&doc, 1);
            float xs[32], ys[32], ws[32];
            size_t cnt = 0;
            collect_text_lines(box, 0, 0, xs, ys, ws, &cnt, 32);
            CHECK(cnt >= 5, "right circle wrapped into >=5 lines (got %zu)", cnt);
            if (cnt >= 5) {
                CHECK_NEAR(xs[0], 0.0f, 0.5f, "right circle row0 x=0");
                CHECK(ws[0] > ws[2] + 5.0f, "right circle row0 wider than equator row2 (%.1f vs %.1f)", ws[0], ws[2]);
                CHECK(ws[2] <= 200.5f, "right circle equator width <= 200 (got %.1f)", ws[2]);
            }
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }

    /* (g) inline-block chips wrapping around left triangle float */
    {
        LpViewMirror m;
        lp_mirror_init(&m);
        add_box(&m, 1, -1, "box300");
        add_box(&m, 2, 1, "fl-tri");
        for (uint32_t k = 0; k < 10; k++) {
            add_box(&m, 10 + k, 1, "chip");
        }

        LpStyledDocument doc;
        LpNativeFrameReport rep;
        if (build_doc_w(&doc, &m, sh, tm, 300.0f, &rep)) {
            const LpLayoutNode *c0 = lp_styled_doc_find_by_id(&doc, 10);
            const LpLayoutNode *c2 = lp_styled_doc_find_by_id(&doc, 12);
            CHECK(c0 && c2, "chips laid out");
            CHECK_NEAR(c0->x, 100.0f, 1.0f, "chip0 x=100");
            CHECK_NEAR(c2->x, 80.0f, 1.0f, "chip2 wraps to row1 x=80 along triangle slope");
            lp_styled_doc_free(&doc);
        }
        lp_mirror_free(&m);
    }
}

/* ---- 4. Live Minified Tailwind CSS v4.3.5 Arbitrary Property Verification -------------------- */

static void test_live_tailwind_v4(const LpCssStylesheet *tw_sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "w-[300px] text-[16px] leading-[20px]");
    add_box(&m, 2, 1, "float-left w-[100px] h-[100px] [shape-outside:circle(50%)] [shape-margin:1rem]");
    add_box(&m, 3, 1, "float-left w-[100px] h-[100px] [shape-outside:polygon(0_0,100%_0,0_100%)] [shape-margin:10%]");
    add_box(&m, 4, 1, "float-left w-[100px] h-[100px] [shape-outside:inset(10px_round_12px)_border-box] [shape-image-threshold:0.5]");

    LpStyledDocument doc;
    LpNativeFrameReport rep;
    if (!build_doc_w(&doc, &m, tw_sh, tm, 300.0f, &rep)) {
        lp_mirror_free(&m);
        return;
    }
    CHECK(rep.diagnostic_count == 0, "live TW v4.3.5 shapes sheet has 0 diagnostics (got %zu)", rep.diagnostic_count);

    const LpLayoutNode *n2 = lp_styled_doc_find_by_id(&doc, 2);
    CHECK(n2 && n2->style.css_float == LP_FLOAT_LEFT &&
          n2->style.shape_outside &&
          n2->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n2->style.shape_outside->shape.shape == LP_CLIP_SHAPE_CIRCLE,
          "TW4 [shape-outside:circle(50pct)] parsed");
    CHECK_NEAR(n2->style.shape_margin.px, 16.0f, 0.1f, "TW4 [shape-margin:1rem] = 16px");

    const LpLayoutNode *n3 = lp_styled_doc_find_by_id(&doc, 3);
    CHECK(n3 && n3->style.shape_outside &&
          n3->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n3->style.shape_outside->shape.shape == LP_CLIP_SHAPE_POLYGON &&
          n3->style.shape_outside->shape.point_count == 3,
          "TW4 [shape-outside:polygon(...)] parsed with 3 vertices");
    CHECK_NEAR(n3->style.shape_margin.pct, 10.0f, 0.01f, "TW4 [shape-margin:10pct] = 10pct");

    const LpLayoutNode *n4 = lp_styled_doc_find_by_id(&doc, 4);
    CHECK(n4 && n4->style.shape_outside &&
          n4->style.shape_outside->kind == LP_SHAPE_OUTSIDE_BASIC &&
          n4->style.shape_outside->shape.shape == LP_CLIP_SHAPE_INSET &&
          n4->style.shape_outside->ref_box == LP_CLIP_BOX_BORDER,
          "TW4 [shape-outside:inset(...) border-box] parsed");
    CHECK_NEAR(n4->style.shape_image_threshold, 0.5f, 0.01f, "TW4 [shape-image-threshold:0.5] = 0.5");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <m8v_cases.lpcss> <m8v_tw4.lpcss>\n", argv[0]);
        return 2;
    }

    size_t len1 = 0, len2 = 0;
    uint8_t *buf1 = read_file_bytes(argv[1], &len1);
    uint8_t *buf2 = read_file_bytes(argv[2], &len2);
    if (!buf1 || !buf2) {
        fprintf(stderr, "Failed to read input .lpcss files\n");
        free(buf1); free(buf2);
        return 2;
    }

    char err1[256] = {0}, err2[256] = {0};
    LpCssStylesheet sh1, sh2;
    memset(&sh1, 0, sizeof(sh1));
    memset(&sh2, 0, sizeof(sh2));
    CHECK(lpcss_parse(buf1, len1, &sh1, err1, sizeof(err1)), "parse m8v_cases.lpcss (%s)", err1);
    CHECK(lpcss_parse(buf2, len2, &sh2, err2, sizeof(err2)), "parse m8v_tw4.lpcss (%s)", err2);

    LpTextMeasurer *tm = make_mock_measurer();
    CHECK(tm != NULL, "mock measurer created");

    test_pure_shape_geometry(&sh1, tm);
    test_cascade_supports_and_clone(&sh1, tm);
    test_layout_wrapping(&sh1, tm);
    test_live_tailwind_v4(&sh2, tm);

    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&sh1);
    lpcss_stylesheet_free(&sh2);
    free(buf1);
    free(buf2);

    printf("css_m8v_shapes_test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
