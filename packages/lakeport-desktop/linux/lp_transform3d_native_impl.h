/* Shared CSS Transforms Level 1 & 2 pure-C implementation.
 * Included by lp_native_pure.c (no platform graphics dependencies). */
#include "lp_transform3d_native.h"

#include <math.h>
#include <string.h>

#define LP_TF3D_PI 3.14159265358979323846
#define LP_TF3D_MAX_DIM 8192u
#define LP_TF3D_MAX_PIXELS 16777216ULL
#define LP_TF3D_W_MIN 1e-3

void lp_mat4_identity(LpMat4 *out) {
    if (!out) return;
    memset(out->m, 0, sizeof(out->m));
    out->m[0] = 1.0;
    out->m[5] = 1.0;
    out->m[10] = 1.0;
    out->m[15] = 1.0;
}

bool lp_mat4_is_identity(const LpMat4 *m) {
    if (!m) return true;
    static const double id[16] = {
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1
    };
    for (int i = 0; i < 16; i++) {
        if (fabs(m->m[i] - id[i]) > 1e-9) return false;
    }
    return true;
}

bool lp_mat4_finite(const LpMat4 *m) {
    if (!m) return false;
    for (int i = 0; i < 16; i++) {
        if (!isfinite(m->m[i])) return false;
    }
    return true;
}

void lp_mat4_mul(const LpMat4 *a, const LpMat4 *b, LpMat4 *out) {
    if (!a || !b || !out) return;
    LpMat4 r;
    for (int c = 0; c < 4; c++) {
        for (int row = 0; row < 4; row++) {
            r.m[c * 4 + row] =
                a->m[0 * 4 + row] * b->m[c * 4 + 0] +
                a->m[1 * 4 + row] * b->m[c * 4 + 1] +
                a->m[2 * 4 + row] * b->m[c * 4 + 2] +
                a->m[3 * 4 + row] * b->m[c * 4 + 3];
        }
    }
    *out = r;
}

void lp_mat4_translate(double tx, double ty, double tz, LpMat4 *out) {
    lp_mat4_identity(out);
    if (!out) return;
    out->m[12] = tx;
    out->m[13] = ty;
    out->m[14] = tz;
}

void lp_mat4_scale(double sx, double sy, double sz, LpMat4 *out) {
    lp_mat4_identity(out);
    if (!out) return;
    out->m[0] = sx;
    out->m[5] = sy;
    out->m[10] = sz;
}

void lp_mat4_rotate3d(double ax, double ay, double az, double deg, LpMat4 *out) {
    lp_mat4_identity(out);
    if (!out) return;
    double len = sqrt(ax * ax + ay * ay + az * az);
    if (!isfinite(len) || len <= 1e-12 || !isfinite(deg)) return;
    double ux = ax / len, uy = ay / len, uz = az / len;
    double rad = deg * (LP_TF3D_PI / 180.0);
    double c = cos(rad), s = sin(rad), t = 1.0 - c;
    /* W3C CSS Transforms Level 2 §15.1 column-major rotation matrix */
    out->m[0]  = ux * ux * t + c;
    out->m[1]  = uy * ux * t + uz * s;
    out->m[2]  = uz * ux * t - uy * s;
    out->m[3]  = 0.0;

    out->m[4]  = ux * uy * t - uz * s;
    out->m[5]  = uy * uy * t + c;
    out->m[6]  = uz * uy * t + ux * s;
    out->m[7]  = 0.0;

    out->m[8]  = ux * uz * t + uy * s;
    out->m[9]  = uy * uz * t - ux * s;
    out->m[10] = uz * uz * t + c;
    out->m[11] = 0.0;

    out->m[12] = 0.0;
    out->m[13] = 0.0;
    out->m[14] = 0.0;
    out->m[15] = 1.0;
}

void lp_mat4_skew(double ax_deg, double ay_deg, LpMat4 *out) {
    lp_mat4_identity(out);
    if (!out) return;
    double rx = ax_deg * (LP_TF3D_PI / 180.0);
    double ry = ay_deg * (LP_TF3D_PI / 180.0);
    double cx = cos(rx), cy = cos(ry);
    if (fabs(cx) < 1e-9 || fabs(cy) < 1e-9) {
        /* Singular skew (90deg + k*180deg) -> zero matrix so it renders nothing cleanly */
        memset(out->m, 0, sizeof(out->m));
        out->m[15] = 1.0;
        return;
    }
    out->m[4] = tan(rx);
    out->m[1] = tan(ry);
}

