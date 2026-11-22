#if !defined(__APPLE__) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#include "native_text_internal.h"
#include "../../lakeport-desktop/linux/lp_hyphen_native.h"
#include <math.h>
#include <string.h>
#include <stdlib.h>
#include <ctype.h>

bool lp_text_tab_advance(double position, double interval, double minimum, double *out) {
    if (!out || !isfinite(position) || !isfinite(interval) || !isfinite(minimum) || interval < 0.0 || minimum < 0.0) {
        return false;
    }
    if (interval == 0.0) {
        *out = 0.0;
        return true;
    }
    double remainder = fmod(position, interval);
    if (remainder < 0.0) remainder += interval;
    double advance = interval - remainder;
    /* CSS Text 3 §4.2: advance to the next tab stop; if that is less than 0.5ch, advance to the subsequent stop. */
    if (advance < minimum) advance += interval;
    if (!isfinite(advance) || advance <= 0.0) return false;
    *out = advance;
    return true;
}

float lp_measurer_measure_ch(LpTextMeasurer *tm, const LpComputedStyle *cs) {
    if (!tm || !cs || tm->failure != LP_NATIVE_READY ||
        !tm->callbacks.measure_text || !tm->callbacks.font_metrics) {
        return 0.0f;
    }
    if (!isfinite(cs->font_size) || cs->font_size <= 0.0f ||
        !isfinite(tm->font_scale) || tm->font_scale <= 0.0f) {
        return 0.0f;
    }
    LpComputedStyle probe = *cs;
    probe.letter_spacing = 0.0f;
    probe.word_spacing = 0.0f;
    probe.white_space = LP_WS_NOWRAP;
    probe.text_overflow_ellipsis = false;
    probe.line_clamp = 0;
    probe.text_transform = LP_TT_NONE;
    probe.text_align = LP_TA_LEFT;
    probe.text_decoration = 0;
    probe.decorations_in_effect = 0;
    probe.break_anywhere = false;
    probe.tab_size = 8.0f;
    probe.tab_size_is_length = false;
    probe.text_indent = lp_len_px(0.0f);

    LpNativeTypography typo;
    LpNativeError local_err = {0};
    LpNativeStatus st = lp_measurer_typography(tm, &probe, &typo, &local_err);
    if (st != LP_NATIVE_READY) {
        tm->failure = st;
        tm->error = local_err;
        return 0.0f;
    }
    static const unsigned char zero_ch[1] = { '0' };
    LpNativeTextRequest tr = {
        .text = { zero_ch, 1 },
        .style = &probe,
        .font_css_px = typo.font_css_px,
        .line_height_css_px = typo.line_height_css_px,
        .half_leading_css_px = typo.half_leading_css_px,
        .max_width_css_px = INFINITY,
        .max_lines = 0,
        .viewport = tm->viewport
    };
    LpNativeShapedText shaped = {0};
    st = tm->callbacks.measure_text(tm->callbacks.context, &tr, &shaped, &local_err);
    if (st != LP_NATIVE_READY) {
        tm->failure = st;
        tm->error = local_err;
        return 0.0f;
    }
    if (!isfinite(shaped.logical_width_css_px) || shaped.logical_width_css_px <= 0.0f) {
        return 0.0f;
    }
    return shaped.logical_width_css_px / tm->font_scale;
}

float lp_measurer_line_height(LpTextMeasurer *tm, const LpComputedStyle *cs) {
    float font_px = fmaxf(1.0f, cs->font_size * (tm ? tm->font_scale : 1.0f));
    if (cs && cs->line_height_kind == LP_LH_NORMAL && tm && tm->callbacks.font_metrics) {
        LpNativeFontRequest fr = { .style = cs, .font_css_px = font_px, .viewport = tm->viewport };
        LpNativeFontMetrics fm = {0};
        LpNativeError err = {0};
        if (tm->callbacks.font_metrics(tm->callbacks.context, &fr, &fm, &err) == LP_NATIVE_READY &&
            isfinite(fm.normal_line_height_css_px) && fm.normal_line_height_css_px > 0.0f) {
            return fm.normal_line_height_css_px;
        }
    }
    return lp_computed_line_height_px(cs, font_px);
}

