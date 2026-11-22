/*
 * Lakeport Desktop (Windows) — `data-lp-svg` path parser + Direct2D geometry builder. See svg_d2d.h.
 */
#include "svg_d2d.h"
#include "lp_native_pure.h"

#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* ---- Tokenizer ------------------------------------------------------------------------------- */

static const char *skip_sep(const char *p) {
    while (*p && (isspace((unsigned char)*p) || *p == ',')) p++;
    return p;
}

/* SVG number: [+-]? (digits [. digits?] | . digits) ([eE][+-]?digits)? */
static bool scan_number(const char **pp, float *out) {
    const char *p = skip_sep(*pp);
    const char *s = p;
    if (*p == '+' || *p == '-') p++;
    bool digits = false;
    while (isdigit((unsigned char)*p)) { p++; digits = true; }
    if (*p == '.') {
        p++;
        while (isdigit((unsigned char)*p)) { p++; digits = true; }
    }
    if (!digits) return false;
    if (*p == 'e' || *p == 'E') {
        const char *q = p + 1;
        if (*q == '+' || *q == '-') q++;
        if (isdigit((unsigned char)*q)) {
            while (isdigit((unsigned char)*q)) q++;
            p = q;
        }
    }
    char buf[64];
    size_t n = (size_t)(p - s);
    if (n >= sizeof(buf)) n = sizeof(buf) - 1;
    memcpy(buf, s, n);
    buf[n] = '\0';
    *out = (float)strtod(buf, NULL);
    *pp = p;
    return true;
}

static bool scan_flag(const char **pp, bool *out) {
    const char *p = skip_sep(*pp);
    if (*p == '0' || *p == '1') {
        *out = (*p == '1');
        *pp = p + 1;
        return true;
    }
    return false;
}

static bool next_is_number(const char *p) {
    p = skip_sep(p);
    return *p == '+' || *p == '-' || *p == '.' || isdigit((unsigned char)*p);
}

/* ---- Viewbox & paint ------------------------------------------------------------------------- */

bool lpw_svg_parse_viewbox(const char *s, float vb[4]) {
    if (!s) return false;
    const char *p = s;
    for (int i = 0; i < 4; i++) {
        if (!scan_number(&p, &vb[i])) return false;
    }
    return vb[2] > 0.0f && vb[3] > 0.0f;
}

static LpColor pack(float a, int r, int g, int b) {
    if (a < 0.0f) a = 0.0f;
    if (a > 1.0f) a = 1.0f;
    unsigned ai = (unsigned)lroundf(a * 255.0f);
    auto cl = [](int v) { return (unsigned)(v < 0 ? 0 : (v > 255 ? 255 : v)); };
    return (LpColor)((ai << 24) | (cl(r) << 16) | (cl(g) << 8) | cl(b));
}

