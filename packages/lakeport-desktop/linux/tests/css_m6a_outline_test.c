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
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "kw-thin");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "kw-medium");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "kw-thick");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "sh-solid-only");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "sh-reordered");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "sh-preserves-offset");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "sh-invalid-atomic");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "style-hidden-reject");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "style-auto");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "style-double");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "style-groove");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "style-ridge");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "style-inset");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "style-outset");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "neg-width-reject");
    lc_add(&m, LC_CONTAINER, 18, 1, NULL, "neg-offset");
    lc_add(&m, LC_CONTAINER, 19, 1, NULL, "color-currentcolor");
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "color-invert");
    lc_add(&m, LC_CONTAINER, 21, 1, NULL, "inherit-parent");
    lc_add(&m, LC_CONTAINER, 22, 21, NULL, "inherit-child");
    lc_add(&m, LC_CONTAINER, 23, 21, NULL, "unset-child");
    lc_add(&m, LC_CONTAINER, 24, 1, NULL, "supports-probe");
    lc_add(&m, LC_CONTAINER, 25, 1, NULL, "layout-row");
    lc_add(&m, LC_CONTAINER, 26, 25, NULL, "layout-ref");
    lc_add(&m, LC_CONTAINER, 27, 25, NULL, "layout-outlined");
    lc_add(&m, LC_CONTAINER, 28, 25, NULL, "layout-after");
    lc_add(&m, LC_CONTAINER, 29, 1, NULL, "sh-none-zeros-width");
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "calc-outline");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 2.0f, 1.0f, false);
    LpNativeFrameRequest req = { .host_epoch = {1, 1, 1}, .mirror = &m, .stylesheet = ss, .viewport = vp, .interaction = &inter };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    /* 1. Initial values */
    const LpLayoutNode *n2 = find_node(doc, 2);
    CHECK(n2->style.outline_style == LP_OUTLINE_NONE, "initial outline_style == none");
    CHECK_F(n2->style.outline_width, 0.0f, 0.01f, "initial computed outline_width == 0 when style none");
    CHECK(n2->style.outline_color == n2->style.color, "initial outline_color == currentcolor");
    CHECK_F(n2->style.outline_offset, 0.0f, 0.01f, "initial outline_offset == 0");
    CHECK_F(lp_outline_outset(&n2->style), 0.0f, 0.01f, "initial lp_outline_outset == 0");

    /* 2. Keyword widths */
    const LpLayoutNode *n3 = find_node(doc, 3);
    const LpLayoutNode *n4 = find_node(doc, 4);
    const LpLayoutNode *n5 = find_node(doc, 5);
    CHECK_F(n3->style.outline_width, 1.0f, 0.01f, "outline-width: thin == 1px");
    CHECK_F(n4->style.outline_width, 3.0f, 0.01f, "outline-width: medium == 3px");
    CHECK_F(n5->style.outline_width, 5.0f, 0.01f, "outline-width: thick == 5px");

    /* 3. Shorthand: outline: solid -> width 3px, color currentcolor */
    const LpLayoutNode *n6 = find_node(doc, 6);
    CHECK(n6->style.outline_style == LP_OUTLINE_SOLID, "outline: solid -> style solid");
    CHECK_F(n6->style.outline_width, 3.0f, 0.01f, "outline: solid -> medium (3px)");
    CHECK(n6->style.outline_color == 0xFF112233u, "outline: solid -> currentcolor inherits element color");

    /* 4. Reordered 3-token shorthand */
    const LpLayoutNode *n7 = find_node(doc, 7);
    CHECK(n7->style.outline_style == LP_OUTLINE_DASHED, "outline: #ee3344 dashed 4px -> dashed");
    CHECK_F(n7->style.outline_width, 4.0f, 0.01f, "outline: #ee3344 dashed 4px -> 4px");
    CHECK(n7->style.outline_color == 0xFFEE3344u, "outline: #ee3344 dashed 4px -> #ee3344");

    /* 5. Shorthand MUST preserve outline-offset */
    const LpLayoutNode *n8 = find_node(doc, 8);
    CHECK(n8->style.outline_style == LP_OUTLINE_DOTTED, "outline shorthand sets style dotted");
    CHECK_F(n8->style.outline_width, 2.0f, 0.01f, "outline shorthand sets width 2px");
    CHECK_F(n8->style.outline_offset, 7.0f, 0.01f, "outline shorthand preserves prior outline-offset: 7px");
    CHECK_F(lp_outline_outset(&n8->style), 9.0f, 0.01f, "lp_outline_outset == 2 + 7 == 9px");

    /* 6. Invalid shorthand declarations rejected atomically */
    const LpLayoutNode *n9 = find_node(doc, 9);
    CHECK(n9->style.outline_style == LP_OUTLINE_SOLID, "invalid outline shorthands do not clobber prior style");
    CHECK_F(n9->style.outline_width, 2.0f, 0.01f, "invalid outline shorthands do not clobber prior width");
    CHECK(n9->style.outline_color == 0xFF008800u, "invalid outline shorthands do not clobber prior color");

    /* 7. outline-style: hidden strictly rejected */
    const LpLayoutNode *n10 = find_node(doc, 10);
    CHECK(n10->style.outline_style == LP_OUTLINE_DASHED, "outline-style: hidden rejected, keeps dashed");

    /* 8. All style keywords */
    CHECK(find_node(doc, 11)->style.outline_style == LP_OUTLINE_AUTO, "outline-style: auto");
    CHECK(find_node(doc, 12)->style.outline_style == LP_OUTLINE_DOUBLE, "outline-style: double");
    CHECK(find_node(doc, 13)->style.outline_style == LP_OUTLINE_GROOVE, "outline-style: groove");
    CHECK(find_node(doc, 14)->style.outline_style == LP_OUTLINE_RIDGE, "outline-style: ridge");
    CHECK(find_node(doc, 15)->style.outline_style == LP_OUTLINE_INSET, "outline-style: inset");
    CHECK(find_node(doc, 16)->style.outline_style == LP_OUTLINE_OUTSET, "outline-style: outset");

    /* 9. Negative width rejected; negative offset accepted */
    const LpLayoutNode *n17 = find_node(doc, 17);
    CHECK_F(n17->style.outline_width, 4.0f, 0.01f, "outline-width: -3px rejected, keeps 4px");
    const LpLayoutNode *n18 = find_node(doc, 18);
    CHECK_F(n18->style.outline_offset, -6.0f, 0.01f, "outline-offset: -6px accepted");
    CHECK_F(lp_outline_outset(&n18->style), 0.0f, 0.01f, "lp_outline_outset clamped to 0 when width(3)+offset(-6) < 0");

    /* 10. currentcolor & invert */
    const LpLayoutNode *n19 = find_node(doc, 19);
    CHECK(n19->style.outline_color == 0xFFAA22CCu, "outline-color: currentcolor tracks updated color");
    const LpLayoutNode *n20 = find_node(doc, 20);
    CHECK(n20->style.outline_color == 0xFF334455u, "outline-color: invert accepted with currentcolor fallback");

    /* 11. CSS-wide inherit / unset */
    const LpLayoutNode *n22 = find_node(doc, 22);
    CHECK(n22->style.outline_style == LP_OUTLINE_DOUBLE, "outline-style: inherit");
    CHECK_F(n22->style.outline_width, 6.0f, 0.01f, "outline-width: inherit");
    CHECK(n22->style.outline_color == 0xFFDD5500u, "outline-color: inherit");
    CHECK_F(n22->style.outline_offset, 5.0f, 0.01f, "outline-offset: inherit");
    const LpLayoutNode *n23 = find_node(doc, 23);
    CHECK(n23->style.outline_style == LP_OUTLINE_NONE, "outline: unset resets style to none");
    CHECK_F(n23->style.outline_width, 0.0f, 0.01f, "outline: unset resets computed width to 0");
    CHECK_F(n23->style.outline_offset, 0.0f, 0.01f, "outline-offset: unset resets offset to 0");

    /* 12. @supports probes */
    const LpLayoutNode *n24 = find_node(doc, 24);
    CHECK_F(n24->style.opacity, 0.75f, 0.01f, "@supports positive probes passed and negative probes rejected");
    CHECK(n24->style.background_color == 0xFF22AA44u, "@supports rejected outline-style:hidden & outline-width:-2px");

    /* 13. Layout independence */
    const LpLayoutNode *n26 = find_node(doc, 26);
    const LpLayoutNode *n27 = find_node(doc, 27);
    const LpLayoutNode *n28 = find_node(doc, 28);
    CHECK_F(n27->width, n26->width, 0.01f, "outline does not alter element width");
    CHECK_F(n27->height, n26->height, 0.01f, "outline does not alter element height");
    CHECK_F(n27->x, n26->x + n26->width, 0.01f, "outline does not shift outlined element x");
    CHECK_F(n28->x, n27->x + n27->width, 0.01f, "outline does not shift following sibling x");

    /* 14. outline: none zeros computed outline-width */
    const LpLayoutNode *n29 = find_node(doc, 29);
    CHECK(n29->style.outline_style == LP_OUTLINE_NONE, "outline: none -> style none");
    CHECK_F(n29->style.outline_width, 0.0f, 0.01f, "outline: none -> computed width 0");

    /* 15. calc() in outline-width and outline-offset */
    const LpLayoutNode *n30 = find_node(doc, 30);
    CHECK_F(n30->style.outline_width, 6.0f, 0.01f, "outline-width: calc(2px + 0.25rem) == 6px");
    CHECK_F(n30->style.outline_offset, -4.0f, 0.01f, "outline-offset: calc(-8px + 4px) == -4px");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(ss);
    lp_mirror_free(&m);
}

