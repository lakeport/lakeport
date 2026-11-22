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

#define CHECK(cond, msg, ...)                                                      \
    do {                                                                           \
        if (cond) {                                                                \
            g_pass++;                                                              \
        } else {                                                                   \
            g_fail++;                                                              \
            fprintf(stderr, "FAIL [%s:%d]: " msg "\n", __FILE__, __LINE__,         \
                    ##__VA_ARGS__);                                                \
        }                                                                          \
    } while (0)

#define CHECK_F(a, b, eps, msg, ...)                                               \
    CHECK(fabs((double)(a) - (double)(b)) <= (double)(eps),                        \
          msg " (got=%.4f expected=%.4f)", ##__VA_ARGS__, (double)(a), (double)(b))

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

static void test_pure_object_fit_pos(void) {
    float sx = 0, sy = 0, ox = 0, oy = 0;
    /* Image 200x100 into box (10,20, 100x100) — pct is 0..100 matching LpCssLength.pct */
    lp_img_object_fit_pos(LP_OBJ_FIT_FILL, true, 0, 50.0f, false, 0, 50.0f, false,
                          NULL, true, 200, 100, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 0.5f, 0.001f, "fill sx");
    CHECK_F(sy, 1.0f, 0.001f, "fill sy");
    CHECK_F(ox, 10.0f, 0.001f, "fill ox");
    CHECK_F(oy, 20.0f, 0.001f, "fill oy");

    /* contain centered: rendered 100x50 -> oy = 20 + 25 = 45 */
    lp_img_object_fit_pos(LP_OBJ_FIT_CONTAIN, true, 0, 50.0f, false, 0, 50.0f, false,
                          NULL, true, 200, 100, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 0.5f, 0.001f, "contain sx");
    CHECK_F(sy, 0.5f, 0.001f, "contain sy");
    CHECK_F(ox, 10.0f, 0.001f, "contain ox");
    CHECK_F(oy, 45.0f, 0.001f, "contain oy");

    /* contain bottom-right (100% 100%): oy = 20 + 50 = 70 */
    lp_img_object_fit_pos(LP_OBJ_FIT_CONTAIN, true, 0, 100.0f, false, 0, 100.0f, false,
                          NULL, true, 200, 100, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(oy, 70.0f, 0.001f, "contain bottom oy");

    /* cover top-left (0% 0%): rendered 200x100 -> ox = 10, oy = 20 */
    lp_img_object_fit_pos(LP_OBJ_FIT_COVER, true, 0, 0.0f, false, 0, 0.0f, false,
                          NULL, true, 200, 100, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 1.0f, 0.001f, "cover sx");
    CHECK_F(ox, 10.0f, 0.001f, "cover left ox");
    CHECK_F(oy, 20.0f, 0.001f, "cover top oy");

    /* cover right 12px bottom 8px: dw-rw = -100, ox = 10 + (-100 - 12) = -102 */
    lp_img_object_fit_pos(LP_OBJ_FIT_COVER, true, 12.0f, 0.0f, true, 8.0f, 0.0f, true,
                          NULL, true, 200, 100, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(ox, -102.0f, 0.001f, "cover right 12px ox");
    CHECK_F(oy, 12.0f, 0.001f, "cover bottom 8px oy");

    /* none on 40x20 into 100x100 at 25% 75%: ox = 10 + 60*0.25 = 25, oy = 20 + 80*0.75 = 80 */
    lp_img_object_fit_pos(LP_OBJ_FIT_NONE, true, 0, 25.0f, false, 0, 75.0f, false,
                          NULL, true, 40, 20, 10, 20, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 1.0f, 0.001f, "none sx");
    CHECK_F(ox, 25.0f, 0.001f, "none 25%% ox");
    CHECK_F(oy, 80.0f, 0.001f, "none 75%% oy");

    /* scale-down on small 40x20 -> acts like none (sx=1); on large 200x100 -> acts like contain (sx=0.5) */
    lp_img_object_fit_pos(LP_OBJ_FIT_SCALE_DOWN, true, 0, 50.0f, false, 0, 50.0f, false,
                          NULL, true, 40, 20, 0, 0, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 1.0f, 0.001f, "scale-down small sx");
    lp_img_object_fit_pos(LP_OBJ_FIT_SCALE_DOWN, true, 0, 50.0f, false, 0, 50.0f, false,
                          NULL, true, 200, 100, 0, 0, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sx, 0.5f, 0.001f, "scale-down large sx");

    /* CSS object-fit overrides fit attribute */
    lp_img_object_fit_pos(LP_OBJ_FIT_CONTAIN, true, 0, 50.0f, false, 0, 50.0f, false,
                          "fill", true, 200, 100, 0, 0, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sy, 0.5f, 0.001f, "CSS object-fit overrides fit attr");
    /* Unset CSS object-fit falls back to fit attr */
    lp_img_object_fit_pos(LP_OBJ_FIT_FILL, false, 0, 50.0f, false, 0, 50.0f, false,
                          "contain", true, 200, 100, 0, 0, 100, 100, &sx, &sy, &ox, &oy);
    CHECK_F(sy, 0.5f, 0.001f, "unset CSS object-fit falls back to fit attr");
}

static void run_unit_suite(LpNativeEngine *eng, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = slurp(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    LpNativeStatus st = lp_native_stylesheet_parse(buf, len, &ss, &err);
    CHECK(st == LP_NATIVE_READY, "unit.lpcss parse status=%d msg=%s", (int)st, err.message);
    free(buf);
    if (!ss) return;

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");

    /* Grid for place-self + place-items + place-content */
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "ps-grid");
    lc_add(&m, LC_CONTAINER, 11, 10, NULL, "ps-start");
    lc_add(&m, LC_CONTAINER, 12, 10, NULL, "ps-center");
    lc_add(&m, LC_CONTAINER, 13, 10, NULL, "ps-end");
    lc_add(&m, LC_CONTAINER, 14, 10, NULL, "ps-two");
    lc_add(&m, LC_CONTAINER, 15, 10, NULL, "ps-safe");
    lc_add(&m, LC_CONTAINER, 16, 10, NULL, "ps-stretch");

    /* object-fit & object-position */
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "of-contain");
    lc_add(&m, LC_CONTAINER, 21, 1, NULL, "of-cover-tr");
    lc_add(&m, LC_CONTAINER, 22, 1, NULL, "of-none-4tok");
    lc_add(&m, LC_CONTAINER, 23, 1, NULL, "of-scale-down");
    lc_add(&m, LC_CONTAINER, 24, 1, NULL, "of-invalid");

    /* vertical-align inline run */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "va-line");
    lc_add(&m, LC_CONTAINER, 31, 30, NULL, "va-base");
    lc_add(&m, LC_CONTAINER, 32, 30, NULL, "va-top");
    lc_add(&m, LC_CONTAINER, 33, 30, NULL, "va-middle");
    lc_add(&m, LC_CONTAINER, 34, 30, NULL, "va-bottom");
    lc_add(&m, LC_CONTAINER, 35, 30, NULL, "va-super");
    lc_add(&m, LC_CONTAINER, 36, 30, NULL, "va-sub");
    lc_add(&m, LC_CONTAINER, 37, 30, NULL, "va-px-up");
    lc_add(&m, LC_CONTAINER, 38, 30, NULL, "va-px-down");
    lc_add(&m, LC_CONTAINER, 39, 30, NULL, "va-pct");
    lc_add(&m, LC_CONTAINER, 40, 30, NULL, "va-text-top");
    lc_add(&m, LC_CONTAINER, 41, 30, NULL, "va-text-bottom");

    /* Inheritance: accent-color, caret-color, cursor, color-scheme, user-select */
    lc_add(&m, LC_CONTAINER, 50, 1, NULL, "inh-parent");
    lc_add(&m, LC_CONTAINER, 51, 50, NULL, "inh-child");
    lc_add(&m, LC_CONTAINER, 52, 50, NULL, "inh-reset");

    /* Color scheme & light-dark() */
    lc_add(&m, LC_CONTAINER, 60, 1, NULL, "cs-light");
    lc_add(&m, LC_CONTAINER, 61, 1, NULL, "cs-dark");
    lc_add(&m, LC_CONTAINER, 62, 1, NULL, "cs-both");
    lc_add(&m, LC_CONTAINER, 63, 1, NULL, "cs-only-dark");
    lc_add(&m, LC_CONTAINER, 64, 61, NULL, "cs-dark-child");
    lc_add(&m, LC_CONTAINER, 65, 1, NULL, "cs-custom");

    /* Cursors & user-select & @supports */
    lc_add(&m, LC_CONTAINER, 70, 1, NULL, "cur-url-fallback");
    lc_add(&m, LC_CONTAINER, 71, 1, NULL, "cur-none");
    lc_add(&m, LC_CONTAINER, 72, 1, NULL, "us-webkit");
    lc_add(&m, LC_CONTAINER, 73, 1, NULL, "supports-m6d");

    /* Build in LIGHT viewport */
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = ss;
    req.viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrame *frame_l = NULL;
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    st = lp_native_frame_build(eng, &req, &frame_l, &rep, &err);
    CHECK(st == LP_NATIVE_READY && frame_l != NULL, "light frame build: %s", err.message);
    /* Exactly 2 unresolved: the 2 intentional invalid declarations in .of-invalid */
    CHECK(rep.unresolved_css_count == 2, "light unresolved_css_count=%zu (expected 2 for .of-invalid)", rep.unresolved_css_count);
    if (!frame_l) { lp_mirror_free(&m); lp_native_stylesheet_release(ss); return; }

    const LpStyledDocument *doc = lp_native_frame_document(frame_l);

    /* 1. place-self / place-items / place-content + grid geometry */
    const LpLayoutNode *g = find_node(doc, 10);
    const LpLayoutNode *n11 = find_node(doc, 11);
    const LpLayoutNode *n12 = find_node(doc, 12);
    const LpLayoutNode *n13 = find_node(doc, 13);
    const LpLayoutNode *n14 = find_node(doc, 14);
    const LpLayoutNode *n15 = find_node(doc, 15);
    const LpLayoutNode *n16 = find_node(doc, 16);
    CHECK(g && g->style.align_items == LP_ALIGN_CENTER && g->style.justify_items == LP_ALIGN_CENTER,
          "place-items: safe center -> align=center justify=center");
    CHECK(g && g->style.align_content == LP_ALIGN_FLEX_START && g->style.justify_content == LP_ALIGN_CENTER,
          "place-content: start safe center");
    CHECK(n11 && n11->style.align_self == LP_ALIGN_FLEX_START && n11->style.justify_self == LP_ALIGN_FLEX_START, "ps-start");
    CHECK(n12 && n12->style.align_self == LP_ALIGN_CENTER && n12->style.justify_self == LP_ALIGN_CENTER, "ps-center");
    CHECK(n13 && n13->style.align_self == LP_ALIGN_FLEX_END && n13->style.justify_self == LP_ALIGN_FLEX_END, "ps-end");
    CHECK(n14 && n14->style.align_self == LP_ALIGN_FLEX_END && n14->style.justify_self == LP_ALIGN_FLEX_START, "ps-two (end start)");
    CHECK(n15 && n15->style.align_self == LP_ALIGN_CENTER && n15->style.justify_self == LP_ALIGN_FLEX_END, "ps-safe (safe center unsafe end)");
    CHECK(n16 && n16->style.align_self == LP_ALIGN_STRETCH && n16->style.justify_self == LP_ALIGN_STRETCH, "ps-stretch");
    /* Grid cells are 100x80 each, 3 cols x 2 rows, items 40x20 (except stretch): */
    if (n11 && n12 && n13 && n14 && n15 && n16) {
        CHECK_F(n11->x, 0.0f, 0.5f, "ps-start x");
        CHECK_F(n11->y, 0.0f, 0.5f, "ps-start y");
        CHECK_F(n12->x, 100.0f + 30.0f, 0.5f, "ps-center x");
        CHECK_F(n12->y, 30.0f, 0.5f, "ps-center y");
        CHECK_F(n13->x, 200.0f + 60.0f, 0.5f, "ps-end x");
        CHECK_F(n13->y, 60.0f, 0.5f, "ps-end y");
        CHECK_F(n14->x, 0.0f, 0.5f, "ps-two (end start) x");
        CHECK_F(n14->y, 80.0f + 60.0f, 0.5f, "ps-two (end start) y");
        CHECK_F(n15->x, 100.0f + 60.0f, 0.5f, "ps-safe (safe center unsafe end) x");
        CHECK_F(n15->y, 80.0f + 30.0f, 0.5f, "ps-safe (safe center unsafe end) y");
        CHECK_F(n16->width, 100.0f, 0.5f, "ps-stretch width");
        CHECK_F(n16->height, 80.0f, 0.5f, "ps-stretch height");
    }

    /* 2. object-fit & object-position (LpCssLength.pct is 0..100) */
    const LpLayoutNode *n20 = find_node(doc, 20);
    const LpLayoutNode *n21 = find_node(doc, 21);
    const LpLayoutNode *n22 = find_node(doc, 22);
    const LpLayoutNode *n23 = find_node(doc, 23);
    const LpLayoutNode *n24 = find_node(doc, 24);
    CHECK(n20 && n20->style.object_fit_set && n20->style.object_fit == LP_OBJ_FIT_CONTAIN, "of-contain");
    CHECK_F(n20->style.object_position.x.pct, 50.0f, 0.01f, "default object-position x 50%%");
    CHECK_F(n20->style.object_position.y.pct, 50.0f, 0.01f, "default object-position y 50%%");
    CHECK(n21 && n21->style.object_fit == LP_OBJ_FIT_COVER, "of-cover");
    CHECK_F(n21->style.object_position.x.pct, 100.0f, 0.01f, "object-position right top -> x=100%%");
    CHECK_F(n21->style.object_position.y.pct, 0.0f, 0.01f, "object-position right top -> y=0%%");
    CHECK(n22 && n22->style.object_fit == LP_OBJ_FIT_NONE, "of-none");
    CHECK(n22 && n22->style.object_position.from_right && n22->style.object_position.from_bottom, "4-token right 10px bottom 15px");
    CHECK_F(n22->style.object_position.x.px, 10.0f, 0.01f, "4-token x=10px");
    CHECK_F(n22->style.object_position.y.px, 15.0f, 0.01f, "4-token y=15px");
    CHECK(n23 && n23->style.object_fit == LP_OBJ_FIT_SCALE_DOWN, "of-scale-down");
    CHECK_F(n23->style.object_position.x.pct, 25.0f, 0.01f, "25%% 75%% x");
    CHECK_F(n23->style.object_position.y.pct, 75.0f, 0.01f, "25%% 75%% y");
    CHECK(n24 && !n24->style.object_fit_set && n24->style.object_fit == LP_OBJ_FIT_FILL, "invalid object-fit ignored");

    /* 3. vertical-align computed style + actual inline line-box coordinates */
    const LpLayoutNode *n31 = find_node(doc, 31); /* baseline, 20x60 tall anchor */
    const LpLayoutNode *n32 = find_node(doc, 32); /* top, 20x20 */
    const LpLayoutNode *n33 = find_node(doc, 33); /* middle, 20x20 */
    const LpLayoutNode *n34 = find_node(doc, 34); /* bottom, 20x20 */
    const LpLayoutNode *n35 = find_node(doc, 35); /* super, 20x20 */
    const LpLayoutNode *n36 = find_node(doc, 36); /* sub, 20x20 */
    const LpLayoutNode *n37 = find_node(doc, 37); /* +12px, 20x20 */
    const LpLayoutNode *n38 = find_node(doc, 38); /* -10px, 20x20 */
    const LpLayoutNode *n39 = find_node(doc, 39); /* 50%, 20x20 */
    const LpLayoutNode *n40 = find_node(doc, 40); /* text-top, 20x20 */
    const LpLayoutNode *n41 = find_node(doc, 41); /* text-bottom, 20x20 */
    CHECK(n31 && n31->style.vertical_align == LP_VA_BASELINE, "va-base enum");
    CHECK(n32 && n32->style.vertical_align == LP_VA_TOP, "va-top enum");
    CHECK(n33 && n33->style.vertical_align == LP_VA_MIDDLE, "va-middle enum");
    CHECK(n34 && n34->style.vertical_align == LP_VA_BOTTOM, "va-bottom enum");
    CHECK(n35 && n35->style.vertical_align == LP_VA_SUPER, "va-super enum");
    CHECK(n36 && n36->style.vertical_align == LP_VA_SUB, "va-sub enum");
    CHECK(n37 && n37->style.vertical_align == LP_VA_LENGTH && fabs(n37->style.vertical_align_len.px - 12.0f) < 0.01f, "va-px-up");
    CHECK(n38 && n38->style.vertical_align == LP_VA_LENGTH && fabs(n38->style.vertical_align_len.px + 10.0f) < 0.01f, "va-px-down");
    CHECK(n39 && n39->style.vertical_align == LP_VA_LENGTH && fabs(n39->style.vertical_align_len.pct - 50.0f) < 0.01f, "va-pct");
    CHECK(n40 && n40->style.vertical_align == LP_VA_TEXT_TOP, "va-text-top enum");
    CHECK(n41 && n41->style.vertical_align == LP_VA_TEXT_BOTTOM, "va-text-bottom enum");
    if (n31 && n32 && n33 && n34 && n35 && n36 && n37 && n38 && n39 && n40 && n41) {
        /* top is at y=0, bottom is lower than top and baseline, super is higher than sub, +12px is higher than -10px by 22px */
        CHECK_F(n32->y, 0.0f, 0.5f, "va-top at top of line box");
        CHECK(n34->y > n32->y + 30.0f, "va-bottom near bottom (top=%.1f bottom=%.1f)", n32->y, n34->y);
        CHECK(n35->y < n36->y - 4.0f, "va-super higher than va-sub (super=%.1f sub=%.1f)", n35->y, n36->y);
        CHECK_F(n38->y - n37->y, 22.0f, 0.5f, "va -10px minus +12px == 22px");
        CHECK(n39->y < n36->y, "va 50%% raised above sub (pct=%.1f sub=%.1f)", n39->y, n36->y);
        /* CSS 2.2 §10.8.1: 20px box in 16px parent text area (asc=12.8, desc=3.2):
         * text-top aligns top at baseline-12.8; text-bottom aligns bottom at baseline+3.2 -> top = baseline-16.8.
         * Therefore y(text-top) - y(text-bottom) == 20 - 16 == +4.0px! */
        CHECK_F(n40->y - n41->y, 4.0f, 0.5f, "CSS 2.2 text-top/text-bottom exact offset for 20px box in 16px strut");
        CHECK(n33->y > n32->y && n33->y < n34->y, "va-middle between top and bottom (m=%.1f)", n33->y);
    }

    /* 4. Inheritance: accent-color, caret-color, cursor, color-scheme inherit; user-select does NOT */
    const LpLayoutNode *n50 = find_node(doc, 50);
    const LpLayoutNode *n51 = find_node(doc, 51);
    const LpLayoutNode *n52 = find_node(doc, 52);
    if (n50 && n51 && n52) {
        LpColor acc = 0;
        CHECK(n50->style.accent_color_mode == LP_COLOR_MODE_COLOR && lp_style_resolve_accent_color(&n50->style, &acc) && acc == 0xFFE11D48u, "parent accent #e11d48");
        CHECK(n51->style.accent_color_mode == LP_COLOR_MODE_COLOR && lp_style_resolve_accent_color(&n51->style, &acc) && acc == 0xFFE11D48u, "child inherits accent");
        CHECK(n52->style.accent_color_mode == LP_COLOR_MODE_AUTO && !lp_style_resolve_accent_color(&n52->style, &acc), "reset accent initial -> auto");

        CHECK(n50->style.caret_color_mode == LP_COLOR_MODE_COLOR && lp_style_resolve_caret_color(&n50->style) == 0xFF22C55Eu, "parent caret #22c55e");
        CHECK(n51->style.caret_color_mode == LP_COLOR_MODE_COLOR && lp_style_resolve_caret_color(&n51->style) == 0xFF22C55Eu, "child inherits caret");
        CHECK(n52->style.caret_color_mode == LP_COLOR_MODE_AUTO && lp_style_resolve_caret_color(&n52->style) == n52->style.color, "reset caret auto -> currentColor");

        CHECK(n50->style.cursor == LP_CURSOR_POINTER, "parent cursor pointer");
        CHECK(n51->style.cursor == LP_CURSOR_POINTER, "child inherits cursor pointer");
        CHECK(n52->style.cursor == LP_CURSOR_AUTO, "reset cursor initial -> auto");

        CHECK(n50->style.user_select == LP_USER_SELECT_NONE, "parent user-select none");
        CHECK(n51->style.user_select == LP_USER_SELECT_AUTO, "user-select does NOT inherit");

        CHECK((n50->style.color_scheme_flags & LP_COLOR_SCHEME_DARK) != 0, "parent color-scheme dark");
        CHECK((n51->style.color_scheme_flags & LP_COLOR_SCHEME_DARK) != 0, "child inherits color-scheme dark");
        CHECK(n52->style.color_scheme_flags == LP_COLOR_SCHEME_NORMAL, "reset color-scheme initial -> normal");
    }

    /* 5. color-scheme + light-dark() in LIGHT viewport */
    const LpLayoutNode *n60 = find_node(doc, 60);
    const LpLayoutNode *n61 = find_node(doc, 61);
    const LpLayoutNode *n62 = find_node(doc, 62);
    const LpLayoutNode *n63 = find_node(doc, 63);
    const LpLayoutNode *n64 = find_node(doc, 64);
    const LpLayoutNode *n65 = find_node(doc, 65);
    CHECK(n60 && !lp_style_used_color_scheme_is_dark(&n60->style, false) && !lp_style_used_color_scheme_is_dark(&n60->style, true), "cs-light always light");
    CHECK(n61 && lp_style_used_color_scheme_is_dark(&n61->style, false) && lp_style_used_color_scheme_is_dark(&n61->style, true), "cs-dark always dark");
    CHECK(n62 && !lp_style_used_color_scheme_is_dark(&n62->style, false) && lp_style_used_color_scheme_is_dark(&n62->style, true), "cs-both follows viewport");
    CHECK(n63 && (n63->style.color_scheme_flags & LP_COLOR_SCHEME_ONLY) && lp_style_used_color_scheme_is_dark(&n63->style, false), "cs-only-dark");
    CHECK(n60 && n60->style.background_color == 0xFFF1F5F9u, "light-dark() under cs-light picks light #f1f5f9, got 0x%08x", n60 ? n60->style.background_color : 0);
    CHECK(n61 && n61->style.background_color == 0xFF0F172Au, "light-dark() under cs-dark picks dark #0f172a, got 0x%08x", n61 ? n61->style.background_color : 0);
    CHECK(n62 && n62->style.background_color == 0xFFF1F5F9u, "light-dark() under cs-both in light vp picks light, got 0x%08x", n62 ? n62->style.background_color : 0);
    CHECK(n64 && n64->style.background_color == 0xFF0F172Au, "light-dark() under inherited cs-dark picks dark, got 0x%08x", n64 ? n64->style.background_color : 0);
    CHECK(n65 && (n65->style.color_scheme_flags & LP_COLOR_SCHEME_LIGHT), "cs-custom light my-theme accepted");

    /* 6. Cursor url() fallback, none, -webkit-user-select, @supports */
    const LpLayoutNode *n70 = find_node(doc, 70);
    const LpLayoutNode *n71 = find_node(doc, 71);
    const LpLayoutNode *n72 = find_node(doc, 72);
    const LpLayoutNode *n73 = find_node(doc, 73);
    CHECK(n70 && n70->style.cursor == LP_CURSOR_CROSSHAIR && strcmp(lp_cursor_css_name(n70->style.cursor), "crosshair") == 0, "cursor url() fallback -> crosshair");
    CHECK(n71 && n71->style.cursor == LP_CURSOR_NONE && strcmp(lp_cursor_css_name(n71->style.cursor), "none") == 0, "cursor none");
    CHECK(n72 && n72->style.user_select == LP_USER_SELECT_ALL, "-webkit-user-select: all");
    CHECK(n73 && fabs(n73->style.opacity - 0.88f) < 0.01f, "@supports M6d positive & negative probes (got %.2f)", n73 ? n73->style.opacity : -1.0f);

    lp_native_frame_release(frame_l);

    /* Now build in DARK viewport: cs-both must flip light-dark() to dark! */
    req.viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, true);
    LpNativeFrame *frame_d = NULL;
    memset(&rep, 0, sizeof(rep));
    st = lp_native_frame_build(eng, &req, &frame_d, &rep, &err);
    CHECK(st == LP_NATIVE_READY && frame_d != NULL, "dark frame build: %s", err.message);
    if (frame_d) {
        const LpStyledDocument *doc_d = lp_native_frame_document(frame_d);
        const LpLayoutNode *d60 = find_node(doc_d, 60);
        const LpLayoutNode *d61 = find_node(doc_d, 61);
        const LpLayoutNode *d62 = find_node(doc_d, 62);
        CHECK(d60 && d60->style.background_color == 0xFFF1F5F9u, "dark vp: cs-light STILL picks light");
        CHECK(d61 && d61->style.background_color == 0xFF0F172Au, "dark vp: cs-dark picks dark");
        CHECK(d62 && d62->style.background_color == 0xFF0F172Au, "dark vp: cs-both flips light-dark() to dark, got 0x%08x", d62 ? d62->style.background_color : 0);
        lp_native_frame_release(frame_d);
    }

    lp_mirror_free(&m);
    lp_native_stylesheet_release(ss);
}

static void run_tw4_suite(LpNativeEngine *eng, const char *tw_lpcss) {
    if (!tw_lpcss || !*tw_lpcss) return;
    size_t len = 0;
    uint8_t *buf = slurp(tw_lpcss, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *ss = NULL;
    LpNativeError err;
    LpNativeStatus st = lp_native_stylesheet_parse(buf, len, &ss, &err);
    CHECK(st == LP_NATIVE_READY, "tw_m6d.lpcss parse: %s", err.message);
    free(buf);
    if (!ss) return;

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "place-self-center-safe");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL, "place-items-center-safe place-content-center-safe");
    lc_add(&m, LC_CONTAINER, 4, 1, NULL, "object-cover object-top-right");
    lc_add(&m, LC_CONTAINER, 5, 1, NULL, "object-scale-down object-bottom-left");
    lc_add(&m, LC_CONTAINER, 6, 1, NULL, "align-middle");
    lc_add(&m, LC_CONTAINER, 7, 1, NULL, "align-text-bottom");
    lc_add(&m, LC_CONTAINER, 8, 1, NULL, "align-super");
    lc_add(&m, LC_CONTAINER, 9, 1, NULL, "accent-rose-500 caret-emerald-500");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "cursor-grabbing select-none");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "cursor-not-allowed select-all");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "scheme-dark");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "scheme-light-dark");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "scheme-only-light");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "caret-transparent accent-auto");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = ss;
    req.viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    CHECK(st == LP_NATIVE_READY && frame != NULL, "tw_m6d frame build: %s", err.message);
    /* M8a resolved the last 2 Tailwind v4 Preflight declarations (-webkit-text-size-adjust, -webkit-tap-highlight-color); now literally 0 unresolved across all Preflight + M6d utilities */
    CHECK(rep.unresolved_css_count == 0, "tw_m6d unresolved_css_count=%zu (expected 0)", rep.unresolved_css_count);
    if (frame) {
        const LpStyledDocument *doc = lp_native_frame_document(frame);
        const LpLayoutNode *n2 = find_node(doc, 2);
        const LpLayoutNode *n3 = find_node(doc, 3);
        const LpLayoutNode *n4 = find_node(doc, 4);
        const LpLayoutNode *n5 = find_node(doc, 5);
        const LpLayoutNode *n6 = find_node(doc, 6);
        const LpLayoutNode *n7 = find_node(doc, 7);
        const LpLayoutNode *n8 = find_node(doc, 8);
        const LpLayoutNode *n9 = find_node(doc, 9);
        const LpLayoutNode *n10 = find_node(doc, 10);
        const LpLayoutNode *n11 = find_node(doc, 11);
        const LpLayoutNode *n12 = find_node(doc, 12);
        const LpLayoutNode *n13 = find_node(doc, 13);
        const LpLayoutNode *n14 = find_node(doc, 14);
        const LpLayoutNode *n15 = find_node(doc, 15);

        CHECK(n2 && n2->style.align_self == LP_ALIGN_CENTER && n2->style.justify_self == LP_ALIGN_CENTER, "TW place-self-center-safe");
        CHECK(n3 && n3->style.align_items == LP_ALIGN_CENTER && n3->style.justify_items == LP_ALIGN_CENTER &&
              n3->style.align_content == LP_ALIGN_CENTER && n3->style.justify_content == LP_ALIGN_CENTER, "TW place-items/content-center-safe");
        CHECK(n4 && n4->style.object_fit == LP_OBJ_FIT_COVER &&
              fabs(n4->style.object_position.x.pct - 100.0f) < 0.01f && fabs(n4->style.object_position.y.pct) < 0.01f,
              "TW object-cover object-top-right");
        CHECK(n5 && n5->style.object_fit == LP_OBJ_FIT_SCALE_DOWN &&
              fabs(n5->style.object_position.x.pct) < 0.01f && fabs(n5->style.object_position.y.pct - 100.0f) < 0.01f,
              "TW object-scale-down object-bottom-left");
        CHECK(n6 && n6->style.vertical_align == LP_VA_MIDDLE, "TW align-middle");
        CHECK(n7 && n7->style.vertical_align == LP_VA_TEXT_BOTTOM, "TW align-text-bottom");
        CHECK(n8 && n8->style.vertical_align == LP_VA_SUPER, "TW align-super");
        LpColor acc = 0;
        CHECK(n9 && lp_style_resolve_accent_color(&n9->style, &acc) && ((acc >> 16) & 0xFF) > 200,
              "TW accent-rose-500 (got 0x%08x)", acc);
        LpColor car = n9 ? lp_style_resolve_caret_color(&n9->style) : 0;
        CHECK(n9 && n9->style.caret_color_mode == LP_COLOR_MODE_COLOR && ((car >> 8) & 0xFF) > 150,
              "TW caret-emerald-500 (got 0x%08x)", car);
        CHECK(n10 && n10->style.cursor == LP_CURSOR_GRABBING && n10->style.user_select == LP_USER_SELECT_NONE, "TW cursor-grabbing select-none");
        CHECK(n11 && n11->style.cursor == LP_CURSOR_NOT_ALLOWED && n11->style.user_select == LP_USER_SELECT_ALL, "TW cursor-not-allowed select-all");
        CHECK(n12 && (n12->style.color_scheme_flags & LP_COLOR_SCHEME_DARK) && !(n12->style.color_scheme_flags & LP_COLOR_SCHEME_LIGHT), "TW scheme-dark");
        CHECK(n13 && (n13->style.color_scheme_flags & LP_COLOR_SCHEME_LIGHT) && (n13->style.color_scheme_flags & LP_COLOR_SCHEME_DARK), "TW scheme-light-dark");
        CHECK(n14 && (n14->style.color_scheme_flags & LP_COLOR_SCHEME_ONLY) && (n14->style.color_scheme_flags & LP_COLOR_SCHEME_LIGHT), "TW scheme-only-light");
        CHECK(n15 && n15->style.caret_color_mode == LP_COLOR_MODE_COLOR && (n15->style.caret_color >> 24) == 0 &&
              n15->style.accent_color_mode == LP_COLOR_MODE_AUTO, "TW caret-transparent accent-auto");
        lp_native_frame_release(frame);
    }

    lp_mirror_free(&m);
    lp_native_stylesheet_release(ss);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw_m6d.lpcss]\n", argv[0]);
        return 2;
    }
    test_pure_object_fit_pos();

    LpTextMeasurer *meas = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &meas, NULL) == LP_PANGO_READY);
    assert(meas != NULL);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(meas);
    LpNativeError err;
    LpNativeEngine *eng = NULL;
    LpNativeStatus st = lp_native_engine_create(&cb, &eng, &err);
    assert(st == LP_NATIVE_READY && eng != NULL);

    run_unit_suite(eng, argv[1]);
    if (argc >= 3 && argv[2][0]) run_tw4_suite(eng, argv[2]);

    lp_native_engine_release(eng);
    lp_measurer_destroy(meas);

    printf("M6d unit+TW4: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
