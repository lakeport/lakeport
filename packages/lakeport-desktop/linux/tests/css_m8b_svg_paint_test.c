#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../../../../packages/lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Indices into semantic_svg_names[] in semantic_props.c */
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
    SVG_KIND_STOP     = 13
};

/* Indices into semantic_svg_attributes[] in semantic_props.c */
enum {
    SVG_ATTR_VIEWBOX        = 0,
    SVG_ATTR_D              = 1,
    SVG_ATTR_CX             = 2,
    SVG_ATTR_CY             = 3,
    SVG_ATTR_R              = 4,
    SVG_ATTR_WIDTH          = 7,
    SVG_ATTR_HEIGHT         = 8,
    SVG_ATTR_FILL           = 16,
    SVG_ATTR_STROKE         = 17,
    SVG_ATTR_STROKE_WIDTH   = 18,
    SVG_ATTR_STROKE_LINECAP = 19,
    SVG_ATTR_STROKE_LINEJOIN= 20,
    SVG_ATTR_FILL_RULE      = 21,
    SVG_ATTR_FILL_OPACITY   = 25,
    SVG_ATTR_STROKE_OPACITY = 26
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

static bool feq(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

typedef struct {
    int count;
    int no_consumer;
    int invalid_literal;
    int unresolved;
    bool print_all;
} DiagCounter;

static void on_diag(const LpCssDiagnostic *d, void *ud) {
    DiagCounter *c = (DiagCounter *)ud;
    c->count++;
    if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER) c->no_consumer++;
    else if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid_literal++;
    else if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) c->unresolved++;
    if (c->print_all) {
        fprintf(stderr, "DIAG code=%s prop=%s val=%s\n",
                lpcss_diagnostic_code_name(d->code),
                d->property ? d->property : "",
                d->value ? d->value : "");
    }
}

