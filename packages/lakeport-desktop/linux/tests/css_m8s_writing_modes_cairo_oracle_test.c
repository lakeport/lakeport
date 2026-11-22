/*
 * M8s CSS Writing Modes Level 4
 * (writing-mode, text-orientation, 5x2 logical-to-physical mapping, vertical block/flex/grid,
 *  writing-mode-aware container queries & cqi/cqb, vertical & upright text painting)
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

    /* P1: Logical properties across horizontal-tb, vertical-rl, vertical-lr */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "p1-htb");
    lc_add(&app.mirror, LC_CONTAINER, 103, 102, NULL, "p1-in");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "p1-vrl");
    lc_add(&app.mirror, LC_CONTAINER, 105, 104, NULL, "p1-in");
    lc_add(&app.mirror, LC_CONTAINER, 106, 101, NULL, "p1-vlr");
    lc_add(&app.mirror, LC_CONTAINER, 107, 106, NULL, "p1-in");

    /* P2: Logical properties in vertical-rl + RTL & sideways-lr + LTR/RTL */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "p2-vrl-rtl");
    lc_add(&app.mirror, LC_CONTAINER, 113, 112, NULL, "p2-pin");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "p2-slr-ltr");
    lc_add(&app.mirror, LC_CONTAINER, 115, 114, NULL, "p2-pin");
    lc_add(&app.mirror, LC_CONTAINER, 116, 111, NULL, "p2-slr-rtl");
    lc_add(&app.mirror, LC_CONTAINER, 117, 116, NULL, "p2-pin");

    /* P3: Cascade precedence & writing-mode order independence */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "p3-a");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "p3-b");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "p3-c");
    lc_add(&app.mirror, LC_CONTAINER, 125, 121, NULL, "p3-d");

    /* P4: Vertical block flow & orthogonal auto-width (vertical-rl vs vertical-lr) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "p4-vrl");
    lc_add(&app.mirror, LC_CONTAINER, 133, 132, NULL, "p4-c1");
    lc_add(&app.mirror, LC_CONTAINER, 134, 132, NULL, "p4-c2");
    lc_add(&app.mirror, LC_CONTAINER, 135, 132, NULL, "p4-c3");
    lc_add(&app.mirror, LC_CONTAINER, 136, 131, NULL, "p4-vlr");
    lc_add(&app.mirror, LC_CONTAINER, 137, 136, NULL, "p4-c1");
    lc_add(&app.mirror, LC_CONTAINER, 138, 136, NULL, "p4-c2");
    lc_add(&app.mirror, LC_CONTAINER, 139, 136, NULL, "p4-c3");

    /* P5: sideways-rl & sideways-lr block flow + margin-inline: auto vertical centering */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "p5-srl");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "p5-k1");
    lc_add(&app.mirror, LC_CONTAINER, 144, 142, NULL, "p5-k2");
    lc_add(&app.mirror, LC_CONTAINER, 145, 141, NULL, "p5-slr");
    lc_add(&app.mirror, LC_CONTAINER, 146, 145, NULL, "p5-k1");
    lc_add(&app.mirror, LC_CONTAINER, 147, 145, NULL, "p5-k2");

    /* P6: Vertical Flex (row, column, row-reverse + space-between) */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "p6-row");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, NULL, "p6-i1");
    lc_add(&app.mirror, LC_CONTAINER, 154, 152, NULL, "p6-i2");
    lc_add(&app.mirror, LC_CONTAINER, 155, 151, NULL, "p6-col");
    lc_add(&app.mirror, LC_CONTAINER, 156, 155, NULL, "p6-i1");
    lc_add(&app.mirror, LC_CONTAINER, 157, 155, NULL, "p6-i2");
    lc_add(&app.mirror, LC_CONTAINER, 158, 151, NULL, "p6-rev");
    lc_add(&app.mirror, LC_CONTAINER, 159, 158, NULL, "p6-i1");
    lc_add(&app.mirror, LC_CONTAINER, 160, 158, NULL, "p6-i2");

    /* P7: Vertical Grid (vertical-rl vs vertical-lr) */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "p7-vrl");
    lc_add(&app.mirror, LC_CONTAINER, 173, 172, NULL, "p7-g1");
    lc_add(&app.mirror, LC_CONTAINER, 174, 172, NULL, "p7-g2");
    lc_add(&app.mirror, LC_CONTAINER, 175, 172, NULL, "p7-g3");
    lc_add(&app.mirror, LC_CONTAINER, 176, 172, NULL, "p7-g4");
    lc_add(&app.mirror, LC_CONTAINER, 177, 171, NULL, "p7-vlr");
    lc_add(&app.mirror, LC_CONTAINER, 178, 177, NULL, "p7-g1");
    lc_add(&app.mirror, LC_CONTAINER, 179, 177, NULL, "p7-g2");
    lc_add(&app.mirror, LC_CONTAINER, 180, 177, NULL, "p7-g3");
    lc_add(&app.mirror, LC_CONTAINER, 181, 177, NULL, "p7-g4");

    /* P8: Container Queries (inline-size/block-size) & cqi/cqb in vertical-rl vs horizontal-tb */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "p8-cq-vrl");
    lc_add(&app.mirror, LC_CONTAINER, 193, 192, NULL, "p8-probe");
    lc_add(&app.mirror, LC_CONTAINER, 194, 191, NULL, "p8-cq-htb");
    lc_add(&app.mirror, LC_CONTAINER, 195, 194, NULL, "p8-probe");

    /* P9: Vertical text painting (single-line + wrapped vertical-rl & vertical-lr) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "p9-single");
    lc_add(&app.mirror, LC_TEXT,      203, 202, "Vertical", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 204, 201, NULL, "p9-wrap-vrl");
    lc_add(&app.mirror, LC_TEXT,      205, 204, "One Two Three", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 206, 201, NULL, "p9-wrap-vlr");
    lc_add(&app.mirror, LC_TEXT,      207, 206, "One Two Three", NULL);

    /* P10: sideways-rl (+90 CW) vs sideways-lr (-90 CCW) text painting */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "p10-srl");
    lc_add(&app.mirror, LC_TEXT,      213, 212, "SideRL", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL, "p10-slr");
    lc_add(&app.mirror, LC_TEXT,      215, 214, "SideLR", NULL);

    /* P11: text-orientation: upright (vertical-rl vs sideways-rl ignored) + @supports badges */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "p11-up-vrl");
    lc_add(&app.mirror, LC_TEXT,      223, 222, "ABC", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 224, 221, NULL, "p11-up-srl");
    lc_add(&app.mirror, LC_TEXT,      225, 224, "ABC", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 226, 221, NULL, "p11-badge p11-s1");
    lc_add(&app.mirror, LC_CONTAINER, 227, 221, NULL, "p11-badge p11-s2");
    lc_add(&app.mirror, LC_CONTAINER, 228, 221, NULL, "p11-badge p11-s3");
    lc_add(&app.mirror, LC_CONTAINER, 229, 221, NULL, "p11-badge p11-s4");

    /* P12: Live Tailwind v4.3.5 writing-mode + logical utilities */
    lc_add(&app.mirror, LC_CONTAINER, 230, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 231, 230, NULL, "relative w-[174px] h-[88px] bg-slate-100 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 232, 231, NULL, "absolute top-[6px] left-[6px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-rl]");
    lc_add(&app.mirror, LC_CONTAINER, 233, 232, NULL, "w-[22px] h-[36px] bg-blue-600 border-s-4 border-amber-400 rounded-ss-md");
    lc_add(&app.mirror, LC_CONTAINER, 234, 232, NULL, "w-[22px] h-[36px] ms-[8px] bg-emerald-500 rounded-sm");
    lc_add(&app.mirror, LC_CONTAINER, 235, 231, NULL, "absolute top-[6px] left-[76px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:vertical-lr]");
    lc_add(&app.mirror, LC_CONTAINER, 236, 235, NULL, "w-[14px] h-[44px] bg-rose-500 border-e-4 border-sky-400");
    lc_add(&app.mirror, LC_CONTAINER, 237, 231, NULL, "absolute top-[6px] left-[126px] w-[42px] h-[76px] bg-slate-200 p-[4px] [writing-mode:sideways-lr]");
    lc_add(&app.mirror, LC_CONTAINER, 238, 237, NULL, "w-[16px] h-[40px] bg-violet-600 border-s-4 border-amber-400");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 819, 1, 1 };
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
