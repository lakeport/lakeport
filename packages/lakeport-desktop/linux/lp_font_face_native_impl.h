/*
 * Lakeport CSS Fonts Level 4 — Pure-C11 @font-face implementation
 * Included by lp_native_pure.c (single shared compilation unit across all 4 native targets).
 */
#include "lp_font_face_native.h"

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int ff_tolower(unsigned char c) {
    return (c >= 'A' && c <= 'Z') ? (int)(c - 'A' + 'a') : (int)c;
}

static bool ff_streq_ci(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (ff_tolower((unsigned char)*a) != ff_tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    return *a == '\0' && *b == '\0';
}

static bool ff_starts_ci(const char *s, const char *prefix) {
    if (!s || !prefix) return false;
    while (*prefix) {
        if (!*s || ff_tolower((unsigned char)*s) != ff_tolower((unsigned char)*prefix)) return false;
        s++;
        prefix++;
    }
    return true;
}

static const char *ff_skip_ws(const char *p) {
    while (p && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f')) p++;
    return p;
}

static char *ff_strdup_n(const char *s, size_t n) {
    char *out = (char *)malloc(n + 1);
    if (!out) return NULL;
    if (n > 0) memcpy(out, s, n);
    out[n] = '\0';
    return out;
}

static int ff_hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
    if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
    return -1;
}

static size_t ff_encode_utf8(uint32_t cp, char out[4]) {
    if (cp == 0 || cp > 0x10FFFFu || (cp >= 0xD800u && cp <= 0xDFFFu)) cp = 0xFFFDu;
    if (cp <= 0x7Fu) {
        out[0] = (char)cp;
        return 1;
    } else if (cp <= 0x7FFu) {
        out[0] = (char)(0xC0u | (cp >> 6));
        out[1] = (char)(0x80u | (cp & 0x3Fu));
        return 2;
    } else if (cp <= 0xFFFFu) {
        out[0] = (char)(0xE0u | (cp >> 12));
        out[1] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[2] = (char)(0x80u | (cp & 0x3Fu));
        return 3;
    } else {
        out[0] = (char)(0xF0u | (cp >> 18));
        out[1] = (char)(0x80u | ((cp >> 12) & 0x3Fu));
        out[2] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[3] = (char)(0x80u | (cp & 0x3Fu));
        return 4;
    }
}

static bool ff_read_css_string(const char **pp, char **out_str) {
    const char *p = ff_skip_ws(*pp);
    if (*p != '"' && *p != '\'') return false;
    char quote = *p++;
    size_t cap = 64, len = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) return false;
    while (*p && *p != quote) {
        if (*p == '\\') {
            p++;
            if (!*p) { free(buf); return false; }
            if (*p == '\n' || *p == '\f') { p++; continue; }
            if (*p == '\r') { p++; if (*p == '\n') p++; continue; }
            int hv = ff_hex_val(*p);
            if (hv >= 0) {
                uint32_t cp = 0;
                int digits = 0;
                while (*p && digits < 6 && (hv = ff_hex_val(*p)) >= 0) {
                    cp = (cp << 4) | (uint32_t)hv;
                    p++;
                    digits++;
                }
                if (*p == '\r' && p[1] == '\n') p += 2;
                else if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f') p++;
                char u[4];
                size_t ul = ff_encode_utf8(cp, u);
                if (len + ul + 1 > cap) {
                    size_t ncap = cap * 2 + ul + 8;
                    char *nb = (char *)realloc(buf, ncap);
                    if (!nb) { free(buf); return false; }
                    buf = nb; cap = ncap;
                }
                memcpy(buf + len, u, ul);
                len += ul;
                continue;
            }
        }
        if (len + 2 > cap) {
            size_t ncap = cap * 2 + 16;
            char *nb = (char *)realloc(buf, ncap);
            if (!nb) { free(buf); return false; }
            buf = nb; cap = ncap;
        }
        buf[len++] = *p++;
    }
    if (*p != quote) { free(buf); return false; }
    p++;
    buf[len] = '\0';
    *pp = p;
    *out_str = buf;
    return true;
}

static bool ff_is_generic_or_css_wide(const char *s) {
    static const char *const kw[] = {
        "initial", "inherit", "unset", "revert", "revert-layer", "default",
        "serif", "sans-serif", "monospace", "cursive", "fantasy",
        "system-ui", "ui-serif", "ui-sans-serif", "ui-monospace", "ui-rounded",
        "math", "fangsong", "emoji", NULL
    };
    for (int i = 0; kw[i]; i++) {
        if (ff_streq_ci(s, kw[i])) return true;
    }
    return false;
}

static bool ff_parse_family_name(const char *val, char **out_name, bool reject_generic_unquoted) {
    const char *p = ff_skip_ws(val);
    if (!*p) return false;
    if (*p == '"' || *p == '\'') {
        char *s = NULL;
        if (!ff_read_css_string(&p, &s)) return false;
        p = ff_skip_ws(p);
        if (*p != '\0' || !s[0]) { free(s); return false; }
        *out_name = s;
        return true;
    }
    /* Unquoted <custom-ident>+ (no commas, no quotes, no parens) */
    size_t cap = strlen(p) + 4, len = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) return false;
    bool prev_ws = false;
    int words = 0;
    while (*p) {
        if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f') {
            prev_ws = true;
            p++;
            continue;
        }
        if (*p == ',' || *p == '"' || *p == '\'' || *p == '(' || *p == ')' || *p == ';' || *p == '{' || *p == '}') {
            free(buf);
            return false;
        }
        if (prev_ws && len > 0) {
            buf[len++] = ' ';
            words++;
        }
        if (len == 0) words = 1;
        prev_ws = false;
        if (*p == '\\' && p[1]) {
            p++;
            int hv = ff_hex_val(*p);
            if (hv >= 0) {
                uint32_t cp = 0; int digits = 0;
                while (*p && digits < 6 && (hv = ff_hex_val(*p)) >= 0) { cp = (cp << 4) | (uint32_t)hv; p++; digits++; }
                if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f') p++;
                char u[4]; size_t ul = ff_encode_utf8(cp, u);
                if (len + ul + 1 > cap) {
                    size_t ncap = cap * 2 + ul + 8;
                    char *nb = (char *)realloc(buf, ncap);
                    if (!nb) { free(buf); return false; }
                    buf = nb; cap = ncap;
                }
                memcpy(buf + len, u, ul); len += ul;
                continue;
            }
        }
        if (len + 2 > cap) {
            size_t ncap = cap * 2 + 16;
            char *nb = (char *)realloc(buf, ncap);
            if (!nb) { free(buf); return false; }
            buf = nb; cap = ncap;
        }
        buf[len++] = *p++;
    }
    buf[len] = '\0';
    if (len == 0) { free(buf); return false; }
    if (reject_generic_unquoted && words == 1 && ff_is_generic_or_css_wide(buf)) {
        free(buf);
        return false;
    }
    *out_name = buf;
    return true;
}

