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
    const int css_w = 640, css_h = 480, dpr = 2;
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

    /* Row 1: 2-col solid rule, 3-col normal 1em gap dashed rule, column-width dotted rule */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p-mc-2col");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "box mc-2col");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "bar c-blue h24");
    lc_add(&app.mirror, LC_CONTAINER, 103, 101, NULL, "bar c-teal h24");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "bar c-amber h24");
    lc_add(&app.mirror, LC_CONTAINER, 105, 101, NULL, "bar c-rose h24");

    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p-mc-3col");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "box mc-3col");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "bar c-blue h32");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "bar c-teal h32");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "bar c-amber h32");

    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p-mc-width");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "box mc-width");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "bar c-indigo h32");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "bar c-purple h32");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "bar c-rose h32");

    /* Row 2: column-span: all, break-before: column, column-fill: auto + double rule */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p-mc-span");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "box mc-span");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "bar c-blue h20");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "bar c-teal h20");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "bar c-indigo h20 span-all");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "bar c-amber h20");
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "bar c-rose h20");

    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p-mc-break");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "box mc-break");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "bar c-blue h24");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL, "bar c-rose h24 brk-col");

    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p-mc-fill");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "box mc-fill");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "bar c-blue h24");
    lc_add(&app.mirror, LC_CONTAINER, 223, 221, NULL, "bar c-teal h24");
    lc_add(&app.mirror, LC_CONTAINER, 224, 221, NULL, "bar c-amber h24");
    lc_add(&app.mirror, LC_CONTAINER, 225, 221, NULL, "bar c-rose h24");

    /* Row 3: float left+right+BFC+clear, RTL inline-start/end floats, wrapping floats */
    lc_add(&app.mirror, LC_CONTAINER, 300, 1, NULL, "panel p-fl-basic");
    lc_add(&app.mirror, LC_CONTAINER, 301, 300, NULL, "box fl-wrap-box");
    lc_add(&app.mirror, LC_CONTAINER, 302, 301, NULL, "fl-l c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 303, 301, NULL, "fl-r c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 304, 301, NULL, "fl-mid c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 305, 301, NULL, "fl-clr c-amber");

    lc_add(&app.mirror, LC_CONTAINER, 310, 1, NULL, "panel p-fl-rtl");
    lc_add(&app.mirror, LC_CONTAINER, 311, 310, NULL, "box fl-rtl-box");
    lc_add(&app.mirror, LC_CONTAINER, 312, 311, NULL, "fl-is c-indigo");
    lc_add(&app.mirror, LC_CONTAINER, 313, 311, NULL, "fl-ie c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 314, 311, NULL, "fl-clr-is c-teal");

    lc_add(&app.mirror, LC_CONTAINER, 320, 1, NULL, "panel p-fl-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 321, 320, NULL, "box fl-wrap-box");
    lc_add(&app.mirror, LC_CONTAINER, 322, 321, NULL, "fl-tile c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 323, 321, NULL, "fl-tile c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 324, 321, NULL, "fl-tile c-amber");

    /* Row 4: hyphens none vs manual, tabular-nums + font-stretch, appearance: none */
    lc_add(&app.mirror, LC_CONTAINER, 400, 1, NULL, "panel p-hyphens");
    lc_add(&app.mirror, LC_CONTAINER, 401, 400, NULL, "hyp-col");
    lc_add(&app.mirror, LC_TEXT,      402, 401, "super\xC2\xAD" "cali", "hyp-none");
    lc_add(&app.mirror, LC_TEXT,      403, 401, "super\xC2\xAD" "cali", "hyp-manual");

    lc_add(&app.mirror, LC_CONTAINER, 410, 1, NULL, "panel p-typo-num");
    lc_add(&app.mirror, LC_TEXT,      411, 410, "0123456789", "typo-tnum");
    lc_add(&app.mirror, LC_TEXT,      412, 410, "1111111111", "typo-tnum");
    lc_add(&app.mirror, LC_TEXT,      413, 410, "Condensed Text", "typo-cond");

    lc_add(&app.mirror, LC_CONTAINER, 420, 1, NULL, "panel p-appearance");
    lc_add(&app.mirror, LC_CONTAINER, 421, 420, NULL, "app-row");
    lc_add(&app.mirror, LC_BUTTON,    422, 421, NULL, "btn-none");
    lc_add(&app.mirror, LC_TEXT,      424, 422, "Plain", "btn-lbl");
    lc_add(&app.mirror, LC_CONTAINER, 423, 421, NULL, "app-badge c-teal");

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
    cairo_surface_flush(surface);
    assert(cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surface);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
