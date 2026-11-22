/*
 * M8f CSS Pseudo-Elements Level 4 Unit + Tailwind v4.3.5 Verification Suite
 * Covers: ::first-letter (typographic unit, punctuation, combining marks, inline,
 *         box-styled, floated drop-cap, ::before interaction, block-container gate),
 *         ::first-line (allowed properties, disallowed filter, wrapped split,
 *         ::first-line -> ::first-letter inheritance both inline and floated),
 *         ::backdrop (top-layer gating, viewport CB bypass of contain/will-change,
 *         margin:auto dialog centering, z-rank top-layer ordering, var() inheritance,
 *         display:none suppression, Tailwind v4 Preflight no-op suppression).
 */
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../lp_pseudo4_native.h"
#include "../text_pango_native.h"
#include "layout_canonical_fixture.h"

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); abort(); }
    assert(fseek(f, 0, SEEK_END) == 0);
    long n = ftell(f);
    assert(n > 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    assert(buf);
    assert(fread(buf, 1, (size_t)n, f) == (size_t)n);
    fclose(f);
    *out_len = (size_t)n;
    return buf;
}

static LpTextMeasurer *make_measurer(const char *fonts_dir) {
    LpTextMeasurer *tm = NULL;
    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, fonts_dir ? 1u : 0u };
    assert(lp_measurer_create(2.0f, 1.0f, fonts_dir ? &fcfg : NULL, &tm, NULL) == LP_PANGO_READY);
    assert(tm);
    return tm;
}

