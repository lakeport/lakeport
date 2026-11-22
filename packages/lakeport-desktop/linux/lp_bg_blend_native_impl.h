#ifndef LP_BG_BLEND_NATIVE_IMPL_H
#define LP_BG_BLEND_NATIVE_IMPL_H

/* Pure-C11 CSS Backgrounds 3 & Compositing/Blending Level 1+2 implementation.
 * Included in lpcss_native.c right after lp_mask_native_impl.h so lpm_box_rect,
 * lpm_clip_coverage, lpm_repeat_axis, lpm_sample_external, lp_gradient_prepare,
 * and lp_gradient_eval_srgb are available in the same translation unit. */

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "lp_bg_blend_native.h"

void lp_bg_init(LpCssBackground *bg) {
    if (!bg) return;
    memset(bg, 0, sizeof(*bg));
}

void lp_bg_free(LpCssBackground *bg) {
    if (!bg) return;
    for (uint8_t i = 0; i < bg->image_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->images[i].gradient) {
            lp_gradient_value_free(bg->images[i].gradient);
            bg->images[i].gradient = NULL;
        }
        if (bg->images[i].url) {
            free(bg->images[i].url);
            bg->images[i].url = NULL;
        }
        bg->images[i].kind = LP_MASK_IMG_NONE;
    }
    memset(bg, 0, sizeof(*bg));
}

bool lp_bg_copy(const LpCssBackground *src, LpCssBackground *dst) {
    if (!dst) return false;
    lp_bg_init(dst);
    if (!src) return true;
    *dst = *src;
    uint8_t n = src->image_count < LP_BG_MAX_LAYERS ? src->image_count : LP_BG_MAX_LAYERS;
    dst->image_count = n;
    for (uint8_t i = 0; i < n; i++) {
        dst->images[i].gradient = NULL;
        dst->images[i].url = NULL;
    }
    for (uint8_t i = 0; i < n; i++) {
        if (src->images[i].kind == LP_MASK_IMG_GRADIENT && src->images[i].gradient) {
            dst->images[i].gradient = lp_gradient_value_clone(src->images[i].gradient);
            if (!dst->images[i].gradient) {
                lp_bg_free(dst);
                return false;
            }
        } else if (src->images[i].kind == LP_MASK_IMG_URL && src->images[i].url) {
            size_t len = strlen(src->images[i].url);
            char *dup = (char *)malloc(len + 1);
            if (!dup) {
                lp_bg_free(dst);
                return false;
            }
            memcpy(dup, src->images[i].url, len + 1);
            dst->images[i].url = dup;
        }
    }
    return true;
}

bool lp_bg_needs_custom_render(const LpCssBackground *bg) {
    if (!bg) return false;
    if (bg->image_count > 1) return true;
    if (bg->image_count == 1 && bg->images[0].kind == LP_MASK_IMG_URL) return true;
    for (uint8_t i = 0; i < bg->repeat_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->repeats[i].x != LP_MASK_REPEAT_REPEAT ||
            bg->repeats[i].y != LP_MASK_REPEAT_REPEAT) return true;
    }
    for (uint8_t i = 0; i < bg->position_count && i < LP_BG_MAX_LAYERS; i++) {
        const LpMaskPosition *p = &bg->positions[i];
        if (p->from_right || p->from_bottom ||
            p->x.px != 0.0f || p->x.pct != 0.0f || p->x.is_auto ||
            p->y.px != 0.0f || p->y.pct != 0.0f || p->y.is_auto) return true;
    }
    for (uint8_t i = 0; i < bg->size_count && i < LP_BG_MAX_LAYERS; i++) {
        const LpMaskSize *s = &bg->sizes[i];
        if (s->kind != LP_MASK_SIZE_AUTO) {
            if (s->kind != LP_MASK_SIZE_EXPLICIT || !s->width.is_auto || !s->height.is_auto) {
                return true;
            }
        }
    }
    for (uint8_t i = 0; i < bg->origin_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->origins[i] != LP_MASK_BOX_PADDING) return true;
    }
    for (uint8_t i = 0; i < bg->clip_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->clips[i] != LP_BG_CLIP_BORDER) return true;
    }
    for (uint8_t i = 0; i < bg->blend_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->blends[i] != LP_BLEND_NORMAL) return true;
    }
    for (uint8_t i = 0; i < bg->attachment_count && i < LP_BG_MAX_LAYERS; i++) {
        if (bg->attachments[i] != LP_BG_ATTACH_SCROLL) return true;
    }
    return false;
}

