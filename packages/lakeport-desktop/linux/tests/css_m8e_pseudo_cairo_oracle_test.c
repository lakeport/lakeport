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
    lp_mirror_init(&app.mirror);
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

    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* P1: ::marker color + font-size on disc bullets */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "p1-ul");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 103, 102, "Crimson disc", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 104, 101, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 105, 104, "Second bullet", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 106, 101, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 107, 106, "Third bullet", NULL);

    /* P2: ::marker color + font-weight on ordered decimal list */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "p2-ol");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 113, 112, "Bold blue one", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 115, 114, "Bold blue two", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 116, 111, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 117, 116, "Bold blue three", NULL);

    /* P3: ::marker allowed-property filter (bg/border/padding/opacity ignored) */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "p3-ul");
    lc_add(&app.mirror, LC_CONTAINER, 122, 121, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 123, 122, "Strict emerald", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 124, 121, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 125, 124, "No bg leak", NULL);

    /* P4: ::marker explicit string content */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "p4-ul");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 133, 132, "Arrow first", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 134, 131, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 135, 134, "Arrow second", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 136, 131, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 137, 136, "Arrow third", NULL);

    /* P5: ::marker content: none suppresses middle item only */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-ul");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 143, 142, "Visible top", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 144, 141, NULL, "li hide-mk");
    lc_add(&app.mirror, LC_TEXT, 145, 144, "Hidden mid", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 146, 141, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 147, 146, "Visible bot", NULL);

    /* P6: ::marker counter(st, upper-roman) in content */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "p6-ol");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 153, 152, "Phase alpha", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 154, 151, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 155, 154, "Phase beta", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 156, 151, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 157, 156, "Phase gamma", NULL);

    /* P7: list-style-position: inside + ::marker content */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "p7-ul");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 163, 162, "Inside one", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 164, 161, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 165, 164, "Inside two", NULL);

    /* P8: lower-roman + text-transform: uppercase on ::marker */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "p8-ol");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 173, 172, "Chapter one", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 174, 171, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 175, 174, "Chapter two", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 176, 171, NULL, "li");
    lc_add(&app.mirror, LC_TEXT, 177, 176, "Chapter three", NULL);

    /* P9: Tailwind v4 marker:text-rose-600 marker:font-bold + selection:bg-amber-300 */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL,
           "list-disc pl-6 marker:text-rose-600 marker:font-bold");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "list-item");
    lc_add(&app.mirror, LC_TEXT, 183, 182, "TW4 rose disc", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 184, 181, NULL, "list-item");
    lc_add(&app.mirror, LC_TEXT, 185, 184, "TW4 bold mk", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 186, 180, NULL,
           "tw-sel-line selection:bg-amber-300 selection:text-slate-900");
    lc_add(&app.mirror, LC_TEXT, 187, 186, "TW4 selected!", NULL);

    /* P10: ::selection custom bg + fg on partial middle range */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "sel-amber");
    lc_add(&app.mirror, LC_TEXT, 192, 191, "Hello amber highlight!", NULL);

    /* P11: ::selection inherited from parent with var(--hl-bg) / var(--hl-fg) */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "sel-parent");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "sel-child");
    lc_add(&app.mirror, LC_TEXT, 203, 202, "Inherited var() text", NULL);

    /* P12: ::selection across multi-line wrapped text */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "sel-multi");
    lc_add(&app.mirror, LC_TEXT, 212, 211, "The quick brown fox jumps over the lazy dog", NULL);

    LpSelectionRange sels[4] = {
        { 187, 4, 12 }, /* "selected" in P9 */
        { 192, 6, 21 }, /* "amber highlight" in P10 */
        { 203, 0, 15 }, /* "Inherited var()" in P11 */
        { 212, 4, 29 }, /* "quick brown fox jumps ove" across line wrap in P12 */
    };

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
        .diagnostics = { NULL, NULL },
        .selections = sels,
        .selection_count = 4,
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_document(app.frame)->root);
    }
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
