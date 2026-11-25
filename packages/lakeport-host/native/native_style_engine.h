#ifndef LAKEPORT_NATIVE_ENGINE_CONTRACT_H
#define LAKEPORT_NATIVE_ENGINE_CONTRACT_H
/* Owning native frames. Construction requires checked CSS/layout/measurement;
 * failures preserve the previously published frame. */
#include "../../lakeport-desktop/linux/lpcss_native.h"
#ifdef __cplusplus
extern "C" {
#endif
typedef struct LpNativeEngine LpNativeEngine;
typedef struct LpNativeFrame LpNativeFrame;
typedef struct LpNativeStylesheet LpNativeStylesheet;
typedef struct LpInteractionState LpInteractionState;
typedef struct LpScrollState LpScrollState;
typedef struct LpSelectionRange LpSelectionRange;
typedef struct LpLayoutNode LpLayoutNode;
typedef struct LpStyledDocument LpStyledDocument;
typedef enum {
    LP_NATIVE_READY=0, LP_NATIVE_INVALID_INPUT, LP_NATIVE_SNAPSHOT_CLONE_FAILED,
    LP_NATIVE_RESOURCE_FAILURE, LP_NATIVE_UNSUPPORTED_NUL,
    LP_NATIVE_MEASUREMENT_FAILED, LP_NATIVE_INVALID_METRICS,
    LP_NATIVE_CSS_AUDIT_INCOMPLETE, LP_NATIVE_CSS_POLICY_REJECTED
} LpNativeStatus;
typedef struct {
    LpNativeStatus status;
    int64_t node_id; /* -1 when no real node applies */
    char message[192]; /* diagnostic text, not a machine-parsed schema */
} LpNativeError;
typedef struct {
    const LpComputedStyle *style; /* borrowed, candidate-owned */
    float font_css_px; /* shared C has already applied font_scale once */
    LpViewport viewport;
} LpNativeFontRequest;
typedef struct {
    float ascent_css_px, descent_css_px;
    float normal_line_height_css_px; /* optional (>0): CSS Fonts 4 metric-overridden normal line-height */
} LpNativeFontMetrics;
typedef struct {
    LpElementString text; /* exact borrowed UTF-8 span */
    const LpComputedStyle *style;
    float font_css_px,line_height_css_px,half_leading_css_px;
    float max_width_css_px; /* +INFINITY means unbounded */
    int32_t max_lines; /* 0 means no explicit limit */
    LpViewport viewport;
} LpNativeTextRequest;
typedef struct {
    float logical_width_css_px,logical_height_css_px,last_line_width_css_px;
    int32_t lines;
} LpNativeShapedText;
typedef struct {
    void *context;
    /* Lifetime hooks may run on a frame reader's thread. Implement thread-safe
     * counts, and marshal platform-affine final cleanup when required. */
    bool (*retain_context)(void *); /* false leaves ownership unchanged */
    void (*release_context)(void *);
    LpNativeStatus (*font_metrics)(void *,const LpNativeFontRequest *,LpNativeFontMetrics *,LpNativeError *);
    LpNativeStatus (*measure_text)(void *,const LpNativeTextRequest *,LpNativeShapedText *,LpNativeError *);
    uint64_t font_environment_id; /* immutable configured/resolved font environment */
} LpNativeHostCallbacks;
typedef enum { LP_NATIVE_MOTION_LIVE=0, LP_NATIVE_MOTION_AT_REST=1 } LpNativeMotionPolicy;
typedef enum {
    LP_VT_REQUEST_NONE  = 0,
    LP_VT_REQUEST_START = 1,
    LP_VT_REQUEST_SKIP  = 2
} LpViewTransitionAction;
typedef struct {
    LpViewTransitionAction action;
    const char *const     *types;       /* optional active view transition types (borrowed for build call) */
    uint8_t                type_count;
} LpViewTransitionRequest;
typedef struct {
    LpEpoch host_epoch; /* separates animation/lifetime state across remount owners */
    const LpViewMirror *mirror; /* canonical stable borrowed input, cloned by build */
    LpNativeStylesheet *stylesheet; /* retained by successful candidate */
    LpViewport viewport;
    const LpInteractionState *interaction;
    const LpScrollState *scrolls;
    size_t scroll_count;
    /* Native nodes whose platform content is available for this frame. Their
     * fallback participates in intrinsic sizing, then is excluded from paint
     * and hit testing before publication. Unknown/duplicate/non-native IDs
     * refuse construction. The IDs borrow for this call only. */
    const uint32_t *native_mounts;
    size_t native_mount_count;
    double sample_time_ms;
    LpNativeMotionPolicy motion_policy; /* explicit, shared across native hosts */
    bool reject_unresolved_css; /* resource/input/measurement failures always reject */
    LpCssDiagnosticOptions diagnostics; /* callbacks/strings borrow for build only */
    const LpSelectionRange *selections;
    size_t selection_count;
    const LpViewTransitionRequest *view_transition; /* optional; NULL == LP_VT_REQUEST_NONE */
} LpNativeFrameRequest;
typedef struct {
    size_t diagnostic_count,unresolved_css_count;
    /* Counts are observations, never a complete CSS conformance claim. */
} LpNativeFrameReport;
/* Initialized NULL or owned output required. Failure preserves prior output.
 * Success replaces/releases prior owned output after candidate is complete. */
LpNativeStatus lp_native_engine_create(const LpNativeHostCallbacks *,LpNativeEngine **inout,LpNativeError *);
bool lp_native_engine_retain(LpNativeEngine *);
void lp_native_engine_release(LpNativeEngine *);
LpNativeStatus lp_native_stylesheet_parse(const uint8_t *,size_t,LpNativeStylesheet **inout,LpNativeError *);
bool lp_native_stylesheet_retain(LpNativeStylesheet *);
void lp_native_stylesheet_release(LpNativeStylesheet *);
const LpCssStylesheet *lp_native_stylesheet_css(const LpNativeStylesheet *);
uint32_t lp_native_stylesheet_font_face_count(const LpNativeStylesheet *);
const LpCssFontFace *lp_native_stylesheet_font_face_at(const LpNativeStylesheet *,uint32_t);
LpNativeStatus lp_native_frame_build(LpNativeEngine *,const LpNativeFrameRequest *,LpNativeFrame **inout,LpNativeFrameReport *,LpNativeError *);
/* Reader handoff: sender retains while it owns a live reference, then hands
 * that reference through host synchronization. A reader must never attempt
 * retain through a raw pointer racing the final release. Atomic refcounts do
 * not synchronize publication of the host frame slot. Build/measurement stay
 * serialized on the owning thread; platform paint thread rules still apply.
 * All queried pointers borrow for the duration of the held frame reference. */
/* Retain returns false without incrementing at reference-count exhaustion. */
bool lp_native_frame_retain(LpNativeFrame *);
void lp_native_frame_release(LpNativeFrame *);
/* Read-only canvas background projection. Pointers borrow this pinned frame;
 * no allocation, mutation or retain is performed. Keep the frame retained while
 * using the view. Invalid input/incomplete root context preserves *inout.
 * background_color includes the authoritative sampled animation/transition.
 * Opacity/transform of the source element do not transform the canvas. */
typedef struct {
    const LpLayoutNode *source;
    const LpLayoutNode *positioning_box; /* HTML, including BODY propagation */
    LpColor background_color;
    bool suppress_html_background, suppress_body_background;
} LpNativeCanvasView;
LpNativeStatus lp_native_frame_canvas(const LpNativeFrame *, LpNativeCanvasView *inout);
const LpLayoutNode *lp_native_frame_root(const LpNativeFrame *);
/* The document and all reachable nodes are immutable borrowed frame views. */
const LpStyledDocument *lp_native_frame_document(const LpNativeFrame *);
const LpLayoutNode *lp_native_frame_find(const LpNativeFrame *,int64_t);
const LpLayoutNode *lp_native_frame_hit_test(const LpNativeFrame *,float,float,bool);
const LpViewMirror *lp_native_frame_mirror(const LpNativeFrame *);
uint32_t lp_native_frame_generation(const LpNativeFrame *);
bool lp_native_frame_epoch(const LpNativeFrame *,LpEpoch *out);
const LpScrollState *lp_native_frame_scrolls(const LpNativeFrame *,size_t *count);
bool lp_native_frame_animations_running(const LpNativeFrame *);
bool lp_native_frame_view_transition_active(const LpNativeFrame *);
bool lp_native_frame_view_transition_skipped(const LpNativeFrame *);

typedef struct {
    uint64_t frames_total;
    uint64_t fast_path_hits;
    uint64_t full_rebuilds;
    uint64_t clone_ns;
    uint64_t style_layout_ns;
    uint64_t scroll_only_hits;
    uint64_t hover_state_hits;
    uint64_t noop_hits;
} LpNativeFrameStats;

void lp_native_engine_stats(const LpNativeEngine *engine, LpNativeFrameStats *out);
void lp_native_engine_stats_reset(LpNativeEngine *engine);
void lp_native_engine_set_fast_path(LpNativeEngine *engine, bool enabled);
bool lp_native_engine_fast_path_enabled(const LpNativeEngine *engine);
#ifdef __cplusplus
}
#endif
#endif
