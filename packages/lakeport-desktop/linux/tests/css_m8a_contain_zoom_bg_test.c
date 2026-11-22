#define _POSIX_C_SOURCE 200809L
#include "../lpcss_native.h"
#include "../layout_native.h"
#include "../lp_bg_blend_native.h"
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

typedef struct {
    int count;
    int no_consumer;
    int invalid_literal;
    int unresolved;
    bool print_all;
} DiagCounter;

static void on_diag(const LpCssDiagnostic *d, void *ud) {
    DiagCounter *c = (DiagCounter *)ud;
    c->count++;
    if (d->code == LP_CSS_DIAG_NO_SHARED_CONSUMER) c->no_consumer++;
    else if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid_literal++;
    else if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) c->unresolved++;
    if (c->print_all) {
        fprintf(stderr, "DIAG code=%s prop=%s val=%s\n",
                lpcss_diagnostic_code_name(d->code),
                d->property ? d->property : "",
                d->value ? d->value : "");
    }
}

static void run_bg_attachment_pixel_tests(const LpCssBackground *parsed_bg) {
    /* Verify lp_background_render_buffer directly for scroll, local, and fixed attachments */
    LpCssBackground bg = *parsed_bg;
    bg.attachment_count = 1;

    const uint32_t W = 100, H = 100;
    uint8_t *buf_scroll = (uint8_t *)calloc(W * H * 4, 1);
    uint8_t *buf_local  = (uint8_t *)calloc(W * H * 4, 1);
    uint8_t *buf_fixed  = (uint8_t *)calloc(W * H * 4, 1);
    assert(buf_scroll && buf_local && buf_fixed);

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_w = 100.0;
    mm.box_h = 100.0;
    mm.scale = 1.0;
    mm.scroll_y = 50.0;
    mm.viewport_x = 0.0;
    mm.viewport_y = -100.0; /* box is at y=100 in a 200px tall viewport */
    mm.viewport_w = 200.0;
    mm.viewport_h = 200.0;

    /* 1. scroll: ignores scroll_y -> top pixel (y=0) is pure red (R=255, B=0) */
    bg.attachments[0] = LP_BG_ATTACH_SCROLL;
    assert(lp_background_render_buffer(&bg, 0x00000000u, &mm, NULL, 0,
                                       buf_scroll, W, H, W * 4, LP_FILTER_FMT_RGBA8_PREMUL));
    assert(buf_scroll[0] >= 250 && buf_scroll[2] <= 5);

    /* 2. local: shifts origin up by scroll_y=50 -> top pixel (y=0) samples gradient y=50 (mid purple R~128, B~128),
     *    and bottom pixel (y=90) is outside [-50..50) so transparent (no-repeat)! */
    bg.attachments[0] = LP_BG_ATTACH_LOCAL;
    assert(lp_background_render_buffer(&bg, 0x00000000u, &mm, NULL, 0,
                                       buf_local, W, H, W * 4, LP_FILTER_FMT_RGBA8_PREMUL));
    assert(buf_local[0] >= 115 && buf_local[0] <= 140);
    assert(buf_local[2] >= 115 && buf_local[2] <= 140);
    uint8_t *bot_local = buf_local + (90 * W + 50) * 4;
    assert(bot_local[3] == 0);

    /* 3. fixed: box is at viewport y=[100..200] of viewport height 200 ->
     *    top pixel (y=0 -> vp y=100) is mid purple (R~128, B~128),
     *    bottom pixel (y=99 -> vp y=199.5) is nearly pure blue (R<=5, B>=250)! */
    bg.attachments[0] = LP_BG_ATTACH_FIXED;
    assert(lp_background_render_buffer(&bg, 0x00000000u, &mm, NULL, 0,
                                       buf_fixed, W, H, W * 4, LP_FILTER_FMT_RGBA8_PREMUL));
    assert(buf_fixed[0] >= 115 && buf_fixed[0] <= 140);
    assert(buf_fixed[2] >= 115 && buf_fixed[2] <= 140);
    uint8_t *bot_fixed = buf_fixed + (99 * W + 50) * 4;
    assert(bot_fixed[0] <= 5 && bot_fixed[2] >= 250 && bot_fixed[3] == 255);

    free(buf_scroll);
    free(buf_local);
    free(buf_fixed);
    printf("[m8a] background-attachment scroll/local/fixed pixel buffer tests: PASS\n");
}

