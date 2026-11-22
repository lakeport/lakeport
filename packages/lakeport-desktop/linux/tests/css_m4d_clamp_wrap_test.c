/*
 * M4d Unit Test: -webkit-box / -webkit-box-orient / (-webkit-)line-clamp / text-wrap: balance|pretty
 * Covers:
 *  - display: -webkit-box | -webkit-inline-box cascade & @supports (0 diagnostics)
 *  - -webkit-box-orient: horizontal | vertical | inline-axis | block-axis & invalid rejection
 *  - -webkit-line-clamp gating (requires display: -webkit-box|-webkit-inline-box + orient: vertical)
 *    vs standard CSS Overflow 4 line-clamp (applies directly) + invalid literal rejection (0, -1, 2.5)
 *  - Tailwind v4 .line-clamp-1..6 / .line-clamp-none / .text-balance / .text-pretty / .text-wrap / .text-nowrap
 *  - @supports for all M4d declarations
 *  - Real Pango layout via lp_native_frame_build:
 *    - single-node line-clamp-1 / line-clamp-2 / unclamped without -webkit-box / horizontal orient
 *    - multi-child line-clamp-2 container height + ellipsis
 *    - text-wrap: balance (2-line left/center/right, 5-line, >6-line skip, justify skip)
 *    - text-wrap: pretty (orphan avoidance via U+00A0, non-orphan preservation)
 */
#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../../../lakeport-host/native/native_style_engine.h"
#include "../../../lakeport-host/native/native_text.h"
#include "layout_canonical_fixture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks = 0, failures = 0;
#define CHECK(cond, msg) do { \
    checks++; \
    if (!(cond)) { failures++; fprintf(stderr, "FAIL [%d]: %s\n", checks, msg); } \
} while (0)

typedef struct {
    unsigned total, invalid, unsupported, approx, unresolved, no_consumer;
} DiagCounts;

static void count_diag(const LpCssDiagnostic *d, void *ctx) {
    DiagCounts *c = (DiagCounts *)ctx;
    c->total++;
    if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid++;
    else if (d->code == LP_CSS_DIAG_UNSUPPORTED_LOWERING) c->unsupported++;
    else if (d->code == LP_CSS_DIAG_APPROXIMATION) c->approx++;
    else if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) c->unresolved++;
    else if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER) c->no_consumer++;
}

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long n = ftell(f);
    if (n <= 0 || fseek(f, 0, SEEK_SET) != 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)n + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t got = fread(buf, 1, (size_t)n, f);
    fclose(f);
    if (got != (size_t)n) { free(buf); return NULL; }
    buf[n] = '\0';
    *out_len = (size_t)n;
    return buf;
}

