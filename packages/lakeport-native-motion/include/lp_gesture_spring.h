/*
 * Lakeport Native Motion — 120Hz UI-Thread Gesture & Spring Physics Engine (C11)
 *
 * Runs directly on the host UI thread (CADisplayLink / Choreographer / GTK GdkFrameClock /
 * DirectComposition / requestAnimationFrame) with zero per-frame Lean round-trips.
 * Lean declares shared values, spring/timing curves, interpolation mappings, and gesture
 * bindings; this engine updates compositor transforms/opacity/clipping at 60-240Hz and
 * notifies Lean ONLY on discrete transitions (gesture start/end, snap threshold crossed,
 * detent selected, sheet dismissed, swipe-back committed/cancelled, spring settled).
 */
#ifndef LP_GESTURE_SPRING_H
#define LP_GESTURE_SPRING_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LP_MOTION_MAX_SHARED_VALUES   64
#define LP_MOTION_MAX_INTERP_STOPS    16
#define LP_MOTION_MAX_BINDINGS        32
#define LP_MOTION_MAX_GESTURES        16
#define LP_MOTION_MAX_DETENTS          8
#define LP_MOTION_MAX_EVENTS          64
#define LP_MOTION_VEL_HISTORY          8

/* ---- Shared Value Animation Mode ------------------------------------------------------------ */

typedef enum LpAnimMode {
    LP_ANIM_IDLE   = 0,
    LP_ANIM_SPRING = 1,
    LP_ANIM_TIMING = 2,
    LP_ANIM_DECAY  = 3
} LpAnimMode;

typedef enum LpEasingKind {
    LP_EASE_LINEAR       = 0,
    LP_EASE_IN           = 1,
    LP_EASE_OUT          = 2,
    LP_EASE_IN_OUT       = 3,
    LP_EASE_CUBIC_BEZIER = 4
} LpEasingKind;

typedef enum LpExtrapolateMode {
    LP_EXTRAPOLATE_CLAMP    = 0,
    LP_EXTRAPOLATE_EXTEND   = 1,
    LP_EXTRAPOLATE_IDENTITY = 2
} LpExtrapolateMode;

/* Spring parameters (defaults: stiffness=180, damping=20, mass=1.0). */
typedef struct LpSpringConfig {
    double stiffness;
    double damping;
    double mass;
    double initial_velocity;
    double rest_displacement_threshold;
    double rest_speed_threshold;
    bool   overshoot_clamping;
} LpSpringConfig;

typedef struct LpTimingConfig {
    double       duration_ms;
    LpEasingKind easing;
    double       x1, y1, x2, y2; /* cubic-bezier control points */
} LpTimingConfig;

typedef struct LpDecayConfig {
    double velocity;
    double deceleration; /* e.g. 0.998 per ms (iOS UIScrollView default) */
    bool   clamp_enabled;
    double clamp_min;
    double clamp_max;
} LpDecayConfig;

typedef struct LpSharedValue {
    uint32_t       id;
    bool           active;
    double         value;
    double         velocity;
    double         target;
    LpAnimMode     mode;
    LpSpringConfig spring;
    LpTimingConfig timing;
    LpDecayConfig  decay;
    double         timing_start_value;
    double         timing_elapsed_ms;
    bool           has_threshold;
    double         threshold_value;
    bool           threshold_crossed;
} LpSharedValue;

/* ---- Declarative Interpolation & Visual Property Bindings ----------------------------------- */

typedef enum LpVisualProp {
    LP_PROP_TRANSLATE_X      = 0,
    LP_PROP_TRANSLATE_Y      = 1,
    LP_PROP_SCALE            = 2,
    LP_PROP_SCALE_X          = 3,
    LP_PROP_SCALE_Y          = 4,
    LP_PROP_ROTATE_DEG       = 5,
    LP_PROP_OPACITY          = 6,
    LP_PROP_CLIP_TOP         = 7,
    LP_PROP_CLIP_RIGHT       = 8,
    LP_PROP_CLIP_BOTTOM      = 9,
    LP_PROP_CLIP_LEFT        = 10,
    LP_PROP_BORDER_RADIUS    = 11,
    LP_PROP_BACKDROP_OPACITY = 12
} LpVisualProp;

typedef struct LpInterpolation {
    uint32_t          stop_count;
    double            input_range[LP_MOTION_MAX_INTERP_STOPS];
    double            output_range[LP_MOTION_MAX_INTERP_STOPS];
    LpExtrapolateMode extrapolate_left;
    LpExtrapolateMode extrapolate_right;
} LpInterpolation;

