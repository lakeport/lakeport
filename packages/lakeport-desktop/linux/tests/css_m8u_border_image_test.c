/*
 * M8u CSS Backgrounds & Borders Level 3 §6 border-image Family Unit + Pixel + Live TW4 Suite.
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
    double _a = (double)(actual), _e = (double)(expect), _t = (double)(tol); \
    if (isfinite(_a) && fabs(_a - _e) <= _t) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s got %.3f expected %.3f (tol %.3f)\n", \
                           __FILE__, __LINE__, (label), _a, _e, _t); } \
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

static bool build_doc(LpStyledDocument *doc, const LpViewMirror *m, const LpCssStylesheet *sh,
                      LpTextMeasurer *tm, LpNativeFrameReport *out_rep) {
    LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeError err;
    memset(out_rep, 0, sizeof(*out_rep));
    memset(&err, 0, sizeof(err));
    lp_styled_doc_init(doc);
    LpNativeStatus st = lp_styled_doc_build_checked(doc, m, sh, tm, vp, &inter,
                                                    NULL, 0,
                                                    NULL, false, out_rep, &err);
    CHECK(st == LP_NATIVE_READY, "doc build ready (got %d: %s)", (int)st, err.message);
    return st == LP_NATIVE_READY;
}

static void test_cascade_and_shorthands(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");

    const char *classes[] = {
        "bi-init",          /* 2 */
        "bi-long-url",      /* 3 */
        "bi-long-grad",     /* 4 */
        "bi-slice-1",       /* 5 */
        "bi-slice-2-fill",  /* 6 */
        "bi-slice-3",       /* 7 */
        "bi-slice-4-pre",   /* 8 */
        "bi-width-mix",     /* 9 */
        "bi-width-em",      /* 10 */
        "bi-outset-mix",    /* 11 */
        "bi-repeat-1",      /* 12 */
        "bi-repeat-2",      /* 13 */
        "bi-sh-full",       /* 14 */
        "bi-sh-reorder",    /* 15 */
        "bi-sh-skip-w",     /* 16 */
        "bi-sh-attached",   /* 17 */
        "bi-sh-reset",      /* 18 */
        "bi-border-reset",  /* 19 */
        "bi-border-keep",   /* 20 */
        "bi-bad-slice",     /* 21 */
        "bi-bad-width",     /* 22 */
        "bi-bad-outset",    /* 23 */
        "bi-bad-repeat",    /* 24 */
        "bi-bad-sh",        /* 25 */
        "bi-parent",        /* 26 */
        "bi-all-init",      /* 27 */
        "bi-var-ok",        /* 28 */
        "bi-var-iacvt",     /* 29 */
        "bi-var-slice-ok",  /* 30 */
        "bi-var-slice-bad", /* 31 */
        "sup-src",          /* 32 */
        "sup-slice",        /* 33 */
        "sup-width",        /* 34 */
        "sup-outset",       /* 35 */
        "sup-repeat",       /* 36 */
        "sup-sh",           /* 37 */
        "sup-bad-slice",    /* 38 */
        "sup-bad-outset",   /* 39 */
        "sup-bad-repeat",   /* 40 */
        "sup-bad-sh",       /* 41 */
        "bi-calc-slice",    /* 42 */
        "bi-conic"          /* 43 */
    };
    const int n_nodes = (int)(sizeof(classes) / sizeof(classes[0]));
    for (int i = 0; i < n_nodes; i++) {
        lc_add(&m, LC_CONTAINER, i + 2, 1, NULL, classes[i]);
    }
    lc_add(&m, LC_CONTAINER, 100, 26, NULL, "bi-child-inh");
    lc_add(&m, LC_CONTAINER, 101, 26, NULL, "bi-child-init");
    lc_add(&m, LC_CONTAINER, 102, 26, NULL, "bi-child-unset");

    LpStyledDocument doc;
    LpNativeFrameReport rep;
    if (!build_doc(&doc, &m, sh, tm, &rep)) {
        lp_mirror_free(&m);
        return;
    }
    /* m8u_cases includes deliberate invalid-literal & IACVT var() rules (ids 21..25, 29, 31)
     * that record diagnostics by design; verify zero diagnostics on clean valid rules below
     * and in test_tailwind_v4. */
    CHECK(rep.diagnostic_count > 0, "deliberate invalid/IACVT rules reported diagnostics (%zu)", rep.diagnostic_count);

    /* Clean-only document check: zero diagnostics on all valid border-image declarations */
    {
        LpViewMirror mc;
        lp_mirror_init(&mc);
        lc_add(&mc, LC_CONTAINER, 1, -1, NULL, "stage");
        for (int i = 0; i < 19; i++) lc_add(&mc, LC_CONTAINER, i + 2, 1, NULL, classes[i]);
        lc_add(&mc, LC_CONTAINER, 26, 1, NULL, "bi-parent");
        lc_add(&mc, LC_CONTAINER, 27, 1, NULL, "bi-all-init");
        lc_add(&mc, LC_CONTAINER, 28, 1, NULL, "bi-var-ok");
        lc_add(&mc, LC_CONTAINER, 30, 1, NULL, "bi-var-slice-ok");
        for (int i = 30; i < n_nodes; i++) lc_add(&mc, LC_CONTAINER, i + 2, 1, NULL, classes[i]);
        LpStyledDocument dclean;
        LpNativeFrameReport rclean;
        if (build_doc(&dclean, &mc, sh, tm, &rclean)) {
            CHECK(rclean.diagnostic_count == 0, "clean valid border-image doc diagnostics == 0 (got %zu)", rclean.diagnostic_count);
            lp_styled_doc_free(&dclean);
        }
        lp_mirror_free(&mc);
    }

    /* 1. Initial values */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 2);
        CHECK(n != NULL, "bi-init found");
        if (n) {
            const LpCssBorderImage *bi = &n->style.border_image;
            CHECK(bi->source.kind == LP_MASK_IMG_NONE, "init source none");
            CHECK(!lp_border_image_is_active(bi), "init inactive");
            CHECK(bi->slice[0].is_pct && bi->slice[0].val == 100.0f, "init slice 100%%");
            CHECK(!bi->slice_fill, "init slice_fill false");
            CHECK(bi->width[0].kind == LP_BIW_NUMBER && bi->width[0].val == 1.0f, "init width 1");
            CHECK(bi->outset[0].kind == LP_BIO_NUMBER && bi->outset[0].val == 0.0f, "init outset 0");
            CHECK(bi->repeat_x == LP_BIR_STRETCH && bi->repeat_y == LP_BIR_STRETCH, "init stretch");
            CHECK_NEAR(lp_border_image_outset(&n->style), 0.0, 1e-4, "init max outset");
        }
    }

    /* 2. Longhand URL + Gradient sources */
    {
        const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, 3);
        CHECK(n && n->style.border_image.source.kind == LP_MASK_IMG_URL &&
              n->style.border_image.source.url &&
              strcmp(n->style.border_image.source.url, "frame.png") == 0,
              "bi-long-url url('frame.png')");
        const LpLayoutNode *g = lp_styled_doc_find_by_id(&doc, 4);
        CHECK(g && g->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              g->style.border_image.source.gradient != NULL,
              "bi-long-grad gradient");
        const LpLayoutNode *c = lp_styled_doc_find_by_id(&doc, 43);
        CHECK(c && c->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              c->style.border_image.source.gradient != NULL,
              "bi-conic gradient");
    }

    /* 3. Slice 1/2/3/4 values + fill before/after + calc */
    {
        const LpLayoutNode *s1 = lp_styled_doc_find_by_id(&doc, 5);
        CHECK(s1 && !s1->style.border_image.slice[0].is_pct &&
              fabsf(s1->style.border_image.slice[0].val - 12.0f) < 1e-3f &&
              fabsf(s1->style.border_image.slice[3].val - 12.0f) < 1e-3f &&
              !s1->style.border_image.slice_fill, "bi-slice-1: 12");

        const LpLayoutNode *s2 = lp_styled_doc_find_by_id(&doc, 6);
        CHECK(s2 && s2->style.border_image.slice_fill &&
              s2->style.border_image.slice[0].is_pct && fabsf(s2->style.border_image.slice[0].val - 20.0f) < 1e-3f &&
              !s2->style.border_image.slice[1].is_pct && fabsf(s2->style.border_image.slice[1].val - 15.0f) < 1e-3f &&
              s2->style.border_image.slice[2].is_pct && fabsf(s2->style.border_image.slice[2].val - 20.0f) < 1e-3f &&
              !s2->style.border_image.slice[3].is_pct && fabsf(s2->style.border_image.slice[3].val - 15.0f) < 1e-3f,
              "bi-slice-2-fill: 20%% 15 fill");

        const LpLayoutNode *s3 = lp_styled_doc_find_by_id(&doc, 7);
        CHECK(s3 && fabsf(s3->style.border_image.slice[0].val - 10.0f) < 1e-3f &&
              fabsf(s3->style.border_image.slice[1].val - 20.0f) < 1e-3f &&
              fabsf(s3->style.border_image.slice[2].val - 30.0f) < 1e-3f &&
              fabsf(s3->style.border_image.slice[3].val - 20.0f) < 1e-3f,
              "bi-slice-3: 10 20 30");

        const LpLayoutNode *s4 = lp_styled_doc_find_by_id(&doc, 8);
        CHECK(s4 && s4->style.border_image.slice_fill &&
              fabsf(s4->style.border_image.slice[0].val - 5.0f) < 1e-3f &&
              fabsf(s4->style.border_image.slice[1].val - 10.0f) < 1e-3f &&
              fabsf(s4->style.border_image.slice[2].val - 15.0f) < 1e-3f &&
              fabsf(s4->style.border_image.slice[3].val - 20.0f) < 1e-3f,
              "bi-slice-4-pre: fill 5 10 15 20");

        const LpLayoutNode *sc = lp_styled_doc_find_by_id(&doc, 42);
        CHECK(sc && sc->style.border_image.slice[0].is_pct &&
              fabsf(sc->style.border_image.slice[0].val - 25.0f) < 1e-3f,
              "bi-calc-slice: calc(10%% + 15%%)");
    }

    /* 4. Width & Outset & Repeat */
    {
        const LpLayoutNode *wm = lp_styled_doc_find_by_id(&doc, 9);
        CHECK(wm && wm->style.border_image.width[0].kind == LP_BIW_LENGTH &&
              fabsf(wm->style.border_image.width[0].val - 12.0f) < 1e-3f &&
              wm->style.border_image.width[1].kind == LP_BIW_PCT &&
              fabsf(wm->style.border_image.width[1].val - 10.0f) < 1e-3f &&
              wm->style.border_image.width[2].kind == LP_BIW_NUMBER &&
              fabsf(wm->style.border_image.width[2].val - 2.0f) < 1e-3f &&
              wm->style.border_image.width[3].kind == LP_BIW_AUTO,
              "bi-width-mix: 12px 10%% 2 auto");

        const LpLayoutNode *we = lp_styled_doc_find_by_id(&doc, 10);
        CHECK(we && we->style.border_image.width[0].kind == LP_BIW_LENGTH &&
              fabsf(we->style.border_image.width[0].val - 20.0f) < 1e-3f &&
              we->style.border_image.width[1].kind == LP_BIW_LENGTH &&
              fabsf(we->style.border_image.width[1].val - 16.0f) < 1e-3f,
              "bi-width-em: 1em (20px) 1rem (16px)");

        const LpLayoutNode *om = lp_styled_doc_find_by_id(&doc, 11);
        CHECK(om && om->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
              fabsf(om->style.border_image.outset[0].val - 6.0f) < 1e-3f &&
              om->style.border_image.outset[1].kind == LP_BIO_NUMBER &&
              fabsf(om->style.border_image.outset[1].val - 1.5f) < 1e-3f,
              "bi-outset-mix: 6px 1.5");
        if (om) CHECK_NEAR(lp_border_image_outset(&om->style), 15.0, 1e-3, "bi-outset-mix max outset (1.5 * 10px)");

        const LpLayoutNode *r1 = lp_styled_doc_find_by_id(&doc, 12);
        CHECK(r1 && r1->style.border_image.repeat_x == LP_BIR_ROUND &&
              r1->style.border_image.repeat_y == LP_BIR_ROUND, "bi-repeat-1: round");

        const LpLayoutNode *r2 = lp_styled_doc_find_by_id(&doc, 13);
        CHECK(r2 && r2->style.border_image.repeat_x == LP_BIR_REPEAT &&
              r2->style.border_image.repeat_y == LP_BIR_SPACE, "bi-repeat-2: repeat space");
    }

    /* 5. Shorthand variations + reset */
    {
        const LpLayoutNode *sh_n = lp_styled_doc_find_by_id(&doc, 14);
        CHECK(sh_n && sh_n->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              sh_n->style.border_image.slice_fill &&
              fabsf(sh_n->style.border_image.slice[0].val - 10.0f) < 1e-3f &&
              sh_n->style.border_image.width[0].kind == LP_BIW_LENGTH &&
              fabsf(sh_n->style.border_image.width[0].val - 14.0f) < 1e-3f &&
              sh_n->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
              fabsf(sh_n->style.border_image.outset[0].val - 4.0f) < 1e-3f &&
              sh_n->style.border_image.repeat_x == LP_BIR_ROUND &&
              sh_n->style.border_image.repeat_y == LP_BIR_SPACE,
              "bi-sh-full");

        const LpLayoutNode *re = lp_styled_doc_find_by_id(&doc, 15);
        CHECK(re && re->style.border_image.source.kind == LP_MASK_IMG_URL &&
              re->style.border_image.repeat_x == LP_BIR_SPACE &&
              re->style.border_image.repeat_y == LP_BIR_ROUND &&
              fabsf(re->style.border_image.slice[0].val - 25.0f) < 1e-3f &&
              re->style.border_image.slice[0].is_pct &&
              re->style.border_image.width[0].kind == LP_BIW_AUTO,
              "bi-sh-reorder (repeat slice/width source)");

        const LpLayoutNode *sw = lp_styled_doc_find_by_id(&doc, 16);
        CHECK(sw && sw->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(sw->style.border_image.slice[0].val - 12.0f) < 1e-3f &&
              sw->style.border_image.width[0].kind == LP_BIW_NUMBER &&
              fabsf(sw->style.border_image.width[0].val - 1.0f) < 1e-3f &&
              sw->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
              fabsf(sw->style.border_image.outset[0].val - 6.0f) < 1e-3f,
              "bi-sh-skip-w (slice / / outset resets width to 1)");

        const LpLayoutNode *at = lp_styled_doc_find_by_id(&doc, 17);
        CHECK(at && at->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(at->style.border_image.slice[0].val - 30.0f) < 1e-3f &&
              at->style.border_image.width[0].kind == LP_BIW_LENGTH &&
              fabsf(at->style.border_image.width[0].val - 12.0f) < 1e-3f &&
              at->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
              fabsf(at->style.border_image.outset[0].val - 4.0f) < 1e-3f,
              "bi-sh-attached (30/12px/4px)");

        const LpLayoutNode *rs = lp_styled_doc_find_by_id(&doc, 18);
        CHECK(rs && rs->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              rs->style.border_image.slice[0].is_pct &&
              fabsf(rs->style.border_image.slice[0].val - 100.0f) < 1e-3f &&
              !rs->style.border_image.slice_fill &&
              rs->style.border_image.repeat_x == LP_BIR_STRETCH,
              "bi-sh-reset resets omitted subproperties");
    }

    /* 6. border shorthand reset vs border-top/border-width non-reset */
    {
        const LpLayoutNode *br = lp_styled_doc_find_by_id(&doc, 19);
        CHECK(br && br->style.border_image.source.kind == LP_MASK_IMG_NONE &&
              !br->style.border_image.slice_fill &&
              br->style.border_image.slice[0].is_pct &&
              fabsf(br->style.border_image.slice[0].val - 100.0f) < 1e-3f &&
              br->style.border_image.repeat_x == LP_BIR_STRETCH,
              "border shorthand resets border-image-*");

        const LpLayoutNode *bk = lp_styled_doc_find_by_id(&doc, 20);
        CHECK(bk && bk->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(bk->style.border_image.slice[0].val - 15.0f) < 1e-3f &&
              bk->style.border_image.repeat_x == LP_BIR_ROUND,
              "border-top / border-width do NOT reset border-image-*");
    }

    /* 7. Invalid literal phase-1 fallback */
    {
        const LpLayoutNode *bs = lp_styled_doc_find_by_id(&doc, 21);
        CHECK(bs && fabsf(bs->style.border_image.slice[0].val - 12.0f) < 1e-3f, "bi-bad-slice fallback");
        const LpLayoutNode *bw = lp_styled_doc_find_by_id(&doc, 22);
        CHECK(bw && bw->style.border_image.width[0].kind == LP_BIW_LENGTH &&
              fabsf(bw->style.border_image.width[0].val - 10.0f) < 1e-3f, "bi-bad-width fallback");
        const LpLayoutNode *bo = lp_styled_doc_find_by_id(&doc, 23);
        CHECK(bo && bo->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
              fabsf(bo->style.border_image.outset[0].val - 5.0f) < 1e-3f, "bi-bad-outset fallback");
        const LpLayoutNode *brp = lp_styled_doc_find_by_id(&doc, 24);
        CHECK(brp && brp->style.border_image.repeat_x == LP_BIR_SPACE, "bi-bad-repeat fallback");
        const LpLayoutNode *bsh = lp_styled_doc_find_by_id(&doc, 25);
        CHECK(bsh && bsh->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(bsh->style.border_image.slice[0].val - 20.0f) < 1e-3f, "bi-bad-sh fallback");
    }

    /* 8. CSS-wide keywords + all: initial + var() + IACVT */
    {
        const LpLayoutNode *inh = lp_styled_doc_find_by_id(&doc, 100);
        CHECK(inh && inh->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(inh->style.border_image.slice[0].val - 18.0f) < 1e-3f &&
              inh->style.border_image.slice_fill &&
              inh->style.border_image.repeat_x == LP_BIR_ROUND,
              "explicit inherit copies parent border-image");

        const LpLayoutNode *ini = lp_styled_doc_find_by_id(&doc, 101);
        CHECK(ini && ini->style.border_image.source.kind == LP_MASK_IMG_NONE &&
              ini->style.border_image.slice[0].is_pct &&
              fabsf(ini->style.border_image.slice[0].val - 100.0f) < 1e-3f,
              "initial resets border-image");

        const LpLayoutNode *uns = lp_styled_doc_find_by_id(&doc, 102);
        CHECK(uns && uns->style.border_image.source.kind == LP_MASK_IMG_NONE &&
              uns->style.border_image.repeat_x == LP_BIR_STRETCH,
              "unset resets non-inherited border-image");

        const LpLayoutNode *ai = lp_styled_doc_find_by_id(&doc, 27);
        CHECK(ai && ai->style.border_image.source.kind == LP_MASK_IMG_NONE &&
              ai->style.border_image.repeat_x == LP_BIR_STRETCH,
              "all: initial resets border-image");

        const LpLayoutNode *vok = lp_styled_doc_find_by_id(&doc, 28);
        CHECK(vok && vok->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
              fabsf(vok->style.border_image.slice[0].val - 12.0f) < 1e-3f &&
              vok->style.border_image.repeat_x == LP_BIR_ROUND,
              "var() shorthand substitution");

        const LpLayoutNode *viac = lp_styled_doc_find_by_id(&doc, 29);
        CHECK(viac && viac->style.border_image.source.kind == LP_MASK_IMG_NONE &&
              viac->style.border_image.slice[0].is_pct &&
              fabsf(viac->style.border_image.slice[0].val - 100.0f) < 1e-3f,
              "var() shorthand IACVT resets to initial (not prior rule)");

        const LpLayoutNode *vsok = lp_styled_doc_find_by_id(&doc, 30);
        CHECK(vsok && fabsf(vsok->style.border_image.slice[0].val - 22.0f) < 1e-3f &&
              vsok->style.border_image.slice_fill, "var() border-image-slice valid");

        const LpLayoutNode *vsbad = lp_styled_doc_find_by_id(&doc, 31);
        CHECK(vsbad && vsbad->style.border_image.slice[0].is_pct &&
              fabsf(vsbad->style.border_image.slice[0].val - 100.0f) < 1e-3f,
              "var() border-image-slice IACVT -> initial 100%%");
    }

    /* 9. @supports positive & negative */
    {
        for (int id = 32; id <= 37; id++) {
            const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, id);
            CHECK(n && n->style.background_color == 0xFF10B981u,
                  "@supports positive id=%d got 0x%08x", id, n ? n->style.background_color : 0u);
        }
        for (int id = 38; id <= 41; id++) {
            const LpLayoutNode *n = lp_styled_doc_find_by_id(&doc, id);
            CHECK(n && n->style.background_color == 0xFF3B82F6u,
                  "@supports negative id=%d got 0x%08x", id, n ? n->style.background_color : 0u);
        }
    }

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

