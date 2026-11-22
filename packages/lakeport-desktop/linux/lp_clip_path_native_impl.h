/*
 * Shared pure-C11 CSS Masking Level 1 clip-path vector command builder and
 * geometric hit-tester (see lp_clip_path_native.h).
 *
 * Included directly in lp_native_pure.c so every native target (Linux GTK/Cairo,
 * Windows Direct2D, Apple CoreGraphics, Android Skia) links the exact same
 * command-list builder and hit-test logic with zero platform dependencies.
 */
#ifndef LP_CLIP_PATH_NATIVE_IMPL_H
#define LP_CLIP_PATH_NATIVE_IMPL_H

#include "lp_clip_path_native.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

void lp_clip_path_init(LpClipPath *cp) {
    if (!cp) return;
    memset(cp, 0, sizeof(*cp));
    cp->center.x.pct = 50.0f;
    cp->center.y.pct = 50.0f;
}

void lp_clip_svg_def_free(LpClipSvgDef *def) {
    if (!def) return;
    free(def->cmds);
    free(def);
}

LpClipSvgDef *lp_clip_svg_def_clone(const LpClipSvgDef *src) {
    if (!src) return NULL;
    LpClipSvgDef *dst = (LpClipSvgDef *)calloc(1, sizeof(*dst));
    if (!dst) return NULL;
    *dst = *src;
    dst->cmds = NULL;
    if (src->cmds && src->cmd_count > 0) {
        dst->cmds = (LpClipCmd *)malloc(src->cmd_count * sizeof(LpClipCmd));
        if (!dst->cmds) {
            free(dst);
            return NULL;
        }
        memcpy(dst->cmds, src->cmds, src->cmd_count * sizeof(LpClipCmd));
    } else {
        dst->cmd_count = 0;
    }
    return dst;
}

void lp_clip_path_free(LpClipPath *cp) {
    if (!cp) return;
    free(cp->points);
    free(cp->path_d);
    free(cp->url_id);
    lp_clip_svg_def_free(cp->svg_def);
    lp_clip_path_init(cp);
}

bool lp_clip_path_copy(const LpClipPath *src, LpClipPath *dst) {
    if (!dst) return false;
    LpClipPath tmp;
    lp_clip_path_init(&tmp);
    if (src) {
        tmp = *src;
        tmp.points = NULL;
        tmp.path_d = NULL;
        tmp.url_id = NULL;
        tmp.svg_def = NULL;
        if (src->points && src->point_count > 0) {
            size_t n = (size_t)src->point_count;
            tmp.points = (LpClipPoint *)malloc(n * sizeof(LpClipPoint));
            if (!tmp.points) return false;
            memcpy(tmp.points, src->points, n * sizeof(LpClipPoint));
        } else {
            tmp.point_count = 0;
        }
        if (src->path_d) {
            size_t len = strlen(src->path_d);
            tmp.path_d = (char *)malloc(len + 1u);
            if (!tmp.path_d) {
                lp_clip_path_free(&tmp);
                return false;
            }
            memcpy(tmp.path_d, src->path_d, len + 1u);
        }
        if (src->url_id) {
            size_t len = strlen(src->url_id);
            tmp.url_id = (char *)malloc(len + 1u);
            if (!tmp.url_id) {
                lp_clip_path_free(&tmp);
                return false;
            }
            memcpy(tmp.url_id, src->url_id, len + 1u);
        }
        if (src->svg_def) {
            tmp.svg_def = lp_clip_svg_def_clone(src->svg_def);
            if (!tmp.svg_def) {
                lp_clip_path_free(&tmp);
                return false;
            }
        }
    }
    lp_clip_path_free(dst);
    *dst = tmp;
    return true;
}

bool lp_clip_path_is_active(const LpClipPath *cp) {
    return cp != NULL && cp->active && cp->shape != LP_CLIP_SHAPE_NONE;
}

static double lp_clip_len_eval(LpClipLength l, double basis) {
    double px = isfinite((double)l.px) ? (double)l.px : 0.0;
    double pct = isfinite((double)l.pct) ? (double)l.pct : 0.0;
    return px + (pct / 100.0) * basis;
}

static double lp_clip_margin_radius(double r, double m) {
    if (r <= 0.0) return 0.0;
    if (m <= 0.0) {
        double v = r + m;
        return v > 0.0 ? v : 0.0;
    }
    if (r >= m) return r + m;
    double t = r / m - 1.0;
    return r + m * (1.0 + t * t * t);
}

