#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../lp_native_pure.h"
#include "../lp2_wire_native.h"
#include "../text_pango_native.h"
#include "../../../../packages/lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg, ...)                                                      \
    do {                                                                           \
        if (cond) {                                                                \
            g_pass++;                                                              \
        } else {                                                                   \
            g_fail++;                                                              \
            fprintf(stderr, "FAIL [%s:%d]: " msg "\n", __FILE__, __LINE__,         \
                    ##__VA_ARGS__);                                                \
        }                                                                          \
    } while (0)

#define CHECK_F(a, b, eps, msg, ...)                                               \
    CHECK(fabs((double)(a) - (double)(b)) <= (double)(eps),                        \
          msg " (got=%.4f expected=%.4f)", ##__VA_ARGS__, (double)(a), (double)(b))

static uint8_t *slurp(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return NULL; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    assert(buf != NULL);
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int32_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static void run_unit_suite(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = slurp(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    LpNativeStatus st = lp_native_stylesheet_parse(buf, len, &ss, &err);
    CHECK(st == LP_NATIVE_READY, "unit.lpcss parse status=%d msg=%s", (int)st, err.message);
    free(buf);
    if (!ss) return;

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "plain");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "single-grad");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "multi-shorthand");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "clip-text-webkit");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "clip-content");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "blend-multiply-bg");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "repeat-space-round");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "supports-probe");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "preserve3d-iso");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "preserve3d-blend");
    for (int i = 0; i < 18; i++) {
        char cls[32];
        snprintf(cls, sizeof(cls), "bm-%d", i);
        lc_add(&m, LC_CONTAINER, 20 + i, 1, NULL, cls);
    }

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = ss;
    req.viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    CHECK(st == LP_NATIVE_READY && frame != NULL, "unit frame build: %s", err.message);
    CHECK(rep.unresolved_css_count == 0, "unit unresolved_css_count=%zu", rep.unresolved_css_count);
    if (!frame) { lp_mirror_free(&m); lp_native_stylesheet_release(ss); return; }

    const LpStyledDocument *doc = lp_native_frame_document(frame);

    /* Fast path: plain color & default single gradient */
    const LpLayoutNode *n2 = find_node(doc, 2);
    CHECK(n2 && !lp_bg_needs_custom_render(&n2->style.bg), "plain background-color stays on fast path");
    CHECK(n2 && !lp_bg_is_clip_text(&n2->style.bg), "plain background-color is not clip-text");

    const LpLayoutNode *n3 = find_node(doc, 3);
    CHECK(n3 && n3->style.has_gradient && n3->style.precise_gradient != NULL, "single gradient sets precise_gradient");
    CHECK(n3 && n3->style.bg.image_count == 1, "single gradient sets bg.image_count=1");
    CHECK(n3 && !lp_bg_needs_custom_render(&n3->style.bg), "default single gradient stays on fast path");

    /* Multi-layer shorthand + non-reset of background-blend-mode per CSS spec */
    const LpLayoutNode *n4 = find_node(doc, 4);
    CHECK(n4 != NULL, "node 4 found");
    if (n4) {
        const LpComputedStyle *cs = &n4->style;
        CHECK(lp_bg_needs_custom_render(&cs->bg), "multi-layer shorthand triggers custom render");
        CHECK(cs->bg.image_count == 2, "expected 2 bg image layers, got %u", cs->bg.image_count);
        CHECK(cs->bg.images[0].kind == LP_MASK_IMG_GRADIENT && cs->bg.images[0].gradient != NULL, "layer 0 gradient");
        CHECK(cs->bg.images[1].kind == LP_MASK_IMG_GRADIENT && cs->bg.images[1].gradient != NULL, "layer 1 gradient");
        CHECK(cs->background_color == 0xFF223344u, "final layer color #223344, got 0x%08x", cs->background_color);

        CHECK(cs->bg.position_count == 2, "2 positions (got %u)", cs->bg.position_count);
        CHECK(cs->bg.positions[0].from_right && cs->bg.positions[0].from_bottom, "layer 0 right/bottom origin");
        CHECK_F(cs->bg.positions[0].x.px, 10.0f, 0.01f, "layer 0 pos x");
        CHECK_F(cs->bg.positions[0].y.px, 5.0f, 0.01f, "layer 0 pos y");

        CHECK(cs->bg.size_count == 2, "2 sizes (got %u)", cs->bg.size_count);
        CHECK(cs->bg.sizes[0].kind == LP_MASK_SIZE_EXPLICIT, "layer 0 explicit size");
        CHECK_F(cs->bg.sizes[0].width.px, 40.0f, 0.01f, "layer 0 size w");
        CHECK_F(cs->bg.sizes[0].height.px, 20.0f, 0.01f, "layer 0 size h");
        CHECK(cs->bg.sizes[1].kind == LP_MASK_SIZE_COVER, "layer 1 cover size");

        CHECK(cs->bg.repeat_count == 2, "2 repeats");
        CHECK(cs->bg.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT && cs->bg.repeats[0].y == LP_MASK_REPEAT_NO_REPEAT, "layer 0 no-repeat");
        CHECK(cs->bg.repeats[1].x == LP_MASK_REPEAT_REPEAT && cs->bg.repeats[1].y == LP_MASK_REPEAT_NO_REPEAT, "layer 1 repeat-x");

        CHECK(cs->bg.origin_count == 2, "2 origins");
        CHECK(cs->bg.origins[0] == LP_MASK_BOX_CONTENT, "layer 0 origin content-box");
        CHECK(cs->bg.origins[1] == LP_MASK_BOX_BORDER, "layer 1 origin border-box");

        CHECK(cs->bg.clip_count == 2, "2 clips");
        CHECK(cs->bg.clips[0] == LP_BG_CLIP_PADDING, "layer 0 clip padding-box");
        CHECK(cs->bg.clips[1] == LP_BG_CLIP_BORDER, "layer 1 clip border-box");

        CHECK(cs->bg.blend_count == 2, "background shorthand MUST NOT reset background-blend-mode (got %u)", cs->bg.blend_count);
        CHECK(cs->bg.blends[0] == LP_BLEND_MULTIPLY && cs->bg.blends[1] == LP_BLEND_SCREEN, "blend modes preserved");
        CHECK(cs->mix_blend_mode == LP_BLEND_PLUS_LIGHTER, "mix-blend-mode plus-lighter");
        CHECK(cs->isolation_isolate, "isolation: isolate");

        /* Clone & free safety (ASan verifies zero leaks/double-frees) */
        LpComputedStyle cloned;
        lp_computed_style_init(&cloned);
        lp_computed_style_clone(cs, &cloned);
        CHECK(cloned.bg.image_count == 2 && cloned.bg.images[0].gradient != NULL, "cloned bg layers intact");
        CHECK(cloned.mix_blend_mode == LP_BLEND_PLUS_LIGHTER && cloned.isolation_isolate, "cloned blend/isolation");
        lp_computed_style_free(&cloned);
    }

    /* -webkit-background-clip: text canonicalization + background-position-x/y */
    const LpLayoutNode *n5 = find_node(doc, 5);
    CHECK(n5 != NULL, "node 5 found");
    if (n5) {
        CHECK(lp_bg_needs_custom_render(&n5->style.bg), "clip-text triggers custom render");
        CHECK(lp_bg_is_clip_text(&n5->style.bg), "-webkit-background-clip: text sets clip_text");
        CHECK(n5->style.bg.position_count == 1, "pos x/y sets 1 position");
        CHECK_F(n5->style.bg.positions[0].x.pct, 25.0f, 0.01f, "pos x 25%%");
        CHECK_F(n5->style.bg.positions[0].y.px, 12.0f, 0.01f, "pos y 12px");

        /* Test text clip mask pixel application */
        LpMaskMetrics mm;
        memset(&mm, 0, sizeof(mm));
        mm.box_w = 20.0; mm.box_h = 20.0; mm.scale = 1.0;
        uint8_t *bg = (uint8_t *)calloc(20 * 20 * 4, 1);
        uint8_t *mask = (uint8_t *)calloc(20 * 20 * 4, 1);
        mask[(2 * 20 + 2) * 4 + 0] = 255;
        mask[(2 * 20 + 2) * 4 + 1] = 255;
        mask[(2 * 20 + 2) * 4 + 2] = 255;
        mask[(2 * 20 + 2) * 4 + 3] = 255;
        CHECK(lp_background_render_buffer(&n5->style.bg, 0, &mm, NULL, 0, bg, 20, 20, 80, LP_FILTER_FMT_RGBA8_PREMUL),
              "render bg before text mask");
        CHECK(lp_bg_apply_text_clip_mask(bg, mask, 20, 20, 80, 80), "apply text clip mask");
        CHECK(bg[(2 * 20 + 2) * 4 + 3] == 255 && bg[(2 * 20 + 2) * 4 + 0] > 180, "masked-in pixel keeps gradient color");
        CHECK(bg[(10 * 20 + 10) * 4 + 3] == 0, "masked-out pixel becomes transparent");
        free(mask);
        free(bg);
    }

    /* Pixel-level content-box clip test */
    const LpLayoutNode *n6 = find_node(doc, 6);
    if (n6) {
        LpMaskMetrics mm;
        memset(&mm, 0, sizeof(mm));
        mm.box_w = 100.0; mm.box_h = 60.0;
        mm.border_top = 10; mm.border_right = 10; mm.border_bottom = 10; mm.border_left = 10;
        mm.padding_top = 10; mm.padding_right = 10; mm.padding_bottom = 10; mm.padding_left = 10;
        mm.scale = 1.0;
        uint8_t *pix = (uint8_t *)calloc(100 * 60 * 4, 1);
        CHECK(lp_background_render_buffer(&n6->style.bg, n6->style.background_color, &mm, NULL, 0,
                                          pix, 100, 60, 400, LP_FILTER_FMT_RGBA8_PREMUL),
              "render content-box bg");
        CHECK(pix[(5 * 100 + 5) * 4 + 3] == 0, "border pixel transparent in content-box clip");
        CHECK(pix[(15 * 100 + 15) * 4 + 3] == 0, "padding pixel transparent in content-box clip");
        CHECK(pix[(30 * 100 + 50) * 4 + 0] == 255 && pix[(30 * 100 + 50) * 4 + 3] == 255,
              "content pixel opaque red in content-box clip");
        free(pix);
    }

    /* Pixel-level background-blend-mode: multiply test */
    const LpLayoutNode *n7 = find_node(doc, 7);
    if (n7) {
        LpMaskMetrics mm;
        memset(&mm, 0, sizeof(mm));
        mm.box_w = 40.0; mm.box_h = 40.0; mm.scale = 1.0;
        uint8_t *pix = (uint8_t *)calloc(40 * 40 * 4, 1);
        CHECK(lp_background_render_buffer(&n7->style.bg, n7->style.background_color, &mm, NULL, 0,
                                          pix, 40, 40, 160, LP_FILTER_FMT_RGBA8_PREMUL),
              "render multiply blend bg");
        uint8_t *px = &pix[(20 * 40 + 20) * 4];
        CHECK(abs((int)px[0] - 128) <= 2 && abs((int)px[1] - 128) <= 2 && px[2] <= 2 && px[3] == 255,
              "multiply bg-blend center pixel (%u,%u,%u,%u) expected ~(128,128,0,255)",
              px[0], px[1], px[2], px[3]);
        free(pix);
    }

    /* Pixel-level background-repeat: space round test */
    const LpLayoutNode *n8 = find_node(doc, 8);
    if (n8) {
        LpMaskMetrics mm;
        memset(&mm, 0, sizeof(mm));
        mm.box_w = 50.0; mm.box_h = 40.0; mm.scale = 1.0;
        uint8_t *pix = (uint8_t *)calloc(50 * 40 * 4, 1);
        CHECK(lp_background_render_buffer(&n8->style.bg, 0, &mm, NULL, 0,
                                          pix, 50, 40, 200, LP_FILTER_FMT_RGBA8_PREMUL),
              "render space round repeat");
        CHECK(pix[(5 * 50 + 5) * 4 + 1] == 255, "space tile 0 painted");
        CHECK(pix[(5 * 50 + 16) * 4 + 3] == 0, "space gap transparent");
        CHECK(pix[(5 * 50 + 45) * 4 + 1] == 255, "space tile 2 painted");
        free(pix);
    }

    /* @supports probe: all valid @supports match and invalid @supports do not */
    const LpLayoutNode *n9 = find_node(doc, 9);
    CHECK(n9 != NULL, "supports-probe found");
    if (n9) {
        CHECK_F(n9->style.opacity, 0.77f, 0.005f, "@supports positive queries matched and invalid rejected");
    }

    /* All 18 blend modes parsed accurately */
    for (int i = 0; i < 18; i++) {
        const LpLayoutNode *nb = find_node(doc, 20 + i);
        CHECK(nb != NULL, "bm-%d found", i);
        if (nb) {
            CHECK((int)nb->style.mix_blend_mode == i, "mix-blend-mode[%d] got %d", i, (int)nb->style.mix_blend_mode);
            CHECK(nb->style.bg.blend_count == 1 && (int)nb->style.bg.blends[0] == i,
                  "background-blend-mode[%d] got %d", i, nb->style.bg.blend_count ? (int)nb->style.bg.blends[0] : -1);
        }
    }

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(ss);
}

