/*
 * M8u CSS Backgrounds & Borders Level 3 §6 border-image Family
 * (border-image-source, border-image-slice + fill, border-image-width + auto + downscale,
 *  border-image-outset length/number, border-image-repeat stretch/repeat/round/space,
 *  border-image shorthand, border shorthand reset, border-radius non-clipping,
 *  @supports, live Tailwind CSS v4.3.5)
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

    /* P1: Linear gradient + slice 1 */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "p1-box");

    /* P2: Conic gradient + radial gradient asymmetric widths */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "p2-conic");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "p2-radial");

    /* P3: 9-patch PNG stretch */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "p3-box");

    /* P4: 9-patch PNG fill + background + child painted on top */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "p4-box");
    lc_add(&app.mirror, LC_CONTAINER, 133, 132, NULL, "p4-child");

    /* P5: repeat (centered) vs round */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "p5-rep");
    lc_add(&app.mirror, LC_CONTAINER, 143, 141, NULL, "p5-rnd");

    /* P6: space (equal transparent gaps) */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "p6-box");

    /* P7: border-image-outset (length + number multiplier) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "p7-len");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "p7-num");

    /* P8: width: auto + proportional downscaling */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "p8-auto");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "p8-down");

    /* P9: slice > 50% + asymmetric % slice */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "p9-over");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "p9-asym");

    /* P10: border-style: none + default width vs explicit width */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "p10-def");
    lc_add(&app.mirror, LC_CONTAINER, 193, 191, NULL, "p10-exp");

    /* P11: border-radius non-clipping + border shorthand reset */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "p11-rad");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "p11-rst");

    /* P12: @supports + live Tailwind CSS v4.3.5 */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "relative w-[174px] h-[88px] bg-slate-100 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "p12-sup");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL,
           "absolute top-[8px] left-[36px] w-[130px] h-[72px] bg-white border-[10px] border-solid [border-image:linear-gradient(90deg,#ef4444,#3b82f6)_1]");

    host_layout(&app);
    assert(!app.terminal && app.frame);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(surf && cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(&app, cr, css_w, css_h));
    cairo_destroy(cr);

    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surf);

    host_cleanup(&app);
    return 0;
}
