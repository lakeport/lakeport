/*
 * M9c CSS Fonts Level 4 Alternates (@font-feature-values / font-variant-alternates)
 * & Color Palettes (@font-palette-values / font-palette / palette-mix())
 * 12-Panel Headless Cairo vs Chrome 159 DPR 2 Visual Parity Oracle (1280x960)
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

    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, "", "stage");

    /* P1: normal baseline ("ABCD") */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, "", "panel p1 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, "", "glyph g-norm");
    lc_add(&app.mirror, LC_TEXT,      102, 101, "ABCD", "");

    /* P2: historical-forms ("ABCD") */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, "", "panel p2 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, "", "glyph g-hist");
    lc_add(&app.mirror, LC_TEXT,      112, 111, "ABCD", "");

    /* P3: stylistic(v1) vs stylistic(v2) */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, "", "panel p3 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, "", "glyph g-salt1");
    lc_add(&app.mirror, LC_TEXT,      122, 121, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, "", "glyph g-salt2");
    lc_add(&app.mirror, LC_TEXT,      124, 123, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 125, 120, "", "glyph g-salt3");
    lc_add(&app.mirror, LC_TEXT,      126, 125, "A", "");

    /* P4: styleset(setA, setB) multi-arg */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, "", "panel p4 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, "", "glyph g-styleset");
    lc_add(&app.mirror, LC_TEXT,      132, 131, "AB", "");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, "", "glyph g-norm");
    lc_add(&app.mirror, LC_TEXT,      134, 133, "AB", "");

    /* P5: character-variant(cvA, cvB) with selector index */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, "", "panel p5 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, "", "glyph g-cv");
    lc_add(&app.mirror, LC_TEXT,      142, 141, "AB", "");
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, "", "glyph g-cv1");
    lc_add(&app.mirror, LC_TEXT,      144, 143, "A", "");

    /* P6: swash(fancy) -> swsh=1 + cswh=1 */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, "", "panel p6 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, "", "glyph g-swash1");
    lc_add(&app.mirror, LC_TEXT,      152, 151, "AD", "");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, "", "glyph g-swash2");
    lc_add(&app.mirror, LC_TEXT,      154, 153, "AD", "");

    /* P7: ornaments(star) + annotation(ring) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, "", "panel p7 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, "", "glyph g-ornm");
    lc_add(&app.mirror, LC_TEXT,      162, 161, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, "", "glyph g-nalt1");
    lc_add(&app.mirror, LC_TEXT,      164, 163, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 165, 160, "", "glyph g-nalt2");
    lc_add(&app.mirror, LC_TEXT,      166, 165, "A", "");

    /* P8: font-palette: normal vs light vs dark */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, "", "panel p8 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, "", "glyph pal-norm");
    lc_add(&app.mirror, LC_TEXT,      172, 171, "C", "");
    lc_add(&app.mirror, LC_CONTAINER, 173, 170, "", "glyph pal-light");
    lc_add(&app.mirror, LC_TEXT,      174, 173, "C", "");
    lc_add(&app.mirror, LC_CONTAINER, 175, 170, "", "glyph pal-dark");
    lc_add(&app.mirror, LC_TEXT,      176, 175, "C", "");

    /* P9: @font-palette-values --brand (override-colors) + --oklch-ovr */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, "", "panel p9 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, "", "glyph pal-brand");
    lc_add(&app.mirror, LC_TEXT,      182, 181, "CA", "");
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, "", "glyph pal-oklch");
    lc_add(&app.mirror, LC_TEXT,      184, 183, "C", "");

    /* P10: palette-mix(in srgb, ...) & palette-mix(in oklch, ...) */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, "", "panel p10 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, "", "glyph pal-mix-srgb");
    lc_add(&app.mirror, LC_TEXT,      192, 191, "C", "");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, "", "glyph pal-mix-oklch");
    lc_add(&app.mirror, LC_TEXT,      194, 193, "C", "");
    lc_add(&app.mirror, LC_CONTAINER, 195, 190, "", "glyph pal-mix-nested");
    lc_add(&app.mirror, LC_TEXT,      196, 195, "C", "");

    /* P11: Combined alternates + custom palette + inheritance into child */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, "", "panel p11 flex-row g-combo-parent");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, "", "glyph");
    lc_add(&app.mirror, LC_TEXT,      202, 201, "AB", "");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, "", "glyph");
    lc_add(&app.mirror, LC_TEXT,      204, 203, "C", "");

    /* P12: Live Tailwind CSS v4.3.5 arbitrary M9c utilities */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, "", "panel p12 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, "", "glyph [font-variant-alternates:historical-forms] [font-palette:dark]");
    lc_add(&app.mirror, LC_TEXT,      212, 211, "AC", "");
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, "", "glyph [font-palette:palette-mix(in_srgb,light,dark)]");
    lc_add(&app.mirror, LC_TEXT,      214, 213, "C", "");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 903, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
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
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surface, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
