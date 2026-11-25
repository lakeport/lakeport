/*
 * Lakeport Desktop (Linux C11) — PangoCairo Text Measurement, Styled DOM, and Flex/Grid Layout
 *
 * Clean-room C11 implementation of:
 *   - PangoCairo text measurement with Fontconfig custom font loading (FcConfigAppFontAddFile)
 *     and W3C CSS Inline 3 §3.2 half-leading
 *   - Synthetic :root, ::before, and ::after pseudo-element materialization
 *   - W3C CSS Flexbox L1 (row/column/reverse, wrap, §9.7 freeze loop, order, gaps, all 6
 *     justify-content modes, align-items/align-self/align-content, auto margins, min-width: 0)
 *   - W3C CSS Grid L1 (fr, px/rem/%, auto, min/max-content, minmax(), repeat() incl. auto-fill,
 *     grid-column/grid-row lines & spans, grid-auto-flow: row | column)
 *   - Block + inline run flow with margin collapsing, box-sizing, and aspect-ratio
 *   - position: relative | absolute | fixed inset pinning & z-index paint/hit-test order
 */
#ifndef LAKEPORT_LAYOUT_NATIVE_H
#define LAKEPORT_LAYOUT_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>


#include "lp2_wire_native.h"
#include "lpcss_native.h"
#include "lp_scroll_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ---- PangoCairo Text Measurer ---------------------------------------------------------------- */
#include "../../lakeport-host/native/native_text.h"

/* ---- Layout Node & Styled Document ----------------------------------------------------------- */
typedef enum {
    LP_LN_BOX    = 0,
    LP_LN_TEXT   = 1,
    LP_LN_BUTTON = 2,
    LP_LN_INPUT  = 3
} LpLayoutNodeKind;

typedef struct LpLayoutNode LpLayoutNode;

typedef struct {
    float w;
    float forced_h;
    float cb_w;
    float cb_h;
    float result_h;
    bool  valid;
} LpSizeCacheSlot;

#define LP_LAYOUT_CACHE_SLOTS 4

/* Final used visual values, resolved once in the owning frame. Paint/hit
 * adapters consume these; they do not run a second motion state machine. */
typedef struct {
    uint32_t mask; /* LpCssTransition atomic property bits */
    float opacity;
    LpColor background_color, color, border_colors[4];
    float tx, ty, sx, sy, deg;
    bool visible;
    LpDisplay display;
    LpBorderStyle border_styles[4];
} LpNativeVisual;

typedef struct {
    LpNativeTypography typography, placeholder_typography;
    bool has_placeholder_typography;
    /* Shared immutable paint/input projection of used overflow. */
    LpOverflow overflow_x, overflow_y;
    bool clip_x, clip_y, user_scroll_x, user_scroll_y;
    float radii[4];
    float transform_origin_x, transform_origin_y, transform_origin_z;
    float perspective_origin_x, perspective_origin_y;
    float box_height, sticky_dx, sticky_dy;
    float text_wrap_width;
    int32_t effective_line_clamp;
} LpNativePaintFacts;

struct LpLayoutNode {
    LpNativePaintFacts paint_facts;
    int64_t           id;             /* >= 0 for real ViewMirror nodes, < 0 for synthetic (:root, ::before, ::after) */
    uint32_t          mirror_id;      /* real ViewMirror serial when id >= 0 */
    LpLayoutNodeKind  kind;
    bool              is_pseudo;
    bool              native_mounted; /* immutable frame's platform mount policy */
    bool              enabled;
    bool              multiline;
    bool              draggable;
    bool              drop_target;
    uint32_t          drag_payload_id;
    uint32_t          drop_zone_id;

    char             *text;           /* raw label / text / input value */
    char             *display_text;   /* text-transform applied */
    char             *placeholder;
    char             *error_text;

    const LpNodeStyle *record;        /* borrowed from ViewMirror node if present */
    const LpStyleQueryNode *query_node; /* borrowed from LpStyledDocument.root_context if present */
    LpComputedStyle    style;
    LpComputedStyle   *placeholder_style; /* separate paint style; never a layout child */
    char             *placeholder_display_text;
    LpComputedStyle   *selection_style;   /* CSS Pseudo-Elements 4 ::selection highlight paint style */
    int32_t            selection_start;   /* active UTF-8 byte range start in display_text */
    int32_t            selection_end;     /* active UTF-8 byte range end (> start when selected) */