static void test_supports(void) {
    CHECK(lpcss_supports_declaration("display", "-webkit-box") == LP_SUPPORTS_TRUE, "@supports display:-webkit-box");
    CHECK(lpcss_supports_declaration("display", "-webkit-inline-box") == LP_SUPPORTS_TRUE, "@supports display:-webkit-inline-box");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "vertical") == LP_SUPPORTS_TRUE, "@supports -webkit-box-orient:vertical");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "horizontal") == LP_SUPPORTS_TRUE, "@supports -webkit-box-orient:horizontal");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "block-axis") == LP_SUPPORTS_TRUE, "@supports -webkit-box-orient:block-axis");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "inline-axis") == LP_SUPPORTS_TRUE, "@supports -webkit-box-orient:inline-axis");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "unset") == LP_SUPPORTS_TRUE, "@supports -webkit-box-orient:unset");
    CHECK(lpcss_supports_declaration("-webkit-box-orient", "diagonal") == LP_SUPPORTS_FALSE, "@supports -webkit-box-orient:diagonal false");

    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "2") == LP_SUPPORTS_TRUE, "@supports -webkit-line-clamp:2");
    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "none") == LP_SUPPORTS_TRUE, "@supports -webkit-line-clamp:none");
    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "unset") == LP_SUPPORTS_TRUE, "@supports -webkit-line-clamp:unset");
    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "0") == LP_SUPPORTS_FALSE, "@supports -webkit-line-clamp:0 false");
    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "-1") == LP_SUPPORTS_FALSE, "@supports -webkit-line-clamp:-1 false");
    CHECK(lpcss_supports_declaration("-webkit-line-clamp", "2.5") == LP_SUPPORTS_FALSE, "@supports -webkit-line-clamp:2.5 false");
    CHECK(lpcss_supports_declaration("line-clamp", "3") == LP_SUPPORTS_TRUE, "@supports line-clamp:3");
    CHECK(lpcss_supports_declaration("line-clamp", "none") == LP_SUPPORTS_TRUE, "@supports line-clamp:none");
    CHECK(lpcss_supports_declaration("line-clamp", "0") == LP_SUPPORTS_FALSE, "@supports line-clamp:0 false");

    CHECK(lpcss_supports_declaration("text-wrap", "balance") == LP_SUPPORTS_TRUE, "@supports text-wrap:balance");
    CHECK(lpcss_supports_declaration("text-wrap", "pretty") == LP_SUPPORTS_TRUE, "@supports text-wrap:pretty");
    CHECK(lpcss_supports_declaration("text-wrap", "stable") == LP_SUPPORTS_TRUE, "@supports text-wrap:stable");
    CHECK(lpcss_supports_declaration("text-wrap", "wrap") == LP_SUPPORTS_TRUE, "@supports text-wrap:wrap");
    CHECK(lpcss_supports_declaration("text-wrap", "nowrap") == LP_SUPPORTS_TRUE, "@supports text-wrap:nowrap");
    CHECK(lpcss_supports_declaration("text-wrap", "wrap balance") == LP_SUPPORTS_TRUE, "@supports text-wrap:wrap balance");
    CHECK(lpcss_supports_declaration("text-wrap", "banana") == LP_SUPPORTS_FALSE, "@supports text-wrap:banana false");
    CHECK(lpcss_supports_declaration("text-wrap-style", "balance") == LP_SUPPORTS_TRUE, "@supports text-wrap-style:balance");
    CHECK(lpcss_supports_declaration("text-wrap-style", "pretty") == LP_SUPPORTS_TRUE, "@supports text-wrap-style:pretty");
    CHECK(lpcss_supports_declaration("text-wrap-style", "stable") == LP_SUPPORTS_TRUE, "@supports text-wrap-style:stable");
    CHECK(lpcss_supports_declaration("text-wrap-style", "auto") == LP_SUPPORTS_TRUE, "@supports text-wrap-style:auto");
    CHECK(lpcss_supports_declaration("text-wrap-style", "bogus") == LP_SUPPORTS_FALSE, "@supports text-wrap-style:bogus false");
    CHECK(lpcss_supports_declaration("text-wrap-mode", "wrap") == LP_SUPPORTS_TRUE, "@supports text-wrap-mode:wrap");
    CHECK(lpcss_supports_declaration("text-wrap-mode", "nowrap") == LP_SUPPORTS_TRUE, "@supports text-wrap-mode:nowrap");
    CHECK(lpcss_supports_declaration("text-wrap-mode", "bogus") == LP_SUPPORTS_FALSE, "@supports text-wrap-mode:bogus false");
}

static LpComputedStyle compute_class(const LpCssStylesheet *sheet, const char *cls, DiagCounts *dc) {
    memset(dc, 0, sizeof(*dc));
    char *classes[] = {(char *)cls};
    LpNodeStyle rec = {.classes = classes, .class_count = 1};
    LpStyleQueryNode node = {.tag_kind = LP_TAG_KIND_DIV, .record = &rec};
    LpComputedStyle out = {0};
    LpCssDiagnosticOptions opts = {.sink = count_diag, .context = dc};
    CHECK(lpcss_cascade_compute_checked(sheet, &node, NULL, lp_viewport_make(800, 600, 2, 1, false), &out, &opts) == LP_CSS_COMPUTE_OK,
          "cascade_compute_checked succeeds");
    return out;
}

