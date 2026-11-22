#ifndef LP_BORDER_IMAGE_NATIVE_H
#define LP_BORDER_IMAGE_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_color_gradient.h"
#include "lp_filter_native.h"
#include "lp_mask_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Backgrounds & Borders Level 3 §6 (border-image-source, border-image-slice,
 * border-image-width, border-image-outset, border-image-repeat, border-image shorthand).
 * Pure C11, no platform graphics dependencies. */

typedef enum {
    LP_BIW_NUMBER = 0,
    LP_BIW_LENGTH = 1,
    LP_BIW_PCT    = 2,
    LP_BIW_AUTO   = 3
} LpBorderImageWidthKind;

typedef enum {
    LP_BIO_NUMBER = 0,
    LP_BIO_LENGTH = 1
} LpBorderImageOutsetKind;

typedef enum {
    LP_BIR_STRETCH = 0,
    LP_BIR_REPEAT  = 1,
    LP_BIR_ROUND   = 2,
    LP_BIR_SPACE   = 3
} LpBorderImageRepeat;

typedef struct {
    float val;
    bool  is_pct;
} LpBorderImageSliceVal;

typedef struct {
    LpBorderImageWidthKind kind;
    float                  val;
} LpBorderImageWidthVal;

typedef struct {
    LpBorderImageOutsetKind kind;
    float                   val;
} LpBorderImageOutsetVal;

typedef struct {
    LpMaskImageLayer       source;
    LpBorderImageSliceVal  slice[4];  /* T, R, B, L; initial 100% */
    bool                   slice_fill;
    LpBorderImageWidthVal  width[4];  /* T, R, B, L; initial number 1.0 */
    LpBorderImageOutsetVal outset[4]; /* T, R, B, L; initial number 0.0 */
    LpBorderImageRepeat    repeat_x;  /* horizontal (top/bottom edges & middle X) */
    LpBorderImageRepeat    repeat_y;  /* vertical (left/right edges & middle Y) */
} LpCssBorderImage;

/* Lifecycle helpers (initial values per CSS Backgrounds 3 §6). */
void lp_border_image_init(LpCssBorderImage *bi);
void lp_border_image_free(LpCssBorderImage *bi);
bool lp_border_image_copy(const LpCssBorderImage *src, LpCssBorderImage *dst);

/* True when border-image-source is not none (i.e. gradient or url). */
bool lp_border_image_is_active(const LpCssBorderImage *bi);

/* Resolves border-image-outset on T, R, B, L in CSS px given computed border widths
 * (already zeroed for border-style: none/hidden). */
void lp_border_image_resolved_outsets(const LpCssBorderImage *bi,
                                      double bt, double br, double bb, double bl,
                                      double out_trbl[4]);

/* Maximum outset across all 4 sides in CSS px (0 when inactive). */
double lp_border_image_max_outset(const LpCssBorderImage *bi,
                                  double bt, double br, double bb, double bl);

/* Renders the 9-slice border-image into a cleared premultiplied 8-bit/ch buffer `pixels`.
 * `metrics->box_x`, `metrics->box_y` define the element border-box top-left inside the
 * buffer (in CSS px); `metrics->border_{top,right,bottom,left}` must already be zeroed
 * for sides whose border-style is none/hidden.
 * For LP_MASK_IMG_URL, `ext_img` must supply the decoded raster; if NULL/empty, returns
 * false so the caller falls back to standard CSS borders.
 * Bounded: <= 8192/axis, <= 16M pixels, scale in (0, 8]. */
bool lp_border_image_render_buffer(const LpCssBorderImage *bi,
                                   const LpMaskMetrics *metrics,
                                   const LpMaskExternalImage *ext_img,
                                   uint8_t *pixels,
                                   uint32_t width,
                                   uint32_t height,
                                   uint32_t stride,
                                   LpFilterPixelFormat format);

#ifdef __cplusplus
}
#endif

#endif /* LP_BORDER_IMAGE_NATIVE_H */
