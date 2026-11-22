/*
 * Shared pure-C11 implementation for CSS Lists Level 3 & CSS Tables Level 3 / CSS 2.2 §17.
 * Included by lp_native_pure.c.
 */
#include "lp_list_table_native.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

bool lp_list_style_is_symbol(LpListStyleType type) {
    return type == LP_LIST_STYLE_DISC ||
           type == LP_LIST_STYLE_CIRCLE ||
           type == LP_LIST_STYLE_SQUARE;
}

static size_t lp_list_append_str(char *out, size_t out_cap, size_t pos, const char *s) {
    if (!s) return pos;
    while (*s) {
        if (pos + 1 < out_cap) out[pos] = *s;
        pos++;
        s++;
    }
    if (out_cap > 0) out[pos < out_cap ? pos : out_cap - 1] = '\0';
    return pos;
}

static size_t lp_list_format_roman(int32_t n, bool upper, char *out, size_t out_cap) {
    static const int32_t vals[] = { 1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1 };
    static const char *const lo[] = { "m", "cm", "d", "cd", "c", "xc", "l", "xl", "x", "ix", "v", "iv", "i" };
    static const char *const hi[] = { "M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I" };
    const char *const *syms = upper ? hi : lo;
    size_t pos = 0;
    if (out_cap > 0) out[0] = '\0';
    for (size_t i = 0; i < sizeof(vals) / sizeof(vals[0]); i++) {
        while (n >= vals[i]) {
            pos = lp_list_append_str(out, out_cap, pos, syms[i]);
            n -= vals[i];
        }
    }
    return pos;
}

static size_t lp_list_format_alpha(int32_t n, bool upper, char *out, size_t out_cap) {
    /* CSS Counter Styles 3 §3.1.4 alphabetic (bijective base-26, 1 -> a, 26 -> z, 27 -> aa) */
    char rev[16];
    size_t rlen = 0;
    int32_t v = n;
    char base = upper ? 'A' : 'a';
    while (v > 0 && rlen < sizeof(rev)) {
        v -= 1;
        rev[rlen++] = (char)(base + (v % 26));
        v /= 26;
    }
    size_t pos = 0;
    if (out_cap > 0) out[0] = '\0';
    while (rlen > 0) {
        char ch[2] = { rev[--rlen], '\0' };
        pos = lp_list_append_str(out, out_cap, pos, ch);
    }
    return pos;
}

size_t lp_list_format_marker(LpListStyleType type,
                             const char *custom_str,
                             int32_t ordinal,
                             bool include_trailing_space,
                             char *out,
                             size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    if (type == LP_LIST_STYLE_NONE || lp_list_style_is_symbol(type)) return 0;

    if (type == LP_LIST_STYLE_STRING) {
        /* CSS Lists 3: <string> marker renders verbatim with no automatic suffix or space. */
        return lp_list_append_str(out, out_cap, 0, custom_str ? custom_str : "");
    }
    if (type == LP_LIST_STYLE_DISCLOSURE_CLOSED) {
        size_t pos = lp_list_append_str(out, out_cap, 0, "\xE2\x96\xB8"); /* U+25B8 ▸ */
        if (include_trailing_space) pos = lp_list_append_str(out, out_cap, pos, " ");
        return pos;
    }
    if (type == LP_LIST_STYLE_DISCLOSURE_OPEN) {
        size_t pos = lp_list_append_str(out, out_cap, 0, "\xE2\x96\xBE"); /* U+25BE ▾ */
        if (include_trailing_space) pos = lp_list_append_str(out, out_cap, pos, " ");
        return pos;
    }

    char body[64];
    body[0] = '\0';
    if (type == LP_LIST_STYLE_DECIMAL_LEADING_ZERO) {
        if (ordinal >= 0 && ordinal < 10) {
            snprintf(body, sizeof(body), "0%d", (int)ordinal);
        } else if (ordinal < 0 && ordinal > -10) {
            snprintf(body, sizeof(body), "-0%d", (int)(-ordinal));
        } else {
            snprintf(body, sizeof(body), "%d", (int)ordinal);
        }
    } else if (type == LP_LIST_STYLE_LOWER_ROMAN || type == LP_LIST_STYLE_UPPER_ROMAN) {
        if (ordinal >= 1 && ordinal <= 3999) {
            lp_list_format_roman(ordinal, type == LP_LIST_STYLE_UPPER_ROMAN, body, sizeof(body));
        } else {
            snprintf(body, sizeof(body), "%d", (int)ordinal);
        }
    } else if (type == LP_LIST_STYLE_LOWER_ALPHA || type == LP_LIST_STYLE_UPPER_ALPHA) {
        if (ordinal >= 1) {
            lp_list_format_alpha(ordinal, type == LP_LIST_STYLE_UPPER_ALPHA, body, sizeof(body));
        } else {
            snprintf(body, sizeof(body), "%d", (int)ordinal);
        }
    } else {
        /* LP_LIST_STYLE_DECIMAL */
        snprintf(body, sizeof(body), "%d", (int)ordinal);
    }

    size_t pos = lp_list_append_str(out, out_cap, 0, body);
    pos = lp_list_append_str(out, out_cap, pos, include_trailing_space ? ". " : ".");
    return pos;
}

