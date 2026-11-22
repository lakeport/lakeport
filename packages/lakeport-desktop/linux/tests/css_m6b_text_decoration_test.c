#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../lp_native_pure.h"
#include "../lp2_wire_native.h"
#include "../text_pango_native.h"
#include "../../../../packages/lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

#define CHECK_F(actual, expected, eps, msg) do { \
    float _a = (actual), _e = (expected); \
    if (fabsf(_a - _e) <= (eps)) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s (got %.4f, expected %.4f)\n", __FILE__, __LINE__, msg, _a, _e); } \
} while (0)

static uint8_t *slurp(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return NULL; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    assert(buf != NULL);
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int32_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static void run_unit_suite(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = slurp(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &ss, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "initial-box");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "dec-all-lines");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "dec-overline-only");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "dec-styles-wavy");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "dec-styles-double");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "dec-styles-dotted");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "dec-styles-dashed");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "dec-color-current");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "dec-thick-px");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "dec-thick-pct");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "dec-thick-from-font");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "dec-thick-neg-reject");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "dec-offset-pos");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "dec-offset-neg");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "dec-offset-pct");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "dec-sh-preserves-offset");
    lc_add(&m, LC_CONTAINER, 18, 1, NULL, "dec-sh-reordered");
    lc_add(&m, LC_CONTAINER, 19, 1, NULL, "dec-sh-invalid-atomic");
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "prop-parent");
    lc_add(&m, LC_CONTAINER, 21, 20, NULL, "prop-child-none");
    lc_add(&m, LC_CONTAINER, 22, 20, NULL, "prop-child-add");
    lc_add(&m, LC_CONTAINER, 23, 1, NULL, "shadow-2len-current");
    lc_add(&m, LC_CONTAINER, 24, 1, NULL, "shadow-multi");
    lc_add(&m, LC_CONTAINER, 25, 1, NULL, "shadow-invalid-reject");
    lc_add(&m, LC_CONTAINER, 26, 1, NULL, "shadow-parent");
    lc_add(&m, LC_CONTAINER, 27, 26, NULL, "shadow-child-inherit");
    lc_add(&m, LC_CONTAINER, 28, 26, NULL, "shadow-child-none");
    lc_add(&m, LC_CONTAINER, 29, 1, NULL, "indent-pos");
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "indent-neg");
    lc_add(&m, LC_CONTAINER, 31, 1, NULL, "indent-pct");
    lc_add(&m, LC_CONTAINER, 32, 1, NULL, "indent-calc");
    lc_add(&m, LC_CONTAINER, 33, 29, NULL, "indent-child-inherit");
    lc_add(&m, LC_CONTAINER, 34, 1, NULL, "supports-probe");

    /* Layout impact nodes */
    lc_add(&m, LC_CONTAINER, 40, 1, NULL, "wrap-base");
    lc_add(&m, LC_TEXT,      41, 40, "Alpha Beta Gamma Delta", NULL);
    lc_add(&m, LC_CONTAINER, 42, 1, NULL, "wrap-indent-pos");
    lc_add(&m, LC_TEXT,      43, 42, "Alpha Beta Gamma Delta", NULL);
    lc_add(&m, LC_CONTAINER, 44, 1, NULL, "wrap-indent-neg");
    lc_add(&m, LC_TEXT,      45, 44, "Alpha Beta Gamma Delta", NULL);
    lc_add(&m, LC_CONTAINER, 46, 1, NULL, "single-indent-box");
    lc_add(&m, LC_TEXT,      47, 46, "Hi", NULL);

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 2.0f, 1.0f, false);
    LpNativeFrameRequest req = { .host_epoch = {1, 1, 1}, .mirror = &m, .stylesheet = ss, .viewport = vp, .interaction = &inter };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    /* 1. Initial values */
    const LpLayoutNode *n2 = find_node(doc, 2);
    CHECK(n2->style.text_decoration == 0, "initial text_decoration == 0");
    CHECK(n2->style.decorations_in_effect == 0, "initial decorations_in_effect == 0");
    CHECK(n2->style.text_decoration_style == LP_TDS_SOLID, "initial text_decoration_style == solid");
    CHECK(n2->style.text_decoration_color_is_current == true, "initial text_decoration_color_is_current");
    CHECK(n2->style.text_decoration_color == n2->style.color, "initial text_decoration_color == color");
    CHECK(n2->style.text_decoration_thickness_kind == LP_TDT_AUTO, "initial thickness == auto");
    CHECK(n2->style.text_underline_offset_auto == true, "initial underline_offset == auto");
    CHECK(n2->style.text_shadow_count == 0, "initial text_shadow_count == 0");
    CHECK_F(lp_text_shadow_outset(&n2->style), 0.0f, 0.01f, "initial text_shadow outset == 0");
    CHECK_F(lp_resolve_text_indent(&n2->style, 200.0f), 0.0f, 0.01f, "initial text_indent == 0");

    /* 2. Decoration lines */
    const LpLayoutNode *n3 = find_node(doc, 3);
    CHECK(n3->style.text_decoration == 7, "underline overline line-through == 7");
    CHECK(n3->style.decorations_in_effect == 7, "decorations_in_effect == 7");
    const LpLayoutNode *n4 = find_node(doc, 4);
    CHECK(n4->style.text_decoration == 4, "overline == 4");

    /* 3. Decoration styles */
    CHECK(find_node(doc, 5)->style.text_decoration_style == LP_TDS_WAVY, "style wavy");
    CHECK(find_node(doc, 6)->style.text_decoration_style == LP_TDS_DOUBLE, "style double");
    CHECK(find_node(doc, 7)->style.text_decoration_style == LP_TDS_DOTTED, "style dotted");
    CHECK(find_node(doc, 8)->style.text_decoration_style == LP_TDS_DASHED, "style dashed");

    /* 4. currentcolor re-resolution */
    const LpLayoutNode *n9 = find_node(doc, 9);
    CHECK(n9->style.text_decoration_color_is_current == true, "currentcolor flag preserved");
    CHECK(n9->style.text_decoration_color == 0xFFCC2288u, "currentcolor tracks final color");

    /* 5. Thickness (px, %, from-font, negative reject) */
    const LpLayoutNode *n10 = find_node(doc, 10);
    CHECK(n10->style.text_decoration_thickness_kind == LP_TDT_LENGTH, "thickness 3px kind LENGTH");
    CHECK_F(lp_text_decoration_thickness_px(n10->style.decorations_thickness_kind_in_effect, n10->style.decorations_thickness_in_effect, 20.0f, 1.5f), 3.0f, 0.01f, "thickness 3px");
    const LpLayoutNode *n11 = find_node(doc, 11);
    CHECK(n11->style.text_decoration_thickness_kind == LP_TDT_LENGTH, "thickness 20% kind LENGTH");
    CHECK_F(lp_text_decoration_thickness_px(n11->style.decorations_thickness_kind_in_effect, n11->style.decorations_thickness_in_effect, 20.0f, 1.5f), 4.0f, 0.01f, "thickness 20% of 20px == 4px");
    const LpLayoutNode *n12 = find_node(doc, 12);
    CHECK(n12->style.text_decoration_thickness_kind == LP_TDT_FROM_FONT, "thickness from-font");
    const LpLayoutNode *n13 = find_node(doc, 13);
    CHECK_F(lp_text_decoration_thickness_px(n13->style.decorations_thickness_kind_in_effect, n13->style.decorations_thickness_in_effect, 20.0f, 1.5f), 4.0f, 0.01f, "negative thickness rejected, preserves 4px");

    /* 6. text-underline-offset */
    const LpLayoutNode *n14 = find_node(doc, 14);
    CHECK(!n14->style.text_underline_offset_auto, "offset 6px not auto");
    CHECK_F(lp_text_underline_offset_px(&n14->style, 20.0f, 1.0f), 6.0f, 0.01f, "offset 6px");
    const LpLayoutNode *n15 = find_node(doc, 15);
    CHECK_F(lp_text_underline_offset_px(&n15->style, 20.0f, 1.0f), -3.0f, 0.01f, "negative offset -3px allowed");
    const LpLayoutNode *n16 = find_node(doc, 16);
    CHECK_F(lp_text_underline_offset_px(&n16->style, 20.0f, 1.0f), 5.0f, 0.01f, "offset 25% of 20px == 5px");

    /* 7. Shorthand preserves text-underline-offset & supports any order & rejects invalid atomically */
    const LpLayoutNode *n17 = find_node(doc, 17);
    CHECK(n17->style.text_decoration == 1, "shorthand underline");
    CHECK(n17->style.text_decoration_style == LP_TDS_SOLID, "shorthand resets omitted style to solid");
    CHECK(n17->style.text_decoration_thickness_kind == LP_TDT_AUTO, "shorthand resets omitted thickness to auto");
    CHECK(!n17->style.text_underline_offset_auto, "shorthand MUST NOT reset text-underline-offset");
    CHECK_F(lp_text_underline_offset_px(&n17->style, 20.0f, 1.0f), 7.0f, 0.01f, "offset 7px preserved across shorthand");

    const LpLayoutNode *n18 = find_node(doc, 18);
    CHECK(n18->style.text_decoration == 5, "reordered shorthand underline+overline == 5");
    CHECK(n18->style.text_decoration_style == LP_TDS_WAVY, "reordered shorthand wavy");
    CHECK(n18->style.text_decoration_color == 0xFFEE2244u, "reordered shorthand color");
    CHECK_F(lp_text_decoration_thickness_px(n18->style.decorations_thickness_kind_in_effect, n18->style.decorations_thickness_in_effect, 20.0f, 1.5f), 3.0f, 0.01f, "reordered shorthand thickness 3px");

    const LpLayoutNode *n19 = find_node(doc, 19);
    CHECK(n19->style.text_decoration == 2, "invalid shorthands rejected atomically, preserves line-through");
    CHECK(n19->style.text_decoration_style == LP_TDS_DASHED, "invalid shorthands preserve dashed");
    CHECK(n19->style.text_decoration_color == 0xFF008800u, "invalid shorthands preserve green");

    /* 8. Propagation (decorations_*_in_effect) */
    const LpLayoutNode *n21 = find_node(doc, 21);
    CHECK(n21->style.text_decoration == 0, "child own text_decoration == 0");
    CHECK(n21->style.decorations_in_effect == 1, "child inherits parent underline in effect");
    CHECK(n21->style.decorations_color_in_effect == 0xFFE11D48u, "child inherits parent decoration color");
    CHECK(n21->style.decorations_style_in_effect == LP_TDS_WAVY, "child inherits parent decoration style");
    CHECK_F(lp_text_decoration_thickness_px(n21->style.decorations_thickness_kind_in_effect, n21->style.decorations_thickness_in_effect, 20.0f, 1.5f), 3.0f, 0.01f, "child inherits parent thickness 3px");

    const LpLayoutNode *n22 = find_node(doc, 22);
    CHECK(n22->style.decorations_in_effect == 3, "child adds line-through -> underline|line-through");
    CHECK(n22->style.decorations_color_in_effect == 0xFF2563EBu, "child own decoration color wins");
    CHECK(n22->style.decorations_style_in_effect == LP_TDS_DASHED, "child own decoration style wins");

    /* 9. text-shadow */
    const LpLayoutNode *n23 = find_node(doc, 23);
    CHECK(n23->style.text_shadow_count == 1, "2-len text-shadow count == 1");
    CHECK_F(n23->style.text_shadows[0].offset_x, 2.0f, 0.01f, "shadow0 ox == 2");
    CHECK_F(n23->style.text_shadows[0].offset_y, 3.0f, 0.01f, "shadow0 oy == 3");
    CHECK_F(n23->style.text_shadows[0].blur, 0.0f, 0.01f, "shadow0 blur == 0");
    CHECK(n23->style.text_shadows[0].color == 0xFF2266AAu, "shadow0 omitted color tracks final currentcolor");

    const LpLayoutNode *n24 = find_node(doc, 24);
    CHECK(n24->style.text_shadow_count == 3, "multi-layer text-shadow count == 3");
    CHECK_F(n24->style.text_shadows[0].offset_x, 1.0f, 0.01f, "multi shadow[0] ox");
    CHECK(n24->style.text_shadows[0].color == 0xFFFF0000u, "multi shadow[0] color before lengths");
    CHECK_F(n24->style.text_shadows[1].offset_x, -2.0f, 0.01f, "multi shadow[1] ox");
    CHECK_F(n24->style.text_shadows[1].blur, 4.0f, 0.01f, "multi shadow[1] blur");
    CHECK(n24->style.text_shadows[1].color == 0xFF0000FFu, "multi shadow[1] color after lengths");
    CHECK_F(n24->style.text_shadows[2].blur, 8.0f, 0.01f, "multi shadow[2] blur");
    CHECK(lp_text_shadow_outset(&n24->style) >= 14.0f, "multi shadow outset >= 14px");

    const LpLayoutNode *n25 = find_node(doc, 25);
    CHECK(n25->style.text_shadow_count == 1, "invalid text-shadows (spread, inset, neg blur) rejected");
    CHECK_F(n25->style.text_shadows[0].offset_x, 3.0f, 0.01f, "valid shadow preserved after invalid attempts");

    const LpLayoutNode *n27 = find_node(doc, 27);
    CHECK(n27->style.text_shadow_count == 1, "text-shadow inherited by child");
    CHECK(n27->style.text_shadows[0].color == 0xFF10B981u, "inherited text-shadow color");
    const LpLayoutNode *n28 = find_node(doc, 28);
    CHECK(n28->style.text_shadow_count == 0, "text-shadow: none clears inherited shadow");

    /* 10. text-indent */
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 29)->style, 200.0f), 32.0f, 0.01f, "text-indent: 32px");
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 30)->style, 200.0f), -16.0f, 0.01f, "text-indent: -16px");
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 31)->style, 200.0f), 20.0f, 0.01f, "text-indent: 10% of 200 == 20px");
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 32)->style, 200.0f), 20.0f, 0.01f, "text-indent: calc(10px + 5%) of 200 == 20px");
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 33)->style, 200.0f), 32.0f, 0.01f, "text-indent inherited by child");

    /* 11. @supports */
    const LpLayoutNode *n34 = find_node(doc, 34);
    CHECK_F(n34->style.opacity, 0.75f, 0.01f, "@supports positive M6b probes passed and negative probes rejected");
    CHECK(n34->style.background_color == 0xFF22AA44u, "@supports background probe matched");

    /* 12. Layout impact of text-indent */
    const LpLayoutNode *n40 = find_node(doc, 40);
    const LpLayoutNode *n42 = find_node(doc, 42);
    const LpLayoutNode *n44 = find_node(doc, 44);
    const LpLayoutNode *n47 = find_node(doc, 47);
    CHECK(n42->height > n40->height + 5.0f, "positive text-indent forces extra line wrap");
    CHECK(n44->height <= n40->height, "negative text-indent does not increase height");
    CHECK(n47->width >= 195.0f, "single text child with non-zero text-indent gets full containing-block width");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(ss);
    lp_mirror_free(&m);
}

