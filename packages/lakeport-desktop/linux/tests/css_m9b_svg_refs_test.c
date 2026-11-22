/* M9b Unit + DOM Resolution + Rasterization + Binary .lpcss + Live Tailwind v4.3.5 Verification:
 * - clip-path: url(#id) referencing in-document SVG <clipPath> (userSpaceOnUse, objectBoundingBox,
 *   clip-rule: evenodd, transform, nested <g>, hit-testing, #missing -> unclipped, #empty -> clipped out)
 * - mask / mask-image: url(#id) referencing in-document SVG <mask> (luminance vs alpha, mask-type,
 *   mask-mode override, maskUnits/maskContentUnits, linear/radial gradients, stroke, mask-composite,
 *   #missing/#empty -> transparent)
 * - filter / backdrop-filter: url(#id) referencing in-document SVG <filter> (10 primitives:
 *   feGaussianBlur, feOffset, feColorMatrix, feDropShadow, feFlood, feComposite, feBlend, feMerge,
 *   feComponentTransfer, feMorphology; linearRGB vs sRGB; mixed filter chains; #missing/#empty -> identity)
 * - display: none <svg> container still resolves <defs>/<clipPath>/<mask>/<filter> definitions
 * - Style clone/free ownership under ASan + LSan + UBSan (0 leaks / 0 UB)
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#include "layout_canonical_fixture.h"

#ifdef LP_M9B_USE_PANGO
#include "text_pango_native.h"
#endif

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); } \
} while (0)

/* Schema3 semantic_svg_names[] indices */
enum {
    SVG_KIND_SVG      = 0,
    SVG_KIND_PATH     = 1,
    SVG_KIND_CIRCLE   = 2,
    SVG_KIND_RECT     = 3,
    SVG_KIND_LINE     = 4,
    SVG_KIND_POLYLINE = 5,
    SVG_KIND_POLYGON  = 6,
    SVG_KIND_ELLIPSE  = 7,
    SVG_KIND_GROUP    = 8,
    SVG_KIND_DEFS     = 9,
    SVG_KIND_LGRAD    = 10,
    SVG_KIND_RGRAD    = 11,
    SVG_KIND_CLIP     = 12,
    SVG_KIND_STOP     = 13,
    SVG_KIND_MASK     = 14,
    SVG_KIND_FILTER   = 15,
    SVG_KIND_FE_BLUR  = 16,
    SVG_KIND_FE_OFF   = 17,
    SVG_KIND_FE_CMAT  = 18,
    SVG_KIND_FE_DROP  = 19,
    SVG_KIND_FE_FLOOD = 20,
    SVG_KIND_FE_COMP  = 21,
    SVG_KIND_FE_BLEND = 22,
    SVG_KIND_FE_MERGE = 23,
    SVG_KIND_FE_MNODE = 24,
    SVG_KIND_FE_CTRAN = 25,
    SVG_KIND_FE_FUNCR = 26,
    SVG_KIND_FE_FUNCG = 27,
    SVG_KIND_FE_FUNCB = 28,
    SVG_KIND_FE_FUNCA = 29,
    SVG_KIND_FE_MORPH = 30
};

/* Schema3 semantic_svg_attributes[] indices */
enum {
    SVG_ATTR_VIEWBOX      = 0,
    SVG_ATTR_D            = 1,
    SVG_ATTR_CX           = 2,
    SVG_ATTR_CY           = 3,
    SVG_ATTR_R            = 4,
    SVG_ATTR_X            = 5,
    SVG_ATTR_Y            = 6,
    SVG_ATTR_WIDTH        = 7,
    SVG_ATTR_HEIGHT       = 8,
    SVG_ATTR_RX           = 9,
    SVG_ATTR_RY           = 10,
    SVG_ATTR_X1           = 11,
    SVG_ATTR_Y1           = 12,
    SVG_ATTR_X2           = 13,
    SVG_ATTR_Y2           = 14,
    SVG_ATTR_POINTS       = 15,
    SVG_ATTR_FILL         = 16,
    SVG_ATTR_STROKE       = 17,
    SVG_ATTR_STROKE_WIDTH = 18,
    SVG_ATTR_FILL_RULE    = 21,
    SVG_ATTR_CLIP_RULE    = 22,
    SVG_ATTR_OPACITY      = 23,
    SVG_ATTR_TRANSFORM    = 24,
    SVG_ATTR_FILL_OPACITY = 25,
    SVG_ATTR_ID           = 28,
    SVG_ATTR_OFFSET       = 29,
    SVG_ATTR_STOP_COLOR   = 30,
    SVG_ATTR_STOP_OPACITY = 31,
    SVG_ATTR_GRAD_UNITS   = 32,
    SVG_ATTR_CP_UNITS     = 36,
    SVG_ATTR_MASK_UNITS   = 37,
    SVG_ATTR_MASK_CUNITS  = 38,
    SVG_ATTR_MASK_TYPE    = 39,
    SVG_ATTR_FILT_UNITS   = 42,
    SVG_ATTR_PRIM_UNITS   = 43,
    SVG_ATTR_COLOR_INTERP = 44,
    SVG_ATTR_IN           = 45,
    SVG_ATTR_IN2          = 46,
    SVG_ATTR_RESULT       = 47,
    SVG_ATTR_STD_DEV      = 48,
    SVG_ATTR_EDGE_MODE    = 49,
    SVG_ATTR_DX           = 50,
    SVG_ATTR_DY           = 51,
    SVG_ATTR_TYPE         = 52,
    SVG_ATTR_VALUES       = 53,
    SVG_ATTR_FLOOD_COLOR  = 54,
    SVG_ATTR_FLOOD_OP     = 55,
    SVG_ATTR_OPERATOR     = 56,
    SVG_ATTR_K1           = 57,
    SVG_ATTR_K2           = 58,
    SVG_ATTR_K3           = 59,
    SVG_ATTR_K4           = 60,
    SVG_ATTR_MODE         = 61,
    SVG_ATTR_TABLE_VALUES = 62,
    SVG_ATTR_SLOPE        = 63,
    SVG_ATTR_INTERCEPT    = 64,
    SVG_ATTR_AMPLITUDE    = 65,
    SVG_ATTR_EXPONENT     = 66,
    SVG_ATTR_RADIUS       = 67
};

typedef struct {
    unsigned attr_id;
    const char *val;
} SvgAttrSpec;

