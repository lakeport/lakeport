/* Linux GTK4 + Headless HMR verification for:
 *   1. Mounted keyed <native-view> handoff across stylesheet-only HMR
 *      (host_admit_stylesheet) and module HMR (host_admit_module_styled):
 *      - Preserves exact GtkWidget* instance (create_widget called ONCE)
 *      - Rebinds node_id across numeric node ID shifts (14 -> 34 -> 64 -> 14)
 *      - Delivers updated NativeValue properties to update_widget
 *      - Updates GTK overlay margins and size_request on stylesheet & module HMR
 *      - Fails closed (preserving old generation + GtkWidget*, unloading rejected .so)
 *        when <native-view> is removed, changes viewType, has duplicate keys, or is unkeyed.
 *   2. Half-typed UTF-8/CJK/emoji input draft + caret/selection handoff:
 *      - Preserves live uncommitted single-line (GtkText) and multiline (GtkTextView)
 *        drafts + exact UTF-8 byte & GTK char selection ranges + focus across shifted IDs,
 *        synchronizing into committing candidates and preserving across noCommit candidates.
 *      - Active IME composition (GtkText preedit-changed + fallback ime_composing) STILL
 *        defers HMR without checkpointing or loading candidates until composition ends.
 *      - Fails closed (never dropping a single user character) when a draft-bearing input
 *        is removed, disabled, changes type (text -> password), changes multiline mode,
 *        or when a candidate overwrites the draft.
 *   3. Headless mode (--headless-png / dev_session) verification of both invariants.
 *   4. Zero leaks / zero UB under strict ASan + UBSan + LSan. */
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
#include <gtk/gtk.h>

#include "../lakeport_linux_host.c"

/* Builtin runtime stubs (unused once dynamic module is attached) */
uint32_t lp_open(void) { return 0; }
int32_t lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t b) { (void)h;(void)i;(void)p;(void)b; return LP_E_CONTRACT; }
int32_t lp_init(uint32_t h) { (void)h; return LP_E_CONTRACT; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; return LP_RETIRED; }
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }
int32_t lp_output_status(uint32_t h, uint32_t t) { (void)h;(void)t; return LP_E_STALE_TOKEN; }
uint32_t lp_in_cap(uint32_t h) { (void)h; return 0; }
uint32_t lp_public_cap(uint32_t h) { (void)h; return 0; }
uint32_t lp_held_cap(uint32_t h) { (void)h; return 0; }
uintptr_t lp_in_buf(uint32_t h) { (void)h; return 0; }
int32_t lp_dispatch(uint32_t h, uint32_t a, uint32_t b, uint32_t c) { (void)h;(void)a;(void)b;(void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t h) { (void)h; return 0; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h;(void)t; return 0; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h;(void)t; return 0; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h;(void)t; return 0; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h;(void)t; return 0; }
int32_t lp_dispose(uint32_t h) { (void)h; return LP_E_CONTRACT; }
int32_t lp_release(uint32_t h) { (void)h; return LP_E_CONTRACT; }

typedef struct {
  unsigned create_calls;
  unsigned update_calls;
  unsigned cairo_draws;
  GtkWidget *last_widget;
  char last_tag[64];
  char last_zoom[64];
} NativeViewStats;

static void extract_nv_props(const LpElementValue *props, NativeViewStats *st) {
  assert(props != NULL && props->kind == LP_ELEMENT_VECTOR);
  for (size_t i = 0; i < props->as.vector.count; i++) {
    const LpElementValue *kv = lp_element_value_at(props, i);
    LpElementString k = {0}, v = {0};
    if (!lp_element_value_string(lp_element_value_at(kv, 0), &k) || !k.data) continue;
    const LpElementValue *val_headed = lp_element_value_at(kv, 1);
    uint32_t tag = 0;
    if (lp_element_value_tag(lp_element_value_at(val_headed, 0), &tag) && tag == 3u &&
        lp_element_value_string(lp_element_value_at(val_headed, 1), &v) && v.data) {
      if (k.length == 3 && memcmp(k.data, "tag", 3) == 0) {
        snprintf(st->last_tag, sizeof(st->last_tag), "%.*s", (int)v.length, (const char *)v.data);
      } else if (k.length == 4 && memcmp(k.data, "zoom", 4) == 0) {
        snprintf(st->last_zoom, sizeof(st->last_zoom), "%.*s", (int)v.length, (const char *)v.data);
      }
    }
  }
}

static GtkWidget *test_nv_create(const LpElementValue *props, void *user_data) {
  NativeViewStats *st = (NativeViewStats *)user_data;
  st->create_calls++;
  extract_nv_props(props, st);
  GtkWidget *w = gtk_drawing_area_new();
  st->last_widget = w;
  return w;
}

static void test_nv_update(GtkWidget *widget, const LpElementValue *props, void *user_data) {
  NativeViewStats *st = (NativeViewStats *)user_data;
  assert(widget == st->last_widget);
  st->update_calls++;
  extract_nv_props(props, st);
}

static void test_nv_draw_cairo(cairo_t *cr, double width, double height,
                               const LpElementValue *props, void *user_data) {
  (void)cr; (void)width; (void)height;
  NativeViewStats *st = (NativeViewStats *)user_data;
  st->cairo_draws++;
  extract_nv_props(props, st);
}

static GtkWidget *other_nv_create(const LpElementValue *props, void *user_data) {
  (void)props; (void)user_data;
  return gtk_drawing_area_new();
}

static void pump_gtk(int iters) {
  for (int i = 0; i < iters; i++) {
    while (g_main_context_iteration(NULL, FALSE)) {}
  }
}

static const char *find_status_text(const HostApp *app) {
  for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
    const LpMirrorNode *n = app->mirror.buckets[i];
    if (n && n->kind == LP_NODE_TEXT && n->value && strncmp(n->value, "STATUS:", 7) == 0) {
      return n->value;
    }
  }
  return NULL;
}

