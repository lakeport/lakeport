#define _POSIX_C_SOURCE 200809L
/*
 * Deterministic C regression suite for canonical shared-native input validation-error
 * layout, paint facts, scroll extents, and hit-testing (packages/lakeport-desktop/linux/layout_native.c).
 *
 * Uses a deterministic callback-backed LpTextMeasurer (fixed glyph advance, exact word
 * wrapping, exact line-height metrics) so assertions are platform-independent and require
 * no GTK/Pango/AppKit/UIKit runtime.
 */

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../layout_native.h"
#include "../lp2_wire_native.h"
#include "../lpcss_native.h"
#include "../../../lakeport-host/native/native_style_engine.h"
#include "../../../lakeport-host/native/native_text.h"
#include "layout_canonical_fixture.h"

/* ---- Minimal TAP harness --------------------------------------------------------------------- */
static int g_pass = 0, g_fail = 0;

#define CHECK(cond, name) do { \
    if (cond) { g_pass++; printf("ok %d - %s\n", g_pass + g_fail, name); } \
    else { g_fail++; printf("not ok %d - %s (%s:%d)\n", g_pass + g_fail, name, __FILE__, __LINE__); } \
} while (0)

#define CHECK_NEAR(a, b, eps, name) do { \
    double _a = (double)(a), _b = (double)(b); \
    if (fabs(_a - _b) <= (eps)) { g_pass++; printf("ok %d - %s\n", g_pass + g_fail, name); } \
    else { g_fail++; printf("not ok %d - %s got %.4f want %.4f (%s:%d)\n", g_pass + g_fail, name, _a, _b, __FILE__, __LINE__); } \
} while (0)

/* ---- Deterministic callback measurer --------------------------------------------------------- */
typedef struct {
    int ref_count;
} DetMeasurerCtx;

static bool det_retain(void *p) {
    DetMeasurerCtx *c = (DetMeasurerCtx *)p;
    if (!c) return false;
    c->ref_count++;
    return true;
}

static void det_release(void *p) {
    DetMeasurerCtx *c = (DetMeasurerCtx *)p;
    if (!c) return;
    c->ref_count--;
}

static LpNativeStatus det_font_metrics(void *p,
                                       const LpNativeFontRequest *req,
                                       LpNativeFontMetrics *out,
                                       LpNativeError *err) {
    (void)p; (void)err;
    if (!req || !out || !isfinite(req->font_css_px) || req->font_css_px <= 0.0f) {
        return LP_NATIVE_INVALID_INPUT;
    }
    out->ascent_css_px = req->font_css_px * 0.8f;
    out->descent_css_px = req->font_css_px * 0.2f;
    out->normal_line_height_css_px = req->font_css_px * 1.25f;
    return LP_NATIVE_READY;
}

/* Deterministic monospace-word-wrap measurer:
 * - each byte advances by 0.5 * font_css_px
 * - explicit '\n' breaks lines
 * - spaces allow word wrapping when max_width_css_px is finite */
static LpNativeStatus det_measure_text(void *p,
                                       const LpNativeTextRequest *req,
                                       LpNativeShapedText *out,
                                       LpNativeError *err) {
    (void)p; (void)err;
    if (!req || !out) return LP_NATIVE_INVALID_INPUT;
    float adv = req->font_css_px * 0.5f;
    float lh = (isfinite(req->line_height_css_px) && req->line_height_css_px > 0.0f)
        ? req->line_height_css_px
        : (req->font_css_px * 1.25f);
    const unsigned char *s = req->text.data;
    size_t len = req->text.length;
    if (!s || len == 0) {
        out->logical_width_css_px = 0.0f;
        out->logical_height_css_px = req->font_css_px;
        out->last_line_width_css_px = 0.0f;
        out->lines = 1;
        return LP_NATIVE_READY;
    }

    bool bounded = isfinite(req->max_width_css_px) && req->max_width_css_px > 0.0f;
    float max_w = bounded ? req->max_width_css_px : INFINITY;
    int32_t lines = 1;
    float cur_w = 0.0f;
    float widest = 0.0f;

    size_t i = 0;
    while (i < len) {
        if (s[i] == '\n') {
            if (cur_w > widest) widest = cur_w;
            cur_w = 0.0f;
            lines++;
            i++;
            continue;
        }
        /* Measure next word (non-space/newline run) or single space. */
        if (s[i] == ' ') {
            if (bounded && cur_w > 0.0f && cur_w + adv > max_w + 1e-4f) {
                if (cur_w > widest) widest = cur_w;
                cur_w = 0.0f;
                lines++;
            } else {
                cur_w += adv;
            }
            i++;
            continue;
        }
        size_t j = i;
        while (j < len && s[j] != ' ' && s[j] != '\n') j++;
        float word_w = (float)(j - i) * adv;
        if (bounded && cur_w > 0.0f && cur_w + word_w > max_w + 1e-4f) {
            if (cur_w > widest) widest = cur_w;
            cur_w = 0.0f;
            lines++;
        }
        if (bounded && word_w > max_w + 1e-4f) {
            /* Break oversized word across lines deterministically. */
            for (size_t k = i; k < j; k++) {
                if (cur_w > 0.0f && cur_w + adv > max_w + 1e-4f) {
                    if (cur_w > widest) widest = cur_w;
                    cur_w = 0.0f;
                    lines++;
                }
                cur_w += adv;
            }
        } else {
            cur_w += word_w;
        }
        i = j;
    }
    if (cur_w > widest) widest = cur_w;
    if (req->max_lines > 0 && lines > req->max_lines) {
        lines = req->max_lines;
    }
    out->logical_width_css_px = widest;
    /* Return glyph em-box height without CSS line-height leading, matching Pango/CoreText:
     * native_text.c computes pango_h = logical_height + 2*half_leading and max(lines*target_lh, ceil(pango_h - 0.05)). */
    (void)lh;
    out->logical_height_css_px = (float)lines * req->font_css_px;
    out->last_line_width_css_px = cur_w;
    out->lines = lines;
    return LP_NATIVE_READY;
}

