#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../lp_color_gradient.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_checks = 0;
static int g_failures = 0;

static void check_bool(bool ok, const char *label) {
    g_checks++;
    if (!ok) {
        g_failures++;
        fprintf(stderr, "FAIL [%d]: %s\n", g_checks, label);
    }
}

static void check_rgba(LpColor got, int er, int eg, int eb, int ea, int tol, const char *label) {
    int gr = (int)((got >> 16) & 255u);
    int gg = (int)((got >> 8) & 255u);
    int gb = (int)(got & 255u);
    int ga = (int)((got >> 24) & 255u);
    int dr = abs(gr - er), dg = abs(gg - eg), db = abs(gb - eb), da = abs(ga - ea);
    int md = dr > dg ? dr : dg;
    if (db > md) md = db;
    if (da > md) md = da;
    /* Note: for fully transparent colors (alpha == 0), RGB channels are invisible when composited. */
    bool ok = (ea == 0 && ga == 0) ? true : (md <= tol);
    g_checks++;
    if (!ok) {
        g_failures++;
        fprintf(stderr, "FAIL [%d]: %s: got rgba(%d,%d,%d,%d) expected rgba(%d,%d,%d,%d) delta=%d tol=%d\n",
                g_checks, label, gr, gg, gb, ga, er, eg, eb, ea, md, tol);
    }
}

static bool load_lpcss(const char *path, LpCssStylesheet *sheet) {
    FILE *fp = fopen(path, "rb");
    if (!fp) { fprintf(stderr, "cannot open %s\n", path); return false; }
    fseek(fp, 0, SEEK_END);
    long sz = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (sz <= 0) { fclose(fp); return false; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) { fclose(fp); return false; }
    size_t nr = fread(buf, 1, (size_t)sz, fp);
    fclose(fp);
    char err[256] = {0};
    bool ok = (nr == (size_t)sz) && lpcss_parse(buf, nr, sheet, err, sizeof(err));
    if (!ok) fprintf(stderr, "lpcss_parse(%s) failed: %s\n", path, err);
    free(buf);
    return ok;
}

typedef struct { size_t count; } DiagCounter;
static void diag_sink(const LpCssDiagnostic *d, void *ud) {
    DiagCounter *dc = (DiagCounter *)ud;
    dc->count++;
    fprintf(stderr, "DIAG[%s]: %s = %s\n",
            lpcss_diagnostic_code_name(d->code),
            d->property ? d->property : "",
            d->value ? d->value : "");
}

