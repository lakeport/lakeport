/*
 * Lakeport Desktop (Linux C11) — Live GTK4 Hybrid Native Controls, AT-SPI2 A11y Tree,
 * Tab Focus Traversal, Gesture Arena Grouping & Frame Pipeline Separation Test.
 *
 * Runs two modes:
 *   1. Interactive GTK4 mode (default, under xvfb-run): mounts real GtkOverlay + GtkFixed
 *      + GtkText (single-line, password, placeholder, readOnly, disabled, echo-suppression,
 *      user edit -> canonical capture, reuse across relayouts, clean unmount) +
 *      GtkScrolledWindow/GtkTextView (multiline) + real AT-SPI2 child accessible proxy widgets
 *      + Tab/Shift+Tab traversal + gtk_gesture_group verification + scroll-only & paint-only
 *      fast paths + canvas hit-testing pick check.
 *   2. Headless Cairo PNG mode (--headless-check <empty.lpcss>): verifies zero gtk_init() calls
 *      and full Cairo text rendering for LP_LN_INPUT without mounting native GTK widgets.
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

#include "../lp2_wire_native.h"

struct HostApp;
static bool test_input_capture(struct HostApp *, uint32_t, const uint8_t *, size_t);
static bool test_element_capture(struct HostApp *, uint32_t, uint32_t, const LpElementEvent *, const uint8_t *, size_t);

#define LAKEPORT_TEST_INPUT_CAPTURE_HOOK test_input_capture
#define LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK test_element_capture
#include "../lakeport_linux_host.c"
#include "complete_element_fixture.h"

/* Stubs for LP2 runtime symbols referenced by unused session helpers */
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

/* ---- Test capture telemetry ---------------------------------------------------------------- */

static unsigned g_input_captures = 0;
static uint32_t g_last_input_id = 0;
static char     g_last_input_val[512] = {0};

static unsigned g_event_captures = 0;
static unsigned g_focus_events = 0;
static unsigned g_blur_events = 0;
static unsigned g_click_events = 0;
static unsigned g_submit_events = 0;
static unsigned g_pointer_down_events = 0;
static uint64_t g_last_pointer_buttons = 0;
static unsigned g_pinch_events = 0;
static uint32_t g_last_click_id = 0;
static uint32_t g_last_focus_id = 0;
static uint32_t g_last_blur_id = 0;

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
    (void)app;
    (void)gen;
    (void)bytes;
    (void)len;
    g_event_captures++;
    if (ev->kind == LP_EVENT_FOCUS) {
        g_focus_events++;
        g_last_focus_id = id;
    } else if (ev->kind == LP_EVENT_BLUR) {
        g_blur_events++;
        g_last_blur_id = id;
    } else if (ev->kind == LP_EVENT_CLICK) {
        g_click_events++;
        g_last_click_id = id;
    } else if (ev->kind == LP_EVENT_SUBMIT) {
        g_submit_events++;
    } else if (ev->kind == LP_EVENT_POINTER_DOWN) {
        g_pointer_down_events++;
        g_last_pointer_buttons = ev->data.pointer.buttons;
    } else if (ev->kind == LP_EVENT_PINCH) {
        g_pinch_events++;
    }
    return true;
}

/* ---- Canonical ElementProps Builders ------------------------------------------------------- */

static LpDataTerm *bool_term(bool b) {
    return node(b ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE);
}

static LpDataTerm *int_nonneg(uint64_t n) {
    LpDataTerm *t = node(LP_TERM_INT_NONNEG);
    mag(n, &t->nat_le, &t->nat_len);
    return t;
}

/* Full 10-field ElementProps constructor (including optional A11yProps) */
static LpDataTerm *make_props(LpDataTerm *content, const char *label, bool enabled,
                              LpDataTerm *events_seq, LpDataTerm *style_pair,
                              LpDataTerm *a11y_opt) {
    return ct(4, 0,
              R(content, s(label ? label : ""), bool_term(enabled),
                events_seq ? events_seq : empty(),
                none(), none(),
                style_pair ? style_pair : R(s(""), empty(), empty()),
                none(), none(),
                a11y_opt ? a11y_opt : none()));
}

static LpDataTerm *make_events(const uint32_t *kinds, size_t count) {
    if (count == 0) return empty();
    LpDataTerm *items[16];
    assert(count <= 16);
    for (size_t i = 0; i < count; i++) items[i] = R(nat(kinds[i]), unit());
    return seq(items, count);
}