LpNativeStatus lp_measurer_typography(LpTextMeasurer *tm, const LpComputedStyle *cs,
 LpNativeTypography *out, LpNativeError *error) {
    if(!tm || !cs || !out) return LP_NATIVE_INVALID_INPUT;
    float font_px_k=fmaxf(1.0f,cs->font_size*tm->font_scale);
    float target_lh=lp_computed_line_height_px(cs,font_px_k);
    if(!isfinite(cs->font_size)||cs->font_size<0||!isfinite(tm->font_scale)||tm->font_scale<=0||
       !isfinite(font_px_k)||!isfinite(target_lh)||target_lh<0) return LP_NATIVE_INVALID_METRICS;
    LpNativeFontRequest fr={.style=cs,.font_css_px=font_px_k,.viewport=tm->viewport};
    LpNativeFontMetrics fm={0};
    LpNativeStatus status=tm->callbacks.font_metrics(tm->callbacks.context,&fr,&fm,error);
    if(status!=LP_NATIVE_READY)return status;
    if(!isfinite(fm.ascent_css_px)||!isfinite(fm.descent_css_px)||fm.ascent_css_px<0||fm.descent_css_px<0||
       !isfinite(fm.ascent_css_px+fm.descent_css_px)||fm.ascent_css_px+fm.descent_css_px<=0)
        return LP_NATIVE_INVALID_METRICS;
    if (cs->line_height_kind == LP_LH_NORMAL &&
        isfinite(fm.normal_line_height_css_px) && fm.normal_line_height_css_px > 0.0f) {
        target_lh = fm.normal_line_height_css_px;
    }
    float half_lead=0.5f*(target_lh-fm.ascent_css_px-fm.descent_css_px);
    if(!isfinite(half_lead))return LP_NATIVE_INVALID_METRICS;
    *out=(LpNativeTypography){font_px_k,target_lh,fm.ascent_css_px,fm.descent_css_px,half_lead};
    return LP_NATIVE_READY;
}

