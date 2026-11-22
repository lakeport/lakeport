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
    if (argc != 4) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <out.png> <out.json>\n", argv[0]);
        return 2;
    }
    const int css_w = 500, css_h = 620, dpr = 2;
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

    const char *fox = "The quick brown fox jumps over the lazy dog and keeps running through the forest all afternoon.";
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Left column (x=16, w=220) */
    lc_add(&app.mirror, LC_TEXT, 10, 1, fox, "card c1 lc2");
    lc_add(&app.mirror, LC_TEXT, 11, 1, fox, "card c2 lc1");
    lc_add(&app.mirror, LC_TEXT, 12, 1, fox, "card c3 lc-nobox");
    lc_add(&app.mirror, LC_TEXT, 13, 1, fox, "card c4 lc-horiz");
    lc_add(&app.mirror, LC_CONTAINER, 14, 1, NULL, "card c5 lc2");
    lc_add(&app.mirror, LC_TEXT, 15, 14, "First paragraph with several words here.", "p-item");
    lc_add(&app.mirror, LC_TEXT, 16, 14, "Second paragraph with more words here.", "p-item");

    /* Right column (x=264, w=220) */
    lc_add(&app.mirror, LC_TEXT, 20, 1, "Build fast native apps with Lakeport CSS engine", "card c6 bal");
    lc_add(&app.mirror, LC_TEXT, 21, 1, "Build fast native apps with Lakeport CSS engine", "card c7 bal-center");
    lc_add(&app.mirror, LC_TEXT, 22, 1, "Build fast native apps with Lakeport CSS engine", "card c8 bal-right");
    lc_add(&app.mirror, LC_TEXT, 23, 1, "Modern cross-platform interfaces rendered natively with full standards compliance across six targets", "card c9 bal");
    lc_add(&app.mirror, LC_TEXT, 24, 1, "Building fast native user interfaces with modern standards is really fun today.", "card c10 pretty");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    /* Dump exact geometry & text metrics JSON for Chrome 156 oracle comparison */
    FILE *jf = fopen(argv[3], "w");
    assert(jf != NULL);
    fprintf(jf, "{\n");
    const int ids[] = {10, 11, 12, 13, 14, 20, 21, 22, 23, 24};
    const char *names[] = {"c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8", "c9", "c10"};
    {
        HOST_READ(&app);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        for (size_t i = 0; i < 10; i++) {
            const LpLayoutNode *n = lp_styled_doc_find_by_id(doc, ids[i]);
            assert(n != NULL);
            fprintf(jf, "  \"%s\": {\"x\": %.2f, \"y\": %.2f, \"w\": %.2f, \"h\": %.2f, \"clamp\": %d, \"wrap_w\": %.2f}%s\n",
                    names[i], n->abs_x, n->abs_y, n->width, n->height,
                    n->paint_facts.effective_line_clamp, n->paint_facts.text_wrap_width,
                    i + 1 < 10 ? "," : "");
        }
    }
    fprintf(jf, "}\n");
    fclose(jf);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
    cairo_scale(cr, (double)dpr, (double)dpr);
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
    cairo_paint(cr);
    {
        HOST_READ(&app);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        assert(doc && doc->root);
        paint_node_rec(&app, cr, doc->root);
        for (size_t i = 0; i < doc->fixed_count; i++) {
            paint_node_rec(&app, cr, doc->fixed_layer[i]);
        }
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    cairo_surface_flush(surface);
    assert(cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    puts("LAKEPORT_CAIRO_M4D_ORACLE_RENDER_OK");
    return 0;
}