bool lp_bg_is_clip_text(const LpCssBackground *bg) {
    if (!bg || bg->clip_count == 0) return false;
    if (bg->image_count == 0) {
        return bg->clips[0] == LP_BG_CLIP_TEXT;
    }
    uint8_t n = bg->image_count < LP_BG_MAX_LAYERS ? bg->image_count : LP_BG_MAX_LAYERS;
    for (uint8_t i = 0; i < n; i++) {
        if (bg->clips[i % bg->clip_count] == LP_BG_CLIP_TEXT) return true;
    }
    return false;
}

/* ---- W3C Compositing & Blending Level 1 + 2 exact helpers ------------------------------------ */
static inline double lpbl_lum(double r, double g, double b) {
    return 0.30 * r + 0.59 * g + 0.11 * b;
}

static inline double lpbl_sat(double r, double g, double b) {
    double mx = fmax(r, fmax(g, b));
    double mn = fmin(r, fmin(g, b));
    return mx - mn;
}

static void lpbl_clip_color(double *r, double *g, double *b) {
    double l = lpbl_lum(*r, *g, *b);
    double n = fmin(*r, fmin(*g, *b));
    double x = fmax(*r, fmax(*g, *b));
    if (n < 0.0 && l > n) {
        double k = l / (l - n);
        *r = l + (*r - l) * k;
        *g = l + (*g - l) * k;
        *b = l + (*b - l) * k;
    }
    if (x > 1.0 && x > l) {
        double k = (1.0 - l) / (x - l);
        *r = l + (*r - l) * k;
        *g = l + (*g - l) * k;
        *b = l + (*b - l) * k;
    }
}

static void lpbl_set_lum(double *r, double *g, double *b, double l) {
    double d = l - lpbl_lum(*r, *g, *b);
    *r += d;
    *g += d;
    *b += d;
    lpbl_clip_color(r, g, b);
}

static void lpbl_set_sat(double *r, double *g, double *b, double s) {
    double *c[3] = { r, g, b };
    /* Sort 3 pointers so *c[0] <= *c[1] <= *c[2] */
    if (*c[0] > *c[1]) { double *t = c[0]; c[0] = c[1]; c[1] = t; }
    if (*c[1] > *c[2]) { double *t = c[1]; c[1] = c[2]; c[2] = t; }
    if (*c[0] > *c[1]) { double *t = c[0]; c[0] = c[1]; c[1] = t; }
    if (*c[2] > *c[0]) {
        *c[1] = ((*c[1] - *c[0]) * s) / (*c[2] - *c[0]);
        *c[2] = s;
    } else {
        *c[1] = 0.0;
        *c[2] = 0.0;
    }
    *c[0] = 0.0;
}

