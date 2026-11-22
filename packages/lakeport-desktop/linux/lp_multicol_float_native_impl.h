/*
 * Lakeport Native — Pure C11 M7e Typography, Multi-column & Float Implementation
 * Included from lp_native_pure.c.
 */
#include "lpcss_native.h"
#include "lp_multicol_float_native.h"

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

size_t lp_font_resolve_features(uint8_t fvn_flags,
                                const LpFontFeature *features,
                                size_t feature_count,
                                LpFontFeature *out,
                                size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    size_t n = 0;

    static const struct {
        uint8_t flag;
        char    tag[4];
    } fvn_map[] = {
        { LP_FVN_ORDINAL,            {'o','r','d','n'} },
        { LP_FVN_SLASHED_ZERO,       {'z','e','r','o'} },
        { LP_FVN_LINING_NUMS,        {'l','n','u','m'} },
        { LP_FVN_OLDSTYLE_NUMS,      {'o','n','u','m'} },
        { LP_FVN_PROPORTIONAL_NUMS,  {'p','n','u','m'} },
        { LP_FVN_TABULAR_NUMS,       {'t','n','u','m'} },
        { LP_FVN_DIAGONAL_FRACTIONS, {'f','r','a','c'} },
        { LP_FVN_STACKED_FRACTIONS,  {'a','f','r','c'} },
    };

    for (size_t i = 0; i < sizeof(fvn_map) / sizeof(fvn_map[0]); i++) {
        if ((fvn_flags & fvn_map[i].flag) != 0 && n < out_cap) {
            memcpy(out[n].tag, fvn_map[i].tag, 4);
            out[n].value = 1;
            n++;
        }
    }

    if (features && feature_count > 0) {
        for (size_t i = 0; i < feature_count; i++) {
            /* Explicit font-feature-settings overrides any matching tag from font-variant-numeric
             * or an earlier duplicate in the list (CSS Fonts 4 §6.12). */
            bool replaced = false;
            for (size_t j = 0; j < n; j++) {
                if (memcmp(out[j].tag, features[i].tag, 4) == 0) {
                    out[j].value = features[i].value;
                    replaced = true;
                    break;
                }
            }
            if (!replaced && n < out_cap) {
                memcpy(out[n].tag, features[i].tag, 4);
                out[n].value = features[i].value;
                n++;
            }
        }
    }
    return n;
}

size_t lp_font_format_features(uint8_t fvn_flags,
                               const LpFontFeature *features,
                               size_t feature_count,
                               char *out,
                               size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    LpFontFeature resolved[LP_MAX_FONT_FEATURES + 8u];
    size_t count = lp_font_resolve_features(fvn_flags, features, feature_count,
                                            resolved, sizeof(resolved) / sizeof(resolved[0]));
    size_t pos = 0;
    for (size_t i = 0; i < count; i++) {
        int w = snprintf(out + pos, out_cap - pos, "%s\"%c%c%c%c\" %d",
                         pos > 0 ? ", " : "",
                         resolved[i].tag[0], resolved[i].tag[1],
                         resolved[i].tag[2], resolved[i].tag[3],
                         (int)resolved[i].value);
        if (w < 0 || (size_t)w >= out_cap - pos) {
            out[pos] = '\0';
            break;
        }
        pos += (size_t)w;
    }
    return pos;
}

static void lp_font_put_feature(LpFontFeature *out, size_t *io_n, size_t out_cap,
                                const char tag[4], int32_t value) {
    if (!out || !io_n || out_cap == 0) return;
    for (size_t j = 0; j < *io_n; j++) {
        if (memcmp(out[j].tag, tag, 4) == 0) {
            out[j].value = value;
            return;
        }
    }
    if (*io_n < out_cap) {
        memcpy(out[*io_n].tag, tag, 4);
        out[*io_n].value = value;
        (*io_n)++;
    }
}

