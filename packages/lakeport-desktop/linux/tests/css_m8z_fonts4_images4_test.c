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
#include "lp_multicol_float_native.h"
#include "lp_mask_native.h"
#include "lp_bg_blend_native.h"
#include "lp_border_image_native.h"

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "FAIL: cannot open %s\n", path);
        exit(1);
    }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    assert(sz > 0);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    assert(buf != NULL);
    assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static int g_checks = 0;
#define CHK(cond) do { \
    g_checks++; \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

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

static bool has_feat(const LpFontFeature *feats, size_t n, const char *tag, int32_t val) {
    for (size_t i = 0; i < n; i++) {
        if (memcmp(feats[i].tag, tag, 4) == 0 && feats[i].value == val) return true;
    }
    return false;
}

static LpSmallCapsSynthMode check_sc_mode(LpFontVariantCaps caps, LpFontSynthesisMode syn, bool native_caps) {
    LpComputedStyle cs;
    lp_computed_style_init(&cs);
    cs.font_variant_caps = caps;
    cs.font_synthesis_small_caps = syn;
    LpSmallCapsSynthMode m = lp_font_small_caps_synth_mode(&cs, native_caps);
    lp_computed_style_free(&cs);
    return m;
}

/* Minimal synthetic GSUB table + small-caps run helper checks */
static void test_gsub_and_small_caps_helpers(void) {
    uint8_t gsub[64];
    memset(gsub, 0, sizeof(gsub));
    gsub[0] = 0; gsub[1] = 1; gsub[2] = 0; gsub[3] = 0;
    gsub[4] = 0; gsub[5] = 10;
    gsub[6] = 0; gsub[7] = 12;
    gsub[8] = 0; gsub[9] = 56;
    gsub[12] = 0; gsub[13] = 2;
    memcpy(&gsub[14], "liga", 4); gsub[18] = 0; gsub[19] = 14;
    memcpy(&gsub[20], "smcp", 4); gsub[24] = 0; gsub[25] = 20;
    gsub[26] = 0; gsub[27] = 0; gsub[28] = 0; gsub[29] = 1; gsub[30] = 0; gsub[31] = 0;
    gsub[32] = 0; gsub[33] = 0; gsub[34] = 0; gsub[35] = 1; gsub[36] = 0; gsub[37] = 1;

    CHK(lp_font_gsub_table_has_feature(gsub, sizeof(gsub), "smcp") == true);
    CHK(lp_font_gsub_table_has_feature(gsub, sizeof(gsub), "liga") == true);
    CHK(lp_font_gsub_table_has_feature(gsub, sizeof(gsub), "c2sc") == false);
    CHK(lp_font_gsub_table_has_feature(gsub, 8, "smcp") == false);
    CHK(lp_font_gsub_table_has_feature(NULL, 64, "smcp") == false);

    /* Feature with lookupIndexCount == 0 must be ignored */
    gsub[35] = 0;
    CHK(lp_font_gsub_table_has_feature(gsub, sizeof(gsub), "smcp") == false);
    gsub[35] = 1;

    /* Small-caps synthesis mode logic */
    CHK(check_sc_mode(LP_FVC_NORMAL, LP_FSYN_AUTO, false) == LP_SC_SYNTH_NONE);
    CHK(check_sc_mode(LP_FVC_SMALL_CAPS, LP_FSYN_AUTO, true) == LP_SC_SYNTH_NONE);
    CHK(check_sc_mode(LP_FVC_SMALL_CAPS, LP_FSYN_AUTO, false) == LP_SC_SYNTH_LOWER_ONLY);
    CHK(check_sc_mode(LP_FVC_SMALL_CAPS, LP_FSYN_NONE, false) == LP_SC_SYNTH_NONE);
    CHK(check_sc_mode(LP_FVC_ALL_SMALL_CAPS, LP_FSYN_AUTO, false) == LP_SC_SYNTH_ALL_CASE);
    CHK(check_sc_mode(LP_FVC_ALL_SMALL_CAPS, LP_FSYN_NONE, false) == LP_SC_SYNTH_NONE);
    CHK(check_sc_mode(LP_FVC_PETITE_CAPS, LP_FSYN_AUTO, false) == LP_SC_SYNTH_LOWER_ONLY);
    CHK(check_sc_mode(LP_FVC_ALL_PETITE_CAPS, LP_FSYN_AUTO, false) == LP_SC_SYNTH_ALL_CASE);
    CHK(check_sc_mode(LP_FVC_UNICASE, LP_FSYN_AUTO, false) == LP_SC_SYNTH_NONE);

    /* Small-caps run builder */
    const char *sample = "Hello World 123";
    char out[64];
    LpSmallCapsRun runs[16];
    size_t rcnt = 0;
    size_t out_len = lp_font_build_small_caps_runs(sample, strlen(sample), LP_SC_SYNTH_LOWER_ONLY,
                                                   out, sizeof(out), runs, 16, &rcnt);
    CHK(out_len == strlen(sample));
    CHK(strcmp(out, "HELLO WORLD 123") == 0);
    CHK(rcnt == 5);
    CHK(runs[0].byte_start == 0 && runs[0].byte_len == 1 && !runs[0].is_small_cap);
    CHK(runs[1].byte_start == 1 && runs[1].byte_len == 4 && runs[1].is_small_cap);
    CHK(runs[2].byte_start == 5 && runs[2].byte_len == 2 && !runs[2].is_small_cap);
    CHK(runs[3].byte_start == 7 && runs[3].byte_len == 4 && runs[3].is_small_cap);
    CHK(runs[4].byte_start == 11 && runs[4].byte_len == 4 && !runs[4].is_small_cap);

    size_t all_rcnt = 0;
    out_len = lp_font_build_small_caps_runs("AbC 9", 5, LP_SC_SYNTH_ALL_CASE,
                                            out, sizeof(out), runs, 16, &all_rcnt);
    CHK(out_len == 5);
    CHK(strcmp(out, "ABC 9") == 0);
    CHK(all_rcnt == 2);
    CHK(runs[0].byte_start == 0 && runs[0].byte_len == 3 && runs[0].is_small_cap);
    CHK(runs[1].byte_start == 3 && runs[1].byte_len == 2 && !runs[1].is_small_cap);

    /* Multi-byte UTF-8 Latin-1 Supplement (é U+00E9 -> É U+00C9) */
    const char *utf8_s = "Caf\xC3\xA9";
    size_t u_rcnt = 0;
    out_len = lp_font_build_small_caps_runs(utf8_s, strlen(utf8_s), LP_SC_SYNTH_LOWER_ONLY,
                                            out, sizeof(out), runs, 16, &u_rcnt);
    CHK(out_len == 5);
    CHK(strcmp(out, "CAF\xC3\x89") == 0);
    CHK(u_rcnt == 2);
    CHK(!runs[0].is_small_cap && runs[0].byte_len == 1);
    CHK(runs[1].is_small_cap && runs[1].byte_start == 1 && runs[1].byte_len == 4);
}

