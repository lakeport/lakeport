/*
 * Lakeport Native — Pure C11 M7e Typography, Multi-column & Float Helpers
 *
 * Shared across Linux (Cairo/Pango), Windows (Direct2D/DirectWrite),
 * Apple (CoreGraphics/CoreText), and Android (Skia/JNI).
 */
#ifndef LP_MULTICOL_FLOAT_NATIVE_H
#define LP_MULTICOL_FLOAT_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LP_MAX_FONT_FEATURES   16u
#define LP_MAX_FONT_VARIATIONS 16u

/* CSS Fonts 4 font-variant-numeric bitmask (0 == normal) */
#define LP_FVN_LINING_NUMS         0x01u
#define LP_FVN_OLDSTYLE_NUMS       0x02u
#define LP_FVN_PROPORTIONAL_NUMS   0x04u
#define LP_FVN_TABULAR_NUMS        0x08u
#define LP_FVN_DIAGONAL_FRACTIONS  0x10u
#define LP_FVN_STACKED_FRACTIONS   0x20u
#define LP_FVN_ORDINAL             0x40u
#define LP_FVN_SLASHED_ZERO        0x80u

/* CSS Text 3 hyphens (matches LpHyphens in lpcss_native.h) */
#define LP_HYPHENS_MODE_NONE    0u
#define LP_HYPHENS_MODE_MANUAL  1u
#define LP_HYPHENS_MODE_AUTO    2u

/* Clear side bitmask for lp_float_clear_y */
#define LP_FLOAT_CLEAR_LEFT  0x01u
#define LP_FLOAT_CLEAR_RIGHT 0x02u
#define LP_FLOAT_CLEAR_BOTH  0x03u

typedef struct {
    char    tag[4];
    int32_t value;
} LpFontFeature;

typedef struct {
    char  tag[4];
    float value;
} LpFontVariation;

typedef struct {
    int32_t col_count;
    float   col_width;
    float   col_gap;
    bool    is_multicol;
} LpMulticolGeometry;

typedef struct {
    float x;
    float y;
    float w;
    float h;
} LpColumnRuleRect;

#define LP_FLOAT_TRACKER_MAX 64u

/* Optional CSS Shapes Level 1 horizontal-band callback (float margin-box coords). */
typedef bool (*LpFloatShapeBandFn)(const void *shape,
                                   float y0,
                                   float y1,
                                   float *out_x0,
                                   float *out_x1);

typedef struct {
    float              x0;
    float              y0;
    float              x1;
    float              y1;
    bool               is_right;
    bool               shape_borrowed;
    const void        *shape;
    LpFloatShapeBandFn shape_fn;
} LpFloatRect;

typedef struct {
    LpFloatRect items[LP_FLOAT_TRACKER_MAX];
    size_t      count;
    float       last_top;
} LpFloatTracker;

/* Formats merged OpenType features from font-variant-numeric + font-feature-settings
 * (explicit font-feature-settings wins on colliding tags per CSS Fonts 4 §6.12).
 * Output format: `"tnum" 1, "zero" 1` (compatible with Pango & Android Paint).
 * Returns byte length written (excluding NUL). */
size_t lp_font_format_features(uint8_t fvn_flags,
                               const LpFontFeature *features,
                               size_t feature_count,
                               char *out,
                               size_t out_cap);

/* Resolves merged OpenType feature list into a structured array (for DirectWrite / CoreText).
 * Returns number of entries written (<= out_cap). */
size_t lp_font_resolve_features(uint8_t fvn_flags,
                                const LpFontFeature *features,
                                size_t feature_count,
                                LpFontFeature *out,
                                size_t out_cap);

/* Inspects raw GSUB table bytes (e.g. from DirectWrite TryGetFontTable / CoreText CTFontCopyTable)
 * or raw SFNT (TTF/OTF/TTC) bytes to check if GSUB advertises a 4-byte OpenType feature tag. */
bool lp_font_gsub_table_has_feature(const uint8_t *gsub, size_t gsub_len, const char tag[4]);
bool lp_font_sfnt_has_gsub_feature(const uint8_t *sfnt, size_t len, const char tag[4]);

/* Synthesized small-caps mode per CSS Fonts Level 4 §6.5 & font-synthesis-small-caps. */
typedef enum {
    LP_SC_SYNTH_NONE       = 0,
    LP_SC_SYNTH_LOWER_ONLY = 1, /* small-caps / petite-caps: lowercase -> uppercase @ 0.7x */
    LP_SC_SYNTH_ALL_CASE   = 2  /* all-small-caps / all-petite-caps: all letters -> uppercase @ 0.7x */
} LpSmallCapsSynthMode;

#define LP_SMALL_CAPS_SYNTH_SCALE 0.7f

typedef struct {
    size_t byte_start;
    size_t byte_len;
    bool   is_small_cap;
} LpSmallCapsRun;

/* Transforms UTF-8 `text` for synthesized small-caps (`mode != LP_SC_SYNTH_NONE`).
 * Writes uppercased UTF-8 into `out_text` (NUL-terminated if `out_text_cap > 0`) and
 * populates `runs` (up to `runs_cap`) with contiguous runs marked `is_small_cap`.
 * Returns required output byte length (excluding NUL). */
