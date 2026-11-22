/*
 * Lakeport Native — Pure C11 CSS Shapes Level 1 Implementation
 * (shape-outside, shape-margin, shape-image-threshold)
 *
 * Included directly by lpcss_native.c where lp_gradient_prepare,
 * lp_gradient_eval_srgb, lp_gradient_value_clone, and lp_gradient_value_free
 * are available in the same translation unit.
 */
#ifndef LP_SHAPE_OUTSIDE_NATIVE_IMPL_H
#define LP_SHAPE_OUTSIDE_NATIVE_IMPL_H

#include "lp_shape_outside_native.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#ifndef LP_SHAPE_PI
#define LP_SHAPE_PI 3.14159265358979323846
#endif

void lp_shape_outside_init(LpShapeOutside *so) {
    if (!so) return;
    memset(so, 0, sizeof(*so));
    so->kind = LP_SHAPE_OUTSIDE_NONE;
    so->ref_box = LP_CLIP_BOX_MARGIN;
    lp_clip_path_init(&so->shape);
}

void lp_shape_outside_free(LpShapeOutside *so) {
    if (!so) return;
    lp_clip_path_free(&so->shape);
    if (so->image.gradient) {
        lp_gradient_value_free(so->image.gradient);
        so->image.gradient = NULL;
    }
    free(so->image.url);
    so->image.url = NULL;
    so->image.kind = LP_MASK_IMG_NONE;
    so->kind = LP_SHAPE_OUTSIDE_NONE;
    so->ref_box = LP_CLIP_BOX_MARGIN;
}

bool lp_shape_outside_copy(const LpShapeOutside *src, LpShapeOutside *dst) {
    if (!dst) return false;
    lp_shape_outside_free(dst);
    if (!src || src->kind == LP_SHAPE_OUTSIDE_NONE) {
        lp_shape_outside_init(dst);
        return true;
    }
    dst->kind = src->kind;
    dst->ref_box = src->ref_box;
    if (src->kind == LP_SHAPE_OUTSIDE_BASIC) {
        if (!lp_clip_path_copy(&src->shape, &dst->shape)) {
            lp_shape_outside_free(dst);
            return false;
        }
    } else if (src->kind == LP_SHAPE_OUTSIDE_IMAGE) {
        dst->image.kind = src->image.kind;
        if (src->image.gradient) {
            dst->image.gradient = lp_gradient_value_clone(src->image.gradient);
            if (!dst->image.gradient) {
                lp_shape_outside_free(dst);
                return false;
            }
        }
        if (src->image.url) {
            size_t n = strlen(src->image.url);
            dst->image.url = (char *)malloc(n + 1);
            if (!dst->image.url) {
                lp_shape_outside_free(dst);
                return false;
            }
            memcpy(dst->image.url, src->image.url, n + 1);
        }
    }
    return true;
}

LpShapeOutside *lp_shape_outside_clone(const LpShapeOutside *src) {
    if (!src || src->kind == LP_SHAPE_OUTSIDE_NONE) return NULL;
    LpShapeOutside *dst = (LpShapeOutside *)malloc(sizeof(LpShapeOutside));
    if (!dst) return NULL;
    lp_shape_outside_init(dst);
    if (!lp_shape_outside_copy(src, dst)) {
        free(dst);
        return NULL;
    }
    return dst;
}

void lp_shape_outside_destroy(LpShapeOutside *so) {
    if (!so) return;
    lp_shape_outside_free(so);
    free(so);
}

bool lp_shape_outside_is_active(const LpShapeOutside *so) {
    return so != NULL && so->kind != LP_SHAPE_OUTSIDE_NONE;
}

/* ---- Flat single-allocation LpFloatShape representation -------------------------------------- */

typedef enum {
    LP_FSHAPE_EMPTY     = 0,
    LP_FSHAPE_CIRCLE    = 1,
    LP_FSHAPE_ELLIPSE   = 2,
    LP_FSHAPE_RRECT     = 3,
    LP_FSHAPE_POLY      = 4,
    LP_FSHAPE_SCANLINES = 5
} LpFloatShapeKind;

typedef struct {
    float ax, ay, bx, by;
} LpFloatShapeSeg;

typedef struct {
    float x, y;
} LpFloatShapePt;

typedef struct {
    float x0, x1; /* x1 <= x0 means empty row */
} LpFloatShapeSpan;

struct LpFloatShape {
    LpFloatShapeKind kind;
    float            mb_w;
    float            mb_h;
    float            margin; /* shape-margin in CSS px (>= 0) */
    union {
        struct {
            float cx, cy, r; /* effective radius already includes margin for CIRCLE */
        } circle;
        struct {
            float cx, cy, rx, ry; /* margin == 0 analytical ellipse */
        } ellipse;
        struct {
            float x0, y0, x1, y1;
            float rx[4]; /* TL, TR, BR, BL horizontal radii */
            float ry[4]; /* TL, TR, BR, BL vertical radii */
            bool  circular_corners;
        } rrect;
        struct {
            uint32_t seg_count;
            uint32_t vert_count;
            uint32_t seg_offset;  /* byte offset from start of LpFloatShape */
            uint32_t vert_offset; /* byte offset from start of LpFloatShape */
            float    min_y;
            float    max_y;
        } poly;
        struct {
            uint32_t row_count;
            uint32_t row_offset;  /* byte offset to LpFloatShapeSpan[row_count] */
            float    origin_y;    /* margin-box Y of row 0 */
            float    row_step;    /* CSS px per row (>= 1.0) */
        } scan;
    } u;
};

static LpFloatShape *lp_fshape_alloc_empty(float mb_w, float mb_h) {
    LpFloatShape *fs = (LpFloatShape *)calloc(1, sizeof(LpFloatShape));
    if (!fs) return NULL;
    fs->kind = LP_FSHAPE_EMPTY;
    fs->mb_w = mb_w;
    fs->mb_h = mb_h;
    return fs;
}

static float lp_fshape_len(LpClipLength l, float ref) {
    return l.px + l.pct * 0.01f * ref;
}