static void lp_clip_normalize_radii(double w, double h, double rx[4], double ry[4]) {
    for (int i = 0; i < 4; i++) {
        if (!isfinite(rx[i]) || rx[i] < 0.0) rx[i] = 0.0;
        if (!isfinite(ry[i]) || ry[i] < 0.0) ry[i] = 0.0;
    }
    double f = 1.0;
    double s;
    s = rx[0] + rx[1]; if (s > w && s > 0.0) f = fmin(f, w / s);
    s = rx[3] + rx[2]; if (s > w && s > 0.0) f = fmin(f, w / s);
    s = ry[0] + ry[3]; if (s > h && s > 0.0) f = fmin(f, h / s);
    s = ry[1] + ry[2]; if (s > h && s > 0.0) f = fmin(f, h / s);
    if (f < 1.0) {
        for (int i = 0; i < 4; i++) {
            rx[i] *= f;
            ry[i] *= f;
        }
    }
}

void lp_clip_resolve_ref_box(LpClipBox box, const LpClipMetrics *m,
                             double *out_x, double *out_y, double *out_w, double *out_h) {
    double bw = (m && isfinite(m->box_w) && m->box_w > 0.0) ? m->box_w : 0.0;
    double bh = (m && isfinite(m->box_h) && m->box_h > 0.0) ? m->box_h : 0.0;
    double bt = (m && isfinite(m->border_top) && m->border_top > 0.0) ? m->border_top : 0.0;
    double br = (m && isfinite(m->border_right) && m->border_right > 0.0) ? m->border_right : 0.0;
    double bb = (m && isfinite(m->border_bottom) && m->border_bottom > 0.0) ? m->border_bottom : 0.0;
    double bl = (m && isfinite(m->border_left) && m->border_left > 0.0) ? m->border_left : 0.0;
    double pt = (m && isfinite(m->padding_top) && m->padding_top > 0.0) ? m->padding_top : 0.0;
    double pr = (m && isfinite(m->padding_right) && m->padding_right > 0.0) ? m->padding_right : 0.0;
    double pb = (m && isfinite(m->padding_bottom) && m->padding_bottom > 0.0) ? m->padding_bottom : 0.0;
    double pl = (m && isfinite(m->padding_left) && m->padding_left > 0.0) ? m->padding_left : 0.0;
    double mt = (m && isfinite(m->margin_top)) ? m->margin_top : 0.0;
    double mr = (m && isfinite(m->margin_right)) ? m->margin_right : 0.0;
    double mb = (m && isfinite(m->margin_bottom)) ? m->margin_bottom : 0.0;
    double ml = (m && isfinite(m->margin_left)) ? m->margin_left : 0.0;

    double x = 0.0, y = 0.0, w = bw, h = bh;
    switch (box) {
        case LP_CLIP_BOX_PADDING:
            x = bl;
            y = bt;
            w = bw - bl - br;
            h = bh - bt - bb;
            if (w < 0.0) w = 0.0;
            if (h < 0.0) h = 0.0;
            break;
        case LP_CLIP_BOX_CONTENT:
        case LP_CLIP_BOX_FILL:
            x = bl + pl;
            y = bt + pt;
            w = bw - bl - br - pl - pr;
            h = bh - bt - bb - pt - pb;
            if (w < 0.0) w = 0.0;
            if (h < 0.0) h = 0.0;
            break;
        case LP_CLIP_BOX_MARGIN:
            x = -ml;
            y = -mt;
            w = bw + ml + mr;
            h = bh + mt + mb;
            if (w < 0.0) w = 0.0;
            if (h < 0.0) h = 0.0;
            break;
        case LP_CLIP_BOX_NONE:
        case LP_CLIP_BOX_BORDER:
        case LP_CLIP_BOX_STROKE:
        case LP_CLIP_BOX_VIEW:
        default:
            break;
    }
    if (out_x) *out_x = x;
    if (out_y) *out_y = y;
    if (out_w) *out_w = w;
    if (out_h) *out_h = h;
}

void lp_clip_path_cmd_list_free(LpClipCmdList *list) {
    if (!list) return;
    free(list->cmds);
    memset(list, 0, sizeof(*list));
}

static bool lp_clip_push_cmd(LpClipCmdList *list, LpClipCmd cmd) {
    if (list->count >= LP_CLIP_MAX_CMDS) return false;
    if (list->count == list->cap) {
        size_t nc = list->cap ? list->cap * 2u : 16u;
        if (nc > LP_CLIP_MAX_CMDS) nc = LP_CLIP_MAX_CMDS;
        LpClipCmd *na = (LpClipCmd *)realloc(list->cmds, nc * sizeof(LpClipCmd));
        if (!na) return false;
        list->cmds = na;
        list->cap = nc;
    }
    list->cmds[list->count++] = cmd;
    return true;
}

static bool lp_clip_emit_move(LpClipCmdList *out, double x, double y) {
    LpClipCmd c = { LP_CLIP_CMD_MOVE_TO, 0, 0, 0, 0, x, y };
    return lp_clip_push_cmd(out, c);
}

static bool lp_clip_emit_line(LpClipCmdList *out, double x, double y) {
    LpClipCmd c = { LP_CLIP_CMD_LINE_TO, 0, 0, 0, 0, x, y };
    return lp_clip_push_cmd(out, c);
}

