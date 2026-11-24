/*
 * Lakeport Desktop (Linux C11) — Host-Only Secure Password Accessibility & Heading Ordinal Suite
 *
 * Includes the actual Linux GTK4 host (`../lakeport_linux_host.c`) without any Lean/SDK build.
 * Covers:
 *   1. Positive + negative canonical heading ordinals (`TextTag` 0..9, `ContainerTag` div/h1..h3/p/h4..h6,
 *      explicit `role="heading"`, strict integer vs fractional/garbage `aria-level` parsing and fallback).
 *   2. `LpPasswordSurface` in-process accessibility invariants (`!GTK_IS_EDITABLE`,
 *      `get_first_accessible_child == NULL`, `ROLE_TEXT_BOX` vs inner `GtkText` `ROLE_NONE`,
 *      bullet-only UTF-8 `GtkAccessibleText`, Unicode multi-byte secrets `"é秘密🔐!"`,
 *      caret/selection/granularity, non-NULL empty attribute strvs, `get_platform_state`).
 *   3. `readOnly` and `disabled` password programmatic GTK edit revert with zero capture dispatch,
 *      and numeric PIN password `VALUE_NOW` redaction (`min`/`max`).
 *   4. Runtime `ordinary <-> password` mode transitions verifying slot recreation, old widget disposal
 *      (via GObject weak pointer), focus/selection preservation, and clean clipping/unmount teardown.
 *   5. Interactive private-bus mode (`--interactive-bus`) driven by `probe_password_atspi.py` over
 *      isolated Xvfb + private D-Bus / AT-SPI2 for live `object:text-changed` event inspection and
 *      cached pre-transition object-path invalidation verification.
 */
#define _GNU_SOURCE
#define LAKEPORT_HOST_NO_MAIN 1

#include <assert.h>
#include <gtk/gtk.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "../lp2_wire_native.h"

struct HostApp;
static bool test_input_capture(struct HostApp *app, uint32_t id, const uint8_t *bytes, size_t len);
static bool test_element_capture(struct HostApp *app, uint32_t id, uint32_t gen,
                                 const LpElementEvent *ev, const uint8_t *bytes, size_t len);

#define LAKEPORT_TEST_INPUT_CAPTURE_HOOK test_input_capture
#define LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK test_element_capture
#include "../lakeport_linux_host.c"
#include "complete_element_fixture.h"

