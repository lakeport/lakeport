/*
 * Lakeport Virtual — Linux GTK4 Motion & System Chrome Plugin Translation Unit
 *
 * Compiled automatically by `lakeport build linux` via `[lakeport.plugin].linuxC`.
 * Shares the single canonical C11 physics engine from `packages/lakeport-native-motion/`
 * with zero duplicated core sources, zero global singleton engine state, real GTK4
 * compositor transform + host scene-node transform hooks, and strict JSON parsing/escaping.
 */
#define _POSIX_C_SOURCE 200809L

#include "lp_gesture_spring_plugin.h"

#ifndef LP_MOTION_EXTERNAL_CORE
#include "../../../lakeport-native-motion/src/lp_gesture_spring.c"
#endif

#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LP_MAX_PLUGIN_SUBS     16
#define LP_MAX_SURFACES        LP_MOTION_MAX_GESTURES
#define LP_TITLE_MAX           512
#define LP_MENU_SPEC_MAX       4096

typedef struct LpSurfaceEntry {
    bool                 active;
    uint32_t             surface_id;
    uint32_t             gesture_id;
    uint32_t             sv_x;
    uint32_t             sv_y;
    uint32_t             sv_scale;
    uint32_t             sv_rot;
    double               origin_x;
    double               origin_y;
    LpMotionVisualState  last_visual;
    LpMotionPluginInstance *owner;
#ifndef LAKEPORT_PLUGIN_NO_GTK
    GtkWidget           *widget;
    GtkCssProvider      *css_provider;
    char                 css_class[48];
    guint                tick_id;
#endif
} LpSurfaceEntry;

struct LpMotionPluginInstance {
    LpMotionEngine        engine;
    LakeportPluginCall    motion_subs[LP_MAX_PLUGIN_SUBS];
    size_t                motion_sub_count;
    LakeportPluginCall    chrome_subs[LP_MAX_PLUGIN_SUBS];
    size_t                chrome_sub_count;
    LpSurfaceEntry        surfaces[LP_MAX_SURFACES];
    uint32_t              next_surface_id;
    uint32_t              next_gesture_id;
    uint32_t              next_sv_id;
    int64_t               last_frame_us;
    LpMotionTransformHook transform_hook;
    void                 *transform_hook_ctx;
    char                  titlebar_title[LP_TITLE_MAX];
    char                  titlebar_subtitle[LP_TITLE_MAX];
    bool                  titlebar_transparent;
    bool                  titlebar_hidden_inset;
    char                  menu_bar_spec[LP_MENU_SPEC_MAX];
    uint32_t              menu_count;
    uint32_t              menu_item_count;
};

/* ---- Safe JSON Writer & Strict JSON Field Reader -------------------------------------------- */

typedef struct LpStrBuf {
    char  *data;
    size_t len;
    size_t cap;
    bool   oom;
} LpStrBuf;

static void lp_sb_init(LpStrBuf *sb, size_t initial_cap) {
    sb->len = 0;
    sb->cap = initial_cap > 32 ? initial_cap : 64;
    sb->data = (char *)malloc(sb->cap);
    sb->oom = (sb->data == NULL);
    if (sb->data) sb->data[0] = '\0';
}

static void lp_sb_free(LpStrBuf *sb) {
    free(sb->data);
    sb->data = NULL;
    sb->len = 0;
    sb->cap = 0;
}

static void lp_sb_reserve(LpStrBuf *sb, size_t extra) {
    if (sb->oom) return;
    if (sb->len + extra + 1 <= sb->cap) return;
    size_t next = sb->cap ? sb->cap * 2 : 128;
    while (next < sb->len + extra + 1) next *= 2;
    char *p = (char *)realloc(sb->data, next);
    if (!p) {
        sb->oom = true;
        return;
    }
    sb->data = p;
    sb->cap = next;
}

static void lp_sb_append_n(LpStrBuf *sb, const char *s, size_t n) {
    if (!s || n == 0 || sb->oom) return;
    lp_sb_reserve(sb, n);
    if (sb->oom) return;
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
    sb->data[sb->len] = '\0';
}

static void lp_sb_append(LpStrBuf *sb, const char *s) {
    if (s) lp_sb_append_n(sb, s, strlen(s));
}

static void lp_sb_append_char(LpStrBuf *sb, char c) {
    lp_sb_append_n(sb, &c, 1);
}

static void lp_sb_append_json_string(LpStrBuf *sb, const char *s) {
    lp_sb_append_char(sb, '"');
    if (s) {
        for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
            unsigned char c = *p;
            switch (c) {
                case '"':  lp_sb_append(sb, "\\\""); break;
                case '\\': lp_sb_append(sb, "\\\\"); break;
                case '\b': lp_sb_append(sb, "\\b");  break;
                case '\f': lp_sb_append(sb, "\\f");  break;
                case '\n': lp_sb_append(sb, "\\n");  break;
                case '\r': lp_sb_append(sb, "\\r");  break;
                case '\t': lp_sb_append(sb, "\\t");  break;
                default:
                    if (c < 0x20) {
                        char esc[8];
                        snprintf(esc, sizeof(esc), "\\u%04x", (unsigned)c);
                        lp_sb_append(sb, esc);
                    } else {
                        lp_sb_append_char(sb, (char)c);
                    }
                    break;
            }
        }
    }
    lp_sb_append_char(sb, '"');
}

static void lp_sb_append_double(LpStrBuf *sb, double v) {
    char tmp[64];
    double safe = isfinite(v) ? v : 0.0;
    int n = snprintf(tmp, sizeof(tmp), "%.4f", safe);
    if (n > 0) lp_sb_append_n(sb, tmp, (size_t)n);
}

static void lp_sb_append_u64(LpStrBuf *sb, unsigned long long v) {
    char tmp[32];
    int n = snprintf(tmp, sizeof(tmp), "%llu", v);
    if (n > 0) lp_sb_append_n(sb, tmp, (size_t)n);
}

static void lp_sb_append_i32(LpStrBuf *sb, int32_t v) {
    char tmp[32];
    int n = snprintf(tmp, sizeof(tmp), "%d", (int)v);
    if (n > 0) lp_sb_append_n(sb, tmp, (size_t)n);
}

