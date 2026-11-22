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

static void lc_add_img(LpViewMirror *m, uint32_t id, int64_t parent, const char *src, const char *classes) {
    LpDataTerm *content = ct(3, 3, R(s(src), s(""), nat(0), none(), none(), nat(0), nat(0)));
    lc_install(m, id, content, classes, "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = {.kind = LP_OP_PLACE, .id = id, .has_parent = true,
                        .parent = (uint32_t)parent, .index = (uint32_t)p->child_count};
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <img_data_uri_file> <out.png>\n", argv[0]);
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

    size_t uri_len = 0;
    uint8_t *uri_raw = read_entire_file(argv[2], &uri_len);
    assert(uri_raw && uri_len > 0);
    while (uri_len > 0 && (uri_raw[uri_len - 1] == '\n' || uri_raw[uri_len - 1] == '\r')) uri_raw[--uri_len] = 0;
    const char *img_uri = (const char *)uri_raw;

    lc_add(&app.mirror, LC_CONTAINER, 1, -1, NULL, "stage");

    /* Row 1: place-self (1-val, 2-val, safe/unsafe) & place-content */
    lc_add(&app.mirror, LC_CONTAINER, 10, 1, NULL, "panel p-ps-grid1");
    lc_add(&app.mirror, LC_CONTAINER, 11, 10, NULL, "chip c-red ps-start");
    lc_add(&app.mirror, LC_CONTAINER, 12, 10, NULL, "chip c-green ps-center");
    lc_add(&app.mirror, LC_CONTAINER, 13, 10, NULL, "chip c-blue ps-end");
    lc_add(&app.mirror, LC_CONTAINER, 14, 10, NULL, "chip-s c-amber ps-stretch");

    lc_add(&app.mirror, LC_CONTAINER, 20, 1, NULL, "panel p-ps-grid2");
    lc_add(&app.mirror, LC_CONTAINER, 21, 20, NULL, "chip c-red ps-start-end");
    lc_add(&app.mirror, LC_CONTAINER, 22, 20, NULL, "chip c-green ps-end-start");
    lc_add(&app.mirror, LC_CONTAINER, 23, 20, NULL, "chip c-blue ps-safe-ce");
    lc_add(&app.mirror, LC_CONTAINER, 24, 20, NULL, "chip-h c-purple ps-center-stretch");

    lc_add(&app.mirror, LC_CONTAINER, 30, 1, NULL, "panel p-ps-content");
    lc_add(&app.mirror, LC_CONTAINER, 31, 30, NULL, "cell c-red");
    lc_add(&app.mirror, LC_CONTAINER, 32, 30, NULL, "cell c-green");
    lc_add(&app.mirror, LC_CONTAINER, 33, 30, NULL, "cell c-blue");
    lc_add(&app.mirror, LC_CONTAINER, 34, 30, NULL, "cell c-amber");

    /* Row 2: object-fit + object-position on real 80x40 4-quadrant PNG */
    lc_add(&app.mirror, LC_CONTAINER, 40, 1, NULL, "panel p-obj-contain");
    lc_add_img(&app.mirror, 41, 40, img_uri, "im im-left of-contain-top");
    lc_add_img(&app.mirror, 42, 40, img_uri, "im im-right of-contain-bottom");

    lc_add(&app.mirror, LC_CONTAINER, 50, 1, NULL, "panel p-obj-cover");
    lc_add_img(&app.mirror, 51, 50, img_uri, "im im-left of-cover-left");
    lc_add_img(&app.mirror, 52, 50, img_uri, "im im-right of-cover-right");

    lc_add(&app.mirror, LC_CONTAINER, 60, 1, NULL, "panel p-obj-none-sd");
    lc_add_img(&app.mirror, 61, 60, img_uri, "im im-left of-none-pos");
    lc_add_img(&app.mirror, 62, 60, img_uri, "im im-right of-scaledown-pos");

    /* Row 3: vertical-align (edges, script/text, lengths/percentages) */
    lc_add(&app.mirror, LC_CONTAINER, 70, 1, NULL, "panel p-va-edges");
    lc_add(&app.mirror, LC_CONTAINER, 71, 70, NULL, "va-anchor");
    lc_add(&app.mirror, LC_CONTAINER, 72, 70, NULL, "va-box c-red va-top");
    lc_add(&app.mirror, LC_CONTAINER, 73, 70, NULL, "va-box c-green va-middle");
    lc_add(&app.mirror, LC_CONTAINER, 74, 70, NULL, "va-box c-blue va-bottom");
    lc_add(&app.mirror, LC_CONTAINER, 75, 70, NULL, "va-box c-amber va-baseline");

    lc_add(&app.mirror, LC_CONTAINER, 80, 1, NULL, "panel p-va-script");
    lc_add(&app.mirror, LC_CONTAINER, 81, 80, NULL, "va-anchor");
    lc_add(&app.mirror, LC_CONTAINER, 82, 80, NULL, "va-sm c-red va-super");
    lc_add(&app.mirror, LC_CONTAINER, 83, 80, NULL, "va-sm c-green va-sub");
    lc_add(&app.mirror, LC_CONTAINER, 84, 80, NULL, "va-sm c-blue va-text-top");
    lc_add(&app.mirror, LC_CONTAINER, 85, 80, NULL, "va-sm c-amber va-text-bottom");

    lc_add(&app.mirror, LC_CONTAINER, 90, 1, NULL, "panel p-va-lengths");
    lc_add(&app.mirror, LC_CONTAINER, 91, 90, NULL, "va-anchor");
    lc_add(&app.mirror, LC_CONTAINER, 92, 90, NULL, "va-box c-red va-up16");
    lc_add(&app.mirror, LC_CONTAINER, 93, 90, NULL, "va-box c-green va-dn12");
    lc_add(&app.mirror, LC_CONTAINER, 94, 90, NULL, "va-box c-blue va-p50");
    lc_add(&app.mirror, LC_CONTAINER, 95, 90, NULL, "va-box c-amber va-m25");

    /* Row 4: color-scheme + light-dark() (explicit, inherited, light dark + only dark) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, NULL, "panel p-cs-pair");
    lc_add(&app.mirror, LC_CONTAINER, 101, 100, NULL, "cs-card cs-light");
    lc_add(&app.mirror, LC_CONTAINER, 102, 100, NULL, "cs-card cs-dark");

    lc_add(&app.mirror, LC_CONTAINER, 110, 1, NULL, "panel p-cs-inherit");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, NULL, "cs-inh-child");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, NULL, "cs-inh-override");

    lc_add(&app.mirror, LC_CONTAINER, 120, 1, NULL, "panel p-cs-both");
    lc_add(&app.mirror, LC_CONTAINER, 121, 120, NULL, "cs-only-dark-badge");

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
    assert(cairo_surface_write_to_png(surface, argv[3]) == CAIRO_STATUS_SUCCESS);

    cairo_destroy(cr);
    cairo_surface_destroy(surface);
    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    free(uri_raw);
    return 0;
}