/* Stubs for LP2 runtime symbols referenced by unused session helpers in lakeport_linux_host.c */
uint32_t lp_open(void) { return 1; }
int32_t  lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t held) { (void)h; (void)i; (void)p; (void)held; return 0; }
int32_t  lp_release(uint32_t h) { (void)h; return 0; }
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t  lp_init(uint32_t h) { (void)h; return LP_OK; }
int32_t  lp_dispose(uint32_t h) { (void)h; return LP_OK; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; return LP_UNINIT; }
uint32_t lp_in_cap(uint32_t h) { (void)h; return 65536u; }
uint32_t lp_public_cap(uint32_t h) { (void)h; return 65536u; }
uint32_t lp_held_cap(uint32_t h) { (void)h; return 65536u; }
uintptr_t lp_in_buf(uint32_t h) { (void)h; return 0u; }
int32_t  lp_dispatch(uint32_t h, uint32_t a, uint32_t b, uint32_t c) { (void)h; (void)a; (void)b; (void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t h) { (void)h; return 0u; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
int32_t  lp_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

static unsigned g_input_captures = 0;
static uint32_t g_last_input_id = 0;
static char     g_last_input_val[512] = {0};

static bool test_input_capture(struct HostApp *app, uint32_t id, const uint8_t *bytes, size_t len) {
    (void)bytes;
    (void)len;
    g_input_captures++;
    g_last_input_id = id;
    const LpMirrorNode *n = lp_mirror_get(&app->mirror, id);
    snprintf(g_last_input_val, sizeof(g_last_input_val), "%s", (n && n->value) ? n->value : "");
    return true;
}

static bool test_element_capture(struct HostApp *app, uint32_t id, uint32_t gen,
                                 const LpElementEvent *ev, const uint8_t *bytes, size_t len) {
    (void)app; (void)id; (void)gen; (void)ev; (void)bytes; (void)len;
    return true;
}

/* ---- Deterministic Font/Text Measurer & Minimal LPCSS Builder -------------------------------- */

static LpNativeStatus det_font(void *ctx, const LpNativeFontRequest *req,
                               LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)req; (void)err;
    *out = (LpNativeFontMetrics){ 12.0f, 4.0f, 0.0f };
    return LP_NATIVE_READY;
}

static LpNativeStatus det_shape(void *ctx, const LpNativeTextRequest *req,
                                LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float w = fminf((float)req->text.length * 8.0f,
                    (isfinite(req->max_width_css_px) && req->max_width_css_px > 0.0f)
                        ? req->max_width_css_px : 10000.0f);
    *out = (LpNativeShapedText){ w, 18.0f, w, 1 };
    return LP_NATIVE_READY;
}

static LpNativeStylesheet *make_empty_stylesheet(void) {
    LpByteBuf all;
    lp_buf_init(&all);
    lp_buf_push_u32(&all, LPCSS_MAGIC);
    lp_buf_push_u16(&all, 1);
    lp_buf_push_u16(&all, 0);
    lp_buf_push_u32(&all, 0);
    lp_buf_push_u32(&all, 0);
    lp_buf_push_u32(&all, 0);
    lp_buf_push_u32(&all, 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err = {0};
    assert(lp_native_stylesheet_parse(all.data, all.len, &sheet, &err) == LP_NATIVE_READY);
    lp_buf_free(&all);
    assert(sheet != NULL);
    return sheet;
}

typedef struct {
    char     *strs[128];
    uint32_t  nstr;
    LpByteBuf rules;
    uint32_t  nrules;
} TestCssW;

static void test_cssw_init(TestCssW *w) {
    memset(w, 0, sizeof(*w));
    lp_buf_init(&w->rules);
}

static uint32_t test_cssw_str(TestCssW *w, const char *str) {
    for (uint32_t i = 0; i < w->nstr; i++) {
        if (strcmp(w->strs[i], str) == 0) return i;
    }
    assert(w->nstr < 128);
    w->strs[w->nstr] = strdup(str);
    assert(w->strs[w->nstr] != NULL);
    return w->nstr++;
}

static void test_cssw_f32(LpByteBuf *b, float f) {
    uint32_t u = 0;
    memcpy(&u, &f, 4);
    lp_buf_push_u32(b, u);
}

static void test_cssw_decls(TestCssW *w, LpByteBuf *b, const char *decls) {
    char *copy = strdup(decls);
    assert(copy != NULL);
    char *items[32];
    uint16_t n = 0;
    for (char *tok = strtok(copy, ";"); tok && n < 32; tok = strtok(NULL, ";")) {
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
        lp_buf_push_u32(b, test_cssw_str(w, prop));
        lp_buf_push_u32(b, test_cssw_str(w, val));
        lp_buf_push_u8(b, 0);
    }
    free(copy);
}

static void test_cssw_rule(TestCssW *w, const char *cls, const char *decls) {
    LpByteBuf *b = &w->rules;
    lp_buf_push_u16(b, 0);
    lp_buf_push_u32(b, w->nrules);
    lp_buf_push_u32(b, 0x100u);
    lp_buf_push_u8(b, 0);
    test_cssw_f32(b, 0.0f);
    test_cssw_f32(b, 0.0f);
    lp_buf_push_u8(b, 1);
    lp_buf_push_u8(b, 0);
    lp_buf_push_u8(b, 0xFF);
    lp_buf_push_u8(b, 0);
    lp_buf_push_u8(b, cls ? 1 : 0);
    if (cls) lp_buf_push_u32(b, test_cssw_str(w, cls));
    lp_buf_push_u8(b, 0);
    test_cssw_decls(w, b, decls);
    w->nrules++;
}

static LpNativeStylesheet *test_cssw_compile(TestCssW *w) {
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
    LpNativeError err = {0};
    assert(lp_native_stylesheet_parse(all.data, all.len, &sheet, &err) == LP_NATIVE_READY);
    lp_buf_free(&all);
    assert(sheet != NULL);
    return sheet;
}

static void test_cssw_free(TestCssW *w) {
    for (uint32_t i = 0; i < w->nstr; i++) free(w->strs[i]);
    lp_buf_free(&w->rules);
}

/* ---- Canonical ElementProps Builders --------------------------------------------------------- */

static LpDataTerm *bool_term(bool b) {
    return node(b ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE);
}

static LpDataTerm *make_props(LpDataTerm *content, const char *label, bool enabled,
                              LpDataTerm *style_pair, LpDataTerm *a11y_opt) {
    return ct(4, 0,
              R(content, s(label ? label : ""), bool_term(enabled),
                empty(), none(), none(),
                style_pair ? style_pair : R(s(""), empty(), empty()),
                none(), none(),
                a11y_opt ? a11y_opt : none()));
}

static LpDataTerm *make_style_with_class(const char *cls) {
    return R(s(cls ? cls : ""), empty(), empty());
}

static LpDataTerm *make_style_with_vars_and_attrs(const char *const *vk, const char *const *vv, size_t vn,
                                                  const char *const *ak, const char *const *av, size_t an) {
    LpDataTerm *vp[16];
    LpDataTerm *ap[16];
    assert(vn <= 16 && an <= 16);
    for (size_t i = 0; i < vn; i++) vp[i] = pair(s(vk[i]), s(vv[i]));
    for (size_t i = 0; i < an; i++) ap[i] = pair(s(ak[i]), s(av[i]));
    return R(s(""), vn ? seq(vp, vn) : empty(), an ? seq(ap, an) : empty());
}

static LpDataTerm *make_a11y_role_label(int role_tag, const char *aria_label, const char *aria_desc_id) {
    LpDataTerm *f[17];
    f[0] = none();
    f[1] = role_tag >= 0 ? some(nat((uint64_t)role_tag)) : none();
    f[2] = none();
    f[3] = aria_label ? some(s(aria_label)) : none();
    f[4] = none();
    f[5] = aria_desc_id ? some(s(aria_desc_id)) : none();
    for (int i = 6; i < 17; i++) f[i] = none();
    return some(r(f, 17));
}

static LpDataTerm *make_input_extras_full(uint32_t input_type, bool required, bool read_only,
                                          const char *min_s, const char *max_s) {
    if (input_type == 0u && !required && !read_only && !min_s && !max_s) return NULL;
    return some(R(nat(input_type), bool_term(false), bool_term(false),
                  min_s ? some(s(min_s)) : none(),
                  max_s ? some(s(max_s)) : none(),
                  none(),
                  bool_term(required), bool_term(read_only),
                  none(), none(), none()));
}

static LpDataTerm *make_input_content(const char *val, const char *placeholder,
                                      bool multiline, LpDataTerm *extras_opt) {
    if (extras_opt) {
        return ct(3, 2, R(s(val), unit(), none(), s(placeholder ? placeholder : ""),
                          nat(multiline ? 1u : 0u), extras_opt));
    }
    return ct(3, 2, R(s(val), unit(), none(), s(placeholder ? placeholder : ""),
                      nat(multiline ? 1u : 0u)));
}

static void apply_create(HostApp *app, uint32_t id, uint32_t parent_id, bool has_parent,
                         LpDataTerm *props_term, const char *val_policy_str) {
    LpElementDecodeContext ctx = {0};
    LpElementValue *ev = NULL, *pol = NULL;
    assert(lp_element_props_decode(&ctx, props_term, &ev));
    tf(props_term);
    if (val_policy_str) {
        LpDataTerm *pt = ct(5, 1, s(val_policy_str));
        assert(lp_element_policy_decode(&ctx, pt, &pol));
        tf(pt);
    }
    LpReplyOp op = {
        .kind = LP_OP_CREATE_ELEMENT,
        .id = id,
        .has_parent = has_parent,
        .parent = parent_id,
        .element = ev,
        .value_write = pol
    };
    char err[128] = {0};
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof(err)));
    lp_element_value_free(ev);
    lp_element_value_free(pol);
    if (has_parent) {
        const LpMirrorNode *p = lp_mirror_get(&app->mirror, parent_id);
        assert(p != NULL);
        LpReplyOp place = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = parent_id,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(&app->mirror, &place, err, sizeof(err)));
    }
}

static void apply_update(HostApp *app, uint32_t id, LpDataTerm *props_term, const char *val_policy_str) {
    LpElementDecodeContext ctx = {0};
    LpElementValue *ev = NULL, *pol = NULL;
    assert(lp_element_props_decode(&ctx, props_term, &ev));
    tf(props_term);
    LpDataTerm *pt = val_policy_str ? ct(5, 1, s(val_policy_str)) : ct(5, 0, unit());
    assert(lp_element_policy_decode(&ctx, pt, &pol));
    tf(pt);
    LpReplyOp op = {
        .kind = LP_OP_SET_ELEMENT,
        .id = id,
        .element = ev,
        .value_write = pol
    };
    char err[128] = {0};
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof(err)));
    lp_element_value_free(ev);
    lp_element_value_free(pol);
}

static void apply_remove(HostApp *app, uint32_t id) {
    LpReplyOp op = { .kind = LP_OP_REMOVE, .id = id };
    char err[128] = {0};
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof(err)));
}

static void pump_gtk(int iters) {
    GMainContext *ctx = g_main_context_default();
    for (int i = 0; i < iters; i++) {
        if (!g_main_context_iteration(ctx, FALSE)) break;
    }
}

