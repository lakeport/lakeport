/*
 * Lakeport Desktop (Windows) — Direct2D + DirectWrite painter & CSS animation engine. See render_d2d.h.
 *
 * Coordinate model: every length is a CSS px == one Direct2D DIP. Headless WIC targets run at 96 DPI
 * (1 DIP == 1 device pixel); the HWND target is set to the monitor DPI so the same DIP scene is
 * rasterised at native resolution (per-monitor DPI awareness v2).
 */
#include "render_d2d.h"
#include <d2d1_1.h>

#include <ctype.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wincodec.h>

#include "effects_win.h"
#include "lp_native_pure.h"
#include "lp_shadow_native.h"
#include "lp_filter_native.h"
#include "lp_mask_native.h"
#include "lp_transform3d_native.h"
#include "lp_clip_path_native.h"
#include "svg_d2d.h"
#include "text_dwrite.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

template <class T> static inline void safe_release(T *&p) {
    if (p) {
        p->Release();
        p = NULL;
    }
}

static inline float fmaxf_(float a, float b) { return a > b ? a : b; }
static inline float fminf_(float a, float b) { return a < b ? a : b; }

static inline D2D1_COLOR_F to_color(LpColor c, float alpha_mul) {
    D2D1_COLOR_F o;
    o.r = (float)((c >> 16) & 0xFFu) / 255.0f;
    o.g = (float)((c >> 8) & 0xFFu) / 255.0f;
    o.b = (float)(c & 0xFFu) / 255.0f;
    o.a = ((float)((c >> 24) & 0xFFu) / 255.0f) * alpha_mul;
    return o;
}

static inline bool is_translation_only(const D2D1_MATRIX_3X2_F &m) {
    return m._11 == 1.0f && m._22 == 1.0f && m._12 == 0.0f && m._21 == 0.0f;
}

static inline D2D1_MATRIX_3X2_F mat_mul(const D2D1_MATRIX_3X2_F &a, const D2D1_MATRIX_3X2_F &b) {
    D2D1::Matrix3x2F r;
    r.SetProduct(*D2D1::Matrix3x2F::ReinterpretBaseType(&a), *D2D1::Matrix3x2F::ReinterpretBaseType(&b));
    return r;
}

static inline D2D1_MATRIX_3X2_F mat_translate(float x, float y) {
    return D2D1::Matrix3x2F::Translation(x, y);
}

/* Paint helpers resolve semantics only against this paint's pinned canonical mirror.
 * Nested paints restore the outer mirror before returning. */
static thread_local const LpViewMirror *paint_mirror;
struct PaintMirrorScope {
 const LpViewMirror *prior;
 explicit PaintMirrorScope(const LpViewMirror *m):prior(paint_mirror){paint_mirror=m;}
 ~PaintMirrorScope(){paint_mirror=prior;}
};
static const LpElementValue *paint_element(const LpLayoutNode *n) {
 const LpMirrorNode *m=n && n->id>=0 && paint_mirror?lp_mirror_get(paint_mirror,n->mirror_id):nullptr;
 return m?m->element:nullptr;
}
/* ==============================================================================================
 * 2. Geometry helpers
 * ============================================================================================== */

typedef struct {
    uint8_t *pixels; /* 32bppPBGRA (w * h * 4 bytes) */
    uint32_t delay_ms;
} LpwImgFrame;

typedef enum {
    LPW_IMG_LOADING = 0,
    LPW_IMG_READY   = 1,
    LPW_IMG_FAILED  = 2
} LpwImgState;

typedef struct {
    char        *key;
    char        *url;
    LpwImgState  state;
    UINT         w;
    UINT         h;
    LpwImgFrame *frames;
    uint32_t     frame_count;
    uint32_t     total_duration_ms;
    double       anim_epoch_ms;
    bool         has_anim_epoch;
    bool         no_exif;
    HANDLE       worker;
} LpwImgEntry;

static SRWLOCK            g_img_lock       = SRWLOCK_INIT;
static CONDITION_VARIABLE g_img_cv         = CONDITION_VARIABLE_INIT;
static LpwImgEntry      **g_img_entries    = NULL;
static size_t             g_img_count      = 0;
static size_t             g_img_cap        = 0;

/* Pure FIPS 180-4 SHA-256 for deterministic disk-cache keys */
static void lpw_sha256_hex(const uint8_t *data, size_t len, char out_hex[65]) {
    static const uint32_t K[64] = {
        0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
        0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
        0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
        0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
        0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
        0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
        0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
        0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffa,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
    };
    uint32_t H[8] = {
        0x6a09e667u,0xbb67ae85u,0x3c6ef372u,0xa54ff53au,
        0x510e527fu,0x9b05688cu,0x1f83d9abu,0x5be0cd19u
    };
    auto rotr = [](uint32_t x, uint32_t n) -> uint32_t { return (x >> n) | (x << (32u - n)); };
    size_t padded = ((len + 9u + 63u) / 64u) * 64u;
    uint8_t *msg = (uint8_t *)calloc(padded, 1);
    if (!msg) { out_hex[0] = '\0'; return; }
    if (len > 0) memcpy(msg, data, len);
    msg[len] = 0x80u;
    uint64_t bits = (uint64_t)len * 8ull;
    for (int i = 0; i < 8; i++) msg[padded - 1u - (size_t)i] = (uint8_t)(bits >> (i * 8));
    for (size_t off = 0; off < padded; off += 64u) {
        uint32_t W[64];
        for (int i = 0; i < 16; i++) {
            const uint8_t *p = msg + off + (size_t)i * 4u;
            W[i] = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
        }
        for (int i = 16; i < 64; i++) {
            uint32_t s0 = rotr(W[i - 15], 7) ^ rotr(W[i - 15], 18) ^ (W[i - 15] >> 3);
            uint32_t s1 = rotr(W[i - 2], 17) ^ rotr(W[i - 2], 19) ^ (W[i - 2] >> 10);
            W[i] = W[i - 16] + s0 + W[i - 7] + s1;
        }
        uint32_t a = H[0], b = H[1], c = H[2], d = H[3], e = H[4], f = H[5], g = H[6], h = H[7];
        for (int i = 0; i < 64; i++) {
            uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            uint32_t ch = (e & f) ^ ((~e) & g);
            uint32_t t1 = h + S1 + ch + K[i] + W[i];
            uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + maj;
            h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
        }
        H[0] += a; H[1] += b; H[2] += c; H[3] += d; H[4] += e; H[5] += f; H[6] += g; H[7] += h;
    }
    free(msg);
    static const char hex[] = "0123456789abcdef";
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 8; j++) {
            out_hex[i * 8 + j] = hex[(H[i] >> (28 - j * 4)) & 0xFu];
        }
    }
    out_hex[64] = '\0';
}

static void resolve_img_cache_dir(char out[1024]) {
    const char *ov = getenv("LAKEPORT_IMG_CACHE_DIR");
    if (ov && *ov) {
        snprintf(out, 1024, "%s", ov);
        return;
    }
    wchar_t wlocal[MAX_PATH * 2];
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", wlocal, (DWORD)(sizeof(wlocal) / sizeof(wlocal[0])));
    char *local = NULL;
    if (n > 0 && n < sizeof(wlocal) / sizeof(wlocal[0])) {
        local = lpw_wide_to_utf8(wlocal);
    } else {
        DWORD tn = GetTempPathW((DWORD)(sizeof(wlocal) / sizeof(wlocal[0])), wlocal);
        local = tn > 0 ? lpw_wide_to_utf8(wlocal) : _strdup(".");
    }
    snprintf(out, 1024, "%s\\Lakeport\\ImgCache", local);
    free(local);
}

static void apply_exif_bgra(uint8_t **io_pixels, UINT *io_w, UINT *io_h, int orient) {
    if (!io_pixels || !*io_pixels || orient <= 1 || orient > 8) return;
    UINT sw = *io_w, sh = *io_h;
    if (sw == 0 || sh == 0) return;
    bool swap_wh = (orient >= 5 && orient <= 8);
    UINT dw = swap_wh ? sh : sw;
    UINT dh = swap_wh ? sw : sh;
    uint32_t *dst = (uint32_t *)malloc((size_t)dw * (size_t)dh * 4u);
    if (!dst) return;
    const uint32_t *src = (const uint32_t *)(*io_pixels);
    for (UINT y = 0; y < dh; y++) {
        for (UINT x = 0; x < dw; x++) {
            UINT sx = x, sy = y;
            switch (orient) {
                case 2: sx = sw - 1u - x; sy = y; break;
                case 3: sx = sw - 1u - x; sy = sh - 1u - y; break;
                case 4: sx = x;           sy = sh - 1u - y; break;
                case 5: sx = y;           sy = x; break;
                case 6: sx = y;           sy = sh - 1u - x; break;
                case 7: sx = sw - 1u - y; sy = sh - 1u - x; break;
                case 8: sx = sw - 1u - y; sy = x; break;
                default: break;
            }
            dst[(size_t)y * dw + x] = src[(size_t)sy * sw + sx];
        }
    }
    free(*io_pixels);
    *io_pixels = (uint8_t *)dst;
    *io_w = dw;
    *io_h = dh;
}

static uint32_t mqr_u32(IWICMetadataQueryReader *mqr, const wchar_t *query, uint32_t def_val) {
    if (!mqr) return def_val;
    PROPVARIANT pv;
    PropVariantInit(&pv);
    uint32_t res = def_val;
    if (SUCCEEDED(mqr->GetMetadataByName(query, &pv))) {
        switch (pv.vt) {
            case VT_UI1: res = pv.bVal; break;
            case VT_UI2: res = pv.uiVal; break;
            case VT_UI4: res = pv.ulVal; break;
            case VT_I2:  if (pv.iVal >= 0) res = (uint32_t)pv.iVal; break;
            case VT_I4:  if (pv.lVal >= 0) res = (uint32_t)pv.lVal; break;
            default: break;
        }
        PropVariantClear(&pv);
    }
    return res;
}

static bool decode_wic_frames(const uint8_t *bytes, size_t len,
                              UINT *out_w, UINT *out_h,
                              LpwImgFrame **out_frames, uint32_t *out_frame_count,
                              uint32_t *out_total_ms, bool apply_exif = true) {
    *out_w = *out_h = 0;
    *out_frames = NULL;
    *out_frame_count = 0;
    *out_total_ms = 0;
    if (!bytes || len == 0 || len > (64u << 20)) return false;

    HRESULT hr_co = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    bool need_uninit = SUCCEEDED(hr_co);

    IWICImagingFactory *wic = NULL;
    IWICStream *stream = NULL;
    IWICBitmapDecoder *dec = NULL;
    bool ok = false;
    UINT fcnt = 0;

    if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic))) || !wic) {
        goto done;
    }
    if (FAILED(wic->CreateStream(&stream)) || !stream) goto done;
    if (FAILED(stream->InitializeFromMemory((BYTE *)bytes, (DWORD)len))) goto done;
    if (FAILED(wic->CreateDecoderFromStream(stream, NULL, WICDecodeMetadataCacheOnDemand, &dec)) || !dec) goto done;

    if (FAILED(dec->GetFrameCount(&fcnt)) || fcnt == 0) goto done;

    if (fcnt == 1) {
        IWICBitmapFrameDecode *frame = NULL;
        if (FAILED(dec->GetFrame(0, &frame)) || !frame) goto done;
        int orient = apply_exif ? lp_img_parse_exif_orientation(bytes, len) : 1;
        if (apply_exif && orient == 1) {
            IWICMetadataQueryReader *fmqr = NULL;
            if (SUCCEEDED(frame->GetMetadataQueryReader(&fmqr)) && fmqr) {
                uint32_t q = mqr_u32(fmqr, L"/app1/ifd/{ushort=274}", 0);
                if (q == 0) q = mqr_u32(fmqr, L"/ifd/{ushort=274}", 0);
                if (q >= 1 && q <= 8) orient = (int)q;
                fmqr->Release();
            }
        }
        IWICFormatConverter *conv = NULL;
        UINT iw = 0, ih = 0;
        uint8_t *pixels = NULL;
        if (SUCCEEDED(wic->CreateFormatConverter(&conv)) && conv) {
            if (SUCCEEDED(conv->Initialize(frame, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone,
                                           NULL, 0.0, WICBitmapPaletteTypeCustom)) &&
                SUCCEEDED(conv->GetSize(&iw, &ih)) && iw > 0 && ih > 0 && iw <= 8192 && ih <= 8192) {
                UINT stride = iw * 4u;
                size_t total = (size_t)stride * (size_t)ih;
                pixels = (uint8_t *)malloc(total);
                if (pixels && FAILED(conv->CopyPixels(NULL, stride, (UINT)total, pixels))) {
                    free(pixels);
                    pixels = NULL;
                }
            }
            conv->Release();
        }
        frame->Release();
        if (!pixels) goto done;
        if (apply_exif) apply_exif_bgra(&pixels, &iw, &ih, orient);
        LpwImgFrame *fr = (LpwImgFrame *)calloc(1, sizeof(LpwImgFrame));
        if (!fr) { free(pixels); goto done; }
        fr[0].pixels = pixels;
        fr[0].delay_ms = 100u;
        *out_w = iw;
        *out_h = ih;
        *out_frames = fr;
        *out_frame_count = 1u;
        *out_total_ms = 100u;
        ok = true;
    } else {
        if (fcnt > 256u) fcnt = 256u;
        UINT cw = 0, ch = 0;
        IWICMetadataQueryReader *dmqr = NULL;
        if (SUCCEEDED(dec->GetMetadataQueryReader(&dmqr)) && dmqr) {
            cw = (UINT)mqr_u32(dmqr, L"/logscrdesc/Width", 0);
            ch = (UINT)mqr_u32(dmqr, L"/logscrdesc/Height", 0);
            dmqr->Release();
        }
        if (cw == 0 || ch == 0) {
            IWICBitmapFrameDecode *f0 = NULL;
            if (SUCCEEDED(dec->GetFrame(0, &f0)) && f0) {
                f0->GetSize(&cw, &ch);
                f0->Release();
            }
        }
        if (cw == 0 || ch == 0 || cw > 4096u || ch > 4096u) goto done;
        size_t canvas_bytes = (size_t)cw * (size_t)ch * 4u;
        uint8_t *comp = (uint8_t *)calloc(canvas_bytes, 1);
        uint8_t *prev = (uint8_t *)calloc(canvas_bytes, 1);
        LpwImgFrame *frames = (LpwImgFrame *)calloc(fcnt, sizeof(LpwImgFrame));
        if (!comp || !prev || !frames) {
            free(comp); free(prev); free(frames);
            goto done;
        }
        uint32_t valid = 0, total_ms = 0;
        for (UINT fi = 0; fi < fcnt; fi++) {
            IWICBitmapFrameDecode *fr = NULL;
            if (FAILED(dec->GetFrame(fi, &fr)) || !fr) break;
            UINT fw = 0, fh = 0;
            fr->GetSize(&fw, &fh);
            UINT fx = 0, fy = 0, disposal = 0, delay_ms = 100u;
            IWICMetadataQueryReader *fmqr = NULL;
            if (SUCCEEDED(fr->GetMetadataQueryReader(&fmqr)) && fmqr) {
                fx = (UINT)mqr_u32(fmqr, L"/imgdesc/Left", 0);
                fy = (UINT)mqr_u32(fmqr, L"/imgdesc/Top", 0);
                uint32_t d_cs = mqr_u32(fmqr, L"/grctlext/Delay", 10u);
                delay_ms = d_cs * 10u;
                if (delay_ms < 11u) delay_ms = 100u;
                disposal = (UINT)mqr_u32(fmqr, L"/grctlext/Disposal", 0);
                fmqr->Release();
            }
            IWICFormatConverter *conv = NULL;
            uint8_t *fbuf = NULL;
            if (fw > 0 && fh > 0 && fw <= 4096u && fh <= 4096u &&
                SUCCEEDED(wic->CreateFormatConverter(&conv)) && conv) {
                if (SUCCEEDED(conv->Initialize(fr, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone,
                                               NULL, 0.0, WICBitmapPaletteTypeCustom))) {
                    size_t fb_sz = (size_t)fw * (size_t)fh * 4u;
                    fbuf = (uint8_t *)malloc(fb_sz);
                    if (fbuf && FAILED(conv->CopyPixels(NULL, fw * 4u, (UINT)fb_sz, fbuf))) {
                        free(fbuf);
                        fbuf = NULL;
                    }
                }
                conv->Release();
            }
            fr->Release();
            if (!fbuf) break;

            if (disposal == 3u) memcpy(prev, comp, canvas_bytes);
            /* Premultiplied source-over onto composition canvas */
            for (UINT y = 0; y < fh && (fy + y) < ch; y++) {
                uint8_t *drow = comp + ((size_t)(fy + y) * cw + fx) * 4u;
                const uint8_t *srow = fbuf + ((size_t)y * fw) * 4u;
                for (UINT x = 0; x < fw && (fx + x) < cw; x++) {
                    const uint8_t *sp = srow + (size_t)x * 4u;
                    uint8_t *dp = drow + (size_t)x * 4u;
                    uint8_t sa = sp[3];
                    if (sa == 255u) {
                        memcpy(dp, sp, 4);
                    } else if (sa > 0u) {
                        uint32_t inv = 255u - sa;
                        for (int c = 0; c < 4; c++) {
                            uint32_t v = (uint32_t)sp[c] + ((uint32_t)dp[c] * inv + 127u) / 255u;
                            dp[c] = (uint8_t)(v > 255u ? 255u : v);
                        }
                    }
                }
            }
            free(fbuf);

            uint8_t *snap = (uint8_t *)malloc(canvas_bytes);
            if (!snap) break;
            memcpy(snap, comp, canvas_bytes);
            frames[valid].pixels = snap;
            frames[valid].delay_ms = delay_ms;
            total_ms += delay_ms;
            valid++;

            if (disposal == 2u) {
                for (UINT y = 0; y < fh && (fy + y) < ch; y++) {
                    uint8_t *drow = comp + ((size_t)(fy + y) * cw + fx) * 4u;
                    UINT clear_w = (fx + fw <= cw) ? fw : (cw - fx);
                    memset(drow, 0, (size_t)clear_w * 4u);
                }
            } else if (disposal == 3u) {
                memcpy(comp, prev, canvas_bytes);
            }
        }
        free(comp);
        free(prev);
        if (valid == 0) {
            free(frames);
            goto done;
        }
        *out_w = cw;
        *out_h = ch;
        *out_frames = frames;
        *out_frame_count = valid;
        *out_total_ms = total_ms > 0 ? total_ms : 100u;
        ok = true;
    }

done:
    if (dec) dec->Release();
    if (stream) stream->Release();
    if (wic) wic->Release();
    if (need_uninit) CoUninitialize();
    return ok;
}

typedef struct {
    HWND hwnd;
    UINT msg;
} LpwImgWakeTarget;

static LpwImgWakeTarget g_img_wake_targets[16] = {};
static size_t           g_img_wake_count = 0;

void lpw_img_register_wake_hwnd(void *hwnd, uint32_t msg) {
    if (!hwnd) return;
    HWND h = (HWND)hwnd;
    AcquireSRWLockExclusive(&g_img_lock);
    for (size_t i = 0; i < g_img_wake_count; i++) {
        if (g_img_wake_targets[i].hwnd == h) {
            g_img_wake_targets[i].msg = (UINT)msg;
            ReleaseSRWLockExclusive(&g_img_lock);
            return;
        }
    }
    if (g_img_wake_count < 16) {
        g_img_wake_targets[g_img_wake_count].hwnd = h;
        g_img_wake_targets[g_img_wake_count].msg = (UINT)msg;
        g_img_wake_count++;
    }
    ReleaseSRWLockExclusive(&g_img_lock);
}

void lpw_img_unregister_wake_hwnd(void *hwnd) {
    if (!hwnd) return;
    HWND h = (HWND)hwnd;
    AcquireSRWLockExclusive(&g_img_lock);
    for (size_t i = 0; i < g_img_wake_count; i++) {
        if (g_img_wake_targets[i].hwnd == h) {
            g_img_wake_targets[i] = g_img_wake_targets[--g_img_wake_count];
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_img_lock);
}

static DWORD WINAPI lpw_img_http_worker(void *param) {
    LpwImgEntry *e = (LpwImgEntry *)param;
    uint8_t *raw = NULL;
    size_t raw_len = 0;
    char cache_dir[1024];
    resolve_img_cache_dir(cache_dir);
    lpw_ensure_dir_tree(cache_dir);
    char hex[65];
    lpw_sha256_hex((const uint8_t *)e->url, strlen(e->url), hex);
    char cache_path[1200];
    snprintf(cache_path, sizeof(cache_path), "%s\\%s.bin", cache_dir, hex);

    raw = lpw_read_file(cache_path, &raw_len);
    if (!raw) {
        if (lpw_http_fetch_bytes(e->url, &raw, &raw_len) && raw && raw_len > 0) {
            char tmp_path[1260];
            snprintf(tmp_path, sizeof(tmp_path), "%s.tmp.%lu", cache_path, (unsigned long)GetCurrentThreadId());
            if (lpw_write_file(tmp_path, raw, raw_len)) {
                wchar_t *wt = lpw_utf8_to_wide(tmp_path);
                wchar_t *wf = lpw_utf8_to_wide(cache_path);
                if (!MoveFileExW(wt, wf, MOVEFILE_REPLACE_EXISTING)) DeleteFileW(wt);
                free(wt); free(wf);
            }
        }
    }

    UINT iw = 0, ih = 0;
    LpwImgFrame *frames = NULL;
    uint32_t fcnt = 0, total_ms = 0;
    bool ok = raw && decode_wic_frames(raw, raw_len, &iw, &ih, &frames, &fcnt, &total_ms, !e->no_exif);
    free(raw);

    LpwImgWakeTarget wakes[16] = {};
    size_t wake_n = 0;
    AcquireSRWLockExclusive(&g_img_lock);
    if (ok) {
        e->w = iw;
        e->h = ih;
        e->frames = frames;
        e->frame_count = fcnt;
        e->total_duration_ms = total_ms;
        e->state = LPW_IMG_READY;
    } else {
        e->state = LPW_IMG_FAILED;
    }
    wake_n = g_img_wake_count;
    for (size_t i = 0; i < wake_n; i++) wakes[i] = g_img_wake_targets[i];
    WakeAllConditionVariable(&g_img_cv);
    ReleaseSRWLockExclusive(&g_img_lock);

    /* Event-driven wakeup for registered windows (replaces 40 Hz idle polling). */
    for (size_t i = 0; i < wake_n; i++) {
        if (wakes[i].hwnd && IsWindow(wakes[i].hwnd)) {
            PostMessageW(wakes[i].hwnd, wakes[i].msg, 0, 0);
        }
    }
    return 0;
}

static size_t lpw_acquire_img_entry(const char *exe_dir, const char *raw_img, bool async_http, bool apply_exif = true) {
    if (!raw_img || !*raw_img) return (size_t)-1;

    AcquireSRWLockExclusive(&g_img_lock);
    for (size_t i = 0; i < g_img_count; i++) {
        if (strcmp(g_img_entries[i]->key, raw_img) == 0 &&
            g_img_entries[i]->no_exif == !apply_exif) {
            ReleaseSRWLockExclusive(&g_img_lock);
            return i;
        }
    }
    if (g_img_count == g_img_cap) {
        size_t ncap = g_img_cap ? g_img_cap * 2 : 16;
        LpwImgEntry **grown = (LpwImgEntry **)realloc(g_img_entries, ncap * sizeof(LpwImgEntry *));
        if (!grown) {
            ReleaseSRWLockExclusive(&g_img_lock);
            return (size_t)-1;
        }
        g_img_entries = grown;
        g_img_cap = ncap;
    }
    LpwImgEntry *e = (LpwImgEntry *)calloc(1, sizeof(*e));
    if (!e) {
        ReleaseSRWLockExclusive(&g_img_lock);
        return (size_t)-1;
    }
    e->key = _strdup(raw_img);
    e->no_exif = !apply_exif;
    e->state = LPW_IMG_LOADING;
    size_t idx = g_img_count++;
    g_img_entries[idx] = e;
    ReleaseSRWLockExclusive(&g_img_lock);

    /* 1. data:image/...;base64,<payload> */
    if (strncmp(raw_img, "data:image/", 11) == 0) {
        const char *comma = strchr(raw_img, ',');
        uint8_t *raw = NULL;
        size_t raw_len = 0;
        bool ok = false;
        UINT iw = 0, ih = 0;
        LpwImgFrame *frames = NULL;
        uint32_t fcnt = 0, total_ms = 0;
        if (comma && lp_base64_decode(comma + 1, strlen(comma + 1), &raw, &raw_len)) {
            ok = decode_wic_frames(raw, raw_len, &iw, &ih, &frames, &fcnt, &total_ms, apply_exif);
            free(raw);
        }
        AcquireSRWLockExclusive(&g_img_lock);
        if (ok) {
            e->w = iw; e->h = ih; e->frames = frames; e->frame_count = fcnt; e->total_duration_ms = total_ms;
            e->state = LPW_IMG_READY;
        } else {
            e->state = LPW_IMG_FAILED;
        }
        WakeAllConditionVariable(&g_img_cv);
        ReleaseSRWLockExclusive(&g_img_lock);
        return idx;
    }

    /* 2. http:// or https:// (SHA-256 disk-cached; async worker in interactive UI) */
    if (strncmp(raw_img, "http://", 7) == 0 || strncmp(raw_img, "https://", 8) == 0) {
        e->url = _strdup(raw_img);
        char cache_dir[1024];
        resolve_img_cache_dir(cache_dir);
        char hex[65];
        lpw_sha256_hex((const uint8_t *)raw_img, strlen(raw_img), hex);
        char cache_path[1200];
        snprintf(cache_path, sizeof(cache_path), "%s\\%s.bin", cache_dir, hex);
        size_t cached_len = 0;
        uint8_t *cached = lpw_read_file(cache_path, &cached_len);
        if (cached) {
            UINT iw = 0, ih = 0;
            LpwImgFrame *frames = NULL;
            uint32_t fcnt = 0, total_ms = 0;
            bool ok = decode_wic_frames(cached, cached_len, &iw, &ih, &frames, &fcnt, &total_ms, apply_exif);
            free(cached);
            AcquireSRWLockExclusive(&g_img_lock);
            if (ok) {
                e->w = iw; e->h = ih; e->frames = frames; e->frame_count = fcnt; e->total_duration_ms = total_ms;
                e->state = LPW_IMG_READY;
                WakeAllConditionVariable(&g_img_cv);
                ReleaseSRWLockExclusive(&g_img_lock);
                return idx;
            }
            ReleaseSRWLockExclusive(&g_img_lock);
        }
        if (async_http) {
            HANDLE th = CreateThread(NULL, 0, lpw_img_http_worker, e, 0, NULL);
            if (th) {
                AcquireSRWLockExclusive(&g_img_lock);
                e->worker = th;
                ReleaseSRWLockExclusive(&g_img_lock);
                return idx;
            }
        }
        lpw_img_http_worker(e);
        return idx;
    }

    /* 3. file:// or bundled assets/<rel> */
    uint8_t *raw = NULL;
    size_t raw_len = 0;
    if (strncmp(raw_img, "file://", 7) == 0) {
        const char *fp = raw_img + 7;
        if (fp[0] == '/' && fp[1] && fp[2] == ':') fp++;
        raw = lpw_read_file(fp, &raw_len);
    } else if (strstr(raw_img, "..") == NULL) {
        const char *base_dir = (exe_dir && *exe_dir) ? exe_dir : ".";
        const char *rel = raw_img;
        while (*rel == '/' || *rel == '\\') rel++;
        if (strncmp(rel, "assets/", 7) == 0 || strncmp(rel, "assets\\", 7) == 0) rel += 7;
        char cand[2048];
        for (int pass = 0; pass < 3 && !raw; pass++) {
            if (pass == 0) snprintf(cand, sizeof(cand), "%s\\assets\\%s", base_dir, rel);
            else if (pass == 1) snprintf(cand, sizeof(cand), "%s\\%s", base_dir, rel);
            else snprintf(cand, sizeof(cand), "%s", raw_img);
            for (char *c = cand; *c; c++) if (*c == '/') *c = '\\';
            if (lpw_file_readable(cand)) raw = lpw_read_file(cand, &raw_len);
        }
    }
    UINT iw = 0, ih = 0;
    LpwImgFrame *frames = NULL;
    uint32_t fcnt = 0, total_ms = 0;
    bool ok = raw && decode_wic_frames(raw, raw_len, &iw, &ih, &frames, &fcnt, &total_ms, apply_exif);
    free(raw);

    AcquireSRWLockExclusive(&g_img_lock);
    if (ok) {
        e->w = iw; e->h = ih; e->frames = frames; e->frame_count = fcnt; e->total_duration_ms = total_ms;
        e->state = LPW_IMG_READY;
    } else {
        e->state = LPW_IMG_FAILED;
    }
    WakeAllConditionVariable(&g_img_cv);
    ReleaseSRWLockExclusive(&g_img_lock);
    return idx;
}

static const uint8_t *lpw_img_select_frame(LpwImgEntry *e, bool headless, double now_ms) {
    if (!e || e->state != LPW_IMG_READY || e->frame_count == 0) return NULL;
    if (e->frame_count == 1 || e->total_duration_ms == 0) return e->frames[0].pixels;
    double elapsed = now_ms;
    if (!headless) {
        if (!e->has_anim_epoch) {
            e->anim_epoch_ms = now_ms;
            e->has_anim_epoch = true;
        }
        elapsed = fmax(0.0, now_ms - e->anim_epoch_ms);
    } else if (elapsed < 0.0) {
        elapsed = 0.0;
    }
    double t = fmod(elapsed, (double)e->total_duration_ms);
    double acc = 0.0;
    for (uint32_t i = 0; i < e->frame_count; i++) {
        acc += (double)e->frames[i].delay_ms;
        if (t < acc) return e->frames[i].pixels;
    }
    return e->frames[e->frame_count - 1].pixels;
}

bool lpw_img_wait_all(uint32_t timeout_ms) {
    ULONGLONG start = GetTickCount64();
    AcquireSRWLockExclusive(&g_img_lock);
    for (;;) {
        bool any_loading = false;
        for (size_t i = 0; i < g_img_count; i++) {
            if (g_img_entries[i]->state == LPW_IMG_LOADING) {
                any_loading = true;
                break;
            }
        }
        if (!any_loading) {
            ReleaseSRWLockExclusive(&g_img_lock);
            return true;
        }
        ULONGLONG elapsed = GetTickCount64() - start;
        if (elapsed >= timeout_ms) {
            ReleaseSRWLockExclusive(&g_img_lock);
            return false;
        }
        SleepConditionVariableSRW(&g_img_cv, &g_img_lock, (DWORD)(timeout_ms - elapsed), 0);
    }
}

void lpw_img_cache_clear(void) {
    lpw_img_wait_all(5000);
    AcquireSRWLockExclusive(&g_img_lock);
    for (size_t i = 0; i < g_img_count; i++) {
        LpwImgEntry *e = g_img_entries[i];
        if (e->worker) {
            WaitForSingleObject(e->worker, INFINITE);
            CloseHandle(e->worker);
        }
        for (uint32_t f = 0; f < e->frame_count; f++) free(e->frames[f].pixels);
        free(e->frames);
        free(e->key);
        free(e->url);
        free(e);
    }
    free(g_img_entries);
    g_img_entries = NULL;
    g_img_count = g_img_cap = 0;
    ReleaseSRWLockExclusive(&g_img_lock);
}

uint32_t lpw_decode_image_bytes(const uint8_t *bytes, size_t len,
                                uint32_t *out_w, uint32_t *out_h,
                                uint8_t **out_frame0_bgra,
                                uint32_t *out_total_duration_ms) {
    if (out_w) *out_w = 0;
    if (out_h) *out_h = 0;
    if (out_frame0_bgra) *out_frame0_bgra = NULL;
    if (out_total_duration_ms) *out_total_duration_ms = 0;
    UINT iw = 0, ih = 0;
    LpwImgFrame *frames = NULL;
    uint32_t fcnt = 0, total_ms = 0;
    if (!decode_wic_frames(bytes, len, &iw, &ih, &frames, &fcnt, &total_ms) || fcnt == 0) return 0;
    if (out_w) *out_w = iw;
    if (out_h) *out_h = ih;
    if (out_total_duration_ms) *out_total_duration_ms = total_ms;
    if (out_frame0_bgra) {
        *out_frame0_bgra = frames[0].pixels;
        frames[0].pixels = NULL;
    }
    for (uint32_t i = 0; i < fcnt; i++) free(frames[i].pixels);
    free(frames);
    return fcnt;
}

bool lpw_sample_cached_img(const char *exe_dir, const char *raw_src, bool async_http,
                           double now_ms, uint32_t *out_w, uint32_t *out_h,
                           uint32_t *out_top_left_bgra, uint32_t *out_frame_count) {
    size_t slot = lpw_acquire_img_entry(exe_dir, raw_src, async_http);
    if (slot == (size_t)-1) return false;
    bool ok = false;
    AcquireSRWLockExclusive(&g_img_lock);
    LpwImgEntry *e = g_img_entries[slot];
    if (e && e->state == LPW_IMG_READY && e->frame_count > 0) {
        const uint8_t *px = lpw_img_select_frame(e, true, now_ms);
        if (px) {
            if (out_w) *out_w = e->w;
            if (out_h) *out_h = e->h;
            if (out_frame_count) *out_frame_count = e->frame_count;
            if (out_top_left_bgra) memcpy(out_top_left_bgra, px, 4);
            ok = true;
        }
    }
    ReleaseSRWLockExclusive(&g_img_lock);
    return ok;
}

typedef struct {
    bool                 is_geo;
    D2D1_MATRIX_3X2_F    m;
    D2D1_RECT_F          rect;
    ID2D1PathGeometry   *geo;   /* borrowed while on stack */
    ID2D1Layer          *layer; /* borrowed while on stack */
} D2DClipEntry;

typedef struct {
    LpwPaintCtx           *ctx;
    LpNativeCanvasView      canvas;
    ID2D1SolidColorBrush  *solid;
    float                  vw, vh;
    /* per-frame subtree bounds memo, indexed by tree_order */
    D2D1_RECT_F           *bounds;
    uint8_t               *bounds_state; /* 0 unknown, 1 finite, 2 infinite */
    size_t                 bounds_cap;
    /* per-frame D2D bitmaps indexed by g_img_cache slot */
    ID2D1Bitmap          **img_bitmaps;
    size_t                 img_bitmaps_cap;
    /* lazily created WIC factory for offscreen filter surfaces */
    IWICImagingFactory    *wic;
    int32_t                rt_off_x;
    int32_t                rt_off_y;
    D2DClipEntry           clip_stack[64];
    int                    clip_depth;
    int                    op_layer_depth;
} Painter;

static void resolve_corner_radii(const LpComputedStyle *cs, float w, float h, float r[4]) {
    float min_dim = fminf_(w, h);
    for (int i = 0; i < 4; i++) {
        LpCssLength l = cs->radii[i];
        float v = (l.kind == LP_LEN_VALUE || l.kind == LP_LEN_CLAMP) ? lp_len_resolve_or(l, min_dim, 0.0f) : 0.0f;
        r[i] = fmaxf_(0.0f, v);
    }
    float scale = 1.0f;
    if (r[0] + r[1] > w && r[0] + r[1] > 0.0f) scale = fminf_(scale, w / (r[0] + r[1]));
    if (r[3] + r[2] > w && r[3] + r[2] > 0.0f) scale = fminf_(scale, w / (r[3] + r[2]));
    if (r[0] + r[3] > h && r[0] + r[3] > 0.0f) scale = fminf_(scale, h / (r[0] + r[3]));
    if (r[1] + r[2] > h && r[1] + r[2] > 0.0f) scale = fminf_(scale, h / (r[1] + r[2]));
    if (scale < 1.0f) for (int i = 0; i < 4; i++) r[i] *= scale;
}

static void rr_figure(ID2D1GeometrySink *s, float x, float y, float w, float h, const float r_in[4]) {
    if (w <= 0.0f || h <= 0.0f) return;
    float tl = r_in[0], tr = r_in[1], br = r_in[2], bl = r_in[3];
    float sc = 1.0f;
    if (tl + tr > w && tl + tr > 0) sc = fminf_(sc, w / (tl + tr));
    if (bl + br > w && bl + br > 0) sc = fminf_(sc, w / (bl + br));
    if (tl + bl > h && tl + bl > 0) sc = fminf_(sc, h / (tl + bl));
    if (tr + br > h && tr + br > 0) sc = fminf_(sc, h / (tr + br));
    tl *= sc; tr *= sc; br *= sc; bl *= sc;
    s->BeginFigure(D2D1::Point2F(x + tl, y), D2D1_FIGURE_BEGIN_FILLED);
    s->AddLine(D2D1::Point2F(x + w - tr, y));
    if (tr > 0.0f) s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x + w, y + tr), D2D1::SizeF(tr, tr), 0.0f,
                                              D2D1_SWEEP_DIRECTION_CLOCKWISE, D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x + w, y + h - br));
    if (br > 0.0f) s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x + w - br, y + h), D2D1::SizeF(br, br), 0.0f,
                                              D2D1_SWEEP_DIRECTION_CLOCKWISE, D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x + bl, y + h));
    if (bl > 0.0f) s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x, y + h - bl), D2D1::SizeF(bl, bl), 0.0f,
                                              D2D1_SWEEP_DIRECTION_CLOCKWISE, D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x, y + tl));
    if (tl > 0.0f) s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x + tl, y), D2D1::SizeF(tl, tl), 0.0f,
                                              D2D1_SWEEP_DIRECTION_CLOCKWISE, D2D1_ARC_SIZE_SMALL));
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
}

