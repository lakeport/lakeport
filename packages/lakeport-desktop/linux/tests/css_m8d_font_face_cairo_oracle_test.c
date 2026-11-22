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
    lp_mirror_init(&app.mirror);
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

    /* Register @font-face rules from the compiled .lpcss stylesheet before layout/paint */
    assert(lp_measurer_register_font_faces(app.measurer, lp_native_stylesheet_css(app.styles), app.vp, base_dir) == LP_PANGO_READY);

    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Panel 1: data: base64 Ahem alias */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "row f-ahem");
    lc_add(&app.mirror, LC_TEXT,      102, 101, "ABCD", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "row f-inter");
    lc_add(&app.mirror, LC_TEXT,      104, 103, "Data Alias", NULL);

    /* Panel 2: relative file path @font-face */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "row f-file");
    lc_add(&app.mirror, LC_TEXT,      112, 111, "EFGH", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "row f-inter");
    lc_add(&app.mirror, LC_TEXT,      114, 113, "File URL", NULL);

    /* Panel 3: Inter Regular 400 vs Bold 700 under same family */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "row f-inter w400");
    lc_add(&app.mirror, LC_TEXT,      122, 121, "Regular 400", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "row f-inter w700");
    lc_add(&app.mirror, LC_TEXT,      124, 123, "Bold 700", NULL);

    /* Panel 4: CSS Fonts 4 §5.2 weight selection (300=Inter, 700=Ahem) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "row f-wtsel w400");
    lc_add(&app.mirror, LC_TEXT,      132, 131, "w400->300", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "row f-wtsel w600");
    lc_add(&app.mirror, LC_TEXT,      134, 133, "ABCD", NULL);

    /* Panel 5: font-style normal vs italic face selection */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "row f-style st-norm");
    lc_add(&app.mirror, LC_TEXT,      142, 141, "Normal", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, NULL, "row f-style st-ital");
    lc_add(&app.mirror, LC_TEXT,      144, 143, "ABCD", NULL);

    /* Panel 6: unicode-range mixed-run shaping (digits=Ahem, letters=Inter) */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "row f-ur");
    lc_add(&app.mirror, LC_TEXT,      152, 151, "12 ab 34", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "row f-ur");
    lc_add(&app.mirror, LC_TEXT,      154, 153, "09 xyz", NULL);

    /* Panel 7: size-adjust: 150% vs 100% at same font-size */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "row f-ahem-16");
    lc_add(&app.mirror, LC_TEXT,      162, 161, "ABC", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, NULL, "row f-adj150");
    lc_add(&app.mirror, LC_TEXT,      164, 163, "ABC", NULL);

    /* Panel 8: ascent-override / descent-override / line-gap-override with line-height: normal */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "metric-box f-metric");
    lc_add(&app.mirror, LC_TEXT,      172, 171, "AB", NULL);

    /* Panel 9: src fallback (missing local + invalid woff2 -> valid ttf) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "row f-srcfb");
    lc_add(&app.mirror, LC_TEXT,      182, 181, "WXYZ", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, NULL, "row f-inter");
    lc_add(&app.mirror, LC_TEXT,      184, 183, "SrcFallback", NULL);

    /* Panel 10: @media + @supports conditional @font-face */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "row f-media-on");
    lc_add(&app.mirror, LC_TEXT,      192, 191, "ABCD", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, NULL, "row f-media-off");
    lc_add(&app.mirror, LC_TEXT,      194, 193, "MediaOff", NULL);

    /* Panel 11: source-order last-wins tie-breaking */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "row f-tie");
    lc_add(&app.mirror, LC_TEXT,      202, 201, "ABCD", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, NULL, "row f-inter");
    lc_add(&app.mirror, LC_TEXT,      204, 203, "LastWins", NULL);

    /* Panel 12: Tailwind v4 @theme --font-brand var() pattern */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "row f-twbrand");
    lc_add(&app.mirror, LC_TEXT,      212, 211, "ABCD", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, NULL, "row f-inter");
    lc_add(&app.mirror, LC_TEXT,      214, 213, "TW4 Theme", NULL);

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
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_document(app.frame)->root);
    }
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
