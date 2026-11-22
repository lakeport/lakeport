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

    /* Row 1: contain: size, contain: inline-size, contain: paint (clip + fixed CB) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p-c-size");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "c-size");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "c-size-child");

    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p-c-inline");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "c-inline");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "c-inline-child");

    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p-c-paint");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "c-paint");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "c-paint-overflow");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "c-fixed-badge");

    /* Row 2: contain: layout (BFC + fixed CB), contain: content (isolation + clip), contain: strict */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p-c-layout");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "c-layout");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "c-float-box");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "c-fixed-right");

    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p-c-content");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "c-content");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "c-blend-child");

    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p-c-strict");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "c-strict");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "c-paint-overflow");
    lc_add(&app.mirror, LC_CONTAINER, 223, 221, NULL, "c-fixed-badge");

    /* Row 3: zoom: 1.5, zoom: 50%, nested zoom: 2 + zoom: 0.5 cancellation */
    lc_add(&app.mirror, LC_CONTAINER, 300, 1, NULL, "panel p-z-150");
    lc_add(&app.mirror, LC_CONTAINER, 301, 300, NULL, "z-150");
    lc_add(&app.mirror, LC_CONTAINER, 302, 301, NULL, "z-150-inner");

    lc_add(&app.mirror, LC_CONTAINER, 310, 1, NULL, "panel p-z-50");
    lc_add(&app.mirror, LC_CONTAINER, 311, 310, NULL, "z-50");
    lc_add(&app.mirror, LC_CONTAINER, 312, 311, NULL, "z-50-inner");

    lc_add(&app.mirror, LC_CONTAINER, 320, 1, NULL, "panel p-z-nested");
    lc_add(&app.mirror, LC_CONTAINER, 321, 320, NULL, "z-nest-parent");
    lc_add(&app.mirror, LC_CONTAINER, 322, 321, NULL, "z-nest-a");
    lc_add(&app.mirror, LC_CONTAINER, 323, 321, NULL, "z-nest-b");

    /* Row 4: background-attachment: fixed, scroll, local (scrolled!) + -webkit-text-decoration */
    lc_add(&app.mirror, LC_CONTAINER, 400, 1, NULL, "panel p-bg-fixed");
    lc_add(&app.mirror, LC_CONTAINER, 401, 400, NULL, "bg-box bg-fixed");

    lc_add(&app.mirror, LC_CONTAINER, 410, 1, NULL, "panel p-bg-scroll");
    lc_add(&app.mirror, LC_CONTAINER, 411, 410, NULL, "bg-box bg-scroll");

    lc_add(&app.mirror, LC_CONTAINER, 420, 1, NULL, "panel p-bg-local");
    lc_add(&app.mirror, LC_CONTAINER, 421, 420, NULL, "bg-local-scroller");
    lc_add(&app.mirror, LC_CONTAINER, 422, 421, NULL, "bg-local-spacer");
    lc_add(&app.mirror, LC_TEXT,      423, 420, "Wavy Decor", "wtd-text");

    LpScrollState scrolls[1] = { { 421, 0.0f, 24.0f } };

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
        .scrolls = scrolls,
        .scroll_count = 1,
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
