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

static const LpLayoutNode *find_marker_child(const LpLayoutNode *li) {
    if (!li) return NULL;
    for (size_t i = 0; i < li->child_count; i++) {
        if (li->children[i]->is_list_marker) return li->children[i];
    }
    return NULL;
}

static void run_pure_helper_tests(void) {
    char buf[128];

    assert(lp_list_style_is_symbol(LP_LIST_STYLE_DISC));
    assert(lp_list_style_is_symbol(LP_LIST_STYLE_CIRCLE));
    assert(lp_list_style_is_symbol(LP_LIST_STYLE_SQUARE));
    assert(!lp_list_style_is_symbol(LP_LIST_STYLE_DECIMAL));
    assert(!lp_list_style_is_symbol(LP_LIST_STYLE_NONE));
    assert(!lp_list_style_is_symbol(LP_LIST_STYLE_STRING));

    /* decimal */
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL, NULL, 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "1.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL, NULL, 42, true, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "42. ") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL, NULL, -3, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "-3.") == 0);

    /* decimal-leading-zero */
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, NULL, 0, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "00.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, NULL, 7, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "07.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, NULL, 12, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "12.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, NULL, -5, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "-05.") == 0);

    /* lower-roman / upper-roman */
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ROMAN, NULL, 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "i.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ROMAN, NULL, 4, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "iv.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ROMAN, NULL, 9, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "ix.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ROMAN, NULL, 42, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "XLII.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ROMAN, NULL, 1999, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "MCMXCIX.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ROMAN, NULL, 3999, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "MMMCMXCIX.") == 0);
    /* out-of-range roman falls back to decimal */
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ROMAN, NULL, 0, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "0.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ROMAN, NULL, 4000, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "4000.") == 0);

    /* lower-alpha / upper-alpha (bijective base-26) */
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ALPHA, NULL, 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "a.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ALPHA, NULL, 26, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "z.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_LOWER_ALPHA, NULL, 27, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "aa.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ALPHA, NULL, 52, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "AZ.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ALPHA, NULL, 702, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "ZZ.") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_UPPER_ALPHA, NULL, 703, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "AAA.") == 0);

    /* disclosure + string + none */
    assert(lp_list_format_marker(LP_LIST_STYLE_DISCLOSURE_CLOSED, NULL, 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "\xE2\x96\xB8") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_DISCLOSURE_OPEN, NULL, 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "\xE2\x96\xBE") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_STRING, "-> ", 1, false, buf, sizeof(buf)) > 0);
    assert(strcmp(buf, "-> ") == 0);
    assert(lp_list_format_marker(LP_LIST_STYLE_NONE, NULL, 1, false, buf, sizeof(buf)) == 0);

    /* border-collapse conflict resolution (CSS 2.2 §17.6.2.1) */
    LpCollapsedBorderCand c_hidden = {0.0f, LP_BORDER_HIDDEN, 0xFF000000u, LP_TBL_BORDER_ORIGIN_TABLE, true};
    LpCollapsedBorderCand c_thick  = {6.0f, LP_BORDER_SOLID,  0xFFFF0000u, LP_TBL_BORDER_ORIGIN_CELL_FIRST, false};
    LpCollapsedBorderCand c_thin   = {2.0f, LP_BORDER_SOLID,  0xFF00FF00u, LP_TBL_BORDER_ORIGIN_CELL_FIRST, false};
    LpCollapsedBorderCand c_dashed = {6.0f, LP_BORDER_DASHED, 0xFF0000FFu, LP_TBL_BORDER_ORIGIN_CELL_FIRST, false};
    LpCollapsedBorderCand c_dotted = {6.0f, LP_BORDER_DOTTED, 0xFFFFFF00u, LP_TBL_BORDER_ORIGIN_CELL_FIRST, false};
    LpCollapsedBorderCand c_row    = {6.0f, LP_BORDER_SOLID,  0xFF112233u, LP_TBL_BORDER_ORIGIN_ROW, false};
    LpCollapsedBorderCand c_none   = {10.0f, LP_BORDER_NONE,  0xFF000000u, LP_TBL_BORDER_ORIGIN_CELL_FIRST, false};

    /* hidden beats everything */
    LpCollapsedBorderCand w = lp_table_resolve_border_conflict(c_thick, c_hidden);
    assert(w.hidden && w.width == 0.0f);
    w = lp_table_resolve_border_conflict(c_hidden, c_thick);
    assert(w.hidden && w.width == 0.0f);

    /* none loses to any visible border */
    w = lp_table_resolve_border_conflict(c_none, c_thin);
    assert(!w.hidden && w.style == LP_BORDER_SOLID && feq(w.width, 2.0f, 0.01f));

    /* wider wins over narrower */
    w = lp_table_resolve_border_conflict(c_thin, c_thick);
    assert(feq(w.width, 6.0f, 0.01f) && w.color == 0xFFFF0000u);

    /* equal width: solid > dashed > dotted */
    w = lp_table_resolve_border_conflict(c_dashed, c_thick);
    assert(w.style == LP_BORDER_SOLID);
    w = lp_table_resolve_border_conflict(c_dotted, c_dashed);
    assert(w.style == LP_BORDER_DASHED);

    /* equal width & style: cell > row */
    w = lp_table_resolve_border_conflict(c_row, c_thick);
    assert(w.origin == LP_TBL_BORDER_ORIGIN_CELL_FIRST && w.color == 0xFFFF0000u);

    /* priority rank monotonic */
    assert(lp_table_border_priority_rank(&c_thick) > lp_table_border_priority_rank(&c_dashed));
    assert(lp_table_border_priority_rank(&c_dashed) > lp_table_border_priority_rank(&c_dotted));
    assert(lp_table_border_priority_rank(&c_thick) > lp_table_border_priority_rank(&c_thin));

    /* half-border split (Chrome/Blink parity) */
    float b = 0, a = 0;
    lp_table_half_border_split(1.0f, &b, &a); assert(feq(b, 0.0f, 0.001f) && feq(a, 1.0f, 0.001f));
    lp_table_half_border_split(2.0f, &b, &a); assert(feq(b, 1.0f, 0.001f) && feq(a, 1.0f, 0.001f));
    lp_table_half_border_split(3.0f, &b, &a); assert(feq(b, 1.0f, 0.001f) && feq(a, 2.0f, 0.001f));
    lp_table_half_border_split(4.0f, &b, &a); assert(feq(b, 2.0f, 0.001f) && feq(a, 2.0f, 0.001f));
    lp_table_half_border_split(5.0f, &b, &a); assert(feq(b, 2.0f, 0.001f) && feq(a, 3.0f, 0.001f));

    printf("PASS pure helper tests (counters, conflict resolution, half-border split)\n");
}

