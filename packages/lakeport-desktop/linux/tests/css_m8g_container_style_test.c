#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "layout_canonical_fixture.h"
#include <assert.h>

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float w = (float)r->text.length * (fs * 0.5f);
    if (isfinite(r->max_width_css_px)) w = fminf(w, r->max_width_css_px);
    *m = (LpNativeShapedText){ w, fs, w, 1 };
    return LP_NATIVE_READY;
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static void add_el(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    return lp_styled_doc_find_by_id(doc, id);
}

static void diag_counter(const LpCssDiagnostic *d, void *ctx) {
    int *cnt = (int *)ctx;
    fprintf(stderr, "  [DIAG] code=%d prop=%s val=%s\n", (int)d->code,
            d->property ? d->property : "", d->value ? d->value : "");
    (*cnt)++;
}

static void test_binary_flags_and_fail_closed(const char *style_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(style_lpcss_path, &len);
    assert(len >= 24);
    uint16_t flags = (uint16_t)(bytes[6] | ((uint16_t)bytes[7] << 8));
    assert((flags & 2048u) != 0);
    assert((flags & 16384u) != 0);

    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    assert(sheet.has_container_rules);
    lpcss_stylesheet_free(&sheet);

    /* Clearing flag 16384 must fail closed when opcode 5 is present */
    uint8_t *bad1 = (uint8_t *)malloc(len);
    memcpy(bad1, bytes, len);
    bad1[7] &= (uint8_t)~0x40u;
    assert(!lpcss_parse(bad1, len, &sheet, err, sizeof(err)));
    free(bad1);

    /* Clearing flag 2048 while keeping flag 16384 must fail closed */
    uint8_t *bad2 = (uint8_t *)malloc(len);
    memcpy(bad2, bytes, len);
    bad2[7] &= (uint8_t)~0x08u;
    assert(!lpcss_parse(bad2, len, &sheet, err, sizeof(err)));
    free(bad2);

    /* Setting unknown bit 15 (0x8000) must fail closed */
    uint8_t *bad3 = (uint8_t *)malloc(len);
    memcpy(bad3, bytes, len);
    bad3[7] |= 0x80u;
    assert(!lpcss_parse(bad3, len, &sheet, err, sizeof(err)));
    free(bad3);

    /* Truncating payload must fail closed */
    assert(!lpcss_parse(bytes, len - 1, &sheet, err, sizeof(err)));
    free(bytes);
    printf("  [PASS] test_binary_flags_and_fail_closed\n");
}

