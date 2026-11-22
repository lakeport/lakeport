/*
 * M4e Unit + Integration Test: field-sizing: content, ch/rch units, tab-size
 * Covers:
 *  - lp_text_tab_advance exact CSS Text 3 §4.2 math (including 0.5ch minimum advance & tab-size: 0)
 *  - @supports for field-sizing, ch/rch lengths, tab-size (<number> & <length> & invalid negatives/%)
 *  - ch/rch unit cascade with unrounded '0' advance width, root vs element font separation,
 *    font-size: 2ch parent-'0' resolution, calc/min/clamp with ch/rch, and 0.5em fallback
 *  - field-sizing: content | fixed non-inheritance, invalid rejection, and layout on <input> & <textarea>
 *    (value, placeholder, empty caret width, min/max-width clamping, 1-line & multi-line textarea)
 *  - tab-size inheritance, <number> & <length> (px, ch, rem, calc), negative rejection vs calc clamp,
 *    and LRU cache isolation across differing tab-size values
 *  - Real Pango shaping of tab-size: 0, 2, 4, 8, 40px, 4ch, 0.5ch minimum jump ("ab\tX"),
 *    tab-size: 0 with letter-spacing, and white-space: normal tab collapse
 *  - Live Tailwind v4 --minify compiled .lpcss (field-sizing-content, field-sizing-fixed,
 *    max-w-[65ch], w-[20ch], w-[15rch], [tab-size:2], [tab-size:40px], [tab-size:0],
 *    plus preflight tab-size: 4) with ZERO M4e diagnostics.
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

static void add_input_ex(LpViewMirror *m, uint32_t id, int64_t parent,
                         const char *value, const char *placeholder,
                         bool multiline, const char *classes) {
    LpDataTerm *content = ct(3, 2, R(s(value ? value : ""), unit(), none(),
                                     s(placeholder ? placeholder : ""),
                                     nat(multiline ? 1 : 0)));
    lc_install(m, id, content, classes, value ? value : "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = {.kind = LP_OP_PLACE, .id = id, .has_parent = true,
                        .parent = (uint32_t)parent, .index = (uint32_t)p->child_count};
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

/* Mock unrounded '0' advance measurer:
 * font_size * 0.625 for sans-serif (16px -> 10.0, 24px -> 15.0)
 * font_size * 0.59375 for monospace (16px -> 9.5 — fractional to catch ceilf bugs!) */
static float mock_measure_ch(void *ctx, const LpComputedStyle *cs) {
    (void)ctx;
    if (!cs) return 0.0f;
    if (cs->font_family && (strstr(cs->font_family, "mono") || strstr(cs->font_family, "Mono"))) {
        return cs->font_size * 0.59375f; /* 16px -> 9.5px exact */
    }
    return cs->font_size * 0.625f; /* 16px -> 10.0px, 24px -> 15.0px */
}

static void test_tab_advance_math(void) {
    double adv = -1.0;
    CHECK(lp_text_tab_advance(0.0, 0.0, 4.0, &adv) && adv == 0.0, "tab_advance interval==0 returns 0");
    CHECK(lp_text_tab_advance(12.0, 0.0, 4.0, &adv) && adv == 0.0, "tab_advance interval==0 at pos>0 returns 0");
    CHECK(lp_text_tab_advance(0.0, 32.0, 4.0, &adv) && fabs(adv - 32.0) < 1e-9, "tab_advance at 0 -> full interval");
    CHECK(lp_text_tab_advance(10.0, 32.0, 4.0, &adv) && fabs(adv - 22.0) < 1e-9, "tab_advance at 10 -> 22");
    CHECK(lp_text_tab_advance(28.0, 32.0, 4.0, &adv) && fabs(adv - 4.0) < 1e-9, "tab_advance at exact 0.5ch boundary -> 4");
    CHECK(lp_text_tab_advance(29.0, 32.0, 4.0, &adv) && fabs(adv - 35.0) < 1e-9, "tab_advance < 0.5ch minimum jumps to next stop (3 + 32 = 35)");
    CHECK(lp_text_tab_advance(32.0, 32.0, 4.0, &adv) && fabs(adv - 32.0) < 1e-9, "tab_advance at exact multiple -> full interval");
    CHECK(lp_text_tab_advance(19.8, 20.376, 5.094, &adv) && fabs(adv - (0.576 + 20.376)) < 1e-6, "tab_advance Chrome ab\\tX jump matches");
    CHECK(!lp_text_tab_advance(0.0, -5.0, 4.0, &adv), "tab_advance rejects negative interval");
    CHECK(!lp_text_tab_advance(NAN, 32.0, 4.0, &adv), "tab_advance rejects NaN position");
    CHECK(!lp_text_tab_advance(0.0, 32.0, 4.0, NULL), "tab_advance rejects NULL out");
}