static void lc_add_kv(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent,
                      const char *value, const char *classes, const char *const *kv) {
    lc_install(m, id, lc_content(kind, value), classes, value, kv, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p);
        LpReplyOp op = {
            .kind = LP_OP_PLACE, .id = id, .has_parent = true,
            .parent = (uint32_t)parent, .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static LpLayoutNode *find_node(LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static LpLayoutNode *find_first_letter_child(LpLayoutNode *parent) {
    if (!parent) return NULL;
    for (size_t i = 0; i < parent->child_count; i++) {
        LpLayoutNode *c = parent->children[i];
        if (c->is_first_letter) return c;
        LpLayoutNode *sub = find_first_letter_child(c);
        if (sub) return sub;
    }
    return NULL;
}

static const char *first_letter_text(LpLayoutNode *fl) {
    if (!fl) return NULL;
    if (fl->kind == LP_LN_TEXT) return fl->display_text ? fl->display_text : fl->text;
    for (size_t i = 0; i < fl->child_count; i++) {
        if (fl->children[i]->kind == LP_LN_TEXT) {
            return fl->children[i]->display_text ? fl->children[i]->display_text : fl->children[i]->text;
        }
    }
    return NULL;
}

static void test_pure_first_letter_unit(void) {
    size_t s0 = 0, s1 = 0;

    /* Basic ASCII */
    assert(lp_pseudo4_find_first_letter("Hello", 5, false, &s0, &s1));
    assert(s0 == 0 && s1 == 1);

    /* Leading double quote */
    const char *q1 = "\"Hello\" world";
    assert(lp_pseudo4_find_first_letter(q1, strlen(q1), false, &s0, &s1));
    assert(s0 == 0 && s1 == 2); /* "\"H" */

    /* Nested leading punctuation */
    const char *q2 = "(\"Alpha\") beta";
    assert(lp_pseudo4_find_first_letter(q2, strlen(q2), false, &s0, &s1));
    assert(s0 == 0 && s1 == 3); /* "(\"A" */

    /* Leading punctuation + space before first base letter (matches Blink/Chrome 159) */
    const char *q3 = "--- hello";
    assert(lp_pseudo4_find_first_letter(q3, strlen(q3), false, &s0, &s1));
    assert(s0 == 0 && s1 == 5); /* "--- h" */

    /* Trailing punctuation adjacent to single base letter */
    const char *q4 = "\"A\" rest";
    assert(lp_pseudo4_find_first_letter(q4, strlen(q4), false, &s0, &s1));
    assert(s0 == 0 && s1 == 3); /* "\"A\"" */

    /* Combining mark grapheme cluster: e + U+0301 */
    const char *q5 = "e\xcc\x81" "cole";
    assert(lp_pseudo4_find_first_letter(q5, strlen(q5), false, &s0, &s1));
    assert(s0 == 0 && s1 == 3);

    /* UTF-8 curly open quote U+201C + H */
    const char *q6 = "\xe2\x80\x9cHello";
    assert(lp_pseudo4_find_first_letter(q6, strlen(q6), false, &s0, &s1));
    assert(s0 == 0 && s1 == 4);

    /* Leading symbol '>' (Sm, not P* punctuation): only first '>' is styled */
    const char *q7 = ">> Before";
    assert(lp_pseudo4_find_first_letter(q7, strlen(q7), false, &s0, &s1));
    assert(s0 == 0 && s1 == 1);

    /* Leading whitespace skipped */
    const char *q8 = "   Hello";
    assert(lp_pseudo4_find_first_letter(q8, strlen(q8), false, &s0, &s1));
    assert(s0 == 3 && s1 == 4);

    /* All-punctuation / whitespace / empty: false */
    assert(!lp_pseudo4_find_first_letter("...", 3, false, &s0, &s1));
    assert(!lp_pseudo4_find_first_letter("   ", 3, false, &s0, &s1));
    assert(!lp_pseudo4_find_first_letter("", 0, false, &s0, &s1));

    printf("  [PASS] pure UTF-8 ::first-letter unit extraction (12 cases)\n");
}

static size_t diag_count = 0;
static void count_diag(const LpCssDiagnostic *d, void *ctx) {
    (void)ctx;
    if (d && d->code != LP_CSS_DIAG_RETAINED) {
        fprintf(stderr, "unexpected diagnostic code=%d prop=%s val=%s\n",
                (int)d->code, d->property ? d->property : "", d->value ? d->value : "");
        diag_count++;
    }
}

static void test_m8f_spec_semantics(const char *lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);
    assert(sheet.has_first_letter_rules);
    assert(sheet.has_first_line_rules);
    assert(sheet.has_backdrop_rules);

    LpTextMeasurer *tm = make_measurer(fonts_dir);
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");

    /* 1. Inline ::first-letter with leading quote */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "fl-inline");
    lc_add(&mirror, LC_TEXT, 11, 10, "\"Hello\" world", NULL);

    /* 2. All-punctuation negative case */
    lc_add(&mirror, LC_CONTAINER, 12, 1, NULL, "fl-inline");
    lc_add(&mirror, LC_TEXT, 13, 12, "...", NULL);

    /* 3. Floated drop-cap wrapping multi-line paragraph underneath */
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "fl-float");
    lc_add(&mirror, LC_TEXT, 21, 20,
           "Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua",
           NULL);

    /* 4. Box-styled inline ::first-letter */
    lc_add(&mirror, LC_CONTAINER, 30, 1, NULL, "fl-box");
    lc_add(&mirror, LC_TEXT, 31, 30, "Alpha beta gamma", NULL);

    /* 5. ::first-line multi-line wrap + disallowed properties ignored */
    lc_add(&mirror, LC_CONTAINER, 40, 1, NULL, "fln-only");
    lc_add(&mirror, LC_TEXT, 41, 40,
           "The quick brown fox jumps over the lazy dog across multiple wrapped lines",
           NULL);

    /* 6. Combined ::first-line + inline ::first-letter inheritance */
    lc_add(&mirror, LC_CONTAINER, 50, 1, NULL, "fl-combo-inline");
    lc_add(&mirror, LC_TEXT, 51, 50,
           "hello world from lakeport native layout engine with multiple lines",
           NULL);

    /* 7. Combined ::first-line + floated ::first-letter inheritance */
    lc_add(&mirror, LC_CONTAINER, 60, 1, NULL, "fl-combo-float");
    lc_add(&mirror, LC_TEXT, 61, 60,
           "drop cap inherits first line styling while wrapping smoothly beside and underneath the floated box",
           NULL);

    /* 8. display: flex ignores both ::first-line and ::first-letter */
    lc_add(&mirror, LC_CONTAINER, 70, 1, NULL, "fl-flex");
    lc_add(&mirror, LC_TEXT, 71, 70, "Flex ignores both", NULL);

    /* 9. ::before symbol + ::first-letter */
    lc_add(&mirror, LC_CONTAINER, 80, 1, NULL, "fl-before");
    lc_add(&mirror, LC_TEXT, 81, 80, "Body text", NULL);

    /* 10. Normal fixed element with high z-index (must paint BELOW top-layer backdrop & dialog) */
    lc_add(&mirror, LC_CONTAINER, 90, 1, NULL, "high-fixed");

    /* 11. Non-top-layer div matching .dlg::backdrop (MUST NOT materialize backdrop!) */
    lc_add(&mirror, LC_CONTAINER, 95, 1, NULL, "dlg-not-top");

    /* 12. Top-layer dialog nested inside a contain: layout + will-change: transform ancestor! */
    lc_add(&mirror, LC_CONTAINER, 100, 1, NULL, "contain-trap");
    const char *kv_top[] = { "top-layer", "true", NULL };
    lc_add_kv(&mirror, LC_CONTAINER, 101, 100, NULL, "dlg-modal", kv_top);
    lc_add(&mirror, LC_TEXT, 102, 101, "Modal content", NULL);

    /* 13. Top-layer element with ::backdrop { display: none } */
    const char *kv_aria[] = { "aria-modal", "true", NULL };
    lc_add_kv(&mirror, LC_CONTAINER, 105, 1, NULL, "dlg-nobd", kv_aria);

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);

    /* Verify 1: inline ::first-letter */
    LpLayoutNode *n10 = find_node(&doc, 10);
    LpLayoutNode *fl10 = find_first_letter_child(n10);
    assert(fl10 != NULL && fl10->is_first_letter);
    assert(strcmp(first_letter_text(fl10), "\"H") == 0);
    assert(fabsf(fl10->style.font_size - 32.0f) < 0.01f);
    assert(fl10->style.color == 0xFFDC2626u);
    LpLayoutNode *t11 = find_node(&doc, 11);
    assert(t11 && t11->text && strcmp(t11->text, "ello\" world") == 0);

    /* Verify 2: all-punctuation negative */
    LpLayoutNode *n12 = find_node(&doc, 12);
    assert(find_first_letter_child(n12) == NULL);

    /* Verify 3: floated drop-cap wraps beside then underneath */
    LpLayoutNode *n20 = find_node(&doc, 20);
    LpLayoutNode *fl20 = find_first_letter_child(n20);
    assert(fl20 != NULL && fl20->kind == LP_LN_BOX);
    assert(fl20->style.display == LP_DISP_BLOCK);
    assert(fl20->style.css_float == LP_FLOAT_LEFT);
    assert(strcmp(first_letter_text(fl20), "L") == 0);
    assert(fl20->height >= 44.0f && fl20->width > 10.0f);
    assert(n20->pseudo4_lines_split);
    /* Check that early line segments are shifted right of the float (x > fl20->width),
     * and the final remainder segment below the float wraps back to x == 0! */
    bool saw_beside = false, saw_underneath = false;
    for (size_t i = 0; i < n20->child_count; i++) {
        LpLayoutNode *c = n20->children[i];
        if (c->kind == LP_LN_TEXT && c->style.display != LP_DISP_NONE && !c->is_first_letter) {
            if (c->x > fl20->width + 5.0f && c->y < fl20->height) saw_beside = true;
            if (c->x < 1.0f && c->y >= fl20->height - 1.0f) saw_underneath = true;
        }
    }
    assert(saw_beside && saw_underneath);

    /* Verify 4: box-styled inline ::first-letter */
    LpLayoutNode *n30 = find_node(&doc, 30);
    LpLayoutNode *fl30 = find_first_letter_child(n30);
    assert(fl30 != NULL && fl30->kind == LP_LN_BOX);
    assert(fl30->style.display == LP_DISP_INLINE_BLOCK);
    assert(fl30->style.background_color == 0xFFFEF08Au);
    assert(fabsf(fl30->style.border_top - 2.0f) < 0.01f);
    assert(strcmp(first_letter_text(fl30), "A") == 0);

    /* Verify 5: ::first-line split & disallowed properties ignored */
    LpLayoutNode *n40 = find_node(&doc, 40);
    assert(n40->first_line_style != NULL);
    assert(n40->first_line_style->color == 0xFF1D4ED8u);
    assert(n40->first_line_style->text_transform == LP_TT_UPPERCASE);
    assert(n40->first_line_style->background_color == 0xFFDBEAFEu);
    /* margin/padding/border must be ignored on ::first-line per §2.1.1 */
    assert(n40->first_line_style->margin_left.px == 0.0f);
    assert(n40->first_line_style->padding_left.px == 0.0f);
    assert(n40->first_line_style->border_left == 0.0f);
    assert(n40->pseudo4_lines_split);
    /* First visible segment should be uppercase & blue; second segment should be normal color */
    LpLayoutNode *seg_l1 = NULL, *seg_l2 = NULL;
    for (size_t i = 0; i < n40->child_count; i++) {
        LpLayoutNode *c = n40->children[i];
        if (c->kind == LP_LN_TEXT && c->style.display != LP_DISP_NONE) {
            if (!seg_l1) seg_l1 = c;
            else if (!seg_l2) { seg_l2 = c; break; }
        }
    }
    assert(seg_l1 && seg_l2);
    assert(seg_l1->style.color == 0xFF1D4ED8u);
    assert(seg_l1->display_text && strncmp(seg_l1->display_text, "THE ", 4) == 0);
    assert(seg_l2->style.color == 0xFF0F172Au);
    assert(seg_l2->y > seg_l1->y + 10.0f);

    /* Verify 6: ::first-line -> inline ::first-letter inheritance */
    LpLayoutNode *n50 = find_node(&doc, 50);
    LpLayoutNode *fl50 = find_first_letter_child(n50);
    assert(fl50 != NULL);
    /* Inherited uppercase + purple color from ::first-line, overridden font-size 36px from ::first-letter */
    assert(strcmp(first_letter_text(fl50), "H") == 0);
    assert(fl50->style.color == 0xFF7C3AEDu);
    assert(fabsf(fl50->style.font_size - 36.0f) < 0.01f);

    /* Verify 7: ::first-line -> floated ::first-letter inheritance */
    LpLayoutNode *n60 = find_node(&doc, 60);
    LpLayoutNode *fl60 = find_first_letter_child(n60);
    assert(fl60 != NULL && fl60->style.css_float == LP_FLOAT_LEFT);
    assert(strcmp(first_letter_text(fl60), "D") == 0);
    assert(fl60->style.color == 0xFF059669u); /* inherited from ::first-line! */

    /* Verify 8: display: flex ignores both */
    LpLayoutNode *n70 = find_node(&doc, 70);
    assert(n70->first_line_style == NULL);
    assert(find_first_letter_child(n70) == NULL);

    /* Verify 9: ::before symbol + ::first-letter */
    LpLayoutNode *n80 = find_node(&doc, 80);
    LpLayoutNode *fl80 = find_first_letter_child(n80);
    assert(fl80 != NULL);
    assert(strcmp(first_letter_text(fl80), ">") == 0);

    /* Verify 10–13: ::backdrop & top layer */
    LpLayoutNode *n90 = find_node(&doc, 90);
    LpLayoutNode *n95 = find_node(&doc, 95);
    LpLayoutNode *n101 = find_node(&doc, 101);
    LpLayoutNode *n105 = find_node(&doc, 105);
    assert(!n95->is_top_layer);
    assert(n101->is_top_layer && n101->in_fixed_layer);
    assert(n105->is_top_layer && n105->in_fixed_layer);

    /* Centered modal inside 640x480 viewport despite contain: layout + will-change: transform ancestor! */
    assert(fabsf(n101->width - 240.0f) < 0.5f);
    assert(fabsf(n101->height - 120.0f) < 0.5f);
    assert(fabsf(n101->abs_x - 200.0f) < 0.5f);
    assert(fabsf(n101->abs_y - 180.0f) < 0.5f);

    /* Exactly ONE backdrop node materialized (n101's; NOT n95's non-top-layer, NOT n105's display:none) */
    int bd_count = 0;
    LpLayoutNode *bd101 = NULL;
    for (size_t i = 0; i < doc.node_count; i++) {
        if (doc.all_nodes[i]->is_backdrop) {
            bd_count++;
            bd101 = doc.all_nodes[i];
        }
    }
    assert(bd_count == 1 && bd101 != NULL);
    assert(bd101->dom_parent == n101);
    assert(bd101->in_fixed_layer);
    assert(fabsf(bd101->abs_x) < 0.5f && fabsf(bd101->abs_y) < 0.5f);
    assert(fabsf(bd101->width - 640.0f) < 0.5f && fabsf(bd101->height - 480.0f) < 0.5f);
    /* Inherited var(--bd-bg) from n101 */
    assert(bd101->style.background_color == 0x800F172Au);

    /* fixed_layer ordering: n90 (z-index: 9999 normal fixed) < bd101 (backdrop) < n101 (modal z-index: -1) */
    int idx_90 = -1, idx_bd = -1, idx_101 = -1;
    for (size_t i = 0; i < doc.fixed_count; i++) {
        if (doc.fixed_layer[i] == n90) idx_90 = (int)i;
        if (doc.fixed_layer[i] == bd101) idx_bd = (int)i;
        if (doc.fixed_layer[i] == n101) idx_101 = (int)i;
    }
    assert(idx_90 >= 0 && idx_bd > idx_90 && idx_101 > idx_bd);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);

    printf("  [PASS] M8f CSS Pseudo-Elements 4 layout/cascade/top-layer invariants\n");
}

