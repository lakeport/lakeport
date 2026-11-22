/* Private implementation included once by lp_native_pure.c. */
#include "lp_filter_native.h"

static double lpf_clamp01(double v) {
    return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

static uint8_t lpf_round_u8(double v) {
    if (v <= 0.0) return 0;
    if (v >= 255.0) return 255;
    return (uint8_t)floor(v + 0.5);
}

static int lpf_blur_radius(double sigma) {
    if (!isfinite(sigma) || sigma <= 0.0) return 0;
    double r = ceil(3.5 * sigma);
    if (r > 512.0) r = 512.0;
    return (int)r;
}

void lp_svg_filter_def_free(LpSvgFilterDef *def) {
    if (!def) return;
    free(def->prims);
    free(def);
}

LpSvgFilterDef *lp_svg_filter_def_clone(const LpSvgFilterDef *src) {
    if (!src) return NULL;
    LpSvgFilterDef *dst = (LpSvgFilterDef *)calloc(1, sizeof(*dst));
    if (!dst) return NULL;
    *dst = *src;
    dst->prims = NULL;
    if (src->prims && src->prim_count > 0) {
        size_t n = src->prim_count > LP_SVG_FILTER_MAX_PRIMS ? LP_SVG_FILTER_MAX_PRIMS : src->prim_count;
        dst->prims = (LpSvgFilterPrim *)malloc(n * sizeof(LpSvgFilterPrim));
        if (!dst->prims) {
            free(dst);
            return NULL;
        }
        memcpy(dst->prims, src->prims, n * sizeof(LpSvgFilterPrim));
        dst->prim_count = (uint8_t)n;
    } else {
        dst->prim_count = 0;
    }
    return dst;
}

void lp_filter_list_init(LpFilterList *list) {
    if (!list) return;
    memset(list, 0, sizeof(*list));
}

void lp_filter_list_free(LpFilterList *list) {
    if (!list) return;
    uint8_t n = list->count > LP_FILTER_MAX_OPS ? LP_FILTER_MAX_OPS : list->count;
    for (uint8_t i = 0; i < n; i++) {
        if (list->ops[i].svg_def) {
            lp_svg_filter_def_free(list->ops[i].svg_def);
            list->ops[i].svg_def = NULL;
        }
    }
    memset(list, 0, sizeof(*list));
}

bool lp_filter_list_copy(const LpFilterList *src, LpFilterList *dst) {
    if (!dst) return false;
    LpFilterList tmp;
    lp_filter_list_init(&tmp);
    if (src) {
        tmp = *src;
        uint8_t n = src->count > LP_FILTER_MAX_OPS ? LP_FILTER_MAX_OPS : src->count;
        tmp.count = n;
        for (uint8_t i = 0; i < LP_FILTER_MAX_OPS; i++) tmp.ops[i].svg_def = NULL;
        for (uint8_t i = 0; i < n; i++) {
            if (src->ops[i].svg_def) {
                tmp.ops[i].svg_def = lp_svg_filter_def_clone(src->ops[i].svg_def);
                if (!tmp.ops[i].svg_def) {
                    lp_filter_list_free(&tmp);
                    return false;
                }
            }
        }
    }
    lp_filter_list_free(dst);
    *dst = tmp;
    return true;
}

LpFilterOutset lp_filter_compute_outset(const LpFilterList *list, double scale) {
    LpFilterOutset out = {0, 0, 0, 0};
    if (!list || list->count == 0 || !isfinite(scale) || scale <= 0.0 || scale > 8.0) {
        return out;
    }
    uint8_t n = list->count > LP_FILTER_MAX_OPS ? LP_FILTER_MAX_OPS : list->count;
    int32_t l = 0, t = 0, r = 0, b = 0;
    for (uint8_t i = 0; i < n; i++) {
        const LpFilterOp *op = &list->ops[i];
        if (op->kind == LP_FILTER_BLUR && isfinite(op->amount) && op->amount > 0.0f) {
            int32_t rad = (int32_t)lpf_blur_radius((double)op->amount * scale);
            l += rad; t += rad; r += rad; b += rad;
        } else if (op->kind == LP_FILTER_DROP_SHADOW) {
            double dx = isfinite(op->dx) ? (double)op->dx * scale : 0.0;
            double dy = isfinite(op->dy) ? (double)op->dy * scale : 0.0;
            double bl = (isfinite(op->blur) && op->blur > 0.0f) ? (double)op->blur * scale : 0.0;
            int32_t rad = (int32_t)lpf_blur_radius(bl);
            int32_t dl = (dx < 0.0 ? (int32_t)ceil(-dx) : 0) + rad;
            int32_t dr = (dx > 0.0 ? (int32_t)ceil(dx) : 0) + rad;
            int32_t dt = (dy < 0.0 ? (int32_t)ceil(-dy) : 0) + rad;
            int32_t db = (dy > 0.0 ? (int32_t)ceil(dy) : 0) + rad;
            if (dl > l) l = dl;
            if (dr > r) r = dr;
            if (dt > t) t = dt;
            if (db > b) b = db;
        } else if (op->kind == LP_FILTER_SVG_URL && op->svg_def && op->svg_def->resolved) {
            const LpSvgFilterDef *def = op->svg_def;
            double sx_u = (def->prim_units_bbox && def->box_w > 0.0f) ? (double)def->box_w : 1.0;
            double sy_u = (def->prim_units_bbox && def->box_h > 0.0f) ? (double)def->box_h : 1.0;
            int32_t sl = 0, st = 0, sr = 0, sb = 0;
            for (uint8_t pi = 0; pi < def->prim_count; pi++) {
                const LpSvgFilterPrim *pr = &def->prims[pi];
                if (pr->kind == LP_FE_GAUSSIAN_BLUR) {
                    int32_t rx = (int32_t)lpf_blur_radius((double)pr->std_x * sx_u * scale);
                    int32_t ry = (int32_t)lpf_blur_radius((double)pr->std_y * sy_u * scale);
                    sl += rx; sr += rx; st += ry; sb += ry;
                } else if (pr->kind == LP_FE_OFFSET) {
                    double dx = (double)pr->dx * sx_u * scale;
                    double dy = (double)pr->dy * sy_u * scale;
                    if (dx < 0.0) sl += (int32_t)ceil(-dx); else sr += (int32_t)ceil(dx);
                    if (dy < 0.0) st += (int32_t)ceil(-dy); else sb += (int32_t)ceil(dy);
                } else if (pr->kind == LP_FE_DROP_SHADOW) {
                    double dx = (double)pr->dx * sx_u * scale;
                    double dy = (double)pr->dy * sy_u * scale;
                    int32_t rx = (int32_t)lpf_blur_radius((double)pr->std_x * sx_u * scale);
                    int32_t ry = (int32_t)lpf_blur_radius((double)pr->std_y * sy_u * scale);
                    int32_t dl = (dx < 0.0 ? (int32_t)ceil(-dx) : 0) + rx;
                    int32_t dr = (dx > 0.0 ? (int32_t)ceil(dx) : 0) + rx;
                    int32_t dt = (dy < 0.0 ? (int32_t)ceil(-dy) : 0) + ry;
                    int32_t db = (dy > 0.0 ? (int32_t)ceil(dy) : 0) + ry;
                    if (dl > sl) sl = dl;
                    if (dr > sr) sr = dr;
                    if (dt > st) st = dt;
                    if (db > sb) sb = db;
                } else if (pr->kind == LP_FE_MORPHOLOGY && pr->morph_dilate) {
                    int32_t rx = (int32_t)ceil(fmax(0.0, (double)pr->morph_rx * sx_u * scale));
                    int32_t ry = (int32_t)ceil(fmax(0.0, (double)pr->morph_ry * sy_u * scale));
                    sl += rx; sr += rx; st += ry; sb += ry;
                }
            }
            l += sl; t += st; r += sr; b += sb;
        }
    }
    if (l > 512) l = 512;
    if (t > 512) t = 512;
    if (r > 512) r = 512;
    if (b > 512) b = 512;
    out.left = l; out.top = t; out.right = r; out.bottom = b;
    return out;
}

static bool lpf_build_gaussian_kernel(double sigma, int radius, double **out_kernel) {
    int klen = 2 * radius + 1;
    double *k = (double *)malloc((size_t)klen * sizeof(double));
    if (!k) return false;
    double sum = 0.0;
    double inv2s2 = 1.0 / (2.0 * sigma * sigma);
    for (int i = -radius; i <= radius; i++) {
        double v = exp(-(double)(i * i) * inv2s2);
        k[i + radius] = v;
        sum += v;
    }
    if (sum > 0.0) {
        for (int i = 0; i < klen; i++) k[i] /= sum;
    }
    *out_kernel = k;
    return true;
}

/* Separable 4-channel premultiplied Gaussian blur on float RGBA [0..1] buffer. */
static bool lpf_blur_rgba_f32(float *buf, uint32_t w, uint32_t h, double sigma, bool edge_clamp) {
    int rad = lpf_blur_radius(sigma);
    if (rad <= 0) return true;
    size_t npix = (size_t)w * (size_t)h;
    if ((double)npix * (double)(2 * rad + 1) * 2.0 > 256000000.0) {
        /* Cap radius on huge surfaces to stay bounded while preserving visual blur. */
        double max_k = 256000000.0 / (2.0 * (double)npix);
        int capped = (int)((max_k - 1.0) * 0.5);
        if (capped < 1) return true;
        rad = capped;
    }
    double *kernel = NULL;
    if (!lpf_build_gaussian_kernel(sigma, rad, &kernel)) return false;
    float *tmp = (float *)malloc(npix * 4u * sizeof(float));
    if (!tmp) { free(kernel); return false; }

    int iw = (int)w, ih = (int)h;
    /* Horizontal pass: buf -> tmp */
    for (int y = 0; y < ih; y++) {
        const float *row_in = buf + (size_t)y * (size_t)w * 4u;
        float *row_out = tmp + (size_t)y * (size_t)w * 4u;
        for (int x = 0; x < iw; x++) {
            double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
            for (int k = -rad; k <= rad; k++) {
                int sx = x + k;
                if (sx < 0) {
                    if (!edge_clamp) continue;
                    sx = 0;
                } else if (sx >= iw) {
                    if (!edge_clamp) continue;
                    sx = iw - 1;
                }
                double wt = kernel[k + rad];
                const float *p = row_in + (size_t)sx * 4u;
                c0 += wt * (double)p[0];
                c1 += wt * (double)p[1];
                c2 += wt * (double)p[2];
                c3 += wt * (double)p[3];
            }
            float *dst = row_out + (size_t)x * 4u;
            dst[0] = (float)c0; dst[1] = (float)c1; dst[2] = (float)c2; dst[3] = (float)c3;
        }
    }

    /* Vertical pass: tmp -> buf */
    for (int y = 0; y < ih; y++) {
        float *row_out = buf + (size_t)y * (size_t)w * 4u;
        for (int x = 0; x < iw; x++) {
            double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
            for (int k = -rad; k <= rad; k++) {
                int sy = y + k;
                if (sy < 0) {
                    if (!edge_clamp) continue;
                    sy = 0;
                } else if (sy >= ih) {
                    if (!edge_clamp) continue;
                    sy = ih - 1;
                }
                double wt = kernel[k + rad];
                const float *p = tmp + ((size_t)sy * (size_t)w + (size_t)x) * 4u;
                c0 += wt * (double)p[0];
                c1 += wt * (double)p[1];
                c2 += wt * (double)p[2];
                c3 += wt * (double)p[3];
            }
            float *dst = row_out + (size_t)x * 4u;
            dst[0] = (float)lpf_clamp01(c0);
            dst[1] = (float)lpf_clamp01(c1);
            dst[2] = (float)lpf_clamp01(c2);
            dst[3] = (float)lpf_clamp01(c3);
        }
    }

    free(tmp);
    free(kernel);
    return true;
}

/* Separable 1-channel Gaussian blur on float alpha buffer [0..1]. */
static bool lpf_blur_alpha_f32(float *buf, uint32_t w, uint32_t h, double sigma, bool edge_clamp) {
    int rad = lpf_blur_radius(sigma);
    if (rad <= 0) return true;
    size_t npix = (size_t)w * (size_t)h;
    if ((double)npix * (double)(2 * rad + 1) * 2.0 > 256000000.0) {
        double max_k = 256000000.0 / (2.0 * (double)npix);
        int capped = (int)((max_k - 1.0) * 0.5);
        if (capped < 1) return true;
        rad = capped;
    }
    double *kernel = NULL;
    if (!lpf_build_gaussian_kernel(sigma, rad, &kernel)) return false;
    float *tmp = (float *)malloc(npix * sizeof(float));
    if (!tmp) { free(kernel); return false; }

    int iw = (int)w, ih = (int)h;
    for (int y = 0; y < ih; y++) {
        const float *row_in = buf + (size_t)y * (size_t)w;
        float *row_out = tmp + (size_t)y * (size_t)w;
        for (int x = 0; x < iw; x++) {
            double v = 0.0;
            for (int k = -rad; k <= rad; k++) {
                int sx = x + k;
                if (sx < 0) { if (!edge_clamp) continue; sx = 0; }
                else if (sx >= iw) { if (!edge_clamp) continue; sx = iw - 1; }
                v += kernel[k + rad] * (double)row_in[sx];
            }
            row_out[x] = (float)v;
        }
    }
    for (int y = 0; y < ih; y++) {
        float *row_out = buf + (size_t)y * (size_t)w;
        for (int x = 0; x < iw; x++) {
            double v = 0.0;
            for (int k = -rad; k <= rad; k++) {
                int sy = y + k;
                if (sy < 0) { if (!edge_clamp) continue; sy = 0; }
                else if (sy >= ih) { if (!edge_clamp) continue; sy = ih - 1; }
                v += kernel[k + rad] * (double)tmp[(size_t)sy * (size_t)w + (size_t)x];
            }
            row_out[x] = (float)lpf_clamp01(v);
        }
    }

    free(tmp);
    free(kernel);
    return true;
}

static void lpf_apply_color_matrix(float *buf, size_t npix, const double m[9]) {
    for (size_t i = 0; i < npix; i++) {
        float *p = buf + i * 4u;
        double a = (double)p[3];
        if (a <= 1e-6) {
            p[0] = p[1] = p[2] = 0.0f;
            continue;
        }
        double inv_a = 1.0 / a;
        double r = lpf_clamp01((double)p[0] * inv_a);
        double g = lpf_clamp01((double)p[1] * inv_a);
        double b = lpf_clamp01((double)p[2] * inv_a);
        double nr = lpf_clamp01(m[0] * r + m[1] * g + m[2] * b);
        double ng = lpf_clamp01(m[3] * r + m[4] * g + m[5] * b);
        double nb = lpf_clamp01(m[6] * r + m[7] * g + m[8] * b);
        p[0] = (float)(nr * a);
        p[1] = (float)(ng * a);
        p[2] = (float)(nb * a);
    }
}

static void lpf_apply_linear_transfer(float *buf, size_t npix, double slope, double intercept) {
    for (size_t i = 0; i < npix; i++) {
        float *p = buf + i * 4u;
        double a = (double)p[3];
        if (a <= 1e-6) {
            p[0] = p[1] = p[2] = 0.0f;
            continue;
        }
        double inv_a = 1.0 / a;
        double r = lpf_clamp01(lpf_clamp01((double)p[0] * inv_a) * slope + intercept);
        double g = lpf_clamp01(lpf_clamp01((double)p[1] * inv_a) * slope + intercept);
        double b = lpf_clamp01(lpf_clamp01((double)p[2] * inv_a) * slope + intercept);
        p[0] = (float)(r * a);
        p[1] = (float)(g * a);
        p[2] = (float)(b * a);
    }
}

static bool lpf_apply_drop_shadow(float *buf, uint32_t w, uint32_t h,
                                  const LpFilterOp *op, double scale, bool edge_clamp) {
    size_t npix = (size_t)w * (size_t)h;
    float *alpha = (float *)calloc(npix, sizeof(float));
    if (!alpha) return false;

    double dx = isfinite(op->dx) ? (double)op->dx * scale : 0.0;
    double dy = isfinite(op->dy) ? (double)op->dy * scale : 0.0;
    double sigma = (isfinite(op->blur) && op->blur > 0.0f) ? (double)op->blur * scale : 0.0;

    /* Extract shifted source alpha with bilinear sampling for subpixel offsets. */
    int iw = (int)w, ih = (int)h;
    for (int y = 0; y < ih; y++) {
        double sy = (double)y - dy;
        int y0 = (int)floor(sy);
        double fy = sy - (double)y0;
        for (int x = 0; x < iw; x++) {
            double sx = (double)x - dx;
            int x0 = (int)floor(sx);
            double fx = sx - (double)x0;
            double v = 0.0;
            for (int oy = 0; oy <= 1; oy++) {
                double wy = oy ? fy : (1.0 - fy);
                if (wy == 0.0) continue;
                int py = y0 + oy;
                if (py < 0) { if (!edge_clamp) continue; py = 0; }
                else if (py >= ih) { if (!edge_clamp) continue; py = ih - 1; }
                for (int ox = 0; ox <= 1; ox++) {
                    double wx = ox ? fx : (1.0 - fx);
                    if (wx == 0.0) continue;
                    int px = x0 + ox;
                    if (px < 0) { if (!edge_clamp) continue; px = 0; }
                    else if (px >= iw) { if (!edge_clamp) continue; px = iw - 1; }
                    v += wx * wy * (double)buf[((size_t)py * (size_t)w + (size_t)px) * 4u + 3u];
                }
            }
            alpha[(size_t)y * (size_t)w + (size_t)x] = (float)v;
        }
    }

    if (sigma > 0.0) {
        if (!lpf_blur_alpha_f32(alpha, w, h, sigma, edge_clamp)) {
            free(alpha);
            return false;
        }
    }

    double sa_col = (double)((op->color >> 24) & 0xFFu) / 255.0;
    double sr_col = (double)((op->color >> 16) & 0xFFu) / 255.0;
    double sg_col = (double)((op->color >> 8) & 0xFFu) / 255.0;
    double sb_col = (double)(op->color & 0xFFu) / 255.0;

    /* Composite premultiplied source OVER premultiplied shadow. */
    for (size_t i = 0; i < npix; i++) {
        float *p = buf + i * 4u;
        double src_r = (double)p[0];
        double src_g = (double)p[1];
        double src_b = (double)p[2];
        double src_a = (double)p[3];
        double sh_a = (double)alpha[i] * sa_col;
        double inv_src = 1.0 - src_a;
        p[0] = (float)lpf_clamp01(src_r + sr_col * sh_a * inv_src);
        p[1] = (float)lpf_clamp01(src_g + sg_col * sh_a * inv_src);
        p[2] = (float)lpf_clamp01(src_b + sb_col * sh_a * inv_src);
        p[3] = (float)lpf_clamp01(src_a + sh_a * inv_src);
    }

    free(alpha);
    return true;
}

static double lpf_srgb_to_linear_ch(double c) {
    c = lpf_clamp01(c);
    if (c <= 0.04045) return c / 12.92;
    return pow((c + 0.055) / 1.055, 2.4);
}

static double lpf_linear_to_srgb_ch(double c) {
    c = lpf_clamp01(c);
    if (c <= 0.0031308) return c * 12.92;
    return 1.055 * pow(c, 1.0 / 2.4) - 0.055;
}

static void lpf_convert_buf_space(float *buf, size_t npix, bool from_linear, bool to_linear) {
    if (from_linear == to_linear) return;
    for (size_t i = 0; i < npix; i++) {
        float *p = buf + i * 4u;
        double a = (double)p[3];
        if (a <= 1e-6) {
            p[0] = p[1] = p[2] = 0.0f;
            continue;
        }
        double inv_a = 1.0 / a;
        double r = lpf_clamp01((double)p[0] * inv_a);
        double g = lpf_clamp01((double)p[1] * inv_a);
        double b = lpf_clamp01((double)p[2] * inv_a);
        if (to_linear) {
            r = lpf_srgb_to_linear_ch(r);
            g = lpf_srgb_to_linear_ch(g);
            b = lpf_srgb_to_linear_ch(b);
        } else {
            r = lpf_linear_to_srgb_ch(r);
            g = lpf_linear_to_srgb_ch(g);
            b = lpf_linear_to_srgb_ch(b);
        }
        p[0] = (float)(r * a);
        p[1] = (float)(g * a);
        p[2] = (float)(b * a);
    }
}

static int lpf_sample_coord_edge(int idx, int dim, LpSvgFeEdgeMode mode, bool *out_zero) {
    if (idx >= 0 && idx < dim) {
        *out_zero = false;
        return idx;
    }
    if (mode == LP_FE_EDGE_DUPLICATE) {
        *out_zero = false;
        return idx < 0 ? 0 : dim - 1;
    }
    if (mode == LP_FE_EDGE_WRAP) {
        *out_zero = false;
        int m = idx % dim;
        if (m < 0) m += dim;
        return m;
    }
    *out_zero = true;
    return 0;
}

/* Anisotropic separable 4-channel premultiplied Gaussian blur for SVG <feGaussianBlur>. */
static bool lpf_blur_rgba_xy_f32(float *buf, uint32_t w, uint32_t h,
                                 double sigma_x, double sigma_y,
                                 LpSvgFeEdgeMode edge_mode) {
    int rad_x = lpf_blur_radius(sigma_x);
    int rad_y = lpf_blur_radius(sigma_y);
    if (rad_x <= 0 && rad_y <= 0) return true;
    size_t npix = (size_t)w * (size_t)h;
    int max_rad = rad_x > rad_y ? rad_x : rad_y;
    if ((double)npix * (double)(2 * max_rad + 1) * 2.0 > 256000000.0) {
        double max_k = 256000000.0 / (2.0 * (double)npix);
        int capped = (int)((max_k - 1.0) * 0.5);
        if (capped < 1) return true;
        if (rad_x > capped) rad_x = capped;
        if (rad_y > capped) rad_y = capped;
    }
    float *tmp = (float *)malloc(npix * 4u * sizeof(float));
    if (!tmp) return false;
    int iw = (int)w, ih = (int)h;

    if (rad_x > 0) {
        double *kx = NULL;
        if (!lpf_build_gaussian_kernel(sigma_x, rad_x, &kx)) { free(tmp); return false; }
        for (int y = 0; y < ih; y++) {
            const float *row_in = buf + (size_t)y * (size_t)w * 4u;
            float *row_out = tmp + (size_t)y * (size_t)w * 4u;
            for (int x = 0; x < iw; x++) {
                double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
                for (int k = -rad_x; k <= rad_x; k++) {
                    bool z = false;
                    int sx = lpf_sample_coord_edge(x + k, iw, edge_mode, &z);
                    if (z) continue;
                    double wt = kx[k + rad_x];
                    const float *p = row_in + (size_t)sx * 4u;
                    c0 += wt * (double)p[0];
                    c1 += wt * (double)p[1];
                    c2 += wt * (double)p[2];
                    c3 += wt * (double)p[3];
                }
                float *dst = row_out + (size_t)x * 4u;
                dst[0] = (float)lpf_clamp01(c0);
                dst[1] = (float)lpf_clamp01(c1);
                dst[2] = (float)lpf_clamp01(c2);
                dst[3] = (float)lpf_clamp01(c3);
            }
        }
        free(kx);
    } else {
        memcpy(tmp, buf, npix * 4u * sizeof(float));
    }

    if (rad_y > 0) {
        double *ky = NULL;
        if (!lpf_build_gaussian_kernel(sigma_y, rad_y, &ky)) { free(tmp); return false; }
        for (int y = 0; y < ih; y++) {
            float *row_out = buf + (size_t)y * (size_t)w * 4u;
            for (int x = 0; x < iw; x++) {
                double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
                for (int k = -rad_y; k <= rad_y; k++) {
                    bool z = false;
                    int sy = lpf_sample_coord_edge(y + k, ih, edge_mode, &z);
                    if (z) continue;
                    double wt = ky[k + rad_y];
                    const float *p = tmp + ((size_t)sy * (size_t)w + (size_t)x) * 4u;
                    c0 += wt * (double)p[0];
                    c1 += wt * (double)p[1];
                    c2 += wt * (double)p[2];
                    c3 += wt * (double)p[3];
                }
                float *dst = row_out + (size_t)x * 4u;
                dst[0] = (float)lpf_clamp01(c0);
                dst[1] = (float)lpf_clamp01(c1);
                dst[2] = (float)lpf_clamp01(c2);
                dst[3] = (float)lpf_clamp01(c3);
            }
        }
        free(ky);
    } else {
        memcpy(buf, tmp, npix * 4u * sizeof(float));
    }

    free(tmp);
    return true;
}

static bool lpf_blur_alpha_xy_f32(float *buf, uint32_t w, uint32_t h,
                                  double sigma_x, double sigma_y, bool edge_clamp) {
    int rad_x = lpf_blur_radius(sigma_x);
    int rad_y = lpf_blur_radius(sigma_y);
    if (rad_x <= 0 && rad_y <= 0) return true;
    size_t npix = (size_t)w * (size_t)h;
    int max_rad = rad_x > rad_y ? rad_x : rad_y;
    if ((double)npix * (double)(2 * max_rad + 1) * 2.0 > 256000000.0) {
        double max_k = 256000000.0 / (2.0 * (double)npix);
        int capped = (int)((max_k - 1.0) * 0.5);
        if (capped < 1) return true;
        if (rad_x > capped) rad_x = capped;
        if (rad_y > capped) rad_y = capped;
    }
    float *tmp = (float *)malloc(npix * sizeof(float));
    if (!tmp) return false;
    int iw = (int)w, ih = (int)h;

    if (rad_x > 0) {
        double *kx = NULL;
        if (!lpf_build_gaussian_kernel(sigma_x, rad_x, &kx)) { free(tmp); return false; }
        for (int y = 0; y < ih; y++) {
            const float *row_in = buf + (size_t)y * (size_t)w;
            float *row_out = tmp + (size_t)y * (size_t)w;
            for (int x = 0; x < iw; x++) {
                double v = 0.0;
                for (int k = -rad_x; k <= rad_x; k++) {
                    int sx = x + k;
                    if (sx < 0) { if (!edge_clamp) continue; sx = 0; }
                    else if (sx >= iw) { if (!edge_clamp) continue; sx = iw - 1; }
                    v += kx[k + rad_x] * (double)row_in[sx];
                }
                row_out[x] = (float)lpf_clamp01(v);
            }
        }
        free(kx);
    } else {
        memcpy(tmp, buf, npix * sizeof(float));
    }

    if (rad_y > 0) {
        double *ky = NULL;
        if (!lpf_build_gaussian_kernel(sigma_y, rad_y, &ky)) { free(tmp); return false; }
        for (int y = 0; y < ih; y++) {
            float *row_out = buf + (size_t)y * (size_t)w;
            for (int x = 0; x < iw; x++) {
                double v = 0.0;
                for (int k = -rad_y; k <= rad_y; k++) {
                    int sy = y + k;
                    if (sy < 0) { if (!edge_clamp) continue; sy = 0; }
                    else if (sy >= ih) { if (!edge_clamp) continue; sy = ih - 1; }
                    v += ky[k + rad_y] * (double)tmp[(size_t)sy * (size_t)w + (size_t)x];
                }
                row_out[x] = (float)lpf_clamp01(v);
            }
        }
        free(ky);
    } else {
        memcpy(buf, tmp, npix * sizeof(float));
    }

    free(tmp);
    return true;
}

static double lpf_eval_transfer_func(const LpSvgFeTransferFunc *fn, double c) {
    c = lpf_clamp01(c);
    switch (fn->type) {
        case LP_FE_FUNC_IDENTITY:
            return c;
        case LP_FE_FUNC_TABLE: {
            if (fn->table_count == 0) return c;
            if (fn->table_count == 1) return lpf_clamp01((double)fn->table[0]);
            if (c >= 1.0) return lpf_clamp01((double)fn->table[fn->table_count - 1]);
            double pos = c * (double)(fn->table_count - 1);
            int k = (int)floor(pos);
            if (k < 0) k = 0;
            if (k >= (int)fn->table_count - 1) k = (int)fn->table_count - 2;
            double frac = pos - (double)k;
            double v = (double)fn->table[k] + frac * ((double)fn->table[k + 1] - (double)fn->table[k]);
            return lpf_clamp01(v);
        }
        case LP_FE_FUNC_DISCRETE: {
            if (fn->table_count == 0) return c;
            int k = (int)floor(c * (double)fn->table_count);
            if (k < 0) k = 0;
            if (k >= (int)fn->table_count) k = (int)fn->table_count - 1;
            return lpf_clamp01((double)fn->table[k]);
        }
        case LP_FE_FUNC_LINEAR:
            return lpf_clamp01((double)fn->slope * c + (double)fn->intercept);
        case LP_FE_FUNC_GAMMA:
            return lpf_clamp01((double)fn->amplitude * pow(c, (double)fn->exponent) + (double)fn->offset);
    }
    return c;
}

static double lpf_blend_channel(LpSvgFeBlendMode mode, double cb, double cs) {
    switch (mode) {
        case LP_FE_BLEND_NORMAL:      return cs;
        case LP_FE_BLEND_MULTIPLY:    return cb * cs;
        case LP_FE_BLEND_SCREEN:      return cb + cs - cb * cs;
        case LP_FE_BLEND_DARKEN:      return cb < cs ? cb : cs;
        case LP_FE_BLEND_LIGHTEN:     return cb > cs ? cb : cs;
        case LP_FE_BLEND_HARD_LIGHT:
            return cs <= 0.5 ? (2.0 * cs * cb) : (1.0 - 2.0 * (1.0 - cs) * (1.0 - cb));
        case LP_FE_BLEND_OVERLAY:
            return cb <= 0.5 ? (2.0 * cb * cs) : (1.0 - 2.0 * (1.0 - cb) * (1.0 - cs));
        case LP_FE_BLEND_COLOR_DODGE:
            if (cb <= 0.0) return 0.0;
            if (cs >= 1.0) return 1.0;
            return fmin(1.0, cb / (1.0 - cs));
        case LP_FE_BLEND_COLOR_BURN:
            if (cb >= 1.0) return 1.0;
            if (cs <= 0.0) return 0.0;
            return 1.0 - fmin(1.0, (1.0 - cb) / cs);
        case LP_FE_BLEND_SOFT_LIGHT:
            if (cs <= 0.5) {
                return cb - (1.0 - 2.0 * cs) * cb * (1.0 - cb);
            } else {
                double d = cb <= 0.25 ? (((16.0 * cb - 12.0) * cb + 4.0) * cb) : sqrt(cb);
                return cb + (2.0 * cs - 1.0) * (d - cb);
            }
        case LP_FE_BLEND_DIFFERENCE:  return fabs(cb - cs);
        case LP_FE_BLEND_EXCLUSION:   return cb + cs - 2.0 * cb * cs;
    }
    return cs;
}

typedef struct {
    char   name[LP_SVG_FILTER_NAME_CAP];
    float *data;
    bool   is_linear;
} LpfSvgSlot;

static int lpf_svg_resolve_input(const char *name, int last_idx,
                                 const LpfSvgSlot *slots, int slot_count) {
    if (!name || !name[0]) return last_idx;
    if (strcmp(name, "SourceGraphic") == 0) return 0;
    if (strcmp(name, "SourceAlpha") == 0) return 1;
    for (int i = slot_count - 1; i >= 2; i--) {
        if (slots[i].name[0] && strcmp(slots[i].name, name) == 0) return i;
    }
    return last_idx;
}

static bool lpf_svg_copy_in_space(const LpfSvgSlot *src, size_t npix,
                                  bool target_linear, float *dst) {
    memcpy(dst, src->data, npix * 4u * sizeof(float));
    if (src->is_linear != target_linear) {
        lpf_convert_buf_space(dst, npix, src->is_linear, target_linear);
    }
    return true;
}

static bool lpf_apply_svg_filter(float *buf, uint32_t w, uint32_t h,
                                 const LpSvgFilterDef *def,
                                 double scale, bool edge_clamp) {
    if (!def || !def->resolved || !def->prims || def->prim_count == 0) {
        return true; /* Unresolved url(#missing) or empty <filter> => identity */
    }
    size_t npix = (size_t)w * (size_t)h;
    size_t buf_bytes = npix * 4u * sizeof(float);
    uint8_t pcount = def->prim_count > LP_SVG_FILTER_MAX_PRIMS ? LP_SVG_FILTER_MAX_PRIMS : def->prim_count;

    LpfSvgSlot slots[LP_SVG_FILTER_MAX_PRIMS + 2];
    memset(slots, 0, sizeof(slots));
    int slot_count = 2;

    /* Slot 0: SourceGraphic (sRGB premul) */
    slots[0].data = (float *)malloc(buf_bytes);
    slots[1].data = (float *)malloc(buf_bytes);
    if (!slots[0].data || !slots[1].data) {
        free(slots[0].data);
        free(slots[1].data);
        return false;
    }
    memcpy(slots[0].data, buf, buf_bytes);
    slots[0].is_linear = false;
    for (size_t i = 0; i < npix; i++) {
        float *d = slots[1].data + i * 4u;
        d[0] = 0.0f; d[1] = 0.0f; d[2] = 0.0f;
        d[3] = buf[i * 4u + 3u];
    }
    slots[1].is_linear = false;

    double sx_u = (def->prim_units_bbox && def->box_w > 0.0f) ? (double)def->box_w : 1.0;
    double sy_u = (def->prim_units_bbox && def->box_h > 0.0f) ? (double)def->box_h : 1.0;
    int last_idx = 0;
    bool ok = true;

    for (uint8_t pi = 0; pi < pcount && ok; pi++) {
        const LpSvgFilterPrim *pr = &def->prims[pi];
        bool prim_linear = (pr->cif_mode == 1) ? false : ((pr->cif_mode == 2) ? true : def->linear_rgb);

        float *out = (float *)malloc(buf_bytes);
        if (!out) { ok = false; break; }
        bool out_linear = prim_linear;

        switch (pr->kind) {
            case LP_FE_NONE: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                memcpy(out, slots[s1].data, buf_bytes);
                out_linear = slots[s1].is_linear;
                break;
            }
            case LP_FE_GAUSSIAN_BLUR: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, out);
                double sig_x = (isfinite(pr->std_x) && pr->std_x > 0.0f) ? (double)pr->std_x * sx_u * scale : 0.0;
                double sig_y = (isfinite(pr->std_y) && pr->std_y > 0.0f) ? (double)pr->std_y * sy_u * scale : 0.0;
                LpSvgFeEdgeMode em = pr->edge_mode;
                if (edge_clamp && em == LP_FE_EDGE_NONE) em = LP_FE_EDGE_DUPLICATE;
                if (sig_x > 0.0 || sig_y > 0.0) {
                    ok = lpf_blur_rgba_xy_f32(out, w, h, sig_x, sig_y, em);
                }
                break;
            }
            case LP_FE_OFFSET: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                const float *src = slots[s1].data;
                out_linear = slots[s1].is_linear;
                double dx = isfinite(pr->dx) ? (double)pr->dx * sx_u * scale : 0.0;
                double dy = isfinite(pr->dy) ? (double)pr->dy * sy_u * scale : 0.0;
                int iw = (int)w, ih = (int)h;
                for (int y = 0; y < ih; y++) {
                    double sy = (double)y - dy;
                    int y0 = (int)floor(sy);
                    double fy = sy - (double)y0;
                    for (int x = 0; x < iw; x++) {
                        double sx = (double)x - dx;
                        int x0 = (int)floor(sx);
                        double fx = sx - (double)x0;
                        double c0 = 0.0, c1 = 0.0, c2 = 0.0, c3 = 0.0;
                        for (int oy = 0; oy <= 1; oy++) {
                            double wy = oy ? fy : (1.0 - fy);
                            if (wy == 0.0) continue;
                            int py = y0 + oy;
                            if (py < 0 || py >= ih) continue;
                            for (int ox = 0; ox <= 1; ox++) {
                                double wx = ox ? fx : (1.0 - fx);
                                if (wx == 0.0) continue;
                                int px = x0 + ox;
                                if (px < 0 || px >= iw) continue;
                                const float *sp = src + ((size_t)py * (size_t)w + (size_t)px) * 4u;
                                double wt = wx * wy;
                                c0 += wt * (double)sp[0];
                                c1 += wt * (double)sp[1];
                                c2 += wt * (double)sp[2];
                                c3 += wt * (double)sp[3];
                            }
                        }
                        float *dp = out + ((size_t)y * (size_t)w + (size_t)x) * 4u;
                        dp[0] = (float)lpf_clamp01(c0);
                        dp[1] = (float)lpf_clamp01(c1);
                        dp[2] = (float)lpf_clamp01(c2);
                        dp[3] = (float)lpf_clamp01(c3);
                    }
                }
                break;
            }
            case LP_FE_COLOR_MATRIX: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, out);
                const float *m = pr->matrix;
                for (size_t i = 0; i < npix; i++) {
                    float *p = out + i * 4u;
                    double a = (double)p[3];
                    double r = 0.0, g = 0.0, b = 0.0;
                    if (a > 1e-6) {
                        double inv_a = 1.0 / a;
                        r = lpf_clamp01((double)p[0] * inv_a);
                        g = lpf_clamp01((double)p[1] * inv_a);
                        b = lpf_clamp01((double)p[2] * inv_a);
                    }
                    double nr = lpf_clamp01(m[0]*r + m[1]*g + m[2]*b + m[3]*a + m[4]);
                    double ng = lpf_clamp01(m[5]*r + m[6]*g + m[7]*b + m[8]*a + m[9]);
                    double nb = lpf_clamp01(m[10]*r + m[11]*g + m[12]*b + m[13]*a + m[14]);
                    double na = lpf_clamp01(m[15]*r + m[16]*g + m[17]*b + m[18]*a + m[19]);
                    p[0] = (float)(nr * na);
                    p[1] = (float)(ng * na);
                    p[2] = (float)(nb * na);
                    p[3] = (float)na;
                }
                break;
            }
            case LP_FE_DROP_SHADOW: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, out);
                float *alpha = (float *)calloc(npix, sizeof(float));
                if (!alpha) { ok = false; break; }
                double dx = isfinite(pr->dx) ? (double)pr->dx * sx_u * scale : 0.0;
                double dy = isfinite(pr->dy) ? (double)pr->dy * sy_u * scale : 0.0;
                double sig_x = (isfinite(pr->std_x) && pr->std_x > 0.0f) ? (double)pr->std_x * sx_u * scale : 0.0;
                double sig_y = (isfinite(pr->std_y) && pr->std_y > 0.0f) ? (double)pr->std_y * sy_u * scale : 0.0;
                int iw = (int)w, ih = (int)h;
                for (int y = 0; y < ih; y++) {
                    double sy = (double)y - dy;
                    int y0 = (int)floor(sy);
                    double fy = sy - (double)y0;
                    for (int x = 0; x < iw; x++) {
                        double sx = (double)x - dx;
                        int x0 = (int)floor(sx);
                        double fx = sx - (double)x0;
                        double v = 0.0;
                        for (int oy = 0; oy <= 1; oy++) {
                            double wy = oy ? fy : (1.0 - fy);
                            if (wy == 0.0) continue;
                            int py = y0 + oy;
                            if (py < 0) { if (!edge_clamp) continue; py = 0; }
                            else if (py >= ih) { if (!edge_clamp) continue; py = ih - 1; }
                            for (int ox = 0; ox <= 1; ox++) {
                                double wx = ox ? fx : (1.0 - fx);
                                if (wx == 0.0) continue;
                                int px = x0 + ox;
                                if (px < 0) { if (!edge_clamp) continue; px = 0; }
                                else if (px >= iw) { if (!edge_clamp) continue; px = iw - 1; }
                                v += wx * wy * (double)out[((size_t)py * (size_t)w + (size_t)px) * 4u + 3u];
                            }
                        }
                        alpha[(size_t)y * (size_t)w + (size_t)x] = (float)v;
                    }
                }
                if (sig_x > 0.0 || sig_y > 0.0) {
                    ok = lpf_blur_alpha_xy_f32(alpha, w, h, sig_x, sig_y, edge_clamp);
                }
                if (ok) {
                    double fa = ((double)((pr->flood_color >> 24) & 0xFFu) / 255.0) * lpf_clamp01((double)pr->flood_opacity);
                    double fr = (double)((pr->flood_color >> 16) & 0xFFu) / 255.0;
                    double fg = (double)((pr->flood_color >> 8) & 0xFFu) / 255.0;
                    double fb = (double)(pr->flood_color & 0xFFu) / 255.0;
                    if (prim_linear) {
                        fr = lpf_srgb_to_linear_ch(fr);
                        fg = lpf_srgb_to_linear_ch(fg);
                        fb = lpf_srgb_to_linear_ch(fb);
                    }
                    for (size_t i = 0; i < npix; i++) {
                        float *p = out + i * 4u;
                        double src_a = (double)p[3];
                        double sh_a = (double)alpha[i] * fa;
                        double inv_src = 1.0 - src_a;
                        p[0] = (float)lpf_clamp01((double)p[0] + fr * sh_a * inv_src);
                        p[1] = (float)lpf_clamp01((double)p[1] + fg * sh_a * inv_src);
                        p[2] = (float)lpf_clamp01((double)p[2] + fb * sh_a * inv_src);
                        p[3] = (float)lpf_clamp01(src_a + sh_a * inv_src);
                    }
                }
                free(alpha);
                break;
            }
            case LP_FE_FLOOD: {
                double fa = ((double)((pr->flood_color >> 24) & 0xFFu) / 255.0) * lpf_clamp01((double)pr->flood_opacity);
                double fr = (double)((pr->flood_color >> 16) & 0xFFu) / 255.0;
                double fg = (double)((pr->flood_color >> 8) & 0xFFu) / 255.0;
                double fb = (double)(pr->flood_color & 0xFFu) / 255.0;
                if (prim_linear) {
                    fr = lpf_srgb_to_linear_ch(fr);
                    fg = lpf_srgb_to_linear_ch(fg);
                    fb = lpf_srgb_to_linear_ch(fb);
                }
                float pr0 = (float)(fr * fa), pr1 = (float)(fg * fa), pr2 = (float)(fb * fa), pr3 = (float)fa;
                for (size_t i = 0; i < npix; i++) {
                    float *p = out + i * 4u;
                    p[0] = pr0; p[1] = pr1; p[2] = pr2; p[3] = pr3;
                }
                break;
            }
            case LP_FE_COMPOSITE: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                int s2 = lpf_svg_resolve_input(pr->in2, last_idx, slots, slot_count);
                float *b1 = (float *)malloc(buf_bytes);
                float *b2 = (float *)malloc(buf_bytes);
                if (!b1 || !b2) { free(b1); free(b2); ok = false; break; }
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, b1);
                lpf_svg_copy_in_space(&slots[s2], npix, prim_linear, b2);
                for (size_t i = 0; i < npix; i++) {
                    const float *a1 = b1 + i * 4u;
                    const float *a2 = b2 + i * 4u;
                    float *dp = out + i * 4u;
                    double sa = (double)a1[3], da = (double)a2[3];
                    switch (pr->comp_op) {
                        case LP_FE_COMP_OVER:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] + (double)a2[c] * (1.0 - sa));
                            break;
                        case LP_FE_COMP_IN:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] * da);
                            break;
                        case LP_FE_COMP_OUT:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] * (1.0 - da));
                            break;
                        case LP_FE_COMP_ATOP:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] * da + (double)a2[c] * (1.0 - sa));
                            break;
                        case LP_FE_COMP_XOR:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] * (1.0 - da) + (double)a2[c] * (1.0 - sa));
                            break;
                        case LP_FE_COMP_LIGHTER:
                            for (int c = 0; c < 4; c++) dp[c] = (float)lpf_clamp01((double)a1[c] + (double)a2[c]);
                            break;
                        case LP_FE_COMP_ARITHMETIC:
                            for (int c = 0; c < 4; c++) {
                                double v = (double)pr->k1 * (double)a1[c] * (double)a2[c]
                                         + (double)pr->k2 * (double)a1[c]
                                         + (double)pr->k3 * (double)a2[c]
                                         + (double)pr->k4;
                                dp[c] = (float)lpf_clamp01(v);
                            }
                            break;
                    }
                }
                free(b1);
                free(b2);
                break;
            }
            case LP_FE_BLEND: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                int s2 = lpf_svg_resolve_input(pr->in2, last_idx, slots, slot_count);
                float *b1 = (float *)malloc(buf_bytes);
                float *b2 = (float *)malloc(buf_bytes);
                if (!b1 || !b2) { free(b1); free(b2); ok = false; break; }
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, b1);
                lpf_svg_copy_in_space(&slots[s2], npix, prim_linear, b2);
                for (size_t i = 0; i < npix; i++) {
                    const float *s = b1 + i * 4u;
                    const float *d = b2 + i * 4u;
                    float *dp = out + i * 4u;
                    double sa = (double)s[3], da = (double)d[3];
                    double ao = lpf_clamp01(sa + da - sa * da);
                    for (int c = 0; c < 3; c++) {
                        double cs = sa > 1e-6 ? lpf_clamp01((double)s[c] / sa) : 0.0;
                        double cb = da > 1e-6 ? lpf_clamp01((double)d[c] / da) : 0.0;
                        double bc = lpf_blend_channel(pr->blend_mode, cb, cs);
                        double co = (1.0 - da) * (double)s[c] + (1.0 - sa) * (double)d[c] + sa * da * bc;
                        dp[c] = (float)lpf_clamp01(co);
                    }
                    dp[3] = (float)ao;
                }
                free(b1);
                free(b2);
                break;
            }
            case LP_FE_MERGE: {
                memset(out, 0, buf_bytes);
                float *tmp_m = (float *)malloc(buf_bytes);
                if (!tmp_m) { ok = false; break; }
                uint8_t mc = pr->merge_count > LP_SVG_FILTER_MAX_MERGE ? LP_SVG_FILTER_MAX_MERGE : pr->merge_count;
                for (uint8_t mi = 0; mi < mc; mi++) {
                    int sm = lpf_svg_resolve_input(pr->merge_ins[mi], last_idx, slots, slot_count);
                    lpf_svg_copy_in_space(&slots[sm], npix, prim_linear, tmp_m);
                    for (size_t i = 0; i < npix; i++) {
                        const float *s = tmp_m + i * 4u;
                        float *d = out + i * 4u;
                        double inv_sa = 1.0 - (double)s[3];
                        d[0] = (float)lpf_clamp01((double)s[0] + (double)d[0] * inv_sa);
                        d[1] = (float)lpf_clamp01((double)s[1] + (double)d[1] * inv_sa);
                        d[2] = (float)lpf_clamp01((double)s[2] + (double)d[2] * inv_sa);
                        d[3] = (float)lpf_clamp01((double)s[3] + (double)d[3] * inv_sa);
                    }
                }
                free(tmp_m);
                break;
            }
            case LP_FE_COMPONENT_TRANSFER: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                lpf_svg_copy_in_space(&slots[s1], npix, prim_linear, out);
                for (size_t i = 0; i < npix; i++) {
                    float *p = out + i * 4u;
                    double a = (double)p[3];
                    double r = 0.0, g = 0.0, b = 0.0;
                    if (a > 1e-6) {
                        double inv_a = 1.0 / a;
                        r = lpf_clamp01((double)p[0] * inv_a);
                        g = lpf_clamp01((double)p[1] * inv_a);
                        b = lpf_clamp01((double)p[2] * inv_a);
                    }
                    double nr = lpf_eval_transfer_func(&pr->funcs[0], r);
                    double ng = lpf_eval_transfer_func(&pr->funcs[1], g);
                    double nb = lpf_eval_transfer_func(&pr->funcs[2], b);
                    double na = lpf_eval_transfer_func(&pr->funcs[3], a);
                    p[0] = (float)(nr * na);
                    p[1] = (float)(ng * na);
                    p[2] = (float)(nb * na);
                    p[3] = (float)na;
                }
                break;
            }
            case LP_FE_MORPHOLOGY: {
                int s1 = lpf_svg_resolve_input(pr->in1, last_idx, slots, slot_count);
                const float *src = slots[s1].data;
                out_linear = slots[s1].is_linear;
                int rx = isfinite(pr->morph_rx) && pr->morph_rx > 0.0f ? (int)floor((double)pr->morph_rx * sx_u * scale + 0.5) : 0;
                int ry = isfinite(pr->morph_ry) && pr->morph_ry > 0.0f ? (int)floor((double)pr->morph_ry * sy_u * scale + 0.5) : 0;
                if (rx > 64) rx = 64;
                if (ry > 64) ry = 64;
                if (rx == 0 && ry == 0) {
                    memcpy(out, src, buf_bytes);
                } else {
                    float *tmp_m = (float *)malloc(buf_bytes);
                    if (!tmp_m) { ok = false; break; }
                    int iw = (int)w, ih = (int)h;
                    bool dil = pr->morph_dilate;
                    /* Horizontal pass */
                    for (int y = 0; y < ih; y++) {
                        const float *rin = src + (size_t)y * (size_t)w * 4u;
                        float *rout = tmp_m + (size_t)y * (size_t)w * 4u;
                        for (int x = 0; x < iw; x++) {
                            float best[4];
                            best[0] = best[1] = best[2] = best[3] = dil ? 0.0f : 1.0f;
                            for (int k = -rx; k <= rx; k++) {
                                int sx = x + k;
                                float sp[4] = {0.0f, 0.0f, 0.0f, 0.0f};
                                if (sx >= 0 && sx < iw) {
                                    const float *p = rin + (size_t)sx * 4u;
                                    sp[0] = p[0]; sp[1] = p[1]; sp[2] = p[2]; sp[3] = p[3];
                                }
                                for (int c = 0; c < 4; c++) {
                                    if (dil ? (sp[c] > best[c]) : (sp[c] < best[c])) best[c] = sp[c];
                                }
                            }
                            float *dp = rout + (size_t)x * 4u;
                            dp[0] = best[0]; dp[1] = best[1]; dp[2] = best[2]; dp[3] = best[3];
                        }
                    }
                    /* Vertical pass */
                    for (int y = 0; y < ih; y++) {
                        float *rout = out + (size_t)y * (size_t)w * 4u;
                        for (int x = 0; x < iw; x++) {
                            float best[4];
                            best[0] = best[1] = best[2] = best[3] = dil ? 0.0f : 1.0f;
                            for (int k = -ry; k <= ry; k++) {
                                int sy = y + k;
                                float sp[4] = {0.0f, 0.0f, 0.0f, 0.0f};
                                if (sy >= 0 && sy < ih) {
                                    const float *p = tmp_m + ((size_t)sy * (size_t)w + (size_t)x) * 4u;
                                    sp[0] = p[0]; sp[1] = p[1]; sp[2] = p[2]; sp[3] = p[3];
                                }
                                for (int c = 0; c < 4; c++) {
                                    if (dil ? (sp[c] > best[c]) : (sp[c] < best[c])) best[c] = sp[c];
                                }
                            }
                            float *dp = rout + (size_t)x * 4u;
                            dp[0] = best[0]; dp[1] = best[1]; dp[2] = best[2]; dp[3] = best[3];
                        }
                    }
                    free(tmp_m);
                }
                break;
            }
        }

        if (!ok) {
            free(out);
            break;
        }
        int dst_slot = slot_count++;
        slots[dst_slot].data = out;
        slots[dst_slot].is_linear = out_linear;
        memcpy(slots[dst_slot].name, pr->result, LP_SVG_FILTER_NAME_CAP);
        slots[dst_slot].name[LP_SVG_FILTER_NAME_CAP - 1] = '\0';
        last_idx = dst_slot;
    }

    if (ok) {
        lpf_svg_copy_in_space(&slots[last_idx], npix, false, buf);
    }

    for (int i = 0; i < slot_count; i++) {
        free(slots[i].data);
    }
    return ok;
}

