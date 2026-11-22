/*
 * Lakeport CSS Pseudo-Elements Level 4 pure helpers (M8f):
 *   ::first-letter typographic unit extraction, ::first-line / ::first-letter
 *   block-container eligibility, and safe UTF-8 codepoint decoding.
 * No platform or drawing dependencies.
 */
#ifndef LAKEPORT_LP_PSEUDO4_NATIVE_H
#define LAKEPORT_LP_PSEUDO4_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Safe UTF-8 decoder: reads one codepoint at *pos, advances *pos by >= 1,
 * writes decoded scalar value (or U+FFFD on invalid bytes) to *out_cp.
 * Returns false if *pos >= len. */
bool lp_pseudo4_utf8_next(const char *s, size_t len, size_t *pos, uint32_t *out_cp);

/* Returns true if cp is Unicode punctuation eligible for CSS Pseudo-Elements 4
 * §2.2 ::first-letter leading/trailing inclusion (Ps, Pe, Pi, Pf, Po, Pd).
 * Mathematical/currency/modifier symbols (e.g. '>', '$', '+') return false. */
bool lp_pseudo4_is_punctuation(uint32_t cp);

/* Returns true if cp is a Unicode combining mark / variation selector that
 * attaches to the preceding base character in an extended grapheme cluster. */
bool lp_pseudo4_is_combining(uint32_t cp);

/* Finds the UTF-8 byte span [out_start, out_end) of the CSS Pseudo-Elements 4
 * §2.2 ::first-letter typographic unit inside utf8[0..len).
 * - Skips leading collapsible ASCII whitespace unless preserve_leading_ws is true.
 * - Includes leading punctuation (and spaces between leading punctuation and the
 *   first base character, matching Blink/Chrome), the first base grapheme cluster
 *   (base + combining marks), and any immediately adjacent trailing punctuation.
 * - Returns false when no non-punctuation, non-whitespace base character exists
 *   (e.g. "", "   ", "..."). */
bool lp_pseudo4_find_first_letter(const char *utf8, size_t len,
                                  bool preserve_leading_ws,
                                  size_t *out_start, size_t *out_end);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_PSEUDO4_NATIVE_H */
