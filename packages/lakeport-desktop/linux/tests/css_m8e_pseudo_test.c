#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../../../lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "failed to open %s\n", path); abort(); }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    assert(sz >= 0);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    assert(buf);
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    assert(n == (size_t)sz);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static LpTextMeasurer *make_measurer(const char *fonts_dir) {
    LpTextMeasurer *tm = NULL;
    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, fonts_dir ? 1u : 0u };
    assert(lp_measurer_create(2.0f, 1.0f, fonts_dir ? &fcfg : NULL, &tm, NULL) == LP_PANGO_READY);
    return tm;
}

static const LpLayoutNode *find_marker_child(const LpLayoutNode *li) {
    if (!li) return NULL;
    for (size_t i = 0; i < li->child_count; i++) {
        if (li->children[i] && li->children[i]->is_list_marker) return li->children[i];
    }
    return NULL;
}

/* Test 1: Binary .lpcss flag 8192 round-trip + fail-closed rejection when flag 8192 is absent */
static void test_binary_flag_and_fail_closed(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *data = read_file(lpcss_path, &len);
    assert(len >= 12);

    uint16_t flags = (uint16_t)((uint16_t)data[6] | ((uint16_t)data[7] << 8));
    assert((flags & 8192u) != 0);

    char err[256] = {0};
    LpCssStylesheet sheet;
    assert(lpcss_parse(data, len, &sheet, err, sizeof(err)));
    assert(sheet.has_marker_rules);
    assert(sheet.has_selection_rules);
    assert(sheet.has_backdrop_rules);
    assert(sheet.has_first_line_rules);
    assert(sheet.has_first_letter_rules);
    lpcss_stylesheet_free(&sheet);

    /* Fail-closed: strip flag 8192 -> parser MUST reject extended pseudo encodings 0x30/0x50/0x60/0x70 */
    uint8_t *corrupt = (uint8_t *)malloc(len);
    assert(corrupt);
    memcpy(corrupt, data, len);
    uint16_t stripped = (uint16_t)(flags & ~8192u);
    corrupt[6] = (uint8_t)(stripped & 0xFFu);
    corrupt[7] = (uint8_t)((stripped >> 8) & 0xFFu);
    LpCssStylesheet bad;
    assert(!lpcss_parse(corrupt, len, &bad, err, sizeof(err)));
    free(corrupt);
    free(data);
    printf("  [PASS] test_binary_flag_and_fail_closed\n");
}

