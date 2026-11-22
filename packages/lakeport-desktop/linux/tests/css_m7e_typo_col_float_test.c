#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../lp_multicol_float_native.h"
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

static void run_pure_helper_tests(void) {
    /* 1. OpenType feature resolution & precedence (explicit overrides font-variant-numeric) */
    LpFontFeature explicit_feats[2] = {
        { { 't', 'n', 'u', 'm' }, 0 },
        { { 'l', 'i', 'g', 'a' }, 0 },
    };
    LpFontFeature resolved[LP_MAX_FONT_FEATURES + 8];
    size_t cnt = lp_font_resolve_features(LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO,
                                          explicit_feats, 2, resolved, LP_MAX_FONT_FEATURES + 8);
    assert(cnt == 3);
    bool saw_tnum0 = false, saw_zero1 = false, saw_liga0 = false;
    for (size_t i = 0; i < cnt; i++) {
        if (memcmp(resolved[i].tag, "tnum", 4) == 0) { assert(resolved[i].value == 0); saw_tnum0 = true; }
        if (memcmp(resolved[i].tag, "zero", 4) == 0) { assert(resolved[i].value == 1); saw_zero1 = true; }
        if (memcmp(resolved[i].tag, "liga", 4) == 0) { assert(resolved[i].value == 0); saw_liga0 = true; }
    }
    assert(saw_tnum0 && saw_zero1 && saw_liga0);

    char fbuf[256];
    size_t flen = lp_font_format_features(LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO,
                                          explicit_feats, 2, fbuf, sizeof(fbuf));
    assert(flen > 0);
    assert(strstr(fbuf, "\"tnum\" 0") != NULL);
    assert(strstr(fbuf, "\"zero\" 1") != NULL);
    assert(strstr(fbuf, "\"liga\" 0") != NULL);

    /* 2. Font variations formatting + font-stretch helpers */
    assert(lp_font_stretch_to_class(75.0f) == 3);
    assert(lp_font_stretch_to_class(100.0f) == 5);
    assert(lp_font_stretch_to_class(125.0f) == 7);
    assert(lp_font_stretch_to_ct_width_trait(75.0f) < 0.0f);
    assert(feq(lp_font_stretch_to_ct_width_trait(100.0f), 0.0f, 0.001f));
    assert(lp_font_stretch_to_ct_width_trait(125.0f) > 0.0f);

    char vbuf[256];
    LpFontVariation vars[2] = {
        { { 'w', 'g', 'h', 't' }, 650.0f },
        { { 'w', 'd', 't', 'h' }, 110.0f },
    };
    size_t vlen = lp_font_format_variations(vars, 2, vbuf, sizeof(vbuf));
    assert(vlen > 0);
    assert(strstr(vbuf, "\"wght\" 650") != NULL);
    assert(strstr(vbuf, "\"wdth\" 110") != NULL);

    /* 3. Hyphenation preparation: NONE strips U+00AD, MANUAL preserves, AUTO inserts opportunities */
    const char *shy_text = "super\xC2\xAD" "cali";
    char hbuf[256];
    size_t hlen = lp_text_prepare_hyphens(shy_text, strlen(shy_text), LP_HYPHENS_MODE_NONE, hbuf, sizeof(hbuf));
    assert(hlen == 9 && strcmp(hbuf, "supercali") == 0);

    hlen = lp_text_prepare_hyphens(shy_text, strlen(shy_text), LP_HYPHENS_MODE_MANUAL, hbuf, sizeof(hbuf));
    assert(strcmp(hbuf, shy_text) == 0);

    const char *auto_src = "internationalization responsibilities cat";
    hlen = lp_text_prepare_hyphens(auto_src, strlen(auto_src), LP_HYPHENS_MODE_AUTO, hbuf, sizeof(hbuf));
    assert(hlen > strlen(auto_src));
    assert(strstr(hbuf, "\xC2\xAD") != NULL);
    assert(strstr(hbuf, " cat") != NULL);

    /* 4. Multi-column geometry resolution (CSS Multicol 1 §3.4) */
    LpMulticolGeometry mg;
    lp_multicol_resolve(3, 0.0f, false, 332.0f, 0.0f, true, 16.0f, &mg);
    assert(mg.is_multicol && mg.col_count == 3);
    assert(feq(mg.col_gap, 16.0f, 0.01f) && feq(mg.col_width, 100.0f, 0.01f));

    lp_multicol_resolve(0, 100.0f, true, 340.0f, 20.0f, false, 16.0f, &mg);
    assert(mg.is_multicol && mg.col_count == 3 && feq(mg.col_width, 100.0f, 0.01f));

    lp_multicol_resolve(4, 120.0f, true, 340.0f, 10.0f, false, 16.0f, &mg);
    assert(mg.is_multicol && mg.col_count == 2 && feq(mg.col_width, 165.0f, 0.01f));

    lp_multicol_resolve(0, 0.0f, false, 340.0f, 10.0f, false, 16.0f, &mg);
    assert(!mg.is_multicol);

    /* 5. Float tracker: placement, wrapping, clear, BFC band, max bottom */
    LpFloatTracker ft;
    lp_float_tracker_init(&ft);
    float fx = 0, fy = 0;
    lp_float_place(&ft, false, 100.0f, 40.0f, 0.0f, 300.0f, &fx, &fy);
    assert(feq(fx, 0.0f, 0.01f) && feq(fy, 0.0f, 0.01f));
    lp_float_place(&ft, true, 120.0f, 60.0f, 0.0f, 300.0f, &fx, &fy);
    assert(feq(fx, 180.0f, 0.01f) && feq(fy, 0.0f, 0.01f));
    lp_float_place(&ft, false, 110.0f, 30.0f, 0.0f, 300.0f, &fx, &fy);
    assert(feq(fx, 0.0f, 0.01f) && feq(fy, 40.0f, 0.01f));

    float bx0 = 0, bx1 = 0;
    lp_float_band_bounds(&ft, 10.0f, 20.0f, 300.0f, &bx0, &bx1);
    assert(feq(bx0, 100.0f, 0.01f) && feq(bx1, 180.0f, 0.01f));

    assert(feq(lp_float_clear_y(&ft, LP_FLOAT_CLEAR_LEFT, 0.0f), 70.0f, 0.01f));
    assert(feq(lp_float_clear_y(&ft, LP_FLOAT_CLEAR_RIGHT, 0.0f), 60.0f, 0.01f));
    assert(feq(lp_float_clear_y(&ft, LP_FLOAT_CLEAR_BOTH, 0.0f), 70.0f, 0.01f));
    assert(feq(lp_float_max_bottom(&ft), 70.0f, 0.01f));

    printf("[m7e] pure helper tests: PASS\n");
}