static bool ff_parse_number(const char **pp, float *out) {
    const char *p = ff_skip_ws(*pp);
    char *end = NULL;
    double v = strtod(p, &end);
    if (end == p || !isfinite(v)) return false;
    *out = (float)v;
    *pp = end;
    return true;
}

static bool ff_parse_percentage(const char **pp, float *out_pct) {
    const char *p = ff_skip_ws(*pp);
    float v = 0.0f;
    if (!ff_parse_number(&p, &v)) return false;
    if (*p != '%') return false;
    p++;
    *out_pct = v;
    *pp = p;
    return true;
}

static bool ff_parse_angle_deg(const char **pp, float *out_deg) {
    const char *p = ff_skip_ws(*pp);
    float v = 0.0f;
    if (!ff_parse_number(&p, &v)) return false;
    if (ff_starts_ci(p, "deg") && !isalpha((unsigned char)p[3])) { *out_deg = v; *pp = p + 3; return true; }
    if (ff_starts_ci(p, "rad") && !isalpha((unsigned char)p[3])) { *out_deg = v * (180.0f / 3.14159265358979323846f); *pp = p + 3; return true; }
    if (ff_starts_ci(p, "grad") && !isalpha((unsigned char)p[4])) { *out_deg = v * 0.9f; *pp = p + 4; return true; }
    if (ff_starts_ci(p, "turn") && !isalpha((unsigned char)p[4])) { *out_deg = v * 360.0f; *pp = p + 4; return true; }
    return false;
}

