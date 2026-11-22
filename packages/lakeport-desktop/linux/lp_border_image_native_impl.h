#ifndef LP_BORDER_IMAGE_NATIVE_IMPL_H
#define LP_BORDER_IMAGE_NATIVE_IMPL_H

/* Pure-C11 CSS Backgrounds & Borders Level 3 §6 border-image implementation.
 * Included in lpcss_native.c right after lp_bg_blend_native_impl.h so
 * lp_gradient_prepare, lp_gradient_eval_srgb, lp_gradient_value_clone/free,
 * and lpm_clamp01 are available in the same translation unit. */

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "lp_border_image_native.h"

void lp_border_image_init(LpCssBorderImage *bi) {
    if (!bi) return;
    memset(bi, 0, sizeof(*bi));
    bi->source.kind = LP_MASK_IMG_NONE;
    for (int i = 0; i < 4; i++) {
        bi->slice[i].val = 100.0f;
        bi->slice[i].is_pct = true;
        bi->width[i].kind = LP_BIW_NUMBER;
        bi->width[i].val = 1.0f;
        bi->outset[i].kind = LP_BIO_NUMBER;
        bi->outset[i].val = 0.0f;
    }
    bi->slice_fill = false;
    bi->repeat_x = LP_BIR_STRETCH;
    bi->repeat_y = LP_BIR_STRETCH;
}

void lp_border_image_free(LpCssBorderImage *bi) {
    if (!bi) return;
    if (bi->source.gradient) {
        lp_gradient_value_free(bi->source.gradient);
        bi->source.gradient = NULL;
    }
    if (bi->source.url) {
        free(bi->source.url);
        bi->source.url = NULL;
    }
    lp_border_image_init(bi);
}

bool lp_border_image_copy(const LpCssBorderImage *src, LpCssBorderImage *dst) {
    if (!dst) return false;
    lp_border_image_init(dst);
    if (!src) return true;
    *dst = *src;
    dst->source.gradient = NULL;
    dst->source.url = NULL;
    if (src->source.kind == LP_MASK_IMG_GRADIENT && src->source.gradient) {
        dst->source.gradient = lp_gradient_value_clone(src->source.gradient);
        if (!dst->source.gradient) {
            lp_border_image_free(dst);
            return false;
        }
    } else if (src->source.kind == LP_MASK_IMG_URL && src->source.url) {
        size_t len = strlen(src->source.url);
        char *dup = (char *)malloc(len + 1);
        if (!dup) {
            lp_border_image_free(dst);
            return false;
        }
        memcpy(dup, src->source.url, len + 1);
        dst->source.url = dup;
    }
    return true;
}

bool lp_border_image_is_active(const LpCssBorderImage *bi) {
    if (!bi) return false;
    if (bi->source.kind == LP_MASK_IMG_GRADIENT && bi->source.gradient) return true;
    if (bi->source.kind == LP_MASK_IMG_URL && bi->source.url && bi->source.url[0]) return true;
    return false;
}

void lp_border_image_resolved_outsets(const LpCssBorderImage *bi,
                                      double bt, double br, double bb, double bl,
                                      double out_trbl[4]) {
    if (!out_trbl) return;
    out_trbl[0] = out_trbl[1] = out_trbl[2] = out_trbl[3] = 0.0;
    if (!lp_border_image_is_active(bi)) return;
    double bw[4] = {
        bt > 0.0 ? bt : 0.0,
        br > 0.0 ? br : 0.0,
        bb > 0.0 ? bb : 0.0,
        bl > 0.0 ? bl : 0.0
    };
    for (int i = 0; i < 4; i++) {
        double v = (double)bi->outset[i].val;
        if (!(v > 0.0) || !isfinite(v)) {
            out_trbl[i] = 0.0;
        } else if (bi->outset[i].kind == LP_BIO_LENGTH) {
            out_trbl[i] = v;
        } else {
            out_trbl[i] = v * bw[i];
        }
    }
}

double lp_border_image_max_outset(const LpCssBorderImage *bi,
                                  double bt, double br, double bb, double bl) {
    double out[4];
    lp_border_image_resolved_outsets(bi, bt, br, bb, bl, out);
    double m = out[0];
    if (out[1] > m) m = out[1];
    if (out[2] > m) m = out[2];
    if (out[3] > m) m = out[3];
    return m;
}

/* Maps a destination coordinate `local` in [0, dst_len) to a normalized source
 * coordinate `*out_u` in [0, 1) according to CSS Backgrounds 3 §6.4.
 * Returns false if the pixel falls in a transparent gap (only possible for `space`). */
