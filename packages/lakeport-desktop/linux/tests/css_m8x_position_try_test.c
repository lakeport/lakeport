/*
 * M8x Unit + End-to-End Layout + Wire Fail-Closed + Live Tailwind v4.3.5 Test Suite
 * CSS Anchor Positioning Level 1 Completion (@position-try --ident & custom fallback rules)
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#include "layout_canonical_fixture.h"

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); } \
} while (0)

static void check_near_fn(const char *file, int line, float got, float exp, float eps, const char *msg) {
    if (isfinite(got) && fabsf(got - exp) <= eps) {
        g_pass++;
    } else {
        g_fail++;
        fprintf(stderr, "FAIL [%s:%d]: %s (got=%.2f, expected=%.2f)\n", file, line, msg, got, exp);
    }
}

#define CHECK_NEAR(got, exp, eps, msg) check_near_fn(__FILE__, __LINE__, (got), (exp), (eps), (msg))

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz < 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.75f;
    out->descent_css_px = fs * 0.25f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    float w = (float)req->text.length * (fs * 0.5f);
    if (isfinite(req->max_width_css_px) && w > req->max_width_css_px) w = req->max_width_css_px;
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = w;
    out->logical_height_css_px = fs;
    out->last_line_width_css_px = w;
    out->lines = 1;
    return LP_NATIVE_READY;
}

static LpTextMeasurer *make_mock_measurer(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
}

static void add_el(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, "", cls ? cls : "");
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i] && doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static bool is_in_host_tree(const LpLayoutNode *root, const LpLayoutNode *target) {
    if (!root || !target) return false;
    if (root == target) return true;
    for (size_t i = 0; i < root->host_child_count; i++) {
        if (is_in_host_tree(root->host_children[i], target)) return true;
    }
    return false;
}

static bool is_rendered(const LpStyledDocument *doc, const LpLayoutNode *target) {
    if (!doc || !target) return false;
    if (is_in_host_tree(doc->root, target)) return true;
    for (size_t i = 0; i < doc->fixed_count; i++) {
        if (is_in_host_tree(doc->fixed_layer[i], target)) return true;
    }
    return false;
}

static uint16_t rd16_le(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static uint32_t rd32_le(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static void wr32_le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

/* Find offset of LP_EXT_FLAG_POSITION_TRY payload inside a valid M8x LPCS buffer */
static size_t find_ext_flags_offset(const uint8_t *buf, size_t len, uint32_t expected_pt_cnt) {
    /* Verify LPCS magic and header flag bit 15 (uint16 flags at offset 6) */
    if (len < 24 || memcmp(buf, "LPCS", 4) != 0) return 0;
    uint16_t flags = rd16_le(buf + 6);
    if ((flags & 0x8000u) == 0) return 0;
    /* Scan backwards for ext_flags == LP_EXT_FLAG_POSITION_TRY (0x10) followed by expected pt_cnt */
    for (size_t i = len - 8; i >= 24; i--) {
        if (rd32_le(buf + i) == LP_EXT_FLAG_POSITION_TRY &&
            rd32_le(buf + i + 4) == expected_pt_cnt) {
            return i;
        }
        if (i == 24) break;
    }
    return 0;
}