static const char *lp_skip_ws(const char *p, const char *end) {
    while (p < end && (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n')) p++;
    return p;
}

static const char *lp_skip_json_string(const char *p, const char *end) {
    if (p >= end || *p != '"') return NULL;
    p++;
    while (p < end) {
        unsigned char c = (unsigned char)*p++;
        if (c == '"') return p;
        if (c < 0x20) return NULL;
        if (c == '\\') {
            if (p >= end) return NULL;
            p++;
        }
    }
    return NULL;
}

static const char *lp_skip_json_value(const char *p, const char *end, int depth);

static const char *lp_skip_json_value(const char *p, const char *end, int depth) {
    if (depth > 32) return NULL;
    p = lp_skip_ws(p, end);
    if (p >= end) return NULL;
    if (*p == '"') return lp_skip_json_string(p, end);
    if (*p == '{') {
        p++;
        p = lp_skip_ws(p, end);
        if (p < end && *p == '}') return p + 1;
        while (p < end) {
            p = lp_skip_ws(p, end);
            p = lp_skip_json_string(p, end);
            if (!p) return NULL;
            p = lp_skip_ws(p, end);
            if (p >= end || *p != ':') return NULL;
            p = lp_skip_json_value(p + 1, end, depth + 1);
            if (!p) return NULL;
            p = lp_skip_ws(p, end);
            if (p < end && *p == ',') { p++; continue; }
            if (p < end && *p == '}') return p + 1;
            return NULL;
        }
        return NULL;
    }
    if (*p == '[') {
        p++;
        p = lp_skip_ws(p, end);
        if (p < end && *p == ']') return p + 1;
        while (p < end) {
            p = lp_skip_json_value(p, end, depth + 1);
            if (!p) return NULL;
            p = lp_skip_ws(p, end);
            if (p < end && *p == ',') { p++; continue; }
            if (p < end && *p == ']') return p + 1;
            return NULL;
        }
        return NULL;
    }
    if ((size_t)(end - p) >= 4 && memcmp(p, "true", 4) == 0) return p + 4;
    if ((size_t)(end - p) >= 5 && memcmp(p, "false", 5) == 0) return p + 5;
    if ((size_t)(end - p) >= 4 && memcmp(p, "null", 4) == 0) return p + 4;
    if (*p == '-' || isdigit((unsigned char)*p)) {
        const char *q = p;
        if (*q == '-') q++;
        if (q >= end || !isdigit((unsigned char)*q)) return NULL;
        while (q < end && isdigit((unsigned char)*q)) q++;
        if (q < end && *q == '.') {
            q++;
            if (q >= end || !isdigit((unsigned char)*q)) return NULL;
            while (q < end && isdigit((unsigned char)*q)) q++;
        }
        if (q < end && (*q == 'e' || *q == 'E')) {
            q++;
            if (q < end && (*q == '+' || *q == '-')) q++;
            if (q >= end || !isdigit((unsigned char)*q)) return NULL;
            while (q < end && isdigit((unsigned char)*q)) q++;
        }
        return q;
    }
    return NULL;
}

static bool lp_json_is_valid_object(const char *json, size_t len) {
    if (!json || len == 0) return false;
    const char *end = json + len;
    const char *p = lp_skip_ws(json, end);
    if (p >= end || *p != '{') return false;
    const char *after = lp_skip_json_value(p, end, 0);
    if (!after) return false;
    after = lp_skip_ws(after, end);
    return after == end;
}

static bool lp_json_decode_string_at(const char *p, const char *end, char *out, size_t out_sz, const char **after_out) {
    if (p >= end || *p != '"') return false;
    p++;
    size_t o = 0;
    while (p < end) {
        unsigned char c = (unsigned char)*p++;
        if (c == '"') {
            if (out && out_sz > 0) out[o] = '\0';
            if (after_out) *after_out = p;
            return true;
        }
        if (c < 0x20) return false;
        if (c == '\\') {
            if (p >= end) return false;
            char e = *p++;
            switch (e) {
                case '"':  c = '"';  break;
                case '\\': c = '\\'; break;
                case '/':  c = '/';  break;
                case 'b':  c = '\b'; break;
                case 'f':  c = '\f'; break;
                case 'n':  c = '\n'; break;
                case 'r':  c = '\r'; break;
                case 't':  c = '\t'; break;
                case 'u': {
                    if (end - p < 4) return false;
                    unsigned val = 0;
                    for (int i = 0; i < 4; i++) {
                        char h = p[i];
                        val <<= 4;
                        if (h >= '0' && h <= '9') val |= (unsigned)(h - '0');
                        else if (h >= 'a' && h <= 'f') val |= (unsigned)(h - 'a' + 10);
                        else if (h >= 'A' && h <= 'F') val |= (unsigned)(h - 'A' + 10);
                        else return false;
                    }
                    p += 4;
                    c = (val < 0x80) ? (unsigned char)val : '?';
                    break;
                }
                default:
                    return false;
            }
        }
        if (out && o + 1 < out_sz) out[o++] = (char)c;
    }
    return false;
}

/* Top-level object field lookup (does not falsely match inside nested strings/objects). */
static const char *lp_json_find_field(const char *json, size_t len, const char *key, const char **val_end_out) {
    if (!json || !key) return NULL;
    const char *end = json + len;
    const char *p = lp_skip_ws(json, end);
    if (p >= end || *p != '{') return NULL;
    p = lp_skip_ws(p + 1, end);
    if (p < end && *p == '}') return NULL;
    while (p < end) {
        char kbuf[128];
        const char *after_key = NULL;
        if (!lp_json_decode_string_at(p, end, kbuf, sizeof(kbuf), &after_key)) return NULL;
        p = lp_skip_ws(after_key, end);
        if (p >= end || *p != ':') return NULL;
        const char *val_start = lp_skip_ws(p + 1, end);
        const char *val_end = lp_skip_json_value(val_start, end, 0);
        if (!val_end) return NULL;
        if (strcmp(kbuf, key) == 0) {
            if (val_end_out) *val_end_out = val_end;
            return val_start;
        }
        p = lp_skip_ws(val_end, end);
        if (p < end && *p == ',') {
            p = lp_skip_ws(p + 1, end);
            continue;
        }
        break;
    }
    return NULL;
}

static bool lp_json_get_string(const char *json, size_t len, const char *key, char *out, size_t out_sz) {
    const char *val_end = NULL;
    const char *v = lp_json_find_field(json, len, key, &val_end);
    if (!v || *v != '"') return false;
    return lp_json_decode_string_at(v, val_end, out, out_sz, NULL);
}

static bool lp_json_get_bool(const char *json, size_t len, const char *key, bool *out) {
    const char *val_end = NULL;
    const char *v = lp_json_find_field(json, len, key, &val_end);
    if (!v || !out) return false;
    size_t vlen = (size_t)(val_end - v);
    if (vlen == 4 && memcmp(v, "true", 4) == 0) { *out = true; return true; }
    if (vlen == 5 && memcmp(v, "false", 5) == 0) { *out = false; return true; }
    return false;
}

static bool lp_json_get_double(const char *json, size_t len, const char *key, double *out) {
    const char *val_end = NULL;
    const char *v = lp_json_find_field(json, len, key, &val_end);
    if (!v || !out || (*v != '-' && !isdigit((unsigned char)*v))) return false;
    char tmp[64];
    size_t vlen = (size_t)(val_end - v);
    if (vlen == 0 || vlen >= sizeof(tmp)) return false;
    memcpy(tmp, v, vlen);
    tmp[vlen] = '\0';
    char *ep = NULL;
    double d = strtod(tmp, &ep);
    if (ep != tmp + vlen || !isfinite(d)) return false;
    *out = d;
    return true;
}

static bool lp_json_get_u32(const char *json, size_t len, const char *key, uint32_t *out) {
    double d = 0.0;
    if (!lp_json_get_double(json, len, key, &d)) return false;
    if (d < 0.0 || d > 4294967295.0) return false;
    *out = (uint32_t)d;
    return true;
}

/* ---- Event & Surface Helpers ---------------------------------------------------------------- */

static const char *lp_p_ev_name(LpDiscreteEventKind k) {
    switch (k) {
        case LP_EVENT_GESTURE_START:          return "gestureStart";
        case LP_EVENT_GESTURE_END:            return "gestureEnd";
        case LP_EVENT_SNAP_THRESHOLD_CROSSED: return "snapThresholdCrossed";
        case LP_EVENT_SPRING_SETTLED:         return "springSettled";
        case LP_EVENT_SHEET_DISMISSED:        return "sheetDismissed";
        case LP_EVENT_DETENT_CHANGED:         return "detentChanged";
        case LP_EVENT_SWIPE_BACK_COMMITTED:   return "swipeBackCommitted";
        case LP_EVENT_SWIPE_BACK_CANCELLED:   return "swipeBackCancelled";
        case LP_EVENT_LONG_PRESS_TRIGGERED:   return "longPressTriggered";
        case LP_EVENT_SWIPE_DETECTED:         return "swipeDetected";
        default:                              return "none";
    }
}

#ifndef LAKEPORT_PLUGIN_NO_GTK
static LpGestureKind lp_gesture_kind_from_str(const char *s) {
    if (!s) return LP_GESTURE_PAN;
    if (strcmp(s, "swipe") == 0) return LP_GESTURE_SWIPE;
    if (strcmp(s, "pinch") == 0) return LP_GESTURE_PINCH;
    if (strcmp(s, "rotation") == 0) return LP_GESTURE_ROTATION;
    if (strcmp(s, "longPress") == 0) return LP_GESTURE_LONG_PRESS;
    if (strcmp(s, "dragToDismiss") == 0) return LP_GESTURE_DRAG_TO_DISMISS;
    if (strcmp(s, "edgeSwipeBack") == 0) return LP_GESTURE_EDGE_SWIPE_BACK;
    return LP_GESTURE_PAN;
}
#endif

static LpSurfaceEntry *lp_surface_find(LpMotionPluginInstance *inst, uint32_t surface_id) {
    if (!inst || surface_id == 0) return NULL;
    for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
        if (inst->surfaces[i].active && inst->surfaces[i].surface_id == surface_id) {
            return &inst->surfaces[i];
        }
    }
    return NULL;
}

static const LpSurfaceEntry *lp_surface_find_const(const LpMotionPluginInstance *inst, uint32_t surface_id) {
    if (!inst || surface_id == 0) return NULL;
    for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
        if (inst->surfaces[i].active && inst->surfaces[i].surface_id == surface_id) {
            return &inst->surfaces[i];
        }
    }
    return NULL;
}