static ID2D1PathGeometry *geo_open(Painter *p, ID2D1GeometrySink **sink, D2D1_FILL_MODE mode) {
    ID2D1PathGeometry *g = NULL;
    *sink = NULL;
    if (FAILED(p->ctx->factory->CreatePathGeometry(&g)) || !g) return NULL;
    if (FAILED(g->Open(sink)) || !*sink) {
        g->Release();
        return NULL;
    }
    (*sink)->SetFillMode(mode);
    return g;
}

static ID2D1PathGeometry *geo_close(ID2D1PathGeometry *g, ID2D1GeometrySink *sink) {
    if (!sink) return g;
    HRESULT hr = sink->Close();
    sink->Release();
    if (FAILED(hr)) {
        safe_release(g);
    }
    return g;
}

static ID2D1PathGeometry *geo_rr(Painter *p, float x, float y, float w, float h, const float r[4]) {
    ID2D1GeometrySink *s = NULL;
    ID2D1PathGeometry *g = geo_open(p, &s, D2D1_FILL_MODE_WINDING);
    if (!g) return NULL;
    rr_figure(s, x, y, w, h, r);
    return geo_close(g, s);
}

static bool radii_zero(const float r[4]) {
    return r[0] <= 0.0f && r[1] <= 0.0f && r[2] <= 0.0f && r[3] <= 0.0f;
}

static void fill_rr(Painter *p, float x, float y, float w, float h, const float r[4], ID2D1Brush *brush) {
    if (w <= 0.0f || h <= 0.0f) return;
    if (radii_zero(r)) {
        p->ctx->rt->FillRectangle(D2D1::RectF(x, y, x + w, y + h), brush);
        return;
    }
    if (r[0] == r[1] && r[1] == r[2] && r[2] == r[3]) {
        float rr = r[0];
        float m = fminf_(w, h) * 0.5f;
        if (rr > m) rr = m;
        p->ctx->rt->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, y, x + w, y + h), rr, rr), brush);
        return;
    }
    ID2D1PathGeometry *g = geo_rr(p, x, y, w, h, r);
    if (g) {
        p->ctx->rt->FillGeometry(g, brush);
        g->Release();
    }
}

static void set_solid(Painter *p, LpColor c, float alpha_mul) {
    p->solid->SetColor(to_color(c, alpha_mul));
}

static void push_geo_layer(Painter *p, ID2D1Geometry *g, ID2D1Layer **layer_out) {
    *layer_out = NULL;
    p->ctx->rt->CreateLayer(NULL, layer_out);
    if (!*layer_out) return;
    p->ctx->rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), g, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE),
                          *layer_out);
}

static void pop_layer(Painter *p, ID2D1Layer *layer) {
    if (!layer) return;
    p->ctx->rt->PopLayer();
    layer->Release();
}

/* ==============================================================================================
 * 3. Box painting (shadows, background, gradients, borders)
 * ============================================================================================== */

static void paint_one_shadow(Painter *p, const LpComputedStyle *cs, const LpCssShadow *sh,
                             float w, float h, const float radii[4]) {
    LpShadowRequest q = {};
    q.width=w; q.height=h; q.dx=sh->offset_x; q.dy=sh->offset_y;
    q.blur=sh->blur; q.spread=sh->spread; q.inset=sh->inset ? 1 : 0;
    q.border[0]=cs->border_top; q.border[1]=cs->border_right;
    q.border[2]=cs->border_bottom; q.border[3]=cs->border_left;
    for(int c=0;c<4;c++) q.rx[c]=q.ry[c]=radii[c];
    D2D1_MATRIX_3X2_F matrix; p->ctx->rt->GetTransform(&matrix);
    float dpi_x=96,dpi_y=96;p->ctx->rt->GetDpi(&dpi_x,&dpi_y);
    q.scale=fmax(hypot(matrix._11*dpi_x/96,matrix._12*dpi_y/96),hypot(matrix._21*dpi_x/96,matrix._22*dpi_y/96));
    q.phase_x=matrix._31*dpi_x/96-floor(matrix._31*dpi_x/96);
    q.phase_y=matrix._32*dpi_y/96-floor(matrix._32*dpi_y/96);
    LpShadowMask mask; LpShadowStatus status=lp_shadow_mask_build(&q,&mask);
    if(status==LP_SHADOW_EMPTY)return;
    if(status!=LP_SHADOW_OK){fprintf(stderr,"Lakeport.shadow.mask: status=%d\n",(int)status);return;}
    size_t n=(size_t)mask.width*mask.height;
    uint32_t *pixels=(uint32_t*)malloc(n*sizeof(uint32_t));
    if(!pixels){fprintf(stderr,"Lakeport.shadow.bitmap: out of memory\n");lp_shadow_mask_free(&mask);return;}
    unsigned ca=sh->color>>24,r=(sh->color>>16)&255,g=(sh->color>>8)&255,b=sh->color&255;
    for(size_t i=0;i<n;i++){
        unsigned a=(mask.alpha[i]*ca+127)/255;
        pixels[i]=(a<<24)|(((r*a+127)/255)<<16)|(((g*a+127)/255)<<8)|((b*a+127)/255);
    }
    ID2D1Bitmap *bitmap=NULL;
    D2D1_BITMAP_PROPERTIES props=D2D1::BitmapProperties(D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96,96);
    HRESULT hr=p->ctx->rt->CreateBitmap(D2D1::SizeU(mask.width,mask.height),pixels,mask.width*4,&props,&bitmap);
    if(SUCCEEDED(hr)&&bitmap){
        p->ctx->rt->DrawBitmap(bitmap,D2D1::RectF((float)mask.x,(float)mask.y,(float)(mask.x+mask.width/mask.scale),(float)(mask.y+mask.height/mask.scale)),1,D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
        bitmap->Release();
    }else fprintf(stderr,"Lakeport.shadow.bitmap: HRESULT=%08lx\n",(unsigned long)hr);
    free(pixels);lp_shadow_mask_free(&mask);
}
static void paint_outer_shadows(Painter *p, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    for(int i=(int)cs->shadow_count-1;i>=0;i--)if(!cs->shadows[i].inset&&(cs->shadows[i].color>>24))
        paint_one_shadow(p,cs,&cs->shadows[i],w,h,radii);
}
static void paint_inset_shadows(Painter *p, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    for(int i=(int)cs->shadow_count-1;i>=0;i--)if(cs->shadows[i].inset&&(cs->shadows[i].color>>24))
        paint_one_shadow(p,cs,&cs->shadows[i],w,h,radii);
}


static void paint_background(Painter *p,const LpComputedStyle *cs,float w,float h,const float radii[4]) {
    bool has_bg=(cs->background_color>>24)!=0;
    if(has_bg){set_solid(p,cs->background_color,1);fill_rr(p,0,0,w,h,radii,p->solid);}
    if(!cs->has_gradient||w<=0||h<=0)return;
    if(!cs->precise_gradient){fprintf(stderr,"Lakeport.gradient.d2d: missing authoritative value\n");return;}
    LpPreparedGradient *prepared=NULL;LpValueStatus status=lp_gradient_prepare(cs->precise_gradient,w,h,&prepared);
    D2D1_MATRIX_3X2_F matrix;p->ctx->rt->GetTransform(&matrix);float dpi_x=96,dpi_y=96;p->ctx->rt->GetDpi(&dpi_x,&dpi_y);
    double scale=fmax(hypot(matrix._11*dpi_x/96,matrix._12*dpi_y/96),hypot(matrix._21*dpi_x/96,matrix._22*dpi_y/96));
    double phase_x=matrix._31*dpi_x/96-floor(matrix._31*dpi_x/96),phase_y=matrix._32*dpi_y/96-floor(matrix._32*dpi_y/96);
    LpGradientRaster raster={};if(status==LP_VALUE_OK)status=lp_gradient_raster(prepared,scale,phase_x,phase_y,&raster);lp_gradient_prepared_free(prepared);
    if(status!=LP_VALUE_OK){fprintf(stderr,"Lakeport.gradient.d2d: status=%d\n",(int)status);return;}
    ID2D1Bitmap *bitmap=NULL;D2D1_BITMAP_PROPERTIES props=D2D1::BitmapProperties(D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96,96);
    HRESULT hr=p->ctx->rt->CreateBitmap(D2D1::SizeU(raster.width,raster.height),raster.pixels,raster.stride,&props,&bitmap);
    if(SUCCEEDED(hr)&&bitmap){
        ID2D1PathGeometry *clip=geo_rr(p,0,0,w,h,radii);ID2D1Layer *layer=NULL;
        if(clip)push_geo_layer(p,clip,&layer);
        if(clip&&layer){
            p->ctx->rt->DrawBitmap(bitmap,D2D1::RectF((float)raster.x,(float)raster.y,(float)(raster.x+raster.width/raster.scale),(float)(raster.y+raster.height/raster.scale)),1,D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
            pop_layer(p,layer);
        }else fprintf(stderr,"Lakeport.gradient.d2d: clip allocation failed\n");
        safe_release(clip);bitmap->Release();
    }else fprintf(stderr,"Lakeport.gradient.d2d: bitmap HRESULT=%08lx\n",(unsigned long)hr);
    lp_gradient_raster_free(&raster);
}

static ID2D1StrokeStyle *make_dash_style(Painter *p, LpBorderStyle st, float bw) {
    if (st != LP_BORDER_DASHED && st != LP_BORDER_DOTTED) return NULL;
    float dashes[2];
    if (st == LP_BORDER_DASHED) {
        dashes[0] = fmaxf_(3.0f, bw * 3.0f);
        dashes[1] = fmaxf_(2.0f, bw * 2.0f);
    } else {
        dashes[0] = fmaxf_(1.0f, bw);
        dashes[1] = fmaxf_(1.5f, bw * 1.5f);
    }
    /* D2D dash lengths are in multiples of the stroke width; Cairo's are absolute */
    float bwn = bw > 1e-3f ? bw : 1.0f;
    dashes[0] /= bwn;
    dashes[1] /= bwn;
    ID2D1StrokeStyle *ss = NULL;
    p->ctx->factory->CreateStrokeStyle(
        D2D1::StrokeStyleProperties(D2D1_CAP_STYLE_FLAT, D2D1_CAP_STYLE_FLAT, D2D1_CAP_STYLE_FLAT,
                                    D2D1_LINE_JOIN_MITER, 10.0f, D2D1_DASH_STYLE_CUSTOM, 0.0f),
        dashes, 2, &ss);
    return ss;
}

static void fill_poly(Painter *p, const D2D1_POINT_2F *pts, int n) {
    ID2D1GeometrySink *s = NULL;
    ID2D1PathGeometry *g = geo_open(p, &s, D2D1_FILL_MODE_WINDING);
    if (!g) return;
    s->BeginFigure(pts[0], D2D1_FIGURE_BEGIN_FILLED);
    for (int i = 1; i < n; i++) s->AddLine(pts[i]);
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
    g = geo_close(g, s);
    if (g) {
        p->ctx->rt->FillGeometry(g, p->solid);
        g->Release();
    }
}

/* One border ring avoids source-over seams between independently antialiased
 * same-colour sides. Padding corners are elliptical for unequal side widths. */
static void border_ellipse_figure(ID2D1GeometrySink *s,float x,float y,float w,float h,
                                  const float rx_in[4],const float ry_in[4]) {
    if(w<=0||h<=0)return;
    float rx[4],ry[4],factor=1;
    for(int i=0;i<4;i++){rx[i]=fmaxf_(0,rx_in[i]);ry[i]=fmaxf_(0,ry_in[i]);if(rx[i]==0||ry[i]==0)rx[i]=ry[i]=0;}
    float sums[4]={rx[0]+rx[1],rx[3]+rx[2],ry[0]+ry[3],ry[1]+ry[2]};
    for(int i=0;i<4;i++)if(sums[i]>0)factor=fminf_(factor,(i<2?w:h)/sums[i]);
    for(int i=0;i<4;i++){rx[i]*=factor;ry[i]*=factor;}
    s->BeginFigure(D2D1::Point2F(x+rx[0],y),D2D1_FIGURE_BEGIN_FILLED);
    s->AddLine(D2D1::Point2F(x+w-rx[1],y));
    if(rx[1]>0)s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x+w,y+ry[1]),D2D1::SizeF(rx[1],ry[1]),0,D2D1_SWEEP_DIRECTION_CLOCKWISE,D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x+w,y+h-ry[2]));
    if(rx[2]>0)s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x+w-rx[2],y+h),D2D1::SizeF(rx[2],ry[2]),0,D2D1_SWEEP_DIRECTION_CLOCKWISE,D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x+rx[3],y+h));
    if(rx[3]>0)s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x,y+h-ry[3]),D2D1::SizeF(rx[3],ry[3]),0,D2D1_SWEEP_DIRECTION_CLOCKWISE,D2D1_ARC_SIZE_SMALL));
    s->AddLine(D2D1::Point2F(x,y+ry[0]));
    if(rx[0]>0)s->AddArc(D2D1::ArcSegment(D2D1::Point2F(x+rx[0],y),D2D1::SizeF(rx[0],ry[0]),0,D2D1_SWEEP_DIRECTION_CLOCKWISE,D2D1_ARC_SIZE_SMALL));
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
}

static void paint_borders(Painter *p, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    float bt = (cs->border_top_style != LP_BORDER_NONE && cs->border_top_style != LP_BORDER_HIDDEN) ? cs->border_top : 0.0f;
    float br = (cs->border_right_style != LP_BORDER_NONE && cs->border_right_style != LP_BORDER_HIDDEN) ? cs->border_right : 0.0f;
    float bb = (cs->border_bottom_style != LP_BORDER_NONE && cs->border_bottom_style != LP_BORDER_HIDDEN) ? cs->border_bottom : 0.0f;
    float bl = (cs->border_left_style != LP_BORDER_NONE && cs->border_left_style != LP_BORDER_HIDDEN) ? cs->border_left : 0.0f;
    if (bt <= 0.0f && br <= 0.0f && bb <= 0.0f && bl <= 0.0f) return;

    float widths[4]={bt,br,bb,bl};
    LpColor colors[4]={cs->border_top_color,cs->border_right_color,cs->border_bottom_color,cs->border_left_color};
    LpBorderStyle styles[4]={cs->border_top_style,cs->border_right_style,cs->border_bottom_style,cs->border_left_style};
    bool one_ring=true,have_color=false;LpColor ring_color=0;
    for(int i=0;i<4;i++)if(widths[i]>0){
        if(styles[i]!=LP_BORDER_SOLID||(have_color&&colors[i]!=ring_color))one_ring=false;
        ring_color=colors[i];have_color=true;
    }
    if(one_ring&&have_color){
        if(!(ring_color>>24)||w<=0||h<=0)return;
        float outer[4],factor=1;
        for(int i=0;i<4;i++)outer[i]=fmaxf_(0,radii[i]);
        float sums[4]={outer[0]+outer[1],outer[3]+outer[2],outer[0]+outer[3],outer[1]+outer[2]};
        for(int i=0;i<4;i++)if(sums[i]>0)factor=fminf_(factor,(i<2?w:h)/sums[i]);
        for(int i=0;i<4;i++)outer[i]*=factor;
        ID2D1GeometrySink *sink=NULL;ID2D1PathGeometry *geometry=geo_open(p,&sink,D2D1_FILL_MODE_ALTERNATE);
        if(!geometry)return;
        border_ellipse_figure(sink,0,0,w,h,outer,outer);
        float inner_w=w-bl-br,inner_h=h-bt-bb;
        if(inner_w>0&&inner_h>0){
            float rx[4]={fmaxf_(0,outer[0]-bl),fmaxf_(0,outer[1]-br),fmaxf_(0,outer[2]-br),fmaxf_(0,outer[3]-bl)};
            float ry[4]={fmaxf_(0,outer[0]-bt),fmaxf_(0,outer[1]-bt),fmaxf_(0,outer[2]-bb),fmaxf_(0,outer[3]-bb)};
            border_ellipse_figure(sink,bl,bt,inner_w,inner_h,rx,ry);
        }
        geometry=geo_close(geometry,sink);
        if(geometry){set_solid(p,ring_color,1);p->ctx->rt->FillGeometry(geometry,p->solid);geometry->Release();}
        return;
    }

    bool uniform = (fabsf(bt - br) < 0.05f && fabsf(bt - bb) < 0.05f && fabsf(bt - bl) < 0.05f &&
                    cs->border_top_color == cs->border_right_color && cs->border_top_color == cs->border_bottom_color &&
                    cs->border_top_color == cs->border_left_color && cs->border_top_style == cs->border_right_style &&
                    cs->border_top_style == cs->border_bottom_style && cs->border_top_style == cs->border_left_style);
    if (uniform && bt > 0.0f) {
        if (((cs->border_top_color >> 24) & 0xFFu) == 0) return;
        set_solid(p, cs->border_top_color, 1.0f);
        if (cs->border_top_style == LP_BORDER_SOLID) {
            ID2D1GeometrySink *s = NULL;
            ID2D1PathGeometry *g = geo_open(p, &s, D2D1_FILL_MODE_ALTERNATE);
            if (!g) return;
            rr_figure(s, 0, 0, w, h, radii);
            float iw = w - 2.0f * bt, ih = h - 2.0f * bt;
            if (iw > 0.0f && ih > 0.0f) {
                float ir[4] = {fmaxf_(0.0f, radii[0] - bt), fmaxf_(0.0f, radii[1] - bt), fmaxf_(0.0f, radii[2] - bt),
                               fmaxf_(0.0f, radii[3] - bt)};
                rr_figure(s, bt, bt, iw, ih, ir);
            }
            g = geo_close(g, s);
            if (g) {
                p->ctx->rt->FillGeometry(g, p->solid);
                g->Release();
            }
        } else if (cs->border_top_style == LP_BORDER_DOUBLE && bt >= 3.0f) {
            float bar = fmaxf_(1.0f, floorf(bt / 3.0f));
            float ins = bt - bar;
            /* Outer bar [0, bar] */
            ID2D1GeometrySink *s1 = NULL;
            ID2D1PathGeometry *g1 = geo_open(p, &s1, D2D1_FILL_MODE_ALTERNATE);
            if (g1) {
                rr_figure(s1, 0, 0, w, h, radii);
                float ow = w - 2.0f * bar, oh = h - 2.0f * bar;
                if (ow > 0.0f && oh > 0.0f) {
                    float orad[4] = {fmaxf_(0.0f, radii[0] - bar), fmaxf_(0.0f, radii[1] - bar),
                                     fmaxf_(0.0f, radii[2] - bar), fmaxf_(0.0f, radii[3] - bar)};
                    rr_figure(s1, bar, bar, ow, oh, orad);
                }
                g1 = geo_close(g1, s1);
                if (g1) { p->ctx->rt->FillGeometry(g1, p->solid); g1->Release(); }
            }
            /* Inner bar [bt - bar, bt] */
            float mw = w - 2.0f * ins, mh = h - 2.0f * ins;
            if (mw > 0.0f && mh > 0.0f) {
                ID2D1GeometrySink *s2 = NULL;
                ID2D1PathGeometry *g2 = geo_open(p, &s2, D2D1_FILL_MODE_ALTERNATE);
                if (g2) {
                    float mrad[4] = {fmaxf_(0.0f, radii[0] - ins), fmaxf_(0.0f, radii[1] - ins),
                                     fmaxf_(0.0f, radii[2] - ins), fmaxf_(0.0f, radii[3] - ins)};
                    rr_figure(s2, ins, ins, mw, mh, mrad);
                    float iw = w - 2.0f * bt, ih = h - 2.0f * bt;
                    if (iw > 0.0f && ih > 0.0f) {
                        float irad[4] = {fmaxf_(0.0f, radii[0] - bt), fmaxf_(0.0f, radii[1] - bt),
                                         fmaxf_(0.0f, radii[2] - bt), fmaxf_(0.0f, radii[3] - bt)};
                        rr_figure(s2, bt, bt, iw, ih, irad);
                    }
                    g2 = geo_close(g2, s2);
                    if (g2) { p->ctx->rt->FillGeometry(g2, p->solid); g2->Release(); }
                }
            }
        } else {
            float half = bt * 0.5f;
            float mr[4] = {fmaxf_(0.0f, radii[0] - half), fmaxf_(0.0f, radii[1] - half), fmaxf_(0.0f, radii[2] - half),
                           fmaxf_(0.0f, radii[3] - half)};
            ID2D1PathGeometry *g = geo_rr(p, half, half, fmaxf_(0.0f, w - bt), fmaxf_(0.0f, h - bt), mr);
            ID2D1StrokeStyle *ss = make_dash_style(p, cs->border_top_style, bt);
            if (g) {
                p->ctx->rt->DrawGeometry(g, p->solid, bt, ss);
                g->Release();
            }
            safe_release(ss);
        }
        return;
    }

    /* Non-uniform per-side borders: trapezoids clipped to the outer rounded box */
    ID2D1PathGeometry *clip = radii_zero(radii) ? NULL : geo_rr(p, 0, 0, w, h, radii);
    ID2D1Layer *layer = NULL;
    if (clip) push_geo_layer(p, clip, &layer);
    if (bt > 0.0f && ((cs->border_top_color >> 24) & 0xFFu) > 0) {
        set_solid(p, cs->border_top_color, 1.0f);
        if (cs->border_top_style == LP_BORDER_DASHED || cs->border_top_style == LP_BORDER_DOTTED) {
            ID2D1StrokeStyle *ss = make_dash_style(p, cs->border_top_style, bt);
            p->ctx->rt->DrawLine(D2D1::Point2F(0.0f, bt * 0.5f), D2D1::Point2F(w, bt * 0.5f), p->solid, bt, ss);
            safe_release(ss);
        } else {
            D2D1_POINT_2F pts[4] = {{0, 0}, {w, 0}, {w - br, bt}, {bl, bt}};
            fill_poly(p, pts, 4);
        }
    }
    if (bb > 0.0f && ((cs->border_bottom_color >> 24) & 0xFFu) > 0) {
        set_solid(p, cs->border_bottom_color, 1.0f);
        if (cs->border_bottom_style == LP_BORDER_DASHED || cs->border_bottom_style == LP_BORDER_DOTTED) {
            ID2D1StrokeStyle *ss = make_dash_style(p, cs->border_bottom_style, bb);
            p->ctx->rt->DrawLine(D2D1::Point2F(0.0f, h - bb * 0.5f), D2D1::Point2F(w, h - bb * 0.5f), p->solid, bb, ss);
            safe_release(ss);
        } else {
            D2D1_POINT_2F pts[4] = {{bl, h - bb}, {w - br, h - bb}, {w, h}, {0, h}};
            fill_poly(p, pts, 4);
        }
    }
    if (bl > 0.0f && ((cs->border_left_color >> 24) & 0xFFu) > 0) {
        set_solid(p, cs->border_left_color, 1.0f);
        if (cs->border_left_style == LP_BORDER_DASHED || cs->border_left_style == LP_BORDER_DOTTED) {
            ID2D1StrokeStyle *ss = make_dash_style(p, cs->border_left_style, bl);
            p->ctx->rt->DrawLine(D2D1::Point2F(bl * 0.5f, 0.0f), D2D1::Point2F(bl * 0.5f, h), p->solid, bl, ss);
            safe_release(ss);
        } else {
            D2D1_POINT_2F pts[4] = {{0, 0}, {bl, bt}, {bl, h - bb}, {0, h}};
            fill_poly(p, pts, 4);
        }
    }
    if (br > 0.0f && ((cs->border_right_color >> 24) & 0xFFu) > 0) {
        set_solid(p, cs->border_right_color, 1.0f);
        if (cs->border_right_style == LP_BORDER_DASHED || cs->border_right_style == LP_BORDER_DOTTED) {
            ID2D1StrokeStyle *ss = make_dash_style(p, cs->border_right_style, br);
            p->ctx->rt->DrawLine(D2D1::Point2F(w - br * 0.5f, 0.0f), D2D1::Point2F(w - br * 0.5f, h), p->solid, br, ss);
            safe_release(ss);
        } else {
            D2D1_POINT_2F pts[4] = {{w - br, bt}, {w, 0}, {w, h}, {w - br, h - bb}};
            fill_poly(p, pts, 4);
        }
    }
    if (layer) pop_layer(p, layer);
    safe_release(clip);
}

static void outline_norm_radii(const float in[4], float w, float h, float out[4]) {
    for (int i = 0; i < 4; i++) out[i] = fmaxf_(0.0f, in[i]);
    float f = 1.0f;
    if (out[0] + out[1] > w && out[0] + out[1] > 0.0f) f = fminf_(f, w / (out[0] + out[1]));
    if (out[3] + out[2] > w && out[3] + out[2] > 0.0f) f = fminf_(f, w / (out[3] + out[2]));
    if (out[0] + out[3] > h && out[0] + out[3] > 0.0f) f = fminf_(f, h / (out[0] + out[3]));
    if (out[1] + out[2] > h && out[1] + out[2] > 0.0f) f = fminf_(f, h / (out[1] + out[2]));
    for (int i = 0; i < 4; i++) out[i] *= f;
}

static void outline_expand_radii(const float base[4], float expand, float rw, float rh, float out[4]) {
    for (int i = 0; i < 4; i++) out[i] = (base[i] > 0.0f) ? fmaxf_(0.0f, base[i] + expand) : 0.0f;
    outline_norm_radii(out, rw, rh, out);
}

static LpColor outline_shade_color(LpColor c, bool dark) {
    uint32_t a = (c >> 24) & 0xFFu;
    uint32_t r = (c >> 16) & 0xFFu;
    uint32_t g = (c >> 8) & 0xFFu;
    uint32_t b = c & 0xFFu;
    if (dark) {
        r = (r * 2u) / 3u; g = (g * 2u) / 3u; b = (b * 2u) / 3u;
    } else {
        r = r + ((255u - r) / 3u); g = g + ((255u - g) / 3u); b = b + ((255u - b) / 3u);
    }
    return (a << 24) | (r << 16) | (g << 8) | b;
}

static void paint_column_rules(Painter *p, const LpLayoutNode *n, const LpComputedStyle *cs) {
    if (!n || !n->col_rules || n->col_rule_count == 0) return;
    LpBorderStyle st = cs->column_rule_style;
    if (st == LP_BORDER_NONE || st == LP_BORDER_HIDDEN) return;
    LpColor col = cs->column_rule_color;
    if (((col >> 24) & 0xFFu) == 0u) return;
    ID2D1RenderTarget *rt = p->ctx->rt;
    float ox = -n->scroll_offset_x;
    float oy = -n->scroll_offset_y;
    for (size_t i = 0; i < n->col_rule_count; i++) {
        const LpColumnRuleRect *r = &n->col_rules[i];
        if (r->w <= 0.0f || r->h <= 0.0f) continue;
        float rx = r->x + ox, ry = r->y + oy, rw = r->w, rh = r->h;
        switch (st) {
        case LP_BORDER_SOLID:
            set_solid(p, col, 1.0f);
            rt->FillRectangle(D2D1::RectF(rx, ry, rx + rw, ry + rh), p->solid);
            break;
        case LP_BORDER_DASHED:
        case LP_BORDER_DOTTED: {
            set_solid(p, col, 1.0f);
            ID2D1StrokeStyle *ss = make_dash_style(p, st, rw);
            float cx = rx + rw * 0.5f;
            rt->DrawLine(D2D1::Point2F(cx, ry), D2D1::Point2F(cx, ry + rh), p->solid, rw, ss);
            safe_release(ss);
            break;
        }
        case LP_BORDER_DOUBLE:
            set_solid(p, col, 1.0f);
            if (rw < 3.0f) {
                rt->FillRectangle(D2D1::RectF(rx, ry, rx + rw, ry + rh), p->solid);
            } else {
                float bar = floorf(rw / 3.0f);
                if (bar < 1.0f) bar = 1.0f;
                rt->FillRectangle(D2D1::RectF(rx, ry, rx + bar, ry + rh), p->solid);
                rt->FillRectangle(D2D1::RectF(rx + rw - bar, ry, rx + rw, ry + rh), p->solid);
            }
            break;
        case LP_BORDER_GROOVE:
        case LP_BORDER_RIDGE: {
            LpColor left_c = outline_shade_color(col, st == LP_BORDER_GROOVE);
            LpColor right_c = outline_shade_color(col, st != LP_BORDER_GROOVE);
            float half = rw * 0.5f;
            set_solid(p, left_c, 1.0f);
            rt->FillRectangle(D2D1::RectF(rx, ry, rx + half, ry + rh), p->solid);
            set_solid(p, right_c, 1.0f);
            rt->FillRectangle(D2D1::RectF(rx + half, ry, rx + rw, ry + rh), p->solid);
            break;
        }
        case LP_BORDER_INSET:
        case LP_BORDER_OUTSET:
            set_solid(p, outline_shade_color(col, st == LP_BORDER_INSET), 1.0f);
            rt->FillRectangle(D2D1::RectF(rx, ry, rx + rw, ry + rh), p->solid);
            break;
        default:
            break;
        }
    }
}

static void fill_outline_ring(Painter *p, float w, float h, const float base_r[4],
                              float outer_exp, float inner_exp, LpColor color) {
    float ow = w + 2.0f * outer_exp;
    float oh = h + 2.0f * outer_exp;
    if (ow <= 0.0f || oh <= 0.0f) return;
    float orad[4];
    outline_expand_radii(base_r, outer_exp, ow, oh, orad);
    ID2D1GeometrySink *s = NULL;
    ID2D1PathGeometry *g = geo_open(p, &s, D2D1_FILL_MODE_ALTERNATE);
    if (!g) return;
    rr_figure(s, -outer_exp, -outer_exp, ow, oh, orad);
    float iw = w + 2.0f * inner_exp;
    float ih = h + 2.0f * inner_exp;
    if (iw > 0.0f && ih > 0.0f) {
        float irad[4];
        outline_expand_radii(base_r, inner_exp, iw, ih, irad);
        rr_figure(s, -inner_exp, -inner_exp, iw, ih, irad);
    }
    g = geo_close(g, s);
    if (g) {
        set_solid(p, color, 1.0f);
        p->ctx->rt->FillGeometry(g, p->solid);
        g->Release();
    }
}

static void paint_scrollbars(Painter *p, const LpLayoutNode *n, float w, float box_h, const float radii[4]) {
    if (!p || !p->ctx || !p->ctx->rt || !n || n->parent == NULL) return;
    LpScrollbarGeom sb;
    if (!lp_layout_scrollbar_geometry(n, &sb)) return;
    const LpComputedStyle *cs = &n->style;
    float ix = cs->border_left, iy = cs->border_top;
    float iw = fmaxf_(0.0f, w - cs->border_left - cs->border_right);
    float ih = fmaxf_(0.0f, box_h - cs->border_top - cs->border_bottom);
    if (iw <= 0.0f || ih <= 0.0f) return;
    float ir[4] = {
        fmaxf_(0.0f, radii[0] - cs->border_left),
        fmaxf_(0.0f, radii[1] - cs->border_right),
        fmaxf_(0.0f, radii[2] - cs->border_right),
        fmaxf_(0.0f, radii[3] - cs->border_left)
    };
    ID2D1RenderTarget *rt = p->ctx->rt;
    ID2D1PathGeometry *clip_geo = NULL;
    ID2D1Layer *clip_layer = NULL;
    bool aa_clip = false;
    bool any_r = ir[0] > 0.0f || ir[1] > 0.0f || ir[2] > 0.0f || ir[3] > 0.0f;
    if (!any_r) {
        rt->PushAxisAlignedClip(D2D1::RectF(ix, iy, ix + iw, iy + ih), D2D1_ANTIALIAS_MODE_ALIASED);
        aa_clip = true;
    } else {
        clip_geo = geo_rr(p, ix, iy, iw, ih, ir);
        if (clip_geo) push_geo_layer(p, clip_geo, &clip_layer);
    }

    bool track_vis = ((sb.track_color >> 24) & 0xFFu) != 0;
    bool thumb_vis = ((sb.thumb_color >> 24) & 0xFFu) != 0;

    if (sb.has_v) {
        if (track_vis && sb.v_track.w > 0.0f && sb.v_track.h > 0.0f) {
            set_solid(p, sb.track_color, 1.0f);
            rt->FillRectangle(D2D1::RectF(sb.v_track.x, sb.v_track.y,
                                          sb.v_track.x + sb.v_track.w, sb.v_track.y + sb.v_track.h), p->solid);
        }
        if (thumb_vis && sb.v_thumb.w > 0.0f && sb.v_thumb.h > 0.0f) {
            set_solid(p, sb.thumb_color, 1.0f);
            D2D1_ROUNDED_RECT rr = D2D1::RoundedRect(
                D2D1::RectF(sb.v_thumb.x, sb.v_thumb.y,
                            sb.v_thumb.x + sb.v_thumb.w, sb.v_thumb.y + sb.v_thumb.h),
                sb.v_thumb_radius, sb.v_thumb_radius);
            rt->FillRoundedRectangle(rr, p->solid);
        }
    }
    if (sb.has_h) {
        if (track_vis && sb.h_track.w > 0.0f && sb.h_track.h > 0.0f) {
            set_solid(p, sb.track_color, 1.0f);
            rt->FillRectangle(D2D1::RectF(sb.h_track.x, sb.h_track.y,
                                          sb.h_track.x + sb.h_track.w, sb.h_track.y + sb.h_track.h), p->solid);
        }
        if (thumb_vis && sb.h_thumb.w > 0.0f && sb.h_thumb.h > 0.0f) {
            set_solid(p, sb.thumb_color, 1.0f);
            D2D1_ROUNDED_RECT rr = D2D1::RoundedRect(
                D2D1::RectF(sb.h_thumb.x, sb.h_thumb.y,
                            sb.h_thumb.x + sb.h_thumb.w, sb.h_thumb.y + sb.h_thumb.h),
                sb.h_thumb_radius, sb.h_thumb_radius);
            rt->FillRoundedRectangle(rr, p->solid);
        }
    }
    if (sb.has_corner && track_vis && sb.corner.w > 0.0f && sb.corner.h > 0.0f) {
        set_solid(p, sb.track_color, 1.0f);
        rt->FillRectangle(D2D1::RectF(sb.corner.x, sb.corner.y,
                                      sb.corner.x + sb.corner.w, sb.corner.y + sb.corner.h), p->solid);
    }

    if (aa_clip) rt->PopAxisAlignedClip();
    if (clip_layer) pop_layer(p, clip_layer);
    safe_release(clip_geo);
}

