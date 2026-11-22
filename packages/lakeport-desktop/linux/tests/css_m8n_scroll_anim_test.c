#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "../../../lakeport-host/native/native_style_engine.c"
#include "layout_canonical_fixture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float w = (float)r->text.length * (fs * 0.5f);
    if (isfinite(r->max_width_css_px)) w = fminf(w, r->max_width_css_px);
    *m = (LpNativeShapedText){ w, fs, w, 1 };
    return LP_NATIVE_READY;
}

static LpNativeHostCallbacks make_callbacks(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = font_cb;
    cb.measure_text = text_cb;
    return cb;
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static void add_el(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
}

static bool nearf(float a, float b, float eps) {
    return fabsf(a - b) <= eps;
}

static LpNativeFrame *build_frame_scroll(LpNativeEngine *engine, LpNativeStylesheet *styles,
                                         const LpViewMirror *m, float vw, float vh,
                                         const LpScrollState *scrolls, size_t scroll_count,
                                         LpNativeMotionPolicy policy,
                                         uint32_t *out_unresolved) {
    LpViewport vp = lp_viewport_make(vw, vh, 1.0f, 1.0f, false);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpNativeFrame *frame = NULL;
    LpNativeFrameReport report;
    memset(&report, 0, sizeof(report));
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeFrameRequest req = {
        .host_epoch = { 11, 1, 1 },
        .mirror = m,
        .stylesheet = styles,
        .viewport = vp,
        .interaction = &inter,
        .scrolls = scrolls,
        .scroll_count = scroll_count,
        .sample_time_ms = 0,
        .motion_policy = policy
    };
    LpNativeStatus st = lp_native_frame_build(engine, &req, &frame, &report, &err);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "frame build failed: status=%d node=%lld msg=%s\n",
                (int)st, (long long)err.node_id, err.message);
    }
    assert(st == LP_NATIVE_READY);
    assert(frame != NULL);
    if (out_unresolved) *out_unresolved = (uint32_t)report.unresolved_css_count;
    return frame;
}

static float get_tx(const LpNativeFrame *f, int64_t id) {
    const LpLayoutNode *n = lp_native_frame_find(f, id);
    assert(n != NULL);
    return n->visual.tx;
}

static float get_opacity(const LpNativeFrame *f, int64_t id) {
    const LpLayoutNode *n = lp_native_frame_find(f, id);
    assert(n != NULL);
    return n->visual.opacity;
}

