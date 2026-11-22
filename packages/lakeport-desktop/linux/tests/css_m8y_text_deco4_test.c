#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <math.h>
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

#define CHECK_F(actual, expected, eps, msg) do { \
    float _a = (actual), _e = (expected); \
    if (isfinite(_a) && fabsf(_a - _e) <= (eps)) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s (got %.4f, expected %.4f)\n", __FILE__, __LINE__, (msg), _a, _e); } \
} while (0)

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    if (fseek(f, 0, SEEK_SET) != 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    if (!buf) { fclose(f); return NULL; }
    size_t nr = fread(buf, 1u, (size_t)sz, f);
    fclose(f);
    buf[nr] = 0;
    *out_len = nr;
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

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i] && doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static const LpComputedStyle *style_of(const LpStyledDocument *doc, int64_t id) {
    const LpLayoutNode *n = find_node(doc, id);
    return n ? &n->style : NULL;
}

static void test_pure_helpers(void) {
    /* 1. lp_text_align_resolve & lp_text_align_effective_last */
    CHECK(lp_text_align_resolve(LP_TA_START, false) == LP_TA_LEFT, "start LTR -> left");
    CHECK(lp_text_align_resolve(LP_TA_START, true) == LP_TA_RIGHT, "start RTL -> right");
    CHECK(lp_text_align_resolve(LP_TA_END, false) == LP_TA_RIGHT, "end LTR -> right");
    CHECK(lp_text_align_resolve(LP_TA_END, true) == LP_TA_LEFT, "end RTL -> left");

    CHECK(lp_text_align_effective_last(LP_TA_JUSTIFY, LP_TAL_AUTO, false) == LP_TA_LEFT, "justify+auto LTR -> left");
    CHECK(lp_text_align_effective_last(LP_TA_JUSTIFY, LP_TAL_AUTO, true) == LP_TA_RIGHT, "justify+auto RTL -> right");
    CHECK(lp_text_align_effective_last(LP_TA_CENTER, LP_TAL_AUTO, false) == LP_TA_CENTER, "center+auto -> center");
    CHECK(lp_text_align_effective_last(LP_TA_LEFT, LP_TAL_RIGHT, false) == LP_TA_RIGHT, "left+right -> right");
    CHECK(lp_text_align_effective_last(LP_TA_LEFT, LP_TAL_END, false) == LP_TA_RIGHT, "left+end LTR -> right");
    CHECK(lp_text_align_effective_last(LP_TA_LEFT, LP_TAL_END, true) == LP_TA_LEFT, "left+end RTL -> left");
    CHECK(lp_text_align_effective_last(LP_TA_LEFT, LP_TAL_JUSTIFY, false) == LP_TA_JUSTIFY, "left+justify -> justify");

    /* 2. lp_text_emphasis_mark_utf8 & should_mark_cp */
    LpComputedStyle cs;
    lp_computed_style_init(&cs);
    CHECK(!lp_text_emphasis_active(&cs), "initial emphasis inactive");
    cs.text_emphasis_shape = LP_TE_SHAPE_AUTO;
    CHECK(lp_text_emphasis_active(&cs), "auto emphasis active");
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x97\x8F") == 0, "auto filled horiz = U+25CF");
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, true), "\xEF\xB9\x85") == 0, "auto filled vert = U+FE45");
    cs.text_emphasis_open = true;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x97\x8B") == 0, "auto open horiz = U+25CB");
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, true), "\xEF\xB9\x86") == 0, "auto open vert = U+FE46");
    cs.text_emphasis_shape = LP_TE_SHAPE_DOT;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x97\xA6") == 0, "open dot = U+25E6");
    cs.text_emphasis_open = false;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x80\xA2") == 0, "filled dot = U+2022");
    cs.text_emphasis_shape = LP_TE_SHAPE_DOUBLE_CIRCLE;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x97\x89") == 0, "filled double-circle = U+25C9");
    cs.text_emphasis_open = true;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x97\x8E") == 0, "open double-circle = U+25CE");
    cs.text_emphasis_shape = LP_TE_SHAPE_TRIANGLE;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x96\xB3") == 0, "open triangle = U+25B3");
    cs.text_emphasis_open = false;
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x96\xB2") == 0, "filled triangle = U+25B2");
    cs.text_emphasis_shape = LP_TE_SHAPE_STRING;
    cs.text_emphasis_str[0] = '\0';
    CHECK(!lp_text_emphasis_active(&cs), "empty string emphasis inactive");
    strcpy(cs.text_emphasis_str, "\xE2\x98\x85");
    CHECK(lp_text_emphasis_active(&cs), "non-empty string emphasis active");
    CHECK(strcmp(lp_text_emphasis_mark_utf8(&cs, false), "\xE2\x98\x85") == 0, "string mark U+2605");

    CHECK(lp_text_emphasis_should_mark_cp('A'), "mark letter A");
    CHECK(lp_text_emphasis_should_mark_cp('5'), "mark digit 5");
    CHECK(lp_text_emphasis_should_mark_cp(0x6F22u), "mark CJK U+6F22");
    CHECK(!lp_text_emphasis_should_mark_cp(' '), "skip space");
    CHECK(!lp_text_emphasis_should_mark_cp('\t'), "skip tab");
    CHECK(!lp_text_emphasis_should_mark_cp(','), "skip ASCII comma");
    CHECK(!lp_text_emphasis_should_mark_cp('!'), "skip ASCII exclamation");
    CHECK(!lp_text_emphasis_should_mark_cp('.'), "skip ASCII period");
    CHECK(!lp_text_emphasis_should_mark_cp(0x3002u), "skip CJK ideographic full stop");
    CHECK(!lp_text_emphasis_should_mark_cp(0x3000u), "skip ideographic space");

    /* 3. lp_text_underline_y_px */
    lp_computed_style_free(&cs);
    lp_computed_style_init(&cs);
    CHECK_F(lp_text_underline_y_px(&cs, 20.0f, 5.0f, 16.0f, 1.0f, 2.5f), 21.0f, 0.01f, "tup auto");
    cs.text_underline_position = LP_TUP_FROM_FONT;
    CHECK_F(lp_text_underline_y_px(&cs, 20.0f, 5.0f, 16.0f, 1.0f, 2.5f), 22.5f, 0.01f, "tup from-font");
    cs.text_underline_position = LP_TUP_UNDER;
    CHECK_F(lp_text_underline_y_px(&cs, 20.0f, 5.0f, 16.0f, 1.0f, 2.5f), 25.0f, 0.01f, "tup under");
    cs.text_underline_offset_auto = false;
    cs.text_underline_offset.kind = LP_LEN_VALUE;
    cs.text_underline_offset.px = 4.0f;
    CHECK_F(lp_text_underline_y_px(&cs, 20.0f, 5.0f, 16.0f, 1.0f, 2.5f), 29.0f, 0.01f, "tup under + offset 4px");
    lp_computed_style_free(&cs);

    /* 4. lp_skip_ink_subtract */
    LpSpan1D skips[4] = {{40.0f, 50.0f}, {10.0f, 20.0f}, {18.0f, 25.0f}, {95.0f, 110.0f}};
    LpSpan1D segs[8];
    size_t nseg = lp_skip_ink_subtract(0.0f, 100.0f, skips, 4u, segs, 8u);
    CHECK(nseg == 3u, "skip-ink produces 3 visible segments");
    if (nseg == 3u) {
        CHECK_F(segs[0].x0, 0.0f, 0.01f, "seg0.x0");
        CHECK_F(segs[0].x1, 10.0f, 0.01f, "seg0.x1");
        CHECK_F(segs[1].x0, 25.0f, 0.01f, "seg1.x0");
        CHECK_F(segs[1].x1, 40.0f, 0.01f, "seg1.x1");
        CHECK_F(segs[2].x0, 50.0f, 0.01f, "seg2.x0");
        CHECK_F(segs[2].x1, 95.0f, 0.01f, "seg2.x1");
    }
    LpSpan1D cover[1] = {{-5.0f, 120.0f}};
    CHECK(lp_skip_ink_subtract(0.0f, 100.0f, cover, 1u, segs, 8u) == 0u, "skip-ink full cover -> 0 segments");
    CHECK(lp_skip_ink_subtract(0.0f, 100.0f, NULL, 0u, segs, 8u) == 1u, "skip-ink 0 skips -> 1 segment");
}