size_t lp_list_format_counter(LpListStyleType type,
                              int32_t value,
                              char *out,
                              size_t out_cap) {
    if (!out || out_cap == 0) return 0;
    out[0] = '\0';
    switch (type) {
        case LP_LIST_STYLE_NONE:
            return 0;
        case LP_LIST_STYLE_DISC:
            return lp_list_append_str(out, out_cap, 0, "\xE2\x80\xA2"); /* U+2022 • */
        case LP_LIST_STYLE_CIRCLE:
            return lp_list_append_str(out, out_cap, 0, "\xE2\x97\xA6"); /* U+25E6 ◦ */
        case LP_LIST_STYLE_SQUARE:
            return lp_list_append_str(out, out_cap, 0, "\xE2\x96\xAA"); /* U+25AA ▪ */
        case LP_LIST_STYLE_DISCLOSURE_CLOSED:
            return lp_list_append_str(out, out_cap, 0, "\xE2\x96\xB8"); /* U+25B8 ▸ */
        case LP_LIST_STYLE_DISCLOSURE_OPEN:
            return lp_list_append_str(out, out_cap, 0, "\xE2\x96\xBE"); /* U+25BE ▾ */
        case LP_LIST_STYLE_DECIMAL_LEADING_ZERO: {
            char body[64];
            if (value >= 0 && value < 10) {
                snprintf(body, sizeof(body), "0%d", (int)value);
            } else if (value < 0 && value > -10) {
                snprintf(body, sizeof(body), "-0%d", (int)(-value));
            } else {
                snprintf(body, sizeof(body), "%d", (int)value);
            }
            return lp_list_append_str(out, out_cap, 0, body);
        }
        case LP_LIST_STYLE_LOWER_ROMAN:
        case LP_LIST_STYLE_UPPER_ROMAN: {
            char body[64];
            if (value >= 1 && value <= 3999) {
                lp_list_format_roman(value, type == LP_LIST_STYLE_UPPER_ROMAN, body, sizeof(body));
            } else {
                snprintf(body, sizeof(body), "%d", (int)value);
            }
            return lp_list_append_str(out, out_cap, 0, body);
        }
        case LP_LIST_STYLE_LOWER_ALPHA:
        case LP_LIST_STYLE_UPPER_ALPHA: {
            char body[64];
            if (value >= 1) {
                lp_list_format_alpha(value, type == LP_LIST_STYLE_UPPER_ALPHA, body, sizeof(body));
            } else {
                snprintf(body, sizeof(body), "%d", (int)value);
            }
            return lp_list_append_str(out, out_cap, 0, body);
        }
        case LP_LIST_STYLE_DECIMAL:
        case LP_LIST_STYLE_STRING:
        case LP_LIST_STYLE_CUSTOM:
        case LP_LIST_STYLE_SYMBOLS_FN:
        default: {
            char body[64];
            snprintf(body, sizeof(body), "%d", (int)value);
            return lp_list_append_str(out, out_cap, 0, body);
        }
    }
}