static inline double lpbl_sep(LpBlendMode mode, double cb, double cs) {
    switch (mode) {
        case LP_BLEND_NORMAL:      return cs;
        case LP_BLEND_MULTIPLY:    return cb * cs;
        case LP_BLEND_SCREEN:      return cb + cs - cb * cs;
        case LP_BLEND_OVERLAY:
            return cb <= 0.5 ? (2.0 * cb * cs) : (1.0 - 2.0 * (1.0 - cb) * (1.0 - cs));
        case LP_BLEND_DARKEN:      return fmin(cb, cs);
        case LP_BLEND_LIGHTEN:     return fmax(cb, cs);
        case LP_BLEND_COLOR_DODGE:
            if (cb <= 0.0) return 0.0;
            if (cs >= 1.0) return 1.0;
            return fmin(1.0, cb / (1.0 - cs));
        case LP_BLEND_COLOR_BURN:
            if (cb >= 1.0) return 1.0;
            if (cs <= 0.0) return 0.0;
            return 1.0 - fmin(1.0, (1.0 - cb) / cs);
        case LP_BLEND_HARD_LIGHT:
            return cs <= 0.5 ? (2.0 * cb * cs) : (1.0 - 2.0 * (1.0 - cb) * (1.0 - cs));
        case LP_BLEND_SOFT_LIGHT: {
            if (cs <= 0.5) {
                return cb - (1.0 - 2.0 * cs) * cb * (1.0 - cb);
            }
            double d = (cb <= 0.25) ? (((16.0 * cb - 12.0) * cb + 4.0) * cb) : sqrt(cb);
            return cb + (2.0 * cs - 1.0) * (d - cb);
        }
        case LP_BLEND_DIFFERENCE:  return fabs(cb - cs);
        case LP_BLEND_EXCLUSION:   return cb + cs - 2.0 * cb * cs;
        default:                   return cs;
    }
}

void lp_blend_pixel_premul(LpBlendMode mode,
                           double sr, double sg, double sb, double sa,
                           double dr, double dg, double db, double da,
                           double *out_r, double *out_g, double *out_b, double *out_a) {
    if (mode == LP_BLEND_PLUS_LIGHTER) {
        *out_r = lpm_clamp01(sr + dr);
        *out_g = lpm_clamp01(sg + dg);
        *out_b = lpm_clamp01(sb + db);
        *out_a = lpm_clamp01(sa + da);
        return;
    }
    if (mode == LP_BLEND_PLUS_DARKER) {
        double ao = lpm_clamp01(sa + da);
        *out_r = lpm_clamp01(ao - ((da - dr) + (sa - sr)));
        *out_g = lpm_clamp01(ao - ((da - dg) + (sa - sg)));
        *out_b = lpm_clamp01(ao - ((da - db) + (sa - sb)));
        *out_a = ao;
        return;
    }
    if (mode == LP_BLEND_NORMAL || sa <= 0.0 || da <= 0.0) {
        double inv_sa = 1.0 - sa;
        *out_r = lpm_clamp01(sr + dr * inv_sa);
        *out_g = lpm_clamp01(sg + dg * inv_sa);
        *out_b = lpm_clamp01(sb + db * inv_sa);
        *out_a = lpm_clamp01(sa + da * inv_sa);
        return;
    }

    double csr = lpm_clamp01(sr / sa);
    double csg = lpm_clamp01(sg / sa);
    double csb = lpm_clamp01(sb / sa);
    double cbr = lpm_clamp01(dr / da);
    double cbg = lpm_clamp01(dg / da);
    double cbb = lpm_clamp01(db / da);

    double br = csr, bg = csg, bb = csb;
    if (mode >= LP_BLEND_HUE && mode <= LP_BLEND_LUMINOSITY) {
        if (mode == LP_BLEND_HUE) {
            br = csr; bg = csg; bb = csb;
            lpbl_set_sat(&br, &bg, &bb, lpbl_sat(cbr, cbg, cbb));
            lpbl_set_lum(&br, &bg, &bb, lpbl_lum(cbr, cbg, cbb));
        } else if (mode == LP_BLEND_SATURATION) {
            br = cbr; bg = cbg; bb = cbb;
            lpbl_set_sat(&br, &bg, &bb, lpbl_sat(csr, csg, csb));
            lpbl_set_lum(&br, &bg, &bb, lpbl_lum(cbr, cbg, cbb));
        } else if (mode == LP_BLEND_COLOR) {
            br = csr; bg = csg; bb = csb;
            lpbl_set_lum(&br, &bg, &bb, lpbl_lum(cbr, cbg, cbb));
        } else { /* LP_BLEND_LUMINOSITY */
            br = cbr; bg = cbg; bb = cbb;
            lpbl_set_lum(&br, &bg, &bb, lpbl_lum(csr, csg, csb));
        }
    } else {
        br = lpbl_sep(mode, cbr, csr);
        bg = lpbl_sep(mode, cbg, csg);
        bb = lpbl_sep(mode, cbb, csb);
    }

    double s_da = sa * da;
    double inv_sa = 1.0 - sa;
    double inv_da = 1.0 - da;
    *out_r = lpm_clamp01(inv_sa * dr + inv_da * sr + s_da * br);
    *out_g = lpm_clamp01(inv_sa * dg + inv_da * sg + s_da * bg);
    *out_b = lpm_clamp01(inv_sa * db + inv_da * sb + s_da * bb);
    *out_a = lpm_clamp01(sa + da - s_da);
}