static bool ff_parse_weight_token(const char **pp, float *out_w) {
    const char *p = ff_skip_ws(*pp);
    if (ff_starts_ci(p, "normal") && !isalnum((unsigned char)p[6]) && p[6] != '-') {
        *out_w = 400.0f; *pp = p + 6; return true;
    }
    if (ff_starts_ci(p, "bold") && !isalnum((unsigned char)p[4]) && p[4] != '-') {
        *out_w = 700.0f; *pp = p + 4; return true;
    }
    float v = 0.0f;
    if (!ff_parse_number(&p, &v)) return false;
    if (*p != '\0' && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r' && *p != '\f') return false;
    if (v < 1.0f || v > 1000.0f) return false;
    *out_w = v;
    *pp = p;
    return true;
}

static bool ff_parse_stretch_token(const char **pp, float *out_pct) {
    const char *p = ff_skip_ws(*pp);
    static const struct { const char *kw; float pct; } kws[] = {
        {"ultra-condensed", 50.0f}, {"extra-condensed", 62.5f}, {"semi-condensed", 87.5f},
        {"condensed", 75.0f}, {"normal", 100.0f}, {"semi-expanded", 112.5f},
        {"extra-expanded", 150.0f}, {"ultra-expanded", 200.0f}, {"expanded", 125.0f}
    };
    for (size_t i = 0; i < sizeof(kws) / sizeof(kws[0]); i++) {
        size_t kl = strlen(kws[i].kw);
        if (ff_starts_ci(p, kws[i].kw) && !isalnum((unsigned char)p[kl]) && p[kl] != '-') {
            *out_pct = kws[i].pct;
            *pp = p + kl;
            return true;
        }
    }
    float v = 0.0f;
    if (!ff_parse_percentage(&p, &v) || v < 0.0f) return false;
    *out_pct = v;
    *pp = p;
    return true;
}

static LpFontFormat ff_parse_format_token(const char *tok) {
    if (ff_streq_ci(tok, "truetype") || ff_streq_ci(tok, "ttf")) return LP_FONT_FMT_TTF;
    if (ff_streq_ci(tok, "opentype") || ff_streq_ci(tok, "otf")) return LP_FONT_FMT_OTF;
    if (ff_streq_ci(tok, "collection") || ff_streq_ci(tok, "ttc")) return LP_FONT_FMT_TTC;
    if (ff_streq_ci(tok, "woff")) return LP_FONT_FMT_WOFF;
    if (ff_streq_ci(tok, "woff2")) return LP_FONT_FMT_WOFF2;
    return LP_FONT_FMT_UNSUPPORTED;
}

static bool ff_tech_supported(const char *tok) {
    return ff_streq_ci(tok, "features-opentype") ||
           ff_streq_ci(tok, "features-aat") ||
           ff_streq_ci(tok, "variations");
}

static bool ff_parse_src(const char *val, LpFontFaceSrcItem **out_items, uint8_t *out_count) {
    LpFontFaceSrcItem items[LP_FONT_FACE_MAX_SRCS];
    memset(items, 0, sizeof(items));
    uint8_t count = 0;
    const char *p = ff_skip_ws(val);
    if (!*p) return false;
    bool ok = true;
    while (*p) {
        p = ff_skip_ws(p);
        if (!*p) { ok = false; break; }
        LpFontFaceSrcItem cur;
        memset(&cur, 0, sizeof(cur));
        if (ff_starts_ci(p, "local(")) {
            p += 6;
            const char *start = p;
            int depth = 1;
            char q = 0;
            while (*p && depth > 0) {
                if (q) {
                    if (*p == '\\' && p[1]) { p += 2; continue; }
                    if (*p == q) q = 0;
                    p++;
                    continue;
                }
                if (*p == '"' || *p == '\'') { q = *p++; continue; }
                if (*p == '(') depth++;
                else if (*p == ')') depth--;
                if (depth > 0) p++;
            }
            if (depth != 0) { ok = false; break; }
            char *inner = ff_strdup_n(start, (size_t)(p - start));
            p++; /* skip ')' */
            if (!inner) { ok = false; break; }
            char *lname = NULL;
            bool parsed = ff_parse_family_name(inner, &lname, false);
            free(inner);
            if (!parsed) { ok = false; break; }
            cur.kind = LP_FONT_SRC_LOCAL;
            cur.value = lname;
        } else if (ff_starts_ci(p, "url(")) {
            p += 4;
            p = ff_skip_ws(p);
            char *url = NULL;
            if (*p == '"' || *p == '\'') {
                if (!ff_read_css_string(&p, &url)) { ok = false; break; }
                p = ff_skip_ws(p);
                if (*p != ')') { free(url); ok = false; break; }
                p++;
            } else {
                const char *ust = p;
                while (*p && *p != ')') p++;
                if (*p != ')') { ok = false; break; }
                const char *uend = p;
                while (uend > ust && (uend[-1] == ' ' || uend[-1] == '\t' || uend[-1] == '\n' || uend[-1] == '\r')) uend--;
                url = ff_strdup_n(ust, (size_t)(uend - ust));
                p++;
                if (!url || !url[0]) { free(url); ok = false; break; }
            }
            cur.kind = LP_FONT_SRC_URL;
            cur.value = url;
            cur.format_hint = LP_FONT_FMT_UNKNOWN;
            /* Optional format(...) and tech(...) modifiers */
            for (;;) {
                p = ff_skip_ws(p);
                if (ff_starts_ci(p, "format(")) {
                    p += 7;
                    p = ff_skip_ws(p);
                    char *ftok = NULL;
                    if (*p == '"' || *p == '\'') {
                        if (!ff_read_css_string(&p, &ftok)) { free(cur.value); ok = false; break; }
                    } else {
                        const char *fs = p;
                        while (*p && *p != ')' && *p != ' ' && *p != '\t') p++;
                        ftok = ff_strdup_n(fs, (size_t)(p - fs));
                    }
                    p = ff_skip_ws(p);
                    if (!ftok || !ftok[0] || *p != ')') { free(ftok); free(cur.value); ok = false; break; }
                    p++;
                    cur.format_hint = ff_parse_format_token(ftok);
                    free(ftok);
                } else if (ff_starts_ci(p, "tech(")) {
                    p += 5;
                    const char *ts = p;
                    while (*p && *p != ')') p++;
                    if (*p != ')') { free(cur.value); ok = false; break; }
                    char *tlist = ff_strdup_n(ts, (size_t)(p - ts));
                    p++;
                    if (!tlist) { free(cur.value); ok = false; break; }
                    const char *tp = tlist;
                    bool any_tech = false;
                    while (*tp) {
                        tp = ff_skip_ws(tp);
                        const char *ws = tp;
                        while (*tp && *tp != ',' && *tp != ' ' && *tp != '\t') tp++;
                        if (tp > ws) {
                            any_tech = true;
                            char *titem = ff_strdup_n(ws, (size_t)(tp - ws));
                            if (titem) {
                                if (!ff_tech_supported(titem)) cur.unsupported_tech = true;
                                free(titem);
                            }
                        }
                        tp = ff_skip_ws(tp);
                        if (*tp == ',') tp++;
                    }
                    free(tlist);
                    if (!any_tech) { free(cur.value); ok = false; break; }
                } else {
                    break;
                }
            }
            if (!ok) break;
        } else {
            ok = false;
            break;
        }
        if (count < LP_FONT_FACE_MAX_SRCS) {
            items[count++] = cur;
        } else {
            free(cur.value);
        }
        p = ff_skip_ws(p);
        if (*p == ',') {
            p++;
            p = ff_skip_ws(p);
            if (!*p) { ok = false; break; }
        } else if (*p != '\0') {
            ok = false;
            break;
        }
    }
    if (!ok || count == 0) {
        for (uint8_t i = 0; i < count; i++) free(items[i].value);
        return false;
    }
    LpFontFaceSrcItem *arr = (LpFontFaceSrcItem *)calloc(count, sizeof(*arr));
    if (!arr) {
        for (uint8_t i = 0; i < count; i++) free(items[i].value);
        return false;
    }
    memcpy(arr, items, (size_t)count * sizeof(*arr));
    *out_items = arr;
    *out_count = count;
    return true;
}

static bool ff_parse_unicode_range(const char *val, LpUnicodeRange **out_ranges, uint8_t *out_count) {
    LpUnicodeRange ranges[LP_FONT_FACE_MAX_UNICODE_RANGES];
    uint8_t count = 0;
    const char *p = ff_skip_ws(val);
    if (!*p) return false;
    while (*p) {
        p = ff_skip_ws(p);
        if ((p[0] != 'U' && p[0] != 'u') || p[1] != '+') return false;
        p += 2;
        uint32_t start = 0, end = 0;
        int digits = 0, wildcards = 0;
        while (*p && digits + wildcards < 6) {
            int hv = ff_hex_val(*p);
            if (hv >= 0 && wildcards == 0) {
                start = (start << 4) | (uint32_t)hv;
                end = (end << 4) | (uint32_t)hv;
                digits++;
                p++;
            } else if (*p == '?') {
                start = (start << 4);
                end = (end << 4) | 0xFu;
                wildcards++;
                p++;
            } else {
                break;
            }
        }
        if (digits + wildcards == 0) return false;
        if (*p == '-') {
            if (wildcards > 0) return false;
            p++;
            uint32_t e2 = 0;
            int ed = 0;
            while (*p && ed < 6) {
                int hv = ff_hex_val(*p);
                if (hv < 0) break;
                e2 = (e2 << 4) | (uint32_t)hv;
                ed++;
                p++;
            }
            if (ed == 0) return false;
            end = e2;
        }
        if (start > end || start > 0x10FFFFu) return false;
        if (end > 0x10FFFFu) end = 0x10FFFFu;
        if (count < LP_FONT_FACE_MAX_UNICODE_RANGES) {
            ranges[count].start = start;
            ranges[count].end = end;
            count++;
        }
        p = ff_skip_ws(p);
        if (*p == ',') {
            p++;
            p = ff_skip_ws(p);
            if (!*p) return false;
        } else if (*p != '\0') {
            return false;
        }
    }
    if (count == 0) return false;
    LpUnicodeRange *arr = (LpUnicodeRange *)calloc(count, sizeof(*arr));
    if (!arr) return false;
    memcpy(arr, ranges, (size_t)count * sizeof(*arr));
    *out_ranges = arr;
    *out_count = count;
    return true;
}

static bool ff_parse_features(const char *val, LpFontFaceFeature out[LP_FONT_FACE_MAX_FEATURES], uint8_t *out_cnt) {
    const char *p = ff_skip_ws(val);
    if (ff_streq_ci(p, "normal")) { *out_cnt = 0; return true; }
    LpFontFaceFeature tmp[LP_FONT_FACE_MAX_FEATURES];
    uint8_t cnt = 0;
    while (*p) {
        p = ff_skip_ws(p);
        char *tag = NULL;
        if (!ff_read_css_string(&p, &tag)) return false;
        bool valid_tag = (strlen(tag) == 4);
        for (int i = 0; valid_tag && i < 4; i++) {
            unsigned char ch = (unsigned char)tag[i];
            if (ch < 0x20u || ch > 0x7Eu) valid_tag = false;
        }
        if (!valid_tag) { free(tag); return false; }
        p = ff_skip_ws(p);
        int32_t fv = 1;
        if (*p && *p != ',') {
            if (ff_starts_ci(p, "on") && !isalnum((unsigned char)p[2])) { fv = 1; p += 2; }
            else if (ff_starts_ci(p, "off") && !isalnum((unsigned char)p[3])) { fv = 0; p += 3; }
            else {
                char *end = NULL;
                long iv = strtol(p, &end, 10);
                if (end == p || iv < 0 || iv > 999) { free(tag); return false; }
                fv = (int32_t)iv;
                p = end;
            }
        }
        if (cnt < LP_FONT_FACE_MAX_FEATURES) {
            memcpy(tmp[cnt].tag, tag, 5);
            tmp[cnt].value = fv;
            cnt++;
        }
        free(tag);
        p = ff_skip_ws(p);
        if (*p == ',') { p++; if (!*ff_skip_ws(p)) return false; }
        else if (*p != '\0') return false;
    }
    if (cnt == 0) return false;
    memcpy(out, tmp, (size_t)cnt * sizeof(tmp[0]));
    *out_cnt = cnt;
    return true;
}

static bool ff_parse_variations(const char *val, LpFontFaceVariation out[LP_FONT_FACE_MAX_VARIATIONS], uint8_t *out_cnt) {
    const char *p = ff_skip_ws(val);
    if (ff_streq_ci(p, "normal")) { *out_cnt = 0; return true; }
    LpFontFaceVariation tmp[LP_FONT_FACE_MAX_VARIATIONS];
    uint8_t cnt = 0;
    while (*p) {
        p = ff_skip_ws(p);
        char *tag = NULL;
        if (!ff_read_css_string(&p, &tag)) return false;
        bool valid_tag = (strlen(tag) == 4);
        for (int i = 0; valid_tag && i < 4; i++) {
            unsigned char ch = (unsigned char)tag[i];
            if (ch < 0x20u || ch > 0x7Eu) valid_tag = false;
        }
        if (!valid_tag) { free(tag); return false; }
        float vv = 0.0f;
        if (!ff_parse_number(&p, &vv)) { free(tag); return false; }
        if (cnt < LP_FONT_FACE_MAX_VARIATIONS) {
            memcpy(tmp[cnt].tag, tag, 5);
            tmp[cnt].value = vv;
            cnt++;
        }
        free(tag);
        p = ff_skip_ws(p);
        if (*p == ',') { p++; if (!*ff_skip_ws(p)) return false; }
        else if (*p != '\0') return false;
    }
    if (cnt == 0) return false;
    memcpy(out, tmp, (size_t)cnt * sizeof(tmp[0]));
    *out_cnt = cnt;
    return true;
}

void lp_font_face_desc_init(LpFontFaceDesc *d) {
    if (!d) return;
    memset(d, 0, sizeof(*d));
    d->weight_min = 400.0f;
    d->weight_max = 400.0f;
    d->style_kind = LP_FONT_STYLE_NORMAL;
    d->oblique_min_deg = 14.0f;
    d->oblique_max_deg = 14.0f;
    d->stretch_min_pct = 100.0f;
    d->stretch_max_pct = 100.0f;
    d->display = LP_FONT_DISPLAY_AUTO;
    d->size_adjust = 1.0f;
}

void lp_font_face_desc_free(LpFontFaceDesc *d) {
    if (!d) return;
    free(d->family);
    if (d->srcs) {
        for (uint8_t i = 0; i < d->src_count; i++) free(d->srcs[i].value);
        free(d->srcs);
    }
    free(d->unicode_ranges);
    memset(d, 0, sizeof(*d));
}

bool lp_font_face_desc_apply(LpFontFaceDesc *d, const char *prop, const char *val) {
    if (!d || !prop || !val) return false;
    const char *v = ff_skip_ws(val);
    if (ff_streq_ci(prop, "font-family")) {
        char *fam = NULL;
        if (!ff_parse_family_name(v, &fam, true)) return false;
        free(d->family);
        d->family = fam;
        return true;
    }
    if (ff_streq_ci(prop, "src")) {
        LpFontFaceSrcItem *items = NULL;
        uint8_t cnt = 0;
        if (!ff_parse_src(v, &items, &cnt)) return false;
        if (d->srcs) {
            for (uint8_t i = 0; i < d->src_count; i++) free(d->srcs[i].value);
            free(d->srcs);
        }
        d->srcs = items;
        d->src_count = cnt;
        return true;
    }
    if (ff_streq_ci(prop, "font-weight")) {
        if (ff_streq_ci(v, "auto")) {
            d->weight_min = 1.0f; d->weight_max = 1000.0f; return true;
        }
        const char *p = v;
        float w1 = 0.0f, w2 = 0.0f;
        if (!ff_parse_weight_token(&p, &w1)) return false;
        p = ff_skip_ws(p);
        if (*p == '\0') {
            d->weight_min = w1; d->weight_max = w1; return true;
        }
        if (!ff_parse_weight_token(&p, &w2)) return false;
        if (*ff_skip_ws(p) != '\0' || w1 > w2) return false;
        d->weight_min = w1; d->weight_max = w2;
        return true;
    }
    if (ff_streq_ci(prop, "font-style")) {
        if (ff_streq_ci(v, "auto")) {
            d->style_auto = true; d->style_kind = LP_FONT_STYLE_NORMAL;
            d->oblique_min_deg = -90.0f; d->oblique_max_deg = 90.0f;
            return true;
        }
        if (ff_streq_ci(v, "normal")) {
            d->style_auto = false; d->style_kind = LP_FONT_STYLE_NORMAL; return true;
        }
        if (ff_streq_ci(v, "italic")) {
            d->style_auto = false; d->style_kind = LP_FONT_STYLE_ITALIC; return true;
        }
        if (ff_starts_ci(v, "oblique") && (v[7] == '\0' || isspace((unsigned char)v[7]))) {
            const char *p = ff_skip_ws(v + 7);
            if (*p == '\0') {
                d->style_auto = false; d->style_kind = LP_FONT_STYLE_OBLIQUE;
                d->oblique_min_deg = 14.0f; d->oblique_max_deg = 14.0f;
                return true;
            }
            float a1 = 0.0f, a2 = 0.0f;
            if (!ff_parse_angle_deg(&p, &a1) || a1 < -90.0f || a1 > 90.0f) return false;
            p = ff_skip_ws(p);
            if (*p == '\0') {
                d->style_auto = false; d->style_kind = LP_FONT_STYLE_OBLIQUE;
                d->oblique_min_deg = a1; d->oblique_max_deg = a1;
                return true;
            }
            if (!ff_parse_angle_deg(&p, &a2) || a2 < -90.0f || a2 > 90.0f || a1 > a2) return false;
            if (*ff_skip_ws(p) != '\0') return false;
            d->style_auto = false; d->style_kind = LP_FONT_STYLE_OBLIQUE;
            d->oblique_min_deg = a1; d->oblique_max_deg = a2;
            return true;
        }
        return false;
    }
    if (ff_streq_ci(prop, "font-stretch") || ff_streq_ci(prop, "font-width")) {
        if (ff_streq_ci(v, "auto")) {
            d->stretch_min_pct = 50.0f; d->stretch_max_pct = 200.0f; return true;
        }
        const char *p = v;
        float s1 = 0.0f, s2 = 0.0f;
        if (!ff_parse_stretch_token(&p, &s1)) return false;
        p = ff_skip_ws(p);
        if (*p == '\0') {
            d->stretch_min_pct = s1; d->stretch_max_pct = s1; return true;
        }
        if (!ff_parse_stretch_token(&p, &s2)) return false;
        if (*ff_skip_ws(p) != '\0' || s1 > s2) return false;
        d->stretch_min_pct = s1; d->stretch_max_pct = s2;
        return true;
    }
    if (ff_streq_ci(prop, "unicode-range")) {
        LpUnicodeRange *rs = NULL;
        uint8_t cnt = 0;
        if (!ff_parse_unicode_range(v, &rs, &cnt)) return false;
        free(d->unicode_ranges);
        d->unicode_ranges = rs;
        d->unicode_range_count = cnt;
        return true;
    }
    if (ff_streq_ci(prop, "font-display")) {
        if (ff_streq_ci(v, "auto")) { d->display = LP_FONT_DISPLAY_AUTO; return true; }
        if (ff_streq_ci(v, "block")) { d->display = LP_FONT_DISPLAY_BLOCK; return true; }
        if (ff_streq_ci(v, "swap")) { d->display = LP_FONT_DISPLAY_SWAP; return true; }
        if (ff_streq_ci(v, "fallback")) { d->display = LP_FONT_DISPLAY_FALLBACK; return true; }
        if (ff_streq_ci(v, "optional")) { d->display = LP_FONT_DISPLAY_OPTIONAL; return true; }
        return false;
    }
    if (ff_streq_ci(prop, "size-adjust")) {
        const char *p = v;
        float pct = 0.0f;
        if (!ff_parse_percentage(&p, &pct) || pct < 0.0f || *ff_skip_ws(p) != '\0') return false;
        d->size_adjust = pct / 100.0f;
        return true;
    }
    if (ff_streq_ci(prop, "ascent-override")) {
        if (ff_streq_ci(v, "normal")) { d->has_ascent_override = false; return true; }
        const char *p = v; float pct = 0.0f;
        if (!ff_parse_percentage(&p, &pct) || pct < 0.0f || *ff_skip_ws(p) != '\0') return false;
        d->has_ascent_override = true; d->ascent_override = pct / 100.0f;
        return true;
    }
    if (ff_streq_ci(prop, "descent-override")) {
        if (ff_streq_ci(v, "normal")) { d->has_descent_override = false; return true; }
        const char *p = v; float pct = 0.0f;
        if (!ff_parse_percentage(&p, &pct) || pct < 0.0f || *ff_skip_ws(p) != '\0') return false;
        d->has_descent_override = true; d->descent_override = pct / 100.0f;
        return true;
    }
    if (ff_streq_ci(prop, "line-gap-override")) {
        if (ff_streq_ci(v, "normal")) { d->has_line_gap_override = false; return true; }
        const char *p = v; float pct = 0.0f;
        if (!ff_parse_percentage(&p, &pct) || pct < 0.0f || *ff_skip_ws(p) != '\0') return false;
        d->has_line_gap_override = true; d->line_gap_override = pct / 100.0f;
        return true;
    }
    if (ff_streq_ci(prop, "font-feature-settings")) {
        return ff_parse_features(v, d->features, &d->feature_count);
    }
    if (ff_streq_ci(prop, "font-variation-settings")) {
        return ff_parse_variations(v, d->variations, &d->variation_count);
    }
    return false;
}

void lp_font_face_desc_finalize(LpFontFaceDesc *d) {
    if (!d) return;
    d->valid = (d->family != NULL && d->family[0] != '\0' && d->src_count > 0);
}

bool lp_font_face_covers_cp(const LpFontFaceDesc *d, uint32_t cp) {
    if (!d) return false;
    if (d->unicode_range_count == 0 || !d->unicode_ranges) return true;
    for (uint8_t i = 0; i < d->unicode_range_count; i++) {
        if (cp >= d->unicode_ranges[i].start && cp <= d->unicode_ranges[i].end) return true;
    }
    return false;
}

uint32_t lp_font_utf8_next_cp(const char *s, size_t len, size_t *pos) {
    if (!s || !pos || *pos >= len) return 0;
    size_t i = *pos;
    unsigned char b0 = (unsigned char)s[i];
    if (b0 < 0x80u) {
        *pos = i + 1;
        return b0;
    }
    if ((b0 & 0xE0u) == 0xC0u && i + 1 < len) {
        unsigned char b1 = (unsigned char)s[i + 1];
        if ((b1 & 0xC0u) == 0x80u) {
            *pos = i + 2;
            return ((uint32_t)(b0 & 0x1Fu) << 6) | (uint32_t)(b1 & 0x3Fu);
        }
    } else if ((b0 & 0xF0u) == 0xE0u && i + 2 < len) {
        unsigned char b1 = (unsigned char)s[i + 1];
        unsigned char b2 = (unsigned char)s[i + 2];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
            *pos = i + 3;
            return ((uint32_t)(b0 & 0x0Fu) << 12) | ((uint32_t)(b1 & 0x3Fu) << 6) | (uint32_t)(b2 & 0x3Fu);
        }
    } else if ((b0 & 0xF8u) == 0xF0u && i + 3 < len) {
        unsigned char b1 = (unsigned char)s[i + 1];
        unsigned char b2 = (unsigned char)s[i + 2];
        unsigned char b3 = (unsigned char)s[i + 3];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u && (b3 & 0xC0u) == 0x80u) {
            *pos = i + 4;
            return ((uint32_t)(b0 & 0x07u) << 18) | ((uint32_t)(b1 & 0x3Fu) << 12) |
                   ((uint32_t)(b2 & 0x3Fu) << 6) | (uint32_t)(b3 & 0x3Fu);
        }
    }
    *pos = i + 1;
    return 0xFFFDu;
}

