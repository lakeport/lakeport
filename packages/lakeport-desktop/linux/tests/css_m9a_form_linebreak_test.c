/* M9a Unit + Layout + Binary .lpcss + Live Tailwind v4.3.5 Verification:
 * - Form Pseudo-Elements: ::placeholder (CSS Pseudo-Elements 4 §3.3 whitelist, bg, opacity,
 *   font/text properties, attribute/state selectors) & ::file-selector-button + <input type="file">
 * - CSS Text Level 3/4: line-break (auto | loose | normal | strict | anywhere)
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
#include "lp_multicol_float_native.h"

#ifdef LP_M9A_USE_PANGO
#include "text_pango_native.h"
#endif

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); } \
} while (0)

#ifndef LP_M9A_USE_PANGO
static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.75f;
    out->descent_css_px = fs * 0.25f;
    return LP_NATIVE_READY;
}

/* Mock measurer that honors U+200B (ZWSP) break points & break_anywhere so cross-platform
 * tests verify line-break wrapping deterministically on Windows/macOS too. */
static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    float cw = fs * 0.5f;
    const char *raw = (const char *)req->text.data;
    size_t rlen = req->text.length;
    char *prep = NULL;
    if (rlen > 0 && req->style && req->style->line_break != LP_LINE_BREAK_AUTO) {
        size_t need = lp_text_prepare_line_break(raw, rlen, (uint8_t)req->style->line_break, NULL, 0);
        prep = (char *)malloc(need + 1);
        assert(prep != NULL);
        lp_text_prepare_line_break(raw, rlen, (uint8_t)req->style->line_break, prep, need + 1);
        raw = prep;
        rlen = need;
    }
    /* Count visible codepoints and break opportunities (space or U+200B) */
    float max_w = req->max_width_css_px;
    int lines = 1;
    float cur_w = 0.0f, max_line_w = 0.0f;
    float seg_w = 0.0f;
    bool seg_breakable = false;
    for (size_t i = 0; i < rlen; ) {
        uint8_t b = (uint8_t)raw[i];
        /* U+200B ZWSP = E2 80 8B, U+2060 WJ = E2 81 A0 */
        if (i + 2 < rlen && b == 0xE2 && (uint8_t)raw[i + 1] == 0x80 && (uint8_t)raw[i + 2] == 0x8B) {
            if (isfinite(max_w) && cur_w > 0.0f && cur_w + seg_w > max_w) {
                if (cur_w > max_line_w) max_line_w = cur_w;
                lines++;
                cur_w = seg_w;
            } else {
                cur_w += seg_w;
            }
            seg_w = 0.0f;
            seg_breakable = true;
            i += 3;
            continue;
        }
        if (i + 2 < rlen && b == 0xE2 && (uint8_t)raw[i + 1] == 0x81 && (uint8_t)raw[i + 2] == 0xA0) {
            i += 3;
            continue;
        }
        size_t clen = (b < 0x80) ? 1 : ((b & 0xE0) == 0xC0 ? 2 : ((b & 0xF0) == 0xE0 ? 3 : 4));
        if (i + clen > rlen) clen = rlen - i;
        if (b == ' ') {
            if (isfinite(max_w) && cur_w > 0.0f && cur_w + seg_w > max_w) {
                if (cur_w > max_line_w) max_line_w = cur_w;
                lines++;
                cur_w = seg_w + cw;
            } else {
                cur_w += seg_w + cw;
            }
            seg_w = 0.0f;
            seg_breakable = true;
        } else {
            seg_w += cw;
        }
        i += clen;
    }
    if (seg_w > 0.0f) {
        if (isfinite(max_w) && seg_breakable && cur_w > 0.0f && cur_w + seg_w > max_w) {
            if (cur_w > max_line_w) max_line_w = cur_w;
            lines++;
            cur_w = seg_w;
        } else {
            cur_w += seg_w;
        }
    }
    if (cur_w > max_line_w) max_line_w = cur_w;
    if (isfinite(max_w) && max_line_w > max_w) max_line_w = max_w;
    free(prep);

    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = max_line_w;
    out->logical_height_css_px = (float)lines * fs;
    out->last_line_width_css_px = cur_w;
    out->lines = lines;
    return LP_NATIVE_READY;
}
#endif