static void lp_fshape_ref_box(LpClipBox box,
                              const LpFloatShapeMetrics *m,
                              float *ox, float *oy, float *ow, float *oh) {
    float mb_w = m->border_w + m->margin_left + m->margin_right;
    float mb_h = m->border_h + m->margin_top + m->margin_bottom;
    float x = 0.0f, y = 0.0f, w = mb_w, h = mb_h;
    switch (box) {
        case LP_CLIP_BOX_BORDER:
            x = m->margin_left;
            y = m->margin_top;
            w = m->border_w;
            h = m->border_h;
            break;
        case LP_CLIP_BOX_PADDING:
            x = m->margin_left + m->border_left;
            y = m->margin_top + m->border_top;
            w = m->border_w - m->border_left - m->border_right;
            h = m->border_h - m->border_top - m->border_bottom;
            break;
        case LP_CLIP_BOX_CONTENT:
            x = m->margin_left + m->border_left + m->padding_left;
            y = m->margin_top + m->border_top + m->padding_top;
            w = m->border_w - m->border_left - m->border_right - m->padding_left - m->padding_right;
            h = m->border_h - m->border_top - m->border_bottom - m->padding_top - m->padding_bottom;
            break;
        case LP_CLIP_BOX_MARGIN:
        case LP_CLIP_BOX_NONE:
        default:
            x = 0.0f;
            y = 0.0f;
            w = mb_w;
            h = mb_h;
            break;
    }
    if (w < 0.0f) w = 0.0f;
    if (h < 0.0f) h = 0.0f;
    *ox = x; *oy = y; *ow = w; *oh = h;
}

static void lp_fshape_clamp_radii(float w, float h, float rx[4], float ry[4]) {
    for (int i = 0; i < 4; i++) {
        if (rx[i] < 0.0f || !isfinite(rx[i])) rx[i] = 0.0f;
        if (ry[i] < 0.0f || !isfinite(ry[i])) ry[i] = 0.0f;
    }
    float f = 1.0f;
    float s;
    s = rx[0] + rx[1]; if (s > 0.0f && w / s < f) f = w / s;
    s = rx[3] + rx[2]; if (s > 0.0f && w / s < f) f = w / s;
    s = ry[0] + ry[3]; if (s > 0.0f && h / s < f) f = h / s;
    s = ry[1] + ry[2]; if (s > 0.0f && h / s < f) f = h / s;
    if (f < 0.0f) f = 0.0f;
    if (f < 1.0f) {
        for (int i = 0; i < 4; i++) {
            rx[i] *= f;
            ry[i] *= f;
        }
    }
}

static LpFloatShape *lp_fshape_pack_poly(float mb_w, float mb_h, float margin,
                                         const LpFloatShapeSeg *segs, uint32_t seg_count,
                                         const LpFloatShapePt *verts, uint32_t vert_count) {
    if (seg_count == 0) return lp_fshape_alloc_empty(mb_w, mb_h);
    size_t hdr_sz = (sizeof(LpFloatShape) + 7u) & ~(size_t)7u;
    size_t seg_bytes = (size_t)seg_count * sizeof(LpFloatShapeSeg);
    size_t seg_aligned = (seg_bytes + 7u) & ~(size_t)7u;
    size_t vert_bytes = (size_t)vert_count * sizeof(LpFloatShapePt);
    size_t total = hdr_sz + seg_aligned + vert_bytes;
    LpFloatShape *fs = (LpFloatShape *)calloc(1, total);
    if (!fs) return NULL;
    fs->kind = LP_FSHAPE_POLY;
    fs->mb_w = mb_w;
    fs->mb_h = mb_h;
    fs->margin = margin;
    fs->u.poly.seg_count = seg_count;
    fs->u.poly.vert_count = vert_count;
    fs->u.poly.seg_offset = (uint32_t)hdr_sz;
    fs->u.poly.vert_offset = (uint32_t)(hdr_sz + seg_aligned);

    LpFloatShapeSeg *dst_s = (LpFloatShapeSeg *)((uint8_t *)fs + fs->u.poly.seg_offset);
    LpFloatShapePt *dst_v = (LpFloatShapePt *)((uint8_t *)fs + fs->u.poly.vert_offset);
    memcpy(dst_s, segs, seg_bytes);
    if (vert_count > 0) memcpy(dst_v, verts, vert_bytes);

    float min_y = 1e30f, max_y = -1e30f;
    for (uint32_t i = 0; i < seg_count; i++) {
        float y0 = segs[i].ay < segs[i].by ? segs[i].ay : segs[i].by;
        float y1 = segs[i].ay > segs[i].by ? segs[i].ay : segs[i].by;
        if (y0 < min_y) min_y = y0;
        if (y1 > max_y) max_y = y1;
    }
    fs->u.poly.min_y = min_y - margin;
    fs->u.poly.max_y = max_y + margin;
    return fs;
}

