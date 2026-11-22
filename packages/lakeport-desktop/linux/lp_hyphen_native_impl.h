/*
 * Lakeport Native — Pure C11 Multi-Locale Liang/TeX Hyphenation, RFC 4647
 * :lang() Matcher, CSS unicode-bidi Control Wrapper & font-size-adjust Math.
 * Included from lp_native_pure.c.
 */
#include "lp_hyphen_native.h"
#include "lp_hyphen_tables_impl.h"

#include <math.h>
#include <string.h>

/* ==============================================================================================
 * 1. RFC 4647 Extended Filtering for CSS Selectors Level 4 `:lang()`
 * ============================================================================================== */

static inline char lp_hyph_ascii_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c + ('a' - 'A')) : c;
}

static size_t lp_lang_split_subtags(const char *s,
                                    const char *starts[16],
                                    size_t lens[16]) {
    if (!s || !s[0]) return 0;
    size_t count = 0;
    const char *p = s;
    while (*p && count < 16) {
        while (*p == ' ' || *p == '\t' || *p == '-' || *p == '_') p++;
        if (!*p) break;
        const char *st = p;
        while (*p && *p != '-' && *p != '_' && *p != ' ' && *p != '\t') p++;
        size_t l = (size_t)(p - st);
        if (l > 0) {
            starts[count] = st;
            lens[count] = l;
            count++;
        }
    }
    return count;
}

static bool lp_lang_subtag_eq(const char *a, size_t alen, const char *b, size_t blen) {
    if (alen != blen) return false;
    for (size_t i = 0; i < alen; i++) {
        if (lp_hyph_ascii_lower(a[i]) != lp_hyph_ascii_lower(b[i])) return false;
    }
    return true;
}

bool lp_lang_matches_range(const char *lang, const char *range) {
    if (!lang || !lang[0] || !range || !range[0]) return false;
    const char *l_st[16], *r_st[16];
    size_t l_len[16], r_len[16];
    size_t ln = lp_lang_split_subtags(lang, l_st, l_len);
    size_t rn = lp_lang_split_subtags(range, r_st, r_len);
    if (ln == 0 || rn == 0) return false;

    /* RFC 4647 §3.3.2 step 2: primary subtag must match or be "*" */
    bool r0_wild = (r_len[0] == 1 && r_st[0][0] == '*');
    if (!r0_wild && !lp_lang_subtag_eq(r_st[0], r_len[0], l_st[0], l_len[0])) {
        return false;
    }
    size_t ri = 1;
    size_t li = 1;
    while (ri < rn) {
        if (r_len[ri] == 1 && r_st[ri][0] == '*') {
            ri++;
            continue;
        }
        if (li >= ln) return false;
        if (lp_lang_subtag_eq(r_st[ri], r_len[ri], l_st[li], l_len[li])) {
            ri++;
            li++;
            continue;
        }
        /* RFC 4647 §3.3.2 step 3.4: cannot skip a singleton subtag */
        if (l_len[li] == 1) return false;
        li++;
    }
    return true;
}

/* ==============================================================================================
 * 2. Locale Canonicalization & UTF-8 Case Folding
 * ============================================================================================== */

static const LpHyphLocaleDesc *lp_hyph_find_locale(const char *lang) {
    if (!lang || !lang[0]) return NULL;
    const char *st[16];
    size_t len[16];
    size_t n = lp_lang_split_subtags(lang, st, len);
    if (n == 0) return NULL;

    char prim[8];
    size_t plen = len[0] < 7 ? len[0] : 7;
    for (size_t i = 0; i < plen; i++) prim[i] = lp_hyph_ascii_lower(st[0][i]);
    prim[plen] = '\0';

    /* Alias map for BCP 47 macrolanguages & regional codes */
    const char *canon = prim;
    if (strcmp(prim, "no") == 0 || strcmp(prim, "nn") == 0 || strcmp(prim, "nob") == 0 || strcmp(prim, "nno") == 0) {
        canon = "nb";
    } else if (strcmp(prim, "eng") == 0) {
        canon = "en";
    } else if (strcmp(prim, "deu") == 0 || strcmp(prim, "ger") == 0 || strcmp(prim, "gsw") == 0) {
        canon = "de";
    } else if (strcmp(prim, "fra") == 0 || strcmp(prim, "fre") == 0) {
        canon = "fr";
    } else if (strcmp(prim, "spa") == 0) {
        canon = "es";
    } else if (strcmp(prim, "ita") == 0) {
        canon = "it";
    } else if (strcmp(prim, "por") == 0) {
        canon = "pt";
    } else if (strcmp(prim, "nld") == 0 || strcmp(prim, "dut") == 0) {
        canon = "nl";
    } else if (strcmp(prim, "swe") == 0) {
        canon = "sv";
    } else if (strcmp(prim, "dan") == 0) {
        canon = "da";
    } else if (strcmp(prim, "pol") == 0) {
        canon = "pl";
    } else if (strcmp(prim, "fin") == 0) {
        canon = "fi";
    }

    for (uint32_t i = 0; i < LP_HYPH_LOCALE_COUNT; i++) {
        if (strcmp(lp_hyph_locales[i].code, canon) == 0) {
            return &lp_hyph_locales[i];
        }
    }
    return NULL;
}

