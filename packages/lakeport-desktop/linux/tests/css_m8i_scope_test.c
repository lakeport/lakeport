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

static void test_binary_flags_and_fail_closed(const char *scope_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(scope_lpcss_path, &len);
    assert(len >= 24);
    uint16_t flags = (uint16_t)(bytes[6] | ((uint16_t)bytes[7] << 8));
    assert((flags & 0x8000u) != 0);
    assert((flags & 0x0020u) != 0); /* functional predicates flag for :scope */

    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    assert(sheet.scope_count > 0);
    lpcss_stylesheet_free(&sheet);

    /* Clearing bit 15 (0x8000) must fail closed (trailing bytes / LP_PRED_SCOPE gated) */
    uint8_t *bad1 = (uint8_t *)malloc(len);
    memcpy(bad1, bytes, len);
    bad1[7] &= (uint8_t)~0x80u;
    assert(!lpcss_parse(bad1, len, &sheet, err, sizeof(err)));
    free(bad1);

    /* Truncating payload must fail closed */
    assert(!lpcss_parse(bytes, len - 1, &sheet, err, sizeof(err)));

    /* Appending 1 junk byte must fail closed (trailing garbage) */
    uint8_t *bad2 = (uint8_t *)malloc(len + 1);
    memcpy(bad2, bytes, len);
    bad2[len] = 0x42u;
    assert(!lpcss_parse(bad2, len + 1, &sheet, err, sizeof(err)));
    free(bad2);

    /* Unknown / zero / truncated ext_flags in a synthetic bit-15 payload must fail closed */
    /* 24B LPCS v1 header + 4B ext_flags + 4B scope_count = 32B */
    uint8_t synth[32];
    memset(synth, 0, sizeof(synth));
    memcpy(synth, "LPCS", 4);
    synth[4] = 1; synth[5] = 0; /* version = 1 */
    synth[6] = 0x00; synth[7] = 0x80; /* flags = 0x8000 */
    /* bytes 8..23 = str_count(0), rule_count(0), kf_count(0), reserved(0) */
    /* ext_flags = 0 must fail closed */
    synth[24] = 0x00;
    assert(!lpcss_parse(synth, 28, &sheet, err, sizeof(err)));

    /* ext_flags = 2 (unknown bit 1) must fail closed */
    synth[24] = 0x02;
    assert(!lpcss_parse(synth, 28, &sheet, err, sizeof(err)));

    /* ext_flags = 1 (LP_EXT_FLAG_SCOPE) truncated before scope_count must fail closed */
    synth[24] = 0x01;
    assert(!lpcss_parse(synth, 28, &sheet, err, sizeof(err)));

    /* ext_flags = 1 with scope_count = 0 (32 bytes) parses cleanly */
    assert(lpcss_parse(synth, 32, &sheet, err, sizeof(err)));
    assert(sheet.scope_count == 0);
    lpcss_stylesheet_free(&sheet);

    free(bytes);
    printf("  [PASS] test_binary_flags_and_fail_closed\n");
}

