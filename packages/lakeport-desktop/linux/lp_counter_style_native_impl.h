/*
 * Shared pure-C11 CSS Counter Styles Level 3 (@counter-style & symbols()) implementation.
 * Included by lp_native_pure.c.
 */
#include "lp_counter_style_native.h"

#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- Small portable helpers (C11 + MSVC safe) ---- */

static char *lp_cs_strdup_n(const char *s, size_t n) {
    char *p = (char *)malloc(n + 1u);
    if (!p) return NULL;
    if (n > 0u) memcpy(p, s, n);
    p[n] = '\0';
    return p;
}

static char *lp_cs_strdup(const char *s) {
    if (!s) return NULL;
    return lp_cs_strdup_n(s, strlen(s));
}

static bool lp_cs_streq_ci(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    return *a == '\0' && *b == '\0';
}

static const char *lp_cs_skip_ws(const char *p) {
    while (p && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f')) p++;
    return p;
}

static size_t lp_cs_append_n(char *out, size_t cap, size_t pos, const char *s, size_t n) {
    if (!s || n == 0u) {
        if (cap > 0u && pos < cap) out[pos] = '\0';
        return pos;
    }
    for (size_t i = 0u; i < n; i++) {
        if (pos + 1u < cap) out[pos] = s[i];
        pos++;
    }
    if (cap > 0u) out[pos < cap ? pos : cap - 1u] = '\0';
    return pos;
}

static size_t lp_cs_append(char *out, size_t cap, size_t pos, const char *s) {
    if (!s) return pos;
    return lp_cs_append_n(out, cap, pos, s, strlen(s));
}

static size_t lp_cs_utf8_cp_len(const char *s) {
    if (!s) return 0u;
    size_t n = 0u;
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        if ((*p & 0xC0u) != 0x80u) n++;
    }
    return n;
}

static size_t lp_cs_encode_utf8(uint32_t cp, char out[4]) {
    if (cp == 0u || cp > 0x10FFFFu || (cp >= 0xD800u && cp <= 0xDFFFu)) cp = 0xFFFDu;
    if (cp <= 0x7Fu) {
        out[0] = (char)cp;
        return 1u;
    } else if (cp <= 0x7FFu) {
        out[0] = (char)(0xC0u | (cp >> 6));
        out[1] = (char)(0x80u | (cp & 0x3Fu));
        return 2u;
    } else if (cp <= 0xFFFFu) {
        out[0] = (char)(0xE0u | (cp >> 12));
        out[1] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[2] = (char)(0x80u | (cp & 0x3Fu));
        return 3u;
    } else {
        out[0] = (char)(0xF0u | (cp >> 18));
        out[1] = (char)(0x80u | ((cp >> 12) & 0x3Fu));
        out[2] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[3] = (char)(0x80u | (cp & 0x3Fu));
        return 4u;
    }
}

static int lp_cs_hex_digit(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
    if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
    return -1;
}

/* Parse a CSS escape sequence after '\'. Advances *pp past escape. */
static bool lp_cs_parse_escape(const char **pp, char *buf, size_t cap, size_t *pos) {
    const char *p = *pp;
    if (!*p) return false;
    if (*p == '\n' || *p == '\r' || *p == '\f') {
        /* Line continuation inside string: ignore escaped newline. */
        if (*p == '\r' && p[1] == '\n') p += 2;
        else p += 1;
        *pp = p;
        return true;
    }
    int hd = lp_cs_hex_digit(*p);
    if (hd >= 0) {
        uint32_t cp = 0u;
        int digits = 0;
        while (digits < 6 && *p) {
            int d = lp_cs_hex_digit(*p);
            if (d < 0) break;
            cp = (cp << 4) | (uint32_t)d;
            p++;
            digits++;
        }
        /* Optional single whitespace after hex escape per CSS Syntax 3 §4.3.7 */
        if (*p == '\r' && p[1] == '\n') p += 2;
        else if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f') p++;
        char utf8[4];
        size_t ulen = lp_cs_encode_utf8(cp, utf8);
        *pos = lp_cs_append_n(buf, cap, *pos, utf8, ulen);
        *pp = p;
        return true;
    }
    /* Single escaped character */
    char ch = *p++;
    *pos = lp_cs_append_n(buf, cap, *pos, &ch, 1u);
    *pp = p;
    return true;
}

static bool lp_cs_is_ident_start(unsigned char c) {
    return isalpha(c) || c == '_' || c >= 0x80u;
}

static bool lp_cs_is_ident_body(unsigned char c) {
    return isalnum(c) || c == '_' || c == '-' || c >= 0x80u;
}

/* Parse a CSS <string> token at *pp. If out_str != NULL, allocates unescaped UTF-8 string. */
static bool lp_cs_parse_string_at(const char **pp, char **out_str) {
    const char *p = *pp;
    if (*p != '"' && *p != '\'') return false;
    char quote = *p++;
    char tmp[1024];
    size_t pos = 0u;
    tmp[0] = '\0';
    while (*p && *p != quote) {
        if (*p == '\n' || *p == '\r' || *p == '\f') return false;
        if (*p == '\\') {
            p++;
            if (!lp_cs_parse_escape(&p, tmp, sizeof(tmp), &pos)) return false;
        } else {
            pos = lp_cs_append_n(tmp, sizeof(tmp), pos, p, 1u);
            p++;
        }
    }
    if (*p != quote) return false;
    p++;
    if (out_str) {
        size_t clen = pos < sizeof(tmp) ? pos : sizeof(tmp) - 1u;
        char *s = lp_cs_strdup_n(tmp, clen);
        if (!s) return false;
        *out_str = s;
    }
    *pp = p;
    return true;
}

/* Parse a CSS <ident> token at *pp. If out_str != NULL, allocates unescaped UTF-8 ident. */
static bool lp_cs_parse_ident_at(const char **pp, char **out_str) {
    const char *p = *pp;
    if (!*p) return false;
    /* Check valid ident start */
    if (*p == '-') {
        if (!p[1]) return false;
        if (p[1] == '-') {
            /* --custom */
        } else if (p[1] == '\\') {
            /* -\escape */
        } else if (!lp_cs_is_ident_start((unsigned char)p[1])) {
            return false;
        }
    } else if (*p != '\\' && !lp_cs_is_ident_start((unsigned char)*p)) {
        return false;
    }
    char tmp[256];
    size_t pos = 0u;
    tmp[0] = '\0';
    while (*p) {
        if (*p == '\\') {
            p++;
            if (!*p || *p == '\n' || *p == '\r' || *p == '\f') return false;
            if (!lp_cs_parse_escape(&p, tmp, sizeof(tmp), &pos)) return false;
        } else if (lp_cs_is_ident_body((unsigned char)*p)) {
            pos = lp_cs_append_n(tmp, sizeof(tmp), pos, p, 1u);
            p++;
        } else {
            break;
        }
    }
    if (pos == 0u) return false;
    if (out_str) {
        size_t clen = pos < sizeof(tmp) ? pos : sizeof(tmp) - 1u;
        char *s = lp_cs_strdup_n(tmp, clen);
        if (!s) return false;
        *out_str = s;
    }
    *pp = p;
    return true;
}

/* Parse CSS <symbol> = <string> | <custom-ident> (rejecting CSS-wide keywords for idents). */
static bool lp_cs_parse_symbol_at(const char **pp, char **out_str) {
    const char *p = *pp;
    if (*p == '"' || *p == '\'') {
        return lp_cs_parse_string_at(pp, out_str);
    }
    /* Reject function calls like url(...) as text symbols */
    char *id = NULL;
    const char *save = p;
    if (!lp_cs_parse_ident_at(&p, &id)) return false;
    if (*p == '(') {
        free(id);
        return false;
    }
    if (lp_cs_streq_ci(id, "initial") || lp_cs_streq_ci(id, "inherit") ||
        lp_cs_streq_ci(id, "unset") || lp_cs_streq_ci(id, "revert") ||
        lp_cs_streq_ci(id, "revert-layer") || lp_cs_streq_ci(id, "default")) {
        free(id);
        *pp = save;
        return false;
    }
    if (out_str) *out_str = id;
    else free(id);
    *pp = p;
    return true;
}

