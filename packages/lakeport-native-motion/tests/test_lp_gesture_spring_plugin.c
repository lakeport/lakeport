/*
 * Unit tests for the un-stubbed multi-instance `lp_gesture_spring_plugin.c`
 * backed by the canonical `packages/lakeport-native-motion` engine.
 */
#define _POSIX_C_SOURCE 200809L
#include "../../lakeport-virtual/native/linux/lp_gesture_spring_plugin.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct RegEntry {
    char id[64];
    LakeportPluginInvokeFn invoke;
    LakeportPluginSubscribeFn subscribe;
    LakeportPluginUnsubscribeFn unsubscribe;
    void *user_data;
} RegEntry;

static RegEntry g_regs[8];
static size_t g_reg_count = 0;

static bool g_last_ok = false;
static LakeportPluginErrorCode g_last_err = LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;
static char g_last_payload[4096];
static char g_last_event[4096];
static size_t g_event_count = 0;
static uint64_t g_next_call = 1;

bool lakeport_register_plugin(const char *plugin_id, LakeportPluginInvokeFn invoke,
                              LakeportPluginSubscribeFn subscribe,
                              LakeportPluginUnsubscribeFn unsubscribe, void *user_data) {
    for (size_t i = 0; i < g_reg_count; i++) {
        if (strcmp(g_regs[i].id, plugin_id) == 0) {
            g_regs[i].invoke = invoke;
            g_regs[i].subscribe = subscribe;
            g_regs[i].unsubscribe = unsubscribe;
            g_regs[i].user_data = user_data;
            return true;
        }
    }
    if (g_reg_count >= 8) return false;
    snprintf(g_regs[g_reg_count].id, sizeof(g_regs[0].id), "%s", plugin_id);
    g_regs[g_reg_count].invoke = invoke;
    g_regs[g_reg_count].subscribe = subscribe;
    g_regs[g_reg_count].unsubscribe = unsubscribe;
    g_regs[g_reg_count].user_data = user_data;
    g_reg_count++;
    return true;
}

bool lakeport_register_native_view(const char *view_type, LakeportNativeViewCreateFn c,
                                   LakeportNativeViewUpdateFn u, LakeportNativeViewCairoDrawFn d, void *ud) {
    (void)view_type; (void)c; (void)u; (void)d; (void)ud;
    return true;
}

bool lakeport_has_native_view(const char *view_type) {
    (void)view_type;
    return true;
}

void lakeport_clear_registered_plugins(void) {
    g_reg_count = 0;
}

bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    (void)call;
    g_last_ok = true;
    size_t n = payload_len < sizeof(g_last_payload) - 1 ? payload_len : sizeof(g_last_payload) - 1;
    if (n) memcpy(g_last_payload, payload_json, n);
    g_last_payload[n] = '\0';
    return true;
}

bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *message, size_t len) {
    (void)call;
    g_last_ok = false;
    g_last_err = code;
    size_t n = len < sizeof(g_last_payload) - 1 ? len : sizeof(g_last_payload) - 1;
    if (n) memcpy(g_last_payload, message, n);
    g_last_payload[n] = '\0';
    return true;
}

bool lakeport_plugin_emit_event(LakeportPluginCall call, const char *payload_json, size_t payload_len) {
    (void)call;
    g_event_count++;
    size_t n = payload_len < sizeof(g_last_event) - 1 ? payload_len : sizeof(g_last_event) - 1;
    if (n) memcpy(g_last_event, payload_json, n);
    g_last_event[n] = '\0';
    return true;
}

static RegEntry *find_reg(const char *id) {
    for (size_t i = 0; i < g_reg_count; i++) {
        if (strcmp(g_regs[i].id, id) == 0) return &g_regs[i];
    }
    return NULL;
}

static bool invoke_plugin(const char *id, const char *method, const char *payload) {
    RegEntry *r = find_reg(id);
    assert(r != NULL);
    g_last_ok = false;
    g_last_payload[0] = '\0';
    r->invoke(g_next_call++, method, payload, strlen(payload), r->user_data);
    return g_last_ok;
}

typedef struct HookRecord {
    uint32_t calls;
    uint32_t last_surface_id;
    LpMotionVisualState last_visual;
} HookRecord;

static void record_transform_hook(uint32_t surface_id, const LpMotionVisualState *vis, void *ctx) {
    HookRecord *hr = (HookRecord *)ctx;
    hr->calls++;
    hr->last_surface_id = surface_id;
    hr->last_visual = *vis;
}