static void test_css_resolution(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load m8y_cases.lpcss");
    if (!bytes) return;

    LpCssStylesheet sheet;
    char err[256] = {0};
    bool ok = lpcss_parse(bytes, len, &sheet, err, sizeof(err));
    free(bytes);
    CHECK(ok, "parse m8y_cases.lpcss");
    if (!ok) return;

    LpTextMeasurer *tm = make_mock_measurer();
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "plain");
    lc_add(&m, LC_CONTAINER, 2, 1, "", "te-dot");
    lc_add(&m, LC_CONTAINER, 3, 1, "", "te-open-circle");
    lc_add(&m, LC_CONTAINER, 4, 1, "", "te-triangle-open");
    lc_add(&m, LC_CONTAINER, 5, 1, "", "te-filled-only");
    lc_add(&m, LC_CONTAINER, 6, 1, "", "te-open-only");
    lc_add(&m, LC_CONTAINER, 7, 1, "", "te-double-circle");
    lc_add(&m, LC_CONTAINER, 8, 1, "", "te-sesame");
    lc_add(&m, LC_CONTAINER, 9, 1, "", "te-str-star");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "te-str-esc");
    lc_add(&m, LC_CONTAINER, 11, 1, "", "te-str-empty");
    lc_add(&m, LC_CONTAINER, 12, 1, "", "te-str-multi");
    lc_add(&m, LC_CONTAINER, 13, 1, "", "te-invalid-fallback");
    lc_add(&m, LC_CONTAINER, 14, 1, "", "te-short-preserve-pos");
    lc_add(&m, LC_CONTAINER, 15, 1, "", "te-short-color-only");
    lc_add(&m, LC_CONTAINER, 16, 1, "", "te-short-style-only");
    lc_add(&m, LC_CONTAINER, 17, 1, "", "te-short-iacvt");
    lc_add(&m, LC_CONTAINER, 18, 1, "", "te-webkit");
    lc_add(&m, LC_CONTAINER, 19, 1, "", "tep-under");
    lc_add(&m, LC_CONTAINER, 20, 1, "", "tep-left-over");
    lc_add(&m, LC_CONTAINER, 21, 1, "", "tep-invalid");
    lc_add(&m, LC_CONTAINER, 22, 1, "", "tup-under");
    lc_add(&m, LC_CONTAINER, 23, 1, "", "tup-from-font-left");
    lc_add(&m, LC_CONTAINER, 24, 1, "", "tup-right-under");
    lc_add(&m, LC_CONTAINER, 25, 1, "", "tup-invalid");
    lc_add(&m, LC_CONTAINER, 26, 1, "", "tdsi-none");
    lc_add(&m, LC_CONTAINER, 27, 1, "", "tdsi-all");
    lc_add(&m, LC_CONTAINER, 28, 1, "", "tdsi-invalid");
    lc_add(&m, LC_CONTAINER, 29, 1, "", "tal-right");
    lc_add(&m, LC_CONTAINER, 30, 1, "", "tal-justify");
    lc_add(&m, LC_CONTAINER, 31, 1, "", "tal-center-var");
    lc_add(&m, LC_CONTAINER, 32, 1, "", "tal-invalid");
    /* Inheritance subtrees */
    lc_add(&m, LC_CONTAINER, 40, 1, "", "inh-parent-curr");
    lc_add(&m, LC_CONTAINER, 41, 40, "", "inh-child-recolor");
    lc_add(&m, LC_CONTAINER, 42, 1, "", "inh-parent-explicit");
    lc_add(&m, LC_CONTAINER, 43, 42, "", "inh-child-recolor");
    lc_add(&m, LC_CONTAINER, 44, 42, "", "inh-child-initial");
    /* @supports */
    lc_add(&m, LC_CONTAINER, 50, 1, "", "sup-ok");
    lc_add(&m, LC_CONTAINER, 51, 1, "", "sup-bad");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "styled doc build READY");

    const LpComputedStyle *cs = style_of(&doc, 1);
    CHECK(cs != NULL, "plain node present");
    if (cs) {
        CHECK(cs->text_align_last == LP_TAL_AUTO, "default text_align_last auto");
        CHECK(cs->text_underline_position == LP_TUP_AUTO, "default text_underline_position auto");
        CHECK(cs->text_decoration_skip_ink == LP_TDSI_AUTO, "default text_decoration_skip_ink auto");
        CHECK(cs->text_emphasis_shape == LP_TE_SHAPE_NONE, "default text_emphasis_shape none");
        CHECK(cs->text_emphasis_open == false, "default text_emphasis_open false");
        CHECK(cs->text_emphasis_color_is_current == true, "default text_emphasis_color_is_current true");
        CHECK(cs->text_emphasis_position == (LP_TE_POS_OVER | LP_TE_POS_RIGHT), "default text_emphasis_position over right");
    }

    cs = style_of(&doc, 2);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_DOT && !cs->text_emphasis_open, "te-dot");
    cs = style_of(&doc, 3);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_CIRCLE && cs->text_emphasis_open, "te-open-circle");
    cs = style_of(&doc, 4);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_TRIANGLE && cs->text_emphasis_open, "te-triangle-open reversed order");
    cs = style_of(&doc, 5);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_AUTO && !cs->text_emphasis_open, "te-filled-only -> AUTO");
    cs = style_of(&doc, 6);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_AUTO && cs->text_emphasis_open, "te-open-only -> AUTO open");
    cs = style_of(&doc, 7);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_DOUBLE_CIRCLE && !cs->text_emphasis_open, "te-double-circle");
    cs = style_of(&doc, 8);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_SESAME && cs->text_emphasis_open, "te-sesame open");
    cs = style_of(&doc, 9);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_STRING && strcmp(cs->text_emphasis_str, "\xE2\x98\x85") == 0, "te-str-star U+2605");
    cs = style_of(&doc, 10);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_STRING && strcmp(cs->text_emphasis_str, "\xE2\x98\x85") == 0, "te-str-esc \\2605");
    cs = style_of(&doc, 11);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_STRING && cs->text_emphasis_str[0] == '\0' && !lp_text_emphasis_active(cs), "te-str-empty");
    cs = style_of(&doc, 12);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_STRING && strcmp(cs->text_emphasis_str, "A") == 0, "te-str-multi truncates to first grapheme");
    cs = style_of(&doc, 13);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_DOT && !cs->text_emphasis_open, "te invalid decls ignored, fallback kept");

    cs = style_of(&doc, 14);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_TRIANGLE && cs->text_emphasis_open, "shorthand sets open triangle");
    CHECK(cs && cs->text_emphasis_color == 0xFFE11D48u && !cs->text_emphasis_color_is_current, "shorthand sets color #e11d48");
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_LEFT), "shorthand preserves text-emphasis-position");

    cs = style_of(&doc, 15);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_NONE, "color-only shorthand resets style to none");
    CHECK(cs && cs->text_emphasis_color == 0xFF2563EBu && !cs->text_emphasis_color_is_current, "color-only shorthand sets color");

    cs = style_of(&doc, 16);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_CIRCLE && cs->text_emphasis_color_is_current, "style-only shorthand resets color to currentColor");

    cs = style_of(&doc, 17);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_NONE && cs->text_emphasis_color_is_current, "IACVT var() resets shorthand longhands to initial");

    cs = style_of(&doc, 18);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_SESAME && !cs->text_emphasis_open, "-webkit-text-emphasis shape");
    CHECK(cs && cs->text_emphasis_color == 0xFF0D9488u, "-webkit-text-emphasis color");
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_LEFT), "-webkit-text-emphasis-position");

    cs = style_of(&doc, 19);
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_RIGHT), "tep-under -> under right");
    cs = style_of(&doc, 20);
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_OVER | LP_TE_POS_LEFT), "tep-left-over -> over left");
    cs = style_of(&doc, 21);
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_LEFT), "tep-invalid keeps fallback under left");

    cs = style_of(&doc, 22);
    CHECK(cs && cs->text_underline_position == LP_TUP_UNDER, "tup-under");
    cs = style_of(&doc, 23);
    CHECK(cs && cs->text_underline_position == (LP_TUP_FROM_FONT | LP_TUP_LEFT), "tup-from-font-left");
    cs = style_of(&doc, 24);
    CHECK(cs && cs->text_underline_position == (LP_TUP_UNDER | LP_TUP_RIGHT), "tup-right-under");
    cs = style_of(&doc, 25);
    CHECK(cs && cs->text_underline_position == LP_TUP_UNDER, "tup-invalid keeps fallback under");

    cs = style_of(&doc, 26);
    CHECK(cs && cs->text_decoration_skip_ink == LP_TDSI_NONE, "tdsi-none");
    cs = style_of(&doc, 27);
    CHECK(cs && cs->text_decoration_skip_ink == LP_TDSI_ALL, "tdsi-all");
    cs = style_of(&doc, 28);
    CHECK(cs && cs->text_decoration_skip_ink == LP_TDSI_NONE, "tdsi-invalid keeps fallback none");

    cs = style_of(&doc, 29);
    CHECK(cs && cs->text_align_last == LP_TAL_RIGHT, "tal-right");
    cs = style_of(&doc, 30);
    CHECK(cs && cs->text_align_last == LP_TAL_JUSTIFY, "tal-justify");
    cs = style_of(&doc, 31);
    CHECK(cs && cs->text_align_last == LP_TAL_CENTER, "tal-center via var()");
    cs = style_of(&doc, 32);
    CHECK(cs && cs->text_align_last == LP_TAL_END, "tal-invalid keeps fallback end");

    /* Inheritance + currentColor dynamic tracking vs explicit color */
    const LpComputedStyle *pcurr = style_of(&doc, 40);
    const LpComputedStyle *ccurr = style_of(&doc, 41);
    CHECK(pcurr && pcurr->text_emphasis_color_is_current && pcurr->text_emphasis_color == 0xFF1D4ED8u, "parent currentColor tracks blue");
    CHECK(ccurr && ccurr->text_emphasis_shape == LP_TE_SHAPE_CIRCLE, "child inherits emphasis shape");
    CHECK(ccurr && ccurr->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_LEFT), "child inherits emphasis position");
    CHECK(ccurr && ccurr->text_underline_position == LP_TUP_UNDER, "child inherits underline-position");
    CHECK(ccurr && ccurr->text_decoration_skip_ink == LP_TDSI_NONE, "child inherits skip-ink");
    CHECK(ccurr && ccurr->text_align_last == LP_TAL_RIGHT, "child inherits text-align-last");
    CHECK(ccurr && ccurr->text_emphasis_color_is_current && ccurr->text_emphasis_color == 0xFF059669u,
          "child with new color updates inherited currentColor emphasis color");

    const LpComputedStyle *cexp = style_of(&doc, 43);
    CHECK(cexp && !cexp->text_emphasis_color_is_current && cexp->text_emphasis_color == 0xFFDC2626u,
          "child keeps inherited explicit emphasis color even when color changes");

    const LpComputedStyle *cinit = style_of(&doc, 44);
    CHECK(cinit &&
          cinit->text_emphasis_shape == LP_TE_SHAPE_NONE &&
          cinit->text_emphasis_color_is_current &&
          cinit->text_emphasis_position == (LP_TE_POS_OVER | LP_TE_POS_RIGHT) &&
          cinit->text_underline_position == LP_TUP_AUTO &&
          cinit->text_decoration_skip_ink == LP_TDSI_AUTO &&
          cinit->text_align_last == LP_TAL_AUTO,
          "initial resets all 6 longhands");

    /* @supports probes */
    cs = style_of(&doc, 50);
    CHECK(cs && cs->opacity > 0.49f && cs->opacity < 0.51f, "@supports positive M8y grammar");
    cs = style_of(&doc, 51);
    CHECK(cs && cs->opacity > 0.99f, "@supports rejects invalid M8y values");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&sheet);
}

