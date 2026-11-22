/* Production Direct2D painter filter + backdrop-filter runtime pixel test (DPR 2 vs Chrome 156 oracle). */
#define NOMINMAX
#include <windows.h>
#include <wincodec.h>
#include <d2d1.h>
#include <dwrite.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "render_d2d.h"
#include "text_dwrite.h"
#include "layout_native.h"
#include "lpcss_native.h"
#include "../../lakeport-host/native/native_style_engine.h"

extern "C" void filter_d2d_populate_mirror(LpViewMirror *mirror);

static void need_hr(HRESULT hr, const char *what) {
    if (FAILED(hr)) {
        fprintf(stderr, "FILTER_D2D_ERROR %s hr=%08lx\n", what, (unsigned long)hr);
        exit(2);
    }
}

static int g_checks = 0, g_failures = 0, g_max_delta = 0;

static void check_px(const uint8_t *bgra, int w, int x, int y,
                     int er, int eg, int eb, int tol, const char *label) {
    const uint8_t *p = bgra + (size_t)y * (size_t)w * 4u + (size_t)x * 4u;
    int b = p[0], g = p[1], r = p[2];
    int dr = abs(r - er), dg = abs(g - eg), db = abs(b - eb);
    int d = dr > dg ? dr : dg;
    if (db > d) d = db;
    g_checks++;
    if (d > g_max_delta) g_max_delta = d;
    if (d > tol) {
        g_failures++;
        printf("FAIL %-38s actual=(%3d,%3d,%3d) chrome=(%3d,%3d,%3d) delta=%d tol=%d\n",
               label, r, g, b, er, eg, eb, d, tol);
    } else {
        printf("OK   %-38s actual=(%3d,%3d,%3d) chrome=(%3d,%3d,%3d) delta=%d tol=%d\n",
               label, r, g, b, er, eg, eb, d, tol);
    }
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s <oracle.lpcss>\n", argv[0]);
        return 2;
    }
    need_hr(CoInitializeEx(NULL, COINIT_MULTITHREADED), "CoInitializeEx");
    IWICImagingFactory *wic = NULL;
    ID2D1Factory *factory = NULL;
    need_hr(CoCreateInstance(CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic)), "WIC");
    need_hr(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &factory), "D2D1Factory");

    FILE *f = fopen(argv[1], "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", argv[1]); return 2; }
    fseek(f, 0, SEEK_END);
    size_t len = (size_t)ftell(f);
    rewind(f);
    unsigned char *bytes = (unsigned char *)malloc(len);
    if (fread(bytes, 1, len, f) != len) return 2;
    fclose(f);

    const float css_w = 480.0f, css_h = 360.0f, dpr = 2.0f;
    const int pw = (int)(css_w * dpr), ph = (int)(css_h * dpr);

    LpTextMeasurer *tm = lp_measurer_create(dpr, 1.0f);
    LpNativeHostCallbacks cb = lp_measurer_dwrite_callbacks(tm);
    LpNativeError err = {};
    LpNativeEngine *engine = NULL;
    LpNativeStylesheet *sheet = NULL;
    if (lp_native_engine_create(&cb, &engine, &err) != LP_NATIVE_READY) {
        fprintf(stderr, "engine_create failed: %s\n", err.message);
        return 2;
    }
    if (lp_native_stylesheet_parse(bytes, len, &sheet, &err) != LP_NATIVE_READY) {
        fprintf(stderr, "stylesheet_parse failed: %s\n", err.message);
        return 2;
    }
    free(bytes);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    filter_d2d_populate_mirror(&mirror);

    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, 0 };
    LpNativeFrameRequest req = {};
    req.host_epoch = LpEpoch{ 1, 1, 1 };
    req.mirror = &mirror;
    req.stylesheet = sheet;
    req.viewport = lp_viewport_make(css_w, css_h, dpr, 1.0f, false);
    req.interaction = &inter;
    LpNativeFrame *frame = NULL;
    if (lp_native_frame_build(engine, &req, &frame, NULL, &err) != LP_NATIVE_READY) {
        fprintf(stderr, "frame_build failed: %s\n", err.message);
        return 2;
    }

    IWICBitmap *bmp = NULL;
    need_hr(wic->CreateBitmap((UINT)pw, (UINT)ph, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnLoad, &bmp), "CreateBitmap");
    D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
        D2D1_RENDER_TARGET_TYPE_SOFTWARE,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
        96.0f * dpr, 96.0f * dpr);
    ID2D1RenderTarget *rt = NULL;
    need_hr(factory->CreateWicBitmapRenderTarget(bmp, props, &rt), "CreateWicBitmapRenderTarget");

    LpwPaintCtx ctx = {};
    ctx.factory = factory;
    ctx.rt = rt;
    ctx.measurer = tm;
    ctx.mirror = lp_native_frame_mirror(frame);
    ctx.doc = lp_native_frame_document(frame);
    ctx.frame = frame;
    ctx.inter = &inter;
    ctx.vp = req.viewport;
    ctx.headless = true;
    ctx.ghost_id = -1;

    rt->BeginDraw();
    bool ok = lpw_render_scene(&ctx, css_w, css_h);
    need_hr(rt->EndDraw(), "EndDraw");
    if (!ok) { fprintf(stderr, "lpw_render_scene returned false\n"); return 2; }

    uint8_t *px = (uint8_t *)malloc((size_t)pw * (size_t)ph * 4u);
    need_hr(bmp->CopyPixels(NULL, (UINT)(pw * 4), (UINT)(pw * ph * 4), px), "CopyPixels");

    /* Exact Chrome 156 DPR=2 pixel oracle reference values (exact same 18 probes as Linux Cairo oracle) */
    check_px(px, pw,  55*2,  55*2, 255, 130,  65, 1, "brightness(1.3)");
    check_px(px, pw, 145*2,  55*2, 236,  86,  11, 1, "contrast(1.5)");
    check_px(px, pw, 235*2,  55*2, 118, 118, 118, 1, "grayscale(1)");
    check_px(px, pw, 325*2,  55*2, 165, 147, 114, 1, "sepia(1)");
    check_px(px, pw, 415*2,  55*2,  50, 146,  35, 1, "hue-rotate(90deg)");
    check_px(px, pw,  55*2, 155*2, 255,  82,   0, 1, "saturate(2)");
    check_px(px, pw, 145*2, 155*2,  55, 155, 205, 1, "invert(1)");
    check_px(px, pw, 235*2, 155*2, 228, 178, 152, 2, "opacity(0.5)");
    check_px(px, pw, 325*2, 155*2, 200, 100,  50, 1, "blur(4px) center");
    check_px(px, pw, 360*2, 155*2, 229, 181, 158, 4, "blur(4px) right edge x=360");
    check_px(px, pw, 364*2, 155*2, 248, 234, 228, 4, "blur(4px) tail x=364");
    check_px(px, pw, 415*2, 155*2, 200, 100,  50, 1, "drop-shadow interior");
    check_px(px, pw, 454*2, 155*2, 118, 118, 255, 5, "drop-shadow right tail x=454");
    check_px(px, pw, 415*2, 194*2, 118, 118, 255, 5, "drop-shadow bottom tail y=194");
    check_px(px, pw, 170*2, 280*2, 255,  82,  82, 3, "backdrop-filter left red zone");
    check_px(px, pw, 235*2, 280*2, 174, 103, 178, 6, "backdrop-filter split seam x=235");
    check_px(px, pw, 300*2, 280*2,  81, 123, 255, 3, "backdrop-filter right blue zone");
    check_px(px, pw, 141*2, 246*2, 220,  40,  40, 3, "backdrop-filter outside rounded corner");

    printf("WINDOWS_D2D_FILTER_ORACLE probes=%d failures=%d max_delta=%d\n",
           g_checks, g_failures, g_max_delta);

    free(px);
    rt->Release();
    bmp->Release();
    lp_native_frame_release(frame);
    lp_mirror_free(&mirror);
    lp_native_stylesheet_release(sheet);
    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    factory->Release();
    wic->Release();
    CoUninitialize();
    return g_failures ? 1 : 0;
}