static void test_wire_fail_closed(const uint8_t *valid_bytes, size_t valid_len,
                                  const uint8_t *plain_bytes, size_t plain_len) {
    printf("--- [1] Wire format, whitelist & fail-closed validation ---\n");
    LpCssStylesheet plain = {0};
    char err[128] = {0};
    CHECK(lpcss_parse(plain_bytes, plain_len, &plain, err, sizeof(err)), "plain LPCS parses");
    CHECK(plain.position_try_count == 0, "plain LPCS has position_try_count == 0");
    CHECK((rd16_le(plain_bytes + 6) & 0x8000u) == 0, "plain LPCS does not set header flag 0x8000");
    lpcss_stylesheet_free(&plain);

    LpCssStylesheet s = {0};
    CHECK(lpcss_parse(valid_bytes, valid_len, &s, err, sizeof(err)), "valid M8x LPCS parses");
    CHECK(s.position_try_count >= 12, "valid M8x LPCS has all expected @position-try rules");

    /* Check invalid names were dropped by compiler & disallowed properties / !important stripped */
    bool found_bad_name = false;
    bool found_whitelist = false;
    bool wl_has_bad_prop = false;
    bool wl_has_top = false;
    for (uint32_t i = 0; i < s.position_try_count; i++) {
        const LpCssPositionTry *pt = &s.position_tries[i];
        if (strcmp(pt->name, "not-dashed") == 0 || strcmp(pt->name, "--") == 0) found_bad_name = true;
        if (strcmp(pt->name, "--whitelist-check") == 0) {
            found_whitelist = true;
            for (uint16_t d = 0; d < pt->descriptor_count; d++) {
                const char *p = pt->descriptors[d].property;
                if (strcmp(p, "top") == 0) wl_has_top = true;
                if (strcmp(p, "background") == 0 || strcmp(p, "padding") == 0 ||
                    strcmp(p, "box-sizing") == 0 || strcmp(p, "z-index") == 0 ||
                    strcmp(p, "transform") == 0 || strcmp(p, "bottom") == 0 ||
                    strncmp(p, "--", 2) == 0) {
                    wl_has_bad_prop = true;
                }
            }
        }
    }
    CHECK(!found_bad_name, "non-dashed and '--' @position-try names dropped");
    CHECK(found_whitelist, "--whitelist-check rule present");
    CHECK(wl_has_top, "--whitelist-check kept valid 'top' descriptor");
    CHECK(!wl_has_bad_prop, "--whitelist-check stripped disallowed properties and !important");
    uint32_t expected_pt_cnt = s.position_try_count;
    lpcss_stylesheet_free(&s);

    size_t ext_off = find_ext_flags_offset(valid_bytes, valid_len, expected_pt_cnt);
    CHECK(ext_off > 0, "located ext_flags offset in M8x LPCS");
    if (ext_off > 0) {
        /* 1. Unknown ext_flags bit rejected */
        uint8_t *mut = (uint8_t *)malloc(valid_len + 4);
        memcpy(mut, valid_bytes, valid_len);
        wr32_le(mut + ext_off, LP_EXT_FLAG_POSITION_TRY | 0x80000000u);
        LpCssStylesheet bad = {0};
        CHECK(!lpcss_parse(mut, valid_len, &bad, err, sizeof(err)), "unknown ext_flags bit rejected");
        lpcss_stylesheet_free(&bad);

        /* 2. pt_cnt == 0 rejected */
        memcpy(mut, valid_bytes, valid_len);
        wr32_le(mut + ext_off + 4, 0u);
        CHECK(!lpcss_parse(mut, valid_len, &bad, err, sizeof(err)), "pt_cnt == 0 rejected");
        lpcss_stylesheet_free(&bad);

        /* 3. Truncated at pt_cnt */
        CHECK(!lpcss_parse(valid_bytes, ext_off + 6, &bad, err, sizeof(err)), "truncated pt_cnt rejected");
        lpcss_stylesheet_free(&bad);

        /* 4. Truncated inside first rule header */
        CHECK(!lpcss_parse(valid_bytes, ext_off + 20, &bad, err, sizeof(err)), "truncated rule header rejected");
        lpcss_stylesheet_free(&bad);

        /* 5. Non-dashed name index (string index 0 is empty or non-dashed) rejected */
        memcpy(mut, valid_bytes, valid_len);
        wr32_le(mut + ext_off + 8, 0u);
        CHECK(!lpcss_parse(mut, valid_len, &bad, err, sizeof(err)), "non-dashed name string rejected");
        lpcss_stylesheet_free(&bad);

        /* 6. Invalid media flags byte (bit 7) rejected */
        memcpy(mut, valid_bytes, valid_len);
        mut[ext_off + 12] = 0x80u;
        CHECK(!lpcss_parse(mut, valid_len, &bad, err, sizeof(err)), "invalid media flags rejected");
        lpcss_stylesheet_free(&bad);

        /* 7. Trailing bytes rejected */
        memcpy(mut, valid_bytes, valid_len);
        mut[valid_len] = 0xAAu;
        CHECK(!lpcss_parse(mut, valid_len + 1, &bad, err, sizeof(err)), "trailing byte rejected");
        lpcss_stylesheet_free(&bad);

        free(mut);
    }
}