/* 1. @supports, syntax validation, shorthand reset, CSS-wide keywords */
static void test_supports_and_syntax(LpNativeEngine *engine, LpNativeStylesheet *cases) {
    /* Direct @supports checks */
    assert(lpcss_supports_declaration("animation-timeline", "scroll()") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "scroll(nearest block)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "scroll(root x)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "scroll(self inline)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "view()") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "view(inline 10px 20px)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "view(block auto 30%)") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "--my-tl") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "none") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-timeline", "auto") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-duration", "auto") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-range", "entry 10% exit 90%") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-range", "cover") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-range", "100px 300px") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-range-start", "entry-crossing 25%") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("animation-range-end", "exit-crossing 75%") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("scroll-timeline", "--sc x") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("scroll-timeline-name", "--sc") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("scroll-timeline-axis", "inline") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("view-timeline", "--vt y") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("view-timeline-inset", "10px 20px") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("view-timeline-inset", "auto") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("timeline-scope", "--a, --b") == LP_SUPPORTS_TRUE);
    assert(lpcss_supports_declaration("timeline-scope", "none") == LP_SUPPORTS_TRUE);

    /* Negative @supports (matching Chrome 159) */
    assert(lpcss_supports_declaration("animation-timeline", "bogus()") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("animation-timeline", "scroll(bogus)") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("animation-timeline", "scroll(nearest root)") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("animation-timeline", "view(block 10px 20px 30px)") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("scroll-timeline-name", "notdashed") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("view-timeline-name", "plain") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("timeline-scope", "all") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("timeline-scope", "plain") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("animation-range", "bogus 10%") == LP_SUPPORTS_FALSE);
    assert(lpcss_supports_declaration("view-timeline-inset", "10px 20px 30px") == LP_SUPPORTS_FALSE);

    /* Shorthand reset + inherit + initial via stylesheet */
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");
    add_el(&m, 2, 1, "reset-by-shorthand");
    add_el(&m, 3, 1, "inh-parent");
    add_el(&m, 4, 3, "inh-child");

    uint32_t unres = 999;
    LpNativeFrame *f = build_frame_scroll(engine, cases, &m, 400, 400, NULL, 0, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);

    const LpLayoutNode *n2 = lp_native_frame_find(f, 2);
    assert(n2 != NULL);
    /* `animation` shorthand declared after `animation-timeline: scroll()` resets it to AUTO */
    if (n2->style.scroll_anim_props) {
        assert(n2->style.scroll_anim_props->timeline_kind == LP_ANIM_TIMELINE_AUTO);
        assert(n2->style.scroll_anim_props->range_start.name == LP_ANIM_RANGE_NORMAL);
        assert(n2->style.scroll_anim_props->range_end.name == LP_ANIM_RANGE_NORMAL);
    }

    const LpLayoutNode *n4 = lp_native_frame_find(f, 4);
    assert(n4 != NULL && n4->style.scroll_anim_props != NULL);
    assert(n4->style.scroll_anim_props->timeline_kind == LP_ANIM_TIMELINE_SCROLL);
    assert(n4->style.scroll_anim_props->range_start.name == LP_ANIM_RANGE_ENTRY);
    assert(n4->style.scroll_anim_props->range_end.name == LP_ANIM_RANGE_EXIT);

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    printf("  [PASS] @supports, syntax validation, shorthand reset, CSS-wide keywords\n");
}

