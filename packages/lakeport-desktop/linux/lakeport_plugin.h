/*
 * Lakeport Desktop (Linux C11) — Public Native Plugin & Native View SDK Header
 *
 * Included by `lakeport_linux_host.c` and by native `linuxC` plugins compiled with
 * `-I packages/lakeport-desktop/linux`.
 *
 * Implements the Capacitor / Expo-Modules style contract from `LakeportEffects.Plugin`:
 *   - Unregistered `pluginId` on `pluginInvoke` (16) or `pluginSubscribe` (17) deterministically
 *     settles with `(17, reqId, 0, "UNSUPPORTED_PLATFORM: <pluginId>")`.
 *   - Unregistered `<native-view view="...">` seamlessly renders its fallback semantic children;
 *     registered `<native-view>` mounts/updates its `GtkWidget` overlay (or invokes its Cairo draw
 *     hook) and suppresses fallback semantic children.
 */
#ifndef LAKEPORT_PLUGIN_LINUX_H
#define LAKEPORT_PLUGIN_LINUX_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "../../lakeport-host/native/element_value.h"

#ifndef LAKEPORT_PLUGIN_NO_GTK
#include <gtk/gtk.h>
#else
typedef struct _GtkWidget GtkWidget;
typedef struct _cairo cairo_t;
#endif

#ifdef __cplusplus
extern "C" {
#endif

#ifndef LAKEPORT_PLUGIN_ERR_CODES_DEFINED
#define LAKEPORT_PLUGIN_ERR_CODES_DEFINED
typedef enum LakeportPluginErrorCode {
    LAKEPORT_PLUGIN_ERR_UNSUPPORTED_PLATFORM = 0,
    LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED      = 1,
    LAKEPORT_PLUGIN_ERR_PERMISSION_DENIED    = 2,
    LAKEPORT_PLUGIN_ERR_INVALID_ARGS         = 3,
    LAKEPORT_PLUGIN_ERR_UNAVAILABLE          = 4,
    LAKEPORT_PLUGIN_ERR_CANCELLED            = 5,
    LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR        = 6
} LakeportPluginErrorCode;
#endif

typedef uint64_t LakeportPluginCall;
/* Nonzero opaque host capability; never a wire ID or pointer. Never recycled.
 * Resolve/reject consume a call; emit requires a subscription. Cancellation
 * receives the original capability. Invalid/stale/closed/exhausted calls return
 * false. Payload spans are exact; NULL is valid only with zero length. */

/* ---- Native Plugin Method & Event Stream Callbacks ------------------------------------------ */

/* Invoked on `EffectReq.pluginInvoke` (16). May call `lakeport_plugin_resolve` or
 * `lakeport_plugin_reject` synchronously on the calling thread OR asynchronously from a worker. */
typedef void (*LakeportPluginInvokeFn)(
    LakeportPluginCall call,
    const char *method,
    const char *payload_json,
    size_t      payload_len,
    void       *user_data);

/* Invoked on `EffectReq.pluginSubscribe` (17), with an opaque subscription capability. May emit 0..N events via
 * `lakeport_plugin_emit_event(call, json, strlen(json))` or reject via `lakeport_plugin_reject(sub_id, ...)`. */
typedef void (*LakeportPluginSubscribeFn)(
    LakeportPluginCall call,
    const char *event_name,
    const char *payload_json,
    size_t      payload_len,
    void       *user_data);

/* Invoked on `EffectReq.pluginUnsubscribe` (18) when `sub_id` is cancelled. */
typedef void (*LakeportPluginUnsubscribeFn)(
    LakeportPluginCall call,
    void    *user_data);

/* Register (or replace) a native plugin implementation for `plugin_id`. */
bool lakeport_register_plugin(
    const char                 *plugin_id,
    LakeportPluginInvokeFn      invoke,
    LakeportPluginSubscribeFn   subscribe,
    LakeportPluginUnsubscribeFn unsubscribe,
    void                       *user_data);

/* Thread-safe completion / streaming helpers (safe from main thread or worker pthreads): */
bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload_json, size_t payload_len);
bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *message, size_t payload_len);
bool lakeport_plugin_emit_event(LakeportPluginCall call, const char *payload_json, size_t payload_len);

/* Native view properties are the validated Structural NativeValue tagged tree:
 * ordered [key,value] pairs, value [tag,payload], integers as exact signed magnitude spans.
 * Borrowed for the duration of the callback. No JSON parsing or data attributes. */
/* ---- Native View (`<native-view view="..." props={...}>`) Registry -------------------------- */

typedef GtkWidget *(*LakeportNativeViewCreateFn)(const LpElementValue *properties, void *user_data);
typedef void       (*LakeportNativeViewUpdateFn)(GtkWidget *widget, const LpElementValue *properties, void *user_data);
typedef void       (*LakeportNativeViewCairoDrawFn)(
    cairo_t    *cr,
    double      width,
    double      height,
    const LpElementValue *properties,
    void       *user_data);

/* Register a GTK4 widget factory and/or Cairo draw hook for `view_type`.
 * When registered, `<native-view view="view_type">` mounts/draws the native view and suppresses
 * fallback semantic children. When unregistered, fallback semantic children render seamlessly. */
bool lakeport_register_native_view(
    const char                   *view_type,
    LakeportNativeViewCreateFn    create_widget,
    LakeportNativeViewUpdateFn    update_widget,
    LakeportNativeViewCairoDrawFn draw_cairo,
    void                         *user_data);

bool lakeport_has_native_view(const char *view_type);

/* Reset all registered plugins and native views (primarily for unit tests). */
void lakeport_clear_registered_plugins(void);

/* Optional autolink hook emitted by `DesktopPackager.lean` when `lakefile.toml` declares `linuxC`
 * plugins. Declared weak so standalone builds without autolinked plugins link cleanly. */
#if defined(__GNUC__) || defined(__clang__)
__attribute__((weak)) void lakeport_autolink_register_plugins(void);
#else
void lakeport_autolink_register_plugins(void);
#endif

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_PLUGIN_LINUX_H */
