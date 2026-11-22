/*
 * Lakeport Desktop (Linux C11) — GTK/Cairo/Pango-free pure helpers (see lp_native_pure.h).
 */
#if !defined(__APPLE__) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#include "lp_native_pure.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/* ==============================================================================================
 * 1. LRU text-measurement cache
 * ============================================================================================== */

float lp_text_width_bucket(float max_width_px) {
    if (!isfinite(max_width_px) || max_width_px < 0.0f) return INFINITY;
    return roundf(max_width_px * 4.0f) / 4.0f;
}

static uint64_t fnv1a(const uint8_t *p, size_t n) {
    uint64_t h = 1469598103934665603ULL;
    for (size_t i = 0; i < n; i++) {
        h ^= (uint64_t)p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static float canon_f(float v) {
    if (v == 0.0f) return 0.0f; /* folds -0 */
    if (isnan(v)) return NAN;
    return v;
}

/* Serialises the key into a malloc'd buffer: text \0 family \0 <binary fields> */
static char *serialise_key(const LpTextKey *k, size_t *out_len) {
    const char *t = k->text ? k->text : "";
    const char *f = k->font_family ? k->font_family : "";
    size_t tl = strlen(t), fl = strlen(f);
    float fs = canon_f(k->font_size), ls = canon_f(k->letter_spacing);
    float mb = canon_f(k->max_width_bucket), lh = canon_f(k->line_height_px);
    size_t n = tl + 1 + fl + 1 + sizeof(float) * 4 + sizeof(int32_t) * 2 + sizeof(uint32_t);
    char *buf = (char *)malloc(n);
    if (!buf) return NULL;
    char *p = buf;
    memcpy(p, t, tl + 1); p += tl + 1;
    memcpy(p, f, fl + 1); p += fl + 1;
    memcpy(p, &fs, sizeof(float)); p += sizeof(float);
    memcpy(p, &ls, sizeof(float)); p += sizeof(float);
    memcpy(p, &mb, sizeof(float)); p += sizeof(float);
    memcpy(p, &lh, sizeof(float)); p += sizeof(float);
    memcpy(p, &k->font_weight, sizeof(int32_t)); p += sizeof(int32_t);
    memcpy(p, &k->max_lines, sizeof(int32_t)); p += sizeof(int32_t);
    memcpy(p, &k->style_bits, sizeof(uint32_t)); p += sizeof(uint32_t);
    *out_len = (size_t)(p - buf);
    return buf;
}

bool lp_text_lru_init(LpTextLru *c, uint32_t capacity) {
    memset(c, 0, sizeof(*c));
    if (capacity == 0) capacity = LP_TEXT_LRU_CAPACITY;
    uint32_t bc = 1;
    while (bc < capacity * 2u) bc <<= 1;
    c->slots = (LpTextLruEntry *)calloc(capacity, sizeof(LpTextLruEntry));
    c->buckets = (int32_t *)malloc(bc * sizeof(int32_t));
    if (!c->slots || !c->buckets) {
        free(c->slots);
        free(c->buckets);
        memset(c, 0, sizeof(*c));
        return false;
    }
    for (uint32_t i = 0; i < bc; i++) c->buckets[i] = -1;
    c->capacity = capacity;
    c->bucket_count = bc;
    c->head = -1;
    c->tail = -1;
    return true;
}

void lp_text_lru_clear(LpTextLru *c) {
    if (!c->slots) return;
    for (uint32_t i = 0; i < c->capacity; i++) {
        free(c->slots[i].key);
        memset(&c->slots[i], 0, sizeof(LpTextLruEntry));
    }
    for (uint32_t i = 0; i < c->bucket_count; i++) c->buckets[i] = -1;
    c->count = 0;
    c->head = -1;
    c->tail = -1;
}

void lp_text_lru_free(LpTextLru *c) {
    if (!c) return;
    lp_text_lru_clear(c);
    free(c->slots);
    free(c->buckets);
    memset(c, 0, sizeof(*c));
}

static void lru_unlink(LpTextLru *c, int32_t i) {
    LpTextLruEntry *e = &c->slots[i];
    if (e->prev >= 0) c->slots[e->prev].next = e->next; else c->head = e->next;
    if (e->next >= 0) c->slots[e->next].prev = e->prev; else c->tail = e->prev;
    e->prev = e->next = -1;
}

static void lru_push_front(LpTextLru *c, int32_t i) {
    LpTextLruEntry *e = &c->slots[i];
    e->prev = -1;
    e->next = c->head;
    if (c->head >= 0) c->slots[c->head].prev = i;
    c->head = i;
    if (c->tail < 0) c->tail = i;
}

static int32_t lru_find(const LpTextLru *c, uint64_t h, const char *key, size_t klen) {
    int32_t i = c->buckets[h & (c->bucket_count - 1u)];
    while (i >= 0) {
        const LpTextLruEntry *e = &c->slots[i];
        if (e->hash == h && e->key_len == klen && memcmp(e->key, key, klen) == 0) return i;
        i = e->chain;
    }
    return -1;
}

static void chain_remove(LpTextLru *c, int32_t idx) {
    uint32_t b = (uint32_t)(c->slots[idx].hash & (c->bucket_count - 1u));
    int32_t *pp = &c->buckets[b];
    while (*pp >= 0) {
        if (*pp == idx) {
            *pp = c->slots[idx].chain;
            c->slots[idx].chain = -1;
            return;
        }
        pp = &c->slots[*pp].chain;
    }
}

float lp_box_outer_size(float size, float padding_border, bool border_box) {
    return border_box ? fmaxf(size, padding_border) : size + padding_border;
}

bool lp_text_lru_get(LpTextLru *c, const LpTextKey *k, LpTextVal *out) {
    if (!c || !c->slots) return false;
    size_t klen = 0;
    char *key = serialise_key(k, &klen);
    if (!key) return false;
    uint64_t h = fnv1a((const uint8_t *)key, klen);
    int32_t i = lru_find(c, h, key, klen);
    free(key);
    if (i < 0) {
        c->misses++;
        return false;
    }
    c->hits++;
    if (c->head != i) {
        lru_unlink(c, i);
        lru_push_front(c, i);
    }
    *out = c->slots[i].val;
    return true;
}

void lp_text_lru_put(LpTextLru *c, const LpTextKey *k, const LpTextVal *v) {
    if (!c || !c->slots) return;
    size_t klen = 0;
    char *key = serialise_key(k, &klen);
    if (!key) return;
    uint64_t h = fnv1a((const uint8_t *)key, klen);
    int32_t i = lru_find(c, h, key, klen);
    if (i >= 0) {
        free(key);
        c->slots[i].val = *v;
        if (c->head != i) {
            lru_unlink(c, i);
            lru_push_front(c, i);
        }
        return;
    }
    if (c->count < c->capacity) {
        i = (int32_t)c->count++;
    } else {
        i = c->tail; /* evict least recently used */
        lru_unlink(c, i);
        chain_remove(c, i);
        free(c->slots[i].key);
        c->evictions++;
    }
    LpTextLruEntry *e = &c->slots[i];
    e->hash = h;
    e->key = key;
    e->key_len = klen;
    e->val = *v;
    e->used = true;
    uint32_t b = (uint32_t)(h & (c->bucket_count - 1u));
    e->chain = c->buckets[b];
    c->buckets[b] = i;
    lru_push_front(c, i);
}

/* ==============================================================================================
 * 2. Stable order sort
 * ============================================================================================== */

void lp_stable_order_perm(const int32_t *orders, size_t n, size_t *perm) {
    for (size_t i = 0; i < n; i++) perm[i] = i;
    if (n < 2) return;
    size_t *tmp = (size_t *)malloc(n * sizeof(size_t));
    if (!tmp) {
        /* Insertion sort fallback (stable) */
        for (size_t i = 1; i < n; i++) {
            size_t v = perm[i];
            size_t j = i;
            while (j > 0 && orders[perm[j - 1]] > orders[v]) { perm[j] = perm[j - 1]; j--; }
            perm[j] = v;
        }
        return;
    }
    for (size_t width = 1; width < n; width *= 2) {
        for (size_t lo = 0; lo < n; lo += 2 * width) {
            size_t mid = lo + width < n ? lo + width : n;
            size_t hi = lo + 2 * width < n ? lo + 2 * width : n;
            size_t a = lo, b = mid, k = lo;
            while (a < mid && b < hi) {
                if (orders[perm[b]] < orders[perm[a]]) tmp[k++] = perm[b++];
                else tmp[k++] = perm[a++];
            }
            while (a < mid) tmp[k++] = perm[a++];
            while (b < hi) tmp[k++] = perm[b++];
        }
        memcpy(perm, tmp, n * sizeof(size_t));
    }
    free(tmp);
}

/* ==============================================================================================
 * 3. position: sticky
 * ============================================================================================== */

float lp_sticky_clamp_start(float in_flow, float scroll, float inset, float parent_content_end, float box_size) {
    if (!(scroll > 0.0f)) return in_flow;
    float v = fmaxf(in_flow, scroll + inset);
    float limit = parent_content_end - box_size;
    if (isfinite(limit)) v = fminf(v, limit);
    return v;
}

float lp_sticky_clamp_end(float in_flow, float scroll, float view_size, float inset,
                          float parent_content_start, float box_size) {
    float v = fminf(in_flow, scroll + view_size - inset - box_size);
    if (isfinite(parent_content_start)) v = fmaxf(v, parent_content_start);
    return v;
}

/* ==============================================================================================
 * 4. Grid auto-repeat
 * ============================================================================================== */

int lp_grid_auto_repeat_count(float avail, float gap, float fixed_sum, int fixed_count,
                              float pattern_sum, int pattern_count, int max_reps) {
    if (max_reps < 1) max_reps = 1;
    if (!isfinite(avail) || pattern_count <= 0) return 1;
    if (!isfinite(gap) || gap < 0.0f) gap = 0.0f;
    float per = pattern_sum + gap * (float)pattern_count;
    if (!(per > 0.0f)) return 1;
    float room = avail - fixed_sum - gap * (float)fixed_count + gap;
    /* tolerance for float rounding: (avail + gap) / (W + gap) exact multiples */
    float r = floorf(room / per + 1e-4f);
    if (!(r >= 1.0f)) return 1;
    if (r > (float)max_reps) return max_reps;
    return (int)r;
}

size_t lp_grid_autofit_compact(const bool *occupied, const bool *in_auto, size_t C, int *map) {
    size_t k = 0;
    for (size_t i = 0; i < C; i++) {
        if (in_auto[i] && !occupied[i]) map[i] = -1;
        else map[i] = (int)k++;
    }
    if (k == 0 && C > 0) {
        map[0] = 0;
        k = 1;
    }
    return k;
}

/* ==============================================================================================
 * 5. align-content distribution
 * ============================================================================================== */

void lp_align_content_distribute(LpAlignContentMode mode, float free_space, size_t lines,
                                 float *out_start, float *out_between, float *out_stretch_each) {
    float start = 0.0f, between = 0.0f, stretch = 0.0f;
    float f = isfinite(free_space) ? free_space : 0.0f;
    float L = (float)(lines > 0 ? lines : 1);
    switch (mode) {
    case LP_AC_START:
        break;
    case LP_AC_END:
        start = f;
        break;
    case LP_AC_CENTER:
        start = f * 0.5f;
        break;
    case LP_AC_SPACE_BETWEEN:
        if (f > 0.0f && lines > 1) between = f / (L - 1.0f);
        break;
    case LP_AC_SPACE_AROUND:
        if (f > 0.0f) { between = f / L; start = between * 0.5f; }
        else start = f * 0.5f;
        break;
    case LP_AC_SPACE_EVENLY:
        if (f > 0.0f) { between = f / (L + 1.0f); start = between; }
        else start = f * 0.5f;
        break;
    case LP_AC_NORMAL:
    case LP_AC_STRETCH:
    default:
        if (f > 0.0f) stretch = f / L;
        break;
    }
    if (out_start) *out_start = start;
    if (out_between) *out_between = between;
    if (out_stretch_each) *out_stretch_each = stretch;
}

/* ==============================================================================================
 * 6. Viewport culling
 * ============================================================================================== */

LpCullRect lp_cull_rect(float scroll_x, float scroll_y, float client_w, float client_h) {
    LpCullRect r;
    float cw = fmaxf(0.0f, client_w), ch = fmaxf(0.0f, client_h);
    r.x0 = scroll_x - cw;
    r.x1 = scroll_x + 2.0f * cw;
    r.y0 = scroll_y - ch;
    r.y1 = scroll_y + 2.0f * ch;
    return r;
}

bool lp_cull_intersects(const LpCullRect *r, float x, float y, float w, float h) {
    if (!r) return true;
    float ww = fmaxf(0.0f, w), hh = fmaxf(0.0f, h);
    return x <= r->x1 && x + ww >= r->x0 && y <= r->y1 && y + hh >= r->y0;
}

/* ==============================================================================================
 * 7. Gradient colour-stop fix-up
 * ============================================================================================== */

void lp_gradient_fixup(const bool *has, const float *frac, size_t n, float *out) {
    if (n == 0) return;
    bool pos_known[64];
    size_t m = n < 64 ? n : 64;
    for (size_t i = 0; i < m; i++) {
        pos_known[i] = has[i] && isfinite(frac[i]);
        out[i] = pos_known[i] ? frac[i] : 0.0f;
    }
    if (!pos_known[0]) { out[0] = 0.0f; pos_known[0] = true; }
    if (!pos_known[m - 1]) { out[m - 1] = (m == 1) ? 0.0f : 1.0f; pos_known[m - 1] = true; }
    /* Monotone clamp of positioned stops */
    float running = out[0];
    for (size_t i = 1; i < m; i++) {
        if (!pos_known[i]) continue;
        if (out[i] < running) out[i] = running;
        running = out[i];
    }
    /* Evenly distribute unpositioned runs between positioned neighbours */
    size_t last = 0;
    for (size_t i = 1; i < m; i++) {
        if (!pos_known[i]) continue;
        if (i > last + 1) {
            float span = out[i] - out[last];
            for (size_t j = last + 1; j < i; j++) {
                out[j] = out[last] + span * ((float)(j - last) / (float)(i - last));
            }
        }
        last = i;
    }
}

void lp_gradient_normalize(float *offs, size_t n, float *out_t0, float *out_t1) {
    float t0 = 0.0f, t1 = 1.0f;
    if (n > 0) {
        if (offs[0] < t0) t0 = offs[0];
        if (offs[n - 1] > t1) t1 = offs[n - 1];
    }
    float span = t1 - t0;
    if (span < 1e-6f) span = 1.0f;
    for (size_t i = 0; i < n; i++) {
        float o = (offs[i] - t0) / span;
        offs[i] = o < 0.0f ? 0.0f : (o > 1.0f ? 1.0f : o);
    }
    if (out_t0) *out_t0 = t0;
    if (out_t1) *out_t1 = t1;
}

/* ==============================================================================================
 * 8. Keyframe timing & interpolation
 * ============================================================================================== */

LpTimingFn lp_timing_linear(void) {
    LpTimingFn t;
    memset(&t, 0, sizeof(t));
    t.kind = LP_TF_LINEAR;
    return t;
}

LpTimingFn lp_timing_ease(void) {
    LpTimingFn t;
    memset(&t, 0, sizeof(t));
    t.kind = LP_TF_CUBIC;
    t.x1 = 0.25f; t.y1 = 0.1f; t.x2 = 0.25f; t.y2 = 1.0f;
    return t;
}

static double bez(double a1, double a2, double t) {
    /* B(t) with P0 = 0, P3 = 1 */
    double u = 1.0 - t;
    return 3.0 * u * u * t * a1 + 3.0 * u * t * t * a2 + t * t * t;
}

static double bez_d(double a1, double a2, double t) {
    double u = 1.0 - t;
    return 3.0 * u * u * a1 + 6.0 * u * t * (a2 - a1) + 3.0 * t * t * (1.0 - a2);
}

float lp_timing_eval(const LpTimingFn *tf, float x) {
    if (!tf || tf->kind == LP_TF_LINEAR) return x;
    if (tf->kind == LP_TF_LINEAR_FN) {
        uint8_t n = tf->linear_count;
        if (n < 2) return x;
        if (n > LP_TF_LINEAR_MAX_STOPS) n = LP_TF_LINEAR_MAX_STOPS;
        if (x < tf->linear_stops[0].input) {
            double x0 = tf->linear_stops[0].input, y0 = tf->linear_stops[0].output;
            double x1 = tf->linear_stops[1].input, y1 = tf->linear_stops[1].output;
            if (x1 == x0) return (float)y0;
            return (float)(y0 + (y1 - y0) * ((double)x - x0) / (x1 - x0));
        }
        if (x > tf->linear_stops[n - 1].input) {
            double x0 = tf->linear_stops[n - 2].input, y0 = tf->linear_stops[n - 2].output;
            double x1 = tf->linear_stops[n - 1].input, y1 = tf->linear_stops[n - 1].output;
            if (x1 == x0) return (float)y1;
            return (float)(y1 + (y1 - y0) * ((double)x - x1) / (x1 - x0));
        }
        uint8_t a = 0;
        for (uint8_t i = 0; i < n; i++) {
            if (tf->linear_stops[i].input <= x) a = i;
            else break;
        }
        if (a == n - 1 || tf->linear_stops[a].input == x) return tf->linear_stops[a].output;
        uint8_t b = (uint8_t)(a + 1);
        double xa = tf->linear_stops[a].input, ya = tf->linear_stops[a].output;
        double xb = tf->linear_stops[b].input, yb = tf->linear_stops[b].output;
        if (xb == xa) return (float)ya;
        return (float)(ya + (yb - ya) * ((double)x - xa) / (xb - xa));
    }
    if (tf->kind == LP_TF_STEPS) {
        int n = tf->steps > 0 ? tf->steps : 1;
        if (x >= 1.0f) return 1.0f;
        if (x < 0.0f) return 0.0f;
        double cur = floor((double)x * n);
        double jumps = n;
        if (tf->step_pos == 1 || tf->step_pos == 3) cur += 1.0;
        if (tf->step_pos == 2) jumps = n > 1 ? n - 1 : 1;
        else if (tf->step_pos == 3) jumps = n + 1;
        double v = cur / jumps;
        return (float)(v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v));
    }
    if (x <= 0.0f) return 0.0f;
    if (x >= 1.0f) return 1.0f;
    double x1 = tf->x1, x2 = tf->x2, y1 = tf->y1, y2 = tf->y2;
    double t = x;
    for (int i = 0; i < 8; i++) {
        double fx = bez(x1, x2, t) - x;
        double d = bez_d(x1, x2, t);
        if (fabs(fx) < 1e-7) break;
        if (fabs(d) < 1e-9) break;
        t -= fx / d;
        if (t < 0.0) t = 0.0;
        if (t > 1.0) t = 1.0;
    }
    if (fabs(bez(x1, x2, t) - x) > 1e-5) {
        double lo = 0.0, hi = 1.0;
        t = x;
        for (int i = 0; i < 64; i++) {
            double v = bez(x1, x2, t);
            if (fabs(v - x) < 1e-7) break;
            if (v < x) lo = t; else hi = t;
            t = 0.5 * (lo + hi);
        }
    }
    return (float)bez(y1, y2, t);
}

static float directed(const LpAnimTiming *t, float iter_progress, double current_iteration) {
    bool odd = fmod(current_iteration, 2.0) >= 1.0;
    switch (t->direction) {
    case LP_ANIM_DIR_REVERSE:     return 1.0f - iter_progress;
    case LP_ANIM_DIR_ALTERNATE:   return odd ? 1.0f - iter_progress : iter_progress;
    case LP_ANIM_DIR_ALT_REVERSE: return odd ? iter_progress : 1.0f - iter_progress;
    case LP_ANIM_DIR_NORMAL:
    default:                      return iter_progress;
    }
}

float lp_anim_final_progress(const LpAnimTiming *t) {
    double iters = t->iterations;
    if (!isfinite(iters)) iters = 1.0; /* "at rest" view of an infinite animation: end of an iteration */
    if (iters < 0.0) iters = 0.0;
    double ip, cur;
    if (iters == 0.0) {
        ip = 0.0;
        cur = 0.0;
    } else {
        double fr = fmod(iters, 1.0);
        if (fr == 0.0) { ip = 1.0; cur = iters - 1.0; }
        else { ip = fr; cur = floor(iters); }
    }
    return directed(t, (float)ip, cur);
}

bool lp_anim_progress(const LpAnimTiming *t, double elapsed_ms, float *out_progress, LpAnimPhase *out_phase) {
    double dur = t->duration_ms > 0.0f ? t->duration_ms : 0.0;
    double iters = t->iterations < 0.0f ? 0.0 : t->iterations;
    double active = isfinite(iters) ? dur * iters : INFINITY;
    double local = elapsed_ms - (double)t->delay_ms;
    LpAnimPhase ph;
    if (local < 0.0) ph = LP_ANIM_PHASE_BEFORE;
    else if (isfinite(active) && local >= active) ph = LP_ANIM_PHASE_AFTER;
    else ph = LP_ANIM_PHASE_ACTIVE;
    if (out_phase) *out_phase = ph;

    if (ph == LP_ANIM_PHASE_BEFORE) {
        if (t->fill != LP_ANIM_FILL_BACKWARDS && t->fill != LP_ANIM_FILL_BOTH) return false;
        if (out_progress) *out_progress = directed(t, 0.0f, 0.0);
        return true;
    }
    if (ph == LP_ANIM_PHASE_AFTER) {
        if (t->fill != LP_ANIM_FILL_FORWARDS && t->fill != LP_ANIM_FILL_BOTH) return false;
        if (out_progress) *out_progress = lp_anim_final_progress(t);
        return true;
    }
    double overall = dur > 0.0 ? local / dur : 0.0;
    double cur = floor(overall);
    double ip = overall - cur;
    if (out_progress) *out_progress = directed(t, (float)ip, cur);
    return true;
}

bool lp_keyframe_locate(const float *offsets, size_t n, float p, size_t *lo, size_t *hi, float *local_t) {
    if (n == 0) return false;
    if (n == 1 || p <= offsets[0]) {
        *lo = *hi = 0;
        *local_t = 0.0f;
        return true;
    }
    if (p >= offsets[n - 1]) {
        *lo = *hi = n - 1;
        *local_t = 0.0f;
        return true;
    }
    size_t i = 0;
    while (i + 1 < n && offsets[i + 1] <= p) i++;
    *lo = i;
    *hi = i + 1;
    float span = offsets[i + 1] - offsets[i];
    *local_t = span > 1e-7f ? (p - offsets[i]) / span : 1.0f;
    return true;
}

float lp_lerpf(float a, float b, float t) {
    return a + (b - a) * t;
}

uint32_t lp_color_lerp(uint32_t a, uint32_t b, float t) {
    float aa = (float)((a >> 24) & 0xFFu) / 255.0f, ab = (float)((b >> 24) & 0xFFu) / 255.0f;
    float oa = lp_lerpf(aa, ab, t);
    float oa_c = oa < 0.0f ? 0.0f : (oa > 1.0f ? 1.0f : oa);
    uint32_t ch[3];
    for (int i = 0; i < 3; i++) {
        int sh = 16 - 8 * i;
        float ca = (float)((a >> sh) & 0xFFu) * aa;
        float cb = (float)((b >> sh) & 0xFFu) * ab;
        float v = oa_c > 1e-6f ? lp_lerpf(ca, cb, t) / oa_c : 0.0f;
        long r = lroundf(v);
        ch[i] = (uint32_t)(r < 0 ? 0 : (r > 255 ? 255 : r));
    }
    long al = lroundf(oa_c * 255.0f);
    uint32_t A = (uint32_t)(al < 0 ? 0 : (al > 255 ? 255 : al));
    return (A << 24) | (ch[0] << 16) | (ch[1] << 8) | ch[2];
}

uint32_t lp_color_add(uint32_t base, uint32_t delta) {
    double a1 = (double)((base >> 24) & 0xFFu) / 255.0;
    double a2 = (double)((delta >> 24) & 0xFFu) / 255.0;
    double a = a1 + a2;
    if (a > 1.0) a = 1.0;
    if (a <= 1e-9) return 0u;
    uint32_t ch[3];
    for (int i = 0; i < 3; i++) {
        int sh = 16 - 8 * i;
        double c1 = (double)((base >> sh) & 0xFFu) * a1;
        double c2 = (double)((delta >> sh) & 0xFFu) * a2;
        double v = (c1 + c2) / a;
        long r = lround(v);
        ch[i] = (uint32_t)(r < 0 ? 0 : (r > 255 ? 255 : r));
    }
    long al = lround(a * 255.0);
    uint32_t A = (uint32_t)(al < 0 ? 0 : (al > 255 ? 255 : al));
    return (A << 24) | (ch[0] << 16) | (ch[1] << 8) | ch[2];
}

/* ==============================================================================================
 * 9. data-lp-svg vector shapes
 * ============================================================================================== */

void lp_svg_path_init(LpSvgPath *p) {
    memset(p, 0, sizeof(*p));
}

void lp_svg_path_free(LpSvgPath *p) {
    if (!p) return;
    free(p->segs);
    memset(p, 0, sizeof(*p));
}

static bool svg_push(LpSvgPath *p, LpSvgSeg s) {
    if (p->count == p->cap) {
        size_t nc = p->cap ? p->cap * 2 : 16;
        LpSvgSeg *ns = (LpSvgSeg *)realloc(p->segs, nc * sizeof(LpSvgSeg));
        if (!ns) return false;
        p->segs = ns;
        p->cap = nc;
    }
    p->segs[p->count++] = s;
    return true;
}

static bool is_wsp(char c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

static const char *skip_wsp_comma(const char *s) {
    while (*s && (is_wsp(*s) || *s == ',')) s++;
    return s;
}

/* SVG number grammar: sign? (digits ('.' digits?)? | '.' digits) (('e'|'E') sign? digits)? */
static bool svg_number(const char **ps, float *out) {
    const char *s = skip_wsp_comma(*ps);
    const char *p = s;
    if (*p == '+' || *p == '-') p++;
    bool digits = false;
    while (*p >= '0' && *p <= '9') { p++; digits = true; }
    if (*p == '.') {
        p++;
        while (*p >= '0' && *p <= '9') { p++; digits = true; }
    }
    if (!digits) return false;
    if (*p == 'e' || *p == 'E') {
        const char *q = p + 1;
        if (*q == '+' || *q == '-') q++;
        if (*q >= '0' && *q <= '9') {
            while (*q >= '0' && *q <= '9') q++;
            p = q;
        }
    }
    char buf[64];
    size_t n = (size_t)(p - s);
    if (n == 0 || n >= sizeof(buf)) return false;
    memcpy(buf, s, n);
    buf[n] = '\0';
    float v = strtof(buf, NULL);
    if (!isfinite(v)) return false;
    *out = v;
    *ps = p;
    return true;
}

bool lp_svg_parse_number(const char *s, float *out) {
    if (!s) return false;
    const char *p = s;
    while (is_wsp(*p)) p++;
    float v = 0.0f;
    if (!svg_number(&p, &v)) return false;
    if (p[0] == 'p' && p[1] == 'x') p += 2;
    while (is_wsp(*p)) p++;
    if (*p) return false;
    *out = v;
    return true;
}

static bool svg_flag(const char **ps, bool *out) {
    const char *s = skip_wsp_comma(*ps);
    if (*s == '0' || *s == '1') {
        *out = (*s == '1');
        *ps = s + 1;
        return true;
    }
    return false;
}

static double svg_vec_angle(double ux, double uy, double vx, double vy) {
    double dot = ux * vx + uy * vy;
    double len = hypot(ux, uy) * hypot(vx, vy);
    if (len <= 0.0) return 0.0;
    double c = dot / len;
    if (c < -1.0) c = -1.0;
    if (c > 1.0) c = 1.0;
    double ang = acos(c);
    if (ux * vy - uy * vx < 0.0) ang = -ang;
    return ang;
}

/* W3C SVG 1.1 Appendix F.6.5 & F.6.6 endpoint-to-center arc -> <=90 deg cubic Bezier segments */
static bool svg_append_arc(LpSvgPath *out, float x1, float y1, float rx_in, float ry_in,
                           float x_axis_rotation, bool large_arc, bool sweep, float x2, float y2) {
    if (fabsf(x2 - x1) < 1e-6f && fabsf(y2 - y1) < 1e-6f) return true;
    double rx = fabs((double)rx_in);
    double ry = fabs((double)ry_in);
    if (rx < 1e-6 || ry < 1e-6) {
        LpSvgSeg s = { LP_SVG_LINE, 0, 0, 0, 0, x2, y2 };
        return svg_push(out, s);
    }
    const double pi = 3.14159265358979323846;
    double phi = fmod((double)x_axis_rotation, 360.0) * (pi / 180.0);
    double cosphi = cos(phi);
    double sinphi = sin(phi);

    /* F.6.5.1 */
    double dx2 = ((double)x1 - (double)x2) * 0.5;
    double dy2 = ((double)y1 - (double)y2) * 0.5;
    double x1p = cosphi * dx2 + sinphi * dy2;
    double y1p = -sinphi * dx2 + cosphi * dy2;

    /* F.6.6.2 - F.6.6.3: ensure radii are large enough */
    double x1p2 = x1p * x1p;
    double y1p2 = y1p * y1p;
    double rx2 = rx * rx;
    double ry2 = ry * ry;
    double lam = x1p2 / rx2 + y1p2 / ry2;
    if (lam > 1.0) {
        double scale = sqrt(lam);
        rx *= scale;
        ry *= scale;
        rx2 = rx * rx;
        ry2 = ry * ry;
    }

    /* F.6.5.2 */
    double num = rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2;
    double den = rx2 * y1p2 + ry2 * x1p2;
    double sq = (den > 0.0 && num > 0.0) ? sqrt(num / den) : 0.0;
    if (large_arc == sweep) sq = -sq;
    double cxp = sq * (rx * y1p / ry);
    double cyp = sq * (-ry * x1p / rx);

    /* F.6.5.3 */
    double ccx = cosphi * cxp - sinphi * cyp + ((double)x1 + (double)x2) * 0.5;
    double ccy = sinphi * cxp + cosphi * cyp + ((double)y1 + (double)y2) * 0.5;

    /* F.6.5.5 - F.6.5.6 */
    double ux = (x1p - cxp) / rx;
    double uy = (y1p - cyp) / ry;
    double vx = (-x1p - cxp) / rx;
    double vy = (-y1p - cyp) / ry;
    double theta1 = svg_vec_angle(1.0, 0.0, ux, uy);
    double dtheta = svg_vec_angle(ux, uy, vx, vy);
    if (!sweep && dtheta > 0.0) dtheta -= 2.0 * pi;
    else if (sweep && dtheta < 0.0) dtheta += 2.0 * pi;

    int segs = (int)ceil(fabs(dtheta) / (pi * 0.5));
    if (segs < 1) segs = 1;
    if (segs > 4) segs = 4;
    double step = dtheta / (double)segs;
    double alpha = (4.0 / 3.0) * tan(step * 0.25);

    for (int k = 0; k < segs; k++) {
        double a0 = theta1 + (double)k * step;
        double a1 = a0 + step;
        double u0x = cos(a0), u0y = sin(a0);
        double u1x = cos(a1), u1y = sin(a1);
        double q1x = u0x - alpha * u0y, q1y = u0y + alpha * u0x;
        double q2x = u1x + alpha * u1y, q2y = u1y - alpha * u1x;

        float cp1x = (float)(ccx + cosphi * (rx * q1x) - sinphi * (ry * q1y));
        float cp1y = (float)(ccy + sinphi * (rx * q1x) + cosphi * (ry * q1y));
        float cp2x = (float)(ccx + cosphi * (rx * q2x) - sinphi * (ry * q2y));
        float cp2y = (float)(ccy + sinphi * (rx * q2x) + cosphi * (ry * q2y));
        float ex = (k == segs - 1) ? x2 : (float)(ccx + cosphi * (rx * u1x) - sinphi * (ry * u1y));
        float ey = (k == segs - 1) ? y2 : (float)(ccy + sinphi * (rx * u1x) + cosphi * (ry * u1y));
        LpSvgSeg s = { LP_SVG_CUBIC, cp1x, cp1y, cp2x, cp2y, ex, ey };
        if (!svg_push(out, s)) return false;
    }
    return true;
}

bool lp_svg_parse_path(const char *d, LpSvgPath *out) {
    if (!d) return false;
    float cx = 0.0f, cy = 0.0f, sx = 0.0f, sy = 0.0f;
    float last_cx = 0.0f, last_cy = 0.0f;
    char cmd = 0;
    char prev_type = 0;
    bool first = true;
    const char *p = d;
    for (;;) {
        p = skip_wsp_comma(p);
        if (!*p) return true;
        char c = *p;
        bool is_cmd = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
        if (is_cmd) {
            if (!strchr("MmLlHhVvCcSsQqTtAaZz", c)) return false;
            if (first && c != 'M' && c != 'm') return false;
            first = false;
            p++;
            if (c == 'Z' || c == 'z') {
                LpSvgSeg s = { LP_SVG_CLOSE, 0, 0, 0, 0, sx, sy };
                if (!svg_push(out, s)) return false;
                cx = sx;
                cy = sy;
                cmd = 'Z';
                prev_type = 'Z';
                continue;
            }
            cmd = c;
        } else {
            if (cmd == 0 || cmd == 'Z') return false; /* numbers need a pending command */
        }
        bool rel = (cmd >= 'a' && cmd <= 'z');
        float ox = rel ? cx : 0.0f, oy = rel ? cy : 0.0f;
        float a[6];
        switch (cmd) {
        case 'M': case 'm': {
            if (!svg_number(&p, &a[0]) || !svg_number(&p, &a[1])) return false;
            cx = ox + a[0];
            cy = oy + a[1];
            sx = cx;
            sy = cy;
            LpSvgSeg s = { LP_SVG_MOVE, 0, 0, 0, 0, cx, cy };
            if (!svg_push(out, s)) return false;
            prev_type = 'M';
            cmd = rel ? 'l' : 'L'; /* subsequent pairs are implicit lineto */
            break;
        }
        case 'L': case 'l': {
            if (!svg_number(&p, &a[0]) || !svg_number(&p, &a[1])) return false;
            cx = ox + a[0];
            cy = oy + a[1];
            LpSvgSeg s = { LP_SVG_LINE, 0, 0, 0, 0, cx, cy };
            if (!svg_push(out, s)) return false;
            prev_type = 'L';
            break;
        }
        case 'H': case 'h': {
            if (!svg_number(&p, &a[0])) return false;
            cx = ox + a[0];
            LpSvgSeg s = { LP_SVG_LINE, 0, 0, 0, 0, cx, cy };
            if (!svg_push(out, s)) return false;
            prev_type = 'H';
            break;
        }
        case 'V': case 'v': {
            if (!svg_number(&p, &a[0])) return false;
            cy = oy + a[0];
            LpSvgSeg s = { LP_SVG_LINE, 0, 0, 0, 0, cx, cy };
            if (!svg_push(out, s)) return false;
            prev_type = 'V';
            break;
        }
        case 'C': case 'c': {
            for (int i = 0; i < 6; i++) if (!svg_number(&p, &a[i])) return false;
            LpSvgSeg s = { LP_SVG_CUBIC, ox + a[0], oy + a[1], ox + a[2], oy + a[3], ox + a[4], oy + a[5] };
            if (!svg_push(out, s)) return false;
            last_cx = s.x2;
            last_cy = s.y2;
            cx = s.x;
            cy = s.y;
            prev_type = 'C';
            break;
        }
        case 'S': case 's': {
            for (int i = 0; i < 4; i++) if (!svg_number(&p, &a[i])) return false;
            float x1 = (prev_type == 'C' || prev_type == 'S') ? (2.0f * cx - last_cx) : cx;
            float y1 = (prev_type == 'C' || prev_type == 'S') ? (2.0f * cy - last_cy) : cy;
            LpSvgSeg s = { LP_SVG_CUBIC, x1, y1, ox + a[0], oy + a[1], ox + a[2], oy + a[3] };
            if (!svg_push(out, s)) return false;
            last_cx = s.x2;
            last_cy = s.y2;
            cx = s.x;
            cy = s.y;
            prev_type = 'S';
            break;
        }
        case 'Q': case 'q': {
            for (int i = 0; i < 4; i++) if (!svg_number(&p, &a[i])) return false;
            float qx = ox + a[0], qy = oy + a[1];
            float ex = ox + a[2], ey = oy + a[3];
            /* Quadratic -> cubic: CP1 = P0 + 2/3 (Q - P0), CP2 = P + 2/3 (Q - P) */
            LpSvgSeg s = { LP_SVG_CUBIC,
                           cx + (2.0f / 3.0f) * (qx - cx), cy + (2.0f / 3.0f) * (qy - cy),
                           ex + (2.0f / 3.0f) * (qx - ex), ey + (2.0f / 3.0f) * (qy - ey),
                           ex, ey };
            if (!svg_push(out, s)) return false;
            last_cx = qx;
            last_cy = qy;
            cx = ex;
            cy = ey;
            prev_type = 'Q';
            break;
        }
        case 'T': case 't': {
            if (!svg_number(&p, &a[0]) || !svg_number(&p, &a[1])) return false;
            float qx = (prev_type == 'Q' || prev_type == 'T') ? (2.0f * cx - last_cx) : cx;
            float qy = (prev_type == 'Q' || prev_type == 'T') ? (2.0f * cy - last_cy) : cy;
            float ex = ox + a[0], ey = oy + a[1];
            LpSvgSeg s = { LP_SVG_CUBIC,
                           cx + (2.0f / 3.0f) * (qx - cx), cy + (2.0f / 3.0f) * (qy - cy),
                           ex + (2.0f / 3.0f) * (qx - ex), ey + (2.0f / 3.0f) * (qy - ey),
                           ex, ey };
            if (!svg_push(out, s)) return false;
            last_cx = qx;
            last_cy = qy;
            cx = ex;
            cy = ey;
            prev_type = 'T';
            break;
        }
        case 'A': case 'a': {
            bool large = false, sweep = false;
            if (!svg_number(&p, &a[0]) || !svg_number(&p, &a[1]) || !svg_number(&p, &a[2]) ||
                !svg_flag(&p, &large) || !svg_flag(&p, &sweep) ||
                !svg_number(&p, &a[3]) || !svg_number(&p, &a[4])) {
                return false;
            }
            float ex = ox + a[3], ey = oy + a[4];
            if (!svg_append_arc(out, cx, cy, a[0], a[1], a[2], large, sweep, ex, ey)) return false;
            cx = ex;
            cy = ey;
            prev_type = 'A';
            break;
        }
        default:
            return false;
        }
    }
}

bool lp_svg_parse_viewbox(const char *s, float vb[4]) {
    if (!s) return false;
    const char *p = s;
    for (int i = 0; i < 4; i++) {
        if (!svg_number(&p, &vb[i])) return false;
    }
    p = skip_wsp_comma(p);
    if (*p) return false;
    return vb[2] > 0.0f && vb[3] > 0.0f;
}

void lp_svg_meet_transform(const float vb[4], float box_x, float box_y, float box_w, float box_h,
                           float *out_scale, float *out_tx, float *out_ty) {
    float s = 1.0f;
    if (vb[2] > 0.0f && vb[3] > 0.0f) s = fminf(box_w / vb[2], box_h / vb[3]);
    if (!isfinite(s) || s < 0.0f) s = 0.0f;
    float tx = box_x + (box_w - vb[2] * s) * 0.5f - vb[0] * s;
    float ty = box_y + (box_h - vb[3] * s) * 0.5f - vb[1] * s;
    if (out_scale) *out_scale = s;
    if (out_tx) *out_tx = tx;
    if (out_ty) *out_ty = ty;
}

bool lp_svg_parse_points(const char *s, float **out_xy, size_t *out_pair_count) {
    if (out_xy) *out_xy = NULL;
    if (out_pair_count) *out_pair_count = 0;
    if (!s || !out_xy || !out_pair_count) return false;
    const char *p = s;
    float *buf = NULL;
    size_t cnt = 0, cap = 0;
    for (;;) {
        p = skip_wsp_comma(p);
        if (!*p) break;
        float x = 0.0f, y = 0.0f;
        if (!svg_number(&p, &x) || !svg_number(&p, &y)) {
            free(buf);
            return false;
        }
        if (cnt + 2 > cap) {
            size_t nc = cap ? cap * 2 : 16;
            float *nb = (float *)realloc(buf, nc * sizeof(float));
            if (!nb) { free(buf); return false; }
            buf = nb;
            cap = nc;
        }
        buf[cnt++] = x;
        buf[cnt++] = y;
    }
    *out_xy = buf;
    *out_pair_count = cnt / 2;
    return (cnt >= 2);
}

static void svg_mat_mul(float dst[6], const float a[6], const float b[6]) {
    float r[6];
    r[0] = a[0] * b[0] + a[2] * b[1];
    r[1] = a[1] * b[0] + a[3] * b[1];
    r[2] = a[0] * b[2] + a[2] * b[3];
    r[3] = a[1] * b[2] + a[3] * b[3];
    r[4] = a[0] * b[4] + a[2] * b[5] + a[4];
    r[5] = a[1] * b[4] + a[3] * b[5] + a[5];
    memcpy(dst, r, sizeof(r));
}

bool lp_svg_parse_transform(const char *s, float out_m[6]) {
    if (!out_m) return false;
    out_m[0] = 1.0f; out_m[1] = 0.0f;
    out_m[2] = 0.0f; out_m[3] = 1.0f;
    out_m[4] = 0.0f; out_m[5] = 0.0f;
    if (!s) return false;
    const char *p = s;
    bool any = false;
    const float deg2rad = 3.14159265358979323846f / 180.0f;
    for (;;) {
        p = skip_wsp_comma(p);
        if (!*p) break;
        const char *ns = p;
        while ((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z')) p++;
        size_t nlen = (size_t)(p - ns);
        if (nlen == 0) return false;
        while (is_wsp(*p)) p++;
        if (*p != '(') return false;
        p++;
        float args[6] = {0};
        int acnt = 0;
        while (acnt < 6) {
            const char *q = skip_wsp_comma(p);
            if (*q == ')') { p = q; break; }
            if (!svg_number(&p, &args[acnt])) return false;
            acnt++;
        }
        p = skip_wsp_comma(p);
        if (*p != ')') return false;
        p++;

        float t[6] = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
        if (nlen == 9 && memcmp(ns, "translate", 9) == 0) {
            if (acnt < 1 || acnt > 2) return false;
            t[4] = args[0];
            t[5] = (acnt == 2) ? args[1] : 0.0f;
        } else if (nlen == 5 && memcmp(ns, "scale", 5) == 0) {
            if (acnt < 1 || acnt > 2) return false;
            t[0] = args[0];
            t[3] = (acnt == 2) ? args[1] : args[0];
        } else if (nlen == 6 && memcmp(ns, "rotate", 6) == 0) {
            if (acnt != 1 && acnt != 3) return false;
            float rad = args[0] * deg2rad;
            float cs = cosf(rad), sn = sinf(rad);
            t[0] = cs; t[1] = sn; t[2] = -sn; t[3] = cs;
            if (acnt == 3) {
                float cx = args[1], cy = args[2];
                t[4] = cx - cs * cx + sn * cy;
                t[5] = cy - sn * cx - cs * cy;
            }
        } else if (nlen == 6 && memcmp(ns, "matrix", 6) == 0) {
            if (acnt != 6) return false;
            for (int i = 0; i < 6; i++) t[i] = args[i];
        } else if (nlen == 5 && memcmp(ns, "skewX", 5) == 0) {
            if (acnt != 1) return false;
            t[2] = tanf(args[0] * deg2rad);
        } else if (nlen == 5 && memcmp(ns, "skewY", 5) == 0) {
            if (acnt != 1) return false;
            t[1] = tanf(args[0] * deg2rad);
        } else {
            return false;
        }
        svg_mat_mul(out_m, out_m, t);
        any = true;
    }
    return any;
}

bool lp_svg_parse_url_id(const char *s, char *out_id, size_t cap) {
    if (!s || !out_id || cap < 2) return false;
    out_id[0] = '\0';
    while (is_wsp(*s)) s++;
    if (!((s[0] == 'u' || s[0] == 'U') && (s[1] == 'r' || s[1] == 'R') && (s[2] == 'l' || s[2] == 'L'))) {
        return false;
    }
    s += 3;
    while (is_wsp(*s)) s++;
    if (*s != '(') return false;
    s++;
    while (is_wsp(*s)) s++;
    char quote = 0;
    if (*s == '\'' || *s == '"') quote = *s++;
    if (*s != '#') return false;
    s++;
    const char *start = s;
    while (*s && *s != ')' && *s != quote && !is_wsp(*s)) s++;
    size_t len = (size_t)(s - start);
    if (len == 0 || len >= cap) return false;
    if (quote) {
        if (*s != quote) return false;
        s++;
    }
    while (is_wsp(*s)) s++;
    if (*s != ')') return false;
    memcpy(out_id, start, len);
    out_id[len] = '\0';
    return true;
}

/* ==============================================================================================
 * 10. Pointer drag tracker
 * ============================================================================================== */

void lp_drag_reset(LpDragTracker *d) {
    memset(d, 0, sizeof(*d));
    d->source_id = -1;
    d->over_zone_node = -1;
}

void lp_drag_begin(LpDragTracker *d, int64_t source_id, uint32_t payload_id, float x, float y,
                   float source_vx, float source_vy) {
    lp_drag_reset(d);
    d->candidate = true;
    d->source_id = source_id;
    d->payload_id = payload_id;
    d->start_x = d->cur_x = x;
    d->start_y = d->cur_y = y;
    d->grab_dx = x - source_vx;
    d->grab_dy = y - source_vy;
}

bool lp_drag_update(LpDragTracker *d, float x, float y, int64_t zone_node, uint32_t zone_id) {
    if (!d->candidate) return false;
    d->cur_x = x;
    d->cur_y = y;
    bool started = false;
    if (!d->dragging) {
        if (hypotf(x - d->start_x, y - d->start_y) < LP_DRAG_THRESHOLD_PX) return false;
        d->dragging = true;
        started = true;
    }
    bool changed = (zone_node != d->over_zone_node);
    d->over_zone_node = zone_node;
    d->over_zone_id = zone_node >= 0 ? zone_id : 0u;
    return started || changed;
}

bool lp_drag_end(LpDragTracker *d, int64_t zone_node, uint32_t zone_id, uint32_t *out_payload, uint32_t *out_zone) {
    bool dispatch = d->candidate && d->dragging && zone_node >= 0;
    if (dispatch) {
        if (out_payload) *out_payload = d->payload_id;
        if (out_zone) *out_zone = zone_id;
    }
    lp_drag_reset(d);
    return dispatch;
}

/* ==============================================================================================
 * 11. LakeportEffects WirePack (bijective ASCII-escaped field & header packing)
 * ============================================================================================== */

char *lp_wire_esc_seg_n(const char *s, size_t len, size_t *out_len) {
    size_t extra = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '\\' || s[i] == '|') extra++;
    }
    size_t n = len + extra + 1; /* +1 for trailing '|' */
    char *out = (char *)malloc(n + 1);
    if (!out) {
        if (out_len) *out_len = 0;
        return NULL;
    }
    size_t j = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '\\') {
            out[j++] = '\\';
            out[j++] = '\\';
        } else if (s[i] == '|') {
            out[j++] = '\\';
            out[j++] = 'p';
        } else {
            out[j++] = s[i];
        }
    }
    out[j++] = '|';
    out[j] = '\0';
    if (out_len) *out_len = j;
    return out;
}