static float expected_err_height(float input_font_px, int lines) {
    float fs = input_font_px * 0.8125f;
    float target_lh = fs * 1.3f;
    float half_lead = 0.5f * (target_lh - fs);
    float pango_h = (float)lines * fs + 2.0f * half_lead;
    float css_h = (float)lines * target_lh;
    float text_h = fmaxf(css_h, ceilf(pango_h - 0.05f));
    return text_h + 4.0f;
}

static LpNativeHostCallbacks make_det_callbacks(DetMeasurerCtx *ctx) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.context = ctx;
    cb.retain_context = det_retain;
    cb.release_context = det_release;
    cb.font_metrics = det_font_metrics;
    cb.measure_text = det_measure_text;
    cb.font_environment_id = 0x1A2B3C4Du;
    return cb;
}

/* ---- Minimal LPCS v1 binary stylesheet builder ----------------------------------------------- */
typedef struct {
    char     *strs[512];
    uint32_t  nstr;
    LpByteBuf rules;
    uint32_t  nrules;
} CssW;

static void cssw_init(CssW *w) {
    memset(w, 0, sizeof(*w));
    lp_buf_init(&w->rules);
}

static uint32_t cssw_str(CssW *w, const char *str) {
    for (uint32_t i = 0; i < w->nstr; i++) {
        if (strcmp(w->strs[i], str) == 0) return i;
    }
    assert(w->nstr < 512);
    w->strs[w->nstr] = strdup(str);
    assert(w->strs[w->nstr] != NULL);
    return w->nstr++;
}

static void cssw_f32(LpByteBuf *b, float f) {
    uint32_t u = 0;
    memcpy(&u, &f, 4);
    lp_buf_push_u32(b, u);
}

static void cssw_decls(CssW *w, LpByteBuf *b, const char *decls) {
    char *copy = strdup(decls);
    assert(copy != NULL);
    char *items[64];
    uint16_t n = 0;
    for (char *tok = strtok(copy, ";"); tok && n < 64; tok = strtok(NULL, ";")) {
        while (*tok == ' ' || *tok == '\t') tok++;
        if (*tok) items[n++] = tok;
    }
    lp_buf_push_u16(b, n);
    for (uint16_t i = 0; i < n; i++) {
        char *colon = strchr(items[i], ':');
        assert(colon != NULL);
        *colon = '\0';
        char *prop = items[i];
        char *val = colon + 1;
        while (*val == ' ' || *val == '\t') val++;
        size_t pl = strlen(prop);
        while (pl > 0 && (prop[pl - 1] == ' ' || prop[pl - 1] == '\t')) prop[--pl] = '\0';
        size_t vl = strlen(val);
        while (vl > 0 && (val[vl - 1] == ' ' || val[vl - 1] == '\t')) val[--vl] = '\0';
        lp_buf_push_u32(b, cssw_str(w, prop));
        lp_buf_push_u32(b, cssw_str(w, val));
        lp_buf_push_u8(b, 0);
    }
    free(copy);
}

static void cssw_rule(CssW *w, const char *cls, const char *decls) {
    LpByteBuf *b = &w->rules;
    lp_buf_push_u16(b, 0);
    lp_buf_push_u32(b, w->nrules);
    lp_buf_push_u32(b, 0x100u);
    lp_buf_push_u8(b, 0);
    cssw_f32(b, 0.0f);
    cssw_f32(b, 0.0f);
    lp_buf_push_u8(b, 1);
    lp_buf_push_u8(b, 0);
    lp_buf_push_u8(b, 0xFF);
    lp_buf_push_u8(b, 0);
    lp_buf_push_u8(b, cls ? 1 : 0);
    if (cls) lp_buf_push_u32(b, cssw_str(w, cls));
    lp_buf_push_u8(b, 0);
    cssw_decls(w, b, decls);
    w->nrules++;
}

static LpNativeStylesheet *cssw_compile_native(CssW *w) {
    LpByteBuf all;
    lp_buf_init(&all);
    lp_buf_push_u32(&all, LPCSS_MAGIC);
    lp_buf_push_u16(&all, 1);
    lp_buf_push_u16(&all, 0);
    lp_buf_push_u32(&all, w->nstr);
    lp_buf_push_u32(&all, w->nrules);
    lp_buf_push_u32(&all, 0);
    lp_buf_push_u32(&all, 0);
    for (uint32_t i = 0; i < w->nstr; i++) {
        size_t l = strlen(w->strs[i]);
        lp_buf_push_u16(&all, (uint16_t)l);
        lp_buf_push_bytes(&all, (const uint8_t *)w->strs[i], l);
    }
    lp_buf_push_bytes(&all, w->rules.data, w->rules.len);

    LpNativeStylesheet *sheet = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeStatus st = lp_native_stylesheet_parse(all.data, all.len, &sheet, &err);
    lp_buf_free(&all);
    if (st != LP_NATIVE_READY || !sheet) {
        fprintf(stderr, "lp_native_stylesheet_parse failed: %s\n", err.message);
        abort();
    }
    return sheet;
}