static void test_style_query_semantics(const char *style_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(style_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root-wrap");
    /* 1. Basic normal container + self-exclusion + ::before */
    add_el(&m, 10, 1, "p1-parent");
    add_el(&m, 11, 10, "p1-child");
    /* 2. Boolean existence & initial & empty */
    add_el(&m, 20, 1, "f-one");
    add_el(&m, 21, 20, "probe");
    add_el(&m, 22, 1, "f-zero");
    add_el(&m, 23, 22, "probe");
    add_el(&m, 24, 1, "f-empty");
    add_el(&m, 25, 24, "probe");
    add_el(&m, 26, 1, "f-init");
    add_el(&m, 27, 26, "probe");
    add_el(&m, 28, 1, "f-unset");
    add_el(&m, 29, 28, "probe");
    /* 3. Case sensitivity + var() + fallback + guaranteed-invalid */
    add_el(&m, 30, 1, "v-box");
    add_el(&m, 31, 30, "v-child");
    add_el(&m, 32, 1, "v-empty-gi");
    add_el(&m, 33, 32, "v-gi-child");
    /* 4. @property typed <length> & <color> */
    add_el(&m, 40, 1, "reg-def");
    add_el(&m, 41, 40, "reg-child");
    add_el(&m, 42, 1, "reg-set");
    add_el(&m, 43, 42, "reg-child");
    /* 5. Non-inherited @property */
    add_el(&m, 50, 1, "ni-outer");
    add_el(&m, 51, 50, "ni-direct");
    add_el(&m, 52, 50, "ni-inner");
    add_el(&m, 53, 52, "ni-grand");
    /* 6. Compound boolean logic */
    add_el(&m, 60, 1, "cmp-box");
    add_el(&m, 61, 60, "cmp-child");
    /* 7. Named style container & missing name Kleene UNKNOWN */
    add_el(&m, 70, 1, "named-outer");
    add_el(&m, 71, 70, "named-inner");
    add_el(&m, 72, 71, "named-child");
    /* 8. Mixed size + style (single container) vs nested @container */
    add_el(&m, 80, 1, "mix-outer");
    add_el(&m, 81, 80, "mix-inner");
    add_el(&m, 82, 81, "mix-child");
    /* 9. Named mixed size+style vs named pure-style */
    add_el(&m, 90, 1, "nbox-outer");
    add_el(&m, 91, 90, "nbox-inner");
    add_el(&m, 92, 91, "nbox-child");
    /* 10. :root style query */
    add_el(&m, 100, 1, "root-target");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_cnt = 0;
    LpCssDiagnosticOptions dopts = { diag_counter, &diag_cnt, "m8g-test" };
    LpNativeFrameReport rep;
    LpNativeError err_out;
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopts, false, &rep, &err_out);
    assert(st == LP_NATIVE_READY);
    assert(diag_cnt == 0);

    /* 1. Normal container matches descendant, NOT self, DOES match own ::before */
    const LpLayoutNode *n10 = find_node(&doc, 10);
    const LpLayoutNode *n11 = find_node(&doc, 11);
    assert(n10 && n11);
    assert(n10->style.background_color == 0xFF111111u); /* self excluded! */
    assert(n11->style.background_color == 0xFF22C55Eu); /* descendant matched! */
    assert(n10->child_count >= 2 && n10->children[0]->is_pseudo);
    assert(n10->children[0]->style.background_color == 0xFF3B82F6u); /* ::before matched originating container! */

    /* 2. Boolean existence style(--flag) & style(--flag: initial) & style(--flag: ) */
    assert(find_node(&doc, 21)->style.background_color == 0xFF10B981u); /* --flag: 1 */
    assert(find_node(&doc, 23)->style.background_color == 0xFF10B981u); /* --flag: 0 */
    assert(find_node(&doc, 25)->style.background_color == 0xFF10B981u); /* --flag: ; */
    assert(find_node(&doc, 25)->style.border_top_color == 0xFFF59E0Bu); /* matched style(--flag: ) */
    assert(find_node(&doc, 27)->style.background_color == 0xFF64748Bu); /* --flag: initial -> NOT style(--flag) */
    assert(find_node(&doc, 27)->style.border_top_color == 0xFF06B6D4u); /* matched style(--flag: initial) */
    assert(find_node(&doc, 29)->style.background_color == 0xFF64748Bu); /* unset -> NOT style(--flag) */
    assert(find_node(&doc, 29)->style.border_top_color == 0xFF06B6D4u); /* matched style(--flag: initial) */

    /* 3. Case sensitivity + var() + fallback + guaranteed-invalid */
    const LpLayoutNode *n31 = find_node(&doc, 31);
    assert(n31->style.background_color == 0xFFEAB308u); /* --tone: Gold matched Gold, NOT gold */
    assert(n31->style.border_top_color == 0xFFDC2626u); /* --a: var(--b) -> crimson */
    assert(n31->style.border_right_color == 0xFF8B5CF6u); /* style(--c: var(--d)) */
    assert(n31->style.border_bottom_color == 0xFF10B981u); /* style(--e: var(--missing, emerald)) */
    const LpLayoutNode *n33 = find_node(&doc, 33);
    assert(n33->style.background_color == 0xFFEC4899u); /* unset matches var(--missing) guaranteed-invalid */

    /* 4. @property typed <length> & <color> */
    const LpLayoutNode *n41 = find_node(&doc, 41);
    const LpLayoutNode *n43 = find_node(&doc, 43);
    assert(n41->style.background_color == 0xFF94A3B8u); /* style(--reg-len) FALSE at initial 10px */
    assert(n41->style.border_top_color == 0xFF0EA5E9u); /* style(--reg-len: 10px) TRUE */
    assert(n41->style.border_bottom_color == 0xFFEF4444u); /* style(--reg-col: red) TRUE for initial #ff0000 */
    assert(n43->style.background_color == 0xFF22C55Eu); /* style(--reg-len) TRUE for 1rem != 10px */
    assert(n43->style.border_top_color == 0xFF6366F1u); /* style(--reg-len: 16px) TRUE for 1rem */
    assert(n43->style.border_right_color == 0xFF14B8A6u); /* style(--reg-len: 1rem) TRUE */
    assert(n43->style.border_bottom_color == 0xFF0080FFu); /* style(--reg-col: #0080ff) TRUE for rgb(0,128,255) */

    /* 5. Non-inherited @property */
    assert(find_node(&doc, 51)->style.background_color == 0xFF22C55Eu); /* direct child of ni-outer sees 'on' */
    assert(find_node(&doc, 53)->style.background_color == 0xFF3B82F6u); /* child of ni-inner sees 'off' */

    /* 6. Compound boolean logic */
    const LpLayoutNode *n61 = find_node(&doc, 61);
    assert(n61->style.background_color == 0xFF22C55Eu); /* style((--a: 1) and (--b: 2)) */
    assert(n61->style.border_top_color == 0xFF3B82F6u); /* style(not (--a: 9)) */
    assert(n61->style.border_right_color == 0xFFA855F7u); /* style((--a: 9) or (--b: 2)) */
    assert(n61->style.border_bottom_color == 0xFFF97316u); /* (not style(--a: 9)) and style(--b: 2) */

    /* 7. Named container & missing-name Kleene UNKNOWN */
    const LpLayoutNode *n72 = find_node(&doc, 72);
    assert(n72->style.background_color == 0xFF7C3AEDu); /* @container card style(--theme: dark) hit outer */
    assert(n72->style.border_top_color == 0xFFF59E0Bu); /* @container style(--theme: light) hit inner */
    assert(n72->style.border_bottom_color != 0xFFFF0000u); /* @container missing not style(--theme: dark) -> UNKNOWN/FALSE */

    /* 8. Mixed size+style single container vs nested @container */
    const LpLayoutNode *n82 = find_node(&doc, 82);
    assert(n82->style.background_color == 0xFF14B8A6u); /* (min-width: 200px) and style(--theme: light) hit outer */
    assert(n82->style.border_top_color != 0xFFFF0000u); /* (min-width: 200px) and style(--theme: dark) MUST NOT match */
    assert(n82->style.border_bottom_color == 0xFF10B981u); /* nested @container (min-width: 200px) { @container style(--theme: dark) } HIT! */

    /* 9. Named mixed size+style vs named pure-style */
    const LpLayoutNode *n92 = find_node(&doc, 92);
    assert(n92->style.background_color == 0xFF2563EBu); /* @container box (min-width: 200px) and style(--mode: wide) -> outer */
    assert(n92->style.border_top_color != 0xFFFF0000u); /* @container box (min-width: 200px) and style(--mode: inner) -> FALSE */
    assert(n92->style.border_bottom_color == 0xFFF97316u); /* @container box style(--mode: inner) -> inner */

    /* 10. :root style query + comma list */
    assert(find_node(&doc, 100)->style.background_color == 0xFF0284C7u);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_style_query_semantics (all 28 assertions)\n");
}

