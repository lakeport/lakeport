/*
 * M8f CSS Pseudo-Elements Level 4 — 12-Panel Headless Cairo vs Chrome 159 DPR 2 Oracle
 * Renders 3 headless 640x480@2x PNGs:
 *   1. base.png   : P1..P9 (::first-letter, ::first-line, combinations, TW4) + P12 (negative non-top-layer ::backdrop)
 *   2. modal1.png : P10 (Full-viewport ::backdrop rgba(15,23,42,0.55) + centered modal dialog over colorful page + high-z fixed)
 *   3. modal2.png : P11 (Full-viewport TW4 backdrop:bg-slate-900/45 backdrop:backdrop-blur-sm + var() over colorful stripes)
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

static void lc_add_kv(LpViewMirror *m, LcContentKind kind, uint32_t id, int64_t parent,
                      const char *value, const char *classes, const char *const *kv) {
    lc_install(m, id, lc_content(kind, value), classes, value, kv, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p);
        LpReplyOp op = {
            .kind = LP_OP_PLACE, .id = id, .has_parent = true,
            .parent = (uint32_t)parent, .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static void render_oracle_png(HostApp *app, uint64_t epoch, int css_w, int css_h, int dpr, const char *out_png) {
    LpNativeError error;
    LpNativeFrameRequest req = {
        .host_epoch = {epoch, epoch, epoch},
        .mirror = &app->mirror,
        .stylesheet = app->styles,
        .viewport = app->vp,
        .interaction = &app->inter,
        .diagnostics = { NULL, NULL },
    };
    assert(lp_native_frame_build(app->engine, &req, &app->frame, NULL, &error) == LP_NATIVE_READY);
    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(app, cr, css_w, css_h));
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app->frame);
    app->frame = NULL;
}

int main(int argc, char **argv) {
    if (argc != 7) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <base_dir> <fonts_dir> <base.png> <modal1.png> <modal2.png>\n", argv[0]);
        return 2;
    }
    const char *lpcss_path = argv[1];
    const char *base_dir   = argv[2];
    const char *fonts_dir  = argv[3];
    const char *base_png   = argv[4];
    const char *modal1_png = argv[5];
    const char *modal2_png = argv[6];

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

    /* ---- Scene 1: Base 10-panel grid (P1..P9 + P12 negative backdrop) ---- */
    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* P1: Inline ::first-letter + leading punctuation */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "fl-inline");
    lc_add(&app.mirror, LC_TEXT, 102, 101, "\"Hello\" world", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "fl-inline mt4");
    lc_add(&app.mirror, LC_TEXT, 104, 103, "(\"Alpha\") beta", NULL);

    /* P2: Leading dash+space + all-punctuation negative */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "fl-dash");
    lc_add(&app.mirror, LC_TEXT, 112, 111, "--- hello world", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "fl-dash mt6");
    lc_add(&app.mirror, LC_TEXT, 114, 113, "...", NULL);

    /* P3: Floated drop-cap wrapping multi-line paragraph underneath */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "fl-float");
    lc_add(&app.mirror, LC_TEXT, 122, 121,
           "Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore",
           NULL);

    /* P4: Box-styled inline ::first-letter */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "fl-box");
    lc_add(&app.mirror, LC_TEXT, 132, 131, "Boxed drop cap letter with border and fill", NULL);

    /* P5: ::first-line wrapped multi-line (uppercase, color, letter-spacing, weight) */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "fln-wrap");
    lc_add(&app.mirror, LC_TEXT, 142, 141,
           "The quick brown fox jumps over the lazy dog across three lines",
           NULL);

    /* P6: ::first-line background + underline + text-shadow + disallowed props ignored */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "fln-bg");
    lc_add(&app.mirror, LC_TEXT, 152, 151,
           "Highlighted first line with underline while second line stays plain",
           NULL);

    /* P7: Combined ::first-line + inline ::first-letter inheritance */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "fl-combo-inline");
    lc_add(&app.mirror, LC_TEXT, 162, 161,
           "lakeport inherits first line color and transform into first letter",
           NULL);

    /* P8: Combined ::first-line + floated ::first-letter inheritance */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "fl-combo-float");
    lc_add(&app.mirror, LC_TEXT, 172, 171,
           "floated cap also inherits first line style while text wraps smoothly beside and beneath it",
           NULL);

    /* P9: ::before symbol + display:flex negative + Tailwind v4 first-line/first-letter */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "fl-before");
    lc_add(&app.mirror, LC_TEXT, 182, 181, "Before", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, NULL, "fl-flex mt4");
    lc_add(&app.mirror, LC_TEXT, 184, 183, "Flex ignores", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 185, 180, NULL,
           "mt4 first-line:uppercase first-letter:text-rose-600 first-letter:font-bold first-letter:text-2xl");
    lc_add(&app.mirror, LC_TEXT, 186, 185, "tw4 utility check", NULL);

    /* P12: Negative non-top-layer ::backdrop (MUST NOT paint any backdrop!) */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "neg-backdrop-box");
    lc_add(&app.mirror, LC_TEXT, 192, 191, "Non-top-layer: no backdrop", NULL);

    render_oracle_png(&app, 1, css_w, css_h, dpr, base_png);
    lp_mirror_free(&app.mirror);

    /* ---- Scene 2 (P10): Full-viewport modal ::backdrop + centered modal dialog ---- */
    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "modal-stage");
    lc_add(&app.mirror, LC_CONTAINER, 2, 1, NULL, "bg-card bg-red");
    lc_add(&app.mirror, LC_CONTAINER, 3, 1, NULL, "bg-card bg-blue");
    lc_add(&app.mirror, LC_CONTAINER, 4, 1, NULL, "bg-card bg-green");
    lc_add(&app.mirror, LC_CONTAINER, 5, 1, NULL, "bg-card bg-amber");
    lc_add(&app.mirror, LC_CONTAINER, 6, 1, NULL, "high-z-fixed");
    lc_add(&app.mirror, LC_TEXT, 7, 6, "Fixed z:9999", NULL);

    const char *kv_top[] = { "top-layer", "true", NULL };
    lc_add_kv(&app.mirror, LC_CONTAINER, 10, 1, NULL, "modal1-dlg", kv_top);
    lc_add(&app.mirror, LC_CONTAINER, 11, 10, NULL, "modal-title");
    lc_add(&app.mirror, LC_TEXT, 12, 11, "Modal Dialog", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 13, 10, NULL, "modal-body");
    lc_add(&app.mirror, LC_TEXT, 14, 13, "Top-layer sits above fixed z:9999", NULL);

    render_oracle_png(&app, 2, css_w, css_h, dpr, modal1_png);
    lp_mirror_free(&app.mirror);

    /* ---- Scene 3 (P11): TW4 backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm over stripes ---- */
    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stripe-stage");
    lc_add(&app.mirror, LC_CONTAINER, 2, 1, NULL, "stripe s1");
    lc_add(&app.mirror, LC_CONTAINER, 3, 1, NULL, "stripe s2");
    lc_add(&app.mirror, LC_CONTAINER, 4, 1, NULL, "stripe s3");
    lc_add(&app.mirror, LC_CONTAINER, 5, 1, NULL, "stripe s4");
    lc_add(&app.mirror, LC_CONTAINER, 6, 1, NULL, "stripe s5");

    lc_add_kv(&app.mirror, LC_CONTAINER, 20, 1, NULL,
              "modal2-dlg backdrop:bg-slate-900/50 backdrop:backdrop-blur-sm", kv_top);
    lc_add(&app.mirror, LC_CONTAINER, 21, 20, NULL, "modal-title");
    lc_add(&app.mirror, LC_TEXT, 22, 21, "TW4 Blurred Backdrop", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 23, 20, NULL, "modal-body");
    lc_add(&app.mirror, LC_TEXT, 24, 23, "backdrop-blur-sm + bg-slate-900/50", NULL);

    render_oracle_png(&app, 3, css_w, css_h, dpr, modal2_png);
    lp_mirror_free(&app.mirror);

    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    return 0;
}