char *lp_wire_esc_seg(const char *s) {
    const char *v = s ? s : "";
    return lp_wire_esc_seg_n(v, strlen(v), NULL);
}

bool lp_wire_unesc_seg_n(const char *s, size_t len, char **out_seg, size_t *out_seg_len, size_t *out_consumed) {
    if (out_seg) *out_seg = NULL;
    if (out_seg_len) *out_seg_len = 0;
    if (out_consumed) *out_consumed = 0;
    if (!s || len == 0 || !out_seg) return false;

    char *buf = (char *)malloc(len + 1);
    if (!buf) return false;
    size_t j = 0;
    size_t i = 0;
    while (i < len) {
        char c = s[i];
        if (c == '|') {
            buf[j] = '\0';
            *out_seg = buf;
            if (out_seg_len) *out_seg_len = j;
            if (out_consumed) *out_consumed = i + 1;
            return true;
        }
        if (c == '\\') {
            if (i + 1 >= len) {
                free(buf);
                return false;
            }
            char e = s[i + 1];
            if (e == '\\') {
                buf[j++] = '\\';
                i += 2;
            } else if (e == 'p') {
                buf[j++] = '|';
                i += 2;
            } else {
                free(buf);
                return false;
            }
        } else {
            buf[j++] = c;
            i++;
        }
    }
    free(buf);
    return false;
}

