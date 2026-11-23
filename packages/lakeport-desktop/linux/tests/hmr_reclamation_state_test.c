/* Linux Native HMR verification:
 *  1. 120 consecutive .so generation swaps + interleaved failed candidates:
 *     - dlclose reclamation keeps dev_active_module_count == 1 (no 64 ceiling)
 *     - /proc/self/maps shared-object mapping count stays flat (delta == 0)
 *     - VmRSS stays flat across 120 reloads
 *  2. Interactive state preservation across numeric node ID shifts:
 *     - focus_id remapped via stable element `id` attribute
 *     - edit_node_id + edit_cursor + edit_anchor preserved & clamped cleanly
 *     - multi-container scroll offsets (scroll-a, scroll-b) preserved; stale pruned
 *     - checkpoint payload counter preserved via hmr_save/hmr_restore
 *  3. IME composition deferral:
 *     - direct host_admit_module_styled deferred while ime_composing / ime_preedit active
 *     - host_dev_poll sets dev_hmr_deferred without consuming sequence
 *     - host_im_clear_preedit + host_hmr_resume_if_deferred applies pending swap
 *  4. Safe effect reconciliation:
 *     - active HostWorkTimer from generation N is cancelled cleanly on reload to N+1
 *     - GLib main loop ticks prove superseded-generation timer callback NEVER fires
 *  5. Clean shutdown under strict ASan + UBSan + LSan (zero suppressions). */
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
#include <unistd.h>
#include <glib.h>

struct HostApp;
static unsigned g_timer_effect_fires = 0;
static bool track_effect_resp(struct HostApp *a, uint64_t kind, uint64_t req_id,
                              uint64_t status, const char *payload, size_t len);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK track_effect_resp
#include "../lakeport_linux_host.c"

static bool track_effect_resp(struct HostApp *a, uint64_t kind, uint64_t req_id,
                              uint64_t status, const char *payload, size_t len) {
  (void)a; (void)req_id; (void)status; (void)payload; (void)len;
  if (kind == 4u) g_timer_effect_fires++;
  return true;
}

/* Builtin runtime stubs (unused once we attach initial dynamic module) */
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

static size_t count_hmr_mappings(const char *needle) {
  FILE *f = fopen("/proc/self/maps", "r");
  if (!f) return 0;
  char line[1024];
  size_t count = 0;
  while (fgets(line, sizeof(line), f)) {
    if (strstr(line, needle)) count++;
  }
  fclose(f);
  return count;
}

static long read_vm_rss_kb(void) {
  FILE *f = fopen("/proc/self/status", "r");
  if (!f) return -1;
  char line[256];
  long kb = -1;
  while (fgets(line, sizeof(line), f)) {
    if (strncmp(line, "VmRSS:", 6) == 0) {
      sscanf(line + 6, "%ld", &kb);
      break;
    }
  }
  fclose(f);
  return kb;
}

