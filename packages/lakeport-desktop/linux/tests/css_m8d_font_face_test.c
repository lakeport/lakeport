#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lp_font_face_native.h"
#include "lpcss_native.h"
#include "layout_native.h"
#include "text_pango_native.h"
#include "native_style_engine.h"

static uint8_t *read_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", path); exit(1); }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    assert(sz >= 0);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = malloc((size_t)sz + 1);
    assert(buf != NULL);
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    assert(n == (size_t)sz);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static bool nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static void count_diags(const LpCssDiagnostic *d, void *ctx) {
    size_t *cnt = (size_t *)ctx;
    if (d && d->code != LP_CSS_DIAG_RETAINED) {
        fprintf(stderr, "  [DIAG] code=%s prop=%s val=%s\n",
                lpcss_diagnostic_code_name(d->code),
                d->property ? d->property : "",
                d->value ? d->value : "");
        (*cnt)++;
    }
}

static void init_default_style(LpComputedStyle *cs) {
    memset(cs, 0, sizeof(*cs));
    cs->font_size = 20.0f;
    cs->font_weight = 400.0f;
    cs->font_stretch = 100.0f;
    cs->line_height_kind = LP_LH_NORMAL;
    cs->tab_size = 8.0f;
    cs->white_space = LP_WS_NORMAL;
    cs->opacity = 1.0f;
}

