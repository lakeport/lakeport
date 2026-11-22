/*
 * M8i CSS Cascade Level 6 @scope & :scope — 12-Panel Headless Cairo vs Chrome 159 DPR 2 Oracle
 * Renders a single 640x480@2x PNG containing 12 panels covering:
 *   P1  : Basic @scope + direct declarations (0,0,0) + implicit :where(:scope) + :scope > .direct + outside miss
 *   P2  : & nesting selector (0,0,0) vs unscoped (0,1,0), and :scope (0,1,0) + prox 0 vs unscoped (0,1,0)
 *   P3  : Donut scope (@scope (.donut-card) to (.slot)) + nested re-entry (@scope (.rcard) to (.rcard))
 *   P4  : Limit selector semantics: to (:scope > .stop) vs grandchild .stop, and empty to (:scope)
 *   P5  : Scoping proximity beats source order (.dark > .light > .prox-box vs .light > .dark > .prox-box)
 *   P6  : Cascade priority: specificity > proximity, @layer > proximity, !important does NOT invert proximity
 *   P7  : Relative combinators (> .c1, + .c2, ~ .c3) + scoped equal-spec beating later unscoped rule
 *   P8  : Nested @scope (depth 2) + outer limit exclusion inside inner scope (scope_probe6) + orphan inner
 *   P9  : Nested @scope inside style rule (.host-nest { @scope (&) to (.stop) }) + @media/@supports @scope
 *   P10 : Pseudo-elements (:scope::before, .ps-kid::after) & custom properties inside @scope
 *   P11 : Prelude-less @scope (external stylesheet document root) + multi-root list + standalone :scope
 *   P12 : Multiple matching ancestor roots (min proximity) + live minified Tailwind CSS v4.3.5 inside @scope
 */
#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>

static LpTextMeasurer *test_pango_create(float d, float s, const char *fonts_dir) {
    LpTextMeasurer *tm = NULL;
    LpPangoFontDirectory fdir = { fonts_dir, false };
    LpPangoFontConfig fcfg = { true, &fdir, fonts_dir ? 1u : 0u };
    assert(lp_measurer_create(d, s, fonts_dir ? &fcfg : NULL, &tm, NULL) == LP_PANGO_READY);
    return tm;
}

#define LAKEPORT_HOST_NO_MAIN 1
#include "../lakeport_linux_host.c"
#include "layout_canonical_fixture.h"

