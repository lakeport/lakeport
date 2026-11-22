/*
 * M9e Same-Document View Transitions (CSS View Transitions Level 1 & Level 2)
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

static void build_scene(LpViewMirror *m, bool is_new) {
    lp_mirror_init(m);
    lc_add(m, LC_CONTAINER, 1, -1, "", "stage");

    /* P1: Default UA cross-fade in place */
    lc_add(m, LC_CONTAINER, 100, 1, "", "panel p1");
    lc_add(m, LC_CONTAINER, 101, 100, "", is_new ? "p1-box p1-new" : "p1-box p1-old");

    /* P2: Shared-element geometry & position morph */
    lc_add(m, LC_CONTAINER, 110, 1, "", "panel p2");
    lc_add(m, LC_CONTAINER, 111, 110, "", is_new ? "p2-box p2-new" : "p2-box p2-old");

    /* P3: view-transition-name: match-element (same node id 121) */
    lc_add(m, LC_CONTAINER, 120, 1, "", "panel p3");
    lc_add(m, LC_CONTAINER, 121, 120, "", is_new ? "p3-box p3-new" : "p3-box p3-old");

    /* P4: view-transition-class group styling + 250ms duration (80% at 200ms) */
    lc_add(m, LC_CONTAINER, 130, 1, "", "panel p4");
    lc_add(m, LC_CONTAINER, 131, 130, "", is_new ? "p4-box p4-new" : "p4-box p4-old");

    /* P5: Entering-only element (absent in OLD, present in NEW) */
    lc_add(m, LC_CONTAINER, 140, 1, "", "panel p5");
    if (is_new) {
        lc_add(m, LC_CONTAINER, 141, 140, "", "p5-enter");
    }

    /* P6: Leaving-only element (present in OLD, absent in NEW) */
    lc_add(m, LC_CONTAINER, 150, 1, "", "panel p6");
    if (!is_new) {
        lc_add(m, LC_CONTAINER, 151, 150, "", "p6-leave");
    }

    /* P7: Author @keyframes slide-out / slide-in on old / new */
    lc_add(m, LC_CONTAINER, 160, 1, "", "panel p7");
    lc_add(m, LC_CONTAINER, 161, 160, "", is_new ? "p7-box p7-new" : "p7-box p7-old");

    /* P8: Author @keyframes rotate + scale on ::view-transition-group */
    lc_add(m, LC_CONTAINER, 170, 1, "", "panel p8");
    lc_add(m, LC_CONTAINER, 171, 170, "", is_new ? "p8-box p8-new" : "p8-box p8-old");

    /* P9: object-fit: cover + object-position: 50% 50% aspect-ratio morph */
    lc_add(m, LC_CONTAINER, 180, 1, "", "panel p9");
    lc_add(m, LC_CONTAINER, 181, 180, "", is_new ? "p9-box p9-new" : "p9-box p9-old");
    lc_add(m, LC_CONTAINER, 182, 181, "", is_new ? "stripe-new-a" : "stripe-old-a");
    lc_add(m, LC_CONTAINER, 183, 181, "", is_new ? "stripe-new-b" : "stripe-old-b");

    /* P10: object-fit: contain + object-position: 100% 50% aspect-ratio morph */
    lc_add(m, LC_CONTAINER, 190, 1, "", "panel p10");
    lc_add(m, LC_CONTAINER, 191, 190, "", is_new ? "p10-box p10-new" : "p10-box p10-old");
    lc_add(m, LC_CONTAINER, 192, 191, "", is_new ? "stripe-new-a" : "stripe-old-a");
    lc_add(m, LC_CONTAINER, 193, 191, "", is_new ? "stripe-new-b" : "stripe-old-b");

    /* P11: :active-view-transition-type(slide) conditional styling */
    lc_add(m, LC_CONTAINER, 200, 1, "", "panel p11");
    lc_add(m, LC_CONTAINER, 201, 200, "", "p11-typed");
    lc_add(m, LC_CONTAINER, 202, 200, "", is_new ? "p11-badge p11-bnew" : "p11-badge p11-bold");

    /* P12: Live Tailwind CSS v4.3.5 arbitrary view-transition utilities */
    lc_add(m, LC_CONTAINER, 210, 1, "", "panel p12");
    lc_add(m, LC_CONTAINER, 211, 210, "",
           is_new ? "[view-transition-name:tw-card] [view-transition-class:tw-cls] p12-box p12-new"
                  : "[view-transition-name:tw-card] [view-transition-class:tw-cls] p12-box p12-old");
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
    app.cfg.exe_dir = (char *)base_dir;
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

    /* Frame 1: OLD state at t = 0ms */
    LpViewMirror old_mirror;
    build_scene(&old_mirror, false);
    LpNativeFrameRequest req_old;
    memset(&req_old, 0, sizeof(req_old));
    req_old.host_epoch = (LpEpoch){ 905, 1, 1 };
    req_old.mirror = &old_mirror;
    req_old.stylesheet = app.styles;
    req_old.viewport = app.vp;
    req_old.interaction = &app.inter;
    req_old.motion_policy = LP_NATIVE_MOTION_LIVE;
    req_old.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req_old, &app.frame, NULL, &error) == LP_NATIVE_READY);

    /* Frame 2: Start View Transition with type "slide" at t = 0ms -> NEW state */
    build_scene(&app.mirror, true);
    const char *vt_types[1] = { "slide" };
    LpViewTransitionRequest vt_req;
    memset(&vt_req, 0, sizeof(vt_req));
    vt_req.action = LP_VT_REQUEST_START;
    vt_req.types = vt_types;
    vt_req.type_count = 1;

    LpNativeFrameRequest req_start;
    memset(&req_start, 0, sizeof(req_start));
    req_start.host_epoch = (LpEpoch){ 905, 1, 1 };
    req_start.mirror = &app.mirror;
    req_start.stylesheet = app.styles;
    req_start.viewport = app.vp;
    req_start.interaction = &app.inter;
    req_start.motion_policy = LP_NATIVE_MOTION_LIVE;
    req_start.sample_time_ms = 0.0;
    req_start.view_transition = &vt_req;
    assert(lp_native_frame_build(app.engine, &req_start, &app.frame, NULL, &error) == LP_NATIVE_READY);
    assert(lp_native_frame_view_transition_active(app.frame));
    assert(!lp_native_frame_view_transition_skipped(app.frame));

    /* Frame 3: Sample mid-transition at t = 200ms */
    LpNativeFrameRequest req_mid;
    memset(&req_mid, 0, sizeof(req_mid));
    req_mid.host_epoch = (LpEpoch){ 905, 1, 1 };
    req_mid.mirror = &app.mirror;
    req_mid.stylesheet = app.styles;
    req_mid.viewport = app.vp;
    req_mid.interaction = &app.inter;
    req_mid.motion_policy = LP_NATIVE_MOTION_LIVE;
    req_mid.sample_time_ms = 200.0;
    assert(lp_native_frame_build(app.engine, &req_mid, &app.frame, NULL, &error) == LP_NATIVE_READY);
    assert(lp_native_frame_view_transition_active(app.frame));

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
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        for (size_t i = 0; i < doc->fixed_count; i++) {
            paint_node_rec(&app, cr, doc->fixed_layer[i]);
        }
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surface, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&old_mirror);
    lp_mirror_free(&app.mirror);
    return 0;
}
