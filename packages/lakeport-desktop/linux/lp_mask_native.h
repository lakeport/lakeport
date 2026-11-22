#ifndef LP_MASK_NATIVE_H
#define LP_MASK_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_clip_path_native.h"
#include "lp_color_gradient.h"
#include "lp_filter_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Masking Level 1 (mask-image, mask-mode, mask-repeat, mask-position,
 * mask-size, mask-origin, mask-clip, mask-composite, mask shorthand, and
 * -webkit-mask-* aliases) shared pure-C types and bounded pixel processor.
 * No platform graphics dependencies. */

#define LP_MASK_MAX_LAYERS 8
#define LP_SVG_MASK_MAX_GRAD_STOPS 16

typedef enum {
    LP_MASK_IMG_NONE = 0,
    LP_MASK_IMG_GRADIENT = 1,
    LP_MASK_IMG_URL = 2
} LpMaskImageKind;

typedef enum {
    LP_MASK_MODE_MATCH_SOURCE = 0,
    LP_MASK_MODE_ALPHA = 1,
    LP_MASK_MODE_LUMINANCE = 2
} LpMaskMode;

typedef enum {
    LP_MASK_REPEAT_REPEAT = 0,
    LP_MASK_REPEAT_NO_REPEAT = 1,
    LP_MASK_REPEAT_SPACE = 2,
    LP_MASK_REPEAT_ROUND = 3
} LpMaskRepeat;

typedef enum {
    LP_MASK_SIZE_AUTO = 0,
    LP_MASK_SIZE_COVER = 1,
    LP_MASK_SIZE_CONTAIN = 2,
    LP_MASK_SIZE_EXPLICIT = 3
} LpMaskSizeKind;

typedef enum {
    LP_MASK_BOX_BORDER = 0,
    LP_MASK_BOX_PADDING = 1,
    LP_MASK_BOX_CONTENT = 2,
    LP_MASK_BOX_NO_CLIP = 3 /* valid for mask-clip only */
} LpMaskBox;

typedef enum {
    LP_MASK_COMP_ADD = 0,
    LP_MASK_COMP_SUBTRACT = 1,
    LP_MASK_COMP_INTERSECT = 2,
    LP_MASK_COMP_EXCLUDE = 3
} LpMaskComposite;

typedef struct {
    bool  is_auto;
    float px;
    float pct;
} LpMaskLength;

/* M9b: Compiled SVG <linearGradient>/<radialGradient> used inside <mask>. */
typedef struct {
    float    offset; /* 0..1 */
    uint32_t color;  /* ARGB32 sRGB (stop-color with stop-opacity baked into alpha) */
} LpSvgMaskGradStop;

typedef struct {
    bool              is_radial;
    bool              units_bbox; /* true = objectBoundingBox (SVG default) */
    uint8_t           spread;     /* 0 = pad, 1 = reflect, 2 = repeat */
    float             x1, y1, x2, y2; /* linear: start/end */
    float             cx, cy, r, fx, fy; /* radial: center, radius, focal */
    uint8_t           stop_count;
    LpSvgMaskGradStop stops[LP_SVG_MASK_MAX_GRAD_STOPS];
} LpSvgMaskGradient;

typedef struct {
    LpClipCmdList      path;
    bool               even_odd;
    bool               has_fill;
    uint32_t           fill_color;      /* ARGB32 sRGB */
    bool               has_fill_grad;
    LpSvgMaskGradient  fill_grad;
    float              fill_opacity;
    bool               has_stroke;
    uint32_t           stroke_color;    /* ARGB32 sRGB */
    float              stroke_width;
    float              stroke_opacity;
    float              opacity;
    float              bbox_x, bbox_y, bbox_w, bbox_h;
} LpSvgMaskShape;

typedef struct LpSvgMaskDef {
    bool            resolved;
    bool            mask_units_bbox;    /* true = objectBoundingBox (default) */
    bool            content_units_bbox; /* false = userSpaceOnUse (default) */
    bool            mask_type_alpha;    /* false = luminance (default), true = alpha */
    float           region_x;
    float           region_y;
    float           region_w;
    float           region_h;
    LpSvgMaskShape *shapes;
    uint32_t        shape_count;
} LpSvgMaskDef;

typedef struct {
    LpMaskImageKind    kind;
    LpPreciseGradient *gradient; /* owned when kind == LP_MASK_IMG_GRADIENT */
    char              *url;      /* owned when kind == LP_MASK_IMG_URL */
    float              resolution; /* image-set() natural dppx; <= 0 means 1.0 */
    LpSvgMaskDef      *svg_mask; /* M9b: owned when kind == LP_MASK_IMG_URL && url[0] == '#' */
} LpMaskImageLayer;