static bool lp_clip_emit_cubic(LpClipCmdList *out, double x1, double y1,
                               double x2, double y2, double x, double y) {
    LpClipCmd c = { LP_CLIP_CMD_CUBIC_TO, x1, y1, x2, y2, x, y };
    return lp_clip_push_cmd(out, c);
}

static bool lp_clip_emit_close(LpClipCmdList *out) {
    LpClipCmd c = { LP_CLIP_CMD_CLOSE, 0, 0, 0, 0, 0, 0 };
    return lp_clip_push_cmd(out, c);
}

static bool lp_clip_emit_rrect(LpClipCmdList *out, double x, double y, double w, double h,
                               const double rx_in[4], const double ry_in[4]) {
    if (!(w > 0.0 && h > 0.0)) return true; /* empty shape => clips everything */
    double rx[4], ry[4];
    for (int i = 0; i < 4; i++) {
        rx[i] = rx_in ? rx_in[i] : 0.0;
        ry[i] = ry_in ? ry_in[i] : 0.0;
    }
    lp_clip_normalize_radii(w, h, rx, ry);
    const double k = 0.5522847498307936; /* 4*(sqrt(2)-1)/3 */
    if (!lp_clip_emit_move(out, x + rx[0], y)) return false;
    if (!lp_clip_emit_line(out, x + w - rx[1], y)) return false;
    if (rx[1] > 0.0 || ry[1] > 0.0) {
        if (!lp_clip_emit_cubic(out,
                                x + w - rx[1] + k * rx[1], y,
                                x + w, y + ry[1] - k * ry[1],
                                x + w, y + ry[1])) return false;
    }
    if (!lp_clip_emit_line(out, x + w, y + h - ry[2])) return false;
    if (rx[2] > 0.0 || ry[2] > 0.0) {
        if (!lp_clip_emit_cubic(out,
                                x + w, y + h - ry[2] + k * ry[2],
                                x + w - rx[2] + k * rx[2], y + h,
                                x + w - rx[2], y + h)) return false;
    }
    if (!lp_clip_emit_line(out, x + rx[3], y + h)) return false;
    if (rx[3] > 0.0 || ry[3] > 0.0) {
        if (!lp_clip_emit_cubic(out,
                                x + rx[3] - k * rx[3], y + h,
                                x, y + h - ry[3] + k * ry[3],
                                x, y + h - ry[3])) return false;
    }
    if (!lp_clip_emit_line(out, x, y + ry[0])) return false;
    if (rx[0] > 0.0 || ry[0] > 0.0) {
        if (!lp_clip_emit_cubic(out,
                                x, y + ry[0] - k * ry[0],
                                x + rx[0] - k * rx[0], y,
                                x + rx[0], y)) return false;
    }
    return lp_clip_emit_close(out);
}

static bool lp_clip_emit_ellipse(LpClipCmdList *out, double cx, double cy, double rx, double ry) {
    if (!(rx > 0.0 && ry > 0.0)) return true; /* empty shape => clips everything */
    const double k = 0.5522847498307936;
    double kx = k * rx;
    double ky = k * ry;
    if (!lp_clip_emit_move(out, cx + rx, cy)) return false;
    if (!lp_clip_emit_cubic(out, cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry)) return false;
    if (!lp_clip_emit_cubic(out, cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy)) return false;
    if (!lp_clip_emit_cubic(out, cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry)) return false;
    if (!lp_clip_emit_cubic(out, cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy)) return false;
    return lp_clip_emit_close(out);
}

static void lp_clip_resolve_pos(const LpClipPos *pos, double ref_x, double ref_y,
                                double ref_w, double ref_h, double *out_cx, double *out_cy) {
    double dx = lp_clip_len_eval(pos->x, ref_w);
    double dy = lp_clip_len_eval(pos->y, ref_h);
    *out_cx = pos->from_right  ? (ref_x + ref_w - dx) : (ref_x + dx);
    *out_cy = pos->from_bottom ? (ref_y + ref_h - dy) : (ref_y + dy);
}

