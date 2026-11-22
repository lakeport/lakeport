/*
 * M8g CSS Container style() Queries — 12-Panel Headless Cairo vs Chrome 159 DPR 2 Oracle
 * Renders a single 640x480@2x PNG containing 12 panels covering:
 *   P1  : Normal container (default) + self-exclusion + ::before originating container
 *   P2  : Boolean style(--flag), empty style(--flag: ), initial, unset (5 swatches)
 *   P3  : Case sensitivity (Gold vs gold), var() expansion, fallback, guaranteed-invalid
 *   P4  : @property typed <length> (1rem == 16px, initial 10px) & <color> (rgb == hex == red)
 *   P5  : Non-inherited @property (inherits: false) direct child vs grandchild
 *   P6  : Compound inner/outer boolean (and / or / not / mixed paren)
 *   P7  : Named style container (container-name: card) + missing-name Kleene UNKNOWN
 *   P8  : Mixed size+style single-container binding (no cross-container split)
 *   P9  : Nested @container (min-width) { @container style(...) } multi-container binding
 *   P10 : Named mixed size+style vs named pure-style with same container-name
 *   P11 : ::before / ::after matching originating element's custom properties
 *   P12 : :root style query + comma branch list + live minified Tailwind CSS v4.3.5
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

    /* P1: Normal container + self-exclusion + ::before */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "p1-parent");
    lc_add(&app.mirror, LC_CONTAINER, 102, 101, NULL, "p1-child");

    /* P2: Boolean existence, empty, initial, unset */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 112, 111, NULL, "f-one");
    lc_add(&app.mirror, LC_CONTAINER, 113, 112, NULL, "swatch probe");
    lc_add(&app.mirror, LC_CONTAINER, 114, 111, NULL, "f-zero");
    lc_add(&app.mirror, LC_CONTAINER, 115, 114, NULL, "swatch probe");
    lc_add(&app.mirror, LC_CONTAINER, 116, 111, NULL, "f-empty");
    lc_add(&app.mirror, LC_CONTAINER, 117, 116, NULL, "swatch probe");
    lc_add(&app.mirror, LC_CONTAINER, 118, 111, NULL, "f-init");
    lc_add(&app.mirror, LC_CONTAINER, 119, 118, NULL, "swatch probe");
    lc_add(&app.mirror, LC_CONTAINER, 120, 111, NULL, "f-unset");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "swatch probe");

    /* P3: Case sensitivity, var(), fallback, guaranteed-invalid */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p3");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "v-box row");
    lc_add(&app.mirror, LC_CONTAINER, 132, 131, NULL, "big-swatch v-child");
    lc_add(&app.mirror, LC_CONTAINER, 133, 131, NULL, "big-swatch v-gi-child");

    /* P4: @property typed <length> & <color> */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p4");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 142, 141, NULL, "reg-def");
    lc_add(&app.mirror, LC_CONTAINER, 143, 142, NULL, "big-swatch reg-child");
    lc_add(&app.mirror, LC_CONTAINER, 144, 141, NULL, "reg-set");
    lc_add(&app.mirror, LC_CONTAINER, 145, 144, NULL, "big-swatch reg-child");

    /* P5: Non-inherited @property */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p5");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "ni-outer row");
    lc_add(&app.mirror, LC_CONTAINER, 152, 151, NULL, "big-swatch ni-direct");
    lc_add(&app.mirror, LC_CONTAINER, 153, 151, NULL, "ni-inner");
    lc_add(&app.mirror, LC_CONTAINER, 154, 153, NULL, "big-swatch ni-grand");

    /* P6: Compound inner & outer boolean logic */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "cmp-box");
    lc_add(&app.mirror, LC_CONTAINER, 162, 161, NULL, "wide-swatch cmp-child");

    /* P7: Named style container & missing-name Kleene UNKNOWN */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "named-outer");
    lc_add(&app.mirror, LC_CONTAINER, 172, 171, NULL, "named-inner");
    lc_add(&app.mirror, LC_CONTAINER, 173, 172, NULL, "wide-swatch named-child");

    /* P8: Mixed size+style single container */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "mix-outer");
    lc_add(&app.mirror, LC_CONTAINER, 182, 181, NULL, "mix-inner");
    lc_add(&app.mirror, LC_CONTAINER, 183, 182, NULL, "wide-swatch mix-child");

    /* P9: Nested @container size + style multi-container */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "nest-outer");
    lc_add(&app.mirror, LC_CONTAINER, 192, 191, NULL, "nest-inner");
    lc_add(&app.mirror, LC_CONTAINER, 193, 192, NULL, "wide-swatch nest-child");

    /* P10: Named mixed size+style vs named pure-style */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "nbox-outer");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "nbox-inner");
    lc_add(&app.mirror, LC_CONTAINER, 203, 202, NULL, "wide-swatch nbox-child");

    /* P11: ::before / ::after originating element container */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "pseudo-host");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "pseudo-inner");

    /* P12: :root + comma branch list + live minified TW4 */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "row");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "big-swatch root-target");
    lc_add(&app.mirror, LC_CONTAINER, 223, 221, NULL, "tw-host");
    lc_add(&app.mirror, LC_CONTAINER, 224, 223, NULL, "tw-card rounded-lg bg-white p-2");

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