static const LpMirrorNode *find_mirror_by_id_attr(const HostApp *app, const char *dom_id) {
  for (size_t i = 0; i < app->mirror.bucket_cap; i++) {
    const LpMirrorNode *n = app->mirror.buckets[i];
    if (!n || !n->element) continue;
    const char *id = lp_element_attr(n->element, "id");
    if (id && strcmp(id, dom_id) == 0) return n;
  }
  return NULL;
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

static void write_manifest(const char *manifest_path, uint32_t seq,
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

static LpNativeStylesheet *load_lpcss(const char *path) {
  size_t len = 0;
  uint8_t *bytes = read_entire_file(path, &len);
  assert(bytes != NULL);
  LpNativeError err = {0};
  LpNativeStylesheet *sheet = NULL;
  assert(lp_native_stylesheet_parse(bytes, len, &sheet, &err) == LP_NATIVE_READY);
  free(bytes);
  return sheet;
}

static void boot_app_with_module(HostApp *app, bool headless, const char *css_path, const char *mod_path) {
  memset(app, 0, sizeof(*app));
  app->cfg.headless = headless;
  app->cfg.width = 640;
  app->cfg.height = 480;
  app->cfg.anim_time_ms = -1.0;
  app->cfg.css_path = strdup(css_path);
  app->vp = (LpViewport){.width_px = 640.0f, .height_px = 480.0f, .density = 1.0f, .font_scale = 1.0f, .dark = false};
  app->inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
  app->pub_cap = 262144;
  app->held_cap = 65536;
  app->epoch = (LpEpoch){1, 1, 0};
  app->phase = LP_PHASE_IDLE;
  app->readiness = LP_READY_ACCEPT_EXTERNAL;
  lp_mirror_init(&app->mirror);

  const LpPangoFontConfig font_config = {true, NULL, 0};
  size_t missing_dirs = 0;
  assert(lp_measurer_create(1.0f, 1.0f, &font_config, &app->measurer, &missing_dirs) == LP_PANGO_READY);
  LpNativeHostCallbacks cbs = lp_measurer_pango_callbacks(app->measurer);
  LpNativeError err = {0};
  assert(lp_native_engine_create(&cbs, &app->engine, &err) == LP_NATIVE_READY);
  app->styles = load_lpcss(css_path);

  char mod_err[256] = {0};
  assert(lp_dev_module_load(mod_path, &dev_active_module, mod_err, sizeof(mod_err)));
  dev_active_module_loaded = true;
  dev_active_module_count = 1;
  app->runtime = dev_active_module.api;
  app->runtime_handle = app->runtime->open();
  assert(app->runtime_handle != 0);
  assert(app->runtime->reserve(app->runtime_handle, 65536, app->pub_cap, app->held_cap) == LP_OK);
  assert(app->runtime->init(app->runtime_handle) == LP_OK);
  assert(host_send_initialize(app) && !app->terminal);
}

static void run_headless_suite(const char *work_dir,
                               const char *css1_path, const char *css2_path,
                               const char *gen0_so, const char *gen1_so, const char *gen2_so,
                               const char *nv_removed_so, const char *nv_wrong_type_so,
                               const char *nv_dup_key_so, const char *nv_unkeyed_so,
                               const char *draft_removed_so, const char *draft_pw_so,
                               const char *draft_ml_so, const char *draft_overwrite_so) {
  (void)work_dir;
  NativeViewStats nv_stats = {0};
  lakeport_clear_registered_plugins();
  assert(lakeport_register_native_view("test-map-view", test_nv_create, test_nv_update, test_nv_draw_cairo, &nv_stats));
  assert(lakeport_register_native_view("other-chart-view", other_nv_create, NULL, NULL, NULL));

  HostApp app;
  boot_app_with_module(&app, true, css1_path, gen0_so);
  host_layout(&app);
  assert(!app.terminal && app.frame != NULL);
  assert(host_has_native_views(&app.mirror));

  /* 1. Headless stylesheet HMR with registered <native-view> succeeds and updates layout box */
  LpNativeStylesheet *styles2 = load_lpcss(css2_path);
  char err[256] = {0};
  const LpLayoutNode *nv_box1 = lp_native_frame_find(app.frame, 14);
  assert(nv_box1 != NULL && fabsf(nv_box1->width - 200.0f) < 0.5f && fabsf(nv_box1->height - 120.0f) < 0.5f);
  assert(host_admit_stylesheet(&app, styles2, err, sizeof(err)));
  lp_native_stylesheet_release(styles2);
  const LpLayoutNode *nv_box2 = lp_native_frame_find(app.frame, 14);
  assert(nv_box2 != NULL && fabsf(nv_box2->width - 310.0f) < 0.5f && fabsf(nv_box2->height - 175.0f) < 0.5f);

  /* 2. Headless half-typed UTF-8 draft + backward selection across shifted IDs (13 -> 63 -> 33) */
  const char *draft_utf8 = "Headless 東京 🚀 half-typed";
  /* "東京 🚀" starts after "Headless " (9 bytes) and spans 3+3+1+4 = 11 bytes -> offset 20 */
  app.inter.focus_id = 13;
  assert(host_send_input(&app, 13u, draft_utf8));
  app.edit_node_id = 13;
  app.edit_anchor = 20; /* backward selection: anchor > cursor */
  app.edit_cursor = 9;
  app.edit_last_len = strlen(draft_utf8);
  app.edit_cursor_init = true;

  /* Negative fail-closed checks on both <native-view> and draft invariants */
  const char *bad_mods[] = {
      nv_removed_so, nv_wrong_type_so, nv_dup_key_so, nv_unkeyed_so,
      draft_removed_so, draft_pw_so, draft_ml_so, draft_overwrite_so,
  };
  uint32_t orig_reload = app.epoch.reload;
  for (size_t i = 0; i < sizeof(bad_mods) / sizeof(bad_mods[0]); i++) {
    size_t prev_unloaded = dev_unloaded_module_count;
    err[0] = '\0';
    assert(!host_admit_module_styled(&app, bad_mods[i], app.styles, err, sizeof(err)));
    assert(app.epoch.reload == orig_reload);
    assert(dev_active_module_count == 1);
    if (bad_mods[i] != nv_unkeyed_so) {
      assert(dev_unloaded_module_count == prev_unloaded + 1);
    }
    const LpMirrorNode *still_in = lp_mirror_get(&app.mirror, 13u);
    assert(still_in && still_in->value && strcmp(still_in->value, draft_utf8) == 0);
    assert(app.edit_cursor == 9 && app.edit_anchor == 20);
  }

  /* Positive swap to committing Gen 2 (IDs 60..65) */
  assert(host_admit_module_styled(&app, gen2_so, app.styles, err, sizeof(err)));
  assert(app.inter.focus_id == 63);
  assert(app.edit_node_id == 63 && app.edit_cursor_init);
  assert(app.edit_cursor == 9 && app.edit_anchor == 20);
  const LpMirrorNode *in_g2 = lp_mirror_get(&app.mirror, 63u);
  assert(in_g2 && in_g2->value && strcmp(in_g2->value, draft_utf8) == 0);
  const char *st = find_status_text(&app);
  assert(st && strstr(st, "STATUS:gen2|C=1|D=Headless 東京 🚀 half-typed|N=") != NULL);

  /* Type further uncommitted edit via headless key handler / observe and swap to noCommit Gen 1 (IDs 30..35) */
  const char *draft2 = "Uncommitted across noCommit かな";
  assert(lp_mirror_observe_input(&app.mirror, 63u, app.generation,
                                 (const uint8_t *)draft2, strlen(draft2), err, sizeof(err)));
  app.edit_cursor = strlen(draft2);
  app.edit_anchor = strlen(draft2);
  app.edit_last_len = strlen(draft2);
  assert(host_admit_module_styled(&app, gen1_so, app.styles, err, sizeof(err)));
  assert(app.inter.focus_id == 33 && app.edit_node_id == 33);
  const LpMirrorNode *in_g1 = lp_mirror_get(&app.mirror, 33u);
  assert(in_g1 && in_g1->value && strcmp(in_g1->value, draft2) == 0);

  /* 60-reload headless soak with active <native-view> + half-typed UTF-8 draft + interleaved refusals
   * (executed under strict LSan detect_leaks=1 with zero suppressions!) */
  for (uint32_t i = 0; i < 60; i++) {
    if (i % 12 == 4) {
      assert(!host_admit_module_styled(&app, nv_removed_so, app.styles, err, sizeof(err)));
      assert(!host_admit_module_styled(&app, draft_pw_so, app.styles, err, sizeof(err)));
    }
    const char *next_mod = (i % 2 == 0) ? gen0_so : gen1_so;
    uint32_t exp_in = (i % 2 == 0) ? 13u : 33u;
    assert(host_admit_module_styled(&app, next_mod, app.styles, err, sizeof(err)));
    const LpMirrorNode *cur_in = lp_mirror_get(&app.mirror, exp_in);
    assert(cur_in && cur_in->value && strcmp(cur_in->value, draft2) == 0);
  }

  /* Also verify unkeyed live <native-view> refuses BEFORE checkpoint */
  host_cleanup(&app);
  assert(dev_active_module_count == 0);

  HostApp app_unkeyed;
  boot_app_with_module(&app_unkeyed, true, css1_path, nv_unkeyed_so);
  host_layout(&app_unkeyed);
  assert(!host_admit_module_styled(&app_unkeyed, gen0_so, app_unkeyed.styles, err, sizeof(err)));
  assert(!host_admit_stylesheet(&app_unkeyed, app_unkeyed.styles, err, sizeof(err)));
  host_cleanup(&app_unkeyed);
  lakeport_clear_registered_plugins();
  assert(dev_active_module_count == 0);
  printf("PASS [Headless] keyed <native-view> + half-typed UTF-8 draft/selection handoff, fail-closed checks, and 60-reload LSan soak\n");
}

static void run_gtk_interactive_suite(const char *work_dir,
                                      const char *css1_path, const char *css2_path,
                                      const char *gen0_so, const char *gen1_so, const char *gen2_so,
                                      const char *nv_removed_so, const char *nv_wrong_type_so,
                                      const char *nv_dup_key_so,
                                      const char *draft_removed_so, const char *draft_pw_so,
                                      const char *draft_ml_so, const char *draft_overwrite_so) {
  NativeViewStats nv_stats = {0};
  lakeport_clear_registered_plugins();
  assert(lakeport_register_native_view("test-map-view", test_nv_create, test_nv_update, test_nv_draw_cairo, &nv_stats));
  assert(lakeport_register_native_view("other-chart-view", other_nv_create, NULL, NULL, NULL));

  HostApp app;
  boot_app_with_module(&app, false, css1_path, gen0_so);

  GtkWidget *win = gtk_window_new();
  gtk_window_set_default_size(GTK_WINDOW(win), 640, 480);
  app.window = win;
  app.overlay = gtk_overlay_new();
  g_signal_connect(app.overlay, "get-child-position", G_CALLBACK(on_overlay_get_child_position), &app);
  app.drawing_area = gtk_drawing_area_new();
  gtk_widget_set_hexpand(app.drawing_area, TRUE);
  gtk_widget_set_vexpand(app.drawing_area, TRUE);
  gtk_widget_set_focusable(app.drawing_area, TRUE);
  gtk_overlay_set_child(GTK_OVERLAY(app.overlay), app.drawing_area);
  gtk_window_set_child(GTK_WINDOW(win), app.overlay);
  gtk_window_present(GTK_WINDOW(win));
  pump_gtk(30);

  host_layout(&app);
  pump_gtk(20);

  /* 1. Verify mounted <native-view> widget created ONCE with initial CSS geometry & props */
  assert(app.native_view_count == 1);
  assert(nv_stats.create_calls == 1);
  assert(nv_stats.update_calls == 0);
  assert(strcmp(nv_stats.last_tag, "gen0") == 0);
  assert(strcmp(nv_stats.last_zoom, "10") == 0);
  GtkWidget *orig_nv_widget = app.native_views[0].widget;
  assert(orig_nv_widget != NULL && app.native_views[0].node_id == 14);
  assert(gtk_widget_get_parent(orig_nv_widget) == app.overlay);
  int wReq = 0, hReq = 0;
  gtk_widget_get_size_request(orig_nv_widget, &wReq, &hReq);
  assert(wReq == 200 && hReq == 120);
  const LpLayoutNode *nv_ln1 = lp_native_frame_find(app.frame, 14);
  assert(nv_ln1 != NULL);
  float vx1 = 0.0f, vy1 = 0.0f;
  lp_styled_doc_viewport_origin(nv_ln1, &vx1, &vy1);
  int m_start_1 = gtk_widget_get_margin_start(orig_nv_widget);
  int m_top_1 = gtk_widget_get_margin_top(orig_nv_widget);
  assert(m_start_1 == (int)lroundf(vx1 + nv_ln1->pad_left));
  assert(m_top_1 == (int)lroundf(vy1 + nv_ln1->pad_top));

  /* 2. Stylesheet-only HMR (host_admit_stylesheet) preserves GtkWidget* and updates geometry! */
  LpNativeStylesheet *styles2 = load_lpcss(css2_path);
  char err[256] = {0};
  assert(host_admit_stylesheet(&app, styles2, err, sizeof(err)));
  lp_native_stylesheet_release(styles2);
  pump_gtk(15);
  assert(nv_stats.create_calls == 1);
  assert(app.native_view_count == 1 && app.native_views[0].widget == orig_nv_widget);
  gtk_widget_get_size_request(orig_nv_widget, &wReq, &hReq);
  assert(wReq == 310 && hReq == 175);
  const LpLayoutNode *nv_ln2 = lp_native_frame_find(app.frame, 14);
  assert(nv_ln2 != NULL);
  float vx2 = 0.0f, vy2 = 0.0f;
  lp_styled_doc_viewport_origin(nv_ln2, &vx2, &vy2);
  int m_start_2 = gtk_widget_get_margin_start(orig_nv_widget);
  int m_top_2 = gtk_widget_get_margin_top(orig_nv_widget);
  assert(m_start_2 == (int)lroundf(vx2 + nv_ln2->pad_left));
  assert(m_top_2 == (int)lroundf(vy2 + nv_ln2->pad_top));
  assert(m_start_2 - m_start_1 == 26 && m_top_2 - m_top_1 == 34);
  printf("PASS [GTK4-1] stylesheet HMR preserved mounted <native-view> GtkWidget* and updated geometry (200x120@%d,%d -> 310x175@%d,%d)\n",
         m_start_1, m_top_1, m_start_2, m_top_2);

  /* 3. Module HMR (Gen 0 -> Gen 1, shifting node IDs 10..15 -> 30..35) preserves GtkWidget* & updates props! */
  assert(host_admit_module_styled(&app, gen1_so, app.styles, err, sizeof(err)));
  pump_gtk(15);
  assert(nv_stats.create_calls == 1); /* NEVER recreated! */
  assert(nv_stats.update_calls == 1);
  assert(strcmp(nv_stats.last_tag, "gen1") == 0);
  assert(strcmp(nv_stats.last_zoom, "17") == 0);
  assert(app.native_view_count == 1);
  assert(app.native_views[0].node_id == 34);
  assert(app.native_views[0].widget == orig_nv_widget);
  assert(gtk_widget_get_parent(orig_nv_widget) == app.overlay);
  printf("PASS [GTK4-2] module HMR rebound <native-view> node_id (14 -> 34), preserved GtkWidget*, and updated typed props (zoom 10 -> 17)\n");

  /* 4. <native-view> fail-closed checks keep Gen 1 + live GtkWidget* untouched */
  const char *nv_bad[] = {nv_removed_so, nv_wrong_type_so, nv_dup_key_so};
  uint32_t rel_before = app.epoch.reload;
  for (size_t i = 0; i < 3; i++) {
    size_t unl = dev_unloaded_module_count;
    assert(!host_admit_module_styled(&app, nv_bad[i], app.styles, err, sizeof(err)));
    assert(app.epoch.reload == rel_before);
    assert(dev_unloaded_module_count == unl + 1);
    assert(nv_stats.create_calls == 1);
    assert(app.native_views[0].node_id == 34 && app.native_views[0].widget == orig_nv_widget);
  }
  printf("PASS [GTK4-3] <native-view> removal, viewType mismatch, and duplicate key all failed closed cleanly\n");

  /* 5. Enter half-typed UTF-8/CJK/emoji drafts into live GtkText (#draft-input, id=33) and GtkTextView (#notes-input, id=35) */
  HostNativeInputInst *draft_ni = host_native_input_find(&app, 33);
  HostNativeInputInst *notes_ni = host_native_input_find(&app, 35);
  assert(draft_ni && draft_ni->editor && GTK_IS_TEXT(draft_ni->editor));
  assert(notes_ni && notes_ni->editor && GTK_IS_TEXT_VIEW(notes_ni->editor));
  GtkWidget *orig_draft_editor = draft_ni->editor;
  GtkWidget *orig_notes_editor = notes_ni->editor;

  const char *live_draft = "GTK4 東京 🚀 half-typed";
  const char *live_notes = "Multiline かな\nSecond line";
  gtk_widget_grab_focus(orig_draft_editor);
  app.inter.focus_id = 33;
  pump_gtk(15);
  /* Typing into GtkText triggers on_native_text_changed -> host_send_input -> Gen1 returns NO_COMMIT! */
  gtk_editable_set_text(GTK_EDITABLE(orig_draft_editor), live_draft);

  GtkTextBuffer *notes_buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(orig_notes_editor));
  gtk_text_buffer_set_text(notes_buf, live_notes, -1);
  pump_gtk(15);

  /* Place caret at char 12 (after "かな") in notes, and select "東京 🚀" (5..9) in focused GtkText
   * (on X11, only one widget owns PRIMARY selection at a time). */
  GtkTextIter n_ins;
  gtk_text_buffer_get_iter_at_offset(notes_buf, &n_ins, 12);
  gtk_text_buffer_place_cursor(notes_buf, &n_ins);
  gtk_editable_select_region(GTK_EDITABLE(orig_draft_editor), 5, 9);
  int pre_s = -1, pre_e = -1;
  assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(orig_draft_editor), &pre_s, &pre_e) == TRUE);
  assert(pre_s == 5 && pre_e == 9);

  /* Verify Gen 1 did NOT commit the drafts into ElementProps (still uncommitted half-typed drafts!) */
  const char *st_before = find_status_text(&app);
  assert(st_before && strcmp(st_before, "STATUS:gen1|C=1|D=|N=") == 0);

  /* 6. Active IME preedit on GtkText STILL defers HMR while holding half-typed drafts + mounted <native-view>! */
  char manifest_path[PATH_MAX];
  snprintf(manifest_path, sizeof(manifest_path), "%s/gtk_current.json", work_dir);
  char *sha_g2 = sha256_file_hex(gen2_so);
  char *sha_css = sha256_file_hex(css2_path);
  app.cfg.dev_manifest = strdup(manifest_path);
  app.dev_sequence = 0;
  write_manifest(manifest_path, 1, gen2_so, sha_g2, css2_path, sha_css);

  g_signal_emit_by_name(orig_draft_editor, "preedit-changed", "に");
  assert(host_hmr_ime_active(&app));
  assert(!host_admit_module_styled(&app, gen2_so, app.styles, err, sizeof(err)));
  assert(strstr(err, "IME") != NULL);
  assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
  assert(app.dev_hmr_deferred == true && app.dev_sequence == 0);

  /* End IME composition -> poll admits Gen 2 (shifts IDs 30..35 -> 60..65 and commits drafts!) */
  g_signal_emit_by_name(orig_draft_editor, "preedit-changed", "");
  assert(!host_hmr_ime_active(&app));
  assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
  pump_gtk(20);
  assert(!app.terminal && app.dev_hmr_deferred == false && app.dev_sequence == 1);

  /* Verify <native-view>, GtkText, GtkTextView, drafts, focus, AND selections ALL survived! */
  assert(nv_stats.create_calls == 1);
  assert(app.native_views[0].node_id == 64 && app.native_views[0].widget == orig_nv_widget);
  assert(strcmp(nv_stats.last_zoom, "22") == 0);

  HostNativeInputInst *draft_ni2 = host_native_input_find(&app, 63);
  HostNativeInputInst *notes_ni2 = host_native_input_find(&app, 65);
  assert(draft_ni2 && draft_ni2->editor == orig_draft_editor);
  assert(notes_ni2 && notes_ni2->editor == orig_notes_editor);
  assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(orig_draft_editor)), live_draft) == 0);
  assert(app.inter.focus_id == 63);
  int sel_s = -1, sel_e = -1;
  assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(orig_draft_editor), &sel_s, &sel_e) == TRUE);
  assert(sel_s == 5 && sel_e == 9);

  GtkTextIter gs, ge, gi, gb;
  gtk_text_buffer_get_bounds(notes_buf, &gs, &ge);
  char *notes_after = gtk_text_buffer_get_text(notes_buf, &gs, &ge, FALSE);
  assert(notes_after && strcmp(notes_after, live_notes) == 0);
  g_free(notes_after);
  gtk_text_buffer_get_iter_at_mark(notes_buf, &gi, gtk_text_buffer_get_insert(notes_buf));
  gtk_text_buffer_get_iter_at_mark(notes_buf, &gb, gtk_text_buffer_get_selection_bound(notes_buf));
  assert(gtk_text_iter_get_offset(&gb) == 12 && gtk_text_iter_get_offset(&gi) == 12);

  const char *st_after = find_status_text(&app);
  assert(st_after && strcmp(st_after, "STATUS:gen2|C=2|D=GTK4 東京 🚀 half-typed|N=Multiline かな\nSecond line") == 0);

  /* Also verify non-collapsed GtkTextBuffer selection ("かな" 10..12) on focused GtkTextView across HMR! */
  gtk_widget_grab_focus(orig_notes_editor);
  app.inter.focus_id = 65;
  pump_gtk(10);
  assert(host_admit_module_styled(&app, gen0_so, app.styles, err, sizeof(err)));
  pump_gtk(10);
  gtk_text_buffer_set_text(notes_buf, live_notes, -1);
  pump_gtk(10);
  GtkTextIter sel_b, sel_i;
  gtk_text_buffer_get_iter_at_offset(notes_buf, &sel_b, 10);
  gtk_text_buffer_get_iter_at_offset(notes_buf, &sel_i, 12);
  gtk_text_buffer_select_range(notes_buf, &sel_i, &sel_b);
  assert(host_admit_module_styled(&app, gen1_so, app.styles, err, sizeof(err)));
  pump_gtk(10);
  gtk_text_buffer_get_iter_at_mark(notes_buf, &gi, gtk_text_buffer_get_insert(notes_buf));
  gtk_text_buffer_get_iter_at_mark(notes_buf, &gb, gtk_text_buffer_get_selection_bound(notes_buf));
  assert(gtk_text_iter_get_offset(&gb) == 10 && gtk_text_iter_get_offset(&gi) == 12);
  gtk_widget_grab_focus(orig_draft_editor);
  app.inter.focus_id = 33;
  pump_gtk(10);
  printf("PASS [GTK4-4] IME deferral + module HMR carried over both GtkText & GtkTextView UTF-8 drafts, selections, focus, and <native-view> across ID shifts\n");

  /* 7. Type new unmigrated draft on Gen 2 (bypassing commit by editing widget after swapping back to noCommit Gen 0),
   *    then verify fail-closed candidates NEVER drop user's GTK draft! */
  assert(host_admit_module_styled(&app, gen0_so, app.styles, err, sizeof(err)));
  pump_gtk(15);
  assert(find_mirror_by_id_attr(&app, "draft-input")->id == 13u);
  const char *precious = "Precious uncommitted GTK4 draft ✨";
  gtk_editable_set_text(GTK_EDITABLE(orig_draft_editor), precious);
  gtk_editable_select_region(GTK_EDITABLE(orig_draft_editor), 9, 20);
  pump_gtk(10);

  const char *draft_bad[] = {draft_removed_so, draft_pw_so, draft_ml_so, draft_overwrite_so};
  rel_before = app.epoch.reload;
  for (size_t i = 0; i < 4; i++) {
    assert(!host_admit_module_styled(&app, draft_bad[i], app.styles, err, sizeof(err)));
    assert(app.epoch.reload == rel_before);
    assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(orig_draft_editor)), precious) == 0);
    sel_s = -1; sel_e = -1;
    assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(orig_draft_editor), &sel_s, &sel_e) == TRUE);
    assert(sel_s == 9 && sel_e == 20);
    assert(app.native_views[0].widget == orig_nv_widget);
  }
  /* Follow with compatible Gen 1 (noCommit) -> carries over precious draft cleanly! */
  assert(host_admit_module_styled(&app, gen1_so, app.styles, err, sizeof(err)));
  pump_gtk(15);
  assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(orig_draft_editor)), precious) == 0);
  sel_s = -1; sel_e = -1;
  assert(gtk_editable_get_selection_bounds(GTK_EDITABLE(orig_draft_editor), &sel_s, &sel_e) == TRUE);
  assert(sel_s == 9 && sel_e == 20);
  assert(nv_stats.create_calls == 1 && app.native_views[0].widget == orig_nv_widget);
  printf("PASS [GTK4-5] all 4 incompatible input-draft candidates failed closed without losing text/selection, followed by clean Gen1 recovery\n");

  /* 8. 40-reload live GTK4 soak proving zero widget churn (create_calls == 1) and intact draft */
  for (uint32_t i = 0; i < 40; i++) {
    const char *next_mod = (i % 2 == 0) ? gen0_so : gen1_so;
    int64_t exp_nv = (i % 2 == 0) ? 14 : 34;
    assert(host_admit_module_styled(&app, next_mod, app.styles, err, sizeof(err)));
    assert(nv_stats.create_calls == 1);
    assert(app.native_view_count == 1 && app.native_views[0].node_id == exp_nv);
    assert(app.native_views[0].widget == orig_nv_widget);
    assert(strcmp(gtk_editable_get_text(GTK_EDITABLE(orig_draft_editor)), precious) == 0);
  }
  printf("PASS [GTK4-6] 40-reload GTK4 soak preserved exact <native-view> & GtkText widgets (create_calls=1) and user draft\n");

  g_free(sha_g2);
  g_free(sha_css);
  host_cleanup(&app);
  gtk_window_destroy(GTK_WINDOW(win));
  app.window = NULL;
  app.overlay = NULL;
  app.drawing_area = NULL;
  pump_gtk(20);
  lakeport_clear_registered_plugins();
  assert(dev_active_module_count == 0);
}