const char *lp_hyphen_locale_canonical(const char *lang) {
    const LpHyphLocaleDesc *d = lp_hyph_find_locale(lang);
    return d ? d->code : NULL;
}

static size_t lp_hyph_decode_utf8(const char *s, size_t len, size_t pos, uint32_t *out_cp) {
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
    }
    if ((b0 & 0xF0u) == 0xE0u && pos + 2 < len) {
        unsigned char b1 = (unsigned char)s[pos + 1];
        unsigned char b2 = (unsigned char)s[pos + 2];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
            *out_cp = ((uint32_t)(b0 & 0x0Fu) << 12) | ((uint32_t)(b1 & 0x3Fu) << 6) | (uint32_t)(b2 & 0x3Fu);
            return 3;
        }
    }
    if ((b0 & 0xF8u) == 0xF0u && pos + 3 < len) {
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

static size_t lp_hyph_encode_utf8(uint32_t cp, uint8_t out[4]) {
    if (cp < 0x80u) {
        out[0] = (uint8_t)cp;
        return 1;
    }
    if (cp < 0x800u) {
        out[0] = (uint8_t)(0xC0u | (cp >> 6));
        out[1] = (uint8_t)(0x80u | (cp & 0x3Fu));
        return 2;
    }
    if (cp < 0x10000u) {
        out[0] = (uint8_t)(0xE0u | (cp >> 12));
        out[1] = (uint8_t)(0x80u | ((cp >> 6) & 0x3Fu));
        out[2] = (uint8_t)(0x80u | (cp & 0x3Fu));
        return 3;
    }
    out[0] = (uint8_t)(0xF0u | (cp >> 18));
    out[1] = (uint8_t)(0x80u | ((cp >> 12) & 0x3Fu));
    out[2] = (uint8_t)(0x80u | ((cp >> 6) & 0x3Fu));
    out[3] = (uint8_t)(0x80u | (cp & 0x3Fu));
    return 4;
}

static bool lp_hyph_is_letter(uint32_t cp) {
    if ((cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z')) return true;
    /* Latin-1 Supplement letters (exclude U+00D7 multiply and U+00F7 divide) */
    if (cp >= 0x00C0u && cp <= 0x00FFu && cp != 0x00D7u && cp != 0x00F7u) return true;
    /* Latin Extended-A (Polish, Czech, French oe, etc.) & Extended-B letters */
    if (cp >= 0x0100u && cp <= 0x024Fu) return true;
    /* German capital sharp S U+1E9E */
    if (cp == 0x1E9Eu) return true;
    return false;
}

static uint32_t lp_hyph_to_lower(uint32_t cp) {
    if (cp >= 'A' && cp <= 'Z') return cp + ('a' - 'A');
    /* Latin-1 Supplement uppercase */
    if ((cp >= 0x00C0u && cp <= 0x00D6u) || (cp >= 0x00D8u && cp <= 0x00DEu)) return cp + 0x20u;
    /* German capital sharp S -> small sharp s */
    if (cp == 0x1E9Eu) return 0x00DFu;
    /* Latin Extended-A alternating upper/lower ranges */
    if (cp >= 0x0100u && cp <= 0x012Eu) return (cp & 1u) == 0u ? (cp + 1u) : cp;
    if (cp >= 0x0132u && cp <= 0x0136u) return (cp & 1u) == 0u ? (cp + 1u) : cp;
    if (cp >= 0x0139u && cp <= 0x0147u) return (cp & 1u) == 1u ? (cp + 1u) : cp;
    if (cp >= 0x014Au && cp <= 0x0176u) return (cp & 1u) == 0u ? (cp + 1u) : cp;
    if (cp == 0x0178u) return 0x00FFu; /* Ÿ -> ÿ */
    if (cp >= 0x0179u && cp <= 0x017Du) return (cp & 1u) == 1u ? (cp + 1u) : cp;
    return cp;
}

/* ==============================================================================================
 * 3. Liang/TeX Binary Table Lookup & Word Evaluator
 * ============================================================================================== */

static int lp_hyph_cmp_bytes(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen) {
    size_t m = alen < blen ? alen : blen;
    int r = m > 0 ? memcmp(a, b, m) : 0;
    if (r != 0) return r;
    if (alen < blen) return -1;
    if (alen > blen) return 1;
    return 0;
}

static bool lp_hyph_lookup_exception(const LpHyphLocaleDesc *loc,
                                     const uint8_t *word_utf8,
                                     size_t word_blen,
                                     uint8_t *levels,
                                     size_t cp_count) {
    if (!loc || loc->exc_count == 0 || word_blen == 0 || word_blen > 63) return false;
    uint32_t lo = loc->exc_start;
    uint32_t hi = loc->exc_start + loc->exc_count;
    while (lo < hi) {
        uint32_t mid = lo + (hi - lo) / 2u;
        const uint8_t *rec = lp_hyph_exc_blob + lp_hyph_exc_offsets[mid];
        size_t rlen = rec[0];
        int cmp = lp_hyph_cmp_bytes(rec + 1, rlen, word_utf8, word_blen);
        if (cmp == 0) {
            uint8_t bc = rec[1 + rlen];
            const uint8_t *brks = rec + 2 + rlen;
            for (uint8_t k = 0; k < bc; k++) {
                uint8_t b = brks[k];
                if (b > 0 && (size_t)b < cp_count) {
                    levels[(size_t)b + 1u] = 1u;
                }
            }
            return true;
        }
        if (cmp < 0) lo = mid + 1u;
        else hi = mid;
    }
    return false;
}

static void lp_hyph_eval_liang(const LpHyphLocaleDesc *loc,
                               const uint8_t *low_buf,
                               const uint16_t *low_cp_byte,
                               size_t cp_count,
                               uint8_t *levels) {
    /* low_buf has cp_count + 2 codepoints: '.' + word[0..cp_count-1] + '.' */
    size_t total_cps = cp_count + 2u;
    uint32_t pat_end = loc->pat_start + loc->pat_count;

    for (size_t s = 0; s < total_cps; s++) {
        uint32_t lo = loc->pat_start;
        uint32_t hi = pat_end;
        size_t bstart = low_cp_byte[s];

        for (size_t e = s + 1u; e <= total_cps; e++) {
            size_t slen = (size_t)low_cp_byte[e] - bstart;
            if (slen == 0 || slen > 63u) break;
            const uint8_t *slice = low_buf + bstart;

            /* Lower-bound binary search in [lo, hi) for slice */
            uint32_t l = lo, r = hi;
            while (l < r) {
                uint32_t mid = l + (r - l) / 2u;
                const uint8_t *rec = lp_hyph_blob + lp_hyph_offsets[mid];
                int cmp = lp_hyph_cmp_bytes(rec + 1, rec[0], slice, slen);
                if (cmp < 0) l = mid + 1u;
                else r = mid;
            }
            lo = l;
            if (lo >= hi) break;

            const uint8_t *rec = lp_hyph_blob + lp_hyph_offsets[lo];
            size_t rlen = rec[0];
            if (rlen < slen || memcmp(rec + 1, slice, slen) != 0) {
                /* Neither exact match nor prefix of any remaining pattern in [lo, hi) */
                break;
            }
            if (rlen == slen) {
                uint8_t nz = rec[1 + rlen];
                const uint8_t *pairs = rec + 2 + rlen;
                for (uint8_t k = 0; k < nz; k++) {
                    size_t p = (size_t)pairs[k * 2u];
                    uint8_t v = pairs[k * 2u + 1u];
                    if (s + p <= total_cps && v > levels[s + p]) {
                        levels[s + p] = v;
                    }
                }
                lo++;
                if (lo >= hi) break;
            }
        }
    }
}

/* ==============================================================================================
 * 4. Public Multi-Locale Hyphenation Entrypoint
 * ============================================================================================== */

size_t lp_text_prepare_hyphens_ex(const char *utf8,
                                  size_t len,
                                  uint8_t hyphens_mode,
                                  const char *lang,
                                  uint8_t min_word,
                                  uint8_t min_before,
                                  uint8_t min_after,
                                  char *out,
                                  size_t out_cap) {
    if (!utf8 || len == 0) {
        if (out && out_cap > 0) out[0] = '\0';
        return 0;
    }

    /* LP_HYPHENS_MODE_NONE (0): strip U+00AD soft hyphens */
    if (hyphens_mode == 0u) {
        size_t req = 0;
        for (size_t i = 0; i < len; ) {
            if (i + 1 < len && (unsigned char)utf8[i] == 0xC2u && (unsigned char)utf8[i + 1] == 0xADu) {
                i += 2;
                continue;
            }
            if (out && req + 1 < out_cap) out[req] = utf8[i];
            req++;
            i++;
        }
        if (out && out_cap > 0) out[req < out_cap ? req : out_cap - 1] = '\0';
        return req;
    }

    /* LP_HYPHENS_MODE_MANUAL (1), or AUTO without a supported locale (CSS Text 3 §5.4):
     * preserve input (and any explicit U+00AD) unchanged. */
    const LpHyphLocaleDesc *loc = (hyphens_mode == 2u) ? lp_hyph_find_locale(lang) : NULL;
    if (!loc) {
        if (out && out_cap > 0) {
            size_t n = len < out_cap - 1 ? len : out_cap - 1;
            memcpy(out, utf8, n);
            out[n] = '\0';
        }
        return len;
    }

    size_t eff_word   = (min_word   == 0u) ? 5u : (size_t)min_word;
    size_t eff_before = (min_before == 0u) ? (size_t)loc->leftmin  : (size_t)min_before;
    size_t eff_after  = (min_after  == 0u) ? (size_t)loc->rightmin : (size_t)min_after;

    size_t req = 0;
    size_t i = 0;
    while (i < len) {
        uint32_t cp = 0;
        size_t clen = lp_hyph_decode_utf8(utf8, len, i, &cp);
        if (!lp_hyph_is_letter(cp)) {
            for (size_t k = 0; k < clen; k++) {
                if (out && req + 1 < out_cap) out[req] = utf8[i + k];
                req++;
            }
            i += clen;
            continue;
        }

        /* Scan a contiguous alphabetic word (also noting any explicit U+00AD inside the word). */
        size_t wstart = i;
        size_t cp_count = 0;
        bool has_explicit_shy = false;
        size_t orig_cp_byte[129];
        uint8_t low_buf[320];
        uint16_t low_cp_byte[131];
        size_t low_pos = 0;
        low_cp_byte[0] = 0;
        low_buf[low_pos++] = '.';

        while (i < len) {
            uint32_t wcp = 0;
            size_t wclen = lp_hyph_decode_utf8(utf8, len, i, &wcp);
            if (wcp == 0x00ADu) {
                has_explicit_shy = true;
                i += wclen;
                continue;
            }
            if (!lp_hyph_is_letter(wcp)) break;
            if (cp_count < 128u && low_pos + 6u < sizeof(low_buf)) {
                orig_cp_byte[cp_count] = i;
                low_cp_byte[cp_count + 1u] = (uint16_t)low_pos;
                uint8_t enc[4];
                size_t elen = lp_hyph_encode_utf8(lp_hyph_to_lower(wcp), enc);
                memcpy(low_buf + low_pos, enc, elen);
                low_pos += elen;
                cp_count++;
            } else {
                /* Overlong token: fall back to verbatim copy */
                has_explicit_shy = true;
            }
            i += wclen;
        }
        size_t wend = i;
        orig_cp_byte[cp_count] = wend;
        low_cp_byte[cp_count + 1u] = (uint16_t)low_pos;
        low_buf[low_pos++] = '.';
        low_cp_byte[cp_count + 2u] = (uint16_t)low_pos;

        if (has_explicit_shy || cp_count < eff_word || cp_count < eff_before + eff_after) {
            for (size_t b = wstart; b < wend; b++) {
                if (out && req + 1 < out_cap) out[req] = utf8[b];
                req++;
            }
            continue;
        }

        uint8_t levels[132];
        memset(levels, 0, cp_count + 3u);
        size_t word_low_blen = (size_t)low_cp_byte[cp_count + 1u] - 1u;
        if (!lp_hyph_lookup_exception(loc, low_buf + 1u, word_low_blen, levels, cp_count)) {
            lp_hyph_eval_liang(loc, low_buf, low_cp_byte, cp_count, levels);
        }

        for (size_t k = 0; k < cp_count; k++) {
            size_t bs = orig_cp_byte[k];
            size_t be = orig_cp_byte[k + 1u];
            for (size_t b = bs; b < be; b++) {
                if (out && req + 1 < out_cap) out[req] = utf8[b];
                req++;
            }
            size_t next = k + 1u;
            if (next >= eff_before && (cp_count - next) >= eff_after && (levels[next + 1u] & 1u) != 0u) {
                if (out && req + 2 < out_cap) {
                    out[req]     = (char)0xC2;
                    out[req + 1] = (char)0xAD;
                }
                req += 2;
            }
        }
    }

    if (out && out_cap > 0) out[req < out_cap ? req : out_cap - 1] = '\0';
    return req;
}

/* ==============================================================================================
 * 5. CSS Writing Modes Level 3 `unicode-bidi` Control Wrapper
 * ============================================================================================== */

size_t lp_text_prepare_bidi(const char *utf8,
                            size_t len,
                            bool direction_rtl,
                            uint8_t unicode_bidi,
                            char *out,
                            size_t out_cap) {
    if (!utf8) len = 0;
    uint8_t pre[6];
    size_t pre_len = 0;
    uint8_t suf[6];
    size_t suf_len = 0;

    switch (unicode_bidi) {
        case LP_UBIDI_MODE_EMBED:
            /* LRE U+202A / RLE U+202B ... PDF U+202C */
            pre[0] = 0xE2; pre[1] = 0x80; pre[2] = direction_rtl ? 0xAB : 0xAA; pre_len = 3;
            suf[0] = 0xE2; suf[1] = 0x80; suf[2] = 0xAC; suf_len = 3;
            break;
        case LP_UBIDI_MODE_ISOLATE:
            /* LRI U+2066 / RLI U+2067 ... PDI U+2069 */
            pre[0] = 0xE2; pre[1] = 0x81; pre[2] = direction_rtl ? 0xA7 : 0xA6; pre_len = 3;
            suf[0] = 0xE2; suf[1] = 0x81; suf[2] = 0xA9; suf_len = 3;
            break;
        case LP_UBIDI_MODE_BIDI_OVERRIDE:
            /* LRO U+202D / RLO U+202E ... PDF U+202C */
            pre[0] = 0xE2; pre[1] = 0x80; pre[2] = direction_rtl ? 0xAE : 0xAD; pre_len = 3;
            suf[0] = 0xE2; suf[1] = 0x80; suf[2] = 0xAC; suf_len = 3;
            break;
        case LP_UBIDI_MODE_ISOLATE_OVERRIDE:
            /* FSI U+2068 + LRO/RLO ... PDF + PDI U+2069 */
            pre[0] = 0xE2; pre[1] = 0x81; pre[2] = 0xA8;
            pre[3] = 0xE2; pre[4] = 0x80; pre[5] = direction_rtl ? 0xAE : 0xAD; pre_len = 6;
            suf[0] = 0xE2; suf[1] = 0x80; suf[2] = 0xAC;
            suf[3] = 0xE2; suf[4] = 0x81; suf[5] = 0xA9; suf_len = 6;
            break;
        case LP_UBIDI_MODE_PLAINTEXT:
            /* FSI U+2068 ... PDI U+2069 */
            pre[0] = 0xE2; pre[1] = 0x81; pre[2] = 0xA8; pre_len = 3;
            suf[0] = 0xE2; suf[1] = 0x81; suf[2] = 0xA9; suf_len = 3;
            break;
        case LP_UBIDI_MODE_NORMAL:
        default:
            break;
    }

    size_t req = pre_len + len + suf_len;
    if (out && out_cap > 0) {
        size_t pos = 0;
        for (size_t k = 0; k < pre_len && pos + 1 < out_cap; k++) out[pos++] = (char)pre[k];
        for (size_t k = 0; k < len && pos + 1 < out_cap; k++) out[pos++] = utf8[k];
        for (size_t k = 0; k < suf_len && pos + 1 < out_cap; k++) out[pos++] = (char)suf[k];
        out[pos] = '\0';
    }
    return req;
}

/* ==============================================================================================
 * 6. CSS Fonts Level 5 `font-size-adjust` Scale Helper
 * ============================================================================================== */

float lp_font_size_adjust_scale(float target_aspect, float actual_aspect) {
    if (!isfinite(target_aspect) || !isfinite(actual_aspect)) return 1.0f;
    if (target_aspect <= 0.0f || actual_aspect <= 0.0f) return 1.0f;
    float s = target_aspect / actual_aspect;
    if (!isfinite(s)) return 1.0f;
    if (s < 0.1f) s = 0.1f;
    if (s > 10.0f) s = 10.0f;
    return s;
}
