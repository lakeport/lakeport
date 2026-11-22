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
    const int css_w = 600, css_h = 520, dpr = 2;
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

    /* Card 1: inline-size 400x104 sidebar font=24px */
    lc_add(&app.mirror, LC_CONTAINER, 10, 1, NULL, "card c-wide");
    lc_add(&app.mirror, LC_CONTAINER, 11, 10, NULL, "pill q-or w50cqw p1");
    lc_add(&app.mirror, LC_CONTAINER, 12, 10, NULL, "pill q-ch20 w-calc p2");
    lc_add(&app.mirror, LC_CONTAINER, 13, 10, NULL, "pill q-not-or w20cqi p3");
    lc_add(&app.mirror, LC_CONTAINER, 14, 10, NULL, "pill g-cqw w100cqw p4");

    /* Card 2: inline-size 280x110 card font=16px */
    lc_add(&app.mirror, LC_CONTAINER, 20, 1, NULL, "card c-mid");
    lc_add(&app.mirror, LC_CONTAINER, 21, 20, NULL, "pill q-or w50cqw p1");
    lc_add(&app.mirror, LC_CONTAINER, 22, 20, NULL, "pill q-not-or w50cqw p2");
    lc_add(&app.mirror, LC_CONTAINER, 23, 20, NULL, "pill q-or-axis w50cqw p3");
    lc_add(&app.mirror, LC_CONTAINER, 24, 20, NULL, "pill q-comma-axis w50cqw p4");
    lc_add(&app.mirror, LC_CONTAINER, 25, 20, NULL, "pill q-comma-named w50cqw p5");

    /* Card 3: inline-size 130x110 unnamed */
    lc_add(&app.mirror, LC_CONTAINER, 30, 1, NULL, "card c-narrow");
    lc_add(&app.mirror, LC_CONTAINER, 31, 30, NULL, "pill q-or w80cqw p1");
    lc_add(&app.mirror, LC_CONTAINER, 32, 30, NULL, "pill q-not-range w50cqw p2");

    /* Card 4: nested size(560x110) > inline-size(300x80) */
    lc_add(&app.mirror, LC_CONTAINER, 40, 1, NULL, "card c-outer-size");
    lc_add(&app.mirror, LC_CONTAINER, 41, 40, NULL, "c-inner-inline");
    lc_add(&app.mirror, LC_CONTAINER, 42, 41, NULL, "pill q-or-axis w50cqw p1");
    lc_add(&app.mirror, LC_CONTAINER, 43, 41, NULL, "cq-box b-nested-cq");
    lc_add(&app.mirror, LC_CONTAINER, 44, 41, NULL, "cq-box b-nested-mm");

    /* Card 5: collapsed auto-height size container (260x0) */
    lc_add(&app.mirror, LC_CONTAINER, 50, 1, NULL, "c-size-zero");
    lc_add(&app.mirror, LC_CONTAINER, 51, 50, NULL, "b-zero-cq");

    /* Card 6: no container ancestor (viewport fallback 600x520) */
    lc_add(&app.mirror, LC_CONTAINER, 60, 1, NULL, "c-plain");
    lc_add(&app.mirror, LC_CONTAINER, 61, 60, NULL, "b-vp-cq");

    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &app.mirror,
        .stylesheet = app.styles,
        .viewport = app.vp,
        .interaction = &app.inter,
    };
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    FILE *jf = fopen(argv[3], "w");
    assert(jf != NULL);
    fprintf(jf, "{\n");
    const int ids[] = {11, 12, 13, 14, 21, 22, 23, 24, 25, 31, 32, 42, 43, 44, 50, 51, 61};
    const char *names[] = {
        "w_or", "w_ch20", "w_not_or", "w_grad",
        "m_or", "m_not_or", "m_or_axis", "m_comma_axis", "m_comma_named",
        "n_or", "n_not_range",
        "nest_axis", "nest_cq", "nest_mm",
        "zero_box", "zero_cq",
        "vp_cq"
    };
    const size_t n = sizeof(ids) / sizeof(ids[0]);
    {
        HOST_READ(&app);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        for (size_t i = 0; i < n; i++) {
            const LpLayoutNode *ln = lp_styled_doc_find_by_id(doc, ids[i]);
            assert(ln != NULL);
            fprintf(jf, "  \"%s\": {\"x\": %.3f, \"y\": %.3f, \"w\": %.3f, \"h\": %.3f}%s\n",
                    names[i], ln->abs_x, ln->abs_y, ln->width, ln->height,
                    (i + 1 < n) ? "," : "");
        }
    }
    fprintf(jf, "}\n");
    fclose(jf);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    cairo_set_source_rgb(cr, 1, 1, 1);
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
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, argv[2]) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surf);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
