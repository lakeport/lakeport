/*
 * Lakeport CSS Pseudo-Elements Level 4 pure helpers implementation (M8f).
 * Included into lp_native_pure.c so all 4 native targets share one implementation.
 */
#include "lp_pseudo4_native.h"

bool lp_pseudo4_utf8_next(const char *s, size_t len, size_t *pos, uint32_t *out_cp) {
    if (!s || !pos || *pos >= len) return false;
    size_t i = *pos;
    uint8_t b0 = (uint8_t)s[i];
    if (b0 < 0x80u) {
        *pos = i + 1;
        if (out_cp) *out_cp = (uint32_t)b0;
        return true;
    }
    if ((b0 & 0xE0u) == 0xC0u && i + 1 < len) {
        uint8_t b1 = (uint8_t)s[i + 1];
        if ((b1 & 0xC0u) == 0x80u) {
            uint32_t cp = ((uint32_t)(b0 & 0x1Fu) << 6) | (uint32_t)(b1 & 0x3Fu);
            if (cp >= 0x80u) {
                *pos = i + 2;
                if (out_cp) *out_cp = cp;
                return true;
            }
        }
    } else if ((b0 & 0xF0u) == 0xE0u && i + 2 < len) {
        uint8_t b1 = (uint8_t)s[i + 1];
        uint8_t b2 = (uint8_t)s[i + 2];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
            uint32_t cp = ((uint32_t)(b0 & 0x0Fu) << 12) |
                          ((uint32_t)(b1 & 0x3Fu) << 6) |
                          (uint32_t)(b2 & 0x3Fu);
            if (cp >= 0x800u && !(cp >= 0xD800u && cp <= 0xDFFFu)) {
                *pos = i + 3;
                if (out_cp) *out_cp = cp;
                return true;
            }
        }
    } else if ((b0 & 0xF8u) == 0xF0u && i + 3 < len) {
        uint8_t b1 = (uint8_t)s[i + 1];
        uint8_t b2 = (uint8_t)s[i + 2];
        uint8_t b3 = (uint8_t)s[i + 3];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u && (b3 & 0xC0u) == 0x80u) {
            uint32_t cp = ((uint32_t)(b0 & 0x07u) << 18) |
                          ((uint32_t)(b1 & 0x3Fu) << 12) |
                          ((uint32_t)(b2 & 0x3Fu) << 6) |
                          (uint32_t)(b3 & 0x3Fu);
            if (cp >= 0x10000u && cp <= 0x10FFFFu) {
                *pos = i + 4;
                if (out_cp) *out_cp = cp;
                return true;
            }
        }
    }
    *pos = i + 1;
    if (out_cp) *out_cp = 0xFFFDu;
    return true;
}

static bool lp_pseudo4_is_ascii_ws(uint32_t cp) {
    return cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r' || cp == '\f';
}

bool lp_pseudo4_is_punctuation(uint32_t cp) {
    if (cp < 0x80u) {
        switch (cp) {
            case '!': case '"': case '#': case '%': case '&': case '\'':
            case '(': case ')': case '*': case ',': case '-': case '.':
            case '/': case ':': case ';': case '?': case '@': case '[':
            case '\\': case ']': case '{': case '}':
                return true;
            default:
                return false;
        }
    }
    if (cp == 0x00A1u || cp == 0x00A7u || cp == 0x00ABu ||
        cp == 0x00B6u || cp == 0x00B7u || cp == 0x00BBu || cp == 0x00BFu) {
        return true;
    }
    if ((cp >= 0x2010u && cp <= 0x2027u) ||
        (cp >= 0x2030u && cp <= 0x205Eu) ||
        (cp >= 0x2E00u && cp <= 0x2E5Du)) {
        return true;
    }
    if ((cp >= 0x3001u && cp <= 0x3003u) ||
        (cp >= 0x3008u && cp <= 0x3011u) ||
        (cp >= 0x3014u && cp <= 0x301Fu) ||
        cp == 0x3030u || cp == 0x30A0u || cp == 0x30FBu) {
        return true;
    }
    if ((cp >= 0xFF01u && cp <= 0xFF03u) ||
        (cp >= 0xFF05u && cp <= 0xFF0Au) ||
        (cp >= 0xFF0Cu && cp <= 0xFF0Fu) ||
        cp == 0xFF1Au || cp == 0xFF1Bu || cp == 0xFF1Fu || cp == 0xFF20u ||
        (cp >= 0xFF3Bu && cp <= 0xFF3Du) || cp == 0xFF5Bu || cp == 0xFF5Du ||
        (cp >= 0xFF5Fu && cp <= 0xFF65u)) {
        return true;
    }
    return false;
}

bool lp_pseudo4_is_combining(uint32_t cp) {
    if ((cp >= 0x0300u && cp <= 0x036Fu) ||
        (cp >= 0x1AB0u && cp <= 0x1AFFu) ||
        (cp >= 0x1DC0u && cp <= 0x1DFFu) ||
        (cp >= 0x20D0u && cp <= 0x20FFu) ||
        (cp >= 0xFE00u && cp <= 0xFE0Fu) ||
        (cp >= 0xFE20u && cp <= 0xFE2Fu)) {
        return true;
    }
    return false;
}

bool lp_pseudo4_find_first_letter(const char *utf8, size_t len,
                                  bool preserve_leading_ws,
                                  size_t *out_start, size_t *out_end) {
    if (!utf8 || len == 0) return false;
    size_t pos = 0;
    uint32_t cp = 0;

    if (!preserve_leading_ws) {
        while (pos < len) {
            size_t next = pos;
            if (!lp_pseudo4_utf8_next(utf8, len, &next, &cp)) break;
            if (!lp_pseudo4_is_ascii_ws(cp)) break;
            pos = next;
        }
    }
    if (pos >= len) return false;

    size_t start = pos;
    bool saw_leading_punct = false;

    /* Consume optional leading punctuation (and spaces separating leading
     * punctuation from the first base character, e.g. "--- hello" -> "--- h"). */
    while (pos < len) {
        size_t next = pos;
        if (!lp_pseudo4_utf8_next(utf8, len, &next, &cp)) return false;
        if (lp_pseudo4_is_punctuation(cp)) {
            saw_leading_punct = true;
            pos = next;
            continue;
        }
        if (saw_leading_punct && !preserve_leading_ws && lp_pseudo4_is_ascii_ws(cp)) {
            pos = next;
            continue;
        }
        if (lp_pseudo4_is_ascii_ws(cp)) {
            /* Preserved leading whitespace with no base char yet -> no ::first-letter */
            return false;
        }
        /* Found the first base character! */
        pos = next;
        goto found_base;
    }
    return false;

found_base:
    /* Consume any combining marks / variation selectors attached to the base character. */
    while (pos < len) {
        size_t next = pos;
        if (!lp_pseudo4_utf8_next(utf8, len, &next, &cp)) break;
        if (!lp_pseudo4_is_combining(cp)) break;
        pos = next;
    }

    /* Consume any immediately adjacent trailing punctuation (e.g. '"A"' -> '"A"'). */
    while (pos < len) {
        size_t next = pos;
        if (!lp_pseudo4_utf8_next(utf8, len, &next, &cp)) break;
        if (!lp_pseudo4_is_punctuation(cp)) break;
        pos = next;
    }

    if (out_start) *out_start = start;
    if (out_end) *out_end = pos;
    return pos > start;
}
