/*
 * M8s CSS Writing Modes Level 4 Unit + Layout + Container Query + Live Tailwind v4.3.5 Suite.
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

/* Deterministic font callback matching DejaVu Sans 16px (ascent+descent=19px, avg char ~8px) */
static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = px * (15.0f / 16.0f);
    out->descent_css_px = px * (4.0f / 16.0f);
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req->font_css_px;
    float adv = px * 0.5f;
    float lh = req->line_height_css_px > 0.5f ? req->line_height_css_px : px * 1.25f;
    float max_w = req->max_width_css_px;
    bool wraps = isfinite(max_w) && max_w > 0.5f && req->style &&
                 req->style->white_space != LP_WS_NOWRAP && req->style->white_space != LP_WS_PRE;
    const char *s = (const char *)req->text.data;
    size_t len = req->text.length;
    if (!s || len == 0) {
        out->logical_width_css_px = 0.0f;
        out->logical_height_css_px = lh;
        out->last_line_width_css_px = 0.0f;
        out->lines = 1;
        return LP_NATIVE_READY;
    }
    int32_t lines = 1;
    float cur_w = 0.0f, max_line_w = 0.0f;
    size_t i = 0;
    while (i < len) {
        if (s[i] == '\n') {
            if (cur_w > max_line_w) max_line_w = cur_w;
            cur_w = 0.0f;
            lines++;
            i++;
            continue;
        }
        size_t j = i;
        while (j < len && s[j] != ' ' && s[j] != '\n') j++;
        float word_w = (float)(j - i) * adv;
        float sp_w = (cur_w > 0.0f) ? adv : 0.0f;
        if (wraps && cur_w > 0.0f && cur_w + sp_w + word_w > max_w + 0.01f) {
            if (cur_w > max_line_w) max_line_w = cur_w;
            cur_w = word_w;
            lines++;
        } else {
            cur_w += sp_w + word_w;
        }
        if (cur_w > max_line_w) max_line_w = cur_w;
        i = j;
        while (i < len && s[i] == ' ') i++;
    }
    if (req->max_lines > 0 && lines > req->max_lines) lines = req->max_lines;
    float glyph_h = px * (19.0f / 16.0f);
    out->logical_width_css_px = max_line_w;
    out->logical_height_css_px = (lines > 1 ? (float)(lines - 1) * lh : 0.0f) + glyph_h;
    out->last_line_width_css_px = cur_w;
    out->lines = lines;
    return LP_NATIVE_READY;
}

static LpTextMeasurer *make_mock_measurer(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
}

/* Query node helper supporting space-separated class lists */
typedef struct {
    LpStyleQueryNode qn;
    LpNodeStyle rec;
    char *buf;
    char *tokens[32];
} QNodeBuf;

static void qn_init(QNodeBuf *qb, uint8_t tag_kind, const char *cls, const LpStyleQueryNode *parent) {
    memset(qb, 0, sizeof(*qb));
    qb->qn.tag_kind = tag_kind;
    qb->qn.style_parent = parent;
    qb->qn.record = &qb->rec;
    if (cls && cls[0]) {
        qb->buf = strdup(cls);
        char *p = qb->buf;
        size_t n = 0;
        while (*p && n < 32) {
            while (*p == ' ' || *p == '\t') p++;
            if (!*p) break;
            qb->tokens[n++] = p;
            while (*p && *p != ' ' && *p != '\t') p++;
            if (*p) *p++ = '\0';
        }
        qb->rec.classes = qb->tokens;
        qb->rec.class_count = n;
    }
}

static void qn_free(QNodeBuf *qb) {
    free(qb->buf);
    qb->buf = NULL;
}

static void count_diag_cb(const LpCssDiagnostic *d, void *ud) {
    uint32_t *cnt = (uint32_t *)ud;
    if (cnt) (*cnt)++;
    fprintf(stderr, "DIAG[%d] prop=%s val=%s\n", (int)d->code,
            d->property ? d->property : "", d->value ? d->value : "");
}