static void test_pure_style_single_pass_and_tw4(const char *tw4_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw4_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "tw-host p-4 bg-slate-100");
    add_el(&m, 2, 1, "tw-card rounded-lg bg-white text-slate-900");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_cnt = 0;
    LpCssDiagnosticOptions dopts = { diag_counter, &diag_cnt, "m8g-tw4" };
    LpNativeFrameReport rep;
    LpNativeError err_out;
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopts, false, &rep, &err_out);
    assert(st == LP_NATIVE_READY);
    assert(diag_cnt == 0);
    /* Pure style() stylesheet with zero size containers converges in 1 single pass! */
    assert(g_lp_last_container_passes == 1u);
    const LpLayoutNode *card = find_node(&doc, 2);
    assert(card != NULL);
    /* @container style(--surface: dark) overrode bg to #0f172a (slate-900) */
    assert(card->style.background_color == 0xFF0F172Au);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_pure_style_single_pass_and_tw4 (1 pass, 0 diagnostics)\n");
}

int main(int argc, char **argv) {
    assert(argc >= 3);
    test_binary_flags_and_fail_closed(argv[1]);
    test_style_query_semantics(argv[1]);
    test_pure_style_single_pass_and_tw4(argv[2]);
    printf("[M8g] ALL UNIT + TW4 TESTS PASSED!\n");
    return 0;
}
