/*
 * M8m CSS Anchor Positioning Level 1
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

    /* P1: anchor() sides + calc() + explicit anchor name + percentage */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "p1-anc");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "p1-t1");
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "p1-t2");
    lc_add(&app.mirror, LC_CONTAINER, 104, 100, NULL, "p1-t3");

    /* P2: anchor-size() + calc() + cross-axis + missing fallback */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "p2-anc");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "p2-t1");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "p2-t2");
    lc_add(&app.mirror, LC_CONTAINER, 114, 110, NULL, "p2-t3");

    /* P3: position-area 3x3 IMCB grid */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "p3-anc");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, NULL, "p3-t1");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "p3-t2");
    lc_add(&app.mirror, LC_CONTAINER, 124, 120, NULL, "p3-t3");
    lc_add(&app.mirror, LC_CONTAINER, 125, 120, NULL, "p3-t4");

    /* P4: anchor-center alignment + safe clamping + place-self */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "p4-anc1");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, NULL, "p4-t1");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "p4-badge");
    lc_add(&app.mirror, LC_CONTAINER, 134, 130, NULL, "p4-anc2");
    lc_add(&app.mirror, LC_CONTAINER, 135, 130, NULL, "p4-t2");

    /* P5: position-try-fallbacks: flip-block & flip-inline */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-anc1");
    lc_add(&app.mirror, LC_CONTAINER, 142, 140, NULL, "p5-t1");
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, NULL, "p5-anc2");
    lc_add(&app.mirror, LC_CONTAINER, 144, 140, NULL, "p5-t2");

    /* P6: position-try-fallbacks: flip-block flip-inline, <position-area>, flip-start */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "p6-anc1");
    lc_add(&app.mirror, LC_CONTAINER, 152, 150, NULL, "p6-t1");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "p6-t2");
    lc_add(&app.mirror, LC_CONTAINER, 154, 150, NULL, "p6-anc2");
    lc_add(&app.mirror, LC_CONTAINER, 155, 150, NULL, "p6-t3");

    /* P7: position-try-order (most-height, most-width) + position-try shorthand */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "p7-anc");
    lc_add(&app.mirror, LC_CONTAINER, 162, 160, NULL, "p7-t1");
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, NULL, "p7-t2");

    /* P8: position-visibility (no-overflow + anchors-visible) */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-anc1");
    lc_add(&app.mirror, LC_CONTAINER, 172, 170, NULL, "p8-t1-hide");
    lc_add(&app.mirror, LC_CONTAINER, 173, 170, NULL, "p8-t2-show");
    lc_add(&app.mirror, LC_CONTAINER, 174, 170, NULL, "p8-clip");
    lc_add(&app.mirror, LC_CONTAINER, 175, 174, NULL, "p8-anc-vis");
    lc_add(&app.mirror, LC_CONTAINER, 176, 174, NULL, "p8-anc-out");
    lc_add(&app.mirror, LC_CONTAINER, 177, 170, NULL, "p8-t3-hide");
    lc_add(&app.mirror, LC_CONTAINER, 178, 170, NULL, "p8-t4-show");

    /* P9: anchor-scope isolation + duplicate anchor-name last-wins */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "p9-row");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "p9-card");
    lc_add(&app.mirror, LC_CONTAINER, 183, 182, NULL, "p9-anc-a");
    lc_add(&app.mirror, LC_CONTAINER, 184, 182, NULL, "p9-t-a");
    lc_add(&app.mirror, LC_CONTAINER, 185, 181, NULL, "p9-card");
    lc_add(&app.mirror, LC_CONTAINER, 186, 185, NULL, "p9-anc-b1");
    lc_add(&app.mirror, LC_CONTAINER, 187, 185, NULL, "p9-anc-b2");
    lc_add(&app.mirror, LC_CONTAINER, 188, 185, NULL, "p9-t-b");

    /* P10: RTL logical position-area & anchor(start/end) + position: relative anchor */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-anc");
    lc_add(&app.mirror, LC_CONTAINER, 192, 190, NULL, "p10-t1");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, NULL, "p10-t2");
    lc_add(&app.mirror, LC_CONTAINER, 194, 190, NULL, "p10-t3");

    /* P11: Later-in-tree in-flow anchor + OOF chaining + @supports matrix */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "p11-t1");
    lc_add(&app.mirror, LC_CONTAINER, 202, 200, NULL, "p11-t2");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, NULL, "p11-anc");
    lc_add(&app.mirror, LC_CONTAINER, 204, 200, NULL, "p11-grid");
    lc_add(&app.mirror, LC_CONTAINER, 205, 204, NULL, "dot s-aname");
    lc_add(&app.mirror, LC_CONTAINER, 206, 204, NULL, "dot s-parea");
    lc_add(&app.mirror, LC_CONTAINER, 207, 204, NULL, "dot s-ptry");
    lc_add(&app.mirror, LC_CONTAINER, 208, 204, NULL, "dot s-pvis");
    lc_add(&app.mirror, LC_CONTAINER, 209, 204, NULL, "dot s-ac");
    lc_add(&app.mirror, LC_CONTAINER, 210, 204, NULL, "dot s-bad");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary anchor utilities */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "w-12 h-6 bg-slate-700 rounded mt-10 ml-14 [anchor-name:--tw]");
    lc_add(&app.mirror, LC_CONTAINER, 222, 220, NULL, "absolute [position-anchor:--tw] [position-area:top] w-14 h-4 bg-emerald-500 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 223, 220, NULL, "absolute [position-anchor:--tw] [left:calc(anchor(right)+6px)] [top:anchor(top)] [height:anchor-size(height)] w-10 bg-sky-500 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 224, 220, NULL, "absolute [position-anchor:--tw] [position-area:bottom] w-16 h-4 bg-amber-500 rounded");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 813, 1, 1 };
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