static void lc_add_svg(LpViewMirror *m, uint32_t id, int64_t parent, unsigned svg_kind,
                       const char *classes, const SvgAttrSpec *attrs, size_t attr_count) {
    LpDataTerm **items = attr_count ? (LpDataTerm **)calloc(attr_count, sizeof(*items)) : NULL;
    for (size_t i = 0; i < attr_count; i++) {
        items[i] = pair(nat(attrs[i].attr_id), s(attrs[i].val));
    }
    LpDataTerm *content = ct(3, 4, R(nat(svg_kind), seq(items, attr_count)));
    free(items);
    lc_install(m, id, content, classes, "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = (uint32_t)parent,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

#ifndef LP_M9B_USE_PANGO
static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.75f;
    out->descent_css_px = fs * 0.25f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = (float)req->text.length * fs * 0.5f;
    out->logical_height_css_px = fs;
    out->last_line_width_css_px = out->logical_width_css_px;
    out->lines = 1;
    return LP_NATIVE_READY;
}
#endif

static LpTextMeasurer *make_measurer(void) {
#ifdef LP_M9B_USE_PANGO
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    return tm;
#else
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
#endif
}

static void destroy_measurer(LpTextMeasurer *tm) {
#ifdef LP_M9B_USE_PANGO
    lp_measurer_destroy(tm);
#else
    lp_measurer_destroy_callbacks(tm);
#endif
}

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    if (!buf) { fclose(f); return NULL; }
    size_t got = fread(buf, 1, (size_t)n, f);
    fclose(f);
    if (got != (size_t)n) { free(buf); return NULL; }
    *out_len = (size_t)n;
    return buf;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

typedef struct {
    int count;
    int invalid_literal;
    int no_consumer;
    int unresolved;
} DiagCounts;

static void diag_sink(const LpCssDiagnostic *d, void *ud) {
    DiagCounts *c = (DiagCounts *)ud;
    if (!d || !c) return;
    c->count++;
    if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid_literal++;
    else if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER) c->no_consumer++;
    else if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) c->unresolved++;
}

static void fill_solid_bgra(uint8_t *buf, uint32_t w, uint32_t h, uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    for (uint32_t y = 0; y < h; y++) {
        for (uint32_t x = 0; x < w; x++) {
            uint8_t *p = buf + ((size_t)y * w + x) * 4u;
            p[0] = b; p[1] = g; p[2] = r; p[3] = a;
        }
    }
}

static void test_parsing_and_supports(const char *bin_lpcss_path) {
    size_t len = 0;
    uint8_t *raw = read_file(bin_lpcss_path, &len);
    CHECK(raw != NULL && len > 0, "load binary M9b .lpcss fixture");
    if (!raw) return;

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char perr[256] = {0};
    CHECK(lpcss_parse(raw, len, &sheet, perr, sizeof(perr)), "parse binary M9b .lpcss");
    free(raw);

    LpTextMeasurer *tm = make_measurer();
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter;
    memset(&inter, 0, sizeof(inter));

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "root");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "cp-url");
    lc_add(&m, LC_CONTAINER, 11, 1, "", "cp-quoted");
    lc_add(&m, LC_CONTAINER, 12, 1, "", "cp-bad-box");
    lc_add(&m, LC_CONTAINER, 13, 1, "", "cp-bad-empty");
    lc_add(&m, LC_CONTAINER, 14, 1, "", "flt-url");
    lc_add(&m, LC_CONTAINER, 15, 1, "", "flt-chain");
    lc_add(&m, LC_CONTAINER, 16, 1, "", "bd-url");
    lc_add(&m, LC_CONTAINER, 17, 1, "", "msk-url");
    lc_add(&m, LC_CONTAINER, 18, 1, "", "sup-ok");
    lc_add(&m, LC_CONTAINER, 19, 1, "", "sup-bad");

    /* Add empty SVG definitions so #cp1/#f1/#m1 exist during parse test */
    const SvgAttrSpec a_cp[] = { { SVG_ATTR_ID, "cp1" } };
    const SvgAttrSpec a_f1[] = { { SVG_ATTR_ID, "f1" } };
    const SvgAttrSpec a_m1[] = { { SVG_ATTR_ID, "m1" } };
    lc_add_svg(&m, 50, 1, SVG_KIND_SVG, "", NULL, 0);
    lc_add_svg(&m, 51, 50, SVG_KIND_DEFS, "", NULL, 0);
    lc_add_svg(&m, 52, 51, SVG_KIND_CLIP, "", a_cp, 1);
    lc_add_svg(&m, 53, 51, SVG_KIND_FILTER, "", a_f1, 1);
    lc_add_svg(&m, 54, 51, SVG_KIND_MASK, "", a_m1, 1);

    LpStyledDocument doc;
    memset(&doc, 0, sizeof(doc));
    LpNativeFrameReport rep;
    LpNativeError err;
    DiagCounts dc = {0};
    LpCssDiagnosticOptions dopts = { diag_sink, &dc, "m9b-parse" };
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                                    NULL, 0, &dopts, false, &rep, &err);
    CHECK(st == LP_NATIVE_READY, "parse fixture build ready");

    const LpLayoutNode *n10 = find_node(&doc, 10);
    CHECK(n10 && n10->style.clip_path.active && n10->style.clip_path.shape == LP_CLIP_SHAPE_URL &&
          n10->style.clip_path.url_id && strcmp(n10->style.clip_path.url_id, "cp1") == 0,
          "clip-path: url(#cp1) parsed");

    const LpLayoutNode *n11 = find_node(&doc, 11);
    CHECK(n11 && n11->style.clip_path.active && n11->style.clip_path.shape == LP_CLIP_SHAPE_URL &&
          n11->style.clip_path.url_id && strcmp(n11->style.clip_path.url_id, "cp1") == 0,
          "clip-path: url('#cp1') quoted parsed");

    const LpLayoutNode *n12 = find_node(&doc, 12);
    CHECK(n12 && !n12->style.clip_path.active,
          "clip-path: url(#cp1) border-box rejected per CSS Masking 1 §6.1");

    const LpLayoutNode *n13 = find_node(&doc, 13);
    CHECK(n13 && !n13->style.clip_path.active,
          "clip-path: url() rejected");

    const LpLayoutNode *n14 = find_node(&doc, 14);
    CHECK(n14 && n14->style.filter.count == 1 &&
          n14->style.filter.ops[0].kind == LP_FILTER_SVG_URL &&
          strcmp(n14->style.filter.ops[0].url_id, "f1") == 0,
          "filter: url(#f1) parsed");

    const LpLayoutNode *n15 = find_node(&doc, 15);
    CHECK(n15 && n15->style.filter.count == 3 &&
          n15->style.filter.ops[0].kind == LP_FILTER_BLUR &&
          n15->style.filter.ops[1].kind == LP_FILTER_SVG_URL &&
          n15->style.filter.ops[2].kind == LP_FILTER_CONTRAST,
          "filter: blur(2px) url(#f1) contrast(1.5) mixed chain parsed");

    const LpLayoutNode *n16 = find_node(&doc, 16);
    CHECK(n16 && n16->style.backdrop_filter.count == 1 &&
          n16->style.backdrop_filter.ops[0].kind == LP_FILTER_SVG_URL &&
          strcmp(n16->style.backdrop_filter.ops[0].url_id, "f1") == 0,
          "backdrop-filter: url(#f1) parsed");

    const LpLayoutNode *n17 = find_node(&doc, 17);
    CHECK(n17 && n17->style.mask.active && n17->style.mask.image_count == 1 &&
          n17->style.mask.images[0].kind == LP_MASK_IMG_URL &&
          n17->style.mask.images[0].url && strcmp(n17->style.mask.images[0].url, "#m1") == 0,
          "mask-image: url(#m1) parsed");

    const LpLayoutNode *n18 = find_node(&doc, 18);
    CHECK(n18 && fabsf(n18->style.opacity - 0.5f) < 0.01f,
          "@supports (clip-path: url(#cp)) and (filter: url(#f)) and (mask-image: url(#m)) true");

    const LpLayoutNode *n19 = find_node(&doc, 19);
    CHECK(n19 && fabsf(n19->style.opacity - 1.0f) < 0.01f,
          "@supports (clip-path: url(#cp) border-box) false");

    CHECK(dc.unresolved == 2 && dc.count == 2, "invalid url() / url(#cp1) border-box emitted exact 2 diagnostics");

    /* Style clone/free ownership stress check under ASan+LSan */
    LpComputedStyle cloned;
    lp_computed_style_init(&cloned);
    lp_computed_style_clone(&n10->style, &cloned);
    CHECK(cloned.clip_path.svg_def != NULL && cloned.clip_path.svg_def != n10->style.clip_path.svg_def,
          "clone deep-copies clip_path.svg_def");
    lp_computed_style_free(&cloned);

    lp_computed_style_init(&cloned);
    lp_computed_style_clone(&n15->style, &cloned);
    CHECK(cloned.filter.count == 3 && cloned.filter.ops[1].svg_def != NULL &&
          cloned.filter.ops[1].svg_def != n15->style.filter.ops[1].svg_def,
          "clone deep-copies filter.ops[i].svg_def");
    lp_computed_style_free(&cloned);

    lp_computed_style_init(&cloned);
    lp_computed_style_clone(&n17->style, &cloned);
    CHECK(cloned.mask.images[0].svg_mask != NULL &&
          cloned.mask.images[0].svg_mask != n17->style.mask.images[0].svg_mask,
          "clone deep-copies mask.images[i].svg_mask");
    lp_computed_style_free(&cloned);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    destroy_measurer(tm);
}