static uint32_t lp_active_surface_count(const LpMotionPluginInstance *inst) {
    uint32_t n = 0;
    if (!inst) return 0;
    for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
        if (inst->surfaces[i].active) n++;
    }
    return n;
}

static void lp_p_flush_events(LpMotionPluginInstance *inst) {
    if (!inst) return;
    LpDiscreteEvent ev;
    while (lp_motion_pop_event(&inst->engine, &ev)) {
        if (inst->motion_sub_count == 0) continue;
        LpStrBuf sb;
        lp_sb_init(&sb, 192);
        lp_sb_append(&sb, "{\"type\":");
        lp_sb_append_json_string(&sb, lp_p_ev_name(ev.kind));
        lp_sb_append(&sb, ",\"sourceId\":");
        lp_sb_append_u64(&sb, ev.source_id);
        lp_sb_append(&sb, ",\"surfaceId\":");
        lp_sb_append_u64(&sb, ev.surface_id);
        lp_sb_append(&sb, ",\"intArg\":");
        lp_sb_append_i32(&sb, ev.int_arg);
        lp_sb_append(&sb, ",\"value\":");
        lp_sb_append_double(&sb, ev.value);
        lp_sb_append(&sb, ",\"velocity\":");
        lp_sb_append_double(&sb, ev.velocity);
        lp_sb_append(&sb, ",\"frames\":");
        lp_sb_append_u64(&sb, (unsigned long long)inst->engine.frame_count);
        lp_sb_append_char(&sb, '}');
        if (!sb.oom) {
            for (size_t i = 0; i < inst->motion_sub_count; i++) {
                lakeport_plugin_emit_event(inst->motion_subs[i], sb.data, sb.len);
            }
        }
        lp_sb_free(&sb);
    }
}

static void lp_p_apply_surface_visual(LpMotionPluginInstance *inst, LpSurfaceEntry *entry) {
    if (!inst || !entry || !entry->active) return;
    LpMotionVisualState vis;
    lp_motion_eval_visual(&inst->engine, entry->surface_id, &vis);
    entry->last_visual = vis;

#ifndef LAKEPORT_PLUGIN_NO_GTK
    if (entry->widget) {
        gtk_widget_set_opacity(entry->widget, vis.opacity);
        if (entry->css_provider && entry->css_class[0]) {
            char css[384];
            snprintf(css, sizeof(css),
                ".%s { transform: translate(%.2fpx, %.2fpx) scale(%.4f, %.4f) rotate(%.2fdeg); border-radius: %.2fpx; }",
                entry->css_class,
                vis.translate_x, vis.translate_y,
                vis.scale_x, vis.scale_y,
                vis.rotate_deg,
                vis.border_radius);
            gtk_css_provider_load_from_string(entry->css_provider, css);
        }
    }
#endif

    if (inst->transform_hook) {
        inst->transform_hook(entry->surface_id, &vis, inst->transform_hook_ctx);
    }
}

static void lp_p_sync_all_surfaces(LpMotionPluginInstance *inst) {
    if (!inst) return;
    for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
        if (inst->surfaces[i].active) {
            lp_p_apply_surface_visual(inst, &inst->surfaces[i]);
        }
    }
}

/* ---- Native LpElementValue Property Reader -------------------------------------------------- */

typedef struct LpParsedSurfaceProps {
    uint32_t       surface_id;
    LpGestureKind  kind;
    LpSpringConfig spring;
    bool           has_reduced_motion;
    bool           reduced_motion;
    bool           dismissible;
    double         max_drag_px;
    double         snap_threshold_px;
    uint32_t       detent_count;
    double         detents[LP_MOTION_MAX_DETENTS];
} LpParsedSurfaceProps;

#ifndef LAKEPORT_PLUGIN_NO_GTK
static bool lp_elem_str_eq(const LpElementValue *v, const char *lit) {
    if (!v || v->kind != LP_ELEMENT_STRING || !lit) return false;
    size_t n = strlen(lit);
    return v->as.span.len == n && (n == 0 || memcmp(v->as.span.ptr, lit, n) == 0);
}

static const LpElementValue *lp_elem_unwrap_native(const LpElementValue *val) {
    if (!val) return NULL;
    if (val->kind == LP_ELEMENT_VECTOR && val->as.vector.count == 2 &&
        val->as.vector.items[0] && val->as.vector.items[0]->kind == LP_ELEMENT_TAG) {
        return val->as.vector.items[1];
    }
    return val;
}

static bool lp_elem_to_i64(const LpElementValue *raw, int64_t *out) {
    const LpElementValue *v = lp_elem_unwrap_native(raw);
    if (!v || v->kind != LP_ELEMENT_INTEGER || !out) return false;
    if (v->as.span.len > 8) return false;
    uint64_t mag = 0;
    for (size_t i = 0; i < v->as.span.len; i++) {
        mag |= ((uint64_t)v->as.span.ptr[i]) << (8u * i);
    }
    if (v->as.span.negative) {
        *out = -(int64_t)(mag + 1);
    } else {
        *out = (int64_t)mag;
    }
    return true;
}

static bool lp_elem_to_bool(const LpElementValue *raw, bool *out) {
    const LpElementValue *v = lp_elem_unwrap_native(raw);
    if (!v || v->kind != LP_ELEMENT_BOOL || !out) return false;
    *out = v->as.boolean;
    return true;
}

static bool lp_elem_to_cstr(const LpElementValue *raw, char *out, size_t out_sz) {
    const LpElementValue *v = lp_elem_unwrap_native(raw);
    if (!v || v->kind != LP_ELEMENT_STRING || !out || out_sz == 0) return false;
    size_t n = v->as.span.len;
    if (n >= out_sz) n = out_sz - 1;
    if (n > 0) memcpy(out, v->as.span.ptr, n);
    out[n] = '\0';
    return true;
}