static void run_unit_suite(LpNativeEngine *engine, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");

    /* 1. Cascade & shorthand nodes */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "ls-shorthand-1");
    lc_add(&mirror, LC_CONTAINER, 11, 1, NULL, "ls-shorthand-reset");
    lc_add(&mirror, LC_CONTAINER, 12, 1, NULL, "ls-string-inside");
    lc_add(&mirror, LC_CONTAINER, 13, 1, NULL, "ls-invalid");
    lc_add(&mirror, LC_CONTAINER, 14, 1, NULL, "tbl-props-parent");
    lc_add(&mirror, LC_CONTAINER, 15, 14, NULL, "tbl-props-child");
    lc_add(&mirror, LC_CONTAINER, 16, 14, NULL, "tbl-props-initial");
    lc_add(&mirror, LC_CONTAINER, 17, 1, NULL, "tbl-invalid");
    lc_add(&mirror, LC_CONTAINER, 18, 1, NULL, "supports-probe");
    lc_add(&mirror, LC_CONTAINER, 19, 1, NULL, "border-hidden-box");

    /* 2. List layout: outside ordered list (3 items) */
    lc_add(&mirror, LC_CONTAINER, 100, 1, NULL, "list-outside");
    lc_add(&mirror, LC_CONTAINER, 101, 100, NULL, "li-item");
    lc_add(&mirror, LC_TEXT,      102, 101, "Alpha", NULL);
    lc_add(&mirror, LC_CONTAINER, 103, 100, NULL, "li-item");
    lc_add(&mirror, LC_TEXT,      104, 103, "Beta", NULL);
    lc_add(&mirror, LC_CONTAINER, 105, 100, NULL, "li-item");
    lc_add(&mirror, LC_TEXT,      106, 105, "Gamma", NULL);

    /* 3. List layout: inside marker + list-style: none */
    lc_add(&mirror, LC_CONTAINER, 110, 1, NULL, "list-inside");
    lc_add(&mirror, LC_CONTAINER, 111, 110, NULL, "li-item");
    lc_add(&mirror, LC_TEXT,      112, 111, "Inside", NULL);
    lc_add(&mirror, LC_CONTAINER, 113, 1, NULL, "list-none");
    lc_add(&mirror, LC_CONTAINER, 114, 113, NULL, "li-item");
    lc_add(&mirror, LC_TEXT,      115, 114, "NoMarker", NULL);

    /* 4. Separate table with border-spacing: 10px 6px and empty-cells: hide */
    lc_add(&mirror, LC_CONTAINER, 200, 1, NULL, "tbl-sep");
    lc_add(&mirror, LC_CONTAINER, 201, 200, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 202, 201, NULL, "td td-1");
    lc_add(&mirror, LC_TEXT,      203, 202, "A", NULL);
    lc_add(&mirror, LC_CONTAINER, 204, 201, NULL, "td td-empty"); /* empty! */
    lc_add(&mirror, LC_CONTAINER, 205, 200, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 206, 205, NULL, "td td-2");
    lc_add(&mirror, LC_TEXT,      207, 206, "C", NULL);
    lc_add(&mirror, LC_CONTAINER, 208, 205, NULL, "td td-2");
    lc_add(&mirror, LC_TEXT,      209, 208, "D", NULL);

    /* 5. Collapsed table with conflict resolution + border-style: hidden */
    lc_add(&mirror, LC_CONTAINER, 300, 1, NULL, "tbl-col");
    lc_add(&mirror, LC_CONTAINER, 301, 300, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 302, 301, NULL, "td-col-a");
    lc_add(&mirror, LC_TEXT,      303, 302, "L", NULL);
    lc_add(&mirror, LC_CONTAINER, 304, 301, NULL, "td-col-b");
    lc_add(&mirror, LC_TEXT,      305, 304, "R", NULL);

    /* 6. table-layout: fixed vs auto */
    lc_add(&mirror, LC_CONTAINER, 400, 1, NULL, "tbl-fixed");
    lc_add(&mirror, LC_CONTAINER, 401, 400, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 402, 401, NULL, "td-f1");
    lc_add(&mirror, LC_TEXT,      403, 402, "X", NULL);
    lc_add(&mirror, LC_CONTAINER, 404, 401, NULL, "td-f2");
    lc_add(&mirror, LC_TEXT,      405, 404, "Y", NULL);
    lc_add(&mirror, LC_CONTAINER, 406, 400, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 407, 406, NULL, "td-f1");
    lc_add(&mirror, LC_TEXT,      408, 407, "VeryVeryLongUnbreakableContentToken", NULL);
    lc_add(&mirror, LC_CONTAINER, 409, 406, NULL, "td-f2");
    lc_add(&mirror, LC_TEXT,      410, 409, "Z", NULL);

    lc_add(&mirror, LC_CONTAINER, 420, 1, NULL, "tbl-auto");
    lc_add(&mirror, LC_CONTAINER, 421, 420, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 422, 421, NULL, "td-a");
    lc_add(&mirror, LC_TEXT,      423, 422, "VeryVeryLongUnbreakableContentToken", NULL);
    lc_add(&mirror, LC_CONTAINER, 424, 421, NULL, "td-a");
    lc_add(&mirror, LC_TEXT,      425, 424, "Z", NULL);

    /* 7. Caption top & bottom + thead/tbody/tfoot reordering */
    lc_add(&mirror, LC_CONTAINER, 500, 1, NULL, "tbl-cap-bot");
    lc_add(&mirror, LC_CONTAINER, 501, 500, NULL, "cap");
    lc_add(&mirror, LC_TEXT,      502, 501, "Bottom Caption", NULL);
    /* tfoot BEFORE thead in DOM! */
    lc_add(&mirror, LC_CONTAINER, 503, 500, NULL, "tfoot");
    lc_add(&mirror, LC_CONTAINER, 504, 503, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 505, 504, NULL, "td-h24");
    lc_add(&mirror, LC_TEXT,      506, 505, "Foot", NULL);
    lc_add(&mirror, LC_CONTAINER, 507, 500, NULL, "tbody");
    lc_add(&mirror, LC_CONTAINER, 508, 507, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 509, 508, NULL, "td-h24");
    lc_add(&mirror, LC_TEXT,      510, 509, "Body", NULL);
    lc_add(&mirror, LC_CONTAINER, 511, 500, NULL, "thead");
    lc_add(&mirror, LC_CONTAINER, 512, 511, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 513, 512, NULL, "td-h24");
    lc_add(&mirror, LC_TEXT,      514, 513, "Head", NULL);

    /* 8. Anonymous row fixup + cell vertical-align (top / middle / bottom) */
    lc_add(&mirror, LC_CONTAINER, 600, 1, NULL, "tbl-anon");
    lc_add(&mirror, LC_CONTAINER, 601, 600, NULL, "td-va-top");
    lc_add(&mirror, LC_CONTAINER, 602, 601, NULL, "va-chip");
    lc_add(&mirror, LC_CONTAINER, 603, 600, NULL, "td-va-mid");
    lc_add(&mirror, LC_CONTAINER, 604, 603, NULL, "va-chip");
    lc_add(&mirror, LC_CONTAINER, 605, 600, NULL, "td-va-bot");
    lc_add(&mirror, LC_CONTAINER, 606, 605, NULL, "va-chip");

    /* 9. inline-table alongside inline text */
    lc_add(&mirror, LC_CONTAINER, 700, 1, NULL, "inline-host");
    lc_add(&mirror, LC_TEXT,      701, 700, "Pre", NULL);
    lc_add(&mirror, LC_CONTAINER, 702, 700, NULL, "tbl-inline");
    lc_add(&mirror, LC_CONTAINER, 703, 702, NULL, "tr");
    lc_add(&mirror, LC_CONTAINER, 704, 703, NULL, "td-inl");
    lc_add(&mirror, LC_TEXT,      705, 704, "IT", NULL);

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 1600.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc && doc->root);

    /* 1. Verify cascade, shorthands, inheritance, CSS-wide, invalid, @supports */
    const LpLayoutNode *n10 = find_node(doc, 10);
    assert(n10->style.list_style_type == LP_LIST_STYLE_SQUARE);
    assert(n10->style.list_style_position == LP_LIST_POS_INSIDE);
    assert(n10->style.list_style_image_url == NULL);

    const LpLayoutNode *n11 = find_node(doc, 11);
    assert(n11->style.list_style_type == LP_LIST_STYLE_DECIMAL);
    assert(n11->style.list_style_position == LP_LIST_POS_OUTSIDE); /* reset by shorthand! */
    assert(n11->style.list_style_image_url == NULL);              /* reset by shorthand! */

    const LpLayoutNode *n12 = find_node(doc, 12);
    assert(n12->style.list_style_type == LP_LIST_STYLE_STRING);
    assert(n12->style.list_style_string && strcmp(n12->style.list_style_string, "* ") == 0);
    assert(n12->style.list_style_position == LP_LIST_POS_INSIDE);

    const LpLayoutNode *n13 = find_node(doc, 13);
    assert(n13->style.list_style_type == LP_LIST_STYLE_DISC); /* invalid rejected -> initial */
    assert(n13->style.list_style_position == LP_LIST_POS_OUTSIDE);

    const LpLayoutNode *n14 = find_node(doc, 14);
    assert(n14->style.border_collapse == LP_BORDER_COLLAPSE_COLLAPSE);
    assert(feq(n14->style.border_spacing_x, 8.0f, 0.01f));
    assert(feq(n14->style.border_spacing_y, 12.0f, 0.01f));
    assert(n14->style.table_layout == LP_TABLE_LAYOUT_FIXED);
    assert(n14->style.caption_side == LP_CAPTION_SIDE_BOTTOM);
    assert(n14->style.empty_cells == LP_EMPTY_CELLS_HIDE);

    /* Inheritance check: child inherits border-collapse, border-spacing, caption-side, empty-cells,
     * list-style-*; child does NOT inherit table-layout! */
    const LpLayoutNode *n15 = find_node(doc, 15);
    assert(n15->style.border_collapse == LP_BORDER_COLLAPSE_COLLAPSE);
    assert(feq(n15->style.border_spacing_x, 8.0f, 0.01f));
    assert(feq(n15->style.border_spacing_y, 12.0f, 0.01f));
    assert(n15->style.table_layout == LP_TABLE_LAYOUT_AUTO);
    assert(n15->style.caption_side == LP_CAPTION_SIDE_BOTTOM);
    assert(n15->style.empty_cells == LP_EMPTY_CELLS_HIDE);
    assert(n15->style.list_style_type == LP_LIST_STYLE_UPPER_ROMAN);
    assert(n15->style.list_style_position == LP_LIST_POS_INSIDE);

    /* Initial resets everything */
    const LpLayoutNode *n16 = find_node(doc, 16);
    assert(n16->style.border_collapse == LP_BORDER_COLLAPSE_SEPARATE);
    assert(feq(n16->style.border_spacing_x, 0.0f, 0.01f));
    assert(feq(n16->style.border_spacing_y, 0.0f, 0.01f));
    assert(n16->style.table_layout == LP_TABLE_LAYOUT_AUTO);
    assert(n16->style.caption_side == LP_CAPTION_SIDE_TOP);
    assert(n16->style.empty_cells == LP_EMPTY_CELLS_SHOW);
    assert(n16->style.list_style_type == LP_LIST_STYLE_DISC);

    /* Invalid table properties stay initial */
    const LpLayoutNode *n17 = find_node(doc, 17);
    assert(n17->style.border_collapse == LP_BORDER_COLLAPSE_SEPARATE);
    assert(feq(n17->style.border_spacing_x, 0.0f, 0.01f));
    assert(n17->style.table_layout == LP_TABLE_LAYOUT_AUTO);
    assert(n17->style.caption_side == LP_CAPTION_SIDE_TOP);
    assert(n17->style.empty_cells == LP_EMPTY_CELLS_SHOW);

    /* @supports */
    const LpLayoutNode *n18 = find_node(doc, 18);
    assert(feq(n18->style.opacity, 0.87f, 0.01f));

    /* border-style: hidden */
    const LpLayoutNode *n19 = find_node(doc, 19);
    assert(n19->style.border_top_style == LP_BORDER_HIDDEN);
    assert(n19->style.border_right_style == LP_BORDER_HIDDEN);

    /* 2. List outside markers */
    const LpLayoutNode *li1 = find_node(doc, 101);
    const LpLayoutNode *li2 = find_node(doc, 103);
    const LpLayoutNode *li3 = find_node(doc, 105);
    assert(li1->list_item_ordinal == 1 && li2->list_item_ordinal == 2 && li3->list_item_ordinal == 3);
    const LpLayoutNode *mk1 = find_marker_child(li1);
    const LpLayoutNode *mk2 = find_marker_child(li2);
    const LpLayoutNode *mk3 = find_marker_child(li3);
    assert(mk1 && mk2 && mk3);
    assert(mk1->list_marker_outside && mk1->x < 0.0f);
    assert(mk1->display_text && strcmp(mk1->display_text, "1.") == 0);
    assert(mk2->display_text && strcmp(mk2->display_text, "2.") == 0);
    assert(mk3->display_text && strcmp(mk3->display_text, "3.") == 0);

    /* 3. List inside marker + list-style: none */
    const LpLayoutNode *li_in = find_node(doc, 111);
    const LpLayoutNode *txt_in = find_node(doc, 112);
    const LpLayoutNode *mk_in = find_marker_child(li_in);
    assert(mk_in && !mk_in->list_marker_outside);
    assert(mk_in->x >= 0.0f && txt_in->x > mk_in->x);

    const LpLayoutNode *li_none = find_node(doc, 114);
    assert(find_marker_child(li_none) == NULL);

    /* 4. Separate table + border-spacing: 10px 6px + empty-cells: hide */
    const LpLayoutNode *tbl_sep = find_node(doc, 200);
    const LpLayoutNode *td_a = find_node(doc, 202);
    const LpLayoutNode *td_empty = find_node(doc, 204);
    const LpLayoutNode *td_c = find_node(doc, 206);
    assert(feq(tbl_sep->width, 230.0f, 0.5f)); /* 10 + 100 + 10 + 100 + 10 = 230 */
    assert(feq(td_a->abs_x - tbl_sep->abs_x, 10.0f, 0.5f));
    assert(feq(td_a->abs_y - tbl_sep->abs_y, 6.0f, 0.5f));
    assert(feq(td_empty->abs_x - tbl_sep->abs_x, 120.0f, 0.5f));
    assert(!td_a->suppress_background && !td_a->suppress_borders);
    assert(td_empty->suppress_background && td_empty->suppress_borders);
    assert(td_c->abs_y > td_a->abs_y + td_a->height + 5.0f); /* 6px vertical spacing */

    /* 5. Collapsed table geometry */
    const LpLayoutNode *tbl_col = find_node(doc, 300);
    const LpLayoutNode *col_a = find_node(doc, 302);
    const LpLayoutNode *col_b = find_node(doc, 304);
    assert(tbl_col->suppress_borders);
    assert(col_a->suppress_borders && col_b->suppress_borders);
    assert(col_a->has_collapsed_insets && col_b->has_collapsed_insets);
    /* Shared border between col_a (2px) and col_b (6px) resolves to 6px -> split 3/3! */
    assert(feq(col_a->collapsed_inset[1], 3.0f, 0.01f));
    assert(feq(col_b->collapsed_inset[3], 3.0f, 0.01f));
    /* Left border of col_a is border-style: hidden -> inset 0! */
    assert(feq(col_a->collapsed_inset[3], 0.0f, 0.01f));

    /* 6. table-layout: fixed vs auto */
    const LpLayoutNode *f1 = find_node(doc, 402);
    const LpLayoutNode *f2 = find_node(doc, 404);
    assert(feq(f1->width, 100.0f, 0.5f) && feq(f2->width, 100.0f, 0.5f));
    const LpLayoutNode *a1 = find_node(doc, 422);
    const LpLayoutNode *a2 = find_node(doc, 424);
    assert(a1->width > a2->width + 30.0f); /* auto expands column 1 for long content */

    /* 7. caption-side: bottom & thead/tbody/tfoot visual reordering */
    const LpLayoutNode *cap_bot = find_node(doc, 501);
    const LpLayoutNode *head_td = find_node(doc, 513);
    const LpLayoutNode *body_td = find_node(doc, 509);
    const LpLayoutNode *foot_td = find_node(doc, 505);
    assert(head_td->abs_y < body_td->abs_y);
    assert(body_td->abs_y < foot_td->abs_y);
    assert(cap_bot->abs_y >= foot_td->abs_y + foot_td->height - 0.5f);

    /* 8. Anonymous row fixup + cell vertical-align */
    const LpLayoutNode *c_top = find_node(doc, 602);
    const LpLayoutNode *c_mid = find_node(doc, 604);
    const LpLayoutNode *c_bot = find_node(doc, 606);
    assert(find_node(doc, 601)->abs_x < find_node(doc, 603)->abs_x);
    assert(find_node(doc, 603)->abs_x < find_node(doc, 605)->abs_x);
    assert(feq(c_top->y, 0.0f, 0.5f));
    assert(feq(c_mid->y, 20.0f, 0.5f)); /* (60 - 20) / 2 = 20 */
    assert(feq(c_bot->y, 40.0f, 0.5f)); /* 60 - 20 = 40 */

    /* 9. inline-table lays out inline next to text */
    const LpLayoutNode *pre_txt = find_node(doc, 701);
    const LpLayoutNode *inl_tbl = find_node(doc, 702);
    assert(inl_tbl->style.display == LP_DISP_INLINE_TABLE);
    assert(inl_tbl->x >= pre_txt->x + pre_txt->width - 0.5f);
    assert(inl_tbl->width > 0.0f && inl_tbl->width < 200.0f);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
    printf("PASS M7c unit cascade, inheritance, shorthand, @supports, list & table layout suite\n");
}

