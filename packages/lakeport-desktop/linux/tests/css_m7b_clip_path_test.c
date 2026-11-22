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

static void run_unit_suite(LpNativeEngine *engine, const char *lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "root");

    /* Basic shapes & geometry boxes */
    lc_add(&mirror, LC_CONTAINER, 10, 1, NULL, "s-inset");
    lc_add(&mirror, LC_CONTAINER, 11, 1, NULL, "s-inset-round");
    lc_add(&mirror, LC_CONTAINER, 12, 1, NULL, "s-rect");
    lc_add(&mirror, LC_CONTAINER, 13, 1, NULL, "s-xywh");
    lc_add(&mirror, LC_CONTAINER, 14, 1, NULL, "s-circle-at");
    lc_add(&mirror, LC_CONTAINER, 15, 1, NULL, "s-circle-closest");
    lc_add(&mirror, LC_CONTAINER, 16, 1, NULL, "s-ellipse");
    lc_add(&mirror, LC_CONTAINER, 17, 1, NULL, "s-poly-diamond");
    lc_add(&mirror, LC_CONTAINER, 18, 1, NULL, "s-poly-star-eo");
    lc_add(&mirror, LC_CONTAINER, 19, 1, NULL, "s-poly-star-nz");
    lc_add(&mirror, LC_CONTAINER, 20, 1, NULL, "s-path-donut");
    lc_add(&mirror, LC_CONTAINER, 21, 1, NULL, "s-path-arc");
    lc_add(&mirror, LC_CONTAINER, 22, 1, NULL, "s-box-padding");
    lc_add(&mirror, LC_CONTAINER, 23, 1, NULL, "s-box-content");
    lc_add(&mirror, LC_CONTAINER, 24, 1, NULL, "s-box-margin");
    lc_add(&mirror, LC_CONTAINER, 25, 1, NULL, "s-box-combo");
    lc_add(&mirror, LC_CONTAINER, 26, 1, NULL, "s-webkit-alias");
    lc_add(&mirror, LC_CONTAINER, 27, 1, NULL, "s-empty-clip");

    /* Invalid rejections (must remain inactive / initial) */
    lc_add(&mirror, LC_CONTAINER, 28, 1, NULL, "s-invalid-clip");

    /* CSS-wide keywords */
    lc_add(&mirror, LC_CONTAINER, 30, 1, NULL, "kw-parent");
    lc_add(&mirror, LC_CONTAINER, 31, 30, NULL, "kw-inherit");
    lc_add(&mirror, LC_CONTAINER, 32, 30, NULL, "kw-initial");
    lc_add(&mirror, LC_CONTAINER, 33, 30, NULL, "kw-unset");

    /* @supports probe */
    lc_add(&mirror, LC_CONTAINER, 35, 1, NULL, "supports-probe");

    /* transform-box: content-box vs border-box */
    lc_add(&mirror, LC_CONTAINER, 40, 1, NULL, "tb-border");
    lc_add(&mirror, LC_CONTAINER, 41, 1, NULL, "tb-content");
    lc_add(&mirror, LC_CONTAINER, 42, 1, NULL, "tb-fill");
    lc_add(&mirror, LC_CONTAINER, 43, 1, NULL, "tb-stroke");
    lc_add(&mirror, LC_CONTAINER, 44, 1, NULL, "tb-view");

    /* will-change flags + containing block for position: fixed */
    lc_add(&mirror, LC_CONTAINER, 50, 1, NULL, "wc-transform");
    lc_add(&mirror, LC_CONTAINER, 51, 50, NULL, "wc-fixed-child");
    lc_add(&mirror, LC_CONTAINER, 52, 1, NULL, "wc-opacity");
    lc_add(&mirror, LC_CONTAINER, 53, 52, NULL, "wc-fixed-child");
    lc_add(&mirror, LC_CONTAINER, 54, 1, NULL, "wc-multi");
    lc_add(&mirror, LC_CONTAINER, 55, 1, NULL, "wc-invalid");

    /* Hit-test arena (absolute positioned boxes at known coordinates) */
    lc_add(&mirror, LC_CONTAINER, 60, 1, NULL, "hit-arena");
    lc_add(&mirror, LC_CONTAINER, 61, 60, NULL, "hit-circle");
    lc_add(&mirror, LC_CONTAINER, 62, 60, NULL, "hit-star-eo");
    lc_add(&mirror, LC_CONTAINER, 63, 60, NULL, "hit-star-nz");
    lc_add(&mirror, LC_CONTAINER, 64, 60, NULL, "hit-donut");
    lc_add(&mirror, LC_CONTAINER, 65, 60, NULL, "hit-parent-clip");
    lc_add(&mirror, LC_CONTAINER, 66, 65, NULL, "hit-child-overflow");
    lc_add(&mirror, LC_CONTAINER, 67, 60, NULL, "hit-inset-round");
    lc_add(&mirror, LC_CONTAINER, 68, 60, NULL, "hit-empty");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false),
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    /* 1. Basic shape parsing checks */
    const LpLayoutNode *n10 = find_node(doc, 10);
    assert(n10 && n10->style.clip_path.active);
    assert(n10->style.clip_path.shape == LP_CLIP_SHAPE_INSET);
    assert(feq(n10->style.clip_path.rect_vals[0].px, 10.0f, 0.01f));
    assert(feq(n10->style.clip_path.rect_vals[1].px, 20.0f, 0.01f));
    assert(feq(n10->style.clip_path.rect_vals[2].px, 30.0f, 0.01f));
    assert(feq(n10->style.clip_path.rect_vals[3].px, 40.0f, 0.01f));

    const LpLayoutNode *n11 = find_node(doc, 11);
    assert(n11 && n11->style.clip_path.active && n11->style.clip_path.has_round);
    assert(feq(n11->style.clip_path.round_rx[0].px, 10.0f, 0.01f));
    assert(feq(n11->style.clip_path.round_rx[1].px, 20.0f, 0.01f));
    assert(feq(n11->style.clip_path.round_ry[0].px, 5.0f, 0.01f));
    assert(feq(n11->style.clip_path.round_ry[1].px, 15.0f, 0.01f));

    const LpLayoutNode *n12 = find_node(doc, 12);
    assert(n12 && n12->style.clip_path.active && n12->style.clip_path.shape == LP_CLIP_SHAPE_RECT);
    assert(n12->style.clip_path.rect_vals[0].is_auto);
    assert(feq(n12->style.clip_path.rect_vals[1].pct, 80.0f, 0.01f));
    assert(feq(n12->style.clip_path.rect_vals[2].pct, 70.0f, 0.01f));
    assert(n12->style.clip_path.rect_vals[3].is_auto);
    assert(n12->style.clip_path.has_round && feq(n12->style.clip_path.round_rx[0].px, 8.0f, 0.01f));

    const LpLayoutNode *n13 = find_node(doc, 13);
    assert(n13 && n13->style.clip_path.active && n13->style.clip_path.shape == LP_CLIP_SHAPE_XYWH);
    assert(feq(n13->style.clip_path.rect_vals[0].px, 10.0f, 0.01f));
    assert(feq(n13->style.clip_path.rect_vals[1].px, 20.0f, 0.01f));
    assert(feq(n13->style.clip_path.rect_vals[2].pct, 60.0f, 0.01f));
    assert(feq(n13->style.clip_path.rect_vals[3].pct, 50.0f, 0.01f));

    const LpLayoutNode *n14 = find_node(doc, 14);
    assert(n14 && n14->style.clip_path.active && n14->style.clip_path.shape == LP_CLIP_SHAPE_CIRCLE);
    assert(n14->style.clip_path.radius_x.kind == LP_CLIP_RADIUS_LEN);
    assert(feq(n14->style.clip_path.radius_x.px, 40.0f, 0.01f));
    assert(feq(n14->style.clip_path.center.x.pct, 30.0f, 0.01f));
    assert(feq(n14->style.clip_path.center.y.pct, 40.0f, 0.01f));

    const LpLayoutNode *n15 = find_node(doc, 15);
    assert(n15 && n15->style.clip_path.active && n15->style.clip_path.shape == LP_CLIP_SHAPE_CIRCLE);
    assert(n15->style.clip_path.radius_x.kind == LP_CLIP_RADIUS_CLOSEST_SIDE);
    assert(n15->style.clip_path.center.from_right && n15->style.clip_path.center.from_bottom);
    assert(feq(n15->style.clip_path.center.x.px, 10.0f, 0.01f));
    assert(feq(n15->style.clip_path.center.y.px, 15.0f, 0.01f));

    const LpLayoutNode *n16 = find_node(doc, 16);
    assert(n16 && n16->style.clip_path.active && n16->style.clip_path.shape == LP_CLIP_SHAPE_ELLIPSE);
    assert(feq(n16->style.clip_path.radius_x.pct, 40.0f, 0.01f));
    assert(feq(n16->style.clip_path.radius_y.pct, 25.0f, 0.01f));

    const LpLayoutNode *n17 = find_node(doc, 17);
    assert(n17 && n17->style.clip_path.active && n17->style.clip_path.shape == LP_CLIP_SHAPE_POLYGON);
    assert(n17->style.clip_path.point_count == 4);
    assert(n17->style.clip_path.fill_rule == LP_CLIP_FILL_NONZERO);

    const LpLayoutNode *n18 = find_node(doc, 18);
    assert(n18 && n18->style.clip_path.active && n18->style.clip_path.fill_rule == LP_CLIP_FILL_EVENODD);
    assert(n18->style.clip_path.point_count == 5);

    const LpLayoutNode *n19 = find_node(doc, 19);
    assert(n19 && n19->style.clip_path.active && n19->style.clip_path.fill_rule == LP_CLIP_FILL_NONZERO);

    const LpLayoutNode *n20 = find_node(doc, 20);
    assert(n20 && n20->style.clip_path.active && n20->style.clip_path.shape == LP_CLIP_SHAPE_PATH);
    assert(n20->style.clip_path.fill_rule == LP_CLIP_FILL_EVENODD);
    assert(n20->style.clip_path.path_d != NULL);

    /* Path with arcs + cubic/quadratic curves builds non-empty command list */
    const LpLayoutNode *n21 = find_node(doc, 21);
    assert(n21 && n21->style.clip_path.active && n21->style.clip_path.shape == LP_CLIP_SHAPE_PATH);
    {
        LpClipMetrics cm;
        lp_layout_clip_metrics(n21, n21->paint_facts.box_height, n21->paint_facts.radii, &cm);
        LpClipCmdList cmds = {0};
        assert(lp_clip_path_build_commands(&n21->style.clip_path, &cm, 0.0, 0.0, &cmds));
        assert(cmds.count >= 5);
        size_t cubics = 0, closes = 0;
        for (size_t i = 0; i < cmds.count; i++) {
            if (cmds.cmds[i].kind == LP_CLIP_CMD_CUBIC_TO) cubics++;
            if (cmds.cmds[i].kind == LP_CLIP_CMD_CLOSE) closes++;
        }
        assert(cubics >= 3 && closes == 1);
        lp_clip_path_cmd_list_free(&cmds);
    }

    /* Geometry boxes */
    assert(find_node(doc, 22)->style.clip_path.ref_box == LP_CLIP_BOX_PADDING);
    assert(find_node(doc, 22)->style.clip_path.shape == LP_CLIP_SHAPE_BOX);
    assert(find_node(doc, 23)->style.clip_path.ref_box == LP_CLIP_BOX_CONTENT);
    assert(find_node(doc, 24)->style.clip_path.ref_box == LP_CLIP_BOX_MARGIN);
    const LpLayoutNode *n25 = find_node(doc, 25);
    assert(n25->style.clip_path.shape == LP_CLIP_SHAPE_CIRCLE && n25->style.clip_path.ref_box == LP_CLIP_BOX_CONTENT);

    /* -webkit-clip-path alias */
    const LpLayoutNode *n26 = find_node(doc, 26);
    assert(n26->style.clip_path.active && n26->style.clip_path.shape == LP_CLIP_SHAPE_CIRCLE);
    assert(feq(n26->style.clip_path.radius_x.px, 25.0f, 0.01f));

    /* Degenerate empty clip builds empty command list */
    const LpLayoutNode *n27 = find_node(doc, 27);
    assert(n27->style.clip_path.active);
    {
        LpClipMetrics cm;
        lp_layout_clip_metrics(n27, n27->paint_facts.box_height, n27->paint_facts.radii, &cm);
        LpClipCmdList cmds = {0};
        bool built = lp_clip_path_build_commands(&n27->style.clip_path, &cm, 0.0, 0.0, &cmds);
        assert(!built || cmds.count == 0);
        lp_clip_path_cmd_list_free(&cmds);
    }

    /* Invalid declarations rejected */
    const LpLayoutNode *n28 = find_node(doc, 28);
    assert(!n28->style.clip_path.active);
    assert(n28->style.transform_box == LP_TRANSFORM_BOX_VIEW);
    assert(n28->style.will_change_flags == LP_WILL_CHANGE_NONE);

    /* CSS-wide keywords */
    const LpLayoutNode *n30 = find_node(doc, 30);
    const LpLayoutNode *n31 = find_node(doc, 31);
    const LpLayoutNode *n32 = find_node(doc, 32);
    const LpLayoutNode *n33 = find_node(doc, 33);
    assert(n30->style.clip_path.active && n30->style.clip_path.shape == LP_CLIP_SHAPE_POLYGON);
    assert(n30->style.transform_box == LP_TRANSFORM_BOX_CONTENT);
    assert((n30->style.will_change_flags & LP_WILL_CHANGE_TRANSFORM) != 0);
    /* inherit clones polygon points cleanly without aliasing parent memory */
    assert(n31->style.clip_path.active && n31->style.clip_path.shape == LP_CLIP_SHAPE_POLYGON);
    assert(n31->style.clip_path.point_count == n30->style.clip_path.point_count);
    assert(n31->style.clip_path.points != n30->style.clip_path.points);
    assert(n31->style.transform_box == LP_TRANSFORM_BOX_CONTENT);
    assert((n31->style.will_change_flags & LP_WILL_CHANGE_TRANSFORM) != 0);
    /* initial & unset (all three properties are non-inherited) reset to initial */
    assert(!n32->style.clip_path.active && n32->style.transform_box == LP_TRANSFORM_BOX_VIEW && n32->style.will_change_flags == LP_WILL_CHANGE_NONE);
    assert(!n33->style.clip_path.active && n33->style.transform_box == LP_TRANSFORM_BOX_VIEW && n33->style.will_change_flags == LP_WILL_CHANGE_NONE);

    /* @supports */
    const LpLayoutNode *n35 = find_node(doc, 35);
    assert(n35 && feq(n35->style.opacity, 0.88f, 0.01f));

    /* transform-box: content-box vs border-box */
    const LpLayoutNode *n40 = find_node(doc, 40);
    const LpLayoutNode *n41 = find_node(doc, 41);
    assert(n40->style.transform_box == LP_TRANSFORM_BOX_BORDER);
    assert(n41->style.transform_box == LP_TRANSFORM_BOX_CONTENT);
    assert(find_node(doc, 42)->style.transform_box == LP_TRANSFORM_BOX_FILL);
    assert(find_node(doc, 43)->style.transform_box == LP_TRANSFORM_BOX_STROKE);
    assert(find_node(doc, 44)->style.transform_box == LP_TRANSFORM_BOX_VIEW);
    /* width: 200px, border: 10px, padding-left: 30px, padding-right: 10px -> content_x=40, content_w=140.
     * Border-box 50% origin = 100px; Content-box 50% origin = 40 + 70 = 110px!
     * Also translateX(50%): border-box = 100px; content-box = 70px! */
    assert(feq(n40->paint_facts.transform_origin_x, 100.0f, 0.25f));
    assert(feq(n41->paint_facts.transform_origin_x, 110.0f, 0.25f));
    assert(feq(n40->visual.tx, 100.0f, 0.25f));
    assert(feq(n41->visual.tx, 70.0f, 0.25f));

    /* will-change containing block for position: fixed */
    const LpLayoutNode *n50 = find_node(doc, 50);
    const LpLayoutNode *n51 = find_node(doc, 51);
    const LpLayoutNode *n52 = find_node(doc, 52);
    const LpLayoutNode *n53 = find_node(doc, 53);
    const LpLayoutNode *n54 = find_node(doc, 54);
    const LpLayoutNode *n55 = find_node(doc, 55);
    assert((n50->style.will_change_flags & (LP_WILL_CHANGE_TRANSFORM | LP_WILL_CHANGE_FIXED_CB | LP_WILL_CHANGE_STACKING)) ==
           (LP_WILL_CHANGE_TRANSFORM | LP_WILL_CHANGE_FIXED_CB | LP_WILL_CHANGE_STACKING));
    /* n51 is position:fixed; left:10px; top:10px inside n50 (which is at left:120, top:80) -> contained by n50! */
    assert(!n51->in_fixed_layer);
    assert(feq(n51->abs_x, n50->abs_x + 10.0f, 0.5f));
    assert(feq(n51->abs_y, n50->abs_y + 10.0f, 0.5f));
    /* n52 has will-change: opacity (stacking context ONLY, NOT fixed CB) -> n53 stays viewport-fixed! */
    assert((n52->style.will_change_flags & LP_WILL_CHANGE_OPACITY) != 0);
    assert((n52->style.will_change_flags & LP_WILL_CHANGE_STACKING) != 0);
    assert((n52->style.will_change_flags & LP_WILL_CHANGE_FIXED_CB) == 0);
    assert(n53->in_fixed_layer);
    assert(feq(n53->abs_x, 10.0f, 0.5f));
    assert(feq(n53->abs_y, 10.0f, 0.5f));
    /* n54 multi will-change */
    assert((n54->style.will_change_flags & (LP_WILL_CHANGE_SCROLL_POSITION | LP_WILL_CHANGE_CONTENTS | LP_WILL_CHANGE_FILTER | LP_WILL_CHANGE_CLIP_PATH)) ==
           (LP_WILL_CHANGE_SCROLL_POSITION | LP_WILL_CHANGE_CONTENTS | LP_WILL_CHANGE_FILTER | LP_WILL_CHANGE_CLIP_PATH));
    assert((n54->style.will_change_flags & LP_WILL_CHANGE_FIXED_CB) != 0);
    /* n55 invalid will-change values (auto, transform / all / none / will-change) rejected */
    assert(n55->style.will_change_flags == LP_WILL_CHANGE_NONE);

    /* Hit-testing checks inside hit-arena (abs_x=0, abs_y=500) */
    const LpLayoutNode *arena = find_node(doc, 60);
    assert(arena != NULL);
    float ax = arena->abs_x, ay = arena->abs_y;
    const LpLayoutNode *h = NULL;

    /* 61: hit-circle at (0, 0, 100x100), clip-path: circle(40px at 50px 50px) */
    h = lp_native_frame_hit_test(frame, ax + 50.0f, ay + 50.0f, false); assert(h && h->id == 61);
    h = lp_native_frame_hit_test(frame, ax + 85.0f, ay + 50.0f, false); assert(h && h->id == 61);
    h = lp_native_frame_hit_test(frame, ax + 5.0f,  ay + 5.0f,  false); assert(h && h->id == 60); /* clipped corner -> arena */
    h = lp_native_frame_hit_test(frame, ax + 95.0f, ay + 95.0f, false); assert(h && h->id == 60);

    /* 62: hit-star-eo at (120, 0, 100x100) — evenodd 5-point star: center (50,50) is HOLLOW! */
    h = lp_native_frame_hit_test(frame, ax + 120.0f + 50.0f, ay + 50.0f, false); assert(h && h->id == 60);
    h = lp_native_frame_hit_test(frame, ax + 120.0f + 50.0f, ay + 20.0f, false); assert(h && h->id == 62); /* top point hits */

    /* 63: hit-star-nz at (240, 0, 100x100) — nonzero 5-point star: center (50,50) is FILLED! */
    h = lp_native_frame_hit_test(frame, ax + 240.0f + 50.0f, ay + 50.0f, false); assert(h && h->id == 63);
    h = lp_native_frame_hit_test(frame, ax + 240.0f + 5.0f,  ay + 5.0f,  false); assert(h && h->id == 60);

    /* 64: hit-donut at (360, 0, 100x100) — path(evenodd, outer 0..100, inner hole 25..75) */
    h = lp_native_frame_hit_test(frame, ax + 360.0f + 10.0f, ay + 50.0f, false); assert(h && h->id == 64); /* ring hits */
    h = lp_native_frame_hit_test(frame, ax + 360.0f + 50.0f, ay + 50.0f, false); assert(h && h->id == 60); /* hole misses! */

    /* 65: hit-parent-clip at (0, 120, 100x100), clip-path: circle(35px at 50px 50px)
     * 66: child fills 0..100 inside 65 — clicking (5,5) is inside 66's box but OUTSIDE parent 65's clip-path! */
    h = lp_native_frame_hit_test(frame, ax + 50.0f, ay + 120.0f + 50.0f, false); assert(h && h->id == 66);
    h = lp_native_frame_hit_test(frame, ax + 5.0f,  ay + 120.0f + 5.0f,  false); assert(h && h->id == 60);

    /* 67: hit-inset-round at (120, 120, 100x100), clip-path: inset(10px round 30px) */
    h = lp_native_frame_hit_test(frame, ax + 120.0f + 50.0f, ay + 120.0f + 50.0f, false); assert(h && h->id == 67);
    h = lp_native_frame_hit_test(frame, ax + 120.0f + 12.0f, ay + 120.0f + 12.0f, false); assert(h && h->id == 60); /* cut by round corner */
    h = lp_native_frame_hit_test(frame, ax + 120.0f + 5.0f,  ay + 120.0f + 50.0f, false); assert(h && h->id == 60); /* outside inset */

    /* 68: hit-empty at (240, 120, 100x100), clip-path: circle(0px) -> never hits */
    h = lp_native_frame_hit_test(frame, ax + 240.0f + 50.0f, ay + 120.0f + 50.0f, false); assert(h && h->id == 60);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
    printf("M7b unit + hit-test suite: PASS\n");
}