static void lp_parse_surface_props(const LpElementValue *properties, LpParsedSurfaceProps *out) {
    memset(out, 0, sizeof(*out));
    out->kind = LP_GESTURE_PAN;
    out->spring = lp_spring_bouncy();
    out->dismissible = true;
    out->max_drag_px = 220.0;
    out->snap_threshold_px = 110.0;

    if (!properties || properties->kind != LP_ELEMENT_VECTOR) return;
    for (size_t i = 0; i < properties->as.vector.count; i++) {
        const LpElementValue *pair = properties->as.vector.items[i];
        if (!pair || pair->kind != LP_ELEMENT_VECTOR || pair->as.vector.count != 2) continue;
        const LpElementValue *k = pair->as.vector.items[0];
        const LpElementValue *v = pair->as.vector.items[1];
        int64_t iv = 0;
        bool bv = false;
        char sbuf[64];

        if (lp_elem_str_eq(k, "surfaceId") && lp_elem_to_i64(v, &iv) && iv > 0) {
            out->surface_id = (uint32_t)iv;
        } else if (lp_elem_str_eq(k, "gestureKind") && lp_elem_to_cstr(v, sbuf, sizeof(sbuf))) {
            out->kind = lp_gesture_kind_from_str(sbuf);
        } else if (lp_elem_str_eq(k, "stiffnessMilli") && lp_elem_to_i64(v, &iv) && iv > 0) {
            out->spring.stiffness = (double)iv / 1000.0;
        } else if (lp_elem_str_eq(k, "dampingMilli") && lp_elem_to_i64(v, &iv) && iv >= 0) {
            out->spring.damping = (double)iv / 1000.0;
        } else if (lp_elem_str_eq(k, "massMilli") && lp_elem_to_i64(v, &iv) && iv > 0) {
            out->spring.mass = (double)iv / 1000.0;
        } else if (lp_elem_str_eq(k, "reducedMotion") && lp_elem_to_bool(v, &bv)) {
            out->has_reduced_motion = true;
            out->reduced_motion = bv;
        } else if (lp_elem_str_eq(k, "dismissible") && lp_elem_to_bool(v, &bv)) {
            out->dismissible = bv;
        } else if (lp_elem_str_eq(k, "maxDragPx") && lp_elem_to_i64(v, &iv) && iv > 0) {
            out->max_drag_px = (double)iv;
        } else if (lp_elem_str_eq(k, "snapThresholdPx") && lp_elem_to_i64(v, &iv) && iv > 0) {
            out->snap_threshold_px = (double)iv;
        } else if (lp_elem_str_eq(k, "detentsPx")) {
            const LpElementValue *arr = lp_elem_unwrap_native(v);
            if (arr && arr->kind == LP_ELEMENT_VECTOR) {
                out->detent_count = 0;
                for (size_t d = 0; d < arr->as.vector.count && out->detent_count < LP_MOTION_MAX_DETENTS; d++) {
                    if (lp_elem_to_i64(arr->as.vector.items[d], &iv) && iv >= 0) {
                        out->detents[out->detent_count++] = (double)iv;
                    }
                }
            }
        }
    }
}
#endif

/* ---- Core Surface Management (GTK-Independent) ---------------------------------------------- */

static LpSurfaceEntry *lp_surface_alloc(
    LpMotionPluginInstance *inst,
    const LpParsedSurfaceProps *props)
{
    if (!inst || !props) return NULL;
    uint32_t sid = props->surface_id ? props->surface_id : inst->next_surface_id++;
    if (sid >= inst->next_surface_id) inst->next_surface_id = sid + 1;

    LpSurfaceEntry *entry = lp_surface_find(inst, sid);
    if (!entry) {
        for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
            if (!inst->surfaces[i].active) {
                entry = &inst->surfaces[i];
                memset(entry, 0, sizeof(*entry));
                entry->active = true;
                entry->owner = inst;
                entry->surface_id = sid;
                entry->gesture_id = inst->next_gesture_id++;
                entry->sv_x = inst->next_sv_id++;
                entry->sv_y = inst->next_sv_id++;
                entry->sv_scale = inst->next_sv_id++;
                entry->sv_rot = inst->next_sv_id++;
                break;
            }
        }
    }
    if (!entry) return NULL;

    lp_sv_create(&inst->engine, entry->sv_x, 0.0);
    lp_sv_create(&inst->engine, entry->sv_y, 0.0);
    lp_sv_create(&inst->engine, entry->sv_scale, 1.0);
    lp_sv_create(&inst->engine, entry->sv_rot, 0.0);

    lp_binding_clear_surface(&inst->engine, entry->surface_id);
    lp_binding_add(&inst->engine, entry->surface_id, entry->sv_x, LP_PROP_TRANSLATE_X, NULL);
    lp_binding_add(&inst->engine, entry->surface_id, entry->sv_y, LP_PROP_TRANSLATE_Y, NULL);
    lp_binding_add(&inst->engine, entry->surface_id, entry->sv_scale, LP_PROP_SCALE, NULL);
    lp_binding_add(&inst->engine, entry->surface_id, entry->sv_rot, LP_PROP_ROTATE_DEG, NULL);

    LpGestureConfig gc;
    memset(&gc, 0, sizeof(gc));
    gc.id = entry->gesture_id;
    gc.surface_id = entry->surface_id;
    gc.kind = props->kind;
    gc.axis = (props->kind == LP_GESTURE_EDGE_SWIPE_BACK) ? LP_AXIS_HORIZONTAL
            : (props->kind == LP_GESTURE_DRAG_TO_DISMISS) ? LP_AXIS_VERTICAL
            : LP_AXIS_BOTH;
    gc.target_sv_x = entry->sv_x;
    gc.target_sv_y = entry->sv_y;
    gc.target_sv_scale = entry->sv_scale;
    gc.target_sv_rotation = entry->sv_rot;
    gc.container_extent_px = props->max_drag_px;
    gc.dismiss_threshold = props->snap_threshold_px;
    gc.dismissible = props->dismissible;
    gc.detent_count = props->detent_count;
    for (uint32_t d = 0; d < props->detent_count; d++) {
        gc.detents[d] = props->detents[d];
    }
    gc.snap_spring = props->spring;
    lp_gesture_register(&inst->engine, gc);

    if (props->has_reduced_motion) {
        lp_motion_set_reduced_motion(&inst->engine, props->reduced_motion);
    }
    lp_p_apply_surface_visual(inst, entry);
    return entry;
}

/* ---- GTK4 Compositor Surface & System Chrome Drivers ---------------------------------------- */

#ifndef LAKEPORT_PLUGIN_NO_GTK

static double lp_gtk_query_refresh_hz(void) {
    GdkDisplay *disp = gdk_display_get_default();
    if (!disp) return 60.0;
    GListModel *monitors = gdk_display_get_monitors(disp);
    if (!monitors || g_list_model_get_n_items(monitors) == 0) return 60.0;
    GdkMonitor *mon = GDK_MONITOR(g_list_model_get_item(monitors, 0));
    if (!mon) return 60.0;
    int mhz = gdk_monitor_get_refresh_rate(mon);
    g_object_unref(mon);
    return (mhz > 0) ? ((double)mhz / 1000.0) : 60.0;
}

static gboolean lp_p_tick_cb(GtkWidget *widget, GdkFrameClock *clock, gpointer user_data) {
    (void)widget;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)user_data;
    if (!entry || !entry->active || !entry->owner) return G_SOURCE_REMOVE;
    LpMotionPluginInstance *inst = entry->owner;
    gint64 now_us = gdk_frame_clock_get_frame_time(clock);
    double dt_sec = (inst->last_frame_us > 0 && now_us > inst->last_frame_us)
        ? (double)(now_us - inst->last_frame_us) / 1e6
        : (1.0 / lp_gtk_query_refresh_hz());
    inst->last_frame_us = now_us;
    lp_motion_plugin_step(inst, dt_sec, (double)now_us / 1000.0);
    return G_SOURCE_CONTINUE;
}