size_t lp_font_resolve_all_features(const LpComputedStyle *cs,
                                    const LpFontFeature *face_features,
                                    size_t face_feature_count,
                                    LpFontFeature *out,
                                    size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    size_t n = 0;

    /* 1. @font-face font-feature-settings (lowest priority per CSS Fonts 4 §7.2) */
    if (face_features && face_feature_count > 0) {
        for (size_t i = 0; i < face_feature_count; i++) {
            lp_font_put_feature(out, &n, out_cap, face_features[i].tag, face_features[i].value);
        }
    }
    if (!cs) return n;

    /* 2. font-kerning */
    if (cs->font_kerning == LP_FKERN_NORMAL) {
        lp_font_put_feature(out, &n, out_cap, "kern", 1);
    } else if (cs->font_kerning == LP_FKERN_NONE) {
        lp_font_put_feature(out, &n, out_cap, "kern", 0);
    }

    /* 3. font-variant-ligatures */
    uint16_t fvl = cs->font_variant_ligatures;
    if (fvl != 0) {
        if ((fvl & LP_FVL_NONE) != 0) {
            lp_font_put_feature(out, &n, out_cap, "liga", 0);
            lp_font_put_feature(out, &n, out_cap, "clig", 0);
            lp_font_put_feature(out, &n, out_cap, "dlig", 0);
            lp_font_put_feature(out, &n, out_cap, "hlig", 0);
            lp_font_put_feature(out, &n, out_cap, "calt", 0);
        } else {
            if ((fvl & LP_FVL_COMMON) != 0) {
                lp_font_put_feature(out, &n, out_cap, "liga", 1);
                lp_font_put_feature(out, &n, out_cap, "clig", 1);
            } else if ((fvl & LP_FVL_NO_COMMON) != 0) {
                lp_font_put_feature(out, &n, out_cap, "liga", 0);
                lp_font_put_feature(out, &n, out_cap, "clig", 0);
            }
            if ((fvl & LP_FVL_DISCRETIONARY) != 0) {
                lp_font_put_feature(out, &n, out_cap, "dlig", 1);
            } else if ((fvl & LP_FVL_NO_DISCRETIONARY) != 0) {
                lp_font_put_feature(out, &n, out_cap, "dlig", 0);
            }
            if ((fvl & LP_FVL_HISTORICAL) != 0) {
                lp_font_put_feature(out, &n, out_cap, "hlig", 1);
            } else if ((fvl & LP_FVL_NO_HISTORICAL) != 0) {
                lp_font_put_feature(out, &n, out_cap, "hlig", 0);
            }
            if ((fvl & LP_FVL_CONTEXTUAL) != 0) {
                lp_font_put_feature(out, &n, out_cap, "calt", 1);
            } else if ((fvl & LP_FVL_NO_CONTEXTUAL) != 0) {
                lp_font_put_feature(out, &n, out_cap, "calt", 0);
            }
        }
    }

    /* 4. font-variant-caps */
    switch (cs->font_variant_caps) {
        case LP_FVC_SMALL_CAPS:
            lp_font_put_feature(out, &n, out_cap, "smcp", 1);
            break;
        case LP_FVC_ALL_SMALL_CAPS:
            lp_font_put_feature(out, &n, out_cap, "c2sc", 1);
            lp_font_put_feature(out, &n, out_cap, "smcp", 1);
            break;
        case LP_FVC_PETITE_CAPS:
            lp_font_put_feature(out, &n, out_cap, "pcap", 1);
            break;
        case LP_FVC_ALL_PETITE_CAPS:
            lp_font_put_feature(out, &n, out_cap, "c2pc", 1);
            lp_font_put_feature(out, &n, out_cap, "pcap", 1);
            break;
        case LP_FVC_UNICASE:
            lp_font_put_feature(out, &n, out_cap, "unic", 1);
            break;
        case LP_FVC_TITLING_CAPS:
            lp_font_put_feature(out, &n, out_cap, "titl", 1);
            break;
        case LP_FVC_NORMAL:
        default:
            break;
    }

    /* 5. font-variant-numeric */
    if (cs->font_variant_numeric != 0) {
        static const struct { uint8_t flag; char tag[4]; } fvn_map[] = {
            { LP_FVN_ORDINAL,            {'o','r','d','n'} },
            { LP_FVN_SLASHED_ZERO,       {'z','e','r','o'} },
            { LP_FVN_LINING_NUMS,        {'l','n','u','m'} },
            { LP_FVN_OLDSTYLE_NUMS,      {'o','n','u','m'} },
            { LP_FVN_PROPORTIONAL_NUMS,  {'p','n','u','m'} },
            { LP_FVN_TABULAR_NUMS,       {'t','n','u','m'} },
            { LP_FVN_DIAGONAL_FRACTIONS, {'f','r','a','c'} },
            { LP_FVN_STACKED_FRACTIONS,  {'a','f','r','c'} },
        };
        for (size_t i = 0; i < sizeof(fvn_map) / sizeof(fvn_map[0]); i++) {
            if ((cs->font_variant_numeric & fvn_map[i].flag) != 0) {
                lp_font_put_feature(out, &n, out_cap, fvn_map[i].tag, 1);
            }
        }
    }

    /* 6. font-variant-position */
    if (cs->font_variant_position == LP_FVP_SUB) {
        lp_font_put_feature(out, &n, out_cap, "subs", 1);
    } else if (cs->font_variant_position == LP_FVP_SUPER) {
        lp_font_put_feature(out, &n, out_cap, "sups", 1);
    }

    /* 7. font-variant-east-asian */
    uint16_t fvea = cs->font_variant_east_asian;
    if (fvea != 0) {
        static const struct { uint16_t flag; char tag[4]; } ea_map[] = {
            { LP_FVEA_JIS78,              {'j','p','7','8'} },
            { LP_FVEA_JIS83,              {'j','p','8','3'} },
            { LP_FVEA_JIS90,              {'j','p','9','0'} },
            { LP_FVEA_JIS04,              {'j','p','0','4'} },
            { LP_FVEA_SIMPLIFIED,         {'s','m','p','l'} },
            { LP_FVEA_TRADITIONAL,        {'t','r','a','d'} },
            { LP_FVEA_FULL_WIDTH,         {'f','w','i','d'} },
            { LP_FVEA_PROPORTIONAL_WIDTH, {'p','w','i','d'} },
            { LP_FVEA_RUBY,               {'r','u','b','y'} },
        };
        for (size_t i = 0; i < sizeof(ea_map) / sizeof(ea_map[0]); i++) {
            if ((fvea & ea_map[i].flag) != 0) {
                lp_font_put_feature(out, &n, out_cap, ea_map[i].tag, 1);
            }
        }
    }

    /* 7b. M9c: font-variant-alternates (historical-forms + @font-feature-values lookup) */
    if (cs->font_alt_features && cs->font_alt_feature_count > 0) {
        for (uint32_t i = 0; i < cs->font_alt_feature_count; i++) {
            lp_font_put_feature(out, &n, out_cap, cs->font_alt_features[i].tag, cs->font_alt_features[i].value);
        }
    }

    /* 8. element font-feature-settings (highest priority) */
    for (uint8_t i = 0; i < cs->font_feature_count && i < LP_MAX_FONT_FEATURES; i++) {
        lp_font_put_feature(out, &n, out_cap, cs->font_features[i].tag, cs->font_features[i].value);
    }

    return n;
}