bool lp_wire_unesc_seg(const char *s, char **out_seg, const char **out_rest) {
    if (out_rest) *out_rest = NULL;
    if (!s) return false;
    size_t consumed = 0;
    if (!lp_wire_unesc_seg_n(s, strlen(s), out_seg, NULL, &consumed)) return false;
    if (out_rest) *out_rest = s + consumed;
    return true;
}

char *lp_wire_pack_pair_n(const char *a, size_t a_len, const char *b, size_t b_len, size_t *out_len) {
    size_t seg_len = 0;
    char *seg = lp_wire_esc_seg_n(a ? a : "", a_len, &seg_len);
    if (!seg) {
        if (out_len) *out_len = 0;
        return NULL;
    }
    char *out = (char *)malloc(seg_len + b_len + 1);
    if (!out) {
        free(seg);
        if (out_len) *out_len = 0;
        return NULL;
    }
    memcpy(out, seg, seg_len);
    if (b_len > 0 && b) memcpy(out + seg_len, b, b_len);
    out[seg_len + b_len] = '\0';
    free(seg);
    if (out_len) *out_len = seg_len + b_len;
    return out;
}

char *lp_wire_pack_pair(const char *a, const char *b) {
    const char *aa = a ? a : "";
    const char *bb = b ? b : "";
    return lp_wire_pack_pair_n(aa, strlen(aa), bb, strlen(bb), NULL);
}

