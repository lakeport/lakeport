/* M4a native verification: CSS Filter Effects Level 1 & 2 (`filter`,
 * `-webkit-filter`, `backdrop-filter`, `-webkit-backdrop-filter`),
 * `@supports`, Tailwind v4 var-composed filter utilities, and shared C11
 * `lp_filter_apply_buffer` / `lp_filter_compute_outset` pixel engine
 * matched against Chrome 156 empirical values. */
#include "../lpcss_native.h"
#include "../lp_filter_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks, failures;
#define CHECK(v, n) do { \
    checks++; \
    if (!(v)) { \
        failures++; \
        fprintf(stderr, "not ok %d - %s (line %d)\n", checks, n, __LINE__); \
    } else { \
        printf("ok %d - %s\n", checks, n); \
    } \
} while (0)

static bool nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    if (!buf) { fclose(f); return NULL; }
    size_t got = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    if (got != (size_t)sz) { free(buf); return NULL; }
    buf[sz] = 0;
    *out_len = (size_t)sz;
    return buf;
}

typedef struct {
    int unresolved;
    int no_consumer_filter;
    int total;
} DiagStats;

static void diag_cb(const LpCssDiagnostic *d, void *ud) {
    DiagStats *st = (DiagStats *)ud;
    if (!d || !st) return;
    st->total++;
    if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) st->unresolved++;
    if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER && d->property &&
        (strcmp(d->property, "filter") == 0 || strcmp(d->property, "backdrop-filter") == 0 ||
         strcmp(d->property, "-webkit-filter") == 0 || strcmp(d->property, "-webkit-backdrop-filter") == 0)) {
        st->no_consumer_filter++;
    }
}

typedef struct {
    LpStyleQueryNode qn;
    LpNodeStyle rec;
    char cls_buf[256];
    char *cls_ptrs[16];
} TestNode;

static void init_test_node(TestNode *tn, int tag_kind, const char *cls, const TestNode *parent) {
    memset(tn, 0, sizeof(*tn));
    snprintf(tn->cls_buf, sizeof(tn->cls_buf), "%s", cls ? cls : "");
    tn->rec.class_name = tn->cls_buf;
    tn->rec.class_name_len = strlen(tn->cls_buf);
    char *p = tn->cls_buf;
    size_t nc = 0;
    while (*p && nc < 16) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        tn->cls_ptrs[nc++] = p;
        while (*p && *p != ' ' && *p != '\t') p++;
        if (*p) *p++ = '\0';
    }
    tn->rec.classes = nc ? tn->cls_ptrs : NULL;
    tn->rec.class_count = nc;
    tn->qn.tag_kind = tag_kind;
    tn->qn.record = &tn->rec;
    tn->qn.style_parent = parent ? &parent->qn : NULL;
}

static LpViewport default_vp(void) {
    LpViewport vp;
    memset(&vp, 0, sizeof(vp));
    vp.width_px = 1280.0f;
    vp.height_px = 800.0f;
    vp.density = 2.0f;
    vp.font_scale = 1.0f;
    return vp;
}

static LpComputedStyle resolve_one(const LpCssStylesheet *sheet, const TestNode *node,
                                   const LpComputedStyle *parent, DiagStats *stats) {
    LpComputedStyle out;
    memset(&out, 0, sizeof(out));
    LpViewport vp = default_vp();
    LpCssDiagnosticOptions opts = {0};
    if (stats) {
        memset(stats, 0, sizeof(*stats));
        opts.sink = diag_cb;
        opts.context = stats;
    }
    lpcss_cascade_compute_diagnostics(sheet, &node->qn, parent, vp, &out, stats ? &opts : NULL);
    return out;
}