size_t lp_font_format_all_features(const LpComputedStyle *cs,
                                   const LpFontFeature *face_features,
                                   size_t face_feature_count,
                                   char *out,
                                   size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    LpFontFeature resolved[LP_MAX_FONT_FEATURES + 64u];
    size_t count = lp_font_resolve_all_features(cs, face_features, face_feature_count,
                                                resolved, sizeof(resolved) / sizeof(resolved[0]));
    size_t pos = 0;
    for (size_t i = 0; i < count; i++) {
        int w = snprintf(out + pos, out_cap - pos, "%s\"%c%c%c%c\" %d",
                         pos > 0 ? ", " : "",
                         resolved[i].tag[0], resolved[i].tag[1],
                         resolved[i].tag[2], resolved[i].tag[3],
                         (int)resolved[i].value);
        if (w < 0 || (size_t)w >= out_cap - pos) {
            out[pos] = '\0';
            break;
        }
        pos += (size_t)w;
    }
    return pos;
}

static uint16_t lp_sfnt_be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}
static uint32_t lp_sfnt_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8)  | (uint32_t)p[3];
}

bool lp_font_gsub_table_has_feature(const uint8_t *gsub, size_t gsub_len, const char tag[4]) {
    if (!gsub || !tag || gsub_len < 10) return false;
    uint16_t feat_list_off = lp_sfnt_be16(gsub + 6);
    if (feat_list_off == 0 || (size_t)feat_list_off + 2u > gsub_len) return false;
    const uint8_t *fl = gsub + feat_list_off;
    size_t fl_avail = gsub_len - (size_t)feat_list_off;
    uint16_t feat_cnt = lp_sfnt_be16(fl);
    if (2u + (size_t)feat_cnt * 6u > fl_avail) return false;
    for (uint16_t i = 0; i < feat_cnt; i++) {
        const uint8_t *frec = fl + 2u + (size_t)i * 6u;
        if (memcmp(frec, tag, 4) == 0) {
            uint16_t foff = lp_sfnt_be16(frec + 4u);
            if (foff != 0 && (size_t)foff + 4u <= fl_avail) {
                uint16_t lookup_cnt = lp_sfnt_be16(fl + foff + 2u);
                if (lookup_cnt > 0) return true;
            }
        }
    }
    return false;
}

bool lp_font_sfnt_has_gsub_feature(const uint8_t *sfnt, size_t len, const char tag[4]) {
    if (!sfnt || !tag || len < 12) return false;
    size_t sfnt_off = 0;
    if (memcmp(sfnt, "ttcf", 4) == 0) {
        if (len < 16) return false;
        uint32_t nfonts = lp_sfnt_be32(sfnt + 8);
        if (nfonts == 0) return false;
        sfnt_off = (size_t)lp_sfnt_be32(sfnt + 12);
        if (sfnt_off > len || len - sfnt_off < 12) return false;
    }
    uint16_t num_tables = lp_sfnt_be16(sfnt + sfnt_off + 4);
    if (num_tables == 0 || num_tables > 512) return false;
    size_t dir_off = sfnt_off + 12;
    if (dir_off > len || (size_t)num_tables * 16u > len - dir_off) return false;

    uint32_t gsub_off = 0, gsub_len = 0;
    for (uint16_t i = 0; i < num_tables; i++) {
        const uint8_t *rec = sfnt + dir_off + (size_t)i * 16u;
        if (memcmp(rec, "GSUB", 4) == 0) {
            gsub_off = lp_sfnt_be32(rec + 8);
            gsub_len = lp_sfnt_be32(rec + 12);
            break;
        }
    }
    if (gsub_off == 0 || gsub_len < 10 || (size_t)gsub_off > len ||
        (size_t)gsub_len > len - (size_t)gsub_off) {
        return false;
    }
    return lp_font_gsub_table_has_feature(sfnt + gsub_off, (size_t)gsub_len, tag);
}