/* 2. Anonymous scroll() timelines: nearest, root, self; block/y, inline/x; inactive; AT_REST vs LIVE */
static void test_scroll_timelines(LpNativeEngine *engine, LpNativeStylesheet *cases) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");
    add_el(&m, 2, 1, "v-scroller");
    add_el(&m, 3, 2, "v-spacer");
    add_el(&m, 4, 3, "box-scroll-nearest");
    add_el(&m, 5, 3, "box-scroll-root");
    add_el(&m, 6, 3, "box-tl-none");

    add_el(&m, 10, 1, "h-scroller");
    add_el(&m, 11, 10, "h-spacer");
    add_el(&m, 12, 11, "box-scroll-inline");
    add_el(&m, 13, 11, "box-scroll-x");

    add_el(&m, 20, 1, "self-scroller");
    add_el(&m, 21, 20, "v-spacer");

    add_el(&m, 30, 1, "no-overflow-scroller");
    add_el(&m, 31, 30, "box-scroll-nearest");

    add_el(&m, 40, 1, "root-tall-spacer");

    /* v-scroller: 200x200, spacer height 600 -> maxScrollY = 400
       h-scroller: 200x100, spacer width  600 -> maxScrollX = 400
       self-scroller: 200x200, spacer height 600 -> maxScrollY = 400
       doc->root (id=-1): viewport 400x400, total height > 1200 -> maxScrollY > 0 */
    LpScrollState scrolls[] = {
        { 2, 0.0f, 100.0f },  /* 25% of 400 */
        { 10, 120.0f, 0.0f }, /* 30% of 400 */
        { 20, 0.0f, 300.0f }, /* 75% of 400 */
    };

    uint32_t unres = 999;
    LpNativeFrame *f_rest = build_frame_scroll(engine, cases, &m, 400, 400,
                                               scrolls, 3, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);
    /* Scroll-driven animations do NOT drive a time clock */
    assert(!lp_native_frame_animations_running(f_rest));

    /* Nearest vertical scroller at 25% -> tx = 50, opacity = 0.25 */
    assert(nearf(get_tx(f_rest, 4), 50.0f, 0.5f));
    assert(nearf(get_opacity(f_rest, 4), 0.25f, 0.01f));

    /* Root scroller at scrollY=0 (not inner v-scroller's 100!) -> tx = 0 */
    assert(nearf(get_tx(f_rest, 5), 0.0f, 0.5f));

    /* animation-timeline: none -> Web Animations 2 null timeline (holdTime=0):
       with duration:auto (0s) + fill:both -> after phase (200px, opacity 1.0) */
    assert(nearf(get_tx(f_rest, 6), 200.0f, 0.5f));
    assert(nearf(get_opacity(f_rest, 6), 1.0f, 0.01f));

    /* Horizontal inline & x at 30% -> tx = 60 */
    assert(nearf(get_tx(f_rest, 12), 60.0f, 0.5f));
    assert(nearf(get_tx(f_rest, 13), 60.0f, 0.5f));

    /* scroll(self block) at 75% -> opacity = 0.75 */
    assert(nearf(get_opacity(f_rest, 20), 0.75f, 0.01f));

    /* Non-scrollable container (maxScroll=0) -> inactive -> preserves base tx=17 */
    assert(nearf(get_tx(f_rest, 31), 17.0f, 0.5f));

    /* Same values in LIVE mode too */
    LpNativeFrame *f_live = build_frame_scroll(engine, cases, &m, 400, 400,
                                               scrolls, 3, LP_NATIVE_MOTION_LIVE, &unres);
    assert(!lp_native_frame_animations_running(f_live));
    assert(nearf(get_tx(f_live, 4), 50.0f, 0.5f));
    assert(nearf(get_tx(f_live, 12), 60.0f, 0.5f));
    assert(nearf(get_opacity(f_live, 20), 0.75f, 0.01f));

    /* Scroll document root (viewport scroller, id=-1) to half of its maxScrollY */
    const LpLayoutNode *root_n = lp_native_frame_root(f_rest);
    assert(root_n != NULL && root_n->scroll_height > 400.0f);
    float root_max = root_n->scroll_height - root_n->height;
    assert(root_max > 100.0f);
    LpScrollState scrolls2[] = {
        { root_n->id, 0.0f, root_max * 0.5f },
        { 2, 0.0f, 0.0f }, /* Cascade-time forwards non-baking test: scrollY=0 -> tx=0 NOT 200 */
    };
    LpNativeFrame *f_root = build_frame_scroll(engine, cases, &m, 400, 400,
                                               scrolls2, 2, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(nearf(get_tx(f_root, 5), 100.0f, 0.5f));
    assert(nearf(get_tx(f_root, 4), 0.0f, 0.5f));

    lp_native_frame_release(f_rest);
    lp_native_frame_release(f_live);
    lp_native_frame_release(f_root);
    lp_mirror_free(&m);
    printf("  [PASS] scroll() timelines (nearest/root/self, block/inline/x, inactive, AT_REST & LIVE)\n");
}

