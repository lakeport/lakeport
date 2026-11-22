/*
 * Lakeport CSS M9f — Multi-Locale hyphens: auto, :lang(), hyphenate-character,
 * hyphenate-limit-chars, content-visibility, contain-intrinsic-*, font-size-adjust,
 * unicode-bidi, text-combine-upright, page-break-* aliases, & Tailwind v4.3.5 parity test.
 */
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

#include "lp_hyphen_native.h"
#include "lpcss_native.h"
#include "layout_native.h"
#include "native_style_engine.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#ifndef LP_NO_PANGO
#include "text_pango_native.h"
#endif
#include "layout_canonical_fixture.h"

static bool feq(float a, float b, float eps) {
    return isfinite(a) && isfinite(b) && fabsf(a - b) <= eps;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    if (n != (size_t)sz) { free(buf); return NULL; }
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static bool has_soft_hyphen(const char *s) {
    for (size_t i = 0; s[i] && s[i + 1]; i++) {
        if ((unsigned char)s[i] == 0xC2u && (unsigned char)s[i + 1] == 0xADu) return true;
    }
    return false;
}

static size_t count_soft_hyphens(const char *s) {
    size_t c = 0;
    for (size_t i = 0; s[i] && s[i + 1]; i++) {
        if ((unsigned char)s[i] == 0xC2u && (unsigned char)s[i + 1] == 0xADu) {
            c++;
            i++;
        }
    }
    return c;
}

static LpViewport make_vp(float w, float h) {
    LpViewport vp;
    memset(&vp, 0, sizeof(vp));
    vp.width_px = w;
    vp.height_px = h;
    vp.density = 1.0f;
    vp.font_scale = 1.0f;
    vp.media_environment_set = true;
    vp.media_environment = LP_MEDIA_DESKTOP_DEFAULT;
    return vp;
}

static void diag_counter(const LpCssDiagnostic *d, void *ctx) {
    int *cnt = (int *)ctx;
    if (cnt) (*cnt)++;
    if (d) {
        fprintf(stderr, "CSS DIAG [%s] %s: %s = %s\n",
                d->target ? d->target : "?",
                lpcss_diagnostic_code_name(d->code),
                d->property ? d->property : "?",
                d->value ? d->value : "?");
    }
}

static LpNativeStylesheet *load_sheet(const char *path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(path, &len);
    assert(bytes && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err = {0};
    LpNativeStatus st = lp_native_stylesheet_parse(bytes, len, &sheet, &err);
    free(bytes);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "Failed to parse %s: %s\n", path, err.message);
        assert(st == LP_NATIVE_READY);
    }
    return sheet;
}