LpFontFormat lp_font_detect_format(const uint8_t *bytes, size_t len) {
    if (!bytes || len < 12) return LP_FONT_FMT_UNKNOWN;
    if (bytes[0] == 0x00 && bytes[1] == 0x01 && bytes[2] == 0x00 && bytes[3] == 0x00) return LP_FONT_FMT_TTF;
    if (bytes[0] == 't' && bytes[1] == 'r' && bytes[2] == 'u' && bytes[3] == 'e') return LP_FONT_FMT_TTF;
    if (bytes[0] == 'O' && bytes[1] == 'T' && bytes[2] == 'T' && bytes[3] == 'O') return LP_FONT_FMT_OTF;
    if (bytes[0] == 't' && bytes[1] == 't' && bytes[2] == 'c' && bytes[3] == 'f') return LP_FONT_FMT_TTC;
    if (bytes[0] == 'w' && bytes[1] == 'O' && bytes[2] == 'F' && bytes[3] == 'F') return LP_FONT_FMT_WOFF;
    if (bytes[0] == 'w' && bytes[1] == 'O' && bytes[2] == 'F' && bytes[3] == '2') return LP_FONT_FMT_WOFF2;
    return LP_FONT_FMT_UNKNOWN;
}

static int ff_b64_val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return 26 + (c - 'a');
    if (c >= '0' && c <= '9') return 52 + (c - '0');
    if (c == '+' || c == '-') return 62;
    if (c == '/' || c == '_') return 63;
    return -1;
}

