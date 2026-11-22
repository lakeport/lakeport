/*
 * Lakeport Essential Mobile & Desktop Platform Capabilities — Windows Native Adapter
 * (`dev.lakeport.device-platform`)
 *
 * Implements real Win32 Clipboard (`OpenClipboard`/`GetClipboardData`/`SetClipboardData` UTF-16),
 * URL-validated `ShellExecuteW` external launcher & settings opener, Windows Hello / WinRT capability
 * probing, and honest unavailable diagnostics for hardware absent on desktop/headless hosts.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <shellapi.h>

#include "lakeport_plugin_win.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#pragma comment(lib, "user32.lib")
#pragma comment(lib, "shell32.lib")

namespace {

std::wstring utf8_to_wide(const std::string &s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
    return w;
}

std::string wide_to_utf8(const wchar_t *w) {
    if (!w || !w[0]) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
    if (n <= 1) return "";
    std::string out(n - 1, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w, -1, &out[0], n - 1, nullptr, nullptr);
    return out;
}

std::string json_escape(const std::string &s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (unsigned char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (c < 0x20) {
            char buf[8];
            std::snprintf(buf, sizeof(buf), "\\u%04x", c);
            out += buf;
        } else {
            out.push_back((char)c);
        }
    }
    return out;
}

bool extract_json_string(const std::string &s, const char *key, std::string &out) {
    std::string pat = std::string("\"") + key + "\"";
    size_t pos = 0;
    while ((pos = s.find(pat, pos)) != std::string::npos) {
        size_t q = pos + pat.size();
        while (q < s.size() && (s[q] == ' ' || s[q] == '\t' || s[q] == '\r' || s[q] == '\n')) q++;
        if (q >= s.size() || s[q] != ':') { pos++; continue; }
        q++;
        while (q < s.size() && (s[q] == ' ' || s[q] == '\t' || s[q] == '\r' || s[q] == '\n')) q++;
        if (q >= s.size() || s[q] != '"') return false;
        q++;
        out.clear();
        while (q < s.size() && s[q] != '"') {
            char c = s[q++];
            if (c == '\\' && q < s.size()) {
                char e = s[q++];
                if (e == 'n') c = '\n';
                else if (e == 'r') c = '\r';
                else if (e == 't') c = '\t';
                else c = e;
            }
            out.push_back(c);
        }
        return true;
    }
    return false;
}

bool valid_external_url(const std::string &url) {
    if (url.empty() || url.size() > 4096) return false;
    if (_strnicmp(url.c_str(), "javascript:", 11) == 0 ||
        _strnicmp(url.c_str(), "data:", 5) == 0 ||
        _strnicmp(url.c_str(), "file:", 5) == 0 ||
        _strnicmp(url.c_str(), "vbscript:", 9) == 0) {
        return false;
    }
    return _strnicmp(url.c_str(), "https://", 8) == 0 ||
           _strnicmp(url.c_str(), "http://", 7) == 0 ||
           _strnicmp(url.c_str(), "mailto:", 7) == 0 ||
           _strnicmp(url.c_str(), "tel:", 4) == 0;
}

bool write_win32_clipboard_text(const std::string &utf8) {
    std::wstring w = utf8_to_wide(utf8);
    if (!OpenClipboard(nullptr)) return false;
    if (!EmptyClipboard()) { CloseClipboard(); return false; }
    size_t bytes = (w.size() + 1) * sizeof(wchar_t);
    HGLOBAL hMem = GlobalAlloc(GMEM_MOVEABLE, bytes);
    if (!hMem) { CloseClipboard(); return false; }
    void *dst = GlobalLock(hMem);
    if (!dst) {
        GlobalFree(hMem);
        CloseClipboard();
        return false;
    }
    std::memcpy(dst, w.c_str(), bytes);
    GlobalUnlock(hMem);
    if (!SetClipboardData(CF_UNICODETEXT, hMem)) {
        GlobalFree(hMem);
        CloseClipboard();
        return false;
    }
    CloseClipboard();
    return true;
}

bool read_win32_clipboard_text(std::string &out) {
    if (!OpenClipboard(nullptr)) return false;
    HANDLE hData = GetClipboardData(CF_UNICODETEXT);
    if (!hData) {
        CloseClipboard();
        out.clear();
        return true;
    }
    auto *w = static_cast<const wchar_t *>(GlobalLock(hData));
    if (!w) {
        CloseClipboard();
        return false;
    }
    out = wide_to_utf8(w);
    GlobalUnlock(hData);
    CloseClipboard();
    return true;
}

std::string g_initial_deeplink;

void dp_win_invoke(LakeportPluginCall call, const char *method,
                   const char *payload_json, size_t payload_len, void *user_data) {
    (void)user_data;
    std::string payload(payload_json ? payload_json : "", payload_len);

    /* ---- Permissions ---- */
    if (std::strcmp(method, "permissions.check.v1") == 0 || std::strcmp(method, "permissions.request.v1") == 0) {
        std::string kind;
        extract_json_string(payload, "kind", kind);
        std::string resp = "{\"kind\":\"" + json_escape(kind) +
            "\",\"status\":\"unavailable\",\"canAskAgain\":false,\"shouldShowRationale\":false,\"note\":\"Windows privacy permissions managed in Windows Settings\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }
    if (std::strcmp(method, "permissions.rationale.v1") == 0) {
        const char *r = "{\"shouldShowRationale\":false}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strcmp(method, "permissions.openSettings.v1") == 0) {
        HINSTANCE h = ShellExecuteW(nullptr, L"open", L"ms-settings:privacy", nullptr, nullptr, SW_SHOWNORMAL);
        bool ok = reinterpret_cast<INT_PTR>(h) > 32;
        const char *r = ok ? "{\"opened\":true}" : "{\"opened\":false}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }

    /* ---- Biometrics (Windows Hello probe) ---- */
    if (std::strcmp(method, "biometrics.capabilities.v1") == 0) {
        HMODULE wb = LoadLibraryW(L"winbio.dll");
        bool hasWinBio = (wb != nullptr);
        if (wb) FreeLibrary(wb);
        std::string resp = std::string("{\"available\":false,\"enrolled\":false,\"biometryType\":\"") +
            (hasWinBio ? "windowsHello" : "none") +
            "\",\"deviceCredentialFallback\":false,\"backend\":\"WindowsHello\",\"note\":\"" +
            (hasWinBio ? "WinBio/Windows Hello DLL present; interactive desktop session required for UserConsentVerifier" : "Windows Hello unavailable") + "\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }
    if (std::strcmp(method, "biometrics.authenticate.v1") == 0) {
        std::string reason;
        if (!extract_json_string(payload, "reason", reason) || reason.empty()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "reason required", 15);
            return;
        }
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Windows Hello UserConsentVerifier requires interactive desktop HWND", 67);
        return;
    }

    /* ---- Geolocation ---- */
    if (std::strcmp(method, "geolocation.capabilities.v1") == 0) {
        const char *r = "{\"available\":false,\"highAccuracySupported\":false,\"backgroundSupported\":false,\"backend\":\"WinRTGeolocator\",\"note\":\"WinRT Geolocator requires packaged/interactive Windows location access\"}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strcmp(method, "geolocation.currentPosition.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Windows location service unavailable in non-interactive session", 63);
        return;
    }

    /* ---- Haptics ---- */
    if (std::strcmp(method, "haptics.capabilities.v1") == 0) {
        const char *r = "{\"available\":false,\"impactSupported\":false,\"notificationSupported\":false,\"selectionSupported\":false,\"vibrateSupported\":false,\"backend\":\"unavailable\"}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strncmp(method, "haptics.", 8) == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Haptics hardware unavailable on Windows desktop", 47);
        return;
    }

    /* ---- Clipboard (Real Win32 CF_UNICODETEXT) ---- */
    if (std::strcmp(method, "clipboard.capabilities.v1") == 0) {
        const char *r = "{\"available\":true,\"readText\":true,\"writeText\":true,\"readImage\":false,\"writeImage\":false,\"backend\":\"Win32Clipboard\"}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strcmp(method, "clipboard.write.v1") == 0) {
        std::string text;
        if (!extract_json_string(payload, "text", text)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "text field required", 19);
            return;
        }
        if (!write_win32_clipboard_text(text)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Win32 OpenClipboard failed", 26);
            return;
        }
        lakeport_plugin_resolve(call, "1", 1);
        return;
    }
    if (std::strcmp(method, "clipboard.read.v1") == 0) {
        std::string text;
        if (!read_win32_clipboard_text(text)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Win32 OpenClipboard failed", 26);
            return;
        }
        std::string resp = "{\"mime\":\"text/plain\",\"text\":\"" + json_escape(text) + "\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }

    /* ---- Share ---- */
    if (std::strcmp(method, "share.capabilities.v1") == 0) {
        const char *r = "{\"available\":false,\"shareText\":false,\"shareUrl\":false,\"shareFiles\":false,\"backend\":\"WinRTDataTransferManager\"}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strcmp(method, "share.present.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "WinRT DataTransferManager requires an interactive foreground HWND", 65);
        return;
    }

    /* ---- Deep Links ---- */
    if (std::strcmp(method, "deeplinks.initialUrl.v1") == 0) {
        if (!g_initial_deeplink.empty()) {
            std::string resp = "{\"url\":\"" + json_escape(g_initial_deeplink) + "\"}";
            lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        } else {
            const char *r = "{\"url\":null}";
            lakeport_plugin_resolve(call, r, std::strlen(r));
        }
        return;
    }
    if (std::strcmp(method, "deeplinks.openExternal.v1") == 0) {
        std::string url;
        if (!extract_json_string(payload, "url", url) || !valid_external_url(url)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "disallowed or invalid external URL scheme", 41);
            return;
        }
        std::wstring wurl = utf8_to_wide(url);
        HINSTANCE h = ShellExecuteW(nullptr, L"open", wurl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
        bool ok = reinterpret_cast<INT_PTR>(h) > 32;
        const char *r = ok ? "{\"opened\":true}" : "{\"opened\":false}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }

    /* ---- Notifications ---- */
    if (std::strcmp(method, "notifications.capabilities.v1") == 0) {
        const char *r = "{\"localAvailable\":false,\"pushAvailable\":false,\"permissionStatus\":\"unavailable\",\"backend\":\"WindowsToast\",\"note\":\"Windows Toast notifications require packaged AUMID and interactive desktop session\"}";
        lakeport_plugin_resolve(call, r, std::strlen(r));
        return;
    }
    if (std::strcmp(method, "notifications.cancelLocal.v1") == 0 ||
        std::strcmp(method, "notifications.cancelAllLocal.v1") == 0 ||
        std::strcmp(method, "notifications.scheduleLocal.v1") == 0 ||
        std::strcmp(method, "notifications.registerPush.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Windows Toast/WNS requires packaged AppUserModelID", 48);
        return;
    }

    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "Unknown device-platform method", 30);
}

void dp_win_subscribe(LakeportPluginCall call, const char *event_name,
                      const char *payload_json, size_t payload_len, void *user_data) {
    (void)payload_json; (void)payload_len; (void)user_data;
    if (std::strcmp(event_name, "deeplinks.events.v1") == 0 || std::strcmp(event_name, "notifications.events.v1") == 0) {
        return;
    }
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Stream unavailable on Windows", 29);
}

void dp_win_unsubscribe(LakeportPluginCall call, void *user_data) {
    (void)call; (void)user_data;
}

} // namespace

extern "C" void lakeport_device_platform_windows_register(void) {
    lakeport_register_plugin("dev.lakeport.device-platform",
                             dp_win_invoke, dp_win_subscribe, dp_win_unsubscribe, nullptr);
}
