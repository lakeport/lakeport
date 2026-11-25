/*
 * Lakeport Desktop (Linux C11) — PangoCairo Text Measurement, Styled DOM, and Flex/Grid Layout
 */
#if !defined(__APPLE__) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include "layout_native.h"
#include "lp_pseudo4_native.h"

#include <ctype.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <limits.h>
#include "../../lakeport-host/native/native_text_internal.h"

/* ==============================================================================================
 * 1. PangoCairo Text Measurer + Fontconfig Custom Fonts
 * ============================================================================================== */

/* Build-local unwind ledger. Every owned layout allocation is recorded before use;
 * temporary arrays are removed on free. No allocator state is shared by builds.
 * OOM and validation failures set bc->status and propagate via checked returns. */
typedef struct BuildAllocation { void *ptr; struct BuildAllocation *next; } BuildAllocation;
/* Container query sizes by mirror id from the previous layout pass. Owned by
 * the pass driver with plain malloc, never by a build ledger. */
typedef struct {
    int64_t id;
    float w, h;
    bool scroll_state_known;
    uint8_t stuck_edges;
    uint8_t scrollable_edges;
    uint8_t snapped_axes;
} ContainerSize;
typedef struct { ContainerSize *items; size_t count, cap; } ContainerSizes;
typedef struct SavedSizeOverride {
    LpLayoutNode *node;
    uint32_t      mask;
    LpCssLength   width;
    LpCssLength   height;
    LpCssLength   min_width;
    LpCssLength   min_height;
    LpCssLength   max_width;
    LpCssLength   max_height;
    LpCssLength   flex_basis;
} SavedSizeOverride;

typedef struct {
    BuildAllocation *allocations;
    LpNativeStatus status;
    LpComputedStyle scratch;
    const LpCssDiagnosticOptions *diagnostics;
    LpNativeFrameReport *report;
    bool checked, reject;
    size_t allocation_count, fail_at;
    int64_t node_id;
    const ContainerSizes *cq_in;
    ContainerSizes *cq_out;
    bool cq_unstable;
    LpTextMeasurer *tm;
    LpCounterState counters;
    LpCounterStyleRegistry counter_styles;
    const LpDisplayOverride *display_overrides;
    size_t display_override_count;
    const LpViewTransitionBuildState *vt_state;
    SavedSizeOverride *saved_size_overrides;
    size_t saved_size_override_count;
} BuildControl;

#define LP_BC_FAILED(bc) ((bc)->status != LP_NATIVE_READY)
#define LP_BC_CHECK(bc, ret) do { if ((bc)->status != LP_NATIVE_READY) return (ret); } while (0)
#define LP_BC_CHECK_VOID(bc) do { if ((bc)->status != LP_NATIVE_READY) return; } while (0)

static void *build_calloc(BuildControl *bc, size_t n, size_t size);

static void apply_display_override(BuildControl *bc, LpLayoutNode *ln) {
    if (!bc || LP_BC_FAILED(bc) || !bc->display_overrides || !ln) return;
    for (size_t i = 0; i < bc->display_override_count; i++) {
        const LpDisplayOverride *ov = &bc->display_overrides[i];
        if (ov->node_id == ln->id) {
            uint32_t mask = ov->mask ? ov->mask : LP_OVR_DISPLAY;
            if (mask & LP_OVR_DISPLAY) {
                if (ov->display != ln->style.display) {
                    ln->visual.display = ln->style.display;
                    ln->visual.mask |= LP_CSS_TRANSITION_DISPLAY;
                    ln->style.display = ov->display;
                }
            }
            uint32_t smask = mask & ~LP_OVR_DISPLAY;
            if (smask) {
                if (!bc->saved_size_overrides) {
                    bc->saved_size_overrides = build_calloc(bc, bc->display_override_count, sizeof(SavedSizeOverride));
                    if (!bc->saved_size_overrides) return;
                }
                if (bc->saved_size_override_count < bc->display_override_count) {
                    SavedSizeOverride *sv = &bc->saved_size_overrides[bc->saved_size_override_count++];
                    sv->node = ln;
                    sv->mask = smask;
                    sv->width = ln->style.width;
                    sv->height = ln->style.height;
                    sv->min_width = ln->style.min_width;
                    sv->min_height = ln->style.min_height;
                    sv->max_width = ln->style.max_width;
                    sv->max_height = ln->style.max_height;
                    sv->flex_basis = ln->style.flex_basis;
                }
                if (smask & LP_OVR_WIDTH)      ln->style.width = ov->width;
                if (smask & LP_OVR_HEIGHT)     ln->style.height = ov->height;
                if (smask & LP_OVR_MIN_WIDTH)  ln->style.min_width = ov->min_width;
                if (smask & LP_OVR_MIN_HEIGHT) ln->style.min_height = ov->min_height;
                if (smask & LP_OVR_MAX_WIDTH)  ln->style.max_width = ov->max_width;
                if (smask & LP_OVR_MAX_HEIGHT) ln->style.max_height = ov->max_height;
                if (smask & LP_OVR_FLEX_BASIS) ln->style.flex_basis = ov->flex_basis;
            }
            return;
        }
    }
}
static void build_fail(BuildControl *bc, LpNativeStatus status) {
    if (bc->status == LP_NATIVE_READY) bc->status = status;
}
static bool build_tick(BuildControl *bc) {
    if (bc->status != LP_NATIVE_READY) return false;
    if (++bc->allocation_count == bc->fail_at) {
        build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        return false;
    }
    return true;
}
static void *build_adopt(BuildControl *bc, void *p) {
    if (bc->status != LP_NATIVE_READY) { free(p); return NULL; }
    if (!p) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    BuildAllocation *a = malloc(sizeof(*a));
    if (!a) { free(p); build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    *a = (BuildAllocation){p, bc->allocations}; bc->allocations = a;
    return p;
}
static size_t build_product(BuildControl *bc, size_t a, size_t b) {
    if (bc->status != LP_NATIVE_READY) return 0;
    if (b && a > SIZE_MAX / b) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return 0; }
    return a * b;
}
static size_t build_sum(BuildControl *bc, size_t a, size_t b) {
    if (bc->status != LP_NATIVE_READY) return 0;
    if (a > SIZE_MAX - b) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return 0; }
    return a + b;
}
static void *build_malloc(BuildControl *bc, size_t n) {
    if (!build_tick(bc)) return NULL;
    return build_adopt(bc, malloc(n ? n : 1));
}
static void *build_calloc(BuildControl *bc, size_t n, size_t size) {
    if (bc->status != LP_NATIVE_READY) return NULL;
    if (size && n > SIZE_MAX / size) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    if (!build_tick(bc)) return NULL;
    return build_adopt(bc, calloc(n ? n : 1, size ? size : 1));
}
static void build_free(BuildControl *bc, void *p) {
    if (!p) return;
    BuildAllocation **a = &bc->allocations;
    while (*a && (*a)->ptr != p) a = &(*a)->next;
    if (*a) { BuildAllocation *old = *a; *a = old->next; free(old); }
    free(p);
}
static void *build_realloc(BuildControl *bc, void *p, size_t n) {
    if (bc->status != LP_NATIVE_READY) return NULL;
    if (!p) return build_malloc(bc, n);
    BuildAllocation *a = bc->allocations;
    while (a && a->ptr != p) a = a->next;
    if (!a) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    if (!build_tick(bc)) return NULL;
    void *q = realloc(p, n ? n : 1);
    if (!q) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    a->ptr = q; return q;
}
static char *build_strdup(BuildControl *bc, const char *s) {
    if (bc->status != LP_NATIVE_READY) return NULL;
    size_t n = strlen(s); if (n == SIZE_MAX) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return NULL; }
    char *p = build_malloc(bc, n + 1);
    if (!p) return NULL;
    memcpy(p, s, n + 1); return p;
}
static char *build_transform(BuildControl *bc, const char *s, uint8_t transform) {
    if (!build_tick(bc)) return NULL;
    return build_adopt(bc, lpcss_apply_text_transform(s, transform));
}
static void build_diagnostic(const LpCssDiagnostic *d, void *context) {
    BuildControl *bc = context;
    if (bc->report) {
        bc->report->diagnostic_count++;
        if (d->code != LP_CSS_DIAG_RETAINED) bc->report->unresolved_css_count++;
    }
    if (d->code == LP_CSS_DIAG_RESOURCE_FAILURE) bc->status = LP_NATIVE_RESOURCE_FAILURE;
    else if (bc->reject && d->code != LP_CSS_DIAG_RETAINED && bc->status == LP_NATIVE_READY)
        bc->status = LP_NATIVE_CSS_POLICY_REJECTED;
    if (bc->diagnostics && bc->diagnostics->sink) bc->diagnostics->sink(d, bc->diagnostics->context);
}
static float layout_measure_ch(void *ctx, const LpComputedStyle *font_style) {
    return lp_measurer_measure_ch((LpTextMeasurer *)ctx, font_style);
}
static void build_cascade(BuildControl *bc, const LpCssStylesheet *s, const LpStyleQueryNode *n,
 const LpComputedStyle *parent, LpViewport vp, LpComputedStyle *out) {
    if (bc->status != LP_NATIVE_READY) return;
    if (!bc->checked) { lpcss_cascade_compute(s, n, parent, vp, out); return; }
    LpCssDiagnosticOptions opts = {build_diagnostic, bc, bc->diagnostics ? bc->diagnostics->target : NULL};
    LpCssComputeStatus status = lpcss_cascade_compute_checked(s, n, parent, vp, out, &opts);
    if (status != LP_CSS_COMPUTE_OK) {
        build_fail(bc, status == LP_CSS_COMPUTE_RESOURCE_AUDIT_INCOMPLETE ?
            LP_NATIVE_CSS_AUDIT_INCOMPLETE : status == LP_CSS_COMPUTE_INVALID_INPUT ?
            LP_NATIVE_INVALID_INPUT : LP_NATIVE_RESOURCE_FAILURE);
        return;
    }
    if (bc->status != LP_NATIVE_READY) return;
    const int32_t grid_values[] = {out->grid_col_start, out->grid_col_end, out->grid_col_span,
      out->grid_row_start, out->grid_row_end, out->grid_row_span};
    for (size_t i = 0; i < sizeof(grid_values) / sizeof(*grid_values); i++)
        if (grid_values[i] > INT_MAX / 4096 || grid_values[i] < -INT_MAX / 4096) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
    for (size_t i = 0; i < out->grid_area_count; i++) {
        const LpGridArea *a = &out->grid_areas[i];
        if (a->r1 < 1 || a->c1 < 1 || a->r2 > INT_MAX / 4096 || a->c2 > INT_MAX / 4096 ||
           a->r2 < a->r1 || a->c2 < a->c1) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
    }
    if (out->grid_cols.count > INT_MAX / 4096 || out->grid_rows.count > INT_MAX / 4096 ||
       out->grid_cols.auto_count > INT_MAX / 4096) {
        build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        return;
    }
}
static void build_measure(BuildControl *bc, LpTextMeasurer *tm, const char *s,
 const LpComputedStyle *style, float w, int32_t lines, LpTextMetrics *out) {
    if (out) memset(out, 0, sizeof(*out));
    if (bc->status != LP_NATIVE_READY) return;
    if (!tm) { build_fail(bc, LP_NATIVE_INVALID_INPUT); return; }
    lp_measurer_measure(tm, s, style, w, lines, out);
    if (tm->failure != LP_NATIVE_READY) build_fail(bc, tm->failure);
}
static float build_min_content(BuildControl *bc, LpTextMeasurer *tm, const char *s, const LpComputedStyle *style) {
    if (bc->status != LP_NATIVE_READY) return 0.0f;
    if (!tm) { build_fail(bc, LP_NATIVE_INVALID_INPUT); return 0.0f; }
    float w = lp_measurer_min_content_width(tm, s, style);
    if (tm->failure != LP_NATIVE_READY) { build_fail(bc, tm->failure); return 0.0f; }
    return w;
}

static char *dup_cstr(BuildControl *bc, const char *s) {
    if (!s) return build_strdup(bc, "");
    return build_strdup(bc, s);
}

/* ==============================================================================================
 * 2. Layout Node Allocation & Helpers
 * ============================================================================================== */

static LpLayoutNode *alloc_layout_node(BuildControl *bc, LpStyledDocument *doc, int64_t id, LpLayoutNodeKind kind) {
    bc->node_id=id;
    LpLayoutNode *n = build_calloc(bc, 1, sizeof(LpLayoutNode));
    if (!n) return NULL;
    n->id = id;
    n->mirror_id = id >= 0 ? (uint32_t)id : 0u;
    n->kind = kind;
    n->enabled = true;
    n->min_content_cache = NAN;
    n->min_content_own_cache = NAN;
    n->max_content_cache = NAN;
    /* checked cascade fills the zero-initialized style */

    if (doc->node_count == doc->node_cap) {
        size_t nc = doc->node_cap ? build_product(bc,doc->node_cap,2) : 64;
        LpLayoutNode **arr = build_realloc(bc, doc->all_nodes, build_product(bc,nc,sizeof(LpLayoutNode *)));
        if (!arr) {
            lp_computed_style_free(&n->style);
            build_free(bc, n);
            return NULL;
        }
        doc->all_nodes = arr;
        doc->node_cap = nc;
    }
    doc->all_nodes[doc->node_count++] = n;
    return n;
}

/* Placeholder is paint-only data on its originating input, never a sibling/layout child. */
const LpComputedStyle *lp_layout_placeholder_style(const LpLayoutNode *node) {
    return node->placeholder_style ? node->placeholder_style : &node->style;
}
const char *lp_layout_placeholder_text(const LpLayoutNode *node) {
    if(!node || node->kind!=LP_LN_INPUT || !node->placeholder || !*node->placeholder ||
       (node->text && *node->text) || !node->style.visible || node->style.display==LP_DISP_NONE ||
       (node->placeholder_style && !node->placeholder_style->visible))return NULL;
    return node->placeholder_display_text ? node->placeholder_display_text : node->placeholder;
}
LpColor lp_layout_placeholder_color(const LpLayoutNode *node) {
    const LpComputedStyle *style=node->placeholder_style;
    LpColor color=style && style->author_color ? style->color : (node->style.color&0x00ffffffu)|0x88000000u;
    float opacity=style ? style->opacity : 1.0f;
    uint32_t alpha=(uint32_t)lroundf(((color>>24)&255u)*fmaxf(0,fminf(1,opacity)));
    return (color&0x00ffffffu)|(alpha<<24);
}
LpColor lp_layout_placeholder_bg_color(const LpLayoutNode *node) {
    const LpComputedStyle *style=node?node->placeholder_style:NULL;
    if(!style||!style->author_bg)return 0x00000000u;
    LpColor bg=style->background_color;
    float opacity=style->opacity;
    uint32_t alpha=(uint32_t)lroundf(((bg>>24)&255u)*fmaxf(0.0f,fminf(1.0f,opacity)));
    return (bg&0x00ffffffu)|(alpha<<24);
}
static bool is_type_attr_key(const char *k) {
    return k && (k[0]=='t'||k[0]=='T') && (k[1]=='y'||k[1]=='Y') &&
           (k[2]=='p'||k[2]=='P') && (k[3]=='e'||k[3]=='E') && k[4]=='\0';
}
static bool is_file_type_str(const char *s) {
    return s && (s[0]=='f'||s[0]=='F') && (s[1]=='i'||s[1]=='I') &&
           (s[2]=='l'||s[2]=='L') && (s[3]=='e'||s[3]=='E') && s[4]=='\0';
}
static bool is_file_input_mirror(const LpMirrorNode *mn) {
    if (!mn || mn->kind != LP_NODE_INPUT) return false;
    if (mn->style) {
        for (size_t i = 0; i < mn->style->attr_count; i++) {
            if (is_type_attr_key(mn->style->attrs[i].key)) {
                return is_file_type_str(mn->style->attrs[i].val);
            }
        }
    }
    if (mn->element) {
        return is_file_type_str(lp_element_attr(mn->element, "type"));
    }
    return false;
}
bool lp_layout_is_file_input(const LpLayoutNode *node) {
    if (!node || node->kind != LP_LN_INPUT) return false;
    if (node->child_count > 0 || node->host_child_count > 0) return true;
    if (node->record) {
        for (size_t i = 0; i < node->record->attr_count; i++) {
            if (is_type_attr_key(node->record->attrs[i].key)) {
                return is_file_type_str(node->record->attrs[i].val);
            }
        }
    }
    return false;
}
static void copy_m9c_font_props(BuildControl *bc,
                                LpComputedStyle *dst,
                                const LpComputedStyle *src) {
    if (!dst || !src) return;
    free(dst->font_variant_alternates);
    dst->font_variant_alternates = NULL;
    if (src->font_variant_alternates) {
        char *dup = strdup(src->font_variant_alternates);
        if (!dup) build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        dst->font_variant_alternates = dup;
    }
    free(dst->font_alt_features);
    dst->font_alt_features = NULL;
    dst->font_alt_feature_count = 0;
    if (src->font_alt_feature_count > 0 && src->font_alt_features) {
        LpFontFeature *dup = (LpFontFeature *)malloc((size_t)src->font_alt_feature_count * sizeof(LpFontFeature));
        if (!dup) build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        memcpy(dup, src->font_alt_features, (size_t)src->font_alt_feature_count * sizeof(LpFontFeature));
        dst->font_alt_features = dup;
        dst->font_alt_feature_count = src->font_alt_feature_count;
    }
    free(dst->font_palette);
    dst->font_palette = NULL;
    if (src->font_palette) {
        char *dup = strdup(src->font_palette);
        if (!dup) build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        dst->font_palette = dup;
    }
    lp_font_palette_spec_free(dst->font_palette_spec);
    dst->font_palette_spec = NULL;
    if (src->font_palette_spec) {
        LpFontPaletteSpec *dup = lp_font_palette_spec_clone(src->font_palette_spec);
        if (!dup) build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        dst->font_palette_spec = dup;
    }
}

/* CSS Pseudo-Elements Level 4 §3.3: ::placeholder only accepts properties applicable to
 * ::first-line plus opacity and caret-color — layout/box/border/margin/padding/transform/filter/
 * clip-path/box-shadow/outline declarations on ::placeholder are ignored. */
static void apply_placeholder_allowed_style(BuildControl *bc,
                                            LpComputedStyle *dst,
                                            const LpComputedStyle *pcs) {
    if (!dst || !pcs) return;
    lp_computed_style_init(dst);
    dst->display = LP_DISP_INLINE;
    dst->visible = pcs->visible;
    dst->opacity = pcs->opacity;
    dst->color = pcs->color;
    dst->author_color = pcs->author_color;
    dst->color_value = pcs->color_value;
    dst->color_value_valid = pcs->color_value_valid;
    dst->color_value_mirror = pcs->color_value_mirror;
    dst->background_color = pcs->background_color;
    dst->author_bg = pcs->author_bg;
    dst->author_paint = pcs->author_bg;
    dst->font_size = pcs->font_size;
    dst->unzoomed_font_size = pcs->unzoomed_font_size;
    dst->root_font_size = pcs->root_font_size;
    dst->root_ch_px = pcs->root_ch_px;
    dst->font_weight = pcs->font_weight;
    dst->italic = pcs->italic;
    dst->font_stretch = pcs->font_stretch;
    dst->font_variant_numeric = pcs->font_variant_numeric;
    dst->font_variant_caps = pcs->font_variant_caps;
    dst->font_variant_ligatures = pcs->font_variant_ligatures;
    dst->font_variant_position = pcs->font_variant_position;
    dst->font_variant_east_asian = pcs->font_variant_east_asian;
    dst->font_kerning = pcs->font_kerning;
    dst->font_optical_sizing = pcs->font_optical_sizing;
    dst->font_synthesis_weight = pcs->font_synthesis_weight;
    dst->font_synthesis_style = pcs->font_synthesis_style;
    dst->font_synthesis_small_caps = pcs->font_synthesis_small_caps;
    dst->font_feature_count = pcs->font_feature_count;
    if (pcs->font_feature_count > 0) {
        memcpy(dst->font_features, pcs->font_features, sizeof(dst->font_features));
    }
    dst->font_variation_count = pcs->font_variation_count;
    if (pcs->font_variation_count > 0) {
        memcpy(dst->font_variations, pcs->font_variations, sizeof(dst->font_variations));
    }
    if (pcs->font_family) {
        char *ff = strdup(pcs->font_family);
        if (!ff) build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        free(dst->font_family);
        dst->font_family = ff;
    }
    copy_m9c_font_props(bc, dst, pcs);
    dst->line_height_kind = pcs->line_height_kind;
    dst->line_height = pcs->line_height;
    dst->letter_spacing = pcs->letter_spacing;
    dst->word_spacing = pcs->word_spacing;
    dst->tab_size = pcs->tab_size;
    dst->tab_size_is_length = pcs->tab_size_is_length;
    dst->break_anywhere = pcs->break_anywhere;
    dst->overflow_wrap_anywhere = pcs->overflow_wrap_anywhere;
    dst->word_break_anywhere = pcs->word_break_anywhere;
    dst->line_break = pcs->line_break;
    dst->hyphens = pcs->hyphens;
    dst->ruby_position = pcs->ruby_position;
    dst->ruby_align = pcs->ruby_align;
    dst->ruby_overhang = pcs->ruby_overhang;
    dst->text_align = pcs->text_align;
    dst->text_align_last = pcs->text_align_last;
    dst->text_transform = pcs->text_transform;
    dst->text_decoration = pcs->text_decoration;
    dst->text_decoration_color = pcs->text_decoration_color;
    dst->text_decoration_color_is_current = pcs->text_decoration_color_is_current;
    dst->text_decoration_style = pcs->text_decoration_style;
    dst->text_decoration_thickness_kind = pcs->text_decoration_thickness_kind;
    dst->text_decoration_thickness = pcs->text_decoration_thickness;
    dst->text_underline_offset_auto = pcs->text_underline_offset_auto;
    dst->text_underline_offset = pcs->text_underline_offset;
    dst->text_underline_position = pcs->text_underline_position;
    dst->text_decoration_skip_ink = pcs->text_decoration_skip_ink;
    dst->decorations_in_effect = pcs->decorations_in_effect;
    dst->decorations_color_in_effect = pcs->decorations_color_in_effect;
    dst->decorations_style_in_effect = pcs->decorations_style_in_effect;
    dst->decorations_thickness_kind_in_effect = pcs->decorations_thickness_kind_in_effect;
    dst->decorations_thickness_in_effect = pcs->decorations_thickness_in_effect;
    dst->text_emphasis_shape = pcs->text_emphasis_shape;
    dst->text_emphasis_open = pcs->text_emphasis_open;
    memcpy(dst->text_emphasis_str, pcs->text_emphasis_str, sizeof(dst->text_emphasis_str));
    dst->text_emphasis_color = pcs->text_emphasis_color;
    dst->text_emphasis_color_is_current = pcs->text_emphasis_color_is_current;
    dst->text_emphasis_position = pcs->text_emphasis_position;
    dst->text_shadow_count = pcs->text_shadow_count;
    if (pcs->text_shadow_count > 0) {
        memcpy(dst->text_shadows, pcs->text_shadows, sizeof(dst->text_shadows));
    }
    dst->text_indent = pcs->text_indent;
    dst->white_space = pcs->white_space;
    dst->white_space_collapse = pcs->white_space_collapse;
    dst->text_wrap_mode = pcs->text_wrap_mode;
    dst->text_wrap_style = pcs->text_wrap_style;
    dst->white_space_trim = pcs->white_space_trim;
    dst->text_overflow_ellipsis = pcs->text_overflow_ellipsis;
    dst->vertical_align = pcs->vertical_align;
    dst->vertical_align_len = pcs->vertical_align_len;
    dst->caret_color_mode = pcs->caret_color_mode;
    dst->caret_color = pcs->caret_color;
    dst->direction_rtl = pcs->direction_rtl;
    dst->writing_mode = pcs->writing_mode;
    dst->text_orientation = pcs->text_orientation;
}
static void compute_placeholder_style(BuildControl *bc, LpLayoutNode *node,const LpCssStylesheet *sheet,LpViewport viewport,const LpStyleQueryNode *origin) {
    if(LP_BC_FAILED(bc) || node->kind!=LP_LN_INPUT || !node->placeholder || !*node->placeholder || lp_layout_is_file_input(node))return;
    if(sheet && sheet->has_placeholder_rules) {
        LpStyleQueryNode query={0};query.tag_kind=origin->tag_kind;
        query.pseudo_flags=(uint8_t)((origin->pseudo_flags&LP_PSEUDO_CLASS_MASK)|LP_PSEUDO_PLACEHOLDER);
        query.record=origin->record;query.synth_attrs=origin->synth_attrs;query.synth_attr_count=origin->synth_attr_count;
        query.style_parent=origin;query.originating_element=origin;query.suppress_inline_vars=true;
        query.standard_attribute_query=origin->standard_attribute_query;
        query.standard_attribute_context=origin->standard_attribute_context;
        query.disabled_attribute_known=origin->disabled_attribute_known;
        query.disabled_attribute_present=origin->disabled_attribute_present;
        query.measure_ch=bc->tm?layout_measure_ch:NULL;query.measure_ch_ctx=bc->tm;
        node->placeholder_style=(LpComputedStyle *)build_malloc(bc, sizeof(LpComputedStyle));
        if(!node->placeholder_style) return;
        memset(node->placeholder_style,0,sizeof(*node->placeholder_style));
        LpComputedStyle *pcs_ptr = &bc->scratch;
        memset(pcs_ptr, 0, sizeof(*pcs_ptr));
        build_cascade(bc, sheet, &query, &node->style, viewport, pcs_ptr);
        if (!LP_BC_FAILED(bc)) apply_placeholder_allowed_style(bc, node->placeholder_style, pcs_ptr);
        lp_computed_style_free(pcs_ptr);
        LP_BC_CHECK_VOID(bc);
    }
    node->placeholder_display_text=build_transform(bc, node->placeholder,lp_layout_placeholder_style(node)->text_transform);
}

const LpComputedStyle *lp_layout_selection_style(const LpLayoutNode *node) {
    return node ? node->selection_style : NULL;
}

bool lp_layout_selection_colors(const LpLayoutNode *node, LpColor *out_bg, LpColor *out_fg) {
    if (!node) return false;
    const LpComputedStyle *sel = node->selection_style;
    if (sel && (sel->author_bg || sel->author_color || sel->text_shadow_count > 0 || !sel->text_decoration_color_is_current)) {
        if (out_bg) *out_bg = sel->author_bg ? sel->background_color : 0x00000000u;
        if (out_fg) *out_fg = sel->author_color ? sel->color : node->style.color;
        return true;
    }
    if (node->selection_end > node->selection_start) {
        if (out_bg) *out_bg = 0xFF3390FFu;
        if (out_fg) *out_fg = 0xFFFFFFFFu;
        return true;
    }
    return false;
}

static void copy_selection_highlight_fields(LpComputedStyle *dst, const LpComputedStyle *src) {
    dst->author_bg = src->author_bg;
    dst->background_color = src->background_color;
    dst->author_color = src->author_color;
    dst->color = src->color;
    dst->color_value = src->color_value;
    dst->color_value_valid = src->color_value_valid;
    dst->color_value_mirror = src->color_value_mirror;
    dst->text_decoration_color = src->text_decoration_color;
    dst->text_decoration_color_is_current = src->text_decoration_color_is_current;
    dst->text_shadow_count = src->text_shadow_count;
    if (src->text_shadow_count > 0) {
        memcpy(dst->text_shadows, src->text_shadows, sizeof(dst->text_shadows));
    }
}

static void compute_selection_style(BuildControl *bc,
                                    LpLayoutNode *node,
                                    const LpLayoutNode *dom_parent_ln,
                                    const LpCssStylesheet *sheet,
                                    LpViewport viewport,
                                    const LpStyleQueryNode *origin) {
    if (LP_BC_FAILED(bc)) return;
    const LpComputedStyle *parent_sel = dom_parent_ln ? dom_parent_ln->selection_style : NULL;
    bool has_rules = (sheet && sheet->has_selection_rules && origin && origin->tag_kind != LP_TAG_KIND_RAW_TEXT);
    if (!has_rules && !parent_sel) return;

    if (!has_rules) {
        LpComputedStyle *copy = (LpComputedStyle *)build_malloc(bc, sizeof(LpComputedStyle));
        if (!copy) return;
        memset(copy, 0, sizeof(*copy));
        copy->text_decoration_color_is_current = true;
        copy_selection_highlight_fields(copy, parent_sel);
        node->selection_style = copy;
        return;
    }

    LpStyleQueryNode query = {0};
    query.tag_kind = origin->tag_kind;
    query.pseudo_flags = (uint8_t)((origin->pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_SELECTION);
    query.record = origin->record;
    query.synth_attrs = origin->synth_attrs;
    query.synth_attr_count = origin->synth_attr_count;
    query.style_parent = origin;
    query.originating_element = origin;
    query.suppress_inline_vars = true;
    query.standard_attribute_query = origin->standard_attribute_query;
    query.standard_attribute_context = origin->standard_attribute_context;
    query.measure_ch = bc->tm ? layout_measure_ch : NULL;
    query.measure_ch_ctx = bc->tm;

    LpComputedStyle *scs_ptr = &bc->scratch;
    memset(scs_ptr, 0, sizeof(*scs_ptr));
    build_cascade(bc, sheet, &query, &node->style, viewport, scs_ptr);
    if (LP_BC_FAILED(bc)) { lp_computed_style_free(scs_ptr); return; }

    bool has_own_bg = scs_ptr->author_bg;
    bool has_own_color = scs_ptr->author_color;
    bool has_own_shadow = (scs_ptr->text_shadow_count > 0);
    bool has_own_deco = (!scs_ptr->text_decoration_color_is_current);

    if (!has_own_bg && !has_own_color && !has_own_shadow && !has_own_deco && !parent_sel) {
        lp_computed_style_free(scs_ptr);
        return;
    }

    LpComputedStyle *res = (LpComputedStyle *)build_malloc(bc, sizeof(LpComputedStyle));
    if (!res) { lp_computed_style_free(scs_ptr); return; }
    memset(res, 0, sizeof(*res));
    res->text_decoration_color_is_current = true;
    if (parent_sel) copy_selection_highlight_fields(res, parent_sel);
    if (has_own_bg) {
        res->author_bg = true;
        res->background_color = scs_ptr->background_color;
    }
    if (has_own_color) {
        res->author_color = true;
        res->color = scs_ptr->color;
        res->color_value = scs_ptr->color_value;
        res->color_value_valid = scs_ptr->color_value_valid;
        res->color_value_mirror = scs_ptr->color_value_mirror;
    }
    if (has_own_shadow) {
        res->text_shadow_count = scs_ptr->text_shadow_count;
        memcpy(res->text_shadows, scs_ptr->text_shadows, sizeof(res->text_shadows));
    }
    if (has_own_deco) {
        res->text_decoration_color_is_current = false;
        res->text_decoration_color = scs_ptr->text_decoration_color;
    }
    lp_computed_style_free(scs_ptr);
    node->selection_style = res;
}

static void free_layout_node(LpLayoutNode *n) {
    if (!n) return;
    free(n->text);
    free(n->display_text);
    free(n->placeholder);
    free(n->placeholder_display_text);
    if(n->placeholder_style){lp_computed_style_free(n->placeholder_style);free(n->placeholder_style);}
    if(n->selection_style){lp_computed_style_free(n->selection_style);free(n->selection_style);}
    if(n->first_line_style){lp_computed_style_free(n->first_line_style);free(n->first_line_style);}
    free(n->error_text);
    free(n->children);
    free(n->host_children);
    free(n->col_rules);
    lp_computed_style_free(&n->style);
    free(n);
}

static void add_child(BuildControl *bc, LpLayoutNode *parent, LpLayoutNode *child) {
    if (!parent || !child) return;
    if (parent->child_count == parent->child_cap) {
        size_t nc = parent->child_cap ? build_product(bc,parent->child_cap,2) : 8;
        LpLayoutNode **arr = build_realloc(bc, parent->children, build_product(bc,nc,sizeof(LpLayoutNode *)));
        if (!arr) return;
        parent->children = arr;
        parent->child_cap = nc;
    }
    child->parent = parent;
    parent->children[parent->child_count++] = child;
}

static void insert_child_at(BuildControl *bc, LpLayoutNode *parent, size_t idx, LpLayoutNode *child) {
    if (!parent || !child) return;
    if (idx > parent->child_count) idx = parent->child_count;
    if (parent->child_count == parent->child_cap) {
        size_t nc = parent->child_cap ? build_product(bc, parent->child_cap, 2) : 8;
        LpLayoutNode **arr = build_realloc(bc, parent->children, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!arr) return;
        parent->children = arr;
        parent->child_cap = nc;
    }
    if (idx < parent->child_count) {
        memmove(parent->children + idx + 1, parent->children + idx,
                (parent->child_count - idx) * sizeof(LpLayoutNode *));
    }
    child->parent = parent;
    parent->children[idx] = child;
    parent->child_count++;
}

static void prepend_child(BuildControl *bc, LpLayoutNode *parent, LpLayoutNode *child) {
    if (!parent || !child) return;
    if (parent->child_count == parent->child_cap) {
        size_t nc = parent->child_cap ? build_product(bc, parent->child_cap, 2) : 8;
        LpLayoutNode **arr = build_realloc(bc, parent->children, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!arr) return;
        parent->children = arr;
        parent->child_cap = nc;
    }
    if (parent->child_count > 0) {
        memmove(&parent->children[1], &parent->children[0], parent->child_count * sizeof(LpLayoutNode *));
    }
    child->parent = parent;
    parent->children[0] = child;
    parent->child_count++;
}

static void add_host_child(BuildControl *bc, LpLayoutNode *hp, LpLayoutNode *child) {
    if (!hp || !child) return;
    if (hp->host_child_count == hp->host_child_cap) {
        size_t nc = hp->host_child_cap ? build_product(bc,hp->host_child_cap,2) : 8;
        LpLayoutNode **arr = build_realloc(bc, hp->host_children, build_product(bc,nc,sizeof(LpLayoutNode *)));
        if (!arr) return;
        hp->host_children = arr;
        hp->host_child_cap = nc;
    }
    hp->host_children[hp->host_child_count++] = child;
}

static void add_fixed_node(BuildControl *bc, LpStyledDocument *doc, LpLayoutNode *n) {
    if (doc->fixed_count == doc->fixed_cap) {
        size_t nc = doc->fixed_cap ? build_product(bc,doc->fixed_cap,2) : 8;
        LpLayoutNode **arr = build_realloc(bc, doc->fixed_layer, build_product(bc,nc,sizeof(LpLayoutNode *)));
        if (!arr) return;
        doc->fixed_layer = arr;
        doc->fixed_cap = nc;
    }
    doc->fixed_layer[doc->fixed_count++] = n;
}

static void lookup_saved_scroll(const LpStyledDocument *doc, int64_t id, float *sx, float *sy) {
    *sx = 0.0f;
    *sy = 0.0f;
    for (size_t i = 0; i < doc->scroll_count; i++) {
        if (doc->scrolls[i].node_id == id) {
            *sx = doc->scrolls[i].scroll_x;
            *sy = doc->scrolls[i].scroll_y;
            return;
        }
    }
}

static bool scroll_origin_neg_x(const LpComputedStyle *s) {
    return (!lp_wm_is_vertical(s->writing_mode) && s->direction_rtl) ||
           lp_wm_is_block_rl(s->writing_mode);
}
static bool scroll_origin_neg_y(const LpComputedStyle *s) {
    return lp_wm_is_vertical(s->writing_mode) &&
           lp_wm_is_inline_reversed(s->writing_mode, s->direction_rtl);
}

void lp_styled_doc_set_scroll(LpStyledDocument *doc, int64_t node_id, float sx, float sy) {
    if (!doc) return;
    for (size_t i = 0; i < doc->scroll_count; i++) {
        if (doc->scrolls[i].node_id == node_id) {
            doc->scrolls[i].scroll_x = sx;
            doc->scrolls[i].scroll_y = sy;
            goto update_live;
        }
    }
    if (doc->scroll_count == doc->scroll_cap) {
        size_t nc = doc->scroll_cap ? doc->scroll_cap * 2 : 16;
        LpScrollState *arr = realloc(doc->scrolls, nc * sizeof(LpScrollState));
        if (!arr) return;
        doc->scrolls = arr;
        doc->scroll_cap = nc;
    }
    doc->scrolls[doc->scroll_count++] = (LpScrollState){ node_id, sx, sy };

update_live:
    {
        LpLayoutNode *ln = lp_styled_doc_find_by_id(doc, node_id);
        if (ln) {
            float max_x = fmaxf(0.0f, ln->scroll_width - (ln->width - ln->style.border_left - ln->style.border_right - ln->scrollbar_gutter_left - ln->scrollbar_gutter_right));
            float max_y = fmaxf(0.0f, ln->scroll_height - (ln->height - ln->style.border_top - ln->style.border_bottom - ln->scrollbar_gutter_bottom));
            if (ln->scroll_x) {
                ln->scroll_offset_x = scroll_origin_neg_x(&ln->style)
                    ? fmaxf(-max_x, fminf(0.0f, sx))
                    : fmaxf(0.0f, fminf(max_x, sx));
            } else {
                ln->scroll_offset_x = 0.0f;
            }
            if (ln->scroll_y) {
                ln->scroll_offset_y = scroll_origin_neg_y(&ln->style)
                    ? fmaxf(-max_y, fminf(0.0f, sy))
                    : fmaxf(0.0f, fminf(max_y, sy));
            } else {
                ln->scroll_offset_y = 0.0f;
            }
        }
    }
}

static size_t node_selectable_text_len(const LpLayoutNode *ln) {
    if (!ln) return 0;
    const char *txt = (ln->kind == LP_LN_INPUT) ? ln->text : ln->display_text;
    return txt ? strlen(txt) : 0;
}

static void apply_selection_rec(LpLayoutNode *ln, int32_t start, int32_t end, int32_t *cursor) {
    if (!ln || ln->is_pseudo) return;
    if (ln->kind == LP_LN_TEXT || ln->kind == LP_LN_INPUT ||
        (ln->kind == LP_LN_BUTTON && ln->child_count == 0)) {
        size_t len = node_selectable_text_len(ln);
        int32_t ilen = len > (size_t)INT32_MAX ? INT32_MAX : (int32_t)len;
        int32_t base = *cursor;
        *cursor += ilen;
        if (ilen == 0) {
            ln->selection_start = 0;
            ln->selection_end = 0;
            return;
        }
        int32_t s = start - base;
        int32_t e = (end < 0) ? ilen : (end - base);
        if (s < 0) s = 0;
        if (e > ilen) e = ilen;
        if (s < e) {
            ln->selection_start = s;
            ln->selection_end = e;
        } else {
            ln->selection_start = 0;
            ln->selection_end = 0;
        }
        return;
    }
    for (size_t i = 0; i < ln->child_count; i++) {
        apply_selection_rec(ln->children[i], start, end, cursor);
    }
}

static void apply_selection_to_node(LpLayoutNode *ln, int32_t start, int32_t end) {
    if (!ln) return;
    if (start < 0) start = 0;
    int32_t cursor = 0;
    apply_selection_rec(ln, start, end, &cursor);
}

static void apply_saved_selections(LpStyledDocument *doc) {
    if (!doc) return;
    for (size_t i = 0; i < doc->node_count; i++) {
        doc->all_nodes[i]->selection_start = 0;
        doc->all_nodes[i]->selection_end = 0;
    }
    for (size_t i = 0; i < doc->selection_count; i++) {
        LpLayoutNode *ln = lp_styled_doc_find_by_id(doc, doc->selections[i].node_id);
        if (ln) {
            apply_selection_to_node(ln, doc->selections[i].start, doc->selections[i].end);
        }
    }
}

void lp_styled_doc_set_selection(LpStyledDocument *doc, int64_t node_id, int32_t start, int32_t end) {
    if (!doc) return;
    if (start < 0) start = 0;
    for (size_t i = 0; i < doc->selection_count; i++) {
        if (doc->selections[i].node_id == node_id) {
            doc->selections[i].start = start;
            doc->selections[i].end = end;
            goto update_live;
        }
    }
    if (doc->selection_count == doc->selection_cap) {
        size_t nc = doc->selection_cap ? doc->selection_cap * 2 : 8;
        LpSelectionRange *arr = (LpSelectionRange *)realloc(doc->selections, nc * sizeof(LpSelectionRange));
        if (!arr) return;
        doc->selections = arr;
        doc->selection_cap = nc;
    }
    doc->selections[doc->selection_count++] = (LpSelectionRange){ node_id, start, end };

update_live:
    {
        LpLayoutNode *ln = lp_styled_doc_find_by_id(doc, node_id);
        if (ln) apply_selection_to_node(ln, start, end);
    }
}

void lp_styled_doc_clear_selections(LpStyledDocument *doc) {
    if (!doc) return;
    free(doc->selections);
    doc->selections = NULL;
    doc->selection_count = 0;
    doc->selection_cap = 0;
    for (size_t i = 0; i < doc->node_count; i++) {
        doc->all_nodes[i]->selection_start = 0;
        doc->all_nodes[i]->selection_end = 0;
    }
}

void lp_styled_doc_init(LpStyledDocument *doc) {
    memset(doc, 0, sizeof(*doc));
}

static void free_root_query_context(LpStyledDocument *doc);

static void clear_doc_nodes(LpStyledDocument *doc) {
    free_root_query_context(doc);
    for (size_t i = 0; i < doc->node_count; i++) {
        free_layout_node(doc->all_nodes[i]);
    }
    free(doc->all_nodes);
    doc->all_nodes = NULL;
    doc->node_count = 0;
    doc->node_cap = 0;
    doc->root = NULL;

    free(doc->fixed_layer);
    doc->fixed_layer = NULL;
    doc->fixed_count = 0;
    doc->fixed_cap = 0;

    free(doc->current_url);
    doc->current_url = NULL;
    free(doc->current_title);
    doc->current_title = NULL;
    doc->can_go_back = false;
}

void lp_styled_doc_free(LpStyledDocument *doc) {
    if (!doc) return;
    clear_doc_nodes(doc);
    free(doc->scrolls);
    doc->scrolls = NULL;
    doc->scroll_count = 0;
    doc->scroll_cap = 0;
    free(doc->selections);
    doc->selections = NULL;
    doc->selection_count = 0;
    doc->selection_cap = 0;
}

/* ==============================================================================================
 * 3. Flexbox, CSS Grid, Block/Inline & Positioned Layout Engine
 * ============================================================================================== */

typedef struct {
    const char **names;
    size_t       count;
} GridLineSlot;

typedef struct {
    GridLineSlot *slots; /* length = track_count + 1 */
    int           track_count;
} GridLineMap;

typedef struct {
    int                count;          /* number of subgridded tracks N >= 1 */
    const float       *track_pos;      /* length N, relative to subgrid content-box origin */
    const float       *track_size;     /* length N */
    float              effective_gap;  /* subgrid's resolved gap on this axis */
    const GridLineMap *parent_lmap;    /* parent's GridLineMap (borrowed) */
    int                parent_offset;  /* start track index in parent_lmap */
} SubgridAxis;

typedef struct {
    bool        has_col;
    SubgridAxis col;
    bool        has_row;
    SubgridAxis row;
} SubgridCtx;

typedef struct {
    LpStyledDocument *doc;
    LpTextMeasurer   *tm;
    float             vw;
    float             vh;
    int32_t           order_counter;
    const SubgridCtx *pending_subgrid;
    const LpFloatTracker *pending_floats;
    bool              doc_has_anchors;
    LpLayoutNode    **placed_anchors;
    size_t            placed_anchor_count;
    size_t            placed_anchor_cap;
    float             pending_ruby_bsa;
    float             active_ruby_bsa;
} LayoutCtx;

static inline float nz(float v) { return isnan(v) ? 0.0f : v; }

static inline float res_len0(LpCssLength l, float basis) {
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return 0.0f;
    return nz(lp_len_resolve(l, basis));
}

static inline bool is_displayed(const LpLayoutNode *n) {
    return n &&
           n->style.display != LP_DISP_NONE &&
           n->style.display != LP_DISP_CONTENTS &&
           n->style.display != LP_DISP_TABLE_COLUMN &&
           n->style.display != LP_DISP_TABLE_COLUMN_GROUP;
}

static inline bool is_out_of_flow(const LpComputedStyle *s) {
    return s->position == LP_POS_ABSOLUTE || s->position == LP_POS_FIXED;
}

static inline bool is_positioned(const LpComputedStyle *s) {
    return s->position != LP_POS_STATIC;
}

static inline bool is_flex(const LpComputedStyle *s) {
    return s->display == LP_DISP_FLEX || s->display == LP_DISP_INLINE_FLEX;
}

static inline bool is_grid(const LpComputedStyle *s) {
    return s->display == LP_DISP_GRID || s->display == LP_DISP_INLINE_GRID;
}

static inline bool is_table(const LpComputedStyle *s) {
    return s->display == LP_DISP_TABLE || s->display == LP_DISP_INLINE_TABLE;
}

static inline bool is_ruby(const LpComputedStyle *s) {
    return s->display == LP_DISP_RUBY || s->display == LP_DISP_BLOCK_RUBY;
}

static inline bool is_inline_level(const LpComputedStyle *s) {
    return s->display == LP_DISP_INLINE ||
           s->display == LP_DISP_INLINE_BLOCK ||
           s->display == LP_DISP_INLINE_FLEX ||
           s->display == LP_DISP_INLINE_GRID ||
           s->display == LP_DISP_INLINE_TABLE ||
           s->display == LP_DISP_RUBY;
}

static inline bool is_row(const LpComputedStyle *s) {
    return s->flex_direction == LP_FLEX_ROW || s->flex_direction == LP_FLEX_ROW_REVERSE;
}

static inline bool is_reverse(const LpComputedStyle *s) {
    return s->flex_direction == LP_FLEX_ROW_REVERSE || s->flex_direction == LP_FLEX_COLUMN_REVERSE;
}

static inline float eff_border_top(const LpLayoutNode *n) {
    return n->has_collapsed_insets ? n->collapsed_inset[0] : n->style.border_top;
}
static inline float eff_border_right(const LpLayoutNode *n) {
    return n->has_collapsed_insets ? n->collapsed_inset[1] : n->style.border_right;
}
static inline float eff_border_bottom(const LpLayoutNode *n) {
    return n->has_collapsed_insets ? n->collapsed_inset[2] : n->style.border_bottom;
}
static inline float eff_border_left(const LpLayoutNode *n) {
    return n->has_collapsed_insets ? n->collapsed_inset[3] : n->style.border_left;
}

static void get_padding(const LpLayoutNode *n, float cb_w, float p[4]) {
    const LpComputedStyle *s = &n->style;
    p[0] = fmaxf(0.0f, res_len0(s->padding_top, cb_w));
    p[1] = fmaxf(0.0f, res_len0(s->padding_right, cb_w));
    p[2] = fmaxf(0.0f, res_len0(s->padding_bottom, cb_w));
    p[3] = fmaxf(0.0f, res_len0(s->padding_left, cb_w));
}

static void get_margins(const LpLayoutNode *n, float cb_w, float m[4]) {
    const LpComputedStyle *s = &n->style;
    m[0] = res_len0(s->margin_top, cb_w);
    m[1] = res_len0(s->margin_right, cb_w);
    m[2] = res_len0(s->margin_bottom, cb_w);
    m[3] = res_len0(s->margin_left, cb_w);
}

static float pad_border_h(const LpLayoutNode *n, float cb_w) {
    float p[4];
    get_padding(n, cb_w, p);
    return p[1] + p[3] + eff_border_left(n) + eff_border_right(n);
}

static float pad_border_v(const LpLayoutNode *n, float cb_w) {
    float p[4];
    get_padding(n, cb_w, p);
    return p[0] + p[2] + eff_border_top(n) + eff_border_bottom(n);
}

static float to_border_box(const LpLayoutNode *n, float v, bool horiz, float cb_w) {
    float pb = horiz ? pad_border_h(n, cb_w) : pad_border_v(n, cb_w);
    return lp_box_outer_size(v, pb, n->style.border_box);
}

static float from_border_box(const LpLayoutNode *n, float border_v, bool horiz, float cb_w) {
    if (n->style.border_box) return border_v;
    float pb = horiz ? pad_border_h(n, cb_w) : pad_border_v(n, cb_w);
    return fmaxf(0.0f, border_v - pb);
}

static float col_gap_px(const LpComputedStyle *s, float cw) {
    if (!s->has_column_gap) return 0.0f;
    return fmaxf(0.0f, res_len0(s->column_gap, cw));
}

static float row_gap_px(const LpComputedStyle *s, float ch) {
    if (!s->has_row_gap) return 0.0f;
    return fmaxf(0.0f, res_len0(s->row_gap, ch));
}

/* Forward declarations */
static float compute_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, bool is_max, bool use_own_size);
static float min_content(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n);
static float min_content_own(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n);
static float max_content(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n);
static bool has_input_error(const LpLayoutNode *n) {
    return n && n->kind == LP_LN_INPUT && n->error_text && *n->error_text && !lp_layout_is_file_input(n);
}
static float measure_input_error(BuildControl *bc, LayoutCtx *ctx, const LpLayoutNode *n, float w);
static float layout_at(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float w, float forced_h, float cb_w, float cb_h, bool perform);
static float table_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *tbl, bool is_max);
static float layout_table(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *tbl, float w, float forced_h, float cb_w, float cb_h, bool perform);
static float ruby_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *ruby, bool is_max);
static float layout_ruby(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *ruby, float ox, float oy, float cw, float ch, bool perform, float *out_w);
static float vertical_auto_width(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float cb_w, float cb_h, float forced_h);
static void layout_block_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float ox, float oy, float cw, float ch, bool perform, float *out_w, float *out_h);
static float layout_flex_ex(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float ox, float oy, float cw, float ch, float min_ch, float max_ch, bool perform, float *out_w);
static void layout_grid_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float ox, float oy, float cw, float ch, bool perform, float *out_w, float *out_h);

static float vertical_upright_step(LpTextMeasurer *tm, const LpComputedStyle *s) {
    LpNativeTypography tp;
    LpNativeError err;
    memset(&tp, 0, sizeof(tp));
    memset(&err, 0, sizeof(err));
    if (tm && lp_measurer_typography(tm, s, &tp, &err) == LP_NATIVE_READY &&
        isfinite(tp.ascent_css_px) && isfinite(tp.descent_css_px) && (tp.ascent_css_px + tp.descent_css_px) > 0.5f) {
        return roundf(tp.ascent_css_px + tp.descent_css_px);
    }
    return roundf(s->font_size * 1.1875f);
}

static size_t vertical_utf8_step(const char *p) {
    unsigned char c = (unsigned char)*p;
    if (c < 0x80u) return 1u;
    if ((c & 0xE0u) == 0xC0u && p[1]) return 2u;
    if ((c & 0xF0u) == 0xE0u && p[1] && p[2]) return 3u;
    if ((c & 0xF8u) == 0xF0u && p[1] && p[2] && p[3]) return 4u;
    return 1u;
}

static void measure_vertical_text(BuildControl *bc, LpTextMeasurer *tm, const char *t,
                                  const LpComputedStyle *s, float avail_h, int32_t eff_clamp,
                                  float *out_w, float *out_h, int32_t *out_lines) {
    if (!t || !*t) {
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        if (out_lines) *out_lines = 0;
        return;
    }
    if (s->text_combine_upright == LP_TCU_ALL && lp_wm_is_vertical(s->writing_mode)) {
        /* CSS Writing Modes 3 §9.1: tate-chu-yoko combines all characters into a single 1em cell. */
        float col_w = lp_measurer_line_height(tm, s);
        if (!isfinite(col_w) || col_w < 1.0f) col_w = s->font_size;
        if (out_w) *out_w = col_w;
        if (out_h) *out_h = fmaxf(s->font_size, 1.0f);
        if (out_lines) *out_lines = 1;
        return;
    }
    bool wraps = (s->white_space != LP_WS_NOWRAP && s->white_space != LP_WS_PRE);
    if (lp_wm_uses_upright(s->writing_mode, s->text_orientation)) {
        bool preserve_ws = (s->white_space == LP_WS_PRE || s->white_space == LP_WS_PRE_WRAP || s->white_space_collapse == LP_WSC_BREAK_SPACES);
        bool preserve_nl = preserve_ws || (s->white_space == LP_WS_PRE_LINE);
        float step = vertical_upright_step(tm, s) + s->letter_spacing;
        if (step < 1.0f) step = 1.0f;
        float col_w = lp_measurer_line_height(tm, s);
        if (!isfinite(col_w) || col_w < 1.0f) col_w = s->font_size;
        int32_t cols = 1;
        float cur_y = 0.0f, max_y = 0.0f;
        bool prev_space = !preserve_ws;
        bool any_glyph = false;
        const char *p = t;
        while (*p) {
            if (*p == '\r') { p++; continue; }
            if (*p == '\n') {
                if (preserve_nl) {
                    if (cur_y > max_y) max_y = cur_y;
                    cur_y = 0.0f;
                    cols++;
                    prev_space = !preserve_ws;
                    p++;
                    continue;
                }
            }
            bool is_ws = (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\f');
            if (is_ws && !preserve_ws) {
                if (prev_space) { p++; continue; }
                const char *q = p + 1;
                while (*q == ' ' || *q == '\t' || *q == '\n' || *q == '\r' || *q == '\f') q++;
                if (!*q) break;
                prev_space = true;
                p++;
            } else {
                prev_space = false;
                p += vertical_utf8_step(p);
            }
            if (wraps && isfinite(avail_h) && cur_y > 0.0f && cur_y + step > avail_h + 0.01f) {
                if (cur_y > max_y) max_y = cur_y;
                cur_y = 0.0f;
                cols++;
            }
            cur_y += step;
            any_glyph = true;
            if (cur_y > max_y) max_y = cur_y;
        }
        if (eff_clamp > 0 && cols > eff_clamp) cols = eff_clamp;
        if (out_w) *out_w = any_glyph ? (float)cols * col_w : 0.0f;
        if (out_h) *out_h = max_y;
        if (out_lines) *out_lines = any_glyph ? cols : 0;
        return;
    }
    LpTextMetrics hm;
    build_measure(bc, tm, t, s, (wraps && isfinite(avail_h)) ? avail_h : INFINITY, eff_clamp, &hm);
    if (out_w) *out_w = hm.height;
    if (out_h) *out_h = hm.width;
    if (out_lines) *out_lines = hm.lines;
}

static float fit_content(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float avail) {
    float mn = min_content(bc, ctx, n);
    float mx = max_content(bc, ctx, n);
    return fminf(fmaxf(mn, isnan(avail) ? mx : avail), mx);
}

static float fit_content_own(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float avail) {
    float mn = min_content_own(bc, ctx, n);
    float mx = compute_intrinsic(bc, ctx, n, true, false);
    return fminf(fmaxf(mn, isnan(avail) ? mx : avail), mx);
}

static float resolve_calc_size_width(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                                     LpCssLength l, float avail, float cb_w, bool auto_is_shrink) {
    if (!lp_len_is_calc_size(l)) return NAN;
    LpCalcSizeBasis basis = lp_len_calc_size_basis(l);
    float basis_border = 0.0f;
    switch (basis) {
        case LP_CS_BASIS_MIN_CONTENT:
            basis_border = min_content_own(bc, ctx, n);
            break;
        case LP_CS_BASIS_MAX_CONTENT:
        case LP_CS_BASIS_CONTENT:
            basis_border = compute_intrinsic(bc, ctx, n, true, false);
            break;
        case LP_CS_BASIS_FIT_CONTENT:
            basis_border = fit_content_own(bc, ctx, n, avail);
            break;
        case LP_CS_BASIS_STRETCH:
            basis_border = isnan(avail) ? compute_intrinsic(bc, ctx, n, true, false) : fmaxf(0.0f, avail);
            break;
        case LP_CS_BASIS_AUTO:
            basis_border = (auto_is_shrink || isnan(avail))
                ? fit_content_own(bc, ctx, n, avail) : fmaxf(0.0f, avail);
            break;
        default:
            basis_border = 0.0f;
            break;
    }
    float basis_box = from_border_box(n, basis_border, true, cb_w);
    float v = lp_len_resolve_calc_size(l, cb_w, basis_box);
    if (isnan(v)) return NAN;
    return to_border_box(n, fmaxf(0.0f, v), true, cb_w);
}

static float resolve_calc_size_height(const LpLayoutNode *n, LpCssLength l,
                                      float auto_border_h, float cb_w, float cb_h) {
    if (!lp_len_is_calc_size(l)) return NAN;
    LpCalcSizeBasis basis = lp_len_calc_size_basis(l);
    float basis_border = auto_border_h;
    if (basis == LP_CS_BASIS_STRETCH) {
        if (!isnan(cb_h)) {
            float m[4];
            get_margins(n, cb_w, m);
            basis_border = fmaxf(0.0f, cb_h - m[0] - m[2]);
        } else {
            basis_border = auto_border_h;
        }
    } else if (basis == LP_CS_BASIS_NONE || basis == LP_CS_BASIS_ANY || basis == LP_CS_BASIS_LENGTH) {
        basis_border = 0.0f;
    }
    float basis_box = from_border_box(n, basis_border, false, cb_w);
    float v = lp_len_resolve_calc_size(l, cb_h, basis_box);
    if (isnan(v)) return NAN;
    return to_border_box(n, fmaxf(0.0f, v), false, cb_w);
}

static float spec_height_raw(const LpLayoutNode *n, float cb_w, float cb_h) {
    LpCssLength l = n->style.height;
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return NAN;
    float v = lp_len_resolve(l, cb_h);
    return isnan(v) ? NAN : to_border_box(n, fmaxf(0.0f, v), false, cb_w);
}

static float spec_width(const LpLayoutNode *n, float cb_w, float cb_h) {
    LpCssLength l = n->style.width;
    if (l.kind == LP_LEN_VALUE || l.kind == LP_LEN_CLAMP) {
        float v = lp_len_resolve(l, cb_w);
        if (!isnan(v)) return to_border_box(n, fmaxf(0.0f, v), true, cb_w);
    }
    if (l.kind == LP_LEN_AUTO && n->style.aspect_ratio > 0.0f) {
        float sh = spec_height_raw(n, cb_w, cb_h);
        if (!isnan(sh)) {
            if (n->style.border_box && n->style.aspect_ratio_from_css) {
                return fmaxf(pad_border_h(n, cb_w), sh * n->style.aspect_ratio);
            }
            float content_h = fmaxf(0.0f, sh - pad_border_v(n, cb_w));
            return pad_border_h(n, cb_w) + content_h * n->style.aspect_ratio;
        }
    }
    return NAN;
}

static float min_width_of(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float cb_w) {
    LpCssLength l = n->style.min_width;
    if (l.kind == LP_LEN_MIN_CONTENT) return min_content(bc, ctx, n);
    if (l.kind == LP_LEN_MAX_CONTENT) return max_content(bc, ctx, n);
    if (l.kind == LP_LEN_FIT_CONTENT) {
        float m[4];
        get_margins(n, cb_w, m);
        float avail = isnan(cb_w) ? NAN : fmaxf(0.0f, cb_w - m[1] - m[3]);
        return fit_content(bc, ctx, n, avail);
    }
    if (lp_len_is_calc_size(l)) {
        float m[4];
        get_margins(n, cb_w, m);
        float avail = isnan(cb_w) ? NAN : fmaxf(0.0f, cb_w - m[1] - m[3]);
        float cv = resolve_calc_size_width(bc, ctx, n, l, avail, cb_w, true);
        return isnan(cv) ? 0.0f : cv;
    }
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return 0.0f;
    float v = lp_len_resolve(l, cb_w);
    return isnan(v) ? 0.0f : to_border_box(n, fmaxf(0.0f, v), true, cb_w);
}

static float max_width_of(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float cb_w) {
    LpCssLength l = n->style.max_width;
    if (l.kind == LP_LEN_MIN_CONTENT) return min_content(bc, ctx, n);
    if (l.kind == LP_LEN_MAX_CONTENT) return max_content(bc, ctx, n);
    if (l.kind == LP_LEN_FIT_CONTENT) {
        float m[4];
        get_margins(n, cb_w, m);
        float avail = isnan(cb_w) ? NAN : fmaxf(0.0f, cb_w - m[1] - m[3]);
        return fit_content(bc, ctx, n, avail);
    }
    if (lp_len_is_calc_size(l)) {
        float m[4];
        get_margins(n, cb_w, m);
        float avail = isnan(cb_w) ? NAN : fmaxf(0.0f, cb_w - m[1] - m[3]);
        float cv = resolve_calc_size_width(bc, ctx, n, l, avail, cb_w, true);
        return isnan(cv) ? INFINITY : cv;
    }
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return INFINITY;
    float v = lp_len_resolve(l, cb_w);
    return isnan(v) ? INFINITY : to_border_box(n, fmaxf(0.0f, v), true, cb_w);
}

static float min_height_of(const LpLayoutNode *n, float cb_w, float cb_h) {
    LpCssLength l = n->style.min_height;
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return 0.0f;
    float v = lp_len_resolve(l, cb_h);
    return isnan(v) ? 0.0f : to_border_box(n, fmaxf(0.0f, v), false, cb_w);
}

static float max_height_of(const LpLayoutNode *n, float cb_w, float cb_h) {
    LpCssLength l = n->style.max_height;
    if (l.kind != LP_LEN_VALUE && l.kind != LP_LEN_CLAMP) return INFINITY;
    float v = lp_len_resolve(l, cb_h);
    return isnan(v) ? INFINITY : to_border_box(n, fmaxf(0.0f, v), false, cb_w);
}

static float clamp_w(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float w, float cb_w) {
    float mn = min_width_of(bc, ctx, n, cb_w);
    float mx = max_width_of(bc, ctx, n, cb_w);
    float v = fmaxf(mn, fminf(mx, w));
    return fmaxf(v, pad_border_h(n, cb_w));
}

static float clamp_h(const LpLayoutNode *n, float h, float cb_w, float cb_h) {
    float mn = min_height_of(n, cb_w, cb_h);
    float mx = max_height_of(n, cb_w, cb_h);
    float v = fmaxf(mn, fminf(mx, h));
    return fmaxf(v, pad_border_v(n, cb_w));
}

static bool height_bound_is_intrinsic(LpCssLength l) {
    return lp_len_is_calc_size(l) ||
           l.kind == LP_LEN_MIN_CONTENT ||
           l.kind == LP_LEN_MAX_CONTENT ||
           l.kind == LP_LEN_FIT_CONTENT;
}

static float clamp_h_intrinsic(const LpLayoutNode *n, float h, float auto_border_h, float cb_w, float cb_h) {
    float mn = 0.0f;
    if (lp_len_is_calc_size(n->style.min_height)) {
        float cv = resolve_calc_size_height(n, n->style.min_height, auto_border_h, cb_w, cb_h);
        mn = isnan(cv) ? 0.0f : cv;
    } else if (n->style.min_height.kind == LP_LEN_MIN_CONTENT ||
               n->style.min_height.kind == LP_LEN_MAX_CONTENT ||
               n->style.min_height.kind == LP_LEN_FIT_CONTENT) {
        mn = auto_border_h;
    } else {
        mn = min_height_of(n, cb_w, cb_h);
    }
    float mx = INFINITY;
    if (lp_len_is_calc_size(n->style.max_height)) {
        float cv = resolve_calc_size_height(n, n->style.max_height, auto_border_h, cb_w, cb_h);
        mx = isnan(cv) ? INFINITY : cv;
    } else if (n->style.max_height.kind == LP_LEN_MIN_CONTENT ||
               n->style.max_height.kind == LP_LEN_MAX_CONTENT ||
               n->style.max_height.kind == LP_LEN_FIT_CONTENT) {
        mx = auto_border_h;
    } else {
        mx = max_height_of(n, cb_w, cb_h);
    }
    float v = fmaxf(mn, fminf(mx, h));
    return fmaxf(v, pad_border_v(n, cb_w));
}

static float spec_height(const LpLayoutNode *n, float border_w, float cb_w, float cb_h) {
    float sh = spec_height_raw(n, cb_w, cb_h);
    if (!isnan(sh)) return sh;
    if (n->style.height.kind == LP_LEN_AUTO && n->style.aspect_ratio > 0.0f && !isnan(border_w)) {
        if (n->style.border_box && n->style.aspect_ratio_from_css) {
            return fmaxf(pad_border_v(n, cb_w), border_w / n->style.aspect_ratio);
        }
        float content_w = fmaxf(0.0f, border_w - pad_border_h(n, cb_w));
        return pad_border_v(n, cb_w) + content_w / n->style.aspect_ratio;
    }
    return NAN;
}

static float keyword_width_ex(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                              float avail, float cb_w, bool auto_is_shrink) {
    LpCssLength l = n->style.width;
    if (l.kind == LP_LEN_MIN_CONTENT) return min_content(bc, ctx, n);
    if (l.kind == LP_LEN_MAX_CONTENT) return max_content(bc, ctx, n);
    if (l.kind == LP_LEN_FIT_CONTENT) return fit_content(bc, ctx, n, avail);
    if (lp_len_is_calc_size(l)) return resolve_calc_size_width(bc, ctx, n, l, avail, cb_w, auto_is_shrink);
    return NAN;
}

static size_t collect_in_flow(BuildControl *bc, LpLayoutNode *n, LpLayoutNode ***out) {
    size_t cnt = 0;
    for (size_t i = 0; i < n->child_count; i++) {
        LpLayoutNode *c = n->children[i];
        if (is_displayed(c) && !is_out_of_flow(&c->style) && !c->svg_shape &&
            !c->list_marker_outside && !c->is_table_overlay) cnt++;
    }
    if (cnt == 0) {
        *out = NULL;
        return 0;
    }
    LpLayoutNode **arr = build_malloc(bc, build_product(bc,cnt,sizeof(LpLayoutNode *)));
    if (!arr) {
        *out = NULL;
        return 0;
    }
    size_t k = 0;
    for (size_t i = 0; i < n->child_count; i++) {
        LpLayoutNode *c = n->children[i];
        if (is_displayed(c) && !is_out_of_flow(&c->style) && !c->svg_shape &&
            !c->list_marker_outside && !c->is_table_overlay) arr[k++] = c;
    }
    *out = arr;
    return cnt;
}

static int cmp_by_order(const void *pa, const void *pb) {
    const LpLayoutNode *a = *(const LpLayoutNode *const *)pa;
    const LpLayoutNode *b = *(const LpLayoutNode *const *)pb;
    if (a->style.order != b->style.order) {
        return (a->style.order < b->style.order) ? -1 : 1;
    }
    return (a->tree_order < b->tree_order) ? -1 : (a->tree_order > b->tree_order ? 1 : 0);
}

static bool is_abs_len(LpCssLength l) {
    return lp_len_is_definite(l, false);
}

static float outer_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c, bool is_max) {
    float m[4];
    get_margins(c, 0.0f, m);
    return (is_max ? max_content(bc, ctx, c) : min_content(bc, ctx, c)) + m[1] + m[3];
}

static float flex_contribution(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c, bool is_max) {
    float m[4];
    get_margins(c, 0.0f, m);
    float v;
    if (is_abs_len(c->style.flex_basis) && c->parent && is_row(&c->parent->style)) {
        v = to_border_box(c, fmaxf(0.0f, lp_len_resolve(c->style.flex_basis, 0.0f)), true, 0.0f);
    } else {
        v = is_max ? max_content(bc, ctx, c) : min_content(bc, ctx, c);
    }
    return v + m[1] + m[3];
}

/* ---- CSS Grid Track Expansion & Sizing ------------------------------------------------------- */

typedef struct {
    bool        is_implicit_auto;
    bool        in_auto;   /* produced by repeat(auto-fill | auto-fit, ...) */
    LpGridTrack track;
} ExpandedTrack;

/* CSS Grid 1 §7.2.3.2: size used to count auto repetitions — the max track sizing function when
 * definite, else the min (flooring max by min when both are definite); indefinite -> 0. */
static float track_repeat_size(const LpGridTrack *t, float avail) {
    if (t->kind == LP_TRACK_LENGTH) return fmaxf(0.0f, nz(lp_len_resolve(t->len, avail)));
    if (t->kind == LP_TRACK_MINMAX) {
        float mn = (t->min_kind == LP_TRACK_LENGTH) ? lp_len_resolve(t->min_len, avail) : NAN;
        float mx = (t->max_kind == LP_TRACK_LENGTH) ? lp_len_resolve(t->max_len, avail) : NAN;
        if (!isnan(mx)) return fmaxf(0.0f, isnan(mn) ? mx : fmaxf(mn, mx));
        if (!isnan(mn)) return fmaxf(0.0f, mn);
    }
    return 0.0f;
}

static ExpandedTrack make_implicit_col_track(const LpComputedStyle *gs) {
    ExpandedTrack et;
    memset(&et, 0, sizeof(et));
    if (gs && gs->has_grid_auto_cols) {
        et.is_implicit_auto = false;
        et.track = gs->grid_auto_cols;
    } else {
        et.is_implicit_auto = true;
    }
    return et;
}

static size_t expand_grid_tracks(BuildControl *bc, const LpGridTemplate *tpl, float avail_px, float gap_px, ExpandedTrack **out) {
    size_t fixed = tpl ? tpl->count : 0;
    bool has_auto = tpl && tpl->auto_mode != LP_GRID_AUTO_NONE && tpl->auto_count > 0;
    if (!tpl || (fixed == 0 && !has_auto)) {
        ExpandedTrack *arr = build_calloc(bc, 1, sizeof(ExpandedTrack));
        if (arr) arr[0].is_implicit_auto = true;
        *out = arr;
        return arr ? 1 : 0;
    }
    int reps = 0;
    if (has_auto) {
        float fixed_sum = 0.0f, pat_sum = 0.0f;
        for (size_t i = 0; i < fixed; i++) fixed_sum += track_repeat_size(&tpl->tracks[i], avail_px);
        for (size_t i = 0; i < tpl->auto_count; i++) pat_sum += track_repeat_size(&tpl->auto_tracks[i], avail_px);
        reps = lp_grid_auto_repeat_count(avail_px, gap_px, fixed_sum, (int)fixed, pat_sum,
                                         (int)tpl->auto_count, 512);
    }
    size_t total = build_sum(bc,fixed,build_product(bc,(size_t)reps,(has_auto ? tpl->auto_count : 0)));
    ExpandedTrack *arr = build_calloc(bc, total > 0 ? total : 1, sizeof(ExpandedTrack));
    if (!arr) {
        *out = NULL;
        return 0;
    }
    size_t count = 0;
    for (size_t i = 0; i <= fixed; i++) {
        if (has_auto && i == tpl->auto_index) {
            for (int r = 0; r < reps; r++) {
                for (size_t k = 0; k < tpl->auto_count; k++) {
                    arr[count].in_auto = true;
                    arr[count].track = tpl->auto_tracks[k];
                    count++;
                }
            }
        }
        if (i < fixed) {
            arr[count].track = tpl->tracks[i];
            count++;
        }
    }
    if (count == 0) {
        arr[0].is_implicit_auto = true;
        count = 1;
    }
    *out = arr;
    return count;
}

static size_t expand_grid_cols(BuildControl *bc, const LpComputedStyle *gs, float avail_px, float gap_px, ExpandedTrack **out) {
    size_t c = expand_grid_tracks(bc, &gs->grid_cols, avail_px, gap_px, out);
    bool no_explicit = gs->grid_cols.count == 0 && gs->grid_cols.auto_mode == LP_GRID_AUTO_NONE;
    if (no_explicit && *out && c == 1) {
        int area_cols = 1;
        for (size_t a = 0; a < gs->grid_area_count; a++) {
            if (gs->grid_areas[a].c2 - 1 > area_cols) area_cols = gs->grid_areas[a].c2 - 1;
        }
        if (area_cols > 1) {
            ExpandedTrack *na = build_realloc(bc, *out, build_product(bc,(size_t)area_cols,sizeof(ExpandedTrack)));
            if (na) {
                for (int k = 0; k < area_cols; k++) na[k] = make_implicit_col_track(gs);
                *out = na;
                return (size_t)area_cols;
            }
        }
        (*out)[0] = make_implicit_col_track(gs);
    }
    return c;
}

typedef struct {
    int col;
    int col_span;
    int row;
    int row_span;
} GridPlacement;

static bool is_subgrid_axis(const LpLayoutNode *c, bool is_col) {
    if (!c) return false;
    const LpComputedStyle *cs = &c->style;
    if (cs->display != LP_DISP_GRID && cs->display != LP_DISP_INLINE_GRID) return false;
    if ((lp_style_effective_contain(cs) & LP_CONTAIN_LAYOUT) != 0) return false; /* CSS Containment 2 + Chrome 159: contain:layout disables subgrid */
    return is_col ? cs->grid_cols.is_subgrid : cs->grid_rows.is_subgrid;
}

static void grid_line_slot_append(BuildControl *bc, GridLineSlot *slot, const char *name) {
    if (!slot || !name || !*name) return;
    const char **arr = build_realloc(bc, slot->names, build_product(bc, slot->count + 1, sizeof(const char *)));
    if (!arr) return;
    slot->names = arr;
    slot->names[slot->count++] = name;
}

static void grid_line_slot_append_from_tpl(BuildControl *bc, GridLineSlot *slot, const LpGridLineNames *src) {
    if (!slot || !src || src->count == 0) return;
    for (size_t i = 0; i < src->count; i++) {
        if (src->names[i]) grid_line_slot_append(bc, slot, src->names[i]);
    }
}

static void grid_line_map_build(BuildControl *bc,
                                const LpGridTemplate *tpl,
                                const GridLineMap *parent_map,
                                int parent_offset,
                                int track_count,
                                bool is_subgrid,
                                GridLineMap *out) {
    memset(out, 0, sizeof(*out));
    if (track_count < 0) track_count = 0;
    out->track_count = track_count;
    out->slots = build_calloc(bc, (size_t)(track_count + 1), sizeof(GridLineSlot));
    if (!out->slots) { out->track_count = 0; return; }

    /* 1. Inherit parent line names across [parent_offset .. parent_offset + track_count] for subgrid */
    if (is_subgrid && parent_map && parent_map->slots) {
        for (int j = 0; j <= track_count; j++) {
            int p_idx = parent_offset + j;
            if (p_idx >= 0 && p_idx <= parent_map->track_count) {
                const GridLineSlot *ps = &parent_map->slots[p_idx];
                for (size_t k = 0; k < ps->count; k++) {
                    grid_line_slot_append(bc, &out->slots[j], ps->names[k]);
                }
            }
        }
    }

    if (!tpl) return;

    /* 2. Overlay local template line names */
    if (is_subgrid) {
        int n_lines = track_count + 1;
        if (!tpl->subgrid_has_auto_names || tpl->subgrid_auto_count == 0) {
            for (int j = 0; j < n_lines && (size_t)j < tpl->line_names_count; j++) {
                grid_line_slot_append_from_tpl(bc, &out->slots[j], &tpl->line_names[j]);
            }
        } else {
            /* CSS Grid 2 §2.1: expand repeat(auto-fill, [a]...) to fill remaining explicit subgrid lines */
            int exp_total = (int)tpl->line_names_count;
            int auto_idx = (int)tpl->subgrid_auto_index;
            if (auto_idx > exp_total) auto_idx = exp_total;
            int pat_n = (int)tpl->subgrid_auto_count;
            int avail = n_lines - exp_total;
            int reps = (avail > 0 && pat_n > 0) ? (avail / pat_n) : 0;
            int dst = 0;
            for (int j = 0; j < auto_idx && dst < n_lines; j++, dst++) {
                grid_line_slot_append_from_tpl(bc, &out->slots[dst], &tpl->line_names[j]);
            }
            for (int r = 0; r < reps && dst < n_lines; r++) {
                for (int k = 0; k < pat_n && dst < n_lines; k++, dst++) {
                    grid_line_slot_append_from_tpl(bc, &out->slots[dst], &tpl->subgrid_auto_names[k]);
                }
            }
            for (int j = auto_idx; j < exp_total && dst < n_lines; j++, dst++) {
                grid_line_slot_append_from_tpl(bc, &out->slots[dst], &tpl->line_names[j]);
            }
        }
    } else if (tpl->line_names && tpl->line_names_count > 0) {
        int n_lines = track_count + 1;
        for (int j = 0; j < n_lines && (size_t)j < tpl->line_names_count; j++) {
            grid_line_slot_append_from_tpl(bc, &out->slots[j], &tpl->line_names[j]);
        }
    }
}

static void grid_line_map_free(BuildControl *bc, GridLineMap *m) {
    if (!m || !m->slots) return;
    for (int i = 0; i <= m->track_count; i++) {
        if (m->slots[i].names) build_free(bc, m->slots[i].names);
    }
    build_free(bc, m->slots);
    m->slots = NULL;
    m->track_count = 0;
}

static bool grid_slot_has_name(const GridLineSlot *slot, const char *name) {
    if (!slot || !name) return false;
    for (size_t i = 0; i < slot->count; i++) {
        if (slot->names[i] && strcmp(slot->names[i], name) == 0) return true;
    }
    return false;
}

static int grid_find_named_line(const GridLineMap *lmap, const LpComputedStyle *gs,
                                bool is_col, const char *name, int32_t nth, bool is_end) {
    if (!name || !*name) return -1;
    int target = nth == 0 ? 1 : (nth > 0 ? nth : -nth);
    if (lmap && lmap->slots) {
        if (nth >= 0) {
            int seen = 0;
            for (int i = 0; i <= lmap->track_count; i++) {
                if (grid_slot_has_name(&lmap->slots[i], name)) {
                    if (++seen == target) return i;
                }
            }
        } else {
            int seen = 0;
            for (int i = lmap->track_count; i >= 0; i--) {
                if (grid_slot_has_name(&lmap->slots[i], name)) {
                    if (++seen == target) return i;
                }
            }
        }
    }
    /* Implicit <area>-start / <area>-end line names from grid-template-areas */
    if (gs && gs->grid_areas && nth == 1) {
        size_t nlen = strlen(name);
        for (size_t a = 0; a < gs->grid_area_count; a++) {
            const LpGridArea *ga = &gs->grid_areas[a];
            if (!ga->name) continue;
            size_t alen = strlen(ga->name);
            if (strcmp(ga->name, name) == 0) {
                return is_col ? (is_end ? ga->c2 - 1 : ga->c1 - 1)
                              : (is_end ? ga->r2 - 1 : ga->r1 - 1);
            }
            if (nlen == alen + 6 && strncmp(name, ga->name, alen) == 0 && strcmp(name + alen, "-start") == 0) {
                return is_col ? ga->c1 - 1 : ga->r1 - 1;
            }
            if (nlen == alen + 4 && strncmp(name, ga->name, alen) == 0 && strcmp(name + alen, "-end") == 0) {
                return is_col ? ga->c2 - 1 : ga->r2 - 1;
            }
        }
    }
    return -1;
}

static int grid_find_span_named_line(const GridLineMap *lmap, int anchor, const char *name, int32_t nth, bool forward) {
    int target = nth >= 1 ? nth : 1;
    if (!lmap || !lmap->slots || !name) return forward ? (anchor + target) : (anchor - target);
    int seen = 0;
    if (forward) {
        for (int i = anchor + 1; i <= lmap->track_count; i++) {
            if (grid_slot_has_name(&lmap->slots[i], name)) {
                if (++seen == target) return i;
            }
        }
        return lmap->track_count;
    } else {
        for (int i = anchor - 1; i >= 0; i--) {
            if (grid_slot_has_name(&lmap->slots[i], name)) {
                if (++seen == target) return i;
            }
        }
        return 0;
    }
}

static int grid_line_idx(int32_t line, int count) {
    return line > 0 ? (line - 1) : (count + 1 + line);
}

static void grid_resolve_line_pair(const GridLineMap *lmap, const LpComputedStyle *gs,
                                   bool is_col, int explicit_N, bool is_subgrid,
                                   int32_t line_s, int32_t line_e, int32_t span_val,
                                   const char *name_s, const char *name_e,
                                   bool is_span_s, bool is_span_e,
                                   int *out_start, int *out_span) {
    int start = -1;
    int span = span_val > 1 ? span_val : 1;

    bool def_s = !is_span_s && (line_s != 0 || name_s != NULL);
    bool def_e = !is_span_e && (line_e != 0 || name_e != NULL);

    int a = -1, b = -1;
    if (def_s) {
        if (name_s) a = grid_find_named_line(lmap, gs, is_col, name_s, line_s, false);
        else a = grid_line_idx(line_s, explicit_N);
        if (a < 0) {
            if (name_s && is_subgrid) a = explicit_N;
            else if (!name_s) a = 0;
        }
    }
    if (def_e) {
        if (name_e) b = grid_find_named_line(lmap, gs, is_col, name_e, line_e, true);
        else b = grid_line_idx(line_e, explicit_N);
        if (b < 0) {
            if (name_e && is_subgrid) b = explicit_N;
            else if (!name_e) b = 0;
        }
    }

    if (def_s && def_e && a >= 0 && b >= 0) {
        if (b < a) { int t = a; a = b; b = t; }
        start = a;
        span = (b - a) > 1 ? (b - a) : 1;
    } else if (def_s && a >= 0) {
        start = a;
        if (is_span_e && name_e) {
            int eb = grid_find_span_named_line(lmap, a, name_e, line_e, true);
            span = (eb - a) > 1 ? (eb - a) : 1;
        }
    } else if (def_e && b >= 0) {
        if (is_span_s && name_s) {
            int sa = grid_find_span_named_line(lmap, b, name_s, line_s, false);
            start = sa;
            span = (b - sa) > 1 ? (b - sa) : 1;
        } else {
            start = b - span;
            if (start < 0) start = 0;
        }
    }

    /* CSS Grid 2 §2.2: Subgridded axes have NO implicit tracks; clamp all placements into [0 .. explicit_N). */
    if (is_subgrid && explicit_N >= 1) {
        if (start >= 0) {
            if (start >= explicit_N) {
                start = explicit_N - 1;
                span = 1;
            }
            if (start + span > explicit_N) {
                span = explicit_N - start;
            }
            if (span < 1) span = 1;
        } else {
            if (span > explicit_N) span = explicit_N;
            if (span < 1) span = 1;
        }
    }

    *out_start = start;
    *out_span = span;
}

static bool grid_cell_free(const uint8_t *occ, int occ_rows, int C, int row, int col, int c_span, int r_span) {
    for (int r = row; r < row + r_span; r++) {
        if (r >= occ_rows) continue;
        for (int c = col; c < col + c_span; c++) {
            if (c < C && occ[r * C + c]) return false;
        }
    }
    return true;
}

static void ensure_grid_cols(BuildControl *bc, const LpComputedStyle *gs,
                             ExpandedTrack **io_tracks,
                             int *io_C,
                             uint8_t **io_occ,
                             int occ_rows,
                             int need_C) {
    if (need_C <= *io_C) return;
    if(need_C>0 && occ_rows>INT_MAX/need_C) { build_fail(bc,LP_NATIVE_RESOURCE_FAILURE); return; }
    if (need_C > 512) need_C = 512;
    int old_C = *io_C;
    if (io_tracks && *io_tracks) {
        ExpandedTrack *nt = build_realloc(bc, *io_tracks, build_product(bc,(size_t)need_C,sizeof(ExpandedTrack)));
        if (!nt) return;
        for (int k = old_C; k < need_C; k++) nt[k] = make_implicit_col_track(gs);
        *io_tracks = nt;
    }
    if (io_occ && *io_occ && occ_rows > 0) {
        uint8_t *nocc = build_calloc(bc, build_product(bc,(size_t)occ_rows,(size_t)need_C), 1);
        if (!nocc) return;
        for (int r = 0; r < occ_rows; r++) {
            memcpy(nocc + (size_t)(r * need_C), (*io_occ) + (size_t)(r * old_C), (size_t)old_C);
        }
        build_free(bc, *io_occ);
        *io_occ = nocc;
    }
    *io_C = need_C;
}

static void grid_mark_cells(BuildControl *bc, uint8_t **occ, int *occ_rows, int C, int row, int col, int c_span, int r_span) {
    if(row<0 || r_span<0 || row>INT_MAX-r_span-8 || C<1 || row+r_span>INT_MAX/C-8) { build_fail(bc,LP_NATIVE_RESOURCE_FAILURE); return; }
    int need_rows = row + r_span;
    if (need_rows > *occ_rows) {
        int new_rows = need_rows + 8;
        uint8_t *na = build_realloc(bc, *occ, build_product(bc,(size_t)new_rows,(size_t)C));
        if (!na) return;
        memset(na + (*occ_rows * C), 0, (size_t)((new_rows - *occ_rows) * C));
        *occ = na;
        *occ_rows = new_rows;
    }
    for (int r = row; r < row + r_span; r++) {
        for (int c = col; c < col + c_span && c < C; c++) {
            (*occ)[r * C + c] = 1;
        }
    }
}

static const LpGridArea *lookup_grid_area(const LpComputedStyle *gs, const char *name) {
    if (!gs || !name || !*name || !gs->grid_areas) return NULL;
    for (size_t i = 0; i < gs->grid_area_count; i++) {
        if (gs->grid_areas[i].name && strcmp(gs->grid_areas[i].name, name) == 0) {
            return &gs->grid_areas[i];
        }
    }
    return NULL;
}

static GridPlacement *place_grid_items_ex(BuildControl *bc, const LpComputedStyle *gs,
                                          LpLayoutNode **items,
                                          size_t item_count,
                                          ExpandedTrack **io_tracks,
                                          int *io_C,
                                          const GridLineMap *col_lmap,
                                          const GridLineMap *row_lmap,
                                          bool col_subgrid,
                                          bool row_subgrid,
                                          int subgrid_R) {
    if (item_count == 0) return NULL;
    GridPlacement *out = build_calloc(bc, item_count, sizeof(GridPlacement));
    if (!out) return NULL;

    int C = *io_C;
    if (C < 1) C = 1;
    int explicit_C = C;
    int explicit_R = row_subgrid ? (subgrid_R > 0 ? subgrid_R : 1) : (int)gs->grid_rows.count;
    if (!row_subgrid) {
        for (size_t a = 0; a < gs->grid_area_count; a++) {
            if (gs->grid_areas[a].r2 - 1 > explicit_R) explicit_R = gs->grid_areas[a].r2 - 1;
        }
    }
    if (explicit_R < 1) explicit_R = 1;

    uint8_t *occ = NULL;
    int occ_rows = 0;
    int cur_row = 0;
    int cur_col = 0;
    int flow_rows = explicit_R;
    if (!row_subgrid) {
        for (size_t i = 0; i < item_count; i++) {
            const LpComputedStyle *is = &items[i]->style;
            const LpGridArea *ga = lookup_grid_area(gs, is->grid_area);
            if (ga) {
                if (ga->r2 - 1 > flow_rows) flow_rows = ga->r2 - 1;
                continue;
            }
            if (!is->grid_row_end_name && is->grid_row_end > flow_rows) flow_rows = is->grid_row_end - 1;
            if (!is->grid_row_start_name && is->grid_row_start > flow_rows) flow_rows = is->grid_row_start;
        }
    }

    /* Reserve definite placements before searching for automatic cells (CSS Grid 1 §8.5). */
    for (int phase = 0; phase < 3; phase++) {
        for (size_t i = 0; i < item_count; i++) {
            const LpComputedStyle *s = &items[i]->style;
            const LpGridArea *ga = lookup_grid_area(gs, s->grid_area);

            int c_start = -1;
            int span = s->grid_col_span > 1 ? s->grid_col_span : 1;
            int r_start = -1;
            int r_span = s->grid_row_span > 1 ? s->grid_row_span : 1;

            if (ga) {
                c_start = ga->c1 > 0 ? ga->c1 - 1 : 0;
                span = (ga->c2 - ga->c1) > 1 ? (ga->c2 - ga->c1) : 1;
                r_start = ga->r1 > 0 ? ga->r1 - 1 : 0;
                r_span = (ga->r2 - ga->r1) > 1 ? (ga->r2 - ga->r1) : 1;
                if (col_subgrid) {
                    if (c_start >= explicit_C) { c_start = explicit_C - 1; span = 1; }
                    if (c_start + span > explicit_C) span = explicit_C - c_start;
                    if (span < 1) span = 1;
                }
                if (row_subgrid) {
                    if (r_start >= explicit_R) { r_start = explicit_R - 1; r_span = 1; }
                    if (r_start + r_span > explicit_R) r_span = explicit_R - r_start;
                    if (r_span < 1) r_span = 1;
                }
            } else {
                grid_resolve_line_pair(col_lmap, gs, true, explicit_C, col_subgrid,
                                       s->grid_col_start, s->grid_col_end, s->grid_col_span,
                                       s->grid_col_start_name, s->grid_col_end_name,
                                       s->grid_col_start_is_span, s->grid_col_end_is_span,
                                       &c_start, &span);
                grid_resolve_line_pair(row_lmap, gs, false, explicit_R, row_subgrid,
                                       s->grid_row_start, s->grid_row_end, s->grid_row_span,
                                       s->grid_row_start_name, s->grid_row_end_name,
                                       s->grid_row_start_is_span, s->grid_row_end_is_span,
                                       &r_start, &r_span);
            }

            bool definite_col = c_start >= 0;
            bool definite_row = r_start >= 0;
            int item_phase = (definite_col && definite_row) ? 0 :
                ((gs->grid_auto_flow_column ? definite_col : definite_row) ? 1 : 2);
            if (item_phase != phase) continue;

            if (!col_subgrid) {
                if (c_start >= 0 && c_start + span > C) {
                    ensure_grid_cols(bc, gs, io_tracks, &C, &occ, occ_rows, c_start + span);
                } else if (span > C) {
                    ensure_grid_cols(bc, gs, io_tracks, &C, &occ, occ_rows, span);
                }
            }
            if (span > C) span = C;

            int row = 0, col = 0;
            if (r_start >= 0 && c_start >= 0) {
                row = r_start;
                col = c_start;
            } else if (r_start >= 0) {
                row = r_start;
                col = (!gs->grid_auto_flow_dense && !gs->grid_auto_flow_column && r_start == cur_row) ? cur_col : 0;
                while (true) {
                    if (col + span > C) {
                        if (col_subgrid) {
                            col = C - span;
                            if (col < 0) col = 0;
                            break;
                        }
                        ensure_grid_cols(bc, gs, io_tracks, &C, &occ, occ_rows, col + span);
                    }
                    if (grid_cell_free(occ, occ_rows, C, row, col, span, r_span)) break;
                    col++;
                }
                if (!gs->grid_auto_flow_dense && !gs->grid_auto_flow_column) {
                    cur_row = row;
                    cur_col = col + span;
                }
            } else if (c_start >= 0) {
                if (gs->grid_auto_flow_dense) {
                    row = 0;
                } else {
                    row = c_start < cur_col ? (cur_row + 1) : cur_row;
                }
                while (!grid_cell_free(occ, occ_rows, C, row, c_start, span, r_span)) {
                    if (row_subgrid && row + r_span >= explicit_R) break;
                    row++;
                }
                if (row_subgrid && row + r_span > explicit_R) {
                    row = explicit_R - r_span;
                    if (row < 0) row = 0;
                }
                col = c_start;
                if (!gs->grid_auto_flow_dense) {
                    cur_row = row;
                    cur_col = c_start + span;
                }
            } else if (gs->grid_auto_flow_column) {
                row = gs->grid_auto_flow_dense ? 0 : cur_row;
                col = gs->grid_auto_flow_dense ? 0 : cur_col;
                while (true) {
                    if (row + r_span > flow_rows) {
                        row = 0;
                        col++;
                        if (col_subgrid && col + span > C) {
                            col = C - span;
                            if (col < 0) col = 0;
                            row = flow_rows - r_span;
                            if (row < 0) row = 0;
                            break;
                        }
                        continue;
                    }
                    if (col + span > C) {
                        if (col_subgrid) {
                            col = C - span;
                            if (col < 0) col = 0;
                            break;
                        }
                        ensure_grid_cols(bc, gs, io_tracks, &C, &occ, occ_rows, col + span);
                    }
                    if (col + span <= C && grid_cell_free(occ, occ_rows, C, row, col, span, r_span)) break;
                    row++;
                }
                if (!gs->grid_auto_flow_dense) {
                    cur_row = row + r_span;
                    cur_col = col;
                }
            } else {
                row = gs->grid_auto_flow_dense ? 0 : cur_row;
                col = gs->grid_auto_flow_dense ? 0 : cur_col;
                while (true) {
                    if (col + span > C) {
                        row++;
                        col = 0;
                        if (row_subgrid && row + r_span > explicit_R) {
                            row = explicit_R - r_span;
                            if (row < 0) row = 0;
                            col = C - span;
                            if (col < 0) col = 0;
                            break;
                        }
                        continue;
                    }
                    if (grid_cell_free(occ, occ_rows, C, row, col, span, r_span)) break;
                    col++;
                }
                if (row_subgrid && row + r_span > explicit_R) {
                    row = explicit_R - r_span;
                    if (row < 0) row = 0;
                }
                if (!gs->grid_auto_flow_dense) {
                    cur_row = row;
                    cur_col = col + span;
                }
            }

            grid_mark_cells(bc, &occ, &occ_rows, C, row, col, span, r_span);
            out[i] = (GridPlacement){ col, span, row, r_span };
        }
    }

    build_free(bc, occ);
    *io_C = C;
    return out;
}

static void track_min_max(const LpGridTrack *t,
                          LpTrackKind *mn_k, LpCssLength *mn_l,
                          LpTrackKind *mx_k, LpCssLength *mx_l, float *mx_fr) {
    *mx_fr = 0.0f;
    if (t->kind == LP_TRACK_MINMAX) {
        *mn_k = t->min_kind;
        *mn_l = t->min_len;
        *mx_k = t->max_kind;
        *mx_l = t->max_len;
        *mx_fr = t->max_fr;
    } else if (t->kind == LP_TRACK_FR) {
        *mn_k = LP_TRACK_AUTO;
        *mn_l = lp_len_auto();
        *mx_k = LP_TRACK_FR;
        *mx_l = lp_len_auto();
        *mx_fr = t->fr;
    } else {
        *mn_k = t->kind;
        *mn_l = t->len;
        *mx_k = t->kind;
        *mx_l = t->len;
    }
}

typedef struct {
    int   col;
    int   span;
    float min_w;
    float max_w;
} GridSpanContrib;

static void push_span_contrib(BuildControl *bc, GridSpanContrib **arr, size_t *cnt, size_t *cap,
                              int col, int span, float min_w, float max_w) {
    if (*cnt >= *cap) {
        size_t ncap = (*cap == 0) ? 8 : (*cap * 2);
        GridSpanContrib *na = build_realloc(bc, *arr, build_product(bc, ncap, sizeof(GridSpanContrib)));
        if (!na) return;
        *arr = na;
        *cap = ncap;
    }
    (*arr)[(*cnt)++] = (GridSpanContrib){ col, span, min_w, max_w };
}

static void collect_subgrid_col_contribs(BuildControl *bc, LayoutCtx *ctx,
                                         LpLayoutNode *sub,
                                         int parent_col_offset, int span_N,
                                         float parent_cgap,
                                         const GridLineMap *parent_col_lmap,
                                         float acc_start_mbp, float acc_end_mbp,
                                         float *min_c, float *max_c, int C,
                                         GridSpanContrib **spans, size_t *span_cnt, size_t *span_cap,
                                         float cw, int depth) {
    if (!sub || span_N < 1 || parent_col_offset < 0 || parent_col_offset + span_N > C) return;

    float cb_basis = isnan(cw) ? 0.0f : cw;
    float m[4], pad[4];
    get_margins(sub, cb_basis, m);
    get_padding(sub, cb_basis, pad);
    float sub_start_mbp = m[3] + eff_border_left(sub) + pad[3];
    float sub_end_mbp   = m[1] + eff_border_right(sub) + pad[1];
    float total_start = acc_start_mbp + sub_start_mbp;
    float total_end   = acc_end_mbp + sub_end_mbp;

    /* Empty subgrid or edge tracks still reserve the subgrid's own start/end MBP */
    if (span_N == 1) {
        float both = fmaxf(0.0f, total_start + total_end);
        min_c[parent_col_offset] = fmaxf(min_c[parent_col_offset], both);
        max_c[parent_col_offset] = fmaxf(max_c[parent_col_offset], both);
    } else {
        min_c[parent_col_offset] = fmaxf(min_c[parent_col_offset], fmaxf(0.0f, total_start));
        max_c[parent_col_offset] = fmaxf(max_c[parent_col_offset], fmaxf(0.0f, total_start));
        int last_c = parent_col_offset + span_N - 1;
        min_c[last_c] = fmaxf(min_c[last_c], fmaxf(0.0f, total_end));
        max_c[last_c] = fmaxf(max_c[last_c], fmaxf(0.0f, total_end));
    }

    if ((lp_style_effective_contain(&sub->style) & (LP_CONTAIN_SIZE | LP_CONTAIN_INLINE_SIZE)) != 0 ||
        (sub->style.container_type & LP_CONTAINER_SIZE_MASK) != 0u || depth >= 16) return;

    GridLineMap sub_col_lmap, sub_row_lmap;
    grid_line_map_build(bc, &sub->style.grid_cols, parent_col_lmap, parent_col_offset, span_N, true, &sub_col_lmap);
    grid_line_map_build(bc, &sub->style.grid_rows, NULL, 0, (int)sub->style.grid_rows.count, false, &sub_row_lmap);

    LpLayoutNode **sub_items = NULL;
    size_t sub_cnt = collect_in_flow(bc, sub, &sub_items);
    if (sub_cnt > 1) qsort(sub_items, sub_cnt, sizeof(LpLayoutNode *), cmp_by_order);

    int sub_C = span_N;
    GridPlacement *sub_pl = place_grid_items_ex(bc, &sub->style, sub_items, sub_cnt, NULL, &sub_C,
                                                &sub_col_lmap, &sub_row_lmap, true, false, 0);

    float sub_cgap = sub->style.has_column_gap ? col_gap_px(&sub->style, cb_basis) : parent_cgap;
    float gap_delta = 0.5f * (sub_cgap - parent_cgap);

    for (size_t k = 0; k < sub_cnt; k++) {
        int lc = sub_pl[k].col;
        int lspan = sub_pl[k].col_span;
        int pc = parent_col_offset + lc;
        if (pc < 0 || pc + lspan > C) continue;
        float el = (lc == 0) ? total_start : gap_delta;
        float er = (lc + lspan == span_N) ? total_end : gap_delta;

        if (is_subgrid_axis(sub_items[k], true)) {
            collect_subgrid_col_contribs(bc, ctx, sub_items[k], pc, lspan, sub_cgap, &sub_col_lmap,
                                         el, er, min_c, max_c, C, spans, span_cnt, span_cap, cw, depth + 1);
        } else {
            float imin = fmaxf(0.0f, outer_intrinsic(bc, ctx, sub_items[k], false) + el + er);
            float imax = fmaxf(0.0f, outer_intrinsic(bc, ctx, sub_items[k], true) + el + er);
            if (lspan == 1) {
                min_c[pc] = fmaxf(min_c[pc], imin);
                max_c[pc] = fmaxf(max_c[pc], imax);
            } else {
                push_span_contrib(bc, spans, span_cnt, span_cap, pc, lspan, imin, imax);
            }
        }
    }

    build_free(bc, sub_pl);
    build_free(bc, sub_items);
    grid_line_map_free(bc, &sub_row_lmap);
    grid_line_map_free(bc, &sub_col_lmap);
}

static float *size_grid_columns_ex(BuildControl *bc, LayoutCtx *ctx,
                                   const ExpandedTrack *tracks,
                                   int C,
                                   LpLayoutNode **items,
                                   size_t item_count,
                                   const GridPlacement *pl,
                                   const GridLineMap *col_lmap,
                                   float cw,
                                   float gap,
                                   bool intrinsic_max,
                                   bool intrinsic_mode) {
    float *base = build_calloc(bc, (size_t)C, sizeof(float));
    float *limit = build_calloc(bc, (size_t)C, sizeof(float));
    float *fr = build_calloc(bc, (size_t)C, sizeof(float));
    bool  *flex = build_calloc(bc, (size_t)C, sizeof(bool));
    bool  *auto_max = build_calloc(bc, (size_t)C, sizeof(bool));
    bool  *intr_min = build_calloc(bc, (size_t)C, sizeof(bool));
    bool  *intr_max = build_calloc(bc, (size_t)C, sizeof(bool));
    float *min_c = build_calloc(bc, (size_t)C, sizeof(float));
    float *max_c = build_calloc(bc, (size_t)C, sizeof(float));
    float *size = build_calloc(bc, (size_t)C, sizeof(float));

    GridSpanContrib *spans = NULL;
    size_t span_cnt = 0, span_cap = 0;

    if (LP_BC_FAILED(bc) || !base || !limit || !fr || !flex || !auto_max ||
        !intr_min || !intr_max || !min_c || !max_c || !size) goto cleanup;

    for (size_t i = 0; i < item_count; i++) {
        if (is_subgrid_axis(items[i], true)) {
            collect_subgrid_col_contribs(bc, ctx, items[i], pl[i].col, pl[i].col_span,
                                         gap, col_lmap, 0.0f, 0.0f,
                                         min_c, max_c, C, &spans, &span_cnt, &span_cap, cw, 0);
            if (LP_BC_FAILED(bc)) goto cleanup;
            continue;
        }
        int col = pl[i].col;
        if (pl[i].col_span == 1) {
            min_c[col] = fmaxf(min_c[col], outer_intrinsic(bc, ctx, items[i], false));
            max_c[col] = fmaxf(max_c[col], outer_intrinsic(bc, ctx, items[i], true));
        } else {
            push_span_contrib(bc, &spans, &span_cnt, &span_cap, col, pl[i].col_span,
                              outer_intrinsic(bc, ctx, items[i], false),
                              outer_intrinsic(bc, ctx, items[i], true));
        }
        if (LP_BC_FAILED(bc)) goto cleanup;
    }

    for (int i = 0; i < C; i++) {
        if (tracks[i].is_implicit_auto) {
            base[i] = min_c[i];
            limit[i] = fmaxf(base[i], max_c[i]);
            auto_max[i] = true;
            intr_min[i] = true;
            intr_max[i] = true;
            continue;
        }
        LpTrackKind mn_k, mx_k;
        LpCssLength mn_l, mx_l;
        float mx_fr = 0.0f;
        track_min_max(&tracks[i].track, &mn_k, &mn_l, &mx_k, &mx_l, &mx_fr);

        if (mn_k == LP_TRACK_LENGTH) {
            float r = lp_len_resolve(mn_l, cw);
            base[i] = isnan(r) ? min_c[i] : fmaxf(0.0f, r);
            if (isnan(r)) intr_min[i] = true;
        } else if (mn_k == LP_TRACK_MAX_CONTENT) {
            base[i] = max_c[i];
            intr_min[i] = true;
        } else {
            base[i] = min_c[i];
            intr_min[i] = true;
        }

        if (mx_k == LP_TRACK_FR) {
            flex[i] = true;
            fr[i] = mx_fr;
            limit[i] = base[i];
        } else if (mx_k == LP_TRACK_LENGTH) {
            float r = lp_len_resolve(mx_l, cw);
            limit[i] = isnan(r) ? fmaxf(base[i], max_c[i]) : fmaxf(base[i], r);
            if (isnan(r)) intr_max[i] = true;
        } else if (mx_k == LP_TRACK_MIN_CONTENT) {
            limit[i] = fmaxf(base[i], min_c[i]);
            intr_max[i] = true;
        } else {
            limit[i] = fmaxf(base[i], max_c[i]);
            auto_max[i] = (mx_k == LP_TRACK_AUTO);
            intr_max[i] = true;
        }
    }

    /* CSS Grid 1 §11.5.3: distribute multi-column spanning item contributions across spanned intrinsic tracks */
    for (size_t s = 0; s < span_cnt; s++) {
        int c0 = spans[s].col;
        int c1 = c0 + spans[s].span;
        if (c0 < 0) c0 = 0;
        if (c1 > C) c1 = C;
        if (c1 <= c0) continue;
        float spanned_gap = gap * (float)(c1 - c0 - 1);

        float cur_b = spanned_gap;
        int n_b = 0;
        for (int k = c0; k < c1; k++) {
            cur_b += base[k];
            if (intr_min[k]) n_b++;
        }
        float def_b = spans[s].min_w - cur_b;
        if (def_b > 0.001f && n_b > 0) {
            float add = def_b / (float)n_b;
            for (int k = c0; k < c1; k++) {
                if (intr_min[k]) {
                    base[k] += add;
                    if (limit[k] < base[k]) limit[k] = base[k];
                }
            }
        }

        float cur_l = spanned_gap;
        int n_l = 0;
        for (int k = c0; k < c1; k++) {
            cur_l += limit[k];
            if (intr_max[k]) n_l++;
        }
        float def_l = spans[s].max_w - cur_l;
        if (def_l > 0.001f && n_l > 0) {
            float add = def_l / (float)n_l;
            for (int k = c0; k < c1; k++) {
                if (intr_max[k]) {
                    limit[k] += add;
                    if (!tracks[k].is_implicit_auto && tracks[k].track.kind == LP_TRACK_MAX_CONTENT) {
                        base[k] = fmaxf(base[k], limit[k]);
                    }
                }
            }
        }
    }

    memcpy(size, base, (size_t)C * sizeof(float));
    if (intrinsic_mode) {
        float fr_unit = 0.0f;
        for (size_t i = 0; i < item_count; i++) {
            if (is_subgrid_axis(items[i], true)) continue;
            int col = pl[i].col;
            if (pl[i].col_span == 1 && flex[col] && fr[col] > 0.0f) {
                float contrib = outer_intrinsic(bc, ctx, items[i], intrinsic_max);
                if (LP_BC_FAILED(bc)) goto cleanup;
                fr_unit = fmaxf(fr_unit, contrib / fr[col]);
            }
        }
        for (int i = 0; i < C; i++) {
            if (flex[i]) size[i] = intrinsic_max ? fmaxf(base[i], fr_unit * fr[i]) : base[i];
            else size[i] = intrinsic_max ? limit[i] : base[i];
        }
        goto cleanup;
    }

    {
        float avail = cw - gap * (float)(C - 1);
        float sum_base = 0.0f;
        for (int i = 0; i < C; i++) sum_base += size[i];
        float free_sp = avail - sum_base;

        for (int pass = 0; pass < C && free_sp > 0.001f; pass++) {
            int growable = 0;
            for (int i = 0; i < C; i++) if (!flex[i] && size[i] < limit[i]) growable++;
            if (growable == 0) break;
            float share = free_sp / (float)growable;
            for (int i = 0; i < C; i++) {
                if (flex[i] || size[i] >= limit[i]) continue;
                float g = fminf(share, limit[i] - size[i]);
                size[i] += g;
                free_sp -= g;
            }
        }

        bool any_flex = false;
        for (int i = 0; i < C; i++) if (flex[i]) { any_flex = true; break; }
        if (any_flex) {
            float leftover = avail;
            for (int i = 0; i < C; i++) if (!flex[i]) leftover -= size[i];
            bool *inflex = build_calloc(bc, (size_t)C, sizeof(bool));
            if (!inflex) goto cleanup;
            float hyp = 0.0f;
            for (int pass = 0; pass <= C; pass++) {
                float sum_fr = 0.0f;
                float space = leftover;
                for (int i = 0; i < C; i++) {
                    if (!flex[i]) continue;
                    if (inflex[i]) space -= base[i];
                    else sum_fr += fr[i];
                }
                hyp = sum_fr > 0.0f ? (fmaxf(0.0f, space) / fmaxf(1.0f, sum_fr)) : 0.0f;
                bool changed = false;
                for (int i = 0; i < C; i++) {
                    if (flex[i] && !inflex[i] && base[i] > hyp * fr[i]) {
                        inflex[i] = true;
                        changed = true;
                    }
                }
                if (!changed) break;
            }
            for (int i = 0; i < C; i++) {
                if (flex[i]) size[i] = inflex[i] ? base[i] : fmaxf(base[i], hyp * fr[i]);
            }
            build_free(bc, inflex);
        } else if (free_sp > 0.001f) {
            int autos = 0;
            for (int i = 0; i < C; i++) if (auto_max[i]) autos++;
            if (autos > 0) {
                for (int i = 0; i < C; i++) if (auto_max[i]) size[i] += free_sp / (float)autos;
            }
        }
    }

cleanup:
    build_free(bc, spans);
    build_free(bc, intr_min);
    build_free(bc, intr_max);
    build_free(bc, base);
    build_free(bc, limit);
    build_free(bc, fr);
    build_free(bc, flex);
    build_free(bc, auto_max);
    build_free(bc, min_c);
    build_free(bc, max_c);
    if (LP_BC_FAILED(bc)) { build_free(bc, size); return NULL; }
    return size;
}

/* ---- Intrinsic Sizing ------------------------------------------------------------------------ */

/* Advance of one collapsible space (incl. letter-spacing and word-spacing) in this style: w("X X") - w("XX"). */
static float space_advance_tm(BuildControl *bc, LpTextMeasurer *tm, const LpComputedStyle *s) {
    LpComputedStyle sp = *s;
    sp.text_indent = lp_len_px(0.0f);
    LpTextMetrics a, b;
    build_measure(bc, tm, "X X", &sp, INFINITY, 0, &a);
    build_measure(bc, tm, "XX", &sp, INFINITY, 0, &b);
    return fmaxf(0.0f, a.width - b.width);
}

static float space_advance(BuildControl *bc, LayoutCtx *ctx, const LpComputedStyle *s) {
    return space_advance_tm(bc, ctx->tm, s);
}

static float compute_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, bool is_max, bool use_own_size) {
    const LpComputedStyle *s = &n->style;
    float pb = pad_border_h(n, NAN);
    float content = 0.0f;

    if (is_table(s)) {
        float tbl_bb = table_intrinsic(bc, ctx, n, is_max);
        if (use_own_size && is_abs_len(s->width)) {
            float spec = to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->width, 0.0f)), true, 0.0f);
            float min_tbl = is_max ? table_intrinsic(bc, ctx, n, false) : tbl_bb;
            tbl_bb = fmaxf(spec, min_tbl);
        }
        if (!use_own_size) return tbl_bb;
        float mn = is_abs_len(s->min_width)
            ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->min_width, 0.0f)), true, 0.0f)
            : 0.0f;
        float mx = is_abs_len(s->max_width)
            ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->max_width, 0.0f)), true, 0.0f)
            : INFINITY;
        return fmaxf(mn, fminf(mx, tbl_bb));
    }

    if (is_ruby(s) && !lp_wm_is_vertical(s->writing_mode)) {
        float rb_bb = ruby_intrinsic(bc, ctx, n, is_max);
        if (use_own_size && is_abs_len(s->width)) {
            rb_bb = to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->width, 0.0f)), true, 0.0f);
        }
        if (!use_own_size) return rb_bb;
        float mn = is_abs_len(s->min_width)
            ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->min_width, 0.0f)), true, 0.0f)
            : 0.0f;
        float mx = is_abs_len(s->max_width)
            ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->max_width, 0.0f)), true, 0.0f)
            : INFINITY;
        return fmaxf(mn, fminf(mx, rb_bb));
    }

    if (use_own_size && is_abs_len(s->width)) {
        content = to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->width, 0.0f)), true, 0.0f) - pb;
    } else if ((s->container_type & LP_CONTAINER_SIZE) != 0u || (lp_style_effective_contain(s) & LP_CONTAIN_SIZE) != 0 ||
               (!lp_wm_is_vertical(s->writing_mode) &&
                ((s->container_type & LP_CONTAINER_INLINE_SIZE) != 0u || (lp_style_effective_contain(s) & LP_CONTAIN_INLINE_SIZE) != 0))) {
        /* CSS Containment 2 + CSS Sizing 4: size/inline-size containment uses contain-intrinsic-width (0 if none). */
        content = lp_style_contain_intrinsic_px(s->contain_intrinsic_width);
    } else if (lp_wm_is_vertical(s->writing_mode) && n->kind != LP_LN_INPUT) {
        content = fmaxf(0.0f, vertical_auto_width(bc, ctx, n, NAN, NAN, NAN) - pb);
    } else if (n->kind == LP_LN_TEXT || (n->kind == LP_LN_BUTTON && n->child_count == 0)) {
        const char *t = n->display_text ? n->display_text : "";
        if (!*t) {
            content = 0.0f;
        } else if (is_max) {
            LpTextMetrics m;
            build_measure(bc, ctx->tm, t, s, INFINITY, 0, &m);
            content = m.width;
        } else {
            content = build_min_content(bc, ctx->tm, t, s);
        }
    } else if (n->kind == LP_LN_INPUT && n->child_count == 0) {
        if (s->field_sizing == LP_FIELD_SIZING_CONTENT) {
            bool has_val = (n->text && *n->text);
            const char *sample = has_val ? n->text : (n->placeholder && *n->placeholder ? n->placeholder : "");
            const LpComputedStyle *ms_base = (!has_val && n->placeholder_style) ? n->placeholder_style : s;
            if (!*sample) {
                /* CSS Basic UI 4 / Chrome 156: empty field-sizing: content control reserves ~1px caret width. */
                content = 1.0f;
            } else if (n->multiline) {
                if (is_max) {
                    LpComputedStyle ms = *ms_base;
                    ms.white_space = LP_WS_PRE;
                    LpTextMetrics m;
                    build_measure(bc, ctx->tm, sample, &ms, INFINITY, 0, &m);
                    content = m.width;
                } else {
                    content = build_min_content(bc, ctx->tm, sample, ms_base);
                }
            } else {
                LpComputedStyle ms = *ms_base;
                ms.white_space = LP_WS_NOWRAP;
                LpTextMetrics m;
                build_measure(bc, ctx->tm, sample, &ms, INFINITY, 0, &m);
                content = m.width;
            }
        } else {
            content = 10.0f * s->font_size;
        }
    } else {
        LpLayoutNode **kids = NULL;
        size_t kcnt = collect_in_flow(bc, n, &kids);
        if (is_flex(s)) {
            bool row = is_row(s);
            float gap = (s->has_column_gap && is_abs_len(s->column_gap)) ? lp_len_resolve(s->column_gap, 0.0f) : 0.0f;
            float sum = 0.0f, best = 0.0f;
            for (size_t i = 0; i < kcnt; i++) {
                float v = flex_contribution(bc, ctx, kids[i], is_max);
                sum += v;
                if (v > best) best = v;
            }
            if (row && kcnt > 0) sum += gap * (float)(kcnt - 1);
            content = row ? ((is_max || !s->flex_wrap) ? sum : best) : best;
        } else if (is_grid(s)) {
            ExpandedTrack *tracks = NULL;
            float gap = (s->has_column_gap && is_abs_len(s->column_gap)) ? lp_len_resolve(s->column_gap, 0.0f) : 0.0f;
            int C = (int)expand_grid_cols(bc, s, NAN, 0.0f, &tracks);
            if (kcnt > 1) qsort(kids, kcnt, sizeof(LpLayoutNode *), cmp_by_order);
            GridLineMap col_lmap, row_lmap;
            grid_line_map_build(bc, &s->grid_cols, NULL, 0, C, false, &col_lmap);
            grid_line_map_build(bc, &s->grid_rows, NULL, 0, (int)s->grid_rows.count, false, &row_lmap);
            GridPlacement *pl = place_grid_items_ex(bc, s, kids, kcnt, &tracks, &C, &col_lmap, &row_lmap, false, false, 0);
            float *sz = size_grid_columns_ex(bc, ctx, tracks, C, kids, kcnt, pl, &col_lmap, NAN, gap, is_max, true);
            float total = C > 1 ? gap * (float)(C - 1) : 0.0f;
            for (int i = 0; i < C; i++) total += sz[i];
            content = total;
            build_free(bc, sz);
            build_free(bc, pl);
            grid_line_map_free(bc, &row_lmap);
            grid_line_map_free(bc, &col_lmap);
            build_free(bc, tracks);
        } else {
            float acc = 0.0f, run = 0.0f;
            for (size_t i = 0; i < kcnt; i++) {
                if (is_inline_level(&kids[i]->style)) {
                    float v = outer_intrinsic(bc, ctx, kids[i], is_max);
                    if (is_max) {
                        run += v;
                        /* A boundary space remains inside a max-content inline run. The
                         * standalone text measurer trims it, so restore its advance here. */
                        const LpLayoutNode *k = kids[i];
                        const char *t = k->display_text;
                        if (k->kind == LP_LN_TEXT && t && *t && i + 1 < kcnt &&
                            is_inline_level(&kids[i + 1]->style) &&
                            (k->style.white_space == LP_WS_NORMAL || k->style.white_space == LP_WS_NOWRAP ||
                             k->style.white_space == LP_WS_PRE_LINE)) {
                            char last = t[strlen(t) - 1];
                            if (last == ' ' || last == '\t' || last == '\n' || last == '\r' || last == '\f') {
                                run += space_advance(bc, ctx, &k->style);
                            }
                        }
                    } else if (v > acc) {
                        acc = v;
                    }
                } else {
                    if (run > acc) acc = run;
                    run = 0.0f;
                    float v = outer_intrinsic(bc, ctx, kids[i], is_max);
                    if (v > acc) acc = v;
                }
            }
            content = fmaxf(acc, run);
        }
        build_free(bc, kids);
    }

    float bb = content + pb;
    if (!use_own_size) return bb;
    float mn = is_abs_len(s->min_width)
        ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->min_width, 0.0f)), true, 0.0f)
        : 0.0f;
    float mx = is_abs_len(s->max_width)
        ? to_border_box(n, fmaxf(0.0f, lp_len_resolve(s->max_width, 0.0f)), true, 0.0f)
        : INFINITY;
    return fmaxf(mn, fminf(mx, bb));
}

static float min_content(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    if (isnan(n->min_content_own_cache)) {
        n->min_content_own_cache = compute_intrinsic(bc, ctx, n, false, true);
    }
    return n->min_content_own_cache;
}

static float min_content_own(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    if (isnan(n->min_content_cache)) {
        n->min_content_cache = compute_intrinsic(bc, ctx, n, false, false);
    }
    return n->min_content_cache;
}

static float max_content(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    if (isnan(n->max_content_cache)) {
        n->max_content_cache = compute_intrinsic(bc, ctx, n, true, true);
    }
    return n->max_content_cache;
}

/* ---- Block & Inline Flow --------------------------------------------------------------------- */

static const LpLayoutNode *first_in_flow_child(const LpLayoutNode *n) {
    for (size_t i = 0; i < n->child_count; i++) {
        const LpLayoutNode *c = n->children[i];
        if (is_displayed(c) && !is_out_of_flow(&c->style) && !c->svg_shape &&
            !c->list_marker_outside && !c->is_table_overlay) return c;
    }
    return NULL;
}

/* CSS 2.1 §8.3.1: top margin of an in-flow block box collapses with its first in-flow block-level
 * child when no top border, top padding, clearance, or new block formatting context separates them. */
static bool is_multicol_container(const LpComputedStyle *s) {
    if (!s) return false;
    if (is_flex(s) || is_grid(s) || is_table(s) || is_ruby(s)) return false;
    return s->column_count > 0 || !lp_len_is_auto(s->column_width);
}

static bool establishes_bfc(const LpLayoutNode *n) {
    if (!n) return false;
    const LpComputedStyle *s = &n->style;
    if (s->tag_kind == LP_TAG_KIND_HTML || s->tag_kind == LP_TAG_KIND_DOCUMENT) return true;
    if (s->display == LP_DISP_FLOW_ROOT || s->display == LP_DISP_INLINE_BLOCK ||
        s->display == LP_DISP_TABLE_CELL || s->display == LP_DISP_TABLE_CAPTION) return true;
    if (is_flex(s) || is_grid(s) || is_table(s) || is_ruby(s) || is_multicol_container(s)) return true;
    if (s->css_float != LP_FLOAT_NONE || is_out_of_flow(s)) return true;
    if ((lp_style_effective_contain(s) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0) return true;
    LpOverflow ox = lp_layout_used_overflow_x(n);
    LpOverflow oy = lp_layout_used_overflow_y(n);
    if ((ox != LP_OVERFLOW_VISIBLE && ox != LP_OVERFLOW_CLIP) ||
        (oy != LP_OVERFLOW_VISIBLE && oy != LP_OVERFLOW_CLIP)) return true;
    if (n->parent && (is_flex(&n->parent->style) || is_grid(&n->parent->style))) return true;
    return false;
}

static bool float_is_right(LpFloat fl, bool container_rtl) {
    if (fl == LP_FLOAT_RIGHT) return true;
    if (fl == LP_FLOAT_LEFT) return false;
    if (fl == LP_FLOAT_INLINE_END) return !container_rtl;
    if (fl == LP_FLOAT_INLINE_START) return container_rtl;
    return false;
}

static uint8_t clear_side_mask(LpClear cl, bool container_rtl) {
    switch (cl) {
    case LP_CLEAR_LEFT:         return LP_FLOAT_CLEAR_LEFT;
    case LP_CLEAR_RIGHT:        return LP_FLOAT_CLEAR_RIGHT;
    case LP_CLEAR_BOTH:         return LP_FLOAT_CLEAR_BOTH;
    case LP_CLEAR_INLINE_START: return container_rtl ? LP_FLOAT_CLEAR_RIGHT : LP_FLOAT_CLEAR_LEFT;
    case LP_CLEAR_INLINE_END:   return container_rtl ? LP_FLOAT_CLEAR_LEFT  : LP_FLOAT_CLEAR_RIGHT;
    default:                    return 0u;
    }
}

static bool can_collapse_top_margin_with_first_child(const LpLayoutNode *n, float cb_w) {
    if (!n || !n->parent || n->style.tag_kind==LP_TAG_KIND_HTML) return false;
    if (is_flex(&n->parent->style) || is_grid(&n->parent->style) || is_table(&n->parent->style) || is_ruby(&n->parent->style)) return false;
    const LpComputedStyle *s = &n->style;
    if (is_out_of_flow(s) || s->css_float != LP_FLOAT_NONE || is_multicol_container(s) ||
        (s->display != LP_DISP_BLOCK && s->display != LP_DISP_LIST_ITEM)) return false;
    if ((lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE&&lp_layout_used_overflow_x(n) != LP_OVERFLOW_CLIP) ||
        (lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE&&lp_layout_used_overflow_y(n) != LP_OVERFLOW_CLIP)) return false;
    if (n->kind != LP_LN_BOX || n->svg_container) return false;
    float pt = fmaxf(0.0f, res_len0(s->padding_top, cb_w));
    if (s->border_top + pt > 1e-5f) return false;
    const LpLayoutNode *c0 = first_in_flow_child(n);
    if (!c0 || is_inline_level(&c0->style) || c0->style.css_float != LP_FLOAT_NONE) return false;
    return true;
}

/* Margin struts retain both extrema: pairwise scalar merging loses
 * information in adjoining groups containing positive and negative margins. */
typedef struct {float positive,negative;} BlockMarginStrut;
static BlockMarginStrut margin_strut(float value){return (BlockMarginStrut){fmaxf(0,value),fminf(0,value)};}
static BlockMarginStrut margin_merge(BlockMarginStrut a,BlockMarginStrut b){return (BlockMarginStrut){fmaxf(a.positive,b.positive),fminf(a.negative,b.negative)};}
static float margin_value(BlockMarginStrut value){return value.positive+value.negative;}
static bool margin_block(const LpLayoutNode *node){
    const LpComputedStyle *style=&node->style;
    return node->parent&&style->tag_kind!=LP_TAG_KIND_HTML&&!is_flex(&node->parent->style)&&!is_grid(&node->parent->style)&&!is_table(&node->parent->style)&&!is_ruby(&node->parent->style)&&
        node->kind==LP_LN_BOX&&!node->svg_container&&(style->display==LP_DISP_BLOCK||style->display==LP_DISP_LIST_ITEM)&&!is_out_of_flow(style)&&
        style->css_float==LP_FLOAT_NONE&&!is_multicol_container(style)&&
        (lp_layout_used_overflow_x(node)==LP_OVERFLOW_VISIBLE||lp_layout_used_overflow_x(node)==LP_OVERFLOW_CLIP)&&
        (lp_layout_used_overflow_y(node)==LP_OVERFLOW_VISIBLE||lp_layout_used_overflow_y(node)==LP_OVERFLOW_CLIP);
}
static void margin_child_basis(const LpLayoutNode *node,float width,float height,float *child_width,float *child_height){
    float margins[4];get_margins(node,width,margins);
    float specified=lp_len_resolve(node->style.width,width);
    float box_width=isnan(specified)?fmaxf(0,width-margins[1]-margins[3]):to_border_box(node,fmaxf(0,specified),true,width);
    float minimum=lp_len_resolve(node->style.min_width,width);
    if(!isnan(minimum))box_width=fmaxf(box_width,to_border_box(node,fmaxf(0,minimum),true,width));
    float maximum=lp_len_resolve(node->style.max_width,width);
    if(!isnan(maximum))box_width=fminf(box_width,to_border_box(node,fmaxf(0,maximum),true,width));
    *child_width=fmaxf(0,box_width-pad_border_h(node,width));
    float h=lp_len_resolve(node->style.height,height);
    *child_height=isnan(h)?NAN:fmaxf(0,clamp_h(node,to_border_box(node,fmaxf(0,h),false,width),width,height)-pad_border_v(node,width));
}
static bool block_margins_through(const LpLayoutNode *,float,float);
static bool block_children_through(const LpLayoutNode *node,float width,float height){
    float cw,ch;margin_child_basis(node,width,height,&cw,&ch);
    for(size_t i=0;i<node->child_count;i++){
        const LpLayoutNode *child=node->children[i];
        if(!is_displayed(child)||is_out_of_flow(&child->style)||child->style.css_float!=LP_FLOAT_NONE||child->svg_shape||child->list_marker_outside||child->is_table_overlay)continue;
        if(!block_margins_through(child,cw,ch))return false;
    }
    return true;
}
static bool block_margins_through(const LpLayoutNode *node,float width,float height){
    if(!margin_block(node)||node->style.aspect_ratio>0)return false;
    if(pad_border_v(node,width)>1e-5f||min_height_of(node,width,height)>1e-5f)return false;
    float specified=lp_len_resolve(node->style.height,height);
    if(!isnan(specified)&&fabsf(specified)>1e-5f)return false;
    return block_children_through(node,width,height);
}
static bool can_collapse_bottom(const LpLayoutNode *node,float width,float height){
    if(!margin_block(node)||node->style.border_bottom+fmaxf(0,res_len0(node->style.padding_bottom,width))>1e-5f)return false;
    if(!lp_len_is_auto(node->style.height)&&!isnan(lp_len_resolve(node->style.height,height)))return false;
    if(min_height_of(node,width,height)>1e-5f&&block_children_through(node,width,height))return false;
    return true;
}
static BlockMarginStrut block_margin_top(const LpLayoutNode *,float,float);
static BlockMarginStrut block_margin_bottom(const LpLayoutNode *,float,float);
static BlockMarginStrut block_margin_top(const LpLayoutNode *node,float width,float height){
    BlockMarginStrut result=margin_strut(res_len0(node->style.margin_top,width));
    if(!can_collapse_top_margin_with_first_child(node,width))return result;
    float cw,ch;margin_child_basis(node,width,height,&cw,&ch);
    for(size_t i=0;i<node->child_count;i++){
        const LpLayoutNode *child=node->children[i];
        if(!is_displayed(child)||is_out_of_flow(&child->style)||child->style.css_float!=LP_FLOAT_NONE||child->svg_shape||child->list_marker_outside||child->is_table_overlay)continue;
        if(is_inline_level(&child->style))break;
        result=margin_merge(result,block_margin_top(child,cw,ch));
        if(!block_margins_through(child,cw,ch))break;
        result=margin_merge(result,block_margin_bottom(child,cw,ch));
    }
    return result;
}
static BlockMarginStrut block_margin_bottom(const LpLayoutNode *node,float width,float height){
    BlockMarginStrut result=margin_strut(res_len0(node->style.margin_bottom,width));
    if(!can_collapse_bottom(node,width,height))return result;
    float cw,ch;margin_child_basis(node,width,height,&cw,&ch);
    for(size_t i=node->child_count;i>0;i--){
        const LpLayoutNode *child=node->children[i-1];
        if(!is_displayed(child)||is_out_of_flow(&child->style)||child->style.css_float!=LP_FLOAT_NONE||child->svg_shape||child->list_marker_outside||child->is_table_overlay)continue;
        if(is_inline_level(&child->style))break;
        result=margin_merge(result,block_margin_bottom(child,cw,ch));
        if(!block_margins_through(child,cw,ch))break;
        result=margin_merge(result,block_margin_top(child,cw,ch));
    }
    return result;
}

typedef struct {
    LpLayoutNode *node;
    float         x;
    float         w;
    float         mt;
    float         oh;
    float         ml;
    float         mr;
} InlineItem;

static float inline_item_baseline(const LpLayoutNode *c, float mt, float oh, float item_lh,
                                  float cw, LpTextMeasurer *exact_tm) {
    /* CSS 2.2 §10.8.1: inline-block with overflow != visible or no in-flow line boxes
     * has its baseline at its bottom margin edge (`oh`). */
    if (!c) return oh;
    float pt = lp_len_resolve_or(c->style.padding_top, cw, 0.0f);
    if (is_ruby(&c->style) && c->has_ruby_metrics) {
        return mt + c->style.border_top + pt + c->ruby_base_baseline;
    }
    if (c->kind == LP_LN_TEXT) {
        if (c->style.display == LP_DISP_INLINE_BLOCK && (!c->display_text || !*c->display_text)) {
            return oh;
        }
        if (exact_tm) {
            LpNativeTypography tp = {0};
            LpNativeError tp_err = {0};
            if (lp_measurer_typography(exact_tm, &c->style, &tp, &tp_err) == LP_NATIVE_READY) {
                return mt + c->style.border_top + pt + tp.ascent_css_px + tp.half_leading_css_px;
            }
        }
        float fs = c->style.font_size > 0.0f ? c->style.font_size : 16.0f;
        float hl = (item_lh - fs) * 0.5f;
        return mt + c->style.border_top + pt + hl + fs * 0.80f;
    }
    if (c->style.overflow_y != LP_OVERFLOW_VISIBLE || c->style.overflow_x != LP_OVERFLOW_VISIBLE) {
        return oh;
    }
    /* Inline container/button/input with direct text uses text baseline; empty box uses bottom margin edge. */
    if ((c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT) && c->child_count == 0 &&
        ((c->display_text && *c->display_text) || (c->text && *c->text))) {
        float fs = c->style.font_size > 0.0f ? c->style.font_size : 16.0f;
        float hl = (item_lh - fs) * 0.5f;
        return mt + c->style.border_top + pt + hl + fs * 0.80f;
    }
    if (c->is_first_letter && c->style.css_float == LP_FLOAT_NONE && c->kind == LP_LN_BOX) {
        if (exact_tm) {
            LpNativeTypography tp = {0};
            LpNativeError tp_err = {0};
            if (lp_measurer_typography(exact_tm, &c->style, &tp, &tp_err) == LP_NATIVE_READY) {
                return tp.ascent_css_px + tp.half_leading_css_px;
            }
        }
        float fs = c->style.font_size > 0.0f ? c->style.font_size : 16.0f;
        float hl = (item_lh - fs) * 0.5f;
        return hl + fs * 0.80f;
    }
    for (size_t i = 0; i < c->child_count; i++) {
        const LpLayoutNode *t = c->children[i];
        if (!t || !is_displayed(t) || is_out_of_flow(&t->style)) continue;
        if (t->kind == LP_LN_TEXT && t->display_text && *t->display_text) {
            if (exact_tm) {
                LpNativeTypography tp = {0};
                LpNativeError tp_err = {0};
                if (lp_measurer_typography(exact_tm, &t->style, &tp, &tp_err) == LP_NATIVE_READY) {
                    return mt + c->style.border_top + pt + tp.ascent_css_px + tp.half_leading_css_px;
                }
            }
            float fs = t->style.font_size > 0.0f ? t->style.font_size : 16.0f;
            float tlh = lp_computed_line_height_px(&t->style, fs);
            float hl = (tlh - fs) * 0.5f;
            return mt + c->style.border_top + pt + hl + fs * 0.80f;
        }
    }
    return oh;
}

static bool inline_item_allows_ruby_overhang(const LpLayoutNode *neighbor, const LpLayoutNode *ruby) {
    if (!neighbor || !ruby) return false;
    if (is_ruby(&neighbor->style)) return false;
    if (neighbor->kind == LP_LN_TEXT) {
        return neighbor->style.font_size >= ruby->style.font_size * 0.5f;
    }
    if (neighbor->kind == LP_LN_BOX && neighbor->style.display == LP_DISP_INLINE) {
        return neighbor->style.font_size >= ruby->style.font_size * 0.5f;
    }
    return false;
}

static float place_inline_line(BuildControl *bc, LayoutCtx *ctx,
                               const LpLayoutNode *parent,
                               const InlineItem *line,
                               size_t count,
                               float ox,
                               float oy,
                               float cw,
                               float used,
                               float raw_line_h,
                               float factor,
                               float ch,
                               bool perform) {
    if (count == 0) return raw_line_h;
    float line_ruby_bsa = ctx ? ctx->active_ruby_bsa : 0.0f;
    if (ctx) ctx->active_ruby_bsa = 0.0f;
    bool has_explicit_va = false;
    bool has_first_letter = false;
    bool has_ruby = false;
    for (size_t i = 0; i < count; i++) {
        if (line[i].node->style.vertical_align != LP_VA_BASELINE) {
            has_explicit_va = true;
        }
        if (line[i].node->is_first_letter) {
            has_first_letter = true;
        }
        if (is_ruby(&line[i].node->style)) {
            has_ruby = true;
        }
    }
    /* Preserve legacy single-item / no-explicit-va fast path when all items are plain baseline
     * of equal height or single item; compute full CSS 2.2 §10.8.1 line box when needed. */
    if (!has_explicit_va && !has_ruby && count == 1) {
        if (perform) {
            float shift = fmaxf(0.0f, cw - used) * factor;
            layout_at(bc, ctx, line[0].node, line[0].w, NAN, cw, ch, true);
            line[0].node->x = ox + shift + line[0].x;
            line[0].node->y = oy + (raw_line_h - line[0].oh) * 0.5f + line[0].mt;
        }
        return raw_line_h;
    }

    LpTextMeasurer *exact_tm = ((has_first_letter || has_ruby) && ctx) ? ctx->tm : NULL;
    float pfs = parent ? parent->style.font_size : 16.0f;
    float plh = parent ? lp_computed_line_height_px(&parent->style, pfs) : (pfs * 1.2f);
    float strut_asc = pfs * 0.80f;
    float strut_desc = pfs * 0.20f;
    float strut_hl = (plh - pfs) * 0.5f;
    if (exact_tm && parent) {
        LpNativeTypography ptp = {0};
        LpNativeError ptp_err = {0};
        if (lp_measurer_typography(exact_tm, &parent->style, &ptp, &ptp_err) == LP_NATIVE_READY) {
            strut_asc = ptp.ascent_css_px;
            strut_desc = ptp.descent_css_px;
            strut_hl = ptp.half_leading_css_px;
        }
    }
    float max_above = strut_hl + strut_asc;
    float max_below = strut_hl + strut_desc;
    if (max_above < 0.0f) max_above = 0.0f;
    if (max_below < 0.0f) max_below = 0.0f;
    float max_above_base = max_above;

    float *rel_top = build_calloc(bc, count, sizeof(float));
    if (!rel_top) return 0.0f;
    float max_line_rel_h = 0.0f;
    for (size_t i = 0; i < count; i++) {
        const LpLayoutNode *c = line[i].node;
        LpVerticalAlign va = c->style.vertical_align;
        float cfs = c->style.font_size > 0.0f ? c->style.font_size : 16.0f;
        float clh = lp_computed_line_height_px(&c->style, cfs);
        if (va == LP_VA_TOP || va == LP_VA_BOTTOM) {
            float item_h = line[i].oh;
            if (is_ruby(&c->style) && c->has_ruby_metrics) {
                item_h += c->ruby_over_extra + c->ruby_under_extra;
            }
            if (item_h > max_line_rel_h) max_line_rel_h = item_h;
            continue;
        }
        float ibase = inline_item_baseline(c, line[i].mt, line[i].oh, clh, cw, exact_tm);
        float rt = -ibase; /* baseline: top sits at -ibase relative to line baseline 0 */
        switch (va) {
            case LP_VA_BASELINE:
                rt = -ibase;
                break;
            case LP_VA_SUB:
                rt = -ibase + pfs * 0.20f;
                break;
            case LP_VA_SUPER:
                rt = -ibase - pfs * 0.34f;
                break;
            case LP_VA_TEXT_TOP:
                rt = -strut_asc;
                break;
            case LP_VA_TEXT_BOTTOM:
                rt = strut_desc - line[i].oh;
                break;
            case LP_VA_MIDDLE:
                /* Midpoint aligned with baseline + half x-height (~0.25 * pfs above baseline). */
                rt = -(pfs * 0.25f) - line[i].oh * 0.5f;
                break;
            case LP_VA_LENGTH: {
                float delta = lp_len_resolve_or(c->style.vertical_align_len, clh, 0.0f);
                rt = -ibase - delta;
                break;
            }
            default:
                rt = -ibase;
                break;
        }
        rel_top[i] = rt;
        float rb = rt + line[i].oh;
        float over_ext = (is_ruby(&c->style) && c->has_ruby_metrics) ? c->ruby_over_extra : 0.0f;
        float under_ext = (is_ruby(&c->style) && c->has_ruby_metrics) ? c->ruby_under_extra : 0.0f;
        if (-rt > max_above_base) max_above_base = -rt;
        if (-rt + over_ext > max_above) max_above = -rt + over_ext;
        if (rb + under_ext > max_below) max_below = rb + under_ext;
    }

    if (has_ruby && line_ruby_bsa > 0.0f) {
        float ruby_over_push = fmaxf(0.0f, max_above - max_above_base);
        if (ruby_over_push > 0.0f) {
            max_above -= fminf(ruby_over_push, line_ruby_bsa);
        }
    }

    float line_h = max_above + max_below;
    if (max_line_rel_h > line_h) line_h = max_line_rel_h;

    if (perform) {
        float *adj_x = has_ruby ? build_calloc(bc, count, sizeof(float)) : NULL;
        LP_BC_CHECK(bc, 0.0f);
        float cum_oh = 0.0f;
        if (has_ruby) {
            for (size_t i = 0; i < count; i++) {
                const LpLayoutNode *c = line[i].node;
                if (is_ruby(&c->style) && c->style.ruby_overhang == LP_RUBY_OVERHANG_AUTO && c->has_ruby_metrics) {
                    if (i > 0 && c->ruby_overhang_start > 0.0f &&
                        inline_item_allows_ruby_overhang(line[i - 1].node, c)) {
                        cum_oh -= fminf(c->ruby_overhang_start, line[i - 1].w);
                    }
                    adj_x[i] = line[i].x + cum_oh;
                    if (i + 1 < count && c->ruby_overhang_end > 0.0f &&
                        inline_item_allows_ruby_overhang(line[i + 1].node, c)) {
                        cum_oh -= fminf(c->ruby_overhang_end, line[i + 1].w);
                    }
                } else {
                    adj_x[i] = line[i].x + cum_oh;
                }
            }
        }
        float adj_used = fmaxf(0.0f, used + cum_oh);
        float shift = fmaxf(0.0f, cw - adj_used) * factor;
        bool rtl = parent && parent->style.direction_rtl;
        for (size_t i = 0; i < count; i++) {
            layout_at(bc, ctx, line[i].node, line[i].w, NAN, cw, ch, true);
            if (LP_BC_FAILED(bc)) { build_free(bc, adj_x); build_free(bc, rel_top); return 0.0f; }
            float item_x = adj_x ? adj_x[i] : line[i].x;
            if (rtl) item_x = adj_used - item_x - line[i].w - line[i].mr + line[i].ml;
            line[i].node->x = ox + shift + item_x;
            LpVerticalAlign va = line[i].node->style.vertical_align;
            if (va == LP_VA_TOP) {
                float over_ext = (is_ruby(&line[i].node->style) && line[i].node->has_ruby_metrics) ? line[i].node->ruby_over_extra : 0.0f;
                line[i].node->y = oy + line[i].mt + over_ext;
            } else if (va == LP_VA_BOTTOM) {
                float under_ext = (is_ruby(&line[i].node->style) && line[i].node->has_ruby_metrics) ? line[i].node->ruby_under_extra : 0.0f;
                line[i].node->y = oy + (line_h - line[i].oh - under_ext) + line[i].mt;
            } else {
                line[i].node->y = oy + max_above + rel_top[i] + line[i].mt;
            }
        }
        build_free(bc, adj_x);
    }
    build_free(bc, rel_top);
    return line_h;
}

/* Advances abs_y downward when an item/word of minimum width `min_w` does not fit
 * in the currently narrowed float band at [abs_y, abs_y + band_h].
 * For rectangular floats, jumps directly to the shallowest overlapping float bottom.
 * For shaped floats (CSS Shapes Level 1), scans downward in 1px steps until the
 * available band widens enough or passes the shallowest overlapping float bottom. */
static bool float_step_down_for_width(const LpFloatTracker *ft,
                                      float abs_y,
                                      float band_h,
                                      float cw,
                                      float cur_band_w,
                                      float min_w,
                                      float *out_next_y) {
    if (!ft || ft->count == 0) return false;
    float next_rect_y = abs_y;
    bool found = false;
    bool any_shaped = false;
    float eff_h = band_h > 1.0f ? band_h : 1.0f;
    for (size_t fi = 0; fi < ft->count; fi++) {
        const LpFloatRect *r = &ft->items[fi];
        if (r->y1 > abs_y + 1e-4f && r->y0 < abs_y + eff_h) {
            if (r->shape != NULL) any_shaped = true;
            if (!found || r->y1 < next_rect_y) {
                next_rect_y = r->y1;
                found = true;
            }
        }
    }
    if (!found || next_rect_y <= abs_y + 1e-4f) return false;
    if (!any_shaped) {
        *out_next_y = next_rect_y;
        return true;
    }
    float target_w = min_w > 0.0f ? min_w : (cur_band_w + 2.0f);
    for (float ty = abs_y + 1.0f; ty < next_rect_y - 0.5f; ty += 1.0f) {
        float bl = 0.0f, br = cw;
        lp_float_band_bounds(ft, ty, eff_h, cw, &bl, &br);
        float bw = fmaxf(0.0f, br - bl);
        if (bw + 0.01f >= target_w || (min_w <= 0.0f && bw > cur_band_w + 1.5f)) {
            *out_next_y = ty;
            return true;
        }
    }
    *out_next_y = next_rect_y;
    return true;
}

static float layout_inline_run_floats(BuildControl *bc, LayoutCtx *ctx,
                                      LpLayoutNode *n,
                                      LpLayoutNode **run,
                                      size_t run_count,
                                      const LpFloatTracker *ft,
                                      float ox,
                                      float oy,
                                      float y_in_block,
                                      float cw,
                                      float ch,
                                      bool perform) {
    LpTextAlign ta = lp_text_align_resolve(n->style.text_align, n->style.direction_rtl);
    LpTextAlign ta_last = lp_text_align_effective_last(n->style.text_align, n->style.text_align_last, n->style.direction_rtl);
    float factor = (ta == LP_TA_CENTER) ? 0.5f : (ta == LP_TA_RIGHT ? 1.0f : 0.0f);
    float last_factor = (ta_last == LP_TA_CENTER) ? 0.5f : (ta_last == LP_TA_RIGHT ? 1.0f : 0.0f);
    float line_y = 0.0f, line_x = 0.0f, line_h = 0.0f;
    float cur_bl = 0.0f, cur_br = cw;
    bool use_ft = (ft && ft->count > 0);
    InlineItem *line = build_calloc(bc, run_count, sizeof(InlineItem));
    if (!line) return 0.0f;
    size_t lcnt = 0;

    for (size_t i = 0; i < run_count; i++) {
        LpLayoutNode *c = run[i];
        float m[4];
        get_margins(c, cw, m);
        float est_h = c->style.font_size > 0.0f ? lp_computed_line_height_px(&c->style, c->style.font_size) : 16.0f;
        if (use_ft && lcnt == 0) {
            lp_float_band_bounds(ft, y_in_block + line_y, fmaxf(1.0f, est_h), cw, &cur_bl, &cur_br);
        }
        float cur_bw = use_ft ? fmaxf(0.0f, cur_br - cur_bl) : cw;
        float avail = fmaxf(0.0f, cur_bw - m[1] - m[3]);
        float spec = spec_width(c, cw, ch);
        float w;
        if (!isnan(spec)) {
            w = clamp_w(bc, ctx, c, spec, cw);
        } else {
            float kw = keyword_width_ex(bc, ctx, c, avail, cw, true);
            if (isnan(kw) && c->kind == LP_LN_TEXT && run_count == 1 &&
                isfinite(avail) && avail > 0.0f &&
                (lp_text_indent_is_nonzero(&c->style) ||
                 (perform && (c->style.text_align_last != LP_TAL_AUTO || c->style.text_align == LP_TA_JUSTIFY)))) {
                w = clamp_w(bc, ctx, c, avail, cw);
            } else {
                w = clamp_w(bc, ctx, c, isnan(kw) ? fit_content(bc, ctx, c, avail) : kw, cw);
            }
        }
        /* text-overflow: ellipsis — the nowrap run is clipped to the line box, not overflowing it */
        if (c->kind == LP_LN_TEXT && c->style.text_overflow_ellipsis && w > avail) w = avail;
        float h = layout_at(bc, ctx, c, w, NAN, cw, ch, false);
        if (LP_BC_FAILED(bc)) { build_free(bc, line); return 0.0f; }
        float ow = w + m[1] + m[3];
        float oh = h + m[0] + m[2];

        if (use_ft) {
            float cand_bl = 0.0f, cand_br = cw;
            float test_h = fmaxf(1.0f, fmaxf(line_h, oh));
            lp_float_band_bounds(ft, y_in_block + line_y, test_h, cw, &cand_bl, &cand_br);
            float cand_bw = fmaxf(0.0f, cand_br - cand_bl);
            if (lcnt > 0 && line_x + ow > cand_bw + 0.01f) {
                float placed_h = place_inline_line(bc, ctx, n, line, lcnt, ox + cur_bl, oy + y_in_block + line_y,
                                                   cur_bw, line_x, line_h, factor, ch, perform);
                if (LP_BC_FAILED(bc)) { build_free(bc, line); return 0.0f; }
                line_y += placed_h;
                line_x = 0.0f;
                line_h = 0.0f;
                lcnt = 0;
                lp_float_band_bounds(ft, y_in_block + line_y, fmaxf(1.0f, oh), cw, &cand_bl, &cand_br);
                cand_bw = fmaxf(0.0f, cand_br - cand_bl);
            }
            cur_bl = cand_bl;
            cur_br = cand_br;
            cur_bw = cand_bw;
            if (lcnt == 0) {
                for (int step = 0; step < 256; step++) {
                    bool narrowed = (cur_bl > 0.01f || cur_br < cw - 0.01f);
                    if (!narrowed || ow <= cur_bw + 0.01f) break;
                    float next_abs_y = y_in_block + line_y;
                    if (!float_step_down_for_width(ft, y_in_block + line_y, fmaxf(1.0f, oh), cw, cur_bw, ow, &next_abs_y)) {
                        break;
                    }
                    line_y = next_abs_y - y_in_block;
                    lp_float_band_bounds(ft, y_in_block + line_y, fmaxf(1.0f, oh), cw, &cur_bl, &cur_br);
                    cur_bw = fmaxf(0.0f, cur_br - cur_bl);
                }
            }
        } else if (lcnt > 0 && line_x + ow > cw + 0.01f) {
            float placed_h = place_inline_line(bc, ctx, n, line, lcnt, ox, oy + y_in_block + line_y, cw, line_x, line_h, factor, ch, perform);
            if (LP_BC_FAILED(bc)) { build_free(bc, line); return 0.0f; }
            line_y += placed_h;
            line_x = 0.0f;
            line_h = 0.0f;
            lcnt = 0;
        }
        line[lcnt++] = (InlineItem){ c, line_x + m[3], w, m[0], oh, m[3], m[1] };
        line_x += ow;
        if (oh > line_h) line_h = oh;
    }
    float last_h = 0.0f;
    if (lcnt > 0) {
        float last_bw = use_ft ? fmaxf(0.0f, cur_br - cur_bl) : cw;
        float last_ox = use_ft ? (ox + cur_bl) : ox;
        last_h = place_inline_line(bc, ctx, n, line, lcnt, last_ox, oy + y_in_block + line_y, last_bw, line_x, line_h, last_factor, ch, perform);
    }
    build_free(bc, line);
    return line_y + last_h;
}

static float layout_inline_run(BuildControl *bc, LayoutCtx *ctx,
                               LpLayoutNode *n,
                               LpLayoutNode **run,
                               size_t run_count,
                               float ox,
                               float oy,
                               float cw,
                               float ch,
                               bool perform) {
    return layout_inline_run_floats(bc, ctx, n, run, run_count, NULL, ox, oy, 0.0f, cw, ch, perform);
}

/* ---- CSS Pseudo-Elements Level 4 (M8f): ::first-line / ::first-letter / float-wrap splitter --- */

static void copy_typography_fields(BuildControl *bc, LpComputedStyle *dst, const LpComputedStyle *src) {
    dst->color = src->color;
    dst->author_color = src->author_color;
    dst->color_value = src->color_value;
    dst->color_value_valid = src->color_value_valid;
    dst->color_value_mirror = src->color_value_mirror;
    dst->font_size = src->font_size;
    dst->unzoomed_font_size = src->unzoomed_font_size;
    dst->effective_zoom = src->effective_zoom;
    dst->root_font_size = src->root_font_size;
    dst->root_ch_px = src->root_ch_px;
    dst->font_weight = src->font_weight;
    dst->italic = src->italic;
    dst->font_stretch = src->font_stretch;
    dst->font_variant_numeric = src->font_variant_numeric;
    dst->font_variant_caps = src->font_variant_caps;
    dst->font_variant_ligatures = src->font_variant_ligatures;
    dst->font_variant_position = src->font_variant_position;
    dst->font_variant_east_asian = src->font_variant_east_asian;
    dst->font_kerning = src->font_kerning;
    dst->font_optical_sizing = src->font_optical_sizing;
    dst->font_synthesis_weight = src->font_synthesis_weight;
    dst->font_synthesis_style = src->font_synthesis_style;
    dst->font_synthesis_small_caps = src->font_synthesis_small_caps;
    dst->image_rendering = src->image_rendering;
    dst->image_orientation = src->image_orientation;
    dst->font_feature_count = src->font_feature_count;
    if (src->font_feature_count > 0) {
        memcpy(dst->font_features, src->font_features, sizeof(dst->font_features));
    }
    dst->font_variation_count = src->font_variation_count;
    if (src->font_variation_count > 0) {
        memcpy(dst->font_variations, src->font_variations, sizeof(dst->font_variations));
    }
    if (src->font_family) {
        char *ff = strdup(src->font_family);
        if (!ff) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
        free(dst->font_family);
        dst->font_family = ff;
    }
    copy_m9c_font_props(bc, dst, src);
    dst->line_height_kind = src->line_height_kind;
    dst->line_height = src->line_height;
    dst->letter_spacing = src->letter_spacing;
    dst->word_spacing = src->word_spacing;
    dst->tab_size = src->tab_size;
    dst->tab_size_is_length = src->tab_size_is_length;
    dst->text_align = src->text_align;
    dst->text_align_last = src->text_align_last;
    dst->text_transform = src->text_transform;
    dst->direction_rtl = src->direction_rtl;
    dst->writing_mode = src->writing_mode;
    dst->text_orientation = src->text_orientation;
    dst->visible = src->visible;
    dst->white_space = src->white_space;
    dst->white_space_collapse = src->white_space_collapse;
    dst->text_wrap_mode = src->text_wrap_mode;
    dst->text_wrap_style = src->text_wrap_style;
    dst->break_anywhere = src->break_anywhere;
    dst->overflow_wrap_anywhere = src->overflow_wrap_anywhere;
    dst->word_break_anywhere = src->word_break_anywhere;
    dst->hyphens = src->hyphens;
    dst->color_scheme_flags = src->color_scheme_flags;
    dst->text_decoration = src->text_decoration;
    dst->text_decoration_color = src->text_decoration_color;
    dst->text_decoration_color_is_current = src->text_decoration_color_is_current;
    dst->text_decoration_style = src->text_decoration_style;
    dst->text_decoration_thickness_kind = src->text_decoration_thickness_kind;
    dst->text_decoration_thickness = src->text_decoration_thickness;
    dst->text_underline_offset_auto = src->text_underline_offset_auto;
    dst->text_underline_offset = src->text_underline_offset;
    dst->text_underline_position = src->text_underline_position;
    dst->text_decoration_skip_ink = src->text_decoration_skip_ink;
    dst->text_emphasis_shape = src->text_emphasis_shape;
    dst->text_emphasis_open = src->text_emphasis_open;
    memcpy(dst->text_emphasis_str, src->text_emphasis_str, sizeof(dst->text_emphasis_str));
    dst->text_emphasis_color = src->text_emphasis_color;
    dst->text_emphasis_color_is_current = src->text_emphasis_color_is_current;
    dst->text_emphasis_position = src->text_emphasis_position;
    dst->decorations_in_effect = src->decorations_in_effect;
    dst->decorations_color_in_effect = src->decorations_color_in_effect;
    dst->decorations_style_in_effect = src->decorations_style_in_effect;
    dst->decorations_thickness_kind_in_effect = src->decorations_thickness_kind_in_effect;
    dst->decorations_thickness_in_effect = src->decorations_thickness_in_effect;
    dst->text_shadow_count = src->text_shadow_count;
    if (src->text_shadow_count > 0) {
        memcpy(dst->text_shadows, src->text_shadows, sizeof(dst->text_shadows));
    }
    dst->vertical_align = src->vertical_align;
    dst->vertical_align_len = src->vertical_align_len;
    dst->text_indent = src->text_indent;
}

static bool pseudo4_is_space_byte(char ch) {
    return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '\f';
}

/* Finds the UTF-8 byte length [0..*out_fit_len) of raw[0..raw_len) that fits on a single line
 * within avail_w under style st, plus *out_next_pos (skipping collapsible trailing spaces).
 * Uses binary search over word boundaries measured via build_measure for exact platform shaping. */
static void find_line_fit_end(BuildControl *bc,
                              LpTextMeasurer *tm,
                              const char *raw,
                              size_t raw_len,
                              const LpComputedStyle *st,
                              float avail_w,
                              bool force_nonempty,
                              size_t *out_fit_len,
                              size_t *out_next_pos) {
    *out_fit_len = 0;
    *out_next_pos = 0;
    if (!raw || raw_len == 0) return;

    bool preserve_nl = (st->white_space == LP_WS_PRE || st->white_space == LP_WS_PRE_WRAP ||
                        st->white_space == LP_WS_PRE_LINE);
    bool nowrap = (st->white_space == LP_WS_NOWRAP || st->white_space == LP_WS_PRE);

    /* Cap at first explicit newline when newlines are preserved. */
    size_t limit = raw_len;
    bool hit_nl = false;
    if (preserve_nl) {
        for (size_t i = 0; i < raw_len; i++) {
            if (raw[i] == '\n') {
                limit = i;
                hit_nl = true;
                break;
            }
        }
    }

    if (nowrap || !isfinite(avail_w)) {
        *out_fit_len = limit;
        *out_next_pos = hit_nl ? (limit + 1) : limit;
        return;
    }

    /* Strip trailing collapsible spaces on limit for single-line check. */
    size_t trim_limit = limit;
    if (!preserve_nl) {
        while (trim_limit > 0 && pseudo4_is_space_byte(raw[trim_limit - 1])) trim_limit--;
    }

    /* Measure candidate slice raw[0..n) as a single unwrapped line (text_indent=0; caller accounts for it). */
    LpComputedStyle probe_st = *st;
    probe_st.text_indent = lp_len_px(0.0f);
    probe_st.white_space = LP_WS_NOWRAP;

    /* Fast path: does the entire slice [0..trim_limit) fit on one line? */
    {
        char *buf = (char *)build_malloc(bc, trim_limit + 1);
        if (!buf) return;
        memcpy(buf, raw, trim_limit);
        buf[trim_limit] = '\0';
        char *disp = build_transform(bc, buf, st->text_transform);
        if (!disp) { build_free(bc, buf); return; }
        LpTextMetrics m = {0};
        build_measure(bc, tm, disp, &probe_st, INFINITY, 0, &m);
        build_free(bc, disp);
        build_free(bc, buf);
        LP_BC_CHECK_VOID(bc);
        if (m.width <= avail_w + 0.05f) {
            *out_fit_len = trim_limit;
            *out_next_pos = hit_nl ? (limit + 1) : raw_len;
            return;
        }
    }

    /* Collect word-end candidate break offsets within [0..limit). */
    size_t cap = 32;
    size_t count = 0;
    size_t *cands = (size_t *)build_malloc(bc, build_product(bc, cap, sizeof(size_t)));
    if (!cands) return;
    size_t i = 0;
    while (i < limit) {
        while (i < limit && pseudo4_is_space_byte(raw[i])) i++;
        if (i >= limit) break;
        size_t wstart = i;
        while (i < limit && !pseudo4_is_space_byte(raw[i])) {
            size_t prev = i;
            uint32_t cp = 0;
            lp_pseudo4_utf8_next(raw, limit, &i, &cp);
            if (cp == '-' && i > wstart && i < limit && !pseudo4_is_space_byte(raw[i])) {
                if (count == cap) {
                    cap = build_product(bc, cap, 2);
                    size_t *nc = (size_t *)build_realloc(bc, cands, build_product(bc, cap, sizeof(size_t)));
                    if (!nc) { build_free(bc, cands); return; }
                    cands = nc;
                }
                cands[count++] = i;
            }
            if (i == prev) break;
        }
        if (count == cap) {
            cap = build_product(bc, cap, 2);
            size_t *nc = (size_t *)build_realloc(bc, cands, build_product(bc, cap, sizeof(size_t)));
            if (!nc) { build_free(bc, cands); return; }
            cands = nc;
        }
        cands[count++] = i;
    }

    size_t best_fit = 0;
    if (count > 0) {
        size_t lo = 0, hi = count; /* invariant: [0..lo) fits, [hi..count) does not */
        char *buf = (char *)build_malloc(bc, limit + 1);
        if (!buf) { build_free(bc, cands); return; }
        while (lo < hi) {
            size_t mid = lo + (hi - lo) / 2;
            size_t clen = cands[mid];
            memcpy(buf, raw, clen);
            buf[clen] = '\0';
            char *disp = build_transform(bc, buf, st->text_transform);
            if (!disp) { build_free(bc, buf); build_free(bc, cands); return; }
            LpTextMetrics m = {0};
            build_measure(bc, tm, disp, &probe_st, INFINITY, 0, &m);
            build_free(bc, disp);
            if (LP_BC_FAILED(bc)) { build_free(bc, buf); build_free(bc, cands); return; }
            if (m.width <= avail_w + 0.05f) {
                best_fit = clen;
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        build_free(bc, buf);
    }

    if (best_fit == 0) {
        if (st->break_anywhere && limit > 0) {
            /* Binary search UTF-8 codepoint offsets for break-anywhere. */
            size_t ccap = 32, ccnt = 0;
            size_t *offs = (size_t *)build_malloc(bc, build_product(bc, ccap, sizeof(size_t)));
            if (!offs) { build_free(bc, cands); return; }
            size_t p = 0;
            while (p < limit) {
                uint32_t cp = 0;
                lp_pseudo4_utf8_next(raw, limit, &p, &cp);
                if (ccnt == ccap) {
                    ccap = build_product(bc, ccap, 2);
                    size_t *no = (size_t *)build_realloc(bc, offs, build_product(bc, ccap, sizeof(size_t)));
                    if (!no) { build_free(bc, offs); build_free(bc, cands); return; }
                    offs = no;
                }
                offs[ccnt++] = p;
            }
            char *buf = (char *)build_malloc(bc, limit + 1);
            if (!buf) { build_free(bc, offs); build_free(bc, cands); return; }
            size_t lo = 0, hi = ccnt;
            while (lo < hi) {
                size_t mid = lo + (hi - lo) / 2;
                size_t clen = offs[mid];
                memcpy(buf, raw, clen);
                buf[clen] = '\0';
                char *disp = build_transform(bc, buf, st->text_transform);
                if (!disp) { build_free(bc, buf); build_free(bc, offs); build_free(bc, cands); return; }
                LpTextMetrics m = {0};
                build_measure(bc, tm, disp, &probe_st, INFINITY, 0, &m);
                build_free(bc, disp);
                if (LP_BC_FAILED(bc)) { build_free(bc, buf); build_free(bc, offs); build_free(bc, cands); return; }
                if (m.width <= avail_w + 0.05f) {
                    best_fit = clen;
                    lo = mid + 1;
                } else {
                    hi = mid;
                }
            }
            if (best_fit == 0 && force_nonempty && ccnt > 0) best_fit = offs[0];
            build_free(bc, buf);
            build_free(bc, offs);
        } else if (force_nonempty && count > 0) {
            best_fit = cands[0];
        }
    }

    build_free(bc, cands);

    size_t next_p = best_fit;
    if (best_fit > 0) {
        if (!preserve_nl) {
            while (next_p < raw_len && pseudo4_is_space_byte(raw[next_p])) next_p++;
        } else {
            while (next_p < limit && (raw[next_p] == ' ' || raw[next_p] == '\t')) next_p++;
            if (hit_nl && next_p == limit) next_p = limit + 1;
        }
    }
    *out_fit_len = best_fit;
    *out_next_pos = next_p;
}

static LpLayoutNode *make_text_segment(BuildControl *bc,
                                       LpStyledDocument *doc,
                                       const LpLayoutNode *src_node,
                                       const LpComputedStyle *st,
                                       const char *raw,
                                       size_t raw_len,
                                       bool single_line,
                                       bool clear_indent) {
    LpLayoutNode *seg = alloc_layout_node(bc, doc, -(4000000LL + (int64_t)doc->node_count), LP_LN_TEXT);
    if (!seg) return NULL;
    seg->is_pseudo = true;
    seg->dom_parent = src_node->dom_parent;
    seg->tree_order = src_node->tree_order;
    lp_computed_style_free(&seg->style);
    if (!lp_computed_style_clone(st, &seg->style)) {
        build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
        return NULL;
    }
    seg->style.display = LP_DISP_INLINE;
    if (single_line) seg->style.white_space = LP_WS_NOWRAP;
    if (clear_indent) seg->style.text_indent = lp_len_px(0.0f);
    if (src_node->selection_style) {
        seg->selection_style = (LpComputedStyle *)build_calloc(bc, 1, sizeof(LpComputedStyle));
        if (!seg->selection_style || !lp_computed_style_clone(src_node->selection_style, seg->selection_style)) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return NULL;
        }
    }
    char *t = (char *)build_malloc(bc, raw_len + 1);
    if (!t) return NULL;
    memcpy(t, raw, raw_len);
    t[raw_len] = '\0';
    seg->text = t;
    seg->display_text = build_transform(bc, seg->text, seg->style.text_transform);
    if (!seg->display_text) return NULL;
    return seg;
}

static float layout_inline_run_ex(BuildControl *bc, LayoutCtx *ctx,
                                  LpLayoutNode *n,
                                  LpLayoutNode **run,
                                  size_t run_count,
                                  const LpFloatTracker *ft,
                                  float ox,
                                  float oy,
                                  float y_in_block,
                                  float cw,
                                  float ch,
                                  bool use_first_line,
                                  bool perform) {
    float bl0 = 0.0f, br0 = cw;
    if (ft && ft->count > 0) {
        lp_float_band_bounds(ft, y_in_block, fmaxf(1.0f, n->style.font_size), cw, &bl0, &br0);
    }
    bool narrowed0 = (ft && ft->count > 0 && (bl0 > 0.01f || br0 < cw - 0.01f));
    bool has_active_floats = (ft && lp_float_has_active_below(ft, y_in_block));
    bool has_fl_prefix = (run_count >= 2 && run[0]->is_first_letter &&
                          run[1]->kind == LP_LN_TEXT && run[1]->text && *run[1]->text);
    bool is_single_text = (run_count == 1 && run[0]->kind == LP_LN_TEXT && !run[0]->is_first_letter &&
                           run[0]->text && *run[0]->text);
    bool active_fln = (use_first_line && n->first_line_style != NULL);

    if (n->pseudo4_lines_split || !(active_fln || has_fl_prefix || narrowed0 || has_active_floats) ||
        !(has_fl_prefix || is_single_text)) {
        return layout_inline_run_floats(bc, ctx, n, run, run_count, ft, ox, oy, y_in_block, cw, ch, perform);
    }

    LpLayoutNode *prefix = has_fl_prefix ? run[0] : NULL;
    LpLayoutNode *target = has_fl_prefix ? run[1] : run[0];
    const char *raw = target->text;
    size_t raw_len = strlen(raw);

    /* Quick bypass when inline ::first-letter + target fits cleanly on one line without ::first-line or floats. */
    if (prefix && !active_fln && !narrowed0 && !has_active_floats) {
        float pm[4];
        get_margins(prefix, cw, pm);
        float pw = clamp_w(bc, ctx, prefix, fit_content(bc, ctx, prefix, fmaxf(0.0f, cw - pm[1] - pm[3])), cw);
        float pow = pw + pm[1] + pm[3];
        size_t flen = 0, npos = 0;
        find_line_fit_end(bc, ctx->tm, raw, raw_len, &target->style, fmaxf(0.0f, cw - pow), true, &flen, &npos);
        if (npos >= raw_len) {
            return layout_inline_run(bc, ctx, n, run, run_count, ox, oy + y_in_block, cw, ch, perform);
        }
    }

    LpTextAlign ta = n->style.text_align;
    float factor = (ta == LP_TA_CENTER) ? 0.5f : ((ta == LP_TA_RIGHT || ta == LP_TA_END) ? 1.0f : 0.0f);

    size_t insert_idx = n->child_count;
    if (perform) {
        for (size_t ci = 0; ci < n->child_count; ci++) {
            if (n->children[ci] == target) { insert_idx = ci + 1; break; }
        }
    }

    float cur_y = 0.0f;
    size_t pos = 0;
    bool on_line1 = true;
    bool did_split = false;

    /* Line 1 when an inline ::first-letter sits to the left of target text. */
    if (prefix) {
        float bl = 0.0f, br = cw;
        float pfs = prefix->style.font_size > 0.0f ? prefix->style.font_size : 16.0f;
        if (ft && ft->count > 0) lp_float_band_bounds(ft, y_in_block + cur_y, pfs, cw, &bl, &br);
        float band_w = fmaxf(0.0f, br - bl);

        float pm[4];
        get_margins(prefix, band_w, pm);
        float pw = clamp_w(bc, ctx, prefix, fit_content(bc, ctx, prefix, fmaxf(0.0f, band_w - pm[1] - pm[3])), band_w);
        float ph = layout_at(bc, ctx, prefix, pw, NAN, band_w, ch, false);
        float pow = pw + pm[1] + pm[3];
        bool is_inline_fl_box = (prefix->kind == LP_LN_BOX && prefix->style.css_float == LP_FLOAT_NONE);
        float fl_line_h = is_inline_fl_box ? lp_computed_line_height_px(&prefix->style, pfs) : (ph + pm[0] + pm[2]);
        float poh = fl_line_h;

        const LpComputedStyle *l1_st = active_fln ? n->first_line_style : &target->style;
        float avail_rest = fmaxf(0.0f, band_w - pow);
        size_t fit_len = 0, next_pos = 0;
        find_line_fit_end(bc, ctx->tm, raw, raw_len, l1_st, avail_rest, true, &fit_len, &next_pos);
        LP_BC_CHECK(bc, 0.0f);

        if (perform) {
            LpLayoutNode *seg1 = make_text_segment(bc, ctx->doc, target, l1_st, raw, fit_len, true, false);
            if (!seg1) return 0.0f;
            insert_child_at(bc, n, insert_idx++, seg1);
            LP_BC_CHECK(bc, 0.0f);
            did_split = true;
            float sw = clamp_w(bc, ctx, seg1, fit_content(bc, ctx, seg1, avail_rest), band_w);
            float sh = layout_at(bc, ctx, seg1, sw, NAN, band_w, ch, false);
            LP_BC_CHECK(bc, 0.0f);
            InlineItem items[2];
            items[0] = (InlineItem){ prefix, pm[3], pw, is_inline_fl_box ? 0.0f : pm[0], poh, pm[3], pm[1] };
            items[1] = (InlineItem){ seg1, pow, sw, 0.0f, sh, 0.0f, 0.0f };
            float line_h = place_inline_line(bc, ctx, n, items, 2, ox + bl, oy + y_in_block + cur_y,
                                             band_w, pow + sw, fmaxf(poh, sh), factor, ch, true);
            LP_BC_CHECK(bc, 0.0f);
            if (is_inline_fl_box && prefix->child_count > 0) {
                LpNativeTypography seg_tp = {0}, fl_tp = {0};
                LpNativeError tp_err = {0};
                if (prefix->style.vertical_align == LP_VA_BASELINE &&
                    ctx && ctx->tm &&
                    lp_measurer_typography(ctx->tm, &seg1->style, &seg_tp, &tp_err) == LP_NATIVE_READY &&
                    lp_measurer_typography(ctx->tm, &prefix->children[0]->style, &fl_tp, &tp_err) == LP_NATIVE_READY) {
                    float seg_base = seg1->y + seg_tp.ascent_css_px + seg_tp.half_leading_css_px;
                    float fl_base = prefix->children[0]->y + fl_tp.ascent_css_px + fl_tp.half_leading_css_px;
                    prefix->y = seg_base - fl_base;
                } else {
                    float fl_txt_h = prefix->children[0]->height;
                    float bleed_top = prefix->style.border_top + prefix->pad_top + (fl_txt_h - fl_line_h) * 0.5f;
                    prefix->y -= bleed_top;
                }
            }
            cur_y += line_h;
        } else {
            char *tmp_raw = (char *)build_malloc(bc, fit_len + 1);
            if (!tmp_raw) return 0.0f;
            memcpy(tmp_raw, raw, fit_len);
            tmp_raw[fit_len] = '\0';
            char *tmp_disp = build_transform(bc, tmp_raw, l1_st->text_transform);
            if (!tmp_disp) { build_free(bc, tmp_raw); return 0.0f; }
            LpComputedStyle probe_st = *l1_st;
            probe_st.white_space = LP_WS_NOWRAP;
            probe_st.text_indent = lp_len_px(0.0f);
            LpTextMetrics m1 = {0};
            build_measure(bc, ctx->tm, tmp_disp, &probe_st, INFINITY, 0, &m1);
            if (LP_BC_FAILED(bc)) { build_free(bc, tmp_disp); build_free(bc, tmp_raw); return 0.0f; }
            LpLayoutNode tmp_node;
            memset(&tmp_node, 0, sizeof(tmp_node));
            tmp_node.kind = LP_LN_TEXT;
            tmp_node.style = probe_st;
            tmp_node.display_text = tmp_disp;
            InlineItem items[2];
            items[0] = (InlineItem){ prefix, pm[3], pw, is_inline_fl_box ? 0.0f : pm[0], poh, pm[3], pm[1] };
            items[1] = (InlineItem){ &tmp_node, pow, m1.width, 0.0f, m1.height, 0.0f, 0.0f };
            float line_h = place_inline_line(bc, ctx, n, items, 2, ox + bl, oy + y_in_block + cur_y,
                                             band_w, pow + m1.width, fmaxf(poh, m1.height), factor, ch, false);
            build_free(bc, tmp_disp);
            build_free(bc, tmp_raw);
            LP_BC_CHECK(bc, 0.0f);
            cur_y += line_h;
        }
        pos = next_pos;
        on_line1 = false;
    }

    int guard = 0;
    while (pos < raw_len && guard++ < 4096) {
        bool is_fl = (on_line1 && active_fln);
        const LpComputedStyle *st = is_fl ? n->first_line_style : &target->style;
        float line_fs = st->font_size > 0.0f ? st->font_size : 16.0f;
        float est_lh = lp_computed_line_height_px(st, line_fs);

        float bl = 0.0f, br = cw;
        if (ft && ft->count > 0) {
            lp_float_band_bounds(ft, y_in_block + cur_y, est_lh, cw, &bl, &br);
        }
        float band_w = fmaxf(0.0f, br - bl);
        bool narrowed = (ft && ft->count > 0 && (bl > 0.01f || br < cw - 0.01f));
        bool more_floats_below = (ft && lp_float_has_active_below(ft, y_in_block + cur_y));

        if (!is_fl && !narrowed && !more_floats_below) {
            /* Past Line 1 and strictly past all floats: lay out entire remainder at full width cw. */
            if (!did_split && pos == 0 && !prefix) {
                return layout_inline_run(bc, ctx, n, run, run_count, ox, oy + y_in_block, cw, ch, perform);
            }
            if (perform) {
                LpLayoutNode *rem = make_text_segment(bc, ctx->doc, target, &target->style,
                                                      raw + pos, raw_len - pos, false, !on_line1);
                if (!rem) return 0.0f;
                insert_child_at(bc, n, insert_idx++, rem);
                LP_BC_CHECK(bc, 0.0f);
                did_split = true;
                float rw = clamp_w(bc, ctx, rem, fit_content(bc, ctx, rem, cw), cw);
                float rh = layout_at(bc, ctx, rem, rw, NAN, cw, ch, true);
                LP_BC_CHECK(bc, 0.0f);
                float shift = fmaxf(0.0f, cw - rw) * factor;
                rem->x = ox + shift;
                rem->y = oy + y_in_block + cur_y;
                cur_y += rh;
            } else {
                char *tmp_raw = (char *)build_malloc(bc, raw_len - pos + 1);
                if (!tmp_raw) return 0.0f;
                memcpy(tmp_raw, raw + pos, raw_len - pos);
                tmp_raw[raw_len - pos] = '\0';
                char *tmp_disp = build_transform(bc, tmp_raw, target->style.text_transform);
                if (!tmp_disp) { build_free(bc, tmp_raw); return 0.0f; }
                LpComputedStyle probe_st = target->style;
                if (!on_line1) probe_st.text_indent = lp_len_px(0.0f);
                bool wraps = (probe_st.white_space != LP_WS_NOWRAP && probe_st.white_space != LP_WS_PRE);
                LpTextMetrics mr = {0};
                build_measure(bc, ctx->tm, tmp_disp, &probe_st, wraps ? cw : INFINITY, 0, &mr);
                build_free(bc, tmp_disp);
                build_free(bc, tmp_raw);
                LP_BC_CHECK(bc, 0.0f);
                cur_y += mr.height;
            }
            pos = raw_len;
            break;
        }

        float indent_px = (on_line1 && lp_text_indent_is_nonzero(st)) ? lp_len_resolve(st->text_indent, cw) : 0.0f;
        float fit_avail = fmaxf(0.0f, band_w - indent_px);
        size_t fit_len = 0, next_pos = 0;
        find_line_fit_end(bc, ctx->tm, raw + pos, raw_len - pos, st, fit_avail, !narrowed, &fit_len, &next_pos);
        LP_BC_CHECK(bc, 0.0f);

        if (fit_len == 0 && narrowed) {
            /* First word didn't fit beside float: step down (1px scan for shaped floats,
             * direct jump to shallowest bottom for rectangular floats). */
            float cur_abs_y = y_in_block + cur_y;
            float next_y = cur_abs_y;
            if (float_step_down_for_width(ft, cur_abs_y, est_lh, cw, band_w, 0.0f, &next_y) &&
                next_y > cur_abs_y + 1e-4f) {
                cur_y = next_y - y_in_block;
                continue;
            }
            /* Fallback: force at least one word so we always make progress. */
            find_line_fit_end(bc, ctx->tm, raw + pos, raw_len - pos, st, fit_avail, true, &fit_len, &next_pos);
            LP_BC_CHECK(bc, 0.0f);
            if (fit_len == 0) break;
        }

        if (perform) {
            LpLayoutNode *seg = make_text_segment(bc, ctx->doc, target, st,
                                                  raw + pos, fit_len, true, !on_line1);
            if (!seg) return 0.0f;
            insert_child_at(bc, n, insert_idx++, seg);
            LP_BC_CHECK(bc, 0.0f);
            did_split = true;
            float sw;
            if (on_line1 && lp_text_indent_is_nonzero(&seg->style)) {
                sw = clamp_w(bc, ctx, seg, band_w, band_w);
            } else {
                sw = clamp_w(bc, ctx, seg, fit_content(bc, ctx, seg, band_w), band_w);
            }
            float sh = layout_at(bc, ctx, seg, sw, NAN, band_w, ch, true);
            LP_BC_CHECK(bc, 0.0f);
            float shift = fmaxf(0.0f, band_w - sw) * factor;
            seg->x = ox + bl + shift;
            seg->y = oy + y_in_block + cur_y;
            /* CSS 2.2 §10.6.1: inline ::first-line background spans the font content area,
             * centered inside the line box rather than filling half-leading. */
            if (is_fl && st->line_height_kind != LP_LH_NORMAL &&
                (seg->style.author_bg || ((seg->style.background_color >> 24) & 0xFFu) > 0 ||
                 seg->style.has_gradient || seg->style.bg.image_count > 0)) {
                LpComputedStyle norm_probe = seg->style;
                norm_probe.line_height_kind = LP_LH_NORMAL;
                float norm_h = lp_measurer_line_height(ctx->tm, &norm_probe);
                if (norm_h > 0.0f && norm_h < sh - 0.5f) {
                    seg->style.line_height_kind = LP_LH_NORMAL;
                    seg->height = norm_h;
                    seg->y += (sh - norm_h) * 0.5f;
                }
            }
            cur_y += sh;
        } else {
            char *tmp_raw = (char *)build_malloc(bc, fit_len + 1);
            if (!tmp_raw) return 0.0f;
            memcpy(tmp_raw, raw + pos, fit_len);
            tmp_raw[fit_len] = '\0';
            char *tmp_disp = build_transform(bc, tmp_raw, st->text_transform);
            if (!tmp_disp) { build_free(bc, tmp_raw); return 0.0f; }
            LpComputedStyle probe_st = *st;
            probe_st.white_space = LP_WS_NOWRAP;
            probe_st.text_indent = lp_len_px(0.0f);
            LpTextMetrics ml = {0};
            build_measure(bc, ctx->tm, tmp_disp, &probe_st, INFINITY, 0, &ml);
            build_free(bc, tmp_disp);
            build_free(bc, tmp_raw);
            LP_BC_CHECK(bc, 0.0f);
            cur_y += ml.height;
        }
        pos += next_pos;
        on_line1 = false;
    }

    if (perform && did_split) {
        target->style.display = LP_DISP_NONE;
        n->pseudo4_lines_split = true;
    }

    /* Any trailing inline siblings after prefix+target lay out normally below. */
    if (has_fl_prefix && run_count > 2) {
        cur_y += layout_inline_run_floats(bc, ctx, n, run + 2, run_count - 2, ft,
                                          ox, oy, y_in_block + cur_y, cw, ch, perform);
    }

    return cur_y;
}

static float collapse_margin_pair(float a, float b) {
    if (a >= 0.0f && b >= 0.0f) return fmaxf(a, b);
    if (a <= 0.0f && b <= 0.0f) return fminf(a, b);
    return a + b;
}

static void layout_inline_run_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                                       LpLayoutNode **run, size_t rcnt,
                                       float ox, float oy, float block_off,
                                       float cw, float ch, bool block_rl, bool inline_rev,
                                       bool perform, float *out_w, float *out_h) {
    if (rcnt == 0) {
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        return;
    }
    if (rcnt == 1 && run[0]->kind == LP_LN_TEXT &&
        run[0]->style.display != LP_DISP_INLINE_BLOCK &&
        run[0]->style.text_combine_upright != LP_TCU_ALL) {
        LpLayoutNode *c = run[0];
        float cpad[4];
        get_padding(c, isfinite(cw) ? cw : 0.0f, cpad);
        float pad_w = cpad[1] + cpad[3] + eff_border_left(c) + eff_border_right(c);
        float pad_h = cpad[0] + cpad[2] + eff_border_top(c) + eff_border_bottom(c);
        float avail_h = isfinite(ch) ? fmaxf(0.0f, ch - pad_h) : INFINITY;
        int32_t eff_clamp = c->effective_line_clamp > 0 ? c->effective_line_clamp : c->style.line_clamp;
        float vw = 0.0f, vh = 0.0f;
        int32_t vlines = 0;
        measure_vertical_text(bc, ctx->tm, c->display_text ? c->display_text : "", &c->style, avail_h, eff_clamp, &vw, &vh, &vlines);
        LP_BC_CHECK_VOID(bc);
        float box_w = vw + pad_w;
        float box_h = isfinite(ch) ? ch : (vh + pad_h);
        if (perform) {
            layout_at(bc, ctx, c, box_w, box_h, isfinite(cw) ? cw : box_w, isfinite(ch) ? ch : box_h, true);
            LP_BC_CHECK_VOID(bc);
            float total_w = isfinite(cw) ? cw : (block_off + box_w);
            c->x = ox + (block_rl ? (total_w - block_off - box_w) : block_off);
            c->y = oy;
        }
        if (out_w) *out_w = box_w;
        if (out_h) *out_h = vh + pad_h;
        return;
    }

    float *iw = build_calloc(bc, rcnt, sizeof(float));
    float *ih = build_calloc(bc, rcnt, sizeof(float));
    float (*im)[4] = build_calloc(bc, rcnt, sizeof(*im));
    if (!iw || !ih || !im) {
        build_free(bc, im);
        build_free(bc, ih);
        build_free(bc, iw);
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        return;
    }
    float ref_cw = isfinite(cw) ? cw : 0.0f;
    for (size_t i = 0; i < rcnt; i++) {
        LpLayoutNode *c = run[i];
        get_margins(c, ref_cw, im[i]);
        if (c->kind == LP_LN_TEXT) {
            float cpad[4];
            get_padding(c, ref_cw, cpad);
            float pw = cpad[1] + cpad[3] + eff_border_left(c) + eff_border_right(c);
            float ph = cpad[0] + cpad[2] + eff_border_top(c) + eff_border_bottom(c);
            float vw = 0.0f, vh = 0.0f;
            measure_vertical_text(bc, ctx->tm, c->display_text ? c->display_text : "", &c->style,
                                  isfinite(ch) ? fmaxf(0.0f, ch - ph) : INFINITY, 0, &vw, &vh, NULL);
            iw[i] = vw + pw;
            ih[i] = vh + ph;
        } else {
            float sw = spec_width(c, ref_cw, ch);
            float sh = spec_height(c, isfinite(sw) ? sw : NAN, ref_cw, ch);
            if (!isnan(sw)) iw[i] = clamp_w(bc, ctx, c, sw, ref_cw);
            else if (lp_wm_is_vertical(c->style.writing_mode)) iw[i] = clamp_w(bc, ctx, c, vertical_auto_width(bc, ctx, c, cw, ch, sh), ref_cw);
            else iw[i] = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, isfinite(cw) ? cw : INFINITY), ref_cw);
            if (!isnan(sh) && !has_input_error(c)) ih[i] = clamp_h(c, sh, ref_cw, ch);
            else ih[i] = layout_at(bc, ctx, c, iw[i], NAN, isfinite(cw) ? cw : iw[i], ch, false);
        }
        if (LP_BC_FAILED(bc)) { build_free(bc, im); build_free(bc, ih); build_free(bc, iw); return; }
    }

    float col_x = 0.0f;
    float max_h = 0.0f;
    size_t ls = 0;
    while (ls < rcnt) {
        size_t le = ls;
        float line_h = 0.0f;
        float col_w = 0.0f;
        float max_left_ext = 0.0f;
        float max_right_ext = 0.0f;
        while (le < rcnt) {
            float outer_h = ih[le] + im[le][0] + im[le][2];
            float outer_w = iw[le] + im[le][1] + im[le][3];
            if (le > ls && isfinite(ch) && line_h + outer_h > ch + 0.01f) break;
            line_h += outer_h;
            if (outer_w > col_w) col_w = outer_w;
            if (is_ruby(&run[le]->style) && run[le]->has_ruby_metrics) {
                if (run[le]->ruby_under_extra > max_left_ext) max_left_ext = run[le]->ruby_under_extra;
                if (run[le]->ruby_over_extra > max_right_ext) max_right_ext = run[le]->ruby_over_extra;
            }
            le++;
        }
        float full_col_w = max_left_ext + col_w + max_right_ext;
        if (line_h > max_h) max_h = line_h;
        if (perform) {
            float total_w = isfinite(cw) ? cw : (block_off + col_x + full_col_w);
            float total_h = isfinite(ch) ? ch : line_h;
            float free_h = fmaxf(0.0f, total_h - line_h);
            float start_y = 0.0f;
            if (n->style.text_align == LP_TA_CENTER) start_y = free_h * 0.5f;
            else if (n->style.text_align == LP_TA_RIGHT || n->style.text_align == LP_TA_END) start_y = free_h;
            float cy = start_y;
            float col_left_x = block_rl ? (total_w - block_off - col_x - full_col_w) : (block_off + col_x);
            for (size_t k = ls; k < le; k++) {
                LpLayoutNode *c = run[k];
                layout_at(bc, ctx, c, iw[k], ih[k], isfinite(cw) ? cw : iw[k], isfinite(ch) ? ch : ih[k], true);
                if (LP_BC_FAILED(bc)) { build_free(bc, im); build_free(bc, ih); build_free(bc, iw); return; }
                float base_x = col_left_x + max_left_ext + im[k][3] + (col_w - (iw[k] + im[k][1] + im[k][3])) * 0.5f;
                float iy = cy + (inline_rev ? im[k][2] : im[k][0]);
                c->x = ox + base_x;
                c->y = oy + (inline_rev ? (total_h - iy - ih[k]) : iy);
                cy += ih[k] + im[k][0] + im[k][2];
            }
        }
        col_x += full_col_w;
        ls = le;
    }

    build_free(bc, im);
    build_free(bc, ih);
    build_free(bc, iw);
    if (out_w) *out_w = col_x;
    if (out_h) *out_h = max_h;
}

static void layout_block_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                                  float ox, float oy, float cw, float ch, bool perform,
                                  float *out_w, float *out_h) {
    LpLayoutNode **kids = NULL;
    size_t kcnt = collect_in_flow(bc, n, &kids);
    if (kcnt == 0) {
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        return;
    }

    bool block_rl = lp_wm_is_block_rl(n->style.writing_mode);
    bool inline_rev = lp_wm_is_inline_reversed(n->style.writing_mode, n->style.direction_rtl);
    float ref_cw = isfinite(cw) ? cw : 0.0f;

    LpLayoutNode **run = build_malloc(bc, build_product(bc, kcnt, sizeof(LpLayoutNode *)));
    if (!run) {
        build_free(bc, kids);
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        return;
    }
    size_t rcnt = 0;

    float block_pos = 0.0f;
    float prev_me = 0.0f;
    bool have_prev_margin = false;
    float max_h = 0.0f;

    for (size_t i = 0; i < kcnt; i++) {
        LpLayoutNode *c = kids[i];
        if (is_inline_level(&c->style)) {
            run[rcnt++] = c;
            continue;
        }
        if (rcnt > 0) {
            if (have_prev_margin) { block_pos += prev_me; have_prev_margin = false; prev_me = 0.0f; }
            float rw = 0.0f, rh = 0.0f;
            layout_inline_run_vertical(bc, ctx, n, run, rcnt, ox, oy, block_pos, cw, ch, block_rl, inline_rev, perform, &rw, &rh);
            if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); return; }
            block_pos += rw;
            if (rh > max_h) max_h = rh;
            rcnt = 0;
        }

        float m[4];
        get_margins(c, ref_cw, m);
        float sh = spec_height(c, NAN, ref_cw, ch);
        float child_forced_h = NAN;
        if (!isnan(sh) && !has_input_error(c)) {
            child_forced_h = clamp_h(c, sh, ref_cw, ch);
        } else if (isnan(sh) && isfinite(ch) && c->kind != LP_LN_BUTTON && c->kind != LP_LN_INPUT && !is_table(&c->style) &&
                   lp_wm_is_vertical(c->style.writing_mode)) {
            float avail_h = fmaxf(0.0f, ch - m[0] - m[2]);
            child_forced_h = clamp_h(c, avail_h, ref_cw, ch);
        }

        float sw = spec_width(c, ref_cw, ch);
        float child_w;
        if (!isnan(sw)) {
            child_w = clamp_w(bc, ctx, c, sw, ref_cw);
        } else if (lp_wm_is_vertical(c->style.writing_mode)) {
            child_w = clamp_w(bc, ctx, c, vertical_auto_width(bc, ctx, c, cw, ch, child_forced_h), ref_cw);
        } else {
            child_w = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, isfinite(cw) ? cw : INFINITY), ref_cw);
        }

        float actual_h = layout_at(bc, ctx, c, child_w, child_forced_h, isfinite(cw) ? cw : child_w, ch, perform);
        if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); return; }
        float ms = block_rl ? m[1] : m[3];
        float me = block_rl ? m[3] : m[1];
        float gap = have_prev_margin ? collapse_margin_pair(prev_me, ms) : ms;
        float c_block_start = block_pos + gap;
        block_pos = c_block_start + child_w;
        prev_me = me;
        have_prev_margin = true;

        bool auto_t = lp_len_is_auto(c->style.margin_top);
        bool auto_b = lp_len_is_auto(c->style.margin_bottom);
        float ref_h = isfinite(ch) ? ch : (actual_h + m[0] + m[2]);
        float free_y = ref_h - actual_h - m[0] - m[2];
        float cy;
        if (free_y > 0.0f && (auto_t || auto_b)) {
            cy = (auto_t && auto_b) ? (m[0] + free_y * 0.5f) : (auto_t ? (m[0] + free_y) : m[0]);
        } else if (inline_rev && !(auto_t && auto_b) && (!auto_t || free_y <= 0.0f)) {
            cy = ref_h - actual_h - m[2];
        } else {
            cy = m[0];
        }

        if (perform) {
            float total_w = isfinite(cw) ? cw : block_pos;
            c->x = ox + (block_rl ? (total_w - c_block_start - child_w) : c_block_start);
            c->y = oy + cy;
        }
        float outer_h = actual_h + m[0] + m[2];
        if (outer_h > max_h) max_h = outer_h;
    }

    if (rcnt > 0) {
        if (have_prev_margin) { block_pos += prev_me; have_prev_margin = false; prev_me = 0.0f; }
        float rw = 0.0f, rh = 0.0f;
        layout_inline_run_vertical(bc, ctx, n, run, rcnt, ox, oy, block_pos, cw, ch, block_rl, inline_rev, perform, &rw, &rh);
        block_pos += rw;
        if (rh > max_h) max_h = rh;
    }
    if (have_prev_margin) block_pos += prev_me;

    build_free(bc, run);
    build_free(bc, kids);
    if (out_w) *out_w = block_pos;
    if (out_h) *out_h = max_h;
}

static float vertical_auto_width(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float cb_w, float cb_h, float forced_h) {
    const LpComputedStyle *s = &n->style;
    float ref_cbw = isfinite(cb_w) ? cb_w : 0.0f;
    float pad[4];
    get_padding(n, ref_cbw, pad);
    float pad_h = pad[1] + pad[3];
    float pad_v = pad[0] + pad[2];
    float b_h = eff_border_left(n) + eff_border_right(n);
    float b_v = eff_border_top(n) + eff_border_bottom(n);

    if ((s->container_type & LP_CONTAINER_SIZE) != 0u || (lp_style_effective_contain(s) & LP_CONTAIN_SIZE) != 0) {
        return pad_h + b_h + lp_style_contain_intrinsic_px(s->contain_intrinsic_width);
    }

    float inner_h = NAN;
    if (!isnan(forced_h)) {
        inner_h = fmaxf(0.0f, forced_h - pad_v - b_v);
    } else {
        float sh = spec_height(n, NAN, ref_cbw, cb_h);
        if (!isnan(sh)) {
            inner_h = fmaxf(0.0f, clamp_h(n, sh, ref_cbw, cb_h) - pad_v - b_v);
        } else {
            float mxh = max_height_of(n, ref_cbw, cb_h);
            if (isfinite(mxh)) inner_h = fmaxf(0.0f, mxh - pad_v - b_v);
        }
    }

    float content_w = 0.0f;
    if (n->kind == LP_LN_TEXT || (n->kind == LP_LN_BUTTON && n->child_count == 0)) {
        const char *t = n->display_text ? n->display_text : "";
        if (!*t) {
            content_w = (n->kind == LP_LN_BUTTON) ? lp_measurer_line_height(ctx->tm, s) : 0.0f;
        } else {
            int32_t eff_clamp = n->effective_line_clamp > 0 ? n->effective_line_clamp : s->line_clamp;
            measure_vertical_text(bc, ctx->tm, t, s, inner_h, eff_clamp, &content_w, NULL, NULL);
        }
    } else if (is_flex(s)) {
        layout_flex_ex(bc, ctx, n, 0.0f, 0.0f, NAN, inner_h, 0.0f, INFINITY, false, &content_w);
    } else if (is_grid(s)) {
        layout_grid_vertical(bc, ctx, n, 0.0f, 0.0f, NAN, inner_h, false, &content_w, NULL);
    } else if (is_ruby(s)) {
        layout_ruby(bc, ctx, n, 0.0f, 0.0f, NAN, inner_h, false, &content_w);
    } else {
        layout_block_vertical(bc, ctx, n, 0.0f, 0.0f, NAN, inner_h, false, &content_w, NULL);
    }
    return content_w + pad_h + b_h;
}

static void free_owned_float_shapes(BuildControl *bc, LpFloatTracker *ft) {
    if (!ft) return;
    for (size_t i = 0; i < ft->count; i++) {
        if (!ft->items[i].shape_borrowed && ft->items[i].shape) {
            build_free(bc, (void *)ft->items[i].shape);
            ft->items[i].shape = NULL;
            ft->items[i].shape_fn = NULL;
        }
    }
}

static float layout_block_ex(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                             float ox, float oy, float cw, float ch, bool perform,
                             const LpFloatTracker *parent_floats) {
    LpLayoutNode **kids = NULL;
    size_t kcnt = collect_in_flow(bc, n, &kids);
    if (kcnt == 0) return 0.0f;

    LpFloatTracker ft;
    lp_float_tracker_init(&ft);
    bool has_floats = false;
    if (parent_floats && parent_floats->count > 0) {
        for (size_t i = 0; i < parent_floats->count && ft.count < LP_FLOAT_TRACKER_MAX; i++) {
            ft.items[ft.count] = parent_floats->items[i];
            ft.items[ft.count].shape_borrowed = true;
            ft.count++;
        }
        if (ft.count > 0) has_floats = true;
    }
    if (!has_floats) {
        for (size_t i = 0; i < kcnt; i++) {
            if (kids[i]->style.css_float != LP_FLOAT_NONE) {
                has_floats = true;
                break;
            }
        }
    }

    float y = 0.0f;
    float my_bsa = ctx ? ctx->active_ruby_bsa : 0.0f;
    if (ctx) ctx->active_ruby_bsa = 0.0f;
    BlockMarginStrut pending={0};
    bool top_open=true;
    bool first_line_consumed = false;
    bool collapse_first_top = can_collapse_top_margin_with_first_child(n, cw);
    LpLayoutNode **run = build_malloc(bc, build_product(bc,kcnt,sizeof(LpLayoutNode *)));
    if (!run) { build_free(bc, kids); return 0.0f; }
    size_t rcnt = 0;

    int32_t clamp_budget = n->style.line_clamp > 0 ? n->style.line_clamp : 0;
    float clamped_y = -1.0f;
    bool vertical_box = n->style.webkit_box && n->style.webkit_box_orient == LP_BOX_ORIENT_VERTICAL;

    for (size_t i = 0; i < kcnt; i++) {
        LpLayoutNode *c = kids[i];
        if (has_floats && c->style.css_float != LP_FLOAT_NONE) {
            if (rcnt > 0) {
                float gap_r = margin_value(pending);
                y += gap_r;
                pending = (BlockMarginStrut){0};
                if (ctx) ctx->active_ruby_bsa = !first_line_consumed ? fmaxf(0.0f, my_bsa + gap_r) : fmaxf(0.0f, gap_r);
                y += layout_inline_run_ex(bc, ctx, n, run, rcnt, has_floats ? &ft : NULL,
                                          ox, oy, y, cw, ch, !first_line_consumed, perform);
                if (ctx) ctx->active_ruby_bsa = 0.0f;
                if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
                first_line_consumed = true;
                rcnt = 0;
                top_open = false;
            }
            float fm[4];
            get_margins(c, cw, fm);
            float f_min_y = y + ((top_open && collapse_first_top) ? 0.0f : margin_value(pending));
            if (c->style.css_clear != LP_CLEAR_NONE) {
                f_min_y = lp_float_clear_y(&ft, clear_side_mask(c->style.css_clear, n->style.direction_rtl), f_min_y);
            }
            float f_avail = fmaxf(0.0f, cw - fm[1] - fm[3]);
            float f_spec = spec_width(c, cw, ch);
            float f_kw = keyword_width_ex(bc, ctx, c, f_avail, cw, true);
            float fw;
            if (!isnan(f_spec)) {
                fw = clamp_w(bc, ctx, c, f_spec, cw);
            } else if (!isnan(f_kw)) {
                fw = clamp_w(bc, ctx, c, f_kw, cw);
            } else {
                fw = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, f_avail), cw);
            }
            float fh = layout_at(bc, ctx, c, fw, NAN, cw, ch, perform);
            if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
            float fx = 0.0f, fy = f_min_y;
            size_t prev_ft_count = ft.count;
            lp_float_place(&ft, float_is_right(c->style.css_float, n->style.direction_rtl),
                           fw + fm[1] + fm[3], fh + fm[0] + fm[2], f_min_y, cw, &fx, &fy);
            if (ft.count > prev_ft_count && lp_shape_outside_is_active(c->style.shape_outside)) {
                float fpad[4];
                get_padding(c, cw, fpad);
                LpFloatShapeMetrics sm;
                memset(&sm, 0, sizeof(sm));
                sm.border_w = fw;
                sm.border_h = fh;
                sm.margin_top = fm[0];
                sm.margin_right = fm[1];
                sm.margin_bottom = fm[2];
                sm.margin_left = fm[3];
                sm.border_top = eff_border_top(c);
                sm.border_right = eff_border_right(c);
                sm.border_bottom = eff_border_bottom(c);
                sm.border_left = eff_border_left(c);
                sm.padding_top = fpad[0];
                sm.padding_right = fpad[1];
                sm.padding_bottom = fpad[2];
                sm.padding_left = fpad[3];
                float min_dim = fminf(fw, fh);
                for (int ri = 0; ri < 4; ri++) {
                    LpCssLength rl = c->style.radii[ri];
                    float rv = (rl.kind == LP_LEN_VALUE || rl.kind == LP_LEN_CLAMP)
                        ? lp_len_resolve_or(rl, min_dim, 0.0f) : 0.0f;
                    sm.radii[ri] = (isfinite(rv) && rv > 0.0f) ? rv : 0.0f;
                }
                /* Per CSS Shapes Level 1 §5, shape-margin percentage resolves against
                 * the containing block's inline size (`cw`). */
                float sm_px = lp_len_resolve_or(c->style.shape_margin, cw, 0.0f);
                sm.shape_margin_px = (isfinite(sm_px) && sm_px > 0.0f) ? sm_px : 0.0f;
                sm.image_threshold = c->style.shape_image_threshold;
                LpFloatShape *fs = lp_float_shape_build(c->style.shape_outside, &sm);
                if (!fs) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
                if (!build_adopt(bc, fs)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
                LpFloatRect *placed = &ft.items[ft.count - 1];
                placed->shape_borrowed = false;
                placed->shape = fs;
                placed->shape_fn = lp_float_shape_band_x;
            }
            if (perform) {
                c->x = ox + fx + fm[3];
                c->y = oy + fy + fm[0];
            }
            continue;
        }
        if (!vertical_box && is_inline_level(&c->style)) {
            run[rcnt++] = c;
            continue;
        }
        if (rcnt > 0) {
            float gap_r = margin_value(pending);
            y += gap_r;
            pending=(BlockMarginStrut){0};
            if (ctx) ctx->active_ruby_bsa = !first_line_consumed ? fmaxf(0.0f, my_bsa + gap_r) : fmaxf(0.0f, gap_r);
            y += layout_inline_run_ex(bc, ctx, n, run, rcnt, has_floats ? &ft : NULL,
                                      ox, oy, y, cw, ch, !first_line_consumed, perform);
            if (ctx) ctx->active_ruby_bsa = 0.0f;
            if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
            first_line_consumed = true;
            rcnt = 0;
            top_open=false;
        }
        float m[4];
        get_margins(c, cw, m);
        BlockMarginStrut mt=block_margin_top(c,cw,ch);

        if (has_floats && ft.count > 0 && c->style.css_clear != LP_CLEAR_NONE) {
            BlockMarginStrut pre_group = margin_merge(pending, mt);
            float base_y = y + ((top_open && collapse_first_top) ? 0.0f : margin_value(pre_group));
            float cleared_y = lp_float_clear_y(&ft, clear_side_mask(c->style.css_clear, n->style.direction_rtl), base_y);
            if (cleared_y > base_y + 1e-4f) {
                y = cleared_y;
                pending = (BlockMarginStrut){0};
                mt = (BlockMarginStrut){0};
                top_open = false;
            }
        }

        float band_l = 0.0f, band_r = cw;
        float band_w = cw;
        bool avoid_floats = has_floats && ft.count > 0 &&
                            (establishes_bfc(c) || c->kind == LP_LN_TEXT || c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT);
        if (avoid_floats) {
            BlockMarginStrut pre_g = margin_merge(pending, mt);
            float cand_y = y + ((top_open && collapse_first_top) ? 0.0f : margin_value(pre_g));
            /* Per CSS Shapes Level 1, BFC boxes avoid float margin boxes, not shape-outside. */
            lp_float_band_bounds_boxes(&ft, cand_y, 1.0f, cw, &band_l, &band_r);
            band_w = fmaxf(0.0f, band_r - band_l);
            float spec_check = spec_width(c, cw, ch);
            float min_need = (!isnan(spec_check) ? clamp_w(bc, ctx, c, spec_check, cw) : 0.0f) + m[1] + m[3];
            for (size_t step = 0; step < ft.count && !isnan(spec_check) && band_w < cw - 0.5f && min_need > band_w + 0.5f; step++) {
                float next_y = cand_y;
                bool found = false;
                for (size_t fi = 0; fi < ft.count; fi++) {
                    if (ft.items[fi].y1 > cand_y + 1e-4f && ft.items[fi].y0 < cand_y + 1.0f) {
                        if (!found || ft.items[fi].y1 < next_y) {
                            next_y = ft.items[fi].y1;
                            found = true;
                        }
                    }
                }
                if (!found) break;
                cand_y = next_y;
                y = cand_y;
                pending = (BlockMarginStrut){0};
                mt = (BlockMarginStrut){0};
                top_open = false;
                lp_float_band_bounds_boxes(&ft, cand_y, 1.0f, cw, &band_l, &band_r);
                band_w = fmaxf(0.0f, band_r - band_l);
            }
        }

        float avail = fmaxf(0.0f, band_w - m[1] - m[3]);
        float spec = spec_width(c, cw, ch);
        bool auto_shrink = (c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT || is_table(&c->style));
        float kw = keyword_width_ex(bc, ctx, c, avail, cw, auto_shrink);
        float w;
        if (!isnan(spec)) {
            float target = spec;
            if (is_table(&c->style) && c->style.table_layout == LP_TABLE_LAYOUT_AUTO) {
                float tbl_min = table_intrinsic(bc, ctx, c, false);
                if (tbl_min > target) target = tbl_min;
            }
            w = clamp_w(bc, ctx, c, target, cw);
        } else if (!isnan(kw)) w = clamp_w(bc, ctx, c, kw, cw);
        else if (lp_wm_is_vertical(c->style.writing_mode)) w = clamp_w(bc, ctx, c, vertical_auto_width(bc, ctx, c, cw, ch, NAN), cw);
        else if (c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT || is_table(&c->style)) w = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), cw);
        else w = clamp_w(bc, ctx, c, avail, cw);
        if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }

        float ml = m[3];
        bool auto_l = lp_len_is_auto(c->style.margin_left);
        bool auto_r = lp_len_is_auto(c->style.margin_right);
        float free_sp = band_w - w - m[1] - m[3];
        if (free_sp > 0.0f && (auto_l || auto_r)) {
            ml = (auto_l && auto_r) ? (m[3] + free_sp * 0.5f) : (auto_l ? (m[3] + free_sp) : m[3]);
        } else if (n->style.direction_rtl && !(auto_l && auto_r) && (!auto_l || free_sp <= 0.0f)) {
            ml = band_w - w - m[1];
        }

        int32_t saved_clamp = c->effective_line_clamp;
        bool child_clamped_here = false;
        bool append_ellipsis = false;
        int32_t consumed_lines = 0;
        if (clamp_budget > 0 && clamped_y < 0.0f && c->kind == LP_LN_TEXT && c->display_text && *c->display_text) {
            float cpad[4];
            get_padding(c, cw, cpad);
            float child_cw = fmaxf(0.0f, w - (cpad[1] + cpad[3]) - (c->style.border_left + c->style.border_right));
            bool cwraps = (c->style.white_space != LP_WS_NOWRAP && c->style.white_space != LP_WS_PRE);
            LpTextMetrics full_m;
            build_measure(bc, ctx->tm, c->display_text, &c->style, cwraps ? child_cw : INFINITY, 0, &full_m);
            if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
            consumed_lines = full_m.lines > 0 ? full_m.lines : 1;
            bool has_more = false;
            for (size_t j = i + 1; j < kcnt; j++) {
                if (kids[j]->kind != LP_LN_TEXT || (kids[j]->display_text && *kids[j]->display_text)) {
                    has_more = true;
                    break;
                }
            }
            if (consumed_lines > clamp_budget || (consumed_lines == clamp_budget && has_more)) {
                c->effective_line_clamp = clamp_budget;
                child_clamped_here = true;
                append_ellipsis = (consumed_lines == clamp_budget && has_more);
            }
        }

        /* Propagate active floats (including CSS Shapes) into non-BFC block children
         * such as <p> siblings following a float, shifted into the child's content box. */
        LpFloatTracker shifted_ft;
        const LpFloatTracker *saved_pf = ctx->pending_floats;
        ctx->pending_floats = NULL;
        if (has_floats && ft.count > 0 && !avoid_floats && c->kind == LP_LN_BOX &&
            !is_flex(&c->style) && !is_grid(&c->style) && !is_table(&c->style) &&
            !is_multicol_container(&c->style) && !lp_wm_is_vertical(c->style.writing_mode)) {
            float c_pad[4];
            get_padding(c, cw, c_pad);
            BlockMarginStrut pre_g = margin_merge(pending, mt);
            float pre_gap = (top_open && collapse_first_top) ? 0.0f : margin_value(pre_g);
            float dx = band_l + ml + eff_border_left(c) + c_pad[3];
            float dy = y + pre_gap + eff_border_top(c) + c_pad[0];
            lp_float_tracker_init(&shifted_ft);
            for (size_t fi = 0; fi < ft.count && shifted_ft.count < LP_FLOAT_TRACKER_MAX; fi++) {
                const LpFloatRect *r = &ft.items[fi];
                if (r->y1 <= dy + 1e-4f) continue;
                LpFloatRect *sr = &shifted_ft.items[shifted_ft.count++];
                sr->x0 = r->x0 - dx;
                sr->x1 = r->x1 - dx;
                sr->y0 = r->y0 - dy;
                sr->y1 = r->y1 - dy;
                sr->is_right = r->is_right;
                sr->shape_borrowed = true;
                sr->shape = r->shape;
                sr->shape_fn = r->shape_fn;
            }
            if (shifted_ft.count > 0) ctx->pending_floats = &shifted_ft;
        }

        /* Propagate block-start annotation space (collapsed margin gap + child padding-top)
         * into eligible non-BFC block children without border-top, matching Blink BlockLayoutAlgorithm. */
        if (ctx) {
            if (!establishes_bfc(c) && eff_border_top(c) <= 0.0f && !is_ruby(&c->style) &&
                c->kind == LP_LN_BOX && !is_flex(&c->style) && !is_grid(&c->style) &&
                !is_table(&c->style) && !is_multicol_container(&c->style) &&
                !lp_wm_is_vertical(c->style.writing_mode)) {
                float c_pad_b[4];
                get_padding(c, cw, c_pad_b);
                BlockMarginStrut pre_gb = margin_merge(pending, mt);
                float pre_gap_b = (top_open && collapse_first_top) ? 0.0f : margin_value(pre_gb);
                float base_bsa = (!first_line_consumed && top_open) ? my_bsa : 0.0f;
                ctx->pending_ruby_bsa = fmaxf(0.0f, base_bsa + pre_gap_b + c_pad_b[0]);
            } else {
                ctx->pending_ruby_bsa = 0.0f;
            }
        }

        float h=layout_at(bc,ctx,c,w,NAN,cw,ch,perform);
        ctx->pending_floats = saved_pf;
        if (LP_BC_FAILED(bc)) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
        if (!perform && child_clamped_here) c->effective_line_clamp = saved_clamp;
        if (perform && append_ellipsis && c->display_text) {
            size_t dlen = strlen(c->display_text);
            if (dlen < 3 || memcmp(c->display_text + dlen - 3, "\xE2\x80\xA6", 3) != 0) {
                char *ell = build_malloc(bc, dlen + 4);
                if (!ell) { build_free(bc, run); build_free(bc, kids); free_owned_float_shapes(bc, &ft); return 0.0f; }
                memcpy(ell, c->display_text, dlen);
                ell[dlen] = (char)0xE2; ell[dlen + 1] = (char)0x80; ell[dlen + 2] = (char)0xA6; ell[dlen + 3] = '\0';
                build_free(bc, c->display_text);
                c->display_text = ell;
            }
        }
        bool through=block_margins_through(c,cw,ch)&&fabsf(h)<1e-5f;
        BlockMarginStrut group=margin_merge(pending,mt);
        if(through)group=margin_merge(group,block_margin_bottom(c,cw,ch));
        float gap=(top_open&&collapse_first_top)?0:margin_value(group);
        if(perform){c->x=ox+band_l+ml;c->y=oy+y+gap;}
        if(through)pending=group;
        else{y+=gap+h;pending=block_margin_bottom(c,cw,ch);top_open=false;}

        if (clamp_budget > 0 && clamped_y < 0.0f) {
            if (child_clamped_here) {
                clamped_y = y;
                clamp_budget = 0;
            } else if (consumed_lines > 0) {
                clamp_budget -= consumed_lines;
                if (clamp_budget <= 0) {
                    clamped_y = y;
                    clamp_budget = 0;
                }
            }
        }
        first_line_consumed = true;
    }
    if (rcnt > 0) {
        float gap_r = margin_value(pending);
        y += gap_r;
        pending=(BlockMarginStrut){0};
        top_open=false;
        if (ctx) ctx->active_ruby_bsa = !first_line_consumed ? fmaxf(0.0f, my_bsa + gap_r) : fmaxf(0.0f, gap_r);
        y += layout_inline_run_ex(bc, ctx, n, run, rcnt, has_floats ? &ft : NULL,
                                  ox, oy, y, cw, ch, !first_line_consumed, perform);
        if (ctx) ctx->active_ruby_bsa = 0.0f;
        first_line_consumed = true;
    }

    build_free(bc, run);
    build_free(bc, kids);
    if (clamped_y >= 0.0f) {
        free_owned_float_shapes(bc, &ft);
        return clamped_y;
    }
    float out_h = y+((can_collapse_bottom(n,cw,ch)||(top_open&&collapse_first_top))?0:margin_value(pending));
    if (has_floats && establishes_bfc(n)) {
        float fbot = lp_float_max_bottom(&ft);
        if (fbot > out_h) out_h = fbot;
    }
    free_owned_float_shapes(bc, &ft);
    return out_h;
}

static float layout_block(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float ox, float oy, float cw, float ch, bool perform) {
    return layout_block_ex(bc, ctx, n, ox, oy, cw, ch, perform, NULL);
}

/* ---- CSS Multi-column Layout Level 1 (M7e) --------------------------------------------------- */

typedef struct {
    size_t start_idx;
    size_t count;
    bool   is_inline;
    float  w;
    float  ml;
    float  h;
    float  mt;
    float  mb;
    bool   force_break_before;
    bool   force_break_after;
} MulticolItem;

static bool multicol_is_forced_break(LpBreakValue bv) {
    return bv == LP_BREAK_COLUMN || bv == LP_BREAK_ALL || bv == LP_BREAK_PAGE;
}

static bool multicol_pack_items(const MulticolItem *items, size_t icnt, int32_t max_cols,
                                float target_h, bool allow_overflow_cols,
                                int32_t *out_col, float *out_y, int32_t *out_used_cols, float *out_max_h) {
    int32_t col = 0;
    float col_y = 0.0f;
    float prev_mb = 0.0f;
    bool col_empty = true;
    float max_h = 0.0f;
    for (size_t i = 0; i < icnt; i++) {
        const MulticolItem *it = &items[i];
        bool forced = (!col_empty) && (it->force_break_before || (i > 0 && items[i - 1].force_break_after));
        float gap = col_empty ? 0.0f : fmaxf(prev_mb, it->mt);
        float next_y = col_y + gap + it->h;
        if (!col_empty && (forced || next_y > target_h + 0.05f)) {
            if (col_y > max_h) max_h = col_y;
            col++;
            if (!allow_overflow_cols && col >= max_cols) return false;
            col_y = 0.0f;
            prev_mb = 0.0f;
            col_empty = true;
            gap = 0.0f;
        }
        float item_y = col_y + gap;
        if (out_col) out_col[i] = col;
        if (out_y) out_y[i] = item_y;
        col_y = item_y + it->h;
        prev_mb = it->mb;
        col_empty = false;
    }
    if (col_y > max_h) max_h = col_y;
    if (out_used_cols) *out_used_cols = icnt > 0 ? (col + 1) : 0;
    if (out_max_h) *out_max_h = max_h;
    return true;
}

static float layout_multicol(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                             float ox, float oy, float cw, float ch, bool perform) {
    const LpComputedStyle *s = &n->style;
    bool has_spec_w = !lp_len_is_auto(s->column_width);
    float spec_w = has_spec_w ? lp_len_resolve_or(s->column_width, cw, 0.0f) : 0.0f;
    bool gap_normal = !s->has_column_gap;
    float col_gap_spec = s->has_column_gap ? lp_len_resolve_or(s->column_gap, cw, 0.0f) : 0.0f;
    LpMulticolGeometry mg;
    lp_multicol_resolve(s->column_count, spec_w, has_spec_w, cw, col_gap_spec, gap_normal, s->font_size, &mg);

    if (perform) {
        free(n->col_rules);
        n->col_rules = NULL;
        n->col_rule_count = 0;
    }
    if (!mg.is_multicol || mg.col_count <= 1) {
        return layout_block(bc, ctx, n, ox, oy, cw, ch, perform);
    }

    LpLayoutNode **kids = NULL;
    size_t kcnt = collect_in_flow(bc, n, &kids);
    if (kcnt == 0) return 0.0f;

    LpColumnRuleRect *rules = NULL;
    size_t rule_cnt = 0, rule_cap = 0;
    bool draw_rules = perform &&
                      s->column_rule_style != LP_BORDER_NONE &&
                      s->column_rule_style != LP_BORDER_HIDDEN &&
                      s->column_rule_width > 0.0f;

    float cur_y = 0.0f;
    float col_w = mg.col_width;
    float col_gap = mg.col_gap;
    int32_t N = mg.col_count;

    size_t idx = 0;
    while (idx < kcnt) {
        /* 1. Handle column-span: all child */
        if (!is_inline_level(&kids[idx]->style) && kids[idx]->style.column_span == LP_COL_SPAN_ALL) {
            LpLayoutNode *sp = kids[idx++];
            float sm[4];
            get_margins(sp, cw, sm);
            float avail = fmaxf(0.0f, cw - sm[1] - sm[3]);
            float sw_spec = spec_width(sp, cw, ch);
            float sw_kw = keyword_width_ex(bc, ctx, sp, avail, cw, false);
            float sw = !isnan(sw_spec) ? clamp_w(bc, ctx, sp, sw_spec, cw)
                                       : (!isnan(sw_kw) ? clamp_w(bc, ctx, sp, sw_kw, cw)
                                                        : clamp_w(bc, ctx, sp, avail, cw));
            float sml = sm[3];
            bool auto_l = lp_len_is_auto(sp->style.margin_left);
            bool auto_r = lp_len_is_auto(sp->style.margin_right);
            float free_sp = cw - sw - sm[1] - sm[3];
            if (free_sp > 0.0f && (auto_l || auto_r)) {
                sml = (auto_l && auto_r) ? (sm[3] + free_sp * 0.5f) : (auto_l ? (sm[3] + free_sp) : sm[3]);
            }
            float sh = layout_at(bc, ctx, sp, sw, NAN, cw, ch, perform);
            if (LP_BC_FAILED(bc)) { free(rules); build_free(bc, kids); return 0.0f; }
            if (perform) {
                sp->x = ox + sml;
                sp->y = oy + cur_y + sm[0];
            }
            cur_y += sm[0] + sh + sm[2];
            continue;
        }

        /* 2. Collect contiguous non-spanner children into a column group */
        size_t g_start = idx;
        while (idx < kcnt && (is_inline_level(&kids[idx]->style) || kids[idx]->style.column_span != LP_COL_SPAN_ALL)) {
            idx++;
        }
        size_t g_end = idx;
        size_t g_len = g_end - g_start;

        MulticolItem *items = build_malloc(bc, build_product(bc, g_len, sizeof(MulticolItem)));
        if (!items) { free(rules); build_free(bc, kids); return 0.0f; }
        size_t icnt = 0;
        size_t k = g_start;
        while (k < g_end) {
            if (is_inline_level(&kids[k]->style)) {
                size_t r0 = k;
                while (k < g_end && is_inline_level(&kids[k]->style)) k++;
                MulticolItem it = {0};
                it.start_idx = r0;
                it.count = k - r0;
                it.is_inline = true;
                it.w = col_w;
                it.h = layout_inline_run(bc, ctx, n, &kids[r0], it.count, ox, oy + cur_y, col_w, ch, false);
                if (LP_BC_FAILED(bc)) { build_free(bc, items); free(rules); build_free(bc, kids); return 0.0f; }
                items[icnt++] = it;
            } else {
                LpLayoutNode *c = kids[k];
                float cm[4];
                get_margins(c, col_w, cm);
                float avail = fmaxf(0.0f, col_w - cm[1] - cm[3]);
                float c_spec = spec_width(c, col_w, ch);
                bool c_shrink = (c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT || is_table(&c->style));
                float c_kw = keyword_width_ex(bc, ctx, c, avail, col_w, c_shrink);
                float cw_item;
                if (!isnan(c_spec)) cw_item = clamp_w(bc, ctx, c, c_spec, col_w);
                else if (!isnan(c_kw)) cw_item = clamp_w(bc, ctx, c, c_kw, col_w);
                else if (c->kind == LP_LN_BUTTON || c->kind == LP_LN_INPUT || is_table(&c->style))
                    cw_item = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), col_w);
                else cw_item = clamp_w(bc, ctx, c, avail, col_w);
                float cml = cm[3];
                bool auto_l = lp_len_is_auto(c->style.margin_left);
                bool auto_r = lp_len_is_auto(c->style.margin_right);
                float free_sp = col_w - cw_item - cm[1] - cm[3];
                if (free_sp > 0.0f && (auto_l || auto_r)) {
                    cml = (auto_l && auto_r) ? (cm[3] + free_sp * 0.5f) : (auto_l ? (cm[3] + free_sp) : cm[3]);
                }
                MulticolItem it = {0};
                it.start_idx = k;
                it.count = 1;
                it.is_inline = false;
                it.w = cw_item;
                it.ml = cml;
                it.h = layout_at(bc, ctx, c, cw_item, NAN, col_w, ch, false);
                if (LP_BC_FAILED(bc)) { build_free(bc, items); free(rules); build_free(bc, kids); return 0.0f; }
                it.mt = fmaxf(0.0f, cm[0]);
                it.mb = fmaxf(0.0f, cm[2]);
                it.force_break_before = multicol_is_forced_break(c->style.break_before);
                it.force_break_after = multicol_is_forced_break(c->style.break_after);
                items[icnt++] = it;
                k++;
            }
        }

        int32_t *item_col = build_malloc(bc, build_product(bc, icnt, sizeof(int32_t)));
        float *item_y = build_malloc(bc, build_product(bc, icnt, sizeof(float)));
        if (!item_col || !item_y) {
            build_free(bc, item_col);
            build_free(bc, item_y);
            build_free(bc, items);
            free(rules);
            build_free(bc, kids);
            return 0.0f;
        }
        int32_t used_cols = 0;
        float group_h = 0.0f;

        if (s->column_fill == LP_COL_FILL_AUTO && !isnan(ch)) {
            float avail_h = fmaxf(0.0f, ch - cur_y);
            multicol_pack_items(items, icnt, N, avail_h, true, item_col, item_y, &used_cols, &group_h);
        } else {
            float lo = 0.0f, hi = 0.0f;
            for (size_t i = 0; i < icnt; i++) {
                if (items[i].h > lo) lo = items[i].h;
                hi += items[i].h + (i > 0 ? fmaxf(items[i - 1].mb, items[i].mt) : 0.0f);
            }
            if (!multicol_pack_items(items, icnt, N, hi + 1.0f, false, NULL, NULL, NULL, NULL)) {
                /* More forced breaks than N columns: overflow columns allowed at natural height */
                multicol_pack_items(items, icnt, N, hi + 1.0f, true, item_col, item_y, &used_cols, &group_h);
            } else {
                for (int it = 0; it < 24; it++) {
                    float mid = 0.5f * (lo + hi);
                    if (multicol_pack_items(items, icnt, N, mid, false, NULL, NULL, NULL, NULL)) {
                        hi = mid;
                    } else {
                        lo = mid;
                    }
                }
                multicol_pack_items(items, icnt, N, hi, false, item_col, item_y, &used_cols, &group_h);
            }
        }

        if (perform) {
            for (size_t i = 0; i < icnt; i++) {
                int32_t col = item_col[i];
                float col_x = s->direction_rtl
                    ? (ox + (float)(N - 1 - col) * (col_w + col_gap))
                    : (ox + (float)col * (col_w + col_gap));
                if (items[i].is_inline) {
                    layout_inline_run(bc, ctx, n, &kids[items[i].start_idx], items[i].count,
                                      col_x, oy + cur_y + item_y[i], col_w, ch, true);
                } else {
                    LpLayoutNode *c = kids[items[i].start_idx];
                    layout_at(bc, ctx, c, items[i].w, NAN, col_w, ch, true);
                    c->x = col_x + items[i].ml;
                    c->y = oy + cur_y + item_y[i];
                }
                if (LP_BC_FAILED(bc)) {
                    build_free(bc, item_col);
                    build_free(bc, item_y);
                    build_free(bc, items);
                    free(rules);
                    build_free(bc, kids);
                    return 0.0f;
                }
            }
            if (draw_rules && used_cols >= 2 && group_h > 0.0f) {
                for (int32_t b = 0; b < used_cols - 1; b++) {
                    if (rule_cnt == rule_cap) {
                        size_t nc = rule_cap ? rule_cap * 2 : 4;
                        LpColumnRuleRect *nr = (LpColumnRuleRect *)realloc(rules, nc * sizeof(LpColumnRuleRect));
                        if (!nr) break;
                        rules = nr;
                        rule_cap = nc;
                    }
                    float cx = s->direction_rtl
                        ? (ox + (float)(N - 1 - b) * col_w + ((float)(N - 2 - b) + 0.5f) * col_gap)
                        : (ox + (float)(b + 1) * col_w + ((float)b + 0.5f) * col_gap);
                    float rule_h = (s->column_fill == LP_COL_FILL_AUTO && !isnan(ch) && ch > group_h && k == kcnt && cur_y == 0.0f)
                        ? ch : group_h;
                    rules[rule_cnt++] = (LpColumnRuleRect){
                        .x = cx - s->column_rule_width * 0.5f,
                        .y = oy + cur_y,
                        .w = s->column_rule_width,
                        .h = rule_h
                    };
                }
            }
        }

        cur_y += group_h;
        build_free(bc, item_col);
        build_free(bc, item_y);
        build_free(bc, items);
    }

    if (perform) {
        n->col_rules = rules;
        n->col_rule_count = rule_cnt;
    } else {
        free(rules);
    }
    build_free(bc, kids);
    return cur_y;
}

/* ---- CSS Flexbox (§9) ------------------------------------------------------------------------ */

static LpAlignContentMode align_content_mode(LpAlign a) {
    switch (a) {
    case LP_ALIGN_FLEX_START:    return LP_AC_START;
    case LP_ALIGN_BASELINE:      return LP_AC_START;
    case LP_ALIGN_FLEX_END:      return LP_AC_END;
    case LP_ALIGN_CENTER:        return LP_AC_CENTER;
    case LP_ALIGN_SPACE_BETWEEN: return LP_AC_SPACE_BETWEEN;
    case LP_ALIGN_SPACE_AROUND:  return LP_AC_SPACE_AROUND;
    case LP_ALIGN_SPACE_EVENLY:  return LP_AC_SPACE_EVENLY;
    case LP_ALIGN_STRETCH:       return LP_AC_STRETCH;
    default:                     return LP_AC_NORMAL;
    }
}

static LpAlign align_of_item(const LpLayoutNode *c, const LpComputedStyle *cs) {
    LpAlign a = (c->style.align_self == LP_ALIGN_AUTO) ? cs->align_items : c->style.align_self;
    if (a == LP_ALIGN_NORMAL) a = LP_ALIGN_STRETCH;
    if (a == LP_ALIGN_BASELINE) a = LP_ALIGN_FLEX_START;
    return a;
}

static float flex_content_height_ignoring_height(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c,
                                                 float cross_w, float cw, float ch) {
    if (c->style.height.kind == LP_LEN_AUTO &&
        !height_bound_is_intrinsic(c->style.min_height) &&
        !height_bound_is_intrinsic(c->style.max_height)) {
        return layout_at(bc, ctx, c, cross_w, NAN, cw, ch, false);
    }
    LpCssLength saved_h = c->style.height;
    LpCssLength saved_min_h = c->style.min_height;
    LpCssLength saved_max_h = c->style.max_height;
    LpSizeCacheSlot saved_cache[LP_LAYOUT_CACHE_SLOTS];
    uint8_t saved_cursor = c->cache_cursor;
    memcpy(saved_cache, c->cache, sizeof(saved_cache));
    memset(c->cache, 0, sizeof(c->cache));
    c->style.height = lp_len_auto();
    c->style.min_height = lp_len_auto();
    c->style.max_height = lp_len_none();
    float h = layout_at(bc, ctx, c, cross_w, NAN, cw, ch, false);
    c->style.height = saved_h;
    c->style.min_height = saved_min_h;
    c->style.max_height = saved_max_h;
    memcpy(c->cache, saved_cache, sizeof(saved_cache));
    c->cache_cursor = saved_cursor;
    return h;
}

static float flex_base_size(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c, bool row, float avail_main, float cw, float ch, float cross_w) {
    LpCssLength b = c->style.flex_basis;
    if (lp_len_is_calc_size(b)) {
        LpCalcSizeBasis basis = lp_len_calc_size_basis(b);
        float m[4];
        get_margins(c, cw, m);
        float m_main = row ? (m[1] + m[3]) : (m[0] + m[2]);
        float basis_border = 0.0f;
        if (row) {
            switch (basis) {
                case LP_CS_BASIS_AUTO: {
                    float sw = spec_width(c, cw, ch);
                    if (!isnan(sw)) basis_border = sw;
                    else {
                        float kw = keyword_width_ex(bc, ctx, c, avail_main, cw, true);
                        basis_border = !isnan(kw) ? kw : max_content(bc, ctx, c);
                    }
                    break;
                }
                case LP_CS_BASIS_CONTENT:
                    basis_border = compute_intrinsic(bc, ctx, c, true, false);
                    break;
                case LP_CS_BASIS_MAX_CONTENT:
                    basis_border = max_content(bc, ctx, c);
                    break;
                case LP_CS_BASIS_MIN_CONTENT:
                    basis_border = min_content(bc, ctx, c);
                    break;
                case LP_CS_BASIS_FIT_CONTENT:
                    basis_border = fit_content(bc, ctx, c, isnan(avail_main) ? NAN : fmaxf(0.0f, avail_main - m_main));
                    break;
                case LP_CS_BASIS_STRETCH:
                    basis_border = isnan(avail_main) ? max_content(bc, ctx, c) : fmaxf(0.0f, avail_main - m_main);
                    break;
                default:
                    basis_border = 0.0f;
                    break;
            }
        } else {
            switch (basis) {
                case LP_CS_BASIS_AUTO: {
                    float sh = spec_height(c, cross_w, cw, ch);
                    basis_border = (!isnan(sh) && !has_input_error(c)) ? sh : layout_at(bc, ctx, c, cross_w, NAN, cw, ch, false);
                    break;
                }
                case LP_CS_BASIS_CONTENT:
                case LP_CS_BASIS_MIN_CONTENT:
                case LP_CS_BASIS_MAX_CONTENT:
                case LP_CS_BASIS_FIT_CONTENT:
                    basis_border = flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
                    break;
                case LP_CS_BASIS_STRETCH:
                    basis_border = isnan(avail_main)
                        ? flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch)
                        : fmaxf(0.0f, avail_main - m_main);
                    break;
                default:
                    basis_border = 0.0f;
                    break;
            }
        }
        float basis_box = from_border_box(c, basis_border, row, cw);
        float v = lp_len_resolve_calc_size(b, avail_main, basis_box);
        if (!isnan(v)) return to_border_box(c, fmaxf(0.0f, v), row, cw);
    } else if (b.kind == LP_LEN_VALUE || b.kind == LP_LEN_CLAMP) {
        float v = lp_len_resolve(b, avail_main);
        if (!isnan(v)) {
            float eh = (!row && has_input_error(c)) ? measure_input_error(bc, ctx, c, cross_w) : 0.0f;
            LP_BC_CHECK(bc, 0.0f);
            return to_border_box(c, fmaxf(0.0f, v), row, cw) + eh;
        }
    } else if (b.kind == LP_LEN_MIN_CONTENT) {
        return row ? min_content(bc, ctx, c) : flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
    } else if (b.kind == LP_LEN_MAX_CONTENT) {
        return row ? max_content(bc, ctx, c) : flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
    } else if (b.kind == LP_LEN_FIT_CONTENT) {
        return row ? fit_content(bc, ctx, c, avail_main) : flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
    } else if (b.kind == LP_LEN_AUTO) {
        float v = row ? spec_width(c, cw, ch) : spec_height(c, cross_w, cw, ch);
        if (!isnan(v)) {
            float eh = (!row && has_input_error(c)) ? measure_input_error(bc, ctx, c, cross_w) : 0.0f;
            LP_BC_CHECK(bc, 0.0f);
            return v + eh;
        }
        if (row) {
            float kw = keyword_width_ex(bc, ctx, c, avail_main, cw, true);
            if (!isnan(kw)) return kw;
        } else if (lp_len_is_calc_size(c->style.height)) {
            return layout_at(bc, ctx, c, cross_w, NAN, cw, ch, false);
        }
    }
    if (row) return max_content(bc, ctx, c);
    return flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
}

static float flex_min_main(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c, bool row, float cw, float ch, float cross_w) {
    const LpComputedStyle *s = &c->style;
    LpCssLength l = row ? s->min_width : s->min_height;
    float err_h = (!row && has_input_error(c)) ? measure_input_error(bc, ctx, c, cross_w) : 0.0f;
    LP_BC_CHECK(bc, 0.0f);
    float pb = row ? pad_border_h(c, cw) : (pad_border_v(c, cw) + err_h);
    if (lp_len_is_calc_size(l)) {
        if (row) {
            float m[4];
            get_margins(c, cw, m);
            float avail = isnan(cw) ? NAN : fmaxf(0.0f, cw - m[1] - m[3]);
            float cv = resolve_calc_size_width(bc, ctx, c, l, avail, cw, true);
            if (!isnan(cv)) return cv;
        } else {
            float auto_h = flex_content_height_ignoring_height(bc, ctx, c, cross_w, cw, ch);
            float cv = resolve_calc_size_height(c, l, auto_h, cw, ch);
            if (!isnan(cv)) return fmaxf(pb, cv);
        }
        return pb;
    }
    if (l.kind == LP_LEN_VALUE || l.kind == LP_LEN_CLAMP) {
        float v = lp_len_resolve(l, row ? cw : ch);
        return isnan(v) ? pb : (to_border_box(c, fmaxf(0.0f, v), row, cw) + err_h);
    }
    if (l.kind == LP_LEN_MIN_CONTENT && row) return min_content(bc, ctx, c);
    if (l.kind == LP_LEN_MAX_CONTENT && row) return max_content(bc, ctx, c);
    if (l.kind == LP_LEN_FIT_CONTENT && row) return fit_content(bc, ctx, c, cw);
    LpOverflow main_overflow=row?s->overflow_x:s->overflow_y;
    if (main_overflow!=LP_OVERFLOW_VISIBLE&&main_overflow!=LP_OVERFLOW_CLIP) return pb;
    float content = row ? min_content_own(bc, ctx, c) : layout_at(bc, ctx, c, cross_w, NAN, cw, ch, false);
    float spec = row ? spec_width(c, cw, ch) : spec_height(c, cross_w, cw, ch);
    float mx = row ? max_width_of(bc, ctx, c, cw) : max_height_of(c, cw, ch);
    if (!row && !isnan(spec)) spec += err_h;
    if (!row && isfinite(mx)) mx += err_h;
    float v = isnan(spec) ? content : fminf(content, spec);
    return fmaxf(pb, fminf(v, mx));
}

static void resolve_flex_line(BuildControl *bc, LpLayoutNode **items,
                              size_t a,
                              size_t b,
                              float avail_main,
                              float gap,
                              const float *base,
                              const float *hypo,
                              const float *min_m,
                              const float *max_m,
                              const float *main_m,
                              float *target) {
    size_t k = b - a;
    float used = k > 1 ? gap * (float)(k - 1) : 0.0f;
    for (size_t i = a; i < b; i++) used += hypo[i] + main_m[i];
    bool growing = used < avail_main;
    bool *frozen = build_calloc(bc, k, sizeof(bool));
    float *viol = build_calloc(bc, k, sizeof(float));
    if (!frozen || !viol) {
        build_free(bc, viol);
        build_free(bc, frozen);
        return;
    }

    for (size_t j = 0; j < k; j++) {
        size_t i = a + j;
        float f = growing ? items[i]->style.flex_grow : items[i]->style.flex_shrink;
        if (f == 0.0f || (growing && base[i] > hypo[i]) || (!growing && base[i] < hypo[i])) {
            frozen[j] = true;
            target[i] = hypo[i];
        }
    }

    float initial_free = avail_main - (k > 1 ? gap * (float)(k - 1) : 0.0f);
    for (size_t j = 0; j < k; j++) {
        initial_free -= (frozen[j] ? target[a + j] : base[a + j]) + main_m[a + j];
    }

    for (size_t pass = 0; pass <= k; pass++) {
        bool all_frozen = true;
        for (size_t j = 0; j < k; j++) if (!frozen[j]) { all_frozen = false; break; }
        if (all_frozen) break;

        float remaining = avail_main - (k > 1 ? gap * (float)(k - 1) : 0.0f);
        float sum_flex = 0.0f, sum_scaled = 0.0f;
        for (size_t j = 0; j < k; j++) {
            size_t i = a + j;
            remaining -= (frozen[j] ? target[i] : base[i]) + main_m[i];
            if (!frozen[j]) {
                sum_flex += growing ? items[i]->style.flex_grow : items[i]->style.flex_shrink;
                sum_scaled += items[i]->style.flex_shrink * base[i];
            }
        }
        if (sum_flex < 1.0f) {
            float x = initial_free * sum_flex;
            if (fabsf(x) < fabsf(remaining)) remaining = x;
        }

        float total_viol = 0.0f;
        for (size_t j = 0; j < k; j++) {
            if (frozen[j]) continue;
            size_t i = a + j;
            float t;
            if (growing) {
                t = sum_flex > 0.0f ? (base[i] + remaining * items[i]->style.flex_grow / sum_flex) : base[i];
            } else {
                t = sum_scaled > 0.0f ? (base[i] + remaining * (items[i]->style.flex_shrink * base[i]) / sum_scaled) : base[i];
            }
            float cl = fmaxf(min_m[i], fminf(max_m[i], t));
            viol[j] = cl - t;
            target[i] = cl;
            total_viol += viol[j];
        }
        for (size_t j = 0; j < k; j++) {
            if (frozen[j]) continue;
            if (fabsf(total_viol) < 1e-4f ||
                (total_viol > 0.0f && viol[j] > 0.0f) ||
                (total_viol < 0.0f && viol[j] < 0.0f)) {
                frozen[j] = true;
            }
        }
    }

    build_free(bc, viol);
    build_free(bc, frozen);
}

static float layout_flex_ex(BuildControl *bc, LayoutCtx *ctx,
                            LpLayoutNode *n,
                            float ox,
                            float oy,
                            float cw,
                            float ch,
                            float min_ch,
                            float max_ch,
                            bool perform,
                            float *out_w) {
    const LpComputedStyle *s = &n->style;
    bool wm_vert = lp_wm_is_vertical(s->writing_mode);
    bool block_rl = lp_wm_is_block_rl(s->writing_mode);
    bool inline_rev = lp_wm_is_inline_reversed(s->writing_mode, s->direction_rtl);
    bool log_row = is_row(s);
    bool log_rev = is_reverse(s);
    bool row = wm_vert ? !log_row : log_row; /* true => physical horizontal main axis */
    bool rev = wm_vert ? (log_row ? (log_rev ^ inline_rev) : (log_rev ^ block_rl)) : log_rev;
    bool cross_rev = wm_vert ? (log_row ? block_rl : inline_rev) : false;

    LpLayoutNode **items = NULL;
    size_t count = collect_in_flow(bc, n, &items);
    if (count == 0) {
        if (out_w) *out_w = 0.0f;
        return 0.0f;
    }
    if (count > 1) qsort(items, count, sizeof(LpLayoutNode *), cmp_by_order);

    float ref_cw = isfinite(cw) ? cw : 0.0f;
    float main_gap = log_row ? col_gap_px(s, wm_vert ? ch : ref_cw) : row_gap_px(s, wm_vert ? ref_cw : ch);
    float cross_gap = log_row ? row_gap_px(s, wm_vert ? ref_cw : ch) : col_gap_px(s, wm_vert ? ch : ref_cw);

    float *base = build_calloc(bc, count, sizeof(float));
    float *hypo = build_calloc(bc, count, sizeof(float));
    float *min_m = build_calloc(bc, count, sizeof(float));
    float *max_m = build_calloc(bc, count, sizeof(float));
    float *target = build_calloc(bc, count, sizeof(float));
    float *cross = build_calloc(bc, count, sizeof(float));
    float *main_m = build_calloc(bc, count, sizeof(float));
    float (*mar)[4] = build_calloc(bc, count, sizeof(*mar));
    bool  *stretched = build_calloc(bc, count, sizeof(bool));
    size_t (*lines)[2] = NULL;
    float *line_cross = NULL;
    float ret = 0.0f;

    if (LP_BC_FAILED(bc) || !base || !hypo || !min_m || !max_m || !target ||
        !cross || !main_m || !mar || !stretched) goto flex_cleanup;

    for (size_t i = 0; i < count; i++) {
        LpLayoutNode *c = items[i];
        get_margins(c, ref_cw, mar[i]);
        main_m[i] = row ? (mar[i][1] + mar[i][3]) : (mar[i][0] + mar[i][2]);
        if (!row) {
            bool auto_cross = lp_len_is_auto(c->style.margin_left) || lp_len_is_auto(c->style.margin_right);
            float spec = spec_width(c, ref_cw, ch);
            float avail = isfinite(cw) ? fmaxf(0.0f, cw - mar[i][1] - mar[i][3]) : INFINITY;
            if (!isnan(spec)) {
                cross[i] = clamp_w(bc, ctx, c, spec, ref_cw);
            } else {
                bool cross_shrink = !(isfinite(cw) && align_of_item(c, s) == LP_ALIGN_STRETCH && !auto_cross);
                float kw = keyword_width_ex(bc, ctx, c, avail, ref_cw, cross_shrink);
                if (!isnan(kw)) cross[i] = clamp_w(bc, ctx, c, kw, ref_cw);
                else if (isfinite(cw) && align_of_item(c, s) == LP_ALIGN_STRETCH && !auto_cross) {
                    cross[i] = clamp_w(bc, ctx, c, avail, ref_cw);
                    stretched[i] = true;
                } else if (lp_wm_is_vertical(c->style.writing_mode)) {
                    cross[i] = clamp_w(bc, ctx, c, vertical_auto_width(bc, ctx, c, cw, ch, NAN), ref_cw);
                } else {
                    cross[i] = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), ref_cw);
                }
            }
        }
        base[i] = flex_base_size(bc, ctx, c, row, row ? cw : ch, ref_cw, ch, cross[i]);
        min_m[i] = flex_min_main(bc, ctx, c, row, ref_cw, ch, cross[i]);
        max_m[i] = row ? max_width_of(bc, ctx, c, ref_cw) : max_height_of(c, ref_cw, ch);
        if (!row && isfinite(max_m[i]) && has_input_error(c)) {
            max_m[i] += measure_input_error(bc, ctx, c, cross[i]);
        }
        if (LP_BC_FAILED(bc)) goto flex_cleanup;
        if (max_m[i] < min_m[i]) max_m[i] = min_m[i];
        hypo[i] = fmaxf(min_m[i], fminf(max_m[i], base[i]));
    }

    float avail_main = row ? cw : ch;
    float sum_outer = count > 1 ? main_gap * (float)(count - 1) : 0.0f;
    for (size_t i = 0; i < count; i++) sum_outer += hypo[i] + main_m[i];
    bool indef = isnan(avail_main);
    if (indef) avail_main = row ? sum_outer : fmaxf(min_ch, fminf(max_ch, sum_outer));

    lines = build_calloc(bc, count, sizeof(*lines));
    if (!lines) goto flex_cleanup;
    size_t L = 0;
    if (!s->flex_wrap || indef) {
        lines[L][0] = 0;
        lines[L][1] = count;
        L = 1;
    } else {
        size_t start = 0;
        float used = 0.0f;
        for (size_t i = 0; i < count; i++) {
            float ow = hypo[i] + main_m[i];
            if (i > start && used + main_gap + ow > avail_main + 0.01f) {
                lines[L][0] = start;
                lines[L][1] = i;
                L++;
                start = i;
                used = ow;
            } else {
                used += (i > start ? main_gap : 0.0f) + ow;
            }
        }
        lines[L][0] = start;
        lines[L][1] = count;
        L++;
    }

    for (size_t li = 0; li < L; li++) {
        resolve_flex_line(bc, items, lines[li][0], lines[li][1], avail_main, main_gap,
                          base, hypo, min_m, max_m, main_m, target);
        if (LP_BC_FAILED(bc)) goto flex_cleanup;
    }

    if (row) {
        for (size_t i = 0; i < count; i++) {
            LpLayoutNode *c = items[i];
            float sh = spec_height(c, target[i], cw, ch);
            cross[i] = (!isnan(sh) && !has_input_error(c)) ? clamp_h(c, sh, cw, ch)
                                                           : layout_at(bc, ctx, c, target[i], NAN, cw, ch, false);
            if (LP_BC_FAILED(bc)) goto flex_cleanup;
        }
    }

    line_cross = build_calloc(bc, L, sizeof(float));
    if (!line_cross) goto flex_cleanup;
    for (size_t li = 0; li < L; li++) {
        float mx = 0.0f;
        for (size_t i = lines[li][0]; i < lines[li][1]; i++) {
            float oc = cross[i] + (row ? (mar[i][0] + mar[i][2]) : (mar[i][1] + mar[i][3]));
            if (oc > mx) mx = oc;
        }
        line_cross[li] = mx;
    }

    float container_cross = row ? ch : cw;
    /* Single-line (nowrap) containers: the line fills the container cross size. Multi-line
     * (flex-wrap: wrap, even with one line) distribute free cross space per align-content. */
    bool multi_line = s->flex_wrap;
    if (!multi_line && !isnan(container_cross)) line_cross[0] = container_cross;

    float cross_start = 0.0f;
    float cross_between = cross_gap;
    if (multi_line && !isnan(container_cross)) {
        float total = cross_gap * (float)(L - 1);
        for (size_t li = 0; li < L; li++) total += line_cross[li];
        float free_c = container_cross - total;
        float ac_start = 0.0f, ac_between = 0.0f, ac_stretch = 0.0f;
        lp_align_content_distribute(align_content_mode(s->align_content), free_c, L,
                                    &ac_start, &ac_between, &ac_stretch);
        cross_start = ac_start;
        cross_between += ac_between;
        for (size_t li = 0; li < L; li++) line_cross[li] += ac_stretch;
    }

    for (size_t li = 0; li < L; li++) {
        for (size_t i = lines[li][0]; i < lines[li][1]; i++) {
            LpLayoutNode *c = items[i];
            if (row) {
                bool auto_c = lp_len_is_auto(c->style.margin_top) || lp_len_is_auto(c->style.margin_bottom);
                if (align_of_item(c, s) == LP_ALIGN_STRETCH && lp_len_is_auto(c->style.height) &&
                    c->style.aspect_ratio <= 0.0f && !auto_c) {
                    float avail_c = fmaxf(0.0f, line_cross[li] - mar[i][0] - mar[i][2]);
                    if (has_input_error(c)) {
                        float eh = measure_input_error(bc, ctx, c, target[i]);
                        if (LP_BC_FAILED(bc)) goto flex_cleanup;
                        cross[i] = clamp_h(c, fmaxf(0.0f, avail_c - eh), cw, ch) + eh;
                    } else {
                        cross[i] = clamp_h(c, avail_c, cw, ch);
                    }
                    stretched[i] = true;
                }
            } else if (stretched[i] && multi_line) {
                cross[i] = clamp_w(bc, ctx, c, fmaxf(0.0f, line_cross[li] - mar[i][1] - mar[i][3]), cw);
            }
        }
    }

    float cross_pos = cross_start;
    for (size_t li = 0; li < L; li++) {
        size_t a = lines[li][0], b = lines[li][1], k = b - a;
        float used = k > 1 ? main_gap * (float)(k - 1) : 0.0f;
        int auto_margins = 0;
        for (size_t i = a; i < b; i++) {
            used += target[i] + main_m[i];
            LpLayoutNode *c = items[i];
            if (lp_len_is_auto(row ? c->style.margin_left : c->style.margin_top)) auto_margins++;
            if (lp_len_is_auto(row ? c->style.margin_right : c->style.margin_bottom)) auto_margins++;
        }
        float free_m = avail_main - used;
        float start = 0.0f;
        float between = main_gap;
        float auto_share = 0.0f;
        if (auto_margins > 0 && free_m > 0.0f) {
            auto_share = free_m / (float)auto_margins;
        } else {
            LpAlign jc = s->justify_content;
            if (jc == LP_ALIGN_FLEX_END) start = free_m;
            else if (jc == LP_ALIGN_CENTER) start = free_m * 0.5f;
            else if (jc == LP_ALIGN_SPACE_BETWEEN) {
                if (free_m > 0.0f && k > 1) between += free_m / (float)(k - 1);
            } else if (jc == LP_ALIGN_SPACE_AROUND) {
                if (free_m > 0.0f) {
                    start = free_m / (float)k * 0.5f;
                    between += free_m / (float)k;
                } else start = free_m * 0.5f;
            } else if (jc == LP_ALIGN_SPACE_EVENLY) {
                if (free_m > 0.0f) {
                    start = free_m / (float)(k + 1);
                    between += free_m / (float)(k + 1);
                } else start = free_m * 0.5f;
            }
        }

        float total_cross_all = L > 1 ? cross_gap * (float)(L - 1) : 0.0f;
        for (size_t lj = 0; lj < L; lj++) total_cross_all += line_cross[lj];
        float eff_total_cross = (!isnan(container_cross) && !multi_line) ? container_cross : total_cross_all;

        float pos = start;
        for (size_t idx = 0; idx < k; idx++) {
            size_t i = a + idx;
            LpLayoutNode *c = items[i];
            float ms = row ? (rev ? mar[i][1] : mar[i][3]) : (rev ? mar[i][2] : mar[i][0]);
            float me = row ? (rev ? mar[i][3] : mar[i][1]) : (rev ? mar[i][0] : mar[i][2]);
            if (lp_len_is_auto(row ? (rev ? c->style.margin_right : c->style.margin_left)
                                   : (rev ? c->style.margin_bottom : c->style.margin_top))) ms += auto_share;
            if (lp_len_is_auto(row ? (rev ? c->style.margin_left : c->style.margin_right)
                                   : (rev ? c->style.margin_top : c->style.margin_bottom))) me += auto_share;
            float main_off = pos + ms;
            pos += ms + target[i] + me + between;

            float cs_m = row ? (cross_rev ? mar[i][2] : mar[i][0]) : (cross_rev ? mar[i][1] : mar[i][3]);
            float ce_m = row ? (cross_rev ? mar[i][0] : mar[i][2]) : (cross_rev ? mar[i][3] : mar[i][1]);
            float outer_c = cross[i] + cs_m + ce_m;
            bool auto_s = lp_len_is_auto(row ? (cross_rev ? c->style.margin_bottom : c->style.margin_top)
                                             : (cross_rev ? c->style.margin_right : c->style.margin_left));
            bool auto_e = lp_len_is_auto(row ? (cross_rev ? c->style.margin_top : c->style.margin_bottom)
                                             : (cross_rev ? c->style.margin_left : c->style.margin_right));
            float lfree = line_cross[li] - outer_c;
            float cross_off;
            if ((auto_s || auto_e) && lfree > 0.0f) {
                cross_off = cs_m + ((auto_s && auto_e) ? (lfree * 0.5f) : (auto_s ? lfree : 0.0f));
            } else {
                LpAlign al = align_of_item(c, s);
                if (al == LP_ALIGN_FLEX_END) cross_off = cs_m + lfree;
                else if (al == LP_ALIGN_CENTER) cross_off = cs_m + lfree * 0.5f;
                else cross_off = cs_m;
            }

            if (perform) {
                float main_sz = target[i];
                if (row) {
                    float actual_h = layout_at(bc, ctx, c, main_sz, stretched[i] ? cross[i] : NAN, ref_cw, ch, true);
                    if (LP_BC_FAILED(bc)) goto flex_cleanup;
                    float x = rev ? (avail_main - main_off - main_sz) : main_off;
                    float y = cross_rev ? (eff_total_cross - (cross_pos + cross_off + actual_h)) : (cross_pos + cross_off);
                    c->x = ox + x;
                    c->y = oy + y;
                } else {
                    layout_at(bc, ctx, c, cross[i], main_sz, ref_cw, ch, true);
                    if (LP_BC_FAILED(bc)) goto flex_cleanup;
                    float x = cross_rev ? (eff_total_cross - (cross_pos + cross_off + cross[i])) : (cross_pos + cross_off);
                    float y = rev ? (avail_main - main_off - main_sz) : main_off;
                    c->x = ox + x;
                    c->y = oy + y;
                }
            }
        }
        cross_pos += line_cross[li] + cross_between;
    }

    float total_cross = L > 1 ? cross_gap * (float)(L - 1) : 0.0f;
    for (size_t li = 0; li < L; li++) total_cross += line_cross[li];
    if (row) {
        ret = (L == 1 && !isnan(container_cross)) ? container_cross : total_cross;
        if (out_w) *out_w = avail_main;
    } else {
        ret = avail_main;
        if (out_w) *out_w = (L == 1 && !isnan(container_cross)) ? container_cross : total_cross;
    }

flex_cleanup:
    build_free(bc, line_cross);
    build_free(bc, lines);
    build_free(bc, stretched);
    build_free(bc, mar);
    build_free(bc, main_m);
    build_free(bc, cross);
    build_free(bc, target);
    build_free(bc, max_m);
    build_free(bc, min_m);
    build_free(bc, hypo);
    build_free(bc, base);
    build_free(bc, items);
    return ret;
}

static float layout_flex(BuildControl *bc, LayoutCtx *ctx,
                         LpLayoutNode *n,
                         float ox,
                         float oy,
                         float cw,
                         float ch,
                         float min_ch,
                         float max_ch,
                         bool perform) {
    return layout_flex_ex(bc, ctx, n, ox, oy, cw, ch, min_ch, max_ch, perform, NULL);
}

/* ---- CSS Grid Layout (incl. CSS Grid Level 2 Subgrid) ---------------------------------------- */

static float layout_at_with_subgrid(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                                    float w, float forced_h, float cb_w, float cb_h,
                                    bool perform, const SubgridCtx *sg) {
    const SubgridCtx *prev = ctx->pending_subgrid;
    ctx->pending_subgrid = sg;
    float res = layout_at(bc, ctx, n, w, forced_h, cb_w, cb_h, perform);
    ctx->pending_subgrid = prev;
    return res;
}

static void build_child_subgrid_axis(BuildControl *bc,
                                     const float *parent_pos, const float *parent_size,
                                     float parent_eff_gap, const GridLineMap *parent_lmap,
                                     int offset, int span_N,
                                     float sub_box_start, float sub_box_size,
                                     float sub_bp_start, float sub_bp_end,
                                     bool child_has_gap, float child_resolved_gap,
                                     float **out_pos, float **out_size,
                                     SubgridAxis *out_axis) {
    float *tpos = build_calloc(bc, (size_t)span_N, sizeof(float));
    float *tsize = build_calloc(bc, (size_t)span_N, sizeof(float));
    if (!tpos || !tsize) {
        build_free(bc, tpos);
        build_free(bc, tsize);
        *out_pos = NULL;
        *out_size = NULL;
        memset(out_axis, 0, sizeof(*out_axis));
        return;
    }
    float eff_gap = child_has_gap ? child_resolved_gap : parent_eff_gap;
    float gap_delta = child_has_gap ? (0.5f * (child_resolved_gap - parent_eff_gap)) : 0.0f;
    float sub_cs = sub_box_start + sub_bp_start;
    float sub_ce = sub_box_start + sub_box_size - sub_bp_end;
    for (int j = 0; j < span_N; j++) {
        int k = offset + j;
        float ts = (j == 0) ? sub_cs : (parent_pos[k] + gap_delta);
        float te = (j == span_N - 1) ? sub_ce : (parent_pos[k] + parent_size[k] - gap_delta);
        tpos[j] = ts - sub_cs;
        tsize[j] = fmaxf(0.0f, te - ts);
    }
    *out_pos = tpos;
    *out_size = tsize;
    out_axis->count = span_N;
    out_axis->track_pos = tpos;
    out_axis->track_size = tsize;
    out_axis->effective_gap = eff_gap;
    out_axis->parent_lmap = parent_lmap;
    out_axis->parent_offset = offset;
}

static float grid_resolve_item_w(BuildControl *bc, LayoutCtx *ctx, const LpComputedStyle *gs,
                                 LpLayoutNode *c, float area_w, const float m[4], float *out_dx) {
    LpAlign js = (c->style.justify_self == LP_ALIGN_AUTO) ? gs->justify_items : c->style.justify_self;
    if (js == LP_ALIGN_NORMAL) js = LP_ALIGN_STRETCH;
    float spec = spec_width(c, area_w, NAN);
    float avail = fmaxf(0.0f, area_w - m[1] - m[3]);
    float w;
    if (!isnan(spec)) {
        w = clamp_w(bc, ctx, c, spec, area_w);
    } else {
        bool grid_shrink = !(js == LP_ALIGN_STRETCH &&
                             !lp_len_is_auto(c->style.margin_left) && !lp_len_is_auto(c->style.margin_right));
        float kw = keyword_width_ex(bc, ctx, c, avail, area_w, grid_shrink);
        if (!isnan(kw)) w = clamp_w(bc, ctx, c, kw, area_w);
        else if (js == LP_ALIGN_STRETCH &&
                 !lp_len_is_auto(c->style.margin_left) && !lp_len_is_auto(c->style.margin_right)) {
            w = clamp_w(bc, ctx, c, avail, area_w);
        } else {
            w = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), area_w);
        }
    }
    if (out_dx) {
        float fx = area_w - w - m[1] - m[3];
        float dx = (js == LP_ALIGN_CENTER) ? (fx * 0.5f) : ((js == LP_ALIGN_FLEX_END) ? fx : 0.0f);
        if (lp_len_is_auto(c->style.margin_left) && fx > 0.0f) {
            dx = lp_len_is_auto(c->style.margin_right) ? (fx * 0.5f) : fx;
        }
        *out_dx = fmaxf(0.0f, dx);
    }
    return w;
}

static void grid_apply_row_contrib(float *row_h, const bool *row_auto, const bool *row_fr,
                                   int R, float rgap, float ch,
                                   int r0, int r_span, float outer_h) {
    if (r0 < 0 || r_span < 1 || r0 + r_span > R) return;
    if (r_span == 1) {
        if (row_auto[r0] || (row_fr[r0] && isnan(ch))) {
            if (outer_h > row_h[r0]) row_h[r0] = outer_h;
        }
        return;
    }
    int r1 = r0 + r_span;
    float spanned = rgap * (float)(r_span - 1);
    int n_grow = 0;
    for (int r = r0; r < r1; r++) {
        spanned += row_h[r];
        if (row_auto[r] || (row_fr[r] && isnan(ch))) n_grow++;
    }
    if (outer_h <= spanned) return;
    if (n_grow > 0) {
        float add = (outer_h - spanned) / (float)n_grow;
        for (int r = r0; r < r1; r++) {
            if (row_auto[r] || (row_fr[r] && isnan(ch))) row_h[r] += add;
        }
    } else {
        int last = r1 - 1;
        if (row_auto[last] || row_fr[last]) row_h[last] += outer_h - spanned;
    }
}

static void collect_subgrid_row_contribs(BuildControl *bc, LayoutCtx *ctx,
                                         LpLayoutNode *sub,
                                         const float *parent_col_x, const float *parent_col_w,
                                         float parent_eff_cgap, const GridLineMap *parent_col_lmap,
                                         int parent_col_off, int parent_col_span,
                                         float sub_box_x, float sub_w, float sub_cb_w,
                                         int parent_row_off, int row_span,
                                         float parent_eff_rgap, const GridLineMap *parent_row_lmap,
                                         float acc_top_mbp, float acc_bot_mbp,
                                         float *row_h, const bool *row_auto, const bool *row_fr,
                                         int R, float root_rgap, float ch, int depth) {
    if (!sub || row_span < 1 || parent_row_off < 0 || parent_row_off + row_span > R) return;

    float m[4], pad[4];
    get_margins(sub, sub_cb_w, m);
    get_padding(sub, sub_cb_w, pad);
    float bt = eff_border_top(sub), bb = eff_border_bottom(sub);
    float bl = eff_border_left(sub), br = eff_border_right(sub);
    float total_top = acc_top_mbp + m[0] + bt + pad[0];
    float total_bot = acc_bot_mbp + m[2] + bb + pad[2];

    /* Subgrid's own top/bottom MBP always reserves space in edge rows (even if empty or size-contained) */
    if (row_span == 1) {
        grid_apply_row_contrib(row_h, row_auto, row_fr, R, root_rgap, ch,
                               parent_row_off, 1, fmaxf(0.0f, total_top + total_bot));
    } else {
        grid_apply_row_contrib(row_h, row_auto, row_fr, R, root_rgap, ch,
                               parent_row_off, 1, fmaxf(0.0f, total_top));
        grid_apply_row_contrib(row_h, row_auto, row_fr, R, root_rgap, ch,
                               parent_row_off + row_span - 1, 1, fmaxf(0.0f, total_bot));
    }

    if ((lp_style_effective_contain(&sub->style) & LP_CONTAIN_SIZE) != 0 ||
        (sub->style.container_type & LP_CONTAINER_SIZE) != 0u || depth >= 16) {
        return;
    }

    const LpComputedStyle *ss = &sub->style;
    float sub_cw = fmaxf(0.0f, sub_w - (bl + br + pad[1] + pad[3]));
    bool sub_is_col_sg = is_subgrid_axis(sub, true);

    LpLayoutNode **sub_items = NULL;
    size_t sub_cnt = collect_in_flow(bc, sub, &sub_items);
    if (LP_BC_FAILED(bc)) return;
    if (sub_cnt > 1) qsort(sub_items, sub_cnt, sizeof(LpLayoutNode *), cmp_by_order);

    ExpandedTrack *sub_tracks = NULL;
    float *sub_col_x = NULL;
    float *sub_col_w = NULL;
    int sub_C = 0;
    float sub_eff_cgap = 0.0f;
    GridLineMap sub_col_lmap, sub_row_lmap;
    memset(&sub_col_lmap, 0, sizeof(sub_col_lmap));
    memset(&sub_row_lmap, 0, sizeof(sub_row_lmap));
    GridPlacement *sub_pl = NULL;

    grid_line_map_build(bc, &ss->grid_rows, parent_row_lmap, parent_row_off, row_span, true, &sub_row_lmap);
    if (LP_BC_FAILED(bc)) goto sub_row_cleanup;

    if (sub_is_col_sg) {
        SubgridAxis caxis;
        memset(&caxis, 0, sizeof(caxis));
        float resolved_cgap = col_gap_px(ss, sub_cw);
        build_child_subgrid_axis(bc, parent_col_x, parent_col_w, parent_eff_cgap, parent_col_lmap,
                                 parent_col_off, parent_col_span,
                                 sub_box_x, sub_w, bl + pad[3], br + pad[1],
                                 ss->has_column_gap, resolved_cgap,
                                 &sub_col_x, &sub_col_w, &caxis);
        if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
        sub_C = caxis.count;
        sub_eff_cgap = caxis.effective_gap;
        grid_line_map_build(bc, &ss->grid_cols, parent_col_lmap, parent_col_off, sub_C, true, &sub_col_lmap);
        if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
        sub_pl = place_grid_items_ex(bc, ss, sub_items, sub_cnt, NULL, &sub_C,
                                     &sub_col_lmap, &sub_row_lmap, true, true, row_span);
        if (LP_BC_FAILED(bc) || (sub_cnt > 0 && !sub_pl)) goto sub_row_cleanup;
    } else {
        float scgap = col_gap_px(ss, sub_cw);
        sub_C = (int)expand_grid_cols(bc, ss, sub_cw, scgap, &sub_tracks);
        if (LP_BC_FAILED(bc) || sub_C <= 0) goto sub_row_cleanup;
        grid_line_map_build(bc, &ss->grid_cols, NULL, 0, sub_C, false, &sub_col_lmap);
        if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
        sub_pl = place_grid_items_ex(bc, ss, sub_items, sub_cnt, &sub_tracks, &sub_C,
                                     &sub_col_lmap, &sub_row_lmap, false, true, row_span);
        if (LP_BC_FAILED(bc) || (sub_cnt > 0 && !sub_pl)) goto sub_row_cleanup;
        sub_col_w = size_grid_columns_ex(bc, ctx, sub_tracks, sub_C, sub_items, sub_cnt, sub_pl,
                                         &sub_col_lmap, sub_cw, scgap, false, false);
        sub_col_x = build_calloc(bc, (size_t)sub_C, sizeof(float));
        if (LP_BC_FAILED(bc) || !sub_col_w || !sub_col_x) goto sub_row_cleanup;
        float jc_s = 0.0f, jc_b = 0.0f;
        if (sub_C > 0 && ss->justify_content != LP_ALIGN_NORMAL && ss->justify_content != LP_ALIGN_STRETCH) {
            float uc = scgap * (float)(sub_C > 1 ? sub_C - 1 : 0);
            for (int i = 0; i < sub_C; i++) uc += sub_col_w[i];
            lp_align_content_distribute(align_content_mode(ss->justify_content), sub_cw - uc,
                                        (size_t)sub_C, &jc_s, &jc_b, NULL);
        }
        if (sub_C > 0) sub_col_x[0] = jc_s;
        for (int i = 1; i < sub_C; i++) sub_col_x[i] = sub_col_x[i - 1] + sub_col_w[i - 1] + scgap + jc_b;
        sub_eff_cgap = scgap + jc_b;
    }

    float sub_eff_rgap = ss->has_row_gap ? row_gap_px(ss, ch) : parent_eff_rgap;
    float gap_delta = ss->has_row_gap ? (0.5f * (sub_eff_rgap - parent_eff_rgap)) : 0.0f;

    for (size_t k = 0; k < sub_cnt; k++) {
        LpLayoutNode *gc = sub_items[k];
        GridPlacement gp = sub_pl[k];
        if (gp.col < 0 || gp.col + gp.col_span > sub_C) continue;
        if (gp.row < 0 || gp.row + gp.row_span > row_span) continue;

        float gc_area_w = fmaxf(0.0f, (sub_col_x[gp.col + gp.col_span - 1] + sub_col_w[gp.col + gp.col_span - 1]) - sub_col_x[gp.col]);
        float gc_m[4];
        get_margins(gc, gc_area_w, gc_m);
        float gc_dx = 0.0f;
        float gc_w = grid_resolve_item_w(bc, ctx, ss, gc, gc_area_w, gc_m, &gc_dx);
        if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
        float gc_box_x = sub_col_x[gp.col] + gc_m[3] + gc_dx;

        float et = (gp.row == 0) ? total_top : gap_delta;
        float eb = (gp.row + gp.row_span == row_span) ? total_bot : gap_delta;

        if (is_subgrid_axis(gc, false)) {
            collect_subgrid_row_contribs(bc, ctx, gc,
                                         sub_col_x, sub_col_w, sub_eff_cgap, &sub_col_lmap,
                                         gp.col, gp.col_span,
                                         gc_box_x, gc_w, gc_area_w,
                                         parent_row_off + gp.row, gp.row_span,
                                         sub_eff_rgap, &sub_row_lmap,
                                         et, eb,
                                         row_h, row_auto, row_fr, R, root_rgap, ch, depth + 1);
            if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
        } else {
            float gc_h = 0.0f;
            float sh = spec_height(gc, gc_w, gc_area_w, NAN);
            if (!isnan(sh) && !has_input_error(gc)) {
                gc_h = clamp_h(gc, sh, gc_area_w, NAN);
            } else if (is_subgrid_axis(gc, true)) {
                SubgridCtx gc_sg;
                memset(&gc_sg, 0, sizeof(gc_sg));
                float *gp_pos = NULL, *gp_sz = NULL;
                float gpad[4];
                get_padding(gc, gc_area_w, gpad);
                float gbl = eff_border_left(gc), gbr = eff_border_right(gc);
                float gc_cw = fmaxf(0.0f, gc_w - (gbl + gbr + gpad[1] + gpad[3]));
                build_child_subgrid_axis(bc, sub_col_x, sub_col_w, sub_eff_cgap, &sub_col_lmap,
                                         gp.col, gp.col_span,
                                         gc_box_x, gc_w, gbl + gpad[3], gbr + gpad[1],
                                         gc->style.has_column_gap, col_gap_px(&gc->style, gc_cw),
                                         &gp_pos, &gp_sz, &gc_sg.col);
                if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
                gc_sg.has_col = true;
                gc_h = layout_at_with_subgrid(bc, ctx, gc, gc_w, NAN, gc_area_w, NAN, false, &gc_sg);
                build_free(bc, gp_pos);
                build_free(bc, gp_sz);
            } else {
                gc_h = layout_at(bc, ctx, gc, gc_w, NAN, gc_area_w, NAN, false);
            }
            if (LP_BC_FAILED(bc)) goto sub_row_cleanup;
            float outer_h = fmaxf(0.0f, gc_h + gc_m[0] + gc_m[2] + et + eb);
            grid_apply_row_contrib(row_h, row_auto, row_fr, R, root_rgap, ch,
                                   parent_row_off + gp.row, gp.row_span, outer_h);
        }
    }

sub_row_cleanup:
    build_free(bc, sub_pl);
    build_free(bc, sub_col_x);
    build_free(bc, sub_col_w);
    build_free(bc, sub_tracks);
    build_free(bc, sub_items);
    grid_line_map_free(bc, &sub_row_lmap);
    grid_line_map_free(bc, &sub_col_lmap);
}

static void layout_grid_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                                 float ox, float oy, float cw, float ch, bool perform,
                                 float *out_w, float *out_h) {
    const LpComputedStyle *s = &n->style;
    bool block_rl = lp_wm_is_block_rl(s->writing_mode);
    bool inline_rev = lp_wm_is_inline_reversed(s->writing_mode, s->direction_rtl);
    float ref_cw = isfinite(cw) ? cw : 0.0f;

    float cgap = col_gap_px(s, isfinite(ch) ? ch : 0.0f);
    float rgap = row_gap_px(s, ref_cw);

    LpLayoutNode **items = NULL;
    size_t icnt = collect_in_flow(bc, n, &items);
    if (LP_BC_FAILED(bc)) {
        if (out_w) *out_w = 0.0f;
        if (out_h) *out_h = 0.0f;
        return;
    }
    if (icnt > 1) qsort(items, icnt, sizeof(LpLayoutNode *), cmp_by_order);

    ExpandedTrack *tracks = NULL;
    int C = (int)expand_grid_cols(bc, s, ch, cgap, &tracks);
    GridLineMap col_lmap, row_lmap;
    memset(&col_lmap, 0, sizeof(col_lmap));
    memset(&row_lmap, 0, sizeof(row_lmap));
    int explicit_R = (int)s->grid_rows.count;
    GridPlacement *pl = NULL;
    float *col_h = NULL, *col_y = NULL, *col_fr_f = NULL;
    bool *col_fr = NULL, *col_auto = NULL;
    float *row_w = NULL, *row_x = NULL, *row_fr_f = NULL;
    bool *row_fr = NULL, *row_auto = NULL;
    float total_row_w = 0.0f, total_col_h = 0.0f;

    if (LP_BC_FAILED(bc)) goto gv_cleanup;
    grid_line_map_build(bc, &s->grid_rows, NULL, 0, explicit_R, false, &row_lmap);
    if (LP_BC_FAILED(bc)) goto gv_cleanup;
    grid_line_map_build(bc, &s->grid_cols, NULL, 0, C, false, &col_lmap);
    if (LP_BC_FAILED(bc)) goto gv_cleanup;

    pl = place_grid_items_ex(bc, s, items, icnt, &tracks, &C, &col_lmap, &row_lmap, false, false, explicit_R);
    if (LP_BC_FAILED(bc) || (icnt > 0 && !pl)) goto gv_cleanup;

    int R = explicit_R;
    for (size_t i = 0; i < icnt; i++) {
        int end_r = pl[i].row + pl[i].row_span;
        if (end_r > R) R = end_r;
    }
    if (C == 0 || R == 0) goto gv_cleanup;

    /* 1. Size inline (vertical) column tracks along Y */
    col_h = build_calloc(bc, (size_t)C, sizeof(float));
    col_y = build_calloc(bc, (size_t)C, sizeof(float));
    col_fr = build_calloc(bc, (size_t)C, sizeof(bool));
    col_auto = build_calloc(bc, (size_t)C, sizeof(bool));
    col_fr_f = build_calloc(bc, (size_t)C, sizeof(float));
    if (LP_BC_FAILED(bc) || !col_h || !col_y || !col_fr || !col_auto || !col_fr_f) goto gv_cleanup;

    for (int c = 0; c < C; c++) {
        LpTrackKind mn_k, mx_k;
        LpCssLength mn_l, mx_l;
        float mx_fr = 0.0f;
        track_min_max(&tracks[c].track, &mn_k, &mn_l, &mx_k, &mx_l, &mx_fr);
        if (mn_k == LP_TRACK_LENGTH) col_h[c] = fmaxf(0.0f, nz(lp_len_resolve(mn_l, ch)));
        if (mx_k == LP_TRACK_FR) { col_fr[c] = true; col_fr_f[c] = mx_fr; }
        else if (mx_k == LP_TRACK_LENGTH) col_h[c] = fmaxf(col_h[c], nz(lp_len_resolve(mx_l, ch)));
        else col_auto[c] = true;
    }
    for (size_t i = 0; i < icnt; i++) {
        LpLayoutNode *it = items[i];
        GridPlacement p = pl[i];
        float m[4]; get_margins(it, ref_cw, m);
        float sh = spec_height(it, NAN, ref_cw, ch);
        float ih;
        if (!isnan(sh) && !has_input_error(it)) ih = clamp_h(it, sh, ref_cw, ch);
        else {
            float iw = !isnan(spec_width(it, ref_cw, ch)) ? clamp_w(bc, ctx, it, spec_width(it, ref_cw, ch), ref_cw)
                                                          : (lp_wm_is_vertical(it->style.writing_mode) ? vertical_auto_width(bc, ctx, it, cw, ch, NAN) : fit_content(bc, ctx, it, INFINITY));
            ih = layout_at(bc, ctx, it, iw, NAN, ref_cw, ch, false);
        }
        if (LP_BC_FAILED(bc)) goto gv_cleanup;
        float outer_h = ih + m[0] + m[2];
        if (p.col_span == 1 && p.col < C && (col_auto[p.col] || col_fr[p.col])) {
            if (outer_h > col_h[p.col]) col_h[p.col] = outer_h;
        }
    }
    if (isfinite(ch)) {
        float used = cgap * (float)(C > 1 ? C - 1 : 0);
        float fr_sum = 0.0f;
        for (int c = 0; c < C; c++) {
            if (col_fr[c]) fr_sum += col_fr_f[c];
            else used += col_h[c];
        }
        if (fr_sum > 0.0f) {
            float free_h = fmaxf(0.0f, ch - used);
            float per_fr = free_h / fmaxf(1.0f, fr_sum);
            for (int c = 0; c < C; c++) {
                if (col_fr[c]) col_h[c] = fmaxf(col_h[c], per_fr * col_fr_f[c]);
            }
        }
    }
    total_col_h = cgap * (float)(C > 1 ? C - 1 : 0);
    for (int c = 0; c < C; c++) total_col_h += col_h[c];
    float jc_start = 0.0f, jc_between = 0.0f;
    if (isfinite(ch) && s->justify_content != LP_ALIGN_NORMAL && s->justify_content != LP_ALIGN_STRETCH) {
        lp_align_content_distribute(align_content_mode(s->justify_content), ch - total_col_h, (size_t)C,
                                    &jc_start, &jc_between, NULL);
    }
    col_y[0] = jc_start;
    for (int c = 1; c < C; c++) col_y[c] = col_y[c - 1] + col_h[c - 1] + cgap + jc_between;

    /* 2. Size block (horizontal) row tracks along X */
    row_w = build_calloc(bc, (size_t)R, sizeof(float));
    row_x = build_calloc(bc, (size_t)R, sizeof(float));
    row_fr = build_calloc(bc, (size_t)R, sizeof(bool));
    row_auto = build_calloc(bc, (size_t)R, sizeof(bool));
    row_fr_f = build_calloc(bc, (size_t)R, sizeof(float));
    if (LP_BC_FAILED(bc) || !row_w || !row_x || !row_fr || !row_auto || !row_fr_f) goto gv_cleanup;

    for (int r = 0; r < R; r++) {
        const LpGridTrack *rt = NULL;
        if ((size_t)r < s->grid_rows.count) rt = &s->grid_rows.tracks[r];
        else if (s->has_grid_auto_rows) rt = &s->grid_auto_rows;
        if (!rt) { row_auto[r] = true; continue; }
        LpTrackKind mn_k, mx_k;
        LpCssLength mn_l, mx_l;
        float mx_fr = 0.0f;
        track_min_max(rt, &mn_k, &mn_l, &mx_k, &mx_l, &mx_fr);
        if (mn_k == LP_TRACK_LENGTH) row_w[r] = fmaxf(0.0f, nz(lp_len_resolve(mn_l, ref_cw)));
        if (mx_k == LP_TRACK_FR) { row_fr[r] = true; row_fr_f[r] = mx_fr; }
        else if (mx_k == LP_TRACK_LENGTH) row_w[r] = fmaxf(row_w[r], nz(lp_len_resolve(mx_l, ref_cw)));
        else row_auto[r] = true;
    }
    for (size_t i = 0; i < icnt; i++) {
        LpLayoutNode *it = items[i];
        GridPlacement p = pl[i];
        float m[4]; get_margins(it, ref_cw, m);
        float area_h = (p.col_span > 0 && p.col + p.col_span - 1 < C)
            ? fmaxf(0.0f, (col_y[p.col + p.col_span - 1] + col_h[p.col + p.col_span - 1]) - col_y[p.col]) : 0.0f;
        float sw = spec_width(it, ref_cw, ch);
        float iw;
        if (!isnan(sw)) iw = clamp_w(bc, ctx, it, sw, ref_cw);
        else if (lp_wm_is_vertical(it->style.writing_mode)) iw = clamp_w(bc, ctx, it, vertical_auto_width(bc, ctx, it, cw, area_h, area_h), ref_cw);
        else iw = clamp_w(bc, ctx, it, fit_content(bc, ctx, it, isfinite(cw) ? cw : INFINITY), ref_cw);
        if (LP_BC_FAILED(bc)) goto gv_cleanup;
        float outer_w = iw + m[1] + m[3];
        if (p.row_span == 1 && p.row < R && (row_auto[p.row] || row_fr[p.row])) {
            if (outer_w > row_w[p.row]) row_w[p.row] = outer_w;
        }
    }
    if (isfinite(cw)) {
        float used = rgap * (float)(R > 1 ? R - 1 : 0);
        float fr_sum = 0.0f;
        for (int r = 0; r < R; r++) {
            if (row_fr[r]) fr_sum += row_fr_f[r];
            else used += row_w[r];
        }
        if (fr_sum > 0.0f) {
            float free_w = fmaxf(0.0f, cw - used);
            float per_fr = free_w / fmaxf(1.0f, fr_sum);
            for (int r = 0; r < R; r++) {
                if (row_fr[r]) row_w[r] = fmaxf(row_w[r], per_fr * row_fr_f[r]);
            }
        }
    }
    total_row_w = rgap * (float)(R > 1 ? R - 1 : 0);
    for (int r = 0; r < R; r++) total_row_w += row_w[r];
    float ac_start = 0.0f, ac_between = 0.0f;
    if (isfinite(cw) && s->align_content != LP_ALIGN_NORMAL && s->align_content != LP_ALIGN_STRETCH) {
        lp_align_content_distribute(align_content_mode(s->align_content), cw - total_row_w, (size_t)R,
                                    &ac_start, &ac_between, NULL);
    }
    row_x[0] = ac_start;
    for (int r = 1; r < R; r++) row_x[r] = row_x[r - 1] + row_w[r - 1] + rgap + ac_between;

    /* 3. Place items */
    if (perform) {
        float eff_total_w = isfinite(cw) ? cw : total_row_w;
        float eff_total_h = isfinite(ch) ? ch : total_col_h;
        for (size_t i = 0; i < icnt; i++) {
            LpLayoutNode *it = items[i];
            GridPlacement p = pl[i];
            float area_h = (p.col_span > 0 && p.col + p.col_span - 1 < C)
                ? fmaxf(0.0f, (col_y[p.col + p.col_span - 1] + col_h[p.col + p.col_span - 1]) - col_y[p.col]) : 0.0f;
            float area_w = (p.row_span > 0 && p.row + p.row_span - 1 < R)
                ? fmaxf(0.0f, (row_x[p.row + p.row_span - 1] + row_w[p.row + p.row_span - 1]) - row_x[p.row]) : 0.0f;
            float m[4]; get_margins(it, area_w, m);

            LpAlign j_al = (it->style.justify_self != LP_ALIGN_AUTO) ? it->style.justify_self
                         : (s->justify_items != LP_ALIGN_AUTO ? s->justify_items : LP_ALIGN_STRETCH);
            LpAlign a_al = (it->style.align_self != LP_ALIGN_AUTO) ? it->style.align_self
                         : (s->align_items != LP_ALIGN_AUTO ? s->align_items : LP_ALIGN_STRETCH);

            bool auto_t = lp_len_is_auto(it->style.margin_top);
            bool auto_b = lp_len_is_auto(it->style.margin_bottom);
            bool auto_l = lp_len_is_auto(it->style.margin_left);
            bool auto_r = lp_len_is_auto(it->style.margin_right);

            float sh = spec_height(it, NAN, area_w, area_h);
            float ih;
            bool stretch_h = false;
            if (!isnan(sh)) {
                if (!has_input_error(it)) ih = clamp_h(it, sh, area_w, area_h);
                else {
                    float iw_tmp = !isnan(spec_width(it, area_w, area_h)) ? clamp_w(bc, ctx, it, spec_width(it, area_w, area_h), area_w)
                                                                          : (lp_wm_is_vertical(it->style.writing_mode) ? vertical_auto_width(bc, ctx, it, area_w, area_h, NAN) : fit_content(bc, ctx, it, area_w));
                    ih = layout_at(bc, ctx, it, iw_tmp, NAN, area_w, area_h, false);
                }
            } else if ((j_al == LP_ALIGN_STRETCH || j_al == LP_ALIGN_NORMAL) && !auto_t && !auto_b) {
                ih = clamp_h(it, fmaxf(0.0f, area_h - m[0] - m[2]), area_w, area_h);
                stretch_h = true;
            } else {
                float iw_tmp = !isnan(spec_width(it, area_w, area_h)) ? clamp_w(bc, ctx, it, spec_width(it, area_w, area_h), area_w)
                                                                      : (lp_wm_is_vertical(it->style.writing_mode) ? vertical_auto_width(bc, ctx, it, area_w, area_h, NAN) : fit_content(bc, ctx, it, area_w));
                ih = layout_at(bc, ctx, it, iw_tmp, NAN, area_w, area_h, false);
            }

            float sw = spec_width(it, area_w, area_h);
            float iw;
            if (!isnan(sw)) iw = clamp_w(bc, ctx, it, sw, area_w);
            else if ((a_al == LP_ALIGN_STRETCH || a_al == LP_ALIGN_NORMAL) && !auto_l && !auto_r) {
                iw = clamp_w(bc, ctx, it, fmaxf(0.0f, area_w - m[1] - m[3]), area_w);
            } else if (lp_wm_is_vertical(it->style.writing_mode)) {
                iw = clamp_w(bc, ctx, it, vertical_auto_width(bc, ctx, it, area_w, area_h, stretch_h ? ih : NAN), area_w);
            } else {
                iw = clamp_w(bc, ctx, it, fit_content(bc, ctx, it, area_w), area_w);
            }

            float actual_h = layout_at(bc, ctx, it, iw, (stretch_h || (!isnan(sh) && !has_input_error(it))) ? ih : NAN, area_w, area_h, true);
            if (LP_BC_FAILED(bc)) goto gv_cleanup;
            float ms_x = block_rl ? m[1] : m[3];
            float me_x = block_rl ? m[3] : m[1];
            float free_x = area_w - iw - ms_x - me_x;
            float dx = ms_x;
            if (a_al == LP_ALIGN_CENTER) dx = ms_x + free_x * 0.5f;
            else if (a_al == LP_ALIGN_FLEX_END) dx = ms_x + free_x;

            float ms_y = inline_rev ? m[2] : m[0];
            float me_y = inline_rev ? m[0] : m[2];
            float free_y = area_h - actual_h - ms_y - me_y;
            float dy = ms_y;
            if (j_al == LP_ALIGN_CENTER) dy = ms_y + free_y * 0.5f;
            else if (j_al == LP_ALIGN_FLEX_END) dy = ms_y + free_y;

            float bx = row_x[p.row] + dx;
            float by = col_y[p.col] + dy;
            it->x = ox + (block_rl ? (eff_total_w - bx - iw) : bx);
            it->y = oy + (inline_rev ? (eff_total_h - by - actual_h) : by);
        }
    }

gv_cleanup:
    build_free(bc, row_fr_f);
    build_free(bc, row_auto);
    build_free(bc, row_fr);
    build_free(bc, row_x);
    build_free(bc, row_w);
    build_free(bc, col_fr_f);
    build_free(bc, col_auto);
    build_free(bc, col_fr);
    build_free(bc, col_y);
    build_free(bc, col_h);
    build_free(bc, pl);
    grid_line_map_free(bc, &row_lmap);
    grid_line_map_free(bc, &col_lmap);
    build_free(bc, items);
    build_free(bc, tracks);
    if (out_w) *out_w = total_row_w;
    if (out_h) *out_h = total_col_h;
}

static float layout_grid_ex(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n,
                            float ox, float oy, float cw, float ch, bool perform,
                            const SubgridCtx *sg_ctx) {
    const LpComputedStyle *s = &n->style;
    if (lp_wm_is_vertical(s->writing_mode)) {
        float gw = 0.0f, gh = 0.0f;
        layout_grid_vertical(bc, ctx, n, ox, oy, cw, ch, perform, &gw, &gh);
        return gh;
    }
    bool col_subgrid = (sg_ctx && sg_ctx->has_col && sg_ctx->col.count > 0);
    bool row_subgrid = (sg_ctx && sg_ctx->has_row && sg_ctx->row.count > 0);

    float cgap = col_subgrid ? sg_ctx->col.effective_gap : col_gap_px(s, cw);
    float rgap = row_subgrid ? sg_ctx->row.effective_gap : row_gap_px(s, ch);

    LpLayoutNode **items = NULL;
    size_t icnt = collect_in_flow(bc, n, &items);
    if (LP_BC_FAILED(bc)) return 0.0f;
    if (icnt > 1) qsort(items, icnt, sizeof(LpLayoutNode *), cmp_by_order);

    ExpandedTrack *tracks = NULL;
    int C = 0;
    GridLineMap col_lmap, row_lmap;
    memset(&col_lmap, 0, sizeof(col_lmap));
    memset(&row_lmap, 0, sizeof(row_lmap));
    GridPlacement *pl = NULL;
    float *col_w = NULL, *col_x = NULL;
    float *row_h = NULL, *row_y = NULL, *row_fr_f = NULL;
    bool *row_fr = NULL, *row_auto = NULL;
    float *item_w = NULL, *item_dx = NULL, *item_h = NULL;
    float total = 0.0f;

    int explicit_R = row_subgrid ? sg_ctx->row.count : (int)s->grid_rows.count;
    grid_line_map_build(bc, &s->grid_rows,
                        row_subgrid ? sg_ctx->row.parent_lmap : NULL,
                        row_subgrid ? sg_ctx->row.parent_offset : 0,
                        explicit_R, row_subgrid, &row_lmap);
    if (LP_BC_FAILED(bc)) goto grid_cleanup;

    if (col_subgrid) {
        C = sg_ctx->col.count;
        grid_line_map_build(bc, &s->grid_cols, sg_ctx->col.parent_lmap, sg_ctx->col.parent_offset,
                            C, true, &col_lmap);
    } else {
        C = (int)expand_grid_cols(bc, s, cw, cgap, &tracks);
        if (LP_BC_FAILED(bc) || C <= 0) goto grid_cleanup;
        grid_line_map_build(bc, &s->grid_cols, NULL, 0, C, false, &col_lmap);
    }
    if (LP_BC_FAILED(bc)) goto grid_cleanup;

    pl = place_grid_items_ex(bc, s, items, icnt,
                             col_subgrid ? NULL : &tracks, &C,
                             &col_lmap, &row_lmap,
                             col_subgrid, row_subgrid, explicit_R);
    if (LP_BC_FAILED(bc) || (icnt > 0 && !pl)) goto grid_cleanup;

    /* repeat(auto-fit, ...): empty repeated tracks collapse to zero (non-subgrid only). */
    if (!col_subgrid && s->grid_cols.auto_mode == LP_GRID_AUTO_FIT && C > 1 && icnt > 0 && pl) {
        bool *occ = build_calloc(bc, (size_t)C, sizeof(bool));
        bool *in_auto = build_calloc(bc, (size_t)C, sizeof(bool));
        int *map = build_calloc(bc, (size_t)C, sizeof(int));
        if (occ && in_auto && map) {
            for (size_t i = 0; i < icnt; i++) {
                for (int k = pl[i].col; k < pl[i].col + pl[i].col_span && k < C; k++) occ[k] = true;
            }
            for (int k = 0; k < C; k++) in_auto[k] = tracks[k].in_auto;
            size_t nc = lp_grid_autofit_compact(occ, in_auto, (size_t)C, map);
            ExpandedTrack *nt = (nc < (size_t)C) ? build_calloc(bc, nc, sizeof(ExpandedTrack)) : NULL;
            if (nt) {
                for (int k = 0; k < C; k++) if (map[k] >= 0) nt[map[k]] = tracks[k];
                for (size_t i = 0; i < icnt; i++) pl[i].col = map[pl[i].col] >= 0 ? map[pl[i].col] : 0;
                build_free(bc, tracks);
                tracks = nt;
                C = (int)nc;
            }
        }
        build_free(bc, occ);
        build_free(bc, in_auto);
        build_free(bc, map);
        if (LP_BC_FAILED(bc)) goto grid_cleanup;
    }

    float eff_cgap = cgap;
    if (col_subgrid) {
        col_w = build_calloc(bc, (size_t)C, sizeof(float));
        col_x = build_calloc(bc, (size_t)C, sizeof(float));
        if (LP_BC_FAILED(bc) || !col_w || !col_x) goto grid_cleanup;
        memcpy(col_w, sg_ctx->col.track_size, (size_t)C * sizeof(float));
        memcpy(col_x, sg_ctx->col.track_pos, (size_t)C * sizeof(float));
    } else {
        col_w = size_grid_columns_ex(bc, ctx, tracks, C, items, icnt, pl, &col_lmap, cw, cgap, false, false);
        col_x = build_calloc(bc, (size_t)C, sizeof(float));
        if (LP_BC_FAILED(bc) || !col_w || !col_x) goto grid_cleanup;
        float grid_jc_start = 0.0f, grid_jc_between = 0.0f;
        if (!isnan(cw) && C > 0 && s->justify_content != LP_ALIGN_NORMAL && s->justify_content != LP_ALIGN_STRETCH) {
            float used_c = cgap * (float)(C > 1 ? C - 1 : 0);
            for (int i = 0; i < C; i++) used_c += col_w[i];
            float free_c = cw - used_c;
            lp_align_content_distribute(align_content_mode(s->justify_content), free_c, (size_t)C,
                                        &grid_jc_start, &grid_jc_between, NULL);
        }
        if (C > 0) col_x[0] = grid_jc_start;
        for (int i = 1; i < C; i++) col_x[i] = col_x[i - 1] + col_w[i - 1] + cgap + grid_jc_between;
        eff_cgap = cgap + grid_jc_between;
    }

    int R = row_subgrid ? sg_ctx->row.count : (int)s->grid_rows.count;
    if (!row_subgrid) {
        for (size_t i = 0; i < icnt; i++) {
            int end_r = pl[i].row + pl[i].row_span;
            if (end_r > R) R = end_r;
        }
    }
    if (R == 0) goto grid_cleanup;

    row_h = build_calloc(bc, (size_t)R, sizeof(float));
    row_y = build_calloc(bc, (size_t)R, sizeof(float));
    row_fr = row_subgrid ? NULL : build_calloc(bc, (size_t)R, sizeof(bool));
    row_auto = row_subgrid ? NULL : build_calloc(bc, (size_t)R, sizeof(bool));
    row_fr_f = row_subgrid ? NULL : build_calloc(bc, (size_t)R, sizeof(float));
    item_w = icnt ? build_calloc(bc, icnt, sizeof(float)) : NULL;
    item_dx = icnt ? build_calloc(bc, icnt, sizeof(float)) : NULL;
    item_h = icnt ? build_calloc(bc, icnt, sizeof(float)) : NULL;
    if (LP_BC_FAILED(bc) || !row_h || !row_y ||
        (!row_subgrid && (!row_fr || !row_auto || !row_fr_f)) ||
        (icnt && (!item_w || !item_dx || !item_h))) goto grid_cleanup;
    float eff_rgap = rgap;

    if (row_subgrid) {
        memcpy(row_h, sg_ctx->row.track_size, (size_t)R * sizeof(float));
        memcpy(row_y, sg_ctx->row.track_pos, (size_t)R * sizeof(float));
        if (perform) {
            for (size_t i = 0; i < icnt; i++) {
                LpLayoutNode *c = items[i];
                GridPlacement p = pl[i];
                float area_w = (p.col_span > 0 && p.col + p.col_span - 1 < C)
                    ? fmaxf(0.0f, (col_x[p.col + p.col_span - 1] + col_w[p.col + p.col_span - 1]) - col_x[p.col])
                    : 0.0f;
                float m[4];
                get_margins(c, area_w, m);
                item_w[i] = grid_resolve_item_w(bc, ctx, s, c, area_w, m, &item_dx[i]);
                if (LP_BC_FAILED(bc)) goto grid_cleanup;
            }
        }
    } else {
        for (int r = 0; r < R; r++) {
            const LpGridTrack *rt = NULL;
            if ((size_t)r < s->grid_rows.count) rt = &s->grid_rows.tracks[r];
            else if (s->has_grid_auto_rows) rt = &s->grid_auto_rows;
            if (!rt) {
                row_auto[r] = true;
                continue;
            }
            LpTrackKind mn_k, mx_k;
            LpCssLength mn_l, mx_l;
            float mx_fr = 0.0f;
            track_min_max(rt, &mn_k, &mn_l, &mx_k, &mx_l, &mx_fr);
            if (mn_k == LP_TRACK_LENGTH) {
                row_h[r] = fmaxf(0.0f, nz(lp_len_resolve(mn_l, ch)));
            }
            if (mx_k == LP_TRACK_FR) {
                row_fr[r] = true;
                row_fr_f[r] = mx_fr;
            } else if (mx_k == LP_TRACK_LENGTH) {
                row_h[r] = fmaxf(row_h[r], nz(lp_len_resolve(mx_l, ch)));
            } else {
                row_auto[r] = true;
            }
        }

        for (size_t i = 0; i < icnt; i++) {
            LpLayoutNode *c = items[i];
            GridPlacement p = pl[i];
            float area_w = (p.col_span > 0 && p.col + p.col_span - 1 < C)
                ? fmaxf(0.0f, (col_x[p.col + p.col_span - 1] + col_w[p.col + p.col_span - 1]) - col_x[p.col])
                : 0.0f;
            float m[4];
            get_margins(c, area_w, m);
            float w = grid_resolve_item_w(bc, ctx, s, c, area_w, m, &item_dx[i]);
            if (LP_BC_FAILED(bc)) goto grid_cleanup;
            item_w[i] = w;

            if (is_subgrid_axis(c, false)) {
                float c_box_x = col_x[p.col] + m[3] + item_dx[i];
                collect_subgrid_row_contribs(bc, ctx, c,
                                             col_x, col_w, eff_cgap, &col_lmap,
                                             p.col, p.col_span,
                                             c_box_x, w, area_w,
                                             p.row, p.row_span,
                                             rgap, &row_lmap,
                                             0.0f, 0.0f,
                                             row_h, row_auto, row_fr, R, rgap, ch, 0);
                if (LP_BC_FAILED(bc)) goto grid_cleanup;
                item_h[i] = 0.0f;
            } else {
                float sh = spec_height(c, w, area_w, NAN);
                if (!isnan(sh) && !has_input_error(c)) {
                    item_h[i] = clamp_h(c, sh, area_w, NAN);
                } else if (is_subgrid_axis(c, true)) {
                    SubgridCtx csg;
                    memset(&csg, 0, sizeof(csg));
                    float *sp_pos = NULL, *sp_sz = NULL;
                    float cpad[4];
                    get_padding(c, area_w, cpad);
                    float cbl = eff_border_left(c), cbr = eff_border_right(c);
                    float c_cw = fmaxf(0.0f, w - (cbl + cbr + cpad[1] + cpad[3]));
                    float c_box_x = col_x[p.col] + m[3] + item_dx[i];
                    build_child_subgrid_axis(bc, col_x, col_w, eff_cgap, &col_lmap,
                                             p.col, p.col_span,
                                             c_box_x, w, cbl + cpad[3], cbr + cpad[1],
                                             c->style.has_column_gap, col_gap_px(&c->style, c_cw),
                                             &sp_pos, &sp_sz, &csg.col);
                    if (LP_BC_FAILED(bc)) goto grid_cleanup;
                    csg.has_col = true;
                    item_h[i] = layout_at_with_subgrid(bc, ctx, c, w, NAN, area_w, NAN, false, &csg);
                    build_free(bc, sp_pos);
                    build_free(bc, sp_sz);
                } else {
                    item_h[i] = layout_at(bc, ctx, c, w, NAN, area_w, NAN, false);
                }
                if (LP_BC_FAILED(bc)) goto grid_cleanup;
                float outer = item_h[i] + m[0] + m[2];
                grid_apply_row_contrib(row_h, row_auto, row_fr, R, rgap, ch, p.row, p.row_span, outer);
            }
        }

        float grid_ac_start = 0.0f, grid_ac_between = 0.0f;
        if (!isnan(ch)) {
            float used = rgap * (float)(R > 1 ? R - 1 : 0);
            float sum_fr = 0.0f;
            for (int r = 0; r < R; r++) {
                if (row_fr[r]) sum_fr += row_fr_f[r];
                else used += row_h[r];
            }
            float free_r = ch - used;
            if (sum_fr > 0.0f) {
                float unit = fmaxf(0.0f, free_r) / fmaxf(1.0f, sum_fr);
                for (int r = 0; r < R; r++) {
                    if (row_fr[r]) row_h[r] = fmaxf(row_h[r], unit * row_fr_f[r]);
                }
            } else if (free_r > 0.0f && (s->align_content == LP_ALIGN_NORMAL || s->align_content == LP_ALIGN_STRETCH)) {
                int autos = 0;
                for (int r = 0; r < R; r++) if (row_auto[r]) autos++;
                if (autos > 0) {
                    for (int r = 0; r < R; r++) if (row_auto[r]) row_h[r] += free_r / (float)autos;
                }
            } else if (s->align_content != LP_ALIGN_NORMAL && s->align_content != LP_ALIGN_STRETCH) {
                lp_align_content_distribute(align_content_mode(s->align_content), free_r, (size_t)R,
                                            &grid_ac_start, &grid_ac_between, NULL);
            }
        }

        row_y[0] = grid_ac_start;
        for (int r = 1; r < R; r++) row_y[r] = row_y[r - 1] + row_h[r - 1] + rgap + grid_ac_between;
        eff_rgap = rgap + grid_ac_between;
    }

    total = row_y[R - 1] + row_h[R - 1];

    if (perform) {
        for (size_t i = 0; i < icnt; i++) {
            LpLayoutNode *c = items[i];
            GridPlacement p = pl[i];
            float area_w = (p.col_span > 0 && p.col + p.col_span - 1 < C)
                ? fmaxf(0.0f, (col_x[p.col + p.col_span - 1] + col_w[p.col + p.col_span - 1]) - col_x[p.col])
                : 0.0f;
            float area_h = (p.row_span > 0 && p.row + p.row_span - 1 < R)
                ? fmaxf(0.0f, (row_y[p.row + p.row_span - 1] + row_h[p.row + p.row_span - 1]) - row_y[p.row])
                : 0.0f;
            float m[4];
            get_margins(c, area_w, m);
            LpAlign al = (c->style.align_self == LP_ALIGN_AUTO) ? s->align_items : c->style.align_self;
            if (al == LP_ALIGN_NORMAL) al = LP_ALIGN_STRETCH;

            bool c_col_sg = is_subgrid_axis(c, true);
            bool c_row_sg = is_subgrid_axis(c, false);

            float h = item_h[i];
            bool stretch_h = (al == LP_ALIGN_STRETCH && lp_len_is_auto(c->style.height) &&
                              c->style.aspect_ratio <= 0.0f &&
                              !lp_len_is_auto(c->style.margin_top) && !lp_len_is_auto(c->style.margin_bottom));
            if (c_row_sg && lp_len_is_auto(c->style.height)) {
                stretch_h = true;
            }
            if (stretch_h) {
                float avail_h = fmaxf(0.0f, area_h - m[0] - m[2]);
                if (has_input_error(c)) {
                    float eh = measure_input_error(bc, ctx, c, item_w[i]);
                    if (LP_BC_FAILED(bc)) goto grid_cleanup;
                    h = clamp_h(c, fmaxf(0.0f, avail_h - eh), area_w, area_h) + eh;
                } else {
                    h = clamp_h(c, avail_h, area_w, area_h);
                }
            }

            float c_box_x = col_x[p.col] + m[3] + item_dx[i];

            if (c_col_sg || c_row_sg) {
                SubgridCtx child_sg;
                memset(&child_sg, 0, sizeof(child_sg));
                float *cp = NULL, *csz = NULL, *rp = NULL, *rsz = NULL;
                float cpad[4];
                get_padding(c, area_w, cpad);
                float cbl = eff_border_left(c), cbr = eff_border_right(c);
                float cbt = eff_border_top(c), cbb = eff_border_bottom(c);

                if (c_col_sg) {
                    float c_cw = fmaxf(0.0f, item_w[i] - (cbl + cbr + cpad[1] + cpad[3]));
                    build_child_subgrid_axis(bc, col_x, col_w, eff_cgap, &col_lmap,
                                             p.col, p.col_span,
                                             c_box_x, item_w[i], cbl + cpad[3], cbr + cpad[1],
                                             c->style.has_column_gap, col_gap_px(&c->style, c_cw),
                                             &cp, &csz, &child_sg.col);
                    if (LP_BC_FAILED(bc)) goto grid_cleanup;
                    child_sg.has_col = true;
                }
                float c_box_y = row_y[p.row] + m[0];
                if (c_row_sg) {
                    float target_h = stretch_h ? h : clamp_h(c, spec_height(c, item_w[i], area_w, area_h), area_w, area_h);
                    if (isnan(target_h)) target_h = fmaxf(0.0f, area_h - m[0] - m[2]);
                    float fy_pre = area_h - target_h - m[0] - m[2];
                    float dy_pre = (al == LP_ALIGN_CENTER) ? (fy_pre * 0.5f) : ((al == LP_ALIGN_FLEX_END) ? fy_pre : 0.0f);
                    c_box_y = row_y[p.row] + m[0] + fmaxf(0.0f, dy_pre);
                    float c_ch = fmaxf(0.0f, target_h - (cbt + cbb + cpad[0] + cpad[2]));
                    build_child_subgrid_axis(bc, row_y, row_h, eff_rgap, &row_lmap,
                                             p.row, p.row_span,
                                             c_box_y, target_h, cbt + cpad[0], cbb + cpad[2],
                                             c->style.has_row_gap, row_gap_px(&c->style, c_ch),
                                             &rp, &rsz, &child_sg.row);
                    if (LP_BC_FAILED(bc)) { build_free(bc, cp); build_free(bc, csz); goto grid_cleanup; }
                    child_sg.has_row = true;
                }

                layout_at_with_subgrid(bc, ctx, c, item_w[i], stretch_h ? h : NAN, area_w, area_h, true, &child_sg);
                build_free(bc, cp);
                build_free(bc, csz);
                build_free(bc, rp);
                build_free(bc, rsz);
                if (LP_BC_FAILED(bc)) goto grid_cleanup;

                float fy = area_h - c->height - m[0] - m[2];
                float dy = (al == LP_ALIGN_CENTER) ? (fy * 0.5f) : ((al == LP_ALIGN_FLEX_END) ? fy : 0.0f);
                c->x = ox + c_box_x;
                c->y = oy + (c_row_sg ? c_box_y : (row_y[p.row] + m[0] + fmaxf(0.0f, dy)));
            } else {
                layout_at(bc, ctx, c, item_w[i], stretch_h ? h : NAN, area_w, area_h, true);
                if (LP_BC_FAILED(bc)) goto grid_cleanup;
                float fy = area_h - c->height - m[0] - m[2];
                float dy = (al == LP_ALIGN_CENTER) ? (fy * 0.5f) : ((al == LP_ALIGN_FLEX_END) ? fy : 0.0f);
                c->x = ox + c_box_x;
                c->y = oy + row_y[p.row] + m[0] + fmaxf(0.0f, dy);
            }
        }
    }

grid_cleanup:
    build_free(bc, row_y);
    build_free(bc, item_h);
    build_free(bc, item_dx);
    build_free(bc, item_w);
    build_free(bc, row_fr_f);
    build_free(bc, row_auto);
    build_free(bc, row_fr);
    build_free(bc, row_h);
    build_free(bc, col_x);
    build_free(bc, col_w);
    build_free(bc, pl);
    grid_line_map_free(bc, &row_lmap);
    grid_line_map_free(bc, &col_lmap);
    build_free(bc, items);
    build_free(bc, tracks);
    return total;
}

/* ---- Synthetic Box Helper & CSS Lists 3 / Tables 3 Layout ------------------------------------ */

static void init_synth_style(BuildControl *bc, LpComputedStyle *dst, const LpComputedStyle *inherit_from) {
    build_tick(bc);
    lp_computed_style_init(dst);
    if (!dst->font_family) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
    if (inherit_from) {
        dst->color = inherit_from->color;
        dst->font_size = inherit_from->font_size;
        dst->font_weight = inherit_from->font_weight;
        dst->italic = inherit_from->italic;
        dst->line_height_kind = inherit_from->line_height_kind;
        dst->line_height = inherit_from->line_height;
        dst->letter_spacing = inherit_from->letter_spacing;
        dst->word_spacing = inherit_from->word_spacing;
        dst->visible = inherit_from->visible;
        dst->white_space = inherit_from->white_space;
        dst->text_align = inherit_from->text_align;
        dst->text_align_last = inherit_from->text_align_last;
        dst->text_underline_position = inherit_from->text_underline_position;
        dst->text_decoration_skip_ink = inherit_from->text_decoration_skip_ink;
        dst->text_emphasis_shape = inherit_from->text_emphasis_shape;
        dst->text_emphasis_open = inherit_from->text_emphasis_open;
        memcpy(dst->text_emphasis_str, inherit_from->text_emphasis_str, sizeof(dst->text_emphasis_str));
        dst->text_emphasis_color = inherit_from->text_emphasis_color;
        dst->text_emphasis_color_is_current = inherit_from->text_emphasis_color_is_current;
        dst->text_emphasis_position = inherit_from->text_emphasis_position;
        dst->root_font_size = inherit_from->root_font_size;
        dst->root_ch_px = inherit_from->root_ch_px;
        if (inherit_from->font_family) {
            char *ff = strdup(inherit_from->font_family);
            if (!ff) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
            free(dst->font_family);
            dst->font_family = ff;
        }
    }
    dst->pointer_events_none = true;
}

static bool table_cell_is_empty(const LpLayoutNode *cell) {
    if (!cell) return true;
    if (cell->kind == LP_LN_BUTTON || cell->kind == LP_LN_INPUT || cell->svg_container) return false;
    if (cell->kind == LP_LN_TEXT) {
        const char *t = cell->display_text ? cell->display_text : cell->text;
        if (t) {
            for (const unsigned char *p = (const unsigned char *)t; *p; p++) {
                if (!isspace(*p)) return false;
            }
        }
        return true;
    }
    for (size_t i = 0; i < cell->child_count; i++) {
        const LpLayoutNode *c = cell->children[i];
        if (!is_displayed(c) || is_out_of_flow(&c->style) || c->svg_shape ||
            c->list_marker_outside || c->is_table_overlay) continue;
        if (c->kind == LP_LN_TEXT) {
            const char *t = c->display_text ? c->display_text : c->text;
            if (t) {
                for (const unsigned char *p = (const unsigned char *)t; *p; p++) {
                    if (!isspace(*p)) return false;
                }
            }
        } else if (c->style.visible) {
            return false;
        }
    }
    return true;
}

typedef struct {
    LpLayoutNode  *row_node;
    LpLayoutNode  *group_node;
    LpLayoutNode **cells;
    size_t         cell_count;
} TableRowSpec;

typedef struct {
    LpLayoutNode  *group_node;
    size_t         first_row;
    size_t         last_row; /* inclusive */
} TableGroupSpan;

typedef struct {
    LpLayoutNode  **top_caps;
    size_t          top_cap_count;
    LpLayoutNode  **bot_caps;
    size_t          bot_cap_count;
    LpLayoutNode  **col_nodes;
    LpLayoutNode  **colgroup_nodes;
    size_t          col_spec_count;
    TableRowSpec   *rows;
    size_t          row_count;
    size_t          col_count;
    LpLayoutNode  **grid; /* row_count * col_count */
    TableGroupSpan *groups;
    size_t          group_count;
} TableGrid;

static void table_grid_free(BuildControl *bc, TableGrid *tg) {
    if (!tg) return;
    for (size_t r = 0; r < tg->row_count; r++) {
        build_free(bc, tg->rows[r].cells);
    }
    build_free(bc, tg->rows);
    build_free(bc, tg->grid);
    build_free(bc, tg->groups);
    build_free(bc, tg->col_nodes);
    build_free(bc, tg->colgroup_nodes);
    build_free(bc, tg->top_caps);
    build_free(bc, tg->bot_caps);
    memset(tg, 0, sizeof(*tg));
}

static void table_push_node(BuildControl *bc, LpLayoutNode ***arr, size_t *cnt, size_t *cap, LpLayoutNode *n) {
    if (*cnt == *cap) {
        size_t nc = *cap ? build_product(bc, *cap, 2) : 4;
        LpLayoutNode **na = build_realloc(bc, *arr, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!na) return;
        *arr = na;
        *cap = nc;
    }
    (*arr)[(*cnt)++] = n;
}

static void table_push_row(BuildControl *bc, TableRowSpec **rows, size_t *cnt, size_t *cap,
                           LpLayoutNode *row_node, LpLayoutNode *group_node,
                           LpLayoutNode **cells, size_t cell_count) {
    if (*cnt == *cap) {
        size_t nc = *cap ? build_product(bc, *cap, 2) : 8;
        TableRowSpec *nr = build_realloc(bc, *rows, build_product(bc, nc, sizeof(TableRowSpec)));
        if (!nr) return;
        *rows = nr;
        *cap = nc;
    }
    (*rows)[(*cnt)++] = (TableRowSpec){ row_node, group_node, cells, cell_count };
}

static void table_collect_row_cells(BuildControl *bc, LpLayoutNode *row_node, LpLayoutNode *group_node,
                                    TableRowSpec **rows, size_t *cnt, size_t *cap) {
    LpLayoutNode **cells = NULL;
    size_t ccnt = 0, ccap = 0;
    for (size_t i = 0; i < row_node->child_count; i++) {
        LpLayoutNode *c = row_node->children[i];
        if (!is_displayed(c) || is_out_of_flow(&c->style) || c->svg_shape ||
            c->list_marker_outside || c->is_table_overlay) continue;
        table_push_node(bc, &cells, &ccnt, &ccap, c);
        if (LP_BC_FAILED(bc)) { build_free(bc, cells); return; }
    }
    table_push_row(bc, rows, cnt, cap, row_node, group_node, cells, ccnt);
    if (LP_BC_FAILED(bc)) build_free(bc, cells);
}

static void table_collect_group_rows(BuildControl *bc, LpLayoutNode *group_node,
                                     TableRowSpec **rows, size_t *cnt, size_t *cap) {
    LpLayoutNode **anon_cells = NULL;
    size_t acnt = 0, acap = 0;
    for (size_t i = 0; i < group_node->child_count; i++) {
        LpLayoutNode *c = group_node->children[i];
        if (!is_displayed(c) || is_out_of_flow(&c->style) || c->svg_shape ||
            c->list_marker_outside || c->is_table_overlay) continue;
        if (c->style.display == LP_DISP_TABLE_ROW) {
            if (acnt > 0) {
                table_push_row(bc, rows, cnt, cap, NULL, group_node, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) { build_free(bc, anon_cells); return; }
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            table_collect_row_cells(bc, c, group_node, rows, cnt, cap);
            if (LP_BC_FAILED(bc)) return;
        } else {
            table_push_node(bc, &anon_cells, &acnt, &acap, c);
            if (LP_BC_FAILED(bc)) { build_free(bc, anon_cells); return; }
        }
    }
    if (acnt > 0) {
        table_push_row(bc, rows, cnt, cap, NULL, group_node, anon_cells, acnt);
        if (LP_BC_FAILED(bc)) build_free(bc, anon_cells);
    }
}

static void table_extract(BuildControl *bc, LpLayoutNode *tbl, TableGrid *tg) {
    memset(tg, 0, sizeof(*tg));
    size_t tcap_cap = 0, bcap_cap = 0, col_cap = 0;
    TableRowSpec *hdr_rows = NULL; size_t hdr_cnt = 0, hdr_cap = 0;
    TableRowSpec *body_rows = NULL; size_t body_cnt = 0, body_cap = 0;
    TableRowSpec *ftr_rows = NULL; size_t ftr_cnt = 0, ftr_cap = 0;
    bool seen_header = false, seen_footer = false;

    LpLayoutNode **anon_cells = NULL;
    size_t acnt = 0, acap = 0;

    for (size_t i = 0; i < tbl->child_count; i++) {
        LpLayoutNode *c = tbl->children[i];
        if (!c || c->style.display == LP_DISP_NONE || c->style.display == LP_DISP_CONTENTS ||
            is_out_of_flow(&c->style) || c->svg_shape || c->list_marker_outside || c->is_table_overlay) {
            continue;
        }
        LpDisplay d = c->style.display;
        if (d == LP_DISP_TABLE_COLUMN) {
            if (tg->col_spec_count == col_cap) {
                size_t nc = col_cap ? build_product(bc, col_cap, 2) : 8;
                LpLayoutNode **cn = build_realloc(bc, tg->col_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                if (!cn) goto fail;
                tg->col_nodes = cn;
                LpLayoutNode **cgn = build_realloc(bc, tg->colgroup_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                if (!cgn) goto fail;
                tg->colgroup_nodes = cgn;
                col_cap = nc;
            }
            tg->col_nodes[tg->col_spec_count] = c;
            tg->colgroup_nodes[tg->col_spec_count] = NULL;
            tg->col_spec_count++;
            continue;
        }
        if (d == LP_DISP_TABLE_COLUMN_GROUP) {
            bool any_col = false;
            for (size_t j = 0; j < c->child_count; j++) {
                LpLayoutNode *col = c->children[j];
                if (!col || col->style.display != LP_DISP_TABLE_COLUMN) continue;
                any_col = true;
                if (tg->col_spec_count == col_cap) {
                    size_t nc = col_cap ? build_product(bc, col_cap, 2) : 8;
                    LpLayoutNode **cn = build_realloc(bc, tg->col_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                    if (!cn) goto fail;
                    tg->col_nodes = cn;
                    LpLayoutNode **cgn = build_realloc(bc, tg->colgroup_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                    if (!cgn) goto fail;
                    tg->colgroup_nodes = cgn;
                    col_cap = nc;
                }
                tg->col_nodes[tg->col_spec_count] = col;
                tg->colgroup_nodes[tg->col_spec_count] = c;
                tg->col_spec_count++;
            }
            if (!any_col) {
                if (tg->col_spec_count == col_cap) {
                    size_t nc = col_cap ? build_product(bc, col_cap, 2) : 8;
                    LpLayoutNode **cn = build_realloc(bc, tg->col_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                    if (!cn) goto fail;
                    tg->col_nodes = cn;
                    LpLayoutNode **cgn = build_realloc(bc, tg->colgroup_nodes, build_product(bc, nc, sizeof(LpLayoutNode *)));
                    if (!cgn) goto fail;
                    tg->colgroup_nodes = cgn;
                    col_cap = nc;
                }
                tg->col_nodes[tg->col_spec_count] = NULL;
                tg->colgroup_nodes[tg->col_spec_count] = c;
                tg->col_spec_count++;
            }
            continue;
        }
        if (d == LP_DISP_TABLE_CAPTION) {
            if (acnt > 0) {
                table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) goto fail;
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            if (c->style.caption_side == LP_CAPTION_SIDE_BOTTOM) {
                table_push_node(bc, &tg->bot_caps, &tg->bot_cap_count, &bcap_cap, c);
            } else {
                table_push_node(bc, &tg->top_caps, &tg->top_cap_count, &tcap_cap, c);
            }
            if (LP_BC_FAILED(bc)) goto fail;
            continue;
        }
        if (d == LP_DISP_TABLE_HEADER_GROUP) {
            if (acnt > 0) {
                table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) goto fail;
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            if (!seen_header) {
                seen_header = true;
                table_collect_group_rows(bc, c, &hdr_rows, &hdr_cnt, &hdr_cap);
            } else {
                table_collect_group_rows(bc, c, &body_rows, &body_cnt, &body_cap);
            }
            if (LP_BC_FAILED(bc)) goto fail;
            continue;
        }
        if (d == LP_DISP_TABLE_FOOTER_GROUP) {
            if (acnt > 0) {
                table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) goto fail;
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            if (!seen_footer) {
                seen_footer = true;
                table_collect_group_rows(bc, c, &ftr_rows, &ftr_cnt, &ftr_cap);
            } else {
                table_collect_group_rows(bc, c, &body_rows, &body_cnt, &body_cap);
            }
            if (LP_BC_FAILED(bc)) goto fail;
            continue;
        }
        if (d == LP_DISP_TABLE_ROW_GROUP) {
            if (acnt > 0) {
                table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) goto fail;
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            table_collect_group_rows(bc, c, &body_rows, &body_cnt, &body_cap);
            if (LP_BC_FAILED(bc)) goto fail;
            continue;
        }
        if (d == LP_DISP_TABLE_ROW) {
            if (acnt > 0) {
                table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
                if (LP_BC_FAILED(bc)) goto fail;
                anon_cells = NULL; acnt = 0; acap = 0;
            }
            table_collect_row_cells(bc, c, NULL, &body_rows, &body_cnt, &body_cap);
            if (LP_BC_FAILED(bc)) goto fail;
            continue;
        }
        table_push_node(bc, &anon_cells, &acnt, &acap, c);
        if (LP_BC_FAILED(bc)) goto fail;
    }
    if (acnt > 0) {
        table_push_row(bc, &body_rows, &body_cnt, &body_cap, NULL, NULL, anon_cells, acnt);
        if (LP_BC_FAILED(bc)) goto fail;
        anon_cells = NULL; acnt = 0;
    }

    size_t total_rows = hdr_cnt + body_cnt + ftr_cnt;
    if (total_rows > 0) {
        tg->rows = build_calloc(bc, total_rows, sizeof(TableRowSpec));
        if (!tg->rows) goto fail;
        tg->row_count = total_rows;
        size_t pos = 0;
        if (hdr_cnt > 0) { memcpy(tg->rows + pos, hdr_rows, hdr_cnt * sizeof(TableRowSpec)); pos += hdr_cnt; }
        if (body_cnt > 0) { memcpy(tg->rows + pos, body_rows, body_cnt * sizeof(TableRowSpec)); pos += body_cnt; }
        if (ftr_cnt > 0) { memcpy(tg->rows + pos, ftr_rows, ftr_cnt * sizeof(TableRowSpec)); pos += ftr_cnt; }
    }
    build_free(bc, hdr_rows); hdr_rows = NULL; hdr_cnt = 0;
    build_free(bc, body_rows); body_rows = NULL; body_cnt = 0;
    build_free(bc, ftr_rows); ftr_rows = NULL; ftr_cnt = 0;

    size_t max_cols = tg->col_spec_count;
    for (size_t r = 0; r < tg->row_count; r++) {
        if (tg->rows[r].cell_count > max_cols) max_cols = tg->rows[r].cell_count;
    }
    tg->col_count = max_cols;
    if (tg->row_count > 0 && tg->col_count > 0) {
        tg->grid = build_calloc(bc, build_product(bc, tg->row_count, tg->col_count), sizeof(LpLayoutNode *));
        if (!tg->grid) goto fail;
        for (size_t r = 0; r < tg->row_count; r++) {
            for (size_t c = 0; c < tg->rows[r].cell_count; c++) {
                tg->grid[r * tg->col_count + c] = tg->rows[r].cells[c];
            }
        }
    }

    if (tg->row_count > 0) {
        size_t gcap = 0;
        for (size_t r = 0; r < tg->row_count; r++) {
            LpLayoutNode *g = tg->rows[r].group_node;
            if (!g) continue;
            if (tg->group_count > 0 && tg->groups[tg->group_count - 1].group_node == g) {
                tg->groups[tg->group_count - 1].last_row = r;
            } else {
                if (tg->group_count == gcap) {
                    size_t nc = gcap ? build_product(bc, gcap, 2) : 4;
                    TableGroupSpan *ng = build_realloc(bc, tg->groups, build_product(bc, nc, sizeof(TableGroupSpan)));
                    if (!ng) goto fail;
                    tg->groups = ng;
                    gcap = nc;
                }
                tg->groups[tg->group_count++] = (TableGroupSpan){ g, r, r };
            }
        }
    }
    return;

fail:
    build_free(bc, anon_cells);
    for (size_t r = 0; r < hdr_cnt; r++) build_free(bc, hdr_rows[r].cells);
    for (size_t r = 0; r < body_cnt; r++) build_free(bc, body_rows[r].cells);
    for (size_t r = 0; r < ftr_cnt; r++) build_free(bc, ftr_rows[r].cells);
    build_free(bc, hdr_rows);
    build_free(bc, body_rows);
    build_free(bc, ftr_rows);
    table_grid_free(bc, tg);
}

static LpCollapsedBorderCand table_border_cand_of(const LpComputedStyle *s, int side, uint8_t origin) {
    LpCollapsedBorderCand out = { 0.0f, (uint8_t)LP_BORDER_NONE, 0u, origin, false };
    if (!s) return out;
    float w = 0.0f;
    LpBorderStyle bs = LP_BORDER_NONE;
    LpColor col = 0u;
    switch (side) {
        case 0: w = s->border_top;    bs = s->border_top_style;    col = s->border_top_color;    break;
        case 1: w = s->border_right;  bs = s->border_right_style;  col = s->border_right_color;  break;
        case 2: w = s->border_bottom; bs = s->border_bottom_style; col = s->border_bottom_color; break;
        case 3: w = s->border_left;   bs = s->border_left_style;   col = s->border_left_color;   break;
        default: break;
    }
    if (bs == LP_BORDER_HIDDEN) {
        out.style = (uint8_t)LP_BORDER_HIDDEN;
        out.hidden = true;
        return out;
    }
    if (bs == LP_BORDER_NONE || w <= 0.0f) return out;
    out.width = w;
    out.style = (uint8_t)bs;
    out.color = col;
    return out;
}

static void table_invalidate_cell_caches(LpLayoutNode *cell) {
    if (!cell) return;
    cell->min_content_cache = NAN;
    cell->min_content_own_cache = NAN;
    cell->max_content_cache = NAN;
    for (int i = 0; i < LP_LAYOUT_CACHE_SLOTS; i++) cell->cache[i].valid = false;
}

static void table_resolve_collapsed(BuildControl *bc, const LpLayoutNode *tbl, const TableGrid *tg,
                                    LpCollapsedBorderCand **out_h, LpCollapsedBorderCand **out_v,
                                    float out_outer[4]) {
    out_outer[0] = out_outer[1] = out_outer[2] = out_outer[3] = 0.0f;
    *out_h = NULL;
    *out_v = NULL;
    size_t R = tg->row_count, C = tg->col_count;
    if (R == 0 || C == 0) return;

    LpCollapsedBorderCand *he = build_calloc(bc, build_product(bc, R + 1, C), sizeof(LpCollapsedBorderCand));
    LpCollapsedBorderCand *ve = he ? build_calloc(bc, build_product(bc, R, C + 1), sizeof(LpCollapsedBorderCand)) : NULL;
    if (!he || !ve) {
        build_free(bc, he);
        build_free(bc, ve);
        return;
    }

    for (size_t r = 0; r <= R; r++) {
        for (size_t c = 0; c < C; c++) {
            LpCollapsedBorderCand win = { 0 };
            if (r > 0 && tg->grid[(r - 1) * C + c]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->grid[(r - 1) * C + c]->style, 2, LP_TBL_BORDER_ORIGIN_CELL_FIRST));
            }
            if (r < R && tg->grid[r * C + c]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->grid[r * C + c]->style, 0, LP_TBL_BORDER_ORIGIN_CELL_SECOND));
            }
            if (r > 0 && tg->rows[r - 1].row_node) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->rows[r - 1].row_node->style, 2, LP_TBL_BORDER_ORIGIN_ROW));
            }
            if (r < R && tg->rows[r].row_node) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->rows[r].row_node->style, 0, LP_TBL_BORDER_ORIGIN_ROW));
            }
            if (r > 0 && tg->rows[r - 1].group_node && (r == R || tg->rows[r].group_node != tg->rows[r - 1].group_node)) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->rows[r - 1].group_node->style, 2, LP_TBL_BORDER_ORIGIN_ROWGROUP));
            }
            if (r < R && tg->rows[r].group_node && (r == 0 || tg->rows[r - 1].group_node != tg->rows[r].group_node)) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->rows[r].group_node->style, 0, LP_TBL_BORDER_ORIGIN_ROWGROUP));
            }
            if ((r == 0 || r == R) && c < tg->col_spec_count) {
                int side = (r == 0) ? 0 : 2;
                if (tg->col_nodes[c]) {
                    win = lp_table_resolve_border_conflict(win,
                        table_border_cand_of(&tg->col_nodes[c]->style, side, LP_TBL_BORDER_ORIGIN_COL));
                }
                if (tg->colgroup_nodes[c]) {
                    win = lp_table_resolve_border_conflict(win,
                        table_border_cand_of(&tg->colgroup_nodes[c]->style, side, LP_TBL_BORDER_ORIGIN_COLGROUP));
                }
            }
            if (r == 0) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tbl->style, 0, LP_TBL_BORDER_ORIGIN_TABLE));
            } else if (r == R) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tbl->style, 2, LP_TBL_BORDER_ORIGIN_TABLE));
            }
            he[r * C + c] = win;
        }
    }

    for (size_t r = 0; r < R; r++) {
        for (size_t c = 0; c <= C; c++) {
            LpCollapsedBorderCand win = { 0 };
            if (c > 0 && tg->grid[r * C + (c - 1)]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->grid[r * C + (c - 1)]->style, 1, LP_TBL_BORDER_ORIGIN_CELL_FIRST));
            }
            if (c < C && tg->grid[r * C + c]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->grid[r * C + c]->style, 3, LP_TBL_BORDER_ORIGIN_CELL_SECOND));
            }
            if (c > 0 && c - 1 < tg->col_spec_count && tg->col_nodes[c - 1]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->col_nodes[c - 1]->style, 1, LP_TBL_BORDER_ORIGIN_COL));
            }
            if (c < tg->col_spec_count && tg->col_nodes[c]) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->col_nodes[c]->style, 3, LP_TBL_BORDER_ORIGIN_COL));
            }
            if (c > 0 && c - 1 < tg->col_spec_count && tg->colgroup_nodes[c - 1] &&
                (c == C || c >= tg->col_spec_count || tg->colgroup_nodes[c] != tg->colgroup_nodes[c - 1])) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->colgroup_nodes[c - 1]->style, 1, LP_TBL_BORDER_ORIGIN_COLGROUP));
            }
            if (c < tg->col_spec_count && tg->colgroup_nodes[c] &&
                (c == 0 || tg->colgroup_nodes[c - 1] != tg->colgroup_nodes[c])) {
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tg->colgroup_nodes[c]->style, 3, LP_TBL_BORDER_ORIGIN_COLGROUP));
            }
            if (c == 0 || c == C) {
                int side = (c == 0) ? 3 : 1;
                if (tg->rows[r].row_node) {
                    win = lp_table_resolve_border_conflict(win,
                        table_border_cand_of(&tg->rows[r].row_node->style, side, LP_TBL_BORDER_ORIGIN_ROW));
                }
                if (tg->rows[r].group_node) {
                    win = lp_table_resolve_border_conflict(win,
                        table_border_cand_of(&tg->rows[r].group_node->style, side, LP_TBL_BORDER_ORIGIN_ROWGROUP));
                }
                win = lp_table_resolve_border_conflict(win,
                    table_border_cand_of(&tbl->style, side, LP_TBL_BORDER_ORIGIN_TABLE));
            }
            ve[r * (C + 1) + c] = win;
        }
    }

    float ot = 0.0f, or_ = 0.0f, ob = 0.0f, ol = 0.0f;
    for (size_t c = 0; c < C; c++) {
        float b = 0.0f, a = 0.0f;
        lp_table_half_border_split(he[0 * C + c].width, &b, &a);
        if (b > ot) ot = b;
        lp_table_half_border_split(he[R * C + c].width, &b, &a);
        if (a > ob) ob = a;
    }
    for (size_t r = 0; r < R; r++) {
        float b = 0.0f, a = 0.0f;
        lp_table_half_border_split(ve[r * (C + 1) + 0].width, &b, &a);
        if (b > ol) ol = b;
        lp_table_half_border_split(ve[r * (C + 1) + C].width, &b, &a);
        if (a > or_) or_ = a;
    }
    out_outer[0] = ot;
    out_outer[1] = or_;
    out_outer[2] = ob;
    out_outer[3] = ol;

    for (size_t r = 0; r < R; r++) {
        for (size_t c = 0; c < C; c++) {
            LpLayoutNode *cell = tg->grid[r * C + c];
            if (!cell) continue;
            float b = 0.0f, a = 0.0f;
            float ins[4];
            lp_table_half_border_split(he[r * C + c].width, &b, &a);         ins[0] = a;
            lp_table_half_border_split(ve[r * (C + 1) + c + 1].width, &b, &a); ins[1] = b;
            lp_table_half_border_split(he[(r + 1) * C + c].width, &b, &a);   ins[2] = b;
            lp_table_half_border_split(ve[r * (C + 1) + c].width, &b, &a);   ins[3] = a;
            bool changed = !cell->has_collapsed_insets ||
                           fabsf(cell->collapsed_inset[0] - ins[0]) > 1e-4f ||
                           fabsf(cell->collapsed_inset[1] - ins[1]) > 1e-4f ||
                           fabsf(cell->collapsed_inset[2] - ins[2]) > 1e-4f ||
                           fabsf(cell->collapsed_inset[3] - ins[3]) > 1e-4f;
            cell->has_collapsed_insets = true;
            memcpy(cell->collapsed_inset, ins, sizeof(ins));
            if (changed) table_invalidate_cell_caches(cell);
        }
    }

    *out_h = he;
    *out_v = ve;
}

static float table_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *tbl, bool is_max) {
    TableGrid tg;
    memset(&tg, 0, sizeof(tg));
    LpCollapsedBorderCand *he = NULL, *ve = NULL;
    float *col_w = NULL;
    float result = 0.0f;

    table_extract(bc, tbl, &tg);
    if (LP_BC_FAILED(bc)) goto cleanup;
    bool is_collapse = (tbl->style.border_collapse == LP_BORDER_COLLAPSE_COLLAPSE);
    float outer[4] = { 0 };
    if (is_collapse) {
        table_resolve_collapsed(bc, tbl, &tg, &he, &ve, outer);
        if (LP_BC_FAILED(bc)) goto cleanup;
    }

    float pad[4] = { 0 };
    float grid_h_chrome = 0.0f;
    float bs_x = 0.0f;
    if (is_collapse) {
        grid_h_chrome = outer[3] + outer[1];
    } else {
        get_padding(tbl, 0.0f, pad);
        grid_h_chrome = tbl->style.border_left + tbl->style.border_right + pad[3] + pad[1];
        bs_x = tbl->style.border_spacing_x;
    }

    size_t R = tg.row_count, C = tg.col_count;
    float cols_total = 0.0f;
    if (C > 0) {
        col_w = build_calloc(bc, C, sizeof(float));
        if (!col_w) goto cleanup;
        for (size_t c = 0; c < C; c++) {
            if (c < tg.col_spec_count && tg.col_nodes[c] && is_abs_len(tg.col_nodes[c]->style.width)) {
                float cw = fmaxf(0.0f, lp_len_resolve(tg.col_nodes[c]->style.width, 0.0f));
                if (cw > col_w[c]) col_w[c] = cw;
            }
            for (size_t r = 0; r < R; r++) {
                LpLayoutNode *cell = tg.grid[r * C + c];
                if (!cell) continue;
                float v = is_max ? compute_intrinsic(bc, ctx, cell, true, true)
                                 : compute_intrinsic(bc, ctx, cell, false, false);
                if (LP_BC_FAILED(bc)) goto cleanup;
                if (v > col_w[c]) col_w[c] = v;
            }
            cols_total += col_w[c];
        }
        build_free(bc, col_w);
        col_w = NULL;
        if (!is_collapse) cols_total += bs_x * (float)(C + 1);
    }

    result = cols_total + grid_h_chrome;
    for (size_t i = 0; i < tg.top_cap_count; i++) {
        float cw = min_content(bc, ctx, tg.top_caps[i]);
        if (LP_BC_FAILED(bc)) goto cleanup;
        if (cw > result) result = cw;
    }
    for (size_t i = 0; i < tg.bot_cap_count; i++) {
        float cw = min_content(bc, ctx, tg.bot_caps[i]);
        if (LP_BC_FAILED(bc)) goto cleanup;
        if (cw > result) result = cw;
    }

cleanup:
    build_free(bc, col_w);
    build_free(bc, he);
    build_free(bc, ve);
    table_grid_free(bc, &tg);
    return LP_BC_FAILED(bc) ? 0.0f : result;
}

typedef struct {
    bool                  horiz;
    size_t                r;
    size_t                c;
    float                 x, y, w, h;
    LpCollapsedBorderCand cand;
    int                   rank;
    size_t                seq;
} TableCollapsedSeg;

static int cmp_collapsed_seg(const void *pa, const void *pb) {
    const TableCollapsedSeg *a = (const TableCollapsedSeg *)pa;
    const TableCollapsedSeg *b = (const TableCollapsedSeg *)pb;
    if (a->rank != b->rank) return a->rank < b->rank ? -1 : 1;
    return a->seq < b->seq ? -1 : (a->seq > b->seq ? 1 : 0);
}

static float table_cell_first_baseline(const LpLayoutNode *cell) {
    if (!cell) return 0.0f;
    for (size_t i = 0; i < cell->child_count; i++) {
        const LpLayoutNode *c = cell->children[i];
        if (!is_displayed(c) || is_out_of_flow(&c->style) || c->svg_shape ||
            c->list_marker_outside || c->is_table_overlay) continue;
        if (c->kind == LP_LN_TEXT) {
            float fs = c->style.font_size > 0.0f ? c->style.font_size : 16.0f;
            float lh = lp_computed_line_height_px(&c->style, fs);
            return c->y + (lh - fs) * 0.5f + fs * 0.80f;
        }
        float sub = table_cell_first_baseline(c);
        if (sub > 0.0f) return c->y + sub;
    }
    return cell->pad_top + cell->style.font_size * 0.80f;
}

static void table_shift_cell_children(LpLayoutNode *cell, float dy) {
    if (!cell || fabsf(dy) < 0.01f) return;
    for (size_t i = 0; i < cell->child_count; i++) {
        LpLayoutNode *c = cell->children[i];
        if (!is_displayed(c) || is_out_of_flow(&c->style) || c->svg_shape ||
            c->list_marker_outside || c->is_table_overlay) continue;
        c->y += dy;
    }
}

static float layout_table(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *tbl,
                          float w, float forced_h, float cb_w, float cb_h, bool perform) {
    if (perform) {
        size_t keep = 0;
        for (size_t i = 0; i < tbl->child_count; i++) {
            LpLayoutNode *c = tbl->children[i];
            if (c->is_table_overlay) {
                c->laid_out = false;
                c->style.display = LP_DISP_NONE;
            } else {
                tbl->children[keep++] = c;
            }
        }
        tbl->child_count = keep;
    }

    TableGrid tg;
    memset(&tg, 0, sizeof(tg));
    LpCollapsedBorderCand *he = NULL, *ve = NULL;
    float *col_w = NULL, *col_x = NULL, *row_h = NULL, *row_y = NULL;
    float cur_y = 0.0f;

    table_extract(bc, tbl, &tg);
    if (LP_BC_FAILED(bc)) goto cleanup;

    bool is_collapse = (tbl->style.border_collapse == LP_BORDER_COLLAPSE_COLLAPSE);
    bool has_captions = (tg.top_cap_count + tg.bot_cap_count > 0);
    float outer[4] = { 0 };
    if (is_collapse) {
        table_resolve_collapsed(bc, tbl, &tg, &he, &ve, outer);
        if (LP_BC_FAILED(bc)) goto cleanup;
    }

    float tbl_pad[4] = { 0 };
    float grid_pad_t = 0.0f, grid_pad_r = 0.0f, grid_pad_b = 0.0f, grid_pad_l = 0.0f;
    float bs_x = 0.0f, bs_y = 0.0f;
    if (is_collapse) {
        grid_pad_t = outer[0];
        grid_pad_r = outer[1];
        grid_pad_b = outer[2];
        grid_pad_l = outer[3];
    } else {
        get_padding(tbl, cb_w, tbl_pad);
        grid_pad_t = tbl->style.border_top + tbl_pad[0];
        grid_pad_r = tbl->style.border_right + tbl_pad[1];
        grid_pad_b = tbl->style.border_bottom + tbl_pad[2];
        grid_pad_l = tbl->style.border_left + tbl_pad[3];
        bs_x = tbl->style.border_spacing_x;
        bs_y = tbl->style.border_spacing_y;
    }

    /* 1. Top captions */
    for (size_t i = 0; i < tg.top_cap_count; i++) {
        LpLayoutNode *cap = tg.top_caps[i];
        float m[4];
        get_margins(cap, w, m);
        float cap_w = fmaxf(0.0f, w - m[1] - m[3]);
        float cap_h = layout_at(bc, ctx, cap, cap_w, NAN, w, cb_h, perform);
        if (LP_BC_FAILED(bc)) goto cleanup;
        if (perform) {
            cap->x = m[3];
            cap->y = cur_y + m[0];
        }
        cur_y += m[0] + cap_h + m[2];
    }

    float grid_y = cur_y;
    size_t R = tg.row_count, C = tg.col_count;
    if (C) {
        col_w = build_calloc(bc, C, sizeof(float));
        if (!col_w) goto cleanup;
        col_x = build_calloc(bc, C, sizeof(float));
        if (!col_x) goto cleanup;
    }
    if (R) {
        row_h = build_calloc(bc, R, sizeof(float));
        if (!row_h) goto cleanup;
        row_y = build_calloc(bc, R, sizeof(float));
        if (!row_y) goto cleanup;
    }

    float total_spacing_x = (!is_collapse && C > 0) ? bs_x * (float)(C + 1) : 0.0f;
    float avail_cols_w = fmaxf(0.0f, w - grid_pad_l - grid_pad_r - total_spacing_x);

    /* 2. Column width resolution (fixed vs auto) */
    if (C > 0) {
        bool use_fixed = (tbl->style.table_layout == LP_TABLE_LAYOUT_FIXED &&
                          !lp_len_is_auto(tbl->style.width));
        if (use_fixed) {
            bool *has_spec = build_calloc(bc, C, sizeof(bool));
            if (!has_spec) goto cleanup;
            float sum_spec = 0.0f;
            size_t auto_cnt = 0;
            for (size_t c = 0; c < C; c++) {
                float sw = NAN;
                if (c < tg.col_spec_count && tg.col_nodes[c] &&
                    (tg.col_nodes[c]->style.width.kind == LP_LEN_VALUE ||
                     tg.col_nodes[c]->style.width.kind == LP_LEN_CLAMP)) {
                    sw = lp_len_resolve(tg.col_nodes[c]->style.width, avail_cols_w);
                } else if (R > 0 && tg.grid[0 * C + c]) {
                    LpLayoutNode *c0 = tg.grid[0 * C + c];
                    if (c0->style.width.kind == LP_LEN_VALUE || c0->style.width.kind == LP_LEN_CLAMP) {
                        float raw = lp_len_resolve(c0->style.width, avail_cols_w);
                        if (!isnan(raw)) sw = to_border_box(c0, fmaxf(0.0f, raw), true, avail_cols_w);
                    }
                }
                if (!isnan(sw)) {
                    col_w[c] = fmaxf(0.0f, sw);
                    has_spec[c] = true;
                    sum_spec += col_w[c];
                } else {
                    auto_cnt++;
                }
            }
            if (auto_cnt > 0) {
                float share = fmaxf(0.0f, avail_cols_w - sum_spec) / (float)auto_cnt;
                for (size_t c = 0; c < C; c++) {
                    if (!has_spec[c]) col_w[c] = share;
                }
            } else if (sum_spec < avail_cols_w) {
                float extra = avail_cols_w - sum_spec;
                if (sum_spec > 0.001f) {
                    for (size_t c = 0; c < C; c++) col_w[c] += extra * (col_w[c] / sum_spec);
                } else {
                    for (size_t c = 0; c < C; c++) col_w[c] += extra / (float)C;
                }
            }
            build_free(bc, has_spec);
        } else {
            float *cmin = build_calloc(bc, C, sizeof(float));
            float *cmax = cmin ? build_calloc(bc, C, sizeof(float)) : NULL;
            bool  *cfixed = cmax ? build_calloc(bc, C, sizeof(bool)) : NULL;
            if (!cmin || !cmax || !cfixed) {
                build_free(bc, cmin);
                build_free(bc, cmax);
                build_free(bc, cfixed);
                goto cleanup;
            }
            for (size_t c = 0; c < C; c++) {
                if (c < tg.col_spec_count && tg.col_nodes[c] &&
                    (tg.col_nodes[c]->style.width.kind == LP_LEN_VALUE ||
                     tg.col_nodes[c]->style.width.kind == LP_LEN_CLAMP)) {
                    float sw = lp_len_resolve(tg.col_nodes[c]->style.width, avail_cols_w);
                    if (!isnan(sw) && sw > 0.0f) {
                        cmax[c] = fmaxf(cmax[c], sw);
                        cfixed[c] = true;
                    }
                }
                for (size_t r = 0; r < R; r++) {
                    LpLayoutNode *cell = tg.grid[r * C + c];
                    if (!cell) continue;
                    float mn = compute_intrinsic(bc, ctx, cell, false, false);
                    float mx = LP_BC_FAILED(bc) ? 0.0f : compute_intrinsic(bc, ctx, cell, true, false);
                    if (LP_BC_FAILED(bc)) {
                        build_free(bc, cmin);
                        build_free(bc, cmax);
                        build_free(bc, cfixed);
                        goto cleanup;
                    }
                    if (cell->style.width.kind == LP_LEN_VALUE || cell->style.width.kind == LP_LEN_CLAMP) {
                        float raw = lp_len_resolve(cell->style.width, avail_cols_w);
                        if (!isnan(raw)) {
                            float sw = to_border_box(cell, fmaxf(0.0f, raw), true, avail_cols_w);
                            if (sw > mx) mx = sw;
                            cfixed[c] = true;
                        }
                    }
                    if (mn > cmin[c]) cmin[c] = mn;
                    if (mx > cmax[c]) cmax[c] = mx;
                }
                if (cmax[c] < cmin[c]) cmax[c] = cmin[c];
            }
            float sum_min = 0.0f, sum_max = 0.0f;
            for (size_t c = 0; c < C; c++) { sum_min += cmin[c]; sum_max += cmax[c]; }
            if (avail_cols_w <= sum_min + 0.01f) {
                for (size_t c = 0; c < C; c++) col_w[c] = cmin[c];
            } else if (avail_cols_w <= sum_max + 0.01f) {
                float span = fmaxf(1e-5f, sum_max - sum_min);
                float t = (avail_cols_w - sum_min) / span;
                for (size_t c = 0; c < C; c++) col_w[c] = cmin[c] + t * (cmax[c] - cmin[c]);
            } else {
                float extra = avail_cols_w - sum_max;
                float auto_weight = 0.0f;
                size_t auto_cnt = 0;
                for (size_t c = 0; c < C; c++) {
                    col_w[c] = cmax[c];
                    if (!cfixed[c]) { auto_weight += cmax[c]; auto_cnt++; }
                }
                if (auto_cnt > 0) {
                    for (size_t c = 0; c < C; c++) {
                        if (!cfixed[c]) {
                            col_w[c] += (auto_weight > 0.001f)
                                ? (extra * (cmax[c] / auto_weight))
                                : (extra / (float)auto_cnt);
                        }
                    }
                } else {
                    for (size_t c = 0; c < C; c++) {
                        col_w[c] += (sum_max > 0.001f)
                            ? (extra * (cmax[c] / sum_max))
                            : (extra / (float)C);
                    }
                }
            }
            build_free(bc, cmin);
            build_free(bc, cmax);
            build_free(bc, cfixed);
        }

        float cx = grid_pad_l + (is_collapse ? 0.0f : bs_x);
        for (size_t c = 0; c < C; c++) {
            col_x[c] = cx;
            cx += col_w[c] + (is_collapse ? 0.0f : bs_x);
        }
    }

    /* 3. Row height probes */
    for (size_t r = 0; r < R; r++) {
        float rh = 0.0f;
        if (tg.rows[r].row_node) {
            float rsh = spec_height(tg.rows[r].row_node, w, w, cb_h);
            if (!isnan(rsh) && rsh > rh) rh = rsh;
        }
        for (size_t c = 0; c < C; c++) {
            LpLayoutNode *cell = tg.grid[r * C + c];
            if (!cell) continue;
            float ch = layout_at(bc, ctx, cell, col_w[c], NAN, col_w[c], NAN, false);
            if (LP_BC_FAILED(bc)) goto cleanup;
            if (ch > rh) rh = ch;
        }
        row_h[r] = rh;
    }

    float total_spacing_y = (!is_collapse && R > 0) ? bs_y * (float)(R + 1) : 0.0f;
    float sum_rows = 0.0f;
    for (size_t r = 0; r < R; r++) sum_rows += row_h[r];

    /* Expand rows if table has a definite height larger than natural rows height */
    if (R > 0 && !isnan(forced_h)) {
        float bot_caps_h = 0.0f;
        for (size_t i = 0; i < tg.bot_cap_count; i++) {
            LpLayoutNode *cap = tg.bot_caps[i];
            float m[4]; get_margins(cap, w, m);
            float cap_w = fmaxf(0.0f, w - m[1] - m[3]);
            float ch = layout_at(bc, ctx, cap, cap_w, NAN, w, cb_h, false);
            if (LP_BC_FAILED(bc)) goto cleanup;
            bot_caps_h += m[0] + ch + m[2];
        }
        float avail_rows_h = forced_h - grid_y - bot_caps_h - grid_pad_t - grid_pad_b - total_spacing_y;
        if (avail_rows_h > sum_rows + 0.01f) {
            float extra = avail_rows_h - sum_rows;
            for (size_t r = 0; r < R; r++) {
                row_h[r] += (sum_rows > 0.001f) ? (extra * (row_h[r] / sum_rows)) : (extra / (float)R);
            }
            sum_rows = avail_rows_h;
        }
    }

    float ry = grid_y + grid_pad_t + (is_collapse ? 0.0f : bs_y);
    for (size_t r = 0; r < R; r++) {
        row_y[r] = ry;
        ry += row_h[r] + (is_collapse ? 0.0f : bs_y);
    }
    float grid_h = (R > 0)
        ? ((row_y[R - 1] + row_h[R - 1] + (is_collapse ? 0.0f : bs_y) + grid_pad_b) - grid_y)
        : (grid_pad_t + grid_pad_b + (is_collapse ? 0.0f : bs_y));

    /* 4. Final placement of row groups, rows, cells, and overlays */
    if (perform) {
        float grid_inner_x = grid_pad_l + (is_collapse ? 0.0f : bs_x);
        float grid_inner_w = 0.0f;
        if (C > 0) grid_inner_w = (col_x[C - 1] + col_w[C - 1]) - grid_inner_x;
        float grid_inner_y = grid_y + grid_pad_t + (is_collapse ? 0.0f : bs_y);
        float grid_inner_h = (R > 0) ? ((row_y[R - 1] + row_h[R - 1]) - grid_inner_y) : 0.0f;

        /* Row group geometry */
        for (size_t gi = 0; gi < tg.group_count; gi++) {
            LpLayoutNode *g = tg.groups[gi].group_node;
            size_t r0 = tg.groups[gi].first_row;
            size_t r1 = tg.groups[gi].last_row;
            g->laid_out = true;
            g->x = grid_inner_x;
            g->y = row_y[r0];
            g->width = grid_inner_w;
            g->height = (row_y[r1] + row_h[r1]) - row_y[r0];
            g->pad_top = g->pad_right = g->pad_bottom = g->pad_left = 0.0f;
            g->suppress_borders = true; /* no borders in separate; collapsed painted by overlays */
        }

        /* Row geometry + cell layout */
        for (size_t r = 0; r < R; r++) {
            LpLayoutNode *rn = tg.rows[r].row_node;
            LpLayoutNode *gn = tg.rows[r].group_node;
            float r_abs_x = grid_inner_x;
            float r_abs_y = row_y[r];
            if (rn) {
                float px = (rn->parent == gn && gn) ? gn->x : 0.0f;
                float py = (rn->parent == gn && gn) ? gn->y : 0.0f;
                rn->laid_out = true;
                rn->x = r_abs_x - px;
                rn->y = r_abs_y - py;
                rn->width = grid_inner_w;
                rn->height = row_h[r];
                rn->pad_top = rn->pad_right = rn->pad_bottom = rn->pad_left = 0.0f;
                rn->suppress_borders = true;
            }

            float max_base = 0.0f;
            bool any_base = false;
            for (size_t c = 0; c < C; c++) {
                LpLayoutNode *cell = tg.grid[r * C + c];
                if (!cell) continue;
                cell->suppress_borders = is_collapse;
                cell->suppress_background = false;
                if (!is_collapse && cell->style.empty_cells == LP_EMPTY_CELLS_HIDE && table_cell_is_empty(cell)) {
                    cell->suppress_background = true;
                    cell->suppress_borders = true;
                }
                layout_at(bc, ctx, cell, col_w[c], row_h[r], col_w[c], row_h[r], true);
                if (LP_BC_FAILED(bc)) goto cleanup;
                float px = 0.0f, py = 0.0f;
                if (cell->parent == rn && rn) {
                    px = r_abs_x; py = r_abs_y;
                } else if (cell->parent == gn && gn) {
                    px = gn->x; py = gn->y;
                }
                cell->x = col_x[c] - px;
                cell->y = row_y[r] - py;
                if (cell->style.vertical_align == LP_VA_BASELINE) {
                    float cb = table_cell_first_baseline(cell);
                    if (cb > max_base) max_base = cb;
                    any_base = true;
                }
            }
            if (any_base) {
                for (size_t c = 0; c < C; c++) {
                    LpLayoutNode *cell = tg.grid[r * C + c];
                    if (!cell || cell->style.vertical_align != LP_VA_BASELINE) continue;
                    float cb = table_cell_first_baseline(cell);
                    float diff = max_base - cb;
                    if (diff > 0.01f) table_shift_cell_children(cell, diff);
                }
            }
        }

        /* Backdrop overlays: column/colgroup backgrounds & separate-with-caption grid frame */
        int32_t bg_order = tbl->tree_order - 100000;
        for (size_t c = 0; c < C && c < tg.col_spec_count; c++) {
            const LpLayoutNode *bg_src = NULL;
            if (tg.col_nodes[c] && ((tg.col_nodes[c]->style.background_color >> 24) > 0 || tg.col_nodes[c]->style.bg.image_count > 0)) {
                bg_src = tg.col_nodes[c];
            } else if (tg.colgroup_nodes[c] && ((tg.colgroup_nodes[c]->style.background_color >> 24) > 0 || tg.colgroup_nodes[c]->style.bg.image_count > 0)) {
                bg_src = tg.colgroup_nodes[c];
            }
            if (!bg_src) continue;
            if (is_collapse) {
                LpLayoutNode *ov = alloc_layout_node(bc, ctx->doc, -(3000000LL + (int64_t)ctx->doc->node_count), LP_LN_BOX);
                if (!ov) goto cleanup;
                build_tick(bc);
                if (!lp_computed_style_clone(&bg_src->style, &ov->style)) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); goto cleanup; }
                ov->style.display = LP_DISP_BLOCK;
                ov->style.pointer_events_none = true;
                ov->style.author_paint = true;
                ov->dom_parent = tbl;
                ov->is_pseudo = true;
                ov->is_table_overlay = true;
                ov->suppress_borders = true;
                ov->laid_out = true;
                ov->x = col_x[c];
                ov->y = grid_inner_y;
                ov->width = col_w[c];
                ov->height = grid_inner_h;
                ov->tree_order = bg_order++;
                prepend_child(bc, tbl, ov);
                if (LP_BC_FAILED(bc)) goto cleanup;
            } else {
                for (size_t r = 0; r < R; r++) {
                    const LpLayoutNode *cell = tg.grid[r * C + c];
                    if (!cell || cell->suppress_background) continue;
                    LpLayoutNode *ov = alloc_layout_node(bc, ctx->doc, -(3000000LL + (int64_t)ctx->doc->node_count), LP_LN_BOX);
                    if (!ov) goto cleanup;
                    build_tick(bc);
                    if (!lp_computed_style_clone(&bg_src->style, &ov->style)) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); goto cleanup; }
                    ov->style.display = LP_DISP_BLOCK;
                    ov->style.pointer_events_none = true;
                    ov->style.author_paint = true;
                    ov->dom_parent = tbl;
                    ov->is_pseudo = true;
                    ov->is_table_overlay = true;
                    ov->suppress_borders = true;
                    ov->laid_out = true;
                    ov->x = col_x[c];
                    ov->y = row_y[r];
                    ov->width = col_w[c];
                    ov->height = row_h[r];
                    ov->tree_order = bg_order++;
                    prepend_child(bc, tbl, ov);
                    if (LP_BC_FAILED(bc)) goto cleanup;
                }
            }
        }

        if (has_captions) {
            tbl->suppress_background = true;
            tbl->suppress_borders = true;
            LpLayoutNode *gb = alloc_layout_node(bc, ctx->doc, -(3000000LL + (int64_t)ctx->doc->node_count), LP_LN_BOX);
            if (!gb) goto cleanup;
            build_tick(bc);
            if (!lp_computed_style_clone(&tbl->style, &gb->style)) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); goto cleanup; }
            gb->style.display = LP_DISP_BLOCK;
            gb->style.pointer_events_none = true;
            gb->style.author_paint = true;
            gb->dom_parent = tbl;
            gb->is_pseudo = true;
            gb->is_table_overlay = true;
            gb->suppress_borders = is_collapse;
            gb->laid_out = true;
            gb->x = 0.0f;
            gb->y = grid_y;
            gb->width = w;
            gb->height = grid_h;
            gb->tree_order = tbl->tree_order - 200000;
            prepend_child(bc, tbl, gb);
            if (LP_BC_FAILED(bc)) goto cleanup;
        } else {
            tbl->suppress_background = false;
            tbl->suppress_borders = is_collapse;
        }

        /* Foreground collapsed-border overlay segments sorted by CSS 2.2 §17.6.2.1 priority */
        if (is_collapse && R > 0 && C > 0 && he && ve) {
            size_t max_segs = (R + 1) * C + R * (C + 1);
            TableCollapsedSeg *segs = build_calloc(bc, max_segs, sizeof(TableCollapsedSeg));
            if (!segs) goto cleanup;
            size_t scnt = 0;

            for (size_t r = 0; r <= R; r++) {
                float y_line = (r < R) ? row_y[r] : (row_y[R - 1] + row_h[R - 1]);
                for (size_t c = 0; c < C; c++) {
                    LpCollapsedBorderCand cand = he[r * C + c];
                    if (cand.hidden || cand.style == (uint8_t)LP_BORDER_NONE || cand.width <= 0.0f) continue;
                    float bh = 0.0f, ah = 0.0f;
                    lp_table_half_border_split(cand.width, &bh, &ah);
                    float ext_l = 0.0f, ext_r = 0.0f, bv = 0.0f, av = 0.0f;
                    if (r > 0) {
                        lp_table_half_border_split(ve[(r - 1) * (C + 1) + c].width, &bv, &av);
                        if (bv > ext_l) ext_l = bv;
                        lp_table_half_border_split(ve[(r - 1) * (C + 1) + c + 1].width, &bv, &av);
                        if (av > ext_r) ext_r = av;
                    }
                    if (r < R) {
                        lp_table_half_border_split(ve[r * (C + 1) + c].width, &bv, &av);
                        if (bv > ext_l) ext_l = bv;
                        lp_table_half_border_split(ve[r * (C + 1) + c + 1].width, &bv, &av);
                        if (av > ext_r) ext_r = av;
                    }
                    float x0 = col_x[c] - ext_l;
                    float x1 = col_x[c] + col_w[c] + ext_r;
                    segs[scnt] = (TableCollapsedSeg){
                        true, r, c, x0, y_line - bh, fmaxf(0.0f, x1 - x0), cand.width,
                        cand, lp_table_border_priority_rank(&cand), scnt
                    };
                    scnt++;
                }
            }

            for (size_t r = 0; r < R; r++) {
                for (size_t c = 0; c <= C; c++) {
                    LpCollapsedBorderCand cand = ve[r * (C + 1) + c];
                    if (cand.hidden || cand.style == (uint8_t)LP_BORDER_NONE || cand.width <= 0.0f) continue;
                    float bv = 0.0f, av = 0.0f;
                    lp_table_half_border_split(cand.width, &bv, &av);
                    float ext_t = 0.0f, ext_b = 0.0f, bh = 0.0f, ah = 0.0f;
                    if (c > 0) {
                        lp_table_half_border_split(he[r * C + (c - 1)].width, &bh, &ah);
                        if (bh > ext_t) ext_t = bh;
                        lp_table_half_border_split(he[(r + 1) * C + (c - 1)].width, &bh, &ah);
                        if (ah > ext_b) ext_b = ah;
                    }
                    if (c < C) {
                        lp_table_half_border_split(he[r * C + c].width, &bh, &ah);
                        if (bh > ext_t) ext_t = bh;
                        lp_table_half_border_split(he[(r + 1) * C + c].width, &bh, &ah);
                        if (ah > ext_b) ext_b = ah;
                    }
                    float x_line = (c < C) ? col_x[c] : (col_x[C - 1] + col_w[C - 1]);
                    float y0 = row_y[r] - ext_t;
                    float y1 = row_y[r] + row_h[r] + ext_b;
                    segs[scnt] = (TableCollapsedSeg){
                        false, r, c, x_line - bv, y0, cand.width, fmaxf(0.0f, y1 - y0),
                        cand, lp_table_border_priority_rank(&cand), scnt
                    };
                    scnt++;
                }
            }

            if (scnt > 1) qsort(segs, scnt, sizeof(TableCollapsedSeg), cmp_collapsed_seg);
            for (size_t si = 0; si < scnt; si++) {
                const TableCollapsedSeg *sg = &segs[si];
                LpLayoutNode *ov = alloc_layout_node(bc, ctx->doc, -(3500000LL + (int64_t)ctx->doc->node_count), LP_LN_BOX);
                if (!ov) { build_free(bc, segs); goto cleanup; }
                init_synth_style(bc, &ov->style, &tbl->style);
                if (LP_BC_FAILED(bc)) { build_free(bc, segs); goto cleanup; }
                ov->style.display = LP_DISP_BLOCK;
                ov->style.author_paint = true;
                if (sg->cand.style == (uint8_t)LP_BORDER_SOLID) {
                    ov->style.background_color = sg->cand.color;
                    ov->suppress_borders = true;
                } else if (sg->horiz) {
                    ov->style.border_top = sg->cand.width;
                    ov->style.border_top_style = (LpBorderStyle)sg->cand.style;
                    ov->style.border_top_color = sg->cand.color;
                } else {
                    ov->style.border_left = sg->cand.width;
                    ov->style.border_left_style = (LpBorderStyle)sg->cand.style;
                    ov->style.border_left_color = sg->cand.color;
                }
                ov->dom_parent = tbl;
                ov->is_pseudo = true;
                ov->is_table_overlay = true;
                ov->laid_out = true;
                ov->x = sg->x;
                ov->y = sg->y;
                ov->width = sg->w;
                ov->height = sg->h;
                ov->tree_order = ctx->order_counter++;
                add_child(bc, tbl, ov);
                if (LP_BC_FAILED(bc)) { build_free(bc, segs); goto cleanup; }
            }
            build_free(bc, segs);
        }
    }

    /* 5. Bottom captions */
    cur_y = grid_y + grid_h;
    for (size_t i = 0; i < tg.bot_cap_count; i++) {
        LpLayoutNode *cap = tg.bot_caps[i];
        float m[4];
        get_margins(cap, w, m);
        float cap_w = fmaxf(0.0f, w - m[1] - m[3]);
        float cap_h = layout_at(bc, ctx, cap, cap_w, NAN, w, cb_h, perform);
        if (LP_BC_FAILED(bc)) goto cleanup;
        if (perform) {
            cap->x = m[3];
            cap->y = cur_y + m[0];
        }
        cur_y += m[0] + cap_h + m[2];
    }

cleanup:
    build_free(bc, row_y);
    build_free(bc, row_h);
    build_free(bc, col_x);
    build_free(bc, col_w);
    build_free(bc, he);
    build_free(bc, ve);
    table_grid_free(bc, &tg);
    return LP_BC_FAILED(bc) ? 0.0f : cur_y;
}

/* ---- CSS Ruby Layout Level 1 (M9d) ----------------------------------------------------------- */

#define LP_RUBY_MAX_LEVELS 8u

typedef struct {
    LpLayoutNode **bases;
    size_t         base_count;
    size_t         base_cap;
    LpLayoutNode  *rbc_parent;
    LpLayoutNode  *annots[LP_RUBY_MAX_LEVELS];
    LpLayoutNode  *rtc_parents[LP_RUBY_MAX_LEVELS];
    uint8_t        sides[LP_RUBY_MAX_LEVELS]; /* 0 = over, 1 = under, 2 = inter-character */
} RubyCol;

typedef struct {
    LpLayoutNode *node;
    size_t        col_start;
    size_t        col_end;
    size_t        level;
    uint8_t       side;
} RubySpanAnnot;

typedef struct {
    LpLayoutNode *node;
    size_t        level; /* SIZE_MAX for rbc */
    uint8_t       side;
} RubyWrapperRef;

typedef struct {
    RubyCol        *cols;
    size_t          col_count;
    size_t          col_cap;
    RubySpanAnnot  *spans;
    size_t          span_count;
    size_t          span_cap;
    RubyWrapperRef *wrappers;
    size_t          wrapper_count;
    size_t          wrapper_cap;
    LpLayoutNode  **ignored_ws;
    size_t          ignored_ws_count;
    size_t          ignored_ws_cap;
    size_t          level_count;
} RubyModel;

static void ruby_model_free(BuildControl *bc, RubyModel *m) {
    if (!m) return;
    for (size_t i = 0; i < m->col_count; i++) {
        build_free(bc, m->cols[i].bases);
    }
    build_free(bc, m->cols);
    build_free(bc, m->spans);
    build_free(bc, m->wrappers);
    build_free(bc, m->ignored_ws);
    memset(m, 0, sizeof(*m));
}

static size_t ruby_model_add_col(BuildControl *bc, RubyModel *m, LpLayoutNode *rbc_parent) {
    if (m->col_count >= m->col_cap) {
        size_t nc = m->col_cap ? m->col_cap * 2 : 8;
        void *grown = build_realloc(bc, m->cols, build_product(bc, nc, sizeof(RubyCol)));
        if (!grown) return SIZE_MAX;
        m->cols = grown;
        m->col_cap = nc;
    }
    size_t idx = m->col_count++;
    memset(&m->cols[idx], 0, sizeof(RubyCol));
    m->cols[idx].rbc_parent = rbc_parent;
    return idx;
}

static void ruby_col_add_base(BuildControl *bc, RubyCol *col, LpLayoutNode *base) {
    if (col->base_count >= col->base_cap) {
        size_t nc = col->base_cap ? col->base_cap * 2 : 4;
        void *grown = build_realloc(bc, col->bases, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!grown) return;
        col->bases = grown;
        col->base_cap = nc;
    }
    col->bases[col->base_count++] = base;
}

static void ruby_model_add_wrapper(BuildControl *bc, RubyModel *m, LpLayoutNode *w, size_t level, uint8_t side) {
    if (m->wrapper_count >= m->wrapper_cap) {
        size_t nc = m->wrapper_cap ? m->wrapper_cap * 2 : 4;
        void *grown = build_realloc(bc, m->wrappers, build_product(bc, nc, sizeof(RubyWrapperRef)));
        if (!grown) return;
        m->wrappers = grown;
        m->wrapper_cap = nc;
    }
    m->wrappers[m->wrapper_count++] = (RubyWrapperRef){ w, level, side };
}

static void ruby_model_add_ignored(BuildControl *bc, RubyModel *m, LpLayoutNode *ws) {
    if (m->ignored_ws_count >= m->ignored_ws_cap) {
        size_t nc = m->ignored_ws_cap ? m->ignored_ws_cap * 2 : 4;
        void *grown = build_realloc(bc, m->ignored_ws, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!grown) return;
        m->ignored_ws = grown;
        m->ignored_ws_cap = nc;
    }
    m->ignored_ws[m->ignored_ws_count++] = ws;
}

static bool ruby_is_ws_only_text(const LpLayoutNode *n) {
    if (!n || n->kind != LP_LN_TEXT) return false;
    LpWhiteSpace ws = n->style.white_space;
    if (ws != LP_WS_NORMAL && ws != LP_WS_NOWRAP && ws != LP_WS_PRE_LINE) return false;
    const char *t = n->display_text;
    if (!t || !*t) return true;
    for (const char *p = t; *p; p++) {
        if (*p != ' ' && *p != '\t' && *p != '\n' && *p != '\r' && *p != '\f') return false;
    }
    return true;
}

static uint8_t ruby_resolve_side(LpRubyPosition pos, size_t level_idx, bool vertical) {
    switch (pos) {
        case LP_RUBY_POS_OVER:
            return 0u;
        case LP_RUBY_POS_UNDER:
            return 1u;
        case LP_RUBY_POS_ALTERNATE:
        case LP_RUBY_POS_ALTERNATE_OVER:
            return (level_idx % 2u == 0u) ? 0u : 1u;
        case LP_RUBY_POS_ALTERNATE_UNDER:
            return (level_idx % 2u == 0u) ? 1u : 0u;
        case LP_RUBY_POS_INTER_CHARACTER:
            return vertical ? 0u : 2u;
        default:
            return 0u;
    }
}

static void ruby_build_model(BuildControl *bc, LpLayoutNode *ruby, RubyModel *m, bool vertical) {
    memset(m, 0, sizeof(*m));
    LpLayoutNode **kids = NULL;
    size_t kcnt = collect_in_flow(bc, ruby, &kids);
    if (kcnt == 0) return;

    bool has_explicit_container = false;
    for (size_t i = 0; i < kcnt; i++) {
        LpDisplay d = kids[i]->style.display;
        if (d == LP_DISP_RUBY_BASE_CONTAINER || d == LP_DISP_RUBY_TEXT_CONTAINER) {
            has_explicit_container = true;
            break;
        }
    }

    size_t seg_start = 0;
    size_t next_rtc_level = 0;
    bool prev_was_rt = false;

    for (size_t i = 0; i < kcnt; i++) {
        LpLayoutNode *c = kids[i];
        LpDisplay d = c->style.display;

        if (ruby_is_ws_only_text(c)) {
            bool adj_ruby_internal = false;
            if (i > 0 && lp_display_is_ruby_internal(kids[i - 1]->style.display)) adj_ruby_internal = true;
            if (i + 1 < kcnt && lp_display_is_ruby_internal(kids[i + 1]->style.display)) adj_ruby_internal = true;
            if (adj_ruby_internal || has_explicit_container) {
                ruby_model_add_ignored(bc, m, c);
                LP_BC_CHECK_VOID(bc);
                continue;
            }
        }

        if (d == LP_DISP_RUBY_BASE_CONTAINER) {
            seg_start = m->col_count;
            next_rtc_level = 0;
            prev_was_rt = false;
            ruby_model_add_wrapper(bc, m, c, SIZE_MAX, 0u);
            LP_BC_CHECK_VOID(bc);
            LpLayoutNode **bkids = NULL;
            size_t bkcnt = collect_in_flow(bc, c, &bkids);
            for (size_t j = 0; j < bkcnt; j++) {
                if (ruby_is_ws_only_text(bkids[j])) {
                    ruby_model_add_ignored(bc, m, bkids[j]);
                    LP_BC_CHECK_VOID(bc);
                    continue;
                }
                size_t ci = ruby_model_add_col(bc, m, c);
                LP_BC_CHECK_VOID(bc);
                ruby_col_add_base(bc, &m->cols[ci], bkids[j]);
                LP_BC_CHECK_VOID(bc);
            }
            build_free(bc, bkids);
        } else if (d == LP_DISP_RUBY_TEXT_CONTAINER) {
            size_t lvl = next_rtc_level;
            if (lvl >= LP_RUBY_MAX_LEVELS) lvl = LP_RUBY_MAX_LEVELS - 1;
            next_rtc_level++;
            if (lvl + 1 > m->level_count) m->level_count = lvl + 1;
            uint8_t rtc_side = ruby_resolve_side(c->style.ruby_position, lvl, vertical);

            LpLayoutNode **tkids = NULL;
            size_t tkcnt = collect_in_flow(bc, c, &tkids);
            bool has_rt_child = false;
            for (size_t j = 0; j < tkcnt; j++) {
                if (tkids[j]->style.display == LP_DISP_RUBY_TEXT) {
                    has_rt_child = true;
                    break;
                }
            }
            if (!has_rt_child) {
                /* Spanning annotation over [seg_start, col_count) */
                if (m->col_count == seg_start) {
                    ruby_model_add_col(bc, m, NULL);
                    LP_BC_CHECK_VOID(bc);
                }
                if (m->span_count >= m->span_cap) {
                    size_t nc = m->span_cap ? m->span_cap * 2 : 4;
                    void *grown = build_realloc(bc, m->spans, build_product(bc, nc, sizeof(RubySpanAnnot)));
                    if (!grown) return;
                    m->spans = grown;
                    m->span_cap = nc;
                }
                m->spans[m->span_count++] = (RubySpanAnnot){ c, seg_start, m->col_count, lvl, rtc_side };
            } else {
                ruby_model_add_wrapper(bc, m, c, lvl, rtc_side);
                LP_BC_CHECK_VOID(bc);
                size_t col_cursor = seg_start;
                for (size_t j = 0; j < tkcnt; j++) {
                    if (ruby_is_ws_only_text(tkids[j])) {
                        ruby_model_add_ignored(bc, m, tkids[j]);
                        LP_BC_CHECK_VOID(bc);
                        continue;
                    }
                    if (col_cursor >= m->col_count) {
                        ruby_model_add_col(bc, m, NULL);
                        LP_BC_CHECK_VOID(bc);
                    }
                    uint8_t side = ruby_resolve_side(tkids[j]->style.ruby_position, lvl, vertical);
                    m->cols[col_cursor].annots[lvl] = tkids[j];
                    m->cols[col_cursor].rtc_parents[lvl] = c;
                    m->cols[col_cursor].sides[lvl] = side;
                    col_cursor++;
                }
            }
            build_free(bc, tkids);
            prev_was_rt = true;
        } else if (d == LP_DISP_RUBY_TEXT) {
            if (m->col_count == 0 || m->cols[m->col_count - 1].annots[0] != NULL) {
                ruby_model_add_col(bc, m, NULL);
                LP_BC_CHECK_VOID(bc);
            }
            if (m->level_count == 0) m->level_count = 1;
            size_t ci = m->col_count - 1;
            m->cols[ci].annots[0] = c;
            m->cols[ci].rtc_parents[0] = NULL;
            m->cols[ci].sides[0] = ruby_resolve_side(c->style.ruby_position, 0u, vertical);
            prev_was_rt = true;
        } else if (d == LP_DISP_RUBY_BASE) {
            if (prev_was_rt && has_explicit_container) {
                seg_start = m->col_count;
                next_rtc_level = 0;
            }
            size_t ci = ruby_model_add_col(bc, m, NULL);
            LP_BC_CHECK_VOID(bc);
            ruby_col_add_base(bc, &m->cols[ci], c);
            LP_BC_CHECK_VOID(bc);
            prev_was_rt = false;
        } else {
            if (m->col_count == 0 || prev_was_rt) {
                if (prev_was_rt && has_explicit_container) {
                    seg_start = m->col_count;
                    next_rtc_level = 0;
                }
                ruby_model_add_col(bc, m, NULL);
                LP_BC_CHECK_VOID(bc);
            }
            ruby_col_add_base(bc, &m->cols[m->col_count - 1], c);
            LP_BC_CHECK_VOID(bc);
            prev_was_rt = false;
        }
    }

    build_free(bc, kids);
}

static size_t ruby_count_spaces_rec(const LpLayoutNode *n, bool *seen_nonspace, bool *pending_space) {
    if (!n || !is_displayed(n) || is_out_of_flow(&n->style)) return 0;
    size_t count = 0;
    if (n->kind == LP_LN_TEXT && n->display_text) {
        for (const char *p = n->display_text; *p; p++) {
            bool is_sp = (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == '\f');
            if (is_sp) {
                if (*seen_nonspace) *pending_space = true;
            } else {
                if (*pending_space) {
                    count++;
                    *pending_space = false;
                }
                *seen_nonspace = true;
            }
        }
    } else {
        for (size_t i = 0; i < n->child_count; i++) {
            count += ruby_count_spaces_rec(n->children[i], seen_nonspace, pending_space);
        }
    }
    return count;
}

static size_t ruby_count_spaces_in_node(const LpLayoutNode *n) {
    bool seen = false, pend = false;
    return ruby_count_spaces_rec(n, &seen, &pend);
}

static void ruby_invalidate_node_caches(LpLayoutNode *n) {
    n->min_content_cache = NAN;
    n->min_content_own_cache = NAN;
    n->max_content_cache = NAN;
    for (size_t i = 0; i < LP_LAYOUT_CACHE_SLOTS; i++) n->cache[i].valid = false;
}

static bool ruby_set_extra_ws_rec(LpLayoutNode *n, float extra_ws) {
    if (!n || !is_displayed(n) || is_out_of_flow(&n->style)) return false;
    bool changed = false;
    if (n->kind == LP_LN_TEXT) {
        if (!n->has_ruby_base_ws) {
            n->ruby_base_ws = n->style.word_spacing;
            n->has_ruby_base_ws = true;
        }
        float target = n->ruby_base_ws + extra_ws;
        if (fabsf(n->style.word_spacing - target) > 1e-4f) {
            n->style.word_spacing = target;
            ruby_invalidate_node_caches(n);
            changed = true;
        }
    } else {
        for (size_t i = 0; i < n->child_count; i++) {
            if (ruby_set_extra_ws_rec(n->children[i], extra_ws)) changed = true;
        }
        if (changed) ruby_invalidate_node_caches(n);
    }
    return changed;
}

static void ruby_align_distribute(LpRubyAlign align, float col_span, float item_span,
                                  float font_size, size_t n_spaces,
                                  float *out_inset, float *out_extra_per_space) {
    float extra = fmaxf(0.0f, col_span - item_span);
    if (extra <= 1e-4f) {
        *out_inset = 0.0f;
        *out_extra_per_space = 0.0f;
        return;
    }
    switch (align) {
        case LP_RUBY_ALIGN_START:
            *out_inset = 0.0f;
            *out_extra_per_space = 0.0f;
            break;
        case LP_RUBY_ALIGN_CENTER:
            *out_inset = extra * 0.5f;
            *out_extra_per_space = 0.0f;
            break;
        case LP_RUBY_ALIGN_SPACE_BETWEEN:
            if (n_spaces > 0) {
                *out_inset = 0.0f;
                *out_extra_per_space = extra / (float)n_spaces;
            } else {
                *out_inset = extra * 0.5f;
                *out_extra_per_space = 0.0f;
            }
            break;
        case LP_RUBY_ALIGN_SPACE_AROUND:
        default:
            if (n_spaces > 0) {
                float fs = font_size > 0.0f ? font_size : 16.0f;
                float inset = fminf(extra / (2.0f * (float)(n_spaces + 1)), fs);
                *out_inset = inset;
                *out_extra_per_space = fmaxf(0.0f, extra - 2.0f * inset) / (float)n_spaces;
            } else {
                *out_inset = extra * 0.5f;
                *out_extra_per_space = 0.0f;
            }
            break;
    }
}

static void ruby_measure_node_h(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *item,
                                float cb_w, float cb_h, float *out_w, float *out_h, float m[4]) {
    ruby_set_extra_ws_rec(item, 0.0f);
    get_margins(item, isfinite(cb_w) ? cb_w : 0.0f, m);
    float sw = spec_width(item, isfinite(cb_w) ? cb_w : 0.0f, cb_h);
    float w;
    if (!isnan(sw)) {
        w = clamp_w(bc, ctx, item, sw, isfinite(cb_w) ? cb_w : 0.0f);
    } else {
        w = clamp_w(bc, ctx, item, max_content(bc, ctx, item), isfinite(cb_w) ? cb_w : 0.0f);
    }
    float h = layout_at(bc, ctx, item, w, NAN, isfinite(cb_w) ? cb_w : w, cb_h, false);
    *out_w = w;
    *out_h = h;
}

static void ruby_measure_node_v(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *item,
                                float cb_w, float cb_h, float *out_w, float *out_h, float m[4]) {
    ruby_set_extra_ws_rec(item, 0.0f);
    float ref_cw = isfinite(cb_w) ? cb_w : 0.0f;
    get_margins(item, ref_cw, m);
    if (item->kind == LP_LN_TEXT) {
        float cpad[4];
        get_padding(item, ref_cw, cpad);
        float pw = cpad[1] + cpad[3] + eff_border_left(item) + eff_border_right(item);
        float ph = cpad[0] + cpad[2] + eff_border_top(item) + eff_border_bottom(item);
        float vw = 0.0f, vh = 0.0f;
        measure_vertical_text(bc, ctx->tm, item->display_text ? item->display_text : "", &item->style,
                              INFINITY, 0, &vw, &vh, NULL);
        *out_w = vw + pw;
        *out_h = vh + ph;
    } else {
        float sw = spec_width(item, ref_cw, cb_h);
        float sh = spec_height(item, isfinite(sw) ? sw : NAN, ref_cw, cb_h);
        float w = !isnan(sw)
            ? clamp_w(bc, ctx, item, sw, ref_cw)
            : clamp_w(bc, ctx, item, vertical_auto_width(bc, ctx, item, cb_w, cb_h, sh), ref_cw);
        float h = (!isnan(sh) && !has_input_error(item))
            ? clamp_h(item, sh, ref_cw, cb_h)
            : layout_at(bc, ctx, item, w, NAN, isfinite(cb_w) ? cb_w : w, cb_h, false);
        *out_w = w;
        *out_h = h;
    }
}

static void ruby_base_em_bounds(LayoutCtx *ctx, const LpLayoutNode *n, float base_h,
                                float *out_em_top, float *out_em_bot, float *out_baseline) {
    const LpComputedStyle *s = &n->style;
    float fs = s->font_size > 0.0f ? s->font_size : 16.0f;
    float lh = lp_computed_line_height_px(s, fs);
    float asc = fs * 0.80f;
    float desc = fs * 0.20f;
    float hl = (lh - fs) * 0.5f;
    if (ctx && ctx->tm) {
        LpNativeTypography tp = {0};
        LpNativeError err = {0};
        if (lp_measurer_typography(ctx->tm, s, &tp, &err) == LP_NATIVE_READY) {
            asc = tp.ascent_css_px;
            desc = tp.descent_css_px;
            hl = tp.half_leading_css_px;
        }
    }
    float em_top = hl;
    float em_bot = hl + asc + desc;
    if (em_bot > base_h && base_h > 0.0f && em_top <= 0.0f) {
        em_top = 0.0f;
        em_bot = base_h;
    }
    *out_em_top = em_top;
    *out_em_bot = em_bot;
    *out_baseline = hl + asc;
}

static float ruby_intrinsic(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *ruby, bool is_max) {
    float pb = pad_border_h(ruby, NAN);
    RubyModel m;
    ruby_build_model(bc, ruby, &m, false);
    LP_BC_CHECK(bc, 0.0f);
    if (m.col_count == 0) {
        ruby_model_free(bc, &m);
        return pb;
    }
    float *col_w = build_calloc(bc, m.col_count, sizeof(float));
    LP_BC_CHECK(bc, 0.0f);
    for (size_t c = 0; c < m.col_count; c++) {
        float bw = 0.0f;
        for (size_t j = 0; j < m.cols[c].base_count; j++) {
            LpLayoutNode *b = m.cols[c].bases[j];
            ruby_set_extra_ws_rec(b, 0.0f);
            float v = outer_intrinsic(bc, ctx, b, is_max);
            if (is_max) bw += v;
            else if (v > bw) bw = v;
        }
        float aw = 0.0f;
        float icw = 0.0f;
        for (size_t L = 0; L < m.level_count; L++) {
            LpLayoutNode *rt = m.cols[c].annots[L];
            if (!rt) continue;
            ruby_set_extra_ws_rec(rt, 0.0f);
            float v = outer_intrinsic(bc, ctx, rt, is_max);
            if (m.cols[c].sides[L] == 2u) icw += v;
            else if (v > aw) aw = v;
        }
        col_w[c] = fmaxf(bw, aw) + icw;
    }
    for (size_t si = 0; si < m.span_count; si++) {
        RubySpanAnnot *sp = &m.spans[si];
        ruby_set_extra_ws_rec(sp->node, 0.0f);
        float sw = outer_intrinsic(bc, ctx, sp->node, is_max);
        float cur = 0.0f;
        for (size_t c = sp->col_start; c < sp->col_end; c++) cur += col_w[c];
        if (sw > cur && sp->col_end > sp->col_start) {
            float add = (sw - cur) / (float)(sp->col_end - sp->col_start);
            for (size_t c = sp->col_start; c < sp->col_end; c++) col_w[c] += add;
        }
    }
    float total = 0.0f;
    for (size_t c = 0; c < m.col_count; c++) {
        if (is_max) total += col_w[c];
        else if (col_w[c] > total) total = col_w[c];
    }
    build_free(bc, col_w);
    ruby_model_free(bc, &m);
    return total + pb;
}

static float layout_ruby_vertical(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *ruby,
                                  float ox, float oy, float cw, float ch, bool perform, float *out_w) {
    bool is_block_ruby = (ruby->style.display == LP_DISP_BLOCK_RUBY);
    bool sideways_lr = (ruby->style.writing_mode == LP_WM_SIDEWAYS_LR);
    bool inline_rev = lp_wm_is_inline_reversed(ruby->style.writing_mode, ruby->style.direction_rtl);
    RubyModel m;
    ruby_build_model(bc, ruby, &m, true);
    LP_BC_CHECK(bc, 0.0f);

    for (size_t i = 0; i < m.ignored_ws_count; i++) {
        if (perform) {
            m.ignored_ws[i]->laid_out = true;
            m.ignored_ws[i]->x = ox;
            m.ignored_ws[i]->y = oy;
            m.ignored_ws[i]->width = 0.0f;
            m.ignored_ws[i]->height = 0.0f;
        }
    }

    if (m.col_count == 0) {
        ruby->ruby_over_extra = 0.0f;
        ruby->ruby_under_extra = 0.0f;
        ruby->ruby_overhang_start = 0.0f;
        ruby->ruby_overhang_end = 0.0f;
        ruby->has_ruby_metrics = true;
        if (out_w) *out_w = 0.0f;
        ruby_model_free(bc, &m);
        return 0.0f;
    }

    size_t C = m.col_count;
    size_t Lmax = m.level_count;
    float *col_h = build_calloc(bc, C, sizeof(float));
    float *base_h = build_calloc(bc, C, sizeof(float));
    float *base_w = build_calloc(bc, C, sizeof(float));
    float *level_over_w = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
    float *level_under_w = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
    LP_BC_CHECK(bc, 0.0f);
    float max_base_w = 0.0f;
    float base_em_w = ruby->style.font_size > 0.0f ? ruby->style.font_size : 16.0f;

    for (size_t c = 0; c < C; c++) {
        float bh_sum = 0.0f, bw_max = 0.0f;
        for (size_t j = 0; j < m.cols[c].base_count; j++) {
            float nw = 0.0f, nh = 0.0f, nm[4];
            ruby_measure_node_v(bc, ctx, m.cols[c].bases[j], cw, ch, &nw, &nh, nm);
            bh_sum += nh + nm[0] + nm[2];
            if (nw + nm[1] + nm[3] > bw_max) bw_max = nw + nm[1] + nm[3];
        }
        if (m.cols[c].base_count == 0) {
            bw_max = lp_computed_line_height_px(&ruby->style, ruby->style.font_size);
        }
        base_h[c] = bh_sum;
        base_w[c] = bw_max;
        if (bw_max > max_base_w) max_base_w = bw_max;

        float max_ah = 0.0f;
        for (size_t L = 0; L < Lmax; L++) {
            LpLayoutNode *rt = m.cols[c].annots[L];
            if (!rt) continue;
            float aw = 0.0f, ah = 0.0f, am[4];
            ruby_measure_node_v(bc, ctx, rt, cw, ch, &aw, &ah, am);
            float outer_ah = ah + am[0] + am[2];
            float outer_aw = aw + am[1] + am[3];
            if (outer_ah > max_ah) max_ah = outer_ah;
            if (m.cols[c].sides[L] == 1u) {
                if (outer_aw > level_under_w[L]) level_under_w[L] = outer_aw;
            } else {
                if (outer_aw > level_over_w[L]) level_over_w[L] = outer_aw;
            }
        }
        col_h[c] = fmaxf(bh_sum, max_ah);
    }

    for (size_t si = 0; si < m.span_count; si++) {
        RubySpanAnnot *sp = &m.spans[si];
        float aw = 0.0f, ah = 0.0f, am[4];
        ruby_measure_node_v(bc, ctx, sp->node, cw, ch, &aw, &ah, am);
        float outer_ah = ah + am[0] + am[2];
        float outer_aw = aw + am[1] + am[3];
        if (sp->side == 1u) {
            if (outer_aw > level_under_w[sp->level]) level_under_w[sp->level] = outer_aw;
        } else {
            if (outer_aw > level_over_w[sp->level]) level_over_w[sp->level] = outer_aw;
        }
        float cur_h = 0.0f;
        for (size_t c = sp->col_start; c < sp->col_end; c++) cur_h += col_h[c];
        if (outer_ah > cur_h && sp->col_end > sp->col_start) {
            float add = (outer_ah - cur_h) / (float)(sp->col_end - sp->col_start);
            for (size_t c = sp->col_start; c < sp->col_end; c++) col_h[c] += add;
        }
    }

    float total_over_w = 0.0f, total_under_w = 0.0f;
    for (size_t L = 0; L < Lmax; L++) {
        total_over_w += level_over_w[L];
        total_under_w += level_under_w[L];
    }
    float half_lead_w = fmaxf(0.0f, (max_base_w - base_em_w) * 0.5f);
    float over_extra = fmaxf(0.0f, total_over_w - half_lead_w);
    float under_extra = fmaxf(0.0f, total_under_w - half_lead_w);

    /* In vertical-rl / vertical-lr / sideways-rl: over is physical RIGHT, under is physical LEFT.
     * In sideways-lr: over is physical LEFT, under is physical RIGHT. */
    float right_extra = sideways_lr ? under_extra : over_extra;
    float left_extra = sideways_lr ? over_extra : under_extra;

    ruby->ruby_over_extra = is_block_ruby ? 0.0f : right_extra;
    ruby->ruby_under_extra = is_block_ruby ? 0.0f : left_extra;
    ruby->ruby_overhang_start = 0.0f;
    ruby->ruby_overhang_end = 0.0f;
    ruby->ruby_base_baseline = max_base_w * 0.5f;
    ruby->has_ruby_metrics = true;

    float total_h = 0.0f;
    for (size_t c = 0; c < C; c++) total_h += col_h[c];

    float box_w = is_block_ruby ? (left_extra + max_base_w + right_extra) : max_base_w;
    if (out_w) *out_w = box_w;

    if (perform) {
        float base_x_off = is_block_ruby ? left_extra : 0.0f;
        float em_left = base_x_off + half_lead_w;
        float em_right = base_x_off + max_base_w - half_lead_w;

        float *col_y = build_calloc(bc, C, sizeof(float));
        LP_BC_CHECK(bc, 0.0f);
        float cy = 0.0f;
        for (size_t c = 0; c < C; c++) {
            col_y[c] = cy;
            cy += col_h[c];
        }

        /* Place explicit wrappers */
        float *over_x_lvl = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
        float *under_x_lvl = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
        LP_BC_CHECK(bc, 0.0f);
        float acc_o = 0.0f, acc_u = 0.0f;
        for (size_t L = 0; L < Lmax; L++) {
            if (!sideways_lr) {
                over_x_lvl[L] = em_right + acc_o;
                under_x_lvl[L] = em_left - acc_u - level_under_w[L];
            } else {
                over_x_lvl[L] = em_left - acc_o - level_over_w[L];
                under_x_lvl[L] = em_right + acc_u;
            }
            acc_o += level_over_w[L];
            acc_u += level_under_w[L];
        }

        for (size_t wi = 0; wi < m.wrapper_count; wi++) {
            RubyWrapperRef *wr = &m.wrappers[wi];
            wr->node->laid_out = true;
            if (wr->level == SIZE_MAX) {
                wr->node->x = ox + base_x_off;
                wr->node->y = oy;
                wr->node->width = max_base_w;
                wr->node->height = total_h;
            } else {
                bool is_u = (wr->side == 1u);
                wr->node->x = ox + (is_u ? under_x_lvl[wr->level] : over_x_lvl[wr->level]);
                wr->node->y = oy;
                wr->node->width = is_u ? level_under_w[wr->level] : level_over_w[wr->level];
                wr->node->height = total_h;
            }
        }

        for (size_t c = 0; c < C; c++) {
            float slot_y = inline_rev ? (total_h - col_y[c] - col_h[c]) : col_y[c];
            LpRubyAlign b_align = (m.cols[c].base_count > 0) ? m.cols[c].bases[0]->style.ruby_align : ruby->style.ruby_align;
            float b_inset = 0.0f, b_ws = 0.0f;
            float b_fs = (m.cols[c].base_count > 0) ? m.cols[c].bases[0]->style.font_size : ruby->style.font_size;
            ruby_align_distribute(b_align, col_h[c], base_h[c], b_fs, 0, &b_inset, &b_ws);
            float by = slot_y + (inline_rev ? (col_h[c] - b_inset - base_h[c]) : b_inset);
            for (size_t j = 0; j < m.cols[c].base_count; j++) {
                LpLayoutNode *b = m.cols[c].bases[j];
                float nw = 0.0f, nh = 0.0f, nm[4];
                ruby_measure_node_v(bc, ctx, b, cw, ch, &nw, &nh, nm);
                layout_at(bc, ctx, b, nw, nh, isfinite(cw) ? cw : nw, isfinite(ch) ? ch : nh, true);
                float rel_ox = m.cols[c].rbc_parent ? 0.0f : (ox + base_x_off);
                float rel_oy = m.cols[c].rbc_parent ? 0.0f : oy;
                b->x = rel_ox + (max_base_w - nw) * 0.5f;
                b->y = rel_oy + by + nm[0];
                by += nh + nm[0] + nm[2];
            }
            for (size_t L = 0; L < Lmax; L++) {
                LpLayoutNode *rt = m.cols[c].annots[L];
                if (!rt) continue;
                float aw = 0.0f, ah = 0.0f, am[4];
                ruby_measure_node_v(bc, ctx, rt, cw, ch, &aw, &ah, am);
                float outer_ah = ah + am[0] + am[2];
                float a_inset = 0.0f, a_ws = 0.0f;
                ruby_align_distribute(rt->style.ruby_align, col_h[c], outer_ah, rt->style.font_size, 0, &a_inset, &a_ws);
                layout_at(bc, ctx, rt, aw, ah, isfinite(cw) ? cw : aw, isfinite(ch) ? ch : ah, true);
                bool is_u = (m.cols[c].sides[L] == 1u);
                float lx = is_u ? under_x_lvl[L] : over_x_lvl[L];
                float ay = slot_y + (inline_rev ? (col_h[c] - a_inset - outer_ah) : a_inset);
                if (m.cols[c].rtc_parents[L]) {
                    rt->x = am[3];
                    rt->y = ay + am[0];
                } else {
                    rt->x = ox + lx + am[3];
                    rt->y = oy + ay + am[0];
                }
            }
        }

        for (size_t si = 0; si < m.span_count; si++) {
            RubySpanAnnot *sp = &m.spans[si];
            float span_y0 = col_y[sp->col_start];
            float span_h = 0.0f;
            for (size_t c = sp->col_start; c < sp->col_end; c++) span_h += col_h[c];
            float aw = 0.0f, ah = 0.0f, am[4];
            ruby_measure_node_v(bc, ctx, sp->node, cw, ch, &aw, &ah, am);
            float outer_ah = ah + am[0] + am[2];
            float a_inset = 0.0f, a_ws = 0.0f;
            ruby_align_distribute(sp->node->style.ruby_align, span_h, outer_ah, sp->node->style.font_size, 0, &a_inset, &a_ws);
            layout_at(bc, ctx, sp->node, aw, ah, isfinite(cw) ? cw : aw, isfinite(ch) ? ch : ah, true);
            bool is_u = (sp->side == 1u);
            float lx = is_u ? under_x_lvl[sp->level] : over_x_lvl[sp->level];
            float ay = (inline_rev ? (total_h - span_y0 - span_h) : span_y0) +
                       (inline_rev ? (span_h - a_inset - outer_ah) : a_inset);
            sp->node->x = ox + lx + am[3];
            sp->node->y = oy + ay + am[0];
        }

        build_free(bc, under_x_lvl);
        build_free(bc, over_x_lvl);
        build_free(bc, col_y);
    }

    build_free(bc, level_under_w);
    build_free(bc, level_over_w);
    build_free(bc, base_w);
    build_free(bc, base_h);
    build_free(bc, col_h);
    ruby_model_free(bc, &m);
    return total_h;
}

static float layout_ruby(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *ruby,
                         float ox, float oy, float cw, float ch, bool perform, float *out_w) {
    if (lp_wm_is_vertical(ruby->style.writing_mode)) {
        return layout_ruby_vertical(bc, ctx, ruby, ox, oy, cw, ch, perform, out_w);
    }

    bool is_block_ruby = (ruby->style.display == LP_DISP_BLOCK_RUBY);
    bool rtl = ruby->style.direction_rtl;
    RubyModel m;
    ruby_build_model(bc, ruby, &m, false);
    LP_BC_CHECK(bc, 0.0f);

    for (size_t i = 0; i < m.ignored_ws_count; i++) {
        if (perform) {
            m.ignored_ws[i]->laid_out = true;
            m.ignored_ws[i]->x = ox;
            m.ignored_ws[i]->y = oy;
            m.ignored_ws[i]->width = 0.0f;
            m.ignored_ws[i]->height = 0.0f;
        }
    }

    if (m.col_count == 0) {
        float lh = lp_computed_line_height_px(&ruby->style, ruby->style.font_size);
        float em_t = 0.0f, em_b = lh, bl = lh * 0.8f;
        ruby_base_em_bounds(ctx, ruby, lh, &em_t, &em_b, &bl);
        ruby->ruby_over_extra = 0.0f;
        ruby->ruby_under_extra = 0.0f;
        ruby->ruby_overhang_start = 0.0f;
        ruby->ruby_overhang_end = 0.0f;
        ruby->ruby_base_baseline = bl;
        ruby->has_ruby_metrics = true;
        if (out_w) *out_w = 0.0f;
        ruby_model_free(bc, &m);
        return 0.0f;
    }

    size_t C = m.col_count;
    size_t Lmax = m.level_count;
    float *col_w = build_calloc(bc, C, sizeof(float));
    float *col_core_w = build_calloc(bc, C, sizeof(float));
    float *base_w = build_calloc(bc, C, sizeof(float));
    float *col_ic_w = build_calloc(bc, C, sizeof(float));
    float *col_max_rt_fs = build_calloc(bc, C, sizeof(float));
    float *level_over_h = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
    float *level_under_h = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
    LP_BC_CHECK(bc, 0.0f);

    float max_base_h = 0.0f;
    const LpLayoutNode *ref_base_node = ruby;
    bool have_ref_base = false;

    for (size_t c = 0; c < C; c++) {
        float bw_sum = 0.0f;
        for (size_t j = 0; j < m.cols[c].base_count; j++) {
            LpLayoutNode *b = m.cols[c].bases[j];
            float nw = 0.0f, nh = 0.0f, nm[4];
            ruby_measure_node_h(bc, ctx, b, cw, ch, &nw, &nh, nm);
            bw_sum += nw + nm[1] + nm[3];
            float oh = nh + nm[0] + nm[2];
            if (oh > max_base_h) max_base_h = oh;
            if (!have_ref_base) {
                ref_base_node = b;
                have_ref_base = true;
            }
        }
        base_w[c] = bw_sum;

        float max_aw = 0.0f;
        float icw = 0.0f;
        for (size_t L = 0; L < Lmax; L++) {
            LpLayoutNode *rt = m.cols[c].annots[L];
            if (!rt) continue;
            float aw = 0.0f, ah = 0.0f, am[4];
            ruby_measure_node_h(bc, ctx, rt, cw, ch, &aw, &ah, am);
            float outer_aw = aw + am[1] + am[3];
            float outer_ah = ah + am[0] + am[2];
            if (m.cols[c].sides[L] == 2u) {
                icw += outer_aw;
            } else {
                if (outer_aw > max_aw) max_aw = outer_aw;
                if (rt->style.font_size > col_max_rt_fs[c]) col_max_rt_fs[c] = rt->style.font_size;
                if (m.cols[c].sides[L] == 1u) {
                    if (outer_ah > level_under_h[L]) level_under_h[L] = outer_ah;
                } else {
                    if (outer_ah > level_over_h[L]) level_over_h[L] = outer_ah;
                }
            }
        }
        col_core_w[c] = fmaxf(bw_sum, max_aw);
        col_ic_w[c] = icw;
        col_w[c] = col_core_w[c] + icw;
    }

    if (max_base_h <= 0.0f) {
        max_base_h = lp_computed_line_height_px(&ruby->style, ruby->style.font_size);
    }

    for (size_t si = 0; si < m.span_count; si++) {
        RubySpanAnnot *sp = &m.spans[si];
        float aw = 0.0f, ah = 0.0f, am[4];
        ruby_measure_node_h(bc, ctx, sp->node, cw, ch, &aw, &ah, am);
        float outer_aw = aw + am[1] + am[3];
        float outer_ah = ah + am[0] + am[2];
        if (sp->side == 1u) {
            if (outer_ah > level_under_h[sp->level]) level_under_h[sp->level] = outer_ah;
        } else {
            if (outer_ah > level_over_h[sp->level]) level_over_h[sp->level] = outer_ah;
        }
        float cur_w = 0.0f;
        for (size_t c = sp->col_start; c < sp->col_end; c++) cur_w += col_w[c];
        if (outer_aw > cur_w && sp->col_end > sp->col_start) {
            float add = (outer_aw - cur_w) / (float)(sp->col_end - sp->col_start);
            for (size_t c = sp->col_start; c < sp->col_end; c++) {
                col_core_w[c] += add;
                col_w[c] += add;
            }
        }
    }

    float base_em_top = 0.0f, base_em_bot = max_base_h, base_bl = max_base_h * 0.8f;
    ruby_base_em_bounds(ctx, ref_base_node, max_base_h, &base_em_top, &base_em_bot, &base_bl);

    float total_over_h = 0.0f, total_under_h = 0.0f;
    for (size_t L = 0; L < Lmax; L++) {
        total_over_h += level_over_h[L];
        total_under_h += level_under_h[L];
    }

    float lead_top = fmaxf(0.0f, base_em_top);
    float lead_bot = fmaxf(0.0f, max_base_h - base_em_bot);
    float over_extra = fmaxf(0.0f, total_over_h - lead_top);
    float under_extra = fmaxf(0.0f, total_under_h - lead_bot);

    /* Compute ruby-overhang potential on inline-start (col 0) and inline-end (col C-1) */
    float oh_start = 0.0f, oh_end = 0.0f;
    if (ruby->style.ruby_overhang == LP_RUBY_OVERHANG_AUTO && !is_block_ruby) {
        if (col_core_w[0] > base_w[0] + 0.01f && col_max_rt_fs[0] > 0.0f) {
            LpRubyAlign a0 = (m.cols[0].base_count > 0) ? m.cols[0].bases[0]->style.ruby_align : ruby->style.ruby_align;
            size_t sp0 = (m.cols[0].base_count == 1) ? ruby_count_spaces_in_node(m.cols[0].bases[0]) : 0;
            float b_fs0 = (m.cols[0].base_count > 0) ? m.cols[0].bases[0]->style.font_size : ruby->style.font_size;
            float inset0 = 0.0f, ws0 = 0.0f;
            ruby_align_distribute(a0, col_core_w[0], base_w[0], b_fs0, sp0, &inset0, &ws0);
            oh_start = fminf(inset0, 0.5f * col_max_rt_fs[0]);
        }
        size_t cl = C - 1;
        if (col_core_w[cl] > base_w[cl] + 0.01f && col_max_rt_fs[cl] > 0.0f) {
            LpRubyAlign al = (m.cols[cl].base_count > 0) ? m.cols[cl].bases[0]->style.ruby_align : ruby->style.ruby_align;
            size_t spl = (m.cols[cl].base_count == 1) ? ruby_count_spaces_in_node(m.cols[cl].bases[0]) : 0;
            float b_fsl = (m.cols[cl].base_count > 0) ? m.cols[cl].bases[0]->style.font_size : ruby->style.font_size;
            float insetl = 0.0f, wsl = 0.0f;
            ruby_align_distribute(al, col_core_w[cl], base_w[cl], b_fsl, spl, &insetl, &wsl);
            float used_l = (spl > 0 && wsl > 0.0f) ? (col_core_w[cl] - 2.0f * insetl) : base_w[cl];
            float right_gap = fmaxf(0.0f, col_core_w[cl] - insetl - used_l);
            oh_end = fminf(right_gap, 0.5f * col_max_rt_fs[cl]);
        }
    }

    ruby->ruby_over_extra = is_block_ruby ? 0.0f : over_extra;
    ruby->ruby_under_extra = is_block_ruby ? 0.0f : under_extra;
    ruby->ruby_overhang_start = oh_start;
    ruby->ruby_overhang_end = oh_end;
    ruby->ruby_base_baseline = is_block_ruby ? (over_extra + base_bl) : base_bl;
    ruby->has_ruby_metrics = true;

    float total_cols_w = 0.0f;
    for (size_t c = 0; c < C; c++) total_cols_w += col_w[c];
    if (out_w) *out_w = total_cols_w;

    float content_h = is_block_ruby ? (over_extra + max_base_h + under_extra) : max_base_h;

    if (perform) {
        float base_y_off = is_block_ruby ? over_extra : 0.0f;
        float align_x_shift = 0.0f;
        if (is_block_ruby && isfinite(cw) && cw > total_cols_w) {
            LpTextAlign ta = lp_text_align_resolve(ruby->style.text_align, rtl);
            if (ta == LP_TA_CENTER) align_x_shift = (cw - total_cols_w) * 0.5f;
            else if (ta == LP_TA_RIGHT) align_x_shift = cw - total_cols_w;
        }

        float *col_x = build_calloc(bc, C, sizeof(float));
        LP_BC_CHECK(bc, 0.0f);
        float cx = 0.0f;
        for (size_t c = 0; c < C; c++) {
            col_x[c] = cx;
            cx += col_w[c];
        }

        float *over_y_lvl = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
        float *under_y_lvl = build_calloc(bc, Lmax > 0 ? Lmax : 1, sizeof(float));
        LP_BC_CHECK(bc, 0.0f);
        float acc_o = 0.0f, acc_u = 0.0f;
        for (size_t L = 0; L < Lmax; L++) {
            over_y_lvl[L] = base_y_off + base_em_top - acc_o - level_over_h[L];
            under_y_lvl[L] = base_y_off + base_em_bot + acc_u;
            acc_o += level_over_h[L];
            acc_u += level_under_h[L];
        }

        for (size_t wi = 0; wi < m.wrapper_count; wi++) {
            RubyWrapperRef *wr = &m.wrappers[wi];
            wr->node->laid_out = true;
            if (wr->level == SIZE_MAX) {
                wr->node->x = ox + align_x_shift;
                wr->node->y = oy + base_y_off;
                wr->node->width = total_cols_w;
                wr->node->height = max_base_h;
            } else {
                bool is_u = (wr->side == 1u);
                wr->node->x = ox + align_x_shift;
                wr->node->y = oy + (is_u ? under_y_lvl[wr->level] : over_y_lvl[wr->level]);
                wr->node->width = total_cols_w;
                wr->node->height = is_u ? level_under_h[wr->level] : level_over_h[wr->level];
            }
        }

        for (size_t c = 0; c < C; c++) {
            float slot_x = rtl ? (total_cols_w - col_x[c] - col_w[c]) : col_x[c];
            float core_w = col_core_w[c];

            /* Position base(s) within [slot_x, slot_x + core_w] */
            if (m.cols[c].base_count == 1) {
                LpLayoutNode *b = m.cols[c].bases[0];
                float nw = 0.0f, nh = 0.0f, nm[4];
                ruby_measure_node_h(bc, ctx, b, cw, ch, &nw, &nh, nm);
                float outer_nw = nw + nm[1] + nm[3];
                size_t n_sp = ruby_count_spaces_in_node(b);
                float inset = 0.0f, extra_ws = 0.0f;
                ruby_align_distribute(b->style.ruby_align, core_w, outer_nw, b->style.font_size, n_sp, &inset, &extra_ws);
                float final_w = nw;
                if (extra_ws > 1e-4f && n_sp > 0) {
                    ruby_set_extra_ws_rec(b, extra_ws);
                    final_w = nw + extra_ws * (float)n_sp;
                }
                nh = layout_at(bc, ctx, b, final_w, NAN, isfinite(cw) ? cw : final_w, ch, true);
                float outer_final_w = final_w + nm[1] + nm[3];
                float bx_in_col = rtl ? (core_w - inset - outer_final_w) : inset;
                if (m.cols[c].rbc_parent) {
                    b->x = slot_x + bx_in_col + nm[3];
                    b->y = (max_base_h - nh) * 0.5f;
                } else {
                    b->x = ox + align_x_shift + slot_x + bx_in_col + nm[3];
                    b->y = oy + base_y_off + (max_base_h - nh) * 0.5f;
                }
            } else if (m.cols[c].base_count > 1) {
                LpRubyAlign b_align = m.cols[c].bases[0]->style.ruby_align;
                float inset = 0.0f, extra_gap = 0.0f;
                size_t n_gaps = m.cols[c].base_count - 1;
                ruby_align_distribute(b_align, core_w, base_w[c], m.cols[c].bases[0]->style.font_size, n_gaps, &inset, &extra_gap);
                float bx = inset;
                for (size_t j = 0; j < m.cols[c].base_count; j++) {
                    LpLayoutNode *b = m.cols[c].bases[j];
                    float nw = 0.0f, nh = 0.0f, nm[4];
                    ruby_measure_node_h(bc, ctx, b, cw, ch, &nw, &nh, nm);
                    nh = layout_at(bc, ctx, b, nw, NAN, isfinite(cw) ? cw : nw, ch, true);
                    float outer_nw = nw + nm[1] + nm[3];
                    float px = rtl ? (core_w - bx - outer_nw) : bx;
                    if (m.cols[c].rbc_parent) {
                        b->x = slot_x + px + nm[3];
                        b->y = (max_base_h - nh) * 0.5f;
                    } else {
                        b->x = ox + align_x_shift + slot_x + px + nm[3];
                        b->y = oy + base_y_off + (max_base_h - nh) * 0.5f;
                    }
                    bx += outer_nw + extra_gap;
                }
            }

            /* Position annotations for each level L */
            float ic_x = slot_x + core_w;
            for (size_t L = 0; L < Lmax; L++) {
                LpLayoutNode *rt = m.cols[c].annots[L];
                if (!rt) continue;
                float aw = 0.0f, ah = 0.0f, am[4];
                ruby_measure_node_h(bc, ctx, rt, cw, ch, &aw, &ah, am);
                if (m.cols[c].sides[L] == 2u) {
                    /* inter-character: placed to right of base */
                    ah = layout_at(bc, ctx, rt, aw, NAN, isfinite(cw) ? cw : aw, ch, true);
                    if (m.cols[c].rtc_parents[L]) {
                        rt->x = ic_x + am[3];
                        rt->y = (max_base_h - ah) * 0.5f;
                    } else {
                        rt->x = ox + align_x_shift + ic_x + am[3];
                        rt->y = oy + base_y_off + (max_base_h - ah) * 0.5f;
                    }
                    ic_x += aw + am[1] + am[3];
                    continue;
                }
                float outer_aw = aw + am[1] + am[3];
                size_t n_sp = ruby_count_spaces_in_node(rt);
                float inset = 0.0f, extra_ws = 0.0f;
                ruby_align_distribute(rt->style.ruby_align, core_w, outer_aw, rt->style.font_size, n_sp, &inset, &extra_ws);
                float final_w = aw;
                if (extra_ws > 1e-4f && n_sp > 0) {
                    ruby_set_extra_ws_rec(rt, extra_ws);
                    final_w = aw + extra_ws * (float)n_sp;
                }
                ah = layout_at(bc, ctx, rt, final_w, NAN, isfinite(cw) ? cw : final_w, ch, true);
                float outer_final_w = final_w + am[1] + am[3];
                float ax_in_col = rtl ? (core_w - inset - outer_final_w) : inset;
                bool is_u = (m.cols[c].sides[L] == 1u);
                float ly = is_u ? under_y_lvl[L] : over_y_lvl[L];
                if (m.cols[c].rtc_parents[L]) {
                    rt->x = slot_x + ax_in_col + am[3];
                    rt->y = am[0];
                } else {
                    rt->x = ox + align_x_shift + slot_x + ax_in_col + am[3];
                    rt->y = oy + ly + am[0];
                }
            }
        }

        /* Position spanning annotations */
        for (size_t si = 0; si < m.span_count; si++) {
            RubySpanAnnot *sp = &m.spans[si];
            float span_x0 = col_x[sp->col_start];
            float span_w = 0.0f;
            for (size_t c = sp->col_start; c < sp->col_end; c++) span_w += col_w[c];
            float aw = 0.0f, ah = 0.0f, am[4];
            ruby_measure_node_h(bc, ctx, sp->node, cw, ch, &aw, &ah, am);
            float outer_aw = aw + am[1] + am[3];
            size_t n_sp = ruby_count_spaces_in_node(sp->node);
            float inset = 0.0f, extra_ws = 0.0f;
            ruby_align_distribute(sp->node->style.ruby_align, span_w, outer_aw, sp->node->style.font_size, n_sp, &inset, &extra_ws);
            float final_w = aw;
            if (extra_ws > 1e-4f && n_sp > 0) {
                ruby_set_extra_ws_rec(sp->node, extra_ws);
                final_w = aw + extra_ws * (float)n_sp;
            }
            ah = layout_at(bc, ctx, sp->node, final_w, NAN, isfinite(cw) ? cw : final_w, ch, true);
            float outer_final_w = final_w + am[1] + am[3];
            float sx = rtl ? (total_cols_w - span_x0 - span_w) : span_x0;
            float ax_in_span = rtl ? (span_w - inset - outer_final_w) : inset;
            bool is_u = (sp->side == 1u);
            float ly = is_u ? under_y_lvl[sp->level] : over_y_lvl[sp->level];
            sp->node->x = ox + align_x_shift + sx + ax_in_span + am[3];
            sp->node->y = oy + ly + am[0];
        }

        build_free(bc, under_y_lvl);
        build_free(bc, over_y_lvl);
        build_free(bc, col_x);
    }

    build_free(bc, level_under_h);
    build_free(bc, level_over_h);
    build_free(bc, col_max_rt_fs);
    build_free(bc, col_ic_w);
    build_free(bc, base_w);
    build_free(bc, col_core_w);
    build_free(bc, col_w);
    ruby_model_free(bc, &m);
    return content_h;
}

static void outside_marker_line_strut(LayoutCtx *ctx, const LpLayoutNode *li,
                                      float *out_extra_top, float *out_extra_bot) {
    *out_extra_top = 0.0f;
    *out_extra_bot = 0.0f;
    if (!ctx || !ctx->tm || !li || li->style.display != LP_DISP_LIST_ITEM) return;
    const LpLayoutNode *mk = NULL;
    const LpComputedStyle *li_s = &li->style;
    bool found_fc = false;
    for (size_t i = 0; i < li->child_count; i++) {
        const LpLayoutNode *c = li->children[i];
        if (!c) continue;
        if (c->list_marker_outside) { if (!mk) mk = c; continue; }
        if (!found_fc && is_displayed(c) && !is_out_of_flow(&c->style) &&
            !c->svg_shape && !c->is_table_overlay) {
            if (c->kind == LP_LN_TEXT) li_s = &c->style;
            found_fc = true;
        }
    }
    if (!mk) return;
    LpNativeTypography li_t = {0}, mk_t = {0};
    if (lp_measurer_typography(ctx->tm, li_s, &li_t, NULL) != LP_NATIVE_READY) return;
    if (lp_measurer_typography(ctx->tm, &mk->style, &mk_t, NULL) != LP_NATIVE_READY) return;
    if (fabsf(mk_t.font_css_px - li_t.font_css_px) <= 0.1f &&
        fabsf(mk_t.line_height_css_px - li_t.line_height_css_px) <= 0.1f) return;
    float li_above = li_t.ascent_css_px + li_t.half_leading_css_px;
    float li_below = li_t.descent_css_px + li_t.half_leading_css_px;
    float mk_above = mk_t.ascent_css_px + mk_t.half_leading_css_px;
    float mk_below = mk_t.descent_css_px + mk_t.half_leading_css_px;
    *out_extra_top = fmaxf(0.0f, mk_above - li_above);
    *out_extra_bot = fmaxf(0.0f, mk_below - li_below);
}

static void position_outside_list_marker(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *li, float mk_extra_top) {
    if (!li || li->style.display != LP_DISP_LIST_ITEM) return;
    LpLayoutNode *mk = NULL;
    for (size_t i = 0; i < li->child_count; i++) {
        if (li->children[i]->list_marker_outside) { mk = li->children[i]; break; }
    }
    if (!mk) return;

    float first_y = li->pad_top;
    float fs = li->style.font_size > 0.0f ? li->style.font_size : 16.0f;
    float lh = lp_measurer_line_height(ctx->tm, &li->style);
    for (size_t i = 0; i < li->child_count; i++) {
        const LpLayoutNode *fc = li->children[i];
        if (!is_displayed(fc) || is_out_of_flow(&fc->style) || fc->svg_shape ||
            fc->list_marker_outside || fc->is_table_overlay) continue;
        if (fc->laid_out) {
            first_y = fc->y;
            if (fc->kind == LP_LN_TEXT) {
                fs = fc->style.font_size > 0.0f ? fc->style.font_size : fs;
                lh = lp_measurer_line_height(ctx->tm, &fc->style);
            }
        }
        break;
    }

    if (mk->kind == LP_LN_TEXT) {
        const char *txt = mk->display_text ? mk->display_text : "";
        float mfs = mk->style.font_size > 0.0f ? mk->style.font_size : fs;
        float mk_lh = lp_measurer_line_height(ctx->tm, &mk->style);
        LpTextMetrics tm_res;
        float gap = 0.0f;
        float total_adv = 0.0f;
        if (mk->marker_explicit_content) {
            size_t tlen = strlen(txt);
            size_t trimmed_len = tlen;
            while (trimmed_len > 0 && txt[trimmed_len - 1] == ' ') trimmed_len--;
            size_t trail_sp = tlen - trimmed_len;
            if (trail_sp > 0 && tlen + 2 < 256) {
                /* Measure exact advance including trailing space via "txtX" - "X" with preserved spaces */
                LpComputedStyle sp = mk->style;
                sp.white_space = LP_WS_PRE;
                sp.text_indent = lp_len_px(0.0f);
                char buf_x[256];
                memcpy(buf_x, txt, tlen);
                buf_x[tlen] = 'X';
                buf_x[tlen + 1] = '\0';
                LpTextMetrics m_all, m_x;
                build_measure(bc, ctx->tm, buf_x, &sp, INFINITY, 0, &m_all);
                LP_BC_CHECK_VOID(bc);
                build_measure(bc, ctx->tm, "X", &sp, INFINITY, 0, &m_x);
                LP_BC_CHECK_VOID(bc);
                build_measure(bc, ctx->tm, txt, &mk->style, INFINITY, 0, &tm_res);
                LP_BC_CHECK_VOID(bc);
                total_adv = fmaxf(tm_res.width, m_all.width - m_x.width);
            } else {
                build_measure(bc, ctx->tm, txt, &mk->style, INFINITY, 0, &tm_res);
                LP_BC_CHECK_VOID(bc);
                total_adv = tm_res.width;
            }
        } else {
            build_measure(bc, ctx->tm, txt, &mk->style, INFINITY, 0, &tm_res);
            LP_BC_CHECK_VOID(bc);
            if (li->style.list_style_type != LP_LIST_STYLE_STRING) {
                gap = space_advance(bc, ctx, &mk->style);
                LP_BC_CHECK_VOID(bc);
            } else if (li->style.list_style_string) {
                size_t slen = strlen(li->style.list_style_string);
                if (slen > 0 && li->style.list_style_string[slen - 1] == ' ') {
                    gap = space_advance(bc, ctx, &mk->style);
                    LP_BC_CHECK_VOID(bc);
                }
            }
            total_adv = tm_res.width + gap;
        }
        float mw = ceilf(fmaxf(tm_res.width, total_adv) + 0.5f);
        float mh = fmaxf(tm_res.height, mk_lh);
        layout_at(bc, ctx, mk, mw, mh, li->width, li->height, true);
        LP_BC_CHECK_VOID(bc);
        mk->x = -total_adv;
        float baseline_shift = 0.0f;
        if (fabsf(mfs - fs) > 0.01f || fabsf(mk_lh - lh) > 0.01f) {
            float li_base = lh * 0.5f + fs * 0.35f;
            float mk_base = mk_lh * 0.5f + mfs * 0.35f;
            baseline_shift = li_base - mk_base;
        }
        mk->y = first_y + baseline_shift;
    } else if (li->style.list_style_image_url && li->style.list_style_image_url[0]) {
        float mfs = mk->style.font_size > 0.0f ? mk->style.font_size : fs;
        float sz = floorf(mfs * 0.625f + 0.5f);
        float gap = floorf((mfs * 0.25f + 4.5f) * 2.0f + 0.5f) * 0.5f;
        layout_at(bc, ctx, mk, sz, sz, li->width, li->height, true);
        LP_BC_CHECK_VOID(bc);
        mk->x = -(sz + gap);
        mk->y = first_y + (lh - sz) * 0.5f;
    } else {
        float mfs = mk->style.font_size > 0.0f ? mk->style.font_size : fs;
        float mk_lh = lp_measurer_line_height(ctx->tm, &mk->style);
        float sz = 0.0f, ox = 0.0f, oy = 0.0f, adv = 0.0f;
        lp_list_symbol_metrics(mfs, mk_lh, false, &sz, &ox, &oy, &adv);
        layout_at(bc, ctx, mk, sz, sz, li->width, li->height, true);
        LP_BC_CHECK_VOID(bc);
        mk->x = ox;
        mk->y = (mk_extra_top > 0.25f ? (first_y - mk_extra_top) : first_y) + oy;
    }
}

/* ---- Core Box Layout & Cache ----------------------------------------------------------------- */

static bool f_same(float a, float b) {
    if (isnan(a) && isnan(b)) return true;
    if (isnan(a) != isnan(b)) return false;
    if (isinf(a) && isinf(b)) return (a > 0) == (b > 0);
    return fabsf(a - b) < 0.02f;
}

static float lookup_cache(const LpLayoutNode *n, float w, float forced_h, float cb_w, float cb_h) {
    for (int i = 0; i < LP_LAYOUT_CACHE_SLOTS; i++) {
        const LpSizeCacheSlot *s = &n->cache[i];
        if (s->valid && f_same(s->w, w) && f_same(s->forced_h, forced_h) &&
            f_same(s->cb_w, cb_w) && f_same(s->cb_h, cb_h)) {
            return s->result_h;
        }
    }
    return NAN;
}

static void store_cache(LpLayoutNode *n, float w, float forced_h, float cb_w, float cb_h, float res) {
    uint8_t idx = n->cache_cursor % LP_LAYOUT_CACHE_SLOTS;
    n->cache_cursor++;
    n->cache[idx] = (LpSizeCacheSlot){ w, forced_h, cb_w, cb_h, res, true };
}

static float measure_input_error(BuildControl *bc, LayoutCtx *ctx, const LpLayoutNode *n, float w) {
    if (!has_input_error(n)) return 0.0f;
    build_tick(bc);
    lp_computed_style_init(&bc->scratch);
    if(!bc->scratch.font_family) { build_fail(bc,LP_NATIVE_RESOURCE_FAILURE); return 0.0f; }
    free(bc->scratch.font_family);bc->scratch.font_family=NULL;
    LpComputedStyle es=bc->scratch;memset(&bc->scratch,0,sizeof(bc->scratch));
    es.font_family=n->style.font_family; /* bounded borrowed measurement style */
    float base_fs = (n->style.font_size > 0.0f && isfinite(n->style.font_size)) ? n->style.font_size : 16.0f;
    es.font_size = base_fs * 0.8125f;
    es.font_weight = 400;
    es.line_height_kind = LP_LH_NUMBER;
    es.line_height = 1.3f;
    float wrap_w = isfinite(w) ? fmaxf(1.0f, w) : INFINITY;
    LpTextMetrics m;
    build_measure(bc, ctx->tm, n->error_text, &es, wrap_w, 0, &m);
    LP_BC_CHECK(bc, 0.0f);
    float text_h = (isfinite(m.height) && m.height > 0.0f) ? m.height : lp_measurer_line_height(ctx->tm, &es);
    if (!isfinite(text_h) || text_h < 0.0f) text_h = 0.0f;
    return text_h + 4.0f;
}

static float layout_at(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, float w, float forced_h, float cb_w, float cb_h, bool perform) {
    LP_BC_CHECK(bc, 0.0f);
    bc->node_id=n->id;
    const SubgridCtx *my_subgrid = ctx->pending_subgrid;
    ctx->pending_subgrid = NULL;
    const LpFloatTracker *my_floats = ctx->pending_floats;
    ctx->pending_floats = NULL;
    float my_ruby_bsa = ctx->pending_ruby_bsa;
    ctx->pending_ruby_bsa = 0.0f;
    if (!perform && !my_subgrid && !my_floats && my_ruby_bsa <= 0.0f && !is_ruby(&n->style)) {
        float c = lookup_cache(n, w, forced_h, cb_w, cb_h);
        if (!isnan(c)) return c;
    }

    const LpComputedStyle *s = &n->style;
    float pad[4];
    get_padding(n, cb_w, pad);
    float pad_h = pad[1] + pad[3];
    float pad_v = pad[0] + pad[2];
    float bt = eff_border_top(n);
    float br = eff_border_right(n);
    float bb = eff_border_bottom(n);
    float bl = eff_border_left(n);
    float b_h = bl + br;
    float b_v = bt + bb;

    float h = forced_h;
    if (isnan(h)) {
        float sh = spec_height(n, w, cb_w, cb_h);
        if (!isnan(sh)) h = clamp_h(n, sh, cb_w, cb_h);
    }

    if (n->kind == LP_LN_BOX && is_table(s)) {
        float tbl_h = layout_table(bc, ctx, n, w, h, cb_w, cb_h, perform);
        LP_BC_CHECK(bc, 0.0f);
        float total = isnan(h) ? clamp_h(n, tbl_h, cb_w, cb_h) : fmaxf(h, tbl_h);
        if (perform) {
            n->laid_out = true;
            n->width = w;
            n->height = total;
            n->error_height = 0.0f;
            if (s->border_collapse == LP_BORDER_COLLAPSE_COLLAPSE) {
                n->pad_top = n->pad_right = n->pad_bottom = n->pad_left = 0.0f;
            } else {
                n->pad_top = bt + pad[0];
                n->pad_left = bl + pad[3];
                n->pad_right = br + pad[1];
                n->pad_bottom = bb + pad[2];
            }
        } else if (!my_subgrid && !my_floats) {
            store_cache(n, w, forced_h, cb_w, cb_h, total);
        }
        return total;
    }

    float err_h = (n->kind == LP_LN_INPUT) ? measure_input_error(bc, ctx, n, w) : 0.0f;
    LP_BC_CHECK(bc, 0.0f);
    float gl = 0.0f, gr = 0.0f, gb = 0.0f;
    lp_scrollbar_reserved_gutters((uint8_t)lp_layout_used_overflow_x(n),
                                  (uint8_t)lp_layout_used_overflow_y(n),
                                  s->direction_rtl,
                                  (uint8_t)s->scrollbar_width,
                                  (uint8_t)s->scrollbar_gutter,
                                  (s->scrollbar_color_flags & LP_SB_COLOR_SET) != 0,
                                  false, false,
                                  &gl, &gr, &gb);
    float field_h;
    if (isnan(forced_h)) {
        /* Explicit CSS height/min-height/max-height targets the input control box itself;
         * the validation error row is reserved below the control box in flow (total = fh + err_h). */
        field_h = h;
    } else if (err_h > 0.0f) {
        /* Parent container forced total slot height (e.g. flex/grid/abspos stretch);
         * reserve err_h below the control box without collapsing below padding+border+gutter. */
        field_h = fmaxf(pad_v + b_v + gb, forced_h - err_h);
    } else {
        field_h = fmaxf(0.0f, forced_h);
    }
    float cw = fmaxf(0.0f, w - pad_h - b_h - gl - gr);
    float ch = isnan(field_h) ? NAN : fmaxf(0.0f, field_h - pad_v - b_v - gb);
    float ox = bl + gl + pad[3];
    float oy = bt + pad[0];

    float content_h = 0.0f;
    if (n->kind == LP_LN_TEXT || (n->kind == LP_LN_BUTTON && n->child_count == 0)) {
        const char *t = n->display_text ? n->display_text : "";
        if (!*t) {
            content_h = (n->kind == LP_LN_BUTTON) ? lp_measurer_line_height(ctx->tm, s) : 0.0f;
        } else if (lp_wm_is_vertical(s->writing_mode)) {
            int32_t eff_clamp = n->effective_line_clamp > 0 ? n->effective_line_clamp : s->line_clamp;
            float vw = 0.0f, vh = 0.0f;
            measure_vertical_text(bc, ctx->tm, t, s, isfinite(ch) ? ch : INFINITY, eff_clamp, &vw, &vh, NULL);
            LP_BC_CHECK(bc, 0.0f);
            content_h = vh;
        } else {
            bool wraps = (s->white_space != LP_WS_NOWRAP && s->white_space != LP_WS_PRE);
            int32_t eff_clamp = n->effective_line_clamp > 0 ? n->effective_line_clamp : s->line_clamp;
            LpTextMetrics m;
            build_measure(bc, ctx->tm, t, s, wraps ? cw : INFINITY, eff_clamp, &m);
            LP_BC_CHECK(bc, 0.0f);
            content_h = m.height;
        }
    } else if (n->kind == LP_LN_INPUT && n->child_count == 0) {
        float lh = lp_measurer_line_height(ctx->tm, s);
        if (n->multiline) {
            if (s->field_sizing == LP_FIELD_SIZING_CONTENT) {
                bool has_val = (n->text && *n->text);
                const char *sample = has_val ? n->text : (n->placeholder && *n->placeholder ? n->placeholder : "");
                const LpComputedStyle *ms_base = (!has_val && n->placeholder_style) ? n->placeholder_style : s;
                if (!*sample) {
                    content_h = lh;
                } else {
                    LpComputedStyle ms = *ms_base;
                    if (ms.white_space == LP_WS_NORMAL) ms.white_space = LP_WS_PRE_WRAP;
                    LpTextMetrics m;
                    build_measure(bc, ctx->tm, sample, &ms, cw, 0, &m);
                    LP_BC_CHECK(bc, 0.0f);
                    int32_t lines = m.lines > 1 ? m.lines : 1;
                    content_h = (float)lines * lh;
                }
            } else {
                const char *sample = (n->text && *n->text) ? n->text : " ";
                LpTextMetrics m;
                build_measure(bc, ctx->tm, sample, s, cw, 0, &m);
                LP_BC_CHECK(bc, 0.0f);
                int32_t lines = m.lines > 2 ? m.lines : 2;
                content_h = (float)lines * lh;
            }
        } else {
            content_h = lh;
        }
    } else {
        for (int sb_pass = 0; sb_pass < 2; sb_pass++) {
            if (is_flex(s)) {
                float min_ch = fmaxf(0.0f, min_height_of(n, cb_w, cb_h) - pad_v - b_v - gb);
                float max_ch = fmaxf(0.0f, max_height_of(n, cb_w, cb_h) - pad_v - b_v - gb);
                content_h = layout_flex(bc, ctx, n, ox, oy, cw, ch, min_ch, max_ch, perform);
            } else if (is_grid(s)) {
                content_h = layout_grid_ex(bc, ctx, n, ox, oy, cw, ch, perform, my_subgrid);
            } else if (is_multicol_container(s)) {
                content_h = layout_multicol(bc, ctx, n, ox, oy, cw, ch, perform);
            } else if (is_ruby(s)) {
                float rw = 0.0f;
                content_h = layout_ruby(bc, ctx, n, ox, oy, cw, ch, perform, &rw);
            } else if (lp_wm_is_vertical(s->writing_mode)) {
                float bw = 0.0f, bh = 0.0f;
                layout_block_vertical(bc, ctx, n, ox, oy, cw, ch, perform, &bw, &bh);
                content_h = bh;
            } else {
                float saved_bsa = ctx->active_ruby_bsa;
                ctx->active_ruby_bsa = my_ruby_bsa;
                content_h = layout_block_ex(bc, ctx, n, ox, oy, cw, ch, perform, my_floats);
                ctx->active_ruby_bsa = saved_bsa;
            }
            LP_BC_CHECK(bc, 0.0f);
            if (sb_pass == 0 && perform && !isnan(ch) &&
                lp_layout_used_overflow_y(n) == LP_OVERFLOW_AUTO &&
                content_h > ch + 0.5f &&
                s->scrollbar_width != LP_SCROLLBAR_WIDTH_NONE &&
                ((s->scrollbar_color_flags & LP_SB_COLOR_SET) != 0 || s->scrollbar_width == LP_SCROLLBAR_WIDTH_THIN)) {
                float gl2 = 0.0f, gr2 = 0.0f, gb2 = 0.0f;
                lp_scrollbar_reserved_gutters((uint8_t)lp_layout_used_overflow_x(n),
                                              (uint8_t)lp_layout_used_overflow_y(n),
                                              s->direction_rtl,
                                              (uint8_t)s->scrollbar_width,
                                              (uint8_t)s->scrollbar_gutter,
                                              (s->scrollbar_color_flags & LP_SB_COLOR_SET) != 0,
                                              false, true,
                                              &gl2, &gr2, &gb2);
                if (gl2 != gl || gr2 != gr || gb2 != gb) {
                    gl = gl2; gr = gr2; gb = gb2;
                    cw = fmaxf(0.0f, w - pad_h - b_h - gl - gr);
                    ch = fmaxf(0.0f, field_h - pad_v - b_v - gb);
                    ox = bl + gl + pad[3];
                    continue;
                }
            }
            break;
        }
    }

    /* Outside ::marker font/line-height strut expansion (CSS Inline Layout 3 §4.2) */
    float mk_extra_top = 0.0f, mk_extra_bot = 0.0f;
    if (s->display == LP_DISP_LIST_ITEM) {
        outside_marker_line_strut(ctx, n, &mk_extra_top, &mk_extra_bot);
        if (mk_extra_top + mk_extra_bot > 0.25f) {
            content_h += roundf(mk_extra_top + mk_extra_bot);
        }
    }

    /* size containment (and inline-size containment in vertical writing modes): auto height uses contain-intrinsic-height (0 if none). */
    uint8_t eff_contain = lp_style_effective_contain(s);
    bool contain_h = ((s->container_type & LP_CONTAINER_SIZE) != 0u || (eff_contain & LP_CONTAIN_SIZE) != 0) ||
                     (lp_wm_is_vertical(s->writing_mode) &&
                      ((s->container_type & LP_CONTAINER_INLINE_SIZE) != 0u || (eff_contain & LP_CONTAIN_INLINE_SIZE) != 0));
    float contained_h = contain_h ? lp_style_contain_intrinsic_px(s->contain_intrinsic_height) : content_h;
    float auto_border_h = contained_h + pad_v + b_v + gb;
    float fh;
    if (isnan(field_h)) {
        float raw_h = auto_border_h;
        if (lp_len_is_calc_size(s->height)) {
            float cv = resolve_calc_size_height(n, s->height, auto_border_h, cb_w, cb_h);
            if (!isnan(cv)) raw_h = cv;
        }
        fh = clamp_h_intrinsic(n, raw_h, auto_border_h, cb_w, cb_h);
    } else if (isnan(forced_h) &&
               (height_bound_is_intrinsic(s->min_height) || height_bound_is_intrinsic(s->max_height))) {
        fh = clamp_h_intrinsic(n, field_h, auto_border_h, cb_w, cb_h);
    } else {
        fh = field_h;
    }
    float total = fh + err_h;
    if (perform) {
        n->laid_out = true;
        n->width = w;
        n->height = total;
        n->error_height = err_h;
        n->scrollbar_gutter_left = gl;
        n->scrollbar_gutter_right = gr;
        n->scrollbar_gutter_bottom = gb;
        n->pad_top = oy;
        n->pad_left = ox;
        n->pad_right = br + gr + pad[1];
        n->pad_bottom = bb + gb + pad[2];
        if (s->display == LP_DISP_TABLE_CELL) {
            float inner_h = fmaxf(0.0f, total - oy - (bb + gb + pad[2]));
            float extra_y = fmaxf(0.0f, inner_h - content_h);
            if (extra_y > 0.01f) {
                if (s->vertical_align == LP_VA_MIDDLE) table_shift_cell_children(n, extra_y * 0.5f);
                else if (s->vertical_align == LP_VA_BOTTOM) table_shift_cell_children(n, extra_y);
            }
        } else if (s->display == LP_DISP_LIST_ITEM) {
            if (mk_extra_top > 0.25f) {
                for (size_t ci = 0; ci < n->child_count; ci++) {
                    LpLayoutNode *ch = n->children[ci];
                    if (ch && ch->laid_out && !ch->list_marker_outside && !is_out_of_flow(&ch->style)) {
                        ch->y += mk_extra_top;
                    }
                }
            }
            position_outside_list_marker(bc, ctx, n, mk_extra_top);
            LP_BC_CHECK(bc, 0.0f);
        }
    } else if (!my_subgrid && !my_floats && my_ruby_bsa <= 0.0f && !is_ruby(&n->style)) {
        store_cache(n, w, forced_h, cb_w, cb_h, total);
    }
    return total;
}

/* ---- M8m: CSS Anchor Positioning Level 1 Layout ---------------------------------------------- */

static void register_placed_anchor(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    if (!ctx || !n) return;
    if (ctx->placed_anchor_count == ctx->placed_anchor_cap) {
        size_t nc = ctx->placed_anchor_cap ? build_product(bc, ctx->placed_anchor_cap, 2) : 16;
        LpLayoutNode **arr = (LpLayoutNode **)build_realloc(
            bc, ctx->placed_anchors, build_product(bc, nc, sizeof(LpLayoutNode *)));
        if (!arr) return;
        ctx->placed_anchors = arr;
        ctx->placed_anchor_cap = nc;
    }
    ctx->placed_anchors[ctx->placed_anchor_count++] = n;
}

static bool node_has_anchor_name(const LpLayoutNode *n, const char *name) {
    if (!n || !name || !*name || !n->style.anchor_props) return false;
    const LpAnchorProps *ap = n->style.anchor_props;
    for (uint8_t i = 0; i < ap->anchor_name_count && i < LP_MAX_ANCHOR_NAMES; i++) {
        if (ap->anchor_names[i] && strcmp(ap->anchor_names[i], name) == 0) return true;
    }
    return false;
}

static bool node_scopes_anchor_name(const LpLayoutNode *n, const char *name) {
    if (!n || !name || !*name || !n->style.anchor_props) return false;
    const LpAnchorProps *ap = n->style.anchor_props;
    if (ap->anchor_scope_all) return true;
    for (uint8_t i = 0; i < ap->anchor_scope_count && i < LP_MAX_ANCHOR_NAMES; i++) {
        if (ap->anchor_scopes[i] && strcmp(ap->anchor_scopes[i], name) == 0) return true;
    }
    return false;
}

static const LpLayoutNode *nearest_anchor_scope(const LpLayoutNode *n, const char *name) {
    for (const LpLayoutNode *s = n; s; s = s->parent) {
        if (node_scopes_anchor_name(s, name)) return s;
    }
    return NULL;
}

static bool is_same_or_ancestor(const LpLayoutNode *anc, const LpLayoutNode *node) {
    for (const LpLayoutNode *p = node; p; p = p->parent) {
        if (p == anc) return true;
    }
    return false;
}

static const LpLayoutNode *find_acceptable_anchor(const LayoutCtx *ctx,
                                                  const LpLayoutNode *query,
                                                  const char *name) {
    if (!ctx || !query || !name || !*name) return NULL;
    const LpLayoutNode *q_scope = nearest_anchor_scope(query, name);
    const LpLayoutNode *best = NULL;
    for (size_t i = 0; i < ctx->placed_anchor_count; i++) {
        const LpLayoutNode *a = ctx->placed_anchors[i];
        if (!a || a == query || !is_displayed(a) || !a->laid_out) continue;
        if (is_same_or_ancestor(query, a)) continue;
        if (!node_has_anchor_name(a, name)) continue;
        if (nearest_anchor_scope(a, name) != q_scope) continue;
        if (!best || a->tree_order > best->tree_order) best = a;
    }
    return best;
}

static LpPosAreaTrack resolve_pa_inline_physical(LpPosAreaTrack t, bool cb_rtl, bool self_rtl) {
    switch (t) {
        case LP_PAT_LOG_START:       return cb_rtl ? LP_PAT_END : LP_PAT_START;
        case LP_PAT_LOG_END:         return cb_rtl ? LP_PAT_START : LP_PAT_END;
        case LP_PAT_LOG_SPAN_START:  return cb_rtl ? LP_PAT_SPAN_END : LP_PAT_SPAN_START;
        case LP_PAT_LOG_SPAN_END:    return cb_rtl ? LP_PAT_SPAN_START : LP_PAT_SPAN_END;
        case LP_PAT_SELF_START:      return self_rtl ? LP_PAT_END : LP_PAT_START;
        case LP_PAT_SELF_END:        return self_rtl ? LP_PAT_START : LP_PAT_END;
        case LP_PAT_SELF_SPAN_START: return self_rtl ? LP_PAT_SPAN_END : LP_PAT_SPAN_START;
        case LP_PAT_SELF_SPAN_END:   return self_rtl ? LP_PAT_SPAN_START : LP_PAT_SPAN_END;
        default: return t;
    }
}

static LpPosAreaTrack flip_pa_track(LpPosAreaTrack t) {
    switch (t) {
        case LP_PAT_START:      return LP_PAT_END;
        case LP_PAT_END:        return LP_PAT_START;
        case LP_PAT_SPAN_START: return LP_PAT_SPAN_END;
        case LP_PAT_SPAN_END:   return LP_PAT_SPAN_START;
        default: return t;
    }
}

static void pa_track_range(LpPosAreaTrack t, float a0, float a1, float cb, float *r0, float *r1) {
    switch (t) {
        case LP_PAT_START:      *r0 = 0.0f; *r1 = a0;   break;
        case LP_PAT_CENTER:     *r0 = a0;   *r1 = a1;   break;
        case LP_PAT_END:        *r0 = a1;   *r1 = cb;   break;
        case LP_PAT_SPAN_START: *r0 = 0.0f; *r1 = a1;   break;
        case LP_PAT_SPAN_END:   *r0 = a0;   *r1 = cb;   break;
        case LP_PAT_SPAN_ALL:
        default:                *r0 = 0.0f; *r1 = cb;   break;
    }
}

static LpAlign pa_default_align(LpPosAreaTrack t) {
    switch (t) {
        case LP_PAT_START:
        case LP_PAT_SPAN_START: return LP_ALIGN_FLEX_END;
        case LP_PAT_END:
        case LP_PAT_SPAN_END:   return LP_ALIGN_FLEX_START;
        case LP_PAT_CENTER:
        case LP_PAT_SPAN_ALL:
        default:                return LP_ALIGN_ANCHOR_CENTER;
    }
}

static LpAlign flip_align_kw(LpAlign a) {
    if (a == LP_ALIGN_FLEX_START) return LP_ALIGN_FLEX_END;
    if (a == LP_ALIGN_FLEX_END) return LP_ALIGN_FLEX_START;
    return a;
}

typedef struct {
    const LayoutCtx    *ctx;
    const LpLayoutNode *query;
    const LpLayoutNode *default_anchor;
    float               origin_x;
    float               origin_y;
    bool                any_lookup_failed;
} AnchorLookupState;

static bool anchor_lookup_cb(void *vctx, const char *name,
                             float *out_x, float *out_y, float *out_w, float *out_h) {
    AnchorLookupState *st = (AnchorLookupState *)vctx;
    if (!st) return false;
    const LpLayoutNode *a = (name && *name)
        ? find_acceptable_anchor(st->ctx, st->query, name)
        : st->default_anchor;
    if (!a) {
        st->any_lookup_failed = true;
        return false;
    }
    if (out_x) *out_x = a->abs_x - st->origin_x;
    if (out_y) *out_y = a->abs_y - st->origin_y;
    if (out_w) *out_w = a->width;
    if (out_h) *out_h = a->height;
    return true;
}

static bool anchor_is_visible_in_cb(const LpStyledDocument *doc,
                                    const LpLayoutNode *anchor,
                                    const LpLayoutNode *cb) {
    if (!anchor || !anchor->style.visible) return false;
    float ax0 = anchor->abs_x;
    float ay0 = anchor->abs_y;
    float ax1 = ax0 + anchor->width;
    float ay1 = ay0 + anchor->height;
    if (ax1 <= ax0 || ay1 <= ay0) return true; /* zero-size visible anchor is still visible if unclipped */
    for (const LpLayoutNode *anc = anchor->parent; anc; anc = anc->parent) {
        LpOverflow ox = lp_layout_used_overflow_x(anc);
        LpOverflow oy = lp_layout_used_overflow_y(anc);
        float sx = 0.0f, sy = 0.0f;
        if (doc && (ox == LP_OVERFLOW_AUTO || ox == LP_OVERFLOW_SCROLL ||
                    oy == LP_OVERFLOW_AUTO || oy == LP_OVERFLOW_SCROLL)) {
            lookup_saved_scroll(doc, anc->id, &sx, &sy);
        }
        if (ox != LP_OVERFLOW_VISIBLE) {
            float cx0 = anc->abs_x + anc->style.border_left + anc->scrollbar_gutter_left + sx;
            float cx1 = anc->abs_x + anc->width - anc->style.border_right - anc->scrollbar_gutter_right + sx;
            if (ax0 < cx0) ax0 = cx0;
            if (ax1 > cx1) ax1 = cx1;
        }
        if (oy != LP_OVERFLOW_VISIBLE) {
            float cy0 = anc->abs_y + anc->style.border_top + sy;
            float cy1 = anc->abs_y + anc->height - anc->style.border_bottom - anc->scrollbar_gutter_bottom + sy;
            if (ay0 < cy0) ay0 = cy0;
            if (ay1 > cy1) ay1 = cy1;
        }
        if (ax1 <= ax0 || ay1 <= ay0) return false;
        if (anc == cb) break;
    }
    return true;
}

typedef struct {
    float x, y, w, h;
    float imcb_w, imcb_h;
    bool  overflows;
    bool  any_lookup_failed;
} AnchorCandidateResult;

static bool eval_ap_expr(const LpAnchorProps *ap, const char *expr, uint8_t slot,
                         float basis_px, float cb_w, float cb_h,
                         uint8_t tactics, bool cb_rtl, bool self_rtl,
                         AnchorLookupState *lstate, float *out_px) {
    float em  = (ap && ap->expr_em  > 0.0f) ? ap->expr_em  : 16.0f;
    float rem = (ap && ap->expr_rem > 0.0f) ? ap->expr_rem : 16.0f;
    float vw  = (ap && ap->expr_vw  > 0.0f) ? ap->expr_vw  : cb_w;
    float vh  = (ap && ap->expr_vh  > 0.0f) ? ap->expr_vh  : cb_h;
    float ch  = (ap && ap->expr_ch  > 0.0f) ? ap->expr_ch  : 8.0f;
    float rch = (ap && ap->expr_rch > 0.0f) ? ap->expr_rch : 8.0f;
    return lpcss_eval_anchor_expr(expr, slot, basis_px, cb_w, cb_h,
                                  tactics, cb_rtl, self_rtl,
                                  em, rem, vw, vh, ch, rch,
                                  anchor_lookup_cb, lstate, out_px);
}

static void eval_anchor_candidate(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c,
                                  const LpLayoutNode *cb, float cb_x, float cb_y,
                                  float cb_w, float cb_h, float cb_abs_x, float cb_abs_y,
                                  const LpLayoutNode *default_anchor,
                                  const LpPosTryOverride *ov,
                                  uint8_t tactics, bool use_fb_pa,
                                  LpPosAreaTrack fb_pa_b, LpPosAreaTrack fb_pa_i,
                                  bool commit, AnchorCandidateResult *out) {
    memset(out, 0, sizeof(*out));
    const LpComputedStyle *s = &c->style;
    const LpAnchorProps *ap = s->anchor_props;
    bool cb_rtl = cb ? cb->style.direction_rtl : false;
    bool self_rtl = s->direction_rtl;

    const LpLayoutNode *eff_default_anchor = default_anchor;
    if (ov && (ov->mask & LP_PTO_POS_ANCHOR)) {
        eff_default_anchor = (ov->position_anchor && !ov->position_anchor_none)
            ? find_acceptable_anchor(ctx, c, ov->position_anchor)
            : NULL;
    }

    LpPosAreaTrack pa_b = ap ? ap->pos_area_block : LP_PAT_NONE;
    LpPosAreaTrack pa_i = ap ? ap->pos_area_inline : LP_PAT_NONE;
    if (ov && (ov->mask & LP_PTO_POS_AREA)) {
        pa_b = ov->pos_area_block;
        pa_i = ov->pos_area_inline;
    } else if (use_fb_pa) {
        pa_b = fb_pa_b;
        pa_i = fb_pa_i;
        tactics = 0;
    }

    bool pa_active = false;
    LpPosAreaTrack eff_pa_b = LP_PAT_NONE, eff_pa_i = LP_PAT_NONE;
    float imcb_x0 = 0.0f, imcb_y0 = 0.0f, imcb_x1 = cb_w, imcb_y1 = cb_h;
    if ((pa_b != LP_PAT_NONE || pa_i != LP_PAT_NONE) && eff_default_anchor != NULL) {
        pa_active = true;
        eff_pa_b = pa_b;
        eff_pa_i = resolve_pa_inline_physical(pa_i, cb_rtl, self_rtl);
        if (!use_fb_pa && tactics != 0) {
            if (tactics & LP_TRY_FLIP_START) {
                LpPosAreaTrack tmp = eff_pa_b;
                eff_pa_b = eff_pa_i;
                eff_pa_i = tmp;
            }
            if (tactics & LP_TRY_FLIP_BLOCK) eff_pa_b = flip_pa_track(eff_pa_b);
            if (tactics & LP_TRY_FLIP_INLINE) eff_pa_i = flip_pa_track(eff_pa_i);
        }
        float ax0 = eff_default_anchor->abs_x - cb_abs_x;
        float ax1 = ax0 + eff_default_anchor->width;
        float ay0 = eff_default_anchor->abs_y - cb_abs_y;
        float ay1 = ay0 + eff_default_anchor->height;
        pa_track_range(eff_pa_i, ax0, ax1, cb_w, &imcb_x0, &imcb_x1);
        pa_track_range(eff_pa_b, ay0, ay1, cb_h, &imcb_y0, &imcb_y1);
    }
    float imcb_w = fmaxf(0.0f, imcb_x1 - imcb_x0);
    float imcb_h = fmaxf(0.0f, imcb_y1 - imcb_y0);

    /* Map inset, margin, sizing, and alignment source slots under try tactics. */
    uint8_t src_inset[4] = { LP_ANC_EXPR_TOP, LP_ANC_EXPR_RIGHT, LP_ANC_EXPR_BOTTOM, LP_ANC_EXPR_LEFT };
    uint8_t src_marg[4]  = { LP_ANC_EXPR_MARGIN_TOP, LP_ANC_EXPR_MARGIN_RIGHT,
                             LP_ANC_EXPR_MARGIN_BOTTOM, LP_ANC_EXPR_MARGIN_LEFT };
    bool swap_wh = false;
    LpAlign src_align_y = (ov && (ov->mask & LP_PTO_ALIGN_SELF)) ? ov->align_self : s->align_self;
    LpAlign src_align_x = (ov && (ov->mask & LP_PTO_JUSTIFY_SELF)) ? ov->justify_self : s->justify_self;

    if (tactics & LP_TRY_FLIP_START) {
        uint8_t tmp;
        tmp = src_inset[0]; src_inset[0] = src_inset[3]; src_inset[3] = tmp;
        tmp = src_inset[2]; src_inset[2] = src_inset[1]; src_inset[1] = tmp;
        tmp = src_marg[0];  src_marg[0]  = src_marg[3];  src_marg[3]  = tmp;
        tmp = src_marg[2];  src_marg[2]  = src_marg[1];  src_marg[1]  = tmp;
        swap_wh = !swap_wh;
        LpAlign ta = src_align_y; src_align_y = src_align_x; src_align_x = ta;
    }
    if (tactics & LP_TRY_FLIP_BLOCK) {
        uint8_t tmp;
        tmp = src_inset[0]; src_inset[0] = src_inset[2]; src_inset[2] = tmp;
        tmp = src_marg[0];  src_marg[0]  = src_marg[2];  src_marg[2]  = tmp;
        src_align_y = flip_align_kw(src_align_y);
    }
    if (tactics & LP_TRY_FLIP_INLINE) {
        uint8_t tmp;
        tmp = src_inset[3]; src_inset[3] = src_inset[1]; src_inset[1] = tmp;
        tmp = src_marg[3];  src_marg[3]  = src_marg[1];  src_marg[1]  = tmp;
        src_align_x = flip_align_kw(src_align_x);
    }

    AnchorLookupState lstate = {
        ctx, c, eff_default_anchor,
        cb_abs_x + imcb_x0, cb_abs_y + imcb_y0,
        false
    };

    const char *eff_exprs[LP_ANC_EXPR_COUNT];
    for (unsigned slot = 0; slot < LP_ANC_EXPR_COUNT; slot++) {
        if (ov && (ov->mask & (1u << slot))) {
            eff_exprs[slot] = ov->exprs[slot];
        } else {
            eff_exprs[slot] = ap ? ap->exprs[slot] : NULL;
        }
    }

    const LpCssLength inset_lens[4] = {
        (ov && (ov->mask & LP_PTO_TOP))    ? ov->lens[LP_ANC_EXPR_TOP]    : s->top,
        (ov && (ov->mask & LP_PTO_RIGHT))  ? ov->lens[LP_ANC_EXPR_RIGHT]  : s->right,
        (ov && (ov->mask & LP_PTO_BOTTOM)) ? ov->lens[LP_ANC_EXPR_BOTTOM] : s->bottom,
        (ov && (ov->mask & LP_PTO_LEFT))   ? ov->lens[LP_ANC_EXPR_LEFT]   : s->left
    };
    const LpCssLength marg_lens[4]  = {
        (ov && (ov->mask & LP_PTO_MARGIN_TOP))    ? ov->lens[LP_ANC_EXPR_MARGIN_TOP]    : s->margin_top,
        (ov && (ov->mask & LP_PTO_MARGIN_RIGHT))  ? ov->lens[LP_ANC_EXPR_MARGIN_RIGHT]  : s->margin_right,
        (ov && (ov->mask & LP_PTO_MARGIN_BOTTOM)) ? ov->lens[LP_ANC_EXPR_MARGIN_BOTTOM] : s->margin_bottom,
        (ov && (ov->mask & LP_PTO_MARGIN_LEFT))   ? ov->lens[LP_ANC_EXPR_MARGIN_LEFT]   : s->margin_left
    };

    float ins[4] = { NAN, NAN, NAN, NAN };
    for (int i = 0; i < 4; i++) {
        uint8_t sslot = src_inset[i];
        float basis = (i == 0 || i == 2) ? imcb_h : imcb_w;
        const char *expr = (ap && sslot < LP_ANC_EXPR_COUNT) ? eff_exprs[sslot] : NULL;
        if (expr) {
            float ev = 0.0f;
            if (eval_ap_expr(ap, expr, (uint8_t)i, basis, imcb_w, imcb_h,
                             tactics, cb_rtl, self_rtl, &lstate, &ev)) {
                ins[i] = ev;
            }
        } else {
            LpCssLength ll = inset_lens[sslot];
            if (!lp_len_is_auto(ll)) ins[i] = lp_len_resolve(ll, basis);
        }
    }
    float t = ins[0], rr = ins[1], b = ins[2], l = ins[3];

    /* Evaluate margins (including anchor-size() and flipped margins). */
    LpCssLength eff_mlen[4];
    float m[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
    for (int i = 0; i < 4; i++) {
        uint8_t sslot = src_marg[i];
        int midx = (int)(sslot - LP_ANC_EXPR_MARGIN_TOP);
        const char *expr = (ap && sslot < LP_ANC_EXPR_COUNT) ? eff_exprs[sslot] : NULL;
        if (expr) {
            float ev = 0.0f;
            if (eval_ap_expr(ap, expr, (uint8_t)(LP_ANC_EXPR_MARGIN_TOP + i),
                             imcb_w, imcb_w, imcb_h,
                             tactics, cb_rtl, self_rtl, &lstate, &ev)) {
                eff_mlen[i] = lp_len_px(ev);
                m[i] = ev;
            } else {
                eff_mlen[i] = lp_len_px(0.0f);
                m[i] = 0.0f;
            }
        } else {
            eff_mlen[i] = marg_lens[midx];
            m[i] = lp_len_is_auto(eff_mlen[i]) ? 0.0f : lp_len_resolve_or(eff_mlen[i], imcb_w, 0.0f);
        }
    }

    /* Evaluate sizing properties (width/height/min/max) with @position-try, anchor-size() & flip-start swap. */
    LpCssLength saved_w = c->style.width, saved_h = c->style.height;
    LpCssLength saved_minw = c->style.min_width, saved_maxw = c->style.max_width;
    LpCssLength saved_minh = c->style.min_height, saved_maxh = c->style.max_height;
    LpCssLength saved_mt = c->style.margin_top, saved_mr = c->style.margin_right;
    LpCssLength saved_mb = c->style.margin_bottom, saved_ml = c->style.margin_left;

    LpCssLength eff_w    = (ov && (ov->mask & LP_PTO_WIDTH))      ? ov->lens[LP_ANC_EXPR_WIDTH]      : saved_w;
    LpCssLength eff_h    = (ov && (ov->mask & LP_PTO_HEIGHT))     ? ov->lens[LP_ANC_EXPR_HEIGHT]     : saved_h;
    LpCssLength eff_minw = (ov && (ov->mask & LP_PTO_MIN_WIDTH))  ? ov->lens[LP_ANC_EXPR_MIN_WIDTH]  : saved_minw;
    LpCssLength eff_maxw = (ov && (ov->mask & LP_PTO_MAX_WIDTH))  ? ov->lens[LP_ANC_EXPR_MAX_WIDTH]  : saved_maxw;
    LpCssLength eff_minh = (ov && (ov->mask & LP_PTO_MIN_HEIGHT)) ? ov->lens[LP_ANC_EXPR_MIN_HEIGHT] : saved_minh;
    LpCssLength eff_maxh = (ov && (ov->mask & LP_PTO_MAX_HEIGHT)) ? ov->lens[LP_ANC_EXPR_MAX_HEIGHT] : saved_maxh;

    uint8_t sw_slot    = swap_wh ? LP_ANC_EXPR_HEIGHT     : LP_ANC_EXPR_WIDTH;
    uint8_t sh_slot    = swap_wh ? LP_ANC_EXPR_WIDTH      : LP_ANC_EXPR_HEIGHT;
    uint8_t sminw_slot = swap_wh ? LP_ANC_EXPR_MIN_HEIGHT : LP_ANC_EXPR_MIN_WIDTH;
    uint8_t smaxw_slot = swap_wh ? LP_ANC_EXPR_MAX_HEIGHT : LP_ANC_EXPR_MAX_WIDTH;
    uint8_t sminh_slot = swap_wh ? LP_ANC_EXPR_MIN_WIDTH  : LP_ANC_EXPR_MIN_HEIGHT;
    uint8_t smaxh_slot = swap_wh ? LP_ANC_EXPR_MAX_WIDTH  : LP_ANC_EXPR_MAX_HEIGHT;

    c->style.width      = swap_wh ? eff_h    : eff_w;
    c->style.height     = swap_wh ? eff_w    : eff_h;
    c->style.min_width  = swap_wh ? eff_minh : eff_minw;
    c->style.max_width  = swap_wh ? eff_maxh : eff_maxw;
    c->style.min_height = swap_wh ? eff_minw : eff_minh;
    c->style.max_height = swap_wh ? eff_maxw : eff_maxh;
    c->style.margin_top = eff_mlen[0]; c->style.margin_right = eff_mlen[1];
    c->style.margin_bottom = eff_mlen[2]; c->style.margin_left = eff_mlen[3];

    if (ap) {
        float ev = 0.0f;
        if (eff_exprs[sw_slot] &&
            eval_ap_expr(ap, eff_exprs[sw_slot], LP_ANC_EXPR_WIDTH, imcb_w, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.width = lp_len_px(fmaxf(0.0f, ev));
        if (eff_exprs[sh_slot] &&
            eval_ap_expr(ap, eff_exprs[sh_slot], LP_ANC_EXPR_HEIGHT, imcb_h, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.height = lp_len_px(fmaxf(0.0f, ev));
        if (eff_exprs[sminw_slot] &&
            eval_ap_expr(ap, eff_exprs[sminw_slot], LP_ANC_EXPR_MIN_WIDTH, imcb_w, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.min_width = lp_len_px(fmaxf(0.0f, ev));
        if (eff_exprs[smaxw_slot] &&
            eval_ap_expr(ap, eff_exprs[smaxw_slot], LP_ANC_EXPR_MAX_WIDTH, imcb_w, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.max_width = lp_len_px(fmaxf(0.0f, ev));
        if (eff_exprs[sminh_slot] &&
            eval_ap_expr(ap, eff_exprs[sminh_slot], LP_ANC_EXPR_MIN_HEIGHT, imcb_h, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.min_height = lp_len_px(fmaxf(0.0f, ev));
        if (eff_exprs[smaxh_slot] &&
            eval_ap_expr(ap, eff_exprs[smaxh_slot], LP_ANC_EXPR_MAX_HEIGHT, imcb_h, imcb_w, imcb_h,
                         tactics, cb_rtl, self_rtl, &lstate, &ev))
            c->style.max_height = lp_len_px(fmaxf(0.0f, ev));
    }

    /* Effective inset-modified containing block for sizing & alignment. */
    float avail_x0 = pa_active ? (imcb_x0 + nz(l)) : (!isnan(l) ? l : 0.0f);
    float avail_x1 = pa_active ? (imcb_x1 - nz(rr)) : (!isnan(rr) ? (cb_w - rr) : cb_w);
    float avail_y0 = pa_active ? (imcb_y0 + nz(t)) : (!isnan(t) ? t : 0.0f);
    float avail_y1 = pa_active ? (imcb_y1 - nz(b)) : (!isnan(b) ? (cb_h - b) : cb_h);
    float avail_w_span = fmaxf(0.0f, avail_x1 - avail_x0);
    float avail_h_span = fmaxf(0.0f, avail_y1 - avail_y0);

    LpAlign ax_align = (src_align_x != LP_ALIGN_AUTO && src_align_x != LP_ALIGN_NORMAL)
        ? src_align_x : (pa_active ? pa_default_align(eff_pa_i) : LP_ALIGN_NORMAL);
    LpAlign ay_align = (src_align_y != LP_ALIGN_AUTO && src_align_y != LP_ALIGN_NORMAL)
        ? src_align_y : (pa_active ? pa_default_align(eff_pa_b) : LP_ALIGN_NORMAL);

    memset(c->cache, 0, sizeof(c->cache));
    bool stretch_x = (!pa_active && !isnan(l) && !isnan(rr) &&
                      (ax_align == LP_ALIGN_NORMAL || ax_align == LP_ALIGN_STRETCH)) ||
                     (pa_active && ax_align == LP_ALIGN_STRETCH);
    float avail = fmaxf(0.0f, avail_w_span - m[1] - m[3]);
    float w = spec_width(c, imcb_w, imcb_h);
    if (!isnan(w)) {
        w = clamp_w(bc, ctx, c, w, imcb_w);
    } else {
        float kw = keyword_width_ex(bc, ctx, c, avail, imcb_w, !stretch_x);
        if (!isnan(kw)) {
            w = clamp_w(bc, ctx, c, kw, imcb_w);
        } else if (stretch_x) {
            w = clamp_w(bc, ctx, c, avail, imcb_w);
        } else {
            w = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), imcb_w);
        }
    }

    float forced_h = NAN;
    bool stretch_y = (!pa_active && !isnan(t) && !isnan(b) &&
                      (ay_align == LP_ALIGN_NORMAL || ay_align == LP_ALIGN_STRETCH)) ||
                     (pa_active && ay_align == LP_ALIGN_STRETCH);
    if (isnan(spec_height(c, w, imcb_w, imcb_h)) && stretch_y) {
        float av_h = fmaxf(0.0f, avail_h_span - m[0] - m[2]);
        if (c->style.height.kind == LP_LEN_AUTO) {
            forced_h = clamp_h(c, av_h, imcb_w, imcb_h);
        } else if (lp_len_is_calc_size(c->style.height)) {
            LpCalcSizeBasis hb = lp_len_calc_size_basis(c->style.height);
            if (hb == LP_CS_BASIS_AUTO || hb == LP_CS_BASIS_STRETCH) {
                float cv = resolve_calc_size_height(c, c->style.height, av_h, imcb_w, imcb_h);
                if (!isnan(cv)) forced_h = clamp_h(c, cv, imcb_w, imcb_h);
            }
        }
    }
    float h = layout_at(bc, ctx, c, w, forced_h, imcb_w, imcb_h, commit);

    /* Restore style fields immediately after layout measurement/commit. */
    c->style.width = saved_w; c->style.height = saved_h;
    c->style.min_width = saved_minw; c->style.max_width = saved_maxw;
    c->style.min_height = saved_minh; c->style.max_height = saved_maxh;
    c->style.margin_top = saved_mt; c->style.margin_right = saved_mr;
    c->style.margin_bottom = saved_mb; c->style.margin_left = saved_ml;
    LP_BC_CHECK_VOID(bc);

    LpLayoutNode *p = c->parent;
    float static_x = (p ? p->abs_x + p->pad_left : 0.0f) - (cb ? cb->abs_x : 0.0f) - cb_x;
    float static_y = (p ? p->abs_y + p->pad_top : 0.0f) - (cb ? cb->abs_y : 0.0f) - cb_y;

    float ml = m[3], mr = m[1];
    bool al = lp_len_is_auto(eff_mlen[3]), ar = lp_len_is_auto(eff_mlen[1]);
    bool has_auto_x = (al || ar) && (pa_active || (!isnan(l) && !isnan(rr)));
    if (has_auto_x) {
        float rem_x = avail_w_span - w - ml - mr;
        if (al && ar) {
            float half = (pa_active ? fmaxf(0.0f, rem_x) : rem_x) * 0.5f;
            ml += half; mr += half;
        } else if (al) {
            ml += (pa_active ? fmaxf(0.0f, rem_x) : rem_x);
        } else if (ar) {
            mr += (pa_active ? fmaxf(0.0f, rem_x) : rem_x);
        }
    }

    float mt = m[0], mb = m[2];
    bool at = lp_len_is_auto(eff_mlen[0]), ab = lp_len_is_auto(eff_mlen[2]);
    bool has_auto_y = (at || ab) && (pa_active || (!isnan(t) && !isnan(b)));
    if (has_auto_y) {
        float rem_y = avail_h_span - h - mt - mb;
        if (at && ab) {
            float half = (pa_active ? fmaxf(0.0f, rem_y) : rem_y) * 0.5f;
            mt += half; mb += half;
        } else if (at) {
            mt += (pa_active ? fmaxf(0.0f, rem_y) : rem_y);
        } else if (ab) {
            mb += (pa_active ? fmaxf(0.0f, rem_y) : rem_y);
        }
    }

    float x = 0.0f;
    if (!pa_active && isnan(l) && isnan(rr) && ax_align != LP_ALIGN_ANCHOR_CENTER) {
        x = static_x + ml;
    } else if (!has_auto_x && ax_align == LP_ALIGN_ANCHOR_CENTER && eff_default_anchor != NULL) {
        float box_x0 = avail_x0 + ml;
        float box_x1 = avail_x1 - mr;
        float ac_x = (eff_default_anchor->abs_x - cb_abs_x) + eff_default_anchor->width * 0.5f;
        float cx = ac_x - w * 0.5f;
        if (w <= box_x1 - box_x0) cx = fmaxf(box_x0, fminf(box_x1 - w, cx));
        x = cx;
    } else if (!has_auto_x && (pa_active || (!isnan(l) && !isnan(rr))) && ax_align == LP_ALIGN_CENTER) {
        float box_x0 = avail_x0 + ml;
        float box_x1 = avail_x1 - mr;
        x = box_x0 + ((box_x1 - box_x0) - w) * 0.5f;
    } else if (!has_auto_x && (pa_active || (!isnan(l) && !isnan(rr))) && ax_align == LP_ALIGN_FLEX_END) {
        x = (avail_x1 - mr) - w;
    } else if (!pa_active && isnan(l) && !isnan(rr)) {
        x = cb_w - rr - mr - w;
    } else {
        x = avail_x0 + ml;
    }

    float y = 0.0f;
    if (!pa_active && isnan(t) && isnan(b) && ay_align != LP_ALIGN_ANCHOR_CENTER) {
        y = static_y + mt;
    } else if (!has_auto_y && ay_align == LP_ALIGN_ANCHOR_CENTER && eff_default_anchor != NULL) {
        float box_y0 = avail_y0 + mt;
        float box_y1 = avail_y1 - mb;
        float ac_y = (eff_default_anchor->abs_y - cb_abs_y) + eff_default_anchor->height * 0.5f;
        float cy = ac_y - h * 0.5f;
        if (h <= box_y1 - box_y0) cy = fmaxf(box_y0, fminf(box_y1 - h, cy));
        y = cy;
    } else if (!has_auto_y && (pa_active || (!isnan(t) && !isnan(b))) && ay_align == LP_ALIGN_CENTER) {
        float box_y0 = avail_y0 + mt;
        float box_y1 = avail_y1 - mb;
        y = box_y0 + ((box_y1 - box_y0) - h) * 0.5f;
    } else if (!has_auto_y && (pa_active || (!isnan(t) && !isnan(b))) && ay_align == LP_ALIGN_FLEX_END) {
        y = (avail_y1 - mb) - h;
    } else if (!pa_active && isnan(t) && !isnan(b)) {
        y = cb_h - b - mb - h;
    } else {
        y = avail_y0 + mt;
    }

    float mb_x0 = x - m[3], mb_x1 = x + w + m[1];
    float mb_y0 = y - m[0], mb_y1 = y + h + m[2];
    /* CSS Anchor Positioning §5.3: overflow is tested against the box's
     * inset-modified containing block (IMCB), not the unmodified containing block. */
    bool overflows = (mb_x0 < avail_x0 - 0.01f) || (mb_y0 < avail_y0 - 0.01f) ||
                     (mb_x1 > avail_x1 + 0.01f) || (mb_y1 > avail_y1 + 0.01f);

    out->x = x;
    out->y = y;
    out->w = w;
    out->h = h;
    out->imcb_w = avail_w_span;
    out->imcb_h = avail_h_span;
    out->overflows = overflows;
    out->any_lookup_failed = lstate.any_lookup_failed;
}

/* ---- Positioning, Scroll Extents & Z-Order --------------------------------------------------- */

static bool lp_style_has_offset_cb(const LpComputedStyle *s) {
    if (!s || !s->motion_path) return false;
    return s->motion_path->path_kind != LP_OFFSET_PATH_NONE ||
           s->motion_path->position_kind != LP_OFFSET_POS_NORMAL;
}

static void place_out_of_flow(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *c, bool *out_strongly_hidden) {
    if (out_strongly_hidden) *out_strongly_hidden = false;
    const LpComputedStyle *s = &c->style;
    bool fixed = (s->position == LP_POS_FIXED);
    LpLayoutNode *cb = NULL;
    if (fixed) {
        if (!c->is_backdrop && !c->is_top_layer) {
            LpLayoutNode *p = c->parent;
            while (p) {
                if (p->parent != NULL &&
                    ((p->style.will_change_flags & LP_WILL_CHANGE_FIXED_CB) != 0 ||
                     (lp_style_effective_contain(&p->style) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0 ||
                     lp_style_has_offset_cb(&p->style))) {
                    cb = p;
                    fixed = false;
                    break;
                }
                p = p->parent;
            }
        }
    } else {
        LpLayoutNode *p = c->parent;
        while (p) {
            if (p->parent == NULL || is_positioned(&p->style) ||
                (p->style.will_change_flags & LP_WILL_CHANGE_FIXED_CB) != 0 ||
                (lp_style_effective_contain(&p->style) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0 ||
                lp_style_has_offset_cb(&p->style)) {
                cb = p;
                break;
            }
            p = p->parent;
        }
    }
    float cb_x = cb ? (cb->style.border_left + cb->scrollbar_gutter_left) : 0.0f;
    float cb_y = cb ? cb->style.border_top : 0.0f;
    float cb_w = cb ? fmaxf(0.0f, cb->width - cb->style.border_left - cb->style.border_right - cb->scrollbar_gutter_left - cb->scrollbar_gutter_right) : ctx->vw;
    float cb_h = cb ? fmaxf(0.0f, cb->height - cb->style.border_top - cb->style.border_bottom - cb->scrollbar_gutter_bottom) : ctx->vh;
    if (cb && cb->parent == NULL) {
        cb_w = ctx->vw;
        cb_h = ctx->vh;
    }

    const LpAnchorProps *ap = s->anchor_props;
    bool has_anchor_expr = false;
    if (ap) {
        for (unsigned i = 0; i < LP_ANC_EXPR_COUNT; i++) {
            if (ap->exprs[i]) { has_anchor_expr = true; break; }
        }
    }
    bool is_anchored = has_anchor_expr ||
        (ap && (ap->pos_area_block != LP_PAT_NONE || ap->pos_area_inline != LP_PAT_NONE)) ||
        s->align_self == LP_ALIGN_ANCHOR_CENTER ||
        s->justify_self == LP_ALIGN_ANCHOR_CENTER;
    bool use_anchor_layout =
        is_anchored ||
        (ap && (ap->try_fallback_count > 0 || ap->pos_visibility != LP_POS_VIS_ALWAYS ||
                ap->position_anchor != NULL));

    if (use_anchor_layout) {
        float cb_abs_x = (cb ? cb->abs_x : 0.0f) + cb_x;
        float cb_abs_y = (cb ? cb->abs_y : 0.0f) + cb_y;
        bool has_default_spec = (ap && ap->position_anchor && !ap->position_anchor_none);
        const LpLayoutNode *default_anchor = has_default_spec
            ? find_acceptable_anchor(ctx, c, ap->position_anchor)
            : NULL;

        uint8_t fb_count = ap ? ap->try_fallback_count : 0;
        if (fb_count > LP_MAX_POS_TRY_FALLBACKS) fb_count = LP_MAX_POS_TRY_FALLBACKS;
        size_t total_cands = 1 + (size_t)fb_count;

        AnchorCandidateResult results[LP_MAX_POS_TRY_FALLBACKS + 1];
        bool valid_cand[LP_MAX_POS_TRY_FALLBACKS + 1];
        size_t order[LP_MAX_POS_TRY_FALLBACKS + 1];
        for (size_t k = 0; k < total_cands; k++) {
            order[k] = k;
            valid_cand[k] = true;
        }

        LpPosTryOrder try_order = ap ? ap->pos_try_order : LP_TRY_ORDER_NORMAL;
        if (total_cands == 1) {
            eval_anchor_candidate(bc, ctx, c, cb, cb_x, cb_y, cb_w, cb_h, cb_abs_x, cb_abs_y,
                                  default_anchor, NULL, 0, false, LP_PAT_NONE, LP_PAT_NONE, true, &results[0]);
            LP_BC_CHECK_VOID(bc);
            size_t win = 0;
            c->x = cb_x + results[win].x;
            c->y = cb_y + results[win].y;
            c->in_fixed_layer = fixed;
            c->host_parent = cb;

            uint8_t pvis = ap ? ap->pos_visibility : LP_POS_VIS_ALWAYS;
            bool hidden = false;
            if ((pvis & LP_POS_VIS_ANCHORS_VALID) != 0 &&
                ((has_default_spec && !default_anchor) || results[win].any_lookup_failed)) {
                hidden = true;
            }
            if (!hidden && is_anchored && (pvis & LP_POS_VIS_ANCHORS_VISIBLE) != 0 && default_anchor != NULL) {
                if (!anchor_is_visible_in_cb(ctx->doc, default_anchor, cb)) hidden = true;
            }
            if (!hidden && (pvis & LP_POS_VIS_NO_OVERFLOW) != 0 && results[win].overflows) {
                hidden = true;
            }
            if (out_strongly_hidden) *out_strongly_hidden = hidden;
            return;
        }

        /* Evaluate all valid candidates (non-committing first) so position-try-order can sort by IMCB size. */
        for (size_t k = 0; k < total_cands; k++) {
            if (k > 0 && ap->try_fallbacks[k - 1].missing_rule) {
                memset(&results[k], 0, sizeof(results[k]));
                results[k].overflows = true;
                results[k].imcb_w = -1.0f;
                results[k].imcb_h = -1.0f;
                valid_cand[k] = false;
                continue;
            }
            const LpPosTryOverride *ov = (k == 0) ? NULL : ap->try_fallbacks[k - 1].override;
            uint8_t tac = (k == 0) ? 0 : ap->try_fallbacks[k - 1].tactics;
            bool has_pa = (k == 0) ? false : ap->try_fallbacks[k - 1].has_pos_area;
            LpPosAreaTrack pb = has_pa ? ap->try_fallbacks[k - 1].pa_block : LP_PAT_NONE;
            LpPosAreaTrack pi = has_pa ? ap->try_fallbacks[k - 1].pa_inline : LP_PAT_NONE;
            eval_anchor_candidate(bc, ctx, c, cb, cb_x, cb_y, cb_w, cb_h, cb_abs_x, cb_abs_y,
                                  default_anchor, ov, tac, has_pa, pb, pi, false, &results[k]);
            LP_BC_CHECK_VOID(bc);
        }

        if (try_order != LP_TRY_ORDER_NORMAL) {
            bool vert_cb = cb ? lp_wm_is_vertical(cb->style.writing_mode) : false;
            bool by_w = (try_order == LP_TRY_ORDER_MOST_WIDTH) ||
                        (try_order == LP_TRY_ORDER_MOST_INLINE_SIZE && !vert_cb) ||
                        (try_order == LP_TRY_ORDER_MOST_BLOCK_SIZE && vert_cb);
            /* Stable insertion sort descending by IMCB extent (invalid fallbacks sink to end). */
            for (size_t i = 1; i < total_cands; i++) {
                size_t key = order[i];
                float kv = valid_cand[key] ? (by_w ? results[key].imcb_w : results[key].imcb_h) : -1.0f;
                size_t j = i;
                while (j > 0) {
                    size_t prev = order[j - 1];
                    float pv = valid_cand[prev] ? (by_w ? results[prev].imcb_w : results[prev].imcb_h) : -1.0f;
                    if (pv >= kv - 0.01f) break;
                    order[j] = prev;
                    j--;
                }
                order[j] = key;
            }
        }

        size_t win = 0; /* Revert to base candidate if all valid candidates overflow. */
        for (size_t i = 0; i < total_cands; i++) {
            size_t idx = order[i];
            if (!valid_cand[idx]) continue;
            if (!results[idx].overflows) {
                win = idx;
                break;
            }
        }

        /* Commit layout for the winning candidate. */
        const LpPosTryOverride *wov = (win == 0) ? NULL : ap->try_fallbacks[win - 1].override;
        uint8_t wtac = (win == 0) ? 0 : ap->try_fallbacks[win - 1].tactics;
        bool whas_pa = (win == 0) ? false : ap->try_fallbacks[win - 1].has_pos_area;
        LpPosAreaTrack wpb = whas_pa ? ap->try_fallbacks[win - 1].pa_block : LP_PAT_NONE;
        LpPosAreaTrack wpi = whas_pa ? ap->try_fallbacks[win - 1].pa_inline : LP_PAT_NONE;
        eval_anchor_candidate(bc, ctx, c, cb, cb_x, cb_y, cb_w, cb_h, cb_abs_x, cb_abs_y,
                              default_anchor, wov, wtac, whas_pa, wpb, wpi, true, &results[win]);
        LP_BC_CHECK_VOID(bc);

        c->x = cb_x + results[win].x;
        c->y = cb_y + results[win].y;
        c->in_fixed_layer = fixed;
        c->host_parent = cb;

        bool win_has_default_spec = has_default_spec;
        const LpLayoutNode *win_default_anchor = default_anchor;
        if (wov && (wov->mask & LP_PTO_POS_ANCHOR)) {
            win_has_default_spec = (wov->position_anchor && !wov->position_anchor_none);
            win_default_anchor = win_has_default_spec
                ? find_acceptable_anchor(ctx, c, wov->position_anchor)
                : NULL;
        }
        bool win_is_anchored = is_anchored || whas_pa;
        if (wov) {
            if ((wov->mask & LP_PTO_POS_AREA) &&
                (wov->pos_area_block != LP_PAT_NONE || wov->pos_area_inline != LP_PAT_NONE)) {
                win_is_anchored = true;
            }
            if (((wov->mask & LP_PTO_ALIGN_SELF) && wov->align_self == LP_ALIGN_ANCHOR_CENTER) ||
                ((wov->mask & LP_PTO_JUSTIFY_SELF) && wov->justify_self == LP_ALIGN_ANCHOR_CENTER)) {
                win_is_anchored = true;
            }
            for (unsigned slot = 0; slot < LP_ANC_EXPR_COUNT && !win_is_anchored; slot++) {
                if ((wov->mask & (1u << slot)) && wov->exprs[slot]) win_is_anchored = true;
            }
        }

        uint8_t pvis = ap ? ap->pos_visibility : LP_POS_VIS_ALWAYS;
        bool hidden = false;
        if ((pvis & LP_POS_VIS_ANCHORS_VALID) != 0 &&
            ((win_has_default_spec && !win_default_anchor) || results[win].any_lookup_failed)) {
            hidden = true;
        }
        if (!hidden && win_is_anchored && (pvis & LP_POS_VIS_ANCHORS_VISIBLE) != 0 && win_default_anchor != NULL) {
            if (!anchor_is_visible_in_cb(ctx->doc, win_default_anchor, cb)) hidden = true;
        }
        if (!hidden && (pvis & LP_POS_VIS_NO_OVERFLOW) != 0 && results[win].overflows) {
            hidden = true;
        }
        if (out_strongly_hidden) *out_strongly_hidden = hidden;
        return;
    }

    float l = lp_len_is_auto(s->left) ? NAN : lp_len_resolve(s->left, cb_w);
    float rr = lp_len_is_auto(s->right) ? NAN : lp_len_resolve(s->right, cb_w);
    float t = lp_len_is_auto(s->top) ? NAN : lp_len_resolve(s->top, cb_h);
    float b = lp_len_is_auto(s->bottom) ? NAN : lp_len_resolve(s->bottom, cb_h);
    float m[4];
    get_margins(c, cb_w, m);

    bool stretch_x = (!isnan(l) && !isnan(rr));
    float avail = stretch_x ? fmaxf(0.0f, cb_w - l - rr - m[1] - m[3])
                            : fmaxf(0.0f, cb_w - nz(l) - nz(rr) - m[1] - m[3]);
    float w = spec_width(c, cb_w, cb_h);
    if (!isnan(w)) {
        w = clamp_w(bc, ctx, c, w, cb_w);
    } else {
        float kw = keyword_width_ex(bc, ctx, c, avail, cb_w, !stretch_x);
        if (!isnan(kw)) {
            w = clamp_w(bc, ctx, c, kw, cb_w);
        } else if (stretch_x) {
            w = clamp_w(bc, ctx, c, avail, cb_w);
        } else {
            w = clamp_w(bc, ctx, c, fit_content(bc, ctx, c, avail), cb_w);
        }
    }
    LP_BC_CHECK_VOID(bc);

    float forced_h = NAN;
    if (isnan(spec_height(c, w, cb_w, cb_h)) && !isnan(t) && !isnan(b)) {
        float av_h = fmaxf(0.0f, cb_h - t - b - m[0] - m[2]);
        if (s->height.kind == LP_LEN_AUTO) {
            forced_h = clamp_h(c, av_h, cb_w, cb_h);
        } else if (lp_len_is_calc_size(s->height)) {
            LpCalcSizeBasis hb = lp_len_calc_size_basis(s->height);
            if (hb == LP_CS_BASIS_AUTO || hb == LP_CS_BASIS_STRETCH) {
                float cv = resolve_calc_size_height(c, s->height, av_h, cb_w, cb_h);
                if (!isnan(cv)) forced_h = clamp_h(c, cv, cb_w, cb_h);
            }
        }
    }
    float h = layout_at(bc, ctx, c, w, forced_h, cb_w, cb_h, true);
    LP_BC_CHECK_VOID(bc);

    LpLayoutNode *p = c->parent;
    float static_x = (p ? p->abs_x + p->pad_left : 0.0f) - (cb ? cb->abs_x : 0.0f) - cb_x;
    float static_y = (p ? p->abs_y + p->pad_top : 0.0f) - (cb ? cb->abs_y : 0.0f) - cb_y;

    float ml = m[3];
    if (!isnan(l) && !isnan(rr)) {
        bool al = lp_len_is_auto(s->margin_left);
        bool ar = lp_len_is_auto(s->margin_right);
        float rem_x = cb_w - l - rr - w - m[1] - m[3];
        if (al && ar) ml = m[3] + rem_x * 0.5f;
        else if (al) ml = m[3] + rem_x;
    }
    float mt = m[0];
    if (!isnan(t) && !isnan(b)) {
        bool at = lp_len_is_auto(s->margin_top);
        bool ab = lp_len_is_auto(s->margin_bottom);
        float rem_y = cb_h - t - b - h - m[0] - m[2];
        if (at && ab) mt = m[0] + rem_y * 0.5f;
        else if (at) mt = m[0] + rem_y;
    }

    float x = !isnan(l) ? (l + ml) : (!isnan(rr) ? (cb_w - rr - m[1] - w) : (static_x + m[3]));
    float y = !isnan(t) ? (t + mt) : (!isnan(b) ? (cb_h - b - m[2] - h) : (static_y + m[0]));
    c->x = cb_x + x;
    c->y = cb_y + y;
    c->in_fixed_layer = fixed;
    c->host_parent = cb;
}

static void compute_extents(LpStyledDocument *doc, LpLayoutNode *n) {
    const LpComputedStyle *s = &n->style;
    n->scroll_x = lp_layout_used_overflow_x(n)!=LP_OVERFLOW_VISIBLE&&lp_layout_used_overflow_x(n)!=LP_OVERFLOW_CLIP;
    n->scroll_y = lp_layout_used_overflow_y(n)!=LP_OVERFLOW_VISIBLE&&lp_layout_used_overflow_y(n)!=LP_OVERFLOW_CLIP;
    float bl = s->border_left + n->scrollbar_gutter_left;
    float bt = s->border_top;
    float client_w = fmaxf(0.0f, n->width - bl - s->border_right - n->scrollbar_gutter_right);
    float client_h = fmaxf(0.0f, n->height - bt - s->border_bottom - n->scrollbar_gutter_bottom);
    float right = 0.0f, bottom = 0.0f;
    float min_left = 0.0f, min_top = 0.0f;
    bool neg_x = scroll_origin_neg_x(s);
    bool neg_y = scroll_origin_neg_y(s);
    for (size_t i = 0; i < n->host_child_count; i++) {
        LpLayoutNode *c = n->host_children[i];
        if (c->list_marker_outside || c->is_table_overlay) continue;
        float m[4];
        get_margins(c, client_w, m);
        float cr = c->x - bl + c->width + ((n->scroll_x||is_flex(s)||is_grid(s))?fmaxf(0.0f,m[1]):0.0f);
        float cb = c->y - bt + c->height + ((n->scroll_y||is_flex(s)||is_grid(s))?fmaxf(0.0f,m[2]):0.0f);
        float cl = c->x - bl - ((n->scroll_x||is_flex(s)||is_grid(s))?fmaxf(0.0f,m[3]):0.0f);
        float ct = c->y - bt - ((n->scroll_y||is_flex(s)||is_grid(s))?fmaxf(0.0f,m[0]):0.0f);
        /* Visible overflow remains reachable through intermediate boxes;
         * hidden/clip/scroll/auto trap it at that descendant. Fixed boxes
         * are already excluded from this host-child hierarchy. */
        if(lp_layout_used_overflow_x(c)==LP_OVERFLOW_VISIBLE)
            cr=fmaxf(cr,c->x-bl+c->style.border_left+c->scroll_width);
        if(lp_layout_used_overflow_y(c)==LP_OVERFLOW_VISIBLE)
            cb=fmaxf(cb,c->y-bt+c->style.border_top+c->scroll_height);
        if (cr > right) right = cr;
        if (cb > bottom) bottom = cb;
        if (cl < min_left) min_left = cl;
        if (ct < min_top) min_top = ct;
    }
    float pad[4];
    get_padding(n, client_w, pad);
    float sw_pos = fmaxf(client_w, right + pad[1]);
    if (neg_x && min_left < 0.0f) {
        sw_pos = fmaxf(sw_pos, client_w - min_left + pad[3]);
    }
    float sh_pos = fmaxf((client_w == 0.0f && client_h == 0.0f) ? 0.0f : client_h, bottom + pad[2]);
    if (neg_y && min_top < 0.0f) {
        sh_pos = fmaxf(sh_pos, client_h - min_top + pad[0]);
    }
    n->scroll_width = sw_pos;
    n->scroll_height = sh_pos;

    float sx = 0.0f, sy = 0.0f;
    lookup_saved_scroll(doc, n->id, &sx, &sy);
    float max_x = fmaxf(0.0f, n->scroll_width - client_w);
    float max_y = fmaxf(0.0f, n->scroll_height - client_h);
    if (n->scroll_x) {
        n->scroll_offset_x = neg_x ? fmaxf(-max_x, fminf(0.0f, sx)) : fmaxf(0.0f, fminf(max_x, sx));
    } else {
        n->scroll_offset_x = 0.0f;
    }
    if (n->scroll_y) {
        n->scroll_offset_y = neg_y ? fmaxf(-max_y, fminf(0.0f, sy)) : fmaxf(0.0f, fminf(max_y, sy));
    } else {
        n->scroll_offset_y = 0.0f;
    }
    if ((n->scroll_x || n->scroll_y) && s->scroll_snap_axis != LP_SCROLL_SNAP_NONE) {
        float snap_x = n->scroll_offset_x, snap_y = n->scroll_offset_y;
        if (lp_scroll_snap_resolve(n, n->scroll_offset_x, n->scroll_offset_y,
                                   n->scroll_offset_x, n->scroll_offset_y,
                                   &snap_x, &snap_y)) {
            n->scroll_offset_x = snap_x;
            n->scroll_offset_y = snap_y;
        }
    }
}

static void apply_node_scroll_offset(const LpStyledDocument *doc, LpLayoutNode *n) {
    const LpComputedStyle *s = &n->style;
    float bl = s->border_left + n->scrollbar_gutter_left;
    float bt = s->border_top;
    float client_w = fmaxf(0.0f, n->width - bl - s->border_right - n->scrollbar_gutter_right);
    float client_h = fmaxf(0.0f, n->height - bt - s->border_bottom - n->scrollbar_gutter_bottom);
    bool neg_x = scroll_origin_neg_x(s);
    bool neg_y = scroll_origin_neg_y(s);
    float sx = 0.0f, sy = 0.0f;
    lookup_saved_scroll(doc, n->id, &sx, &sy);
    float max_x = fmaxf(0.0f, n->scroll_width - client_w);
    float max_y = fmaxf(0.0f, n->scroll_height - client_h);
    if (n->scroll_x) {
        n->scroll_offset_x = neg_x ? fmaxf(-max_x, fminf(0.0f, sx)) : fmaxf(0.0f, fminf(max_x, sx));
    } else {
        n->scroll_offset_x = 0.0f;
    }
    if (n->scroll_y) {
        n->scroll_offset_y = neg_y ? fmaxf(-max_y, fminf(0.0f, sy)) : fmaxf(0.0f, fminf(max_y, sy));
    } else {
        n->scroll_offset_y = 0.0f;
    }
    if ((n->scroll_x || n->scroll_y) && s->scroll_snap_axis != LP_SCROLL_SNAP_NONE) {
        float snap_x = n->scroll_offset_x, snap_y = n->scroll_offset_y;
        if (lp_scroll_snap_resolve(n, n->scroll_offset_x, n->scroll_offset_y,
                                   n->scroll_offset_x, n->scroll_offset_y,
                                   &snap_x, &snap_y)) {
            n->scroll_offset_x = snap_x;
            n->scroll_offset_y = snap_y;
        }
    }
}

LpNativeStatus lp_styled_doc_update_scrolls_inplace(LpStyledDocument *doc,
                                                    const LpScrollState *scrolls,
                                                    size_t scroll_count,
                                                    LpLayoutNode *const *scroll_nodes,
                                                    size_t scroll_node_count,
                                                    LpLayoutNode *const *sticky_nodes,
                                                    size_t sticky_node_count,
                                                    bool use_node_lists) {
    if (!doc || (scroll_count && !scrolls) || scroll_count > SIZE_MAX / sizeof(*scrolls)) {
        return LP_NATIVE_INVALID_INPUT;
    }
    for (size_t i = 0; i < scroll_count; i++) {
        if (!isfinite(scrolls[i].scroll_x) || !isfinite(scrolls[i].scroll_y)) {
            return LP_NATIVE_INVALID_INPUT;
        }
    }
    if (scroll_count == 0) {
        free(doc->scrolls);
        doc->scrolls = NULL;
        doc->scroll_count = 0;
        doc->scroll_cap = 0;
    } else {
        if (scroll_count > doc->scroll_cap) {
            LpScrollState *buf = (LpScrollState *)malloc(scroll_count * sizeof(*buf));
            if (!buf) return LP_NATIVE_RESOURCE_FAILURE;
            free(doc->scrolls);
            doc->scrolls = buf;
            doc->scroll_cap = scroll_count;
        }
        memcpy(doc->scrolls, scrolls, scroll_count * sizeof(*scrolls));
        doc->scroll_count = scroll_count;
    }
    if (use_node_lists) {
        for (size_t i = 0; i < scroll_node_count; i++) {
            apply_node_scroll_offset(doc, scroll_nodes[i]);
        }
        for (size_t i = 0; i < sticky_node_count; i++) {
            LpLayoutNode *n = sticky_nodes[i];
            float dx = 0.0f, dy = 0.0f;
            lp_styled_doc_sticky_offset(n, &dx, &dy);
            if (!isfinite(dx) || !isfinite(dy)) return LP_NATIVE_INVALID_METRICS;
            n->paint_facts.sticky_dx = dx;
            n->paint_facts.sticky_dy = dy;
        }
    } else {
        for (size_t i = 0; i < doc->node_count; i++) {
            LpLayoutNode *n = doc->all_nodes[i];
            if (n->scroll_x || n->scroll_y) apply_node_scroll_offset(doc, n);
        }
        for (size_t i = 0; i < doc->node_count; i++) {
            LpLayoutNode *n = doc->all_nodes[i];
            if (n->style.position == LP_POS_STICKY) {
                float dx = 0.0f, dy = 0.0f;
                lp_styled_doc_sticky_offset(n, &dx, &dy);
                if (!isfinite(dx) || !isfinite(dy)) return LP_NATIVE_INVALID_METRICS;
                n->paint_facts.sticky_dx = dx;
                n->paint_facts.sticky_dy = dy;
            }
        }
    }
    return LP_NATIVE_READY;
}

static void position_pass_inflow(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    for (size_t i = 0; i < n->child_count; i++) {
        LpLayoutNode *c = n->children[i];
        if (!is_displayed(c) || c->svg_shape) continue;
        const LpComputedStyle *s = &c->style;
        if (is_out_of_flow(s)) continue;
        c->host_parent = n;
        if (s->position == LP_POS_RELATIVE) {
            LpLayoutNode *cb = c->host_parent;
            float cb_w = cb ? (cb->width - cb->style.border_left - cb->style.border_right) : ctx->vw;
            float cb_h = cb ? (cb->height - cb->style.border_top - cb->style.border_bottom) : ctx->vh;
            float l = lp_len_is_auto(s->left) ? NAN : lp_len_resolve(s->left, cb_w);
            float rr = lp_len_is_auto(s->right) ? NAN : lp_len_resolve(s->right, cb_w);
            float t = lp_len_is_auto(s->top) ? NAN : lp_len_resolve(s->top, cb_h);
            float b = lp_len_is_auto(s->bottom) ? NAN : lp_len_resolve(s->bottom, cb_h);
            c->x += !isnan(l) ? l : (!isnan(rr) ? -rr : 0.0f);
            c->y += !isnan(t) ? t : (!isnan(b) ? -b : 0.0f);
        }
        c->abs_x = n->abs_x + c->x;
        c->abs_y = n->abs_y + c->y;
        if (s->anchor_props && s->anchor_props->anchor_name_count > 0) {
            register_placed_anchor(bc, ctx, c);
            LP_BC_CHECK_VOID(bc);
        }
        position_pass_inflow(bc, ctx, c);
        LP_BC_CHECK_VOID(bc);
    }
}

static void position_pass(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n, bool inside_oof) {
    for (size_t i = 0; i < n->child_count; i++) {
        LpLayoutNode *c = n->children[i];
        if (!is_displayed(c) || c->svg_shape) continue; /* svg shapes are painted by their container */
        const LpComputedStyle *s = &c->style;
        bool c_oof = is_out_of_flow(s);
        bool c_hidden = false;
        if (c_oof) {
            place_out_of_flow(bc, ctx, c, &c_hidden);
            LP_BC_CHECK_VOID(bc);
        } else {
            c->host_parent = n;
        }
        if (s->position == LP_POS_RELATIVE && (!ctx->doc_has_anchors || inside_oof)) {
            LpLayoutNode *cb = c->host_parent;
            float cb_w = cb ? (cb->width - cb->style.border_left - cb->style.border_right) : ctx->vw;
            float cb_h = cb ? (cb->height - cb->style.border_top - cb->style.border_bottom) : ctx->vh;
            float l = lp_len_is_auto(s->left) ? NAN : lp_len_resolve(s->left, cb_w);
            float rr = lp_len_is_auto(s->right) ? NAN : lp_len_resolve(s->right, cb_w);
            float t = lp_len_is_auto(s->top) ? NAN : lp_len_resolve(s->top, cb_h);
            float b = lp_len_is_auto(s->bottom) ? NAN : lp_len_resolve(s->bottom, cb_h);
            c->x += !isnan(l) ? l : (!isnan(rr) ? -rr : 0.0f);
            c->y += !isnan(t) ? t : (!isnan(b) ? -b : 0.0f);
        }
        if (c_hidden) {
            c->abs_x = c->in_fixed_layer ? c->x : (c->host_parent ? (c->host_parent->abs_x + c->x) : c->x);
            c->abs_y = c->in_fixed_layer ? c->y : (c->host_parent ? (c->host_parent->abs_y + c->y) : c->y);
            continue;
        }
        if (c->is_top_layer && !c->in_fixed_layer) {
            c->abs_x = c->host_parent ? (c->host_parent->abs_x + c->x) : c->x;
            c->abs_y = c->host_parent ? (c->host_parent->abs_y + c->y) : c->y;
            c->x = c->abs_x;
            c->y = c->abs_y;
            c->in_fixed_layer = true;
            c->host_parent = NULL;
            add_fixed_node(bc, ctx->doc, c);
            LP_BC_CHECK_VOID(bc);
        } else if (c->in_fixed_layer) {
            c->abs_x = c->x;
            c->abs_y = c->y;
            add_fixed_node(bc, ctx->doc, c);
            LP_BC_CHECK_VOID(bc);
        } else if (c->host_parent) {
            c->abs_x = c->host_parent->abs_x + c->x;
            c->abs_y = c->host_parent->abs_y + c->y;
            add_host_child(bc, c->host_parent, c);
            LP_BC_CHECK_VOID(bc);
        }
        if (ctx->doc_has_anchors && (c_oof || inside_oof) &&
            s->anchor_props && s->anchor_props->anchor_name_count > 0) {
            register_placed_anchor(bc, ctx, c);
            LP_BC_CHECK_VOID(bc);
        }
        position_pass(bc, ctx, c, inside_oof || c_oof);
        LP_BC_CHECK_VOID(bc);
    }
    compute_extents(ctx->doc, n);
}

static int z_rank(const LpLayoutNode *n) {
    if (n->is_backdrop || n->is_top_layer) return 3;
    const LpComputedStyle *s = &n->style;
    if (!is_positioned(s)) {
        if (lp_style_has_offset_cb(s) || lp_style_has_view_transition_name(s)) return 2;
        return 1;
    }
    if (!s->z_index_auto && s->z_index < 0) return 0;
    return 2;
}

static int cmp_z_order(const void *pa, const void *pb) {
    const LpLayoutNode *a = *(const LpLayoutNode *const *)pa;
    const LpLayoutNode *b = *(const LpLayoutNode *const *)pb;
    int ra = z_rank(a), rb = z_rank(b);
    if (ra != rb) return ra < rb ? -1 : 1;
    if (ra == 3) {
        return a->tree_order < b->tree_order ? -1 : (a->tree_order > b->tree_order ? 1 : 0);
    }
    int32_t za = (is_positioned(&a->style) && !a->style.z_index_auto) ? a->style.z_index : 0;
    int32_t zb = (is_positioned(&b->style) && !b->style.z_index_auto) ? b->style.z_index : 0;
    if (za != zb) return za < zb ? -1 : 1;
    return a->tree_order < b->tree_order ? -1 : (a->tree_order > b->tree_order ? 1 : 0);
}

static void sort_host_children_rec(LpLayoutNode *n) {
    if (n->host_child_count > 1) {
        qsort(n->host_children, n->host_child_count, sizeof(LpLayoutNode *), cmp_z_order);
    }
    for (size_t i = 0; i < n->child_count; i++) {
        if (is_displayed(n->children[i])) sort_host_children_rec(n->children[i]);
    }
}

static void assign_tree_order_rec(BuildControl *bc, LayoutCtx *ctx, LpLayoutNode *n) {
    n->tree_order = ctx->order_counter++;
    if (n->child_count > 1 && (is_flex(&n->style) || is_grid(&n->style))) {
        /* Order-modified document order (CSS Flexbox 1 §5.4): drives layout AND paint/hit order */
        int32_t *ord = build_malloc(bc, build_product(bc,n->child_count,sizeof(int32_t)));
        size_t *perm = ord ? build_malloc(bc, build_product(bc,n->child_count,sizeof(size_t))) : NULL;
        if (LP_BC_FAILED(bc)) {
            build_free(bc, ord);
            build_free(bc, perm);
            return;
        }
        if (ord && perm) {
            for (size_t i = 0; i < n->child_count; i++) ord[i] = n->children[i]->style.order;
            lp_stable_order_perm(ord, n->child_count, perm);
            for (size_t i = 0; i < n->child_count; i++) {
                assign_tree_order_rec(bc, ctx, n->children[perm[i]]);
                if (LP_BC_FAILED(bc)) break;
            }
            build_free(bc, ord);
            build_free(bc, perm);
            return;
        }
        build_free(bc, ord);
        build_free(bc, perm);
    }
    for (size_t i = 0; i < n->child_count; i++) {
        assign_tree_order_rec(bc, ctx, n->children[i]);
        LP_BC_CHECK_VOID(bc);
    }
}

/* ==============================================================================================
 * 4. Styled Tree Construction from ViewMirror + .lpcss
 * ============================================================================================== */

static int default_tag_kind_for(const LpMirrorNode *mn) {
    if (mn->style) return (int)mn->style->tag_kind;
    switch (mn->kind) {
        case LP_NODE_GROUP:  return LP_TAG_KIND_DIV;
        case LP_NODE_TEXT:   return LP_TAG_KIND_RAW_TEXT;
        case LP_NODE_BUTTON: return LP_TAG_KIND_BUTTON;
        case LP_NODE_INPUT:  return LP_TAG_KIND_INPUT;
    }
    return LP_TAG_KIND_DIV;
}

typedef struct PreQueryNode {
    bool                   valid;
    LpStyleQueryNode       qn;
    LpKeyVal               synth[6];
    const LpStyleQueryNode **child_ptrs;
    struct PreQueryNode   *child_nodes;
    size_t                 child_cap;
    LpCssQueryContainer    container; /* valid when qn.query_container is set */
} PreQueryNode;

#include "../../lakeport-host/native/native_css_attributes.h"

static void build_pre_query_rec(BuildControl *bc, const LpViewMirror *mirror,
                                const LpInteractionState *inter,
                                uint32_t node_id,
                                const LpStyleQueryNode *parent_qn,
                                PreQueryNode *out) {
    memset(out, 0, sizeof(*out));
    const LpMirrorNode *mn = lp_mirror_get(mirror, node_id);
    if (!mn) { build_fail(bc,LP_NATIVE_INVALID_INPUT); return; }
    bc->node_id=mn->id;
    if(bc->checked) {
        const char *spans[]={mn->label,mn->value,mn->error};
        const size_t lengths[]={mn->label_len,mn->value_len,mn->error_len};
        for(size_t i=0;i<3;i++) {
            if(lengths[i] && !spans[i]) { build_fail(bc,LP_NATIVE_INVALID_INPUT); return; }
            if(lengths[i] && memchr(spans[i],0,lengths[i])) { build_fail(bc,LP_NATIVE_UNSUPPORTED_NUL); return; }
        }
        const char *field=NULL;
        if(mn->element && !lp_props_require_c_strings(mn->element,&field)) { build_fail(bc,LP_NATIVE_UNSUPPORTED_NUL); return; }
    }
    out->valid = true;

    size_t scnt = 0;
    if (mn->kind == LP_NODE_INPUT && mn->error && *mn->error) {
        out->synth[scnt++] = (LpKeyVal){ "invalid", "true" };
    }
    if (inter && inter->dragging_id == (int64_t)mn->id) {
        out->synth[scnt++] = (LpKeyVal){ "dragging", "true" };
    }
    if (inter && inter->drop_over_id == (int64_t)mn->id) {
        out->synth[scnt++] = (LpKeyVal){ "drag-over", "true" };
    }

    uint8_t pflags = 0;
    if ((mn->kind == LP_NODE_BUTTON || mn->kind == LP_NODE_INPUT) && !mn->enabled) {
        pflags |= LP_PSEUDO_DISABLED;
    }
    if (inter) {
        if (inter->hover_id == (int64_t)mn->id) pflags |= LP_PSEUDO_HOVER;
        if (inter->active_id == (int64_t)mn->id) pflags |= LP_PSEUDO_ACTIVE;
        if (inter->focus_id == (int64_t)mn->id) pflags |= LP_PSEUDO_FOCUS;
        if (inter->checked_ids && inter->checked_count > 0) {
            for (size_t ci = 0; ci < inter->checked_count; ci++) {
                if (inter->checked_ids[ci] == (int64_t)mn->id) {
                    pflags |= LP_PSEUDO_CHECKED;
                    break;
                }
            }
        }
    }

    out->qn.tag_kind = default_tag_kind_for(mn);
    out->qn.pseudo_flags = pflags;
    out->qn.record = mn->style;
    out->qn.synth_attrs = scnt ? out->synth : NULL;
    out->qn.synth_attr_count = scnt;
    out->qn.suppress_inline_vars = false;
    out->qn.style_parent = parent_qn;
    out->qn.standard_attribute_query=lp_canonical_standard_attribute;
    out->qn.standard_attribute_context=(void *)mn;
    out->qn.disabled_attribute_known=mn->kind==LP_NODE_BUTTON||mn->kind==LP_NODE_INPUT;
    out->qn.disabled_attribute_present=!mn->enabled;
    out->qn.measure_ch=bc->tm?layout_measure_ch:NULL;
    out->qn.measure_ch_ctx=bc->tm;

    if ((mn->kind == LP_NODE_GROUP || mn->kind == LP_NODE_BUTTON) && mn->child_count > 0) {
        out->child_cap = mn->child_count;
        out->child_nodes = build_calloc(bc, mn->child_count, sizeof(PreQueryNode));
        LP_BC_CHECK_VOID(bc);
        out->child_ptrs = build_calloc(bc, mn->child_count, sizeof(const LpStyleQueryNode *));
        LP_BC_CHECK_VOID(bc);
        if (out->child_nodes && out->child_ptrs) {
            size_t elem_cnt = 0;
            for (size_t i = 0; i < mn->child_count; i++) {
                build_pre_query_rec(bc, mirror, inter, mn->children[i], &out->qn, &out->child_nodes[i]);
                LP_BC_CHECK_VOID(bc);
                if(!out->child_nodes[i].valid){out->child_ptrs[elem_cnt++]=NULL;continue;}
                /* Hover/activation designate ancestor elements too, including
                 * when hit testing returns a raw-text descendant. Focus stays
                 * local; it is distinct from :focus-within. */
                out->qn.pseudo_flags |= out->child_nodes[i].qn.pseudo_flags & (LP_PSEUDO_HOVER | LP_PSEUDO_ACTIVE);
                if (out->child_nodes[i].qn.tag_kind != LP_TAG_KIND_RAW_TEXT) {
                    out->child_ptrs[elem_cnt++] = &out->child_nodes[i].qn;
                }
            }
            out->qn.children = elem_cnt ? out->child_ptrs : NULL;
            out->qn.child_count = elem_cnt;
        } else {
            out->qn.children=NULL;out->qn.child_count=mn->child_count;
            fprintf(stderr,"[lakeport] selector child-context allocation failed; context unknown\n");
        }
    }
}

/* Query contexts belong to the derived document, not the canonical mirror.
 * NULL template entries preserve unknown omitted head/status/noscript context. */
struct LpRootQueryContext {
    LpStyleQueryNode document,html,body,mount;
    LpCssQueryContainer html_container,body_container,mount_container;
    const LpStyleQueryNode *document_children[1],*html_children[2],*body_children[3];
    PreQueryNode *roots;size_t root_count;
    const LpStyleQueryNode **root_elements;
};
static void free_owned_pre_query(PreQueryNode *query){
    for(size_t i=0;query->child_nodes&&i<query->child_cap;i++)free_owned_pre_query(&query->child_nodes[i]);
    free(query->child_nodes);free(query->child_ptrs);
}
static void free_root_query_context(LpStyledDocument *doc){
    struct LpRootQueryContext *context=doc->root_context;if(!context)return;
    for(size_t i=0;context->roots&&i<context->root_count;i++)free_owned_pre_query(&context->roots[i]);
    free(context->roots);free(context->root_elements);free(context);doc->root_context=NULL;
}
static LpAttributeAvailability root_standard_attribute(const LpStyleQueryNode *node,const char *name,
    const char **value,size_t *length,void *context){
    (void)context;
    if(node->tag_kind==LP_TAG_KIND_HTML&&!strcmp(name,"lang")){*value="en";*length=2;return LP_ATTRIBUTE_PRESENT;}
    if(node->tag_kind==LP_TAG_KIND_HTML&&!strcmp(name,"dir")){
        if(node->directionality==LP_DIR_RTL){*value="rtl";*length=3;return LP_ATTRIBUTE_PRESENT;}
        if(node->directionality==LP_DIR_LTR){*value="ltr";*length=3;return LP_ATTRIBUTE_PRESENT;}
        if(node->directionality>LP_DIR_RTL)return LP_ATTRIBUTE_UNKNOWN;
    }
    if(node->tag_kind==LP_TAG_KIND_DIV&&!strcmp(name,"id")){*value="lakeport-root";*length=13;return LP_ATTRIBUTE_PRESENT;}
    return LP_ATTRIBUTE_ABSENT;
}

static bool layout_ci_eq_n(const char *a, const char *b, size_t n) {
    for (size_t i = 0; i < n; i++) {
        if (tolower((unsigned char)a[i]) != tolower((unsigned char)b[i])) return false;
    }
    return true;
}

static bool layout_ci_eq(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++; b++;
    }
    return *a == '\0' && *b == '\0';
}

static void gc_buf_append(BuildControl *bc, char **buf, size_t *len, size_t *cap, const char *src, size_t n) {
    if (!src || n == 0) return;
    size_t need = build_sum(bc, build_sum(bc, *len, n), 1);
    LP_BC_CHECK_VOID(bc);
    if (need > *cap) {
        size_t ncap = *cap ? *cap : 32;
        while (ncap < need) {
            if (ncap > SIZE_MAX / 2) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
            ncap *= 2;
        }
        char *nb = (char *)build_realloc(bc, *buf, ncap);
        if (!nb) return;
        *buf = nb;
        *cap = ncap;
    }
    memcpy(*buf + *len, src, n);
    *len += n;
    (*buf)[*len] = '\0';
}

static bool eval_generated_content_attr(const LpStyleQueryNode *owner_qn,
                                        const LpMirrorNode *owner_mn,
                                        const char *attr_name,
                                        const char **out_ptr,
                                        size_t *out_len) {
    if (!attr_name || !*attr_name) return false;
    bool is_data = strlen(attr_name) > 5 && layout_ci_eq_n(attr_name, "data-", 5);
    const char *short_name = is_data ? attr_name + 5 : NULL;

    /* 1. Standard attribute query (e.g. lang, dir, id, title, aria-*, disabled, etc.) */
    if (owner_qn && owner_qn->standard_attribute_query) {
        const char *val = NULL;
        size_t len = 0;
        if (owner_qn->standard_attribute_query(owner_qn, attr_name, &val, &len, owner_qn->standard_attribute_context) == LP_ATTRIBUTE_PRESENT &&
            len != SIZE_MAX) {
            *out_ptr = val ? val : "";
            *out_len = len;
            return true;
        }
    }
    /* 2. Synthetic attributes */
    if (owner_qn && owner_qn->synth_attrs) {
        for (size_t i = 0; i < owner_qn->synth_attr_count; i++) {
            const char *k = owner_qn->synth_attrs[i].key;
            if ((short_name && layout_ci_eq(k, short_name)) || layout_ci_eq(k, attr_name)) {
                const char *v = owner_qn->synth_attrs[i].val ? owner_qn->synth_attrs[i].val : "";
                *out_ptr = v;
                *out_len = strlen(v);
                return true;
            }
        }
    }
    /* 3. Projected LpNodeStyle record (data-* short names, class, placeholder) */
    if (owner_qn && owner_qn->record) {
        const LpNodeStyle *rec = owner_qn->record;
        if (short_name) {
            const char *v = lp_node_style_attr(rec, short_name);
            if (v) { *out_ptr = v; *out_len = strlen(v); return true; }
        }
        const char *v = lp_node_style_attr(rec, attr_name);
        if (v) { *out_ptr = v; *out_len = strlen(v); return true; }
        if (layout_ci_eq(attr_name, "class") && rec->class_name && rec->class_name_len > 0) {
            *out_ptr = rec->class_name;
            *out_len = rec->class_name_len;
            return true;
        }
        if (layout_ci_eq(attr_name, "placeholder") && rec->placeholder && rec->placeholder_len > 0) {
            *out_ptr = rec->placeholder;
            *out_len = rec->placeholder_len;
            return true;
        }
    }
    /* 4. Semantic element attributes (custom/standard properties on LpElementValue) */
    if (owner_mn && owner_mn->element) {
        const char *v = lp_element_attr(owner_mn->element, attr_name);
        if (!v && short_name) v = lp_element_attr(owner_mn->element, short_name);
        if (v) { *out_ptr = v; *out_len = strlen(v); return true; }
    }
    return false;
}

static char *eval_generated_content_list(BuildControl *bc,
                                         const LpContentValue *cv,
                                         const LpQuotesValue *quotes,
                                         const LpStyleQueryNode *owner_qn,
                                         const LpMirrorNode *owner_mn,
                                         bool suppressed) {
    char *buf = (char *)build_malloc(bc, 32);
    if (!buf) return NULL;
    buf[0] = '\0';
    size_t len = 0, cap = 32;
    if (!cv || cv->mode != LP_CONTENT_LIST) return buf;
    for (size_t i = 0; i < cv->item_count; i++) {
        const LpContentItem *it = &cv->items[i];
        switch (it->kind) {
            case LP_CONTENT_ITEM_STRING:
                if (it->text && *it->text) gc_buf_append(bc, &buf, &len, &cap, it->text, strlen(it->text));
                break;
            case LP_CONTENT_ITEM_ATTR: {
                const char *ap = NULL;
                size_t al = 0;
                if (eval_generated_content_attr(owner_qn, owner_mn, it->text, &ap, &al)) {
                    gc_buf_append(bc, &buf, &len, &cap, ap, al);
                } else if (it->secondary && *it->secondary) {
                    gc_buf_append(bc, &buf, &len, &cap, it->secondary, strlen(it->secondary));
                }
                break;
            }
            case LP_CONTENT_ITEM_COUNTER: {
                char cbuf[256];
                size_t cn = lp_counter_state_format_single_cs(&bc->counters, &bc->counter_styles,
                                                              it->text, it->counter_style,
                                                              it->counter_style_name,
                                                              cbuf, sizeof(cbuf));
                if (cn > 0) gc_buf_append(bc, &buf, &len, &cap, cbuf, cn < sizeof(cbuf) ? cn : sizeof(cbuf) - 1);
                break;
            }
            case LP_CONTENT_ITEM_COUNTERS: {
                char cbuf[512];
                size_t cn = lp_counter_state_format_nested_cs(&bc->counters, &bc->counter_styles,
                                                              it->text,
                                                              it->secondary ? it->secondary : "",
                                                              it->counter_style,
                                                              it->counter_style_name,
                                                              cbuf, sizeof(cbuf));
                if (cn > 0) gc_buf_append(bc, &buf, &len, &cap, cbuf, cn < sizeof(cbuf) ? cn : sizeof(cbuf) - 1);
                break;
            }
            case LP_CONTENT_ITEM_OPEN_QUOTE: {
                if (!suppressed) {
                    const char *qs = lp_quotes_next_open(quotes, &bc->counters.quote_depth);
                    if (qs && *qs) gc_buf_append(bc, &buf, &len, &cap, qs, strlen(qs));
                }
                break;
            }
            case LP_CONTENT_ITEM_CLOSE_QUOTE: {
                if (!suppressed) {
                    const char *qs = lp_quotes_next_close(quotes, &bc->counters.quote_depth);
                    if (qs && *qs) gc_buf_append(bc, &buf, &len, &cap, qs, strlen(qs));
                }
                break;
            }
            case LP_CONTENT_ITEM_NO_OPEN_QUOTE:
                if (!suppressed) bc->counters.quote_depth++;
                break;
            case LP_CONTENT_ITEM_NO_CLOSE_QUOTE:
                if (!suppressed && bc->counters.quote_depth > 0) bc->counters.quote_depth--;
                break;
        }
        if (LP_BC_FAILED(bc)) return buf;
    }
    return buf;
}

static void maybe_materialize_pseudo(BuildControl *bc, LpStyledDocument *doc,
                                     const LpCssStylesheet *sheet,
                                     LpViewport vp,
                                     LpLayoutNode *box_parent_ln,
                                     LpLayoutNode *dom_owner_ln,
                                     const LpComputedStyle *owner_style,
                                     const LpStyleQueryNode *owner_qn,
                                     const LpMirrorNode *owner_mn,
                                     uint8_t pseudo_bit,
                                     int64_t synth_id,
                                     int owner_depth,
                                     bool suppressed) {
    if (!sheet) return;
    if (pseudo_bit == LP_PSEUDO_BEFORE && !sheet->has_before_rules) return;
    if (pseudo_bit == LP_PSEUDO_AFTER && !sheet->has_after_rules) return;

    LpStyleQueryNode pqn;
    memset(&pqn, 0, sizeof(pqn));
    pqn.tag_kind = owner_qn->tag_kind;
    pqn.pseudo_flags = (uint8_t)((owner_qn->pseudo_flags & LP_PSEUDO_CLASS_MASK) | pseudo_bit);
    pqn.record = owner_qn->record;
    pqn.synth_attrs = owner_qn->synth_attrs;
    pqn.synth_attr_count = owner_qn->synth_attr_count;
    pqn.suppress_inline_vars = true;
    pqn.style_parent = owner_qn;
    pqn.originating_element = owner_qn;
    pqn.standard_attribute_query = owner_qn->standard_attribute_query;
    pqn.standard_attribute_context = owner_qn->standard_attribute_context;
    pqn.measure_ch = bc->tm ? layout_measure_ch : NULL;
    pqn.measure_ch_ctx = bc->tm;

    bc->node_id=dom_owner_ln->id;
    LpComputedStyle *pcs_ptr = &bc->scratch;
    memset(pcs_ptr, 0, sizeof(*pcs_ptr));
#define pcs (*pcs_ptr)
    build_cascade(bc, sheet, &pqn, owner_style, vp, &pcs);
    LP_BC_CHECK_VOID(bc);
    bool generates_box = (pcs.content_val.mode == LP_CONTENT_LIST) &&
                         pcs.display != LP_DISP_NONE &&
                         pcs.display != LP_DISP_CONTENTS;
    if (!generates_box) {
        lp_computed_style_free(&pcs);
        return;
    }

    if (!suppressed) {
        if (!lp_counter_state_apply_ops(&bc->counters, owner_depth + 1,
                                        &pcs.counter_reset, &pcs.counter_set, &pcs.counter_increment,
                                        pcs.display == LP_DISP_LIST_ITEM)) {
            lp_computed_style_free(&pcs);
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
    }

    char *gen_text = eval_generated_content_list(bc, &pcs.content_val, &pcs.quotes, owner_qn, owner_mn, suppressed);
    if (LP_BC_FAILED(bc)) return;

    LpLayoutNode *pn = alloc_layout_node(bc, doc, synth_id, LP_LN_TEXT);
    if (!pn) {
        build_free(bc, gen_text);
        lp_computed_style_free(&pcs);
        return;
    }
    lp_computed_style_free(&pn->style);
    pn->style = pcs;
    memset(pcs_ptr, 0, sizeof(*pcs_ptr));
#undef pcs
    pn->dom_parent = dom_owner_ln;
    pn->is_pseudo = true;
    pn->style.pointer_events_none = true;
    pn->text = gen_text;
    pn->display_text = build_transform(bc, pn->text, pn->style.text_transform);
    LP_BC_CHECK_VOID(bc);
    add_child(bc, box_parent_ln, pn);
}

/* CSS Pseudo-Elements 4 §4.1.1: ::marker allows only font properties, color, line-height,
 * text/spacing/direction properties, and content — explicitly ignoring background, border,
 * padding, margin, opacity, and text-decoration. */
static void apply_marker_allowed_style(BuildControl *bc,
                                       LpComputedStyle *dst,
                                       const LpComputedStyle *mcs) {
    if (!dst || !mcs) return;
    dst->color = mcs->color;
    dst->author_color = mcs->author_color;
    dst->color_value = mcs->color_value;
    dst->color_value_valid = mcs->color_value_valid;
    dst->color_value_mirror = mcs->color_value_mirror;
    dst->font_size = mcs->font_size;
    dst->unzoomed_font_size = mcs->unzoomed_font_size;
    dst->font_weight = mcs->font_weight;
    dst->italic = mcs->italic;
    dst->font_stretch = mcs->font_stretch;
    dst->font_variant_numeric = mcs->font_variant_numeric;
    dst->font_variant_caps = mcs->font_variant_caps;
    dst->font_variant_ligatures = mcs->font_variant_ligatures;
    dst->font_variant_position = mcs->font_variant_position;
    dst->font_variant_east_asian = mcs->font_variant_east_asian;
    dst->font_kerning = mcs->font_kerning;
    dst->font_optical_sizing = mcs->font_optical_sizing;
    dst->font_synthesis_weight = mcs->font_synthesis_weight;
    dst->font_synthesis_style = mcs->font_synthesis_style;
    dst->font_synthesis_small_caps = mcs->font_synthesis_small_caps;
    dst->font_feature_count = mcs->font_feature_count;
    if (mcs->font_feature_count > 0) {
        memcpy(dst->font_features, mcs->font_features, sizeof(dst->font_features));
    }
    if (mcs->font_family) {
        char *ff = strdup(mcs->font_family);
        if (!ff) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
        free(dst->font_family);
        dst->font_family = ff;
    }
    copy_m9c_font_props(bc, dst, mcs);
    dst->line_height_kind = mcs->line_height_kind;
    dst->line_height = mcs->line_height;
    dst->letter_spacing = mcs->letter_spacing;
    dst->word_spacing = mcs->word_spacing;
    dst->tab_size = mcs->tab_size;
    dst->tab_size_is_length = mcs->tab_size_is_length;
    dst->text_transform = mcs->text_transform;
    dst->direction_rtl = mcs->direction_rtl;
    dst->writing_mode = mcs->writing_mode;
    dst->text_orientation = mcs->text_orientation;
}

static void materialize_list_marker_for_node(BuildControl *bc,
                                             LpStyledDocument *doc,
                                             const LpCssStylesheet *sheet,
                                             LpViewport vp,
                                             LpLayoutNode *li,
                                             const LpStyleQueryNode *origin_qn,
                                             const LpMirrorNode *origin_mn,
                                             bool suppressed) {
    if (!li || suppressed || li->is_pseudo || li->svg_shape) return;
    if (li->style.display != LP_DISP_LIST_ITEM) return;

    bool has_marker_cascade = false;
    bool explicit_content = false;
    char *gen_text = NULL;

    if (sheet && sheet->has_marker_rules && origin_qn && origin_qn->tag_kind != LP_TAG_KIND_RAW_TEXT) {
        LpStyleQueryNode mqn;
        memset(&mqn, 0, sizeof(mqn));
        mqn.tag_kind = origin_qn->tag_kind;
        mqn.pseudo_flags = (uint8_t)((origin_qn->pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_MARKER);
        mqn.record = origin_qn->record;
        mqn.synth_attrs = origin_qn->synth_attrs;
        mqn.synth_attr_count = origin_qn->synth_attr_count;
        mqn.suppress_inline_vars = true;
        mqn.style_parent = origin_qn;
        mqn.originating_element = origin_qn;
        mqn.standard_attribute_query = origin_qn->standard_attribute_query;
        mqn.standard_attribute_context = origin_qn->standard_attribute_context;
        mqn.measure_ch = bc->tm ? layout_measure_ch : NULL;
        mqn.measure_ch_ctx = bc->tm;

        bc->node_id = li->id;
        memset(&bc->scratch, 0, sizeof(bc->scratch));
        build_cascade(bc, sheet, &mqn, &li->style, vp, &bc->scratch);
        LP_BC_CHECK_VOID(bc);
        has_marker_cascade = true;

        if (bc->scratch.content_val.mode == LP_CONTENT_NONE) {
            lp_computed_style_free(&bc->scratch);
            return;
        }
        if (bc->scratch.content_val.mode == LP_CONTENT_LIST) {
            explicit_content = true;
            gen_text = eval_generated_content_list(bc, &bc->scratch.content_val, &bc->scratch.quotes,
                                                   origin_qn, origin_mn, suppressed);
            LP_BC_CHECK_VOID(bc);
            if (!gen_text || gen_text[0] == '\0') {
                build_free(bc, gen_text);
                lp_computed_style_free(&bc->scratch);
                return;
            }
        }
    }

    bool has_img = !explicit_content &&
                   (li->style.list_style_image_url && li->style.list_style_image_url[0] != '\0');
    bool has_type = !explicit_content && (li->style.list_style_type != LP_LIST_STYLE_NONE);
    if (!explicit_content && !has_img && !has_type) {
        if (has_marker_cascade) lp_computed_style_free(&bc->scratch);
        return;
    }

    bool is_inside = (li->style.list_style_position == LP_LIST_POS_INSIDE);
    int32_t ordinal = li->list_item_ordinal;
    LpLayoutNode *mk = NULL;

    if (explicit_content) {
        mk = alloc_layout_node(bc, doc, -(2000000LL + (int64_t)doc->node_count), LP_LN_TEXT);
        if (!mk) return;
        init_synth_style(bc, &mk->style, &li->style);
        LP_BC_CHECK_VOID(bc);
        if (has_marker_cascade) { apply_marker_allowed_style(bc, &mk->style, &bc->scratch); LP_BC_CHECK_VOID(bc); }
        mk->style.white_space = LP_WS_PRE;
        mk->marker_explicit_content = true;
        mk->text = gen_text;
        mk->display_text = build_transform(bc, mk->text, mk->style.text_transform);
        LP_BC_CHECK_VOID(bc);
        mk->style.display = is_inside ? LP_DISP_INLINE : LP_DISP_BLOCK;
    } else if (has_img) {
        mk = alloc_layout_node(bc, doc, -(2000000LL + (int64_t)doc->node_count), LP_LN_BOX);
        if (!mk) return;
        init_synth_style(bc, &mk->style, &li->style);
        LP_BC_CHECK_VOID(bc);
        if (has_marker_cascade) { apply_marker_allowed_style(bc, &mk->style, &bc->scratch); LP_BC_CHECK_VOID(bc); }
        float mfs = mk->style.font_size > 0.0f ? mk->style.font_size : 16.0f;
        char *u = strdup(li->style.list_style_image_url);
        if (!u) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); return; }
        mk->style.bg.image_count = 1;
        mk->style.bg.images[0].kind = LP_MASK_IMG_URL;
        mk->style.bg.images[0].url = u;
        mk->style.bg.repeat_count = 1;
        mk->style.bg.repeats[0] = (LpMaskRepeatPair){ LP_MASK_REPEAT_NO_REPEAT, LP_MASK_REPEAT_NO_REPEAT };
        mk->style.bg.size_count = 1;
        mk->style.bg.sizes[0].kind = LP_MASK_SIZE_CONTAIN;
        mk->style.bg.position_count = 1;
        mk->style.bg.positions[0].x = (LpMaskLength){ false, 0.0f, 50.0f };
        mk->style.bg.positions[0].y = (LpMaskLength){ false, 0.0f, 50.0f };
        if (is_inside) {
            float sz = floorf(mfs * 0.625f + 0.5f);
            mk->style.display = LP_DISP_INLINE_BLOCK;
            mk->style.width = lp_len_px(sz);
            mk->style.height = lp_len_px(sz);
            mk->style.margin_right = lp_len_px(space_advance_tm(bc, bc->tm, &mk->style));
            LP_BC_CHECK_VOID(bc);
        } else {
            mk->style.display = LP_DISP_BLOCK;
        }
    } else if (lp_list_style_is_symbol(li->style.list_style_type)) {
        mk = alloc_layout_node(bc, doc, -(2000000LL + (int64_t)doc->node_count), LP_LN_BOX);
        if (!mk) return;
        init_synth_style(bc, &mk->style, &li->style);
        LP_BC_CHECK_VOID(bc);
        if (has_marker_cascade) { apply_marker_allowed_style(bc, &mk->style, &bc->scratch); LP_BC_CHECK_VOID(bc); }
        float mfs = mk->style.font_size > 0.0f ? mk->style.font_size : 16.0f;
        float mlh = lp_measurer_line_height(bc->tm, &mk->style);
        float sz = 0.0f, ox = 0.0f, oy = 0.0f, adv = 0.0f;
        lp_list_symbol_metrics(mfs, mlh, is_inside, &sz, &ox, &oy, &adv);
        if (li->style.list_style_type == LP_LIST_STYLE_DISC) {
            mk->style.background_color = mk->style.color;
            for (int k = 0; k < 4; k++) mk->style.radii[k] = lp_len_pct(50.0f);
        } else if (li->style.list_style_type == LP_LIST_STYLE_CIRCLE) {
            float bw = fmaxf(1.0f, floorf(mfs / 16.0f + 0.5f));
            mk->style.border_box = true;
            mk->style.border_top = mk->style.border_right = mk->style.border_bottom = mk->style.border_left = bw;
            mk->style.border_top_style = mk->style.border_right_style = mk->style.border_bottom_style = mk->style.border_left_style = LP_BORDER_SOLID;
            mk->style.border_top_color = mk->style.border_right_color = mk->style.border_bottom_color = mk->style.border_left_color = mk->style.color;
            for (int k = 0; k < 4; k++) mk->style.radii[k] = lp_len_pct(50.0f);
        } else {
            mk->style.background_color = mk->style.color;
        }
        if (is_inside) {
            mk->style.display = LP_DISP_INLINE_BLOCK;
            mk->style.width = lp_len_px(sz);
            mk->style.height = lp_len_px(sz);
            mk->style.margin_right = lp_len_px(fmaxf(0.0f, adv - sz));
            mk->style.vertical_align = LP_VA_LENGTH;
            mk->style.vertical_align_len = lp_len_px(mfs * 0.1125f);
        } else {
            mk->style.display = LP_DISP_BLOCK;
        }
    } else {
        const char *pre_name = lp_counter_style_predefined_name(li->style.list_style_type);
        bool use_cs = (li->style.list_style_type == LP_LIST_STYLE_CUSTOM ||
                       li->style.list_style_type == LP_LIST_STYLE_SYMBOLS_FN ||
                       (pre_name && lp_counter_style_registry_has(&bc->counter_styles, pre_name)));
        char buf[256];
        size_t blen = use_cs
            ? lp_counter_style_format_marker(&bc->counter_styles,
                                             li->style.list_style_type,
                                             li->style.list_style_string,
                                             ordinal, buf, sizeof(buf))
            : lp_list_format_marker(li->style.list_style_type,
                                    li->style.list_style_string,
                                    ordinal, false, buf, sizeof(buf));
        if (blen > 0) {
            mk = alloc_layout_node(bc, doc, -(2000000LL + (int64_t)doc->node_count), LP_LN_TEXT);
            if (!mk) return;
            init_synth_style(bc, &mk->style, &li->style);
            LP_BC_CHECK_VOID(bc);
            if (has_marker_cascade) { apply_marker_allowed_style(bc, &mk->style, &bc->scratch); LP_BC_CHECK_VOID(bc); }
            if (use_cs) {
                mk->style.white_space = LP_WS_PRE;
                mk->marker_explicit_content = true;
                mk->text = dup_cstr(bc, buf);
                LP_BC_CHECK_VOID(bc);
                mk->display_text = build_transform(bc, mk->text, mk->style.text_transform);
                LP_BC_CHECK_VOID(bc);
                mk->style.display = is_inside ? LP_DISP_INLINE : LP_DISP_BLOCK;
            } else {
                mk->style.white_space = LP_WS_NOWRAP;
                mk->text = dup_cstr(bc, buf);
                LP_BC_CHECK_VOID(bc);
                mk->display_text = build_transform(bc, mk->text, mk->style.text_transform);
                LP_BC_CHECK_VOID(bc);
                if (is_inside) {
                    mk->style.display = LP_DISP_INLINE;
                    if (li->style.list_style_type != LP_LIST_STYLE_STRING) {
                        mk->style.margin_right = lp_len_px(space_advance_tm(bc, bc->tm, &mk->style));
                        LP_BC_CHECK_VOID(bc);
                    }
                } else {
                    mk->style.display = LP_DISP_BLOCK;
                }
            }
        }
    }

    if (has_marker_cascade) {
        lp_computed_style_free(&bc->scratch);
    }

    if (mk) {
        if (mk->kind == LP_LN_BOX) mk->style.author_paint = true;
        mk->dom_parent = li;
        mk->is_pseudo = true;
        mk->is_list_marker = true;
        mk->list_marker_outside = !is_inside;
        add_child(bc, li, mk);
    }
}

static bool layout_streq_ci(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a == ' ' || *a == '\t' || *a == '\n' || *a == '\r') a++;
    while (*b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return false;
        a++;
        b++;
    }
    while (*a == ' ' || *a == '\t' || *a == '\n' || *a == '\r') a++;
    return *a == '\0';
}

static const char *svg_pres_attr(const LpElementValue *el, const char *camel, const char *kebab) {
    if (!el) return NULL;
    const char *v = camel ? lp_element_attr(el, camel) : NULL;
    if ((!v || !*v) && kebab) v = lp_element_attr(el, kebab);
    return (v && *v) ? v : NULL;
}

static bool svg_parse_opacity_attr(const char *raw, float *out) {
    if (!raw || !*raw) return false;
    const char *p = raw;
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (!*p) return false;
    char *endp = NULL;
    double v = strtod(p, &endp);
    if (endp == p || !isfinite(v)) return false;
    if (*endp == '%') {
        v /= 100.0;
        endp++;
    }
    while (*endp == ' ' || *endp == '\t' || *endp == '\n' || *endp == '\r') endp++;
    if (*endp != '\0') return false;
    if (v < 0.0) v = 0.0;
    if (v > 1.0) v = 1.0;
    if (out) *out = (float)v;
    return true;
}

/* CSS Cascade 4 §6.4.4 / SVG 2: presentation attributes act as specificity-0 author
 * hints — overridden by any author CSS declaration on the same element (including
 * inherit/initial/unset), but overriding inherited CSS from ancestors. */
static void merge_svg_presentation_attrs(const LpElementValue *el, LpViewport vp, LpComputedStyle *st) {
    if (!el || !st) return;
    bool dark = lp_style_used_color_scheme_is_dark(st, vp.dark);
    float eff_zoom = (st->effective_zoom > 0.0f && isfinite(st->effective_zoom)) ? st->effective_zoom : 1.0f;
    const char *v;

    if ((st->svg_css_specified & LP_SVG_CSS_FILL) == 0 && (v = svg_pres_attr(el, "fill", NULL)) != NULL) {
        LpSvgPaint paint;
        if (lpcss_parse_svg_paint_attr(v, st->color, dark, &paint)) st->svg_fill = paint;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE) == 0 && (v = svg_pres_attr(el, "stroke", NULL)) != NULL) {
        LpSvgPaint paint;
        if (lpcss_parse_svg_paint_attr(v, st->color, dark, &paint)) st->svg_stroke = paint;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE_WIDTH) == 0 && (v = svg_pres_attr(el, "strokeWidth", "stroke-width")) != NULL) {
        LpCssLength sw = lp_len_px(1.0f);
        float unzoomed_fs = (st->font_size > 0.0f ? st->font_size : 16.0f) / eff_zoom;
        float rfs = st->root_font_size > 0.0f ? st->root_font_size : 16.0f;
        if (lpcss_parse_svg_stroke_width_attr(v, unzoomed_fs, rfs, vp.width_px, vp.height_px, &sw)) {
            st->svg_stroke_width = sw;
        }
    }
    if ((st->svg_css_specified & LP_SVG_CSS_FILL_OPACITY) == 0 && (v = svg_pres_attr(el, "fillOpacity", "fill-opacity")) != NULL) {
        float op = 1.0f;
        if (svg_parse_opacity_attr(v, &op)) st->svg_fill_opacity = op;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE_OPACITY) == 0 && (v = svg_pres_attr(el, "strokeOpacity", "stroke-opacity")) != NULL) {
        float op = 1.0f;
        if (svg_parse_opacity_attr(v, &op)) st->svg_stroke_opacity = op;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_FILL_RULE) == 0 && (v = svg_pres_attr(el, "fillRule", "fill-rule")) != NULL) {
        if (layout_streq_ci(v, "evenodd")) st->svg_fill_rule = LP_SVG_FILL_RULE_EVENODD;
        else if (layout_streq_ci(v, "nonzero")) st->svg_fill_rule = LP_SVG_FILL_RULE_NONZERO;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE_LINECAP) == 0 && (v = svg_pres_attr(el, "strokeLinecap", "stroke-linecap")) != NULL) {
        if (layout_streq_ci(v, "round")) st->svg_stroke_linecap = LP_SVG_LINECAP_ROUND;
        else if (layout_streq_ci(v, "square")) st->svg_stroke_linecap = LP_SVG_LINECAP_SQUARE;
        else if (layout_streq_ci(v, "butt")) st->svg_stroke_linecap = LP_SVG_LINECAP_BUTT;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE_LINEJOIN) == 0 && (v = svg_pres_attr(el, "strokeLinejoin", "stroke-linejoin")) != NULL) {
        if (layout_streq_ci(v, "round")) st->svg_stroke_linejoin = LP_SVG_LINEJOIN_ROUND;
        else if (layout_streq_ci(v, "bevel")) st->svg_stroke_linejoin = LP_SVG_LINEJOIN_BEVEL;
        else if (layout_streq_ci(v, "miter")) st->svg_stroke_linejoin = LP_SVG_LINEJOIN_MITER;
    }
    if ((st->svg_css_specified & LP_SVG_CSS_STROKE_MITERLIMIT) == 0 && (v = svg_pres_attr(el, "strokeMiterlimit", "stroke-miterlimit")) != NULL) {
        float ml = 4.0f;
        if (lp_svg_parse_number(v, &ml) && isfinite(ml) && ml >= 1.0f) st->svg_stroke_miterlimit = ml;
    }
}

/* ---- CSS Pseudo-Elements Level 4 (M8f): ::backdrop, ::first-line, ::first-letter ------------ */

static bool pseudo4_is_block_container(const LpLayoutNode *ln) {
    if (!ln || ln->kind != LP_LN_BOX || ln->svg_container || ln->svg_shape) return false;
    LpDisplay d = ln->style.display;
    return d == LP_DISP_BLOCK || d == LP_DISP_INLINE_BLOCK || d == LP_DISP_LIST_ITEM ||
           d == LP_DISP_FLOW_ROOT || d == LP_DISP_TABLE_CELL || d == LP_DISP_TABLE_CAPTION;
}

static void pseudo4_copy_bg_move(LpComputedStyle *dst, LpComputedStyle *src) {
    bool has_bg = src->author_bg || ((src->background_color >> 24) & 0xFFu) > 0 ||
                  src->has_gradient || src->precise_gradient != NULL || src->bg.image_count > 0;
    if (!has_bg) return;
    dst->background_color = src->background_color;
    dst->author_bg = src->author_bg;
    dst->author_paint = true;
    lp_gradient_value_free(dst->precise_gradient);
    dst->precise_gradient = src->precise_gradient;
    dst->has_gradient = src->has_gradient;
    src->precise_gradient = NULL;
    src->has_gradient = false;
    lp_bg_free(&dst->bg);
    dst->bg = src->bg;
    memset(&src->bg, 0, sizeof(src->bg));
}

/* CSS Pseudo-Elements 4 §2.1.1: ::first-line allows font, color, background,
 * word-spacing, letter-spacing, text-decoration, text-transform, line-height,
 * vertical-align, text-shadow, visibility, opacity (and ignores margin/padding/border/layout). */
static void apply_first_line_allowed_style(BuildControl *bc,
                                           LpComputedStyle *dst,
                                           LpComputedStyle *src) {
    if (!dst || !src) return;
    LpTextAlign saved_ta = dst->text_align;
    LpWhiteSpace saved_ws = dst->white_space;
    LpWhiteSpaceCollapse saved_wsc = dst->white_space_collapse;
    LpTextWrapMode saved_twm = dst->text_wrap_mode;
    LpTextWrapStyle saved_tws = dst->text_wrap_style;
    bool saved_ba = dst->break_anywhere;
    bool saved_owa = dst->overflow_wrap_anywhere;
    bool saved_wba = dst->word_break_anywhere;
    LpHyphens saved_hyp = dst->hyphens;
    LpCssLength saved_ti = dst->text_indent;

    copy_typography_fields(bc, dst, src);

    dst->text_align = saved_ta;
    dst->white_space = saved_ws;
    dst->white_space_collapse = saved_wsc;
    dst->text_wrap_mode = saved_twm;
    dst->text_wrap_style = saved_tws;
    dst->break_anywhere = saved_ba;
    dst->overflow_wrap_anywhere = saved_owa;
    dst->word_break_anywhere = saved_wba;
    dst->hyphens = saved_hyp;
    dst->text_indent = saved_ti;

    dst->opacity = src->opacity;
    pseudo4_copy_bg_move(dst, src);

    if (src->custom.count > 0 && src->custom.entries) {
        if (dst->custom.entries) {
            for (size_t ci = 0; ci < dst->custom.count; ci++) {
                free((void *)dst->custom.entries[ci].key);
                free((void *)dst->custom.entries[ci].val);
            }
            free(dst->custom.entries);
        }
        dst->custom = src->custom;
        src->custom.entries = NULL;
        src->custom.count = 0;
    }
}

/* CSS Pseudo-Elements 4 §2.2.1: ::first-letter allows all ::first-line properties plus
 * margin, padding, border, border-radius, box-sizing, box-shadow, opacity, and float
 * (float != none blockifies the pseudo-element box). */
static void apply_first_letter_allowed_style(BuildControl *bc,
                                             LpComputedStyle *dst,
                                             LpComputedStyle *src) {
    if (!dst || !src) return;
    apply_first_line_allowed_style(bc, dst, src);
    dst->margin_top = src->margin_top;
    dst->margin_right = src->margin_right;
    dst->margin_bottom = src->margin_bottom;
    dst->margin_left = src->margin_left;
    dst->padding_top = src->padding_top;
    dst->padding_right = src->padding_right;
    dst->padding_bottom = src->padding_bottom;
    dst->padding_left = src->padding_left;
    dst->border_top = src->border_top;
    dst->border_right = src->border_right;
    dst->border_bottom = src->border_bottom;
    dst->border_left = src->border_left;
    dst->border_top_style = src->border_top_style;
    dst->border_right_style = src->border_right_style;
    dst->border_bottom_style = src->border_bottom_style;
    dst->border_left_style = src->border_left_style;
    dst->border_top_color = src->border_top_color;
    dst->border_right_color = src->border_right_color;
    dst->border_bottom_color = src->border_bottom_color;
    dst->border_left_color = src->border_left_color;
    for (int i = 0; i < 4; i++) dst->radii[i] = src->radii[i];
    dst->border_box = src->border_box;
    dst->css_float = src->css_float;
    dst->shadow_count = src->shadow_count;
    if (src->shadow_count > 0) {
        memcpy(dst->shadows, src->shadows, sizeof(dst->shadows));
        dst->author_paint = true;
    }
    if (dst->border_top > 0.0f || dst->border_right > 0.0f ||
        dst->border_bottom > 0.0f || dst->border_left > 0.0f) {
        dst->author_paint = true;
    }
}

static bool pseudo4_attr_truthy(const LpStyleQueryNode *qn, const LpMirrorNode *mn, const char *name) {
    const char *v = NULL;
    size_t n = 0;
    if (!eval_generated_content_attr(qn, mn, name, &v, &n)) return false;
    if (n == 5 && layout_ci_eq_n(v, "false", 5)) return false;
    if (n == 1 && v[0] == '0') return false;
    return true;
}

/* CSS Top Layer / HTML modal dialog / popover eligibility for ::backdrop. */
static bool pseudo4_is_top_layer(const LpStyleQueryNode *qn, const LpMirrorNode *mn) {
    if (!qn && !mn) return false;
    if (pseudo4_attr_truthy(qn, mn, "data-top-layer")) return true;
    if (pseudo4_attr_truthy(qn, mn, "popover-open")) return true;
    if (pseudo4_attr_truthy(qn, mn, "data-popover-open")) return true;
    const char *v = NULL;
    size_t n = 0;
    if (eval_generated_content_attr(qn, mn, "aria-modal", &v, &n) &&
        n == 4 && layout_ci_eq_n(v, "true", 4)) {
        return true;
    }
    if (eval_generated_content_attr(qn, mn, "role", &v, &n) &&
        ((n == 6 && layout_ci_eq_n(v, "dialog", 6)) ||
         (n == 11 && layout_ci_eq_n(v, "alertdialog", 11)))) {
        if (pseudo4_attr_truthy(qn, mn, "open") || pseudo4_attr_truthy(qn, mn, "data-open")) {
            return true;
        }
    }
    return false;
}

static void maybe_materialize_backdrop(BuildControl *bc,
                                       LpStyledDocument *doc,
                                       const LpCssStylesheet *sheet,
                                       LpViewport vp,
                                       LpLayoutNode *box_parent_ln,
                                       LpLayoutNode *ln,
                                       const LpStyleQueryNode *origin_qn,
                                       const LpMirrorNode *origin_mn,
                                       bool suppressed) {
    if (!ln || suppressed || ln->kind == LP_LN_TEXT || ln->is_pseudo || ln->svg_shape) return;
    if (!pseudo4_is_top_layer(origin_qn, origin_mn)) return;

    ln->is_top_layer = true;
    if (!sheet || !sheet->has_backdrop_rules || !origin_qn || origin_qn->tag_kind == LP_TAG_KIND_RAW_TEXT) return;

    LpStyleQueryNode bqn;
    memset(&bqn, 0, sizeof(bqn));
    bqn.tag_kind = origin_qn->tag_kind;
    bqn.pseudo_flags = (uint8_t)((origin_qn->pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_BACKDROP);
    bqn.record = origin_qn->record;
    bqn.synth_attrs = origin_qn->synth_attrs;
    bqn.synth_attr_count = origin_qn->synth_attr_count;
    bqn.suppress_inline_vars = true;
    bqn.style_parent = origin_qn;
    bqn.originating_element = origin_qn;
    bqn.standard_attribute_query = origin_qn->standard_attribute_query;
    bqn.standard_attribute_context = origin_qn->standard_attribute_context;
    bqn.measure_ch = bc->tm ? layout_measure_ch : NULL;
    bqn.measure_ch_ctx = bc->tm;

    if (!lpcss_any_rule_matches(sheet, &bqn, vp)) return;

    bc->node_id = ln->id;
    memset(&bc->scratch, 0, sizeof(bc->scratch));
    /* CSS Top Layer / Interop 2024: ::backdrop inherits from its originating element (including var()). */
    build_cascade(bc, sheet, &bqn, &ln->style, vp, &bc->scratch);
    LP_BC_CHECK_VOID(bc);

    if (bc->scratch.display == LP_DISP_NONE) {
        lp_computed_style_free(&bc->scratch);
        return;
    }

    /* Require visible paint so Tailwind Preflight's universal `::backdrop { box-sizing: border-box; margin: 0; }`
     * does not synthesize an invisible no-op layer. */
    bool has_paint = bc->scratch.author_bg ||
                     ((bc->scratch.background_color >> 24) & 0xFFu) > 0 ||
                     bc->scratch.has_gradient ||
                     bc->scratch.precise_gradient != NULL ||
                     bc->scratch.bg.image_count > 0 ||
                     bc->scratch.backdrop_filter.count > 0 ||
                     bc->scratch.filter.count > 0 ||
                     bc->scratch.shadow_count > 0 ||
                     bc->scratch.border_top > 0.0f || bc->scratch.border_right > 0.0f ||
                     bc->scratch.border_bottom > 0.0f || bc->scratch.border_left > 0.0f;
    if (!has_paint) {
        lp_computed_style_free(&bc->scratch);
        return;
    }

    LpLayoutNode *bd = alloc_layout_node(bc, doc, -(4500000LL + (int64_t)doc->node_count), LP_LN_BOX);
    if (!bd) return;
    lp_computed_style_free(&bd->style);
    bd->style = bc->scratch;
    memset(&bc->scratch, 0, sizeof(bc->scratch));

    bd->style.display = LP_DISP_BLOCK;
    bd->style.position = LP_POS_FIXED;
    bd->style.pointer_events_none = true;
    bd->style.author_paint = true;
    /* UA default: inset: 0 when author did not specify explicit insets or dimensions. */
    if (lp_len_is_auto(bd->style.top) && lp_len_is_auto(bd->style.right) &&
        lp_len_is_auto(bd->style.bottom) && lp_len_is_auto(bd->style.left) &&
        lp_len_is_auto(bd->style.width) && lp_len_is_auto(bd->style.height)) {
        bd->style.top = lp_len_px(0.0f);
        bd->style.right = lp_len_px(0.0f);
        bd->style.bottom = lp_len_px(0.0f);
        bd->style.left = lp_len_px(0.0f);
    }
    bd->dom_parent = ln;
    bd->is_pseudo = true;
    bd->is_backdrop = true;
    bd->is_top_layer = true;
    add_child(bc, box_parent_ln, bd);
}

static bool pseudo4_len_nonzero(LpCssLength l) {
    if (l.kind == LP_LEN_AUTO || l.kind == LP_LEN_NONE) return false;
    if (l.kind == LP_LEN_CLAMP) return true;
    return fabsf(l.px) > 1e-4f || fabsf(l.pct) > 1e-4f;
}

static bool pseudo4_first_letter_needs_box(const LpComputedStyle *st) {
    if (!st) return false;
    if (st->css_float != LP_FLOAT_NONE) return true;
    if (st->opacity < 0.9999f) return true;
    if (st->author_bg || ((st->background_color >> 24) & 0xFFu) > 0 ||
        st->has_gradient || st->precise_gradient != NULL || st->bg.image_count > 0) return true;
    if (st->shadow_count > 0) return true;
    if (st->border_top > 0.0f || st->border_right > 0.0f ||
        st->border_bottom > 0.0f || st->border_left > 0.0f) return true;
    if (pseudo4_len_nonzero(st->padding_top) || pseudo4_len_nonzero(st->padding_right) ||
        pseudo4_len_nonzero(st->padding_bottom) || pseudo4_len_nonzero(st->padding_left)) return true;
    if (pseudo4_len_nonzero(st->margin_top) || pseudo4_len_nonzero(st->margin_right) ||
        pseudo4_len_nonzero(st->margin_bottom) || pseudo4_len_nonzero(st->margin_left)) return true;
    for (int i = 0; i < 4; i++) {
        if (pseudo4_len_nonzero(st->radii[i])) return true;
    }
    return false;
}

typedef enum {
    PSEUDO4_SEARCH_CONTINUE = 0,
    PSEUDO4_SEARCH_FOUND    = 1,
    PSEUDO4_SEARCH_STOP     = 2
} Pseudo4SearchRes;

static Pseudo4SearchRes find_first_letter_target(LpLayoutNode *container,
                                                 LpLayoutNode **out_parent,
                                                 size_t *out_idx,
                                                 LpLayoutNode **out_text,
                                                 size_t *out_s0,
                                                 size_t *out_s1,
                                                 bool *out_preserve_ws) {
    if (!container) return PSEUDO4_SEARCH_CONTINUE;
    for (size_t i = 0; i < container->child_count; i++) {
        LpLayoutNode *c = container->children[i];
        if (!c || !is_displayed(c) || is_out_of_flow(&c->style) ||
            c->style.css_float != LP_FLOAT_NONE || c->is_list_marker ||
            c->is_backdrop || c->is_table_overlay || c->svg_shape || c->is_first_letter) {
            continue;
        }
        if (c->kind == LP_LN_TEXT) {
            const char *txt = c->text ? c->text : "";
            size_t tlen = strlen(txt);
            bool preserve_ws = (c->style.white_space == LP_WS_PRE ||
                                c->style.white_space == LP_WS_PRE_WRAP);
            size_t s0 = 0, s1 = 0;
            if (lp_pseudo4_find_first_letter(txt, tlen, preserve_ws, &s0, &s1)) {
                *out_parent = container;
                *out_idx = i;
                *out_text = c;
                *out_s0 = s0;
                *out_s1 = s1;
                *out_preserve_ws = preserve_ws;
                return PSEUDO4_SEARCH_FOUND;
            }
            /* Non-whitespace text without a base letter (e.g. "...") stops ::first-letter search. */
            bool has_non_ws = false;
            for (size_t k = 0; k < tlen; k++) {
                if (!pseudo4_is_space_byte(txt[k])) { has_non_ws = true; break; }
            }
            if (has_non_ws) return PSEUDO4_SEARCH_STOP;
            continue;
        }
        if (c->kind == LP_LN_BOX && !c->svg_container) {
            LpDisplay d = c->style.display;
            if (d == LP_DISP_INLINE || d == LP_DISP_BLOCK || d == LP_DISP_LIST_ITEM || d == LP_DISP_FLOW_ROOT) {
                Pseudo4SearchRes sub = find_first_letter_target(c, out_parent, out_idx, out_text,
                                                                out_s0, out_s1, out_preserve_ws);
                if (sub != PSEUDO4_SEARCH_CONTINUE) return sub;
                continue;
            }
            /* inline-block / flex / grid / table blocks ::first-letter descent per CSS Pseudo-Elements 4 §2.2. */
            return PSEUDO4_SEARCH_STOP;
        }
        /* Replaced / button / input / svg stops ::first-letter search. */
        return PSEUDO4_SEARCH_STOP;
    }
    return PSEUDO4_SEARCH_CONTINUE;
}

static void materialize_first_line_and_letter(BuildControl *bc,
                                              LpStyledDocument *doc,
                                              const LpCssStylesheet *sheet,
                                              LpViewport vp,
                                              LpLayoutNode *ln,
                                              const LpStyleQueryNode *origin_qn,
                                              bool suppressed) {
    if (!ln || suppressed || !sheet || !origin_qn || origin_qn->tag_kind == LP_TAG_KIND_RAW_TEXT) return;
    if (!sheet->has_first_line_rules && !sheet->has_first_letter_rules) return;
    if (!pseudo4_is_block_container(ln)) return;

    /* 1. ::first-line (CSS Pseudo-Elements 4 §2.1) */
    if (sheet->has_first_line_rules) {
        LpStyleQueryNode fln_qn;
        memset(&fln_qn, 0, sizeof(fln_qn));
        fln_qn.tag_kind = origin_qn->tag_kind;
        fln_qn.pseudo_flags = (uint8_t)((origin_qn->pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_EXTENDED);
        fln_qn.ext_pseudo_element = LP_EXT_PSEUDO_FIRST_LINE;
        fln_qn.record = origin_qn->record;
        fln_qn.synth_attrs = origin_qn->synth_attrs;
        fln_qn.synth_attr_count = origin_qn->synth_attr_count;
        fln_qn.suppress_inline_vars = true;
        fln_qn.style_parent = origin_qn;
        fln_qn.originating_element = origin_qn;
        fln_qn.standard_attribute_query = origin_qn->standard_attribute_query;
        fln_qn.standard_attribute_context = origin_qn->standard_attribute_context;
        fln_qn.measure_ch = bc->tm ? layout_measure_ch : NULL;
        fln_qn.measure_ch_ctx = bc->tm;

        if (lpcss_any_rule_matches(sheet, &fln_qn, vp)) {
            bc->node_id = ln->id;
            memset(&bc->scratch, 0, sizeof(bc->scratch));
            build_cascade(bc, sheet, &fln_qn, &ln->style, vp, &bc->scratch);
            LP_BC_CHECK_VOID(bc);

            ln->first_line_style = (LpComputedStyle *)build_calloc(bc, 1, sizeof(LpComputedStyle));
            if (!ln->first_line_style) return;
            init_synth_style(bc, ln->first_line_style, &ln->style);
            LP_BC_CHECK_VOID(bc);
            copy_typography_fields(bc, ln->first_line_style, &ln->style);
            LP_BC_CHECK_VOID(bc);
            apply_first_line_allowed_style(bc, ln->first_line_style, &bc->scratch);
            lp_computed_style_free(&bc->scratch);
            LP_BC_CHECK_VOID(bc);
        }
    }

    /* 2. ::first-letter (CSS Pseudo-Elements 4 §2.2) */
    if (sheet->has_first_letter_rules) {
        LpStyleQueryNode flt_qn;
        memset(&flt_qn, 0, sizeof(flt_qn));
        flt_qn.tag_kind = origin_qn->tag_kind;
        flt_qn.pseudo_flags = (uint8_t)((origin_qn->pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_EXTENDED);
        flt_qn.ext_pseudo_element = LP_EXT_PSEUDO_FIRST_LETTER;
        flt_qn.record = origin_qn->record;
        flt_qn.synth_attrs = origin_qn->synth_attrs;
        flt_qn.synth_attr_count = origin_qn->synth_attr_count;
        flt_qn.suppress_inline_vars = true;
        flt_qn.style_parent = origin_qn;
        flt_qn.originating_element = origin_qn;
        flt_qn.standard_attribute_query = origin_qn->standard_attribute_query;
        flt_qn.standard_attribute_context = origin_qn->standard_attribute_context;
        flt_qn.measure_ch = bc->tm ? layout_measure_ch : NULL;
        flt_qn.measure_ch_ctx = bc->tm;

        if (!lpcss_any_rule_matches(sheet, &flt_qn, vp)) return;

        LpLayoutNode *t_parent = NULL;
        size_t t_idx = 0;
        LpLayoutNode *t = NULL;
        size_t s0 = 0, s1 = 0;
        bool preserve_ws = false;
        if (find_first_letter_target(ln, &t_parent, &t_idx, &t, &s0, &s1, &preserve_ws) != PSEUDO4_SEARCH_FOUND) {
            return;
        }

        /* CSS Pseudo-Elements 4 §2.2 (verified in Blink): ::first-letter inherits from ::first-line
         * when ::first-line is present (both inline and floated), otherwise from its text context. */
        const LpComputedStyle *fl_inherit = ln->first_line_style ? ln->first_line_style : &t->style;

        bc->node_id = ln->id;
        memset(&bc->scratch, 0, sizeof(bc->scratch));
        build_cascade(bc, sheet, &flt_qn, fl_inherit, vp, &bc->scratch);
        LP_BC_CHECK_VOID(bc);

        bool is_floated = (bc->scratch.css_float != LP_FLOAT_NONE);
        bool needs_box = pseudo4_first_letter_needs_box(&bc->scratch);
        size_t tlen = t->text ? strlen(t->text) : 0;
        if (s1 > tlen) s1 = tlen;
        if (s0 >= s1) {
            lp_computed_style_free(&bc->scratch);
            return;
        }

        LpLayoutNode *fl_node = alloc_layout_node(bc, doc, -(4600000LL + (int64_t)doc->node_count),
                                                  needs_box ? LP_LN_BOX : LP_LN_TEXT);
        if (!fl_node) return;
        fl_node->dom_parent = ln;
        fl_node->is_pseudo = true;
        fl_node->is_first_letter = true;
        init_synth_style(bc, &fl_node->style, fl_inherit);
        LP_BC_CHECK_VOID(bc);
        copy_typography_fields(bc, &fl_node->style, fl_inherit);
        LP_BC_CHECK_VOID(bc);
        apply_first_letter_allowed_style(bc, &fl_node->style, &bc->scratch);
        lp_computed_style_free(&bc->scratch);
        LP_BC_CHECK_VOID(bc);

        fl_node->style.text_indent = lp_len_px(0.0f);

        if (needs_box) {
            fl_node->style.display = is_floated ? LP_DISP_BLOCK : LP_DISP_INLINE_BLOCK;
            fl_node->style.author_paint = true;

            LpLayoutNode *fl_txt = alloc_layout_node(bc, doc, -(4650000LL + (int64_t)doc->node_count), LP_LN_TEXT);
            if (!fl_txt) return;
            fl_txt->dom_parent = fl_node;
            fl_txt->is_pseudo = true;
            init_synth_style(bc, &fl_txt->style, &fl_node->style);
            LP_BC_CHECK_VOID(bc);
            copy_typography_fields(bc, &fl_txt->style, &fl_node->style);
            LP_BC_CHECK_VOID(bc);
            fl_txt->style.display = LP_DISP_INLINE;
            fl_txt->style.white_space = LP_WS_NOWRAP;
            fl_txt->style.text_indent = lp_len_px(0.0f);
            fl_txt->style.opacity = 1.0f;
            if (!is_floated) fl_txt->style.line_height_kind = LP_LH_NORMAL;

            size_t fl_len = s1 - s0;
            char *fl_str = (char *)build_malloc(bc, fl_len + 1);
            if (!fl_str) return;
            memcpy(fl_str, t->text + s0, fl_len);
            fl_str[fl_len] = '\0';
            fl_txt->text = fl_str;
            fl_txt->display_text = build_transform(bc, fl_txt->text, fl_txt->style.text_transform);
            LP_BC_CHECK_VOID(bc);
            add_child(bc, fl_node, fl_txt);
            LP_BC_CHECK_VOID(bc);
        } else {
            fl_node->style.display = LP_DISP_INLINE;
            fl_node->style.white_space = LP_WS_NOWRAP;

            size_t fl_len = s1 - s0;
            char *fl_str = (char *)build_malloc(bc, fl_len + 1);
            if (!fl_str) return;
            memcpy(fl_str, t->text + s0, fl_len);
            fl_str[fl_len] = '\0';
            fl_node->text = fl_str;
            fl_node->display_text = build_transform(bc, fl_node->text, fl_node->style.text_transform);
            LP_BC_CHECK_VOID(bc);
        }

        /* Preserve leading whitespace before ::first-letter when white-space preserves spaces. */
        if (preserve_ws && s0 > 0 && !is_floated) {
            LpLayoutNode *lead = make_text_segment(bc, doc, t,
                                                   ln->first_line_style ? ln->first_line_style : &t->style,
                                                   t->text, s0, true, false);
            if (!lead) return;
            insert_child_at(bc, t_parent, t_idx, lead);
            LP_BC_CHECK_VOID(bc);
            t_idx++;
        }

        /* Mutate target text node to hold remainder [s1..tlen) (or hide if fully consumed). */
        if (s1 < tlen) {
            size_t rem_len = tlen - s1;
            char *rem_raw = (char *)build_malloc(bc, rem_len + 1);
            if (!rem_raw) return;
            memcpy(rem_raw, t->text + s1, rem_len);
            rem_raw[rem_len] = '\0';
            build_free(bc, t->text);
            t->text = rem_raw;
            build_free(bc, t->display_text);
            t->display_text = NULL;
            t->display_text = build_transform(bc, t->text, t->style.text_transform);
            LP_BC_CHECK_VOID(bc);
        } else {
            t->style.display = LP_DISP_NONE;
        }

        if (is_floated) {
            /* Insert floated ::first-letter into enclosing block container after any outside marker
             * so layout_block registers the float before laying out the first inline run. */
            size_t f_ins = 0;
            while (f_ins < ln->child_count && ln->children[f_ins]->list_marker_outside) f_ins++;
            insert_child_at(bc, ln, f_ins, fl_node);
        } else {
            insert_child_at(bc, t_parent, t_idx, fl_node);
        }
    }
}

static void build_node_rec(BuildControl *bc, LpStyledDocument *doc,
                           const LpViewMirror *mirror,
                           const LpCssStylesheet *sheet,
                           LpViewport vp,
                           uint32_t node_id,
                           LpLayoutNode *box_parent_ln,
                           LpLayoutNode *dom_parent_ln,
                           const LpComputedStyle *inherit_style,
                           const PreQueryNode *pq,
                           int depth,
                           bool in_display_none) {
    const LpMirrorNode *mn = lp_mirror_get(mirror, node_id);
    if (!mn || !pq || !pq->valid) { build_fail(bc,LP_NATIVE_INVALID_INPUT); return; }

    LpLayoutNodeKind kind = LP_LN_BOX;
    if (mn->kind == LP_NODE_TEXT) kind = LP_LN_TEXT;
    else if (mn->kind == LP_NODE_BUTTON) kind = LP_LN_BUTTON;
    else if (mn->kind == LP_NODE_INPUT) kind = LP_LN_INPUT;

    LpLayoutNode *ln = alloc_layout_node(bc, doc, (int64_t)mn->id, kind);
    if (!ln) return;
    ln->dom_parent = dom_parent_ln;
    ln->record = mn->style;
    ln->query_node = &pq->qn;
    ln->enabled = mn->enabled;
    if (mn->style) {
        ln->multiline = (mn->style->flags & LP_LPST_FLAG_MULTILINE) != 0 || mn->style->tag_kind == LP_TAG_KIND_TEXTAREA;
        ln->draggable = (mn->style->flags & LP_LPST_FLAG_DRAGGABLE) != 0;
        ln->drop_target = (mn->style->flags & LP_LPST_FLAG_DROP_TARGET) != 0;
        ln->drag_payload_id = mn->style->drag_payload_id;
        ln->drop_zone_id = mn->style->drop_zone_id;
        if (mn->style->placeholder && *mn->style->placeholder) {
            ln->placeholder = dup_cstr(bc, mn->style->placeholder);
            LP_BC_CHECK_VOID(bc);
        }
    }
    if (mn->kind == LP_NODE_INPUT) {
        ln->text = dup_cstr(bc, mn->value ? mn->value : "");
        LP_BC_CHECK_VOID(bc);
        if (mn->error && *mn->error) {
            ln->error_text = dup_cstr(bc, mn->error);
            LP_BC_CHECK_VOID(bc);
        }
    } else if (mn->kind == LP_NODE_TEXT) {
        ln->text = dup_cstr(bc, mn->value ? mn->value : "");
        LP_BC_CHECK_VOID(bc);
    }

    lp_computed_style_free(&ln->style);
    build_cascade(bc, sheet, &pq->qn, inherit_style, vp, &ln->style);
    LP_BC_CHECK_VOID(bc);
    {
        /* Every element is a style query container for its descendants and own
         * pseudo-elements (CSS Containment 3); size containment additionally
         * exposes content-box dimensions from the previous layout pass. */
        PreQueryNode *owned = (PreQueryNode *)pq;
        LpCssQueryContainer *c = &owned->container;
        memset(c, 0, sizeof(*c));
        c->type = ln->style.container_type;
        c->name_count = ln->style.container_name_count;
        c->names = ln->style.container_names;
        c->font_size = ln->style.font_size;
        c->root_font_size = ln->style.root_font_size > 0.0f ? ln->style.root_font_size : 16.0f;
        c->computed_style = &ln->style;
        if (ln->style.container_type != LP_CONTAINER_NORMAL) {
            float c_ch = bc->tm ? lp_measurer_measure_ch(bc->tm, &ln->style) : 0.0f;
            c->ch_px = (isfinite(c_ch) && c_ch > 0.0f) ? c_ch : 0.5f * c->font_size;
            c->root_ch_px = (isfinite(ln->style.root_ch_px) && ln->style.root_ch_px > 0.0f)
                ? ln->style.root_ch_px : 0.5f * c->root_font_size;
            if (bc->cq_in) for (size_t i = 0; i < bc->cq_in->count; i++) {
                if (bc->cq_in->items[i].id == (int64_t)mn->id) {
                    c->size_known = ((c->type & LP_CONTAINER_SIZE_MASK) != 0u);
                    c->content_width = bc->cq_in->items[i].w;
                    c->content_height = bc->cq_in->items[i].h;
                    c->scroll_state_known = bc->cq_in->items[i].scroll_state_known;
                    c->stuck_edges = bc->cq_in->items[i].stuck_edges;
                    c->scrollable_edges = bc->cq_in->items[i].scrollable_edges;
                    c->snapped_axes = bc->cq_in->items[i].snapped_axes;
                    break;
                }
            }
            if (bc->cq_unstable) {
                LpCssDiagnostic d = {0};
                d.code = LP_CSS_DIAG_APPROXIMATION; d.phase = LP_CSS_PHASE_WINNER;
                d.source.kind = LP_CSS_SOURCE_UNKNOWN; d.source.container_index = d.source.section_index = d.source.declaration_index = UINT32_MAX;
                d.original_property = d.property = "container-type";
                d.original_value = d.value = "container query layout did not converge; last pass sizes used";
                d.node = &pq->qn; d.conditions_evaluated = true;
                d.target = bc->diagnostics && bc->diagnostics->target ? bc->diagnostics->target : "shared-c";
                build_diagnostic(&d, bc);
                if (bc->status != LP_NATIVE_READY) { build_fail(bc, bc->status); return; }
            }
        }
        owned->qn.query_container = c;
    }
    compute_placeholder_style(bc, ln,sheet,vp,&pq->qn);
    LP_BC_CHECK_VOID(bc);
    compute_selection_style(bc, ln, dom_parent_ln, sheet, vp, &pq->qn);
    LP_BC_CHECK_VOID(bc);

    /* Unstyled fallback padding when no .lpcss stylesheet / no LPST record */
    if (!sheet || sheet->rule_count == 0) {
        if (mn->kind == LP_NODE_GROUP && dom_parent_ln == doc->root) {
            ln->style.display = LP_DISP_FLEX;
            ln->style.flex_direction = LP_FLEX_COLUMN;
            ln->style.has_row_gap = true;
            ln->style.row_gap = lp_len_px(12.0f);
            ln->style.padding_top = lp_len_px(20.0f);
            ln->style.padding_right = lp_len_px(20.0f);
            ln->style.padding_bottom = lp_len_px(20.0f);
            ln->style.padding_left = lp_len_px(20.0f);
        }
    }

    if (ln->text) {
        ln->display_text = build_transform(bc, ln->text, ln->style.text_transform);
        LP_BC_CHECK_VOID(bc);
    }

    /* text-overflow: ellipsis needs overflow != visible + nowrap on the box (own style, or the parent
     * block container of an anonymous text run, since text-overflow / overflow are not inherited). */
    if (kind == LP_LN_TEXT || kind == LP_LN_BUTTON) {
        bool nowrap = (ln->style.white_space == LP_WS_NOWRAP || ln->style.white_space == LP_WS_PRE);
        bool own = ln->style.text_overflow_ellipsis && ln->style.overflow_x != LP_OVERFLOW_VISIBLE;
        bool from_parent = (kind == LP_LN_TEXT) && box_parent_ln && box_parent_ln->style.text_overflow_ellipsis &&
                           box_parent_ln->style.overflow_x != LP_OVERFLOW_VISIBLE;
        ln->style.text_overflow_ellipsis = nowrap && (own || from_parent);
    }

    /* CSS Writing Modes 3 §2.2: unicode-bidi is not inherited between elements, but applies to the
     * inline text runs owned directly by the element (which Lakeport represents as LP_LN_TEXT nodes). */
    if (kind == LP_LN_TEXT && box_parent_ln &&
        ln->style.unicode_bidi == LP_UBIDI_NORMAL &&
        box_parent_ln->style.unicode_bidi != LP_UBIDI_NORMAL) {
        ln->style.unicode_bidi = box_parent_ln->style.unicode_bidi;
    }

    /* Typed semantic properties supply intrinsic geometry before CSS layout. */
    const char *semantic_kind = lp_element_attr(mn->element, "kind");
    const char *svg_kind = lp_element_attr(mn->element, "svgKind");
    if (svg_kind) {
        merge_svg_presentation_attrs(mn->element, vp, &ln->style);
    }
    if (semantic_kind) {
        const char *vb = lp_element_attr(mn->element, "viewBox");
        float eff_zoom = (ln->style.effective_zoom > 0.0f && isfinite(ln->style.effective_zoom))
                       ? ln->style.effective_zoom : 1.0f;
        if (svg_kind && strcmp(svg_kind, "svg") == 0) {
            ln->svg_container = true;
            float attr_sw = 0.0f, attr_sh = 0.0f;
            bool has_sw = lp_svg_parse_number(lp_element_attr(mn->element, "width"), &attr_sw) && attr_sw > 0.0f;
            bool has_sh = lp_svg_parse_number(lp_element_attr(mn->element, "height"), &attr_sh) && attr_sh > 0.0f;
            if (ln->style.width.kind == LP_LEN_AUTO && has_sw) ln->style.width = lp_len_px(attr_sw * eff_zoom);
            if (ln->style.height.kind == LP_LEN_AUTO && has_sh) ln->style.height = lp_len_px(attr_sh * eff_zoom);
            if (lp_svg_parse_viewbox(vb, ln->svg_viewbox)) {
                bool w_auto = ln->style.width.kind == LP_LEN_AUTO;
                bool h_auto = ln->style.height.kind == LP_LEN_AUTO;
                if (w_auto && h_auto) {
                    /* Intrinsic size = viewBox size (content-box px, like a replaced element) */
                    ln->style.width = lp_len_px(ln->svg_viewbox[2] * eff_zoom);
                    ln->style.height = lp_len_px(ln->svg_viewbox[3] * eff_zoom);
                    /* Flex basis supplies the main size; transfer it through the viewBox ratio. */
                    if (box_parent_ln && is_flex(&box_parent_ln->style) &&
                        (ln->style.flex_basis.kind == LP_LEN_VALUE || ln->style.flex_basis.kind == LP_LEN_CLAMP)) {
                        ln->style.aspect_ratio = ln->svg_viewbox[2] / ln->svg_viewbox[3];
                        if (is_row(&box_parent_ln->style)) ln->style.height = lp_len_auto();
                        else ln->style.width = lp_len_auto();
                    }
                } else if ((w_auto || h_auto) && ln->style.aspect_ratio <= 0.0f) {
                    ln->style.aspect_ratio = ln->svg_viewbox[2] / ln->svg_viewbox[3];
                }
            } else {
                memset(ln->svg_viewbox, 0, sizeof(ln->svg_viewbox));
            }
        }
        if (svg_kind && strcmp(svg_kind, "svg") != 0) {
            ln->svg_shape = true;
        }
        if (strcmp(semantic_kind, "image") == 0) {
            float iw = 0.0f, ih = 0.0f;
            bool has_iw = lp_svg_parse_number(lp_element_attr(mn->element, "width"), &iw) && iw > 0.0f;
            bool has_ih = lp_svg_parse_number(lp_element_attr(mn->element, "height"), &ih) && ih > 0.0f;
            bool w_auto = ln->style.width.kind == LP_LEN_AUTO;
            bool h_auto = ln->style.height.kind == LP_LEN_AUTO;
            if (w_auto && h_auto) {
                if (has_iw) ln->style.width = lp_len_px(iw);
                if (has_ih) ln->style.height = lp_len_px(ih);
                if (has_iw && has_ih && box_parent_ln && is_flex(&box_parent_ln->style) &&
                    (ln->style.flex_basis.kind == LP_LEN_VALUE || ln->style.flex_basis.kind == LP_LEN_CLAMP)) {
                    ln->style.aspect_ratio = iw / ih;
                    if (is_row(&box_parent_ln->style)) ln->style.height = lp_len_auto();
                    else ln->style.width = lp_len_auto();
                }
            } else if (w_auto || h_auto) {
                if (has_iw && has_ih && ln->style.aspect_ratio <= 0.0f) {
                    ln->style.aspect_ratio = iw / ih;
                } else if (w_auto && has_iw) {
                    ln->style.width = lp_len_px(iw);
                } else if (h_auto && has_ih) {
                    ln->style.height = lp_len_px(ih);
                }
            }
        }
    }

    if (mn->element && !doc->current_url) {
        const LpElementValue *router = lp_element_value_at(mn->element, 4);
        if (router->kind != LP_ELEMENT_NONE) {
            const LpElementValue *url = lp_element_value_at(router, 0);
            doc->current_url = dup_cstr(bc, (const char *)url->as.span.ptr);
            LP_BC_CHECK_VOID(bc);
            LpElementString rtitle = {0};
            if (lp_element_router_title(mn->element, &rtitle)) {
                if (rtitle.length == SIZE_MAX) {
                    build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
                    return;
                }
                char *title_copy = build_malloc(bc, rtitle.length + 1);
                LP_BC_CHECK_VOID(bc);
                if (rtitle.length > 0 && rtitle.data) {
                    memcpy(title_copy, rtitle.data, rtitle.length);
                }
                title_copy[rtitle.length] = '\0';
                doc->current_title = title_copy;
            }
            doc->can_go_back = lp_element_value_at(router, 1)->as.boolean;
        }
    }

    apply_display_override(bc, ln);
    LP_BC_CHECK_VOID(bc);
    bool suppressed = in_display_none || (ln->style.display == LP_DISP_NONE);

    /* CSS Display 3 §2.4: display: contents suppresses the element's principal box while promoting
     * its children (and ::before / ::after) into the parent formatting context with inherited styles.
     * Per CSS Lists 3 §5.5 & Blink: display: contents generates no box so skips its own counter ops. */
    if (ln->style.display == LP_DISP_CONTENTS && kind == LP_LN_BOX && !ln->svg_container && !ln->svg_shape) {
        ln->laid_out = false;
        if (mn->kind == LP_NODE_GROUP || mn->kind == LP_NODE_BUTTON) {
            int64_t base_pseudo = -1000000LL - (int64_t)mn->id * 2LL;
            maybe_materialize_pseudo(bc, doc, sheet, vp, box_parent_ln, ln, &ln->style, &pq->qn, mn, LP_PSEUDO_BEFORE, base_pseudo, depth, suppressed);
            LP_BC_CHECK_VOID(bc);
            for (size_t i = 0; i < mn->child_count; i++) {
                build_node_rec(bc, doc, mirror, sheet, vp, mn->children[i], box_parent_ln, ln, &ln->style, &pq->child_nodes[i], depth + 1, suppressed);
                LP_BC_CHECK_VOID(bc);
            }
            maybe_materialize_pseudo(bc, doc, sheet, vp, box_parent_ln, ln, &ln->style, &pq->qn, mn, LP_PSEUDO_AFTER, base_pseudo - 1, depth, suppressed);
            LP_BC_CHECK_VOID(bc);
            if (!suppressed) lp_counter_state_pop_deeper_than(&bc->counters, depth);
        }
        return;
    }

    if (!suppressed && kind != LP_LN_TEXT) {
        bool implicit_li = (ln->style.display == LP_DISP_LIST_ITEM);
        if (!lp_counter_state_apply_ops(&bc->counters, depth,
                                        &ln->style.counter_reset,
                                        &ln->style.counter_set,
                                        &ln->style.counter_increment,
                                        implicit_li)) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
        if (implicit_li) {
            int32_t li_ord = 1;
            (void)lp_counter_state_value(&bc->counters, "list-item", &li_ord);
            ln->list_item_ordinal = li_ord;
        }
    }

    maybe_materialize_backdrop(bc, doc, sheet, vp, box_parent_ln, ln, &pq->qn, mn, suppressed);
    LP_BC_CHECK_VOID(bc);
    add_child(bc, box_parent_ln, ln);
    LP_BC_CHECK_VOID(bc);
    bool skip_contents = lp_style_skips_contents(&ln->style);
    if (skip_contents) {
        /* CSS Containment 2 §4: content-visibility: hidden skips the element's contents
         * (children, ::before/::after, ::marker, replaced/text contents) while keeping the
         * element's own principal box styled and sized via contain-intrinsic-size (or 0). */
        build_free(bc, ln->display_text);
        ln->display_text = NULL;
    } else {
        materialize_list_marker_for_node(bc, doc, sheet, vp, ln, &pq->qn, mn, suppressed);
        LP_BC_CHECK_VOID(bc);

        if (mn->kind == LP_NODE_GROUP || mn->kind == LP_NODE_BUTTON) {
            int64_t base_pseudo = -1000000LL - (int64_t)mn->id * 2LL;
            maybe_materialize_pseudo(bc, doc, sheet, vp, ln, ln, &ln->style, &pq->qn, mn, LP_PSEUDO_BEFORE, base_pseudo, depth, suppressed);
            LP_BC_CHECK_VOID(bc);
            for (size_t i = 0; i < mn->child_count; i++) {
                build_node_rec(bc, doc, mirror, sheet, vp, mn->children[i], ln, ln, &ln->style, &pq->child_nodes[i], depth + 1, suppressed);
                LP_BC_CHECK_VOID(bc);
            }
            maybe_materialize_pseudo(bc, doc, sheet, vp, ln, ln, &ln->style, &pq->qn, mn, LP_PSEUDO_AFTER, base_pseudo - 1, depth, suppressed);
            LP_BC_CHECK_VOID(bc);
        } else if (mn->kind == LP_NODE_INPUT && is_file_input_mirror(mn)) {
            int64_t base_fsb = -3000000LL - (int64_t)mn->id * 2LL;
            LpStyleQueryNode fqn;
            memset(&fqn, 0, sizeof(fqn));
            fqn.tag_kind = pq->qn.tag_kind;
            fqn.pseudo_flags = (uint8_t)((pq->qn.pseudo_flags & LP_PSEUDO_CLASS_MASK) | LP_PSEUDO_EXTENDED);
            fqn.ext_pseudo_element = LP_EXT_PSEUDO_FILE_SELECTOR_BUTTON;
            fqn.record = pq->qn.record;
            fqn.synth_attrs = pq->qn.synth_attrs;
            fqn.synth_attr_count = pq->qn.synth_attr_count;
            fqn.suppress_inline_vars = true;
            fqn.style_parent = &pq->qn;
            fqn.originating_element = &pq->qn;
            fqn.standard_attribute_query = pq->qn.standard_attribute_query;
            fqn.standard_attribute_context = pq->qn.standard_attribute_context;
            fqn.disabled_attribute_known = pq->qn.disabled_attribute_known;
            fqn.disabled_attribute_present = pq->qn.disabled_attribute_present;
            fqn.measure_ch = bc->tm ? layout_measure_ch : NULL;
            fqn.measure_ch_ctx = bc->tm;

            bc->node_id = ln->id;
            LpComputedStyle *pcs_ptr = &bc->scratch;
            memset(pcs_ptr, 0, sizeof(*pcs_ptr));
            build_cascade(bc, sheet, &fqn, &ln->style, vp, pcs_ptr);
            LP_BC_CHECK_VOID(bc);
            if (pcs_ptr->display != LP_DISP_NONE) {
                LpLayoutNode *btn = alloc_layout_node(bc, doc, base_fsb, LP_LN_BUTTON);
                if (btn) {
                    lp_computed_style_free(&btn->style);
                    btn->style = *pcs_ptr;
                    memset(pcs_ptr, 0, sizeof(*pcs_ptr));
                    if (btn->style.display == LP_DISP_INLINE) btn->style.display = LP_DISP_INLINE_BLOCK;
                    btn->style.author_paint = true;
                    btn->dom_parent = ln;
                    btn->is_pseudo = true;
                    btn->enabled = ln->enabled;
                    btn->text = dup_cstr(bc, "Choose File");
                    btn->display_text = build_transform(bc, btn->text, btn->style.text_transform);
                    add_child(bc, ln, btn);
                    LP_BC_CHECK_VOID(bc);
                } else {
                    lp_computed_style_free(pcs_ptr);
                }
            } else {
                lp_computed_style_free(pcs_ptr);
            }

            LpStyleQueryNode tqn;
            memset(&tqn, 0, sizeof(tqn));
            tqn.tag_kind = LP_TAG_KIND_RAW_TEXT;
            tqn.style_parent = &pq->qn;
            tqn.measure_ch = bc->tm ? layout_measure_ch : NULL;
            tqn.measure_ch_ctx = bc->tm;
            memset(pcs_ptr, 0, sizeof(*pcs_ptr));
            build_cascade(bc, sheet, &tqn, &ln->style, vp, pcs_ptr);
            LP_BC_CHECK_VOID(bc);
            LpLayoutNode *fn = alloc_layout_node(bc, doc, base_fsb - 1, LP_LN_TEXT);
            if (fn) {
                lp_computed_style_free(&fn->style);
                fn->style = *pcs_ptr;
                memset(pcs_ptr, 0, sizeof(*pcs_ptr));
                fn->style.display = LP_DISP_INLINE;
                fn->dom_parent = ln;
                fn->is_pseudo = true;
                fn->text = dup_cstr(bc, (ln->text && *ln->text) ? ln->text : "No file chosen");
                fn->display_text = build_transform(bc, fn->text, fn->style.text_transform);
                add_child(bc, ln, fn);
                LP_BC_CHECK_VOID(bc);
            } else {
                lp_computed_style_free(pcs_ptr);
            }
        }
        materialize_first_line_and_letter(bc, doc, sheet, vp, ln, &pq->qn, suppressed);
        LP_BC_CHECK_VOID(bc);
    }
    if (!suppressed && kind != LP_LN_TEXT) {
        lp_counter_state_pop_deeper_than(&bc->counters, depth);
    }
}

/* ==============================================================================================
 * M9b: In-Document SVG DOM url(#id) Reference Resolution (<clipPath>, <mask>, <filter>)
 * ============================================================================================== */

typedef struct {
    const char         *id;
    const LpLayoutNode *node;
    const LpElementValue *el;
    const char         *svg_kind;
} SvgDefEntry;

typedef struct {
    SvgDefEntry *items;
    size_t       count;
    size_t       cap;
} SvgDefTable;

static void svg_def_table_push(SvgDefTable *t, const char *id, const LpLayoutNode *node,
                               const LpElementValue *el, const char *svg_kind) {
    if (!id || !*id) return;
    /* DOM getElementById: first element in tree order wins */
    for (size_t i = 0; i < t->count; i++) {
        if (strcmp(t->items[i].id, id) == 0) return;
    }
    if (t->count >= 4096u) return;
    if (t->count >= t->cap) {
        size_t ncap = t->cap ? t->cap * 2u : 16u;
        SvgDefEntry *ni = (SvgDefEntry *)realloc(t->items, ncap * sizeof(SvgDefEntry));
        if (!ni) return;
        t->items = ni;
        t->cap = ncap;
    }
    t->items[t->count].id = id;
    t->items[t->count].node = node;
    t->items[t->count].el = el;
    t->items[t->count].svg_kind = svg_kind;
    t->count++;
}

static const SvgDefEntry *svg_def_table_find(const SvgDefTable *t, const char *id) {
    if (!t || !id || !*id) return NULL;
    for (size_t i = 0; i < t->count; i++) {
        if (strcmp(t->items[i].id, id) == 0) return &t->items[i];
    }
    return NULL;
}

static bool svg_ref_parse_num(const char *s, double *out) {
    if (!s) return false;
    while (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r') s++;
    if (!*s) return false;
    char *ep = NULL;
    double v = strtod(s, &ep);
    if (!ep || ep == s || !isfinite(v)) return false;
    *out = v;
    return true;
}

static bool svg_ref_parse_coord(const char *s, bool is_bbox, double ref_dim, double *out) {
    if (!s) return false;
    while (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r') s++;
    if (!*s) return false;
    char *ep = NULL;
    double v = strtod(s, &ep);
    if (!ep || ep == s || !isfinite(v)) return false;
    while (*ep == ' ' || *ep == '\t') ep++;
    if (*ep == '%') {
        *out = is_bbox ? (v * 0.01) : (v * 0.01 * ref_dim);
    } else {
        *out = v;
    }
    return true;
}

static size_t svg_ref_parse_num_list(const char *s, double *out, size_t max_n) {
    if (!s || max_n == 0) return 0;
    size_t n = 0;
    const char *p = s;
    while (*p && n < max_n) {
        while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == ',') p++;
        if (!*p) break;
        char *ep = NULL;
        double v = strtod(p, &ep);
        if (!ep || ep == p || !isfinite(v)) break;
        out[n++] = v;
        p = ep;
    }
    return n;
}

static void svg_ref_mat_mul(double out[6], const double a[6], const double b[6]) {
    double r[6];
    r[0] = a[0]*b[0] + a[2]*b[1];
    r[1] = a[1]*b[0] + a[3]*b[1];
    r[2] = a[0]*b[2] + a[2]*b[3];
    r[3] = a[1]*b[2] + a[3]*b[3];
    r[4] = a[0]*b[4] + a[2]*b[5] + a[4];
    r[5] = a[1]*b[4] + a[3]*b[5] + a[5];
    memcpy(out, r, sizeof(r));
}

static void svg_ref_parse_transform(const char *s, double m[6]) {
    if (!s || !*s) return;
    const char *p = s;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == ',') p++;
        if (!*p) break;
        const char *ns = p;
        while (*p && *p != '(' && *p != ' ' && *p != '\t') p++;
        size_t nlen = (size_t)(p - ns);
        while (*p == ' ' || *p == '\t') p++;
        if (*p != '(') break;
        p++;
        const char *as = p;
        while (*p && *p != ')') p++;
        if (*p != ')') break;
        size_t alen = (size_t)(p - as);
        p++;
        char abuf[256];
        if (alen >= sizeof(abuf)) alen = sizeof(abuf) - 1;
        memcpy(abuf, as, alen);
        abuf[alen] = '\0';
        double args[6] = {0};
        size_t na = svg_ref_parse_num_list(abuf, args, 6);
        double t[6] = {1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
        if (nlen == 9 && strncmp(ns, "translate", 9) == 0 && na >= 1) {
            t[4] = args[0];
            t[5] = (na >= 2) ? args[1] : 0.0;
        } else if (nlen == 5 && strncmp(ns, "scale", 5) == 0 && na >= 1) {
            t[0] = args[0];
            t[3] = (na >= 2) ? args[1] : args[0];
        } else if (nlen == 6 && strncmp(ns, "rotate", 6) == 0 && na >= 1) {
            double rad = args[0] * (3.14159265358979323846 / 180.0);
            double c = cos(rad), sn = sin(rad);
            if (na >= 3) {
                double t1[6] = {1, 0, 0, 1, args[1], args[2]};
                double r1[6] = {c, sn, -sn, c, 0, 0};
                double t2[6] = {1, 0, 0, 1, -args[1], -args[2]};
                svg_ref_mat_mul(t, t1, r1);
                svg_ref_mat_mul(t, t, t2);
            } else {
                t[0] = c; t[1] = sn; t[2] = -sn; t[3] = c;
            }
        } else if (nlen == 5 && strncmp(ns, "skewX", 5) == 0 && na >= 1) {
            t[2] = tan(args[0] * (3.14159265358979323846 / 180.0));
        } else if (nlen == 5 && strncmp(ns, "skewY", 5) == 0 && na >= 1) {
            t[1] = tan(args[0] * (3.14159265358979323846 / 180.0));
        } else if (nlen == 6 && strncmp(ns, "matrix", 6) == 0 && na == 6) {
            for (int k = 0; k < 6; k++) t[k] = args[k];
        } else {
            continue;
        }
        svg_ref_mat_mul(m, m, t);
    }
}

static bool svg_ref_append_shape_cmds(const LpElementValue *el, const char *sk,
                                      bool content_bbox, double ref_w, double ref_h,
                                      const double mat[6], LpClipCmdList *out) {
    if (!el || !sk || !out) return false;
    size_t start = out->count;
    bool ok = false;
    if (strcmp(sk, "rect") == 0) {
        double x = 0, y = 0, w = 0, h = 0, rx = -1, ry = -1;
        svg_ref_parse_coord(lp_element_attr(el, "x"), content_bbox, ref_w, &x);
        svg_ref_parse_coord(lp_element_attr(el, "y"), content_bbox, ref_h, &y);
        svg_ref_parse_coord(lp_element_attr(el, "width"), content_bbox, ref_w, &w);
        svg_ref_parse_coord(lp_element_attr(el, "height"), content_bbox, ref_h, &h);
        bool has_rx = svg_ref_parse_coord(lp_element_attr(el, "rx"), content_bbox, ref_w, &rx);
        bool has_ry = svg_ref_parse_coord(lp_element_attr(el, "ry"), content_bbox, ref_h, &ry);
        if (!has_rx && !has_ry) { rx = 0; ry = 0; }
        else if (has_rx && !has_ry) ry = rx;
        else if (!has_rx && has_ry) rx = ry;
        if (w > 0.0 && h > 0.0) {
            ok = lp_clip_cmd_list_append_rect(out, x, y, w, h, rx > 0.0 ? rx : 0.0, ry > 0.0 ? ry : 0.0, mat);
        }
    } else if (strcmp(sk, "circle") == 0) {
        double cx = 0, cy = 0, r = 0;
        svg_ref_parse_coord(lp_element_attr(el, "cx"), content_bbox, ref_w, &cx);
        svg_ref_parse_coord(lp_element_attr(el, "cy"), content_bbox, ref_h, &cy);
        svg_ref_parse_coord(lp_element_attr(el, "r"), content_bbox, sqrt(0.5 * (ref_w*ref_w + ref_h*ref_h)), &r);
        if (r > 0.0) ok = lp_clip_cmd_list_append_ellipse(out, cx, cy, r, r, mat);
    } else if (strcmp(sk, "ellipse") == 0) {
        double cx = 0, cy = 0, rx = 0, ry = 0;
        svg_ref_parse_coord(lp_element_attr(el, "cx"), content_bbox, ref_w, &cx);
        svg_ref_parse_coord(lp_element_attr(el, "cy"), content_bbox, ref_h, &cy);
        svg_ref_parse_coord(lp_element_attr(el, "rx"), content_bbox, ref_w, &rx);
        svg_ref_parse_coord(lp_element_attr(el, "ry"), content_bbox, ref_h, &ry);
        if (rx > 0.0 && ry > 0.0) ok = lp_clip_cmd_list_append_ellipse(out, cx, cy, rx, ry, mat);
    } else if (strcmp(sk, "polygon") == 0 || strcmp(sk, "polyline") == 0) {
        const char *pts_str = lp_element_attr(el, "points");
        if (pts_str && *pts_str) {
            double vals[1024];
            size_t nv = svg_ref_parse_num_list(pts_str, vals, 1024);
            size_t np = nv / 2u;
            if (np >= 2u) {
                ok = lp_clip_cmd_list_append_polygon(out, vals, np, strcmp(sk, "polygon") == 0, mat);
            }
        }
    } else if (strcmp(sk, "line") == 0) {
        double x1 = 0, y1 = 0, x2 = 0, y2 = 0;
        svg_ref_parse_coord(lp_element_attr(el, "x1"), content_bbox, ref_w, &x1);
        svg_ref_parse_coord(lp_element_attr(el, "y1"), content_bbox, ref_h, &y1);
        svg_ref_parse_coord(lp_element_attr(el, "x2"), content_bbox, ref_w, &x2);
        svg_ref_parse_coord(lp_element_attr(el, "y2"), content_bbox, ref_h, &y2);
        double pts[4] = {x1, y1, x2, y2};
        ok = lp_clip_cmd_list_append_polygon(out, pts, 2u, false, mat);
    } else if (strcmp(sk, "path") == 0) {
        const char *d = lp_element_attr(el, "d");
        if (d && *d) ok = lp_clip_cmd_list_append_svg_path_d(out, d, mat);
    }
    return ok && out->count > start;
}

static void svg_ref_collect_clip_shapes(const LpViewMirror *mirror, const LpLayoutNode *parent,
                                        bool is_bbox, double ref_w, double ref_h,
                                        const double parent_mat[6], int depth,
                                        LpClipCmdList *out_cmds, LpClipFillRule *out_fill_rule) {
    if (!parent || depth > 16) return;
    for (size_t i = 0; i < parent->child_count; i++) {
        const LpLayoutNode *c = parent->children[i];
        if (!c || c->id < 0 || c->is_pseudo) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, c->mirror_id);
        if (!mn || !mn->element) continue;
        const char *sk = lp_element_attr(mn->element, "svgKind");
        if (!sk) continue;
        double mat[6];
        memcpy(mat, parent_mat, sizeof(mat));
        svg_ref_parse_transform(lp_element_attr(mn->element, "transform"), mat);
        const char *cr = svg_pres_attr(mn->element, "clipRule", "clip-rule");
        if (cr && layout_streq_ci(cr, "evenodd")) *out_fill_rule = LP_CLIP_FILL_EVENODD;
        if (strcmp(sk, "group") == 0 || strcmp(sk, "g") == 0) {
            svg_ref_collect_clip_shapes(mirror, c, is_bbox, ref_w, ref_h, mat, depth + 1, out_cmds, out_fill_rule);
        } else {
            (void)svg_ref_append_shape_cmds(mn->element, sk, is_bbox, ref_w, ref_h, mat, out_cmds);
        }
    }
}

static bool svg_ref_compile_gradient(const LpViewMirror *mirror, const SvgDefEntry *ge,
                                     LpSvgMaskGradient *out) {
    if (!ge || !ge->el || !ge->node || !out) return false;
    memset(out, 0, sizeof(*out));
    out->is_radial = (strcmp(ge->svg_kind, "radialGradient") == 0);
    const char *gu = svg_pres_attr(ge->el, "gradientUnits", "gradient-units");
    out->units_bbox = !(gu && strcmp(gu, "userSpaceOnUse") == 0);
    const char *sm = svg_pres_attr(ge->el, "spreadMethod", "spread-method");
    if (sm && strcmp(sm, "reflect") == 0) out->spread = 1;
    else if (sm && strcmp(sm, "repeat") == 0) out->spread = 2;
    else out->spread = 0;

    if (!out->is_radial) {
        double x1 = 0.0, y1 = 0.0, x2 = out->units_bbox ? 1.0 : 100.0, y2 = 0.0;
        svg_ref_parse_coord(lp_element_attr(ge->el, "x1"), out->units_bbox, 1.0, &x1);
        svg_ref_parse_coord(lp_element_attr(ge->el, "y1"), out->units_bbox, 1.0, &y1);
        svg_ref_parse_coord(lp_element_attr(ge->el, "x2"), out->units_bbox, 1.0, &x2);
        svg_ref_parse_coord(lp_element_attr(ge->el, "y2"), out->units_bbox, 1.0, &y2);
        out->x1 = (float)x1; out->y1 = (float)y1; out->x2 = (float)x2; out->y2 = (float)y2;
    } else {
        double cx = 0.5, cy = 0.5, r = 0.5;
        svg_ref_parse_coord(lp_element_attr(ge->el, "cx"), out->units_bbox, 1.0, &cx);
        svg_ref_parse_coord(lp_element_attr(ge->el, "cy"), out->units_bbox, 1.0, &cy);
        svg_ref_parse_coord(lp_element_attr(ge->el, "r"), out->units_bbox, 1.0, &r);
        double fx = cx, fy = cy;
        svg_ref_parse_coord(lp_element_attr(ge->el, "fx"), out->units_bbox, 1.0, &fx);
        svg_ref_parse_coord(lp_element_attr(ge->el, "fy"), out->units_bbox, 1.0, &fy);
        out->cx = (float)cx; out->cy = (float)cy; out->r = (float)r;
        out->fx = (float)fx; out->fy = (float)fy;
    }

    float prev_off = 0.0f;
    for (size_t i = 0; i < ge->node->child_count && out->stop_count < LP_SVG_MASK_MAX_GRAD_STOPS; i++) {
        const LpLayoutNode *sc = ge->node->children[i];
        if (!sc || sc->id < 0 || sc->is_pseudo) continue;
        const LpMirrorNode *smn = lp_mirror_get(mirror, sc->mirror_id);
        if (!smn || !smn->element) continue;
        const char *sk = lp_element_attr(smn->element, "svgKind");
        if (!sk || strcmp(sk, "stop") != 0) continue;
        double off = 0.0;
        svg_ref_parse_coord(lp_element_attr(smn->element, "offset"), true, 1.0, &off);
        if (off < 0.0) off = 0.0; else if (off > 1.0) off = 1.0;
        if ((float)off < prev_off) off = (double)prev_off;
        prev_off = (float)off;

        uint32_t col = 0xFF000000u;
        const char *sc_attr = svg_pres_attr(smn->element, "stopColor", "stop-color");
        if (sc_attr && *sc_attr) {
            LpSvgPaint p;
            if (lpcss_parse_svg_paint_attr(sc_attr, sc->style.color, false, &p) && p.kind == LP_SVG_PAINT_COLOR) {
                col = p.color;
            }
        }
        double sop = 1.0;
        const char *so_attr = svg_pres_attr(smn->element, "stopOpacity", "stop-opacity");
        if (so_attr && *so_attr && svg_ref_parse_num(so_attr, &sop)) {
            if (sop < 0.0) sop = 0.0; else if (sop > 1.0) sop = 1.0;
        }
        uint32_t a8 = (uint32_t)floor(((double)((col >> 24) & 0xFFu)) * sop + 0.5);
        if (a8 > 255u) a8 = 255u;
        col = (col & 0x00FFFFFFu) | (a8 << 24);

        out->stops[out->stop_count].offset = (float)off;
        out->stops[out->stop_count].color = col;
        out->stop_count++;
    }
    return out->stop_count > 0;
}

static void svg_ref_collect_mask_shapes(const LpViewMirror *mirror, const SvgDefTable *grads,
                                        const LpLayoutNode *parent, bool content_bbox,
                                        double ref_w, double ref_h, const double parent_mat[6],
                                        double parent_opacity, int depth,
                                        LpSvgMaskShape **arr, uint32_t *count, uint32_t *cap) {
    if (!parent || depth > 16 || *count >= 256u) return;
    for (size_t i = 0; i < parent->child_count && *count < 256u; i++) {
        const LpLayoutNode *c = parent->children[i];
        if (!c || c->id < 0 || c->is_pseudo) continue;
        if (c->style.display == LP_DISP_NONE) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, c->mirror_id);
        if (!mn || !mn->element) continue;
        const char *sk = lp_element_attr(mn->element, "svgKind");
        if (!sk) continue;

        double mat[6];
        memcpy(mat, parent_mat, sizeof(mat));
        svg_ref_parse_transform(lp_element_attr(mn->element, "transform"), mat);

        double local_op = (double)c->style.opacity;
        const char *op_attr = lp_element_attr(mn->element, "opacity");
        if (op_attr && *op_attr && fabs(local_op - 1.0) < 1e-6) {
            double parsed_op = 1.0;
            if (svg_ref_parse_num(op_attr, &parsed_op)) {
                if (parsed_op < 0.0) parsed_op = 0.0; else if (parsed_op > 1.0) parsed_op = 1.0;
                local_op = parsed_op;
            }
        }
        double eff_op = parent_opacity * local_op;

        if (strcmp(sk, "group") == 0 || strcmp(sk, "g") == 0) {
            svg_ref_collect_mask_shapes(mirror, grads, c, content_bbox, ref_w, ref_h, mat, eff_op, depth + 1, arr, count, cap);
            continue;
        }
        if (strcmp(sk, "defs") == 0 || strcmp(sk, "linearGradient") == 0 || strcmp(sk, "radialGradient") == 0 ||
            strcmp(sk, "clipPath") == 0 || strcmp(sk, "mask") == 0 || strcmp(sk, "filter") == 0) {
            continue;
        }

        LpSvgMaskShape sh;
        memset(&sh, 0, sizeof(sh));
        if (!svg_ref_append_shape_cmds(mn->element, sk, content_bbox, ref_w, ref_h, mat, &sh.path)) {
            lp_clip_path_cmd_list_free(&sh.path);
            continue;
        }
        sh.even_odd = (c->style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD);
        sh.opacity = (float)eff_op;
        sh.fill_opacity = c->style.svg_fill_opacity;
        sh.stroke_opacity = c->style.svg_stroke_opacity;

        /* Fill paint (solid, currentColor, or url(#grad)) */
        if (c->style.svg_fill.kind == LP_SVG_PAINT_COLOR) {
            sh.has_fill = true;
            sh.fill_color = c->style.svg_fill.color;
        } else if (c->style.svg_fill.kind == LP_SVG_PAINT_CURRENT_COLOR) {
            sh.has_fill = true;
            sh.fill_color = c->style.color;
        } else if (c->style.svg_fill.kind == LP_SVG_PAINT_URL) {
            const SvgDefEntry *ge = svg_def_table_find(grads, c->style.svg_fill.url_id);
            if (ge && svg_ref_compile_gradient(mirror, ge, &sh.fill_grad)) {
                sh.has_fill = true;
                sh.has_fill_grad = true;
            } else if (c->style.svg_fill.has_fallback) {
                sh.has_fill = true;
                sh.fill_color = c->style.svg_fill.fallback_current_color ? c->style.color : c->style.svg_fill.color;
            }
        }

        /* Stroke paint */
        if (c->style.svg_stroke.kind == LP_SVG_PAINT_COLOR || c->style.svg_stroke.kind == LP_SVG_PAINT_CURRENT_COLOR) {
            float sw = lpcss_resolve_svg_stroke_width(c->style.svg_stroke_width, NULL);
            if (sw > 0.0f) {
                sh.has_stroke = true;
                sh.stroke_color = (c->style.svg_stroke.kind == LP_SVG_PAINT_CURRENT_COLOR)
                                  ? c->style.color : c->style.svg_stroke.color;
                sh.stroke_width = sw;
            }
        }

        if (*count >= *cap) {
            uint32_t ncap = *cap ? (*cap * 2u) : 8u;
            LpSvgMaskShape *na = (LpSvgMaskShape *)realloc(*arr, (size_t)ncap * sizeof(LpSvgMaskShape));
            if (!na) {
                lp_clip_path_cmd_list_free(&sh.path);
                return;
            }
            *arr = na;
            *cap = ncap;
        }
        (*arr)[(*count)++] = sh;
    }
}

static void svg_ref_copy_name(const char *src, char dst[LP_SVG_FILTER_NAME_CAP]) {
    dst[0] = '\0';
    if (!src || !*src) return;
    size_t len = strlen(src);
    if (len >= LP_SVG_FILTER_NAME_CAP) len = LP_SVG_FILTER_NAME_CAP - 1;
    memcpy(dst, src, len);
    dst[len] = '\0';
}

static void svg_ref_compile_transfer_func(const LpElementValue *el, LpSvgFeTransferFunc *fn) {
    memset(fn, 0, sizeof(*fn));
    fn->type = LP_FE_FUNC_IDENTITY;
    fn->slope = 1.0f;
    fn->amplitude = 1.0f;
    fn->exponent = 1.0f;
    if (!el) return;
    const char *tp = lp_element_attr(el, "type");
    if (tp) {
        if (strcmp(tp, "table") == 0) fn->type = LP_FE_FUNC_TABLE;
        else if (strcmp(tp, "discrete") == 0) fn->type = LP_FE_FUNC_DISCRETE;
        else if (strcmp(tp, "linear") == 0) fn->type = LP_FE_FUNC_LINEAR;
        else if (strcmp(tp, "gamma") == 0) fn->type = LP_FE_FUNC_GAMMA;
    }
    double v = 0.0;
    if (svg_ref_parse_num(lp_element_attr(el, "slope"), &v)) fn->slope = (float)v;
    if (svg_ref_parse_num(lp_element_attr(el, "intercept"), &v)) fn->intercept = (float)v;
    if (svg_ref_parse_num(lp_element_attr(el, "amplitude"), &v)) fn->amplitude = (float)v;
    if (svg_ref_parse_num(lp_element_attr(el, "exponent"), &v)) fn->exponent = (float)v;
    if (svg_ref_parse_num(lp_element_attr(el, "offset"), &v)) fn->offset = (float)v;
    const char *tv = svg_pres_attr(el, "tableValues", "table-values");
    if (tv && *tv) {
        double tmp[LP_SVG_FILTER_MAX_TABLE];
        size_t nt = svg_ref_parse_num_list(tv, tmp, LP_SVG_FILTER_MAX_TABLE);
        for (size_t k = 0; k < nt; k++) fn->table[k] = (float)tmp[k];
        fn->table_count = (uint8_t)nt;
    }
}

static LpSvgFilterDef *svg_ref_compile_filter(const LpViewMirror *mirror, const SvgDefEntry *fe,
                                              float box_w, float box_h) {
    if (!fe || !fe->el || !fe->node) return NULL;
    LpSvgFilterDef *def = (LpSvgFilterDef *)calloc(1, sizeof(*def));
    if (!def) return NULL;
    def->resolved = true;
    def->linear_rgb = true; /* SVG Filter Effects 1 default: linearRGB */
    const char *cif = svg_pres_attr(fe->el, "colorInterpolationFilters", "color-interpolation-filters");
    if (cif && layout_streq_ci(cif, "sRGB")) def->linear_rgb = false;
    const char *pu = svg_pres_attr(fe->el, "primitiveUnits", "primitive-units");
    def->prim_units_bbox = (pu && strcmp(pu, "objectBoundingBox") == 0);
    def->box_w = box_w;
    def->box_h = box_h;

    LpSvgFilterPrim tmp_prims[LP_SVG_FILTER_MAX_PRIMS];
    uint8_t pcount = 0;

    for (size_t i = 0; i < fe->node->child_count && pcount < LP_SVG_FILTER_MAX_PRIMS; i++) {
        const LpLayoutNode *pc = fe->node->children[i];
        if (!pc || pc->id < 0 || pc->is_pseudo) continue;
        const LpMirrorNode *pmn = lp_mirror_get(mirror, pc->mirror_id);
        if (!pmn || !pmn->element) continue;
        const LpElementValue *pel = pmn->element;
        const char *sk = lp_element_attr(pel, "svgKind");
        if (!sk) continue;

        LpSvgFilterPrim pr;
        memset(&pr, 0, sizeof(pr));
        svg_ref_copy_name(lp_element_attr(pel, "in"), pr.in1);
        svg_ref_copy_name(lp_element_attr(pel, "in2"), pr.in2);
        svg_ref_copy_name(lp_element_attr(pel, "result"), pr.result);
        const char *pcif = svg_pres_attr(pel, "colorInterpolationFilters", "color-interpolation-filters");
        if (pcif) {
            if (layout_streq_ci(pcif, "sRGB")) pr.cif_mode = 1;
            else if (layout_streq_ci(pcif, "linearRGB")) pr.cif_mode = 2;
        }

        if (strcmp(sk, "feGaussianBlur") == 0) {
            pr.kind = LP_FE_GAUSSIAN_BLUR;
            pr.edge_mode = LP_FE_EDGE_NONE;
            const char *sd = svg_pres_attr(pel, "stdDeviation", "std-deviation");
            if (sd && *sd) {
                double vals[2] = {0, 0};
                size_t nv = svg_ref_parse_num_list(sd, vals, 2);
                if (nv >= 1) {
                    pr.std_x = (float)fmax(0.0, vals[0]);
                    pr.std_y = (float)fmax(0.0, (nv >= 2) ? vals[1] : vals[0]);
                }
            }
            const char *em = svg_pres_attr(pel, "edgeMode", "edge-mode");
            if (em) {
                if (strcmp(em, "duplicate") == 0) pr.edge_mode = LP_FE_EDGE_DUPLICATE;
                else if (strcmp(em, "wrap") == 0) pr.edge_mode = LP_FE_EDGE_WRAP;
            }
        } else if (strcmp(sk, "feOffset") == 0) {
            pr.kind = LP_FE_OFFSET;
            double v = 0.0;
            if (svg_ref_parse_num(lp_element_attr(pel, "dx"), &v)) pr.dx = (float)v;
            if (svg_ref_parse_num(lp_element_attr(pel, "dy"), &v)) pr.dy = (float)v;
        } else if (strcmp(sk, "feColorMatrix") == 0) {
            pr.kind = LP_FE_COLOR_MATRIX;
            /* Identity default */
            pr.matrix[0] = 1.0f; pr.matrix[6] = 1.0f; pr.matrix[12] = 1.0f; pr.matrix[18] = 1.0f;
            const char *tp = lp_element_attr(pel, "type");
            const char *vals_s = lp_element_attr(pel, "values");
            if (!tp || strcmp(tp, "matrix") == 0) {
                double mv[20];
                if (vals_s && svg_ref_parse_num_list(vals_s, mv, 20) == 20) {
                    for (int k = 0; k < 20; k++) pr.matrix[k] = (float)mv[k];
                }
            } else if (strcmp(tp, "saturate") == 0) {
                double s = 1.0;
                if (vals_s) svg_ref_parse_num(vals_s, &s);
                pr.matrix[0] = (float)(0.213 + 0.787 * s); pr.matrix[1] = (float)(0.715 - 0.715 * s); pr.matrix[2] = (float)(0.072 - 0.072 * s);
                pr.matrix[5] = (float)(0.213 - 0.213 * s); pr.matrix[6] = (float)(0.715 + 0.285 * s); pr.matrix[7] = (float)(0.072 - 0.072 * s);
                pr.matrix[10] = (float)(0.213 - 0.213 * s); pr.matrix[11] = (float)(0.715 - 0.715 * s); pr.matrix[12] = (float)(0.072 + 0.928 * s);
            } else if (strcmp(tp, "hueRotate") == 0) {
                double deg = 0.0;
                if (vals_s) svg_ref_parse_num(vals_s, &deg);
                double rad = deg * (3.14159265358979323846 / 180.0);
                double c = cos(rad), sn = sin(rad);
                pr.matrix[0]  = (float)(0.213 + c*0.787 - sn*0.213); pr.matrix[1]  = (float)(0.715 - c*0.715 - sn*0.715); pr.matrix[2]  = (float)(0.072 - c*0.072 + sn*0.928);
                pr.matrix[5]  = (float)(0.213 - c*0.213 + sn*0.143); pr.matrix[6]  = (float)(0.715 + c*0.285 + sn*0.140); pr.matrix[7]  = (float)(0.072 - c*0.072 - sn*0.283);
                pr.matrix[10] = (float)(0.213 - c*0.213 - sn*0.787); pr.matrix[11] = (float)(0.715 - c*0.715 + sn*0.715); pr.matrix[12] = (float)(0.072 + c*0.928 + sn*0.072);
            } else if (strcmp(tp, "luminanceToAlpha") == 0) {
                memset(pr.matrix, 0, sizeof(pr.matrix));
                pr.matrix[15] = 0.2125f; pr.matrix[16] = 0.7154f; pr.matrix[17] = 0.0721f;
            }
        } else if (strcmp(sk, "feDropShadow") == 0) {
            pr.kind = LP_FE_DROP_SHADOW;
            pr.dx = 2.0f; pr.dy = 2.0f; pr.std_x = 2.0f; pr.std_y = 2.0f;
            pr.flood_color = 0xFF000000u; pr.flood_opacity = 1.0f;
            double v = 0.0;
            if (svg_ref_parse_num(lp_element_attr(pel, "dx"), &v)) pr.dx = (float)v;
            if (svg_ref_parse_num(lp_element_attr(pel, "dy"), &v)) pr.dy = (float)v;
            const char *sd = svg_pres_attr(pel, "stdDeviation", "std-deviation");
            if (sd && *sd) {
                double vals[2] = {0, 0};
                size_t nv = svg_ref_parse_num_list(sd, vals, 2);
                if (nv >= 1) {
                    pr.std_x = (float)fmax(0.0, vals[0]);
                    pr.std_y = (float)fmax(0.0, (nv >= 2) ? vals[1] : vals[0]);
                }
            }
            const char *fc = svg_pres_attr(pel, "floodColor", "flood-color");
            if (fc && *fc) {
                LpSvgPaint p;
                if (lpcss_parse_svg_paint_attr(fc, pc->style.color, false, &p) && p.kind == LP_SVG_PAINT_COLOR) {
                    pr.flood_color = p.color;
                }
            }
            const char *fo = svg_pres_attr(pel, "floodOpacity", "flood-opacity");
            if (fo && *fo && svg_ref_parse_num(fo, &v)) pr.flood_opacity = (float)fmax(0.0, fmin(1.0, v));
        } else if (strcmp(sk, "feFlood") == 0) {
            pr.kind = LP_FE_FLOOD;
            pr.flood_color = 0xFF000000u; pr.flood_opacity = 1.0f;
            const char *fc = svg_pres_attr(pel, "floodColor", "flood-color");
            if (fc && *fc) {
                LpSvgPaint p;
                if (lpcss_parse_svg_paint_attr(fc, pc->style.color, false, &p) && p.kind == LP_SVG_PAINT_COLOR) {
                    pr.flood_color = p.color;
                }
            }
            double v = 1.0;
            const char *fo = svg_pres_attr(pel, "floodOpacity", "flood-opacity");
            if (fo && *fo && svg_ref_parse_num(fo, &v)) pr.flood_opacity = (float)fmax(0.0, fmin(1.0, v));
        } else if (strcmp(sk, "feComposite") == 0) {
            pr.kind = LP_FE_COMPOSITE;
            pr.comp_op = LP_FE_COMP_OVER;
            const char *op_s = lp_element_attr(pel, "operator");
            if (op_s) {
                if (strcmp(op_s, "in") == 0) pr.comp_op = LP_FE_COMP_IN;
                else if (strcmp(op_s, "out") == 0) pr.comp_op = LP_FE_COMP_OUT;
                else if (strcmp(op_s, "atop") == 0) pr.comp_op = LP_FE_COMP_ATOP;
                else if (strcmp(op_s, "xor") == 0) pr.comp_op = LP_FE_COMP_XOR;
                else if (strcmp(op_s, "lighter") == 0) pr.comp_op = LP_FE_COMP_LIGHTER;
                else if (strcmp(op_s, "arithmetic") == 0) pr.comp_op = LP_FE_COMP_ARITHMETIC;
            }
            double v = 0.0;
            if (svg_ref_parse_num(lp_element_attr(pel, "k1"), &v)) pr.k1 = (float)v;
            if (svg_ref_parse_num(lp_element_attr(pel, "k2"), &v)) pr.k2 = (float)v;
            if (svg_ref_parse_num(lp_element_attr(pel, "k3"), &v)) pr.k3 = (float)v;
            if (svg_ref_parse_num(lp_element_attr(pel, "k4"), &v)) pr.k4 = (float)v;
        } else if (strcmp(sk, "feBlend") == 0) {
            pr.kind = LP_FE_BLEND;
            pr.blend_mode = LP_FE_BLEND_NORMAL;
            const char *ms = lp_element_attr(pel, "mode");
            if (ms) {
                if (strcmp(ms, "multiply") == 0) pr.blend_mode = LP_FE_BLEND_MULTIPLY;
                else if (strcmp(ms, "screen") == 0) pr.blend_mode = LP_FE_BLEND_SCREEN;
                else if (strcmp(ms, "overlay") == 0) pr.blend_mode = LP_FE_BLEND_OVERLAY;
                else if (strcmp(ms, "darken") == 0) pr.blend_mode = LP_FE_BLEND_DARKEN;
                else if (strcmp(ms, "lighten") == 0) pr.blend_mode = LP_FE_BLEND_LIGHTEN;
                else if (strcmp(ms, "color-dodge") == 0) pr.blend_mode = LP_FE_BLEND_COLOR_DODGE;
                else if (strcmp(ms, "color-burn") == 0) pr.blend_mode = LP_FE_BLEND_COLOR_BURN;
                else if (strcmp(ms, "hard-light") == 0) pr.blend_mode = LP_FE_BLEND_HARD_LIGHT;
                else if (strcmp(ms, "soft-light") == 0) pr.blend_mode = LP_FE_BLEND_SOFT_LIGHT;
                else if (strcmp(ms, "difference") == 0) pr.blend_mode = LP_FE_BLEND_DIFFERENCE;
                else if (strcmp(ms, "exclusion") == 0) pr.blend_mode = LP_FE_BLEND_EXCLUSION;
            }
        } else if (strcmp(sk, "feMerge") == 0) {
            pr.kind = LP_FE_MERGE;
            for (size_t mi = 0; mi < pc->child_count && pr.merge_count < LP_SVG_FILTER_MAX_MERGE; mi++) {
                const LpLayoutNode *mc = pc->children[mi];
                if (!mc || mc->id < 0 || mc->is_pseudo) continue;
                const LpMirrorNode *mmn = lp_mirror_get(mirror, mc->mirror_id);
                if (!mmn || !mmn->element) continue;
                const char *msk = lp_element_attr(mmn->element, "svgKind");
                if (!msk || strcmp(msk, "feMergeNode") != 0) continue;
                svg_ref_copy_name(lp_element_attr(mmn->element, "in"), pr.merge_ins[pr.merge_count]);
                pr.merge_count++;
            }
        } else if (strcmp(sk, "feComponentTransfer") == 0) {
            pr.kind = LP_FE_COMPONENT_TRANSFER;
            for (int c = 0; c < 4; c++) {
                pr.funcs[c].type = LP_FE_FUNC_IDENTITY;
                pr.funcs[c].slope = 1.0f;
                pr.funcs[c].amplitude = 1.0f;
                pr.funcs[c].exponent = 1.0f;
            }
            for (size_t fi = 0; fi < pc->child_count; fi++) {
                const LpLayoutNode *fc = pc->children[fi];
                if (!fc || fc->id < 0 || fc->is_pseudo) continue;
                const LpMirrorNode *fmn = lp_mirror_get(mirror, fc->mirror_id);
                if (!fmn || !fmn->element) continue;
                const char *fsk = lp_element_attr(fmn->element, "svgKind");
                if (!fsk) continue;
                int ch = -1;
                if (strcmp(fsk, "feFuncR") == 0) ch = 0;
                else if (strcmp(fsk, "feFuncG") == 0) ch = 1;
                else if (strcmp(fsk, "feFuncB") == 0) ch = 2;
                else if (strcmp(fsk, "feFuncA") == 0) ch = 3;
                if (ch >= 0) svg_ref_compile_transfer_func(fmn->element, &pr.funcs[ch]);
            }
        } else if (strcmp(sk, "feMorphology") == 0) {
            pr.kind = LP_FE_MORPHOLOGY;
            const char *op_s = lp_element_attr(pel, "operator");
            pr.morph_dilate = (op_s && strcmp(op_s, "dilate") == 0);
            const char *rs = lp_element_attr(pel, "radius");
            if (rs && *rs) {
                double vals[2] = {0, 0};
                size_t nv = svg_ref_parse_num_list(rs, vals, 2);
                if (nv >= 1) {
                    pr.morph_rx = (float)fmax(0.0, vals[0]);
                    pr.morph_ry = (float)fmax(0.0, (nv >= 2) ? vals[1] : vals[0]);
                }
            }
        } else {
            continue;
        }

        tmp_prims[pcount++] = pr;
    }

    if (pcount > 0) {
        def->prims = (LpSvgFilterPrim *)malloc((size_t)pcount * sizeof(LpSvgFilterPrim));
        if (!def->prims) {
            free(def);
            return NULL;
        }
        memcpy(def->prims, tmp_prims, (size_t)pcount * sizeof(LpSvgFilterPrim));
        def->prim_count = pcount;
    }
    return def;
}

static void resolve_svg_filter_list(const LpViewMirror *mirror, const SvgDefTable *filters,
                                    LpFilterList *list, float box_w, float box_h) {
    if (!list || list->count == 0) return;
    uint8_t n = list->count > LP_FILTER_MAX_OPS ? LP_FILTER_MAX_OPS : list->count;
    for (uint8_t i = 0; i < n; i++) {
        LpFilterOp *op = &list->ops[i];
        if (op->kind != LP_FILTER_SVG_URL) continue;
        lp_svg_filter_def_free(op->svg_def);
        op->svg_def = NULL;
        const SvgDefEntry *fe = svg_def_table_find(filters, op->url_id);
        if (fe) {
            op->svg_def = svg_ref_compile_filter(mirror, fe, box_w, box_h);
        }
    }
}

static void resolve_svg_dom_refs(LpStyledDocument *doc, const LpViewMirror *mirror) {
    if (!doc || !mirror || doc->node_count == 0) return;

    /* Fast check: does any node reference an SVG #id? */
    bool any_ref = false;
    for (size_t i = 0; i < doc->node_count && !any_ref; i++) {
        const LpComputedStyle *st = &doc->all_nodes[i]->style;
        if (st->clip_path.active && st->clip_path.shape == LP_CLIP_SHAPE_URL) {
            any_ref = true; break;
        }
        if (st->mask.active) {
            uint8_t mn = st->mask.image_count < LP_MASK_MAX_LAYERS ? st->mask.image_count : LP_MASK_MAX_LAYERS;
            for (uint8_t k = 0; k < mn; k++) {
                if (st->mask.images[k].kind == LP_MASK_IMG_URL &&
                    st->mask.images[k].url && st->mask.images[k].url[0] == '#') {
                    any_ref = true; break;
                }
            }
        }
        for (uint8_t k = 0; k < st->filter.count && k < LP_FILTER_MAX_OPS && !any_ref; k++) {
            if (st->filter.ops[k].kind == LP_FILTER_SVG_URL) any_ref = true;
        }
        for (uint8_t k = 0; k < st->backdrop_filter.count && k < LP_FILTER_MAX_OPS && !any_ref; k++) {
            if (st->backdrop_filter.ops[k].kind == LP_FILTER_SVG_URL) any_ref = true;
        }
    }
    if (!any_ref) return;

    /* Index all in-document SVG definitions (including inside display:none <svg> containers). */
    SvgDefTable clip_defs = {0}, mask_defs = {0}, filter_defs = {0}, grad_defs = {0};
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpLayoutNode *n = doc->all_nodes[i];
        if (!n || n->id < 0 || n->is_pseudo) continue;
        const LpMirrorNode *mn = lp_mirror_get(mirror, n->mirror_id);
        if (!mn || !mn->element) continue;
        const char *sk = lp_element_attr(mn->element, "svgKind");
        if (!sk) continue;
        const char *id = lp_element_attr(mn->element, "id");
        if (!id || !*id) continue;
        if (strcmp(sk, "clipPath") == 0) {
            svg_def_table_push(&clip_defs, id, n, mn->element, sk);
        } else if (strcmp(sk, "mask") == 0) {
            svg_def_table_push(&mask_defs, id, n, mn->element, sk);
        } else if (strcmp(sk, "filter") == 0) {
            svg_def_table_push(&filter_defs, id, n, mn->element, sk);
        } else if (strcmp(sk, "linearGradient") == 0 || strcmp(sk, "radialGradient") == 0) {
            svg_def_table_push(&grad_defs, id, n, mn->element, sk);
        }
    }

    /* Resolve every node's SVG url(#id) references. */
    for (size_t i = 0; i < doc->node_count; i++) {
        LpLayoutNode *n = doc->all_nodes[i];
        if (!n) continue;
        LpComputedStyle *st = &n->style;

        /* 1. clip-path: url(#id) */
        if (st->clip_path.active && st->clip_path.shape == LP_CLIP_SHAPE_URL) {
            lp_clip_svg_def_free(st->clip_path.svg_def);
            st->clip_path.svg_def = NULL;
            const SvgDefEntry *ce = svg_def_table_find(&clip_defs, st->clip_path.url_id);
            if (!ce) {
                /* Chrome 159 ground truth: clip-path: url(#missing) renders UNCLIPPED */
                st->clip_path.active = false;
            } else {
                LpClipSvgDef *cdef = (LpClipSvgDef *)calloc(1, sizeof(*cdef));
                if (cdef) {
                    cdef->resolved = true;
                    cdef->transform[0] = 1.0;
                    cdef->transform[3] = 1.0;
                    const char *cpu = svg_pres_attr(ce->el, "clipPathUnits", "clip-path-units");
                    cdef->object_bbox = (cpu && strcmp(cpu, "objectBoundingBox") == 0);
                    const char *cr = svg_pres_attr(ce->el, "clipRule", "clip-rule");
                    if (cr && layout_streq_ci(cr, "evenodd")) cdef->fill_rule = LP_CLIP_FILL_EVENODD;
                    double ident[6] = {1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
                    svg_ref_parse_transform(lp_element_attr(ce->el, "transform"), ident);
                    LpClipCmdList clist;
                    memset(&clist, 0, sizeof(clist));
                    svg_ref_collect_clip_shapes(mirror, ce->node, cdef->object_bbox,
                                                (double)n->width, (double)n->height,
                                                ident, 0, &clist, &cdef->fill_rule);
                    cdef->cmds = clist.cmds;
                    cdef->cmd_count = clist.count;
                    st->clip_path.svg_def = cdef;
                    st->clip_path.active = true;
                }
            }
        }

        /* 2. mask / mask-image: url(#id) */
        if (st->mask.active) {
            uint8_t mn = st->mask.image_count < LP_MASK_MAX_LAYERS ? st->mask.image_count : LP_MASK_MAX_LAYERS;
            for (uint8_t k = 0; k < mn; k++) {
                LpMaskImageLayer *ml = &st->mask.images[k];
                if (ml->kind != LP_MASK_IMG_URL || !ml->url || ml->url[0] != '#') continue;
                lp_svg_mask_def_free(ml->svg_mask);
                ml->svg_mask = NULL;
                const SvgDefEntry *me = svg_def_table_find(&mask_defs, ml->url + 1);
                if (!me) continue; /* unresolved #missing => transparent (masked out) */
                LpSvgMaskDef *mdef = (LpSvgMaskDef *)calloc(1, sizeof(*mdef));
                if (!mdef) continue;
                mdef->resolved = true;
                const char *mu = svg_pres_attr(me->el, "maskUnits", "mask-units");
                mdef->mask_units_bbox = !(mu && strcmp(mu, "userSpaceOnUse") == 0);
                const char *mcu = svg_pres_attr(me->el, "maskContentUnits", "mask-content-units");
                mdef->content_units_bbox = (mcu && strcmp(mcu, "objectBoundingBox") == 0);
                const char *mt = svg_pres_attr(me->el, "maskType", "mask-type");
                mdef->mask_type_alpha = (me->node->style.mask_type == LP_MASK_TYPE_ALPHA) ||
                                        (mt && layout_streq_ci(mt, "alpha"));

                double rx = mdef->mask_units_bbox ? -0.1 : -0.1 * (double)n->width;
                double ry = mdef->mask_units_bbox ? -0.1 : -0.1 * (double)n->height;
                double rw = mdef->mask_units_bbox ?  1.2 :  1.2 * (double)n->width;
                double rh = mdef->mask_units_bbox ?  1.2 :  1.2 * (double)n->height;
                svg_ref_parse_coord(lp_element_attr(me->el, "x"), mdef->mask_units_bbox, (double)n->width, &rx);
                svg_ref_parse_coord(lp_element_attr(me->el, "y"), mdef->mask_units_bbox, (double)n->height, &ry);
                svg_ref_parse_coord(lp_element_attr(me->el, "width"), mdef->mask_units_bbox, (double)n->width, &rw);
                svg_ref_parse_coord(lp_element_attr(me->el, "height"), mdef->mask_units_bbox, (double)n->height, &rh);
                mdef->region_x = (float)rx; mdef->region_y = (float)ry;
                mdef->region_w = (float)rw; mdef->region_h = (float)rh;

                double ident[6] = {1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
                uint32_t scap = 0;
                svg_ref_collect_mask_shapes(mirror, &grad_defs, me->node, mdef->content_units_bbox,
                                            (double)n->width, (double)n->height, ident, 1.0, 0,
                                            &mdef->shapes, &mdef->shape_count, &scap);
                ml->svg_mask = mdef;
            }
        }

        /* 3. filter & backdrop-filter: url(#id) */
        resolve_svg_filter_list(mirror, &filter_defs, &st->filter, n->width, n->height);
        resolve_svg_filter_list(mirror, &filter_defs, &st->backdrop_filter, n->width, n->height);
    }

    free(clip_defs.items);
    free(mask_defs.items);
    free(filter_defs.items);
    free(grad_defs.items);
}

static void build_and_layout(BuildControl *bc, LpStyledDocument *doc,
                                    const LpViewMirror *mirror,
                                    const LpCssStylesheet *sheet,
                                    LpTextMeasurer *measurer,
                                    LpViewport vp,
                                    const LpInteractionState *inter) {
    clear_doc_nodes(doc);
    lp_counter_state_free(&bc->counters);
    lp_counter_state_init(&bc->counters);
    lp_counter_style_registry_free(&bc->counter_styles);
    lp_counter_style_registry_init(&bc->counter_styles);
    if (sheet && sheet->counter_style_count > 0u) {
        if (!lpcss_build_counter_style_registry(sheet, vp, &bc->counter_styles)) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
    }

    struct LpRootQueryContext *queries=build_calloc(bc,1,sizeof(*queries));
    if (!queries) return;
    doc->root_context=queries;
    queries->document.tag_kind=LP_TAG_KIND_DOCUMENT;
    queries->html=(LpStyleQueryNode){.tag_kind=LP_TAG_KIND_HTML,.style_parent=&queries->document,.standard_attribute_query=root_standard_attribute,.directionality=inter?inter->root_directionality:LP_DIR_INHERIT,.measure_ch=bc->tm?layout_measure_ch:NULL,.measure_ch_ctx=bc->tm};
    if (bc->vt_state && bc->vt_state->active) {
        queries->html.vt_active = true;
        queries->html.vt_active_types = bc->vt_state->types;
        queries->html.vt_active_type_count = bc->vt_state->type_count;
    }
    queries->body=(LpStyleQueryNode){.tag_kind=LP_TAG_KIND_BODY,.style_parent=&queries->html,.standard_attribute_query=root_standard_attribute,.measure_ch=bc->tm?layout_measure_ch:NULL,.measure_ch_ctx=bc->tm};
    queries->mount=(LpStyleQueryNode){.tag_kind=LP_TAG_KIND_DIV,.style_parent=&queries->body,.standard_attribute_query=root_standard_attribute,.measure_ch=bc->tm?layout_measure_ch:NULL,.measure_ch_ctx=bc->tm};
    queries->document_children[0]=&queries->html;
    queries->document.children=queries->document_children;queries->document.child_count=1;
    queries->html_children[0]=NULL;queries->html_children[1]=&queries->body;
    queries->html.children=queries->html_children;queries->html.child_count=2;
    queries->body_children[0]=&queries->mount;queries->body_children[1]=NULL;queries->body_children[2]=NULL;
    queries->body.children=queries->body_children;queries->body.child_count=3;

    size_t rcnt=mirror?mirror->root_count:0;
    queries->root_count=rcnt;
    queries->roots=rcnt?build_calloc(bc,rcnt,sizeof(*queries->roots)):NULL;
    if (rcnt && !queries->roots) return;
    queries->root_elements=rcnt?build_calloc(bc,rcnt,sizeof(*queries->root_elements)):NULL;
    if (rcnt && !queries->root_elements) return;
    size_t elements=0;
    for(size_t i=0;i<rcnt;i++){
        build_pre_query_rec(bc,mirror,inter,mirror->root_ids[i],&queries->mount,&queries->roots[i]);
        LP_BC_CHECK_VOID(bc);
        if(!queries->roots[i].valid){build_fail(bc,LP_NATIVE_INVALID_INPUT);return;}
        queries->mount.pseudo_flags|=queries->roots[i].qn.pseudo_flags&(LP_PSEUDO_HOVER|LP_PSEUDO_ACTIVE);
        if(queries->roots[i].qn.tag_kind!=LP_TAG_KIND_RAW_TEXT)queries->root_elements[elements++]=&queries->roots[i].qn;
    }
    queries->mount.children=elements?queries->root_elements:NULL;queries->mount.child_count=elements;
    queries->body.pseudo_flags=queries->html.pseudo_flags=queries->mount.pseudo_flags;

    LpLayoutNode *root=alloc_layout_node(bc,doc,-1,LP_LN_BOX);
    if (!root) return;
    doc->root=root;
    LpLayoutNode *html=alloc_layout_node(bc,doc,-2,LP_LN_BOX);
    if (!html) return;
    LpLayoutNode *body=alloc_layout_node(bc,doc,-3,LP_LN_BOX);
    if (!body) return;
    LpLayoutNode *mount=alloc_layout_node(bc,doc,-4,LP_LN_BOX);
    if (!mount) return;
    html->dom_parent=root;body->dom_parent=html;mount->dom_parent=body;
    html->query_node=&queries->html;body->query_node=&queries->body;mount->query_node=&queries->mount;
    /* The viewport is a host box, not an author CSS element. HTML starts at
     * initial inheritance while its selector parent remains the document. */
    bc->node_id=root->id;build_cascade(bc,NULL,&queries->document,NULL,vp,&root->style);
    LP_BC_CHECK_VOID(bc);
    bc->node_id=html->id;build_cascade(bc,sheet,&queries->html,NULL,vp,&html->style);
    LP_BC_CHECK_VOID(bc);
    {
        LpCssQueryContainer *c=&queries->html_container;
        memset(c,0,sizeof(*c));
        c->type=html->style.container_type;
        c->name_count=html->style.container_name_count;
        c->names=html->style.container_names;
        c->font_size=html->style.font_size;
        c->root_font_size=html->style.root_font_size>0.0f?html->style.root_font_size:16.0f;
        c->computed_style=&html->style;
        if(c->type!=LP_CONTAINER_NORMAL&&bc->cq_in){
            for(size_t i=0;i<bc->cq_in->count;i++)if(bc->cq_in->items[i].id==html->id){
                c->size_known=((c->type&LP_CONTAINER_SIZE_MASK)!=0u);c->content_width=bc->cq_in->items[i].w;c->content_height=bc->cq_in->items[i].h;
                c->scroll_state_known=bc->cq_in->items[i].scroll_state_known;c->stuck_edges=bc->cq_in->items[i].stuck_edges;c->scrollable_edges=bc->cq_in->items[i].scrollable_edges;c->snapped_axes=bc->cq_in->items[i].snapped_axes;break;
            }
        }
        queries->html.query_container=c;
    }
    compute_selection_style(bc, html, NULL, sheet, vp, &queries->html);
    LP_BC_CHECK_VOID(bc);
    bc->node_id=body->id;build_cascade(bc,sheet,&queries->body,&html->style,vp,&body->style);
    LP_BC_CHECK_VOID(bc);
    {
        LpCssQueryContainer *c=&queries->body_container;
        memset(c,0,sizeof(*c));
        c->type=body->style.container_type;
        c->name_count=body->style.container_name_count;
        c->names=body->style.container_names;
        c->font_size=body->style.font_size;
        c->root_font_size=body->style.root_font_size>0.0f?body->style.root_font_size:16.0f;
        c->computed_style=&body->style;
        if(c->type!=LP_CONTAINER_NORMAL&&bc->cq_in){
            for(size_t i=0;i<bc->cq_in->count;i++)if(bc->cq_in->items[i].id==body->id){
                c->size_known=((c->type&LP_CONTAINER_SIZE_MASK)!=0u);c->content_width=bc->cq_in->items[i].w;c->content_height=bc->cq_in->items[i].h;
                c->scroll_state_known=bc->cq_in->items[i].scroll_state_known;c->stuck_edges=bc->cq_in->items[i].stuck_edges;c->scrollable_edges=bc->cq_in->items[i].scrollable_edges;c->snapped_axes=bc->cq_in->items[i].snapped_axes;break;
            }
        }
        queries->body.query_container=c;
    }
    compute_selection_style(bc, body, html, sheet, vp, &queries->body);
    LP_BC_CHECK_VOID(bc);
    bc->node_id=mount->id;build_cascade(bc,sheet,&queries->mount,&body->style,vp,&mount->style);
    LP_BC_CHECK_VOID(bc);
    {
        LpCssQueryContainer *c=&queries->mount_container;
        memset(c,0,sizeof(*c));
        c->type=mount->style.container_type;
        c->name_count=mount->style.container_name_count;
        c->names=mount->style.container_names;
        c->font_size=mount->style.font_size;
        c->root_font_size=mount->style.root_font_size>0.0f?mount->style.root_font_size:16.0f;
        c->computed_style=&mount->style;
        if(c->type!=LP_CONTAINER_NORMAL&&bc->cq_in){
            for(size_t i=0;i<bc->cq_in->count;i++)if(bc->cq_in->items[i].id==mount->id){
                c->size_known=((c->type&LP_CONTAINER_SIZE_MASK)!=0u);c->content_width=bc->cq_in->items[i].w;c->content_height=bc->cq_in->items[i].h;
                c->scroll_state_known=bc->cq_in->items[i].scroll_state_known;c->stuck_edges=bc->cq_in->items[i].stuck_edges;c->scrollable_edges=bc->cq_in->items[i].scrollable_edges;c->snapped_axes=bc->cq_in->items[i].snapped_axes;break;
            }
        }
        queries->mount.query_container=c;
    }
    compute_selection_style(bc, mount, body, sheet, vp, &queries->mount);
    LP_BC_CHECK_VOID(bc);
    apply_display_override(bc, html);
    LP_BC_CHECK_VOID(bc);
    apply_display_override(bc, body);
    LP_BC_CHECK_VOID(bc);
    apply_display_override(bc, mount);
    LP_BC_CHECK_VOID(bc);
    bool html_sup = (html->style.display == LP_DISP_NONE);
    bool body_sup = html_sup || (body->style.display == LP_DISP_NONE);
    bool mount_sup = body_sup || (mount->style.display == LP_DISP_NONE);
    if (!html_sup && html->style.display != LP_DISP_CONTENTS) {
        if (!lp_counter_state_apply_ops(&bc->counters, 0, &html->style.counter_reset, &html->style.counter_set, &html->style.counter_increment, false)) {
            build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
            return;
        }
    }
    add_child(bc,root,html);
    LP_BC_CHECK_VOID(bc);
    maybe_materialize_pseudo(bc,doc,sheet,vp,html,html,&html->style,&queries->html,NULL,LP_PSEUDO_BEFORE,-100,0,html_sup);
    LP_BC_CHECK_VOID(bc);
    LpLayoutNode *body_box=html;
    if(body->style.display!=LP_DISP_CONTENTS){
        add_child(bc,html,body);body_box=body;
        LP_BC_CHECK_VOID(bc);
        if (!body_sup) {
            if (!lp_counter_state_apply_ops(&bc->counters, 1, &body->style.counter_reset, &body->style.counter_set, &body->style.counter_increment, false)) {
                build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
                return;
            }
        }
    }
    maybe_materialize_pseudo(bc,doc,sheet,vp,body_box,body,&body->style,&queries->body,NULL,LP_PSEUDO_BEFORE,-102,1,body_sup);
    LP_BC_CHECK_VOID(bc);
    LpLayoutNode *mount_box=body_box;
    if(mount->style.display!=LP_DISP_CONTENTS){
        add_child(bc,body_box,mount);mount_box=mount;
        LP_BC_CHECK_VOID(bc);
        if (!mount_sup) {
            if (!lp_counter_state_apply_ops(&bc->counters, 2, &mount->style.counter_reset, &mount->style.counter_set, &mount->style.counter_increment, false)) {
                build_fail(bc, LP_NATIVE_RESOURCE_FAILURE);
                return;
            }
        }
    }
    maybe_materialize_pseudo(bc,doc,sheet,vp,mount_box,mount,&mount->style,&queries->mount,NULL,LP_PSEUDO_BEFORE,-104,2,mount_sup);
    LP_BC_CHECK_VOID(bc);
    for(size_t i=0;i<rcnt;i++){
        build_node_rec(bc,doc,mirror,sheet,vp,mirror->root_ids[i],mount_box,mount,&mount->style,&queries->roots[i],3,mount_sup);
        LP_BC_CHECK_VOID(bc);
    }
    maybe_materialize_pseudo(bc,doc,sheet,vp,mount_box,mount,&mount->style,&queries->mount,NULL,LP_PSEUDO_AFTER,-105,2,mount_sup);
    LP_BC_CHECK_VOID(bc);
    lp_counter_state_pop_deeper_than(&bc->counters, 1);
    maybe_materialize_pseudo(bc,doc,sheet,vp,body_box,body,&body->style,&queries->body,NULL,LP_PSEUDO_AFTER,-103,1,body_sup);
    LP_BC_CHECK_VOID(bc);
    lp_counter_state_pop_deeper_than(&bc->counters, 0);
    maybe_materialize_pseudo(bc,doc,sheet,vp,html,html,&html->style,&queries->html,NULL,LP_PSEUDO_AFTER,-101,0,html_sup);
    LP_BC_CHECK_VOID(bc);
    lp_counter_state_free(&bc->counters);
    lp_counter_style_registry_free(&bc->counter_styles);

    LayoutCtx ctx = {
        .doc = doc,
        .tm = measurer,
        .vw = fmaxf(1.0f, vp.width_px),
        .vh = fmaxf(1.0f, vp.height_px),
        .order_counter = 0
    };

    /* CSS Overflow 3 3.3 & CSS Containment 2 3.3: propagate HTML, or BODY when both HTML axes
     * are visible and neither HTML nor BODY has contain: paint. */
    LpLayoutNode *source=html;
    if(html->style.display!=LP_DISP_NONE&&
       html->style.overflow_x==LP_OVERFLOW_VISIBLE&&html->style.overflow_y==LP_OVERFLOW_VISIBLE&&
       (lp_style_effective_contain(&html->style)&LP_CONTAIN_PAINT)==0&&
       body->style.display!=LP_DISP_NONE&&
       (lp_style_effective_contain(&body->style)&LP_CONTAIN_PAINT)==0)source=body;
    root->overflow_override=true;
    root->used_overflow_x=root->used_overflow_y=LP_OVERFLOW_AUTO;
    if(html->style.display!=LP_DISP_NONE && (lp_style_effective_contain(&source->style)&LP_CONTAIN_PAINT)==0){
        root->used_overflow_x=source->style.overflow_x;
        root->used_overflow_y=source->style.overflow_y;
        source->overflow_override=true;
        source->used_overflow_x=source->used_overflow_y=LP_OVERFLOW_VISIBLE;
    }
    if(root->used_overflow_x==LP_OVERFLOW_VISIBLE)root->used_overflow_x=LP_OVERFLOW_AUTO;
    if(root->used_overflow_y==LP_OVERFLOW_VISIBLE)root->used_overflow_y=LP_OVERFLOW_AUTO;
    if(root->used_overflow_x==LP_OVERFLOW_CLIP)root->used_overflow_x=LP_OVERFLOW_HIDDEN;
    if(root->used_overflow_y==LP_OVERFLOW_CLIP)root->used_overflow_y=LP_OVERFLOW_HIDDEN;

    assign_tree_order_rec(bc, &ctx, root);
    LP_BC_CHECK_VOID(bc);
    layout_at(bc, &ctx, root, ctx.vw, ctx.vh, ctx.vw, ctx.vh, true);
    LP_BC_CHECK_VOID(bc);
    root->x = 0.0f;
    root->y = 0.0f;
    root->abs_x = 0.0f;
    root->abs_y = 0.0f;
    root->host_parent = NULL;
    for (size_t i = 0; i < doc->node_count; i++) {
        const LpComputedStyle *st = &doc->all_nodes[i]->style;
        if (st->anchor_props != NULL ||
            st->align_self == LP_ALIGN_ANCHOR_CENTER ||
            st->justify_self == LP_ALIGN_ANCHOR_CENTER) {
            ctx.doc_has_anchors = true;
            break;
        }
    }
    if (ctx.doc_has_anchors) {
        if (root->style.anchor_props && root->style.anchor_props->anchor_name_count > 0) {
            register_placed_anchor(bc, &ctx, root);
            LP_BC_CHECK_VOID(bc);
        }
        position_pass_inflow(bc, &ctx, root);
        if (LP_BC_FAILED(bc)) {
            if (ctx.placed_anchors) build_free(bc, ctx.placed_anchors);
            return;
        }
    }
    position_pass(bc, &ctx, root, false);
    if (ctx.placed_anchors) {
        build_free(bc, ctx.placed_anchors);
        ctx.placed_anchors = NULL;
        ctx.placed_anchor_count = 0;
        ctx.placed_anchor_cap = 0;
    }
    LP_BC_CHECK_VOID(bc);
    sort_host_children_rec(root);
    if (doc->fixed_count > 1) {
        qsort(doc->fixed_layer, doc->fixed_count, sizeof(LpLayoutNode *), cmp_z_order);
    }

    /* M8q: CSS Motion Path Level 1 — bake conjugated offset-* matrix into
     * n->style.transform in exact CSS Transforms 2 §2 order:
     * translate -> rotate -> scale -> offset-* -> transform. */
    for (size_t i = 0; i < doc->node_count; i++) {
        LpLayoutNode *n = doc->all_nodes[i];
        if (n->laid_out && n->style.motion_path &&
            n->style.motion_path->path_kind != LP_OFFSET_PATH_NONE) {
            lp_layout_bake_motion_path_node(n, ctx.vw, ctx.vh);
        }
    }

    /* M9b: Resolve in-document SVG DOM url(#id) references for clip-path, mask,
     * filter, and backdrop-filter against laid-out element dimensions. */
    resolve_svg_dom_refs(doc, mirror);

    /* Finalize CSS Text 4 text-wrap-style: balance | pretty and effective_line_clamp
     * on laid-out text nodes without altering line count or box geometry. */
    for (size_t i = 0; i < doc->node_count; i++) {
        LpLayoutNode *n = doc->all_nodes[i];
        if (!n->laid_out) continue;
        int32_t eff_clamp = n->effective_line_clamp > 0 ? n->effective_line_clamp : n->style.line_clamp;
        n->paint_facts.effective_line_clamp = eff_clamp;
        if ((n->kind != LP_LN_TEXT && !(n->kind == LP_LN_BUTTON && n->child_count == 0)) ||
            !n->display_text || !*n->display_text) {
            continue;
        }
        float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
        if (n->style.text_wrap_style == LP_TWS_BALANCE) {
            float bw = lp_measurer_balance_width(measurer, n->display_text, &n->style, cw, eff_clamp);
            if (measurer->failure != LP_NATIVE_READY) { build_fail(bc, measurer->failure); return; }
            n->text_wrap_width = bw;
            n->paint_facts.text_wrap_width = bw;
        } else if (n->style.text_wrap_style == LP_TWS_PRETTY) {
            char *pretty = lp_measurer_pretty_text(measurer, n->display_text, &n->style, cw, eff_clamp);
            if (measurer->failure != LP_NATIVE_READY) { free(pretty); build_fail(bc, measurer->failure); return; }
            if (pretty) {
                char *tracked = build_strdup(bc, pretty);
                free(pretty);
                LP_BC_CHECK_VOID(bc);
                build_free(bc, n->display_text);
                n->display_text = tracked;
            }
        }
    }
    apply_saved_selections(doc);
    for (size_t i = 0; i < doc->node_count; i++) {
        LpLayoutNode *n = doc->all_nodes[i];
        if (n->visual.mask & LP_CSS_TRANSITION_DISPLAY) {
            LpDisplay used_disp = n->style.display;
            n->style.display = n->visual.display;
            n->visual.display = used_disp;
        }
    }
    if (bc->saved_size_overrides) {
        for (size_t i = 0; i < bc->saved_size_override_count; i++) {
            const SavedSizeOverride *sv = &bc->saved_size_overrides[i];
            LpLayoutNode *n = sv->node;
            if (!n) continue;
            if (sv->mask & LP_OVR_WIDTH)      n->style.width = sv->width;
            if (sv->mask & LP_OVR_HEIGHT)     n->style.height = sv->height;
            if (sv->mask & LP_OVR_MIN_WIDTH)  n->style.min_width = sv->min_width;
            if (sv->mask & LP_OVR_MIN_HEIGHT) n->style.min_height = sv->min_height;
            if (sv->mask & LP_OVR_MAX_WIDTH)  n->style.max_width = sv->max_width;
            if (sv->mask & LP_OVR_MAX_HEIGHT) n->style.max_height = sv->max_height;
            if (sv->mask & LP_OVR_FLEX_BASIS) n->style.flex_basis = sv->flex_basis;
        }
        build_free(bc, bc->saved_size_overrides);
        bc->saved_size_overrides = NULL;
        bc->saved_size_override_count = 0;
    }
}

/* ==============================================================================================
 * 5. Lookup & Reverse Z-Order Hit Testing
 * ============================================================================================== */

LpLayoutNode *lp_styled_doc_find_by_id(const LpStyledDocument *doc, int64_t id) {
    if (!doc) return NULL;
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

void lp_layout_transform_ref_box(const LpLayoutNode *n,
                                 float *out_x, float *out_y,
                                 float *out_w, float *out_h) {
    float rx = 0.0f, ry = 0.0f, rw = 0.0f, rh = 0.0f;
    if (n) {
        rw = n->width;
        rh = n->height;
        if (n->style.transform_box == LP_TRANSFORM_BOX_CONTENT ||
            n->style.transform_box == LP_TRANSFORM_BOX_FILL) {
            rx = n->pad_left;
            ry = n->pad_top;
            rw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
            rh = fmaxf(0.0f, n->height - n->pad_top - n->pad_bottom);
        }
    }
    if (out_x) *out_x = rx;
    if (out_y) *out_y = ry;
    if (out_w) *out_w = rw;
    if (out_h) *out_h = rh;
}

void lp_layout_clip_metrics(const LpLayoutNode *n,
                            float box_h,
                            const float radii_opt[4],
                            LpClipMetrics *out) {
    if (!out) return;
    memset(out, 0, sizeof(*out));
    if (!n) return;
    const LpComputedStyle *s = &n->style;
    float bw = n->width;
    float bh = (isfinite(box_h) && box_h >= 0.0f) ? box_h : n->height;
    out->box_w = (double)bw;
    out->box_h = (double)bh;
    out->border_top = (double)s->border_top;
    out->border_right = (double)s->border_right;
    out->border_bottom = (double)s->border_bottom;
    out->border_left = (double)s->border_left;
    out->padding_top = (double)fmaxf(0.0f, n->pad_top - s->border_top);
    out->padding_right = (double)fmaxf(0.0f, n->pad_right - s->border_right - n->scrollbar_gutter_right);
    out->padding_bottom = (double)fmaxf(0.0f, n->pad_bottom - s->border_bottom - n->scrollbar_gutter_bottom);
    out->padding_left = (double)fmaxf(0.0f, n->pad_left - s->border_left - n->scrollbar_gutter_left);
    float m_basis = (n->parent != NULL)
        ? fmaxf(0.0f, n->parent->width - n->parent->pad_left - n->parent->pad_right)
        : bw;
    out->margin_top = (double)lp_len_resolve_or(s->margin_top, m_basis, 0.0f);
    out->margin_right = (double)lp_len_resolve_or(s->margin_right, m_basis, 0.0f);
    out->margin_bottom = (double)lp_len_resolve_or(s->margin_bottom, m_basis, 0.0f);
    out->margin_left = (double)lp_len_resolve_or(s->margin_left, m_basis, 0.0f);
    if (radii_opt) {
        for (int i = 0; i < 4; i++) out->radii[i] = (double)fmaxf(0.0f, radii_opt[i]);
    } else {
        float min_dim = fminf(bw, bh);
        for (int i = 0; i < 4; i++) {
            LpCssLength l = s->radii[i];
            float v = (l.kind == LP_LEN_VALUE || l.kind == LP_LEN_CLAMP)
                ? lp_len_resolve_or(l, min_dim, 0.0f) : 0.0f;
            out->radii[i] = (double)(isfinite(v) && v > 0.0f ? v : 0.0f);
        }
    }
}

static double lp_mp_resolve_dist_cb(void *ctx, double path_length_px) {
    const LpCssLength *len = (const LpCssLength *)ctx;
    if (!len) return 0.0;
    return (double)lp_len_resolve_or(*len, (float)path_length_px, 0.0f);
}

void lp_layout_bake_motion_path_node(LpLayoutNode *n, float vp_w, float vp_h) {
    if (!n || !n->laid_out) return;
    LpComputedStyle *s = &n->style;
    const LpMotionPathProps *mp = s->motion_path;

    /* Always rebuild s->transform idempotently as:
     * individual_transform[0..2] + [optional conjugated offset matrix] + transform_list */
    LpCssTransform composed;
    memset(&composed, 0, sizeof(composed));
    const size_t max_ops = sizeof(composed.ops) / sizeof(composed.ops[0]);
    for (int i = 0; i < 3; i++) {
        if (s->individual_transform_set[i] && composed.count < max_ops) {
            composed.ops[composed.count++] = s->individual_transform[i];
        }
    }

    if (mp && mp->path_kind != LP_OFFSET_PATH_NONE) {
        LpMotionPathEvalInput in;
        memset(&in, 0, sizeof(in));
        in.path_kind = mp->path_kind;
        in.ray_angle_deg = (double)mp->ray_angle_deg;
        in.ray_size = mp->ray_size;
        in.ray_contain = mp->ray_contain;
        in.ray_has_at = mp->ray_has_at;
        in.ray_at = mp->ray_at;
        in.ray_box = mp->ray_box;
        in.shape = &mp->shape;
        in.shape_has_explicit_at = mp->shape_has_explicit_at;
        in.pos_kind = mp->position_kind;
        in.pos = mp->position;
        in.el_w = (double)n->width;
        in.el_h = (double)n->height;

        const LpLayoutNode *cb = n->host_parent;
        if (cb != NULL && cb->parent != NULL) {
            lp_layout_clip_metrics(cb, cb->height, NULL, &in.cb_metrics);
            in.el_rel_x = (double)(n->abs_x - cb->abs_x);
            in.el_rel_y = (double)(n->abs_y - cb->abs_y);
        } else {
            in.cb_metrics.box_w = (double)(isfinite(vp_w) && vp_w > 0.0f ? vp_w : 0.0f);
            in.cb_metrics.box_h = (double)(isfinite(vp_h) && vp_h > 0.0f ? vp_h : 0.0f);
            in.el_rel_x = (double)n->abs_x;
            in.el_rel_y = (double)n->abs_y;
        }

        double px = 0.0, py = 0.0, tangent_deg = 0.0, total_len = 0.0;
        if (lp_motion_path_eval(&in, lp_mp_resolve_dist_cb, (void *)&mp->distance,
                                &px, &py, &tangent_deg, &total_len) &&
            composed.count < max_ops) {
            double theta_deg = (mp->rotate_kind == LP_OFFSET_ROT_AUTO)
                ? (tangent_deg + (double)mp->rotate_deg)
                : (double)mp->rotate_deg;
            double ox = (double)lp_len_resolve_or(s->transform_origin_x, n->width, n->width * 0.5f);
            double oy = (double)lp_len_resolve_or(s->transform_origin_y, n->height, n->height * 0.5f);
            double ax = ox, ay = oy;
            if (!mp->anchor_auto) {
                lp_motion_path_resolve_pos(&mp->anchor, 0.0, 0.0,
                                           (double)n->width, (double)n->height,
                                           &ax, &ay);
            }
            LpTransformOp op;
            memset(&op, 0, sizeof(op));
            op.kind = LP_TF_MATRIX;
            op.sx = 1.0f;
            op.sy = 1.0f;
            op.sz = 1.0f;
            lp_motion_path_build_matrix(px, py, theta_deg, ax, ay, ox, oy, op.m);
            composed.ops[composed.count++] = op;
        }
    }

    for (uint8_t i = 0; i < s->transform_list.count && composed.count < max_ops; i++) {
        composed.ops[composed.count++] = s->transform_list.ops[i];
    }
    s->transform = composed;
}

static void hit_compute_node_local_mat4(const LpLayoutNode *n, LpMat4 *out) {
    lp_mat4_identity(out);
    bool has_tf = (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) || n->style.transform.count > 0;
    if (!has_tf) return;
    float rx = 0.0f, ry = 0.0f, rw = n->width, rh = n->height;
    lp_layout_transform_ref_box(n, &rx, &ry, &rw, &rh);
    float ox = lp_len_resolve(n->style.transform_origin_x, rw);
    float oy = lp_len_resolve(n->style.transform_origin_y, rh);
    if (isnan(ox)) ox = rw * 0.5f;
    if (isnan(oy)) oy = rh * 0.5f;
    float cx = rx + ox;
    float cy = ry + oy;
    if (n->visual.mask & LP_CSS_TRANSITION_TRANSFORM) {
        lp_mat4_from_trs_2d(n->visual.tx, n->visual.ty, n->visual.sx, n->visual.sy, n->visual.deg,
                            cx, cy, out);
    } else {
        lp_transform_build_mat4(&n->style.transform, cx, cy, n->style.transform_origin_z,
                                rw, rh, out);
    }
}

typedef struct {
    LpLayoutNode *child;
    double z;
    size_t dom_index;
} LpHitChildZ;

static int hit_child_z_desc_cmp(const void *a, const void *b) {
    const LpHitChildZ *xa = (const LpHitChildZ *)a;
    const LpHitChildZ *xb = (const LpHitChildZ *)b;
    /* Front-to-back for hit testing: larger projected Z wins; ties favor later DOM child. */
    if (fabs(xa->z - xb->z) > 1e-4) return (xa->z > xb->z) ? -1 : 1;
    return (xa->dom_index > xb->dom_index) ? -1 : 1;
}

static bool hit_node_rec(LpLayoutNode *n,
                         const LpMat4 *parent_3d,
                         float px,
                         float py,
                         bool interactive_only,
                         bool drop_zone_only,
                         bool scroll_only,
                         LpLayoutNode **out_hit) {
    /* visibility: hidden keeps the subtree hit-testable for descendants that are visible again */
    if (!n || !n->laid_out || !is_displayed(n)) {
        return false;
    }

    float sdx = 0.0f, sdy = 0.0f;
    lp_styled_doc_sticky_offset(n, &sdx, &sdy);
    LpMat4 local_m;
    hit_compute_node_local_mat4(n, &local_m);
    LpMat4 pos_m, total_m;
    lp_mat4_translate((double)(n->x + sdx), (double)(n->y + sdy), 0.0, &pos_m);
    lp_mat4_mul(&pos_m, &local_m, &total_m);
    if (parent_3d && !lp_mat4_is_identity(parent_3d)) {
        lp_mat4_mul(parent_3d, &total_m, &total_m);
    }

    bool backface_culled = n->style.backface_hidden && lp_mat4_is_backface(&total_m);
    double lu = 0.0, lv = 0.0;
    bool unproj_ok = lp_mat4_unproject_point(&total_m, (double)px, (double)py, &lu, &lv);
    float lx = (float)lu;
    float ly = (float)lv;

    float hit_h = (n->kind == LP_LN_INPUT && n->error_height > 0.0f)
        ? fmaxf(0.0f, n->height - n->error_height)
        : n->height;

    if (n->style.clip_path.active) {
        if (!unproj_ok) return false;
        LpClipMetrics cm;
        lp_layout_clip_metrics(n, hit_h, NULL, &cm);
        if (!lp_clip_path_hit_test(&n->style.clip_path, &cm, lu, lv)) {
            return false;
        }
    }

    bool inside = unproj_ok && !backface_culled &&
                  (lx >= 0.0f && ly >= 0.0f && lx <= n->width && ly <= hit_h);
    bool clip_x = lp_layout_used_overflow_x(n) != LP_OVERFLOW_VISIBLE;
    bool clip_y = lp_layout_used_overflow_y(n) != LP_OVERFLOW_VISIBLE;
    bool clipped_x = clip_x && (!unproj_ok || lx < 0.0f || lx > n->width);
    bool clipped_y = clip_y && (!unproj_ok || ly < 0.0f || ly > hit_h);
    if ((clipped_x || clipped_y) && n->parent != NULL) {
        return false;
    }

    bool eff_preserve_3d = n->style.preserve_3d && !clip_x && !clip_y &&
                           n->style.opacity >= 0.999f &&
                           n->style.filter.count == 0 && n->style.backdrop_filter.count == 0 &&
                           !n->style.mask.active && !n->style.clip_path.active &&
                           !n->style.isolation_isolate &&
                           (lp_style_effective_contain(&n->style) & (LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) == 0 &&
                           n->style.mix_blend_mode == LP_BLEND_NORMAL &&
                           !lp_style_has_view_transition_name(&n->style);
    LpMat4 child_3d;
    lp_mat4_identity(&child_3d);
    if (n->style.has_perspective) {
        float pox = lp_len_resolve(n->style.perspective_origin_x, n->width);
        float poy = lp_len_resolve(n->style.perspective_origin_y, n->height);
        if (isnan(pox)) pox = n->width * 0.5f;
        if (isnan(poy)) poy = n->height * 0.5f;
        lp_mat4_perspective_origin((double)n->style.perspective, (double)pox, (double)poy, &child_3d);
    }
    if (eff_preserve_3d) {
        LpMat4 sc;
        lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
        lp_mat4_mul(&total_m, &child_3d, &child_3d);
        lp_mat4_mul(&child_3d, &sc, &child_3d);
        size_t cc = n->host_child_count;
        if (cc > 1) {
            LpHitChildZ stack_z[32];
            LpHitChildZ *zlist = (cc <= 32) ? stack_z : (LpHitChildZ *)malloc(cc * sizeof(LpHitChildZ));
            if (zlist) {
                for (size_t i = 0; i < cc; i++) {
                    LpLayoutNode *c = n->host_children[i];
                    float csdx = 0.0f, csdy = 0.0f;
                    lp_styled_doc_sticky_offset(c, &csdx, &csdy);
                    LpMat4 c_local, c_pos, c_tot;
                    hit_compute_node_local_mat4(c, &c_local);
                    lp_mat4_translate((double)(c->x + csdx), (double)(c->y + csdy), 0.0, &c_pos);
                    lp_mat4_mul(&c_pos, &c_local, &c_tot);
                    lp_mat4_mul(&child_3d, &c_tot, &c_tot);
                    zlist[i].child = c;
                    zlist[i].z = lp_mat4_project_z(&c_tot, (double)c->width * 0.5, (double)c->height * 0.5);
                    zlist[i].dom_index = i;
                }
                qsort(zlist, cc, sizeof(LpHitChildZ), hit_child_z_desc_cmp);
                bool hit_found = false;
                for (size_t i = 0; i < cc; i++) {
                    if (hit_node_rec(zlist[i].child, &child_3d, px, py, interactive_only, drop_zone_only, scroll_only, out_hit)) {
                        hit_found = true;
                        break;
                    }
                }
                if (zlist != stack_z) free(zlist);
                if (hit_found) return true;
            } else {
                for (size_t i = cc; i > 0; i--) {
                    if (hit_node_rec(n->host_children[i - 1], &child_3d, px, py, interactive_only, drop_zone_only, scroll_only, out_hit)) {
                        return true;
                    }
                }
            }
        } else {
            for (size_t i = cc; i > 0; i--) {
                if (hit_node_rec(n->host_children[i - 1], &child_3d, px, py, interactive_only, drop_zone_only, scroll_only, out_hit)) {
                    return true;
                }
            }
        }
    } else if (unproj_ok) {
        float child_px = lx;
        float child_py = ly;
        if (n->style.has_perspective) {
            LpMat4 sc;
            lp_mat4_translate(-(double)n->scroll_offset_x, -(double)n->scroll_offset_y, 0.0, &sc);
            lp_mat4_mul(&child_3d, &sc, &child_3d);
        } else {
            child_px += n->scroll_offset_x;
            child_py += n->scroll_offset_y;
        }
        for (size_t i = n->host_child_count; i > 0; i--) {
            LpLayoutNode *child = n->host_children[i - 1];
            if (hit_node_rec(child, &child_3d, child_px, child_py, interactive_only, drop_zone_only, scroll_only, out_hit)) {
                return true;
            }
        }
    }

    if (!inside || n->is_pseudo || !lp_layout_used_visible(n)) return false;

    if (scroll_only) {
        float client_h = fmaxf(0.0f, n->height - n->style.border_top - n->style.border_bottom);
        float client_w = fmaxf(0.0f, n->width - n->style.border_left - n->style.border_right);
        if (((lp_layout_used_overflow_y(n)==LP_OVERFLOW_AUTO||lp_layout_used_overflow_y(n)==LP_OVERFLOW_SCROLL) && n->scroll_height > client_h + 1.0f) ||
            ((lp_layout_used_overflow_x(n)==LP_OVERFLOW_AUTO||lp_layout_used_overflow_x(n)==LP_OVERFLOW_SCROLL) && n->scroll_width > client_w + 1.0f)) {
            *out_hit = n;
            return true;
        }
        return false;
    }

    if (drop_zone_only) {
        if (n->drop_target && n->id >= 0) {
            *out_hit = n;
            return true;
        }
        return false;
    }

    if (n->style.pointer_events_none) return false;

    if (interactive_only) {
        if ((n->kind == LP_LN_BUTTON || n->kind == LP_LN_INPUT || n->style.tag_kind == LP_TAG_KIND_A || n->draggable) && n->id >= 0) {
            *out_hit = n;
            return true;
        }
        return false;
    }

    if (n->id >= 0) {
        *out_hit = n;
        return true;
    }
    return false;
}

static LpLayoutNode *hit_doc_mode(const LpStyledDocument *doc,
                                  float vx,
                                  float vy,
                                  bool interactive_only,
                                  bool drop_zone_only,
                                  bool scroll_only) {
    if (!doc || !doc->root) return NULL;
    LpLayoutNode *hit = NULL;
    LpMat4 id;
    lp_mat4_identity(&id);
    for (size_t i = doc->fixed_count; i > 0; i--) {
        if (hit_node_rec(doc->fixed_layer[i - 1], &id, vx, vy, interactive_only, drop_zone_only, scroll_only, &hit)) {
            return hit;
        }
    }
    if (hit_node_rec(doc->root, &id, vx, vy, interactive_only, drop_zone_only, scroll_only, &hit)) {
        return hit;
    }
    return NULL;
}

LpLayoutNode *lp_styled_doc_hit_test(const LpStyledDocument *doc, float vx, float vy, bool interactive_only) {
    return hit_doc_mode(doc, vx, vy, interactive_only, false, false);
}

LpLayoutNode *lp_styled_doc_hit_drop_zone(const LpStyledDocument *doc, float vx, float vy) {
    return hit_doc_mode(doc, vx, vy, false, true, false);
}

LpLayoutNode *lp_styled_doc_hit_scroll_container(const LpStyledDocument *doc, float vx, float vy) {
    return hit_doc_mode(doc, vx, vy, false, false, true);
}

/* ==============================================================================================
 * 6. position: sticky, Viewport Culling & Painted Origins
 * ============================================================================================== */

bool lp_styled_doc_sticky_offset(const LpLayoutNode *n, float *out_dx, float *out_dy) {
    *out_dx = 0.0f;
    *out_dy = 0.0f;
    if (!n || n->style.position != LP_POS_STICKY || !n->laid_out) return false;
    const LpLayoutNode *parent = n->host_parent;
    if (!parent) return false;
    /* Nearest ancestor that is a scroll container (overflow != visible) or the document root */
    const LpLayoutNode *sc = parent;
    while (sc && sc->parent != NULL &&
           !sc->scroll_x && !sc->scroll_y) {
        sc = sc->host_parent;
    }
    if (!sc) return false;
    const LpComputedStyle *ss = &sc->style;
    float client_w = fmaxf(0.0f, sc->width - ss->border_left - ss->border_right);
    float client_h = fmaxf(0.0f, sc->height - ss->border_top - ss->border_bottom);
    if (sc->parent == NULL) {
        client_w = sc->width;
        client_h = sc->height;
    }
    /* Positions in the scroll container's (unscrolled) padding-box coordinate space */
    float in_x = n->abs_x - sc->abs_x - ss->border_left;
    float in_y = n->abs_y - sc->abs_y - ss->border_top;
    float p_left, p_top, p_right, p_bottom;
    if (parent == sc) {
        p_left = sc->pad_left - ss->border_left;
        p_top = sc->pad_top - ss->border_top;
        p_right = fmaxf(client_w, sc->scroll_width) - (sc->pad_right - ss->border_right);
        p_bottom = fmaxf(client_h, sc->scroll_height) - (sc->pad_bottom - ss->border_bottom);
    } else {
        float px0 = parent->abs_x - sc->abs_x - ss->border_left;
        float py0 = parent->abs_y - sc->abs_y - ss->border_top;
        p_left = px0 + parent->pad_left;
        p_top = py0 + parent->pad_top;
        p_right = px0 + parent->width - parent->pad_right;
        p_bottom = py0 + parent->height - parent->pad_bottom;
    }
    const LpComputedStyle *s = &n->style;
    float ny = in_y, nx = in_x;
    if (!lp_len_is_auto(s->top)) {
        float t = nz(lp_len_resolve(s->top, client_h));
        float limit = p_bottom - n->height;
        ny = fmaxf(in_y, sc->scroll_offset_y + t);
        if (isfinite(limit)) ny = fminf(ny, limit);
    } else if (!lp_len_is_auto(s->bottom)) {
        float b = nz(lp_len_resolve(s->bottom, client_h));
        ny = lp_sticky_clamp_end(in_y, sc->scroll_offset_y, client_h, b, p_top, n->height);
    }
    if (!lp_len_is_auto(s->left)) {
        float l = nz(lp_len_resolve(s->left, client_w));
        float limit = p_right - n->width;
        nx = fmaxf(in_x, sc->scroll_offset_x + l);
        if (isfinite(limit)) nx = fminf(nx, limit);
    } else if (!lp_len_is_auto(s->right)) {
        float r = nz(lp_len_resolve(s->right, client_w));
        nx = lp_sticky_clamp_end(in_x, sc->scroll_offset_x, client_w, r, p_left, n->width);
    }
    *out_dx = nx - in_x;
    *out_dy = ny - in_y;
    return true;
}

size_t lp_styled_doc_cull_children(const LpLayoutNode *n, size_t *out_idx, size_t cap) {
    if (!n || !out_idx) return 0;
    size_t cnt = 0;
    /* A visible axis can expose descendants outside the parent's own box.
     * Avoid bounding that axis with a two-dimensional viewport rectangle. */
    bool cull = lp_layout_used_overflow_x(n)!=LP_OVERFLOW_VISIBLE&&
                lp_layout_used_overflow_y(n)!=LP_OVERFLOW_VISIBLE&&
                n->host_child_count>LP_CULL_MIN_CHILDREN;
    LpCullRect r;
    if (cull) {
        const LpComputedStyle *s = &n->style;
        float client_w = fmaxf(0.0f, n->width - s->border_left - s->border_right);
        float client_h = fmaxf(0.0f, n->height - s->border_top - s->border_bottom);
        r = lp_cull_rect(n->scroll_offset_x + s->border_left, n->scroll_offset_y + s->border_top,
                         client_w, client_h);
    }
    for (size_t i = 0; i < n->host_child_count && cnt < cap; i++) {
        const LpLayoutNode *c = n->host_children[i];
        float child_w=c->width,child_h=c->height;
        if(lp_layout_used_overflow_x(c)==LP_OVERFLOW_VISIBLE)child_w=fmaxf(child_w,c->style.border_left+c->scroll_width);
        if(lp_layout_used_overflow_y(c)==LP_OVERFLOW_VISIBLE)child_h=fmaxf(child_h,c->style.border_top+c->scroll_height);
        bool keep = !cull || c->style.transform.count > 0 || c->style.filter.count > 0 || c->style.position == LP_POS_STICKY ||
                    (c->visual.mask & LP_CSS_TRANSITION_TRANSFORM) || c->anim_live || c->style.anim_name != NULL ||
                    (c->style.anim_list && c->style.anim_list->count > 0) ||
                    lp_cull_intersects(&r, c->x, c->y, child_w, child_h);
        if (keep) out_idx[cnt++] = i;
    }
    return cnt;
}

void lp_styled_doc_viewport_origin(const LpLayoutNode *n, float *out_x, float *out_y) {
    float vx = 0.0f, vy = 0.0f;
    for (const LpLayoutNode *c = n; c; c = c->host_parent) {
        vx += c->x;
        vy += c->y;
        float sdx = 0.0f, sdy = 0.0f;
        if (lp_styled_doc_sticky_offset(c, &sdx, &sdy)) {
            vx += sdx;
            vy += sdy;
        }
        if (c->in_fixed_layer) break;
        if (c->host_parent) {
            vx -= c->host_parent->scroll_offset_x;
            vy -= c->host_parent->scroll_offset_y;
        }
    }
    *out_x = vx;
    *out_y = vy;
}

static float ss_snap_pad_resolve(LpCssLength l, float basis) {
    if (l.kind != LP_LEN_VALUE) return 0.0f;
    float v = l.px + (l.pct * 0.01f) * basis;
    return (isfinite(v) && v > 0.0f) ? v : 0.0f;
}

typedef struct {
    const LpLayoutNode *sc;
    float client_w, client_h, max_x, max_y;
    float px0, px1, py0, py1;
    bool want_x, want_y, rtl, neg_x, neg_y;
    const LpLayoutNode *best_x;
    const LpLayoutNode *best_y;
    float best_x_cross;
    float best_y_cross;
} SsSnapPick;

static void ss_find_snap_targets_rec(const LpLayoutNode *node, float ox, float oy,
                                     SsSnapPick *pk, int depth) {
    if (!node || depth > 64) return;
    for (size_t i = 0; i < node->host_child_count; i++) {
        const LpLayoutNode *c = node->host_children[i];
        if (!c || !c->laid_out || c->list_marker_outside || c->is_table_overlay) continue;
        float cx = ox + c->x;
        float cy = oy + c->y;
        const LpComputedStyle *cs = &c->style;
        bool has_x = pk->want_x && cs->scroll_snap_align_x != LP_SCROLL_SNAP_ALIGN_NONE;
        bool has_y = pk->want_y && cs->scroll_snap_align_y != LP_SCROLL_SNAP_ALIGN_NONE;
        float p_x = 0.0f, p_y = 0.0f;
        bool hit_x = false, hit_y = false;
        if (has_x) {
            float ax0 = cx - cs->scroll_margin_left;
            float ax1 = cx + c->width + cs->scroll_margin_right;
            LpScrollSnapAlign al = cs->scroll_snap_align_x;
            if (pk->rtl) {
                if (al == LP_SCROLL_SNAP_ALIGN_START) al = LP_SCROLL_SNAP_ALIGN_END;
                else if (al == LP_SCROLL_SNAP_ALIGN_END) al = LP_SCROLL_SNAP_ALIGN_START;
            }
            p_x = (al == LP_SCROLL_SNAP_ALIGN_START) ? (ax0 - pk->px0)
                : (al == LP_SCROLL_SNAP_ALIGN_END)   ? (ax1 - pk->px1)
                : (0.5f * (ax0 + ax1) - 0.5f * (pk->px0 + pk->px1));
            p_x = pk->neg_x ? fmaxf(-pk->max_x, fminf(0.0f, p_x))
                            : fmaxf(0.0f, fminf(pk->max_x, p_x));
            hit_x = fabsf(pk->sc->scroll_offset_x - p_x) <= 0.5f;
        }
        if (has_y) {
            float ay0 = cy - cs->scroll_margin_top;
            float ay1 = cy + c->height + cs->scroll_margin_bottom;
            LpScrollSnapAlign al = cs->scroll_snap_align_y;
            p_y = (al == LP_SCROLL_SNAP_ALIGN_START) ? (ay0 - pk->py0)
                : (al == LP_SCROLL_SNAP_ALIGN_END)   ? (ay1 - pk->py1)
                : (0.5f * (ay0 + ay1) - 0.5f * (pk->py0 + pk->py1));
            p_y = pk->neg_y ? fmaxf(-pk->max_y, fminf(0.0f, p_y))
                            : fmaxf(0.0f, fminf(pk->max_y, p_y));
            hit_y = fabsf(pk->sc->scroll_offset_y - p_y) <= 0.5f;
        }
        if (hit_x) {
            float cross_d = has_y
                ? fabsf(pk->sc->scroll_offset_y - p_y)
                : fabsf((cy + 0.5f * c->height) - (pk->sc->scroll_offset_y + 0.5f * pk->client_h));
            if (!pk->best_x || cross_d + 0.01f < pk->best_x_cross) {
                pk->best_x = c;
                pk->best_x_cross = cross_d;
            }
        }
        if (hit_y) {
            float cross_d = has_x
                ? fabsf(pk->sc->scroll_offset_x - p_x)
                : fabsf((cx + 0.5f * c->width) - (pk->sc->scroll_offset_x + 0.5f * pk->client_w));
            if (!pk->best_y || cross_d + 0.01f < pk->best_y_cross) {
                pk->best_y = c;
                pk->best_y_cross = cross_d;
            }
        }
        /* CSS Scroll Snap 1 §4.1: stop descending at nested scroll containers. */
        if (c->scroll_x || c->scroll_y) continue;
        ss_find_snap_targets_rec(c, cx, cy, pk, depth + 1);
    }
}

static void compute_node_scroll_state(const LpLayoutNode *n,
                                      uint8_t *out_stuck,
                                      uint8_t *out_scrollable,
                                      uint8_t *out_snapped) {
    uint8_t stuck = 0u, scrollable = 0u, snapped = 0u;
    if (!n || !n->laid_out) {
        *out_stuck = 0u; *out_scrollable = 0u; *out_snapped = 0u;
        return;
    }
    const LpComputedStyle *s = &n->style;

    /* 1. stuck: position: sticky displaced strictly past its normal-flow offset (CSS Conditional 5 §4.1) */
    if (s->position == LP_POS_STICKY) {
        float sdx = 0.0f, sdy = 0.0f;
        if (lp_styled_doc_sticky_offset(n, &sdx, &sdy)) {
            const float eps = 0.01f;
            if (!lp_len_is_auto(s->top) && sdy > eps)       stuck |= LP_SS_EDGE_TOP;
            if (!lp_len_is_auto(s->bottom) && sdy < -eps)   stuck |= LP_SS_EDGE_BOTTOM;
            if (!lp_len_is_auto(s->left) && sdx > eps)      stuck |= LP_SS_EDGE_LEFT;
            if (!lp_len_is_auto(s->right) && sdx < -eps)    stuck |= LP_SS_EDGE_RIGHT;
        }
    }

    /* 2. scrollable: overflow auto/scroll/hidden with remaining scroll range along each edge (CSS Conditional 5 §4.3) */
    if (n->scroll_x || n->scroll_y) {
        float bl = s->border_left + n->scrollbar_gutter_left;
        float bt = s->border_top;
        float client_w = fmaxf(0.0f, n->width - bl - s->border_right - n->scrollbar_gutter_right);
        float client_h = fmaxf(0.0f, n->height - bt - s->border_bottom - n->scrollbar_gutter_bottom);
        float max_x = fmaxf(0.0f, n->scroll_width - client_w);
        float max_y = fmaxf(0.0f, n->scroll_height - client_h);
        bool neg_x = scroll_origin_neg_x(s);
        bool neg_y = scroll_origin_neg_y(s);
        if (n->scroll_x && max_x > 0.5f) {
            if (neg_x) {
                if (n->scroll_offset_x > -max_x + 0.5f) scrollable |= LP_SS_EDGE_LEFT;
                if (n->scroll_offset_x < -0.5f)         scrollable |= LP_SS_EDGE_RIGHT;
            } else {
                if (n->scroll_offset_x < max_x - 0.5f)  scrollable |= LP_SS_EDGE_RIGHT;
                if (n->scroll_offset_x > 0.5f)          scrollable |= LP_SS_EDGE_LEFT;
            }
        }
        if (n->scroll_y && max_y > 0.5f) {
            if (neg_y) {
                if (n->scroll_offset_y > -max_y + 0.5f) scrollable |= LP_SS_EDGE_TOP;
                if (n->scroll_offset_y < -0.5f)         scrollable |= LP_SS_EDGE_BOTTOM;
            } else {
                if (n->scroll_offset_y < max_y - 0.5f)  scrollable |= LP_SS_EDGE_BOTTOM;
                if (n->scroll_offset_y > 0.5f)          scrollable |= LP_SS_EDGE_TOP;
            }
        }
    }

    /* 3. snapped: single winning snap target per axis inside nearest scroll-snap ancestor (CSS Conditional 5 §4.2) */
    if (!n->list_marker_outside && !n->is_table_overlay &&
        (s->scroll_snap_align_x != LP_SCROLL_SNAP_ALIGN_NONE ||
         s->scroll_snap_align_y != LP_SCROLL_SNAP_ALIGN_NONE)) {
        const LpLayoutNode *sc = n->host_parent;
        while (sc && !sc->scroll_x && !sc->scroll_y) sc = sc->host_parent;
        if (sc && sc->laid_out && sc->style.scroll_snap_axis != LP_SCROLL_SNAP_NONE) {
            const LpComputedStyle *ss = &sc->style;
            float port_x0 = ss->border_left + sc->scrollbar_gutter_left;
            float port_y0 = ss->border_top;
            float client_w = fmaxf(0.0f, sc->width - port_x0 - ss->border_right - sc->scrollbar_gutter_right);
            float client_h = fmaxf(0.0f, sc->height - port_y0 - ss->border_bottom - sc->scrollbar_gutter_bottom);
            SsSnapPick pk;
            memset(&pk, 0, sizeof(pk));
            pk.sc = sc;
            pk.client_w = client_w;
            pk.client_h = client_h;
            pk.max_x = fmaxf(0.0f, sc->scroll_width - client_w);
            pk.max_y = fmaxf(0.0f, sc->scroll_height - client_h);
            pk.px0 = ss_snap_pad_resolve(ss->scroll_padding_left, client_w);
            pk.px1 = fmaxf(pk.px0, client_w - ss_snap_pad_resolve(ss->scroll_padding_right, client_w));
            pk.py0 = ss_snap_pad_resolve(ss->scroll_padding_top, client_h);
            pk.py1 = fmaxf(pk.py0, client_h - ss_snap_pad_resolve(ss->scroll_padding_bottom, client_h));
            pk.want_x = sc->scroll_x && (ss->scroll_snap_axis == LP_SCROLL_SNAP_X || ss->scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
            pk.want_y = sc->scroll_y && (ss->scroll_snap_axis == LP_SCROLL_SNAP_Y || ss->scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
            pk.rtl = ss->direction_rtl;
            pk.neg_x = scroll_origin_neg_x(ss);
            pk.neg_y = scroll_origin_neg_y(ss);
            ss_find_snap_targets_rec(sc, -port_x0, -port_y0, &pk, 0);
            if (pk.best_x == n) snapped |= LP_SS_SNAP_X;
            if (pk.best_y == n) snapped |= LP_SS_SNAP_Y;
        }
    }

    *out_stuck = stuck;
    *out_scrollable = scrollable;
    *out_snapped = snapped;
}

static LpNativeStatus construct_candidate_ex(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error,bool checked,size_t fail_at,size_t *attempts,
 const ContainerSizes *cq_in,ContainerSizes *cq_out,bool cq_unstable,
 const LpDisplayOverride *display_overrides,size_t display_override_count,
 const LpViewTransitionBuildState *vt_state) {
    if(report) memset(report,0,sizeof(*report));
    if(!doc || doc->root_context || doc->root || doc->all_nodes || doc->scrolls || doc->fixed_layer || doc->current_url || doc->current_title ||
       doc->node_count || doc->scroll_count || (count && !scrolls) || (display_override_count && !display_overrides) || !tm ||
       !isfinite(vp.width_px) || !isfinite(vp.height_px)) return LP_NATIVE_INVALID_INPUT;
    BuildControl *bc=calloc(1,sizeof(*bc));
    if(!bc) return LP_NATIVE_RESOURCE_FAILURE;
    bc->checked=checked; bc->reject=reject; bc->diagnostics=diagnostics; bc->report=report; bc->fail_at=fail_at;
    bc->cq_in=cq_in; bc->cq_out=cq_out; bc->cq_unstable=cq_unstable; bc->tm=tm;
    bc->display_overrides=display_overrides; bc->display_override_count=display_override_count;
    bc->vt_state=vt_state;
    tm->failure=LP_NATIVE_READY; memset(&tm->error,0,sizeof(tm->error)); tm->viewport=vp;
    do {
        if (count > SIZE_MAX / sizeof(*scrolls)) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); break; }
        for (size_t i = 0; i < count; i++) {
            if (!isfinite(scrolls[i].scroll_x) || !isfinite(scrolls[i].scroll_y)) {
                build_fail(bc, LP_NATIVE_INVALID_INPUT);
                break;
            }
        }
        if (LP_BC_FAILED(bc)) break;
        if (count) {
            doc->scrolls = build_calloc(bc, count, sizeof(*scrolls));
            if (!doc->scrolls) break;
            memcpy(doc->scrolls, scrolls, count * sizeof(*scrolls)); doc->scroll_count = doc->scroll_cap = count;
        }
        build_and_layout(bc, doc, mirror, sheet, tm, vp, inter);
        if (LP_BC_FAILED(bc)) break;
        if (bc->cq_out) for (size_t i = 0; i < doc->node_count; i++) {
            const LpLayoutNode *n = doc->all_nodes[i];
            if ((n->id < 0 && n->id != -2 && n->id != -3 && n->id != -4) || n->is_pseudo || !n->laid_out || n->style.container_type == LP_CONTAINER_NORMAL) continue;
            ContainerSizes *o = bc->cq_out;
            if (o->count == o->cap) {
                size_t nc = o->cap ? o->cap * 2 : 16;
                if (nc > SIZE_MAX / sizeof(*o->items)) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); break; }
                ContainerSize *q = realloc(o->items, nc * sizeof(*q));
                if (!q) { build_fail(bc, LP_NATIVE_RESOURCE_FAILURE); break; }
                o->items = q; o->cap = nc;
            }
            bool ss_known = (n->style.container_type & LP_CONTAINER_SCROLL_STATE) != 0u;
            uint8_t stuck = 0u, scrollable = 0u, snapped = 0u;
            if (ss_known) compute_node_scroll_state(n, &stuck, &scrollable, &snapped);
            o->items[o->count++] = (ContainerSize){n->id,
                fmaxf(0.0f, n->width - n->pad_left - n->pad_right),
                fmaxf(0.0f, n->height - n->error_height - n->pad_top - n->pad_bottom),
                ss_known, stuck, scrollable, snapped};
        }
    } while (0);
    LpNativeStatus status=bc->status;
    if(status!=LP_NATIVE_READY) {
        /* CSS owns nested style storage; the ledger owns all layout storage. */
        for(size_t i=0;i<doc->node_count;i++) {
            LpLayoutNode *n=doc->all_nodes[i];
            lp_computed_style_free(&n->style);
            if(n->placeholder_style) lp_computed_style_free(n->placeholder_style);
            if(n->selection_style) lp_computed_style_free(n->selection_style);
            if(n->first_line_style) lp_computed_style_free(n->first_line_style);
        }
        lp_computed_style_free(&bc->scratch);
    }
    while(bc->allocations) {
        BuildAllocation *a=bc->allocations; bc->allocations=a->next;
        if(status!=LP_NATIVE_READY) free(a->ptr);
        free(a);
    }
    if(attempts) *attempts=bc->allocation_count;
    int64_t failed_node=bc->node_id;
    lp_counter_state_free(&bc->counters);
    lp_counter_style_registry_free(&bc->counter_styles);
    free(bc);
    if(status!=LP_NATIVE_READY) memset(doc,0,sizeof(*doc));
    if(error) { error->status=status; error->node_id=failed_node; snprintf(error->message,sizeof(error->message),"layout construction status %d",status); }
    return status;
}
#if defined(__GNUC__) || defined(__clang__)
__attribute__((unused))
#endif
static LpNativeStatus construct_candidate(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error,bool checked,size_t fail_at,size_t *attempts,
 const ContainerSizes *cq_in,ContainerSizes *cq_out,bool cq_unstable) {
    return construct_candidate_ex(doc,mirror,sheet,tm,vp,inter,scrolls,count,diagnostics,reject,report,error,checked,fail_at,attempts,cq_in,cq_out,cq_unstable,NULL,0,NULL);
}
/* Container queries and cq* units depend on laid-out container sizes. Passes
 * iterate cascade+layout from "no sizes known" until container content boxes
 * repeat exactly. Diagnostics are buffered per pass so the converged candidate
 * is committed directly without an extra reporting pass (1 pass when 0
 * containers exist, nesting depth + 1 passes when containers converge).
 * Non-convergence, errors, or strict policy rejection fall through to a final
 * reporting pass (with explicit APPROXIMATION diagnostics when unstable). */
#define LP_CONTAINER_MAX_PASSES 8
static unsigned g_lp_last_container_passes = 0;
typedef struct {
    LpCssDiagnostic diag;
    char *orig_prop, *orig_val, *prop, *val, *target;
    bool has_node;
    LpStyleQueryNode node_copy;
} CqDiagEntry;
typedef struct {
    CqDiagEntry *items;
    size_t count, cap;
    bool oom;
} CqDiagBuffer;
static char *cq_diag_dup(const char *s, bool *oom) {
    if (!s) return NULL;
    size_t n = strlen(s);
    char *p = malloc(n + 1);
    if (!p) { *oom = true; return NULL; }
    memcpy(p, s, n + 1);
    return p;
}
static void cq_diag_reset(CqDiagBuffer *b) {
    for (size_t i = 0; i < b->count; i++) {
        free(b->items[i].orig_prop);
        free(b->items[i].orig_val);
        free(b->items[i].prop);
        free(b->items[i].val);
        free(b->items[i].target);
    }
    b->count = 0;
    b->oom = false;
}
static void cq_diag_free(CqDiagBuffer *b) {
    cq_diag_reset(b);
    free(b->items);
    b->items = NULL;
    b->cap = 0;
}
static void cq_diag_capture(const LpCssDiagnostic *d, void *context) {
    CqDiagBuffer *b = context;
    if (!d || b->oom) return;
    if (b->count == b->cap) {
        size_t nc = b->cap ? b->cap * 2 : 16;
        if (nc > SIZE_MAX / sizeof(*b->items)) { b->oom = true; return; }
        CqDiagEntry *q = realloc(b->items, nc * sizeof(*q));
        if (!q) { b->oom = true; return; }
        b->items = q;
        b->cap = nc;
    }
    CqDiagEntry *e = &b->items[b->count++];
    memset(e, 0, sizeof(*e));
    e->diag = *d;
    e->orig_prop = cq_diag_dup(d->original_property, &b->oom);
    e->orig_val = cq_diag_dup(d->original_value, &b->oom);
    e->prop = cq_diag_dup(d->property, &b->oom);
    e->val = cq_diag_dup(d->value, &b->oom);
    e->target = cq_diag_dup(d->target, &b->oom);
    e->diag.original_property = e->orig_prop;
    e->diag.original_value = e->orig_val;
    e->diag.property = e->prop;
    e->diag.value = e->val;
    e->diag.target = e->target;
    if (d->node) {
        e->has_node = true;
        e->node_copy = *d->node;
        e->diag.node = NULL;
    }
}
static bool container_sizes_equal(const ContainerSizes *a,const ContainerSizes *b) {
    if(a->count!=b->count) return false;
    for(size_t i=0;i<a->count;i++)
        if(a->items[i].id!=b->items[i].id || memcmp(&a->items[i].w,&b->items[i].w,sizeof(float)) ||
           memcmp(&a->items[i].h,&b->items[i].h,sizeof(float)) ||
           a->items[i].scroll_state_known!=b->items[i].scroll_state_known ||
           a->items[i].stuck_edges!=b->items[i].stuck_edges ||
           a->items[i].scrollable_edges!=b->items[i].scrollable_edges ||
           a->items[i].snapped_axes!=b->items[i].snapped_axes) return false;
    return true;
}
static LpNativeStatus construct_with_containers(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpDisplayOverride *display_overrides,size_t display_override_count,
 const LpViewTransitionBuildState *vt_state,
 const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error,bool checked) {
    if(!sheet || !sheet->has_container_rules) {
        g_lp_last_container_passes = 1;
        return construct_candidate_ex(doc,mirror,sheet,tm,vp,inter,scrolls,count,diagnostics,reject,report,error,checked,0,NULL,NULL,NULL,false,display_overrides,display_override_count,vt_state);
    }
    if(report) memset(report,0,sizeof(*report));
    if(!doc || doc->root_context || doc->root || doc->all_nodes || doc->scrolls || doc->fixed_layer || doc->current_url || doc->current_title ||
       doc->node_count || doc->scroll_count || (count && !scrolls) || (display_override_count && !display_overrides) || !tm ||
       !isfinite(vp.width_px) || !isfinite(vp.height_px)) {
        g_lp_last_container_passes = 0;
        return LP_NATIVE_INVALID_INPUT;
    }
    ContainerSizes in={0},out={0};
    CqDiagBuffer dbuf={0};
    bool want_sink = (diagnostics && diagnostics->sink != NULL);
    bool stable=false;
    unsigned passes = 0;
    for(int pass=0;pass<LP_CONTAINER_MAX_PASSES;pass++) {
        LpStyledDocument probe={0};
        LpNativeFrameReport pass_report={0};
        LpNativeError pass_error={0};
        out.count=0;
        cq_diag_reset(&dbuf);
        LpCssDiagnosticOptions cap_opts={cq_diag_capture,&dbuf,diagnostics?diagnostics->target:NULL};
        passes++;
        /* Run passes checked with a silent/capturing sink so intermediate passes emit no stderr spam. */
        LpNativeStatus st=construct_candidate_ex(&probe,mirror,sheet,tm,vp,inter,scrolls,count,
            want_sink?&cap_opts:NULL,false,&pass_report,&pass_error,true,0,NULL,&in,&out,false,display_overrides,display_override_count,vt_state);
        if(st!=LP_NATIVE_READY) break; /* reporting pass below reproduces and reports the failure */
        if(container_sizes_equal(&in,&out)) {
            stable=true;
            if(!dbuf.oom && !(reject && pass_report.unresolved_css_count>0)) {
                if(want_sink) {
                    for(size_t i=0;i<dbuf.count;i++) {
                        LpCssDiagnostic d=dbuf.items[i].diag;
                        d.node=dbuf.items[i].has_node?&dbuf.items[i].node_copy:NULL;
                        diagnostics->sink(&d,diagnostics->context);
                    }
                }
                *doc=probe;
                if(report) *report=pass_report;
                if(error) *error=pass_error;
                g_lp_last_container_passes=passes;
                cq_diag_free(&dbuf);
                free(in.items); free(out.items);
                return LP_NATIVE_READY;
            }
            lp_styled_doc_free(&probe);
            break;
        }
        lp_styled_doc_free(&probe);
        ContainerSizes t=in; in=out; out=t;
    }
    passes++;
    LpNativeStatus st=construct_candidate_ex(doc,mirror,sheet,tm,vp,inter,scrolls,count,diagnostics,reject,report,error,checked,0,NULL,&in,NULL,!stable,display_overrides,display_override_count,vt_state);
    g_lp_last_container_passes=passes;
    cq_diag_free(&dbuf);
    free(in.items); free(out.items);
    return st;
}

LpNativeStatus lp_styled_doc_build_checked(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error) {
    return construct_with_containers(doc,mirror,sheet,tm,vp,inter,scrolls,count,NULL,0,NULL,diagnostics,reject,report,error,true);
}
LpNativeStatus lp_styled_doc_build_checked_with_overrides(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpDisplayOverride *display_overrides,size_t display_override_count,
 const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error) {
    return construct_with_containers(doc,mirror,sheet,tm,vp,inter,scrolls,count,display_overrides,display_override_count,NULL,diagnostics,reject,report,error,true);
}
LpNativeStatus lp_styled_doc_build_checked_ex(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter,
 const LpScrollState *scrolls,size_t count,const LpDisplayOverride *display_overrides,size_t display_override_count,
 const LpViewTransitionBuildState *vt_state,
 const LpCssDiagnosticOptions *diagnostics,bool reject,
 LpNativeFrameReport *report,LpNativeError *error) {
    return construct_with_containers(doc,mirror,sheet,tm,vp,inter,scrolls,count,display_overrides,display_override_count,vt_state,diagnostics,reject,report,error,true);
}
void lp_styled_doc_build_and_layout(LpStyledDocument *doc,const LpViewMirror *mirror,
 const LpCssStylesheet *sheet,LpTextMeasurer *tm,LpViewport vp,const LpInteractionState *inter) {
    LpStyledDocument candidate={0};
    if(construct_with_containers(&candidate,mirror,sheet,tm,vp,inter,doc->scrolls,doc->scroll_count,NULL,0,NULL,NULL,false,NULL,NULL,false)==LP_NATIVE_READY) {
        LpSelectionRange *saved_sel = doc->selections;
        size_t saved_sel_count = doc->selection_count;
        size_t saved_sel_cap = doc->selection_cap;
        doc->selections = NULL;
        doc->selection_count = 0;
        doc->selection_cap = 0;
        lp_styled_doc_free(doc);
        *doc=candidate;
        doc->selections = saved_sel;
        doc->selection_count = saved_sel_count;
        doc->selection_cap = saved_sel_cap;
        apply_saved_selections(doc);
    }
}

const LpStyleQueryNode *lp_styled_doc_html_query_node(const LpStyledDocument *doc) {
    return (doc && doc->root_context) ? &doc->root_context->html : NULL;
}

void lp_styled_doc_clear_html_vt_types(LpStyledDocument *doc) {
    if (!doc || !doc->root_context) return;
    doc->root_context->html.vt_active_types = NULL;
    doc->root_context->html.vt_active_type_count = 0;
}

LpLayoutNode *lp_styled_doc_alloc_synthetic_node(LpStyledDocument *doc, int64_t id) {
    if (!doc) return NULL;
    LpLayoutNode *n = (LpLayoutNode *)calloc(1, sizeof(LpLayoutNode));
    if (!n) return NULL;
    n->id = id;
    n->laid_out = true;
    n->kind = LP_LN_BOX;
    lp_computed_style_init(&n->style);
    if (doc->node_count == doc->node_cap) {
        size_t nc = doc->node_cap ? doc->node_cap * 2 : 16;
        if (nc > SIZE_MAX / sizeof(LpLayoutNode *)) { free_layout_node(n); return NULL; }
        LpLayoutNode **arr = (LpLayoutNode **)realloc(doc->all_nodes, nc * sizeof(LpLayoutNode *));
        if (!arr) { free_layout_node(n); return NULL; }
        doc->all_nodes = arr;
        doc->node_cap = nc;
    }
    doc->all_nodes[doc->node_count++] = n;
    return n;
}

static bool lp_doc_add_child_plain(LpLayoutNode *parent, LpLayoutNode *child) {
    if (!parent || !child) return false;
    if (parent->child_count == parent->child_cap) {
        size_t nc = parent->child_cap ? parent->child_cap * 2 : 8;
        if (nc > SIZE_MAX / sizeof(LpLayoutNode *)) return false;
        LpLayoutNode **arr = (LpLayoutNode **)realloc(parent->children, nc * sizeof(LpLayoutNode *));
        if (!arr) return false;
        parent->children = arr;
        parent->child_cap = nc;
    }
    child->parent = parent;
    parent->children[parent->child_count++] = child;
    return true;
}

bool lp_styled_doc_add_host_child(LpStyledDocument *doc, LpLayoutNode *parent, LpLayoutNode *child) {
    (void)doc;
    if (!parent || !child) return false;
    if (parent->host_child_count == parent->host_child_cap) {
        size_t nc = parent->host_child_cap ? parent->host_child_cap * 2 : 8;
        if (nc > SIZE_MAX / sizeof(LpLayoutNode *)) return false;
        LpLayoutNode **arr = (LpLayoutNode **)realloc(parent->host_children, nc * sizeof(LpLayoutNode *));
        if (!arr) return false;
        parent->host_children = arr;
        parent->host_child_cap = nc;
    }
    child->host_parent = parent;
    child->parent = parent;
    parent->host_children[parent->host_child_count++] = child;
    return true;
}

bool lp_styled_doc_add_fixed_node(LpStyledDocument *doc, LpLayoutNode *node) {
    if (!doc || !node) return false;
    if (doc->fixed_count == doc->fixed_cap) {
        size_t nc = doc->fixed_cap ? doc->fixed_cap * 2 : 8;
        if (nc > SIZE_MAX / sizeof(LpLayoutNode *)) return false;
        LpLayoutNode **arr = (LpLayoutNode **)realloc(doc->fixed_layer, nc * sizeof(LpLayoutNode *));
        if (!arr) return false;
        doc->fixed_layer = arr;
        doc->fixed_cap = nc;
    }
    node->in_fixed_layer = true;
    node->is_top_layer = true;
    node->host_parent = NULL;
    doc->fixed_layer[doc->fixed_count++] = node;
    return true;
}

static char *lp_snap_strdup(const char *s, bool *oom) {
    if (!s) return NULL;
    size_t len = strlen(s) + 1;
    char *copy = (char *)malloc(len);
    if (!copy) { if (oom) *oom = true; return NULL; }
    memcpy(copy, s, len);
    return copy;
}

static LpLayoutNode *lp_clone_snapshot_rec(LpStyledDocument *dst_doc,
                                           const LpLayoutNode *src,
                                           int64_t *next_id,
                                           bool is_root,
                                           bool exclude_nested_vt_named,
                                           int depth) {
    if (!dst_doc || !src || !next_id || depth > 256) return NULL;
    int64_t nid = (*next_id)--;
    LpLayoutNode *dst = lp_styled_doc_alloc_synthetic_node(dst_doc, nid);
    if (!dst) return NULL;

    /* Free synthetic default style before POD copy, then clear all owned pointers/containers. */
    lp_computed_style_free(&dst->style);
    *dst = *src;
    dst->id = nid;
    dst->parent = NULL;
    dst->dom_parent = NULL;
    dst->host_parent = NULL;
    dst->children = NULL;
    dst->child_count = 0;
    dst->child_cap = 0;
    dst->host_children = NULL;
    dst->host_child_count = 0;
    dst->host_child_cap = 0;
    dst->text = NULL;
    dst->display_text = NULL;
    dst->placeholder = NULL;
    dst->placeholder_display_text = NULL;
    dst->placeholder_style = NULL;
    dst->selection_style = NULL;
    dst->first_line_style = NULL;
    dst->error_text = NULL;
    dst->col_rules = NULL;
    dst->col_rule_count = 0;
    dst->in_fixed_layer = false;
    dst->is_top_layer = false;
    dst->is_backdrop = false;
    memset(&dst->style, 0, sizeof(dst->style));

    if (!lp_computed_style_clone(&src->style, &dst->style)) return NULL;

    bool oom = false;
    dst->text = lp_snap_strdup(src->text, &oom);
    dst->display_text = lp_snap_strdup(src->display_text, &oom);
    dst->placeholder = lp_snap_strdup(src->placeholder, &oom);
    dst->placeholder_display_text = lp_snap_strdup(src->placeholder_display_text, &oom);
    dst->error_text = lp_snap_strdup(src->error_text, &oom);
    if (oom) return NULL;

    if (src->placeholder_style) {
        dst->placeholder_style = (LpComputedStyle *)calloc(1, sizeof(LpComputedStyle));
        if (!dst->placeholder_style) return NULL;
        if (!lp_computed_style_clone(src->placeholder_style, dst->placeholder_style)) return NULL;
    }
    if (src->selection_style) {
        dst->selection_style = (LpComputedStyle *)calloc(1, sizeof(LpComputedStyle));
        if (!dst->selection_style) return NULL;
        if (!lp_computed_style_clone(src->selection_style, dst->selection_style)) return NULL;
    }
    if (src->first_line_style) {
        dst->first_line_style = (LpComputedStyle *)calloc(1, sizeof(LpComputedStyle));
        if (!dst->first_line_style) return NULL;
        if (!lp_computed_style_clone(src->first_line_style, dst->first_line_style)) return NULL;
    }
    if (src->col_rules && src->col_rule_count > 0) {
        dst->col_rules = (LpColumnRuleRect *)malloc(src->col_rule_count * sizeof(LpColumnRuleRect));
        if (!dst->col_rules) return NULL;
        memcpy(dst->col_rules, src->col_rules, src->col_rule_count * sizeof(LpColumnRuleRect));
        dst->col_rule_count = src->col_rule_count;
    }

    if (is_root) {
        dst->x = 0.0f;
        dst->y = 0.0f;
        dst->abs_x = 0.0f;
        dst->abs_y = 0.0f;
        dst->paint_facts.sticky_dx = 0.0f;
        dst->paint_facts.sticky_dy = 0.0f;
    }

    if (src->svg_container || src->svg_shape) {
        for (size_t i = 0; i < src->child_count; i++) {
            const LpLayoutNode *c = src->children[i];
            if (!c || !c->svg_shape) continue;
            LpLayoutNode *cc = lp_clone_snapshot_rec(dst_doc, c, next_id, false, exclude_nested_vt_named, depth + 1);
            if (!cc || !lp_doc_add_child_plain(dst, cc)) return NULL;
        }
    }

    for (size_t i = 0; i < src->host_child_count; i++) {
        const LpLayoutNode *c = src->host_children[i];
        if (!c || !c->laid_out || lp_layout_used_display(c) == LP_DISP_NONE) continue;
        if (exclude_nested_vt_named && lp_style_has_view_transition_name(&c->style)) continue;
        LpLayoutNode *cc = lp_clone_snapshot_rec(dst_doc, c, next_id, false, exclude_nested_vt_named, depth + 1);
        if (!cc || !lp_styled_doc_add_host_child(dst_doc, dst, cc)) return NULL;
    }

    return dst;
}

LpLayoutNode *lp_styled_doc_clone_snapshot_subtree(LpStyledDocument *dst_doc,
                                                   const LpLayoutNode *src,
                                                   int64_t *next_id,
                                                   bool exclude_nested_vt_named) {
    return lp_clone_snapshot_rec(dst_doc, src, next_id, true, exclude_nested_vt_named, 0);
}

/* ==============================================================================================
 * 7. CSS Scrollbars 1, Scroll Snap 1 & Overscroll Behavior 1 (M7d)
 * ============================================================================================== */

bool lp_layout_scrollbar_geometry(const LpLayoutNode *n, LpScrollbarGeom *out) {
    _Static_assert(LP_SB_OV_VISIBLE == LP_OVERFLOW_VISIBLE &&
                   LP_SB_OV_HIDDEN  == LP_OVERFLOW_HIDDEN &&
                   LP_SB_OV_AUTO    == LP_OVERFLOW_AUTO &&
                   LP_SB_OV_SCROLL  == LP_OVERFLOW_SCROLL &&
                   LP_SB_OV_CLIP    == LP_OVERFLOW_CLIP, "LpOverflow parity");
    _Static_assert(LP_SB_WIDTH_AUTO == LP_SCROLLBAR_WIDTH_AUTO &&
                   LP_SB_WIDTH_THIN == LP_SCROLLBAR_WIDTH_THIN &&
                   LP_SB_WIDTH_NONE == LP_SCROLLBAR_WIDTH_NONE, "LpScrollbarWidth parity");
    _Static_assert(LP_SB_GUTTER_AUTO        == LP_SCROLLBAR_GUTTER_AUTO &&
                   LP_SB_GUTTER_STABLE      == LP_SCROLLBAR_GUTTER_STABLE &&
                   LP_SB_GUTTER_STABLE_BOTH == LP_SCROLLBAR_GUTTER_STABLE_BOTH, "LpScrollbarGutter parity");
    if (!n || !out) return false;
    const LpComputedStyle *s = &n->style;
    bool dark = (s->color_scheme_flags & LP_COLOR_SCHEME_DARK) != 0 &&
                (s->color_scheme_flags & LP_COLOR_SCHEME_LIGHT) == 0;
    return lp_scrollbar_compute_geometry(
        n->width, n->height,
        s->border_left, s->border_top, s->border_right, s->border_bottom,
        n->scroll_width, n->scroll_height,
        n->scroll_offset_x, n->scroll_offset_y,
        (uint8_t)lp_layout_used_overflow_x(n),
        (uint8_t)lp_layout_used_overflow_y(n),
        s->direction_rtl,
        (uint8_t)s->scrollbar_width,
        (uint8_t)s->scrollbar_gutter,
        (s->scrollbar_color_flags & LP_SB_COLOR_SET) != 0,
        s->scrollbar_thumb_color,
        s->scrollbar_track_color,
        dark,
        out);
}

typedef struct {
    LpSnapPoint1D *items;
    size_t         count;
    size_t         cap;
    LpSnapPoint1D  inline_buf[64];
} SnapVec;

static void snap_vec_init(SnapVec *v) {
    v->items = v->inline_buf;
    v->count = 0;
    v->cap = 64;
}

static void snap_vec_free(SnapVec *v) {
    if (v->items && v->items != v->inline_buf) free(v->items);
    v->items = NULL;
    v->count = 0;
    v->cap = 0;
}

static void snap_vec_push(SnapVec *v, float pos, bool stop_always) {
    if (v->count >= v->cap) {
        size_t nc = v->cap * 2u;
        LpSnapPoint1D *nb = (LpSnapPoint1D *)malloc(nc * sizeof(LpSnapPoint1D));
        if (!nb) return;
        memcpy(nb, v->items, v->count * sizeof(LpSnapPoint1D));
        if (v->items != v->inline_buf) free(v->items);
        v->items = nb;
        v->cap = nc;
    }
    v->items[v->count].pos = pos;
    v->items[v->count].stop_always = stop_always;
    v->count++;
}

static float snap_pad_resolve(LpCssLength l, float basis) {
    if (l.kind != LP_LEN_VALUE) return 0.0f;
    float v = l.px + (l.pct * 0.01f) * basis;
    return (isfinite(v) && v > 0.0f) ? v : 0.0f;
}

static void snap_collect_rec(const LpLayoutNode *node,
                             float ox, float oy,
                             float px0, float px1, float py0, float py1,
                             float max_x, float max_y,
                             bool want_x, bool want_y, bool rtl,
                             SnapVec *vx, SnapVec *vy,
                             int depth) {
    if (!node || depth > 64) return;
    for (size_t i = 0; i < node->host_child_count; i++) {
        const LpLayoutNode *c = node->host_children[i];
        if (!c || !c->laid_out || c->list_marker_outside || c->is_table_overlay) continue;
        float cx = ox + c->x;
        float cy = oy + c->y;
        const LpComputedStyle *cs = &c->style;
        bool stop = (cs->scroll_snap_stop == LP_SCROLL_SNAP_STOP_ALWAYS);

        if (want_x && cs->scroll_snap_align_x != LP_SCROLL_SNAP_ALIGN_NONE) {
            float ax0 = cx - cs->scroll_margin_left;
            float ax1 = cx + c->width + cs->scroll_margin_right;
            LpScrollSnapAlign al = cs->scroll_snap_align_x;
            if (rtl) {
                if (al == LP_SCROLL_SNAP_ALIGN_START) al = LP_SCROLL_SNAP_ALIGN_END;
                else if (al == LP_SCROLL_SNAP_ALIGN_END) al = LP_SCROLL_SNAP_ALIGN_START;
            }
            float p = 0.0f;
            if (al == LP_SCROLL_SNAP_ALIGN_START)       p = ax0 - px0;
            else if (al == LP_SCROLL_SNAP_ALIGN_END)    p = ax1 - px1;
            else                                        p = 0.5f * (ax0 + ax1) - 0.5f * (px0 + px1);
            p = fmaxf(0.0f, fminf(max_x, p));
            snap_vec_push(vx, p, stop);
        }
        if (want_y && cs->scroll_snap_align_y != LP_SCROLL_SNAP_ALIGN_NONE) {
            float ay0 = cy - cs->scroll_margin_top;
            float ay1 = cy + c->height + cs->scroll_margin_bottom;
            LpScrollSnapAlign al = cs->scroll_snap_align_y;
            float p = 0.0f;
            if (al == LP_SCROLL_SNAP_ALIGN_START)       p = ay0 - py0;
            else if (al == LP_SCROLL_SNAP_ALIGN_END)    p = ay1 - py1;
            else                                        p = 0.5f * (ay0 + ay1) - 0.5f * (py0 + py1);
            p = fmaxf(0.0f, fminf(max_y, p));
            snap_vec_push(vy, p, stop);
        }

        /* CSS Scroll Snap 1 §4.1: stop descending at nested scroll containers. */
        if (c->scroll_x || c->scroll_y) continue;
        snap_collect_rec(c, cx, cy, px0, px1, py0, py1, max_x, max_y, want_x, want_y, rtl, vx, vy, depth + 1);
    }
}

bool lp_scroll_snap_resolve(const LpLayoutNode *container,
                            float current_x, float current_y,
                            float target_x, float target_y,
                            float *out_x, float *out_y) {
    if (!container) return false;
    const LpComputedStyle *s = &container->style;
    float res_x = target_x, res_y = target_y;
    if (s->scroll_snap_axis == LP_SCROLL_SNAP_NONE) {
        if (out_x) *out_x = res_x;
        if (out_y) *out_y = res_y;
        return false;
    }

    float port_x0 = s->border_left + container->scrollbar_gutter_left;
    float port_y0 = s->border_top;
    float client_w = fmaxf(0.0f, container->width - port_x0 - s->border_right - container->scrollbar_gutter_right);
    float client_h = fmaxf(0.0f, container->height - port_y0 - s->border_bottom - container->scrollbar_gutter_bottom);
    float max_x = fmaxf(0.0f, container->scroll_width - client_w);
    float max_y = fmaxf(0.0f, container->scroll_height - client_h);

    float sp_l = snap_pad_resolve(s->scroll_padding_left, client_w);
    float sp_r = snap_pad_resolve(s->scroll_padding_right, client_w);
    float sp_t = snap_pad_resolve(s->scroll_padding_top, client_h);
    float sp_b = snap_pad_resolve(s->scroll_padding_bottom, client_h);
    float px0 = sp_l, px1 = fmaxf(px0, client_w - sp_r);
    float py0 = sp_t, py1 = fmaxf(py0, client_h - sp_b);

    bool want_x = container->scroll_x &&
                  (s->scroll_snap_axis == LP_SCROLL_SNAP_X || s->scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
    bool want_y = container->scroll_y &&
                  (s->scroll_snap_axis == LP_SCROLL_SNAP_Y || s->scroll_snap_axis == LP_SCROLL_SNAP_BOTH);
    bool mandatory = (s->scroll_snap_strictness == LP_SCROLL_SNAP_MANDATORY);

    SnapVec vx, vy;
    snap_vec_init(&vx);
    snap_vec_init(&vy);
    snap_collect_rec(container, -port_x0, -port_y0, px0, px1, py0, py1,
                     max_x, max_y, want_x, want_y, s->direction_rtl, &vx, &vy, 0);

    bool snapped = false;
    if (want_x && vx.count > 0) {
        float picked = res_x;
        if (lp_scroll_snap_pick_1d(vx.items, vx.count, current_x, fmaxf(0.0f, fminf(max_x, target_x)),
                                   fmaxf(0.0f, px1 - px0), mandatory, &picked)) {
            res_x = picked;
            snapped = true;
        }
    }
    if (want_y && vy.count > 0) {
        float picked = res_y;
        if (lp_scroll_snap_pick_1d(vy.items, vy.count, current_y, fmaxf(0.0f, fminf(max_y, target_y)),
                                   fmaxf(0.0f, py1 - py0), mandatory, &picked)) {
            res_y = picked;
            snapped = true;
        }
    }

    snap_vec_free(&vx);
    snap_vec_free(&vy);
    if (out_x) *out_x = res_x;
    if (out_y) *out_y = res_y;
    return snapped;
}

const LpLayoutNode *lp_scroll_chain_step(const LpStyledDocument *doc,
                                         float vx, float vy,
                                         float dx, float dy,
                                         float *out_nx, float *out_ny) {
    if (!doc || !doc->root) return NULL;
    const LpLayoutNode *cur = lp_styled_doc_hit_test(doc, vx, vy, false);
    if (!cur) cur = lp_styled_doc_hit_scroll_container(doc, vx, vy);
    if (!cur) cur = doc->root;

    bool blocked_x = false;
    bool blocked_y = false;

    for (const LpLayoutNode *sc = cur; sc != NULL; sc = sc->host_parent) {
        LpOverflow ox = lp_layout_used_overflow_x(sc);
        LpOverflow oy = lp_layout_used_overflow_y(sc);
        bool user_x = (ox == LP_OVERFLOW_AUTO || ox == LP_OVERFLOW_SCROLL);
        bool user_y = (oy == LP_OVERFLOW_AUTO || oy == LP_OVERFLOW_SCROLL);
        if (!user_x && !user_y) continue;

        float client_w = fmaxf(0.0f, sc->width - sc->style.border_left - sc->style.border_right -
                                     sc->scrollbar_gutter_left - sc->scrollbar_gutter_right);
        float client_h = fmaxf(0.0f, sc->height - sc->style.border_top - sc->style.border_bottom -
                                     sc->scrollbar_gutter_bottom);
        float max_x = fmaxf(0.0f, sc->scroll_width - client_w);
        float max_y = fmaxf(0.0f, sc->scroll_height - client_h);

        float old_x = sc->scroll_offset_x;
        float old_y = sc->scroll_offset_y;
        float nx = (user_x && !blocked_x) ? fmaxf(0.0f, fminf(max_x, old_x + dx)) : old_x;
        float ny = (user_y && !blocked_y) ? fmaxf(0.0f, fminf(max_y, old_y + dy)) : old_y;

        if ((fabsf(nx - old_x) > 0.01f || fabsf(ny - old_y) > 0.01f) &&
            sc->style.scroll_snap_axis != LP_SCROLL_SNAP_NONE) {
            float sx = nx, sy = ny;
            if (lp_scroll_snap_resolve(sc, old_x, old_y, nx, ny, &sx, &sy)) {
                nx = sx;
                ny = sy;
            }
        }

        if (fabsf(nx - old_x) > 0.01f || fabsf(ny - old_y) > 0.01f) {
            if (out_nx) *out_nx = nx;
            if (out_ny) *out_ny = ny;
            return sc;
        }

        /* Container could not move on the requested axis: enforce overscroll-behavior chaining gate. */
        if (user_x && fabsf(dx) > 0.01f && sc->style.overscroll_behavior_x != LP_OVERSCROLL_AUTO) {
            blocked_x = true;
        }
        if (user_y && fabsf(dy) > 0.01f && sc->style.overscroll_behavior_y != LP_OVERSCROLL_AUTO) {
            blocked_y = true;
        }
        if ((fabsf(dx) <= 0.01f || blocked_x) && (fabsf(dy) <= 0.01f || blocked_y)) {
            return NULL;
        }
    }
    return NULL;
}