/* 3. Anonymous view() timelines: all 6 ranges for short & tall subjects + insets & scroll-padding */
static void test_view_timelines(LpNativeEngine *engine, LpNativeStylesheet *cases) {
    /* Short subject: scroller 200x200, top spacer 200px, subject h=100px, bottom spacer 400px */
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");

    /* 6 separate scrollers for the 6 ranges on a short subject */
    const char *short_cls[6] = {
        "v-short-cover", "v-short-contain", "v-short-entry",
        "v-short-exit", "v-short-entry-cross", "v-short-exit-cross"
    };
    for (uint32_t i = 0; i < 6; i++) {
        uint32_t sc = 10 + i * 10;
        add_el(&m, sc, 1, "v-scroller");
        add_el(&m, sc + 1, sc, "sp-200");
        add_el(&m, sc + 2, sc, short_cls[i]);
        add_el(&m, sc + 3, sc, "sp-400");
    }

    /* 6 separate scrollers for the 6 ranges on a tall subject (h=300 > clientH=200) */
    const char *tall_cls[6] = {
        "v-tall-cover", "v-tall-contain", "v-tall-entry",
        "v-tall-exit", "v-tall-entry-cross", "v-tall-exit-cross"
    };
    for (uint32_t i = 0; i < 6; i++) {
        uint32_t sc = 100 + i * 10;
        add_el(&m, sc, 1, "v-scroller");
        add_el(&m, sc + 1, sc, "sp-200");
        add_el(&m, sc + 2, sc, tall_cls[i]);
        add_el(&m, sc + 3, sc, "sp-400");
    }

    /* Insets: view(block 40px 20px) and view(block auto 20px) with scroll-padding-top: 40px */
    add_el(&m, 200, 1, "v-scroller");
    add_el(&m, 201, 200, "sp-200");
    add_el(&m, 202, 200, "v-inset-px");
    add_el(&m, 203, 200, "sp-400");

    add_el(&m, 210, 1, "v-scroller-spad");
    add_el(&m, 211, 210, "sp-200");
    add_el(&m, 212, 210, "v-inset-auto");
    add_el(&m, 213, 210, "sp-400");

    /* Horizontal view(inline) */
    add_el(&m, 220, 1, "h-scroller-flex");
    add_el(&m, 221, 220, "hsp-200");
    add_el(&m, 222, 220, "v-inline-cover");
    add_el(&m, 223, 220, "hsp-400");

    /* Exact midpoints matching Chrome 159 probes (sda_probe2.html & sda_probe3.html):
       Short (subjectStart=200, subjectH=100, clientH=200):
         cover=[0,300]->150, contain=[100,200]->150, entry=[0,100]->50,
         exit=[200,300]->250, entry-crossing=[0,100]->50, exit-crossing=[200,300]->250
       Tall (subjectStart=200, subjectH=300, clientH=200):
         cover=[0,500]->250, contain=[200,300]->250, entry=[0,200]->100,
         exit=[300,500]->400, entry-crossing=[0,300]->150, exit-crossing=[200,500]->350
       Inset (start=40, end=20): cover=[20,260]->140
       Horizontal view(inline) cover: [0,300]->150 */
    LpScrollState scrolls[] = {
        { 10, 0, 150 }, { 20, 0, 150 }, { 30, 0, 50 },
        { 40, 0, 250 }, { 50, 0, 50  }, { 60, 0, 250 },
        { 100, 0, 250 }, { 110, 0, 250 }, { 120, 0, 100 },
        { 130, 0, 400 }, { 140, 0, 150 }, { 150, 0, 350 },
        { 200, 0, 140 }, { 210, 0, 140 },
        { 220, 150, 0 }
    };

    uint32_t unres = 999;
    LpNativeFrame *f = build_frame_scroll(engine, cases, &m, 800, 800,
                                          scrolls, sizeof(scrolls)/sizeof(scrolls[0]),
                                          LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);

    for (uint32_t i = 0; i < 6; i++) {
        float tx_s = get_tx(f, 10 + i * 10 + 2);
        assert(nearf(tx_s, 100.0f, 0.5f));
        float tx_t = get_tx(f, 100 + i * 10 + 2);
        assert(nearf(tx_t, 100.0f, 0.5f));
    }
    assert(nearf(get_tx(f, 202), 100.0f, 0.5f));
    assert(nearf(get_tx(f, 212), 100.0f, 0.5f));
    assert(nearf(get_tx(f, 222), 100.0f, 0.5f));

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    printf("  [PASS] view() timelines (all 6 ranges short+tall, insets, scroll-padding auto, inline)\n");
}