static void test_end_to_end_layout(const LpCssStylesheet *sheet) {
    printf("--- [2] End-to-end @position-try layout semantics ---\n");
    LpTextMeasurer *tm = make_mock_measurer();
    CHECK(tm != NULL, "mock measurer created");
    LpViewMirror m;
    lp_mirror_init(&m);

    add_el(&m, 1, -1, "stage");

    /* C1: Basic @position-try --below fallback on top overflow */
    add_el(&m, 10, 1, "box c1");
    add_el(&m, 11, 10, "anc c1-anc");
    add_el(&m, 12, 10, "pop c1-pop");

    /* C2: Missing rule --nonexistent skipped, valid --fits wins */
    add_el(&m, 20, 1, "box c2");
    add_el(&m, 21, 20, "anc c2-anc");
    add_el(&m, 22, 20, "pop c2-pop");

    /* C3: Combined [--ident flip-inline] and [flip-inline --ident] BOTH orders */
    add_el(&m, 30, 1, "box c3");
    add_el(&m, 31, 30, "anc c3-anc");
    add_el(&m, 32, 30, "pop c3-pop-a");
    add_el(&m, 33, 30, "pop c3-pop-b");

    /* C4: Base position-area preserved unless overridden (keep vs none vs bottom) */
    add_el(&m, 40, 1, "box c4");
    add_el(&m, 41, 40, "anc c4-anc");
    add_el(&m, 42, 40, "pop c4-keep");
    add_el(&m, 43, 40, "pop c4-none");

    /* C5: var(--gap) and var(--pw) inside @position-try resolved against element */
    add_el(&m, 50, 1, "box c5");
    add_el(&m, 51, 50, "anc c5-anc");
    add_el(&m, 52, 50, "pop c5-pop");

    /* C6: Switching position-anchor to --anc-b inside @position-try */
    add_el(&m, 60, 1, "box c6");
    add_el(&m, 61, 60, "anc c6-anc-a");
    add_el(&m, 62, 60, "anc c6-anc-b");
    add_el(&m, 63, 60, "pop c6-pop");

    /* C7: @layer, @media, @supports, case-sensitivity */
    add_el(&m, 70, 1, "box c7");
    add_el(&m, 71, 70, "anc c7-anc");
    add_el(&m, 72, 70, "pop c7-layer");
    add_el(&m, 73, 70, "pop c7-media");
    add_el(&m, 74, 70, "pop c7-sup");
    add_el(&m, 75, 70, "pop c7-case");

    /* C8: Logical properties + shorthands + RTL + anchor-size() inside @position-try */
    add_el(&m, 80, 1, "box c8 rtl");
    add_el(&m, 81, 80, "anc c8-anc");
    add_el(&m, 82, 80, "pop c8-log");
    add_el(&m, 83, 80, "pop c8-asize");

    /* C9: position-try-order: most-width with custom @position-try */
    add_el(&m, 90, 1, "box c9");
    add_el(&m, 91, 90, "anc c9-anc");
    add_el(&m, 92, 90, "pop c9-order");

    /* C10: All fallbacks overflow -> revert to base; position-visibility: no-overflow hides; inherit fallbacks */
    add_el(&m, 100, 1, "box c10");
    add_el(&m, 101, 100, "anc c10-anc");
    add_el(&m, 102, 100, "pop c10-revert");
    add_el(&m, 103, 100, "pop c10-vis-hide");
    add_el(&m, 104, 100, "c10-parent");
    add_el(&m, 105, 104, "pop c10-inherit");

    /* C11: @supports probes */
    add_el(&m, 110, 1, "sup-ok");
    add_el(&m, 111, 1, "sup-no");

    /* Build at viewport 800x600 (wide: @media (min-width: 600px) matches!) */
    LpViewport vp_wide = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, sheet, tm, vp_wide, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "layout build wide viewport READY");

    /* C1: anchor at (20, 10, 40x20). Base tries bottom: anchor(top) with height 30 -> y=-20 (overflows!).
     * @position-try --below sets bottom: auto; top: anchor(bottom); margin-top: 6px; width: 70px -> y = 30+6 = 36, x = 20, w = 70. */
    const LpLayoutNode *n12 = find_node(&doc, 12);
    CHECK(n12 != NULL, "C1 node exists");
    CHECK_NEAR(n12->x, 20.0f, 0.5f, "C1 --below x");
    CHECK_NEAR(n12->y, 36.0f, 0.5f, "C1 --below y");
    CHECK_NEAR(n12->width, 70.0f, 0.5f, "C1 --below width");

    /* C2: base overflows top, --missing skipped, --below-c2 wins -> y = 30 + 4 = 34 */
    const LpLayoutNode *n22 = find_node(&doc, 22);
    CHECK_NEAR(n22->y, 34.0f, 0.5f, "C2 skipped --missing and picked --below-c2");

    /* C3: box 200x120. Anchor at (150, 20, 30x20).
     * --to-right sets bottom: auto; top: anchor(top); left: anchor(right); right: auto; margin-left: 8px; width: 60px -> x = 180+8 = 188, x1 = 248 > 200 (overflows!).
     * Combined with flip-inline (both orders): right: anchor(left); left: auto; margin-right: 8px -> x = 150 - 8 - 60 = 82, y = 20! */
    const LpLayoutNode *n32 = find_node(&doc, 32);
    const LpLayoutNode *n33 = find_node(&doc, 33);
    CHECK_NEAR(n32->x, 82.0f, 0.5f, "C3 [--ident flip-inline] x");
    CHECK_NEAR(n32->y, 20.0f, 0.5f, "C3 [--ident flip-inline] y");
    CHECK_NEAR(n33->x, 82.0f, 0.5f, "C3 [flip-inline --ident] x matches reverse order");
    CHECK_NEAR(n33->y, 20.0f, 0.5f, "C3 [flip-inline --ident] y matches reverse order");

    /* C4: box 200x120. Anchor at (80, 40, 40x20).
     * c4-keep has base position-area: top; width: 40px; height: 50px (overflows top IMCB height 40!).
     * --shrink-h only overrides height: 24px (does NOT override position-area!) -> stays in top area!
     * Top IMCB is y=[0..40], default block align for top is end -> y = 40 - 24 = 16!
     * c4-none has base position-area: top; height: 50px; fallback --clear-pa sets position-area: none; top: anchor(bottom); left: anchor(left); height: 24px -> y = 60, x = 80! */
    const LpLayoutNode *n42 = find_node(&doc, 42);
    const LpLayoutNode *n43 = find_node(&doc, 43);
    CHECK_NEAR(n42->y, 16.0f, 0.5f, "C4 base position-area preserved when not overridden");
    CHECK_NEAR(n42->height, 24.0f, 0.5f, "C4 overridden height applied");
    CHECK_NEAR(n43->x, 80.0f, 0.5f, "C4 position-area: none disables base position-area (x)");
    CHECK_NEAR(n43->y, 60.0f, 0.5f, "C4 position-area: none disables base position-area (y)");

    /* C5: element defines --gap: 12px; --pw: 84px; @position-try --var-below uses var(--gap) & var(--pw).
     * Anchor at (20, 10, 40x20) -> y = 30 + 12 = 42, w = 84. */
    const LpLayoutNode *n52 = find_node(&doc, 52);
    CHECK_NEAR(n52->y, 42.0f, 0.5f, "C5 var(--gap) resolved inside @position-try");
    CHECK_NEAR(n52->width, 84.0f, 0.5f, "C5 var(--pw) resolved inside @position-try");

    /* C6: anc-a at (10, 5, 30x20), anc-b at (110, 60, 40x20).
     * Base uses position-anchor: --c6-a; bottom: anchor(top); height: 30 (overflows!).
     * @position-try --use-anc-b switches position-anchor: --c6-b; bottom: auto; top: anchor(bottom); left: anchor(left) -> x = 110, y = 80! */
    const LpLayoutNode *n63 = find_node(&doc, 63);
    CHECK_NEAR(n63->x, 110.0f, 0.5f, "C6 switched position-anchor to --c6-b (x)");
    CHECK_NEAR(n63->y, 80.0f, 0.5f, "C6 switched position-anchor to --c6-b (y)");

    /* C7: @layer overrides beats @layer base (top: 72px vs 40px); @media (min-width:600px) wins at 800px (top: 84px vs 44px);
     * @supports (display: grid) wins over bogus-prop (top: 66px vs 99px);
     * case-sensitivity: --CaseTest != --casetest (so --CaseTest wins top: 55px, not --casetest top: 90px). */
    const LpLayoutNode *n72 = find_node(&doc, 72);
    const LpLayoutNode *n73 = find_node(&doc, 73);
    const LpLayoutNode *n74 = find_node(&doc, 74);
    const LpLayoutNode *n75 = find_node(&doc, 75);
    CHECK_NEAR(n72->y, 72.0f, 0.5f, "C7 @layer overrides wins over @layer base");
    CHECK_NEAR(n73->y, 84.0f, 0.5f, "C7 @media (min-width: 600px) wins at 800px");
    CHECK_NEAR(n74->y, 66.0f, 0.5f, "C7 @supports (display: grid) wins");
    CHECK_NEAR(n75->y, 55.0f, 0.5f, "C7 dashed-ident is case-sensitive");

    /* C8: box 200x120 with direction: rtl. Anchor at (80, 10, 40x20).
     * --log-rtl sets inset-block: 40px auto; inset-inline: 18px auto; inline-size: 64px; block-size: 22px;
     * (plus invalid atomic shorthand `margin: 10px bogus` which MUST be ignored!).
     * In RTL, inset-inline-start is RIGHT! So right = 18 -> x = 200 - 18 - 64 = 118, y = 40, w = 64, h = 22.
     * --asize sets top: anchor(bottom); bottom: auto; left: anchor(left); width: anchor-size(width); height: calc(anchor-size(height) + 10px)
     * -> x = 80, y = 30, w = 40, h = 30. */
    const LpLayoutNode *n82 = find_node(&doc, 82);
    const LpLayoutNode *n83 = find_node(&doc, 83);
    CHECK_NEAR(n82->x, 118.0f, 0.5f, "C8 RTL inset-inline-start -> right");
    CHECK_NEAR(n82->y, 40.0f, 0.5f, "C8 inset-block-start -> top");
    CHECK_NEAR(n82->width, 64.0f, 0.5f, "C8 inline-size -> width");
    CHECK_NEAR(n82->height, 22.0f, 0.5f, "C8 block-size -> height");
    CHECK_NEAR(n83->x, 80.0f, 0.5f, "C8 anchor-size fallback x");
    CHECK_NEAR(n83->y, 30.0f, 0.5f, "C8 anchor-size fallback y");
    CHECK_NEAR(n83->width, 40.0f, 0.5f, "C8 anchor-size(width) == 40");
    CHECK_NEAR(n83->height, 30.0f, 0.5f, "C8 calc(anchor-size(height) + 10px) == 30");

    /* C9: box 200x120. Anchor at (40, 20, 20x20).
     * Base has position-area: left (IMCB w = 40, fits a 30x20 box!).
     * Fallback --wide-right sets position-area: right (IMCB w = 140, fits!).
     * With position-try-order: most-width, --wide-right (IMCB w=140) beats base (IMCB w=40) -> x = 60! */
    const LpLayoutNode *n92 = find_node(&doc, 92);
    CHECK_NEAR(n92->x, 60.0f, 0.5f, "C9 position-try-order: most-width picks --wide-right");

    /* C10: c10-revert overflows in base (y=-20) AND in --still-bad (y=-40) -> reverts to base (y=-20).
     * c10-vis-hide has position-visibility: no-overflow and overflows -> NOT rendered!
     * c10-inherit inherits position-try-fallbacks: --below from parent c10-parent -> y = 36! */
    const LpLayoutNode *n102 = find_node(&doc, 102);
    const LpLayoutNode *n103 = find_node(&doc, 103);
    const LpLayoutNode *n105 = find_node(&doc, 105);
    CHECK_NEAR(n102->y, -20.0f, 0.5f, "C10 all fallbacks overflow reverts to base");
    CHECK(!is_rendered(&doc, n103), "C10 position-visibility: no-overflow hides overflowing element");
    CHECK_NEAR(n105->y, 36.0f, 0.5f, "C10 position-try-fallbacks: inherit deep-copied & applied");

    /* C11: @supports checks */
    const LpLayoutNode *n110 = find_node(&doc, 110);
    const LpLayoutNode *n111 = find_node(&doc, 111);
    CHECK(n110->style.color == 0xFF16A34Au, "C11 @supports valid position-try-fallbacks / position-try == TRUE");
    CHECK(n111->style.color == 0xFF000000u, "C11 @supports invalid non-dashed / dup-tactic == FALSE");

    lp_styled_doc_free(&doc);

    /* Re-run at narrow viewport 480x600: @media (min-width: 600px) must NOT match (top: 44px)! */
    LpViewport vp_narrow = lp_viewport_make(480.0f, 600.0f, 1.0f, 1.0f, false);
    lp_styled_doc_init(&doc);
    st = lp_styled_doc_build_checked(&doc, &m, sheet, tm, vp_narrow, &inter,
                                     NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "layout build narrow viewport READY");
    const LpLayoutNode *n73_narrow = find_node(&doc, 73);
    CHECK_NEAR(n73_narrow->y, 44.0f, 0.5f, "C7 @media (min-width: 600px) inactive at 480px");
    lp_styled_doc_free(&doc);

    lp_mirror_free(&m);
    lp_measurer_destroy_callbacks(tm);
}