void lp_measurer_measure(LpTextMeasurer *tm,
                         const char *utf8_transformed,
                         const LpComputedStyle *cs,
                         float max_width_px,
                         int32_t max_lines,
                         LpTextMetrics *out) {
    memset(out, 0, sizeof(*out));
    if (!tm || tm->failure != LP_NATIVE_READY || !utf8_transformed || !*utf8_transformed) return;

    /* LRU lookup. The max width only matters when Pango would apply it (wrapping or ellipsizing);
     * otherwise the bucket is +inf so unbounded measurements share one entry. Measurements are made
     * at the bucketed width (0.25px granularity) so a cached value is exact for its key. */
    bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
    bool indent_nonzero = lp_text_indent_is_nonzero(cs);
    bool width_matters = isfinite(max_width_px) && max_width_px >= 0.0f && (wraps || cs->text_overflow_ellipsis);
    float bucket = width_matters ? lp_text_width_bucket(max_width_px) : INFINITY;
    /* Reuse intrinsic metrics only when the whole text fits. This avoids storing
     * redundant width variants for every row while preserving wrapped/ellipsis keys. */
    if (width_matters && !indent_nonzero) {
        LpTextMetrics natural;
        lp_measurer_measure(tm, utf8_transformed, cs, INFINITY, max_lines, &natural);
        if (natural.width <= bucket) {
            *out = natural;
            out->width = fminf(out->width, max_width_px);
            out->last_line_width = out->width;
            return;
        }
    }
    int32_t eff_clamp = max_lines > 0 ? max_lines : cs->line_clamp;
    float font_px_k = fmaxf(1.0f, cs->font_size * tm->font_scale);
    uint8_t td_k = cs->decorations_in_effect ? cs->decorations_in_effect : cs->text_decoration;
    bool use_lru = fabsf(cs->word_spacing) <= 1e-4f && !strchr(utf8_transformed, '\t') && !indent_nonzero &&
                   cs->font_variant_numeric == 0 && cs->font_variant_caps == LP_FVC_NORMAL &&
                   cs->font_variant_ligatures == 0 && cs->font_variant_position == LP_FVP_NORMAL &&
                   cs->font_variant_east_asian == 0 && cs->font_kerning == LP_FKERN_AUTO &&
                   cs->font_optical_sizing == LP_FOS_AUTO && cs->font_synthesis_weight == LP_FSYN_AUTO &&
                   cs->font_synthesis_style == LP_FSYN_AUTO && cs->font_synthesis_small_caps == LP_FSYN_AUTO &&
                   fabsf(cs->font_stretch - 100.0f) <= 1e-3f &&
                   cs->font_feature_count == 0 && cs->font_variation_count == 0 &&
                   cs->hyphens == LP_HYPHENS_MANUAL && cs->line_break == LP_LINE_BREAK_AUTO &&
                   cs->font_size_adjust_kind == LP_FSA_NONE &&
                   !cs->hyphenate_character_custom &&
                   cs->unicode_bidi == LP_UBIDI_NORMAL;
    LpTextKey key = {
        .text = utf8_transformed,
        .font_family = cs->font_family,
        .font_size = font_px_k,
        .font_weight = cs->font_weight,
        .letter_spacing = cs->letter_spacing,
        .max_width_bucket = bucket,
        .style_bits = (cs->italic ? 1u : 0u) | ((uint32_t)cs->white_space << 1) |
                      (cs->text_overflow_ellipsis ? 0x20u : 0u) | ((uint32_t)cs->text_align << 6) |
                      ((uint32_t)td_k << 10) | (cs->break_anywhere ? 0x4000u : 0u),
        .line_height_px = lp_computed_line_height_px(cs, font_px_k),
        .max_lines = eff_clamp
    };
    LpTextVal cached;
    if (use_lru && lp_text_lru_get(&tm->cache, &key, &cached) && cached.lines <= 1) {
        float cw_ = cached.width;
        if (isfinite(max_width_px) && cw_ > max_width_px) cw_ = max_width_px;
        out->width = fmaxf(0.0f, cw_);
        out->height = cached.height;
        out->lines = cached.lines;
        out->half_leading = cached.half_leading;
        out->last_line_width = out->width;
        return;
    }
    float measure_w = bucket; /* unbounded keys must retain unbounded metrics */

    LpNativeTypography typography;
    LpNativeStatus status=lp_measurer_typography(tm,cs,&typography,&tm->error);
    if(status!=LP_NATIVE_READY){tm->failure=status;return;}
    float target_lh=typography.line_height_css_px;
    float half_lead=typography.half_leading_css_px;
    LpNativeTextRequest tr = { .text={(const unsigned char *)utf8_transformed,strlen(utf8_transformed)},
        .style=cs,.font_css_px=font_px_k,.line_height_css_px=target_lh,.half_leading_css_px=half_lead,
        .max_width_css_px=measure_w,.max_lines=eff_clamp,.viewport=tm->viewport };
    LpNativeShapedText shaped = {0};
    status = tm->callbacks.measure_text(tm->callbacks.context,&tr,&shaped,&tm->error);
    if (status != LP_NATIVE_READY) { tm->failure=status; return; }
    if (!isfinite(shaped.logical_width_css_px) || !isfinite(shaped.logical_height_css_px) ||
        !isfinite(shaped.last_line_width_css_px) || shaped.logical_width_css_px<0 ||
        shaped.logical_height_css_px<0 || shaped.last_line_width_css_px<0 || shaped.lines<1) {
        tm->failure=LP_NATIVE_INVALID_METRICS; return;
    }
    int line_cnt=shaped.lines;
    if (eff_clamp>0 && line_cnt>eff_clamp) line_cnt=eff_clamp;
    float w=ceilf(shaped.logical_width_css_px);
    if (isfinite(measure_w) && w>measure_w) w=measure_w;
    float last_w=line_cnt>1 ? ceilf(shaped.last_line_width_css_px) : fmaxf(0.0f,w);
    float pango_h=shaped.logical_height_css_px+2.0f*half_lead;
    float css_h=(float)line_cnt*target_lh;

    LpTextVal val = {
        .width = fmaxf(0.0f, w),
        .height = fmaxf(0.0f, fmaxf(css_h, ceilf(pango_h - 0.05f))),
        .lines = line_cnt,
        .half_leading = half_lead
    };
    if (use_lru) lp_text_lru_put(&tm->cache, &key, &val);

    if (isfinite(max_width_px) && w > max_width_px) w = max_width_px;
    out->width = fmaxf(0.0f, w);
    out->height = val.height;
    out->lines = line_cnt;
    out->half_leading = half_lead;
    out->last_line_width = fminf(last_w, out->width);
}