static LpFloatShape *lp_fshape_build_from_cmds(const LpClipCmdList *list,
                                               float mb_w, float mb_h, float margin) {
    if (!list || list->count == 0) return lp_fshape_alloc_empty(mb_w, mb_h);

    size_t seg_cap = list->count * 4u + 16u;
    size_t vert_cap = list->count * 4u + 16u;
    LpFloatShapeSeg *segs = (LpFloatShapeSeg *)malloc(seg_cap * sizeof(LpFloatShapeSeg));
    LpFloatShapePt *verts = (LpFloatShapePt *)malloc(vert_cap * sizeof(LpFloatShapePt));
    if (!segs || !verts) {
        free(segs);
        free(verts);
        return NULL;
    }
    uint32_t seg_n = 0;
    uint32_t vert_n = 0;

    float sx = 0.0f, sy = 0.0f;
    float cx = 0.0f, cy = 0.0f;
    bool has_cur = false;

    #define LP_FSHAPE_PUSH_SEG(ax_, ay_, bx_, by_) do { \
        float _dx = (bx_) - (ax_), _dy = (by_) - (ay_); \
        if (_dx * _dx + _dy * _dy > 1e-8f) { \
            if ((size_t)seg_n >= seg_cap) { \
                size_t nc = seg_cap * 2u; \
                LpFloatShapeSeg *ns = (LpFloatShapeSeg *)realloc(segs, nc * sizeof(LpFloatShapeSeg)); \
                if (!ns) { free(segs); free(verts); return NULL; } \
                segs = ns; seg_cap = nc; \
            } \
            segs[seg_n].ax = (ax_); segs[seg_n].ay = (ay_); \
            segs[seg_n].bx = (bx_); segs[seg_n].by = (by_); \
            seg_n++; \
        } \
    } while (0)

    #define LP_FSHAPE_PUSH_VERT(vx_, vy_) do { \
        if ((size_t)vert_n >= vert_cap) { \
            size_t nc = vert_cap * 2u; \
            LpFloatShapePt *nv = (LpFloatShapePt *)realloc(verts, nc * sizeof(LpFloatShapePt)); \
            if (!nv) { free(segs); free(verts); return NULL; } \
            verts = nv; vert_cap = nc; \
        } \
        verts[vert_n].x = (vx_); verts[vert_n].y = (vy_); \
        vert_n++; \
    } while (0)

    for (size_t i = 0; i < list->count; i++) {
        const LpClipCmd *c = &list->cmds[i];
        if (c->kind == LP_CLIP_CMD_MOVE_TO) {
            if (has_cur) LP_FSHAPE_PUSH_SEG(cx, cy, sx, sy);
            sx = cx = (float)c->x;
            sy = cy = (float)c->y;
            has_cur = true;
            LP_FSHAPE_PUSH_VERT(cx, cy);
        } else if (c->kind == LP_CLIP_CMD_LINE_TO) {
            float nx = (float)c->x, ny = (float)c->y;
            if (!has_cur) { sx = cx = nx; sy = cy = ny; has_cur = true; }
            else { LP_FSHAPE_PUSH_SEG(cx, cy, nx, ny); cx = nx; cy = ny; }
            LP_FSHAPE_PUSH_VERT(cx, cy);
        } else if (c->kind == LP_CLIP_CMD_CUBIC_TO) {
            if (!has_cur) { sx = cx = (float)c->x; sy = cy = (float)c->y; has_cur = true; }
            else {
                const int steps = 16;
                float p0x = cx, p0y = cy;
                float p1x = (float)c->x1, p1y = (float)c->y1;
                float p2x = (float)c->x2, p2y = (float)c->y2;
                float p3x = (float)c->x,  p3y = (float)c->y;
                float prevx = p0x, prevy = p0y;
                for (int s = 1; s <= steps; s++) {
                    float t = (float)s / (float)steps;
                    float it = 1.0f - t;
                    float qx = it*it*it*p0x + 3.0f*it*it*t*p1x + 3.0f*it*t*t*p2x + t*t*t*p3x;
                    float qy = it*it*it*p0y + 3.0f*it*it*t*p1y + 3.0f*it*t*t*p2y + t*t*t*p3y;
                    LP_FSHAPE_PUSH_SEG(prevx, prevy, qx, qy);
                    LP_FSHAPE_PUSH_VERT(qx, qy);
                    prevx = qx; prevy = qy;
                }
                cx = p3x; cy = p3y;
            }
        } else if (c->kind == LP_CLIP_CMD_CLOSE) {
            if (has_cur) {
                LP_FSHAPE_PUSH_SEG(cx, cy, sx, sy);
                cx = sx; cy = sy;
            }
            has_cur = false;
        }
    }
    if (has_cur) LP_FSHAPE_PUSH_SEG(cx, cy, sx, sy);

    #undef LP_FSHAPE_PUSH_SEG
    #undef LP_FSHAPE_PUSH_VERT

    LpFloatShape *fs = lp_fshape_pack_poly(mb_w, mb_h, margin, segs, seg_n, verts, vert_n);
    free(segs);
    free(verts);
    return fs;
}

static LpFloatShape *lp_fshape_build_rrect(float mb_w, float mb_h, float margin,
                                           float x0, float y0, float x1, float y1,
                                           const float in_rx[4], const float in_ry[4]) {
    float rw = x1 - x0, rh = y1 - y0;
    if (rw <= 1e-4f || rh <= 1e-4f) return lp_fshape_alloc_empty(mb_w, mb_h);
    float rx[4], ry[4];
    for (int i = 0; i < 4; i++) { rx[i] = in_rx[i]; ry[i] = in_ry[i]; }
    lp_fshape_clamp_radii(rw, rh, rx, ry);

    bool circular = true;
    for (int i = 0; i < 4; i++) {
        if (fabsf(rx[i] - ry[i]) > 1e-3f) { circular = false; break; }
    }

    if (circular || margin <= 1e-4f) {
        LpFloatShape *fs = (LpFloatShape *)calloc(1, sizeof(LpFloatShape));
        if (!fs) return NULL;
        fs->kind = LP_FSHAPE_RRECT;
        fs->mb_w = mb_w;
        fs->mb_h = mb_h;
        fs->margin = margin;
        fs->u.rrect.x0 = x0;
        fs->u.rrect.y0 = y0;
        fs->u.rrect.x1 = x1;
        fs->u.rrect.y1 = y1;
        for (int i = 0; i < 4; i++) {
            fs->u.rrect.rx[i] = rx[i];
            fs->u.rrect.ry[i] = ry[i];
        }
        fs->u.rrect.circular_corners = circular;
        return fs;
    }

    /* Elliptical corners + non-zero shape-margin: flatten boundary to polygon for exact disk dilation. */
    const int kSteps = 16;
    LpFloatShapePt pts[4 * (16 + 1)];
    LpFloatShapeSeg segs[4 * (16 + 1)];
    uint32_t vn = 0;
    /* Corners: TR (-pi/2..0), BR (0..pi/2), BL (pi/2..pi), TL (pi..3pi/2) */
    const float c_cx[4] = { x1 - rx[1], x1 - rx[2], x0 + rx[3], x0 + rx[0] };
    const float c_cy[4] = { y0 + ry[1], y1 - ry[2], y1 - ry[3], y0 + ry[0] };
    const float c_rx[4] = { rx[1], rx[2], rx[3], rx[0] };
    const float c_ry[4] = { ry[1], ry[2], ry[3], ry[0] };
    const double a0[4]  = { -LP_SHAPE_PI * 0.5, 0.0, LP_SHAPE_PI * 0.5, LP_SHAPE_PI };
    for (int c = 0; c < 4; c++) {
        int n = (c_rx[c] > 1e-3f || c_ry[c] > 1e-3f) ? kSteps : 1;
        for (int s = 0; s <= n; s++) {
            double ang = a0[c] + (LP_SHAPE_PI * 0.5) * ((double)s / (double)n);
            float px = c_cx[c] + c_rx[c] * (float)cos(ang);
            float py = c_cy[c] + c_ry[c] * (float)sin(ang);
            if (vn == 0 || fabsf(px - pts[vn - 1].x) > 1e-4f || fabsf(py - pts[vn - 1].y) > 1e-4f) {
                pts[vn].x = px; pts[vn].y = py; vn++;
            }
        }
    }
    uint32_t sn = 0;
    for (uint32_t i = 0; i < vn; i++) {
        uint32_t j = (i + 1u) % vn;
        float dx = pts[j].x - pts[i].x, dy = pts[j].y - pts[i].y;
        if (dx * dx + dy * dy > 1e-8f) {
            segs[sn].ax = pts[i].x; segs[sn].ay = pts[i].y;
            segs[sn].bx = pts[j].x; segs[sn].by = pts[j].y;
            sn++;
        }
    }
    return lp_fshape_pack_poly(mb_w, mb_h, margin, segs, sn, pts, vn);
}

