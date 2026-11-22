#define _POSIX_C_SOURCE 200809L
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../layout_native.h"
#include "../lp_native_pure.h"
#include "../lpcss_native.h"
#include "layout_canonical_fixture.h"

static int g_checks = 0;
static int g_failures = 0;

#define CHECK(cond, fmt, ...) do { \
    g_checks++; \
    if (!(cond)) { \
        fprintf(stderr, "FAIL [%s:%d]: " fmt "\n", __FILE__, __LINE__, ##__VA_ARGS__); \
        g_failures++; \
    } \
} while (0)

#define NEAR(a, b, eps) (fabs((double)(a) - (double)(b)) <= (double)(eps))

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

typedef struct {
    int no_consumer_m4b;
    int unresolved;
    int total;
} DiagStats;

static void diag_cb(const LpCssDiagnostic *d, void *ud) {
    DiagStats *st = (DiagStats *)ud;
    if (!d || !st) return;
    st->total++;
    if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) st->unresolved++;
    if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER && d->property &&
        (strcmp(d->property, "perspective") == 0 || strcmp(d->property, "-webkit-perspective") == 0 ||
         strcmp(d->property, "perspective-origin") == 0 || strcmp(d->property, "-webkit-perspective-origin") == 0 ||
         strcmp(d->property, "transform-style") == 0 || strcmp(d->property, "-webkit-transform-style") == 0 ||
         strcmp(d->property, "backface-visibility") == 0 || strcmp(d->property, "-webkit-backface-visibility") == 0 ||
         strcmp(d->property, "transform") == 0 || strcmp(d->property, "transform-origin") == 0)) {
        st->no_consumer_m4b++;
    }
}

typedef struct {
    LpStyleQueryNode qn;
    LpNodeStyle rec;
    char cls_buf[256];
    char *cls_ptrs[16];
} TestNode;

static void init_test_node(TestNode *tn, int tag_kind, const char *cls, const TestNode *parent) {
    memset(tn, 0, sizeof(*tn));
    snprintf(tn->cls_buf, sizeof(tn->cls_buf), "%s", cls ? cls : "");
    tn->rec.class_name = tn->cls_buf;
    tn->rec.class_name_len = strlen(tn->cls_buf);
    char *p = tn->cls_buf;
    size_t nc = 0;
    while (*p && nc < 16) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        tn->cls_ptrs[nc++] = p;
        while (*p && *p != ' ' && *p != '\t') p++;
        if (*p) *p++ = '\0';
    }
    tn->rec.classes = nc ? tn->cls_ptrs : NULL;
    tn->rec.class_count = nc;
    tn->qn.tag_kind = tag_kind;
    tn->qn.record = &tn->rec;
    tn->qn.style_parent = parent ? &parent->qn : NULL;
}

static void compute_one(const LpCssStylesheet *sh, const char *cls, const LpComputedStyle *parent,
                        LpComputedStyle *out, DiagStats *stats) {
    memset(out, 0, sizeof(*out));
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    TestNode tn;
    init_test_node(&tn, LP_TAG_KIND_DIV, cls, NULL);
    LpCssDiagnosticOptions opts;
    memset(&opts, 0, sizeof(opts));
    if (stats) {
        memset(stats, 0, sizeof(*stats));
        opts.sink = diag_cb;
        opts.context = stats;
    }
    lpcss_cascade_compute_diagnostics(sh, &tn.qn, parent, vp, out, stats ? &opts : NULL);
}