static void paint_outline(Painter *p, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    if (!cs || cs->outline_style == LP_OUTLINE_NONE || cs->outline_width <= 0.0f) return;
    LpColor col = cs->outline_color;
    if (((col >> 24) & 0xFFu) == 0) return;
    float ow_px = cs->outline_width;
    float in_exp = cs->outline_offset;
    float out_exp = in_exp + ow_px;
    if (w + 2.0f * out_exp <= 0.0f || h + 2.0f * out_exp <= 0.0f) return;

    float base_r[4];
    outline_norm_radii(radii, w, h, base_r);

    switch (cs->outline_style) {
    case LP_OUTLINE_SOLID:
    case LP_OUTLINE_AUTO:
        fill_outline_ring(p, w, h, base_r, out_exp, in_exp, col);
        break;
    case LP_OUTLINE_DOUBLE:
        if (ow_px < 3.0f) {
            fill_outline_ring(p, w, h, base_r, out_exp, in_exp, col);
        } else {
            float ring = ow_px / 3.0f;
            fill_outline_ring(p, w, h, base_r, out_exp, out_exp - ring, col);
            fill_outline_ring(p, w, h, base_r, in_exp + ring, in_exp, col);
        }
        break;
    case LP_OUTLINE_DASHED:
    case LP_OUTLINE_DOTTED: {
        float mid_exp = in_exp + ow_px * 0.5f;
        float mw = w + 2.0f * mid_exp;
        float mh = h + 2.0f * mid_exp;
        if (mw <= 0.0f || mh <= 0.0f) break;
        float mrad[4];
        outline_expand_radii(base_r, mid_exp, mw, mh, mrad);
        ID2D1PathGeometry *g = geo_rr(p, -mid_exp, -mid_exp, mw, mh, mrad);
        ID2D1StrokeStyle *ss = make_dash_style(p, cs->outline_style == LP_OUTLINE_DASHED ? LP_BORDER_DASHED : LP_BORDER_DOTTED, ow_px);
        if (g) {
            set_solid(p, col, 1.0f);
            p->ctx->rt->DrawGeometry(g, p->solid, ow_px, ss);
            g->Release();
        }
        safe_release(ss);
        break;
    }
    case LP_OUTLINE_GROOVE:
    case LP_OUTLINE_RIDGE:
    case LP_OUTLINE_INSET:
    case LP_OUTLINE_OUTSET: {
        LpColor dark = outline_shade_color(col, true);
        LpColor light = outline_shade_color(col, false);
        bool tl_light = (cs->outline_style == LP_OUTLINE_RIDGE || cs->outline_style == LP_OUTLINE_OUTSET);
        LpColor tl_col = tl_light ? light : dark;
        LpColor br_col = tl_light ? dark : light;
        bool is_double_bevel = (cs->outline_style == LP_OUTLINE_GROOVE || cs->outline_style == LP_OUTLINE_RIDGE);
        float half_exp = in_exp + ow_px * 0.5f;
        float ow = w + 2.0f * out_exp, oh = h + 2.0f * out_exp;
        ID2D1GeometrySink *ts = NULL;
        ID2D1PathGeometry *tl = geo_open(p, &ts, D2D1_FILL_MODE_WINDING);
        if (tl) {
            ts->BeginFigure(D2D1::Point2F(-out_exp, -out_exp), D2D1_FIGURE_BEGIN_FILLED);
            ts->AddLine(D2D1::Point2F(-out_exp + ow, -out_exp));
            ts->AddLine(D2D1::Point2F(-out_exp, -out_exp + oh));
            ts->EndFigure(D2D1_FIGURE_END_CLOSED);
            tl = geo_close(tl, ts);
            if (tl) {
                ID2D1Layer *ly = NULL;
                push_geo_layer(p, tl, &ly);
                if (is_double_bevel) {
                    fill_outline_ring(p, w, h, base_r, out_exp, half_exp, tl_col);
                    fill_outline_ring(p, w, h, base_r, half_exp, in_exp, br_col);
                } else {
                    fill_outline_ring(p, w, h, base_r, out_exp, in_exp, tl_col);
                }
                if (ly) pop_layer(p, ly);
                tl->Release();
            }
        }
        ID2D1GeometrySink *bs = NULL;
        ID2D1PathGeometry *br = geo_open(p, &bs, D2D1_FILL_MODE_WINDING);
        if (br) {
            bs->BeginFigure(D2D1::Point2F(-out_exp + ow, -out_exp), D2D1_FIGURE_BEGIN_FILLED);
            bs->AddLine(D2D1::Point2F(-out_exp + ow, -out_exp + oh));
            bs->AddLine(D2D1::Point2F(-out_exp, -out_exp + oh));
            bs->EndFigure(D2D1_FIGURE_END_CLOSED);
            br = geo_close(br, bs);
            if (br) {
                ID2D1Layer *ly = NULL;
                push_geo_layer(p, br, &ly);
                if (is_double_bevel) {
                    fill_outline_ring(p, w, h, base_r, out_exp, half_exp, br_col);
                    fill_outline_ring(p, w, h, base_r, half_exp, in_exp, tl_col);
                } else {
                    fill_outline_ring(p, w, h, base_r, out_exp, in_exp, br_col);
                }
                if (ly) pop_layer(p, ly);
                br->Release();
            }
        }
        break;
    }
    default:
        break;
    }
}

/* ==============================================================================================
 * 4. Text
 * ============================================================================================== */

static IWICImagingFactory *d2d_ensure_wic(Painter *p);

void lpw_configure_text_rendering(ID2D1RenderTarget *rt, IDWriteFactory *dw) {
    if (!rt) return;
    rt->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    rt->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    if (dw) {
        IDWriteRenderingParams *rp = NULL;
        if (SUCCEEDED(dw->CreateCustomRenderingParams(1.8f, 0.5f, 0.0f, DWRITE_PIXEL_GEOMETRY_FLAT,
                                                       DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC, &rp)) && rp) {
            rt->SetTextRenderingParams(rp);
            rp->Release();
        }
    }
}

