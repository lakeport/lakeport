#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#define LP_NATIVE_DEV 1

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../linux/lakeport_linux_host.c"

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

static const char *find_hmr_status_line(const HostApp *app) {
    const LpStyledDocument *doc = lp_native_frame_document(app->frame);
    if (!doc) return NULL;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (n && n->display_text && strncmp(n->display_text, "GEN=", 4) == 0) {
            return n->display_text;
        }
    }
    return NULL;
}

static void assert_status(const HostApp *app, const char *expected, const char *ctx) {
    const char *actual = find_hmr_status_line(app);
    if (!actual || strcmp(actual, expected) != 0) {
        fprintf(stderr, "HMR STATUS MISMATCH (%s):\n  expected: '%s'\n  actual:   '%s'\n",
                ctx, expected, actual ? actual : "(null)");
        abort();
    }
}

static bool init_hmr_app(HostApp *app, const char *css_path) {
    memset(app, 0, sizeof(*app));
    app->inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
    lp_drag_reset(&app->drag);
    app->cfg.width = 480;
    app->cfg.height = 420;
    app->cfg.title = strdup("Lakeport Linux Compiled HMR 221");
    app->cfg.bundle_id = strdup("dev.lakeport.linux.hmr221");
    app->cfg.app_name = strdup("LakeportLinuxHmr221");
    app->cfg.css_path = strdup(css_path);
    app->cfg.headless = false;
    app->cfg.epoch = (LpEpoch){42u, 1u, 1u};
    app->cfg.public_cap = 1048576u;
    app->cfg.held_cap = 1048576u;

    assert(lp_glue_abi() == LP_GLUE_ABI && lp_wire_schema() == LP_WIRE_SCHEMA);
    app->runtime_handle = lp_open();
    assert(app->runtime_handle != 0);
    assert(lp_reserve(app->runtime_handle, 65536u, 1048576u, 1048576u) == LP_OK);
    assert(lp_init(app->runtime_handle) == LP_OK);

    app->epoch = app->cfg.epoch;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    lp_mirror_init(&app->mirror);

    const LpPangoFontConfig font_config = {true, NULL, 0};
    size_t missing_dirs = 0;
    assert(lp_measurer_create(1, 1, &font_config, &app->measurer, &missing_dirs) == LP_PANGO_READY);
    LpNativeHostCallbacks callbacks = lp_measurer_pango_callbacks(app->measurer);
    LpNativeError eerr = {0};
    assert(lp_native_engine_create(&callbacks, &app->engine, &eerr) == LP_NATIVE_READY);

    size_t css_len = 0;
    uint8_t *css_bytes = read_entire_file(css_path, &css_len);
    assert(css_bytes != NULL && css_len > 0);
    LpNativeError serr = {0};
    assert(lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &serr) == LP_NATIVE_READY);
    free(css_bytes);

    app->vp = (LpViewport){
        .width_px = 480.0f,
        .height_px = 420.0f,
        .density = 1.0f,
        .font_scale = 1.0f,
        .dark = false
    };
    lp_viewport_set_media_environment(&app->vp, LP_MEDIA_REQ_SCREEN);
    assert(host_send_initialize(app));
    host_process_queued_work(app, false);
    assert(!app->terminal);
    return true;
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s <bundle.lpcss> <bad.lpdev.so> <gen2.lpdev.so>\n", argv[0]);
        return 2;
    }
    const char *css_path = argv[1];
    const char *bad_so = argv[2];
    const char *gen2_so = argv[3];

    gtk_init();

    HostApp app;
    assert(init_hmr_app(&app, css_path));

    GtkWidget *win = gtk_window_new();
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 420);
    app.window = win;
    app.overlay = gtk_overlay_new();
    app.drawing_area = gtk_drawing_area_new();
    gtk_widget_set_hexpand(app.drawing_area, TRUE);
    gtk_widget_set_vexpand(app.drawing_area, TRUE);
    gtk_widget_set_focusable(app.drawing_area, TRUE);
    gtk_overlay_set_child(GTK_OVERLAY(app.overlay), app.drawing_area);
    gtk_window_set_child(GTK_WINDOW(win), app.overlay);
    g_signal_connect(win, "destroy", G_CALLBACK(on_gtk_window_destroy), &app);
    gtk_window_present(GTK_WINDOW(win));
    pump_gtk(40);

    host_layout(&app);
    pump_gtk(20);

    /* 1. Verify Gen1 initial state and zero native views */
    assert(app.native_view_count == 0);
    assert(!host_has_native_views(&app.mirror));
    assert_status(&app, "GEN=1|C=0|D=", "initial-gen1");
    assert(app.native_input_count == 1);
    const LpLayoutNode *draft_n = find_node_by_dom_id(&app, "draft-input");
    const LpLayoutNode *inc_n = find_node_by_dom_id(&app, "inc-btn");
    assert(draft_n != NULL && inc_n != NULL);
    printf("PASS [HMR-1] Gen1 initialized (zero native views, 1 native GTK input, GEN=1|C=0|D=)\n");

    /* 2. Mutate state under Gen1: click +1 and edit draft input + set focus & selection */
    assert(host_send_press(&app, (uint32_t)inc_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=1|C=1|D=", "gen1-after-click");

    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL);
    assert(host_send_input(&app, (uint32_t)draft_n->id, "AdaSecretDraft"));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=1|C=1|D=AdaSecretDraft", "gen1-after-draft");

    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL);
    app.inter.focus_id = draft_n->id;
    app.edit_node_id = draft_n->id;
    app.edit_cursor = 9;
    app.edit_anchor = 3;
    app.edit_last_len = strlen("AdaSecretDraft");
    app.edit_cursor_init = true;
    HostNativeInputInst *draft_ni = host_native_input_find(&app, draft_n->id);
    assert(draft_ni && draft_ni->editor && !draft_ni->is_password);
    gtk_widget_grab_focus(draft_ni->editor);
    gtk_editable_select_region(GTK_EDITABLE(draft_ni->editor), 3, 9);
    pump_gtk(20);
    int sel_s = -1, sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(draft_ni->editor), &sel_s, &sel_e) == TRUE);
    assert(sel_s == 3 && sel_e == 9);
    printf("PASS [HMR-2] Gen1 mutated state to GEN=1|C=1|D=AdaSecretDraft with focus & selection (3..9)\n");

    /* 3. Incompatible candidate .lpdev.so MUST be refused while preserving Gen1 state, focus & selection */
    char err_buf[256] = {0};
    uint32_t reload_before = app.epoch.reload;
    bool bad_ok = host_admit_module(&app, bad_so, err_buf, sizeof(err_buf));
    assert(!bad_ok);
    assert(err_buf[0] != '\0');
    assert(!app.terminal);
    assert(app.epoch.reload == reload_before);
    assert_status(&app, "GEN=1|C=1|D=AdaSecretDraft", "after-incompatible-refusal");
    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL && app.inter.focus_id == draft_n->id);
    draft_ni = host_native_input_find(&app, draft_n->id);
    assert(draft_ni && draft_ni->editor);
    sel_s = -1; sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(draft_ni->editor), &sel_s, &sel_e) == TRUE);
    assert(sel_s == 3 && sel_e == 9);
    printf("PASS [HMR-3] incompatible compiled .lpdev.so refused (%s); Gen1 state/focus/selection preserved\n", err_buf);

    /* 4. Compatible Gen2 (+2 increment, same codec v1) MUST be admitted via real Lean checkpoint/restore */
    memset(err_buf, 0, sizeof(err_buf));
    bool gen2_ok = host_admit_module(&app, gen2_so, err_buf, sizeof(err_buf));
    if (!gen2_ok) {
        fprintf(stderr, "FATAL: compatible Gen2 HMR admission failed: %s\n", err_buf);
        abort();
    }
    pump_gtk(20);
    assert(!app.terminal);
    assert(app.epoch.reload == reload_before + 1u);
    assert_status(&app, "GEN=2|C=1|D=AdaSecretDraft", "after-gen2-restore");
    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL);
    assert(app.inter.focus_id == draft_n->id);
    assert(app.edit_cursor_init && app.edit_node_id == draft_n->id);
    assert(app.edit_cursor == 9 && app.edit_anchor == 3);
    draft_ni = host_native_input_find(&app, draft_n->id);
    assert(draft_ni && draft_ni->editor);
    assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(draft_ni->editor)), "AdaSecretDraft") == 0);
    sel_s = -1; sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(draft_ni->editor), &sel_s, &sel_e) == TRUE);
    assert(sel_s == 3 && sel_e == 9);
    printf("PASS [HMR-4] compatible compiled Gen2 .lpdev.so admitted (reload=%u); state GEN=2|C=1|D=AdaSecretDraft + focus + selection (3..9) retained\n",
           app.epoch.reload);

    /* 5. Click #inc-btn under Gen2: new compiled Lean logic increments by +2 (1 -> 3) */
    inc_n = find_node_by_dom_id(&app, "inc-btn");
    assert(inc_n != NULL);
    assert(host_send_press(&app, (uint32_t)inc_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=2|C=3|D=AdaSecretDraft", "gen2-after-plus2-click");

    /* 6. Edit #draft-input under Gen2 to prove continued post-HMR interactivity */
    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL);
    assert(host_send_input(&app, (uint32_t)draft_n->id, "AdaGen2"));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=2|C=3|D=AdaGen2", "gen2-after-edit");
    printf("PASS [HMR-5] Gen2 compiled +2 logic executed over restored state (C=1->3) and post-HMR draft edit succeeded\n");

    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(20);
    host_cleanup(&app);
    printf("ALL LINUX COMPILED-LEAN POSITIVE NO-NATIVE-VIEW HMR CHECKS PASSED\n");
    return 0;
}