LpSmallCapsSynthMode lp_font_small_caps_synth_mode(const LpComputedStyle *cs,
                                                   bool font_has_native_caps) {
    if (!cs || font_has_native_caps) return LP_SC_SYNTH_NONE;
    if (cs->font_synthesis_small_caps == LP_FSYN_NONE) return LP_SC_SYNTH_NONE;
    switch (cs->font_variant_caps) {
        case LP_FVC_SMALL_CAPS:
        case LP_FVC_PETITE_CAPS:
            return LP_SC_SYNTH_LOWER_ONLY;
        case LP_FVC_ALL_SMALL_CAPS:
        case LP_FVC_ALL_PETITE_CAPS:
            return LP_SC_SYNTH_ALL_CASE;
        default:
            return LP_SC_SYNTH_NONE;
    }
}

size_t lp_font_build_small_caps_runs(const char *text, size_t text_len,
                                     LpSmallCapsSynthMode mode,
                                     char *out_text, size_t out_text_cap,
                                     LpSmallCapsRun *runs, size_t runs_cap,
                                     size_t *out_run_count) {
    if (out_run_count) *out_run_count = 0;
    if (!text || text_len == 0) {
        if (out_text && out_text_cap > 0) out_text[0] = '\0';
        return 0;
    }
    size_t wpos = 0;
    size_t rcnt = 0;
    bool prev_sc = false;
    size_t prev_end = 0;
    size_t i = 0;
    while (i < text_len) {
        unsigned char c0 = (unsigned char)text[i];
        size_t clen = 1;
        uint32_t cp = c0;
        if (c0 < 0x80) {
            clen = 1;
            cp = c0;
        } else if ((c0 & 0xE0) == 0xC0 && i + 1 < text_len) {
            clen = 2;
            cp = ((uint32_t)(c0 & 0x1F) << 6) | (uint32_t)((unsigned char)text[i + 1] & 0x3F);
        } else if ((c0 & 0xF0) == 0xE0 && i + 2 < text_len) {
            clen = 3;
            cp = ((uint32_t)(c0 & 0x0F) << 12) |
                 ((uint32_t)((unsigned char)text[i + 1] & 0x3F) << 6) |
                 (uint32_t)((unsigned char)text[i + 2] & 0x3F);
        } else if ((c0 & 0xF8) == 0xF0 && i + 3 < text_len) {
            clen = 4;
            cp = ((uint32_t)(c0 & 0x07) << 18) |
                 ((uint32_t)((unsigned char)text[i + 1] & 0x3F) << 12) |
                 ((uint32_t)((unsigned char)text[i + 2] & 0x3F) << 6) |
                 (uint32_t)((unsigned char)text[i + 3] & 0x3F);
        }

        bool is_lower = false;
        bool is_upper = false;
        uint32_t up_cp = cp;
        if (cp >= 'a' && cp <= 'z') {
            is_lower = true;
            up_cp = cp - 32u;
        } else if (cp >= 'A' && cp <= 'Z') {
            is_upper = true;
        } else if ((cp >= 0xE0u && cp <= 0xF6u) || (cp >= 0xF8u && cp <= 0xFEu)) {
            is_lower = true;
            up_cp = cp - 32u;
        } else if ((cp >= 0xC0u && cp <= 0xD6u) || (cp >= 0xD8u && cp <= 0xDEu)) {
            is_upper = true;
        }

        bool small_cap = false;
        if (mode == LP_SC_SYNTH_LOWER_ONLY) {
            small_cap = is_lower;
        } else if (mode == LP_SC_SYNTH_ALL_CASE) {
            small_cap = (is_lower || is_upper);
        }

        char enc[4];
        size_t enc_len = 0;
        if (is_lower && (mode == LP_SC_SYNTH_LOWER_ONLY || mode == LP_SC_SYNTH_ALL_CASE)) {
            if (up_cp < 0x80u) {
                enc[0] = (char)up_cp;
                enc_len = 1;
            } else {
                enc[0] = (char)(0xC0u | (up_cp >> 6));
                enc[1] = (char)(0x80u | (up_cp & 0x3Fu));
                enc_len = 2;
            }
        } else {
            for (size_t k = 0; k < clen; k++) enc[k] = text[i + k];
            enc_len = clen;
        }

        size_t start_pos = wpos;
        if (out_text && out_text_cap > 0) {
            for (size_t k = 0; k < enc_len; k++) {
                if (wpos + k + 1 < out_text_cap) out_text[wpos + k] = enc[k];
            }
        }
        wpos += enc_len;

        if (rcnt > 0 && prev_sc == small_cap && prev_end == start_pos) {
            if (runs && rcnt <= runs_cap) {
                runs[rcnt - 1].byte_len += enc_len;
            }
            prev_end = start_pos + enc_len;
        } else {
            if (runs && rcnt < runs_cap) {
                runs[rcnt].byte_start = start_pos;
                runs[rcnt].byte_len = enc_len;
                runs[rcnt].is_small_cap = small_cap;
            }
            prev_sc = small_cap;
            prev_end = start_pos + enc_len;
            rcnt++;
        }
        i += clen;
    }
    if (out_text && out_text_cap > 0) {
        size_t term = wpos < out_text_cap ? wpos : (out_text_cap - 1);
        out_text[term] = '\0';
    }
    if (out_run_count) *out_run_count = rcnt;
    return wpos;
}