static LpTextMeasurer *make_measurer(void) {
#ifdef LP_M9A_USE_PANGO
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
#ifdef LP_M9A_USE_PANGO
    lp_measurer_destroy(tm);
#else
    lp_measurer_destroy_callbacks(tm);
#endif
}

static void lc_add_input_ex(LpViewMirror *m, uint32_t id, int64_t parent,
                            const char *classes, const char *value,
                            const char *placeholder, const char *const *kv, bool disabled) {
    LpDataTerm *content = ct(3, 2, R(s(value ? value : ""), unit(), none(),
                                     s(placeholder ? placeholder : ""), nat(0)));
    lc_install(m, id, content, classes, "", kv, 0, 0, 0, false);
    if (disabled) {
        LpMirrorNode *mn = lp_mirror_get(m, id);
        assert(mn != NULL);
        mn->enabled = false;
    }
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true,
                         .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i] && doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "FAIL: cannot open %s\n", path); exit(1); }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    assert(sz > 0);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    assert(buf != NULL);
    assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = '\0';
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static void parse_css_into(const char *css, LpCssStylesheet *sheet) {
    memset(sheet, 0, sizeof(*sheet));
    assert(lpcss_supplement_from_css(sheet, css, strlen(css)));
}

static void test_placeholder_full_spec(LpTextMeasurer *tm) {
    const char *css =
        "body { margin: 0; font-family: sans-serif; color: #123456; }\n"
        ".plain { color: #123456; }\n"
        ".styled { --ph-fg: #e11d48; --ph-bg: #fef3c7; color: #111827; font-size: 14px; }\n"
        ".styled::placeholder {\n"
        "  color: var(--ph-fg);\n"
        "  background-color: var(--ph-bg);\n"
        "  opacity: 0.5;\n"
        "  font-style: italic;\n"
        "  font-weight: 700;\n"
        "  font-size: 18px;\n"
        "  letter-spacing: 2px;\n"
        "  word-spacing: 4px;\n"
        "  text-transform: uppercase;\n"
        "  text-decoration: underline;\n"
        "  text-shadow: 1px 2px 3px rgba(0,0,0,0.4);\n"
        "  line-break: anywhere;\n"
        "  padding: 25px;\n"
        "  margin: 19px;\n"
        "  border: 6px solid #ff0000;\n"
        "  width: 500px;\n"
        "  height: 220px;\n"
        "  display: block;\n"
        "  position: absolute;\n"
        "  box-shadow: 0 0 12px #00ff00;\n"
        "  outline: 4px solid #0000ff;\n"
        "  transform: rotate(35deg);\n"
        "  filter: blur(5px);\n"
        "}\n"
        "input[type=\"text\"].attr-ph::placeholder { color: #059669; opacity: 1; }\n"
        "input[disabled].dis-ph::placeholder { color: #9ca3af; font-style: italic; }\n"
        "input.foc-ph:focus::placeholder { color: #2563eb; opacity: 0.75; }\n"
        ".vis-hide::placeholder { visibility: hidden; }\n"
        ".has-val::placeholder { color: #ff00ff; }\n";

    LpCssStylesheet sheet;
    parse_css_into(css, &sheet);
    CHECK(sheet.has_placeholder_rules, "sheet tracks has_placeholder_rules");

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "");
    lc_add_input_ex(&m, 2, 1, "plain", "", "Default hint", NULL, false);
    lc_add_input_ex(&m, 3, 1, "styled", "", "hello world", NULL, false);
    lc_add_input_ex(&m, 4, 1, "attr-ph", "", "Attr match", NULL, false);
    const char *dis_kv[] = { "disabled", "", NULL };
    lc_add_input_ex(&m, 5, 1, "dis-ph", "", "Disabled hint", dis_kv, true);
    lc_add_input_ex(&m, 6, 1, "foc-ph", "", "Focused hint", NULL, false);
    lc_add_input_ex(&m, 7, 1, "vis-hide", "", "Hidden hint", NULL, false);
    lc_add_input_ex(&m, 8, 1, "has-val", "Typed value", "Should hide", NULL, false);

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { .hover_id = -1, .active_id = -1, .focus_id = 6 };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep = {0};
    LpNativeError nerr = {0};
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
          "placeholder layout build succeeds");

    const LpLayoutNode *n2 = find_node(&doc, 2);
    assert(n2 != NULL);
    CHECK(lp_layout_placeholder_color(n2) == 0x88123456u, "unstyled ::placeholder preserves 0x88 alpha fallback");
    CHECK(lp_layout_placeholder_bg_color(n2) == 0x00000000u, "unstyled ::placeholder bg is transparent");

    const LpLayoutNode *n3 = find_node(&doc, 3);
    assert(n3 != NULL && n3->placeholder_style != NULL);
    const LpComputedStyle *ps3 = lp_layout_placeholder_style(n3);
    CHECK(strcmp(lp_layout_placeholder_text(n3), "HELLO WORLD") == 0, "::placeholder text-transform: uppercase applied");
    CHECK(lp_layout_placeholder_color(n3) == 0x80E11D48u, "::placeholder color modulated by opacity 0.5");
    CHECK(lp_layout_placeholder_bg_color(n3) == 0x80FEF3C7u, "::placeholder background-color modulated by opacity 0.5");
    CHECK(ps3->italic == true, "::placeholder font-style: italic");
    CHECK(ps3->font_weight == 700, "::placeholder font-weight: 700");
    CHECK(fabsf(ps3->font_size - 18.0f) < 0.01f, "::placeholder font-size: 18px");
    CHECK(fabsf(ps3->letter_spacing - 2.0f) < 0.01f, "::placeholder letter-spacing: 2px");
    CHECK(fabsf(ps3->word_spacing - 4.0f) < 0.01f, "::placeholder word-spacing: 4px");
    CHECK((ps3->text_decoration & 1u) != 0, "::placeholder text-decoration: underline");
    CHECK(ps3->text_shadow_count == 1, "::placeholder text-shadow allowed");
    CHECK(ps3->line_break == LP_LINE_BREAK_ANYWHERE, "::placeholder line-break allowed");

    /* CSS Pseudo-Elements 4 §3.3 disallowed properties MUST be ignored */
    CHECK(ps3->display == LP_DISP_INLINE, "::placeholder ignores display: block");
    CHECK(ps3->position == LP_POS_STATIC, "::placeholder ignores position: absolute");
    CHECK(ps3->padding_top.px == 0.0f && ps3->padding_left.px == 0.0f, "::placeholder ignores padding");
    CHECK(ps3->margin_top.px == 0.0f && ps3->margin_left.px == 0.0f, "::placeholder ignores margin");
    CHECK(ps3->border_top == 0.0f && ps3->border_top_style == LP_BORDER_NONE, "::placeholder ignores border");
    CHECK(ps3->width.kind == LP_LEN_AUTO && ps3->height.kind == LP_LEN_AUTO, "::placeholder ignores width/height");
    CHECK(ps3->shadow_count == 0, "::placeholder ignores box-shadow");
    CHECK(ps3->outline_width == 0.0f && ps3->outline_style == LP_OUTLINE_NONE, "::placeholder ignores outline");
    CHECK(ps3->transform.count == 0, "::placeholder ignores transform");
    CHECK(ps3->filter.count == 0, "::placeholder ignores filter");

    const LpLayoutNode *n4 = find_node(&doc, 4);
    CHECK(n4 && lp_layout_placeholder_color(n4) == 0xFF059669u, "input[type=text]::placeholder matches default text input");
    const LpLayoutNode *n5 = find_node(&doc, 5);
    CHECK(n5 && lp_layout_placeholder_color(n5) == 0xFF9CA3AFu && lp_layout_placeholder_style(n5)->italic,
          "input[disabled]::placeholder matches disabled input");
    const LpLayoutNode *n6 = find_node(&doc, 6);
    CHECK(n6 && lp_layout_placeholder_color(n6) == 0xBF2563EBu, "input:focus::placeholder matches focused input");
    const LpLayoutNode *n7 = find_node(&doc, 7);
    CHECK(n7 && !lp_layout_placeholder_style(n7)->visible, "::placeholder visibility: hidden propagates");
    const LpLayoutNode *n8 = find_node(&doc, 8);
    CHECK(n8 && lp_layout_placeholder_text(n8) == NULL, "non-empty input suppresses placeholder text");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
}

