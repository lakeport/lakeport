/*
 * M9d CSS Ruby Layout Level 1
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

    /* P1: Inline ruby-position: over (default) with surrounding text */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, "", "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, "", "line");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      103, 102, "X", "");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 105, 104, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      106, 105, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 107, 104, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      108, 107, "AA", "");
    lc_add(&app.mirror, LC_CONTAINER, 109, 101, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      110, 109, "Y", "");

    /* P2: Inline ruby-position: under with surrounding text */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, "", "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, "", "line rp-under");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      123, 122, "X", "");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 125, 124, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      126, 125, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 127, 124, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      128, 127, "AA", "");
    lc_add(&app.mirror, LC_CONTAINER, 129, 121, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      130, 129, "Y", "");

    /* P3: Wider annotation than base (base centered under rt) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, "", "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, "", "line ro-none");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      144, 143, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 145, 142, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      146, 145, "AAAA", "");

    /* P4: ruby-align: start */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, "", "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, "", "line ra-start");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      154, 153, "BBBB", "");
    lc_add(&app.mirror, LC_CONTAINER, 155, 152, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      156, 155, "A B", "");

    /* P5: ruby-align: center */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, "", "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, "", "line ra-center");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 163, 162, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      164, 163, "BBBB", "");
    lc_add(&app.mirror, LC_CONTAINER, 165, 162, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      166, 165, "A B", "");

    /* P6: ruby-align: space-between */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, "", "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, "", "line ra-between");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 173, 172, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      174, 173, "BBBB", "");
    lc_add(&app.mirror, LC_CONTAINER, 175, 172, "", "d-rt rt-green");
    lc_add(&app.mirror, LC_TEXT,      176, 175, "A B", "");

    /* P7: ruby-align: space-around */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, "", "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, "", "line ra-around");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 183, 182, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      184, 183, "BBBB", "");
    lc_add(&app.mirror, LC_CONTAINER, 185, 182, "", "d-rt rt-purple");
    lc_add(&app.mirror, LC_TEXT,      186, 185, "A B", "");

    /* P8: Multi-pair ruby (2 base/rt pairs side-by-side) */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, "", "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, "", "line ro-none");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 193, 192, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      194, 193, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 195, 192, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      196, 195, "AAA", "");
    lc_add(&app.mirror, LC_CONTAINER, 197, 192, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      198, 197, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 199, 192, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      200, 199, "A", "");

    /* P9: ruby-overhang: auto (top) vs ruby-overhang: none (bottom) */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, "", "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, "", "line row-gap");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      213, 212, "X", "");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 215, 214, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      216, 215, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 217, 214, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      218, 217, "AAAA", "");
    lc_add(&app.mirror, LC_CONTAINER, 219, 211, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      220, 219, "Y", "");

    lc_add(&app.mirror, LC_CONTAINER, 221, 210, "", "line ro-none");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      223, 222, "X", "");
    lc_add(&app.mirror, LC_CONTAINER, 224, 221, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 225, 224, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      226, 225, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 227, 224, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      228, 227, "AAAA", "");
    lc_add(&app.mirror, LC_CONTAINER, 229, 221, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      230, 229, "Y", "");

    /* P10: Half-leading absorption (line-height: 60px absorbs 12px rt without growing) */
    lc_add(&app.mirror, LC_CONTAINER, 240, 1, "", "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 241, 240, "", "line lh60 band");
    lc_add(&app.mirror, LC_CONTAINER, 242, 241, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      243, 242, "X", "");
    lc_add(&app.mirror, LC_CONTAINER, 244, 241, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 245, 244, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      246, 245, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 247, 244, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      248, 247, "AA", "");
    lc_add(&app.mirror, LC_CONTAINER, 249, 241, "", "adj");
    lc_add(&app.mirror, LC_TEXT,      250, 249, "Y", "");

    /* P11: display: block ruby (over + under stacked) */
    lc_add(&app.mirror, LC_CONTAINER, 260, 1, "", "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 261, 260, "", "d-block-ruby row-gap");
    lc_add(&app.mirror, LC_CONTAINER, 262, 261, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      263, 262, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 264, 261, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      265, 264, "AA", "");
    lc_add(&app.mirror, LC_CONTAINER, 266, 260, "", "d-block-ruby rp-under");
    lc_add(&app.mirror, LC_CONTAINER, 267, 266, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      268, 267, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 269, 266, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      270, 269, "AA", "");

    /* P12: writing-mode: vertical-rl (over + under) + live Tailwind v4.3.5 ruby utilities */
    lc_add(&app.mirror, LC_CONTAINER, 280, 1, "", "panel p12 p12-row");
    lc_add(&app.mirror, LC_CONTAINER, 281, 280, "", "vcol wm-vrl");
    lc_add(&app.mirror, LC_CONTAINER, 282, 281, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 283, 282, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      284, 283, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 285, 282, "", "d-rt rt-red");
    lc_add(&app.mirror, LC_TEXT,      286, 285, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 287, 280, "", "vcol wm-vrl rp-under");
    lc_add(&app.mirror, LC_CONTAINER, 288, 287, "", "d-ruby");
    lc_add(&app.mirror, LC_CONTAINER, 289, 288, "", "d-rb");
    lc_add(&app.mirror, LC_TEXT,      290, 289, "B", "");
    lc_add(&app.mirror, LC_CONTAINER, 291, 288, "", "d-rt rt-blue");
    lc_add(&app.mirror, LC_TEXT,      292, 291, "A", "");
    lc_add(&app.mirror, LC_CONTAINER, 293, 280, "", "line");
    lc_add(&app.mirror, LC_CONTAINER, 294, 293, "", "[display:ruby] [ruby-position:under] [ruby-align:center] [ruby-overhang:none]");
    lc_add(&app.mirror, LC_CONTAINER, 295, 294, "", "[display:ruby-base] rb-col");
    lc_add(&app.mirror, LC_TEXT,      296, 295, "BB", "");
    lc_add(&app.mirror, LC_CONTAINER, 297, 294, "", "[display:ruby-text] rt-green");
    lc_add(&app.mirror, LC_TEXT,      298, 297, "AA", "");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 904, 1, 1 };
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
