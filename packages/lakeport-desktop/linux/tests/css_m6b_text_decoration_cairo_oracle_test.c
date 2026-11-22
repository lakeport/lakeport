#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d, float s) {
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(d, s, NULL, &tm, NULL) == LP_PANGO_READY);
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
    if (argc != 3) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <out.png>\n", argv[0]);
        return 2;
    }
    const int css_w = 600, css_h = 460, dpr = 2;
    HostApp app;
    memset(&app, 0, sizeof(app));
    app.cfg.headless = true;
    app.cfg.anim_time_ms = -1;
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
    app.vp = lp_viewport_make((float)css_w, (float)css_h, (float)dpr, 1.0f, false);
    lp_mirror_init(&app.mirror);
    app.measurer = test_pango_create((float)dpr, 1.0f);
    assert(app.measurer);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError error;
    assert(lp_native_engine_create(&cb, &app.engine, &error) == LP_NATIVE_READY);

    size_t length = 0;
    uint8_t *css = read_entire_file(argv[1], &length);
    assert(css && length > 0);
    assert(lp_native_stylesheet_parse(css, length, &app.styles, &error) == LP_NATIVE_READY);
    free(css);

    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    lc_add(&app.mirror, LC_CONTAINER, 10, 1, NULL, "panel p-ul-solid");
    lc_add(&app.mirror, LC_TEXT,      11, 10, "Underline Solid", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 12, 1, NULL, "panel p-overline");
    lc_add(&app.mirror, LC_TEXT,      13, 12, "Overline Blue", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 14, 1, NULL, "panel p-strike");
    lc_add(&app.mirror, LC_TEXT,      15, 14, "Line Through", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 16, 1, NULL, "panel p-double");
    lc_add(&app.mirror, LC_TEXT,      17, 16, "Double Purple", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 18, 1, NULL, "panel p-dashed");
    lc_add(&app.mirror, LC_TEXT,      19, 18, "Dashed Pink", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 20, 1, NULL, "panel p-dotted");
    lc_add(&app.mirror, LC_TEXT,      21, 20, "Dotted Teal", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 22, 1, NULL, "panel p-wavy");
    lc_add(&app.mirror, LC_TEXT,      23, 22, "Wavy Orange", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 24, 1, NULL, "panel p-shadow-sharp");
    lc_add(&app.mirror, LC_TEXT,      25, 24, "Sharp Shadow", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 26, 1, NULL, "panel p-shadow-blur");
    lc_add(&app.mirror, LC_TEXT,      27, 26, "Blurred Glow", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 28, 1, NULL, "panel p-shadow-multi");
    lc_add(&app.mirror, LC_TEXT,      29, 28, "Multi Shadow", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 30, 1, NULL, "panel p-indent-pos");
    lc_add(&app.mirror, LC_TEXT,      31, 30, "First line indented and wraps cleanly onto line two", NULL);

    lc_add(&app.mirror, LC_CONTAINER, 32, 1, NULL, "panel p-indent-neg");
    lc_add(&app.mirror, LC_TEXT,      33, 32, "Hanging indent pulls first line left while line two aligns", NULL);

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
    cairo_scale(cr, (double)dpr, (double)dpr);
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
    cairo_paint(cr);
    {
        HOST_READ(&app);
        assert(host_reader.held);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        assert(doc && doc->root);
        paint_node_rec(&app, cr, doc->root);
        for (size_t i = 0; i < doc->fixed_count; i++) {
            paint_node_rec(&app, cr, doc->fixed_layer[i]);
        }
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    cairo_surface_flush(surface);
    assert(cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    puts("LAKEPORT_CAIRO_M6B_ORACLE_RENDER_OK");
    return 0;
}
