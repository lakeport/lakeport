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

/* semantic_svg_names[] indices */
enum {
    SK_SVG = 0, SK_PATH = 1, SK_CIRCLE = 2, SK_RECT = 3, SK_LINE = 4,
    SK_POLYLINE = 5, SK_POLYGON = 6, SK_ELLIPSE = 7, SK_GROUP = 8,
    SK_DEFS = 9, SK_LGRAD = 10, SK_RGRAD = 11, SK_CLIP = 12, SK_STOP = 13
};

/* semantic_svg_attributes[] indices */
enum {
    SA_VIEWBOX = 0, SA_D = 1, SA_CX = 2, SA_CY = 3, SA_R = 4,
    SA_X = 5, SA_Y = 6, SA_WIDTH = 7, SA_HEIGHT = 8, SA_RX = 9, SA_RY = 10,
    SA_X1 = 11, SA_Y1 = 12, SA_X2 = 13, SA_Y2 = 14, SA_POINTS = 15,
    SA_FILL = 16, SA_STROKE = 17, SA_STROKE_WIDTH = 18,
    SA_STROKE_LINECAP = 19, SA_STROKE_LINEJOIN = 20, SA_FILL_RULE = 21,
    SA_CLIP_RULE = 22, SA_OPACITY = 23, SA_TRANSFORM = 24,
    SA_FILL_OPACITY = 25, SA_STROKE_OPACITY = 26, SA_CLIP_PATH = 27,
    SA_ID = 28, SA_OFFSET = 29, SA_STOP_COLOR = 30, SA_STOP_OPACITY = 31,
    SA_GRAD_UNITS = 32, SA_GRAD_TRANSFORM = 33, SA_FX = 34, SA_FY = 35,
    SA_CLIP_UNITS = 36
};

typedef struct { unsigned attr_id; const char *val; } SvgAttr;