static void paint_d2d_decoration_stroke(ID2D1Factory *factory, ID2D1RenderTarget *rt,
                                        ID2D1SolidColorBrush *solid,
                                        float x0, float y_top, float width, float thick,
                                        LpTextDecorationStyle style, int double_dir) {
    if (width <= 0.25f || thick <= 0.05f) return;
    if (style == LP_TDS_SOLID) {
        rt->FillRectangle(D2D1::RectF(x0, y_top, x0 + width, y_top + thick), solid);
        return;
    }
    if (style == LP_TDS_DOUBLE) {
        float gap = fmaxf_(1.0f, thick * 0.33f);
        float y2 = y_top + (float)double_dir * (thick + gap);
        rt->FillRectangle(D2D1::RectF(x0, y_top, x0 + width, y_top + thick), solid);
        rt->FillRectangle(D2D1::RectF(x0, y2, x0 + width, y2 + thick), solid);
        return;
    }
    if (style == LP_TDS_DASHED || style == LP_TDS_DOTTED) {
        float dashes[2] = { (style == LP_TDS_DASHED) ? 2.0f : 1.0f, 1.0f };
        D2D1_STROKE_STYLE_PROPERTIES props = D2D1::StrokeStyleProperties(
            D2D1_CAP_STYLE_FLAT, D2D1_CAP_STYLE_FLAT, D2D1_CAP_STYLE_FLAT,
            D2D1_LINE_JOIN_MITER, 10.0f, D2D1_DASH_STYLE_CUSTOM, 0.0f);
        ID2D1StrokeStyle *ss = NULL;
        if (SUCCEEDED(factory->CreateStrokeStyle(props, dashes, 2, &ss)) && ss) {
            float ym = y_top + thick * 0.5f;
            rt->DrawLine(D2D1::Point2F(x0, ym), D2D1::Point2F(x0 + width, ym), solid, thick, ss);
            ss->Release();
        }
        return;
    }
    if (style == LP_TDS_WAVY) {
        float amp = fmaxf_(1.5f, thick);
        float half_p = fmaxf_(3.0f, thick * 2.25f);
        float ym = y_top + thick * 0.5f;
        ID2D1PathGeometry *geo = NULL;
        ID2D1GeometrySink *sink = NULL;
        if (SUCCEEDED(factory->CreatePathGeometry(&geo)) && geo &&
            SUCCEEDED(geo->Open(&sink)) && sink) {
            float x_cur = x0 - half_p;
            int dir = -1;
            sink->BeginFigure(D2D1::Point2F(x_cur, ym), D2D1_FIGURE_BEGIN_HOLLOW);
            while (x_cur < x0 + width + half_p) {
                float x_next = x_cur + half_p;
                float cy = ym + (float)dir * amp * 1.35f;
                sink->AddBezier(D2D1::BezierSegment(
                    D2D1::Point2F(x_cur + half_p * 0.33f, cy),
                    D2D1::Point2F(x_cur + half_p * 0.67f, cy),
                    D2D1::Point2F(x_next, ym)));
                x_cur = x_next;
                dir = -dir;
            }
            sink->EndFigure(D2D1_FIGURE_END_OPEN);
            HRESULT chr = sink->Close();
            sink->Release();
            if (SUCCEEDED(chr)) {
                D2D1_STROKE_STYLE_PROPERTIES props = D2D1::StrokeStyleProperties(
                    D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND,
                    D2D1_LINE_JOIN_ROUND, 10.0f, D2D1_DASH_STYLE_SOLID, 0.0f);
                ID2D1StrokeStyle *ss = NULL;
                if (SUCCEEDED(factory->CreateStrokeStyle(props, NULL, 0, &ss)) && ss) {
                    rt->PushAxisAlignedClip(
                        D2D1::RectF(x0, ym - amp - thick, x0 + width, ym + amp + thick),
                        D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
                    rt->DrawGeometry(geo, solid, thick, ss);
                    rt->PopAxisAlignedClip();
                    ss->Release();
                }
            }
        }
        safe_release(geo);
    }
}

struct DwBandSink final : public IDWriteGeometrySink {
    float origin_x;
    float origin_y;
    float band_top;
    float band_bot;
    float gap;
    LpSpan1D *skips;
    size_t max_skips;
    size_t count;
    bool have_cur;
    bool hit_contour;
    float cx, cy, sx, sy;
    float cmin_x, cmax_x;

    DwBandSink(float bt, float bb, float g, LpSpan1D *out, size_t cap)
        : origin_x(0), origin_y(0), band_top(bt), band_bot(bb), gap(g),
          skips(out), max_skips(cap), count(0), have_cur(false), hit_contour(false),
          cx(0), cy(0), sx(0), sy(0), cmin_x(1e30f), cmax_x(-1e30f) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **ppv) override {
        if (ppv) *ppv = NULL;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
    ULONG STDMETHODCALLTYPE Release() override { return 1; }
    void STDMETHODCALLTYPE SetFillMode(D2D1_FILL_MODE) override {}
    void STDMETHODCALLTYPE SetSegmentFlags(D2D1_PATH_SEGMENT) override {}
    HRESULT STDMETHODCALLTYPE Close() override { return S_OK; }

    void flush_contour() {
        if (hit_contour && count < max_skips) {
            skips[count].x0 = cmin_x - gap;
            skips[count].x1 = cmax_x + gap;
            count++;
        }
        hit_contour = false;
    }

    void test_seg(float x0, float y0, float x1, float y1) {
        if ((y0 < band_top && y1 < band_top) || (y0 > band_bot && y1 > band_bot)) return;
        float t0 = 0.0f, t1 = 1.0f;
        float dy = y1 - y0;
        if (fabsf(dy) > 1e-6f) {
            float ta = (band_top - y0) / dy;
            float tb = (band_bot - y0) / dy;
            t0 = fmaxf_(0.0f, fminf_(ta, tb));
            t1 = fminf_(1.0f, fmaxf_(ta, tb));
        }
        if (t0 <= t1) {
            float ix0 = x0 + t0 * (x1 - x0);
            float ix1 = x0 + t1 * (x1 - x0);
            float lo = fminf_(ix0, ix1), hi = fmaxf_(ix0, ix1);
            if (lo < cmin_x) cmin_x = lo;
            if (hi > cmax_x) cmax_x = hi;
            hit_contour = true;
        }
    }

    void STDMETHODCALLTYPE BeginFigure(D2D1_POINT_2F startPoint, D2D1_FIGURE_BEGIN) override {
        flush_contour();
        cx = sx = origin_x + startPoint.x;
        cy = sy = origin_y + startPoint.y;
        have_cur = true;
        hit_contour = false;
        cmin_x = 1e30f;
        cmax_x = -1e30f;
    }

    void STDMETHODCALLTYPE AddLines(const D2D1_POINT_2F *points, UINT32 pointsCount) override {
        for (UINT32 i = 0; i < pointsCount; i++) {
            float nx = origin_x + points[i].x;
            float ny = origin_y + points[i].y;
            if (have_cur) test_seg(cx, cy, nx, ny);
            cx = nx;
            cy = ny;
        }
    }

    void STDMETHODCALLTYPE AddBeziers(const D2D1_BEZIER_SEGMENT *beziers, UINT32 beziersCount) override {
        for (UINT32 i = 0; i < beziersCount; i++) {
            float x0 = cx, y0 = cy;
            float x1 = origin_x + beziers[i].point1.x, y1 = origin_y + beziers[i].point1.y;
            float x2 = origin_x + beziers[i].point2.x, y2 = origin_y + beziers[i].point2.y;
            float x3 = origin_x + beziers[i].point3.x, y3 = origin_y + beziers[i].point3.y;
            float px = x0, py = y0;
            const int kSteps = 6;
            for (int s = 1; s <= kSteps; s++) {
                float t = (float)s / (float)kSteps;
                float u = 1.0f - t;
                float nx = u*u*u*x0 + 3.0f*u*u*t*x1 + 3.0f*u*t*t*x2 + t*t*t*x3;
                float ny = u*u*u*y0 + 3.0f*u*u*t*y1 + 3.0f*u*t*t*y2 + t*t*t*y3;
                if (have_cur) test_seg(px, py, nx, ny);
                px = nx;
                py = ny;
            }
            cx = x3;
            cy = y3;
        }
    }

    void STDMETHODCALLTYPE EndFigure(D2D1_FIGURE_END figureEnd) override {
        if (have_cur && figureEnd == D2D1_FIGURE_END_CLOSED) {
            test_seg(cx, cy, sx, sy);
        }
        flush_contour();
        have_cur = false;
    }
};

struct DwSkipInkCollector final : public IDWriteTextRenderer {
    float target_baseline_y;
    DwBandSink *sink;

    DwSkipInkCollector(float by, DwBandSink *s) : target_baseline_y(by), sink(s) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **ppv) override {
        if (ppv) *ppv = NULL;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
    ULONG STDMETHODCALLTYPE Release() override { return 1; }
    HRESULT STDMETHODCALLTYPE IsPixelSnappingDisabled(void *, BOOL *isDisabled) override {
        if (isDisabled) *isDisabled = TRUE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetCurrentTransform(void *, DWRITE_MATRIX *transform) override {
        if (transform) {
            transform->m11 = 1.0f; transform->m12 = 0.0f;
            transform->m21 = 0.0f; transform->m22 = 1.0f;
            transform->dx = 0.0f; transform->dy = 0.0f;
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE GetPixelsPerDip(void *, FLOAT *pixelsPerDip) override {
        if (pixelsPerDip) *pixelsPerDip = 1.0f;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DrawGlyphRun(void *, FLOAT baselineOriginX, FLOAT baselineOriginY,
                                           DWRITE_MEASURING_MODE, const DWRITE_GLYPH_RUN *glyphRun,
                                           const DWRITE_GLYPH_RUN_DESCRIPTION *, IUnknown *) override {
        if (!glyphRun || !glyphRun->fontFace || !sink) return S_OK;
        if (fabsf(baselineOriginY - target_baseline_y) > 2.0f) return S_OK;
        sink->origin_x = baselineOriginX;
        sink->origin_y = baselineOriginY;
        glyphRun->fontFace->GetGlyphRunOutline(
            glyphRun->fontEmSize,
            glyphRun->glyphIndices,
            glyphRun->glyphAdvances,
            glyphRun->glyphOffsets,
            glyphRun->glyphCount,
            glyphRun->isSideways,
            (glyphRun->bidiLevel & 1) != 0 ? TRUE : FALSE,
            sink);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DrawUnderline(void *, FLOAT, FLOAT, const DWRITE_UNDERLINE *, IUnknown *) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE DrawStrikethrough(void *, FLOAT, FLOAT, const DWRITE_STRIKETHROUGH *, IUnknown *) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE DrawInlineObject(void *, FLOAT, FLOAT, IDWriteInlineObject *, BOOL, BOOL, IUnknown *) override { return S_OK; }
};

static size_t dwrite_collect_line_skip_ink(IDWriteTextLayout *tl,
                                           float layout_draw_x,
                                           float layout_draw_y,
                                           float baseline_y,
                                           float stroke_y,
                                           float thick,
                                           LpSpan1D *skips,
                                           size_t max_skips) {
    if (!tl || !skips || max_skips == 0u) return 0u;
    float gap = fmaxf_(1.0f, thick * 0.65f);
    DwBandSink sink(stroke_y - 0.5f, stroke_y + thick + 0.5f, gap, skips, max_skips);
    DwSkipInkCollector collector(baseline_y, &sink);
    tl->Draw(NULL, &collector, layout_draw_x, layout_draw_y);
    return sink.count;
}

static bool dw_line_is_last_in_para(const DWRITE_LINE_METRICS *lm, UINT32 actual, UINT32 k) {
    if (!lm || k >= actual) return false;
    return (k + 1u == actual) || (lm[k].newlineLength > 0u);
}

static float dw_line_align_dx(const DWRITE_LINE_METRICS *lm, UINT32 actual, UINT32 k,
                              float min_l, float max_r, float draw_x,
                              const LpComputedStyle *cs, float avail_w) {
    if (!cs || cs->text_align_last == LP_TAL_AUTO || !isfinite(avail_w) || avail_w <= 0.5f) return 0.0f;
    if (!dw_line_is_last_in_para(lm, actual, k)) return 0.0f;
    LpTextAlign ta_norm = lp_text_align_resolve(cs->text_align, cs->direction_rtl);
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);
    if (ta_last == ta_norm || ta_last == LP_TA_JUSTIFY) return 0.0f;
    float lw = max_r - min_l;
    float cur_off = min_l - draw_x;
    float target = 0.0f;
    if (ta_last == LP_TA_CENTER) target = fmaxf_(0.0f, (avail_w - lw) * 0.5f);
    else if (ta_last == LP_TA_RIGHT) target = fmaxf_(0.0f, avail_w - lw);
    return target - cur_off;
}

static void dw_utf16_slice_to_utf8(const char *prep_utf8, UINT32 u16_start, UINT32 u16_end,
                                   size_t *out_b0, size_t *out_b1) {
    size_t b0 = 0, b1 = 0;
    if (!prep_utf8) { *out_b0 = 0; *out_b1 = 0; return; }
    UINT32 u16 = 0;
    size_t i = 0;
    bool got0 = false;
    while (prep_utf8[i]) {
        if (!got0 && u16 >= u16_start) { b0 = i; got0 = true; }
        if (u16 >= u16_end) { b1 = i; *out_b0 = got0 ? b0 : i; *out_b1 = b1; return; }
        unsigned char c = (unsigned char)prep_utf8[i];
        if (c < 0x80u) { i += 1; u16 += 1; }
        else if ((c & 0xE0u) == 0xC0u && prep_utf8[i + 1]) { i += 2; u16 += 1; }
        else if ((c & 0xF0u) == 0xE0u && prep_utf8[i + 1] && prep_utf8[i + 2]) { i += 3; u16 += 1; }
        else if ((c & 0xF8u) == 0xF0u && prep_utf8[i + 1] && prep_utf8[i + 2] && prep_utf8[i + 3]) { i += 4; u16 += 2; }
        else { i += 1; u16 += 1; }
    }
    *out_b0 = got0 ? b0 : i;
    *out_b1 = i;
}

static bool dw_draw_justified_last_line(LpTextMeasurer *measurer, ID2D1RenderTarget *rt,
                                        ID2D1SolidColorBrush *solid, const char *line_utf8, size_t line_len,
                                        const LpComputedStyle *cs, float draw_x, float line_y, float avail_w) {
    if (!measurer || !rt || !solid || !line_utf8 || line_len == 0 || !isfinite(avail_w) || avail_w <= 0.5f) return false;
    while (line_len > 0 && (line_utf8[line_len - 1] == ' ' || line_utf8[line_len - 1] == '\t' ||
                            line_utf8[line_len - 1] == '\n' || line_utf8[line_len - 1] == '\r')) line_len--;
    if (line_len == 0) return false;
    /* Split into words separated by single/multiple spaces */
    size_t wstarts[64], wlens[64];
    size_t nw = 0;
    size_t pos = 0;
    while (pos < line_len && nw < 64u) {
        while (pos < line_len && (line_utf8[pos] == ' ' || line_utf8[pos] == '\t')) pos++;
        if (pos >= line_len) break;
        size_t ws = pos;
        while (pos < line_len && line_utf8[pos] != ' ' && line_utf8[pos] != '\t') pos++;
        wstarts[nw] = ws;
        wlens[nw] = pos - ws;
        nw++;
    }
    if (nw < 2u) return false;
    LpComputedStyle *wcs = (LpComputedStyle *)malloc(sizeof(*wcs));
    if (!wcs) return false;
    *wcs = *cs;
    wcs->text_align = LP_TA_LEFT;
    wcs->text_align_last = LP_TAL_AUTO;
    wcs->white_space = LP_WS_PRE;
    wcs->text_decoration = 0u;
    wcs->decorations_in_effect = 0u;
    wcs->text_emphasis_shape = LP_TE_SHAPE_NONE;

    float wwidths[64];
    float sum_w = 0.0f;
    char wbuf[256];
    for (size_t i = 0; i < nw; i++) {
        size_t cl = wlens[i] < sizeof(wbuf) - 1u ? wlens[i] : sizeof(wbuf) - 1u;
        memcpy(wbuf, line_utf8 + wstarts[i], cl);
        wbuf[cl] = '\0';
        LpTextMetrics wm;
        memset(&wm, 0, sizeof(wm));
        lp_measurer_measure(measurer, wbuf, wcs, INFINITY, 0, &wm);
        wwidths[i] = wm.width;
        sum_w += wm.width;
    }
    float gap = (avail_w > sum_w) ? ((avail_w - sum_w) / (float)(nw - 1u)) : 0.0f;
    float cur_x = draw_x;
    for (size_t i = 0; i < nw; i++) {
        size_t cl = wlens[i] < sizeof(wbuf) - 1u ? wlens[i] : sizeof(wbuf) - 1u;
        memcpy(wbuf, line_utf8 + wstarts[i], cl);
        wbuf[cl] = '\0';
        LpDwTextInfo wi;
        memset(&wi, 0, sizeof(wi));
        IDWriteTextLayout *wtl = lp_dwrite_create_text_layout(measurer, wbuf, wcs, INFINITY, 0, &wi);
        if (wtl) {
            rt->DrawTextLayout(D2D1::Point2F(cur_x, line_y), wtl, solid, D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
            lp_dwrite_release(wtl);
        }
        cur_x += wwidths[i] + gap;
    }
    free(wcs);
    return true;
}

static void paint_d2d_draw_layout_tal(LpTextMeasurer *measurer, ID2D1RenderTarget *rt,
                                      ID2D1SolidColorBrush *solid, IDWriteTextLayout *tl,
                                      const char *prep_utf8, const LpComputedStyle *cs, const LpDwTextInfo *info,
                                      float draw_x, float draw_y, float avail_w, uint32_t indent_prefix) {
    if (!rt || !solid || !tl) return;
    bool has_tal = (cs && cs->text_align_last != LP_TAL_AUTO && isfinite(avail_w) && avail_w > 0.5f);
    if (!has_tal) {
        rt->DrawTextLayout(D2D1::Point2F(draw_x, draw_y), tl, solid, D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
        return;
    }
    DWRITE_LINE_METRICS lm_stack[16];
    DWRITE_LINE_METRICS *lm = lm_stack;
    UINT32 actual = 0;
    HRESULT lhr = tl->GetLineMetrics(lm_stack, 16, &actual);
    if (lhr == E_NOT_SUFFICIENT_BUFFER && actual > 16) {
        lm = (DWRITE_LINE_METRICS *)malloc(actual * sizeof(DWRITE_LINE_METRICS));
        if (lm) lhr = tl->GetLineMetrics(lm, actual, &actual);
    }
    if (FAILED(lhr) || !lm || actual == 0) {
        if (lm && lm != lm_stack) free(lm);
        rt->DrawTextLayout(D2D1::Point2F(draw_x, draw_y), tl, solid, D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
        return;
    }
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);
    UINT32 acc = 0;
    for (UINT32 k = 0; k < actual; k++) {
        UINT32 trim = (cs->white_space == LP_WS_PRE) ? lm[k].newlineLength : lm[k].trailingWhitespaceLength;
        UINT32 vis_end = acc + (lm[k].length > trim ? lm[k].length - trim : 0u);
        UINT32 vis_start = acc + ((k == 0 && indent_prefix > 0u) ? indent_prefix : 0u);
        acc += lm[k].length;
        float line_y0 = draw_y + (float)k * info->line_height_px;
        float line_y1 = line_y0 + info->line_height_px;
        if (vis_end <= vis_start) continue;

        bool is_last = dw_line_is_last_in_para(lm, actual, k);
        if (is_last && ta_last == LP_TA_JUSTIFY && prep_utf8 && measurer) {
            UINT32 u0 = vis_start >= indent_prefix ? (vis_start - indent_prefix) : 0u;
            UINT32 u1 = vis_end >= indent_prefix ? (vis_end - indent_prefix) : 0u;
            size_t b0 = 0, b1 = 0;
            dw_utf16_slice_to_utf8(prep_utf8, u0, u1, &b0, &b1);
            if (b1 > b0 && dw_draw_justified_last_line(measurer, rt, solid, prep_utf8 + b0, b1 - b0,
                                                       cs, draw_x, line_y0, avail_w)) {
                continue;
            }
        }
        float extra_dx = 0.0f;
        if (is_last) {
            DWRITE_HIT_TEST_METRICS htm_stack[8];
            DWRITE_HIT_TEST_METRICS *htm = htm_stack;
            UINT32 hc = 0;
            HRESULT hhr = tl->HitTestTextRange(vis_start, vis_end - vis_start, draw_x, draw_y, htm_stack, 8, &hc);
            if (hhr == E_NOT_SUFFICIENT_BUFFER && hc > 8) {
                htm = (DWRITE_HIT_TEST_METRICS *)malloc(hc * sizeof(DWRITE_HIT_TEST_METRICS));
                if (htm) hhr = tl->HitTestTextRange(vis_start, vis_end - vis_start, draw_x, draw_y, htm, hc, &hc);
            }
            if (SUCCEEDED(hhr) && htm && hc > 0) {
                float min_l = htm[0].left, max_r = htm[0].left + htm[0].width;
                for (UINT32 j = 1; j < hc; j++) {
                    if (htm[j].left < min_l) min_l = htm[j].left;
                    if (htm[j].left + htm[j].width > max_r) max_r = htm[j].left + htm[j].width;
                }
                extra_dx = dw_line_align_dx(lm, actual, k, min_l, max_r, draw_x, cs, avail_w);
            }
            if (htm && htm != htm_stack) free(htm);
        }
        rt->PushAxisAlignedClip(D2D1::RectF(draw_x - 128.0f, line_y0, draw_x + avail_w + 128.0f, line_y1),
                                D2D1_ANTIALIAS_MODE_ALIASED);
        rt->DrawTextLayout(D2D1::Point2F(draw_x + extra_dx, draw_y), tl, solid, D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
        rt->PopAxisAlignedClip();
    }
    if (lm != lm_stack) free(lm);
}

static void paint_d2d_layout_decorations(ID2D1Factory *factory, ID2D1RenderTarget *rt,
                                         ID2D1SolidColorBrush *solid, IDWriteTextLayout *tl,
                                         const char *prep_utf8,
                                         const LpComputedStyle *cs, const LpDwTextInfo *info,
                                         float draw_x, float draw_y, float avail_w, bool ul_local_over,
                                         uint8_t mask_filter, uint32_t indent_prefix, LpColor color) {
    uint8_t td = (cs->decorations_in_effect ? cs->decorations_in_effect : cs->text_decoration) & mask_filter;
    if (!td || ((color >> 24) & 0xFFu) == 0 || !tl) return;

    LpTextDecorationStyle td_style = cs->decorations_in_effect ? cs->decorations_style_in_effect : cs->text_decoration_style;
    LpTextDecorationThicknessKind td_tkind = cs->decorations_in_effect ? cs->decorations_thickness_kind_in_effect : cs->text_decoration_thickness_kind;
    LpCssLength td_tlen = cs->decorations_in_effect ? cs->decorations_thickness_in_effect : cs->text_decoration_thickness;

    float font_px = fmaxf_(1.0f, info->font_px);
    float thick = lp_text_decoration_thickness_px(td_tkind, td_tlen, font_px, info->underline_thick_px);
    bool do_skip_ink = (cs->text_decoration_skip_ink != LP_TDSI_NONE);
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);

    DWRITE_TEXT_METRICS tmx;
    memset(&tmx, 0, sizeof(tmx));
    if (FAILED(tl->GetMetrics(&tmx)) || tmx.lineCount == 0) return;

    DWRITE_LINE_METRICS lm_stack[16];
    DWRITE_LINE_METRICS *lm = lm_stack;
    UINT32 actual = 0;
    HRESULT lhr = tl->GetLineMetrics(lm_stack, 16, &actual);
    if (lhr == E_NOT_SUFFICIENT_BUFFER && actual > 16) {
        lm = (DWRITE_LINE_METRICS *)malloc(actual * sizeof(DWRITE_LINE_METRICS));
        if (lm) lhr = tl->GetLineMetrics(lm, actual, &actual);
    }
    if (FAILED(lhr) || !lm || actual == 0) {
        if (lm && lm != lm_stack) free(lm);
        return;
    }

    solid->SetColor(to_color(color, 1.0f));
    UINT32 acc = 0;
    float ascent = fmaxf_(1.0f, info->ascent_px);
    float descent = fmaxf_(1.0f, info->descent_px);
    for (UINT32 k = 0; k < actual; k++) {
        UINT32 trim = (cs->white_space == LP_WS_PRE) ? lm[k].newlineLength : lm[k].trailingWhitespaceLength;
        UINT32 vis_end = acc + (lm[k].length > trim ? lm[k].length - trim : 0u);
        UINT32 vis_start = acc + ((k == 0 && indent_prefix > 0u) ? indent_prefix : 0u);
        acc += lm[k].length;
        if (vis_end <= vis_start) continue;

        DWRITE_HIT_TEST_METRICS htm_stack[8];
        DWRITE_HIT_TEST_METRICS *htm = htm_stack;
        UINT32 hc = 0;
        HRESULT hhr = tl->HitTestTextRange(vis_start, vis_end - vis_start, draw_x, draw_y, htm_stack, 8, &hc);
        if (hhr == E_NOT_SUFFICIENT_BUFFER && hc > 8) {
            htm = (DWRITE_HIT_TEST_METRICS *)malloc(hc * sizeof(DWRITE_HIT_TEST_METRICS));
            if (htm) hhr = tl->HitTestTextRange(vis_start, vis_end - vis_start, draw_x, draw_y, htm, hc, &hc);
        }
        if (SUCCEEDED(hhr) && htm && hc > 0) {
            float min_l = htm[0].left, max_r = htm[0].left + htm[0].width;
            for (UINT32 j = 1; j < hc; j++) {
                if (htm[j].left < min_l) min_l = htm[j].left;
                if (htm[j].left + htm[j].width > max_r) max_r = htm[j].left + htm[j].width;
            }
            float extra_dx = dw_line_align_dx(lm, actual, k, min_l, max_r, draw_x, cs, avail_w);
            min_l += extra_dx;
            max_r += extra_dx;
            float lw = max_r - min_l;
            if (cs->text_align_last != LP_TAL_AUTO && ta_last == LP_TA_JUSTIFY &&
                dw_line_is_last_in_para(lm, actual, k) && isfinite(avail_w) && avail_w > lw && prep_utf8) {
                UINT32 u0 = vis_start >= indent_prefix ? (vis_start - indent_prefix) : 0u;
                UINT32 u1 = vis_end >= indent_prefix ? (vis_end - indent_prefix) : 0u;
                size_t b0 = 0, b1 = 0;
                dw_utf16_slice_to_utf8(prep_utf8, u0, u1, &b0, &b1);
                if (b1 > b0 && memchr(prep_utf8 + b0, ' ', b1 - b0) != NULL) {
                    min_l = draw_x;
                    lw = avail_w;
                }
            }
            if (lw > 0.25f) {
                float baseline_y = draw_y + (float)k * info->line_height_px + info->baseline_px;
                float line_top_y = baseline_y - ascent;
                if (td & LP_TD_UNDERLINE) {
                    float ul_y;
                    int ddir = 1;
                    if (ul_local_over) {
                        float u_off = lp_text_underline_offset_px(cs, font_px, 0.0f);
                        ul_y = line_top_y - thick - u_off;
                        ddir = -1;
                    } else {
                        ul_y = lp_text_underline_y_px(cs, baseline_y, descent, font_px,
                                                      fmaxf_(0.5f, font_px * 0.03f), info->underline_pos_px);
                    }
                    if (do_skip_ink) {
                        LpSpan1D skips[64], segs[64];
                        size_t ns = dwrite_collect_line_skip_ink(tl, draw_x + extra_dx, draw_y,
                                                                 baseline_y, ul_y, thick, skips, 64u);
                        size_t nseg = lp_skip_ink_subtract(min_l, min_l + lw, skips, ns, segs, 64u);
                        for (size_t si = 0; si < nseg; si++) {
                            paint_d2d_decoration_stroke(factory, rt, solid, segs[si].x0, ul_y,
                                                        segs[si].x1 - segs[si].x0, thick, td_style, ddir);
                        }
                    } else {
                        paint_d2d_decoration_stroke(factory, rt, solid, min_l, ul_y, lw, thick, td_style, ddir);
                    }
                }
                if (td & LP_TD_OVERLINE) {
                    float ol_y = line_top_y - thick;
                    if (do_skip_ink) {
                        LpSpan1D skips[64], segs[64];
                        size_t ns = dwrite_collect_line_skip_ink(tl, draw_x + extra_dx, draw_y,
                                                                 baseline_y, ol_y, thick, skips, 64u);
                        size_t nseg = lp_skip_ink_subtract(min_l, min_l + lw, skips, ns, segs, 64u);
                        for (size_t si = 0; si < nseg; si++) {
                            paint_d2d_decoration_stroke(factory, rt, solid, segs[si].x0, ol_y,
                                                        segs[si].x1 - segs[si].x0, thick, td_style, -1);
                        }
                    } else {
                        paint_d2d_decoration_stroke(factory, rt, solid, min_l, ol_y, lw, thick, td_style, -1);
                    }
                }
                if (td & LP_TD_LINE_THROUGH) {
                    paint_d2d_decoration_stroke(factory, rt, solid, min_l, baseline_y - 0.35f * ascent - thick * 0.5f, lw, thick, td_style, 1);
                }
            }
        }
        if (htm && htm != htm_stack) free(htm);
    }
    if (lm != lm_stack) free(lm);
}

static void paint_d2d_text_emphasis(LpTextMeasurer *measurer, ID2D1RenderTarget *rt,
                                    ID2D1SolidColorBrush *solid, IDWriteTextLayout *tl,
                                    const char *prep_utf8, const LpComputedStyle *cs, const LpDwTextInfo *info,
                                    float draw_x, float draw_y, float avail_w, uint32_t indent_prefix,
                                    LpColor glyph_color) {
    if (!measurer || !rt || !solid || !tl || !prep_utf8 || !lp_text_emphasis_active(cs)) return;
    const char *mark = lp_text_emphasis_mark_utf8(cs, false);
    if (!mark || !*mark) return;
    LpColor em_col = lp_text_emphasis_resolve_color(cs, glyph_color);
    if (((em_col >> 24) & 0xFFu) == 0u) return;

    LpComputedStyle *mcs = (LpComputedStyle *)malloc(sizeof(*mcs));
    if (!mcs) return;
    *mcs = *cs;
    mcs->font_size = fmaxf_(2.0f, cs->font_size * 0.5f);
    mcs->line_height_kind = LP_LH_NORMAL;
    mcs->text_align = LP_TA_LEFT;
    mcs->text_align_last = LP_TAL_AUTO;
    mcs->white_space = LP_WS_PRE;
    mcs->letter_spacing = 0.0f;
    mcs->text_decoration = 0u;
    mcs->decorations_in_effect = 0u;
    mcs->text_emphasis_shape = LP_TE_SHAPE_NONE;

    LpDwTextInfo minfo;
    memset(&minfo, 0, sizeof(minfo));
    IDWriteTextLayout *mtl = lp_dwrite_create_text_layout(measurer, mark, mcs, INFINITY, 0, &minfo);
    free(mcs);
    if (!mtl) return;

    DWRITE_TEXT_METRICS mtmx;
    memset(&mtmx, 0, sizeof(mtmx));
    mtl->GetMetrics(&mtmx);
    float mw = mtmx.width > 0.0f ? mtmx.width : minfo.width;
    bool is_under = (cs->text_emphasis_position & LP_TE_POS_UNDER) != 0u;

    DWRITE_LINE_METRICS lm_stack[16];
    DWRITE_LINE_METRICS *lm = lm_stack;
    UINT32 actual = 0;
    HRESULT lhr = tl->GetLineMetrics(lm_stack, 16, &actual);
    if (lhr == E_NOT_SUFFICIENT_BUFFER && actual > 16) {
        lm = (DWRITE_LINE_METRICS *)malloc(actual * sizeof(DWRITE_LINE_METRICS));
        if (lm) lhr = tl->GetLineMetrics(lm, actual, &actual);
    }
    if (FAILED(lhr) || !lm || actual == 0) {
        if (lm && lm != lm_stack) free(lm);
        lp_dwrite_release(mtl);
        return;
    }

    float line_dx[64];
    UINT32 line_u16_end[64];
    UINT32 max_l = actual < 64u ? actual : 64u;
    UINT32 acc = 0;
    for (UINT32 k = 0; k < max_l; k++) {
        UINT32 trim = (cs->white_space == LP_WS_PRE) ? lm[k].newlineLength : lm[k].trailingWhitespaceLength;
        UINT32 vis_end = acc + (lm[k].length > trim ? lm[k].length - trim : 0u);
        UINT32 vis_start = acc + ((k == 0 && indent_prefix > 0u) ? indent_prefix : 0u);
        acc += lm[k].length;
        line_u16_end[k] = acc;
        line_dx[k] = 0.0f;
        if (cs->text_align_last != LP_TAL_AUTO && vis_end > vis_start && dw_line_is_last_in_para(lm, actual, k)) {
            DWRITE_HIT_TEST_METRICS htm[8];
            UINT32 hc = 0;
            if (SUCCEEDED(tl->HitTestTextRange(vis_start, vis_end - vis_start, draw_x, draw_y, htm, 8, &hc)) && hc > 0) {
                float min_l = htm[0].left, max_r = htm[0].left + htm[0].width;
                for (UINT32 j = 1; j < hc; j++) {
                    if (htm[j].left < min_l) min_l = htm[j].left;
                    if (htm[j].left + htm[j].width > max_r) max_r = htm[j].left + htm[j].width;
                }
                line_dx[k] = dw_line_align_dx(lm, actual, k, min_l, max_r, draw_x, cs, avail_w);
            }
        }
    }

    solid->SetColor(to_color(em_col, 1.0f));
    UINT32 u16 = indent_prefix;
    UINT32 cur_line = 0;
    const unsigned char *s = (const unsigned char *)prep_utf8;
    while (*s) {
        uint32_t cp = 0u;
        UINT32 u16_step = 1u;
        if (*s < 0x80u) { cp = *s++; }
        else if ((*s & 0xE0u) == 0xC0u && s[1]) {
            cp = ((uint32_t)(s[0] & 0x1Fu) << 6) | (uint32_t)(s[1] & 0x3Fu);
            s += 2;
        } else if ((*s & 0xF0u) == 0xE0u && s[1] && s[2]) {
            cp = ((uint32_t)(s[0] & 0x0Fu) << 12) | ((uint32_t)(s[1] & 0x3Fu) << 6) | (uint32_t)(s[2] & 0x3Fu);
            s += 3;
        } else if ((*s & 0xF8u) == 0xF0u && s[1] && s[2] && s[3]) {
            cp = ((uint32_t)(s[0] & 0x07u) << 18) | ((uint32_t)(s[1] & 0x3Fu) << 12) |
                 ((uint32_t)(s[2] & 0x3Fu) << 6) | (uint32_t)(s[3] & 0x3Fu);
            s += 4;
            u16_step = 2u;
        } else { cp = *s++; }

        while (cur_line + 1u < max_l && u16 >= line_u16_end[cur_line]) cur_line++;
        bool is_comb = (cp >= 0x0300u && cp <= 0x036Fu) || (cp >= 0x1AB0u && cp <= 0x1AFFu) ||
                       (cp >= 0x1DC0u && cp <= 0x1DFFu) || (cp >= 0x20D0u && cp <= 0x20FFu) ||
                       (cp >= 0xFE00u && cp <= 0xFE0Fu) || (cp >= 0xFE20u && cp <= 0xFE2Fu);
        if (!is_comb && lp_text_emphasis_should_mark_cp(cp)) {
            DWRITE_HIT_TEST_METRICS hm;
            UINT32 hc = 0;
            if (SUCCEEDED(tl->HitTestTextRange(u16, u16_step, draw_x, draw_y, &hm, 1, &hc)) && hc > 0) {
                float cx = hm.left + hm.width * 0.5f + (cur_line < max_l ? line_dx[cur_line] : 0.0f);
                float baseline_y = draw_y + (float)cur_line * info->line_height_px + info->baseline_px;
                float line_top_y = baseline_y - fmaxf_(1.0f, info->ascent_px);
                float line_bot_y = baseline_y + fmaxf_(1.0f, info->descent_px);
                float my = is_under ? (line_bot_y - minfo.half_leading) : (line_top_y - minfo.baseline_px);
                rt->DrawTextLayout(D2D1::Point2F(cx - mw * 0.5f, my), mtl, solid, D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT);
            }
        }
        u16 += u16_step;
    }

    if (lm != lm_stack) free(lm);
    lp_dwrite_release(mtl);
}

static void paint_d2d_text_pass(LpTextMeasurer *measurer, ID2D1Factory *factory, ID2D1RenderTarget *rt,
                                ID2D1SolidColorBrush *solid,
                                IDWriteTextLayout *tl, IDWriteTextLayout *tl_tail,
                                const char *prep_utf8,
                                const LpComputedStyle *cs, const LpDwTextInfo *info,
                                float line0_x, float tail_x, float draw_y, float avail_w, bool ul_local_over,
                                LpColor glyph_color, LpColor dec_color, bool draw_emphasis) {
    uint8_t td_eff = cs->decorations_in_effect ? cs->decorations_in_effect : cs->text_decoration;
    if (td_eff & (LP_TD_UNDERLINE | LP_TD_OVERLINE)) {
        paint_d2d_layout_decorations(factory, rt, solid, tl, prep_utf8, cs, info, line0_x, draw_y, avail_w, ul_local_over,
                                     LP_TD_UNDERLINE | LP_TD_OVERLINE, info->indent_prefix, dec_color);
        if (tl_tail) {
            paint_d2d_layout_decorations(factory, rt, solid, tl_tail, NULL, cs, info, tail_x, draw_y + info->line_height_px,
                                         avail_w, ul_local_over, LP_TD_UNDERLINE | LP_TD_OVERLINE, 0u, dec_color);
        }
    }
    solid->SetColor(to_color(glyph_color, 1.0f));
    paint_d2d_draw_layout_tal(measurer, rt, solid, tl, prep_utf8, cs, info, line0_x, draw_y, avail_w, info->indent_prefix);
    if (tl_tail) {
        paint_d2d_draw_layout_tal(measurer, rt, solid, tl_tail, NULL, cs, info, tail_x, draw_y + info->line_height_px, avail_w, 0u);
    }
    if (td_eff & LP_TD_LINE_THROUGH) {
        paint_d2d_layout_decorations(factory, rt, solid, tl, prep_utf8, cs, info, line0_x, draw_y, avail_w, ul_local_over,
                                     LP_TD_LINE_THROUGH, info->indent_prefix, dec_color);
        if (tl_tail) {
            paint_d2d_layout_decorations(factory, rt, solid, tl_tail, NULL, cs, info, tail_x, draw_y + info->line_height_px,
                                         avail_w, ul_local_over, LP_TD_LINE_THROUGH, 0u, dec_color);
        }
    }
    if (draw_emphasis && lp_text_emphasis_active(cs)) {
        paint_d2d_text_emphasis(measurer, rt, solid, tl, prep_utf8, cs, info, line0_x, draw_y, avail_w, info->indent_prefix, glyph_color);
    }
}

static UINT32 utf8_byte_to_utf16_offset(const char *s, int byte_off) {
    if (!s || byte_off <= 0) return 0;
    UINT32 u16 = 0;
    int i = 0;
    while (i < byte_off && s[i] != '\0') {
        unsigned char c = (unsigned char)s[i];
        if (c < 0x80u) {
            i += 1;
            u16 += 1;
        } else if ((c & 0xE0u) == 0xC0u) {
            i += 2;
            u16 += 1;
        } else if ((c & 0xF0u) == 0xE0u) {
            i += 3;
            u16 += 1;
        } else if ((c & 0xF8u) == 0xF0u) {
            i += 4;
            u16 += 2; /* surrogate pair */
        } else {
            i += 1;
            u16 += 1;
        }
    }
    return u16;
}

static void paint_d2d_selection_rects(Painter *p, IDWriteTextLayout *tl,
                                      UINT32 u16_start, UINT32 u16_len,
                                      float origin_x, float origin_y, LpColor sel_bg) {
    if (!p || !tl || u16_len == 0 || ((sel_bg >> 24) & 0xFFu) == 0u) return;
    UINT32 actual = 0;
    HRESULT hr = tl->HitTestTextRange(u16_start, u16_len, origin_x, origin_y, NULL, 0, &actual);
    if (actual == 0 || (hr != E_NOT_SUFFICIENT_BUFFER && FAILED(hr))) return;
    DWRITE_HIT_TEST_METRICS stack_m[16];
    DWRITE_HIT_TEST_METRICS *m = (actual <= 16u) ? stack_m : (DWRITE_HIT_TEST_METRICS *)malloc(actual * sizeof(*m));
    if (!m) return;
    if (SUCCEEDED(tl->HitTestTextRange(u16_start, u16_len, origin_x, origin_y, m, actual, &actual))) {
        set_solid(p, sel_bg, 1.0f);
        for (UINT32 i = 0; i < actual; i++) {
            if (m[i].width > 0.0f && m[i].height > 0.0f) {
                p->ctx->rt->FillRectangle(
                    D2D1::RectF(m[i].left, m[i].top, m[i].left + m[i].width, m[i].top + m[i].height),
                    p->solid);
            }
        }
    }
    if (m != stack_m) free(m);
}

static void paint_d2d_text_shadows(Painter *p, IDWriteTextLayout *tl, IDWriteTextLayout *tl_tail,
                                   const char *prep_utf8,
                                   const LpComputedStyle *cs, const LpDwTextInfo *info,
                                   const LpTextShadow *shadows, uint8_t shadow_count,
                                   float layout_w, bool ul_local_over,
                                   float line0_dx, float line0_x, float base_x, float draw_y) {
    if (!shadows || shadow_count == 0) return;
    ID2D1RenderTarget *rt = p->ctx->rt;
    float dpi_x = 96.0f, dpi_y = 96.0f;
    rt->GetDpi(&dpi_x, &dpi_y);
    double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
    D2D1_MATRIX_3X2_F cur_m;
    rt->GetTransform(&cur_m);
    double scale = fmax(hypot((double)cur_m._11 * dsx, (double)cur_m._12 * dsy),
                        hypot((double)cur_m._21 * dsx, (double)cur_m._22 * dsy));
    if (!isfinite(scale) || scale < 1.0) scale = 1.0;
    if (scale > 8.0) scale = 8.0;

    float font_px = fmaxf_(1.0f, info->font_px);
    double min_x = fmin(0.0, (double)line0_dx) - font_px * 0.25;
    double max_x = fmax((double)layout_w, (double)info->width) + fmax(0.0, (double)line0_dx) + font_px * 0.5;
    double min_y = -(double)font_px * 0.5;
    double max_y = (double)fmaxf_(info->height, info->line_height_px) + (double)font_px * 0.5;

    for (int si = (int)shadow_count - 1; si >= 0; si--) {
        const LpTextShadow *sh = &shadows[si];
        if (((sh->color >> 24) & 0xFFu) == 0) continue;
        if (sh->blur <= 1e-4f) {
            paint_d2d_text_pass(p->ctx->measurer, p->ctx->factory, rt, p->solid, tl, tl_tail, prep_utf8, cs, info,
                                line0_x + sh->offset_x, base_x + sh->offset_x,
                                draw_y + sh->offset_y, layout_w, ul_local_over, sh->color, sh->color, false);
        } else {
            IWICImagingFactory *wic = d2d_ensure_wic(p);
            if (!wic) continue;
            double pad = ceil((double)sh->blur * 1.5) + 2.0;
            double bx0 = floor(min_x - pad);
            double by0 = floor(min_y - pad);
            double bw = ceil(max_x + pad) - bx0;
            double bh = ceil(max_y + pad) - by0;
            int pw = (int)ceil(bw * scale);
            int ph = (int)ceil(bh * scale);
            if (pw > 0 && ph > 0 && pw <= 8192 && ph <= 8192 && (int64_t)pw * ph <= 16000000) {
                IWICBitmap *sbmp = NULL;
                ID2D1RenderTarget *srt = NULL;
                ID2D1SolidColorBrush *ssolid = NULL;
                float sdpi = (float)(96.0 * scale);
                D2D1_RENDER_TARGET_PROPERTIES rtp = D2D1::RenderTargetProperties(
                    D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                    sdpi, sdpi);
                if (SUCCEEDED(wic->CreateBitmap((UINT)pw, (UINT)ph, GUID_WICPixelFormat32bppPBGRA,
                                                WICBitmapCacheOnDemand, &sbmp)) && sbmp &&
                    SUCCEEDED(p->ctx->factory->CreateWicBitmapRenderTarget(sbmp, rtp, &srt)) && srt &&
                    SUCCEEDED(srt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &ssolid)) && ssolid) {
                    lpw_configure_text_rendering(srt, lp_dwrite_factory(p->ctx->measurer));
                    srt->BeginDraw();
                    srt->SetTransform(D2D1::IdentityMatrix());
                    srt->Clear(D2D1::ColorF(0, 0, 0, 0));
                    paint_d2d_text_pass(p->ctx->measurer, p->ctx->factory, srt, ssolid, tl, tl_tail, prep_utf8, cs, info,
                                        line0_dx - (float)bx0, -(float)bx0, -(float)by0, layout_w, ul_local_over,
                                        sh->color, sh->color, false);
                    if (SUCCEEDED(srt->EndDraw())) {
                        WICRect rfull = { 0, 0, (INT)pw, (INT)ph };
                        IWICBitmapLock *lock = NULL;
                        if (SUCCEEDED(sbmp->Lock(&rfull, WICBitmapLockRead | WICBitmapLockWrite, &lock)) && lock) {
                            UINT stride = 0, bsz = 0;
                            BYTE *ptr = NULL;
                            if (SUCCEEDED(lock->GetStride(&stride)) &&
                                SUCCEEDED(lock->GetDataPointer(&bsz, &ptr)) && ptr) {
                                LpFilterList fl;
                                memset(&fl, 0, sizeof(fl));
                                fl.count = 1;
                                fl.ops[0].kind = LP_FILTER_BLUR;
                                fl.ops[0].amount = sh->blur * 0.5f;
                                lp_filter_apply_buffer(&fl, ptr, (uint32_t)pw, (uint32_t)ph, stride,
                                                       LP_FILTER_FMT_BGRA8_PREMUL, scale, false);
                                ID2D1Bitmap *out_bmp = NULL;
                                D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                                    sdpi, sdpi);
                                if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)pw, (UINT)ph), ptr, stride, bp, &out_bmp)) && out_bmp) {
                                    float dx = base_x + sh->offset_x + (float)bx0;
                                    float dy = draw_y + sh->offset_y + (float)by0;
                                    D2D1_RECT_F dst_r = D2D1::RectF(
                                        dx, dy, dx + (float)((double)pw / scale), dy + (float)((double)ph / scale));
                                    rt->DrawBitmap(out_bmp, dst_r, 1.0f, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
                                    out_bmp->Release();
                                }
                            }
                            lock->Release();
                        }
                    }
                }
                safe_release(ssolid);
                safe_release(srt);
                safe_release(sbmp);
            }
        }
    }
}

static void paint_text_sel_impl(Painter *p, const char *txt, const LpComputedStyle *cs, LpColor color, float x, float y,
                                float avail_w, float avail_h, float wrap_w_override, int32_t max_lines_override,
                                bool vertical_center, const LpLayoutNode *sel_node, bool ul_local_over) {
    if (!txt || !*txt || avail_w <= 0.5f) return;
    if (cs && lp_wm_is_vertical(cs->writing_mode)) {
        LpComputedStyle *cs_h = (LpComputedStyle *)malloc(sizeof(*cs_h));
        if (!cs_h) return;
        *cs_h = *cs;
        cs_h->writing_mode = LP_WM_HORIZONTAL_TB;
        cs_h->text_orientation = LP_TEXT_ORIENT_MIXED;
        if (cs->text_combine_upright == LP_TCU_ALL) {
            cs_h->white_space = LP_WS_NOWRAP;
            cs_h->text_align = LP_TA_LEFT;
            cs_h->text_combine_upright = LP_TCU_NONE;
            LpTextMetrics m;
            memset(&m, 0, sizeof(m));
            lp_measurer_measure(p->ctx->measurer, txt, cs_h, INFINITY, 1, &m);
            float target_w = fmaxf_(cs->font_size * 1.1f, 1.0f);
            float sx = (m.width > target_w && m.width > 0.5f) ? (target_w / m.width) : 1.0f;
            float draw_w = m.width * sx;
            float dx = (avail_w - draw_w) * 0.5f;
            float dy = (avail_h > 0.5f) ? (avail_h - m.height) * 0.5f : 0.0f;
            D2D1_MATRIX_3X2_F prev_xf;
            p->ctx->rt->GetTransform(&prev_xf);
            D2D1_MATRIX_3X2_F xf = D2D1::Matrix3x2F::Scale(sx, 1.0f) *
                                   D2D1::Matrix3x2F::Translation(x + dx, y + dy) * prev_xf;
            p->ctx->rt->SetTransform(xf);
            paint_text_sel_impl(p, txt, cs_h, color, 0.0f, 0.0f,
                                fmaxf_(m.width + 2.0f, 1.0f), fmaxf_(m.height, 1.0f),
                                INFINITY, max_lines_override, false, sel_node, ul_local_over);
            p->ctx->rt->SetTransform(prev_xf);
            free(cs_h);
            return;
        }
        if (lp_wm_uses_upright(cs->writing_mode, cs->text_orientation)) {
            LpNativeTypography tp;
            LpNativeError tp_err;
            memset(&tp, 0, sizeof(tp));
            memset(&tp_err, 0, sizeof(tp_err));
            float step = roundf(cs->font_size * 1.1875f);
            if (lp_measurer_typography(p->ctx->measurer, cs, &tp, &tp_err) == LP_NATIVE_READY &&
                isfinite(tp.ascent_css_px) && isfinite(tp.descent_css_px) &&
                (tp.ascent_css_px + tp.descent_css_px) > 0.5f) {
                step = roundf(tp.ascent_css_px + tp.descent_css_px);
            }
            step += cs->letter_spacing;
            if (step < 1.0f) step = 1.0f;
            float col_w = lp_measurer_line_height(p->ctx->measurer, cs);
            if (!isfinite(col_w) || col_w < 1.0f) col_w = cs->font_size;
            bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
            bool preserve_ws = (cs->white_space == LP_WS_PRE || cs->white_space == LP_WS_PRE_WRAP ||
                                cs->white_space_collapse == LP_WSC_BREAK_SPACES);
            bool preserve_nl = preserve_ws || (cs->white_space == LP_WS_PRE_LINE);
            bool block_rl = lp_wm_is_block_rl(cs->writing_mode);
            int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
            int32_t col_idx = 0;
            float cur_y = 0.0f;
            bool prev_space = !preserve_ws;
            cs_h->line_height_kind = LP_LH_PX;
            cs_h->line_height = step;
            cs_h->text_align = LP_TA_LEFT;
            cs_h->text_align_last = LP_TAL_AUTO;
            cs_h->white_space = LP_WS_PRE;
            cs_h->letter_spacing = 0.0f;
            cs_h->text_emphasis_shape = LP_TE_SHAPE_NONE;
            bool has_em = lp_text_emphasis_active(cs);
            const char *em_mark = has_em ? lp_text_emphasis_mark_utf8(cs, true) : NULL;
            LpColor em_col = has_em ? lp_text_emphasis_resolve_color(cs, color) : 0u;
            bool em_left = (cs->text_emphasis_position & LP_TE_POS_LEFT) != 0u;
            LpComputedStyle *cs_em = NULL;
            LpTextMetrics em_m;
            memset(&em_m, 0, sizeof(em_m));
            if (has_em && em_mark && *em_mark && ((em_col >> 24) & 0xFFu) > 0u) {
                cs_em = (LpComputedStyle *)malloc(sizeof(*cs_em));
                if (cs_em) {
                    *cs_em = *cs_h;
                    cs_em->font_size = fmaxf_(2.0f, cs->font_size * 0.5f);
                    cs_em->line_height = step;
                    cs_em->text_decoration = 0u;
                    cs_em->decorations_in_effect = 0u;
                    cs_em->text_shadow_count = 0u;
                    lp_measurer_measure(p->ctx->measurer, em_mark, cs_em, INFINITY, 0, &em_m);
                }
            }
            const char *cp = txt;
            while (*cp) {
                if (*cp == '\r') { cp++; continue; }
                if (*cp == '\n' && preserve_nl) {
                    cur_y = 0.0f;
                    col_idx++;
                    prev_space = !preserve_ws;
                    cp++;
                    continue;
                }
                bool is_ws = (*cp == ' ' || *cp == '\t' || *cp == '\n' || *cp == '\f');
                char gbuf[8];
                size_t glen = 0;
                uint32_t gcp = 0u;
                if (is_ws && !preserve_ws) {
                    if (prev_space) { cp++; continue; }
                    const char *q = cp + 1;
                    while (*q == ' ' || *q == '\t' || *q == '\n' || *q == '\r' || *q == '\f') q++;
                    if (!*q) break;
                    prev_space = true;
                    cp++;
                } else {
                    prev_space = false;
                    unsigned char uc = (unsigned char)*cp;
                    if (uc < 0x80u) { glen = 1u; gcp = uc; }
                    else if ((uc & 0xE0u) == 0xC0u && cp[1]) {
                        glen = 2u;
                        gcp = ((uint32_t)(uc & 0x1Fu) << 6) | (uint32_t)((unsigned char)cp[1] & 0x3Fu);
                    } else if ((uc & 0xF0u) == 0xE0u && cp[1] && cp[2]) {
                        glen = 3u;
                        gcp = ((uint32_t)(uc & 0x0Fu) << 12) | ((uint32_t)((unsigned char)cp[1] & 0x3Fu) << 6) |
                              (uint32_t)((unsigned char)cp[2] & 0x3Fu);
                    } else if ((uc & 0xF8u) == 0xF0u && cp[1] && cp[2] && cp[3]) {
                        glen = 4u;
                        gcp = ((uint32_t)(uc & 0x07u) << 18) | ((uint32_t)((unsigned char)cp[1] & 0x3Fu) << 12) |
                              ((uint32_t)((unsigned char)cp[2] & 0x3Fu) << 6) | (uint32_t)((unsigned char)cp[3] & 0x3Fu);
                    } else { glen = 1u; gcp = uc; }
                    if (!is_ws) {
                        memcpy(gbuf, cp, glen);
                        gbuf[glen] = '\0';
                    }
                    cp += glen;
                }
                if (wraps && avail_h > 0.5f && cur_y > 0.0f && cur_y + step > avail_h + 0.01f) {
                    cur_y = 0.0f;
                    col_idx++;
                }
                if (clamp > 0 && col_idx >= clamp) break;
                if (glen > 0 && !is_ws) {
                    LpTextMetrics gm;
                    memset(&gm, 0, sizeof(gm));
                    lp_measurer_measure(p->ctx->measurer, gbuf, cs_h, INFINITY, 0, &gm);
                    float col_x = block_rl ? (x + avail_w - (float)(col_idx + 1) * col_w)
                                           : (x + (float)col_idx * col_w);
                    float gx = col_x + (col_w - gm.width) * 0.5f;
                    paint_text_sel_impl(p, gbuf, cs_h, color, gx, y + cur_y,
                                        fmaxf(col_w, gm.width + 4.0f), step, 0.0f, 0, false, NULL, false);
                    if (cs_em && lp_text_emphasis_should_mark_cp(gcp)) {
                        float em_w = fmaxf_(em_m.width, cs_em->font_size);
                        float em_x = em_left ? (col_x - em_w) : (col_x + col_w);
                        paint_text_sel_impl(p, em_mark, cs_em, em_col, em_x, y + cur_y,
                                            em_w + 4.0f, step, 0.0f, 0, true, NULL, false);
                    }
                }
                cur_y += step;
            }
            free(cs_em);
            free(cs_h);
            return;
        }
        if (avail_h <= 0.5f) {
            free(cs_h);
            return;
        }
        if (cs_h->text_emphasis_shape == LP_TE_SHAPE_AUTO) {
            cs_h->text_emphasis_shape = LP_TE_SHAPE_SESAME;
        }
        D2D1_MATRIX_3X2_F prev_xf;
        p->ctx->rt->GetTransform(&prev_xf);
        if (cs->writing_mode == LP_WM_VERTICAL_RL || cs->writing_mode == LP_WM_SIDEWAYS_RL) {
            cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_UNDER : LP_TE_POS_OVER;
            bool v_ul_over = (cs->text_underline_position & LP_TUP_RIGHT) != 0u &&
                             (cs->text_underline_position & LP_TUP_LEFT) == 0u;
            D2D1_MATRIX_3X2_F m = D2D1::Matrix3x2F::Rotation(90.0f) *
                                  D2D1::Matrix3x2F::Translation(x + avail_w, y) * prev_xf;
            p->ctx->rt->SetTransform(m);
            paint_text_sel_impl(p, txt, cs_h, color, 0.0f, 0.0f, avail_h, avail_w, 0.0f, max_lines_override, false, sel_node, v_ul_over);
            p->ctx->rt->SetTransform(prev_xf);
            free(cs_h);
            return;
        }
        if (cs->writing_mode == LP_WM_SIDEWAYS_LR) {
            cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_OVER : LP_TE_POS_UNDER;
            bool v_ul_over = (cs->text_underline_position & LP_TUP_LEFT) != 0u &&
                             (cs->text_underline_position & LP_TUP_RIGHT) == 0u;
            D2D1_MATRIX_3X2_F m = D2D1::Matrix3x2F::Rotation(-90.0f) *
                                  D2D1::Matrix3x2F::Translation(x, y + avail_h) * prev_xf;
            p->ctx->rt->SetTransform(m);
            paint_text_sel_impl(p, txt, cs_h, color, 0.0f, 0.0f, avail_h, avail_w, 0.0f, max_lines_override, false, sel_node, v_ul_over);
            p->ctx->rt->SetTransform(prev_xf);
            free(cs_h);
            return;
        }
        /* vertical-lr (mixed/sideways): each line rotated +90 deg CW, lines progress left-to-right. */
        cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_UNDER : LP_TE_POS_OVER;
        bool v_ul_over = (cs->text_underline_position & LP_TUP_RIGHT) != 0u &&
                         (cs->text_underline_position & LP_TUP_LEFT) == 0u;
        float line_h = lp_measurer_line_height(p->ctx->measurer, cs);
        if (!isfinite(line_h) || line_h < 1.0f) line_h = cs->font_size;
        LpTextMetrics hm;
        memset(&hm, 0, sizeof(hm));
        bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
        int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
        lp_measurer_measure(p->ctx->measurer, txt, cs_h, wraps ? avail_h : INFINITY, clamp, &hm);
        int32_t nlines = hm.lines > 1 ? hm.lines : 1;
        if (nlines == 1) {
            D2D1_MATRIX_3X2_F m = D2D1::Matrix3x2F::Rotation(90.0f) *
                                  D2D1::Matrix3x2F::Translation(x + line_h, y) * prev_xf;
            p->ctx->rt->SetTransform(m);
            paint_text_sel_impl(p, txt, cs_h, color, 0.0f, 0.0f, avail_h, line_h, 0.0f, max_lines_override, false, sel_node, v_ul_over);
            p->ctx->rt->SetTransform(prev_xf);
        } else {
            for (int32_t li = 0; li < nlines; li++) {
                float y0 = (float)li * line_h;
                float y1 = y0 + line_h;
                D2D1_MATRIX_3X2_F m = D2D1::Matrix3x2F::Rotation(90.0f) *
                                      D2D1::Matrix3x2F::Translation(x + y0 + y1, y) * prev_xf;
                p->ctx->rt->SetTransform(m);
                p->ctx->rt->PushAxisAlignedClip(
                    D2D1::RectF(-64.0f, y0, avail_h + 128.0f, y1),
                    D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
                paint_text_sel_impl(p, txt, cs_h, color, 0.0f, 0.0f, avail_h, avail_w, 0.0f, max_lines_override, false, sel_node, v_ul_over);
                p->ctx->rt->PopAxisAlignedClip();
                p->ctx->rt->SetTransform(prev_xf);
            }
        }
        free(cs_h);
        return;
    }
    size_t txt_len = strlen(txt);
    LpDwTextInfo info;
    memset(&info, 0, sizeof(info));
    bool narrowed = isfinite(wrap_w_override) && wrap_w_override > 0.5f && wrap_w_override < avail_w - 0.125f;
    float layout_w = narrowed ? wrap_w_override : avail_w;
    int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
    IDWriteTextLayout *tl_tail = NULL;
    IDWriteTextLayout *tl = lp_dwrite_create_text_layout_split(
        p->ctx->measurer, txt, cs, layout_w, clamp, &info, &tl_tail);
    if (!tl) return;
    char *prep_utf8 = NULL;
    if (lp_text_emphasis_active(cs) || cs->text_align_last != LP_TAL_AUTO) {
        prep_utf8 = lp_dwrite_prepare_text(txt, cs->white_space);
    }
    float align_dx = 0.0f;
    if (narrowed) {
        if (cs->text_align == LP_TA_CENTER) align_dx = (avail_w - layout_w) * 0.5f;
        else if (cs->text_align == LP_TA_RIGHT || cs->text_align == LP_TA_END) align_dx = avail_w - layout_w;
    }
    float draw_y = y;
    if (vertical_center && avail_h > info.height) draw_y = y + (avail_h - info.height) * 0.5f;
    float base_x = x + align_dx;
    float line0_dx = (info.indent_px < -1e-4f) ? info.indent_px : 0.0f;
    float line0_x = base_x + line0_dx;
    LpColor td_col = cs->decorations_in_effect ? cs->decorations_color_in_effect : cs->text_decoration_color;

    /* Active ::selection range (CSS Pseudo-Elements 4 §3.2) */
    bool has_sel = false;
    UINT32 u16_start = 0, u16_len = 0, u16_total = 0;
    LpColor sel_bg = 0, sel_fg = color;
    const LpComputedStyle *sel_style = NULL;
    if (sel_node && sel_node->selection_end > sel_node->selection_start) {
        int ilen = (txt_len > (size_t)INT_MAX) ? INT_MAX : (int)txt_len;
        int s0 = sel_node->selection_start < 0 ? 0 : sel_node->selection_start;
        int s1 = sel_node->selection_end > ilen ? ilen : sel_node->selection_end;
        if (s1 > s0 && lp_layout_selection_colors(sel_node, &sel_bg, &sel_fg)) {
            UINT32 p0 = info.indent_prefix + utf8_byte_to_utf16_offset(txt, s0);
            UINT32 p1 = info.indent_prefix + utf8_byte_to_utf16_offset(txt, s1);
            u16_total = info.indent_prefix + utf8_byte_to_utf16_offset(txt, ilen);
            if (p1 > p0) {
                has_sel = true;
                u16_start = p0;
                u16_len = p1 - p0;
                sel_style = lp_layout_selection_style(sel_node);
            }
        }
    }

    /* 0. Paint ::selection highlight background behind shadows & glyphs */
    if (has_sel) {
        paint_d2d_selection_rects(p, tl, u16_start, u16_len, line0_x, draw_y, sel_bg);
    }

    /* 1. Paint CSS text-shadow layers in reverse order (last on bottom, first on top) */
    if (cs->text_shadow_count > 0) {
        paint_d2d_text_shadows(p, tl, tl_tail, prep_utf8, cs, &info, cs->text_shadows, cs->text_shadow_count,
                               layout_w, ul_local_over, line0_dx, line0_x, base_x, draw_y);
    }
    if (has_sel && sel_style && sel_style->text_shadow_count > 0) {
        ID2D1SolidColorBrush *trans_br = NULL;
        if (SUCCEEDED(p->ctx->rt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 0), &trans_br)) && trans_br) {
            if (u16_start > 0) {
                DWRITE_TEXT_RANGE r0 = { 0, u16_start };
                tl->SetDrawingEffect(trans_br, r0);
            }
            if (u16_start + u16_len < u16_total) {
                DWRITE_TEXT_RANGE r1 = { u16_start + u16_len, u16_total - (u16_start + u16_len) };
                tl->SetDrawingEffect(trans_br, r1);
            }
            LpComputedStyle no_dec_cs = *cs;
            no_dec_cs.text_decoration = 0;
            no_dec_cs.decorations_in_effect = 0;
            paint_d2d_text_shadows(p, tl, NULL, prep_utf8, &no_dec_cs, &info,
                                   sel_style->text_shadows, sel_style->text_shadow_count,
                                   layout_w, ul_local_over, line0_dx, line0_x, base_x, draw_y);
            DWRITE_TEXT_RANGE full_r = { 0, u16_total };
            tl->SetDrawingEffect(NULL, full_r);
            trans_br->Release();
        }
    }

    /* 2-5. Paint underline/overline, foreground glyphs (with ::selection fg on range), line-through, and text-emphasis */
    ID2D1SolidColorBrush *sel_fg_br = NULL;
    if (has_sel && sel_fg != color) {
        if (SUCCEEDED(p->ctx->rt->CreateSolidColorBrush(to_color(sel_fg, 1.0f), &sel_fg_br)) && sel_fg_br) {
            DWRITE_TEXT_RANGE sr = { u16_start, u16_len };
            tl->SetDrawingEffect(sel_fg_br, sr);
        }
    }
    paint_d2d_text_pass(p->ctx->measurer, p->ctx->factory, p->ctx->rt, p->solid, tl, tl_tail, prep_utf8, cs, &info,
                        line0_x, base_x, draw_y, layout_w, ul_local_over, color, td_col, true);
    if (sel_fg_br) {
        DWRITE_TEXT_RANGE full_r = { 0, u16_total };
        tl->SetDrawingEffect(NULL, full_r);
        sel_fg_br->Release();
    }

    free(prep_utf8);
    if (tl_tail) lp_dwrite_release(tl_tail);
    lp_dwrite_release(tl);
}