size_t lp_font_build_small_caps_runs(const char *text, size_t text_len,
                                     LpSmallCapsSynthMode mode,
                                     char *out_text, size_t out_text_cap,
                                     LpSmallCapsRun *runs, size_t runs_cap,
                                     size_t *out_run_count);

/* Formats OpenType variation settings `"wght" 650, "wdth" 85` (compatible with Pango & Android).
 * Returns byte length written (excluding NUL). */
size_t lp_font_format_variations(const LpFontVariation *vars,
                                 size_t var_count,
                                 char *out,
                                 size_t out_cap);

/* Maps CSS font-stretch percentage (50..200) to OpenType usWidthClass / DWRITE_FONT_STRETCH (1..9).
 * 1=ultra-condensed(50%), 2=extra-condensed(62.5%), 3=condensed(75%), 4=semi-condensed(87.5%),
 * 5=normal(100%), 6=semi-expanded(112.5%), 7=expanded(125%), 8=extra-expanded(150%), 9=ultra-expanded(200%). */
int32_t lp_font_stretch_to_class(float stretch_pct);

/* Maps CSS font-stretch percentage to CoreText kCTFontWidthTrait (-0.4 .. +0.4, 0.0 == 100%). */
float lp_font_stretch_to_ct_width_trait(float stretch_pct);

/* Applies CSS Text 3 `hyphens` mode to UTF-8 text:
 *  - NONE: strips U+00AD soft hyphens so no backend breaks on them.
 *  - MANUAL: preserves input bytes unchanged.
 *  - AUTO: preserves explicit U+00AD and inserts deterministic U+00AD break points
 *    into long ASCII alphabetic words (>= 6 letters).
 * If out is NULL or out_cap == 0, computes and returns required byte length (excluding NUL).
 * Otherwise writes up to out_cap - 1 bytes + NUL and returns total required length. */
size_t lp_text_prepare_hyphens(const char *utf8,
                               size_t len,
                               uint8_t hyphens_mode,
                               char *out,
                               size_t out_cap);

/* CSS Text 3/4 line-break modes (matches LpLineBreak in lpcss_native.h) */
#define LP_LINE_BREAK_MODE_AUTO     0u
#define LP_LINE_BREAK_MODE_LOOSE    1u
#define LP_LINE_BREAK_MODE_NORMAL   2u
#define LP_LINE_BREAK_MODE_STRICT   3u
#define LP_LINE_BREAK_MODE_ANYWHERE 4u

/* Applies CSS Text 3/4 `line-break` rules to UTF-8 text via U+200B (break opportunity)
 * and U+2060 (word joiner / prohibited break) so Pango, DirectWrite, CoreText, and Android
 * honor auto / loose / normal / strict / anywhere consistently:
 *  - AUTO: pass-through unchanged.
 *  - ANYWHERE: inserts U+200B between typographic character units (excluding combining marks).
 *  - LOOSE: inserts U+200B before relaxed break sites (small kana, prolonged sound mark,
 *    CJK hyphens, iteration marks, centered punctuation, inseparable chars, postfixes) and
 *    after prefixes.
 *  - NORMAL: inserts U+2060 at prohibited sites (iteration marks, centered punctuation,
 *    inseparable chars, postfixes, after prefixes) while permitting small kana & hyphens.
 *  - STRICT: inserts U+2060 at all normal prohibited sites plus small kana, prolonged sound
 *    mark, and CJK hyphens.
 * If out is NULL or out_cap == 0, computes and returns required byte length (excluding NUL).
 * Otherwise writes up to out_cap - 1 bytes + NUL and returns total required length. */
size_t lp_text_prepare_line_break(const char *utf8,
                                  size_t len,
                                  uint8_t line_break_mode,
                                  char *out,
                                  size_t out_cap);

/* CSS Multi-column Layout Level 1 §3.4 pseudo-algorithm. */
void lp_multicol_resolve(int32_t spec_count,
                         float spec_width,
                         bool has_spec_width,
                         float avail_width,
                         float col_gap,
                         bool gap_is_normal,
                         float font_size_px,
                         LpMulticolGeometry *out);

/* CSS 2.2 §9.5 BFC float placement & clearing helpers. */
void  lp_float_tracker_init(LpFloatTracker *ft);
void  lp_float_band_bounds(const LpFloatTracker *ft,
                           float y,
                           float h,
                           float cw,
                           float *out_left,
                           float *out_right);
void  lp_float_band_bounds_boxes(const LpFloatTracker *ft,
                                 float y,
                                 float h,
                                 float cw,
                                 float *out_left,
                                 float *out_right);
bool  lp_float_has_active_below(const LpFloatTracker *ft, float y);
void  lp_float_place(LpFloatTracker *ft,
                     bool is_right,
                     float w,
                     float h,
                     float min_y,
                     float cw,
                     float *out_x,
                     float *out_y);
float lp_float_clear_y(const LpFloatTracker *ft,
                       uint8_t clear_side_mask,
                       float cur_y);
float lp_float_max_bottom(const LpFloatTracker *ft);

#ifdef __cplusplus
}
#endif

#endif /* LP_MULTICOL_FLOAT_NATIVE_H */
