/*
 * M8l CSS Transitions Level 2 (@starting-style + transition-behavior: allow-discrete)
 * 12-Panel Headless Cairo vs Chrome 159 DPR 2 Visual Parity Oracle (1280x960)
 *
 * Frame 0 (t=0ms): initial mount; @starting-style entry transitions begin.
 * Frame 1 (t=0ms, gen+1): class mutations trigger display:none->block, display:block->none,
 *   display:block->flex, visibility, and border-style transitions.
 * Frame 2 (t=500ms): deterministic snapshot matching Chrome WAAPI currentTime = 500ms!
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

static void set_cls(LpViewMirror *m, uint32_t id, const char *cls) {
    lc_install(m, id, lc_content(LC_CONTAINER, NULL), cls, NULL, NULL, 0, 0, 0, true);
    m->generation++;
}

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

    /* P1: @starting-style initial-mount entry (p=0.25, 0.50, 0.75) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "bar p1-a");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "bar p1-b");
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "bar p1-c");

    /* P2: Nested @starting-style + cascade order */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "bar p2-nested");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "bar p2-start-after");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "bar p2-reg-after");

    /* P3: @starting-style inside @layer/@media/@supports/@scope + invalid prelude */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "bar p3-cond");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, NULL, "p3-scope-host");
    lc_add(&app.mirror, LC_CONTAINER, 123, 122, NULL, "bar p3-scoped");
    lc_add(&app.mirror, LC_CONTAINER, 124, 120, NULL, "bar p3-bad-prelude");

    /* P4: display: none -> block entry with @starting-style */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "bar p4-enter-half is-none");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, NULL, "bar p4-enter-qtr is-none");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "bar p4-sib");

    /* P5: display: block -> none exit (allow-discrete vs normal at p=0.5) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-cols");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "p5-col");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "p5-card p5-exit-disc");
    lc_add(&app.mirror, LC_CONTAINER, 144, 142, NULL, "p5-sib");
    lc_add(&app.mirror, LC_CONTAINER, 145, 141, NULL, "p5-col");
    lc_add(&app.mirror, LC_CONTAINER, 146, 145, NULL, "p5-card p5-exit-norm");
    lc_add(&app.mirror, LC_CONTAINER, 147, 145, NULL, "p5-sib");

    /* P6: display: block -> none completed (p=1.0) vs held (p=0.75) */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "p5-cols");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "p5-col");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, NULL, "p5-card p6-exit-done");
    lc_add(&app.mirror, LC_CONTAINER, 154, 152, NULL, "p5-sib");
    lc_add(&app.mirror, LC_CONTAINER, 155, 151, NULL, "p5-col");
    lc_add(&app.mirror, LC_CONTAINER, 156, 155, NULL, "p5-card p6-exit-75");
    lc_add(&app.mirror, LC_CONTAINER, 157, 155, NULL, "p5-sib");

    /* P7: display: block -> flex 50% flip (allow-discrete p=0.25 vs p=0.75 vs normal) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "p7-wrap p7-disc-25");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "p7-chip c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "p7-chip c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 164, 160, NULL, "p7-wrap p7-disc-75");
    lc_add(&app.mirror, LC_CONTAINER, 165, 164, NULL, "p7-chip c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 166, 164, NULL, "p7-chip c-violet");
    lc_add(&app.mirror, LC_CONTAINER, 167, 160, NULL, "p7-wrap p7-norm-25");
    lc_add(&app.mirror, LC_CONTAINER, 168, 167, NULL, "p7-chip c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 169, 167, NULL, "p7-chip c-teal");

    /* P8: visibility transitions under normal (visible->hidden & hidden->visible) */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-grid");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "p8-tile p8-vh-half c-emerald");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "p8-tile p8-vh-done c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "p8-tile p8-hv-qtr is-hidden c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 175, 171, NULL, "p8-tile p8-hv-delay is-hidden c-amber");

    /* P9: border-style solid -> dashed (allow-discrete p=0.25 vs p=0.75 vs normal) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "p9-box p9-disc-25");
    lc_add(&app.mirror, LC_CONTAINER, 182, 180, NULL, "p9-box p9-disc-75");
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, NULL, "p9-box p9-norm-25");

    /* P10: @starting-style positive & negative delay + color transition */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "bar p10-delay-pos");
    lc_add(&app.mirror, LC_CONTAINER, 192, 190, NULL, "bar p10-delay-zero");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, NULL, "bar p10-delay-neg");

    /* P11: @supports (transition-behavior: ...) matrix */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "p11-grid");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "dot s-allow");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "dot s-normal");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "dot s-list");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "dot s-bad-kw");
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "dot s-bad-len");
    lc_add(&app.mirror, LC_CONTAINER, 207, 201, NULL, "dot s-bad-auto");

    /* P12: Live minified Tailwind CSS v4.3.5 (starting:* + transition-discrete + transition-normal) */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "h-4 w-28 rounded bg-emerald-500 opacity-100 translate-x-0 starting:opacity-0 starting:translate-x-8 starting:bg-rose-500 transition-all duration-1000 ease-linear");
    lc_add(&app.mirror, LC_CONTAINER, 212, 210, NULL, "h-4 w-32 rounded bg-sky-500 opacity-100 transition-all duration-1000 ease-linear transition-discrete");
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, NULL, "h-3 w-36 rounded bg-amber-500");
    lc_add(&app.mirror, LC_CONTAINER, 214, 210, NULL, "h-6 w-36 border-[6px] border-solid border-violet-600 transition-all duration-1000 ease-linear transition-normal");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 812, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.motion_policy = LP_NATIVE_MOTION_LIVE;

    /* Frame 0 (t=0): commit initial state & start initial-mount @starting-style transitions */
    req.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    /* Frame 1 (t=0): apply state mutations matching Chrome JS */
    set_cls(&app.mirror, 131, "bar p4-enter-half");
    set_cls(&app.mirror, 132, "bar p4-enter-qtr");
    set_cls(&app.mirror, 143, "p5-card p5-exit-disc is-gone");
    set_cls(&app.mirror, 146, "p5-card p5-exit-norm is-gone");
    set_cls(&app.mirror, 153, "p5-card p6-exit-done is-gone");
    set_cls(&app.mirror, 156, "p5-card p6-exit-75 is-gone");
    set_cls(&app.mirror, 161, "p7-wrap p7-disc-25 is-flex");
    set_cls(&app.mirror, 164, "p7-wrap p7-disc-75 is-flex");
    set_cls(&app.mirror, 167, "p7-wrap p7-norm-25 is-flex");
    set_cls(&app.mirror, 172, "p8-tile p8-vh-half is-hidden c-emerald");
    set_cls(&app.mirror, 173, "p8-tile p8-vh-done is-hidden c-rose");
    set_cls(&app.mirror, 174, "p8-tile p8-hv-qtr c-sky");
    set_cls(&app.mirror, 175, "p8-tile p8-hv-delay c-amber");
    set_cls(&app.mirror, 181, "p9-box p9-disc-25 is-double");
    set_cls(&app.mirror, 182, "p9-box p9-disc-75 is-double");
    set_cls(&app.mirror, 183, "p9-box p9-norm-25 is-double");
    set_cls(&app.mirror, 212, "h-4 w-32 rounded bg-sky-500 hidden opacity-0 transition-all duration-1000 ease-linear transition-discrete");
    set_cls(&app.mirror, 214, "h-6 w-36 border-[6px] border-double border-violet-600 transition-all duration-1000 ease-linear transition-normal");

    req.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    /* Frame 2 (t=500ms): deterministic snapshot */
    req.sample_time_ms = 500.0;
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
