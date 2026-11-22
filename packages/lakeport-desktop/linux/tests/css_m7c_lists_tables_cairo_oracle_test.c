#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d, float s) {
    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(d, s, NULL, &tm, NULL) == LP_PANGO_READY);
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
    if (argc != 3) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <out.png>\n", argv[0]);
        return 2;
    }
    const int css_w = 640, css_h = 480, dpr = 2;
    HostApp app;
    memset(&app, 0, sizeof(app));
    app.cfg.headless = true;
    app.cfg.anim_time_ms = -1;
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
    app.vp = lp_viewport_make((float)css_w, (float)css_h, (float)dpr, 1.0f, false);
    lp_mirror_init(&app.mirror);
    app.measurer = test_pango_create((float)dpr, 1.0f);
    assert(app.measurer);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError error;
    assert(lp_native_engine_create(&cb, &app.engine, &error) == LP_NATIVE_READY);

    size_t length = 0;
    uint8_t *css = read_entire_file(argv[1], &length);
    assert(css && length > 0);
    assert(lp_native_stylesheet_parse(css, length, &app.styles, &error) == LP_NATIVE_READY);
    free(css);

    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Panel 1: list-style-type disc / circle / square (outside) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p-list-symbols");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "li li-disc");
    lc_add(&app.mirror, LC_TEXT,      102, 101, "Disc", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "li li-circle");
    lc_add(&app.mirror, LC_TEXT,      104, 103, "Circle", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 105, 100, NULL, "li li-square");
    lc_add(&app.mirror, LC_TEXT,      106, 105, "Square", NULL);

    /* Panel 2: list counters decimal / lower-roman / upper-alpha */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p-list-counters");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "li li-dec");
    lc_add(&app.mirror, LC_TEXT,      112, 111, "One", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 113, 110, NULL, "li li-roman");
    lc_add(&app.mirror, LC_TEXT,      114, 113, "Two", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 115, 110, NULL, "li li-alpha");
    lc_add(&app.mirror, LC_TEXT,      116, 115, "Three", NULL);

    /* Panel 3: list-style-position: inside + string + none */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p-list-inside");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "li li-in-sq");
    lc_add(&app.mirror, LC_TEXT,      122, 121, "InSq", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "li li-in-str");
    lc_add(&app.mirror, LC_TEXT,      124, 123, "Str", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 125, 120, NULL, "li li-none");
    lc_add(&app.mirror, LC_TEXT,      126, 125, "None", NULL);

    /* Panel 4: border-collapse: separate + border-spacing: 10px 8px */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p-tbl-sep");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "tbl-sep");
    lc_add(&app.mirror, LC_CONTAINER, 202, 201, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 203, 202, NULL, "td-sep c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 204, 202, NULL, "td-sep c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 205, 201, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 206, 205, NULL, "td-sep c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 207, 205, NULL, "td-sep c-rose");

    /* Panel 5: empty-cells: hide */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p-empty-hide");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, NULL, "tbl-emp tbl-emp-hide");
    lc_add(&app.mirror, LC_CONTAINER, 212, 211, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 213, 212, NULL, "td-emp c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 214, 213, NULL, "dot");
    lc_add(&app.mirror, LC_CONTAINER, 215, 212, NULL, "td-emp c-rose"); /* empty -> hidden! */
    lc_add(&app.mirror, LC_CONTAINER, 216, 211, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 217, 216, NULL, "td-emp c-amber"); /* empty -> hidden! */
    lc_add(&app.mirror, LC_CONTAINER, 218, 216, NULL, "td-emp c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 219, 218, NULL, "dot");

    /* Panel 6: empty-cells: show */
    lc_add(&app.mirror, LC_CONTAINER, 220, 1, NULL, "panel p-empty-show");
    lc_add(&app.mirror, LC_CONTAINER, 221, 220, NULL, "tbl-emp tbl-emp-show");
    lc_add(&app.mirror, LC_CONTAINER, 222, 221, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 223, 222, NULL, "td-emp c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 224, 223, NULL, "dot");
    lc_add(&app.mirror, LC_CONTAINER, 225, 222, NULL, "td-emp c-rose"); /* empty -> shown! */
    lc_add(&app.mirror, LC_CONTAINER, 226, 221, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 227, 226, NULL, "td-emp c-amber"); /* empty -> shown! */
    lc_add(&app.mirror, LC_CONTAINER, 228, 226, NULL, "td-emp c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 229, 228, NULL, "dot");

    /* Panel 7: border-collapse: collapse uniform 4px */
    lc_add(&app.mirror, LC_CONTAINER, 300, 1, NULL, "panel p-col-eq");
    lc_add(&app.mirror, LC_CONTAINER, 301, 300, NULL, "tbl-col-eq");
    lc_add(&app.mirror, LC_CONTAINER, 302, 301, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 303, 302, NULL, "td-eq c-sky");
    lc_add(&app.mirror, LC_CONTAINER, 304, 302, NULL, "td-eq c-mint");
    lc_add(&app.mirror, LC_CONTAINER, 305, 301, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 306, 305, NULL, "td-eq c-sand");
    lc_add(&app.mirror, LC_CONTAINER, 307, 305, NULL, "td-eq c-pink");

    /* Panel 8: border-collapse conflict resolution (width + style precedence) */
    lc_add(&app.mirror, LC_CONTAINER, 310, 1, NULL, "panel p-col-conflict");
    lc_add(&app.mirror, LC_CONTAINER, 311, 310, NULL, "tbl-col-cf");
    lc_add(&app.mirror, LC_CONTAINER, 312, 311, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 313, 312, NULL, "td-cf-a");
    lc_add(&app.mirror, LC_CONTAINER, 314, 312, NULL, "td-cf-b");
    lc_add(&app.mirror, LC_CONTAINER, 315, 311, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 316, 315, NULL, "td-cf-c");
    lc_add(&app.mirror, LC_CONTAINER, 317, 315, NULL, "td-cf-d");

    /* Panel 9: border-collapse + border-style: hidden suppresses edges */
    lc_add(&app.mirror, LC_CONTAINER, 320, 1, NULL, "panel p-col-hidden");
    lc_add(&app.mirror, LC_CONTAINER, 321, 320, NULL, "tbl-col-hid");
    lc_add(&app.mirror, LC_CONTAINER, 322, 321, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 323, 322, NULL, "td-hid-a");
    lc_add(&app.mirror, LC_CONTAINER, 324, 322, NULL, "td-hid-b");
    lc_add(&app.mirror, LC_CONTAINER, 325, 321, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 326, 325, NULL, "td-hid-c");
    lc_add(&app.mirror, LC_CONTAINER, 327, 325, NULL, "td-hid-d");

    /* Panel 10: table-layout: fixed vs auto */
    lc_add(&app.mirror, LC_CONTAINER, 400, 1, NULL, "panel p-fixed-auto");
    lc_add(&app.mirror, LC_CONTAINER, 401, 400, NULL, "tbl-fix");
    lc_add(&app.mirror, LC_CONTAINER, 402, 401, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 403, 402, NULL, "td-fa c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 404, 403, NULL, "bar-sm");
    lc_add(&app.mirror, LC_CONTAINER, 405, 402, NULL, "td-fa c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 406, 405, NULL, "bar-sm");
    lc_add(&app.mirror, LC_CONTAINER, 407, 401, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 408, 407, NULL, "td-fa c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 409, 408, NULL, "bar-wide");
    lc_add(&app.mirror, LC_CONTAINER, 410, 407, NULL, "td-fa c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 411, 410, NULL, "bar-sm");

    lc_add(&app.mirror, LC_CONTAINER, 412, 400, NULL, "tbl-aut");
    lc_add(&app.mirror, LC_CONTAINER, 413, 412, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 414, 413, NULL, "td-fa c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 415, 414, NULL, "bar-wide");
    lc_add(&app.mirror, LC_CONTAINER, 416, 413, NULL, "td-fa c-rose");
    lc_add(&app.mirror, LC_CONTAINER, 417, 416, NULL, "bar-sm");

    /* Panel 11: caption-side: bottom + thead/tbody/tfoot visual reorder */
    lc_add(&app.mirror, LC_CONTAINER, 420, 1, NULL, "panel p-cap-groups");
    lc_add(&app.mirror, LC_CONTAINER, 421, 420, NULL, "tbl-cap");
    lc_add(&app.mirror, LC_CONTAINER, 422, 421, NULL, "cap-bar");
    lc_add(&app.mirror, LC_CONTAINER, 423, 421, NULL, "tfoot");
    lc_add(&app.mirror, LC_CONTAINER, 424, 423, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 425, 424, NULL, "td-band c-amber");
    lc_add(&app.mirror, LC_CONTAINER, 426, 421, NULL, "tbody");
    lc_add(&app.mirror, LC_CONTAINER, 427, 426, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 428, 427, NULL, "td-band c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 429, 421, NULL, "thead");
    lc_add(&app.mirror, LC_CONTAINER, 430, 429, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 431, 430, NULL, "td-band c-blue");

    /* Panel 12: column backgrounds + vertical-align top / middle / bottom */
    lc_add(&app.mirror, LC_CONTAINER, 440, 1, NULL, "panel p-col-valign");
    lc_add(&app.mirror, LC_CONTAINER, 441, 440, NULL, "tbl-va");
    lc_add(&app.mirror, LC_CONTAINER, 442, 441, NULL, "col-1");
    lc_add(&app.mirror, LC_CONTAINER, 443, 441, NULL, "col-2");
    lc_add(&app.mirror, LC_CONTAINER, 444, 441, NULL, "col-3");
    lc_add(&app.mirror, LC_CONTAINER, 445, 441, NULL, "tr");
    lc_add(&app.mirror, LC_CONTAINER, 446, 445, NULL, "td-va va-top");
    lc_add(&app.mirror, LC_CONTAINER, 447, 446, NULL, "va-chip c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 448, 445, NULL, "td-va va-mid");
    lc_add(&app.mirror, LC_CONTAINER, 449, 448, NULL, "va-chip c-teal");
    lc_add(&app.mirror, LC_CONTAINER, 450, 445, NULL, "td-va va-bot");
    lc_add(&app.mirror, LC_CONTAINER, 451, 450, NULL, "va-chip c-rose");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
    cairo_scale(cr, (double)dpr, (double)dpr);
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
    cairo_paint(cr);
    {
        HOST_READ(&app);
        assert(host_reader.held);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        assert(doc && doc->root);
        paint_node_rec(&app, cr, doc->root);
        for (size_t i = 0; i < doc->fixed_count; i++) {
            paint_node_rec(&app, cr, doc->fixed_layer[i]);
        }
    }
    cairo_surface_flush(surface);
    assert(cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surface);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