static bool lp_cs_parse_int_at(const char **pp, int32_t *out_val) {
    const char *p = *pp;
    const char *start = p;
    if (*p == '+' || *p == '-') p++;
    if (!isdigit((unsigned char)*p)) return false;
    while (isdigit((unsigned char)*p)) p++;
    if (*p == '.' || isalpha((unsigned char)*p) || *p == '%' || *p == '_' || (unsigned char)*p >= 0x80u) {
        return false;
    }
    char numbuf[32];
    size_t n = (size_t)(p - start);
    if (n >= sizeof(numbuf)) return false;
    memcpy(numbuf, start, n);
    numbuf[n] = '\0';
    char *endp = NULL;
    long long v = strtoll(numbuf, &endp, 10);
    if (endp != numbuf + n) return false;
    if (v > (long long)INT32_MAX) v = (long long)INT32_MAX;
    if (v < (long long)INT32_MIN) v = (long long)INT32_MIN;
    if (out_val) *out_val = (int32_t)v;
    *pp = p;
    return true;
}

static bool lp_cs_is_forbidden_name(const char *s) {
    return lp_cs_streq_ci(s, "none") ||
           lp_cs_streq_ci(s, "initial") ||
           lp_cs_streq_ci(s, "inherit") ||
           lp_cs_streq_ci(s, "unset") ||
           lp_cs_streq_ci(s, "revert") ||
           lp_cs_streq_ci(s, "revert-layer") ||
           lp_cs_streq_ci(s, "default");
}

static bool lp_cs_is_non_overridable_name(const char *s) {
    return lp_cs_is_forbidden_name(s) ||
           lp_cs_streq_ci(s, "decimal") ||
           lp_cs_streq_ci(s, "disc") ||
           lp_cs_streq_ci(s, "circle") ||
           lp_cs_streq_ci(s, "square") ||
           lp_cs_streq_ci(s, "disclosure-open") ||
           lp_cs_streq_ci(s, "disclosure-closed");
}

static bool lp_cs_is_predefined_ci_name(const char *s) {
    static const char *const kPre[] = {
        "decimal", "decimal-leading-zero",
        "disc", "circle", "square", "disclosure-open", "disclosure-closed",
        "lower-roman", "upper-roman", "lower-alpha", "lower-latin",
        "upper-alpha", "upper-latin", "lower-greek",
        "armenian", "lower-armenian", "upper-armenian", "georgian",
        "cjk-decimal", "arabic-indic", "hiragana", "katakana",
        "hiragana-iroha", "katakana-iroha",
        "hebrew", "persian", "thai", "devanagari", "bengali", "gujarati",
        "gurmukhi", "kannada", "malayalam", "oriya", "tamil", "telugu",
        "lao", "khmer", "cambodian", "myanmar", "tibetan", "mongolian",
        "simp-chinese-informal", "simp-chinese-formal",
        "trad-chinese-informal", "trad-chinese-formal",
        "japanese-informal", "japanese-formal",
        "korean-hangul-formal", "korean-hanja-informal", "korean-hanja-formal"
    };
    for (size_t i = 0u; i < sizeof(kPre) / sizeof(kPre[0]); i++) {
        if (lp_cs_streq_ci(s, kPre[i])) return true;
    }
    return false;
}

static bool lp_cs_names_match(const char *a, const char *b) {
    if (!a || !b) return false;
    if (lp_cs_is_predefined_ci_name(a) || lp_cs_is_predefined_ci_name(b)) {
        return lp_cs_streq_ci(a, b);
    }
    return strcmp(a, b) == 0;
}

bool lp_counter_style_is_valid_name_ident(const char *raw) {
    if (!raw) return false;
    const char *p = lp_cs_skip_ws(raw);
    char *id = NULL;
    if (!lp_cs_parse_ident_at(&p, &id)) return false;
    p = lp_cs_skip_ws(p);
    bool ok = (*p == '\0') && !lp_cs_is_forbidden_name(id);
    free(id);
    return ok;
}

const char *lp_counter_style_predefined_name(LpListStyleType type) {
    switch (type) {
        case LP_LIST_STYLE_DECIMAL_LEADING_ZERO: return "decimal-leading-zero";
        case LP_LIST_STYLE_LOWER_ROMAN:          return "lower-roman";
        case LP_LIST_STYLE_UPPER_ROMAN:          return "upper-roman";
        case LP_LIST_STYLE_LOWER_ALPHA:          return "lower-alpha";
        case LP_LIST_STYLE_UPPER_ALPHA:          return "upper-alpha";
        default:                                 return NULL;
    }
}

/* ---- Definition teardown & registry management ---- */

static void lp_cs_def_free(LpCounterStyleDef *d) {
    if (!d) return;
    free(d->name);
    free(d->extends_name);
    for (size_t i = 0u; i < d->symbol_count; i++) free(d->symbols[i]);
    free(d->symbols);
    for (size_t i = 0u; i < d->additive_count; i++) free(d->additive[i].symbol);
    free(d->additive);
    free(d->neg_prefix);
    free(d->neg_suffix);
    free(d->prefix);
    free(d->suffix);
    free(d->ranges);
    free(d->pad_symbol);
    free(d->fallback);
    free(d->speak_as_ref);
    memset(d, 0, sizeof(*d));
}

void lp_counter_style_registry_init(LpCounterStyleRegistry *reg) {
    if (!reg) return;
    reg->defs = NULL;
    reg->count = 0u;
    reg->cap = 0u;
}

void lp_counter_style_registry_free(LpCounterStyleRegistry *reg) {
    if (!reg) return;
    for (size_t i = 0u; i < reg->count; i++) {
        lp_cs_def_free(&reg->defs[i]);
    }
    free(reg->defs);
    reg->defs = NULL;
    reg->count = 0u;
    reg->cap = 0u;
}

/* ---- Descriptor parsers (CSS Counter Styles 3 §3) ---- */

static bool lp_cs_parse_system(const char *val, LpCounterSystem *out_sys,
                               int32_t *out_fixed_first, char **out_extends) {
    const char *p = lp_cs_skip_ws(val);
    char *kw = NULL;
    if (!lp_cs_parse_ident_at(&p, &kw)) return false;
    p = lp_cs_skip_ws(p);
    LpCounterSystem sys = LP_CSYS_SYMBOLIC;
    int32_t first = 1;
    char *ext = NULL;
    bool ok = false;
    if (lp_cs_streq_ci(kw, "cyclic")) {
        sys = LP_CSYS_CYCLIC;
        ok = (*p == '\0');
    } else if (lp_cs_streq_ci(kw, "numeric")) {
        sys = LP_CSYS_NUMERIC;
        ok = (*p == '\0');
    } else if (lp_cs_streq_ci(kw, "alphabetic")) {
        sys = LP_CSYS_ALPHABETIC;
        ok = (*p == '\0');
    } else if (lp_cs_streq_ci(kw, "symbolic")) {
        sys = LP_CSYS_SYMBOLIC;
        ok = (*p == '\0');
    } else if (lp_cs_streq_ci(kw, "additive")) {
        sys = LP_CSYS_ADDITIVE;
        ok = (*p == '\0');
    } else if (lp_cs_streq_ci(kw, "fixed")) {
        sys = LP_CSYS_FIXED;
        if (*p == '\0') {
            first = 1;
            ok = true;
        } else {
            if (lp_cs_parse_int_at(&p, &first)) {
                p = lp_cs_skip_ws(p);
                ok = (*p == '\0');
            }
        }
    } else if (lp_cs_streq_ci(kw, "extends")) {
        sys = LP_CSYS_EXTENDS;
        if (lp_cs_parse_ident_at(&p, &ext)) {
            p = lp_cs_skip_ws(p);
            if (*p == '\0' && !lp_cs_is_forbidden_name(ext)) {
                ok = true;
            }
        }
    }
    free(kw);
    if (!ok) {
        free(ext);
        return false;
    }
    *out_sys = sys;
    *out_fixed_first = first;
    free(*out_extends);
    *out_extends = ext;
    return true;
}

