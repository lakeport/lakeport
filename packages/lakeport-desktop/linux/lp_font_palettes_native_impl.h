/*
 * Lakeport CSS Fonts Level 4 — Alternates (@font-feature-values / font-variant-alternates)
 * & Color Palettes (@font-palette-values / font-palette / palette-mix() / SFNT CPAL patcher)
 *
 * Included directly by lpcss_native.c after color-mix helpers so all platforms
 * (Linux, Windows, macOS/iOS, Android) share one pure-C11 implementation.
 */

#ifndef LAKEPORT_FONT_PALETTES_NATIVE_IMPL_H
#define LAKEPORT_FONT_PALETTES_NATIVE_IMPL_H

/* ---- Shared color-mix primitive used by both color-mix() and palette-mix() ---- */
static bool lp_color_mix_rel_rgb(LpRelRgb c0, double w0_raw,
                                 LpRelRgb c1, double w1_raw,
                                 LpExtColorSpace sp, bool polar, int hue_mode,
                                 LpRelRgb *out) {
    double sum = w0_raw + w1_raw;
    if (sum <= 0.0 || !out) return false;
    double c[2][3], a[2];
    a[0] = c0.alpha;
    a[1] = c1.alpha;
    color_srgb_to_ext(c0.srgb, sp, c[0]);
    color_srgb_to_ext(c1.srgb, sp, c[1]);
    double w0 = w0_raw / sum;
    double w1 = w1_raw / sum;
    double alpha = a[0] * w0 + a[1] * w1;
    int hue_idx = (sp == LP_CS_HSL || sp == LP_CS_HWB) ? 0 : 2;
    if (polar) {
        bool p0 = (sp == LP_CS_HSL) ? (c[0][1] <= 1e-4) :
                  (sp == LP_CS_HWB) ? (c[0][1] + c[0][2] >= 100.0 - 1e-4) :
                  (c[0][1] <= (sp == LP_CS_OKLCH ? 1e-5 : 1e-3));
        bool p1 = (sp == LP_CS_HSL) ? (c[1][1] <= 1e-4) :
                  (sp == LP_CS_HWB) ? (c[1][1] + c[1][2] >= 100.0 - 1e-4) :
                  (c[1][1] <= (sp == LP_CS_OKLCH ? 1e-5 : 1e-3));
        if (p0 || a[0] == 0.0) c[0][hue_idx] = c[1][hue_idx];
        if (p1 || a[1] == 0.0) c[1][hue_idx] = c[0][hue_idx];
        double delta = c[1][hue_idx] - c[0][hue_idx];
        if (hue_mode == 0) {
            if (delta > 180.0) c[0][hue_idx] += 360.0;
            else if (delta < -180.0) c[1][hue_idx] += 360.0;
        } else if (hue_mode == 1) {
            if (delta > 0.0 && delta < 180.0) c[0][hue_idx] += 360.0;
            else if (delta <= 0.0 && delta > -180.0) c[1][hue_idx] += 360.0;
        } else if (hue_mode == 2 && delta < 0.0) {
            c[1][hue_idx] += 360.0;
        } else if (hue_mode == 3 && delta > 0.0) {
            c[0][hue_idx] += 360.0;
        }
    }
    double v[3];
    for (int j = 0; j < 3; j++) {
        if (polar && j == hue_idx) v[j] = c[0][j] * w0 + c[1][j] * w1;
        else v[j] = alpha > 0.0 ? (c[0][j] * a[0] * w0 + c[1][j] * a[1] * w1) / alpha : 0.0;
    }
    color_ext_to_srgb(v, sp, out->srgb);
    out->alpha = fmax(0.0, fmin(1.0, alpha * fmin(sum, 1.0)));
    out->missing = 0;
    return isfinite(out->srgb[0]) && isfinite(out->srgb[1]) &&
           isfinite(out->srgb[2]) && isfinite(out->alpha);
}

static uint8_t m9c_f_to_u8(double x) {
    if (x <= 0.0) return 0u;
    if (x >= 1.0) return 255u;
    int v = (int)floor(x * 255.0 + 0.5);
    if (v < 0) v = 0;
    if (v > 255) v = 255;
    return (uint8_t)v;
}

static LpColor m9c_rel_rgb_to_color(LpRelRgb c) {
    uint32_t a = (uint32_t)m9c_f_to_u8(c.alpha);
    uint32_t r = (uint32_t)m9c_f_to_u8(c.srgb[0]);
    uint32_t g = (uint32_t)m9c_f_to_u8(c.srgb[1]);
    uint32_t b = (uint32_t)m9c_f_to_u8(c.srgb[2]);
    return (a << 24) | (r << 16) | (g << 8) | b;
}

static LpRelRgb m9c_color_to_rel_rgb(LpColor c) {
    LpRelRgb out;
    out.srgb[0] = (double)((c >> 16) & 0xFFu) / 255.0;
    out.srgb[1] = (double)((c >> 8) & 0xFFu) / 255.0;
    out.srgb[2] = (double)(c & 0xFFu) / 255.0;
    out.alpha   = (double)((c >> 24) & 0xFFu) / 255.0;
    out.missing = 0;
    return out;
}

/* ---- Palette Spec Lifecycle ---- */
void lp_font_palette_spec_free(LpFontPaletteSpec *spec) {
    if (!spec) return;
    free(spec->nodes);
    free(spec->overrides);
    free(spec);
}

LpFontPaletteSpec *lp_font_palette_spec_clone(const LpFontPaletteSpec *src) {
    if (!src) return NULL;
    LpFontPaletteSpec *dst = (LpFontPaletteSpec *)calloc(1, sizeof(LpFontPaletteSpec));
    if (!dst) return NULL;
    dst->hash = src->hash;
    dst->node_count = src->node_count;
    dst->root_idx = src->root_idx;
    dst->override_count = src->override_count;
    if (src->node_count > 0 && src->nodes) {
        dst->nodes = (LpFontPaletteNode *)malloc((size_t)src->node_count * sizeof(LpFontPaletteNode));
        if (!dst->nodes) { lp_font_palette_spec_free(dst); return NULL; }
        memcpy(dst->nodes, src->nodes, (size_t)src->node_count * sizeof(LpFontPaletteNode));
    }
    if (src->override_count > 0 && src->overrides) {
        dst->overrides = (LpFontPaletteOverride *)malloc((size_t)src->override_count * sizeof(LpFontPaletteOverride));
        if (!dst->overrides) { lp_font_palette_spec_free(dst); return NULL; }
        memcpy(dst->overrides, src->overrides, (size_t)src->override_count * sizeof(LpFontPaletteOverride));
    }
    return dst;
}

static void m9c_fnv1a_bytes(uint64_t *h, const void *data, size_t n) {
    const uint8_t *p = (const uint8_t *)data;
    uint64_t v = *h;
    for (size_t i = 0; i < n; i++) {
        v ^= (uint64_t)p[i];
        v *= 1099511628211ULL;
    }
    *h = v;
}