/* Test 2: ::marker cascade, allowed-property filtering, content: none, content: <list>, counters, text-transform */
static void test_marker_cascade_and_content(const char *lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *data = read_file(lpcss_path, &len);
    char err[256] = {0};
    LpCssStylesheet sheet;
    assert(lpcss_parse(data, len, &sheet, err, sizeof(err)));
    free(data);

    LpTextMeasurer *tm = make_measurer(fonts_dir);
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");

    /* List 1: styled disc marker + disallowed properties filtered */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "strict-ul");
    lc_add(&mirror, LC_CONTAINER, 11, 10, NULL, "li strict-li");
    lc_add(&mirror, LC_TEXT, 12, 11, "First item", NULL);

    /* List 2: content: none suppresses marker */
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "supp-ul");
    lc_add(&mirror, LC_CONTAINER, 21, 20, NULL, "li hide-mk");
    lc_add(&mirror, LC_TEXT, 22, 21, "No marker here", NULL);
    lc_add(&mirror, LC_CONTAINER, 23, 20, NULL, "li keep-mk");
    lc_add(&mirror, LC_TEXT, 24, 23, "Has marker", NULL);

    /* List 3: explicit string content + counter() */
    lc_add(&mirror, LC_CONTAINER, 30, 1, NULL, "custom-ol");
    lc_add(&mirror, LC_CONTAINER, 31, 30, NULL, "li step-li");
    lc_add(&mirror, LC_TEXT, 32, 31, "Step one", NULL);
    lc_add(&mirror, LC_CONTAINER, 33, 30, NULL, "li step-li");
    lc_add(&mirror, LC_TEXT, 34, 33, "Step two", NULL);

    /* List 4: text-transform uppercase on lower-roman */
    lc_add(&mirror, LC_CONTAINER, 40, 1, NULL, "roman-ol");
    lc_add(&mirror, LC_CONTAINER, 41, 40, NULL, "li");
    lc_add(&mirror, LC_TEXT, 42, 41, "Roman one", NULL);
    lc_add(&mirror, LC_CONTAINER, 43, 40, NULL, "li");
    lc_add(&mirror, LC_TEXT, 44, 43, "Roman two", NULL);

    /* List 5: list-style-position: inside with ::marker content override */
    lc_add(&mirror, LC_CONTAINER, 50, 1, NULL, "inside-ul");
    lc_add(&mirror, LC_CONTAINER, 51, 50, NULL, "li");
    lc_add(&mirror, LC_TEXT, 52, 51, "Inside item", NULL);

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);

    /* Check List 1: allowed properties (color, font-size, font-weight, font-style) applied;
     * disallowed (background, border, padding, opacity, text-decoration) ignored */
    const LpLayoutNode *li11 = lp_styled_doc_find_by_id(&doc, 11);
    const LpLayoutNode *mk11 = find_marker_child(li11);
    assert(mk11 != NULL);
    assert(mk11->style.color == 0xFFE11D48u);
    assert(fabsf(mk11->style.font_size - 22.0f) < 0.1f);
    assert(mk11->style.font_weight == 700);
    assert(mk11->style.italic == true);
    /* Symbol disc marker uses marker foreground color as its disc fill; disallowed #ef4444 MUST NOT leak */
    assert(mk11->style.background_color == mk11->style.color);
    assert(mk11->style.background_color != 0xFFEF4444u);
    assert(mk11->style.border_top == 0.0f);
    assert(mk11->style.padding_left.px == 0.0f);
    assert(fabsf(mk11->style.opacity - 1.0f) < 0.01f);
    assert(mk11->style.text_decoration == 0);

    /* Check List 2: content: none suppresses marker on li21, keeps marker on li23 */
    const LpLayoutNode *li21 = lp_styled_doc_find_by_id(&doc, 21);
    const LpLayoutNode *li23 = lp_styled_doc_find_by_id(&doc, 23);
    assert(find_marker_child(li21) == NULL);
    assert(find_marker_child(li23) != NULL);

    /* Check List 3: counter(step, upper-roman) in ::marker content */
    const LpLayoutNode *mk31 = find_marker_child(lp_styled_doc_find_by_id(&doc, 31));
    const LpLayoutNode *mk33 = find_marker_child(lp_styled_doc_find_by_id(&doc, 33));
    assert(mk31 && mk31->marker_explicit_content && mk31->display_text);
    assert(strcmp(mk31->display_text, "[I] ") == 0);
    assert(mk31->style.color == 0xFFD97706u);
    assert(mk31->style.background_color == 0x00000000u);
    assert(mk33 && mk33->marker_explicit_content && mk33->display_text);
    assert(strcmp(mk33->display_text, "[II] ") == 0);

    /* Check List 4: text-transform uppercase on lower-roman */
    const LpLayoutNode *mk41 = find_marker_child(lp_styled_doc_find_by_id(&doc, 41));
    const LpLayoutNode *mk43 = find_marker_child(lp_styled_doc_find_by_id(&doc, 43));
    assert(mk41 && mk41->display_text && strcmp(mk41->display_text, "I.") == 0);
    assert(mk43 && mk43->display_text && strcmp(mk43->display_text, "II.") == 0);

    /* Check List 5: inside marker with explicit content */
    const LpLayoutNode *mk51 = find_marker_child(lp_styled_doc_find_by_id(&doc, 51));
    assert(mk51 && !mk51->list_marker_outside && mk51->marker_explicit_content);
    assert(mk51->display_text && strcmp(mk51->display_text, "-> ") == 0);
    assert(mk51->style.color == 0xFFDC2626u);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_marker_cascade_and_content\n");
}