/* 4. Named scroll-timeline, named view-timeline, timeline-scope hoisting, shadowing, duplicates */
static void test_named_and_scope(LpNativeEngine *engine, LpNativeStylesheet *cases) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");

    /* Ancestor named scroll-timeline across nested scroller */
    add_el(&m, 10, 1, "named-outer-sc");
    add_el(&m, 11, 10, "v-scroller"); /* inner scroller */
    add_el(&m, 12, 11, "v-spacer");
    add_el(&m, 13, 12, "use-outer-sc");
    add_el(&m, 14, 10, "v-spacer");

    /* timeline-scope hoisting: target comes BEFORE the descendant scroller */
    add_el(&m, 20, 1, "scope-hoist");
    add_el(&m, 21, 20, "use-hoist");
    add_el(&m, 22, 20, "hoisted-sc");
    add_el(&m, 23, 22, "v-spacer");

    /* Inner scope shadowing outer scope */
    add_el(&m, 30, 1, "scope-sh");
    add_el(&m, 31, 30, "sh-outer-sc");
    add_el(&m, 32, 31, "v-spacer");
    add_el(&m, 33, 30, "scope-sh"); /* inner scope */
    add_el(&m, 34, 33, "use-sh");
    add_el(&m, 35, 33, "sh-inner-sc");
    add_el(&m, 36, 35, "v-spacer");

    /* Duplicate name in same timeline-scope -> inactive */
    add_el(&m, 40, 1, "scope-dup");
    add_el(&m, 41, 40, "use-dup");
    add_el(&m, 42, 40, "dup-sc");
    add_el(&m, 43, 42, "v-spacer");
    add_el(&m, 44, 40, "dup-sc");
    add_el(&m, 45, 44, "v-spacer");

    /* Named view-timeline hoisted via timeline-scope */
    add_el(&m, 50, 1, "scope-vt");
    add_el(&m, 51, 50, "use-vt");
    add_el(&m, 52, 50, "v-scroller");
    add_el(&m, 53, 52, "sp-200");
    add_el(&m, 54, 52, "named-vt-subject");
    add_el(&m, 55, 52, "sp-400");

    /* Unresolved timeline name -> inactive */
    add_el(&m, 60, 1, "use-missing");

    LpScrollState scrolls[] = {
        { 10, 0, 200 }, /* 10 has inner scroller (200px) + v-spacer (600px) = 800px, h=200 -> max=600 -> 200/600 = 1/3 */
        { 11, 0, 400 }, /* inner scroller at 100%, must NOT affect use-outer-sc! */
        { 22, 0, 300 }, /* hoisted-sc: 600-200=400 -> 300/400 = 75% -> tx = 150 */
        { 31, 0, 40 },  /* outer sh: 10% */
        { 35, 0, 320 }, /* inner sh: 80% -> tx = 160 */
        { 42, 0, 200 }, /* dup 1 */
        { 44, 0, 200 }, /* dup 2 */
        { 52, 0, 150 }, /* named view-timeline cover [0,300] at 150 -> 50% -> tx = 100 */
    };

    uint32_t unres = 999;
    LpNativeFrame *f = build_frame_scroll(engine, cases, &m, 800, 800,
                                          scrolls, sizeof(scrolls)/sizeof(scrolls[0]),
                                          LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);

    /* Ancestor named scroll-timeline: 200/600 * 200 = 66.67px */
    assert(nearf(get_tx(f, 13), 200.0f / 3.0f, 1.0f));
    /* Hoisted scroll-timeline: 75% -> 150px */
    assert(nearf(get_tx(f, 21), 150.0f, 0.5f));
    /* Inner scope shadows outer: 80% -> 160px */
    assert(nearf(get_tx(f, 34), 160.0f, 0.5f));
    /* Duplicate in same scope -> inactive deferred progress timeline (ct=null) -> preserves base tx=17px */
    assert(nearf(get_tx(f, 41), 17.0f, 0.5f));
    /* Named view-timeline hoisted: 50% -> 100px */
    assert(nearf(get_tx(f, 51), 100.0f, 0.5f));
    /* Unscoped unresolved timeline name -> null timeline (holdTime=0, auto=0s, fill:both -> 200px) */
    assert(nearf(get_tx(f, 60), 200.0f, 0.5f));

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    printf("  [PASS] named scroll/view timelines & timeline-scope (hoisting, shadowing, duplicates)\n");
}