static void m9c_palette_spec_rehash(LpFontPaletteSpec *spec) {
    if (!spec) return;
    uint64_t h = 14695981039346656037ULL;
    m9c_fnv1a_bytes(&h, &spec->node_count, sizeof(spec->node_count));
    m9c_fnv1a_bytes(&h, &spec->root_idx, sizeof(spec->root_idx));
    m9c_fnv1a_bytes(&h, &spec->override_count, sizeof(spec->override_count));
    for (uint16_t i = 0; i < spec->node_count; i++) {
        const LpFontPaletteNode *nd = &spec->nodes[i];
        m9c_fnv1a_bytes(&h, &nd->is_mix, sizeof(nd->is_mix));
        m9c_fnv1a_bytes(&h, &nd->base_kind, sizeof(nd->base_kind));
        m9c_fnv1a_bytes(&h, &nd->base_index, sizeof(nd->base_index));
        m9c_fnv1a_bytes(&h, &nd->override_offset, sizeof(nd->override_offset));
        m9c_fnv1a_bytes(&h, &nd->override_count, sizeof(nd->override_count));
        m9c_fnv1a_bytes(&h, &nd->mix_space, sizeof(nd->mix_space));
        m9c_fnv1a_bytes(&h, &nd->mix_polar, sizeof(nd->mix_polar));
        m9c_fnv1a_bytes(&h, &nd->mix_hue_mode, sizeof(nd->mix_hue_mode));
        m9c_fnv1a_bytes(&h, &nd->left_idx, sizeof(nd->left_idx));
        m9c_fnv1a_bytes(&h, &nd->right_idx, sizeof(nd->right_idx));
        uint32_t w0b = 0, w1b = 0;
        memcpy(&w0b, &nd->w0, sizeof(w0b));
        memcpy(&w1b, &nd->w1, sizeof(w1b));
        m9c_fnv1a_bytes(&h, &w0b, sizeof(w0b));
        m9c_fnv1a_bytes(&h, &w1b, sizeof(w1b));
    }
    for (uint16_t i = 0; i < spec->override_count; i++) {
        m9c_fnv1a_bytes(&h, &spec->overrides[i].index, sizeof(spec->overrides[i].index));
        m9c_fnv1a_bytes(&h, &spec->overrides[i].color, sizeof(spec->overrides[i].color));
    }
    spec->hash = h ? h : 1ULL;
}

/* ---- Family Name Normalization & Matching ---- */
static bool m9c_is_generic_family(const char *s) {
    return streq_ci(s, "serif") || streq_ci(s, "sans-serif") || streq_ci(s, "cursive") ||
           streq_ci(s, "fantasy") || streq_ci(s, "monospace") || streq_ci(s, "system-ui") ||
           streq_ci(s, "ui-serif") || streq_ci(s, "ui-sans-serif") || streq_ci(s, "ui-monospace") ||
           streq_ci(s, "ui-rounded") || streq_ci(s, "emoji") || streq_ci(s, "math") ||
           streq_ci(s, "fangsong") || streq_ci(s, "initial") || streq_ci(s, "inherit") ||
           streq_ci(s, "unset") || streq_ci(s, "revert") || streq_ci(s, "revert-layer") ||
           streq_ci(s, "default");
}

static bool m9c_norm_family_item(const char *raw, size_t len, char *out, size_t cap, bool *was_quoted) {
    if (!raw || !out || cap < 2) return false;
    while (len > 0 && isspace((unsigned char)*raw)) { raw++; len--; }
    while (len > 0 && isspace((unsigned char)raw[len - 1])) len--;
    if (len == 0) return false;
    bool quoted = false;
    if (len >= 2 && ((raw[0] == '"' && raw[len - 1] == '"') ||
                     (raw[0] == '\'' && raw[len - 1] == '\''))) {
        quoted = true;
        raw++;
        len -= 2;
    }
    if (was_quoted) *was_quoted = quoted;
    size_t pos = 0;
    bool prev_ws = false;
    for (size_t i = 0; i < len && pos + 1 < cap; i++) {
        char c = raw[i];
        if (quoted) {
            if (c == '\\' && i + 1 < len) c = raw[++i];
            out[pos++] = c;
        } else {
            if (isspace((unsigned char)c)) {
                if (!prev_ws && pos > 0) {
                    out[pos++] = ' ';
                    prev_ws = true;
                }
            } else {
                out[pos++] = c;
                prev_ws = false;
            }
        }
    }
    while (pos > 0 && !quoted && out[pos - 1] == ' ') pos--;
    out[pos] = '\0';
    return pos > 0;
}

/* Splits a comma-separated font-family list into normalized family names (skipping unquoted generics
 * when skip_generics is true). Returns count written (<= max_out). */
static size_t m9c_extract_families(const char *list, char out[][128], size_t max_out, bool skip_generics) {
    if (!list || !*list || max_out == 0) return 0;
    size_t count = 0;
    const char *p = list;
    while (*p && count < max_out) {
        const char *start = p;
        char quote = 0;
        while (*p) {
            if (quote) {
                if (*p == '\\' && p[1]) { p += 2; continue; }
                if (*p == quote) quote = 0;
            } else {
                if (*p == '"' || *p == '\'') quote = *p;
                else if (*p == ',') break;
            }
            p++;
        }
        bool was_quoted = false;
        char buf[128];
        if (m9c_norm_family_item(start, (size_t)(p - start), buf, sizeof(buf), &was_quoted)) {
            if (!skip_generics || was_quoted || !m9c_is_generic_family(buf)) {
                memcpy(out[count], buf, sizeof(buf));
                count++;
            }
        }
        if (*p == ',') p++;
    }
    return count;
}

static bool m9c_family_list_has(const char *rule_families, const char *target_norm) {
    if (!rule_families || !target_norm || !*target_norm) return false;
    char rf[16][128];
    size_t rn = m9c_extract_families(rule_families, rf, 16, true);
    for (size_t i = 0; i < rn; i++) {
        if (streq_ci(rf[i], target_norm)) return true;
    }
    return false;
}

/* ---- Identifier & Unsigned Int Helpers ---- */
static bool m9c_is_valid_css_ident(const char *s) {
    if (!s || !*s) return false;
    if (streq_ci(s, "initial") || streq_ci(s, "inherit") || streq_ci(s, "unset") ||
        streq_ci(s, "revert") || streq_ci(s, "revert-layer") || streq_ci(s, "default")) {
        return false;
    }
    const unsigned char *p = (const unsigned char *)s;
    size_t i = 0;
    if (p[0] == '-') {
        if (p[1] == '\0') return false;
        if (p[1] == '-') {
            if (p[2] == '\0') return false;
            i = 2;
        } else {
            if (!(isalpha(p[1]) || p[1] == '_' || p[1] >= 0x80u)) return false;
            i = 2;
        }
    } else {
        if (!(isalpha(p[0]) || p[0] == '_' || p[0] >= 0x80u)) return false;
        i = 1;
    }
    for (; p[i] != '\0'; i++) {
        if (!(isalnum(p[i]) || p[i] == '-' || p[i] == '_' || p[i] >= 0x80u)) return false;
    }
    return true;
}

static bool m9c_is_dashed_ident(const char *s) {
    if (!s || s[0] != '-' || s[1] != '-' || s[2] == '\0') return false;
    for (size_t i = 2; s[i] != '\0'; i++) {
        unsigned char c = (unsigned char)s[i];
        if (!(isalnum(c) || c == '-' || c == '_' || c >= 0x80u)) return false;
    }
    return true;
}

static bool m9c_parse_uint(const char *s, uint32_t *out) {
    if (!s || !*s) return false;
    if (*s == '+') s++;
    if (!isdigit((unsigned char)*s)) return false;
    uint64_t val = 0;
    while (*s) {
        if (!isdigit((unsigned char)*s)) return false;
        val = val * 10u + (uint64_t)(*s - '0');
        if (val > 0xFFFFu) val = 0xFFFFu;
        s++;
    }
    if (out) *out = (uint32_t)val;
    return true;
}

