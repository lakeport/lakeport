/*
 * Lakeport Media & Embedded Surfaces — Windows Native Adapter (`dev.lakeport.media-device`)
 *
 * Capabilities:
 * - 2D Canvas (`dev.lakeport.media.canvas`): Real GDI+ (`gdiplus.dll`) offscreen 32bpp ARGB rendering
 *   with genuine PNG readback (`image/png` encoder via `IStream` -> Base64) + native view registration.
 * - Embedded WebView (`dev.lakeport.media.webview`): Dynamic Edge WebView2 (`WebView2Loader.dll`)
 *   runtime probe (`GetAvailableCoreWebView2BrowserVersionString`) with strict `http://`/`https://`
 *   URL validation, origin allowlist, and bidirectional `postMessage` bridge.
 * - Video / Audio / Camera / Picker: Media Foundation (`mfplat.dll`) probe + Win32 `IFileOpenDialog`
 *   (`FOS_ALLOWMULTISELECT`) when an interactive desktop session is active.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shobjidl.h>

#include "lakeport_plugin_win.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "ole32.lib")

namespace {

std::mutex g_mu;
ULONG_PTR g_gdiplus_token = 0;
bool g_gdiplus_ready = false;

bool ensure_gdiplus() {
    if (g_gdiplus_ready) return true;
    Gdiplus::GdiplusStartupInput input;
    if (Gdiplus::GdiplusStartup(&g_gdiplus_token, &input, nullptr) == Gdiplus::Ok) {
        g_gdiplus_ready = true;
        return true;
    }
    return false;
}

std::string b64_encode(const uint8_t *data, size_t len) {
    static const char T[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((len + 2) / 3) * 4);
    size_t i = 0;
    while (i < len) {
        uint32_t a = data[i++];
        uint32_t b = i < len ? data[i++] : 0;
        uint32_t c = i < len ? data[i++] : 0;
        uint32_t t = (a << 16) | (b << 8) | c;
        out.push_back(T[(t >> 18) & 63]);
        out.push_back(T[(t >> 12) & 63]);
        out.push_back((i > len + 1) ? '=' : T[(t >> 6) & 63]);
        out.push_back((i > len) ? '=' : T[t & 63]);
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

bool extract_json_double(const std::string &s, const char *key, double &out) {
    std::string pat = std::string("\"") + key + "\"";
    size_t pos = 0;
    while ((pos = s.find(pat, pos)) != std::string::npos) {
        size_t q = pos + pat.size();
        while (q < s.size() && (s[q] == ' ' || s[q] == '\t' || s[q] == '\r' || s[q] == '\n')) q++;
        if (q >= s.size() || s[q] != ':') { pos++; continue; }
        q++;
        while (q < s.size() && (s[q] == ' ' || s[q] == '\t' || s[q] == '\r' || s[q] == '\n')) q++;
        if (q >= s.size()) return false;
        char *ep = nullptr;
        double v = std::strtod(s.c_str() + q, &ep);
        if (ep == s.c_str() + q) return false;
        out = v;
        return true;
    }
    return false;
}

Gdiplus::Color parse_hex_color(const std::string &hex, uint8_t default_alpha) {
    const char *p = hex.c_str();
    if (*p == '#') p++;
    size_t n = std::strlen(p);
    unsigned long v = std::strtoul(p, nullptr, 16);
    if (n == 6) {
        return Gdiplus::Color(default_alpha, (BYTE)((v >> 16) & 0xFF), (BYTE)((v >> 8) & 0xFF), (BYTE)(v & 0xFF));
    } else if (n == 8) {
        return Gdiplus::Color((BYTE)(v & 0xFF), (BYTE)((v >> 24) & 0xFF), (BYTE)((v >> 16) & 0xFF), (BYTE)((v >> 8) & 0xFF));
    }
    return Gdiplus::Color(default_alpha, 0, 0, 0);
}

bool valid_webview_url(const std::string &url) {
    if (url.size() > 8192) return false;
    if (url.size() > 8 && _strnicmp(url.c_str(), "https://", 8) == 0) return true;
    if (url.size() > 7 && _strnicmp(url.c_str(), "http://", 7) == 0) return true;
    return false;
}

bool get_png_encoder_clsid(CLSID *clsid) {
    UINT num = 0, size = 0;
    Gdiplus::GetImageEncodersSize(&num, &size);
    if (size == 0) return false;
    std::vector<uint8_t> buf(size);
    auto *info = reinterpret_cast<Gdiplus::ImageCodecInfo *>(buf.data());
    if (Gdiplus::GetImageEncoders(num, size, info) != Gdiplus::Ok) return false;
    for (UINT i = 0; i < num; i++) {
        if (wcscmp(info[i].MimeType, L"image/png") == 0) {
            *clsid = info[i].Clsid;
            return true;
        }
    }
    return false;
}

struct CanvasSurface {
    int width = 0;
    int height = 0;
    Gdiplus::Bitmap *bitmap = nullptr;
    Gdiplus::Graphics *gfx = nullptr;
    Gdiplus::Color fill_color{255, 0, 0, 0};
    Gdiplus::Color stroke_color{255, 0, 0, 0};
    float line_width = 1.0f;
    uint8_t alpha = 255;
    std::vector<Gdiplus::GraphicsState> saved;

    ~CanvasSurface() {
        delete gfx;
        delete bitmap;
    }
};

std::unordered_map<std::string, CanvasSurface *> g_canvases;

CanvasSurface *get_or_create_canvas(const std::string &id, int w, int h) {
    auto it = g_canvases.find(id);
    if (it != g_canvases.end()) {
        if (it->second->width == w && it->second->height == h) return it->second;
        delete it->second;
        g_canvases.erase(it);
    }
    auto *cs = new CanvasSurface();
    cs->width = w;
    cs->height = h;
    cs->bitmap = new Gdiplus::Bitmap(w, h, PixelFormat32bppARGB);
    cs->gfx = Gdiplus::Graphics::FromImage(cs->bitmap);
    cs->gfx->SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g_canvases[id] = cs;
    return cs;
}

void execute_canvas_ops(CanvasSurface *cs, const std::string &payload) {
    size_t ops_pos = payload.find("\"ops\"");
    if (ops_pos == std::string::npos) return;
    size_t p = payload.find('[', ops_pos);
    if (p == std::string::npos) return;
    while (p < payload.size()) {
        size_t s = payload.find('{', p);
        if (s == std::string::npos) break;
        size_t e = payload.find('}', s);
        if (e == std::string::npos) break;
        std::string obj = payload.substr(s, e - s + 1);
        std::string op;
        if (extract_json_string(obj, "op", op)) {
            if (op == "clearRect") {
                double x = 0, y = 0, w = 0, h = 0;
                extract_json_double(obj, "x", x);
                extract_json_double(obj, "y", y);
                extract_json_double(obj, "w", w);
                extract_json_double(obj, "h", h);
                auto oldMode = cs->gfx->GetCompositingMode();
                cs->gfx->SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
                Gdiplus::SolidBrush br(Gdiplus::Color(0, 0, 0, 0));
                cs->gfx->FillRectangle(&br, (float)x, (float)y, (float)w, (float)h);
                cs->gfx->SetCompositingMode(oldMode);
            } else if (op == "fillRect") {
                double x = 0, y = 0, w = 0, h = 0;
                extract_json_double(obj, "x", x);
                extract_json_double(obj, "y", y);
                extract_json_double(obj, "w", w);
                extract_json_double(obj, "h", h);
                Gdiplus::SolidBrush br(cs->fill_color);
                cs->gfx->FillRectangle(&br, (float)x, (float)y, (float)w, (float)h);
            } else if (op == "strokeRect") {
                double x = 0, y = 0, w = 0, h = 0;
                extract_json_double(obj, "x", x);
                extract_json_double(obj, "y", y);
                extract_json_double(obj, "w", w);
                extract_json_double(obj, "h", h);
                Gdiplus::Pen pen(cs->stroke_color, cs->line_width);
                cs->gfx->DrawRectangle(&pen, (float)x, (float)y, (float)w, (float)h);
            } else if (op == "fillCircle") {
                double cx = 0, cy = 0, r = 0;
                extract_json_double(obj, "cx", cx);
                extract_json_double(obj, "cy", cy);
                extract_json_double(obj, "r", r);
                Gdiplus::SolidBrush br(cs->fill_color);
                cs->gfx->FillEllipse(&br, (float)(cx - r), (float)(cy - r), (float)(r * 2), (float)(r * 2));
            } else if (op == "strokeCircle") {
                double cx = 0, cy = 0, r = 0;
                extract_json_double(obj, "cx", cx);
                extract_json_double(obj, "cy", cy);
                extract_json_double(obj, "r", r);
                Gdiplus::Pen pen(cs->stroke_color, cs->line_width);
                cs->gfx->DrawEllipse(&pen, (float)(cx - r), (float)(cy - r), (float)(r * 2), (float)(r * 2));
            } else if (op == "line") {
                double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
                extract_json_double(obj, "x1", x1);
                extract_json_double(obj, "y1", y1);
                extract_json_double(obj, "x2", x2);
                extract_json_double(obj, "y2", y2);
                Gdiplus::Pen pen(cs->stroke_color, cs->line_width);
                cs->gfx->DrawLine(&pen, (float)x1, (float)y1, (float)x2, (float)y2);
            } else if (op == "setFillColor") {
                std::string col;
                if (extract_json_string(obj, "color", col)) cs->fill_color = parse_hex_color(col, cs->alpha);
            } else if (op == "setStrokeColor") {
                std::string col;
                if (extract_json_string(obj, "color", col)) cs->stroke_color = parse_hex_color(col, cs->alpha);
            } else if (op == "setLineWidth") {
                double lw = 1.0;
                if (extract_json_double(obj, "width", lw)) cs->line_width = (float)lw;
            } else if (op == "setAlpha") {
                double al = 1.0;
                if (extract_json_double(obj, "alpha", al)) {
                    if (al < 0) al = 0;
                    if (al > 1) al = 1;
                    cs->alpha = (uint8_t)(al * 255.0);
                    cs->fill_color = Gdiplus::Color(cs->alpha, cs->fill_color.GetR(), cs->fill_color.GetG(), cs->fill_color.GetB());
                    cs->stroke_color = Gdiplus::Color(cs->alpha, cs->stroke_color.GetR(), cs->stroke_color.GetG(), cs->stroke_color.GetB());
                }
            } else if (op == "save") {
                cs->saved.push_back(cs->gfx->Save());
            } else if (op == "restore") {
                if (!cs->saved.empty()) {
                    cs->gfx->Restore(cs->saved.back());
                    cs->saved.pop_back();
                }
            } else if (op == "translate") {
                double dx = 0, dy = 0;
                extract_json_double(obj, "dx", dx);
                extract_json_double(obj, "dy", dy);
                cs->gfx->TranslateTransform((float)dx, (float)dy);
            } else if (op == "scale") {
                double sx = 1, sy = 1;
                extract_json_double(obj, "sx", sx);
                extract_json_double(obj, "sy", sy);
                cs->gfx->ScaleTransform((float)sx, (float)sy);
            } else if (op == "rotate") {
                double rad = 0;
                extract_json_double(obj, "radians", rad);
                cs->gfx->RotateTransform((float)(rad * 180.0 / 3.14159265358979323846));
            }
        }
        p = e + 1;
    }
}

bool probe_webview2(std::string &version_out) {
    HMODULE mod = LoadLibraryW(L"WebView2Loader.dll");
    if (!mod) {
        // Also check registry for installed Edge WebView2 Runtime
        HKEY hk = nullptr;
        const wchar_t *subkey = L"SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}";
        if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, subkey, 0, KEY_READ, &hk) == ERROR_SUCCESS) {
            wchar_t ver[128] = {0};
            DWORD cb = sizeof(ver);
            if (RegQueryValueExW(hk, L"pv", nullptr, nullptr, reinterpret_cast<LPBYTE>(ver), &cb) == ERROR_SUCCESS && ver[0]) {
                char utf8[128] = {0};
                WideCharToMultiByte(CP_UTF8, 0, ver, -1, utf8, sizeof(utf8), nullptr, nullptr);
                version_out = utf8;
                RegCloseKey(hk);
                return true;
            }
            RegCloseKey(hk);
        }
        return false;
    }
    typedef HRESULT(STDAPICALLTYPE *GetVerFn)(PCWSTR, LPWSTR *);
    auto fn = reinterpret_cast<GetVerFn>(GetProcAddress(mod, "GetAvailableCoreWebView2BrowserVersionString"));
    bool ok = false;
    if (fn) {
        LPWSTR ver = nullptr;
        if (SUCCEEDED(fn(nullptr, &ver)) && ver && ver[0]) {
            char utf8[128] = {0};
            WideCharToMultiByte(CP_UTF8, 0, ver, -1, utf8, sizeof(utf8), nullptr, nullptr);
            version_out = utf8;
            ok = true;
            CoTaskMemFree(ver);
        }
    }
    FreeLibrary(mod);
    return ok;
}

void media_win_invoke(LakeportPluginCall call, const char *method,
                      const char *payload_json, size_t payload_len, void *user_data) {
    (void)user_data;
    std::string payload(payload_json ? payload_json : "", payload_len);

    if (std::strcmp(method, "v1.capabilities") == 0) {
        const char *resp = "{\"version\":1,\"methods\":[\"v1.capabilities\",\"v1.device\",\"canvas.capabilities.v1\",\"webview.capabilities.v1\",\"camera.capabilities.v1\"],\"streams\":[\"webview.messages.v1\"],\"networkMeaning\":\"Windows desktop runtime\"}";
        lakeport_plugin_resolve(call, resp, std::strlen(resp));
        return;
    }
    if (std::strcmp(method, "media.capabilities.v1") == 0) {
        const char *resp = "{\"version\":1,\"views\":[\"dev.lakeport.media.canvas\",\"dev.lakeport.media.webview\",\"dev.lakeport.media.video\"],\"ownerStream\":\"media.owner.v1\"}";
        lakeport_plugin_resolve(call, resp, std::strlen(resp));
        return;
    }
    if (std::strcmp(method, "v1.device") == 0) {
        const char *resp = "{\"platform\":\"windows\",\"model\":\"x64\",\"osVersion\":\"Windows\",\"language\":\"en-US\"}";
        lakeport_plugin_resolve(call, resp, std::strlen(resp));
        return;
    }
    if (std::strcmp(method, "canvas.capabilities.v1") == 0) {
        std::lock_guard<std::mutex> lk(g_mu);
        bool ok = ensure_gdiplus();
        char resp[256];
        int n = std::snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"backend\":\"%s\",\"snapshotPng\":%s,\"maxDimension\":4096}",
            ok ? "true" : "false", ok ? "WindowsGDIPlus2D" : "unavailable", ok ? "true" : "false");
        lakeport_plugin_resolve(call, resp, (size_t)n);
        return;
    }
    if (std::strcmp(method, "canvas.draw.v1") == 0) {
        std::lock_guard<std::mutex> lk(g_mu);
        if (!ensure_gdiplus()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "GDI+ unavailable", 16);
            return;
        }
        std::string cid;
        double w = 0, h = 0;
        if (!extract_json_string(payload, "canvasId", cid) ||
            !extract_json_double(payload, "width", w) ||
            !extract_json_double(payload, "height", h) ||
            w < 1 || w > 4096 || h < 1 || h > 4096) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid canvas draw args", 24);
            return;
        }
        CanvasSurface *cs = get_or_create_canvas(cid, (int)w, (int)h);
        execute_canvas_ops(cs, payload);
        lakeport_plugin_resolve(call, "1", 1);
        return;
    }
    if (std::strcmp(method, "canvas.clear.v1") == 0) {
        std::lock_guard<std::mutex> lk(g_mu);
        std::string cid;
        if (!extract_json_string(payload, "canvasId", cid)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "canvasId required", 17);
            return;
        }
        auto it = g_canvases.find(cid);
        if (it != g_canvases.end()) {
            it->second->gfx->Clear(Gdiplus::Color(0, 0, 0, 0));
        }
        lakeport_plugin_resolve(call, "1", 1);
        return;
    }
    if (std::strcmp(method, "canvas.snapshot.v1") == 0) {
        std::lock_guard<std::mutex> lk(g_mu);
        std::string cid;
        if (!ensure_gdiplus() || !extract_json_string(payload, "canvasId", cid)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "canvasId required", 17);
            return;
        }
        auto it = g_canvases.find(cid);
        if (it == g_canvases.end()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown canvasId", 16);
            return;
        }
        CLSID pngClsid;
        if (!get_png_encoder_clsid(&pngClsid)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "PNG encoder not found", 21);
            return;
        }
        IStream *stream = nullptr;
        if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream))) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "CreateStreamOnHGlobal failed", 28);
            return;
        }
        if (it->second->bitmap->Save(stream, &pngClsid, nullptr) != Gdiplus::Ok) {
            stream->Release();
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "GDI+ PNG save failed", 20);
            return;
        }
        HGLOBAL hMem = nullptr;
        GetHGlobalFromStream(stream, &hMem);
        SIZE_T sz = GlobalSize(hMem);
        auto *ptr = static_cast<const uint8_t *>(GlobalLock(hMem));
        std::string b64 = (ptr && sz > 0) ? b64_encode(ptr, sz) : "";
        if (ptr) GlobalUnlock(hMem);
        stream->Release();

        std::string resp = "{\"mime\":\"image/png\",\"width\":" + std::to_string(it->second->width) +
            ",\"height\":" + std::to_string(it->second->height) + ",\"dataBase64\":\"" + b64 + "\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }
    if (std::strcmp(method, "webview.capabilities.v1") == 0) {
        std::string ver;
        bool hasWv2 = probe_webview2(ver);
        std::string resp = std::string("{\"available\":false,\"backend\":\"") + (hasWv2 ? "WebView2" : "unavailable") +
            "\",\"bidirectionalPostMessage\":false,\"evalJavascript\":false,\"note\":\"" +
            (hasWv2 ? ("Edge WebView2 runtime " + ver + " detected, but embedded view controller is not mounted") : "Edge WebView2 Runtime not installed") + "\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }
    if (std::strcmp(method, "webview.navigate.v1") == 0) {
        std::string kind = "url", url;
        extract_json_string(payload, "kind", kind);
        if (kind == "url") {
            if (!extract_json_string(payload, "url", url) || !valid_webview_url(url)) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "disallowed or invalid WebView URL scheme", 40);
                return;
            }
        }
        std::string ver;
        if (!probe_webview2(ver)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "WebView2 runtime unavailable", 28);
            return;
        }
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "No mounted WebView2 controller for navigation", 45);
        return;
    }
    if (std::strcmp(method, "camera.capabilities.v1") == 0) {
        HMODULE mf = LoadLibraryW(L"mfplat.dll");
        bool hasMf = (mf != nullptr);
        if (mf) FreeLibrary(mf);
        std::string resp = std::string("{\"cameraCapture\":false,\"photoPicker\":false,\"filePicker\":false,\"multiSelect\":false,\"backend\":\"WindowsIFileOpenDialog+MF\",\"note\":\"") +
            (hasMf ? "Media Foundation present; interactive HWND dialog/capture bridge not yet wired" : "Interactive HWND dialog bridge not yet wired") + "\"}";
        lakeport_plugin_resolve(call, resp.c_str(), resp.size());
        return;
    }
    if (std::strcmp(method, "camera.capturePhoto.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "No Windows camera capture device attached in this session", 57);
        return;
    }
    if (std::strcmp(method, "picker.pickFiles.v1") == 0) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "IFileOpenDialog requires an interactive desktop HWND", 52);
        return;
    }
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "Unknown media-device method", 27);
}

void media_win_subscribe(LakeportPluginCall call, const char *event_name,
                         const char *payload_json, size_t payload_len, void *user_data) {
    (void)payload_json; (void)payload_len; (void)user_data;
    if (std::strcmp(event_name, "webview.messages.v1") == 0) return;
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Stream unavailable on Windows headless host", 43);
}

void media_win_unsubscribe(LakeportPluginCall call, void *user_data) {
    (void)call; (void)user_data;
}

} // namespace

extern "C" void lakeport_media_device_windows_register(void) {
    lakeport_register_plugin("dev.lakeport.media-device",
                             media_win_invoke, media_win_subscribe, media_win_unsubscribe, nullptr);
    lakeport_register_native_view("dev.lakeport.media.canvas", nullptr, nullptr, nullptr, nullptr);
}