static void test_nearest_neighbor_sampling(void) {
    /* 2x2 BGRA premul image: TL=red, TR=green, BL=blue, BR=white */
    uint8_t img[2 * 2 * 4] = {
        0, 0, 255, 255,     0, 255, 0, 255,
        255, 0, 0, 255,     255, 255, 255, 255,
    };
    LpMaskExternalImage ext;
    memset(&ext, 0, sizeof(ext));
    ext.layer_index = 0;
    ext.pixels = img;
    ext.width = 2;
    ext.height = 2;
    ext.stride = 8;
    ext.format = LP_FILTER_FMT_BGRA8_PREMUL;

    LpCssBackground bg;
    memset(&bg, 0, sizeof(bg));
    bg.image_count = 1;
    bg.images[0].kind = LP_MASK_IMG_URL;
    bg.images[0].url = "test.png";
    bg.size_count = 1;
    bg.sizes[0].kind = LP_MASK_SIZE_EXPLICIT;
    bg.sizes[0].width.is_auto = false; bg.sizes[0].width.pct = 100.0f;
    bg.sizes[0].height.is_auto = false; bg.sizes[0].height.pct = 100.0f;
    bg.repeat_count = 1;
    bg.repeats[0].x = LP_MASK_REPEAT_NO_REPEAT;
    bg.repeats[0].y = LP_MASK_REPEAT_NO_REPEAT;

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_w = 16.0;
    mm.box_h = 16.0;
    mm.scale = 1.0;

    uint8_t out_pix[16 * 16 * 4];
    uint8_t out_lin[16 * 16 * 4];

    mm.image_pixelated = true;
    CHK(lp_background_render_buffer(&bg, 0, &mm, &ext, 1, out_pix, 16, 16, 16 * 4, LP_FILTER_FMT_BGRA8_PREMUL));

    mm.image_pixelated = false;
    CHK(lp_background_render_buffer(&bg, 0, &mm, &ext, 1, out_lin, 16, 16, 16 * 4, LP_FILTER_FMT_BGRA8_PREMUL));

    const uint8_t *p_pix = &out_pix[(7 * 16 + 7) * 4];
    const uint8_t *p_lin = &out_lin[(7 * 16 + 7) * 4];
    CHK(p_pix[0] == 0 && p_pix[1] == 0 && p_pix[2] == 255 && p_pix[3] == 255);
    CHK(p_lin[1] > 40 && p_lin[2] < 220);

    const uint8_t *p_pix_tr = &out_pix[(0 * 16 + 8) * 4];
    CHK(p_pix_tr[0] == 0 && p_pix_tr[1] == 255 && p_pix_tr[2] == 0 && p_pix_tr[3] == 255);
}

