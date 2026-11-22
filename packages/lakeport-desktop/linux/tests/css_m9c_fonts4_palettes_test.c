#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "lp_native_pure.h"

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg, ...) do { \
    if (cond) { \
        g_pass++; \
    } else { \
        g_fail++; \
        fprintf(stderr, "FAIL [%s:%d]: " msg "\n", __FILE__, __LINE__, ##__VA_ARGS__); \
    } \
} while (0)

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    if (!buf) { fclose(f); return NULL; }
    size_t nr = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    if (nr != (size_t)sz) { free(buf); return NULL; }
    buf[sz] = 0;
    *out_len = (size_t)sz;
    return buf;
}

static uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static uint32_t sfnt_checksum(const uint8_t *d, size_t n) {
    uint32_t sum = 0;
    size_t i = 0;
    for (; i + 4u <= n; i += 4u) sum += be32(d + i);
    if (i < n) {
        uint8_t t[4] = {0, 0, 0, 0};
        for (size_t j = 0; i + j < n; j++) t[j] = d[i + j];
        sum += be32(t);
    }
    return sum;
}

static bool has_feat(const LpFontFeature *fs, size_t n, const char tag[4], int32_t val) {
    for (size_t i = 0; i < n; i++) {
        if (memcmp(fs[i].tag, tag, 4) == 0 && fs[i].value == val) return true;
    }
    return false;
}

static bool has_any_tag(const LpFontFeature *fs, size_t n, const char tag[4]) {
    for (size_t i = 0; i < n; i++) {
        if (memcmp(fs[i].tag, tag, 4) == 0) return true;
    }
    return false;
}

static LpComputedStyle resolve_node(const LpCssStylesheet *ss, const char *cls,
                                    const LpComputedStyle *parent, LpViewport vp) {
    char cls_buf[256];
    snprintf(cls_buf, sizeof(cls_buf), "%s", cls ? cls : "");
    char *cls_arr[1] = { cls_buf };
    LpNodeStyle rec;
    memset(&rec, 0, sizeof(rec));
    rec.class_name = cls_buf;
    rec.classes = cls_arr;
    rec.class_count = (cls && cls[0]) ? 1u : 0u;
    LpStyleQueryNode root_q;
    memset(&root_q, 0, sizeof(root_q));
    root_q.tag_kind = LP_TAG_KIND_HTML;
    LpStyleQueryNode q;
    memset(&q, 0, sizeof(q));
    q.tag_kind = LP_TAG_KIND_DIV;
    q.record = &rec;
    q.style_parent = &root_q;
    LpComputedStyle out;
    memset(&out, 0, sizeof(out));
    lpcss_cascade_compute(ss, &q, parent, vp, &out);
    return out;
}

