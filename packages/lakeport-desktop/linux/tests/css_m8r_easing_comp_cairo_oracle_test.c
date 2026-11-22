/*
 * M8r CSS Easing Functions Level 2 (linear()) & CSS Animations Level 2 (animation-composition)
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

    /* P1: linear() bounce overshoot */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "bar p1-a");
    lc_add(&app.mirror, LC_CONTAINER, 103, 101, NULL, "bar p1-b");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "bar p1-c");
    lc_add(&app.mirror, LC_CONTAINER, 105, 101, NULL, "bar p1-d");

    /* P2: linear() flat plateau (double-pct) + non-monotonic clamping */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "bar p2-a");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "bar p2-b");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "bar p2-c");
    lc_add(&app.mirror, LC_CONTAINER, 115, 111, NULL, "bar p2-d");

    /* P3: linear() undershoot: width clamped to 0px vs negative transform allowed */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "bar p3-w-pos");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "bar p3-w-clamp");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "bar p3-tx-neg");

    /* P4: Per-keyframe animation-timing-function: linear(...) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "dot p4-a");
    lc_add(&app.mirror, LC_CONTAINER, 133, 131, NULL, "dot p4-b");
    lc_add(&app.mirror, LC_CONTAINER, 134, 131, NULL, "dot p4-c");
    lc_add(&app.mirror, LC_CONTAINER, 135, 131, NULL, "dot p4-d");

    /* P5: animation-composition: add (matrix post-mul + opacity + opaque bg color) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "bar p5-mat");
    lc_add(&app.mirror, LC_CONTAINER, 143, 141, NULL, "bar p5-op");
    lc_add(&app.mirror, LC_CONTAINER, 144, 141, NULL, "bar p5-bg");

    /* P6: animation-composition: add vs accumulate (scale & rotate) */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "bar p6-add-sc");
    lc_add(&app.mirror, LC_CONTAINER, 153, 151, NULL, "bar p6-acc-sc");
    lc_add(&app.mirror, LC_CONTAINER, 154, 151, NULL, "bar p6-acc-rot");

    /* P7: Per-keyframe animation-composition (add -> replace midpoint lerp) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "bar p7-0");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "bar p7-50");
    lc_add(&app.mirror, LC_CONTAINER, 164, 161, NULL, "bar p7-100");

    /* P8: Multi-animation stacking (add+add+add, add+replace, add width+height) */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "box p8-stack3");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "box p8-repwin");
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "box p8-size");

    /* P9: animation-name: none, k slot consumption + modulo cycling */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "bar p9-none");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "bar p9-cycle");

    /* P10: animation shorthand preserves animation-composition + multi-shorthand */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "bar p10-pres");
    lc_add(&app.mirror, LC_CONTAINER, 193, 191, NULL, "bar p10-multi");

    /* P11: Motion path + linear() + add composition + @supports badges */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "arrow p11-m1");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "arrow p11-m2");
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "badge p11-s1");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "badge p11-s2");
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "badge p11-s3");
    lc_add(&app.mirror, LC_CONTAINER, 207, 201, NULL, "badge p11-s4");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary linear() & animation-composition */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "relative w-[174px] h-[88px] bg-slate-100 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL,
        "absolute top-[10px] left-[10px] w-[28px] h-[16px] bg-blue-600 rounded-sm [animation-composition:add] [animation-timing-function:linear(0,1.4_50%,1)] p12-tw1");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL,
        "absolute top-[36px] left-[10px] w-[28px] h-[16px] bg-emerald-500 rounded-sm [animation-composition:add,add] p12-tw2");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL,
        "absolute top-[62px] left-[10px] w-[36px] h-[16px] bg-rose-500 rounded-sm ease-[linear(0,0.4_25%,1)] [animation-composition:accumulate] p12-tw3");

    app.mirror.generation++;
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 818, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.sample_time_ms = 0.0;
    req.reject_unresolved_css = true;
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    LpNativeStatus st = lp_native_frame_build(app.engine, &req, &app.frame, &rep, &error);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "frame_build failed: status=%d node=%lld msg=%s\n", (int)st, (long long)error.node_id, error.message);
        return 1;
    }
    if (rep.diagnostic_count != 0 || rep.unresolved_css_count != 0) {
        fprintf(stderr, "unexpected CSS diagnostics: diag=%zu unresolved=%zu\n", rep.diagnostic_count, rep.unresolved_css_count);
        return 1;
    }

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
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
