/*
 * Lakeport Native — CSS Motion Path Level 1 pure-C11 evaluator implementation.
 * Included directly by lp_native_pure.c (after lp_clip_path_native_impl.h).
 * Zero platform graphics dependencies.
 */

#include "lp_motion_path_native.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

void lp_motion_path_resolve_pos(const LpClipPos *pos,
                                double ref_x, double ref_y,
                                double ref_w, double ref_h,
                                double *out_x, double *out_y) {
    if (!pos) {
        if (out_x) *out_x = ref_x + ref_w * 0.5;
        if (out_y) *out_y = ref_y + ref_h * 0.5;
        return;
    }
    double px_x = isfinite((double)pos->x.px)  ? (double)pos->x.px  : 0.0;
    double pc_x = isfinite((double)pos->x.pct) ? (double)pos->x.pct : 0.0;
    double px_y = isfinite((double)pos->y.px)  ? (double)pos->y.px  : 0.0;
    double pc_y = isfinite((double)pos->y.pct) ? (double)pos->y.pct : 0.0;
    double dx = px_x + (pc_x / 100.0) * ref_w;
    double dy = px_y + (pc_y / 100.0) * ref_h;
    if (out_x) *out_x = pos->from_right  ? (ref_x + ref_w - dx) : (ref_x + dx);
    if (out_y) *out_y = pos->from_bottom ? (ref_y + ref_h - dy) : (ref_y + dy);
}

static void lp_mp_cubic_eval(double x0, double y0, double x1, double y1,
                             double x2, double y2, double x3, double y3,
                             double t, double *ox, double *oy,
                             double *dx, double *dy) {
    double mt = 1.0 - t;
    double mt2 = mt * mt;
    double t2 = t * t;
    *ox = mt2 * mt * x0 + 3.0 * mt2 * t * x1 + 3.0 * mt * t2 * x2 + t2 * t * x3;
    *oy = mt2 * mt * y0 + 3.0 * mt2 * t * y1 + 3.0 * mt * t2 * y2 + t2 * t * y3;
    double tx = 3.0 * mt2 * (x1 - x0) + 6.0 * mt * t * (x2 - x1) + 3.0 * t2 * (x3 - x2);
    double ty = 3.0 * mt2 * (y1 - y0) + 6.0 * mt * t * (y2 - y1) + 3.0 * t2 * (y3 - y2);
    if (tx * tx + ty * ty < 1e-18) {
        /* Fallback to second derivative at degenerate cusp/endpoint */
        double d2x = 6.0 * mt * (x2 - 2.0 * x1 + x0) + 6.0 * t * (x3 - 2.0 * x2 + x1);
        double d2y = 6.0 * mt * (y2 - 2.0 * y1 + y0) + 6.0 * t * (y3 - 2.0 * y2 + y1);
        if (t > 0.5) { d2x = -d2x; d2y = -d2y; }
        if (d2x * d2x + d2y * d2y >= 1e-18) {
            tx = d2x;
            ty = d2y;
        } else {
            tx = x3 - x0;
            ty = y3 - y0;
        }
    }
    *dx = tx;
    *dy = ty;
}

typedef struct {
    bool   is_cubic;
    double x0, y0;
    double x1, y1, x2, y2, x3, y3;
    double len;
} LpMpSeg;

static double lp_mp_cubic_arc_len(double x0, double y0, double x1, double y1,
                                  double x2, double y2, double x3, double y3,
                                  int steps) {
    double total = 0.0;
    double px = x0, py = y0;
    for (int i = 1; i <= steps; i++) {
        double t = (double)i / (double)steps;
        double cx, cy, ddx, ddy;
        lp_mp_cubic_eval(x0, y0, x1, y1, x2, y2, x3, y3, t, &cx, &cy, &ddx, &ddy);
        total += hypot(cx - px, cy - py);
        px = cx;
        py = cy;
    }
    return total;
}