/* Test 3: ::selection highlight inheritance, var() originating lookup, range clamping, persistence across rebuild, default fallback */
static void test_selection_inheritance_and_ranges(const char *lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *data = read_file(lpcss_path, &len);
    char err[256] = {0};
    LpCssStylesheet sheet;
    assert(lpcss_parse(data, len, &sheet, err, sizeof(err)));
    free(data);

    LpTextMeasurer *tm = make_measurer(fonts_dir);
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");

    /* Direct ::selection rule */
    lc_add(&mirror, LC_CONTAINER, 100, 1, NULL, "sel-amber");
    lc_add(&mirror, LC_TEXT, 101, 100, "Hello highlighted world", NULL);

    /* Inherited ::selection with custom property from originating parent */
    lc_add(&mirror, LC_CONTAINER, 110, 1, NULL, "sel-parent");
    lc_add(&mirror, LC_CONTAINER, 111, 110, NULL, "sel-child");
    lc_add(&mirror, LC_TEXT, 112, 111, "Inherited highlight", NULL);

    /* Unstyled element -> default selection fallback (#3390FF / #FFFFFF) */
    lc_add(&mirror, LC_CONTAINER, 120, 1, NULL, "plain-p");
    lc_add(&mirror, LC_TEXT, 121, 120, "Default fallback", NULL);

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);

    /* Set selection by text ID and by ancestor box ID (with clamping) */
    lp_styled_doc_set_selection(&doc, 101, 6, 17);
    lp_styled_doc_set_selection(&doc, 110, 0, 999);
    lp_styled_doc_set_selection(&doc, 121, 0, 7);

    const LpLayoutNode *t101 = lp_styled_doc_find_by_id(&doc, 101);
    const LpLayoutNode *t112 = lp_styled_doc_find_by_id(&doc, 112);
    const LpLayoutNode *t121 = lp_styled_doc_find_by_id(&doc, 121);
    assert(t101 && t101->selection_start == 6 && t101->selection_end == 17);
    assert(t112 && t112->selection_start == 0 && t112->selection_end == (int32_t)strlen("Inherited highlight"));
    assert(t121 && t121->selection_start == 0 && t121->selection_end == 7);

    LpColor bg = 0, fg = 0;
    assert(lp_layout_selection_colors(t101, &bg, &fg));
    assert(bg == 0xFFFCD34Du);
    assert(fg == 0xFF0F172Au);

    assert(lp_layout_selection_colors(t112, &bg, &fg));
    assert(bg == 0xFF6366F1u);
    assert(fg == 0xFFFFFFFFu);

    assert(lp_layout_selection_colors(t121, &bg, &fg));
    assert(bg == 0xFF3390FFu);
    assert(fg == 0xFFFFFFFFu);

    /* Rebuild document -> selections MUST persist automatically */
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);
    t101 = lp_styled_doc_find_by_id(&doc, 101);
    t112 = lp_styled_doc_find_by_id(&doc, 112);
    assert(t101 && t101->selection_start == 6 && t101->selection_end == 17);
    assert(t112 && t112->selection_start == 0 && t112->selection_end == (int32_t)strlen("Inherited highlight"));

    /* Clear selections -> ranges reset to 0 */
    lp_styled_doc_clear_selections(&doc);
    assert(t101->selection_start == 0 && t101->selection_end == 0);
    assert(t112->selection_start == 0 && t112->selection_end == 0);

    /* Owning frame pipeline via LpNativeFrameRequest.selections */
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeStylesheet *ns = NULL;
    LpNativeFrame *frame = NULL;
    LpNativeError nerr = {0};
    assert(lp_native_engine_create(&cb, &engine, &nerr) == LP_NATIVE_READY);
    uint8_t *raw = read_file(lpcss_path, &len);
    assert(lp_native_stylesheet_parse(raw, len, &ns, &nerr) == LP_NATIVE_READY);
    free(raw);
    LpSelectionRange sels[2] = { { 101, 6, 17 }, { 121, 0, 7 } };
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = ns,
        .viewport = vp,
        .interaction = &inter,
        .selections = sels,
        .selection_count = 2,
    };
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &nerr) == LP_NATIVE_READY);
    const LpLayoutNode *ft101 = lp_native_frame_find(frame, 101);
    assert(ft101 && ft101->selection_start == 6 && ft101->selection_end == 17);
    assert(lp_layout_selection_colors(ft101, &bg, &fg) && bg == 0xFFFCD34Du && fg == 0xFF0F172Au);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(ns);
    lp_native_engine_release(engine);
    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_selection_inheritance_and_ranges\n");
}