static void test_scope_semantics(const char *scope_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(scope_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "stage");

    /* 1. Basic @scope, implicit :where(:scope), direct decl (0,0,0), explicit :scope > .direct, outside miss */
    add_el(&m, 10, 1, "p1-card");
    add_el(&m, 11, 10, "item");
    add_el(&m, 12, 10, "direct");
    add_el(&m, 13, 1, "item"); /* outside .p1-card */

    /* 2. & (0,0,0) vs unscoped (0,1,0) and :scope (0,1,0) vs unscoped (0,1,0) */
    add_el(&m, 20, 1, "p2-root");
    add_el(&m, 21, 1, "p2-root2");

    /* 3. Donut scope + re-entry */
    add_el(&m, 30, 1, "donut-card");
    add_el(&m, 31, 30, "box");          /* inside donut -> MATCH */
    add_el(&m, 32, 30, "slot");         /* limit element itself -> EXCLUDED */
    add_el(&m, 33, 32, "box");          /* inside limit -> EXCLUDED */

    add_el(&m, 35, 1, "rcard");         /* outer .rcard */
    add_el(&m, 36, 35, "rbox");         /* in outer .rcard -> MATCH */
    add_el(&m, 37, 35, "rcard");        /* nested .rcard: limit for outer, root for inner */
    add_el(&m, 38, 37, "rbox");         /* in inner .rcard -> MATCH */

    /* 4. Limit :scope > .stop vs grandchild .stop, and empty to (:scope) */
    add_el(&m, 40, 1, "lim-a");
    add_el(&m, 41, 40, "stop");
    add_el(&m, 42, 41, "t");            /* direct child .stop -> EXCLUDED */
    add_el(&m, 43, 40, "wrap");
    add_el(&m, 44, 43, "stop");
    add_el(&m, 45, 44, "t");            /* grandchild .stop -> MATCHED */

    add_el(&m, 46, 1, "lim-self");      /* to (:scope) -> empty scope */
    add_el(&m, 47, 46, "t");

    /* 5. Scoping proximity beats source order */
    add_el(&m, 50, 1, "dark");
    add_el(&m, 51, 50, "light");
    add_el(&m, 52, 51, "prox-box");     /* .light closer -> yellow */

    add_el(&m, 53, 1, "light");
    add_el(&m, 54, 53, "dark");
    add_el(&m, 55, 54, "prox-box");     /* .dark closer -> slate */

    /* 6. Specificity, @layer, and !important vs proximity */
    add_el(&m, 60, 1, "outer-c");
    add_el(&m, 61, 60, "inner-c");
    add_el(&m, 62, 61, "box-sp");       /* specificity (0,2,0) beats closer (0,1,0) -> pink */
    add_el(&m, 63, 61, "box-ly");       /* unlayered beats @layer base -> sky */
    add_el(&m, 64, 61, "box-im");       /* !important does NOT invert proximity -> emerald */

    /* 7. Relative combinators (> .c1, + .c2, ~ .c3) and scoped vs later unscoped equal spec */
    add_el(&m, 70, 1, "rel-root");
    add_el(&m, 71, 70, "c1");
    add_el(&m, 72, 70, "c2");
    add_el(&m, 73, 70, "c3");
    add_el(&m, 74, 70, "eq-box");       /* scoped beats later unscoped */
    add_el(&m, 75, 70, "wrap");
    add_el(&m, 76, 75, "c1");           /* nested .c1 NOT matched by > .c1 */

    /* 8. Nested @scope (depth 2) + outer limit inside inner (scope_probe6) + orphan inner */
    add_el(&m, 80, 1, "n-outer");
    add_el(&m, 81, 80, "n-inner");
    add_el(&m, 82, 81, "leaf");         /* MATCH */
    add_el(&m, 83, 81, "n-stop");
    add_el(&m, 84, 83, "leaf");         /* EXCLUDED by outer limit! */
    add_el(&m, 85, 1, "n-inner");
    add_el(&m, 86, 85, "leaf");         /* EXCLUDED: missing outer */

    /* 9. Nested @scope inside style rule (.host-nest { @scope (&) to (.stop) ... }) + @media/@supports */
    add_el(&m, 90, 1, "host-nest");
    add_el(&m, 91, 90, "kid");          /* MATCH */
    add_el(&m, 92, 90, "stop");
    add_el(&m, 93, 92, "kid");          /* EXCLUDED */
    add_el(&m, 94, 1, "cond-root");
    add_el(&m, 95, 94, "kid");          /* MATCH under @media & @supports */

    /* 10. Pseudo-elements (::before / ::after) & custom properties in @scope */
    add_el(&m, 100, 1, "ps-root");
    add_el(&m, 101, 100, "ps-kid");

    /* 11. Prelude-less @scope, standalone :scope, multi-root list */
    add_el(&m, 110, 1, "preludeless");
    add_el(&m, 111, 1, "mr-b");
    add_el(&m, 112, 111, "mr-t");
    add_el(&m, 113, 1, "sc-desc");

    /* 12. Multiple matching roots (min proximity) */
    add_el(&m, 120, 1, "dup");
    add_el(&m, 121, 120, "mid");
    add_el(&m, 122, 121, "dup");
    add_el(&m, 123, 122, "t");          /* inner .dup hops=1 < .mid hops=2 -> green */

    /* 13. Nested @scope with inner &:scope selector */
    add_el(&m, 130, 1, "ns-a ns-b");
    add_el(&m, 131, 130, "ns-leaf");    /* same node is both outer & inner root -> MATCH */
    add_el(&m, 132, 1, "ns-a");
    add_el(&m, 133, 132, "ns-leaf");    /* missing .ns-b -> EXCLUDED */

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_count = 0;
    LpCssDiagnosticOptions dopt = { diag_counter, &diag_count, "m8i-test" };
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    assert(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopt, false, &rep, &nerr) == LP_NATIVE_READY);
    assert(diag_count == 0);

    /* Verify P1 */
    const LpLayoutNode *n10 = find_node(&doc, 10);
    const LpLayoutNode *n11 = find_node(&doc, 11);
    const LpLayoutNode *n12 = find_node(&doc, 12);
    const LpLayoutNode *n13 = find_node(&doc, 13);
    assert(n10->style.background_color == 0xff1e293bu);
    assert(n10->style.border_top_color == 0xff6366f1u); /* unscoped (0,1,0) beats direct decl (0,0,0) */
    assert(n11->style.background_color == 0xff22c55eu);
    assert(n12->style.background_color == 0xfff59e0bu);
    assert(n13->style.background_color == 0xffcbd5e1u); /* outside scope */

    /* Verify P2 */
    assert(find_node(&doc, 20)->style.background_color == 0xff10b981u); /* unscoped (0,1,0) > & (0,0,0) */
    assert(find_node(&doc, 21)->style.background_color == 0xff3b82f6u); /* :scope (0,1,0) + prox 0 > unscoped (0,1,0) */

    /* Verify P3 */
    assert(find_node(&doc, 31)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 32)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 33)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 36)->style.background_color == 0xff8b5cf6u);
    assert(find_node(&doc, 38)->style.background_color == 0xff8b5cf6u);

    /* Verify P4 */
    assert(find_node(&doc, 42)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 45)->style.background_color == 0xff14b8a6u);
    assert(find_node(&doc, 46)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 47)->style.background_color == 0xffcbd5e1u);

    /* Verify P5 */
    assert(find_node(&doc, 52)->style.background_color == 0xfffacc15u);
    assert(find_node(&doc, 55)->style.background_color == 0xff1e293bu);

    /* Verify P6 */
    assert(find_node(&doc, 62)->style.background_color == 0xffec4899u);
    assert(find_node(&doc, 63)->style.background_color == 0xff0284c7u);
    assert(find_node(&doc, 64)->style.background_color == 0xff10b981u);

    /* Verify P7 */
    assert(find_node(&doc, 71)->style.background_color == 0xff3b82f6u);
    assert(find_node(&doc, 72)->style.background_color == 0xffa855f7u);
    assert(find_node(&doc, 73)->style.background_color == 0xff14b8a6u);
    assert(find_node(&doc, 74)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 76)->style.background_color == 0xffcbd5e1u);

    /* Verify P8 */
    assert(find_node(&doc, 82)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 84)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 86)->style.background_color == 0xffcbd5e1u);

    /* Verify P9 */
    assert(find_node(&doc, 91)->style.background_color == 0xfff97316u);
    assert(find_node(&doc, 93)->style.background_color == 0xffcbd5e1u);
    assert(find_node(&doc, 95)->style.background_color == 0xff06b6d4u);

    /* Verify P10: pseudo-elements + custom property inside @scope */
    const LpLayoutNode *n100 = find_node(&doc, 100);
    const LpLayoutNode *n101 = find_node(&doc, 101);
    assert(n100->child_count >= 2);
    assert(n100->children[0]->is_pseudo);
    assert(n100->children[0]->style.background_color == 0xff7c3aedu);
    assert(n101->child_count == 1);
    assert(n101->children[0]->is_pseudo);
    assert(n101->children[0]->style.background_color == 0xfff43f5eu);

    /* Verify P11 */
    assert(find_node(&doc, 110)->style.background_color == 0xff0ea5e9u);
    assert(find_node(&doc, 112)->style.background_color == 0xffeab308u);
    assert(find_node(&doc, 113)->style.border_top_color == 0xff10b981u);

    /* Verify P12 */
    assert(find_node(&doc, 123)->style.background_color == 0xff22c55eu);

    /* Verify P13 */
    assert(find_node(&doc, 131)->style.background_color == 0xffa855f7u);
    assert(find_node(&doc, 133)->style.background_color == 0xffcbd5e1u);

    /* Verify 2-arg lpcss_selector_evaluate is fail-closed (UNKNOWN) on scoped rules */
    bool found_scoped_rule = false;
    LpStyleQueryNode dummy;
    memset(&dummy, 0, sizeof(dummy));
    dummy.tag_kind = LP_TAG_KIND_DIV;
    for (uint32_t ri = 0; ri < sheet.rule_count; ri++) {
        if (sheet.rules[ri].scope_count > 0) {
            assert(lpcss_selector_evaluate(&sheet.rules[ri], &dummy) == LP_SELECTOR_UNKNOWN);
            found_scoped_rule = true;
            break;
        }
    }
    assert(found_scoped_rule);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_scope_semantics (13 scenarios, 0 diagnostics)\n");
}