void lp_measurer_cache_stats(const LpTextMeasurer *tm, LpTextCacheStats *out) {
    memset(out, 0, sizeof(*out));
    if (!tm) return;
    out->hits = tm->cache.hits;
    out->misses = tm->cache.misses;
    out->evictions = tm->cache.evictions;
    out->entries = tm->cache.count;
    out->capacity = tm->cache.capacity;
}

void lp_measurer_cache_reset(LpTextMeasurer *tm) {
    if (!tm) return;
    lp_text_lru_clear(&tm->cache);
    tm->cache.hits = 0;
    tm->cache.misses = 0;
    tm->cache.evictions = 0;
}

float lp_measurer_min_content_width(LpTextMeasurer *tm,
                                    const char *utf8_transformed,
                                    const LpComputedStyle *cs) {
    if (!tm || !utf8_transformed || !*utf8_transformed) return 0.0f;
    if (cs->white_space == LP_WS_NOWRAP || cs->white_space == LP_WS_PRE) {
        LpTextMetrics m;
        lp_measurer_measure(tm, utf8_transformed, cs, INFINITY, 0, &m);
        return m.width;
    }
    LpComputedStyle word_cs = *cs;
    word_cs.text_indent = lp_len_px(0.0f);
    float first_indent = lp_text_indent_has_pct(cs) ? 0.0f : fmaxf(0.0f, lp_resolve_text_indent(cs, 0.0f));
    if (cs->break_anywhere) {
        float best = 0.0f;
        bool is_first = true;
        const unsigned char *p = (const unsigned char *)utf8_transformed;
        while (*p) {
            if (isspace(*p)) { p++; continue; }
            size_t clen = 1;
            if ((*p & 0xE0u) == 0xC0u) clen = 2;
            else if ((*p & 0xF0u) == 0xE0u) clen = 3;
            else if ((*p & 0xF8u) == 0xF0u) clen = 4;
            char ch_buf[8];
            size_t k = 0;
            while (k < clen && p[k]) { ch_buf[k] = (char)p[k]; k++; }
            ch_buf[k] = '\0';
            p += k;
            LpTextMetrics m;
            lp_measurer_measure(tm, ch_buf, &word_cs, INFINITY, 0, &m);
            float w = m.width + (is_first ? first_indent : 0.0f);
            is_first = false;
            if (w > best) best = w;
        }
        return best;
    }
    /* CSS Text 3/4: under hyphens: auto/manual, soft-hyphen opportunities (author U+00AD and
     * multi-locale Liang points) allow breaking inside a word for min-content sizing. */
    char *hy_buf = NULL;
    const char *src = utf8_transformed;
    if (cs->hyphens == LP_HYPHENS_AUTO) {
        size_t in_len = strlen(utf8_transformed);
        size_t need = lp_text_prepare_hyphens_ex(utf8_transformed, in_len, (uint8_t)cs->hyphens,
                                                 cs->lang,
                                                 cs->hyphenate_limit_word,
                                                 cs->hyphenate_limit_before,
                                                 cs->hyphenate_limit_after,
                                                 NULL, 0);
        if (need > in_len) {
            hy_buf = (char *)malloc(need + 1);
            if (!hy_buf) { tm->failure = LP_NATIVE_RESOURCE_FAILURE; return 0.0f; }
            lp_text_prepare_hyphens_ex(utf8_transformed, in_len, (uint8_t)cs->hyphens,
                                       cs->lang,
                                       cs->hyphenate_limit_word,
                                       cs->hyphenate_limit_before,
                                       cs->hyphenate_limit_after,
                                       hy_buf, need + 1);
            src = hy_buf;
        }
    }
    const char *hc = (cs->hyphenate_character_custom) ? cs->hyphenate_character : "-";
    size_t hc_len = strlen(hc);
    bool split_shy = (cs->hyphens != LP_HYPHENS_NONE);
    LpComputedStyle seg_cs = word_cs;
    seg_cs.hyphens = LP_HYPHENS_NONE;

    /* Measure longest unbreakable token (whitespace-delimited word, or soft-hyphen syllable) */
    float best = 0.0f;
    bool is_first = true;
    const char *p = src;
    char word_buf[256];
    while (*p) {
        while (*p && isspace((unsigned char)*p)) p++;
        if (!*p) break;
        const char *ws = p;
        while (*p && !isspace((unsigned char)*p)) p++;
        const char *we = p;
        if (!split_shy) {
            size_t len = (size_t)(we - ws);
            char *tmp = len < sizeof(word_buf) ? word_buf : malloc(len + 1);
            if (!tmp) { tm->failure=LP_NATIVE_RESOURCE_FAILURE; break; }
            memcpy(tmp, ws, len);
            tmp[len] = '\0';
            LpTextMetrics m;
            lp_measurer_measure(tm, tmp, &word_cs, INFINITY, 0, &m);
            float w = m.width + (is_first ? first_indent : 0.0f);
            is_first = false;
            if (w > best) best = w;
            if (tmp != word_buf) free(tmp);
        } else {
            const char *seg = ws;
            while (seg < we) {
                const char *q = seg;
                bool has_shy = false;
                while (q < we) {
                    if (q + 1 < we && (unsigned char)q[0] == 0xC2u && (unsigned char)q[1] == 0xADu) {
                        has_shy = true;
                        break;
                    }
                    q++;
                }
                size_t slen = (size_t)(q - seg);
                size_t total = slen + (has_shy ? hc_len : 0u);
                if (total > 0) {
                    char *tmp = total < sizeof(word_buf) ? word_buf : malloc(total + 1);
                    if (!tmp) { tm->failure=LP_NATIVE_RESOURCE_FAILURE; break; }
                    memcpy(tmp, seg, slen);
                    if (has_shy && hc_len > 0) memcpy(tmp + slen, hc, hc_len);
                    tmp[total] = '\0';
                    LpTextMetrics m;
                    lp_measurer_measure(tm, tmp, &seg_cs, INFINITY, 0, &m);
                    float w = m.width + (is_first ? first_indent : 0.0f);
                    is_first = false;
                    if (w > best) best = w;
                    if (tmp != word_buf) free(tmp);
                }
                seg = has_shy ? (q + 2) : we;
            }
            if (tm->failure != LP_NATIVE_READY) break;
        }
    }
    free(hy_buf);
    return best;
}