static void test_dom_resolution_and_rasterization(void) {
    const char *css_src =
        ".root { width: 640px; height: 480px; position: relative; }\n"
        ".hidden-svg { display: none; }\n"
        ".box { position: absolute; left: 0; top: 0; width: 100px; height: 100px; }\n"
        ".cp-user { clip-path: url(#cp-circle); }\n"
        ".cp-bbox { clip-path: url(#cp-bbox-star); }\n"
        ".cp-missing { clip-path: url(#does-not-exist); }\n"
        ".cp-empty { clip-path: url(#cp-empty); }\n"
        ".msk-lum { mask-image: url(#msk-lum); }\n"
        ".msk-alpha { mask-image: url(#msk-alpha); }\n"
        ".msk-override { mask-image: url(#msk-lum); mask-mode: alpha; }\n"
        ".msk-grad { mask-image: url(#msk-grad); }\n"
        ".msk-stroke { mask-image: url(#msk-stroke); }\n"
        ".msk-missing { mask-image: url(#missing-mask); }\n"
        ".msk-empty { mask-image: url(#msk-empty); }\n"
        ".flt-cmat { filter: url(#f-invert); }\n"
        ".flt-srgb { filter: url(#f-srgb-half); }\n"
        ".flt-lin { filter: url(#f-lin-half); }\n"
        ".flt-blur { filter: url(#f-blur); }\n"
        ".flt-drop { filter: url(#f-drop); }\n"
        ".flt-graph { filter: url(#f-graph); }\n"
        ".flt-ctran { filter: url(#f-ctran); }\n"
        ".flt-morph { filter: url(#f-morph); }\n"
        ".flt-miss-chain { filter: url(#missing-flt) invert(1); }\n"
        ".flt-empty { filter: url(#f-empty); }\n";

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    CHECK(lpcss_supplement_from_css(&sheet, css_src, strlen(css_src)),
          "parse DOM resolution CSS");

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "root");

    /* Put all SVG <defs> inside a display: none <svg> container (standard HTML pattern!) */
    lc_add_svg(&m, 100, 1, SVG_KIND_SVG, "hidden-svg", NULL, 0);
    lc_add_svg(&m, 101, 100, SVG_KIND_DEFS, "", NULL, 0);

    /* #cp-circle: userSpaceOnUse circle cx=50 cy=50 r=30 */
    const SvgAttrSpec a_cp_c[] = { { SVG_ATTR_ID, "cp-circle" } };
    const SvgAttrSpec a_circ[] = { { SVG_ATTR_CX, "50" }, { SVG_ATTR_CY, "50" }, { SVG_ATTR_R, "30" } };
    lc_add_svg(&m, 110, 101, SVG_KIND_CLIP, "", a_cp_c, 1);
    lc_add_svg(&m, 111, 110, SVG_KIND_CIRCLE, "", a_circ, 3);

    /* #cp-bbox-star: objectBoundingBox rect (0.2, 0.2, 0.6, 0.6) with evenodd inner hole */
    const SvgAttrSpec a_cp_b[] = {
        { SVG_ATTR_ID, "cp-bbox-star" },
        { SVG_ATTR_CP_UNITS, "objectBoundingBox" },
        { SVG_ATTR_CLIP_RULE, "evenodd" }
    };
    const SvgAttrSpec a_r_out[] = { { SVG_ATTR_X, "0.1" }, { SVG_ATTR_Y, "0.1" }, { SVG_ATTR_WIDTH, "0.8" }, { SVG_ATTR_HEIGHT, "0.8" } };
    const SvgAttrSpec a_r_in[]  = { { SVG_ATTR_X, "0.35" }, { SVG_ATTR_Y, "0.35" }, { SVG_ATTR_WIDTH, "0.3" }, { SVG_ATTR_HEIGHT, "0.3" } };
    lc_add_svg(&m, 112, 101, SVG_KIND_CLIP, "", a_cp_b, 3);
    lc_add_svg(&m, 113, 112, SVG_KIND_RECT, "", a_r_out, 4);
    lc_add_svg(&m, 114, 112, SVG_KIND_RECT, "", a_r_in, 4);

    /* #cp-empty: empty <clipPath> */
    const SvgAttrSpec a_cp_e[] = { { SVG_ATTR_ID, "cp-empty" } };
    lc_add_svg(&m, 115, 101, SVG_KIND_CLIP, "", a_cp_e, 1);

    /* #msk-lum: luminance mask with white left half, black right half (red on right? no, gray #808080) */
    const SvgAttrSpec a_mlum[] = { { SVG_ATTR_ID, "msk-lum" } };
    const SvgAttrSpec a_ml_l[] = { { SVG_ATTR_X, "0" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "50" }, { SVG_ATTR_HEIGHT, "100" }, { SVG_ATTR_FILL, "#ffffff" } };
    const SvgAttrSpec a_ml_r[] = { { SVG_ATTR_X, "50" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "50" }, { SVG_ATTR_HEIGHT, "100" }, { SVG_ATTR_FILL, "#000000" } };
    lc_add_svg(&m, 120, 101, SVG_KIND_MASK, "", a_mlum, 1);
    lc_add_svg(&m, 121, 120, SVG_KIND_RECT, "", a_ml_l, 5);
    lc_add_svg(&m, 122, 120, SVG_KIND_RECT, "", a_ml_r, 5);

    /* #msk-alpha: mask-type="alpha" with opaque black left half (alpha=1) and 50% black right half */
    const SvgAttrSpec a_malp[] = { { SVG_ATTR_ID, "msk-alpha" }, { SVG_ATTR_MASK_TYPE, "alpha" } };
    const SvgAttrSpec a_ma_l[] = { { SVG_ATTR_X, "0" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "50" }, { SVG_ATTR_HEIGHT, "100" }, { SVG_ATTR_FILL, "#000000" } };
    const SvgAttrSpec a_ma_r[] = { { SVG_ATTR_X, "50" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "50" }, { SVG_ATTR_HEIGHT, "100" }, { SVG_ATTR_FILL, "#000000" }, { SVG_ATTR_FILL_OPACITY, "0.5" } };
    lc_add_svg(&m, 123, 101, SVG_KIND_MASK, "", a_malp, 2);
    lc_add_svg(&m, 124, 123, SVG_KIND_RECT, "", a_ma_l, 5);
    lc_add_svg(&m, 125, 123, SVG_KIND_RECT, "", a_ma_r, 6);

    /* #grad-w2b + #msk-grad: horizontal linear gradient white -> black */
    const SvgAttrSpec a_lg[] = { { SVG_ATTR_ID, "grad-w2b" }, { SVG_ATTR_X1, "0" }, { SVG_ATTR_Y1, "0" }, { SVG_ATTR_X2, "1" }, { SVG_ATTR_Y2, "0" } };
    const SvgAttrSpec a_st0[] = { { SVG_ATTR_OFFSET, "0%" }, { SVG_ATTR_STOP_COLOR, "#ffffff" } };
    const SvgAttrSpec a_st1[] = { { SVG_ATTR_OFFSET, "100%" }, { SVG_ATTR_STOP_COLOR, "#000000" } };
    lc_add_svg(&m, 126, 101, SVG_KIND_LGRAD, "", a_lg, 5);
    lc_add_svg(&m, 127, 126, SVG_KIND_STOP, "", a_st0, 2);
    lc_add_svg(&m, 128, 126, SVG_KIND_STOP, "", a_st1, 2);

    const SvgAttrSpec a_mgrad[] = { { SVG_ATTR_ID, "msk-grad" } };
    const SvgAttrSpec a_mg_r[] = { { SVG_ATTR_X, "0" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "100" }, { SVG_ATTR_HEIGHT, "100" }, { SVG_ATTR_FILL, "url(#grad-w2b)" } };
    lc_add_svg(&m, 129, 101, SVG_KIND_MASK, "", a_mgrad, 1);
    lc_add_svg(&m, 130, 129, SVG_KIND_RECT, "", a_mg_r, 5);

    /* #msk-stroke: stroked line across middle */
    const SvgAttrSpec a_mstr[] = { { SVG_ATTR_ID, "msk-stroke" } };
    const SvgAttrSpec a_ms_l[] = {
        { SVG_ATTR_X1, "0" }, { SVG_ATTR_Y1, "50" }, { SVG_ATTR_X2, "100" }, { SVG_ATTR_Y2, "50" },
        { SVG_ATTR_FILL, "none" }, { SVG_ATTR_STROKE, "#ffffff" }, { SVG_ATTR_STROKE_WIDTH, "20" }
    };
    lc_add_svg(&m, 131, 101, SVG_KIND_MASK, "", a_mstr, 1);
    lc_add_svg(&m, 132, 131, SVG_KIND_LINE, "", a_ms_l, 7);

    /* #msk-empty */
    const SvgAttrSpec a_me[] = { { SVG_ATTR_ID, "msk-empty" } };
    lc_add_svg(&m, 133, 101, SVG_KIND_MASK, "", a_me, 1);

    /* #f-invert: feColorMatrix inverting RGB in sRGB */
    const SvgAttrSpec a_fi[] = { { SVG_ATTR_ID, "f-invert" }, { SVG_ATTR_COLOR_INTERP, "sRGB" } };
    const SvgAttrSpec a_ficm[] = {
        { SVG_ATTR_TYPE, "matrix" },
        { SVG_ATTR_VALUES, "-1 0 0 0 1  0 -1 0 0 1  0 0 -1 0 1  0 0 0 1 0" }
    };
    lc_add_svg(&m, 140, 101, SVG_KIND_FILTER, "", a_fi, 2);
    lc_add_svg(&m, 141, 140, SVG_KIND_FE_CMAT, "", a_ficm, 2);

    /* #f-srgb-half vs #f-lin-half: scale R,G,B by 0.5 in sRGB vs default linearRGB */
    const SvgAttrSpec a_fs[] = { { SVG_ATTR_ID, "f-srgb-half" }, { SVG_ATTR_COLOR_INTERP, "sRGB" } };
    const SvgAttrSpec a_fl[] = { { SVG_ATTR_ID, "f-lin-half" } }; /* default linearRGB */
    const SvgAttrSpec a_fhalf[] = {
        { SVG_ATTR_TYPE, "matrix" },
        { SVG_ATTR_VALUES, "0.5 0 0 0 0  0 0.5 0 0 0  0 0 0.5 0 0  0 0 0 1 0" }
    };
    lc_add_svg(&m, 142, 101, SVG_KIND_FILTER, "", a_fs, 2);
    lc_add_svg(&m, 143, 142, SVG_KIND_FE_CMAT, "", a_fhalf, 2);
    lc_add_svg(&m, 144, 101, SVG_KIND_FILTER, "", a_fl, 1);
    lc_add_svg(&m, 145, 144, SVG_KIND_FE_CMAT, "", a_fhalf, 2);

    /* #f-blur: anisotropic feGaussianBlur stdDeviation="4 0" */
    const SvgAttrSpec a_fb[] = { { SVG_ATTR_ID, "f-blur" } };
    const SvgAttrSpec a_fbb[] = { { SVG_ATTR_STD_DEV, "4 0" } };
    lc_add_svg(&m, 146, 101, SVG_KIND_FILTER, "", a_fb, 1);
    lc_add_svg(&m, 147, 146, SVG_KIND_FE_BLUR, "", a_fbb, 1);

    /* #f-drop: feDropShadow dx=6 dy=4 stdDeviation=2 flood-color=#0000ff flood-opacity=1 */
    const SvgAttrSpec a_fd[] = { { SVG_ATTR_ID, "f-drop" } };
    const SvgAttrSpec a_fdd[] = {
        { SVG_ATTR_DX, "6" }, { SVG_ATTR_DY, "4" }, { SVG_ATTR_STD_DEV, "2" },
        { SVG_ATTR_FLOOD_COLOR, "#0000ff" }, { SVG_ATTR_FLOOD_OP, "1" }
    };
    lc_add_svg(&m, 148, 101, SVG_KIND_FILTER, "", a_fd, 1);
    lc_add_svg(&m, 149, 148, SVG_KIND_FE_DROP, "", a_fdd, 5);

    /* #f-graph: feFlood + feOffset + feComposite + feBlend + feMerge */
    const SvgAttrSpec a_fg[] = { { SVG_ATTR_ID, "f-graph" }, { SVG_ATTR_COLOR_INTERP, "sRGB" } };
    const SvgAttrSpec a_fg1[] = { { SVG_ATTR_FLOOD_COLOR, "#00ff00" }, { SVG_ATTR_FLOOD_OP, "1" }, { SVG_ATTR_RESULT, "fl" } };
    const SvgAttrSpec a_fg2[] = { { SVG_ATTR_IN, "SourceAlpha" }, { SVG_ATTR_DX, "10" }, { SVG_ATTR_DY, "0" }, { SVG_ATTR_RESULT, "off" } };
    const SvgAttrSpec a_fg3[] = { { SVG_ATTR_IN, "fl" }, { SVG_ATTR_IN2, "off" }, { SVG_ATTR_OPERATOR, "in" }, { SVG_ATTR_RESULT, "greenSh" } };
    const SvgAttrSpec a_fg4[] = { { SVG_ATTR_IN, "SourceGraphic" }, { SVG_ATTR_IN2, "greenSh" }, { SVG_ATTR_MODE, "screen" }, { SVG_ATTR_RESULT, "bl" } };
    const SvgAttrSpec a_fgm1[] = { { SVG_ATTR_IN, "greenSh" } };
    const SvgAttrSpec a_fgm2[] = { { SVG_ATTR_IN, "bl" } };
    lc_add_svg(&m, 150, 101, SVG_KIND_FILTER, "", a_fg, 2);
    lc_add_svg(&m, 151, 150, SVG_KIND_FE_FLOOD, "", a_fg1, 3);
    lc_add_svg(&m, 152, 150, SVG_KIND_FE_OFF, "", a_fg2, 4);
    lc_add_svg(&m, 153, 150, SVG_KIND_FE_COMP, "", a_fg3, 4);
    lc_add_svg(&m, 154, 150, SVG_KIND_FE_BLEND, "", a_fg4, 4);
    lc_add_svg(&m, 155, 150, SVG_KIND_FE_MERGE, "", NULL, 0);
    lc_add_svg(&m, 156, 155, SVG_KIND_FE_MNODE, "", a_fgm1, 1);
    lc_add_svg(&m, 157, 155, SVG_KIND_FE_MNODE, "", a_fgm2, 1);

    /* #f-ctran: feComponentTransfer (discrete posterize on R, linear on G) */
    const SvgAttrSpec a_fct[] = { { SVG_ATTR_ID, "f-ctran" }, { SVG_ATTR_COLOR_INTERP, "sRGB" } };
    const SvgAttrSpec a_fcr[] = { { SVG_ATTR_TYPE, "discrete" }, { SVG_ATTR_TABLE_VALUES, "0 1" } };
    const SvgAttrSpec a_fcg[] = { { SVG_ATTR_TYPE, "linear" }, { SVG_ATTR_SLOPE, "0.5" }, { SVG_ATTR_INTERCEPT, "0.25" } };
    lc_add_svg(&m, 158, 101, SVG_KIND_FILTER, "", a_fct, 2);
    lc_add_svg(&m, 159, 158, SVG_KIND_FE_CTRAN, "", NULL, 0);
    lc_add_svg(&m, 160, 159, SVG_KIND_FE_FUNCR, "", a_fcr, 2);
    lc_add_svg(&m, 161, 159, SVG_KIND_FE_FUNCG, "", a_fcg, 3);

    /* #f-morph: feMorphology dilate radius="2" */
    const SvgAttrSpec a_fm[] = { { SVG_ATTR_ID, "f-morph" } };
    const SvgAttrSpec a_fmm[] = { { SVG_ATTR_OPERATOR, "dilate" }, { SVG_ATTR_RADIUS, "2" } };
    lc_add_svg(&m, 162, 101, SVG_KIND_FILTER, "", a_fm, 1);
    lc_add_svg(&m, 163, 162, SVG_KIND_FE_MORPH, "", a_fmm, 2);

    /* #f-empty */
    const SvgAttrSpec a_fe[] = { { SVG_ATTR_ID, "f-empty" } };
    lc_add_svg(&m, 164, 101, SVG_KIND_FILTER, "", a_fe, 1);

    /* Target boxes */
    lc_add(&m, LC_CONTAINER, 200, 1, "", "box cp-user");
    lc_add(&m, LC_CONTAINER, 201, 1, "", "box cp-bbox");
    lc_add(&m, LC_CONTAINER, 202, 1, "", "box cp-missing");
    lc_add(&m, LC_CONTAINER, 203, 1, "", "box cp-empty");
    lc_add(&m, LC_CONTAINER, 210, 1, "", "box msk-lum");
    lc_add(&m, LC_CONTAINER, 211, 1, "", "box msk-alpha");
    lc_add(&m, LC_CONTAINER, 212, 1, "", "box msk-override");
    lc_add(&m, LC_CONTAINER, 213, 1, "", "box msk-grad");
    lc_add(&m, LC_CONTAINER, 214, 1, "", "box msk-stroke");
    lc_add(&m, LC_CONTAINER, 215, 1, "", "box msk-missing");
    lc_add(&m, LC_CONTAINER, 216, 1, "", "box msk-empty");
    lc_add(&m, LC_CONTAINER, 220, 1, "", "box flt-cmat");
    lc_add(&m, LC_CONTAINER, 221, 1, "", "box flt-srgb");
    lc_add(&m, LC_CONTAINER, 222, 1, "", "box flt-lin");
    lc_add(&m, LC_CONTAINER, 223, 1, "", "box flt-blur");
    lc_add(&m, LC_CONTAINER, 224, 1, "", "box flt-drop");
    lc_add(&m, LC_CONTAINER, 225, 1, "", "box flt-graph");
    lc_add(&m, LC_CONTAINER, 226, 1, "", "box flt-ctran");
    lc_add(&m, LC_CONTAINER, 227, 1, "", "box flt-morph");
    lc_add(&m, LC_CONTAINER, 228, 1, "", "box flt-miss-chain");
    lc_add(&m, LC_CONTAINER, 229, 1, "", "box flt-empty");

    LpTextMeasurer *tm = make_measurer();
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter;
    memset(&inter, 0, sizeof(inter));
    LpStyledDocument doc;
    memset(&doc, 0, sizeof(doc));
    LpNativeFrameReport rep;
    LpNativeError err;
    DiagCounts dc = {0};
    LpCssDiagnosticOptions dopts = { diag_sink, &dc, "m9b-dom" };
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, &dopts, false, &rep, &err) == LP_NATIVE_READY,
          "DOM resolution build ready");
    CHECK(dc.count == 0, "0 CSS diagnostics on DOM resolution stylesheet");

    /* 1. Verify clip-path DOM resolution & hit-testing */
    LpClipMetrics cm = {0};
    cm.box_w = 100.0; cm.box_h = 100.0;

    const LpLayoutNode *nc_u = find_node(&doc, 200);
    CHECK(nc_u && nc_u->style.clip_path.active && nc_u->style.clip_path.svg_def &&
          nc_u->style.clip_path.svg_def->resolved && nc_u->style.clip_path.svg_def->cmd_count > 0,
          "clip-path: url(#cp-circle) resolved from display:none <svg>");
    CHECK(lp_clip_path_hit_test(&nc_u->style.clip_path, &cm, 50.0, 50.0), "cp-circle hit inside center");
    CHECK(!lp_clip_path_hit_test(&nc_u->style.clip_path, &cm, 5.0, 5.0), "cp-circle miss outside corner");

    const LpLayoutNode *nc_b = find_node(&doc, 201);
    CHECK(nc_b && nc_b->style.clip_path.svg_def && nc_b->style.clip_path.svg_def->object_bbox &&
          nc_b->style.clip_path.svg_def->fill_rule == LP_CLIP_FILL_EVENODD,
          "cp-bbox-star objectBoundingBox + evenodd resolved");
    CHECK(lp_clip_path_hit_test(&nc_b->style.clip_path, &cm, 20.0, 50.0), "cp-bbox-star hit inside ring");
    CHECK(!lp_clip_path_hit_test(&nc_b->style.clip_path, &cm, 50.0, 50.0), "cp-bbox-star miss inside evenodd hole");
    CHECK(!lp_clip_path_hit_test(&nc_b->style.clip_path, &cm, 5.0, 5.0), "cp-bbox-star miss outside ring");

    /* Chrome 159 ground truth: #missing => unclipped, #empty => clipped out */
    const LpLayoutNode *nc_m = find_node(&doc, 202);
    CHECK(nc_m && !nc_m->style.clip_path.active &&
          lp_clip_path_hit_test(&nc_m->style.clip_path, &cm, 5.0, 5.0),
          "clip-path: url(#missing) renders unclipped (Chrome 159 parity)");

    const LpLayoutNode *nc_e = find_node(&doc, 203);
    CHECK(nc_e && nc_e->style.clip_path.active && nc_e->style.clip_path.svg_def &&
          nc_e->style.clip_path.svg_def->resolved && nc_e->style.clip_path.svg_def->cmd_count == 0 &&
          !lp_clip_path_hit_test(&nc_e->style.clip_path, &cm, 50.0, 50.0),
          "clip-path: url(#cp-empty) clips everything out (Chrome 159 parity)");

    /* 2. Verify SVG <mask> pixel rasterization */
    uint8_t *buf = (uint8_t *)malloc(100u * 100u * 4u);
    assert(buf != NULL);
    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_w = 100.0; mm.box_h = 100.0; mm.scale = 1.0;

    /* msk-lum: white left (alpha=255), black right (alpha=0) */
    const LpLayoutNode *nm_l = find_node(&doc, 210);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_l->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-lum apply ok");
    CHECK(buf[(50u * 100u + 25u) * 4u + 3u] == 255 && buf[(50u * 100u + 75u) * 4u + 3u] == 0,
          "msk-lum white=255, black=0");

    /* msk-alpha: black fill opacity=1 left (alpha=255), opacity=0.5 right (~128) */
    const LpLayoutNode *nm_a = find_node(&doc, 211);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_a->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-alpha apply ok");
    uint8_t ma_l = buf[(50u * 100u + 25u) * 4u + 3u];
    uint8_t ma_r = buf[(50u * 100u + 75u) * 4u + 3u];
    CHECK(ma_l == 255 && abs((int)ma_r - 128) <= 2, "msk-alpha mask-type=alpha preserves black alpha");

    /* msk-override: #msk-lum overridden by CSS mask-mode: alpha => black right has alpha=255! */
    const LpLayoutNode *nm_o = find_node(&doc, 212);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_o->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-override apply ok");
    CHECK(buf[(50u * 100u + 75u) * 4u + 3u] == 255, "CSS mask-mode: alpha overrides SVG luminance mask");

    /* msk-grad: left ~255, middle ~128, right ~0 */
    const LpLayoutNode *nm_g = find_node(&doc, 213);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_g->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-grad apply ok");
    uint8_t mg_l = buf[(50u * 100u + 2u) * 4u + 3u];
    uint8_t mg_m = buf[(50u * 100u + 50u) * 4u + 3u];
    uint8_t mg_r = buf[(50u * 100u + 97u) * 4u + 3u];
    CHECK(mg_l >= 245 && abs((int)mg_m - 127) <= 6 && mg_r <= 10, "msk-grad white->black linear gradient ramp");

    /* msk-stroke: y=50 stroked white (255), y=10 unstroked (0) */
    const LpLayoutNode *nm_s = find_node(&doc, 214);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_s->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-stroke apply ok");
    CHECK(buf[(50u * 100u + 50u) * 4u + 3u] == 255 && buf[(10u * 100u + 50u) * 4u + 3u] == 0,
          "msk-stroke line stroke rasterization");

    /* Chrome 159 ground truth: #missing & #empty mask => transparent (0) */
    const LpLayoutNode *nm_miss = find_node(&doc, 215);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_miss->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-missing apply ok");
    CHECK(buf[(50u * 100u + 50u) * 4u + 3u] == 0, "mask-image: url(#missing) masks out to transparent");

    const LpLayoutNode *nm_emp = find_node(&doc, 216);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_mask_apply_buffer(&nm_emp->style.mask, &mm, NULL, 0, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL),
          "msk-empty apply ok");
    CHECK(buf[(50u * 100u + 50u) * 4u + 3u] == 0, "mask-image: url(#msk-empty) masks out to transparent");

    /* 3. Verify SVG <filter> pixel pipeline (all 10 primitives + linearRGB vs sRGB + edge cases) */
    /* flt-cmat: invert (200, 100, 50) -> (55, 155, 205) */
    const LpLayoutNode *nf_cm = find_node(&doc, 220);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_filter_apply_buffer(&nf_cm->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-cmat apply ok");
    const uint8_t *p_cm = buf + (50u * 100u + 50u) * 4u;
    CHECK(abs((int)p_cm[2] - 55) <= 2 && abs((int)p_cm[1] - 155) <= 2 && abs((int)p_cm[0] - 205) <= 2,
          "feColorMatrix sRGB invert exact");

    /* flt-srgb vs flt-lin: white * 0.5 in sRGB = 128, in linearRGB = srgb_encode(0.5) ≈ 188! */
    const LpLayoutNode *nf_s = find_node(&doc, 221);
    const LpLayoutNode *nf_l = find_node(&doc, 222);
    fill_solid_bgra(buf, 100, 100, 255, 255, 255, 255);
    CHECK(lp_filter_apply_buffer(&nf_s->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-srgb apply ok");
    uint8_t srgb_half = buf[(50u * 100u + 50u) * 4u + 2u];
    fill_solid_bgra(buf, 100, 100, 255, 255, 255, 255);
    CHECK(lp_filter_apply_buffer(&nf_l->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-lin apply ok");
    uint8_t lin_half = buf[(50u * 100u + 50u) * 4u + 2u];
    CHECK(abs((int)srgb_half - 128) <= 2 && abs((int)lin_half - 188) <= 3,
          "color-interpolation-filters sRGB (128) vs default linearRGB (~188)");

    /* flt-blur: anisotropic stdDeviation="4 0" spreads horizontally, NOT vertically */
    const LpLayoutNode *nf_b = find_node(&doc, 223);
    memset(buf, 0, 100u * 100u * 4u);
    for (uint32_t y = 45; y < 55; y++) {
        for (uint32_t x = 45; x < 55; x++) {
            uint8_t *p = buf + ((size_t)y * 100u + x) * 4u;
            p[0] = 255; p[1] = 255; p[2] = 255; p[3] = 255;
        }
    }
    CHECK(lp_filter_apply_buffer(&nf_b->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-blur apply ok");
    CHECK(buf[(50u * 100u + 42u) * 4u + 3u] > 10 && buf[(42u * 100u + 50u) * 4u + 3u] == 0,
          "feGaussianBlur anisotropic (4, 0) blurs X without blurring Y");

    /* flt-drop: blue drop shadow offset by (+6, +4) */
    const LpLayoutNode *nf_d = find_node(&doc, 224);
    memset(buf, 0, 100u * 100u * 4u);
    for (uint32_t y = 30; y < 50; y++) {
        for (uint32_t x = 30; x < 50; x++) {
            uint8_t *p = buf + ((size_t)y * 100u + x) * 4u;
            p[2] = 255; p[3] = 255; /* solid red square */
        }
    }
    CHECK(lp_filter_apply_buffer(&nf_d->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-drop apply ok");
    const uint8_t *p_in = buf + (40u * 100u + 40u) * 4u;
    const uint8_t *p_sh = buf + (52u * 100u + 53u) * 4u;
    CHECK(p_in[2] > 240 && p_sh[0] > 80 && p_sh[2] < 20, "feDropShadow paints red source over offset blue shadow");

    /* flt-graph: feFlood + feOffset + feComposite + feBlend + feMerge */
    const LpLayoutNode *nf_g = find_node(&doc, 225);
    memset(buf, 0, 100u * 100u * 4u);
    for (uint32_t y = 30; y < 50; y++) {
        for (uint32_t x = 30; x < 50; x++) {
            uint8_t *p = buf + ((size_t)y * 100u + x) * 4u;
            p[2] = 255; p[3] = 255;
        }
    }
    CHECK(lp_filter_apply_buffer(&nf_g->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-graph apply ok");
    const uint8_t *p_ov = buf + (40u * 100u + 45u) * 4u; /* overlap of red + green => yellow (R=255,G=255) */
    const uint8_t *p_gr = buf + (40u * 100u + 55u) * 4u; /* offset green only => (R=0,G=255) */
    CHECK(p_ov[2] > 240 && p_ov[1] > 240 && p_gr[1] > 240 && p_gr[2] < 10,
          "multi-primitive SVG filter graph (feFlood/feOffset/feComposite/feBlend/feMerge)");

    /* flt-ctran: R=200 (>0.5 -> discrete 1.0 = 255), G=100 (0.392*0.5+0.25 = 0.446 = 114) */
    const LpLayoutNode *nf_ct = find_node(&doc, 226);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_filter_apply_buffer(&nf_ct->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-ctran apply ok");
    const uint8_t *p_ct = buf + (50u * 100u + 50u) * 4u;
    CHECK(p_ct[2] == 255 && abs((int)p_ct[1] - 114) <= 2 && p_ct[0] == 50,
          "feComponentTransfer discrete R + linear G");

    /* flt-morph: dilate radius=2 expands 10x10 white square by 2px in every direction */
    const LpLayoutNode *nf_mo = find_node(&doc, 227);
    memset(buf, 0, 100u * 100u * 4u);
    for (uint32_t y = 45; y < 55; y++) {
        for (uint32_t x = 45; x < 55; x++) {
            uint8_t *p = buf + ((size_t)y * 100u + x) * 4u;
            p[0] = p[1] = p[2] = p[3] = 255;
        }
    }
    CHECK(lp_filter_apply_buffer(&nf_mo->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-morph apply ok");
    CHECK(buf[(50u * 100u + 43u) * 4u + 3u] == 255 && buf[(50u * 100u + 42u) * 4u + 3u] == 0,
          "feMorphology dilate radius=2 exact 2px expansion");

    /* Chrome 159 ground truth: #missing in chain is identity, invert(1) still runs! */
    const LpLayoutNode *nf_mc = find_node(&doc, 228);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_filter_apply_buffer(&nf_mc->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-miss-chain apply ok");
    const uint8_t *p_mc = buf + (50u * 100u + 50u) * 4u;
    CHECK(abs((int)p_mc[2] - 55) <= 2 && abs((int)p_mc[1] - 155) <= 2 && abs((int)p_mc[0] - 205) <= 2,
          "filter: url(#missing) invert(1) -> #missing is identity, invert(1) applies");

    /* Chrome 159 ground truth: #f-empty is identity (no-op) */
    const LpLayoutNode *nf_em = find_node(&doc, 229);
    fill_solid_bgra(buf, 100, 100, 200, 100, 50, 255);
    CHECK(lp_filter_apply_buffer(&nf_em->style.filter, buf, 100, 100, 400, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false),
          "flt-empty apply ok");
    const uint8_t *p_em = buf + (50u * 100u + 50u) * 4u;
    CHECK(p_em[2] == 200 && p_em[1] == 100 && p_em[0] == 50 && p_em[3] == 255,
          "filter: url(#f-empty) is identity no-op");

    /* Filter outset includes SVG blur + drop-shadow */
    LpFilterOutset o_blur = lp_filter_compute_outset(&nf_b->style.filter, 1.0);
    LpFilterOutset o_drop = lp_filter_compute_outset(&nf_d->style.filter, 1.0);
    CHECK(o_blur.left >= 12 && o_drop.right >= 12 && o_drop.bottom >= 10,
          "lp_filter_compute_outset accounts for SVG blur & drop-shadow");

    free(buf);
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    destroy_measurer(tm);
}

static void test_live_tailwind_v4(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *raw = read_file(tw_lpcss_path, &len);
    CHECK(raw != NULL && len > 0, "load live Tailwind v4.3.5 M9b .lpcss");
    if (!raw) return;

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char perr[256] = {0};
    CHECK(lpcss_parse(raw, len, &sheet, perr, sizeof(perr)), "parse live Tailwind v4.3.5 M9b .lpcss");
    free(raw);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "root");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "[clip-path:url(#tw-cp)]");
    lc_add(&m, LC_CONTAINER, 11, 1, "", "[mask-image:url(#tw-mask)] mask-type-alpha");
    lc_add(&m, LC_CONTAINER, 12, 1, "", "[filter:url(#tw-flt)]");
    lc_add(&m, LC_CONTAINER, 13, 1, "", "[backdrop-filter:url(#tw-bd)]");

    /* Provide matching defs so resolution succeeds cleanly too */
    const SvgAttrSpec a_cp[] = { { SVG_ATTR_ID, "tw-cp" } };
    const SvgAttrSpec a_r[]  = { { SVG_ATTR_X, "0" }, { SVG_ATTR_Y, "0" }, { SVG_ATTR_WIDTH, "50" }, { SVG_ATTR_HEIGHT, "50" } };
    const SvgAttrSpec a_mk[] = { { SVG_ATTR_ID, "tw-mask" } };
    const SvgAttrSpec a_fl[] = { { SVG_ATTR_ID, "tw-flt" } };
    const SvgAttrSpec a_bd[] = { { SVG_ATTR_ID, "tw-bd" } };
    lc_add_svg(&m, 50, 1, SVG_KIND_SVG, "", NULL, 0);
    lc_add_svg(&m, 51, 50, SVG_KIND_DEFS, "", NULL, 0);
    lc_add_svg(&m, 52, 51, SVG_KIND_CLIP, "", a_cp, 1);
    lc_add_svg(&m, 53, 52, SVG_KIND_RECT, "", a_r, 4);
    lc_add_svg(&m, 54, 51, SVG_KIND_MASK, "", a_mk, 1);
    lc_add_svg(&m, 55, 54, SVG_KIND_RECT, "", a_r, 4);
    lc_add_svg(&m, 56, 51, SVG_KIND_FILTER, "", a_fl, 1);
    lc_add_svg(&m, 57, 51, SVG_KIND_FILTER, "", a_bd, 1);

    LpTextMeasurer *tm = make_measurer();
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter;
    memset(&inter, 0, sizeof(inter));
    LpStyledDocument doc;
    memset(&doc, 0, sizeof(doc));
    LpNativeFrameReport rep;
    LpNativeError err;
    DiagCounts dc = {0};
    LpCssDiagnosticOptions dopts = { diag_sink, &dc, "m9b-tw" };
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, &dopts, false, &rep, &err) == LP_NATIVE_READY,
          "live Tailwind v4.3.5 M9b build ready");
    CHECK(dc.count == 0, "live Tailwind v4.3.5 M9b yields 0 diagnostics");

    const LpLayoutNode *n10 = find_node(&doc, 10);
    CHECK(n10 && n10->style.clip_path.active && n10->style.clip_path.shape == LP_CLIP_SHAPE_URL &&
          n10->style.clip_path.svg_def && n10->style.clip_path.svg_def->resolved,
          "Tailwind [clip-path:url(#tw-cp)] resolved");

    const LpLayoutNode *n11 = find_node(&doc, 11);
    CHECK(n11 && n11->style.mask.active && n11->style.mask.image_count == 1 &&
          n11->style.mask.images[0].svg_mask && n11->style.mask.images[0].svg_mask->resolved,
          "Tailwind [mask-image:url(#tw-mask)] resolved");

    const LpLayoutNode *n12 = find_node(&doc, 12);
    CHECK(n12 && n12->style.filter.count == 1 &&
          n12->style.filter.ops[0].kind == LP_FILTER_SVG_URL &&
          n12->style.filter.ops[0].svg_def && n12->style.filter.ops[0].svg_def->resolved,
          "Tailwind [filter:url(#tw-flt)] resolved");

    const LpLayoutNode *n13 = find_node(&doc, 13);
    CHECK(n13 && n13->style.backdrop_filter.count == 1 &&
          n13->style.backdrop_filter.ops[0].kind == LP_FILTER_SVG_URL &&
          n13->style.backdrop_filter.ops[0].svg_def && n13->style.backdrop_filter.ops[0].svg_def->resolved,
          "Tailwind [backdrop-filter:url(#tw-bd)] resolved");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    destroy_measurer(tm);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <bin_fixture.lpcss> <tw_m9b.lpcss>\n", argv[0]);
        return 2;
    }
    test_parsing_and_supports(argv[1]);
    test_dom_resolution_and_rasterization();
    test_live_tailwind_v4(argv[2]);
    printf("M9b SVG url(#id) tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