static void test_spec_css(const char *spec_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(spec_lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load M4a spec lpcss fixture");
    if (!bytes) return;

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char err[256] = {0};
    CHECK(lpcss_parse(bytes, len, &sheet, err, sizeof(err)), "parse M4a spec lpcss fixture");
    free(bytes);

    TestNode root;
    init_test_node(&root, LP_TAG_KIND_DIV, "", NULL);
    LpComputedStyle root_cs = resolve_one(&sheet, &root, NULL, NULL);

    /* 1. All 10 filter functions in one chained declaration */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "all-ten", &root);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &root_cs, &diag);
        CHECK(diag.unresolved == 0 && diag.no_consumer_filter == 0, "all-ten has 0 unresolved/no-consumer diagnostics");
        CHECK(cs.filter.count == 10, "all-ten resolves 10 ops");
        CHECK(cs.filter.ops[0].kind == LP_FILTER_BLUR && nearf(cs.filter.ops[0].amount, 4.0f, 1e-3f), "op0 blur(4px)");
        CHECK(cs.filter.ops[1].kind == LP_FILTER_BRIGHTNESS && nearf(cs.filter.ops[1].amount, 1.3f, 1e-3f), "op1 brightness(130%)");
        CHECK(cs.filter.ops[2].kind == LP_FILTER_CONTRAST && nearf(cs.filter.ops[2].amount, 1.5f, 1e-3f), "op2 contrast(1.5)");
        CHECK(cs.filter.ops[3].kind == LP_FILTER_GRAYSCALE && nearf(cs.filter.ops[3].amount, 0.75f, 1e-3f), "op3 grayscale(75%)");
        CHECK(cs.filter.ops[4].kind == LP_FILTER_HUE_ROTATE && nearf(cs.filter.ops[4].amount, 90.0f, 1e-3f), "op4 hue-rotate(90deg)");
        CHECK(cs.filter.ops[5].kind == LP_FILTER_INVERT && nearf(cs.filter.ops[5].amount, 0.8f, 1e-3f), "op5 invert(0.8)");
        CHECK(cs.filter.ops[6].kind == LP_FILTER_OPACITY && nearf(cs.filter.ops[6].amount, 0.5f, 1e-3f), "op6 opacity(50%)");
        CHECK(cs.filter.ops[7].kind == LP_FILTER_SATURATE && nearf(cs.filter.ops[7].amount, 2.0f, 1e-3f), "op7 saturate(200%)");
        CHECK(cs.filter.ops[8].kind == LP_FILTER_SEPIA && nearf(cs.filter.ops[8].amount, 0.6f, 1e-3f), "op8 sepia(60%)");
        CHECK(cs.filter.ops[9].kind == LP_FILTER_DROP_SHADOW &&
              nearf(cs.filter.ops[9].dx, 4.0f, 1e-3f) &&
              nearf(cs.filter.ops[9].dy, -2.0f, 1e-3f) &&
              nearf(cs.filter.ops[9].blur, 6.0f, 1e-3f) &&
              cs.filter.ops[9].color == 0x80FF0000u, "op9 drop-shadow(4px -2px 6px rgba(255,0,0,0.5))");
        lp_computed_style_free(&cs);
    }

    /* 2. Default omitted arguments & clamping > 100% */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "defaults-and-clamp", &root);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &root_cs, &diag);
        CHECK(diag.unresolved == 0, "defaults-and-clamp 0 unresolved");
        CHECK(cs.filter.count == 9, "defaults-and-clamp resolves 9 ops");
        CHECK(cs.filter.ops[0].kind == LP_FILTER_BLUR && nearf(cs.filter.ops[0].amount, 0.0f, 1e-3f), "blur() -> 0");
        CHECK(cs.filter.ops[1].kind == LP_FILTER_BRIGHTNESS && nearf(cs.filter.ops[1].amount, 1.0f, 1e-3f), "brightness() -> 1");
        CHECK(cs.filter.ops[2].kind == LP_FILTER_CONTRAST && nearf(cs.filter.ops[2].amount, 1.0f, 1e-3f), "contrast() -> 1");
        CHECK(cs.filter.ops[3].kind == LP_FILTER_GRAYSCALE && nearf(cs.filter.ops[3].amount, 1.0f, 1e-3f), "grayscale() -> 1");
        CHECK(cs.filter.ops[4].kind == LP_FILTER_HUE_ROTATE && nearf(cs.filter.ops[4].amount, 0.0f, 1e-3f), "hue-rotate() -> 0");
        CHECK(cs.filter.ops[5].kind == LP_FILTER_INVERT && nearf(cs.filter.ops[5].amount, 1.0f, 1e-3f), "invert(150%) -> clamped 1");
        CHECK(cs.filter.ops[6].kind == LP_FILTER_OPACITY && nearf(cs.filter.ops[6].amount, 1.0f, 1e-3f), "opacity(250%) -> clamped 1");
        CHECK(cs.filter.ops[7].kind == LP_FILTER_SATURATE && nearf(cs.filter.ops[7].amount, 1.0f, 1e-3f), "saturate() -> 1");
        CHECK(cs.filter.ops[8].kind == LP_FILTER_SEPIA && nearf(cs.filter.ops[8].amount, 1.0f, 1e-3f), "sepia(3) -> clamped 1");
        lp_computed_style_free(&cs);
    }

    /* 3. Angles (turn, rad, grad, calc, unitless 0) & drop-shadow color-first + currentColor */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "angles-and-shadow", &root);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &root_cs, &diag);
        CHECK(diag.unresolved == 0, "angles-and-shadow 0 unresolved");
        CHECK(cs.filter.count == 7, "angles-and-shadow resolves 7 ops");
        CHECK(nearf(cs.filter.ops[0].amount, 90.0f, 1e-2f), "hue-rotate(0.25turn) == 90deg");
        CHECK(nearf(cs.filter.ops[1].amount, 180.0f, 1e-1f), "hue-rotate(3.14159265rad) == 180deg");
        CHECK(nearf(cs.filter.ops[2].amount, 90.0f, 1e-2f), "hue-rotate(100grad) == 90deg");
        CHECK(nearf(cs.filter.ops[3].amount, -45.0f, 1e-2f), "hue-rotate(calc(1deg * -45)) == -45deg");
        CHECK(nearf(cs.filter.ops[4].amount, 0.0f, 1e-3f), "hue-rotate(0) == 0deg");
        CHECK(cs.filter.ops[5].kind == LP_FILTER_DROP_SHADOW &&
              nearf(cs.filter.ops[5].dx, 3.0f, 1e-3f) &&
              nearf(cs.filter.ops[5].dy, 5.0f, 1e-3f) &&
              nearf(cs.filter.ops[5].blur, 0.0f, 1e-3f) &&
              cs.filter.ops[5].color == 0xFF0000FFu, "drop-shadow(blue 3px 5px)");
        CHECK(cs.filter.ops[6].kind == LP_FILTER_DROP_SHADOW &&
              nearf(cs.filter.ops[6].dx, 2.0f, 1e-3f) &&
              nearf(cs.filter.ops[6].dy, 4.0f, 1e-3f) &&
              nearf(cs.filter.ops[6].blur, 8.0f, 1e-3f) &&
              cs.filter.ops[6].color == 0xFF123456u, "drop-shadow(2px 4px 8px) defaults to currentColor #123456");
        lp_computed_style_free(&cs);
    }

    /* 4. -webkit-backdrop-filter & backdrop-filter alias + cascade */
    {
        TestNode n1;
        init_test_node(&n1, LP_TAG_KIND_DIV, "webkit-bd-only", &root);
        LpComputedStyle cs1 = resolve_one(&sheet, &n1, &root_cs, NULL);
        CHECK(cs1.backdrop_filter.count == 1 &&
              cs1.backdrop_filter.ops[0].kind == LP_FILTER_BLUR &&
              nearf(cs1.backdrop_filter.ops[0].amount, 12.0f, 1e-3f),
              "-webkit-backdrop-filter populates backdrop_filter");
        lp_computed_style_free(&cs1);

        TestNode n2;
        init_test_node(&n2, LP_TAG_KIND_DIV, "webkit-bd-override", &root);
        LpComputedStyle cs2 = resolve_one(&sheet, &n2, &root_cs, NULL);
        CHECK(cs2.backdrop_filter.count == 2 &&
              cs2.backdrop_filter.ops[0].kind == LP_FILTER_BLUR && nearf(cs2.backdrop_filter.ops[0].amount, 6.0f, 1e-3f) &&
              cs2.backdrop_filter.ops[1].kind == LP_FILTER_SATURATE && nearf(cs2.backdrop_filter.ops[1].amount, 1.8f, 1e-3f),
              "standard backdrop-filter overrides -webkit-backdrop-filter");
        lp_computed_style_free(&cs2);
    }

    /* 5. @supports for filter, backdrop-filter, -webkit-backdrop-filter, and negative controls */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "supports-probe", &root);
        LpComputedStyle cs = resolve_one(&sheet, &n, &root_cs, NULL);
        CHECK(cs.color == 0xFF008000u, "@supports (filter: blur(4px)) matches");
        CHECK(cs.background_color == 0xFF0000FFu, "@supports (backdrop-filter: blur(8px)) matches");
        CHECK(cs.border_top_color == 0xFFFF00FFu, "@supports (-webkit-backdrop-filter: saturate(1.5)) matches");
        CHECK(cs.border_bottom_color != 0xFFFF0000u, "@supports (filter: blur(-2px)) is false");
        CHECK(cs.border_left_color != 0xFFFF0000u, "@supports (backdrop-filter: bogus(1px)) is false");
        lp_computed_style_free(&cs);
    }

    /* 6. Inheritance & CSS-wide keywords */
    {
        TestNode parent_n;
        init_test_node(&parent_n, LP_TAG_KIND_DIV, "filter-parent", &root);
        LpComputedStyle parent_cs = resolve_one(&sheet, &parent_n, &root_cs, NULL);
        CHECK(parent_cs.filter.count == 1 && nearf(parent_cs.filter.ops[0].amount, 5.0f, 1e-3f), "filter-parent blur(5px)");

        TestNode child_def;
        init_test_node(&child_def, LP_TAG_KIND_DIV, "", &parent_n);
        LpComputedStyle def_cs = resolve_one(&sheet, &child_def, &parent_cs, NULL);
        CHECK(def_cs.filter.count == 0, "filter is non-inherited by default");
        lp_computed_style_free(&def_cs);

        TestNode child_inh;
        init_test_node(&child_inh, LP_TAG_KIND_DIV, "filter-inherit", &parent_n);
        LpComputedStyle inh_cs = resolve_one(&sheet, &child_inh, &parent_cs, NULL);
        CHECK(inh_cs.filter.count == 1 && nearf(inh_cs.filter.ops[0].amount, 5.0f, 1e-3f), "filter: inherit copies parent");
        lp_computed_style_free(&inh_cs);

        TestNode child_none;
        init_test_node(&child_none, LP_TAG_KIND_DIV, "filter-parent filter-none", &root);
        LpComputedStyle none_cs = resolve_one(&sheet, &child_none, &root_cs, NULL);
        CHECK(none_cs.filter.count == 0, "filter: none resets filter");
        lp_computed_style_free(&none_cs);
        lp_computed_style_free(&parent_cs);
    }

    /* 7. Invalid syntax fails closed & emits LP_CSS_DIAG_VALUE_UNRESOLVED */
    {
        const char *bad_classes[] = {
            "bad-neg-blur", "bad-neg-brightness", "bad-unknown-fn",
            "bad-shadow-4len", "bad-shadow-neg-blur", "bad-shadow-empty"
        };
        for (size_t i = 0; i < sizeof(bad_classes) / sizeof(bad_classes[0]); i++) {
            TestNode n;
            init_test_node(&n, LP_TAG_KIND_DIV, bad_classes[i], &root);
            DiagStats diag;
            LpComputedStyle cs = resolve_one(&sheet, &n, &root_cs, &diag);
            char msg[128];
            snprintf(msg, sizeof(msg), "%s fails closed with diagnostic", bad_classes[i]);
            CHECK(cs.filter.count == 0 && diag.unresolved > 0, msg);
            lp_computed_style_free(&cs);
        }
    }

    lp_computed_style_free(&root_cs);
    lpcss_stylesheet_free(&sheet);
}

