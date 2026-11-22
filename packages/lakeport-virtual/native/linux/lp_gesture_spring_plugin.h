/*
 * Lakeport Virtual — Linux GTK4 Motion & Chrome Plugin Public Interface
 *
 * Exposes multi-instance lifecycle, scene-node transform hooks, and direct
 * stepping helpers backed by the single canonical `lakeport-native-motion` engine.
 */
#ifndef LP_GESTURE_SPRING_PLUGIN_H
#define LP_GESTURE_SPRING_PLUGIN_H

#include "../../../lakeport-native-motion/include/lp_gesture_spring.h"
#include "lakeport_plugin.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LpMotionPluginInstance LpMotionPluginInstance;

/* Host scene-node transform callback fired whenever a surface's visual state updates. */
typedef void (*LpMotionTransformHook)(
    uint32_t surface_id,
    const LpMotionVisualState *visual,
    void *hook_ctx);

/* Allocate / free an isolated plugin instance (zero global singleton state). */
LpMotionPluginInstance *lp_motion_plugin_create(void);
void lp_motion_plugin_destroy(LpMotionPluginInstance *inst);

/* Register an instance's plugins (`dev.lakeport.motion`, `dev.lakeport.chrome`)
 * and native view (`dev.lakeport.motion.surface`) with the Lakeport host. */
bool lp_motion_plugin_register(LpMotionPluginInstance *inst);

/* Attach a host scene-node transform hook (invoked on mount, gesture input, and frame tick). */
void lp_motion_plugin_set_transform_hook(
    LpMotionPluginInstance *inst,
    LpMotionTransformHook hook,
    void *hook_ctx);

/* Register a logical motion surface without requiring a GTK display (useful for
 * headless hosts and unit tests). Returns assigned surface_id (or 0 on failure). */
uint32_t lp_motion_plugin_attach_surface(
    LpMotionPluginInstance *inst,
    uint32_t requested_surface_id,
    LpGestureKind kind,
    LpSpringConfig spring);

/* Feed pointer input for a surface's gesture and flush visual transforms & discrete events. */
bool lp_motion_plugin_feed_surface_pointer(
    LpMotionPluginInstance *inst,
    uint32_t surface_id,
    LpPointerSample sample);

/* Advance the instance's physics engine by `dt_sec`, emit discrete events, and invoke transform hooks. */
bool lp_motion_plugin_step(LpMotionPluginInstance *inst, double dt_sec, double now_ms);

/* Inspect the latest evaluated compositor visual state for a surface. */
bool lp_motion_plugin_get_surface_visual(
    const LpMotionPluginInstance *inst,
    uint32_t surface_id,
    LpMotionVisualState *out);

/* Direct access to the underlying canonical motion engine owned by `inst`. */
LpMotionEngine *lp_motion_plugin_engine(LpMotionPluginInstance *inst);

/* Autolink entrypoint invoked by `lakeport build linux` (`[lakeport.plugin].linuxInitSymbols`). */
void lp_motion_linux_plugin_init(void);

#ifdef __cplusplus
}
#endif

#endif /* LP_GESTURE_SPRING_PLUGIN_H */