bool lp_clip_path_build_commands(const LpClipPath *cp, const LpClipMetrics *m,
                                 double offset_x, double offset_y,
                                 LpClipCmdList *out) {
    if (!out) return false;
    memset(out, 0, sizeof(*out));
    if (!cp || !cp->active || cp->shape == LP_CLIP_SHAPE_NONE || !m) return false;
    out->fill_rule = cp->fill_rule;

    LpClipBox box = (cp->ref_box == LP_CLIP_BOX_NONE) ? LP_CLIP_BOX_BORDER : cp->ref_box;
    double ref_x = 0.0, ref_y = 0.0, ref_w = 0.0, ref_h = 0.0;
    lp_clip_resolve_ref_box(box, m, &ref_x, &ref_y, &ref_w, &ref_h);
    ref_x += offset_x;
    ref_y += offset_y;

    bool ok = true;
    switch (cp->shape) {
        case LP_CLIP_SHAPE_BOX: {
            double bw = (isfinite(m->box_w) && m->box_w > 0.0) ? m->box_w : 0.0;
            double bh = (isfinite(m->box_h) && m->box_h > 0.0) ? m->box_h : 0.0;
            double orx[4], ory[4];
            for (int i = 0; i < 4; i++) {
                double r = (isfinite(m->radii[i]) && m->radii[i] > 0.0) ? m->radii[i] : 0.0;
                orx[i] = r;
                ory[i] = r;
            }
            lp_clip_normalize_radii(bw, bh, orx, ory);
            double rx[4] = { orx[0], orx[1], orx[2], orx[3] };
            double ry[4] = { ory[0], ory[1], ory[2], ory[3] };
            double bt = fmax(0.0, isfinite(m->border_top) ? m->border_top : 0.0);
            double br = fmax(0.0, isfinite(m->border_right) ? m->border_right : 0.0);
            double bb = fmax(0.0, isfinite(m->border_bottom) ? m->border_bottom : 0.0);
            double bl = fmax(0.0, isfinite(m->border_left) ? m->border_left : 0.0);
            double pt = fmax(0.0, isfinite(m->padding_top) ? m->padding_top : 0.0);
            double pr = fmax(0.0, isfinite(m->padding_right) ? m->padding_right : 0.0);
            double pb = fmax(0.0, isfinite(m->padding_bottom) ? m->padding_bottom : 0.0);
            double pl = fmax(0.0, isfinite(m->padding_left) ? m->padding_left : 0.0);
            double mt = isfinite(m->margin_top) ? m->margin_top : 0.0;
            double mr = isfinite(m->margin_right) ? m->margin_right : 0.0;
            double mb = isfinite(m->margin_bottom) ? m->margin_bottom : 0.0;
            double ml = isfinite(m->margin_left) ? m->margin_left : 0.0;

            if (box == LP_CLIP_BOX_PADDING) {
                rx[0] = fmax(0.0, orx[0] - bl); ry[0] = fmax(0.0, ory[0] - bt);
                rx[1] = fmax(0.0, orx[1] - br); ry[1] = fmax(0.0, ory[1] - bt);
                rx[2] = fmax(0.0, orx[2] - br); ry[2] = fmax(0.0, ory[2] - bb);
                rx[3] = fmax(0.0, orx[3] - bl); ry[3] = fmax(0.0, ory[3] - bb);
            } else if (box == LP_CLIP_BOX_CONTENT || box == LP_CLIP_BOX_FILL) {
                rx[0] = fmax(0.0, orx[0] - bl - pl); ry[0] = fmax(0.0, ory[0] - bt - pt);
                rx[1] = fmax(0.0, orx[1] - br - pr); ry[1] = fmax(0.0, ory[1] - bt - pt);
                rx[2] = fmax(0.0, orx[2] - br - pr); ry[2] = fmax(0.0, ory[2] - bb - pb);
                rx[3] = fmax(0.0, orx[3] - bl - pl); ry[3] = fmax(0.0, ory[3] - bb - pb);
            } else if (box == LP_CLIP_BOX_MARGIN) {
                rx[0] = lp_clip_margin_radius(orx[0], ml); ry[0] = lp_clip_margin_radius(ory[0], mt);
                rx[1] = lp_clip_margin_radius(orx[1], mr); ry[1] = lp_clip_margin_radius(ory[1], mt);
                rx[2] = lp_clip_margin_radius(orx[2], mr); ry[2] = lp_clip_margin_radius(ory[2], mb);
                rx[3] = lp_clip_margin_radius(orx[3], ml); ry[3] = lp_clip_margin_radius(ory[3], mb);
            }
            ok = lp_clip_emit_rrect(out, ref_x, ref_y, ref_w, ref_h, rx, ry);
            break;
        }
        case LP_CLIP_SHAPE_INSET: {
            double t = lp_clip_len_eval(cp->rect_vals[0], ref_h);
            double r = lp_clip_len_eval(cp->rect_vals[1], ref_w);
            double b = lp_clip_len_eval(cp->rect_vals[2], ref_h);
            double l = lp_clip_len_eval(cp->rect_vals[3], ref_w);
            if (t + b > ref_h && t > 0.0 && b > 0.0) {
                double s = ref_h / (t + b);
                t *= s;
                b *= s;
            }
            if (l + r > ref_w && l > 0.0 && r > 0.0) {
                double s = ref_w / (l + r);
                l *= s;
                r *= s;
            }
            double x = ref_x + l;
            double y = ref_y + t;
            double w = ref_w - l - r;
            double h = ref_h - t - b;
            double rx[4] = {0, 0, 0, 0}, ry[4] = {0, 0, 0, 0};
            if (cp->has_round) {
                for (int i = 0; i < 4; i++) {
                    rx[i] = lp_clip_len_eval(cp->round_rx[i], ref_w);
                    ry[i] = lp_clip_len_eval(cp->round_ry[i], ref_h);
                }
            }
            ok = lp_clip_emit_rrect(out, x, y, w, h, rx, ry);
            break;
        }
        case LP_CLIP_SHAPE_RECT: {
            double t = cp->rect_vals[0].is_auto ? 0.0   : lp_clip_len_eval(cp->rect_vals[0], ref_h);
            double r = cp->rect_vals[1].is_auto ? ref_w : lp_clip_len_eval(cp->rect_vals[1], ref_w);
            double b = cp->rect_vals[2].is_auto ? ref_h : lp_clip_len_eval(cp->rect_vals[2], ref_h);
            double l = cp->rect_vals[3].is_auto ? 0.0   : lp_clip_len_eval(cp->rect_vals[3], ref_w);
            if (b < t) b = t;
            if (r < l) r = l;
            double rx[4] = {0, 0, 0, 0}, ry[4] = {0, 0, 0, 0};
            if (cp->has_round) {
                for (int i = 0; i < 4; i++) {
                    rx[i] = lp_clip_len_eval(cp->round_rx[i], ref_w);
                    ry[i] = lp_clip_len_eval(cp->round_ry[i], ref_h);
                }
            }
            ok = lp_clip_emit_rrect(out, ref_x + l, ref_y + t, r - l, b - t, rx, ry);
            break;
        }
        case LP_CLIP_SHAPE_XYWH: {
            double x = ref_x + lp_clip_len_eval(cp->rect_vals[0], ref_w);
            double y = ref_y + lp_clip_len_eval(cp->rect_vals[1], ref_h);
            double w = lp_clip_len_eval(cp->rect_vals[2], ref_w);
            double h = lp_clip_len_eval(cp->rect_vals[3], ref_h);
            if (w < 0.0) w = 0.0;
            if (h < 0.0) h = 0.0;
            double rx[4] = {0, 0, 0, 0}, ry[4] = {0, 0, 0, 0};
            if (cp->has_round) {
                for (int i = 0; i < 4; i++) {
                    rx[i] = lp_clip_len_eval(cp->round_rx[i], ref_w);
                    ry[i] = lp_clip_len_eval(cp->round_ry[i], ref_h);
                }
            }
            ok = lp_clip_emit_rrect(out, x, y, w, h, rx, ry);
            break;
        }
        case LP_CLIP_SHAPE_CIRCLE: {
            double cx = 0.0, cy = 0.0;
            lp_clip_resolve_pos(&cp->center, ref_x, ref_y, ref_w, ref_h, &cx, &cy);
            double dl = fabs(cx - ref_x);
            double dr = fabs((ref_x + ref_w) - cx);
            double dt = fabs(cy - ref_y);
            double db = fabs((ref_y + ref_h) - cy);
            double r = 0.0;
            if (cp->radius_x.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
                r = fmin(fmin(dl, dr), fmin(dt, db));
            } else if (cp->radius_x.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
                r = fmax(fmax(dl, dr), fmax(dt, db));
            } else {
                double basis = sqrt((ref_w * ref_w + ref_h * ref_h) * 0.5);
                double px = isfinite((double)cp->radius_x.px) ? (double)cp->radius_x.px : 0.0;
                double pct = isfinite((double)cp->radius_x.pct) ? (double)cp->radius_x.pct : 0.0;
                r = px + (pct / 100.0) * basis;
            }
            ok = lp_clip_emit_ellipse(out, cx, cy, r, r);
            break;
        }
        case LP_CLIP_SHAPE_ELLIPSE: {
            double cx = 0.0, cy = 0.0;
            lp_clip_resolve_pos(&cp->center, ref_x, ref_y, ref_w, ref_h, &cx, &cy);
            double dl = fabs(cx - ref_x);
            double dr = fabs((ref_x + ref_w) - cx);
            double dt = fabs(cy - ref_y);
            double db = fabs((ref_y + ref_h) - cy);
            double rx = 0.0, ry = 0.0;
            if (cp->radius_x.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
                rx = fmin(dl, dr);
            } else if (cp->radius_x.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
                rx = fmax(dl, dr);
            } else {
                double px = isfinite((double)cp->radius_x.px) ? (double)cp->radius_x.px : 0.0;
                double pct = isfinite((double)cp->radius_x.pct) ? (double)cp->radius_x.pct : 0.0;
                rx = px + (pct / 100.0) * ref_w;
            }
            if (cp->radius_y.kind == LP_CLIP_RADIUS_CLOSEST_SIDE) {
                ry = fmin(dt, db);
            } else if (cp->radius_y.kind == LP_CLIP_RADIUS_FARTHEST_SIDE) {
                ry = fmax(dt, db);
            } else {
                double px = isfinite((double)cp->radius_y.px) ? (double)cp->radius_y.px : 0.0;
                double pct = isfinite((double)cp->radius_y.pct) ? (double)cp->radius_y.pct : 0.0;
                ry = px + (pct / 100.0) * ref_h;
            }
            ok = lp_clip_emit_ellipse(out, cx, cy, rx, ry);
            break;
        }
        case LP_CLIP_SHAPE_POLYGON: {
            if (!cp->points || cp->point_count == 0) break;
            for (uint16_t i = 0; i < cp->point_count; i++) {
                double px = ref_x + lp_clip_len_eval(cp->points[i].x, ref_w);
                double py = ref_y + lp_clip_len_eval(cp->points[i].y, ref_h);
                if (i == 0) ok = lp_clip_emit_move(out, px, py);
                else        ok = lp_clip_emit_line(out, px, py);
                if (!ok) break;
            }
            if (ok && cp->point_count >= 1) ok = lp_clip_emit_close(out);
            break;
        }
        case LP_CLIP_SHAPE_PATH: {
            if (!cp->path_d || !cp->path_d[0]) break; /* empty path => 0 cmds => clips all */
            LpSvgPath sp;
            lp_svg_path_init(&sp);
            (void)lp_svg_parse_path(cp->path_d, &sp);
            for (size_t i = 0; i < sp.count; i++) {
                const LpSvgSeg *s = &sp.segs[i];
                switch (s->kind) {
                    case LP_SVG_MOVE:
                        ok = lp_clip_emit_move(out, ref_x + (double)s->x, ref_y + (double)s->y);
                        break;
                    case LP_SVG_LINE:
                        ok = lp_clip_emit_line(out, ref_x + (double)s->x, ref_y + (double)s->y);
                        break;
                    case LP_SVG_CUBIC:
                        ok = lp_clip_emit_cubic(out,
                                                ref_x + (double)s->x1, ref_y + (double)s->y1,
                                                ref_x + (double)s->x2, ref_y + (double)s->y2,
                                                ref_x + (double)s->x,  ref_y + (double)s->y);
                        break;
                    case LP_SVG_CLOSE:
                        ok = lp_clip_emit_close(out);
                        break;
                    default:
                        break;
                }
                if (!ok) break;
            }
            lp_svg_path_free(&sp);
            break;
        }
        case LP_CLIP_SHAPE_URL: {
            const LpClipSvgDef *def = cp->svg_def;
            if (!def || !def->resolved) {
                /* Unresolved url(#missing) => no clipping (full border box). */
                ok = lp_clip_emit_rrect(out, offset_x, offset_y, m->box_w, m->box_h, NULL, NULL);
                break;
            }
            out->fill_rule = def->fill_rule;
            if (!def->cmds || def->cmd_count == 0) {
                /* Resolved empty <clipPath> => 0 cmds => clips everything out. */
                break;
            }
            const double *tm = def->transform;
            double sx = def->object_bbox ? m->box_w : 1.0;
            double sy = def->object_bbox ? m->box_h : 1.0;
            for (size_t i = 0; i < def->cmd_count; i++) {
                const LpClipCmd *c = &def->cmds[i];
                switch (c->kind) {
                    case LP_CLIP_CMD_MOVE_TO: {
                        double tx = tm[0] * c->x + tm[2] * c->y + tm[4];
                        double ty = tm[1] * c->x + tm[3] * c->y + tm[5];
                        ok = lp_clip_emit_move(out, offset_x + tx * sx, offset_y + ty * sy);
                        break;
                    }
                    case LP_CLIP_CMD_LINE_TO: {
                        double tx = tm[0] * c->x + tm[2] * c->y + tm[4];
                        double ty = tm[1] * c->x + tm[3] * c->y + tm[5];
                        ok = lp_clip_emit_line(out, offset_x + tx * sx, offset_y + ty * sy);
                        break;
                    }
                    case LP_CLIP_CMD_CUBIC_TO: {
                        double t1x = tm[0] * c->x1 + tm[2] * c->y1 + tm[4];
                        double t1y = tm[1] * c->x1 + tm[3] * c->y1 + tm[5];
                        double t2x = tm[0] * c->x2 + tm[2] * c->y2 + tm[4];
                        double t2y = tm[1] * c->x2 + tm[3] * c->y2 + tm[5];
                        double tx  = tm[0] * c->x  + tm[2] * c->y  + tm[4];
                        double ty  = tm[1] * c->x  + tm[3] * c->y  + tm[5];
                        ok = lp_clip_emit_cubic(out,
                                                offset_x + t1x * sx, offset_y + t1y * sy,
                                                offset_x + t2x * sx, offset_y + t2y * sy,
                                                offset_x + tx  * sx, offset_y + ty  * sy);
                        break;
                    }
                    case LP_CLIP_CMD_CLOSE:
                        ok = lp_clip_emit_close(out);
                        break;
                    default:
                        break;
                }
                if (!ok) break;
            }
            break;
        }
        default:
            ok = false;
            break;
    }

    if (!ok) {
        lp_clip_path_cmd_list_free(out);
        return false;
    }
    return true;
}