static void test_supports_and_cascade(const LpCssStylesheet *sheet) {
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    QNodeBuf root_qb;
    qn_init(&root_qb, LP_TAG_KIND_HTML, "", NULL);
    LpComputedStyle root_s;
    lpcss_cascade_compute(sheet, &root_qb.qn, NULL, vp, &root_s);
    CHECK(root_s.writing_mode == LP_WM_HORIZONTAL_TB, "root default writing_mode is horizontal-tb");
    CHECK(root_s.text_orientation == LP_TEXT_ORIENT_MIXED, "root default text_orientation is mixed");

    /* 1. @supports positive & negative */
    const char *ok_sup[] = {
        "sup-wm-htb", "sup-wm-vrl", "sup-wm-vlr", "sup-wm-srl", "sup-wm-slr",
        "sup-wm-leg-tb", "sup-to-mix", "sup-to-up", "sup-to-side",
        "sup-oi", "sup-ob"
    };
    for (size_t i = 0; i < sizeof(ok_sup) / sizeof(ok_sup[0]); i++) {
        QNodeBuf q; qn_init(&q, LP_TAG_KIND_DIV, ok_sup[i], &root_qb.qn);
        LpComputedStyle s;
        lpcss_cascade_compute(sheet, &q.qn, &root_s, vp, &s);
        CHECK(s.background_color == 0xFF10B981u, "@supports %s should be true (got 0x%08x)", ok_sup[i], s.background_color);
        lp_computed_style_free(&s);
        qn_free(&q);
    }
    const char *bad_sup[] = { "sup-wm-bad", "sup-to-bad", "sup-oi-bad" };
    for (size_t i = 0; i < sizeof(bad_sup) / sizeof(bad_sup[0]); i++) {
        QNodeBuf q; qn_init(&q, LP_TAG_KIND_DIV, bad_sup[i], &root_qb.qn);
        LpComputedStyle s;
        lpcss_cascade_compute(sheet, &q.qn, &root_s, vp, &s);
        CHECK(s.background_color == 0xFF3B82F6u, "@supports %s should be false (got 0x%08x)", bad_sup[i], s.background_color);
        lp_computed_style_free(&s);
        qn_free(&q);
    }

    /* 2. Parsing & inheritance & var() & CSS-wide keywords */
    {
        QNodeBuf p_qb; qn_init(&p_qb, LP_TAG_KIND_DIV, "wm-vrl-up", &root_qb.qn);
        LpComputedStyle p_s;
        lpcss_cascade_compute(sheet, &p_qb.qn, &root_s, vp, &p_s);
        CHECK(p_s.writing_mode == LP_WM_VERTICAL_RL, "wm-vrl-up writing_mode == VERTICAL_RL");
        CHECK(p_s.text_orientation == LP_TEXT_ORIENT_UPRIGHT, "wm-vrl-up text_orientation == UPRIGHT");

        QNodeBuf c_inh; qn_init(&c_inh, LP_TAG_KIND_DIV, "", &p_qb.qn);
        LpComputedStyle s_inh;
        lpcss_cascade_compute(sheet, &c_inh.qn, &p_s, vp, &s_inh);
        CHECK(s_inh.writing_mode == LP_WM_VERTICAL_RL, "child inherits VERTICAL_RL");
        CHECK(s_inh.text_orientation == LP_TEXT_ORIENT_UPRIGHT, "child inherits UPRIGHT");
        lp_computed_style_free(&s_inh); qn_free(&c_inh);

        QNodeBuf c_init; qn_init(&c_init, LP_TAG_KIND_DIV, "wm-init", &p_qb.qn);
        LpComputedStyle s_init;
        lpcss_cascade_compute(sheet, &c_init.qn, &p_s, vp, &s_init);
        CHECK(s_init.writing_mode == LP_WM_HORIZONTAL_TB, "writing-mode: initial resets to HORIZONTAL_TB");
        CHECK(s_init.text_orientation == LP_TEXT_ORIENT_MIXED, "text-orientation: initial resets to MIXED");
        lp_computed_style_free(&s_init); qn_free(&c_init);

        QNodeBuf c_var; qn_init(&c_var, LP_TAG_KIND_DIV, "wm-var", &root_qb.qn);
        LpComputedStyle s_var;
        lpcss_cascade_compute(sheet, &c_var.qn, &root_s, vp, &s_var);
        CHECK(s_var.writing_mode == LP_WM_VERTICAL_LR, "writing-mode: var(--wm) resolves to VERTICAL_LR");
        CHECK_NEAR(lp_len_resolve(s_var.height, 0.0f), 111.0f, 0.01f, "var()-resolved vertical-lr maps inline-size->height");
        CHECK_NEAR(lp_len_resolve(s_var.width, 0.0f), 55.0f, 0.01f, "var()-resolved vertical-lr maps block-size->width");
        lp_computed_style_free(&s_var); qn_free(&c_var);

        QNodeBuf c_leg; qn_init(&c_leg, LP_TAG_KIND_DIV, "wm-legacy-tbrl", &root_qb.qn);
        LpComputedStyle s_leg;
        lpcss_cascade_compute(sheet, &c_leg.qn, &root_s, vp, &s_leg);
        CHECK(s_leg.writing_mode == LP_WM_VERTICAL_RL, "legacy tb-rl maps to VERTICAL_RL");
        lp_computed_style_free(&s_leg); qn_free(&c_leg);

        lp_computed_style_free(&p_s); qn_free(&p_qb);
    }

    /* 3. Full 5x2 Logical-to-Physical Mapping Matrix (exact Chrome 159 ground truth) */
    struct ModeCase {
        const char *cls;
        LpWritingMode wm;
        bool rtl;
        float w, h;
        float mt, mr, mb, ml;
        float pt, pr, pb, pl;
        float bt, br, bb, bl;
        float it, ir, ib, il;
        float r_tl, r_tr, r_br, r_bl;
        LpOverflow ox, oy;
    };
    const struct ModeCase cases[] = {
        { "m-htb-ltr", LP_WM_HORIZONTAL_TB, false, 120, 60,
          3, 2, 4, 1,   7, 6, 8, 5,   3, 2, 4, 1,   11, 10, 12, 9,
          13, 14, 16, 15,   LP_OVERFLOW_HIDDEN, LP_OVERFLOW_SCROLL },
        { "m-htb-rtl", LP_WM_HORIZONTAL_TB, true, 120, 60,
          3, 1, 4, 2,   7, 5, 8, 6,   3, 1, 4, 2,   11, 9, 12, 10,
          14, 13, 15, 16,   LP_OVERFLOW_HIDDEN, LP_OVERFLOW_SCROLL },
        { "m-vrl-ltr", LP_WM_VERTICAL_RL, false, 60, 120,
          1, 3, 2, 4,   5, 7, 6, 8,   1, 3, 2, 4,   9, 11, 10, 12,
          15, 13, 14, 16,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-vrl-rtl", LP_WM_VERTICAL_RL, true, 60, 120,
          2, 3, 1, 4,   6, 7, 5, 8,   2, 3, 1, 4,   10, 11, 9, 12,
          16, 14, 13, 15,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-vlr-ltr", LP_WM_VERTICAL_LR, false, 60, 120,
          1, 4, 2, 3,   5, 8, 6, 7,   1, 4, 2, 3,   9, 12, 10, 11,
          13, 15, 16, 14,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-vlr-rtl", LP_WM_VERTICAL_LR, true, 60, 120,
          2, 4, 1, 3,   6, 8, 5, 7,   2, 4, 1, 3,   10, 12, 9, 11,
          14, 16, 15, 13,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-srl-ltr", LP_WM_SIDEWAYS_RL, false, 60, 120,
          1, 3, 2, 4,   5, 7, 6, 8,   1, 3, 2, 4,   9, 11, 10, 12,
          15, 13, 14, 16,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-slr-ltr", LP_WM_SIDEWAYS_LR, false, 60, 120,
          2, 4, 1, 3,   6, 8, 5, 7,   2, 4, 1, 3,   10, 12, 9, 11,
          14, 16, 15, 13,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
        { "m-slr-rtl", LP_WM_SIDEWAYS_LR, true, 60, 120,
          1, 4, 2, 3,   5, 8, 6, 7,   1, 4, 2, 3,   9, 12, 10, 11,
          13, 15, 16, 14,   LP_OVERFLOW_SCROLL, LP_OVERFLOW_HIDDEN },
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        const struct ModeCase *mc = &cases[i];
        QNodeBuf q; qn_init(&q, LP_TAG_KIND_DIV, mc->cls, &root_qb.qn);
        LpComputedStyle s;
        lpcss_cascade_compute(sheet, &q.qn, &root_s, vp, &s);
        CHECK(s.writing_mode == mc->wm, "%s writing_mode", mc->cls);
        CHECK(s.direction_rtl == mc->rtl, "%s direction_rtl", mc->cls);
        CHECK_NEAR(lp_len_resolve(s.width, 0), mc->w, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.height, 0), mc->h, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.margin_top, 0), mc->mt, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.margin_right, 0), mc->mr, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.margin_bottom, 0), mc->mb, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.margin_left, 0), mc->ml, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.padding_top, 0), mc->pt, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.padding_right, 0), mc->pr, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.padding_bottom, 0), mc->pb, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.padding_left, 0), mc->pl, 0.01f, mc->cls);
        CHECK_NEAR(s.border_top, mc->bt, 0.01f, mc->cls);
        CHECK_NEAR(s.border_right, mc->br, 0.01f, mc->cls);
        CHECK_NEAR(s.border_bottom, mc->bb, 0.01f, mc->cls);
        CHECK_NEAR(s.border_left, mc->bl, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.top, 0), mc->it, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.right, 0), mc->ir, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.bottom, 0), mc->ib, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.left, 0), mc->il, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.radii[0], 0), mc->r_tl, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.radii[1], 0), mc->r_tr, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.radii[2], 0), mc->r_br, 0.01f, mc->cls);
        CHECK_NEAR(lp_len_resolve(s.radii[3], 0), mc->r_bl, 0.01f, mc->cls);
        CHECK(s.overflow_x == mc->ox, "%s overflow_x", mc->cls);
        CHECK(s.overflow_y == mc->oy, "%s overflow_y", mc->cls);
        lp_computed_style_free(&s);
        qn_free(&q);
    }

    /* 4. Cascade precedence: logical vs physical */
    {
        QNodeBuf q1; qn_init(&q1, LP_TAG_KIND_DIV, "casc-1", &root_qb.qn);
        LpComputedStyle s1; lpcss_cascade_compute(sheet, &q1.qn, &root_s, vp, &s1);
        CHECK_NEAR(lp_len_resolve(s1.width, 0), 80.0f, 0.01f, "casc-1 block-size after width wins");
        lp_computed_style_free(&s1); qn_free(&q1);

        QNodeBuf q2; qn_init(&q2, LP_TAG_KIND_DIV, "casc-2", &root_qb.qn);
        LpComputedStyle s2; lpcss_cascade_compute(sheet, &q2.qn, &root_s, vp, &s2);
        CHECK_NEAR(lp_len_resolve(s2.width, 0), 40.0f, 0.01f, "casc-2 width after block-size wins");
        lp_computed_style_free(&s2); qn_free(&q2);

        QNodeBuf q4; qn_init(&q4, LP_TAG_KIND_DIV, "casc-4", &root_qb.qn);
        LpComputedStyle s4; lpcss_cascade_compute(sheet, &q4.qn, &root_s, vp, &s4);
        CHECK_NEAR(lp_len_resolve(s4.width, 0), 80.0f, 0.01f, "casc-4 block-size !important wins over width");
        lp_computed_style_free(&s4); qn_free(&q4);
    }

    /* 5. Logical viewport units vi / vb */
    {
        QNodeBuf qh; qn_init(&qh, LP_TAG_KIND_DIV, "vp-htb", &root_qb.qn);
        LpComputedStyle sh; lpcss_cascade_compute(sheet, &qh.qn, &root_s, vp, &sh);
        CHECK_NEAR(lp_len_resolve(sh.width, 0), 80.0f, 0.01f, "htb 10vi == 80px");
        CHECK_NEAR(lp_len_resolve(sh.height, 0), 60.0f, 0.01f, "htb 10vb == 60px");
        lp_computed_style_free(&sh); qn_free(&qh);

        QNodeBuf qv; qn_init(&qv, LP_TAG_KIND_DIV, "vp-vrl", &root_qb.qn);
        LpComputedStyle sv; lpcss_cascade_compute(sheet, &qv.qn, &root_s, vp, &sv);
        CHECK_NEAR(lp_len_resolve(sv.width, 0), 60.0f, 0.01f, "vrl 10vi == 60px");
        CHECK_NEAR(lp_len_resolve(sv.height, 0), 80.0f, 0.01f, "vrl 10vb == 80px");
        lp_computed_style_free(&sv); qn_free(&qv);
    }

    lp_computed_style_free(&root_s);
    qn_free(&root_qb);
}

