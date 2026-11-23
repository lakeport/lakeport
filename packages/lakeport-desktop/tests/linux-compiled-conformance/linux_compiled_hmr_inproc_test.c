#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#define LP_NATIVE_DEV 1

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct HostApp;
static unsigned g_timer_effect_fires = 0;
static bool track_effect_resp(struct HostApp *a, uint64_t kind, uint64_t req_id,
                              uint64_t status, const char *payload, size_t len);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK track_effect_resp
#include "../../linux/lakeport_linux_host.c"

static bool track_effect_resp(struct HostApp *a, uint64_t kind, uint64_t req_id,
                              uint64_t status, const char *payload, size_t len) {
    (void)a; (void)req_id; (void)status; (void)payload; (void)len;
    if (kind == 4u) g_timer_effect_fires++;
    return true;
}

static unsigned g_hmr_save_calls = 0;
static int32_t (*g_real_hmr_save)(uint32_t) = NULL;
static int32_t counting_hmr_save(uint32_t handle) {
    g_hmr_save_calls++;
    return g_real_hmr_save(handle);
}

static void pump_gtk(int max_iters) {
    GMainContext *ctx = g_main_context_default();
    for (int i = 0; i < max_iters; i++) {
        if (!g_main_context_iteration(ctx, FALSE)) break;
    }
}

static char *sha256_file_hex(const char *path) {
    size_t len = 0;
    uint8_t *bytes = read_entire_file(path, &len);
    assert(bytes != NULL);
    char *hex = g_compute_checksum_for_data(G_CHECKSUM_SHA256, bytes, len);
    free(bytes);
    assert(hex != NULL);
    return hex;
}