static LpComputedStyle compute_for_class(const LpCssStylesheet *sheet,
                                         const LpStyleQueryNode *parent_node,
                                         const LpComputedStyle *parent,
                                         const char *cls, LpViewport vp, const LpCssDiagnosticOptions *diags) {
    char *cls_copy = strdup(cls);
    char *classes[1] = {cls_copy};
    LpNodeStyle rec;
    memset(&rec, 0, sizeof(rec));
    rec.classes = classes;
    rec.class_count = 1;
    LpStyleQueryNode node;
    memset(&node, 0, sizeof(node));
    node.tag_kind = LP_TAG_KIND_DIV;
    node.record = &rec;
    node.style_parent = parent_node;
    LpComputedStyle st;
    memset(&st, 0, sizeof(st));
    lpcss_cascade_compute_checked(sheet, &node, parent, vp, &st, diags);
    free(cls_copy);
    return st;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <m8h_probe.lpcss> <m8h_tw.lpcss>\n", argv[0]);
        return 2;
    }

    LpCssStylesheet sheet = {0};
    if (!load_lpcss(argv[1], &sheet)) return 1;

    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpStyleQueryNode root_node;
    memset(&root_node, 0, sizeof(root_node));
    root_node.tag_kind = LP_TAG_KIND_HTML;
    LpComputedStyle root_st;
    memset(&root_st, 0, sizeof(root_st));
    DiagCounter probe_dc = {0};
    LpCssDiagnosticOptions diags = {diag_sink, &probe_dc, "m8h-probe"};
    lpcss_cascade_compute_checked(&sheet, &root_node, NULL, vp, &root_st, &diags);

    LpStyleQueryNode body_node;
    memset(&body_node, 0, sizeof(body_node));
    body_node.tag_kind = LP_TAG_KIND_BODY;
    body_node.style_parent = &root_node;
    LpComputedStyle body_st;
    memset(&body_st, 0, sizeof(body_st));
    lpcss_cascade_compute_checked(&sheet, &body_node, &root_st, vp, &body_st, &diags);

    /* 1. All 35 Chrome 159 probe.html cases (c1..c28, bad1..bad5, sup1..sup2) */
    struct { const char *cls; bool fg; int r, g, b, a; } probe1[] = {
        {"c1",  false,  59, 130, 246, 255},
        {"c2",  false, 196, 125,   9, 255},
        {"c3",  false, 239,  68,  68,  64},
        {"c4",  false, 239,  68,  68, 128},
        {"c5",  false, 255,  64,   0, 191},
        {"c6",  false, 246, 175,  59, 255},
        {"c7",  false, 161, 184, 220, 255},
        {"c8",  false,   0,   0,   0,   0}, /* calc(h + 60deg) invalid */
        {"c9",  false, 246,  85, 146, 255},
        {"c10", false, 112, 169, 255, 255},
        {"c11", false, 194, 101, 124, 255},
        {"c12", false, 233, 154,   0, 255},
        {"c13", false, 255, 138, 141, 255},
        {"c14", false,  59, 130, 246, 102},
        {"c15", false,  29, 130, 197, 255},
        {"c16", false,  59, 130, 246, 255},
        {"c17", false,  59, 130, 246, 255},
        {"c18", false,  59, 130, 246, 255},
        {"c19", false, 255, 148, 153, 255},
        {"c20", false,  72, 102, 176, 204},
        {"c21", false, 144, 200, 255, 255},
        {"c22", false, 100,  50, 200, 255},
        {"c23", false,  59,   0, 246, 255},
        {"c24", false, 255, 255, 255, 255},
        {"c25", false,   0,   0,   0,   0}, /* calc(h + 0.5turn) invalid */
        {"c26", false, 128, 130, 246, 255},
        {"c27", false, 108, 187, 255, 255},
        {"c28", false, 172, 129, 189, 255},
        {"bad1",false,   0,   0,   0,   0},
        {"bad2",false,   0,   0,   0,   0},
        {"bad3",false,   0,   0,   0,   0},
        {"bad4",false,   0,   0,   0,   0},
        {"bad5",false,   0,   0,   0,   0},
        {"sup1",true,    0, 200,   0, 255},
        {"sup2",true,    1,   1,   1, 255},
        {"sup3",true,    0, 180,  90, 255} /* @supports not (color: rgb(from red h s l)) */
    };
    for (size_t i = 0; i < sizeof(probe1) / sizeof(probe1[0]); i++) {
        LpComputedStyle st = compute_for_class(&sheet, &body_node, &body_st, probe1[i].cls, vp, &diags);
        LpColor got = probe1[i].fg ? st.color : st.background_color;
        check_rgba(got, probe1[i].r, probe1[i].g, probe1[i].b, probe1[i].a, 1, probe1[i].cls);
        lp_computed_style_free(&st);
    }

    /* 2. All 29 Chrome 159 probe2.html cases (p1..p29) */
    struct { const char *cls; int r, g, b, a; } probe2[] = {
        {"p1",  100,   0, 200, 255},
        {"p2",  100,   0, 200, 255},
        {"p3",    0,   0,   0,   0}, /* calc(r + 10%) invalid */
        {"p4",    0,   0,   0,   0}, /* calc(s + 10%) invalid */
        {"p5",   59, 130, 246, 255},
        {"p6",   59, 130, 246, 255},
        {"p7",   59, 130, 246, 255},
        {"p8",   59, 130, 246, 255},
        {"p9",   59, 130, 246, 255},
        {"p10",   0, 144, 246, 255},
        {"p11",   0, 130, 246, 255},
        {"p12",   0, 135, 246, 255},
        {"p13",   0, 131, 246, 255},
        {"p14",   0, 142, 246, 255},
        {"p15", 191,  64,  64, 255},
        {"p16",  64, 191,  64, 255},
        {"p17",  59, 130, 246, 179},
        {"p18",   0,   0,   0,   0}, /* / none -> alpha 0 */
        {"p19",  26,  98, 211, 128},
        {"p20", 118,  80, 200, 255},
        {"p21", 141, 150, 246, 255},
        {"p22", 246, 237,  59, 255},
        {"p23", 100, 150, 200, 255},
        {"p24",  59, 130, 246, 128},
        {"p25", 175,  59, 246, 128},
        {"p26", 190,  43,  81, 191},
        {"p27",   3,  82, 194, 255},
        {"p28",   0,   0,   0,   0}, /* xyz r g b invalid */
        {"p29",   0,   0,   0,   0}  /* srgb x y z invalid */
    };
    for (size_t i = 0; i < sizeof(probe2) / sizeof(probe2[0]); i++) {
        LpComputedStyle st = compute_for_class(&sheet, &body_node, &body_st, probe2[i].cls, vp, &diags);
        check_rgba(st.background_color, probe2[i].r, probe2[i].g, probe2[i].b, probe2[i].a, 1, probe2[i].cls);
        lp_computed_style_free(&st);
    }

    /* 3. Foreground color, border-color, outline-color, box-shadow, @property <color>, math extras */
    {
        LpComputedStyle st = compute_for_class(&sheet, &body_node, &body_st, "extra-props", vp, &diags);
        check_rgba(st.color, 246, 175, 59, 255, 1, "extra-props color hsl(from #3b82f6 calc(h + 180) s l)");
        check_rgba(st.border_top_color, 255, 138, 141, 255, 1, "extra-props border oklch(from ...)");
        check_rgba(st.outline_color, 59, 130, 246, 128, 1, "extra-props outline rgb(from ... / 0.5)");
        check_bool(st.shadow_count == 1, "extra-props box-shadow count == 1");
        if (st.shadow_count == 1) {
            check_rgba(st.shadows[0].color, 29, 130, 197, 191, 1, "extra-props box-shadow relative color");
        }
        check_rgba(st.background_color, 161, 184, 220, 255, 1, "extra-props @property <color> relative tint");
        lp_computed_style_free(&st);

        LpComputedStyle fb = compute_for_class(&sheet, &body_node, &body_st, "fallback-rel", vp, &diags);
        check_rgba(fb.background_color, 16, 185, 129, 255, 0, "fallback-rel invalid relative color falls back to #10b981");
        lp_computed_style_free(&fb);
    }

    /* 4. Extra CSS Values 4 math functions in color channels (sin, cos, pow, sqrt, hypot, rem, sign, pi, e) */
    {
        LpColor col = 0;
        check_bool(lpcss_parse_color("rgb(from #000000 calc(sin(90deg) * 200) calc(pow(2, 7)) calc(sqrt(10000)))", 0xff000000u, &col),
                   "math fn sin/pow/sqrt in rgb(from ...)");
        check_rgba(col, 200, 128, 100, 255, 1, "math fn sin/pow/sqrt result");
        check_bool(lpcss_parse_color("rgb(from #3b82f6 calc(hypot(30, 40)) calc(abs(sign(-5)) * 100) calc(rem(250, 100)))", 0xff000000u, &col),
                   "math fn hypot/sign/rem in rgb(from ...)");
        check_rgba(col, 50, 100, 50, 255, 1, "math fn hypot/sign/rem result");
        check_bool(lpcss_parse_color("hwb(120deg 20% 30%)", 0xff000000u, &col), "absolute hwb()");
        check_rgba(col, 51, 179, 51, 255, 1, "absolute hwb(120deg 20% 30%)");
        check_bool(lpcss_parse_color("color(a98-rgb 0.342821 0.50575 0.94989)", 0xff000000u, &col), "absolute color(a98-rgb ...)");
        check_rgba(col, 59, 130, 246, 255, 1, "absolute color(a98-rgb) matches #3b82f6");
        check_bool(lpcss_parse_color("color(xyz-d50 0.236894 0.225612 0.680377)", 0xff000000u, &col), "absolute color(xyz-d50 ...)");
        check_rgba(col, 59, 130, 246, 255, 1, "absolute color(xyz-d50) matches #3b82f6");
        /* Adversarial / depth-guarded invalid inputs must reject cleanly without crash/leak */
        check_bool(!lpcss_parse_color("rgb(from #3b82f6 calc(r / 0) g b)", 0xff000000u, &col), "div-by-zero rejected");
        check_bool(!lpcss_parse_color("rgb(from #3b82f6 calc(r+10) g b)", 0xff000000u, &col), "missing ws around + rejected");
        check_bool(!lpcss_parse_color("rgb(from #3b82f6 r g b / 0.5 / 0.5)", 0xff000000u, &col), "double slash rejected");
        check_bool(!lpcss_parse_color("rgb(from #3b82f6 r g b / )", 0xff000000u, &col), "empty alpha rejected");
        check_bool(!lpcss_parse_color("hwb(120, 20%, 30%)", 0xff000000u, &col), "legacy commas in hwb rejected");
    }

    /* 5. Precise LpColorValue & gradient stops with relative color syntax */
    {
        LpColorValue cur = lp_color_value_from_argb(0xffe11d48u);
        LpColorValue parsed = {{0}, 1, LP_COLOR_SRGB, 0, true};
        const char *rel = "oklch(from currentColor calc(l + 0.2) calc(c * 0.6) h)";
        check_bool(lp_color_value_parse(rel, strlen(rel), &cur, &parsed) == LP_VALUE_OK,
                   "lp_color_value_parse oklch(from currentColor ...)");
        check_bool(!parsed.legacy_srgb, "relative color is modern syntax (not legacy_srgb)");

        const char *grad_css = "linear-gradient(to right, oklch(from #3b82f6 calc(l + 0.15) c h), oklch(from #3b82f6 calc(l - 0.15) c h))";
        LpGradientUnits gu = {16.0, 16.0, 800.0, 600.0};
        LpPreciseGradient *pg = NULL;
        LpPreparedGradient *prep = NULL;
        check_bool(lp_gradient_value_parse(grad_css, strlen(grad_css), &cur, gu, &pg) == LP_VALUE_OK && pg != NULL,
                   "gradient with relative color stops parses");
        if (pg) {
            check_bool(lp_gradient_prepare(pg, 200.0, 40.0, &prep) == LP_VALUE_OK && prep != NULL,
                       "gradient with relative color stops prepares");
            if (prep) {
                double rgba0[4] = {0}, rgba1[4] = {0};
                check_bool(lp_gradient_eval_srgb(prep, 0.0, 20.0, rgba0) &&
                           lp_gradient_eval_srgb(prep, 200.0, 20.0, rgba1),
                           "gradient with relative color stops evaluates");
                check_bool(rgba0[1] > rgba1[1] + 0.2, "lighter start stop > darker end stop");
                lp_gradient_prepared_free(prep);
            }
            lp_gradient_value_free(pg);
        }
    }

    lp_computed_style_free(&body_st);
    lp_computed_style_free(&root_st);
    lpcss_stylesheet_free(&sheet);

    /* 6. Live minified Tailwind CSS v4.3.5 arbitrary relative color utilities */
    LpCssStylesheet tw = {0};
    if (!load_lpcss(argv[2], &tw)) return 1;
    DiagCounter tw_dc = {0};
    LpCssDiagnosticOptions tw_diags = {diag_sink, &tw_dc, "m8h-tw"};
    LpComputedStyle tw_root;
    memset(&tw_root, 0, sizeof(tw_root));
    lpcss_cascade_compute_checked(&tw, &root_node, NULL, vp, &tw_root, &tw_diags);
    LpComputedStyle tw_body;
    memset(&tw_body, 0, sizeof(tw_body));
    lpcss_cascade_compute_checked(&tw, &body_node, &tw_root, vp, &tw_body, &tw_diags);
    {
        LpComputedStyle s1 = compute_for_class(&tw, &body_node, &tw_body, "bg-[oklch(from_#3b82f6_calc(l+0.15)_calc(c*0.8)_calc(h+120))]", vp, &tw_diags);
        check_rgba(s1.background_color, 255, 138, 141, 255, 1, "Tailwind v4.3.5 arbitrary bg-[oklch(from_...)]");
        lp_computed_style_free(&s1);

        LpComputedStyle s2 = compute_for_class(&tw, &body_node, &tw_body, "text-[hsl(from_#3b82f6_calc(h+180)_s_l)]", vp, &tw_diags);
        check_rgba(s2.color, 246, 175, 59, 255, 1, "Tailwind v4.3.5 arbitrary text-[hsl(from_...)]");
        lp_computed_style_free(&s2);

        LpComputedStyle s3 = compute_for_class(&tw, &body_node, &tw_body, "border-[color(from_#3b82f6_display-p3_calc(r*0.5)_calc(g*1.1)_b)]", vp, &tw_diags);
        check_rgba(s3.border_top_color, 0, 144, 246, 255, 1, "Tailwind v4.3.5 arbitrary border-[color(from_..._display-p3_...)]");
        lp_computed_style_free(&s3);

        LpComputedStyle s4 = compute_for_class(&tw, &body_node, &tw_body, "bg-[rgb(from_#ef4444_r_g_b/0.5)]", vp, &tw_diags);
        check_rgba(s4.background_color, 239, 68, 68, 128, 1, "Tailwind v4.3.5 arbitrary bg-[rgb(from_..._/0.5)]");
        lp_computed_style_free(&s4);

        LpComputedStyle s5 = compute_for_class(&tw, &body_node, &tw_body, "bg-[color-mix(in_oklch,oklch(from_#3b82f6_calc(l+0.15)_c_h),#ffffff_25%)]", vp, &tw_diags);
        check_rgba(s5.background_color, 144, 200, 255, 255, 1, "Tailwind v4.3.5 arbitrary color-mix + relative oklch");
        lp_computed_style_free(&s5);
    }
    check_bool(tw_dc.count == 0, "Tailwind v4.3.5 relative color diagnostics == 0");
    lp_computed_style_free(&tw_body);
    lp_computed_style_free(&tw_root);
    lpcss_stylesheet_free(&tw);

    printf("css_m8h_relative_color_test: %d/%d checks passed\n", g_checks - g_failures, g_checks);
    return g_failures ? 1 : 0;
}