static void test_file_selector_button(LpTextMeasurer *tm, const char *lpcss_path) {
    const char *css =
        "body { margin: 0; font-family: sans-serif; font-size: 14px; }\n"
        "input[type=\"file\"].attr-check { color: #334155; }\n"
        "input[type=\"text\"].attr-check { color: #dc2626; }\n"
        ".custom::file-selector-button {\n"
        "  background-color: #ede9fe;\n"
        "  color: #6d28d9;\n"
        "  border: none;\n"
        "  border-radius: 9999px;\n"
        "  padding: 6px 14px;\n"
        "  margin-inline-end: 16px;\n"
        "  font-weight: 700;\n"
        "  text-transform: uppercase;\n"
        "}\n"
        ".custom:hover::file-selector-button { background-color: #ddd6fe; }\n"
        ".rtl-file { direction: rtl; }\n"
        ".rtl-file::file-selector-button { margin-inline-end: 12px; background-color: #dcfce7; border: 0; }\n"
        ".hide-btn::file-selector-button { display: none; }\n"
        ".bad-single:file-selector-button { background-color: #ff0000; }\n"
        "@supports selector(::file-selector-button) { .sup-fsb { opacity: 0.5; } }\n"
        "@supports selector(:file-selector-button) { .sup-bad-fsb { opacity: 0.25; } }\n";

    LpCssStylesheet sheet;
    parse_css_into(css, &sheet);
    CHECK(sheet.has_file_selector_button_rules, "sheet tracks has_file_selector_button_rules");

    const char *file_kv[] = { "type", "file", NULL };
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "");
    lc_add_input_ex(&m, 2, 1, "attr-check", "", NULL, file_kv, false);
    lc_add_input_ex(&m, 3, 1, "attr-check", "", "txt", NULL, false);
    lc_add_input_ex(&m, 4, 1, "custom", "budget-2026.pdf", NULL, file_kv, false);
    lc_add_input_ex(&m, 5, 1, "custom", "", NULL, file_kv, false);
    lc_add_input_ex(&m, 6, 1, "rtl-file", "", NULL, file_kv, false);
    lc_add_input_ex(&m, 7, 1, "hide-btn", "hidden-btn.txt", NULL, file_kv, false);
    lc_add_input_ex(&m, 8, 1, "bad-single", "", NULL, file_kv, false);
    lc_add(&m, LC_CONTAINER, 9, 1, "", "sup-fsb");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "sup-bad-fsb");

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { .hover_id = 5, .active_id = -1, .focus_id = -1 };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep = {0};
    LpNativeError nerr = {0};
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
          "file-selector-button layout build succeeds");

    const LpLayoutNode *n2 = find_node(&doc, 2);
    const LpLayoutNode *n3 = find_node(&doc, 3);
    assert(n2 && n3);
    CHECK(lp_layout_is_file_input(n2), "lp_layout_is_file_input true for type=file");
    CHECK(!lp_layout_is_file_input(n3), "lp_layout_is_file_input false for default text input");
    CHECK(n2->style.color == 0xFF334155u, "input[type=file] matched file input");
    CHECK(n3->style.color == 0xFFDC2626u, "input[type=text] matched default text input");
    CHECK(n2->child_count == 2, "file input synthesizes 2 children (button + filename)");
    CHECK(n2->children[0]->kind == LP_LN_BUTTON && n2->children[0]->is_pseudo, "child[0] is pseudo button");
    CHECK(strcmp(n2->children[0]->display_text, "Choose File") == 0, "default button label is Choose File");
    CHECK(n2->children[0]->style.background_color == 0xFFEFEFEFu, "UA button bg is #efefef");
    CHECK(n2->children[0]->style.border_top == 1.0f && n2->children[0]->style.border_top_color == 0xFF767676u,
          "UA button border is 1px solid #767676");
    CHECK(fabsf(n2->children[0]->style.margin_right.px - 4.0f) < 0.01f, "UA button margin-inline-end is 4px");
    CHECK(n2->children[1]->kind == LP_LN_TEXT && strcmp(n2->children[1]->display_text, "No file chosen") == 0,
          "empty file input shows No file chosen");
    CHECK(n2->children[1]->x > n2->children[0]->x + n2->children[0]->width,
          "filename text laid out horizontally after Choose File button");

    const LpLayoutNode *n4 = find_node(&doc, 4);
    assert(n4 && n4->child_count == 2);
    const LpLayoutNode *b4 = n4->children[0];
    CHECK(b4->style.background_color == 0xFFEDE9FEu, "author ::file-selector-button background-color");
    CHECK(b4->style.color == 0xFF6D28D9u, "author ::file-selector-button color");
    CHECK(b4->style.border_top == 0.0f && b4->style.border_top_style == LP_BORDER_NONE,
          "author border: none overrides UA 1px solid #767676");
    CHECK(b4->style.radii[0].px >= 9999.0f, "author border-radius: 9999px");
    CHECK(fabsf(b4->pad_top - 6.0f) < 0.01f && fabsf(b4->pad_left - 14.0f) < 0.01f, "author padding: 6px 14px");
    CHECK(fabsf(b4->style.margin_right.px - 16.0f) < 0.01f, "author margin-inline-end: 16px");
    CHECK(b4->style.font_weight == 700, "author font-weight: 700");
    CHECK(strcmp(b4->display_text, "CHOOSE FILE") == 0, "author text-transform: uppercase on button");
    CHECK(strcmp(n4->children[1]->display_text, "budget-2026.pdf") == 0, "selected filename shown in text child");
    CHECK(n4->children[1]->y > b4->y + 3.0f, "filename text baseline-aligned with padded ::file-selector-button");

    const LpLayoutNode *n5 = find_node(&doc, 5);
    assert(n5 && n5->child_count == 2);
    CHECK(n5->children[0]->style.background_color == 0xFFDDD6FEu, ":hover::file-selector-button matches hovered file input");

    const LpLayoutNode *n6 = find_node(&doc, 6);
    assert(n6 && n6->child_count == 2);
    CHECK(fabsf(n6->children[0]->style.margin_left.px - 12.0f) < 0.01f, "RTL ::file-selector-button margin-inline-end maps to margin-left");
    CHECK(n6->children[0]->x > n6->children[1]->x + n6->children[1]->width, "RTL file input places ::file-selector-button to the right of filename");

    const LpLayoutNode *n7 = find_node(&doc, 7);
    assert(n7);
    CHECK(n7->child_count == 1 && n7->children[0]->kind == LP_LN_TEXT &&
          strcmp(n7->children[0]->display_text, "hidden-btn.txt") == 0,
          "display: none on ::file-selector-button suppresses button child");

    const LpLayoutNode *n8 = find_node(&doc, 8);
    assert(n8 && n8->child_count == 2);
    CHECK(n8->children[0]->style.background_color == 0xFFEFEFEFu, "single-colon :file-selector-button rejected");

    const LpLayoutNode *n9 = find_node(&doc, 9);
    const LpLayoutNode *n10 = find_node(&doc, 10);
    (void)n9; (void)n10;

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);

    /* Binary .lpcss round-trip + compiled @supports checks */
    if (lpcss_path && *lpcss_path) {
        size_t blen = 0;
        uint8_t *bytes = read_file_all(lpcss_path, &blen);
        LpCssStylesheet bin;
        memset(&bin, 0, sizeof(bin));
        char perr[192] = {0};
        bool ok = lpcss_parse(bytes, blen, &bin, perr, sizeof(perr));
        CHECK(ok, "binary .lpcss with ::file-selector-button parses cleanly");
        if (ok) {
            CHECK(bin.has_file_selector_button_rules, "binary .lpcss sets has_file_selector_button_rules");
            CHECK(bin.has_placeholder_rules, "binary .lpcss sets has_placeholder_rules");
            LpViewMirror b2;
            lp_mirror_init(&b2);
            lc_add(&b2, LC_CONTAINER, 1, -1, "", "");
            lc_add_input_ex(&b2, 2, 1, "bin-file", "clip.png", NULL, file_kv, false);
            lc_add(&b2, LC_CONTAINER, 3, 1, "", "sup-lb-ok");
            lc_add(&b2, LC_CONTAINER, 4, 1, "", "sup-lb-combo");
            lc_add(&b2, LC_CONTAINER, 5, 1, "", "sup-lb-bad");
            lc_add(&b2, LC_CONTAINER, 6, 1, "", "sup-sel-opaque");
            LpStyledDocument bdoc;
            lp_styled_doc_init(&bdoc);
            LpInteractionState bi = { .hover_id = -1, .active_id = -1, .focus_id = -1 };
            CHECK(lp_styled_doc_build_checked(&bdoc, &b2, &bin, tm, vp, &bi,
                                              NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
                  "binary .lpcss layout succeeds");
            const LpLayoutNode *bn = find_node(&bdoc, 2);
            CHECK(bn && bn->child_count == 2 && bn->children[0]->style.background_color == 0xFFEDE9FEu,
                  "binary .lpcss cascades ::file-selector-button background-color");
            CHECK(fabsf(find_node(&bdoc, 3)->style.opacity - 0.5f) < 0.01f, "@supports (line-break: anywhere) TRUE");
            CHECK(fabsf(find_node(&bdoc, 4)->style.opacity - 0.5f) < 0.01f, "@supports (line-break: loose) and (not (line-break: bogus)) TRUE");
            CHECK(fabsf(find_node(&bdoc, 5)->style.opacity - 1.0f) < 0.01f, "@supports (line-break: bogus) FALSE");
            CHECK(fabsf(find_node(&bdoc, 6)->style.opacity - 1.0f) < 0.01f, "@supports selector(...) remains Kleene-unknown withheld");
            lp_styled_doc_free(&bdoc);
            lp_mirror_free(&b2);
            lpcss_stylesheet_free(&bin);
        }
        free(bytes);
    }
}