static void write_module_manifest(const char *manifest_path, uint32_t seq,
                                  const char *mod_path, const char *mod_sha,
                                  const char *css_path, const char *css_sha) {
    FILE *f = fopen(manifest_path, "wb");
    assert(f != NULL);
    fprintf(f,
            "{\"schema\":\"lakeport.dev-native-generation/1\","
            "\"platform\":\"linux\",\"kind\":\"module\",\"sequence\":%u,"
            "\"module\":\"%s\",\"moduleSha256\":\"%s\","
            "\"styles\":\"%s\",\"stylesSha256\":\"%s\"}\n",
            seq, mod_path, mod_sha, css_path, css_sha);
    fclose(f);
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
    app->cfg.height = 520;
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
        .height_px = 520.0f,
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
    if (argc < 6) {
        fprintf(stderr, "usage: %s <bundle.lpcss> <bad.lpdev.so> <gen2.lpdev.so> <gen3.lpdev.so> <manifest_dir>\n", argv[0]);
        return 2;
    }
    const char *css_path = argv[1];
    const char *bad_so = argv[2];
    const char *gen2_so = argv[3];
    const char *gen3_so = argv[4];
    const char *manifest_dir = argv[5];

    gtk_init();

    HostApp app;
    assert(init_hmr_app(&app, css_path));

    GtkWidget *win = gtk_window_new();
    gtk_window_set_default_size(GTK_WINDOW(win), 480, 520);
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

    /* 1. Verify Gen1 initial state, zero native views, and all 3 native input widget classes */
    assert(app.native_view_count == 0);
    assert(!host_has_native_views(&app.mirror));
    assert_status(&app, "GEN=1|C=0|D=", "initial-gen1");
    assert(app.native_input_count == 3);
    const LpLayoutNode *draft_n = find_node_by_dom_id(&app, "draft-input");
    const LpLayoutNode *notes_n = find_node_by_dom_id(&app, "notes-input");
    const LpLayoutNode *secret_n = find_node_by_dom_id(&app, "secret-input");
    const LpLayoutNode *inc_n = find_node_by_dom_id(&app, "inc-btn");
    const LpLayoutNode *toggle_n = find_node_by_dom_id(&app, "toggle-secret-btn");
    assert(draft_n && notes_n && secret_n && inc_n && toggle_n);

    HostNativeInputInst *draft_ni = host_native_input_find(&app, draft_n->id);
    HostNativeInputInst *notes_ni = host_native_input_find(&app, notes_n->id);
    HostNativeInputInst *secret_ni = host_native_input_find(&app, secret_n->id);
    assert(draft_ni && draft_ni->editor && GTK_IS_TEXT(draft_ni->editor));
    assert(notes_ni && notes_ni->editor && GTK_IS_TEXT_VIEW(notes_ni->editor));
    assert(secret_ni && secret_ni->editor && LP_IS_PASSWORD_SURFACE(secret_ni->editor));
    printf("PASS [HMR-1] Gen1 initialized (zero native views, 3 native inputs: GtkText + GtkTextView + LpPasswordSurface, GEN=1|C=0|D=)\n");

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
    draft_ni = host_native_input_find(&app, draft_n->id);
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

    /* 4. Native IME composition admission guard with ACTUAL compiled Lean candidates (synthetic GTK signals + password preedit + fallback; distinct from physical IBus/Fcitx) */
    LpDevRuntimeApi gen1_counting_api = *host_api(&app);
    g_real_hmr_save = gen1_counting_api.hmr_save;
    assert(g_real_hmr_save != NULL);
    gen1_counting_api.hmr_save = counting_hmr_save;
    app.runtime = &gen1_counting_api;
    g_hmr_save_calls = 0;

    size_t unloaded_before = dev_unloaded_module_count;
    assert(dev_active_module_count == 0);
    assert(host_schedule_work_timer(&app, 9001u, 400u));
    assert(app.work_timers != NULL);

    char manifest_path[PATH_MAX];
    snprintf(manifest_path, sizeof(manifest_path), "%s/current.json", manifest_dir);
    char *sha_css = sha256_file_hex(css_path);
    char *sha_gen2 = sha256_file_hex(gen2_so);
    char *sha_gen3 = sha256_file_hex(gen3_so);
    app.cfg.dev_manifest = strdup(manifest_path);
    app.dev_sequence = 0;

    /* 4a. Publish seq=1 -> compiled gen2.lpdev.so while synthetic GtkText preedit is active */
    write_module_manifest(manifest_path, 1, gen2_so, sha_gen2, css_path, sha_css);
    draft_ni = host_native_input_find(&app, draft_n->id);
    notes_n = find_node_by_dom_id(&app, "notes-input");
    secret_n = find_node_by_dom_id(&app, "secret-input");
    notes_ni = host_native_input_find(&app, notes_n->id);
    secret_ni = host_native_input_find(&app, secret_n->id);
    assert(draft_ni && notes_ni && secret_ni);

    g_signal_emit_by_name(draft_ni->editor, "preedit-changed", "日本");
    assert(g_object_get_data(G_OBJECT(draft_ni->editor), "lp-native-ime-active") == GINT_TO_POINTER(1));
    assert(host_hmr_ime_active(&app));

    /* Direct module & stylesheet admission MUST refuse without checkpoint, candidate load, or effect cancellation */
    memset(err_buf, 0, sizeof(err_buf));
    assert(!host_admit_module(&app, gen2_so, err_buf, sizeof(err_buf)));
    assert(strstr(err_buf, "IME") != NULL);
    memset(err_buf, 0, sizeof(err_buf));
    assert(!host_admit_stylesheet(&app, app.styles, err_buf, sizeof(err_buf)));
    assert(strstr(err_buf, "IME") != NULL);

    /* Manifest poll MUST defer without consuming seq=1, checkpointing, loading, or cancelling timers */
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    assert(app.dev_hmr_deferred == true);
    assert(app.dev_sequence == 0);
    assert(g_hmr_save_calls == 0);
    assert(dev_active_module_count == 0);
    assert(dev_unloaded_module_count == unloaded_before);
    assert(app.work_timers != NULL);
    assert(app.epoch.reload == reload_before);
    assert_status(&app, "GEN=1|C=1|D=AdaSecretDraft", "deferred-gtktext-preedit");
    sel_s = -1; sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(draft_ni->editor), &sel_s, &sel_e) == TRUE);
    assert(sel_s == 3 && sel_e == 9);

    /* 4b. Simultaneous GtkTextView + LpPasswordSurface + fallback canvas preedit, while seq=2 (gen3.lpdev.so) supersedes seq=1 (gen2.lpdev.so) */
    g_signal_emit_by_name(notes_ni->editor, "preedit-changed", "かな");
    LP_PASSWORD_SURFACE(secret_ni->editor)->preedit_chars = 2u;
    app.ime_composing = true;
    app.ime_preedit = strdup("fallback");
    write_module_manifest(manifest_path, 2, gen3_so, sha_gen3, css_path, sha_css);

    /* Clearing editors one-by-one MUST keep deferral active until ALL editors + fallback clear */
    g_signal_emit_by_name(draft_ni->editor, "preedit-changed", "");
    assert(host_hmr_ime_active(&app));
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    assert(app.dev_sequence == 0 && g_hmr_save_calls == 0 && app.work_timers != NULL);

    g_signal_emit_by_name(notes_ni->editor, "preedit-changed", "");
    assert(host_hmr_ime_active(&app));
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    assert(app.dev_sequence == 0 && g_hmr_save_calls == 0 && app.work_timers != NULL);

    LP_PASSWORD_SURFACE(secret_ni->editor)->preedit_chars = 0u;
    assert(host_hmr_ime_active(&app));
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    assert(app.dev_sequence == 0 && g_hmr_save_calls == 0 && app.work_timers != NULL);

    /* Verify signal callbacks did NOT reenter HMR; clear final fallback composition and let polling resume */
    host_im_clear_preedit(&app);
    assert(!host_hmr_ime_active(&app));
    assert(app.dev_sequence == 0 && app.epoch.reload == reload_before && g_hmr_save_calls == 0);

    /* Existing polling resumes -> MUST apply ONLY newest candidate gen3.lpdev.so (skipping superseded gen2.lpdev.so) */
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    pump_gtk(20);
    assert(!app.terminal);
    assert(app.dev_hmr_deferred == false);
    assert(app.dev_sequence == 2);
    assert(g_hmr_save_calls == 1);
    assert(dev_active_module_count == 1);
    assert(dev_unloaded_module_count == unloaded_before); /* gen2 was NEVER loaded */
    assert(app.work_timers == NULL); /* old-generation timer cancelled cleanly on cutover */
    assert(app.epoch.reload == reload_before + 1u);
    assert_status(&app, "GEN=3|C=1|D=AdaSecretDraft", "after-deferred-newest-gen3-restore");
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
    printf("PASS [HMR-4] native composition (synthetic GtkText/GtkTextView/password/fallback) deferred seq=1..2 with 0 checkpoints/0 loads/0 timer cancels, then poll admitted ONLY newest compiled Gen3 (reload=%u, state=GEN=3|C=1|D=AdaSecretDraft, selection=3..9)\n",
           app.epoch.reload);

    /* 5. Prove state transitions on restored Gen3 (+5 click, draft edit) */
    inc_n = find_node_by_dom_id(&app, "inc-btn");
    assert(inc_n != NULL);
    assert(host_send_press(&app, (uint32_t)inc_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=3|C=6|D=AdaSecretDraft", "gen3-after-plus5-click");

    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(draft_n != NULL);
    assert(host_send_input(&app, (uint32_t)draft_n->id, "AdaGen3"));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=3|C=6|D=AdaGen3", "gen3-after-edit");
    printf("PASS [HMR-5] Gen3 compiled +5 logic executed over restored state (C=1->6) and post-HMR draft edit succeeded (D=AdaGen3)\n");

    /* 6. Cancel/focus-out clearing on GtkTextView admits seq=3 compiled Gen2 (+2 logic), plus removed-slot clearing */
    notes_n = find_node_by_dom_id(&app, "notes-input");
    draft_n = find_node_by_dom_id(&app, "draft-input");
    assert(notes_n && draft_n);
    notes_ni = host_native_input_find(&app, notes_n->id);
    draft_ni = host_native_input_find(&app, draft_n->id);
    assert(notes_ni && draft_ni);

    gtk_widget_grab_focus(notes_ni->editor);
    pump_gtk(20);
    g_signal_emit_by_name(notes_ni->editor, "preedit-changed", "取消");
    assert(host_hmr_ime_active(&app));
    write_module_manifest(manifest_path, 3, gen2_so, sha_gen2, css_path, sha_css);
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    assert(app.dev_hmr_deferred == true && app.dev_sequence == 2 && app.epoch.reload == reload_before + 1u);

    /* Focus-out clears native IME flag without requiring preedit-changed(""); polling admits Gen2 */
    gtk_widget_grab_focus(draft_ni->editor);
    pump_gtk(20);
    assert(!host_hmr_ime_active(&app));
    assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
    pump_gtk(20);
    assert(!app.terminal && app.dev_sequence == 3 && app.epoch.reload == reload_before + 2u);
    assert_status(&app, "GEN=2|C=6|D=AdaGen3", "after-cancel-focus-out-gen2-restore");

    inc_n = find_node_by_dom_id(&app, "inc-btn");
    assert(inc_n != NULL);
    assert(host_send_press(&app, (uint32_t)inc_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(15);
    assert_status(&app, "GEN=2|C=8|D=AdaGen3", "gen2-after-plus2-click");

    /* Unmounting a composing password slot via real Lean state update clears deferral and unblocks stylesheet admission */
    secret_n = find_node_by_dom_id(&app, "secret-input");
    assert(secret_n != NULL);
    secret_ni = host_native_input_find(&app, secret_n->id);
    assert(secret_ni && LP_IS_PASSWORD_SURFACE(secret_ni->editor));
    LP_PASSWORD_SURFACE(secret_ni->editor)->preedit_chars = 3u;
    assert(host_hmr_ime_active(&app));
    memset(err_buf, 0, sizeof(err_buf));
    assert(!host_admit_stylesheet(&app, app.styles, err_buf, sizeof(err_buf)));
    assert(strstr(err_buf, "IME") != NULL);

    toggle_n = find_node_by_dom_id(&app, "toggle-secret-btn");
    assert(toggle_n != NULL);
    assert(host_send_press(&app, (uint32_t)toggle_n->id));
    host_process_queued_work(&app, false);
    host_layout(&app);
    pump_gtk(20);
    assert(find_node_by_dom_id(&app, "secret-input") == NULL);
    assert(find_node_by_dom_id(&app, "secret-hidden") != NULL);
    assert(!host_hmr_ime_active(&app));
    memset(err_buf, 0, sizeof(err_buf));
    assert(host_admit_stylesheet(&app, app.styles, err_buf, sizeof(err_buf)));
    assert(g_timer_effect_fires == 0);
    printf("PASS [HMR-6] GtkTextView focus-out cleared deferral and admitted compiled Gen2 (+2: C=6->8), removed password slot cleared deferral and unblocked direct stylesheet admission (synthetic signals only; not physical IBus/Fcitx)\n");

    g_free(sha_css);
    g_free(sha_gen2);
    g_free(sha_gen3);
    gtk_window_destroy(GTK_WINDOW(win));
    pump_gtk(20);
    host_cleanup(&app);
    assert(dev_active_module_count == 0);
    printf("ALL LINUX COMPILED-LEAN POSITIVE NO-NATIVE-VIEW HMR & NATIVE COMPOSITION CHECKS PASSED\n");
    return 0;
}