static void test_layout_and_cq(const LpCssStylesheet *sheet) {
    LpTextMeasurer *tm = make_mock_measurer();
    LpViewMirror mirror;
    lp_mirror_init(&mirror);

    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Orthogonal auto-width vertical-rl block with 2 x 30px children */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "ortho");
    lc_add(&mirror, LC_CONTAINER, 11, 10, NULL, "ortho-kid");
    lc_add(&mirror, LC_CONTAINER, 12, 10, NULL, "ortho-kid");

    /* vertical-lr block progression */
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "vlr-box");
    lc_add(&mirror, LC_CONTAINER, 21, 20, NULL, "ortho-kid");
    lc_add(&mirror, LC_CONTAINER, 22, 20, NULL, "ortho-kid");

    /* sideways-lr inline-reversed bottom-start + margin-inline:auto */
    lc_add(&mirror, LC_CONTAINER, 30, 1, NULL, "slr-box");
    lc_add(&mirror, LC_CONTAINER, 31, 30, NULL, "fix-30-40");
    lc_add(&mirror, LC_CONTAINER, 32, 30, NULL, "fix-30-40 mi-auto");

    /* Vertical Flex row & column */
    lc_add(&mirror, LC_CONTAINER, 40, 1, NULL, "vflex-r");
    lc_add(&mirror, LC_CONTAINER, 41, 40, NULL, "fix-30-40");
    lc_add(&mirror, LC_CONTAINER, 42, 40, NULL, "fix-30-40");

    lc_add(&mirror, LC_CONTAINER, 50, 1, NULL, "vflex-c");
    lc_add(&mirror, LC_CONTAINER, 51, 50, NULL, "fix-30-40");
    lc_add(&mirror, LC_CONTAINER, 52, 50, NULL, "fix-30-40");

    /* Vertical Grid */
    lc_add(&mirror, LC_CONTAINER, 60, 1, NULL, "vgrid");
    lc_add(&mirror, LC_CONTAINER, 61, 60, NULL, "");
    lc_add(&mirror, LC_CONTAINER, 62, 60, NULL, "");
    lc_add(&mirror, LC_CONTAINER, 63, 60, NULL, "");
    lc_add(&mirror, LC_CONTAINER, 64, 60, NULL, "");

    /* Upright vs Sideways text sizing */
    lc_add(&mirror, LC_CONTAINER, 70, 1, NULL, "txt-up");
    lc_add(&mirror, LC_TEXT,      71, 70, "ABC", NULL);
    lc_add(&mirror, LC_CONTAINER, 72, 1, NULL, "txt-srl-up");
    lc_add(&mirror, LC_TEXT,      73, 72, "ABC", NULL);

    /* Container Queries in vertical-rl (inline-size=220px, block-size=100px) */
    lc_add(&mirror, LC_CONTAINER, 80, 1, NULL, "cq-is");
    lc_add(&mirror, LC_CONTAINER, 81, 80, NULL, "probe-q q-is");
    lc_add(&mirror, LC_CONTAINER, 82, 80, NULL, "probe-q q-bs");

    lc_add(&mirror, LC_CONTAINER, 90, 1, NULL, "cq-sz");
    lc_add(&mirror, LC_CONTAINER, 91, 90, NULL, "probe-q q-is");
    lc_add(&mirror, LC_CONTAINER, 92, 90, NULL, "probe-q q-bs");
    lc_add(&mirror, LC_CONTAINER, 93, 90, NULL, "cq-units-v");
    lc_add(&mirror, LC_CONTAINER, 94, 90, NULL, "cq-units-h");

    LpViewport vp = lp_viewport_make(640.0f, 1200.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &mirror, sheet, tm, vp, &inter);

    const LpLayoutNode *n;
    /* Orthogonal auto-width vertical-rl */
    n = lp_styled_doc_find_by_id(&doc, 10); CHECK(n != NULL, "o1 exists");
    if (n) { CHECK_NEAR(n->width, 60.0f, 0.5f, "o1.w"); CHECK_NEAR(n->height, 100.0f, 0.5f, "o1.h"); }
    n = lp_styled_doc_find_by_id(&doc, 11);
    if (n) { CHECK_NEAR(n->x, 30.0f, 0.5f, "o1a.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "o1a.y"); CHECK_NEAR(n->height, 100.0f, 0.5f, "o1a.h"); }
    n = lp_styled_doc_find_by_id(&doc, 12);
    if (n) { CHECK_NEAR(n->x, 0.0f, 0.5f, "o1b.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "o1b.y"); CHECK_NEAR(n->height, 100.0f, 0.5f, "o1b.h"); }

    /* vertical-lr */
    n = lp_styled_doc_find_by_id(&doc, 21); if (n) CHECK_NEAR(n->x, 0.0f, 0.5f, "vlr_a.x");
    n = lp_styled_doc_find_by_id(&doc, 22); if (n) CHECK_NEAR(n->x, 30.0f, 0.5f, "vlr_b.x");

    /* sideways-lr inline-reversed & margin-inline:auto */
    n = lp_styled_doc_find_by_id(&doc, 31);
    if (n) { CHECK_NEAR(n->x, 0.0f, 0.5f, "slr_a.x"); CHECK_NEAR(n->y, 80.0f, 0.5f, "slr_a.y (bottom-start)"); }
    n = lp_styled_doc_find_by_id(&doc, 32);
    if (n) { CHECK_NEAR(n->x, 30.0f, 0.5f, "slr_c.x"); CHECK_NEAR(n->y, 40.0f, 0.5f, "slr_c.y (centered)"); }

    /* Vertical flex row */
    n = lp_styled_doc_find_by_id(&doc, 41);
    if (n) { CHECK_NEAR(n->x, 130.0f, 0.5f, "fr1.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "fr1.y"); }
    n = lp_styled_doc_find_by_id(&doc, 42);
    if (n) { CHECK_NEAR(n->x, 130.0f, 0.5f, "fr2.x"); CHECK_NEAR(n->y, 50.0f, 0.5f, "fr2.y"); }

    /* Vertical flex column */
    n = lp_styled_doc_find_by_id(&doc, 51);
    if (n) { CHECK_NEAR(n->x, 130.0f, 0.5f, "fc1.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "fc1.y"); }
    n = lp_styled_doc_find_by_id(&doc, 52);
    if (n) { CHECK_NEAR(n->x, 90.0f, 0.5f, "fc2.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "fc2.y"); }

    /* Vertical grid */
    n = lp_styled_doc_find_by_id(&doc, 61);
    if (n) { CHECK_NEAR(n->x, 130.0f, 0.5f, "g1.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "g1.y"); CHECK_NEAR(n->width, 30.0f, 0.5f, "g1.w"); CHECK_NEAR(n->height, 40.0f, 0.5f, "g1.h"); }
    n = lp_styled_doc_find_by_id(&doc, 62);
    if (n) { CHECK_NEAR(n->x, 130.0f, 0.5f, "g2.x"); CHECK_NEAR(n->y, 50.0f, 0.5f, "g2.y"); CHECK_NEAR(n->width, 30.0f, 0.5f, "g2.w"); CHECK_NEAR(n->height, 50.0f, 0.5f, "g2.h"); }
    n = lp_styled_doc_find_by_id(&doc, 63);
    if (n) { CHECK_NEAR(n->x, 82.0f, 0.5f, "g3.x"); CHECK_NEAR(n->y, 0.0f, 0.5f, "g3.y"); CHECK_NEAR(n->width, 40.0f, 0.5f, "g3.w"); CHECK_NEAR(n->height, 40.0f, 0.5f, "g3.h"); }
    n = lp_styled_doc_find_by_id(&doc, 64);
    if (n) { CHECK_NEAR(n->x, 82.0f, 0.5f, "g4.x"); CHECK_NEAR(n->y, 50.0f, 0.5f, "g4.y"); CHECK_NEAR(n->width, 40.0f, 0.5f, "g4.w"); CHECK_NEAR(n->height, 50.0f, 0.5f, "g4.h"); }

    /* Upright vs sideways-rl text */
    n = lp_styled_doc_find_by_id(&doc, 70);
    if (n) { CHECK_NEAR(n->width, 20.0f, 0.5f, "t_up.w"); CHECK_NEAR(n->height, 57.0f, 0.5f, "t_up.h (3*19)"); }
    n = lp_styled_doc_find_by_id(&doc, 72);
    if (n) { CHECK_NEAR(n->width, 20.0f, 0.5f, "t_srl_up.w"); CHECK_NEAR(n->height, 24.0f, 0.5f, "t_srl_up.h (sideways 3*8)"); }

    /* Container queries in vertical-rl */
    n = lp_styled_doc_find_by_id(&doc, 81); if (n) CHECK(n->style.color == 0xFF010000u, "cq-is inline-size > 150px matched (got 0x%08x)", n->style.color);
    n = lp_styled_doc_find_by_id(&doc, 82); if (n) CHECK(n->style.color == 0xFF000000u, "cq-is block-size < 150px did NOT match (got 0x%08x)", n->style.color);
    n = lp_styled_doc_find_by_id(&doc, 91); if (n) CHECK(n->style.color == 0xFF010000u, "cq-sz inline-size > 150px matched (got 0x%08x)", n->style.color);
    n = lp_styled_doc_find_by_id(&doc, 92); if (n) CHECK(n->style.color == 0xFF010100u, "cq-sz block-size < 150px matched (got 0x%08x)", n->style.color);
    n = lp_styled_doc_find_by_id(&doc, 93);
    if (n) {
        CHECK_NEAR(lp_len_resolve(n->style.width, 0), 22.0f, 0.5f, "sz_vu 10cqi == 22px (vertical self)");
        CHECK_NEAR(lp_len_resolve(n->style.height, 0), 10.0f, 0.5f, "sz_vu 10cqb == 10px (vertical self)");
    }
    n = lp_styled_doc_find_by_id(&doc, 94);
    if (n) {
        CHECK_NEAR(lp_len_resolve(n->style.width, 0), 10.0f, 0.5f, "sz_hu 10cqi == 10px (horizontal self in vertical container)");
        CHECK_NEAR(lp_len_resolve(n->style.height, 0), 22.0f, 0.5f, "sz_hu 10cqb == 22px (horizontal self in vertical container)");
    }

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy_callbacks(tm);
}

static void test_tailwind_v4(const LpCssStylesheet *tw_sheet) {
    LpTextMeasurer *tm = make_mock_measurer();
    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL,
        "[writing-mode:vertical-rl] [text-orientation:upright] ps-4 pe-2 ms-auto me-auto border-s-4 rounded-ss-lg");
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL,
        "[writing-mode:sideways-lr] ps-4 border-e-2 rounded-ee-sm");

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    uint32_t diag_cnt = 0;
    LpCssDiagnosticOptions dopts = { count_diag_cb, &diag_cnt, "m8s-tw4" };
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeFrameReport rep;
    memset(&rep, 0, sizeof(rep));
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &mirror, tw_sheet, tm, vp, &inter,
                                                    NULL, 0, &dopts, true, &rep, &err);
    CHECK(st == LP_NATIVE_READY, "TW4 styled_doc_build_checked succeeded (st=%d msg=%s)", (int)st, err.message);
    CHECK(diag_cnt == 0 && rep.diagnostic_count == 0 && rep.unresolved_css_count == 0,
          "Tailwind v4 vertical writing-mode + logical utilities produced 0 diagnostics (diag=%u rep=%zu unres=%zu)",
          diag_cnt, rep.diagnostic_count, rep.unresolved_css_count);

    const LpLayoutNode *n1 = lp_styled_doc_find_by_id(&doc, 10);
    CHECK(n1 != NULL, "TW4 element 1 exists");
    if (n1) {
        const LpComputedStyle *s1 = &n1->style;
        CHECK(s1->writing_mode == LP_WM_VERTICAL_RL, "TW4 [writing-mode:vertical-rl]");
        CHECK(s1->text_orientation == LP_TEXT_ORIENT_UPRIGHT, "TW4 [text-orientation:upright]");
        CHECK_NEAR(lp_len_resolve(s1->padding_top, 0), 16.0f, 0.01f, "TW4 ps-4 in vertical-rl -> padding-top 16px");
        CHECK_NEAR(lp_len_resolve(s1->padding_bottom, 0), 8.0f, 0.01f, "TW4 pe-2 in vertical-rl -> padding-bottom 8px");
        CHECK(lp_len_is_auto(s1->margin_top) && lp_len_is_auto(s1->margin_bottom), "TW4 ms-auto me-auto -> margin-top/bottom auto");
        CHECK_NEAR(s1->border_top, 4.0f, 0.01f, "TW4 border-s-4 in vertical-rl -> border-top 4px");
        CHECK_NEAR(lp_len_resolve(s1->radii[1], 0), 8.0f, 0.01f, "TW4 rounded-ss-lg in vertical-rl -> top-right radius 8px");
    }

    const LpLayoutNode *n2 = lp_styled_doc_find_by_id(&doc, 20);
    CHECK(n2 != NULL, "TW4 element 2 exists");
    if (n2) {
        const LpComputedStyle *s2 = &n2->style;
        CHECK(s2->writing_mode == LP_WM_SIDEWAYS_LR, "TW4 [writing-mode:sideways-lr]");
        CHECK_NEAR(lp_len_resolve(s2->padding_bottom, 0), 16.0f, 0.01f, "TW4 ps-4 in sideways-lr -> padding-bottom 16px");
        CHECK_NEAR(s2->border_top, 2.0f, 0.01f, "TW4 border-e-2 in sideways-lr -> border-top 2px");
        CHECK_NEAR(lp_len_resolve(s2->radii[1], 0), 4.0f, 0.01f, "TW4 rounded-ee-sm in sideways-lr -> top-right radius 4px");
    }

    lp_styled_doc_free(&doc);
    lp_mirror_free(&mirror);
    lp_measurer_destroy_callbacks(tm);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <m8s_cases.lpcss> <m8s_tw4.lpcss>\n", argv[0]);
        return 2;
    }
    size_t len1 = 0, len2 = 0;
    uint8_t *b1 = read_file_bytes(argv[1], &len1);
    uint8_t *b2 = read_file_bytes(argv[2], &len2);
    CHECK(b1 != NULL && len1 > 0, "loaded m8s_cases.lpcss");
    CHECK(b2 != NULL && len2 > 0, "loaded m8s_tw4.lpcss");
    LpCssStylesheet s1, s2;
    memset(&s1, 0, sizeof(s1));
    memset(&s2, 0, sizeof(s2));
    char err1[256] = {0}, err2[256] = {0};
    bool ok1 = b1 && lpcss_parse(b1, len1, &s1, err1, sizeof(err1));
    bool ok2 = b2 && lpcss_parse(b2, len2, &s2, err2, sizeof(err2));
    CHECK(ok1, "parsed m8s_cases.lpcss (%s)", err1);
    CHECK(ok2, "parsed m8s_tw4.lpcss (%s)", err2);
    if (ok1) {
        test_supports_and_cascade(&s1);
        test_layout_and_cq(&s1);
        lpcss_stylesheet_free(&s1);
    }
    if (ok2) {
        test_tailwind_v4(&s2);
        lpcss_stylesheet_free(&s2);
    }
    free(b1);
    free(b2);
    printf("M8s unit + TW4 checks: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
