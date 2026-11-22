#ifndef LAKEPORT_SCROLL_NATIVE_H
#define LAKEPORT_SCROLL_NATIVE_H

/*
 * Lakeport Native CSS Scrollbars, Scroll Snap & Overscroll Pure C11 Helpers (M7d)
 *
 * Zero platform dependencies — shared identically by Linux GTK/Cairo,
 * Windows Direct2D, Apple CoreGraphics (SwiftPM), and Android Skia/JNI.
 */

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Overflow values matching LpOverflow in lpcss_native.h */
#define LP_SB_OV_VISIBLE 0u
#define LP_SB_OV_HIDDEN  1u
#define LP_SB_OV_AUTO    2u
#define LP_SB_OV_SCROLL  3u
#define LP_SB_OV_CLIP    4u

/* scrollbar-width values matching LpScrollbarWidth */
#define LP_SB_WIDTH_AUTO 0u
#define LP_SB_WIDTH_THIN 1u
#define LP_SB_WIDTH_NONE 2u

/* scrollbar-gutter values matching LpScrollbarGutter */
#define LP_SB_GUTTER_AUTO        0u
#define LP_SB_GUTTER_STABLE      1u
#define LP_SB_GUTTER_STABLE_BOTH 2u

/* scroll-snap-align values matching LpScrollSnapAlign */
#define LP_SB_SNAP_ALIGN_NONE   0u
#define LP_SB_SNAP_ALIGN_START  1u
#define LP_SB_SNAP_ALIGN_END    2u
#define LP_SB_SNAP_ALIGN_CENTER 3u

typedef struct {
    float x;
    float y;
    float w;
    float h;
} LpScrollRect;

typedef struct {
    bool         has_v;
    bool         has_h;
    bool         has_corner;
    LpScrollRect v_track;
    LpScrollRect v_thumb;
    float        v_thumb_radius;
    LpScrollRect h_track;
    LpScrollRect h_thumb;
    float        h_thumb_radius;
    LpScrollRect corner;
    uint32_t     track_color; /* 0xAARRGGBB */
    uint32_t     thumb_color; /* 0xAARRGGBB */
} LpScrollbarGeom;

/* Classic scrollbar track thickness in CSS px (Chrome 156 parity: auto=15, thin=10, none=0). */
float lp_scrollbar_thickness(uint8_t sb_width);

/*
 * Computes reserved inline-start/inline-end/block-end scrollbar gutters for layout.
 * - Preserves 0px overlay scrollbars when scrollbar-gutter:auto, scrollbar-width:auto,
 *   and scrollbar-color:auto (zero regression on unmodified layouts).
 * - Reserves exact CSS Overflow 4 §10 stable gutters (15px auto / 10px thin / 0px none)
 *   for scrollbar-gutter:stable[ both-edges] on any scroll container (auto/scroll/hidden).
 * - Reserves classic scrollbar gutters when author sets scrollbar-color or scrollbar-width:thin
 *   on an active scroll axis (overflow:scroll, or overflow:auto when overflowing_* is true).
 */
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
                                   float *out_bottom);

/*
 * Computes exact scrollbar track, pill thumb, and corner geometry in box-local CSS px.
 * Returns true if at least one scrollbar track should be painted.
 */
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
                                   LpScrollbarGeom *out);

typedef struct {
    float pos;        /* clamped scroll offset for this candidate along the axis */
    bool  stop_always;
} LpSnapPoint1D;

/*
 * Pure 1D CSS Scroll Snap Level 1 candidate selection.
 * Given candidate snap positions along one axis, current offset, intended target offset,
 * snapport size, and mandatory vs proximity strictness, picks the winning snapped offset.
 * Respects scroll-snap-stop: always between current and target along travel direction.
 * Returns true if snapping applied (wrote *out_pos), false if target remains unsnapped.
 */
bool lp_scroll_snap_pick_1d(const LpSnapPoint1D *points,
                            size_t count,
                            float current_pos,
                            float target_pos,
                            float snapport_size,
                            bool mandatory,
                            float *out_pos);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_SCROLL_NATIVE_H */