static bool lp_cs_parse_symbols_desc(const char *val, char ***out_syms, size_t *out_cnt) {
    const char *p = lp_cs_skip_ws(val);
    if (!*p) return false;
    char **arr = NULL;
    size_t cnt = 0u, cap = 0u;
    while (*p) {
        char *sym = NULL;
        if (!lp_cs_parse_symbol_at(&p, &sym)) goto fail;
        if (cnt == cap) {
            size_t ncap = cap ? cap * 2u : 8u;
            char **na = (char **)realloc(arr, ncap * sizeof(char *));
            if (!na) { free(sym); goto fail; }
            arr = na;
            cap = ncap;
        }
        arr[cnt++] = sym;
        p = lp_cs_skip_ws(p);
    }
    if (cnt == 0u) goto fail;
    for (size_t i = 0u; i < *out_cnt; i++) free((*out_syms)[i]);
    free(*out_syms);
    *out_syms = arr;
    *out_cnt = cnt;
    return true;
fail:
    for (size_t i = 0u; i < cnt; i++) free(arr[i]);
    free(arr);
    return false;
}

static bool lp_cs_parse_additive_desc(const char *val, LpAdditiveTuple **out_add, size_t *out_cnt) {
    const char *p = lp_cs_skip_ws(val);
    if (!*p) return false;
    LpAdditiveTuple *arr = NULL;
    size_t cnt = 0u, cap = 0u;
    int32_t prev_w = 0;
    for (;;) {
        p = lp_cs_skip_ws(p);
        if (!*p) goto fail;
        int32_t w = 0;
        char *sym = NULL;
        /* Either `<integer> <symbol>` or `<symbol> <integer>` */
        if (lp_cs_parse_int_at(&p, &w)) {
            p = lp_cs_skip_ws(p);
            if (!lp_cs_parse_symbol_at(&p, &sym)) goto fail;
        } else {
            if (!lp_cs_parse_symbol_at(&p, &sym)) goto fail;
            p = lp_cs_skip_ws(p);
            if (!lp_cs_parse_int_at(&p, &w)) { free(sym); goto fail; }
        }
        /* Weights must be non-negative and strictly descending per §3.1.6 */
        if (w < 0 || (cnt > 0u && w >= prev_w)) {
            free(sym);
            goto fail;
        }
        prev_w = w;
        if (cnt == cap) {
            size_t ncap = cap ? cap * 2u : 8u;
            LpAdditiveTuple *na = (LpAdditiveTuple *)realloc(arr, ncap * sizeof(LpAdditiveTuple));
            if (!na) { free(sym); goto fail; }
            arr = na;
            cap = ncap;
        }
        arr[cnt].weight = w;
        arr[cnt].symbol = sym;
        cnt++;
        p = lp_cs_skip_ws(p);
        if (*p == ',') {
            p++;
            continue;
        }
        if (*p == '\0') break;
        goto fail;
    }
    if (cnt == 0u) goto fail;
    for (size_t i = 0u; i < *out_cnt; i++) free((*out_add)[i].symbol);
    free(*out_add);
    *out_add = arr;
    *out_cnt = cnt;
    return true;
fail:
    for (size_t i = 0u; i < cnt; i++) free(arr[i].symbol);
    free(arr);
    return false;
}

static bool lp_cs_parse_negative_desc(const char *val, char **out_pre, char **out_suf) {
    const char *p = lp_cs_skip_ws(val);
    char *s1 = NULL, *s2 = NULL;
    if (!lp_cs_parse_symbol_at(&p, &s1)) return false;
    p = lp_cs_skip_ws(p);
    if (*p != '\0') {
        if (!lp_cs_parse_symbol_at(&p, &s2)) { free(s1); return false; }
        p = lp_cs_skip_ws(p);
        if (*p != '\0') { free(s1); free(s2); return false; }
    } else {
        s2 = lp_cs_strdup("");
        if (!s2) { free(s1); return false; }
    }
    free(*out_pre);
    free(*out_suf);
    *out_pre = s1;
    *out_suf = s2;
    return true;
}

static bool lp_cs_parse_single_symbol_desc(const char *val, char **out_sym) {
    const char *p = lp_cs_skip_ws(val);
    char *s = NULL;
    if (!lp_cs_parse_symbol_at(&p, &s)) return false;
    p = lp_cs_skip_ws(p);
    if (*p != '\0') { free(s); return false; }
    free(*out_sym);
    *out_sym = s;
    return true;
}

static bool lp_cs_parse_bound(const char **pp, bool is_upper, int32_t *out_v) {
    const char *p = *pp;
    if (lp_cs_parse_int_at(&p, out_v)) {
        *pp = p;
        return true;
    }
    char *id = NULL;
    if (lp_cs_parse_ident_at(&p, &id)) {
        bool is_inf = lp_cs_streq_ci(id, "infinite");
        free(id);
        if (is_inf) {
            *out_v = is_upper ? INT32_MAX : INT32_MIN;
            *pp = p;
            return true;
        }
    }
    return false;
}

static bool lp_cs_parse_range_desc(const char *val, LpCounterRange **out_rng,
                                   size_t *out_cnt, bool *out_auto) {
    const char *p = lp_cs_skip_ws(val);
    if (!*p) return false;
    {
        const char *q = p;
        char *id = NULL;
        if (lp_cs_parse_ident_at(&q, &id)) {
            q = lp_cs_skip_ws(q);
            bool is_auto = (*q == '\0') && lp_cs_streq_ci(id, "auto");
            free(id);
            if (is_auto) {
                free(*out_rng);
                *out_rng = NULL;
                *out_cnt = 0u;
                *out_auto = true;
                return true;
            }
        }
    }
    LpCounterRange *arr = NULL;
    size_t cnt = 0u, cap = 0u;
    for (;;) {
        p = lp_cs_skip_ws(p);
        int32_t lo = 0, hi = 0;
        if (!lp_cs_parse_bound(&p, false, &lo)) goto fail;
        p = lp_cs_skip_ws(p);
        if (!lp_cs_parse_bound(&p, true, &hi)) goto fail;
        if (lo > hi) goto fail;
        if (cnt == cap) {
            size_t ncap = cap ? cap * 2u : 4u;
            LpCounterRange *na = (LpCounterRange *)realloc(arr, ncap * sizeof(LpCounterRange));
            if (!na) goto fail;
            arr = na;
            cap = ncap;
        }
        arr[cnt].min_val = lo;
        arr[cnt].max_val = hi;
        cnt++;
        p = lp_cs_skip_ws(p);
        if (*p == ',') { p++; continue; }
        if (*p == '\0') break;
        goto fail;
    }
    if (cnt == 0u) goto fail;
    free(*out_rng);
    *out_rng = arr;
    *out_cnt = cnt;
    *out_auto = false;
    return true;
fail:
    free(arr);
    return false;
}

static bool lp_cs_parse_pad_desc(const char *val, int32_t *out_w, char **out_sym) {
    const char *p = lp_cs_skip_ws(val);
    int32_t w = 0;
    char *s = NULL;
    if (lp_cs_parse_int_at(&p, &w)) {
        p = lp_cs_skip_ws(p);
        if (!lp_cs_parse_symbol_at(&p, &s)) return false;
    } else {
        if (!lp_cs_parse_symbol_at(&p, &s)) return false;
        p = lp_cs_skip_ws(p);
        if (!lp_cs_parse_int_at(&p, &w)) { free(s); return false; }
    }
    p = lp_cs_skip_ws(p);
    if (*p != '\0' || w < 0) { free(s); return false; }
    *out_w = w;
    free(*out_sym);
    *out_sym = s;
    return true;
}

