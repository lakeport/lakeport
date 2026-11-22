/* M9d Unit + Layout + Binary .lpcss + Live Tailwind v4.3.5 Verification:
 * - CSS Ruby Layout Level 1:
 *   - display: ruby | block ruby | ruby inline | ruby-base | ruby-text |
 *              ruby-base-container | ruby-text-container + blockification (float / root)
 *   - ruby-position: over | under | alternate | alternate over | over alternate |
 *                    alternate under | under alternate | inter-character
 *   - ruby-align: space-around | start | center | space-between
 *   - ruby-overhang: auto | none
 *   - @supports, cascade, inheritance, var() / IACVT, invalid-literal rejection
 *   - Single-pair & multi-pair inline ruby, explicit rbc + multi-level rtc, spanning rtc,
 *     half-leading absorption, word-spacing distribution, overhang pull (LTR & RTL),
 *     block ruby, writing-mode: vertical-rl & vertical-lr, and live Tailwind v4.3.5
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

#define CHECK_NEAR(actual, expected, eps, msg) do { \
    float _a = (actual), _e = (expected); \
    if (fabsf(_a - _e) <= (eps)) { g_pass++; } \
    else { \
        g_fail++; \
        fprintf(stderr, "FAIL [%s:%d]: %s (got %.3f, expected %.3f, eps %.3f)\n", \
                __FILE__, __LINE__, (msg), (double)_a, (double)_e, (double)(eps)); \
    } \
} while (0)

/* Deterministic Ahem-compatible mock metrics & shaper:
 * - Every UTF-8 codepoint has advance = font_size (1em).
 * - ASCII space adds word_spacing (in px) when style->word_spacing is set.
 * - Ascent = 0.8 * font_size, Descent = 0.2 * font_size (exact Ahem.ttf metrics).
 */
static LpNativeStatus ahem_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.8f;
    out->descent_css_px = fs * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus ahem_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    float ws = req->style ? req->style->word_spacing : 0.0f;
    const char *raw = (const char *)req->text.data;
    size_t rlen = req->text.length;
    float w = 0.0f;
    for (size_t i = 0; i < rlen; ) {
        uint8_t b = (uint8_t)raw[i];
        size_t clen = (b < 0x80) ? 1 : ((b & 0xE0) == 0xC0 ? 2 : ((b & 0xF0) == 0xE0 ? 3 : 4));
        if (i + clen > rlen) clen = rlen - i;
        w += fs;
        if (b == ' ') w += ws;
        i += clen;
    }
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = w;
    out->logical_height_css_px = fs;
    out->last_line_width_css_px = w;
    out->lines = 1;
    return LP_NATIVE_READY;
}

static LpTextMeasurer *make_ahem_measurer(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = ahem_font_metrics;
    cb.measure_text = ahem_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    assert(buf != NULL);
    size_t r = fread(buf, 1, (size_t)n, f);
    fclose(f);
    assert(r == (size_t)n);
    *out_len = (size_t)n;
    return buf;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i] && doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

/* Return absolute (x, y) of a node by summing ancestor x/y offsets */
static void abs_pos(const LpLayoutNode *n, float *ox, float *oy) {
    float x = 0.0f, y = 0.0f;
    for (const LpLayoutNode *p = n; p; p = p->parent) {
        x += p->x;
        y += p->y;
    }
    *ox = x;
    *oy = y;
}