static void test_supports(void) {
    CHECK(lpcss_supports_declaration("field-sizing", "content") == LP_SUPPORTS_TRUE, "@supports field-sizing: content");
    CHECK(lpcss_supports_declaration("field-sizing", "fixed") == LP_SUPPORTS_TRUE, "@supports field-sizing: fixed");
    CHECK(lpcss_supports_declaration("field-sizing", "auto") == LP_SUPPORTS_FALSE, "@supports field-sizing: auto is false");
    CHECK(lpcss_supports_declaration("field-sizing", "10px") == LP_SUPPORTS_FALSE, "@supports field-sizing: 10px is false");

    CHECK(lpcss_supports_declaration("width", "65ch") == LP_SUPPORTS_TRUE, "@supports width: 65ch");
    CHECK(lpcss_supports_declaration("max-width", "65ch") == LP_SUPPORTS_TRUE, "@supports max-width: 65ch");
    CHECK(lpcss_supports_declaration("width", "10rch") == LP_SUPPORTS_TRUE, "@supports width: 10rch");
    CHECK(lpcss_supports_declaration("padding-left", "2ch") == LP_SUPPORTS_TRUE, "@supports padding-left: 2ch");
    CHECK(lpcss_supports_declaration("width", "calc(10ch + 16px)") == LP_SUPPORTS_TRUE, "@supports width: calc(10ch + 16px)");

    CHECK(lpcss_supports_declaration("tab-size", "0") == LP_SUPPORTS_TRUE, "@supports tab-size: 0");
    CHECK(lpcss_supports_declaration("tab-size", "4") == LP_SUPPORTS_TRUE, "@supports tab-size: 4");
    CHECK(lpcss_supports_declaration("tab-size", "2.5") == LP_SUPPORTS_TRUE, "@supports tab-size: 2.5");
    CHECK(lpcss_supports_declaration("tab-size", "40px") == LP_SUPPORTS_TRUE, "@supports tab-size: 40px");
    CHECK(lpcss_supports_declaration("tab-size", "4ch") == LP_SUPPORTS_TRUE, "@supports tab-size: 4ch");
    CHECK(lpcss_supports_declaration("tab-size", "2rem") == LP_SUPPORTS_TRUE, "@supports tab-size: 2rem");
    CHECK(lpcss_supports_declaration("tab-size", "-2") == LP_SUPPORTS_FALSE, "@supports tab-size: -2 is false");
    CHECK(lpcss_supports_declaration("tab-size", "-10px") == LP_SUPPORTS_FALSE, "@supports tab-size: -10px is false");
    CHECK(lpcss_supports_declaration("tab-size", "50%") == LP_SUPPORTS_FALSE, "@supports tab-size: 50% is false");
    CHECK(lpcss_supports_declaration("tab-size", "auto") == LP_SUPPORTS_FALSE, "@supports tab-size: auto is false");
}