static void test_line_break(LpTextMeasurer *tm) {
    char buf[256];
    const char *ascii = "abcdef";
    size_t n_auto = lp_text_prepare_line_break(ascii, strlen(ascii), LP_LINE_BREAK_AUTO, buf, sizeof(buf));
    CHECK(n_auto == 6 && strcmp(buf, "abcdef") == 0, "lp_text_prepare_line_break(auto) is identity");

    size_t n_any = lp_text_prepare_line_break(ascii, strlen(ascii), LP_LINE_BREAK_ANYWHERE, buf, sizeof(buf));
    CHECK(n_any == 21, "lp_text_prepare_line_break(anywhere) inserts 5 ZWSPs in 6-char ASCII");

    const char *comb = "e\xCC\x81x";
    size_t n_comb = lp_text_prepare_line_break(comb, strlen(comb), LP_LINE_BREAK_ANYWHERE, buf, sizeof(buf));
    CHECK(n_comb == strlen(comb) + 3, "anywhere keeps combining accent attached to base char");

    const char *jp = "\xE3\x81\x8B\xE3\x81\xA3\xE3\x81\x9F\xE3\x83\xBC\xE3\x83\xBB\xE3\x81\x82";
    size_t n_loose = lp_text_prepare_line_break(jp, strlen(jp), LP_LINE_BREAK_LOOSE, buf, sizeof(buf));
    CHECK(n_loose > strlen(jp) && strstr(buf, "\xE2\x80\x8B\xE3\x81\xA3") != NULL &&
          strstr(buf, "\xE2\x80\x8B\xE3\x83\xBC") != NULL &&
          strstr(buf, "\xE2\x80\x8B\xE3\x83\xBB") != NULL,
          "loose inserts ZWSP before small kana, prolonged sound, and centered punct");

    /* Per CSS Text 3 §5.3: normal allows break before small kana/prolonged sound (ZWSP)
     * while prohibiting break before centered punct (WJ). */
    size_t n_norm = lp_text_prepare_line_break(jp, strlen(jp), LP_LINE_BREAK_NORMAL, buf, sizeof(buf));
    CHECK(n_norm > strlen(jp) && strstr(buf, "\xE2\x80\x8B\xE3\x81\xA3") != NULL &&
          strstr(buf, "\xE2\x81\xA0\xE3\x83\xBB") != NULL,
          "normal allows small kana (ZWSP) while prohibiting centered punct (WJ)");

    /* Per CSS Text 3 §5.3: strict prohibits breaks before ALL of small kana, prolonged sound, and centered punct (WJ). */
    size_t n_strict = lp_text_prepare_line_break(jp, strlen(jp), LP_LINE_BREAK_STRICT, buf, sizeof(buf));
    CHECK(n_strict > strlen(jp) && strstr(buf, "\xE2\x81\xA0\xE3\x81\xA3") != NULL &&
          strstr(buf, "\xE2\x81\xA0\xE3\x83\xBC") != NULL &&
          strstr(buf, "\xE2\x81\xA0\xE3\x83\xBB") != NULL,
          "strict inserts WJ before small kana, prolonged sound, AND centered punct");

    const char *css =
        "body { margin: 0; font-family: sans-serif; font-size: 16px; }\n"
        ".lb-auto { width: 80px; line-break: auto; }\n"
        ".lb-loose { width: 85px; line-break: loose; }\n"
        ".lb-normal { width: 80px; line-break: normal; }\n"
        ".lb-strict { width: 85px; line-break: strict; }\n"
        ".lb-any { width: 80px; line-break: AnYwHeRe; }\n"
        ".lb-inv { line-break: strict; line-break: bogus-mode; }\n"
        ".lb-parent { line-break: loose; }\n"
        ".lb-reset { line-break: initial; }\n";

    LpCssStylesheet sheet;
    parse_css_into(css, &sheet);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "");
    lc_add(&m, LC_CONTAINER, 2, 1, "", "lb-auto");
    lc_add(&m, LC_TEXT, 3, 2, "supercalifragilisticexpialidocious", "");
    lc_add(&m, LC_CONTAINER, 4, 1, "", "lb-any");
    lc_add(&m, LC_TEXT, 5, 4, "supercalifragilisticexpialidocious", "");
    lc_add(&m, LC_CONTAINER, 6, 1, "", "lb-loose");
    lc_add(&m, LC_CONTAINER, 7, 1, "", "lb-normal");
    lc_add(&m, LC_CONTAINER, 8, 1, "", "lb-strict");
    lc_add(&m, LC_CONTAINER, 9, 1, "", "lb-inv");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "lb-parent");
    lc_add(&m, LC_CONTAINER, 11, 10, "", "");
    lc_add(&m, LC_CONTAINER, 12, 10, "", "lb-reset");
    /* "Hi AAAA·BB": under loose, breaks cleanly before · (2 lines: "Hi AAAA" + "·BB");
     * under strict, "AAAA·BB" stays glued so breaks at space (2 lines: "Hi" + "AAAA·BB")
     * — or with "Hi AAAA·BBBB": loose fits "Hi AAAA" + "·BBBB" (2 lines), strict needs 3 or wider! */
    lc_add(&m, LC_TEXT, 13, 6, "Hi AA\xC2\xB7""BB CC\xC2\xB7""DD", "");
    lc_add(&m, LC_TEXT, 14, 8, "Hi AA\xC2\xB7""BB CC\xC2\xB7""DD", "");

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { .hover_id = -1, .active_id = -1, .focus_id = -1 };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep = {0};
    LpNativeError nerr = {0};
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
          "line-break layout build succeeds");

    const LpLayoutNode *n2 = find_node(&doc, 2);
    const LpLayoutNode *n3 = find_node(&doc, 3);
    const LpLayoutNode *n4 = find_node(&doc, 4);
    const LpLayoutNode *n5 = find_node(&doc, 5);
    const LpLayoutNode *n6 = find_node(&doc, 6);
    const LpLayoutNode *n7 = find_node(&doc, 7);
    const LpLayoutNode *n8 = find_node(&doc, 8);
    const LpLayoutNode *n9 = find_node(&doc, 9);
    const LpLayoutNode *n11 = find_node(&doc, 11);
    const LpLayoutNode *n12 = find_node(&doc, 12);
    const LpLayoutNode *n13 = find_node(&doc, 13);
    const LpLayoutNode *n14 = find_node(&doc, 14);
    assert(n2 && n3 && n4 && n5 && n6 && n7 && n8 && n9 && n11 && n12 && n13 && n14);

    CHECK(n2->style.line_break == LP_LINE_BREAK_AUTO && !n2->style.break_anywhere, "line-break: auto parsed");
    CHECK(n6->style.line_break == LP_LINE_BREAK_LOOSE, "line-break: loose parsed");
    CHECK(n7->style.line_break == LP_LINE_BREAK_NORMAL, "line-break: normal parsed");
    CHECK(n8->style.line_break == LP_LINE_BREAK_STRICT, "line-break: strict parsed");
    CHECK(n4->style.line_break == LP_LINE_BREAK_ANYWHERE && n4->style.break_anywhere,
          "line-break: anywhere (case-insensitive) sets break_anywhere");
    CHECK(n5->style.line_break == LP_LINE_BREAK_ANYWHERE && n5->style.break_anywhere,
          "line-break: anywhere inherits to text child");
    CHECK(n5->height >= n3->height, "line-break: anywhere wraps long token cleanly");
    CHECK(n9->style.line_break == LP_LINE_BREAK_STRICT, "invalid line-break falls back to prior valid declaration");
    CHECK(n11->style.line_break == LP_LINE_BREAK_LOOSE, "line-break inherits to descendant");
    CHECK(n12->style.line_break == LP_LINE_BREAK_AUTO, "line-break: initial resets to auto");
    CHECK(n13->height <= n14->height, "line-break: loose packs tighter than or equal to strict at centered punct");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
}