static LpScrollState *find_scroll(HostApp *app, int64_t node_id) {
  for (size_t i = 0; i < app->input_scroll_count; i++) {
    if (app->input_scrolls[i].node_id == node_id) return &app->input_scrolls[i];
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

int main(int argc, char **argv) {
  assert(argc == 5);
  const char *gen_a_path = argv[1];
  const char *gen_b_path = argv[2];
  const char *gen_bad_path = argv[3];
  const char *work_dir = argv[4];

  char css_path[PATH_MAX];
  snprintf(css_path, sizeof(css_path), "%s/bundle.lpcss", work_dir);
  size_t css_len = 0;
  uint8_t *css_bytes = read_entire_file(css_path, &css_len);
  assert(css_bytes != NULL);

  HostApp app = {0};
  app.cfg.headless = true;
  app.cfg.width = 640;
  app.cfg.height = 480;
  app.cfg.css_path = strdup(css_path);
  app.vp = (LpViewport){.width_px = 640.0f, .height_px = 480.0f, .density = 1.0f, .font_scale = 1.0f, .dark = false};
  app.inter = (LpInteractionState){-1, -1, -1, -1, -1, NULL, 0, 0};
  app.pub_cap = 262144;
  app.held_cap = 65536;
  app.epoch = (LpEpoch){1, 1, 0};
  app.next_seq = 0;
  app.phase = LP_PHASE_IDLE;
  app.readiness = LP_READY_ACCEPT_EXTERNAL;
  lp_mirror_init(&app.mirror);

  /* Real Pango text measurer + style engine (also exercises strict LSan Fontconfig lifecycle) */
  const LpPangoFontConfig font_config = {true, NULL, 0};
  size_t missing_dirs = 0;
  assert(lp_measurer_create(1.0f, 1.0f, &font_config, &app.measurer, &missing_dirs) == LP_PANGO_READY);
  assert(app.measurer != NULL);
  LpNativeHostCallbacks cbs = lp_measurer_pango_callbacks(app.measurer);
  LpNativeError err = {0};
  assert(lp_native_engine_create(&cbs, &app.engine, &err) == LP_NATIVE_READY);
  assert(lp_native_stylesheet_parse(css_bytes, css_len, &app.styles, &err) == LP_NATIVE_READY);
  free(css_bytes);

  /* Boot initial generation A via lp_dev_module_load */
  char mod_err[256] = {0};
  assert(lp_dev_module_load(gen_a_path, &dev_active_module, mod_err, sizeof(mod_err)));
  dev_active_module_loaded = true;
  dev_active_module_count = 1;
  app.runtime = dev_active_module.api;
  app.runtime_handle = app.runtime->open();
  assert(app.runtime_handle != 0);
  assert(app.runtime->reserve(app.runtime_handle, 65536, app.pub_cap, app.held_cap) == LP_OK);
  assert(app.runtime->init(app.runtime_handle) == LP_OK);
  if (!host_send_initialize(&app) || app.terminal) {
    fprintf(stderr, "init failed: terminal=%d msg='%s'\n", app.terminal, app.terminal_msg);
    abort();
  }
  host_layout(&app);
  assert(!app.terminal && app.frame != NULL);

  /* Verify initial Gen A node IDs (10..13) */
  assert(lp_mirror_get(&app.mirror, 11) != NULL); /* scroll-a */
  assert(lp_mirror_get(&app.mirror, 12) != NULL); /* scroll-b */
  assert(lp_mirror_get(&app.mirror, 13) != NULL); /* name-input */

  /* Set interactive state: focus + caret/selection + two scroll containers + stale scroll */
  app.inter.focus_id = 13;
  app.inter.hover_id = 11;
  app.edit_node_id = 13;
  app.edit_cursor = 14; /* end of "Hello Lakeport" (len 14); Gen B has "Hello World" (len 11) */
  app.edit_anchor = 6;
  app.edit_last_len = 14;
  app.edit_cursor_init = true;
  assert(host_set_scroll(&app, 11, 12.5f, 240.0f));
  assert(host_set_scroll(&app, 12, 0.0f, 99.5f));
  assert(host_set_scroll(&app, 9999, 5.0f, 5.0f)); /* nonexistent node: must prune */

  /* Schedule an active timer on Generation A before reloading */
  assert(host_schedule_work_timer(&app, 777u, 25u));
  assert(app.work_timers != NULL);

  /* --- Test 1: IME composition deferral on direct admit (module + stylesheet) & poll --- */
  app.ime_composing = true;
  app.ime_preedit = strdup("\xe3\x81\xab\xe3\x81\xbb\xe3\x82\x93");
  assert(!host_admit_module_styled(&app, gen_b_path, app.styles, mod_err, sizeof(mod_err)));
  assert(strstr(mod_err, "IME") != NULL);
  mod_err[0] = '\0';
  assert(!host_admit_stylesheet(&app, app.styles, mod_err, sizeof(mod_err)));
  assert(strstr(mod_err, "IME") != NULL);
  assert(app.epoch.reload == 0);
  assert(app.work_timers != NULL); /* old generation still untouched! */

  /* Test manifest poll deferral + automatic resumption on IME end */
  char manifest_path[PATH_MAX];
  snprintf(manifest_path, sizeof(manifest_path), "%s/current.json", work_dir);
  char *sha_b = sha256_file_hex(gen_b_path);
  char *sha_css = sha256_file_hex(css_path);
  app.cfg.dev_manifest = strdup(manifest_path);
  app.dev_sequence = 0;
  write_manifest(manifest_path, 1, gen_b_path, sha_b, css_path, sha_css);
  assert(host_dev_poll(&app) == G_SOURCE_CONTINUE);
  assert(app.dev_hmr_deferred == true);
  assert(app.dev_sequence == 0); /* sequence NOT consumed while deferred */
  assert(app.epoch.reload == 0);

  /* End IME composition -> deferred HMR applies immediately! */
  host_im_clear_preedit(&app);
  host_hmr_resume_if_deferred(&app);
  assert(app.dev_hmr_deferred == false);
  assert(app.dev_sequence == 1);
  assert(app.epoch.reload == 1);
  assert(dev_active_module_count == 1);

  /* --- Test 2: Verify interactive state preserved across ID shift (10..13 -> 20..23) --- */
  assert(app.inter.focus_id == 23); /* name-input remapped 13 -> 23 */
  assert(app.inter.hover_id == 21); /* scroll-a remapped 11 -> 21 */
  assert(app.edit_cursor_init == true);
  assert(app.edit_node_id == 23);
  assert(app.edit_anchor == 6);
  assert(app.edit_cursor == 11); /* clamped cleanly to "Hello World" length 11 */
  assert(app.input_scroll_count == 2); /* stale 9999 pruned */
  LpScrollState *sa = find_scroll(&app, 21);
  LpScrollState *sb = find_scroll(&app, 22);
  assert(sa != NULL && fabsf(sa->scroll_x - 12.5f) < 1e-4f && fabsf(sa->scroll_y - 240.0f) < 1e-4f);
  assert(sb != NULL && fabsf(sb->scroll_x - 0.0f) < 1e-4f && fabsf(sb->scroll_y - 99.5f) < 1e-4f);

  /* --- Test 3: Verify superseded generation A timer was cancelled and NEVER fires --- */
  assert(app.work_timers == NULL);
  g_usleep(45000);
  while (g_main_context_iteration(NULL, FALSE)) {}
  assert(g_timer_effect_fires == 0);

  /* --- Test 4: 120 consecutive HMR reloads + interleaved failed candidates --- */
  size_t maps_at_20 = 0;
  long rss_at_20 = 0;
  for (uint32_t i = 0; i < 120; i++) {
    /* Interleave a bad candidate every 15 reloads; must refuse & dlclose cleanly */
    if (i % 15 == 5) {
      uint32_t prev_reload = app.epoch.reload;
      size_t prev_unloaded = dev_unloaded_module_count;
      assert(!host_admit_module_styled(&app, gen_bad_path, app.styles, mod_err, sizeof(mod_err)));
      assert(app.epoch.reload == prev_reload);
      assert(dev_active_module_count == 1);
      assert(dev_unloaded_module_count == prev_unloaded + 1);
    }
    /* Schedule a timer every 10 reloads to confirm effect cancellation scales */
    if (i % 10 == 0) {
      assert(host_schedule_work_timer(&app, 1000u + i, 50u));
    }
    const char *target = (i % 2 == 0) ? gen_a_path : gen_b_path;
    assert(host_admit_module_styled(&app, target, app.styles, mod_err, sizeof(mod_err)));
    assert(dev_active_module_count == 1);
    assert(app.work_timers == NULL);
    /* Verify focus & scroll survive EVERY single reload */
    int64_t expected_input = (i % 2 == 0) ? 13 : 23;
    int64_t expected_sa = (i % 2 == 0) ? 11 : 21;
    assert(app.inter.focus_id == expected_input);
    assert(app.edit_node_id == expected_input);
    LpScrollState *cur_sa = find_scroll(&app, expected_sa);
    assert(cur_sa != NULL && fabsf(cur_sa->scroll_y - 240.0f) < 1e-4f);

    if (i == 20) {
      maps_at_20 = count_hmr_mappings("libhmr_gen_");
      rss_at_20 = read_vm_rss_kb();
    }
  }

  size_t maps_at_120 = count_hmr_mappings("libhmr_gen_");
  long rss_at_120 = read_vm_rss_kb();
  assert(maps_at_120 == maps_at_20);
  assert(dev_active_module_count == 1);
  assert(dev_unloaded_module_count >= 120);
#if !defined(__SANITIZE_ADDRESS__)
  /* Non-ASan allocator RSS stays flat (< 4 MiB across 100 reloads, typically ~200 KiB).
   * Under ASan, the intentional quarantine ring buffer holds freed blocks for UAF detection,
   * while strict LeakSanitizer (detect_leaks=1:abort_on_error=1) proves 0-byte leaks at exit. */
  if (rss_at_20 > 0 && rss_at_120 > 0) {
    assert(rss_at_120 - rss_at_20 < 4096);
  }
#endif

  /* Drain GLib context and confirm zero stale timers ever fired across 120 reloads */
  g_usleep(60000);
  while (g_main_context_iteration(NULL, FALSE)) {}
  assert(g_timer_effect_fires == 0);

  printf("PASS linux-hmr-soak: reloads=%u active_modules=%zu unloaded=%zu maps@20=%zu maps@120=%zu rss@20=%ldKB rss@120=%ldKB stale_timers=%u\n",
         app.epoch.reload, dev_active_module_count, dev_unloaded_module_count,
         maps_at_20, maps_at_120, rss_at_20, rss_at_120, g_timer_effect_fires);

  g_free(sha_b);
  g_free(sha_css);
  host_cleanup(&app);
  assert(dev_active_module_count == 0);
  return 0;
}