static void run_unit_cascade_and_layout_tests(LpNativeEngine *engine, const char *unit_lpcss_path) {
    size_t len = 0;
    uint8_t *buf = read_file(unit_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "root");

    /* 1. contain: size -> height ignores 80px child */
    lc_add(&m, LC_CONTAINER, 10, 1, NULL, "c-size");
    lc_add(&m, LC_CONTAINER, 11, 10, NULL, "tall-child");

    /* 2. contain: inline-size inside inline-block -> width ignores 120px child, height wraps 80px child */
    lc_add(&m, LC_CONTAINER, 20, 1, NULL, "c-inline-size");
    lc_add(&m, LC_CONTAINER, 21, 20, NULL, "wide-tall-child");

    /* 3. contain: paint -> clips visible overflow, wraps float (BFC), traps position: fixed AND position: absolute */
    lc_add(&m, LC_CONTAINER, 30, 1, NULL, "c-paint");
    lc_add(&m, LC_CONTAINER, 31, 30, NULL, "fl-box");
    lc_add(&m, LC_CONTAINER, 32, 30, NULL, "fixed-child");
    lc_add(&m, LC_CONTAINER, 33, 30, NULL, "abs-child");

    /* 4. contain: layout -> BFC wraps float, traps position: fixed, does NOT clip visible overflow */
    lc_add(&m, LC_CONTAINER, 40, 1, NULL, "c-layout");
    lc_add(&m, LC_CONTAINER, 41, 40, NULL, "fl-box");
    lc_add(&m, LC_CONTAINER, 42, 40, NULL, "fixed-child");

    /* 5. contain: content & strict & multi-keyword */
    lc_add(&m, LC_CONTAINER, 50, 1, NULL, "c-content");
    lc_add(&m, LC_CONTAINER, 51, 1, NULL, "c-strict");
    lc_add(&m, LC_CONTAINER, 52, 1, NULL, "c-multi");

    /* 6. zoom: 1.5, 50%, 0 (identity), calc, nested 2 -> default -> 0.5, units, inherited lengths */
    lc_add(&m, LC_CONTAINER, 60, 1, NULL, "z-150");
    lc_add(&m, LC_CONTAINER, 61, 1, NULL, "z-50pct");
    lc_add(&m, LC_CONTAINER, 62, 1, NULL, "z-zero");
    lc_add(&m, LC_CONTAINER, 63, 1, NULL, "z-calc");

    lc_add(&m, LC_CONTAINER, 70, 1, NULL, "z-parent-2");
    lc_add(&m, LC_CONTAINER, 71, 70, NULL, "z-child-default");
    lc_add(&m, LC_CONTAINER, 72, 70, NULL, "z-child-half");
    lc_add(&m, LC_CONTAINER, 73, 70, NULL, "z-child-units");

    lc_add(&m, LC_CONTAINER, 80, 1, NULL, "z-inh-parent");
    lc_add(&m, LC_CONTAINER, 81, 80, NULL, "z-inh-child");

    /* 7. background-attachment, box-decoration-break, -webkit-text-decoration, mask-type,
     *    forced-color-adjust, font-smoothing, text-size-adjust, tap-highlight-color */
    lc_add(&m, LC_CONTAINER, 90, 1, NULL, "m8a-props-parent");
    lc_add(&m, LC_CONTAINER, 91, 90, NULL, "m8a-props-child");
    lc_add(&m, LC_CONTAINER, 92, 1, NULL, "m8a-aliases");
    lc_add(&m, LC_CONTAINER, 93, 1, NULL, "bg-attach-shorthand");

    /* 8. @supports positive & negative probes */
    lc_add(&m, LC_CONTAINER, 94, 1, NULL, "supports-probe");

    DiagCounter dc_valid = {0};
    dc_valid.print_all = true;
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &m,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = on_diag, .context = &dc_valid },
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    assert(dc_valid.count == 0);
    const LpStyledDocument *doc = lp_native_frame_document(frame);

    /* Assert contain: size */
    const LpLayoutNode *n10 = find_node(doc, 10);
    assert(n10 != NULL);
    assert(n10->style.contain_flags == LP_CONTAIN_SIZE);
    assert(feq(n10->height, 20.0f, 0.5f)); /* padding 8*2 + border 2*2, ignores 80px child */

    /* Assert contain: inline-size */
    const LpLayoutNode *n20 = find_node(doc, 20);
    assert(n20 != NULL);
    assert(n20->style.contain_flags == LP_CONTAIN_INLINE_SIZE);
    assert(feq(n20->width, 16.0f, 0.5f));  /* padding 6*2 + border 2*2, ignores 120px child */
    assert(feq(n20->height, 96.0f, 0.5f)); /* wraps 80px child */

    /* Assert contain: paint */
    const LpLayoutNode *n30 = find_node(doc, 30);
    const LpLayoutNode *n32 = find_node(doc, 32);
    const LpLayoutNode *n33 = find_node(doc, 33);
    assert(n30 && n32 && n33);
    assert(n30->style.contain_flags == LP_CONTAIN_PAINT);
    assert(lp_layout_used_overflow_x(n30) == LP_OVERFLOW_CLIP);
    assert(lp_layout_used_overflow_y(n30) == LP_OVERFLOW_CLIP);
    assert(n30->height >= 50.0f); /* BFC wraps 50px float */
    assert(!n32->in_fixed_layer); /* fixed child trapped inside contain: paint */
    assert(n32->host_parent == n30);
    assert(feq(n32->x, 12.0f, 0.5f) && feq(n32->y, 14.0f, 0.5f)); /* border 2 + left 10, border 2 + top 12 */
    assert(n33->host_parent == n30);

    /* Assert contain: layout */
    const LpLayoutNode *n40 = find_node(doc, 40);
    const LpLayoutNode *n42 = find_node(doc, 42);
    assert(n40 && n42);
    assert(n40->style.contain_flags == LP_CONTAIN_LAYOUT);
    assert(lp_layout_used_overflow_x(n40) == LP_OVERFLOW_VISIBLE);
    assert(lp_layout_used_overflow_y(n40) == LP_OVERFLOW_VISIBLE);
    assert(n40->height >= 50.0f); /* BFC wraps 50px float */
    assert(!n42->in_fixed_layer); /* fixed child trapped inside contain: layout */
    assert(n42->host_parent == n40);

    /* Assert contain: content / strict / multi */
    assert(find_node(doc, 50)->style.contain_flags == LP_CONTAIN_CONTENT);
    assert(find_node(doc, 51)->style.contain_flags == LP_CONTAIN_STRICT);
    assert(find_node(doc, 52)->style.contain_flags == (LP_CONTAIN_INLINE_SIZE | LP_CONTAIN_LAYOUT | LP_CONTAIN_STYLE));

    /* Assert zoom single values */
    const LpLayoutNode *n60 = find_node(doc, 60);
    assert(n60);
    assert(feq(n60->style.zoom, 1.5f, 0.001f));
    assert(feq(n60->style.effective_zoom, 1.5f, 0.001f));
    assert(feq(n60->style.unzoomed_font_size, 16.0f, 0.01f));
    assert(feq(n60->style.font_size, 24.0f, 0.01f));
    assert(feq(n60->width, 150.0f, 0.5f));   /* 100px * 1.5 */
    assert(feq(n60->height, 60.0f, 0.5f));   /* 40px * 1.5 */
    assert(feq(n60->style.border_top, 3.0f, 0.01f)); /* 2px * 1.5 */

    const LpLayoutNode *n61 = find_node(doc, 61);
    assert(n61 && feq(n61->style.zoom, 0.5f, 0.001f) && feq(n61->width, 50.0f, 0.5f) && feq(n61->height, 20.0f, 0.5f));

    const LpLayoutNode *n62 = find_node(doc, 62);
    assert(n62 && feq(n62->style.zoom, 1.0f, 0.001f) && feq(n62->width, 100.0f, 0.5f));

    const LpLayoutNode *n63 = find_node(doc, 63);
    assert(n63 && feq(n63->style.zoom, 1.25f, 0.001f) && feq(n63->width, 125.0f, 0.5f));

    /* Assert nested zoom & units */
    const LpLayoutNode *n70 = find_node(doc, 70);
    const LpLayoutNode *n71 = find_node(doc, 71);
    const LpLayoutNode *n72 = find_node(doc, 72);
    const LpLayoutNode *n73 = find_node(doc, 73);
    assert(n70 && n71 && n72 && n73);
    assert(feq(n70->style.effective_zoom, 2.0f, 0.001f) && feq(n70->width, 400.0f, 0.5f)); /* 200px * 2 */
    assert(feq(n71->style.zoom, 1.0f, 0.001f) && feq(n71->style.effective_zoom, 2.0f, 0.001f));
    assert(feq(n71->style.font_size, 32.0f, 0.01f)); /* NOT 64px! */
    assert(feq(n71->width, 100.0f, 0.5f)); /* 50px * 2 */
    assert(feq(n72->style.zoom, 0.5f, 0.001f) && feq(n72->style.effective_zoom, 1.0f, 0.001f));
    assert(feq(n72->style.font_size, 16.0f, 0.01f));
    assert(feq(n72->width, 50.0f, 0.5f));
    assert(feq(n73->width, 200.0f, 0.5f));   /* 50% of 400px */
    assert(feq(n73->height, 64.0f, 0.5f));   /* 2em at 32px zoomed font */
    assert(feq(lp_len_resolve(n73->style.padding_left, 400.0f), 64.0f, 0.5f)); /* 2rem * 2 */
    assert(feq(n73->style.border_top, 2.0f, 0.01f)); /* thin * 2 */

    /* Assert inherited physical length rescaling under child zoom: 1.5 */
    const LpLayoutNode *n81 = find_node(doc, 81);
    assert(n81);
    assert(feq(n81->style.letter_spacing, 3.0f, 0.01f));  /* 2px * 1.5 */
    assert(n81->style.line_height_kind == LP_LH_PX && feq(n81->style.line_height, 30.0f, 0.01f)); /* 20px * 1.5 */
    assert(feq(lp_len_resolve(n81->style.text_indent, 100.0f), 15.0f, 0.01f)); /* 10px * 1.5 */

    /* Assert remaining M8a properties & inheritance */
    const LpLayoutNode *n90 = find_node(doc, 90);
    const LpLayoutNode *n91 = find_node(doc, 91);
    const LpLayoutNode *n92 = find_node(doc, 92);
    const LpLayoutNode *n93 = find_node(doc, 93);
    assert(n90 && n91 && n92 && n93);
    assert(n90->style.bg.attachment_count == 3);
    assert(n90->style.bg.attachments[0] == LP_BG_ATTACH_FIXED);
    assert(n90->style.bg.attachments[1] == LP_BG_ATTACH_LOCAL);
    assert(n90->style.bg.attachments[2] == LP_BG_ATTACH_SCROLL);
    assert(n90->style.box_decoration_break == LP_BOX_DEC_CLONE);
    assert(n90->style.mask_type == LP_MASK_TYPE_ALPHA);
    assert(n90->style.forced_color_adjust == LP_FORCED_COLOR_NONE);
    assert(n90->style.webkit_font_smoothing == LP_FONT_SMOOTH_ANTIALIASED);
    assert(n90->style.moz_osx_font_smoothing == LP_MOZ_FONT_SMOOTH_GRAYSCALE);
    assert(feq(n90->style.text_size_adjust, 100.0f, 0.01f));
    assert(n90->style.webkit_tap_highlight_color == 0x33000000u);

    /* Non-inherited vs inherited on child n91 */
    assert(n91->style.box_decoration_break == LP_BOX_DEC_SLICE);
    assert(n91->style.mask_type == LP_MASK_TYPE_LUMINANCE);
    assert(n91->style.forced_color_adjust == LP_FORCED_COLOR_NONE);
    assert(n91->style.webkit_font_smoothing == LP_FONT_SMOOTH_ANTIALIASED);
    assert(n91->style.moz_osx_font_smoothing == LP_MOZ_FONT_SMOOTH_GRAYSCALE);
    assert(feq(n91->style.text_size_adjust, 100.0f, 0.01f));
    assert(n91->style.webkit_tap_highlight_color == 0x33000000u);

    /* Vendor aliases on n92 */
    assert(n92->style.box_decoration_break == LP_BOX_DEC_CLONE);
    assert(feq(n92->style.text_size_adjust, 0.0f, 0.01f)); /* -webkit-text-size-adjust: none */
    assert((n92->style.text_decoration & LP_TD_UNDERLINE) != 0);
    assert(n92->style.text_decoration_style == LP_TDS_WAVY);
    assert(n92->style.text_decoration_color == 0xFFEF4444u);

    /* background shorthand emitting background-attachment */
    assert(n93->style.bg.attachment_count == 1 && n93->style.bg.attachments[0] == LP_BG_ATTACH_FIXED);
    run_bg_attachment_pixel_tests(&n93->style.bg);

    /* @supports positive & negative checks */
    const LpLayoutNode *n94 = find_node(doc, 94);
    assert(n94 && feq(n94->style.opacity, 0.93f, 0.005f));

    lp_native_frame_release(frame);
    lp_mirror_free(&m);

    /* Diagnostics check on invalid literals */
    {
        LpViewMirror mi;
        lp_mirror_init(&mi);
        lc_add(&mi, LC_CONTAINER, 1, -1, NULL, "root");
        lc_add(&mi, LC_CONTAINER, 10, 1, NULL, "m8a-invalid");
        DiagCounter dc_inv = {0};
        LpNativeFrameRequest reqi = {
            .host_epoch = {1, 1, 2},
            .mirror = &mi,
            .stylesheet = sheet,
            .viewport = vp,
            .interaction = &inter,
            .diagnostics = { .sink = on_diag, .context = &dc_inv },
        };
        LpNativeFrame *fi = NULL;
        assert(lp_native_frame_build(engine, &reqi, &fi, NULL, &err) == LP_NATIVE_READY);
        assert(dc_inv.count >= 10);
        assert(dc_inv.no_consumer == 0);
        const LpLayoutNode *ni = find_node(lp_native_frame_document(fi), 10);
        assert(ni && ni->style.contain_flags == LP_CONTAIN_NONE && feq(ni->style.zoom, 1.0f, 0.001f));
        lp_native_frame_release(fi);
        lp_mirror_free(&mi);
    }

    lp_native_stylesheet_release(sheet);
    printf("[m8a] cascade, containment, zoom, aliases, @supports, and invalid-literal diagnostics: PASS\n");
}