bool lp_wire_unpack_pair_n(const char *s, size_t len, char **out_a, size_t *out_a_len, char **out_b, size_t *out_b_len) {
    if (out_a) *out_a = NULL;
    if (out_b) *out_b = NULL;
    if (out_a_len) *out_a_len = 0;
    if (out_b_len) *out_b_len = 0;
    if (!s || !out_a || !out_b) return false;
    size_t consumed = 0, alen = 0;
    char *a = NULL;
    if (!lp_wire_unesc_seg_n(s, len, &a, &alen, &consumed)) return false;
    size_t blen = len - consumed;
    char *b = (char *)malloc(blen + 1);
    if (!b) {
        free(a);
        return false;
    }
    if (blen > 0) memcpy(b, s + consumed, blen);
    b[blen] = '\0';
    *out_a = a;
    *out_b = b;
    if (out_a_len) *out_a_len = alen;
    if (out_b_len) *out_b_len = blen;
    return true;
}

bool lp_wire_unpack_pair(const char *s, char **out_a, char **out_b) {
    if (!s) return false;
    return lp_wire_unpack_pair_n(s, strlen(s), out_a, NULL, out_b, NULL);
}

void lp_wire_free_headers(LpWireHeader *hs, size_t count) {
    if (!hs) return;
    for (size_t i = 0; i < count; i++) {
        free(hs[i].key);
        free(hs[i].val);
    }
    free(hs);
}