static void init_test_app(HostApp *app, int w, int h) {
    memset(app, 0, sizeof(*app));
    app->inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_drag_reset(&app->drag);
    app->cfg.width = w;
    app->cfg.height = h;
    app->cfg.title = strdup("Lakeport Password Accessibility Test");
    app->cfg.headless = false;
    app->cfg.anim_time_ms = -1;
    app->epoch = (LpEpoch){ 1u, 1u, 1u };
    app->generation = 1u;
    lp_mirror_init(&app->mirror);
    app->mirror.generation = 1u;
    app->vp = lp_viewport_make((float)w, (float)h, 1.0f, 1.0f, false);
    LpNativeHostCallbacks cb = { .font_metrics = det_font, .measure_text = det_shape };
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &app->engine, &err) == LP_NATIVE_READY);
    app->styles = make_empty_stylesheet();
}

/* ---- Test 1: Canonical Heading Ordinals & Strict aria-level Parsing -------------------------- */

static void run_heading_ordinal_tests(void) {
    /* Direct helper matrix: TextTag 0..9 and ContainerTag 0..29 */
    const uint32_t want_text[10] = { 0u, 1u, 2u, 3u, 0u, 4u, 5u, 6u, 0u, 0u };
    for (uint32_t tag = 0; tag < 10; tag++) {
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, tag) == want_text[tag]);
    }
    assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 10u) == 0u);

    for (uint32_t tag = 0; tag < 30; tag++) {
        uint32_t want = 0u;
        if (tag >= 8u && tag <= 10u) want = tag - 7u;       /* h1..h3 */
        else if (tag >= 23u && tag <= 25u) want = tag - 19u; /* h4..h6 */
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, tag) == want);
    }

    /* Strict aria-level parsing */
    uint32_t parsed = 0u;
    const char *good_levels[] = { "1", "2", "3", "4", "5", "6", " 3 ", "+4", "\t6\n" };
    const uint32_t good_vals[] = { 1u, 2u, 3u, 4u, 5u, 6u, 3u, 4u, 6u };
    for (size_t i = 0; i < sizeof(good_vals) / sizeof(good_vals[0]); i++) {
        parsed = 0u;
        assert(host_a11y_parse_heading_level(good_levels[i], &parsed));
        assert(parsed == good_vals[i]);
    }
    const char *bad_levels[] = { "", " ", "0", "7", "-1", "+0", "2.0", "2.5", "2px", "12", "h1", "abc", NULL };
    for (size_t i = 0; i < sizeof(bad_levels) / sizeof(bad_levels[0]); i++) {
        assert(!host_a11y_parse_heading_level(bad_levels[i], &parsed));
    }

    /* Full decoded LpMirrorNode -> host_a11y_extract_info checks */
    HostApp app;
    init_test_app(&app, 400, 400);
    apply_create(&app, 1, 0, false,
                 make_props(ct(3, 0, nat(0)), "root", true, NULL, NULL), NULL);

    /* TextTag nodes (id 100..109) */
    for (uint32_t tag = 0; tag < 10; tag++) {
        uint32_t id = 100u + tag;
        apply_create(&app, id, 1, true,
                     make_props(ct(3, 6, pair(nat(tag), s("Heading Sample"))), "", true, NULL, NULL),
                     NULL);
    }
    /* ContainerTag nodes: div(0), h1(8), h2(9), h3(10), p(11), h4(23), h5(24), h6(25) */
    const uint32_t ctags[] = { 0u, 8u, 9u, 10u, 11u, 23u, 24u, 25u };
    const uint32_t cwant[] = { 0u, 1u, 2u, 3u, 0u, 4u, 5u, 6u };
    for (size_t i = 0; i < sizeof(ctags) / sizeof(ctags[0]); i++) {
        apply_create(&app, 200u + (uint32_t)i, 1, true,
                     make_props(ct(3, 0, nat(ctags[i])), "Container Heading", true, NULL, NULL),
                     NULL);
    }
    /* Explicit role="heading" (tag 51) on div: unset aria-level, valid "5", invalid "2.5" */
    apply_create(&app, 300, 1, true,
                 make_props(ct(3, 0, nat(0)), "Unleveled", true, NULL, make_a11y_role_label(51, "Unleveled", NULL)),
                 NULL);
    apply_create(&app, 301, 1, true,
                 make_props(ct(3, 0, nat(0)), "Explicit5", true,
                            make_style_with_vars_and_attrs(NULL, NULL, 0, (const char *[]){"aria-level"}, (const char *[]){"5"}, 1),
                            make_a11y_role_label(51, "Explicit5", NULL)),
                 NULL);
    apply_create(&app, 302, 1, true,
                 make_props(ct(3, 0, nat(0)), "BadFloat", true,
                            make_style_with_vars_and_attrs(NULL, NULL, 0, (const char *[]){"aria-level"}, (const char *[]){"2.5"}, 1),
                            make_a11y_role_label(51, "BadFloat", NULL)),
                 NULL);
    /* Canonical h2 (TextTag 2) with valid aria-level="5" overrides to 5; invalid "2.5" keeps canonical 2 */
    apply_create(&app, 303, 1, true,
                 make_props(ct(3, 6, pair(nat(2), s("Override5"))), "", true,
                            make_style_with_vars_and_attrs(NULL, NULL, 0, (const char *[]){"aria-level"}, (const char *[]){"5"}, 1),
                            NULL),
                 NULL);
    apply_create(&app, 304, 1, true,
                 make_props(ct(3, 6, pair(nat(2), s("KeepCanonical2"))), "", true,
                            make_style_with_vars_and_attrs(NULL, NULL, 0, (const char *[]){"aria-level"}, (const char *[]){"2.5"}, 1),
                            NULL),
                 NULL);

    host_layout(&app);
    const LpViewMirror *mir = host_mirror(&app);
    HostA11yInfo info;

    for (uint32_t tag = 0; tag < 10; tag++) {
        const LpMirrorNode *mn = lp_mirror_get(mir, 100u + tag);
        const LpLayoutNode *ln = lp_native_frame_find(app.frame, (int64_t)(100u + tag));
        assert(mn && ln);
        host_a11y_extract_info(mir, mn, ln, &info);
        if (want_text[tag] > 0u) {
            assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING);
            assert(info.heading_level == want_text[tag]);
        } else {
            assert(info.role == GTK_ACCESSIBLE_ROLE_LABEL);
            assert(info.heading_level == 0u);
        }
    }
    for (size_t i = 0; i < sizeof(ctags) / sizeof(ctags[0]); i++) {
        const LpMirrorNode *mn = lp_mirror_get(mir, 200u + (uint32_t)i);
        const LpLayoutNode *ln = lp_native_frame_find(app.frame, (int64_t)(200u + i));
        assert(mn && ln);
        host_a11y_extract_info(mir, mn, ln, &info);
        if (cwant[i] > 0u) {
            assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING);
            assert(info.heading_level == cwant[i]);
        } else {
            assert(info.role != GTK_ACCESSIBLE_ROLE_HEADING);
            assert(info.heading_level == 0u);
        }
    }

    host_a11y_extract_info(mir, lp_mirror_get(mir, 300), lp_native_frame_find(app.frame, 300), &info);
    assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING && info.heading_level == 0u);

    host_a11y_extract_info(mir, lp_mirror_get(mir, 301), lp_native_frame_find(app.frame, 301), &info);
    assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING && info.heading_level == 5u);

    host_a11y_extract_info(mir, lp_mirror_get(mir, 302), lp_native_frame_find(app.frame, 302), &info);
    assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING && info.heading_level == 0u);

    host_a11y_extract_info(mir, lp_mirror_get(mir, 303), lp_native_frame_find(app.frame, 303), &info);
    assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING && info.heading_level == 5u);

    host_a11y_extract_info(mir, lp_mirror_get(mir, 304), lp_native_frame_find(app.frame, 304), &info);
    assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING && info.heading_level == 2u);

    host_cleanup(&app);
    printf("PASS [1] canonical heading ordinals (TextTag 0..9, ContainerTag div/h1..h6/p) & strict aria-level parsing\n");
}