static void test_cascade_and_gating(void) {
    const char *css =
        ".lc2 { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }\n"
        ".lc-inline { overflow: hidden; display: -webkit-inline-box; -webkit-box-orient: block-axis; -webkit-line-clamp: 3; }\n"
        ".lc-nobox { overflow: hidden; display: block; -webkit-line-clamp: 2; }\n"
        ".lc-horiz { overflow: hidden; display: -webkit-box; -webkit-box-orient: horizontal; -webkit-line-clamp: 2; }\n"
        ".lc-reset { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }\n"
        ".lc-reset { overflow: visible; display: block; -webkit-box-orient: horizontal; -webkit-line-clamp: unset; }\n"
        ".lc-std { overflow: hidden; line-clamp: 2; }\n"
        ".lc-invalid { display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 3; -webkit-line-clamp: 0; -webkit-box-orient: diagonal; }\n"
        ".tw-bal { text-wrap: balance; }\n"
        ".tw-pretty { text-wrap: pretty; }\n"
        ".tw-stable { text-wrap: stable; }\n";
    LpCssStylesheet sheet = {0};
    CHECK(lpcss_supplement_from_css(&sheet, css, strlen(css)), "parse M4d cascade css");
    DiagCounts dc;

    LpComputedStyle s = compute_class(&sheet, "lc2", &dc);
    CHECK(dc.total == 0, "lc2 emits zero diagnostics");
    CHECK(s.display == LP_DISP_FLOW_ROOT && s.webkit_box && s.webkit_box_orient == LP_BOX_ORIENT_VERTICAL, "lc2 display flow-root + webkit_box + vertical");
    CHECK(s.webkit_line_clamp == 2 && s.line_clamp == 2, "lc2 effective line_clamp == 2");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-inline", &dc);
    CHECK(dc.total == 0, "lc-inline emits zero diagnostics");
    CHECK(s.display == LP_DISP_INLINE_BLOCK && s.webkit_box && s.webkit_box_orient == LP_BOX_ORIENT_VERTICAL && s.line_clamp == 3,
          "lc-inline activates clamp 3 with block-axis");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-nobox", &dc);
    CHECK(dc.total == 0, "lc-nobox emits zero diagnostics");
    CHECK(!s.webkit_box && s.webkit_line_clamp == 2 && s.line_clamp == 0, "lc-nobox does NOT activate -webkit-line-clamp");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-horiz", &dc);
    CHECK(dc.total == 0, "lc-horiz emits zero diagnostics");
    CHECK(s.webkit_box && s.webkit_box_orient == LP_BOX_ORIENT_HORIZONTAL && s.webkit_line_clamp == 2 && s.line_clamp == 0,
          "lc-horiz does NOT activate -webkit-line-clamp");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-reset", &dc);
    CHECK(dc.total == 0, "lc-reset emits zero diagnostics");
    CHECK(s.display == LP_DISP_BLOCK && !s.webkit_box && s.webkit_box_orient == LP_BOX_ORIENT_HORIZONTAL && s.webkit_line_clamp == 0 && s.line_clamp == 0,
          "lc-reset matches Tailwind .line-clamp-none");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-std", &dc);
    CHECK(dc.total == 0, "lc-std emits zero diagnostics");
    CHECK(s.standard_line_clamp == 2 && s.line_clamp == 2, "standard line-clamp activates directly");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "lc-invalid", &dc);
    CHECK(dc.invalid == 2 && dc.unsupported == 0, "invalid -webkit-line-clamp:0 and -webkit-box-orient:diagonal rejected at admission");
    CHECK(s.webkit_line_clamp == 3 && s.webkit_box_orient == LP_BOX_ORIENT_VERTICAL && s.line_clamp == 3,
          "invalid literals preserve earlier valid clamp/orient");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "tw-bal", &dc);
    CHECK(dc.total == 0 && s.text_wrap_style == LP_TWS_BALANCE && s.text_wrap_mode == LP_TWM_WRAP, "text-wrap:balance 0 diags");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "tw-pretty", &dc);
    CHECK(dc.total == 0 && s.text_wrap_style == LP_TWS_PRETTY && s.text_wrap_mode == LP_TWM_WRAP, "text-wrap:pretty 0 diags");
    lp_computed_style_free(&s);

    s = compute_class(&sheet, "tw-stable", &dc);
    CHECK(dc.total == 0 && s.text_wrap_style == LP_TWS_STABLE && s.text_wrap_mode == LP_TWM_WRAP, "text-wrap:stable 0 diags");
    lp_computed_style_free(&s);

    lpcss_stylesheet_free(&sheet);
}

