/* Production Direct2D painter CSS Transforms 1 & 2 runtime pixel test (DPR 2 vs Chrome 156 oracle). */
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

extern "C" void transform3d_d2d_populate_mirror(LpViewMirror *mirror);

static void need_hr(HRESULT hr, const char *what) {
    if (FAILED(hr)) {
        fprintf(stderr, "TRANSFORM3D_D2D_ERROR %s hr=%08lx\n", what, (unsigned long)hr);
        exit(2);
    }
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <oracle.lpcss> <out.bgra>\n", argv[0]);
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
    transform3d_d2d_populate_mirror(&mirror);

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

    FILE *out = fopen(argv[2], "wb");
    if (!out) { fprintf(stderr, "cannot open %s\n", argv[2]); return 2; }
    if (fwrite(px, 1, (size_t)pw * (size_t)ph * 4u, out) != (size_t)pw * (size_t)ph * 4u) {
        fprintf(stderr, "short write to %s\n", argv[2]);
        fclose(out);
        return 2;
    }
    fclose(out);
    printf("WINDOWS_D2D_TRANSFORM3D_RENDER_OK %dx%d\n", pw, ph);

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
    return 0;
}