static void test_tailwind_v4(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(tw_lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load live Tailwind v4 optimized.lpcss");
    if (!bytes) return;

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char err[256] = {0};
    CHECK(lpcss_parse(bytes, len, &sheet, err, sizeof(err)), "parse live Tailwind v4 optimized.lpcss");
    free(bytes);

    /* Audit declarations: 0 no-shared-consumer diagnostics for filter / backdrop-filter! */
    DiagStats audit = {0};
    lpcss_audit_declarations(&sheet, diag_cb, &audit);
    CHECK(audit.no_consumer_filter == 0, "Tailwind v4 audit has 0 no-shared-consumer diagnostics on filter/backdrop-filter");

    TestNode html;
    init_test_node(&html, LP_TAG_KIND_HTML, "", NULL);
    LpComputedStyle html_cs = resolve_one(&sheet, &html, NULL, NULL);

    /* .blur-sm */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "blur-sm", &html);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &html_cs, &diag);
        CHECK(cs.filter.count == 1 &&
              cs.filter.ops[0].kind == LP_FILTER_BLUR &&
              nearf(cs.filter.ops[0].amount, 8.0f, 1e-2f),
              "Tailwind v4 .blur-sm resolves to blur(8px)");
        CHECK(diag.unresolved == 0 && diag.no_consumer_filter == 0, "Tailwind v4 .blur-sm has 0 unresolved/no-consumer diagnostics");
        lp_computed_style_free(&cs);
    }

    /* .brightness-110 */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "brightness-110", &html);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &html_cs, &diag);
        CHECK(cs.filter.count == 1 &&
              cs.filter.ops[0].kind == LP_FILTER_BRIGHTNESS &&
              nearf(cs.filter.ops[0].amount, 1.1f, 1e-2f),
              "Tailwind v4 .brightness-110 resolves to brightness(1.1)");
        CHECK(diag.unresolved == 0 && diag.no_consumer_filter == 0, "Tailwind v4 .brightness-110 has 0 unresolved/no-consumer diagnostics");
        lp_computed_style_free(&cs);
    }

    /* Composed .blur-sm .brightness-110 */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "blur-sm brightness-110", &html);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &html_cs, &diag);
        CHECK(cs.filter.count == 2 &&
              cs.filter.ops[0].kind == LP_FILTER_BLUR && nearf(cs.filter.ops[0].amount, 8.0f, 1e-2f) &&
              cs.filter.ops[1].kind == LP_FILTER_BRIGHTNESS && nearf(cs.filter.ops[1].amount, 1.1f, 1e-2f),
              "Tailwind v4 .blur-sm + .brightness-110 compose cleanly into 2 ops");
        CHECK(diag.unresolved == 0 && diag.no_consumer_filter == 0, "Tailwind v4 composed filter has 0 unresolved/no-consumer diagnostics");
        lp_computed_style_free(&cs);
    }

    /* .backdrop-blur-sm */
    {
        TestNode n;
        init_test_node(&n, LP_TAG_KIND_DIV, "backdrop-blur-sm", &html);
        DiagStats diag;
        LpComputedStyle cs = resolve_one(&sheet, &n, &html_cs, &diag);
        CHECK(cs.backdrop_filter.count == 1 &&
              cs.backdrop_filter.ops[0].kind == LP_FILTER_BLUR &&
              nearf(cs.backdrop_filter.ops[0].amount, 8.0f, 1e-2f),
              "Tailwind v4 .backdrop-blur-sm resolves to backdrop blur(8px)");
        CHECK(diag.unresolved == 0 && diag.no_consumer_filter == 0, "Tailwind v4 .backdrop-blur-sm has 0 unresolved/no-consumer diagnostics");
        lp_computed_style_free(&cs);
    }

    lp_computed_style_free(&html_cs);
    lpcss_stylesheet_free(&sheet);
}