size_t lp_font_format_variations(const LpFontVariation *vars,
                                 size_t var_count,
                                 char *out,
                                 size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    if (!vars || var_count == 0) return 0;
    size_t pos = 0;
    for (size_t i = 0; i < var_count; i++) {
        if (!isfinite(vars[i].value)) continue;
        int w = snprintf(out + pos, out_cap - pos, "%s\"%c%c%c%c\" %.4g",
                         pos > 0 ? ", " : "",
                         vars[i].tag[0], vars[i].tag[1],
                         vars[i].tag[2], vars[i].tag[3],
                         (double)vars[i].value);
        if (w < 0 || (size_t)w >= out_cap - pos) {
            out[pos] = '\0';
            break;
        }
        pos += (size_t)w;
    }
    return pos;
}

int32_t lp_font_stretch_to_class(float stretch_pct) {
    if (!isfinite(stretch_pct) || stretch_pct <= 0.0f) return 5;
    if (stretch_pct < 56.25f)  return 1; /* ultra-condensed (50%) */
    if (stretch_pct < 68.75f)  return 2; /* extra-condensed (62.5%) */
    if (stretch_pct < 81.25f)  return 3; /* condensed (75%) */
    if (stretch_pct < 93.75f)  return 4; /* semi-condensed (87.5%) */
    if (stretch_pct < 106.25f) return 5; /* normal (100%) */
    if (stretch_pct < 118.75f) return 6; /* semi-expanded (112.5%) */
    if (stretch_pct < 137.5f)  return 7; /* expanded (125%) */
    if (stretch_pct < 175.0f)  return 8; /* extra-expanded (150%) */
    return 9;                            /* ultra-expanded (200%) */
}

float lp_font_stretch_to_ct_width_trait(float stretch_pct) {
    if (!isfinite(stretch_pct) || stretch_pct <= 0.0f) return 0.0f;
    float p = stretch_pct;
    if (p < 50.0f) p = 50.0f;
    if (p > 200.0f) p = 200.0f;
    if (p <= 100.0f) {
        return (p - 100.0f) / 125.0f; /* 50% -> -0.4, 75% -> -0.2, 100% -> 0.0 */
    }
    return (p - 100.0f) / 250.0f;     /* 125% -> +0.1, 150% -> +0.2, 200% -> +0.4 */
}

#include "lp_hyphen_native.h"

size_t lp_text_prepare_hyphens(const char *utf8,
                               size_t len,
                               uint8_t hyphens_mode,
                               char *out,
                               size_t out_cap) {
    /* Legacy M7e wrapper defaults to English ("en") TeX/Liang patterns. */
    return lp_text_prepare_hyphens_ex(utf8, len, hyphens_mode, "en", 0u, 0u, 0u, out, out_cap);
}

static size_t lp_lb_decode_utf8(const char *s, size_t len, size_t pos, uint32_t *out_cp) {
    unsigned char b0 = (unsigned char)s[pos];
    if (b0 < 0x80u) {
        *out_cp = b0;
        return 1;
    }
    if ((b0 & 0xE0u) == 0xC0u && pos + 1 < len) {
        unsigned char b1 = (unsigned char)s[pos + 1];
        if ((b1 & 0xC0u) == 0x80u) {
            *out_cp = ((uint32_t)(b0 & 0x1Fu) << 6) | (uint32_t)(b1 & 0x3Fu);
            return 2;
        }
    } else if ((b0 & 0xF0u) == 0xE0u && pos + 2 < len) {
        unsigned char b1 = (unsigned char)s[pos + 1];
        unsigned char b2 = (unsigned char)s[pos + 2];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
            *out_cp = ((uint32_t)(b0 & 0x0Fu) << 12) | ((uint32_t)(b1 & 0x3Fu) << 6) | (uint32_t)(b2 & 0x3Fu);
            return 3;
        }
    } else if ((b0 & 0xF8u) == 0xF0u && pos + 3 < len) {
        unsigned char b1 = (unsigned char)s[pos + 1];
        unsigned char b2 = (unsigned char)s[pos + 2];
        unsigned char b3 = (unsigned char)s[pos + 3];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u && (b3 & 0xC0u) == 0x80u) {
            *out_cp = ((uint32_t)(b0 & 0x07u) << 18) | ((uint32_t)(b1 & 0x3Fu) << 12) |
                      ((uint32_t)(b2 & 0x3Fu) << 6) | (uint32_t)(b3 & 0x3Fu);
            return 4;
        }
    }
    *out_cp = b0;
    return 1;
}

static bool lp_lb_is_space_or_ctrl(uint32_t cp) {
    return cp <= 0x20u || cp == 0x7Fu || cp == 0x200Bu || cp == 0x2060u || cp == 0xFEFFu;
}

