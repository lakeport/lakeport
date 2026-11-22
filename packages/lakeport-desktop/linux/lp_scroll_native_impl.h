#ifndef LAKEPORT_SCROLL_NATIVE_IMPL_H
#define LAKEPORT_SCROLL_NATIVE_IMPL_H

/*
 * Shared pure-C11 implementation of CSS Scrollbars 1, Overflow 4 scrollbar-gutter,
 * and Scroll Snap 1 1D selection helpers. Included by lp_native_pure.c.
 */

#include "lp_scroll_native.h"
#include <math.h>
#include <string.h>

static bool lp_sb_is_scroll_container_axis(uint8_t ov) {
    return ov == LP_SB_OV_HIDDEN || ov == LP_SB_OV_SCROLL || ov == LP_SB_OV_AUTO;
}

float lp_scrollbar_thickness(uint8_t sb_width) {
    if (sb_width == LP_SB_WIDTH_NONE) return 0.0f;
    if (sb_width == LP_SB_WIDTH_THIN) return 10.0f;
    return 15.0f;
}

void lp_scrollbar_reserved_gutters(uint8_t used_ox,
                                   uint8_t used_oy,
                                   bool is_rtl,
                                   uint8_t sb_width,
                                   uint8_t sb_gutter,
                                   bool sb_color_set,
                                   bool overflowing_x,
                                   bool overflowing_y,
                                   float *out_left,
                                   float *out_right,
                                   float *out_bottom) {
    float gl = 0.0f, gr = 0.0f, gb = 0.0f;
    float t = lp_scrollbar_thickness(sb_width);
    if (t > 0.0f) {
        bool is_sc = lp_sb_is_scroll_container_axis(used_ox) || lp_sb_is_scroll_container_axis(used_oy);
        bool classic_styled = sb_color_set || (sb_width == LP_SB_WIDTH_THIN);

        /* CSS Overflow 4 §10: scrollbar-gutter: stable [both-edges] applies on inline edges
         * of any scroll container (overflow: auto | scroll | hidden), even without overflow. */
        if (is_sc && sb_gutter != LP_SB_GUTTER_AUTO) {
            if (sb_gutter == LP_SB_GUTTER_STABLE_BOTH) {
                gl = t;
                gr = t;
            } else {
                if (is_rtl) gl = t;
                else gr = t;
            }
        }

        /* Explicit classic scrollbar styling (scrollbar-color or scrollbar-width: thin)
         * reserves classic scrollbar track space when the axis scrollbar is active. */
        if (classic_styled) {
            bool active_v = (used_oy == LP_SB_OV_SCROLL) || (used_oy == LP_SB_OV_AUTO && overflowing_y);
            bool active_h = (used_ox == LP_SB_OV_SCROLL) || (used_ox == LP_SB_OV_AUTO && overflowing_x);
            if (active_v) {
                if (is_rtl) { if (gl < t) gl = t; }
                else        { if (gr < t) gr = t; }
            }
            if (active_h) {
                gb = t;
            }
        }
    }
    if (out_left)   *out_left = gl;
    if (out_right)  *out_right = gr;
    if (out_bottom) *out_bottom = gb;
}