void lp_mat4_perspective(double d_px, LpMat4 *out) {
    lp_mat4_identity(out);
    if (!out) return;
    if (!isfinite(d_px) || d_px < 0.0) return; /* perspective(none) sentinel */
    double d_used = (d_px < 1.0) ? 1.0 : d_px; /* CSS Transforms L2: clamp used perspective to >= 1px */
    out->m[11] = -1.0 / d_used;
}

void lp_mat4_perspective_origin(double d_px, double pox, double poy, LpMat4 *out) {
    if (!out) return;
    if (!isfinite(d_px) || d_px < 0.0) {
        lp_mat4_identity(out);
        return;
    }
    LpMat4 t1, p, t2, tmp;
    lp_mat4_translate(pox, poy, 0.0, &t1);
    lp_mat4_perspective(d_px, &p);
    lp_mat4_translate(-pox, -poy, 0.0, &t2);
    lp_mat4_mul(&t1, &p, &tmp);
    lp_mat4_mul(&tmp, &t2, out);
}

void lp_mat4_from_trs_2d(double tx, double ty, double sx, double sy, double deg,
                         double ox, double oy, LpMat4 *out) {
    if (!out) return;
    LpMat4 t1, r, s, t2, tmp;
    lp_mat4_translate(ox + tx, oy + ty, 0.0, &t1);
    lp_mat4_rotate3d(0.0, 0.0, 1.0, deg, &r);
    lp_mat4_scale(sx, sy, 1.0, &s);
    lp_mat4_translate(-ox, -oy, 0.0, &t2);
    lp_mat4_mul(&t1, &r, &tmp);
    lp_mat4_mul(&tmp, &s, &tmp);
    lp_mat4_mul(&tmp, &t2, out);
}

static double lp_tf3d_det3(double a00, double a01, double a02,
                           double a10, double a11, double a12,
                           double a20, double a21, double a22) {
    return a00 * (a11 * a22 - a12 * a21)
         - a01 * (a10 * a22 - a12 * a20)
         + a02 * (a10 * a21 - a11 * a20);
}

static double lp_tf3d_det4(const double m[16]) {
    double s0 = m[0] * m[5] - m[4] * m[1];
    double s1 = m[0] * m[9] - m[8] * m[1];
    double s2 = m[0] * m[13] - m[12] * m[1];
    double s3 = m[4] * m[9] - m[8] * m[5];
    double s4 = m[4] * m[13] - m[12] * m[5];
    double s5 = m[8] * m[13] - m[12] * m[9];

    double c5 = m[10] * m[15] - m[14] * m[11];
    double c4 = m[6] * m[15] - m[14] * m[7];
    double c3 = m[6] * m[11] - m[10] * m[7];
    double c2 = m[2] * m[15] - m[14] * m[3];
    double c1 = m[2] * m[11] - m[10] * m[3];
    double c0 = m[2] * m[7] - m[6] * m[3];

    return s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0;
}