char *lp_wire_encode_headers(const LpWireHeader *hs, size_t count) {
    if (count == 0 || !hs) {
        char *empty = (char *)malloc(1);
        if (empty) empty[0] = '\0';
        return empty;
    }
    size_t total = 0;
    for (size_t i = 0; i < count; i++) {
        const char *k = hs[i].key ? hs[i].key : "";
        const char *v = hs[i].val ? hs[i].val : "";
        for (const char *p = k; *p; p++) total += (*p == '\\' || *p == '|') ? 2u : 1u;
        total += 1u;
        for (const char *p = v; *p; p++) total += (*p == '\\' || *p == '|') ? 2u : 1u;
        total += 1u;
    }
    char *out = (char *)malloc(total + 1);
    if (!out) return NULL;
    size_t pos = 0;
    for (size_t i = 0; i < count; i++) {
        const char *pair[2] = { hs[i].key ? hs[i].key : "", hs[i].val ? hs[i].val : "" };
        for (int s = 0; s < 2; s++) {
            for (const char *p = pair[s]; *p; p++) {
                if (*p == '\\') { out[pos++] = '\\'; out[pos++] = '\\'; }
                else if (*p == '|') { out[pos++] = '\\'; out[pos++] = 'p'; }
                else out[pos++] = *p;
            }
            out[pos++] = '|';
        }
    }
    out[pos] = '\0';
    return out;
}