bool lp_scrollbar_compute_geometry(float box_w,
                                   float box_h,
                                   float border_left,
                                   float border_top,
                                   float border_right,
                                   float border_bottom,
                                   float scroll_w,
                                   float scroll_h,
                                   float scroll_off_x,
                                   float scroll_off_y,
                                   uint8_t used_ox,
                                   uint8_t used_oy,
                                   bool is_rtl,
                                   uint8_t sb_width,
                                   uint8_t sb_gutter,
                                   bool sb_color_set,
                                   uint32_t sb_thumb_argb,
                                   uint32_t sb_track_argb,
                                   bool dark_scheme,
                                   LpScrollbarGeom *out) {
    if (!out) return false;
    memset(out, 0, sizeof(*out));

    float t = lp_scrollbar_thickness(sb_width);
    if (t <= 0.0f) return false;

    bool styled = sb_color_set || (sb_width == LP_SB_WIDTH_THIN) || (sb_gutter != LP_SB_GUTTER_AUTO);
    if (!styled) return false;

    float px = border_left;
    float py = border_top;
    float pw = fmaxf(0.0f, box_w - border_left - border_right);
    float ph = fmaxf(0.0f, box_h - border_top - border_bottom);
    if (pw < t || ph < t) return false;

    /* Determine active vertical and horizontal scrollbars (2-step mutual check). */
    bool has_v = (used_oy == LP_SB_OV_SCROLL) || (used_oy == LP_SB_OV_AUTO && scroll_h > ph + 0.5f);
    float eff_w = pw - (has_v ? t : 0.0f);
    bool has_h = (used_ox == LP_SB_OV_SCROLL) || (used_ox == LP_SB_OV_AUTO && scroll_w > eff_w + 0.5f);
    if (has_h && !has_v && used_oy == LP_SB_OV_AUTO && scroll_h > (ph - t) + 0.5f) {
        has_v = true;
    }

    if (!has_v && !has_h) return false;

    out->has_v = has_v;
    out->has_h = has_h;
    out->has_corner = has_v && has_h;

    if (sb_color_set) {
        out->thumb_color = sb_thumb_argb;
        out->track_color = sb_track_argb;
    } else if (dark_scheme) {
        out->track_color = 0xFF1E293Bu;
        out->thumb_color = 0xFF64748Bu;
    } else {
        out->track_color = 0xFFF1F5F9u;
        out->thumb_color = 0xFF94A3B8u;
    }

    float inset = (t >= 14.0f) ? 3.0f : 2.0f;

    if (has_v) {
        float vx = is_rtl ? px : (px + pw - t);
        float vh = fmaxf(0.0f, ph - (has_h ? t : 0.0f));
        out->v_track.x = vx;
        out->v_track.y = py;
        out->v_track.w = t;
        out->v_track.h = vh;

        float client_h = fmaxf(1.0f, vh);
        float max_sy = fmaxf(0.0f, scroll_h - client_h);
        float travel = fmaxf(0.0f, vh - 2.0f * inset);
        if (max_sy > 0.5f && travel > 1.0f) {
            float ratio = fminf(1.0f, client_h / fmaxf(client_h, scroll_h));
            float min_thumb = fminf(24.0f, travel);
            float thumb_h = fminf(travel, fmaxf(min_thumb, travel * ratio));
            float frac = fminf(1.0f, fmaxf(0.0f, scroll_off_y / max_sy));
            float tw = fmaxf(1.0f, t - 2.0f * inset);
            out->v_thumb.x = vx + inset;
            out->v_thumb.y = py + inset + frac * (travel - thumb_h);
            out->v_thumb.w = tw;
            out->v_thumb.h = thumb_h;
            out->v_thumb_radius = tw * 0.5f;
        }
    }

    if (has_h) {
        float hx = (has_v && is_rtl) ? (px + t) : px;
        float hw = fmaxf(0.0f, pw - (has_v ? t : 0.0f));
        float hy = py + ph - t;
        out->h_track.x = hx;
        out->h_track.y = hy;
        out->h_track.w = hw;
        out->h_track.h = t;

        float client_w = fmaxf(1.0f, hw);
        float max_sx = fmaxf(0.0f, scroll_w - client_w);
        float travel = fmaxf(0.0f, hw - 2.0f * inset);
        if (max_sx > 0.5f && travel > 1.0f) {
            float ratio = fminf(1.0f, client_w / fmaxf(client_w, scroll_w));
            float min_thumb = fminf(24.0f, travel);
            float thumb_w = fminf(travel, fmaxf(min_thumb, travel * ratio));
            float frac = fminf(1.0f, fmaxf(0.0f, scroll_off_x / max_sx));
            float th = fmaxf(1.0f, t - 2.0f * inset);
            out->h_thumb.x = hx + inset + frac * (travel - thumb_w);
            out->h_thumb.y = hy + inset;
            out->h_thumb.w = thumb_w;
            out->h_thumb.h = th;
            out->h_thumb_radius = th * 0.5f;
        }
    }

    if (out->has_corner) {
        out->corner.x = is_rtl ? px : (px + pw - t);
        out->corner.y = py + ph - t;
        out->corner.w = t;
        out->corner.h = t;
    }

    return true;
}

bool lp_scroll_snap_pick_1d(const LpSnapPoint1D *points,
                            size_t count,
                            float current_pos,
                            float target_pos,
                            float snapport_size,
                            bool mandatory,
                            float *out_pos) {
    if (!points || count == 0 || !out_pos) return false;
    float dir = target_pos - current_pos;
    float eps = 0.5f;

    /* CSS Scroll Snap 1 §6.3: scroll-snap-stop: always prevents skipping past
     * any 'always' snap point strictly along the scroll travel interval (current, target]. */
    if (fabsf(dir) > eps) {
        bool found_stop = false;
        float best_stop = 0.0f;
        float best_stop_dist = 0.0f;
        for (size_t i = 0; i < count; i++) {
            if (!points[i].stop_always) continue;
            float p = points[i].pos;
            if (dir > 0.0f) {
                if (p > current_pos + eps && p <= target_pos + eps) {
                    float d = p - current_pos;
                    if (!found_stop || d < best_stop_dist) {
                        found_stop = true;
                        best_stop = p;
                        best_stop_dist = d;
                    }
                }
            } else {
                if (p < current_pos - eps && p >= target_pos - eps) {
                    float d = current_pos - p;
                    if (!found_stop || d < best_stop_dist) {
                        found_stop = true;
                        best_stop = p;
                        best_stop_dist = d;
                    }
                }
            }
        }
        if (found_stop) {
            *out_pos = best_stop;
            return true;
        }
    }

    /* Find nearest snap position to target_pos. */
    float best_pos = points[0].pos;
    float best_dist = fabsf(points[0].pos - target_pos);
    for (size_t i = 1; i < count; i++) {
        float d = fabsf(points[i].pos - target_pos);
        if (d < best_dist - 1e-4f) {
            best_dist = d;
            best_pos = points[i].pos;
        }
    }

    if (mandatory) {
        *out_pos = best_pos;
        return true;
    }

    /* Proximity threshold: min(200px, 30% of snapport size) (Chromium/WebKit parity). */
    float thresh = fminf(200.0f, fmaxf(0.0f, snapport_size) * 0.30f);
    if (best_dist <= thresh + 1e-4f) {
        *out_pos = best_pos;
        return true;
    }
    return false;
}

#endif /* LAKEPORT_SCROLL_NATIVE_IMPL_H */
