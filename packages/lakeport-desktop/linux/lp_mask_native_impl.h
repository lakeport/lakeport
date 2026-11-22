#ifndef LP_MASK_NATIVE_IMPL_H
#define LP_MASK_NATIVE_IMPL_H

/* Pure-C11 CSS Masking Level 1 implementation.
 * Included in lpcss_native.c where lp_gradient_prepare / lp_gradient_eval_srgb
 * are available in the same translation unit. */

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "lp_mask_native.h"

void lp_svg_mask_def_free(LpSvgMaskDef *def) {
    if (!def) return;
    if (def->shapes) {
        for (uint32_t i = 0; i < def->shape_count; i++) {
            lp_clip_path_cmd_list_free(&def->shapes[i].path);
        }
        free(def->shapes);
    }
    free(def);
}

LpSvgMaskDef *lp_svg_mask_def_clone(const LpSvgMaskDef *src) {
    if (!src) return NULL;
    LpSvgMaskDef *dst = (LpSvgMaskDef *)calloc(1, sizeof(*dst));
    if (!dst) return NULL;
    *dst = *src;
    dst->shapes = NULL;
    dst->shape_count = 0;
    if (src->shapes && src->shape_count > 0) {
        dst->shapes = (LpSvgMaskShape *)calloc(src->shape_count, sizeof(LpSvgMaskShape));
        if (!dst->shapes) {
            free(dst);
            return NULL;
        }
        for (uint32_t i = 0; i < src->shape_count; i++) {
            dst->shapes[i] = src->shapes[i];
            dst->shapes[i].path.cmds = NULL;
            dst->shapes[i].path.count = 0;
            dst->shapes[i].path.cap = 0;
            if (src->shapes[i].path.cmds && src->shapes[i].path.count > 0) {
                size_t n = src->shapes[i].path.count;
                dst->shapes[i].path.cmds = (LpClipCmd *)malloc(n * sizeof(LpClipCmd));
                if (!dst->shapes[i].path.cmds) {
                    dst->shape_count = i;
                    lp_svg_mask_def_free(dst);
                    return NULL;
                }
                memcpy(dst->shapes[i].path.cmds, src->shapes[i].path.cmds, n * sizeof(LpClipCmd));
                dst->shapes[i].path.count = n;
                dst->shapes[i].path.cap = n;
            }
        }
        dst->shape_count = src->shape_count;
    }
    return dst;
}

void lp_mask_init(LpCssMask *m) {
    if (!m) return;
    memset(m, 0, sizeof(*m));
}

void lp_mask_free(LpCssMask *m) {
    if (!m) return;
    for (uint8_t i = 0; i < m->image_count && i < LP_MASK_MAX_LAYERS; i++) {
        if (m->images[i].gradient) {
            lp_gradient_value_free(m->images[i].gradient);
            m->images[i].gradient = NULL;
        }
        if (m->images[i].url) {
            free(m->images[i].url);
            m->images[i].url = NULL;
        }
        if (m->images[i].svg_mask) {
            lp_svg_mask_def_free(m->images[i].svg_mask);
            m->images[i].svg_mask = NULL;
        }
        m->images[i].kind = LP_MASK_IMG_NONE;
    }
    memset(m, 0, sizeof(*m));
}

bool lp_mask_is_active(const LpCssMask *m) {
    if (!m || m->image_count == 0) return false;
    uint8_t n = m->image_count < LP_MASK_MAX_LAYERS ? m->image_count : LP_MASK_MAX_LAYERS;
    for (uint8_t i = 0; i < n; i++) {
        if (m->images[i].kind != LP_MASK_IMG_NONE) return true;
    }
    return false;
}

bool lp_mask_copy(const LpCssMask *src, LpCssMask *dst) {
    if (!dst) return false;
    lp_mask_init(dst);
    if (!src) return true;
    *dst = *src;
    uint8_t n = src->image_count < LP_MASK_MAX_LAYERS ? src->image_count : LP_MASK_MAX_LAYERS;
    dst->image_count = n;
    for (uint8_t i = 0; i < n; i++) {
        dst->images[i].gradient = NULL;
        dst->images[i].url = NULL;
        dst->images[i].svg_mask = NULL;
    }
    for (uint8_t i = 0; i < n; i++) {
        if (src->images[i].kind == LP_MASK_IMG_GRADIENT && src->images[i].gradient) {
            dst->images[i].gradient = lp_gradient_value_clone(src->images[i].gradient);
            if (!dst->images[i].gradient) {
                lp_mask_free(dst);
                return false;
            }
        } else if (src->images[i].kind == LP_MASK_IMG_URL) {
            if (src->images[i].url) {
                size_t len = strlen(src->images[i].url);
                char *dup = (char *)malloc(len + 1);
                if (!dup) {
                    lp_mask_free(dst);
                    return false;
                }
                memcpy(dup, src->images[i].url, len + 1);
                dst->images[i].url = dup;
            }
            if (src->images[i].svg_mask) {
                dst->images[i].svg_mask = lp_svg_mask_def_clone(src->images[i].svg_mask);
                if (!dst->images[i].svg_mask) {
                    lp_mask_free(dst);
                    return false;
                }
            }
        }
    }
    dst->active = lp_mask_is_active(dst);
    return true;
}

