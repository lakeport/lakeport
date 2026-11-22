/*
 * M8k CSS Values & Units Level 4 Full Math Functions — 12-Panel Headless Cairo vs Chrome 159 DPR 2 Oracle
 * Renders a single 640x480@2x PNG containing 12 panels covering:
 *   P1  : round() all 4 modes (nearest/up/down/to-zero) + dynamic % round(nearest, 50%, 30px)
 *   P2  : mod() & rem() bars (positive, negative A, dynamic % mod(55%, 40px))
 *   P3  : abs() & sign() (static + dynamic % abs & sign resolving oppositely across 2 container widths)
 *   P4  : Trigonometric bars (sin/cos/tan + pi radian input + pi constant)
 *   P5  : Exponential bars (pow/sqrt/log/exp + e constant)
 *   P6  : hypot() 2D/3D + dynamic % hypot + same-type dimension division
 *   P7  : infinity / -infinity clamping & exp(-infinity) & sign(infinity)
 *   P8  : Inverse trig rotations (asin/acos/atan2/atan(infinity))
 *   P9  : Gradient angles (linear-gradient(atan2(1,1)) + conic-gradient(from atan(1)))
 *   P10 : opacity + z-index + order math (overlapping cards + flex reorder)
 *   P11 : @supports valid TRUE + @supports not invalid FALSE + invalid declaration preservation
 *   P12 : Live minified Tailwind CSS v4.3.5 arbitrary math utilities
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

    /* P1: round() 4 modes + dynamic % */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "bar p1-near c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "bar p1-up c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "bar p1-down c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 104, 100, NULL, "bar p1-tozero c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 105, 100, NULL, "bar p1-dyn c-rose");

    /* P2: mod() & rem() */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "bar p2-mod1 c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "bar p2-modneg c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "bar p2-rem1 c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 114, 110, NULL, "bar p2-moddyn c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 115, 110, NULL, "bar p2-remshift c-teal");

    /* P3: abs() & sign() incl. dynamic % */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "bar p3-abs c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, NULL, "bar p3-sign-neg c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "bar p3-sign-pos c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 124, 120, NULL, "p3-box-narrow");
    lc_add(&app.mirror, LC_CONTAINER, 125, 124, NULL, "bar p3-dyn-sign c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 126, 120, NULL, "p3-box-wide");
    lc_add(&app.mirror, LC_CONTAINER, 127, 126, NULL, "bar p3-dyn-sign c-violet");

    /* P4: Trig + pi */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "bar p4-sin c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, NULL, "bar p4-cos c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "bar p4-tan c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 134, 130, NULL, "bar p4-sinrad c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 135, 130, NULL, "bar p4-pi c-rose");

    /* P5: Exp + e */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "bar p5-pow c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 142, 140, NULL, "bar p5-sqrt c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, NULL, "bar p5-log c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 144, 140, NULL, "bar p5-exp c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 145, 140, NULL, "bar p5-e c-teal");

    /* P6: hypot() 2D/3D + dynamic % + dim division */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "bar p6-h2 c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 152, 150, NULL, "bar p6-h3 c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "bar p6-hdyn c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 154, 150, NULL, "bar p6-div c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 155, 150, NULL, "bar p6-angdiv c-rose");

    /* P7: infinity / -infinity clamping */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "bar p7-inf c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 162, 160, NULL, "bar p7-ninf c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, NULL, "bar p7-expninf c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 164, 160, NULL, "bar p7-signinf c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 165, 160, NULL, "bar p7-invkeep c-teal");

    /* P8: Inverse trig rotations */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-grid");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "p8-tile p8-asin c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "p8-tile p8-acos c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "p8-tile p8-atan2 c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 175, 171, NULL, "p8-tile p8-ataninf c-violet");

    /* P9: Gradient angles */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "p9-row");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "p9-box p9-lin");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "p9-box p9-conic");

    /* P10: opacity + z-index + order math */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-stack");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "p10-card p10-top c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 193, 191, NULL, "p10-card p10-bot c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 194, 190, NULL, "p10-flex");
    lc_add(&app.mirror, LC_CONTAINER, 195, 194, NULL, "p10-pill p10-ord2 c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 196, 194, NULL, "p10-pill p10-ord1 c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 197, 194, NULL, "p10-pill p10-op2 c-violet");

    /* P11: @supports matrix (6 valid + 6 invalid-not) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "p11-grid");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "dot s-round");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "dot s-mod");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "dot s-abs");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "dot s-sin");
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "dot s-hypot");
    lc_add(&app.mirror, LC_CONTAINER, 207, 201, NULL, "dot s-atan2");
    lc_add(&app.mirror, LC_CONTAINER, 208, 201, NULL, "dot s-bad-round");
    lc_add(&app.mirror, LC_CONTAINER, 209, 201, NULL, "dot s-bad-sin");
    lc_add(&app.mirror, LC_CONTAINER, 210, 201, NULL, "dot s-bad-pow");
    lc_add(&app.mirror, LC_CONTAINER, 211, 201, NULL, "dot s-bad-sqrt");
    lc_add(&app.mirror, LC_CONTAINER, 212, 201, NULL, "dot s-bad-unary");
    lc_add(&app.mirror, LC_CONTAINER, 213, 201, NULL, "dot s-bad-pi");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary math utilities (unfolded dynamic %) */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "h-2.5 bg-emerald-500 w-[round(nearest,50%,20px)]");
    lc_add(&app.mirror, LC_CONTAINER, 222, 220, NULL, "h-2.5 bg-sky-500 w-[hypot(25%,30px)]");
    lc_add(&app.mirror, LC_CONTAINER, 223, 220, NULL, "h-2.5 bg-amber-500 w-[calc(sin(30deg)*100%)] opacity-[calc(sin(30deg)+0.25)]");
    lc_add(&app.mirror, LC_CONTAINER, 224, 220, NULL, "h-2.5 bg-violet-500 w-[mod(100%,45px)]");
    lc_add(&app.mirror, LC_CONTAINER, 225, 220, NULL, "w-5 h-5 bg-rose-500 ml-8 rotate-[atan2(1,1)]");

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
