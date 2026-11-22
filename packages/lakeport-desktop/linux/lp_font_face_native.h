/*
 * Lakeport CSS Fonts Level 4 — Shared pure-C11 @font-face descriptor parser,
 * data:/file: source loader, unicode-range matcher, CSS Fonts 4 §5.2 face
 * selection, and size-adjust / metric-override math.
 *
 * Zero platform dependencies (C11 stdlib only). Shared by Linux Pango,
 * Windows DirectWrite, Apple CoreText, and Android Skia/JNI.
 */
#ifndef LAKEPORT_LP_FONT_FACE_NATIVE_H
#define LAKEPORT_LP_FONT_FACE_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LP_FONT_FACE_MAX_SRCS            16u
#define LP_FONT_FACE_MAX_UNICODE_RANGES  32u
#define LP_FONT_FACE_MAX_FEATURES        16u
#define LP_FONT_FACE_MAX_VARIATIONS      16u
#define LP_FONT_FACE_MAX_DATA_BYTES      (32u * 1024u * 1024u)

typedef enum {
    LP_FONT_DISPLAY_AUTO = 0,
    LP_FONT_DISPLAY_BLOCK,
    LP_FONT_DISPLAY_SWAP,
    LP_FONT_DISPLAY_FALLBACK,
    LP_FONT_DISPLAY_OPTIONAL
} LpFontFaceDisplay;

typedef enum {
    LP_FONT_STYLE_NORMAL = 0,
    LP_FONT_STYLE_ITALIC,
    LP_FONT_STYLE_OBLIQUE
} LpFontFaceStyleKind;

typedef enum {
    LP_FONT_SRC_URL = 0,
    LP_FONT_SRC_LOCAL
} LpFontFaceSrcKind;

typedef enum {
    LP_FONT_FMT_UNKNOWN = 0,
    LP_FONT_FMT_TTF,
    LP_FONT_FMT_OTF,
    LP_FONT_FMT_TTC,
    LP_FONT_FMT_WOFF,
    LP_FONT_FMT_WOFF2,
    LP_FONT_FMT_UNSUPPORTED
} LpFontFormat;

typedef struct {
    uint32_t start;
    uint32_t end;
} LpUnicodeRange;

typedef struct {
    LpFontFaceSrcKind kind;
    char             *value;            /* owned URL or local family name */
    LpFontFormat      format_hint;      /* LP_FONT_FMT_UNKNOWN if omitted */
    bool              unsupported_tech; /* true if tech() requires an unsupported feature */
} LpFontFaceSrcItem;

typedef struct {
    char    tag[5];
    int32_t value;
} LpFontFaceFeature;

typedef struct {
    char  tag[5];
    float value;
} LpFontFaceVariation;

typedef struct {
    bool                valid;
    char               *family;              /* unescaped custom family name (owned) */
    LpFontFaceSrcItem  *srcs;                /* owned array */
    uint8_t             src_count;
    float               weight_min;          /* [1, 1000], default 400 */
    float               weight_max;          /* [1, 1000], default 400 */
    LpFontFaceStyleKind style_kind;          /* default LP_FONT_STYLE_NORMAL */
    bool                style_auto;          /* font-style: auto */
    float               oblique_min_deg;     /* [-90, 90], default 14 */
    float               oblique_max_deg;     /* [-90, 90], default 14 */
    float               stretch_min_pct;     /* >= 0, default 100 */
    float               stretch_max_pct;     /* >= 0, default 100 */
    LpUnicodeRange     *unicode_ranges;      /* NULL / count==0 => U+0-10FFFF */
    uint8_t             unicode_range_count;
    LpFontFaceDisplay   display;
    float               size_adjust;         /* multiplier >= 0, default 1.0 (100%) */
    bool                has_ascent_override;
    float               ascent_override;     /* ratio >= 0 (e.g. 0.90 for 90%) */
    bool                has_descent_override;
    float               descent_override;    /* ratio >= 0 */
    bool                has_line_gap_override;
    float               line_gap_override;   /* ratio >= 0 */
    LpFontFaceFeature   features[LP_FONT_FACE_MAX_FEATURES];
    uint8_t             feature_count;
    LpFontFaceVariation variations[LP_FONT_FACE_MAX_VARIATIONS];
    uint8_t             variation_count;
} LpFontFaceDesc;

typedef struct {
    bool         is_local;
    char        *local_name; /* owned when is_local */
    uint8_t     *bytes;      /* owned font file bytes when !is_local */
    size_t       len;
    LpFontFormat format;
} LpFontFaceLoadedSrc;

/* Lifecycle & descriptor parsing (CSS Fonts Level 4 §4). */
void lp_font_face_desc_init(LpFontFaceDesc *d);
void lp_font_face_desc_free(LpFontFaceDesc *d);
bool lp_font_face_desc_apply(LpFontFaceDesc *d, const char *prop, const char *val);
void lp_font_face_desc_finalize(LpFontFaceDesc *d);

/* Unicode-range & UTF-8 helpers. */
bool     lp_font_face_covers_cp(const LpFontFaceDesc *d, uint32_t cp);
uint32_t lp_font_utf8_next_cp(const char *s, size_t len, size_t *pos);

/* Font format magic detection & data:/file:/path source loading. */
LpFontFormat lp_font_detect_format(const uint8_t *bytes, size_t len);
bool         lp_font_face_load_src_item(const LpFontFaceSrcItem *item,
                                        const char *base_dir,
                                        LpFontFaceLoadedSrc *out);
void         lp_font_face_loaded_src_free(LpFontFaceLoadedSrc *s);

/* CSS font-family list tokenizer (respects single/double quotes and CSS escapes). */
bool lp_font_next_family_token(const char **cursor, char *out_buf, size_t out_cap, bool *out_quoted);

/* CSS Fonts Level 4 §5.2 font-matching algorithm for a single family name.
 * Returns winning index in [0, count) or -1 if no face matches.
 * If codepoint != 0, restricts candidates to faces whose unicode-range covers codepoint.
 * When loaded_mask != NULL, skips indices with !loaded_mask[i].
 * Ties break in favor of the LATER face in source order per CSS Fonts 4 §5.2. */
int32_t lp_font_face_match_family(const LpFontFaceDesc *const *faces,
                                  const bool *loaded_mask,
                                  size_t count,
                                  const char *family_name,
                                  float weight,
                                  bool italic,
                                  float stretch_pct,
                                  uint32_t codepoint);

/* CSS Fonts Level 4 §4.10–4.11 size-adjust & metric overrides.
 * raw_* arguments are the font's natural metrics at (base_font_px * face->size_adjust). */
void lp_font_face_apply_metrics(const LpFontFaceDesc *face,
                                float base_font_px,
                                float raw_ascent_px,
                                float raw_descent_px,
                                float raw_line_gap_px,
                                float *out_ascent_px,
                                float *out_descent_px,
                                float *out_line_gap_px);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_FONT_FACE_NATIVE_H */
