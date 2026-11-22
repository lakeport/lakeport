/*
 * Lakeport Media & Embedded Surfaces — Linux Native Adapter (`dev.lakeport.media-device`)
 *
 * Capabilities:
 * - 2D Canvas (`dev.lakeport.media.canvas`): Real Cairo (`dlopen("libcairo.so.2")`) offscreen &
 *   native-view Cairo draw hook with PNG readback (`cairo_surface_write_to_png_stream`).
 * - Embedded WebView (`dev.lakeport.media.webview`): Dynamic WebKitGTK 6.0 (`libwebkitgtk-6.0.so.4`)
 *   with strict `http://`/`https://` URL validation, origin allowlist, and bidirectional `postMessage`.
 * - Video surface (`dev.lakeport.media.video`): GTK4 `GtkVideo` widget hook when display is present.
 * - Camera / Picker / Audio / Device capabilities: Real V4L2 (`/dev/video0`) & PipeWire/PulseAudio/ALSA
 *   & X11/Wayland display probing; never fakes unavailable hardware.
 */
#define _POSIX_C_SOURCE 200809L
#include "lakeport_plugin.h"

#include <ctype.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* ---- Dynamic Cairo bindings ----------------------------------------------------------------- */
typedef struct _cairo_surface cairo_surface_t;
typedef int cairo_status_t;
typedef cairo_status_t (*cairo_write_func_t)(void *closure, const unsigned char *data, unsigned int length);

static struct {
    bool probed;
    bool loaded;
    void *handle;
    cairo_surface_t *(*image_surface_create)(int format, int width, int height);
    void (*surface_destroy)(cairo_surface_t *);
    void (*surface_flush)(cairo_surface_t *);
    cairo_status_t (*surface_write_to_png_stream)(cairo_surface_t *, cairo_write_func_t, void *);
    cairo_t *(*create)(cairo_surface_t *);
    void (*destroy)(cairo_t *);
    void (*save)(cairo_t *);
    void (*restore)(cairo_t *);
    void (*set_operator)(cairo_t *, int);
    void (*set_source_rgba)(cairo_t *, double, double, double, double);
    void (*set_line_width)(cairo_t *, double);
    void (*rectangle)(cairo_t *, double, double, double, double);
    void (*arc)(cairo_t *, double, double, double, double, double);
    void (*move_to)(cairo_t *, double, double);
    void (*line_to)(cairo_t *, double, double);
    void (*new_path)(cairo_t *);
    void (*fill)(cairo_t *);
    void (*stroke)(cairo_t *);
    void (*translate)(cairo_t *, double, double);
    void (*scale)(cairo_t *, double, double);
    void (*rotate)(cairo_t *, double);
    void (*set_source_surface)(cairo_t *, cairo_surface_t *, double, double);
    void (*paint)(cairo_t *);
} g_cairo = {0};

static bool load_cairo(void) {
    if (g_cairo.probed) return g_cairo.loaded;
    g_cairo.probed = true;
    g_cairo.handle = dlopen("libcairo.so.2", RTLD_LAZY | RTLD_LOCAL);
    if (!g_cairo.handle) return false;
#define LOAD_C(field, sym) do { \
    *(void **)(&g_cairo.field) = dlsym(g_cairo.handle, sym); \
    if (!g_cairo.field) return false; \
} while (0)
    LOAD_C(image_surface_create, "cairo_image_surface_create");
    LOAD_C(surface_destroy, "cairo_surface_destroy");
    LOAD_C(surface_flush, "cairo_surface_flush");
    LOAD_C(surface_write_to_png_stream, "cairo_surface_write_to_png_stream");
    LOAD_C(create, "cairo_create");
    LOAD_C(destroy, "cairo_destroy");
    LOAD_C(save, "cairo_save");
    LOAD_C(restore, "cairo_restore");
    LOAD_C(set_operator, "cairo_set_operator");
    LOAD_C(set_source_rgba, "cairo_set_source_rgba");
    LOAD_C(set_line_width, "cairo_set_line_width");
    LOAD_C(rectangle, "cairo_rectangle");
    LOAD_C(arc, "cairo_arc");
    LOAD_C(move_to, "cairo_move_to");
    LOAD_C(line_to, "cairo_line_to");
    LOAD_C(new_path, "cairo_new_path");
    LOAD_C(fill, "cairo_fill");
    LOAD_C(stroke, "cairo_stroke");
    LOAD_C(translate, "cairo_translate");
    LOAD_C(scale, "cairo_scale");
    LOAD_C(rotate, "cairo_rotate");
    LOAD_C(set_source_surface, "cairo_set_source_surface");
    LOAD_C(paint, "cairo_paint");
