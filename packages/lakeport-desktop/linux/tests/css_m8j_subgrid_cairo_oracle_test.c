/*
 * M8j CSS Grid Level 2 Subgrid & Named Lines — 12-Panel Headless Cairo vs Chrome 159 DPR 2 Oracle
 * Renders a single 640x480@2x PNG containing 12 panels covering:
 *   P1  : Column subgrid + MBP (margin/border/padding) eating into fixed parent tracks + parent ref row
 *   P2  : Column subgrid contributing to parent auto tracks + padding + parent ref row
 *   P3  : Column subgrid column-gap overrides (0px fusing vs 18px widening vs parent 12px)
 *   P4  : Both-axes subgrid (grid-template-columns: subgrid; grid-template-rows: subgrid)
 *   P5  : Row subgrid card alignment (2 cards spanning 3 rows with vertical padding & unequal contents)
 *   P6  : Clamping in 2-col subgrid (grid-column: 3, span 3, 1 / -1)
 *   P7  : Inherited parent named lines + local subgrid named lines (p-b / p-d and s1 / s3)
 *   P8  : subgrid repeat(auto-fill, [x]) (x 2 / x 3) + auto-placed subgrid (span 1)
 *   P9  : Nested depth-2 subgrid (outer -> padded mid -> padded inner -> aligned children)
 *   P10 : Containment & overflow boundaries (overflow:hidden keeps, contain:layout disables, contain:size suppresses)
 *   P11 : @supports subgrid/named/auto-fill (green) vs invalid subgrid 1fr/auto-fit (slate) + inherit/initial
 *   P12 : Live minified Tailwind CSS v4.3.5 (grid-cols-subgrid, grid-rows-subgrid, col-span-*, row-span-*)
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

    /* P1: Col subgrid + MBP eating into fixed tracks + parent reference row */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "g1");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 103, 101, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 105, 101, NULL, "g1-sub");
    lc_add(&app.mirror, LC_CONTAINER, 106, 105, NULL, "bar c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 107, 105, NULL, "bar c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 108, 105, NULL, "bar c-amber");

    /* P2: Col subgrid contributing to auto parent tracks + padding */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "g2");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 115, 111, NULL, "g2-sub");
    lc_add(&app.mirror, LC_CONTAINER, 116, 115, NULL, "g2-a c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 117, 115, NULL, "g2-b c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 118, 115, NULL, "g2-c c-rose");

    /* P3: Subgrid column-gap override (0px vs 18px vs parent 12px) */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "g3");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 125, 121, NULL, "g3-sub0");
    lc_add(&app.mirror, LC_CONTAINER, 126, 125, NULL, "bar c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 127, 125, NULL, "bar c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 128, 125, NULL, "bar c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 129, 121, NULL, "g3-sub18");
    lc_add(&app.mirror, LC_CONTAINER, 130, 129, NULL, "bar c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 131, 129, NULL, "bar c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 132, 129, NULL, "bar c-teal");

    /* P4: Both-axes subgrid */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "g4");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "g4-sub");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "tile c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 144, 142, NULL, "tile c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 145, 142, NULL, "tile c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 146, 142, NULL, "tile c-violet");

    /* P5: Row subgrid card alignment */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "g5");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "g5-card");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, NULL, "h12 c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 154, 152, NULL, "h30 c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 155, 152, NULL, "h12 c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 156, 151, NULL, "g5-card");
    lc_add(&app.mirror, LC_CONTAINER, 157, 156, NULL, "h20 c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 158, 156, NULL, "h14 c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 159, 156, NULL, "h12 c-amber");

    /* P6: Clamping in 2-col subgrid */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "g6");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "g6-sub");
    lc_add(&app.mirror, LC_CONTAINER, 163, 162, NULL, "g6-c3 c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 164, 162, NULL, "g6-s3 c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 165, 162, NULL, "g6-full c-emerald");

    /* P7: Inherited parent named lines + local subgrid named lines */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "g7");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 175, 171, NULL, "g7-sub");
    lc_add(&app.mirror, LC_CONTAINER, 176, 175, NULL, "g7-p c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 177, 175, NULL, "g7-l c-amber");

    /* P8: repeat(auto-fill, [x]) + auto-placed subgrid span 1 */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "g8");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 184, 181, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 185, 181, NULL, "g8-sub");
    lc_add(&app.mirror, LC_CONTAINER, 186, 185, NULL, "g8-x23 c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 187, 181, NULL, "g8-auto c-rose");

    /* P9: Nested depth-2 subgrid */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "g9");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 193, 191, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 194, 191, NULL, "ref c-slate");
    lc_add(&app.mirror, LC_CONTAINER, 195, 191, NULL, "g9-mid");
    lc_add(&app.mirror, LC_CONTAINER, 196, 195, NULL, "g9-inner");
    lc_add(&app.mirror, LC_CONTAINER, 197, 196, NULL, "bar c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 198, 196, NULL, "bar c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 199, 196, NULL, "bar c-amber");

    /* P10: overflow:hidden (keeps), contain:layout (disables), contain:size (keeps tracks, suppresses auto) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "g10");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "g10-ovf");
    lc_add(&app.mirror, LC_CONTAINER, 203, 202, NULL, "smbar c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 204, 202, NULL, "smbar c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "g10-clay");
    lc_add(&app.mirror, LC_CONTAINER, 206, 205, NULL, "smbar c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 207, 205, NULL, "smbar c-amber");

    /* P11: @supports valid vs invalid + inherit */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "g11-row");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "sw sup-ok");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL, "sw sup-names");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL, "sw sup-auto");
    lc_add(&app.mirror, LC_CONTAINER, 215, 211, NULL, "sw sup-bad1");
    lc_add(&app.mirror, LC_CONTAINER, 216, 211, NULL, "sw sup-bad2");

    /* P12: Live minified Tailwind CSS v4.3.5 grid-cols-subgrid + grid-rows-subgrid */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "grid grid-cols-3 gap-2");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "col-span-3 grid grid-cols-subgrid");
    lc_add(&app.mirror, LC_CONTAINER, 223, 222, NULL, "h-4 rounded bg-emerald-500");
    lc_add(&app.mirror, LC_CONTAINER, 224, 222, NULL, "col-span-2 h-4 rounded bg-sky-500");
    lc_add(&app.mirror, LC_CONTAINER, 225, 221, NULL, "col-span-3 grid grid-cols-2 gap-2");
    lc_add(&app.mirror, LC_CONTAINER, 226, 225, NULL, "row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1");
    lc_add(&app.mirror, LC_CONTAINER, 227, 226, NULL, "h-6 rounded bg-amber-500");
    lc_add(&app.mirror, LC_CONTAINER, 228, 226, NULL, "h-3 rounded bg-indigo-500");
    lc_add(&app.mirror, LC_CONTAINER, 229, 225, NULL, "row-span-2 grid grid-rows-subgrid rounded bg-slate-200 p-1");
    lc_add(&app.mirror, LC_CONTAINER, 230, 229, NULL, "h-3 rounded bg-amber-500");
    lc_add(&app.mirror, LC_CONTAINER, 231, 229, NULL, "h-5 rounded bg-indigo-500");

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