static void test_cascade_units_and_props(const uint8_t *lpcss, size_t lpcss_len) {
    LpCssStylesheet sheet = {0};
    char err[128] = {0};
    CHECK(lpcss_parse(lpcss, lpcss_len, &sheet, err, sizeof(err)), "parse M4e unit test lpcss");
    LpViewport vp = lp_viewport_make(800, 600, 1.0f, 1.0f, false);

    /* Root html node: font-size 16px, font-family monospace -> root_ch_px = 9.5 */
    char *root_cls[] = {"root-mono"};
    LpNodeStyle root_rec = {.classes = root_cls, .class_count = 1};
    LpStyleQueryNode root_q = {.tag_kind = LP_TAG_KIND_HTML, .record = &root_rec, .measure_ch = mock_measure_ch};
    LpNodeStyle body_rec = {0};
    LpStyleQueryNode body_q = {.tag_kind = LP_TAG_KIND_BODY, .record = &body_rec, .style_parent = &root_q, .measure_ch = mock_measure_ch};
    DiagCounts dc = {0};
    LpCssDiagnosticOptions dopt = {.sink = count_diag, .context = &dc};
    LpComputedStyle root_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &root_q, NULL, vp, &root_cs, &dopt) == LP_CSS_COMPUTE_OK, "compute root-mono");
    CHECK(dc.total == 0, "root-mono emits 0 diagnostics");
    CHECK(fabsf(root_cs.root_ch_px - 9.5f) < 1e-4f, "root_ch_px captures exact unrounded 9.5px");
    CHECK(root_cs.tab_size == 4.0f && !root_cs.tab_size_is_length, "root tab-size: 4 parsed");

    /* Child with 24px sans-serif font: elem_ch = 15.0, root_ch_px = 9.5 */
    char *child_cls[] = {"child-ch-rch"};
    LpNodeStyle child_rec = {.classes = child_cls, .class_count = 1};
    LpStyleQueryNode child_q = {.tag_kind = LP_TAG_KIND_DIV, .record = &child_rec, .style_parent = &body_q, .measure_ch = mock_measure_ch};
    memset(&dc, 0, sizeof(dc));
    LpComputedStyle child_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &child_q, &root_cs, vp, &child_cs, &dopt) == LP_CSS_COMPUTE_OK, "compute child-ch-rch");
    CHECK(dc.total == 0, "child-ch-rch emits 0 diagnostics");
    CHECK(fabsf(child_cs.width.px - 150.0f) < 1e-3f, "width: 10ch uses element 24px font '0' (15.0 * 10 = 150)");
    CHECK(fabsf(child_cs.max_width.px - 95.0f) < 1e-3f, "max-width: 10rch uses root 16px mono '0' (9.5 * 10 = 95)");
    CHECK(fabsf(child_cs.padding_left.px - 46.0f) < 1e-3f, "padding-left: calc(2ch + 16px) == 46px");
    CHECK(fabsf(child_cs.root_ch_px - 9.5f) < 1e-4f, "root_ch_px inherited unchanged to child");
    CHECK(child_cs.tab_size == 4.0f && !child_cs.tab_size_is_length, "tab-size: 4 inherited from root");
    CHECK(child_cs.field_sizing == LP_FIELD_SIZING_CONTENT, "field-sizing: content parsed");

    /* Grandchild checks field-sizing non-inheritance + font-size: 2ch (uses parent ch = 15.0 -> 30px) */
    char *grand_cls[] = {"grand-font-ch"};
    LpNodeStyle grand_rec = {.classes = grand_cls, .class_count = 1};
    LpStyleQueryNode grand_q = {.tag_kind = LP_TAG_KIND_INPUT, .record = &grand_rec, .style_parent = &child_q, .measure_ch = mock_measure_ch};
    memset(&dc, 0, sizeof(dc));
    LpComputedStyle grand_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &grand_q, &child_cs, vp, &grand_cs, &dopt) == LP_CSS_COMPUTE_OK, "compute grand-font-ch");
    CHECK(dc.total == 0, "grand-font-ch emits 0 diagnostics");
    CHECK(grand_cs.field_sizing == LP_FIELD_SIZING_FIXED, "field-sizing does NOT inherit");
    CHECK(fabsf(grand_cs.font_size - 30.0f) < 1e-3f, "font-size: 2ch uses parent '0' width (2 * 15 = 30px)");
    /* tab-size: 4ch on grandchild uses grandchild's own '0' (30 * 0.625 = 18.75 -> 4ch = 75px) */
    CHECK(grand_cs.tab_size_is_length && fabsf(grand_cs.tab_size - 75.0f) < 1e-3f, "tab-size: 4ch resolves length using element '0'");

    /* tab-size edge cases: invalid negative literal ignored; calc(-5px) clamps to 0 */
    char *edge_cls[] = {"ts-neg-literal"};
    LpNodeStyle edge_rec = {.classes = edge_cls, .class_count = 1};
    LpStyleQueryNode edge_q = {.tag_kind = LP_TAG_KIND_DIV, .record = &edge_rec, .style_parent = &body_q, .measure_ch = mock_measure_ch};
    LpComputedStyle edge_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &edge_q, &root_cs, vp, &edge_cs, NULL) == LP_CSS_COMPUTE_OK, "compute ts-neg-literal");
    CHECK(!edge_cs.tab_size_is_length && fabsf(edge_cs.tab_size - 6.0f) < 1e-4f, "negative tab-size literal rejected, keeps earlier 6");

    char *calc_neg_cls[] = {"ts-calc-neg"};
    LpNodeStyle calc_neg_rec = {.classes = calc_neg_cls, .class_count = 1};
    edge_q.record = &calc_neg_rec;
    LpComputedStyle calc_neg_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &edge_q, &root_cs, vp, &calc_neg_cs, NULL) == LP_CSS_COMPUTE_OK, "compute ts-calc-neg");
    CHECK(calc_neg_cs.tab_size_is_length && fabsf(calc_neg_cs.tab_size - 0.0f) < 1e-4f, "tab-size: calc(-5px) clamps to 0px");

    /* Fallback without measure_ch callback: 0.5 * font_size */
    char *fb_cls[] = {"ch-fallback"};
    LpNodeStyle fb_rec = {.classes = fb_cls, .class_count = 1};
    LpStyleQueryNode fb_q = {.tag_kind = LP_TAG_KIND_DIV, .record = &fb_rec, .style_parent = &body_q, .measure_ch = NULL};
    LpComputedStyle fb_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &fb_q, NULL, vp, &fb_cs, NULL) == LP_CSS_COMPUTE_OK, "compute ch-fallback");
    CHECK(fabsf(fb_cs.width.px - 100.0f) < 1e-3f, "10ch without measure_ch falls back to 0.5 * 20px * 10 = 100px");

    lp_computed_style_free(&fb_cs);
    lp_computed_style_free(&calc_neg_cs);
    lp_computed_style_free(&edge_cs);
    lp_computed_style_free(&grand_cs);
    lp_computed_style_free(&child_cs);
    lp_computed_style_free(&root_cs);
    lpcss_stylesheet_free(&sheet);
}