/* ---- Test 2: LpPasswordSurface In-Process, Transitions, Unicode, readOnly/disabled, Teardown - */

static void assert_bullets_bytes(GBytes *bytes, unsigned int expected_count, const char *forbidden_substr) {
    assert(bytes != NULL);
    gsize len = 0;
    const char *data = (const char *)g_bytes_get_data(bytes, &len);
    assert(data != NULL);
    assert(len == (gsize)expected_count * 3u + 1u);
    assert(data[(gsize)expected_count * 3u] == '\0');
    assert(g_utf8_validate(data, (gssize)((gsize)expected_count * 3u), NULL));
    for (unsigned int i = 0; i < expected_count; i++) {
        assert((unsigned char)data[(gsize)i * 3u + 0u] == 0xE2u);
        assert((unsigned char)data[(gsize)i * 3u + 1u] == 0x80u);
        assert((unsigned char)data[(gsize)i * 3u + 2u] == 0xA2u);
    }
    if (forbidden_substr && *forbidden_substr) {
        assert(strstr(data, forbidden_substr) == NULL);
    }
}

static void run_inproc_password_tests(void) {
    HostApp app;
    init_test_app(&app, 480, 480);

    const char *root_k[] = { "display", "flex-direction", "gap", "padding", "width", "height" };
    const char *root_v[] = { "flex", "column", "12px", "16px", "448px", "448px" };
    apply_create(&app, 1, 0, false,
                 make_props(ct(3, 0, nat(0)), "root", true,
                            make_style_with_vars_and_attrs(root_k, root_v, 6, NULL, NULL, 0), NULL),
                 NULL);

    const char *in_k[] = { "width", "height", "padding" };
    const char *in_v[] = { "320px", "36px", "6px" };

    /* id 10: starts ordinary ("Public123") -> will transition ordinary <-> password */
    apply_create(&app, 10, 1, true,
                 make_props(make_input_content("Public123", "Dynamic field", false, NULL),
                            "Dynamic field", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Dynamic field", NULL)),
                 "Public123");

    /* id 11: password input (including numeric min/max PIN test) */
    apply_create(&app, 11, 1, true,
                 make_props(make_input_content("1234", "PIN code", false,
                                               make_input_extras_full(1u, true, false, "0", "9999")),
                            "PIN code", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "PIN code", NULL)),
                 "1234");

    /* id 12: readOnly password input */
    apply_create(&app, 12, 1, true,
                 make_props(make_input_content("ImmutablePW", "Readonly pw", false,
                                               make_input_extras_full(1u, false, true, NULL, NULL)),
                            "Readonly pw", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Readonly pw", NULL)),
                 "ImmutablePW");

    /* id 13: disabled password input */
    apply_create(&app, 13, 1, true,
                 make_props(make_input_content("DisabledPW", "Disabled pw", false,
                                               make_input_extras_full(1u, false, false, NULL, NULL)),
                            "Disabled pw", false,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Disabled pw", NULL)),
                 "DisabledPW");

    GtkWidget *win = gtk_window_new();
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 480);
    host_setup_gtk_surface(&app, win);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(40);

    HostNativeInputInst *ni10 = host_native_input_find(&app, 10);
    HostNativeInputInst *ni11 = host_native_input_find(&app, 11);
    HostNativeInputInst *ni12 = host_native_input_find(&app, 12);
    HostNativeInputInst *ni13 = host_native_input_find(&app, 13);
    assert(ni10 && ni11 && ni12 && ni13);

    /* Ordinary input stays plain GtkText */
    assert(!ni10->is_password && !LP_IS_PASSWORD_SURFACE(ni10->container) && ni10->container == ni10->editor);
    assert(ni10->accessible == ni10->editor);
    assert(gtk_text_get_visibility(GTK_TEXT(ni10->editor)) == TRUE);

    /* Password inputs mount zero-GtkText LpPasswordSurface with zero child widgets */
    assert(ni11->is_password && LP_IS_PASSWORD_SURFACE(ni11->container));
    assert(ni11->editor == ni11->container);
    assert(ni11->accessible == ni11->container);
    assert(!GTK_IS_EDITABLE(ni11->container));
    assert(!GTK_IS_TEXT(ni11->container));
    assert(gtk_widget_get_first_child(ni11->container) == NULL);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(ni11->container)) == GTK_ACCESSIBLE_ROLE_TEXT_BOX);
    assert(gtk_accessible_get_first_accessible_child(GTK_ACCESSIBLE(ni11->container)) == NULL);

    /* Numeric PIN password with min/max must NOT expose plaintext in VALUE_NOW */
    {
        HostA11yInfo pin_info;
        host_a11y_extract_info(host_mirror(&app), lp_mirror_get(host_mirror(&app), 11),
                               lp_native_frame_find(app.frame, 11), &pin_info);
        assert(!pin_info.has_val_now);
        assert(strstr(pin_info.label, "1234") == NULL);
        assert(strstr(pin_info.description, "1234") == NULL);
    }

    /* Multi-byte Unicode secret ("é秘密🔐!" = 5 codepoints, 13 UTF-8 bytes) */
    const char *unicode_secret = "\xC3\xA9\xE7\xA7\x98\xE5\xAF\x86\xF0\x9F\x94\x90!";
    lp_password_surface_set_text_utf8(LP_PASSWORD_SURFACE(ni11->editor), unicode_secret);
    pump_gtk(20);
    assert(strcmp(g_last_input_val, unicode_secret) == 0);