int main(void) {
    /* 1. Multi-instance isolation (zero shared global singleton state) */
    LpMotionPluginInstance *instA = lp_motion_plugin_create();
    LpMotionPluginInstance *instB = lp_motion_plugin_create();
    assert(instA != NULL && instB != NULL);

    HookRecord hookA = {0};
    HookRecord hookB = {0};
    lp_motion_plugin_set_transform_hook(instA, record_transform_hook, &hookA);
    lp_motion_plugin_set_transform_hook(instB, record_transform_hook, &hookB);

    uint32_t sA = lp_motion_plugin_attach_surface(instA, 10, LP_GESTURE_PAN, lp_spring_bouncy());
    uint32_t sB = lp_motion_plugin_attach_surface(instB, 10, LP_GESTURE_PAN, lp_spring_snappy());
    assert(sA == 10 && sB == 10);

    /* Drag surface A by +80px; surface B must remain completely untouched at 0px */
    LpPointerSample p0 = { 0.0, 0.0, 1.0, 0.0, 0.0, LP_PHASE_BEGAN };
    LpPointerSample p1 = { 80.0, 20.0, 1.0, 0.0, 16.0, LP_PHASE_CHANGED };
    assert(lp_motion_plugin_feed_surface_pointer(instA, 10, p0));
    assert(lp_motion_plugin_feed_surface_pointer(instA, 10, p1));

    LpMotionVisualState visA, visB;
    assert(lp_motion_plugin_get_surface_visual(instA, 10, &visA));
    assert(lp_motion_plugin_get_surface_visual(instB, 10, &visB));
    assert(fabs(visA.translate_x - 80.0) < 1e-6);
    assert(fabs(visA.translate_y - 20.0) < 1e-6);
    assert(fabs(visB.translate_x) < 1e-6);
    assert(fabs(visB.translate_y) < 1e-6);
    assert(hookA.calls > 0 && fabs(hookA.last_visual.translate_x - 80.0) < 1e-6);
    assert(fabs(hookB.last_visual.translate_x) < 1e-6);

    /* Release drag on A and step physics to rest; transform hook receives settled visual */
    LpPointerSample p2 = { 80.0, 20.0, 1.0, 0.0, 32.0, LP_PHASE_ENDED };
    assert(lp_motion_plugin_feed_surface_pointer(instA, 10, p2));
    double now = 40.0;
    for (int i = 0; i < 600; i++) {
        if (!lp_motion_plugin_step(instA, 1.0 / 120.0, now)) break;
        now += 1000.0 / 120.0;
    }
    assert(lp_motion_plugin_get_surface_visual(instA, 10, &visA));
    assert(fabs(visA.translate_x) < 1e-6 && fabs(visA.translate_y) < 1e-6);
    assert(fabs(hookA.last_visual.translate_x) < 1e-6);

    /* 2. RPC validation, JSON escaping, honest chrome methods, discrete event emission */
    assert(lp_motion_plugin_register(instA));
    RegEntry *motionReg = find_reg("dev.lakeport.motion");
    assert(motionReg != NULL);
    LakeportPluginCall subCall = g_next_call++;
    motionReg->subscribe(subCall, "events.v1", "{}", 2, motionReg->user_data);

    assert(invoke_plugin("dev.lakeport.motion", "capabilities.v1", "{}"));
    assert(strstr(g_last_payload, "\"reducedMotionSupported\":true") != NULL);
    assert(strstr(g_last_payload, "\"activeSurfaces\":1") != NULL);

    /* Reject malformed setReducedMotion.v1 (must NOT blindly match substring "true"!) */
    assert(!invoke_plugin("dev.lakeport.motion", "setReducedMotion.v1", "{\"note\":\"true\"}"));
    assert(g_last_err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);
    assert(invoke_plugin("dev.lakeport.motion", "setReducedMotion.v1", "{\"reducedMotion\":true}"));
    assert(strstr(g_last_payload, "\"reducedMotion\":true") != NULL);
    assert(lp_motion_plugin_engine(instA)->reduced_motion == true);
    assert(lp_motion_plugin_engine(instB)->reduced_motion == false);

    /* Trigger a spring while reducedMotion=true => snaps immediately & emits springSettled */
    g_event_count = 0;
    assert(invoke_plugin("dev.lakeport.motion", "spring.v1", "{\"sharedValueId\":1,\"target\":145.5}"));
    assert(g_event_count >= 1);
    assert(strstr(g_last_event, "\"type\":\"springSettled\"") != NULL);

    assert(invoke_plugin("dev.lakeport.motion", "evalVisual.v1", "{\"surfaceId\":10}"));
    assert(strstr(g_last_payload, "\"translateX\":145.5000") != NULL);

    /* Chrome setTitlebar.v1 safely escapes quotes, backslashes, newlines, control chars */
    assert(invoke_plugin("dev.lakeport.chrome", "setTitlebar.v1",
                         "{\"title\":\"Lakeport \\\"App\\\"\\nLine2\\\\End\",\"transparent\":true}"));
    assert(strstr(g_last_payload, "\\\"App\\\"") != NULL);
    assert(strstr(g_last_payload, "\\nLine2\\\\End") != NULL);
    assert(strstr(g_last_payload, "\"applied\":false") != NULL); /* honest when no GTK window */

    /* Chrome setMenuBar.v1 accepts JSON menu bar & compact spec; rejects invalid */
    assert(invoke_plugin("dev.lakeport.chrome", "setMenuBar.v1",
                         "{\"menus\":[{\"title\":\"File\",\"items\":[{\"id\":\"new\",\"label\":\"New\"},{\"id\":\"sep\",\"label\":\"\",\"isSeparator\":true},{\"id\":\"quit\",\"label\":\"Quit\"}]}]}"));
    assert(strstr(g_last_payload, "\"menuCount\":1") != NULL);
    assert(strstr(g_last_payload, "\"itemCount\":2") != NULL);
    assert(!invoke_plugin("dev.lakeport.chrome", "setMenuBar.v1", ""));
    assert(g_last_err == LAKEPORT_PLUGIN_ERR_INVALID_ARGS);

    /* Chrome setStatusBar.v1 must honestly reject UNSUPPORTED_PLATFORM on Linux desktop */
    assert(!invoke_plugin("dev.lakeport.chrome", "setStatusBar.v1", "{\"style\":\"dark-content\"}"));
    assert(g_last_err == LAKEPORT_PLUGIN_ERR_UNSUPPORTED_PLATFORM);

    motionReg->unsubscribe(subCall, motionReg->user_data);
    lp_motion_plugin_destroy(instA);
    lp_motion_plugin_destroy(instB);

    printf("[PASS] test_lp_gesture_spring_plugin: all multi-instance, transform hook, JSON escaping & honest chrome tests passed\n");
    return 0;
}
