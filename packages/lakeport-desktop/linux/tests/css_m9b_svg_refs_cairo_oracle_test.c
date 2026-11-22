/* M9b 12-Panel DPR 2 (1280x960) Cairo Visual Oracle Harness
 * Renders the exact 12-panel SVG url(#id) showcase (clip-path, mask, filter,
 * backdrop-filter, edge cases, live Tailwind v4.3.5) via Lakeport Linux GTK4/Cairo
 * painter for pixel-level comparison against headless Chrome 159. */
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
    SK_DEFS = 9, SK_LGRAD = 10, SK_RGRAD = 11, SK_CLIP = 12, SK_STOP = 13,
    SK_MASK = 14, SK_FILTER = 15, SK_FE_BLUR = 16, SK_FE_OFF = 17,
    SK_FE_CMAT = 18, SK_FE_DROP = 19, SK_FE_FLOOD = 20, SK_FE_COMP = 21,
    SK_FE_BLEND = 22, SK_FE_MERGE = 23, SK_FE_MNODE = 24, SK_FE_CTRAN = 25,
    SK_FE_FUNCR = 26, SK_FE_FUNCG = 27, SK_FE_FUNCB = 28, SK_FE_FUNCA = 29,
    SK_FE_MORPH = 30
};

/* semantic_svg_attributes[] indices */
enum {
    SA_VIEWBOX = 0, SA_D = 1, SA_CX = 2, SA_CY = 3, SA_R = 4,
    SA_X = 5, SA_Y = 6, SA_WIDTH = 7, SA_HEIGHT = 8, SA_RX = 9, SA_RY = 10,
    SA_X1 = 11, SA_Y1 = 12, SA_X2 = 13, SA_Y2 = 14, SA_POINTS = 15,
    SA_FILL = 16, SA_STROKE = 17, SA_STROKE_WIDTH = 18,
    SA_FILL_RULE = 21, SA_CLIP_RULE = 22, SA_OPACITY = 23, SA_TRANSFORM = 24,
    SA_FILL_OPACITY = 25, SA_ID = 28, SA_OFFSET = 29, SA_STOP_COLOR = 30,
    SA_STOP_OPACITY = 31, SA_GRAD_UNITS = 32, SA_CP_UNITS = 36,
    SA_MASK_UNITS = 37, SA_MASK_CUNITS = 38, SA_MASK_TYPE = 39,
    SA_FILT_UNITS = 42, SA_PRIM_UNITS = 43, SA_COLOR_INTERP = 44,
    SA_IN = 45, SA_IN2 = 46, SA_RESULT = 47, SA_STD_DEV = 48,
    SA_DX = 50, SA_DY = 51, SA_TYPE = 52, SA_VALUES = 53,
    SA_FLOOD_COLOR = 54, SA_FLOOD_OP = 55, SA_OPERATOR = 56,
    SA_MODE = 61, SA_TABLE_VALUES = 62, SA_SLOPE = 63, SA_INTERCEPT = 64,
    SA_RADIUS = 67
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