/* Build 17-field A11yProps record (`oYQoooOOZZOOUOoXF`) */
static LpDataTerm *make_a11y(int role_tag, int tab_index, const char *aria_label,
                             int checked_tri, int pressed_tri, bool disabled,
                             bool has_disabled, int live_mode, bool modal) {
    LpDataTerm *f[17];
    f[0] = none();                                                     /* id */
    f[1] = role_tag >= 0 ? some(nat((uint64_t)role_tag)) : none();     /* role */
    f[2] = tab_index >= 0 ? some(int_nonneg((uint64_t)tab_index)) : none(); /* tabIndex */
    f[3] = aria_label ? some(s(aria_label)) : none();                  /* ariaLabel */
    f[4] = none();                                                     /* ariaLabelledBy */
    f[5] = none();                                                     /* ariaDescribedBy */
    f[6] = none();                                                     /* ariaExpanded */
    f[7] = none();                                                     /* ariaSelected */
    f[8] = checked_tri >= 0 ? some(nat((uint64_t)checked_tri)) : none();   /* ariaChecked */
    f[9] = pressed_tri >= 0 ? some(nat((uint64_t)pressed_tri)) : none();   /* ariaPressed */
    f[10] = has_disabled ? some(bool_term(disabled)) : none();         /* ariaDisabled */
    f[11] = none();                                                    /* ariaHidden */
    f[12] = live_mode >= 0 ? some(nat((uint64_t)live_mode)) : none();  /* ariaLive */
    f[13] = modal ? some(bool_term(true)) : none();                    /* ariaModal */
    f[14] = none();                                                    /* ariaControls */
    f[15] = none();                                                    /* ariaCurrent */
    f[16] = none();                                                    /* focusCommand */
    return some(r(f, 17));
}

