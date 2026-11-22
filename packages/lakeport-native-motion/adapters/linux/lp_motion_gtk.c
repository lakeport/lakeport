/*
 * Lakeport Native Motion — Linux GTK4 Frame-Clock, Gesture & System Chrome Driver (C11)
 *
 * Thin wrapper around the canonical multi-instance GTK4 plugin implementation in
 * `packages/lakeport-virtual/native/linux/lp_gesture_spring_plugin.c` (compiled with
 * `LP_MOTION_EXTERNAL_CORE` when linked alongside `src/lp_gesture_spring.c`).
 */
#ifndef LP_MOTION_EXTERNAL_CORE
#define LP_MOTION_EXTERNAL_CORE 1
#endif
#include "../../../lakeport-virtual/native/linux/lp_gesture_spring_plugin.c"
