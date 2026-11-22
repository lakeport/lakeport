// Lakeport Windows x64 — Direct2D / DirectWrite / WIC / DWM / WinHTTP link check.
//
// Proves an MSVC-target C++ TU (x86_64-pc-windows-msvc, MSVC + Windows SDK headers,
// -fno-exceptions -fno-rtti, no C++ runtime usage) links with the Lean 4.35 toolchain's
// clang/ld.lld in MinGW mode against the SDK import libraries, and that the resulting .exe
// actually creates the factories at runtime. Prints one JSON line; exit 0 iff all HRESULTs pass.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <d2d1.h>
#include <dwmapi.h>
#include <dwrite.h>
#include <shellapi.h>
#include <wincodec.h>
#include <winhttp.h>
#include <stdio.h>

int main(void) {
    HRESULT hco = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);  // ole32
    ID2D1Factory *d2d = nullptr;
    HRESULT hd2d = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, __uuidof(ID2D1Factory), nullptr,
                                     reinterpret_cast<void **>(&d2d));  // d2d1
    IDWriteFactory *dw = nullptr;
    HRESULT hdw = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory),
                                      reinterpret_cast<IUnknown **>(&dw));  // dwrite
    IDWriteTextFormat *tf = nullptr;
    HRESULT htf = dw ? dw->CreateTextFormat(L"Segoe UI", nullptr, DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL,
                                            DWRITE_FONT_STRETCH_NORMAL, 14.0f, L"en-us", &tf)
                     : E_FAIL;
    IWICImagingFactory *wic = nullptr;
    HRESULT hwic = CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IWICImagingFactory),
                                    reinterpret_cast<void **>(&wic));  // ole32 + windowscodecs (WIC CLSID/IID)
    IWICBitmap *bmp = nullptr;
    HRESULT hbmp = wic ? wic->CreateBitmap(4, 4, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &bmp) : E_FAIL;
    BOOL comp = FALSE;
    HRESULT hdwm = DwmIsCompositionEnabled(&comp);           // dwmapi
    BOOL http = WinHttpCheckPlatform();                      // winhttp
    int cx = GetSystemMetrics(SM_CXSCREEN);                  // user32
    HDC dc = GetDC(nullptr);
    int bpp = dc ? GetDeviceCaps(dc, BITSPIXEL) : 0;         // gdi32
    if (dc) ReleaseDC(nullptr, dc);
    int argc_w = 0;
    LPWSTR *argv_w = CommandLineToArgvW(GetCommandLineW(), &argc_w);  // shell32
    if (argv_w) LocalFree(argv_w);

    printf("{\"co\":%ld,\"d2d1\":%ld,\"dwrite\":%ld,\"text_format\":%ld,\"wic\":%ld,\"wic_bitmap\":%ld,"
           "\"dwm\":%ld,\"dwm_composition\":%d,\"winhttp_platform\":%d,\"screen_cx\":%d,\"bpp\":%d,\"argc\":%d}\n",
           (long)hco, (long)hd2d, (long)hdw, (long)htf, (long)hwic, (long)hbmp, (long)hdwm, comp ? 1 : 0,
           http ? 1 : 0, cx, bpp, argc_w);

    if (bmp) bmp->Release();
    if (wic) wic->Release();
    if (tf) tf->Release();
    if (dw) dw->Release();
    if (d2d) d2d->Release();
    if (SUCCEEDED(hco)) CoUninitialize();
    bool ok = SUCCEEDED(hd2d) && SUCCEEDED(hdw) && SUCCEEDED(htf) && SUCCEEDED(hwic) && SUCCEEDED(hbmp) &&
              SUCCEEDED(hdwm) && argc_w >= 1;
    return ok ? 0 : 1;
}
