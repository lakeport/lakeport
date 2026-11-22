#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../../../../packages/lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    if (!buf) { fclose(f); return NULL; }
    size_t got = fread(buf, 1, (size_t)n, f);
    fclose(f);
    if (got != (size_t)n) { free(buf); return NULL; }
    *out_len = (size_t)n;
    return buf;
}

static bool feq(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static void run_pure_helper_tests(void) {
    assert(feq(lp_scrollbar_thickness(LP_SB_WIDTH_AUTO), 15.0f, 0.01f));
    assert(feq(lp_scrollbar_thickness(LP_SB_WIDTH_THIN), 10.0f, 0.01f));
    assert(feq(lp_scrollbar_thickness(LP_SB_WIDTH_NONE), 0.0f, 0.01f));

    /* Backwards-compatible default (all auto) reserves 0px */
    float gl = -1, gr = -1, gb = -1;
    lp_scrollbar_reserved_gutters(LP_SB_OV_SCROLL, LP_SB_OV_SCROLL, false,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_AUTO, false, true, true,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 0.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    /* scrollbar-gutter: stable reserves 15px on inline-end (right LTR, left RTL) even without overflow */
    lp_scrollbar_reserved_gutters(LP_SB_OV_AUTO, LP_SB_OV_AUTO, false,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_STABLE, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 15.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    lp_scrollbar_reserved_gutters(LP_SB_OV_AUTO, LP_SB_OV_AUTO, true,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_STABLE, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 15.0f, 0.01f) && feq(gr, 0.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    /* stable both-edges reserves 15px on both left and right */
    lp_scrollbar_reserved_gutters(LP_SB_OV_AUTO, LP_SB_OV_AUTO, false,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_STABLE_BOTH, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 15.0f, 0.01f) && feq(gr, 15.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    /* thin + stable reserves 10px; none + stable reserves 0px */
    lp_scrollbar_reserved_gutters(LP_SB_OV_HIDDEN, LP_SB_OV_HIDDEN, false,
                                  LP_SB_WIDTH_THIN, LP_SB_GUTTER_STABLE, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 10.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    lp_scrollbar_reserved_gutters(LP_SB_OV_SCROLL, LP_SB_OV_SCROLL, false,
                                  LP_SB_WIDTH_NONE, LP_SB_GUTTER_STABLE_BOTH, true, true, true,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 0.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    /* overflow: visible and clip NEVER reserve stable gutter */
    lp_scrollbar_reserved_gutters(LP_SB_OV_VISIBLE, LP_SB_OV_VISIBLE, false,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_STABLE, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 0.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    lp_scrollbar_reserved_gutters(LP_SB_OV_CLIP, LP_SB_OV_CLIP, false,
                                  LP_SB_WIDTH_AUTO, LP_SB_GUTTER_STABLE, false, false, false,
                                  &gl, &gr, &gb);
    assert(feq(gl, 0.0f, 0.01f) && feq(gr, 0.0f, 0.01f) && feq(gb, 0.0f, 0.01f));

    /* Geometry: vertical + horizontal + corner */
    LpScrollbarGeom g;
    assert(lp_scrollbar_compute_geometry(200, 100, 2, 2, 2, 2, 400, 300, 0, 0,
                                         LP_SB_OV_SCROLL, LP_SB_OV_SCROLL, false,
                                         LP_SB_WIDTH_AUTO, LP_SB_GUTTER_AUTO, true,
                                         0xFF1D4ED8u, 0xFFE2E8F0u, false, &g));
    assert(g.has_v && g.has_h && g.has_corner);
    assert(feq(g.v_track.x, 183.0f, 0.01f) && feq(g.v_track.w, 15.0f, 0.01f));
    assert(feq(g.v_track.y, 2.0f, 0.01f) && feq(g.v_track.h, 81.0f, 0.01f));
    assert(feq(g.h_track.x, 2.0f, 0.01f) && feq(g.h_track.w, 181.0f, 0.01f));
    assert(feq(g.h_track.y, 83.0f, 0.01f) && feq(g.h_track.h, 15.0f, 0.01f));
    assert(feq(g.corner.x, 183.0f, 0.01f) && feq(g.corner.y, 83.0f, 0.01f));
    assert(g.thumb_color == 0xFF1D4ED8u && g.track_color == 0xFFE2E8F0u);

    /* Pure 1D snap picker: mandatory, proximity, and scroll-snap-stop: always */
    LpSnapPoint1D pts[3] = {
        { 0.0f, false },
        { 100.0f, true },
        { 200.0f, false },
    };
    float snapped = -1.0f;
    /* Jumping from 0 -> 195 must stop at 100 because stop_always=true */
    assert(lp_scroll_snap_pick_1d(pts, 3, 0.0f, 195.0f, 100.0f, true, &snapped));
    assert(feq(snapped, 100.0f, 0.01f));
    /* Moving from 100 -> 195 now snaps to 200 */
    assert(lp_scroll_snap_pick_1d(pts, 3, 100.0f, 195.0f, 100.0f, true, &snapped));
    assert(feq(snapped, 200.0f, 0.01f));
    /* Proximity: near 200 (target 192, within 25% of 100 = 25px) snaps; far (target 150) does not */
    assert(lp_scroll_snap_pick_1d(pts, 3, 180.0f, 192.0f, 100.0f, false, &snapped));
    assert(feq(snapped, 200.0f, 0.01f));
    assert(!lp_scroll_snap_pick_1d(pts, 3, 145.0f, 150.0f, 100.0f, false, &snapped));

    printf("  [ok] pure M7d helpers (thickness, gutters, geometry, 1D snap)\n");
}

static void run_unit_cascade_and_layout_tests(LpNativeEngine *engine, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");

    /* Cascade & inheritance probes */
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "sb-parent");
    lc_add(&m, LC_CONTAINER, 11, 10, NULL, "sb-child");
    lc_add(&m, LC_CONTAINER, 12, 10, NULL, "sb-initial");
    lc_add(&m, LC_CONTAINER, 13, 1, NULL, "sb-curcolor");
    lc_add(&m, LC_CONTAINER, 14, 1, NULL, "sb-light-dark");
    lc_add(&m, LC_CONTAINER, 15, 1, NULL, "sb-invalid");
    lc_add(&m, LC_CONTAINER, 16, 1, NULL, "snap-shorthands");
    lc_add(&m, LC_CONTAINER, 17, 1, NULL, "snap-logical");
    lc_add(&m, LC_CONTAINER, 18, 1, NULL, "snap-invalid");
    lc_add(&m, LC_CONTAINER, 19, 1, NULL, "supports-probe");

    /* Scrollbar gutter layout probes */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "box-gutter-ltr");
    lc_add(&m, LC_CONTAINER, 31, 30, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 32, 1, NULL, "box-gutter-rtl");
    lc_add(&m, LC_CONTAINER, 33, 32, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 34, 1, NULL, "box-gutter-both");
    lc_add(&m, LC_CONTAINER, 35, 34, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 36, 1, NULL, "box-gutter-thin");
    lc_add(&m, LC_CONTAINER, 37, 36, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 38, 1, NULL, "box-gutter-none");
    lc_add(&m, LC_CONTAINER, 39, 38, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 40, 1, NULL, "box-gutter-hidden");
    lc_add(&m, LC_CONTAINER, 41, 40, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 42, 1, NULL, "box-gutter-visible");
    lc_add(&m, LC_CONTAINER, 43, 42, NULL, "fill-w");
    lc_add(&m, LC_CONTAINER, 44, 1, NULL, "box-gutter-clip");
    lc_add(&m, LC_CONTAINER, 45, 44, NULL, "fill-w");

    /* Exact Chrome 156 scroll-snap geometry probe (#snap 200x100, pad 10 20 30 40, target at 150,120 100x80) */
    lc_add(&m, LC_CONTAINER, 50, 1, NULL, "snap-chrome-box");
    lc_add(&m, LC_CONTAINER, 51, 50, NULL, "snap-chrome-canvas");
    lc_add(&m, LC_CONTAINER, 52, 51, NULL, "snap-chrome-target");

    /* Overscroll chaining probes: outer scrollable (0..400) containing inner scrollable */
    lc_add(&m, LC_CONTAINER, 60, 1, NULL, "os-outer-auto");
    lc_add(&m, LC_CONTAINER, 61, 60, NULL, "os-inner-auto");
    lc_add(&m, LC_CONTAINER, 62, 61, NULL, "os-tall");
    lc_add(&m, LC_CONTAINER, 63, 60, NULL, "os-tall");

    lc_add(&m, LC_CONTAINER, 70, 1, NULL, "os-outer-contain");
    lc_add(&m, LC_CONTAINER, 71, 70, NULL, "os-inner-contain");
    lc_add(&m, LC_CONTAINER, 72, 71, NULL, "os-tall");
    lc_add(&m, LC_CONTAINER, 73, 70, NULL, "os-tall");

    lc_add(&m, LC_CONTAINER, 80, 1, NULL, "os-outer-none");
    lc_add(&m, LC_CONTAINER, 81, 80, NULL, "os-inner-none");
    lc_add(&m, LC_CONTAINER, 82, 81, NULL, "os-tall");
    lc_add(&m, LC_CONTAINER, 83, 80, NULL, "os-tall");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &m,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    /* 1. Cascade + inheritance */
    const LpLayoutNode *n10 = find_node(doc, 10);
    const LpLayoutNode *n11 = find_node(doc, 11);
    const LpLayoutNode *n12 = find_node(doc, 12);
    assert(n10 && n11 && n12);
    assert(n10->style.direction_rtl == true);
    assert(n10->style.scrollbar_width == LP_SCROLLBAR_WIDTH_THIN);
    assert((n10->style.scrollbar_color_flags & LP_SB_COLOR_SET) != 0);
    assert(n10->style.scrollbar_thumb_color == 0xFF1D4ED8u);
    assert(n10->style.scrollbar_track_color == 0xFFE2E8F0u);
    assert(n10->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_STABLE_BOTH);
    assert(n10->style.overscroll_behavior_x == LP_OVERSCROLL_CONTAIN);
    assert(n10->style.overscroll_behavior_y == LP_OVERSCROLL_NONE);
    assert(n10->style.scroll_behavior == LP_SCROLL_BEHAVIOR_SMOOTH);
    assert(n10->style.scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
    assert(n10->style.scroll_snap_strictness == LP_SCROLL_SNAP_MANDATORY);

    /* Inherited: direction, scrollbar-width, scrollbar-color. Non-inherited: gutter, overscroll, behavior, snap */
    assert(n11->style.direction_rtl == true);
    assert(n11->style.scrollbar_width == LP_SCROLLBAR_WIDTH_THIN);
    assert((n11->style.scrollbar_color_flags & LP_SB_COLOR_SET) != 0);
    assert(n11->style.scrollbar_thumb_color == 0xFF1D4ED8u);
    assert(n11->style.scrollbar_track_color == 0xFFE2E8F0u);
    assert(n11->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_AUTO);
    assert(n11->style.overscroll_behavior_x == LP_OVERSCROLL_AUTO);
    assert(n11->style.overscroll_behavior_y == LP_OVERSCROLL_AUTO);
    assert(n11->style.scroll_behavior == LP_SCROLL_BEHAVIOR_AUTO);
    assert(n11->style.scroll_snap_axis == LP_SCROLL_SNAP_NONE);

    /* initial resets all */
    assert(n12->style.direction_rtl == false);
    assert(n12->style.scrollbar_width == LP_SCROLLBAR_WIDTH_AUTO);
    assert(n12->style.scrollbar_color_flags == 0);
    assert(n12->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_AUTO);

    /* currentcolor + light-dark() */
    const LpLayoutNode *n13 = find_node(doc, 13);
    assert(n13 && (n13->style.scrollbar_color_flags & LP_SB_COLOR_SET) != 0);
    assert(n13->style.scrollbar_thumb_color == 0xFFDC2626u);
    assert(n13->style.scrollbar_track_color == 0xFFF1F5F9u);

    const LpLayoutNode *n14 = find_node(doc, 14);
    assert(n14 && (n14->style.scrollbar_color_flags & LP_SB_COLOR_SET) != 0);
    assert(n14->style.scrollbar_thumb_color == 0xFF112233u);
    assert(n14->style.scrollbar_track_color == 0xFFEEEEEEu);

    /* Invalid declarations rejected atomically */
    const LpLayoutNode *n15 = find_node(doc, 15);
    assert(n15);
    assert(n15->style.scrollbar_width == LP_SCROLLBAR_WIDTH_AUTO);
    assert(n15->style.scrollbar_color_flags == 0);
    assert(n15->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_AUTO);
    assert(n15->style.overscroll_behavior_x == LP_OVERSCROLL_AUTO);
    assert(n15->style.overscroll_behavior_y == LP_OVERSCROLL_AUTO);
    assert(n15->style.scroll_behavior == LP_SCROLL_BEHAVIOR_AUTO);

    /* Snap shorthands + logical + invalid */
    const LpLayoutNode *n16 = find_node(doc, 16);
    assert(n16);
    assert(n16->style.scroll_snap_align_y == LP_SCROLL_SNAP_ALIGN_START);
    assert(n16->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_END);
    assert(n16->style.scroll_snap_stop == LP_SCROLL_SNAP_STOP_ALWAYS);
    assert(feq(n16->style.scroll_margin_top, -4.0f, 0.01f));
    assert(feq(n16->style.scroll_margin_right, 8.0f, 0.01f));
    assert(feq(n16->style.scroll_margin_bottom, 12.0f, 0.01f));
    assert(feq(n16->style.scroll_margin_left, 16.0f, 0.01f));
    assert(n16->style.scroll_padding_top.kind == LP_LEN_VALUE && feq(n16->style.scroll_padding_top.px, 10.0f, 0.01f));
    assert(n16->style.scroll_padding_right.kind == LP_LEN_VALUE && feq(n16->style.scroll_padding_right.pct, 10.0f, 0.01f));
    assert(n16->style.scroll_padding_bottom.kind == LP_LEN_AUTO);
    assert(n16->style.scroll_padding_left.kind == LP_LEN_VALUE && feq(n16->style.scroll_padding_left.px, 20.0f, 0.01f));

    const LpLayoutNode *n17 = find_node(doc, 17);
    assert(n17);
    assert(n17->style.overscroll_behavior_x == LP_OVERSCROLL_NONE);
    assert(n17->style.overscroll_behavior_y == LP_OVERSCROLL_CONTAIN);
    assert(feq(n17->style.scroll_margin_left, 6.0f, 0.01f));
    assert(feq(n17->style.scroll_margin_right, 14.0f, 0.01f));
    assert(feq(n17->style.scroll_margin_top, 3.0f, 0.01f));
    assert(feq(n17->style.scroll_margin_bottom, 9.0f, 0.01f));
    assert(feq(n17->style.scroll_padding_left.px, 5.0f, 0.01f));
    assert(feq(n17->style.scroll_padding_right.px, 15.0f, 0.01f));

    const LpLayoutNode *n18 = find_node(doc, 18);
    assert(n18);
    assert(n18->style.scroll_snap_axis == LP_SCROLL_SNAP_NONE);
    assert(n18->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_NONE);
    assert(n18->style.scroll_snap_align_y == LP_SCROLL_SNAP_ALIGN_NONE);
    assert(n18->style.scroll_snap_stop == LP_SCROLL_SNAP_STOP_NORMAL);
    assert(feq(n18->style.scroll_margin_top, 0.0f, 0.01f));
    assert(n18->style.scroll_padding_top.kind == LP_LEN_AUTO);

    /* @supports parity */
    const LpLayoutNode *n19 = find_node(doc, 19);
    assert(n19 && feq(n19->style.opacity, 0.91f, 0.01f));

    /* 2. Scrollbar gutter layout */
    const LpLayoutNode *c31 = find_node(doc, 31);
    const LpLayoutNode *c33 = find_node(doc, 33);
    const LpLayoutNode *c35 = find_node(doc, 35);
    const LpLayoutNode *c37 = find_node(doc, 37);
    const LpLayoutNode *c39 = find_node(doc, 39);
    const LpLayoutNode *c41 = find_node(doc, 41);
    const LpLayoutNode *c43 = find_node(doc, 43);
    const LpLayoutNode *c45 = find_node(doc, 45);
    assert(c31 && feq(c31->x, 0.0f, 0.1f) && feq(c31->width, 185.0f, 0.1f));
    assert(c33 && feq(c33->x, 15.0f, 0.1f) && feq(c33->width, 185.0f, 0.1f));
    assert(c35 && feq(c35->x, 15.0f, 0.1f) && feq(c35->width, 170.0f, 0.1f));
    assert(c37 && feq(c37->x, 0.0f, 0.1f) && feq(c37->width, 190.0f, 0.1f));
    assert(c39 && feq(c39->x, 0.0f, 0.1f) && feq(c39->width, 200.0f, 0.1f));
    assert(c41 && feq(c41->x, 0.0f, 0.1f) && feq(c41->width, 185.0f, 0.1f));
    assert(c43 && feq(c43->x, 0.0f, 0.1f) && feq(c43->width, 200.0f, 0.1f));
    assert(c45 && feq(c45->x, 0.0f, 0.1f) && feq(c45->width, 200.0f, 0.1f));

    /* 3. Exact Chrome 156 scroll-snap formula -> scrollX=80, scrollY=105 */
    const LpLayoutNode *snap_box = find_node(doc, 50);
    assert(snap_box);
    assert(feq(snap_box->scroll_offset_x, 80.0f, 0.1f));
    assert(feq(snap_box->scroll_offset_y, 105.0f, 0.1f));

    /* 4. Overscroll chaining (re-build with outer scrolled 20px so 60px-tall inner remains visible at outer->abs_y+0..40) */
    LpScrollState scrolls[3] = {
        { .node_id = 60, .scroll_x = 0.0f, .scroll_y = 20.0f },
        { .node_id = 70, .scroll_x = 0.0f, .scroll_y = 20.0f },
        { .node_id = 80, .scroll_x = 0.0f, .scroll_y = 20.0f },
    };
    LpNativeFrameRequest req2 = req;
    req2.host_epoch = (LpEpoch){1, 1, 2};
    req2.scrolls = scrolls;
    req2.scroll_count = 3;
    LpNativeFrame *frame2 = NULL;
    assert(lp_native_frame_build(engine, &req2, &frame2, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc2 = lp_native_frame_document(frame2);

    const LpLayoutNode *outer_auto = find_node(doc2, 60);
    const LpLayoutNode *inner_auto = find_node(doc2, 61);
    assert(outer_auto && inner_auto);
    float nx = 0.0f, ny = 0.0f;
    /* Upward scroll (dy=-10) when inner is at top (0) chains to outer_auto -> 10 */
    const LpLayoutNode *moved = lp_scroll_chain_step(doc2,
        outer_auto->abs_x + 20.0f, outer_auto->abs_y + 10.0f, 0.0f, -10.0f, &nx, &ny);
    assert(moved == outer_auto && feq(ny, 10.0f, 0.1f));
    /* Downward scroll (dy=+36) scrolls inner_auto directly -> 36 */
    moved = lp_scroll_chain_step(doc2,
        outer_auto->abs_x + 20.0f, outer_auto->abs_y + 10.0f, 0.0f, 36.0f, &nx, &ny);
    assert(moved == inner_auto && feq(ny, 36.0f, 0.1f));

    /* overscroll-behavior: contain stops chaining */
    const LpLayoutNode *outer_con = find_node(doc2, 70);
    const LpLayoutNode *inner_con = find_node(doc2, 71);
    assert(outer_con && inner_con);
    moved = lp_scroll_chain_step(doc2,
        outer_con->abs_x + 20.0f, outer_con->abs_y + 10.0f, 0.0f, -10.0f, &nx, &ny);
    assert(moved == NULL);

    /* overscroll-behavior: none stops chaining */
    const LpLayoutNode *outer_non = find_node(doc2, 80);
    const LpLayoutNode *inner_non = find_node(doc2, 81);
    assert(outer_non && inner_non);
    moved = lp_scroll_chain_step(doc2,
        outer_non->abs_x + 20.0f, outer_non->abs_y + 10.0f, 0.0f, -10.0f, &nx, &ny);
    assert(moved == NULL);

    lp_native_frame_release(frame2);
    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&m);
    printf("  [ok] cascade, inheritance, @supports, gutters, Chrome 156 snap math, overscroll chaining\n");
}

typedef struct {
    size_t m7d_diags;
    size_t unexpected_diags;
    size_t preflight_diags;
} Tw4DiagCounts;

static void tw4_diag_cb(const LpCssDiagnostic *diag, void *ud) {
    Tw4DiagCounts *c = (Tw4DiagCounts *)ud;
    const char *p = diag->property ? diag->property : "";
    if (strncmp(p, "scroll", 6) == 0 || strncmp(p, "overscroll", 10) == 0 || strcmp(p, "direction") == 0) {
        c->m7d_diags++;
        fprintf(stderr, "TW4 M7d diag: prop=%s val=%s code=%s\n",
                p, diag->value ? diag->value : "", lpcss_diagnostic_code_name(diag->code));
    } else if (strcmp(p, "-webkit-tap-highlight-color") == 0 ||
               strcmp(p, "-webkit-text-size-adjust") == 0 ||
               strcmp(p, "font-feature-settings") == 0 ||
               strcmp(p, "font-variation-settings") == 0) {
        c->preflight_diags++;
    } else {
        c->unexpected_diags++;
        fprintf(stderr, "TW4 unexpected diag: prop=%s val=%s code=%s\n",
                p, diag->value ? diag->value : "", lpcss_diagnostic_code_name(diag->code));
    }
}

static void run_tw4_tests(LpNativeEngine *engine, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) return;
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "scroll-smooth overscroll-x-contain overscroll-y-none snap-x snap-mandatory");
    lc_add(&mirror, LC_CONTAINER, 11, 1, NULL, "scroll-auto overscroll-auto snap-both snap-proximity");
    lc_add(&mirror, LC_CONTAINER, 12, 1, NULL, "snap-start snap-always scroll-m-4 scroll-p-4");
    lc_add(&mirror, LC_CONTAINER, 13, 1, NULL, "snap-center snap-normal -scroll-m-2 scroll-px-6 scroll-py-2");
    lc_add(&mirror, LC_CONTAINER, 14, 1, NULL, "snap-end scroll-mt-1 scroll-mr-2 scroll-mb-3 scroll-ml-4");
    lc_add(&mirror, LC_CONTAINER, 15, 1, NULL, "snap-align-none scroll-pt-1 scroll-pr-2 scroll-pb-3 scroll-pl-4");
    lc_add(&mirror, LC_CONTAINER, 16, 1, NULL, "[scrollbar-width:thin] [scrollbar-color:#1d4ed8_#e2e8f0] [scrollbar-gutter:stable_both-edges]");
    lc_add(&mirror, LC_CONTAINER, 17, 1, NULL, "[scrollbar-width:none] [scrollbar-gutter:stable]");
    lc_add(&mirror, LC_CONTAINER, 18, 1, NULL, "overscroll-contain snap-y");
    lc_add(&mirror, LC_CONTAINER, 19, 1, NULL, "overscroll-none snap-none");

    Tw4DiagCounts diag_counts = {0, 0, 0};
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 3},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = tw4_diag_cb, .context = &diag_counts },
    };
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport report = {0};
    assert(lp_native_frame_build(engine, &req, &frame, &report, &err) == LP_NATIVE_READY);
    assert(diag_counts.m7d_diags == 0 && diag_counts.unexpected_diags == 0);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    const LpLayoutNode *n10 = find_node(doc, 10);
    assert(n10->style.scroll_behavior == LP_SCROLL_BEHAVIOR_SMOOTH);
    assert(n10->style.overscroll_behavior_x == LP_OVERSCROLL_CONTAIN);
    assert(n10->style.overscroll_behavior_y == LP_OVERSCROLL_NONE);
    assert(n10->style.scroll_snap_axis == LP_SCROLL_SNAP_X);
    assert(n10->style.scroll_snap_strictness == LP_SCROLL_SNAP_MANDATORY);

    const LpLayoutNode *n11 = find_node(doc, 11);
    assert(n11->style.scroll_behavior == LP_SCROLL_BEHAVIOR_AUTO);
    assert(n11->style.overscroll_behavior_x == LP_OVERSCROLL_AUTO);
    assert(n11->style.overscroll_behavior_y == LP_OVERSCROLL_AUTO);
    assert(n11->style.scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
    assert(n11->style.scroll_snap_strictness == LP_SCROLL_SNAP_PROXIMITY);

    const LpLayoutNode *n12 = find_node(doc, 12);
    assert(n12->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_START);
    assert(n12->style.scroll_snap_align_y == LP_SCROLL_SNAP_ALIGN_START);
    assert(n12->style.scroll_snap_stop == LP_SCROLL_SNAP_STOP_ALWAYS);
    assert(feq(n12->style.scroll_margin_top, 16.0f, 0.1f));
    assert(feq(n12->style.scroll_padding_top.px, 16.0f, 0.1f));

    const LpLayoutNode *n13 = find_node(doc, 13);
    assert(n13->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_CENTER);
    assert(n13->style.scroll_snap_stop == LP_SCROLL_SNAP_STOP_NORMAL);
    assert(feq(n13->style.scroll_margin_top, -8.0f, 0.1f));
    assert(feq(n13->style.scroll_padding_left.px, 24.0f, 0.1f));
    assert(feq(n13->style.scroll_padding_top.px, 8.0f, 0.1f));

    const LpLayoutNode *n14 = find_node(doc, 14);
    assert(n14->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_END);
    assert(feq(n14->style.scroll_margin_top, 4.0f, 0.1f));
    assert(feq(n14->style.scroll_margin_right, 8.0f, 0.1f));
    assert(feq(n14->style.scroll_margin_bottom, 12.0f, 0.1f));
    assert(feq(n14->style.scroll_margin_left, 16.0f, 0.1f));

    const LpLayoutNode *n15 = find_node(doc, 15);
    assert(n15->style.scroll_snap_align_x == LP_SCROLL_SNAP_ALIGN_NONE);
    assert(feq(n15->style.scroll_padding_top.px, 4.0f, 0.1f));
    assert(feq(n15->style.scroll_padding_right.px, 8.0f, 0.1f));
    assert(feq(n15->style.scroll_padding_bottom.px, 12.0f, 0.1f));
    assert(feq(n15->style.scroll_padding_left.px, 16.0f, 0.1f));

    const LpLayoutNode *n16 = find_node(doc, 16);
    assert(n16->style.scrollbar_width == LP_SCROLLBAR_WIDTH_THIN);
    assert((n16->style.scrollbar_color_flags & LP_SB_COLOR_SET) != 0);
    assert(n16->style.scrollbar_thumb_color == 0xFF1D4ED8u);
    assert(n16->style.scrollbar_track_color == 0xFFE2E8F0u);
    assert(n16->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_STABLE_BOTH);

    const LpLayoutNode *n17 = find_node(doc, 17);
    assert(n17->style.scrollbar_width == LP_SCROLLBAR_WIDTH_NONE);
    assert(n17->style.scrollbar_gutter == LP_SCROLLBAR_GUTTER_STABLE);

    const LpLayoutNode *n18 = find_node(doc, 18);
    assert(n18->style.overscroll_behavior_x == LP_OVERSCROLL_CONTAIN);
    assert(n18->style.overscroll_behavior_y == LP_OVERSCROLL_CONTAIN);
    assert(n18->style.scroll_snap_axis == LP_SCROLL_SNAP_Y);
    assert(n18->style.scroll_snap_strictness == LP_SCROLL_SNAP_PROXIMITY);

    const LpLayoutNode *n19 = find_node(doc, 19);
    assert(n19->style.overscroll_behavior_x == LP_OVERSCROLL_NONE);
    assert(n19->style.overscroll_behavior_y == LP_OVERSCROLL_NONE);
    assert(n19->style.scroll_snap_axis == LP_SCROLL_SNAP_NONE);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
    printf("  [ok] real Tailwind CSS v4.3.5 minified M7d utilities (0 diagnostics)\n");
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw_m7d.lpcss]\n", argv[0]);
        return 2;
    }
    run_pure_helper_tests();

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_cascade_and_layout_tests(engine, argv[1]);
    if (argc >= 3 && argv[2][0]) run_tw4_tests(engine, argv[2]);

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    printf("M7D_SCROLL_TESTS_PASS\n");
    return 0;
}