bool lp_filter_apply_buffer(const LpFilterList *list,
                            uint8_t *pixels,
                            uint32_t width,
                            uint32_t height,
                            uint32_t stride,
                            LpFilterPixelFormat format,
                            double scale,
                            bool edge_clamp) {
    if (!list || !pixels) return false;
    if (list->count == 0) return true;
    if (width == 0 || height == 0 || width > 8192u || height > 8192u) return false;
    if ((uint64_t)width * (uint64_t)height > 16u * 1024u * 1024u) return false;
    if (stride < width * 4u) return false;
    if (!isfinite(scale) || scale <= 0.0 || scale > 8.0) return false;

    size_t npix = (size_t)width * (size_t)height;
    float *buf = (float *)malloc(npix * 4u * sizeof(float));
    if (!buf) return false;

    bool is_bgra = (format == LP_FILTER_FMT_BGRA8_PREMUL);
    const double inv255 = 1.0 / 255.0;

    /* Unpack premultiplied 8-bit pixels -> premultiplied float RGBA [0..1]. */
    for (uint32_t y = 0; y < height; y++) {
        const uint8_t *row = pixels + (size_t)y * (size_t)stride;
        float *dst = buf + (size_t)y * (size_t)width * 4u;
        for (uint32_t x = 0; x < width; x++) {
            const uint8_t *s = row + (size_t)x * 4u;
            if (is_bgra) {
                dst[0] = (float)((double)s[2] * inv255);
                dst[1] = (float)((double)s[1] * inv255);
                dst[2] = (float)((double)s[0] * inv255);
                dst[3] = (float)((double)s[3] * inv255);
            } else {
                dst[0] = (float)((double)s[0] * inv255);
                dst[1] = (float)((double)s[1] * inv255);
                dst[2] = (float)((double)s[2] * inv255);
                dst[3] = (float)((double)s[3] * inv255);
            }
            dst += 4;
        }
    }

    uint8_t n = list->count > LP_FILTER_MAX_OPS ? LP_FILTER_MAX_OPS : list->count;
    bool ok = true;
    for (uint8_t i = 0; i < n && ok; i++) {
        const LpFilterOp *op = &list->ops[i];
        switch (op->kind) {
            case LP_FILTER_NONE:
                break;
            case LP_FILTER_BLUR: {
                double sigma = (isfinite(op->amount) && op->amount > 0.0f) ? (double)op->amount * scale : 0.0;
                if (sigma > 0.0) ok = lpf_blur_rgba_f32(buf, width, height, sigma, edge_clamp);
                break;
            }
            case LP_FILTER_BRIGHTNESS: {
                double a = (isfinite(op->amount) && op->amount >= 0.0f) ? (double)op->amount : 1.0;
                if (fabs(a - 1.0) > 1e-6) lpf_apply_linear_transfer(buf, npix, a, 0.0);
                break;
            }
            case LP_FILTER_CONTRAST: {
                double a = (isfinite(op->amount) && op->amount >= 0.0f) ? (double)op->amount : 1.0;
                if (fabs(a - 1.0) > 1e-6) lpf_apply_linear_transfer(buf, npix, a, 0.5 * (1.0 - a));
                break;
            }
            case LP_FILTER_INVERT: {
                double a = isfinite(op->amount) ? lpf_clamp01((double)op->amount) : 0.0;
                if (a > 1e-6) lpf_apply_linear_transfer(buf, npix, 1.0 - 2.0 * a, a);
                break;
            }
            case LP_FILTER_OPACITY: {
                double a = isfinite(op->amount) ? lpf_clamp01((double)op->amount) : 1.0;
                if (a < 1.0 - 1e-6) {
                    for (size_t k = 0; k < npix; k++) {
                        float *p = buf + k * 4u;
                        p[0] = (float)((double)p[0] * a);
                        p[1] = (float)((double)p[1] * a);
                        p[2] = (float)((double)p[2] * a);
                        p[3] = (float)((double)p[3] * a);
                    }
                }
                break;
            }
            case LP_FILTER_GRAYSCALE: {
                double a = isfinite(op->amount) ? lpf_clamp01((double)op->amount) : 0.0;
                if (a > 1e-6) {
                    double t = 1.0 - a;
                    double m[9] = {
                        0.2126 + 0.7874 * t, 0.7152 - 0.7152 * t, 0.0722 - 0.0722 * t,
                        0.2126 - 0.2126 * t, 0.7152 + 0.2848 * t, 0.0722 - 0.0722 * t,
                        0.2126 - 0.2126 * t, 0.7152 - 0.7152 * t, 0.0722 + 0.9278 * t
                    };
                    lpf_apply_color_matrix(buf, npix, m);
                }
                break;
            }
            case LP_FILTER_SEPIA: {
                double a = isfinite(op->amount) ? lpf_clamp01((double)op->amount) : 0.0;
                if (a > 1e-6) {
                    double t = 1.0 - a;
                    double m[9] = {
                        0.393 + 0.607 * t, 0.769 - 0.769 * t, 0.189 - 0.189 * t,
                        0.349 - 0.349 * t, 0.686 + 0.314 * t, 0.168 - 0.168 * t,
                        0.272 - 0.272 * t, 0.534 - 0.534 * t, 0.131 + 0.869 * t
                    };
                    lpf_apply_color_matrix(buf, npix, m);
                }
                break;
            }
            case LP_FILTER_SATURATE: {
                double s = (isfinite(op->amount) && op->amount >= 0.0f) ? (double)op->amount : 1.0;
                if (fabs(s - 1.0) > 1e-6) {
                    double m[9] = {
                        0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s,
                        0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s,
                        0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s
                    };
                    lpf_apply_color_matrix(buf, npix, m);
                }
                break;
            }
            case LP_FILTER_HUE_ROTATE: {
                double deg = isfinite(op->amount) ? (double)op->amount : 0.0;
                double rad = deg * (3.14159265358979323846 / 180.0);
                double c = cos(rad), sn = sin(rad);
                if (fabs(c - 1.0) > 1e-9 || fabs(sn) > 1e-9) {
                    double m[9] = {
                        0.213 + c * 0.787 - sn * 0.213, 0.715 - c * 0.715 - sn * 0.715, 0.072 - c * 0.072 + sn * 0.928,
                        0.213 - c * 0.213 + sn * 0.143, 0.715 + c * 0.285 + sn * 0.140, 0.072 - c * 0.072 - sn * 0.283,
                        0.213 - c * 0.213 - sn * 0.787, 0.715 - c * 0.715 + sn * 0.715, 0.072 + c * 0.928 + sn * 0.072
                    };
                    lpf_apply_color_matrix(buf, npix, m);
                }
                break;
            }
            case LP_FILTER_DROP_SHADOW:
                ok = lpf_apply_drop_shadow(buf, width, height, op, scale, edge_clamp);
                break;
            case LP_FILTER_SVG_URL:
                ok = lpf_apply_svg_filter(buf, width, height, op->svg_def, scale, edge_clamp);
                break;
        }
    }

    if (ok) {
        /* Pack premultiplied float RGBA -> premultiplied 8-bit pixels. */
        for (uint32_t y = 0; y < height; y++) {
            uint8_t *row = pixels + (size_t)y * (size_t)stride;
            const float *src = buf + (size_t)y * (size_t)width * 4u;
            for (uint32_t x = 0; x < width; x++) {
                uint8_t *d = row + (size_t)x * 4u;
                uint8_t a8 = lpf_round_u8((double)src[3] * 255.0);
                uint8_t r8 = lpf_round_u8((double)src[0] * 255.0);
                uint8_t g8 = lpf_round_u8((double)src[1] * 255.0);
                uint8_t b8 = lpf_round_u8((double)src[2] * 255.0);
                /* Clamp premultiplied channels to alpha for valid premul invariant. */
                if (r8 > a8) r8 = a8;
                if (g8 > a8) g8 = a8;
                if (b8 > a8) b8 = a8;
                if (is_bgra) {
                    d[0] = b8; d[1] = g8; d[2] = r8; d[3] = a8;
                } else {
                    d[0] = r8; d[1] = g8; d[2] = b8; d[3] = a8;
                }
                src += 4;
            }
        }
    }

    free(buf);
    return ok;
}