bool lp_wire_decode_headers(const char *s, LpWireHeader **out_hs, size_t *out_count) {
    if (out_hs) *out_hs = NULL;
    if (out_count) *out_count = 0;
    if (!s || !out_hs || !out_count) return false;
    size_t len = strlen(s);
    if (len == 0) return true;
    LpWireHeader *arr = NULL;
    size_t cnt = 0, cap = 0, pos = 0;
    while (pos < len) {
        char *k = NULL, *v = NULL;
        size_t ck = 0, cv = 0;
        if (!lp_wire_unesc_seg_n(s + pos, len - pos, &k, NULL, &ck)) {
            lp_wire_free_headers(arr, cnt);
            return false;
        }
        pos += ck;
        if (!lp_wire_unesc_seg_n(s + pos, len - pos, &v, NULL, &cv)) {
            free(k);
            lp_wire_free_headers(arr, cnt);
            return false;
        }
        pos += cv;
        if (cnt == cap) {
            size_t nc = cap ? cap * 2 : 8;
            LpWireHeader *na = (LpWireHeader *)realloc(arr, nc * sizeof(LpWireHeader));
            if (!na) {
                free(k);
                free(v);
                lp_wire_free_headers(arr, cnt);
                return false;
            }
            arr = na;
            cap = nc;
        }
        arr[cnt].key = k;
        arr[cnt].val = v;
        cnt++;
    }
    *out_hs = arr;
    *out_count = cnt;
    return true;
}

