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

static void lc_add_kv(LpViewMirror *m, uint32_t id, int64_t parent, const char *classes,
                      const char *k1, const char *v1) {
    const char *kv[3] = { k1, v1, NULL };
    lc_install(m, id, lc_content(LC_CONTAINER, NULL), classes, NULL, (k1 && v1) ? kv : NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = (uint32_t)parent,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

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

    /* Panel 1: Multi-item content + hex escape + CSS Content 3 / alt-text */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p1");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "row p1-multi");
    lc_add(&app.mirror, LC_TEXT,      102, 101, "Title", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 103, 100, NULL, "row p1-alt");
    lc_add(&app.mirror, LC_TEXT,      104, 103, "AltCheck", NULL);

    /* Panel 2: attr(data-tag) + attr(data-tag, "NONE") fallback */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p2");
    lc_add_kv(&app.mirror, 111, 110, "row p2-attr", "data-tag", "PRO");
    lc_add(&app.mirror, LC_TEXT,      112, 111, " Plan", NULL);
    lc_add_kv(&app.mirror, 113, 110, "row p2-attr", NULL, NULL);
    lc_add(&app.mirror, LC_TEXT,      114, 113, " Plan", NULL);

    /* Panel 3: Simple counter-reset + counter-increment + counter() */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p3 p3-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "row p3-step");
    lc_add(&app.mirror, LC_TEXT,      122, 121, "Alpha", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 123, 120, NULL, "row p3-step");
    lc_add(&app.mirror, LC_TEXT,      124, 123, "Beta", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 125, 120, NULL, "row p3-step");
    lc_add(&app.mirror, LC_TEXT,      126, 125, "Gamma", NULL);

    /* Panel 4: Counter styles (upper-roman, lower-alpha, decimal-leading-zero) */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, NULL, "panel p4 p4-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, NULL, "row p4-rom");
    lc_add(&app.mirror, LC_TEXT,      132, 131, " Roman", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, NULL, "row p4-alp");
    lc_add(&app.mirror, LC_TEXT,      134, 133, " Alpha", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 135, 130, NULL, "row p4-dlz");
    lc_add(&app.mirror, LC_TEXT,      136, 135, " Zero", NULL);

    /* Panel 5: Nested counters(sec, ".") TOC */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, NULL, "panel p5 p5-toc");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, NULL, "p5-item");
    lc_add(&app.mirror, LC_TEXT,      142, 141, " Intro", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 143, 141, NULL, "p5-toc p5-indent");
    lc_add(&app.mirror, LC_CONTAINER, 144, 143, NULL, "p5-item");
    lc_add(&app.mirror, LC_TEXT,      145, 144, " SubA", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 146, 143, NULL, "p5-item");
    lc_add(&app.mirror, LC_TEXT,      147, 146, " SubB", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 148, 140, NULL, "p5-item");
    lc_add(&app.mirror, LC_TEXT,      149, 148, " End", NULL);

    /* Panel 6: counter-set + counter-increment + display:none / display:contents skipping */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, NULL, "panel p6 p6-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, NULL, "row p6-set");
    lc_add(&app.mirror, LC_TEXT,      152, 151, " Set10", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 153, 150, NULL, "p6-dnone");
    lc_add(&app.mirror, LC_CONTAINER, 154, 153, NULL, "row p6-inc");
    lc_add(&app.mirror, LC_CONTAINER, 155, 150, NULL, "p6-dcont");
    lc_add(&app.mirror, LC_CONTAINER, 156, 155, NULL, "row p6-inc");
    lc_add(&app.mirror, LC_TEXT,      157, 156, " Next11", NULL);

    /* Panel 7: quotes: auto nested open-quote / close-quote */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, NULL, "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, NULL, "row p7-q");
    lc_add(&app.mirror, LC_TEXT,      162, 161, "Outer ", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 163, 161, NULL, "p7-qin");
    lc_add(&app.mirror, LC_TEXT,      164, 163, "Inner", NULL);

    /* Panel 8: custom quotes + no-open-quote + quotes: none */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, NULL, "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, NULL, "row p8-fr");
    lc_add(&app.mirror, LC_TEXT,      172, 171, "A ", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 173, 171, NULL, "p8-frin");
    lc_add(&app.mirror, LC_TEXT,      174, 173, "B", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 175, 170, NULL, "row p8-noopen");
    lc_add(&app.mirror, LC_CONTAINER, 176, 175, NULL, "p8-frin");
    lc_add(&app.mirror, LC_TEXT,      177, 176, "Deep", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 178, 170, NULL, "row p8-qnone");
    lc_add(&app.mirror, LC_TEXT,      179, 178, "Bare", NULL);

    /* Panel 9: Decorative empty content: "" inline-block badge + block bar */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, NULL, "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, NULL, "row p9-dot");
    lc_add(&app.mirror, LC_TEXT,      182, 181, "Live Status", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, NULL, "p9-bar");
    lc_add(&app.mirror, LC_TEXT,      184, 183, "Divider", NULL);

    /* Panel 10: display: list-item integrated with counter-reset: list-item 10 */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, NULL, "panel p10 p10-wrap");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, NULL, "p10-li");
    lc_add(&app.mirror, LC_TEXT,      192, 191, "ItemX", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, NULL, "p10-li");
    lc_add(&app.mirror, LC_TEXT,      194, 193, "ItemY", NULL);

    /* Panel 11: content: none override suppresses ::before while ::after stays */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, NULL, "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, NULL, "row p11-box p11-suppress");
    lc_add(&app.mirror, LC_TEXT,      202, 201, "Clean", NULL);

    /* Panel 12: Tailwind v4 --tw-content var() + inline-block chip + attr() */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, NULL, "panel p12");
    lc_add_kv(&app.mirror, 211, 210, "row p12-tw", "data-v", "v4");
    lc_add(&app.mirror, LC_TEXT,      212, 211, "Tailwind ", NULL);
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, NULL, "row p12-chip");
    lc_add(&app.mirror, LC_TEXT,      214, 213, "Badge", NULL);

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
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_document(app.frame)->root);
    }
    cairo_surface_flush(surf);
    assert(cairo_surface_write_to_png(surf, argv[2]) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
