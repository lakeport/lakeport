/*
 * M8x CSS Anchor Positioning Level 1 Completion (@position-try --ident & custom fallback rules)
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
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, "", "stage");

    /* P1: Basic @position-try --below fallback on top overflow */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, "", "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, "", "anc p1-anc");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, "", "pop p1-pop");

    /* P2: Multi-step fallback chain (--missing skipped, --still-ov overflows, --fits-right wins) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, "", "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, "", "anc p2-anc");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, "", "pop p2-pop");

    /* P3: Combined [<dashed-ident> || <try-tactic>] in BOTH orders */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, "", "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, "", "anc p3-anc");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, "", "pop p3-pop-a");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, "", "pop p3-pop-b");

    /* P4: Base position-area preserved vs overridden (position-area: bottom right vs none) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, "", "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, "", "anc p4-anc");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, "", "pop p4-keep");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, "", "pop p4-none");

    /* P5: var() custom properties resolved inside @position-try */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, "", "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, "", "anc p5-anc");
    lc_add(&app.mirror, LC_CONTAINER, 142, 140, "", "pop p5-pop-a");
    lc_add(&app.mirror, LC_CONTAINER, 143, 140, "", "pop p5-pop-b");

    /* P6: Switching position-anchor inside @position-try */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, "", "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, "", "anc p6-anc-a");
    lc_add(&app.mirror, LC_CONTAINER, 152, 150, "", "anc2 p6-anc-b");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, "", "pop p6-pop");

    /* P7: @layer + @media + @supports gating @position-try */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, "", "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, "", "anc p7-anc");
    lc_add(&app.mirror, LC_CONTAINER, 162, 160, "", "pop p7-layer");
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, "", "pop p7-media");

    /* P8: Logical properties + shorthands + RTL + place-self inside @position-try */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, "", "panel p8 rtl");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, "", "anc p8-anc");
    lc_add(&app.mirror, LC_CONTAINER, 172, 170, "", "pop p8-pop");

    /* P9: anchor-size() + calc(anchor()) inside @position-try */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, "", "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, "", "anc p9-anc");
    lc_add(&app.mirror, LC_CONTAINER, 182, 180, "", "pop p9-pop");

    /* P10: position-try-order: most-width with custom @position-try rules */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, "", "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, "", "anc p10-anc");
    lc_add(&app.mirror, LC_CONTAINER, 192, 190, "", "pop p10-pop");

    /* P11: All fallbacks overflow -> revert + position-visibility: no-overflow + @supports dots */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, "", "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, "", "anc p11-anc");
    lc_add(&app.mirror, LC_CONTAINER, 202, 200, "", "pop p11-hide");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, "", "pop p11-show");
    lc_add(&app.mirror, LC_CONTAINER, 204, 200, "", "p11-dots");
    lc_add(&app.mirror, LC_CONTAINER, 205, 204, "", "dot d-ok1");
    lc_add(&app.mirror, LC_CONTAINER, 206, 204, "", "dot d-ok2");
    lc_add(&app.mirror, LC_CONTAINER, 207, 204, "", "dot d-no1");

    /* P12: Live minified Tailwind CSS v4.3.5 + @position-try --tw-below */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, "", "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, "", "absolute left-[20px] top-[12px] w-[44px] h-[22px] bg-slate-700 rounded [anchor-name:--tw-anc]");
    lc_add(&app.mirror, LC_CONTAINER, 212, 210, "", "absolute w-[84px] h-[28px] bg-emerald-500 rounded [position-anchor:--tw-anc] [bottom:anchor(top)] [left:anchor(left)] [position-try-fallbacks:--tw-below]");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 824, 1, 1 };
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
