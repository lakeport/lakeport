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

static void add_input_ex(LpViewMirror *m, uint32_t id, int64_t parent,
                         const char *value, const char *placeholder,
                         bool multiline, const char *classes) {
    LpDataTerm *content = ct(3, 2, R(s(value ? value : ""), unit(), none(),
                                     s(placeholder ? placeholder : ""),
                                     nat(multiline ? 1 : 0)));
    lc_install(m, id, content, classes, value ? value : "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = {.kind = LP_OP_PLACE, .id = id, .has_parent = true,
                        .parent = (uint32_t)parent, .index = (uint32_t)p->child_count};
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <out.png> <out.json>\n", argv[0]);
        return 2;
    }
    const int css_w = 540, css_h = 640, dpr = 2;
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

    /* Section A: ch / rch bars */
    lc_add(&app.mirror, LC_CONTAINER, 10, 1, NULL, "bar b-ch10");
    lc_add(&app.mirror, LC_CONTAINER, 11, 1, NULL, "bar b-ch10-24");
    lc_add(&app.mirror, LC_CONTAINER, 12, 1, NULL, "wrap-24");
    lc_add(&app.mirror, LC_CONTAINER, 13, 12, NULL, "bar b-rch10");
    lc_add(&app.mirror, LC_CONTAINER, 14, 1, NULL, "bar b-ch10-mono");
    lc_add(&app.mirror, LC_CONTAINER, 15, 1, NULL, "bar b-ch-calc");

    /* Section B: field-sizing controls */
    add_input_ex(&app.mirror, 20, 1, "Hi", "", false, "inp p-inp-fixed fs-fixed");
    add_input_ex(&app.mirror, 21, 1, "Hello World", "", false, "inp p-inp-val fs-content");
    add_input_ex(&app.mirror, 22, 1, "", "Enter name", false, "inp p-inp-ph fs-content");
    add_input_ex(&app.mirror, 23, 1, "", "", false, "inp p-inp-empty fs-content");
    add_input_ex(&app.mirror, 24, 1, "Single line", "", true, "ta p-ta-1 fs-content");
    add_input_ex(&app.mirror, 25, 1, "Line one\nLine two is longer\nLine three", "", true, "ta p-ta-3 fs-content");

    /* Section C: tab-size lines */
    lc_add(&app.mirror, LC_TEXT, 30, 1, "\tX", "tab-line t0 pre ts0");
    lc_add(&app.mirror, LC_TEXT, 31, 1, "\tX", "tab-line t2 pre ts2");
    lc_add(&app.mirror, LC_TEXT, 32, 1, "\tX", "tab-line t4 pre ts4");
    lc_add(&app.mirror, LC_TEXT, 33, 1, "\tX", "tab-line t8 pre ts8");
    lc_add(&app.mirror, LC_TEXT, 34, 1, "\tX", "tab-line t40px pre ts40px");
    lc_add(&app.mirror, LC_TEXT, 35, 1, "\tX", "tab-line t4ch pre ts4ch");
    lc_add(&app.mirror, LC_TEXT, 36, 1, "ab\tX", "tab-line t4-mid pre ts4");
    lc_add(&app.mirror, LC_TEXT, 37, 1, "a\tb", "tab-line t0-ab pre ts0");
    lc_add(&app.mirror, LC_TEXT, 38, 1, "a\tb", "tab-line t-norm ts-norm");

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
    const int ids[] = {10, 11, 13, 14, 15, 20, 21, 22, 23, 24, 25, 30, 31, 32, 33, 34, 35, 36, 37, 38};
    const char *names[] = {
        "b_ch10", "b_ch10_24", "b_rch10", "b_ch10_mono", "b_ch_calc",
        "inp_fixed", "inp_val", "inp_ph", "inp_empty", "ta_1", "ta_3",
        "t0", "t2", "t4", "t8", "t40px", "t4ch", "t4_mid", "t0_ab", "t_norm"
    };
    const size_t N = sizeof(ids) / sizeof(ids[0]);
    {
        HOST_READ(&app);
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        for (size_t i = 0; i < N; i++) {
            const LpLayoutNode *n = lp_styled_doc_find_by_id(doc, ids[i]);
            assert(n != NULL);
            fprintf(jf, "  \"%s\": {\"x\": %.3f, \"y\": %.3f, \"w\": %.3f, \"h\": %.3f}%s\n",
                    names[i], n->abs_x, n->abs_y, n->width, n->height,
                    i + 1 < N ? "," : "");
        }
    }
    fprintf(jf, "}\n");
    fclose(jf);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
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
    cairo_surface_flush(surface);
    assert(cairo_surface_write_to_png(surface, argv[2]) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
