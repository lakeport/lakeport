/* Strict LSan regression test for Linux Pango/Fontconfig teardown (zero suppressions).
 * Exercises repeated measurer creation, text measurement, layout build, measurer destroy,
 * and lp_pango_global_shutdown() under ASAN_OPTIONS=detect_leaks=1 with NO LSAN_OPTIONS. */
#include "../text_pango_native.h"
#include "../layout_native.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    /* Repeated create -> measure -> layout -> destroy cycles. */
    for (int cycle = 0; cycle < 4; cycle++) {
        LpTextMeasurer *tm = NULL;
        LpPangoStatus st = lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL);
        assert(st == LP_PANGO_READY && tm != NULL);

        LpComputedStyle style = {0};
        lp_computed_style_init(&style);
        LpTextMetrics metrics = {0};
        lp_measurer_measure(tm, "Lakeport strict LSan teardown check", &style, 320.0f, 0, &metrics);
        assert(metrics.width > 0.0f && metrics.height > 0.0f);
        lp_computed_style_free(&style);

        LpStyledDocument doc = {0};
        lp_styled_doc_init(&doc);
        LpViewport vp = lp_viewport_make(640.0f, 480.0f, 1.0f, 1.0f, false);
        LpNativeStatus build_st = lp_styled_doc_build_checked(
            &doc, NULL, NULL, tm, vp, NULL, NULL, 0, NULL, false, NULL, NULL);
        assert(build_st == LP_NATIVE_READY && doc.root != NULL);
        lp_styled_doc_free(&doc);

        /* Exercise Cairo surface + PangoCairo glyph rendering to ensure holdover caches clean up. */
        cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 256, 64);
        assert(surf != NULL);
        cairo_t *cr = cairo_create(surf);
        assert(cr != NULL);
        PangoLayout *pl = lp_measurer_pango_layout(tm);
        assert(pl != NULL);
        pango_layout_set_text(pl, "Cairo + Fontconfig LSan clean teardown", -1);
        cairo_move_to(cr, 4.0, 8.0);
        pango_cairo_show_layout(cr, pl);
        g_object_unref(pl);
        cairo_destroy(cr);
        cairo_surface_destroy(surf);

        lp_measurer_destroy(tm);

        /* Verify shutdown + re-initialization mid-process leaves zero leaks. */
        if (cycle == 1) {
            lp_native_text_shutdown();
        }
    }

    /* Idempotent explicit full Linux text-stack teardown (Cairo + Fontconfig). */
    lp_native_text_shutdown();
    lp_native_text_shutdown();

    printf("PASS: lsan_pango_teardown (4 cycles + Cairo paint + re-init, strict detect_leaks=1, 0 suppressions)\n");
    return 0;
}