bool lp_mat4_invert(const LpMat4 *in, LpMat4 *out) {
    if (!in || !out) return false;
    const double *m = in->m;
    double s0 = m[0] * m[5] - m[4] * m[1];
    double s1 = m[0] * m[9] - m[8] * m[1];
    double s2 = m[0] * m[13] - m[12] * m[1];
    double s3 = m[4] * m[9] - m[8] * m[5];
    double s4 = m[4] * m[13] - m[12] * m[5];
    double s5 = m[8] * m[13] - m[12] * m[9];

    double c5 = m[10] * m[15] - m[14] * m[11];
    double c4 = m[6] * m[15] - m[14] * m[7];
    double c3 = m[6] * m[11] - m[10] * m[7];
    double c2 = m[2] * m[15] - m[14] * m[3];
    double c1 = m[2] * m[11] - m[10] * m[3];
    double c0 = m[2] * m[7] - m[6] * m[3];

    double det = s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0;
    if (!isfinite(det) || fabs(det) < 1e-12) return false;
    double inv_det = 1.0 / det;

    LpMat4 r;
    r.m[0]  = ( m[5]  * c5 - m[9]  * c4 + m[13] * c3) * inv_det;
    r.m[4]  = (-m[4]  * c5 + m[8]  * c4 - m[12] * c3) * inv_det;
    r.m[8]  = ( m[7]  * s5 - m[11] * s4 + m[15] * s3) * inv_det;
    r.m[12] = (-m[6]  * s5 + m[10] * s4 - m[14] * s3) * inv_det;

    r.m[1]  = (-m[1]  * c5 + m[9]  * c2 - m[13] * c1) * inv_det;
    r.m[5]  = ( m[0]  * c5 - m[8]  * c2 + m[12] * c1) * inv_det;
    r.m[9]  = (-m[3]  * s5 + m[11] * s2 - m[15] * s1) * inv_det;
    r.m[13] = ( m[2]  * s5 - m[10] * s2 + m[14] * s1) * inv_det;

    r.m[2]  = ( m[1]  * c4 - m[5]  * c2 + m[13] * c0) * inv_det;
    r.m[6]  = (-m[0]  * c4 + m[4]  * c2 - m[12] * c0) * inv_det;
    r.m[10] = ( m[3]  * s4 - m[7]  * s2 + m[15] * s0) * inv_det;
    r.m[14] = (-m[2]  * s4 + m[6]  * s2 - m[14] * s0) * inv_det;

    r.m[3]  = (-m[1]  * c3 + m[5]  * c1 - m[9]  * c0) * inv_det;
    r.m[7]  = ( m[0]  * c3 - m[4]  * c1 + m[8]  * c0) * inv_det;
    r.m[11] = (-m[3]  * s3 + m[7]  * s1 - m[11] * s0) * inv_det;
    r.m[15] = ( m[2]  * s3 - m[6]  * s1 + m[10] * s0) * inv_det;

    *out = r;
    return lp_mat4_finite(out);
}

bool lp_mat4_is_plane_affine(const LpMat4 *m, double out_2d[6], bool *out_visible) {
    if (!m || !lp_mat4_finite(m)) {
        if (out_visible) *out_visible = false;
        return true;
    }
    if (fabs(m->m[3]) < 1e-7 && fabs(m->m[7]) < 1e-7) {
        double w = m->m[15];
        if (w <= 1e-4) {
            if (out_visible) *out_visible = false;
            return true;
        }
        double inv_w = 1.0 / w;
        double a  = m->m[0]  * inv_w;
        double b  = m->m[1]  * inv_w;
        double c  = m->m[4]  * inv_w;
        double d  = m->m[5]  * inv_w;
        double tx = m->m[12] * inv_w;
        double ty = m->m[13] * inv_w;
        double det2 = a * d - b * c;
        if (out_2d) {
            out_2d[0] = a;  out_2d[1] = b;
            out_2d[2] = c;  out_2d[3] = d;
            out_2d[4] = tx; out_2d[5] = ty;
        }
        if (out_visible) *out_visible = (isfinite(det2) && fabs(det2) > 1e-9);
        return true;
    }
    if (out_visible) *out_visible = true;
    return false;
}

bool lp_mat4_is_backface(const LpMat4 *m) {
    if (!m || !lp_mat4_finite(m)) return true;
    /* Cofactor C_{2,2} is the determinant of the 3x3 z=0 plane homography H.
     * In CSS Transforms Level 2 §2.1, an element is back-facing iff (M^-1)[2][2] < 0,
     * where (M^-1)[2][2] = C_{2,2} / det4(M). This keeps scaleX(-1) front-facing
     * while hiding rotateY(180deg) and perspective-angled back faces. */
    double c22 = lp_tf3d_det3(
        m->m[0], m->m[4], m->m[12],
        m->m[1], m->m[5], m->m[13],
        m->m[3], m->m[7], m->m[15]);
    double det4 = lp_tf3d_det4(m->m);
    if (fabs(det4) > 1e-12) {
        double inv22 = c22 / det4;
        return inv22 <= 1e-9;
    }
    /* Singular 4x4 (e.g. scaleZ(0)): visible unless plane projection itself collapsed. */
    return fabs(c22) <= 1e-12;
}

double lp_mat4_project_z(const LpMat4 *m, double x, double y) {
    if (!m) return 0.0;
    double z = m->m[2] * x + m->m[6] * y + m->m[14];
    double w = m->m[3] * x + m->m[7] * y + m->m[15];
    if (!isfinite(w) || fabs(w) < 1e-6) return -1e30;
    return z / w;
}