static inline double lpm_clamp01(double v) {
    return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

static inline double lpm_resolve_len(LpMaskLength l, double basis) {
    return (double)l.px + ((double)l.pct / 100.0) * basis;
}

typedef struct {
    double x, y, w, h;
    double rx[4], ry[4]; /* TL, TR, BR, BL */
    bool   has_radius;
} LpMaskRect;

static void lpm_box_rect(const LpMaskMetrics *mt, LpMaskBox box, LpMaskRect *out) {
    memset(out, 0, sizeof(*out));
    double bl = mt->border_left > 0.0 ? mt->border_left : 0.0;
    double bt = mt->border_top > 0.0 ? mt->border_top : 0.0;
    double br = mt->border_right > 0.0 ? mt->border_right : 0.0;
    double bb = mt->border_bottom > 0.0 ? mt->border_bottom : 0.0;
    double pl = mt->padding_left > 0.0 ? mt->padding_left : 0.0;
    double pt = mt->padding_top > 0.0 ? mt->padding_top : 0.0;
    double pr = mt->padding_right > 0.0 ? mt->padding_right : 0.0;
    double pb = mt->padding_bottom > 0.0 ? mt->padding_bottom : 0.0;

    double il = 0.0, it = 0.0, ir = 0.0, ib = 0.0;
    if (box == LP_MASK_BOX_PADDING) {
        il = bl; it = bt; ir = br; ib = bb;
    } else if (box == LP_MASK_BOX_CONTENT) {
        il = bl + pl; it = bt + pt; ir = br + pr; ib = bb + pb;
    }
    out->x = il;
    out->y = it;
    out->w = mt->box_w - il - ir;
    out->h = mt->box_h - it - ib;
    if (out->w < 0.0) out->w = 0.0;
    if (out->h < 0.0) out->h = 0.0;

    /* Clamp outer border-radii per CSS Backgrounds L3 §5.5 */
    double r[4];
    for (int i = 0; i < 4; i++) r[i] = mt->radii[i] > 0.0 ? mt->radii[i] : 0.0;
    double f = 1.0;
    if (r[0] + r[1] > mt->box_w && r[0] + r[1] > 0.0) f = fmin(f, mt->box_w / (r[0] + r[1]));
    if (r[2] + r[3] > mt->box_w && r[2] + r[3] > 0.0) f = fmin(f, mt->box_w / (r[2] + r[3]));
    if (r[0] + r[3] > mt->box_h && r[0] + r[3] > 0.0) f = fmin(f, mt->box_h / (r[0] + r[3]));
    if (r[1] + r[2] > mt->box_h && r[1] + r[2] > 0.0) f = fmin(f, mt->box_h / (r[1] + r[2]));
    for (int i = 0; i < 4; i++) r[i] *= f;

    double ix[4] = { il, ir, ir, il };
    double iy[4] = { it, it, ib, ib };
    for (int i = 0; i < 4; i++) {
        out->rx[i] = r[i] > ix[i] ? (r[i] - ix[i]) : 0.0;
        out->ry[i] = r[i] > iy[i] ? (r[i] - iy[i]) : 0.0;
        if (out->rx[i] > out->w * 0.5) out->rx[i] = out->w * 0.5;
        if (out->ry[i] > out->h * 0.5) out->ry[i] = out->h * 0.5;
        if (out->rx[i] > 1e-6 && out->ry[i] > 1e-6) out->has_radius = true;
    }
}

/* Signed-distance anti-aliased coverage for a CSS rounded-rect clip at (cx, cy). */
static double lpm_clip_coverage(const LpMaskRect *r, double css_x, double css_y, double scale) {
    if (r->w <= 0.0 || r->h <= 0.0) return 0.0;
    double half_px = 0.5 / scale;
    double ox0 = fmax(css_x - half_px, r->x);
    double ox1 = fmin(css_x + half_px, r->x + r->w);
    if (ox1 <= ox0) return 0.0;
    double oy0 = fmax(css_y - half_px, r->y);
    double oy1 = fmin(css_y + half_px, r->y + r->h);
    if (oy1 <= oy0) return 0.0;
    double rect_cov = ((ox1 - ox0) * scale) * ((oy1 - oy0) * scale);
    if (!r->has_radius) return lpm_clamp01(rect_cov);

    /* Corner quadrant check */
    double x0 = r->x, y0 = r->y, x1 = r->x + r->w, y1 = r->y + r->h;
    int corner = -1;
    double dx = 0.0, dy = 0.0;
    if (css_x < x0 + r->rx[0] && css_y < y0 + r->ry[0]) {
        corner = 0; dx = (x0 + r->rx[0]) - css_x; dy = (y0 + r->ry[0]) - css_y;
    } else if (css_x > x1 - r->rx[1] && css_y < y0 + r->ry[1]) {
        corner = 1; dx = css_x - (x1 - r->rx[1]); dy = (y0 + r->ry[1]) - css_y;
    } else if (css_x > x1 - r->rx[2] && css_y > y1 - r->ry[2]) {
        corner = 2; dx = css_x - (x1 - r->rx[2]); dy = css_y - (y1 - r->ry[2]);
    } else if (css_x < x0 + r->rx[3] && css_y > y1 - r->ry[3]) {
        corner = 3; dx = (x0 + r->rx[3]) - css_x; dy = css_y - (y1 - r->ry[3]);
    }
    if (corner < 0) return lpm_clamp01(rect_cov);
    double rx = r->rx[corner], ry = r->ry[corner];
    if (rx <= 1e-6 || ry <= 1e-6) return lpm_clamp01(rect_cov);
    double sd = 0.0;
    if (fabs(rx - ry) < 1e-5) {
        sd = hypot(dx, dy) - rx;
    } else {
        double k0 = hypot(dx / rx, dy / ry);
        double k1 = hypot(dx / (rx * rx), dy / (ry * ry));
        sd = k1 > 1e-9 ? (k0 * (k0 - 1.0) / k1) : -fmin(rx, ry);
    }
    double corner_cov = lpm_clamp01(0.5 - sd * scale);
    return fmin(lpm_clamp01(rect_cov), corner_cov);
}

static bool lpm_repeat_axis(double local, double area, double tile, double pos,
                            LpMaskRepeat rep, double space_step, bool use_space,
                            double *out_u) {
    if (tile <= 1e-9) return false;
    if (rep == LP_MASK_REPEAT_NO_REPEAT) {
        double u = local - pos;
        if (u < 0.0 || u >= tile) return false;
        *out_u = u;
        return true;
    }
    if (rep == LP_MASK_REPEAT_SPACE) {
        if (!use_space) {
            double u = local - pos;
            if (u < 0.0 || u >= tile) return false;
            *out_u = u;
            return true;
        }
        double k = floor(local / space_step);
        double rem = local - k * space_step;
        if (rem < 0.0 || rem >= tile) return false;
        (void)area;
        *out_u = rem;
        return true;
    }
    /* LP_MASK_REPEAT_REPEAT or LP_MASK_REPEAT_ROUND (tile already rounded) */
    double u = fmod(local - pos, tile);
    if (u < 0.0) u += tile;
    *out_u = u;
    return true;
}

static void lpm_sample_external(const LpMaskExternalImage *img, double u, double v,
                                double tile_w, double tile_h, bool nearest, double out_premul_rgba[4]) {
    if (!img || !img->pixels || img->width == 0 || img->height == 0) {
        out_premul_rgba[0] = out_premul_rgba[1] = out_premul_rgba[2] = out_premul_rgba[3] = 0.0;
        return;
    }
    bool is_bgra = (img->format == LP_FILTER_FMT_BGRA8_PREMUL);
    int ri = is_bgra ? 2 : 0;
    int gi = 1;
    int bi = is_bgra ? 0 : 2;
    int ai = 3;
    int32_t max_x = (int32_t)img->width - 1;
    int32_t max_y = (int32_t)img->height - 1;
    const double inv255 = 1.0 / 255.0;

    if (nearest) {
        int32_t sx = (int32_t)floor((u / tile_w) * (double)img->width);
        int32_t sy = (int32_t)floor((v / tile_h) * (double)img->height);
        if (sx < 0) sx = 0; else if (sx > max_x) sx = max_x;
        if (sy < 0) sy = 0; else if (sy > max_y) sy = max_y;
        const uint8_t *p = img->pixels + (size_t)sy * img->stride + (size_t)sx * 4;
        out_premul_rgba[0] = p[ri] * inv255;
        out_premul_rgba[1] = p[gi] * inv255;
        out_premul_rgba[2] = p[bi] * inv255;
        out_premul_rgba[3] = p[ai] * inv255;
        return;
    }

    double fx = (u / tile_w) * (double)img->width - 0.5;
    double fy = (v / tile_h) * (double)img->height - 0.5;
    int32_t x0 = (int32_t)floor(fx);
    int32_t y0 = (int32_t)floor(fy);
    double tx = fx - (double)x0;
    double ty = fy - (double)y0;
    int32_t x1 = x0 + 1;
    int32_t y1 = y0 + 1;
    if (x0 < 0) x0 = 0; else if (x0 > max_x) x0 = max_x;
    if (x1 < 0) x1 = 0; else if (x1 > max_x) x1 = max_x;
    if (y0 < 0) y0 = 0; else if (y0 > max_y) y0 = max_y;
    if (y1 < 0) y1 = 0; else if (y1 > max_y) y1 = max_y;

    const uint8_t *p00 = img->pixels + (size_t)y0 * img->stride + (size_t)x0 * 4;
    const uint8_t *p10 = img->pixels + (size_t)y0 * img->stride + (size_t)x1 * 4;
    const uint8_t *p01 = img->pixels + (size_t)y1 * img->stride + (size_t)x0 * 4;
    const uint8_t *p11 = img->pixels + (size_t)y1 * img->stride + (size_t)x1 * 4;

    double w00 = (1.0 - tx) * (1.0 - ty);
    double w10 = tx * (1.0 - ty);
    double w01 = (1.0 - tx) * ty;
    double w11 = tx * ty;

    out_premul_rgba[0] = (p00[ri] * w00 + p10[ri] * w10 + p01[ri] * w01 + p11[ri] * w11) * inv255;
    out_premul_rgba[1] = (p00[gi] * w00 + p10[gi] * w10 + p01[gi] * w01 + p11[gi] * w11) * inv255;
    out_premul_rgba[2] = (p00[bi] * w00 + p10[bi] * w10 + p01[bi] * w01 + p11[bi] * w11) * inv255;
    out_premul_rgba[3] = (p00[ai] * w00 + p10[ai] * w10 + p01[ai] * w01 + p11[ai] * w11) * inv255;
}

typedef struct {
    double x0, y0, x1, y1;
} LpmEdge;

typedef struct {
    LpmEdge *edges;
    size_t   count;
    size_t   cap;
} LpmEdgeList;

static bool lpm_edges_push(LpmEdgeList *el, double x0, double y0, double x1, double y1) {
    if (el->count >= 32768u) return true; /* bounded */
    if (el->count >= el->cap) {
        size_t ncap = el->cap ? el->cap * 2u : 64u;
        LpmEdge *ne = (LpmEdge *)realloc(el->edges, ncap * sizeof(LpmEdge));
        if (!ne) return false;
        el->edges = ne;
        el->cap = ncap;
    }
    el->edges[el->count].x0 = x0;
    el->edges[el->count].y0 = y0;
    el->edges[el->count].x1 = x1;
    el->edges[el->count].y1 = y1;
    el->count++;
    return true;
}

static bool lpm_flatten_path(const LpClipCmdList *path, double sx, double sy,
                             bool close_subpaths, LpmEdgeList *out,
                             double *minx, double *miny, double *maxx, double *maxy) {
    double cx = 0.0, cy = 0.0, mx = 0.0, my = 0.0;
    bool has_cur = false;
    *minx = 1e30; *miny = 1e30; *maxx = -1e30; *maxy = -1e30;
    for (size_t i = 0; i < path->count; i++) {
        const LpClipCmd *cmd = &path->cmds[i];
        if (cmd->kind == LP_CLIP_CMD_MOVE_TO) {
            if (close_subpaths && has_cur && (fabs(cx - mx) > 1e-6 || fabs(cy - my) > 1e-6)) {
                if (!lpm_edges_push(out, cx, cy, mx, my)) return false;
            }
            cx = mx = cmd->x * sx;
            cy = my = cmd->y * sy;
            has_cur = true;
            if (cx < *minx) *minx = cx;
            if (cx > *maxx) *maxx = cx;
            if (cy < *miny) *miny = cy;
            if (cy > *maxy) *maxy = cy;
        } else if (cmd->kind == LP_CLIP_CMD_LINE_TO) {
            double nx = cmd->x * sx, ny = cmd->y * sy;
            if (!lpm_edges_push(out, cx, cy, nx, ny)) return false;
            cx = nx; cy = ny;
            if (cx < *minx) *minx = cx;
            if (cx > *maxx) *maxx = cx;
            if (cy < *miny) *miny = cy;
            if (cy > *maxy) *maxy = cy;
        } else if (cmd->kind == LP_CLIP_CMD_CUBIC_TO) {
            double p0x = cx, p0y = cy;
            double p1x = cmd->x1 * sx, p1y = cmd->y1 * sy;
            double p2x = cmd->x2 * sx, p2y = cmd->y2 * sy;
            double p3x = cmd->x * sx,  p3y = cmd->y * sy;
            const int segs = 16;
            double px = p0x, py = p0y;
            for (int k = 1; k <= segs; k++) {
                double t = (double)k / (double)segs;
                double mt = 1.0 - t;
                double qx = mt*mt*mt*p0x + 3.0*mt*mt*t*p1x + 3.0*mt*t*t*p2x + t*t*t*p3x;
                double qy = mt*mt*mt*p0y + 3.0*mt*mt*t*p1y + 3.0*mt*t*t*p2y + t*t*t*p3y;
                if (!lpm_edges_push(out, px, py, qx, qy)) return false;
                if (qx < *minx) *minx = qx;
                if (qx > *maxx) *maxx = qx;
                if (qy < *miny) *miny = qy;
                if (qy > *maxy) *maxy = qy;
                px = qx; py = qy;
            }
            cx = p3x; cy = p3y;
        } else if (cmd->kind == LP_CLIP_CMD_CLOSE) {
            if (has_cur && (fabs(cx - mx) > 1e-6 || fabs(cy - my) > 1e-6)) {
                if (!lpm_edges_push(out, cx, cy, mx, my)) return false;
            }
            cx = mx; cy = my;
        }
    }
    if (close_subpaths && has_cur && (fabs(cx - mx) > 1e-6 || fabs(cy - my) > 1e-6)) {
        if (!lpm_edges_push(out, cx, cy, mx, my)) return false;
    }
    return true;
}

static void lpm_eval_svg_gradient(const LpSvgMaskGradient *g,
                                  double css_x, double css_y,
                                  double bx, double by, double bw, double bh,
                                  double out_rgba[4]) {
    out_rgba[0] = out_rgba[1] = out_rgba[2] = out_rgba[3] = 0.0;
    if (!g || g->stop_count == 0) return;

    double gx = css_x, gy = css_y;
    if (g->units_bbox) {
        gx = bw > 1e-9 ? (css_x - bx) / bw : 0.0;
        gy = bh > 1e-9 ? (css_y - by) / bh : 0.0;
    }

    double t = 0.0;
    if (!g->is_radial) {
        double dx = (double)g->x2 - (double)g->x1;
        double dy = (double)g->y2 - (double)g->y1;
        double len2 = dx * dx + dy * dy;
        if (len2 > 1e-12) {
            t = ((gx - (double)g->x1) * dx + (gy - (double)g->y1) * dy) / len2;
        }
    } else {
        double r = (double)g->r;
        if (r <= 1e-9) {
            t = 1.0;
        } else {
            double cx = (double)g->cx, cy = (double)g->cy;
            double fx = (double)g->fx, fy = (double)g->fy;
            double dfx = fx - cx, dfy = fy - cy;
            if (dfx * dfx + dfy * dfy < 1e-12) {
                t = hypot(gx - cx, gy - cy) / r;
            } else {
                double dx = gx - fx, dy = gy - fy;
                double A = dx * dx + dy * dy;
                double B = 2.0 * (dx * dfx + dy * dfy);
                double C = dfx * dfx + dfy * dfy - r * r;
                double disc = B * B - 4.0 * A * C;
                if (disc < 0.0 || A < 1e-12) {
                    t = 1.0;
                } else {
                    double sd = sqrt(disc);
                    double s1 = (-B + sd) / (2.0 * A);
                    double s2 = (-B - sd) / (2.0 * A);
                    double s = s1 > s2 ? s1 : s2;
                    t = s > 1e-9 ? (1.0 / s) : 1.0;
                }
            }
        }
    }

    if (g->spread == 2) { /* repeat */
        t = t - floor(t);
    } else if (g->spread == 1) { /* reflect */
        double m = fmod(fabs(t), 2.0);
        t = m <= 1.0 ? m : (2.0 - m);
    } else {
        t = lpm_clamp01(t);
    }

    uint8_t sc = g->stop_count > LP_SVG_MASK_MAX_GRAD_STOPS ? LP_SVG_MASK_MAX_GRAD_STOPS : g->stop_count;
    const LpSvgMaskGradStop *s0 = &g->stops[0];
    const LpSvgMaskGradStop *s1 = &g->stops[sc - 1];
    if (t <= (double)s0->offset || sc == 1) {
        s1 = s0;
    } else if (t >= (double)s1->offset) {
        s0 = s1;
    } else {
        for (uint8_t i = 0; i + 1 < sc; i++) {
            if (t >= (double)g->stops[i].offset && t <= (double)g->stops[i + 1].offset) {
                s0 = &g->stops[i];
                s1 = &g->stops[i + 1];
                break;
            }
        }
    }
    double frac = 0.0;
    double span = (double)s1->offset - (double)s0->offset;
    if (span > 1e-9) frac = lpm_clamp01((t - (double)s0->offset) / span);

    const double inv255 = 1.0 / 255.0;
    double a0 = ((s0->color >> 24) & 0xFFu) * inv255;
    double r0 = ((s0->color >> 16) & 0xFFu) * inv255;
    double g0 = ((s0->color >> 8) & 0xFFu) * inv255;
    double b0 = (s0->color & 0xFFu) * inv255;
    double a1 = ((s1->color >> 24) & 0xFFu) * inv255;
    double r1 = ((s1->color >> 16) & 0xFFu) * inv255;
    double g1 = ((s1->color >> 8) & 0xFFu) * inv255;
    double b1 = (s1->color & 0xFFu) * inv255;

    out_rgba[0] = r0 + (r1 - r0) * frac;
    out_rgba[1] = g0 + (g1 - g0) * frac;
    out_rgba[2] = b0 + (b1 - b0) * frac;
    out_rgba[3] = a0 + (a1 - a0) * frac;
}

typedef struct {
    double x;
    int    dir;
} LpmCrossing;

static double lpm_pt_seg_dist(double px, double py, double x0, double y0, double x1, double y1) {
    double dx = x1 - x0, dy = y1 - y0;
    double len2 = dx * dx + dy * dy;
    if (len2 <= 1e-12) return hypot(px - x0, py - y0);
    double t = ((px - x0) * dx + (py - y0) * dy) / len2;
    if (t < 0.0) t = 0.0;
    else if (t > 1.0) t = 1.0;
    return hypot(px - (x0 + t * dx), py - (y0 + t * dy));
}

/* Rasterize an SVG <mask> into a premultiplied sRGB float RGBA buffer (width x height x 4). */
static float *lpm_rasterize_svg_mask(const LpSvgMaskDef *def,
                                     const LpMaskMetrics *mt,
                                     uint32_t width,
                                     uint32_t height) {
    if (!def || !def->resolved || !def->shapes || def->shape_count == 0) {
        return NULL;
    }
    size_t npix = (size_t)width * (size_t)height;
    float *rgba = (float *)calloc(npix * 4u, sizeof(float));
    if (!rgba) return NULL;

    double rx0, ry0, rx1, ry1;
    if (def->mask_units_bbox) {
        rx0 = (double)def->region_x * mt->box_w;
        ry0 = (double)def->region_y * mt->box_h;
        rx1 = ((double)def->region_x + (double)def->region_w) * mt->box_w;
        ry1 = ((double)def->region_y + (double)def->region_h) * mt->box_h;
    } else {
        rx0 = (double)def->region_x;
        ry0 = (double)def->region_y;
        rx1 = (double)def->region_x + (double)def->region_w;
        ry1 = (double)def->region_y + (double)def->region_h;
    }
    if (rx1 <= rx0 || ry1 <= ry0) return rgba;

    double sx = def->content_units_bbox ? mt->box_w : 1.0;
    double sy = def->content_units_bbox ? mt->box_h : 1.0;
    double stroke_scale = def->content_units_bbox ? sqrt(0.5 * (mt->box_w * mt->box_w + mt->box_h * mt->box_h)) : 1.0;
    double scale = mt->scale;
    double inv_scale = 1.0 / scale;
    const double inv255 = 1.0 / 255.0;

    int reg_px0 = (int)floor((rx0 + mt->box_x) * scale);
    int reg_py0 = (int)floor((ry0 + mt->box_y) * scale);
    int reg_px1 = (int)ceil((rx1 + mt->box_x) * scale);
    int reg_py1 = (int)ceil((ry1 + mt->box_y) * scale);
    if (reg_px0 < 0) reg_px0 = 0;
    if (reg_py0 < 0) reg_py0 = 0;
    if (reg_px1 > (int)width) reg_px1 = (int)width;
    if (reg_py1 > (int)height) reg_py1 = (int)height;
    if (reg_px0 >= reg_px1 || reg_py0 >= reg_py1) return rgba;

    LpmCrossing *cross = NULL;
    size_t cross_cap = 0;
    uint8_t *row_cov = (uint8_t *)malloc((size_t)width);
    if (!row_cov) { free(rgba); return NULL; }

    for (uint32_t si = 0; si < def->shape_count; si++) {
        const LpSvgMaskShape *sh = &def->shapes[si];
        if (!sh->has_fill && !sh->has_stroke) continue;
        if (sh->path.count == 0) continue;

        double shape_op = lpm_clamp01((double)sh->opacity);
        if (shape_op <= 1e-6) continue;

        LpmEdgeList fill_edges = {0};
        LpmEdgeList stroke_edges = {0};
        double sminx = 0.0, sminy = 0.0, smaxx = 0.0, smaxy = 0.0;
        if (sh->has_fill) {
            if (!lpm_flatten_path(&sh->path, sx, sy, true, &fill_edges, &sminx, &sminy, &smaxx, &smaxy)) {
                free(fill_edges.edges);
                continue;
            }
        }
        double half_sw = 0.0;
        if (sh->has_stroke && sh->stroke_width > 0.0f) {
            half_sw = 0.5 * (double)sh->stroke_width * stroke_scale;
            double kminx = 0.0, kminy = 0.0, kmaxx = 0.0, kmaxy = 0.0;
            if (lpm_flatten_path(&sh->path, sx, sy, false, &stroke_edges, &kminx, &kminy, &kmaxx, &kmaxy)) {
                if (!sh->has_fill) {
                    sminx = kminx; sminy = kminy; smaxx = kmaxx; smaxy = kmaxy;
                } else {
                    if (kminx < sminx) sminx = kminx;
                    if (kminy < sminy) sminy = kminy;
                    if (kmaxx > smaxx) smaxx = kmaxx;
                    if (kmaxy > smaxy) smaxy = kmaxy;
                }
            }
        }
        if (fill_edges.count == 0 && stroke_edges.count == 0) {
            free(fill_edges.edges);
            free(stroke_edges.edges);
            continue;
        }

        double pad = half_sw + 1.5 * inv_scale;
        int px0 = (int)floor((sminx - pad + mt->box_x) * scale);
        int py0 = (int)floor((sminy - pad + mt->box_y) * scale);
        int px1 = (int)ceil((smaxx + pad + mt->box_x) * scale);
        int py1 = (int)ceil((smaxy + pad + mt->box_y) * scale);
        if (px0 < reg_px0) px0 = reg_px0;
        if (py0 < reg_py0) py0 = reg_py0;
        if (px1 > reg_px1) px1 = reg_px1;
        if (py1 > reg_py1) py1 = reg_py1;

        double bx = sminx, by = sminy, bw = smaxx - sminx, bh = smaxy - sminy;
        if (sh->bbox_w > 0.0f && sh->bbox_h > 0.0f) {
            bx = (double)sh->bbox_x * sx;
            by = (double)sh->bbox_y * sy;
            bw = (double)sh->bbox_w * sx;
            bh = (double)sh->bbox_h * sy;
        }

        double fill_r = ((sh->fill_color >> 16) & 0xFFu) * inv255;
        double fill_g = ((sh->fill_color >> 8) & 0xFFu) * inv255;
        double fill_b = (sh->fill_color & 0xFFu) * inv255;
        double fill_a = ((sh->fill_color >> 24) & 0xFFu) * inv255 * lpm_clamp01((double)sh->fill_opacity);

        double st_r = ((sh->stroke_color >> 16) & 0xFFu) * inv255;
        double st_g = ((sh->stroke_color >> 8) & 0xFFu) * inv255;
        double st_b = (sh->stroke_color & 0xFFu) * inv255;
        double st_a = ((sh->stroke_color >> 24) & 0xFFu) * inv255 * lpm_clamp01((double)sh->stroke_opacity);

        if (fill_edges.count > cross_cap) {
            LpmCrossing *nc = (LpmCrossing *)realloc(cross, fill_edges.count * sizeof(LpmCrossing));
            if (nc) { cross = nc; cross_cap = fill_edges.count; }
        }

        for (int py = py0; py < py1; py++) {
            double css_y = ((double)py + 0.5) * inv_scale - mt->box_y;
            /* Clip to exact mask region in Y */
            if (css_y < ry0 - 0.5 * inv_scale || css_y > ry1 + 0.5 * inv_scale) continue;

            int span = px1 - px0;
            if (span <= 0) continue;
            memset(row_cov, 0, (size_t)span);

            if (sh->has_fill && fill_edges.count > 0 && cross && cross_cap >= fill_edges.count) {
                for (int sub_y = 0; sub_y < 4; sub_y++) {
                    double y_sub = ((double)py + ((double)sub_y + 0.5) * 0.25) * inv_scale - mt->box_y;
                    if (y_sub < ry0 || y_sub > ry1) continue;
                    size_t nc = 0;
                    for (size_t ei = 0; ei < fill_edges.count; ei++) {
                        const LpmEdge *e = &fill_edges.edges[ei];
                        if ((e->y0 <= y_sub && e->y1 > y_sub) || (e->y1 <= y_sub && e->y0 > y_sub)) {
                            double t = (y_sub - e->y0) / (e->y1 - e->y0);
                            cross[nc].x = e->x0 + t * (e->x1 - e->x0);
                            cross[nc].dir = (e->y1 > e->y0) ? 1 : -1;
                            nc++;
                        }
                    }
                    if (nc == 0) continue;
                    /* Insertion sort crossings by x */
                    for (size_t a = 1; a < nc; a++) {
                        LpmCrossing key = cross[a];
                        size_t b = a;
                        while (b > 0 && cross[b - 1].x > key.x) {
                            cross[b] = cross[b - 1];
                            b--;
                        }
                        cross[b] = key;
                    }
                    size_t ci = 0;
                    int winding = 0;
                    for (int px = px0; px < px1; px++) {
                        uint8_t hits = 0;
                        for (int sub_x = 0; sub_x < 4; sub_x++) {
                            double x_sub = ((double)px + ((double)sub_x + 0.5) * 0.25) * inv_scale - mt->box_x;
                            while (ci < nc && cross[ci].x <= x_sub) {
                                winding += cross[ci].dir;
                                ci++;
                            }
                            if (x_sub >= rx0 && x_sub <= rx1) {
                                bool inside = sh->even_odd ? ((winding & 1) != 0) : (winding != 0);
                                if (inside) hits++;
                            }
                        }
                        row_cov[px - px0] = (uint8_t)(row_cov[px - px0] + hits);
                    }
                }
            }

            for (int px = px0; px < px1; px++) {
                double fcov = (double)row_cov[px - px0] * (1.0 / 16.0);
                double scov = 0.0;
                double css_x = ((double)px + 0.5) * inv_scale - mt->box_x;
                if (sh->has_stroke && half_sw > 0.0 && stroke_edges.count > 0 &&
                    css_x >= rx0 && css_x <= rx1 && css_y >= ry0 && css_y <= ry1) {
                    double min_d = 1e30;
                    for (size_t ei = 0; ei < stroke_edges.count; ei++) {
                        const LpmEdge *e = &stroke_edges.edges[ei];
                        double d = lpm_pt_seg_dist(css_x, css_y, e->x0, e->y0, e->x1, e->y1);
                        if (d < min_d) min_d = d;
                    }
                    scov = lpm_clamp01(0.5 + (half_sw - min_d) * scale);
                }
                if (fcov <= 0.0 && scov <= 0.0) continue;

                double sr = 0.0, sg = 0.0, sb = 0.0, sa = 0.0;
                if (fcov > 0.0) {
                    double fr = fill_r, fg = fill_g, fb = fill_b, fa = fill_a;
                    if (sh->has_fill_grad) {
                        double gr[4];
                        lpm_eval_svg_gradient(&sh->fill_grad, css_x, css_y, bx, by, bw, bh, gr);
                        fr = gr[0]; fg = gr[1]; fb = gr[2];
                        fa = gr[3] * lpm_clamp01((double)sh->fill_opacity);
                    }
                    double a_eff = fa * fcov;
                    sr = fr * a_eff; sg = fg * a_eff; sb = fb * a_eff; sa = a_eff;
                }
                if (scov > 0.0) {
                    double a_eff = st_a * scov;
                    double inv_s = 1.0 - a_eff;
                    sr = st_r * a_eff + sr * inv_s;
                    sg = st_g * a_eff + sg * inv_s;
                    sb = st_b * a_eff + sb * inv_s;
                    sa = a_eff + sa * inv_s;
                }
                sr *= shape_op; sg *= shape_op; sb *= shape_op; sa *= shape_op;
                if (sa <= 1e-7) continue;

                float *dst = rgba + ((size_t)py * (size_t)width + (size_t)px) * 4u;
                double inv_sa = 1.0 - sa;
                dst[0] = (float)lpm_clamp01(sr + (double)dst[0] * inv_sa);
                dst[1] = (float)lpm_clamp01(sg + (double)dst[1] * inv_sa);
                dst[2] = (float)lpm_clamp01(sb + (double)dst[2] * inv_sa);
                dst[3] = (float)lpm_clamp01(sa + (double)dst[3] * inv_sa);
            }
        }

        free(fill_edges.edges);
        free(stroke_edges.edges);
    }

    free(cross);
    free(row_cov);
    return rgba;
}

typedef struct {
    LpMaskImageKind            kind;
    LpMaskMode                 mode;
    LpMaskRepeatPair           rep;
    LpMaskBox                  clip_box;
    LpMaskComposite            comp;
    LpMaskRect                 origin;
    LpMaskRect                 clip;
    double                     tile_w, tile_h;
    double                     pos_x, pos_y;
    double                     space_step_x, space_step_y;
    bool                       use_space_x, use_space_y;
    bool                       valid;
    bool                       is_svg_mask;
    bool                       svg_use_alpha;
    float                     *svg_rgba;
    LpPreparedGradient        *prepared;
    const LpMaskExternalImage *ext;
} LpMaskPreparedLayer;

bool lp_mask_apply_buffer(const LpCssMask *mask,
                          const LpMaskMetrics *metrics,
                          const LpMaskExternalImage *url_images,
                          size_t url_image_count,
                          uint8_t *pixels,
                          uint32_t width,
                          uint32_t height,
                          uint32_t stride,
                          LpFilterPixelFormat format) {
    if (!mask || !mask->active || mask->image_count == 0) return true;
    if (!metrics || !pixels || width == 0 || height == 0) return false;
    if (width > 8192u || height > 8192u) return false;
    if ((uint64_t)width * (uint64_t)height > 16777216ull) return false;
    if (stride < width * 4u) return false;
    if (!isfinite(metrics->scale) || metrics->scale <= 0.0 || metrics->scale > 8.0) return false;
    if (!isfinite(metrics->box_w) || !isfinite(metrics->box_h)) return false;

    uint8_t n = mask->image_count < LP_MASK_MAX_LAYERS ? mask->image_count : LP_MASK_MAX_LAYERS;
    LpMaskPreparedLayer layers[LP_MASK_MAX_LAYERS];
    memset(layers, 0, sizeof(layers));

    for (uint8_t i = 0; i < n; i++) {
        LpMaskPreparedLayer *L = &layers[i];
        L->kind = mask->images[i].kind;
        L->mode = mask->mode_count > 0 ? mask->modes[i % mask->mode_count] : LP_MASK_MODE_MATCH_SOURCE;
        if (mask->repeat_count > 0) {
            L->rep = mask->repeats[i % mask->repeat_count];
        } else {
            L->rep.x = LP_MASK_REPEAT_REPEAT;
            L->rep.y = LP_MASK_REPEAT_REPEAT;
        }
        LpMaskBox orig_box = mask->origin_count > 0 ? mask->origins[i % mask->origin_count] : LP_MASK_BOX_BORDER;
        L->clip_box = mask->clip_count > 0 ? mask->clips[i % mask->clip_count] : LP_MASK_BOX_BORDER;
        L->comp = mask->composite_count > 0 ? mask->composites[i % mask->composite_count] : LP_MASK_COMP_ADD;

        lpm_box_rect(metrics, orig_box, &L->origin);
        if (L->clip_box != LP_MASK_BOX_NO_CLIP) {
            lpm_box_rect(metrics, L->clip_box, &L->clip);
        }

        if (L->kind == LP_MASK_IMG_NONE) {
            L->valid = false;
            continue;
        }

        /* M9b: In-document SVG <mask id="..."> reference (url(#id)) */
        if (L->kind == LP_MASK_IMG_URL && mask->images[i].url && mask->images[i].url[0] == '#') {
            L->is_svg_mask = true;
            const LpSvgMaskDef *sdef = mask->images[i].svg_mask;
            if (!sdef || !sdef->resolved || sdef->shape_count == 0) {
                /* Unresolved #missing or empty <mask> => transparent (masked out) */
                L->valid = false;
                continue;
            }
            if (L->mode == LP_MASK_MODE_MATCH_SOURCE) {
                L->svg_use_alpha = sdef->mask_type_alpha;
            } else {
                L->svg_use_alpha = (L->mode == LP_MASK_MODE_ALPHA);
            }
            L->svg_rgba = lpm_rasterize_svg_mask(sdef, metrics, width, height);
            L->valid = (L->svg_rgba != NULL);
            continue;
        }

        bool has_intrinsic = false;
        double nat_w = 0.0, nat_h = 0.0;
        if (L->kind == LP_MASK_IMG_URL) {
            for (size_t k = 0; k < url_image_count; k++) {
                if (url_images[k].layer_index == i && url_images[k].pixels &&
                    url_images[k].width > 0 && url_images[k].height > 0) {
                    L->ext = &url_images[k];
                    has_intrinsic = true;
                    double dppx = (mask->images[i].resolution > 1e-6f && isfinite(mask->images[i].resolution))
                                  ? (double)mask->images[i].resolution : 1.0;
                    nat_w = (double)url_images[k].width / dppx;
                    nat_h = (double)url_images[k].height / dppx;
                    break;
                }
            }
            if (!L->ext) {
                L->valid = false;
                continue;
            }
        }

        double area_w = L->origin.w;
        double area_h = L->origin.h;
        LpMaskSize sz;
        if (mask->size_count > 0) {
            sz = mask->sizes[i % mask->size_count];
        } else {
            sz.kind = LP_MASK_SIZE_AUTO;
            sz.width.is_auto = true; sz.width.px = 0; sz.width.pct = 0;
            sz.height.is_auto = true; sz.height.px = 0; sz.height.pct = 0;
        }

        double tw = area_w, th = area_h;
        if (has_intrinsic) {
            if (sz.kind == LP_MASK_SIZE_AUTO) {
                tw = nat_w; th = nat_h;
            } else if (sz.kind == LP_MASK_SIZE_COVER) {
                double s = fmax(area_w / nat_w, area_h / nat_h);
                tw = nat_w * s; th = nat_h * s;
            } else if (sz.kind == LP_MASK_SIZE_CONTAIN) {
                double s = fmin(area_w / nat_w, area_h / nat_h);
                tw = nat_w * s; th = nat_h * s;
            } else {
                if (sz.width.is_auto && sz.height.is_auto) {
                    tw = nat_w; th = nat_h;
                } else if (!sz.width.is_auto && sz.height.is_auto) {
                    tw = lpm_resolve_len(sz.width, area_w);
                    th = tw * (nat_h / nat_w);
                } else if (sz.width.is_auto && !sz.height.is_auto) {
                    th = lpm_resolve_len(sz.height, area_h);
                    tw = th * (nat_w / nat_h);
                } else {
                    tw = lpm_resolve_len(sz.width, area_w);
                    th = lpm_resolve_len(sz.height, area_h);
                }
            }
        } else {
            /* CSS Gradient: no intrinsic dimensions or aspect ratio */
            if (sz.kind == LP_MASK_SIZE_EXPLICIT) {
                tw = sz.width.is_auto ? area_w : lpm_resolve_len(sz.width, area_w);
                th = sz.height.is_auto ? area_h : lpm_resolve_len(sz.height, area_h);
            } else {
                tw = area_w;
                th = area_h;
            }
        }

        if (!isfinite(tw) || !isfinite(th) || tw <= 1e-6 || th <= 1e-6) {
            L->valid = false;
            continue;
        }

        /* Apply mask-repeat: round scaling per CSS Backgrounds L3 §3.4 */
        if (L->rep.x == LP_MASK_REPEAT_ROUND && area_w > 1e-6) {
            double nx = floor(area_w / tw + 0.5);
            if (nx < 1.0) nx = 1.0;
            double new_w = area_w / nx;
            if (L->rep.y != LP_MASK_REPEAT_ROUND && has_intrinsic &&
                sz.kind == LP_MASK_SIZE_EXPLICIT && sz.height.is_auto) {
                th *= new_w / tw;
            }
            tw = new_w;
        }
        if (L->rep.y == LP_MASK_REPEAT_ROUND && area_h > 1e-6) {
            double ny = floor(area_h / th + 0.5);
            if (ny < 1.0) ny = 1.0;
            double new_h = area_h / ny;
            if (L->rep.x != LP_MASK_REPEAT_ROUND && has_intrinsic &&
                sz.kind == LP_MASK_SIZE_EXPLICIT && sz.width.is_auto) {
                tw *= new_h / th;
            }
            th = new_h;
        }

        L->tile_w = tw;
        L->tile_h = th;

        /* Resolve mask-position against (area - tile) */
        LpMaskPosition pos;
        if (mask->position_count > 0) {
            pos = mask->positions[i % mask->position_count];
        } else {
            memset(&pos, 0, sizeof(pos));
        }
        double rem_x = area_w - tw;
        double rem_y = area_h - th;
        double px_val = lpm_resolve_len(pos.x, rem_x);
        double py_val = lpm_resolve_len(pos.y, rem_y);
        L->pos_x = pos.from_right ? (rem_x - px_val) : px_val;
        L->pos_y = pos.from_bottom ? (rem_y - py_val) : py_val;

        /* Precompute mask-repeat: space step */
        if (L->rep.x == LP_MASK_REPEAT_SPACE) {
            double nx = floor(area_w / tw);
            if (nx >= 2.0) {
                double gap = (area_w - nx * tw) / (nx - 1.0);
                L->space_step_x = tw + gap;
                L->use_space_x = true;
            }
        }
        if (L->rep.y == LP_MASK_REPEAT_SPACE) {
            double ny = floor(area_h / th);
            if (ny >= 2.0) {
                double gap = (area_h - ny * th) / (ny - 1.0);
                L->space_step_y = th + gap;
                L->use_space_y = true;
            }
        }

        if (L->kind == LP_MASK_IMG_GRADIENT) {
            if (!mask->images[i].gradient ||
                lp_gradient_prepare(mask->images[i].gradient, tw, th, &L->prepared) != LP_VALUE_OK) {
                L->valid = false;
                continue;
            }
        }
        L->valid = true;
    }

    const double inv_scale = 1.0 / metrics->scale;
    const double scale = metrics->scale;
    const double box_x = metrics->box_x;
    const double box_y = metrics->box_y;
    (void)format; /* Both BGRA8_PREMUL and RGBA8_PREMUL store alpha at byte index 3,
                   * and scalar scaling of all 4 premul bytes is byte-order invariant! */

    for (uint32_t py = 0; py < height; py++) {
        uint8_t *row = pixels + (size_t)py * stride;
        double css_y = ((double)py + 0.5) * inv_scale - box_y;
        for (uint32_t px = 0; px < width; px++) {
            uint8_t *p = row + (size_t)px * 4u;
            if (p[3] == 0u) continue; /* Transparent source pixel stays transparent */
            double css_x = ((double)px + 0.5) * inv_scale - box_x;

            double acc = 0.0;
            for (int li = (int)n - 1; li >= 0; li--) {
                const LpMaskPreparedLayer *L = &layers[li];
                double s = 0.0;
                if (L->valid) {
                    if (L->is_svg_mask && L->svg_rgba) {
                        const float *sp = L->svg_rgba + ((size_t)py * (size_t)width + (size_t)px) * 4u;
                        if (L->svg_use_alpha) {
                            s = lpm_clamp01((double)sp[3]);
                        } else {
                            /* Premultiplied sRGB Rec. 709 luminance */
                            s = lpm_clamp01(0.2126 * (double)sp[0] + 0.7152 * (double)sp[1] + 0.0722 * (double)sp[2]);
                        }
                    } else {
                        double clip_cov = (L->clip_box == LP_MASK_BOX_NO_CLIP)
                            ? 1.0
                            : lpm_clip_coverage(&L->clip, css_x, css_y, scale);
                        if (clip_cov > 0.0) {
                            double lx = css_x - L->origin.x;
                            double ly = css_y - L->origin.y;
                            double u = 0.0, v = 0.0;
                            if (lpm_repeat_axis(lx, L->origin.w, L->tile_w, L->pos_x,
                                                L->rep.x, L->space_step_x, L->use_space_x, &u) &&
                                lpm_repeat_axis(ly, L->origin.h, L->tile_h, L->pos_y,
                                                L->rep.y, L->space_step_y, L->use_space_y, &v)) {
                                if (L->kind == LP_MASK_IMG_GRADIENT && L->prepared) {
                                    double rgba[4] = {0, 0, 0, 0};
                                    if (lp_gradient_eval_srgb(L->prepared, u, v, rgba)) {
                                        if (L->mode == LP_MASK_MODE_LUMINANCE) {
                                            /* Chrome 156 oracle-verified sRGB Rec. 709 premul luminance */
                                            s = (0.2126 * rgba[0] + 0.7152 * rgba[1] + 0.0722 * rgba[2]) * rgba[3];
                                        } else {
                                            s = rgba[3];
                                        }
                                    }
                                } else if (L->kind == LP_MASK_IMG_URL && L->ext) {
                                    double prgba[4] = {0, 0, 0, 0};
                                    lpm_sample_external(L->ext, u, v, L->tile_w, L->tile_h,
                                                        metrics->image_pixelated, prgba);
                                    if (L->mode == LP_MASK_MODE_LUMINANCE) {
                                        /* prgba[0..2] are already premultiplied by alpha */
                                        s = 0.2126 * prgba[0] + 0.7152 * prgba[1] + 0.0722 * prgba[2];
                                    } else {
                                        s = prgba[3];
                                    }
                                }
                                s = lpm_clamp01(s) * clip_cov;
                            }
                        }
                    }
                }

                if (li == (int)n - 1) {
                    acc = s;
                } else {
                    switch (L->comp) {
                        case LP_MASK_COMP_ADD:
                            acc = s + acc * (1.0 - s);
                            break;
                        case LP_MASK_COMP_SUBTRACT:
                            acc = s * (1.0 - acc);
                            break;
                        case LP_MASK_COMP_INTERSECT:
                            acc = s * acc;
                            break;
                        case LP_MASK_COMP_EXCLUDE:
                            acc = s * (1.0 - acc) + acc * (1.0 - s);
                            break;
                    }
                }
            }

            acc = lpm_clamp01(acc);
            if (acc <= 0.0) {
                p[0] = p[1] = p[2] = p[3] = 0u;
            } else if (acc < 1.0) {
                uint32_t a = (uint32_t)floor((double)p[3] * acc + 0.5);
                if (a > 255u) a = 255u;
                uint32_t c0 = (uint32_t)floor((double)p[0] * acc + 0.5);
                uint32_t c1 = (uint32_t)floor((double)p[1] * acc + 0.5);
                uint32_t c2 = (uint32_t)floor((double)p[2] * acc + 0.5);
                if (c0 > a) c0 = a;
                if (c1 > a) c1 = a;
                if (c2 > a) c2 = a;
                p[0] = (uint8_t)c0;
                p[1] = (uint8_t)c1;
                p[2] = (uint8_t)c2;
                p[3] = (uint8_t)a;
            }
        }
    }

    for (uint8_t i = 0; i < n; i++) {
        if (layers[i].prepared) lp_gradient_prepared_free(layers[i].prepared);
        if (layers[i].svg_rgba) free(layers[i].svg_rgba);
    }
    return true;
}

#endif /* LP_MASK_NATIVE_IMPL_H */