static void cssw_free(CssW *w) {
    for (uint32_t i = 0; i < w->nstr; i++) free(w->strs[i]);
    lp_buf_free(&w->rules);
}

/* ---- Canonical input & container mirror builders --------------------------------------------- */
static LpDataTerm *lc_input_term(const char *value, const char *err_text, const char *placeholder, bool multiline) {
    return ct(3, 2, R(
        s(value ? value : ""),
        unit(),
        (err_text && *err_text) ? some(s(err_text)) : none(),
        s(placeholder ? placeholder : ""),
        nat(multiline ? 1u : 0u)
    ));
}

static void add_box(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls) {
    lc_install(m, id, lc_content(LC_CONTAINER, ""), cls, "", NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true, .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static void add_input_ex(LpViewMirror *m, uint32_t id, int64_t parent,
                         const char *cls, const char *label,
                         const char *value, const char *err_text,
                         const char *placeholder, bool multiline,
                         const char *const *attrs, bool update) {
    lc_install(m, id, lc_input_term(value, err_text, placeholder, multiline),
               cls, label, attrs, 0, 0, 0, update);
    if (!update && parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = true, .parent = (uint32_t)parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static void set_root(LpViewMirror *m, uint32_t id) {
    LpReplyOp op = { .kind = LP_OP_PLACE, .id = id, .has_parent = false, .index = 0 };
    assert(lp_mirror_apply_op(m, &op, NULL, 0));
}

static LpNativeFrame *build_frame(LpNativeEngine *eng, LpViewMirror *m, LpNativeStylesheet *sheet,
                                  float vw, float vh, const LpScrollState *scrolls, size_t scroll_count) {
    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.host_epoch = (LpEpoch){ 1u, 1u, 0u };
    req.mirror = m;
    req.stylesheet = sheet;
    req.viewport = lp_viewport_make(vw, vh, 1.0f, 1.0f, false);
    req.scrolls = scrolls;
    req.scroll_count = scroll_count;
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.reject_unresolved_css = true;

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep;
    LpNativeError err;
    memset(&rep, 0, sizeof(rep));
    memset(&err, 0, sizeof(err));
    LpNativeStatus st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    if (st != LP_NATIVE_READY || !frame) {
        fprintf(stderr, "lp_native_frame_build failed (status=%d node=%lld): %s\n",
                (int)st, (long long)err.node_id, err.message);
        abort();
    }
    return frame;
}

/* ==============================================================================================
 * Test 1: Styled flex-column explicit-height input (reproduces AppleHybridConformanceApp)
 *         + hit-test pass-through over error band + clear/snap-back + border-radius clamping
 * ============================================================================================== */
static void test_styled_flex_column_explicit_height_and_clear(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "card", "display: flex; flex-direction: column; gap: 10px; width: 320px; padding: 12px; box-sizing: border-box");
    cssw_rule(&cw, "field", "height: 36px; width: 100%; padding: 6px 10px; border: 1px solid #cbd5e1; border-radius: 30px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "next", "height: 36px; width: 100%; box-sizing: border-box");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "card");
    add_input_ex(&m, 2, 1, "field", "Display name", "Alice", NULL, "Enter name", false, NULL, false);
    add_input_ex(&m, 3, 1, "next", "Passcode", "", NULL, "Secret", false, NULL, false);
    set_root(&m, 1);

    /* Expected error height for 16px input font-size, single-line error */
    const float expected_err_h = expected_err_height(16.0f, 1);

    /* 1a. Baseline: no error */
    LpNativeFrame *f0 = build_frame(eng, &m, sheet, 400.0f, 800.0f, NULL, 0);
    const LpLayoutNode *n2_0 = lp_native_frame_find(f0, 2);
    const LpLayoutNode *n3_0 = lp_native_frame_find(f0, 3);
    assert(n2_0 && n3_0);
    CHECK(n2_0->record != NULL, "flex-col baseline: styled input has record != NULL");
    CHECK_NEAR(n2_0->error_height, 0.0f, 1e-3, "flex-col baseline: error_height == 0");
    CHECK_NEAR(n2_0->height, 36.0f, 1e-3, "flex-col baseline: height == 36");
    CHECK_NEAR(n2_0->paint_facts.box_height, 36.0f, 1e-3, "flex-col baseline: paint_facts.box_height == 36");
    float pass_y0 = n3_0->abs_y;
    CHECK_NEAR(pass_y0, n2_0->abs_y + 36.0f + 10.0f, 1e-3, "flex-col baseline: sibling placed at y + 36 + gap(10)");

    /* 1b. With error: "Name cannot be bad" */
    add_input_ex(&m, 2, 1, "field", "Display name", "bad", "Name cannot be bad", "Enter name", false, NULL, true);
    LpNativeFrame *f1 = build_frame(eng, &m, sheet, 400.0f, 800.0f, NULL, 0);
    const LpLayoutNode *n2_1 = lp_native_frame_find(f1, 2);
    const LpLayoutNode *n3_1 = lp_native_frame_find(f1, 3);
    assert(n2_1 && n3_1);
    CHECK(n2_1->record != NULL, "flex-col error: styled input still has record != NULL");
    CHECK_NEAR(n2_1->error_height, expected_err_h, 1e-3, "flex-col error: error_height matches deterministic metric (21.0px)");
    CHECK_NEAR(n2_1->paint_facts.box_height, 36.0f, 1e-3, "flex-col error: CSS height:36px box_height preserved (NOT shrunk)");
    CHECK_NEAR(n2_1->height, 36.0f + expected_err_h, 1e-3, "flex-col error: total height == 36 + error_height");
    CHECK_NEAR(n3_1->abs_y, pass_y0 + expected_err_h, 1e-3, "flex-col error: Passcode shifted down by exact error_height");
    CHECK(n2_1->abs_y + n2_1->height + 10.0f <= n3_1->abs_y + 1e-3f, "flex-col error: zero overlap with Passcode");
    /* Border-radius: 30px must clamp against box_height/2 (18px), NOT total_height/2 (28.5px) */
    CHECK_NEAR(n2_1->paint_facts.radii[0], 18.0f, 1e-3, "flex-col error: border-radius clamped to box_height/2 (18px)");

    /* Hit-test semantics: control box hits input; error row passes through; shifted sibling hits sibling */
    float mid_x = n2_1->abs_x + n2_1->width * 0.5f;
    const LpLayoutNode *hit_box_int = lp_native_frame_hit_test(f1, mid_x, n2_1->abs_y + 18.0f, true);
    const LpLayoutNode *hit_err_int = lp_native_frame_hit_test(f1, mid_x, n2_1->abs_y + 36.0f + 10.0f, true);
    const LpLayoutNode *hit_err_all = lp_native_frame_hit_test(f1, mid_x, n2_1->abs_y + 36.0f + 10.0f, false);
    const LpLayoutNode *hit_pass = lp_native_frame_hit_test(f1, mid_x, n3_1->abs_y + 18.0f, true);
    CHECK(hit_box_int && hit_box_int->id == 2, "hit-test inside [0, box_h] hits Display name input");
    CHECK(hit_err_int == NULL, "hit-test (interactive_only=true) over error row does NOT hit input");
    CHECK(hit_err_all && hit_err_all->id == 1, "hit-test (interactive_only=false) over error row falls through to parent card");
    CHECK(hit_pass && hit_pass->id == 3, "hit-test reaches shifted-down Passcode input");

    /* 1c. Error cleared -> exact snap-back */
    add_input_ex(&m, 2, 1, "field", "Display name", "Alice", NULL, "Enter name", false, NULL, true);
    LpNativeFrame *f2 = build_frame(eng, &m, sheet, 400.0f, 800.0f, NULL, 0);
    const LpLayoutNode *n2_2 = lp_native_frame_find(f2, 2);
    const LpLayoutNode *n3_2 = lp_native_frame_find(f2, 3);
    assert(n2_2 && n3_2);
    CHECK_NEAR(n2_2->error_height, 0.0f, 1e-3, "flex-col clear: error_height returns to 0");
    CHECK_NEAR(n2_2->height, 36.0f, 1e-3, "flex-col clear: height returns to 36");
    CHECK_NEAR(n3_2->abs_y, pass_y0, 1e-3, "flex-col clear: Passcode snaps back to exact baseline Y");

    lp_native_frame_release(f0);
    lp_native_frame_release(f1);
    lp_native_frame_release(f2);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

/* ==============================================================================================
 * Test 2: box-sizing: content-box, min-height, max-height, block flow
 * ============================================================================================== */
static void test_box_sizing_and_min_max_height(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "wrap", "display: block; width: 300px");
    cssw_rule(&cw, "cb", "display: block; box-sizing: content-box; height: 36px; padding: 4px 8px; border: 1px solid #000; font-size: 16px");
    cssw_rule(&cw, "minh", "display: block; box-sizing: border-box; min-height: 44px; padding: 4px; font-size: 16px");
    cssw_rule(&cw, "maxh", "display: block; box-sizing: border-box; height: 80px; max-height: 50px; font-size: 16px");
    cssw_rule(&cw, "after", "display: block; height: 20px");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "wrap");
    add_input_ex(&m, 2, 1, "cb", "ContentBox", "x", "Bad content-box", "", false, NULL, false);
    add_input_ex(&m, 3, 1, "minh", "MinHeight", "x", "Bad min-height", "", false, NULL, false);
    add_input_ex(&m, 4, 1, "maxh", "MaxHeight", "x", "Bad max-height", "", false, NULL, false);
    add_box(&m, 5, 1, "after");
    set_root(&m, 1);

    const float err_h = expected_err_height(16.0f, 1);
    LpNativeFrame *f = build_frame(eng, &m, sheet, 400.0f, 800.0f, NULL, 0);
    const LpLayoutNode *n2 = lp_native_frame_find(f, 2);
    const LpLayoutNode *n3 = lp_native_frame_find(f, 3);
    const LpLayoutNode *n4 = lp_native_frame_find(f, 4);
    const LpLayoutNode *n5 = lp_native_frame_find(f, 5);
    assert(n2 && n3 && n4 && n5);

    /* content-box: 36 + pad(4+4) + border(1+1) = 46px box_height */
    CHECK_NEAR(n2->paint_facts.box_height, 46.0f, 1e-3, "content-box: box_height == 46 (36+8+2)");
    CHECK_NEAR(n2->error_height, err_h, 1e-3, "content-box: error_height == 21.0");
    CHECK_NEAR(n2->height, 46.0f + err_h, 1e-3, "content-box: total height == 46 + error_height");
    CHECK_NEAR(n3->abs_y, n2->abs_y + 46.0f + err_h, 1e-3, "block flow: next sibling starts after content-box total height");

    /* min-height: 44px */
    CHECK_NEAR(n3->paint_facts.box_height, 44.0f, 1e-3, "min-height: box_height == 44");
    CHECK_NEAR(n3->height, 44.0f + err_h, 1e-3, "min-height: total height == 44 + error_height");

    /* max-height: 50px clamps explicit height: 80px */
    CHECK_NEAR(n4->paint_facts.box_height, 50.0f, 1e-3, "max-height: box_height clamped to 50");
    CHECK_NEAR(n4->height, 50.0f + err_h, 1e-3, "max-height: total height == 50 + error_height");
    CHECK_NEAR(n5->abs_y, n4->abs_y + 50.0f + err_h, 1e-3, "block flow: trailing sibling shifted past all 3 error rows");

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

/* ==============================================================================================
 * Test 3: Wrapped multi-line error text and font-size scaling
 * ============================================================================================== */
static void test_wrapped_error_and_font_metrics(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "col", "display: flex; flex-direction: column; gap: 6px; width: 120px");
    cssw_rule(&cw, "narrow", "height: 32px; width: 100px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "large", "height: 44px; width: 300px; box-sizing: border-box; font-size: 24px");
    cssw_rule(&cw, "sib", "height: 20px");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "col");
    /* At 16px font -> error font 13px -> char adv 6.5px.
     * In width 100px: "Must be at least twelve chars" wraps to 3 deterministic lines. */
    add_input_ex(&m, 2, 1, "narrow", "Narrow", "x", "Must be at least twelve chars", "", false, NULL, false);
    add_box(&m, 3, 1, "sib");
    add_input_ex(&m, 4, 1, "large", "Large", "x", "Too short", "", false, NULL, false);
    add_box(&m, 5, 1, "sib");
    set_root(&m, 1);

    LpNativeFrame *f = build_frame(eng, &m, sheet, 400.0f, 800.0f, NULL, 0);
    const LpLayoutNode *n2 = lp_native_frame_find(f, 2);
    const LpLayoutNode *n3 = lp_native_frame_find(f, 3);
    const LpLayoutNode *n4 = lp_native_frame_find(f, 4);
    const LpLayoutNode *n5 = lp_native_frame_find(f, 5);
    assert(n2 && n3 && n4 && n5);

    const float single_16 = expected_err_height(16.0f, 1);
    const float three_16 = expected_err_height(16.0f, 3);
    CHECK(n2->error_height > single_16 + 15.0f, "wrapped error: multi-line error_height exceeds single line");
    CHECK_NEAR(n2->error_height, three_16, 1e-3, "wrapped error: exact 3-line deterministic height (54.7px)");
    CHECK_NEAR(n2->paint_facts.box_height, 32.0f, 1e-3, "wrapped error: explicit 32px field box not shrunk");
    CHECK_NEAR(n3->abs_y, n2->abs_y + 32.0f + n2->error_height + 6.0f, 1e-3, "wrapped error: sibling clears full wrapped error height");

    const float expected_24 = expected_err_height(24.0f, 1);
    CHECK_NEAR(n4->error_height, expected_24, 1e-3, "font-size 24px: error_height scales by 0.8125x (30.0px)");
    CHECK_NEAR(n4->paint_facts.box_height, 44.0f, 1e-3, "font-size 24px: explicit 44px field box preserved");
    CHECK_NEAR(n5->abs_y, n4->abs_y + 44.0f + expected_24 + 6.0f, 1e-3, "font-size 24px: sibling clears scaled error row");

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

/* ==============================================================================================
 * Test 4: Unstyled input (n->record == NULL) via lp_styled_doc_build_and_layout directly
 * ============================================================================================== */
static void test_unstyled_input_record_null(void) {
    DetMeasurerCtx mctx = { 1 };
    LpNativeHostCallbacks cb = make_det_callbacks(&mctx);
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    assert(tm != NULL);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "");
    add_input_ex(&m, 2, 1, "", "Unstyled", "bad", "Unstyled error", "", false, NULL, false);
    add_box(&m, 3, 1, "");
    set_root(&m, 1);

    /* Temporarily detach style record on input 2 to exercise n->record == NULL path. */
    LpMirrorNode *mn2 = lp_mirror_get(&m, 2);
    assert(mn2 != NULL);
    LpNodeStyle *saved_style = mn2->style;
    mn2->style = NULL;

    LpCssStylesheet empty_ss;
    memset(&empty_ss, 0, sizeof(empty_ss));
    LpViewport vp = lp_viewport_make(360.0f, 640.0f, 1.0f, 1.0f, false);
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    lp_styled_doc_build_and_layout(&doc, &m, &empty_ss, tm, vp, NULL);

    const LpLayoutNode *n2 = lp_styled_doc_find_by_id(&doc, 2);
    const LpLayoutNode *n3 = lp_styled_doc_find_by_id(&doc, 3);
    assert(n2 && n3);
    CHECK(n2->record == NULL, "unstyled input: record == NULL");
    CHECK(n2->error_height > 15.0f, "unstyled input: error_height > 0");
    CHECK(n2->height > n2->error_height + 15.0f, "unstyled input: control box has positive height above error_height");
    CHECK_NEAR(n3->abs_y, n2->abs_y + n2->height, 1e-2, "unstyled input: sibling placed cleanly below total height");

    mn2->style = saved_style;
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lp_measurer_destroy_callbacks(tm);
}

/* ==============================================================================================
 * Test 5: Flex-column flex-basis/max-height, flex-row explicit+stretch, CSS Grid auto+stretch,
 *         and inline-block line-box expansion
 * ============================================================================================== */
static void test_flex_row_col_grid_and_inline_block(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "root", "display: block; width: 360px");
    /* 5a. Flex-column with flex-basis & max-height */
    cssw_rule(&cw, "fcol", "display: flex; flex-direction: column; gap: 8px; width: 300px");
    cssw_rule(&cw, "fcol_in", "flex-basis: 40px; max-height: 48px; box-sizing: border-box; font-size: 16px");
    /* 5b. Flex-row explicit height & stretch */
    cssw_rule(&cw, "frow", "display: flex; flex-direction: row; gap: 8px; width: 300px; align-items: flex-start");
    cssw_rule(&cw, "frow_in", "width: 140px; height: 36px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "frow_st", "display: flex; flex-direction: row; width: 300px; height: 80px; align-items: stretch");
    cssw_rule(&cw, "frow_auto", "width: 140px; box-sizing: border-box; font-size: 16px");
    /* 5c. CSS Grid auto rows + fixed stretch row */
    cssw_rule(&cw, "grid_auto", "display: grid; grid-template-columns: 200px; row-gap: 6px; width: 200px");
    cssw_rule(&cw, "grid_in", "height: 36px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "grid_fix", "display: grid; grid-template-columns: 200px; grid-template-rows: 80px; width: 200px");
    cssw_rule(&cw, "grid_auto_in", "box-sizing: border-box; font-size: 16px");
    /* 5d. Inline-block */
    cssw_rule(&cw, "ib_wrap", "display: block; width: 300px");
    cssw_rule(&cw, "ib_in", "display: inline-block; width: 150px; height: 36px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "marker", "display: block; height: 10px");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "root");
    /* 5a */
    add_box(&m, 10, 1, "fcol");
    add_input_ex(&m, 11, 10, "fcol_in", "FCol", "x", "Col err", "", false, NULL, false);
    add_box(&m, 12, 10, "marker");
    /* 5b explicit */
    add_box(&m, 20, 1, "frow");
    add_input_ex(&m, 21, 20, "frow_in", "FRow", "x", "Row err", "", false, NULL, false);
    add_box(&m, 22, 1, "marker");
    /* 5b stretch */
    add_box(&m, 25, 1, "frow_st");
    add_input_ex(&m, 26, 25, "frow_auto", "FRowSt", "x", "Stretch err", "", false, NULL, false);
    /* 5c grid auto */
    add_box(&m, 30, 1, "grid_auto");
    add_input_ex(&m, 31, 30, "grid_in", "GAuto", "x", "Grid err", "", false, NULL, false);
    add_box(&m, 32, 30, "marker");
    /* 5c grid fixed stretch */
    add_box(&m, 35, 1, "grid_fix");
    add_input_ex(&m, 36, 35, "grid_auto_in", "GFix", "x", "Grid stretch", "", false, NULL, false);
    /* 5d inline-block */
    add_box(&m, 40, 1, "ib_wrap");
    add_input_ex(&m, 41, 40, "ib_in", "IB", "x", "IB err", "", false, NULL, false);
    add_box(&m, 42, 40, "marker");
    set_root(&m, 1);

    const float err_h = expected_err_height(16.0f, 1);
    LpNativeFrame *f = build_frame(eng, &m, sheet, 400.0f, 1200.0f, NULL, 0);

    /* 5a */
    const LpLayoutNode *n11 = lp_native_frame_find(f, 11);
    const LpLayoutNode *n12 = lp_native_frame_find(f, 12);
    CHECK_NEAR(n11->paint_facts.box_height, 40.0f, 1e-3, "flex-col flex-basis:40px preserves box_height");
    CHECK_NEAR(n11->height, 40.0f + err_h, 1e-3, "flex-col flex-basis:40px adds error_height");
    CHECK_NEAR(n12->abs_y, n11->abs_y + 40.0f + err_h + 8.0f, 1e-3, "flex-col flex-basis sibling clears error row");

    /* 5b explicit */
    const LpLayoutNode *n20 = lp_native_frame_find(f, 20);
    const LpLayoutNode *n21 = lp_native_frame_find(f, 21);
    const LpLayoutNode *n22 = lp_native_frame_find(f, 22);
    CHECK_NEAR(n21->paint_facts.box_height, 36.0f, 1e-3, "flex-row explicit: box_height == 36");
    CHECK_NEAR(n20->height, 36.0f + err_h, 1e-3, "flex-row explicit: row container expands to 36 + error_height");
    CHECK_NEAR(n22->abs_y, n20->abs_y + 36.0f + err_h, 1e-3, "flex-row explicit: block after flex-row clears error row");

    /* 5b stretch */
    const LpLayoutNode *n26 = lp_native_frame_find(f, 26);
    CHECK_NEAR(n26->height, 80.0f, 1e-3, "flex-row stretch(80px): total slot height == 80");
    CHECK_NEAR(n26->error_height, err_h, 1e-3, "flex-row stretch(80px): error_height == 21.0");
    CHECK_NEAR(n26->paint_facts.box_height, 80.0f - err_h, 1e-3, "flex-row stretch(80px): box_height == 80 - error_height");

    /* 5c grid auto */
    const LpLayoutNode *n31 = lp_native_frame_find(f, 31);
    const LpLayoutNode *n32 = lp_native_frame_find(f, 32);
    CHECK_NEAR(n31->paint_facts.box_height, 36.0f, 1e-3, "grid auto row: box_height == 36");
    CHECK_NEAR(n31->height, 36.0f + err_h, 1e-3, "grid auto row: total height == 36 + error_height");
    CHECK_NEAR(n32->abs_y, n31->abs_y + 36.0f + err_h + 6.0f, 1e-3, "grid auto row: row 2 sibling clears row 1 error + gap");

    /* 5c grid fixed stretch */
    const LpLayoutNode *n36 = lp_native_frame_find(f, 36);
    CHECK_NEAR(n36->height, 80.0f, 1e-3, "grid fixed 80px stretch: total height == 80");
    CHECK_NEAR(n36->paint_facts.box_height, 80.0f - err_h, 1e-3, "grid fixed 80px stretch: box_height == 80 - error_height");

    /* 5d inline-block */
    const LpLayoutNode *n41 = lp_native_frame_find(f, 41);
    const LpLayoutNode *n42 = lp_native_frame_find(f, 42);
    CHECK_NEAR(n41->paint_facts.box_height, 36.0f, 1e-3, "inline-block: box_height == 36");
    CHECK_NEAR(n41->height, 36.0f + err_h, 1e-3, "inline-block: total height == 36 + error_height");
    CHECK(n42->abs_y >= n41->abs_y + 36.0f + err_h - 0.5f, "inline-block: following block clears line-box error height");

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

/* ==============================================================================================
 * Test 6: readonly, password, multiline textarea, and <input type="file">
 * ============================================================================================== */
static void test_input_variants(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "col", "display: flex; flex-direction: column; gap: 8px; width: 300px");
    cssw_rule(&cw, "in", "height: 36px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "ta", "height: 72px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "ta_auto", "box-sizing: border-box; padding: 6px; border: 1px solid #999; font-size: 16px");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    const char *ro_attrs[] = { "readonly", "", NULL };
    const char *pw_attrs[] = { "type", "password", NULL };
    const char *file_attrs[] = { "type", "file", NULL };

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 1, -1, "col");
    add_input_ex(&m, 2, 1, "in", "ReadOnly", "LOCKED", "Readonly err", "", false, ro_attrs, false);
    add_input_ex(&m, 3, 1, "in", "Password", "secret", "Weak password", "", false, pw_attrs, false);
    add_input_ex(&m, 4, 1, "ta", "Notes", "Line1\nLine2", "Notes required", "", true, NULL, false);
    add_input_ex(&m, 5, 1, "ta_auto", "AutoNotes", "One", "Auto notes err", "", true, NULL, false);
    add_input_ex(&m, 6, 1, "in", "File", "", "File error ignored", "", false, file_attrs, false);
    set_root(&m, 1);

    const float err_h = expected_err_height(16.0f, 1);
    LpNativeFrame *f = build_frame(eng, &m, sheet, 400.0f, 1000.0f, NULL, 0);
    const LpLayoutNode *n2 = lp_native_frame_find(f, 2);
    const LpLayoutNode *n3 = lp_native_frame_find(f, 3);
    const LpLayoutNode *n4 = lp_native_frame_find(f, 4);
    const LpLayoutNode *n5 = lp_native_frame_find(f, 5);
    const LpLayoutNode *n6 = lp_native_frame_find(f, 6);
    assert(n2 && n3 && n4 && n5 && n6);

    CHECK_NEAR(n2->error_height, err_h, 1e-3, "readonly input reserves error_height");
    CHECK_NEAR(n2->paint_facts.box_height, 36.0f, 1e-3, "readonly input preserves box_height");
    CHECK_NEAR(n3->error_height, err_h, 1e-3, "password input reserves error_height");
    CHECK_NEAR(n3->paint_facts.box_height, 36.0f, 1e-3, "password input preserves box_height");
    CHECK_NEAR(n4->error_height, err_h, 1e-3, "explicit-height multiline textarea reserves error_height");
    CHECK_NEAR(n4->paint_facts.box_height, 72.0f, 1e-3, "explicit-height multiline textarea preserves 72px box_height");
    CHECK_NEAR(n5->error_height, err_h, 1e-3, "auto-height multiline textarea reserves error_height");
    CHECK(n5->paint_facts.box_height >= 40.0f, "auto-height multiline textarea keeps >=2 lines + pad + border box_height");
    CHECK_NEAR(n6->error_height, 0.0f, 1e-3, "file input keeps error_height == 0");

    lp_native_frame_release(f);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

/* ==============================================================================================
 * Test 7: Scroll container scroll_height expansion, clipping, and hit-test clipping
 * ============================================================================================== */
static void test_scroll_extents_and_clipping(LpNativeEngine *eng) {
    CssW cw;
    cssw_init(&cw);
    cssw_rule(&cw, "host", "display: block; width: 300px; height: 300px");
    cssw_rule(&cw, "scroller", "display: flex; flex-direction: column; gap: 8px; width: 260px; height: 90px; overflow-y: auto; box-sizing: border-box");
    cssw_rule(&cw, "field", "height: 36px; box-sizing: border-box; font-size: 16px");
    cssw_rule(&cw, "tail", "height: 40px; box-sizing: border-box");
    LpNativeStylesheet *sheet = cssw_compile_native(&cw);
    cssw_free(&cw);

    LpViewMirror m;
    lp_mirror_init(&m);
    add_box(&m, 100, -1, "host");
    add_box(&m, 1, 100, "scroller");
    add_input_ex(&m, 2, 1, "field", "ScrolledInput", "ok", NULL, "", false, NULL, false);
    add_input_ex(&m, 3, 1, "tail", "TailInput", "", NULL, "", false, NULL, false);
    set_root(&m, 100);

    const float err_h = expected_err_height(16.0f, 1);
    LpNativeFrame *f0 = build_frame(eng, &m, sheet, 300.0f, 300.0f, NULL, 0);
    const LpLayoutNode *sc0 = lp_native_frame_find(f0, 1);
    assert(sc0);
    /* Baseline content = 36 + 8 + 40 = 84 <= 90px client height -> scroll_height == max(90, 84) == 90 */
    CHECK_NEAR(sc0->scroll_height, 90.0f, 1e-2, "scroll baseline: scroll_height == 90 (content 84px fits clientHeight)");

    add_input_ex(&m, 2, 1, "field", "ScrolledInput", "bad", "Scroll overflow error", "", false, NULL, true);
    LpNativeFrame *f1 = build_frame(eng, &m, sheet, 300.0f, 300.0f, NULL, 0);
    const LpLayoutNode *sc1 = lp_native_frame_find(f1, 1);
    const LpLayoutNode *tail1 = lp_native_frame_find(f1, 3);
    assert(sc1 && tail1);
    CHECK_NEAR(sc1->scroll_height, 84.0f + err_h, 1e-2, "scroll error: scroll_height expands to 84 + error_height (105 > 90)");
    /* Point below scroller clip bottom must NOT hit clipped tail input */
    const LpLayoutNode *clipped_hit = lp_native_frame_hit_test(f1, 50.0f, sc1->abs_y + sc1->height + 8.0f, true);
    CHECK(clipped_hit == NULL, "scroll clip: point below overflow-y:auto clip bottom does not hit tail input");

    /* Scrolling down by 20px brings tail input cleanly into clip viewport for hit-testing */
    LpScrollState ss = { .node_id = 1, .scroll_x = 0.0f, .scroll_y = 20.0f };
    LpNativeFrame *f2 = build_frame(eng, &m, sheet, 300.0f, 300.0f, &ss, 1);
    const LpLayoutNode *sc2 = lp_native_frame_find(f2, 1);
    assert(sc2);
    const LpLayoutNode *tail_hit = lp_native_frame_hit_test(f2, 50.0f, sc2->abs_y + 65.0f, true);
    CHECK(tail_hit && tail_hit->id == 3, "scroll offset: scrolled tail input is hit-testable inside clip rect");

    /* Clearing error shrinks scroll_height back to baseline (90px) */
    add_input_ex(&m, 2, 1, "field", "ScrolledInput", "ok", NULL, "", false, NULL, true);
    LpNativeFrame *f3 = build_frame(eng, &m, sheet, 300.0f, 300.0f, NULL, 0);
    const LpLayoutNode *sc3 = lp_native_frame_find(f3, 1);
    assert(sc3);
    CHECK_NEAR(sc3->scroll_height, 90.0f, 1e-2, "scroll clear: scroll_height snaps back to 90px baseline");

    lp_native_frame_release(f0);
    lp_native_frame_release(f1);
    lp_native_frame_release(f2);
    lp_native_frame_release(f3);
    lp_mirror_free(&m);
    lp_native_stylesheet_release(sheet);
}

int main(void) {
    DetMeasurerCtx mctx = { 1 };
    LpNativeHostCallbacks cb = make_det_callbacks(&mctx);
    LpNativeEngine *eng = NULL;
    LpNativeError err;
    memset(&err, 0, sizeof(err));
    LpNativeStatus st = lp_native_engine_create(&cb, &eng, &err);
    if (st != LP_NATIVE_READY || !eng) {
        fprintf(stderr, "lp_native_engine_create failed: %s\n", err.message);
        return 2;
    }

    test_styled_flex_column_explicit_height_and_clear(eng);
    test_box_sizing_and_min_max_height(eng);
    test_wrapped_error_and_font_metrics(eng);
    test_unstyled_input_record_null();
    test_flex_row_col_grid_and_inline_block(eng);
    test_input_variants(eng);
    test_scroll_extents_and_clipping(eng);

    lp_native_engine_release(eng);
    CHECK(mctx.ref_count == 1, "measurer callback context refcount balanced (zero leaks)");
    printf("1..%d\n# pass=%d fail=%d\n", g_pass + g_fail, g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