static void test_tw4(const char *tw4_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(tw4_lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load tw4_out.lpcss");
    if (!bytes) return;

    LpCssStylesheet sheet;
    char err[256] = {0};
    bool ok = lpcss_parse(bytes, len, &sheet, err, sizeof(err));
    free(bytes);
    CHECK(ok, "parse live Tailwind v4.3.5 M8y lpcss");
    if (!ok) return;

    LpTextMeasurer *tm = make_mock_measurer();
    LpViewport vp = lp_viewport_make(1280.0f, 960.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "",
           "[text-emphasis:filled_circle_#e11d48] [text-emphasis-position:under_right] "
           "[text-underline-position:under] [text-decoration-skip-ink:none] [text-align-last:right]");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "TW4 styled doc READY");
    const LpComputedStyle *cs = style_of(&doc, 1);
    CHECK(cs && cs->text_emphasis_shape == LP_TE_SHAPE_CIRCLE && !cs->text_emphasis_open, "TW4 text-emphasis shape");
    CHECK(cs && cs->text_emphasis_color == 0xFFE11D48u && !cs->text_emphasis_color_is_current, "TW4 text-emphasis color");
    CHECK(cs && cs->text_emphasis_position == (LP_TE_POS_UNDER | LP_TE_POS_RIGHT), "TW4 text-emphasis-position");
    CHECK(cs && cs->text_underline_position == LP_TUP_UNDER, "TW4 text-underline-position");
    CHECK(cs && cs->text_decoration_skip_ink == LP_TDSI_NONE, "TW4 text-decoration-skip-ink");
    CHECK(cs && cs->text_align_last == LP_TAL_RIGHT, "TW4 text-align-last");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&sheet);
}