static void test_m8f_tailwind_v4(const char *tw_lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    diag_count = 0;
    lpcss_audit_declarations(&sheet, count_diag, NULL);
    assert(diag_count == 0);

    LpTextMeasurer *tm = make_measurer(fonts_dir);
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "w-[320px]");

    /* TW4 drop-cap + first-line */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL,
           "first-line:uppercase first-line:tracking-widest first-letter:text-5xl first-letter:font-bold first-letter:mr-3 first-letter:float-left");
    lc_add(&mirror, LC_TEXT, 11, 10,
           "lakeport runs real tailwind v4 utilities natively across desktop and mobile platforms",
           NULL);

    /* TW4 modal dialog with backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm */
    const char *kv_top[] = { "top-layer", "true", NULL };
    lc_add_kv(&mirror, LC_CONTAINER, 20, 1, NULL,
              "fixed inset-0 m-auto w-[220px] h-[100px] bg-white backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm",
              kv_top);
    lc_add(&mirror, LC_TEXT, 21, 20, "TW4 Modal", NULL);

    /* Unstyled top-layer element: Tailwind Preflight's universal ::backdrop rule MUST NOT emit a backdrop */
    lc_add_kv(&mirror, LC_CONTAINER, 30, 1, NULL, "fixed w-[40px] h-[20px]", kv_top);

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);

    LpLayoutNode *n10 = find_node(&doc, 10);
    assert(n10 && n10->first_line_style != NULL);
    assert(n10->first_line_style->text_transform == LP_TT_UPPERCASE);
    assert(n10->first_line_style->letter_spacing > 0.5f);
    LpLayoutNode *fl10 = find_first_letter_child(n10);
    assert(fl10 != NULL && fl10->style.css_float == LP_FLOAT_LEFT);
    assert(fl10->style.font_size >= 47.0f);
    assert(fl10->style.font_weight >= 700);
    assert(strcmp(first_letter_text(fl10), "L") == 0);

    LpLayoutNode *n20 = find_node(&doc, 20);
    LpLayoutNode *n30 = find_node(&doc, 30);
    int bd_for_20 = 0, bd_for_30 = 0;
    LpLayoutNode *bd20 = NULL;
    for (size_t i = 0; i < doc.node_count; i++) {
        if (doc.all_nodes[i]->is_backdrop) {
            if (doc.all_nodes[i]->dom_parent == n20) { bd_for_20++; bd20 = doc.all_nodes[i]; }
            if (doc.all_nodes[i]->dom_parent == n30) bd_for_30++;
        }
    }
    assert(bd_for_20 == 1 && bd20 != NULL);
    assert(bd_for_30 == 0); /* Preflight ::backdrop does NOT emit a spurious backdrop! */
    assert(((bd20->style.background_color >> 24) & 0xFFu) > 100);
    assert(bd20->style.backdrop_filter.count >= 1);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);

    printf("  [PASS] M8f real minified Tailwind CSS v4.3.5 (0 diagnostics, Preflight gated)\n");
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <m8f.lpcss> <tw4_m8f.lpcss> <fonts_dir>\n", argv[0]);
        return 2;
    }
    test_pure_first_letter_unit();
    test_m8f_spec_semantics(argv[1], argv[3]);
    test_m8f_tailwind_v4(argv[2], argv[3]);
    printf("ALL M8f UNIT + TAILWIND V4 TESTS PASSED!\n");
    return 0;
}
