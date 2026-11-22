/*
 * Linux Native C Runtime Verification Harness for all 4 P0/P1 Lakeport Plugins:
 *   1. dev.lakeport.transport (transport_http.c, transport_pull.c, transport_transfer_v2.c)
 *   2. dev.lakeport.storage (storage_linux.c — live libsqlite3.so WAL/tx/rollback/migrations + libsecret probe)
 *   3. dev.lakeport.media-device (media_device_linux.c — live libcairo.so 2D Canvas + PNG magic verification + WebKitGTK probe)
 *   4. dev.lakeport.device-platform (device_platform_linux.c — URL guard + honest headless probes)
 */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_PLUGIN_NO_GTK 1
#include "lakeport_plugin.h"

#include <assert.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern void lakeport_transport_linux_register(void);
extern void lakeport_storage_linux_register(void);
extern void lakeport_media_device_linux_register(void);
extern void lakeport_device_platform_linux_register(void);

typedef struct {
    char id[128];
    LakeportPluginInvokeFn invoke;
    LakeportPluginSubscribeFn subscribe;
    LakeportPluginUnsubscribeFn unsubscribe;
    void *user_data;
} RegPlugin;

static RegPlugin g_plugins[16];
static int g_plugin_count = 0;
static char g_views[16][128];
static int g_view_count = 0;

static pthread_mutex_t g_call_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_call_cv = PTHREAD_COND_INITIALIZER;
static uint64_t g_next_call = 1;

typedef struct {
    uint64_t id;
    bool done;
    bool ok;
    LakeportPluginErrorCode err_code;
    char *payload;
    size_t len;
} CallSlot;

static CallSlot g_slot = {0};

bool lakeport_register_plugin(const char *plugin_id, LakeportPluginInvokeFn invoke,
                              LakeportPluginSubscribeFn subscribe,
                              LakeportPluginUnsubscribeFn unsubscribe, void *user_data) {
    for (int i = 0; i < g_plugin_count; i++) {
        if (strcmp(g_plugins[i].id, plugin_id) == 0) {
            g_plugins[i].invoke = invoke;
            g_plugins[i].subscribe = subscribe;
            g_plugins[i].unsubscribe = unsubscribe;
            g_plugins[i].user_data = user_data;
            return true;
        }
    }
    if (g_plugin_count >= 16) return false;
    snprintf(g_plugins[g_plugin_count].id, sizeof(g_plugins[0].id), "%s", plugin_id);
    g_plugins[g_plugin_count].invoke = invoke;
    g_plugins[g_plugin_count].subscribe = subscribe;
    g_plugins[g_plugin_count].unsubscribe = unsubscribe;
    g_plugins[g_plugin_count].user_data = user_data;
    g_plugin_count++;
    return true;
}

bool lakeport_register_native_view(const char *view_type, LakeportNativeViewCreateFn c,
                                   LakeportNativeViewUpdateFn u, LakeportNativeViewCairoDrawFn d, void *ud) {
    (void)c; (void)u; (void)d; (void)ud;
    if (g_view_count < 16) snprintf(g_views[g_view_count++], sizeof(g_views[0]), "%s", view_type);
    return true;
}

bool lakeport_has_native_view(const char *view_type) {
    for (int i = 0; i < g_view_count; i++) if (strcmp(g_views[i], view_type) == 0) return true;
    return false;
}

void lakeport_clear_registered_plugins(void) { g_plugin_count = 0; g_view_count = 0; }

bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    pthread_mutex_lock(&g_call_mu);
    if (g_slot.id == call && !g_slot.done) {
        g_slot.done = true;
        g_slot.ok = true;
        g_slot.payload = (char *)malloc(payload_len + 1);
        if (payload_len) memcpy(g_slot.payload, payload_json, payload_len);
        g_slot.payload[payload_len] = '\0';
        g_slot.len = payload_len;
        pthread_cond_broadcast(&g_call_cv);
    }
    pthread_mutex_unlock(&g_call_mu);
    return true;
}

bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *msg, size_t len) {
    pthread_mutex_lock(&g_call_mu);
    if (g_slot.id == call && !g_slot.done) {
        g_slot.done = true;
        g_slot.ok = false;
        g_slot.err_code = code;
        g_slot.payload = (char *)malloc(len + 1);
        if (len) memcpy(g_slot.payload, msg, len);
        g_slot.payload[len] = '\0';
        g_slot.len = len;
        pthread_cond_broadcast(&g_call_cv);
    }
    pthread_mutex_unlock(&g_call_mu);
    return true;
}

bool lakeport_plugin_emit_event(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    (void)call; (void)payload_json; (void)payload_len;
    return true;
}

static RegPlugin *find_plugin(const char *id) {
    for (int i = 0; i < g_plugin_count; i++) if (strcmp(g_plugins[i].id, id) == 0) return &g_plugins[i];
    return NULL;
}