static void run_tailwind_suite(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = slurp(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &ss, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "underline decoration-wavy decoration-2 decoration-red-500 underline-offset-4");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "overline decoration-double decoration-4 decoration-blue-600/50");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "line-through decoration-dashed decoration-from-font");
    lc_add(&m, LC_CONTAINER, 5, 2, NULL, "no-underline");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "indent-8");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "-indent-4");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "text-shadow-sm");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "text-shadow-lg text-shadow-red-500/50");
    lc_add(&m, LC_CONTAINER, 10, 8, NULL, "text-shadow-none");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "underline -underline-offset-2");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 2.0f, 1.0f, false);
    LpNativeFrameRequest req = { .host_epoch = {1, 1, 1}, .mirror = &m, .stylesheet = ss, .viewport = vp, .interaction = &inter };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    const LpLayoutNode *n2 = find_node(doc, 2);
    CHECK(n2->style.text_decoration == 1, "TW underline");
    CHECK(n2->style.text_decoration_style == LP_TDS_WAVY, "TW decoration-wavy");
    CHECK_F(lp_text_decoration_thickness_px(n2->style.decorations_thickness_kind_in_effect, n2->style.decorations_thickness_in_effect, 16.0f, 1.5f), 2.0f, 0.01f, "TW decoration-2 == 2px");
    CHECK(((n2->style.text_decoration_color >> 16) & 0xFF) > 200, "TW decoration-red-500 high red");
    CHECK_F(lp_text_underline_offset_px(&n2->style, 16.0f, 1.0f), 4.0f, 0.01f, "TW underline-offset-4 == 4px");

    const LpLayoutNode *n3 = find_node(doc, 3);
    CHECK(n3->style.text_decoration == 4, "TW overline");
    CHECK(n3->style.text_decoration_style == LP_TDS_DOUBLE, "TW decoration-double");
    CHECK_F(lp_text_decoration_thickness_px(n3->style.decorations_thickness_kind_in_effect, n3->style.decorations_thickness_in_effect, 16.0f, 1.5f), 4.0f, 0.01f, "TW decoration-4 == 4px");
    uint32_t alpha3 = (n3->style.text_decoration_color >> 24) & 0xFF;
    CHECK(alpha3 >= 120 && alpha3 <= 136, "TW decoration-blue-600/50 ~50% alpha");

    const LpLayoutNode *n4 = find_node(doc, 4);
    CHECK(n4->style.text_decoration == 2, "TW line-through");
    CHECK(n4->style.text_decoration_style == LP_TDS_DASHED, "TW decoration-dashed");
    CHECK(n4->style.text_decoration_thickness_kind == LP_TDT_FROM_FONT, "TW decoration-from-font");

    const LpLayoutNode *n5 = find_node(doc, 5);
    CHECK(n5->style.text_decoration == 0, "TW no-underline sets own text_decoration to 0");
    CHECK(n5->style.decorations_in_effect == 1, "TW no-underline child still inherits parent decorations_in_effect");

    CHECK_F(lp_resolve_text_indent(&find_node(doc, 6)->style, 200.0f), 32.0f, 0.05f, "TW indent-8 == 32px");
    CHECK_F(lp_resolve_text_indent(&find_node(doc, 7)->style, 200.0f), -16.0f, 0.05f, "TW -indent-4 == -16px");

    const LpLayoutNode *n8 = find_node(doc, 8);
    CHECK(n8->style.text_shadow_count == 3, "TW text-shadow-sm has 3 shadow layers");
    CHECK_F(n8->style.text_shadows[2].blur, 2.0f, 0.05f, "TW text-shadow-sm layer 2 blur == 2px");
    CHECK(((n8->style.text_shadows[0].color >> 24) & 0xFF) > 10, "TW text-shadow-sm default alpha > 0");

    const LpLayoutNode *n9 = find_node(doc, 9);
    CHECK(n9->style.text_shadow_count == 3, "TW text-shadow-lg has 3 shadow layers");
    CHECK_F(n9->style.text_shadows[2].blur, 8.0f, 0.05f, "TW text-shadow-lg layer 2 blur == 8px");
    CHECK(((n9->style.text_shadows[0].color >> 16) & 0xFF) > 180, "TW text-shadow-red-500/50 red channel");

    const LpLayoutNode *n10 = find_node(doc, 10);
    CHECK(n10->style.text_shadow_count == 0, "TW text-shadow-none clears inherited text-shadow-sm");

    const LpLayoutNode *n11 = find_node(doc, 11);
    CHECK_F(lp_text_underline_offset_px(&n11->style, 16.0f, 1.0f), -2.0f, 0.05f, "TW -underline-offset-2 == -2px");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(ss);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw_m6b.lpcss]\n", argv[0]);
        return 2;
    }
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(2.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *eng = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    run_unit_suite(eng, argv[1]);
    if (argc >= 3 && argv[2][0]) {
        run_tailwind_suite(eng, argv[2]);
    }

    lp_native_engine_release(eng);
    lp_measurer_destroy(tm);

    printf("CSS M6b text-decoration/text-shadow/text-indent tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