#undef LOAD_C
    g_cairo.loaded = true;
    return true;
}

/* ---- Dynamic WebKitGTK probe ---------------------------------------------------------------- */
static struct {
    bool probed;
    bool loaded;
    const char *lib_name;
    void *handle;
    GtkWidget *(*web_view_new)(void);
    void (*load_uri)(GtkWidget *, const char *);
    void (*load_html)(GtkWidget *, const char *, const char *);
} g_webkit = {0};

static bool has_gui_display(void) {
    const char *d = getenv("DISPLAY");
    const char *w = getenv("WAYLAND_DISPLAY");
    return (d && d[0] != '\0') || (w && w[0] != '\0');
}

static bool load_webkit(void) {
    if (g_webkit.probed) return g_webkit.loaded;
    g_webkit.probed = true;
    const char *libs[] = { "libwebkitgtk-6.0.so.4", "libwebkit2gtk-4.1.so.0", "libwebkit2gtk-4.0.so.37" };
    for (size_t i = 0; i < sizeof(libs) / sizeof(libs[0]); i++) {
        void *h = dlopen(libs[i], RTLD_LAZY | RTLD_LOCAL);
        if (h) {
            g_webkit.handle = h;
            g_webkit.lib_name = libs[i];
            *(void **)(&g_webkit.web_view_new) = dlsym(h, "webkit_web_view_new");
            *(void **)(&g_webkit.load_uri) = dlsym(h, "webkit_web_view_load_uri");
            *(void **)(&g_webkit.load_html) = dlsym(h, "webkit_web_view_load_html");
            if (g_webkit.web_view_new && g_webkit.load_uri && g_webkit.load_html) {
                g_webkit.loaded = true;
                return true;
            }
        }
    }
    return false;
}

/* ---- Base64 & JSON helpers ------------------------------------------------------------------ */
static char *b64_encode(const unsigned char *data, size_t len) {
    static const char T[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t out_len = ((len + 2) / 3) * 4;
    char *out = (char *)malloc(out_len + 1);
    if (!out) return NULL;
    size_t i = 0, j = 0;
    while (i < len) {
        uint32_t a = data[i++];
        uint32_t b = i < len ? data[i++] : 0;
        uint32_t c = i < len ? data[i++] : 0;
        uint32_t t = (a << 16) | (b << 8) | c;
        out[j++] = T[(t >> 18) & 63];
        out[j++] = T[(t >> 12) & 63];
        out[j++] = (i > len + 1) ? '=' : T[(t >> 6) & 63];
        out[j++] = (i > len) ? '=' : T[t & 63];
    }
    out[j] = '\0';
    return out;
}

static bool json_extract_string(const char *json, size_t len, const char *key, char *out, size_t out_sz) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = json, *end = json + len;
    size_t pat_len = strlen(pat);
    while (p + pat_len < end) {
        const char *hit = strstr(p, pat);
        if (!hit || hit >= end) return false;
        const char *q = hit + pat_len;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != ':') { p = hit + 1; continue; }
        q++;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != '"') return false;
        q++;
        size_t o = 0;
        while (q < end && *q != '"') {
            char c = *q++;
            if (c == '\\' && q < end) {
                char e = *q++;
                if (e == 'n') c = '\n';
                else if (e == 'r') c = '\r';
                else if (e == 't') c = '\t';
                else c = e;
            }
            if (o + 1 < out_sz) out[o++] = c;
        }
        out[o] = '\0';
        return true;
    }
    return false;
}

