/*
 * M8h CSS Color Level 5 Relative Color Syntax & Extended Color Spaces
 * 12-Panel Headless Cairo vs Chrome 159 DPR 2 Visual Oracle (640x480@2x = 1280x960)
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

    /* P1: rgb/rgba(from ...) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "sw4 p1-a");
    lc_add(&app.mirror, LC_CONTAINER, 103, 101, NULL, "sw4 p1-b");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "sw4 p1-c");
    lc_add(&app.mirror, LC_CONTAINER, 105, 101, NULL, "sw4 p1-d");

    /* P2: hsl/hsla(from ...) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "sw4 p2-a");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "sw4 p2-b");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "sw4 p2-c");
    lc_add(&app.mirror, LC_CONTAINER, 115, 111, NULL, "sw4 p2-d");

    /* P3: hwb(from ...) & absolute hwb() */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "sw3 p3-a");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "sw3 p3-b");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "sw3 p3-c");

    /* P4: lab/lch(from ...) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "sw3 p4-a");
    lc_add(&app.mirror, LC_CONTAINER, 133, 131, NULL, "sw3 p4-b");
    lc_add(&app.mirror, LC_CONTAINER, 134, 131, NULL, "sw3 p4-c");

    /* P5: oklab/oklch(from ...) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "sw4 p5-a");
    lc_add(&app.mirror, LC_CONTAINER, 143, 141, NULL, "sw4 p5-b");
    lc_add(&app.mirror, LC_CONTAINER, 144, 141, NULL, "sw4 p5-c");
    lc_add(&app.mirror, LC_CONTAINER, 145, 141, NULL, "sw4 p5-d");

    /* P6: color(from ... <space>) across srgb, display-p3, a98-rgb, prophoto-rgb, rec2020, xyz-d50 */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "row6");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "sw6 p6-a");
    lc_add(&app.mirror, LC_CONTAINER, 153, 151, NULL, "sw6 p6-b");
    lc_add(&app.mirror, LC_CONTAINER, 154, 151, NULL, "sw6 p6-c");
    lc_add(&app.mirror, LC_CONTAINER, 155, 151, NULL, "sw6 p6-d");
    lc_add(&app.mirror, LC_CONTAINER, 156, 151, NULL, "sw6 p6-e");
    lc_add(&app.mirror, LC_CONTAINER, 157, 151, NULL, "sw6 p6-f");

    /* P7: from currentColor + nested relative colors */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "sw2 p7-a");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "sw2 p7-b");

    /* P8: color-mix() + light-dark() with relative colors */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "sw4 p8-a");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "sw4 p8-b");
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "sw4 p8-c");
    lc_add(&app.mirror, LC_CONTAINER, 175, 171, NULL, "sw4 p8-d");

    /* P9: CSS Values 4 math functions (min/max/clamp/abs/round/mod/sin/pow/sqrt) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "sw3 p9-a");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "sw3 p9-b");
    lc_add(&app.mirror, LC_CONTAINER, 184, 181, NULL, "sw3 p9-c");

    /* P10: Border, outline & linear-gradient with relative color stops */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-grad");

    /* P11: none channels, invalid rejection fallback, @supports guards */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "sw4 p11-a");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "sw4 p11-b");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "sw4 p11-c");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "sw4 p11-d");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary relative color utilities */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "sw3 bg-[oklch(from_#3b82f6_calc(l+0.15)_calc(c*0.8)_calc(h+120))]");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL, "sw3 bg-[hsl(from_#3b82f6_calc(h+180)_s_l)] border-[color(from_#3b82f6_display-p3_calc(r*0.5)_calc(g*1.1)_b)]");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL, "sw3 bg-[color-mix(in_oklch,oklch(from_#3b82f6_calc(l+0.15)_c_h),#ffffff_25%)]");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
        .diagnostics = { NULL, NULL },
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(&app, cr, css_w, css_h));
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_mirror_free(&app.mirror);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    return 0;
}
