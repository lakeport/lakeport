/*
 * M8r CSS Easing Functions Level 2 (linear()) & CSS Animations Level 2
 * (animation-composition: replace | add | accumulate, multi-animation stacking,
 *  per-keyframe easing/composition) Unit + Integration + Live Tailwind v4.3.5 Test Suite.
 */
#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "../../../lakeport-host/native/native_style_engine.c"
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
    else { fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); g_fail++; } \
} while (0)

#define CHECK_NEAR(a, b, eps, msg) do { \
    float _a = (float)(a), _b = (float)(b); \
    if (fabsf(_a - _b) <= (eps)) { g_pass++; } \
    else { fprintf(stderr, "FAIL [%s:%d]: %s (got %.4f, expected %.4f)\n", __FILE__, __LINE__, msg, _a, _b); g_fail++; } \
} while (0)

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float full_w = (float)r->text.length * fs * 0.5f;
    *m = (LpNativeShapedText){ full_w, fs, full_w, 1 };
    return LP_NATIVE_READY;
}

static LpNativeHostCallbacks make_callbacks(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = font_cb;
    cb.measure_text = text_cb;
    return cb;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

typedef struct {
    unsigned total;
    unsigned unsupported;
    unsigned invalid;
} DiagCounts;

static void count_diags(const LpCssDiagnostic *d, void *ctx) {
    DiagCounts *c = (DiagCounts *)ctx;
    c->total++;
    if (d->code == LP_CSS_DIAG_UNSUPPORTED_LOWERING) c->unsupported++;
    if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid++;
}

static LpComputedStyle compute_class(const LpCssStylesheet *sheet, const char *cls, DiagCounts *dc) {
    LpComputedStyle out;
    memset(&out, 0, sizeof(out));
    char *classes[] = { (char *)cls };
    LpNodeStyle rec;
    memset(&rec, 0, sizeof(rec));
    rec.classes = classes;
    rec.class_count = 1;
    LpStyleQueryNode node;
    memset(&node, 0, sizeof(node));
    node.tag_kind = LP_TAG_KIND_DIV;
    node.record = &rec;
    LpViewport vp = lp_viewport_make(640, 480, 1.0f, 1.0f, false);
    if (dc) {
        memset(dc, 0, sizeof(*dc));
        LpCssDiagnosticOptions opts = { count_diags, dc, "m8r" };
        LpCssComputeStatus st = lpcss_cascade_compute_checked(sheet, &node, NULL, vp, &out, &opts);
        assert(st == LP_CSS_COMPUTE_OK);
    } else {
        lpcss_cascade_compute(sheet, &node, NULL, vp, &out);
    }
    return out;
}

static void resolve_tf(const LpComputedStyle *s, float w, float h,
                       float *tx, float *ty, float *sx, float *sy, float *deg) {
    lp_transform_resolve(&s->transform, w, h, tx, ty, sx, sy, deg);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s m8r_cases.lpcss m8r_tw4.lpcss\n", argv[0]);
        return 2;
    }

    size_t cases_len = 0, tw_len = 0;
    uint8_t *cases_bytes = read_file_all(argv[1], &cases_len);
    uint8_t *tw_bytes = read_file_all(argv[2], &tw_len);

    LpCssStylesheet sheet = {0}, tw_sheet = {0};
    char err[256] = {0};
    assert(lpcss_parse(cases_bytes, cases_len, &sheet, err, sizeof(err)));
    assert(lpcss_parse(tw_bytes, tw_len, &tw_sheet, err, sizeof(err)));

    /* ================================================================
     * SECTION 1: @supports checks
     * ================================================================ */
    const uint32_t GREEN = 0xFF10B981u;
    const uint32_t BLUE  = 0xFF3B82F6u;
    const char *sup_ok[] = {
        "sup-ok-lin-basic", "sup-ok-lin-dblpct", "sup-ok-lin-rev", "sup-ok-lin-calc",
        "sup-ok-comp-rep", "sup-ok-comp-add", "sup-ok-comp-acc", "sup-ok-comp-list"
    };
    for (size_t i = 0; i < sizeof(sup_ok)/sizeof(sup_ok[0]); i++) {
        LpComputedStyle s = compute_class(&sheet, sup_ok[i], NULL);
        CHECK(s.background_color == GREEN, sup_ok[i]);
        lp_computed_style_free(&s);
    }
    const char *sup_bad[] = {
        "sup-bad-lin-empty", "sup-bad-lin-one", "sup-bad-lin-len", "sup-bad-lin-split",
        "sup-bad-comp-kw", "sup-bad-comp-list"
    };
    for (size_t i = 0; i < sizeof(sup_bad)/sizeof(sup_bad[0]); i++) {
        LpComputedStyle s = compute_class(&sheet, sup_bad[i], NULL);
        CHECK(s.background_color == BLUE, sup_bad[i]);
        lp_computed_style_free(&s);
    }

    /* ================================================================
     * SECTION 2: linear() canonicalization & §2.1.3 evaluation
     * ================================================================ */
    {
        LpComputedStyle s = compute_class(&sheet, "lin-even", NULL);
        CHECK(s.anim_timing.kind == LP_TF_LINEAR_FN && s.anim_timing.linear_count == 4, "lin-even 4 stops");
        CHECK_NEAR(s.anim_timing.linear_stops[0].input, 0.0f, 1e-4f, "lin-even x0");
        CHECK_NEAR(s.anim_timing.linear_stops[1].input, 1.0f/3.0f, 1e-4f, "lin-even x1");
        CHECK_NEAR(s.anim_timing.linear_stops[2].input, 2.0f/3.0f, 1e-4f, "lin-even x2");
        CHECK_NEAR(s.anim_timing.linear_stops[3].input, 1.0f, 1e-4f, "lin-even x3");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.5f), 0.5f, 1e-4f, "lin-even eval 0.5");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 1.0f/6.0f), 0.1f, 1e-4f, "lin-even eval 1/6");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-rev", NULL);
        CHECK(s.anim_timing.kind == LP_TF_LINEAR_FN && s.anim_timing.linear_count == 3, "lin-rev 3 stops");
        CHECK_NEAR(s.anim_timing.linear_stops[1].input, 0.5f, 1e-4f, "lin-rev x1");
        CHECK_NEAR(s.anim_timing.linear_stops[1].output, 0.25f, 1e-4f, "lin-rev y1");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.5f), 0.25f, 1e-4f, "lin-rev eval 0.5");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.75f), 0.625f, 1e-4f, "lin-rev eval 0.75");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle a = compute_class(&sheet, "lin-dbl-post", NULL);
        LpComputedStyle b = compute_class(&sheet, "lin-dbl-pre", NULL);
        CHECK(a.anim_timing.kind == LP_TF_LINEAR_FN && a.anim_timing.linear_count == 4, "lin-dbl-post 4 stops");
        CHECK(b.anim_timing.kind == LP_TF_LINEAR_FN && b.anim_timing.linear_count == 4, "lin-dbl-pre 4 stops");
        CHECK_NEAR(lp_timing_eval(&a.anim_timing, 0.25f), 0.5f, 1e-4f, "plateau start 0.25");
        CHECK_NEAR(lp_timing_eval(&a.anim_timing, 0.50f), 0.5f, 1e-4f, "plateau mid 0.50");
        CHECK_NEAR(lp_timing_eval(&a.anim_timing, 0.75f), 0.5f, 1e-4f, "plateau end 0.75");
        CHECK_NEAR(lp_timing_eval(&b.anim_timing, 0.50f), 0.5f, 1e-4f, "pre-pct plateau mid 0.50");
        CHECK_NEAR(lp_timing_eval(&b.anim_timing, 0.875f), 0.75f, 1e-4f, "pre-pct ramp 0.875");
        lp_computed_style_free(&a);
        lp_computed_style_free(&b);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-nonmono", NULL);
        CHECK(s.anim_timing.kind == LP_TF_LINEAR_FN && s.anim_timing.linear_count == 4, "lin-nonmono 4 stops");
        CHECK_NEAR(s.anim_timing.linear_stops[1].input, 0.7f, 1e-4f, "lin-nonmono x1=0.7");
        CHECK_NEAR(s.anim_timing.linear_stops[2].input, 0.7f, 1e-4f, "lin-nonmono x2 clamped to 0.7");
        /* At exact jump x=0.7, CSS Easing 2 §2.1.3 picks last stop with x<=t -> 0.8 */
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.7f), 0.8f, 1e-4f, "lin-nonmono at jump 0.7 -> 0.8");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.35f), 0.25f, 1e-4f, "lin-nonmono before jump 0.35 -> 0.25");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-over", NULL);
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.5f), 1.4f, 1e-4f, "lin-over overshoot 1.4");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-under", NULL);
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.5f), -0.5f, 1e-4f, "lin-under undershoot -0.5");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-extrap", NULL);
        CHECK(s.anim_timing.kind == LP_TF_LINEAR_FN && s.anim_timing.linear_count == 2, "lin-extrap 2 stops");
        /* (0 at -0.2, 1 at 1.2): slope = 1 / 1.4 = 5/7 */
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.5f), 0.5f, 1e-4f, "lin-extrap mid 0.5");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.0f), 0.2f / 1.4f, 1e-4f, "lin-extrap at 0");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, -0.5f), -0.3f / 1.4f, 1e-4f, "lin-extrap left extrap");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-flat-end", NULL);
        /* (0 at 0, 0.5 at 0, 1 at 1): left of 0 uses first two points (same x -> slope 0 -> 0.0) */
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, -0.5f), 0.0f, 1e-4f, "lin-flat-end equal-x extrap slope 0");
        CHECK_NEAR(lp_timing_eval(&s.anim_timing, 0.0f), 0.5f, 1e-4f, "lin-flat-end at 0 picks last stop 0.5");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "lin-calc", NULL);
        CHECK(s.anim_timing.kind == LP_TF_LINEAR_FN && s.anim_timing.linear_count == 3, "lin-calc 3 stops");
        CHECK_NEAR(s.anim_timing.linear_stops[1].input, 0.5f, 1e-4f, "lin-calc x1=0.5");
        CHECK_NEAR(s.anim_timing.linear_stops[1].output, 0.5f, 1e-4f, "lin-calc y1=0.5");
        lp_computed_style_free(&s);
    }
    {
        DiagCounts dc;
        LpComputedStyle s = compute_class(&sheet, "lin-invalid", &dc);
        CHECK(s.anim_timing.kind == LP_TF_STEPS && s.anim_timing.steps == 5, "invalid linear() preserves earlier valid timing");
        CHECK(dc.invalid == 3 && dc.unsupported == 0, "3 invalid linear() declarations diagnosed");
        lp_computed_style_free(&s);
    }
    {
        DiagCounts dc;
        LpComputedStyle s = compute_class(&sheet, "lin-49stops", &dc);
        CHECK(dc.unsupported == 1 && dc.invalid == 0, "49-stop linear() reports honest UNSUPPORTED_LOWERING");
        lp_computed_style_free(&s);
    }

    /* ================================================================
     * SECTION 3: Keyframe sampling with linear(), per-keyframe easing, clamping
     * ================================================================ */
    {
        LpComputedStyle s = compute_class(&sheet, "k-bounce", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 140.0f, 0.1f, "k-bounce overshoot tx=140");
        lp_computed_style_free(&s);
    }
    {
        /* 0% -> 50%: local t=0.5 with linear(0, 1.5 50%, 1) -> eased 1.5 -> 0 + 1.5*100 = 150 */
        LpComputedStyle s = compute_class(&sheet, "k-perkf-25", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 150.0f, 0.1f, "k-perkf-25 per-keyframe linear() tx=150");
        lp_computed_style_free(&s);
    }
    {
        /* 50% -> 100%: t=90% => local t=0.8 with linear(0, 0.2 80%, 1) -> eased 0.2 -> 100 + 0.2*100 = 120 */
        LpComputedStyle s = compute_class(&sheet, "k-perkf-90", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 120.0f, 0.1f, "k-perkf-90 per-keyframe linear() tx=120");
        lp_computed_style_free(&s);
    }
    {
        /* width 20 -> 120 with eased -0.5 => 20 - 50 = -30 -> clamped to 0px */
        LpComputedStyle s = compute_class(&sheet, "k-under-clamp", NULL);
        CHECK_NEAR(lp_len_resolve_or(s.width, 640.0f, -1.0f), 0.0f, 0.05f, "k-under-clamp sizing clamped to 0px");
        lp_computed_style_free(&s);
    }
    {
        /* transform translateX 0 -> 100 with eased -0.5 => -50px (NOT clamped!) */
        LpComputedStyle s = compute_class(&sheet, "k-under-tx", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, -50.0f, 0.1f, "k-under-tx negative transform allowed (-50px)");
        lp_computed_style_free(&s);
    }

    /* ================================================================
     * SECTION 4: animation-composition (replace, add, accumulate, per-keyframe, shorthand)
     * ================================================================ */
    {
        LpComputedStyle s = compute_class(&sheet, "comp-rep", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 30.0f, 0.1f, "comp-rep tx=30");
        CHECK_NEAR(sx, 1.0f, 1e-3f, "comp-rep sx=1");
        lp_computed_style_free(&s);
    }
    {
        /* translateX(20) scale(2) + translateX(30) = matrix(2,0,0,2,80,0) */
        LpComputedStyle s = compute_class(&sheet, "comp-add-mat", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 80.0f, 0.1f, "comp-add-mat M(U)*M(V) tx=80");
        CHECK_NEAR(sx, 2.0f, 1e-3f, "comp-add-mat sx=2");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-add-scale", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(sx, 6.0f, 1e-3f, "comp-add-scale 2*3=6");
        CHECK_NEAR(sy, 6.0f, 1e-3f, "comp-add-scale sy=6");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-acc-scale", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(sx, 4.0f, 1e-3f, "comp-acc-scale 2+3-1=4");
        CHECK_NEAR(sy, 4.0f, 1e-3f, "comp-acc-scale sy=4");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-acc-tx-scale", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 20.0f, 0.1f, "comp-acc-tx-scale tx=20");
        CHECK_NEAR(sx, 3.0f, 1e-3f, "comp-acc-tx-scale sx=3");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-acc-rot", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(deg, 45.0f, 0.1f, "comp-acc-rot 30+15=45deg");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-add-op", NULL);
        CHECK_NEAR(s.opacity, 0.7f, 1e-3f, "comp-add-op 0.3+0.4=0.7");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-add-bg", NULL);
        CHECK(s.background_color == 0xFF967878u, "comp-add-bg rgb(150,120,120)");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-add-w", NULL);
        CHECK_NEAR(lp_len_resolve_or(s.width, 640.0f, -1.0f), 140.0f, 0.1f, "comp-add-w 100+40=140px");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "comp-add-motion", NULL);
        CHECK(s.motion_path != NULL, "comp-add-motion has motion_path");
        CHECK_NEAR(lp_len_resolve_or(s.motion_path->distance, 200.0f, -1.0f), 50.0f, 0.1f, "comp-add-motion dist 20+30=50px");
        CHECK_NEAR(s.motion_path->rotate_deg, 45.0f, 0.1f, "comp-add-motion rot 30+15=45deg");
        lp_computed_style_free(&s);
    }
    {
        /* 0% add: 20+40=60; 100% replace: 40; midpoint 50%: lerp(60, 40, 0.5) = 50! */
        LpComputedStyle s = compute_class(&sheet, "comp-perstop-mid", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 50.0f, 0.1f, "comp-perstop-mid lerp(60,40,0.5)=50");
        lp_computed_style_free(&s);
    }
    {
        /* animation shorthand must NOT reset animation-composition */
        LpComputedStyle s = compute_class(&sheet, "comp-shorthand-preserves", NULL);
        CHECK(s.anim_composition == LP_ANIM_COMP_ADD, "animation shorthand preserves animation-composition: add");
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 50.0f, 0.1f, "comp-shorthand-preserves tx=20+30=50");
        lp_computed_style_free(&s);
    }

    /* ================================================================
     * SECTION 5: Multi-animation stacking, cycling, none slot, shorthand
     * ================================================================ */
    {
        LpComputedStyle s = compute_class(&sheet, "stack-3", NULL);
        CHECK(s.anim_list && s.anim_list->count == 3, "stack-3 has 3 layers");
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 40.0f, 0.1f, "stack-3 tx=10+30=40");
        CHECK_NEAR(ty, 25.0f, 0.1f, "stack-3 ty=25");
        CHECK_NEAR(s.opacity, 0.6f, 1e-3f, "stack-3 opacity=0.2+0.4=0.6 (modulo-cycled add)");
        /* Deep clone check under ASan/LSan */
        LpComputedStyle cloned;
        lp_computed_style_init(&cloned);
        CHECK(lp_computed_style_clone(&s, &cloned), "stack-3 clone succeeds");
        CHECK(cloned.anim_list && cloned.anim_list != s.anim_list && cloned.anim_list->count == 3, "cloned anim_list independent");
        CHECK(cloned.anim_list && s.anim_list && cloned.anim_list->layers[0].name && s.anim_list->layers[0].name &&
              cloned.anim_list->layers[0].name != s.anim_list->layers[0].name &&
              !strcmp(cloned.anim_list->layers[0].name, "kf-tx30"), "cloned layer name independent");
        lp_computed_style_free(&cloned);
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "stack-none-slot", NULL);
        CHECK(s.anim_name == NULL && s.anim_list && s.anim_list->count == 2, "stack-none-slot layer0=none layer1=kf-tx30");
        CHECK(s.anim_list->layers[0].name == NULL && s.anim_list->layers[1].name &&
              !strcmp(s.anim_list->layers[1].name, "kf-tx30"), "none consumes slot 0");
        CHECK(s.anim_list->layers[1].composition == LP_ANIM_COMP_ADD, "slot 1 gets add composition");
        CHECK_NEAR(s.anim_list->layers[1].duration_ms, 1000.0f, 0.1f, "slot 1 gets 1000ms duration");
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 40.0f, 0.1f, "stack-none-slot tx=10+30=40");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "stack-short", NULL);
        CHECK(s.anim_list && s.anim_list->count == 2, "stack-short expands 2-layer shorthand");
        CHECK(s.anim_list->layers[0].timing.kind == LP_TF_LINEAR_FN, "stack-short layer0 linear()");
        CHECK_NEAR(s.anim_list->layers[1].duration_ms, 2000.0f, 0.1f, "stack-short layer1 2000ms");
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 40.0f, 0.1f, "stack-short tx=40");
        CHECK_NEAR(ty, 25.0f, 0.1f, "stack-short ty=25");
        lp_computed_style_free(&s);
    }
    {
        LpComputedStyle s = compute_class(&sheet, "stack-replace-wins", NULL);
        float tx, ty, sx, sy, deg;
        resolve_tf(&s, 20, 20, &tx, &ty, &sx, &sy, &deg);
        CHECK_NEAR(tx, 0.0f, 0.1f, "stack-replace-wins layer1 replace overwrites tx -> 0");
        CHECK_NEAR(ty, 25.0f, 0.1f, "stack-replace-wins layer1 replace sets ty -> 25");
        lp_computed_style_free(&s);
    }

    /* ================================================================
     * SECTION 6: Live LpNativeStyleEngine ticking (multi-layer + linear() transition + mixed time/scroll)
     * ================================================================ */
    {
        LpNativeHostCallbacks cb = make_callbacks();
        LpNativeEngine *eng = NULL;
        LpNativeStylesheet *ns = NULL;
        LpNativeError nerr = {0};
        assert(lp_native_engine_create(&cb, &eng, &nerr) == LP_NATIVE_READY);
        assert(lp_native_stylesheet_parse(cases_bytes, cases_len, &ns, &nerr) == LP_NATIVE_READY);

        LpViewMirror m;
        lp_mirror_init(&m);
        lc_add(&m, LC_CONTAINER, 1, -1, NULL, "stage");
        lc_add(&m, LC_CONTAINER, 2, 1, NULL, "live-multi");
        lc_add(&m, LC_CONTAINER, 3, 1, NULL, "tr-a");
        lc_add(&m, LC_CONTAINER, 4, 1, NULL, "scroller");
        lc_add(&m, LC_CONTAINER, 5, 4, NULL, "scroll-content");
        lc_add(&m, LC_CONTAINER, 6, 5, NULL, "mixed-ts");

        LpNativeFrame *frame = NULL;
        LpNativeFrameReport rep = {0};
        LpNativeFrameRequest req;
        memset(&req, 0, sizeof(req));
        req.host_epoch = (LpEpoch){1, 1, 1};
        req.mirror = &m;
        req.stylesheet = ns;
        req.viewport = lp_viewport_make(640, 480, 1.0f, 1.0f, false);
        req.motion_policy = LP_NATIVE_MOTION_LIVE;
        req.reject_unresolved_css = true;
        req.sample_time_ms = 0.0;

        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        CHECK(frame->animations_running, "live-multi running at t=0");

        /* Transition node 3 from tr-a (opacity 0) -> tr-b (opacity 1) with linear(0, 0.8 25%, 1) */
        lc_install(&m, 3, lc_content(LC_CONTAINER, NULL), "tr-b", "", NULL, 0, 0, 0, true);
        m.generation++;
        /* Scroll scroller node 4 to 50% (max_scroll = 300 - 100 = 200 -> scroll_y = 100) */
        LpScrollState sc_state = { 4, 0.0f, 100.0f };
        req.scrolls = &sc_state;
        req.scroll_count = 1;

        req.sample_time_ms = 500.0;
        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        {
            const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
            /* Layer 0 (1000ms, linear(0, 0.8 50%, 1)) at t=500 -> eased=0.8 -> tx=80
             * Layer 1 (2000ms, linear, add) at t=500 -> t=0.25 -> ty=15, op=0.2 + 0.3 = 0.5 */
            CHECK(n2 && n2->anim_live, "live-multi anim_live at t=500");
            CHECK_NEAR(n2->anim.tx, 80.0f, 0.2f, "live-multi t=500 layer0 tx=80");
            CHECK_NEAR(n2->anim.ty, 15.0f, 0.2f, "live-multi t=500 layer1 add ty=15");
            CHECK_NEAR(n2->anim.opacity, 0.5f, 0.01f, "live-multi t=500 layer1 add opacity=0.5");

            /* Mixed time+scroll node 6: layer0 paused kf-tx30 (+30), layer1 scroll(50%) kf-scroll-y (+40), base tx=10 */
            const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
            CHECK(n6 && n6->anim_live, "mixed-ts anim_live");
            CHECK_NEAR(n6->anim.tx, 40.0f, 0.2f, "mixed-ts tx=10+30=40");
            CHECK_NEAR(n6->anim.ty, 40.0f, 0.2f, "mixed-ts scroll 50% ty=40");
        }

        /* At t=750ms: transition started at t=500ms -> elapsed 250ms = 25% of 1000ms -> linear(0, 0.8 25%, 1) = 0.8! */
        req.sample_time_ms = 750.0;
        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        {
            const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
            CHECK(n3 && (n3->visual.mask & LP_CSS_TRANSITION_OPACITY), "linear() transition active at +250ms");
            CHECK_NEAR(n3->visual.opacity, 0.8f, 0.01f, "linear() transition opacity=0.8 at 25%");
        }

        /* At t=1200ms: layer 0 finished (1000ms), layer 1 STILL running (2000ms) -> animations_running must still be true! */
        req.sample_time_ms = 1200.0;
        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        CHECK(frame->animations_running, "live-multi stays running while layer 1 (2000ms) is still active at 1200ms");
        {
            const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
            CHECK_NEAR(n2->anim.tx, 100.0f, 0.2f, "live-multi t=1200 layer0 forwards tx=100");
            CHECK_NEAR(n2->anim.ty, 36.0f, 0.2f, "live-multi t=1200 layer1 60% ty=36");
        }

        /* At t=2500ms: both layers finished -> animations_running becomes false! */
        req.sample_time_ms = 2500.0;
        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        CHECK(!frame->animations_running, "live-multi stops running once all layers finish at 2500ms");

        /* Also verify mixed time+scroll in AT_REST mode! */
        req.motion_policy = LP_NATIVE_MOTION_AT_REST;
        assert(lp_native_frame_build(eng, &req, &frame, &rep, &nerr) == LP_NATIVE_READY);
        {
            const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
            CHECK(n6 && n6->anim_live, "mixed-ts AT_REST anim_live");
            CHECK_NEAR(n6->anim.tx, 40.0f, 0.2f, "mixed-ts AT_REST tx=40");
            CHECK_NEAR(n6->anim.ty, 40.0f, 0.2f, "mixed-ts AT_REST scroll 50% ty=40");
        }

        lp_native_frame_release(frame);
        lp_mirror_free(&m);
        lp_native_stylesheet_release(ns);
        lp_native_engine_release(eng);
    }

    /* ================================================================
     * SECTION 7: Live Minified Tailwind CSS v4.3.5 Integration
     * ================================================================ */
    {
        LpStyleQueryNode html_q = {0}, body_q = {0};
        html_q.tag_kind = LP_TAG_KIND_HTML;
        body_q.tag_kind = LP_TAG_KIND_BODY;
        body_q.style_parent = &html_q;

        LpViewport vp = lp_viewport_make(640, 480, 1.0f, 1.0f, false);
        LpComputedStyle html_cs, body_cs;
        lp_computed_style_init(&html_cs);
        lp_computed_style_init(&body_cs);
        assert(lpcss_cascade_compute_checked(&tw_sheet, &html_q, NULL, vp, &html_cs, NULL) == LP_CSS_COMPUTE_OK);
        assert(lpcss_cascade_compute_checked(&tw_sheet, &body_q, &html_cs, vp, &body_cs, NULL) == LP_CSS_COMPUTE_OK);

        char *cls1[] = {
            "w-[40px]", "h-[20px]",
            "ease-[linear(0,0.4_25%,1)]",
            "[animation-timing-function:linear(0,1.2_50%,1)]",
            "[animation-composition:add]"
        };
        LpNodeStyle rec1;
        memset(&rec1, 0, sizeof(rec1));
        rec1.classes = cls1;
        rec1.class_count = 5;
        LpStyleQueryNode node1;
        memset(&node1, 0, sizeof(node1));
        node1.tag_kind = LP_TAG_KIND_DIV;
        node1.record = &rec1;
        node1.style_parent = &body_q;
        LpComputedStyle s1;
        lp_computed_style_init(&s1);
        DiagCounts dc = {0};
        LpCssDiagnosticOptions opts = { count_diags, &dc, "tw4" };
        LpCssComputeStatus st1 = lpcss_cascade_compute_checked(&tw_sheet, &node1, &body_cs, vp, &s1, &opts);
        CHECK(st1 == LP_CSS_COMPUTE_OK, "TW4 node1 checked compute OK");
        CHECK(dc.total == 0, "TW4 arbitrary linear() + animation-composition has 0 diagnostics");
        CHECK(s1.anim_timing.kind == LP_TF_LINEAR_FN && s1.anim_timing.linear_count == 3, "TW4 anim_timing linear() 3 stops");
        CHECK_NEAR(lp_timing_eval(&s1.anim_timing, 0.5f), 1.2f, 1e-3f, "TW4 anim_timing overshoot 1.2");
        CHECK(s1.anim_composition == LP_ANIM_COMP_ADD, "TW4 animation-composition: add");
        LpCssTransitionItem ti = {0};
        CHECK(lpcss_transition_item_at(&s1, 0, &ti) && ti.timing.kind == LP_TF_LINEAR_FN && ti.timing.linear_count == 3,
              "TW4 ease-[linear(0,0.4_25%,1)] sets transition timing to LP_TF_LINEAR_FN");
        CHECK_NEAR(lp_timing_eval(&ti.timing, 0.25f), 0.4f, 1e-3f, "TW4 ease-[linear(...)] at 0.25 -> 0.4");
        lp_computed_style_free(&s1);

        char *cls2[] = {
            "w-[40px]", "h-[20px]",
            "[animation-composition:replace,add,accumulate]",
            "[animation:a_1s_linear(0,1)_both,b_2s_ease_both]"
        };
        LpNodeStyle rec2;
        memset(&rec2, 0, sizeof(rec2));
        rec2.classes = cls2;
        rec2.class_count = 4;
        LpStyleQueryNode node2;
        memset(&node2, 0, sizeof(node2));
        node2.tag_kind = LP_TAG_KIND_DIV;
        node2.record = &rec2;
        node2.style_parent = &body_q;
        LpComputedStyle s2;
        lp_computed_style_init(&s2);
        memset(&dc, 0, sizeof(dc));
        LpCssComputeStatus st2 = lpcss_cascade_compute_checked(&tw_sheet, &node2, &body_cs, vp, &s2, &opts);
        CHECK(st2 == LP_CSS_COMPUTE_OK, "TW4 node2 checked compute OK");
        CHECK(dc.total == 0, "TW4 multi-animation shorthand + composition list has 0 diagnostics");
        CHECK(s2.anim_list && s2.anim_list->count == 2, "TW4 multi-animation 2 layers");
        CHECK(s2.anim_list && s2.anim_list->layers[0].composition == LP_ANIM_COMP_REPLACE &&
              s2.anim_list->layers[1].composition == LP_ANIM_COMP_ADD, "TW4 multi-animation layer compositions");
        CHECK(s2.anim_list && s2.anim_list->layers[0].timing.kind == LP_TF_LINEAR_FN, "TW4 layer0 linear()");
        CHECK_NEAR(s2.anim_list ? s2.anim_list->layers[1].duration_ms : 0.0f, 2000.0f, 0.1f, "TW4 layer1 2s");
        lp_computed_style_free(&s2);
        lp_computed_style_free(&body_cs);
        lp_computed_style_free(&html_cs);
    }

    lpcss_stylesheet_free(&sheet);
    lpcss_stylesheet_free(&tw_sheet);
    free(cases_bytes);
    free(tw_bytes);

    printf("[M8r] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