static LpFloatShape *lp_fshape_build_image(const LpShapeOutside *so,
                                           const LpFloatShapeMetrics *m,
                                           float mb_w, float mb_h, float margin) {
    /* CSS Shapes 1 §4.2: <image> is sized & positioned in the float's content box. */
    float cbx, cby, cbw, cbh;
    lp_fshape_ref_box(LP_CLIP_BOX_CONTENT, m, &cbx, &cby, &cbw, &cbh);
    if (cbw < 0.5f || cbh < 0.5f) return lp_fshape_alloc_empty(mb_w, mb_h);

    float thresh = m->image_threshold;
    if (thresh < 0.0f) thresh = 0.0f;
    if (thresh >= 1.0f) return lp_fshape_alloc_empty(mb_w, mb_h);

    if (so->image.kind != LP_MASK_IMG_GRADIENT || !so->image.gradient) {
        return lp_fshape_alloc_empty(mb_w, mb_h);
    }

    float scale = 2.0f;
    int iw = (int)ceilf(cbw * scale);
    int ih = (int)ceilf(cbh * scale);
    if (iw < 1) iw = 1;
    if (ih < 1) ih = 1;
    int max_dim = iw > ih ? iw : ih;
    if (max_dim > 512) {
        scale *= 512.0f / (float)max_dim;
        iw = (int)ceilf(cbw * scale);
        ih = (int)ceilf(cbh * scale);
        if (iw < 1) iw = 1;
        if (ih < 1) ih = 1;
    }

    LpPreparedGradient *pg = NULL;
    LpValueStatus pst = lp_gradient_prepare(so->image.gradient, (double)iw, (double)ih, &pg);
    if (pst == LP_VALUE_OOM) return NULL;
    if (pst != LP_VALUE_OK || !pg) return lp_fshape_alloc_empty(mb_w, mb_h);

    LpFloatShapeSpan *raw_rows = (LpFloatShapeSpan *)malloc((size_t)ih * sizeof(LpFloatShapeSpan));
    if (!raw_rows) {
        lp_gradient_prepared_free(pg);
        return NULL;
    }

    bool any_active = false;
    float inv_scale = 1.0f / scale;
    for (int py = 0; py < ih; py++) {
        int lx = -1, rx = -1;
        for (int px = 0; px < iw; px++) {
            double rgba[4] = {0.0, 0.0, 0.0, 0.0};
            lp_gradient_eval_srgb(pg, (double)px + 0.5, (double)py + 0.5, rgba);
            /* Strict > per CSS Shapes Level 1 §6.2 */
            if ((float)rgba[3] > thresh + 1e-6f) {
                if (lx < 0) lx = px;
                rx = px;
            }
        }
        if (lx >= 0) {
            raw_rows[py].x0 = cbx + (float)lx * inv_scale;
            raw_rows[py].x1 = cbx + (float)(rx + 1) * inv_scale;
            if (raw_rows[py].x1 > cbx + cbw) raw_rows[py].x1 = cbx + cbw;
            any_active = true;
        } else {
            raw_rows[py].x0 = 0.0f;
            raw_rows[py].x1 = 0.0f;
        }
    }
    lp_gradient_prepared_free(pg);

    if (!any_active) {
        free(raw_rows);
        return lp_fshape_alloc_empty(mb_w, mb_h);
    }

    /* Output rows span [0, out_rows) at row_step = inv_scale in margin-box coords. */
    float step = inv_scale;
    int out_rows = (int)ceilf(mb_h / step);
    if (out_rows < 1) out_rows = 1;
    if (out_rows > 1024) {
        step = mb_h / 1024.0f;
        out_rows = 1024;
    }

    size_t hdr_sz = (sizeof(LpFloatShape) + 7u) & ~(size_t)7u;
    size_t total = hdr_sz + (size_t)out_rows * sizeof(LpFloatShapeSpan);
    LpFloatShape *fs = (LpFloatShape *)calloc(1, total);
    if (!fs) {
        free(raw_rows);
        return NULL;
    }
    fs->kind = LP_FSHAPE_SCANLINES;
    fs->mb_w = mb_w;
    fs->mb_h = mb_h;
    fs->margin = margin;
    fs->u.scan.row_count = (uint32_t)out_rows;
    fs->u.scan.row_offset = (uint32_t)hdr_sz;
    fs->u.scan.origin_y = 0.0f;
    fs->u.scan.row_step = step;

    LpFloatShapeSpan *dst = (LpFloatShapeSpan *)((uint8_t *)fs + hdr_sz);
    for (int i = 0; i < out_rows; i++) {
        dst[i].x0 = 1e30f;
        dst[i].x1 = -1e30f;
    }

    for (int sy = 0; sy < ih; sy++) {
        if (raw_rows[sy].x1 <= raw_rows[sy].x0) continue;
        float src_y0 = cby + (float)sy * inv_scale;
        float src_y1 = src_y0 + inv_scale;
        float exp_y0 = src_y0 - margin;
        float exp_y1 = src_y1 + margin;
        int r0 = (int)floorf(exp_y0 / step);
        int r1 = (int)ceilf(exp_y1 / step) - 1;
        if (r0 < 0) r0 = 0;
        if (r1 >= out_rows) r1 = out_rows - 1;
        for (int ty = r0; ty <= r1; ty++) {
            float ry0 = (float)ty * step;
            float ry1 = ry0 + step;
            float dy = 0.0f;
            if (ry1 < src_y0) dy = src_y0 - ry1;
            else if (ry0 > src_y1) dy = ry0 - src_y1;
            if (dy >= margin + 1e-4f && margin > 0.0f) continue;
            float dx = (margin > 1e-4f) ? sqrtf(fmaxf(0.0f, margin * margin - dy * dy)) : 0.0f;
            float nx0 = raw_rows[sy].x0 - dx;
            float nx1 = raw_rows[sy].x1 + dx;
            if (nx0 < 0.0f) nx0 = 0.0f;
            if (nx1 > mb_w) nx1 = mb_w;
            if (nx1 > nx0 + 1e-4f) {
                if (nx0 < dst[ty].x0) dst[ty].x0 = nx0;
                if (nx1 > dst[ty].x1) dst[ty].x1 = nx1;
            }
        }
    }

    for (int i = 0; i < out_rows; i++) {
        if (dst[i].x1 <= dst[i].x0) {
            dst[i].x0 = 0.0f;
            dst[i].x1 = 0.0f;
        }
    }

    free(raw_rows);
    return fs;
}