    LpLayoutNode      *parent;
    LpLayoutNode      *dom_parent;
    LpLayoutNode     **children;
    size_t             child_count;
    size_t             child_cap;

    /* Paint/Hit-test hierarchy (post position & z-index pass) */
    LpLayoutNode      *host_parent;
    LpLayoutNode     **host_children;
    size_t             host_child_count;
    size_t             host_child_cap;
    bool               in_fixed_layer;

    /* Computed geometry (CSS px, border-box) */
    int32_t            tree_order;
    bool               laid_out;
    float              x;             /* relative to host_parent border-box */
    float              y;
    float              abs_x;         /* viewport / document coordinates */
    float              abs_y;
    float              width;
    float              height;
    float              error_height;
    float              pad_top;       /* border_top + padding_top */
    float              pad_right;
    float              pad_bottom;
    float              pad_left;      /* border_left + padding_left */
    float              text_wrap_width;
    int32_t            effective_line_clamp;

    /* CSS Overflow viewport propagation changes used values only. The
     * cascade remains immutable and continues to expose computed values. */
    bool               overflow_override;
    LpOverflow         used_overflow_x, used_overflow_y;
    bool               scroll_x;
    bool               scroll_y;
    float              scroll_width;
    float              scroll_height;
    float              scroll_offset_x;
    float              scroll_offset_y;
    float              scrollbar_gutter_left;
    float              scrollbar_gutter_right;
    float              scrollbar_gutter_bottom;

    /* Intrinsic & probe caches */
    float              min_content_cache;
    float              min_content_own_cache;
    float              max_content_cache;
    LpSizeCacheSlot    cache[LP_LAYOUT_CACHE_SLOTS];
    uint8_t            cache_cursor;

    /* data-lp-svg vector container / shape children (shapes take no part in box layout) */
    bool               svg_container;
    bool               svg_shape;
    float              svg_viewbox[4];

    /* CSS Lists 3 & CSS Tables 3 / CSS 2.2 §17 layout metadata */
    bool               is_list_marker;
    bool               list_marker_outside;
    bool               marker_explicit_content;
    bool               is_table_overlay;
    bool               suppress_borders;
    bool               suppress_background;
    bool               has_collapsed_insets;
    float              collapsed_inset[4]; /* top, right, bottom, left effective border inset */
    int32_t            list_item_ordinal;

    /* CSS Pseudo-Elements Level 4 (M8f: ::first-line, ::first-letter, ::backdrop) */
    LpComputedStyle   *first_line_style;   /* non-NULL when block container matches ::first-line */
    bool               is_backdrop;        /* synthesized ::backdrop top-layer box */
    bool               is_top_layer;       /* originating element promoted to top layer */
    bool               is_first_letter;    /* synthesized ::first-letter box/text */
    bool               pseudo4_lines_split;/* guard: first-line/float-wrap split materialized */

    /* CSS Multi-column Layout Level 1 column rule rects (border-box relative, owned by node) */
    LpColumnRuleRect  *col_rules;
    size_t             col_rule_count;

    /* CSS Ruby Layout Level 1 (M9d) construction metadata */
    float              ruby_over_extra;
    float              ruby_under_extra;
    float              ruby_overhang_start;
    float              ruby_overhang_end;
    float              ruby_base_baseline;
    bool               has_ruby_metrics;
    bool               has_ruby_base_ws;
    float              ruby_base_ws;

    /* Live @keyframes override for opacity / transform / background-color (host frame clock) */
    bool               anim_live;
    LpAnimSample       anim;
    LpNativeVisual     visual;
};

static inline LpOverflow lp_layout_used_overflow_x(const LpLayoutNode *node) {
    LpOverflow ox = node->overflow_override ? node->used_overflow_x : node->style.overflow_x;
    if (ox == LP_OVERFLOW_VISIBLE && (lp_style_effective_contain(&node->style) & LP_CONTAIN_PAINT) != 0) {
        return LP_OVERFLOW_CLIP;
    }
    return ox;
}
static inline LpOverflow lp_layout_used_overflow_y(const LpLayoutNode *node) {
    LpOverflow oy = node->overflow_override ? node->used_overflow_y : node->style.overflow_y;
    if (oy == LP_OVERFLOW_VISIBLE && (lp_style_effective_contain(&node->style) & LP_CONTAIN_PAINT) != 0) {
        return LP_OVERFLOW_CLIP;
    }
    return oy;
}
static inline LpDisplay lp_layout_used_display(const LpLayoutNode *node) {
    return (node->visual.mask & LP_CSS_TRANSITION_DISPLAY) ? node->visual.display : node->style.display;
}
static inline bool lp_layout_used_visible(const LpLayoutNode *node) {
    return (node->visual.mask & LP_CSS_TRANSITION_VISIBILITY) ? node->visual.visible : node->style.visible;
}