/* Splits `fn(inner)` -> writes lowercase fn name and pointer/len to trimmed inner. */
static bool m9c_split_func(const char *tok, char *fn_out, size_t fn_cap,
                           const char **inner_out, size_t *inner_len_out) {
    if (!tok || !*tok) return false;
    const char *lp = strchr(tok, '(');
    if (!lp || lp == tok) return false;
    size_t tlen = strlen(tok);
    if (tok[tlen - 1] != ')') return false;
    size_t fn_len = (size_t)(lp - tok);
    if (fn_len >= fn_cap) return false;
    for (size_t i = 0; i < fn_len; i++) {
        fn_out[i] = (char)tolower((unsigned char)tok[i]);
    }
    fn_out[fn_len] = '\0';
    const char *in = lp + 1;
    size_t ilen = (size_t)(tok + tlen - 1 - in);
    while (ilen > 0 && isspace((unsigned char)*in)) { in++; ilen--; }
    while (ilen > 0 && isspace((unsigned char)in[ilen - 1])) ilen--;
    *inner_out = in;
    *inner_len_out = ilen;
    return true;
}

/* ---- font-variant-alternates Parser (CSS Fonts 4 §6.9) ---- */
static bool m9c_validate_fva_func_args(CssEvalContext *ctx, const char *inner, size_t inner_len, bool allow_list) {
    if (inner_len == 0) return false;
    char *copy = (char *)css_eval_malloc(ctx, inner_len + 1u);
    if (!copy) return false;
    memcpy(copy, inner, inner_len);
    copy[inner_len] = '\0';
    bool ok = true;
    if (!allow_list) {
        ok = m9c_is_valid_css_ident(copy);
    } else {
        /* Comma-separated <feature-value-name>#, rejecting leading/trailing/empty items */
        const char *p = copy;
        size_t count = 0;
        while (ok) {
            const char *comma = strchr(p, ',');
            size_t seg_len = comma ? (size_t)(comma - p) : strlen(p);
            const char *s = p;
            while (seg_len > 0 && isspace((unsigned char)*s)) { s++; seg_len--; }
            while (seg_len > 0 && isspace((unsigned char)s[seg_len - 1])) seg_len--;
            if (seg_len == 0 || seg_len >= 128) { ok = false; break; }
            char seg[128];
            memcpy(seg, s, seg_len);
            seg[seg_len] = '\0';
            if (!m9c_is_valid_css_ident(seg)) { ok = false; break; }
            count++;
            if (!comma) break;
            p = comma + 1;
        }
        if (count == 0) ok = false;
    }
    free(copy);
    return ok;
}

static bool parse_font_variant_alternates_ctx(CssEvalContext *ctx, const char *s, char **out_norm) {
    if (out_norm) *out_norm = NULL;
    if (!s || !*s) return false;
    char *toks[16];
    size_t n = split_top_level_ctx(ctx, s, ' ', toks, 16);
    if (n == 0 || n > 7) {
        free_tokens(toks, n);
        return false;
    }
    if (n == 1 && streq_ci(toks[0], "normal")) {
        free_tokens(toks, n);
        return true; /* *out_norm remains NULL for normal */
    }
    bool seen[7] = {false, false, false, false, false, false, false};
    bool ok = true;
    for (size_t i = 0; i < n && ok; i++) {
        const char *t = toks[i];
        if (streq_ci(t, "historical-forms")) {
            if (seen[0]) ok = false; else seen[0] = true;
            continue;
        }
        char fn[32];
        const char *inner = NULL;
        size_t ilen = 0;
        if (!m9c_split_func(t, fn, sizeof(fn), &inner, &ilen)) {
            ok = false;
            break;
        }
        if (strcmp(fn, "stylistic") == 0) {
            if (seen[1] || !m9c_validate_fva_func_args(ctx, inner, ilen, false)) ok = false;
            else seen[1] = true;
        } else if (strcmp(fn, "styleset") == 0) {
            if (seen[2] || !m9c_validate_fva_func_args(ctx, inner, ilen, true)) ok = false;
            else seen[2] = true;
        } else if (strcmp(fn, "character-variant") == 0) {
            if (seen[3] || !m9c_validate_fva_func_args(ctx, inner, ilen, true)) ok = false;
            else seen[3] = true;
        } else if (strcmp(fn, "swash") == 0) {
            if (seen[4] || !m9c_validate_fva_func_args(ctx, inner, ilen, false)) ok = false;
            else seen[4] = true;
        } else if (strcmp(fn, "ornaments") == 0) {
            if (seen[5] || !m9c_validate_fva_func_args(ctx, inner, ilen, false)) ok = false;
            else seen[5] = true;
        } else if (strcmp(fn, "annotation") == 0) {
            if (seen[6] || !m9c_validate_fva_func_args(ctx, inner, ilen, false)) ok = false;
            else seen[6] = true;
        } else {
            ok = false;
        }
    }
    if (ok && out_norm) {
        size_t total = 0;
        for (size_t i = 0; i < n; i++) total += strlen(toks[i]) + (i ? 1u : 0u);
        char *buf = (char *)css_eval_malloc(ctx, total + 1u);
        if (!buf) {
            free_tokens(toks, n);
            return false;
        }
        size_t pos = 0;
        for (size_t i = 0; i < n; i++) {
            if (i) buf[pos++] = ' ';
            size_t tl = strlen(toks[i]);
            memcpy(buf + pos, toks[i], tl);
            pos += tl;
        }
        buf[pos] = '\0';
        *out_norm = buf;
    }
    free_tokens(toks, n);
    return ok;
}

static bool m9c_is_fva_token(const char *t) {
    if (!t || !*t) return false;
    if (streq_ci(t, "historical-forms")) return true;
    char fn[32];
    const char *inner = NULL;
    size_t ilen = 0;
    if (!m9c_split_func(t, fn, sizeof(fn), &inner, &ilen)) return false;
    return strcmp(fn, "stylistic") == 0 || strcmp(fn, "styleset") == 0 ||
           strcmp(fn, "character-variant") == 0 || strcmp(fn, "swash") == 0 ||
           strcmp(fn, "ornaments") == 0 || strcmp(fn, "annotation") == 0;
}

/* ---- @font-feature-values Cascade Lookup ---- */
static const char *m9c_lookup_ffv(const LpCssStylesheet *sheet, LpViewport vp,
                                  const char *el_font_family,
                                  uint8_t kind, const char *feat_name) {
    if (!sheet || sheet->font_feature_values_count == 0 || !el_font_family || !feat_name) return NULL;
    char ef[16][128];
    size_t en = m9c_extract_families(el_font_family, ef, 16, true);
    if (en == 0) return NULL;
    for (size_t fi = 0; fi < en; fi++) {
        const char *found = NULL;
        for (uint32_t ri = 0; ri < sheet->font_feature_values_count; ri++) {
            const LpCssFontFeatureValues *ffv = &sheet->font_feature_values[ri];
            if (!lpcss_font_feature_values_matches(ffv, vp)) continue;
            if (!m9c_family_list_has(ffv->families, ef[fi])) continue;
            for (uint16_t ei = 0; ei < ffv->entry_count; ei++) {
                const LpCssFontFeatureEntry *ent = &ffv->entries[ei];
                if (ent->kind == kind && ent->name && strcmp(ent->name, feat_name) == 0) {
                    found = ent->value;
                }
            }
        }
        if (found) return found;
    }
    return NULL;
}

static void m9c_push_alt_feat(LpFontFeature *buf, uint32_t *io_cnt, uint32_t cap,
                              const char tag[4], int32_t value) {
    if (!buf || !io_cnt || !tag) return;
    for (uint32_t i = 0; i < *io_cnt; i++) {
        if (memcmp(buf[i].tag, tag, 4) == 0) {
            buf[i].value = value;
            return;
        }
    }
    if (*io_cnt < cap) {
        memcpy(buf[*io_cnt].tag, tag, 4);
        buf[*io_cnt].value = value;
        (*io_cnt)++;
    }
}