typedef struct LpVisualBinding {
    bool            active;
    uint32_t        surface_id;
    uint32_t        shared_value_id;
    LpVisualProp    prop;
    bool            use_interpolation;
    LpInterpolation interp;
} LpVisualBinding;

/* Compositor-ready UI-thread visual state for one surface. */
typedef struct LpMotionVisualState {
    double translate_x;
    double translate_y;
    double scale_x;
    double scale_y;
    double rotate_deg;
    double opacity;
    double clip_top;
    double clip_right;
    double clip_bottom;
    double clip_left;
    double border_radius;
    double backdrop_opacity;
} LpMotionVisualState;

/* ---- Gesture Recognizer State Machine ------------------------------------------------------- */

typedef enum LpGestureKind {
    LP_GESTURE_PAN             = 0,
    LP_GESTURE_SWIPE           = 1,
    LP_GESTURE_PINCH           = 2,
    LP_GESTURE_ROTATION        = 3,
    LP_GESTURE_LONG_PRESS      = 4,
    LP_GESTURE_DRAG_TO_DISMISS = 5,
    LP_GESTURE_EDGE_SWIPE_BACK = 6
} LpGestureKind;

typedef enum LpGesturePhase {
    LP_PHASE_BEGAN     = 0,
    LP_PHASE_CHANGED   = 1,
    LP_PHASE_ENDED     = 2,
    LP_PHASE_CANCELLED = 3
} LpGesturePhase;

typedef enum LpGestureAxis {
    LP_AXIS_BOTH       = 0,
    LP_AXIS_HORIZONTAL = 1,
    LP_AXIS_VERTICAL   = 2
} LpGestureAxis;

typedef struct LpGestureConfig {
    uint32_t       id;
    uint32_t       surface_id;
    LpGestureKind  kind;
    LpGestureAxis  axis;
    uint32_t       target_sv_x;         /* 0 if unbound */
    uint32_t       target_sv_y;         /* 0 if unbound */
    uint32_t       target_sv_scale;     /* 0 if unbound (pinch) */
    uint32_t       target_sv_rotation;  /* 0 if unbound (rotation) */
    double         activation_slop_px;  /* default 6.0 */
    double         edge_width_px;       /* default 28.0 for EDGE_SWIPE_BACK */
    double         container_extent_px; /* sheet height or screen width */
    double         dismiss_threshold;   /* fraction 0..1 or px */
    double         velocity_threshold;  /* px/s for fling commit */
    double         long_press_ms;       /* default 450.0 */
    double         rubber_band_factor;  /* default 0.55 */
    uint32_t       detent_count;        /* 0..LP_MOTION_MAX_DETENTS */
    double         detents[LP_MOTION_MAX_DETENTS]; /* ascending offsets in px */
    bool           dismissible;
    LpSpringConfig snap_spring;
} LpGestureConfig;

typedef struct LpVelocitySample {
    double x;
    double y;
    double t_ms;
} LpVelocitySample;

typedef struct LpGestureInstance {
    bool             active;
    LpGestureConfig  cfg;
    bool             tracking;
    bool             activated;
    bool             long_press_fired;
    double           start_x;
    double           start_y;
    double           start_time_ms;
    double           base_sv_x;
    double           base_sv_y;
    double           base_sv_scale;
    double           base_sv_rotation;
    double           last_x;
    double           last_y;
    int32_t          active_detent;
    uint32_t         vel_count;
    uint32_t         vel_head;
    LpVelocitySample vel_ring[LP_MOTION_VEL_HISTORY];
} LpGestureInstance;

typedef struct LpPointerSample {
    double         x;
    double         y;
    double         scale;        /* 1.0 for non-pinch */
    double         rotation_deg; /* 0.0 for non-rotation */
    double         timestamp_ms;
    LpGesturePhase phase;
} LpPointerSample;

/* ---- Discrete Events Emitted Back to Lean (NEVER per-frame!) -------------------------------- */

typedef enum LpDiscreteEventKind {
    LP_EVENT_NONE                   = 0,
    LP_EVENT_GESTURE_START          = 1,
    LP_EVENT_GESTURE_END            = 2,
    LP_EVENT_SNAP_THRESHOLD_CROSSED = 3,
    LP_EVENT_SPRING_SETTLED         = 4,
    LP_EVENT_SHEET_DISMISSED        = 5,
    LP_EVENT_DETENT_CHANGED         = 6,
    LP_EVENT_SWIPE_BACK_COMMITTED   = 7,
    LP_EVENT_SWIPE_BACK_CANCELLED   = 8,
    LP_EVENT_LONG_PRESS_TRIGGERED   = 9,
    LP_EVENT_SWIPE_DETECTED         = 10
} LpDiscreteEventKind;

