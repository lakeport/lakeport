/*
 * Lakeport Desktop (Windows) — DirectWrite text measurer + drawing helpers
 *
 * Provides retained font/shaping callbacks for the shared C LpTextMeasurer using DirectWrite
 * (IDWriteFactory5, Windows 10 1703+), and exports a small extra API so a Direct2D host can paint
 * with the *identical* IDWriteTextLayout configuration that measurement used.
 *
 * Font lock
 *   - lp_measurer_register_fonts_dir() loads every *.ttf / *.otf in the directory (sorted by file
 *     name) into a PRIVATE in-memory font set (IDWriteInMemoryFontFileLoader +
 *     IDWriteFontSetBuilder1 -> IDWriteFontCollection1). Nothing is installed system-wide.
 *   - CSS family tokens resolve against that private collection first: "Ahem" -> Ahem.ttf,
 *     "Inter" / "LakeportSans" (and generic sans-serif, system-ui, ui-sans-serif, -apple-system,
 *     BlinkMacSystemFont, Segoe UI, Roboto) -> the bundled LakeportSans/Inter faces (file-stem
 *     aliases are recorded at registration time, so a family whose internal name differs from its
 *     file name still resolves). Unknown tokens fall through the list; the final fallback is the
 *     bundled sans face, then the system "Segoe UI".
 *
 * Metrics (W3C CSS Inline 3 §3.2)
 *   A = ascent * px / unitsPerEm, D = descent * px / unitsPerEm (DWRITE_FONT_METRICS of the resolved
 *   face, i.e. OS/2 typo metrics when USE_TYPO_METRICS is set). line-height: normal = A + D + lineGap.
 *   half-leading = (L - (A + D)) / 2. Every IDWriteTextLayout produced here uses
 *   DWRITE_LINE_SPACING_METHOD_UNIFORM with lineSpacing = L and baseline = half-leading + A, so each
 *   line box is exactly L tall and the layout can be drawn at the content-box top-left.
 *
 * Wrapping
 *   white-space is pre-processed exactly like CSS (normal/nowrap collapse spaces+newlines, pre-line
 *   collapses spaces only, pre/pre-wrap preserve). Wrapping uses DWRITE_WORD_WRAPPING_WHOLE_WORD
 *   (CSS overflow-wrap: normal never breaks inside a word). max_lines / line-clamp clamps the line
 *   count; ellipsis trimming is configured on the layout for painting.
 *
 * Caching
 *   measure / min-content results are memoised in an LRU cache keyed by the exact prepared text,
 *   resolved font, size, weight, style, letter-spacing, white-space, max width and max lines.
 */
#ifndef LAKEPORT_TEXT_DWRITE_H
#define LAKEPORT_TEXT_DWRITE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "layout_win.h"

