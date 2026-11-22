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

        lp_measurer_destroy(tm);
    }

    /* Release Cairo static scaled-font holdover caches before Fontconfig teardown,
     * then run idempotent explicit global Fontconfig shutdown. */
    cairo_debug_reset_static_data();
    lp_pango_global_shutdown();
    lp_pango_global_shutdown();

    printf("PASS: lsan_pango_teardown (4 cycles, strict detect_leaks=1, 0 suppressions)\n");
    return 0;
}