static void test_pure_descriptor_and_matching(void) {
    /* 1. Descriptor parsing: ranges, wildcards, overrides, !important rejection */
    LpFontFaceDesc d1, d2, d3;
    lp_font_face_desc_init(&d1);
    assert(lp_font_face_desc_apply(&d1, "font-family", "'Brand Sans'"));
    assert(lp_font_face_desc_apply(&d1, "src", "local('Missing Local'), url('data:font/ttf;base64,AAEAAA==') format('truetype')"));
    assert(lp_font_face_desc_apply(&d1, "font-weight", "300 700"));
    assert(lp_font_face_desc_apply(&d1, "font-style", "oblique 10deg 20deg"));
    assert(lp_font_face_desc_apply(&d1, "font-stretch", "75% 125%"));
    assert(lp_font_face_desc_apply(&d1, "unicode-range", "U+0030-0039, U+004?, U+0061"));
    assert(lp_font_face_desc_apply(&d1, "font-display", "swap"));
    assert(lp_font_face_desc_apply(&d1, "size-adjust", "125%"));
    assert(lp_font_face_desc_apply(&d1, "ascent-override", "90%"));
    assert(lp_font_face_desc_apply(&d1, "descent-override", "20%"));
    assert(lp_font_face_desc_apply(&d1, "line-gap-override", "10%"));
    assert(lp_font_face_desc_apply(&d1, "font-feature-settings", "'tnum' 1, 'liga' 0"));
    assert(lp_font_face_desc_apply(&d1, "font-variation-settings", "'wght' 550"));
    /* !important must be ignored per CSS Fonts 4 §4 */
    assert(!lp_font_face_desc_apply(&d1, "size-adjust", "200% !important"));
    lp_font_face_desc_finalize(&d1);

    assert(d1.valid);
    assert(strcmp(d1.family, "Brand Sans") == 0);
    assert(d1.src_count == 2);
    assert(d1.srcs[0].kind == LP_FONT_SRC_LOCAL && strcmp(d1.srcs[0].value, "Missing Local") == 0);
    assert(d1.srcs[1].kind == LP_FONT_SRC_URL && d1.srcs[1].format_hint == LP_FONT_FMT_TTF);
    assert(nearf(d1.weight_min, 300.0f, 0.01f) && nearf(d1.weight_max, 700.0f, 0.01f));
    assert(d1.style_kind == LP_FONT_STYLE_OBLIQUE);
    assert(nearf(d1.oblique_min_deg, 10.0f, 0.01f) && nearf(d1.oblique_max_deg, 20.0f, 0.01f));
    assert(nearf(d1.stretch_min_pct, 75.0f, 0.01f) && nearf(d1.stretch_max_pct, 125.0f, 0.01f));
    assert(d1.display == LP_FONT_DISPLAY_SWAP);
    assert(nearf(d1.size_adjust, 1.25f, 0.001f));
    assert(d1.has_ascent_override && nearf(d1.ascent_override, 0.90f, 0.001f));
    assert(d1.has_descent_override && nearf(d1.descent_override, 0.20f, 0.001f));
    assert(d1.has_line_gap_override && nearf(d1.line_gap_override, 0.10f, 0.001f));
    assert(d1.feature_count == 2 && strcmp(d1.features[0].tag, "tnum") == 0 && d1.features[0].value == 1);
    assert(d1.variation_count == 1 && strcmp(d1.variations[0].tag, "wght") == 0 && nearf(d1.variations[0].value, 550.0f, 0.01f));

    /* unicode-range checks: U+0030-0039, U+0040-004F (U+004?), U+0061 ('a') */
    assert(lp_font_face_covers_cp(&d1, '0'));
    assert(lp_font_face_covers_cp(&d1, '9'));
    assert(lp_font_face_covers_cp(&d1, 'A'));  /* 0x41 */
    assert(lp_font_face_covers_cp(&d1, 'O'));  /* 0x4F */
    assert(!lp_font_face_covers_cp(&d1, 'P')); /* 0x50 */
    assert(lp_font_face_covers_cp(&d1, 'a'));  /* 0x61 */
    assert(!lp_font_face_covers_cp(&d1, 'b')); /* 0x62 */

    /* Metric override math with size-adjust: 125% (scaled_px = 20 * 1.25 = 25px) */
    float adj_asc = 0, adj_dsc = 0, adj_gap = 0;
    lp_font_face_apply_metrics(&d1, 20.0f, 16.0f, 4.0f, 0.0f, &adj_asc, &adj_dsc, &adj_gap);
    assert(nearf(adj_asc, 22.5f, 0.01f));
    assert(nearf(adj_dsc, 5.0f, 0.01f));
    assert(nearf(adj_gap, 2.5f, 0.01f));

    /* 2. CSS Fonts 4 §5.2 matching: weight, style, source-order tie-breaking */
    lp_font_face_desc_init(&d2);
    lp_font_face_desc_apply(&d2, "font-family", "TestMatch");
    lp_font_face_desc_apply(&d2, "src", "url('a.ttf')");
    lp_font_face_desc_apply(&d2, "font-weight", "400");
    lp_font_face_desc_finalize(&d2);

    lp_font_face_desc_init(&d3);
    lp_font_face_desc_apply(&d3, "font-family", "TestMatch");
    lp_font_face_desc_apply(&d3, "src", "url('b.ttf')");
    lp_font_face_desc_apply(&d3, "font-weight", "700");
    lp_font_face_desc_finalize(&d3);

    LpFontFaceDesc d4;
    lp_font_face_desc_init(&d4);
    lp_font_face_desc_apply(&d4, "font-family", "TestMatch");
    lp_font_face_desc_apply(&d4, "src", "url('c.ttf')");
    lp_font_face_desc_apply(&d4, "font-weight", "400"); /* duplicate weight, later in source order */
    lp_font_face_desc_finalize(&d4);

    const LpFontFaceDesc *arr[3] = { &d2, &d3, &d4 };
    /* Weight 400 ties between idx 0 and idx 2 -> later (idx 2) wins per CSS Fonts 4 §5.2 */
    assert(lp_font_face_match_family(arr, NULL, 3, "testmatch", 400.0f, false, 100.0f, 0) == 2);
    /* Weight 600 -> prefers >= 600 (idx 1, weight 700) */
    assert(lp_font_face_match_family(arr, NULL, 3, "TestMatch", 600.0f, false, 100.0f, 0) == 1);
    /* Weight 500 -> prefers 400-500 then <500 (idx 2, weight 400 beats 700) */
    assert(lp_font_face_match_family(arr, NULL, 3, "TestMatch", 500.0f, false, 100.0f, 0) == 2);

    /* Loaded mask skipping idx 2 falls back to idx 0 */
    bool mask[3] = { true, true, false };
    assert(lp_font_face_match_family(arr, mask, 3, "TestMatch", 400.0f, false, 100.0f, 0) == 0);

    lp_font_face_desc_free(&d1);
    lp_font_face_desc_free(&d2);
    lp_font_face_desc_free(&d3);
    lp_font_face_desc_free(&d4);
    printf("  [PASS] pure descriptor parsing, unicode-range, metric overrides, and §5.2 matching\n");
}