static void test_pango_layout_and_tabs(const uint8_t *lpcss, size_t lpcss_len) {
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(2.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err = {0};
    CHECK(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY, "create Pango native engine");

    LpNativeStylesheet *sheet = NULL;
    CHECK(lp_native_stylesheet_parse(lpcss, lpcss_len, &sheet, &err) == LP_NATIVE_READY, "parse layout stylesheet");

    LpViewMirror m = {0};
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root-page");
    /* ch / rch boxes */
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "box-ch10");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "box-ch10-24");
    lc_add(&m, LC_CONTAINER, 12, 11, NULL, "box-rch10");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "box-ch10-mono");

    /* field-sizing controls */
    add_input_ex(&m, 20, 1, "Hi", "", false, "inp fs-fixed");
    add_input_ex(&m, 21, 1, "Hi", "", false, "inp fs-content");
    add_input_ex(&m, 22, 1, "Lakeport Native CSS Field Sizing", "", false, "inp fs-content");
    add_input_ex(&m, 23, 1, "", "Enter name", false, "inp fs-content");
    add_input_ex(&m, 24, 1, "", "", false, "inp fs-content");
    add_input_ex(&m, 25, 1, "A very long string that exceeds max width", "", false, "inp fs-content fs-clamped");
    add_input_ex(&m, 26, 1, "Line one", "", true, "ta fs-content");
    add_input_ex(&m, 27, 1, "Line one\nLine two is longer\nLine three", "", true, "ta fs-content");
    add_input_ex(&m, 28, 1, "", "Write here", true, "ta fs-content");
    add_input_ex(&m, 29, 1, "Line one", "", true, "ta fs-fixed");

    /* tab-size spans (flex-column align-items:flex-start so box width == text width) */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "tab-row");
    lc_add(&m, LC_TEXT, 31, 30, "\tX", "pre ts0");
    lc_add(&m, LC_TEXT, 32, 30, "\tX", "pre ts2");
    lc_add(&m, LC_TEXT, 33, 30, "\tX", "pre ts4");
    lc_add(&m, LC_TEXT, 34, 30, "\tX", "pre ts8");
    lc_add(&m, LC_TEXT, 35, 30, "\tX", "pre ts40px");
    lc_add(&m, LC_TEXT, 36, 30, "ab\tX", "pre ts4");
    lc_add(&m, LC_TEXT, 37, 30, "\t\tX", "pre ts4");
    lc_add(&m, LC_TEXT, 38, 30, "a\tb", "ts-norm");
    lc_add(&m, LC_TEXT, 39, 30, "a b", "ts-norm");
    lc_add(&m, LC_TEXT, 40, 30, "a\tb", "pre ts0 ls6");
    lc_add(&m, LC_TEXT, 41, 30, "ab", "pre ts0 ls6");
    /* LRU cache isolation: identical string "a\tb" measured under ts2 vs ts8 */
    lc_add(&m, LC_TEXT, 42, 30, "a\tb", "pre ts2");
    lc_add(&m, LC_TEXT, 43, 30, "a\tb", "pre ts8");
    lc_add(&m, LC_TEXT, 44, 30, "X", "pre ts4");
    lc_add(&m, LC_TEXT, 45, 30, "\tX", "pre ts4ch");

    LpNativeFrameRequest req = {0};
    req.host_epoch = (LpEpoch){1, 1, 1};
    req.mirror = &m;
    req.stylesheet = sheet;
    req.viewport = lp_viewport_make(800, 600, 1.0f, 1.0f, false);
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep = {0};
    CHECK(lp_native_frame_build(engine, &req, &frame, &rep, &err) == LP_NATIVE_READY, "build M4e Pango frame");
    CHECK(rep.unresolved_css_count == 0, "M4e layout stylesheet has 0 unresolved CSS");

    /* Check real DejaVu Sans ch/rch widths against Chrome 156 empirical facts (~101.8, ~152.7, ~101.8, ~96.3) */
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    const LpLayoutNode *n11 = lp_native_frame_find(frame, 11);
    const LpLayoutNode *n12 = lp_native_frame_find(frame, 12);
    const LpLayoutNode *n13 = lp_native_frame_find(frame, 13);
    CHECK(n10 && n10->width > 95.0f && n10->width < 108.0f, "10ch DejaVu Sans 16px ~101.8px");
    CHECK(n11 && n11->width > n10->width * 1.4f && n11->width < n10->width * 1.6f, "10ch at 24px is 1.5x of 16px");
    CHECK(n12 && fabsf(n12->width - n10->width) < 1.0f, "10rch inside 24px parent equals root 16px 10ch");
    CHECK(n13 && n13->width > 88.0f && n13->width < 102.0f, "10ch monospace matches mono '0' width");

    /* Check field-sizing: content vs fixed */
    const LpLayoutNode *n20 = lp_native_frame_find(frame, 20);
    const LpLayoutNode *n21 = lp_native_frame_find(frame, 21);
    const LpLayoutNode *n22 = lp_native_frame_find(frame, 22);
    const LpLayoutNode *n23 = lp_native_frame_find(frame, 23);
    const LpLayoutNode *n24 = lp_native_frame_find(frame, 24);
    const LpLayoutNode *n25 = lp_native_frame_find(frame, 25);
    const LpLayoutNode *n26 = lp_native_frame_find(frame, 26);
    const LpLayoutNode *n27 = lp_native_frame_find(frame, 27);
    const LpLayoutNode *n28 = lp_native_frame_find(frame, 28);
    const LpLayoutNode *n29 = lp_native_frame_find(frame, 29);

    CHECK(n20 && n20->width >= 170.0f, "input field-sizing:fixed keeps default 10em+pad+border (~178px) width");
    CHECK(n21 && n21->width < 60.0f && n21->width > 25.0f, "input field-sizing:content 'Hi' shrinks to text + pad/border");
    CHECK(n22 && n22->width > n20->width, "input field-sizing:content long value grows beyond fixed width");
    CHECK(n23 && n23->width > n21->width && n23->width < 150.0f, "input field-sizing:content empty value sizes to placeholder");
    /* 1px caret + 16px padding + 2px border = 19px */
    CHECK(n24 && fabsf(n24->width - 19.0f) <= 1.5f, "input field-sizing:content empty sizes to caret + pad/border (~19px)");
    CHECK(n25 && fabsf(n25->width - 120.0f) <= 1.0f, "input field-sizing:content respects max-width: 120px");
    /* textarea: line-height 24px + 8px pad + 2px border => 1 line = 34px, 3 lines = 82px, fixed = 2-row min = 58px */
    CHECK(n26 && fabsf(n26->height - 34.0f) <= 1.5f, "textarea field-sizing:content 1 line height ~34px");
    CHECK(n27 && fabsf(n27->height - 82.0f) <= 1.5f && n27->width > n26->width, "textarea field-sizing:content 3 lines height ~82px and wider");
    CHECK(n28 && fabsf(n28->height - 34.0f) <= 1.5f && n28->width > 70.0f, "textarea field-sizing:content empty + placeholder min 1 line (~34px)");
    CHECK(n29 && fabsf(n29->height - 58.0f) <= 1.5f && n29->height > n26->height + 20.0f, "textarea field-sizing:fixed keeps default 2-row min height (~58px)");

    /* Check tab-size real Pango shaping */
    const LpLayoutNode *n31 = lp_native_frame_find(frame, 31); /* \tX ts0 */
    const LpLayoutNode *n32 = lp_native_frame_find(frame, 32); /* \tX ts2 */
    const LpLayoutNode *n33 = lp_native_frame_find(frame, 33); /* \tX ts4 */
    const LpLayoutNode *n34 = lp_native_frame_find(frame, 34); /* \tX ts8 */
    const LpLayoutNode *n35 = lp_native_frame_find(frame, 35); /* \tX ts40px */
    const LpLayoutNode *n36 = lp_native_frame_find(frame, 36); /* ab\tX ts4 */
    const LpLayoutNode *n37 = lp_native_frame_find(frame, 37); /* \t\tX ts4 */
    const LpLayoutNode *n38 = lp_native_frame_find(frame, 38); /* a\tb normal */
    const LpLayoutNode *n39 = lp_native_frame_find(frame, 39); /* a b normal */
    const LpLayoutNode *n40 = lp_native_frame_find(frame, 40); /* a\tb ts0 ls6 */
    const LpLayoutNode *n41 = lp_native_frame_find(frame, 41); /* ab ts0 ls6 */
    const LpLayoutNode *n42 = lp_native_frame_find(frame, 42); /* a\tb ts2 */
    const LpLayoutNode *n43 = lp_native_frame_find(frame, 43); /* a\tb ts8 */
    const LpLayoutNode *n44 = lp_native_frame_find(frame, 44); /* X ts4 */
    const LpLayoutNode *n45 = lp_native_frame_find(frame, 45); /* \tX ts4ch */

    CHECK(n31 && n44 && fabsf(n31->width - n44->width) <= 1.0f, "tab-size: 0 makes \\t zero-width");
    CHECK(n32 && n33 && n34 && n32->width > n31->width && n33->width > n32->width && n34->width > n33->width,
          "tab-size: 0 < 2 < 4 < 8 strictly increasing");
    CHECK(n35 && n44 && fabsf((n35->width - n44->width) - 40.0f) <= 1.5f, "tab-size: 40px adds exact 40px");
    CHECK(n36 && n37 && fabsf(n36->width - n37->width) <= 1.5f, "ab\\tX with tab-size:4 jumps to 2nd stop (0.5ch min rule) matching \\t\\tX");
    CHECK(n38 && n39 && fabsf(n38->width - n39->width) <= 1.0f, "white-space:normal collapses \\t to space");
    CHECK(n40 && n41 && fabsf(n40->width - n41->width) <= 1.0f, "tab-size:0 with letter-spacing:6px matches 'ab' exactly (0 width for \\t)");
    CHECK(n42 && n43 && n43->width > n42->width + 15.0f, "LRU cache does NOT collide a\\tb across tab-size:2 vs tab-size:8");
    CHECK(n45 && n44 && n10 && fabsf((n45->width - n44->width) - (n10->width * 0.4f)) <= 1.5f,
          "tab-size: 4ch adds exact 4 * ch width");

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
}

