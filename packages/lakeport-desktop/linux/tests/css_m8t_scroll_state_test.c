/*
 * M8t CSS Container scroll-state() Queries Unit + Layout + Wire + Live Tailwind v4.3.5 Suite.
 */
#define _POSIX_C_SOURCE 200809L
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

#define CHECK(cond, fmt, ...) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: " fmt "\n", __FILE__, __LINE__, ##__VA_ARGS__); } \
} while (0)

#define CHECK_NEAR(actual, expect, tol, label) do { \
    float _a = (actual), _e = (expect), _t = (tol); \
    if (isfinite(_a) && fabsf(_a - _e) <= _t) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s got %.3f expected %.3f (tol %.3f)\n", \
                           __FILE__, __LINE__, (label), (double)_a, (double)_e, (double)_t); } \
} while (0)

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    *out_len = n;
    return buf;
}

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = px * 0.8f;
    out->descent_css_px = px * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req->font_css_px;
    float lh = req->line_height_css_px > 0.5f ? req->line_height_css_px : px * 1.25f;
    out->logical_width_css_px = (float)req->text.length * px * 0.5f;
    out->logical_height_css_px = lh;
    out->last_line_width_css_px = out->logical_width_css_px;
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

static const LpLayoutNode *find_id(const LpStyledDocument *doc, int64_t id) {
    return lp_styled_doc_find_by_id(doc, id);
}

static uint32_t node_bg(const LpStyledDocument *doc, int64_t id) {
    const LpLayoutNode *n = find_id(doc, id);
    return n ? n->style.background_color : 0u;
}

static uint32_t node_fg(const LpStyledDocument *doc, int64_t id) {
    const LpLayoutNode *n = find_id(doc, id);
    return n ? n->style.color : 0u;
}

static void build_doc(LpStyledDocument *doc, const LpViewMirror *m, const LpCssStylesheet *sh,
                      LpTextMeasurer *tm, const LpScrollState *scrolls, size_t scroll_count) {
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeFrameReport rep;
    LpNativeError err;
    memset(&rep, 0, sizeof(rep));
    memset(&err, 0, sizeof(err));
    lp_styled_doc_init(doc);
    LpNativeStatus st = lp_styled_doc_build_checked(doc, m, sh, tm, vp, &inter,
                                                    scrolls, scroll_count,
                                                    NULL, false, &rep, &err);
    CHECK(st == LP_NATIVE_READY, "doc build ready (got %d: %s)", (int)st, err.message);
}

static uint32_t rgb_hex(uint8_t r, uint8_t g, uint8_t b) {
    return 0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

/* 1. @supports, container-type / container shorthand parsing, no-size-containment */
static void test_supports_and_container_type(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "sup-ss");
    lc_add(&m, LC_CONTAINER, 11, 1, NULL, "sup-is-ss");
    lc_add(&m, LC_CONTAINER, 12, 1, NULL, "sup-ss-is");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "sup-sz-ss");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "sup-ss-sz");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "sup-bad-norm");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "sup-bad-both");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "sup-bad-dup");
    lc_add(&m, LC_CONTAINER, 18, 1, NULL, "sup-bad-kw");

    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "ct-ss");
    lc_add(&m, LC_CONTAINER, 21, 20, NULL, "ct-ss-child");
    lc_add(&m, LC_CONTAINER, 22, 1, NULL, "ct-is-ss");
    lc_add(&m, LC_CONTAINER, 23, 1, NULL, "ct-sz-ss");
    lc_add(&m, LC_CONTAINER, 24, 1, NULL, "ct-short");
    lc_add(&m, LC_CONTAINER, 25, 1, NULL, "ct-short-mix");
    lc_add(&m, LC_CONTAINER, 26, 1, NULL, "ct-bad-fallback");

    /* Verify scroll-state alone does NOT provide cqw basis (falls back to outer inline-size) */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "outer-is-200");
    lc_add(&m, LC_CONTAINER, 31, 30, NULL, "inner-ss-100");
    lc_add(&m, LC_CONTAINER, 32, 31, NULL, "cq-probe-10cqw");

    LpStyledDocument doc;
    build_doc(&doc, &m, sh, tm, NULL, 0);

    const uint32_t GREEN = rgb_hex(0x10, 0xb9, 0x81);
    const uint32_t BLUE  = rgb_hex(0x3b, 0x82, 0xf6);
    CHECK(node_bg(&doc, 10) == GREEN, "@supports (container-type: scroll-state)");
    CHECK(node_bg(&doc, 11) == GREEN, "@supports (container-type: inline-size scroll-state)");
    CHECK(node_bg(&doc, 12) == GREEN, "@supports (container-type: scroll-state inline-size)");
    CHECK(node_bg(&doc, 13) == GREEN, "@supports (container-type: size scroll-state)");
    CHECK(node_bg(&doc, 14) == GREEN, "@supports (container-type: scroll-state size)");
    CHECK(node_bg(&doc, 15) == BLUE,  "@supports (container-type: normal scroll-state) rejected");
    CHECK(node_bg(&doc, 16) == BLUE,  "@supports (container-type: size inline-size) rejected");
    CHECK(node_bg(&doc, 17) == BLUE,  "@supports (container-type: scroll-state scroll-state) rejected");
    CHECK(node_bg(&doc, 18) == BLUE,  "@supports (container-type: bogus) rejected");

    const LpLayoutNode *n20 = find_id(&doc, 20);
    const LpLayoutNode *n22 = find_id(&doc, 22);
    const LpLayoutNode *n23 = find_id(&doc, 23);
    const LpLayoutNode *n24 = find_id(&doc, 24);
    const LpLayoutNode *n25 = find_id(&doc, 25);
    const LpLayoutNode *n26 = find_id(&doc, 26);
    CHECK(n20 && n20->style.container_type == LP_CONTAINER_SCROLL_STATE, "ct-ss bitmask == 4");
    /* scroll-state alone must NOT establish size containment: auto height equals child's 45px */
    CHECK_NEAR(n20 ? n20->height : 0.0f, 45.0f, 0.5f, "ct-ss auto height not collapsed");
    CHECK(n22 && n22->style.container_type == (LP_CONTAINER_INLINE_SIZE | LP_CONTAINER_SCROLL_STATE), "ct-is-ss == 5");
    CHECK(n23 && n23->style.container_type == (LP_CONTAINER_SIZE | LP_CONTAINER_SCROLL_STATE), "ct-sz-ss == 6");
    CHECK(n24 && n24->style.container_type == LP_CONTAINER_SCROLL_STATE &&
          n24->style.container_name_count == 1 && n24->style.container_names[0] &&
          strcmp(n24->style.container_names[0], "hdr") == 0, "container: hdr / scroll-state");
    CHECK(n25 && n25->style.container_type == (LP_CONTAINER_INLINE_SIZE | LP_CONTAINER_SCROLL_STATE) &&
          n25->style.container_name_count == 1 && n25->style.container_names[0] &&
          strcmp(n25->style.container_names[0], "nb") == 0, "container: nb / inline-size scroll-state");
    CHECK(n26 && n26->style.container_type == LP_CONTAINER_INLINE_SIZE, "invalid container-type ignored, prior preserved");

    /* 10cqw inside inner-ss-100 (scroll-state only, 100px) inside outer-is-200 (inline-size, 200px) == 20px */
    const LpLayoutNode *n32 = find_id(&doc, 32);
    CHECK_NEAR(n32 ? n32->width : 0.0f, 20.0f, 0.5f, "10cqw skips scroll-state-only ancestor to outer 200px");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* 2. scrollable: vertical, horizontal, hidden vs clip vs visible vs non-overflowing */
