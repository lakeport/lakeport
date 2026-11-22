/*
 * M9f Multi-Locale hyphens: auto, :lang(), hyphenate-character, hyphenate-limit-chars,
 * content-visibility, contain-intrinsic-*, font-size-adjust, unicode-bidi,
 * text-combine-upright, page-break-* aliases & Tailwind v4.3.5
 * 12-Panel Headless Cairo vs Chrome 159 DPR 2 Visual Parity Oracle (640x480 CSS / 1280x960 px)
 */
#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>

static LpTextMeasurer *test_pango_create(float d, float s, const char *fonts_dir) {
    LpTextMeasurer *tm = NULL;
    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, fonts_dir ? 1u : 0u };
    assert(lp_measurer_create(d, s, fonts_dir ? &fcfg : NULL, &tm, NULL) == LP_PANGO_READY);
    return tm;
}

#define LAKEPORT_HOST_NO_MAIN 1
#include "../lakeport_linux_host.c"
#include "layout_canonical_fixture.h"

static void no_runtime(void) { fputs("unexpected session call in oracle test\n", stderr); abort(); }
uint32_t lp_open(void) { no_runtime(); return 0; }
int32_t lp_release(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_glue_abi(void) { no_runtime(); return 0; }
uint32_t lp_wire_schema(void) { no_runtime(); return 0; }
uint32_t lp_ptr_bytes(void) { no_runtime(); return 0; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_init(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
int32_t lp_dispose(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
int32_t lp_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { no_runtime(); return 0; }
uint32_t lp_in_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_public_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_held_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t b) { (void)h; (void)i; (void)p; (void)b; no_runtime(); return LP_E_CONTRACT; }
uintptr_t lp_in_buf(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_dispatch(uint32_t h, uint32_t a, uint32_t b, uint32_t c) { (void)h; (void)a; (void)b; (void)c; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }

static void add_el(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent,
                   const char *value, const char *classes, const char *lang) {
    const char *kv_lang[3] = { "lang", lang, NULL };
    lc_install(m, id, lc_content(kind, value), classes, value, lang ? kv_lang : NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = (uint32_t)parent,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static void build_scene(LpViewMirror *m) {
    lp_mirror_init(m);
    add_el(m, LC_CONTAINER, 1, -1, "", "stage", NULL);

    /* P1: :lang() Extended Filtering (de-CH, fr-CA, lang="" reset) */
    add_el(m, LC_CONTAINER, 100, 1, "", "panel p1", NULL);
    add_el(m, LC_CONTAINER, 101, 100, "", "lang-card", "de-CH");
    add_el(m, LC_TEXT,      102, 101, "de-CH", "lang-txt", NULL);
    add_el(m, LC_CONTAINER, 103, 100, "", "lang-card", "fr-CA");
    add_el(m, LC_TEXT,      104, 103, "fr-CA", "lang-txt", NULL);
    add_el(m, LC_CONTAINER, 105, 100, "", "lang-card", "de");
    add_el(m, LC_CONTAINER, 106, 105, "", "lang-sub", "");
    add_el(m, LC_TEXT,      107, 106, "reset", "lang-txt", NULL);

    /* P2: English hyphens: auto (en-US) vs empty lang="" (no auto-hyphenation) */
    add_el(m, LC_CONTAINER, 110, 1, "", "panel p2", NULL);
    add_el(m, LC_CONTAINER, 111, 110, "", "hyph-col hyph-auto col-a", "en-US");
    add_el(m, LC_TEXT,      112, 111, "super\xC2\xAD""natural", "", NULL);
    add_el(m, LC_CONTAINER, 113, 110, "", "hyph-col hyph-auto col-b", "");
    add_el(m, LC_TEXT,      114, 113, "supernatural", "", NULL);

    /* P3: Multi-locale hyphens: auto (de-DE + fr-FR) with soft-hyphen/auto parity */
    add_el(m, LC_CONTAINER, 120, 1, "", "panel p3", NULL);
    add_el(m, LC_CONTAINER, 121, 120, "", "hyph-col hyph-auto col-a", "de-DE");
    add_el(m, LC_TEXT,      122, 121, "Donau\xC2\xAD""dampf\xC2\xAD""schiff", "", NULL);
    add_el(m, LC_CONTAINER, 123, 120, "", "hyph-col hyph-auto col-b", "fr-FR");
    add_el(m, LC_TEXT,      124, 123, "d\xC3\xA9""ve\xC2\xAD""loppe\xC2\xAD""ment", "", NULL);

    /* P4: hyphens: none suppresses even explicit soft hyphens */
    add_el(m, LC_CONTAINER, 130, 1, "", "panel p4", NULL);
    add_el(m, LC_CONTAINER, 131, 130, "", "hyph-wide hyph-none", "en-US");
    add_el(m, LC_TEXT,      132, 131, "micro\xC2\xAD""architecture", "", NULL);
    add_el(m, LC_CONTAINER, 133, 130, "", "hyph-wide hyph-manual", "en-US");
    add_el(m, LC_TEXT,      134, 133, "micro\xC2\xAD""architecture", "", NULL);

    /* P5: Custom hyphenate-character ("~" and "==") */
    add_el(m, LC_CONTAINER, 140, 1, "", "panel p5", NULL);
    add_el(m, LC_CONTAINER, 141, 140, "", "hc-box hc-tilde", "en-US");
    add_el(m, LC_TEXT,      142, 141, "extra\xC2\xAD""ordinary", "", NULL);
    add_el(m, LC_CONTAINER, 143, 140, "", "hc-box hc-eq", "en-US");
    add_el(m, LC_TEXT,      144, 143, "extra\xC2\xAD""ordinary", "", NULL);

    /* P6: hyphenate-limit-chars (5 2 2 vs 16 2 2) */
    add_el(m, LC_CONTAINER, 150, 1, "", "panel p6", NULL);
    add_el(m, LC_CONTAINER, 151, 150, "", "hlc-box hlc-allow", "en-US");
    add_el(m, LC_TEXT,      152, 151, "typography", "", NULL);
    add_el(m, LC_CONTAINER, 153, 150, "", "hlc-box hlc-block", "en-US");
    add_el(m, LC_TEXT,      154, 153, "typography", "", NULL);

    /* P7: content-visibility: hidden + contain-intrinsic-size (child MUST be skipped) */
    add_el(m, LC_CONTAINER, 160, 1, "", "panel p7", NULL);
    add_el(m, LC_CONTAINER, 161, 160, "", "cv-hidden-box", NULL);
    add_el(m, LC_CONTAINER, 162, 161, "", "cv-red-child", NULL);
    add_el(m, LC_CONTAINER, 163, 160, "", "cv-after-bar", NULL);

    /* P8: contain: size + logical contain-intrinsic-inline-size & block-size */
    add_el(m, LC_CONTAINER, 170, 1, "", "panel p8", NULL);
    add_el(m, LC_CONTAINER, 171, 170, "", "cis-horiz", NULL);
    add_el(m, LC_CONTAINER, 172, 170, "", "cis-vert", NULL);

    /* P9: font-size-adjust (none vs ex-height 0.72 vs cap-height 0.50) */
    add_el(m, LC_CONTAINER, 180, 1, "", "panel p9", NULL);
    add_el(m, LC_TEXT,      181, 180, "Lakeport 16px", "fsa-line fsa-none", NULL);
    add_el(m, LC_TEXT,      182, 180, "Lakeport 16px", "fsa-line fsa-ex", NULL);
    add_el(m, LC_TEXT,      183, 180, "Lakeport 16px", "fsa-line fsa-cap", NULL);

    /* P10: unicode-bidi: bidi-override (RTL) vs isolate (LTR) */
    add_el(m, LC_CONTAINER, 190, 1, "", "panel p10", NULL);
    add_el(m, LC_CONTAINER, 191, 190, "", "bidi-row bidi-override-rtl", NULL);
    add_el(m, LC_TEXT,      192, 191, "Lakeport", "", NULL);
    add_el(m, LC_CONTAINER, 193, 190, "", "bidi-row bidi-isolate-ltr", NULL);
    add_el(m, LC_TEXT,      194, 193, "Lakeport", "", NULL);

    /* P11: text-combine-upright: all inside writing-mode: vertical-rl */
    add_el(m, LC_CONTAINER, 200, 1, "", "panel p11", NULL);
    add_el(m, LC_CONTAINER, 201, 200, "", "tcu-stage", NULL);
    add_el(m, LC_TEXT,      202, 201, "26", "tcu-chip", NULL);
    add_el(m, LC_TEXT,      203, 201, "04", "tcu-chip tcu-chip-2", NULL);

    /* P12: @supports + page-break-* aliases + Live Tailwind CSS v4.3.5 */
    add_el(m, LC_CONTAINER, 210, 1, "", "panel p12", NULL);
    add_el(m, LC_CONTAINER, 211, 210, "", "sup-badge", NULL);
    add_el(m, LC_TEXT,      212, 211, "M9f OK", "sup-txt", NULL);
    add_el(m, LC_CONTAINER, 213, 210, "", "tw-box hyphens-manual rounded-md bg-blue-600 text-white", "en-US");
    add_el(m, LC_TEXT,      214, 213, "inter\xC2\xAD""face", "", NULL);
}

int main(int argc, char **argv) {
    if (argc != 5) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <base_dir> <fonts_dir> <out.png>\n", argv[0]);
        return 2;
    }
    const char *lpcss_path = argv[1];
    const char *base_dir   = argv[2];
    const char *fonts_dir  = argv[3];
    const char *out_png    = argv[4];

    const int css_w = 640, css_h = 480, dpr = 2;
    HostApp app;
    memset(&app, 0, sizeof(app));
    app.cfg.headless = true;
    app.cfg.anim_time_ms = -1;
    app.cfg.exe_dir = (char *)base_dir;
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
    app.vp = lp_viewport_make((float)css_w, (float)css_h, (float)dpr, 1.0f, false);
    app.measurer = test_pango_create((float)dpr, 1.0f, fonts_dir);
    assert(app.measurer);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError error;
    assert(lp_native_engine_create(&cb, &app.engine, &error) == LP_NATIVE_READY);

    size_t length = 0;
    uint8_t *css = read_entire_file(lpcss_path, &length);
    assert(css && length > 0);
    assert(lp_native_stylesheet_parse(css, length, &app.styles, &error) == LP_NATIVE_READY);
    free(css);
    assert(lp_measurer_register_font_faces(app.measurer, lp_native_stylesheet_css(app.styles), app.vp, base_dir) == LP_PANGO_READY);

    build_scene(&app.mirror);
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 906, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        assert(host_reader.held);
        LpNativeCanvasView canvas;
        memset(&canvas, 0, sizeof(canvas));
        assert(lp_native_frame_canvas(app.frame, &canvas) == LP_NATIVE_READY);
        cairo_set_source_rgba(cr,
            ((canvas.background_color >> 16) & 0xff) / 255.0,
            ((canvas.background_color >> 8) & 0xff) / 255.0,
            (canvas.background_color & 0xff) / 255.0,
            ((canvas.background_color >> 24) & 0xff) / 255.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_root(app.frame));
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        for (size_t i = 0; i < doc->fixed_count; i++) {
            paint_node_rec(&app, cr, doc->fixed_layer[i]);
        }
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surf);

    lp_native_frame_release(app.frame);
    lp_mirror_free(&app.mirror);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_pango_global_shutdown();
    return 0;
}