static void lp_p_drag_begin(GtkGestureDrag *g, double sx, double sy, gpointer ud) {
    (void)g;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)ud;
    if (!entry || !entry->active || !entry->owner) return;
    entry->origin_x = sx;
    entry->origin_y = sy;
    LpPointerSample s = { sx, sy, 1.0, 0.0, (double)g_get_monotonic_time() / 1000.0, LP_PHASE_BEGAN };
    lp_motion_plugin_feed_surface_pointer(entry->owner, entry->surface_id, s);
}

static void lp_p_drag_update(GtkGestureDrag *g, double ox, double oy, gpointer ud) {
    (void)g;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)ud;
    if (!entry || !entry->active || !entry->owner) return;
    LpPointerSample s = { entry->origin_x + ox, entry->origin_y + oy, 1.0, 0.0, (double)g_get_monotonic_time() / 1000.0, LP_PHASE_CHANGED };
    lp_motion_plugin_feed_surface_pointer(entry->owner, entry->surface_id, s);
}

static void lp_p_drag_end(GtkGestureDrag *g, double ox, double oy, gpointer ud) {
    (void)g;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)ud;
    if (!entry || !entry->active || !entry->owner) return;
    LpPointerSample s = { entry->origin_x + ox, entry->origin_y + oy, 1.0, 0.0, (double)g_get_monotonic_time() / 1000.0, LP_PHASE_ENDED };
    lp_motion_plugin_feed_surface_pointer(entry->owner, entry->surface_id, s);
}

static void lp_p_zoom_changed(GtkGestureZoom *g, double scale, gpointer ud) {
    (void)g;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)ud;
    if (!entry || !entry->active || !entry->owner) return;
    LpPointerSample s = { 0.0, 0.0, scale, 0.0, (double)g_get_monotonic_time() / 1000.0, LP_PHASE_CHANGED };
    lp_motion_plugin_feed_surface_pointer(entry->owner, entry->surface_id, s);
}

static void lp_p_surface_destroy(GtkWidget *widget, gpointer ud) {
    (void)widget;
    LpSurfaceEntry *entry = (LpSurfaceEntry *)ud;
    if (!entry || !entry->active) return;
    if (entry->css_provider) {
        GdkDisplay *disp = gdk_display_get_default();
        if (disp) {
            gtk_style_context_remove_provider_for_display(disp, GTK_STYLE_PROVIDER(entry->css_provider));
        }
        g_object_unref(entry->css_provider);
        entry->css_provider = NULL;
    }
    if (entry->owner) {
        lp_gesture_unregister(&entry->owner->engine, entry->gesture_id);
        lp_binding_clear_surface(&entry->owner->engine, entry->surface_id);
    }
    entry->widget = NULL;
    entry->active = false;
}

static GtkWidget *lp_p_create_surface(const LpElementValue *properties, void *user_data) {
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) return NULL;
    LpParsedSurfaceProps parsed;
    lp_parse_surface_props(properties, &parsed);
    LpSurfaceEntry *entry = lp_surface_alloc(inst, &parsed);
    if (!entry) return NULL;

    /* Real GTK4 container widget whose compositor transform/opacity is driven directly
     * by `LpMotionVisualState` (zero hardcoded placeholder rectangle). */
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_widget_set_hexpand(box, TRUE);
    gtk_widget_set_vexpand(box, TRUE);
    entry->widget = box;

    snprintf(entry->css_class, sizeof(entry->css_class), "lp-motion-surface-%p-%u",
             (void *)inst, entry->surface_id);
    gtk_widget_add_css_class(box, entry->css_class);
    entry->css_provider = gtk_css_provider_new();
    GdkDisplay *disp = gdk_display_get_default();
    if (disp) {
        gtk_style_context_add_provider_for_display(
            disp, GTK_STYLE_PROVIDER(entry->css_provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    }

    g_object_set_data(G_OBJECT(box), "lp-motion-surface-id", GUINT_TO_POINTER(entry->surface_id));
    g_signal_connect(box, "destroy", G_CALLBACK(lp_p_surface_destroy), entry);
    entry->tick_id = gtk_widget_add_tick_callback(box, lp_p_tick_cb, entry, NULL);

    GtkGesture *drag = gtk_gesture_drag_new();
    g_signal_connect(drag, "drag-begin", G_CALLBACK(lp_p_drag_begin), entry);
    g_signal_connect(drag, "drag-update", G_CALLBACK(lp_p_drag_update), entry);
    g_signal_connect(drag, "drag-end", G_CALLBACK(lp_p_drag_end), entry);
    gtk_widget_add_controller(box, GTK_EVENT_CONTROLLER(drag));

    GtkGesture *zoom = gtk_gesture_zoom_new();
    g_signal_connect(zoom, "scale-changed", G_CALLBACK(lp_p_zoom_changed), entry);
    gtk_widget_add_controller(box, GTK_EVENT_CONTROLLER(zoom));

    lp_p_apply_surface_visual(inst, entry);
    return box;
}

static void lp_p_update_surface(GtkWidget *widget, const LpElementValue *properties, void *user_data) {
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst || !widget) return;
    uint32_t sid = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(widget), "lp-motion-surface-id"));
    LpParsedSurfaceProps parsed;
    lp_parse_surface_props(properties, &parsed);
    if (parsed.surface_id == 0) parsed.surface_id = sid;
    lp_surface_alloc(inst, &parsed);
}

static bool lp_gtk_apply_titlebar(const char *title) {
    GListModel *toplevels = gtk_window_get_toplevels();
    if (!toplevels) return false;
    guint n = g_list_model_get_n_items(toplevels);
    bool applied = false;
    for (guint i = 0; i < n; i++) {
        GtkWidget *w = GTK_WIDGET(g_list_model_get_item(toplevels, i));
        if (w && GTK_IS_WINDOW(w)) {
            gtk_window_set_title(GTK_WINDOW(w), title);
            applied = true;
        }
        if (w) g_object_unref(w);
    }
    return applied;
}

static bool lp_gtk_apply_menubar(GMenu *menu) {
    GApplication *app = g_application_get_default();
    if (app && GTK_IS_APPLICATION(app)) {
        gtk_application_set_menubar(GTK_APPLICATION(app), G_MENU_MODEL(menu));
        return true;
    }
    return false;
}

#endif /* !LAKEPORT_PLUGIN_NO_GTK */

/* Parse compact "File:New,Quit|View:Zoom" or JSON {"menus":[{"title":"...","items":[{"label":"..."}]}]}
 * and return menu & item counts; when GTK is enabled, also build a real GMenu. */