static bool test_spec_css(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file(lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load m4b-spec.lpcss");
    if (!bytes) return false;
    LpCssStylesheet sh_val;
    memset(&sh_val, 0, sizeof(sh_val));
    char err[256] = {0};
    bool ok = lpcss_parse(bytes, len, &sh_val, err, sizeof(err));
    free(bytes);
    CHECK(ok, "parse m4b-spec.lpcss: %s", err);
    if (!ok) return false;
    const LpCssStylesheet *sh = &sh_val;

    LpComputedStyle s;
    DiagStats ds;

    /* 1. All 2D & 3D functions */
    compute_one(sh, "all-3d", NULL, &s, &ds);
    CHECK(ds.no_consumer_m4b == 0, "all-3d has 0 no-shared-consumer diagnostics (got %d)", ds.no_consumer_m4b);
    CHECK(s.transform.count == 10, "all-3d op count=%u (expected 10)", s.transform.count);
    if (s.transform.count == 10) {
        CHECK(s.transform.ops[0].kind == LP_TF_PERSPECTIVE && NEAR(s.transform.ops[0].persp_px, 500.0f, 0.1f), "perspective(500px)");
        CHECK(s.transform.ops[1].kind == LP_TF_TRANSLATE && NEAR(s.transform.ops[1].tx.px, 10.0f, 0.1f) &&
              NEAR(s.transform.ops[1].ty.px, 20.0f, 0.1f) && NEAR(s.transform.ops[1].tz, 30.0f, 0.1f), "translate3d");
        CHECK(s.transform.ops[2].kind == LP_TF_TRANSLATE && NEAR(s.transform.ops[2].tz, -15.0f, 0.1f), "translateZ");
        CHECK(s.transform.ops[3].kind == LP_TF_SCALE && NEAR(s.transform.ops[3].sx, 2.0f, 0.01f) &&
              NEAR(s.transform.ops[3].sy, 1.5f, 0.01f) && NEAR(s.transform.ops[3].sz, 0.5f, 0.01f), "scale3d");
        CHECK(s.transform.ops[4].kind == LP_TF_SCALE && NEAR(s.transform.ops[4].sz, 3.0f, 0.01f), "scaleZ");
        CHECK(s.transform.ops[5].kind == LP_TF_ROTATE3D && NEAR(s.transform.ops[5].ax, 1.0f, 0.01f) &&
              NEAR(s.transform.ops[5].deg, 30.0f, 0.1f), "rotateX");
        CHECK(s.transform.ops[6].kind == LP_TF_ROTATE3D && NEAR(s.transform.ops[6].ay, 1.0f, 0.01f) &&
              NEAR(s.transform.ops[6].deg, 45.0f, 0.1f), "rotateY");
        CHECK(s.transform.ops[7].kind == LP_TF_ROTATE && NEAR(s.transform.ops[7].deg, 90.0f, 0.1f), "rotateZ(0.25turn)");
        CHECK(s.transform.ops[8].kind == LP_TF_ROTATE3D && NEAR(s.transform.ops[8].ax, 1.0f, 0.01f) &&
              NEAR(s.transform.ops[8].ay, 2.0f, 0.01f) && NEAR(s.transform.ops[8].az, 3.0f, 0.01f) &&
              NEAR(s.transform.ops[8].deg, 60.0f, 0.1f), "rotate3d");
        CHECK(s.transform.ops[9].kind == LP_TF_SKEW && NEAR(s.transform.ops[9].skew_x_deg, 15.0f, 0.1f) &&
              NEAR(s.transform.ops[9].skew_y_deg, -10.0f, 0.1f), "skew(15deg, -10deg)");
    }
    lp_computed_style_free(&s);

    /* 2. matrix / matrix3d / perspective(0px) / perspective(none) */
    compute_one(sh, "matrices-and-persp", NULL, &s, NULL);
    CHECK(s.transform.count == 4, "matrices-and-persp op count=%u (expected 4)", s.transform.count);
    if (s.transform.count == 4) {
        CHECK(s.transform.ops[0].kind == LP_TF_MATRIX && NEAR(s.transform.ops[0].m[0], 1.0f, 1e-4f) &&
              NEAR(s.transform.ops[0].m[1], 0.5f, 1e-4f) && NEAR(s.transform.ops[0].m[12], 12.0f, 1e-4f) &&
              NEAR(s.transform.ops[0].m[13], 24.0f, 1e-4f), "matrix(1,0.5,-0.5,1,12,24)");
        CHECK(s.transform.ops[1].kind == LP_TF_MATRIX && NEAR(s.transform.ops[1].m[11], -0.002f, 1e-5f) &&
              NEAR(s.transform.ops[1].m[14], 5.0f, 1e-4f), "matrix3d");
        CHECK(s.transform.ops[2].kind == LP_TF_PERSPECTIVE && NEAR(s.transform.ops[2].persp_px, 0.0f, 1e-4f),
              "perspective(0px) parsed (clamped at use time)");
        CHECK(s.transform.ops[3].kind == LP_TF_PERSPECTIVE && s.transform.ops[3].persp_px < 0.0f,
              "perspective(none) parsed as identity sentinel");
    }
    lp_computed_style_free(&s);

    /* 3. Individual 3D transforms + composition order */
    compute_one(sh, "indiv-3d", NULL, &s, NULL);
    CHECK(s.transform.count == 3, "indiv-3d op count=%u", s.transform.count);
    if (s.transform.count == 3) {
        CHECK(s.transform.ops[0].kind == LP_TF_TRANSLATE && NEAR(s.transform.ops[0].tx.px, 10.0f, 0.1f) &&
              NEAR(s.transform.ops[0].ty.px, 20.0f, 0.1f) && NEAR(s.transform.ops[0].tz, 30.0f, 0.1f), "indiv translate 3D");
        CHECK(s.transform.ops[1].kind == LP_TF_ROTATE3D && NEAR(s.transform.ops[1].ay, 1.0f, 0.01f) &&
              NEAR(s.transform.ops[1].deg, 45.0f, 0.1f), "indiv rotate y 45deg");
        CHECK(s.transform.ops[2].kind == LP_TF_SCALE && NEAR(s.transform.ops[2].sx, 2.0f, 0.01f) &&
              NEAR(s.transform.ops[2].sy, 3.0f, 0.01f) && NEAR(s.transform.ops[2].sz, 4.0f, 0.01f), "indiv scale 3D");
    }
    lp_computed_style_free(&s);

    /* 4. Perspective, perspective-origin, transform-style, backface-visibility, transform-origin Z */
    compute_one(sh, "scene-3d", NULL, &s, &ds);
    CHECK(ds.no_consumer_m4b == 0, "scene-3d has 0 no-shared-consumer diagnostics (got %d)", ds.no_consumer_m4b);
    CHECK(s.has_perspective && NEAR(s.perspective, 600.0f, 0.1f), "perspective: 600px");
    CHECK(NEAR(lp_len_resolve(s.perspective_origin_x, 200.0f), 40.0f, 0.1f), "perspective-origin x 20%% of 200");
    CHECK(NEAR(lp_len_resolve(s.perspective_origin_y, 100.0f), 80.0f, 0.1f), "perspective-origin y 80%% of 100");
    CHECK(s.preserve_3d, "transform-style: preserve-3d");
    CHECK(s.backface_hidden, "backface-visibility: hidden");
    CHECK(NEAR(s.transform_origin_z, -25.0f, 0.1f), "transform-origin Z -25px");
    lp_computed_style_free(&s);

    /* 5. -webkit-* aliases */
    compute_one(sh, "webkit-aliases", NULL, &s, &ds);
    CHECK(ds.no_consumer_m4b == 0, "webkit-aliases has 0 no-shared-consumer diagnostics");
    CHECK(s.has_perspective && NEAR(s.perspective, 450.0f, 0.1f), "-webkit-perspective");
    CHECK(s.preserve_3d, "-webkit-transform-style");
    CHECK(s.backface_hidden, "-webkit-backface-visibility");
    CHECK(NEAR(s.transform_origin_z, 12.0f, 0.1f), "-webkit-transform-origin Z");
    lp_computed_style_free(&s);

    /* 6. Invalid declarations rejected cleanly */
    compute_one(sh, "invalid-stuff", NULL, &s, NULL);
    CHECK(!s.has_perspective, "negative perspective rejected");
    CHECK(NEAR(s.transform_origin_z, 0.0f, 1e-4f), "percentage transform-origin Z rejected");
    CHECK(s.transform.count == 0, "negative perspective() function rejected");
    lp_computed_style_free(&s);

    /* 7. @supports checks */
    compute_one(sh, "supports-probe", NULL, &s, NULL);
    CHECK(s.color == 0xFF008000u, "@supports (transform-style: preserve-3d) matched (got 0x%08x)", s.color);
    CHECK(s.background_color == 0xFF0000FFu, "@supports (perspective: 500px) matched (got 0x%08x)", s.background_color);
    CHECK(s.border_top_color == 0xFFFF00FFu, "@supports (backface-visibility: hidden) matched (got 0x%08x)", s.border_top_color);
    CHECK(s.border_bottom_color == 0xFF444444u, "@supports (perspective: -10px) rejected (got 0x%08x)", s.border_bottom_color);
    CHECK(s.border_left_color == 0xFF555555u, "@supports (transform-origin: 10px 20px 30%%) rejected (got 0x%08x)", s.border_left_color);
    lp_computed_style_free(&s);

    /* 8. Matrix math invariants: backface-visibility exact rule (scaleX(-1) visible, rotateY(180deg) hidden) */
    LpMat4 m_flip, m_roty;
    lp_mat4_scale(-1.0, 1.0, 1.0, &m_flip);
    CHECK(!lp_mat4_is_backface(&m_flip), "scaleX(-1) MUST NOT be backface (Chrome/spec exact rule)");
    lp_mat4_rotate3d(0.0, 1.0, 0.0, 180.0, &m_roty);
    CHECK(lp_mat4_is_backface(&m_roty), "rotateY(180deg) MUST be backface");

    /* 9. Perspective(0px) clamps to 1px at use time */
    LpMat4 m_p0;
    lp_mat4_perspective(0.0, &m_p0);
    CHECK(NEAR(m_p0.m[11], -1.0, 1e-6), "perspective(0px) clamps to d=1 -> m[11]=-1 (got %g)", m_p0.m[11]);

    /* 10. Non-commutative order: rotate(90deg) translateX(50px) != translateX(50px) rotate(90deg) */
    LpCssTransform tf_a, tf_b;
    memset(&tf_a, 0, sizeof(tf_a));
    memset(&tf_b, 0, sizeof(tf_b));
    tf_a.count = 2;
    tf_a.ops[0].kind = LP_TF_ROTATE; tf_a.ops[0].deg = 90.0f;
    tf_a.ops[1].kind = LP_TF_TRANSLATE; tf_a.ops[1].tx = lp_len_px(50.0f); tf_a.ops[1].ty = lp_len_px(0.0f);
    tf_b.count = 2;
    tf_b.ops[0].kind = LP_TF_TRANSLATE; tf_b.ops[0].tx = lp_len_px(50.0f); tf_b.ops[0].ty = lp_len_px(0.0f);
    tf_b.ops[1].kind = LP_TF_ROTATE; tf_b.ops[1].deg = 90.0f;
    LpMat4 ma, mb;
    lp_transform_build_mat4(&tf_a, 0.0f, 0.0f, 0.0f, 100.0f, 100.0f, &ma);
    lp_transform_build_mat4(&tf_b, 0.0f, 0.0f, 0.0f, 100.0f, 100.0f, &mb);
    CHECK(NEAR(ma.m[12], 0.0, 1e-4) && NEAR(ma.m[13], 50.0, 1e-4), "rotate(90) translateX(50) -> (0,50) got (%g,%g)", ma.m[12], ma.m[13]);
    CHECK(NEAR(mb.m[12], 50.0, 1e-4) && NEAR(mb.m[13], 0.0, 1e-4), "translateX(50) rotate(90) -> (50,0) got (%g,%g)", mb.m[12], mb.m[13]);

    lpcss_stylesheet_free(&sh_val);
    return g_failures == 0;
}

static LpNativeStatus fake_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req && req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    out->ascent_css_px = fs * 0.8f;
    out->descent_css_px = fs * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus fake_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = req && req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    size_t len = req ? req->text.length : 0;
    out->logical_width_css_px = (float)len * fs * 0.5f;
    out->logical_height_css_px = req && req->line_height_css_px > 0.0f ? req->line_height_css_px : fs * 1.2f;
    out->last_line_width_css_px = out->logical_width_css_px;
    out->lines = 1;
    return LP_NATIVE_READY;
}

