#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../layout_native.h"
#include "../lp_mask_native.h"
#include "../lpcss_native.h"

static uint8_t *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return NULL; }
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
    long sz = ftell(f);
    if (sz < 0) { fclose(f); return NULL; }
    rewind(f);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static bool feq(double a, double b, double eps) {
    return fabs(a - b) <= eps;
}

typedef struct {
    int mask_diags;
    int total;
} DiagStats;

static void diag_cb(const LpCssDiagnostic *d, void *ud) {
    DiagStats *st = (DiagStats *)ud;
    if (!d || !st) return;
    st->total++;
    const char *p = d->property ? d->property : "";
    if (strstr(p, "mask")) {
        fprintf(stderr, "UNEXPECTED M4c diag: code=%d prop=%s val=%s\n",
                (int)d->code, p, d->value ? d->value : "");
        st->mask_diags++;
    }
}

typedef struct {
    LpStyleQueryNode qn;
    LpNodeStyle rec;
    char cls_buf[512];
    char *cls_ptrs[32];
} TestNode;

static void init_test_node(TestNode *tn, int tag_kind, const char *cls) {
    memset(tn, 0, sizeof(*tn));
    snprintf(tn->cls_buf, sizeof(tn->cls_buf), "%s", cls ? cls : "");
    tn->rec.class_name = tn->cls_buf;
    tn->rec.class_name_len = strlen(tn->cls_buf);
    char *p = tn->cls_buf;
    size_t nc = 0;
    while (*p && nc < 32) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        tn->cls_ptrs[nc++] = p;
        while (*p && *p != ' ' && *p != '\t') p++;
        if (*p) *p++ = '\0';
    }
    tn->rec.classes = nc ? tn->cls_ptrs : NULL;
    tn->rec.class_count = nc;
    tn->qn.tag_kind = tag_kind;
    tn->qn.record = &tn->rec;
}

static void compute_one(const LpCssStylesheet *sh, const char *cls,
                        LpComputedStyle *out, DiagStats *stats) {
    memset(out, 0, sizeof(*out));
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 2.0f, 1.0f, false);
    TestNode tn;
    init_test_node(&tn, LP_TAG_KIND_DIV, cls);
    LpCssDiagnosticOptions opts;
    memset(&opts, 0, sizeof(opts));
    if (stats) {
        memset(stats, 0, sizeof(*stats));
        opts.sink = diag_cb;
        opts.context = stats;
    }
    lpcss_cascade_compute_diagnostics(sh, &tn.qn, NULL, vp, out, stats ? &opts : NULL);
}