static void lp_clip_transform_cmd_range(LpClipCmdList *out, size_t start, const double mat[6]) {
    if (!out || !mat) return;
    if (fabs(mat[0] - 1.0) < 1e-12 && fabs(mat[1]) < 1e-12 &&
        fabs(mat[2]) < 1e-12 && fabs(mat[3] - 1.0) < 1e-12 &&
        fabs(mat[4]) < 1e-12 && fabs(mat[5]) < 1e-12) {
        return;
    }
    for (size_t i = start; i < out->count; i++) {
        LpClipCmd *c = &out->cmds[i];
        if (c->kind == LP_CLIP_CMD_MOVE_TO || c->kind == LP_CLIP_CMD_LINE_TO) {
            double nx = mat[0] * c->x + mat[2] * c->y + mat[4];
            double ny = mat[1] * c->x + mat[3] * c->y + mat[5];
            c->x = nx; c->y = ny;
        } else if (c->kind == LP_CLIP_CMD_CUBIC_TO) {
            double n1x = mat[0] * c->x1 + mat[2] * c->y1 + mat[4];
            double n1y = mat[1] * c->x1 + mat[3] * c->y1 + mat[5];
            double n2x = mat[0] * c->x2 + mat[2] * c->y2 + mat[4];
            double n2y = mat[1] * c->x2 + mat[3] * c->y2 + mat[5];
            double nx  = mat[0] * c->x  + mat[2] * c->y  + mat[4];
            double ny  = mat[1] * c->x  + mat[3] * c->y  + mat[5];
            c->x1 = n1x; c->y1 = n1y;
            c->x2 = n2x; c->y2 = n2y;
            c->x  = nx;  c->y  = ny;
        }
    }
}