static bool lp_cs_parse_fallback_desc(const char *val, char **out_fb) {
    const char *p = lp_cs_skip_ws(val);
    char *id = NULL;
    if (!lp_cs_parse_ident_at(&p, &id)) return false;
    p = lp_cs_skip_ws(p);
    if (*p != '\0' || lp_cs_is_forbidden_name(id)) {
        free(id);
        return false;
    }
    free(*out_fb);
    *out_fb = id;
    return true;
}

static bool lp_cs_parse_speak_as_desc(const char *val, LpCounterSpeakAs *out_sa, char **out_ref) {
    const char *p = lp_cs_skip_ws(val);
    char *id = NULL;
    if (!lp_cs_parse_ident_at(&p, &id)) return false;
    p = lp_cs_skip_ws(p);
    if (*p != '\0') { free(id); return false; }
    LpCounterSpeakAs sa = LP_CS_SPEAK_AUTO;
    char *ref = NULL;
    if (lp_cs_streq_ci(id, "auto")) sa = LP_CS_SPEAK_AUTO;
    else if (lp_cs_streq_ci(id, "bullets")) sa = LP_CS_SPEAK_BULLETS;
    else if (lp_cs_streq_ci(id, "numbers")) sa = LP_CS_SPEAK_NUMBERS;
    else if (lp_cs_streq_ci(id, "words")) sa = LP_CS_SPEAK_WORDS;
    else if (lp_cs_streq_ci(id, "spell-out")) sa = LP_CS_SPEAK_SPELL_OUT;
    else if (!lp_cs_is_forbidden_name(id)) {
        sa = LP_CS_SPEAK_REF;
        ref = id;
        id = NULL;
    } else {
        free(id);
        return false;
    }
    free(id);
    *out_sa = sa;
    free(*out_ref);
    *out_ref = ref;
    return true;
}

bool lp_counter_style_registry_add(LpCounterStyleRegistry *reg,
                                   const char *name,
                                   const char *const *desc_props,
                                   const char *const *desc_vals,
                                   size_t desc_count) {
    if (!reg || !name || !*name) return true;
    if (lp_cs_is_non_overridable_name(name)) return true;

    LpCounterStyleDef d;
    memset(&d, 0, sizeof(d));
    d.name = lp_cs_strdup(name);
    if (!d.name) return false;
    d.system = LP_CSYS_SYMBOLIC;
    d.fixed_first = 1;
    d.range_auto = true;

    for (size_t i = 0u; i < desc_count; i++) {
        const char *prop = desc_props[i];
        const char *val = desc_vals[i];
        if (!prop || !val) continue;
        if (lp_cs_streq_ci(prop, "system")) {
            if (lp_cs_parse_system(val, &d.system, &d.fixed_first, &d.extends_name)) {
                d.has_system = true;
            }
        } else if (lp_cs_streq_ci(prop, "symbols")) {
            if (lp_cs_parse_symbols_desc(val, &d.symbols, &d.symbol_count)) {
                d.has_symbols = true;
            }
        } else if (lp_cs_streq_ci(prop, "additive-symbols")) {
            if (lp_cs_parse_additive_desc(val, &d.additive, &d.additive_count)) {
                d.has_additive = true;
            }
        } else if (lp_cs_streq_ci(prop, "negative")) {
            if (lp_cs_parse_negative_desc(val, &d.neg_prefix, &d.neg_suffix)) {
                d.has_negative = true;
            }
        } else if (lp_cs_streq_ci(prop, "prefix")) {
            if (lp_cs_parse_single_symbol_desc(val, &d.prefix)) {
                d.has_prefix = true;
            }
        } else if (lp_cs_streq_ci(prop, "suffix")) {
            if (lp_cs_parse_single_symbol_desc(val, &d.suffix)) {
                d.has_suffix = true;
            }
        } else if (lp_cs_streq_ci(prop, "range")) {
            if (lp_cs_parse_range_desc(val, &d.ranges, &d.range_count, &d.range_auto)) {
                d.has_range = true;
            }
        } else if (lp_cs_streq_ci(prop, "pad")) {
            if (lp_cs_parse_pad_desc(val, &d.pad_width, &d.pad_symbol)) {
                d.has_pad = true;
            }
        } else if (lp_cs_streq_ci(prop, "fallback")) {
            if (lp_cs_parse_fallback_desc(val, &d.fallback)) {
                d.has_fallback = true;
            }
        } else if (lp_cs_streq_ci(prop, "speak-as")) {
            if (lp_cs_parse_speak_as_desc(val, &d.speak_as, &d.speak_as_ref)) {
                d.has_speak_as = true;
            }
        }
    }

    /* Validate definition per CSS Counter Styles 3 §3 */
    bool valid = false;
    switch (d.system) {
        case LP_CSYS_CYCLIC:
        case LP_CSYS_FIXED:
        case LP_CSYS_SYMBOLIC:
            valid = (d.symbol_count >= 1u);
            break;
        case LP_CSYS_NUMERIC:
        case LP_CSYS_ALPHABETIC:
            valid = (d.symbol_count >= 2u);
            break;
        case LP_CSYS_ADDITIVE:
            valid = (d.additive_count >= 1u);
            break;
        case LP_CSYS_EXTENDS:
            /* §3.1.7: If a counter style using extends has symbols or additive-symbols, it is invalid. */
            valid = (d.extends_name != NULL) && !d.has_symbols && !d.has_additive;
            break;
    }
    if (!valid) {
        lp_cs_def_free(&d);
        return true;
    }
    d.valid = true;

    /* Replace any existing entry with matching name, or append (last valid wins in cascade order). */
    for (size_t i = 0u; i < reg->count; i++) {
        if (lp_cs_names_match(reg->defs[i].name, d.name)) {
            lp_cs_def_free(&reg->defs[i]);
            reg->defs[i] = d;
            return true;
        }
    }
    if (reg->count == reg->cap) {
        size_t ncap = reg->cap ? reg->cap * 2u : 8u;
        LpCounterStyleDef *nd = (LpCounterStyleDef *)realloc(reg->defs, ncap * sizeof(LpCounterStyleDef));
        if (!nd) {
            lp_cs_def_free(&d);
            return false;
        }
        reg->defs = nd;
        reg->cap = ncap;
    }
    reg->defs[reg->count++] = d;
    return true;
}

static const LpCounterStyleDef *lp_cs_find_def(const LpCounterStyleRegistry *reg, const char *name) {
    if (!reg || !name || !*name) return NULL;
    for (size_t i = 0u; i < reg->count; i++) {
        if (reg->defs[i].valid && lp_cs_names_match(reg->defs[i].name, name)) {
            return &reg->defs[i];
        }
    }
    return NULL;
}

bool lp_counter_style_registry_has(const LpCounterStyleRegistry *reg, const char *name) {
    return lp_cs_find_def(reg, name) != NULL;
}

/* ---- Anonymous symbols() functional notation (CSS Counter Styles 3 §4) ---- */