static void check_mask_pixel_engine(void) {
    /* 1. Luminance vs Alpha mode on premul RGBA buffer (Rec. 709 weights) */
    uint8_t px[4 * 4];
    for (int i = 0; i < 4; i++) {
        px[i * 4 + 0] = 255;
        px[i * 4 + 1] = 255;
        px[i * 4 + 2] = 255;
        px[i * 4 + 3] = 255;
    }
    /* External 4x1 mask: [Red(1,0,0,1), Green(0,1,0,1), Blue(0,0,1,1), White@50%(0.5,0.5,0.5,0.5)] */
    uint8_t msrc[4 * 4] = {
        255, 0, 0, 255,
        0, 255, 0, 255,
        0, 0, 255, 255,
        128, 128, 128, 128
    };
    LpMaskExternalImage ext;
    memset(&ext, 0, sizeof(ext));
    ext.layer_index = 0;
    ext.pixels = msrc;
    ext.width = 4;
    ext.height = 1;
    ext.stride = 16;
    ext.format = LP_FILTER_FMT_RGBA8_PREMUL;

    LpCssMask mask;
    memset(&mask, 0, sizeof(mask));
    mask.active = true;
    mask.image_count = 1;
    mask.images[0].kind = LP_MASK_IMG_URL;
    mask.images[0].url = strdup("test://rgb");
    mask.mode_count = 1;
    mask.modes[0] = LP_MASK_MODE_LUMINANCE;
    mask.size_count = 1;
    mask.sizes[0].kind = LP_MASK_SIZE_EXPLICIT;
    mask.sizes[0].width.px = 4.0f;
    mask.sizes[0].height.px = 1.0f;

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_w = 4.0;
    mm.box_h = 1.0;
    mm.scale = 1.0;

    uint8_t lum_px[16];
    memcpy(lum_px, px, sizeof(px));
    assert(lp_mask_apply_buffer(&mask, &mm, &ext, 1, lum_px, 4, 1, 16, LP_FILTER_FMT_RGBA8_PREMUL));
    assert(abs((int)lum_px[3] - 54) <= 1);
    assert(abs((int)lum_px[7] - 182) <= 1);
    assert(abs((int)lum_px[11] - 18) <= 1);
    assert(abs((int)lum_px[15] - 128) <= 1);

    /* Same mask in ALPHA mode: R/G/B all have alpha 255, 4th pixel has alpha 128 */
    mask.modes[0] = LP_MASK_MODE_ALPHA;
    uint8_t alp_px[16];
    memcpy(alp_px, px, sizeof(px));
    assert(lp_mask_apply_buffer(&mask, &mm, &ext, 1, alp_px, 4, 1, 16, LP_FILTER_FMT_RGBA8_PREMUL));
    assert(alp_px[3] == 255 && alp_px[7] == 255 && alp_px[11] == 255);
    assert(abs((int)alp_px[15] - 128) <= 1);
    lp_mask_free(&mask);

    /* 2. Composite operators: add, subtract, intersect, exclude */
    uint8_t layer_a[16] = { 0,0,0,255,  0,0,0,255,  0,0,0,0,    0,0,0,0 };   /* [1, 1, 0, 0] */
    uint8_t layer_b[16] = { 0,0,0,255,  0,0,0,0,    0,0,0,255,  0,0,0,0 };   /* [1, 0, 1, 0] */
    LpMaskExternalImage exts[2] = {
        { 0, layer_a, 4, 1, 16, LP_FILTER_FMT_RGBA8_PREMUL },
        { 1, layer_b, 4, 1, 16, LP_FILTER_FMT_RGBA8_PREMUL }
    };
    const LpMaskComposite ops[4] = {
        LP_MASK_COMP_ADD, LP_MASK_COMP_SUBTRACT, LP_MASK_COMP_INTERSECT, LP_MASK_COMP_EXCLUDE
    };
    const uint8_t expected[4][4] = {
        { 255, 255, 255, 0 },
        { 0,   255, 0,   0 },
        { 255, 0,   0,   0 },
        { 0,   255, 255, 0 }
    };
    for (int oi = 0; oi < 4; oi++) {
        LpCssMask cm;
        memset(&cm, 0, sizeof(cm));
        cm.active = true;
        cm.image_count = 2;
        cm.images[0].kind = LP_MASK_IMG_URL; cm.images[0].url = strdup("u://a");
        cm.images[1].kind = LP_MASK_IMG_URL; cm.images[1].url = strdup("u://b");
        cm.composite_count = 1;
        cm.composites[0] = ops[oi];
        cm.size_count = 1;
        cm.sizes[0].kind = LP_MASK_SIZE_EXPLICIT;
        cm.sizes[0].width.px = 4.0f;
        cm.sizes[0].height.px = 1.0f;

        uint8_t buf[16];
        memcpy(buf, px, sizeof(px));
        assert(lp_mask_apply_buffer(&cm, &mm, exts, 2, buf, 4, 1, 16, LP_FILTER_FMT_RGBA8_PREMUL));
        for (int k = 0; k < 4; k++) {
            assert(abs((int)buf[k * 4 + 3] - (int)expected[oi][k]) <= 1);
        }
        lp_mask_free(&cm);
    }

    /* 3. Clone & free deep copy safety */
    LpCssMask orig;
    memset(&orig, 0, sizeof(orig));
    orig.active = true;
    orig.image_count = 1;
    orig.images[0].kind = LP_MASK_IMG_URL;
    orig.images[0].url = strdup("https://example.com/mask.png");
    LpCssMask copy;
    assert(lp_mask_copy(&orig, &copy));
    assert(copy.active && copy.image_count == 1 && copy.images[0].url != orig.images[0].url);
    assert(strcmp(copy.images[0].url, "https://example.com/mask.png") == 0);
    lp_mask_free(&orig);
    lp_mask_free(&copy);
    puts("check_mask_pixel_engine OK");
}