static void test_tailwind_v4_compiled(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file(tw_lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load live Tailwind v4 M4e .lpcss");
    if (!bytes) return;

    LpCssStylesheet sheet = {0};
    char err[128] = {0};
    CHECK(lpcss_parse(bytes, len, &sheet, err, sizeof(err)), "parse live Tailwind v4 M4e .lpcss");
    LpViewport vp = lp_viewport_make(800, 600, 1.0f, 1.0f, false);

    /* Root html inherits Tailwind v4 preflight tab-size: 4! */
    LpNodeStyle root_rec = {0};
    LpStyleQueryNode root_q = {.tag_kind = LP_TAG_KIND_HTML, .record = &root_rec, .measure_ch = mock_measure_ch};
    LpNodeStyle body_rec = {0};
    LpStyleQueryNode body_q = {.tag_kind = LP_TAG_KIND_BODY, .record = &body_rec, .style_parent = &root_q, .measure_ch = mock_measure_ch};
    DiagCounts rdc = {0};
    LpCssDiagnosticOptions rdopt = {.sink = count_diag, .context = &rdc};
    LpComputedStyle root_cs = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &root_q, NULL, vp, &root_cs, &rdopt) == LP_CSS_COMPUTE_OK, "compute html root from TW v4");
    CHECK(fabsf(root_cs.tab_size - 4.0f) < 1e-4f && !root_cs.tab_size_is_length, "Tailwind v4 preflight sets html tab-size: 4");

    /* Check field-sizing-content + max-w-[65ch] + [tab-size:2] on div (avoids preflight textarea resize:vertical) */
    char *cls1[] = {"field-sizing-content", "max-w-[65ch]", "[tab-size:2]"};
    LpNodeStyle rec1 = {.classes = cls1, .class_count = 3};
    LpStyleQueryNode q = {.tag_kind = LP_TAG_KIND_DIV, .record = &rec1, .style_parent = &body_q, .measure_ch = mock_measure_ch};
    DiagCounts dc = {0};
    LpCssDiagnosticOptions dopt = {.sink = count_diag, .context = &dc};
    LpComputedStyle cs1 = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &q, &root_cs, vp, &cs1, &dopt) == LP_CSS_COMPUTE_OK, "compute TW cs1");
    CHECK(cs1.field_sizing == LP_FIELD_SIZING_CONTENT, "Tailwind field-sizing-content applies");
    CHECK(cs1.max_width.kind == LP_LEN_VALUE && fabsf(cs1.max_width.px - 650.0f) < 1.0f, "Tailwind max-w-[65ch] computes 65 * 10 = 650px");
    CHECK(!cs1.tab_size_is_length && fabsf(cs1.tab_size - 2.0f) < 1e-4f, "Tailwind [tab-size:2] applies");

    /* Check field-sizing-fixed + w-[15rch] + [tab-size:40px] */
    char *cls2[] = {"field-sizing-fixed", "w-[15rch]", "[tab-size:40px]"};
    LpNodeStyle rec2 = {.classes = cls2, .class_count = 3};
    q.record = &rec2;
    LpComputedStyle cs2 = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &q, &root_cs, vp, &cs2, &dopt) == LP_CSS_COMPUTE_OK, "compute TW cs2");
    CHECK(cs2.field_sizing == LP_FIELD_SIZING_FIXED, "Tailwind field-sizing-fixed applies");
    CHECK(cs2.width.kind == LP_LEN_VALUE && fabsf(cs2.width.px - 150.0f) < 1.0f, "Tailwind w-[15rch] computes 15 * 10 = 150px");
    CHECK(cs2.tab_size_is_length && fabsf(cs2.tab_size - 40.0f) < 1e-4f, "Tailwind [tab-size:40px] applies");

    /* Check [tab-size:0] */
    char *cls3[] = {"[tab-size:0]"};
    LpNodeStyle rec3 = {.classes = cls3, .class_count = 1};
    q.record = &rec3;
    LpComputedStyle cs3 = {0};
    CHECK(lpcss_cascade_compute_checked(&sheet, &q, &root_cs, vp, &cs3, &dopt) == LP_CSS_COMPUTE_OK, "compute TW cs3");
    CHECK(!cs3.tab_size_is_length && fabsf(cs3.tab_size - 0.0f) < 1e-4f, "Tailwind [tab-size:0] applies");

    /* Verify ZERO diagnostics for any M4e property in Tailwind v4! */
    CHECK(dc.unresolved == 0 && dc.unsupported == 0 && dc.no_consumer == 0,
          "Tailwind v4 M4e classes emit 0 unresolved/unsupported/no-consumer diagnostics");

    lp_computed_style_free(&cs3);
    lp_computed_style_free(&cs2);
    lp_computed_style_free(&cs1);
    lp_computed_style_free(&root_cs);
    lpcss_stylesheet_free(&sheet);
    free(bytes);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s unit.lpcss layout.lpcss [tw_m4e.lpcss]\n", argv[0]);
        return 2;
    }
    test_tab_advance_math();
    test_supports();

    size_t ulen = 0, llen = 0;
    uint8_t *ubytes = read_file(argv[1], &ulen);
    uint8_t *lbytes = read_file(argv[2], &llen);
    assert(ubytes && lbytes);
    test_cascade_units_and_props(ubytes, ulen);
    test_pango_layout_and_tabs(lbytes, llen);
    free(ubytes);
    free(lbytes);

    if (argc >= 4 && argv[3][0]) {
        test_tailwind_v4_compiled(argv[3]);
    }

    if (failures) {
        fprintf(stderr, "FAIL %d/%d M4e field/ch/tab checks\n", failures, checks);
        return 1;
    }
    printf("PASS %d M4e field/ch/tab checks; 0 failures\n", checks);
    return 0;
}
