#ifndef LP_HYPHEN_NATIVE_H
#define LP_HYPHEN_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Writing Modes Level 3 unicode-bidi modes (matches LpUnicodeBidi in lpcss_native.h) */
#define LP_UBIDI_MODE_NORMAL           0u
#define LP_UBIDI_MODE_EMBED            1u
#define LP_UBIDI_MODE_ISOLATE          2u
#define LP_UBIDI_MODE_BIDI_OVERRIDE    3u
#define LP_UBIDI_MODE_ISOLATE_OVERRIDE 4u
#define LP_UBIDI_MODE_PLAINTEXT        5u

/* RFC 4647 Extended Filtering for CSS Selectors Level 4 `:lang(<language-range>#)`.
 * Matches BCP 47 tag `lang` (e.g. "de-CH", "zh-Hant-TW") against `range`
 * (e.g. "de", "de-CH", "*-CH", "zh-TW", "*-Latn"). Case-insensitive ASCII. */
bool lp_lang_matches_range(const char *lang, const char *range);

/* Maps a BCP 47 language tag (e.g. "de-DE", "en-GB", "fr-CA", "no", "nn-NO")
 * to its canonical supported hyphenation locale code ("en", "de", "it", "fr",
 * "es", "pt", "nl", "sv", "da", "nb", "pl", "fi"), or NULL if empty/unsupported. */
const char *lp_hyphen_locale_canonical(const char *lang);

/* Multi-locale Liang/TeX hyphenation & CSS Text 3/4 `hyphens` + `hyphenate-limit-chars`:
 *  - NONE (0): strips U+00AD soft hyphens.
 *  - MANUAL (1): preserves input unchanged.
 *  - AUTO (2): when `lang` resolves to a supported locale, inserts U+00AD soft hyphens
 *    at Liang/TeX break points respecting `min_word`, `min_before`, `min_after`
 *    (0 means `auto`: word=5, before=locale.leftmin, after=locale.rightmin).
 *    When `lang` is empty or unsupported, preserves explicit U+00AD only (CSS Text 3 §5.4).
 * If out is NULL or out_cap == 0, returns required byte length (excluding NUL). */
size_t lp_text_prepare_hyphens_ex(const char *utf8,
                                  size_t len,
                                  uint8_t hyphens_mode,
                                  const char *lang,
                                  uint8_t min_word,
                                  uint8_t min_before,
                                  uint8_t min_after,
                                  char *out,
                                  size_t out_cap);

/* CSS Writing Modes Level 3 `unicode-bidi` control wrapper.
 * Wraps UTF-8 text in Unicode BiDi control characters (LRI/RLI/FSI/LRO/RLO/LRE/RLE + PDF/PDI)
 * when unicode_bidi != LP_UBIDI_MODE_NORMAL.
 * If out is NULL or out_cap == 0, returns required byte length (excluding NUL). */
size_t lp_text_prepare_bidi(const char *utf8,
                            size_t len,
                            bool direction_rtl,
                            uint8_t unicode_bidi,
                            char *out,
                            size_t out_cap);

/* Computes CSS Fonts Level 5 `font-size-adjust` scale factor `target / actual`
 * safely clamped to [0.1, 10.0], returning 1.0 if either ratio is non-positive/non-finite. */
float lp_font_size_adjust_scale(float target_aspect, float actual_aspect);

#ifdef __cplusplus
}
#endif

#endif /* LP_HYPHEN_NATIVE_H */