static bool ff_decode_base64(const char *s, size_t len, uint8_t **out_bytes, size_t *out_len) {
    size_t max_out = (len / 4u) * 3u + 4u;
    if (max_out > LP_FONT_FACE_MAX_DATA_BYTES + 4u) return false;
    uint8_t *buf = (uint8_t *)malloc(max_out);
    if (!buf) return false;
    size_t w = 0;
    uint32_t acc = 0;
    int bits = 0;
    bool saw_pad = false;
    for (size_t i = 0; i < len; i++) {
        unsigned char ch = (unsigned char)s[i];
        if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') continue;
        if (ch == '=') { saw_pad = true; continue; }
        if (saw_pad) { free(buf); return false; }
        int v = ff_b64_val(ch);
        if (v < 0) { free(buf); return false; }
        acc = (acc << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (w >= LP_FONT_FACE_MAX_DATA_BYTES) { free(buf); return false; }
            buf[w++] = (uint8_t)((acc >> bits) & 0xFFu);
        }
    }
    if (w == 0) { free(buf); return false; }
    *out_bytes = buf;
    *out_len = w;
    return true;
}

static bool ff_decode_percent(const char *s, size_t len, uint8_t **out_bytes, size_t *out_len) {
    if (len > LP_FONT_FACE_MAX_DATA_BYTES) return false;
    uint8_t *buf = (uint8_t *)malloc(len + 1);
    if (!buf) return false;
    size_t w = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '%' && i + 2 < len) {
            int h1 = ff_hex_val(s[i + 1]), h2 = ff_hex_val(s[i + 2]);
            if (h1 >= 0 && h2 >= 0) {
                buf[w++] = (uint8_t)((h1 << 4) | h2);
                i += 2;
                continue;
            }
        }
        buf[w++] = (uint8_t)s[i];
    }
    buf[w] = 0;
    *out_bytes = buf;
    *out_len = w;
    return w > 0;
}