static void run_tw_suite(LpNativeEngine *eng, const char *lpcss_path) {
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
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "outline-2 outline-offset-4 outline-solid outline-red-500");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "outline-4 outline-dashed outline-blue-600 -outline-offset-2");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "outline-2 outline-dotted outline-emerald-500");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "outline-6 outline-double outline-purple-600");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "outline-2 outline-none");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "outline-hidden");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "outline outline-amber-500");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "outline-2 outline-blue-600/50");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 2.0f, 1.0f, false);
    LpNativeFrameRequest req = { .host_epoch = {1, 1, 1}, .mirror = &m, .stylesheet = ss, .viewport = vp, .interaction = &inter };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    const LpLayoutNode *n2 = find_node(doc, 2);
    CHECK(n2->style.outline_style == LP_OUTLINE_SOLID, "TW4 outline-2 outline-solid -> solid");
    CHECK_F(n2->style.outline_width, 2.0f, 0.01f, "TW4 outline-2 -> 2px");
    CHECK_F(n2->style.outline_offset, 4.0f, 0.01f, "TW4 outline-offset-4 -> 4px");
    CHECK((n2->style.outline_color >> 24) == 0xFF && ((n2->style.outline_color >> 16) & 0xFF) > 200, "TW4 outline-red-500 -> opaque red");

    const LpLayoutNode *n3 = find_node(doc, 3);
    CHECK(n3->style.outline_style == LP_OUTLINE_DASHED, "TW4 outline-dashed -> dashed");
    CHECK_F(n3->style.outline_width, 4.0f, 0.01f, "TW4 outline-4 -> 4px");
    CHECK_F(n3->style.outline_offset, -2.0f, 0.01f, "TW4 -outline-offset-2 -> -2px");

    const LpLayoutNode *n4 = find_node(doc, 4);
    CHECK(n4->style.outline_style == LP_OUTLINE_DOTTED, "TW4 outline-dotted -> dotted");
    CHECK_F(n4->style.outline_width, 2.0f, 0.01f, "TW4 outline-2 dotted -> 2px");

    const LpLayoutNode *n5 = find_node(doc, 5);
    CHECK(n5->style.outline_style == LP_OUTLINE_DOUBLE, "TW4 outline-double -> double");
    CHECK_F(n5->style.outline_width, 6.0f, 0.01f, "TW4 outline-6 -> 6px");

    const LpLayoutNode *n6 = find_node(doc, 6);
    CHECK(n6->style.outline_style == LP_OUTLINE_NONE, "TW4 outline-none -> none");
    CHECK_F(n6->style.outline_width, 0.0f, 0.01f, "TW4 outline-none -> computed width 0");

    /* Tailwind v4.3.5: .outline-hidden sets outline-style: none outside @media (forced-colors: active) */
    const LpLayoutNode *n7 = find_node(doc, 7);
    CHECK(n7->style.outline_style == LP_OUTLINE_NONE, "TW4 outline-hidden normal mode -> outline-style: none");
    CHECK_F(n7->style.outline_width, 0.0f, 0.01f, "TW4 outline-hidden normal mode -> computed width 0");

    const LpLayoutNode *n8 = find_node(doc, 8);
    CHECK(n8->style.outline_style == LP_OUTLINE_SOLID, "TW4 bare outline -> solid via @property --tw-outline-style");
    CHECK_F(n8->style.outline_width, 1.0f, 0.01f, "TW4 bare outline -> 1px");

    const LpLayoutNode *n9 = find_node(doc, 9);
    CHECK(n9->style.outline_style == LP_OUTLINE_SOLID, "TW4 outline-2 outline-blue-600/50 -> solid");
    CHECK_F(n9->style.outline_width, 2.0f, 0.01f, "TW4 outline-2 outline-blue-600/50 -> 2px");
    uint8_t n9_a = (uint8_t)(n9->style.outline_color >> 24);
    CHECK(n9_a >= 125 && n9_a <= 130, "TW4 outline-blue-600/50 -> ~50% alpha via color-mix");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(ss);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw4.lpcss]\n", argv[0]);
        return 2;
    }
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(2.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *eng = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    run_unit_suite(eng, argv[1]);
    if (argc >= 3 && argv[2][0] != '\0') {
        run_tw_suite(eng, argv[2]);
    }

    lp_native_engine_release(eng);
    lp_measurer_destroy(tm);
    printf("M6A_OUTLINE_TESTS: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