static void test_inline_layout_tal(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(lpcss_path, &len);
    if (!bytes) return;
    LpCssStylesheet sheet;
    char err[256] = {0};
    if (!lpcss_parse(bytes, len, &sheet, err, sizeof(err))) { free(bytes); return; }
    free(bytes);

    LpTextMeasurer *tm = make_mock_measurer();
    CHECK(tm != NULL, "mock measurer created");
    LpViewport vp = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "tal-layout-box");
    lc_add(&m, LC_CONTAINER, 2, 1, "", "tal-chip-a");
    lc_add(&m, LC_CONTAINER, 3, 1, "", "tal-chip-b");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "tal inline-block layout READY");
    const LpLayoutNode *c0 = find_node(&doc, 2);
    const LpLayoutNode *c1 = find_node(&doc, 3);
    CHECK(c0 != NULL && c1 != NULL, "tal inline-block nodes present");
    if (c0 && c1) {
        CHECK_F(c0->x, 0.0f, 0.5f, "line 1 chip stays left (x=0)");
        CHECK_F(c1->x, 80.0f, 0.5f, "last line chip aligns right (x=80)");
    }
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);

    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "tal-layout-box");
    lc_add(&m, LC_TEXT, 2, 1, "Short", "");

    lp_styled_doc_init(&doc);
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                     NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "tal single-text layout READY");
    const LpLayoutNode *tn = find_node(&doc, 2);
    CHECK(tn != NULL, "single text node present");
    if (tn) {
        CHECK_F(tn->width, 200.0f, 0.5f, "single text node width expands to container width for text-align-last");
    }
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);

    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&sheet);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <m8y_cases.lpcss> <tw4_out.lpcss>\n", argv[0]);
        return 2;
    }
    test_pure_helpers();
    test_css_resolution(argv[1]);
    test_tw4(argv[2]);
    test_inline_layout_tal(argv[1]);
    printf("M8y unit tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