static void test_tailwind_v4(const uint8_t *tw_bytes, size_t tw_len) {
    printf("--- [3] Live minified Tailwind CSS v4.3.5 + @position-try ---\n");
    LpCssStylesheet s = {0};
    char err[128] = {0};
    CHECK(lpcss_parse(tw_bytes, tw_len, &s, err, sizeof(err)), "TW4.3.5 LPCS parses");
    CHECK(s.position_try_count >= 1, "TW4.3.5 preserved @position-try --tw-below");

    LpTextMeasurer *tm = make_mock_measurer();
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "relative w-[200px] h-[120px]");
    add_el(&m, 2, 1, "absolute left-[20px] top-[8px] w-[40px] h-[20px] [anchor-name:--tw-anc]");
    add_el(&m, 3, 1, "absolute w-[80px] h-[30px] [position-anchor:--tw-anc] [bottom:anchor(top)] [left:anchor(left)] [position-try-fallbacks:--tw-below]");

    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &s, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "TW4 layout build READY");

    const LpLayoutNode *pop = find_node(&doc, 3);
    CHECK(pop != NULL, "TW4 popover node exists");
    /* Anchor at (20, 8, 40x20). Base bottom: anchor(top) with h=30 overflows (y=-22).
     * --tw-below puts top: anchor(bottom); bottom: auto; margin-top: 6px; width: 92px -> x=20, y=28+6=34, w=92! */
    CHECK_NEAR(pop->x, 20.0f, 0.5f, "TW4 @position-try --tw-below x");
    CHECK_NEAR(pop->y, 34.0f, 0.5f, "TW4 @position-try --tw-below y");
    CHECK_NEAR(pop->width, 92.0f, 0.5f, "TW4 @position-try --tw-below width");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&s);
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <m8x_cases.lpcss> <m8x_plain.lpcss> <tw4_out.lpcss>\n", argv[0]);
        return 2;
    }
    size_t cases_len = 0, plain_len = 0, tw_len = 0;
    uint8_t *cases_bytes = read_file_bytes(argv[1], &cases_len);
    uint8_t *plain_bytes = read_file_bytes(argv[2], &plain_len);
    uint8_t *tw_bytes = read_file_bytes(argv[3], &tw_len);
    if (!cases_bytes || !plain_bytes || !tw_bytes) {
        fprintf(stderr, "failed to read input .lpcss files\n");
        free(cases_bytes); free(plain_bytes); free(tw_bytes);
        return 2;
    }

    test_wire_fail_closed(cases_bytes, cases_len, plain_bytes, plain_len);

    LpCssStylesheet cases_sheet = {0};
    char err[128] = {0};
    CHECK(lpcss_parse(cases_bytes, cases_len, &cases_sheet, err, sizeof(err)), "parse cases sheet for layout");
    if (cases_sheet.rule_count > 0) {
        test_end_to_end_layout(&cases_sheet);
    }
    lpcss_stylesheet_free(&cases_sheet);

    test_tailwind_v4(tw_bytes, tw_len);

    free(cases_bytes);
    free(plain_bytes);
    free(tw_bytes);

    printf("\n=== M8x Position-Try Suite: %d passed, %d failed ===\n", g_pass, g_fail);
    return (g_fail == 0) ? 0 : 1;
}
