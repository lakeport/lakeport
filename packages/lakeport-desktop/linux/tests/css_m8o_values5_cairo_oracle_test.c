/*
 * M8o CSS Values & Units Level 5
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

static void lc_add_attrs(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent,
                         const char *value, const char *classes, const char *const *kv) {
    lc_install(m, id, lc_content(kind, value), classes, value, kv, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true,
                         .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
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

    /* P1: if(style()) branches + IACVT no-else */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "p1-b p1-va");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "p1-b p1-vb");
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "p1-b p1-vc");
    lc_add(&app.mirror, LC_CONTAINER, 104, 100, NULL, "p1-b p1-noelse");

    /* P2: if(media()) + if(supports()) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "p2-b p2-m1");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "p2-b p2-m2");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "p2-b p2-s1");
    lc_add(&app.mirror, LC_CONTAINER, 114, 110, NULL, "p2-b p2-s2");

    /* P3: compound if(), nested if(), calc(), shorthand if() */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "p3-b p3-comp");
    lc_add(&app.mirror, LC_CONTAINER, 122, 120, NULL, "p3-b p3-not");
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "p3-b p3-nest");
    lc_add(&app.mirror, LC_CONTAINER, 124, 120, NULL, "p3-sh");
    lc_add(&app.mirror, LC_CONTAINER, 125, 124, NULL, "p3-sh-in");

    /* P4: if() inheritance, self-cycle fallback, @property typed style() */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "p4-inh-p");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "p4-inh-c");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "p4-cyc");
    lc_add(&app.mirror, LC_CONTAINER, 134, 130, NULL, "p4-reg");

    /* P5: typed attr() units (px, %, em on own font-size, calc(attr())) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    {
        const char *const a1[] = { "data-w", "148", NULL };
        const char *const a2[] = { "data-p", "65", NULL };
        const char *const a3[] = { "data-e", "5", NULL };
        const char *const a4[] = { "data-w", "72", NULL };
        lc_add_attrs(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-b p5-px", a1);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 142, 140, NULL, "p5-b p5-pct", a2);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 143, 140, NULL, "p5-b p5-em", a3);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 144, 140, NULL, "p5-b p5-calc", a4);
    }

    /* P6: typed attr() type(<color>), type(<number>), px border-radius */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "p6-grid");
    {
        const char *const c1[] = { "data-bg", "#e11d48", "data-r", "12", "data-op", "1", NULL };
        const char *const c2[] = { "data-bg", "rgb(14 165 233)", "data-r", "4", "data-op", "0.85", NULL };
        const char *const c3[] = { "data-bg", "oklch(0.62 0.19 145)", "data-r", "16", "data-op", "0.9", NULL };
        const char *const c4[] = { "data-bg", "notacolor", "data-r", "8", "data-op", "0.6", NULL };
        lc_add_attrs(&app.mirror, LC_CONTAINER, 152, 151, NULL, "p6-card", c1);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 153, 151, NULL, "p6-card", c2);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 154, 151, NULL, "p6-card", c3);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 155, 151, NULL, "p6-card", c4);
    }

    /* P7: attr() type(row | column), type(<integer>) order, deg rotate */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    {
        const char *const fd[] = { "data-dir", "row", NULL };
        const char *const o1[] = { "data-ord", "3", "data-rot", "15", "data-bg", "#ef4444", NULL };
        const char *const o2[] = { "data-ord", "1", "data-rot", "-15", "data-bg", "#10b981", NULL };
        const char *const o3[] = { "data-ord", "2", "data-rot", "0", "data-bg", "#3b82f6", NULL };
        lc_add_attrs(&app.mirror, LC_CONTAINER, 161, 160, NULL, "p7-row", fd);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 162, 161, NULL, "p7-item", o1);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 163, 161, NULL, "p7-item", o2);
        lc_add_attrs(&app.mirror, LC_CONTAINER, 164, 161, NULL, "p7-item", o3);
    }

    /* P8: attr() missing fallback, invalid fallback, IACVT auto, ::before originating attr */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    {
        const char *const bad[] = { "data-w", "abc", NULL };
        const char *const pb[] = { "data-w", "112", NULL };
        lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-b p8-fb-miss");
        lc_add_attrs(&app.mirror, LC_CONTAINER, 172, 170, NULL, "p8-b p8-fb-bad", bad);
        lc_add(&app.mirror, LC_CONTAINER, 173, 170, NULL, "p8-b p8-iacvt");
        lc_add_attrs(&app.mirror, LC_CONTAINER, 174, 170, NULL, "p8-pseudo", pb);
    }

    /* P9: sibling-index() & sibling-count() bars (width, opacity, hsl color, display:none sibling) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "p9-list");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "p9-bar");
    lc_add(&app.mirror, LC_CONTAINER, 183, 181, NULL, "p9-bar p9-hide");
    lc_add(&app.mirror, LC_CONTAINER, 184, 181, NULL, "p9-bar");
    lc_add(&app.mirror, LC_CONTAINER, 185, 181, NULL, "p9-bar");
    lc_add(&app.mirror, LC_CONTAINER, 186, 181, NULL, "p9-bar");

    /* P10: sibling-index() grid diagonal + sibling-count() reverse flex order */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-grid");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "p10-cell");
    lc_add(&app.mirror, LC_CONTAINER, 193, 191, NULL, "p10-cell");
    lc_add(&app.mirror, LC_CONTAINER, 194, 191, NULL, "p10-cell");
    lc_add(&app.mirror, LC_CONTAINER, 195, 191, NULL, "p10-cell");
    lc_add(&app.mirror, LC_CONTAINER, 196, 190, NULL, "p10-rev");
    lc_add(&app.mirror, LC_CONTAINER, 197, 196, NULL, "p10-rc p10-c1");
    lc_add(&app.mirror, LC_CONTAINER, 198, 196, NULL, "p10-rc p10-c2");
    lc_add(&app.mirror, LC_CONTAINER, 199, 196, NULL, "p10-rc p10-c3");
    lc_add(&app.mirror, LC_CONTAINER, 200, 196, NULL, "p10-rc p10-c4");

    /* P11: 8 @supports status dots (all green when matching Chrome 159) */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "p11-grid");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "dot s1");
    lc_add(&app.mirror, LC_CONTAINER, 213, 211, NULL, "dot s2");
    lc_add(&app.mirror, LC_CONTAINER, 214, 211, NULL, "dot s3");
    lc_add(&app.mirror, LC_CONTAINER, 215, 211, NULL, "dot s4");
    lc_add(&app.mirror, LC_CONTAINER, 216, 211, NULL, "dot s5");
    lc_add(&app.mirror, LC_CONTAINER, 217, 211, NULL, "dot s6");
    lc_add(&app.mirror, LC_CONTAINER, 218, 211, NULL, "dot s7");
    lc_add(&app.mirror, LC_CONTAINER, 219, 211, NULL, "dot s8");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary Values 5 utilities */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "p12-tw-wrap flex flex-col gap-[6px] p-[8px]");
    {
        const char *const tw_a[] = { "data-w", "132", "data-c", "#10b981", NULL };
        lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL,
               "h-[16px] rounded w-[if(style(--tw:1):156px;else:60px)] bg-[if(media(width>=600px):#2563eb;else:#dc2626)]");
        lc_add_attrs(&app.mirror, LC_CONTAINER, 223, 221, NULL,
                     "h-[16px] rounded w-[attr(data-w_px,40px)] bg-[attr(data-c_type(<color>),#64748b)]", tw_a);
        lc_add(&app.mirror, LC_CONTAINER, 224, 221, NULL,
               "h-[16px] rounded bg-amber-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]");
        lc_add(&app.mirror, LC_CONTAINER, 225, 221, NULL,
               "h-[16px] rounded bg-indigo-500 w-[calc(sibling-index()*36px)] opacity-[calc(sibling-index()/sibling-count())]");
    }

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 815, 1, 1 };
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