static bool ff_read_file_bytes(const char *path, uint8_t **out_bytes, size_t *out_len) {
    if (!path || !*path) return false;
    FILE *f = fopen(path, "rb");
    if (!f) return false;
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return false; }
    long sz = ftell(f);
    if (sz <= 0 || (unsigned long)sz > LP_FONT_FACE_MAX_DATA_BYTES || fseek(f, 0, SEEK_SET) != 0) {
        fclose(f);
        return false;
    }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) { fclose(f); return false; }
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    if (rd != (size_t)sz) { free(buf); return false; }
    *out_bytes = buf;
    *out_len = rd;
    return true;
}

bool lp_font_face_load_src_item(const LpFontFaceSrcItem *item, const char *base_dir, LpFontFaceLoadedSrc *out) {
    if (!item || !out || !item->value || !item->value[0]) return false;
    memset(out, 0, sizeof(*out));
    if (item->kind == LP_FONT_SRC_LOCAL) {
        out->is_local = true;
        out->local_name = ff_strdup_n(item->value, strlen(item->value));
        return out->local_name != NULL;
    }
    if (item->format_hint == LP_FONT_FMT_UNSUPPORTED || item->unsupported_tech) return false;
    const char *u = item->value;
    if (ff_starts_ci(u, "data:")) {
        const char *comma = strchr(u + 5, ',');
        if (!comma) return false;
        bool is_b64 = false;
        const char *meta = u + 5;
        size_t meta_len = (size_t)(comma - meta);
        if (meta_len >= 7) {
            for (size_t i = 0; i + 7 <= meta_len; i++) {
                if (meta[i] == ';' && ff_starts_ci(meta + i + 1, "base64") &&
                    (i + 7 == meta_len || meta[i + 7] == ';')) {
                    is_b64 = true;
                    break;
                }
            }
        }
        const char *payload = comma + 1;
        size_t plen = strlen(payload);
        uint8_t *bytes = NULL;
        size_t blen = 0;
        bool ok = is_b64 ? ff_decode_base64(payload, plen, &bytes, &blen)
                         : ff_decode_percent(payload, plen, &bytes, &blen);
        if (!ok) return false;
        LpFontFormat fmt = lp_font_detect_format(bytes, blen);
        if (fmt == LP_FONT_FMT_UNKNOWN) { free(bytes); return false; }
        out->bytes = bytes;
        out->len = blen;
        out->format = fmt;
        return true;
    }
    if (ff_starts_ci(u, "http://") || ff_starts_ci(u, "https://")) {
        /* Network fetches are not performed synchronously inside pure C layout. */
        return false;
    }
    char *resolved = NULL;
    if (ff_starts_ci(u, "file://")) {
        const char *fp = u + 7;
        if (ff_starts_ci(fp, "localhost/")) fp += 9;
        /* Strip query/fragment */
        const char *end = fp;
        while (*end && *end != '?' && *end != '#') end++;
        uint8_t *dec = NULL; size_t dlen = 0;
        if (!ff_decode_percent(fp, (size_t)(end - fp), &dec, &dlen)) return false;
        resolved = (char *)dec;
#ifdef _WIN32
        /* Convert /C:/foo to C:/foo on Windows */
        if (resolved[0] == '/' && isalpha((unsigned char)resolved[1]) && resolved[2] == ':') {
            memmove(resolved, resolved + 1, strlen(resolved));
        }
#endif
    } else {
        const char *end = u;
        while (*end && *end != '?' && *end != '#') end++;
        size_t ulen = (size_t)(end - u);
        bool is_abs = (ulen > 0 && (u[0] == '/' || u[0] == '\\')) ||
                      (ulen > 2 && isalpha((unsigned char)u[0]) && u[1] == ':');
        if (!is_abs && base_dir && base_dir[0]) {
            size_t bl = strlen(base_dir);
            resolved = (char *)malloc(bl + 1 + ulen + 1);
            if (!resolved) return false;
            memcpy(resolved, base_dir, bl);
            resolved[bl] = '/';
            memcpy(resolved + bl + 1, u, ulen);
            resolved[bl + 1 + ulen] = '\0';
        } else {
            resolved = ff_strdup_n(u, ulen);
            if (!resolved) return false;
        }
    }
    uint8_t *bytes = NULL;
    size_t blen = 0;
    bool ok = ff_read_file_bytes(resolved, &bytes, &blen);
    free(resolved);
    if (!ok) return false;
    LpFontFormat fmt = lp_font_detect_format(bytes, blen);
    if (fmt == LP_FONT_FMT_UNKNOWN) { free(bytes); return false; }
    out->bytes = bytes;
    out->len = blen;
    out->format = fmt;
    return true;
}