static void paint_text_sel(Painter *p, const char *txt, const LpComputedStyle *cs, LpColor color, float x, float y,
                           float avail_w, float avail_h, float wrap_w_override, int32_t max_lines_override,
                           bool vertical_center, const LpLayoutNode *sel_node) {
    paint_text_sel_impl(p, txt, cs, color, x, y, avail_w, avail_h, wrap_w_override, max_lines_override,
                        vertical_center, sel_node, false);
}

static void paint_text_ex(Painter *p, const char *txt, const LpComputedStyle *cs, LpColor color, float x, float y,
                          float avail_w, float avail_h, float wrap_w_override, int32_t max_lines_override,
                          bool vertical_center) {
    paint_text_sel(p, txt, cs, color, x, y, avail_w, avail_h, wrap_w_override, max_lines_override, vertical_center, NULL);
}

static void paint_text(Painter *p, const char *txt, const LpComputedStyle *cs, LpColor color, float x, float y,
                       float avail_w, float avail_h, bool vertical_center) {
    paint_text_ex(p, txt, cs, color, x, y, avail_w, avail_h, 0.0f, 0, vertical_center);
}

static void paint_input_placeholder(Painter *p,const LpLayoutNode *node,float width,float height) {
    const char *text=lp_layout_placeholder_text(node);
    if(!text)return;
    const LpComputedStyle *ps=lp_layout_placeholder_style(node);
    LpColor bg=lp_layout_placeholder_bg_color(node);
    if(((bg>>24)&255u)>0u&&p&&p->ctx&&p->ctx->rt){
        float lh=p->ctx->measurer?lp_measurer_line_height(p->ctx->measurer,ps):ps->font_size*1.2f;
        float py=node->multiline?node->pad_top:(node->pad_top+fmaxf_(0.0f,(height-lh)*0.5f));
        float ph=node->multiline?height:fminf_(height,lh);
        set_solid(p,bg,1.0f);
        p->ctx->rt->FillRectangle(D2D1::RectF(node->pad_left,py,node->pad_left+width,py+ph),p->solid);
    }
    paint_text(p,text,ps,lp_layout_placeholder_color(node),
               node->pad_left,node->pad_top,width,height,!node->multiline);
}

/* ==============================================================================================
 * 5. Complete Inline <svg> Direct2D Vector Renderer
 * ============================================================================================== */

typedef struct {
    char                id[128];
    const LpLayoutNode *node;
} LpwSvgDefEntry;

typedef struct {
    LpwSvgDefEntry *defs;
    size_t          def_count;
    size_t          def_cap;
    float           vb[4];
} LpwSvgDocCtx;

static float svg_num_attr(const LpElementValue *rec, const char *k, float def) {
    const char *v = rec ? lp_element_attr(rec, k) : NULL;
    float f = def;
    if (v && lp_svg_parse_number(v, &f)) return f;
    return def;
}

static bool svg_coord_or_pct_attr(const LpElementValue *rec, const char *name, float *out_val, bool *out_is_pct) {
    const char *v = rec ? lp_element_attr(rec, name) : NULL;
    if (!v) return false;
    while (*v == ' ' || *v == '\t') v++;
    char *end = NULL;
    float f = strtof(v, &end);
    if (end == v || !isfinite(f)) return false;
    while (*end == ' ' || *end == '\t') end++;
    if (*end == '%') {
        *out_val = f * 0.01f;
        *out_is_pct = true;
        return true;
    }
    *out_val = f;
    *out_is_pct = false;
    return true;
}

static float svg_resolve_grad_coord(const LpElementValue *rec, const char *name, float def_val,
                                    bool user_space, float vb_origin, float vb_span) {
    float v = 0.0f;
    bool is_pct = false;
    if (!svg_coord_or_pct_attr(rec, name, &v, &is_pct)) return def_val;
    if (is_pct && user_space) return vb_origin + v * vb_span;
    return v;
}

static D2D1_FILL_MODE svg_parse_fillrule(const char *v, D2D1_FILL_MODE def_rule) {
    if (!v) return def_rule;
    while (*v == ' ' || *v == '\t') v++;
    if (_strnicmp(v, "evenodd", 7) == 0) return D2D1_FILL_MODE_ALTERNATE;
    if (_strnicmp(v, "nonzero", 7) == 0) return D2D1_FILL_MODE_WINDING;
    return def_rule;
}

static void svg_collect_defs_rec(LpwSvgDocCtx *ctx, const LpLayoutNode *n) {
    if (!n) return;
    if (paint_element(n)) {
        const char *id = lp_element_attr(paint_element(n), "id");
        if (id && *id) {
            if (ctx->def_count == ctx->def_cap) {
                size_t nc = ctx->def_cap ? ctx->def_cap * 2 : 16;
                LpwSvgDefEntry *arr = (LpwSvgDefEntry *)realloc(ctx->defs, nc * sizeof(LpwSvgDefEntry));
                if (arr) {
                    ctx->defs = arr;
                    ctx->def_cap = nc;
                }
            }
            if (ctx->def_count < ctx->def_cap) {
                snprintf(ctx->defs[ctx->def_count].id, sizeof(ctx->defs[ctx->def_count].id), "%s", id);
                ctx->defs[ctx->def_count].node = n;
                ctx->def_count++;
            }
        }
    }
    for (size_t i = 0; i < n->child_count; i++) {
        svg_collect_defs_rec(ctx, n->children[i]);
    }
}

static const LpLayoutNode *svg_find_def(const LpwSvgDocCtx *ctx, const char *id) {
    if (!ctx || !id || !*id) return NULL;
    for (size_t i = 0; i < ctx->def_count; i++) {
        if (strcmp(ctx->defs[i].id, id) == 0) return ctx->defs[i].node;
    }
    return NULL;
}

static D2D1_MATRIX_3X2_F svg_attr_matrix(const LpElementValue *rec) {
    const char *tf = rec ? lp_element_attr(rec, "transform") : NULL;
    float m[6];
    if (tf && *tf && lp_svg_parse_transform(tf, m)) {
        return D2D1::Matrix3x2F(m[0], m[1], m[2], m[3], m[4], m[5]);
    }
    return D2D1::IdentityMatrix();
}

static ID2D1Geometry *svg_build_leaf_geo(ID2D1Factory *factory, const char *shape, const LpElementValue *rec,
                                         D2D1_FILL_MODE fill_mode, bool filled, bool *out_can_fill) {
    *out_can_fill = true;
    if (strcmp(shape, "path") == 0) {
        return lpw_svg_build_path_ex(factory, lp_element_attr(rec, "d"), filled, fill_mode);
    }
    if (strcmp(shape, "circle") == 0) {
        float r = svg_num_attr(rec, "r", 0.0f);
        if (r <= 0.0f) return NULL;
        ID2D1EllipseGeometry *eg = NULL;
        factory->CreateEllipseGeometry(
            D2D1::Ellipse(D2D1::Point2F(svg_num_attr(rec, "cx", 0.0f), svg_num_attr(rec, "cy", 0.0f)), r, r),
            &eg);
        return eg;
    }
    if (strcmp(shape, "ellipse") == 0) {
        float rx = svg_num_attr(rec, "rx", 0.0f);
        float ry = svg_num_attr(rec, "ry", 0.0f);
        if (rx <= 0.0f || ry <= 0.0f) return NULL;
        ID2D1EllipseGeometry *eg = NULL;
        factory->CreateEllipseGeometry(
            D2D1::Ellipse(D2D1::Point2F(svg_num_attr(rec, "cx", 0.0f), svg_num_attr(rec, "cy", 0.0f)), rx, ry),
            &eg);
        return eg;
    }
    if (strcmp(shape, "rect") == 0) {
        float x = svg_num_attr(rec, "x", 0.0f), y = svg_num_attr(rec, "y", 0.0f);
        float w = svg_num_attr(rec, "width", 0.0f), h = svg_num_attr(rec, "height", 0.0f);
        if (w <= 0.0f || h <= 0.0f) return NULL;
        const char *rx_s = lp_element_attr(rec, "rx");
        const char *ry_s = lp_element_attr(rec, "ry");
        float rx = 0.0f, ry = 0.0f;
        bool has_rx = rx_s && lp_svg_parse_number(rx_s, &rx) && rx > 0.0f;
        bool has_ry = ry_s && lp_element_attr(rec, "ry") && lp_svg_parse_number(ry_s, &ry) && ry > 0.0f;
        if (has_rx && !has_ry) ry = rx;
        else if (has_ry && !has_rx) rx = ry;
        if (rx > 0.0f && ry > 0.0f) {
            rx = fminf_(rx, w * 0.5f);
            ry = fminf_(ry, h * 0.5f);
            ID2D1RoundedRectangleGeometry *rg = NULL;
            factory->CreateRoundedRectangleGeometry(
                D2D1::RoundedRect(D2D1::RectF(x, y, x + w, y + h), rx, ry), &rg);
            return rg;
        }
        ID2D1RectangleGeometry *rg = NULL;
        factory->CreateRectangleGeometry(D2D1::RectF(x, y, x + w, y + h), &rg);
        return rg;
    }
    if (strcmp(shape, "line") == 0) {
        *out_can_fill = false;
        return lpw_svg_build_line(factory,
                                  svg_num_attr(rec, "x1", 0.0f), svg_num_attr(rec, "y1", 0.0f),
                                  svg_num_attr(rec, "x2", 0.0f), svg_num_attr(rec, "y2", 0.0f));
    }
    if (strcmp(shape, "polyline") == 0) {
        return lpw_svg_build_poly(factory, lp_element_attr(rec, "points"), false, filled, fill_mode);
    }
    if (strcmp(shape, "polygon") == 0) {
        return lpw_svg_build_poly(factory, lp_element_attr(rec, "points"), true, filled, fill_mode);
    }
    return NULL;
}

static void svg_collect_clip_geos_rec(ID2D1Factory *factory, const LpLayoutNode *node,
                                      const D2D1_MATRIX_3X2_F &acc_tf, D2D1_FILL_MODE *io_rule,
                                      ID2D1Geometry ***io_list, size_t *io_count, size_t *io_cap) {
    for (size_t i = 0; i < node->child_count; i++) {
        const LpLayoutNode *c = node->children[i];
        if (!c || !paint_element(c) || c->style.display == LP_DISP_NONE || !c->style.visible) continue;
        const char *shape = lp_element_attr(paint_element(c), "svgKind");
        if (!shape) continue;
        const char *cr_attr = lp_element_attr(paint_element(c), "clipRule");
        if (!cr_attr) cr_attr = lp_element_attr(paint_element(c), "fillRule");
        if (cr_attr) *io_rule = svg_parse_fillrule(cr_attr, *io_rule);

        D2D1_MATRIX_3X2_F tf = mat_mul(svg_attr_matrix(paint_element(c)), acc_tf);
        if (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0) {
            svg_collect_clip_geos_rec(factory, c, tf, io_rule, io_list, *&io_count, *&io_cap);
        } else {
            bool can_fill = true;
            ID2D1Geometry *leaf = svg_build_leaf_geo(factory, shape, paint_element(c), *io_rule, true, &can_fill);
            if (leaf) {
                ID2D1Geometry *use_g = leaf;
                if (!D2D1::Matrix3x2F::ReinterpretBaseType(&tf)->IsIdentity()) {
                    ID2D1TransformedGeometry *tg = NULL;
                    if (SUCCEEDED(factory->CreateTransformedGeometry(leaf, &tf, &tg)) && tg) {
                        leaf->Release();
                        use_g = tg;
                    }
                }
                if (*io_count == *io_cap) {
                    size_t nc = *io_cap ? (*io_cap * 2) : 8;
                    ID2D1Geometry **arr = (ID2D1Geometry **)realloc(*io_list, nc * sizeof(ID2D1Geometry *));
                    if (arr) {
                        *io_list = arr;
                        *io_cap = nc;
                    }
                }
                if (*io_count < *io_cap) {
                    (*io_list)[(*io_count)++] = use_g;
                } else {
                    use_g->Release();
                }
            }
        }
    }
}

static ID2D1Geometry *svg_build_clip_url_geo(ID2D1Factory *factory, const LpwSvgDocCtx *ctx,
                                             const char *clip_attr,
                                             float bx, float by, float bw, float bh) {
    if (!clip_attr || !*clip_attr) return NULL;
    char id[128];
    if (!lp_svg_parse_url_id(clip_attr, id, sizeof(id))) return NULL;
    const LpLayoutNode *cp = svg_find_def(ctx, id);
    if (!cp || !paint_element(cp)) return NULL;
    const char *cp_shape = lp_element_attr(paint_element(cp), "svgKind");
    if (!cp_shape || strcmp(cp_shape, "clipPath") != 0) return NULL;

    const char *units = lp_element_attr(paint_element(cp), "clipPathUnits");
    bool obj_bbox = units && strcmp(units, "objectBoundingBox") == 0;

    D2D1_MATRIX_3X2_F root_tf = svg_attr_matrix(paint_element(cp));
    if (obj_bbox) {
        D2D1_MATRIX_3X2_F bbox_tf = mat_mul(D2D1::Matrix3x2F::Scale(fmaxf_(1e-4f, bw), fmaxf_(1e-4f, bh)),
                                            mat_translate(bx, by));
        root_tf = mat_mul(root_tf, bbox_tf);
    }

    D2D1_FILL_MODE rule = svg_parse_fillrule(lp_element_attr(paint_element(cp), "clipRule"), D2D1_FILL_MODE_WINDING);
    ID2D1Geometry **list = NULL;
    size_t count = 0, cap = 0;
    svg_collect_clip_geos_rec(factory, cp, root_tf, &rule, &list, &count, &cap);
    if (count == 0) {
        free(list);
        return NULL;
    }
    ID2D1GeometryGroup *grp = NULL;
    factory->CreateGeometryGroup(rule, list, (UINT32)count, &grp);
    for (size_t i = 0; i < count; i++) list[i]->Release();
    free(list);
    return grp;
}

static void svg_compute_subtree_bbox(ID2D1Factory *factory, const LpLayoutNode *n,
                                     float *bx, float *by, float *bw, float *bh) {
    *bx = 0.0f; *by = 0.0f; *bw = 1.0f; *bh = 1.0f;
    if (!n || !paint_element(n)) return;
    const char *shape = lp_element_attr(paint_element(n), "svgKind");
    if (!shape) return;
    ID2D1Geometry *g = NULL;
    if (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0) {
        D2D1_FILL_MODE rule = D2D1_FILL_MODE_WINDING;
        ID2D1Geometry **list = NULL;
        size_t count = 0, cap = 0;
        svg_collect_clip_geos_rec(factory, n, D2D1::IdentityMatrix(), &rule, &list, &count, &cap);
        if (count > 0) {
            ID2D1GeometryGroup *grp = NULL;
            factory->CreateGeometryGroup(rule, list, (UINT32)count, &grp);
            g = grp;
        }
        for (size_t i = 0; i < count; i++) list[i]->Release();
        free(list);
    } else {
        bool dummy_fill = true;
        g = svg_build_leaf_geo(factory, shape, paint_element(n), D2D1_FILL_MODE_WINDING, true, &dummy_fill);
    }
    if (g) {
        D2D1_RECT_F b = D2D1::RectF(0, 0, 0, 0);
        if (SUCCEEDED(g->GetBounds(NULL, &b)) && (b.right > b.left || b.bottom > b.top)) {
            *bx = b.left;
            *by = b.top;
            *bw = fmaxf_(1e-4f, b.right - b.left);
            *bh = fmaxf_(1e-4f, b.bottom - b.top);
        }
        g->Release();
    }
}

static ID2D1Brush *svg_create_gradient_brush(ID2D1RenderTarget *rt, const LpwSvgDocCtx *ctx,
                                             const char *id, float bx, float by, float bw, float bh,
                                             float alpha_mul) {
    const LpLayoutNode *gn = svg_find_def(ctx, id);
    if (!gn || !paint_element(gn)) return NULL;
    const char *gkind = lp_element_attr(paint_element(gn), "svgKind");
    if (!gkind) return NULL;
    bool is_linear = strcmp(gkind, "linearGradient") == 0;
    bool is_radial = strcmp(gkind, "radialGradient") == 0;
    if (!is_linear && !is_radial) return NULL;

    D2D1_GRADIENT_STOP *stops = (D2D1_GRADIENT_STOP *)calloc(gn->child_count + 1, sizeof(D2D1_GRADIENT_STOP));
    if (!stops) return NULL;
    float prev_off = 0.0f;
    UINT32 stop_count = 0;
    for (size_t i = 0; i < gn->child_count; i++) {
        const LpLayoutNode *sn = gn->children[i];
        if (!sn || !paint_element(sn)) continue;
        const char *sshape = lp_element_attr(paint_element(sn), "svgKind");
        if (!sshape || strcmp(sshape, "stop") != 0) continue;
        float off = 0.0f;
        bool dummy_pct = false;
        if (svg_coord_or_pct_attr(paint_element(sn), "offset", &off, &dummy_pct)) {
            if (off < 0.0f) off = 0.0f;
            if (off > 1.0f) off = 1.0f;
        }
        if (off < prev_off) off = prev_off;
        prev_off = off;

        LpColor scol = 0xFF000000u;
        const char *sc_str = lp_element_attr(paint_element(sn), "stopColor");
        if (sc_str) (void)lpcss_parse_color(sc_str, sn->style.color, &scol);
        float sop = fminf_(1.0f, fmaxf_(0.0f, svg_num_attr(paint_element(sn), "stopOpacity", 1.0f)));
        stops[stop_count].position = off;
        stops[stop_count].color = to_color(scol, sop * alpha_mul);
        stop_count++;
    }
    if (stop_count == 0) {
        free(stops);
        return NULL;
    }

    ID2D1GradientStopCollection *gsc = NULL;
    HRESULT hr = rt->CreateGradientStopCollection(stops, stop_count, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &gsc);
    free(stops);
    if (FAILED(hr) || !gsc) return NULL;

    const char *units = lp_element_attr(paint_element(gn), "gradientUnits");
    bool user_space = units && strcmp(units, "userSpaceOnUse") == 0;

    float ba = user_space ? 1.0f : fmaxf_(1e-4f, bw);
    float bd = user_space ? 1.0f : fmaxf_(1e-4f, bh);
    float be = user_space ? 0.0f : bx;
    float bf = user_space ? 0.0f : by;
    D2D1_MATRIX_3X2_F gt_mat = D2D1::IdentityMatrix();
    const char *gt_str = lp_element_attr(paint_element(gn), "gradientTransform");
    if (!gt_str || !*gt_str) gt_str = lp_element_attr(paint_element(gn), "transform");
    float gtm[6];
    if (gt_str && *gt_str && lp_svg_parse_transform(gt_str, gtm)) {
        gt_mat = D2D1::Matrix3x2F(gtm[0], gtm[1], gtm[2], gtm[3], gtm[4], gtm[5]);
    }
    D2D1_MATRIX_3X2_F bbox_mat = D2D1::Matrix3x2F(ba, 0.0f, 0.0f, bd, be, bf);
    D2D1_BRUSH_PROPERTIES bp = D2D1::BrushProperties(1.0f, mat_mul(gt_mat, bbox_mat));

    ID2D1Brush *brush = NULL;
    if (is_linear) {
        float x1 = svg_resolve_grad_coord(paint_element(gn), "x1", user_space ? ctx->vb[0] : 0.0f, user_space, ctx->vb[0], ctx->vb[2]);
        float y1 = svg_resolve_grad_coord(paint_element(gn), "y1", user_space ? ctx->vb[1] : 0.0f, user_space, ctx->vb[1], ctx->vb[3]);
        float x2 = svg_resolve_grad_coord(paint_element(gn), "x2", user_space ? (ctx->vb[0] + ctx->vb[2]) : 1.0f, user_space, ctx->vb[0], ctx->vb[2]);
        float y2 = svg_resolve_grad_coord(paint_element(gn), "y2", user_space ? ctx->vb[1] : 0.0f, user_space, ctx->vb[1], ctx->vb[3]);
        ID2D1LinearGradientBrush *lgb = NULL;
        if (SUCCEEDED(rt->CreateLinearGradientBrush(
                D2D1::LinearGradientBrushProperties(D2D1::Point2F(x1, y1), D2D1::Point2F(x2, y2)),
                bp, gsc, &lgb))) {
            brush = lgb;
        }
    } else {
        float cx = svg_resolve_grad_coord(paint_element(gn), "cx", user_space ? (ctx->vb[0] + ctx->vb[2] * 0.5f) : 0.5f, user_space, ctx->vb[0], ctx->vb[2]);
        float cy = svg_resolve_grad_coord(paint_element(gn), "cy", user_space ? (ctx->vb[1] + ctx->vb[3] * 0.5f) : 0.5f, user_space, ctx->vb[1], ctx->vb[3]);
        float diag = hypotf(ctx->vb[2], ctx->vb[3]) / 1.41421356f;
        float r  = fmaxf_(1e-5f, svg_resolve_grad_coord(paint_element(gn), "r", user_space ? (diag * 0.5f) : 0.5f, user_space, 0.0f, diag));
        float fx = svg_resolve_grad_coord(paint_element(gn), "fx", cx, user_space, ctx->vb[0], ctx->vb[2]);
        float fy = svg_resolve_grad_coord(paint_element(gn), "fy", cy, user_space, ctx->vb[1], ctx->vb[3]);
        ID2D1RadialGradientBrush *rgb = NULL;
        if (SUCCEEDED(rt->CreateRadialGradientBrush(
                D2D1::RadialGradientBrushProperties(D2D1::Point2F(cx, cy), D2D1::Point2F(fx - cx, fy - cy), r, r),
                bp, gsc, &rgb))) {
            brush = rgb;
        }
    }
    gsc->Release();
    return brush;
}

static void svg_paint_node_rec(Painter *p, const LpwSvgDocCtx *doc_ctx, const LpLayoutNode *c,
                               const D2D1_MATRIX_3X2_F &parent_m, int depth) {
    if (!c || !paint_element(c) || c->style.display == LP_DISP_NONE || depth > 32) return;
    const LpElementValue *rec = paint_element(c);
    const char *shape = lp_element_attr(rec, "svgKind");
    if (!shape) return;

    if (strcmp(shape, "defs") == 0 || strcmp(shape, "linearGradient") == 0 ||
        strcmp(shape, "radialGradient") == 0 || strcmp(shape, "clipPath") == 0 ||
        strcmp(shape, "stop") == 0 || strcmp(shape, "mask") == 0 ||
        strcmp(shape, "filter") == 0 || strncmp(shape, "fe", 2) == 0) {
        return;
    }

    float attr_op = fminf_(1.0f, fmaxf_(0.0f, svg_num_attr(rec, "opacity", 1.0f)));
    float elem_op = c->style.opacity * attr_op;
    if (elem_op <= 0.002f) return;

    D2D1_MATRIX_3X2_F cur_m = mat_mul(svg_attr_matrix(rec), parent_m);
    ID2D1RenderTarget *rt = p->ctx->rt;
    rt->SetTransform(cur_m);

    ID2D1Geometry *clip_geo = NULL;
    const char *clip_attr = lp_element_attr(rec, "clipPath");
    if (clip_attr && *clip_attr) {
        float cbx = 0, cby = 0, cbw = 1, cbh = 1;
        svg_compute_subtree_bbox(p->ctx->factory, c, &cbx, &cby, &cbw, &cbh);
        clip_geo = svg_build_clip_url_geo(p->ctx->factory, doc_ctx, clip_attr, cbx, cby, cbw, cbh);
    }

    ID2D1Layer *elem_layer = NULL;
    if (clip_geo || elem_op < 0.999f) {
        rt->CreateLayer(NULL, &elem_layer);
        if (elem_layer) {
            rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), clip_geo,
                                                D2D1_ANTIALIAS_MODE_PER_PRIMITIVE,
                                                D2D1::IdentityMatrix(), elem_op),
                          elem_layer);
        }
    }

    if (strcmp(shape, "group") == 0 || strcmp(shape, "g") == 0) {
        for (size_t i = 0; i < c->child_count; i++) {
            svg_paint_node_rec(p, doc_ctx, c->children[i], cur_m, depth + 1);
        }
    } else if (c->style.visible) {
        const LpSvgPaint *fill = &c->style.svg_fill;
        const LpSvgPaint *stroke = &c->style.svg_stroke;
        float fill_opacity = c->style.svg_fill_opacity;
        float stroke_opacity = c->style.svg_stroke_opacity;
        float stroke_width = lpcss_resolve_svg_stroke_width(c->style.svg_stroke_width, doc_ctx->vb);
        D2D1_FILL_MODE fill_rule = (c->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD)
            ? D2D1_FILL_MODE_ALTERNATE : D2D1_FILL_MODE_WINDING;
        D2D1_CAP_STYLE line_cap = (c->style.svg_stroke_linecap == LP_SVG_LINECAP_ROUND)
            ? D2D1_CAP_STYLE_ROUND
            : (c->style.svg_stroke_linecap == LP_SVG_LINECAP_SQUARE) ? D2D1_CAP_STYLE_SQUARE : D2D1_CAP_STYLE_FLAT;
        D2D1_LINE_JOIN line_join = (c->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_ROUND)
            ? D2D1_LINE_JOIN_ROUND
            : (c->style.svg_stroke_linejoin == LP_SVG_LINEJOIN_BEVEL) ? D2D1_LINE_JOIN_BEVEL : D2D1_LINE_JOIN_MITER_OR_BEVEL;
        float miter_limit = (c->style.svg_stroke_miterlimit >= 1.0f && isfinite(c->style.svg_stroke_miterlimit))
            ? c->style.svg_stroke_miterlimit : 4.0f;

        bool can_fill = true;
        bool want_fill = fill->kind != LP_SVG_PAINT_NONE && fill_opacity > 0.0f;
        ID2D1Geometry *g = svg_build_leaf_geo(p->ctx->factory, shape, rec, fill_rule, want_fill, &can_fill);
        if (g) {
            rt->SetTransform(cur_m);
            D2D1_RECT_F gb = D2D1::RectF(0, 0, 1, 1);
            float bx = 0.0f, by = 0.0f, bw = 1.0f, bh = 1.0f;
            if (SUCCEEDED(g->GetBounds(NULL, &gb)) && (gb.right > gb.left || gb.bottom > gb.top)) {
                bx = gb.left;
                by = gb.top;
                bw = fmaxf_(1e-4f, gb.right - gb.left);
                bh = fmaxf_(1e-4f, gb.bottom - gb.top);
            }

            if (can_fill && want_fill) {
                if (fill->kind == LP_SVG_PAINT_COLOR || fill->kind == LP_SVG_PAINT_CURRENT_COLOR) {
                    LpColor col = (fill->kind == LP_SVG_PAINT_CURRENT_COLOR) ? c->style.color : fill->color;
                    if (((col >> 24) & 0xFFu) > 0) {
                        set_solid(p, col, fill_opacity);
                        rt->FillGeometry(g, p->solid);
                    }
                } else if (fill->kind == LP_SVG_PAINT_URL) {
                    ID2D1Brush *gb_brush = svg_create_gradient_brush(rt, doc_ctx, fill->url_id, bx, by, bw, bh, fill_opacity);
                    if (gb_brush) {
                        rt->FillGeometry(g, gb_brush);
                        gb_brush->Release();
                    } else if (fill->has_fallback) {
                        LpColor col = fill->fallback_current_color ? c->style.color : fill->color;
                        if (((col >> 24) & 0xFFu) > 0) {
                            set_solid(p, col, fill_opacity);
                            rt->FillGeometry(g, p->solid);
                        }
                    }
                }
            }

            if (stroke->kind != LP_SVG_PAINT_NONE && stroke_width > 0.0f && stroke_opacity > 0.0f) {
                ID2D1StrokeStyle *ss = NULL;
                p->ctx->factory->CreateStrokeStyle(
                    D2D1::StrokeStyleProperties(line_cap, line_cap, line_cap, line_join,
                                                miter_limit, D2D1_DASH_STYLE_SOLID, 0.0f),
                    NULL, 0, &ss);
                if (stroke->kind == LP_SVG_PAINT_COLOR || stroke->kind == LP_SVG_PAINT_CURRENT_COLOR) {
                    LpColor col = (stroke->kind == LP_SVG_PAINT_CURRENT_COLOR) ? c->style.color : stroke->color;
                    if (((col >> 24) & 0xFFu) > 0) {
                        set_solid(p, col, stroke_opacity);
                        rt->DrawGeometry(g, p->solid, stroke_width, ss);
                    }
                } else if (stroke->kind == LP_SVG_PAINT_URL) {
                    ID2D1Brush *gb_brush = svg_create_gradient_brush(rt, doc_ctx, stroke->url_id, bx, by, bw, bh, stroke_opacity);
                    if (gb_brush) {
                        rt->DrawGeometry(g, gb_brush, stroke_width, ss);
                        gb_brush->Release();
                    } else if (stroke->has_fallback) {
                        LpColor col = stroke->fallback_current_color ? c->style.color : stroke->color;
                        if (((col >> 24) & 0xFFu) > 0) {
                            set_solid(p, col, stroke_opacity);
                            rt->DrawGeometry(g, p->solid, stroke_width, ss);
                        }
                    }
                }
                safe_release(ss);
            }

            g->Release();
            p->ctx->svg_shapes++;
        }
    }

    if (elem_layer) {
        rt->SetTransform(cur_m);
        rt->PopLayer();
        elem_layer->Release();
    }
    safe_release(clip_geo);
}

static void paint_svg(Painter *p, const LpLayoutNode *n, const D2D1_MATRIX_3X2_F &m, float box_h) {
    float cw = fmaxf_(0.0f, n->width - n->pad_left - n->pad_right);
    float ch = fmaxf_(0.0f, box_h - n->pad_top - n->pad_bottom);
    if (cw <= 0.0f || ch <= 0.0f) return;

    float svg_op = fminf_(1.0f, fmaxf_(0.0f, svg_num_attr(paint_element(n), "opacity", 1.0f)));
    if (svg_op <= 0.002f) return;

    float vb[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    bool has_vb = false;
    if (n->svg_viewbox[2] > 0.0f && n->svg_viewbox[3] > 0.0f) {
        memcpy(vb, n->svg_viewbox, sizeof(vb));
        has_vb = true;
    } else {
        const char *vbs = paint_element(n) ? lp_element_attr(paint_element(n), "viewBox") : NULL;
        if (vbs && lpw_svg_parse_viewbox(vbs, vb)) has_vb = true;
    }

    float s = 1.0f, ox = n->pad_left, oy = n->pad_top;
    if (has_vb) {
        lp_svg_meet_transform(vb, n->pad_left, n->pad_top, cw, ch, &s, &ox, &oy);
    } else {
        float eff_zoom = (n->style.effective_zoom > 0.0f && isfinite(n->style.effective_zoom))
                       ? n->style.effective_zoom : 1.0f;
        s = eff_zoom;
        ox = n->pad_left;
        oy = n->pad_top;
        vb[0] = 0.0f;
        vb[1] = 0.0f;
        vb[2] = cw / eff_zoom;
        vb[3] = ch / eff_zoom;
    }
    ID2D1RenderTarget *rt = p->ctx->rt;

    LpwSvgDocCtx doc_ctx;
    memset(&doc_ctx, 0, sizeof(doc_ctx));
    memcpy(doc_ctx.vb, vb, sizeof(vb));
    svg_collect_defs_rec(&doc_ctx, n);

    rt->SetTransform(m);
    rt->PushAxisAlignedClip(D2D1::RectF(n->pad_left, n->pad_top, n->pad_left + cw, n->pad_top + ch),
                            D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    ID2D1Layer *root_layer = NULL;
    if (svg_op < 0.999f) {
        rt->CreateLayer(NULL, &root_layer);
        if (root_layer) {
            rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), NULL, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE,
                                                D2D1::IdentityMatrix(), svg_op),
                          root_layer);
        }
    }

    D2D1_MATRIX_3X2_F sm = mat_mul(mat_mul(D2D1::Matrix3x2F::Scale(s, s), mat_translate(ox, oy)), m);
    for (size_t i = 0; i < n->child_count; i++) {
        svg_paint_node_rec(p, &doc_ctx, n->children[i], sm, 0);
    }

    rt->SetTransform(m);
    if (root_layer) {
        rt->PopLayer();
        root_layer->Release();
    }
    rt->PopAxisAlignedClip();
    free(doc_ctx.defs);
}

/* ==============================================================================================
 * 6. Culling bounds
 * ============================================================================================== */

static bool node_clips(const LpLayoutNode *n) {
    return lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE || lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE;
}

static float shadow_extent(const LpComputedStyle *cs) {
    float e = 0.0f;
    for (uint8_t i = 0; i < cs->shadow_count; i++) {
        const LpCssShadow *sh = &cs->shadows[i];
        if (sh->inset) continue;
        float pad = sh->blur * 1.5f + fabsf(sh->spread) + fabsf(sh->offset_x) + fabsf(sh->offset_y) + 8.0f;
        if (pad > e) e = pad;
    }
    float oout = lp_outline_outset(cs);
    if (oout > e) e = oout;
    float tsout = lp_text_shadow_outset(cs);
    if (tsout > e) e = tsout;
    float biout = lp_border_image_outset(cs);
    if (biout > e) e = biout;
    return e;
}

static bool node_invisible(const LpLayoutNode *n) {
    return !n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || ((n->visual.mask & LP_CSS_TRANSITION_OPACITY) ? n->visual.opacity : n->style.opacity) <= 0.002f;
}

/* Painted bounds of n's subtree in n's border-box coordinates. Returns false if unbounded. */
static bool subtree_bounds(Painter *p, const LpLayoutNode *n, D2D1_RECT_F *out) {
    size_t idx = (size_t)(n->tree_order >= 0 ? n->tree_order : 0);
    if (p->bounds && idx < p->bounds_cap && p->bounds_state[idx]) {
        *out = p->bounds[idx];
        return p->bounds_state[idx] == 1;
    }
    bool finite = true;
    D2D1_RECT_F r = D2D1::RectF(0, 0, 0, 0);
    bool empty = true;
    if (!node_invisible(n)) {
        float e = shadow_extent(&n->style);
        r = D2D1::RectF(-e, -e, n->width + e, n->height + e);
        empty = false;
        if (n->kind == LP_LN_INPUT && n->error_height > 0.0f) r.bottom += 4.0f;
        bool nv_suppress_kids = n->native_mounted;
        D2D1_RECT_F kids = D2D1::RectF(FLT_MAX, FLT_MAX, -FLT_MAX, -FLT_MAX);
        bool any_kid = false;
        for (size_t i = 0; !nv_suppress_kids && i < n->host_child_count && finite; i++) {
            const LpLayoutNode *c = n->host_children[i];
            if (node_invisible(c)) continue;
            if (c->style.transform.count > 0 || c->style.has_perspective || c->style.preserve_3d ||
                (c->visual.mask & LP_CSS_TRANSITION_TRANSFORM)) { finite = false; break; }
            D2D1_RECT_F cb;
            if (!subtree_bounds(p, c, &cb)) { finite = false; break; }
            float sdx = 0.0f, sdy = 0.0f;
            lp_styled_doc_sticky_offset(c, &sdx, &sdy);
            float dx = c->x + sdx - n->scroll_offset_x, dy = c->y + sdy - n->scroll_offset_y;
            kids.left = fminf_(kids.left, cb.left + dx);
            kids.top = fminf_(kids.top, cb.top + dy);
            kids.right = fmaxf_(kids.right, cb.right + dx);
            kids.bottom = fmaxf_(kids.bottom, cb.bottom + dy);
            any_kid = true;
        }
        if (finite && any_kid) {
            if (node_clips(n)) {
                if (lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE) {
                    kids.left = fmaxf_(kids.left, 0.0f);
                    kids.right = fminf_(kids.right, n->width);
                }
                if (lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE) {
                    kids.top = fmaxf_(kids.top, 0.0f);
                    kids.bottom = fminf_(kids.bottom, n->height);
                }
            }
            if (kids.right > kids.left && kids.bottom > kids.top) {
                r.left = fminf_(r.left, kids.left);
                r.top = fminf_(r.top, kids.top);
                r.right = fmaxf_(r.right, kids.right);
                r.bottom = fmaxf_(r.bottom, kids.bottom);
            }
        }
    }
    if (empty) r = D2D1::RectF(0, 0, 0, 0);
    if (p->bounds && idx < p->bounds_cap) {
        p->bounds[idx] = r;
        p->bounds_state[idx] = finite ? 1 : 2;
    }
    *out = r;
    return finite;
}