static void m9c_apply_ffv_value(LpFontFeature *buf, uint32_t *io_cnt, uint32_t cap,
                                uint8_t kind, const char *val_str) {
    if (!val_str || !*val_str) return;
    uint32_t nums[32];
    size_t n = 0;
    const char *p = val_str;
    while (*p && n < 32) {
        while (*p && isspace((unsigned char)*p)) p++;
        if (!*p) break;
        const char *s = p;
        while (*p && !isspace((unsigned char)*p)) p++;
        size_t len = (size_t)(p - s);
        if (len == 0 || len >= 16) return;
        char tmp[16];
        memcpy(tmp, s, len);
        tmp[len] = '\0';
        uint32_t v = 0;
        if (!m9c_parse_uint(tmp, &v)) return;
        nums[n++] = v;
    }
    if (n == 0) return;
    char tag[4];
    switch (kind) {
        case LP_FFV_STYLISTIC:
            m9c_push_alt_feat(buf, io_cnt, cap, "salt", (int32_t)nums[0]);
            break;
        case LP_FFV_STYLESET:
            for (size_t i = 0; i < n; i++) {
                if (nums[i] >= 1u && nums[i] <= 99u) {
                    tag[0] = 's'; tag[1] = 's';
                    tag[2] = (char)('0' + (nums[i] / 10u));
                    tag[3] = (char)('0' + (nums[i] % 10u));
                    m9c_push_alt_feat(buf, io_cnt, cap, tag, 1);
                }
            }
            break;
        case LP_FFV_CHARACTER_VARIANT:
            if (nums[0] >= 1u && nums[0] <= 99u) {
                tag[0] = 'c'; tag[1] = 'v';
                tag[2] = (char)('0' + (nums[0] / 10u));
                tag[3] = (char)('0' + (nums[0] % 10u));
                int32_t sel = (n >= 2u) ? (int32_t)nums[1] : 1;
                m9c_push_alt_feat(buf, io_cnt, cap, tag, sel);
            }
            break;
        case LP_FFV_SWASH:
            m9c_push_alt_feat(buf, io_cnt, cap, "swsh", (int32_t)nums[0]);
            m9c_push_alt_feat(buf, io_cnt, cap, "cswh", (int32_t)nums[0]);
            break;
        case LP_FFV_ORNAMENTS:
            m9c_push_alt_feat(buf, io_cnt, cap, "ornm", (int32_t)nums[0]);
            break;
        case LP_FFV_ANNOTATION:
            m9c_push_alt_feat(buf, io_cnt, cap, "nalt", (int32_t)nums[0]);
            break;
        default:
            break;
    }
}

static void m9c_resolve_font_variant_alternates_ctx(CssEvalContext *ctx,
                                                    const LpCssStylesheet *sheet,
                                                    LpViewport vp,
                                                    LpComputedStyle *out) {
    if (!out) return;
    free(out->font_alt_features);
    out->font_alt_features = NULL;
    out->font_alt_feature_count = 0;
    if (!out->font_variant_alternates || !out->font_variant_alternates[0]) return;

    LpFontFeature tmp[64];
    uint32_t cnt = 0;
    char *toks[16];
    size_t n = split_top_level_ctx(ctx, out->font_variant_alternates, ' ', toks, 16);
    for (size_t i = 0; i < n; i++) {
        const char *t = toks[i];
        if (streq_ci(t, "historical-forms")) {
            m9c_push_alt_feat(tmp, &cnt, 64u, "hist", 1);
            continue;
        }
        char fn[32];
        const char *inner = NULL;
        size_t ilen = 0;
        if (!m9c_split_func(t, fn, sizeof(fn), &inner, &ilen)) continue;
        uint8_t kind = 0;
        bool is_list = false;
        if (strcmp(fn, "stylistic") == 0) kind = LP_FFV_STYLISTIC;
        else if (strcmp(fn, "styleset") == 0) { kind = LP_FFV_STYLESET; is_list = true; }
        else if (strcmp(fn, "character-variant") == 0) { kind = LP_FFV_CHARACTER_VARIANT; is_list = true; }
        else if (strcmp(fn, "swash") == 0) kind = LP_FFV_SWASH;
        else if (strcmp(fn, "ornaments") == 0) kind = LP_FFV_ORNAMENTS;
        else if (strcmp(fn, "annotation") == 0) kind = LP_FFV_ANNOTATION;
        if (kind == 0) continue;

        if (!is_list) {
            if (ilen > 0 && ilen < 128) {
                char nm[128];
                memcpy(nm, inner, ilen);
                nm[ilen] = '\0';
                const char *val = m9c_lookup_ffv(sheet, vp, out->font_family, kind, nm);
                if (val) m9c_apply_ffv_value(tmp, &cnt, 64u, kind, val);
            }
        } else {
            char *copy = (char *)css_eval_malloc(ctx, ilen + 1u);
            if (copy) {
                memcpy(copy, inner, ilen);
                copy[ilen] = '\0';
                const char *p = copy;
                while (*p) {
                    const char *comma = strchr(p, ',');
                    size_t slen = comma ? (size_t)(comma - p) : strlen(p);
                    const char *s = p;
                    while (slen > 0 && isspace((unsigned char)*s)) { s++; slen--; }
                    while (slen > 0 && isspace((unsigned char)s[slen - 1])) slen--;
                    if (slen > 0 && slen < 128) {
                        char nm[128];
                        memcpy(nm, s, slen);
                        nm[slen] = '\0';
                        const char *val = m9c_lookup_ffv(sheet, vp, out->font_family, kind, nm);
                        if (val) m9c_apply_ffv_value(tmp, &cnt, 64u, kind, val);
                    }
                    if (!comma) break;
                    p = comma + 1;
                }
                free(copy);
            }
        }
    }
    free_tokens(toks, n);

    if (cnt > 0) {
        out->font_alt_features = (LpFontFeature *)css_eval_calloc(ctx, cnt, sizeof(LpFontFeature));
        if (out->font_alt_features) {
            memcpy(out->font_alt_features, tmp, (size_t)cnt * sizeof(LpFontFeature));
            out->font_alt_feature_count = cnt;
        }
    }
}

/* ---- font-palette & palette-mix() Parser & Cascade Resolver (CSS Fonts 4 §9) ---- */
static bool m9c_parse_palette_mix_header(CssEvalContext *ctx, const char *part0,
                                         LpExtColorSpace *out_sp, bool *out_polar, int *out_hue) {
    char *head[6];
    size_t nh = split_top_level_ctx(ctx, part0, ' ', head, 6);
    LpExtColorSpace sp = LP_CS_SRGB;
    bool polar = false;
    int hue_mode = 0;
    bool ok = false;
    if (nh >= 2 && streq_ci(head[0], "in") && color_parse_interp_space(head[1], &sp, &polar)) {
        if (nh == 2) ok = true;
        else if (polar && nh == 4 && streq_ci(head[3], "hue")) {
            if (streq_ci(head[2], "shorter"))         { hue_mode = 0; ok = true; }
            else if (streq_ci(head[2], "longer"))     { hue_mode = 1; ok = true; }
            else if (streq_ci(head[2], "increasing")) { hue_mode = 2; ok = true; }
            else if (streq_ci(head[2], "decreasing")) { hue_mode = 3; ok = true; }
        }
    }
    free_tokens(head, nh);
    if (ok) {
        if (out_sp) *out_sp = sp;
        if (out_polar) *out_polar = polar;
        if (out_hue) *out_hue = hue_mode;
    }
    return ok;
}