static void check_color_op_rgba_bgra(const char *label, const LpFilterList *fl,
                                     uint8_t in_r, uint8_t in_g, uint8_t in_b, uint8_t in_a,
                                     uint8_t exp_r, uint8_t exp_g, uint8_t exp_b, uint8_t exp_a) {
    uint8_t rgba[4] = { in_r, in_g, in_b, in_a };
    bool ok_r = lp_filter_apply_buffer(fl, rgba, 1, 1, 4, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false);
    uint8_t bgra[4] = { in_b, in_g, in_r, in_a };
    bool ok_b = lp_filter_apply_buffer(fl, bgra, 1, 1, 4, LP_FILTER_FMT_BGRA8_PREMUL, 1.0, false);

    bool match = ok_r && ok_b &&
                 rgba[0] == exp_r && rgba[1] == exp_g && rgba[2] == exp_b && rgba[3] == exp_a &&
                 bgra[2] == exp_r && bgra[1] == exp_g && bgra[0] == exp_b && bgra[3] == exp_a;
    if (!match) {
        fprintf(stderr, "  MISMATCH %s: got RGBA=(%u,%u,%u,%u) BGRA->RGBA=(%u,%u,%u,%u) expected=(%u,%u,%u,%u)\n",
                label, rgba[0], rgba[1], rgba[2], rgba[3],
                bgra[2], bgra[1], bgra[0], bgra[3],
                exp_r, exp_g, exp_b, exp_a);
    }
    CHECK(match, label);
}