static void run_tw4_zero_diag_test(LpNativeEngine *engine, const char *tw_lpcss_path) {
    if (!tw_lpcss_path || !*tw_lpcss_path) return;
    size_t len = 0;
    uint8_t *buf = read_file(tw_lpcss_path, &len);
    assert(buf && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    assert(lp_native_stylesheet_parse(buf, len, &sheet, &err) == LP_NATIVE_READY);
    free(buf);

    LpViewMirror m;
    lp_mirror_init(&m);
    lc_add(&m, LC_CONTAINER, 1, -1, NULL, "");
    lc_add(&m, LC_BUTTON,    2, 1, NULL, "");
    lc_add(&m, LC_INPUT,     3, 1, NULL, "");
    lc_add(&m, LC_TEXT,      4, 1, "Hello Tailwind v4.3.5", "");

    const char *m8a_classes[] = {
        "contain-none", "contain-content", "contain-strict", "contain-size",
        "contain-inline-size", "contain-layout", "contain-style", "contain-paint",
        "bg-fixed", "bg-local", "bg-scroll",
        "box-decoration-clone", "box-decoration-slice",
        "mask-type-alpha", "mask-type-luminance",
        "forced-color-adjust-none", "forced-color-adjust-auto",
        "antialiased", "subpixel-antialiased",
        "[zoom:1.5]", "[-webkit-text-decoration:underline]"
    };
    const size_t ncls = sizeof(m8a_classes) / sizeof(m8a_classes[0]);
    for (size_t i = 0; i < ncls; i++) {
        lc_add(&m, LC_CONTAINER, (int64_t)(100 + i), 1, NULL, m8a_classes[i]);
    }

    DiagCounter dc = {0};
    dc.print_all = true;
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 3},
        .mirror = &m,
        .stylesheet = sheet,
        .viewport = vp,
        .interaction = &inter,
        .diagnostics = { .sink = on_diag, .context = &dc },
    };
    LpNativeFrame *frame = NULL;
    assert(lp_native_frame_build(engine, &req, &frame, NULL, &err) == LP_NATIVE_READY);

    if (dc.count != 0) {
        fprintf(stderr, "FAIL: Tailwind v4.3.5 Preflight + M8a utilities emitted %d diagnostics (expected 0)!\n", dc.count);
        abort();
    }

    const LpStyledDocument *doc = lp_native_frame_document(frame);
    /* Verify Preflight html/root inherited values */
    const LpLayoutNode *n1 = find_node(doc, 1);
    assert(n1 && feq(n1->style.text_size_adjust, 100.0f, 0.01f));
    assert(n1->style.webkit_tap_highlight_color == 0x00000000u);

    /* Verify M8a Tailwind v4 utilities */
    assert(find_node(doc, 101)->style.contain_flags == LP_CONTAIN_CONTENT);
    assert(find_node(doc, 102)->style.contain_flags == LP_CONTAIN_STRICT);
    assert(find_node(doc, 108)->style.bg.attachment_count == 1 && find_node(doc, 108)->style.bg.attachments[0] == LP_BG_ATTACH_FIXED);
    assert(find_node(doc, 109)->style.bg.attachment_count == 1 && find_node(doc, 109)->style.bg.attachments[0] == LP_BG_ATTACH_LOCAL);
    assert(find_node(doc, 111)->style.box_decoration_break == LP_BOX_DEC_CLONE);
    assert(find_node(doc, 113)->style.mask_type == LP_MASK_TYPE_ALPHA);
    assert(find_node(doc, 115)->style.forced_color_adjust == LP_FORCED_COLOR_NONE);
    assert(find_node(doc, 117)->style.webkit_font_smoothing == LP_FONT_SMOOTH_ANTIALIASED);
    assert(find_node(doc, 117)->style.moz_osx_font_smoothing == LP_MOZ_FONT_SMOOTH_GRAYSCALE);
    assert(feq(find_node(doc, 119)->style.zoom, 1.5f, 0.001f));
    assert((find_node(doc, 120)->style.text_decoration & LP_TD_UNDERLINE) != 0);

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(sheet);
    lp_mirror_free(&m);
    printf("[m8a] real minified Tailwind CSS v4.3.5 Preflight + M8a utilities: LITERALLY 0 diagnostics! PASS\n");
}

int main(int argc, char **argv) {
    assert(argc >= 2);

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    LpNativeError err;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);

    run_unit_cascade_and_layout_tests(engine, argv[1]);
    if (argc >= 3 && argv[2] && *argv[2]) {
        run_tw4_zero_diag_test(engine, argv[2]);
    }

    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    printf("M8A_ALL_UNIT_TESTS_PASSED\n");
    return 0;
}