static void check_spec_sheet(const char *path) {
    size_t len = 0;
    uint8_t *data = read_file(path, &len);
    assert(data && len > 0);
    LpCssStylesheet ss;
    memset(&ss, 0, sizeof(ss));
    char err[256] = {0};
    assert(lpcss_parse(data, len, &ss, err, sizeof(err)));
    free(data);

    DiagStats ds;

    /* 1. Multi-layer longhands */
    {
        LpComputedStyle st;
        compute_one(&ss, "m-multi", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        assert(st.mask.image_count == 3);
        assert(st.mask.images[0].kind == LP_MASK_IMG_GRADIENT && st.mask.images[0].gradient != NULL);
        assert(st.mask.images[1].kind == LP_MASK_IMG_GRADIENT && st.mask.images[1].gradient != NULL);
        assert(st.mask.images[2].kind == LP_MASK_IMG_GRADIENT && st.mask.images[2].gradient != NULL);
        assert(st.mask.mode_count == 2);
        assert(st.mask.modes[0] == LP_MASK_MODE_LUMINANCE);
        assert(st.mask.modes[1] == LP_MASK_MODE_ALPHA);
        assert(st.mask.repeat_count == 2);
        assert(st.mask.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT && st.mask.repeats[0].y == LP_MASK_REPEAT_NO_REPEAT);
        assert(st.mask.repeats[1].x == LP_MASK_REPEAT_SPACE && st.mask.repeats[1].y == LP_MASK_REPEAT_ROUND);
        assert(st.mask.position_count == 2);
        assert(st.mask.positions[0].from_right && feq(st.mask.positions[0].x.px, 10.0, 1e-3));
        assert(st.mask.positions[0].from_bottom && feq(st.mask.positions[0].y.px, 5.0, 1e-3));
        assert(feq(st.mask.positions[1].x.pct, 50.0, 1e-3) && feq(st.mask.positions[1].y.pct, 25.0, 1e-3));
        assert(st.mask.size_count == 2);
        assert(st.mask.sizes[0].kind == LP_MASK_SIZE_COVER);
        assert(st.mask.sizes[1].kind == LP_MASK_SIZE_EXPLICIT && feq(st.mask.sizes[1].width.px, 40.0, 1e-3) && st.mask.sizes[1].height.is_auto);
        assert(st.mask.origin_count == 2 && st.mask.origins[0] == LP_MASK_BOX_CONTENT && st.mask.origins[1] == LP_MASK_BOX_PADDING);
        assert(st.mask.clip_count == 2 && st.mask.clips[0] == LP_MASK_BOX_NO_CLIP && st.mask.clips[1] == LP_MASK_BOX_BORDER);
        assert(st.mask.composite_count == 2 && st.mask.composites[0] == LP_MASK_COMP_INTERSECT && st.mask.composites[1] == LP_MASK_COMP_SUBTRACT);
        lp_computed_style_free(&st);
    }

    /* 2. Shorthand multi-layer & single-box origin=clip rule */
    {
        LpComputedStyle st;
        compute_one(&ss, "m-short", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        assert(st.mask.image_count == 2);
        assert(st.mask.images[0].kind == LP_MASK_IMG_GRADIENT);
        assert(feq(st.mask.positions[0].x.pct, 50.0, 1e-3) && feq(st.mask.positions[0].y.pct, 50.0, 1e-3));
        assert(st.mask.sizes[0].kind == LP_MASK_SIZE_CONTAIN);
        assert(st.mask.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT && st.mask.repeats[0].y == LP_MASK_REPEAT_NO_REPEAT);
        assert(st.mask.origins[0] == LP_MASK_BOX_PADDING && st.mask.clips[0] == LP_MASK_BOX_PADDING);
        assert(st.mask.modes[0] == LP_MASK_MODE_LUMINANCE);
        assert(st.mask.composites[0] == LP_MASK_COMP_EXCLUDE);
        assert(st.mask.images[1].kind == LP_MASK_IMG_URL && strcmp(st.mask.images[1].url, "icon.svg") == 0);
        assert(st.mask.origins[1] == LP_MASK_BOX_CONTENT && st.mask.clips[1] == LP_MASK_BOX_NO_CLIP);
        lp_computed_style_free(&st);
    }

    /* 3. -webkit-mask-* aliases including source-over/source-in/source-out/xor and source-type */
    {
        LpComputedStyle st;
        compute_one(&ss, "m-webkit", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        assert(st.mask.image_count == 1 && st.mask.images[0].kind == LP_MASK_IMG_GRADIENT);
        assert(st.mask.composites[0] == LP_MASK_COMP_INTERSECT);
        assert(st.mask.modes[0] == LP_MASK_MODE_LUMINANCE);
        assert(st.mask.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT);
        assert(st.mask.sizes[0].kind == LP_MASK_SIZE_COVER);
        assert(st.mask.clips[0] == LP_MASK_BOX_CONTENT);
        assert(feq(st.mask.positions[0].x.pct, 25.0, 1e-3));
        assert(feq(st.mask.positions[0].y.pct, 75.0, 1e-3));
        lp_computed_style_free(&st);
    }

    /* 4. mask-image: none clears active */
    {
        LpComputedStyle st;
        compute_one(&ss, "m-none", &st, &ds);
        assert(!st.mask.active);
        lp_computed_style_free(&st);
    }

    /* 5. Conic + repeating gradient evaluation */
    {
        LpComputedStyle st;
        compute_one(&ss, "m-conic", &st, &ds);
        assert(st.mask.active && st.mask.image_count == 1 && st.mask.images[0].gradient != NULL);
        LpPreparedGradient *prep = NULL;
        assert(lp_gradient_prepare(st.mask.images[0].gradient, 100.0, 100.0, &prep) == LP_VALUE_OK && prep);
        double rgba[4] = {0};
        /* At (75, 50) -> right side -> 90deg -> red */
        assert(lp_gradient_eval_srgb(prep, 75.0, 50.0, rgba));
        assert(rgba[0] > 0.95 && rgba[2] < 0.05 && rgba[3] > 0.95);
        /* At (25, 50) -> left side -> 270deg -> blue */
        assert(lp_gradient_eval_srgb(prep, 25.0, 50.0, rgba));
        assert(rgba[2] > 0.95 && rgba[0] < 0.05 && rgba[3] > 0.95);
        lp_gradient_prepared_free(prep);
        lp_computed_style_free(&st);
    }

    /* 6. @supports queries (positive and negative) */
    {
        LpComputedStyle st;
        compute_one(&ss, "supports-probe", &st, &ds);
        assert(st.color == 0xFF008000u);
        assert(st.background_color == 0xFF0000FFu);
        assert(st.border_top_color == 0xFFFF00FFu);
        assert(st.border_right_color == 0xFF008080u);
        assert(st.border_bottom_color == 0xFF444444u);
        assert(st.border_left_color == 0xFF555555u);
        lp_computed_style_free(&st);
    }

    lpcss_stylesheet_free(&ss);
    puts("check_spec_sheet OK");
}

static void check_tailwind_v4(const char *path) {
    size_t len = 0;
    uint8_t *data = read_file(path, &len);
    assert(data && len > 0);
    LpCssStylesheet ss;
    memset(&ss, 0, sizeof(ss));
    char err[256] = {0};
    assert(lpcss_parse(data, len, &ss, err, sizeof(err)));
    free(data);

    DiagStats ds;

    /* Tailwind v4 composite edge fades: mask-b-from-50% mask-r-from-30% */
    {
        LpComputedStyle st;
        compute_one(&ss, "mask-b-from-50% mask-r-from-30%", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        assert(st.mask.image_count >= 2);
        assert(st.mask.composites[0] == LP_MASK_COMP_INTERSECT);
        lp_computed_style_free(&st);
    }
    /* Tailwind v4 radial & conic mask utilities */
    {
        LpComputedStyle st;
        compute_one(&ss, "mask-radial-from-50% mask-radial-to-80%", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        lp_computed_style_free(&st);
    }
    {
        LpComputedStyle st;
        compute_one(&ss, "mask-conic-from-50% mask-conic-to-80%", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        lp_computed_style_free(&st);
    }
    /* Tailwind v4 mask mode, composite, repeat, size, clip, origin */
    {
        LpComputedStyle st;
        compute_one(&ss, "mask-b-from-20% mask-luminance mask-subtract mask-no-repeat mask-cover mask-clip-padding mask-origin-content", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(st.mask.active);
        assert(st.mask.modes[0] == LP_MASK_MODE_LUMINANCE);
        assert(st.mask.composites[0] == LP_MASK_COMP_SUBTRACT);
        assert(st.mask.repeats[0].x == LP_MASK_REPEAT_NO_REPEAT);
        assert(st.mask.sizes[0].kind == LP_MASK_SIZE_COVER);
        assert(st.mask.clips[0] == LP_MASK_BOX_PADDING);
        assert(st.mask.origins[0] == LP_MASK_BOX_CONTENT);
        lp_computed_style_free(&st);
    }
    {
        LpComputedStyle st;
        compute_one(&ss, "mask-none", &st, &ds);
        assert(ds.mask_diags == 0);
        assert(!st.mask.active);
        lp_computed_style_free(&st);
    }

    lpcss_stylesheet_free(&ss);
    puts("check_tailwind_v4 OK");
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <m4c-spec.lpcss> [tw-m4c.lpcss]\n", argv[0]);
        return 2;
    }
    check_mask_pixel_engine();
    check_spec_sheet(argv[1]);
    if (argc >= 3 && argv[2][0]) {
        check_tailwind_v4(argv[2]);
    }
    puts("M4C_MASK_UNIT_TESTS_ALL_PASSED");
    return 0;
}