    LpViewMirror *m = &app.mirror;
    lc_add(m, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Hidden SVG <defs> container (display: none) */
    add_svg(m, 10, 1, SK_SVG, "svg-defs", NULL, 0);
    add_svg(m, 11, 10, SK_DEFS, "", NULL, 0);

    /* 1. #cp-star (userSpaceOnUse 5-point star + circle in 174x88 box) */
    {
        const SvgAttr cp[] = { { SA_ID, "cp-star" } };
        const SvgAttr poly[] = { { SA_POINTS, "48,6 59,32 87,32 64,49 73,77 48,60 23,77 32,49 9,32 37,32" } };
        const SvgAttr circ[] = { { SA_CX, "134" }, { SA_CY, "44" }, { SA_R, "32" } };
        add_svg(m, 20, 11, SK_CLIP, "", cp, 1);
        add_svg(m, 21, 20, SK_POLYGON, "", poly, 1);
        add_svg(m, 22, 20, SK_CIRCLE, "", circ, 3);
    }

    /* 2. #cp-bbox-donut (objectBoundingBox + clip-rule="evenodd" multi-subpath donut) */
    {
        const SvgAttr cp[] = { { SA_ID, "cp-bbox-donut" }, { SA_CP_UNITS, "objectBoundingBox" } };
        const SvgAttr dp[] = {
            { SA_CLIP_RULE, "evenodd" },
            { SA_D, "M 0.06 0.08 H 0.94 V 0.92 H 0.06 Z M 0.32 0.28 H 0.68 V 0.72 H 0.32 Z" }
        };
        add_svg(m, 23, 11, SK_CLIP, "", cp, 2);
        add_svg(m, 24, 23, SK_PATH, "", dp, 2);
    }

    /* 3. #cp-empty */
    {
        const SvgAttr cp[] = { { SA_ID, "cp-empty" } };
        add_svg(m, 26, 11, SK_CLIP, "", cp, 1);
    }

    /* 4. #msk-lum (luminance mask: white left, mid-gray middle, black right, white circle center) */
    {
        const SvgAttr mk[] = { { SA_ID, "msk-lum" } };
        const SvgAttr r1[] = { { SA_X, "0" }, { SA_Y, "0" }, { SA_WIDTH, "58" }, { SA_HEIGHT, "88" }, { SA_FILL, "#ffffff" } };
        const SvgAttr r2[] = { { SA_X, "58" }, { SA_Y, "0" }, { SA_WIDTH, "58" }, { SA_HEIGHT, "88" }, { SA_FILL, "#808080" } };
        const SvgAttr r3[] = { { SA_X, "116" }, { SA_Y, "0" }, { SA_WIDTH, "58" }, { SA_HEIGHT, "88" }, { SA_FILL, "#000000" } };
        const SvgAttr c1[] = { { SA_CX, "130" }, { SA_CY, "44" }, { SA_R, "24" }, { SA_FILL, "#ffffff" } };
        add_svg(m, 30, 11, SK_MASK, "", mk, 1);
        add_svg(m, 31, 30, SK_RECT, "", r1, 5);
        add_svg(m, 32, 30, SK_RECT, "", r2, 5);
        add_svg(m, 33, 30, SK_RECT, "", r3, 5);
        add_svg(m, 34, 30, SK_CIRCLE, "", c1, 4);
    }

    /* 5. #msk-alpha (mask-type="alpha") & #msk-lum2 (overridden by CSS mask-mode: alpha) */
    {
        const SvgAttr mk[] = { { SA_ID, "msk-alpha" }, { SA_MASK_TYPE, "alpha" } };
        const SvgAttr r1[] = { { SA_X, "0" }, { SA_Y, "0" }, { SA_WIDTH, "42" }, { SA_HEIGHT, "88" }, { SA_FILL, "#000000" } };
        const SvgAttr r2[] = { { SA_X, "42" }, { SA_Y, "0" }, { SA_WIDTH, "40" }, { SA_HEIGHT, "88" }, { SA_FILL, "#000000" }, { SA_FILL_OPACITY, "0.45" } };
        add_svg(m, 35, 11, SK_MASK, "", mk, 2);
        add_svg(m, 36, 35, SK_RECT, "", r1, 5);
        add_svg(m, 37, 35, SK_RECT, "", r2, 6);

        const SvgAttr mk2[] = { { SA_ID, "msk-lum2" } };
        const SvgAttr c2[] = { { SA_CX, "41" }, { SA_CY, "44" }, { SA_R, "32" }, { SA_FILL, "#000000" } };
        add_svg(m, 38, 11, SK_MASK, "", mk2, 1);
        add_svg(m, 39, 38, SK_CIRCLE, "", c2, 4);
    }

    /* 6. #grad-mask + #msk-grad (linearGradient white->black + white stroked circle) */
    {
        const SvgAttr lg[] = { { SA_ID, "grad-mask" }, { SA_X1, "0" }, { SA_Y1, "0" }, { SA_X2, "1" }, { SA_Y2, "0" } };
        const SvgAttr s0[] = { { SA_OFFSET, "0%" }, { SA_STOP_COLOR, "#ffffff" } };
        const SvgAttr s1[] = { { SA_OFFSET, "100%" }, { SA_STOP_COLOR, "#000000" } };
        add_svg(m, 40, 11, SK_LGRAD, "", lg, 5);
        add_svg(m, 41, 40, SK_STOP, "", s0, 2);
        add_svg(m, 42, 40, SK_STOP, "", s1, 2);

        const SvgAttr mk[] = { { SA_ID, "msk-grad" } };
        const SvgAttr r1[] = { { SA_X, "0" }, { SA_Y, "0" }, { SA_WIDTH, "174" }, { SA_HEIGHT, "88" }, { SA_FILL, "url(#grad-mask)" } };
        const SvgAttr c1[] = { { SA_CX, "132" }, { SA_CY, "44" }, { SA_R, "24" }, { SA_FILL, "none" }, { SA_STROKE, "#ffffff" }, { SA_STROKE_WIDTH, "10" } };
        add_svg(m, 43, 11, SK_MASK, "", mk, 1);
        add_svg(m, 44, 43, SK_RECT, "", r1, 5);
        add_svg(m, 45, 43, SK_CIRCLE, "", c1, 6);
    }

    /* 7. #f-cmat-srgb vs #f-cmat-lin (scale 0.5 + swap R/B in sRGB vs linearRGB) */
    {
        const SvgAttr fs[] = { { SA_ID, "f-cmat-srgb" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr fl[] = { { SA_ID, "f-cmat-lin" } };
        const SvgAttr cm[] = { { SA_TYPE, "matrix" }, { SA_VALUES, "0 0 0.5 0 0  0 0.5 0 0 0  0.5 0 0 0 0  0 0 0 1 0" } };
        add_svg(m, 50, 11, SK_FILTER, "", fs, 2);
        add_svg(m, 51, 50, SK_FE_CMAT, "", cm, 2);
        add_svg(m, 52, 11, SK_FILTER, "", fl, 1);
        add_svg(m, 53, 52, SK_FE_CMAT, "", cm, 2);
    }

    /* 8. #f-blur-x (anisotropic stdDeviation="5 0") & #f-drop (feDropShadow) */
    {
        const SvgAttr fb[] = { { SA_ID, "f-blur-x" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr bl[] = { { SA_STD_DEV, "5 0" } };
        add_svg(m, 54, 11, SK_FILTER, "", fb, 2);
        add_svg(m, 55, 54, SK_FE_BLUR, "", bl, 1);

        const SvgAttr fd[] = { { SA_ID, "f-drop" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr ds[] = { { SA_DX, "6" }, { SA_DY, "5" }, { SA_STD_DEV, "3" }, { SA_FLOOD_COLOR, "#1d4ed8" }, { SA_FLOOD_OP, "0.85" } };
        add_svg(m, 56, 11, SK_FILTER, "", fd, 2);
        add_svg(m, 57, 56, SK_FE_DROP, "", ds, 5);
    }

    /* 9. #f-graph (feFlood + feOffset + feComposite in + feBlend screen + feMerge) */
    {
        const SvgAttr fg[] = { { SA_ID, "f-graph" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr p1[] = { { SA_FLOOD_COLOR, "#10b981" }, { SA_FLOOD_OP, "1" }, { SA_RESULT, "fl" } };
        const SvgAttr p2[] = { { SA_IN, "SourceAlpha" }, { SA_DX, "12" }, { SA_DY, "8" }, { SA_RESULT, "off" } };
        const SvgAttr p3[] = { { SA_IN, "fl" }, { SA_IN2, "off" }, { SA_OPERATOR, "in" }, { SA_RESULT, "sh" } };
        const SvgAttr p4[] = { { SA_IN, "SourceGraphic" }, { SA_IN2, "sh" }, { SA_MODE, "screen" }, { SA_RESULT, "bl" } };
        const SvgAttr mn1[] = { { SA_IN, "sh" } };
        const SvgAttr mn2[] = { { SA_IN, "bl" } };
        add_svg(m, 60, 11, SK_FILTER, "", fg, 2);
        add_svg(m, 61, 60, SK_FE_FLOOD, "", p1, 3);
        add_svg(m, 62, 60, SK_FE_OFF, "", p2, 4);
        add_svg(m, 63, 60, SK_FE_COMP, "", p3, 4);
        add_svg(m, 64, 60, SK_FE_BLEND, "", p4, 4);
        add_svg(m, 65, 60, SK_FE_MERGE, "", NULL, 0);
        add_svg(m, 66, 65, SK_FE_MNODE, "", mn1, 1);
        add_svg(m, 67, 65, SK_FE_MNODE, "", mn2, 1);
    }

    /* 10. #f-ctran (discrete posterize) & #f-morph (dilate radius=4) */
    {
        const SvgAttr fc[] = { { SA_ID, "f-ctran" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr tv[] = { { SA_TYPE, "discrete" }, { SA_TABLE_VALUES, "0 0.5 1" } };
        add_svg(m, 70, 11, SK_FILTER, "", fc, 2);
        add_svg(m, 71, 70, SK_FE_CTRAN, "", NULL, 0);
        add_svg(m, 72, 71, SK_FE_FUNCR, "", tv, 2);
        add_svg(m, 73, 71, SK_FE_FUNCG, "", tv, 2);
        add_svg(m, 74, 71, SK_FE_FUNCB, "", tv, 2);

        const SvgAttr fm[] = { { SA_ID, "f-morph" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr mo[] = { { SA_OPERATOR, "dilate" }, { SA_RADIUS, "4" } };
        add_svg(m, 75, 11, SK_FILTER, "", fm, 2);
        add_svg(m, 76, 75, SK_FE_MORPH, "", mo, 2);
    }

    /* 11. #f-bd (backdrop-filter: blur(4) + tint) */
    {
        const SvgAttr fb[] = { { SA_ID, "f-bd" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr bl[] = { { SA_STD_DEV, "3" } };
        const SvgAttr cm[] = { { SA_TYPE, "saturate" }, { SA_VALUES, "0.2" } };
        add_svg(m, 80, 11, SK_FILTER, "", fb, 2);
        add_svg(m, 81, 80, SK_FE_BLUR, "", bl, 1);
        add_svg(m, 82, 80, SK_FE_CMAT, "", cm, 2);
    }

    /* 12. Tailwind v4.3.5 targets: #tw-cp, #tw-mask, #tw-flt */
    {
        const SvgAttr cp[] = { { SA_ID, "tw-cp" }, { SA_CP_UNITS, "objectBoundingBox" } };
        const SvgAttr poly[] = { { SA_POINTS, "0.5,0.05 0.95,0.5 0.5,0.95 0.05,0.5" } };
        add_svg(m, 85, 11, SK_CLIP, "", cp, 2);
        add_svg(m, 86, 85, SK_POLYGON, "", poly, 1);

        const SvgAttr mk[] = { { SA_ID, "tw-mask" }, { SA_MASK_TYPE, "alpha" } };
        const SvgAttr c1[] = { { SA_CX, "26" }, { SA_CY, "42" }, { SA_R, "22" }, { SA_FILL, "#000000" } };
        add_svg(m, 87, 11, SK_MASK, "", mk, 2);
        add_svg(m, 88, 87, SK_CIRCLE, "", c1, 4);

        const SvgAttr fl[] = { { SA_ID, "tw-flt" }, { SA_COLOR_INTERP, "sRGB" } };
        const SvgAttr cm[] = { { SA_TYPE, "hueRotate" }, { SA_VALUES, "120" } };
        add_svg(m, 89, 11, SK_FILTER, "", fl, 2);
        add_svg(m, 90, 89, SK_FE_CMAT, "", cm, 2);
    }

    /* Panels 1..12 */
    /* P1: clip-path: url(#cp-star) */
    lc_add(m, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(m, LC_CONTAINER, 101, 100, NULL, "swatch grad-warm cp-star");

    /* P2: clip-path: url(#cp-bbox-donut) */
    lc_add(m, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(m, LC_CONTAINER, 111, 110, NULL, "swatch grad-cool cp-donut");

    /* P3: clip-path #missing (unclipped) vs #cp-empty (clipped out) */
    lc_add(m, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(m, LC_CONTAINER, 121, 120, NULL, "half-l grad-emerald cp-missing");
    lc_add(m, LC_CONTAINER, 122, 120, NULL, "half-r grad-warm cp-empty");

    /* P4: mask-image: url(#msk-lum) */
    lc_add(m, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(m, LC_CONTAINER, 131, 130, NULL, "swatch grad-indigo msk-lum");

    /* P5: mask-type="alpha" + CSS mask-mode: alpha override */
    lc_add(m, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(m, LC_CONTAINER, 141, 140, NULL, "half-l grad-warm msk-alpha");
    lc_add(m, LC_CONTAINER, 142, 140, NULL, "half-r grad-cool msk-override");

    /* P6: mask-image: url(#msk-grad) with linearGradient + stroked ring */
    lc_add(m, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(m, LC_CONTAINER, 151, 150, NULL, "swatch grad-sunset msk-grad");

    /* P7: filter: url(#f-cmat-srgb) vs url(#f-cmat-lin) */
    lc_add(m, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(m, LC_CONTAINER, 161, 160, NULL, "half-l grad-rgb flt-srgb");
    lc_add(m, LC_CONTAINER, 162, 160, NULL, "half-r grad-rgb flt-lin");

    /* P8: anisotropic feGaussianBlur + feDropShadow */
    lc_add(m, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(m, LC_CONTAINER, 171, 170, NULL, "badge-l flt-blur-x");
    lc_add(m, LC_CONTAINER, 172, 170, NULL, "badge-r flt-drop");

    /* P9: multi-primitive SVG filter graph */
    lc_add(m, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(m, LC_CONTAINER, 181, 180, NULL, "graph-card flt-graph");

    /* P10: feComponentTransfer posterize + feMorphology dilate */
    lc_add(m, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(m, LC_CONTAINER, 191, 190, NULL, "half-l grad-rgb flt-ctran");
    lc_add(m, LC_CONTAINER, 192, 190, NULL, "morph-wrap");
    lc_add(m, LC_CONTAINER, 193, 192, NULL, "morph-dot flt-morph");

    /* P11: backdrop-filter: url(#f-bd) + filter: url(#missing) invert(1) */
    lc_add(m, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(m, LC_CONTAINER, 201, 200, NULL, "bd-bg");
    lc_add(m, LC_CONTAINER, 202, 201, NULL, "bd-stripe-1");
    lc_add(m, LC_CONTAINER, 203, 201, NULL, "bd-stripe-2");
    lc_add(m, LC_CONTAINER, 204, 201, NULL, "bd-stripe-3");
    lc_add(m, LC_CONTAINER, 205, 201, NULL, "bd-glass");
    lc_add(m, LC_CONTAINER, 206, 200, NULL, "half-r grad-warm flt-miss-inv");

    /* P12: Live Tailwind CSS v4.3.5 arbitrary url(#...) utilities */
    lc_add(m, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(m, LC_CONTAINER, 211, 210, NULL, "tw-tile grad-warm [clip-path:url(#tw-cp)]");
    lc_add(m, LC_CONTAINER, 212, 210, NULL, "tw-tile grad-cool [mask-image:url(#tw-mask)] mask-type-alpha");
    lc_add(m, LC_CONTAINER, 213, 210, NULL, "tw-tile grad-sunset [filter:url(#tw-flt)]");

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