static LpColor rgb(uint8_t r, uint8_t g, uint8_t b) {
    return (0xFFu << 24) | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

static int color_max_diff(LpColor a, LpColor b) {
    int da = abs((int)((a >> 24) & 0xFFu) - (int)((b >> 24) & 0xFFu));
    int dr = abs((int)((a >> 16) & 0xFFu) - (int)((b >> 16) & 0xFFu));
    int dg = abs((int)((a >> 8) & 0xFFu)  - (int)((b >> 8) & 0xFFu));
    int db = abs((int)(a & 0xFFu)         - (int)(b & 0xFFu));
    int m = da > dr ? da : dr;
    if (dg > m) m = dg;
    if (db > m) m = db;
    return m;
}

static void diag_counter(const LpCssDiagnostic *d, void *ctx) {
    if (d->code == LP_CSS_DIAG_RETAINED) return;
    size_t *cnt = (size_t *)ctx;
    (*cnt)++;
    fprintf(stderr, "  TW diag: code=%s prop=%s val=%s\n",
            lpcss_diagnostic_code_name(d->code),
            d->property ? d->property : "",
            d->value ? d->value : "");
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s <m9c_fixture.lpcss> <tw_m9c.lpcss> <m9c_test_font.ttf>\n", argv[0]);
        return 2;
    }
    size_t fx_len = 0, tw_len = 0, ttf_len = 0;
    uint8_t *fx_bytes = read_file_all(argv[1], &fx_len);
    uint8_t *tw_bytes = read_file_all(argv[2], &tw_len);
    uint8_t *ttf_bytes = read_file_all(argv[3], &ttf_len);
    CHECK(fx_bytes != NULL && fx_len > 32, "read m9c_fixture.lpcss");
    CHECK(tw_bytes != NULL && tw_len > 32, "read tw_m9c.lpcss");
    CHECK(ttf_bytes != NULL && ttf_len > 256, "read m9c_test_font.ttf");
    if (!fx_bytes || !tw_bytes || !ttf_bytes) return 1;

    LpCssStylesheet ss;
    memset(&ss, 0, sizeof(ss));
    char err[256] = {0};
    bool ok_parse = lpcss_parse(fx_bytes, fx_len, &ss, err, sizeof(err));
    CHECK(ok_parse, "lpcss_parse m9c_fixture.lpcss succeeded (err=%s)", err);
    if (!ok_parse) return 1;

    CHECK(ss.font_feature_values_count >= 4u, "decoded >=4 @font-feature-values rules (got %u)",
          ss.font_feature_values_count);
    CHECK(ss.font_palette_values_count >= 5u, "decoded >=5 @font-palette-values rules (got %u)",
          ss.font_palette_values_count);

    LpViewport vp;
    memset(&vp, 0, sizeof(vp));
    vp.width_px = 800.0f;
    vp.height_px = 600.0f;
    vp.density = 2.0f;
    vp.font_scale = 1.0f;
    vp.dark = false;
    vp.media_environment = LP_MEDIA_DESKTOP_DEFAULT;
    vp.media_environment_set = true;

    LpComputedStyle base = resolve_node(&ss, "base-font", NULL, vp);
    CHECK(base.font_variant_alternates == NULL, "default font-variant-alternates is NULL (normal)");
    CHECK(base.font_alt_feature_count == 0u, "default font_alt_feature_count is 0");
    CHECK(base.font_palette == NULL, "default font-palette is NULL (normal)");
    CHECK(base.font_palette_spec == NULL, "default font_palette_spec is NULL");

    /* 1. historical-forms */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-hist", &base, vp);
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "hist", 1),
              "historical-forms emits hist=1");
        lp_computed_style_free(&cs);
    }

    /* 2. stylistic(v2) & case sensitivity (V2 must not match v2) */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-stylistic", &base, vp);
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "salt", 2),
              "stylistic(v2) emits salt=2");
        lp_computed_style_free(&cs);

        LpComputedStyle cs_case = resolve_node(&ss, "alt-stylistic-wrong-case", &base, vp);
        CHECK(!has_any_tag(cs_case.font_alt_features, cs_case.font_alt_feature_count, "salt"),
              "stylistic(V2) is case-sensitive and does NOT match v2");
        lp_computed_style_free(&cs_case);
    }

    /* 3. styleset(setA, setB, setBad) multi-ident + multi-value mapping + >99 ignored */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-styleset", &base, vp);
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "ss01", 1),
              "styleset emits ss01=1");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "ss02", 1),
              "styleset emits ss02=1");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "ss05", 1),
              "styleset multi-value emits ss05=1");
        CHECK(!has_any_tag(cs.font_alt_features, cs.font_alt_feature_count, "ss99"),
              "out-of-range styleset value (>99) rejected");
        lp_computed_style_free(&cs);
    }

    /* 4. character-variant(cvA, cvB) with selector index & single index */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-cv", &base, vp);
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "cv01", 2),
              "character-variant(cvA) emits cv01=2 (2-int form)");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "cv02", 1),
              "character-variant(cvB) emits cv02=1 (1-int form)");
        lp_computed_style_free(&cs);
    }

    /* 5. swash(fancy) -> both swsh=1 and cswh=1, ornaments(star) -> ornm=1, annotation(ring) -> nalt=2 */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-swash-ornm-nalt", &base, vp);
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "swsh", 1),
              "swash(fancy) emits swsh=1");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "cswh", 1),
              "swash(fancy) emits cswh=1");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "ornm", 1),
              "ornaments(star) emits ornm=1");
        CHECK(has_feat(cs.font_alt_features, cs.font_alt_feature_count, "nalt", 2),
              "annotation(ring) emits nalt=2");
        lp_computed_style_free(&cs);
    }

    /* 6. Arity & !important rejection in @font-feature-values */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-bad-arity-imp", &base, vp);
        CHECK(!has_any_tag(cs.font_alt_features, cs.font_alt_feature_count, "salt"),
              "2-int @stylistic descriptor rejected");
        CHECK(!has_any_tag(cs.font_alt_features, cs.font_alt_feature_count, "ornm"),
              "!important @ornaments descriptor rejected");
        lp_computed_style_free(&cs);
    }

    /* 7. Duplicate function rejection in font-variant-alternates */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-dup-invalid", &base, vp);
        CHECK(cs.font_alt_feature_count == 0u,
              "duplicate stylistic() in font-variant-alternates invalidates declaration");
        lp_computed_style_free(&cs);
    }

    /* 8. Inheritance across child font-family change (AltFamily has different v2=3!) */
    {
        LpComputedStyle par = resolve_node(&ss, "alt-stylistic", &base, vp);
        LpComputedStyle ch  = resolve_node(&ss, "alt-child-family", &par, vp);
        CHECK(has_feat(par.font_alt_features, par.font_alt_feature_count, "salt", 2),
              "parent M9cTestFont resolves stylistic(v2) -> salt=2");
        CHECK(has_feat(ch.font_alt_features, ch.font_alt_feature_count, "salt", 3),
              "child AltFamily inherits stylistic(v2) and re-resolves -> salt=3");
        lp_computed_style_free(&ch);
        lp_computed_style_free(&par);
    }

    /* 9. Precedence: font-feature-settings overrides font-variant-alternates in lp_font_resolve_all_features */
    {
        LpComputedStyle cs = resolve_node(&ss, "alt-ffs-override", &base, vp);
        LpFontFeature all[LP_MAX_FONT_FEATURES + 64u];
        size_t n = lp_font_resolve_all_features(&cs, NULL, 0, all, LP_MAX_FONT_FEATURES + 64u);
        CHECK(has_feat(all, n, "salt", 1), "explicit font-feature-settings 'salt' 1 overrides stylistic(v2)=2");
        CHECK(!has_feat(all, n, "salt", 2), "salt=2 deduplicated/overridden by explicit font-feature-settings");
        CHECK(has_feat(all, n, "hist", 1), "non-conflicting hist=1 preserved alongside font-feature-settings");
        lp_computed_style_free(&cs);
    }

    /* 10. font-variant & font shorthand reset + @layer override */
    {
        LpComputedStyle par = resolve_node(&ss, "alt-stylistic", &base, vp);
        LpComputedStyle fv  = resolve_node(&ss, "alt-fv-shorthand", &par, vp);
        CHECK(has_feat(fv.font_alt_features, fv.font_alt_feature_count, "hist", 1),
              "font-variant shorthand sets historical-forms");
        CHECK(!has_any_tag(fv.font_alt_features, fv.font_alt_feature_count, "salt"),
              "font-variant shorthand replaces inherited stylistic()");
        LpComputedStyle fsh = resolve_node(&ss, "alt-font-reset", &par, vp);
        CHECK(fsh.font_alt_feature_count == 0u,
              "font shorthand resets font-variant-alternates to normal");
        lp_computed_style_free(&fsh);
        lp_computed_style_free(&fv);
        lp_computed_style_free(&par);

        LpComputedStyle lay = resolve_node(&ss, "alt-layer-win", &base, vp);
        CHECK(has_feat(lay.font_alt_features, lay.font_alt_feature_count, "salt", 3),
              "@layer higher-priority @font-feature-values wins (salt=3)");
        lp_computed_style_free(&lay);
    }

    /* 11. @supports & IACVT for font-variant-alternates and font-palette */
    {
        LpComputedStyle ok = resolve_node(&ss, "sup-m9c-ok", &base, vp);
        CHECK(fabsf(ok.opacity - 0.5f) < 1e-3f, "@supports positive M9c query matched");
        lp_computed_style_free(&ok);

        LpComputedStyle bad = resolve_node(&ss, "sup-m9c-bad", &base, vp);
        CHECK(fabsf(bad.opacity - 1.0f) < 1e-3f, "@supports negative M9c query did NOT match");
        lp_computed_style_free(&bad);

        LpComputedStyle iac = resolve_node(&ss, "iacvt-m9c", &base, vp);
        CHECK(iac.font_alt_feature_count == 0u, "IACVT font-variant-alternates resets to initial");
        CHECK(iac.font_palette_spec == NULL, "IACVT font-palette resets to initial");
        lp_computed_style_free(&iac);
    }

    /* 12. font-palette resolution + CPAL v1 resolution against real m9c_test_font.ttf */
    CHECK(lp_font_sfnt_has_cpal(ttf_bytes, ttf_len), "m9c_test_font.ttf has valid CPAL table");
    {
        uint8_t dummy[16] = {0};
        CHECK(!lp_font_sfnt_has_cpal(dummy, sizeof(dummy)), "dummy bytes rejected by lp_font_sfnt_has_cpal");
    }

    LpColor cols[4];
    size_t n_cols = 0;

    /* Palette 0 (normal) */
    CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, NULL, cols, 4, &n_cols) && n_cols == 4u,
          "resolve normal palette (NULL spec)");
    CHECK(cols[0] == rgb(0x1e, 0x3a, 0x8a) && cols[1] == rgb(0x38, 0xbd, 0xf8) &&
          cols[2] == rgb(0xfa, 0xcc, 0x15) && cols[3] == rgb(0xf4, 0x3f, 0x5e),
          "normal palette exact RGBA match");

    /* Palette 1 (light) */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-light", &base, vp);
        CHECK(cs.font_palette_spec != NULL, "font-palette: light builds spec");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "resolve light palette");
        CHECK(cols[0] == rgb(0x06, 0x5f, 0x46) && cols[1] == rgb(0x34, 0xd3, 0x99) &&
              cols[2] == rgb(0xfb, 0x92, 0x3c) && cols[3] == rgb(0x63, 0x66, 0xf1),
              "light palette selects CPAL v1 USABLE_WITH_LIGHT_BACKGROUND palette 1");
        lp_computed_style_free(&cs);
    }

    /* Palette 2 (dark) */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-dark", &base, vp);
        CHECK(cs.font_palette_spec != NULL, "font-palette: dark builds spec");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "resolve dark palette");
        CHECK(cols[0] == rgb(0x93, 0xc5, 0xfd) && cols[1] == rgb(0xa8, 0x55, 0xf7) &&
              cols[2] == rgb(0x22, 0xd3, 0xee) && cols[3] == rgb(0xfb, 0xbf, 0x24),
              "dark palette selects CPAL v1 USABLE_WITH_DARK_BACKGROUND palette 2");
        lp_computed_style_free(&cs);
    }

    /* Custom @font-palette-values --brand (base-palette: 1; override-colors: 0 #ef4444, 2 rgb(16, 185, 129)) */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-brand", &base, vp);
        CHECK(cs.font_palette_spec != NULL, "font-palette: --brand builds spec");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "resolve --brand palette");
        CHECK(cols[0] == rgb(0xef, 0x44, 0x44), "--brand entry 0 overridden to #ef4444 (got 0x%08x)", cols[0]);
        CHECK(cols[1] == rgb(0x34, 0xd3, 0x99), "--brand entry 1 kept from base-palette 1");
        CHECK(cols[2] == rgb(0x10, 0xb9, 0x81), "--brand entry 2 overridden to rgb(16,185,129) (got 0x%08x)", cols[2]);
        CHECK(cols[3] == rgb(0x63, 0x66, 0xf1), "--brand entry 3 kept from base-palette 1");

        /* Test clone + free under ASan/LSan */
        LpComputedStyle cloned;
        memset(&cloned, 0, sizeof(cloned));
        CHECK(lp_computed_style_clone(&cs, &cloned), "lp_computed_style_clone succeeded");
        CHECK(cloned.font_palette_spec != NULL && cloned.font_palette_spec != cs.font_palette_spec &&
              cloned.font_palette_spec->hash == cs.font_palette_spec->hash,
              "lp_computed_style_clone deep-copies font_palette_spec");
        lp_computed_style_free(&cloned);

        /* Test SFNT CPAL patcher checksum + patched bytes */
        uint8_t *patched = NULL;
        size_t patched_len = 0;
        CHECK(lp_font_sfnt_patch_cpal(ttf_bytes, ttf_len, cs.font_palette_spec, &patched, &patched_len) &&
              patched != NULL && patched_len == ttf_len,
              "lp_font_sfnt_patch_cpal succeeded");
        if (patched) {
            LpColor pcols[4];
            size_t pn = 0;
            CHECK(lp_font_sfnt_resolve_palette(patched, patched_len, NULL, pcols, 4, &pn) && pn == 4u,
                  "patched SFNT palette 0 resolves cleanly");
            CHECK(pcols[0] == cols[0] && pcols[1] == cols[1] && pcols[2] == cols[2] && pcols[3] == cols[3],
                  "patched SFNT palette 0 matches resolved --brand colors bit-for-bit");
            uint32_t whole = sfnt_checksum(patched, patched_len);
            CHECK(whole == 0xB1B0AFBAu, "patched SFNT head.checkSumAdjustment maintains 0xB1B0AFBA (got 0x%08x)", whole);
            free(patched);
        }
        lp_computed_style_free(&cs);
    }

    /* Out-of-range base-palette: 99 -> falls back to palette 0 WITHOUT overrides */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-oob", &base, vp);
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "out-of-range base-palette resolves cleanly");
        CHECK(cols[0] == rgb(0x1e, 0x3a, 0x8a), "out-of-range base-palette falls back to palette 0 without overrides");
        lp_computed_style_free(&cs);
    }

    /* currentColor in override-colors rejected */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-bad-cc", &base, vp);
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "pal-bad-cc resolves");
        CHECK(cols[0] == rgb(0x1e, 0x3a, 0x8a), "currentColor override-colors declaration rejected");
        lp_computed_style_free(&cs);
    }

    /* palette-mix(in srgb, light, dark) -> exact midpoint of palette 1 & palette 2 */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-mix-srgb", &base, vp);
        CHECK(cs.font_palette_spec != NULL && cs.font_palette_spec->node_count >= 3u,
              "palette-mix builds expression tree");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "resolve palette-mix(in srgb, light, dark)");
        /* Midpoint of #065f46 (6,95,70) and #93c5fd (147,197,253) -> (77, 146, 162) */
        CHECK(color_max_diff(cols[0], rgb(77, 146, 162)) <= 1,
              "palette-mix srgb entry 0 midpoint match (got 0x%08x)", cols[0]);
        lp_computed_style_free(&cs);
    }

    /* palette-mix(in oklch, --brand 30%, dark 70%) + nested palette-mix */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-mix-oklch", &base, vp);
        CHECK(cs.font_palette_spec != NULL, "palette-mix oklch builds spec");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "resolve palette-mix(in oklch, --brand 30 pct, dark 70 pct)");
        CHECK(cols[0] != rgb(0xef, 0x44, 0x44) && cols[0] != rgb(0x93, 0xc5, 0xfd),
              "palette-mix oklch interpolates entry 0 between --brand and dark");
        lp_computed_style_free(&cs);

        LpComputedStyle ncs = resolve_node(&ss, "pal-mix-nested", &base, vp);
        CHECK(ncs.font_palette_spec != NULL && ncs.font_palette_spec->node_count >= 5u,
              "nested palette-mix builds >=5 node tree");
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, ncs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "nested palette-mix resolves cleanly");
        lp_computed_style_free(&ncs);
    }

    /* palette-mix alpha scaling when weights sum < 100% (20% + 20% = 40% alpha) */
    {
        LpComputedStyle cs = resolve_node(&ss, "pal-mix-alpha", &base, vp);
        CHECK(lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, cs.font_palette_spec, cols, 4, &n_cols) && n_cols == 4u,
              "palette-mix alpha scaling resolves");
        int alpha = (int)((cols[0] >> 24) & 0xFFu);
        CHECK(abs(alpha - 102) <= 1, "palette-mix 20pct+20pct scales alpha to ~102 (got %d)", alpha);
        lp_computed_style_free(&cs);
    }

    /* Live Tailwind CSS v4.3.5 M9c stylesheet parses with 0 diagnostics & resolves cleanly */
    {
        LpCssStylesheet tw;
        memset(&tw, 0, sizeof(tw));
        char tw_err[256] = {0};
        bool ok_tw = lpcss_parse(tw_bytes, tw_len, &tw, tw_err, sizeof(tw_err));
        CHECK(ok_tw, "live Tailwind v4.3.5 M9c .lpcss parses (err=%s)", tw_err);
        if (ok_tw) {
            size_t diag_cnt = 0;
            lpcss_audit_declarations(&tw, diag_counter, &diag_cnt);
            CHECK(diag_cnt == 0u, "live Tailwind v4.3.5 M9c + Preflight has 0 diagnostics (got %zu)", diag_cnt);

            LpComputedStyle tw_alt = resolve_node(&tw, "[font-variant-alternates:historical-forms]", NULL, vp);
            CHECK(has_feat(tw_alt.font_alt_features, tw_alt.font_alt_feature_count, "hist", 1),
                  "Tailwind [font-variant-alternates:historical-forms] resolves hist=1");
            lp_computed_style_free(&tw_alt);

            LpComputedStyle tw_pal = resolve_node(&tw, "[font-palette:dark]", NULL, vp);
            CHECK(tw_pal.font_palette_spec != NULL &&
                  lp_font_sfnt_resolve_palette(ttf_bytes, ttf_len, tw_pal.font_palette_spec, cols, 4, &n_cols) &&
                  cols[0] == rgb(0x93, 0xc5, 0xfd),
                  "Tailwind [font-palette:dark] resolves dark palette");
            lp_computed_style_free(&tw_pal);

            lpcss_stylesheet_free(&tw);
        }
    }

    lp_computed_style_free(&base);
    lpcss_stylesheet_free(&ss);
    free(fx_bytes);
    free(tw_bytes);
    free(ttf_bytes);

    printf("M9c fonts4/palettes C11 test summary: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