static void lp_mp_cubic_sample_at_len(double x0, double y0, double x1, double y1,
                                      double x2, double y2, double x3, double y3,
                                      double target_s, int steps,
                                      double *out_x, double *out_y, double *out_deg) {
    if (target_s <= 0.0) {
        double cx, cy, dx, dy;
        lp_mp_cubic_eval(x0, y0, x1, y1, x2, y2, x3, y3, 0.0, &cx, &cy, &dx, &dy);
        *out_x = cx;
        *out_y = cy;
        *out_deg = atan2(dy, dx) * (180.0 / M_PI);
        return;
    }
    double acc = 0.0;
    double px = x0, py = y0;
    double prev_t = 0.0;
    for (int i = 1; i <= steps; i++) {
        double t = (double)i / (double)steps;
        double cx, cy, ddx, ddy;
        lp_mp_cubic_eval(x0, y0, x1, y1, x2, y2, x3, y3, t, &cx, &cy, &ddx, &ddy);
        double dl = hypot(cx - px, cy - py);
        if (acc + dl >= target_s && dl > 1e-12) {
            double frac = (target_s - acc) / dl;
            if (frac < 0.0) frac = 0.0;
            if (frac > 1.0) frac = 1.0;
            double ts = prev_t + frac * (t - prev_t);
            double sx, sy, sdx, sdy;
            lp_mp_cubic_eval(x0, y0, x1, y1, x2, y2, x3, y3, ts, &sx, &sy, &sdx, &sdy);
            *out_x = sx;
            *out_y = sy;
            *out_deg = atan2(sdy, sdx) * (180.0 / M_PI);
            return;
        }
        acc += dl;
        px = cx;
        py = cy;
        prev_t = t;
    }
    double cx, cy, dx, dy;
    lp_mp_cubic_eval(x0, y0, x1, y1, x2, y2, x3, y3, 1.0, &cx, &cy, &dx, &dy);
    *out_x = cx;
    *out_y = cy;
    *out_deg = atan2(dy, dx) * (180.0 / M_PI);
}

static bool lp_mp_build_offset_shape_cmds(const LpMotionPathEvalInput *in,
                                          LpClipCmdList *out,
                                          bool *out_is_closed) {
    memset(out, 0, sizeof(*out));
    *out_is_closed = false;
    const LpClipPath *cp = in->shape;
    if (!cp || !cp->active || cp->shape == LP_CLIP_SHAPE_NONE) return false;

    /* path("...") is rooted at the element's own initial border-box top-left (0, 0 in local coords). */
    if (cp->shape == LP_CLIP_SHAPE_PATH) {
        if (!cp->path_d || !cp->path_d[0]) return false;
        LpClipMetrics zero_m;
        memset(&zero_m, 0, sizeof(zero_m));
        if (!lp_clip_path_build_commands(cp, &zero_m, 0.0, 0.0, out)) return false;
        if (out->count == 0) return false;
        for (size_t i = 0; i < out->count; i++) {
            if (out->cmds[i].kind == LP_CLIP_CMD_CLOSE) {
                *out_is_closed = true;
                break;
            }
        }
        return true;
    }

    *out_is_closed = true;
    double shift_x = -in->el_rel_x;
    double shift_y = -in->el_rel_y;

    /* For offset-path: <coord-box>, Blink preserves the containing block's border-radius
     * directly on border-box, padding-box, and content-box (clamped to box half-dimensions). */
    if (cp->shape == LP_CLIP_SHAPE_BOX) {
        LpClipBox box = (cp->ref_box == LP_CLIP_BOX_NONE) ? LP_CLIP_BOX_BORDER : cp->ref_box;
        double ref_x = 0.0, ref_y = 0.0, ref_w = 0.0, ref_h = 0.0;
        lp_clip_resolve_ref_box(box, &in->cb_metrics, &ref_x, &ref_y, &ref_w, &ref_h);
        if (!(ref_w > 0.0 && ref_h > 0.0)) return false;
        double rx[4], ry[4];
        for (int i = 0; i < 4; i++) {
            double r = (isfinite(in->cb_metrics.radii[i]) && in->cb_metrics.radii[i] > 0.0)
                ? in->cb_metrics.radii[i] : 0.0;
            rx[i] = r;
            ry[i] = r;
        }
        if (!lp_clip_emit_rrect(out, ref_x + shift_x, ref_y + shift_y, ref_w, ref_h, rx, ry)) {
            lp_clip_path_cmd_list_free(out);
            return false;
        }
        return out->count > 0;
    }

    /* For circle() / ellipse() without an explicit `at <position>`, offset-position
     * supplies the center (auto = element initial TL, normal = 50% 50% of ref box). */
    if ((cp->shape == LP_CLIP_SHAPE_CIRCLE || cp->shape == LP_CLIP_SHAPE_ELLIPSE) &&
        !in->shape_has_explicit_at && in->pos_kind != LP_OFFSET_POS_NORMAL) {
        LpClipPath adjusted = *cp;
        LpClipBox box = (cp->ref_box == LP_CLIP_BOX_NONE) ? LP_CLIP_BOX_BORDER : cp->ref_box;
        double ref_x = 0.0, ref_y = 0.0, ref_w = 0.0, ref_h = 0.0;
        lp_clip_resolve_ref_box(box, &in->cb_metrics, &ref_x, &ref_y, &ref_w, &ref_h);
        double cx = 0.0, cy = 0.0;
        if (in->pos_kind == LP_OFFSET_POS_AUTO) {
            cx = in->el_rel_x;
            cy = in->el_rel_y;
        } else {
            lp_motion_path_resolve_pos(&in->pos, 0.0, 0.0,
                                       in->cb_metrics.box_w, in->cb_metrics.box_h,
                                       &cx, &cy);
        }
        adjusted.center.x.is_auto = false;
        adjusted.center.x.px = (float)(cx - ref_x);
        adjusted.center.x.pct = 0.0f;
        adjusted.center.y.is_auto = false;
        adjusted.center.y.px = (float)(cy - ref_y);
        adjusted.center.y.pct = 0.0f;
        adjusted.center.from_right = false;
        adjusted.center.from_bottom = false;
        if (!lp_clip_path_build_commands(&adjusted, &in->cb_metrics, shift_x, shift_y, out)) {
            return false;
        }
        return out->count > 0;
    }

    if (!lp_clip_path_build_commands(cp, &in->cb_metrics, shift_x, shift_y, out)) {
        return false;
    }
    return out->count > 0;
}