bool lp_blend_composite_buffer(LpBlendMode mode,
                               const uint8_t *src,
                               uint8_t *dst,
                               uint32_t width,
                               uint32_t height,
                               uint32_t src_stride,
                               uint32_t dst_stride,
                               LpFilterPixelFormat format) {
    if (!src || !dst || width == 0 || height == 0) return false;
    if (width > 8192u || height > 8192u || (uint64_t)width * (uint64_t)height > 16777216ull) return false;
    if (src_stride < width * 4u || dst_stride < width * 4u) return false;

    bool is_bgra = (format == LP_FILTER_FMT_BGRA8_PREMUL);
    int ri = is_bgra ? 2 : 0;
    int gi = 1;
    int bi = is_bgra ? 0 : 2;
    const double inv255 = 1.0 / 255.0;

    for (uint32_t y = 0; y < height; y++) {
        const uint8_t *srow = src + (size_t)y * src_stride;
        uint8_t *drow = dst + (size_t)y * dst_stride;
        for (uint32_t x = 0; x < width; x++) {
            const uint8_t *sp = srow + (size_t)x * 4u;
            uint8_t *dp = drow + (size_t)x * 4u;
            if (sp[3] == 0 && mode != LP_BLEND_PLUS_DARKER) continue;
            double sr = sp[ri] * inv255, sg = sp[gi] * inv255, sb = sp[bi] * inv255, sa = sp[3] * inv255;
            double dr = dp[ri] * inv255, dg = dp[gi] * inv255, db = dp[bi] * inv255, da = dp[3] * inv255;
            double or_, og_, ob_, oa_;
            lp_blend_pixel_premul(mode, sr, sg, sb, sa, dr, dg, db, da, &or_, &og_, &ob_, &oa_);
            dp[ri] = (uint8_t)lround(lpm_clamp01(or_) * 255.0);
            dp[gi] = (uint8_t)lround(lpm_clamp01(og_) * 255.0);
            dp[bi] = (uint8_t)lround(lpm_clamp01(ob_) * 255.0);
            dp[3]  = (uint8_t)lround(lpm_clamp01(oa_) * 255.0);
        }
    }
    return true;
}

bool lp_bg_apply_text_clip_mask(uint8_t *bg_pixels,
                                const uint8_t *text_mask_pixels,
                                uint32_t width,
                                uint32_t height,
                                uint32_t bg_stride,
                                uint32_t mask_stride) {
    if (!bg_pixels || !text_mask_pixels || width == 0 || height == 0) return false;
    if (width > 8192u || height > 8192u || (uint64_t)width * (uint64_t)height > 16777216ull) return false;
    if (bg_stride < width * 4u || mask_stride < width * 4u) return false;
    for (uint32_t y = 0; y < height; y++) {
        uint8_t *bp = bg_pixels + (size_t)y * bg_stride;
        const uint8_t *mp = text_mask_pixels + (size_t)y * mask_stride;
        for (uint32_t x = 0; x < width; x++) {
            uint8_t ma = mp[x * 4u + 3u];
            if (ma == 0) {
                bp[x * 4u + 0u] = 0;
                bp[x * 4u + 1u] = 0;
                bp[x * 4u + 2u] = 0;
                bp[x * 4u + 3u] = 0;
            } else if (ma < 255) {
                uint32_t a = ma;
                bp[x * 4u + 0u] = (uint8_t)((bp[x * 4u + 0u] * a + 127u) / 255u);
                bp[x * 4u + 1u] = (uint8_t)((bp[x * 4u + 1u] * a + 127u) / 255u);
                bp[x * 4u + 2u] = (uint8_t)((bp[x * 4u + 2u] * a + 127u) / 255u);
                bp[x * 4u + 3u] = (uint8_t)((bp[x * 4u + 3u] * a + 127u) / 255u);
            }
        }
    }
    return true;
}