static bool lp_lb_is_combining_or_joiner(uint32_t cp) {
    return (cp >= 0x0300u && cp <= 0x036Fu) ||
           (cp >= 0x1AB0u && cp <= 0x1AFFu) ||
           (cp >= 0x1DC0u && cp <= 0x1DFFu) ||
           (cp >= 0x20D0u && cp <= 0x20FFu) ||
           (cp >= 0xFE00u && cp <= 0xFE0Fu) ||
           (cp >= 0xFE20u && cp <= 0xFE2Fu) ||
           (cp >= 0xE0100u && cp <= 0xE01EFu) ||
           (cp >= 0x1F3FBu && cp <= 0x1F3FFu) ||
           cp == 0x200Du || cp == 0x3099u || cp == 0x309Au;
}

static bool lp_lb_is_small_kana_or_prolonged(uint32_t cp) {
    switch (cp) {
        case 0x3041u: case 0x3043u: case 0x3045u: case 0x3047u: case 0x3049u:
        case 0x3063u: case 0x3083u: case 0x3085u: case 0x3087u: case 0x308Eu:
        case 0x3095u: case 0x3096u:
        case 0x30A1u: case 0x30A3u: case 0x30A5u: case 0x30A7u: case 0x30A9u:
        case 0x30C3u: case 0x30E3u: case 0x30E5u: case 0x30E7u: case 0x30EEu:
        case 0x30F5u: case 0x30F6u:
        case 0x30FCu: case 0xFF70u:
            return true;
        default:
            return (cp >= 0x31F0u && cp <= 0x31FFu) || (cp >= 0xFF67u && cp <= 0xFF6Fu);
    }
}

static bool lp_lb_is_cjk_hyphen(uint32_t cp) {
    return cp == 0x2010u || cp == 0x2013u || cp == 0x301Cu || cp == 0x30A0u;
}

static bool lp_lb_is_iteration_mark(uint32_t cp) {
    return cp == 0x3005u || cp == 0x303Bu || cp == 0x309Du || cp == 0x309Eu || cp == 0x30FDu || cp == 0x30FEu;
}

static bool lp_lb_is_centered_punct(uint32_t cp) {
    return cp == 0x30FBu || cp == 0xFF1Au || cp == 0xFF1Bu || cp == 0xFF01u || cp == 0xFF1Fu ||
           cp == 0x203Cu || cp == 0x2047u || cp == 0x2048u || cp == 0x2049u || cp == 0xFF65u;
}

static bool lp_lb_is_inseparable(uint32_t cp) {
    return cp == 0x2025u || cp == 0x2026u;
}

static bool lp_lb_is_postfix(uint32_t cp) {
    return cp == 0x0025u || cp == 0x00A2u || cp == 0x00B0u || cp == 0x2032u || cp == 0x2033u ||
           cp == 0x2103u || cp == 0xFF05u || cp == 0xFFE0u;
}

static bool lp_lb_is_prefix(uint32_t cp) {
    return cp == 0x0024u || cp == 0x00A3u || cp == 0x00A5u || cp == 0x20ACu || cp == 0x2116u ||
           cp == 0xFF04u || cp == 0xFFE1u || cp == 0xFFE5u;
}

static void lp_lb_emit_bytes(char *out, size_t out_cap, size_t *req, const char *src, size_t n) {
    for (size_t k = 0; k < n; k++) {
        if (out && *req + 1 < out_cap) out[*req] = src[k];
        (*req)++;
    }
}