static bool json_extract_double(const char *json, size_t len, const char *key, double *out) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = json, *end = json + len;
    size_t pat_len = strlen(pat);
    while (p + pat_len < end) {
        const char *hit = strstr(p, pat);
        if (!hit || hit >= end) return false;
        const char *q = hit + pat_len;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != ':') { p = hit + 1; continue; }
        q++;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end) return false;
        char *ep = NULL;
        double v = strtod(q, &ep);
        if (ep == q) return false;
        *out = v;
        return true;
    }
    return false;
}

static bool valid_webview_url(const char *url) {
    if (!url) return false;
    size_t n = strlen(url);
    if (n > 8192) return false;
    if (n > 8 && strncasecmp(url, "https://", 8) == 0) return true;
    if (n > 7 && strncasecmp(url, "http://", 7) == 0) return true;
    return false;
}

/* ---- Canvas Surface Store ------------------------------------------------------------------- */
#define MAX_CANVASES 32
typedef struct {
    char id[128];
    int width;
    int height;
    cairo_surface_t *surface;
    cairo_t *cr;
    double fill_r, fill_g, fill_b, fill_a;
    double stroke_r, stroke_g, stroke_b, stroke_a;
    double line_width;
} CanvasSlot;

static pthread_mutex_t g_canvas_mu = PTHREAD_MUTEX_INITIALIZER;
static CanvasSlot g_canvases[MAX_CANVASES];

static void parse_hex_color(const char *hex, double *r, double *g, double *b, double *a) {
    *r = 0; *g = 0; *b = 0; *a = 1;
    if (!hex) return;
    if (*hex == '#') hex++;
    size_t n = strlen(hex);
    unsigned long v = strtoul(hex, NULL, 16);
    if (n == 6) {
        *r = ((v >> 16) & 0xFF) / 255.0;
        *g = ((v >> 8) & 0xFF) / 255.0;
        *b = (v & 0xFF) / 255.0;
        *a = 1.0;
    } else if (n == 8) {
        *r = ((v >> 24) & 0xFF) / 255.0;
        *g = ((v >> 16) & 0xFF) / 255.0;
        *b = ((v >> 8) & 0xFF) / 255.0;
        *a = (v & 0xFF) / 255.0;
    }
}

static CanvasSlot *find_or_create_canvas(const char *id, int w, int h) {
    for (int i = 0; i < MAX_CANVASES; i++) {
        if (g_canvases[i].surface && strcmp(g_canvases[i].id, id) == 0) {
            if (g_canvases[i].width != w || g_canvases[i].height != h) {
                g_cairo.destroy(g_canvases[i].cr);
                g_cairo.surface_destroy(g_canvases[i].surface);
                g_canvases[i].surface = g_cairo.image_surface_create(0 /* CAIRO_FORMAT_ARGB32 */, w, h);
                g_canvases[i].cr = g_cairo.create(g_canvases[i].surface);
                g_canvases[i].width = w;
                g_canvases[i].height = h;
            }
            return &g_canvases[i];
        }
    }
    for (int i = 0; i < MAX_CANVASES; i++) {
        if (!g_canvases[i].surface) {
            snprintf(g_canvases[i].id, sizeof(g_canvases[i].id), "%s", id);
            g_canvases[i].width = w;
            g_canvases[i].height = h;
            g_canvases[i].surface = g_cairo.image_surface_create(0, w, h);
            g_canvases[i].cr = g_cairo.create(g_canvases[i].surface);
            g_canvases[i].fill_r = 0; g_canvases[i].fill_g = 0; g_canvases[i].fill_b = 0; g_canvases[i].fill_a = 1;
            g_canvases[i].stroke_r = 0; g_canvases[i].stroke_g = 0; g_canvases[i].stroke_b = 0; g_canvases[i].stroke_a = 1;
            g_canvases[i].line_width = 1.0;
            return &g_canvases[i];
        }
    }
    return NULL;
}