typedef struct {
    LpMaskRepeat x;
    LpMaskRepeat y;
} LpMaskRepeatPair;

typedef struct {
    LpMaskLength x;
    LpMaskLength y;
    bool         from_right;
    bool         from_bottom;
} LpMaskPosition;

typedef struct {
    LpMaskSizeKind kind;
    LpMaskLength   width;
    LpMaskLength   height;
} LpMaskSize;

typedef struct {
    bool             active; /* true iff image_count > 0 and at least one layer != NONE */
    uint8_t          image_count;
    LpMaskImageLayer images[LP_MASK_MAX_LAYERS];

    uint8_t          mode_count;
    LpMaskMode       modes[LP_MASK_MAX_LAYERS];

    uint8_t          repeat_count;
    LpMaskRepeatPair repeats[LP_MASK_MAX_LAYERS];

    uint8_t          position_count;
    LpMaskPosition   positions[LP_MASK_MAX_LAYERS];

    uint8_t          size_count;
    LpMaskSize       sizes[LP_MASK_MAX_LAYERS];

    uint8_t          origin_count;
    LpMaskBox        origins[LP_MASK_MAX_LAYERS];

    uint8_t          clip_count;
    LpMaskBox        clips[LP_MASK_MAX_LAYERS];

    uint8_t          composite_count;
    LpMaskComposite  composites[LP_MASK_MAX_LAYERS];
} LpCssMask;

/* Geometry of the masked element relative to the offscreen pixel buffer. */
typedef struct {
    double box_x;         /* element border-box left in CSS px relative to buffer (0,0) */
    double box_y;         /* element border-box top in CSS px relative to buffer (0,0) */
    double box_w;         /* element border-box width in CSS px */
    double box_h;         /* element border-box height in CSS px */
    double border_top;
    double border_right;
    double border_bottom;
    double border_left;
    double padding_top;
    double padding_right;
    double padding_bottom;
    double padding_left;
    double radii[4];      /* border-radius TL, TR, BR, BL in CSS px */
    double scale;         /* physical pixels per CSS pixel, in (0, 8] */
    double scroll_x;      /* element scroll offset X in CSS px (for background-attachment: local) */
    double scroll_y;      /* element scroll offset Y in CSS px (for background-attachment: local) */
    double scroll_w;      /* scrollable content width in CSS px (for background-attachment: local) */
    double scroll_h;      /* scrollable content height in CSS px (for background-attachment: local) */
    double viewport_x;    /* viewport origin X in box-local CSS px (for background-attachment: fixed) */
    double viewport_y;    /* viewport origin Y in box-local CSS px (for background-attachment: fixed) */
    double viewport_w;    /* viewport width in CSS px (0 = unavailable, fall back to origin box) */
    double viewport_h;    /* viewport height in CSS px (0 = unavailable, fall back to origin box) */
    bool   image_pixelated; /* M8z: image-rendering: pixelated | crisp-edges nearest-neighbor sampling */
} LpMaskMetrics;

/* Optional decoded raster image supplied by a platform painter for a
 * LP_MASK_IMG_URL layer (index corresponds to mask->images[layer_index]). */
typedef struct {
    uint8_t             layer_index;
    const uint8_t      *pixels;
    uint32_t            width;
    uint32_t            height;
    uint32_t            stride;
    LpFilterPixelFormat format;
} LpMaskExternalImage;

/* Lifecycle helpers for LpCssMask & LpSvgMaskDef (clone/free owned gradients, URLs, SVG masks). */
void lp_svg_mask_def_free(LpSvgMaskDef *def);
LpSvgMaskDef *lp_svg_mask_def_clone(const LpSvgMaskDef *src);
void lp_mask_init(LpCssMask *m);
void lp_mask_free(LpCssMask *m);
bool lp_mask_copy(const LpCssMask *src, LpCssMask *dst);
bool lp_mask_is_active(const LpCssMask *m);

/* Applies a CSS Masking Level 1 mask in-place to a premultiplied 8-bit/channel
 * buffer (width x height, `stride` bytes per row).
 * Bounded: <= 8192/axis, <= 16M pixels, scale in (0, 8].
 * Returns false on invalid arguments or budget overflow (buffer untouched on
 * pre-check failure). Returns true immediately when !mask || !mask->active. */
bool lp_mask_apply_buffer(const LpCssMask *mask,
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

#endif /* LP_MASK_NATIVE_H */