static void run_tw4_suite(LpNativeEngine *engine, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) {
        printf("M7b Tailwind v4 suite: SKIPPED (no tw lpcss)\n");
        return;
    }
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    lc_add(&mirror, LC_CONTAINER, 1, -1, NULL, "w-full");
    lc_add(&mirror, LC_CONTAINER, 2, 1, NULL, "will-change-transform");
    lc_add(&mirror, LC_CONTAINER, 3, 1, NULL, "will-change-scroll");
    lc_add(&mirror, LC_CONTAINER, 4, 1, NULL, "will-change-contents");
    lc_add(&mirror, LC_CONTAINER, 5, 1, NULL, "will-change-auto");
    lc_add(&mirror, LC_CONTAINER, 6, 1, NULL, "[clip-path:circle(40%_at_50%_50%)]");
    lc_add(&mirror, LC_CONTAINER, 7, 1, NULL, "[clip-path:polygon(50%_0%,100%_100%,0%_100%)]");
    lc_add(&mirror, LC_CONTAINER, 8, 1, NULL, "[clip-path:inset(10px_round_12px)]");
    lc_add(&mirror, LC_CONTAINER, 9, 1, NULL, "[transform-box:content-box]");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false),
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    assert((find_node(doc, 2)->style.will_change_flags & LP_WILL_CHANGE_TRANSFORM) != 0);
    assert((find_node(doc, 2)->style.will_change_flags & LP_WILL_CHANGE_FIXED_CB) != 0);
    assert((find_node(doc, 3)->style.will_change_flags & LP_WILL_CHANGE_SCROLL_POSITION) != 0);
    assert((find_node(doc, 4)->style.will_change_flags & LP_WILL_CHANGE_CONTENTS) != 0);
    assert(find_node(doc, 5)->style.will_change_flags == LP_WILL_CHANGE_NONE);
    assert(find_node(doc, 6)->style.clip_path.active && find_node(doc, 6)->style.clip_path.shape == LP_CLIP_SHAPE_CIRCLE);
    assert(find_node(doc, 7)->style.clip_path.active && find_node(doc, 7)->style.clip_path.shape == LP_CLIP_SHAPE_POLYGON);
    assert(find_node(doc, 8)->style.clip_path.active && find_node(doc, 8)->style.clip_path.shape == LP_CLIP_SHAPE_INSET && find_node(doc, 8)->style.clip_path.has_round);
    assert(find_node(doc, 9)->style.transform_box == LP_TRANSFORM_BOX_CONTENT);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&mirror);
    printf("M7b Tailwind CSS v4.3.5 suite: PASS\n");
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <unit.lpcss> [tw4.lpcss]\n", argv[0]);
        return 2;
    }
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_suite(engine, argv[1]);
    run_tw4_suite(engine, argc >= 3 ? argv[2] : "");

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    return 0;
}