static bool lp_parse_and_apply_menubar(
    const char *payload, size_t len,
    uint32_t *out_menus, uint32_t *out_items, bool *out_applied)
{
    *out_menus = 0;
    *out_items = 0;
    *out_applied = false;
    if (!payload || len == 0) return false;

#ifndef LAKEPORT_PLUGIN_NO_GTK
    GMenu *root = g_menu_new();
#endif
    const char *end = payload + len;
    const char *p = lp_skip_ws(payload, end);

    if (p < end && *p == '{') {
        if (!lp_json_is_valid_object(payload, len)) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_object_unref(root);
#endif
            return false;
        }
        const char *menus_end = NULL;
        const char *menus_val = lp_json_find_field(payload, len, "menus", &menus_end);
        if (!menus_val || *menus_val != '[') {
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_object_unref(root);
#endif
            return false;
        }
        const char *mp = lp_skip_ws(menus_val + 1, menus_end);
        while (mp < menus_end && *mp != ']') {
            const char *m_end = lp_skip_json_value(mp, menus_end, 0);
            if (!m_end || *mp != '{') {
#ifndef LAKEPORT_PLUGIN_NO_GTK
                g_object_unref(root);
#endif
                return false;
            }
            size_t mlen = (size_t)(m_end - mp);
            char mtitle[128] = {0};
            if (!lp_json_get_string(mp, mlen, "title", mtitle, sizeof(mtitle))) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
                g_object_unref(root);
#endif
                return false;
            }
#ifndef LAKEPORT_PLUGIN_NO_GTK
            GMenu *sub = g_menu_new();
#endif
            const char *items_end = NULL;
            const char *items_val = lp_json_find_field(mp, mlen, "items", &items_end);
            if (items_val && *items_val == '[') {
                const char *ip = lp_skip_ws(items_val + 1, items_end);
                while (ip < items_end && *ip != ']') {
                    const char *i_end = lp_skip_json_value(ip, items_end, 0);
                    if (!i_end || *ip != '{') break;
                    size_t ilen = (size_t)(i_end - ip);
                    bool is_sep = false;
                    lp_json_get_bool(ip, ilen, "isSeparator", &is_sep);
                    if (!is_sep) {
                        char label[128] = {0};
                        if (lp_json_get_string(ip, ilen, "label", label, sizeof(label)) && label[0]) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
                            g_menu_append(sub, label, NULL);
#endif
                            (*out_items)++;
                        }
                    }
                    ip = lp_skip_ws(i_end, items_end);
                    if (ip < items_end && *ip == ',') ip = lp_skip_ws(ip + 1, items_end);
                }
            }
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_menu_append_submenu(root, mtitle, G_MENU_MODEL(sub));
            g_object_unref(sub);
#endif
            (*out_menus)++;
            mp = lp_skip_ws(m_end, menus_end);
            if (mp < menus_end && *mp == ',') mp = lp_skip_ws(mp + 1, menus_end);
        }
    } else {
        /* Compact format: "File:New,Quit|View:Zoom" */
        char *copy = (char *)malloc(len + 1);
        if (!copy) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_object_unref(root);
#endif
            return false;
        }
        memcpy(copy, payload, len);
        copy[len] = '\0';
        char *save_m = NULL;
        for (char *mtok = strtok_r(copy, "|", &save_m); mtok; mtok = strtok_r(NULL, "|", &save_m)) {
            char *colon = strchr(mtok, ':');
            if (!colon || colon == mtok) continue;
            *colon = '\0';
#ifndef LAKEPORT_PLUGIN_NO_GTK
            GMenu *sub = g_menu_new();
#endif
            char *save_i = NULL;
            for (char *itok = strtok_r(colon + 1, ",", &save_i); itok; itok = strtok_r(NULL, ",", &save_i)) {
                if (itok[0]) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
                    g_menu_append(sub, itok, NULL);
#endif
                    (*out_items)++;
                }
            }
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_menu_append_submenu(root, mtok, G_MENU_MODEL(sub));
            g_object_unref(sub);
#endif
            (*out_menus)++;
        }
        free(copy);
        if (*out_menus == 0) {
#ifndef LAKEPORT_PLUGIN_NO_GTK
            g_object_unref(root);
#endif
            return false;
        }
    }

#ifndef LAKEPORT_PLUGIN_NO_GTK
    *out_applied = lp_gtk_apply_menubar(root);
    g_object_unref(root);
#endif
    return true;
}

/* ---- Plugin Invoke & Subscription Handlers -------------------------------------------------- */

static void lp_append_visual_json(LpStrBuf *sb, uint32_t surface_id, const LpMotionVisualState *v) {
    lp_sb_append(sb, "{\"surfaceId\":");
    lp_sb_append_u64(sb, surface_id);
    lp_sb_append(sb, ",\"translateX\":"); lp_sb_append_double(sb, v->translate_x);
    lp_sb_append(sb, ",\"translateY\":"); lp_sb_append_double(sb, v->translate_y);
    lp_sb_append(sb, ",\"scaleX\":");     lp_sb_append_double(sb, v->scale_x);
    lp_sb_append(sb, ",\"scaleY\":");     lp_sb_append_double(sb, v->scale_y);
    lp_sb_append(sb, ",\"rotateDeg\":");  lp_sb_append_double(sb, v->rotate_deg);
    lp_sb_append(sb, ",\"opacity\":");    lp_sb_append_double(sb, v->opacity);
    lp_sb_append(sb, ",\"borderRadius\":"); lp_sb_append_double(sb, v->border_radius);
    lp_sb_append(sb, ",\"backdropOpacity\":"); lp_sb_append_double(sb, v->backdrop_opacity);
    lp_sb_append_char(sb, '}');
}