float lp_measurer_balance_width(LpTextMeasurer *tm,
                                const char *utf8_transformed,
                                const LpComputedStyle *cs,
                                float max_width_px,
                                int32_t max_lines) {
    if (!tm || tm->failure != LP_NATIVE_READY || !utf8_transformed || !*utf8_transformed || !cs)
        return 0.0f;
    if (cs->text_wrap_style != LP_TWS_BALANCE) return 0.0f;
    if (cs->white_space == LP_WS_NOWRAP || cs->white_space == LP_WS_PRE) return 0.0f;
    if (cs->text_align == LP_TA_JUSTIFY) return 0.0f;
    if (!isfinite(max_width_px) || max_width_px <= 1.0f) return 0.0f;

    LpComputedStyle plain = *cs;
    plain.line_clamp = 0;
    int32_t eff_clamp = max_lines > 0 ? max_lines : cs->line_clamp;

    LpTextMetrics base;
    lp_measurer_measure(tm, utf8_transformed, &plain, max_width_px, 0, &base);
    if (tm->failure != LP_NATIVE_READY) return 0.0f;
    if (eff_clamp > 0 && base.lines > eff_clamp) return 0.0f;
    /* Match Blink ParagraphLineBreaker::kMaxLinesToBalance = 6. */
    if (base.lines < 2 || base.lines > 6) return 0.0f;

    float min_w = lp_measurer_min_content_width(tm, utf8_transformed, &plain);
    if (tm->failure != LP_NATIVE_READY) return 0.0f;
    float lo = fmaxf(1.0f, fminf(min_w, max_width_px));
    float hi = max_width_px;
    if (lo >= hi - 0.5f) return 0.0f;

    float best = hi;
    for (int iter = 0; iter < 12 && (hi - lo) > 0.25f; iter++) {
        float mid = 0.5f * (lo + hi);
        LpTextMetrics probe;
        lp_measurer_measure(tm, utf8_transformed, &plain, mid, 0, &probe);
        if (tm->failure != LP_NATIVE_READY) return 0.0f;
        if (probe.lines <= base.lines) {
            best = mid;
            hi = mid;
        } else {
            lo = mid;
        }
    }

    float snapped = lp_text_width_bucket(best) + 0.25f;
    if (snapped > max_width_px) snapped = max_width_px;
    LpTextMetrics verify;
    lp_measurer_measure(tm, utf8_transformed, &plain, snapped, 0, &verify);
    if (tm->failure != LP_NATIVE_READY || verify.lines > base.lines) return 0.0f;
    if (snapped >= max_width_px - 0.5f) return 0.0f;
    return snapped;
}