static void run_tw4_suite(LpNativeEngine *engine, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !tw_lpcss_path[0]) {
        printf("SKIP TW4 M7c suite (no tw_m7c.lpcss provided)\n");
        return;
    }
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "w-full");

    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "list-disc list-outside");
    lc_add(&mirror, LC_CONTAINER, 11, 1, NULL, "list-decimal list-inside");
    lc_add(&mirror, LC_CONTAINER, 12, 1, NULL, "list-none");
    lc_add(&mirror, LC_CONTAINER, 13, 1, NULL, "list-[upper-roman]");
    lc_add(&mirror, LC_CONTAINER, 14, 1, NULL, "table table-fixed border-collapse caption-bottom");
    lc_add(&mirror, LC_CONTAINER, 15, 1, NULL, "inline-table table-auto border-separate border-spacing-2 caption-top");
    lc_add(&mirror, LC_CONTAINER, 16, 1, NULL, "border-separate border-spacing-x-4 border-spacing-y-1");
    lc_add(&mirror, LC_CONTAINER, 17, 1, NULL, "table-header-group");
    lc_add(&mirror, LC_CONTAINER, 18, 1, NULL, "table-row-group");
    lc_add(&mirror, LC_CONTAINER, 19, 1, NULL, "table-footer-group");
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "table-row");
    lc_add(&mirror, LC_CONTAINER, 21, 1, NULL, "table-cell");
    lc_add(&mirror, LC_CONTAINER, 22, 1, NULL, "table-caption");
    lc_add(&mirror, LC_CONTAINER, 23, 1, NULL, "table-column");
    lc_add(&mirror, LC_CONTAINER, 24, 1, NULL, "table-column-group");
    lc_add(&mirror, LC_CONTAINER, 25, 1, NULL, "list-item");
    lc_add(&mirror, LC_CONTAINER, 26, 1, NULL, "[empty-cells:hide] [border-style:hidden]");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 2},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc && doc->root);

    assert(find_node(doc, 10)->style.list_style_type == LP_LIST_STYLE_DISC);
    assert(find_node(doc, 10)->style.list_style_position == LP_LIST_POS_OUTSIDE);
    assert(find_node(doc, 11)->style.list_style_type == LP_LIST_STYLE_DECIMAL);
    assert(find_node(doc, 11)->style.list_style_position == LP_LIST_POS_INSIDE);
    assert(find_node(doc, 12)->style.list_style_type == LP_LIST_STYLE_NONE);
    assert(find_node(doc, 13)->style.list_style_type == LP_LIST_STYLE_UPPER_ROMAN);

    const LpLayoutNode *n14 = find_node(doc, 14);
    assert(n14->style.display == LP_DISP_TABLE);
    assert(n14->style.table_layout == LP_TABLE_LAYOUT_FIXED);
    assert(n14->style.border_collapse == LP_BORDER_COLLAPSE_COLLAPSE);
    assert(n14->style.caption_side == LP_CAPTION_SIDE_BOTTOM);

    const LpLayoutNode *n15 = find_node(doc, 15);
    assert(n15->style.display == LP_DISP_INLINE_TABLE);
    assert(n15->style.table_layout == LP_TABLE_LAYOUT_AUTO);
    assert(n15->style.border_collapse == LP_BORDER_COLLAPSE_SEPARATE);
    assert(feq(n15->style.border_spacing_x, 8.0f, 0.05f));
    assert(feq(n15->style.border_spacing_y, 8.0f, 0.05f));
    assert(n15->style.caption_side == LP_CAPTION_SIDE_TOP);

    const LpLayoutNode *n16 = find_node(doc, 16);
    assert(feq(n16->style.border_spacing_x, 16.0f, 0.05f));
    assert(feq(n16->style.border_spacing_y, 4.0f, 0.05f));

    assert(find_node(doc, 17)->style.display == LP_DISP_TABLE_HEADER_GROUP);
    assert(find_node(doc, 18)->style.display == LP_DISP_TABLE_ROW_GROUP);
    assert(find_node(doc, 19)->style.display == LP_DISP_TABLE_FOOTER_GROUP);
    assert(find_node(doc, 20)->style.display == LP_DISP_TABLE_ROW);
    assert(find_node(doc, 21)->style.display == LP_DISP_TABLE_CELL);
    assert(find_node(doc, 22)->style.display == LP_DISP_TABLE_CAPTION);
    assert(find_node(doc, 23)->style.display == LP_DISP_TABLE_COLUMN);
    assert(find_node(doc, 24)->style.display == LP_DISP_TABLE_COLUMN_GROUP);
    assert(find_node(doc, 25)->style.display == LP_DISP_LIST_ITEM);

    const LpLayoutNode *n26 = find_node(doc, 26);
    assert(n26->style.empty_cells == LP_EMPTY_CELLS_HIDE);
    assert(n26->style.border_top_style == LP_BORDER_HIDDEN);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
    printf("PASS real Tailwind CSS v4 M7c lists & tables utilities suite\n");
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw_m7c.lpcss]\n", argv[0]);
        return 2;
    }
    run_pure_helper_tests();

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_suite(engine, argv[1]);
    run_tw4_suite(engine, argc >= 3 ? argv[2] : "");

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    return 0;
}