static inline void lp_layout_node_viewport_origin(const LpLayoutNode *n,
                                                  double *out_vp_x, double *out_vp_y,
                                                  double *out_vp_w, double *out_vp_h) {
    double sx = 0.0, sy = 0.0;
    double vw = 0.0, vh = 0.0;
    if (n) {
        sx = (double)n->abs_x;
        sy = (double)n->abs_y;
        const LpLayoutNode *cur = n;
        while (cur) {
            if (cur->host_parent == NULL) {
                vw = (double)cur->width;
                vh = (double)cur->height;
                break;
            }
            if (cur->in_fixed_layer) {
                const LpLayoutNode *r = cur->host_parent;
                while (r && r->host_parent) r = r->host_parent;
                if (r) { vw = (double)r->width; vh = (double)r->height; }
                break;
            }
            sx -= (double)cur->host_parent->scroll_offset_x;
            sy -= (double)cur->host_parent->scroll_offset_y;
            cur = cur->host_parent;
        }
    }
    if (out_vp_x) *out_vp_x = -sx;
    if (out_vp_y) *out_vp_y = -sy;
    if (out_vp_w) *out_vp_w = vw;
    if (out_vp_h) *out_vp_h = vh;
}

typedef struct LpScrollState {
    int64_t node_id;
    float   scroll_x;
    float   scroll_y;
} LpScrollState;

typedef struct LpSelectionRange {
    int64_t node_id;
    int32_t start; /* UTF-8 byte offset start (>= 0) */
    int32_t end;   /* UTF-8 byte offset end (< 0 selects full display_text) */
} LpSelectionRange;

typedef struct LpInteractionState {
    int64_t hover_id;      /* -1 if none */
    int64_t active_id;     /* -1 if none */
    int64_t focus_id;      /* -1 if none */
    int64_t dragging_id;   /* -1 if none */
    int64_t drop_over_id;  /* -1 if none */
    const int64_t *checked_ids; /* optional borrowed list of checked node ids */
    size_t         checked_count;
    uint8_t        root_directionality; /* LP_DIR_INHERIT (default ltr), LP_DIR_LTR, or LP_DIR_RTL */
} LpInteractionState;

typedef struct LpStyledDocument {
    LpLayoutNode  *root;         /* viewport/document; HTML/body/mount are distinct children */
    struct LpRootQueryContext *root_context; /* owned selector graph and template contexts */
    LpLayoutNode **all_nodes;    /* flat arena list for fast lookup/cleanup */
    size_t         node_count;
    size_t         node_cap;

    LpLayoutNode **fixed_layer;  /* z-sorted position: fixed nodes */
    size_t         fixed_count;
    size_t         fixed_cap;

    /* Persistent scroll offsets across relayouts */
    LpScrollState *scrolls;
    size_t         scroll_count;
    size_t         scroll_cap;

    /* Persistent text selection ranges across relayouts */
    LpSelectionRange *selections;
    size_t            selection_count;
    size_t            selection_cap;

    char          *current_url;   /* mounted element's typed router URL */
    char          *current_title; /* mounted element's typed router title (optional) */
    bool           can_go_back;   /* mounted element's typed router history state */
} LpStyledDocument;

void lp_styled_doc_init(LpStyledDocument *doc);
void lp_styled_doc_free(LpStyledDocument *doc);

enum {
    LP_OVR_DISPLAY    = 1u << 0,
    LP_OVR_WIDTH      = 1u << 1,
    LP_OVR_HEIGHT     = 1u << 2,
    LP_OVR_MIN_WIDTH  = 1u << 3,
    LP_OVR_MIN_HEIGHT = 1u << 4,
    LP_OVR_MAX_WIDTH  = 1u << 5,
    LP_OVR_MAX_HEIGHT = 1u << 6,
    LP_OVR_FLEX_BASIS = 1u << 7
};