#if GTK_CHECK_VERSION(4, 14, 0)
    {
        GtkAccessibleText *at = GTK_ACCESSIBLE_TEXT(ni11->container);
        GtkAccessibleTextInterface *iface = GTK_ACCESSIBLE_TEXT_GET_IFACE(at);
        assert(iface != NULL);

        GBytes *all = iface->get_contents(at, 0u, 100u);
        assert_bullets_bytes(all, 5u, unicode_secret);
        g_bytes_unref(all);

        GBytes *sub = iface->get_contents(at, 1u, 4u);
        assert_bullets_bytes(sub, 3u, unicode_secret);
        g_bytes_unref(sub);

        const GtkAccessibleTextGranularity grans[] = {
            GTK_ACCESSIBLE_TEXT_GRANULARITY_CHARACTER,
            GTK_ACCESSIBLE_TEXT_GRANULARITY_WORD,
            GTK_ACCESSIBLE_TEXT_GRANULARITY_SENTENCE,
            GTK_ACCESSIBLE_TEXT_GRANULARITY_LINE,
            GTK_ACCESSIBLE_TEXT_GRANULARITY_PARAGRAPH,
        };
        for (size_t i = 0; i < sizeof(grans) / sizeof(grans[0]); i++) {
            unsigned int gs = 99u, ge = 99u;
            GBytes *g = iface->get_contents_at(at, 1u, grans[i], &gs, &ge);
            if (grans[i] == GTK_ACCESSIBLE_TEXT_GRANULARITY_CHARACTER) {
                assert(gs == 1u && ge == 2u);
                assert_bullets_bytes(g, 1u, unicode_secret);
            } else {
                assert(gs == 0u && ge == 5u);
                assert_bullets_bytes(g, 5u, unicode_secret);
            }
            g_bytes_unref(g);
        }

        lp_password_surface_select_region(LP_PASSWORD_SURFACE(ni11->editor), 1, 4);
        gsize n_sel = 0;
        GtkAccessibleTextRange *sel = NULL;
        assert(iface->get_selection(at, &n_sel, &sel) == TRUE);
        assert(n_sel == 1u && sel && sel[0].start == 1u && sel[0].length == 3u);
        g_free(sel);

        gsize n_ar = 99u;
        GtkAccessibleTextRange *ar = NULL;
        char **an = NULL, **av = NULL;
        assert(iface->get_attributes(at, 0u, &n_ar, &ar, &an, &av) == TRUE);
        assert(n_ar == 0u && ar == NULL && an != NULL && an[0] == NULL && av != NULL && av[0] == NULL);
        g_strfreev(an);
        g_strfreev(av);

        an = NULL;
        av = NULL;
        iface->get_default_attributes(at, &an, &av);
        assert(an != NULL && an[0] == NULL && av != NULL && av[0] == NULL);
        g_strfreev(an);
        g_strfreev(av);
    }