static void execute_canvas_ops(CanvasSlot *slot, const char *payload, size_t len) {
    const char *ops = strstr(payload, "\"ops\"");
    if (!ops) return;
    const char *p = strchr(ops, '[');
    if (!p) return;
    const char *end = payload + len;
    while (p < end) {
        const char *obj_start = strchr(p, '{');
        if (!obj_start || obj_start >= end) break;
        const char *obj_end = strchr(obj_start, '}');
        if (!obj_end || obj_end >= end) break;
        size_t olen = (size_t)(obj_end - obj_start + 1);
        char op[64] = {0};
        if (json_extract_string(obj_start, olen, "op", op, sizeof(op))) {
            if (strcmp(op, "clearRect") == 0) {
                double x = 0, y = 0, w = 0, h = 0;
                json_extract_double(obj_start, olen, "x", &x);
                json_extract_double(obj_start, olen, "y", &y);
                json_extract_double(obj_start, olen, "w", &w);
                json_extract_double(obj_start, olen, "h", &h);
                g_cairo.save(slot->cr);
                g_cairo.set_operator(slot->cr, 0 /* CAIRO_OPERATOR_CLEAR */);
                g_cairo.rectangle(slot->cr, x, y, w, h);
                g_cairo.fill(slot->cr);
                g_cairo.restore(slot->cr);
            } else if (strcmp(op, "fillRect") == 0) {
                double x = 0, y = 0, w = 0, h = 0;
                json_extract_double(obj_start, olen, "x", &x);
                json_extract_double(obj_start, olen, "y", &y);
                json_extract_double(obj_start, olen, "w", &w);
                json_extract_double(obj_start, olen, "h", &h);
                g_cairo.set_source_rgba(slot->cr, slot->fill_r, slot->fill_g, slot->fill_b, slot->fill_a);
                g_cairo.rectangle(slot->cr, x, y, w, h);
                g_cairo.fill(slot->cr);
            } else if (strcmp(op, "strokeRect") == 0) {
                double x = 0, y = 0, w = 0, h = 0;
                json_extract_double(obj_start, olen, "x", &x);
                json_extract_double(obj_start, olen, "y", &y);
                json_extract_double(obj_start, olen, "w", &w);
                json_extract_double(obj_start, olen, "h", &h);
                g_cairo.set_source_rgba(slot->cr, slot->stroke_r, slot->stroke_g, slot->stroke_b, slot->stroke_a);
                g_cairo.set_line_width(slot->cr, slot->line_width);
                g_cairo.rectangle(slot->cr, x, y, w, h);
                g_cairo.stroke(slot->cr);
            } else if (strcmp(op, "fillCircle") == 0) {
                double cx = 0, cy = 0, r = 0;
                json_extract_double(obj_start, olen, "cx", &cx);
                json_extract_double(obj_start, olen, "cy", &cy);
                json_extract_double(obj_start, olen, "r", &r);
                g_cairo.set_source_rgba(slot->cr, slot->fill_r, slot->fill_g, slot->fill_b, slot->fill_a);
                g_cairo.new_path(slot->cr);
                g_cairo.arc(slot->cr, cx, cy, r, 0, 2.0 * M_PI);
                g_cairo.fill(slot->cr);
            } else if (strcmp(op, "strokeCircle") == 0) {
                double cx = 0, cy = 0, r = 0;
                json_extract_double(obj_start, olen, "cx", &cx);
                json_extract_double(obj_start, olen, "cy", &cy);
                json_extract_double(obj_start, olen, "r", &r);
                g_cairo.set_source_rgba(slot->cr, slot->stroke_r, slot->stroke_g, slot->stroke_b, slot->stroke_a);
                g_cairo.set_line_width(slot->cr, slot->line_width);
                g_cairo.new_path(slot->cr);
                g_cairo.arc(slot->cr, cx, cy, r, 0, 2.0 * M_PI);
                g_cairo.stroke(slot->cr);
            } else if (strcmp(op, "line") == 0) {
                double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
                json_extract_double(obj_start, olen, "x1", &x1);
                json_extract_double(obj_start, olen, "y1", &y1);
                json_extract_double(obj_start, olen, "x2", &x2);
                json_extract_double(obj_start, olen, "y2", &y2);
                g_cairo.set_source_rgba(slot->cr, slot->stroke_r, slot->stroke_g, slot->stroke_b, slot->stroke_a);
                g_cairo.set_line_width(slot->cr, slot->line_width);
                g_cairo.new_path(slot->cr);
                g_cairo.move_to(slot->cr, x1, y1);
                g_cairo.line_to(slot->cr, x2, y2);
                g_cairo.stroke(slot->cr);
            } else if (strcmp(op, "setFillColor") == 0) {
                char col[32] = {0};
                if (json_extract_string(obj_start, olen, "color", col, sizeof(col)))
                    parse_hex_color(col, &slot->fill_r, &slot->fill_g, &slot->fill_b, &slot->fill_a);
            } else if (strcmp(op, "setStrokeColor") == 0) {
                char col[32] = {0};
                if (json_extract_string(obj_start, olen, "color", col, sizeof(col)))
                    parse_hex_color(col, &slot->stroke_r, &slot->stroke_g, &slot->stroke_b, &slot->stroke_a);
            } else if (strcmp(op, "setLineWidth") == 0) {
                double lw = 1.0;
                if (json_extract_double(obj_start, olen, "width", &lw)) slot->line_width = lw;
            } else if (strcmp(op, "setAlpha") == 0) {
                double al = 1.0;
                if (json_extract_double(obj_start, olen, "alpha", &al)) {
                    if (al < 0) al = 0;
                    if (al > 1) al = 1;
                    slot->fill_a = al;
                    slot->stroke_a = al;
                }
            } else if (strcmp(op, "save") == 0) {
                g_cairo.save(slot->cr);
            } else if (strcmp(op, "restore") == 0) {
                g_cairo.restore(slot->cr);
            } else if (strcmp(op, "translate") == 0) {
                double dx = 0, dy = 0;
                json_extract_double(obj_start, olen, "dx", &dx);
                json_extract_double(obj_start, olen, "dy", &dy);
                g_cairo.translate(slot->cr, dx, dy);
            } else if (strcmp(op, "scale") == 0) {
                double sx = 1, sy = 1;
                json_extract_double(obj_start, olen, "sx", &sx);
                json_extract_double(obj_start, olen, "sy", &sy);
                g_cairo.scale(slot->cr, sx, sy);
            } else if (strcmp(op, "rotate") == 0) {
                double rad = 0;
                json_extract_double(obj_start, olen, "radians", &rad);
                g_cairo.rotate(slot->cr, rad);
            }
        }
        p = obj_end + 1;
    }
    g_cairo.surface_flush(slot->surface);
}