typedef struct LpDisplayOverride {
    int64_t     node_id;
    LpDisplay   display;
    uint32_t    mask; /* 0 = legacy display-only override; otherwise LP_OVR_* bitmask */
    LpCssLength width;
    LpCssLength height;
    LpCssLength min_width;
    LpCssLength min_height;
    LpCssLength max_width;
    LpCssLength max_height;
    LpCssLength flex_basis;
} LpDisplayOverride;

typedef struct LpViewTransitionBuildState {
    bool               active;
    const char *const *types;
    uint8_t            type_count;
} LpViewTransitionBuildState;

/* Empty initialized candidate required. Failure leaves it empty; READY owns
 * the complete tree and a copied scroll snapshot. Inputs remain borrowed. */
LpNativeStatus lp_styled_doc_build_checked(LpStyledDocument *, const LpViewMirror *,
 const LpCssStylesheet *, LpTextMeasurer *, LpViewport, const LpInteractionState *,
 const LpScrollState *, size_t, const LpCssDiagnosticOptions *, bool,
 LpNativeFrameReport *, LpNativeError *);

LpNativeStatus lp_styled_doc_build_checked_with_overrides(LpStyledDocument *, const LpViewMirror *,
 const LpCssStylesheet *, LpTextMeasurer *, LpViewport, const LpInteractionState *,
 const LpScrollState *, size_t, const LpDisplayOverride *, size_t,
 const LpCssDiagnosticOptions *, bool, LpNativeFrameReport *, LpNativeError *);

LpNativeStatus lp_styled_doc_build_checked_ex(LpStyledDocument *, const LpViewMirror *,
 const LpCssStylesheet *, LpTextMeasurer *, LpViewport, const LpInteractionState *,
 const LpScrollState *, size_t, const LpDisplayOverride *, size_t,
 const LpViewTransitionBuildState *,
 const LpCssDiagnosticOptions *, bool, LpNativeFrameReport *, LpNativeError *);

const LpStyleQueryNode *lp_styled_doc_html_query_node(const LpStyledDocument *doc);
void lp_styled_doc_clear_html_vt_types(LpStyledDocument *doc);
LpLayoutNode *lp_styled_doc_alloc_synthetic_node(LpStyledDocument *doc, int64_t id);
bool lp_styled_doc_add_host_child(LpStyledDocument *doc, LpLayoutNode *parent, LpLayoutNode *child);
bool lp_styled_doc_add_fixed_node(LpStyledDocument *doc, LpLayoutNode *node);
LpLayoutNode *lp_styled_doc_clone_snapshot_subtree(LpStyledDocument *dst_doc,
                                                   const LpLayoutNode *src,
                                                   int64_t *next_id,
                                                   bool exclude_nested_vt_named);

/* Builds styled tree from ViewMirror + LpCssStylesheet and performs full layout at viewport size */
void lp_styled_doc_build_and_layout(LpStyledDocument *doc,
                                    const LpViewMirror *mirror,
                                    const LpCssStylesheet *sheet,
                                    LpTextMeasurer *measurer,
                                    LpViewport vp,
                                    const LpInteractionState *inter);

LpLayoutNode *lp_styled_doc_find_by_id(const LpStyledDocument *doc, int64_t id);

/* Hit-tests viewport point (vx, vy) in reverse z-paint order, accounting for scroll offsets & transforms */
LpLayoutNode *lp_styled_doc_hit_test(const LpStyledDocument *doc, float vx, float vy, bool interactive_only);
LpLayoutNode *lp_styled_doc_hit_drop_zone(const LpStyledDocument *doc, float vx, float vy);
LpLayoutNode *lp_styled_doc_hit_scroll_container(const LpStyledDocument *doc, float vx, float vy);
void          lp_styled_doc_set_scroll(LpStyledDocument *doc, int64_t node_id, float sx, float sy);
void          lp_styled_doc_set_selection(LpStyledDocument *doc, int64_t node_id, int32_t start, int32_t end);
void          lp_styled_doc_clear_selections(LpStyledDocument *doc);