static void test_tailwind_v4_integration(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "tw-scope p-4 bg-slate-100");
    add_el(&m, 2, 1, "tw-card rounded-lg bg-white text-slate-900");
    add_el(&m, 3, 1, "tw-stop");
    add_el(&m, 4, 3, "tw-card rounded-lg bg-white text-slate-900");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_count = 0;
    LpCssDiagnosticOptions dopt = { diag_counter, &diag_count, "m8i-tw4" };
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    assert(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopt, false, &rep, &nerr) == LP_NATIVE_READY);
    assert(diag_count == 0);

    const LpLayoutNode *inside = find_node(&doc, 2);
    const LpLayoutNode *excluded = find_node(&doc, 4);
    assert(inside->style.background_color == 0xff0f172au);
    assert(inside->style.color == 0xfff8fafcu);
    assert(excluded->style.background_color == 0xffffffffu); /* bg-white kept inside .tw-stop */

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_tailwind_v4_integration (0 diagnostics)\n");
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <scope_cases.lpcss> <tw_scope.lpcss>\n", argv[0]);
        return 2;
    }
    test_binary_flags_and_fail_closed(argv[1]);
    test_scope_semantics(argv[1]);
    test_tailwind_v4_integration(argv[2]);
    printf("[M8i] All CSS Cascade Level 6 @scope unit & Tailwind v4 tests PASSED!\n");
    return 0;
}