int main(int argc, char **argv) {
  assert(argc == 16);
  const char *suite_mode = argv[1];
  const char *work_dir = argv[2];
  const char *css1_path = argv[3];
  const char *css2_path = argv[4];
  const char *gen0_so = argv[5];
  const char *gen1_so = argv[6];
  const char *gen2_so = argv[7];
  const char *nv_removed_so = argv[8];
  const char *nv_wrong_type_so = argv[9];
  const char *nv_dup_key_so = argv[10];
  const char *nv_unkeyed_so = argv[11];
  const char *draft_removed_so = argv[12];
  const char *draft_pw_so = argv[13];
  const char *draft_ml_so = argv[14];
  const char *draft_overwrite_so = argv[15];

  if (strcmp(suite_mode, "--headless-only") == 0) {
    run_headless_suite(work_dir, css1_path, css2_path,
                       gen0_so, gen1_so, gen2_so,
                       nv_removed_so, nv_wrong_type_so, nv_dup_key_so, nv_unkeyed_so,
                       draft_removed_so, draft_pw_so, draft_ml_so, draft_overwrite_so);
    printf("ALL HEADLESS LINUX HMR NATIVE-VIEW & DRAFT HANDOFF TESTS PASSED\n");
    return 0;
  }

  assert(strcmp(suite_mode, "--gtk-only") == 0);
  if (!gtk_init_check()) {
    fprintf(stderr, "FATAL: gtk_init_check() failed (run under Xvfb / Wayland display to verify real GtkOverlay widgets)\n");
    return 2;
  }

  run_gtk_interactive_suite(work_dir, css1_path, css2_path,
                            gen0_so, gen1_so, gen2_so,
                            nv_removed_so, nv_wrong_type_so, nv_dup_key_so,
                            draft_removed_so, draft_pw_so, draft_ml_so, draft_overwrite_so);

  printf("ALL GTK4 INTERACTIVE LINUX HMR NATIVE-VIEW & DRAFT HANDOFF TESTS PASSED\n");
  return 0;
}