static void test_scrollable(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Vertical scroller: 100x80, child 100x240 -> max_y = 160 */
    lc_add(&m, LC_CONTAINER, 100, 1, NULL, "sc-v");
    lc_add(&m, LC_CONTAINER, 101, 100, NULL, "sc-v-inner");
    lc_add(&m, LC_CONTAINER, 102, 101, NULL, "probe-sc");

    /* Horizontal scroller: 100x60, child 260x40 -> max_x = 160 */
    lc_add(&m, LC_CONTAINER, 110, 1, NULL, "sc-h");
    lc_add(&m, LC_CONTAINER, 111, 110, NULL, "sc-h-inner");
    lc_add(&m, LC_CONTAINER, 112, 111, NULL, "probe-sc");

    /* overflow: hidden (IS a scroll container), clip (NOT), visible (NOT), auto without overflow */
    lc_add(&m, LC_CONTAINER, 120, 1, NULL, "ov-hidden");
    lc_add(&m, LC_CONTAINER, 121, 120, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 122, 121, NULL, "probe-sc");

    lc_add(&m, LC_CONTAINER, 130, 1, NULL, "ov-clip");
    lc_add(&m, LC_CONTAINER, 131, 130, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 132, 131, NULL, "probe-sc");

    lc_add(&m, LC_CONTAINER, 140, 1, NULL, "ov-visible");
    lc_add(&m, LC_CONTAINER, 141, 140, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 142, 141, NULL, "probe-sc");

    lc_add(&m, LC_CONTAINER, 150, 1, NULL, "ov-auto-fit");
    lc_add(&m, LC_CONTAINER, 151, 150, NULL, "ov-short");
    lc_add(&m, LC_CONTAINER, 152, 151, NULL, "probe-sc");

    /* Pass A: all at (0, 0) */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, NULL, 0);
        const LpLayoutNode *p = find_id(&doc, 102);
        /* CSS encoding on .probe-sc:
         * padding-top: top(10)   padding-bottom: bottom(10)
         * padding-left: left(10) padding-right: right(10)
         * margin-top: y(10)      margin-bottom: x(10)
         * margin-left: none(10)  margin-right: boolean(10)
         * border-top: block-start(2)  border-bottom: block-end(2)
         * border-left: inline-start(2) border-right: inline-end(2)
         * outline-width: block(3)      letter-spacing: inline(4)
         */
        CHECK(p != NULL, "sc-v probe exists");
        if (p) {
            CHECK_NEAR(p->style.padding_top.px,    0.0f, 0.1f, "sc-v@0 top=false");
            CHECK_NEAR(p->style.padding_bottom.px, 10.0f, 0.1f, "sc-v@0 bottom=true");
            CHECK_NEAR(p->style.padding_left.px,   0.0f, 0.1f, "sc-v@0 left=false");
            CHECK_NEAR(p->style.padding_right.px,  0.0f, 0.1f, "sc-v@0 right=false");
            CHECK_NEAR(p->style.margin_top.px,     10.0f, 0.1f, "sc-v@0 y=true");
            CHECK_NEAR(p->style.margin_bottom.px,  0.0f, 0.1f, "sc-v@0 x=false");
            CHECK_NEAR(p->style.margin_left.px,    0.0f, 0.1f, "sc-v@0 none=false");
            CHECK_NEAR(p->style.margin_right.px,   10.0f, 0.1f, "sc-v@0 bool=true");
            CHECK_NEAR(p->style.border_top,        0.0f, 0.1f, "sc-v@0 block-start=false");
            CHECK_NEAR(p->style.border_bottom,     2.0f, 0.1f, "sc-v@0 block-end=true");
            CHECK_NEAR(p->style.outline_width,     3.0f, 0.1f, "sc-v@0 block=true");
            CHECK_NEAR(p->style.letter_spacing,    0.0f, 0.1f, "sc-v@0 inline=false");
        }
        const LpLayoutNode *ph = find_id(&doc, 112);
        CHECK(ph != NULL, "sc-h probe exists");
        if (ph) {
            CHECK_NEAR(ph->style.padding_left.px,  0.0f, 0.1f, "sc-h@0 left=false");
            CHECK_NEAR(ph->style.padding_right.px, 10.0f, 0.1f, "sc-h@0 right=true");
            CHECK_NEAR(ph->style.margin_bottom.px, 10.0f, 0.1f, "sc-h@0 x=true");
            CHECK_NEAR(ph->style.margin_top.px,    0.0f, 0.1f, "sc-h@0 y=false");
            CHECK_NEAR(ph->style.border_left,      0.0f, 0.1f, "sc-h@0 inline-start=false");
            CHECK_NEAR(ph->style.border_right,     2.0f, 0.1f, "sc-h@0 inline-end=true");
            CHECK_NEAR(ph->style.letter_spacing,   4.0f, 0.1f, "sc-h@0 inline=true");
            CHECK_NEAR(ph->style.outline_width,    0.0f, 0.1f, "sc-h@0 block=false");
        }
        const LpLayoutNode *oh = find_id(&doc, 122);
        const LpLayoutNode *oc = find_id(&doc, 132);
        const LpLayoutNode *ov = find_id(&doc, 142);
        const LpLayoutNode *of = find_id(&doc, 152);
        CHECK(oh && fabsf(oh->style.padding_bottom.px - 10.0f) < 0.1f && fabsf(oh->style.margin_left.px) < 0.1f,
              "overflow:hidden is scrollable:bottom");
        CHECK(oc && fabsf(oc->style.padding_bottom.px) < 0.1f && fabsf(oc->style.margin_left.px - 10.0f) < 0.1f,
              "overflow:clip is scrollable:none");
        CHECK(ov && fabsf(ov->style.padding_bottom.px) < 0.1f && fabsf(ov->style.margin_left.px - 10.0f) < 0.1f,
              "overflow:visible is scrollable:none");
        CHECK(of && fabsf(of->style.padding_bottom.px) < 0.1f && fabsf(of->style.margin_left.px - 10.0f) < 0.1f &&
              fabsf(of->style.margin_right.px) < 0.1f,
              "overflow:auto without overflow is scrollable:none & !scrollable");
        lp_styled_doc_free(&doc);
    }

    /* Pass B: mid-scroll (sc-v y=80, sc-h x=80, ov-hidden y=60) */
    {
        LpScrollState scs[] = {
            {100, 0.0f, 80.0f},
            {110, 80.0f, 0.0f},
            {120, 0.0f, 60.0f},
        };
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 3);
        const LpLayoutNode *p = find_id(&doc, 102);
        CHECK(p && fabsf(p->style.padding_top.px - 10.0f) < 0.1f &&
              fabsf(p->style.padding_bottom.px - 10.0f) < 0.1f &&
              fabsf(p->style.border_top - 2.0f) < 0.1f &&
              fabsf(p->style.border_bottom - 2.0f) < 0.1f,
              "sc-v@mid has both top & bottom (block-start & block-end)");
        const LpLayoutNode *ph = find_id(&doc, 112);
        CHECK(ph && fabsf(ph->style.padding_left.px - 10.0f) < 0.1f &&
              fabsf(ph->style.padding_right.px - 10.0f) < 0.1f,
              "sc-h@mid has both left & right");
        const LpLayoutNode *oh = find_id(&doc, 122);
        CHECK(oh && fabsf(oh->style.padding_top.px - 10.0f) < 0.1f &&
              fabsf(oh->style.padding_bottom.px - 10.0f) < 0.1f,
              "overflow:hidden@mid has both top & bottom");
        lp_styled_doc_free(&doc);
    }

    /* Pass C: scrolled to max (clamped to true max_y/max_x) */
    {
        LpScrollState scs[] = {
            {100, 0.0f, 300.0f},
            {110, 300.0f, 0.0f},
        };
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 2);
        const LpLayoutNode *p = find_id(&doc, 102);
        CHECK(p && fabsf(p->style.padding_top.px - 10.0f) < 0.1f &&
              fabsf(p->style.padding_bottom.px) < 0.1f &&
              fabsf(p->style.margin_left.px) < 0.1f,
              "sc-v@max has top only");
        const LpLayoutNode *ph = find_id(&doc, 112);
        CHECK(ph && fabsf(ph->style.padding_left.px - 10.0f) < 0.1f &&
              fabsf(ph->style.padding_right.px) < 0.1f,
              "sc-h@max has left only");
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 3. stuck: top/bottom/left, strict boundary sdy==0 vs sdy>0, self-exclusion, ::before */
static void test_stuck_and_nesting(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Vertical scroller 120x100 with sticky-top at y=0 (height 24), spacer 220, sticky-bottom (height 24) */
    lc_add(&m, LC_CONTAINER, 200, 1, NULL, "stuck-sc");
    lc_add(&m, LC_CONTAINER, 201, 200, NULL, "stuck-top");
    lc_add(&m, LC_CONTAINER, 202, 201, NULL, "stuck-probe");
    /* Nested scroll-state non-sticky child inside sticky-top: must NOT climb to sticky-top! */
    lc_add(&m, LC_CONTAINER, 203, 201, NULL, "inner-nonsticky-ss");
    lc_add(&m, LC_CONTAINER, 204, 203, NULL, "stuck-probe");
    /* Size-only ancestor inside sticky-top: MUST be skipped by unnamed scroll-state()! */
    lc_add(&m, LC_CONTAINER, 205, 201, NULL, "inner-size-only");
    lc_add(&m, LC_CONTAINER, 206, 205, NULL, "stuck-probe");

    lc_add(&m, LC_CONTAINER, 207, 200, NULL, "stuck-spacer");
    lc_add(&m, LC_CONTAINER, 208, 200, NULL, "stuck-bot");
    lc_add(&m, LC_CONTAINER, 209, 208, NULL, "stuck-probe");

    /* Horizontal sticky-left scroller */
    lc_add(&m, LC_CONTAINER, 220, 1, NULL, "stuck-sc-h");
    lc_add(&m, LC_CONTAINER, 221, 220, NULL, "stuck-track-h");
    lc_add(&m, LC_CONTAINER, 222, 221, NULL, "stuck-left");
    lc_add(&m, LC_CONTAINER, 223, 222, NULL, "stuck-probe");

    /* Mixed single-container rule vs split outer(inline-size)+inner(scroll-state) */
    lc_add(&m, LC_CONTAINER, 230, 1, NULL, "mix-same");
    lc_add(&m, LC_CONTAINER, 231, 230, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 232, 231, NULL, "mix-probe");

    lc_add(&m, LC_CONTAINER, 233, 1, NULL, "mix-split-outer");
    lc_add(&m, LC_CONTAINER, 234, 233, NULL, "mix-split-inner");
    lc_add(&m, LC_CONTAINER, 235, 234, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 236, 235, NULL, "mix-probe");

    /* Unknown when NO scroll-state ancestor exists */
    lc_add(&m, LC_CONTAINER, 240, 1, NULL, "no-anc-probe");

    const uint32_t RED    = rgb_hex(0xef, 0x44, 0x44);
    const uint32_t GREEN  = rgb_hex(0x10, 0xb9, 0x81);
    const uint32_t BLUE   = rgb_hex(0x3b, 0x82, 0xf6);
    const uint32_t PURPLE = rgb_hex(0x8b, 0x5c, 0xf6);

    /* Scroll = 0 */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, NULL, 0);
        const LpLayoutNode *pt = find_id(&doc, 202);
        /* At scroll_y=0, sticky-top has sdy==0 -> NOT stuck (stuck: none == true) */
        CHECK(pt && fabsf(pt->style.padding_top.px) < 0.1f && fabsf(pt->style.margin_left.px - 10.0f) < 0.1f &&
              fabsf(pt->style.margin_right.px) < 0.1f,
              "sticky-top@0 strict boundary: stuck:top=false, stuck:none=true, stuck=false");
        /* At scroll_y=0, sticky-bottom is pushed up (sdy < 0) -> stuck:bottom == true! */
        const LpLayoutNode *pb = find_id(&doc, 209);
        CHECK(pb && fabsf(pb->style.padding_bottom.px - 10.0f) < 0.1f &&
              fabsf(pb->style.border_bottom - 2.0f) < 0.1f &&
              fabsf(pb->style.margin_right.px - 10.0f) < 0.1f,
              "sticky-bottom@0: stuck:bottom=true, block-end=true, bool=true");

        /* Mixed single-container matches; split outer+inner does NOT */
        CHECK(node_bg(&doc, 232) == GREEN, "mixed (width>=150px) and scroll-state(scrollable:bottom) matches single container");
        CHECK(node_bg(&doc, 236) == BLUE,  "mixed query does NOT match split inline-size + scroll-state containers");

        /* No scroll-state ancestor: unknown -> none of scrollable:bottom, scrollable:none, or not scrollable:bottom match */
        const LpLayoutNode *na = find_id(&doc, 240);
        CHECK(na && na->style.background_color == BLUE && fabsf(na->style.padding_top.px) < 0.1f &&
              fabsf(na->style.padding_bottom.px) < 0.1f,
              "no scroll-state ancestor evaluates unknown (even under not)");

        lp_styled_doc_free(&doc);
    }

    /* Scroll vertical = 60, horizontal = 50 */
    {
        LpScrollState scs[] = {
            {200, 0.0f, 60.0f},
            {220, 50.0f, 0.0f},
        };
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 2);
        const LpLayoutNode *st = find_id(&doc, 201);
        const LpLayoutNode *pt = find_id(&doc, 202);
        const LpLayoutNode *pn = find_id(&doc, 204);
        const LpLayoutNode *ps = find_id(&doc, 206);
        const LpLayoutNode *pl = find_id(&doc, 223);

        CHECK(pt && fabsf(pt->style.padding_top.px - 10.0f) < 0.1f &&
              fabsf(pt->style.border_top - 2.0f) < 0.1f &&
              fabsf(pt->style.margin_right.px - 10.0f) < 0.1f &&
              fabsf(pt->style.margin_left.px) < 0.1f,
              "sticky-top@60: stuck:top=true, block-start=true, bool=true, none=false");
        /* Self-exclusion: .stuck-top itself must NOT get background RED from @container scroll-state(stuck: top) */
        CHECK(st && st->style.background_color != RED, "self-exclusion: sticky-top does not match its own scroll-state");
        /* ::before pseudo on .stuck-top queries originating .stuck-top and turns PURPLE! */
        const LpLayoutNode *bef = NULL;
        if (st) {
            for (size_t i = 0; i < st->child_count; i++) {
                if (st->children[i]->is_pseudo) {
                    bef = st->children[i];
                    break;
                }
            }
        }
        CHECK(bef != NULL && bef->style.background_color == PURPLE,
              "::before queries originating element scroll-state(stuck: top)");
        /* Inner non-sticky scroll-state ancestor shadows outer sticky-top */
        CHECK(pn && fabsf(pn->style.padding_top.px) < 0.1f && fabsf(pn->style.margin_left.px - 10.0f) < 0.1f,
              "nearest scroll-state ancestor (non-sticky) shadows outer sticky-top");
        /* Inner size-only ancestor is skipped, finding outer sticky-top */
        CHECK(ps && fabsf(ps->style.padding_top.px - 10.0f) < 0.1f,
              "size-only ancestor skipped when resolving scroll-state()");
        /* Horizontal sticky-left at scroll_x=50 */
        CHECK(pl && fabsf(pl->style.padding_left.px - 10.0f) < 0.1f &&
              fabsf(pl->style.border_left - 2.0f) < 0.1f,
              "sticky-left@50: stuck:left=true, inline-start=true");

        lp_styled_doc_free(&doc);
    }

    /* Scroll vertical to max (168): sticky-bottom has sdy==0 -> NOT stuck */
    {
        LpScrollState scs[] = {{200, 0.0f, 200.0f}};
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 1);
        const LpLayoutNode *pb = find_id(&doc, 209);
        CHECK(pb && fabsf(pb->style.padding_bottom.px) < 0.1f && fabsf(pb->style.margin_left.px - 10.0f) < 0.1f,
              "sticky-bottom@max: stuck:bottom=false, stuck:none=true");
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 4. snapped: 1D vertical & 2D both */
static void test_snapped(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    /* 1D vertical snap scroller: 100x80, 3 items of height 80 */
    lc_add(&m, LC_CONTAINER, 300, 1, NULL, "snap-y");
    lc_add(&m, LC_CONTAINER, 301, 300, NULL, "snap-item-y");
    lc_add(&m, LC_CONTAINER, 302, 301, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 303, 300, NULL, "snap-item-y");
    lc_add(&m, LC_CONTAINER, 304, 303, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 305, 300, NULL, "snap-item-y");
    lc_add(&m, LC_CONTAINER, 306, 305, NULL, "snap-probe");

    /* 2D both snap scroller: 80x80, 2x2 grid of 80x80 items */
    lc_add(&m, LC_CONTAINER, 310, 1, NULL, "snap-2d");
    lc_add(&m, LC_CONTAINER, 311, 310, NULL, "snap-grid");
    lc_add(&m, LC_CONTAINER, 312, 311, NULL, "snap-cell"); /* (0,0) */
    lc_add(&m, LC_CONTAINER, 313, 312, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 314, 311, NULL, "snap-cell"); /* (80,0) */
    lc_add(&m, LC_CONTAINER, 315, 314, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 316, 311, NULL, "snap-cell"); /* (0,80) */
    lc_add(&m, LC_CONTAINER, 317, 316, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 318, 311, NULL, "snap-cell"); /* (80,80) */
    lc_add(&m, LC_CONTAINER, 319, 318, NULL, "snap-probe");

    /* 1D horizontal snap scroller: 80x60, 2 items of width 80 */
    lc_add(&m, LC_CONTAINER, 320, 1, NULL, "snap-x");
    lc_add(&m, LC_CONTAINER, 321, 320, NULL, "snap-row-x");
    lc_add(&m, LC_CONTAINER, 322, 321, NULL, "snap-item-x");
    lc_add(&m, LC_CONTAINER, 323, 322, NULL, "snap-probe");
    lc_add(&m, LC_CONTAINER, 324, 321, NULL, "snap-item-x");
    lc_add(&m, LC_CONTAINER, 325, 324, NULL, "snap-probe");

    /* Scroll = (0, 0) */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, NULL, 0);
        const LpLayoutNode *p0 = find_id(&doc, 302);
        const LpLayoutNode *p1 = find_id(&doc, 304);
        CHECK(p0 && fabsf(p0->style.padding_top.px - 10.0f) < 0.1f && /* y */
              fabsf(p0->style.border_top - 2.0f) < 0.1f &&           /* block */
              fabsf(p0->style.margin_right.px - 10.0f) < 0.1f &&     /* bool */
              fabsf(p0->style.padding_bottom.px) < 0.1f &&           /* both */
              fabsf(p0->style.margin_left.px) < 0.1f,                /* none */
              "1D snap@0 item0 snapped:y/block/bool");
        CHECK(p1 && fabsf(p1->style.padding_top.px) < 0.1f && fabsf(p1->style.margin_left.px - 10.0f) < 0.1f,
              "1D snap@0 item1 snapped:none");

        /* 1D horizontal at x=0: item 0 snapped:x/inline/bool, item 1 snapped:none */
        const LpLayoutNode *hx0 = find_id(&doc, 323);
        const LpLayoutNode *hx1 = find_id(&doc, 325);
        CHECK(hx0 && fabsf(hx0->style.padding_left.px - 10.0f) < 0.1f && /* x */
              fabsf(hx0->style.border_left - 2.0f) < 0.1f &&             /* inline */
              fabsf(hx0->style.margin_right.px - 10.0f) < 0.1f &&        /* bool */
              fabsf(hx0->style.padding_top.px) < 0.1f &&                 /* not y */
              fabsf(hx0->style.padding_bottom.px) < 0.1f,                /* not both */
              "1D snap-x@0 item0 snapped:x/inline/bool only");
        CHECK(hx1 && fabsf(hx1->style.margin_left.px - 10.0f) < 0.1f,
              "1D snap-x@0 item1 snapped:none");

        /* 2D at (0,0): single winning snap target per axis -> cell(0,0) wins both X & Y;
         * cells (1,0), (0,1), (1,1) are ALL snapped:none (matches Chrome 159 & CSS Scroll Snap 2). */
        const LpLayoutNode *c00 = find_id(&doc, 313);
        const LpLayoutNode *c10 = find_id(&doc, 315);
        const LpLayoutNode *c01 = find_id(&doc, 317);
        const LpLayoutNode *c11 = find_id(&doc, 319);
        CHECK(c00 && fabsf(c00->style.padding_left.px - 10.0f) < 0.1f &&   /* x */
              fabsf(c00->style.padding_top.px - 10.0f) < 0.1f &&           /* y */
              fabsf(c00->style.padding_bottom.px - 10.0f) < 0.1f &&        /* both */
              fabsf(c00->style.border_left - 2.0f) < 0.1f &&               /* inline */
              fabsf(c00->style.border_top - 2.0f) < 0.1f,                  /* block */
              "2D snap@(0,0) cell(0,0) snapped:both/x/y/inline/block");
        CHECK(c10 && fabsf(c10->style.padding_left.px) < 0.1f &&
              fabsf(c10->style.padding_top.px) < 0.1f &&
              fabsf(c10->style.margin_left.px - 10.0f) < 0.1f,
              "2D snap@(0,0) cell(80,0) snapped:none (single target per axis)");
        CHECK(c01 && fabsf(c01->style.padding_left.px) < 0.1f &&
              fabsf(c01->style.padding_top.px) < 0.1f &&
              fabsf(c01->style.margin_left.px - 10.0f) < 0.1f,
              "2D snap@(0,0) cell(0,80) snapped:none (single target per axis)");
        CHECK(c11 && fabsf(c11->style.margin_left.px - 10.0f) < 0.1f &&
              fabsf(c11->style.margin_right.px) < 0.1f,
              "2D snap@(0,0) cell(80,80) snapped:none");
        lp_styled_doc_free(&doc);
    }

    /* Scroll 1D to y=80 (item 1) and 2D to (80, 80) (cell 1,1) */
    {
        LpScrollState scs[] = {
            {300, 0.0f, 80.0f},
            {310, 80.0f, 80.0f},
        };
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 2);
        const LpLayoutNode *p0 = find_id(&doc, 302);
        const LpLayoutNode *p1 = find_id(&doc, 304);
        const LpLayoutNode *c00 = find_id(&doc, 313);
        const LpLayoutNode *c11 = find_id(&doc, 319);
        CHECK(p0 && fabsf(p0->style.margin_left.px - 10.0f) < 0.1f, "1D snap@80 item0 now none");
        CHECK(p1 && fabsf(p1->style.padding_top.px - 10.0f) < 0.1f, "1D snap@80 item1 now snapped:y");
        CHECK(c00 && fabsf(c00->style.margin_left.px - 10.0f) < 0.1f, "2D snap@(80,80) cell(0,0) now none");
        CHECK(c11 && fabsf(c11->style.padding_bottom.px - 10.0f) < 0.1f, "2D snap@(80,80) cell(80,80) now snapped:both");
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 5. RTL & vertical-rl logical edges + negative scroll offsets */
static void test_rtl_and_vertical_rl(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    /* RTL horizontal scroller: width 100, inner width 300 -> max_x = 200, range [-200, 0] */
    lc_add(&m, LC_CONTAINER, 400, 1, NULL, "sc-rtl");
    lc_add(&m, LC_CONTAINER, 401, 400, NULL, "sc-rtl-inner");
    lc_add(&m, LC_CONTAINER, 402, 401, NULL, "probe-sc");

    /* vertical-rl 2D scroller: 100x100, inner 240x240 -> max_x=140 (range [-140,0]), max_y=140 (range [0,140]) */
    lc_add(&m, LC_CONTAINER, 410, 1, NULL, "sc-vrl");
    lc_add(&m, LC_CONTAINER, 411, 410, NULL, "sc-vrl-inner");
    lc_add(&m, LC_CONTAINER, 412, 411, NULL, "probe-sc");

    /* At (0, 0) */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, NULL, 0);
        const LpLayoutNode *pr = find_id(&doc, 402);
        CHECK(pr && fabsf(pr->style.padding_left.px - 10.0f) < 0.1f && /* left */
              fabsf(pr->style.padding_right.px) < 0.1f &&              /* right */
              fabsf(pr->style.border_left) < 0.1f &&                   /* inline-start = right = false */
              fabsf(pr->style.border_right - 2.0f) < 0.1f &&           /* inline-end = left = true */
              fabsf(pr->style.margin_bottom.px - 10.0f) < 0.1f &&      /* x */
              fabsf(pr->style.letter_spacing - 4.0f) < 0.1f,           /* inline */
              "RTL@0: left & inline-end true, right & inline-start false");

        const LpLayoutNode *pv = find_id(&doc, 412);
        CHECK(pv && fabsf(pv->style.padding_left.px - 10.0f) < 0.1f &&   /* left = block-end */
              fabsf(pv->style.padding_right.px) < 0.1f &&                /* right = block-start */
              fabsf(pv->style.padding_bottom.px - 10.0f) < 0.1f &&       /* bottom = inline-end */
              fabsf(pv->style.padding_top.px) < 0.1f &&                  /* top = inline-start */
              fabsf(pv->style.border_bottom - 2.0f) < 0.1f &&            /* block-end = left = true */
              fabsf(pv->style.border_top) < 0.1f &&                      /* block-start = right = false */
              fabsf(pv->style.border_right - 2.0f) < 0.1f &&             /* inline-end = bottom = true */
              fabsf(pv->style.border_left) < 0.1f,                       /* inline-start = top = false */
              "vertical-rl@(0,0): left/block-end & bottom/inline-end true");
        lp_styled_doc_free(&doc);
    }

    /* RTL mid (-80) & max (-200); vertical-rl max (-140, 140) */
    {
        LpScrollState scs[] = {
            {400, -80.0f, 0.0f},
            {410, -140.0f, 140.0f},
        };
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 2);
        const LpLayoutNode *pr = find_id(&doc, 402);
        CHECK(pr && fabsf(pr->style.padding_left.px - 10.0f) < 0.1f &&
              fabsf(pr->style.padding_right.px - 10.0f) < 0.1f &&
              fabsf(pr->style.border_left - 2.0f) < 0.1f &&
              fabsf(pr->style.border_right - 2.0f) < 0.1f,
              "RTL@-80: both left/right and inline-start/inline-end true");

        const LpLayoutNode *pv = find_id(&doc, 412);
        CHECK(pv && fabsf(pv->style.padding_right.px - 10.0f) < 0.1f &&  /* right = block-start */
              fabsf(pv->style.padding_left.px) < 0.1f &&                 /* left = block-end */
              fabsf(pv->style.padding_top.px - 10.0f) < 0.1f &&          /* top = inline-start */
              fabsf(pv->style.padding_bottom.px) < 0.1f &&               /* bottom = inline-end */
              fabsf(pv->style.border_top - 2.0f) < 0.1f &&               /* block-start */
              fabsf(pv->style.border_left - 2.0f) < 0.1f,                /* inline-start */
              "vertical-rl@(-140,140): right/block-start & top/inline-start true");
        lp_styled_doc_free(&doc);
    }

    {
        LpScrollState scs[] = {{400, -200.0f, 0.0f}};
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 1);
        const LpLayoutNode *pr = find_id(&doc, 402);
        CHECK(pr && fabsf(pr->style.padding_right.px - 10.0f) < 0.1f &&
              fabsf(pr->style.padding_left.px) < 0.1f &&
              fabsf(pr->style.border_left - 2.0f) < 0.1f &&
              fabsf(pr->style.border_right) < 0.1f,
              "RTL@-200: right & inline-start true, left & inline-end false");
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 6. Compound and/or/not, named containers, comma branches, mixed style()+scroll-state() */
static void test_compound_named_style(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    lc_add(&m, LC_CONTAINER, 500, 1, NULL, "named-box");
    lc_add(&m, LC_CONTAINER, 501, 500, NULL, "ov-tall");
    lc_add(&m, LC_CONTAINER, 502, 501, NULL, "cmp-probe");

    const uint32_t GREEN  = rgb_hex(0x10, 0xb9, 0x81);
    const uint32_t AMBER  = rgb_hex(0xf5, 0x9e, 0x0b);

    /* At y=0: (scrollable: bottom) and (not (scrollable: top)) is TRUE;
     * (width >= 120px) and style(--theme: dark) and scroll-state(scrollable: bottom) is TRUE */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, NULL, 0);
        const LpLayoutNode *p = find_id(&doc, 502);
        CHECK(p && p->style.background_color == GREEN, "compound inner (bottom and not top) matches at y=0");
        CHECK(p && p->style.color == AMBER, "mixed (width>=120px) and style(--theme:dark) and scroll-state(scrollable:bottom) matches");
        CHECK(p && fabsf(p->style.padding_top.px) < 0.1f, "comma branch (hdr stuck:top, nb scrollable:top) false at y=0");
        lp_styled_doc_free(&doc);
    }

    /* At y=40: (bottom and not top) becomes FALSE; comma branch nb scrollable:top becomes TRUE */
    {
        LpScrollState scs[] = {{500, 0.0f, 40.0f}};
        LpStyledDocument doc;
        build_doc(&doc, &m, sh, tm, scs, 1);
        const LpLayoutNode *p = find_id(&doc, 502);
        CHECK(p && p->style.background_color != GREEN, "compound (bottom and not top) false at y=40");
        CHECK(p && fabsf(p->style.padding_top.px - 12.0f) < 0.1f, "comma branch nb scrollable:top true at y=40");
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 7. Live minified Tailwind CSS v4.3.5 end-to-end */
static void test_tailwind_v4(const LpCssStylesheet *tw_sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "w-[160px] h-[80px] overflow-auto [container-type:scroll-state]");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL, "h-[240px]");
    lc_add(&m, LC_CONTAINER, 3, 2, NULL, "sticky top-0 h-[24px] [container-type:scroll-state]");
    lc_add(&m, LC_CONTAINER, 4, 3, NULL, "h-[16px] bg-slate-400 stuck-top:bg-emerald-500");
    lc_add(&m, LC_CONTAINER, 5, 2, NULL, "h-[16px] bg-slate-400 sc-bot:bg-blue-600 sc-top:bg-amber-500");

    /* At y=0: id 4 is slate-400 (not stuck), id 5 is blue-600 (scrollable:bottom) */
    {
        LpStyledDocument doc;
        build_doc(&doc, &m, tw_sh, tm, NULL, 0);
        uint32_t bg4 = node_bg(&doc, 4);
        uint32_t bg5 = node_bg(&doc, 5);
        CHECK(bg4 != 0u && bg5 != 0u && bg4 != bg5, "TW4@0: stuck-top inactive, sc-bot active");
        lp_styled_doc_free(&doc);
    }

    /* At y=60: id 4 turns emerald-500 (stuck-top active!), id 5 turns amber-500 (sc-top active!) */
    {
        LpScrollState scs[] = {{1, 0.0f, 60.0f}};
        LpStyledDocument doc;
        build_doc(&doc, &m, tw_sh, tm, scs, 1);
        uint32_t bg4_scrolled = node_bg(&doc, 4);
        uint32_t bg5_scrolled = node_bg(&doc, 5);
        LpStyledDocument doc0;
        build_doc(&doc0, &m, tw_sh, tm, NULL, 0);
        CHECK(bg4_scrolled != node_bg(&doc0, 4), "TW4@60: stuck-top:@custom-variant changes background");
        CHECK(bg5_scrolled != node_bg(&doc0, 5), "TW4@60: sc-top:@custom-variant changes background");
        lp_styled_doc_free(&doc0);
        lp_styled_doc_free(&doc);
    }

    lp_mirror_free(&m);
}