static void build_doc(LpStyledDocument *doc, LpViewMirror *m, const LpCssStylesheet *css,
                      LpTextMeasurer *tm, LpViewport vp) {
    LpInteractionState inter;
    memset(&inter, 0, sizeof(inter));
    inter.hover_id = inter.active_id = inter.focus_id = -1;
    lp_styled_doc_init(doc);
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(doc, m, css, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    assert(st == LP_NATIVE_READY);
}

/* -------------------------------------------------------------------------
 * 1. Cascade, inheritance, @supports, display admission, blockification, IACVT
 * ------------------------------------------------------------------------- */
static void test_cascade_and_supports(const LpCssStylesheet *css, LpTextMeasurer *tm) {
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "root");
    /* Defaults */
    lc_add(&m, LC_CONTAINER, 2, 1, "", "def");
    /* Display variants */
    lc_add(&m, LC_CONTAINER, 3, 1, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 4, 1, "", "d-inline-ruby");
    lc_add(&m, LC_CONTAINER, 5, 1, "", "d-block-ruby");
    lc_add(&m, LC_CONTAINER, 6, 1, "", "d-ruby-block");
    lc_add(&m, LC_CONTAINER, 7, 1, "", "d-rb");
    lc_add(&m, LC_CONTAINER, 8, 1, "", "d-rt");
    lc_add(&m, LC_CONTAINER, 9, 1, "", "d-rbc");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "d-rtc");
    /* Float blockification */
    lc_add(&m, LC_CONTAINER, 11, 1, "", "d-ruby float-left");
    lc_add(&m, LC_CONTAINER, 12, 1, "", "d-rt float-left");
    /* ruby-position values & inheritance */
    lc_add(&m, LC_CONTAINER, 20, 1, "", "rp-under");
    lc_add(&m, LC_CONTAINER, 21, 20, "", "child");
    lc_add(&m, LC_CONTAINER, 22, 1, "", "rp-alt");
    lc_add(&m, LC_CONTAINER, 23, 1, "", "rp-alt-over");
    lc_add(&m, LC_CONTAINER, 24, 1, "", "rp-over-alt");
    lc_add(&m, LC_CONTAINER, 25, 1, "", "rp-alt-under");
    lc_add(&m, LC_CONTAINER, 26, 1, "", "rp-under-alt");
    lc_add(&m, LC_CONTAINER, 27, 1, "", "rp-inter");
    lc_add(&m, LC_CONTAINER, 28, 1, "", "rp-bad");
    /* ruby-align & ruby-overhang + inheritance */
    lc_add(&m, LC_CONTAINER, 30, 1, "", "ra-start ro-none");
    lc_add(&m, LC_CONTAINER, 31, 30, "", "child");
    lc_add(&m, LC_CONTAINER, 32, 1, "", "ra-center");
    lc_add(&m, LC_CONTAINER, 33, 1, "", "ra-between");
    lc_add(&m, LC_CONTAINER, 34, 1, "", "ra-around");
    lc_add(&m, LC_CONTAINER, 35, 1, "", "ra-bad ro-bad");
    /* @supports */
    lc_add(&m, LC_CONTAINER, 40, 1, "", "sup-ok");
    lc_add(&m, LC_CONTAINER, 41, 1, "", "sup-bad");
    /* var() + IACVT */
    lc_add(&m, LC_CONTAINER, 42, 1, "", "var-ok");
    lc_add(&m, LC_CONTAINER, 43, 1, "", "iacvt-box");
    /* HTML root blockification on a separate doc is checked below */

    LpStyledDocument doc;
    build_doc(&doc, &m, css, tm, vp);

    const LpLayoutNode *n2 = find_node(&doc, 2);
    CHECK(n2 && n2->style.ruby_position == LP_RUBY_POS_OVER, "initial ruby-position == over");
    CHECK(n2 && n2->style.ruby_align == LP_RUBY_ALIGN_SPACE_AROUND, "initial ruby-align == space-around");
    CHECK(n2 && n2->style.ruby_overhang == LP_RUBY_OVERHANG_AUTO, "initial ruby-overhang == auto");

    CHECK(find_node(&doc, 3)->style.display == LP_DISP_RUBY, "display: ruby");
    CHECK(find_node(&doc, 4)->style.display == LP_DISP_RUBY, "display: inline ruby");
    CHECK(find_node(&doc, 5)->style.display == LP_DISP_BLOCK_RUBY, "display: block ruby");
    CHECK(find_node(&doc, 6)->style.display == LP_DISP_BLOCK_RUBY, "display: ruby block");
    CHECK(find_node(&doc, 7)->style.display == LP_DISP_RUBY_BASE, "display: ruby-base");
    CHECK(find_node(&doc, 8)->style.display == LP_DISP_RUBY_TEXT, "display: ruby-text");
    CHECK(find_node(&doc, 9)->style.display == LP_DISP_RUBY_BASE_CONTAINER, "display: ruby-base-container");
    CHECK(find_node(&doc, 10)->style.display == LP_DISP_RUBY_TEXT_CONTAINER, "display: ruby-text-container");

    CHECK(find_node(&doc, 11)->style.display == LP_DISP_BLOCK_RUBY, "float blockifies ruby -> block ruby");
    CHECK(find_node(&doc, 12)->style.display == LP_DISP_BLOCK, "float blockifies ruby-text -> block");

    CHECK(find_node(&doc, 20)->style.ruby_position == LP_RUBY_POS_UNDER, "ruby-position: under");
    CHECK(find_node(&doc, 21)->style.ruby_position == LP_RUBY_POS_UNDER, "ruby-position inherits to child");
    CHECK(find_node(&doc, 22)->style.ruby_position == LP_RUBY_POS_ALTERNATE, "ruby-position: alternate");
    CHECK(find_node(&doc, 23)->style.ruby_position == LP_RUBY_POS_ALTERNATE_OVER, "ruby-position: alternate over");
    CHECK(find_node(&doc, 24)->style.ruby_position == LP_RUBY_POS_ALTERNATE_OVER, "ruby-position: over alternate");
    CHECK(find_node(&doc, 25)->style.ruby_position == LP_RUBY_POS_ALTERNATE_UNDER, "ruby-position: alternate under");
    CHECK(find_node(&doc, 26)->style.ruby_position == LP_RUBY_POS_ALTERNATE_UNDER, "ruby-position: under alternate");
    CHECK(find_node(&doc, 27)->style.ruby_position == LP_RUBY_POS_INTER_CHARACTER, "ruby-position: inter-character");
    CHECK(find_node(&doc, 28)->style.ruby_position == LP_RUBY_POS_OVER, "invalid ruby-position rejected -> initial over");

    CHECK(find_node(&doc, 30)->style.ruby_align == LP_RUBY_ALIGN_START, "ruby-align: start");
    CHECK(find_node(&doc, 30)->style.ruby_overhang == LP_RUBY_OVERHANG_NONE, "ruby-overhang: none");
    CHECK(find_node(&doc, 31)->style.ruby_align == LP_RUBY_ALIGN_START, "ruby-align inherits to child");
    CHECK(find_node(&doc, 31)->style.ruby_overhang == LP_RUBY_OVERHANG_NONE, "ruby-overhang inherits to child");
    CHECK(find_node(&doc, 32)->style.ruby_align == LP_RUBY_ALIGN_CENTER, "ruby-align: center");
    CHECK(find_node(&doc, 33)->style.ruby_align == LP_RUBY_ALIGN_SPACE_BETWEEN, "ruby-align: space-between");
    CHECK(find_node(&doc, 34)->style.ruby_align == LP_RUBY_ALIGN_SPACE_AROUND, "ruby-align: space-around");
    CHECK(find_node(&doc, 35)->style.ruby_align == LP_RUBY_ALIGN_SPACE_AROUND, "invalid ruby-align rejected");
    CHECK(find_node(&doc, 35)->style.ruby_overhang == LP_RUBY_OVERHANG_AUTO, "invalid ruby-overhang rejected");

    CHECK_NEAR(find_node(&doc, 40)->style.opacity, 0.5f, 0.01f, "@supports ruby properties true");
    CHECK_NEAR(find_node(&doc, 41)->style.opacity, 1.0f, 0.01f, "@supports invalid ruby properties false");

    CHECK(find_node(&doc, 42)->style.ruby_position == LP_RUBY_POS_UNDER, "var() ruby-position: under");
    CHECK(find_node(&doc, 42)->style.ruby_align == LP_RUBY_ALIGN_CENTER, "var() ruby-align: center");
    CHECK(find_node(&doc, 42)->style.ruby_overhang == LP_RUBY_OVERHANG_NONE, "var() ruby-overhang: none");
    /* IACVT: unresolved var() unsets (inherited -> inherits from parent root which has initial values) */
    CHECK(find_node(&doc, 43)->style.ruby_position == LP_RUBY_POS_OVER, "IACVT ruby-position resets to inherited/initial over");
    CHECK(find_node(&doc, 43)->style.ruby_align == LP_RUBY_ALIGN_SPACE_AROUND, "IACVT ruby-align resets to inherited/initial space-around");
    CHECK(find_node(&doc, 43)->style.ruby_overhang == LP_RUBY_OVERHANG_AUTO, "IACVT ruby-overhang resets to inherited/initial auto");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* -------------------------------------------------------------------------
 * 2. Inline over/under, half-leading absorption, ruby-align 4 modes,
 *    multi-pair, explicit rbc + multi-level rtc (alternate / spanning),
 *    inter-character, block ruby, ruby-overhang: auto vs none, RTL, vertical
 * ------------------------------------------------------------------------- */