static bool lpbi_tile_axis(double local, double dst_len, double tile_len,
                           LpBorderImageRepeat rep, double *out_u) {
    if (dst_len <= 1e-9) return false;
    if (rep == LP_BIR_STRETCH) {
        double u = local / dst_len;
        *out_u = lpm_clamp01(u);
        return true;
    }
    if (tile_len <= 1e-9) return false;
    if (rep == LP_BIR_REPEAT) {
        /* Centered tiling per CSS Backgrounds 3 §6.4 */
        double offset = 0.5 * (dst_len - tile_len);
        double u = fmod(local - offset, tile_len);
        if (u < 0.0) u += tile_len;
        *out_u = u / tile_len;
        return true;
    }
    if (rep == LP_BIR_ROUND) {
        double n = floor(dst_len / tile_len + 0.5);
        if (n < 1.0) n = 1.0;
        double rw = dst_len / n;
        double u = fmod(local, rw);
        if (u < 0.0) u += rw;
        *out_u = u / rw;
        return true;
    }
    /* LP_BIR_SPACE */
    double n = floor(dst_len / tile_len + 1e-9);
    if (n < 1.0) return false;
    double gap = (dst_len - n * tile_len) / (n + 1.0);
    if (gap < 0.0) gap = 0.0;
    double step = tile_len + gap;
    double shifted = local - gap;
    if (shifted < 0.0) return false;
    double idx = floor(shifted / step);
    if (idx < 0.0 || idx >= n) return false;
    double rem = shifted - idx * step;
    if (rem < 0.0 || rem >= tile_len) return false;
    *out_u = rem / tile_len;
    return true;
}

/* Clamped bilinear (or nearest-neighbor when `nearest` is true) sample of an
 * external premultiplied raster strictly inside the source slice rectangle
 * [sx0, sx1) x [sy0, sy1) so adjacent slices never bleed. */
static void lpbi_sample_external_clamped(const LpMaskExternalImage *img,
                                         double sx, double sy,
                                         double sx0, double sy0, double sx1, double sy1,
                                         bool nearest,
                                         double out_premul[4]) {
    int32_t max_x = (int32_t)img->width - 1;
    int32_t max_y = (int32_t)img->height - 1;
    int32_t min_ix = (int32_t)floor(sx0 + 1e-6);
    int32_t max_ix = (int32_t)ceil(sx1 - 1e-6) - 1;
    int32_t min_iy = (int32_t)floor(sy0 + 1e-6);
    int32_t max_iy = (int32_t)ceil(sy1 - 1e-6) - 1;
    if (min_ix < 0) min_ix = 0;
    if (min_ix > max_x) min_ix = max_x;
    if (max_ix < min_ix) max_ix = min_ix;
    if (max_ix > max_x) max_ix = max_x;
    if (min_iy < 0) min_iy = 0;
    if (min_iy > max_y) min_iy = max_y;
    if (max_iy < min_iy) max_iy = min_iy;
    if (max_iy > max_y) max_iy = max_y;

    bool is_bgra = (img->format == LP_FILTER_FMT_BGRA8_PREMUL);
    int ri = is_bgra ? 2 : 0;
    int gi = 1;
    int bi = is_bgra ? 0 : 2;
    int ai = 3;
    const double inv255 = 1.0 / 255.0;

    if (nearest) {
        int32_t ix = (int32_t)floor(sx);
        int32_t iy = (int32_t)floor(sy);
        if (ix < min_ix) ix = min_ix;
        else if (ix > max_ix) ix = max_ix;
        if (iy < min_iy) iy = min_iy;
        else if (iy > max_iy) iy = max_iy;
        const uint8_t *p = img->pixels + (size_t)iy * img->stride + (size_t)ix * 4u;
        out_premul[0] = p[ri] * inv255;
        out_premul[1] = p[gi] * inv255;
        out_premul[2] = p[bi] * inv255;
        out_premul[3] = p[ai] * inv255;
        return;
    }

    double fx = sx - 0.5;
    double fy = sy - 0.5;
    int32_t x0 = (int32_t)floor(fx);
    int32_t y0 = (int32_t)floor(fy);
    double tx = fx - (double)x0;
    double ty = fy - (double)y0;
    int32_t x1 = x0 + 1;
    int32_t y1 = y0 + 1;

    if (x0 < min_ix) { x0 = min_ix; tx = 0.0; }
    else if (x0 > max_ix) { x0 = max_ix; tx = 0.0; }
    if (x1 < min_ix) x1 = min_ix;
    else if (x1 > max_ix) x1 = max_ix;

    if (y0 < min_iy) { y0 = min_iy; ty = 0.0; }
    else if (y0 > max_iy) { y0 = max_iy; ty = 0.0; }
    if (y1 < min_iy) y1 = min_iy;
    else if (y1 > max_iy) y1 = max_iy;

    const uint8_t *p00 = img->pixels + (size_t)y0 * img->stride + (size_t)x0 * 4u;
    const uint8_t *p10 = img->pixels + (size_t)y0 * img->stride + (size_t)x1 * 4u;
    const uint8_t *p01 = img->pixels + (size_t)y1 * img->stride + (size_t)x0 * 4u;
    const uint8_t *p11 = img->pixels + (size_t)y1 * img->stride + (size_t)x1 * 4u;

    double w00 = (1.0 - tx) * (1.0 - ty);
    double w10 = tx * (1.0 - ty);
    double w01 = (1.0 - tx) * ty;
    double w11 = tx * ty;

    out_premul[0] = (p00[ri] * w00 + p10[ri] * w10 + p01[ri] * w01 + p11[ri] * w11) * inv255;
    out_premul[1] = (p00[gi] * w00 + p10[gi] * w10 + p01[gi] * w01 + p11[gi] * w11) * inv255;
    out_premul[2] = (p00[bi] * w00 + p10[bi] * w10 + p01[bi] * w01 + p11[bi] * w11) * inv255;
    out_premul[3] = (p00[ai] * w00 + p10[ai] * w10 + p01[ai] * w01 + p11[ai] * w11) * inv255;
}

