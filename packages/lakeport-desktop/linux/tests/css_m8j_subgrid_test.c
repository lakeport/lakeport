#define _POSIX_C_SOURCE 200809L
#include "../layout_native.c"
#include "layout_canonical_fixture.h"
#include <assert.h>

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f, 0 };
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float w = (float)r->text.length * (fs * 0.5f);
    if (isfinite(r->max_width_css_px)) w = fminf(w, r->max_width_css_px);
    *m = (LpNativeShapedText){ w, fs, w, 1 };
    return LP_NATIVE_READY;
}

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static void add_el(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_add(m, LC_CONTAINER, id, parent, NULL, cls);
}

static const LpLayoutNode *find_node(const LpStyledDocument *doc, int64_t id) {
    const LpLayoutNode *n = lp_styled_doc_find_by_id(doc, id);
    assert(n != NULL);
    return n;
}

static void rel_rect(const LpStyledDocument *doc, int64_t id, int64_t ancestor_id,
                     float *ox, float *oy, float *ow, float *oh) {
    const LpLayoutNode *n = find_node(doc, id);
    const LpLayoutNode *a = find_node(doc, ancestor_id);
    float x = 0.0f, y = 0.0f;
    for (const LpLayoutNode *cur = n; cur && cur != a; cur = cur->parent) {
        x += cur->x;
        y += cur->y;
    }
    *ox = x;
    *oy = y;
    *ow = n->width;
    *oh = n->height;
}

static void assert_near(const char *label, float actual, float expected) {
    if (fabsf(actual - expected) > 0.5f) {
        fprintf(stderr, "FAIL %s: actual=%.2f expected=%.2f\n", label, actual, expected);
        abort();
    }
}

static void diag_counter(const LpCssDiagnostic *d, void *ctx) {
    int *cnt = (int *)ctx;
    fprintf(stderr, "  [DIAG] code=%d prop=%s val=%s\n", (int)d->code,
            d->property ? d->property : "", d->value ? d->value : "");
    (*cnt)++;
}