static void add_svg(LpViewMirror *m, uint32_t id, int64_t parent, unsigned kind,
                    const char *classes, const SvgAttr *attrs, size_t n) {
    LpDataTerm **items = n ? (LpDataTerm **)calloc(n, sizeof(*items)) : NULL;
    for (size_t i = 0; i < n; i++) items[i] = pair(nat(attrs[i].attr_id), s(attrs[i].val));
    LpDataTerm *content = ct(3, 4, R(nat(kind), seq(items, n)));
    free(items);
    lc_install(m, id, content, classes, "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true,
                         .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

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

    const SvgAttr vb170[] = { { SA_VIEWBOX, "0 0 170 80" } };
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Panel 1: CSS fill + stroke + stroke-width + override */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    add_svg(&app.mirror, 101, 100, SK_SVG, "svg-box p1-svg", vb170, 1);
    {
        const SvgAttr r[] = { { SA_X, "10" }, { SA_Y, "10" }, { SA_WIDTH, "64" }, { SA_HEIGHT, "60" }, { SA_RX, "10" } };
        const SvgAttr c[] = { { SA_CX, "126" }, { SA_CY, "40" }, { SA_R, "26" } };
        add_svg(&app.mirror, 102, 101, SK_RECT, "", r, 5);
        add_svg(&app.mirror, 103, 101, SK_CIRCLE, "p1-ring", c, 3);
    }

    /* Panel 2: currentColor inheritance + child color override */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    add_svg(&app.mirror, 111, 110, SK_SVG, "svg-box p2-svg", vb170, 1);
    {
        const SvgAttr c[] = { { SA_CX, "44" }, { SA_CY, "40" }, { SA_R, "24" } };
        const SvgAttr r[] = { { SA_X, "96" }, { SA_Y, "16" }, { SA_WIDTH, "54" }, { SA_HEIGHT, "48" }, { SA_RX, "6" } };
        add_svg(&app.mirror, 112, 111, SK_CIRCLE, "", c, 3);
        add_svg(&app.mirror, 113, 111, SK_GROUP, "p2-green", NULL, 0);
        add_svg(&app.mirror, 114, 113, SK_RECT, "", r, 5);
    }

    /* Panel 3: CSS Cascade 4 §6.4.4 precedence */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    add_svg(&app.mirror, 121, 120, SK_SVG, "svg-box p3-svg", vb170, 1);
    {
        const SvgAttr r1[] = { { SA_X, "8" },   { SA_Y, "16" }, { SA_WIDTH, "44" }, { SA_HEIGHT, "48" } };
        const SvgAttr r2[] = { { SA_X, "63" },  { SA_Y, "16" }, { SA_WIDTH, "44" }, { SA_HEIGHT, "48" }, { SA_FILL, "#2563eb" } };
        const SvgAttr r3[] = { { SA_X, "118" }, { SA_Y, "16" }, { SA_WIDTH, "44" }, { SA_HEIGHT, "48" }, { SA_FILL, "#2563eb" } };
        add_svg(&app.mirror, 122, 121, SK_RECT, "", r1, 4);
        add_svg(&app.mirror, 123, 121, SK_RECT, "", r2, 5);
        add_svg(&app.mirror, 124, 121, SK_RECT, "p3-css-win", r3, 5);
    }

    /* Panel 4: fill-opacity + stroke-opacity */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p4");
    add_svg(&app.mirror, 201, 200, SK_SVG, "svg-box", vb170, 1);
    {
        const SvgAttr r[] = { { SA_X, "16" }, { SA_Y, "14" }, { SA_WIDTH, "76" }, { SA_HEIGHT, "52" } };
        const SvgAttr c[] = { { SA_CX, "108" }, { SA_CY, "40" }, { SA_R, "28" } };
        add_svg(&app.mirror, 202, 201, SK_RECT, "p4-a", r, 4);
        add_svg(&app.mirror, 203, 201, SK_CIRCLE, "p4-b", c, 3);
    }

    /* Panel 5: fill-rule: nonzero vs evenodd */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p5");
    add_svg(&app.mirror, 211, 210, SK_SVG, "svg-box p5-svg", vb170, 1);
    {
        /* 5-point self-intersecting star: left nonzero (solid), right evenodd (hollow pentagon center) */
        const SvgAttr s1[] = { { SA_D, "M45 8 L64 68 L14 31 L76 31 L26 68 Z" } };
        const SvgAttr s2[] = { { SA_D, "M125 8 L144 68 L94 31 L156 31 L106 68 Z" } };
        add_svg(&app.mirror, 212, 211, SK_PATH, "p5-nz", s1, 1);
        add_svg(&app.mirror, 213, 211, SK_PATH, "p5-eo", s2, 1);
    }

    /* Panel 6: stroke-linecap: butt | round | square */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p6");
    add_svg(&app.mirror, 221, 220, SK_SVG, "svg-box p6-svg", vb170, 1);
    {
        const SvgAttr l1[] = { { SA_X1, "32" }, { SA_Y1, "18" }, { SA_X2, "138" }, { SA_Y2, "18" } };
        const SvgAttr l2[] = { { SA_X1, "32" }, { SA_Y1, "40" }, { SA_X2, "138" }, { SA_Y2, "40" } };
        const SvgAttr l3[] = { { SA_X1, "32" }, { SA_Y1, "62" }, { SA_X2, "138" }, { SA_Y2, "62" } };
        add_svg(&app.mirror, 222, 221, SK_LINE, "p6-butt", l1, 4);
        add_svg(&app.mirror, 223, 221, SK_LINE, "p6-round", l2, 4);
        add_svg(&app.mirror, 224, 221, SK_LINE, "p6-square", l3, 4);
    }

    /* Panel 7: stroke-linejoin: miter | round | bevel */
    lc_add(&app.mirror, LC_CONTAINER, 300, 1, NULL, "panel p7");
    add_svg(&app.mirror, 301, 300, SK_SVG, "svg-box p7-svg", vb170, 1);
    {
        const SvgAttr j1[] = { { SA_POINTS, "14,64 34,18 54,64" } };
        const SvgAttr j2[] = { { SA_POINTS, "66,64 86,18 106,64" } };
        const SvgAttr j3[] = { { SA_POINTS, "118,64 138,18 158,64" } };
        add_svg(&app.mirror, 302, 301, SK_POLYLINE, "p7-miter", j1, 1);
        add_svg(&app.mirror, 303, 301, SK_POLYLINE, "p7-round", j2, 1);
        add_svg(&app.mirror, 304, 301, SK_POLYLINE, "p7-bevel", j3, 1);
    }

    /* Panel 8: stroke-miterlimit: 10 (sharp spike) vs 1.5 (bevel fallback) */
    lc_add(&app.mirror, LC_CONTAINER, 310, 1, NULL, "panel p8");
    add_svg(&app.mirror, 311, 310, SK_SVG, "svg-box p8-svg", vb170, 1);
    {
        const SvgAttr m1[] = { { SA_POINTS, "24,68 42,22 60,68" } };
        const SvgAttr m2[] = { { SA_POINTS, "104,68 122,22 140,68" } };
        add_svg(&app.mirror, 312, 311, SK_POLYLINE, "p8-hi", m1, 1);
        add_svg(&app.mirror, 313, 311, SK_POLYLINE, "p8-lo", m2, 1);
    }

    /* Panel 9: url(#lg1) linearGradient + url(#rg1) radialGradient + url(#missing) fallback */
    lc_add(&app.mirror, LC_CONTAINER, 320, 1, NULL, "panel p9");
    add_svg(&app.mirror, 321, 320, SK_SVG, "svg-box", vb170, 1);
    {
        add_svg(&app.mirror, 322, 321, SK_DEFS, "", NULL, 0);
        const SvgAttr lg[] = { { SA_ID, "lg1" }, { SA_X1, "0%" }, { SA_Y1, "0%" }, { SA_X2, "100%" }, { SA_Y2, "100%" } };
        const SvgAttr ls1[] = { { SA_OFFSET, "0%" }, { SA_STOP_COLOR, "#ef4444" } };
        const SvgAttr ls2[] = { { SA_OFFSET, "100%" }, { SA_STOP_COLOR, "#3b82f6" } };
        add_svg(&app.mirror, 323, 322, SK_LGRAD, "", lg, 5);
        add_svg(&app.mirror, 324, 323, SK_STOP, "", ls1, 2);
        add_svg(&app.mirror, 325, 323, SK_STOP, "", ls2, 2);

        const SvgAttr rg[] = { { SA_ID, "rg1" }, { SA_CX, "50%" }, { SA_CY, "50%" }, { SA_R, "50%" } };
        const SvgAttr rs1[] = { { SA_OFFSET, "0%" }, { SA_STOP_COLOR, "#fde047" } };
        const SvgAttr rs2[] = { { SA_OFFSET, "100%" }, { SA_STOP_COLOR, "#15803d" } };
        add_svg(&app.mirror, 326, 322, SK_RGRAD, "", rg, 4);
        add_svg(&app.mirror, 327, 326, SK_STOP, "", rs1, 2);
        add_svg(&app.mirror, 328, 326, SK_STOP, "", rs2, 2);

        const SvgAttr r1[] = { { SA_X, "8" },   { SA_Y, "14" }, { SA_WIDTH, "46" }, { SA_HEIGHT, "52" }, { SA_RX, "6" } };
        const SvgAttr c2[] = { { SA_CX, "86" }, { SA_CY, "40" }, { SA_R, "24" } };
        const SvgAttr r3[] = { { SA_X, "120" }, { SA_Y, "14" }, { SA_WIDTH, "42" }, { SA_HEIGHT, "52" }, { SA_RX, "6" } };
        add_svg(&app.mirror, 329, 321, SK_RECT, "p9-lg", r1, 5);
        add_svg(&app.mirror, 330, 321, SK_CIRCLE, "p9-rg", c2, 3);
        add_svg(&app.mirror, 331, 321, SK_RECT, "p9-fb", r3, 5);
    }

    /* Panel 10: <g transform> + <clipPath> + inherited CSS painting */
    lc_add(&app.mirror, LC_CONTAINER, 400, 1, NULL, "panel p10");
    add_svg(&app.mirror, 401, 400, SK_SVG, "svg-box p10-svg", vb170, 1);
    {
        add_svg(&app.mirror, 402, 401, SK_DEFS, "", NULL, 0);
        const SvgAttr cp[] = { { SA_ID, "cp1" } };
        const SvgAttr cpc[] = { { SA_CX, "124" }, { SA_CY, "40" }, { SA_R, "26" } };
        add_svg(&app.mirror, 403, 402, SK_CLIP, "", cp, 1);
        add_svg(&app.mirror, 404, 403, SK_CIRCLE, "", cpc, 3);

        const SvgAttr gt[] = { { SA_TRANSFORM, "translate(46,40) rotate(18)" } };
        const SvgAttr gr[] = { { SA_X, "-22" }, { SA_Y, "-18" }, { SA_WIDTH, "44" }, { SA_HEIGHT, "36" }, { SA_RX, "5" } };
        add_svg(&app.mirror, 405, 401, SK_GROUP, "", gt, 1);
        add_svg(&app.mirror, 406, 405, SK_RECT, "", gr, 5);

        const SvgAttr cr[] = { { SA_X, "92" }, { SA_Y, "8" }, { SA_WIDTH, "64" }, { SA_HEIGHT, "64" }, { SA_CLIP_PATH, "url(#cp1)" } };
        add_svg(&app.mirror, 407, 401, SK_RECT, "p10-clipped", cr, 5);
    }

    /* Panel 11: polygon + ellipse + cubic/quad path + stroke-width: 5% */
    lc_add(&app.mirror, LC_CONTAINER, 410, 1, NULL, "panel p11");
    add_svg(&app.mirror, 411, 410, SK_SVG, "svg-box p11-svg", vb170, 1);
    {
        const SvgAttr poly[] = { { SA_POINTS, "32,12 56,36 46,68 18,68 8,36" } };
        const SvgAttr ell[]  = { { SA_CX, "88" }, { SA_CY, "40" }, { SA_RX, "22" }, { SA_RY, "28" } };
        const SvgAttr curve[] = { { SA_D, "M122 64 Q142 10 162 64" } };
        add_svg(&app.mirror, 412, 411, SK_POLYGON, "", poly, 1);
        add_svg(&app.mirror, 413, 411, SK_ELLIPSE, "p11-ell", ell, 4);
        add_svg(&app.mirror, 414, 411, SK_PATH, "p11-curve", curve, 1);
    }

    /* Panel 12: zoom: 1.5 on viewBox <svg width="72" height="36"> + non-viewBox <svg width="46" height="46"> */
    lc_add(&app.mirror, LC_CONTAINER, 420, 1, NULL, "panel p12");
    {
        const SvgAttr vb72[] = { { SA_WIDTH, "72" }, { SA_HEIGHT, "36" }, { SA_VIEWBOX, "0 0 72 36" } };
        const SvgAttr r1[] = { { SA_X, "6" }, { SA_Y, "6" }, { SA_WIDTH, "60" }, { SA_HEIGHT, "24" }, { SA_RX, "6" } };
        add_svg(&app.mirror, 421, 420, SK_SVG, "p12-zoom", vb72, 3);
        add_svg(&app.mirror, 422, 421, SK_RECT, "", r1, 5);

        const SvgAttr novb[] = { { SA_WIDTH, "46" }, { SA_HEIGHT, "46" } };
        const SvgAttr c2[] = { { SA_CX, "23" }, { SA_CY, "23" }, { SA_R, "16" } };
        add_svg(&app.mirror, 423, 420, SK_SVG, "p12-novb", novb, 2);
        add_svg(&app.mirror, 424, 423, SK_CIRCLE, "", c2, 3);
    }

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
        .diagnostics = { NULL, NULL },
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_document(app.frame)->root);
    }
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, argv[2]) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