static bool lp_cs_parse_symbols_fn(const char *raw, LpCounterStyleDef *out_def) {
    if (!raw) return false;
    const char *p = lp_cs_skip_ws(raw);
    if (tolower((unsigned char)p[0]) != 's' || tolower((unsigned char)p[1]) != 'y' ||
        tolower((unsigned char)p[2]) != 'm' || tolower((unsigned char)p[3]) != 'b' ||
        tolower((unsigned char)p[4]) != 'o' || tolower((unsigned char)p[5]) != 'l' ||
        tolower((unsigned char)p[6]) != 's' || p[7] != '(') {
        return false;
    }
    p = lp_cs_skip_ws(p + 8);
    LpCounterSystem sys = LP_CSYS_SYMBOLIC;
    /* Optional <symbols-type> keyword */
    if (*p && *p != '"' && *p != '\'' && *p != ')') {
        char *kw = NULL;
        if (!lp_cs_parse_ident_at(&p, &kw)) return false;
        bool kw_ok = false;
        if (lp_cs_streq_ci(kw, "cyclic")) { sys = LP_CSYS_CYCLIC; kw_ok = true; }
        else if (lp_cs_streq_ci(kw, "numeric")) { sys = LP_CSYS_NUMERIC; kw_ok = true; }
        else if (lp_cs_streq_ci(kw, "alphabetic")) { sys = LP_CSYS_ALPHABETIC; kw_ok = true; }
        else if (lp_cs_streq_ci(kw, "symbolic")) { sys = LP_CSYS_SYMBOLIC; kw_ok = true; }
        else if (lp_cs_streq_ci(kw, "fixed")) { sys = LP_CSYS_FIXED; kw_ok = true; }
        free(kw);
        if (!kw_ok) return false;
        p = lp_cs_skip_ws(p);
    }
    char **syms = NULL;
    size_t cnt = 0u, cap = 0u;
    while (*p && *p != ')') {
        /* §4: symbols() accepts <string> (and <image>, not supported as text). Reject bare idents. */
        char *s = NULL;
        if (!lp_cs_parse_string_at(&p, out_def ? &s : NULL)) goto fail;
        if (out_def) {
            if (cnt == cap) {
                size_t ncap = cap ? cap * 2u : 8u;
                char **na = (char **)realloc(syms, ncap * sizeof(char *));
                if (!na) { free(s); goto fail; }
                syms = na;
                cap = ncap;
            }
            syms[cnt] = s;
        }
        cnt++;
        p = lp_cs_skip_ws(p);
    }
    if (*p != ')') goto fail;
    p = lp_cs_skip_ws(p + 1);
    if (*p != '\0') goto fail;
    size_t min_syms = (sys == LP_CSYS_NUMERIC || sys == LP_CSYS_ALPHABETIC) ? 2u : 1u;
    if (cnt < min_syms) goto fail;

    if (out_def) {
        memset(out_def, 0, sizeof(*out_def));
        out_def->system = sys;
        out_def->has_system = true;
        out_def->fixed_first = 1;
        out_def->symbols = syms;
        out_def->symbol_count = cnt;
        out_def->has_symbols = true;
        /* §4: anonymous symbols() has suffix " " (space) and prefix "" */
        out_def->prefix = lp_cs_strdup("");
        out_def->has_prefix = true;
        out_def->suffix = lp_cs_strdup(" ");
        out_def->has_suffix = true;
        out_def->range_auto = true;
        out_def->valid = true;
        if (!out_def->prefix || !out_def->suffix) {
            lp_cs_def_free(out_def);
            return false;
        }
    }
    return true;
fail:
    if (syms) {
        for (size_t i = 0u; i < cnt; i++) free(syms[i]);
        free(syms);
    }
    return false;
}

bool lp_counter_style_validate_symbols_fn(const char *raw) {
    return lp_cs_parse_symbols_fn(raw, NULL);
}

/* ---- Built-in predefined counter styles (CSS Counter Styles 3 §6 & §7) ---- */

typedef struct {
    LpCounterSystem system;
    int32_t         fixed_first;
    const char *const *symbols;
    size_t          symbol_count;
    const int32_t  *add_weights;
    const char *const *add_symbols;
    size_t          add_count;
    const char     *neg_prefix;
    const char     *neg_suffix;
    const char     *prefix;
    const char     *suffix;
    bool            range_auto;
    const LpCounterRange *ranges;
    size_t          range_count;
    int32_t         pad_width;
    const char     *pad_symbol;
    const char     *fallback;
} LpResolvedStyle;

static const char *const kDigitsAscii[] = { "0","1","2","3","4","5","6","7","8","9" };
static const char *const kDigitsCjk[] = {
    "\xE3\x80\x87","\xE4\xB8\x80","\xE4\xBA\x8C","\xE4\xB8\x89","\xE5\x9B\x9B",
    "\xE4\xBA\x94","\xE5\x85\xAD","\xE4\xB8\x83","\xE5\x85\xAB","\xE4\xB9\x9D"
};
static const char *const kDigitsArabic[] = {
    "\xD9\xA0","\xD9\xA1","\xD9\xA2","\xD9\xA3","\xD9\xA4",
    "\xD9\xA5","\xD9\xA6","\xD9\xA7","\xD9\xA8","\xD9\xA9"
};
static const char *const kLowerAlpha[] = {
    "a","b","c","d","e","f","g","h","i","j","k","l","m",
    "n","o","p","q","r","s","t","u","v","w","x","y","z"
};
static const char *const kUpperAlpha[] = {
    "A","B","C","D","E","F","G","H","I","J","K","L","M",
    "N","O","P","Q","R","S","T","U","V","W","X","Y","Z"
};
static const char *const kLowerGreek[] = {
    "\xCE\xB1","\xCE\xB2","\xCE\xB3","\xCE\xB4","\xCE\xB5","\xCE\xB6",
    "\xCE\xB7","\xCE\xB8","\xCE\xB9","\xCE\xBA","\xCE\xBB","\xCE\xBC",
    "\xCE\xBD","\xCE\xBE","\xCE\xBF","\xCF\x80","\xCF\x81","\xCF\x83",
    "\xCF\x84","\xCF\x85","\xCF\x86","\xCF\x87","\xCF\x88","\xCF\x89"
};
static const int32_t kRomanW[] = { 1000,900,500,400,100,90,50,40,10,9,5,4,1 };
static const char *const kLowerRomanS[] = { "m","cm","d","cd","c","xc","l","xl","x","ix","v","iv","i" };
static const char *const kUpperRomanS[] = { "M","CM","D","CD","C","XC","L","XL","X","IX","V","IV","I" };
static const LpCounterRange kRomanRange[] = { { 1, 3999 } };
static const char *const kDiscS[] = { "\xE2\x80\xA2" };
static const char *const kCircleS[] = { "\xE2\x97\xA6" };
static const char *const kSquareS[] = { "\xE2\x96\xAA" };
static const char *const kDisclClosedS[] = { "\xE2\x96\xB8" };
static const char *const kDisclOpenS[] = { "\xE2\x96\xBE" };
static const char *const kHiragana[] = {
    "\xE3\x81\x82","\xE3\x81\x84","\xE3\x81\x86","\xE3\x81\x88","\xE3\x81\x8A",
    "\xE3\x81\x8B","\xE3\x81\x8D","\xE3\x81\x8F","\xE3\x81\x91","\xE3\x81\x93",
    "\xE3\x81\x95","\xE3\x81\x97","\xE3\x81\x99","\xE3\x81\x9B","\xE3\x81\x9D",
    "\xE3\x81\x9F","\xE3\x81\xA1","\xE3\x81\xA4","\xE3\x81\xA6","\xE3\x81\xA8",
    "\xE3\x81\xAA","\xE3\x81\xAB","\xE3\x81\xAC","\xE3\x81\xAD","\xE3\x81\xAE",
    "\xE3\x81\xAF","\xE3\x81\xB2","\xE3\x81\xB5","\xE3\x81\xB8","\xE3\x81\xBB",
    "\xE3\x81\xBE","\xE3\x81\xBF","\xE3\x82\x80","\xE3\x82\x81","\xE3\x82\x82",
    "\xE3\x82\x84","\xE3\x82\x86","\xE3\x82\x88",
    "\xE3\x82\x89","\xE3\x82\x8A","\xE3\x82\x8B","\xE3\x82\x8C","\xE3\x82\x8D",
    "\xE3\x82\x8F","\xE3\x82\x90","\xE3\x82\x91","\xE3\x82\x92","\xE3\x82\x93"
};
static const char *const kKatakana[] = {
    "\xE3\x82\xA2","\xE3\x82\xA4","\xE3\x82\xA6","\xE3\x82\xA8","\xE3\x82\xAA",
    "\xE3\x82\xAB","\xE3\x82\xAD","\xE3\x82\xAF","\xE3\x82\xB1","\xE3\x82\xB3",
    "\xE3\x82\xB5","\xE3\x82\xB7","\xE3\x82\xB9","\xE3\x82\xBB","\xE3\x82\xBD",
    "\xE3\x82\xBF","\xE3\x83\x81","\xE3\x83\x84","\xE3\x83\x86","\xE3\x83\x88",
    "\xE3\x83\x8A","\xE3\x83\x8B","\xE3\x83\x8C","\xE3\x83\x8D","\xE3\x83\x8E",
    "\xE3\x83\x8F","\xE3\x83\x92","\xE3\x83\x95","\xE3\x83\x98","\xE3\x83\x9B",
    "\xE3\x83\x9E","\xE3\x83\x9F","\xE3\x83\xA0","\xE3\x83\xA1","\xE3\x83\xA2",
    "\xE3\x83\xA4","\xE3\x83\xA6","\xE3\x83\xA8",
    "\xE3\x83\xA9","\xE3\x83\xAA","\xE3\x83\xAB","\xE3\x83\xAC","\xE3\x83\xAD",
    "\xE3\x83\xAF","\xE3\x83\xB0","\xE3\x83\xB1","\xE3\x83\xB2","\xE3\x83\xB3"
};