static bool parse_font_palette_depth_ctx(CssEvalContext *ctx, const char *s, int depth) {
    if (!s || !*s || depth > 8) return false;
    while (*s && isspace((unsigned char)*s)) s++;
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
    if (len == 0) return false;

    char *trimmed = (char *)css_eval_malloc(ctx, len + 1u);
    if (!trimmed) return false;
    memcpy(trimmed, s, len);
    trimmed[len] = '\0';

    if (streq_ci(trimmed, "normal") || streq_ci(trimmed, "light") || streq_ci(trimmed, "dark")) {
        free(trimmed);
        return true;
    }
    if (m9c_is_dashed_ident(trimmed)) {
        free(trimmed);
        return true;
    }

    char fn[32];
    const char *inner = NULL;
    size_t ilen = 0;
    if (!m9c_split_func(trimmed, fn, sizeof(fn), &inner, &ilen) || strcmp(fn, "palette-mix") != 0) {
        free(trimmed);
        return false;
    }
    char *args = (char *)css_eval_malloc(ctx, ilen + 1u);
    if (!args) { free(trimmed); return false; }
    memcpy(args, inner, ilen);
    args[ilen] = '\0';
    free(trimmed);

    char *parts[4];
    size_t np = split_top_level_ctx(ctx, args, ',', parts, 4);
    free(args);
    if (np != 3) {
        free_tokens(parts, np);
        return false;
    }
    bool ok = m9c_parse_palette_mix_header(ctx, parts[0], NULL, NULL, NULL);
    double weights[2] = {0.5, 0.5};
    bool has_w[2] = {false, false};
    for (int i = 0; i < 2 && ok; i++) {
        char *toks[4];
        size_t nt = split_top_level_ctx(ctx, parts[i + 1], ' ', toks, 4);
        const char *ptok = NULL;
        for (size_t j = 0; j < nt && ok; j++) {
            size_t tl = strlen(toks[j]);
            if (tl > 1 && toks[j][tl - 1] == '%') {
                if (has_w[i] || !color_number(toks[j], 1.0, &weights[i]) ||
                    weights[i] < 0.0 || weights[i] > 1.0) {
                    ok = false;
                }
                has_w[i] = true;
            } else if (!ptok) {
                ptok = toks[j];
            } else {
                ok = false;
            }
        }
        if (!ptok || !parse_font_palette_depth_ctx(ctx, ptok, depth + 1)) ok = false;
        free_tokens(toks, nt);
    }
    if (ok) {
        if (!has_w[0] && has_w[1]) weights[0] = 1.0 - weights[1];
        if (!has_w[1] && has_w[0]) weights[1] = 1.0 - weights[0];
        if (weights[0] + weights[1] <= 0.0) ok = false;
    }
    free_tokens(parts, np);
    return ok;
}

static bool parse_font_palette_ctx(CssEvalContext *ctx, const char *s, char **out_norm) {
    if (out_norm) *out_norm = NULL;
    if (!parse_font_palette_depth_ctx(ctx, s, 0)) return false;
    if (out_norm && s) {
        while (*s && isspace((unsigned char)*s)) s++;
        size_t len = strlen(s);
        while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
        if (len == 6 &&
            (s[0] == 'n' || s[0] == 'N') && (s[1] == 'o' || s[1] == 'O') &&
            (s[2] == 'r' || s[2] == 'R') && (s[3] == 'm' || s[3] == 'M') &&
            (s[4] == 'a' || s[4] == 'A') && (s[5] == 'l' || s[5] == 'L')) {
            *out_norm = NULL;
        } else {
            char *buf = (char *)css_eval_malloc(ctx, len + 1u);
            if (!buf) return false;
            memcpy(buf, s, len);
            buf[len] = '\0';
            *out_norm = buf;
        }
    }
    return true;
}

/* Parse `@font-palette-values` `override-colors` descriptor:
 * `[ <integer [0,∞]> <absolute-color-base> ]#` (rejects currentColor & system colors). */
static bool m9c_parse_override_colors(CssEvalContext *ctx, const char *raw,
                                      LpFontPaletteOverride *out_ovs, size_t max_ovs,
                                      size_t *out_cnt) {
    if (!raw || !*raw || !out_cnt) return false;
    *out_cnt = 0;
    char *items[64];
    size_t ni = split_top_level_ctx(ctx, raw, ',', items, 64);
    if (ni == 0) { free_tokens(items, ni); return false; }
    bool ok = true;
    size_t cnt = 0;
    for (size_t i = 0; i < ni && ok; i++) {
        char *toks[4];
        size_t nt = split_top_level_ctx(ctx, items[i], ' ', toks, 4);
        if (nt != 2) {
            ok = false;
        } else {
            uint32_t idx = 0;
            LpRelRgb col;
            /* Reject currentColor (pass has_current = false) */
            double dummy_srgb[3] = {0.0, 0.0, 0.0};
            if (!m9c_parse_uint(toks[0], &idx) ||
                streq_ci(toks[1], "currentcolor") ||
                !parse_css_color_f_depth_ctx(ctx, toks[1], false, dummy_srgb, 1.0, &col, NULL, NULL, 0)) {
                ok = false;
            } else if (cnt < max_ovs) {
                out_ovs[cnt].index = (uint16_t)idx;
                out_ovs[cnt].color = m9c_rel_rgb_to_color(col);
                cnt++;
            }
        }
        free_tokens(toks, nt);
    }
    free_tokens(items, ni);
    if (ok) *out_cnt = cnt;
    return ok;
}

static const LpCssFontPaletteValues *m9c_find_fpv_rule(const LpCssStylesheet *sheet,
                                                       LpViewport vp,
                                                       const char *el_font_family,
                                                       const char *pal_name) {
    if (!sheet || sheet->font_palette_values_count == 0 || !el_font_family || !pal_name) return NULL;
    char ef[16][128];
    size_t en = m9c_extract_families(el_font_family, ef, 16, true);
    if (en == 0) return NULL;
    for (size_t fi = 0; fi < en; fi++) {
        for (uint32_t ri = sheet->font_palette_values_count; ri > 0; ri--) {
            const LpCssFontPaletteValues *fpv = &sheet->font_palette_values[ri - 1];
            if (!fpv->name || strcmp(fpv->name, pal_name) != 0) continue;
            if (!lpcss_font_palette_values_matches(fpv, vp)) continue;
            /* Last font-family descriptor inside this @font-palette-values block wins */
            const char *rule_ff = NULL;
            for (uint16_t di = 0; di < fpv->descriptor_count; di++) {
                if (fpv->descriptors[di].property &&
                    strcmp(fpv->descriptors[di].property, "font-family") == 0) {
                    rule_ff = fpv->descriptors[di].value;
                }
            }
            if (rule_ff && m9c_family_list_has(rule_ff, ef[fi])) {
                return fpv;
            }
        }
    }
    return NULL;
}

typedef struct {
    LpFontPaletteNode     nodes[32];
    uint16_t              node_count;
    LpFontPaletteOverride overrides[256];
    uint16_t              override_count;
} M9cPaletteBuilder;

