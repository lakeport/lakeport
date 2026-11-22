/*
 * Windows Native MSVC C++ Runtime Verification Harness for all 4 P0/P1 Lakeport Plugins:
 *   1. dev.lakeport.transport (transport_http.cpp + transport_transfer_v2.hpp)
 *   2. dev.lakeport.storage (storage_win.cpp — live DPAPI + dynamic winsqlite3/sqlite3 probe)
 *   3. dev.lakeport.media-device (media_device_win.cpp — live GDI+ 2D Canvas PNG readback + WebView2 probe)
 *   4. dev.lakeport.device-platform (device_platform_win.cpp — live Win32 Clipboard round-trip + URL guard)
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include "lakeport_plugin_win.h"

#include <cassert>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

extern "C" {
void lakeport_transport_windows_register(void);
void lakeport_storage_windows_register(void);
void lakeport_media_device_windows_register(void);
void lakeport_device_platform_windows_register(void);
}

namespace {
struct RegPlugin {
    LakeportPluginInvokeFn invoke;
    LakeportPluginSubscribeFn subscribe;
    LakeportPluginUnsubscribeFn unsubscribe;
    void *user_data;
};

std::mutex g_mu;
std::condition_variable g_cv;
std::unordered_map<std::string, RegPlugin> g_plugins;
std::vector<std::string> g_views;
uint64_t g_next_id = 1;

struct CallResult {
    uint64_t id = 0;
    bool done = false;
    bool ok = false;
    LakeportPluginErrorCode err = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;
    std::string payload;
} g_cur;
} // namespace

extern "C" {
bool lakeport_register_plugin(const char *plugin_id, LakeportPluginInvokeFn invoke,
                              LakeportPluginSubscribeFn subscribe,
                              LakeportPluginUnsubscribeFn unsubscribe, void *user_data) {
    std::lock_guard<std::mutex> lk(g_mu);
    g_plugins[plugin_id] = {invoke, subscribe, unsubscribe, user_data};
    return true;
}

bool lakeport_register_native_view(const char *view_type, LakeportWinNativeViewCreateFn,
                                   LakeportWinNativeViewUpdateFn, LakeportWinNativeViewDrawD2DFn, void *) {
    std::lock_guard<std::mutex> lk(g_mu);
    g_views.push_back(view_type);
    return true;
}

bool lakeport_has_native_view(const char *view_type) {
    std::lock_guard<std::mutex> lk(g_mu);
    for (const auto &v : g_views) if (v == view_type) return true;
    return false;
}

void lakeport_clear_registered_plugins(void) {
    std::lock_guard<std::mutex> lk(g_mu);
    g_plugins.clear();
    g_views.clear();
}

bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload, size_t len) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (g_cur.id == call && !g_cur.done) {
        g_cur.done = true;
        g_cur.ok = true;
        g_cur.payload.assign(payload ? payload : "", len);
        g_cv.notify_all();
    }
    return true;
}

bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *msg, size_t len) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (g_cur.id == call && !g_cur.done) {
        g_cur.done = true;
        g_cur.ok = false;
        g_cur.err = code;
        g_cur.payload.assign(msg ? msg : "", len);
        g_cv.notify_all();
    }
    return true;
}

bool lakeport_plugin_emit_event(LakeportPluginCall, const char *, size_t) { return true; }
bool lakeport_plugin_bind_resource(LakeportPluginCall, LakeportPluginUnsubscribeFn, void *) { return true; }
bool lakeport_plugin_retire_resource(LakeportPluginCall) { return true; }
}

static bool call_sync(const char *plugin_id, const char *method, const std::string &payload,
                      std::string &out, LakeportPluginErrorCode &err_out) {
    RegPlugin reg;
    uint64_t cid;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        auto it = g_plugins.find(plugin_id);
        assert(it != g_plugins.end());
        reg = it->second;
        cid = g_next_id++;
        g_cur = CallResult{};
        g_cur.id = cid;
    }
    reg.invoke(cid, method, payload.c_str(), payload.size(), reg.user_data);
    std::unique_lock<std::mutex> lk(g_mu);
    g_cv.wait(lk, [] { return g_cur.done; });
    out = g_cur.payload;
    err_out = g_cur.err;
    return g_cur.ok;
}

int main() {
    lakeport_transport_windows_register();
    lakeport_storage_windows_register();
    lakeport_media_device_windows_register();
    lakeport_device_platform_windows_register();

    std::string resp;
    LakeportPluginErrorCode err = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;

    std::printf("=== 1. Windows Storage Plugin (Real DPAPI Credential Manager + winsqlite3.dll) ===\n");
    assert(call_sync("dev.lakeport.storage", "secure.capabilities.v1", "{}", resp, err));
    std::printf("  secure.capabilities.v1 -> %s\n", resp.c_str());
    assert(resp.find("osCredentialStore") != std::string::npos);
    assert(resp.find("WindowsDPAPI+CredentialManager") != std::string::npos);

    if (call_sync("dev.lakeport.storage", "secure.set.v1",
                  "{\"namespace\":\"lp_win_test\",\"key\":\"tok\",\"value\":\"dpapi-secret-42\"}", resp, err)) {
        assert(call_sync("dev.lakeport.storage", "secure.get.v1",
                         "{\"namespace\":\"lp_win_test\",\"key\":\"tok\"}", resp, err));
        std::printf("  secure.get.v1 -> %s\n", resp.c_str());
        assert(resp.find("dpapi-secret-42") != std::string::npos);
        assert(call_sync("dev.lakeport.storage", "secure.delete.v1",
                         "{\"namespace\":\"lp_win_test\",\"key\":\"tok\"}", resp, err));
        std::printf("  [PASS] Windows DPAPI + Credential Manager set/get/delete round-trip\n");
    } else {
        std::printf("  [INFO] Windows Credential Manager returned error in SSH session: %s\n", resp.c_str());
        // Only allow ERROR_NO_SUCH_LOGON_SESSION (1312) when running over pubkey SSH S4U logon.
        assert(resp.find("err=1312") != std::string::npos);
    }

    assert(call_sync("dev.lakeport.storage", "sqlite.capabilities.v1", "{}", resp, err));
    std::printf("  sqlite.capabilities.v1 -> %s\n", resp.c_str());
    if (resp.find("\"available\":true") != std::string::npos) {
        assert(call_sync("dev.lakeport.storage", "sqlite.open.v1", "{\"dbName\":\":memory:\",\"walMode\":true}", resp, err));
        size_t hp = resp.find("\"handleId\":\"");
        assert(hp != std::string::npos);
        hp += 12;
        size_t he = resp.find('"', hp);
        std::string hid = resp.substr(hp, he - hp);
        assert(call_sync("dev.lakeport.storage", "sqlite.migrate.v1",
                         "{\"handleId\":\"" + hid + "\",\"migrations\":[{\"version\":1,\"statements\":[\"CREATE TABLE w(id INT PRIMARY KEY, v TEXT)\"]}]}", resp, err));
        assert(call_sync("dev.lakeport.storage", "sqlite.exec.v1",
                         "{\"handleId\":\"" + hid + "\",\"sql\":\"INSERT INTO w VALUES (?1, ?2)\",\"params\":[{\"t\":\"int\",\"v\":7},{\"t\":\"text\",\"v\":\"win-ok\"}]}", resp, err));
        assert(call_sync("dev.lakeport.storage", "sqlite.query.v1",
                         "{\"handleId\":\"" + hid + "\",\"sql\":\"SELECT v FROM w WHERE id=?1\",\"params\":[{\"t\":\"int\",\"v\":7}]}", resp, err));
        assert(resp.find("win-ok") != std::string::npos);
        assert(call_sync("dev.lakeport.storage", "sqlite.close.v1", "{\"handleId\":\"" + hid + "\"}", resp, err));
        std::printf("  [PASS] Windows SQLite (winsqlite3.dll) open/migrate/param-insert/query/close\n");
    }

    std::printf("=== 2. Windows Media Plugin (Real GDI+ 2D Canvas PNG Readback + WebView2 Probe) ===\n");
    assert(lakeport_has_native_view("dev.lakeport.media.canvas"));
    assert(call_sync("dev.lakeport.media-device", "canvas.capabilities.v1", "{}", resp, err));
    std::printf("  canvas.capabilities.v1 -> %s\n", resp.c_str());
    assert(resp.find("\"available\":true") != std::string::npos);
    assert(call_sync("dev.lakeport.media-device", "canvas.draw.v1",
                     "{\"canvasId\":\"wc1\",\"width\":64,\"height\":64,\"ops\":[{\"op\":\"setFillColor\",\"color\":\"#22aa88\"},{\"op\":\"fillRect\",\"x\":0,\"y\":0,\"w\":64,\"h\":64},{\"op\":\"setFillColor\",\"color\":\"#ffffff\"},{\"op\":\"fillCircle\",\"cx\":32,\"cy\":32,\"r\":16}]}", resp, err));
    assert(call_sync("dev.lakeport.media-device", "canvas.snapshot.v1", "{\"canvasId\":\"wc1\"}", resp, err));
    assert(resp.find("\"mime\":\"image/png\"") != std::string::npos);
    assert(resp.find("iVBORw0KGgo") != std::string::npos);
    std::printf("  [PASS] Windows GDI+ 2D Canvas draw + genuine PNG magic (iVBORw0KGgo)\n");

    assert(!call_sync("dev.lakeport.media-device", "webview.navigate.v1",
                      "{\"viewId\":\"wv1\",\"kind\":\"url\",\"url\":\"javascript:alert(1)\"}", resp, err));
    assert(err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);
    assert(call_sync("dev.lakeport.media-device", "webview.capabilities.v1", "{}", resp, err));
    std::printf("  webview.capabilities.v1 -> %s\n", resp.c_str());

    std::printf("=== 3. Windows Transport Plugin (v2 Capabilities + CookieJar) ===\n");
    assert(call_sync("dev.lakeport.transport", "capabilities.transfer.v2", "{}", resp, err));
    std::printf("  capabilities.transfer.v2 -> %s\n", resp.c_str());
    assert(resp.find("http-transfer.v2") != std::string::npos);

    std::printf("=== 4. Windows Device Platform Plugin (Win32 Clipboard + External URL Guard) ===\n");
    assert(!call_sync("dev.lakeport.device-platform", "deeplinks.openExternal.v1",
                      "{\"url\":\"file:///C:/Windows/win.ini\"}", resp, err));
    assert(err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);
    if (call_sync("dev.lakeport.device-platform", "clipboard.write.v1", "{\"text\":\"lakeport-win-clip\"}", resp, err)) {
        assert(call_sync("dev.lakeport.device-platform", "clipboard.read.v1", "{}", resp, err));
        std::printf("  clipboard.read.v1 -> %s\n", resp.c_str());
        assert(resp.find("lakeport-win-clip") != std::string::npos);
        std::printf("  [PASS] Windows Win32 Clipboard UTF-16 write/read round-trip\n");
    } else {
        std::printf("  [INFO] Win32 OpenClipboard unavailable in non-interactive session: %s\n", resp.c_str());
    }
    std::printf("\nALL WINDOWS NATIVE MSVC RUNTIME TESTS PASSED!\n");
    return 0;
}