static bool lp_tf3d_invert_3x3(const double h[9], double inv[9]) {
    /* h is row-major:
     *   h[0] h[1] h[2]
     *   h[3] h[4] h[5]
     *   h[6] h[7] h[8] */
    double c00 =  (h[4] * h[8] - h[5] * h[7]);
    double c01 = -(h[3] * h[8] - h[5] * h[6]);
    double c02 =  (h[3] * h[7] - h[4] * h[6]);
    double det = h[0] * c00 + h[1] * c01 + h[2] * c02;
    if (!isfinite(det) || fabs(det) < 1e-12) return false;
    double id = 1.0 / det;
    inv[0] = c00 * id;
    inv[1] = -(h[1] * h[8] - h[2] * h[7]) * id;
    inv[2] =  (h[1] * h[5] - h[2] * h[4]) * id;
    inv[3] = c01 * id;
    inv[4] =  (h[0] * h[8] - h[2] * h[6]) * id;
    inv[5] = -(h[0] * h[5] - h[2] * h[3]) * id;
    inv[6] = c02 * id;
    inv[7] = -(h[0] * h[7] - h[1] * h[6]) * id;
    inv[8] =  (h[0] * h[4] - h[1] * h[3]) * id;
    for (int i = 0; i < 9; i++) {
        if (!isfinite(inv[i])) return false;
    }
    return true;
}

bool lp_mat4_unproject_point(const LpMat4 *m, double sx, double sy,
                             double *out_u, double *out_v) {
    if (!m || !lp_mat4_finite(m)) return false;
    double h[9] = {
        m->m[0], m->m[4], m->m[12],
        m->m[1], m->m[5], m->m[13],
        m->m[3], m->m[7], m->m[15]
    };
    double inv[9];
    if (!lp_tf3d_invert_3x3(h, inv)) return false;
    double lu = inv[0] * sx + inv[1] * sy + inv[2];
    double lv = inv[3] * sx + inv[4] * sy + inv[5];
    double lw = inv[6] * sx + inv[7] * sy + inv[8];
    if (!isfinite(lw) || fabs(lw) < 1e-12) return false;
    double u = lu / lw;
    double v = lv / lw;
    double w_fwd = m->m[3] * u + m->m[7] * v + m->m[15];
    if (!isfinite(w_fwd) || w_fwd <= LP_TF3D_W_MIN) return false;
    if (out_u) *out_u = u;
    if (out_v) *out_v = v;
    return true;
}

bool lp_transform3d_project_bounds(const LpMat4 *m_phys,
                                   double u0, double v0, double u1, double v1,
                                   int32_t clip_x0, int32_t clip_y0,
                                   int32_t clip_x1, int32_t clip_y1,
                                   LpTransformBounds *out) {
    if (!m_phys || !out || !lp_mat4_finite(m_phys) || u1 <= u0 || v1 <= v0) return false;
    typedef struct { double x, y, w; } HomogPt;
    double corners[4][2] = {{u0, v0}, {u1, v0}, {u1, v1}, {u0, v1}};
    HomogPt poly[8];
    int n = 4;
    for (int i = 0; i < 4; i++) {
        double u = corners[i][0], v = corners[i][1];
        poly[i].x = m_phys->m[0] * u + m_phys->m[4] * v + m_phys->m[12];
        poly[i].y = m_phys->m[1] * u + m_phys->m[5] * v + m_phys->m[13];
        poly[i].w = m_phys->m[3] * u + m_phys->m[7] * v + m_phys->m[15];
    }

    /* Sutherland-Hodgman clip against near plane w >= LP_TF3D_W_MIN */
    HomogPt clipped[8];
    int cn = 0;
    for (int i = 0; i < n; i++) {
        HomogPt a = poly[i];
        HomogPt b = poly[(i + 1) % n];
        bool a_in = a.w >= LP_TF3D_W_MIN;
        bool b_in = b.w >= LP_TF3D_W_MIN;
        if (a_in && b_in) {
            if (cn < 8) clipped[cn++] = b;
        } else if (a_in && !b_in) {
            double t = (LP_TF3D_W_MIN - a.w) / (b.w - a.w);
            if (cn < 8) {
                clipped[cn].x = a.x + t * (b.x - a.x);
                clipped[cn].y = a.y + t * (b.y - a.y);
                clipped[cn].w = LP_TF3D_W_MIN;
                cn++;
            }
        } else if (!a_in && b_in) {
            double t = (LP_TF3D_W_MIN - a.w) / (b.w - a.w);
            if (cn < 8) {
                clipped[cn].x = a.x + t * (b.x - a.x);
                clipped[cn].y = a.y + t * (b.y - a.y);
                clipped[cn].w = LP_TF3D_W_MIN;
                cn++;
            }
            if (cn < 8) clipped[cn++] = b;
        }
    }
    if (cn < 3) return false;

    double min_x = 1e30, min_y = 1e30, max_x = -1e30, max_y = -1e30;
    for (int i = 0; i < cn; i++) {
        double px = clipped[i].x / clipped[i].w;
        double py = clipped[i].y / clipped[i].w;
        if (!isfinite(px) || !isfinite(py)) return false;
        if (px < min_x) min_x = px;
        if (py < min_y) min_y = py;
        if (px > max_x) max_x = px;
        if (py > max_y) max_y = py;
    }

    int64_t x0 = (int64_t)floor(min_x) - 1;
    int64_t y0 = (int64_t)floor(min_y) - 1;
    int64_t x1 = (int64_t)ceil(max_x) + 1;
    int64_t y1 = (int64_t)ceil(max_y) + 1;

    if (clip_x1 > clip_x0 && clip_y1 > clip_y0) {
        if (x0 < clip_x0) x0 = clip_x0;
        if (y0 < clip_y0) y0 = clip_y0;
        if (x1 > clip_x1) x1 = clip_x1;
        if (y1 > clip_y1) y1 = clip_y1;
    }

    if (x1 <= x0 || y1 <= y0) return false;
    int64_t bw = x1 - x0;
    int64_t bh = y1 - y0;
    if (bw > (int64_t)LP_TF3D_MAX_DIM || bh > (int64_t)LP_TF3D_MAX_DIM ||
        (uint64_t)bw * (uint64_t)bh > LP_TF3D_MAX_PIXELS) {
        return false;
    }
    out->x0 = (int32_t)x0;
    out->y0 = (int32_t)y0;
    out->width = (int32_t)bw;
    out->height = (int32_t)bh;
    return true;
}