bool lpw_svg_parse_paint(const char *s, LpColor current, LpColor *out, bool *out_none) {
    *out_none = false;
    if (!s) return false;
    while (isspace((unsigned char)*s)) s++;
    char v[96];
    size_t n = 0;
    while (s[n] && n + 1 < sizeof(v)) {
        v[n] = (char)tolower((unsigned char)s[n]);
        n++;
    }
    v[n] = '\0';
    while (n > 0 && isspace((unsigned char)v[n - 1])) v[--n] = '\0';
    if (n == 0) return false;
    if (strcmp(v, "none") == 0) { *out_none = true; return true; }
    if (strcmp(v, "currentcolor") == 0) { *out = current; return true; }
    if (strcmp(v, "transparent") == 0) { *out = 0x00000000u; return true; }
    if (v[0] == '#') {
        unsigned vals[8];
        size_t hn = n - 1;
        for (size_t i = 0; i < hn && i < 8; i++) {
            char c = v[1 + i];
            if (c >= '0' && c <= '9') vals[i] = (unsigned)(c - '0');
            else if (c >= 'a' && c <= 'f') vals[i] = (unsigned)(c - 'a' + 10);
            else return false;
        }
        if (hn == 3 || hn == 4) {
            unsigned a = hn == 4 ? vals[3] * 17 : 255;
            *out = (a << 24) | ((vals[0] * 17) << 16) | ((vals[1] * 17) << 8) | (vals[2] * 17);
            return true;
        }
        if (hn == 6 || hn == 8) {
            unsigned a = hn == 8 ? (vals[6] << 4 | vals[7]) : 255;
            *out = (a << 24) | ((vals[0] << 4 | vals[1]) << 16) | ((vals[2] << 4 | vals[3]) << 8) | (vals[4] << 4 | vals[5]);
            return true;
        }
        return false;
    }
    if (strncmp(v, "rgb", 3) == 0) {
        const char *p = strchr(v, '(');
        if (!p) return false;
        p++;
        float c[4] = {0, 0, 0, 1};
        int cnt = 0;
        while (cnt < 4) {
            while (*p == ' ' || *p == ',' || *p == '/') p++;
            if (!*p || *p == ')') break;
            char *endp = NULL;
            float x = strtof(p, &endp);
            if (endp == p) return false;
            p = endp;
            if (*p == '%') {
                x = cnt < 3 ? x * 2.55f : x / 100.0f;
                p++;
            }
            c[cnt++] = x;
        }
        if (cnt < 3) return false;
        *out = pack(c[3], (int)lroundf(c[0]), (int)lroundf(c[1]), (int)lroundf(c[2]));
        return true;
    }
    static const struct { const char *name; LpColor c; } named[] = {
        {"black", 0xFF000000u}, {"white", 0xFFFFFFFFu}, {"red", 0xFFFF0000u}, {"green", 0xFF008000u},
        {"blue", 0xFF0000FFu}, {"yellow", 0xFFFFFF00u}, {"orange", 0xFFFFA500u}, {"purple", 0xFF800080u},
        {"gray", 0xFF808080u}, {"grey", 0xFF808080u}, {"silver", 0xFFC0C0C0u}, {"lime", 0xFF00FF00u},
        {"navy", 0xFF000080u}, {"teal", 0xFF008080u}, {"maroon", 0xFF800000u}, {"olive", 0xFF808000u},
        {"aqua", 0xFF00FFFFu}, {"cyan", 0xFF00FFFFu}, {"fuchsia", 0xFFFF00FFu}, {"magenta", 0xFFFF00FFu},
    };
    for (size_t i = 0; i < sizeof(named) / sizeof(named[0]); i++) {
        if (strcmp(v, named[i].name) == 0) { *out = named[i].c; return true; }
    }
    return lpcss_parse_color(s, current, out);
}

/* ---- Path builder ---------------------------------------------------------------------------- */

namespace {
struct PathBuilder {
    ID2D1GeometrySink *sink;
    bool filled;
    bool in_figure = false;
    float cx = 0, cy = 0;     /* current point */
    float sx = 0, sy = 0;     /* subpath start */
    float lcx = 0, lcy = 0;   /* last control point (for S/T) */
    char last_cmd = 0;

    void begin(float x, float y) {
        if (in_figure) sink->EndFigure(D2D1_FIGURE_END_OPEN);
        sink->BeginFigure(D2D1::Point2F(x, y), filled ? D2D1_FIGURE_BEGIN_FILLED : D2D1_FIGURE_BEGIN_HOLLOW);
        in_figure = true;
        cx = sx = x;
        cy = sy = y;
    }
    void ensure() {
        if (!in_figure) begin(cx, cy);
    }
    void line(float x, float y) {
        ensure();
        sink->AddLine(D2D1::Point2F(x, y));
        cx = x;
        cy = y;
    }
    void cubic(float x1, float y1, float x2, float y2, float x, float y) {
        ensure();
        sink->AddBezier(D2D1::BezierSegment(D2D1::Point2F(x1, y1), D2D1::Point2F(x2, y2), D2D1::Point2F(x, y)));
        lcx = x2;
        lcy = y2;
        cx = x;
        cy = y;
    }
    void quad(float x1, float y1, float x, float y) {
        ensure();
        sink->AddQuadraticBezier(D2D1::QuadraticBezierSegment(D2D1::Point2F(x1, y1), D2D1::Point2F(x, y)));
        lcx = x1;
        lcy = y1;
        cx = x;
        cy = y;
    }
    void arc(float rx, float ry, float rot, bool large, bool sweep, float x, float y) {
        ensure();
        if (fabsf(x - cx) < 1e-6f && fabsf(y - cy) < 1e-6f) return;
        rx = fabsf(rx);
        ry = fabsf(ry);
        if (rx < 1e-6f || ry < 1e-6f) {
            line(x, y);
            return;
        }
        /* SVG F.6.6: scale radii up when the end point is unreachable (D2D also does this, but do it
         * explicitly so the result does not depend on the rasterizer's out-of-range handling). */
        float phi = rot * 3.14159265358979f / 180.0f;
        float dx2 = (cx - x) * 0.5f, dy2 = (cy - y) * 0.5f;
        float x1p = cosf(phi) * dx2 + sinf(phi) * dy2;
        float y1p = -sinf(phi) * dx2 + cosf(phi) * dy2;
        float lam = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
        if (lam > 1.0f) {
            float s = sqrtf(lam);
            rx *= s;
            ry *= s;
        }
        D2D1_ARC_SEGMENT seg;
        seg.point = D2D1::Point2F(x, y);
        seg.size = D2D1::SizeF(rx, ry);
        seg.rotationAngle = rot;
        seg.sweepDirection = sweep ? D2D1_SWEEP_DIRECTION_CLOCKWISE : D2D1_SWEEP_DIRECTION_COUNTER_CLOCKWISE;
        seg.arcSize = large ? D2D1_ARC_SIZE_LARGE : D2D1_ARC_SIZE_SMALL;
        sink->AddArc(seg);
        cx = x;
        cy = y;
    }
    void close() {
        if (in_figure) {
            sink->EndFigure(D2D1_FIGURE_END_CLOSED);
            in_figure = false;
        }
        cx = sx;
        cy = sy;
    }
    void finish() {
        if (in_figure) sink->EndFigure(D2D1_FIGURE_END_OPEN);
        in_figure = false;
    }
};
} // namespace

