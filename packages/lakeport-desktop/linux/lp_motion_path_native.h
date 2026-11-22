#ifndef LP_MOTION_PATH_NATIVE_H
#define LP_MOTION_PATH_NATIVE_H

#include "lp_clip_path_native.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Motion Path Level 1 (offset-path, offset-distance, offset-rotate,
 * offset-anchor, offset-position, offset shorthand) shared pure-C11 types
 * and path/ray arc-length + tangent evaluator. Zero platform dependencies. */

typedef enum {
    LP_OFFSET_PATH_NONE  = 0,
    LP_OFFSET_PATH_RAY   = 1,
    LP_OFFSET_PATH_SHAPE = 2
} LpOffsetPathKind;

typedef enum {
    LP_RAY_CLOSEST_SIDE    = 0,
    LP_RAY_CLOSEST_CORNER  = 1,
    LP_RAY_FARTHEST_SIDE   = 2,
    LP_RAY_FARTHEST_CORNER = 3,
    LP_RAY_SIDES           = 4
} LpRaySize;

typedef enum {
    LP_OFFSET_POS_NORMAL = 0,
    LP_OFFSET_POS_AUTO   = 1,
    LP_OFFSET_POS_COORD  = 2
} LpOffsetPosKind;

typedef enum {
    LP_OFFSET_ROT_AUTO  = 0,
    LP_OFFSET_ROT_FIXED = 1
} LpOffsetRotateKind;

/* Resolved input for evaluating a motion path position & tangent. */
typedef struct {
    LpOffsetPathKind path_kind;
    /* ray() */
    double           ray_angle_deg;
    LpRaySize        ray_size;
    bool             ray_contain;
    bool             ray_has_at;
    LpClipPos        ray_at;
    LpClipBox        ray_box;
    /* shape / box / path() */
    const LpClipPath *shape;
    bool             shape_has_explicit_at;
    /* offset-position */
    LpOffsetPosKind  pos_kind;
    LpClipPos        pos;
    /* Containing block metrics (border-box origin = (0, 0) in CB coords) */
    LpClipMetrics    cb_metrics;
    /* Element's own initial border-box top-left in CB border-box coords, and size */
    double           el_rel_x;
    double           el_rel_y;
    double           el_w;
    double           el_h;
} LpMotionPathEvalInput;

/* Callback to resolve offset-distance against the computed 100% path length. */
typedef double (*LpMotionDistResolveFn)(void *ctx, double path_length_px);

/* Evaluates the motion path point (out_px, out_py) in element-local border-box
 * coordinates (relative to the element's initial top-left) and path tangent
 * angle out_tangent_deg (degrees, 0 = +X, +90 = +Y), plus total path length.
 * Returns false if the path is none or empty (no transform should be applied). */
bool lp_motion_path_eval(const LpMotionPathEvalInput *in,
                         LpMotionDistResolveFn dist_fn, void *dist_ctx,
                         double *out_px, double *out_py,
                         double *out_tangent_deg, double *out_total_len);

/* Builds the exact 4x4 column-major matrix M'_offset conjugated around
 * transform-origin (ox, oy) so that T(ox, oy) * M'_offset * T(-ox, -oy)
 * maps offset-anchor (ax, ay) to (px, py) and rotates around (ax, ay) by
 * theta_deg degrees (CSS +Z clockwise). */
void lp_motion_path_build_matrix(double px, double py, double theta_deg,
                                 double ax, double ay,
                                 double ox, double oy,
                                 float out_m16[16]);

/* Resolves an LpClipPos against box (ref_x, ref_y, ref_w, ref_h). */
void lp_motion_path_resolve_pos(const LpClipPos *pos,
                                double ref_x, double ref_y,
                                double ref_w, double ref_h,
                                double *out_x, double *out_y);

#ifdef __cplusplus
}
#endif

#endif /* LP_MOTION_PATH_NATIVE_H */