/* Build a 30x30 9-patch RGBA8 premultiplied external image with distinct solid regions (10px slices). */
static void make_patch30(uint8_t out[30 * 30 * 4]) {
    for (int y = 0; y < 30; y++) {
        int ry = (y < 10) ? 0 : (y < 20 ? 1 : 2);
        for (int x = 0; x < 30; x++) {
            int rx = (x < 10) ? 0 : (x < 20 ? 1 : 2);
            uint8_t r = 0, g = 0, b = 0, a = 255;
            if (ry == 0 && rx == 0)      { r = 240; g = 20;  b = 20;  } /* TL: red */
            else if (ry == 0 && rx == 1) { r = 20;  g = 220; b = 220; } /* T: cyan */
            else if (ry == 0 && rx == 2) { r = 20;  g = 220; b = 20;  } /* TR: green */
            else if (ry == 1 && rx == 0) { r = 160; g = 40;  b = 220; } /* L: purple */
            else if (ry == 1 && rx == 1) { r = 128; g = 128; b = 128; } /* M: gray */
            else if (ry == 1 && rx == 2) { r = 220; g = 40;  b = 200; } /* R: magenta */
            else if (ry == 2 && rx == 0) { r = 20;  g = 40;  b = 240; } /* BL: blue */
            else if (ry == 2 && rx == 1) { r = 240; g = 150; b = 20;  } /* B: orange */
            else                         { r = 240; g = 230; b = 20;  } /* BR: yellow */
            size_t idx = (size_t)(y * 30 + x) * 4u;
            out[idx + 0] = r;
            out[idx + 1] = g;
            out[idx + 2] = b;
            out[idx + 3] = a;
        }
    }
}