typedef struct {
    LpMaskImageKind            kind;
    LpMaskRepeatPair           rep;
    LpBgClip                   clip_kind;
    LpBlendMode                blend;
    LpMaskRect                 origin;
    LpMaskRect                 clip;
    double                     tile_w, tile_h;
    double                     pos_x, pos_y;
    double                     space_step_x, space_step_y;
    bool                       use_space_x, use_space_y;
    bool                       valid;
    LpPreparedGradient        *prepared;
    const LpMaskExternalImage *ext;
} LpBgPreparedLayer;

bool lp_background_render_buffer(const LpCssBackground *bg,
                                 uint32_t bg_color,
                                 const LpMaskMetrics *metrics,
                                 const LpMaskExternalImage *url_images,
                                 size_t url_image_count,
                                 uint8_t *pixels,
                                 uint32_t width,
                                 uint32_t height,
                                 uint32_t stride,
                                 LpFilterPixelFormat format) {
    if (!metrics || !pixels || width == 0 || height == 0) return false;
    if (width > 8192u || height > 8192u || (uint64_t)width * (uint64_t)height > 16777216ull) return false;
    if (stride < width * 4u) return false;
    if (!isfinite(metrics->scale) || metrics->scale <= 0.0 || metrics->scale > 8.0) return false;
    if (!isfinite(metrics->box_w) || !isfinite(metrics->box_h)) return false;

    for (uint32_t y = 0; y < height; y++) {
        memset(pixels + (size_t)y * stride, 0, (size_t)width * 4u);
    }

    uint8_t n = (bg && bg->image_count > 0)
        ? (bg->image_count < LP_BG_MAX_LAYERS ? bg->image_count : LP_BG_MAX_LAYERS)
        : 0;

    /* Determine background-color clip box (CSS Backgrounds 3 §3.7: bottom-most layer's clip) */
    LpBgClip color_clip_kind = LP_BG_CLIP_BORDER;
    if (bg && bg->clip_count > 0) {
        uint8_t bottom_idx = n > 0 ? (uint8_t)(n - 1) : 0;
        color_clip_kind = bg->clips[bottom_idx % bg->clip_count];
    }
    LpMaskRect color_clip_rect;
    memset(&color_clip_rect, 0, sizeof(color_clip_rect));
    if (color_clip_kind != LP_BG_CLIP_TEXT) {
        LpMaskBox mb = (color_clip_kind == LP_BG_CLIP_PADDING) ? LP_MASK_BOX_PADDING
                     : (color_clip_kind == LP_BG_CLIP_CONTENT) ? LP_MASK_BOX_CONTENT
                     : LP_MASK_BOX_BORDER;
        lpm_box_rect(metrics, mb, &color_clip_rect);
    }

    LpBgPreparedLayer layers[LP_BG_MAX_LAYERS];
    memset(layers, 0, sizeof(layers));

    for (uint8_t i = 0; i < n; i++) {
        LpBgPreparedLayer *L = &layers[i];
        L->kind = bg->images[i].kind;
        if (L->kind == LP_MASK_IMG_NONE) { L->valid = false; continue; }

        if (bg->repeat_count > 0) {
            L->rep = bg->repeats[i % bg->repeat_count];
        } else {
            L->rep.x = LP_MASK_REPEAT_REPEAT;
            L->rep.y = LP_MASK_REPEAT_REPEAT;
        }
        /* CSS Backgrounds 3 §3.8 & §3.10: initial background-origin is padding-box, attachment is scroll */
        LpMaskBox orig_box = bg->origin_count > 0 ? bg->origins[i % bg->origin_count] : LP_MASK_BOX_PADDING;
        LpBgAttachment att = bg->attachment_count > 0 ? bg->attachments[i % bg->attachment_count] : LP_BG_ATTACH_SCROLL;
        L->clip_kind = bg->clip_count > 0 ? bg->clips[i % bg->clip_count] : LP_BG_CLIP_BORDER;
        L->blend = bg->blend_count > 0 ? bg->blends[i % bg->blend_count] : LP_BLEND_NORMAL;

        if (att == LP_BG_ATTACH_FIXED && metrics->viewport_w > 0.0 && metrics->viewport_h > 0.0) {
            memset(&L->origin, 0, sizeof(L->origin));
            L->origin.x = metrics->viewport_x;
            L->origin.y = metrics->viewport_y;
            L->origin.w = metrics->viewport_w;
            L->origin.h = metrics->viewport_h;
        } else {
            lpm_box_rect(metrics, orig_box, &L->origin);
            if (att == LP_BG_ATTACH_LOCAL) {
                L->origin.x -= metrics->scroll_x;
                L->origin.y -= metrics->scroll_y;
                if (metrics->scroll_w > L->origin.w) L->origin.w = metrics->scroll_w;
                if (metrics->scroll_h > L->origin.h) L->origin.h = metrics->scroll_h;
            }
        }
        if (L->clip_kind != LP_BG_CLIP_TEXT) {
            LpMaskBox mb = (L->clip_kind == LP_BG_CLIP_PADDING) ? LP_MASK_BOX_PADDING
                         : (L->clip_kind == LP_BG_CLIP_CONTENT) ? LP_MASK_BOX_CONTENT
                         : LP_MASK_BOX_BORDER;
            lpm_box_rect(metrics, mb, &L->clip);
        }

        bool has_intrinsic = false;
        double nat_w = 0.0, nat_h = 0.0;
        if (L->kind == LP_MASK_IMG_URL) {
            for (size_t k = 0; k < url_image_count; k++) {
                if (url_images[k].layer_index == i && url_images[k].pixels &&
                    url_images[k].width > 0 && url_images[k].height > 0) {
                    L->ext = &url_images[k];
                    has_intrinsic = true;
                    double dppx = (bg->images[i].resolution > 1e-6f && isfinite(bg->images[i].resolution))
                                  ? (double)bg->images[i].resolution : 1.0;
                    nat_w = (double)url_images[k].width / dppx;
                    nat_h = (double)url_images[k].height / dppx;
                    break;
                }
            }
            if (!L->ext) { L->valid = false; continue; }
        }

        double area_w = L->origin.w;
        double area_h = L->origin.h;
        LpMaskSize sz;
        if (bg->size_count > 0) {
            sz = bg->sizes[i % bg->size_count];
        } else {
            sz.kind = LP_MASK_SIZE_AUTO;
            sz.width.is_auto = true; sz.width.px = 0; sz.width.pct = 0;
            sz.height.is_auto = true; sz.height.px = 0; sz.height.pct = 0;
        }

        double tw = area_w, th = area_h;
        if (has_intrinsic) {
            if (sz.kind == LP_MASK_SIZE_AUTO) {
                tw = nat_w; th = nat_h;
            } else if (sz.kind == LP_MASK_SIZE_COVER) {
                double s = fmax(area_w / nat_w, area_h / nat_h);
                tw = nat_w * s; th = nat_h * s;
            } else if (sz.kind == LP_MASK_SIZE_CONTAIN) {
                double s = fmin(area_w / nat_w, area_h / nat_h);
                tw = nat_w * s; th = nat_h * s;
            } else {
                if (sz.width.is_auto && sz.height.is_auto) {
                    tw = nat_w; th = nat_h;
                } else if (!sz.width.is_auto && sz.height.is_auto) {
                    tw = lpm_resolve_len(sz.width, area_w);
                    th = tw * (nat_h / nat_w);
                } else if (sz.width.is_auto && !sz.height.is_auto) {
                    th = lpm_resolve_len(sz.height, area_h);
                    tw = th * (nat_w / nat_h);
                } else {
                    tw = lpm_resolve_len(sz.width, area_w);
                    th = lpm_resolve_len(sz.height, area_h);
                }
            }
        } else {
            if (sz.kind == LP_MASK_SIZE_EXPLICIT) {
                tw = sz.width.is_auto ? area_w : lpm_resolve_len(sz.width, area_w);
                th = sz.height.is_auto ? area_h : lpm_resolve_len(sz.height, area_h);
            } else {
                tw = area_w;
                th = area_h;
            }
        }

        if (!isfinite(tw) || !isfinite(th) || tw <= 1e-6 || th <= 1e-6) {
            L->valid = false;
            continue;
        }

        if (L->rep.x == LP_MASK_REPEAT_ROUND && area_w > 1e-6) {
            double nx = floor(area_w / tw + 0.5);
            if (nx < 1.0) nx = 1.0;
            double new_w = area_w / nx;
            if (L->rep.y != LP_MASK_REPEAT_ROUND && has_intrinsic &&
                sz.kind == LP_MASK_SIZE_EXPLICIT && sz.height.is_auto) {
                th *= new_w / tw;
            }
            tw = new_w;
        }
        if (L->rep.y == LP_MASK_REPEAT_ROUND && area_h > 1e-6) {
            double ny = floor(area_h / th + 0.5);
            if (ny < 1.0) ny = 1.0;
            double new_h = area_h / ny;
            if (L->rep.x != LP_MASK_REPEAT_ROUND && has_intrinsic &&
                sz.kind == LP_MASK_SIZE_EXPLICIT && sz.width.is_auto) {
                tw *= new_h / th;
            }
            th = new_h;
        }

        L->tile_w = tw;
        L->tile_h = th;

        LpMaskPosition pos;
        if (bg->position_count > 0) {
            pos = bg->positions[i % bg->position_count];
        } else {
            memset(&pos, 0, sizeof(pos));
        }
        double rem_x = area_w - tw;
        double rem_y = area_h - th;
        double px_val = lpm_resolve_len(pos.x, rem_x);
        double py_val = lpm_resolve_len(pos.y, rem_y);
        L->pos_x = pos.from_right ? (rem_x - px_val) : px_val;
        L->pos_y = pos.from_bottom ? (rem_y - py_val) : py_val;

        if (L->rep.x == LP_MASK_REPEAT_SPACE) {
            double nx = floor(area_w / tw);
            if (nx >= 2.0) {
                double gap = (area_w - nx * tw) / (nx - 1.0);
                L->space_step_x = tw + gap;
                L->use_space_x = true;
            }
        }
        if (L->rep.y == LP_MASK_REPEAT_SPACE) {
            double ny = floor(area_h / th);
            if (ny >= 2.0) {
                double gap = (area_h - ny * th) / (ny - 1.0);
                L->space_step_y = th + gap;
                L->use_space_y = true;
            }
        }

        if (L->kind == LP_MASK_IMG_GRADIENT) {
            if (!bg->images[i].gradient) { L->valid = false; continue; }
            if (lp_gradient_prepare(bg->images[i].gradient, tw, th, &L->prepared) != LP_VALUE_OK || !L->prepared) {
                L->valid = false;
                continue;
            }
        }
        L->valid = true;
    }

    bool is_bgra = (format == LP_FILTER_FMT_BGRA8_PREMUL);
    int ri = is_bgra ? 2 : 0;
    int gi = 1;
    int bi = is_bgra ? 0 : 2;
    const double inv_scale = 1.0 / metrics->scale;
    const double inv255 = 1.0 / 255.0;

    double bg_ca = ((bg_color >> 24) & 0xFFu) * inv255;
    double bg_cr = (((bg_color >> 16) & 0xFFu) * inv255) * bg_ca;
    double bg_cg = (((bg_color >> 8)  & 0xFFu) * inv255) * bg_ca;
    double bg_cb = ((bg_color & 0xFFu) * inv255) * bg_ca;

    for (uint32_t py = 0; py < height; py++) {
        uint8_t *row = pixels + (size_t)py * stride;
        double css_y = ((double)py + 0.5) * inv_scale - metrics->box_y;
        for (uint32_t px = 0; px < width; px++) {
            double css_x = ((double)px + 0.5) * inv_scale - metrics->box_x;
            double dr = 0.0, dg = 0.0, db = 0.0, da = 0.0;

            if (bg_ca > 0.0) {
                double ccov = (color_clip_kind == LP_BG_CLIP_TEXT)
                    ? 1.0
                    : lpm_clip_coverage(&color_clip_rect, css_x, css_y, metrics->scale);
                if (ccov > 0.0) {
                    dr = bg_cr * ccov;
                    dg = bg_cg * ccov;
                    db = bg_cb * ccov;
                    da = bg_ca * ccov;
                }
            }

            /* Paint image layers bottom-to-top (n-1 down to 0) */
            for (int li = (int)n - 1; li >= 0; li--) {
                const LpBgPreparedLayer *L = &layers[li];
                if (!L->valid) continue;
                double cov = (L->clip_kind == LP_BG_CLIP_TEXT)
                    ? 1.0
                    : lpm_clip_coverage(&L->clip, css_x, css_y, metrics->scale);
                if (cov <= 0.0) continue;

                double lx = css_x - L->origin.x;
                double ly = css_y - L->origin.y;
                double u = 0.0, v = 0.0;
                if (!lpm_repeat_axis(lx, L->origin.w, L->tile_w, L->pos_x,
                                     L->rep.x, L->space_step_x, L->use_space_x, &u)) {
                    continue;
                }
                if (!lpm_repeat_axis(ly, L->origin.h, L->tile_h, L->pos_y,
                                     L->rep.y, L->space_step_y, L->use_space_y, &v)) {
                    continue;
                }

                double sr = 0.0, sg = 0.0, sb = 0.0, sa = 0.0;
                if (L->kind == LP_MASK_IMG_GRADIENT && L->prepared) {
                    double out_rgba[4] = {0, 0, 0, 0};
                    lp_gradient_eval_srgb(L->prepared, u, v, out_rgba);
                    sa = lpm_clamp01(out_rgba[3]);
                    sr = lpm_clamp01(out_rgba[0]) * sa;
                    sg = lpm_clamp01(out_rgba[1]) * sa;
                    sb = lpm_clamp01(out_rgba[2]) * sa;
                } else if (L->kind == LP_MASK_IMG_URL && L->ext) {
                    double ext_rgba[4] = {0, 0, 0, 0};
                    lpm_sample_external(L->ext, u, v, L->tile_w, L->tile_h,
                                        metrics->image_pixelated, ext_rgba);
                    sr = ext_rgba[0]; sg = ext_rgba[1]; sb = ext_rgba[2]; sa = ext_rgba[3];
                }
                sr *= cov; sg *= cov; sb *= cov; sa *= cov;
                if (sa <= 0.0 && L->blend != LP_BLEND_PLUS_DARKER) continue;

                double nr, ng, nb, na;
                lp_blend_pixel_premul(L->blend, sr, sg, sb, sa, dr, dg, db, da, &nr, &ng, &nb, &na);
                dr = nr; dg = ng; db = nb; da = na;
            }

            if (da > 0.0) {
                uint8_t *p = row + (size_t)px * 4u;
                p[ri] = (uint8_t)lround(lpm_clamp01(dr) * 255.0);
                p[gi] = (uint8_t)lround(lpm_clamp01(dg) * 255.0);
                p[bi] = (uint8_t)lround(lpm_clamp01(db) * 255.0);
                p[3]  = (uint8_t)lround(lpm_clamp01(da) * 255.0);
            }
        }
    }

    for (uint8_t i = 0; i < n; i++) {
        if (layers[i].prepared) lp_gradient_prepared_free(layers[i].prepared);
    }
    return true;
}

#endif /* LP_BG_BLEND_NATIVE_IMPL_H */
