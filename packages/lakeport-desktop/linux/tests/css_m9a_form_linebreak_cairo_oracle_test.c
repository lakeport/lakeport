/*
 * M9a Form Pseudo-Elements (::placeholder full spec, ::file-selector-button + <input type="file">)
 * & CSS Text Level 3/4 (line-break: auto | loose | normal | strict | anywhere)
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

static void lc_add_input_ex(LpViewMirror *m, uint32_t id, int64_t parent,
                            const char *classes, const char *value,
                            const char *placeholder, const char *const *kv) {
    LpDataTerm *content = ct(3, 2, R(s(value ? value : ""), unit(), none(),
                                     s(placeholder ? placeholder : ""), nat(0)));
    lc_install(m, id, content, classes, "", kv, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true,
                         .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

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
    app.cfg.exe_dir = (char *)base_dir;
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

    const char *file_kv[] = { "type", "file", NULL };
    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, "", "stage");

    /* P1: ::placeholder color + italic + bold + letter-spacing */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, "", "panel p1");
    lc_add_input_ex(&app.mirror, 101, 100, "in ph-p1a", "", "Italic Rose Hint", NULL);
    lc_add_input_ex(&app.mirror, 102, 100, "in ph-p1b", "", "Spaced Indigo", NULL);

    /* P2: ::placeholder background-color + opacity + text-transform + underline */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, "", "panel p2");
    lc_add_input_ex(&app.mirror, 111, 110, "in ph-p2a", "", "amber badge", NULL);
    lc_add_input_ex(&app.mirror, 112, 110, "in ph-p2b", "", "Faded Underline", NULL);

    /* P3: ::placeholder §3.3 whitelist (disallowed box/border/transform ignored) */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, "", "panel p3");
    lc_add_input_ex(&app.mirror, 121, 120, "in ph-p3", "", "Clean Emerald", NULL);

    /* P4: input[type="text"]::placeholder + value hides placeholder */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, "", "panel p4");
    lc_add_input_ex(&app.mirror, 131, 130, "in ph-p4a", "", "Type Text Match", NULL);
    lc_add_input_ex(&app.mirror, 132, 130, "in ph-p4a", "Typed Value", "Hidden Placeholder", NULL);

    /* P5: Unstyled <input type="file"> Blink UA ::file-selector-button */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, "", "panel p5");
    lc_add_input_ex(&app.mirror, 141, 140, "fin fin-ua", "", NULL, file_kv);

    /* P6: Custom pill ::file-selector-button */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, "", "panel p6");
    lc_add_input_ex(&app.mirror, 151, 150, "fin fin-pill", "", NULL, file_kv);

    /* P7: ::file-selector-button uppercase bordered + display: none */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, "", "panel p7");
    lc_add_input_ex(&app.mirror, 161, 160, "fin fin-em", "", NULL, file_kv);
    lc_add_input_ex(&app.mirror, 162, 160, "fin fin-none", "", NULL, file_kv);

    /* P8: RTL ::file-selector-button + margin-inline-end */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, "", "panel p8");
    lc_add_input_ex(&app.mirror, 171, 170, "fin fin-rtl", "", NULL, file_kv);

    /* P9: line-break: anywhere vs auto on long token */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, "", "panel p9 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, "", "lb-box lb-any");
    lc_add(&app.mirror, LC_TEXT, 182, 181, "ABCDEFGHIJKLMN", "");
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, "", "lb-box lb-auto");
    lc_add(&app.mirror, LC_TEXT, 184, 183, "ABCDEFGHIJKLMN", "");

    /* P10: line-break: loose vs strict on centered punctuation (U+00B7) */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, "", "panel p10 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, "", "lb-box lb-loose");
    lc_add(&app.mirror, LC_TEXT, 192, 191, "AAA\xC2\xB7""BBB\xC2\xB7""CCC", "");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, "", "lb-box lb-strict");
    lc_add(&app.mirror, LC_TEXT, 194, 193, "AAA\xC2\xB7""BBB\xC2\xB7""CCC", "");

    /* P11: line-break: normal vs anywhere on prefix/postfix symbols */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, "", "panel p11 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, "", "lb-box lb-normal");
    lc_add(&app.mirror, LC_TEXT, 202, 201, "$100%-$200%", "");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, "", "lb-box lb-any");
    lc_add(&app.mirror, LC_TEXT, 204, 203, "$100%-$200%", "");

    /* P12: Live Tailwind v4.3.5 placeholder:*, file:*, [line-break:anywhere] */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, "", "panel p12");
    lc_add_input_ex(&app.mirror, 211, 210,
        "in w-[172px] placeholder:italic placeholder:text-rose-600 placeholder:bg-amber-100",
        "", "TW4 Hint", NULL);
    lc_add_input_ex(&app.mirror, 212, 210,
        "fin file:mr-2 file:rounded-full file:border-0 file:bg-violet-100 file:px-3 file:py-1 file:text-xs file:font-semibold file:text-violet-700",
        "", NULL, file_kv);

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 901, 1, 1 };
    req.mirror = &app.mirror;
    req.stylesheet = app.styles;
    req.viewport = app.vp;
    req.interaction = &app.inter;
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.sample_time_ms = 0.0;
    assert(lp_native_frame_build(app.engine, &req, &app.frame, NULL, &error) == LP_NATIVE_READY);

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surface);
    cairo_scale(cr, (double)dpr, (double)dpr);
    {
        HOST_READ(&app);
        assert(host_reader.held);
        LpNativeCanvasView canvas;
        memset(&canvas, 0, sizeof(canvas));
        assert(lp_native_frame_canvas(app.frame, &canvas) == LP_NATIVE_READY);
        cairo_set_source_rgba(cr,
            ((canvas.background_color >> 16) & 0xff) / 255.0,
            ((canvas.background_color >> 8) & 0xff) / 255.0,
            (canvas.background_color & 0xff) / 255.0,
            ((canvas.background_color >> 24) & 0xff) / 255.0);
        cairo_paint(cr);
        paint_node_rec(&app, cr, lp_native_frame_root(app.frame));
    }
    assert(cairo_status(cr) == CAIRO_STATUS_SUCCESS);
    cairo_destroy(cr);
    assert(cairo_surface_write_to_png(surface, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surface);

    lp_native_frame_release(app.frame);
    lp_native_stylesheet_release(app.styles);
    lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lp_mirror_free(&app.mirror);
    return 0;
}