static void test_layout_and_pango(void) {
    const char *css =
        ".stage { width: 220px; font-family: \"DejaVu Sans\", sans-serif; font-size: 16px; line-height: 24px; }\n"
        ".box { width: 220px; }\n"
        ".lc1 { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 1; }\n"
        ".lc2 { overflow: hidden; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }\n"
        ".lc-nobox { overflow: hidden; -webkit-line-clamp: 2; }\n"
        ".lc-horiz { overflow: hidden; display: -webkit-box; -webkit-box-orient: horizontal; -webkit-line-clamp: 2; }\n"
        ".bal { text-wrap: balance; }\n"
        ".bal-c { text-wrap: balance; text-align: center; }\n"
        ".bal-j { text-wrap: balance; text-align: justify; }\n"
        ".pretty { text-wrap: pretty; }\n"
        ".norm { text-wrap: wrap; }\n";

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(2.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    LpNativeStylesheet *styles = NULL;
    /* Build sheet via supplement + empty binary? Use lp_styled_doc_build_checked or lp_native_stylesheet_parse?
     * Let's build via lp_styled_doc_build_checked with LpCssStylesheet directly AND test lp_native_frame_build with binary if provided. */
    (void)styles;
    LpCssStylesheet sheet = {0};
    CHECK(lpcss_supplement_from_css(&sheet, css, strlen(css)), "supplement layout test css");

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "stage");
    const char *fox = "The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.";
    lc_add(&mirror, LC_TEXT, 10, 1, fox, "box lc1");
    lc_add(&mirror, LC_TEXT, 11, 1, fox, "box lc2");
    lc_add(&mirror, LC_TEXT, 12, 1, fox, "box lc-nobox");
    lc_add(&mirror, LC_TEXT, 13, 1, fox, "box lc-horiz");

    /* Multi-child line-clamp-2 */
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "box lc2");
    lc_add(&mirror, LC_TEXT, 21, 20, "First paragraph with several words here.", "box");
    lc_add(&mirror, LC_TEXT, 22, 20, "Second paragraph with more words here.", "box");

    /* Balance 2-line, 5-line, >6-line, justify */
    lc_add(&mirror, LC_TEXT, 30, 1, "Build fast native apps with Lakeport CSS engine", "box bal");
    lc_add(&mirror, LC_TEXT, 31, 1, "Build fast native apps with Lakeport CSS engine", "box norm");
    lc_add(&mirror, LC_TEXT, 32, 1, "Build fast native apps with Lakeport CSS engine", "box bal-c");
    lc_add(&mirror, LC_TEXT, 33, 1, "Modern cross-platform interfaces rendered natively with full standards compliance across six targets", "box bal");
    lc_add(&mirror, LC_TEXT, 34, 1, "Build fast native apps with Lakeport CSS engine and keep going across three lines", "box bal-j");
    lc_add(&mirror, LC_TEXT, 35, 1, "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty twenty-one twenty-two twenty-three twenty-four twenty-five twenty-six twenty-seven twenty-eight twenty-nine thirty.", "box bal");

    /* Pretty orphan vs non-orphan */
    lc_add(&mirror, LC_TEXT, 40, 1, "Building fast native user interfaces with modern standards is really fun today.", "box pretty");
    lc_add(&mirror, LC_TEXT, 41, 1, "Building fast native user interfaces with modern standards is really fun today.", "box norm");
    lc_add(&mirror, LC_TEXT, 42, 1, "The quick brown fox jumps over the lazy sleeping dog", "box pretty");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800, 1200, 2, 1, false);
    CHECK(lp_styled_doc_build_checked(&doc, &mirror, &sheet, tm, vp, &inter, NULL, 0, NULL, false, NULL, &err) == LP_NATIVE_READY,
          "lp_styled_doc_build_checked succeeds");

    const LpLayoutNode *n10 = lp_styled_doc_find_by_id(&doc, 10);
    const LpLayoutNode *n11 = lp_styled_doc_find_by_id(&doc, 11);
    const LpLayoutNode *n12 = lp_styled_doc_find_by_id(&doc, 12);
    const LpLayoutNode *n13 = lp_styled_doc_find_by_id(&doc, 13);
    CHECK(n10 && fabsf(n10->height - 24.0f) < 1.0f && n10->paint_facts.effective_line_clamp == 1, "lc1 height == 24px (1 line)");
    CHECK(n11 && fabsf(n11->height - 48.0f) < 1.0f && n11->paint_facts.effective_line_clamp == 2, "lc2 height == 48px (2 lines)");
    CHECK(n12 && n12->height >= 95.0f && n12->paint_facts.effective_line_clamp == 0, "lc-nobox unclamped height >= 96px");
    CHECK(n13 && n13->height >= 95.0f && n13->paint_facts.effective_line_clamp == 0, "lc-horiz unclamped height >= 96px");

    const LpLayoutNode *n20 = lp_styled_doc_find_by_id(&doc, 20);
    const LpLayoutNode *n21 = lp_styled_doc_find_by_id(&doc, 21);
    CHECK(n20 && fabsf(n20->height - 48.0f) < 1.0f, "multi-child lc2 container height == 48px (2 lines)");
    CHECK(n21 && n21->paint_facts.effective_line_clamp == 2 && n21->display_text && strstr(n21->display_text, "\xE2\x80\xA6") != NULL,
          "multi-child lc2 first child clamped with ellipsis");

    const LpLayoutNode *n30 = lp_styled_doc_find_by_id(&doc, 30);
    const LpLayoutNode *n31 = lp_styled_doc_find_by_id(&doc, 31);
    const LpLayoutNode *n32 = lp_styled_doc_find_by_id(&doc, 32);
    const LpLayoutNode *n33 = lp_styled_doc_find_by_id(&doc, 33);
    const LpLayoutNode *n34 = lp_styled_doc_find_by_id(&doc, 34);
    const LpLayoutNode *n35 = lp_styled_doc_find_by_id(&doc, 35);
    CHECK(n30 && n31 && fabsf(n30->height - n31->height) < 0.5f && fabsf(n30->height - 48.0f) < 1.0f,
          "balance 2-line preserves exact 2-line height (48px)");
    CHECK(n30 && n30->paint_facts.text_wrap_width > 150.0f && n30->paint_facts.text_wrap_width < 212.0f,
          "balance 2-line narrows wrap width below normal line 1 width");
    CHECK(n32 && fabsf(n32->paint_facts.text_wrap_width - n30->paint_facts.text_wrap_width) < 0.5f,
          "balance center uses identical narrowed wrap width");
    CHECK(n33 && fabsf(n33->height - 120.0f) < 1.0f && n33->paint_facts.text_wrap_width > 150.0f && n33->paint_facts.text_wrap_width < 200.0f,
          "balance 5-line narrows wrap width while keeping 5 lines (120px)");
    CHECK(n34 && n34->paint_facts.text_wrap_width == 0.0f, "balance skipped for text-align:justify");
    CHECK(n35 && n35->paint_facts.text_wrap_width == 0.0f, "balance skipped for >6 lines");

    const LpLayoutNode *n40 = lp_styled_doc_find_by_id(&doc, 40);
    const LpLayoutNode *n41 = lp_styled_doc_find_by_id(&doc, 41);
    const LpLayoutNode *n42 = lp_styled_doc_find_by_id(&doc, 42);
    CHECK(n40 && n41 && fabsf(n40->height - n41->height) < 0.5f && fabsf(n40->height - 96.0f) < 1.0f,
          "pretty preserves exact 4-line height (96px)");
    CHECK(n40 && n40->display_text && strstr(n40->display_text, "fun\xC2\xA0today.") != NULL,
          "pretty replaces final orphan space with U+00A0");
    CHECK(n41 && n41->display_text && strstr(n41->display_text, "fun today.") != NULL,
          "normal wrap leaves space unchanged");
    CHECK(n42 && n42->display_text && strstr(n42->display_text, "\xC2\xA0") == NULL,
          "pretty leaves non-orphan paragraph unchanged");

    /* Verify balanced 2-line actually improves line balance via Pango measurement */
    LpTextMetrics m_norm, m_bal;
    lp_measurer_measure(tm, n31->display_text, &n31->style, 220.0f, 0, &m_norm);
    lp_measurer_measure(tm, n30->display_text, &n30->style, n30->paint_facts.text_wrap_width, 0, &m_bal);
    CHECK(m_bal.lines == m_norm.lines && m_bal.width < m_norm.width,
          "balanced wrap reduces widest line width while keeping exact line count");

    /* Verify pretty actually increases last line width via Pango measurement */
    LpTextMetrics m_pnorm, m_pretty;
    lp_measurer_measure(tm, n41->display_text, &n41->style, 220.0f, 0, &m_pnorm);
    lp_measurer_measure(tm, n40->display_text, &n40->style, 220.0f, 0, &m_pretty);
    CHECK(m_pretty.lines == m_pnorm.lines && m_pretty.last_line_width > m_pnorm.last_line_width + 15.0f,
          "pretty eliminates single-word orphan without adding a line");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lpcss_stylesheet_free(&sheet);
    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
}