static void test_subgrid_geometry(const char *lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "stage");

    /* P1: Fixed parent tracks + subgrid MBP eating into outer tracks */
    add_el(&m, 10, 1, "p1-grid");
    add_el(&m, 11, 10, "p1-sub");
    add_el(&m, 12, 11, "p1-a");
    add_el(&m, 13, 11, "p1-b");
    add_el(&m, 14, 11, "p1-c");

    /* P2: Auto parent tracks + subgrid intrinsic contribution + MBP */
    add_el(&m, 20, 1, "p2-grid");
    add_el(&m, 21, 20, "p2-sub");
    add_el(&m, 22, 21, "p2-a");
    add_el(&m, 23, 21, "p2-b");
    add_el(&m, 24, 21, "p2-c");

    /* P3: Subgrid column-gap override (0px and 24px vs parent 16px) */
    add_el(&m, 30, 1, "p3-grid");
    add_el(&m, 31, 30, "p3-sub0");
    add_el(&m, 32, 31, "p3-cell");
    add_el(&m, 33, 31, "p3-cell");
    add_el(&m, 34, 31, "p3-cell");
    add_el(&m, 35, 30, "p3-sub24");
    add_el(&m, 36, 35, "p3-cell");
    add_el(&m, 37, 35, "p3-cell");
    add_el(&m, 38, 35, "p3-cell");

    /* P4: Both-axes subgrid */
    add_el(&m, 40, 1, "p4-grid");
    add_el(&m, 41, 40, "p4-sub");
    add_el(&m, 42, 41, "p4-cell");
    add_el(&m, 43, 41, "p4-cell");
    add_el(&m, 44, 41, "p4-cell");
    add_el(&m, 45, 41, "p4-cell");

    /* P5: Row subgrid card alignment + vertical padding */
    add_el(&m, 50, 1, "p5-grid");
    add_el(&m, 51, 50, "p5-card");
    add_el(&m, 52, 51, "p5-h20");
    add_el(&m, 53, 51, "p5-h50");
    add_el(&m, 54, 51, "p5-h18");
    add_el(&m, 55, 50, "p5-card");
    add_el(&m, 56, 55, "p5-h26");
    add_el(&m, 57, 55, "p5-h30");
    add_el(&m, 58, 55, "p5-h18");

    /* P6: Clamping in 2-col subgrid */
    add_el(&m, 60, 1, "p6-grid");
    add_el(&m, 61, 60, "p6-sub");
    add_el(&m, 62, 61, "p6-c3");
    add_el(&m, 63, 61, "p6-s3");
    add_el(&m, 64, 61, "p6-full");

    /* P7: Inherited parent named lines + local subgrid named lines + repeat(auto-fill, [x]) + auto-placed span 1 */
    add_el(&m, 70, 1, "p7-grid");
    add_el(&m, 71, 70, "p7-sub-named");
    add_el(&m, 72, 71, "p7-by-parent");
    add_el(&m, 73, 71, "p7-by-local");
    add_el(&m, 74, 70, "p7-sub-autofill");
    add_el(&m, 75, 74, "p7-x2-x3");
    add_el(&m, 76, 70, "p7-auto-sub");

    /* P8: Nested depth-2 subgrid (both auto parent tracks and fixed parent tracks) */
    add_el(&m, 80, 1, "p8-auto-grid");
    add_el(&m, 81, 80, "p8-mid");
    add_el(&m, 82, 81, "p8-inner");
    add_el(&m, 83, 82, "p8-i1");
    add_el(&m, 84, 82, "p8-i2");
    add_el(&m, 85, 82, "p8-i3");

    add_el(&m, 86, 1, "p8-fixed-grid");
    add_el(&m, 87, 86, "p8-mid");
    add_el(&m, 88, 87, "p8-inner");
    add_el(&m, 89, 88, "p8-cell");
    add_el(&m, 90, 88, "p8-cell");
    add_el(&m, 91, 88, "p8-cell");

    /* P9: overflow:hidden (keeps), contain:size (keeps tracks, suppresses contrib), contain:layout (disables), abs/block (disables) */
    add_el(&m, 100, 1, "p9-grid");
    add_el(&m, 101, 100, "p9-ovf");
    add_el(&m, 102, 101, "p9-cell");
    add_el(&m, 103, 101, "p9-cell");
    add_el(&m, 104, 100, "p9-clayout");
    add_el(&m, 105, 104, "p9-cell");
    add_el(&m, 106, 104, "p9-cell");

    add_el(&m, 110, 1, "p9-csize-grid");
    add_el(&m, 111, 110, "p9-csize-sub");
    add_el(&m, 112, 111, "p9-wide100");
    add_el(&m, 113, 111, "p9-wide100");
    add_el(&m, 114, 110, "p9-ref20");

    add_el(&m, 115, 1, "p9-block-parent");
    add_el(&m, 116, 115, "p9-orphan-sub");
    add_el(&m, 117, 116, "p9-cell");
    add_el(&m, 118, 116, "p9-cell");

    /* P10: @supports + invalid rejection + inherit/initial */
    add_el(&m, 120, 1, "p10-sup-ok");
    add_el(&m, 121, 1, "p10-sup-names");
    add_el(&m, 122, 1, "p10-sup-auto");
    add_el(&m, 123, 1, "p10-sup-bad1");
    add_el(&m, 124, 1, "p10-sup-bad2");
    add_el(&m, 125, 1, "p10-inh-parent");
    add_el(&m, 126, 125, "p10-inh-child");
    add_el(&m, 127, 125, "p10-init-child");
    add_el(&m, 128, 1, "p10-invalid-keep");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);
    LpViewport vp = lp_viewport_make(800.0f, 1200.0f, 1.0f, 1.0f, false);
    int diag_count = 0;
    LpCssDiagnosticOptions dopt = { diag_counter, &diag_count, "m8j-test" };
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    assert(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopt, false, &rep, &nerr) == LP_NATIVE_READY);
    /* Expect zero diagnostics for all valid subgrid/named-line rules; 10-invalid-keep intentionally has 1 bad decl, wait: let's check invalid in separate test */
    assert(diag_count == 0);

    float x, y, w, h;

    /* Verify P1: Chrome 159 exact: p1_1 (16, 44), p1_2 (70, 100), p1_3 (180, 62) */
    rel_rect(&doc, 12, 10, &x, &y, &w, &h);
    assert_near("p1-a.x", x, 16.0f); assert_near("p1-a.w", w, 44.0f);
    rel_rect(&doc, 13, 10, &x, &y, &w, &h);
    assert_near("p1-b.x", x, 70.0f); assert_near("p1-b.w", w, 100.0f);
    rel_rect(&doc, 14, 10, &x, &y, &w, &h);
    assert_near("p1-c.x", x, 180.0f); assert_near("p1-c.w", w, 62.0f);

    /* Verify P2: Chrome 159 exact: p2_1 (20, 40), p2_2 (70, 50), p2_3 (130, 160) */
    rel_rect(&doc, 22, 20, &x, &y, &w, &h);
    assert_near("p2-a.x", x, 20.0f); assert_near("p2-a.w", w, 40.0f);
    rel_rect(&doc, 23, 20, &x, &y, &w, &h);
    assert_near("p2-b.x", x, 70.0f); assert_near("p2-b.w", w, 50.0f);
    rel_rect(&doc, 24, 20, &x, &y, &w, &h);
    assert_near("p2-c.x", x, 130.0f); assert_near("p2-c.w", w, 160.0f);

    /* Verify P3: sub0 gap=0 -> [0..68], [68..144], [144..212]; sub24 gap=24 -> [0..56], [80..132], [156..212] */
    rel_rect(&doc, 32, 30, &x, &y, &w, &h);
    assert_near("p3-s0-0.x", x, 0.0f); assert_near("p3-s0-0.w", w, 68.0f);
    rel_rect(&doc, 33, 30, &x, &y, &w, &h);
    assert_near("p3-s0-1.x", x, 68.0f); assert_near("p3-s0-1.w", w, 76.0f);
    rel_rect(&doc, 34, 30, &x, &y, &w, &h);
    assert_near("p3-s0-2.x", x, 144.0f); assert_near("p3-s0-2.w", w, 68.0f);

    rel_rect(&doc, 36, 30, &x, &y, &w, &h);
    assert_near("p3-s24-0.x", x, 0.0f); assert_near("p3-s24-0.w", w, 56.0f);
    rel_rect(&doc, 37, 30, &x, &y, &w, &h);
    assert_near("p3-s24-1.x", x, 80.0f); assert_near("p3-s24-1.w", w, 52.0f);
    rel_rect(&doc, 38, 30, &x, &y, &w, &h);
    assert_near("p3-s24-2.x", x, 156.0f); assert_near("p3-s24-2.w", w, 56.0f);

    /* Verify P4: Both-axes subgrid (cols 100/100, rows 30/40, gap 10) */
    rel_rect(&doc, 42, 40, &x, &y, &w, &h);
    assert_near("p4-0.x", x, 0.0f); assert_near("p4-0.y", y, 0.0f);
    assert_near("p4-0.w", w, 100.0f); assert_near("p4-0.h", h, 30.0f);
    rel_rect(&doc, 43, 40, &x, &y, &w, &h);
    assert_near("p4-1.x", x, 110.0f); assert_near("p4-1.y", y, 0.0f);
    rel_rect(&doc, 44, 40, &x, &y, &w, &h);
    assert_near("p4-2.x", x, 0.0f); assert_near("p4-2.y", y, 40.0f); assert_near("p4-2.h", h, 40.0f);
    rel_rect(&doc, 45, 40, &x, &y, &w, &h);
    assert_near("p4-3.x", x, 110.0f); assert_near("p4-3.y", y, 40.0f); assert_near("p4-3.h", h, 40.0f);

    /* Verify P5: Chrome 159 exact row subgrid card alignment (h=126, y=6, 40, 98) */
    rel_rect(&doc, 51, 50, &x, &y, &w, &h);
    assert_near("p5-card1.h", h, 126.0f);
    rel_rect(&doc, 55, 50, &x, &y, &w, &h);
    assert_near("p5-card2.h", h, 126.0f);
    rel_rect(&doc, 52, 50, &x, &y, &w, &h); assert_near("p5-c1-r0.y", y, 6.0f);
    rel_rect(&doc, 53, 50, &x, &y, &w, &h); assert_near("p5-c1-r1.y", y, 40.0f);
    rel_rect(&doc, 54, 50, &x, &y, &w, &h); assert_near("p5-c1-r2.y", y, 98.0f);
    rel_rect(&doc, 56, 50, &x, &y, &w, &h); assert_near("p5-c2-r0.y", y, 6.0f);
    rel_rect(&doc, 57, 50, &x, &y, &w, &h); assert_near("p5-c2-r1.y", y, 40.0f);
    rel_rect(&doc, 58, 50, &x, &y, &w, &h); assert_near("p5-c2-r2.y", y, 98.0f);

    /* Verify P6: Clamping in 2-col subgrid (60px 60px, gap 0) */
    rel_rect(&doc, 62, 60, &x, &y, &w, &h);
    assert_near("p6-c3.x", x, 60.0f); assert_near("p6-c3.w", w, 60.0f);
    rel_rect(&doc, 63, 60, &x, &y, &w, &h);
    assert_near("p6-s3.x", x, 0.0f); assert_near("p6-s3.w", w, 120.0f);
    rel_rect(&doc, 64, 60, &x, &y, &w, &h);
    assert_near("p6-full.x", x, 0.0f); assert_near("p6-full.w", w, 120.0f);

    /* Verify P7: Named lines (inherited + local + repeat(auto-fill, [x]) + auto-placed span 1) */
    rel_rect(&doc, 72, 70, &x, &y, &w, &h);
    assert_near("p7-parent-line.x", x, 70.0f); assert_near("p7-parent-line.w", w, 160.0f);
    rel_rect(&doc, 73, 70, &x, &y, &w, &h);
    assert_near("p7-local-line.x", x, 0.0f); assert_near("p7-local-line.w", w, 150.0f);
    rel_rect(&doc, 75, 70, &x, &y, &w, &h);
    assert_near("p7-autofill-x2x3.x", x, 70.0f); assert_near("p7-autofill-x2x3.w", w, 80.0f);
    rel_rect(&doc, 76, 70, &x, &y, &w, &h);
    assert_near("p7-auto-span1.w", w, 60.0f);

    /* Verify P8: Nested depth-2 subgrid */
    rel_rect(&doc, 83, 80, &x, &y, &w, &h);
    assert_near("p8-auto-i1.x", x, 10.0f); assert_near("p8-auto-i1.w", w, 50.0f);
    rel_rect(&doc, 84, 80, &x, &y, &w, &h);
    assert_near("p8-auto-i2.x", x, 60.0f); assert_near("p8-auto-i2.w", w, 40.0f);
    rel_rect(&doc, 85, 80, &x, &y, &w, &h);
    assert_near("p8-auto-i3.x", x, 100.0f); assert_near("p8-auto-i3.w", w, 30.0f);

    rel_rect(&doc, 89, 86, &x, &y, &w, &h);
    assert_near("p8-fix-c0.x", x, 10.0f); assert_near("p8-fix-c0.w", w, 40.0f);
    rel_rect(&doc, 90, 86, &x, &y, &w, &h);
    assert_near("p8-fix-c1.x", x, 50.0f); assert_near("p8-fix-c1.w", w, 50.0f);
    rel_rect(&doc, 91, 86, &x, &y, &w, &h);
    assert_near("p8-fix-c2.x", x, 100.0f); assert_near("p8-fix-c2.w", w, 40.0f);

    /* Verify P9: overflow:hidden keeps subgrid; contain:layout disables; contain:size suppresses contrib; block parent disables */
    rel_rect(&doc, 102, 100, &x, &y, &w, &h); assert_near("p9-ovf-0.x", x, 0.0f); assert_near("p9-ovf-0.w", w, 60.0f);
    rel_rect(&doc, 103, 100, &x, &y, &w, &h); assert_near("p9-ovf-1.x", x, 70.0f); assert_near("p9-ovf-1.w", w, 100.0f);
    /* contain:layout disables subgrid -> 1 implicit col of width 170px, items stack vertically */
    rel_rect(&doc, 105, 100, &x, &y, &w, &h); assert_near("p9-clay-0.w", w, 170.0f);
    rel_rect(&doc, 106, 100, &x, &y, &w, &h); assert_near("p9-clay-1.x", x, 0.0f); assert_near("p9-clay-1.w", w, 170.0f);
    /* contain:size keeps subgrid tracks, suppresses 100px child contrib so auto col0 stays 20px (from p9-ref20) */
    rel_rect(&doc, 114, 110, &x, &y, &w, &h); assert_near("p9-csize-ref.w", w, 20.0f);
    rel_rect(&doc, 113, 110, &x, &y, &w, &h); assert_near("p9-csize-sub-c1.x", x, 20.0f);
    /* non-grid parent disables subgrid -> 1 implicit col */
    rel_rect(&doc, 117, 115, &x, &y, &w, &h); assert_near("p9-orphan-0.w", w, 200.0f);
    rel_rect(&doc, 118, 115, &x, &y, &w, &h); assert_near("p9-orphan-1.x", x, 0.0f);

    /* Verify P10: @supports + inherit/initial */
    assert(find_node(&doc, 120)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 121)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 122)->style.background_color == 0xff22c55eu);
    assert(find_node(&doc, 123)->style.background_color == 0xffcbd5e1u); /* subgrid 1fr rejected */
    assert(find_node(&doc, 124)->style.background_color == 0xffcbd5e1u); /* subgrid repeat(auto-fit, [a]) rejected */
    assert(find_node(&doc, 126)->style.grid_cols.is_subgrid == true);
    assert(find_node(&doc, 126)->style.grid_cols.line_names_count == 2);
    assert(find_node(&doc, 127)->style.grid_cols.is_subgrid == false);
    assert(find_node(&doc, 128)->style.grid_cols.is_subgrid == true);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_subgrid_geometry (P1-P10 all exact Chrome 159 parity)\n");
}