static inline uint8_t lp_tf3d_clamp_u8(double v) {
    if (v <= 0.0) return 0u;
    if (v >= 255.0) return 255u;
    return (uint8_t)(v + 0.5);
}

bool lp_transform3d_warp_buffer(const uint8_t *src,
                                uint32_t src_w, uint32_t src_h, uint32_t src_stride,
                                double src_ox, double src_oy, double src_scale,
                                const LpMat4 *m_phys,
                                uint8_t *dst,
                                int32_t dst_x0, int32_t dst_y0,
                                uint32_t dst_w, uint32_t dst_h, uint32_t dst_stride,
                                LpTransformPixelFormat format) {
    (void)format; /* Both BGRA8_PREMUL and RGBA8_PREMUL are 4 identical premultiplied channels */
    if (!src || !dst || !m_phys || !lp_mat4_finite(m_phys)) return false;
    if (src_w == 0 || src_h == 0 || dst_w == 0 || dst_h == 0) return false;
    if (src_w > LP_TF3D_MAX_DIM || src_h > LP_TF3D_MAX_DIM ||
        dst_w > LP_TF3D_MAX_DIM || dst_h > LP_TF3D_MAX_DIM) return false;
    if ((uint64_t)src_w * (uint64_t)src_h > LP_TF3D_MAX_PIXELS ||
        (uint64_t)dst_w * (uint64_t)dst_h > LP_TF3D_MAX_PIXELS) return false;
    if (src_stride < src_w * 4u || dst_stride < dst_w * 4u) return false;
    if (!isfinite(src_scale) || src_scale <= 0.0 || src_scale > 16.0) return false;

    /* Compose H = M_plane * T(src_ox, src_oy) * S(1/src_scale, 1/src_scale)
     * mapping source pixel space (sx, sy, 1) -> destination physical (X, Y, W). */
    double inv_s = 1.0 / src_scale;
    double h[9] = {
        m_phys->m[0] * inv_s,
        m_phys->m[4] * inv_s,
        m_phys->m[0] * src_ox + m_phys->m[4] * src_oy + m_phys->m[12],

        m_phys->m[1] * inv_s,
        m_phys->m[5] * inv_s,
        m_phys->m[1] * src_ox + m_phys->m[5] * src_oy + m_phys->m[13],

        m_phys->m[3] * inv_s,
        m_phys->m[7] * inv_s,
        m_phys->m[3] * src_ox + m_phys->m[7] * src_oy + m_phys->m[15]
    };
    double inv[9];
    if (!lp_tf3d_invert_3x3(h, inv)) return false;

    int32_t sw = (int32_t)src_w;
    int32_t sh = (int32_t)src_h;

    for (uint32_t py = 0; py < dst_h; py++) {
        uint8_t *row = dst + (size_t)py * dst_stride;
        memset(row, 0, (size_t)dst_w * 4u);
        double dy = (double)dst_y0 + (double)py + 0.5;
        double dx0 = (double)dst_x0 + 0.5;
        double su_row = inv[0] * dx0 + inv[1] * dy + inv[2];
        double sv_row = inv[3] * dx0 + inv[4] * dy + inv[5];
        double sw_row = inv[6] * dx0 + inv[7] * dy + inv[8];

        for (uint32_t px = 0; px < dst_w; px++) {
            double su = su_row + inv[0] * (double)px;
            double sv = sv_row + inv[3] * (double)px;
            double sw_v = sw_row + inv[6] * (double)px;
            if (fabs(sw_v) < 1e-12) continue;

            double sx_edge = su / sw_v;
            double sy_edge = sv / sw_v;
            /* Reject outside source + 0.5px bilinear AA margin */
            if (sx_edge < -0.5 || sx_edge > (double)sw + 0.5 ||
                sy_edge < -0.5 || sy_edge > (double)sh + 0.5) {
                continue;
            }
            /* Reject points behind the camera near plane */
            double w_fwd = h[6] * sx_edge + h[7] * sy_edge + h[8];
            if (w_fwd <= LP_TF3D_W_MIN) continue;

            /* Pixel-center sampling with transparent outside border for crisp edge AA */
            double fx = sx_edge - 0.5;
            double fy = sy_edge - 0.5;
            int32_t ix0 = (int32_t)floor(fx);
            int32_t iy0 = (int32_t)floor(fy);
            int32_t ix1 = ix0 + 1;
            int32_t iy1 = iy0 + 1;
            double tx = fx - (double)ix0;
            double ty = fy - (double)iy0;
            double w00 = (1.0 - tx) * (1.0 - ty);
            double w10 = tx * (1.0 - ty);
            double w01 = (1.0 - tx) * ty;
            double w11 = tx * ty;

            double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
            if (iy0 >= 0 && iy0 < sh) {
                const uint8_t *srow = src + (size_t)iy0 * src_stride;
                if (ix0 >= 0 && ix0 < sw) {
                    const uint8_t *p = srow + (size_t)ix0 * 4u;
                    c0 += w00 * p[0]; c1 += w00 * p[1]; c2 += w00 * p[2]; c3 += w00 * p[3];
                }
                if (ix1 >= 0 && ix1 < sw) {
                    const uint8_t *p = srow + (size_t)ix1 * 4u;
                    c0 += w10 * p[0]; c1 += w10 * p[1]; c2 += w10 * p[2]; c3 += w10 * p[3];
                }
            }
            if (iy1 >= 0 && iy1 < sh) {
                const uint8_t *srow = src + (size_t)iy1 * src_stride;
                if (ix0 >= 0 && ix0 < sw) {
                    const uint8_t *p = srow + (size_t)ix0 * 4u;
                    c0 += w01 * p[0]; c1 += w01 * p[1]; c2 += w01 * p[2]; c3 += w01 * p[3];
                }
                if (ix1 >= 0 && ix1 < sw) {
                    const uint8_t *p = srow + (size_t)ix1 * 4u;
                    c0 += w11 * p[0]; c1 += w11 * p[1]; c2 += w11 * p[2]; c3 += w11 * p[3];
                }
            }

            uint8_t *out_p = row + (size_t)px * 4u;
            uint8_t a = lp_tf3d_clamp_u8(c3);
            uint8_t r0 = lp_tf3d_clamp_u8(c0);
            uint8_t r1 = lp_tf3d_clamp_u8(c1);
            uint8_t r2 = lp_tf3d_clamp_u8(c2);
            /* Maintain premultiplied invariant ch <= a */
            if (r0 > a) r0 = a;
            if (r1 > a) r1 = a;
            if (r2 > a) r2 = a;
            out_p[0] = r0;
            out_p[1] = r1;
            out_p[2] = r2;
            out_p[3] = a;
        }
    }
    return true;
}