static void add_node(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent,
                     const char *value, const char *classes, const char *const *kv) {
    lc_install(m, id, lc_content(kind, value), classes, value, kv, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = (uint32_t)parent,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

/* ============================================================================
 * 1. Pure-C11 Multi-Locale Liang Hyphenation, RFC 4647 :lang(), Bidi & FSA
 * ============================================================================ */
static void test_pure_hyphen_lang_bidi_fsa(void) {
    /* RFC 4647 Extended Filtering */
    assert(lp_lang_matches_range("en-US", "en"));
    assert(lp_lang_matches_range("en-US", "EN-us"));
    assert(lp_lang_matches_range("en-Latn-US", "en-US"));
    assert(lp_lang_matches_range("de-CH", "*-CH"));
    assert(lp_lang_matches_range("fr-CH", "*-ch"));
    assert(lp_lang_matches_range("zh-Hant-TW", "zh-TW"));
    assert(lp_lang_matches_range("zh-Hant-TW", "zh-Hant"));
    assert(lp_lang_matches_range("de-DE", "*"));
    assert(!lp_lang_matches_range("en-US", "de"));
    assert(!lp_lang_matches_range("en", "en-US"));
    assert(!lp_lang_matches_range("", "en"));
    assert(!lp_lang_matches_range("", "*"));
    assert(!lp_lang_matches_range("en", ""));

    /* Canonical locale mapping */
    assert(strcmp(lp_hyphen_locale_canonical("en-US"), "en") == 0);
    assert(strcmp(lp_hyphen_locale_canonical("de-AT"), "de") == 0);
    assert(strcmp(lp_hyphen_locale_canonical("nb-NO"), "nb") == 0);
    assert(strcmp(lp_hyphen_locale_canonical("no"), "nb") == 0);
    assert(strcmp(lp_hyphen_locale_canonical("nn-NO"), "nb") == 0);
    assert(lp_hyphen_locale_canonical("") == NULL);
    assert(lp_hyphen_locale_canonical(NULL) == NULL);
    assert(lp_hyphen_locale_canonical("ja") == NULL);

    /* All 12 locales produce real hyphenation points */
    struct { const char *lang; const char *word; } samples[] = {
        { "en-US", "internationalization" },
        { "en",    "associate" }, /* Kuiken exception dictionary */
        { "de-DE", "Donaudampfschifffahrt" },
        { "de-AT", "\xC3\x9C" "berraschung" }, /* Überraschung */
        { "fr-FR", "d\xC3\xA9" "veloppement" }, /* développement */
        { "es-ES", "configuraci\xC3\xB3" "n" }, /* configuración */
        { "it-IT", "programmazione" },
        { "pt-BR", "comunica\xC3\xA7\xC3\xA3" "o" }, /* comunicação */
        { "nl-NL", "verantwoordelijkheid" },
        { "sv-SE", "sammanfattning" },
        { "da-DK", "forst\xC3\xA5" "else" }, /* forståelse */
        { "nb-NO", "tilgjengelighet" },
        { "no",    "tilgjengelighet" },
        { "pl-PL", "programowanie" },
        { "fi-FI", "tietokoneohjelma" },
    };
    char out[256];
    for (size_t i = 0; i < sizeof(samples) / sizeof(samples[0]); i++) {
        size_t len = strlen(samples[i].word);
        size_t n = lp_text_prepare_hyphens_ex(samples[i].word, len, 2, samples[i].lang, 0, 0, 0, out, sizeof(out));
        assert(n > len);
        assert(has_soft_hyphen(out));
    }

    /* Absent/empty lang MUST NOT auto-hyphenate (CSS Text 3 §5.4 + Chrome 159),
     * while preserving author U+00AD soft hyphens */
    {
        const char *w = "internationalization";
        size_t n = lp_text_prepare_hyphens_ex(w, strlen(w), 2, "", 0, 0, 0, out, sizeof(out));
        assert(n == strlen(w));
        assert(!has_soft_hyphen(out));
        n = lp_text_prepare_hyphens_ex(w, strlen(w), 2, NULL, 0, 0, 0, out, sizeof(out));
        assert(n == strlen(w));
        assert(!has_soft_hyphen(out));

        const char *manual = "super\xC2\xAD" "califragilistic";
        n = lp_text_prepare_hyphens_ex(manual, strlen(manual), 2, "", 0, 0, 0, out, sizeof(out));
        assert(count_soft_hyphens(out) == 1);

        /* hyphens: none strips author U+00AD too */
        n = lp_text_prepare_hyphens_ex(manual, strlen(manual), 0, "en", 0, 0, 0, out, sizeof(out));
        assert(count_soft_hyphens(out) == 0);
        assert(strcmp(out, "supercalifragilistic") == 0);
    }

    /* hyphenate-limit-chars enforcement */
    {
        const char *w = "typography"; /* 10 chars */
        lp_text_prepare_hyphens_ex(w, strlen(w), 2, "en", 5, 2, 2, out, sizeof(out));
        assert(count_soft_hyphens(out) >= 1);

        /* min_word = 12 suppresses hyphenation on 10-char word */
        lp_text_prepare_hyphens_ex(w, strlen(w), 2, "en", 12, 2, 2, out, sizeof(out));
        assert(count_soft_hyphens(out) == 0);

        /* min_before=6, min_after=6 suppresses all breaks on 10-char word */
        lp_text_prepare_hyphens_ex(w, strlen(w), 2, "en", 5, 6, 6, out, sizeof(out));
        assert(count_soft_hyphens(out) == 0);
    }

    /* unicode-bidi UAX #9 wrappers */
    {
        const char *s = "Lakeport";
        size_t n = lp_text_prepare_bidi(s, strlen(s), false, LP_UBIDI_MODE_NORMAL, out, sizeof(out));
        assert(n == strlen(s) && strcmp(out, s) == 0);

        /* bidi-override RTL -> U+202E ... U+202C */
        n = lp_text_prepare_bidi(s, strlen(s), true, LP_UBIDI_MODE_BIDI_OVERRIDE, out, sizeof(out));
        assert(n == strlen(s) + 6);
        assert((unsigned char)out[0] == 0xE2 && (unsigned char)out[1] == 0x80 && (unsigned char)out[2] == 0xAE);
        assert((unsigned char)out[n - 3] == 0xE2 && (unsigned char)out[n - 2] == 0x80 && (unsigned char)out[n - 1] == 0xAC);

        /* isolate-override RTL -> U+2068 U+202E ... U+202C U+2069 */
        n = lp_text_prepare_bidi(s, strlen(s), true, LP_UBIDI_MODE_ISOLATE_OVERRIDE, out, sizeof(out));
        assert(n == strlen(s) + 12);
        assert((unsigned char)out[0] == 0xE2 && (unsigned char)out[1] == 0x81 && (unsigned char)out[2] == 0xA8);
        assert((unsigned char)out[n - 3] == 0xE2 && (unsigned char)out[n - 2] == 0x81 && (unsigned char)out[n - 1] == 0xA9);
    }

    /* font-size-adjust scale */
    assert(feq(lp_font_size_adjust_scale(0.60f, 0.50f), 1.20f, 1e-4f));
    assert(feq(lp_font_size_adjust_scale(0.50f, 0.50f), 1.00f, 1e-4f));
    assert(feq(lp_font_size_adjust_scale(0.0f, 0.50f), 1.00f, 1e-4f));
    assert(feq(lp_font_size_adjust_scale(0.50f, 0.0f), 1.00f, 1e-4f));
    printf("[OK] pure multi-locale Liang (12 locales), :lang() RFC 4647, bidi, font-size-adjust\n");
}

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.8f;
    out->descent_css_px = fs * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    size_t len = req ? req->text.length : 0;
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = (float)len * fs * 0.6f;
    out->logical_height_css_px = fs;
    out->last_line_width_css_px = out->logical_width_css_px;
    out->lines = 1;
    return LP_NATIVE_READY;
}

/* ============================================================================
 * 2. Full Native Frame Cascade + Layout Tests (with real Pango measurer)
 * ============================================================================ */
static void test_cascade_layout_and_pango(const char *lpcss_path, bool run_pango_measure) {
    LpNativeStylesheet *sheet = load_sheet(lpcss_path);

#ifndef LP_NO_PANGO
    LpTextMeasurer *tm = NULL;
#endif
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
#ifndef LP_NO_PANGO
    if (run_pango_measure) {
        assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY && tm != NULL);
        cb = lp_measurer_pango_callbacks(tm);
    } else
#else
    run_pango_measure = false;
#endif
    {
        cb.font_metrics = mock_font_metrics;
        cb.measure_text = mock_measure_text;
    }

    LpNativeEngine *eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    LpViewMirror m;
    lp_mirror_init(&m);

    /* Root container with lang="de-CH" */
    const char *kv_dech[] = { "lang", "de-CH", NULL };
    const char *kv_empty[] = { "lang", "", NULL };
    add_node(&m, LC_CONTAINER, 1, -1, "", "stage", kv_dech);

    /* Node 2: inherits lang="de-CH", sets all M9f props + content-visibility: hidden + contain-intrinsic-size */
    add_node(&m, LC_CONTAINER, 2, 1, "", "m9f-props", NULL);
    /* Node 3: child of content-visibility: hidden box — MUST be skipped from layout! */
    add_node(&m, LC_TEXT, 3, 2, "Hidden Child Text", "", NULL);

    /* Node 4: explicit lang="" resets inherited language */
    add_node(&m, LC_CONTAINER, 4, 1, "", "lang-reset", kv_empty);

    /* Node 5: contain: size + logical contain-intrinsic-inline-size/block-size under vertical-rl */
    add_node(&m, LC_CONTAINER, 5, 1, "", "vert-cis", NULL);

    /* Node 6: @supports verification */
    add_node(&m, LC_CONTAINER, 6, 1, "", "sup-check", NULL);

    /* Node 7: parent with inherited M9f props (visible) + child 8 to test inheritance */
    add_node(&m, LC_CONTAINER, 7, 1, "", "inherit-parent", NULL);
    add_node(&m, LC_CONTAINER, 8, 7, "", "inherit-child", NULL);

    /* Node 9: vertical-rl container with text-combine-upright: all child (node 10) */
    add_node(&m, LC_CONTAINER, 9, 1, "", "vert-tcu", NULL);
    add_node(&m, LC_TEXT, 10, 9, "2026", "tcu-box", NULL);

    /* Nodes 11, 12, 13: live Pango hyphenation wrapping comparison (de auto, de none, empty-lang auto) */
    add_node(&m, LC_CONTAINER, 11, 1, "", "narrow-auto", NULL);
    add_node(&m, LC_TEXT, 111, 11, "Donaudampfschifffahrt", "", NULL);

    add_node(&m, LC_CONTAINER, 12, 1, "", "narrow-none", NULL);
    add_node(&m, LC_TEXT, 112, 12, "Donaudampfschifffahrt", "", NULL);

    add_node(&m, LC_CONTAINER, 13, 1, "", "narrow-auto", kv_empty);
    add_node(&m, LC_TEXT, 113, 13, "Donaudampfschifffahrt", "", NULL);

    /* Nodes 14, 15: font-size-adjust comparison */
    add_node(&m, LC_TEXT, 14, 1, "Hello Lakeport", "fsa-base", NULL);
    add_node(&m, LC_TEXT, 15, 1, "Hello Lakeport", "fsa-big", NULL);

    /* Node 16: custom hyphenate-character */
    add_node(&m, LC_CONTAINER, 16, 1, "", "narrow-custom-hc", NULL);
    add_node(&m, LC_TEXT, 116, 16, "Donaudampfschifffahrt", "", NULL);

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = sheet;
    req.viewport = make_vp(1280.0f, 960.0f);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep = {0};
    assert(lp_native_frame_build(eng, &req, &frame, &rep, &err) == LP_NATIVE_READY);

    /* Check node 1 (:lang(de) + :lang("*-CH")) */
    const LpLayoutNode *n1 = lp_native_frame_find(frame, 1);
    assert(n1 != NULL);
    assert(strcmp(n1->style.lang, "de-CH") == 0);
    assert(n1->style.color == 0xFF1D4ED8u); /* :lang("*-CH") overrides :lang(de) */
    assert(feq(n1->style.border_left, 4.0f, 0.01f)); /* from :lang(de) */

    /* Check node 2 (all M9f props + content-visibility: hidden + contain-intrinsic-size) */
    const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
    assert(n2 != NULL);
    assert(strcmp(n2->style.lang, "de-CH") == 0);
    assert(n2->style.hyphens == LP_HYPHENS_AUTO);
    assert(n2->style.hyphenate_character_custom == true);
    assert(strcmp(n2->style.hyphenate_character, "~") == 0);
    assert(n2->style.hyphenate_limit_word == 8);
    assert(n2->style.hyphenate_limit_before == 3);
    assert(n2->style.hyphenate_limit_after == 4);
    assert(n2->style.content_visibility == LP_CONTENT_VIS_HIDDEN);
    assert(lp_style_skips_contents(&n2->style));
    assert((lp_style_effective_contain(&n2->style) & LP_CONTAIN_STRICT) == LP_CONTAIN_STRICT);
    assert(n2->style.contain_intrinsic_width.kind == LP_LEN_VALUE && feq(n2->style.contain_intrinsic_width.px, 240.0f, 0.01f));
    assert(n2->style.contain_intrinsic_height.kind == LP_LEN_VALUE && feq(n2->style.contain_intrinsic_height.px, 90.0f, 0.01f));
    assert(n2->style.contain_intrinsic_width_auto == true);
    assert(n2->style.contain_intrinsic_height_auto == false);
    assert(n2->style.font_size_adjust_kind == LP_FSA_NUMBER);
    assert(n2->style.font_size_adjust_metric == LP_FSA_METRIC_CAP_HEIGHT);
    assert(feq(n2->style.font_size_adjust_value, 0.72f, 1e-4f));
    assert(n2->style.unicode_bidi == LP_UBIDI_BIDI_OVERRIDE);
    assert(n2->style.text_combine_upright == LP_TCU_ALL);
    assert(n2->style.break_before == LP_BREAK_PAGE);
    assert(n2->style.break_after == LP_BREAK_AVOID);
    assert(n2->style.break_inside == LP_BREAK_INSIDE_AVOID);
    /* Layout: content-visibility: hidden skips child 3 and uses contain-intrinsic-size 240x90 (content-box + 4px :lang(de) border-left) */
    assert(n2->host_child_count == 0);
    assert(lp_native_frame_find(frame, 3) == NULL);
    assert(feq(n2->width, 244.0f, 0.5f));
    assert(feq(n2->height, 90.0f, 0.5f));

    /* Check node 4 (explicit lang="" resets inherited lang & does NOT match :lang(de)) */
    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    assert(n4 != NULL);
    assert(n4->style.lang[0] == '\0');
    assert(feq(n4->style.border_left, 0.0f, 0.01f));

    /* Check node 5 (contain: size + logical contain-intrinsic-inline/block-size under vertical-rl + 4px :lang(de) border-left) */
    const LpLayoutNode *n5 = lp_native_frame_find(frame, 5);
    assert(n5 != NULL);
    assert(n5->style.writing_mode == LP_WM_VERTICAL_RL);
    assert(feq(n5->style.contain_intrinsic_height.px, 140.0f, 0.01f));
    assert(feq(n5->style.contain_intrinsic_width.px, 75.0f, 0.01f));
    assert(feq(n5->width, 79.0f, 0.5f));
    assert(feq(n5->height, 140.0f, 0.5f));

    /* Check node 6 (@supports for all M9f properties + selector(:lang(de))) */
    const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
    assert(n6 != NULL);
    assert(n6->style.background_color == 0xFF16A34Au);

    /* Check node 8 (inheritance: inherited M9f props inherit, non-inherited do not) */
    const LpLayoutNode *n8 = lp_native_frame_find(frame, 8);
    assert(n8 != NULL);
    assert(n8->style.hyphenate_character_custom && strcmp(n8->style.hyphenate_character, "~") == 0);
    assert(n8->style.hyphenate_limit_word == 8 && n8->style.hyphenate_limit_before == 3 && n8->style.hyphenate_limit_after == 4);
    assert(n8->style.font_size_adjust_kind == LP_FSA_NUMBER && feq(n8->style.font_size_adjust_value, 0.72f, 1e-4f));
    assert(n8->style.text_combine_upright == LP_TCU_ALL);
    assert(n8->style.content_visibility == LP_CONTENT_VIS_VISIBLE);
    assert(n8->style.unicode_bidi == LP_UBIDI_NORMAL);
    assert(n8->style.contain_intrinsic_width.kind == LP_LEN_NONE);

    /* Check node 10 (text-combine-upright: all inside vertical-rl -> ~1em cell height) */
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    assert(n10 != NULL);
    assert(n10->style.text_combine_upright == LP_TCU_ALL);
    assert(n10->height <= n10->style.font_size * 1.6f); /* 1em vertical cell, NOT 4 stacked glyphs */

    if (run_pango_measure) {
        const LpLayoutNode *t_auto = lp_native_frame_find(frame, 111);
        const LpLayoutNode *t_none = lp_native_frame_find(frame, 112);
        const LpLayoutNode *t_nolang = lp_native_frame_find(frame, 113);
        const LpLayoutNode *t_hc = lp_native_frame_find(frame, 116);
        assert(t_auto && t_none && t_nolang && t_hc);
        /* Multi-locale hyphens: auto wraps taller (multiple lines) than none & empty-lang */
        assert(t_auto->height > t_none->height * 1.4f);
        assert(feq(t_nolang->height, t_none->height, 1.0f));
        assert(t_hc->height > t_none->height * 1.4f);

        /* font-size-adjust scales measured text width proportionally */
        const LpLayoutNode *t_base = lp_native_frame_find(frame, 14);
        const LpLayoutNode *t_big = lp_native_frame_find(frame, 15);
        assert(t_base && t_big);
        assert(t_big->width > t_base->width * 1.25f);
        printf("[OK] Real Pango layout: multi-locale hyphens wrapping, empty-lang guard, custom hyphenate-character, font-size-adjust\n");
    }

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_engine_release(eng);
    lp_native_stylesheet_release(sheet);
#ifndef LP_NO_PANGO
    if (tm) {
        lp_measurer_destroy(tm);
        lp_pango_global_shutdown();
    }
#endif
    printf("[OK] .lpcss :lang() + all M9f properties + content-visibility + contain-intrinsic + tcu + @supports + inheritance\n");
}