static void test_pixel_engine_chrome_parity(void) {
    /* Exact Chrome 156 empirical values on input RGB(200, 100, 50), A=255 (premul). */
    LpFilterList fl;

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_BRIGHTNESS; fl.ops[0].amount = 1.3f;
    check_color_op_rgba_bgra("Chrome 156 parity: brightness(1.3)", &fl, 200, 100, 50, 255, 255, 130, 65, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_CONTRAST; fl.ops[0].amount = 1.5f;
    check_color_op_rgba_bgra("Chrome 156 parity: contrast(1.5)", &fl, 200, 100, 50, 255, 236, 86, 11, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_GRAYSCALE; fl.ops[0].amount = 1.0f;
    check_color_op_rgba_bgra("Chrome 156 parity: grayscale(1)", &fl, 200, 100, 50, 255, 118, 118, 118, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_SEPIA; fl.ops[0].amount = 1.0f;
    check_color_op_rgba_bgra("Chrome 156 parity: sepia(1)", &fl, 200, 100, 50, 255, 165, 147, 114, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_SATURATE; fl.ops[0].amount = 2.0f;
    check_color_op_rgba_bgra("Chrome 156 parity: saturate(2)", &fl, 200, 100, 50, 255, 255, 82, 0, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_HUE_ROTATE; fl.ops[0].amount = 90.0f;
    check_color_op_rgba_bgra("Chrome 156 parity: hue-rotate(90deg)", &fl, 200, 100, 50, 255, 50, 146, 35, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_INVERT; fl.ops[0].amount = 1.0f;
    check_color_op_rgba_bgra("Chrome 156 parity: invert(1)", &fl, 200, 100, 50, 255, 55, 155, 205, 255);

    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_OPACITY; fl.ops[0].amount = 0.5f;
    check_color_op_rgba_bgra("Chrome 156 parity: opacity(0.5) premul", &fl, 200, 100, 50, 255, 100, 50, 25, 128);

    memset(&fl, 0, sizeof(fl));
    fl.count = 2;
    fl.ops[0].kind = LP_FILTER_GRAYSCALE; fl.ops[0].amount = 0.5f;
    fl.ops[1].kind = LP_FILTER_BRIGHTNESS; fl.ops[1].amount = 1.2f;
    check_color_op_rgba_bgra("Chrome 156 parity: grayscale(0.5) brightness(1.2)", &fl, 200, 100, 50, 255, 191, 131, 101, 255);

    /* Premultiplied semi-transparent pixel: straight RGB(200, 100, 50), A=128 => premul (100, 50, 25, 128).
     * invert(1) on straight -> (55, 155, 205), A=128 => premul ~(28, 78, 103, 128). */
    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_INVERT; fl.ops[0].amount = 1.0f;
    {
        uint8_t px[4] = { 100, 50, 25, 128 };
        CHECK(lp_filter_apply_buffer(&fl, px, 1, 1, 4, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false),
              "invert(1) on premul alpha=128 succeeds");
        CHECK(abs((int)px[0] - 28) <= 1 && abs((int)px[1] - 78) <= 1 && abs((int)px[2] - 103) <= 1 && px[3] == 128,
              "invert(1) unpremultiplies and repremultiplies cleanly");
    }

    /* Blur edge_clamp=true keeps solid color invariant; edge_clamp=false fades edge pixels. */
    memset(&fl, 0, sizeof(fl));
    fl.count = 1; fl.ops[0].kind = LP_FILTER_BLUR; fl.ops[0].amount = 4.0f;
    {
        uint32_t w = 32, h = 32;
        uint8_t *buf_clamp = (uint8_t *)malloc((size_t)w * h * 4u);
        uint8_t *buf_zero = (uint8_t *)malloc((size_t)w * h * 4u);
        for (uint32_t i = 0; i < w * h; i++) {
            buf_clamp[i * 4 + 0] = buf_zero[i * 4 + 0] = 40;
            buf_clamp[i * 4 + 1] = buf_zero[i * 4 + 1] = 120;
            buf_clamp[i * 4 + 2] = buf_zero[i * 4 + 2] = 200;
            buf_clamp[i * 4 + 3] = buf_zero[i * 4 + 3] = 255;
        }
        CHECK(lp_filter_apply_buffer(&fl, buf_clamp, w, h, w * 4u, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, true),
              "blur(4px) edge_clamp=true succeeds");
        CHECK(buf_clamp[0] == 40 && buf_clamp[1] == 120 && buf_clamp[2] == 200 && buf_clamp[3] == 255,
              "backdrop blur(4px) edge_clamp=true preserves corner solid color");

        CHECK(lp_filter_apply_buffer(&fl, buf_zero, w, h, w * 4u, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false),
              "blur(4px) edge_clamp=false succeeds");
        CHECK(buf_zero[3] < 120 && buf_zero[(16 * w + 16) * 4 + 3] == 255,
              "element blur(4px) edge_clamp=false fades corner alpha and preserves center");
        free(buf_clamp);
        free(buf_zero);
    }

    /* drop-shadow(6px 4px 2px rgba(0, 0, 255, 1)) behind a red square */
    memset(&fl, 0, sizeof(fl));
    fl.count = 1;
    fl.ops[0].kind = LP_FILTER_DROP_SHADOW;
    fl.ops[0].dx = 6.0f;
    fl.ops[0].dy = 4.0f;
    fl.ops[0].blur = 2.0f;
    fl.ops[0].color = 0xFF0000FFu; /* opaque blue ARGB */
    {
        LpFilterOutset o = lp_filter_compute_outset(&fl, 2.0);
        CHECK(o.right >= 12 + 12 && o.bottom >= 8 + 12 && o.left >= 12 && o.top >= 12,
              "drop-shadow outset scales offset + 3*sigma by scale=2");

        uint32_t w = 64, h = 64;
        uint8_t *buf = (uint8_t *)calloc((size_t)w * h * 4u, 1);
        /* Opaque red 16x16 square at [20..36, 20..36] */
        for (uint32_t y = 20; y < 36; y++) {
            for (uint32_t x = 20; x < 36; x++) {
                size_t idx = ((size_t)y * w + x) * 4u;
                buf[idx + 0] = 255; buf[idx + 1] = 0; buf[idx + 2] = 0; buf[idx + 3] = 255;
            }
        }
        CHECK(lp_filter_apply_buffer(&fl, buf, w, h, w * 4u, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false),
              "drop-shadow apply succeeds");
        /* Source interior (28, 28) remains pure opaque red (shadow is BEHIND source). */
        size_t src_idx = ((size_t)28 * w + 28) * 4u;
        CHECK(buf[src_idx + 0] == 255 && buf[src_idx + 1] == 0 && buf[src_idx + 2] == 0 && buf[src_idx + 3] == 255,
              "drop-shadow composites behind opaque source");
        /* Offset shadow band center (38, 32) is strongly blue, zero red. */
        size_t sh_idx = ((size_t)32 * w + 38) * 4u;
        CHECK(buf[sh_idx + 0] == 0 && buf[sh_idx + 1] == 0 && buf[sh_idx + 2] > 210 && buf[sh_idx + 3] > 210,
              "drop-shadow casts blue shadow at (+6, +4) outside source");
        /* Gaussian corner falloff at (39, 38) matches sigma=blur*scale=2.0 (~176). */
        size_t corner_idx = ((size_t)38 * w + 39) * 4u;
        CHECK(buf[corner_idx + 2] >= 160 && buf[corner_idx + 2] <= 195 && buf[corner_idx + 0] == 0,
              "drop-shadow Gaussian corner falloff matches sigma=blur*scale");
        /* Far top-left (2, 2) remains transparent. */
        size_t empty_idx = ((size_t)2 * w + 2) * 4u;
        CHECK(buf[empty_idx + 3] == 0, "drop-shadow does not leak to far corner");
        free(buf);
    }

    /* Resource/bounds guards */
    {
        uint8_t px[4] = { 10, 20, 30, 255 };
        CHECK(!lp_filter_apply_buffer(&fl, NULL, 1, 1, 4, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false), "reject NULL buffer");
        CHECK(!lp_filter_apply_buffer(&fl, px, 0, 1, 4, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false), "reject 0 width");
        CHECK(!lp_filter_apply_buffer(&fl, px, 1, 1, 2, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false), "reject stride < w*4");
        CHECK(!lp_filter_apply_buffer(&fl, px, 9000, 1, 36000, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false), "reject >8192 width");
        LpFilterList empty;
        memset(&empty, 0, sizeof(empty));
        CHECK(lp_filter_apply_buffer(&empty, px, 1, 1, 4, LP_FILTER_FMT_RGBA8_PREMUL, 1.0, false), "empty filter list is no-op");
    }
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <spec.lpcss> [tailwind-optimized.lpcss]\n", argv[0]);
        return 2;
    }
    test_spec_css(argv[1]);
    if (argc >= 3 && argv[2][0]) {
        test_tailwind_v4(argv[2]);
    }
    test_pixel_engine_chrome_parity();
    printf("SUMMARY checks=%d failures=%d\n", checks, failures);
    return failures ? 1 : 0;
}