ID2D1PathGeometry *lpw_svg_build_path_ex(ID2D1Factory *factory, const char *d, bool filled, D2D1_FILL_MODE fill_mode) {
    if (!factory || !d || !*d) return NULL;
    ID2D1PathGeometry *geo = NULL;
    if (FAILED(factory->CreatePathGeometry(&geo)) || !geo) return NULL;
    ID2D1GeometrySink *sink = NULL;
    if (FAILED(geo->Open(&sink)) || !sink) {
        geo->Release();
        return NULL;
    }
    sink->SetFillMode(fill_mode);
    PathBuilder pb{sink, filled};
    const char *p = d;
    char cmd = 0;
    bool ok = true;
    int segments = 0;
    while (ok) {
        p = skip_sep(p);
        if (!*p) break;
        if (isalpha((unsigned char)*p)) {
            cmd = *p++;
        } else if (!cmd) {
            ok = false;
            break;
        }
        bool rel = islower((unsigned char)cmd) != 0;
        char up = (char)toupper((unsigned char)cmd);
        float ox = rel ? pb.cx : 0.0f, oy = rel ? pb.cy : 0.0f;
        float a[7];
        switch (up) {
            case 'M':
                if (!scan_number(&p, &a[0]) || !scan_number(&p, &a[1])) { ok = false; break; }
                pb.begin(ox + a[0], oy + a[1]);
                pb.last_cmd = 'M';
                cmd = rel ? 'l' : 'L'; /* implicit lineto for following pairs */
                segments++;
                continue;
            case 'L':
                if (!scan_number(&p, &a[0]) || !scan_number(&p, &a[1])) { ok = false; break; }
                pb.line(ox + a[0], oy + a[1]);
                break;
            case 'H':
                if (!scan_number(&p, &a[0])) { ok = false; break; }
                pb.line(rel ? pb.cx + a[0] : a[0], pb.cy);
                break;
            case 'V':
                if (!scan_number(&p, &a[0])) { ok = false; break; }
                pb.line(pb.cx, rel ? pb.cy + a[0] : a[0]);
                break;
            case 'C':
                for (int i = 0; i < 6 && ok; i++) ok = scan_number(&p, &a[i]);
                if (!ok) break;
                pb.cubic(ox + a[0], oy + a[1], ox + a[2], oy + a[3], ox + a[4], oy + a[5]);
                break;
            case 'S': {
                for (int i = 0; i < 4 && ok; i++) ok = scan_number(&p, &a[i]);
                if (!ok) break;
                float x1 = pb.cx, y1 = pb.cy;
                if (pb.last_cmd == 'C' || pb.last_cmd == 'S') {
                    x1 = 2.0f * pb.cx - pb.lcx;
                    y1 = 2.0f * pb.cy - pb.lcy;
                }
                pb.cubic(x1, y1, ox + a[0], oy + a[1], ox + a[2], oy + a[3]);
                break;
            }
            case 'Q':
                for (int i = 0; i < 4 && ok; i++) ok = scan_number(&p, &a[i]);
                if (!ok) break;
                pb.quad(ox + a[0], oy + a[1], ox + a[2], oy + a[3]);
                break;
            case 'T': {
                for (int i = 0; i < 2 && ok; i++) ok = scan_number(&p, &a[i]);
                if (!ok) break;
                float x1 = pb.cx, y1 = pb.cy;
                if (pb.last_cmd == 'Q' || pb.last_cmd == 'T') {
                    x1 = 2.0f * pb.cx - pb.lcx;
                    y1 = 2.0f * pb.cy - pb.lcy;
                }
                pb.quad(x1, y1, ox + a[0], oy + a[1]);
                break;
            }
            case 'A': {
                bool large = false, sweep = false;
                ok = scan_number(&p, &a[0]) && scan_number(&p, &a[1]) && scan_number(&p, &a[2]) &&
                     scan_flag(&p, &large) && scan_flag(&p, &sweep) && scan_number(&p, &a[3]) &&
                     scan_number(&p, &a[4]);
                if (!ok) break;
                pb.arc(a[0], a[1], a[2], large, sweep, ox + a[3], oy + a[4]);
                break;
            }
            case 'Z':
                pb.close();
                pb.last_cmd = 'Z';
                segments++;
                cmd = 0;
                continue;
            default:
                ok = false;
                break;
        }
        if (!ok) break;
        pb.last_cmd = up;
        segments++;
        /* Implicit repetition: further numbers reuse `cmd`; otherwise the next token is a letter. */
        if (!next_is_number(p) && *skip_sep(p) && !isalpha((unsigned char)*skip_sep(p))) ok = false;
    }
    pb.finish();
    HRESULT hr = sink->Close();
    sink->Release();
    if (FAILED(hr) || segments == 0) {
        geo->Release();
        return NULL;
    }
    /* SVG error handling: render the path up to the first error (already emitted segments kept). */
    return geo;
}