/* Build InputExtras (`qbbooobbooo`) */
static LpDataTerm *make_input_extras(uint32_t input_type, bool required, bool read_only) {
    return some(R(nat(input_type), bool_term(false), bool_term(false),
                  none(), none(), none(),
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

static LpDataTerm *make_inline_style(const char *const *k, const char *const *v, size_t n) {
    LpDataTerm *pairs[16];
    assert(n <= 16);
    for (size_t i = 0; i < n; i++) {
        pairs[i] = pair(s(k[i]), s(v[i]));
    }
    return R(s(""), seq(pairs, n), empty());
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
    if (val_policy_str) {
        LpDataTerm *pt = ct(5, 1, s(val_policy_str));
        assert(lp_element_policy_decode(&ctx, pt, &pol));
        tf(pt);
    }
    LpReplyOp op = {.kind = LP_OP_SET_ELEMENT, .id = id, .element = ev, .value_write = pol};
    char err[128] = {0};
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof(err)));
    lp_element_value_free(ev);
    lp_element_value_free(pol);
}

static void apply_remove(HostApp *app, uint32_t id) {
    LpReplyOp op = {.kind = LP_OP_REMOVE, .id = id};
    char err[128] = {0};
    assert(lp_mirror_apply_op(&app->mirror, &op, err, sizeof(err)));
}

static void pump_gtk_events(int iterations) {
    GMainContext *ctx = g_main_context_default();
    for (int i = 0; i < iterations; i++) {
        while (g_main_context_iteration(ctx, FALSE)) {}
    }
}

static void build_test_tree(HostApp *app) {
    /* Root scrollable container (id = 1): 800x600 viewport, overflow-y: scroll, tall children */
    const char *rk[] = {"display", "flex-direction", "width", "height", "overflow-y", "padding", "gap"};
    const char *rv[] = {"flex", "column", "800px", "600px", "scroll", "16px", "12px"};
    uint32_t root_ev[] = {LP_EVENT_POINTER_DOWN, LP_EVENT_POINTER_UP, LP_EVENT_PINCH, LP_EVENT_SCROLL};
    apply_create(app, 1, 0, false,
        make_props(ct(3, 0, nat(0)), "root", true, make_events(root_ev, 4),
                   make_inline_style(rk, rv, 7),
                   make_a11y(4 /* main */, -1, "Main Workspace", -1, -1, false, false, -1, false)),
        NULL);

    /* Heading (id = 2) */
    const char *hk[] = {"width", "height"};
    const char *hv[] = {"300px", "32px"};
    apply_create(app, 2, 1, true,
        make_props(ct(3, 6, pair(nat(0 /* H1 */), s("Lakeport Desktop"))), "Lakeport Desktop", true,
                   empty(), make_inline_style(hk, hv, 2),
                   make_a11y(51 /* heading */, -1, "Lakeport Desktop", -1, -1, false, false, -1, false)),
        NULL);

    /* Focusable button (id = 3) with ariaLabel + ariaPressed */
    const char *bk[] = {"width", "height"};
    const char *bv[] = {"180px", "36px"};
    uint32_t btn_ev[] = {LP_EVENT_CLICK, LP_EVENT_FOCUS, LP_EVENT_BLUR};
    apply_create(app, 3, 1, true,
        make_props(ct(3, 1, unit()), "Save Changes", true, make_events(btn_ev, 3),
                   make_inline_style(bk, bv, 2),
                   make_a11y(10 /* button */, 0, "Save Changes", -1, 1 /* pressed=true */, false, true, -1, false)),
        NULL);

    /* Single-line password input (id = 4): inputType=1 (password), required=true, placeholder */
    const char *ik[] = {"width", "height", "padding"};
    const char *iv[] = {"280px", "36px", "6px"};
    uint32_t inp_ev[] = {LP_EVENT_FOCUS, LP_EVENT_BLUR, LP_EVENT_SUBMIT};
    apply_create(app, 4, 1, true,
        make_props(make_input_content("secret", "Enter password", false, make_input_extras(1 /* password */, true, false)),
                   "Password", true, make_events(inp_ev, 3),
                   make_inline_style(ik, iv, 3),
                   make_a11y(36 /* textbox */, 0, "Password Field", -1, -1, false, false, -1, false)),
        "secret");

    /* Multiline textarea (id = 5) */
    const char *tk[] = {"width", "height", "padding"};
    const char *tv[] = {"320px", "90px", "8px"};
    apply_create(app, 5, 1, true,
        make_props(make_input_content("Line 1", "Notes...", true, NULL),
                   "Notes", true, make_events(inp_ev, 3),
                   make_inline_style(tk, tv, 3),
                   make_a11y(36 /* textbox */, 0, "Notes Area", -1, -1, false, false, -1, false)),
        "Line 1");

    /* Checkbox role element (id = 6) with ariaChecked = true */
    uint32_t cb_ev[] = {LP_EVENT_CLICK, LP_EVENT_FOCUS, LP_EVENT_BLUR};
    apply_create(app, 6, 1, true,
        make_props(ct(3, 1, unit()), "Enable Sync", true, make_events(cb_ev, 3),
                   make_inline_style(bk, bv, 2),
                   make_a11y(11 /* checkbox */, 0, "Enable Sync", 1 /* true */, -1, false, false, -1, false)),
        NULL);

    /* Dialog with ariaModal = true (id = 7) + tall spacer (id = 8) to enable scrolling */
    apply_create(app, 7, 1, true,
        make_props(ct(3, 0, nat(0)), "Confirm Dialog", true, empty(),
                   make_inline_style(bk, bv, 2),
                   make_a11y(13 /* dialog */, -1, "Confirm Dialog", -1, -1, false, false, 1 /* polite */, true)),
        NULL);

    const char *sk[] = {"width", "height", "flex-shrink"};
    const char *sv[] = {"400px", "900px", "0"};
    apply_create(app, 8, 1, true,
        make_props(ct(3, 0, nat(0)), "", true, empty(),
                   make_inline_style(sk, sv, 3), none()),
        NULL);
}

static int run_headless_check(const char *css_path) {
    /* MUST NEVER CALL gtk_init()! */
    assert(!gtk_is_initialized());

    HostApp app = {0};
    app.cfg.headless = true;
    app.cfg.anim_time_ms = -1;
    app.cfg.width = 800;
    app.cfg.height = 600;
    app.cfg.title = strdup("HeadlessTest");
    app.vp = lp_viewport_make(800, 600, 1, 1, false);
    lp_viewport_set_media_environment(&app.vp, LP_MEDIA_REQ_SCREEN);
    lp_mirror_init(&app.mirror);
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};

    LpPangoFontConfig fcfg = {true, NULL, 0};
    size_t missing = 0;
    assert(lp_measurer_create(1, 1, &fcfg, &app.measurer, &missing) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &app.engine, &err) == LP_NATIVE_READY);

    size_t css_len = 0;
    uint8_t *css = read_entire_file(css_path, &css_len);
    assert(css);
    assert(lp_native_stylesheet_parse(css, css_len, &app.styles, &err) == LP_NATIVE_READY);
    free(css);

    build_test_tree(&app);
    host_layout(&app);
    assert(!app.terminal);
    assert(!gtk_is_initialized());
    assert(app.native_input_count == 0);
    assert(app.a11y_proxy_count == 0);

    /* Render to offscreen Cairo surface and verify non-empty pixels inside input box */
    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 800, 600);
    cairo_t *cr = cairo_create(surf);
    assert(render_scene(&app, cr, 800, 600));
    cairo_surface_flush(surf);
    const unsigned char *data = cairo_image_surface_get_data(surf);
    int stride = cairo_image_surface_get_stride(surf);
    const LpLayoutNode *inp = lp_styled_doc_find_by_id(host_doc(&app), 4);
    assert(inp && inp->laid_out);
    float vx = 0, vy = 0;
    lp_styled_doc_viewport_origin(inp, &vx, &vy);
    int non_white = 0;
    for (int y = (int)vy; y < (int)(vy + inp->height) && y < 600; y++) {
        for (int x = (int)vx; x < (int)(vx + inp->width) && x < 800; x++) {
            if (x < 0 || y < 0) continue;
            const unsigned char *px = data + y * stride + x * 4;
            if (px[0] < 245 || px[1] < 245 || px[2] < 245) non_white++;
        }
    }
    assert(non_white > 10); /* Cairo rendered input text in headless mode! */
    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    assert(!gtk_is_initialized());

    host_cleanup(&app);
    printf("PASS Headless PNG check: zero gtk_init(), full Cairo input text painted (%d ink pixels)\n", non_white);
    return 0;
}