void lp_font_face_loaded_src_free(LpFontFaceLoadedSrc *s) {
    if (!s) return;
    free(s->local_name);
    free(s->bytes);
    memset(s, 0, sizeof(*s));
}

bool lp_font_next_family_token(const char **cursor, char *out_buf, size_t out_cap, bool *out_quoted) {
    if (!cursor || !*cursor || !out_buf || out_cap < 2) return false;
    const char *p = *cursor;
    while (*p && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f' || *p == ',')) p++;
    if (!*p) { *cursor = p; return false; }
    bool quoted = false;
    size_t w = 0;
    if (*p == '"' || *p == '\'') {
        quoted = true;
        char q = *p++;
        while (*p && *p != q) {
            if (*p == '\\' && p[1]) {
                p++;
                int hv = ff_hex_val(*p);
                if (hv >= 0) {
                    uint32_t cp = 0; int digits = 0;
                    while (*p && digits < 6 && (hv = ff_hex_val(*p)) >= 0) { cp = (cp << 4) | (uint32_t)hv; p++; digits++; }
                    if (*p == ' ' || *p == '\t') p++;
                    char u[4]; size_t ul = ff_encode_utf8(cp, u);
                    if (w + ul < out_cap) { memcpy(out_buf + w, u, ul); w += ul; }
                    continue;
                }
            }
            if (w + 1 < out_cap) out_buf[w++] = *p;
            p++;
        }
        if (*p == q) p++;
        while (*p && *p != ',') p++;
        if (*p == ',') p++;
    } else {
        const char *start = p;
        while (*p && *p != ',') p++;
        const char *end = p;
        if (*p == ',') p++;
        while (end > start && (end[-1] == ' ' || end[-1] == '\t' || end[-1] == '\n' || end[-1] == '\r')) end--;
        bool prev_ws = false;
        for (const char *s = start; s < end; s++) {
            if (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r') {
                prev_ws = true;
                continue;
            }
            if (prev_ws && w > 0 && w + 1 < out_cap) out_buf[w++] = ' ';
            prev_ws = false;
            if (*s == '\\' && s + 1 < end) s++;
            if (w + 1 < out_cap) out_buf[w++] = *s;
        }
    }
    out_buf[w] = '\0';
    *cursor = p;
    if (out_quoted) *out_quoted = quoted;
    return w > 0;
}

/* CSS Fonts Level 4 §5.2 distance helpers: lower score is strictly preferred. */
static float ff_stretch_score(float min_s, float max_s, float target) {
    if (target >= min_s && target <= max_s) return 0.0f;
    if (target <= 100.0f) {
        /* Prefer narrower (<= target) first, then wider (> target). */
        if (max_s < target) return target - max_s;
        return 1000.0f + (min_s - target);
    } else {
        /* Prefer wider (>= target) first, then narrower (< target). */
        if (min_s > target) return min_s - target;
        return 1000.0f + (target - max_s);
    }
}

static float ff_style_score(const LpFontFaceDesc *f, bool want_italic) {
    if (f->style_auto) return 0.0f;
    if (want_italic) {
        if (f->style_kind == LP_FONT_STYLE_ITALIC) return 0.0f;
        if (f->style_kind == LP_FONT_STYLE_OBLIQUE) {
            if (f->oblique_max_deg >= 11.0f) {
                float d = (f->oblique_min_deg > 11.0f) ? (f->oblique_min_deg - 11.0f) : 0.0f;
                return 10.0f + d;
            }
            if (f->oblique_max_deg > 0.0f) return 200.0f + (11.0f - f->oblique_max_deg);
            if (f->oblique_min_deg <= 0.0f && f->oblique_max_deg >= 0.0f) return 400.0f;
            return 500.0f + fabsf(f->oblique_max_deg);
        }
        return 400.0f; /* normal */
    } else {
        if (f->style_kind == LP_FONT_STYLE_NORMAL) return 0.0f;
        if (f->style_kind == LP_FONT_STYLE_OBLIQUE) {
            if (f->oblique_min_deg <= 0.0f && f->oblique_max_deg >= 0.0f) return 0.0f;
            if (f->oblique_min_deg > 0.0f) return 10.0f + f->oblique_min_deg;
            return 300.0f + fabsf(f->oblique_max_deg);
        }
        return 200.0f; /* italic */
    }
}

static float ff_weight_score(float min_w, float max_w, float target) {
    if (target < 1.0f) target = 1.0f;
    if (target > 1000.0f) target = 1000.0f;
    if (target >= min_w && target <= max_w) return 0.0f;
    if (target >= 400.0f && target <= 500.0f) {
        /* 1) weights in [target, 500] ascending, 2) weights < target descending, 3) weights > 500 ascending */
        if (min_w > target && min_w <= 500.0f) return min_w - target;
        if (max_w < target) return 200.0f + (target - max_w);
        return 1000.0f + (min_w - target);
    } else if (target < 400.0f) {
        /* 1) weights < target descending, 2) weights > target ascending */
        if (max_w < target) return target - max_w;
        return 1000.0f + (min_w - target);
    } else {
        /* target > 500: 1) weights > target ascending, 2) weights < target descending */
        if (min_w > target) return min_w - target;
        return 1000.0f + (target - max_w);
    }
}

int32_t lp_font_face_match_family(const LpFontFaceDesc *const *faces,
                                  const bool *loaded_mask,
                                  size_t count,
                                  const char *family_name,
                                  float weight,
                                  bool italic,
                                  float stretch_pct,
                                  uint32_t codepoint) {
    if (!faces || count == 0 || !family_name || !*family_name) return -1;
    if (!(stretch_pct > 0.0f)) stretch_pct = 100.0f;
    if (!(weight >= 1.0f)) weight = 400.0f;
    int32_t best = -1;
    float best_str = 1e30f, best_sty = 1e30f, best_wt = 1e30f;
    for (size_t i = 0; i < count; i++) {
        const LpFontFaceDesc *f = faces[i];
        if (!f || !f->valid || !f->family) continue;
        if (loaded_mask && !loaded_mask[i]) continue;
        if (!ff_streq_ci(f->family, family_name)) continue;
        if (codepoint != 0 && !lp_font_face_covers_cp(f, codepoint)) continue;
        float sc_str = ff_stretch_score(f->stretch_min_pct, f->stretch_max_pct, stretch_pct);
        float sc_sty = ff_style_score(f, italic);
        float sc_wt = ff_weight_score(f->weight_min, f->weight_max, weight);
        bool better = false;
        if (best < 0) {
            better = true;
        } else if (sc_str != best_str) {
            better = (sc_str < best_str);
        } else if (sc_sty != best_sty) {
            better = (sc_sty < best_sty);
        } else {
            /* Ties break in favor of the LATER @font-face in source order (CSS Fonts 4 §5.2). */
            better = (sc_wt <= best_wt);
        }
        if (better) {
            best = (int32_t)i;
            best_str = sc_str;
            best_sty = sc_sty;
            best_wt = sc_wt;
        }
    }
    return best;
}

void lp_font_face_apply_metrics(const LpFontFaceDesc *face,
                                float base_font_px,
                                float raw_ascent_px,
                                float raw_descent_px,
                                float raw_line_gap_px,
                                float *out_ascent_px,
                                float *out_descent_px,
                                float *out_line_gap_px) {
    float scaled_px = base_font_px * (face ? face->size_adjust : 1.0f);
    float asc = raw_ascent_px;
    float dsc = raw_descent_px;
    float gap = raw_line_gap_px;
    if (face) {
        if (face->has_ascent_override) asc = scaled_px * face->ascent_override;
        if (face->has_descent_override) dsc = scaled_px * face->descent_override;
        if (face->has_line_gap_override) gap = scaled_px * face->line_gap_override;
    }
    if (out_ascent_px) *out_ascent_px = asc;
    if (out_descent_px) *out_descent_px = dsc;
    if (out_line_gap_px) *out_line_gap_px = gap;
}