/* Test 4: Live minified Tailwind CSS v4.3.5 probe (marker:*, selection:*, backdrop:*, first-line:*, first-letter:*) */
static void test_tailwind_v4_probe(const char *tw_lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *data = read_file(tw_lpcss_path, &len);
    char err[256] = {0};
    LpCssStylesheet sheet;
    assert(lpcss_parse(data, len, &sheet, err, sizeof(err)));
    free(data);

    assert(sheet.has_marker_rules);
    assert(sheet.has_selection_rules);
    assert(sheet.has_backdrop_rules);

    LpTextMeasurer *tm = make_measurer(fonts_dir);
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");
    /* Tailwind v4 UL with marker:text-rose-600 marker:font-bold marker:text-lg + list-item child */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL,
           "list-disc pl-6 marker:text-rose-600 marker:font-bold marker:text-lg");
    lc_add(&mirror, LC_CONTAINER, 11, 10, NULL, "list-item");
    lc_add(&mirror, LC_TEXT, 12, 11, "TW4 styled bullet", NULL);

    /* Tailwind v4 marker:content-['→_'] using --tw-content custom property inside ::marker */
    lc_add(&mirror, LC_CONTAINER, 15, 1, NULL,
           "list-disc pl-6 marker:content-['→_'] marker:text-rose-600");
    lc_add(&mirror, LC_CONTAINER, 16, 15, NULL, "list-item");
    lc_add(&mirror, LC_TEXT, 17, 16, "TW4 custom content", NULL);

    /* Tailwind v4 selection:bg-amber-300 selection:text-slate-900 */
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL,
           "selection:bg-amber-300 selection:text-slate-900");
    lc_add(&mirror, LC_CONTAINER, 21, 20, NULL, NULL);
    lc_add(&mirror, LC_TEXT, 22, 21, "TW4 selected text", NULL);

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, &sheet, tm, vp, &inter);
    lp_styled_doc_set_selection(&doc, 22, 0, 17);

    const LpLayoutNode *mk11 = find_marker_child(lp_styled_doc_find_by_id(&doc, 11));
    assert(mk11 != NULL);
    assert(mk11->style.font_weight == 700);
    assert(mk11->style.font_size > 17.5f && mk11->style.font_size < 18.5f);
    uint8_t r = (uint8_t)((mk11->style.color >> 16) & 0xFFu);
    uint8_t g = (uint8_t)((mk11->style.color >> 8) & 0xFFu);
    uint8_t b = (uint8_t)(mk11->style.color & 0xFFu);
    assert(r > 200 && g < 60 && b < 110);

    const LpLayoutNode *mk16 = find_marker_child(lp_styled_doc_find_by_id(&doc, 16));
    assert(mk16 != NULL && mk16->marker_explicit_content && mk16->display_text);
    assert(strcmp(mk16->display_text, "\xe2\x86\x92 ") == 0);

    const LpLayoutNode *t22 = lp_styled_doc_find_by_id(&doc, 22);
    LpColor sbg = 0, sfg = 0;
    assert(lp_layout_selection_colors(t22, &sbg, &sfg));
    assert(((sbg >> 24) & 0xFFu) == 0xFFu);
    assert(((sbg >> 16) & 0xFFu) > 230 && ((sbg >> 8) & 0xFFu) > 180 && (sbg & 0xFFu) < 120);
    assert(((sfg >> 16) & 0xFFu) < 40 && ((sfg >> 8) & 0xFFu) < 50 && (sfg & 0xFFu) < 70);

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_tailwind_v4_probe (real Tailwind v4.3.5 minified)\n");
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <m8e.lpcss> <tw4_m8e.lpcss> <fonts_dir>\n", argv[0]);
        return 2;
    }
    test_binary_flag_and_fail_closed(argv[1]);
    test_marker_cascade_and_content(argv[1], argv[3]);
    test_selection_inheritance_and_ranges(argv[1], argv[3]);
    test_tailwind_v4_probe(argv[2], argv[3]);
    printf("[M8e] ALL UNIT TESTS PASSED!\n");
    return 0;
}
