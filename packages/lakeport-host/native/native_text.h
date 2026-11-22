#ifndef LP_NATIVE_TEXT_H
#define LP_NATIVE_TEXT_H
#include "../../lakeport-desktop/linux/lpcss_native.h"
#ifdef __cplusplus
extern "C" {
#endif
typedef struct LpTextMeasurer LpTextMeasurer;
typedef struct {
    float font_css_px, line_height_css_px, ascent_css_px, descent_css_px, half_leading_css_px;
} LpNativeTypography;

typedef struct {
    float   width;
    float   height;
    int32_t lines;
    float   half_leading;
    float   last_line_width;
} LpTextMetrics;

void  lp_measurer_measure(LpTextMeasurer *tm,
                          const char *utf8_transformed,
                          const LpComputedStyle *cs,
                          float max_width_px,
                          int32_t max_lines,
                          LpTextMetrics *out);
float lp_measurer_min_content_width(LpTextMeasurer *tm,
                                    const char *utf8_transformed,
                                    const LpComputedStyle *cs);
float lp_measurer_line_height(LpTextMeasurer *tm, const LpComputedStyle *cs);

/* CSS Text Level 4 text-wrap-style: balance | pretty shared layout helpers. */
float lp_measurer_balance_width(LpTextMeasurer *tm,
                                const char *utf8_transformed,
                                const LpComputedStyle *cs,
                                float max_width_px,
                                int32_t max_lines);
char *lp_measurer_pretty_text(LpTextMeasurer *tm,
                              const char *utf8_transformed,
                              const LpComputedStyle *cs,
                              float max_width_px,
                              int32_t max_lines);

/* CSS Text Level 3 §4.2 tab-stop advance (shared across all native text backends). */
bool lp_text_tab_advance(double position, double interval, double minimum, double *out);

/* CSS Values Level 4 §6.1.1 unrounded '0' glyph advance width in CSS px (<=0 on fallback). */
float lp_measurer_measure_ch(LpTextMeasurer *tm, const LpComputedStyle *cs);

/* Text-measurement LRU statistics (2,048-slot cache keyed by text + font + bucketed max width) */
typedef struct {
    uint64_t hits;
    uint64_t misses;
    uint64_t evictions;
    uint32_t entries;
    uint32_t capacity;
} LpTextCacheStats;

void  lp_measurer_cache_stats(const LpTextMeasurer *tm, LpTextCacheStats *out);
void  lp_measurer_cache_reset(LpTextMeasurer *tm); /* clears entries AND counters */

/* Callback-backed measurement uses the same cache/min-content/rounding code as Linux. */
#include "native_style_engine.h"
/* Build-thread only. Failure preserves output. Uses the actual measurement computation. */
LpNativeStatus lp_measurer_typography(LpTextMeasurer *, const LpComputedStyle *,
 LpNativeTypography *, LpNativeError *);
LpTextMeasurer *lp_measurer_create_callbacks(const LpNativeHostCallbacks *, float font_scale);
void lp_measurer_destroy_callbacks(LpTextMeasurer *);
LpNativeStatus lp_measurer_measure_span(LpTextMeasurer *, LpElementString,
 const LpComputedStyle *,float,int32_t,LpTextMetrics *,LpNativeError *);
#ifdef __cplusplus
}
#endif
#endif
