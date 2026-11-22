#include "../lpcss_native.h"
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_pass = 0;
static int g_fail = 0;

static void check(bool ok, const char *label) {
    if (ok) {
        g_pass++;
    } else {
        g_fail++;
        fprintf(stderr, "FAIL: %s\n", label);
    }
}

static bool nearf(float a, float b, float eps) {
    return isfinite(a) && isfinite(b) && fabsf(a - b) <= eps;
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

typedef struct {
    unsigned count;
} DiagCounter;

static void diag_cb(const LpCssDiagnostic *d, void *ctx) {
    DiagCounter *dc = (DiagCounter *)ctx;
    dc->count++;
    fprintf(stderr, "  DIAG code=%d prop=%s val=%s\n",
            (int)d->code,
            d->property ? d->property : "(null)",
            d->value ? d->value : "(null)");
}

static LpComputedStyle compute_classes_n(const LpCssStylesheet *ss, char **classes, size_t ncls,
                                         const LpComputedStyle *parent,
                                         DiagCounter *dc) {
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpStyleQueryNode html_node = {0};
    html_node.tag_kind = LP_TAG_KIND_HTML;
    LpStyleQueryNode body_node = {0};
    body_node.tag_kind = LP_TAG_KIND_BODY;
    body_node.style_parent = &html_node;

    LpComputedStyle html_st = {0}, body_st = {0};
    bool owned_parents = false;
    const LpComputedStyle *use_parent = parent;
    if (!use_parent) {
        LpCssDiagnosticOptions hopts = { dc ? diag_cb : NULL, dc, "html" };
        LpCssDiagnosticOptions bopts = { dc ? diag_cb : NULL, dc, "body" };
        (void)lpcss_cascade_compute_checked(ss, &html_node, NULL, vp, &html_st, dc ? &hopts : NULL);
        (void)lpcss_cascade_compute_checked(ss, &body_node, &html_st, vp, &body_st, dc ? &bopts : NULL);
        use_parent = &body_st;
        owned_parents = true;
    }

    LpNodeStyle rec = {0};
    rec.classes = classes;
    rec.class_count = ncls;
    LpStyleQueryNode node = {0};
    node.tag_kind = LP_TAG_KIND_DIV;
    node.record = &rec;
    node.style_parent = &body_node;
    LpComputedStyle out = {0};
    LpCssDiagnosticOptions opts = { dc ? diag_cb : NULL, dc, ncls > 0 ? classes[0] : "div" };
    LpCssComputeStatus st = lpcss_cascade_compute_checked(ss, &node, use_parent, vp, &out, dc ? &opts : NULL);
    check(st == LP_CSS_COMPUTE_OK, ncls > 0 ? classes[0] : "div");
    if (owned_parents) {
        lp_computed_style_free(&body_st);
        lp_computed_style_free(&html_st);
    }
    return out;
}

static LpComputedStyle compute_class(const LpCssStylesheet *ss, const char *cls,
                                     const LpComputedStyle *parent,
                                     DiagCounter *dc) {
    char *classes[1] = { (char *)cls };
    return compute_classes_n(ss, classes, 1, parent, dc);
}

static LpComputedStyle compute_classes2(const LpCssStylesheet *ss, const char *c1, const char *c2,
                                        DiagCounter *dc) {
    char *classes[2] = { (char *)c1, (char *)c2 };
    return compute_classes_n(ss, classes, 2, NULL, dc);
}

static float resolve_w(const LpComputedStyle *st, float container_px) {
    return lp_len_resolve_or(st->width, container_px, -9999.0f);
}

static float resolve_ml(const LpComputedStyle *st, float container_px) {
    return lp_len_resolve_or(st->margin_left, container_px, -9999.0f);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <math_cases.lpcss> <tw_out.lpcss>\n", argv[0]);
        return 2;
    }

    size_t len1 = 0, len2 = 0;
    uint8_t *b1 = read_file_bytes(argv[1], &len1);
    uint8_t *b2 = read_file_bytes(argv[2], &len2);
    check(b1 != NULL && len1 > 0, "read math_cases.lpcss");
    check(b2 != NULL && len2 > 0, "read tw_out.lpcss");
    if (!b1 || !b2) return 1;

    LpCssStylesheet ss = {0}, tw = {0};
    char err[256] = {0};
    check(lpcss_parse(b1, len1, &ss, err, sizeof(err)), "decode math_cases.lpcss");
    check(lpcss_parse(b2, len2, &tw, err, sizeof(err)), "decode tw_out.lpcss");

    /* 1. round() all 4 modes, tie-breaking toward +inf, negative step, implicit strategy & step */
    {
        struct { const char *cls; float expected; } cases[] = {
            {"r-near", 100.0f},
            {"r-near-tie-pos", 120.0f},
            {"r-near-tie-neg-w", 0.0f},
            {"r-near-negstep", 100.0f},
            {"r-default", 100.0f},
            {"r-up-pos", 120.0f},
            {"r-down-pos", 100.0f},
            {"r-tozero-pos", 100.0f},
            {"r-num-1arg", 50.0f},
            {"r-num-up", 20.0f},
            {"r-num-down", 10.0f},
        };
        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            LpComputedStyle st = compute_class(&ss, cases[i].cls, NULL, NULL);
            float w = resolve_w(&st, 200.0f);
            if (!nearf(w, cases[i].expected, 0.05f)) {
                fprintf(stderr, "  %s: got %.4f expected %.4f\n", cases[i].cls, w, cases[i].expected);
            }
            check(nearf(w, cases[i].expected, 0.05f), cases[i].cls);
            lp_computed_style_free(&st);
        }

        /* Negative round() via margin-left */
        struct { const char *cls; float expected; } ml_cases[] = {
            {"r-near-tie-neg", 0.0f},
            {"r-up-neg", -100.0f},
            {"r-down-neg", -120.0f},
            {"r-tozero-neg", -100.0f},
        };
        for (size_t i = 0; i < sizeof(ml_cases) / sizeof(ml_cases[0]); i++) {
            LpComputedStyle st = compute_class(&ss, ml_cases[i].cls, NULL, NULL);
            float ml = resolve_ml(&st, 200.0f);
            if (!nearf(ml, ml_cases[i].expected, 0.05f)) {
                fprintf(stderr, "  %s: got %.4f expected %.4f\n", ml_cases[i].cls, ml, ml_cases[i].expected);
            }
            check(nearf(ml, ml_cases[i].expected, 0.05f), ml_cases[i].cls);
            lp_computed_style_free(&st);
        }
    }

    /* 2. mod() and rem() including negative sign semantics */
    {
        LpComputedStyle s1 = compute_class(&ss, "m-pos", NULL, NULL);
        check(nearf(resolve_w(&s1, 200.0f), 25.0f, 0.05f), "mod(115px, 30px) == 25px");
        lp_computed_style_free(&s1);

        LpComputedStyle s2 = compute_class(&ss, "m-neg-a", NULL, NULL);
        check(nearf(resolve_w(&s2, 200.0f), 20.0f, 0.05f), "mod(-10px, 30px) == 20px");
        lp_computed_style_free(&s2);

        LpComputedStyle s3 = compute_class(&ss, "m-neg-b", NULL, NULL);
        check(nearf(resolve_ml(&s3, 200.0f), -2.0f, 0.05f), "mod(10px, -3px) == -2px");
        lp_computed_style_free(&s3);

        LpComputedStyle s4 = compute_class(&ss, "rem-pos", NULL, NULL);
        check(nearf(resolve_w(&s4, 200.0f), 25.0f, 0.05f), "rem(115px, 30px) == 25px");
        lp_computed_style_free(&s4);

        LpComputedStyle s5 = compute_class(&ss, "rem-neg-a", NULL, NULL);
        check(nearf(resolve_ml(&s5, 200.0f), -1.0f, 0.05f), "rem(-10px, 3px) == -1px");
        lp_computed_style_free(&s5);

        LpComputedStyle s6 = compute_class(&ss, "rem-neg-b", NULL, NULL);
        check(nearf(resolve_ml(&s6, 200.0f), 1.0f, 0.05f), "rem(10px, -3px) == 1px");
        lp_computed_style_free(&s6);
    }

    /* 3. abs() and sign() + Dynamic % RPN */
    {
        LpComputedStyle s1 = compute_class(&ss, "abs-neg", NULL, NULL);
        check(nearf(resolve_w(&s1, 200.0f), 42.0f, 0.05f), "abs(-42px) == 42px");
        lp_computed_style_free(&s1);

        LpComputedStyle s2 = compute_class(&ss, "abs-expr", NULL, NULL);
        check(nearf(resolve_w(&s2, 200.0f), 25.0f, 0.05f), "abs(10px - 35px) == 25px");
        lp_computed_style_free(&s2);

        LpComputedStyle s3 = compute_class(&ss, "sign-neg", NULL, NULL);
        check(nearf(resolve_w(&s3, 200.0f), 80.0f, 0.05f), "100px + sign(-5px)*20px == 80px");
        lp_computed_style_free(&s3);

        LpComputedStyle s4 = compute_class(&ss, "sign-zero", NULL, NULL);
        check(nearf(resolve_w(&s4, 200.0f), 100.0f, 0.05f), "100px + sign(0px)*20px == 100px");
        lp_computed_style_free(&s4);

        LpComputedStyle s5 = compute_class(&ss, "sign-pos", NULL, NULL);
        check(nearf(resolve_w(&s5, 200.0f), 120.0f, 0.05f), "100px + sign(5px)*20px == 120px");
        lp_computed_style_free(&s5);

        /* Dynamic % RPN verified at TWO different container widths! */
        LpComputedStyle d1 = compute_class(&ss, "dyn-round", NULL, NULL);
        check(nearf(resolve_w(&d1, 200.0f), 90.0f, 0.05f), "round(nearest, 50%, 30px) @200 == 90px");
        check(nearf(resolve_w(&d1, 220.0f), 120.0f, 0.05f), "round(nearest, 50%, 30px) @220 == 120px");
        lp_computed_style_free(&d1);

        LpComputedStyle d2 = compute_class(&ss, "dyn-mod", NULL, NULL);
        check(nearf(resolve_w(&d2, 200.0f), 30.0f, 0.05f), "mod(55%, 40px) @200 == 30px");
        check(nearf(resolve_w(&d2, 100.0f), 15.0f, 0.05f), "mod(55%, 40px) @100 == 15px");
        lp_computed_style_free(&d2);

        LpComputedStyle d3 = compute_class(&ss, "dyn-abs", NULL, NULL);
        check(nearf(resolve_w(&d3, 200.0f), 40.0f, 0.05f), "abs(25% - 90px) @200 == 40px");
        check(nearf(resolve_w(&d3, 400.0f), 10.0f, 0.05f), "abs(25% - 90px) @400 == 10px");
        lp_computed_style_free(&d3);

        LpComputedStyle d4 = compute_class(&ss, "dyn-sign", NULL, NULL);
        check(nearf(resolve_w(&d4, 200.0f), 70.0f, 0.05f), "100px + sign(50% - 120px)*30px @200 == 70px");
        check(nearf(resolve_w(&d4, 300.0f), 130.0f, 0.05f), "100px + sign(50% - 120px)*30px @300 == 130px");
        lp_computed_style_free(&d4);

        LpComputedStyle d5 = compute_class(&ss, "dyn-hypot", NULL, NULL);
        check(nearf(resolve_w(&d5, 200.0f), 100.0f, 0.05f), "hypot(30%, 80px) @200 == 100px");
        lp_computed_style_free(&d5);
    }

    /* 4. Trig & Inverse Trig + Angle Division */
    {
        struct { const char *cls; float expected; } trig[] = {
            {"t-sin30", 50.0f},
            {"t-cos60", 50.0f},
            {"t-tan45", 100.0f},
            {"t-sin-rad", 50.0f},
            {"t-cos-pi", 80.0f},
            {"t-atan2-div", 80.0f},
            {"t-asin-div", 60.0f},
            {"t-dim-div", 80.0f},
        };
        for (size_t i = 0; i < sizeof(trig) / sizeof(trig[0]); i++) {
            LpComputedStyle st = compute_class(&ss, trig[i].cls, NULL, NULL);
            float w = resolve_w(&st, 200.0f);
            if (!nearf(w, trig[i].expected, 0.1f)) {
                fprintf(stderr, "  %s: got %.4f expected %.4f\n", trig[i].cls, w, trig[i].expected);
            }
            check(nearf(w, trig[i].expected, 0.1f), trig[i].cls);
            lp_computed_style_free(&st);
        }

        struct { const char *cls; float deg; } rot[] = {
            {"rot-asin", 30.0f},
            {"rot-acos", 60.0f},
            {"rot-atan", 45.0f},
            {"rot-atan2-num", 45.0f},
            {"rot-atan2-len", 45.0f},
            {"rot-atan2-180", 180.0f},
            {"rot-atan2-neg90", -90.0f},
            {"rot-atan-inf", 90.0f},
        };
        for (size_t i = 0; i < sizeof(rot) / sizeof(rot[0]); i++) {
            LpComputedStyle st = compute_class(&ss, rot[i].cls, NULL, NULL);
            bool ok = st.transform.count == 1 && st.transform.ops[0].kind == LP_TF_ROTATE &&
                      nearf(st.transform.ops[0].deg, rot[i].deg, 0.1f);
            if (!ok) {
                fprintf(stderr, "  %s: count=%u deg=%.4f expected=%.4f\n",
                        rot[i].cls, st.transform.count,
                        st.transform.count ? st.transform.ops[0].deg : 0.0f, rot[i].deg);
            }
            check(ok, rot[i].cls);
            lp_computed_style_free(&st);
        }
    }

    /* 5. Exponential + Constants (pi, e, infinity, -infinity) */
    {
        struct { const char *cls; float expected; } expc[] = {
            {"e-pow", 96.0f},
            {"e-sqrt", 90.0f},
            {"e-hypot2", 50.0f},
            {"e-hypot3", 130.0f},
            {"e-hypot-num", 75.0f},
            {"e-log10", 80.0f},
            {"e-ln-e", 70.0f},
            {"e-exp0", 55.0f},
            {"e-exp-ln", 60.0f},
            {"c-pi", 62.83185f},
            {"c-e", 54.36564f},
            {"c-inf-clamp", 80.0f},
            {"c-ninf-clamp", 10.0f},
            {"c-exp-ninf", 25.0f},
            {"c-sign-inf", 70.0f},
        };
        for (size_t i = 0; i < sizeof(expc) / sizeof(expc[0]); i++) {
            LpComputedStyle st = compute_class(&ss, expc[i].cls, NULL, NULL);
            float w = resolve_w(&st, 200.0f);
            if (!nearf(w, expc[i].expected, 0.1f)) {
                fprintf(stderr, "  %s: got %.4f expected %.4f\n", expc[i].cls, w, expc[i].expected);
            }
            check(nearf(w, expc[i].expected, 0.1f), expc[i].cls);
            lp_computed_style_free(&st);
        }
    }

    /* 6. Gradients, Filters, Opacity, z-index, order, scale, zoom, @property */
    {
        LpComputedStyle sg = compute_class(&ss, "grad-atan2", NULL, NULL);
        LpPreparedGradient *pg = NULL;
        bool gok = sg.has_gradient && sg.precise_gradient &&
                   lp_gradient_prepare(sg.precise_gradient, 100.0, 100.0, &pg) == LP_VALUE_OK && pg;
        if (gok) {
            double t0 = lp_gradient_parameter(pg, 0.0, 100.0);
            double t1 = lp_gradient_parameter(pg, 100.0, 0.0);
            gok = nearf((float)t0, 0.0f, 0.02f) && nearf((float)t1, 1.0f, 0.02f);
        }
        lp_gradient_prepared_free(pg);
        check(gok, "linear-gradient(atan2(1,1), ...) == 45deg");
        lp_computed_style_free(&sg);

        LpComputedStyle sc = compute_class(&ss, "conic-atan", NULL, NULL);
        LpPreparedGradient *pc = NULL;
        bool cok = sc.has_gradient && sc.precise_gradient &&
                   lp_gradient_prepare(sc.precise_gradient, 100.0, 100.0, &pc) == LP_VALUE_OK && pc;
        if (cok) {
            /* from 45deg: top-right (100,0) is at 45deg clockwise => parameter 0.0 */
            double t0 = lp_gradient_parameter(pc, 100.0, 0.0);
            double tq = lp_gradient_parameter(pc, 100.0, 100.0); /* 135deg => 0.25 */
            cok = (nearf((float)t0, 0.0f, 0.02f) || nearf((float)t0, 1.0f, 0.02f)) &&
                  nearf((float)tq, 0.25f, 0.02f);
        }
        lp_gradient_prepared_free(pc);
        check(cok, "conic-gradient(from atan(1), ...) == 45deg");
        lp_computed_style_free(&sc);

        LpComputedStyle sf = compute_class(&ss, "flt-math", NULL, NULL);
        check(sf.filter.count == 2 &&
              sf.filter.ops[0].kind == LP_FILTER_HUE_ROTATE && nearf(sf.filter.ops[0].amount, 330.0f, 0.1f) &&
              sf.filter.ops[1].kind == LP_FILTER_BRIGHTNESS && nearf(sf.filter.ops[1].amount, 1.0f, 0.05f),
              "filter: hue-rotate(mod(-30deg,360deg)) brightness(calc(sin(30deg)+0.5))");
        lp_computed_style_free(&sf);

        LpComputedStyle sop = compute_class(&ss, "op-math", NULL, NULL);
        check(nearf(sop.opacity, 0.75f, 0.01f), "opacity: calc(sin(30deg) + 0.25) == 0.75");
        lp_computed_style_free(&sop);

        LpComputedStyle sop2 = compute_class(&ss, "op-pct-round", NULL, NULL);
        check(nearf(sop2.opacity, 0.60f, 0.01f), "opacity: round(55%, 10%) == 0.60");
        lp_computed_style_free(&sop2);

        LpComputedStyle sz = compute_class(&ss, "z-order-math", NULL, NULL);
        check(!sz.z_index_auto && sz.z_index == 40, "z-index: calc(round(nearest, 3.6, 1) * 10) == 40");
        check(sz.order == -2, "order: calc(sign(-5) * 2) == -2");
        check(nearf(sz.flex_grow, 3.0f, 0.01f), "flex-grow: round(2.6) == 3");
        check(nearf(sz.zoom, 1.5f, 0.01f), "zoom: sqrt(2.25) == 1.5");
        lp_computed_style_free(&sz);

        LpComputedStyle sbadz = compute_class(&ss, "z-bad-float", NULL, NULL);
        check(sbadz.z_index_auto, "z-index: 3.6 bare float rejected (remains auto)");
        lp_computed_style_free(&sbadz);

        LpComputedStyle sprop = compute_class(&ss, "reg-math", NULL, NULL);
        check(nearf(resolve_w(&sprop, 200.0f), 110.0f, 0.1f), "@property math: hypot(30px,40px) + round(58px,20px) == 110px");
        check(sprop.transform.count == 1 && nearf(sprop.transform.ops[0].deg, 45.0f, 0.1f), "@property <angle> atan2(1,1) == 45deg");
        lp_computed_style_free(&sprop);
    }

    /* 7. Invalid-value rejection (Chrome 159 parity: prior valid declaration preserved!) */
    {
        const char *inv[] = {
            "inv-unary-fn",
            "inv-round-1arg-len",
            "inv-sin-len",
            "inv-pow-len",
            "inv-sqrt-len",
            "inv-atan2-mismatch",
            "inv-bare-pi",
            "inv-bare-e",
        };
        for (size_t i = 0; i < sizeof(inv) / sizeof(inv[0]); i++) {
            LpComputedStyle st = compute_class(&ss, inv[i], NULL, NULL);
            float w = resolve_w(&st, 200.0f);
            if (!nearf(w, 77.0f, 0.05f)) {
                fprintf(stderr, "  %s: got %.4f expected preserved 77.0\n", inv[i], w);
            }
            check(nearf(w, 77.0f, 0.05f), inv[i]);
            lp_computed_style_free(&st);
        }
    }

    /* 8. @supports valid TRUE and invalid FALSE */
    {
        const char *sup_true[] = {
            "sup-round", "sup-mod", "sup-rem", "sup-abs", "sup-sign",
            "sup-sin", "sup-hypot", "sup-pow", "sup-sqrt", "sup-log",
            "sup-exp", "sup-atan2", "sup-op-round"
        };
        for (size_t i = 0; i < sizeof(sup_true) / sizeof(sup_true[0]); i++) {
            LpComputedStyle st = compute_class(&ss, sup_true[i], NULL, NULL);
            if (st.background_color != 0xFF22C55Eu) {
                fprintf(stderr, "  %s: got 0x%08x expected 0xFF22C55E\n", sup_true[i], st.background_color);
            }
            check(st.background_color == 0xFF22C55Eu, sup_true[i]);
            lp_computed_style_free(&st);
        }

        const char *sup_false[] = {
            "sup-bad-round", "sup-bad-sin", "sup-bad-pow", "sup-bad-sqrt",
            "sup-bad-atan2", "sup-bad-unary", "sup-bad-pi", "sup-bad-op-e"
        };
        for (size_t i = 0; i < sizeof(sup_false) / sizeof(sup_false[0]); i++) {
            LpComputedStyle st = compute_class(&ss, sup_false[i], NULL, NULL);
            if (st.background_color != 0xFF22C55Eu) {
                fprintf(stderr, "  %s: got 0x%08x expected 0xFF22C55E (not matched)\n", sup_false[i], st.background_color);
            }
            check(st.background_color == 0xFF22C55Eu, sup_false[i]);
            lp_computed_style_free(&st);
        }
    }

    /* 9. Live minified Tailwind CSS v4.3.5 arbitrary math utilities at 0 diagnostics */
    {
        DiagCounter dc = {0};
        LpComputedStyle tw1 = compute_classes2(&tw, "w-[round(nearest,107px,20px)]", "opacity-[calc(sin(30deg)+0.25)]", &dc);
        check(nearf(resolve_w(&tw1, 200.0f), 100.0f, 0.1f), "TW4 w-[round(nearest,107px,20px)] == 100px");
        check(nearf(tw1.opacity, 0.75f, 0.01f), "TW4 opacity-[calc(sin(30deg)+0.25)] == 0.75");
        lp_computed_style_free(&tw1);

        LpComputedStyle tw2 = compute_classes2(&tw, "w-[hypot(30px,40px)]", "z-[calc(round(3.6)*10)]", &dc);
        check(nearf(resolve_w(&tw2, 200.0f), 50.0f, 0.1f), "TW4 w-[hypot(30px,40px)] == 50px");
        check(!tw2.z_index_auto && tw2.z_index == 40, "TW4 z-[calc(round(3.6)*10)] == 40");
        lp_computed_style_free(&tw2);

        LpComputedStyle tw3 = compute_classes2(&tw, "w-[calc(sin(30deg)*160px)]", "rotate-[atan2(1,1)]", &dc);
        check(nearf(resolve_w(&tw3, 200.0f), 80.0f, 0.1f), "TW4 w-[calc(sin(30deg)*160px)] == 80px");
        check(tw3.individual_transform_set[1] && nearf(tw3.individual_transform[1].deg, 45.0f, 0.1f),
              "TW4 rotate-[atan2(1,1)] == 45deg");
        lp_computed_style_free(&tw3);

        LpComputedStyle tw4 = compute_classes2(&tw, "w-[mod(115px,30px)]", "scale-[sqrt(2.25)]", &dc);
        check(nearf(resolve_w(&tw4, 200.0f), 25.0f, 0.1f), "TW4 w-[mod(115px,30px)] == 25px");
        check(tw4.individual_transform_set[2] && nearf(tw4.individual_transform[2].sx, 1.5f, 0.02f),
              "TW4 scale-[sqrt(2.25)] == 1.5");
        lp_computed_style_free(&tw4);

        LpComputedStyle tw5 = compute_class(&tw, "w-[abs(-64px)]", NULL, &dc);
        check(nearf(resolve_w(&tw5, 200.0f), 64.0f, 0.1f), "TW4 w-[abs(-64px)] == 64px");
        lp_computed_style_free(&tw5);

        check(dc.count == 0, "TW4 M8k math utilities produce 0 diagnostics");
    }

    lpcss_stylesheet_free(&ss);
    lpcss_stylesheet_free(&tw);
    free(b1);
    free(b2);

    printf("M8k math test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