/* 8. Fail-closed wire validation for opcode 6 + LP_EXT_FLAG_SCROLL_STATE */
static void test_wire_fail_closed(const uint8_t *raw, size_t len) {
    char err[256] = {0};
    CHECK(len > 24, "compiled lpcss non-trivial size");
    /* Valid buffer parses cleanly */
    {
        LpCssStylesheet s;
        memset(&s, 0, sizeof(s));
        bool ok = lpcss_parse(raw, len, &s, err, sizeof(err));
        CHECK(ok, "valid m8t lpcss parses (%s)", err);
        if (ok) lpcss_stylesheet_free(&s);
    }

    /* Locate 0x8000 trailer extFlags (last 4 bytes of file when flags & 0x8000) */
    uint16_t flags = (uint16_t)(raw[6] | ((uint16_t)raw[7] << 8));
    CHECK((flags & 0x8000u) != 0u, "m8t lpcss sets 0x8000 extended flags header bit");
    uint32_t ext_flags = (uint32_t)raw[len - 4] | ((uint32_t)raw[len - 3] << 8) |
                         ((uint32_t)raw[len - 2] << 16) | ((uint32_t)raw[len - 1] << 24);
    CHECK((ext_flags & LP_EXT_FLAG_SCROLL_STATE) != 0u, "m8t lpcss sets LP_EXT_FLAG_SCROLL_STATE trailer bit");

    /* 1. Clear LP_EXT_FLAG_SCROLL_STATE while opcode 6 is present -> must reject */
    {
        uint8_t *mut = malloc(len);
        memcpy(mut, raw, len);
        uint32_t bad = ext_flags & ~LP_EXT_FLAG_SCROLL_STATE;
        mut[len - 4] = (uint8_t)(bad & 0xffu);
        mut[len - 3] = (uint8_t)((bad >> 8) & 0xffu);
        mut[len - 2] = (uint8_t)((bad >> 16) & 0xffu);
        mut[len - 1] = (uint8_t)((bad >> 24) & 0xffu);
        LpCssStylesheet s;
        memset(&s, 0, sizeof(s));
        bool ok = lpcss_parse(mut, len, &s, err, sizeof(err));
        CHECK(!ok, "cleared LP_EXT_FLAG_SCROLL_STATE with opcode 6 rejected");
        if (ok) lpcss_stylesheet_free(&s);
        free(mut);
    }

    /* 2. Clear header 0x8000 flag -> must reject (trailing bytes + opcode 6 without ext flag) */
    {
        uint8_t *mut = malloc(len);
        memcpy(mut, raw, len);
        mut[7] = (uint8_t)(mut[7] & 0x7fu);
        LpCssStylesheet s;
        memset(&s, 0, sizeof(s));
        bool ok = lpcss_parse(mut, len, &s, err, sizeof(err));
        CHECK(!ok, "cleared 0x8000 header flag rejected");
        if (ok) lpcss_stylesheet_free(&s);
        free(mut);
    }

    /* 3. Set unknown extFlags bit -> must reject */
    {
        uint8_t *mut = malloc(len);
        memcpy(mut, raw, len);
        uint32_t bad = ext_flags | 0x00000008u;
        mut[len - 4] = (uint8_t)(bad & 0xffu);
        mut[len - 3] = (uint8_t)((bad >> 8) & 0xffu);
        mut[len - 2] = (uint8_t)((bad >> 16) & 0xffu);
        mut[len - 1] = (uint8_t)((bad >> 24) & 0xffu);
        LpCssStylesheet s;
        memset(&s, 0, sizeof(s));
        bool ok = lpcss_parse(mut, len, &s, err, sizeof(err));
        CHECK(!ok, "unknown extFlags bit rejected");
        if (ok) lpcss_stylesheet_free(&s);
        free(mut);
    }

    /* 4. Minimal synthetic LPCS v1 (24-byte header) with LP_EXT_FLAG_SCROLL_STATE set but NO opcode 6 -> must reject */
    {
        uint8_t syn[28] = {
            'L','P','C','S', 1,0, 0x00,0x80,
            0,0,0,0, /* str_cnt */
            0,0,0,0, /* rule_cnt */
            0,0,0,0, /* kf_cnt */
            0,0,0,0, /* reserved */
            0x04,0x00,0x00,0x00 /* extFlags = LP_EXT_FLAG_SCROLL_STATE */
        };
        LpCssStylesheet s;
        memset(&s, 0, sizeof(s));
        bool ok = lpcss_parse(syn, sizeof(syn), &s, err, sizeof(err));
        CHECK(!ok, "LP_EXT_FLAG_SCROLL_STATE set with zero opcode 6 rejected");
        if (ok) lpcss_stylesheet_free(&s);
    }

    /* 5. Mutate real opcode 6 (snapped: y = {6, 2, 11}) in compiled buffer to invalid pair (snapped: top = {6, 2, 2}) */
    {
        size_t pos = 0;
        for (size_t i = 24; i + 6 < len; i++) {
            if (raw[i] == 6u && raw[i + 1] == 2u && raw[i + 2] == 11u) {
                pos = i;
                break;
            }
        }
        CHECK(pos > 0, "located opcode 6 (snapped: y) in compiled m8t_cases.lpcss");
        if (pos > 0) {
            uint8_t *mut = malloc(len);
            memcpy(mut, raw, len);
            mut[pos + 2] = 2u; /* snapped: top -> invalid */
            LpCssStylesheet s;
            memset(&s, 0, sizeof(s));
            bool ok_bad = lpcss_parse(mut, len, &s, err, sizeof(err));
            CHECK(!ok_bad, "invalid scroll-state pair (snapped, top) rejected");
            if (ok_bad) lpcss_stylesheet_free(&s);

            /* Restoring val=11 parses cleanly */
            mut[pos + 2] = 11u;
            memset(&s, 0, sizeof(s));
            bool ok_good = lpcss_parse(mut, len, &s, err, sizeof(err));
            CHECK(ok_good, "restored valid scroll-state pair (snapped, y) parses (%s)", err);
            if (ok_good) lpcss_stylesheet_free(&s);

            /* Truncated inside opcode 6 -> must reject */
            memset(&s, 0, sizeof(s));
            bool ok_trunc = lpcss_parse(mut, pos + 2, &s, err, sizeof(err));
            CHECK(!ok_trunc, "truncated opcode 6 rejected");
            if (ok_trunc) lpcss_stylesheet_free(&s);
            free(mut);
        }
    }
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <m8t_cases.lpcss> <m8t_tw4.lpcss>\n", argv[0]);
        return 2;
    }
    size_t len1 = 0, len2 = 0;
    uint8_t *buf1 = read_file_bytes(argv[1], &len1);
    uint8_t *buf2 = read_file_bytes(argv[2], &len2);
    assert(buf1 && len1 > 0);
    assert(buf2 && len2 > 0);

    LpCssStylesheet sh, tw_sh;
    memset(&sh, 0, sizeof(sh));
    memset(&tw_sh, 0, sizeof(tw_sh));
    char err1[256] = {0}, err2[256] = {0};
    bool ok1 = lpcss_parse(buf1, len1, &sh, err1, sizeof(err1));
    bool ok2 = lpcss_parse(buf2, len2, &tw_sh, err2, sizeof(err2));
    CHECK(ok1, "parsed m8t_cases.lpcss (%s)", err1);
    CHECK(ok2, "parsed m8t_tw4.lpcss (%s)", err2);

    LpTextMeasurer *tm = make_mock_measurer();
    assert(tm);

    if (ok1) {
        test_supports_and_container_type(&sh, tm);
        test_scrollable(&sh, tm);
        test_stuck_and_nesting(&sh, tm);
        test_snapped(&sh, tm);
        test_rtl_and_vertical_rl(&sh, tm);
        test_compound_named_style(&sh, tm);
        test_wire_fail_closed(buf1, len1);
        lpcss_stylesheet_free(&sh);
    }
    if (ok2) {
        test_tailwind_v4(&tw_sh, tm);
        lpcss_stylesheet_free(&tw_sh);
    }

    lp_measurer_destroy_callbacks(tm);
    free(buf1);
    free(buf2);

    printf("[M8t] %d checks passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