static int m9c_build_palette_node(CssEvalContext *ctx,
                                  const LpCssStylesheet *sheet,
                                  LpViewport vp,
                                  const char *el_font_family,
                                  const char *expr,
                                  int depth,
                                  M9cPaletteBuilder *b) {
    if (!expr || depth > 8 || b->node_count >= 32u) return -1;
    while (*expr && isspace((unsigned char)*expr)) expr++;
    size_t len = strlen(expr);
    while (len > 0 && isspace((unsigned char)expr[len - 1])) len--;
    if (len == 0) return -1;

    char *trimmed = (char *)css_eval_malloc(ctx, len + 1u);
    if (!trimmed) return -1;
    memcpy(trimmed, expr, len);
    trimmed[len] = '\0';

    if (streq_ci(trimmed, "normal") || streq_ci(trimmed, "light") || streq_ci(trimmed, "dark")) {
        uint16_t idx = b->node_count++;
        memset(&b->nodes[idx], 0, sizeof(b->nodes[idx]));
        b->nodes[idx].is_mix = 0u;
        if (streq_ci(trimmed, "light")) b->nodes[idx].base_kind = LP_FPAL_BASE_LIGHT;
        else if (streq_ci(trimmed, "dark")) b->nodes[idx].base_kind = LP_FPAL_BASE_DARK;
        else b->nodes[idx].base_kind = LP_FPAL_BASE_NORMAL;
        free(trimmed);
        return (int)idx;
    }

    if (m9c_is_dashed_ident(trimmed)) {
        uint16_t idx = b->node_count++;
        memset(&b->nodes[idx], 0, sizeof(b->nodes[idx]));
        b->nodes[idx].is_mix = 0u;
        b->nodes[idx].base_kind = LP_FPAL_BASE_NORMAL;
        const LpCssFontPaletteValues *fpv = m9c_find_fpv_rule(sheet, vp, el_font_family, trimmed);
        if (fpv) {
            uint8_t base_kind = LP_FPAL_BASE_NORMAL;
            uint16_t base_idx = 0;
            LpFontPaletteOverride tmp_ovs[64];
            size_t tmp_ov_cnt = 0;
            for (uint16_t di = 0; di < fpv->descriptor_count; di++) {
                const char *dp = fpv->descriptors[di].property;
                const char *dv = fpv->descriptors[di].value;
                if (!dp || !dv) continue;
                if (strcmp(dp, "base-palette") == 0) {
                    if (streq_ci(dv, "light")) {
                        base_kind = LP_FPAL_BASE_LIGHT;
                        base_idx = 0;
                    } else if (streq_ci(dv, "dark")) {
                        base_kind = LP_FPAL_BASE_DARK;
                        base_idx = 0;
                    } else {
                        uint32_t bi = 0;
                        if (m9c_parse_uint(dv, &bi)) {
                            base_kind = LP_FPAL_BASE_INDEX;
                            base_idx = (uint16_t)bi;
                        }
                    }
                } else if (strcmp(dp, "override-colors") == 0) {
                    LpFontPaletteOverride cand[64];
                    size_t cand_cnt = 0;
                    if (m9c_parse_override_colors(ctx, dv, cand, 64, &cand_cnt)) {
                        memcpy(tmp_ovs, cand, cand_cnt * sizeof(LpFontPaletteOverride));
                        tmp_ov_cnt = cand_cnt;
                    }
                }
            }
            b->nodes[idx].base_kind = base_kind;
            b->nodes[idx].base_index = base_idx;
            if (tmp_ov_cnt > 0 && b->override_count + tmp_ov_cnt <= 256u) {
                b->nodes[idx].override_offset = b->override_count;
                b->nodes[idx].override_count = (uint16_t)tmp_ov_cnt;
                memcpy(&b->overrides[b->override_count], tmp_ovs,
                       tmp_ov_cnt * sizeof(LpFontPaletteOverride));
                b->override_count = (uint16_t)(b->override_count + tmp_ov_cnt);
            }
        }
        free(trimmed);
        return (int)idx;
    }

    char fn[32];
    const char *inner = NULL;
    size_t ilen = 0;
    if (!m9c_split_func(trimmed, fn, sizeof(fn), &inner, &ilen) || strcmp(fn, "palette-mix") != 0) {
        free(trimmed);
        return -1;
    }
    char *args = (char *)css_eval_malloc(ctx, ilen + 1u);
    if (!args) { free(trimmed); return -1; }
    memcpy(args, inner, ilen);
    args[ilen] = '\0';
    free(trimmed);

    char *parts[4];
    size_t np = split_top_level_ctx(ctx, args, ',', parts, 4);
    free(args);
    if (np != 3) { free_tokens(parts, np); return -1; }

    LpExtColorSpace sp = LP_CS_SRGB;
    bool polar = false;
    int hue_mode = 0;
    if (!m9c_parse_palette_mix_header(ctx, parts[0], &sp, &polar, &hue_mode)) {
        free_tokens(parts, np);
        return -1;
    }

    int child_idx[2] = {-1, -1};
    double weights[2] = {0.5, 0.5};
    bool has_w[2] = {false, false};
    bool ok = true;
    for (int i = 0; i < 2 && ok; i++) {
        char *toks[4];
        size_t nt = split_top_level_ctx(ctx, parts[i + 1], ' ', toks, 4);
        const char *ptok = NULL;
        for (size_t j = 0; j < nt && ok; j++) {
            size_t tl = strlen(toks[j]);
            if (tl > 1 && toks[j][tl - 1] == '%') {
                if (has_w[i] || !color_number(toks[j], 1.0, &weights[i]) ||
                    weights[i] < 0.0 || weights[i] > 1.0) {
                    ok = false;
                }
                has_w[i] = true;
            } else if (!ptok) {
                ptok = toks[j];
            } else {
                ok = false;
            }
        }
        if (ok && ptok) {
            child_idx[i] = m9c_build_palette_node(ctx, sheet, vp, el_font_family, ptok, depth + 1, b);
            if (child_idx[i] < 0) ok = false;
        } else {
            ok = false;
        }
        free_tokens(toks, nt);
    }
    free_tokens(parts, np);
    if (!ok) return -1;
    if (!has_w[0] && has_w[1]) weights[0] = 1.0 - weights[1];
    if (!has_w[1] && has_w[0]) weights[1] = 1.0 - weights[0];
    if (weights[0] + weights[1] <= 0.0 || b->node_count >= 32u) return -1;

    uint16_t idx = b->node_count++;
    memset(&b->nodes[idx], 0, sizeof(b->nodes[idx]));
    b->nodes[idx].is_mix = 1u;
    b->nodes[idx].mix_space = (uint8_t)sp;
    b->nodes[idx].mix_polar = polar ? 1u : 0u;
    b->nodes[idx].mix_hue_mode = (uint8_t)hue_mode;
    b->nodes[idx].left_idx = (uint8_t)child_idx[0];
    b->nodes[idx].right_idx = (uint8_t)child_idx[1];
    b->nodes[idx].w0 = (float)weights[0];
    b->nodes[idx].w1 = (float)weights[1];
    return (int)idx;
}

static void m9c_resolve_font_palette_ctx(CssEvalContext *ctx,
                                         const LpCssStylesheet *sheet,
                                         LpViewport vp,
                                         LpComputedStyle *out) {
    if (!out) return;
    lp_font_palette_spec_free(out->font_palette_spec);
    out->font_palette_spec = NULL;
    if (!out->font_palette || !out->font_palette[0] || streq_ci(out->font_palette, "normal")) {
        return;
    }

    M9cPaletteBuilder b;
    memset(&b, 0, sizeof(b));
    int root = m9c_build_palette_node(ctx, sheet, vp, out->font_family, out->font_palette, 0, &b);
    if (root < 0 || b.node_count == 0) return;

    /* Fast-path elision if resolved palette is pure normal (palette 0 with zero overrides) */
    if (b.node_count == 1u && !b.nodes[0].is_mix &&
        b.nodes[0].base_kind == LP_FPAL_BASE_NORMAL && b.nodes[0].override_count == 0u) {
        return;
    }

    LpFontPaletteSpec *spec = (LpFontPaletteSpec *)css_eval_calloc(ctx, 1u, sizeof(LpFontPaletteSpec));
    if (!spec) return;
    spec->node_count = b.node_count;
    spec->root_idx = (uint16_t)root;
    spec->override_count = b.override_count;
    spec->nodes = (LpFontPaletteNode *)css_eval_malloc(ctx, (size_t)b.node_count * sizeof(LpFontPaletteNode));
    if (!spec->nodes) { lp_font_palette_spec_free(spec); return; }
    memcpy(spec->nodes, b.nodes, (size_t)b.node_count * sizeof(LpFontPaletteNode));
    if (b.override_count > 0u) {
        spec->overrides = (LpFontPaletteOverride *)css_eval_malloc(ctx, (size_t)b.override_count * sizeof(LpFontPaletteOverride));
        if (!spec->overrides) { lp_font_palette_spec_free(spec); return; }
        memcpy(spec->overrides, b.overrides, (size_t)b.override_count * sizeof(LpFontPaletteOverride));
    }
    m9c_palette_spec_rehash(spec);
    out->font_palette_spec = spec;
}