static void run_unit_tests(LpNativeEngine *engine, const char *unit_lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(unit_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, "", "root");

    /* 10..11: Initial values on bare <svg><path/></svg> */
    const SvgAttrSpec vb100[] = { { SVG_ATTR_VIEWBOX, "0 0 100 100" } };
    const SvgAttrSpec path_d[] = { { SVG_ATTR_D, "M10 10 L90 90" } };
    lc_add_svg(&mirror, 10, 1, SVG_KIND_SVG, "", vb100, 1);
    lc_add_svg(&mirror, 11, 10, SVG_KIND_PATH, "", path_d, 1);

    /* 20..22: CSS inheritance from <svg> -> <g> -> <path> for all 9 properties */
    lc_add_svg(&mirror, 20, 1, SVG_KIND_SVG, "inh-root", vb100, 1);
    lc_add_svg(&mirror, 21, 20, SVG_KIND_GROUP, "", NULL, 0);
    lc_add_svg(&mirror, 22, 21, SVG_KIND_PATH, "", path_d, 1);

    /* 30..35: CSS Cascade 4 §6.4.4 precedence */
    lc_add_svg(&mirror, 30, 1, SVG_KIND_SVG, "prec-parent", vb100, 1);
    const SvgAttrSpec p31[] = {
        { SVG_ATTR_D, "M0 0 L10 10" },
        { SVG_ATTR_FILL, "#0000ff" },
        { SVG_ATTR_STROKE, "#ff00ff" },
        { SVG_ATTR_STROKE_WIDTH, "2.5" },
        { SVG_ATTR_FILL_OPACITY, "80%" },
        { SVG_ATTR_FILL_RULE, "evenodd" },
        { SVG_ATTR_STROKE_LINECAP, "square" },
        { SVG_ATTR_STROKE_LINEJOIN, "bevel" }
    };
    const SvgAttrSpec p_blue[] = {
        { SVG_ATTR_D, "M0 0 L10 10" },
        { SVG_ATTR_FILL, "#0000ff" }
    };
    lc_add_svg(&mirror, 31, 30, SVG_KIND_PATH, "", p31, 8);
    lc_add_svg(&mirror, 32, 30, SVG_KIND_PATH, "prec-css", p_blue, 2);
    lc_add_svg(&mirror, 33, 30, SVG_KIND_PATH, "prec-initial", p_blue, 2);
    lc_add_svg(&mirror, 34, 30, SVG_KIND_PATH, "prec-inherit", p_blue, 2);
    lc_add_svg(&mirror, 35, 30, SVG_KIND_PATH, "prec-unset", p_blue, 2);

    /* 40..43: Presentation attr inheritance: <svg fill="#224466" strokeWidth="3"> -> <g> -> <path> + <circle fill="none"> */
    const SvgAttrSpec p40[] = {
        { SVG_ATTR_VIEWBOX, "0 0 100 100" },
        { SVG_ATTR_FILL, "#224466" },
        { SVG_ATTR_STROKE_WIDTH, "3" },
        { SVG_ATTR_STROKE_OPACITY, "0.45" }
    };
    const SvgAttrSpec p43[] = {
        { SVG_ATTR_CX, "50" }, { SVG_ATTR_CY, "50" }, { SVG_ATTR_R, "20" },
        { SVG_ATTR_FILL, "none" }
    };
    lc_add_svg(&mirror, 40, 1, SVG_KIND_SVG, "", p40, 4);
    lc_add_svg(&mirror, 41, 40, SVG_KIND_GROUP, "", NULL, 0);
    lc_add_svg(&mirror, 42, 41, SVG_KIND_PATH, "", path_d, 1);
    lc_add_svg(&mirror, 43, 41, SVG_KIND_CIRCLE, "", p43, 4);

    /* 50..52: currentColor dynamic inheritance across child color override */
    lc_add_svg(&mirror, 50, 1, SVG_KIND_SVG, "cc-parent", vb100, 1);
    lc_add_svg(&mirror, 51, 50, SVG_KIND_GROUP, "cc-override", NULL, 0);
    lc_add_svg(&mirror, 52, 51, SVG_KIND_PATH, "", path_d, 1);

    /* 60..63: url(#id) paint servers with and without fallback */
    lc_add_svg(&mirror, 60, 1, SVG_KIND_SVG, "", vb100, 1);
    lc_add_svg(&mirror, 61, 60, SVG_KIND_PATH, "url-bare", path_d, 1);
    lc_add_svg(&mirror, 62, 60, SVG_KIND_PATH, "url-color", path_d, 1);
    lc_add_svg(&mirror, 63, 60, SVG_KIND_PATH, "url-none-cc", path_d, 1);

    /* 70..75: stroke-width units (unitless, px, em, rem, %, 0) */
    lc_add_svg(&mirror, 70, 1, SVG_KIND_SVG, "sw-ctx", vb100, 1);
    lc_add_svg(&mirror, 71, 70, SVG_KIND_PATH, "sw-unitless", path_d, 1);
    lc_add_svg(&mirror, 72, 70, SVG_KIND_PATH, "sw-em", path_d, 1);
    lc_add_svg(&mirror, 73, 70, SVG_KIND_PATH, "sw-rem", path_d, 1);
    lc_add_svg(&mirror, 74, 70, SVG_KIND_PATH, "sw-pct", path_d, 1);
    lc_add_svg(&mirror, 75, 70, SVG_KIND_PATH, "sw-zero", path_d, 1);

    /* 80: Opacity clamping */
    lc_add_svg(&mirror, 80, 1, SVG_KIND_SVG, "clamp-ops", vb100, 1);

    /* 90..91: zoom: 2 on <svg viewBox="0 0 24 12"> */
    const SvgAttrSpec vb24[] = { { SVG_ATTR_VIEWBOX, "0 0 24 12" } };
    lc_add_svg(&mirror, 90, 1, SVG_KIND_SVG, "svg-zoom", vb24, 1);
    lc_add_svg(&mirror, 91, 90, SVG_KIND_PATH, "svg-zoom-em", path_d, 1);

    /* 100: @supports probe */
    lc_add(&mirror, LC_CONTAINER, 100, 1, "", "supports-probe");

    DiagCounter dc_valid = {0};
    dc_valid.print_all = true;
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = on_diag, .context = &dc_valid },
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    assert(dc_valid.count == 0);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    /* --- 1. Initial values --- */
    const LpLayoutNode *n10 = find_node(doc, 10);
    const LpLayoutNode *n11 = find_node(doc, 11);
    assert(n10 && n11);
    assert(n10->svg_container && n11->svg_shape);
    assert(n11->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n11->style.svg_fill.color == 0xFF000000u);
    assert(n11->style.svg_stroke.kind == LP_SVG_PAINT_NONE);
    assert(n11->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n11->style.svg_stroke_width.px, 1.0f, 0.001f));
    assert(feq(n11->style.svg_fill_opacity, 1.0f, 0.001f));
    assert(feq(n11->style.svg_stroke_opacity, 1.0f, 0.001f));
    assert(n11->style.svg_fill_rule == LP_SVG_FILL_RULE_NONZERO);
    assert(n11->style.svg_stroke_linecap == LP_SVG_LINECAP_BUTT);
    assert(n11->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_MITER);
    assert(feq(n11->style.svg_stroke_miterlimit, 4.0f, 0.001f));
    assert(n11->style.svg_css_specified == 0);

    /* --- 2. CSS inheritance across <svg> -> <g> -> <path> --- */
    const LpLayoutNode *n20 = find_node(doc, 20);
    const LpLayoutNode *n22 = find_node(doc, 22);
    assert(n20 && n22);
    assert((n20->style.svg_css_specified & LP_SVG_CSS_FILL) != 0);
    assert((n20->style.svg_css_specified & LP_SVG_CSS_STROKE_MITERLIMIT) != 0);
    assert(n22->style.svg_css_specified == 0);
    assert(n22->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n22->style.svg_fill.color == 0xFFE11D48u);
    assert(n22->style.svg_stroke.kind == LP_SVG_PAINT_COLOR && n22->style.svg_stroke.color == 0xFF0F766Eu);
    assert(feq(n22->style.svg_stroke_width.px, 4.5f, 0.001f));
    assert(feq(n22->style.svg_fill_opacity, 0.75f, 0.001f));
    assert(feq(n22->style.svg_stroke_opacity, 0.35f, 0.001f));
    assert(n22->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD);
    assert(n22->style.svg_stroke_linecap == LP_SVG_LINECAP_ROUND);
    assert(n22->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_ROUND);
    assert(feq(n22->style.svg_stroke_miterlimit, 9.5f, 0.001f));

    /* --- 3. CSS Cascade 4 §6.4.4 precedence --- */
    const LpLayoutNode *n31 = find_node(doc, 31);
    const LpLayoutNode *n32 = find_node(doc, 32);
    const LpLayoutNode *n33 = find_node(doc, 33);
    const LpLayoutNode *n34 = find_node(doc, 34);
    const LpLayoutNode *n35 = find_node(doc, 35);
    assert(n31 && n32 && n33 && n34 && n35);
    assert(n31->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n31->style.svg_fill.color == 0xFF0000FFu);
    assert(n31->style.svg_stroke.kind == LP_SVG_PAINT_COLOR && n31->style.svg_stroke.color == 0xFFFF00FFu);
    assert(feq(n31->style.svg_stroke_width.px, 2.5f, 0.001f));
    assert(feq(n31->style.svg_fill_opacity, 0.8f, 0.001f));
    assert(n31->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD);
    assert(n31->style.svg_stroke_linecap == LP_SVG_LINECAP_SQUARE);
    assert(n31->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_BEVEL);
    assert(n32->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n32->style.svg_fill.color == 0xFF112233u);
    assert(n33->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n33->style.svg_fill.color == 0xFF000000u);
    assert(n34->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n34->style.svg_fill.color == 0xFFFF0000u);
    assert(n35->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n35->style.svg_fill.color == 0xFFFF0000u);

    /* --- 4. Presentation attribute inheritance --- */
    const LpLayoutNode *n42 = find_node(doc, 42);
    const LpLayoutNode *n43 = find_node(doc, 43);
    assert(n42 && n43);
    assert(n42->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n42->style.svg_fill.color == 0xFF224466u);
    assert(feq(n42->style.svg_stroke_width.px, 3.0f, 0.001f));
    assert(feq(n42->style.svg_stroke_opacity, 0.45f, 0.001f));
    assert(n43->style.svg_fill.kind == LP_SVG_PAINT_NONE);

    /* --- 5. currentColor dynamic inheritance --- */
    const LpLayoutNode *n50 = find_node(doc, 50);
    const LpLayoutNode *n52 = find_node(doc, 52);
    assert(n50 && n52);
    assert(n50->style.svg_fill.kind == LP_SVG_PAINT_CURRENT_COLOR && n50->style.color == 0xFFFF0000u);
    assert(n52->style.svg_fill.kind == LP_SVG_PAINT_CURRENT_COLOR);
    assert(n52->style.svg_stroke.kind == LP_SVG_PAINT_CURRENT_COLOR);
    assert(n52->style.color == 0xFF00AA55u);

    /* --- 6. url(#id) paint servers & fallbacks --- */
    const LpLayoutNode *n61 = find_node(doc, 61);
    const LpLayoutNode *n62 = find_node(doc, 62);
    const LpLayoutNode *n63 = find_node(doc, 63);
    assert(n61 && n62 && n63);
    assert(n61->style.svg_fill.kind == LP_SVG_PAINT_URL);
    assert(strcmp(n61->style.svg_fill.url_id, "grad1") == 0);
    assert(!n61->style.svg_fill.has_fallback);

    assert(n62->style.svg_fill.kind == LP_SVG_PAINT_URL);
    assert(strcmp(n62->style.svg_fill.url_id, "grad2") == 0);
    assert(n62->style.svg_fill.has_fallback && !n62->style.svg_fill.fallback_current_color);
    assert(n62->style.svg_fill.color == 0xFFCC3344u);

    assert(n63->style.svg_fill.kind == LP_SVG_PAINT_URL);
    assert(strcmp(n63->style.svg_fill.url_id, "grad3") == 0);
    assert(!n63->style.svg_fill.has_fallback);
    assert(n63->style.svg_stroke.kind == LP_SVG_PAINT_URL);
    assert(strcmp(n63->style.svg_stroke.url_id, "grad4") == 0);
    assert(n63->style.svg_stroke.has_fallback && n63->style.svg_stroke.fallback_current_color);

    /* --- 7. stroke-width units & lpcss_resolve_svg_stroke_width --- */
    const LpLayoutNode *n71 = find_node(doc, 71);
    const LpLayoutNode *n72 = find_node(doc, 72);
    const LpLayoutNode *n73 = find_node(doc, 73);
    const LpLayoutNode *n74 = find_node(doc, 74);
    const LpLayoutNode *n75 = find_node(doc, 75);
    assert(n71 && n72 && n73 && n74 && n75);
    assert(n71->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n71->style.svg_stroke_width.px, 3.5f, 0.001f));
    assert(n72->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n72->style.svg_stroke_width.px, 30.0f, 0.01f));
    assert(n73->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n73->style.svg_stroke_width.px, 16.0f, 0.01f));
    assert(n74->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n74->style.svg_stroke_width.pct, 10.0f, 0.001f));
    const float vb_sq[4] = { 0.0f, 0.0f, 100.0f, 100.0f };
    const float vb_rect[4] = { 0.0f, 0.0f, 60.0f, 80.0f };
    assert(feq(lpcss_resolve_svg_stroke_width(n74->style.svg_stroke_width, vb_sq), 10.0f, 0.001f));
    assert(feq(lpcss_resolve_svg_stroke_width(n74->style.svg_stroke_width, vb_rect), 7.071068f, 0.001f));
    assert(n75->style.svg_stroke_width.kind == LP_LEN_VALUE && feq(n75->style.svg_stroke_width.px, 0.0f, 0.001f));

    /* --- 8. Opacity clamping --- */
    const LpLayoutNode *n80 = find_node(doc, 80);
    assert(n80);
    assert(feq(n80->style.svg_fill_opacity, 1.0f, 0.001f));
    assert(feq(n80->style.svg_stroke_opacity, 0.0f, 0.001f));

    /* --- 9. zoom: 2 on <svg viewBox="0 0 24 12"> --- */
    const LpLayoutNode *n90 = find_node(doc, 90);
    const LpLayoutNode *n91 = find_node(doc, 91);
    assert(n90 && n91);
    assert(feq(n90->width, 48.0f, 0.05f));
    assert(feq(n90->height, 24.0f, 0.05f));
    assert(feq(n90->style.svg_stroke_width.px, 2.0f, 0.001f));
    assert(feq(n91->style.svg_stroke_width.px, 8.0f, 0.01f));

    /* --- 10. @supports --- */
    const LpLayoutNode *n100 = find_node(doc, 100);
    assert(n100 && feq(n100->style.opacity, 0.94f, 0.001f));

    lp_native_frame_release(frame);
    lp_mirror_free(&mirror);

    /* --- 11. Invalid literals emit LP_CSS_DIAG_INVALID_LITERAL (9/9) and preserve initial values --- */
    {
        LpViewMirror mi;
        lp_mirror_init(&mi);
        lc_add(&mi, LC_CONTAINER, 1, -1, "", "root");
        lc_add_svg(&mi, 81, 1, SVG_KIND_SVG, "invalid-props", vb100, 1);
        DiagCounter dci = {0};
        LpNativeFrameRequest reqi = {
            .host_epoch = {1, 1, 2},
            .mirror = &mi,
            .stylesheet = sheet,
            .viewport = vp,
            .interaction = &inter,
            .diagnostics = { .sink = on_diag, .context = &dci },
        };
        LpNativeFrame *fi = NULL;
        assert(lp_native_frame_build(engine, &reqi, &fi, NULL, &err) == LP_NATIVE_READY);
        assert(dci.invalid_literal == 9 && dci.no_consumer == 0);
        const LpLayoutNode *n81 = find_node(lp_native_frame_document(fi), 81);
        assert(n81);
        assert(n81->style.svg_fill.kind == LP_SVG_PAINT_COLOR && n81->style.svg_fill.color == 0xFF000000u);
        assert(n81->style.svg_stroke.kind == LP_SVG_PAINT_NONE);
        assert(feq(n81->style.svg_stroke_width.px, 1.0f, 0.001f));
        assert(feq(n81->style.svg_fill_opacity, 1.0f, 0.001f));
        assert(feq(n81->style.svg_stroke_opacity, 1.0f, 0.001f));
        assert(n81->style.svg_fill_rule == LP_SVG_FILL_RULE_NONZERO);
        assert(n81->style.svg_stroke_linecap == LP_SVG_LINECAP_BUTT);
        assert(n81->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_MITER);
        assert(feq(n81->style.svg_stroke_miterlimit, 4.0f, 0.001f));
        lp_native_frame_release(fi);
        lp_mirror_free(&mi);
    }

    lp_native_stylesheet_release(sheet);
    printf("[m8b] unit tests: ALL PASSED (initial, inherit, Cascade §6.4.4, currentColor, url(), stroke-width units, clamping, invalid-literal diags, zoom, @supports)\n");
}