/* Input placeholder paint inputs. Empty actual value controls visibility; body state is untouched. */
const char *lp_layout_placeholder_text(const LpLayoutNode *node);
const LpComputedStyle *lp_layout_placeholder_style(const LpLayoutNode *node);
LpColor lp_layout_placeholder_color(const LpLayoutNode *node);
LpColor lp_layout_placeholder_bg_color(const LpLayoutNode *node);
bool lp_layout_is_file_input(const LpLayoutNode *node);

/* CSS Pseudo-Elements 4 ::selection paint inputs. Returns true if selection highlight is customized
 * or active, writing resolved background and foreground colors. */
const LpComputedStyle *lp_layout_selection_style(const LpLayoutNode *node);
bool lp_layout_selection_colors(const LpLayoutNode *node, LpColor *out_bg, LpColor *out_fg);

/* position: sticky paint-time offset (relative to the in-flow position) from the current scroll
 * offsets of the nearest scrolling ancestor. Returns false (0, 0) for non-sticky nodes. Never
 * changes layout of the node or its siblings. */
bool          lp_styled_doc_sticky_offset(const LpLayoutNode *n, float *out_dx, float *out_dy);

/* Viewport culling for scroll containers with > LP_CULL_MIN_CHILDREN host children: writes the
 * indices (into n->host_children) that intersect the visible rect +/- one viewport overscan.
 * Containers at or below the threshold return every index. Layout is unaffected. Returns count. */
size_t        lp_styled_doc_cull_children(const LpLayoutNode *n, size_t *out_idx, size_t cap);

/* Painted viewport-space origin of a node's border box (scroll offsets + sticky; ignores transforms) */
void          lp_styled_doc_viewport_origin(const LpLayoutNode *n, float *out_x, float *out_y);

/* CSS Transforms 1 transform-box reference box (origin + size in border-box coordinates). */
void          lp_layout_transform_ref_box(const LpLayoutNode *n,
                                          float *out_x, float *out_y,
                                          float *out_w, float *out_h);

/* CSS Masking 1 clip-path box metrics in border-box coordinates. If radii_opt is NULL,
 * resolves n->style.radii against min(width, box_h). */
void          lp_layout_clip_metrics(const LpLayoutNode *n,
                                     float box_h,
                                     const float radii_opt[4],
                                     LpClipMetrics *out);

/* M8q: CSS Motion Path Level 1 — idempotently composes individual_transform +
 * conjugated offset-* matrix + transform_list into n->style.transform. */
void          lp_layout_bake_motion_path_node(LpLayoutNode *n, float vp_w, float vp_h);

/* CSS Scrollbars 1 & Overflow 4 scrollbar geometry in node-local border-box coordinates. */
bool          lp_layout_scrollbar_geometry(const LpLayoutNode *n, LpScrollbarGeom *out);

/* CSS Scroll Snap 1: resolves snapped (out_x, out_y) for scroll container n given
 * current scroll offset and intended target offset. Returns true if either axis snapped. */
bool          lp_scroll_snap_resolve(const LpLayoutNode *container,
                                     float current_x, float current_y,
                                     float target_x, float target_y,
                                     float *out_x, float *out_y);

/* CSS Overscroll Behavior 1 + Scroll Snap 1: applies wheel/scroll delta (dx, dy) at viewport
 * coordinates (vx, vy), chaining across ancestor scroll containers only when overscroll-behavior
 * permits (auto) and stopping at contain/none. Returns the scroll container that moved (or NULL). */
const LpLayoutNode *lp_scroll_chain_step(const LpStyledDocument *doc,
                                         float vx, float vy,
                                         float dx, float dy,
                                         float *out_nx, float *out_ny);

/* Incremental scroll-only update on an exclusively owned LpStyledDocument.
 * Copies the scroll snapshot, clamps/snaps scroll_offset_{x,y} using the exact
 * same rules as compute_scroll_bounds, and refreshes sticky paint_facts. */
LpNativeStatus lp_styled_doc_update_scrolls_inplace(LpStyledDocument *doc,
                                                    const LpScrollState *scrolls,
                                                    size_t scroll_count,
                                                    LpLayoutNode *const *scroll_nodes,
                                                    size_t scroll_node_count,
                                                    LpLayoutNode *const *sticky_nodes,
                                                    size_t sticky_node_count,
                                                    bool use_node_lists);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LAYOUT_NATIVE_H */
