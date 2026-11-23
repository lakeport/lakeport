/*
 * Compiled-Lean Linux GTK4 Native Conformance Test (In-Process Geometry, Layout,
 * Relayout/Resize Retention, Headless Password Masking, and HMR Refusal)
 *
 * Links the ACTUAL compiled-Lean `App.c`, `LakeportAppRoot.c`, `lakeport_runtime.c`,
 * and archived 219-module Linux closure `libComponentEntry2Closure_linux.a` with
 * ZERO `lp_dispatch` stubs and ZERO capture-hook stubs.
 */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#define LP_NATIVE_DEV 1

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../linux/lakeport_linux_host.c"
#include "linux_conformance_badge_plugin.h"

static void pump_gtk(int max_iters) {
    GMainContext *ctx = g_main_context_default();
    for (int i = 0; i < max_iters; i++) {
        if (!g_main_context_iteration(ctx, FALSE)) break;
    }
}

static const LpLayoutNode *find_node_by_dom_id(const HostApp *app, const char *dom_id) {
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    const LpViewMirror *mirror = lp_native_frame_mirror(app->frame);
    if (!doc || !mirror || !dom_id) return NULL;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, (uint32_t)n->id);
        if (!mn || !mn->element) continue;
        const char *id = lp_element_attr(mn->element, "id");
        if (id && strcmp(id, dom_id) == 0) return n;
    }
    return NULL;
}

static const char *find_status_line(const HostApp *app) {
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    if (!doc) return NULL;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (n && n->display_text && strncmp(n->display_text, "N=", 2) == 0) {
            return n->display_text;
        }
    }
    return NULL;
}

static void assert_status(const HostApp *app, const char *expected, const char *phase) {
    const char *got = find_status_line(app);
    if (!got || strcmp(got, expected) != 0) {
        fprintf(stderr, "FAIL [%s]: statusLine mismatch\n  expected: %s\n  got:      %s\n",
                phase, expected, got ? got : "(null)");
        exit(1);
    }
}

static void get_viewport_rect(const LpLayoutNode *n, float *vx, float *vy, float *w, float *h) {
    *vx = 0.0f;
    *vy = 0.0f;
    lp_styled_doc_viewport_origin(n, vx, vy);
    *w = n->width;
    *h = n->height;
}

static bool init_compiled_app(HostApp *app, const char *css_path, int width, int height, bool headless) {
    memset(app, 0, sizeof(*app));
    app->inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_drag_reset(&app->drag);
    app->cfg.width = width;
    app->cfg.height = height;
    app->cfg.title = strdup("Lakeport Linux Compiled Conformance");
    app->cfg.bundle_id = strdup("dev.lakeport.linux.conformance");
    app->cfg.app_name = strdup("LakeportLinuxConformance");
    app->cfg.css_path = strdup(css_path);
    app->cfg.headless = headless;
    app->cfg.epoch = (LpEpoch){ 42u, 1u, 1u };
    app->cfg.public_cap = 1048576u;
    app->cfg.held_cap = 1048576u;

    if (lp_glue_abi() != LP_GLUE_ABI || lp_wire_schema() != LP_WIRE_SCHEMA) {
        fprintf(stderr, "FAIL: ABI/wire mismatch %u/%u\n", lp_glue_abi(), lp_wire_schema());
        return false;
    }
    app->runtime_handle = lp_open();
    if (!app->runtime_handle || lp_reserve(app->runtime_handle, 65536u, 1048576u, 1048576u) != LP_OK) {
        fprintf(stderr, "FAIL: lp_open/lp_reserve failed\n");
        return false;
    }
    if (lp_init(app->runtime_handle) != LP_OK) {
        fprintf(stderr, "FAIL: lp_init failed\n");
        return false;
    }
    app->epoch = app->cfg.epoch;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    lp_mirror_init(&app->mirror);

    const LpPangoFontConfig font_config = { true, NULL, 0 };
    size_t missing_dirs = 0;
    if (lp_measurer_create(1, 1, &font_config, &app->measurer, &missing_dirs) != LP_PANGO_READY) {
        fprintf(stderr, "FAIL: lp_measurer_create failed\n");
        return false;
    }
    LpNativeHostCallbacks callbacks = lp_measurer_pango_callbacks(app->measurer);
    LpNativeError err = {0};
    if (lp_native_engine_create(&callbacks, &app->engine, &err) != LP_NATIVE_READY) {
        fprintf(stderr, "FAIL: lp_native_engine_create: %s\n", err.message);
        return false;
    }

    size_t css_len = 0;
    uint8_t *css_bytes = read_entire_file(css_path, &css_len);
    if (!css_bytes) {
        fprintf(stderr, "FAIL: unreadable stylesheet %s\n", css_path);
        return false;
    }
    if (lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &err) != LP_NATIVE_READY) {
        fprintf(stderr, "FAIL: stylesheet parse: %s\n", err.message);
        free(css_bytes);
        return false;
    }
    free(css_bytes);

    app->vp = (LpViewport){
        .width_px = (float)width,
        .height_px = (float)height,
        .density = 1.0f,
        .font_scale = 1.0f,
        .dark = false
    };
    lp_viewport_set_media_environment(&app->vp, LP_MEDIA_REQ_SCREEN);
    if (!host_send_initialize(app)) {
        fprintf(stderr, "FAIL: host_send_initialize: %s\n", app->terminal_msg);
        return false;
    }
    host_process_queued_work(app, false);
    return !app->terminal;
}

