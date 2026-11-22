/*
 * M8t CSS Container scroll-state() Queries
 * (container-type: scroll-state / inline-size scroll-state / size scroll-state,
 *  @container scroll-state(scrollable|stuck|snapped), RTL & vertical-rl logical edges,
 *  nesting/self-exclusion/::before, compound/named/style(), live Tailwind v4.3.5)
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

    /* P1: Vertical scrollable @ 0, mid(60), max(124) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "p1-sc p1-a");
    lc_add(&app.mirror, LC_CONTAINER, 103, 102, NULL, "p1-tall");
    lc_add(&app.mirror, LC_CONTAINER, 104, 103, NULL, "p1-pin");
    lc_add(&app.mirror, LC_CONTAINER, 105, 104, NULL, "bar b-top");
    lc_add(&app.mirror, LC_CONTAINER, 106, 104, NULL, "bar b-bot");
    lc_add(&app.mirror, LC_CONTAINER, 107, 104, NULL, "bar b-blk");
    lc_add(&app.mirror, LC_CONTAINER, 108, 101, NULL, "p1-sc p1-b");
    lc_add(&app.mirror, LC_CONTAINER, 109, 108, NULL, "p1-tall");
    lc_add(&app.mirror, LC_CONTAINER, 110, 109, NULL, "p1-pin");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "bar b-top");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "bar b-bot");
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "bar b-blk");
    lc_add(&app.mirror, LC_CONTAINER, 114, 101, NULL, "p1-sc p1-c");
    lc_add(&app.mirror, LC_CONTAINER, 115, 114, NULL, "p1-tall");
    lc_add(&app.mirror, LC_CONTAINER, 116, 115, NULL, "p1-pin");
    lc_add(&app.mirror, LC_CONTAINER, 117, 116, NULL, "bar b-top");
    lc_add(&app.mirror, LC_CONTAINER, 118, 116, NULL, "bar b-bot");
    lc_add(&app.mirror, LC_CONTAINER, 119, 116, NULL, "bar b-blk");

    /* P2: Horizontal scrollable @ 0 & max(80) + overflow hidden vs clip vs auto-fit */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "p2-h p2-h1");
    lc_add(&app.mirror, LC_CONTAINER, 123, 122, NULL, "p2-wide");
    lc_add(&app.mirror, LC_CONTAINER, 124, 123, NULL, "p2-hpin");
    lc_add(&app.mirror, LC_CONTAINER, 125, 124, NULL, "hbar h-left");
    lc_add(&app.mirror, LC_CONTAINER, 126, 124, NULL, "hbar h-right");
    lc_add(&app.mirror, LC_CONTAINER, 127, 121, NULL, "p2-h p2-h2");
    lc_add(&app.mirror, LC_CONTAINER, 128, 127, NULL, "p2-wide");
    lc_add(&app.mirror, LC_CONTAINER, 129, 128, NULL, "p2-hpin");
    lc_add(&app.mirror, LC_CONTAINER, 130, 129, NULL, "hbar h-left");
    lc_add(&app.mirror, LC_CONTAINER, 131, 129, NULL, "hbar h-right");
    lc_add(&app.mirror, LC_CONTAINER, 132, 121, NULL, "p2-ov p2-ov-hid");
    lc_add(&app.mirror, LC_CONTAINER, 133, 132, NULL, "p2-tall");
    lc_add(&app.mirror, LC_CONTAINER, 134, 133, NULL, "ov-dot");
    lc_add(&app.mirror, LC_CONTAINER, 135, 121, NULL, "p2-ov p2-ov-clp");
    lc_add(&app.mirror, LC_CONTAINER, 136, 135, NULL, "p2-tall");
    lc_add(&app.mirror, LC_CONTAINER, 137, 136, NULL, "ov-dot");
    lc_add(&app.mirror, LC_CONTAINER, 138, 121, NULL, "p2-ov p2-ov-fit");
    lc_add(&app.mirror, LC_CONTAINER, 139, 138, NULL, "p2-short");
    lc_add(&app.mirror, LC_CONTAINER, 140, 139, NULL, "ov-dot");

    /* P3: stuck:top boundary@0 vs stuck@48 + self-exclusion + ::before */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "p3-sc p3-a");
    lc_add(&app.mirror, LC_CONTAINER, 153, 152, NULL, "p3-hdr");
    lc_add(&app.mirror, LC_CONTAINER, 154, 153, NULL, "p3-badge");
    lc_add(&app.mirror, LC_CONTAINER, 155, 152, NULL, "p3-body");
    lc_add(&app.mirror, LC_CONTAINER, 156, 151, NULL, "p3-sc p3-b");
    lc_add(&app.mirror, LC_CONTAINER, 157, 156, NULL, "p3-hdr");
    lc_add(&app.mirror, LC_CONTAINER, 158, 157, NULL, "p3-badge");
    lc_add(&app.mirror, LC_CONTAINER, 159, 156, NULL, "p3-body");

    /* P4: stuck:bottom (@0 stuck vs @max unstuck) + stuck:left (@48 stuck) */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "p4-sc p4-a");
    lc_add(&app.mirror, LC_CONTAINER, 163, 162, NULL, "p4-sp");
    lc_add(&app.mirror, LC_CONTAINER, 164, 162, NULL, "p4-ftr");
    lc_add(&app.mirror, LC_CONTAINER, 165, 164, NULL, "p4-bdot");
    lc_add(&app.mirror, LC_CONTAINER, 166, 161, NULL, "p4-sc p4-b");
    lc_add(&app.mirror, LC_CONTAINER, 167, 166, NULL, "p4-sp");
    lc_add(&app.mirror, LC_CONTAINER, 168, 166, NULL, "p4-ftr");
    lc_add(&app.mirror, LC_CONTAINER, 169, 168, NULL, "p4-bdot");
    lc_add(&app.mirror, LC_CONTAINER, 170, 161, NULL, "p4-sch p4-c");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p4-track");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "p4-left");
    lc_add(&app.mirror, LC_CONTAINER, 173, 172, NULL, "p4-ldot");

    /* P5: 1D vertical mandatory scroll-snap (item0@0 vs item1@44) */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "p5-sc p5-a");
    lc_add(&app.mirror, LC_CONTAINER, 183, 182, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 184, 183, NULL, "p5-card");
    lc_add(&app.mirror, LC_CONTAINER, 185, 182, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 186, 185, NULL, "p5-card");
    lc_add(&app.mirror, LC_CONTAINER, 187, 182, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 188, 187, NULL, "p5-card");
    lc_add(&app.mirror, LC_CONTAINER, 189, 181, NULL, "p5-sc p5-b");
    lc_add(&app.mirror, LC_CONTAINER, 190, 189, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p5-card");
    lc_add(&app.mirror, LC_CONTAINER, 192, 189, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 193, 192, NULL, "p5-card");
    lc_add(&app.mirror, LC_CONTAINER, 194, 189, NULL, "p5-it");
    lc_add(&app.mirror, LC_CONTAINER, 195, 194, NULL, "p5-card");

    /* P6: 2D mandatory scroll-snap (both / y / x / none simultaneously) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "p6-sc");
    lc_add(&app.mirror, LC_CONTAINER, 203, 202, NULL, "p6-grid");
    lc_add(&app.mirror, LC_CONTAINER, 204, 203, NULL, "p6-cell");
    lc_add(&app.mirror, LC_CONTAINER, 205, 204, NULL, "p6-in");
    lc_add(&app.mirror, LC_CONTAINER, 206, 203, NULL, "p6-cell");
    lc_add(&app.mirror, LC_CONTAINER, 207, 206, NULL, "p6-in");
    lc_add(&app.mirror, LC_CONTAINER, 208, 203, NULL, "p6-cell");
    lc_add(&app.mirror, LC_CONTAINER, 209, 208, NULL, "p6-in");
    lc_add(&app.mirror, LC_CONTAINER, 210, 203, NULL, "p6-cell");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "p6-in");

    /* P7: Mixed inline-size scroll-state vs split + skip size-only + shadow non-sticky */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "p7-same");
    lc_add(&app.mirror, LC_CONTAINER, 223, 222, NULL, "p7-tall");
    lc_add(&app.mirror, LC_CONTAINER, 224, 223, NULL, "p7-mix");
    lc_add(&app.mirror, LC_CONTAINER, 225, 221, NULL, "p7-split-o");
    lc_add(&app.mirror, LC_CONTAINER, 226, 225, NULL, "p7-split-i");
    lc_add(&app.mirror, LC_CONTAINER, 227, 226, NULL, "p7-tall");
    lc_add(&app.mirror, LC_CONTAINER, 228, 227, NULL, "p7-mix");
    lc_add(&app.mirror, LC_CONTAINER, 229, 221, NULL, "p7-nest-sc");
    lc_add(&app.mirror, LC_CONTAINER, 230, 229, NULL, "p7-sticky");
    lc_add(&app.mirror, LC_CONTAINER, 231, 230, NULL, "p7-szonly");
    lc_add(&app.mirror, LC_CONTAINER, 232, 231, NULL, "p7-sdot");
    lc_add(&app.mirror, LC_CONTAINER, 233, 230, NULL, "p7-shadow");
    lc_add(&app.mirror, LC_CONTAINER, 234, 233, NULL, "p7-sdot");
    lc_add(&app.mirror, LC_CONTAINER, 235, 229, NULL, "p7-tall");

    /* P8: RTL horizontal scrollable @ 0, -50, -100 */
    lc_add(&app.mirror, LC_CONTAINER, 240, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 241, 240, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 242, 241, NULL, "p8-rtl p8-a");
    lc_add(&app.mirror, LC_CONTAINER, 243, 242, NULL, "p8-wide");
    lc_add(&app.mirror, LC_CONTAINER, 244, 243, NULL, "p8-pin");
    lc_add(&app.mirror, LC_CONTAINER, 245, 244, NULL, "rbar r-is");
    lc_add(&app.mirror, LC_CONTAINER, 246, 244, NULL, "rbar r-ie");
    lc_add(&app.mirror, LC_CONTAINER, 247, 241, NULL, "p8-rtl p8-b");
    lc_add(&app.mirror, LC_CONTAINER, 248, 247, NULL, "p8-wide");
    lc_add(&app.mirror, LC_CONTAINER, 249, 248, NULL, "p8-pin");
    lc_add(&app.mirror, LC_CONTAINER, 250, 249, NULL, "rbar r-is");
    lc_add(&app.mirror, LC_CONTAINER, 251, 249, NULL, "rbar r-ie");
    lc_add(&app.mirror, LC_CONTAINER, 252, 241, NULL, "p8-rtl p8-c");
    lc_add(&app.mirror, LC_CONTAINER, 253, 252, NULL, "p8-wide");
    lc_add(&app.mirror, LC_CONTAINER, 254, 253, NULL, "p8-pin");
    lc_add(&app.mirror, LC_CONTAINER, 255, 254, NULL, "rbar r-is");
    lc_add(&app.mirror, LC_CONTAINER, 256, 254, NULL, "rbar r-ie");

    /* P9: vertical-rl 2D scrollable @ (0,0) and (-84, 84) */
    lc_add(&app.mirror, LC_CONTAINER, 260, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 261, 260, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 262, 261, NULL, "p9-vrl p9-a");
    lc_add(&app.mirror, LC_CONTAINER, 263, 262, NULL, "p9-big");
    lc_add(&app.mirror, LC_CONTAINER, 264, 263, NULL, "p9-pin");
    lc_add(&app.mirror, LC_CONTAINER, 265, 264, NULL, "vbar v-bs");
    lc_add(&app.mirror, LC_CONTAINER, 266, 264, NULL, "vbar v-be");
    lc_add(&app.mirror, LC_CONTAINER, 267, 264, NULL, "vbar v-is");
    lc_add(&app.mirror, LC_CONTAINER, 268, 264, NULL, "vbar v-ie");
    lc_add(&app.mirror, LC_CONTAINER, 269, 261, NULL, "p9-vrl p9-b");
    lc_add(&app.mirror, LC_CONTAINER, 270, 269, NULL, "p9-big");
    lc_add(&app.mirror, LC_CONTAINER, 271, 270, NULL, "p9-pin");
    lc_add(&app.mirror, LC_CONTAINER, 272, 271, NULL, "vbar v-bs");
    lc_add(&app.mirror, LC_CONTAINER, 273, 271, NULL, "vbar v-be");
    lc_add(&app.mirror, LC_CONTAINER, 274, 271, NULL, "vbar v-is");
    lc_add(&app.mirror, LC_CONTAINER, 275, 271, NULL, "vbar v-ie");

    /* P10: Compound + named + comma + mixed style() & scroll-state() */
    lc_add(&app.mirror, LC_CONTAINER, 280, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 281, 280, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 282, 281, NULL, "p10-sc p10-a");
    lc_add(&app.mirror, LC_CONTAINER, 283, 282, NULL, "p10-tall");
    lc_add(&app.mirror, LC_CONTAINER, 284, 283, NULL, "p10-pin");
    lc_add(&app.mirror, LC_CONTAINER, 285, 284, NULL, "p10-c1");
    lc_add(&app.mirror, LC_CONTAINER, 286, 284, NULL, "p10-c2");
    lc_add(&app.mirror, LC_CONTAINER, 287, 284, NULL, "p10-c3");
    lc_add(&app.mirror, LC_CONTAINER, 288, 281, NULL, "p10-sc p10-b");
    lc_add(&app.mirror, LC_CONTAINER, 289, 288, NULL, "p10-tall");
    lc_add(&app.mirror, LC_CONTAINER, 290, 289, NULL, "p10-pin");
    lc_add(&app.mirror, LC_CONTAINER, 291, 290, NULL, "p10-c1");
    lc_add(&app.mirror, LC_CONTAINER, 292, 290, NULL, "p10-c2");
    lc_add(&app.mirror, LC_CONTAINER, 293, 290, NULL, "p10-c3");

    /* P11: @supports + unknown when no scroll-state ancestor */
    lc_add(&app.mirror, LC_CONTAINER, 300, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 301, 300, NULL, "track");
    lc_add(&app.mirror, LC_CONTAINER, 302, 301, NULL, "p11-b p11-1");
    lc_add(&app.mirror, LC_CONTAINER, 303, 301, NULL, "p11-b p11-2");
    lc_add(&app.mirror, LC_CONTAINER, 304, 301, NULL, "p11-b p11-3");
    lc_add(&app.mirror, LC_CONTAINER, 305, 301, NULL, "p11-b p11-4");
    lc_add(&app.mirror, LC_CONTAINER, 306, 301, NULL, "p11-b p11-5");
    lc_add(&app.mirror, LC_CONTAINER, 307, 301, NULL, "p11-b p11-6");
    lc_add(&app.mirror, LC_CONTAINER, 308, 301, NULL, "p11-u p11-u1");
    lc_add(&app.mirror, LC_CONTAINER, 309, 301, NULL, "p11-u p11-u2");
    lc_add(&app.mirror, LC_CONTAINER, 310, 301, NULL, "p11-u p11-u3");

    /* P12: Live Tailwind v4.3.5 @custom-variant scroll-state() */
    lc_add(&app.mirror, LC_CONTAINER, 320, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 321, 320, NULL, "relative w-[174px] h-[88px] bg-slate-100 rounded");
    lc_add(&app.mirror, LC_CONTAINER, 322, 321, NULL, "tw-sc absolute top-[6px] left-[6px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]");
    lc_add(&app.mirror, LC_CONTAINER, 323, 322, NULL, "h-[200px]");
    lc_add(&app.mirror, LC_CONTAINER, 324, 323, NULL, "sticky top-0 h-[28px] p-[4px] bg-slate-300 [container-type:scroll-state]");
    lc_add(&app.mirror, LC_CONTAINER, 325, 324, NULL, "h-[20px] rounded-sm bg-slate-500 stuck-top:bg-emerald-500");
    lc_add(&app.mirror, LC_CONTAINER, 326, 323, NULL, "sticky top-[34px] mx-[4px] h-[24px] rounded-sm bg-slate-500 sc-bot:bg-blue-600 sc-top:bg-amber-500");
    lc_add(&app.mirror, LC_CONTAINER, 327, 321, NULL, "tw-sc absolute top-[6px] left-[90px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]");
    lc_add(&app.mirror, LC_CONTAINER, 328, 327, NULL, "h-[200px]");
    lc_add(&app.mirror, LC_CONTAINER, 329, 328, NULL, "sticky top-0 h-[28px] p-[4px] bg-slate-300 [container-type:scroll-state]");
    lc_add(&app.mirror, LC_CONTAINER, 330, 329, NULL, "h-[20px] rounded-sm bg-slate-500 stuck-top:bg-emerald-500");
    lc_add(&app.mirror, LC_CONTAINER, 331, 328, NULL, "sticky top-[34px] mx-[4px] h-[24px] rounded-sm bg-slate-500 sc-bot:bg-blue-600 sc-top:bg-amber-500");

    /* Programmatic scroll offsets matching the HTML oracle script */
    assert(host_set_scroll(&app, 108,   0.0f,  60.0f)); /* P1 mid */
    assert(host_set_scroll(&app, 114,   0.0f, 124.0f)); /* P1 max */
    assert(host_set_scroll(&app, 127,  80.0f,   0.0f)); /* P2 horiz max */
    assert(host_set_scroll(&app, 156,   0.0f,  48.0f)); /* P3 sticky-top scrolled */
    assert(host_set_scroll(&app, 166,   0.0f, 140.0f)); /* P4 sticky-bottom max */
    assert(host_set_scroll(&app, 170,  48.0f,   0.0f)); /* P4 sticky-left scrolled */
    assert(host_set_scroll(&app, 189,   0.0f,  44.0f)); /* P5 1D snap item 1 */
    assert(host_set_scroll(&app, 229,   0.0f,  40.0f)); /* P7 nested sticky scrolled */
    assert(host_set_scroll(&app, 247, -50.0f,   0.0f)); /* P8 RTL mid */
    assert(host_set_scroll(&app, 252,-100.0f,   0.0f)); /* P8 RTL max */
    assert(host_set_scroll(&app, 269, -84.0f,  84.0f)); /* P9 vertical-rl max */
    assert(host_set_scroll(&app, 288,   0.0f,  40.0f)); /* P10 compound scrolled */
    assert(host_set_scroll(&app, 327,   0.0f,  48.0f)); /* P12 Tailwind scrolled */

    host_layout(&app);
    assert(!app.terminal);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(surf && cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(&app, cr, css_w, css_h));
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surf);

    host_cleanup(&app);
    return 0;
}