static void no_runtime(void) { fputs("unexpected session call in oracle test\n", stderr); abort(); }
uint32_t lp_open(void) { no_runtime(); return 0; }
int32_t lp_release(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_glue_abi(void) { no_runtime(); return 0; }
uint32_t lp_wire_schema(void) { no_runtime(); return 0; }
uint32_t lp_ptr_bytes(void) { no_runtime(); return 0; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_init(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
int32_t lp_dispose(uint32_t h) { (void)h; no_runtime(); return LP_E_CONTRACT; }
int32_t lp_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { no_runtime(); return 0; }
uint32_t lp_in_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_public_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_held_cap(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t b) { (void)h; (void)i; (void)p; (void)b; no_runtime(); return LP_E_CONTRACT; }
uintptr_t lp_in_buf(uint32_t h) { (void)h; no_runtime(); return 0; }
int32_t lp_dispatch(uint32_t h, uint32_t a, uint32_t b, uint32_t c) { (void)h; (void)a; (void)b; (void)c; no_runtime(); return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t h) { (void)h; no_runtime(); return 0; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; no_runtime(); return 0; }

int main(int argc, char **argv) {
    if (argc != 5) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <base_dir> <fonts_dir> <out.png>\n", argv[0]);
        return 2;
    }
    const char *lpcss_path = argv[1];
    const char *base_dir   = argv[2];
    const char *fonts_dir  = argv[3];
    const char *out_png    = argv[4];

    const int css_w = 640, css_h = 480, dpr = 2;
    HostApp app;
    memset(&app, 0, sizeof(app));
    app.cfg.headless = true;
    app.cfg.anim_time_ms = -1;
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
    app.vp = lp_viewport_make((float)css_w, (float)css_h, (float)dpr, 1.0f, false);
    app.measurer = test_pango_create((float)dpr, 1.0f, fonts_dir);
    assert(app.measurer);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError error;
    assert(lp_native_engine_create(&cb, &app.engine, &error) == LP_NATIVE_READY);

    size_t length = 0;
    uint8_t *css = read_entire_file(lpcss_path, &length);
    assert(css && length > 0);
    assert(lp_native_stylesheet_parse(css, length, &app.styles, &error) == LP_NATIVE_READY);
    free(css);
    assert(lp_measurer_register_font_faces(app.measurer, lp_native_stylesheet_css(app.styles), app.vp, base_dir) == LP_PANGO_READY);

    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* P1: Basic @scope + direct decl (0,0,0) + implicit :where(:scope) + :scope > .direct + outside miss */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "p1-card row");
    lc_add(&app.mirror, LC_CONTAINER, 103, 102, NULL, "sm-swatch p1-item");
    lc_add(&app.mirror, LC_CONTAINER, 104, 102, NULL, "sm-swatch p1-direct");
    lc_add(&app.mirror, LC_CONTAINER, 105, 101, NULL, "sm-swatch p1-item");

    /* P2: & (0,0,0) vs unscoped (0,1,0) and :scope (0,1,0) + prox 0 vs unscoped (0,1,0) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "big-swatch p2-root");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "big-swatch p2-root2");

    /* P3: Donut scope + nested re-entry */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "donut-card row");
    lc_add(&app.mirror, LC_CONTAINER, 123, 122, NULL, "xs-swatch d-box");
    lc_add(&app.mirror, LC_CONTAINER, 124, 122, NULL, "d-slot");
    lc_add(&app.mirror, LC_CONTAINER, 125, 124, NULL, "xs-swatch d-box");
    lc_add(&app.mirror, LC_CONTAINER, 126, 121, NULL, "rcard row");
    lc_add(&app.mirror, LC_CONTAINER, 127, 126, NULL, "xs-swatch rbox");
    lc_add(&app.mirror, LC_CONTAINER, 128, 126, NULL, "rcard");
    lc_add(&app.mirror, LC_CONTAINER, 129, 128, NULL, "xs-swatch rbox");

    /* P4: Limit selector semantics: to (:scope > .stop) vs grandchild .stop, and empty to (:scope) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "lim-a row");
    lc_add(&app.mirror, LC_CONTAINER, 133, 132, NULL, "stop");
    lc_add(&app.mirror, LC_CONTAINER, 134, 133, NULL, "tri-swatch lim-t");
    lc_add(&app.mirror, LC_CONTAINER, 135, 132, NULL, "wrap");
    lc_add(&app.mirror, LC_CONTAINER, 136, 135, NULL, "stop");
    lc_add(&app.mirror, LC_CONTAINER, 137, 136, NULL, "tri-swatch lim-t");
    lc_add(&app.mirror, LC_CONTAINER, 138, 131, NULL, "lim-self");
    lc_add(&app.mirror, LC_CONTAINER, 139, 138, NULL, "tri-swatch lim-t");

    /* P5: Scoping proximity beats source order */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "dark");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "light");
    lc_add(&app.mirror, LC_CONTAINER, 144, 143, NULL, "big-swatch prox-box");
    lc_add(&app.mirror, LC_CONTAINER, 145, 141, NULL, "light");
    lc_add(&app.mirror, LC_CONTAINER, 146, 145, NULL, "dark");
    lc_add(&app.mirror, LC_CONTAINER, 147, 146, NULL, "big-swatch prox-box");

    /* P6: Specificity, @layer, !important vs proximity */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "outer-c");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "inner-c row");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, NULL, "tri-swatch box-sp");
    lc_add(&app.mirror, LC_CONTAINER, 154, 152, NULL, "tri-swatch box-ly");
    lc_add(&app.mirror, LC_CONTAINER, 155, 152, NULL, "tri-swatch box-im");

    /* P7: Relative combinators (> .c1, + .c2, ~ .c3) + scoped vs later unscoped */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "rel-root row");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "q-swatch c1");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "q-swatch c2");
    lc_add(&app.mirror, LC_CONTAINER, 164, 161, NULL, "q-swatch c3");
    lc_add(&app.mirror, LC_CONTAINER, 165, 161, NULL, "q-swatch eq-box");

    /* P8: Nested @scope (depth 2) + outer limit inside inner + orphan inner */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "n-outer row");
    lc_add(&app.mirror, LC_CONTAINER, 173, 172, NULL, "n-inner row");
    lc_add(&app.mirror, LC_CONTAINER, 174, 173, NULL, "tri-swatch leaf");
    lc_add(&app.mirror, LC_CONTAINER, 175, 173, NULL, "n-stop");
    lc_add(&app.mirror, LC_CONTAINER, 176, 175, NULL, "tri-swatch leaf");
    lc_add(&app.mirror, LC_CONTAINER, 177, 171, NULL, "n-inner");
    lc_add(&app.mirror, LC_CONTAINER, 178, 177, NULL, "tri-swatch leaf");

    /* P9: Nested @scope inside style rule + @media/@supports @scope */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "host-nest row");
    lc_add(&app.mirror, LC_CONTAINER, 183, 182, NULL, "tri-swatch kid");
    lc_add(&app.mirror, LC_CONTAINER, 184, 182, NULL, "stop");
    lc_add(&app.mirror, LC_CONTAINER, 185, 184, NULL, "tri-swatch kid");
    lc_add(&app.mirror, LC_CONTAINER, 186, 181, NULL, "cond-root");
    lc_add(&app.mirror, LC_CONTAINER, 187, 186, NULL, "tri-swatch kid");

    /* P10: Pseudo-elements & custom properties inside @scope */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "ps-root");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "ps-kid");

    /* P11: Prelude-less @scope + multi-root list + standalone :scope */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "tri-swatch preludeless");
    lc_add(&app.mirror, LC_CONTAINER, 203, 201, NULL, "mr-b");
    lc_add(&app.mirror, LC_CONTAINER, 204, 203, NULL, "tri-swatch mr-t");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "tri-swatch sc-desc");

    /* P12: Multiple matching ancestor roots (min proximity) + live minified TW4 */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "dup");
    lc_add(&app.mirror, LC_CONTAINER, 213, 212, NULL, "mid");
    lc_add(&app.mirror, LC_CONTAINER, 214, 213, NULL, "dup");
    lc_add(&app.mirror, LC_CONTAINER, 215, 214, NULL, "big-swatch dup-t");
    lc_add(&app.mirror, LC_CONTAINER, 216, 211, NULL, "tw-scope");
    lc_add(&app.mirror, LC_CONTAINER, 217, 216, NULL, "tw-card rounded-lg bg-white p-2");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
        .diagnostics = { NULL, NULL },
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(&app, cr, css_w, css_h));
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    cairo_surface_destroy(surf);

    lp_native_frame_release(app.frame);
    lp_mirror_free(&app.mirror);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    return 0;
}