static void lp_motion_invoke(
    LakeportPluginCall call, const char *method,
    const char *payload_json, size_t payload_len, void *user_data)
{
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) {
        const char *e = "motion plugin instance unavailable";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, e, strlen(e));
        return;
    }

    if (strcmp(method, "capabilities.v1") == 0) {
        double hz = 60.0;
#ifndef LAKEPORT_PLUGIN_NO_GTK
        hz = lp_gtk_query_refresh_hz();
#endif
        LpStrBuf sb;
        lp_sb_init(&sb, 192);
        lp_sb_append(&sb, "{\"version\":1,\"driver\":");
#ifndef LAKEPORT_PLUGIN_NO_GTK
        lp_sb_append_json_string(&sb, gdk_display_get_default() ? "gtk4-frame-clock" : "linux-headless-rk4");
#else
        lp_sb_append_json_string(&sb, "linux-headless-rk4");
#endif
        lp_sb_append(&sb, ",\"targetHz\":");
        lp_sb_append_u64(&sb, (unsigned long long)(hz + 0.5));
        lp_sb_append(&sb, ",\"reducedMotionSupported\":true,\"activeSurfaces\":");
        lp_sb_append_u64(&sb, lp_active_surface_count(inst));
        lp_sb_append_char(&sb, '}');
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "setReducedMotion.v1") == 0) {
        bool reduced = false;
        if (!lp_json_is_valid_object(payload_json, payload_len) ||
            !lp_json_get_bool(payload_json, payload_len, "reducedMotion", &reduced)) {
            const char *e = "setReducedMotion.v1 requires JSON object with boolean reducedMotion";
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, e, strlen(e));
            return;
        }
        lp_motion_set_reduced_motion(&inst->engine, reduced);
        const char *r = reduced ? "{\"ok\":true,\"reducedMotion\":true}" : "{\"ok\":true,\"reducedMotion\":false}";
        lakeport_plugin_resolve(call, r, strlen(r));
        return;
    }

    if (strcmp(method, "stats.v1") == 0) {
        LpStrBuf sb;
        lp_sb_init(&sb, 160);
        lp_sb_append(&sb, "{\"frames\":");
        lp_sb_append_u64(&sb, (unsigned long long)inst->engine.frame_count);
        lp_sb_append(&sb, ",\"discreteEvents\":");
        lp_sb_append_u64(&sb, (unsigned long long)inst->engine.discrete_event_total);
        lp_sb_append(&sb, ",\"reducedMotion\":");
        lp_sb_append(&sb, inst->engine.reduced_motion ? "true" : "false");
        lp_sb_append(&sb, ",\"activeSurfaces\":");
        lp_sb_append_u64(&sb, lp_active_surface_count(inst));
        lp_sb_append_char(&sb, '}');
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "state.v1") == 0) {
        LpStrBuf sb;
        lp_sb_init(&sb, 512);
        lp_sb_append(&sb, "{\"frames\":");
        lp_sb_append_u64(&sb, (unsigned long long)inst->engine.frame_count);
        lp_sb_append(&sb, ",\"discreteEvents\":");
        lp_sb_append_u64(&sb, (unsigned long long)inst->engine.discrete_event_total);
        lp_sb_append(&sb, ",\"reducedMotion\":");
        lp_sb_append(&sb, inst->engine.reduced_motion ? "true" : "false");
        lp_sb_append(&sb, ",\"surfaces\":[");
        bool first = true;
        for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
            if (!inst->surfaces[i].active) continue;
            if (!first) lp_sb_append_char(&sb, ',');
            first = false;
            LpMotionVisualState vis;
            lp_motion_eval_visual(&inst->engine, inst->surfaces[i].surface_id, &vis);
            lp_append_visual_json(&sb, inst->surfaces[i].surface_id, &vis);
        }
        lp_sb_append(&sb, "]}");
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "spring.v1") == 0) {
        uint32_t sv_id = 0;
        double target = 0.0;
        if (!lp_json_is_valid_object(payload_json, payload_len) ||
            !lp_json_get_u32(payload_json, payload_len, "sharedValueId", &sv_id) ||
            sv_id == 0 ||
            !lp_json_get_double(payload_json, payload_len, "target", &target)) {
            const char *e = "spring.v1 requires positive sharedValueId and finite target";
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, e, strlen(e));
            return;
        }
        double cur = 0.0;
        if (!lp_sv_get(&inst->engine, sv_id, &cur)) {
            lp_sv_create(&inst->engine, sv_id, 0.0);
        }
        LpSpringConfig cfg = lp_spring_default();
        double tmp = 0.0;
        if (lp_json_get_double(payload_json, payload_len, "stiffness", &tmp)) cfg.stiffness = tmp;
        if (lp_json_get_double(payload_json, payload_len, "damping", &tmp)) cfg.damping = tmp;
        if (lp_json_get_double(payload_json, payload_len, "mass", &tmp)) cfg.mass = tmp;
        if (lp_json_get_double(payload_json, payload_len, "initialVelocity", &tmp)) cfg.initial_velocity = tmp;
        lp_sv_with_spring(&inst->engine, sv_id, target, cfg);
        lp_p_sync_all_surfaces(inst);
        lp_p_flush_events(inst);
        const char *r = "{\"ok\":true}";
        lakeport_plugin_resolve(call, r, strlen(r));
        return;
    }

    if (strcmp(method, "evalVisual.v1") == 0) {
        uint32_t sid = 0;
        if (!lp_json_is_valid_object(payload_json, payload_len) ||
            !lp_json_get_u32(payload_json, payload_len, "surfaceId", &sid) || sid == 0) {
            const char *e = "evalVisual.v1 requires positive surfaceId";
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, e, strlen(e));
            return;
        }
        LpMotionVisualState vis;
        lp_motion_eval_visual(&inst->engine, sid, &vis);
        LpStrBuf sb;
        lp_sb_init(&sb, 256);
        lp_append_visual_json(&sb, sid, &vis);
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    const char *e = "unknown motion method";
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, e, strlen(e));
}

static void lp_chrome_invoke(
    LakeportPluginCall call, const char *method,
    const char *payload_json, size_t payload_len, void *user_data)
{
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) {
        const char *e = "chrome plugin instance unavailable";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, e, strlen(e));
        return;
    }

    if (strcmp(method, "preferences.v1") == 0) {
        bool prefer_dark = false;
        bool reduced = inst->engine.reduced_motion;
        double hz = 60.0;
#ifndef LAKEPORT_PLUGIN_NO_GTK
        GdkDisplay *disp = gdk_display_get_default();
        if (disp) {
            hz = lp_gtk_query_refresh_hz();
            GtkSettings *settings = gtk_settings_get_for_display(disp);
            if (settings) {
                gboolean anim = TRUE;
                gboolean dark = FALSE;
                g_object_get(settings,
                    "gtk-enable-animations", &anim,
                    "gtk-application-prefer-dark-theme", &dark,
                    NULL);
                prefer_dark = (dark != FALSE);
                reduced = (anim == FALSE);
                lp_motion_set_reduced_motion(&inst->engine, reduced);
            }
        }
#endif
        LpStrBuf sb;
        lp_sb_init(&sb, 256);
        lp_sb_append(&sb, "{\"colorScheme\":");
        lp_sb_append_json_string(&sb, prefer_dark ? "dark" : "light");
        lp_sb_append(&sb, ",\"reducedMotion\":");
        lp_sb_append(&sb, reduced ? "true" : "false");
        lp_sb_append(&sb, ",\"highContrast\":false,\"safeArea\":{\"top\":0,\"right\":0,\"bottom\":0,\"left\":0},\"refreshHz\":");
        lp_sb_append_u64(&sb, (unsigned long long)(hz + 0.5));
        lp_sb_append_char(&sb, '}');
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "setTitlebar.v1") == 0) {
        char title[LP_TITLE_MAX] = {0};
        char subtitle[LP_TITLE_MAX] = {0};
        if (!lp_json_is_valid_object(payload_json, payload_len) ||
            !lp_json_get_string(payload_json, payload_len, "title", title, sizeof(title))) {
            const char *e = "setTitlebar.v1 requires JSON object with string title";
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, e, strlen(e));
            return;
        }
        bool has_sub = lp_json_get_string(payload_json, payload_len, "subtitle", subtitle, sizeof(subtitle));
        bool transparent = false;
        bool hidden_inset = false;
        lp_json_get_bool(payload_json, payload_len, "transparent", &transparent);
        lp_json_get_bool(payload_json, payload_len, "hiddenInset", &hidden_inset);

        snprintf(inst->titlebar_title, sizeof(inst->titlebar_title), "%s", title);
        snprintf(inst->titlebar_subtitle, sizeof(inst->titlebar_subtitle), "%s", has_sub ? subtitle : "");
        inst->titlebar_transparent = transparent;
        inst->titlebar_hidden_inset = hidden_inset;

        bool applied = false;
#ifndef LAKEPORT_PLUGIN_NO_GTK
        if (gdk_display_get_default() != NULL) {
            applied = lp_gtk_apply_titlebar(inst->titlebar_title);
        }
#endif
        LpStrBuf sb;
        lp_sb_init(&sb, 256);
        lp_sb_append(&sb, "{\"applied\":");
        lp_sb_append(&sb, applied ? "true" : "false");
        lp_sb_append(&sb, ",\"platform\":\"linux-gtk4\",\"title\":");
        lp_sb_append_json_string(&sb, inst->titlebar_title);
        if (!applied) {
            lp_sb_append(&sb, ",\"reason\":\"no active GTK4 toplevel window\"");
        }
        lp_sb_append_char(&sb, '}');
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "setMenuBar.v1") == 0) {
        uint32_t mcount = 0, icount = 0;
        bool applied = false;
        if (!lp_parse_and_apply_menubar(payload_json, payload_len, &mcount, &icount, &applied)) {
            const char *e = "setMenuBar.v1 requires valid JSON menu bar or non-empty compact menu spec";
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, e, strlen(e));
            return;
        }
        inst->menu_count = mcount;
        inst->menu_item_count = icount;
        size_t copy_len = payload_len < sizeof(inst->menu_bar_spec) - 1 ? payload_len : sizeof(inst->menu_bar_spec) - 1;
        if (copy_len > 0) memcpy(inst->menu_bar_spec, payload_json, copy_len);
        inst->menu_bar_spec[copy_len] = '\0';

        LpStrBuf sb;
        lp_sb_init(&sb, 192);
        lp_sb_append(&sb, "{\"applied\":");
        lp_sb_append(&sb, applied ? "true" : "false");
        lp_sb_append(&sb, ",\"platform\":\"linux-gtk4\",\"menuCount\":");
        lp_sb_append_u64(&sb, mcount);
        lp_sb_append(&sb, ",\"itemCount\":");
        lp_sb_append_u64(&sb, icount);
        if (!applied) {
            lp_sb_append(&sb, ",\"reason\":\"no active GtkApplication instance\"");
        }
        lp_sb_append_char(&sb, '}');
        lakeport_plugin_resolve(call, sb.data, sb.len);
        lp_sb_free(&sb);
        return;
    }

    if (strcmp(method, "setStatusBar.v1") == 0) {
        const char *e = "Mobile status bar API is unsupported on Linux desktop";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNSUPPORTED_PLATFORM, e, strlen(e));
        return;
    }

    const char *e = "unknown chrome method";
    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, e, strlen(e));
}

