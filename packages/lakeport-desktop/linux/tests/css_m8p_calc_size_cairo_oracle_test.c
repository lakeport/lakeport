/*
 * M8p CSS Intrinsic Sizing & Keyword Interpolation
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
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* P1: calc-size(auto, ...) + box-sizing (border-box vs content-box) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "p1-b p1-half");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "p1-b p1-cbox");
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "p1-b p1-bbox");
    lc_add(&app.mirror, LC_CONTAINER, 104, 100, NULL, "p1-b p1-sub");

    /* P2: calc-size(min-content | max-content | fit-content, ...) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "p2-b p2-min");
    lc_add(&app.mirror, LC_CONTAINER, 1111, 111, NULL, "chip c36");
    lc_add(&app.mirror, LC_CONTAINER, 1112, 111, NULL, "chip c28");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "p2-b p2-max");
    lc_add(&app.mirror, LC_CONTAINER, 1121, 112, NULL, "chip c36");
    lc_add(&app.mirror, LC_CONTAINER, 1122, 112, NULL, "chip c28");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "p2-b p2-fit");
    lc_add(&app.mirror, LC_CONTAINER, 1131, 113, NULL, "chip c36");
    lc_add(&app.mirror, LC_CONTAINER, 1132, 113, NULL, "chip c28");
    lc_add(&app.mirror, LC_CONTAINER, 114, 110, NULL, "p2-b p2-max-half");
    lc_add(&app.mirror, LC_CONTAINER, 1141, 114, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 1142, 114, NULL, "chip c50");

    /* P3: Nested calc-size(), any, <length>, <percentage> bases */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "p3-b p3-nest");
    lc_add(&app.mirror, LC_CONTAINER, 1211, 121, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, NULL, "p3-b p3-any");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "p3-b p3-len");
    lc_add(&app.mirror, LC_CONTAINER, 124, 120, NULL, "p3-b p3-pct");

    /* P4: width: stretch, height: stretch, calc-size(stretch, ...) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "p4-w-stretch");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, NULL, "p4-w-cs-stretch");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "p4-h-host");
    lc_add(&app.mirror, LC_CONTAINER, 134, 133, NULL, "p4-h-stretch");

    /* P5: height: calc-size(auto, ...), content-box vs border-box, indefinite % fallback */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-col p5-h-plus");
    lc_add(&app.mirror, LC_CONTAINER, 1411, 141, NULL, "p5-in36");
    lc_add(&app.mirror, LC_CONTAINER, 142, 140, NULL, "p5-col p5-h-cbox");
    lc_add(&app.mirror, LC_CONTAINER, 1421, 142, NULL, "p5-in40");
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, NULL, "p5-col p5-h-indef");
    lc_add(&app.mirror, LC_CONTAINER, 1431, 143, NULL, "p5-in48");

    /* P6: min-width, max-width, max-height with calc-size() */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "p6-minw");
    lc_add(&app.mirror, LC_CONTAINER, 1511, 151, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 152, 150, NULL, "p6-maxw");
    lc_add(&app.mirror, LC_CONTAINER, 1521, 152, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 1522, 152, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "p6-maxh");
    lc_add(&app.mirror, LC_CONTAINER, 1531, 153, NULL, "p6-in24");
    lc_add(&app.mirror, LC_CONTAINER, 1532, 153, NULL, "p6-in24");

    /* P7: flex-basis: content & flex-basis: calc-size(...) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "p7-row");
    lc_add(&app.mirror, LC_CONTAINER, 1611, 161, NULL, "p7-fb-content");
    lc_add(&app.mirror, LC_CONTAINER, 16111, 1611, NULL, "chip c36");
    lc_add(&app.mirror, LC_CONTAINER, 1612, 161, NULL, "p7-fb-cs-plus");
    lc_add(&app.mirror, LC_CONTAINER, 16121, 1612, NULL, "chip c36");
    lc_add(&app.mirror, LC_CONTAINER, 162, 160, NULL, "p7-row");
    lc_add(&app.mirror, LC_CONTAINER, 1621, 162, NULL, "p7-fb-cs-stretch");

    /* P8: Grid, inline-block, and position: absolute with calc-size() */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-grid");
    lc_add(&app.mirror, LC_CONTAINER, 1711, 171, NULL, "p8-grid-item");
    lc_add(&app.mirror, LC_CONTAINER, 172, 170, NULL, "p8-ib");
    lc_add(&app.mirror, LC_CONTAINER, 1721, 172, NULL, "chip c50");
    lc_add(&app.mirror, LC_CONTAINER, 173, 170, NULL, "p8-abs-host");
    lc_add(&app.mirror, LC_CONTAINER, 1731, 173, NULL, "p8-abs-item");

    /* P9: interpolate-size: allow-keywords vs numeric-only @keyframes (0px -> auto) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "p9-group is-allow");
    lc_add(&app.mirror, LC_CONTAINER, 1811, 181, NULL, "p9-bar p9-a25");
    lc_add(&app.mirror, LC_CONTAINER, 18111, 1811, NULL, "p9-fill");
    lc_add(&app.mirror, LC_CONTAINER, 1812, 181, NULL, "p9-bar p9-a50");
    lc_add(&app.mirror, LC_CONTAINER, 18121, 1812, NULL, "p9-fill");
    lc_add(&app.mirror, LC_CONTAINER, 1813, 181, NULL, "p9-bar p9-a75");
    lc_add(&app.mirror, LC_CONTAINER, 18131, 1813, NULL, "p9-fill");
    lc_add(&app.mirror, LC_CONTAINER, 182, 180, NULL, "p9-group");
    lc_add(&app.mirror, LC_CONTAINER, 1821, 182, NULL, "p9-bar p9-n25");
    lc_add(&app.mirror, LC_CONTAINER, 18211, 1821, NULL, "p9-fill-num");
    lc_add(&app.mirror, LC_CONTAINER, 1822, 182, NULL, "p9-bar p9-n75");
    lc_add(&app.mirror, LC_CONTAINER, 18221, 1822, NULL, "p9-fill-num");

    /* P10: 0px -> calc-size(auto, size) under numeric-only + inheritance/reset */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-row");
    lc_add(&app.mirror, LC_CONTAINER, 1911, 191, NULL, "p10-bar p10-cs25");
    lc_add(&app.mirror, LC_CONTAINER, 19111, 1911, NULL, "p10-fill-cs");
    lc_add(&app.mirror, LC_CONTAINER, 1912, 191, NULL, "p10-bar p10-cs50");
    lc_add(&app.mirror, LC_CONTAINER, 19121, 1912, NULL, "p10-fill-cs");
    lc_add(&app.mirror, LC_CONTAINER, 1913, 191, NULL, "p10-bar p10-cs75");
    lc_add(&app.mirror, LC_CONTAINER, 19131, 1913, NULL, "p10-fill-cs");
    lc_add(&app.mirror, LC_CONTAINER, 192, 190, NULL, "p10-row is-allow");
    lc_add(&app.mirror, LC_CONTAINER, 1921, 192, NULL, "p10-bar p10-inh50");
    lc_add(&app.mirror, LC_CONTAINER, 19211, 1921, NULL, "p10-fill-inh");
    lc_add(&app.mirror, LC_CONTAINER, 1922, 192, NULL, "p10-bar p10-rst25");
    lc_add(&app.mirror, LC_CONTAINER, 19221, 1922, NULL, "p10-fill-rst");

    /* P11: @supports M8p feature-query matrix */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "p11-grid");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "dot s1");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "dot s2");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "dot s3");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "dot s4");
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "dot s5");
    lc_add(&app.mirror, LC_CONTAINER, 207, 201, NULL, "dot s6");
    lc_add(&app.mirror, LC_CONTAINER, 208, 201, NULL, "dot s7");
    lc_add(&app.mirror, LC_CONTAINER, 209, 201, NULL, "dot s8");

    /* P12: Live minified Tailwind CSS v4.3.5 M8p utilities */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "flex flex-col gap-[6px] [interpolate-size:allow-keywords]");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "h-[calc-size(auto,size_+_12px)] bg-blue-600 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 2121, 212, NULL, "h-[12px]");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL, "w-[calc-size(max-content,size*1.5)] h-[16px] bg-emerald-500 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 2131, 213, NULL, "w-[60px] h-[16px]");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL, "w-[stretch] mx-[14px] h-[16px] bg-amber-500 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 215, 211, NULL, "flex");
    lc_add(&app.mirror, LC_CONTAINER, 2151, 215, NULL, "basis-[calc-size(content,size_+_24px)] h-[16px] bg-indigo-500 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 21511, 2151, NULL, "w-[48px] h-[16px]");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 816, 1, 1 };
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