static bool rect_disjoint(const D2D1_RECT_F &a, const D2D1_RECT_F &b) {
    return a.right <= b.left || a.left >= b.right || a.bottom <= b.top || a.top >= b.bottom;
}

/* ==============================================================================================
 * 7. Node painting
 * ============================================================================================== */

static IWICImagingFactory *d2d_ensure_wic(Painter *p) {
    if (!p->wic) {
        CoCreateInstance(CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&p->wic));
    }
    return p->wic;
}

static bool d2d_capture_backdrop_bytes(Painter *p, const LpFilterList *bf, const D2D1_MATRIX_3X2_F &m,
                                       float w, float h, uint8_t **out_bytes,
                                       uint32_t *out_pw, uint32_t *out_ph,
                                       int32_t *out_px0, int32_t *out_py0,
                                       float *out_dpi_x, float *out_dpi_y) {
    if (!p->ctx || !p->ctx->rt || !bf || bf->count == 0 || w <= 0.0f || h <= 0.0f) return false;
    ID2D1RenderTarget *rt = p->ctx->rt;
    ID2D1DeviceContext *dc = NULL;
    if (FAILED(rt->QueryInterface(IID_PPV_ARGS(&dc))) || !dc) return false;

    float dpi_x = 96.0f, dpi_y = 96.0f;
    rt->GetDpi(&dpi_x, &dpi_y);
    double sx = (double)dpi_x / 96.0, sy = (double)dpi_y / 96.0;
    double scale = fmax(hypot((double)m._11 * sx, (double)m._12 * sy),
                        hypot((double)m._21 * sx, (double)m._22 * sy));
    if (!isfinite(scale) || scale <= 0.0) scale = 1.0;

    D2D1_SIZE_U rt_px = rt->GetPixelSize();
    UINT sw = rt_px.width, sh = rt_px.height;
    if (sw == 0 || sh == 0) { dc->Release(); return false; }

    float corners[4][2] = {{0.0f, 0.0f}, {w, 0.0f}, {w, h}, {0.0f, h}};
    double min_x = 1e30, min_y = 1e30, max_x = -1e30, max_y = -1e30;
    for (int i = 0; i < 4; i++) {
        double dx = (double)(corners[i][0] * m._11 + corners[i][1] * m._21 + m._31) * sx;
        double dy = (double)(corners[i][0] * m._12 + corners[i][1] * m._22 + m._32) * sy;
        if (dx < min_x) min_x = dx;
        if (dy < min_y) min_y = dy;
        if (dx > max_x) max_x = dx;
        if (dy > max_y) max_y = dy;
    }
    LpFilterOutset outset = lp_filter_compute_outset(bf, scale);
    int32_t lx0 = (int32_t)floor(min_x) - outset.left;
    int32_t ly0 = (int32_t)floor(min_y) - outset.top;
    int32_t lx1 = (int32_t)ceil(max_x) + outset.right;
    int32_t ly1 = (int32_t)ceil(max_y) + outset.bottom;
    if (lx0 < 0) lx0 = 0;
    if (ly0 < 0) ly0 = 0;
    if (lx1 > (int32_t)sw) lx1 = (int32_t)sw;
    if (ly1 > (int32_t)sh) ly1 = (int32_t)sh;
    int32_t pw = lx1 - lx0, ph = ly1 - ly0;
    if (pw <= 0 || ph <= 0 || pw > 8192 || ph > 8192) { dc->Release(); return false; }

    if (p->op_layer_depth > 0) { dc->Release(); return false; }
    D2D1_BITMAP_PROPERTIES1 bp1 = D2D1::BitmapProperties1(
        D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
        dpi_x, dpi_y);
    ID2D1Bitmap1 *cpu_bmp = NULL;
    if (FAILED(dc->CreateBitmap(D2D1::SizeU((UINT)pw, (UINT)ph), NULL, 0, &bp1, &cpu_bmp)) || !cpu_bmp) {
        dc->Release();
        return false;
    }
    D2D1_POINT_2U dst_pt = {0u, 0u};
    D2D1_RECT_U src_rect = {(UINT)lx0, (UINT)ly0, (UINT)lx1, (UINT)ly1};
    bool ok = false;
    uint32_t dst_stride = (uint32_t)pw * 4u;
    uint8_t *dst = NULL;
    D2D1_MATRIX_3X2_F saved_xf;
    rt->GetTransform(&saved_xf);
    for (int ci = p->clip_depth - 1; ci >= 0; ci--) {
        if (p->clip_stack[ci].is_geo) rt->PopLayer();
        else rt->PopAxisAlignedClip();
    }
    HRESULT cp_hr = cpu_bmp->CopyFromRenderTarget(&dst_pt, rt, &src_rect);
    for (int ci = 0; ci < p->clip_depth; ci++) {
        rt->SetTransform(p->clip_stack[ci].m);
        if (p->clip_stack[ci].is_geo) {
            rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), p->clip_stack[ci].geo,
                                                D2D1_ANTIALIAS_MODE_PER_PRIMITIVE),
                          p->clip_stack[ci].layer);
        } else {
            rt->PushAxisAlignedClip(p->clip_stack[ci].rect, D2D1_ANTIALIAS_MODE_ALIASED);
        }
    }
    rt->SetTransform(saved_xf);
    if (SUCCEEDED(cp_hr)) {
        D2D1_MAPPED_RECT mr = {};
        if (SUCCEEDED(cpu_bmp->Map(D2D1_MAP_OPTIONS_READ, &mr)) && mr.bits) {
            dst = (uint8_t *)malloc((size_t)dst_stride * (size_t)ph);
            if (dst) {
                for (int32_t y = 0; y < ph; y++) {
                    memcpy(dst + (size_t)y * (size_t)dst_stride,
                           mr.bits + (size_t)y * (size_t)mr.pitch, dst_stride);
                }
                ok = true;
            }
            cpu_bmp->Unmap();
        }
    }
    cpu_bmp->Release();
    dc->Release();
    if (!ok) { free(dst); return false; }
    if (!lp_filter_apply_buffer(bf, dst, (uint32_t)pw, (uint32_t)ph, dst_stride,
                                LP_FILTER_FMT_BGRA8_PREMUL, scale, true)) {
        free(dst);
        return false;
    }
    *out_bytes = dst; *out_pw = (uint32_t)pw; *out_ph = (uint32_t)ph;
    *out_px0 = lx0 + p->rt_off_x; *out_py0 = ly0 + p->rt_off_y;
    *out_dpi_x = dpi_x; *out_dpi_y = dpi_y;
    return true;
}

static ID2D1PathGeometry *geo_clip_path(Painter *p, const LpLayoutNode *n,
                                        const LpComputedStyle *cs, float box_h,
                                        const float radii[4], bool *out_empty) {
    if (out_empty) *out_empty = false;
    if (!p || !p->ctx || !p->ctx->factory || !cs || !cs->clip_path.active) return NULL;
    LpClipMetrics cm;
    lp_layout_clip_metrics(n, box_h, radii, &cm);
    LpClipCmdList list;
    if (!lp_clip_path_build_commands(&cs->clip_path, &cm, 0.0, 0.0, &list)) {
        if (out_empty) *out_empty = true;
        return NULL;
    }
    if (list.count == 0) {
        lp_clip_path_cmd_list_free(&list);
        if (out_empty) *out_empty = true;
        return NULL;
    }
    ID2D1PathGeometry *geo = NULL;
    if (FAILED(p->ctx->factory->CreatePathGeometry(&geo)) || !geo) {
        lp_clip_path_cmd_list_free(&list);
        return NULL;
    }
    ID2D1GeometrySink *sink = NULL;
    if (FAILED(geo->Open(&sink)) || !sink) {
        geo->Release();
        lp_clip_path_cmd_list_free(&list);
        return NULL;
    }
    sink->SetFillMode(list.fill_rule == LP_CLIP_FILL_EVENODD
                          ? D2D1_FILL_MODE_ALTERNATE
                          : D2D1_FILL_MODE_WINDING);
    bool fig_open = false;
    for (size_t i = 0; i < list.count; i++) {
        const LpClipCmd *c = &list.cmds[i];
        switch (c->kind) {
            case LP_CLIP_CMD_MOVE_TO:
                if (fig_open) sink->EndFigure(D2D1_FIGURE_END_CLOSED);
                sink->BeginFigure(D2D1::Point2F((float)c->x, (float)c->y), D2D1_FIGURE_BEGIN_FILLED);
                fig_open = true;
                break;
            case LP_CLIP_CMD_LINE_TO:
                if (fig_open) sink->AddLine(D2D1::Point2F((float)c->x, (float)c->y));
                break;
            case LP_CLIP_CMD_CUBIC_TO:
                if (fig_open) {
                    sink->AddBezier(D2D1::BezierSegment(
                        D2D1::Point2F((float)c->x1, (float)c->y1),
                        D2D1::Point2F((float)c->x2, (float)c->y2),
                        D2D1::Point2F((float)c->x,  (float)c->y)));
                }
                break;
            case LP_CLIP_CMD_CLOSE:
                if (fig_open) {
                    sink->EndFigure(D2D1_FIGURE_END_CLOSED);
                    fig_open = false;
                }
                break;
        }
    }
    if (fig_open) sink->EndFigure(D2D1_FIGURE_END_CLOSED);
    HRESULT hr = sink->Close();
    sink->Release();
    lp_clip_path_cmd_list_free(&list);
    if (FAILED(hr)) {
        geo->Release();
        return NULL;
    }
    return geo;
}

static void d2d_build_node_local_mat4(const LpLayoutNode *n, LpMat4 *out) {
    lp_mat4_identity(out);
    const LpComputedStyle *cs = &n->style;
    bool has_tf = (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) || cs->transform.count > 0;
    if (!has_tf) return;
    float rx = 0.0f, ry = 0.0f, rw = n->width, rh = n->height;
    lp_layout_transform_ref_box(n, &rx, &ry, &rw, &rh);
    float ox = lp_len_resolve(cs->transform_origin_x, rw);
    float oy = lp_len_resolve(cs->transform_origin_y, rh);
    if (isnan(ox)) ox = rw * 0.5f;
    if (isnan(oy)) oy = rh * 0.5f;
    float cx = rx + ox;
    float cy = ry + oy;
    if (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) {
        lp_mat4_from_trs_2d(n->visual.tx, n->visual.ty, n->visual.sx, n->visual.sy, n->visual.deg,
                            cx, cy, out);
    } else {
        lp_transform_build_mat4(&cs->transform, cx, cy, cs->transform_origin_z,
                                rw, rh, out);
    }
}

static void d2d_build_node_total_mat4(const LpLayoutNode *n, const LpMat4 *parent_3d, LpMat4 *out) {
    float sdx = 0.0f, sdy = 0.0f;
    lp_styled_doc_sticky_offset(n, &sdx, &sdy);
    LpMat4 pos_m, local_m;
    lp_mat4_translate((double)(n->x + sdx), (double)(n->y + sdy), 0.0, &pos_m);
    d2d_build_node_local_mat4(n, &local_m);
    lp_mat4_mul(&pos_m, &local_m, out);
    if (parent_3d && !lp_mat4_is_identity(parent_3d)) {
        lp_mat4_mul(parent_3d, out, out);
    }
}

typedef struct {
    const LpLayoutNode *child;
    double              z;
    size_t              order;
} D2D3dChildOrder;

static int d2d_3d_child_cmp(const void *a, const void *b) {
    const D2D3dChildOrder *ca = (const D2D3dChildOrder *)a;
    const D2D3dChildOrder *cb = (const D2D3dChildOrder *)b;
    if (ca->z < cb->z - 1e-5) return -1;
    if (ca->z > cb->z + 1e-5) return 1;
    return (ca->order < cb->order) ? -1 : (ca->order > cb->order ? 1 : 0);
}

static void d2d_local_subtree_bounds_rec_m(const LpLayoutNode *n, const LpMat4 *acc_m,
                                           double *x0, double *y0, double *x1, double *y1, int depth) {
    if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || depth > 48) return;
    double bx0 = 0.0, by0 = 0.0, bx1 = (double)n->width, by1 = (double)n->height;
    for (uint8_t i = 0; i < n->style.shadow_count; i++) {
        const LpCssShadow *sh = &n->style.shadows[i];
        if (sh->inset) continue;
        double pad = (double)sh->blur * 2.0 + fmax(0.0, (double)sh->spread) + 4.0;
        if ((double)sh->offset_x - pad < bx0) bx0 = (double)sh->offset_x - pad;
        if ((double)sh->offset_y - pad < by0) by0 = (double)sh->offset_y - pad;
        if ((double)n->width + (double)sh->offset_x + pad > bx1) bx1 = (double)n->width + (double)sh->offset_x + pad;
        if ((double)n->height + (double)sh->offset_y + pad > by1) by1 = (double)n->height + (double)sh->offset_y + pad;
    }
    double oout = (double)lp_outline_outset(&n->style);
    double tsout = (double)lp_text_shadow_outset(&n->style);
    if (tsout > oout) oout = tsout;
    double biout = (double)lp_border_image_outset(&n->style);
    if (biout > oout) oout = biout;
    if (oout > 0.0) {
        if (-oout < bx0) bx0 = -oout;
        if (-oout < by0) by0 = -oout;
        if ((double)n->width + oout > bx1) bx1 = (double)n->width + oout;
        if ((double)n->height + oout > by1) by1 = (double)n->height + oout;
    }
    double corners[4][2] = {{bx0, by0}, {bx1, by0}, {bx1, by1}, {bx0, by1}};
    bool is_id = !acc_m || lp_mat4_is_identity(acc_m);
    for (int i = 0; i < 4; i++) {
        double px = corners[i][0], py = corners[i][1];
        if (!is_id) {
            double rx = acc_m->m[0] * px + acc_m->m[4] * py + acc_m->m[12];
            double ry = acc_m->m[1] * px + acc_m->m[5] * py + acc_m->m[13];
            double rw = acc_m->m[3] * px + acc_m->m[7] * py + acc_m->m[15];
            if (fabs(rw) > 1e-6) {
                rx /= rw;
                ry /= rw;
            }
            if (isfinite(rx) && isfinite(ry)) {
                px = rx;
                py = ry;
            }
        }
        if (px < *x0) *x0 = px;
        if (py < *y0) *y0 = py;
        if (px > *x1) *x1 = px;
        if (py > *y1) *y1 = py;
    }
    if (node_clips(n) &&
        lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE &&
        lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE) {
        return;
    }
    LpMat4 base_m;
    if (acc_m) base_m = *acc_m;
    else lp_mat4_identity(&base_m);
    if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
        LpMat4 sc;
        lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
        lp_mat4_mul(&base_m, &sc, &base_m);
    }
    for (size_t i = 0; i < n->host_child_count; i++) {
        const LpLayoutNode *c = n->host_children[i];
        if (!c || node_invisible(c)) continue;
        LpMat4 cm;
        d2d_build_node_total_mat4(c, &base_m, &cm);
        if (!lp_mat4_finite(&cm)) continue;
        d2d_local_subtree_bounds_rec_m(c, &cm, x0, y0, x1, y1, depth + 1);
    }
}

static void d2d_local_subtree_bounds_rec(const LpLayoutNode *n, double ox, double oy,
                                         double *x0, double *y0, double *x1, double *y1, int depth) {
    LpMat4 m0;
    if (ox != 0.0 || oy != 0.0) lp_mat4_translate(ox, oy, 0.0, &m0);
    else lp_mat4_identity(&m0);
    d2d_local_subtree_bounds_rec_m(n, &m0, x0, y0, x1, y1, depth);
}

static void paint_node_inner(Painter *p, const LpLayoutNode *n, const D2D1_MATRIX_3X2_F &parent_m, bool clip_valid,
                             D2D1_RECT_F clip_vp, bool bypass_filter,
                             const uint8_t *bd_bytes, uint32_t bd_pw, uint32_t bd_ph,
                             int32_t bd_px0, int32_t bd_py0, float bd_dpi_x, float bd_dpi_y,
                             const LpMat4 *parent_3d, bool paint_children, bool local_flat_pass);

static void paint_node(Painter *p, const LpLayoutNode *n, const D2D1_MATRIX_3X2_F &parent_m, bool clip_valid,
                       D2D1_RECT_F clip_vp) {
    paint_node_inner(p, n, parent_m, clip_valid, clip_vp, false, NULL, 0, 0, 0, 0, 96.0f, 96.0f,
                     NULL, true, false);
}

static bool d2d_copy_external_img(Painter *p, const char *url, bool apply_exif, size_t layer_index,
                                  LpMaskExternalImage *out_ext, uint8_t **out_copy) {
    if (!p || !p->ctx || !url || !*url || !out_ext || !out_copy) return false;
    *out_copy = NULL;
    size_t slot = lpw_acquire_img_entry(p->ctx->exe_dir, url, !p->ctx->headless, apply_exif);
    if (slot == (size_t)-1) return false;
    bool ok = false;
    AcquireSRWLockShared(&g_img_lock);
    LpwImgEntry *e = (slot < g_img_count) ? g_img_entries[slot] : NULL;
    const uint8_t *px = lpw_img_select_frame(e, p->ctx->headless, p->ctx->now_ms);
    if (px && e && e->w > 0 && e->h > 0) {
        size_t nbytes = (size_t)e->w * (size_t)e->h * 4u;
        uint8_t *copy = (uint8_t *)malloc(nbytes);
        if (copy) {
            memcpy(copy, px, nbytes);
            out_ext->layer_index = (uint8_t)layer_index;
            out_ext->pixels = copy;
            out_ext->width = (uint32_t)e->w;
            out_ext->height = (uint32_t)e->h;
            out_ext->stride = (uint32_t)e->w * 4u;
            out_ext->format = LP_FILTER_FMT_BGRA8_PREMUL;
            *out_copy = copy;
            ok = true;
        }
    }
    ReleaseSRWLockShared(&g_img_lock);
    return ok;
}

static void d2d_apply_node_mask(Painter *p, const LpLayoutNode *n, double box_x, double box_y,
                                double box_h, double scale,
                                uint8_t *ptr, uint32_t pw, uint32_t ph, uint32_t stride) {
    if (!n || !n->style.mask.active || !ptr) return;
    const LpComputedStyle *cs = &n->style;
    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = box_x;
    mm.box_y = box_y;
    mm.box_w = (double)n->width;
    mm.box_h = box_h;
    double bt = (cs->border_top_style != LP_BORDER_NONE) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE) ? (double)cs->border_left : 0.0;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    mm.padding_top = fmax(0.0, (double)n->pad_top - bt);
    mm.padding_right = fmax(0.0, (double)n->pad_right - br);
    mm.padding_bottom = fmax(0.0, (double)n->pad_bottom - bb);
    mm.padding_left = fmax(0.0, (double)n->pad_left - bl);
    for (int i = 0; i < 4; i++) mm.radii[i] = (double)n->paint_facts.radii[i];
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    LpMaskExternalImage exts[LP_MASK_MAX_LAYERS];
    uint8_t *ext_copies[LP_MASK_MAX_LAYERS];
    size_t ext_n = 0;
    bool apply_exif = (cs->image_orientation != LP_IO_NONE);
    for (uint8_t i = 0; i < cs->mask.image_count && i < LP_MASK_MAX_LAYERS; i++) {
        if (cs->mask.images[i].kind == LP_MASK_IMG_URL && cs->mask.images[i].url &&
            cs->mask.images[i].url[0] != '#' && ext_n < LP_MASK_MAX_LAYERS) {
            uint8_t *cp = NULL;
            if (d2d_copy_external_img(p, cs->mask.images[i].url, apply_exif, (size_t)i, &exts[ext_n], &cp)) {
                ext_copies[ext_n++] = cp;
            }
        }
    }
    lp_mask_apply_buffer(&cs->mask, &mm, ext_n > 0 ? exts : NULL, ext_n, ptr, pw, ph, stride, LP_FILTER_FMT_BGRA8_PREMUL);
    for (size_t i = 0; i < ext_n; i++) free(ext_copies[i]);
}

static void d2d_paint_text_mask_rec(Painter *p, const LpLayoutNode *n,
                                    const D2D1_MATRIX_3X2_F &parent_m, int depth) {
    if (!n || !n->laid_out || lp_layout_used_display(n) == LP_DISP_NONE || depth > 16) return;
    const LpComputedStyle *cs = &n->style;
    float w = n->width;
    float box_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f)
        ? fmaxf_(0.0f, n->height - n->error_height) : n->height;
    float cw = fmaxf_(0.0f, w - n->pad_left - n->pad_right);
    float ch = fmaxf_(0.0f, box_h - n->pad_top - n->pad_bottom);

    p->ctx->rt->SetTransform(parent_m);
    if (lp_layout_used_visible(n)) {
        LpComputedStyle mask_cs = *cs;
        mask_cs.text_shadow_count = 0;
        mask_cs.color = 0xFFFFFFFFu;
        mask_cs.text_decoration_color = 0xFFFFFFFFu;
        mask_cs.decorations_color_in_effect = 0xFFFFFFFFu;
        if (n->kind == LP_LN_TEXT && n->display_text && *n->display_text) {
            paint_text_ex(p, n->display_text, &mask_cs, 0xFFFFFFFFu, n->pad_left, n->pad_top, cw, ch,
                          n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, false);
        } else if (n->kind == LP_LN_BUTTON && n->display_text && *n->display_text && n->host_child_count == 0) {
            paint_text_ex(p, n->display_text, &mask_cs, 0xFFFFFFFFu, n->pad_left, n->pad_top, cw, ch,
                          n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, true);
        }
    }
    for (size_t i = 0; i < n->host_child_count; i++) {
        const LpLayoutNode *c = n->host_children[i];
        if (!c || !c->laid_out || lp_layout_used_display(c) == LP_DISP_NONE) continue;
        D2D1_MATRIX_3X2_F cm = mat_mul(mat_translate(c->x - n->scroll_offset_x, c->y - n->scroll_offset_y), parent_m);
        d2d_paint_text_mask_rec(p, c, cm, depth + 1);
    }
}

static void d2d_paint_custom_background(Painter *p, const LpLayoutNode *n, const LpComputedStyle *cs,
                                        const D2D1_MATRIX_3X2_F &m, float w, float h, const float radii[4]) {
    if (!p || !p->ctx || !p->ctx->rt || !cs || w <= 0.0f || h <= 0.0f) return;
    bool has_bg_col = ((cs->background_color >> 24) & 0xFFu) > 0;
    if (!has_bg_col && cs->bg.image_count == 0) return;

    ID2D1RenderTarget *rt = p->ctx->rt;
    float dpi_x = 96.0f, dpi_y = 96.0f;
    rt->GetDpi(&dpi_x, &dpi_y);
    double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
    double scale = fmax(hypot((double)m._11 * dsx, (double)m._12 * dsy),
                        hypot((double)m._21 * dsx, (double)m._22 * dsy));
    if (!isfinite(scale) || scale < 1.0) scale = 1.0;
    if (scale > 8.0) scale = 8.0;
    double max_dim = fmax((double)w * scale, (double)h * scale);
    if (max_dim > 4096.0) scale *= 4096.0 / max_dim;

    uint32_t pw = (uint32_t)ceil((double)w * scale);
    uint32_t ph = (uint32_t)ceil((double)h * scale);
    if (pw == 0 || ph == 0 || pw > 8192u || ph > 8192u) return;

    uint32_t stride = pw * 4u;
    uint8_t *bg_buf = (uint8_t *)malloc((size_t)stride * (size_t)ph);
    if (!bg_buf) return;

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = 0.0;
    mm.box_y = 0.0;
    mm.box_w = (double)w;
    mm.box_h = (double)h;
    double bt = (cs->border_top_style != LP_BORDER_NONE) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE) ? (double)cs->border_left : 0.0;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    if (n) {
        mm.padding_top = fmax(0.0, (double)n->pad_top - bt);
        mm.padding_right = fmax(0.0, (double)n->pad_right - br);
        mm.padding_bottom = fmax(0.0, (double)n->pad_bottom - bb);
        mm.padding_left = fmax(0.0, (double)n->pad_left - bl);
        mm.scroll_x = (double)n->scroll_offset_x;
        mm.scroll_y = (double)n->scroll_offset_y;
        mm.scroll_w = (double)n->scroll_width;
        mm.scroll_h = (double)n->scroll_height;
        lp_layout_node_viewport_origin(n, &mm.viewport_x, &mm.viewport_y, &mm.viewport_w, &mm.viewport_h);
    }
    for (int i = 0; i < 4; i++) mm.radii[i] = (double)radii[i];
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    LpMaskExternalImage exts[LP_BG_MAX_LAYERS];
    uint8_t *ext_copies[LP_BG_MAX_LAYERS];
    size_t ext_n = 0;
    bool apply_exif = (cs->image_orientation != LP_IO_NONE);
    for (uint8_t i = 0; i < cs->bg.image_count && i < LP_BG_MAX_LAYERS; i++) {
        if (cs->bg.images[i].kind == LP_MASK_IMG_URL && cs->bg.images[i].url && ext_n < LP_BG_MAX_LAYERS) {
            uint8_t *cp = NULL;
            if (d2d_copy_external_img(p, cs->bg.images[i].url, apply_exif, (size_t)i, &exts[ext_n], &cp)) {
                ext_copies[ext_n++] = cp;
            }
        }
    }

    bool ok = lp_background_render_buffer(&cs->bg, cs->background_color, &mm,
                                          ext_n > 0 ? exts : NULL, ext_n,
                                          bg_buf, pw, ph, stride, LP_FILTER_FMT_BGRA8_PREMUL);
    for (size_t i = 0; i < ext_n; i++) free(ext_copies[i]);
    if (ok && lp_bg_is_clip_text(&cs->bg) && n) {
        IWICImagingFactory *wic = d2d_ensure_wic(p);
        if (wic) {
            IWICBitmap *tbmp = NULL;
            ID2D1RenderTarget *trt = NULL;
            ID2D1SolidColorBrush *tsolid = NULL;
            float tdpi = (float)(96.0 * scale);
            D2D1_RENDER_TARGET_PROPERTIES rtp = D2D1::RenderTargetProperties(
                D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                tdpi, tdpi);
            if (SUCCEEDED(wic->CreateBitmap((UINT)pw, (UINT)ph, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &tbmp)) &&
                tbmp && SUCCEEDED(p->ctx->factory->CreateWicBitmapRenderTarget(tbmp, rtp, &trt)) && trt &&
                SUCCEEDED(trt->CreateSolidColorBrush(D2D1::ColorF(1, 1, 1, 1), &tsolid)) && tsolid) {
                ID2D1RenderTarget *saved_rt = p->ctx->rt;
                ID2D1SolidColorBrush *saved_solid = p->solid;
                p->ctx->rt = trt;
                p->solid = tsolid;
                trt->BeginDraw();
                trt->SetTransform(D2D1::IdentityMatrix());
                trt->Clear(D2D1::ColorF(0, 0, 0, 0));
                d2d_paint_text_mask_rec(p, n, D2D1::IdentityMatrix(), 0);
                HRESULT end_hr = trt->EndDraw();
                p->ctx->rt = saved_rt;
                p->solid = saved_solid;
                if (SUCCEEDED(end_hr)) {
                    WICRect rfull = {0, 0, (INT)pw, (INT)ph};
                    IWICBitmapLock *lock = NULL;
                    if (SUCCEEDED(tbmp->Lock(&rfull, WICBitmapLockRead, &lock)) && lock) {
                        UINT mstride = 0, bsz = 0;
                        BYTE *mptr = NULL;
                        if (SUCCEEDED(lock->GetStride(&mstride)) && SUCCEEDED(lock->GetDataPointer(&bsz, &mptr)) && mptr) {
                            lp_bg_apply_text_clip_mask(bg_buf, mptr, pw, ph, stride, mstride);
                        }
                        lock->Release();
                    }
                }
            }
            safe_release(tsolid);
            safe_release(trt);
            safe_release(tbmp);
        }
    }
    if (ok) {
        ID2D1Bitmap *bmp = NULL;
        float bdpi = (float)(96.0 * scale);
        D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), bdpi, bdpi);
        if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)pw, (UINT)ph), bg_buf, stride, bp, &bmp)) && bmp) {
            rt->SetTransform(m);
            D2D1_RECT_F dst_r = D2D1::RectF(0.0f, 0.0f, (float)((double)pw / scale), (float)((double)ph / scale));
            rt->DrawBitmap(bmp, dst_r, 1.0f, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
            bmp->Release();
        }
    }
    free(bg_buf);
}

static bool d2d_paint_border_image(Painter *p, const LpComputedStyle *cs,
                                   const D2D1_MATRIX_3X2_F &m, float w, float h) {
    if (!p || !p->ctx || !p->ctx->rt || !cs) return false;
    if (!lp_border_image_is_active(&cs->border_image)) return false;
    if (w < 0.0f || h < 0.0f) return false;

    double bt = (cs->border_top_style != LP_BORDER_NONE && cs->border_top_style != LP_BORDER_HIDDEN) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE && cs->border_right_style != LP_BORDER_HIDDEN) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE && cs->border_bottom_style != LP_BORDER_HIDDEN) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE && cs->border_left_style != LP_BORDER_HIDDEN) ? (double)cs->border_left : 0.0;

    double out[4];
    lp_border_image_resolved_outsets(&cs->border_image, bt, br, bb, bl, out);
    double area_w = (double)w + out[3] + out[1];
    double area_h = (double)h + out[0] + out[2];
    if (area_w <= 0.0 || area_h <= 0.0) return true;

    LpMaskExternalImage ext;
    memset(&ext, 0, sizeof(ext));
    uint8_t *ext_copy = NULL;
    bool has_ext = false;
    if (cs->border_image.source.kind == LP_MASK_IMG_URL) {
        if (!cs->border_image.source.url) return false;
        bool apply_exif = (cs->image_orientation != LP_IO_NONE);
        has_ext = d2d_copy_external_img(p, cs->border_image.source.url, apply_exif, 0, &ext, &ext_copy);
        if (!has_ext) {
            free(ext_copy);
            return false; /* Unloaded URL: fall back to standard CSS border */
        }
    }

    ID2D1RenderTarget *rt = p->ctx->rt;
    float dpi_x = 96.0f, dpi_y = 96.0f;
    rt->GetDpi(&dpi_x, &dpi_y);
    double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
    double scale = fmax(hypot((double)m._11 * dsx, (double)m._12 * dsy),
                        hypot((double)m._21 * dsx, (double)m._22 * dsy));
    if (!isfinite(scale) || scale < 1.0) scale = 1.0;
    if (scale > 8.0) scale = 8.0;
    double max_dim = fmax(area_w * scale, area_h * scale);
    if (max_dim > 4096.0) scale *= 4096.0 / max_dim;

    uint32_t pw = (uint32_t)ceil(area_w * scale);
    uint32_t ph = (uint32_t)ceil(area_h * scale);
    if (pw == 0 || ph == 0 || pw > 8192u || ph > 8192u) {
        free(ext_copy);
        return false;
    }

    uint32_t stride = pw * 4u;
    uint8_t *bi_buf = (uint8_t *)malloc((size_t)stride * (size_t)ph);
    if (!bi_buf) {
        free(ext_copy);
        return false;
    }

    LpMaskMetrics mm;
    memset(&mm, 0, sizeof(mm));
    mm.box_x = out[3];
    mm.box_y = out[0];
    mm.box_w = (double)w;
    mm.box_h = (double)h;
    mm.border_top = bt;
    mm.border_right = br;
    mm.border_bottom = bb;
    mm.border_left = bl;
    mm.scale = scale;
    mm.image_pixelated = (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES);

    bool ok = lp_border_image_render_buffer(&cs->border_image, &mm, has_ext ? &ext : NULL,
                                            bi_buf, pw, ph, stride, LP_FILTER_FMT_BGRA8_PREMUL);
    free(ext_copy);
    if (ok) {
        ID2D1Bitmap *bmp = NULL;
        float bdpi = (float)(96.0 * scale);
        D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), bdpi, bdpi);
        if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)pw, (UINT)ph), bi_buf, stride, bp, &bmp)) && bmp) {
            rt->SetTransform(m);
            D2D1_RECT_F dst_r = D2D1::RectF((float)(-out[3]), (float)(-out[0]),
                                            (float)(-out[3] + (double)pw / scale),
                                            (float)(-out[0] + (double)ph / scale));
            rt->DrawBitmap(bmp, dst_r, 1.0f, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
            bmp->Release();
        }
    }
    free(bi_buf);
    return ok;
}