/* ==============================================================================================
 * 12. RFC 4648 Base64 codec
 * ============================================================================================== */

char *lp_base64_encode(const uint8_t *data, size_t len, size_t *out_len) {
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t olen = 4u * ((len + 2u) / 3u);
    char *out = (char *)malloc(olen + 1u);
    if (!out) {
        if (out_len) *out_len = 0;
        return NULL;
    }
    size_t j = 0;
    for (size_t i = 0; i < len; i += 3u) {
        uint32_t a = data[i];
        uint32_t b = (i + 1u < len) ? data[i + 1u] : 0u;
        uint32_t c = (i + 2u < len) ? data[i + 2u] : 0u;
        uint32_t triple = (a << 16) | (b << 8) | c;
        out[j++] = tbl[(triple >> 18) & 0x3Fu];
        out[j++] = tbl[(triple >> 12) & 0x3Fu];
        out[j++] = (i + 1u < len) ? tbl[(triple >> 6) & 0x3Fu] : '=';
        out[j++] = (i + 2u < len) ? tbl[triple & 0x3Fu] : '=';
    }
    out[j] = '\0';
    if (out_len) *out_len = j;
    return out;
}

static int b64_val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return (int)(c - 'A');
    if (c >= 'a' && c <= 'z') return (int)(c - 'a' + 26);
    if (c >= '0' && c <= '9') return (int)(c - '0' + 52);
    if (c == '+' || c == '-') return 62;
    if (c == '/' || c == '_') return 63;
    return -1;
}