static void test_hit_testing(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file(lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load hit-test lpcss");
    if (!bytes) return;
    LpCssStylesheet sh_val;
    memset(&sh_val, 0, sizeof(sh_val));
    char err[256] = {0};
    bool ok = lpcss_parse(bytes, len, &sh_val, err, sizeof(err));
    free(bytes);
    CHECK(ok, "parse hit-test lpcss: %s", err);
    if (!ok) return;

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "stage");
    lc_add(&mirror, LC_CONTAINER, 2, 1, NULL, "skew-btn");
    lc_add(&mirror, LC_CONTAINER, 3, 1, NULL, "bf-hidden-btn");
    lc_add(&mirror, LC_CONTAINER, 4, 1, NULL, "bf-flip-btn");
    lc_add(&mirror, LC_CONTAINER, 5, 1, NULL, "p3d-scene");
    lc_add(&mirror, LC_CONTAINER, 6, 5, NULL, "p3d-front");
    lc_add(&mirror, LC_CONTAINER, 7, 5, NULL, "p3d-back");

    LpNativeHostCallbacks tcb;
    memset(&tcb, 0, sizeof(tcb));
    tcb.font_metrics = fake_font_metrics;
    tcb.measure_text = fake_measure_text;
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&tcb, 1.0f);
    CHECK(tm != NULL, "create test measurer");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpViewport vp = lp_viewport_make(480.0f, 360.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_styled_doc_build_and_layout(&doc, &mirror, &sh_val, tm, vp, &inter);

    /* skew-btn is at (20,20) 100x40 with skewX(45deg) around center (50,20):
     * top row (y_local=0 -> dy=-20) shifts LEFT by -20px, so (10, 22) IS inside skewed box, while (115, 22) is OUTSIDE! */
    const LpLayoutNode *skew_n = lp_styled_doc_find_by_id(&doc, 2);
    const LpLayoutNode *h_in = lp_styled_doc_hit_test(&doc, 10.0f, 22.0f, false);
    const LpLayoutNode *h_out = lp_styled_doc_hit_test(&doc, 115.0f, 22.0f, false);
    CHECK(h_in && h_in->id == 2,
          "skewX(45deg) hit at (10,22) -> id=%lld (expected 2; box=(%.1f,%.1f,%.1fx%.1f) tf=%u sx=%.1f)",
          (long long)(h_in ? h_in->id : -1),
          skew_n ? skew_n->x : -1.0f, skew_n ? skew_n->y : -1.0f,
          skew_n ? skew_n->width : -1.0f, skew_n ? skew_n->height : -1.0f,
          skew_n ? (unsigned)skew_n->style.transform.count : 0u,
          (skew_n && skew_n->style.transform.count > 0) ? skew_n->style.transform.ops[0].skew_x_deg : -999.0f);
    CHECK(!h_out || h_out->id != 2, "skewX(45deg) miss at (115,22) -> id=%lld", (long long)(h_out ? h_out->id : -1));

    /* bf-hidden-btn at (20,100) 80x40 with rotateY(180deg) + backface-visibility: hidden -> MUST NOT HIT */
    const LpLayoutNode *h_bf = lp_styled_doc_hit_test(&doc, 60.0f, 120.0f, false);
    CHECK(!h_bf || h_bf->id != 3, "backface-visibility:hidden + rotateY(180deg) must not hit (got id=%lld)", (long long)(h_bf ? h_bf->id : -1));

    /* bf-flip-btn at (140,100) 80x40 with scaleX(-1) + backface-visibility: hidden -> MUST HIT */
    const LpLayoutNode *h_flip = lp_styled_doc_hit_test(&doc, 180.0f, 120.0f, false);
    CHECK(h_flip && h_flip->id == 4, "backface-visibility:hidden + scaleX(-1) MUST hit (got id=%lld)", (long long)(h_flip ? h_flip->id : -1));

    /* preserve-3d scene at (20,180) 120x120 with perspective:400px:
     * id=6 (DOM first) has translateZ(60px), id=7 (DOM second) has translateZ(-60px) -> id=6 MUST WIN HIT! */
    const LpLayoutNode *h_p3d = lp_styled_doc_hit_test(&doc, 80.0f, 240.0f, false);
    CHECK(h_p3d && h_p3d->id == 6, "preserve-3d front child (translateZ(+60px)) wins hit over DOM-later back child (got id=%lld)",
          (long long)(h_p3d ? h_p3d->id : -1));

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&mirror);
    lpcss_stylesheet_free(&sh_val);
}