static void lp_cs_init_decimal(LpResolvedStyle *rs) {
    memset(rs, 0, sizeof(*rs));
    rs->system = LP_CSYS_NUMERIC;
    rs->fixed_first = 1;
    rs->symbols = kDigitsAscii;
    rs->symbol_count = 10u;
    rs->neg_prefix = "-";
    rs->neg_suffix = "";
    rs->prefix = "";
    rs->suffix = ". ";
    rs->range_auto = true;
    rs->pad_width = 0;
    rs->pad_symbol = "";
    rs->fallback = "decimal";
}

static bool lp_cs_resolve_builtin(const char *name, LpResolvedStyle *rs) {
    lp_cs_init_decimal(rs);
    if (!name || lp_cs_streq_ci(name, "decimal")) return true;
    if (lp_cs_streq_ci(name, "decimal-leading-zero")) {
        rs->pad_width = 2;
        rs->pad_symbol = "0";
        return true;
    }
    if (lp_cs_streq_ci(name, "cjk-decimal")) {
        rs->symbols = kDigitsCjk;
        rs->symbol_count = 10u;
        rs->suffix = "\xE3\x80\x81"; /* U+3001 、 */
        return true;
    }
    if (lp_cs_streq_ci(name, "arabic-indic")) {
        rs->symbols = kDigitsArabic;
        rs->symbol_count = 10u;
        return true;
    }
    if (lp_cs_streq_ci(name, "lower-alpha") || lp_cs_streq_ci(name, "lower-latin")) {
        rs->system = LP_CSYS_ALPHABETIC;
        rs->symbols = kLowerAlpha;
        rs->symbol_count = 26u;
        return true;
    }
    if (lp_cs_streq_ci(name, "upper-alpha") || lp_cs_streq_ci(name, "upper-latin")) {
        rs->system = LP_CSYS_ALPHABETIC;
        rs->symbols = kUpperAlpha;
        rs->symbol_count = 26u;
        return true;
    }
    if (lp_cs_streq_ci(name, "lower-greek")) {
        rs->system = LP_CSYS_ALPHABETIC;
        rs->symbols = kLowerGreek;
        rs->symbol_count = 24u;
        return true;
    }
    if (lp_cs_streq_ci(name, "hiragana")) {
        rs->system = LP_CSYS_ALPHABETIC;
        rs->symbols = kHiragana;
        rs->symbol_count = 48u;
        rs->suffix = "\xE3\x80\x81";
        return true;
    }
    if (lp_cs_streq_ci(name, "katakana")) {
        rs->system = LP_CSYS_ALPHABETIC;
        rs->symbols = kKatakana;
        rs->symbol_count = 48u;
        rs->suffix = "\xE3\x80\x81";
        return true;
    }
    if (lp_cs_streq_ci(name, "lower-roman")) {
        rs->system = LP_CSYS_ADDITIVE;
        rs->add_weights = kRomanW;
        rs->add_symbols = kLowerRomanS;
        rs->add_count = 13u;
        rs->range_auto = false;
        rs->ranges = kRomanRange;
        rs->range_count = 1u;
        return true;
    }
    if (lp_cs_streq_ci(name, "upper-roman")) {
        rs->system = LP_CSYS_ADDITIVE;
        rs->add_weights = kRomanW;
        rs->add_symbols = kUpperRomanS;
        rs->add_count = 13u;
        rs->range_auto = false;
        rs->ranges = kRomanRange;
        rs->range_count = 1u;
        return true;
    }
    if (lp_cs_streq_ci(name, "disc")) {
        rs->system = LP_CSYS_CYCLIC;
        rs->symbols = kDiscS;
        rs->symbol_count = 1u;
        rs->suffix = " ";
        return true;
    }
    if (lp_cs_streq_ci(name, "circle")) {
        rs->system = LP_CSYS_CYCLIC;
        rs->symbols = kCircleS;
        rs->symbol_count = 1u;
        rs->suffix = " ";
        return true;
    }
    if (lp_cs_streq_ci(name, "square")) {
        rs->system = LP_CSYS_CYCLIC;
        rs->symbols = kSquareS;
        rs->symbol_count = 1u;
        rs->suffix = " ";
        return true;
    }
    if (lp_cs_streq_ci(name, "disclosure-closed")) {
        rs->system = LP_CSYS_CYCLIC;
        rs->symbols = kDisclClosedS;
        rs->symbol_count = 1u;
        rs->suffix = " ";
        return true;
    }
    if (lp_cs_streq_ci(name, "disclosure-open")) {
        rs->system = LP_CSYS_CYCLIC;
        rs->symbols = kDisclOpenS;
        rs->symbol_count = 1u;
        rs->suffix = " ";
        return true;
    }
    return false;
}

/* Scratch storage for resolving an LpCounterStyleDef (incl. additive parallel arrays). */
typedef struct {
    int32_t     *add_w;
    const char **add_s;
} LpResolveScratch;

static void lp_cs_scratch_free(LpResolveScratch *sc) {
    free(sc->add_w);
    free(sc->add_s);
    sc->add_w = NULL;
    sc->add_s = NULL;
}

static bool lp_cs_apply_def_to_resolved(const LpCounterStyleDef *d,
                                        LpResolvedStyle *rs,
                                        LpResolveScratch *sc) {
    if (d->system != LP_CSYS_EXTENDS) {
        rs->system = d->system;
        rs->fixed_first = d->fixed_first;
        rs->symbols = (const char *const *)d->symbols;
        rs->symbol_count = d->symbol_count;
        rs->add_weights = NULL;
        rs->add_symbols = NULL;
        rs->add_count = 0u;
        if (d->system == LP_CSYS_ADDITIVE && d->additive_count > 0u) {
            lp_cs_scratch_free(sc);
            sc->add_w = (int32_t *)malloc(d->additive_count * sizeof(int32_t));
            sc->add_s = (const char **)malloc(d->additive_count * sizeof(const char *));
            if (!sc->add_w || !sc->add_s) return false;
            for (size_t i = 0u; i < d->additive_count; i++) {
                sc->add_w[i] = d->additive[i].weight;
                sc->add_s[i] = d->additive[i].symbol;
            }
            rs->add_weights = sc->add_w;
            rs->add_symbols = (const char *const *)sc->add_s;
            rs->add_count = d->additive_count;
        }
    }
    if (d->has_negative) {
        rs->neg_prefix = d->neg_prefix ? d->neg_prefix : "-";
        rs->neg_suffix = d->neg_suffix ? d->neg_suffix : "";
    }
    if (d->has_prefix) rs->prefix = d->prefix ? d->prefix : "";
    if (d->has_suffix) rs->suffix = d->suffix ? d->suffix : ". ";
    if (d->has_range) {
        rs->range_auto = d->range_auto;
        rs->ranges = d->ranges;
        rs->range_count = d->range_count;
    }
    if (d->has_pad) {
        rs->pad_width = d->pad_width;
        rs->pad_symbol = d->pad_symbol ? d->pad_symbol : "";
    }
    if (d->has_fallback) {
        rs->fallback = d->fallback ? d->fallback : "decimal";
    }
    return true;
}