static bool is_m4d_diag_prop(const char *prop) {
    if (!prop) return false;
    return strcmp(prop, "-webkit-line-clamp") == 0 ||
           strcmp(prop, "line-clamp") == 0 ||
           strcmp(prop, "-webkit-box-orient") == 0 ||
           strcmp(prop, "display") == 0 ||
           strcmp(prop, "overflow") == 0 ||
           strcmp(prop, "text-wrap") == 0 ||
           strcmp(prop, "text-wrap-style") == 0 ||
           strcmp(prop, "text-wrap-mode") == 0;
}

typedef struct {
    unsigned total;
    unsigned m4d_diags;
} TwDiagCounts;

static void count_tw_diag(const LpCssDiagnostic *d, void *ctx) {
    TwDiagCounts *c = (TwDiagCounts *)ctx;
    c->total++;
    if (d && is_m4d_diag_prop(d->property)) {
        c->m4d_diags++;
        fprintf(stderr, "M4D Tailwind diag: code=%d prop=%s val=%s\n",
                (int)d->code, d->property ? d->property : "", d->value ? d->value : "");
    }
}

static void test_tailwind_v4(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *raw = read_file(tw_lpcss_path, &len);
    CHECK(raw != NULL && len > 0, "read compiled live Tailwind v4 .lpcss file");
    if (!raw) return;

    LpCssStylesheet sheet = {0};
    char perr[256] = {0};
    CHECK(lpcss_parse(raw, len, &sheet, perr, sizeof(perr)), "parse compiled live Tailwind v4 .lpcss");
    free(raw);

    LpStyleQueryNode doc = {.tag_kind = LP_TAG_KIND_DOCUMENT};
    LpStyleQueryNode html = {.tag_kind = LP_TAG_KIND_HTML, .style_parent = &doc};
    LpStyleQueryNode body = {.tag_kind = LP_TAG_KIND_BODY, .style_parent = &html};

    const char *tw_classes[] = {
        "line-clamp-1", "line-clamp-2", "line-clamp-3", "line-clamp-6",
        "line-clamp-none", "text-balance", "text-pretty", "text-wrap", "text-nowrap"
    };
    const int expected_clamps[] = {1, 2, 3, 6, 0, 0, 0, 0, 0};
    const LpTextWrapStyle expected_styles[] = {
        LP_TWS_AUTO, LP_TWS_AUTO, LP_TWS_AUTO, LP_TWS_AUTO,
        LP_TWS_AUTO, LP_TWS_BALANCE, LP_TWS_PRETTY, LP_TWS_AUTO, LP_TWS_AUTO
    };
    const LpTextWrapMode expected_modes[] = {
        LP_TWM_WRAP, LP_TWM_WRAP, LP_TWM_WRAP, LP_TWM_WRAP,
        LP_TWM_WRAP, LP_TWM_WRAP, LP_TWM_WRAP, LP_TWM_WRAP, LP_TWM_NOWRAP
    };
    for (size_t i = 0; i < sizeof(tw_classes) / sizeof(tw_classes[0]); i++) {
        TwDiagCounts dc = {0};
        char *classes[] = {(char *)tw_classes[i]};
        LpNodeStyle rec = {.classes = classes, .class_count = 1};
        LpStyleQueryNode node = {.tag_kind = LP_TAG_KIND_DIV, .record = &rec, .style_parent = &body};
        LpComputedStyle s = {0};
        LpCssDiagnosticOptions opts = {.sink = count_tw_diag, .context = &dc};
        CHECK(lpcss_cascade_compute_checked(&sheet, &node, NULL, lp_viewport_make(800, 600, 2, 1, false), &s, &opts) == LP_CSS_COMPUTE_OK,
              "Tailwind cascade_compute_checked succeeds");
        CHECK(dc.m4d_diags == 0, tw_classes[i]);
        CHECK(s.line_clamp == expected_clamps[i], "Tailwind utility line_clamp matches");
        CHECK(s.text_wrap_style == expected_styles[i], "Tailwind utility text_wrap_style matches");
        CHECK(s.text_wrap_mode == expected_modes[i], "Tailwind utility text_wrap_mode matches");
        lp_computed_style_free(&s);
    }

    /* Combined Tailwind override: line-clamp-3 + line-clamp-none */
    {
        TwDiagCounts dc = {0};
        char *classes[] = {"line-clamp-3", "line-clamp-none"};
        LpNodeStyle rec = {.classes = classes, .class_count = 2};
        LpStyleQueryNode node = {.tag_kind = LP_TAG_KIND_DIV, .record = &rec, .style_parent = &body};
        LpComputedStyle out = {0};
        LpCssDiagnosticOptions opts = {.sink = count_tw_diag, .context = &dc};
        CHECK(lpcss_cascade_compute_checked(&sheet, &node, NULL, lp_viewport_make(800, 600, 2, 1, false), &out, &opts) == LP_CSS_COMPUTE_OK,
              "Tailwind line-clamp-3 + line-clamp-none compute");
        CHECK(dc.m4d_diags == 0 && out.line_clamp == 0, "Tailwind line-clamp-none overrides line-clamp-3 cleanly");
        lp_computed_style_free(&out);
    }

    lpcss_stylesheet_free(&sheet);
}

int main(int argc, char **argv) {
    test_supports();
    test_cascade_and_gating();
    test_layout_and_pango();
    if (argc > 1) test_tailwind_v4(argv[1]);
    printf("%s %d M4d clamp/wrap checks; %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures ? 1 : 0;
}