/* ---- Pure-C11 OpenType CPAL v0/v1 Resolver & In-Memory SFNT CPAL Patcher ---- */
static uint16_t m9c_be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}
static uint32_t m9c_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8)  | (uint32_t)p[3];
}
static void m9c_wr32_be(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)((v >> 24) & 0xFFu);
    p[1] = (uint8_t)((v >> 16) & 0xFFu);
    p[2] = (uint8_t)((v >> 8)  & 0xFFu);
    p[3] = (uint8_t)(v & 0xFFu);
}

typedef struct {
    uint16_t version;
    uint16_t num_entries;
    uint16_t num_palettes;
    uint16_t num_color_records;
    uint32_t color_records_off;
    uint32_t palette_types_off; /* 0 if version == 0 or absent */
} M9cCpalInfo;

static bool m9c_parse_cpal_header(const uint8_t *cpal, size_t len, M9cCpalInfo *info) {
    if (!cpal || len < 14u || !info) return false;
    uint16_t ver = m9c_be16(cpal);
    if (ver != 0u && ver != 1u) return false;
    uint16_t num_entries = m9c_be16(cpal + 2);
    uint16_t num_palettes = m9c_be16(cpal + 4);
    uint16_t num_records = m9c_be16(cpal + 6);
    uint32_t records_off = m9c_be32(cpal + 8);
    if (num_entries == 0u || num_palettes == 0u || num_records < num_entries) return false;
    size_t indices_end = 12u + (size_t)num_palettes * 2u;
    if (indices_end > len) return false;
    if ((size_t)records_off > len || (size_t)num_records * 4u > len - (size_t)records_off) return false;
    uint32_t ptypes_off = 0;
    if (ver == 1u) {
        if (indices_end + 12u > len) return false;
        ptypes_off = m9c_be32(cpal + indices_end);
        if (ptypes_off != 0u) {
            if ((size_t)ptypes_off > len || (size_t)num_palettes * 4u > len - (size_t)ptypes_off) {
                return false;
            }
        }
    }
    info->version = ver;
    info->num_entries = num_entries;
    info->num_palettes = num_palettes;
    info->num_color_records = num_records;
    info->color_records_off = records_off;
    info->palette_types_off = ptypes_off;
    return true;
}

static bool m9c_cpal_load_palette_index(const uint8_t *cpal, const M9cCpalInfo *info,
                                        uint16_t pal_idx, LpRelRgb *out_entries) {
    if (pal_idx >= info->num_palettes) pal_idx = 0u;
    uint16_t first_rec = m9c_be16(cpal + 12u + (size_t)pal_idx * 2u);
    if ((uint32_t)first_rec + (uint32_t)info->num_entries > (uint32_t)info->num_color_records) {
        return false;
    }
    const uint8_t *recs = cpal + info->color_records_off + (size_t)first_rec * 4u;
    for (uint16_t i = 0; i < info->num_entries; i++) {
        uint8_t b = recs[(size_t)i * 4u + 0u];
        uint8_t g = recs[(size_t)i * 4u + 1u];
        uint8_t r = recs[(size_t)i * 4u + 2u];
        uint8_t a = recs[(size_t)i * 4u + 3u];
        out_entries[i].srgb[0] = (double)r / 255.0;
        out_entries[i].srgb[1] = (double)g / 255.0;
        out_entries[i].srgb[2] = (double)b / 255.0;
        out_entries[i].alpha   = (double)a / 255.0;
        out_entries[i].missing = 0;
    }
    return true;
}

static uint16_t m9c_cpal_find_flagged_palette(const uint8_t *cpal, const M9cCpalInfo *info, uint32_t flag_bit) {
    if (info->palette_types_off == 0u) return 0u;
    for (uint16_t i = 0; i < info->num_palettes; i++) {
        uint32_t pt = m9c_be32(cpal + info->palette_types_off + (size_t)i * 4u);
        if ((pt & flag_bit) != 0u) return i;
    }
    return 0u;
}

static bool m9c_cpal_eval_node(const uint8_t *cpal, const M9cCpalInfo *info,
                               const LpFontPaletteSpec *spec, uint16_t node_idx,
                               int depth, LpRelRgb *out_entries) {
    if (depth > 10 || !spec || node_idx >= spec->node_count) return false;
    const LpFontPaletteNode *nd = &spec->nodes[node_idx];
    if (!nd->is_mix) {
        uint16_t pal_idx = 0u;
        bool apply_overrides = true;
        if (nd->base_kind == LP_FPAL_BASE_LIGHT) {
            pal_idx = m9c_cpal_find_flagged_palette(cpal, info, 0x0001u);
        } else if (nd->base_kind == LP_FPAL_BASE_DARK) {
            pal_idx = m9c_cpal_find_flagged_palette(cpal, info, 0x0002u);
        } else if (nd->base_kind == LP_FPAL_BASE_INDEX) {
            if (nd->base_index < info->num_palettes) {
                pal_idx = nd->base_index;
            } else {
                /* CSS Fonts 4 §9.2.2: out-of-range base-palette invalidates the @font-palette-values rule */
                pal_idx = 0u;
                apply_overrides = false;
            }
        }
        if (!m9c_cpal_load_palette_index(cpal, info, pal_idx, out_entries)) return false;
        if (apply_overrides && nd->override_count > 0u && spec->overrides) {
            for (uint16_t i = 0; i < nd->override_count; i++) {
                uint32_t oi = (uint32_t)nd->override_offset + (uint32_t)i;
                if (oi >= spec->override_count) break;
                const LpFontPaletteOverride *ov = &spec->overrides[oi];
                if (ov->index < info->num_entries) {
                    out_entries[ov->index] = m9c_color_to_rel_rgb(ov->color);
                }
            }
        }
        return true;
    }

    LpRelRgb *left  = (LpRelRgb *)malloc((size_t)info->num_entries * sizeof(LpRelRgb));
    LpRelRgb *right = (LpRelRgb *)malloc((size_t)info->num_entries * sizeof(LpRelRgb));
    if (!left || !right) { free(left); free(right); return false; }

    bool ok = m9c_cpal_eval_node(cpal, info, spec, nd->left_idx, depth + 1, left) &&
              m9c_cpal_eval_node(cpal, info, spec, nd->right_idx, depth + 1, right);
    if (ok) {
        for (uint16_t i = 0; i < info->num_entries; i++) {
            if (!lp_color_mix_rel_rgb(left[i], (double)nd->w0, right[i], (double)nd->w1,
                                      (LpExtColorSpace)nd->mix_space,
                                      nd->mix_polar != 0u, (int)nd->mix_hue_mode,
                                      &out_entries[i])) {
                ok = false;
                break;
            }
        }
    }
    free(left);
    free(right);
    return ok;
}