LpFloatShape *lp_float_shape_build(const LpShapeOutside *so,
                                   const LpFloatShapeMetrics *m) {
    if (!so || so->kind == LP_SHAPE_OUTSIDE_NONE || !m) return NULL;

    float mb_w = m->border_w + m->margin_left + m->margin_right;
    float mb_h = m->border_h + m->margin_top + m->margin_bottom;
    if (mb_w <= 1e-4f || mb_h <= 1e-4f) return lp_fshape_alloc_empty(fmaxf(0.0f, mb_w), fmaxf(0.0f, mb_h));

    float margin = m->shape_margin_px > 0.0f ? m->shape_margin_px : 0.0f;

    if (so->kind == LP_SHAPE_OUTSIDE_BOX) {
        float rx0, ry0, rw, rh;
        lp_fshape_ref_box(so->ref_box, m, &rx0, &ry0, &rw, &rh);
        return lp_fshape_build_rrect(mb_w, mb_h, margin, rx0, ry0, rx0 + rw, ry0 + rh,
                                     m->radii, m->radii);
    }

    if (so->kind == LP_SHAPE_OUTSIDE_IMAGE) {
        return lp_fshape_build_image(so, m, mb_w, mb_h, margin);
    }

    /* LP_SHAPE_OUTSIDE_BASIC */
    LpClipBox ref_box = (so->ref_box != LP_CLIP_BOX_NONE) ? so->ref_box : LP_CLIP_BOX_MARGIN;
    float bx, by, bw, bh;
    lp_fshape_ref_box(ref_box, m, &bx, &by, &bw, &bh);
    const LpClipPath *cp = &so->shape;

    if (cp->shape == LP_CLIP_SHAPE_CIRCLE) {
        float ox = lp_fshape_len(cp->center.x, bw);
        float oy = lp_fshape_len(cp->center.y, bh);
        float cx = cp->center.from_right  ? (bx + bw - ox) : (bx + ox);
        float cy = cp->center.from_bottom ? (by + bh - oy) : (by + oy);
        float r = 0.0f;
        if (cp->radius_x.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
            float dl = fabsf(cx - bx), dr = fabsf((bx + bw) - cx);
            float dt = fabsf(cy - by), db = fabsf((by + bh) - cy);
            r = fminf(fminf(dl, dr), fminf(dt, db));
        } else if (cp->radius_x.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
            float dl = fabsf(cx - bx), dr = fabsf((bx + bw) - cx);
            float dt = fabsf(cy - by), db = fabsf((by + bh) - cy);
            r = fmaxf(fmaxf(dl, dr), fmaxf(dt, db));
        } else {
            float ref_diag = sqrtf((bw * bw + bh * bh) * 0.5f);
            r = cp->radius_x.px + cp->radius_x.pct * 0.01f * ref_diag;
        }
        if (r <= 1e-5f) return lp_fshape_alloc_empty(mb_w, mb_h);
        LpFloatShape *fs = (LpFloatShape *)calloc(1, sizeof(LpFloatShape));
        if (!fs) return NULL;
        fs->kind = LP_FSHAPE_CIRCLE;
        fs->mb_w = mb_w;
        fs->mb_h = mb_h;
        fs->margin = margin;
        fs->u.circle.cx = cx;
        fs->u.circle.cy = cy;
        fs->u.circle.r = r + margin;
        return fs;
    }

    if (cp->shape == LP_CLIP_SHAPE_ELLIPSE) {
        float ox = lp_fshape_len(cp->center.x, bw);
        float oy = lp_fshape_len(cp->center.y, bh);
        float cx = cp->center.from_right  ? (bx + bw - ox) : (bx + ox);
        float cy = cp->center.from_bottom ? (by + bh - oy) : (by + oy);
        float rx = 0.0f, ry = 0.0f;
        if (cp->radius_x.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
            rx = fminf(fabsf(cx - bx), fabsf((bx + bw) - cx));
        } else if (cp->radius_x.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
            rx = fmaxf(fabsf(cx - bx), fabsf((bx + bw) - cx));
        } else {
            rx = cp->radius_x.px + cp->radius_x.pct * 0.01f * bw;
        }
        if (cp->radius_y.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
            ry = fminf(fabsf(cy - by), fabsf((by + bh) - cy));
        } else if (cp->radius_y.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
            ry = fmaxf(fabsf(cy - by), fabsf((by + bh) - cy));
        } else {
            ry = cp->radius_y.px + cp->radius_y.pct * 0.01f * bh;
        }
        if (rx <= 1e-5f || ry <= 1e-5f) return lp_fshape_alloc_empty(mb_w, mb_h);
        if (margin <= 1e-4f) {
            LpFloatShape *fs = (LpFloatShape *)calloc(1, sizeof(LpFloatShape));
            if (!fs) return NULL;
            fs->kind = LP_FSHAPE_ELLIPSE;
            fs->mb_w = mb_w;
            fs->mb_h = mb_h;
            fs->margin = 0.0f;
            fs->u.ellipse.cx = cx;
            fs->u.ellipse.cy = cy;
            fs->u.ellipse.rx = rx;
            fs->u.ellipse.ry = ry;
            return fs;
        }
        /* Dilated ellipse: 128-segment polygon + exact Minkowski disk dilation */
        const uint32_t kN = 128u;
        LpFloatShapePt pts[128];
        LpFloatShapeSeg segs[128];
        for (uint32_t i = 0; i < kN; i++) {
            double ang = (2.0 * LP_SHAPE_PI * (double)i) / (double)kN;
            pts[i].x = cx + rx * (float)cos(ang);
            pts[i].y = cy + ry * (float)sin(ang);
        }
        for (uint32_t i = 0; i < kN; i++) {
            uint32_t j = (i + 1u) % kN;
            segs[i].ax = pts[i].x; segs[i].ay = pts[i].y;
            segs[i].bx = pts[j].x; segs[i].by = pts[j].y;
        }
        return lp_fshape_pack_poly(mb_w, mb_h, margin, segs, kN, pts, kN);
    }

    if (cp->shape == LP_CLIP_SHAPE_INSET ||
        cp->shape == LP_CLIP_SHAPE_RECT ||
        cp->shape == LP_CLIP_SHAPE_XYWH) {
        float x0 = bx, y0 = by, x1 = bx + bw, y1 = by + bh;
        if (cp->shape == LP_CLIP_SHAPE_INSET) {
            float t = lp_fshape_len(cp->rect_vals[0], bh);
            float r = lp_fshape_len(cp->rect_vals[1], bw);
            float b = lp_fshape_len(cp->rect_vals[2], bh);
            float l = lp_fshape_len(cp->rect_vals[3], bw);
            if (l + r > bw && l + r > 0.0f) {
                float s = bw / (l + r); l *= s; r *= s;
            }
            if (t + b > bh && t + b > 0.0f) {
                float s = bh / (t + b); t *= s; b *= s;
            }
            x0 = bx + l; y0 = by + t; x1 = bx + bw - r; y1 = by + bh - b;
        } else if (cp->shape == LP_CLIP_SHAPE_RECT) {
            float t = cp->rect_vals[0].is_auto ? 0.0f : lp_fshape_len(cp->rect_vals[0], bh);
            float r = cp->rect_vals[1].is_auto ? bw   : lp_fshape_len(cp->rect_vals[1], bw);
            float b = cp->rect_vals[2].is_auto ? bh   : lp_fshape_len(cp->rect_vals[2], bh);
            float l = cp->rect_vals[3].is_auto ? 0.0f : lp_fshape_len(cp->rect_vals[3], bw);
            if (r < l) r = l;
            if (b < t) b = t;
            x0 = bx + l; y0 = by + t; x1 = bx + r; y1 = by + b;
        } else {
            float x = lp_fshape_len(cp->rect_vals[0], bw);
            float y = lp_fshape_len(cp->rect_vals[1], bh);
            float w = fmaxf(0.0f, lp_fshape_len(cp->rect_vals[2], bw));
            float h = fmaxf(0.0f, lp_fshape_len(cp->rect_vals[3], bh));
            x0 = bx + x; y0 = by + y; x1 = x0 + w; y1 = y0 + h;
        }
        float crx[4] = {0, 0, 0, 0}, cry[4] = {0, 0, 0, 0};
        if (cp->has_round) {
            for (int i = 0; i < 4; i++) {
                crx[i] = lp_fshape_len(cp->round_rx[i], bw);
                cry[i] = lp_fshape_len(cp->round_ry[i], bh);
            }
        }
        return lp_fshape_build_rrect(mb_w, mb_h, margin, x0, y0, x1, y1, crx, cry);
    }

    if (cp->shape == LP_CLIP_SHAPE_POLYGON || cp->shape == LP_CLIP_SHAPE_PATH) {
        LpClipMetrics cm;
        memset(&cm, 0, sizeof(cm));
        cm.box_w = m->border_w;
        cm.box_h = m->border_h;
        cm.border_top = m->border_top;
        cm.border_right = m->border_right;
        cm.border_bottom = m->border_bottom;
        cm.border_left = m->border_left;
        cm.padding_top = m->padding_top;
        cm.padding_right = m->padding_right;
        cm.padding_bottom = m->padding_bottom;
        cm.padding_left = m->padding_left;
        cm.margin_top = m->margin_top;
        cm.margin_right = m->margin_right;
        cm.margin_bottom = m->margin_bottom;
        cm.margin_left = m->margin_left;
        for (int i = 0; i < 4; i++) cm.radii[i] = m->radii[i];

        LpClipPath tmp_cp = *cp;
        tmp_cp.active = true;
        tmp_cp.ref_box = ref_box;

        LpClipCmdList cmds;
        memset(&cmds, 0, sizeof(cmds));
        if (!lp_clip_path_build_commands(&tmp_cp, &cm, (double)m->margin_left, (double)m->margin_top, &cmds)) {
            return NULL;
        }
        LpFloatShape *fs = lp_fshape_build_from_cmds(&cmds, mb_w, mb_h, margin);
        lp_clip_path_cmd_list_free(&cmds);
        return fs;
    }

    return lp_fshape_alloc_empty(mb_w, mb_h);
}