static bool px_near(const uint8_t *buf, uint32_t w, uint32_t x, uint32_t y,
                    uint8_t r, uint8_t g, uint8_t b, uint8_t a, int tol) {
    const uint8_t *p = buf + ((size_t)y * w + x) * 4u;
    return abs((int)p[0] - (int)r) <= tol &&
           abs((int)p[1] - (int)g) <= tol &&
           abs((int)p[2] - (int)b) <= tol &&
           abs((int)p[3] - (int)a) <= tol;
}

static void test_pixel_rasterizer(void) {
    uint8_t patch[30 * 30 * 4];
    make_patch30(patch);
    LpMaskExternalImage ext;
    ext.pixels = patch;
    ext.width = 30;
    ext.height = 30;
    ext.stride = 30 * 4;
    ext.format = LP_FILTER_FMT_RGBA8_PREMUL;

    LpCssBorderImage bi;
    lp_border_image_init(&bi);
    bi.source.kind = LP_MASK_IMG_URL;
    bi.source.url = strdup("patch.png");
    for (int i = 0; i < 4; i++) {
        bi.slice[i].val = 10.0f;
        bi.slice[i].is_pct = false;
    }

    LpMaskMetrics m;
    memset(&m, 0, sizeof(m));
    m.box_x = 0.0; m.box_y = 0.0;
    m.box_w = 80.0; m.box_h = 60.0;
    m.border_top = 10.0; m.border_right = 10.0; m.border_bottom = 10.0; m.border_left = 10.0;
    m.scale = 1.0;

    uint8_t buf[120 * 120 * 4];

    /* A. Unloaded URL -> returns false */
    CHECK(!lp_border_image_render_buffer(&bi, &m, NULL, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
          "unloaded URL returns false for border fallback");

    /* B. 9-patch without fill */
    CHECK(lp_border_image_render_buffer(&bi, &m, &ext, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
          "9-patch render no-fill");
    CHECK(px_near(buf, 80, 5, 5, 240, 20, 20, 255, 2), "TL red");
    CHECK(px_near(buf, 80, 40, 5, 20, 220, 220, 255, 2), "T cyan");
    CHECK(px_near(buf, 80, 75, 5, 20, 220, 20, 255, 2), "TR green");
    CHECK(px_near(buf, 80, 5, 30, 160, 40, 220, 255, 2), "L purple");
    CHECK(px_near(buf, 80, 40, 30, 0, 0, 0, 0, 0), "M transparent without fill");
    CHECK(px_near(buf, 80, 75, 30, 220, 40, 200, 255, 2), "R magenta");
    CHECK(px_near(buf, 80, 5, 55, 20, 40, 240, 255, 2), "BL blue");
    CHECK(px_near(buf, 80, 40, 55, 240, 150, 20, 255, 2), "B orange");
    CHECK(px_near(buf, 80, 75, 55, 240, 230, 20, 255, 2), "BR yellow");

    /* C. BGRA8 format parity */
    uint8_t bgra[80 * 60 * 4];
    CHECK(lp_border_image_render_buffer(&bi, &m, &ext, bgra, 80, 60, 80 * 4, LP_FILTER_FMT_BGRA8_PREMUL),
          "9-patch BGRA8 render");
    CHECK(px_near(bgra, 80, 5, 5, 20, 20, 240, 255, 2), "BGRA8 channel order TL red");
    CHECK(px_near(bgra, 80, 5, 55, 240, 40, 20, 255, 2), "BGRA8 channel order BL blue");

    /* D. With fill */
    bi.slice_fill = true;
    CHECK(lp_border_image_render_buffer(&bi, &m, &ext, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
          "9-patch render with fill");
    CHECK(px_near(buf, 80, 40, 30, 128, 128, 128, 255, 2), "M gray with fill");
    bi.slice_fill = false;

    /* E. Space repeat leaves transparent gaps */
    {
        LpMaskMetrics ms = m;
        ms.box_w = 55.0; ms.box_h = 55.0;
        bi.repeat_x = LP_BIR_SPACE;
        bi.repeat_y = LP_BIR_SPACE;
        CHECK(lp_border_image_render_buffer(&bi, &ms, &ext, buf, 55, 55, 55 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "space repeat render");
        CHECK(px_near(buf, 55, 10, 5, 0, 0, 0, 0, 0), "space repeat first gap transparent");
        CHECK(px_near(buf, 55, 15, 5, 20, 220, 220, 255, 2), "space repeat tile cyan");
        bi.repeat_x = LP_BIR_STRETCH;
        bi.repeat_y = LP_BIR_STRETCH;
    }

    /* F. Proportional width downscaling */
    {
        LpMaskMetrics md = m;
        md.box_w = 100.0; md.box_h = 100.0;
        for (int i = 0; i < 4; i++) {
            bi.width[i].kind = LP_BIW_LENGTH;
            bi.width[i].val = 80.0f;
        }
        CHECK(lp_border_image_render_buffer(&bi, &md, &ext, buf, 100, 100, 100 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "proportional width downscale render");
        CHECK(px_near(buf, 100, 48, 48, 240, 20, 20, 255, 2), "downscaled TL reaches (48,48)");
        CHECK(px_near(buf, 100, 52, 48, 20, 220, 20, 255, 2), "downscaled TR starts at x=50");
        CHECK(px_near(buf, 100, 48, 52, 20, 40, 240, 255, 2), "downscaled BL starts at y=50");
        CHECK(px_near(buf, 100, 52, 52, 240, 230, 20, 255, 2), "downscaled BR starts at (50,50)");
        for (int i = 0; i < 4; i++) {
            bi.width[i].kind = LP_BIW_NUMBER;
            bi.width[i].val = 1.0f;
        }
    }

    /* G. slice > 50% (slice=20 on 30x30): corners paint, middle edges are empty */
    {
        for (int i = 0; i < 4; i++) bi.slice[i].val = 20.0f;
        CHECK(lp_border_image_render_buffer(&bi, &m, &ext, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "slice > 50%% render");
        CHECK(px_near(buf, 80, 2, 2, 240, 20, 20, 255, 2), "slice>50%% TL corner still paints");
        CHECK(px_near(buf, 80, 40, 5, 0, 0, 0, 0, 0), "slice>50%% top edge empty");
        CHECK(px_near(buf, 80, 5, 30, 0, 0, 0, 0, 0), "slice>50%% left edge empty");
        for (int i = 0; i < 4; i++) bi.slice[i].val = 10.0f;
    }

    /* H. border-style: none (border_* = 0): width:1 -> empty; width:12px -> paints! */
    {
        LpMaskMetrics mn = m;
        mn.border_top = mn.border_right = mn.border_bottom = mn.border_left = 0.0;
        CHECK(lp_border_image_render_buffer(&bi, &mn, &ext, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "border-none default width render");
        CHECK(px_near(buf, 80, 5, 5, 0, 0, 0, 0, 0), "border-none + width:1 -> invisible");
        for (int i = 0; i < 4; i++) { bi.width[i].kind = LP_BIW_LENGTH; bi.width[i].val = 12.0f; }
        CHECK(lp_border_image_render_buffer(&bi, &mn, &ext, buf, 80, 60, 80 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "border-none explicit 12px width render");
        CHECK(px_near(buf, 80, 5, 5, 240, 20, 20, 255, 2), "border-none + width:12px -> TL red");
        for (int i = 0; i < 4; i++) { bi.width[i].kind = LP_BIW_NUMBER; bi.width[i].val = 1.0f; }
    }

    /* I. border-image-outset: 10px pushes border-image-area outside box */
    {
        for (int i = 0; i < 4; i++) { bi.outset[i].kind = LP_BIO_LENGTH; bi.outset[i].val = 10.0f; }
        double trbl[4] = {0};
        lp_border_image_resolved_outsets(&bi, 10, 10, 10, 10, trbl);
        CHECK_NEAR(trbl[0], 10.0, 1e-4, "resolved outset top 10");
        LpMaskMetrics mo = m;
        mo.box_x = 10.0; mo.box_y = 10.0;
        CHECK(lp_border_image_render_buffer(&bi, &mo, &ext, buf, 100, 80, 100 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "outset 10px render");
        CHECK(px_near(buf, 100, 5, 5, 240, 20, 20, 255, 2), "outset TL corner at buffer (5,5)");
        CHECK(px_near(buf, 100, 15, 15, 0, 0, 0, 0, 0), "outset inner box (15,15) transparent");
    }

    lp_border_image_free(&bi);
}

static void test_tailwind_v4(const LpCssStylesheet *sh, LpTextMeasurer *tm) {
    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&m, LC_CONTAINER, 2, 1, NULL,
           "w-[160px] h-[80px] border-[10px] border-solid [border-image:linear-gradient(90deg,#ef4444,#3b82f6)_1]");
    lc_add(&m, LC_CONTAINER, 3, 1, NULL,
           "w-[120px] h-[60px] border-[8px] border-solid [border-image-source:linear-gradient(180deg,#10b981,#f59e0b)] [border-image-slice:10_fill] [border-image-width:12px] [border-image-outset:4px] [border-image-repeat:round_space]");

    LpStyledDocument doc;
    LpNativeFrameReport rep;
    if (!build_doc(&doc, &m, sh, tm, &rep)) {
        lp_mirror_free(&m);
        return;
    }
    CHECK(rep.diagnostic_count == 0, "tw4 diagnostics == 0 (got %zu)", rep.diagnostic_count);

    const LpLayoutNode *na = lp_styled_doc_find_by_id(&doc, 2);
    CHECK(na && na->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
          !na->style.border_image.slice[0].is_pct &&
          fabsf(na->style.border_image.slice[0].val - 1.0f) < 1e-3f,
          "tw4 [border-image:linear-gradient(...)_1]");

    if (na) {
        LpMaskMetrics bm;
        memset(&bm, 0, sizeof(bm));
        bm.box_w = 160.0; bm.box_h = 80.0;
        bm.border_top = bm.border_right = bm.border_bottom = bm.border_left = 10.0;
        bm.scale = 1.0;
        uint8_t *buf = (uint8_t *)calloc(160u * 80u * 4u, 1u);
        CHECK(buf && lp_border_image_render_buffer(&na->style.border_image, &bm, NULL,
                                                   buf, 160, 80, 160 * 4, LP_FILTER_FMT_RGBA8_PREMUL),
              "tw4 gradient border-image render");
        if (buf) {
            const uint8_t *pl = buf + (40u * 160u + 2u) * 4u;
            const uint8_t *pr = buf + (40u * 160u + 157u) * 4u;
            const uint8_t *pm = buf + (40u * 160u + 80u) * 4u;
            CHECK(pl[0] > 200 && pl[2] < 100 && pl[3] == 255, "tw4 left border red (%u,%u,%u,%u)", pl[0], pl[1], pl[2], pl[3]);
            CHECK(pr[2] > 200 && pr[0] < 100 && pr[3] == 255, "tw4 right border blue (%u,%u,%u,%u)", pr[0], pr[1], pr[2], pr[3]);
            CHECK(pm[3] == 0, "tw4 center transparent without fill (a=%u)", pm[3]);
            free(buf);
        }
    }

    const LpLayoutNode *nb = lp_styled_doc_find_by_id(&doc, 3);
    CHECK(nb && nb->style.border_image.source.kind == LP_MASK_IMG_GRADIENT &&
          nb->style.border_image.slice_fill &&
          fabsf(nb->style.border_image.slice[0].val - 10.0f) < 1e-3f &&
          nb->style.border_image.width[0].kind == LP_BIW_LENGTH &&
          fabsf(nb->style.border_image.width[0].val - 12.0f) < 1e-3f &&
          nb->style.border_image.outset[0].kind == LP_BIO_LENGTH &&
          fabsf(nb->style.border_image.outset[0].val - 4.0f) < 1e-3f &&
          nb->style.border_image.repeat_x == LP_BIR_ROUND &&
          nb->style.border_image.repeat_y == LP_BIR_SPACE,
          "tw4 border-image-* arbitrary utilities");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <m8u_cases.lpcss> <m8u_tw4.lpcss>\n", argv[0]);
        return 2;
    }
    size_t len1 = 0, len2 = 0;
    uint8_t *css1 = read_file_bytes(argv[1], &len1);
    uint8_t *css2 = read_file_bytes(argv[2], &len2);
    CHECK(css1 != NULL && len1 > 0, "read m8u_cases.lpcss");
    CHECK(css2 != NULL && len2 > 0, "read m8u_tw4.lpcss");

    LpTextMeasurer *tm = make_mock_measurer();
    char err1[256] = {0}, err2[256] = {0};
    if (css1) {
        LpCssStylesheet sh1;
        memset(&sh1, 0, sizeof(sh1));
        CHECK(lpcss_parse(css1, len1, &sh1, err1, sizeof(err1)), "parse m8u_cases.lpcss (%s)", err1);
        test_cascade_and_shorthands(&sh1, tm);
        lpcss_stylesheet_free(&sh1);
        free(css1);
    }
    test_pixel_rasterizer();
    if (css2) {
        LpCssStylesheet sh2;
        memset(&sh2, 0, sizeof(sh2));
        CHECK(lpcss_parse(css2, len2, &sh2, err2, sizeof(err2)), "parse m8u_tw4.lpcss (%s)", err2);
        test_tailwind_v4(&sh2, tm);
        lpcss_stylesheet_free(&sh2);
        free(css2);
    }
    lp_measurer_destroy_callbacks(tm);
    printf("M8u border-image unit suite: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