bool lp_font_cpal_resolve_palette(const uint8_t *cpal,
                                  size_t cpal_len,
                                  const LpFontPaletteSpec *spec,
                                  LpColor *out_colors,
                                  size_t out_cap,
                                  size_t *out_count) {
    if (out_count) *out_count = 0;
    M9cCpalInfo info;
    if (!m9c_parse_cpal_header(cpal, cpal_len, &info)) return false;
    LpRelRgb *buf = (LpRelRgb *)malloc((size_t)info.num_entries * sizeof(LpRelRgb));
    if (!buf) return false;
    bool ok = false;
    if (!spec || spec->node_count == 0u) {
        ok = m9c_cpal_load_palette_index(cpal, &info, 0u, buf);
    } else {
        ok = m9c_cpal_eval_node(cpal, &info, spec, spec->root_idx, 0, buf);
    }
    if (ok) {
        size_t n = (size_t)info.num_entries;
        if (out_count) *out_count = n;
        if (out_colors && out_cap > 0u) {
            size_t lim = n < out_cap ? n : out_cap;
            for (size_t i = 0; i < lim; i++) {
                out_colors[i] = m9c_rel_rgb_to_color(buf[i]);
            }
        }
    }
    free(buf);
    return ok;
}

static bool m9c_sfnt_find_table(const uint8_t *sfnt, size_t len, const char tag[4],
                                size_t *out_rec_off, uint32_t *out_off, uint32_t *out_len) {
    if (!sfnt || len < 12u) return false;
    size_t sfnt_off = 0;
    if (memcmp(sfnt, "ttcf", 4) == 0) {
        if (len < 16u) return false;
        uint32_t nfonts = m9c_be32(sfnt + 8);
        if (nfonts == 0u) return false;
        sfnt_off = (size_t)m9c_be32(sfnt + 12);
        if (sfnt_off > len || len - sfnt_off < 12u) return false;
    }
    uint16_t num_tables = m9c_be16(sfnt + sfnt_off + 4);
    if (num_tables == 0u || num_tables > 512u) return false;
    size_t dir_off = sfnt_off + 12u;
    if (dir_off > len || (size_t)num_tables * 16u > len - dir_off) return false;
    for (uint16_t i = 0; i < num_tables; i++) {
        size_t rec_off = dir_off + (size_t)i * 16u;
        const uint8_t *rec = sfnt + rec_off;
        if (memcmp(rec, tag, 4) == 0) {
            uint32_t toff = m9c_be32(rec + 8);
            uint32_t tlen = m9c_be32(rec + 12);
            if ((size_t)toff > len || (size_t)tlen > len - (size_t)toff) return false;
            if (out_rec_off) *out_rec_off = rec_off;
            if (out_off) *out_off = toff;
            if (out_len) *out_len = tlen;
            return true;
        }
    }
    return false;
}

bool lp_font_sfnt_has_cpal(const uint8_t *sfnt, size_t sfnt_len) {
    uint32_t off = 0, tlen = 0;
    if (!m9c_sfnt_find_table(sfnt, sfnt_len, "CPAL", NULL, &off, &tlen)) return false;
    M9cCpalInfo info;
    return m9c_parse_cpal_header(sfnt + off, (size_t)tlen, &info);
}

bool lp_font_sfnt_resolve_palette(const uint8_t *sfnt,
                                  size_t sfnt_len,
                                  const LpFontPaletteSpec *spec,
                                  LpColor *out_colors,
                                  size_t out_cap,
                                  size_t *out_count) {
    uint32_t off = 0, tlen = 0;
    if (!m9c_sfnt_find_table(sfnt, sfnt_len, "CPAL", NULL, &off, &tlen)) return false;
    return lp_font_cpal_resolve_palette(sfnt + off, (size_t)tlen, spec, out_colors, out_cap, out_count);
}

static uint32_t m9c_sfnt_table_checksum(const uint8_t *data, size_t len) {
    uint32_t sum = 0;
    size_t i = 0;
    for (; i + 4u <= len; i += 4u) {
        sum += m9c_be32(data + i);
    }
    if (i < len) {
        uint8_t tail[4] = {0, 0, 0, 0};
        for (size_t j = 0; i + j < len; j++) tail[j] = data[i + j];
        sum += m9c_be32(tail);
    }
    return sum;
}

bool lp_font_sfnt_patch_cpal(const uint8_t *sfnt,
                             size_t sfnt_len,
                             const LpFontPaletteSpec *spec,
                             uint8_t **out_sfnt,
                             size_t *out_len) {
    if (!sfnt || sfnt_len < 12u || !out_sfnt || !out_len) return false;
    *out_sfnt = NULL;
    *out_len = 0;

    size_t cpal_rec_off = 0, head_rec_off = 0;
    uint32_t cpal_off = 0, cpal_len = 0;
    uint32_t head_off = 0, head_len = 0;
    if (!m9c_sfnt_find_table(sfnt, sfnt_len, "CPAL", &cpal_rec_off, &cpal_off, &cpal_len)) {
        return false;
    }
    bool has_head = m9c_sfnt_find_table(sfnt, sfnt_len, "head", &head_rec_off, &head_off, &head_len);

    M9cCpalInfo info;
    if (!m9c_parse_cpal_header(sfnt + cpal_off, (size_t)cpal_len, &info)) return false;

    LpColor *resolved = (LpColor *)malloc((size_t)info.num_entries * sizeof(LpColor));
    if (!resolved) return false;
    size_t rcnt = 0;
    if (!lp_font_cpal_resolve_palette(sfnt + cpal_off, (size_t)cpal_len, spec,
                                      resolved, (size_t)info.num_entries, &rcnt) ||
        rcnt != (size_t)info.num_entries) {
        free(resolved);
        return false;
    }

    uint8_t *copy = (uint8_t *)malloc(sfnt_len);
    if (!copy) { free(resolved); return false; }
    memcpy(copy, sfnt, sfnt_len);

    /* Patch palette 0 color records in BGRA order (all native color text renderers default to palette 0) */
    uint8_t *cpal_mut = copy + cpal_off;
    uint16_t first_rec = m9c_be16(cpal_mut + 12u);
    if ((uint32_t)first_rec + (uint32_t)info.num_entries > (uint32_t)info.num_color_records) {
        free(resolved);
        free(copy);
        return false;
    }
    uint8_t *recs = cpal_mut + info.color_records_off + (size_t)first_rec * 4u;
    for (uint16_t i = 0; i < info.num_entries; i++) {
        LpColor c = resolved[i];
        recs[(size_t)i * 4u + 0u] = (uint8_t)(c & 0xFFu);         /* B */
        recs[(size_t)i * 4u + 1u] = (uint8_t)((c >> 8) & 0xFFu);  /* G */
        recs[(size_t)i * 4u + 2u] = (uint8_t)((c >> 16) & 0xFFu); /* R */
        recs[(size_t)i * 4u + 3u] = (uint8_t)((c >> 24) & 0xFFu); /* A */
    }
    free(resolved);

    /* Update CPAL directory checksum */
    uint32_t cpal_csum = m9c_sfnt_table_checksum(cpal_mut, (size_t)cpal_len);
    m9c_wr32_be(copy + cpal_rec_off + 4u, cpal_csum);

    /* Update head table checksum & head.checkSumAdjustment if head table present */
    if (has_head && head_len >= 12u) {
        m9c_wr32_be(copy + head_off + 8u, 0u);
        uint32_t head_csum = m9c_sfnt_table_checksum(copy + head_off, (size_t)head_len);
        m9c_wr32_be(copy + head_rec_off + 4u, head_csum);
        uint32_t full_csum = m9c_sfnt_table_checksum(copy, sfnt_len);
        m9c_wr32_be(copy + head_off + 8u, 0xB1B0AFBAu - full_csum);
    }

    *out_sfnt = copy;
    *out_len = sfnt_len;
    return true;
}

#endif /* LAKEPORT_FONT_PALETTES_NATIVE_IMPL_H */