#endif

    /* Focus platform state on LpPasswordSurface */
    assert(host_native_input_focus_node(&app, 11));
    pump_gtk(20);
    assert(gtk_accessible_get_platform_state(GTK_ACCESSIBLE(ni11->container),
                                             GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSABLE) == TRUE);
    assert(gtk_accessible_get_platform_state(GTK_ACCESSIBLE(ni11->container),
                                             GTK_ACCESSIBLE_PLATFORM_STATE_FOCUSED) == TRUE);

    /* readOnly and disabled programmatic mutations revert with ZERO dispatch */
    unsigned caps_before = g_input_captures;
    lp_password_surface_set_text_utf8(LP_PASSWORD_SURFACE(ni12->editor), "HACKED_RO");
    pump_gtk(15);
    assert(g_input_captures == caps_before);
    assert(strcmp(lp_password_surface_get_text_utf8(LP_PASSWORD_SURFACE(ni12->editor)), "ImmutablePW") == 0);

    assert(gtk_widget_get_sensitive(ni13->accessible) == FALSE);
    assert(gtk_widget_get_sensitive(ni13->editor) == FALSE);
    lp_password_surface_set_text_utf8(LP_PASSWORD_SURFACE(ni13->editor), "HACKED_DIS");
    pump_gtk(15);
    assert(g_input_captures == caps_before);
    assert(strcmp(lp_password_surface_get_text_utf8(LP_PASSWORD_SURFACE(ni13->editor)), "DisabledPW") == 0);

    printf("PASS [2] LpPasswordSurface zero-GtkText Unicode bullets, attributes, focus, PIN VALUE_NOW, readOnly/disabled revert\n");

    /* Runtime ordinary -> password -> ordinary -> password transition with weak-pointer disposal check */
    assert(host_native_input_focus_node(&app, 10));
    app.inter.focus_id = 10;
    gtk_editable_select_region(GTK_EDITABLE(ni10->editor), 2, 6);
    pump_gtk(20);
    assert(gtk_widget_has_focus(ni10->editor));

    gpointer weak_old_plain = ni10->container;
    g_object_add_weak_pointer(G_OBJECT(weak_old_plain), &weak_old_plain);

    /* Transition 10: ordinary -> password */
    apply_update(&app, 10,
                 make_props(make_input_content("Secr3t!X", "Dynamic field", false,
                                               make_input_extras_full(1u, false, false, NULL, NULL)),
                            "Dynamic field", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Dynamic field", NULL)),
                 "Secr3t!X");
    host_layout(&app);
    pump_gtk(30);

    assert(weak_old_plain == NULL); /* Old ordinary GtkText finalized & removed from AT-SPI2 */
    ni10 = host_native_input_find(&app, 10);
    assert(ni10 && ni10->is_password && LP_IS_PASSWORD_SURFACE(ni10->container));
    assert(gtk_widget_has_focus(ni10->editor));
    int sel_s = -1, sel_e = -1;
    assert(lp_password_surface_get_selection_bounds(LP_PASSWORD_SURFACE(ni10->editor), &sel_s, &sel_e));
    assert(sel_s == 2 && sel_e == 6);
#if GTK_CHECK_VERSION(4, 14, 0)
    {
        GBytes *b = GTK_ACCESSIBLE_TEXT_GET_IFACE(GTK_ACCESSIBLE_TEXT(ni10->container))
                        ->get_contents(GTK_ACCESSIBLE_TEXT(ni10->container), 0u, 100u);
        assert_bullets_bytes(b, 8u, "Secr3t!X");
        g_bytes_unref(b);
    }
#endif

    gpointer weak_old_pw = ni10->container;
    g_object_add_weak_pointer(G_OBJECT(weak_old_pw), &weak_old_pw);

    /* Transition 10: password -> ordinary */
    apply_update(&app, 10,
                 make_props(make_input_content("VisibleAgain", "Dynamic field", false, NULL),
                            "Dynamic field", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Dynamic field", NULL)),
                 "VisibleAgain");
    host_layout(&app);
    pump_gtk(30);
    assert(weak_old_pw == NULL); /* Old LpPasswordSurface cleanly disposed */
    ni10 = host_native_input_find(&app, 10);
    assert(ni10 && !ni10->is_password && !LP_IS_PASSWORD_SURFACE(ni10->container));
    assert(gtk_widget_has_focus(ni10->editor));

    /* Clean unmount of password input 11 (weak pointer must become NULL, zero UAF) */
    ni11 = host_native_input_find(&app, 11);
    assert(ni11 && LP_IS_PASSWORD_SURFACE(ni11->container));
    gpointer weak_pw11 = ni11->container;
    g_object_add_weak_pointer(G_OBJECT(weak_pw11), &weak_pw11);
    apply_remove(&app, 11);
    host_layout(&app);
    pump_gtk(20);
    assert(weak_pw11 == NULL);
    assert(host_native_input_find(&app, 11) == NULL);

    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(30);
    host_cleanup(&app);
    printf("PASS [3] ordinary <-> password remount disposal, focus/selection retention, and clean unmount teardown\n");
}

/* ---- Interactive Private-Bus Probe Mode (--interactive-bus) ---------------------------------- */

typedef struct {
    HostApp   *app;
    GtkWidget *win;
    GMainLoop *loop;
    guint      watch_id;
    guint      timer_id;
    bool       field10_password;
} ProbeCtx;

static void probe_set_field10(ProbeCtx *ctx, bool is_password, const char *value) {
    const char *in_k[] = { "width", "height", "padding" };
    const char *in_v[] = { "320px", "36px", "6px" };
    ctx->field10_password = is_password;
    apply_update(ctx->app, 10,
                 make_props(make_input_content(value, "Transition field", false,
                                               is_password ? make_input_extras_full(1u, false, false, NULL, NULL) : NULL),
                            "Transition Field", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Transition Field", NULL)),
                 value);
    host_layout(ctx->app);
}

static gboolean on_probe_stdin(GIOChannel *ch, GIOCondition cond, gpointer user_data) {
    ProbeCtx *ctx = (ProbeCtx *)user_data;
    if (cond & (G_IO_HUP | G_IO_ERR)) {
        ctx->watch_id = 0;
        g_main_loop_quit(ctx->loop);
        return G_SOURCE_REMOVE;
    }
    char *line = NULL;
    gsize len = 0;
    GError *err = NULL;
    GIOStatus st = g_io_channel_read_line(ch, &line, &len, NULL, &err);
    if (err) g_error_free(err);
    if (st != G_IO_STATUS_NORMAL || !line) {
        g_free(line);
        if (st == G_IO_STATUS_EOF) {
            ctx->watch_id = 0;
            g_main_loop_quit(ctx->loop);
            return G_SOURCE_REMOVE;
        }
        return G_SOURCE_CONTINUE;
    }
    while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = '\0';

    if (strcmp(line, "mode password") == 0) {
        const LpMirrorNode *mn = lp_mirror_get(&ctx->app->mirror, 10);
        const char *cur = (mn && mn->value) ? mn->value : "";
        char *copy = strdup(cur);
        probe_set_field10(ctx, true, copy ? copy : "");
        free(copy);
        printf("ACK mode password\n");
    } else if (strcmp(line, "mode ordinary") == 0) {
        const LpMirrorNode *mn = lp_mirror_get(&ctx->app->mirror, 10);
        const char *cur = (mn && mn->value) ? mn->value : "";
        char *copy = strdup(cur);
        probe_set_field10(ctx, false, copy ? copy : "");
        free(copy);
        printf("ACK mode ordinary\n");
    } else if (strcmp(line, "unicode") == 0) {
        const char *unicode_secret = "\xC3\xA9\xE7\xA7\x98\xE5\xAF\x86\xF0\x9F\x94\x90!";
        probe_set_field10(ctx, true, unicode_secret);
        printf("ACK unicode\n");
    } else if (strcmp(line, "clear10") == 0) {
        probe_set_field10(ctx, ctx->field10_password, "");
        printf("ACK clear10\n");
    } else if (strcmp(line, "quit") == 0) {
        printf("ACK quit\n");
        g_free(line);
        ctx->watch_id = 0;
        g_main_loop_quit(ctx->loop);
        return G_SOURCE_REMOVE;
    } else {
        printf("ERR unknown %s\n", line);
    }
    g_free(line);
    return G_SOURCE_CONTINUE;
}

static gboolean on_probe_timeout(gpointer user_data) {
    ProbeCtx *ctx = (ProbeCtx *)user_data;
    ctx->timer_id = 0;
    g_main_loop_quit(ctx->loop);
    return G_SOURCE_REMOVE;
}

static int run_interactive_bus_probe(void) {
    HostApp app;
    init_test_app(&app, 480, 400);
    const char *root_k[] = { "display", "flex-direction", "gap", "padding", "width", "height" };
    const char *root_v[] = { "flex", "column", "16px", "16px", "448px", "368px" };
    apply_create(&app, 1, 0, false,
                 make_props(ct(3, 0, nat(0)), "root", true,
                            make_style_with_vars_and_attrs(root_k, root_v, 6, NULL, NULL, 0), NULL),
                 NULL);

    const char *in_k[] = { "width", "height", "padding" };
    const char *in_v[] = { "320px", "36px", "6px" };
    apply_create(&app, 10, 1, true,
                 make_props(make_input_content("InitialPlain", "Transition field", false, NULL),
                            "Transition Field", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Transition Field", NULL)),
                 "InitialPlain");
    apply_create(&app, 11, 1, true,
                 make_props(make_input_content("", "Vault passcode", false,
                                               make_input_extras_full(1u, true, false, NULL, NULL)),
                            "Vault Passcode", true,
                            make_style_with_vars_and_attrs(in_k, in_v, 3, NULL, NULL, 0),
                            make_a11y_role_label(36, "Vault Passcode", NULL)),
                 "");

    GtkWidget *win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), "Lakeport Password Accessibility Probe");
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 400);
    host_setup_gtk_surface(&app, win);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(40);

    GMainLoop *loop = g_main_loop_new(NULL, FALSE);
    ProbeCtx ctx = { .app = &app, .win = win, .loop = loop, .watch_id = 0, .timer_id = 0, .field10_password = false };
    GIOChannel *stdin_ch = g_io_channel_unix_new(STDIN_FILENO);
    ctx.watch_id = g_io_add_watch(stdin_ch, (GIOCondition)(G_IO_IN | G_IO_HUP | G_IO_ERR),
                                  on_probe_stdin, &ctx);
    ctx.timer_id = g_timeout_add(45000u, on_probe_timeout, &ctx);

    printf("READY\n");
    g_main_loop_run(loop);

    if (ctx.timer_id) g_source_remove(ctx.timer_id);
    if (ctx.watch_id) g_source_remove(ctx.watch_id);
    g_io_channel_unref(stdin_ch);
    g_main_loop_unref(loop);
    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(30);
    host_cleanup(&app);
    return 0;
}