char *lp_measurer_pretty_text(LpTextMeasurer *tm,
                              const char *utf8_transformed,
                              const LpComputedStyle *cs,
                              float max_width_px,
                              int32_t max_lines) {
    if (!tm || tm->failure != LP_NATIVE_READY || !utf8_transformed || !*utf8_transformed || !cs)
        return NULL;
    if (cs->text_wrap_style != LP_TWS_PRETTY) return NULL;
    if (cs->white_space == LP_WS_NOWRAP || cs->white_space == LP_WS_PRE) return NULL;
    if (cs->text_align == LP_TA_JUSTIFY) return NULL;
    if (fabsf(cs->word_spacing) > 1e-4f) return NULL;
    if (!isfinite(max_width_px) || max_width_px <= 1.0f) return NULL;

    LpComputedStyle plain = *cs;
    plain.line_clamp = 0;
    int32_t eff_clamp = max_lines > 0 ? max_lines : cs->line_clamp;

    LpTextMetrics base;
    lp_measurer_measure(tm, utf8_transformed, &plain, max_width_px, 0, &base);
    if (tm->failure != LP_NATIVE_READY) return NULL;
    if (eff_clamp > 0 && base.lines > eff_clamp) return NULL;
    if (base.lines < 2) return NULL;
    if (base.last_line_width <= 0.0f || base.last_line_width >= max_width_px * 0.40f) return NULL;

    size_t len = strlen(utf8_transformed);
    size_t end = len;
    while (end > 0 && utf8_transformed[end - 1] == ' ') end--;
    if (end == 0) return NULL;

    /* Find the ASCII space separating the final word from the penultimate word in the last paragraph. */
    size_t sp = end;
    while (sp > 0 && utf8_transformed[sp - 1] != ' ' && utf8_transformed[sp - 1] != '\n') sp--;
    if (sp == 0 || utf8_transformed[sp - 1] != ' ') return NULL;
    size_t last_sp = sp - 1;
    if (last_sp == 0 || utf8_transformed[last_sp - 1] == ' ' || utf8_transformed[last_sp - 1] == '\n')
        return NULL;

    /* Confirm the last line actually consists of just this single orphan word. */
    LpTextMetrics last_word_m;
    lp_measurer_measure(tm, utf8_transformed + sp, &plain, INFINITY, 0, &last_word_m);
    if (tm->failure != LP_NATIVE_READY) return NULL;
    if (fabsf(base.last_line_width - last_word_m.width) > 2.5f) return NULL;

    /* Replace the single ASCII space at last_sp with UTF-8 U+00A0 (NO-BREAK SPACE). */
    char *cand = (char *)malloc(len + 2);
    if (!cand) { tm->failure = LP_NATIVE_RESOURCE_FAILURE; return NULL; }
    memcpy(cand, utf8_transformed, last_sp);
    cand[last_sp] = (char)0xC2;
    cand[last_sp + 1] = (char)0xA0;
    memcpy(cand + last_sp + 2, utf8_transformed + last_sp + 1, len - last_sp);

    LpTextMetrics cm;
    lp_measurer_measure(tm, cand, &plain, max_width_px, 0, &cm);
    if (tm->failure != LP_NATIVE_READY ||
        cm.lines != base.lines ||
        cm.last_line_width <= base.last_line_width + 1.0f ||
        cm.width > max_width_px + 0.5f) {
        free(cand);
        return NULL;
    }
    return cand;
}