bool lp_clip_cmd_list_append_rect(LpClipCmdList *out, double x, double y, double w, double h,
                                  double rx, double ry, const double mat[6]) {
    if (!out || !(w > 0.0 && h > 0.0)) return true;
    size_t start = out->count;
    double rxa[4] = { rx, rx, rx, rx };
    double rya[4] = { ry, ry, ry, ry };
    if (!lp_clip_emit_rrect(out, x, y, w, h, rxa, rya)) return false;
    lp_clip_transform_cmd_range(out, start, mat);
    return true;
}

bool lp_clip_cmd_list_append_ellipse(LpClipCmdList *out, double cx, double cy, double rx, double ry,
                                     const double mat[6]) {
    if (!out || !(rx > 0.0 && ry > 0.0)) return true;
    size_t start = out->count;
    if (!lp_clip_emit_ellipse(out, cx, cy, rx, ry)) return false;
    lp_clip_transform_cmd_range(out, start, mat);
    return true;
}

bool lp_clip_cmd_list_append_polygon(LpClipCmdList *out, const double *xy, size_t pair_count,
                                     bool closed, const double mat[6]) {
    if (!out || !xy || pair_count < 2) return true;
    size_t start = out->count;
    for (size_t i = 0; i < pair_count; i++) {
        double px = xy[i * 2];
        double py = xy[i * 2 + 1];
        bool ok = (i == 0) ? lp_clip_emit_move(out, px, py) : lp_clip_emit_line(out, px, py);
        if (!ok) return false;
    }
    if (closed && !lp_clip_emit_close(out)) return false;
    lp_clip_transform_cmd_range(out, start, mat);
    return true;
}