#ifdef __cplusplus
struct IDWriteFactory;
struct IDWriteFontCollection;
struct IDWriteTextFormat;
struct IDWriteTextLayout;
extern "C" {
#else
typedef struct IDWriteFactory IDWriteFactory;
typedef struct IDWriteFontCollection IDWriteFontCollection;
typedef struct IDWriteTextFormat IDWriteTextFormat;
typedef struct IDWriteTextLayout IDWriteTextLayout;
#endif

/* Resolved typography for one computed style (all values in CSS px). */
typedef struct {
    float    font_px;            /* cs->font_size * font_scale */
    float    ascent_px;          /* A */
    float    descent_px;         /* D */
    float    line_gap_px;
    float    line_height_px;     /* used CSS line-height L */
    float    half_leading;       /* (L - (A + D)) / 2 */
    float    baseline_px;        /* half_leading + A: baseline offset from each line-box top */
    uint32_t units_per_em;
    bool     private_font;       /* resolved from the bundled private collection */
    const char *family_utf8;    /* borrowed until provider cache eviction or release */
    /* Filled only by lp_dwrite_create_text_layout: */
    int32_t  lines;              /* laid-out lines after max_lines/line-clamp */
    float    width;              /* same width lp_measurer_measure reports */
    float    height;             /* lines * L */
    float    indent_px;          /* resolved CSS text-indent in px (signed) */
    uint32_t indent_prefix;      /* 1 when U+FFFC indent spacer is prepended on line 0 */
    float    underline_pos_px;   /* positive px below baseline from font underlinePosition */
    float    underline_thick_px; /* font underlineThickness in CSS px */
} LpDwTextInfo;

/* Borrowed (no AddRef) shared factory; it is an IDWriteFactory5 (QueryInterface for newer). */
IDWriteFactory        *lp_dwrite_factory(LpTextMeasurer *tm);
/* Borrowed private collection of bundled fonts (NULL until fonts are registered). */
IDWriteFontCollection *lp_dwrite_private_collection(LpTextMeasurer *tm);

/* Registers stylesheet @font-face rules matching viewport into an isolated in-memory
 * DirectWrite font collection. Passing NULL sheet clears stylesheet @font-face rules. */
bool lp_measurer_register_font_faces(LpTextMeasurer *tm,
                                     const LpCssStylesheet *sheet,
                                     LpViewport viewport,
                                     const char *base_dir);

/* Resolves font + line metrics for a computed style. Returns false if no font could be resolved. */
bool lp_dwrite_resolve_style(LpTextMeasurer *tm, const LpComputedStyle *cs, LpDwTextInfo *out_info);

/* New reference. Format configured (family, collection, weight, style, size, uniform line spacing,
 * alignment, wrapping) exactly like the measurer. Release with lp_dwrite_release. */
IDWriteTextFormat *lp_dwrite_create_text_format(LpTextMeasurer *tm,
                                                const LpComputedStyle *cs,
                                                LpDwTextInfo *out_info);

/* New reference. The same layout object measurement uses: prepared (white-space processed) text,
 * letter-spacing, decorations, trimming/ellipsis, max_lines. For painting pass the node's
 * content-box width as max_width_px (INFINITY / <= 0 means unconstrained) and draw at the
 * content-box top-left: line boxes start at y = 0. Release with lp_dwrite_release. */
IDWriteTextLayout *lp_dwrite_create_text_layout(LpTextMeasurer *tm,
                                                const char *utf8_transformed,
                                                const LpComputedStyle *cs,
                                                float max_width_px,
                                                int32_t max_lines,
                                                LpDwTextInfo *out_info);

/* Same as lp_dwrite_create_text_layout, plus when CSS text-indent is negative and wraps across
 * multiple lines, splits line 0 into the returned layout (drawn at x + info.indent_px) and the
 * remaining lines into *out_tail_layout (drawn at x, y + info.line_height_px). */
IDWriteTextLayout *lp_dwrite_create_text_layout_split(LpTextMeasurer *tm,
                                                      const char *utf8_transformed,
                                                      const LpComputedStyle *cs,
                                                      float max_width_px,
                                                      int32_t max_lines,
                                                      LpDwTextInfo *out_info,
                                                      IDWriteTextLayout **out_tail_layout);

/* IUnknown::Release on any COM object returned above (NULL-safe). */
void lp_dwrite_release(void *com_object);

/* CSS white-space processing used before handing text to DirectWrite. Returns malloc'd UTF-8. */
char *lp_dwrite_prepare_text(const char *utf8, LpWhiteSpace ws);

/* Diagnostics: number of registered font files, cache hits/misses. */
size_t lp_dwrite_font_file_count(LpTextMeasurer *tm);
void   lp_dwrite_cache_stats(LpTextMeasurer *tm, uint64_t *hits, uint64_t *misses);
/* Writes "family|upem|ascent|descent|lineGap|file" lines for each registered file (diagnostics). */
size_t lp_dwrite_describe_fonts(LpTextMeasurer *tm, char *out, size_t out_cap);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_TEXT_DWRITE_H */