static void run_unit_cascade_and_layout_tests(LpNativeEngine *engine, const char *unit_lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(unit_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");

    /* 1. Cascade + inheritance + aliases + shorthands */
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "typo-parent");
    lc_add(&m, LC_CONTAINER, 11, 10, NULL, "typo-child");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "aliases-box");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "shorthands-box");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "rule-curcolor");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "rule-none-zero");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "m7e-invalid");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "supports-probe");

    /* Float blockification + abspos float reset + text-decoration skip */
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "dec-parent");
    lc_add(&m, LC_CONTAINER, 21, 20, NULL, "float-inline");
    lc_add(&m, LC_CONTAINER, 22, 20, NULL, "float-inflex");
    lc_add(&m, LC_CONTAINER, 23, 20, NULL, "float-abs");

    /* 2. Multicol: 2-col with 20px gap + 4px solid rule */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "mc-2col");
    lc_add(&m, LC_CONTAINER, 31, 30, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 32, 30, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 33, 30, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 34, 30, NULL, "mc-item");

    /* 3. Multicol: 3-col with column-gap: normal (1em = 16px) */
    lc_add(&m, LC_CONTAINER, 40, 1, NULL, "mc-3col-normal");
    lc_add(&m, LC_CONTAINER, 41, 40, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 42, 40, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 43, 40, NULL, "mc-item");

    /* 4. Multicol: column-span: all splits rules above & below spanner */
    lc_add(&m, LC_CONTAINER, 50, 1, NULL, "mc-spanner");
    lc_add(&m, LC_CONTAINER, 51, 50, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 52, 50, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 53, 50, NULL, "mc-span-all");
    lc_add(&m, LC_CONTAINER, 54, 50, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 55, 50, NULL, "mc-item");

    /* 5. Multicol: break-before: column */
    lc_add(&m, LC_CONTAINER, 60, 1, NULL, "mc-break");
    lc_add(&m, LC_CONTAINER, 61, 60, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 62, 60, NULL, "mc-item mc-brk-before");

    /* 6. Multicol: column-fill: auto with fixed 90px height */
    lc_add(&m, LC_CONTAINER, 70, 1, NULL, "mc-fill-auto");
    lc_add(&m, LC_CONTAINER, 71, 70, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 72, 70, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 73, 70, NULL, "mc-item");

    /* 7. Multicol: RTL column ordering */
    lc_add(&m, LC_CONTAINER, 80, 1, NULL, "mc-rtl");
    lc_add(&m, LC_CONTAINER, 81, 80, NULL, "mc-item");
    lc_add(&m, LC_CONTAINER, 82, 80, NULL, "mc-item");

    /* 8. Float + clear + BFC avoidance + BFC enclosing height */
    lc_add(&m, LC_CONTAINER, 90, 1, NULL, "float-bfc-container");
    lc_add(&m, LC_CONTAINER, 91, 90, NULL, "fl-left");
    lc_add(&m, LC_CONTAINER, 92, 90, NULL, "fl-right");
    lc_add(&m, LC_CONTAINER, 93, 90, NULL, "fl-bfc-mid");
    lc_add(&m, LC_CONTAINER, 94, 90, NULL, "fl-clear-left");
    lc_add(&m, LC_CONTAINER, 95, 90, NULL, "fl-clear-both");

    /* 9. Float: RTL logical inline-start & inline-end */
    lc_add(&m, LC_CONTAINER, 100, 1, NULL, "float-rtl-container");
    lc_add(&m, LC_CONTAINER, 101, 100, NULL, "fl-inline-start");
    lc_add(&m, LC_CONTAINER, 102, 100, NULL, "fl-inline-end");

    /* 10. Appearance: none on button */
    lc_add(&m, LC_BUTTON, 110, 1, "Plain", "btn-app-none");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &m,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    /* --- Assert 1: Cascade, inheritance, aliases, shorthands --- */
    const LpLayoutNode *np = find_node(doc, 10);
    const LpLayoutNode *nc = find_node(doc, 11);
    assert(np && nc);
    assert(np->style.font_variant_numeric == (LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO | LP_FVN_DIAGONAL_FRACTIONS));
    assert(feq(np->style.font_stretch, 75.0f, 0.01f));
    assert(np->style.font_feature_count == 2);
    assert(memcmp(np->style.font_features[0].tag, "liga", 4) == 0 && np->style.font_features[0].value == 0);
    assert(memcmp(np->style.font_features[1].tag, "ss01", 4) == 0 && np->style.font_features[1].value == 1);
    assert(np->style.font_variation_count == 2);
    assert(memcmp(np->style.font_variations[0].tag, "wght", 4) == 0 && feq(np->style.font_variations[0].value, 650.0f, 0.01f));
    assert(memcmp(np->style.font_variations[1].tag, "opsz", 4) == 0 && feq(np->style.font_variations[1].value, 24.0f, 0.01f));
    assert(np->style.hyphens == LP_HYPHENS_AUTO);
    assert(np->style.column_count == 3);
    assert(np->style.resize == LP_RESIZE_BOTH);
    assert(np->style.appearance == LP_APPEARANCE_NONE);

    assert(nc->style.font_variant_numeric == np->style.font_variant_numeric);
    assert(feq(nc->style.font_stretch, 75.0f, 0.01f));
    assert(nc->style.font_feature_count == 2);
    assert(nc->style.font_variation_count == 2);
    assert(nc->style.hyphens == LP_HYPHENS_AUTO);
    assert(nc->style.column_count == 0);
    assert(nc->style.resize == LP_RESIZE_NONE);
    assert(nc->style.appearance == LP_APPEARANCE_AUTO);

    const LpLayoutNode *nal = find_node(doc, 12);
    assert(nal);
    assert(feq(nal->style.font_stretch, 125.0f, 0.01f));
    assert(nal->style.hyphens == LP_HYPHENS_NONE);
    assert(nal->style.appearance == LP_APPEARANCE_NONE);

    const LpLayoutNode *nsh = find_node(doc, 13);
    assert(nsh);
    assert(nsh->style.column_count == 4);
    assert(!lp_len_is_auto(nsh->style.column_width) && feq(nsh->style.column_width.px, 140.0f, 0.01f));
    assert(feq(nsh->style.column_rule_width, 3.0f, 0.01f));
    assert(nsh->style.column_rule_style == LP_BORDER_DASHED);
    assert(nsh->style.column_rule_color == 0xFFDC2626u);

    const LpLayoutNode *ncc = find_node(doc, 14);
    assert(ncc);
    assert(ncc->style.column_rule_style == LP_BORDER_SOLID);
    assert(ncc->style.column_rule_color == 0xFF0F766Eu);

    const LpLayoutNode *nnz = find_node(doc, 15);
    assert(nnz);
    assert(nnz->style.column_rule_style == LP_BORDER_NONE);
    assert(feq(nnz->style.column_rule_width, 0.0f, 0.01f));

    const LpLayoutNode *ninv = find_node(doc, 16);
    assert(ninv);
    assert(ninv->style.column_count == 0);
    assert(lp_len_is_auto(ninv->style.column_width));
    assert(feq(ninv->style.font_stretch, 100.0f, 0.01f));
    assert(ninv->style.font_feature_count == 0);
    assert(ninv->style.font_variation_count == 0);
    assert(ninv->style.hyphens == LP_HYPHENS_MANUAL);
    assert(ninv->style.css_float == LP_FLOAT_NONE);
    assert(ninv->style.css_clear == LP_CLEAR_NONE);
    assert(ninv->style.resize == LP_RESIZE_NONE);
    assert(ninv->style.appearance == LP_APPEARANCE_AUTO);
    assert(ninv->style.column_span == LP_COL_SPAN_NONE);
    assert(ninv->style.column_fill == LP_COL_FILL_BALANCE);
    assert(ninv->style.break_before == LP_BREAK_AUTO);
    assert(ninv->style.break_inside == LP_BREAK_INSIDE_AUTO);

    const LpLayoutNode *nsup = find_node(doc, 17);
    assert(nsup && feq(nsup->style.opacity, 0.91f, 0.01f));

    const LpLayoutNode *nfi = find_node(doc, 21);
    const LpLayoutNode *nfif = find_node(doc, 22);
    const LpLayoutNode *nfa = find_node(doc, 23);
    assert(nfi && nfif && nfa);
    assert(nfi->style.css_float == LP_FLOAT_LEFT && nfi->style.display == LP_DISP_BLOCK);
    assert(nfi->style.decorations_in_effect == 0);
    assert(nfif->style.css_float == LP_FLOAT_RIGHT && nfif->style.display == LP_DISP_FLEX);
    assert(nfa->style.position == LP_POS_ABSOLUTE && nfa->style.css_float == LP_FLOAT_NONE);

    /* --- Assert 2: 2-column balanced multicol with 20px gap + 4px solid rule --- */
    const LpLayoutNode *n_mc2 = find_node(doc, 30);
    const LpLayoutNode *n_mc2_a = find_node(doc, 31);
    const LpLayoutNode *n_mc2_b = find_node(doc, 32);
    const LpLayoutNode *n_mc2_c = find_node(doc, 33);
    const LpLayoutNode *n_mc2_d = find_node(doc, 34);
    assert(n_mc2 && n_mc2_a && n_mc2_b && n_mc2_c && n_mc2_d);
    assert(feq(n_mc2->height, 60.0f, 0.5f));
    assert(feq(n_mc2_a->x, 0.0f, 0.5f) && feq(n_mc2_a->y, 0.0f, 0.5f) && feq(n_mc2_a->width, 150.0f, 0.5f));
    assert(feq(n_mc2_b->x, 0.0f, 0.5f) && feq(n_mc2_b->y, 30.0f, 0.5f));
    assert(feq(n_mc2_c->x, 170.0f, 0.5f) && feq(n_mc2_c->y, 0.0f, 0.5f) && feq(n_mc2_c->width, 150.0f, 0.5f));
    assert(feq(n_mc2_d->x, 170.0f, 0.5f) && feq(n_mc2_d->y, 30.0f, 0.5f));
    assert(n_mc2->col_rule_count == 1 && n_mc2->col_rules != NULL);
    assert(feq(n_mc2->col_rules[0].x, 158.0f, 0.5f) && feq(n_mc2->col_rules[0].y, 0.0f, 0.5f));
    assert(feq(n_mc2->col_rules[0].w, 4.0f, 0.05f) && feq(n_mc2->col_rules[0].h, 60.0f, 0.5f));

    /* --- Assert 3: 3-column multicol with column-gap: normal (1em = 16px) --- */
    const LpLayoutNode *n_mc3 = find_node(doc, 40);
    const LpLayoutNode *n_mc3_1 = find_node(doc, 41);
    const LpLayoutNode *n_mc3_2 = find_node(doc, 42);
    const LpLayoutNode *n_mc3_3 = find_node(doc, 43);
    assert(n_mc3 && n_mc3_1 && n_mc3_2 && n_mc3_3);
    assert(feq(n_mc3_1->x, 0.0f, 0.5f) && feq(n_mc3_1->width, 100.0f, 0.5f));
    assert(feq(n_mc3_2->x, 116.0f, 0.5f) && feq(n_mc3_2->width, 100.0f, 0.5f));
    assert(feq(n_mc3_3->x, 232.0f, 0.5f) && feq(n_mc3_3->width, 100.0f, 0.5f));
    assert(n_mc3->col_rule_count == 2);

    /* --- Assert 4: column-span: all splits rules above & below spanner --- */
    const LpLayoutNode *n_mcs = find_node(doc, 50);
    const LpLayoutNode *n_mcs_t1 = find_node(doc, 51);
    const LpLayoutNode *n_mcs_t2 = find_node(doc, 52);
    const LpLayoutNode *n_mcs_sp = find_node(doc, 53);
    const LpLayoutNode *n_mcs_b1 = find_node(doc, 54);
    const LpLayoutNode *n_mcs_b2 = find_node(doc, 55);
    assert(n_mcs && n_mcs_t1 && n_mcs_t2 && n_mcs_sp && n_mcs_b1 && n_mcs_b2);
    assert(feq(n_mcs_t1->y, 0.0f, 0.5f) && feq(n_mcs_t2->y, 0.0f, 0.5f));
    assert(feq(n_mcs_sp->x, 0.0f, 0.5f) && feq(n_mcs_sp->y, 30.0f, 0.5f) && feq(n_mcs_sp->width, 320.0f, 0.5f));
    assert(feq(n_mcs_b1->y, 50.0f, 0.5f) && feq(n_mcs_b2->y, 50.0f, 0.5f));
    assert(n_mcs->col_rule_count == 2);
    assert(feq(n_mcs->col_rules[0].y, 0.0f, 0.5f) && feq(n_mcs->col_rules[0].h, 30.0f, 0.5f));
    assert(feq(n_mcs->col_rules[1].y, 50.0f, 0.5f) && feq(n_mcs->col_rules[1].h, 30.0f, 0.5f));

    /* --- Assert 5: break-before: column forces item 2 into col 1 --- */
    const LpLayoutNode *n_mcb_1 = find_node(doc, 61);
    const LpLayoutNode *n_mcb_2 = find_node(doc, 62);
    assert(n_mcb_1 && n_mcb_2);
    assert(feq(n_mcb_1->x, 0.0f, 0.5f) && feq(n_mcb_1->y, 0.0f, 0.5f));
    assert(feq(n_mcb_2->x, 170.0f, 0.5f) && feq(n_mcb_2->y, 0.0f, 0.5f));

    /* --- Assert 6: column-fill: auto fills col 0 sequentially up to 90px height --- */
    const LpLayoutNode *n_mcf_1 = find_node(doc, 71);
    const LpLayoutNode *n_mcf_2 = find_node(doc, 72);
    const LpLayoutNode *n_mcf_3 = find_node(doc, 73);
    assert(n_mcf_1 && n_mcf_2 && n_mcf_3);
    assert(feq(n_mcf_1->x, 0.0f, 0.5f) && feq(n_mcf_1->y, 0.0f, 0.5f));
    assert(feq(n_mcf_2->x, 0.0f, 0.5f) && feq(n_mcf_2->y, 30.0f, 0.5f));
    assert(feq(n_mcf_3->x, 0.0f, 0.5f) && feq(n_mcf_3->y, 60.0f, 0.5f));

    /* --- Assert 7: RTL multicol orders col 0 on the right, col 1 on the left --- */
    const LpLayoutNode *n_mcr_1 = find_node(doc, 81);
    const LpLayoutNode *n_mcr_2 = find_node(doc, 82);
    assert(n_mcr_1 && n_mcr_2);
    assert(feq(n_mcr_1->x, 170.0f, 0.5f) && feq(n_mcr_2->x, 0.0f, 0.5f));

    /* --- Assert 8: Float + clear + BFC avoidance + BFC enclosing height --- */
    const LpLayoutNode *n_flc = find_node(doc, 90);
    const LpLayoutNode *n_fl_l = find_node(doc, 91);
    const LpLayoutNode *n_fl_r = find_node(doc, 92);
    const LpLayoutNode *n_fl_mid = find_node(doc, 93);
    const LpLayoutNode *n_fl_cl = find_node(doc, 94);
    const LpLayoutNode *n_fl_cb = find_node(doc, 95);
    assert(n_flc && n_fl_l && n_fl_r && n_fl_mid && n_fl_cl && n_fl_cb);
    assert(feq(n_fl_l->x, 0.0f, 0.5f) && feq(n_fl_l->y, 0.0f, 0.5f));
    assert(feq(n_fl_r->x, 200.0f, 0.5f) && feq(n_fl_r->y, 0.0f, 0.5f));
    assert(feq(n_fl_mid->x, 80.0f, 0.5f) && feq(n_fl_mid->y, 0.0f, 0.5f) && feq(n_fl_mid->width, 120.0f, 0.5f));
    assert(feq(n_fl_cl->y, 40.0f, 0.5f));
    assert(feq(n_fl_cb->y, 70.0f, 0.5f));
    assert(n_flc->height >= 89.5f);

    /* --- Assert 9: RTL logical inline-start (right) & inline-end (left) floats --- */
    const LpLayoutNode *n_fl_is = find_node(doc, 101);
    const LpLayoutNode *n_fl_ie = find_node(doc, 102);
    assert(n_fl_is && n_fl_ie);
    assert(feq(n_fl_is->x, 220.0f, 0.5f) && feq(n_fl_ie->x, 0.0f, 0.5f));

    /* --- Assert 10: appearance: none on button --- */
    const LpLayoutNode *n_btn = find_node(doc, 110);
    assert(n_btn && n_btn->style.appearance == LP_APPEARANCE_NONE);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&m);
    printf("[m7e] cascade + shorthands + aliases + @supports + layout tests: PASS\n");
}