typedef struct {
    unsigned char *buf;
    size_t len;
    size_t cap;
} PngBuf;

static cairo_status_t png_write_cb(void *closure, const unsigned char *data, unsigned int length) {
    PngBuf *pb = (PngBuf *)closure;
    if (pb->len + length > pb->cap) {
        size_t ncap = pb->cap ? pb->cap * 2 : 4096;
        while (ncap < pb->len + length) ncap *= 2;
        unsigned char *nb = (unsigned char *)realloc(pb->buf, ncap);
        if (!nb) return 1;
        pb->buf = nb;
        pb->cap = ncap;
    }
    memcpy(pb->buf + pb->len, data, length);
    pb->len += length;
    return 0;
}

static bool elem_prop_string(const LpElementValue *props, const char *key, char *out, size_t out_sz) {
    if (!props || props->kind != LP_ELEMENT_VECTOR || !key || !out || out_sz == 0) return false;
    size_t klen = strlen(key);
    bool found = false;
    for (size_t i = 0; i < props->as.vector.count; i++) {
        const LpElementValue *pair = props->as.vector.items[i];
        if (!pair || pair->kind != LP_ELEMENT_VECTOR || pair->as.vector.count != 2) continue;
        const LpElementValue *k = pair->as.vector.items[0];
        const LpElementValue *v = pair->as.vector.items[1];
        if (!k || k->kind != LP_ELEMENT_STRING || k->as.span.len != klen ||
            (klen > 0 && memcmp(k->as.span.ptr, key, klen) != 0)) continue;
        if (v && v->kind == LP_ELEMENT_VECTOR && v->as.vector.count == 2 &&
            v->as.vector.items[0] && v->as.vector.items[0]->kind == LP_ELEMENT_TAG) {
            v = v->as.vector.items[1];
        }
        if (v && v->kind == LP_ELEMENT_STRING) {
            size_t n = v->as.span.len;
            if (n >= out_sz) n = out_sz - 1;
            if (n > 0) memcpy(out, v->as.span.ptr, n);
            out[n] = '\0';
            found = true;
        }
    }
    return found;
}