static bool call_sync(const char *plugin_id, const char *method, const char *payload,
                      char **out_resp, LakeportPluginErrorCode *out_err) {
    RegPlugin *p = find_plugin(plugin_id);
    assert(p != NULL);
    pthread_mutex_lock(&g_call_mu);
    free(g_slot.payload);
    memset(&g_slot, 0, sizeof(g_slot));
    uint64_t cid = g_next_call++;
    g_slot.id = cid;
    pthread_mutex_unlock(&g_call_mu);

    p->invoke(cid, method, payload, strlen(payload), p->user_data);

    pthread_mutex_lock(&g_call_mu);
    while (!g_slot.done) pthread_cond_wait(&g_call_cv, &g_call_mu);
    bool ok = g_slot.ok;
    if (out_err) *out_err = g_slot.err_code;
    if (out_resp) { *out_resp = strdup(g_slot.payload ? g_slot.payload : ""); }
    pthread_mutex_unlock(&g_call_mu);
    return ok;
}

int main(void) {
    lakeport_transport_linux_register();
    lakeport_storage_linux_register();
    lakeport_media_device_linux_register();
    lakeport_device_platform_linux_register();

    char *resp = NULL;
    LakeportPluginErrorCode err = 0;

    printf("=== 1. Linux Storage Plugin (Real libsqlite3.so.0 + libsecret probe) ===\n");
    assert(call_sync("dev.lakeport.storage", "secure.capabilities.v1", "{}", &resp, &err));
    printf("  secure.capabilities.v1 -> %s\n", resp);
    free(resp);

    assert(call_sync("dev.lakeport.storage", "sqlite.capabilities.v1", "{}", &resp, &err));
    printf("  sqlite.capabilities.v1 -> %s\n", resp);
    assert(strstr(resp, "\"available\":true") != NULL);
    free(resp);

    const char *open_req = "{\"dbName\":\":memory:\",\"walMode\":true}";
    assert(call_sync("dev.lakeport.storage", "sqlite.open.v1", open_req, &resp, &err));
    printf("  sqlite.open.v1 -> %s\n", resp);
    char db_id[64] = {0};
    const char *idp = strstr(resp, "\"handleId\":\"");
    assert(idp != NULL);
    idp += 12;
    const char *ide = strchr(idp, '"');
    assert(ide != NULL);
    memcpy(db_id, idp, (size_t)(ide - idp));
    free(resp);

    char sql_req[2048];
    snprintf(sql_req, sizeof(sql_req),
        "{\"handleId\":\"%s\",\"migrations\":["
        "{\"version\":1,\"statements\":[\"CREATE TABLE items(id INTEGER PRIMARY KEY, name TEXT UNIQUE, qty INTEGER)\"]},"
        "{\"version\":2,\"statements\":[\"CREATE INDEX idx_items_qty ON items(qty)\"]}]}", db_id);
    assert(call_sync("dev.lakeport.storage", "sqlite.migrate.v1", sql_req, &resp, &err));
    printf("  sqlite.migrate.v1 -> %s\n", resp);
    assert(strstr(resp, "\"currentVersion\":2") != NULL);
    free(resp);

    snprintf(sql_req, sizeof(sql_req),
        "{\"handleId\":\"%s\",\"sql\":\"INSERT INTO items(name, qty) VALUES (?1, ?2)\",\"params\":[{\"t\":\"text\",\"v\":\"anchor\"},{\"t\":\"int\",\"v\":42}]}", db_id);
    assert(call_sync("dev.lakeport.storage", "sqlite.exec.v1", sql_req, &resp, &err));
    assert(strstr(resp, "\"changes\":1") != NULL);
    free(resp);

    /* Atomic rollback on UNIQUE constraint violation in second statement */
    snprintf(sql_req, sizeof(sql_req),
        "{\"handleId\":\"%s\",\"statements\":["
        "{\"sql\":\"INSERT INTO items(name, qty) VALUES (?1, ?2)\",\"params\":[{\"t\":\"text\",\"v\":\"rolled_back\"},{\"t\":\"int\",\"v\":99}]},"
        "{\"sql\":\"INSERT INTO items(name, qty) VALUES (?1, ?2)\",\"params\":[{\"t\":\"text\",\"v\":\"anchor\"},{\"t\":\"int\",\"v\":100}]}]}", db_id);
    assert(!call_sync("dev.lakeport.storage", "sqlite.transaction.v1", sql_req, &resp, &err));
    free(resp);

    snprintf(sql_req, sizeof(sql_req),
        "{\"handleId\":\"%s\",\"sql\":\"SELECT name, qty FROM items ORDER BY id\",\"params\":[]}", db_id);
    assert(call_sync("dev.lakeport.storage", "sqlite.query.v1", sql_req, &resp, &err));
    printf("  sqlite.query.v1 -> %s\n", resp);
    assert(strstr(resp, "anchor") != NULL && strstr(resp, "42") != NULL);
    assert(strstr(resp, "rolled_back") == NULL);
    free(resp);

    snprintf(sql_req, sizeof(sql_req), "{\"handleId\":\"%s\"}", db_id);
    assert(call_sync("dev.lakeport.storage", "sqlite.close.v1", sql_req, &resp, &err));
    free(resp);
    printf("  [PASS] Linux SQLite open/migrate(v1->v2)/param-insert/tx-rollback/param-query/close\n");

    printf("=== 2. Linux Media Plugin (Real Cairo 2D Canvas PNG Readback + WebView Guard) ===\n");
    assert(lakeport_has_native_view("dev.lakeport.media.canvas"));
    assert(call_sync("dev.lakeport.media-device", "canvas.capabilities.v1", "{}", &resp, &err));
    printf("  canvas.capabilities.v1 -> %s\n", resp);
    assert(strstr(resp, "\"available\":true") != NULL && strstr(resp, "Cairo2D") != NULL);
    free(resp);

    const char *draw_req =
        "{\"canvasId\":\"c1\",\"width\":64,\"height\":64,\"ops\":["
        "{\"op\":\"setFillColor\",\"color\":\"#ff3366\"},"
        "{\"op\":\"fillRect\",\"x\":4,\"y\":4,\"w\":56,\"h\":56},"
        "{\"op\":\"setFillColor\",\"color\":\"#ffffff\"},"
        "{\"op\":\"fillCircle\",\"cx\":32,\"cy\":32,\"r\":16}]}";
    assert(call_sync("dev.lakeport.media-device", "canvas.draw.v1", draw_req, &resp, &err));
    free(resp);

    assert(call_sync("dev.lakeport.media-device", "canvas.snapshot.v1", "{\"canvasId\":\"c1\"}", &resp, &err));
    /* Base64 PNG header 0x89 0x50 0x4E 0x47 0x0D 0x0A 0x1A 0x0A starts with "iVBORw0KGgo" */
    assert(strstr(resp, "\"mime\":\"image/png\"") != NULL);
    assert(strstr(resp, "iVBORw0KGgo") != NULL);
    printf("  [PASS] Linux Cairo 2D Canvas draw + genuine PNG magic bytes (iVBORw0KGgo)\n");
    free(resp);

    /* WebView URL guard must reject javascript: with INVALID_ARGS (3) */
    assert(!call_sync("dev.lakeport.media-device", "webview.navigate.v1",
                      "{\"viewId\":\"wv1\",\"kind\":\"url\",\"url\":\"javascript:alert(1)\"}", &resp, &err));
    assert(err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);
    free(resp);
    assert(call_sync("dev.lakeport.media-device", "webview.capabilities.v1", "{}", &resp, &err));
    printf("  webview.capabilities.v1 -> %s\n", resp);
    free(resp);
    printf("  [PASS] Linux WebView URL scheme guard + honest WebKitGTK capability probe\n");

    printf("=== 3. Linux Transport Plugin (v2 Capabilities + CookieJar Persistence) ===\n");
    assert(call_sync("dev.lakeport.transport", "capabilities.transfer.v2", "{}", &resp, &err));
    printf("  capabilities.transfer.v2 -> %s\n", resp);
    assert(strstr(resp, "http-transfer.v2") != NULL);
    free(resp);
    assert(call_sync("dev.lakeport.transport", "cookies.set.v2",
                     "{\"jarId\":\"linjar\",\"persistent\":true,\"cookie\":{\"name\":\"sid\",\"value\":\"xyz\",\"domain\":\"127.0.0.1\",\"path\":\"/\"}}", &resp, &err));
    free(resp);
    assert(call_sync("dev.lakeport.transport", "cookies.get.v2",
                     "{\"jarId\":\"linjar\",\"persistent\":true,\"url\":\"http://127.0.0.1/\"}", &resp, &err));
    printf("  cookies.get.v2 -> %s\n", resp);
    assert(strstr(resp, "xyz") != NULL);
    free(resp);
    assert(call_sync("dev.lakeport.transport", "cookies.clear.v2", "{\"jarId\":\"linjar\",\"persistent\":true}", &resp, &err));
    free(resp);
    printf("  [PASS] Linux Transport v2 capabilities + persistent CookieJar round-trip\n");

    printf("=== 4. Linux Device Platform Plugin (External URL Guard + Honest Probes) ===\n");
    assert(!call_sync("dev.lakeport.device-platform", "deeplinks.openExternal.v1",
                      "{\"url\":\"javascript:alert(1)\"}", &resp, &err));
    assert(err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);
    free(resp);
    assert(call_sync("dev.lakeport.device-platform", "biometrics.capabilities.v1", "{}", &resp, &err));
    printf("  biometrics.capabilities.v1 -> %s\n", resp);
    free(resp);
    assert(call_sync("dev.lakeport.device-platform", "haptics.capabilities.v1", "{}", &resp, &err));
    assert(strstr(resp, "\"available\":false") != NULL);
    free(resp);
    assert(call_sync("dev.lakeport.device-platform", "notifications.capabilities.v1", "{}", &resp, &err));
    printf("  notifications.capabilities.v1 -> %s\n", resp);
    free(resp);
    printf("  [PASS] Linux DevicePlatform external URL guard + honest capability probes\n");

    printf("\nALL LINUX NATIVE C RUNTIME TESTS PASSED!\n");
    return 0;
}