int main(int argc, char **argv) {
    assert(argc >= 3);
    size_t css_len = 0, tw_len = 0;
    uint8_t *css_buf = read_file_all(argv[1], &css_len);
    uint8_t *tw_buf = read_file_all(argv[2], &tw_len);

    LpCssStylesheet sheet;
    memset(&sheet, 0, sizeof(sheet));
    char perr[256] = {0};
    CHK(lpcss_parse(css_buf, css_len, &sheet, perr, sizeof(perr)));

    LpTextMeasurer *tm = make_mock_measurer();
    CHK(tm != NULL);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, "", "plain");
    lc_add(&m, LC_CONTAINER, 2, 1, "", "fvc-small");
    lc_add(&m, LC_CONTAINER, 3, 1, "", "fvc-all-small");
    lc_add(&m, LC_CONTAINER, 4, 1, "", "fvc-petite");
    lc_add(&m, LC_CONTAINER, 5, 1, "", "fvc-all-petite");
    lc_add(&m, LC_CONTAINER, 6, 1, "", "fvc-unicase");
    lc_add(&m, LC_CONTAINER, 7, 1, "", "fvc-titling");
    lc_add(&m, LC_CONTAINER, 8, 1, "", "fvc-invalid");
    lc_add(&m, LC_CONTAINER, 9, 1, "", "fvl-none");
    lc_add(&m, LC_CONTAINER, 10, 1, "", "fvl-combo");
    lc_add(&m, LC_CONTAINER, 11, 1, "", "fvl-invalid");
    lc_add(&m, LC_CONTAINER, 12, 1, "", "fea-combo");
    lc_add(&m, LC_CONTAINER, 13, 1, "", "fea-invalid");
    lc_add(&m, LC_CONTAINER, 14, 1, "", "fvp-sub");
    lc_add(&m, LC_CONTAINER, 15, 1, "", "fvp-super");
    lc_add(&m, LC_CONTAINER, 16, 1, "", "fvp-invalid");
    lc_add(&m, LC_CONTAINER, 17, 1, "", "fv-shorthand");
    lc_add(&m, LC_CONTAINER, 18, 1, "", "fv-none");
    lc_add(&m, LC_CONTAINER, 19, 1, "", "fv-reset-by-font");
    lc_add(&m, LC_CONTAINER, 20, 1, "", "fk-none");
    lc_add(&m, LC_CONTAINER, 21, 1, "", "fk-normal");
    lc_add(&m, LC_CONTAINER, 22, 1, "", "fk-invalid");
    lc_add(&m, LC_CONTAINER, 23, 1, "", "fos-none");
    lc_add(&m, LC_CONTAINER, 24, 1, "", "fos-invalid");
    lc_add(&m, LC_CONTAINER, 25, 1, "", "fs-none");
    lc_add(&m, LC_CONTAINER, 26, 1, "", "fs-weight-only");
    lc_add(&m, LC_CONTAINER, 27, 1, "", "fs-style-sc");
    lc_add(&m, LC_CONTAINER, 28, 1, "", "fs-longhands");
    lc_add(&m, LC_CONTAINER, 29, 1, "", "fs-invalid");
    lc_add(&m, LC_CONTAINER, 30, 1, "", "feat-precedence");
    lc_add(&m, LC_CONTAINER, 31, 1, "", "ir-pixelated");
    lc_add(&m, LC_CONTAINER, 32, 1, "", "ir-crisp");
    lc_add(&m, LC_CONTAINER, 33, 1, "", "ir-smooth");
    lc_add(&m, LC_CONTAINER, 34, 1, "", "ir-hq");
    lc_add(&m, LC_CONTAINER, 35, 1, "", "ir-invalid");
    lc_add(&m, LC_CONTAINER, 36, 1, "", "io-none");
    lc_add(&m, LC_CONTAINER, 37, 1, "", "io-from");
    lc_add(&m, LC_CONTAINER, 38, 1, "", "io-invalid");
    /* Inheritance subtree */
    lc_add(&m, LC_CONTAINER, 40, 1, "", "inh-parent");
    lc_add(&m, LC_CONTAINER, 41, 40, "", "inh-child");
    lc_add(&m, LC_CONTAINER, 42, 40, "", "inh-reset");
    /* image-set() */
    lc_add(&m, LC_CONTAINER, 50, 1, "", "is-dpr");
    lc_add(&m, LC_CONTAINER, 51, 1, "", "is-type");
    lc_add(&m, LC_CONTAINER, 52, 1, "", "is-grad");
    lc_add(&m, LC_CONTAINER, 53, 1, "", "is-webkit");
    lc_add(&m, LC_CONTAINER, 54, 1, "", "is-dpi");
    lc_add(&m, LC_CONTAINER, 55, 1, "", "is-bg-shorthand");
    lc_add(&m, LC_CONTAINER, 56, 1, "", "is-border-image");
    lc_add(&m, LC_CONTAINER, 57, 1, "", "is-mask");
    lc_add(&m, LC_CONTAINER, 58, 1, "", "is-list");
    lc_add(&m, LC_CONTAINER, 59, 1, "", "is-invalid-fallback");
    lc_add(&m, LC_CONTAINER, 64, 1, "", "is-all-unsupported");
    /* @supports + var() */
    lc_add(&m, LC_CONTAINER, 60, 1, "", "sup-ok");
    lc_add(&m, LC_CONTAINER, 61, 1, "", "sup-bad");
    lc_add(&m, LC_CONTAINER, 62, 1, "", "var-ok");
    lc_add(&m, LC_CONTAINER, 63, 1, "", "var-iacvt");

    /* Build at DPR = 2.0 */
    LpViewport vp2 = lp_viewport_make(640.0f, 480.0f, 2.0f, 1.0f, false);
    LpStyledDocument doc2;
    lp_styled_doc_init(&doc2);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    CHK(lp_styled_doc_build_checked(&doc2, &m, &sheet, tm, vp2, &inter,
                                    NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY);

    /* 1. Initial defaults */
    const LpComputedStyle *cs = style_of(&doc2, 1);
    CHK(cs != NULL);
    CHK(cs->font_variant_caps == LP_FVC_NORMAL);
    CHK(cs->font_variant_ligatures == 0);
    CHK(cs->font_variant_east_asian == 0);
    CHK(cs->font_variant_position == LP_FVP_NORMAL);
    CHK(cs->font_kerning == LP_FKERN_AUTO);
    CHK(cs->font_optical_sizing == LP_FOS_AUTO);
    CHK(cs->font_synthesis_weight == LP_FSYN_AUTO);
    CHK(cs->font_synthesis_style == LP_FSYN_AUTO);
    CHK(cs->font_synthesis_small_caps == LP_FSYN_AUTO);
    CHK(cs->image_rendering == LP_IR_AUTO);
    CHK(cs->image_orientation == LP_IO_FROM_IMAGE);

    /* 2. font-variant-caps */
    CHK(style_of(&doc2, 2)->font_variant_caps == LP_FVC_SMALL_CAPS);
    CHK(style_of(&doc2, 3)->font_variant_caps == LP_FVC_ALL_SMALL_CAPS);
    CHK(style_of(&doc2, 4)->font_variant_caps == LP_FVC_PETITE_CAPS);
    CHK(style_of(&doc2, 5)->font_variant_caps == LP_FVC_ALL_PETITE_CAPS);
    CHK(style_of(&doc2, 6)->font_variant_caps == LP_FVC_UNICASE);
    CHK(style_of(&doc2, 7)->font_variant_caps == LP_FVC_TITLING_CAPS);
    CHK(style_of(&doc2, 8)->font_variant_caps == LP_FVC_SMALL_CAPS);

    /* 3. font-variant-ligatures */
    CHK(style_of(&doc2, 9)->font_variant_ligatures == LP_FVL_NONE);
    CHK(style_of(&doc2, 10)->font_variant_ligatures == (LP_FVL_NO_COMMON | LP_FVL_DISCRETIONARY | LP_FVL_HISTORICAL | LP_FVL_NO_CONTEXTUAL));
    CHK(style_of(&doc2, 11)->font_variant_ligatures == LP_FVL_DISCRETIONARY);

    /* 4. font-variant-east-asian */
    CHK(style_of(&doc2, 12)->font_variant_east_asian == (LP_FVEA_JIS90 | LP_FVEA_FULL_WIDTH | LP_FVEA_RUBY));
    CHK(style_of(&doc2, 13)->font_variant_east_asian == LP_FVEA_SIMPLIFIED);

    /* 5. font-variant-position */
    CHK(style_of(&doc2, 14)->font_variant_position == LP_FVP_SUB);
    CHK(style_of(&doc2, 15)->font_variant_position == LP_FVP_SUPER);
    CHK(style_of(&doc2, 16)->font_variant_position == LP_FVP_SUPER);

    /* 6. font-variant shorthand & resets */
    cs = style_of(&doc2, 17);
    CHK(cs->font_variant_caps == LP_FVC_SMALL_CAPS);
    CHK(cs->font_variant_numeric == (LP_FVN_TABULAR_NUMS | LP_FVN_SLASHED_ZERO));
    CHK(cs->font_variant_ligatures == LP_FVL_NO_COMMON);
    CHK(cs->font_variant_east_asian == LP_FVEA_FULL_WIDTH);
    CHK(cs->font_variant_position == LP_FVP_SUB);

    cs = style_of(&doc2, 18);
    CHK(cs->font_variant_ligatures == LP_FVL_NONE);
    CHK(cs->font_variant_caps == LP_FVC_NORMAL);
    CHK(cs->font_variant_numeric == 0);
    CHK(cs->font_variant_east_asian == 0);
    CHK(cs->font_variant_position == LP_FVP_NORMAL);

    cs = style_of(&doc2, 19);
    CHK(cs->font_variant_caps == LP_FVC_NORMAL);
    CHK(cs->font_variant_ligatures == 0);
    CHK(cs->font_variant_numeric == 0);
    CHK(cs->font_variant_east_asian == 0);
    CHK(cs->font_variant_position == LP_FVP_NORMAL);

    /* 7. font-kerning & font-optical-sizing */
    CHK(style_of(&doc2, 20)->font_kerning == LP_FKERN_NONE);
    CHK(style_of(&doc2, 21)->font_kerning == LP_FKERN_NORMAL);
    CHK(style_of(&doc2, 22)->font_kerning == LP_FKERN_NONE);
    CHK(style_of(&doc2, 23)->font_optical_sizing == LP_FOS_NONE);
    CHK(style_of(&doc2, 24)->font_optical_sizing == LP_FOS_NONE);

    /* 8. font-synthesis */
    cs = style_of(&doc2, 25);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE && cs->font_synthesis_style == LP_FSYN_NONE && cs->font_synthesis_small_caps == LP_FSYN_NONE);
    cs = style_of(&doc2, 26);
    CHK(cs->font_synthesis_weight == LP_FSYN_AUTO && cs->font_synthesis_style == LP_FSYN_NONE && cs->font_synthesis_small_caps == LP_FSYN_NONE);
    cs = style_of(&doc2, 27);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE && cs->font_synthesis_style == LP_FSYN_AUTO && cs->font_synthesis_small_caps == LP_FSYN_AUTO);
    cs = style_of(&doc2, 28);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE && cs->font_synthesis_style == LP_FSYN_AUTO && cs->font_synthesis_small_caps == LP_FSYN_NONE);
    cs = style_of(&doc2, 29);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE && cs->font_synthesis_style == LP_FSYN_NONE && cs->font_synthesis_small_caps == LP_FSYN_NONE);

    /* 9. Feature precedence */
    cs = style_of(&doc2, 30);
    LpFontFeature feats[32];
    size_t fn = lp_font_resolve_all_features(cs, NULL, 0, feats, 32);
    CHK(has_feat(feats, fn, "smcp", 0));
    CHK(has_feat(feats, fn, "kern", 1));
    CHK(has_feat(feats, fn, "tnum", 1));
    CHK(has_feat(feats, fn, "dlig", 1));
    char fcsv[256];
    size_t flen = lp_font_format_all_features(cs, NULL, 0, fcsv, sizeof(fcsv));
    CHK(flen > 0 && strstr(fcsv, "\"smcp\" 0") != NULL && strstr(fcsv, "\"kern\" 1") != NULL);

    /* 10. image-rendering & image-orientation */
    CHK(style_of(&doc2, 31)->image_rendering == LP_IR_PIXELATED);
    CHK(style_of(&doc2, 32)->image_rendering == LP_IR_CRISP_EDGES);
    CHK(style_of(&doc2, 33)->image_rendering == LP_IR_AUTO);
    CHK(style_of(&doc2, 34)->image_rendering == LP_IR_AUTO);
    CHK(style_of(&doc2, 35)->image_rendering == LP_IR_PIXELATED);
    CHK(style_of(&doc2, 36)->image_orientation == LP_IO_NONE);
    CHK(style_of(&doc2, 37)->image_orientation == LP_IO_FROM_IMAGE);
    CHK(style_of(&doc2, 38)->image_orientation == LP_IO_NONE);

    /* 11. Inheritance & initial reset */
    cs = style_of(&doc2, 41);
    CHK(cs->font_variant_caps == LP_FVC_SMALL_CAPS);
    CHK(cs->font_variant_ligatures == LP_FVL_NO_COMMON);
    CHK(cs->font_variant_east_asian == LP_FVEA_FULL_WIDTH);
    CHK(cs->font_variant_position == LP_FVP_SUPER);
    CHK(cs->font_kerning == LP_FKERN_NONE);
    CHK(cs->font_optical_sizing == LP_FOS_NONE);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE);
    CHK(cs->font_synthesis_style == LP_FSYN_NONE);
    CHK(cs->font_synthesis_small_caps == LP_FSYN_NONE);
    CHK(cs->image_rendering == LP_IR_PIXELATED);
    CHK(cs->image_orientation == LP_IO_NONE);

    cs = style_of(&doc2, 42);
    CHK(cs->font_variant_caps == LP_FVC_NORMAL);
    CHK(cs->font_variant_ligatures == 0);
    CHK(cs->font_variant_east_asian == 0);
    CHK(cs->font_variant_position == LP_FVP_NORMAL);
    CHK(cs->font_kerning == LP_FKERN_AUTO);
    CHK(cs->font_optical_sizing == LP_FOS_AUTO);
    CHK(cs->font_synthesis_weight == LP_FSYN_AUTO);
    CHK(cs->font_synthesis_style == LP_FSYN_AUTO);
    CHK(cs->font_synthesis_small_caps == LP_FSYN_AUTO);
    CHK(cs->image_rendering == LP_IR_AUTO);
    CHK(cs->image_orientation == LP_IO_FROM_IMAGE);

    /* 12. image-set() at DPR 2.0 */
    cs = style_of(&doc2, 50);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "img-2x.png") == 0);
    cs = style_of(&doc2, 51);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "good.png") == 0);
    cs = style_of(&doc2, 52);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_GRADIENT);
    cs = style_of(&doc2, 53);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "wk-2x.png") == 0);
    cs = style_of(&doc2, 54);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "hi-dpi.png") == 0);
    cs = style_of(&doc2, 55);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "sh-2x.png") == 0);
    cs = style_of(&doc2, 56);
    CHK(cs->border_image.source.kind == LP_MASK_IMG_URL && cs->border_image.source.url && strcmp(cs->border_image.source.url, "bi-2x.png") == 0);
    cs = style_of(&doc2, 57);
    CHK(cs->mask.active && cs->mask.image_count == 1 && cs->mask.images[0].kind == LP_MASK_IMG_URL && cs->mask.images[0].url && strcmp(cs->mask.images[0].url, "mk-2x.png") == 0);
    cs = style_of(&doc2, 58);
    CHK(cs->list_style_image_url != NULL && strcmp(cs->list_style_image_url, "li-2x.png") == 0);
    cs = style_of(&doc2, 59);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "safe.png") == 0);
    cs = style_of(&doc2, 64);
    CHK(cs->bg.image_count == 0);

    /* 13. @supports + var() + IACVT */
    CHK(fabsf(style_of(&doc2, 60)->opacity - 0.5f) < 0.01f);
    CHK(fabsf(style_of(&doc2, 61)->opacity - 1.0f) < 0.01f);
    cs = style_of(&doc2, 62);
    CHK(cs->font_variant_caps == LP_FVC_ALL_SMALL_CAPS && cs->image_rendering == LP_IR_PIXELATED);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE && cs->font_synthesis_style == LP_FSYN_NONE && cs->font_synthesis_small_caps == LP_FSYN_NONE);
    CHK(style_of(&doc2, 63)->font_synthesis_weight == LP_FSYN_AUTO);

    /* 14. image-set() at DPR 1.0 selects 1x candidates */
    LpViewport vp1 = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
    LpStyledDocument doc1;
    lp_styled_doc_init(&doc1);
    CHK(lp_styled_doc_build_checked(&doc1, &m, &sheet, tm, vp1, &inter,
                                    NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY);
    cs = style_of(&doc1, 50);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "img-1x.png") == 0);
    cs = style_of(&doc1, 54);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "lo-dpi.png") == 0);

    lp_styled_doc_free(&doc2);
    lp_styled_doc_free(&doc1);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    free(css_buf);

    /* 15. Shared GSUB, small-caps run builder, and nearest-neighbor rasterizer */
    test_gsub_and_small_caps_helpers();
    test_nearest_neighbor_sampling();

    /* 16. Live minified Tailwind CSS v4.3.5 stylesheet check */
    LpCssStylesheet tw;
    memset(&tw, 0, sizeof(tw));
    CHK(lpcss_parse(tw_buf, tw_len, &tw, perr, sizeof(perr)));
    LpViewMirror twm;
    lp_mirror_init(&twm);
    lc_add(&twm, LC_CONTAINER, 1, -1, "",
           "[font-variant-caps:small-caps] [font-variant-ligatures:no-common-ligatures] "
           "[font-kerning:none] [font-optical-sizing:none] [font-synthesis:none] "
           "[image-rendering:pixelated] [image-orientation:none] "
           "[background-image:image-set(url('a.png')_1x,url('b.png')_2x)]");
    LpStyledDocument twdoc;
    lp_styled_doc_init(&twdoc);
    CHK(lp_styled_doc_build_checked(&twdoc, &twm, &tw, tm, vp2, &inter,
                                    NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY);
    cs = style_of(&twdoc, 1);
    CHK(cs != NULL);
    CHK(cs->font_variant_caps == LP_FVC_SMALL_CAPS);
    CHK(cs->font_variant_ligatures == LP_FVL_NO_COMMON);
    CHK(cs->font_kerning == LP_FKERN_NONE);
    CHK(cs->font_optical_sizing == LP_FOS_NONE);
    CHK(cs->font_synthesis_weight == LP_FSYN_NONE);
    CHK(cs->font_synthesis_style == LP_FSYN_NONE);
    CHK(cs->font_synthesis_small_caps == LP_FSYN_NONE);
    CHK(cs->image_rendering == LP_IR_PIXELATED);
    CHK(cs->image_orientation == LP_IO_NONE);
    CHK(cs->bg.image_count == 1 && cs->bg.images[0].kind == LP_MASK_IMG_URL && cs->bg.images[0].url && strcmp(cs->bg.images[0].url, "b.png") == 0);
    lp_styled_doc_free(&twdoc);
    lp_mirror_free(&twm);
    lpcss_stylesheet_free(&tw);
    free(tw_buf);
    lp_measurer_destroy_callbacks(tm);

    printf("css_m8z_fonts4_images4_test: PASS (%d assertions)\n", g_checks);
    return 0;
}
