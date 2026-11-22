#ifndef LP_BG_BLEND_NATIVE_H
#define LP_BG_BLEND_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_color_gradient.h"
#include "lp_filter_native.h"
#include "lp_mask_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Backgrounds & Borders Level 3 (multi-layer background-image, background-size,
 * background-position[-x/-y], background-repeat, background-origin, background-clip
 * incl. text) + CSS Compositing & Blending Level 1/2 (mix-blend-mode,
 * background-blend-mode, isolation). Pure C11, no platform dependencies. */

#define LP_BG_MAX_LAYERS LP_MASK_MAX_LAYERS

typedef enum {
    LP_BG_CLIP_BORDER  = 0,
    LP_BG_CLIP_PADDING = 1,
    LP_BG_CLIP_CONTENT = 2,
    LP_BG_CLIP_TEXT    = 3
} LpBgClip;

typedef enum {
    LP_BLEND_NORMAL = 0,
    LP_BLEND_MULTIPLY,
    LP_BLEND_SCREEN,
    LP_BLEND_OVERLAY,
    LP_BLEND_DARKEN,
    LP_BLEND_LIGHTEN,
    LP_BLEND_COLOR_DODGE,
    LP_BLEND_COLOR_BURN,
    LP_BLEND_HARD_LIGHT,
    LP_BLEND_SOFT_LIGHT,
    LP_BLEND_DIFFERENCE,
    LP_BLEND_EXCLUSION,
    LP_BLEND_HUE,
    LP_BLEND_SATURATION,
    LP_BLEND_COLOR,
    LP_BLEND_LUMINOSITY,
    LP_BLEND_PLUS_DARKER,
    LP_BLEND_PLUS_LIGHTER
} LpBlendMode;

typedef enum {
    LP_BG_ATTACH_SCROLL = 0,
    LP_BG_ATTACH_FIXED  = 1,
    LP_BG_ATTACH_LOCAL  = 2
} LpBgAttachment;

typedef struct {
    uint8_t          image_count;
    LpMaskImageLayer images[LP_BG_MAX_LAYERS];

    uint8_t          repeat_count;
    LpMaskRepeatPair repeats[LP_BG_MAX_LAYERS];

    uint8_t          position_count;
    LpMaskPosition   positions[LP_BG_MAX_LAYERS];

    uint8_t          size_count;
    LpMaskSize       sizes[LP_BG_MAX_LAYERS];

    uint8_t          origin_count;
    LpMaskBox        origins[LP_BG_MAX_LAYERS];

    uint8_t          clip_count;
    LpBgClip         clips[LP_BG_MAX_LAYERS];

    uint8_t          blend_count;
    LpBlendMode      blends[LP_BG_MAX_LAYERS];

    uint8_t          attachment_count;
    LpBgAttachment   attachments[LP_BG_MAX_LAYERS];
} LpCssBackground;

/* Lifecycle helpers for LpCssBackground (clone/free owned gradients & URLs). */
void lp_bg_init(LpCssBackground *bg);
void lp_bg_free(LpCssBackground *bg);
bool lp_bg_copy(const LpCssBackground *src, LpCssBackground *dst);

/* True when the style uses any CSS Backgrounds 3 layer/clip/origin/size/pos/repeat/blend
 * feature that requires the shared multi-layer background rasterizer. */
bool lp_bg_needs_custom_render(const LpCssBackground *bg);

/* True when background-clip: text applies to the background (color or active image layer). */
bool lp_bg_is_clip_text(const LpCssBackground *bg);

/* Composites a single premultiplied RGBA pixel `src` over `dst` using `mode`. */
void lp_blend_pixel_premul(LpBlendMode mode,
                           double sr, double sg, double sb, double sa,
                           double dr, double dg, double db, double da,
                           double *out_r, double *out_g, double *out_b, double *out_a);

/* Composites premultiplied `src` buffer onto premultiplied `dst` buffer in-place
 * using W3C Compositing & Blending Level 1/2 `mode`.
 * Bounded: <= 8192/axis, <= 16M pixels. */
bool lp_blend_composite_buffer(LpBlendMode mode,
                               const uint8_t *src,
                               uint8_t *dst,
                               uint32_t width,
                               uint32_t height,
                               uint32_t src_stride,
                               uint32_t dst_stride,
                               LpFilterPixelFormat format);

/* Multiplies `bg_pixels` in-place by the alpha channel of `text_mask_pixels`
 * (implementing `background-clip: text`). Both buffers must be premultiplied 8-bit/ch. */
bool lp_bg_apply_text_clip_mask(uint8_t *bg_pixels,
                                const uint8_t *text_mask_pixels,
                                uint32_t width,
                                uint32_t height,
                                uint32_t bg_stride,
                                uint32_t mask_stride);

/* Renders background-color + all background-image layers (bottom-to-top) with exact
 * origin, clip (rounded-corner AA), size, position, repeat, and background-blend-mode
 * into a cleared premultiplied 8-bit/ch buffer `pixels`.
 * `metrics->box_x`, `metrics->box_y` define the element border-box top-left inside
 * the buffer (in CSS px). */
bool lp_background_render_buffer(const LpCssBackground *bg,
                                 uint32_t bg_color,
                                 const LpMaskMetrics *metrics,
                                 const LpMaskExternalImage *url_images,
                                 size_t url_image_count,
                                 uint8_t *pixels,
                                 uint32_t width,
                                 uint32_t height,
                                 uint32_t stride,
                                 LpFilterPixelFormat format);

#ifdef __cplusplus
}
#endif

#endif /* LP_BG_BLEND_NATIVE_H */