static void run_tailwind_tests(LpNativeEngine *engine, const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    const SvgAttrSpec vb[] = { { SVG_ATTR_VIEWBOX, "0 0 24 24" } };
    const SvgAttrSpec d[] = { { SVG_ATTR_D, "M4 4 L20 20" } };
    lc_add(&mirror, LC_CONTAINER, 1, -1, "", "");
    lc_add_svg(&mirror, 2, 1, SVG_KIND_SVG, "fill-none stroke-current stroke-2", vb, 1);
    lc_add_svg(&mirror, 3, 2, SVG_KIND_PATH, "", d, 1);
    lc_add_svg(&mirror, 4, 1, SVG_KIND_SVG, "fill-red-500 stroke-emerald-600 stroke-[3.5] [fill-opacity:50%] [stroke-opacity:0.4] [fill-rule:evenodd] [stroke-linecap:round] [stroke-linejoin:bevel] [stroke-miterlimit:8]", vb, 1);
    lc_add_svg(&mirror, 5, 1, SVG_KIND_SVG, "fill-current fill-[#123456] stroke-none stroke-0 stroke-1 stroke-[2px] fill-transparent fill-inherit", vb, 1);

    DiagCounter dc = {0};
    dc.print_all = true;
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 3},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = on_diag, .context = &dc },
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);

    if (dc.count != 0) {
        fprintf(stderr, "FAIL: Tailwind v4.3.5 Preflight + M8b SVG utilities emitted %d diagnostics (expected 0)!\n", dc.count);
        abort();
    }

    const LpStyledDocument *doc = lp_native_frame_document(frame);
    const LpLayoutNode *n3 = find_node(doc, 3);
    const LpLayoutNode *n4 = find_node(doc, 4);
    assert(n3 && n4);
    assert(n3->style.svg_fill.kind == LP_SVG_PAINT_NONE);
    assert(n3->style.svg_stroke.kind == LP_SVG_PAINT_CURRENT_COLOR);
    assert(feq(n3->style.svg_stroke_width.px, 2.0f, 0.001f));

    assert(n4->style.svg_fill.kind == LP_SVG_PAINT_COLOR && (n4->style.svg_fill.color >> 24) == 0xFFu);
    assert(n4->style.svg_stroke.kind == LP_SVG_PAINT_COLOR && (n4->style.svg_stroke.color >> 24) == 0xFFu);
    assert(feq(n4->style.svg_stroke_width.px, 3.5f, 0.001f));
    assert(feq(n4->style.svg_fill_opacity, 0.5f, 0.001f));
    assert(feq(n4->style.svg_stroke_opacity, 0.4f, 0.001f));
    assert(n4->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD);
    assert(n4->style.svg_stroke_linecap == LP_SVG_LINECAP_ROUND);
    assert(n4->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_BEVEL);
    assert(feq(n4->style.svg_stroke_miterlimit, 8.0f, 0.001f));

    printf("[m8b] real minified Tailwind CSS v4.3.5 Preflight + fill/stroke utilities: LITERALLY 0 diagnostics! PASS\n");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw_m8b.lpcss]\n", argv[0]);
        return 2;
    }

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_tests(engine, argv[1]);
    if (argc >= 3 && argv[2] && argv[2][0]) {
        run_tailwind_tests(engine, argv[2]);
    }

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    printf("M8B_ALL_UNIT_TESTS_PASSED\n");
    return 0;
}
