#ifndef LP_TRANSFORM3D_NATIVE_H
#define LP_TRANSFORM3D_NATIVE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Transforms Level 1 & 2 shared pure-C 4x4 matrix math and bounded
 * projective homography warp engine. No platform graphics dependencies. */

/* Column-major 4x4 matrix matching CSS matrix3d(m[0]..m[15]):
 *   col c, row r is at index c*4 + r.
 *   Translation is (m[12], m[13], m[14]).
 *   Perspective(d) sets m[11] = -1.0 / max(1.0, d). */
typedef struct {
    double m[16];
} LpMat4;

typedef enum {
    LP_TF3D_FMT_BGRA8_PREMUL = 0, /* Cairo ARGB32 LE, D2D BGRA8, CG byteOrder32Little|premulFirst */
    LP_TF3D_FMT_RGBA8_PREMUL = 1  /* RGBA8 premul in byte order R,G,B,A */
} LpTransformPixelFormat;

typedef struct {
    int32_t x0;
    int32_t y0;
    int32_t width;
    int32_t height;
} LpTransformBounds;

void   lp_mat4_identity(LpMat4 *out);
bool   lp_mat4_is_identity(const LpMat4 *m);
bool   lp_mat4_finite(const LpMat4 *m);
void   lp_mat4_mul(const LpMat4 *a, const LpMat4 *b, LpMat4 *out);
void   lp_mat4_translate(double tx, double ty, double tz, LpMat4 *out);
void   lp_mat4_scale(double sx, double sy, double sz, LpMat4 *out);
void   lp_mat4_rotate3d(double ax, double ay, double az, double deg, LpMat4 *out);
void   lp_mat4_skew(double ax_deg, double ay_deg, LpMat4 *out);
void   lp_mat4_perspective(double d_px, LpMat4 *out);
void   lp_mat4_perspective_origin(double d_px, double pox, double poy, LpMat4 *out);
void   lp_mat4_from_trs_2d(double tx, double ty, double sx, double sy, double deg,
                           double ox, double oy, LpMat4 *out);
bool   lp_mat4_invert(const LpMat4 *m, LpMat4 *out);

/* Tests whether `m` acting on the z=0 plane is an exact 2D affine transform.
 * If true:
 *   - `*out_visible` is false when behind the eye (m[15] <= 1e-4) or singular.
 *   - Otherwise `out_2d` receives {a, b, c, d, tx, ty} where
 *     x' = a*x + c*y + tx, y' = b*x + d*y + ty (column-vector convention).
 * If false: a true projective 3D warp is required. */
bool   lp_mat4_is_plane_affine(const LpMat4 *m, double out_2d[6], bool *out_visible);

/* CSS Transforms Level 2 §2.1 backface test: returns true when the element's
 * back face is facing the viewer (or the matrix is degenerate edge-on).
 * Correctly keeps scaleX(-1) front-facing and hides rotateY(180deg) and
 * perspective-angled back faces. */
bool   lp_mat4_is_backface(const LpMat4 *m);

/* Projected Z depth of local point (x, y, 0) for back-to-front preserve-3d sorting. */
double lp_mat4_project_z(const LpMat4 *m, double x, double y);

/* Unprojects a point (sx, sy) in target space back onto the z=0 local plane (u, v).
 * Returns false if singular or behind the near plane. */
bool   lp_mat4_unproject_point(const LpMat4 *m, double sx, double sy,
                               double *out_u, double *out_v);

/* Projects local rect [u0, u1] x [v0, v1] at z=0 through `m_phys` (which maps
 * local CSS px to destination physical px), clips against w >= 1e-3 via
 * Sutherland-Hodgman, expands by 1px for AA, and clamps to optional clip rect
 * (when clip_x1 > clip_x0 && clip_y1 > clip_y0) and 8192/axis, 16M pixel budget. */
bool   lp_transform3d_project_bounds(const LpMat4 *m_phys,
                                     double u0, double v0, double u1, double v1,
                                     int32_t clip_x0, int32_t clip_y0,
                                     int32_t clip_x1, int32_t clip_y1,
                                     LpTransformBounds *out);

/* Projectively warps premultiplied 8-bit/channel `src` (representing local CSS
 * rect [src_ox, src_ox + src_w/src_scale] x [src_oy, src_oy + src_h/src_scale])
 * through `m_phys` into cleared destination buffer `dst` covering physical
 * pixels [dst_x0, dst_x0 + dst_w) x [dst_y0, dst_y0 + dst_h).
 * Uses exact inverse 3x3 homography + bilinear premultiplied sampling with
 * transparent-border edge anti-aliasing. */
bool   lp_transform3d_warp_buffer(const uint8_t *src,
                                  uint32_t src_w, uint32_t src_h, uint32_t src_stride,
                                  double src_ox, double src_oy, double src_scale,
                                  const LpMat4 *m_phys,
                                  uint8_t *dst,
                                  int32_t dst_x0, int32_t dst_y0,
                                  uint32_t dst_w, uint32_t dst_h, uint32_t dst_stride,
                                  LpTransformPixelFormat format);

#ifdef __cplusplus
}
#endif

#endif /* LP_TRANSFORM3D_NATIVE_H */