bool lp_clip_cmd_list_append_svg_path_d(LpClipCmdList *out, const char *d, const double mat[6]) {
    if (!out || !d || !*d) return true;
    size_t start = out->count;
    LpSvgPath sp;
    lp_svg_path_init(&sp);
    (void)lp_svg_parse_path(d, &sp);
    bool ok = true;
    for (size_t i = 0; i < sp.count && ok; i++) {
        const LpSvgSeg *s = &sp.segs[i];
        switch (s->kind) {
            case LP_SVG_MOVE:  ok = lp_clip_emit_move(out, (double)s->x, (double)s->y); break;
            case LP_SVG_LINE:  ok = lp_clip_emit_line(out, (double)s->x, (double)s->y); break;
            case LP_SVG_CUBIC: ok = lp_clip_emit_cubic(out, (double)s->x1, (double)s->y1,
                                                       (double)s->x2, (double)s->y2,
                                                       (double)s->x,  (double)s->y); break;
            case LP_SVG_CLOSE: ok = lp_clip_emit_close(out); break;
            default: break;
        }
    }
    lp_svg_path_free(&sp);
    if (!ok) return false;
    lp_clip_transform_cmd_range(out, start, mat);
    return true;
}

/* Winding-number contribution of directed line segment (ax, ay) -> (bx, by) for
 * horizontal ray +x from test point (px, py). Standard Dan Sunday winding test. */