LpTextMeasurer *lp_measurer_create_callbacks(const LpNativeHostCallbacks *cb,float scale) {
    if(!cb || !cb->font_metrics || !cb->measure_text || !isfinite(scale) || scale<=0 ||
       (!!cb->retain_context != !!cb->release_context)) return NULL;
    LpTextMeasurer *tm=calloc(1,sizeof(*tm)); if(!tm) return NULL;
    tm->callbacks=*cb; tm->font_scale=scale; tm->density=1;
    if(!lp_text_lru_init(&tm->cache,LP_TEXT_LRU_CAPACITY)){free(tm);return NULL;}
    if(cb->retain_context && !cb->retain_context(cb->context)) { lp_text_lru_free(&tm->cache);free(tm); return NULL; }
    return tm;
}
void lp_measurer_destroy_callbacks(LpTextMeasurer *tm) {
    if(!tm) return;
    lp_text_lru_free(&tm->cache);
    if(tm->callbacks.release_context) tm->callbacks.release_context(tm->callbacks.context);
    free(tm);
}
LpNativeStatus lp_measurer_measure_span(LpTextMeasurer *tm,LpElementString text,
 const LpComputedStyle *style,float width,int32_t lines,LpTextMetrics *out,LpNativeError *err) {
    if(!tm || !style || !out || (text.length && !text.data) || isnan(width) || width<0 || lines<0)
        return LP_NATIVE_INVALID_INPUT;
    if(text.length && memchr(text.data,0,text.length)) return LP_NATIVE_UNSUPPORTED_NUL;
    if(text.length==SIZE_MAX) return LP_NATIVE_RESOURCE_FAILURE;
    char *copy=malloc(text.length+1); if(!copy) return LP_NATIVE_RESOURCE_FAILURE;
    if(text.length) memcpy(copy,text.data,text.length);
    copy[text.length]=0; tm->failure=LP_NATIVE_READY;
    LpTextMetrics candidate;
    lp_measurer_measure(tm,copy,style,width,lines,&candidate);
    free(copy);
    if(tm->failure!=LP_NATIVE_READY) { if(err) *err=tm->error; return tm->failure; }
    *out=candidate; return LP_NATIVE_READY;
}