static void test_tailwind_v4(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file(tw_lpcss_path, &len);
    CHECK(bytes != NULL && len > 0, "load Tailwind v4 optimized.lpcss");
    if (!bytes) return;
    LpCssStylesheet sh_val;
    memset(&sh_val, 0, sizeof(sh_val));
    char err[256] = {0};
    bool ok = lpcss_parse(bytes, len, &sh_val, err, sizeof(err));
    free(bytes);
    CHECK(ok, "parse Tailwind v4 optimized.lpcss: %s", err);
    if (!ok) return;

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    TestNode root_tn;
    init_test_node(&root_tn, LP_TAG_KIND_HTML, "", NULL);
    LpComputedStyle root_s;
    memset(&root_s, 0, sizeof(root_s));
    lpcss_cascade_compute_diagnostics(&sh_val, &root_tn.qn, NULL, vp, &root_s, NULL);

    LpComputedStyle s;
    DiagStats ds;
    TestNode child_tn;
    LpCssDiagnosticOptions opts;
    memset(&opts, 0, sizeof(opts));
    opts.sink = diag_cb;
    opts.context = &ds;

    init_test_node(&child_tn, LP_TAG_KIND_DIV, "perspective-normal perspective-origin-top-left transform-3d backface-hidden", &root_tn);
    memset(&s, 0, sizeof(s));
    memset(&ds, 0, sizeof(ds));
    lpcss_cascade_compute_diagnostics(&sh_val, &child_tn.qn, &root_s, vp, &s, &opts);
    CHECK(ds.no_consumer_m4b == 0, "Tailwind v4 perspective/transform-3d/backface-hidden has 0 no-consumer diagnostics (got %d)", ds.no_consumer_m4b);
    CHECK(s.has_perspective && NEAR(s.perspective, 500.0f, 0.5f), "Tailwind v4 perspective-normal -> %g (expected 500)", s.perspective);
    CHECK(NEAR(lp_len_resolve_or(s.perspective_origin_x, 100.0f, -1.0f), 0.0f, 0.1f) &&
          NEAR(lp_len_resolve_or(s.perspective_origin_y, 100.0f, -1.0f), 0.0f, 0.1f),
          "Tailwind v4 perspective-origin-top-left -> 0 0");
    CHECK(s.preserve_3d, "Tailwind v4 transform-3d -> preserve_3d");
    CHECK(s.backface_hidden, "Tailwind v4 backface-hidden -> backface_hidden");
    lp_computed_style_free(&s);

    init_test_node(&child_tn, LP_TAG_KIND_DIV, "skew-x-12 rotate-x-45", &root_tn);
    memset(&s, 0, sizeof(s));
    memset(&ds, 0, sizeof(ds));
    lpcss_cascade_compute_diagnostics(&sh_val, &child_tn.qn, &root_s, vp, &s, &opts);
    CHECK(ds.no_consumer_m4b == 0, "Tailwind v4 skew-x-12 rotate-x-45 has 0 no-consumer diagnostics");
    CHECK(s.transform.count == 2, "Tailwind v4 skew-x-12 rotate-x-45 -> 2 transform ops (got %u)", s.transform.count);
    lp_computed_style_free(&s);

    init_test_node(&child_tn, LP_TAG_KIND_DIV, "translate-z-12 scale-z-50", &root_tn);
    memset(&s, 0, sizeof(s));
    memset(&ds, 0, sizeof(ds));
    lpcss_cascade_compute_diagnostics(&sh_val, &child_tn.qn, &root_s, vp, &s, &opts);
    CHECK(ds.no_consumer_m4b == 0, "Tailwind v4 translate-z-12 scale-z-50 has 0 no-consumer diagnostics");
    CHECK(s.transform.count >= 2, "Tailwind v4 translate-z-12 scale-z-50 -> >=2 transform ops (got %u)", s.transform.count);
    lp_computed_style_free(&s);

    lp_computed_style_free(&root_s);
    lpcss_stylesheet_free(&sh_val);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <m4b-spec.lpcss> [tailwind-v4.lpcss]\n", argv[0]);
        return 2;
    }
    test_spec_css(argv[1]);
    test_hit_testing(argv[1]);
    if (argc >= 3 && argv[2][0] != '\0') {
        test_tailwind_v4(argv[2]);
    }
    printf("css_m4b_transform3d_test: %d checks, %d failures\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