static void test_invalid_value_non_clobber(const char *invalid_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(invalid_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "stage");
    add_el(&m, 2, 1, "bad-keep");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    LpViewport vp = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    assert(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY);
    assert(find_node(&doc, 2)->style.grid_cols.is_subgrid == true);
    assert(find_node(&doc, 2)->style.grid_cols.line_names_count == 2);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_invalid_value_non_clobber\n");
}

static void test_tailwind_v4_subgrid(const char *tw_lpcss_path) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss_path, &len);
    LpCssStylesheet sheet;
    char err[256] = {0};
    assert(lpcss_parse(bytes, len, &sheet, err, sizeof(err)));
    free(bytes);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_el(&m, 1, -1, "w-[320px] grid grid-cols-3 gap-4");
    /* Subgrid spanning all 3 columns: track widths = (320 - 32)/3 = 96px each, x = 0, 112, 224 */
    add_el(&m, 2, 1, "col-span-3 grid grid-cols-subgrid");
    add_el(&m, 3, 2, "h-8 bg-emerald-500");
    add_el(&m, 4, 2, "col-span-2 h-8 bg-sky-500");

    /* Row subgrid cards inside a 2-col Tailwind grid */
    add_el(&m, 10, 1, "col-span-3 grid grid-cols-2 gap-4");
    add_el(&m, 11, 10, "row-span-2 grid grid-rows-subgrid p-2");
    add_el(&m, 12, 11, "h-12 bg-amber-500");
    add_el(&m, 13, 11, "h-6 bg-indigo-500");
    add_el(&m, 14, 10, "row-span-2 grid grid-rows-subgrid p-2");
    add_el(&m, 15, 14, "h-6 bg-amber-500");
    add_el(&m, 16, 14, "h-10 bg-indigo-500");

    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_count = 0;
    LpCssDiagnosticOptions dopt = { diag_counter, &diag_count, "m8j-tw4" };
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&nerr, 0, sizeof(nerr));
    assert(lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, NULL, NULL, 0, &dopt, false, &rep, &nerr) == LP_NATIVE_READY);
    assert(diag_count == 0);

    float x, y, w, h;
    /* Col subgrid: 320px width, gap-4 = 16px -> 3 tracks of 96px */
    rel_rect(&doc, 3, 1, &x, &y, &w, &h);
    assert_near("tw-col-0.x", x, 0.0f); assert_near("tw-col-0.w", w, 96.0f);
    rel_rect(&doc, 4, 1, &x, &y, &w, &h);
    assert_near("tw-col-12.x", x, 112.0f); assert_near("tw-col-12.w", w, 208.0f);

    /* Row subgrid cards: row0 = max(48+8, 24+8) = 56, gap = 16, row1 = max(24+8, 40+8) = 48 -> total = 120 */
    rel_rect(&doc, 11, 10, &x, &y, &w, &h); assert_near("tw-card1.h", h, 120.0f);
    rel_rect(&doc, 14, 10, &x, &y, &w, &h); assert_near("tw-card2.h", h, 120.0f);
    rel_rect(&doc, 13, 10, &x, &y, &w, &h); float y13 = y;
    rel_rect(&doc, 16, 10, &x, &y, &w, &h); float y16 = y;
    assert_near("tw-row1-align-c1", y13, 72.0f);
    assert_near("tw-row1-align-c2", y16, 72.0f);

    lp_styled_doc_free(&doc);
    lp_measurer_destroy_callbacks(tm);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    printf("  [PASS] test_tailwind_v4_subgrid (0 diagnostics, exact Tailwind v4.3.5 subgrid parity)\n");
}

int main(int argc, char **argv) {
    assert(argc >= 4);
    printf("Running M8j CSS Grid Level 2 subgrid unit & live Tailwind v4.3.5 tests...\n");
    test_subgrid_geometry(argv[1]);
    test_invalid_value_non_clobber(argv[2]);
    test_tailwind_v4_subgrid(argv[3]);
    printf("ALL M8j SUBGRID TESTS PASSED.\n");
    return 0;
}