size_t lp_text_prepare_line_break(const char *utf8,
                                  size_t len,
                                  uint8_t line_break_mode,
                                  char *out,
                                  size_t out_cap) {
    if (!utf8 || len == 0) {
        if (out && out_cap > 0) out[0] = '\0';
        return 0;
    }
    if (line_break_mode == LP_LINE_BREAK_MODE_AUTO || line_break_mode > LP_LINE_BREAK_MODE_ANYWHERE) {
        if (out && out_cap > 0) {
            size_t n = len < out_cap - 1 ? len : out_cap - 1;
            memcpy(out, utf8, n);
            out[n] = '\0';
        }
        return len;
    }

    static const char kZwsp[3] = { (char)0xE2, (char)0x80, (char)0x8B }; /* U+200B */
    static const char kWj[3]   = { (char)0xE2, (char)0x81, (char)0xA0 }; /* U+2060 */

    size_t req = 0;
    size_t pos = 0;
    bool has_prev = false;
    uint32_t prev_cp = 0;

    while (pos < len) {
        uint32_t cp = 0;
        size_t clen = lp_lb_decode_utf8(utf8, len, pos, &cp);

        if (line_break_mode == LP_LINE_BREAK_MODE_ANYWHERE && (cp == 0x2060u || cp == 0xFEFFu)) {
            pos += clen;
            continue;
        }

        if (has_prev && !lp_lb_is_combining_or_joiner(cp) && prev_cp != 0x200Du) {
            bool prev_vis = !lp_lb_is_space_or_ctrl(prev_cp);
            bool cur_vis  = !lp_lb_is_space_or_ctrl(cp);
            if (line_break_mode == LP_LINE_BREAK_MODE_ANYWHERE) {
                if (prev_vis && cur_vis) {
                    lp_lb_emit_bytes(out, out_cap, &req, kZwsp, 3);
                }
            } else if (prev_vis && cur_vis) {
                bool is_sk_hy = lp_lb_is_small_kana_or_prolonged(cp) || lp_lb_is_cjk_hyphen(cp);
                bool is_strict_no_before = lp_lb_is_iteration_mark(cp) || lp_lb_is_centered_punct(cp) ||
                                           lp_lb_is_inseparable(cp) || lp_lb_is_postfix(cp);
                bool is_after_prefix = lp_lb_is_prefix(prev_cp);

                if (line_break_mode == LP_LINE_BREAK_MODE_LOOSE) {
                    if (is_sk_hy || is_strict_no_before || is_after_prefix) {
                        lp_lb_emit_bytes(out, out_cap, &req, kZwsp, 3);
                    }
                } else if (line_break_mode == LP_LINE_BREAK_MODE_NORMAL) {
                    if (is_strict_no_before || is_after_prefix) {
                        lp_lb_emit_bytes(out, out_cap, &req, kWj, 3);
                    } else if (is_sk_hy) {
                        lp_lb_emit_bytes(out, out_cap, &req, kZwsp, 3);
                    }
                } else if (line_break_mode == LP_LINE_BREAK_MODE_STRICT) {
                    if (is_sk_hy || is_strict_no_before || is_after_prefix) {
                        lp_lb_emit_bytes(out, out_cap, &req, kWj, 3);
                    }
                }
            }
        }

        lp_lb_emit_bytes(out, out_cap, &req, utf8 + pos, clen);
        prev_cp = cp;
        has_prev = true;
        pos += clen;
    }

    if (out && out_cap > 0) out[req < out_cap ? req : out_cap - 1] = '\0';
    return req;
}

void lp_multicol_resolve(int32_t spec_count,
                         float spec_width,
                         bool has_spec_width,
                         float avail_width,
                         float col_gap,
                         bool gap_is_normal,
                         float font_size_px,
                         LpMulticolGeometry *out) {
    if (!out) return;
    memset(out, 0, sizeof(*out));
    bool has_count = (spec_count >= 1);
    bool has_width = (has_spec_width && isfinite(spec_width) && spec_width >= 0.0f);
    if (!has_count && !has_width) {
        out->is_multicol = false;
        out->col_count = 1;
        out->col_width = isfinite(avail_width) && avail_width > 0.0f ? avail_width : 0.0f;
        out->col_gap = 0.0f;
        return;
    }

    out->is_multicol = true;
    float W = (isfinite(avail_width) && avail_width > 0.0f) ? avail_width : 0.0f;
    float G = gap_is_normal
        ? ((isfinite(font_size_px) && font_size_px > 0.0f) ? font_size_px : 16.0f)
        : ((isfinite(col_gap) && col_gap >= 0.0f) ? col_gap : 0.0f);
    out->col_gap = G;

    /* CSS Multicol Level 1 §3.4 pseudo-algorithm */
    int32_t N = 1;
    if (!has_width && has_count) {
        N = spec_count;
    } else if (has_width && !has_count) {
        float cw_eff = spec_width > 1e-3f ? spec_width : 1.0f;
        float raw = floorf((W + G) / (cw_eff + G));
        N = raw >= 1.0f ? (int32_t)raw : 1;
    } else {
        float cw_eff = spec_width > 1e-3f ? spec_width : 1.0f;
        float raw = floorf((W + G) / (cw_eff + G));
        int32_t max_n = raw >= 1.0f ? (int32_t)raw : 1;
        N = spec_count < max_n ? spec_count : max_n;
        if (N < 1) N = 1;
    }

    float col_w = (W - (float)(N - 1) * G) / (float)N;
    if (!isfinite(col_w) || col_w < 0.0f) col_w = 0.0f;
    out->col_count = N;
    out->col_width = col_w;
}

void lp_float_tracker_init(LpFloatTracker *ft) {
    if (!ft) return;
    ft->count = 0;
    ft->last_top = 0.0f;
}

static void lp_float_band_bounds_ex(const LpFloatTracker *ft,
                                    float y,
                                    float h,
                                    float cw,
                                    bool use_shapes,
                                    float *out_left,
                                    float *out_right) {
    float left = 0.0f;
    float right = cw > 0.0f ? cw : 0.0f;
    if (ft && ft->count > 0) {
        float band_y1 = y + (h > 1e-4f ? h : 1e-4f);
        for (size_t i = 0; i < ft->count; i++) {
            const LpFloatRect *r = &ft->items[i];
            /* Overlap in Y: [r->y0, r->y1) intersects [y, band_y1) */
            if (r->y1 <= y + 1e-4f || r->y0 >= band_y1 - 1e-4f) continue;
            if (use_shapes && r->shape && r->shape_fn) {
                float sx0 = 0.0f, sx1 = 0.0f;
                if (!r->shape_fn(r->shape, y - r->y0, band_y1 - r->y0, &sx0, &sx1)) {
                    continue;
                }
                if (!r->is_right) {
                    float rx = r->x0 + sx1;
                    if (rx > left) left = rx;
                } else {
                    float lx = r->x0 + sx0;
                    if (lx < right) right = lx;
                }
            } else {
                if (!r->is_right) {
                    if (r->x1 > left) left = r->x1;
                } else {
                    if (r->x0 < right) right = r->x0;
                }
            }
        }
    }
    if (left > right) left = right;
    if (out_left) *out_left = left;
    if (out_right) *out_right = right;
}