static void run_review_hardening_tests(void) {
    HostApp app;
    init_test_app(&app, 480, 420);

    TestCssW cw;
    test_cssw_init(&cw);
    test_cssw_rule(&cw, "pw-root",
                   "display: flex; flex-direction: column; gap: 12px; padding: 16px; width: 448px; height: 388px");
    test_cssw_rule(&cw, "pw-magenta",
                   "width: 320px; height: 36px; padding: 6px; caret-color: #ff00aa");
    test_cssw_rule(&cw, "pw-transparent",
                   "width: 320px; height: 36px; padding: 6px; caret-color: transparent");
    lp_native_stylesheet_release(app.styles);
    app.styles = test_cssw_compile(&cw);
    test_cssw_free(&cw);

    apply_create(&app, 1, 0, false,
                 make_props(ct(3, 0, nat(0)), "root", true,
                            make_style_with_class("pw-root"), NULL),
                 NULL);

    apply_create(&app, 20, 1, true,
                 make_props(make_input_content("alpha", "Hardened PW", false,
                                               make_input_extras_full(1u, false, false, NULL, NULL)),
                            "Hardened PW", true,
                            make_style_with_class("pw-magenta"),
                            make_a11y_role_label(36, "Hardened PW", NULL)),
                 "alpha");

    apply_create(&app, 21, 1, true,
                 make_props(make_input_content("beta", "Transparent Caret PW", false,
                                               make_input_extras_full(1u, false, false, NULL, NULL)),
                            "Transparent Caret PW", true,
                            make_style_with_class("pw-transparent"),
                            make_a11y_role_label(36, "Transparent Caret PW", NULL)),
                 "beta");

    GtkWidget *win = gtk_window_new();
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 420);
    host_setup_gtk_surface(&app, win);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(40);

    HostNativeInputInst *ni20 = host_native_input_find(&app, 20);
    HostNativeInputInst *ni21 = host_native_input_find(&app, 21);
    assert(ni20 && LP_IS_PASSWORD_SURFACE(ni20->editor));
    assert(ni21 && LP_IS_PASSWORD_SURFACE(ni21->editor));
    LpPasswordSurface *pw20 = LP_PASSWORD_SURFACE(ni20->editor);
    LpPasswordSurface *pw21 = LP_PASSWORD_SURFACE(ni21->editor);

    /* 1. Authored caret-color propagation through host_native_input_apply_css */
    assert(pw20->has_caret_color == TRUE);
    assert(pw20->caret_color_argb == 0xFFFF00AAu);
    assert(pw21->has_caret_color == TRUE);
    assert(((pw21->caret_color_argb >> 24) & 0xFFu) == 0u);

    /* Standalone rooted LpPasswordSurface for direct widget-level invariants (no mirror revert) */
    GtkWidget *unit_win = gtk_window_new();
    GtkWidget *unit_pw_w = lp_password_surface_new();
    LpPasswordSurface *unit_pw = LP_PASSWORD_SURFACE(unit_pw_w);
    gtk_window_set_child(GTK_WINDOW(unit_win), unit_pw_w);
    gtk_window_present(GTK_WINDOW(unit_win));
    pump_gtk(25);

    /* 2. Secret self-aliasing safety in set_text_utf8 and insert_at_internal */
    lp_password_surface_set_text_utf8(unit_pw, "alpha");
    lp_password_surface_set_text_utf8(unit_pw, lp_password_surface_get_text_utf8(unit_pw) + 2);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "pha") == 0);
    assert(lp_password_insert_at_internal(unit_pw, unit_pw->char_len,
                                          lp_password_surface_get_text_utf8(unit_pw),
                                          FALSE, FALSE) == TRUE);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "phapha") == 0);

    /* 3. drag_anchor clamped on text shrink & selection bounds stay within char_len */
    unit_pw->dragging = TRUE;
    unit_pw->drag_anchor = 6u;
    lp_password_surface_set_text_utf8(unit_pw, "ab");
    assert(unit_pw->drag_anchor <= unit_pw->char_len);
    int ss = -1, se = -1;
    (void)lp_password_surface_get_selection_bounds(unit_pw, &ss, &se);
    assert(ss >= 0 && se >= ss && (unsigned int)se <= unit_pw->char_len);

    /* 4. readOnly toggle clears active preedit_chars */
    unit_pw->preedit_chars = 3u;
    lp_password_surface_set_editable(unit_pw, FALSE);
    assert(unit_pw->preedit_chars == 0u);
    lp_password_surface_set_editable(unit_pw, TRUE);

    /* 5. Delayed async paste invalidation across set_text, readOnly/disabled toggles, caret move, overlapping pastes */
    GdkDisplay *dpy = gtk_widget_get_display(unit_pw_w);
    GdkClipboard *cb = dpy ? gdk_display_get_clipboard(dpy) : NULL;
    assert(cb != NULL);
    gdk_clipboard_set_text(cb, "STALE_CLIP");

    /* 5a. Cancelled by canonical set_text_utf8 before main-loop completion */
    lp_password_surface_set_text_utf8(unit_pw, "init");
    lp_password_trigger_paste(unit_pw);
    lp_password_surface_set_text_utf8(unit_pw, "canon");
    pump_gtk(30);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "canon") == 0);

    /* 5b. Cancelled by readOnly ON -> OFF toggle before completion */
    lp_password_trigger_paste(unit_pw);
    lp_password_surface_set_editable(unit_pw, FALSE);
    lp_password_surface_set_editable(unit_pw, TRUE);
    pump_gtk(30);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "canon") == 0);

    /* 5c. Cancelled by disabled (insensitive) ON -> OFF toggle before completion */
    lp_password_trigger_paste(unit_pw);
    gtk_widget_set_sensitive(unit_pw_w, FALSE);
    gtk_widget_set_sensitive(unit_pw_w, TRUE);
    pump_gtk(30);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "canon") == 0);

    /* 5d. Cancelled by caret/selection move before completion */
    lp_password_trigger_paste(unit_pw);
    lp_password_surface_set_position(unit_pw, 1);
    pump_gtk(30);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "canon") == 0);

    /* 5e. Overlapping double paste: only the second request applies once */
    lp_password_surface_set_text_utf8(unit_pw, "x");
    gdk_clipboard_set_text(cb, "FIRST");
    lp_password_trigger_paste(unit_pw);
    gdk_clipboard_set_text(cb, "SECOND");
    lp_password_trigger_paste(unit_pw);
    pump_gtk(30);
    assert(strcmp(lp_password_surface_get_text_utf8(unit_pw), "xSECOND") == 0);

    gtk_window_destroy(GTK_WINDOW(unit_win));
    pump_gtk(20);

    /* 5f. In-flight paste during HostApp password -> ordinary remount does not leak, capture, or block disposal */
    unsigned caps_before = g_input_captures;
    gpointer weak_pw20 = pw20;
    g_object_add_weak_pointer(G_OBJECT(weak_pw20), &weak_pw20);
    gdk_clipboard_set_text(cb, "POST_REMOUNT");
    lp_password_trigger_paste(pw20);
    apply_update(&app, 20,
                 make_props(make_input_content("plain", "Hardened PW", false, NULL),
                            "Hardened PW", true,
                            make_style_with_class("pw-magenta"),
                            make_a11y_role_label(36, "Hardened PW", NULL)),
                 "plain");
    host_layout(&app);
    pump_gtk(30);
    assert(weak_pw20 == NULL);
    assert(g_input_captures == caps_before);
    ni20 = host_native_input_find(&app, 20);
    assert(ni20 && !ni20->is_password && strcmp(gtk_editable_get_text(GTK_EDITABLE(ni20->editor)), "plain") == 0);

    /* 5g. In-flight paste across HostApp GtkWindow::destroy must cancel cleanly with zero UAF/capture */
    gpointer weak_pw21 = pw21;
    g_object_add_weak_pointer(G_OBJECT(weak_pw21), &weak_pw21);
    gdk_clipboard_set_text(cb, "POST_DESTROY");
    lp_password_trigger_paste(pw21);
    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(40);
    assert(weak_pw21 == NULL);
    assert(g_input_captures == caps_before);
    host_cleanup(&app);
    printf("PASS [4] Review hardening: caret-color, aliasing, drag_anchor clamp, readOnly preedit reset, epoch-gated async paste & destroy safety\n");
}