static void lp_motion_subscribe(
    LakeportPluginCall call, const char *event_name,
    const char *payload_json, size_t payload_len, void *user_data)
{
    (void)payload_json;
    (void)payload_len;
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) {
        const char *e = "motion plugin instance unavailable";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, e, strlen(e));
        return;
    }
    if (strcmp(event_name, "events.v1") != 0) {
        const char *e = "unknown motion stream";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, e, strlen(e));
        return;
    }
    if (inst->motion_sub_count >= LP_MAX_PLUGIN_SUBS) {
        const char *e = "too many motion subscribers";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, e, strlen(e));
        return;
    }
    inst->motion_subs[inst->motion_sub_count++] = call;
}

static void lp_motion_unsubscribe(LakeportPluginCall call, void *user_data) {
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) return;
    for (size_t i = 0; i < inst->motion_sub_count; i++) {
        if (inst->motion_subs[i] == call) {
            inst->motion_subs[i] = inst->motion_subs[inst->motion_sub_count - 1];
            inst->motion_sub_count--;
            return;
        }
    }
}

static void lp_chrome_subscribe(
    LakeportPluginCall call, const char *event_name,
    const char *payload_json, size_t payload_len, void *user_data)
{
    (void)payload_json;
    (void)payload_len;
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) {
        const char *e = "chrome plugin instance unavailable";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, e, strlen(e));
        return;
    }
    if (strcmp(event_name, "preferences.v1") != 0) {
        const char *e = "unknown chrome stream";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, e, strlen(e));
        return;
    }
    if (inst->chrome_sub_count >= LP_MAX_PLUGIN_SUBS) {
        const char *e = "too many chrome subscribers";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, e, strlen(e));
        return;
    }
    inst->chrome_subs[inst->chrome_sub_count++] = call;
}

static void lp_chrome_unsubscribe(LakeportPluginCall call, void *user_data) {
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)user_data;
    if (!inst) return;
    for (size_t i = 0; i < inst->chrome_sub_count; i++) {
        if (inst->chrome_subs[i] == call) {
            inst->chrome_subs[i] = inst->chrome_subs[inst->chrome_sub_count - 1];
            inst->chrome_sub_count--;
            return;
        }
    }
}

/* ---- Public Multi-Instance API -------------------------------------------------------------- */

LpMotionPluginInstance *lp_motion_plugin_create(void) {
    LpMotionPluginInstance *inst = (LpMotionPluginInstance *)calloc(1, sizeof(*inst));
    if (!inst) return NULL;
    lp_motion_init(&inst->engine);
    inst->next_surface_id = 1;
    inst->next_gesture_id = 1;
    inst->next_sv_id = 1;
    return inst;
}

void lp_motion_plugin_destroy(LpMotionPluginInstance *inst) {
    if (!inst) return;
#ifndef LAKEPORT_PLUGIN_NO_GTK
    for (size_t i = 0; i < LP_MAX_SURFACES; i++) {
        if (inst->surfaces[i].active && inst->surfaces[i].css_provider) {
            GdkDisplay *disp = gdk_display_get_default();
            if (disp) {
                gtk_style_context_remove_provider_for_display(
                    disp, GTK_STYLE_PROVIDER(inst->surfaces[i].css_provider));
            }
            g_object_unref(inst->surfaces[i].css_provider);
            inst->surfaces[i].css_provider = NULL;
        }
    }
#endif
    free(inst);
}

void lp_motion_plugin_set_transform_hook(
    LpMotionPluginInstance *inst,
    LpMotionTransformHook hook,
    void *hook_ctx)
{
    if (!inst) return;
    inst->transform_hook = hook;
    inst->transform_hook_ctx = hook_ctx;
}

uint32_t lp_motion_plugin_attach_surface(
    LpMotionPluginInstance *inst,
    uint32_t requested_surface_id,
    LpGestureKind kind,
    LpSpringConfig spring)
{
    if (!inst) return 0;
    LpParsedSurfaceProps p;
    memset(&p, 0, sizeof(p));
    p.surface_id = requested_surface_id;
    p.kind = kind;
    p.spring = spring;
    p.dismissible = true;
    p.max_drag_px = 220.0;
    p.snap_threshold_px = 110.0;
    LpSurfaceEntry *entry = lp_surface_alloc(inst, &p);
    return entry ? entry->surface_id : 0;
}

bool lp_motion_plugin_feed_surface_pointer(
    LpMotionPluginInstance *inst,
    uint32_t surface_id,
    LpPointerSample sample)
{
    LpSurfaceEntry *entry = lp_surface_find(inst, surface_id);
    if (!entry) return false;
    bool ok = lp_gesture_feed(&inst->engine, entry->gesture_id, sample);
    lp_p_apply_surface_visual(inst, entry);
    lp_p_flush_events(inst);
    return ok;
}

bool lp_motion_plugin_step(LpMotionPluginInstance *inst, double dt_sec, double now_ms) {
    if (!inst) return false;
    bool active = lp_motion_tick(&inst->engine, dt_sec, now_ms);
    lp_p_sync_all_surfaces(inst);
    lp_p_flush_events(inst);
    return active;
}

bool lp_motion_plugin_get_surface_visual(
    const LpMotionPluginInstance *inst,
    uint32_t surface_id,
    LpMotionVisualState *out)
{
    if (!inst || !out) return false;
    const LpSurfaceEntry *entry = lp_surface_find_const(inst, surface_id);
    if (!entry) return false;
    lp_motion_eval_visual(&inst->engine, surface_id, out);
    return true;
}

LpMotionEngine *lp_motion_plugin_engine(LpMotionPluginInstance *inst) {
    return inst ? &inst->engine : NULL;
}

bool lp_motion_plugin_register(LpMotionPluginInstance *inst) {
    if (!inst) return false;
    bool ok = true;
    ok = lakeport_register_plugin(
        "dev.lakeport.motion", lp_motion_invoke, lp_motion_subscribe, lp_motion_unsubscribe, inst) && ok;
    ok = lakeport_register_plugin(
        "dev.lakeport.chrome", lp_chrome_invoke, lp_chrome_subscribe, lp_chrome_unsubscribe, inst) && ok;
#ifndef LAKEPORT_PLUGIN_NO_GTK
    ok = lakeport_register_native_view(
        "dev.lakeport.motion.surface", lp_p_create_surface, lp_p_update_surface, NULL, inst) && ok;
#else
    ok = lakeport_register_native_view(
        "dev.lakeport.motion.surface", NULL, NULL, NULL, inst) && ok;
#endif
    return ok;
}

void lp_motion_linux_plugin_init(void) {
    LpMotionPluginInstance *inst = lp_motion_plugin_create();
    if (inst) {
        lp_motion_plugin_register(inst);
    }
}