static inline uint8_t lpbi_to_u8(double v) {
    double c = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
    return (uint8_t)(c * 255.0 + 0.5);
}

bool lp_border_image_render_buffer(const LpCssBorderImage *bi,
                                   const LpMaskMetrics *metrics,
                                   const LpMaskExternalImage *ext_img,
                                   uint8_t *pixels,
                                   uint32_t width,
                                   uint32_t height,
                                   uint32_t stride,
                                   LpFilterPixelFormat format) {
    if (!bi || !metrics || !pixels) return false;
    if (width == 0 || height == 0 || width > 8192u || height > 8192u) return false;
    if ((uint64_t)width * (uint64_t)height > 16777216ull) return false;
    if (stride < width * 4u) return false;
    if (!(metrics->scale > 0.0 && metrics->scale <= 8.0)) return false;
    if (!lp_border_image_is_active(bi)) return false;

    double bt = metrics->border_top > 0.0 ? metrics->border_top : 0.0;
    double br = metrics->border_right > 0.0 ? metrics->border_right : 0.0;
    double bb = metrics->border_bottom > 0.0 ? metrics->border_bottom : 0.0;
    double bl = metrics->border_left > 0.0 ? metrics->border_left : 0.0;
    double bw[4] = { bt, br, bb, bl };

    double out[4];
    lp_border_image_resolved_outsets(bi, bt, br, bb, bl, out);

    double area_x = metrics->box_x - out[3];
    double area_y = metrics->box_y - out[0];
    double area_w = metrics->box_w + out[3] + out[1];
    double area_h = metrics->box_h + out[0] + out[2];

    bool is_grad = (bi->source.kind == LP_MASK_IMG_GRADIENT);
    double img_w = 0.0, img_h = 0.0;
    double img_dppx = 1.0;
    LpPreparedGradient *pg = NULL;

    if (is_grad) {
        if (!bi->source.gradient) return false;
        if (area_w <= 1e-6 || area_h <= 1e-6) {
            for (uint32_t y = 0; y < height; y++) memset(pixels + (size_t)y * stride, 0, (size_t)width * 4u);
            return true;
        }
        img_w = area_w;
        img_h = area_h;
        if (lp_gradient_prepare(bi->source.gradient, img_w, img_h, &pg) != LP_VALUE_OK || !pg) return false;
    } else if (bi->source.kind == LP_MASK_IMG_URL) {
        if (!ext_img || !ext_img->pixels || ext_img->width == 0 || ext_img->height == 0 ||
            ext_img->stride < ext_img->width * 4u) {
            return false; /* Unloaded URL: caller falls back to standard CSS border */
        }
        if (bi->source.resolution > 1e-6f && isfinite(bi->source.resolution)) {
            img_dppx = (double)bi->source.resolution;
        }
        img_w = (double)ext_img->width / img_dppx;
        img_h = (double)ext_img->height / img_dppx;
    } else {
        return false;
    }

    /* Clear output buffer */
    for (uint32_t y = 0; y < height; y++) {
        memset(pixels + (size_t)y * stride, 0, (size_t)width * 4u);
    }
    if (area_w <= 1e-6 || area_h <= 1e-6) return true;

    /* 1. Resolve slices (clamped individually to [0, img_h] or [0, img_w]) */
    double sl[4];
    for (int i = 0; i < 4; i++) {
        double dim = (i == 0 || i == 2) ? img_h : img_w;
        double raw = (double)bi->slice[i].val;
        if (!(raw >= 0.0) || !isfinite(raw)) raw = 0.0;
        double v = bi->slice[i].is_pct ? (raw / 100.0) * dim : raw;
        if (v < 0.0) v = 0.0;
        if (v > dim) v = dim;
        sl[i] = v;
    }
    double src_mid_w = img_w - sl[3] - sl[1];
    double src_mid_h = img_h - sl[0] - sl[2];
    if (src_mid_w < 0.0) src_mid_w = 0.0;
    if (src_mid_h < 0.0) src_mid_h = 0.0;

    /* 2. Resolve border-image-width on all 4 sides + proportional down-scaling (§6.3) */
    double w[4];
    for (int i = 0; i < 4; i++) {
        double dim = (i == 0 || i == 2) ? area_h : area_w;
        double val = (double)bi->width[i].val;
        if (!(val >= 0.0) || !isfinite(val)) val = 0.0;
        switch (bi->width[i].kind) {
            case LP_BIW_LENGTH: w[i] = val; break;
            case LP_BIW_PCT:    w[i] = (val / 100.0) * dim; break;
            case LP_BIW_NUMBER: w[i] = val * bw[i]; break;
            case LP_BIW_AUTO:   w[i] = (sl[i] > 1e-9) ? sl[i] : bw[i]; break;
            default:            w[i] = bw[i]; break;
        }
        if (w[i] < 0.0) w[i] = 0.0;
    }
    double wf = 1.0;
    if (w[3] + w[1] > area_w && (w[3] + w[1]) > 1e-9) {
        wf = fmin(wf, area_w / (w[3] + w[1]));
    }
    if (w[0] + w[2] > area_h && (w[0] + w[2]) > 1e-9) {
        wf = fmin(wf, area_h / (w[0] + w[2]));
    }
    if (wf < 1.0) {
        for (int i = 0; i < 4; i++) w[i] *= wf;
    }

    double dx1 = w[3];
    double dx2 = area_w - w[1];
    double dy1 = w[0];
    double dy2 = area_h - w[2];
    double dst_mid_w = dx2 - dx1;
    double dst_mid_h = dy2 - dy1;
    if (dst_mid_w < 0.0) dst_mid_w = 0.0;
    if (dst_mid_h < 0.0) dst_mid_h = 0.0;

    /* 3. Tile aspect-scaled sizes per §6.4 */
    double top_tile_w   = (sl[0] > 1e-6 && w[0] > 1e-6) ? (src_mid_w * (w[0] / sl[0])) : 0.0;
    double bot_tile_w   = (sl[2] > 1e-6 && w[2] > 1e-6) ? (src_mid_w * (w[2] / sl[2])) : 0.0;
    double left_tile_h  = (sl[3] > 1e-6 && w[3] > 1e-6) ? (src_mid_h * (w[3] / sl[3])) : 0.0;
    double right_tile_h = (sl[1] > 1e-6 && w[1] > 1e-6) ? (src_mid_h * (w[1] / sl[1])) : 0.0;

    double mid_tile_w = (top_tile_w > 1e-6) ? top_tile_w : ((bot_tile_w > 1e-6) ? bot_tile_w : src_mid_w);
    double mid_tile_h = (left_tile_h > 1e-6) ? left_tile_h : ((right_tile_h > 1e-6) ? right_tile_h : src_mid_h);

    double scale = metrics->scale;
    double inv_scale = 1.0 / scale;
    double half_px = 0.5 * inv_scale;
    bool is_bgra = (format == LP_FILTER_FMT_BGRA8_PREMUL);
    int ri = is_bgra ? 2 : 0;
    int gi = 1;
    int bi_ch = is_bgra ? 0 : 2;
    int ai = 3;

    /* Tight pixel bounding box of the border image area */
    int32_t py0 = (int32_t)floor(area_y * scale);
    int32_t py1 = (int32_t)ceil((area_y + area_h) * scale);
    int32_t px0 = (int32_t)floor(area_x * scale);
    int32_t px1 = (int32_t)ceil((area_x + area_w) * scale);
    if (py0 < 0) py0 = 0;
    if (py1 > (int32_t)height) py1 = (int32_t)height;
    if (px0 < 0) px0 = 0;
    if (px1 > (int32_t)width) px1 = (int32_t)width;

    for (int32_t py = py0; py < py1; py++) {
        double cy = ((double)py + 0.5) * inv_scale;
        double oy0 = fmax(cy - half_px, area_y);
        double oy1 = fmin(cy + half_px, area_y + area_h);
        if (oy1 <= oy0) continue;
        double cov_y = lpm_clamp01((oy1 - oy0) * scale);

        double ly = cy - area_y;
        if (ly < 0.0) ly = 0.0;
        if (ly >= area_h) ly = area_h - 1e-9;

        int row;
        if (ly < dy1) row = 0;
        else if (ly < dy2) row = 1;
        else row = 2;

        uint8_t *row_ptr = pixels + (size_t)py * stride;

        for (int32_t px = px0; px < px1; px++) {
            double cx = ((double)px + 0.5) * inv_scale;
            double ox0 = fmax(cx - half_px, area_x);
            double ox1 = fmin(cx + half_px, area_x + area_w);
            if (ox1 <= ox0) continue;
            double cov = cov_y * lpm_clamp01((ox1 - ox0) * scale);
            if (cov <= 1e-6) continue;

            double lx = cx - area_x;
            if (lx < 0.0) lx = 0.0;
            if (lx >= area_w) lx = area_w - 1e-9;

            int col;
            if (lx < dx1) col = 0;
            else if (lx < dx2) col = 1;
            else col = 2;

            double sx = 0.0, sy = 0.0;
            double sx0 = 0.0, sy0 = 0.0, sx1 = 0.0, sy1 = 0.0;
            bool hit = false;

            if (row == 0 && col == 0) {
                /* Top-left corner */
                if (w[3] > 1e-6 && w[0] > 1e-6 && sl[3] > 1e-6 && sl[0] > 1e-6) {
                    sx0 = 0.0; sx1 = sl[3]; sy0 = 0.0; sy1 = sl[0];
                    sx = (lx / w[3]) * sl[3];
                    sy = (ly / w[0]) * sl[0];
                    hit = true;
                }
            } else if (row == 0 && col == 2) {
                /* Top-right corner */
                if (w[1] > 1e-6 && w[0] > 1e-6 && sl[1] > 1e-6 && sl[0] > 1e-6) {
                    sx0 = img_w - sl[1]; sx1 = img_w; sy0 = 0.0; sy1 = sl[0];
                    sx = sx0 + ((lx - dx2) / w[1]) * sl[1];
                    sy = (ly / w[0]) * sl[0];
                    hit = true;
                }
            } else if (row == 2 && col == 0) {
                /* Bottom-left corner */
                if (w[3] > 1e-6 && w[2] > 1e-6 && sl[3] > 1e-6 && sl[2] > 1e-6) {
                    sx0 = 0.0; sx1 = sl[3]; sy0 = img_h - sl[2]; sy1 = img_h;
                    sx = (lx / w[3]) * sl[3];
                    sy = sy0 + ((ly - dy2) / w[2]) * sl[2];
                    hit = true;
                }
            } else if (row == 2 && col == 2) {
                /* Bottom-right corner */
                if (w[1] > 1e-6 && w[2] > 1e-6 && sl[1] > 1e-6 && sl[2] > 1e-6) {
                    sx0 = img_w - sl[1]; sx1 = img_w; sy0 = img_h - sl[2]; sy1 = img_h;
                    sx = sx0 + ((lx - dx2) / w[1]) * sl[1];
                    sy = sy0 + ((ly - dy2) / w[2]) * sl[2];
                    hit = true;
                }
            } else if (row == 0 && col == 1) {
                /* Top edge */
                if (src_mid_w > 1e-6 && sl[0] > 1e-6 && dst_mid_w > 1e-6 && w[0] > 1e-6) {
                    double un = 0.0;
                    if (lpbi_tile_axis(lx - dx1, dst_mid_w, top_tile_w, bi->repeat_x, &un)) {
                        sx0 = sl[3]; sx1 = img_w - sl[1]; sy0 = 0.0; sy1 = sl[0];
                        sx = sx0 + un * src_mid_w;
                        sy = (ly / w[0]) * sl[0];
                        hit = true;
                    }
                }
            } else if (row == 2 && col == 1) {
                /* Bottom edge */
                if (src_mid_w > 1e-6 && sl[2] > 1e-6 && dst_mid_w > 1e-6 && w[2] > 1e-6) {
                    double un = 0.0;
                    if (lpbi_tile_axis(lx - dx1, dst_mid_w, bot_tile_w, bi->repeat_x, &un)) {
                        sx0 = sl[3]; sx1 = img_w - sl[1]; sy0 = img_h - sl[2]; sy1 = img_h;
                        sx = sx0 + un * src_mid_w;
                        sy = sy0 + ((ly - dy2) / w[2]) * sl[2];
                        hit = true;
                    }
                }
            } else if (row == 1 && col == 0) {
                /* Left edge */
                if (sl[3] > 1e-6 && src_mid_h > 1e-6 && w[3] > 1e-6 && dst_mid_h > 1e-6) {
                    double vn = 0.0;
                    if (lpbi_tile_axis(ly - dy1, dst_mid_h, left_tile_h, bi->repeat_y, &vn)) {
                        sx0 = 0.0; sx1 = sl[3]; sy0 = sl[0]; sy1 = img_h - sl[2];
                        sx = (lx / w[3]) * sl[3];
                        sy = sy0 + vn * src_mid_h;
                        hit = true;
                    }
                }
            } else if (row == 1 && col == 2) {
                /* Right edge */
                if (sl[1] > 1e-6 && src_mid_h > 1e-6 && w[1] > 1e-6 && dst_mid_h > 1e-6) {
                    double vn = 0.0;
                    if (lpbi_tile_axis(ly - dy1, dst_mid_h, right_tile_h, bi->repeat_y, &vn)) {
                        sx0 = img_w - sl[1]; sx1 = img_w; sy0 = sl[0]; sy1 = img_h - sl[2];
                        sx = sx0 + ((lx - dx2) / w[1]) * sl[1];
                        sy = sy0 + vn * src_mid_h;
                        hit = true;
                    }
                }
            } else if (bi->slice_fill) {
                /* Middle region (only when `fill` keyword is present) */
                if (src_mid_w > 1e-6 && src_mid_h > 1e-6 && dst_mid_w > 1e-6 && dst_mid_h > 1e-6) {
                    double un = 0.0, vn = 0.0;
                    if (lpbi_tile_axis(lx - dx1, dst_mid_w, mid_tile_w, bi->repeat_x, &un) &&
                        lpbi_tile_axis(ly - dy1, dst_mid_h, mid_tile_h, bi->repeat_y, &vn)) {
                        sx0 = sl[3]; sx1 = img_w - sl[1]; sy0 = sl[0]; sy1 = img_h - sl[2];
                        sx = sx0 + un * src_mid_w;
                        sy = sy0 + vn * src_mid_h;
                        hit = true;
                    }
                }
            }

            if (!hit) continue;

            double rgba[4];
            if (is_grad) {
                if (sx < sx0) sx = sx0; else if (sx > sx1) sx = sx1;
                if (sy < sy0) sy = sy0; else if (sy > sy1) sy = sy1;
                double srgba[4] = { 0.0, 0.0, 0.0, 0.0 };
                lp_gradient_eval_srgb(pg, sx, sy, srgba);
                double sa = lpm_clamp01(srgba[3]);
                rgba[0] = lpm_clamp01(srgba[0]) * sa;
                rgba[1] = lpm_clamp01(srgba[1]) * sa;
                rgba[2] = lpm_clamp01(srgba[2]) * sa;
                rgba[3] = sa;
            } else {
                lpbi_sample_external_clamped(ext_img,
                                             sx * img_dppx, sy * img_dppx,
                                             sx0 * img_dppx, sy0 * img_dppx,
                                             sx1 * img_dppx, sy1 * img_dppx,
                                             metrics->image_pixelated, rgba);
            }

            uint8_t *dst = row_ptr + (size_t)px * 4u;
            dst[ri]    = lpbi_to_u8(rgba[0] * cov);
            dst[gi]    = lpbi_to_u8(rgba[1] * cov);
            dst[bi_ch] = lpbi_to_u8(rgba[2] * cov);
            dst[ai]    = lpbi_to_u8(rgba[3] * cov);
        }
    }

    if (pg) lp_gradient_prepared_free(pg);
    return true;
}

#endif /* LP_BORDER_IMAGE_NATIVE_IMPL_H */