static void test_ruby_layout_geometry(const LpCssStylesheet *css, LpTextMeasurer *tm) {
    LpViewport vp = lp_viewport_make(400.0f, 1200.0f, 1.0f, 1.0f, false);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "stage");

    /* T1: Simple inline over: 24px base "BB" (48px), 12px rt "AA" (24px) */
    lc_add(&m, LC_CONTAINER, 100, 1, "", "box lh24");
    lc_add(&m, LC_CONTAINER, 101, 100, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 102, 101, "", "d-rb");
    lc_add(&m, LC_TEXT,      103, 102, "BB", "");
    lc_add(&m, LC_CONTAINER, 104, 101, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      105, 104, "AA", "");

    /* T2: Simple inline under: 24px base "BB", 12px rt "AA" */
    lc_add(&m, LC_CONTAINER, 110, 1, "", "box lh24 rp-under");
    lc_add(&m, LC_CONTAINER, 111, 110, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 112, 111, "", "d-rb");
    lc_add(&m, LC_TEXT,      113, 112, "BB", "");
    lc_add(&m, LC_CONTAINER, 114, 111, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      115, 114, "AA", "");

    /* T3: Half-leading absorption: line-height 60px on 24px text => half_lead = 18px >= 12px rt
     * So line height stays 60px (no extra expansion). */
    lc_add(&m, LC_CONTAINER, 120, 1, "", "box lh60");
    lc_add(&m, LC_CONTAINER, 121, 120, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 122, 121, "", "d-rb");
    lc_add(&m, LC_TEXT,      123, 122, "BB", "");
    lc_add(&m, LC_CONTAINER, 124, 121, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      125, 124, "AA", "");

    /* T4: ruby-align: start / center / space-between / space-around with spaces in rt
     * Base "BBBB" = 96px; rt "A B" = 36px (1 space, extra = 60px).
     *   start:         rt x = 0, word_spacing = 0
     *   center:        rt x = 30, word_spacing = 0
     *   space-between: rt x = 0, word_spacing = 60 -> rt w = 96
     *   space-around:  rt x = 15 (extra/4), word_spacing = 30 (extra/2) -> rt w = 66
     */
    lc_add(&m, LC_CONTAINER, 130, 1, "", "box lh24 ra-start");
    lc_add(&m, LC_CONTAINER, 131, 130, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 132, 131, "", "d-rb");
    lc_add(&m, LC_TEXT,      133, 132, "BBBB", "");
    lc_add(&m, LC_CONTAINER, 134, 131, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      135, 134, "A B", "");

    lc_add(&m, LC_CONTAINER, 140, 1, "", "box lh24 ra-center");
    lc_add(&m, LC_CONTAINER, 141, 140, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 142, 141, "", "d-rb");
    lc_add(&m, LC_TEXT,      143, 142, "BBBB", "");
    lc_add(&m, LC_CONTAINER, 144, 141, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      145, 144, "A B", "");

    lc_add(&m, LC_CONTAINER, 150, 1, "", "box lh24 ra-between");
    lc_add(&m, LC_CONTAINER, 151, 150, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 152, 151, "", "d-rb");
    lc_add(&m, LC_TEXT,      153, 152, "BBBB", "");
    lc_add(&m, LC_CONTAINER, 154, 151, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      155, 154, "A B", "");

    lc_add(&m, LC_CONTAINER, 160, 1, "", "box lh24 ra-around");
    lc_add(&m, LC_CONTAINER, 161, 160, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 162, 161, "", "d-rb");
    lc_add(&m, LC_TEXT,      163, 162, "BBBB", "");
    lc_add(&m, LC_CONTAINER, 164, 161, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      165, 164, "A B", "");

    /* T5: Multi-pair ruby: (B1="B" 24px, RT1="AAA" 36px -> col0=36px) + (B2="BB" 48px, RT2="A" 12px -> col1=48px) => total 84px */
    lc_add(&m, LC_CONTAINER, 170, 1, "", "box lh24");
    lc_add(&m, LC_CONTAINER, 171, 170, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 172, 171, "", "d-rb");
    lc_add(&m, LC_TEXT,      173, 172, "B", "");
    lc_add(&m, LC_CONTAINER, 174, 171, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      175, 174, "AAA", "");
    lc_add(&m, LC_CONTAINER, 176, 171, "", "d-rb");
    lc_add(&m, LC_TEXT,      177, 176, "BB", "");
    lc_add(&m, LC_CONTAINER, 178, 171, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      179, 178, "A", "");

    /* T6: Explicit rbc + 2-level rtc with ruby-position: alternate (level0=over, level1=under)
     * plus a spanning rtc (direct text child spans both bases) */
    lc_add(&m, LC_CONTAINER, 180, 1, "", "box lh24 rp-alt");
    lc_add(&m, LC_CONTAINER, 181, 180, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 182, 181, "", "d-rbc");
    lc_add(&m, LC_CONTAINER, 183, 182, "", "d-rb");
    lc_add(&m, LC_TEXT,      184, 183, "B", "");
    lc_add(&m, LC_CONTAINER, 185, 182, "", "d-rb");
    lc_add(&m, LC_TEXT,      186, 185, "B", "");
    lc_add(&m, LC_CONTAINER, 187, 181, "", "d-rtc rt12");
    lc_add(&m, LC_CONTAINER, 188, 187, "", "d-rt");
    lc_add(&m, LC_TEXT,      189, 188, "O1", "");
    lc_add(&m, LC_CONTAINER, 190, 187, "", "d-rt");
    lc_add(&m, LC_TEXT,      191, 190, "O2", "");
    lc_add(&m, LC_CONTAINER, 192, 181, "", "d-rtc rt12");
    lc_add(&m, LC_TEXT,      193, 192, "SPAN", "");

    /* T7: ruby-overhang: auto vs none (exact Chrome 159 match)
     * X (24px) + <ruby>B (24px)<rt>AAAA (48px)</rt></ruby> + Y (24px)
     * base_left_inset = 12px, overhang cap = 0.5 * 12px = 6px on both sides.
     * auto: X=[0,24], ruby=[18,66], Y=[60,84]
     * none: X=[0,24], ruby=[24,72], Y=[72,96]
     */
    lc_add(&m, LC_CONTAINER, 200, 1, "", "box lh24");
    lc_add(&m, LC_TEXT,      201, 200, "X", "");
    lc_add(&m, LC_CONTAINER, 202, 200, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 203, 202, "", "d-rb");
    lc_add(&m, LC_TEXT,      204, 203, "B", "");
    lc_add(&m, LC_CONTAINER, 205, 202, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      206, 205, "AAAA", "");
    lc_add(&m, LC_TEXT,      207, 200, "Y", "");

    lc_add(&m, LC_CONTAINER, 210, 1, "", "box lh24 ro-none");
    lc_add(&m, LC_TEXT,      211, 210, "X", "");
    lc_add(&m, LC_CONTAINER, 212, 210, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 213, 212, "", "d-rb");
    lc_add(&m, LC_TEXT,      214, 213, "B", "");
    lc_add(&m, LC_CONTAINER, 215, 212, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      216, 215, "AAAA", "");
    lc_add(&m, LC_TEXT,      217, 210, "Y", "");

    /* T8: RTL overhang: auto */
    lc_add(&m, LC_CONTAINER, 220, 1, "", "box lh24 dir-rtl");
    lc_add(&m, LC_TEXT,      221, 220, "X", "");
    lc_add(&m, LC_CONTAINER, 222, 220, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 223, 222, "", "d-rb");
    lc_add(&m, LC_TEXT,      224, 223, "B", "");
    lc_add(&m, LC_CONTAINER, 225, 222, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      226, 225, "AAAA", "");
    lc_add(&m, LC_TEXT,      227, 220, "Y", "");

    /* T9: display: block ruby */
    lc_add(&m, LC_CONTAINER, 230, 1, "", "box lh24");
    lc_add(&m, LC_CONTAINER, 231, 230, "", "d-block-ruby");
    lc_add(&m, LC_CONTAINER, 232, 231, "", "d-rb");
    lc_add(&m, LC_TEXT,      233, 232, "BB", "");
    lc_add(&m, LC_CONTAINER, 234, 231, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      235, 234, "AA", "");

    /* T10: inter-character places annotation to the right of the base */
    lc_add(&m, LC_CONTAINER, 240, 1, "", "box lh24 rp-inter");
    lc_add(&m, LC_CONTAINER, 241, 240, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 242, 241, "", "d-rb");
    lc_add(&m, LC_TEXT,      243, 242, "B", "");
    lc_add(&m, LC_CONTAINER, 244, 241, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      245, 244, "A", "");

    /* T11: writing-mode: vertical-rl (over = physical RIGHT +X, under = physical LEFT -X) */
    lc_add(&m, LC_CONTAINER, 250, 1, "", "vbox wm-vrl");
    lc_add(&m, LC_CONTAINER, 251, 250, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 252, 251, "", "d-rb");
    lc_add(&m, LC_TEXT,      253, 252, "B", "");
    lc_add(&m, LC_CONTAINER, 254, 251, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      255, 254, "A", "");

    lc_add(&m, LC_CONTAINER, 260, 1, "", "vbox wm-vrl rp-under");
    lc_add(&m, LC_CONTAINER, 261, 260, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 262, 261, "", "d-rb");
    lc_add(&m, LC_TEXT,      263, 262, "B", "");
    lc_add(&m, LC_CONTAINER, 264, 261, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      265, 264, "A", "");

    /* T12: writing-mode: vertical-lr (over STILL physical RIGHT +X, under physical LEFT -X) */
    lc_add(&m, LC_CONTAINER, 270, 1, "", "vbox wm-vlr");
    lc_add(&m, LC_CONTAINER, 271, 270, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 272, 271, "", "d-rb");
    lc_add(&m, LC_TEXT,      273, 272, "B", "");
    lc_add(&m, LC_CONTAINER, 274, 271, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      275, 274, "A", "");

    lc_add(&m, LC_CONTAINER, 280, 1, "", "vbox wm-vlr rp-under");
    lc_add(&m, LC_CONTAINER, 281, 280, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 282, 281, "", "d-rb");
    lc_add(&m, LC_TEXT,      283, 282, "B", "");
    lc_add(&m, LC_CONTAINER, 284, 281, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      285, 284, "A", "");

    /* T13: Block-start annotation overhang into preceding margin-bottom: 10px
     * Row 1 (290) has margin-bottom: 10px; Row 2 (295) has 12px over-annotation -> absorbs 10px -> h = 26px */
    lc_add(&m, LC_CONTAINER, 290, 1, "", "box lh24 mb10");
    lc_add(&m, LC_CONTAINER, 291, 290, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 292, 291, "", "d-rb");
    lc_add(&m, LC_TEXT,      293, 292, "B", "");
    lc_add(&m, LC_CONTAINER, 294, 291, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      295, 294, "AA", "");

    lc_add(&m, LC_CONTAINER, 296, 1, "", "box lh24");
    lc_add(&m, LC_CONTAINER, 297, 296, "", "d-ruby");
    lc_add(&m, LC_CONTAINER, 298, 297, "", "d-rb");
    lc_add(&m, LC_TEXT,      299, 298, "B", "");
    lc_add(&m, LC_CONTAINER, 300, 297, "", "d-rt rt12");
    lc_add(&m, LC_TEXT,      301, 300, "AA", "");

    LpStyledDocument doc;
    build_doc(&doc, &m, css, tm, vp);

    /* Check T1: inline over */
    {
        const LpLayoutNode *box = find_node(&doc, 100);
        const LpLayoutNode *rub = find_node(&doc, 101);
        const LpLayoutNode *rb  = find_node(&doc, 102);
        const LpLayoutNode *rt  = find_node(&doc, 104);
        CHECK_NEAR(box->height, 36.0f, 0.25f, "T1 box height = 24 base + 12 over");
        CHECK_NEAR(rub->width, 48.0f, 0.25f, "T1 ruby width = 48");
        CHECK_NEAR(rub->height, 24.0f, 0.25f, "T1 ruby base box height = 24");
        CHECK_NEAR(rub->ruby_over_extra, 12.0f, 0.25f, "T1 ruby_over_extra = 12");
        float rbx, rby, rtx, rty;
        abs_pos(rb, &rbx, &rby);
        abs_pos(rt, &rtx, &rty);
        CHECK_NEAR(rby - rty, 12.0f, 0.25f, "T1 rt placed 12px above rb");
        CHECK_NEAR(rtx - rbx, 12.0f, 0.25f, "T1 rt centered above rb (space-around no spaces -> (48-24)/2=12)");
    }

    /* Check T2: inline under */
    {
        const LpLayoutNode *box = find_node(&doc, 110);
        const LpLayoutNode *rub = find_node(&doc, 111);
        const LpLayoutNode *rb  = find_node(&doc, 112);
        const LpLayoutNode *rt  = find_node(&doc, 114);
        CHECK_NEAR(box->height, 36.0f, 0.25f, "T2 box height = 24 base + 12 under");
        CHECK_NEAR(rub->ruby_under_extra, 12.0f, 0.25f, "T2 ruby_under_extra = 12");
        float rbx, rby, rtx, rty;
        abs_pos(rb, &rbx, &rby);
        abs_pos(rt, &rtx, &rty);
        CHECK_NEAR(rty - rby, 24.0f, 0.25f, "T2 rt placed 24px below rb top (directly under base)");
        CHECK_NEAR(rtx - rbx, 12.0f, 0.25f, "T2 rt centered below rb");
    }

    /* Check T3: half-leading absorption */
    {
        const LpLayoutNode *box = find_node(&doc, 120);
        CHECK_NEAR(box->height, 60.0f, 0.25f, "T3 half-leading (18px) absorbs 12px rt -> line height stays 60px");
    }

    /* Check T4: ruby-align 4 modes with word-spacing distribution */
    {
        const LpLayoutNode *rt_s = find_node(&doc, 134);
        const LpLayoutNode *rt_c = find_node(&doc, 144);
        const LpLayoutNode *rt_b = find_node(&doc, 154);
        const LpLayoutNode *rt_a = find_node(&doc, 164);
        const LpLayoutNode *tx_b = find_node(&doc, 155);
        const LpLayoutNode *tx_a = find_node(&doc, 165);
        CHECK_NEAR(rt_s->x, 0.0f, 0.25f, "T4 start: rt x == 0");
        CHECK_NEAR(rt_s->width, 36.0f, 0.25f, "T4 start: rt w == 36");
        CHECK_NEAR(rt_c->x, 30.0f, 0.25f, "T4 center: rt x == 30");
        CHECK_NEAR(rt_c->width, 36.0f, 0.25f, "T4 center: rt w == 36");
        CHECK_NEAR(rt_b->x, 0.0f, 0.25f, "T4 space-between: rt x == 0");
        CHECK_NEAR(rt_b->width, 96.0f, 0.25f, "T4 space-between: rt expands to 96 via word-spacing");
        CHECK_NEAR(tx_b->style.word_spacing, 60.0f, 0.25f, "T4 space-between: word_spacing == 60px");
        CHECK_NEAR(rt_a->x, 12.0f, 0.25f, "T4 space-around: rt x == 12 (min(extra/4, 1em=12), exact Chrome 159)");
        CHECK_NEAR(rt_a->width, 72.0f, 0.25f, "T4 space-around: rt w == 72 (36 + 36, exact Chrome 159)");
        CHECK_NEAR(tx_a->style.word_spacing, 36.0f, 0.25f, "T4 space-around: word_spacing == 36px (exact Chrome 159)");
    }

    /* Check T5: multi-pair */
    {
        const LpLayoutNode *rub = find_node(&doc, 171);
        const LpLayoutNode *rb1 = find_node(&doc, 172);
        const LpLayoutNode *rt1 = find_node(&doc, 174);
        const LpLayoutNode *rb2 = find_node(&doc, 176);
        const LpLayoutNode *rt2 = find_node(&doc, 178);
        CHECK_NEAR(rub->width, 84.0f, 0.25f, "T5 multi-pair width = 36 + 48 = 84");
        CHECK_NEAR(rb1->x, 6.0f, 0.25f, "T5 base0 centered inside 36px col (x=6)");
        CHECK_NEAR(rt1->x, 0.0f, 0.25f, "T5 rt0 fills 36px col (x=0)");
        CHECK_NEAR(rb2->x, 36.0f, 0.25f, "T5 base1 starts at x=36");
        CHECK_NEAR(rt2->x, 36.0f + 18.0f, 0.25f, "T5 rt1 centered inside 48px col (x=54)");
    }

    /* Check T6: explicit rbc + 2-level rtc (alternate + spanning) */
    {
        const LpLayoutNode *box  = find_node(&doc, 180);
        const LpLayoutNode *rb1  = find_node(&doc, 183);
        const LpLayoutNode *o1   = find_node(&doc, 188);
        const LpLayoutNode *o2   = find_node(&doc, 190);
        const LpLayoutNode *span = find_node(&doc, 192);
        CHECK_NEAR(box->height, 48.0f, 0.25f, "T6 alternate over+under box h = 12 + 24 + 12 = 48");
        float rb1x, rb1y, o1x, o1y, o2x, o2y, spx, spy;
        abs_pos(rb1, &rb1x, &rb1y);
        abs_pos(o1, &o1x, &o1y);
        abs_pos(o2, &o2x, &o2y);
        abs_pos(span, &spx, &spy);
        CHECK_NEAR(rb1y - o1y, 12.0f, 0.25f, "T6 rtc0 (O1) placed 12px over base");
        CHECK(o2x > o1x, "T6 O2 placed to the right of O1");
        CHECK_NEAR(spy - rb1y, 24.0f, 0.25f, "T6 rtc1 (SPAN) placed directly under base");
        CHECK_NEAR(span->width, 48.0f, 0.25f, "T6 spanning rtc spans full 48px width of both bases");
    }

    /* Check T7: ruby-overhang: auto vs none */
    {
        const LpLayoutNode *x_a = find_node(&doc, 201);
        const LpLayoutNode *r_a = find_node(&doc, 202);
        const LpLayoutNode *y_a = find_node(&doc, 207);
        CHECK_NEAR(x_a->x, 0.0f, 0.25f, "T7 auto: X starts at 0");
        CHECK_NEAR(r_a->x, 18.0f, 0.25f, "T7 auto: ruby pulled left by 6px -> x=18 (exact Chrome 159)");
        CHECK_NEAR(y_a->x, 60.0f, 0.25f, "T7 auto: Y pulled left by 6px -> x=60 (exact Chrome 159)");

        const LpLayoutNode *x_n = find_node(&doc, 211);
        const LpLayoutNode *r_n = find_node(&doc, 212);
        const LpLayoutNode *y_n = find_node(&doc, 217);
        CHECK_NEAR(x_n->x, 0.0f, 0.25f, "T7 none: X starts at 0");
        CHECK_NEAR(r_n->x, 24.0f, 0.25f, "T7 none: ruby not pulled -> x=24");
        CHECK_NEAR(y_n->x, 72.0f, 0.25f, "T7 none: Y not pulled -> x=72");
    }

    /* Check T8: RTL overhang: auto (400px box, total width = 24+48+24-12 = 84px) */
    {
        const LpLayoutNode *x_r = find_node(&doc, 221);
        const LpLayoutNode *r_r = find_node(&doc, 222);
        const LpLayoutNode *y_r = find_node(&doc, 227);
        CHECK_NEAR(x_r->x, 400.0f - 24.0f, 0.25f, "T8 RTL: X at right edge (376)");
        CHECK_NEAR(r_r->x, 400.0f - 66.0f, 0.25f, "T8 RTL: ruby overhangs 6px into X (x=334)");
        CHECK_NEAR(y_r->x, 400.0f - 84.0f, 0.25f, "T8 RTL: Y pulled right by 6px (x=316)");
    }

    /* Check T9: display: block ruby */
    {
        const LpLayoutNode *br  = find_node(&doc, 231);
        const LpLayoutNode *rb  = find_node(&doc, 232);
        const LpLayoutNode *rt  = find_node(&doc, 234);
        CHECK_NEAR(br->height, 36.0f, 0.25f, "T9 block ruby total h = 12 over + 24 base = 36");
        float rbx, rby, rtx, rty;
        abs_pos(rb, &rbx, &rby);
        abs_pos(rt, &rtx, &rty);
        CHECK_NEAR(rby - rty, 12.0f, 0.25f, "T9 block ruby rt 12px above rb");
    }

    /* Check T10: inter-character */
    {
        const LpLayoutNode *rub = find_node(&doc, 241);
        const LpLayoutNode *rb  = find_node(&doc, 242);
        const LpLayoutNode *rt  = find_node(&doc, 244);
        CHECK_NEAR(rub->width, 36.0f, 0.25f, "T10 inter-character width = 24 base + 12 rt = 36");
        CHECK_NEAR(rt->x - rb->x, 24.0f, 0.25f, "T10 inter-character rt placed to right of base");
    }

    /* Check T11: vertical-rl (120px wide box)
     * over  -> physical RIGHT (+X): base=[84..108], rt=[108..120]
     * under -> physical LEFT  (-X): base=[96..120], rt=[84..96]
     */
    {
        const LpLayoutNode *box_o = find_node(&doc, 250);
        const LpLayoutNode *rb_o  = find_node(&doc, 252);
        const LpLayoutNode *rt_o  = find_node(&doc, 254);
        float bx, by, rbx, rby, rtx, rty;
        abs_pos(box_o, &bx, &by);
        abs_pos(rb_o, &rbx, &rby);
        abs_pos(rt_o, &rtx, &rty);
        CHECK_NEAR(rbx - bx, 84.0f, 0.25f, "T11 vrl over: base x == 84 (Chrome 159 exact)");
        CHECK_NEAR(rtx - bx, 108.0f, 0.25f, "T11 vrl over: rt x == 108 (physical RIGHT, Chrome 159 exact)");

        const LpLayoutNode *box_u = find_node(&doc, 260);
        const LpLayoutNode *rb_u  = find_node(&doc, 262);
        const LpLayoutNode *rt_u  = find_node(&doc, 264);
        abs_pos(box_u, &bx, &by);
        abs_pos(rb_u, &rbx, &rby);
        abs_pos(rt_u, &rtx, &rty);
        CHECK_NEAR(rbx - bx, 96.0f, 0.25f, "T11 vrl under: base x == 96");
        CHECK_NEAR(rtx - bx, 84.0f, 0.25f, "T11 vrl under: rt x == 84 (physical LEFT)");
    }

    /* Check T12: vertical-lr (120px wide box)
     * over  -> STILL physical RIGHT (+X): base=[0..24], rt=[24..36]
     * under -> physical LEFT  (-X): base=[12..36], rt=[0..12]
     */
    {
        const LpLayoutNode *box_o = find_node(&doc, 270);
        const LpLayoutNode *rb_o  = find_node(&doc, 272);
        const LpLayoutNode *rt_o  = find_node(&doc, 274);
        float bx, by, rbx, rby, rtx, rty;
        abs_pos(box_o, &bx, &by);
        abs_pos(rb_o, &rbx, &rby);
        abs_pos(rt_o, &rtx, &rty);
        CHECK_NEAR(rbx - bx, 0.0f, 0.25f, "T12 vlr over: base x == 0");
        CHECK_NEAR(rtx - bx, 24.0f, 0.25f, "T12 vlr over: rt x == 24 (physical RIGHT)");

        const LpLayoutNode *box_u = find_node(&doc, 280);
        const LpLayoutNode *rb_u  = find_node(&doc, 282);
        const LpLayoutNode *rt_u  = find_node(&doc, 284);
        abs_pos(box_u, &bx, &by);
        abs_pos(rb_u, &rbx, &rby);
        abs_pos(rt_u, &rtx, &rty);
        CHECK_NEAR(rbx - bx, 12.0f, 0.25f, "T12 vlr under: base x == 12 (Chrome 159 exact)");
        CHECK_NEAR(rtx - bx, 0.0f, 0.25f, "T12 vlr under: rt x == 0 (physical LEFT, Chrome 159 exact)");
    }

    /* Check T13: Block-start annotation overhang into preceding margin-bottom: 10px */
    {
        const LpLayoutNode *row1 = find_node(&doc, 290);
        const LpLayoutNode *row2 = find_node(&doc, 296);
        const LpLayoutNode *rt2  = find_node(&doc, 300);
        float r1x, r1y, r2x, r2y, rt2x, rt2y;
        abs_pos(row1, &r1x, &r1y);
        abs_pos(row2, &r2x, &r2y);
        abs_pos(rt2, &rt2x, &rt2y);
        CHECK_NEAR(row1->height, 36.0f, 0.25f, "T13 row1 h = 36");
        CHECK_NEAR(row2->height, 26.0f, 0.25f, "T13 row2 absorbs 10px margin-bottom into 12px over -> h = 26 (Chrome 159 exact)");
        CHECK_NEAR(rt2y - (r1y + row1->height), 0.0f, 0.25f, "T13 row2 rt overhangs 10px up into row1 margin-bottom");
    }

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* -------------------------------------------------------------------------
 * 3. Live Tailwind CSS v4.3.5 M9d arbitrary utilities (0 diagnostics)
 * ------------------------------------------------------------------------- */