static void test_lpcss_and_pango_integration(const char *lpcss_path, const char *base_dir, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *bytes = read_all(lpcss_path, &len);

    LpCssStylesheet sheet = {0};
    char err_buf[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err_buf, sizeof(err_buf)));
    assert(sheet.font_face_count >= 11);
    size_t diags = 0;
    lpcss_audit_declarations(&sheet, count_diags, &diags);
    assert(diags == 0);
    printf("  [PASS] .lpcss flag 4096 decoded (%u @font-face rules, 0 diagnostics)\n", sheet.font_face_count);

    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, 1 };
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, &fcfg, &tm, NULL) == LP_PANGO_READY);
    assert(tm != NULL);

    LpViewport vp_narrow = lp_viewport_make(400.0f, 600.0f, 1.0f, 1.0f, false);
    LpViewport vp_wide = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);

    assert(lp_measurer_register_font_faces(tm, &sheet, vp_wide, base_dir) == LP_PANGO_READY);

    /* Ahem via data: base64 under synthetic alias */
    LpComputedStyle cs_ahem;
    init_default_style(&cs_ahem);
    cs_ahem.font_family = "M8dAhemAlias";
    LpTextMetrics m_ahem = {0};
    lp_measurer_measure(tm, "ABCD", &cs_ahem, INFINITY, 0, &m_ahem);
    /* Ahem is 1em square per glyph: 4 * 20px = 80px */
    assert(nearf(m_ahem.width, 80.0f, 1.5f));

    /* Verify zero pollution: real Inter is proportional ("iiii" << 4 * 20px) */
    LpComputedStyle cs_inter;
    init_default_style(&cs_inter);
    cs_inter.font_family = "Inter";
    LpTextMetrics m_inter = {0};
    lp_measurer_measure(tm, "iiii", &cs_inter, INFINITY, 0, &m_inter);
    assert(m_inter.width > 5.0f && m_inter.width < 40.0f);

    /* Relative file path @font-face */
    LpComputedStyle cs_file;
    init_default_style(&cs_file);
    cs_file.font_family = "M8dFileAhem";
    LpTextMetrics m_file = {0};
    lp_measurer_measure(tm, "ABCD", &cs_file, INFINITY, 0, &m_file);
    assert(nearf(m_file.width, 80.0f, 1.5f));

    /* size-adjust: 150% on Ahem => 4 * 30px = 120px */
    LpComputedStyle cs_adj;
    init_default_style(&cs_adj);
    cs_adj.font_family = "M8dSizeAdjust150";
    LpTextMetrics m_adj = {0};
    lp_measurer_measure(tm, "ABCD", &cs_adj, INFINITY, 0, &m_adj);
    assert(nearf(m_adj.width, 120.0f, 2.0f));

    /* Metric overrides: ascent-override: 120%; descent-override: 30%; line-gap-override: 10% at 20px */
    LpComputedStyle cs_ov;
    init_default_style(&cs_ov);
    cs_ov.font_family = "M8dMetricOverride";
    LpNativeTypography typo = {0};
    LpNativeError err = {0};
    assert(lp_measurer_typography(tm, &cs_ov, &typo, &err) == LP_NATIVE_READY);
    /* adj_asc=24, adj_dsc=6, adj_gap=2 => asc_eff=25, dsc_eff=7, normal_lh=32 */
    assert(nearf(typo.ascent_css_px, 25.0f, 0.5f));
    assert(nearf(typo.descent_css_px, 7.0f, 0.5f));
    assert(nearf(typo.line_height_css_px, 32.0f, 0.5f));

    /* unicode-range: digits U+0030-0039 in Ahem, letters fallback to Inter */
    LpComputedStyle cs_ur;
    init_default_style(&cs_ur);
    cs_ur.font_family = "M8dDigitsOnly, Inter";
    LpTextMetrics m_ur_digits = {0}, m_ur_letters = {0}, m_ur_mixed = {0};
    lp_measurer_measure(tm, "1234", &cs_ur, INFINITY, 0, &m_ur_digits);
    lp_measurer_measure(tm, "iiii", &cs_ur, INFINITY, 0, &m_ur_letters);
    lp_measurer_measure(tm, "1234iiii", &cs_ur, INFINITY, 0, &m_ur_mixed);
    assert(nearf(m_ur_digits.width, 80.0f, 1.5f));
    assert(m_ur_letters.width > 5.0f && m_ur_letters.width < 40.0f);
    assert(nearf(m_ur_mixed.width, m_ur_digits.width + m_ur_letters.width, 3.0f));

    /* Invalid local() + format('woff2') falls through to valid format('truetype') in same src list */
    LpComputedStyle cs_fb;
    init_default_style(&cs_fb);
    cs_fb.font_family = "M8dSrcFallback";
    LpTextMetrics m_fb = {0};
    lp_measurer_measure(tm, "ABCD", &cs_fb, INFINITY, 0, &m_fb);
    assert(nearf(m_fb.width, 80.0f, 1.5f));

    /* @media (min-width: 600px) conditional @font-face: wide=Ahem (80px), narrow=Inter (<40px for "iiii") */
    LpComputedStyle cs_media;
    init_default_style(&cs_media);
    cs_media.font_family = "M8dMediaFace, Inter";
    LpTextMetrics m_wide = {0}, m_narrow = {0};
    lp_measurer_measure(tm, "iiii", &cs_media, INFINITY, 0, &m_wide);
    assert(nearf(m_wide.width, 80.0f, 1.5f));

    assert(lp_measurer_register_font_faces(tm, &sheet, vp_narrow, base_dir) == LP_PANGO_READY);
    lp_measurer_measure(tm, "iiii", &cs_media, INFINITY, 0, &m_narrow);
    assert(m_narrow.width > 5.0f && m_narrow.width < 40.0f);

    /* Source-order last-wins tie breaking: M8dTieFace declares Inter first then Ahem second -> Ahem wins */
    LpComputedStyle cs_tie;
    init_default_style(&cs_tie);
    cs_tie.font_family = "M8dTieFace";
    LpTextMetrics m_tie = {0};
    lp_measurer_measure(tm, "iiii", &cs_tie, INFINITY, 0, &m_tie);
    assert(nearf(m_tie.width, 80.0f, 1.5f));

    /* Weight matching: weight 400 = Inter, weight 700 = Ahem */
    LpComputedStyle cs_w400, cs_w700;
    init_default_style(&cs_w400);
    cs_w400.font_weight = 400.0f;
    cs_w400.font_family = "M8dWeightFamily";
    init_default_style(&cs_w700);
    cs_w700.font_weight = 700.0f;
    cs_w700.font_family = "M8dWeightFamily";
    LpTextMetrics m_w400 = {0}, m_w700 = {0};
    lp_measurer_measure(tm, "iiii", &cs_w400, INFINITY, 0, &m_w400);
    lp_measurer_measure(tm, "iiii", &cs_w700, INFINITY, 0, &m_w700);
    assert(m_w400.width > 5.0f && m_w400.width < 40.0f);
    assert(nearf(m_w700.width, 80.0f, 1.5f));

    /* Clear registration cleanly restores non-polluted lookup */
    assert(lp_measurer_register_font_faces(tm, NULL, vp_wide, NULL) == LP_PANGO_READY);

    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);
    free(bytes);
    printf("  [PASS] Pango @font-face registration, data:/file:, size-adjust, metric overrides, unicode-range, @media, tie-break, weight selection\n");
}