void lp_list_symbol_metrics(float font_size,
                            float line_height,
                            bool is_inside,
                            float *out_size,
                            float *out_offset_x,
                            float *out_offset_y,
                            float *out_advance_w) {
    float fs = (isfinite(font_size) && font_size > 0.0f) ? font_size : 16.0f;
    float lh = (isfinite(line_height) && line_height > 0.0f) ? line_height : fs * 1.2f;
    /* Empirically matched to Blink / Chrome 156:
     * 16px/24px -> size=5.0, offset_y=10.0, outside offset_x=-13.5
     * 24px/32px -> size=7.5, offset_y=13.0, outside offset_x=-18.0 */
    float sz = floorf(fs * 0.3125f * 2.0f + 0.5f) * 0.5f;
    if (sz < 2.0f) sz = 2.0f;
    float half_leading = (lh - fs) * 0.5f;
    float oy = half_leading + fs * 0.375f;
    float ox = 0.0f;
    float adv = 0.0f;
    if (is_inside) {
        ox = 0.0f;
        /* Blink reserves marker bullet + ~1em trailing gap for inside symbol markers. */
        adv = sz + fs * 1.0f;
    } else {
        float gap = floorf((fs * 0.25f + 4.5f) * 2.0f + 0.5f) * 0.5f;
        if (gap < 3.0f) gap = 3.0f;
        ox = -(sz + gap);
        adv = 0.0f;
    }
    if (out_size)      *out_size = sz;
    if (out_offset_x)  *out_offset_x = ox;
    if (out_offset_y)  *out_offset_y = oy;
    if (out_advance_w) *out_advance_w = adv;
}

static int lp_table_border_style_rank(uint8_t style) {
    /* LpBorderStyle: 0=none, 1=solid, 2=dashed, 3=dotted, 4=hidden */
    switch (style) {
        case 1:  return 3; /* solid */
        case 2:  return 2; /* dashed */
        case 3:  return 1; /* dotted */
        default: return 0; /* none / hidden */
    }
}

static bool lp_table_cand_is_active(const LpCollapsedBorderCand *c) {
    return c && !c->hidden && c->style != 0 && c->style != 4 && isfinite(c->width) && c->width > 1e-4f;
}

int lp_table_border_priority_rank(const LpCollapsedBorderCand *c) {
    if (!lp_table_cand_is_active(c)) return 0;
    int w_q = (int)floorf(c->width * 16.0f + 0.5f);
    if (w_q > 100000) w_q = 100000;
    int s_r = lp_table_border_style_rank(c->style);
    int o_r = (int)(c->origin & 0x0Fu);
    return (w_q << 8) | (s_r << 4) | o_r;
}

LpCollapsedBorderCand lp_table_resolve_border_conflict(LpCollapsedBorderCand a,
                                                       LpCollapsedBorderCand b) {
    /* CSS 2.2 §17.6.2.1 Rule 1: border-style: hidden suppresses all borders on this edge. */
    if (a.hidden || a.style == 4 || b.hidden || b.style == 4) {
        LpCollapsedBorderCand h = { 0.0f, 4, 0u, LP_TBL_BORDER_ORIGIN_NONE, true };
        return h;
    }
    bool a_ok = lp_table_cand_is_active(&a);
    bool b_ok = lp_table_cand_is_active(&b);
    if (!a_ok && !b_ok) {
        LpCollapsedBorderCand z = { 0.0f, 0, 0u, LP_TBL_BORDER_ORIGIN_NONE, false };
        return z;
    }
    if (a_ok && !b_ok) return a;
    if (!a_ok && b_ok) return b;

    /* Rule 3: wider border wins. */
    if (a.width > b.width + 1e-4f) return a;
    if (b.width > a.width + 1e-4f) return b;

    /* Rule 4: style precedence (solid > dashed > dotted). */
    int sa = lp_table_border_style_rank(a.style);
    int sb = lp_table_border_style_rank(b.style);
    if (sa != sb) return sa > sb ? a : b;

    /* Rule 5 & 6: element origin precedence (cell > row > row-group > col > col-group > table;
     * for equal elements in LTR, left/top cell wins over right/bottom cell). */
    return (a.origin >= b.origin) ? a : b;
}

void lp_table_half_border_split(float width, float *out_before, float *out_after) {
    float w = (isfinite(width) && width > 0.0f) ? width : 0.0f;
    /* Integer-friendly half split matching Blink collapsed border rounding:
     * even W -> W/2 + W/2; odd integer W -> floor(W/2) + ceil(W/2) (e.g. 1 -> 0 + 1, 3 -> 1 + 2). */
    float before = floorf(w * 0.5f);
    float after = w - before;
    if (out_before) *out_before = before;
    if (out_after)  *out_after = after;
}