static bool d2d_composite_blended_bitmap(Painter *p, uint8_t *src, uint32_t fw, uint32_t fh,
                                         uint32_t sstride, int32_t fx0, int32_t fy0,
                                         float dpi_x, float dpi_y, float opacity, LpBlendMode mode) {
    if (!p || !p->ctx || !p->ctx->rt || !src || fw == 0 || fh == 0) return false;
    ID2D1RenderTarget *rt = p->ctx->rt;
    ID2D1DeviceContext *dc = NULL;
    if (FAILED(rt->QueryInterface(IID_PPV_ARGS(&dc))) || !dc) return false;

    D2D1_SIZE_U rt_px = rt->GetPixelSize();
    int32_t x0 = fx0 < 0 ? 0 : fx0;
    int32_t y0 = fy0 < 0 ? 0 : fy0;
    int32_t x1 = fx0 + (int32_t)fw; if (x1 > (int32_t)rt_px.width) x1 = (int32_t)rt_px.width;
    int32_t y1 = fy0 + (int32_t)fh; if (y1 > (int32_t)rt_px.height) y1 = (int32_t)rt_px.height;
    if (x1 <= x0 || y1 <= y0 || p->op_layer_depth > 0) { dc->Release(); return false; }

    uint32_t cw = (uint32_t)(x1 - x0), ch = (uint32_t)(y1 - y0);
    D2D1_BITMAP_PROPERTIES1 bp1 = D2D1::BitmapProperties1(
        D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
        dpi_x, dpi_y);
    ID2D1Bitmap1 *cpu_bmp = NULL;
    if (FAILED(dc->CreateBitmap(D2D1::SizeU(cw, ch), NULL, 0, &bp1, &cpu_bmp)) || !cpu_bmp) {
        dc->Release();
        return false;
    }

    D2D1_MATRIX_3X2_F saved_xf;
    rt->GetTransform(&saved_xf);
    for (int ci = p->clip_depth - 1; ci >= 0; ci--) {
        if (p->clip_stack[ci].is_geo) rt->PopLayer();
        else rt->PopAxisAlignedClip();
    }
    D2D1_POINT_2U dst_pt = {0u, 0u};
    D2D1_RECT_U src_rect = {(UINT)x0, (UINT)y0, (UINT)x1, (UINT)y1};
    HRESULT cp_hr = cpu_bmp->CopyFromRenderTarget(&dst_pt, rt, &src_rect);
    for (int ci = 0; ci < p->clip_depth; ci++) {
        rt->SetTransform(p->clip_stack[ci].m);
        if (p->clip_stack[ci].is_geo) {
            rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), p->clip_stack[ci].geo,
                                                D2D1_ANTIALIAS_MODE_PER_PRIMITIVE),
                          p->clip_stack[ci].layer);
        } else {
            rt->PushAxisAlignedClip(p->clip_stack[ci].rect, D2D1_ANTIALIAS_MODE_ALIASED);
        }
    }
    rt->SetTransform(saved_xf);

    bool ok = false;
    if (SUCCEEDED(cp_hr)) {
        D2D1_MAPPED_RECT mr = {};
        if (SUCCEEDED(cpu_bmp->Map(D2D1_MAP_OPTIONS_READ, &mr)) && mr.bits) {
            uint32_t dstride = cw * 4u;
            uint8_t *dst_buf = (uint8_t *)malloc((size_t)dstride * (size_t)ch);
            if (dst_buf) {
                for (uint32_t y = 0; y < ch; y++) {
                    memcpy(dst_buf + (size_t)y * dstride, mr.bits + (size_t)y * mr.pitch, dstride);
                }
                if (opacity < 0.999f) {
                    uint32_t a = (uint32_t)lroundf(fmaxf_(0.0f, fminf_(1.0f, opacity)) * 255.0f);
                    for (uint32_t y = 0; y < fh; y++) {
                        uint8_t *row = src + (size_t)y * sstride;
                        for (uint32_t x = 0; x < fw * 4u; x++) {
                            row[x] = (uint8_t)((row[x] * a + 127u) / 255u);
                        }
                    }
                }
                uint32_t sx0 = (uint32_t)(x0 - fx0);
                uint32_t sy0 = (uint32_t)(y0 - fy0);
                lp_blend_composite_buffer(mode,
                                          src + (size_t)sy0 * sstride + (size_t)sx0 * 4u,
                                          dst_buf, cw, ch, sstride, dstride,
                                          LP_FILTER_FMT_BGRA8_PREMUL);
                ID2D1Bitmap *out_bmp = NULL;
                D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), dpi_x, dpi_y);
                if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU(cw, ch), dst_buf, dstride, bp, &out_bmp)) && out_bmp) {
                    double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
                    rt->SetTransform(D2D1::IdentityMatrix());
                    D2D1_RECT_F dst_r = D2D1::RectF(
                        (float)((double)x0 / dsx), (float)((double)y0 / dsy),
                        (float)((double)x1 / dsx), (float)((double)y1 / dsy));
                    D2D1_PRIMITIVE_BLEND prev_blend = dc->GetPrimitiveBlend();
                    dc->SetPrimitiveBlend(D2D1_PRIMITIVE_BLEND_COPY);
                    dc->DrawBitmap(out_bmp, dst_r, 1.0f, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
                    dc->SetPrimitiveBlend(prev_blend);
                    rt->SetTransform(saved_xf);
                    out_bmp->Release();
                    ok = true;
                }
                free(dst_buf);
            }
            cpu_bmp->Unmap();
        }
    }
    cpu_bmp->Release();
    dc->Release();
    return ok;
}

static void paint_node_inner(Painter *p, const LpLayoutNode *n, const D2D1_MATRIX_3X2_F &parent_m, bool clip_valid,
                             D2D1_RECT_F clip_vp, bool bypass_filter,
                             const uint8_t *bd_bytes, uint32_t bd_pw, uint32_t bd_ph,
                             int32_t bd_px0, int32_t bd_py0, float bd_dpi_x, float bd_dpi_y,
                             const LpMat4 *parent_3d, bool paint_children, bool local_flat_pass) {
    if (node_invisible(n)) return;
    if (n->svg_shape || (lp_element_attr(paint_element(n), "svgKind") && strcmp(lp_element_attr(paint_element(n), "svgKind"), "svg") != 0)) return; /* painted by its <svg> root */
    LpwPaintCtx *ctx = p->ctx;
    ID2D1RenderTarget *rt = ctx->rt;

    struct LpwStyleBox { LpComputedStyle *ptr; LpwStyleBox() : ptr(NULL) {} ~LpwStyleBox() { free(ptr); } };
    LpwStyleBox anim_box;
    const LpComputedStyle *cs = &n->style;
    bool need_anim_copy = (n->visual.mask != 0) || n->suppress_background || n->suppress_borders ||
        n->style.border_top_style == LP_BORDER_HIDDEN || n->style.border_right_style == LP_BORDER_HIDDEN ||
        n->style.border_bottom_style == LP_BORDER_HIDDEN || n->style.border_left_style == LP_BORDER_HIDDEN;
    if (need_anim_copy) {
        anim_box.ptr = (LpComputedStyle *)malloc(sizeof(LpComputedStyle));
        if (anim_box.ptr) {
            *anim_box.ptr = n->style;
            LpComputedStyle &anim_cs = *anim_box.ptr;
            if(n->visual.mask & LP_CSS_TRANSITION_OPACITY)anim_cs.opacity=n->visual.opacity;
            if(n->visual.mask & LP_CSS_TRANSITION_BACKGROUND_COLOR)anim_cs.background_color=n->visual.background_color;
            if(n->visual.mask & LP_CSS_TRANSITION_COLOR)anim_cs.color=n->visual.color;
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_TOP_COLOR)anim_cs.border_top_color=n->visual.border_colors[0];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_RIGHT_COLOR)anim_cs.border_right_color=n->visual.border_colors[1];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_BOTTOM_COLOR)anim_cs.border_bottom_color=n->visual.border_colors[2];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_LEFT_COLOR)anim_cs.border_left_color=n->visual.border_colors[3];
            if(n->visual.mask & LP_CSS_TRANSITION_VISIBILITY)anim_cs.visible=n->visual.visible;
            if(n->visual.mask & LP_CSS_TRANSITION_DISPLAY)anim_cs.display=n->visual.display;
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_TOP_STYLE)anim_cs.border_top_style=n->visual.border_styles[0];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_RIGHT_STYLE)anim_cs.border_right_style=n->visual.border_styles[1];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_BOTTOM_STYLE)anim_cs.border_bottom_style=n->visual.border_styles[2];
            if(n->visual.mask & LP_CSS_TRANSITION_BORDER_LEFT_STYLE)anim_cs.border_left_style=n->visual.border_styles[3];
            if(n->suppress_background){anim_cs.background_color=0;anim_cs.has_gradient=false;anim_cs.precise_gradient=NULL;anim_cs.bg.image_count=0;}
            if(n->suppress_borders){anim_cs.border_top=anim_cs.border_right=anim_cs.border_bottom=anim_cs.border_left=0.0f;anim_cs.border_top_style=anim_cs.border_right_style=anim_cs.border_bottom_style=anim_cs.border_left_style=LP_BORDER_NONE;anim_cs.border_image.source.kind=LP_MASK_IMG_NONE;}
            if(anim_cs.border_top_style==LP_BORDER_HIDDEN)anim_cs.border_top=0.0f;
            if(anim_cs.border_right_style==LP_BORDER_HIDDEN)anim_cs.border_right=0.0f;
            if(anim_cs.border_bottom_style==LP_BORDER_HIDDEN)anim_cs.border_bottom=0.0f;
            if(anim_cs.border_left_style==LP_BORDER_HIDDEN)anim_cs.border_left=0.0f;
            cs = anim_box.ptr;
        }
    }

    float w = n->width, h = n->height;
    float box_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f) ? fmaxf_(0.0f, h - n->error_height) : h;

    D2D1_MATRIX_3X2_F m = parent_m;
    if (!local_flat_pass) {
        LpMat4 total_m;
        d2d_build_node_total_mat4(n, parent_3d, &total_m);
        if (!lp_mat4_finite(&total_m)) return;

        const char *nv_t = lp_element_attr(paint_element(n), "viewType");
        LpwNativeViewInfo nv_tmp;
        memset(&nv_tmp, 0, sizeof(nv_tmp));
        bool nv_m = n->native_mounted && nv_t && *nv_t && lpw_lookup_native_view(nv_t, &nv_tmp);

        bool eff_preserve_3d = paint_children && !bypass_filter && cs->preserve_3d && cs->opacity >= 0.999f &&
                               cs->filter.count == 0 && cs->backdrop_filter.count == 0 &&
                               !cs->mask.active && !cs->clip_path.active && !cs->isolation_isolate &&
                               (lp_style_effective_contain(cs) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) == 0 &&
                               cs->mix_blend_mode == LP_BLEND_NORMAL &&
                               !node_clips(n) && !nv_m && n->host_child_count > 0;
        if (eff_preserve_3d) {
            LpMat4 child_3d = total_m;
            if (cs->has_perspective) {
                float pox = lp_len_resolve(cs->perspective_origin_x, w);
                float poy = lp_len_resolve(cs->perspective_origin_y, h);
                if (isnan(pox)) pox = w * 0.5f;
                if (isnan(poy)) poy = h * 0.5f;
                LpMat4 pm;
                lp_mat4_perspective_origin((double)cs->perspective, (double)pox, (double)poy, &pm);
                lp_mat4_mul(&child_3d, &pm, &child_3d);
            }
            if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
                LpMat4 sc;
                lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
                lp_mat4_mul(&child_3d, &sc, &child_3d);
            }
            double z_self = lp_mat4_project_z(&total_m, (double)w * 0.5, (double)box_h * 0.5);
            D2D3dChildOrder *ord = (D2D3dChildOrder *)malloc(n->host_child_count * sizeof(D2D3dChildOrder));
            if (ord) {
                for (size_t i = 0; i < n->host_child_count; i++) {
                    const LpLayoutNode *c = n->host_children[i];
                    LpMat4 cm;
                    d2d_build_node_total_mat4(c, &child_3d, &cm);
                    ord[i].child = c;
                    ord[i].z = lp_mat4_project_z(&cm, (double)c->width * 0.5, (double)c->height * 0.5);
                    ord[i].order = i;
                }
                qsort(ord, n->host_child_count, sizeof(D2D3dChildOrder), d2d_3d_child_cmp);
                size_t split = 0;
                while (split < n->host_child_count && ord[split].z < z_self - 1e-4) split++;
                for (size_t i = 0; i < split; i++) {
                    paint_node_inner(p, ord[i].child, parent_m, false, clip_vp, false,
                                     NULL, 0, 0, 0, 0, 96.0f, 96.0f, &child_3d, true, false);
                }
                paint_node_inner(p, n, parent_m, false, clip_vp, false,
                                 NULL, 0, 0, 0, 0, 96.0f, 96.0f, parent_3d, false, false);
                for (size_t i = split; i < n->host_child_count; i++) {
                    paint_node_inner(p, ord[i].child, parent_m, false, clip_vp, false,
                                     NULL, 0, 0, 0, 0, 96.0f, 96.0f, &child_3d, true, false);
                }
                free(ord);
                return;
            }
        }

        if (cs->backface_hidden && lp_mat4_is_backface(&total_m)) return;

        double aff2d[6];
        bool vis = true;
        if (!lp_mat4_is_plane_affine(&total_m, aff2d, &vis)) {
            IWICImagingFactory *wic = d2d_ensure_wic(p);
            if (!wic) return;
            float dpi_x = 96.0f, dpi_y = 96.0f;
            rt->GetDpi(&dpi_x, &dpi_y);
            double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
            if (dsx <= 0.0) dsx = 1.0;
            if (dsy <= 0.0) dsy = 1.0;

            LpMat4 ctm_m;
            lp_mat4_identity(&ctm_m);
            ctm_m.m[0] = (double)parent_m._11 * dsx; ctm_m.m[1] = (double)parent_m._12 * dsy;
            ctm_m.m[4] = (double)parent_m._21 * dsx; ctm_m.m[5] = (double)parent_m._22 * dsy;
            ctm_m.m[12] = (double)parent_m._31 * dsx; ctm_m.m[13] = (double)parent_m._32 * dsy;
            LpMat4 m_phys;
            lp_mat4_mul(&ctm_m, &total_m, &m_phys);

            double ux0 = 0.0, uy0 = 0.0, ux1 = (double)w, uy1 = (double)box_h;
            if (paint_children) {
                d2d_local_subtree_bounds_rec(n, 0.0, 0.0, &ux0, &uy0, &ux1, &uy1, 0);
            } else {
                for (uint8_t si = 0; si < cs->shadow_count; si++) {
                    const LpCssShadow *sh = &cs->shadows[si];
                    if (sh->inset) continue;
                    double pad = (double)sh->blur * 2.0 + fmax(0.0, (double)sh->spread) + 4.0;
                    if ((double)sh->offset_x - pad < ux0) ux0 = (double)sh->offset_x - pad;
                    if ((double)sh->offset_y - pad < uy0) uy0 = (double)sh->offset_y - pad;
                    if ((double)w + (double)sh->offset_x + pad > ux1) ux1 = (double)w + (double)sh->offset_x + pad;
                    if ((double)box_h + (double)sh->offset_y + pad > uy1) uy1 = (double)box_h + (double)sh->offset_y + pad;
                }
                double oout = (double)lp_outline_outset(cs);
                double tsout = (double)lp_text_shadow_outset(cs);
                if (tsout > oout) oout = tsout;
                double biout = (double)lp_border_image_outset(cs);
                if (biout > oout) oout = biout;
                if (oout > 0.0) {
                    if (-oout < ux0) ux0 = -oout;
                    if (-oout < uy0) uy0 = -oout;
                    if ((double)w + oout > ux1) ux1 = (double)w + oout;
                    if ((double)box_h + oout > uy1) uy1 = (double)box_h + oout;
                }
            }
            double base_scale = fmax(hypot((double)parent_m._11 * dsx, (double)parent_m._12 * dsy),
                                     hypot((double)parent_m._21 * dsx, (double)parent_m._22 * dsy));
            if (!isfinite(base_scale) || base_scale < 1.0) base_scale = 1.0;
            if (base_scale > 4.0) base_scale = 4.0;
            if (!bypass_filter && cs->filter.count > 0) {
                LpFilterOutset fo = lp_filter_compute_outset(&cs->filter, base_scale);
                ux0 -= (double)fo.left / base_scale;
                uy0 -= (double)fo.top / base_scale;
                ux1 += (double)fo.right / base_scale;
                uy1 += (double)fo.bottom / base_scale;
            }
            ux0 -= 1.0; uy0 -= 1.0; ux1 += 1.0; uy1 += 1.0;
            double lw = ux1 - ux0, lh = uy1 - uy0;
            if (lw <= 0.0 || lh <= 0.0) return;

            double src_scale = base_scale;
            double max_dim = fmax(lw * src_scale, lh * src_scale);
            if (max_dim > 4096.0) src_scale *= 4096.0 / max_dim;
            int32_t src_w = (int32_t)ceil(lw * src_scale);
            int32_t src_h = (int32_t)ceil(lh * src_scale);
            if (src_w <= 0 || src_h <= 0 || src_w > 8192 || src_h > 8192) return;

            D2D1_SIZE_U rt_px = rt->GetPixelSize();
            LpTransformBounds dst_b;
            if (!lp_transform3d_project_bounds(&m_phys, ux0, uy0, ux1, uy1,
                                               0, 0, (int32_t)rt_px.width, (int32_t)rt_px.height, &dst_b)) {
                return;
            }

            IWICBitmap *sbmp = NULL;
            ID2D1RenderTarget *srt = NULL;
            ID2D1SolidColorBrush *ssolid = NULL;
            float sdpi = (float)(96.0 * src_scale);
            D2D1_RENDER_TARGET_PROPERTIES rtp = D2D1::RenderTargetProperties(
                D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                sdpi, sdpi);
            if (SUCCEEDED(wic->CreateBitmap((UINT)src_w, (UINT)src_h, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &sbmp)) &&
                sbmp && SUCCEEDED(ctx->factory->CreateWicBitmapRenderTarget(sbmp, rtp, &srt)) && srt &&
                SUCCEEDED(srt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &ssolid)) && ssolid) {
                ID2D1RenderTarget *saved_rt = ctx->rt;
                ID2D1SolidColorBrush *saved_solid = p->solid;
                ID2D1Bitmap **saved_imgs = p->img_bitmaps;
                size_t saved_imgs_cap = p->img_bitmaps_cap;
                int32_t saved_ox = p->rt_off_x, saved_oy = p->rt_off_y;
                int saved_cd = p->clip_depth, saved_od = p->op_layer_depth;
                ctx->rt = srt;
                p->solid = ssolid;
                p->img_bitmaps = NULL;
                p->img_bitmaps_cap = 0;
                p->rt_off_x = 0;
                p->rt_off_y = 0;
                p->clip_depth = 0;
                p->op_layer_depth = 0;
                D2D1_MATRIX_3X2_F local_m = mat_translate(-(float)ux0, -(float)uy0);
                srt->BeginDraw();
                srt->SetTransform(D2D1::IdentityMatrix());
                srt->Clear(D2D1::ColorF(0, 0, 0, 0));
                paint_node_inner(p, n, local_m, false, D2D1::RectF(0, 0, (float)lw, (float)lh), true,
                                 NULL, 0, 0, 0, 0, 96.0f, 96.0f, NULL, paint_children, true);
                HRESULT end_hr = srt->EndDraw();
                for (size_t i = 0; i < p->img_bitmaps_cap; i++) safe_release(p->img_bitmaps[i]);
                free(p->img_bitmaps);
                ctx->rt = saved_rt;
                p->solid = saved_solid;
                p->img_bitmaps = saved_imgs;
                p->img_bitmaps_cap = saved_imgs_cap;
                p->rt_off_x = saved_ox;
                p->rt_off_y = saved_oy;
                p->clip_depth = saved_cd;
                p->op_layer_depth = saved_od;
                if (SUCCEEDED(end_hr)) {
                    WICRect rfull = {0, 0, (INT)src_w, (INT)src_h};
                    IWICBitmapLock *lock = NULL;
                    if (SUCCEEDED(sbmp->Lock(&rfull, WICBitmapLockRead | WICBitmapLockWrite, &lock)) && lock) {
                        UINT stride = 0, bsz = 0;
                        BYTE *ptr = NULL;
                        if (SUCCEEDED(lock->GetStride(&stride)) && SUCCEEDED(lock->GetDataPointer(&bsz, &ptr)) && ptr) {
                            if (!bypass_filter && cs->filter.count > 0) {
                                lp_filter_apply_buffer(&cs->filter, ptr, (uint32_t)src_w, (uint32_t)src_h, stride,
                                                       LP_FILTER_FMT_BGRA8_PREMUL, src_scale, false);
                            }
                            if (!bypass_filter && cs->mask.active) {
                                d2d_apply_node_mask(p, n, -ux0, -uy0, (double)box_h, src_scale,
                                                    ptr, (uint32_t)src_w, (uint32_t)src_h, stride);
                            }
                            uint32_t w_stride = (uint32_t)dst_b.width * 4u;
                            uint8_t *warped = (uint8_t *)calloc((size_t)dst_b.height * (size_t)w_stride, 1);
                            if (warped) {
                                if (lp_transform3d_warp_buffer(ptr, (uint32_t)src_w, (uint32_t)src_h, stride,
                                                               ux0, uy0, src_scale, &m_phys,
                                                               warped, dst_b.x0, dst_b.y0,
                                                               (uint32_t)dst_b.width, (uint32_t)dst_b.height,
                                                               w_stride, LP_TF3D_FMT_BGRA8_PREMUL)) {
                                    ID2D1Bitmap *out_bmp = NULL;
                                    D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                                        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), dpi_x, dpi_y);
                                    if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)dst_b.width, (UINT)dst_b.height),
                                                                   warped, w_stride, bp, &out_bmp)) && out_bmp) {
                                        rt->SetTransform(D2D1::IdentityMatrix());
                                        D2D1_RECT_F dst_r = D2D1::RectF(
                                            (float)((double)dst_b.x0 / dsx), (float)((double)dst_b.y0 / dsy),
                                            (float)((double)(dst_b.x0 + dst_b.width) / dsx),
                                            (float)((double)(dst_b.y0 + dst_b.height) / dsy));
                                        rt->DrawBitmap(out_bmp, dst_r, bypass_filter ? 1.0f : cs->opacity,
                                                       D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
                                        out_bmp->Release();
                                    }
                                }
                                free(warped);
                            }
                        }
                        lock->Release();
                    }
                }
            }
            safe_release(ssolid);
            safe_release(srt);
            safe_release(sbmp);
            return;
        }
        if (!vis) return;
        D2D1_MATRIX_3X2_F total_d2d = {
            (float)aff2d[0], (float)aff2d[1],
            (float)aff2d[2], (float)aff2d[3],
            (float)aff2d[4], (float)aff2d[5]
        };
        m = mat_mul(total_d2d, parent_m);
    }

    uint8_t *owned_bd = NULL;
    if (!local_flat_pass && !bypass_filter && cs->visible && cs->backdrop_filter.count > 0) {
        if (d2d_capture_backdrop_bytes(p, &cs->backdrop_filter, m, w, box_h,
                                       &owned_bd, &bd_pw, &bd_ph, &bd_px0, &bd_py0, &bd_dpi_x, &bd_dpi_y)) {
            bd_bytes = owned_bd;
        }
    }

    if (!local_flat_pass && !bypass_filter && cs->mask.active) {
        IWICImagingFactory *wic = d2d_ensure_wic(p);
        D2D1_RECT_F ub = D2D1::RectF(0.0f, 0.0f, w, box_h);
        if (paint_children) {
            double ux0 = (double)ub.left, uy0 = (double)ub.top, ux1 = (double)ub.right, uy1 = (double)ub.bottom;
            d2d_local_subtree_bounds_rec(n, 0.0, 0.0, &ux0, &uy0, &ux1, &uy1, 0);
            ub = D2D1::RectF((float)ux0, (float)uy0, (float)ux1, (float)uy1);
        }
        float dpi_x = 96.0f, dpi_y = 96.0f;
        rt->GetDpi(&dpi_x, &dpi_y);
        double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
        double m_scale = fmax(hypot((double)m._11 * dsx, (double)m._12 * dsy),
                              hypot((double)m._21 * dsx, (double)m._22 * dsy));
        if (!isfinite(m_scale) || m_scale < 1.0) m_scale = 1.0;
        if (m_scale > 4.0) m_scale = 4.0;
        double ux0 = (double)ub.left, uy0 = (double)ub.top, ux1 = (double)ub.right, uy1 = (double)ub.bottom;
        if (cs->filter.count > 0) {
            LpFilterOutset fo = lp_filter_compute_outset(&cs->filter, m_scale);
            ux0 -= (double)fo.left / m_scale;
            uy0 -= (double)fo.top / m_scale;
            ux1 += (double)fo.right / m_scale;
            uy1 += (double)fo.bottom / m_scale;
        }
        ux0 -= 1.0; uy0 -= 1.0; ux1 += 1.0; uy1 += 1.0;
        double lw = ux1 - ux0, lh = uy1 - uy0;
        if (wic && lw > 0.0 && lh > 0.0) {
            double max_dim = fmax(lw * m_scale, lh * m_scale);
            if (max_dim > 4096.0) m_scale *= 4096.0 / max_dim;
            int32_t mw = (int32_t)ceil(lw * m_scale);
            int32_t mh = (int32_t)ceil(lh * m_scale);
            if (mw > 0 && mh > 0 && mw <= 8192 && mh <= 8192) {
                IWICBitmap *mbmp = NULL;
                ID2D1RenderTarget *mrt = NULL;
                ID2D1SolidColorBrush *msolid = NULL;
                float m_dpi = (float)(96.0 * m_scale);
                D2D1_RENDER_TARGET_PROPERTIES rtp = D2D1::RenderTargetProperties(
                    D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                    m_dpi, m_dpi);
                if (SUCCEEDED(wic->CreateBitmap((UINT)mw, (UINT)mh, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &mbmp)) &&
                    mbmp && SUCCEEDED(ctx->factory->CreateWicBitmapRenderTarget(mbmp, rtp, &mrt)) && mrt &&
                    SUCCEEDED(mrt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &msolid)) && msolid) {
                    ID2D1RenderTarget *saved_rt = ctx->rt;
                    ID2D1SolidColorBrush *saved_solid = p->solid;
                    ID2D1Bitmap **saved_imgs = p->img_bitmaps;
                    size_t saved_imgs_cap = p->img_bitmaps_cap;
                    int32_t saved_ox = p->rt_off_x, saved_oy = p->rt_off_y;
                    int saved_cd = p->clip_depth, saved_od = p->op_layer_depth;
                    ctx->rt = mrt;
                    p->solid = msolid;
                    p->img_bitmaps = NULL;
                    p->img_bitmaps_cap = 0;
                    p->rt_off_x = 0;
                    p->rt_off_y = 0;
                    p->clip_depth = 0;
                    p->op_layer_depth = 0;
                    mrt->BeginDraw();
                    mrt->SetTransform(D2D1::IdentityMatrix());
                    mrt->Clear(D2D1::ColorF(0, 0, 0, 0));
                    paint_node_inner(p, n, mat_translate(-(float)ux0, -(float)uy0), false,
                                     D2D1::RectF(0, 0, (float)lw, (float)lh), true,
                                     NULL, 0, 0, 0, 0, 96.0f, 96.0f, NULL, paint_children, true);
                    HRESULT end_hr = mrt->EndDraw();
                    for (size_t i = 0; i < p->img_bitmaps_cap; i++) safe_release(p->img_bitmaps[i]);
                    free(p->img_bitmaps);
                    ctx->rt = saved_rt;
                    p->solid = saved_solid;
                    p->img_bitmaps = saved_imgs;
                    p->img_bitmaps_cap = saved_imgs_cap;
                    p->rt_off_x = saved_ox;
                    p->rt_off_y = saved_oy;
                    p->clip_depth = saved_cd;
                    p->op_layer_depth = saved_od;
                    if (SUCCEEDED(end_hr)) {
                        WICRect rfull = {0, 0, (INT)mw, (INT)mh};
                        IWICBitmapLock *lock = NULL;
                        if (SUCCEEDED(mbmp->Lock(&rfull, WICBitmapLockRead | WICBitmapLockWrite, &lock)) && lock) {
                            UINT stride = 0, bsz = 0;
                            BYTE *ptr = NULL;
                            if (SUCCEEDED(lock->GetStride(&stride)) && SUCCEEDED(lock->GetDataPointer(&bsz, &ptr)) && ptr) {
                                if (cs->filter.count > 0) {
                                    lp_filter_apply_buffer(&cs->filter, ptr, (uint32_t)mw, (uint32_t)mh, stride,
                                                           LP_FILTER_FMT_BGRA8_PREMUL, m_scale, false);
                                }
                                d2d_apply_node_mask(p, n, -ux0, -uy0, (double)box_h, m_scale,
                                                    ptr, (uint32_t)mw, (uint32_t)mh, stride);
                                ID2D1Bitmap *out_bmp = NULL;
                                D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), m_dpi, m_dpi);
                                if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)mw, (UINT)mh), ptr, stride, bp, &out_bmp)) && out_bmp) {
                                    rt->SetTransform(m);
                                    D2D1_RECT_F dst_r = D2D1::RectF(
                                        (float)ux0, (float)uy0,
                                        (float)(ux0 + (double)mw / m_scale),
                                        (float)(uy0 + (double)mh / m_scale));
                                    rt->DrawBitmap(out_bmp, dst_r, cs->opacity, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
                                    out_bmp->Release();
                                }
                            }
                            lock->Release();
                        }
                    }
                    safe_release(msolid);
                    safe_release(mrt);
                    safe_release(mbmp);
                    free(owned_bd);
                    return;
                }
                safe_release(msolid);
                safe_release(mrt);
                safe_release(mbmp);
            }
        }
    }

    if (!local_flat_pass && !bypass_filter &&
        (cs->filter.count > 0 || cs->isolation_isolate ||
         (lp_style_effective_contain(cs) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0 ||
         cs->mix_blend_mode != LP_BLEND_NORMAL)) {
        IWICImagingFactory *wic = d2d_ensure_wic(p);
        double ux0 = 0.0, uy0 = 0.0, ux1 = (double)w, uy1 = (double)box_h;
        d2d_local_subtree_bounds_rec(n, 0.0, 0.0, &ux0, &uy0, &ux1, &uy1, 0);
        D2D1_RECT_F ub = D2D1::RectF((float)ux0, (float)uy0, (float)ux1, (float)uy1);
        float dpi_x = 96.0f, dpi_y = 96.0f;
        rt->GetDpi(&dpi_x, &dpi_y);
        double dsx = (double)dpi_x / 96.0, dsy = (double)dpi_y / 96.0;
        double scale = fmax(hypot((double)m._11 * dsx, (double)m._12 * dsy),
                            hypot((double)m._21 * dsx, (double)m._22 * dsy));
        if (!isfinite(scale) || scale <= 0.0) scale = 1.0;
        float corners[4][2] = {{ub.left, ub.top}, {ub.right, ub.top}, {ub.right, ub.bottom}, {ub.left, ub.bottom}};
        double min_x = 1e30, min_y = 1e30, max_x = -1e30, max_y = -1e30;
        for (int i = 0; i < 4; i++) {
            double px = (double)(corners[i][0] * m._11 + corners[i][1] * m._21 + m._31) * dsx;
            double py = (double)(corners[i][0] * m._12 + corners[i][1] * m._22 + m._32) * dsy;
            if (px < min_x) min_x = px;
            if (py < min_y) min_y = py;
            if (px > max_x) max_x = px;
            if (py > max_y) max_y = py;
        }
        LpFilterOutset outset = cs->filter.count > 0
            ? lp_filter_compute_outset(&cs->filter, scale)
            : LpFilterOutset{0, 0, 0, 0};
        int32_t fx0 = (int32_t)floor(min_x) - outset.left - 2;
        int32_t fy0 = (int32_t)floor(min_y) - outset.top - 2;
        int32_t fx1 = (int32_t)ceil(max_x) + outset.right + 2;
        int32_t fy1 = (int32_t)ceil(max_y) + outset.bottom + 2;
        int32_t fw = fx1 - fx0, fh = fy1 - fy0;
        if (wic && fw > 0 && fh > 0 && fw <= 8192 && fh <= 8192) {
            IWICBitmap *fbmp = NULL;
            ID2D1RenderTarget *frt = NULL;
            ID2D1SolidColorBrush *fsolid = NULL;
            D2D1_RENDER_TARGET_PROPERTIES rtp = D2D1::RenderTargetProperties(
                D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
                dpi_x, dpi_y);
            if (SUCCEEDED(wic->CreateBitmap((UINT)fw, (UINT)fh, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &fbmp)) &&
                fbmp && SUCCEEDED(ctx->factory->CreateWicBitmapRenderTarget(fbmp, rtp, &frt)) && frt &&
                SUCCEEDED(frt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &fsolid)) && fsolid) {
                ID2D1RenderTarget *saved_rt = ctx->rt;
                ID2D1SolidColorBrush *saved_solid = p->solid;
                ID2D1Bitmap **saved_imgs = p->img_bitmaps;
                size_t saved_imgs_cap = p->img_bitmaps_cap;
                int32_t saved_ox = p->rt_off_x, saved_oy = p->rt_off_y;
                int saved_cd = p->clip_depth, saved_od = p->op_layer_depth;
                ctx->rt = frt;
                p->solid = fsolid;
                p->img_bitmaps = NULL;
                p->img_bitmaps_cap = 0;
                p->rt_off_x = saved_ox + fx0;
                p->rt_off_y = saved_oy + fy0;
                p->clip_depth = 0;
                p->op_layer_depth = 0;
                D2D1_MATRIX_3X2_F shifted_parent = mat_mul(parent_m, mat_translate(-(float)((double)fx0 / dsx), -(float)((double)fy0 / dsy)));
                frt->BeginDraw();
                frt->SetTransform(D2D1::IdentityMatrix());
                frt->Clear(D2D1::ColorF(0, 0, 0, 0));
                paint_node_inner(p, n, shifted_parent, false, D2D1::RectF(0, 0, (float)fw, (float)fh), true,
                                 bd_bytes, bd_pw, bd_ph, bd_px0, bd_py0, bd_dpi_x, bd_dpi_y,
                                 parent_3d, paint_children, false);
                HRESULT end_hr = frt->EndDraw();
                for (size_t i = 0; i < p->img_bitmaps_cap; i++) safe_release(p->img_bitmaps[i]);
                free(p->img_bitmaps);
                ctx->rt = saved_rt;
                p->solid = saved_solid;
                p->img_bitmaps = saved_imgs;
                p->img_bitmaps_cap = saved_imgs_cap;
                p->rt_off_x = saved_ox;
                p->rt_off_y = saved_oy;
                p->clip_depth = saved_cd;
                p->op_layer_depth = saved_od;
                if (SUCCEEDED(end_hr)) {
                    WICRect rfull = {0, 0, (INT)fw, (INT)fh};
                    IWICBitmapLock *lock = NULL;
                    if (SUCCEEDED(fbmp->Lock(&rfull, WICBitmapLockRead | WICBitmapLockWrite, &lock)) && lock) {
                        UINT stride = 0, bsz = 0;
                        BYTE *ptr = NULL;
                        if (SUCCEEDED(lock->GetStride(&stride)) && SUCCEEDED(lock->GetDataPointer(&bsz, &ptr)) && ptr) {
                            if (cs->filter.count > 0) {
                                lp_filter_apply_buffer(&cs->filter, ptr, (uint32_t)fw, (uint32_t)fh, stride,
                                                       LP_FILTER_FMT_BGRA8_PREMUL, scale, false);
                            }
                            bool blended = false;
                            if (cs->mix_blend_mode != LP_BLEND_NORMAL) {
                                blended = d2d_composite_blended_bitmap(p, ptr, (uint32_t)fw, (uint32_t)fh, stride,
                                                                       fx0, fy0, dpi_x, dpi_y, cs->opacity,
                                                                       cs->mix_blend_mode);
                            }
                            if (!blended) {
                                ID2D1Bitmap *out_bmp = NULL;
                                D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                                    D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), dpi_x, dpi_y);
                                if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU((UINT)fw, (UINT)fh), ptr, stride, bp, &out_bmp)) && out_bmp) {
                                    rt->SetTransform(D2D1::IdentityMatrix());
                                    D2D1_RECT_F dst_r = D2D1::RectF(
                                        (float)((double)fx0 / dsx), (float)((double)fy0 / dsy),
                                        (float)((double)(fx0 + fw) / dsx), (float)((double)(fy0 + fh) / dsy));
                                    rt->DrawBitmap(out_bmp, dst_r, cs->opacity, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
                                    out_bmp->Release();
                                }
                            }
                        }
                        lock->Release();
                    }
                }
                safe_release(fsolid);
                safe_release(frt);
                safe_release(fbmp);
                free(owned_bd);
                return;
            }
            safe_release(fsolid);
            safe_release(frt);
            safe_release(fbmp);
        }
    }

    if (!is_translation_only(m)) clip_valid = false;
    ctx->painted_nodes++;

    bool group_opacity = (!local_flat_pass && !bypass_filter && cs->opacity < 0.999f);
    ID2D1Layer *op_layer = NULL;
    rt->SetTransform(m);
    if (group_opacity) {
        rt->CreateLayer(NULL, &op_layer);
        if (op_layer) {
            rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), NULL, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE,
                                                D2D1::IdentityMatrix(), cs->opacity),
                          op_layer);
            p->op_layer_depth++;
        }
    }

    /* Default fallback control paint when unstyled (same as Linux) */
    LpwStyleBox fallback_box;
    const LpComputedStyle *paint_cs = cs;
    if ((n->kind == LP_LN_BUTTON || (n->kind == LP_LN_INPUT && !lp_layout_is_file_input(n))) && !cs->author_paint && cs->appearance != LP_APPEARANCE_NONE) {
        fallback_box.ptr = (LpComputedStyle *)malloc(sizeof(LpComputedStyle));
        if (fallback_box.ptr) {
            LpComputedStyle &fallback_cs = *fallback_box.ptr;
            bool ctrl_dark = (cs->color_scheme_flags != LP_COLOR_SCHEME_NORMAL)
                ? lp_style_used_color_scheme_is_dark(cs, ctx->vp.dark)
                : ctx->vp.dark;
            fallback_cs = *cs;
            fallback_cs.radii[0] = fallback_cs.radii[1] = fallback_cs.radii[2] = fallback_cs.radii[3] = lp_len_px(8.0f);
            if (n->kind == LP_LN_BUTTON) {
                fallback_cs.background_color = ctrl_dark ? 0xFF334155u : 0xFFE2E8F0u;
            } else {
                fallback_cs.background_color = ctrl_dark ? 0xFF1E293Bu : 0xFFFFFFFFu;
                fallback_cs.border_top = fallback_cs.border_right = fallback_cs.border_bottom = fallback_cs.border_left = 1.0f;
                fallback_cs.border_top_style = fallback_cs.border_right_style = fallback_cs.border_bottom_style =
                    fallback_cs.border_left_style = LP_BORDER_SOLID;
                LpColor bcol = ctrl_dark ? 0xFF475569u : 0xFFCBD5E1u;
                LpColor acc = 0;
                if (ctx->inter && ctx->inter->focus_id == n->id && lp_style_resolve_accent_color(cs, &acc)) bcol = acc;
                fallback_cs.border_top_color = fallback_cs.border_right_color = fallback_cs.border_bottom_color =
                    fallback_cs.border_left_color = bcol;
            }
            paint_cs = fallback_box.ptr;
        }
    }

    bool self_visible = cs->visible;
    float radii[4];
    resolve_corner_radii(paint_cs, w, box_h, radii);
    float cw = fmaxf_(0.0f, w - n->pad_left - n->pad_right);
    float ch = fmaxf_(0.0f, box_h - n->pad_top - n->pad_bottom);

    LpwNativeViewInfo nv_info;
    memset(&nv_info, 0, sizeof(nv_info));
    const char *nv_type = lp_element_attr(paint_element(n), "viewType");
    bool nv_mounted = n->native_mounted && nv_type && *nv_type && lpw_lookup_native_view(nv_type, &nv_info);

    ID2D1PathGeometry *cp_geo = NULL;
    ID2D1Layer *cp_layer = NULL;
    bool cp_empty = false;
    bool cp_pushed_entry = false;
    bool cp_pushed_overflow = false;
    if (paint_cs->clip_path.active) {
        cp_geo = geo_clip_path(p, n, paint_cs, box_h, radii, &cp_empty);
        if (!cp_empty && cp_geo) {
            rt->SetTransform(m);
            push_geo_layer(p, cp_geo, &cp_layer);
            if (cp_layer) {
                if (p->clip_depth < 64) {
                    D2DClipEntry &ce = p->clip_stack[p->clip_depth++];
                    ce.is_geo = true; ce.m = m; ce.rect = D2D1::InfiniteRect(); ce.geo = cp_geo; ce.layer = cp_layer;
                    cp_pushed_entry = true;
                } else {
                    p->op_layer_depth++;
                    cp_pushed_overflow = true;
                }
            }
        }
    }

    if (!cp_empty) {
    if (self_visible) {
        paint_outer_shadows(p, paint_cs, w, box_h, radii);
        if (bd_bytes && bd_pw > 0 && bd_ph > 0) {
            ID2D1Bitmap *bd_bmp = NULL;
            D2D1_BITMAP_PROPERTIES bp = D2D1::BitmapProperties(
                D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), bd_dpi_x, bd_dpi_y);
            if (SUCCEEDED(rt->CreateBitmap(D2D1::SizeU(bd_pw, bd_ph), bd_bytes, bd_pw * 4u, bp, &bd_bmp)) && bd_bmp) {
                ID2D1PathGeometry *bd_geo = geo_rr(p, 0.0f, 0.0f, w, box_h, radii);
                ID2D1Layer *bd_layer = NULL;
                if (bd_geo && SUCCEEDED(rt->CreateLayer(NULL, &bd_layer)) && bd_layer) {
                    rt->SetTransform(m);
                    rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), bd_geo,
                                                        D2D1_ANTIALIAS_MODE_PER_PRIMITIVE), bd_layer);
                    double bdsx = (double)bd_dpi_x / 96.0, bdsy = (double)bd_dpi_y / 96.0;
                    rt->SetTransform(D2D1::IdentityMatrix());
                    D2D1_RECT_F bd_dst = D2D1::RectF(
                        (float)((double)(bd_px0 - p->rt_off_x) / bdsx),
                        (float)((double)(bd_py0 - p->rt_off_y) / bdsy),
                        (float)((double)(bd_px0 - p->rt_off_x + (int32_t)bd_pw) / bdsx),
                        (float)((double)(bd_py0 - p->rt_off_y + (int32_t)bd_ph) / bdsy));
                    rt->DrawBitmap(bd_bmp, bd_dst, 1.0f, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
                    rt->PopLayer();
                    rt->SetTransform(m);
                    bd_layer->Release();
                }
                safe_release(bd_geo);
                bd_bmp->Release();
            }
        }
        const bool canvas_source = (p->canvas.suppress_html_background && n == p->canvas.positioning_box) ||
            (p->canvas.suppress_body_background && n == lp_native_frame_find(ctx->frame, -3));
        if (!canvas_source) {
            if (lp_bg_needs_custom_render(&paint_cs->bg)) {
                d2d_paint_custom_background(p, n, paint_cs, m, w, box_h, radii);
            } else {
                paint_background(p, paint_cs, w, box_h, radii);
            }
        }
        if (n->record) {
            const char *raw_img = lp_element_attr(paint_element(n), "src");
            if (raw_img && *raw_img && w > 0.5f && box_h > 0.5f) {
                bool apply_exif = (cs->image_orientation != LP_IO_NONE);
                size_t slot = lpw_acquire_img_entry(ctx->exe_dir, raw_img, !ctx->headless, apply_exif);
                LpwImgState ist = LPW_IMG_FAILED;
                UINT iw = 0, ih = 0;
                uint32_t fcnt = 0;
                ID2D1Bitmap *bmp = NULL;
                if (slot != (size_t)-1) {
                    AcquireSRWLockExclusive(&g_img_lock);
                    if (slot < g_img_count && g_img_entries[slot]) {
                        LpwImgEntry *e = g_img_entries[slot];
                        ist = e->state;
                        iw = e->w;
                        ih = e->h;
                        fcnt = e->frame_count;
                        if (ist == LPW_IMG_READY && iw > 0 && ih > 0) {
                            if (slot >= p->img_bitmaps_cap) {
                                size_t ncap = g_img_count + 8;
                                ID2D1Bitmap **grown = (ID2D1Bitmap **)realloc(p->img_bitmaps, ncap * sizeof(ID2D1Bitmap *));
                                if (grown) {
                                    for (size_t zi = p->img_bitmaps_cap; zi < ncap; zi++) grown[zi] = NULL;
                                    p->img_bitmaps = grown;
                                    p->img_bitmaps_cap = ncap;
                                }
                            }
                            bmp = (slot < p->img_bitmaps_cap) ? p->img_bitmaps[slot] : NULL;
                            if (!bmp && slot < p->img_bitmaps_cap) {
                                const uint8_t *px = lpw_img_select_frame(e, ctx->headless, ctx->now_ms);
                                if (px) {
                                    D2D1_BITMAP_PROPERTIES bprops = D2D1::BitmapProperties(
                                        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96.0f, 96.0f);
                                    rt->CreateBitmap(D2D1::SizeU(iw, ih), px, iw * 4u, &bprops, &bmp);
                                    p->img_bitmaps[slot] = bmp;
                                }
                            }
                        }
                    }
                    ReleaseSRWLockExclusive(&g_img_lock);
                }

                if (ist == LPW_IMG_READY && bmp && iw > 0 && ih > 0) {
                    if (fcnt > 1u) ctx->has_animated_images = true;
                    bool is_img_el = lp_element_attr(paint_element(n), "src") != NULL;
                    const char *fit_attr = lp_element_attr(paint_element(n), "fit");
                    float dst_x = is_img_el ? n->pad_left : 0.0f;
                    float dst_y = is_img_el ? n->pad_top  : 0.0f;
                    float dst_w = is_img_el ? cw          : w;
                    float dst_h = is_img_el ? ch          : box_h;
                    float img_sx = 0.0f, img_sy = 0.0f, ox = 0.0f, oy = 0.0f;
                    lp_img_object_fit_pos((int)cs->object_fit, cs->object_fit_set,
                                          cs->object_position.x.px, cs->object_position.x.pct, cs->object_position.from_right,
                                          cs->object_position.y.px, cs->object_position.y.pct, cs->object_position.from_bottom,
                                          fit_attr, is_img_el, (float)iw, (float)ih,
                                          dst_x, dst_y, dst_w, dst_h, &img_sx, &img_sy, &ox, &oy);
                    if (img_sx > 0.0f && img_sy > 0.0f) {
                        rt->SetTransform(m);
                        ID2D1Layer *rr_layer = NULL;
                        ID2D1PathGeometry *rr_geo = NULL;
                        bool aa_outer = false;
                        if (radii_zero(radii)) {
                            rt->PushAxisAlignedClip(D2D1::RectF(0.0f, 0.0f, w, box_h), D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
                            aa_outer = true;
                        } else {
                            rr_geo = geo_rr(p, 0.0f, 0.0f, w, box_h, radii);
                            if (rr_geo) push_geo_layer(p, rr_geo, &rr_layer);
                        }
                        if (is_img_el) {
                            rt->PushAxisAlignedClip(D2D1::RectF(dst_x, dst_y, dst_x + dst_w, dst_y + dst_h),
                                                    D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
                        }
                        D2D1_BITMAP_INTERPOLATION_MODE imode =
                            (cs->image_rendering == LP_IR_PIXELATED || cs->image_rendering == LP_IR_CRISP_EDGES)
                                ? D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR
                                : D2D1_BITMAP_INTERPOLATION_MODE_LINEAR;
                        rt->DrawBitmap(bmp,
                                       D2D1::RectF(ox, oy, ox + (float)iw * img_sx, oy + (float)ih * img_sy),
                                       1.0f, imode, NULL);
                        if (is_img_el) rt->PopAxisAlignedClip();
                        if (aa_outer) rt->PopAxisAlignedClip();
                        if (rr_layer) pop_layer(p, rr_layer);
                        safe_release(rr_geo);
                    }
                } else if (ist == LPW_IMG_FAILED) {
                    const char *alt = lp_element_attr(paint_element(n), "alt");
                    if (alt && *alt && cw > 1.0f && ch > 1.0f) {
                        LpColor alt_col = (cs->color & 0x00FFFFFFu) | 0xAA000000u;
                        paint_text(p, alt, cs, alt_col, n->pad_left, n->pad_top, cw, ch, true);
                    }
                }
            }
        }
        if (nv_mounted && nv_info.draw_d2d && cw > 0.0f && ch > 0.0f) {
            const LpElementValue *props = lp_element_native_properties(paint_element(n));
            rt->SetTransform(m);
            ID2D1Layer *nv_layer = NULL;
            ID2D1PathGeometry *nv_geo = NULL;
            bool nv_aa = false;
            if (radii_zero(radii)) {
                rt->PushAxisAlignedClip(D2D1::RectF(n->pad_left, n->pad_top, n->pad_left + cw, n->pad_top + ch),
                                        D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
                nv_aa = true;
            } else {
                nv_geo = geo_rr(p, 0.0f, 0.0f, w, box_h, radii);
                if (nv_geo) push_geo_layer(p, nv_geo, &nv_layer);
                rt->PushAxisAlignedClip(D2D1::RectF(n->pad_left, n->pad_top, n->pad_left + cw, n->pad_top + ch),
                                        D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            }
            D2D1_MATRIX_3X2_F nvm = mat_mul(mat_translate(n->pad_left, n->pad_top), m);
            rt->SetTransform(nvm);
            nv_info.draw_d2d(rt, cw, ch, props, nv_info.user_data);
            rt->SetTransform(m);
            rt->PopAxisAlignedClip();
            if (!nv_aa && nv_layer) pop_layer(p, nv_layer);
            safe_release(nv_geo);
        }
        paint_inset_shadows(p, paint_cs, w, box_h, radii);
        if (!d2d_paint_border_image(p, paint_cs, m, w, box_h)) {
            paint_borders(p, paint_cs, w, box_h, radii);
        }
        if (n->col_rule_count > 0) paint_column_rules(p, n, paint_cs);
    }

    if (!self_visible) {
        /* visibility: hidden skips own content while still traversing children */
    } else if (n->kind == LP_LN_TEXT) {
        paint_text_sel(p, n->display_text, cs, cs->color, n->pad_left, n->pad_top, cw, ch,
                       n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, false, n);
    } else if (n->kind == LP_LN_BUTTON) {
        if (n->display_text && *n->display_text && n->host_child_count == 0) {
            paint_text_sel(p, n->display_text, cs, cs->color, n->pad_left, n->pad_top, cw, ch,
                           n->paint_facts.text_wrap_width, n->paint_facts.effective_line_clamp, true, n);
        }
    } else if (n->kind == LP_LN_INPUT && n->host_child_count == 0) {
        bool native_edit_mounted = false;
        if (!ctx->headless && ctx->native_input_ids && ctx->native_input_count > 0 && n->id >= 0) {
            for (size_t ni = 0; ni < ctx->native_input_count; ni++) {
                if (ctx->native_input_ids[ni] == n->id) {
                    native_edit_mounted = true;
                    break;
                }
            }
        }
        if (!native_edit_mounted) {
        rt->PushAxisAlignedClip(D2D1::RectF(n->pad_left, n->pad_top, n->pad_left + cw, n->pad_top + ch),
                                D2D1_ANTIALIAS_MODE_ALIASED);
        const LpElementValue *input_el = paint_element(n);
        bool is_password_input = false;
        if (input_el && !n->multiline) {
            const LpElementValue *content = lp_element_value_at(input_el, 0);
            const LpElementValue *extras = lp_element_value_at(content, 5);
            const LpElementValue *itype_val = lp_element_value_at(extras, 0);
            uint32_t itype_tag = 0;
            if (itype_val && lp_element_value_tag(itype_val, &itype_tag) && itype_tag == 1u) {
                is_password_input = true;
            } else {
                const char *itype_attr = lp_element_attr(input_el, "type");
                if (itype_attr && !_stricmp(itype_attr, "password")) is_password_input = true;
            }
        }
        const char *raw_val = n->text ? n->text : "";
        size_t raw_val_len = strlen(raw_val);
        bool focused = ctx->inter && ctx->inter->focus_id == n->id;
        const char *preedit = (focused && ctx->ime_preedit && *ctx->ime_preedit) ? ctx->ime_preedit : NULL;
        size_t preedit_len = preedit ? strlen(preedit) : 0;

        size_t cur_off = raw_val_len, anc_off = raw_val_len;
        if (focused && ctx->edit_active && ctx->edit_node_id == n->id) {
            cur_off = ctx->edit_cursor <= raw_val_len ? ctx->edit_cursor : raw_val_len;
            anc_off = ctx->edit_anchor <= raw_val_len ? ctx->edit_anchor : raw_val_len;
        }
        size_t sel_lo = cur_off < anc_off ? cur_off : anc_off;
        size_t sel_hi = cur_off < anc_off ? anc_off : cur_off;

        auto utf8_cp_count = [](const char *s, size_t nbytes) -> size_t {
            size_t cps = 0;
            for (size_t i = 0; i < nbytes; i++) {
                if ((((unsigned char)s[i]) & 0xC0u) != 0x80u) cps++;
            }
            return cps;
        };
        auto alloc_bullets = [](size_t count) -> char * {
            char *buf = (char *)malloc(count * 3u + 1u);
            if (!buf) return NULL;
            for (size_t i = 0; i < count; i++) {
                buf[i * 3u + 0u] = (char)0xE2;
                buf[i * 3u + 1u] = (char)0x80;
                buf[i * 3u + 2u] = (char)0xA2;
            }
            buf[count * 3u] = '\0';
            return buf;
        };

        char *masked_val = NULL;
        char *masked_preedit = NULL;
        const char *val = raw_val;
        size_t val_len = raw_val_len;
        if (is_password_input) {
            size_t total_cps = utf8_cp_count(raw_val, raw_val_len);
            masked_val = alloc_bullets(total_cps);
            if (masked_val) {
                cur_off = utf8_cp_count(raw_val, cur_off) * 3u;
                anc_off = utf8_cp_count(raw_val, anc_off) * 3u;
                sel_lo = cur_off < anc_off ? cur_off : anc_off;
                sel_hi = cur_off < anc_off ? anc_off : cur_off;
                val = masked_val;
                val_len = total_cps * 3u;
            } else {
                val = "";
                val_len = 0;
                cur_off = anc_off = sel_lo = sel_hi = 0;
            }
            if (preedit) {
                size_t pcps = utf8_cp_count(preedit, preedit_len);
                masked_preedit = alloc_bullets(pcps);
                preedit = masked_preedit ? masked_preedit : "";
                preedit_len = masked_preedit ? (pcps * 3u) : 0;
            }
        }

        float lh = lp_measurer_line_height(ctx->measurer, cs);
        float cy = n->multiline ? n->pad_top : (n->pad_top + fmaxf_(0.0f, (ch - lh) * 0.5f));

        if (focused && ctx->show_caret && sel_lo < sel_hi && !preedit) {
            float x0 = 0.0f, x1 = 0.0f;
            if (sel_lo > 0) {
                char *p0 = (char *)malloc(sel_lo + 1);
                if (p0) {
                    memcpy(p0, val, sel_lo); p0[sel_lo] = '\0';
                    LpTextMetrics m0 = {0};
                    lp_measurer_measure(ctx->measurer, p0, cs, n->multiline ? cw : INFINITY, 0, &m0);
                    x0 = m0.width;
                    free(p0);
                }
            }
            char *p1 = (char *)malloc(sel_hi + 1);
            if (p1) {
                memcpy(p1, val, sel_hi); p1[sel_hi] = '\0';
                LpTextMetrics m1 = {0};
                lp_measurer_measure(ctx->measurer, p1, cs, n->multiline ? cw : INFINITY, 0, &m1);
                x1 = m1.width;
                free(p1);
            }
            if (x1 > x0) {
                LpColor sel_bg = 0x553B82F6u, sel_fg = 0;
                if (!lp_layout_selection_colors(n, &sel_bg, &sel_fg)) {
                    sel_bg = (cs->accent_color_mode == LP_COLOR_MODE_COLOR)
                                 ? ((cs->accent_color & 0x00FFFFFFu) | 0x55000000u)
                                 : 0x553B82F6u;
                }
                set_solid(p, sel_bg, 1.0f);
                rt->FillRectangle(D2D1::RectF(n->pad_left + x0, cy + 1.0f,
                                              n->pad_left + x1, cy + fmaxf_(10.0f, lh - 1.0f)),
                                  p->solid);
            }
        }

        char *composed = NULL;
        const char *draw_str = val;
        if (preedit) {
            composed = (char *)malloc(val_len - (sel_hi - sel_lo) + preedit_len + 1);
            if (composed) {
                memcpy(composed, val, sel_lo);
                memcpy(composed + sel_lo, preedit, preedit_len);
                memcpy(composed + sel_lo + preedit_len, val + sel_hi, val_len - sel_hi);
                composed[val_len - (sel_hi - sel_lo) + preedit_len] = '\0';
                draw_str = composed;
            }
        }

        if (*draw_str) {
            paint_text_sel(p, draw_str, cs, cs->color, n->pad_left, n->pad_top, cw, ch, 0.0f, 0, !n->multiline, n);
        } else if (lp_layout_placeholder_text(n)) {
            paint_input_placeholder(p,n,cw,ch);
        }

        if (focused && preedit && ctx->show_caret) {
            float px0 = 0.0f, px1 = 0.0f;
            if (sel_lo > 0) {
                char *b0 = (char *)malloc(sel_lo + 1);
                if (b0) {
                    memcpy(b0, val, sel_lo); b0[sel_lo] = '\0';
                    LpTextMetrics m0 = {0};
                    lp_measurer_measure(ctx->measurer, b0, cs, n->multiline ? cw : INFINITY, 0, &m0);
                    px0 = m0.width;
                    free(b0);
                }
            }
            char *b1 = (char *)malloc(sel_lo + preedit_len + 1);
            if (b1) {
                memcpy(b1, val, sel_lo);
                memcpy(b1 + sel_lo, preedit, preedit_len);
                b1[sel_lo + preedit_len] = '\0';
                LpTextMetrics m1 = {0};
                lp_measurer_measure(ctx->measurer, b1, cs, n->multiline ? cw : INFINITY, 0, &m1);
                px1 = m1.width;
                free(b1);
            }
            if (px1 > px0) {
                set_solid(p, cs->color, 0.85f);
                float uy = cy + fmaxf_(10.0f, lh - 1.5f);
                rt->DrawLine(D2D1::Point2F(n->pad_left + px0, uy),
                             D2D1::Point2F(n->pad_left + px1, uy), p->solid, 1.25f);
            }
        }

        if (focused && ctx->show_caret) {
            LpColor caret_col = lp_style_resolve_caret_color(cs);
            if (((caret_col >> 24) & 0xFFu) > 0u) {
                size_t caret_bytes = cur_off;
                const char *measure_src = val;
                if (preedit && composed) {
                    size_t p_byte = 0;
                    int chars = ctx->ime_preedit_cursor > 0 ? ctx->ime_preedit_cursor : 0;
                    while (chars > 0 && p_byte < preedit_len) {
                        p_byte++;
                        while (p_byte < preedit_len && ((unsigned char)preedit[p_byte] & 0xC0u) == 0x80u) p_byte++;
                        chars--;
                    }
                    caret_bytes = sel_lo + p_byte;
                    measure_src = composed;
                }
                LpTextMetrics tm = {0};
                if (caret_bytes > 0) {
                    char *prefix = (char *)malloc(caret_bytes + 1);
                    if (prefix) {
                        memcpy(prefix, measure_src, caret_bytes);
                        prefix[caret_bytes] = '\0';
                        lp_measurer_measure(ctx->measurer, prefix, cs, n->multiline ? cw : INFINITY, 0, &tm);
                        free(prefix);
                    }
                }
                float cx = fminf_(n->pad_left + cw - 1.5f, n->pad_left + tm.width + 1.0f);
                set_solid(p, caret_col, cs->caret_color_mode == LP_COLOR_MODE_COLOR ? 1.0f : 0.9f);
                rt->DrawLine(D2D1::Point2F(cx, cy + 2.0f), D2D1::Point2F(cx, cy + fmaxf_(10.0f, lh - 2.0f)), p->solid, 1.5f);
            }
        }
        free(composed);
        free(masked_preedit);
        free(masked_val);
        rt->PopAxisAlignedClip();
        }
        if (n->error_height > 0.0f && n->error_text && *n->error_text) {
            LpComputedStyle *es = (LpComputedStyle *)malloc(sizeof(LpComputedStyle));
            if (es) {
                lp_computed_style_init(es);
                float base_fs = (cs->font_size > 0.0f && isfinite(cs->font_size)) ? cs->font_size : 16.0f;
                es->font_size = base_fs * 0.8125f;
                es->font_weight = 400;
                es->line_height_kind = LP_LH_NUMBER;
                es->line_height = 1.3f;
                free(es->font_family);
                es->font_family = cs->font_family ? _strdup(cs->font_family) : NULL;
                paint_text(p, n->error_text, es, 0xFFDC2626u, 0.0f, box_h + 3.0f, w,
                           fmaxf_(0.0f, n->error_height - 3.0f), false);
                lp_computed_style_free(es);
                free(es);
            }
        }
    }

    if (self_visible && (n->svg_container || (lp_element_attr(paint_element(n), "svgKind") && strcmp(lp_element_attr(paint_element(n), "svgKind"), "svg") == 0))) {
        paint_svg(p, n, m, box_h);
        rt->SetTransform(m);
    }

    /* z-sorted host children with optional overflow clipping & scroll offset
     * (suppressed when a registered <native-view> is mounted) */
    if (paint_children && !nv_mounted && n->host_child_count > 0) {
        bool clips = node_clips(n);
        ID2D1Layer *clip_layer = NULL;
        ID2D1PathGeometry *clip_geo = NULL;
        bool aa_clip = false;
        bool pushed_clip_entry = false;
        bool pushed_overflow_depth = false;
        D2D1_RECT_F local_clip = D2D1::RectF(-FLT_MAX, -FLT_MAX, FLT_MAX, FLT_MAX);
        if (clips) {
            float ix = cs->border_left, iy = cs->border_top;
            float iw = fmaxf_(0.0f, w - cs->border_left - cs->border_right);
            float ih = fmaxf_(0.0f, box_h - cs->border_top - cs->border_bottom);
            float ir[4] = {fmaxf_(0.0f, radii[0] - ix), fmaxf_(0.0f, radii[1] - cs->border_right),
                           fmaxf_(0.0f, radii[2] - cs->border_right), fmaxf_(0.0f, radii[3] - ix)};
            const bool clip_x = lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE;
            const bool clip_y = lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE;
            local_clip = D2D1::RectF(clip_x ? ix : -FLT_MAX, clip_y ? iy : -FLT_MAX,
                clip_x ? ix + iw : FLT_MAX, clip_y ? iy + ih : FLT_MAX);
            rt->SetTransform(m);
            if (!clip_x || !clip_y || (radii_zero(ir) && is_translation_only(m))) {
                rt->PushAxisAlignedClip(local_clip, D2D1_ANTIALIAS_MODE_ALIASED);
                aa_clip = true;
                if (p->clip_depth < 64) {
                    D2DClipEntry &ce = p->clip_stack[p->clip_depth++];
                    ce.is_geo = false; ce.m = m; ce.rect = local_clip; ce.geo = NULL; ce.layer = NULL;
                    pushed_clip_entry = true;
                } else {
                    p->op_layer_depth++;
                    pushed_overflow_depth = true;
                }
            } else {
                clip_geo = geo_rr(p, ix, iy, iw, ih, ir);
                if (clip_geo) push_geo_layer(p, clip_geo, &clip_layer);
                if (clip_layer) {
                    if (p->clip_depth < 64) {
                        D2DClipEntry &ce = p->clip_stack[p->clip_depth++];
                        ce.is_geo = true; ce.m = m; ce.rect = local_clip; ce.geo = clip_geo; ce.layer = clip_layer;
                        pushed_clip_entry = true;
                    } else {
                        p->op_layer_depth++;
                        pushed_overflow_depth = true;
                    }
                }
            }
            if (clip_valid) {
                D2D1_RECT_F c = D2D1::RectF(local_clip.left + m._31, local_clip.top + m._32, local_clip.right + m._31,
                                            local_clip.bottom + m._32);
                clip_vp.left = fmaxf_(clip_vp.left, c.left);
                clip_vp.top = fmaxf_(clip_vp.top, c.top);
                clip_vp.right = fminf_(clip_vp.right, c.right);
                clip_vp.bottom = fminf_(clip_vp.bottom, c.bottom);
            }
        }
        D2D1_MATRIX_3X2_F child_m = m;
        LpMat4 child_p3d;
        const LpMat4 *child_p3d_ptr = NULL;
        bool child_clip_valid = clip_valid;
        if (cs->has_perspective) {
            float pox = lp_len_resolve(cs->perspective_origin_x, w);
            float poy = lp_len_resolve(cs->perspective_origin_y, h);
            if (isnan(pox)) pox = w * 0.5f;
            if (isnan(poy)) poy = h * 0.5f;
            lp_mat4_perspective_origin((double)cs->perspective, (double)pox, (double)poy, &child_p3d);
            if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
                LpMat4 sc;
                lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
                lp_mat4_mul(&child_p3d, &sc, &child_p3d);
            }
            child_p3d_ptr = &child_p3d;
            child_clip_valid = false;
        } else if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
            child_m = mat_mul(mat_translate(-n->scroll_offset_x, -n->scroll_offset_y), m);
        }
        for (size_t i = 0; i < n->host_child_count; i++) {
            const LpLayoutNode *c = n->host_children[i];
            if (node_invisible(c)) continue;
            /* Virtualized culling (translation-only chains; transformed, filtered, masked, or 3D children never culled) */
            if (child_clip_valid && c->style.transform.count == 0 && c->style.filter.count == 0 &&
                !c->style.mask.active && !c->style.clip_path.active && !c->style.has_perspective && !c->style.preserve_3d && !c->style.backface_hidden &&
                !c->style.isolation_isolate &&
                (lp_style_effective_contain(&c->style) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) == 0 &&
                c->style.mix_blend_mode == LP_BLEND_NORMAL &&
                !(c->visual.mask & LP_CSS_TRANSITION_TRANSFORM) && c->style.position != LP_POS_FIXED) {
                D2D1_RECT_F b;
                if (subtree_bounds(p, c, &b)) {
                    float sdx = 0.0f, sdy = 0.0f;
                    lp_styled_doc_sticky_offset(c, &sdx, &sdy);
                    D2D1_RECT_F vb = D2D1::RectF(b.left + c->x + sdx + child_m._31, b.top + c->y + sdy + child_m._32,
                                                 b.right + c->x + sdx + child_m._31, b.bottom + c->y + sdy + child_m._32);
                    if (rect_disjoint(vb, clip_vp)) {
                        ctx->culled_subtrees++;
                        continue;
                    }
                }
            }
            paint_node_inner(p, c, child_m, child_clip_valid, clip_vp, false,
                             NULL, 0, 0, 0, 0, 96.0f, 96.0f, child_p3d_ptr, true, false);
        }
        rt->SetTransform(m);
        if (pushed_clip_entry) p->clip_depth--;
        if (pushed_overflow_depth) p->op_layer_depth--;
        if (aa_clip) rt->PopAxisAlignedClip();
        if (clip_layer) pop_layer(p, clip_layer);
        safe_release(clip_geo);
    }

    rt->SetTransform(m);
    if (self_visible) {
        paint_scrollbars(p, n, w, box_h, radii);
        paint_outline(p, paint_cs, w, box_h, radii);
    }
    }
    if (cp_pushed_entry) p->clip_depth--;
    if (cp_pushed_overflow) p->op_layer_depth--;
    if (cp_layer) pop_layer(p, cp_layer);
    safe_release(cp_geo);
    if (op_layer) {
        p->op_layer_depth--;
        rt->PopLayer();
        op_layer->Release();
    }
    free(owned_bd);
}