typedef struct LpDiscreteEvent {
    LpDiscreteEventKind kind;
    uint32_t            source_id;  /* gesture_id or shared_value_id */
    uint32_t            surface_id;
    int32_t             int_arg;    /* detent index, swipe direction, etc. */
    double              value;      /* final position/progress */
    double              velocity;   /* release velocity */
} LpDiscreteEvent;

/* ---- System Chrome Shared C Structs --------------------------------------------------------- */

typedef struct LpChromeSafeArea {
    double top;
    double right;
    double bottom;
    double left;
} LpChromeSafeArea;

typedef enum LpStatusBarStyle {
    LP_STATUS_BAR_DEFAULT       = 0,
    LP_STATUS_BAR_LIGHT_CONTENT = 1,
    LP_STATUS_BAR_DARK_CONTENT  = 2
} LpStatusBarStyle;

typedef struct LpChromeStatusBar {
    LpStatusBarStyle style;
    bool             hidden;
    bool             animated;
} LpChromeStatusBar;

/* ---- Engine State --------------------------------------------------------------------------- */

typedef struct LpMotionEngine {
    LpSharedValue    values[LP_MOTION_MAX_SHARED_VALUES];
    LpVisualBinding  bindings[LP_MOTION_MAX_BINDINGS];
    LpGestureInstance gestures[LP_MOTION_MAX_GESTURES];
    LpDiscreteEvent  events[LP_MOTION_MAX_EVENTS];
    uint32_t         event_head;
    uint32_t         event_count;
    bool             reduced_motion;
    uint64_t         frame_count;
    uint64_t         discrete_event_total;
} LpMotionEngine;

/* ---- Public API ----------------------------------------------------------------------------- */

void lp_motion_init(LpMotionEngine *engine);
void lp_motion_set_reduced_motion(LpMotionEngine *engine, bool reduced_motion);

LpSpringConfig lp_spring_default(void);
LpSpringConfig lp_spring_bouncy(void);
LpSpringConfig lp_spring_snappy(void);
LpSpringConfig lp_spring_gentle(void);
LpTimingConfig lp_timing_default(double duration_ms);

/* Shared values */
bool   lp_sv_create(LpMotionEngine *engine, uint32_t id, double initial_value);
bool   lp_sv_set(LpMotionEngine *engine, uint32_t id, double value);
bool   lp_sv_get(const LpMotionEngine *engine, uint32_t id, double *out_value);
bool   lp_sv_get_velocity(const LpMotionEngine *engine, uint32_t id, double *out_velocity);
bool   lp_sv_set_threshold(LpMotionEngine *engine, uint32_t id, double threshold);
bool   lp_sv_with_spring(LpMotionEngine *engine, uint32_t id, double target, LpSpringConfig cfg);
bool   lp_sv_with_timing(LpMotionEngine *engine, uint32_t id, double target, LpTimingConfig cfg);
bool   lp_sv_with_decay(LpMotionEngine *engine, uint32_t id, LpDecayConfig cfg);
bool   lp_sv_cancel(LpMotionEngine *engine, uint32_t id);

/* Pure math helpers */
double lp_eval_easing(LpTimingConfig cfg, double t);
double lp_interpolate(double value, const LpInterpolation *interp);
double lp_rubber_band(double overscroll, double dimension, double factor);
int32_t lp_project_detent(double pos, double velocity, const double *detents, uint32_t count, double decel_sec);

/* Bindings & compositor visual state evaluation */
bool lp_binding_add(LpMotionEngine *engine, uint32_t surface_id, uint32_t shared_value_id,
                    LpVisualProp prop, const LpInterpolation *opt_interp);
void lp_binding_clear_surface(LpMotionEngine *engine, uint32_t surface_id);
void lp_motion_eval_visual(const LpMotionEngine *engine, uint32_t surface_id, LpMotionVisualState *out);

/* Gesture registration & pointer input */
bool lp_gesture_register(LpMotionEngine *engine, LpGestureConfig cfg);
bool lp_gesture_unregister(LpMotionEngine *engine, uint32_t gesture_id);
bool lp_gesture_feed(LpMotionEngine *engine, uint32_t gesture_id, LpPointerSample sample);

/* Frame tick (returns true if any animation or long-press timer is still active) */
bool lp_motion_tick(LpMotionEngine *engine, double dt_sec, double now_ms);
bool lp_motion_has_active_animations(const LpMotionEngine *engine);

/* Discrete event queue */
uint32_t lp_motion_event_count(const LpMotionEngine *engine);
bool     lp_motion_pop_event(LpMotionEngine *engine, LpDiscreteEvent *out);

#ifdef __cplusplus
}
#endif

#endif /* LP_GESTURE_SPRING_H */