bool lp_base64_decode(const char *b64, size_t b64_len, uint8_t **out_data, size_t *out_len) {
    if (out_data) *out_data = NULL;
    if (out_len) *out_len = 0;
    if (!b64 || !out_data || !out_len) return false;

    size_t cap = (b64_len / 4u + 1u) * 3u + 1u;
    uint8_t *out = (uint8_t *)malloc(cap);
    if (!out) return false;

    uint32_t quad[4] = {0};
    int qn = 0;
    int pad = 0;
    size_t j = 0;
    for (size_t i = 0; i < b64_len; i++) {
        unsigned char c = (unsigned char)b64[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        if (c == '=') {
            if (qn < 2) { free(out); return false; }
            quad[qn++] = 0u;
            pad++;
            if (pad > 2) { free(out); return false; }
        } else {
            if (pad > 0) { free(out); return false; }
            int v = b64_val(c);
            if (v < 0) { free(out); return false; }
            quad[qn++] = (uint32_t)v;
        }
        if (qn == 4) {
            uint32_t t = (quad[0] << 18) | (quad[1] << 12) | (quad[2] << 6) | quad[3];
            out[j++] = (uint8_t)((t >> 16) & 0xFFu);
            if (pad < 2) out[j++] = (uint8_t)((t >> 8) & 0xFFu);
            if (pad < 1) out[j++] = (uint8_t)(t & 0xFFu);
            qn = 0;
            if (pad > 0) {
                /* Only whitespace allowed after padding */
                for (size_t k = i + 1; k < b64_len; k++) {
                    unsigned char wk = (unsigned char)b64[k];
                    if (wk != ' ' && wk != '\t' && wk != '\r' && wk != '\n') {
                        free(out);
                        return false;
                    }
                }
                break;
            }
        }
    }
    /* Support unpadded URL-safe / raw base64 tails (qn == 2 or 3) */
    if (qn == 1) {
        free(out);
        return false;
    } else if (qn == 2) {
        uint32_t t = (quad[0] << 18) | (quad[1] << 12);
        out[j++] = (uint8_t)((t >> 16) & 0xFFu);
    } else if (qn == 3) {
        uint32_t t = (quad[0] << 18) | (quad[1] << 12) | (quad[2] << 6);
        out[j++] = (uint8_t)((t >> 16) & 0xFFu);
        out[j++] = (uint8_t)((t >> 8) & 0xFFu);
    }
    out[j] = 0;
    *out_data = out;
    *out_len = j;
    return true;
}

/* ==============================================================================================
 * 13. Image EXIF Orientation & CSS object-fit geometry
 * ============================================================================================== */

static uint16_t exif_rd16(const uint8_t *p, bool le) {
    return le ? (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8))
              : (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}

static uint32_t exif_rd32(const uint8_t *p, bool le) {
    return le ? ((uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24))
              : (((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3]);
}

static int parse_tiff_orientation(const uint8_t *tiff, size_t tlen) {
    if (!tiff || tlen < 8) return 1;
    bool le = false;
    if (tiff[0] == 'I' && tiff[1] == 'I') le = true;
    else if (tiff[0] == 'M' && tiff[1] == 'M') le = false;
    else return 1;
    if (exif_rd16(tiff + 2, le) != 42u) return 1;
    uint32_t ifd_off = exif_rd32(tiff + 4, le);
    if (ifd_off >= tlen || tlen - ifd_off < 2u) return 1;
    uint16_t entries = exif_rd16(tiff + ifd_off, le);
    size_t pos = (size_t)ifd_off + 2u;
    for (uint16_t i = 0; i < entries && pos + 12u <= tlen; i++, pos += 12u) {
        uint16_t tag = exif_rd16(tiff + pos, le);
        if (tag == 0x0112u) {
            uint16_t type = exif_rd16(tiff + pos + 2u, le);
            uint16_t val = (type == 3u) ? exif_rd16(tiff + pos + 8u, le) : (uint16_t)exif_rd32(tiff + pos + 8u, le);
            if (val >= 1u && val <= 8u) return (int)val;
            return 1;
        }
    }
    return 1;
}

int lp_img_parse_exif_orientation(const uint8_t *data, size_t len) {
    if (!data || len < 12) return 1;
    /* 1. JPEG SOI 0xFF 0xD8: scan markers up to SOS (0xDA) for APP1 (0xFFE1) "Exif\0\0" */
    if (data[0] == 0xFFu && data[1] == 0xD8u) {
        size_t i = 2;
        while (i + 4 <= len) {
            if (data[i] != 0xFFu) break;
            while (i < len && data[i] == 0xFFu) i++;
            if (i >= len) break;
            uint8_t marker = data[i++];
            if (marker == 0xD9u || marker == 0xDAu) break;
            if (marker == 0x01u || (marker >= 0xD0u && marker <= 0xD7u)) continue;
            if (i + 2 > len) break;
            uint16_t seg_len = (uint16_t)(((uint16_t)data[i] << 8) | (uint16_t)data[i + 1]);
            if (seg_len < 2u || i + seg_len > len) break;
            if (marker == 0xE1u && seg_len >= 14u && memcmp(data + i + 2, "Exif\0\0", 6) == 0) {
                return parse_tiff_orientation(data + i + 8, (size_t)seg_len - 8u);
            }
            i += seg_len;
        }
        return 1;
    }
    /* 2. WebP RIFF container ("RIFF" .... "WEBP"): scan chunks for "EXIF" */
    if (len >= 20 && memcmp(data, "RIFF", 4) == 0 && memcmp(data + 8, "WEBP", 4) == 0) {
        size_t i = 12;
        while (i + 8 <= len) {
            uint32_t clen = exif_rd32(data + i + 4, true);
            size_t payload = i + 8;
            if (clen > len - payload) break;
            if (memcmp(data + i, "EXIF", 4) == 0 && clen >= 8u) {
                const uint8_t *tp = data + payload;
                size_t tl = clen;
                if (tl >= 14u && memcmp(tp, "Exif\0\0", 6) == 0) {
                    tp += 6;
                    tl -= 6;
                }
                return parse_tiff_orientation(tp, tl);
            }
            i = payload + (size_t)clen + ((clen & 1u) ? 1u : 0u);
        }
        return 1;
    }
    /* 3. Raw TIFF */
    if ((data[0] == 'I' && data[1] == 'I') || (data[0] == 'M' && data[1] == 'M')) {
        return parse_tiff_orientation(data, len);
    }
    return 1;
}

static bool fit_eq_ci(const char *s, const char *kw) {
    if (!s) return false;
    while (*s == ' ' || *s == '\t') s++;
    while (*kw) {
        unsigned char c = (unsigned char)*s++;
        if (c >= 'A' && c <= 'Z') c = (unsigned char)(c - 'A' + 'a');
        if ((char)c != *kw++) return false;
    }
    while (*s == ' ' || *s == '\t') s++;
    return *s == '\0';
}

void lp_img_object_fit_pos(int css_fit, bool css_fit_set,
                           float pos_x_px, float pos_x_pct, bool pos_x_from_right,
                           float pos_y_px, float pos_y_pct, bool pos_y_from_bottom,
                           const char *fit_attr, bool is_img_element,
                           float iw, float ih,
                           float bx, float by, float bw, float bh,
                           float *out_sx, float *out_sy, float *out_ox, float *out_oy) {
    if (iw <= 0.0f || ih <= 0.0f || bw <= 0.0f || bh <= 0.0f) {
        if (out_sx) *out_sx = 1.0f;
        if (out_sy) *out_sy = 1.0f;
        if (out_ox) *out_ox = bx;
        if (out_oy) *out_oy = by;
        return;
    }
    int mode = -1;
    if (css_fit_set) {
        mode = css_fit;
    } else if (fit_eq_ci(fit_attr, "fill")) {
        mode = 0;
    } else if (fit_eq_ci(fit_attr, "contain")) {
        mode = 1;
    } else if (fit_eq_ci(fit_attr, "cover")) {
        mode = 2;
    } else if (fit_eq_ci(fit_attr, "none")) {
        mode = 3;
    } else if (fit_eq_ci(fit_attr, "scale-down")) {
        mode = 4;
    } else {
        mode = is_img_element ? 0 : 2;
    }

    float sx = 1.0f, sy = 1.0f;
    switch (mode) {
        case 1: { /* contain */
            float s = fminf(bw / iw, bh / ih);
            sx = sy = s;
            break;
        }
        case 2: { /* cover */
            float s = fmaxf(bw / iw, bh / ih);
            sx = sy = s;
            break;
        }
        case 3: { /* none */
            sx = sy = 1.0f;
            break;
        }
        case 4: { /* scale-down */
            float s = fminf(1.0f, fminf(bw / iw, bh / ih));
            sx = sy = s;
            break;
        }
        case 0: /* fill */
        default: {
            sx = bw / iw;
            sy = bh / ih;
            break;
        }
    }
    float rw = iw * sx;
    float rh = ih * sy;
    float free_x = bw - rw;
    float free_y = bh - rh;
    float off_x = pos_x_px + free_x * (pos_x_pct / 100.0f);
    float off_y = pos_y_px + free_y * (pos_y_pct / 100.0f);
    float ox = pos_x_from_right  ? (bx + free_x - off_x) : (bx + off_x);
    float oy = pos_y_from_bottom ? (by + free_y - off_y) : (by + off_y);
    if (out_sx) *out_sx = sx;
    if (out_sy) *out_sy = sy;
    if (out_ox) *out_ox = ox;
    if (out_oy) *out_oy = oy;
}

void lp_img_object_fit(const char *fit, bool is_img_element,
                       float iw, float ih,
                       float bx, float by, float bw, float bh,
                       float *out_sx, float *out_sy, float *out_ox, float *out_oy) {
    lp_img_object_fit_pos(0, false,
                          0.0f, 50.0f, false,
                          0.0f, 50.0f, false,
                          fit, is_img_element,
                          iw, ih, bx, by, bw, bh,
                          out_sx, out_sy, out_ox, out_oy);
}



/* Shared Cairo/Direct2D box-shadow mask, no platform drawing dependencies. */
#include "lp_shadow_native_impl.h"
/* Shared CSS Filter Effects 1 & 2 pixel processor, no platform drawing dependencies. */
#include "lp_filter_native_impl.h"
/* Shared CSS Transforms 1 & 2 4x4 matrix math and projective warp, no platform drawing dependencies. */
#include "lp_transform3d_native_impl.h"
/* Shared CSS Masking Level 1 clip-path command builder and geometric hit-tester. */
#include "lp_clip_path_native_impl.h"
/* Shared CSS Lists Level 3 & CSS Tables Level 3 helpers. */
#include "lp_list_table_native_impl.h"
/* Shared CSS Scrollbars 1, Overflow 4 scrollbar-gutter & Scroll Snap 1 helpers. */
#include "lp_scroll_native_impl.h"
/* Shared M7e Typography, Multi-column & Float helpers. */
#include "lp_multicol_float_native_impl.h"
/* Shared M8w CSS Counter Styles Level 3 (@counter-style & symbols()) pure-C11 engine. */
#include "lp_counter_style_native_impl.h"
/* Shared M8c CSS Generated Content 3 & CSS Lists/Counters 3 helpers. */
#include "lp_generated_content_native_impl.h"
/* Shared M8d CSS Fonts Level 4 @font-face parser, loader & matcher. */
#include "lp_font_face_native_impl.h"
/* Shared M8f CSS Pseudo-Elements Level 4 helpers (::first-letter, ::first-line, ::backdrop). */
#include "lp_pseudo4_native_impl.h"
/* Shared M8q CSS Motion Path Level 1 (offset-*) pure-C11 evaluator. */
#include "lp_motion_path_native_impl.h"
/* Shared M9f Multi-locale Liang/TeX hyphenation, RFC 4647 :lang(), unicode-bidi & font-size-adjust. */
#include "lp_hyphen_native_impl.h"