static void test_blend_math(void) {
    double r, g, b, a;
    lp_blend_pixel_premul(LP_BLEND_MULTIPLY, 0.5, 0.25, 1.0, 1.0, 0.5, 0.8, 0.5, 1.0, &r, &g, &b, &a);
    CHECK_F(r, 0.25, 1e-4, "multiply R");
    CHECK_F(g, 0.20, 1e-4, "multiply G");
    CHECK_F(b, 0.50, 1e-4, "multiply B");
    CHECK_F(a, 1.00, 1e-4, "multiply A");

    lp_blend_pixel_premul(LP_BLEND_SCREEN, 0.5, 0.0, 1.0, 1.0, 0.5, 0.4, 0.2, 1.0, &r, &g, &b, &a);
    CHECK_F(r, 0.75, 1e-4, "screen R");
    CHECK_F(g, 0.40, 1e-4, "screen G");
    CHECK_F(b, 1.00, 1e-4, "screen B");

    lp_blend_pixel_premul(LP_BLEND_DIFFERENCE, 0.8, 0.2, 0.5, 1.0, 0.3, 0.7, 0.5, 1.0, &r, &g, &b, &a);
    CHECK_F(r, 0.5, 1e-4, "difference R");
    CHECK_F(g, 0.5, 1e-4, "difference G");
    CHECK_F(b, 0.0, 1e-4, "difference B");

    lp_blend_pixel_premul(LP_BLEND_PLUS_LIGHTER, 0.6, 0.3, 0.7, 1.0, 0.6, 0.4, 0.2, 1.0, &r, &g, &b, &a);
    CHECK_F(r, 1.0, 1e-4, "plus-lighter R");
    CHECK_F(g, 0.7, 1e-4, "plus-lighter G");
    CHECK_F(b, 0.9, 1e-4, "plus-lighter B");
    CHECK_F(a, 1.0, 1e-4, "plus-lighter A");

    lp_blend_pixel_premul(LP_BLEND_PLUS_DARKER, 0.8, 0.4, 0.7, 1.0, 0.6, 0.3, 0.5, 1.0, &r, &g, &b, &a);
    CHECK_F(r, 0.4, 1e-4, "plus-darker R");
    CHECK_F(g, 0.0, 1e-4, "plus-darker G");
    CHECK_F(b, 0.2, 1e-4, "plus-darker B");
    CHECK_F(a, 1.0, 1e-4, "plus-darker A");

    /* RGBA8 vs BGRA8 parity for all 18 modes */
    for (int m = 0; m < 18; m++) {
        uint8_t src_rgba[4] = { 180, 90, 45, 220 };
        uint8_t dst_rgba[4] = { 60, 160, 200, 240 };
        uint8_t src_bgra[4] = { 45, 90, 180, 220 };
        uint8_t dst_bgra[4] = { 200, 160, 60, 240 };
        CHECK(lp_blend_composite_buffer((LpBlendMode)m, src_rgba, dst_rgba, 1, 1, 4, 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "blend RGBA8 mode %d", m);
        CHECK(lp_blend_composite_buffer((LpBlendMode)m, src_bgra, dst_bgra, 1, 1, 4, 4, LP_FILTER_FMT_BGRA8_PREMUL),
              "blend BGRA8 mode %d", m);
        CHECK(dst_rgba[0] == dst_bgra[2] && dst_rgba[1] == dst_bgra[1] &&
              dst_rgba[2] == dst_bgra[0] && dst_rgba[3] == dst_bgra[3],
              "RGBA8/BGRA8 parity for blend mode %d", m);
    }
}

static void run_tailwind_suite(LpNativeEngine *eng, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) return;
    size_t len = 0;
    uint8_t *buf = slurp(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    LpNativeStatus st = lp_native_stylesheet_parse(buf, len, &ss, &err);
    CHECK(st == LP_NATIVE_READY, "Tailwind v4.3.5 M6c lpcss parse: %s", err.message);
    free(buf);
    if (!ss) return;

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "bg-clip-text");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "bg-cover bg-center bg-no-repeat bg-origin-content bg-clip-padding");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "bg-blend-multiply");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "mix-blend-plus-lighter isolate");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "mix-blend-difference isolation-auto");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "bg-contain bg-repeat-space bg-origin-border bg-clip-content bg-blend-screen");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "bg-linear-to-r from-indigo-500 to-pink-500 bg-clip-text");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = ss;
    req.viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    CHECK(st == LP_NATIVE_READY && frame != NULL, "Tailwind frame build: %s", err.message);
    if (frame) {
        const LpStyledDocument *doc = lp_native_frame_document(frame);
        const LpLayoutNode *n2 = find_node(doc, 2);
        CHECK(n2 && lp_bg_is_clip_text(&n2->style.bg), "Tailwind bg-clip-text");

        const LpLayoutNode *n3 = find_node(doc, 3);
        CHECK(n3 && n3->style.bg.size_count >= 1 && n3->style.bg.sizes[0].kind == LP_MASK_SIZE_COVER, "Tailwind bg-cover");
        CHECK(n3 && n3->style.bg.repeat_count >= 1 && n3->style.bg.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT, "Tailwind bg-no-repeat");
        CHECK(n3 && n3->style.bg.origin_count >= 1 && n3->style.bg.origins[0] == LP_MASK_BOX_CONTENT, "Tailwind bg-origin-content");
        CHECK(n3 && n3->style.bg.clip_count >= 1 && n3->style.bg.clips[0] == LP_BG_CLIP_PADDING, "Tailwind bg-clip-padding");

        const LpLayoutNode *n4 = find_node(doc, 4);
        CHECK(n4 && n4->style.bg.blend_count >= 1 && n4->style.bg.blends[0] == LP_BLEND_MULTIPLY, "Tailwind bg-blend-multiply");

        const LpLayoutNode *n5 = find_node(doc, 5);
        CHECK(n5 && n5->style.mix_blend_mode == LP_BLEND_PLUS_LIGHTER, "Tailwind mix-blend-plus-lighter");
        CHECK(n5 && n5->style.isolation_isolate, "Tailwind isolate");

        const LpLayoutNode *n6 = find_node(doc, 6);
        CHECK(n6 && n6->style.mix_blend_mode == LP_BLEND_DIFFERENCE, "Tailwind mix-blend-difference");
        CHECK(n6 && !n6->style.isolation_isolate, "Tailwind isolation-auto");

        const LpLayoutNode *n7 = find_node(doc, 7);
        CHECK(n7 && n7->style.bg.size_count >= 1 && n7->style.bg.sizes[0].kind == LP_MASK_SIZE_CONTAIN, "Tailwind bg-contain");
        CHECK(n7 && n7->style.bg.repeat_count >= 1 && n7->style.bg.repeats[0].x == LP_MASK_REPEAT_SPACE, "Tailwind bg-repeat-space");
        CHECK(n7 && n7->style.bg.origin_count >= 1 && n7->style.bg.origins[0] == LP_MASK_BOX_BORDER, "Tailwind bg-origin-border");
        CHECK(n7 && n7->style.bg.clip_count >= 1 && n7->style.bg.clips[0] == LP_BG_CLIP_CONTENT, "Tailwind bg-clip-content");
        CHECK(n7 && n7->style.bg.blend_count >= 1 && n7->style.bg.blends[0] == LP_BLEND_SCREEN, "Tailwind bg-blend-screen");

        const LpLayoutNode *n8 = find_node(doc, 8);
        CHECK(n8 && n8->style.bg.image_count == 1 && n8->style.bg.images[0].gradient != NULL, "Tailwind bg-linear-to-r gradient parsed");
        CHECK(n8 && lp_bg_is_clip_text(&n8->style.bg) && lp_bg_needs_custom_render(&n8->style.bg), "Tailwind bg-linear-to-r + bg-clip-text");

        lp_native_frame_release(frame);
    }
    lp_mirror_free(&m);
    lp_native_stylesheet_release(ss);
}

int main(int argc, char **argv) {
    assert(argc >= 2);
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    assert(tm != NULL);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *eng = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    run_unit_suite(eng, argv[1]);
    test_blend_math();
    if (argc >= 3 && argv[2][0]) {
        run_tailwind_suite(eng, argv[2]);
    }

    lp_native_engine_release(eng);
    lp_measurer_destroy(tm);

    printf("css_m6c_bg_blend_test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