ID2D1PathGeometry *lpw_svg_build_path(ID2D1Factory *factory, const char *d, bool filled) {
    return lpw_svg_build_path_ex(factory, d, filled, D2D1_FILL_MODE_WINDING);
}

ID2D1PathGeometry *lpw_svg_build_poly(ID2D1Factory *factory, const char *points, bool closed,
                                      bool filled, D2D1_FILL_MODE fill_mode) {
    if (!factory || !points || !*points) return NULL;
    float *xy = NULL;
    size_t npts = 0;
    if (!lp_svg_parse_points(points, &xy, &npts) || npts < 2) {
        free(xy);
        return NULL;
    }
    ID2D1PathGeometry *geo = NULL;
    if (FAILED(factory->CreatePathGeometry(&geo)) || !geo) {
        free(xy);
        return NULL;
    }
    ID2D1GeometrySink *sink = NULL;
    if (FAILED(geo->Open(&sink)) || !sink) {
        geo->Release();
        free(xy);
        return NULL;
    }
    sink->SetFillMode(fill_mode);
    sink->BeginFigure(D2D1::Point2F(xy[0], xy[1]), filled ? D2D1_FIGURE_BEGIN_FILLED : D2D1_FIGURE_BEGIN_HOLLOW);
    for (size_t i = 1; i < npts; i++) {
        sink->AddLine(D2D1::Point2F(xy[i * 2], xy[i * 2 + 1]));
    }
    sink->EndFigure(closed ? D2D1_FIGURE_END_CLOSED : D2D1_FIGURE_END_OPEN);
    free(xy);
    HRESULT hr = sink->Close();
    sink->Release();
    if (FAILED(hr)) {
        geo->Release();
        return NULL;
    }
    return geo;
}

ID2D1PathGeometry *lpw_svg_build_line(ID2D1Factory *factory, float x1, float y1, float x2, float y2) {
    if (!factory) return NULL;
    ID2D1PathGeometry *geo = NULL;
    if (FAILED(factory->CreatePathGeometry(&geo)) || !geo) return NULL;
    ID2D1GeometrySink *sink = NULL;
    if (FAILED(geo->Open(&sink)) || !sink) {
        geo->Release();
        return NULL;
    }
    sink->BeginFigure(D2D1::Point2F(x1, y1), D2D1_FIGURE_BEGIN_HOLLOW);
    sink->AddLine(D2D1::Point2F(x2, y2));
    sink->EndFigure(D2D1_FIGURE_END_OPEN);
    HRESULT hr = sink->Close();
    sink->Release();
    if (FAILED(hr)) {
        geo->Release();
        return NULL;
    }
    return geo;
}