static void test_live_tailwind_v4(LpTextMeasurer *tm, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) return;
    size_t len = 0;
    uint8_t *buf = read_file_all(tw_lpcss_path, &len);

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char perr[192] = {0};
    CHECK(lpcss_parse(buf, len, &sheet, perr, sizeof(perr)), "live TW4.3.5 .lpcss parses cleanly");
    CHECK(sheet.has_file_selector_button_rules, "TW4.3.5 sheet registers ::file-selector-button rules");
    CHECK(sheet.has_placeholder_rules, "TW4.3.5 sheet registers ::placeholder rules");

    const char *file_kv[] = { "type", "file", NULL };
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "");
    lc_add_input_ex(&m, 2, 1,
            "placeholder:italic placeholder:text-rose-500 placeholder:opacity-75 placeholder:bg-amber-100",
            "", "Search Tailwind", NULL, false);
    lc_add_input_ex(&m, 3, 1,
            "file:mr-4 file:rounded-full file:border-0 file:bg-violet-50 file:px-4 file:py-2 file:text-sm file:font-semibold file:text-violet-700 hover:file:bg-violet-100",
            "", NULL, file_kv, false);
    lc_add(&m, LC_CONTAINER, 4, 1, "", "[line-break:anywhere]");
    lc_add(&m, LC_CONTAINER, 5, 1, "", "[line-break:strict]");
    lc_add(&m, LC_CONTAINER, 6, 1, "", "[line-break:loose]");

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { .hover_id = -1, .active_id = -1, .focus_id = -1 };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep = {0};
    LpNativeError nerr = {0};
    CHECK(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                      NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
          "live TW4.3.5 layout build succeeds");

    const LpLayoutNode *n2 = find_node(&doc, 2);
    assert(n2 && n2->placeholder_style);
    CHECK(n2->placeholder_style->italic, "TW4 placeholder:italic");
    CHECK(fabsf(n2->placeholder_style->opacity - 0.75f) < 0.02f, "TW4 placeholder:opacity-75");
    CHECK(((lp_layout_placeholder_bg_color(n2) >> 24) & 255u) > 0u, "TW4 placeholder:bg-amber-100 non-transparent");

    const LpLayoutNode *n3 = find_node(&doc, 3);
    assert(n3 && n3->child_count == 2);
    const LpLayoutNode *b3 = n3->children[0];
    CHECK(fabsf(b3->style.margin_right.px - 16.0f) < 0.5f, "TW4 file:mr-4 == 16px");
    CHECK(b3->style.radii[0].px > 1000.0f, "TW4 file:rounded-full");
    CHECK(b3->style.border_top == 0.0f, "TW4 file:border-0");
    CHECK(fabsf(b3->pad_left - 16.0f) < 0.5f && fabsf(b3->pad_top - 8.0f) < 0.5f, "TW4 file:px-4 file:py-2");
    CHECK(b3->style.font_weight == 600, "TW4 file:font-semibold");
    CHECK(((b3->style.background_color >> 24) & 255u) == 255u, "TW4 file:bg-violet-50 opaque");

    const LpLayoutNode *n4 = find_node(&doc, 4);
    const LpLayoutNode *n5 = find_node(&doc, 5);
    const LpLayoutNode *n6 = find_node(&doc, 6);
    CHECK(n4 && n4->style.line_break == LP_LINE_BREAK_ANYWHERE && n4->style.break_anywhere, "TW4 [line-break:anywhere]");
    CHECK(n5 && n5->style.line_break == LP_LINE_BREAK_STRICT, "TW4 [line-break:strict]");
    CHECK(n6 && n6->style.line_break == LP_LINE_BREAK_LOOSE, "TW4 [line-break:loose]");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    free(buf);
}

int main(int argc, char **argv) {
    const char *lpcss_path = (argc > 1 && argv[1][0]) ? argv[1] : NULL;
    const char *tw_lpcss_path = (argc > 2 && argv[2][0]) ? argv[2] : NULL;

    LpTextMeasurer *tm = make_measurer();
    assert(tm != NULL);

    test_placeholder_full_spec(tm);
    test_file_selector_button(tm, lpcss_path);
    test_line_break(tm);
    test_live_tailwind_v4(tm, tw_lpcss_path);

    destroy_measurer(tm);
    printf("M9a form-pseudo & line-break tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
