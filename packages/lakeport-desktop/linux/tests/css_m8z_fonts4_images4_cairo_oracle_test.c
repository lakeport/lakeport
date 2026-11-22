/*
 * M8z CSS Fonts Level 4 (font-variant-*, font-kerning, font-optical-sizing,
 * font-synthesis*) & CSS Images Level 4 (image-set(), image-rendering,
 * image-orientation)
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

static void lc_add_img(LpViewMirror *m, uint32_t id, int64_t parent, const char *src, const char *classes) {
    LpDataTerm *content = ct(3, 3, R(s(src), s(""), nat(0), none(), none(), nat(0), nat(0)));
    lc_install(m, id, content, classes, "", NULL, 0, 0, 0, false);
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

    lp_mirror_init(&app.mirror);
    lc_add(&app.mirror, LC_CONTAINER, 1, -1, "", "stage");

    /* P1: image-rendering: pixelated vs auto on <img> (2x2 upscaled to 68x68) */
    lc_add(&app.mirror, LC_CONTAINER, 100, 1, "", "panel p1 flex-row");
    lc_add_img(&app.mirror, 101, 100, "pix_2x2.png", "swatch ir-pix");
    lc_add_img(&app.mirror, 102, 100, "pix_2x2.png", "swatch ir-auto");

    /* P2: image-rendering: pixelated vs auto on background-image */
    lc_add(&app.mirror, LC_CONTAINER, 110, 1, "", "panel p2 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 111, 110, "", "swatch bg-pix");
    lc_add(&app.mirror, LC_CONTAINER, 112, 110, "", "swatch bg-auto");

    /* P3: image-orientation: from-image vs none on real EXIF Orientation=6 JPEG */
    lc_add(&app.mirror, LC_CONTAINER, 120, 1, "", "panel p3 flex-row");
    lc_add_img(&app.mirror, 121, 120, "exif_rot6.jpg", "swatch exif-box io-from");
    lc_add_img(&app.mirror, 122, 120, "exif_rot6.jpg", "swatch exif-box io-none");

    /* P4: image-set() DPR 2x + -webkit-image-set() + dpi selection */
    lc_add(&app.mirror, LC_CONTAINER, 130, 1, "", "panel p4 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 131, 130, "", "tile is-dpr");
    lc_add(&app.mirror, LC_CONTAINER, 132, 130, "", "tile is-wk");
    lc_add(&app.mirror, LC_CONTAINER, 133, 130, "", "tile is-dpi");

    /* P5: image-set() type() fallback + gradient candidate */
    lc_add(&app.mirror, LC_CONTAINER, 140, 1, "", "panel p5 flex-row");
    lc_add(&app.mirror, LC_CONTAINER, 141, 140, "", "swatch is-type");
    lc_add(&app.mirror, LC_CONTAINER, 142, 140, "", "swatch is-grad");

    /* P6: image-set() in border-image-source */
    lc_add(&app.mirror, LC_CONTAINER, 150, 1, "", "panel p6");
    lc_add(&app.mirror, LC_CONTAINER, 151, 150, "", "bi-box");

    /* P7: font-variant-caps: small-caps vs all-small-caps vs normal */
    lc_add(&app.mirror, LC_CONTAINER, 160, 1, "", "panel p7");
    lc_add(&app.mirror, LC_CONTAINER, 161, 160, "", "trow fvc-norm");
    lc_add(&app.mirror, LC_TEXT,      162, 161, "Hello World", "");
    lc_add(&app.mirror, LC_CONTAINER, 163, 160, "", "trow fvc-sm");
    lc_add(&app.mirror, LC_TEXT,      164, 163, "Hello World", "");
    lc_add(&app.mirror, LC_CONTAINER, 165, 160, "", "trow fvc-all");
    lc_add(&app.mirror, LC_TEXT,      166, 165, "Hello World", "");

    /* P8: font-synthesis-small-caps: none vs auto + font-variant shorthand */
    lc_add(&app.mirror, LC_CONTAINER, 170, 1, "", "panel p8");
    lc_add(&app.mirror, LC_CONTAINER, 171, 170, "", "trow fsc-none");
    lc_add(&app.mirror, LC_TEXT,      172, 171, "No Synth Caps", "");
    lc_add(&app.mirror, LC_CONTAINER, 173, 170, "", "trow fsc-auto");
    lc_add(&app.mirror, LC_TEXT,      174, 173, "Auto Synth 12", "");
    lc_add(&app.mirror, LC_CONTAINER, 175, 170, "", "trow fv-short");
    lc_add(&app.mirror, LC_TEXT,      176, 175, "Short 01234", "");

    /* P9: font-kerning: none vs normal on AVATAR To Wa */
    lc_add(&app.mirror, LC_CONTAINER, 180, 1, "", "panel p9");
    lc_add(&app.mirror, LC_CONTAINER, 181, 180, "", "krow fk-norm");
    lc_add(&app.mirror, LC_TEXT,      182, 181, "AVATAR To Wa", "");
    lc_add(&app.mirror, LC_CONTAINER, 183, 180, "", "krow fk-none");
    lc_add(&app.mirror, LC_TEXT,      184, 183, "AVATAR To Wa", "");

    /* P10: font-synthesis-weight: none vs auto on bold single-weight Inter */
    lc_add(&app.mirror, LC_CONTAINER, 190, 1, "", "panel p10");
    lc_add(&app.mirror, LC_CONTAINER, 191, 190, "", "krow fsw-none");
    lc_add(&app.mirror, LC_TEXT,      192, 191, "Bold NoSynth", "");
    lc_add(&app.mirror, LC_CONTAINER, 193, 190, "", "krow fsw-auto");
    lc_add(&app.mirror, LC_TEXT,      194, 193, "Bold AutoSyn", "");

    /* P11: font-synthesis-style: none vs auto on italic single-weight Inter */
    lc_add(&app.mirror, LC_CONTAINER, 200, 1, "", "panel p11");
    lc_add(&app.mirror, LC_CONTAINER, 201, 200, "", "krow fss-none");
    lc_add(&app.mirror, LC_TEXT,      202, 201, "Italic NoSyn", "");
    lc_add(&app.mirror, LC_CONTAINER, 203, 200, "", "krow fss-auto");
    lc_add(&app.mirror, LC_TEXT,      204, 203, "Italic AutoS", "");

    /* P12: Live Tailwind CSS v4.3.5 arbitrary M8z utilities */
    lc_add(&app.mirror, LC_CONTAINER, 210, 1, "", "panel p12");
    lc_add(&app.mirror, LC_CONTAINER, 211, 210, "",
           "w-full text-[15px] leading-[24px] text-slate-900 "
           "[font-variant-caps:small-caps] [font-kerning:none]");
    lc_add(&app.mirror, LC_TEXT, 212, 211, "TW4 SmallCaps", "");
    lc_add(&app.mirror, LC_CONTAINER, 213, 210, "",
           "mt-[6px] w-[168px] h-[48px] [image-rendering:pixelated] "
           "[background-image:image-set(url('iset_1x.png')_1x,url('iset_2x.png')_2x)] bg-cover");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 826, 1, 1 };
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