static int run_live_gtk4_test(const char *css_path) {
    assert(gtk_init_check());

    HostApp app = {0};
    app.cfg.headless = false;
    app.cfg.anim_time_ms = -1;
    app.cfg.width = 800;
    app.cfg.height = 600;
    app.cfg.title = strdup("LiveGtk4HybridTest");
    app.vp = lp_viewport_make(800, 600, 1, 1, false);
    lp_viewport_set_media_environment(&app.vp, LP_MEDIA_REQ_SCREEN);
    lp_mirror_init(&app.mirror);
    app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};

    LpPangoFontConfig fcfg = {true, NULL, 0};
    size_t missing = 0;
    assert(lp_measurer_create(1, 1, &fcfg, &app.measurer, &missing) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(app.measurer);
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &app.engine, &err) == LP_NATIVE_READY);

    size_t css_len = 0;
    uint8_t *css = read_entire_file(css_path, &css_len);
    assert(css);
    assert(lp_native_stylesheet_parse(css, css_len, &app.styles, &err) == LP_NATIVE_READY);
    free(css);

    build_test_tree(&app);

    GtkWidget *win = gtk_window_new();
    gtk_window_set_default_size(GTK_WINDOW(win), 800, 600);
    host_setup_gtk_surface(&app, win);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk_events(30);

    /* ---- 1. Hybrid Native GTK4 Text Controls ---- */
    assert(app.overlay && GTK_IS_OVERLAY(app.overlay));
    assert(app.native_fixed == NULL);
    assert(app.a11y_fixed && GTK_IS_FIXED(app.a11y_fixed));
    assert(app.native_input_count == 2);

    HostNativeInputInst *inp4 = host_native_input_find(&app, 4);
    HostNativeInputInst *inp5 = host_native_input_find(&app, 5);
    assert(inp4 && inp5);
    assert(LP_IS_PASSWORD_SURFACE(inp4->container));
    assert(inp4->editor == inp4->container);
    assert(inp4->accessible == inp4->container);
    assert(!GTK_IS_EDITABLE(inp4->container));
    assert(!GTK_IS_TEXT(inp4->container));
    assert(gtk_widget_get_first_child(inp4->container) == NULL);
    assert(gtk_accessible_get_first_accessible_child(GTK_ACCESSIBLE(inp4->container)) == NULL);
    assert(strcmp(lp_password_surface_get_placeholder_text(LP_PASSWORD_SURFACE(inp4->editor)), "Enter password") == 0);
    assert(strcmp(lp_password_surface_get_text_utf8(LP_PASSWORD_SURFACE(inp4->editor)), "secret") == 0);
    assert(lp_password_surface_get_editable(LP_PASSWORD_SURFACE(inp4->editor)) == TRUE);
    assert(gtk_widget_get_sensitive(inp4->editor) == TRUE);

    assert(GTK_IS_SCROLLED_WINDOW(inp5->container));
    assert(GTK_IS_TEXT_VIEW(inp5->editor));
    assert(gtk_text_view_get_editable(GTK_TEXT_VIEW(inp5->editor)) == TRUE);
    GtkTextBuffer *buf5 = gtk_text_view_get_buffer(GTK_TEXT_VIEW(inp5->editor));
    GtkTextIter s0, e0;
    gtk_text_buffer_get_bounds(buf5, &s0, &e0);
    char *t5 = gtk_text_buffer_get_text(buf5, &s0, &e0, FALSE);
    assert(strcmp(t5, "Line 1") == 0);
    g_free(t5);

    /* Echo-suppression: programmatic update from Lean updates LpPasswordSurface WITHOUT firing capture */
    unsigned cap_before = g_input_captures;
    GtkWidget *orig_editor4 = inp4->editor;
    apply_update(&app, 4,
        make_props(make_input_content("server_val", "Enter password", false, make_input_extras(1, true, true /* readOnly */)),
                   "Password", true, make_events((uint32_t[]){LP_EVENT_FOCUS, LP_EVENT_BLUR, LP_EVENT_SUBMIT}, 3),
                   make_inline_style((const char *[]){"width", "height", "padding"}, (const char *[]){"280px", "36px", "6px"}, 3),
                   make_a11y(36, 0, "Password Field", -1, -1, false, false, -1, false)),
        "server_val");
    host_layout(&app);
    assert(g_input_captures == cap_before); /* ZERO echo! */
    inp4 = host_native_input_find(&app, 4);
    assert(inp4 && inp4->editor == orig_editor4); /* Widget reused by canonical NodeId! */
    assert(strcmp(lp_password_surface_get_text_utf8(LP_PASSWORD_SURFACE(inp4->editor)), "server_val") == 0);
    assert(lp_password_surface_get_editable(LP_PASSWORD_SURFACE(inp4->editor)) == FALSE); /* readOnly synced */

    /* Switch password -> ordinary & make editable again; slot replaces LpPasswordSurface with GtkText */
    apply_update(&app, 4,
        make_props(make_input_content("server_val", "Enter password", false, NULL),
                   "Password", true, make_events((uint32_t[]){LP_EVENT_FOCUS, LP_EVENT_BLUR, LP_EVENT_SUBMIT}, 3),
                   make_inline_style((const char *[]){"width", "height", "padding"}, (const char *[]){"280px", "36px", "6px"}, 3),
                   make_a11y(36, 0, "Password Field", -1, -1, false, false, -1, false)),
        "server_val");
    host_layout(&app);
    inp4 = host_native_input_find(&app, 4);
    assert(inp4 && inp4->container == inp4->editor && !LP_IS_PASSWORD_SURFACE(inp4->container));
    assert(gtk_text_get_visibility(GTK_TEXT(inp4->editor)) == TRUE);
    assert(gtk_editable_get_editable(GTK_EDITABLE(inp4->editor)) == TRUE);
    gtk_editable_set_text(GTK_EDITABLE(inp4->editor), "typed_by_user");
    assert(g_input_captures > cap_before);
    assert(g_last_input_id == 4);
    assert(strcmp(g_last_input_val, "typed_by_user") == 0);

    unsigned cap_ins = g_input_captures;
    int pos = (int)strlen("typed_by_user");
    gtk_editable_insert_text(GTK_EDITABLE(inp4->editor), "!", 1, &pos);
    assert(g_input_captures == cap_ins + 1);
    assert(strcmp(g_last_input_val, "typed_by_user!") == 0);

    /* Real user multiline edit on GtkTextView -> canonical capture with newline */
    unsigned cap_ml = g_input_captures;
    gtk_text_buffer_set_text(buf5, "Line A\nLine B", -1);
    assert(g_input_captures > cap_ml);
    assert(g_last_input_id == 5);
    assert(strcmp(g_last_input_val, "Line A\nLine B") == 0);

    /* Disabled input -> gtk_widget_set_sensitive(FALSE) */
    apply_update(&app, 4,
        make_props(make_input_content("typed_by_user", "Enter password", false, NULL),
                   "Password", false /* disabled */, make_events((uint32_t[]){LP_EVENT_FOCUS, LP_EVENT_BLUR}, 2),
                   make_inline_style((const char *[]){"width", "height", "padding"}, (const char *[]){"280px", "36px", "6px"}, 3),
                   make_a11y(36, 0, "Password Field", -1, -1, true, true, -1, false)),
        "typed_by_user");
    host_layout(&app);
    assert(gtk_widget_get_sensitive(host_native_input_find(&app, 4)->editor) == FALSE);

    /* Re-enable node 4 for Tab traversal tests */
    apply_update(&app, 4,
        make_props(make_input_content("typed_by_user", "Enter password", false, NULL),
                   "Password", true, make_events((uint32_t[]){LP_EVENT_FOCUS, LP_EVENT_BLUR, LP_EVENT_SUBMIT}, 3),
                   make_inline_style((const char *[]){"width", "height", "padding"}, (const char *[]){"280px", "36px", "6px"}, 3),
                   make_a11y(36, 0, "Password Field", -1, -1, false, false, -1, false)),
        "typed_by_user");
    host_layout(&app);

    /* ---- 1b. Verify Overlay Hit-Testing: canvas click hits drawing_area, input click hits GtkText! ---- */
    pump_gtk_events(30);
    const LpLayoutNode *btn_node = lp_styled_doc_find_by_id(host_doc(&app), 3);
    const LpLayoutNode *inp4_node = lp_styled_doc_find_by_id(host_doc(&app), 4);
    assert(btn_node && inp4_node);
    float bx = 0, by = 0, ix = 0, iy = 0;
    lp_styled_doc_viewport_origin(btn_node, &bx, &by);
    lp_styled_doc_viewport_origin(inp4_node, &ix, &iy);
    GtkWidget *picked_canvas = gtk_widget_pick(app.overlay, bx + 20.0, by + 15.0, GTK_PICK_DEFAULT);
    GtkWidget *picked_input = gtk_widget_pick(app.overlay, ix + 20.0, iy + 15.0, GTK_PICK_DEFAULT);
    printf("[pick-check] canvas_pick=%s (is_drawing_area=%d) input_pick=%s (is_inp4=%d)\n",
           picked_canvas ? G_OBJECT_TYPE_NAME(picked_canvas) : "NULL",
           picked_canvas == app.drawing_area ? 1 : 0,
           picked_input ? G_OBJECT_TYPE_NAME(picked_input) : "NULL",
           (picked_input && (picked_input == inp4->editor || gtk_widget_is_ancestor(picked_input, inp4->editor))) ? 1 : 0);
    assert(picked_canvas == app.drawing_area);
    assert(picked_input && (picked_input == inp4->editor || gtk_widget_is_ancestor(picked_input, inp4->editor)));

    /* ---- 2. Real GTK4 / AT-SPI2 Child Accessible Tree ---- */
    HostA11yProxy *p_head = host_a11y_find_proxy(&app, 2);
    HostA11yProxy *p_btn = host_a11y_find_proxy(&app, 3);
    HostA11yProxy *p_cb = host_a11y_find_proxy(&app, 6);
    HostA11yProxy *p_dlg = host_a11y_find_proxy(&app, 7);
    assert(p_head && p_head->widget);
    assert(p_btn && p_btn->widget);
    assert(p_cb && p_cb->widget);
    assert(p_dlg && p_dlg->widget);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(p_head->widget)) == GTK_ACCESSIBLE_ROLE_HEADING);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(p_btn->widget)) == GTK_ACCESSIBLE_ROLE_BUTTON);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(p_cb->widget)) == GTK_ACCESSIBLE_ROLE_CHECKBOX);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(p_dlg->widget)) == GTK_ACCESSIBLE_ROLE_DIALOG);
    /* Native inputs get accessible properties directly — no duplicate proxy widgets */
    assert(host_a11y_find_proxy(&app, 4) == NULL);
    assert(host_a11y_find_proxy(&app, 5) == NULL);

    /* ---- 3. Tab / Shift+Tab Focus Traversal & Keyboard Activation ---- */
    app.inter.focus_id = -1;
    unsigned f0 = g_focus_events, b0 = g_blur_events, c0 = g_click_events;
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Tab, 0, 0, &app));
    assert(app.inter.focus_id == 3);
    assert(app.focus_visible == true);
    assert(g_focus_events == f0 + 1 && g_last_focus_id == 3);

    /* Enter activates focused button (id = 3) */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Return, 0, 0, &app));
    assert(g_click_events == c0 + 1 && g_last_click_id == 3);

    /* Tab -> node 4 (native GtkText) -> node 5 (native GtkTextView) -> node 6 (checkbox) -> wraps to 3 */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_Tab, 0, 0, &app));
    assert(app.inter.focus_id == 4);
    assert(g_blur_events == b0 + 1 && g_last_blur_id == 3);
    assert(host_focus_step(&app, false));
    assert(app.inter.focus_id == 5);
    assert(host_focus_step(&app, false));
    assert(app.inter.focus_id == 6);
    assert(host_focus_step(&app, false));
    assert(app.inter.focus_id == 3);

    /* Shift+Tab -> wraps backwards to node 6 */
    assert(on_gtk_key_pressed(NULL, GDK_KEY_ISO_Left_Tab, 0, GDK_SHIFT_MASK, &app));
    assert(app.inter.focus_id == 6);

    /* ---- 4. Grouped Gestures, Rotate, Secondary Click, Double Click, Enter/Leave ---- */
    assert(app.gesture_drag && app.gesture_pan && app.gesture_swipe);
    assert(app.gesture_zoom && app.gesture_rotate);
    assert(gtk_gesture_is_grouped_with(app.gesture_pan, app.gesture_drag));
    assert(gtk_gesture_is_grouped_with(app.gesture_swipe, app.gesture_drag));
    assert(gtk_gesture_is_grouped_with(app.gesture_rotate, app.gesture_zoom));

    on_gtk_enter(NULL, 40.0, 40.0, &app);
    assert(app.pointer_inside == true);
    on_gtk_leave(NULL, &app);
    assert(app.pointer_inside == false);

    unsigned pd_before = g_pointer_down_events;
    on_gtk_secondary_pressed(NULL, 1, bx + 10.0, by + 10.0, &app);
    assert(app.context_menu_count == 1);
    assert(g_pointer_down_events == pd_before + 1);
    assert(g_last_pointer_buttons == 2u);

    on_gtk_pressed(NULL, 2, bx + 10.0, by + 10.0, &app);
    assert(app.dblclick_count == 1);

    unsigned pinch_before = g_pinch_events;
    app.native_gesture_x = bx + 10.0;
    app.native_gesture_y = by + 10.0;
    on_native_rotate(NULL, 0.5, 0.1, &app);
    assert(app.rotate_event_count == 1);
    assert(fabs(app.rotate_angle_rad - 0.5) < 1e-6);
    assert(g_pinch_events == pinch_before + 1);

    /* ---- 5. Frame Pipeline Separation: Scroll-Only & Paint-Only Fast Paths ---- */
    host_layout(&app);
    uint64_t layouts_before = app.layout_build_count;
    uint64_t scrolls_before = app.scroll_fast_path_count;
    assert(host_apply_scroll_fast_path(&app, 1, 0.0f, 120.0f));
    assert(app.scroll_fast_path_count == scrolls_before + 1);
    assert(app.layout_build_count == layouts_before); /* ZERO lp_native_frame_build on scroll! */

    /* Paint-only redraw via on_gtk_draw without layout dirtying */
    uint64_t paints_before = app.paint_only_count;
    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 800, 600);
    cairo_t *cr = cairo_create(surf);
    on_gtk_draw(GTK_DRAWING_AREA(app.drawing_area), cr, 800, 600, &app);
    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    assert(app.paint_only_count == paints_before + 1);
    assert(app.layout_build_count == layouts_before); /* ZERO lp_native_frame_build on repaint! */

    /* ---- 6. Clean Unmount of Native Inputs & A11y Proxies ---- */
    apply_remove(&app, 4);
    apply_remove(&app, 5);
    host_layout(&app);
    assert(app.native_input_count == 0);

    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk_events(10);
    host_cleanup(&app);

    printf("PASS Linux Desktop Hybrid Controls Test: GtkText/GtkTextView lifecycle & echo suppression, "
           "overlay pick pass-through, AT-SPI2 child roles, Tab/Shift+Tab traversal, grouped gestures "
           "& rotate/context-menu/dblclick, scroll-only & paint-only fast paths\n");
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "--headless-check") == 0) {
        return run_headless_check(argv[2]);
    }
    assert(argc == 2);
    return run_live_gtk4_test(argv[1]);
}