static bool surfaces_differ_in_rect(cairo_surface_t *a, cairo_surface_t *b,
                                    int x0, int y0, int w, int h) {
    cairo_surface_flush(a);
    cairo_surface_flush(b);
    const unsigned char *da = cairo_image_surface_get_data(a);
    const unsigned char *db = cairo_image_surface_get_data(b);
    int sa = cairo_image_surface_get_stride(a);
    int sb = cairo_image_surface_get_stride(b);
    int sw = cairo_image_surface_get_width(a);
    int sh = cairo_image_surface_get_height(a);
    for (int y = y0; y < y0 + h && y < sh; y++) {
        if (y < 0) continue;
        for (int x = x0; x < x0 + w && x < sw; x++) {
            if (x < 0) continue;
            if (memcmp(da + y * sa + x * 4, db + y * sb + x * 4, 4) != 0) {
                return true;
            }
        }
    }
    return false;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc < 2) {
        fprintf(stderr, "usage: %s <bundle.lpcss> [candidate.lpdev.so]\n", argv[0]);
        return 2;
    }
    const char *css_path = argv[1];
    const char *candidate_so = argc >= 3 ? argv[2] : NULL;

    assert(gtk_init_check());
    linux_conformance_badge_reset_stats();
    assert(linux_conformance_badge_register());

    HostApp app;
    assert(init_compiled_app(&app, css_path, 460, 820, false));

    GtkWidget *win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), app.cfg.title);
    gtk_window_set_default_size(GTK_WINDOW(win), 460, 820);
    host_setup_gtk_surface(&app, win);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(80);

    /* 1. Initial compiled-Lean state & mounted native GTK4 controls */
    assert_status(&app, "N=|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0", "initial");
    const LinuxConformanceBadgeStats *bs = linux_conformance_badge_stats();
    assert(bs->mount_count == 1);
    assert(bs->last_ready == true);
    assert(strcmp(bs->last_status, "clicks=0;enter=0;scroll=0") == 0);

    const LpLayoutNode *name_n = find_node_by_dom_id(&app, "name-input");
    const LpLayoutNode *pass_n = find_node_by_dom_id(&app, "pass-input");
    const LpLayoutNode *lock_n = find_node_by_dom_id(&app, "locked-input");
    const LpLayoutNode *notes_n = find_node_by_dom_id(&app, "notes-input");
    const LpLayoutNode *inc_n = find_node_by_dom_id(&app, "inc-btn");
    const LpLayoutNode *dis_n = find_node_by_dom_id(&app, "disabled-btn");
    const LpLayoutNode *scroll_n = find_node_by_dom_id(&app, "scroll-box");
    const LpLayoutNode *scroll_btn_n = find_node_by_dom_id(&app, "scroll-btn");
    assert(name_n && pass_n && lock_n && notes_n && inc_n && dis_n && scroll_n && scroll_btn_n);

    /* Verify Bug 1 fix: host_native_input_is_mounted returns true for all 4 controls */
    assert(host_native_input_is_mounted(&app, name_n->id));
    assert(host_native_input_is_mounted(&app, pass_n->id));
    assert(host_native_input_is_mounted(&app, lock_n->id));
    assert(host_native_input_is_mounted(&app, notes_n->id));

    HostNativeInputInst *name_ni = host_native_input_find(&app, name_n->id);
    HostNativeInputInst *pass_ni = host_native_input_find(&app, pass_n->id);
    HostNativeInputInst *lock_ni = host_native_input_find(&app, lock_n->id);
    HostNativeInputInst *notes_ni = host_native_input_find(&app, notes_n->id);
    assert(name_ni && pass_ni && lock_ni && notes_ni);
    assert(!name_ni->multiline && !name_ni->is_password && !name_ni->read_only);
    assert(!LP_IS_PASSWORD_SURFACE(name_ni->container) && name_ni->accessible == name_ni->editor);
    assert(!pass_ni->multiline && pass_ni->is_password && !gtk_text_get_visibility(GTK_TEXT(pass_ni->editor)));
    assert(LP_IS_PASSWORD_SURFACE(pass_ni->container));
    assert(pass_ni->accessible == pass_ni->container);
    assert(pass_ni->editor == lp_password_surface_get_text(LP_PASSWORD_SURFACE(pass_ni->container)));
    assert(!GTK_IS_EDITABLE(pass_ni->container));
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(pass_ni->container)) == GTK_ACCESSIBLE_ROLE_TEXT_BOX);
    assert(gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(pass_ni->editor)) == GTK_ACCESSIBLE_ROLE_NONE);
    assert(gtk_accessible_get_first_accessible_child(GTK_ACCESSIBLE(pass_ni->container)) == NULL);
    assert(!lock_ni->multiline && lock_ni->read_only && !gtk_editable_get_editable(GTK_EDITABLE(lock_ni->editor)));
    assert(notes_ni->multiline && !notes_ni->read_only && notes_ni->accessible == notes_ni->editor);

    /* 2. Canonical shared layout_native.c geometry before error */
    float name_x0, name_y0, name_w0, name_h0;
    float pass_x0, pass_y0, pass_w0, pass_h0;
    get_viewport_rect(name_n, &name_x0, &name_y0, &name_w0, &name_h0);
    get_viewport_rect(pass_n, &pass_x0, &pass_y0, &pass_w0, &pass_h0);
    assert(fabsf(name_h0 - 36.0f) < 0.01f);
    assert(name_n->error_height == 0.0f);
    assert(name_ni->last_h == 22); /* 36 - (1+6)*2 = 22px content frame */

    /* Verify Bug 8 / canonical heading ordinal fix + strict aria-level parsing */
    {
        const LpStyledDocument *doc = lp_native_frame_document(app.frame);
        const LpViewMirror *mir = lp_native_frame_mirror(app.frame);
        const LpLayoutNode *h1_n = NULL;
        const LpMirrorNode *h1_mn = NULL;
        for (size_t i = 0; doc && i < doc->node_count; i++) {
            const LpLayoutNode *cand = doc->all_nodes[i];
            if (!cand || cand->id < 0) continue;
            const LpMirrorNode *cmn = lp_mirror_get(mir, (uint32_t)cand->id);
            if (cmn && cmn->style && cmn->style->tag_kind == LP_TAG_KIND_H1) {
                h1_n = cand;
                h1_mn = cmn;
                break;
            }
        }
        assert(h1_n && h1_mn);
        HostA11yInfo h1_info;
        host_a11y_extract_info(mir, h1_mn, h1_n, &h1_info);
        assert(h1_info.role == GTK_ACCESSIBLE_ROLE_HEADING);
        assert(h1_info.heading_level == 1);

        /* Canonical TextTag (h1..h3=1..3, p=4 excluded, h4..h6=5..7) & ContainerTag (h1..h3=8..10, p=11 excluded, h4..h6=23..25) */
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 0u) == 0u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 1u) == 1u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 2u) == 2u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 3u) == 3u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 4u) == 0u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 5u) == 4u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 6u) == 5u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 7u) == 6u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_TEXT, 8u) == 0u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, 8u) == 1u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, 10u) == 3u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, 11u) == 0u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, 23u) == 4u);
        assert(host_a11y_canonical_heading_level(LP_CONTENT_CONTAINER, 25u) == 6u);
        uint32_t parsed = 0;
        assert(host_a11y_parse_heading_level("2", &parsed) && parsed == 2u);
        assert(host_a11y_parse_heading_level(" +6 ", &parsed) && parsed == 6u);
        assert(!host_a11y_parse_heading_level("2.5", &parsed));
        assert(!host_a11y_parse_heading_level("2px", &parsed));
        assert(!host_a11y_parse_heading_level("0", &parsed));
        assert(!host_a11y_parse_heading_level("7", &parsed));
    }

    printf("PASS [1] initial compiled-Lean state, 4 native GTK inputs mounted (LpPasswordSurface isolated), h1 level=1, badge NV#1, name_h=%.1f gtk_h=%d pass_y0=%.1f\n",
           name_h0, name_ni->last_h, pass_y0);

    /* 3. Type "bad" via REAL GtkEditable signal -> Lean App.applyEdit -> nameError */
    gtk_editable_set_text(GTK_EDITABLE(name_ni->editor), "bad");
    pump_gtk(40);
    assert_status(&app, "N=bad|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0", "name-bad-error");

    name_n = find_node_by_dom_id(&app, "name-input");
    pass_n = find_node_by_dom_id(&app, "pass-input");
    name_ni = host_native_input_find(&app, name_n->id);
    assert(name_n && pass_n && name_ni);
    assert(name_n->error_height > 10.0f);
    assert(name_n->error_text && strcmp(name_n->error_text, "Name cannot be bad") == 0);
    float box_h_bad = name_n->height - name_n->error_height;
    assert(fabsf(box_h_bad - 36.0f) < 0.01f);
    assert(name_ni->last_h == 22); /* GtkText frame height strictly preserved */

    float name_x1, name_y1, name_w1, name_h1;
    float pass_x1, pass_y1, pass_w1, pass_h1;
    get_viewport_rect(name_n, &name_x1, &name_y1, &name_w1, &name_h1);
    get_viewport_rect(pass_n, &pass_x1, &pass_y1, &pass_w1, &pass_h1);
    float wide_err_h = name_n->error_height;
    assert(fabsf((pass_y1 - pass_y0) - wide_err_h) < 0.5f);
    assert(name_y1 + box_h_bad + wide_err_h <= pass_y1 + 0.01f);

    /* Hit-test on error band must NOT hit name-input (pass-through) */
    const LpLayoutNode *err_band_hit = lp_styled_doc_hit_test(
        host_doc(&app), name_x1 + 20.0f, name_y1 + box_h_bad + wide_err_h * 0.5f, true);
    assert(err_band_hit != name_n);

    /* Verify AT-SPI info extraction for name-input (invalid + description + label) */
    const LpMirrorNode *name_mn = lp_mirror_get(host_mirror(&app), (uint32_t)name_n->id);
    HostA11yInfo a11y_name;
    host_a11y_extract_info(host_mirror(&app), name_mn, name_n, &a11y_name);
    assert(strcmp(a11y_name.label, "Display name") == 0);
    assert(a11y_name.invalid == true);
    assert(strcmp(a11y_name.description, "Name cannot be bad") == 0);
    printf("PASS [2] name='bad' error_h=%.2f box_h=%.1f gtk_h=%d pass_shift=%.2f hit_pass_through=true a11y_invalid=true\n",
           wide_err_h, box_h_bad, name_ni->last_h, pass_y1 - pass_y0);

    /* 4. Narrow viewport (96x820 -> 68px inner width) wrapped multi-line error expansion + zero overlap */
    app.vp.width_px = 96.0f;
    app.vp.height_px = 820.0f;
    host_mark_layout_dirty(&app);
    host_layout(&app);
    name_n = find_node_by_dom_id(&app, "name-input");
    pass_n = find_node_by_dom_id(&app, "pass-input");
    name_ni = host_native_input_find(&app, name_n->id);
    assert(name_n->error_height > wide_err_h + 6.0f); /* wrapped to 2+ lines */
    assert(fabsf((name_n->height - name_n->error_height) - 36.0f) < 0.01f);
    assert(name_ni->last_h == 22);
    float ny_nar, nx_nar, nw_nar, nh_nar, py_nar, px_nar, pw_nar, ph_nar;
    get_viewport_rect(name_n, &nx_nar, &ny_nar, &nw_nar, &nh_nar);
    get_viewport_rect(pass_n, &px_nar, &py_nar, &pw_nar, &ph_nar);
    assert(ny_nar + nh_nar <= py_nar + 0.01f);
    printf("PASS [3] narrow 96px wrapped error_h=%.2f (> wide %.2f), box_h=36.0 preserved, zero overlap\n",
           name_n->error_height, wide_err_h);

    /* Restore viewport 460x820 and clear error -> exact snap-back */
    app.vp.width_px = 460.0f;
    app.vp.height_px = 820.0f;
    host_mark_layout_dirty(&app);
    host_layout(&app);
    gtk_editable_set_text(GTK_EDITABLE(name_ni->editor), "Ada Lovelace");
    pump_gtk(40);
    assert_status(&app, "N=Ada Lovelace|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0", "name-cleared");
    name_n = find_node_by_dom_id(&app, "name-input");
    pass_n = find_node_by_dom_id(&app, "pass-input");
    assert(name_n->error_height == 0.0f);
    float pass_x2, pass_y2, pass_w2, pass_h2;
    get_viewport_rect(pass_n, &pass_x2, &pass_y2, &pass_w2, &pass_h2);
    assert(fabsf(pass_y2 - pass_y0) < 0.5f);
    printf("PASS [4] error cleared -> error_h=0, pass_y snapped back to %.1f (initial %.1f)\n", pass_y2, pass_y0);

    /* 5. Focus + caret + selection + scroll retention across relayout and window resize */
    name_ni = host_native_input_find(&app, name_n->id);
    assert(host_native_input_focus_node(&app, name_n->id));
    app.inter.focus_id = name_n->id;
    gtk_editable_select_region(GTK_EDITABLE(name_ni->editor), 4, 8);
    pump_gtk(20);
    int sel_s = -1, sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(name_ni->editor), &sel_s, &sel_e));
    assert(sel_s == 4 && sel_e == 8);

    /* Scroll #scroll-box so #scroll-btn is exposed inside the viewport */
    scroll_n = find_node_by_dom_id(&app, "scroll-box");
    assert(scroll_n != NULL);
    float max_scroll_y = fmaxf(0.0f, scroll_n->scroll_height - (scroll_n->height - scroll_n->style.border_top - scroll_n->style.border_bottom));
    assert(max_scroll_y > 60.0f);
    float target_scroll = fminf(140.0f, max_scroll_y);
    host_apply_scroll_fast_path(&app, scroll_n->id, 0.0f, target_scroll);
    pump_gtk(20);

    /* Trigger full host relayout + viewport resize 460 -> 520 -> 460 */
    on_gtk_resize(GTK_DRAWING_AREA(app.drawing_area), 520, 820, &app);
    pump_gtk(30);
    on_gtk_resize(GTK_DRAWING_AREA(app.drawing_area), 460, 820, &app);
    pump_gtk(30);

    name_n = find_node_by_dom_id(&app, "name-input");
    name_ni = host_native_input_find(&app, name_n->id);
    assert(app.inter.focus_id == name_n->id);
    assert(gtk_widget_has_focus(name_ni->editor));
    sel_s = -1;
    sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(name_ni->editor), &sel_s, &sel_e));
    assert(sel_s == 4 && sel_e == 8);

    scroll_n = find_node_by_dom_id(&app, "scroll-box");
    scroll_btn_n = find_node_by_dom_id(&app, "scroll-btn");
    assert(fabsf(scroll_n->scroll_offset_y - target_scroll) < 0.5f);

    /* Verify scrolled #scroll-btn hit-test succeeds inside scroll-box bounds and stays above footer */
    float sbx, sby, sbw, sbh;
    get_viewport_rect(scroll_n, &sbx, &sby, &sbw, &sbh);
    float btnx, btny, btnw, btnh;
    get_viewport_rect(scroll_btn_n, &btnx, &btny, &btnw, &btnh);
    assert(btny + btnh * 0.5f >= sby && btny + btnh * 0.5f <= sby + sbh);
    const LpLayoutNode *hit_sbtn = lp_styled_doc_hit_test(
        host_doc(&app), btnx + btnw * 0.5f, btny + btnh * 0.5f, true);
    assert(hit_sbtn == scroll_btn_n);
    assert(host_send_press(&app, (uint32_t)scroll_btn_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    assert_status(&app, "N=Ada Lovelace|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=1|DH=0", "scroll-btn-hit");
    printf("PASS [5] focus, selection (4..8), and scroll (y=%.1f) retained across resize/relayout; scrolled #scroll-btn hit-tested & dispatched\n",
           scroll_n->scroll_offset_y);

    /* 6. Password AT-SPI non-leak + readOnly refusal + disabled button refusal */
    pass_n = find_node_by_dom_id(&app, "pass-input");
    pass_ni = host_native_input_find(&app, pass_n->id);
    gtk_editable_set_text(GTK_EDITABLE(pass_ni->editor), "TopS3cr3t");
    pump_gtk(30);
    assert_status(&app, "N=Ada Lovelace|PL=9|L=LOCKED-42|B=|C=0|E=0|F=0|SC=1|DH=0", "passcode-set");
    pass_n = find_node_by_dom_id(&app, "pass-input");
    assert(pass_n != NULL);
    const LpMirrorNode *pass_mn = lp_mirror_get(host_mirror(&app), (uint32_t)pass_n->id);
    HostA11yInfo a11y_pass;
    host_a11y_extract_info(host_mirror(&app), pass_mn, pass_n, &a11y_pass);
    assert(strcmp(a11y_pass.label, "Passcode") == 0);
    assert(strstr(a11y_pass.label, "TopS3cr3t") == NULL);
    assert(strstr(a11y_pass.description, "TopS3cr3t") == NULL);
    app.inter.focus_id = pass_n->id;
    host_a11y_sync_focus(&app);
    assert(strcmp(app.a11y_last_label, "Passcode") == 0);
    assert(strstr(app.a11y_last_label, "TopS3cr3t") == NULL);

#if GTK_CHECK_VERSION(4, 14, 0)
    pass_ni = host_native_input_find(&app, pass_n->id);
    assert(pass_ni && LP_IS_PASSWORD_SURFACE(pass_ni->container));
    assert(GTK_IS_ACCESSIBLE_TEXT(pass_ni->container));
    {
        GtkAccessibleText *at = GTK_ACCESSIBLE_TEXT(pass_ni->container);
        GtkAccessibleTextInterface *iface = GTK_ACCESSIBLE_TEXT_GET_IFACE(at);
        assert(iface && iface->get_contents && iface->get_contents_at &&
               iface->get_caret_position && iface->get_selection &&
               iface->get_attributes && iface->get_default_attributes);

        GBytes *full = iface->get_contents(at, 0u, 100u);
        assert(full != NULL);
        gsize blen = 0;
        const char *bdata = (const char *)g_bytes_get_data(full, &blen);
        const char expected_9_bullets[] =
            "\xE2\x80\xA2\xE2\x80\xA2\xE2\x80\xA2"
            "\xE2\x80\xA2\xE2\x80\xA2\xE2\x80\xA2"
            "\xE2\x80\xA2\xE2\x80\xA2\xE2\x80\xA2";
        assert(blen == sizeof(expected_9_bullets));
        assert(memcmp(bdata, expected_9_bullets, sizeof(expected_9_bullets)) == 0);
        assert(strstr(bdata, "TopS3cr3t") == NULL);
        g_bytes_unref(full);

        unsigned int gs = 99u, ge = 99u;
        GBytes *ch = iface->get_contents_at(at, 0u, GTK_ACCESSIBLE_TEXT_GRANULARITY_CHARACTER, &gs, &ge);
        assert(ch != NULL && gs == 0u && ge == 1u);
        assert(strcmp((const char *)g_bytes_get_data(ch, NULL), "\xE2\x80\xA2") == 0);
        g_bytes_unref(ch);

        GBytes *wd = iface->get_contents_at(at, 2u, GTK_ACCESSIBLE_TEXT_GRANULARITY_WORD, &gs, &ge);
        assert(wd != NULL && gs == 0u && ge == 9u);
        assert(strcmp((const char *)g_bytes_get_data(wd, NULL), expected_9_bullets) == 0);
        g_bytes_unref(wd);

        gtk_editable_select_region(GTK_EDITABLE(pass_ni->editor), 1, 5);
        gsize n_sel = 0;
        GtkAccessibleTextRange *sel_ranges = NULL;
        assert(iface->get_selection(at, &n_sel, &sel_ranges) == TRUE);
        assert(n_sel == 1u && sel_ranges && sel_ranges[0].start == 1u && sel_ranges[0].length == 4u);
        g_free(sel_ranges);

        gsize n_attr_ranges = 99u;
        GtkAccessibleTextRange *attr_ranges = NULL;
        char **attr_names = NULL;
        char **attr_vals = NULL;
        assert(iface->get_attributes(at, 0u, &n_attr_ranges, &attr_ranges, &attr_names, &attr_vals) == TRUE);
        assert(n_attr_ranges == 0u && attr_ranges == NULL);
        assert(attr_names != NULL && attr_names[0] == NULL);
        assert(attr_vals != NULL && attr_vals[0] == NULL);
        g_strfreev(attr_names);
        g_strfreev(attr_vals);

        attr_names = NULL;
        attr_vals = NULL;
        iface->get_default_attributes(at, &attr_names, &attr_vals);
        assert(attr_names != NULL && attr_names[0] == NULL);
        assert(attr_vals != NULL && attr_vals[0] == NULL);
        g_strfreev(attr_names);
        g_strfreev(attr_vals);
    }
#endif

    /* readOnly refusal via fallback host_edit_replace_range AND programmatic GTK buffer mutation */
    lock_n = find_node_by_dom_id(&app, "locked-input");
    LpMirrorNode *lock_mn = lp_mirror_get(&app.mirror, (uint32_t)lock_n->id);
    assert(host_edit_replace_range(&app, lock_mn, 0, 9, "MUTATED", 7) == false);
    lock_ni = host_native_input_find(&app, lock_n->id);
    assert(lock_ni && lock_ni->editor);
    gtk_editable_set_text(GTK_EDITABLE(lock_ni->editor), "PROGRAMMATIC_HACK");
    pump_gtk(20);
    assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(lock_ni->editor)), "LOCKED-42") == 0);
    assert_status(&app, "N=Ada Lovelace|PL=9|L=LOCKED-42|B=|C=0|E=0|F=0|SC=1|DH=0", "readonly-refused");
    printf("PASS [6] password LpPasswordSurface GtkAccessibleText redacted (bullets-only), readOnly fallback + programmatic GTK edit reverted\n");

    /* 7. Real compiled .lpdev.so HMR candidate refusal before publish (native-view / no restore) */
    if (candidate_so && *candidate_so) {
        char hmr_err[256] = {0};
        uint32_t gen_before = app.generation;
        bool adopted = host_admit_module(&app, candidate_so, hmr_err, sizeof(hmr_err));
        assert(!adopted);
        assert(hmr_err[0] != '\0');
        assert(!app.terminal);
        assert(app.generation == gen_before);
        assert_status(&app, "N=Ada Lovelace|PL=9|L=LOCKED-42|B=|C=0|E=0|F=0|SC=1|DH=0", "hmr-refused-intact");

        char css_err[256] = {0};
        bool css_adopted = host_admit_stylesheet(&app, app.styles, css_err, sizeof(css_err));
        assert(!css_adopted);
        assert(css_err[0] != '\0');
        assert(!app.terminal);
        printf("PASS [7] real compiled .lpdev.so HMR refusal before publish kept state/gen intact (%s)\n", hmr_err);
    }

    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(20);
    host_cleanup(&app);

    /* 8. Headless Cairo password masking verification (bullets vs plaintext) */
    HostApp hl;
    assert(init_compiled_app(&hl, css_path, 460, 820, true));
    host_layout(&hl);
    const LpLayoutNode *hl_pass = find_node_by_dom_id(&hl, "pass-input");
    assert(hl_pass != NULL);
    assert(host_send_input(&hl, (uint32_t)hl_pass->id, "AbCdEf1"));
    host_process_queued_work(&hl, false);
    host_layout(&hl);
    cairo_surface_t *s_pw1 = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 460, 820);
    cairo_t *cr1 = cairo_create(s_pw1);
    assert(render_scene(&hl, cr1, 460, 820));
    cairo_destroy(cr1);

    /* Change password to a different 7-char string -> masked bullets must produce IDENTICAL pixels! */
    assert(host_send_input(&hl, (uint32_t)hl_pass->id, "9999999"));
    host_process_queued_work(&hl, false);
    host_layout(&hl);
    cairo_surface_t *s_pw2 = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 460, 820);
    cairo_t *cr2 = cairo_create(s_pw2);
    assert(render_scene(&hl, cr2, 460, 820));
    cairo_destroy(cr2);

    /* Change password to 12 chars -> masked pixels MUST differ from 7 chars (proving bullets are actually drawn) */
    assert(host_send_input(&hl, (uint32_t)hl_pass->id, "123456789012"));
    host_process_queued_work(&hl, false);
    host_layout(&hl);
    cairo_surface_t *s_pw3 = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 460, 820);
    cairo_t *cr3 = cairo_create(s_pw3);
    assert(render_scene(&hl, cr3, 460, 820));
    cairo_destroy(cr3);

    hl_pass = find_node_by_dom_id(&hl, "pass-input");
    float px, py, pw, ph;
    get_viewport_rect(hl_pass, &px, &py, &pw, &ph);
    assert(!surfaces_differ_in_rect(s_pw1, s_pw2, (int)px, (int)py, (int)pw, (int)ph));
    assert(surfaces_differ_in_rect(s_pw1, s_pw3, (int)px, (int)py, (int)pw, (int)ph));
    cairo_surface_destroy(s_pw1);
    cairo_surface_destroy(s_pw2);
    cairo_surface_destroy(s_pw3);
    host_cleanup(&hl);
    printf("PASS [8] headless Cairo password pixels identical for distinct 7-char secrets and distinct for 12-char secret (bullets verified)\n");

    printf("ALL LINUX COMPILED-LEAN IN-PROCESS GTK4 CONFORMANCE CHECKS PASSED\n");
    return 0;
}