bool lp_motion_path_eval(const LpMotionPathEvalInput *in,
                         LpMotionDistResolveFn dist_fn, void *dist_ctx,
                         double *out_px, double *out_py,
                         double *out_tangent_deg, double *out_total_len) {
    if (!in || in->path_kind == LP_OFFSET_PATH_NONE) return false;

    if (in->path_kind == LP_OFFSET_PATH_RAY) {
        LpClipBox rbox = (in->ray_box == LP_CLIP_BOX_NONE) ? LP_CLIP_BOX_BORDER : in->ray_box;
        double ref_x = 0.0, ref_y = 0.0, ref_w = 0.0, ref_h = 0.0;
        lp_clip_resolve_ref_box(rbox, &in->cb_metrics, &ref_x, &ref_y, &ref_w, &ref_h);
        double cb_w = isfinite(ref_w) && ref_w > 0.0 ? ref_w : 0.0;
        double cb_h = isfinite(ref_h) && ref_h > 0.0 ? ref_h : 0.0;
        double ox = cb_w * 0.5;
        double oy = cb_h * 0.5;
        if (in->ray_has_at) {
            lp_motion_path_resolve_pos(&in->ray_at, 0.0, 0.0, cb_w, cb_h, &ox, &oy);
        } else if (in->pos_kind == LP_OFFSET_POS_COORD) {
            lp_motion_path_resolve_pos(&in->pos, 0.0, 0.0, cb_w, cb_h, &ox, &oy);
        } else if (in->pos_kind == LP_OFFSET_POS_AUTO) {
            ox = in->el_rel_x - ref_x;
            oy = in->el_rel_y - ref_y;
        }

        double ang = isfinite(in->ray_angle_deg) ? in->ray_angle_deg : 0.0;
        double rad = ang * (M_PI / 180.0);
        double dx = sin(rad);
        double dy = -cos(rad);
        double dl = fabs(ox);
        double dr = fabs(cb_w - ox);
        double dt = fabs(oy);
        double db = fabs(cb_h - oy);
        double L = 0.0;

        switch (in->ray_size) {
            case LP_RAY_CLOSEST_SIDE:
                L = fmin(fmin(dl, dr), fmin(dt, db));
                break;
            case LP_RAY_FARTHEST_SIDE:
                L = fmax(fmax(dl, dr), fmax(dt, db));
                break;
            case LP_RAY_CLOSEST_CORNER: {
                double c0 = hypot(ox, oy);
                double c1 = hypot(cb_w - ox, oy);
                double c2 = hypot(cb_w - ox, cb_h - oy);
                double c3 = hypot(ox, cb_h - oy);
                L = fmin(fmin(c0, c1), fmin(c2, c3));
                break;
            }
            case LP_RAY_FARTHEST_CORNER: {
                double c0 = hypot(ox, oy);
                double c1 = hypot(cb_w - ox, oy);
                double c2 = hypot(cb_w - ox, cb_h - oy);
                double c3 = hypot(ox, cb_h - oy);
                L = fmax(fmax(c0, c1), fmax(c2, c3));
                break;
            }
            case LP_RAY_SIDES: {
                if (ox < -1e-9 || ox > cb_w + 1e-9 || oy < -1e-9 || oy > cb_h + 1e-9) {
                    L = 0.0;
                } else {
                    double best = 1e30;
                    if (dx > 1e-12) {
                        double t = (cb_w - ox) / dx;
                        if (t >= 0.0 && t < best) best = t;
                    } else if (dx < -1e-12) {
                        double t = -ox / dx;
                        if (t >= 0.0 && t < best) best = t;
                    }
                    if (dy > 1e-12) {
                        double t = (cb_h - oy) / dy;
                        if (t >= 0.0 && t < best) best = t;
                    } else if (dy < -1e-12) {
                        double t = -oy / dy;
                        if (t >= 0.0 && t < best) best = t;
                    }
                    L = (best < 1e29) ? best : 0.0;
                }
                break;
            }
            default:
                L = fmin(fmin(dl, dr), fmin(dt, db));
                break;
        }
        if (in->ray_contain) {
            double half_max = 0.5 * fmax(fmax(0.0, in->el_w), fmax(0.0, in->el_h));
            L = fmax(0.0, L - half_max);
        }
        double d = dist_fn ? dist_fn(dist_ctx, L) : 0.0;
        if (!isfinite(d)) d = 0.0;
        double cb_px = ref_x + ox + dx * d;
        double cb_py = ref_y + oy + dy * d;
        if (out_px) *out_px = cb_px - in->el_rel_x;
        if (out_py) *out_py = cb_py - in->el_rel_y;
        if (out_tangent_deg) *out_tangent_deg = ang - 90.0;
        if (out_total_len) *out_total_len = L;
        return true;
    }

    if (in->path_kind == LP_OFFSET_PATH_SHAPE) {
        LpClipCmdList list;
        bool is_closed = false;
        if (!lp_mp_build_offset_shape_cmds(in, &list, &is_closed)) {
            return false;
        }

        LpMpSeg *segs = (LpMpSeg *)calloc(list.count + 1u, sizeof(LpMpSeg));
        if (!segs) {
            lp_clip_path_cmd_list_free(&list);
            return false;
        }
        size_t nseg = 0;
        double total_len = 0.0;
        double cur_x = 0.0, cur_y = 0.0;
        double sub_x = 0.0, sub_y = 0.0;
        double first_x = 0.0, first_y = 0.0;
        bool has_point = false;

        for (size_t i = 0; i < list.count; i++) {
            const LpClipCmd *c = &list.cmds[i];
            if (c->kind == LP_CLIP_CMD_MOVE_TO) {
                cur_x = sub_x = c->x;
                cur_y = sub_y = c->y;
                if (!has_point) {
                    first_x = cur_x;
                    first_y = cur_y;
                    has_point = true;
                }
            } else if (c->kind == LP_CLIP_CMD_LINE_TO) {
                double l = hypot(c->x - cur_x, c->y - cur_y);
                if (l > 1e-9) {
                    segs[nseg++] = (LpMpSeg){
                        .is_cubic = false,
                        .x0 = cur_x, .y0 = cur_y,
                        .x3 = c->x, .y3 = c->y,
                        .len = l
                    };
                    total_len += l;
                }
                cur_x = c->x;
                cur_y = c->y;
            } else if (c->kind == LP_CLIP_CMD_CUBIC_TO) {
                double l = lp_mp_cubic_arc_len(cur_x, cur_y, c->x1, c->y1,
                                               c->x2, c->y2, c->x, c->y, 32);
                if (l > 1e-9) {
                    segs[nseg++] = (LpMpSeg){
                        .is_cubic = true,
                        .x0 = cur_x, .y0 = cur_y,
                        .x1 = c->x1, .y1 = c->y1,
                        .x2 = c->x2, .y2 = c->y2,
                        .x3 = c->x, .y3 = c->y,
                        .len = l
                    };
                    total_len += l;
                }
                cur_x = c->x;
                cur_y = c->y;
            } else if (c->kind == LP_CLIP_CMD_CLOSE) {
                double l = hypot(sub_x - cur_x, sub_y - cur_y);
                if (l > 1e-9) {
                    segs[nseg++] = (LpMpSeg){
                        .is_cubic = false,
                        .x0 = cur_x, .y0 = cur_y,
                        .x3 = sub_x, .y3 = sub_y,
                        .len = l
                    };
                    total_len += l;
                }
                cur_x = sub_x;
                cur_y = sub_y;
            }
        }
        lp_clip_path_cmd_list_free(&list);

        if (!has_point) {
            free(segs);
            return false;
        }
        if (nseg == 0 || total_len <= 1e-9) {
            if (out_px) *out_px = first_x;
            if (out_py) *out_py = first_y;
            if (out_tangent_deg) *out_tangent_deg = 0.0;
            if (out_total_len) *out_total_len = 0.0;
            free(segs);
            return true;
        }

        double d = dist_fn ? dist_fn(dist_ctx, total_len) : 0.0;
        if (!isfinite(d)) d = 0.0;
        if (is_closed) {
            d = fmod(d, total_len);
            if (d < 0.0) d += total_len;
            if (d >= total_len) d = 0.0;
        } else {
            if (d < 0.0) d = 0.0;
            if (d > total_len) d = total_len;
        }

        double acc = 0.0;
        double px = segs[nseg - 1u].x3;
        double py = segs[nseg - 1u].y3;
        double deg = 0.0;
        bool found = false;
        for (size_t i = 0; i < nseg; i++) {
            const LpMpSeg *s = &segs[i];
            bool last = (i + 1u == nseg);
            if (d <= acc + s->len || last) {
                double local_s = d - acc;
                if (local_s < 0.0) local_s = 0.0;
                if (local_s > s->len) local_s = s->len;
                if (!s->is_cubic) {
                    double t = (s->len > 1e-12) ? (local_s / s->len) : 0.0;
                    px = s->x0 + t * (s->x3 - s->x0);
                    py = s->y0 + t * (s->y3 - s->y0);
                    deg = atan2(s->y3 - s->y0, s->x3 - s->x0) * (180.0 / M_PI);
                } else {
                    lp_mp_cubic_sample_at_len(s->x0, s->y0, s->x1, s->y1,
                                              s->x2, s->y2, s->x3, s->y3,
                                              local_s, 32, &px, &py, &deg);
                }
                found = true;
                break;
            }
            acc += s->len;
        }
        if (!found) {
            const LpMpSeg *s = &segs[nseg - 1u];
            if (!s->is_cubic) {
                deg = atan2(s->y3 - s->y0, s->x3 - s->x0) * (180.0 / M_PI);
            } else {
                lp_mp_cubic_sample_at_len(s->x0, s->y0, s->x1, s->y1,
                                          s->x2, s->y2, s->x3, s->y3,
                                          s->len, 32, &px, &py, &deg);
            }
        }
        free(segs);
        if (out_px) *out_px = px;
        if (out_py) *out_py = py;
        if (out_tangent_deg) *out_tangent_deg = deg;
        if (out_total_len) *out_total_len = total_len;
        return true;
    }

    return false;
}

void lp_motion_path_build_matrix(double px, double py, double theta_deg,
                                 double ax, double ay,
                                 double ox, double oy,
                                 float out_m16[16]) {
    double rad = theta_deg * (M_PI / 180.0);
    double c = cos(rad);
    double s = sin(rad);
    double u = ox - ax;
    double v = oy - ay;
    double e = (px - ox) + c * u - s * v;
    double f = (py - oy) + s * u + c * v;
    memset(out_m16, 0, sizeof(float) * 16u);
    out_m16[0]  = (float)c;
    out_m16[1]  = (float)s;
    out_m16[4]  = (float)(-s);
    out_m16[5]  = (float)c;
    out_m16[10] = 1.0f;
    out_m16[12] = (float)e;
    out_m16[13] = (float)f;
    out_m16[15] = 1.0f;
}