static void test_tailwind_v4(const LpCssStylesheet *tw_css, LpTextMeasurer *tm) {
    LpViewport vp = lp_viewport_make(400.0f, 400.0f, 1.0f, 1.0f, false);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "");
    lc_add(&m, LC_CONTAINER, 2, 1, "", "[display:ruby] [ruby-position:under] [ruby-align:space-between] [ruby-overhang:none]");
    lc_add(&m, LC_CONTAINER, 3, 2, "", "[display:ruby-base]");
    lc_add(&m, LC_CONTAINER, 4, 2, "", "[display:ruby-text]");
    lc_add(&m, LC_CONTAINER, 5, 1, "", "[display:block_ruby] [ruby-position:alternate_under]");

    LpStyledDocument doc;
    build_doc(&doc, &m, tw_css, tm, vp);

    const LpLayoutNode *n2 = find_node(&doc, 2);
    const LpLayoutNode *n3 = find_node(&doc, 3);
    const LpLayoutNode *n4 = find_node(&doc, 4);
    const LpLayoutNode *n5 = find_node(&doc, 5);
    CHECK(n2 && n2->style.display == LP_DISP_RUBY, "TW4 [display:ruby]");
    CHECK(n2 && n2->style.ruby_position == LP_RUBY_POS_UNDER, "TW4 [ruby-position:under]");
    CHECK(n2 && n2->style.ruby_align == LP_RUBY_ALIGN_SPACE_BETWEEN, "TW4 [ruby-align:space-between]");
    CHECK(n2 && n2->style.ruby_overhang == LP_RUBY_OVERHANG_NONE, "TW4 [ruby-overhang:none]");
    CHECK(n3 && n3->style.display == LP_DISP_RUBY_BASE, "TW4 [display:ruby-base]");
    CHECK(n4 && n4->style.display == LP_DISP_RUBY_TEXT, "TW4 [display:ruby-text]");
    CHECK(n5 && n5->style.display == LP_DISP_BLOCK_RUBY, "TW4 [display:block_ruby]");
    CHECK(n5 && n5->style.ruby_position == LP_RUBY_POS_ALTERNATE_UNDER, "TW4 [ruby-position:alternate_under]");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <m9d_fixture.lpcss> <tw_m9d.lpcss>\n", argv[0]);
        return 2;
    }

    size_t len1 = 0, len2 = 0;
    uint8_t *buf1 = read_file_all(argv[1], &len1);
    uint8_t *buf2 = read_file_all(argv[2], &len2);
    assert(buf1 && buf2);

    LpCssStylesheet css, tw_css;
    memset(&css, 0, sizeof(css));
    memset(&tw_css, 0, sizeof(tw_css));
    char perr[192] = {0};
    assert(lpcss_parse(buf1, len1, &css, perr, sizeof(perr)));
    assert(lpcss_parse(buf2, len2, &tw_css, perr, sizeof(perr)));
    free(buf1);
    free(buf2);

    LpTextMeasurer *tm = make_ahem_measurer();
    assert(tm);

    test_cascade_and_supports(&css, tm);
    test_ruby_layout_geometry(&css, tm);
    test_tailwind_v4(&tw_css, tm);

    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&css);
    lpcss_stylesheet_free(&tw_css);

    printf("M9d CSS Ruby Layout test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