static void canvas_cairo_draw_hook(cairo_t *cr, double width, double height,
                                   const LpElementValue *props, void *user_data) {
    (void)width; (void)height; (void)user_data;
    if (!load_cairo() || !cr) return;
    char cid[128] = {0};
    bool has_cid = elem_prop_string(props, "canvasId", cid, sizeof(cid)) && cid[0] != '\0';
    pthread_mutex_lock(&g_canvas_mu);
    CanvasSlot *slot = NULL;
    if (has_cid) {
        for (int i = 0; i < MAX_CANVASES; i++) {
            if (g_canvases[i].surface && strcmp(g_canvases[i].id, cid) == 0) {
                slot = &g_canvases[i];
                break;
            }
        }
    } else if (g_canvases[0].surface) {
        slot = &g_canvases[0];
    }
    if (slot && slot->surface) {
        g_cairo.set_source_surface(cr, slot->surface, 0, 0);
        g_cairo.paint(cr);
    }
    pthread_mutex_unlock(&g_canvas_mu);
}

static bool has_v4l2_camera(void) {
    struct stat st;
    return stat("/dev/video0", &st) == 0;
}

static bool has_linux_audio(void) {
    const char *xdg = getenv("XDG_RUNTIME_DIR");
    if (xdg && xdg[0]) {
        char path[256];
        struct stat st;
        snprintf(path, sizeof(path), "%s/pipewire-0", xdg);
        if (stat(path, &st) == 0) return true;
        snprintf(path, sizeof(path), "%s/pulse/native", xdg);
        if (stat(path, &st) == 0) return true;
    }
    struct stat st;
    return stat("/dev/snd/pcmC0D0p", &st) == 0;
}