/* Resolve a named style (custom or built-in), flattening any `extends` chain safely. */
static void lp_cs_resolve_name(const LpCounterStyleRegistry *reg,
                               const char *name,
                               LpResolvedStyle *rs,
                               LpResolveScratch *sc) {
    const LpCounterStyleDef *chain[32];
    size_t depth = 0u;
    const char *cur = name;

    while (cur && depth < 32u) {
        const LpCounterStyleDef *def = lp_cs_find_def(reg, cur);
        if (!def) break;
        /* Cycle detection */
        bool seen = false;
        for (size_t i = 0u; i < depth; i++) {
            if (chain[i] == def) { seen = true; break; }
        }
        if (seen) {
            /* §3.1.7: extends cycle treats participants as extending decimal */
            lp_cs_init_decimal(rs);
            for (size_t i = depth; i > 0u; i--) {
                (void)lp_cs_apply_def_to_resolved(chain[i - 1u], rs, sc);
            }
            return;
        }
        chain[depth++] = def;
        if (def->system == LP_CSYS_EXTENDS) {
            cur = def->extends_name;
        } else {
            cur = NULL;
            break;
        }
    }

    if (depth == 0u) {
        if (!lp_cs_resolve_builtin(name, rs)) {
            lp_cs_init_decimal(rs);
        }
        return;
    }

    /* Base is either the terminal non-extends def or the referenced built-in / decimal */
    if (cur != NULL) {
        if (!lp_cs_resolve_builtin(cur, rs)) {
            lp_cs_init_decimal(rs);
        }
    } else {
        lp_cs_init_decimal(rs);
    }

    /* Apply from base-most up to derived-most */
    for (size_t i = depth; i > 0u; i--) {
        if (!lp_cs_apply_def_to_resolved(chain[i - 1u], rs, sc)) {
            lp_cs_init_decimal(rs);
            return;
        }
    }
}

/* ---- Core CSS Counter Styles 3 §3.1 + §5.1 formatting algorithm ---- */

static bool lp_cs_in_range(const LpResolvedStyle *rs, int32_t value) {
    if (rs->range_auto) {
        switch (rs->system) {
            case LP_CSYS_CYCLIC:
            case LP_CSYS_NUMERIC:
            case LP_CSYS_FIXED:
                return true;
            case LP_CSYS_ALPHABETIC:
            case LP_CSYS_SYMBOLIC:
                return value >= 1;
            case LP_CSYS_ADDITIVE:
                return value >= 0;
            default:
                return true;
        }
    }
    for (size_t i = 0u; i < rs->range_count; i++) {
        if (value >= rs->ranges[i].min_val && value <= rs->ranges[i].max_val) {
            return true;
        }
    }
    return false;
}

static bool lp_cs_uses_negative(LpCounterSystem sys) {
    return sys == LP_CSYS_SYMBOLIC || sys == LP_CSYS_ALPHABETIC ||
           sys == LP_CSYS_NUMERIC || sys == LP_CSYS_ADDITIVE;
}

/* Generate initial representation for `value` using `rs`. Returns false if fallback needed. */
static bool lp_cs_generate_initial_rep(const LpResolvedStyle *rs,
                                       int32_t value,
                                       char *out,
                                       size_t cap) {
    if (!out || cap == 0u) return false;
    out[0] = '\0';
    int64_t abs_v = (int64_t)value;
    if (abs_v < 0) abs_v = -abs_v;

    switch (rs->system) {
        case LP_CSYS_CYCLIC: {
            if (rs->symbol_count == 0u) return false;
            int64_t n = (int64_t)rs->symbol_count;
            int64_t idx = ((int64_t)value - 1) % n;
            if (idx < 0) idx += n;
            lp_cs_append(out, cap, 0u, rs->symbols[(size_t)idx]);
            return true;
        }
        case LP_CSYS_FIXED: {
            if (rs->symbol_count == 0u) return false;
            int64_t off = (int64_t)value - (int64_t)rs->fixed_first;
            if (off < 0 || off >= (int64_t)rs->symbol_count) return false;
            lp_cs_append(out, cap, 0u, rs->symbols[(size_t)off]);
            return true;
        }
        case LP_CSYS_SYMBOLIC: {
            if (rs->symbol_count == 0u || abs_v <= 0) return false;
            int64_t n = (int64_t)rs->symbol_count;
            size_t idx = (size_t)((abs_v - 1) % n);
            int64_t reps = (abs_v - 1) / n + 1;
            const char *sym = rs->symbols[idx];
            size_t slen = strlen(sym);
            /* Guard against pathological repetition (e.g. value=1000000) -> fallback */
            if (reps > 128 || (slen > 0u && (size_t)reps * slen >= cap)) return false;
            size_t pos = 0u;
            for (int64_t r = 0; r < reps; r++) {
                pos = lp_cs_append_n(out, cap, pos, sym, slen);
            }
            return true;
        }
        case LP_CSYS_ALPHABETIC: {
            if (rs->symbol_count < 2u || abs_v <= 0) return false;
            size_t idxs[64];
            size_t len = 0u;
            int64_t n = (int64_t)rs->symbol_count;
            int64_t v = abs_v;
            while (v > 0 && len < 64u) {
                v -= 1;
                idxs[len++] = (size_t)(v % n);
                v /= n;
            }
            if (v > 0) return false;
            size_t pos = 0u;
            for (size_t i = len; i > 0u; i--) {
                pos = lp_cs_append(out, cap, pos, rs->symbols[idxs[i - 1u]]);
            }
            return pos < cap;
        }
        case LP_CSYS_NUMERIC: {
            if (rs->symbol_count < 2u) return false;
            if (abs_v == 0) {
                lp_cs_append(out, cap, 0u, rs->symbols[0]);
                return true;
            }
            size_t idxs[64];
            size_t len = 0u;
            int64_t n = (int64_t)rs->symbol_count;
            int64_t v = abs_v;
            while (v > 0 && len < 64u) {
                idxs[len++] = (size_t)(v % n);
                v /= n;
            }
            if (v > 0) return false;
            size_t pos = 0u;
            for (size_t i = len; i > 0u; i--) {
                pos = lp_cs_append(out, cap, pos, rs->symbols[idxs[i - 1u]]);
            }
            return pos < cap;
        }
        case LP_CSYS_ADDITIVE: {
            if (rs->add_count == 0u) return false;
            if (abs_v == 0) {
                for (size_t i = 0u; i < rs->add_count; i++) {
                    if (rs->add_weights[i] == 0) {
                        lp_cs_append(out, cap, 0u, rs->add_symbols[i]);
                        return true;
                    }
                }
                return false;
            }
            int64_t rem = abs_v;
            size_t pos = 0u;
            size_t steps = 0u;
            for (size_t i = 0u; i < rs->add_count && rem > 0; i++) {
                int64_t w = (int64_t)rs->add_weights[i];
                if (w <= 0) continue;
                while (w <= rem) {
                    if (++steps > 128u) return false;
                    size_t slen = strlen(rs->add_symbols[i]);
                    if (pos + slen + 1u >= cap) return false;
                    pos = lp_cs_append_n(out, cap, pos, rs->add_symbols[i], slen);
                    rem -= w;
                }
            }
            return rem == 0;
        }
        default:
            return false;
    }
}

/* Format representation (with pad + negative sign, NO prefix/suffix) for an already-resolved style.
 * Returns false if out-of-range or representation fails (caller should follow fallback). */