typedef struct {
    int preflight_diags;
    int unexpected_diags;
} Tw4DiagCounts;

static void tw4_diag_cb(const LpCssDiagnostic *diag, void *ctx) {
    Tw4DiagCounts *c = (Tw4DiagCounts *)ctx;
    const char *p = diag->property ? diag->property : "";
    if (strcmp(p, "-webkit-tap-highlight-color") == 0 ||
        strcmp(p, "-webkit-text-size-adjust") == 0) {
        c->preflight_diags++;
    } else {
        c->unexpected_diags++;
        fprintf(stderr, "TW4 unexpected diag: prop=%s val=%s code=%s\n",
                p, diag->value ? diag->value : "", lpcss_diagnostic_code_name(diag->code));
    }
}

static void run_tailwind_v4_tests(LpNativeEngine *engine, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) return;
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "columns-2");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "columns-xs");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "break-before-column");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "break-after-column");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "break-inside-avoid-column");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "float-left");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "float-start");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "clear-both");
    lc_add(&m, LC_CONTAINER, 18, 1, NULL, "clear-end");
    lc_add(&m, LC_CONTAINER, 19, 1, NULL, "resize-y");
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "appearance-none");
    lc_add(&m, LC_CONTAINER, 21, 1, NULL, "hyphens-auto");
    lc_add(&m, LC_CONTAINER, 22, 1, NULL, "tabular-nums slashed-zero diagonal-fractions");
    lc_add(&m, LC_CONTAINER, 23, 1, NULL, "font-stretch-condensed");
    lc_add(&m, LC_CONTAINER, 24, 1, NULL,
           "[column-rule:2px_solid_#3b82f6] [column-span:all] [column-fill:auto] "
           "[font-feature-settings:'liga'_0,'tnum'_1] [font-variation-settings:'wght'_650]");

    Tw4DiagCounts dc = {0, 0};
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 2},
        .mirror = &m,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = tw4_diag_cb, .context = &dc },
    };
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport report = {0};
    assert(lp_native_frame_build(engine, &req, &frame, &report, &err) == LP_NATIVE_READY);
    assert(dc.unexpected_diags == 0);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    assert(find_node(doc, 10)->style.column_count == 2);
    assert(!lp_len_is_auto(find_node(doc, 11)->style.column_width) &&
           feq(find_node(doc, 11)->style.column_width.px, 320.0f, 1.0f));
    assert(find_node(doc, 12)->style.break_before == LP_BREAK_COLUMN);
    assert(find_node(doc, 13)->style.break_after == LP_BREAK_COLUMN);
    assert(find_node(doc, 14)->style.break_inside == LP_BREAK_INSIDE_AVOID_COLUMN);
    assert(find_node(doc, 15)->style.css_float == LP_FLOAT_LEFT);
    assert(find_node(doc, 16)->style.css_float == LP_FLOAT_INLINE_START);
    assert(find_node(doc, 17)->style.css_clear == LP_CLEAR_BOTH);
    assert(find_node(doc, 18)->style.css_clear == LP_CLEAR_INLINE_END);
    assert(find_node(doc, 19)->style.resize == LP_RESIZE_VERTICAL);
    assert(find_node(doc, 20)->style.appearance == LP_APPEARANCE_NONE);
    assert(find_node(doc, 21)->style.hyphens == LP_HYPHENS_AUTO);
    assert((find_node(doc, 22)->style.font_variant_numeric & (LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO | LP_FVN_DIAGONAL_FRACTIONS))
           == (LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO | LP_FVN_DIAGONAL_FRACTIONS));
    assert(feq(find_node(doc, 23)->style.font_stretch, 75.0f, 0.1f));

    const LpLayoutNode *na = find_node(doc, 24);
    assert(feq(na->style.column_rule_width, 2.0f, 0.01f));
    assert(na->style.column_rule_style == LP_BORDER_SOLID);
    assert(na->style.column_rule_color == 0xFF3B82F6u);
    assert(na->style.column_span == LP_COL_SPAN_ALL);
    assert(na->style.column_fill == LP_COL_FILL_AUTO);
    assert(na->style.font_feature_count == 2);
    assert(na->style.font_variation_count == 1);
    assert(memcmp(na->style.font_variations[0].tag, "wght", 4) == 0 &&
           feq(na->style.font_variations[0].value, 650.0f, 0.1f));

    printf("[m7e] real minified Tailwind CSS v4.3.5 tests (preflight_diags=%d, unexpected=0): PASS\n",
           dc.preflight_diags);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    assert(argc >= 2);
    run_pure_helper_tests();

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_cascade_and_layout_tests(engine, argv[1]);
    if (argc >= 3 && argv[2] && *argv[2]) {
        run_tailwind_v4_tests(engine, argv[2]);
    }

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    printf("M7E_ALL_UNIT_TESTS_PASSED\n");
    return 0;
}
