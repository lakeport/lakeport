/*
 * M8w CSS Counter Styles Level 3 (@counter-style & symbols())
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

static uint32_t g_id = 10u;

static uint32_t add_el(LpViewMirror *m, int64_t parent, const char *cls) {
    uint32_t id = g_id++;
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
    return id;
}

static void add_item(LpViewMirror *m, int64_t parent, const char *cls, const char *txt) {
    uint32_t li = add_el(m, parent, cls);
    uint32_t tid = g_id++;
    lc_add(m, LC_TEXT, tid, li, txt, NULL);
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
    app.cfg.css_path = strdup(lpcss_path);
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

    /* P1: cyclic */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p1");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-cyclic");
        add_item(&app.mirror, ul, "li", "Alpha");
        add_item(&app.mirror, ul, "li", "Beta");
        add_item(&app.mirror, ul, "li", "Gamma");
        add_item(&app.mirror, ul, "li", "Wrap");
    }
    /* P2: fixed 5 + out-of-range fallback keeping primary prefix/suffix */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p2");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-fixed");
        add_item(&app.mirror, ul, "li", "Five");
        add_item(&app.mirror, ul, "li", "Six");
        add_item(&app.mirror, ul, "li", "Seven");
        add_item(&app.mirror, ul, "li", "Fall8");
    }
    /* P3: symbolic */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p3");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-sym");
        add_item(&app.mirror, ul, "li", "One");
        add_item(&app.mirror, ul, "li", "Two");
        add_item(&app.mirror, ul, "li", "Three");
        add_item(&app.mirror, ul, "li", "Four");
    }
    /* P4: alphabetic (Greek symbols) */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p4");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-alpha");
        add_item(&app.mirror, ul, "li", "First");
        add_item(&app.mirror, ul, "li", "Second");
        add_item(&app.mirror, ul, "li", "Third");
        add_item(&app.mirror, ul, "li", "Fourth");
    }
    /* P5: numeric + pad: 4 "0" + negative: "(" ")" */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p5");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-padneg");
        add_item(&app.mirror, ul, "li", "Neg2");
        add_item(&app.mirror, ul, "li", "Neg1");
        add_item(&app.mirror, ul, "li", "Zero");
        add_item(&app.mirror, ul, "li", "Pos1");
    }
    /* P6: additive */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p6");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-add");
        add_item(&app.mirror, ul, "li", "Four");
        add_item(&app.mirror, ul, "li", "Five");
        add_item(&app.mirror, ul, "li", "Six");
        add_item(&app.mirror, ul, "li", "Seven");
    }
    /* P7: range + fallback chain */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p7");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-rngfb");
        add_item(&app.mirror, ul, "li", "In1");
        add_item(&app.mirror, ul, "li", "In2");
        add_item(&app.mirror, ul, "li", "Out3");
        add_item(&app.mirror, ul, "li", "Out4");
    }
    /* P8: extends */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p8");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-ext");
        add_item(&app.mirror, ul, "li", "Bit1");
        add_item(&app.mirror, ul, "li", "Bit2");
        add_item(&app.mirror, ul, "li", "Bit3");
        add_item(&app.mirror, ul, "li", "Bit4");
    }
    /* P9: anonymous symbols() inside */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p9");
        uint32_t ul = add_el(&app.mirror, p, "lst lst-symfn");
        add_item(&app.mirror, ul, "li", "Plus");
        add_item(&app.mirror, ul, "li", "Minus");
        add_item(&app.mirror, ul, "li", "Equal");
        add_item(&app.mirror, ul, "li", "Cycle");
    }
    /* P10: counter() & counters() in ::before / ::after */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p10");
        uint32_t gc = add_el(&app.mirror, p, "gc-root");
        add_item(&app.mirror, gc, "gc-row", "Intro");
        add_item(&app.mirror, gc, "gc-row", "Main");
        uint32_t sub = add_el(&app.mirror, gc, "gc-sub");
        add_item(&app.mirror, sub, "gc-row", "SubA");
        add_item(&app.mirror, sub, "gc-row", "SubB");
    }
    /* P11: @layer + @media + @supports + overridden lower-roman */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p11");
        uint32_t ul1 = add_el(&app.mirror, p, "lst lst-layer");
        add_item(&app.mirror, ul1, "li", "Layer");
        add_item(&app.mirror, ul1, "li", "Media");
        uint32_t ul2 = add_el(&app.mirror, p, "lst lst-rom");
        add_item(&app.mirror, ul2, "li", "Rom1");
        add_item(&app.mirror, ul2, "li", "Rom2");
    }
    /* P12: @supports green badge + live Tailwind CSS v4.3.5 */
    {
        uint32_t p = add_el(&app.mirror, 1, "panel p12");
        uint32_t wrap = add_el(&app.mirror, p, "p12-wrap w-[174px] h-[88px] bg-slate-100 rounded p-[6px]");
        add_el(&app.mirror, wrap, "p12-sup");
        uint32_t ul = add_el(&app.mirror, wrap, "pl-[42px]");
        add_item(&app.mirror, ul, "list-item [list-style-type:tw-badge]", "TW1");
        add_item(&app.mirror, ul, "list-item [list-style-type:tw-badge]", "TW2");
        add_item(&app.mirror, ul, "list-item [list-style-type:symbols(cyclic_'*'_'#')]", "Sym1");
        add_item(&app.mirror, ul, "list-item [list-style-type:symbols(cyclic_'*'_'#')]", "Sym2");
    }

    host_layout(&app);
    assert(!app.terminal && app.frame);

    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, css_w * dpr, css_h * dpr);
    assert(surf && cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS);
    cairo_t *cr = cairo_create(surf);
    cairo_scale(cr, (double)dpr, (double)dpr);
    assert(render_scene(&app, cr, css_w, css_h));
    cairo_destroy(cr);

    assert(cairo_surface_write_to_png(surf, out_png) == CAIRO_STATUS_SUCCESS);
    cairo_surface_destroy(surf);
    host_cleanup(&app);
    return 0;
}