/* Synthetic signal/state coverage only; physical IME delivery is a separate gate. */
static void run_native_preedit_guard_tests(void) {
    GtkWidget *win = gtk_window_new();
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
    GtkWidget *text = gtk_text_new();
    GtkWidget *multiline = gtk_text_view_new();
    GtkWidget *password = lp_password_surface_new();
    GtkWidget *other = gtk_button_new_with_label("Other");
    gtk_box_append(GTK_BOX(box), text);
    gtk_box_append(GTK_BOX(box), multiline);
    gtk_box_append(GTK_BOX(box), password);
    gtk_box_append(GTK_BOX(box), other);
    gtk_window_set_child(GTK_WINDOW(win), box);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(30);

    HostNativeInputInst slots[3] = {{0}};
    slots[0].editor = text; slots[1].editor = multiline; slots[2].editor = password;
    HostApp app = {0}; app.native_inputs = slots; app.native_input_count = 3;
    assert(!host_native_input_ime_active(&app));
    assert(!host_native_input_ime_active(NULL));

    GtkWidget *ordinary[] = {text, multiline};
    for (size_t i = 0; i < 2; ++i) {
        assert(g_signal_lookup("preedit-changed", G_OBJECT_TYPE(ordinary[i])) != 0);
        host_native_input_attach_ime_signals(ordinary[i]);
        g_signal_emit_by_name(ordinary[i], "preedit-changed", "日本");
        /* Metadata retains only boolean 1, never a pointer to preedit text. */
        assert(g_object_get_data(G_OBJECT(ordinary[i]), "lp-native-ime-active") == GINT_TO_POINTER(1));
        assert(host_native_input_ime_active(&app));
        g_signal_emit_by_name(ordinary[i], "preedit-changed", "");
        assert(g_object_get_data(G_OBJECT(ordinary[i]), "lp-native-ime-active") == NULL);
        assert(!host_native_input_ime_active(&app));
    }

    /* Simultaneous multiple editors: clearing one must not drop guard while others compose. */
    g_signal_emit_by_name(text, "preedit-changed", "あ");
    g_signal_emit_by_name(multiline, "preedit-changed", "い");
    LP_PASSWORD_SURFACE(password)->preedit_chars = 2u;
    assert(host_native_input_ime_active(&app));
    g_signal_emit_by_name(text, "preedit-changed", "");
    assert(host_native_input_ime_active(&app));
    g_signal_emit_by_name(multiline, "preedit-changed", "");
    assert(host_native_input_ime_active(&app));
    slots[2].editor = NULL; /* Removed slot cannot hold deferral alive. */
    assert(!host_native_input_ime_active(&app));
    slots[2].editor = password;
    assert(host_native_input_ime_active(&app));
    LP_PASSWORD_SURFACE(password)->preedit_chars = 0u;
    assert(!host_native_input_ime_active(&app));

    /* Lifecycle clearing on readOnly, disabled, focus-out, and unmap. */
    g_signal_emit_by_name(text, "preedit-changed", "かな");
    assert(host_native_input_ime_active(&app));
    gtk_editable_set_editable(GTK_EDITABLE(text), FALSE);
    assert(!host_native_input_ime_active(&app));
    g_signal_emit_by_name(text, "preedit-changed", "かな"); /* ignored while readOnly */
    assert(!host_native_input_ime_active(&app));
    gtk_editable_set_editable(GTK_EDITABLE(text), TRUE);

    g_signal_emit_by_name(multiline, "preedit-changed", "漢字");
    assert(host_native_input_ime_active(&app));
    gtk_widget_set_sensitive(multiline, FALSE);
    assert(!host_native_input_ime_active(&app));
    gtk_widget_set_sensitive(multiline, TRUE);

    gtk_widget_grab_focus(text);
    pump_gtk(20);
    g_signal_emit_by_name(text, "preedit-changed", "確定前");
    assert(host_native_input_ime_active(&app));
    gtk_widget_grab_focus(other);
    pump_gtk(20);
    assert(!host_native_input_ime_active(&app));

    g_signal_emit_by_name(multiline, "preedit-changed", "非表示");
    assert(host_native_input_ime_active(&app));
    gtk_widget_set_visible(multiline, FALSE);
    pump_gtk(10);
    assert(!host_native_input_ime_active(&app));
    gtk_widget_set_visible(multiline, TRUE);

    LP_PASSWORD_SURFACE(password)->preedit_chars = 3u;
    assert(host_native_input_ime_active(&app));
    gtk_widget_set_sensitive(password, FALSE);
    assert(!host_native_input_ime_active(&app));
    gtk_widget_set_sensitive(password, TRUE);

    host_native_input_detach_ime_signals(text);
    host_native_input_detach_ime_signals(multiline);
    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(20);
    printf("PASS [0] Native preedit guard (synthetic signals only): bool-only metadata, simultaneous editors, readOnly/disabled/focus-out/unmap/removed-slot clearing\n");
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    assert(gtk_init_check());
    if (argc >= 2 && strcmp(argv[1], "--interactive-bus") == 0) {
        return run_interactive_bus_probe();
    }
    run_native_preedit_guard_tests();
    run_heading_ordinal_tests();
    run_inproc_password_tests();
    run_review_hardening_tests();
    printf("ALL HOST-ONLY PASSWORD ACCESSIBILITY & HEADING TESTS PASSED\n");
    return 0;
}