void lp_float_shape_free(LpFloatShape *fs) {
    free(fs);
}

/* ---- Exact Horizontal Band Exclusion Query --------------------------------------------------- */

static void lp_fshape_clip_seg_y(float ax, float ay, float bx, float by,
                                 float y0, float y1,
                                 bool *hit, float *min_x, float *max_x) {
    float sy0 = ay < by ? ay : by;
    float sy1 = ay > by ? ay : by;
    if (sy1 <= y0 + 1e-4f || sy0 >= y1 - 1e-4f) {
        /* Horizontal edge strictly inside (y0, y1) still counts. */
        if (fabsf(by - ay) <= 1e-4f && ay > y0 + 1e-4f && ay < y1 - 1e-4f) {
            float xlo = ax < bx ? ax : bx;
            float xhi = ax > bx ? ax : bx;
            if (!*hit || xlo < *min_x) *min_x = xlo;
            if (!*hit || xhi > *max_x) *max_x = xhi;
            *hit = true;
        }
        return;
    }
    float dy = by - ay;
    float t0 = 0.0f, t1 = 1.0f;
    if (fabsf(dy) > 1e-6f) {
        float ta = (y0 - ay) / dy;
        float tb = (y1 - ay) / dy;
        float lo = ta < tb ? ta : tb;
        float hi = ta > tb ? ta : tb;
        if (lo > t0) t0 = lo;
        if (hi < t1) t1 = hi;
        if (t1 < t0) return;
    }
    float x_a = ax + (bx - ax) * t0;
    float x_b = ax + (bx - ax) * t1;
    float xlo = x_a < x_b ? x_a : x_b;
    float xhi = x_a > x_b ? x_a : x_b;
    if (!*hit || xlo < *min_x) *min_x = xlo;
    if (!*hit || xhi > *max_x) *max_x = xhi;
    *hit = true;
}