static bool lp_cs_format_resolved_rep(const LpResolvedStyle *rs,
                                      int32_t value,
                                      char *out,
                                      size_t cap) {
    if (!lp_cs_in_range(rs, value)) return false;

    char initial[256];
    if (!lp_cs_generate_initial_rep(rs, value, initial, sizeof(initial))) {
        return false;
    }

    bool is_neg = (value < 0) && lp_cs_uses_negative(rs->system);
    size_t rep_cp = lp_cs_utf8_cp_len(initial);
    size_t neg_cp = is_neg ? (lp_cs_utf8_cp_len(rs->neg_prefix) + lp_cs_utf8_cp_len(rs->neg_suffix)) : 0u;
    size_t total_cp = rep_cp + neg_cp;
    int32_t pad_diff = (rs->pad_width > (int32_t)total_cp) ? (rs->pad_width - (int32_t)total_cp) : 0;

    size_t pos = 0u;
    if (cap > 0u) out[0] = '\0';
    if (is_neg) {
        pos = lp_cs_append(out, cap, pos, rs->neg_prefix);
    }
    if (pad_diff > 0 && rs->pad_symbol && rs->pad_symbol[0] != '\0') {
        size_t pslen = strlen(rs->pad_symbol);
        for (int32_t k = 0; k < pad_diff && pos + pslen + 1u < cap; k++) {
            pos = lp_cs_append_n(out, cap, pos, rs->pad_symbol, pslen);
        }
    }
    pos = lp_cs_append(out, cap, pos, initial);
    if (is_neg) {
        pos = lp_cs_append(out, cap, pos, rs->neg_suffix);
    }
    return true;
}

static size_t lp_cs_format_by_name_internal(const LpCounterStyleRegistry *reg,
                                            const char *style_name,
                                            int32_t value,
                                            bool with_affixes,
                                            char *out,
                                            size_t out_cap) {
    if (!out || out_cap == 0u) return 0u;
    out[0] = '\0';

    /* Resolve primary style to grab its prefix & suffix (CSS Counter Styles 3 §2:
     * prefix and suffix always come from the SPECIFIED style, even when fallback
     * generates the representation!). */
    LpResolvedStyle primary;
    LpResolveScratch primary_sc = { NULL, NULL };
    lp_cs_resolve_name(reg, style_name, &primary, &primary_sc);
    const char *pre = with_affixes ? (primary.prefix ? primary.prefix : "") : "";
    const char *suf = with_affixes ? (primary.suffix ? primary.suffix : ". ") : "";

    char rep[256];
    rep[0] = '\0';
    bool formatted = lp_cs_format_resolved_rep(&primary, value, rep, sizeof(rep));

    if (!formatted) {
        const char *visited[32];
        size_t vcnt = 0u;
        visited[vcnt++] = style_name ? style_name : "decimal";
        const char *fb_name = primary.fallback ? primary.fallback : "decimal";

        while (fb_name && vcnt < 32u) {
            bool cycle = false;
            for (size_t i = 0u; i < vcnt; i++) {
                if (lp_cs_names_match(visited[i], fb_name)) { cycle = true; break; }
            }
            if (cycle) break;
            visited[vcnt++] = fb_name;

            LpResolvedStyle fb;
            LpResolveScratch fb_sc = { NULL, NULL };
            lp_cs_resolve_name(reg, fb_name, &fb, &fb_sc);
            if (lp_cs_format_resolved_rep(&fb, value, rep, sizeof(rep))) {
                formatted = true;
                lp_cs_scratch_free(&fb_sc);
                break;
            }
            const char *next_fb = fb.fallback ? fb.fallback : "decimal";
            if (lp_cs_streq_ci(fb_name, "decimal")) {
                lp_cs_scratch_free(&fb_sc);
                break;
            }
            fb_name = next_fb;
            lp_cs_scratch_free(&fb_sc);
        }
    }

    if (!formatted) {
        snprintf(rep, sizeof(rep), "%d", (int)value);
    }

    size_t pos = 0u;
    pos = lp_cs_append(out, out_cap, pos, pre);
    pos = lp_cs_append(out, out_cap, pos, rep);
    pos = lp_cs_append(out, out_cap, pos, suf);
    lp_cs_scratch_free(&primary_sc);
    return pos < out_cap ? pos : (out_cap - 1u);
}

static size_t lp_cs_format_symbols_fn_internal(const char *symbols_fn,
                                               int32_t value,
                                               bool with_affixes,
                                               char *out,
                                               size_t out_cap) {
    if (!out || out_cap == 0u) return 0u;
    out[0] = '\0';

    LpCounterStyleDef def;
    if (!lp_cs_parse_symbols_fn(symbols_fn, &def)) {
        return lp_cs_format_by_name_internal(NULL, "decimal", value, with_affixes, out, out_cap);
    }

    LpResolvedStyle rs;
    LpResolveScratch sc = { NULL, NULL };
    lp_cs_init_decimal(&rs);
    (void)lp_cs_apply_def_to_resolved(&def, &rs, &sc);

    char rep[256];
    if (!lp_cs_format_resolved_rep(&rs, value, rep, sizeof(rep))) {
        snprintf(rep, sizeof(rep), "%d", (int)value);
    }

    size_t pos = 0u;
    if (with_affixes) pos = lp_cs_append(out, out_cap, pos, rs.prefix ? rs.prefix : "");
    pos = lp_cs_append(out, out_cap, pos, rep);
    if (with_affixes) pos = lp_cs_append(out, out_cap, pos, rs.suffix ? rs.suffix : " ");

    lp_cs_scratch_free(&sc);
    lp_cs_def_free(&def);
    return pos < out_cap ? pos : (out_cap - 1u);
}

/* ---- Public formatting entry points ---- */

size_t lp_counter_style_format_counter(const LpCounterStyleRegistry *reg,
                                       LpListStyleType type,
                                       const char *custom_or_symbols,
                                       int32_t value,
                                       char *out,
                                       size_t out_cap) {
    if (!out || out_cap == 0u) return 0u;
    out[0] = '\0';
    if (type == LP_LIST_STYLE_NONE) return 0u;
    if (type == LP_LIST_STYLE_SYMBOLS_FN && custom_or_symbols) {
        return lp_cs_format_symbols_fn_internal(custom_or_symbols, value, false, out, out_cap);
    }
    if (type == LP_LIST_STYLE_CUSTOM && custom_or_symbols && custom_or_symbols[0]) {
        return lp_cs_format_by_name_internal(reg, custom_or_symbols, value, false, out, out_cap);
    }
    const char *pre_name = lp_counter_style_predefined_name(type);
    if (pre_name && lp_counter_style_registry_has(reg, pre_name)) {
        return lp_cs_format_by_name_internal(reg, pre_name, value, false, out, out_cap);
    }
    return lp_list_format_counter(type, value, out, out_cap);
}

size_t lp_counter_style_format_marker(const LpCounterStyleRegistry *reg,
                                      LpListStyleType type,
                                      const char *custom_or_symbols,
                                      int32_t ordinal,
                                      char *out,
                                      size_t out_cap) {
    if (!out || out_cap == 0u) return 0u;
    out[0] = '\0';
    if (type == LP_LIST_STYLE_NONE || lp_list_style_is_symbol(type)) return 0u;
    if (type == LP_LIST_STYLE_STRING) {
        return lp_cs_append(out, out_cap, 0u, custom_or_symbols ? custom_or_symbols : "");
    }
    if (type == LP_LIST_STYLE_SYMBOLS_FN && custom_or_symbols) {
        return lp_cs_format_symbols_fn_internal(custom_or_symbols, ordinal, true, out, out_cap);
    }
    if (type == LP_LIST_STYLE_CUSTOM && custom_or_symbols && custom_or_symbols[0]) {
        return lp_cs_format_by_name_internal(reg, custom_or_symbols, ordinal, true, out, out_cap);
    }
    const char *pre_name = lp_counter_style_predefined_name(type);
    if (pre_name && lp_counter_style_registry_has(reg, pre_name)) {
        return lp_cs_format_by_name_internal(reg, pre_name, ordinal, true, out, out_cap);
    }
    return lp_list_format_marker(type, custom_or_symbols, ordinal, true, out, out_cap);
}