bool lpw_render_scene(LpwPaintCtx *ctx, float width, float height) {
    if (!ctx || !ctx->rt || !ctx->frame || ctx->doc != lp_native_frame_document(ctx->frame) ||
        !isfinite(width) || !isfinite(height) || width < 0 || height < 0) return false;
    PaintMirrorScope mirror_scope(lp_native_frame_mirror(ctx->frame));
    ctx->painted_nodes = 0;
    ctx->culled_subtrees = 0;
    ctx->svg_shapes = 0;
    ctx->has_animated_images = false;
    ID2D1RenderTarget *rt = ctx->rt;
    Painter p;
    memset(&p, 0, sizeof(p));
    p.ctx = ctx;
    p.vw = width;
    p.vh = height;
    if (lp_native_frame_canvas(ctx->frame, &p.canvas) != LP_NATIVE_READY) return false;

    const LpStyledDocument *doc = ctx->doc;
    if (FAILED(rt->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 1), &p.solid)) || !p.solid) return false;
    ID2D1Bitmap *canvas_bitmap = NULL;
    ID2D1BitmapBrush *canvas_brush = NULL;
    const LpLayoutNode *source = p.canvas.source, *box = p.canvas.positioning_box;
    if (source && source->style.has_gradient && box && box->width > 0 && box->height > 0) {
        LpPreparedGradient *prepared = NULL;
        LpGradientRaster raster = {};
        LpValueStatus status = lp_gradient_prepare(source->style.precise_gradient, box->width, box->height, &prepared);
        float dpi_x = 96, dpi_y = 96; rt->GetDpi(&dpi_x,&dpi_y);
        const double scale = fmax(dpi_x,dpi_y)/96.;
        if (status == LP_VALUE_OK) status = lp_gradient_raster(prepared, scale, 0, 0, &raster);
        lp_gradient_prepared_free(prepared);
        HRESULT hr = E_FAIL;
        if (status == LP_VALUE_OK) {
            D2D1_BITMAP_PROPERTIES props = D2D1::BitmapProperties(D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96*(float)raster.scale,96*(float)raster.scale);
            hr = rt->CreateBitmap(D2D1::SizeU(raster.width,raster.height),raster.pixels,raster.stride,&props,&canvas_bitmap);
        }
        lp_gradient_raster_free(&raster);
        if (SUCCEEDED(hr)) {
            D2D1_BITMAP_BRUSH_PROPERTIES bp = D2D1::BitmapBrushProperties(D2D1_EXTEND_MODE_WRAP,D2D1_EXTEND_MODE_WRAP,D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
            D2D1_BRUSH_PROPERTIES brush_props = D2D1::BrushProperties(1,D2D1::Matrix3x2F::Translation(box->abs_x,box->abs_y));
            hr = rt->CreateBitmapBrush(canvas_bitmap,bp,brush_props,&canvas_brush);
        }
        if (FAILED(hr) || !canvas_brush) {
            safe_release(canvas_bitmap);
            p.solid->Release();
            safe_release(p.wic);
            return false;
        }
    }
    rt->SetTransform(D2D1::IdentityMatrix());
    rt->Clear(D2D1::ColorF(1,1,1,1));
    const D2D1_RECT_F canvas_rect = D2D1::RectF(0,0,width,height);
    if (source) {set_solid(&p,p.canvas.background_color,1);rt->FillRectangle(canvas_rect,p.solid);}
    if (canvas_brush) rt->FillRectangle(canvas_rect,canvas_brush);
    safe_release(canvas_brush); safe_release(canvas_bitmap);

    if (doc) {
        size_t cap = doc->node_count + 64;
        p.bounds = (D2D1_RECT_F *)malloc(sizeof(D2D1_RECT_F) * cap);
        p.bounds_state = (uint8_t *)calloc(cap, 1);
        p.bounds_cap = (p.bounds && p.bounds_state) ? cap : 0;
        D2D1_RECT_F vp_rect = D2D1::RectF(0, 0, width, height);
        if (ctx->has_dirty_rect) {
            D2D1_RECT_F dr = ctx->dirty_rect;
            vp_rect.left   = fmaxf_(vp_rect.left, dr.left);
            vp_rect.top    = fmaxf_(vp_rect.top, dr.top);
            vp_rect.right  = fminf_(vp_rect.right, dr.right);
            vp_rect.bottom = fminf_(vp_rect.bottom, dr.bottom);
        }
        if (vp_rect.right > vp_rect.left && vp_rect.bottom > vp_rect.top) {
            if (doc->root) paint_node(&p, doc->root, D2D1::IdentityMatrix(), true, vp_rect);
            for (size_t i = 0; i < doc->fixed_count; i++) {
                paint_node(&p, doc->fixed_layer[i], D2D1::IdentityMatrix(), true, vp_rect);
            }
        }
        /* Drag ghost on top */
        if (ctx->ghost_id >= 0) {
            const LpLayoutNode *g = lp_styled_doc_find_by_id(doc, ctx->ghost_id);
            if (g && !node_invisible(g)) {
                ID2D1Layer *gl = NULL;
                rt->SetTransform(D2D1::IdentityMatrix());
                rt->CreateLayer(NULL, &gl);
                if (gl) {
                    rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), NULL, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE,
                                                        D2D1::IdentityMatrix(), 0.72f),
                                  gl);
                    paint_node(&p, g, mat_translate(ctx->ghost_x - g->x, ctx->ghost_y - g->y), false, vp_rect);
                    rt->SetTransform(D2D1::IdentityMatrix());
                    rt->PopLayer();
                    gl->Release();
                }
            }
        }
        free(p.bounds);
        free(p.bounds_state);
    }
    for (size_t i = 0; i < p.img_bitmaps_cap; i++) {
        if (p.img_bitmaps[i]) p.img_bitmaps[i]->Release();
    }
    free(p.img_bitmaps);
    rt->SetTransform(D2D1::IdentityMatrix());
    p.solid->Release();
    safe_release(p.wic);
    return true;
}
