/*
 * M8n CSS Scroll-Driven Animations Level 1
 * 12-Panel Headless Cairo vs Chrome 159 DPR 2 Visual Parity Oracle (1280x960)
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

    /* P1: scroll(nearest block) at 25% and 75% (translateX + bg-color + opacity) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "sc p1-sc1");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 103, 101, NULL, "bar p1-b1");
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "sp-320");
    lc_add(&app.mirror, LC_CONTAINER, 105, 100, NULL, "sc p1-sc2");
    lc_add(&app.mirror, LC_CONTAINER, 106, 105, NULL, "sp-300");
    lc_add(&app.mirror, LC_CONTAINER, 107, 105, NULL, "bar p1-b2");
    lc_add(&app.mirror, LC_CONTAINER, 108, 105, NULL, "sp-120");

    /* P2: scroll(nearest inline), scroll(nearest x), scroll(self inline) */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "sc-h p2-sc");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "hsp-240");
    lc_add(&app.mirror, LC_CONTAINER, 113, 111, NULL, "p2-col");
    lc_add(&app.mirror, LC_CONTAINER, 114, 113, NULL, "bar p2-inl");
    lc_add(&app.mirror, LC_CONTAINER, 115, 113, NULL, "bar p2-x");
    lc_add(&app.mirror, LC_CONTAINER, 116, 111, NULL, "hsp-180");

    /* P3: view() cover vs contain on short subject */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "sc p3-sc1");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 123, 121, NULL, "p3-cov");
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 125, 120, NULL, "sc p3-sc2");
    lc_add(&app.mirror, LC_CONTAINER, 126, 125, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 127, 125, NULL, "p3-con");
    lc_add(&app.mirror, LC_CONTAINER, 128, 125, NULL, "sp-200");

    /* P4: view() entry & exit */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "sc p4-sc1");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 133, 131, NULL, "p4-ent");
    lc_add(&app.mirror, LC_CONTAINER, 134, 131, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 135, 130, NULL, "sc p4-sc2");
    lc_add(&app.mirror, LC_CONTAINER, 136, 135, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 137, 135, NULL, "p4-ext");
    lc_add(&app.mirror, LC_CONTAINER, 138, 135, NULL, "sp-200");

    /* P5: view() tall subject (h=120 > clientH=80) entry-crossing, exit-crossing, contain */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-row");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "sc p5-sc");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 144, 142, NULL, "p5-tall-ec");
    lc_add(&app.mirror, LC_CONTAINER, 145, 142, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 146, 141, NULL, "sc p5-sc");
    lc_add(&app.mirror, LC_CONTAINER, 147, 146, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 148, 146, NULL, "p5-tall-xc");
    lc_add(&app.mirror, LC_CONTAINER, 149, 146, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 150, 141, NULL, "sc p5-sc");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 152, 150, NULL, "p5-tall-cn");
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "sp-200");

    /* P6: view(block 16px 8px) vs view(block auto 8px) + scroll-padding-top: 16px */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "sc p6-sc1");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "p6-ins");
    lc_add(&app.mirror, LC_CONTAINER, 164, 161, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 165, 160, NULL, "sc p6-sc2");
    lc_add(&app.mirror, LC_CONTAINER, 166, 165, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 167, 165, NULL, "p6-auto");
    lc_add(&app.mirror, LC_CONTAINER, 168, 165, NULL, "sp-200");

    /* P7: Named scroll-timeline across nested scroller */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "sc p7-outer");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "sp-120");
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "sc p7-inner");
    lc_add(&app.mirror, LC_CONTAINER, 174, 173, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 175, 173, NULL, "bar p7-use-outer");
    lc_add(&app.mirror, LC_CONTAINER, 176, 173, NULL, "bar p7-use-inner");
    lc_add(&app.mirror, LC_CONTAINER, 177, 173, NULL, "sp-100");
    lc_add(&app.mirror, LC_CONTAINER, 178, 171, NULL, "sp-160");

    /* P8: timeline-scope hoisting descendant scroll-timeline & view-timeline to sibling bars */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "bar p8-bar-sc");
    lc_add(&app.mirror, LC_CONTAINER, 182, 180, NULL, "bar p8-bar-vt");
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, NULL, "p8-sc-row");
    lc_add(&app.mirror, LC_CONTAINER, 184, 183, NULL, "sc p8-sc-src");
    lc_add(&app.mirror, LC_CONTAINER, 185, 184, NULL, "sp-240");
    lc_add(&app.mirror, LC_CONTAINER, 186, 183, NULL, "sc p8-vt-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 187, 186, NULL, "sp-80");
    lc_add(&app.mirror, LC_CONTAINER, 188, 186, NULL, "p8-vt-src");
    lc_add(&app.mirror, LC_CONTAINER, 189, 186, NULL, "sp-120");

    /* P9: animation-range offsets (px, %, entry..exit) */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "bar p9-b-px");
    lc_add(&app.mirror, LC_CONTAINER, 192, 190, NULL, "bar p9-b-pct");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, NULL, "bar p9-b-v");
    lc_add(&app.mirror, LC_CONTAINER, 194, 190, NULL, "sc p9-sc-src");
    lc_add(&app.mirror, LC_CONTAINER, 195, 194, NULL, "sp-240");
    lc_add(&app.mirror, LC_CONTAINER, 196, 190, NULL, "sc p9-vt-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 197, 196, NULL, "sp-80");
    lc_add(&app.mirror, LC_CONTAINER, 198, 196, NULL, "p9-vt-src");
    lc_add(&app.mirror, LC_CONTAINER, 199, 196, NULL, "sp-120");

    /* P10: fill-mode (none vs both), reverse, 2 alternate, steps(4, end) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "bar p10-none");
    lc_add(&app.mirror, LC_CONTAINER, 202, 200, NULL, "bar p10-rev");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, NULL, "bar p10-alt");
    lc_add(&app.mirror, LC_CONTAINER, 204, 200, NULL, "bar p10-steps");
    lc_add(&app.mirror, LC_CONTAINER, 205, 200, NULL, "sc p10-src");
    lc_add(&app.mirror, LC_CONTAINER, 206, 205, NULL, "sp-240");

    /* P11: Inactive timelines (none, no-overflow, duplicate scope) + 6 @supports dots */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "bar p11-none");
    lc_add(&app.mirror, LC_CONTAINER, 212, 210, NULL, "bar p11-dup");
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, NULL, "sc p11-dup-src");
    lc_add(&app.mirror, LC_CONTAINER, 214, 213, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 215, 210, NULL, "sc p11-dup-src");
    lc_add(&app.mirror, LC_CONTAINER, 216, 215, NULL, "sp-200");
    lc_add(&app.mirror, LC_CONTAINER, 217, 210, NULL, "p11-dots");
    lc_add(&app.mirror, LC_CONTAINER, 218, 217, NULL, "dot s-scroll");
    lc_add(&app.mirror, LC_CONTAINER, 219, 217, NULL, "dot s-view");
    lc_add(&app.mirror, LC_CONTAINER, 220, 217, NULL, "dot s-auto");
    lc_add(&app.mirror, LC_CONTAINER, 221, 217, NULL, "dot s-range");
    lc_add(&app.mirror, LC_CONTAINER, 222, 217, NULL, "dot s-scope");
    lc_add(&app.mirror, LC_CONTAINER, 223, 217, NULL, "dot s-bad");

    /* P12: Live minified Tailwind CSS v4.3.5 arbitrary scroll-driven utilities */
    lc_add(&app.mirror, LC_CONTAINER, 230, 1, NULL, "panel p12 [timeline-scope:--tw-p12]");
    lc_add(&app.mirror, LC_CONTAINER, 231, 230, NULL, "w-[36px] h-[16px] rounded bg-emerald-500 mt-[8px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:--tw-p12]");
    lc_add(&app.mirror, LC_CONTAINER, 232, 230, NULL, "w-[172px] h-[34px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none] [scroll-timeline-name:--tw-p12] [scroll-timeline-axis:block]");
    lc_add(&app.mirror, LC_CONTAINER, 233, 232, NULL, "h-[100px]");
    lc_add(&app.mirror, LC_CONTAINER, 234, 232, NULL, "w-[36px] h-[16px] rounded bg-sky-500 mt-[9px] ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:scroll()]");
    lc_add(&app.mirror, LC_CONTAINER, 235, 232, NULL, "h-[109px]");
    lc_add(&app.mirror, LC_CONTAINER, 236, 230, NULL, "w-[172px] h-[30px] mt-[6px] ml-[8px] overflow-y-auto rounded bg-slate-100 [scrollbar-width:none]");
    lc_add(&app.mirror, LC_CONTAINER, 237, 236, NULL, "h-[40px]");
    lc_add(&app.mirror, LC_CONTAINER, 238, 236, NULL, "w-[36px] h-[16px] rounded bg-amber-500 ml-[8px] [animation-name:p12-tw] [animation-duration:auto] [animation-timing-function:linear] [animation-fill-mode:both] [animation-timeline:view()] [animation-range:entry_10%_exit_90%]");
    lc_add(&app.mirror, LC_CONTAINER, 239, 236, NULL, "h-[60px]");

    /* Deterministic scroll offsets matching oracle.html script */
    LpScrollState scrolls[] = {
        { 101, 0, 100 },  /* P1 sc1: max=400, 25% */
        { 105, 0, 300 },  /* P1 sc2: max=400, 75% */
        { 111, 240, 0 },  /* P2 sc:  max=400, 60% */
        { 121, 0, 88 },   /* P3 cov: h=40, sp=100, item=24, cover=[60,124], at 88 -> 28/64 = 43.75% */
        { 125, 0, 92 },   /* P3 con: h=40, sp=100, item=24, contain=[84,100], at 92 -> 8/16 = 50% */
        { 131, 0, 72 },   /* P4 ent: h=40, sp=100, item=24, entry=[60,84], at 72 -> 50% */
        { 135, 0, 112 },  /* P4 ext: h=40, sp=100, item=24, exit=[100,124], at 112 -> 50% */
        { 142, 0, 80 },   /* P5 ec:  h=80, sp=100, item=120, ec=[20,140], at 80 -> 50% */
        { 146, 0, 160 },  /* P5 xc:  h=80, sp=100, item=120, xc=[100,220], at 160 -> 50% */
        { 150, 0, 120 },  /* P5 cn:  h=80, sp=100, item=120, contain=[100,140], at 120 -> 50% */
        { 161, 0, 90 },   /* P6 ins: h=40, ins=(16,8), sp=100, item=20, cover=[68,104], at 90 -> 22/36 */
        { 165, 0, 90 },   /* P6 auto: identical via scroll-padding-top:16px */
        { 171, 0, 120 },  /* P7 outer: h=84, content=120+44+160=324, max=240, 120 -> 50% */
        { 173, 0, 100 },  /* P7 inner: h=44, content=100+14+4+14+100=232, max=188, 100 -> 53.2% */
        { 184, 0, 150 },  /* P8 sc: h=40, sp=240, max=200, 150 -> 75% */
        { 186, 0, 75 },   /* P8 vt: h=40, sp=80, item=20, cover=[40,100], 75 -> 35/60 */
        { 194, 0, 120 },  /* P9 sc: h=40, sp=240, max=200; 40..160 -> 80/120=66.7%; 25%..75% (50..150) -> 70/100=70% */
        { 196, 0, 70 },   /* P9 vt: h=40, sp=80, item=20, entry=[40,60], exit=[80,100], entry 20% (44)..exit 80% (96) -> 26/52 = 50% */
        { 205, 0, 75 },   /* P10 sc: h=40, sp=240, max=200, 75 -> 37.5% */
        { 213, 0, 100 },  /* P11 dup1 */
        { 215, 0, 100 },  /* P11 dup2 */
        { 232, 0, 100 },  /* P12 tw sc: h=34, content=100+9+16+109=234, max=200, 100 -> 50% */
        { 236, 0, 33 },   /* P12 tw vt: h=30, sp=40, item=16, entry=[10,26] 10%=11.6, exit=[40,56] 90%=54.4 -> (33-11.6)/42.8 = 50% */
    };

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 814, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.scrolls = scrolls;
    req.scroll_count = sizeof(scrolls) / sizeof(scrolls[0]);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        assert(host_reader.held);
        LpNativeCanvasView canvas;
        memset(&canvas, 0, sizeof(canvas));
        assert(lp_native_frame_canvas(app.frame, &canvas) == LP_NATIVE_READY);
        cairo_set_source_rgba(cr,
            ((canvas.background_color >> 16) & 0xff) / 255.0,
            ((canvas.background_color >> 8) & 0xff) / 255.0,
            (canvas.background_color & 0xff) / 255.0,
            ((canvas.background_color >> 24) & 0xff) / 255.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_root(app.frame));
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surface, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