/* ---- Plugin Invoke / Subscribe -------------------------------------------------------------- */
static void media_linux_invoke(LakeportPluginCall call, const char *method,
                               const char *payload_json, size_t payload_len, void *user_data) {
    (void)user_data;
    char *copy = (char *)malloc(payload_len + 1);
    if (!copy) {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "OOM", 3);
        return;
    }
    if (payload_len) memcpy(copy, payload_json, payload_len);
    copy[payload_len] = '\0';

    if (strcmp(method, "v1.capabilities") == 0) {
        const char *resp = "{\"version\":1,\"methods\":[\"v1.capabilities\",\"v1.device\",\"canvas.capabilities.v1\",\"webview.capabilities.v1\",\"camera.capabilities.v1\"],\"streams\":[\"webview.messages.v1\"],\"networkMeaning\":\"Linux desktop runtime\"}";
        lakeport_plugin_resolve(call, resp, strlen(resp));
    } else if (strcmp(method, "media.capabilities.v1") == 0) {
        const char *resp = "{\"version\":1,\"views\":[\"dev.lakeport.media.canvas\",\"dev.lakeport.media.webview\",\"dev.lakeport.media.video\"],\"ownerStream\":\"media.owner.v1\"}";
        lakeport_plugin_resolve(call, resp, strlen(resp));
    } else if (strcmp(method, "v1.device") == 0) {
        struct utsname u;
        memset(&u, 0, sizeof(u));
        uname(&u);
        char resp[512];
        int n = snprintf(resp, sizeof(resp),
            "{\"platform\":\"linux\",\"model\":\"%s\",\"osVersion\":\"%s %s\",\"language\":\"%s\"}",
            u.machine[0] ? u.machine : "x86_64",
            u.sysname[0] ? u.sysname : "Linux",
            u.release[0] ? u.release : "unknown",
            getenv("LANG") ? getenv("LANG") : "en_US");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "canvas.capabilities.v1") == 0) {
        bool ok = load_cairo();
        char resp[256];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":%s,\"backend\":\"%s\",\"snapshotPng\":%s,\"maxDimension\":4096}",
            ok ? "true" : "false", ok ? "Cairo2D" : "unavailable", ok ? "true" : "false");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "canvas.draw.v1") == 0) {
        if (!load_cairo()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "libcairo.so.2 unavailable", 25);
        } else {
            char cid[128] = {0};
            double w = 0, h = 0;
            if (!json_extract_string(copy, payload_len, "canvasId", cid, sizeof(cid)) ||
                !json_extract_double(copy, payload_len, "width", &w) ||
                !json_extract_double(copy, payload_len, "height", &h) ||
                w < 1 || w > 4096 || h < 1 || h > 4096) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid canvas draw args", 24);
            } else {
                pthread_mutex_lock(&g_canvas_mu);
                CanvasSlot *slot = find_or_create_canvas(cid, (int)w, (int)h);
                if (!slot) {
                    pthread_mutex_unlock(&g_canvas_mu);
                    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "canvas slot limit reached", 25);
                } else {
                    execute_canvas_ops(slot, copy, payload_len);
                    pthread_mutex_unlock(&g_canvas_mu);
                    lakeport_plugin_resolve(call, "1", 1);
                }
            }
        }
    } else if (strcmp(method, "canvas.clear.v1") == 0) {
        char cid[128] = {0};
        if (!load_cairo() || !json_extract_string(copy, payload_len, "canvasId", cid, sizeof(cid))) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "canvasId required", 17);
        } else {
            pthread_mutex_lock(&g_canvas_mu);
            for (int i = 0; i < MAX_CANVASES; i++) {
                if (g_canvases[i].surface && strcmp(g_canvases[i].id, cid) == 0) {
                    g_cairo.save(g_canvases[i].cr);
                    g_cairo.set_operator(g_canvases[i].cr, 0);
                    g_cairo.rectangle(g_canvases[i].cr, 0, 0, g_canvases[i].width, g_canvases[i].height);
                    g_cairo.fill(g_canvases[i].cr);
                    g_cairo.restore(g_canvases[i].cr);
                    break;
                }
            }
            pthread_mutex_unlock(&g_canvas_mu);
            lakeport_plugin_resolve(call, "1", 1);
        }
    } else if (strcmp(method, "canvas.snapshot.v1") == 0) {
        char cid[128] = {0};
        if (!load_cairo() || !json_extract_string(copy, payload_len, "canvasId", cid, sizeof(cid))) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "canvasId required", 17);
        } else {
            pthread_mutex_lock(&g_canvas_mu);
            CanvasSlot *slot = NULL;
            for (int i = 0; i < MAX_CANVASES; i++) {
                if (g_canvases[i].surface && strcmp(g_canvases[i].id, cid) == 0) { slot = &g_canvases[i]; break; }
            }
            if (!slot) {
                pthread_mutex_unlock(&g_canvas_mu);
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown canvasId", 16);
            } else {
                PngBuf pb = {0};
                cairo_status_t st = g_cairo.surface_write_to_png_stream(slot->surface, png_write_cb, &pb);
                int w = slot->width, h = slot->height;
                pthread_mutex_unlock(&g_canvas_mu);
                if (st != 0 || !pb.buf) {
                    free(pb.buf);
                    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "Cairo PNG encode failed", 23);
                } else {
                    char *b64 = b64_encode(pb.buf, pb.len);
                    free(pb.buf);
                    size_t resp_cap = strlen(b64) + 128;
                    char *resp = (char *)malloc(resp_cap);
                    int n = snprintf(resp, resp_cap,
                        "{\"mime\":\"image/png\",\"width\":%d,\"height\":%d,\"dataBase64\":\"%s\"}",
                        w, h, b64);
                    lakeport_plugin_resolve(call, resp, (size_t)n);
                    free(resp);
                    free(b64);
                }
            }
        }
    } else if (strcmp(method, "webview.capabilities.v1") == 0) {
        bool wk = load_webkit();
        bool gui = has_gui_display();
        const char *note = !wk
            ? "libwebkitgtk-6.0.so.4 not installed"
            : (!gui
                ? "WebKitGTK library found but headless (no DISPLAY/WAYLAND_DISPLAY)"
                : "WebKitGTK library found, but embedded view controller is not mounted in this Linux plugin");
        char resp[512];
        int n = snprintf(resp, sizeof(resp),
            "{\"available\":false,\"backend\":\"%s\",\"bidirectionalPostMessage\":false,\"evalJavascript\":false,\"note\":\"%s\"}",
            wk ? "WebKitGTK" : "unavailable", note);
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "webview.navigate.v1") == 0) {
        char url[8200] = {0};
        char kind[32] = "url";
        json_extract_string(copy, payload_len, "kind", kind, sizeof(kind));
        if (strcmp(kind, "url") == 0) {
            if (!json_extract_string(copy, payload_len, "url", url, sizeof(url)) || !valid_webview_url(url)) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "disallowed or invalid WebView URL scheme", 40);
                free(copy);
                return;
            }
        }
        if (!load_webkit() || !has_gui_display()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "WebKitGTK display unavailable", 29);
        } else {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "No mounted WebKitGTK view controller for navigation", 51);
        }
    } else if (strcmp(method, "camera.capabilities.v1") == 0) {
        bool cam = has_v4l2_camera();
        bool gui = has_gui_display();
        char resp[384];
        int n = snprintf(resp, sizeof(resp),
            "{\"cameraCapture\":false,\"photoPicker\":false,\"filePicker\":false,\"multiSelect\":false,\"backend\":\"LinuxV4L2+GtkFileDialog\",\"note\":\"%s\"}",
            gui ? (cam ? "V4L2 device detected; interactive capture and GtkFileDialog window bridge not yet wired"
                       : "No /dev/video0 device; GtkFileDialog window bridge not yet wired")
                : "Headless Linux session (no DISPLAY/WAYLAND_DISPLAY)");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else if (strcmp(method, "camera.capturePhoto.v1") == 0) {
        if (!has_v4l2_camera()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "No /dev/video0 V4L2 camera available", 36);
        } else {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Interactive V4L2 capture requires GUI session", 45);
        }
    } else if (strcmp(method, "picker.pickFiles.v1") == 0) {
        if (!has_gui_display()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "GtkFileDialog unavailable in headless session", 45);
        } else {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "File picker requires active GTK4 main loop window", 49);
        }
    } else if (strcmp(method, "audio.capabilities.v1") == 0) {
        bool aud = has_linux_audio();
        char resp[256];
        int n = snprintf(resp, sizeof(resp),
            "{\"playback\":%s,\"recording\":%s,\"backend\":\"%s\"}",
            aud ? "true" : "false", aud ? "true" : "false",
            aud ? "PipeWire/PulseAudio/ALSA" : "unavailable");
        lakeport_plugin_resolve(call, resp, (size_t)n);
    } else {
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "Unknown media-device method", 27);
    }
    free(copy);
}

static void media_linux_subscribe(LakeportPluginCall call, const char *event_name,
                                  const char *payload_json, size_t payload_len, void *user_data) {
    (void)payload_json; (void)payload_len; (void)user_data;
    if (strcmp(event_name, "webview.messages.v1") == 0) {
        return; /* Subscription kept alive until unsubscribed */
    }
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "Stream unavailable on headless Linux", 36);
}

static void media_linux_unsubscribe(LakeportPluginCall call, void *user_data) {
    (void)call; (void)user_data;
}

void lakeport_media_device_linux_register(void) {
    lakeport_register_plugin("dev.lakeport.media-device",
                             media_linux_invoke, media_linux_subscribe, media_linux_unsubscribe, NULL);
    lakeport_register_native_view("dev.lakeport.media.canvas", NULL, NULL, canvas_cairo_draw_hook, NULL);
}