/* ============================================================================
 * 3. Live Minified Tailwind CSS v4.3.5 Verification (0 diagnostics)
 * ============================================================================ */
static void test_tailwind_v4(const char *tw_lpcss_path) {
    LpNativeStylesheet *sheet = load_sheet(tw_lpcss_path);
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    LpNativeEngine *eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &eng, &err) == LP_NATIVE_READY);

    LpViewMirror m;
    lp_mirror_init(&m);
    const char *kv_de[] = { "lang", "de", NULL };
    add_node(&m, LC_CONTAINER, 1, -1, "",
             "hyphens-auto p-4 rounded-lg bg-blue-600 text-white font-semibold", kv_de);

    int diag_count = 0;
    LpCssDiagnosticOptions dopt;
    memset(&dopt, 0, sizeof(dopt));
    dopt.sink = diag_counter;
    dopt.context = &diag_count;
    dopt.target = "m9f-tw4";

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = sheet;
    req.viewport = make_vp(1280.0f, 960.0f);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.diagnostics = dopt;

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep = {0};
    assert(lp_native_frame_build(eng, &req, &frame, &rep, &err) == LP_NATIVE_READY);
    assert(diag_count == 0);
    assert(rep.unresolved_css_count == 0);

    const LpLayoutNode *n1 = lp_native_frame_find(frame, 1);
    assert(n1 != NULL);
    assert(n1->style.hyphens == LP_HYPHENS_AUTO);
    assert(strcmp(n1->style.lang, "de") == 0);
    assert(feq(n1->style.padding_top.px, 16.0f, 0.5f));
    assert(n1->style.font_weight == 600);

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_engine_release(eng);
    lp_native_stylesheet_release(sheet);
    printf("[OK] Live minified Tailwind v4.3.5 + hyphens-auto: 0 diagnostics\n");
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <m9f.lpcss> <tw4.lpcss> [--no-pango]\n", argv[0]);
        return 2;
    }
    bool run_pango = !(argc >= 4 && strcmp(argv[3], "--no-pango") == 0);
    test_pure_hyphen_lang_bidi_fsa();
    test_cascade_layout_and_pango(argv[1], run_pango);
    test_tailwind_v4(argv[2]);
    printf("ALL_M9F_BASELINE_TESTS_PASSED\n");
    return 0;
}
