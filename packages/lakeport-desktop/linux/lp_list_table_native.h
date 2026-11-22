/*
 * Shared pure-C11 CSS Lists Level 3 & CSS Tables Level 3 / CSS 2.2 §17 helpers.
 * Included by Linux, Windows, Android (JNI/NDK), and Apple (CLakeportLP2).
 */
#ifndef LAKEPORT_LP_LIST_TABLE_NATIVE_H
#define LAKEPORT_LP_LIST_TABLE_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    LP_LIST_STYLE_DISC = 0,
    LP_LIST_STYLE_NONE,
    LP_LIST_STYLE_CIRCLE,
    LP_LIST_STYLE_SQUARE,
    LP_LIST_STYLE_DECIMAL,
    LP_LIST_STYLE_DECIMAL_LEADING_ZERO,
    LP_LIST_STYLE_LOWER_ROMAN,
    LP_LIST_STYLE_UPPER_ROMAN,
    LP_LIST_STYLE_LOWER_ALPHA,
    LP_LIST_STYLE_UPPER_ALPHA,
    LP_LIST_STYLE_DISCLOSURE_CLOSED,
    LP_LIST_STYLE_DISCLOSURE_OPEN,
    LP_LIST_STYLE_STRING,
    LP_LIST_STYLE_CUSTOM,
    LP_LIST_STYLE_SYMBOLS_FN
} LpListStyleType;

typedef enum {
    LP_LIST_POS_OUTSIDE = 0,
    LP_LIST_POS_INSIDE
} LpListStylePosition;

typedef enum {
    LP_BORDER_COLLAPSE_SEPARATE = 0,
    LP_BORDER_COLLAPSE_COLLAPSE
} LpBorderCollapse;

typedef enum {
    LP_TABLE_LAYOUT_AUTO = 0,
    LP_TABLE_LAYOUT_FIXED
} LpTableLayout;

typedef enum {
    LP_CAPTION_SIDE_TOP = 0,
    LP_CAPTION_SIDE_BOTTOM
} LpCaptionSide;

typedef enum {
    LP_EMPTY_CELLS_SHOW = 0,
    LP_EMPTY_CELLS_HIDE
} LpEmptyCells;

/* Border-collapse candidate origin precedence (higher value wins on ties per CSS 2.2 §17.6.2.1). */
enum {
    LP_TBL_BORDER_ORIGIN_NONE        = 0u,
    LP_TBL_BORDER_ORIGIN_TABLE       = 1u,
    LP_TBL_BORDER_ORIGIN_COLGROUP    = 2u,
    LP_TBL_BORDER_ORIGIN_COL         = 3u,
    LP_TBL_BORDER_ORIGIN_ROWGROUP    = 4u,
    LP_TBL_BORDER_ORIGIN_ROW         = 5u,
    LP_TBL_BORDER_ORIGIN_CELL_SECOND = 6u, /* right / bottom cell in LTR */
    LP_TBL_BORDER_ORIGIN_CELL_FIRST  = 7u  /* left / top cell in LTR */
};

typedef struct {
    float    width;
    uint8_t  style;  /* LpBorderStyle (0=none, 1=solid, 2=dashed, 3=dotted, 4=hidden) */
    uint32_t color;  /* ARGB32 */
    uint8_t  origin; /* LP_TBL_BORDER_ORIGIN_* */
    bool     hidden; /* true if border-style: hidden */
} LpCollapsedBorderCand;

bool   lp_list_style_is_symbol(LpListStyleType type);
size_t lp_list_format_marker(LpListStyleType type,
                             const char *custom_str,
                             int32_t ordinal,
                             bool include_trailing_space,
                             char *out,
                             size_t out_cap);
size_t lp_list_format_counter(LpListStyleType type,
                              int32_t value,
                              char *out,
                              size_t out_cap);
void   lp_list_symbol_metrics(float font_size,
                              float line_height,
                              bool is_inside,
                              float *out_size,
                              float *out_offset_x,
                              float *out_offset_y,
                              float *out_advance_w);

LpCollapsedBorderCand lp_table_resolve_border_conflict(LpCollapsedBorderCand a,
                                                       LpCollapsedBorderCand b);
void   lp_table_half_border_split(float width, float *out_before, float *out_after);
int    lp_table_border_priority_rank(const LpCollapsedBorderCand *c);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_LIST_TABLE_NATIVE_H */