void lp_float_band_bounds(const LpFloatTracker *ft,
                          float y,
                          float h,
                          float cw,
                          float *out_left,
                          float *out_right) {
    lp_float_band_bounds_ex(ft, y, h, cw, true, out_left, out_right);
}

void lp_float_band_bounds_boxes(const LpFloatTracker *ft,
                                float y,
                                float h,
                                float cw,
                                float *out_left,
                                float *out_right) {
    lp_float_band_bounds_ex(ft, y, h, cw, false, out_left, out_right);
}

bool lp_float_has_active_below(const LpFloatTracker *ft, float y) {
    if (!ft || ft->count == 0) return false;
    for (size_t i = 0; i < ft->count; i++) {
        if (ft->items[i].y1 > y + 1e-4f) return true;
    }
    return false;
}

void lp_float_place(LpFloatTracker *ft,
                    bool is_right,
                    float w,
                    float h,
                    float min_y,
                    float cw,
                    float *out_x,
                    float *out_y) {
    if (!ft) {
        if (out_x) *out_x = is_right ? fmaxf(0.0f, cw - w) : 0.0f;
        if (out_y) *out_y = min_y;
        return;
    }
    float y = min_y > ft->last_top ? min_y : ft->last_top;
    float eff_h = h > 0.0f ? h : 0.0f;

    /* Step down to the lowest conflicting float's bottom edge until the float fits horizontally
     * or no floats overlap this Y band. Per CSS Shapes 1, float-to-float placement uses margin boxes. */
    for (size_t iter = 0; iter <= ft->count; iter++) {
        float l = 0.0f, r = cw;
        lp_float_band_bounds_boxes(ft, y, eff_h, cw, &l, &r);
        bool any_overlap = (l > 1e-4f) || (r < cw - 1e-4f);
        if (!any_overlap || (r - l) + 1e-3f >= w) {
            float x = is_right ? (r - w) : l;
            if (ft->count < LP_FLOAT_TRACKER_MAX) {
                LpFloatRect *slot = &ft->items[ft->count++];
                slot->x0 = x;
                slot->y0 = y;
                slot->x1 = x + w;
                slot->y1 = y + eff_h;
                slot->is_right = is_right;
                slot->shape_borrowed = false;
                slot->shape = NULL;
                slot->shape_fn = NULL;
            }
            if (y > ft->last_top) ft->last_top = y;
            if (out_x) *out_x = x;
            if (out_y) *out_y = y;
            return;
        }
        /* Advance y to the earliest bottom edge strictly greater than y among overlapping floats */
        float next_y = 1e30f;
        float band_y1 = y + (eff_h > 1e-4f ? eff_h : 1e-4f);
        for (size_t i = 0; i < ft->count; i++) {
            const LpFloatRect *fr = &ft->items[i];
            if (fr->y1 <= y + 1e-4f || fr->y0 >= band_y1 - 1e-4f) continue;
            if (fr->y1 > y + 1e-4f && fr->y1 < next_y) next_y = fr->y1;
        }
        if (next_y > 1e29f) break;
        y = next_y;
    }

    float x = is_right ? (cw - w) : 0.0f;
    if (ft->count < LP_FLOAT_TRACKER_MAX) {
        LpFloatRect *slot = &ft->items[ft->count++];
        slot->x0 = x;
        slot->y0 = y;
        slot->x1 = x + w;
        slot->y1 = y + eff_h;
        slot->is_right = is_right;
        slot->shape_borrowed = false;
        slot->shape = NULL;
        slot->shape_fn = NULL;
    }
    if (y > ft->last_top) ft->last_top = y;
    if (out_x) *out_x = x;
    if (out_y) *out_y = y;
}

float lp_float_clear_y(const LpFloatTracker *ft,
                       uint8_t clear_side_mask,
                       float cur_y) {
    float y = cur_y;
    if (!ft || clear_side_mask == 0) return y;
    for (size_t i = 0; i < ft->count; i++) {
        const LpFloatRect *r = &ft->items[i];
        bool match = (!r->is_right && (clear_side_mask & LP_FLOAT_CLEAR_LEFT)) ||
                     (r->is_right && (clear_side_mask & LP_FLOAT_CLEAR_RIGHT));
        if (match && r->y1 > y) y = r->y1;
    }
    return y;
}

float lp_float_max_bottom(const LpFloatTracker *ft) {
    float m = 0.0f;
    if (!ft) return 0.0f;
    for (size_t i = 0; i < ft->count; i++) {
        if (ft->items[i].y1 > m) m = ft->items[i].y1;
    }
    return m;
}
