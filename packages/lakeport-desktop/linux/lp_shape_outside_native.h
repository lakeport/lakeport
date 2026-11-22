#ifndef LP_SHAPE_OUTSIDE_NATIVE_H
#define LP_SHAPE_OUTSIDE_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp_clip_path_native.h"
#include "lp_mask_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Shapes Level 1 (shape-outside, shape-margin, shape-image-threshold)
 * shared pure-C11 types and exact horizontal-band float exclusion engine.
 * Zero platform graphics dependencies. */

typedef enum {
    LP_SHAPE_OUTSIDE_NONE  = 0,
    LP_SHAPE_OUTSIDE_BOX   = 1, /* <shape-box>: margin|border|padding|content */
    LP_SHAPE_OUTSIDE_BASIC = 2, /* <basic-shape> [|| <shape-box>] (default margin-box) */
    LP_SHAPE_OUTSIDE_IMAGE = 3  /* <image> (gradient or url()) */
} LpShapeOutsideKind;

typedef struct {
    LpShapeOutsideKind kind;
    LpClipBox          ref_box; /* LP_CLIP_BOX_MARGIN/BORDER/PADDING/CONTENT */
    LpClipPath         shape;   /* valid when kind == LP_SHAPE_OUTSIDE_BASIC */
    LpMaskImageLayer   image;   /* valid when kind == LP_SHAPE_OUTSIDE_IMAGE */
} LpShapeOutside;

typedef struct {
    float border_w;
    float border_h;
    float margin_top;
    float margin_right;
    float margin_bottom;
    float margin_left;
    float border_top;
    float border_right;
    float border_bottom;
    float border_left;
    float padding_top;
    float padding_right;
    float padding_bottom;
    float padding_left;
    float radii[4];        /* resolved border-box corner radii: TL, TR, BR, BL */
    float shape_margin_px; /* resolved non-negative shape-margin in CSS px */
    float image_threshold; /* clamped [0, 1] */
} LpFloatShapeMetrics;

/* Opaque single-allocation flat float shape object (free with lp_float_shape_free / free). */
typedef struct LpFloatShape LpFloatShape;

/* Lifecycle helpers for LpShapeOutside (safe on NULL or zero-initialized structs). */
void lp_shape_outside_init(LpShapeOutside *so);
void lp_shape_outside_free(LpShapeOutside *so);
bool lp_shape_outside_copy(const LpShapeOutside *src, LpShapeOutside *dst);
LpShapeOutside *lp_shape_outside_clone(const LpShapeOutside *src);
void lp_shape_outside_destroy(LpShapeOutside *so);
bool lp_shape_outside_is_active(const LpShapeOutside *so);

/* Builds a single flat heap-allocated LpFloatShape in margin-box coordinates
 * [0, mb_w] x [0, mb_h]. Returns NULL if so == NULL, so->kind == NONE, or OOM.
 * Note: An active shape whose area is empty (e.g. shape-image-threshold: 1.0 or
 * zero-radius circle) returns a valid empty LpFloatShape (not NULL) so callers
 * exclude 0px instead of falling back to the margin box. */
LpFloatShape *lp_float_shape_build(const LpShapeOutside *so,
                                   const LpFloatShapeMetrics *m);
void lp_float_shape_free(LpFloatShape *fs);

/* Queries the horizontal exclusion interval [out_x0, out_x1] (in float margin-box
 * coordinates) over vertical band [y0, y1] (in float margin-box coordinates).
 * Returns true if the shape excludes any non-empty span inside [y0, y1], false
 * otherwise. Signature matches LpFloatShapeBandFn in lp_multicol_float_native.h. */
bool lp_float_shape_band_x(const void *shape,
                           float y0,
                           float y1,
                           float *out_x0,
                           float *out_x1);

#ifdef __cplusplus
}
#endif

#endif /* LP_SHAPE_OUTSIDE_NATIVE_H */