/* 5. animation-range (px/%, named+offset), fill-mode, direction, iteration-count, steps() */
static void test_ranges_fill_direction_iters(LpNativeEngine *engine, LpNativeStylesheet *cases) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "root");

    /* Scroll container 200x200 with 600px spacer (maxScroll = 400) */
    add_el(&m, 10, 1, "v-scroller");
    add_el(&m, 11, 10, "v-spacer");
    add_el(&m, 12, 11, "rng-px");       /* animation-range: 100px 300px; fill: both */
    add_el(&m, 13, 11, "rng-pct-none"); /* animation-range: 25% 75%; fill: none; base tx=11 */
    add_el(&m, 14, 11, "rng-pct-back"); /* animation-range: 25% 75%; fill: backwards; base tx=11 */
    add_el(&m, 15, 11, "rng-pct-fwd");  /* animation-range: 25% 75%; fill: forwards; base tx=11 */
    add_el(&m, 16, 11, "dir-reverse");  /* animation-direction: reverse */
    add_el(&m, 17, 11, "iter-alt");     /* iterations: 2; direction: alternate */
    add_el(&m, 18, 11, "tf-steps");     /* timing-function: steps(4, end) */

    /* View range with offsets: cover 50px cover 250px & entry 20% exit 80% */
    add_el(&m, 20, 1, "v-scroller");
    add_el(&m, 21, 20, "sp-200");
    add_el(&m, 22, 20, "v-rng-cover-px");
    add_el(&m, 23, 20, "sp-400");

    add_el(&m, 30, 1, "v-scroller");
    add_el(&m, 31, 30, "sp-200");
    add_el(&m, 32, 30, "v-rng-entry-exit");
    add_el(&m, 33, 30, "sp-400");

    uint32_t unres = 999;

    /* Frame A: scroller 10 at scrollY=50 (before 25%=100px), view scrollers at 150 */
    LpScrollState sA[] = { { 10, 0, 50 }, { 20, 0, 150 }, { 30, 0, 150 } };
    LpNativeFrame *fA = build_frame_scroll(engine, cases, &m, 800, 800, sA, 3, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);
    assert(nearf(get_tx(fA, 12), 0.0f, 0.5f));   /* fill: both before range -> 0% */
    assert(nearf(get_tx(fA, 13), 11.0f, 0.5f));  /* fill: none before range -> underlying 11px */
    assert(nearf(get_tx(fA, 14), 0.0f, 0.5f));   /* fill: backwards before range -> 0% */
    assert(nearf(get_tx(fA, 15), 11.0f, 0.5f));  /* fill: forwards before range -> underlying 11px */
    assert(nearf(get_tx(fA, 22), 100.0f, 0.5f)); /* cover 50px..250px at 150 -> 50% */
    assert(nearf(get_tx(fA, 32), 100.0f, 0.5f)); /* entry 20% (20)..exit 80% (280) at 150 -> 50% */

    /* Frame B: scroller 10 at scrollY=150 (37.5% of 400) */
    LpScrollState sB[] = { { 10, 0, 150 } };
    LpNativeFrame *fB = build_frame_scroll(engine, cases, &m, 800, 800, sB, 1, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(nearf(get_tx(fB, 12), 50.0f, 0.5f));  /* (150-100)/200 = 0.25 -> 50px */
    assert(nearf(get_tx(fB, 16), 125.0f, 0.5f)); /* reverse: 1 - 0.375 = 0.625 -> 125px */
    assert(nearf(get_tx(fB, 17), 150.0f, 0.5f)); /* 2 alternate: 0.375 * 2 = 0.75 -> 150px */
    assert(nearf(get_tx(fB, 18), 50.0f, 0.5f));  /* steps(4, end) at 0.375 -> floor(1.5)/4 = 0.25 -> 50px */

    /* Frame C: scroller 10 at scrollY=300 (75% of 400) -> 2 alternate is 0.5 on iter 1 (reversed = 0.5 -> 100px) */
    LpScrollState sC[] = { { 10, 0, 300 } };
    LpNativeFrame *fC = build_frame_scroll(engine, cases, &m, 800, 800, sC, 1, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(nearf(get_tx(fC, 17), 100.0f, 0.5f));

    /* Frame D: scroller 10 at scrollY=350 (after 75%=300px) */
    LpScrollState sD[] = { { 10, 0, 350 } };
    LpNativeFrame *fD = build_frame_scroll(engine, cases, &m, 800, 800, sD, 1, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(nearf(get_tx(fD, 13), 11.0f, 0.5f));  /* fill: none after range -> underlying 11px */
    assert(nearf(get_tx(fD, 14), 11.0f, 0.5f));  /* fill: backwards after range -> underlying 11px */
    assert(nearf(get_tx(fD, 15), 200.0f, 0.5f)); /* fill: forwards after range -> 100% (200px) */

    lp_native_frame_release(fA);
    lp_native_frame_release(fB);
    lp_native_frame_release(fC);
    lp_native_frame_release(fD);
    lp_mirror_free(&m);
    printf("  [PASS] animation-range (px/%%, named+offset), fill-mode, direction, iterations, steps()\n");
}

/* 6. Live compiled Tailwind CSS v4.3.5 arbitrary scroll-driven utilities */
static void test_tailwind_v4(LpNativeEngine *engine, LpNativeStylesheet *tw_styles) {
    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "w-[400px] h-[400px] [timeline-scope:--tw-sc]");
    add_el(&m, 2, 1, "w-[40px] h-[20px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:--tw-sc]");
    add_el(&m, 3, 1, "w-[200px] h-[200px] overflow-y-auto [scroll-timeline-name:--tw-sc] [scroll-timeline-axis:block]");
    add_el(&m, 4, 3, "h-[600px]");
    add_el(&m, 5, 4, "w-[40px] h-[20px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:scroll()]");
    add_el(&m, 6, 1, "w-[200px] h-[200px] overflow-y-auto");
    add_el(&m, 7, 6, "h-[200px]");
    add_el(&m, 8, 6, "w-[40px] h-[100px] [animation-name:tw-slide] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:view()] [animation-range:entry_10%_exit_90%]");
    add_el(&m, 9, 6, "h-[400px]");

    /* scroller 3: maxScroll=400, scrollY=200 -> 50% -> tx=100px
       scroller 6: entry 10% (10px) .. exit 90% (290px), span 280px; at scrollY=150 -> (150-10)/280 = 0.5 -> tx=100px */
    LpScrollState scrolls[] = {
        { 3, 0, 200 },
        { 6, 0, 150 }
    };
    uint32_t unres = 999;
    LpNativeFrame *f = build_frame_scroll(engine, tw_styles, &m, 400, 400,
                                          scrolls, 2, LP_NATIVE_MOTION_AT_REST, &unres);
    assert(unres == 0);
    assert(nearf(get_tx(f, 2), 100.0f, 0.5f));
    assert(nearf(get_tx(f, 5), 100.0f, 0.5f));
    assert(nearf(get_tx(f, 8), 100.0f, 0.5f));

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    printf("  [PASS] live Tailwind CSS v4.3.5 scroll-driven utilities (0 diagnostics)\n");
}

int main(int argc, char **argv) {
    assert(argc >= 3);
    LpNativeHostCallbacks cb = make_callbacks();
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    size_t cases_len = 0, tw_len = 0;
    uint8_t *cases_bytes = read_file_bytes(argv[1], &cases_len);
    uint8_t *tw_bytes = read_file_bytes(argv[2], &tw_len);

    LpNativeStylesheet *cases = NULL, *tw_styles = NULL;
    assert(lp_native_stylesheet_parse(cases_bytes, cases_len, &cases, &err) == LP_NATIVE_READY);
    assert(lp_native_stylesheet_parse(tw_bytes, tw_len, &tw_styles, &err) == LP_NATIVE_READY);

    test_supports_and_syntax(engine, cases);
    test_scroll_timelines(engine, cases);
    test_view_timelines(engine, cases);
    test_named_and_scope(engine, cases);
    test_ranges_fill_direction_iters(engine, cases);
    test_tailwind_v4(engine, tw_styles);

    lp_native_stylesheet_release(cases);
    lp_native_stylesheet_release(tw_styles);
    lp_native_engine_release(engine);
    free(cases_bytes);
    free(tw_bytes);

    printf("ALL_M8N_SCROLL_ANIM_TESTS_PASS\n");
    return 0;
}