static int lp_clip_seg_winding(double ax, double ay, double bx, double by, double px, double py) {
    if (ay <= py) {
        if (by > py) {
            double cross = (bx - ax) * (py - ay) - (px - ax) * (by - ay);
            if (cross > 0.0) return 1;
        }
    } else {
        if (by <= py) {
            double cross = (bx - ax) * (py - ay) - (px - ax) * (by - ay);
            if (cross < 0.0) return -1;
        }
    }
    return 0;
}

static int lp_clip_cubic_winding(double x0, double y0, double x1, double y1,
                                 double x2, double y2, double x3, double y3,
                                 double px, double py, int depth) {
    /* Fast vertical bounding-box rejection */
    double min_y = fmin(fmin(y0, y1), fmin(y2, y3));
    double max_y = fmax(fmax(y0, y1), fmax(y2, y3));
    if (py < min_y || py > max_y) return 0;
    /* Flatness check: distance of control points to chord */
    double dx = x3 - x0, dy = y3 - y0;
    double len2 = dx * dx + dy * dy;
    double d1, d2;
    if (len2 < 1e-12) {
        d1 = hypot(x1 - x0, y1 - y0);
        d2 = hypot(x2 - x0, y2 - y0);
    } else {
        double inv = 1.0 / sqrt(len2);
        d1 = fabs((x1 - x0) * dy - (y1 - y0) * dx) * inv;
        d2 = fabs((x2 - x0) * dy - (y2 - y0) * dx) * inv;
    }
    if (depth >= 6 || (d1 <= 0.25 && d2 <= 0.25)) {
        return lp_clip_seg_winding(x0, y0, x3, y3, px, py);
    }
    /* De Casteljau split at t = 0.5 */
    double x01 = 0.5 * (x0 + x1), y01 = 0.5 * (y0 + y1);
    double x12 = 0.5 * (x1 + x2), y12 = 0.5 * (y1 + y2);
    double x23 = 0.5 * (x2 + x3), y23 = 0.5 * (y2 + y3);
    double x012 = 0.5 * (x01 + x12), y012 = 0.5 * (y01 + y12);
    double x123 = 0.5 * (x12 + x23), y123 = 0.5 * (y12 + y23);
    double xm = 0.5 * (x012 + x123), ym = 0.5 * (y012 + y123);
    return lp_clip_cubic_winding(x0, y0, x01, y01, x012, y012, xm, ym, px, py, depth + 1) +
           lp_clip_cubic_winding(xm, ym, x123, y123, x23, y23, x3, y3, px, py, depth + 1);
}

bool lp_clip_path_hit_test(const LpClipPath *cp, const LpClipMetrics *m,
                           double x, double y) {
    if (!cp || !cp->active || cp->shape == LP_CLIP_SHAPE_NONE) return true;
    if (!m || !isfinite(x) || !isfinite(y)) return false;

    LpClipCmdList list;
    if (!lp_clip_path_build_commands(cp, m, 0.0, 0.0, &list)) return false;
    if (list.count == 0) {
        lp_clip_path_cmd_list_free(&list);
        return false;
    }

    int winding = 0;
    double cx = 0.0, cy = 0.0, sx = 0.0, sy = 0.0;
    bool open = false;
    for (size_t i = 0; i < list.count; i++) {
        const LpClipCmd *c = &list.cmds[i];
        switch (c->kind) {
            case LP_CLIP_CMD_MOVE_TO:
                if (open && (cx != sx || cy != sy)) {
                    winding += lp_clip_seg_winding(cx, cy, sx, sy, x, y);
                }
                cx = sx = c->x;
                cy = sy = c->y;
                open = true;
                break;
            case LP_CLIP_CMD_LINE_TO:
                if (open) {
                    winding += lp_clip_seg_winding(cx, cy, c->x, c->y, x, y);
                    cx = c->x;
                    cy = c->y;
                }
                break;
            case LP_CLIP_CMD_CUBIC_TO:
                if (open) {
                    winding += lp_clip_cubic_winding(cx, cy, c->x1, c->y1, c->x2, c->y2, c->x, c->y, x, y, 0);
                    cx = c->x;
                    cy = c->y;
                }
                break;
            case LP_CLIP_CMD_CLOSE:
                if (open && (cx != sx || cy != sy)) {
                    winding += lp_clip_seg_winding(cx, cy, sx, sy, x, y);
                }
                cx = sx;
                cy = sy;
                open = false;
                break;
        }
    }
    if (open && (cx != sx || cy != sy)) {
        winding += lp_clip_seg_winding(cx, cy, sx, sy, x, y);
    }

    LpClipFillRule rule = list.fill_rule;
    lp_clip_path_cmd_list_free(&list);
    if (rule == LP_CLIP_FILL_EVENODD) return (winding & 1) != 0;
    return winding != 0;
}

#endif /* LP_CLIP_PATH_NATIVE_IMPL_H */