bool lp_float_shape_band_x(const void *shape_ptr,
                           float y0,
                           float y1,
                           float *out_x0,
                           float *out_x1) {
    const LpFloatShape *fs = (const LpFloatShape *)shape_ptr;
    if (!fs || fs->kind == LP_FSHAPE_EMPTY) return false;

    /* Clamp vertical query band to float's margin box [0, mb_h]. */
    float by0 = y0 > 0.0f ? y0 : 0.0f;
    float by1 = y1 < fs->mb_h ? y1 : fs->mb_h;
    if (by1 <= by0 + 1e-4f) return false;

    float min_x = 1e30f;
    float max_x = -1e30f;
    bool hit = false;

    switch (fs->kind) {
        case LP_FSHAPE_CIRCLE: {
            float cx = fs->u.circle.cx;
            float cy = fs->u.circle.cy;
            float r  = fs->u.circle.r;
            float dy = (cy < by0) ? (by0 - cy) : (cy > by1 ? (cy - by1) : 0.0f);
            if (dy < r - 1e-4f) {
                float dx = sqrtf(fmaxf(0.0f, r * r - dy * dy));
                min_x = cx - dx;
                max_x = cx + dx;
                hit = true;
            }
            break;
        }
        case LP_FSHAPE_ELLIPSE: {
            float cx = fs->u.ellipse.cx;
            float cy = fs->u.ellipse.cy;
            float rx = fs->u.ellipse.rx;
            float ry = fs->u.ellipse.ry;
            float dy = (cy < by0) ? (by0 - cy) : (cy > by1 ? (cy - by1) : 0.0f);
            if (dy < ry - 1e-4f) {
                float u = dy / ry;
                float dx = rx * sqrtf(fmaxf(0.0f, 1.0f - u * u));
                min_x = cx - dx;
                max_x = cx + dx;
                hit = true;
            }
            break;
        }
        case LP_FSHAPE_RRECT: {
            float m = fs->margin;
            float rx0 = fs->u.rrect.x0, ry0 = fs->u.rrect.y0;
            float rx1 = fs->u.rrect.x1, ry1 = fs->u.rrect.y1;
            float ey0 = ry0 - m, ey1 = ry1 + m;
            if (by1 <= ey0 + 1e-4f || by0 >= ey1 - 1e-4f) break;

            float cy0 = by0 > ey0 ? by0 : ey0;
            float cy1 = by1 < ey1 ? by1 : ey1;

            /* Left edge over [cy0, cy1] */
            float tl_ry = fs->u.rrect.ry[0], bl_ry = fs->u.rrect.ry[3];
            float tl_rx = fs->u.rrect.rx[0], bl_rx = fs->u.rrect.rx[3];
            float l_straight0 = ry0 + tl_ry, l_straight1 = ry1 - bl_ry;
            float lx = 1e30f;
            if (cy1 > l_straight0 - 1e-4f && cy0 < l_straight1 + 1e-4f && l_straight1 >= l_straight0 - 1e-4f) {
                lx = rx0 - m;
            } else {
                /* Top-left corner */
                float c_x = rx0 + tl_rx, c_y = ry0 + tl_ry;
                float dy = (c_y < cy0) ? (cy0 - c_y) : (c_y > cy1 ? (c_y - cy1) : 0.0f);
                float erx = tl_rx + m, ery = tl_ry + m;
                if (ery > 1e-4f && dy < ery - 1e-4f) {
                    float u = dy / ery;
                    float cand = c_x - erx * sqrtf(fmaxf(0.0f, 1.0f - u * u));
                    if (cand < lx) lx = cand;
                }
                /* Bottom-left corner */
                c_x = rx0 + bl_rx; c_y = ry1 - bl_ry;
                dy = (c_y < cy0) ? (cy0 - c_y) : (c_y > cy1 ? (c_y - cy1) : 0.0f);
                erx = bl_rx + m; ery = bl_ry + m;
                if (ery > 1e-4f && dy < ery - 1e-4f) {
                    float u = dy / ery;
                    float cand = c_x - erx * sqrtf(fmaxf(0.0f, 1.0f - u * u));
                    if (cand < lx) lx = cand;
                }
            }

            /* Right edge over [cy0, cy1] */
            float tr_ry = fs->u.rrect.ry[1], br_ry = fs->u.rrect.ry[2];
            float tr_rx = fs->u.rrect.rx[1], br_rx = fs->u.rrect.rx[2];
            float r_straight0 = ry0 + tr_ry, r_straight1 = ry1 - br_ry;
            float rx = -1e30f;
            if (cy1 > r_straight0 - 1e-4f && cy0 < r_straight1 + 1e-4f && r_straight1 >= r_straight0 - 1e-4f) {
                rx = rx1 + m;
            } else {
                /* Top-right corner */
                float c_x = rx1 - tr_rx, c_y = ry0 + tr_ry;
                float dy = (c_y < cy0) ? (cy0 - c_y) : (c_y > cy1 ? (c_y - cy1) : 0.0f);
                float erx = tr_rx + m, ery = tr_ry + m;
                if (ery > 1e-4f && dy < ery - 1e-4f) {
                    float u = dy / ery;
                    float cand = c_x + erx * sqrtf(fmaxf(0.0f, 1.0f - u * u));
                    if (cand > rx) rx = cand;
                }
                /* Bottom-right corner */
                c_x = rx1 - br_rx; c_y = ry1 - br_ry;
                dy = (c_y < cy0) ? (cy0 - c_y) : (c_y > cy1 ? (c_y - cy1) : 0.0f);
                erx = br_rx + m; ery = br_ry + m;
                if (ery > 1e-4f && dy < ery - 1e-4f) {
                    float u = dy / ery;
                    float cand = c_x + erx * sqrtf(fmaxf(0.0f, 1.0f - u * u));
                    if (cand > rx) rx = cand;
                }
            }

            if (rx > lx + 1e-4f) {
                min_x = lx;
                max_x = rx;
                hit = true;
            }
            break;
        }
        case LP_FSHAPE_POLY: {
            if (by1 <= fs->u.poly.min_y + 1e-4f || by0 >= fs->u.poly.max_y - 1e-4f) break;
            const LpFloatShapeSeg *segs = (const LpFloatShapeSeg *)((const uint8_t *)fs + fs->u.poly.seg_offset);
            const LpFloatShapePt *verts = (const LpFloatShapePt *)((const uint8_t *)fs + fs->u.poly.vert_offset);
            uint32_t sn = fs->u.poly.seg_count;
            uint32_t vn = fs->u.poly.vert_count;
            float m = fs->margin;

            for (uint32_t i = 0; i < sn; i++) {
                lp_fshape_clip_seg_y(segs[i].ax, segs[i].ay, segs[i].bx, segs[i].by,
                                     by0, by1, &hit, &min_x, &max_x);
                if (m > 1e-4f) {
                    float dx = segs[i].bx - segs[i].ax;
                    float dy = segs[i].by - segs[i].ay;
                    float len = sqrtf(dx * dx + dy * dy);
                    if (len > 1e-5f) {
                        float nx = (-dy / len) * m;
                        float ny = ( dx / len) * m;
                        lp_fshape_clip_seg_y(segs[i].ax + nx, segs[i].ay + ny,
                                             segs[i].bx + nx, segs[i].by + ny,
                                             by0, by1, &hit, &min_x, &max_x);
                        lp_fshape_clip_seg_y(segs[i].ax - nx, segs[i].ay - ny,
                                             segs[i].bx - nx, segs[i].by - ny,
                                             by0, by1, &hit, &min_x, &max_x);
                    }
                }
            }
            if (m > 1e-4f) {
                for (uint32_t i = 0; i < vn; i++) {
                    float vy = verts[i].y;
                    float dy = (vy < by0) ? (by0 - vy) : (vy > by1 ? (vy - by1) : 0.0f);
                    if (dy < m - 1e-4f) {
                        float dx = sqrtf(fmaxf(0.0f, m * m - dy * dy));
                        float lx = verts[i].x - dx;
                        float rx = verts[i].x + dx;
                        if (!hit || lx < min_x) min_x = lx;
                        if (!hit || rx > max_x) max_x = rx;
                        hit = true;
                    }
                }
            }
            break;
        }
        case LP_FSHAPE_SCANLINES: {
            const LpFloatShapeSpan *rows = (const LpFloatShapeSpan *)((const uint8_t *)fs + fs->u.scan.row_offset);
            float step = fs->u.scan.row_step;
            int r0 = (int)floorf((by0 - fs->u.scan.origin_y) / step);
            int r1 = (int)ceilf((by1 - fs->u.scan.origin_y) / step) - 1;
            if (r0 < 0) r0 = 0;
            if (r1 >= (int)fs->u.scan.row_count) r1 = (int)fs->u.scan.row_count - 1;
            for (int r = r0; r <= r1; r++) {
                if (rows[r].x1 > rows[r].x0 + 1e-4f) {
                    if (!hit || rows[r].x0 < min_x) min_x = rows[r].x0;
                    if (!hit || rows[r].x1 > max_x) max_x = rows[r].x1;
                    hit = true;
                }
            }
            break;
        }
        case LP_FSHAPE_EMPTY:
        default:
            break;
    }

    if (!hit) return false;
    if (min_x < 0.0f) min_x = 0.0f;
    if (max_x > fs->mb_w) max_x = fs->mb_w;
    if (max_x <= min_x + 1e-4f) return false;

    if (out_x0) *out_x0 = min_x;
    if (out_x1) *out_x1 = max_x;
    return true;
}

#endif /* LP_SHAPE_OUTSIDE_NATIVE_IMPL_H */