static void test_tailwind_v4_font_face(const char *tw_lpcss_path, const char *fonts_dir) {
    size_t len = 0;
    uint8_t *bytes = read_all(tw_lpcss_path, &len);
    LpCssStylesheet sheet = {0};
    char err_buf[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err_buf, sizeof(err_buf)));
    assert(sheet.font_face_count >= 1);

    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, 1 };
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, &fcfg, &tm, NULL) == LP_PANGO_READY);
    LpViewport vp = lp_viewport_make(1280.0f, 800.0f, 1.0f, 1.0f, false);
    assert(lp_measurer_register_font_faces(tm, &sheet, vp, NULL) == LP_PANGO_READY);

    LpStyleQueryNode html_qn = {0};
    html_qn.tag_kind = LP_TAG_KIND_HTML;
    LpComputedStyle html_cs = {0};
    assert(lpcss_cascade_compute_checked(&sheet, &html_qn, NULL, vp, &html_cs, NULL) == LP_CSS_COMPUTE_OK);

    LpStyleQueryNode body_qn = {0};
    body_qn.tag_kind = LP_TAG_KIND_BODY;
    body_qn.style_parent = &html_qn;
    LpComputedStyle body_cs = {0};
    assert(lpcss_cascade_compute_checked(&sheet, &body_qn, &html_cs, vp, &body_cs, NULL) == LP_CSS_COMPUTE_OK);

    char *classes[2] = { (char *)"font-brand", (char *)"text-[20px]" };
    LpNodeStyle rec = {0};
    rec.classes = classes;
    rec.class_count = 2;
    LpStyleQueryNode node = {0};
    node.tag_kind = LP_TAG_KIND_DIV;
    node.record = &rec;
    node.style_parent = &body_qn;
    LpComputedStyle cs = {0};
    size_t diags = 0;
    LpCssDiagnosticOptions dopt = { count_diags, &diags, "m8d-tw4" };
    assert(lpcss_cascade_compute_checked(&sheet, &node, &body_cs, vp, &cs, &dopt) == LP_CSS_COMPUTE_OK);
    assert(diags == 0);
    assert(cs.font_family != NULL && strstr(cs.font_family, "TwBrandFace") != NULL);

    LpTextMetrics m = {0};
    lp_measurer_measure(tm, "ABCD", &cs, INFINITY, 0, &m);
    /* TwBrandFace is Ahem -> 4 * 20 = 80px */
    assert(nearf(m.width, 80.0f, 1.5f));

    lp_computed_style_free(&cs);
    lp_computed_style_free(&body_cs);
    lp_computed_style_free(&html_cs);
    lp_measurer_destroy(tm);
    lpcss_stylesheet_free(&sheet);
    free(bytes);
    printf("  [PASS] live minified Tailwind v4.3.5 @font-face + @theme --font-brand (0 diagnostics, 80px exact Ahem advance)\n");
}

int main(int argc, char **argv) {
    assert(argc == 5);
    const char *lpcss_path = argv[1];
    const char *base_dir = argv[2];
    const char *fonts_dir = argv[3];
    const char *tw_lpcss_path = argv[4];

    test_pure_descriptor_and_matching();
    test_lpcss_and_pango_integration(lpcss_path, base_dir, fonts_dir);
    test_tailwind_v4_font_face(tw_lpcss_path, fonts_dir);
    printf("[M8d] ALL TESTS PASSED!\n");
    return 0;
}
