/*
 * Lakeport Desktop (Linux C11) — .lpcss v1 Binary Parser, CSS Cascade L5, and Value Evaluator
 *
 * Implements Doc 136 §2 and Doc 139 §3–4 in dependency-free C11:
 *   - LPCS header + String Table + Rule Table + @keyframes Table parser
 *   - Right-to-left selector matcher (tag, .class, [data-*], :hover/:focus/:active/:disabled, ::before/::after)
 *   - CSS Cascade Level 5 (@layer, !important inversion, specificity, sourceOrder, UA defaults)
 *   - Custom properties (--*) inheritance + cycle-safe var(--x, fallback) substitution
 *   - Lengths & math functions: calc(), min(), max(), clamp() with px/rem/em/%/vw/vh/vmin/vmax
 *   - Colors (#hex, rgb/rgba, hsl/hsla, color-mix, transparent, currentColor, named colors)
 *   - Linear & radial gradients, multi-layer box-shadow, border-radius, 2D transform, aspect-ratio
 *   - Grid track templates (fr, px/rem/%, auto, min-content, max-content, minmax(), repeat())
 */
#ifndef LAKEPORT_LPCSS_NATIVE_H
#define LAKEPORT_LPCSS_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp2_wire_native.h"
#include "lp_native_pure.h"
#include "lp_color_gradient.h"
#include "lp_filter_native.h"
#include "lp_transform3d_native.h"
#include "lp_mask_native.h"
#include "lp_bg_blend_native.h"
#include "lp_border_image_native.h"
#include "lp_clip_path_native.h"
#include "lp_shape_outside_native.h"
#include "lp_motion_path_native.h"
#include "lp_list_table_native.h"
#include "lp_multicol_float_native.h"
#include "lp_generated_content_native.h"
#include "lp_font_face_native.h"
#include "lp_hyphen_native.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ---- TagKind & Pseudo-State Constants -------------------------------------------------------- */
#define LPCSS_MAGIC              0x5343504Cu /* "LPCS" */
#define LPCSS_VERSION            1u

#define LP_TAG_KIND_DIV          0
#define LP_TAG_KIND_SPAN         1
#define LP_TAG_KIND_HEADER       2
#define LP_TAG_KIND_SECTION      3
#define LP_TAG_KIND_MAIN         4
#define LP_TAG_KIND_ASIDE        5
#define LP_TAG_KIND_FOOTER       6
#define LP_TAG_KIND_NAV          7
#define LP_TAG_KIND_H1           8
#define LP_TAG_KIND_H2           9
#define LP_TAG_KIND_H3           10
#define LP_TAG_KIND_P            11
#define LP_TAG_KIND_BUTTON       12
#define LP_TAG_KIND_INPUT        13
#define LP_TAG_KIND_TEXTAREA     14
#define LP_TAG_KIND_A            15
#define LP_TAG_KIND_COUNT        16

#define LP_TAG_MATCH_HTML        0xFD
#define LP_TAG_MATCH_BODY        0xFC
#define LP_TAG_MATCH_ROOT        0xFE
#define LP_TAG_MATCH_ANY         0xFF
#define LP_TAG_KIND_RAW_TEXT     (-1)
#define LP_TAG_KIND_DOCUMENT     (-2)
/* CSS query roles only; these are not canonical Core/transport tags. */
#define LP_TAG_KIND_HTML         (-3)
#define LP_TAG_KIND_BODY         (-4)

#define LP_PSEUDO_HOVER          0x01u
#define LP_PSEUDO_FOCUS          0x02u
#define LP_PSEUDO_ACTIVE         0x04u
#define LP_PSEUDO_DISABLED       0x08u
#define LP_PSEUDO_BEFORE         0x10u
#define LP_PSEUDO_AFTER          0x20u
#define LP_PSEUDO_MARKER         0x30u /* requires LPCS flag 8192 */
#define LP_PSEUDO_PLACEHOLDER    0x40u /* requires LPCS flag 8 */
#define LP_PSEUDO_SELECTION      0x50u /* requires LPCS flag 8192 */
#define LP_PSEUDO_BACKDROP       0x60u /* requires LPCS flag 8192 */
#define LP_PSEUDO_EXTENDED       0x70u /* requires LPCS flag 8192 + ext_pseudo_element byte */
#define LP_PSEUDO_CHECKED        0x80u /* requires LPCS flag 1024 */
#define LP_PSEUDO_CLASS_MASK     (0x0Fu | LP_PSEUDO_CHECKED)
#define LP_PSEUDO_ELEMENT_MASK   0x70u
#define LP_PSEUDO_EL(flags)      ((uint8_t)((flags) & LP_PSEUDO_ELEMENT_MASK))
#define LP_EXT_PSEUDO_NONE                       0u
#define LP_EXT_PSEUDO_FIRST_LINE                 1u
#define LP_EXT_PSEUDO_FIRST_LETTER               2u
#define LP_EXT_PSEUDO_FILE_SELECTOR_BUTTON       3u
#define LP_EXT_PSEUDO_VIEW_TRANSITION            4u
#define LP_EXT_PSEUDO_VIEW_TRANSITION_GROUP      5u
#define LP_EXT_PSEUDO_VIEW_TRANSITION_IMAGE_PAIR 6u
#define LP_EXT_PSEUDO_VIEW_TRANSITION_OLD        7u
#define LP_EXT_PSEUDO_VIEW_TRANSITION_NEW        8u

#define LP_MEDIA_MIN_WIDTH       0x01u
#define LP_MEDIA_MAX_WIDTH       0x02u
#define LP_MEDIA_DARK            0x04u
#define LP_MEDIA_LIGHT           0x08u
#define LP_MEDIA_HOVER           0x10u

#define LP_EXT_MEDIA_MIN_HEIGHT  0x01u
#define LP_EXT_MEDIA_MAX_HEIGHT  0x02u
#define LP_EXT_MEDIA_PORTRAIT    0x04u
#define LP_EXT_MEDIA_LANDSCAPE   0x08u
#define LP_EXT_MEDIA_MIN_ASPECT  0x10u
#define LP_EXT_MEDIA_MAX_ASPECT  0x20u
#define LP_EXT_MEDIA_MIN_WIDTH_STRICT   0x040u
#define LP_EXT_MEDIA_MAX_WIDTH_STRICT   0x080u
#define LP_EXT_MEDIA_MIN_HEIGHT_STRICT  0x100u
#define LP_EXT_MEDIA_MAX_HEIGHT_STRICT  0x200u
#define LP_EXT_MEDIA_MIN_ASPECT_STRICT  0x400u
#define LP_EXT_MEDIA_MAX_ASPECT_STRICT  0x800u
#define LP_EXT_MEDIA_KNOWN              0xfffu

#define LP_PRED_IS                          1u
#define LP_PRED_WHERE                       2u
#define LP_PRED_NOT                         3u
#define LP_PRED_HAS                         4u
#define LP_PRED_DIR_LTR                     5u /* :dir(ltr), requires LPCS flag 1024, 0 branches */
#define LP_PRED_DIR_RTL                     6u /* :dir(rtl), requires LPCS flag 1024, 0 branches */
#define LP_PRED_DIR_OTHER                   7u /* :dir(<other valid ident>), requires LPCS flag 1024, 0 branches, never matches */
#define LP_PRED_SCOPE                       8u /* :scope, requires LPCS flag 0x8000 + ext_flags LP_EXT_FLAG_SCOPE, 0 branches */
#define LP_PRED_ACTIVE_VIEW_TRANSITION      9u /* :active-view-transition, requires LPCS flag 0x8000 + LP_EXT_FLAG_VIEW_TRANSITION */
#define LP_PRED_ACTIVE_VIEW_TRANSITION_TYPE 10u /* :active-view-transition-type(<custom-ident>#), requires 0x8000 + LP_EXT_FLAG_VIEW_TRANSITION */
#define LP_PRED_LANG                        11u /* :lang(<language-range>#), requires 0x8000 + LP_EXT_FLAG_LANG */

/* Extensible trailer flags under LPCS header flag 0x8000 (u32 ext_flags after @font-face). */
#define LP_EXT_FLAG_SCOPE               0x00000001u
#define LP_EXT_FLAG_STARTING_STYLE      0x00000002u
#define LP_EXT_FLAG_SCROLL_STATE        0x00000004u
#define LP_EXT_FLAG_COUNTER_STYLE       0x00000008u
#define LP_EXT_FLAG_POSITION_TRY        0x00000010u
#define LP_EXT_FLAG_FONT_FEATURE_VALUES 0x00000020u
#define LP_EXT_FLAG_FONT_PALETTE_VALUES 0x00000040u
#define LP_EXT_FLAG_VIEW_TRANSITION     0x00000080u
#define LP_EXT_FLAG_LANG                0x00000100u
#define LP_EXT_FLAGS_KNOWN              (LP_EXT_FLAG_SCOPE | LP_EXT_FLAG_STARTING_STYLE | LP_EXT_FLAG_SCROLL_STATE | LP_EXT_FLAG_COUNTER_STYLE | LP_EXT_FLAG_POSITION_TRY | LP_EXT_FLAG_FONT_FEATURE_VALUES | LP_EXT_FLAG_FONT_PALETTE_VALUES | LP_EXT_FLAG_VIEW_TRANSITION | LP_EXT_FLAG_LANG)

/* LPCS flags bit 1 appends a u32 requirements mask per rule after registrations.
 * The same bits describe known true viewport facts. Omit unknown facts. */
#define LP_MEDIA_REQ_SCREEN             (1u << 0)
#define LP_MEDIA_REQ_PRINT              (1u << 1)
#define LP_MEDIA_REQ_MOTION_REDUCE      (1u << 2)
#define LP_MEDIA_REQ_MOTION_NO_PREF     (1u << 3)
#define LP_MEDIA_REQ_HOVER              (1u << 4)
#define LP_MEDIA_REQ_HOVER_NONE         (1u << 5)
#define LP_MEDIA_REQ_POINTER_NONE       (1u << 6)
#define LP_MEDIA_REQ_POINTER_COARSE     (1u << 7)
#define LP_MEDIA_REQ_POINTER_FINE       (1u << 8)
#define LP_MEDIA_REQ_ANY_HOVER          (1u << 9)
#define LP_MEDIA_REQ_ANY_HOVER_NONE     (1u << 10)
#define LP_MEDIA_REQ_ANY_POINTER_NONE   (1u << 11)
#define LP_MEDIA_REQ_ANY_POINTER_COARSE (1u << 12)
#define LP_MEDIA_REQ_ANY_POINTER_FINE   (1u << 13)
#define LP_MEDIA_REQUIREMENTS_KNOWN     0x3fffu
#define LP_MEDIA_DESKTOP_DEFAULT (LP_MEDIA_REQ_SCREEN | LP_MEDIA_REQ_MOTION_NO_PREF | LP_MEDIA_REQ_HOVER | \
    LP_MEDIA_REQ_POINTER_FINE | LP_MEDIA_REQ_ANY_HOVER | LP_MEDIA_REQ_ANY_POINTER_FINE)

/* ---- Viewport Context ------------------------------------------------------------------------ */
typedef struct {
    float width_px;
    float height_px;
    float density;
    float font_scale;
    bool  dark;
    uint32_t media_environment;
    bool media_environment_set; /* false preserves legacy desktop defaults */
} LpViewport;

static inline LpViewport lp_viewport_make(float width, float height, float density, float font_scale, bool dark) {
    LpViewport vp = {width, height, density, font_scale, dark, 0, false};
    return vp;
}
static inline void lp_viewport_set_media_environment(LpViewport *vp, uint32_t environment) {
    vp->media_environment = environment;
    vp->media_environment_set = true;
}
static inline uint32_t lp_viewport_media_environment(LpViewport vp) {
    return vp.media_environment_set ? vp.media_environment : LP_MEDIA_DESKTOP_DEFAULT;
}

/* ---- Binary .lpcss v1 Structures ------------------------------------------------------------- */
typedef struct {
    const char *name;
    uint8_t     op;    /* 0 existence, 1 equality, 2 token, 3 dash-prefix, 4 prefix, 5 suffix, 6 substring */
    const char *value; /* "" if op == 0 */
    uint8_t flags; /* 0 sensitive/default,1 ASCII i,2 explicit s */
    uint8_t namespace_kind; /* 0 data short name,1 standard full name */
} LpCssAttrMatch;

enum {
    LP_STRUCT_NTH_CHILD=1, LP_STRUCT_NTH_LAST_CHILD=2, LP_STRUCT_ONLY_CHILD=3,
    LP_STRUCT_NTH_OF_TYPE=4, LP_STRUCT_NTH_LAST_OF_TYPE=5, LP_STRUCT_ONLY_OF_TYPE=6
};
typedef struct {
    uint8_t kind;
    bool negated;
    int32_t a, b;
} LpCssStructuralTest;

typedef struct LpCssCompound LpCssCompound;

typedef struct {
    uint8_t        leading_comb; /* HAS: 1 descendant,2 child,3 adjacent,4 general sibling;0 otherwise */
    LpCssCompound *chain;        /* Right-to-left chain; HAS leading edge connects anchor to leftmost compound. */
    uint8_t        chain_len;
} LpCssSelectorBranch;

typedef struct {
    uint8_t              kind; /* LP_PRED_* */
    LpCssSelectorBranch *branches;
    uint8_t              branch_count;
    const char         **vt_types;      /* borrows stylesheet strings; non-NULL when kind == LP_PRED_ACTIVE_VIEW_TRANSITION_TYPE */
    uint8_t              vt_type_count;
} LpCssFuncPred;

struct LpCssCompound {
    uint8_t         combinator_to_right; /* 0 target, 1 descendant, 2 child, 3 adjacent sibling, 4 general sibling */
    uint8_t         tag_match;           /* 0..14, FC body, FD html, FE :root, FF *; FC/FD require flag256 */
    uint8_t         pseudo_flags;        /* LP_PSEUDO_* */
    uint8_t         ext_pseudo_element;  /* LP_EXT_PSEUDO_* when LP_PSEUDO_EL(pseudo_flags) == LP_PSEUDO_EXTENDED */
    const char     *vt_name;             /* NULL = wildcard (* or class-only); borrows stylesheet string */
    const char    **vt_classes;          /* borrows stylesheet strings */
    uint8_t         vt_class_count;
    const char    **classes;
    uint8_t         class_count;
    LpCssAttrMatch *attrs;
    uint8_t         attr_count;
    LpCssFuncPred  *preds;
    uint8_t         pred_count;
    LpCssStructuralTest *structural_tests;
    uint8_t         structural_test_count;
};

typedef struct {
    const char *property;
    const char *raw_value;
    bool        important;
    uint16_t    decl_index;
} LpCssDecl;

/* Bounded postfix supports programs. Strings borrow stylesheet storage. */
typedef enum { LP_SUPPORTS_FALSE=0, LP_SUPPORTS_TRUE=1, LP_SUPPORTS_UNKNOWN=2 } LpSupportsResult;
typedef struct { uint8_t opcode; const char *property; const char *value; } LpCssSupportsInstruction;
#define LP_SUPPORTS_MAX_OPS 256u
#define LP_SUPPORTS_MAX_STACK 64u
/* @container size query (LPCS header flag 512). Axis 0 width/inline-size,
 * 1 height/block-size, 2 aspect-ratio, 3 orientation; op 0 >=, 1 >, 2 <=, 3 <
 * (orientation: 0 portrait, 1 landscape); unit 0 px, 1 rem, 2 em (flag 2048
 * also admits 3 ch, 4 rch). */
typedef struct { uint8_t axis, op, unit; float value; } LpCssContainerAtom;
typedef struct {
    const char         *name;  /* NULL = any container; borrows stylesheet string */
    LpCssContainerAtom *atoms;
    uint8_t             atom_count;
} LpCssContainerQuery;
enum { LP_CQUERY_OP_ATOM=1, LP_CQUERY_OP_NOT=2, LP_CQUERY_OP_AND=3, LP_CQUERY_OP_OR=4, LP_CQUERY_OP_STYLE=5, LP_CQUERY_OP_SCROLL_STATE=6 };
enum { LP_SS_FEAT_STUCK=1, LP_SS_FEAT_SNAPPED=2, LP_SS_FEAT_SCROLLABLE=3 };
enum {
    LP_SS_VAL_BOOL=0, LP_SS_VAL_NONE=1,
    LP_SS_VAL_TOP=2, LP_SS_VAL_RIGHT=3, LP_SS_VAL_BOTTOM=4, LP_SS_VAL_LEFT=5,
    LP_SS_VAL_BLOCK_START=6, LP_SS_VAL_INLINE_START=7, LP_SS_VAL_BLOCK_END=8, LP_SS_VAL_INLINE_END=9,
    LP_SS_VAL_X=10, LP_SS_VAL_Y=11, LP_SS_VAL_INLINE=12, LP_SS_VAL_BLOCK=13, LP_SS_VAL_BOTH=14
};
#define LP_SS_EDGE_TOP    0x01u
#define LP_SS_EDGE_RIGHT  0x02u
#define LP_SS_EDGE_BOTTOM 0x04u
#define LP_SS_EDGE_LEFT   0x08u
#define LP_SS_SNAP_X      0x01u
#define LP_SS_SNAP_Y      0x02u
typedef struct {
    uint8_t            opcode;
    LpCssContainerAtom atom;       /* valid when opcode == LP_CQUERY_OP_ATOM */
    const char        *style_prop; /* valid when opcode == LP_CQUERY_OP_STYLE; borrows stylesheet string */
    const char        *style_val;  /* NULL = boolean existence style(--prop); else borrows stylesheet string */
    uint8_t            ss_feature; /* valid when opcode == LP_CQUERY_OP_SCROLL_STATE (LP_SS_FEAT_*) */
    uint8_t            ss_value;   /* valid when opcode == LP_CQUERY_OP_SCROLL_STATE (LP_SS_VAL_*) */
} LpCssContainerOp;
typedef struct {
    const char       *name;    /* NULL = any container; borrows stylesheet string */
    LpCssContainerOp *ops;
    uint8_t           op_count;
} LpCssContainerBranch;
typedef struct {
    LpCssContainerBranch *branches; /* disjunction (OR) of comma-separated branches */
    uint8_t               branch_count;
} LpCssContainerGroup;
#define LP_CONTAINER_QUERIES_MAX 8u
#define LP_CONTAINER_ATOMS_MAX 16u
#define LP_CONTAINER_BRANCHES_MAX 16u
#define LP_CONTAINER_OPS_MAX 64u
#define LP_CONTAINER_STACK_MAX 32u
#define LP_CONTAINER_NAMES_MAX 8u
enum { LP_CONTAINER_NORMAL=0, LP_CONTAINER_INLINE_SIZE=1, LP_CONTAINER_SIZE=2, LP_CONTAINER_SCROLL_STATE=4 };
#define LP_CONTAINER_SIZE_MASK (LP_CONTAINER_INLINE_SIZE | LP_CONTAINER_SIZE)

#define LP_SCOPE_MAX_DEPTH       16u
#define LP_SCOPE_MAX_BRANCHES    64u
typedef struct {
    LpCssSelectorBranch *root_branches;  /* NULL / count 0 = implicit document/root scope */
    uint8_t              root_count;
    LpCssSelectorBranch *limit_branches; /* NULL / count 0 = no donut limit */
    uint8_t              limit_count;
} LpCssScope;

typedef struct {
    uint16_t       layer_order;
    uint32_t       source_order;
    uint32_t       rule_index;
    uint32_t       specificity;
    uint8_t        media_flags;
    uint32_t       media_requirements;
    float          min_width_px;
    float          max_width_px;
    uint32_t       ext_media_flags; /* LPCS flag64 table, after supports programs */
    float          min_height_px;
    float          max_height_px;
    float          min_aspect_ratio;
    float          max_aspect_ratio;
    LpCssCompound *chain; /* chain[0] matches target, chain[1..] match ancestors */
    uint8_t        chain_len;
    LpCssDecl     *decls;
    uint16_t       decl_count;
    LpCssSupportsInstruction *supports;
    uint16_t       supports_count;
    LpCssContainerQuery *containers; /* conjunction; each selects its own query container */
    uint8_t        container_count;
    LpCssContainerGroup *ext_containers; /* conjunction of comma-list groups (flag 2048) */
    uint8_t        ext_container_count;
    uint32_t      *scope_indices; /* outermost to innermost indices into sheet->scopes (flag 0x8000 + ext_flag 1) */
    uint8_t        scope_count;
    bool           is_starting_style; /* @starting-style rule (flag 0x8000 + ext_flag 2) */
} LpCssRule;

/* Shared cascade and animation-rule media admission. */
bool lpcss_media_matches(const LpCssRule *rule, LpViewport viewport);
LpSupportsResult lpcss_supports_declaration(const char *property,const char *value);
LpSupportsResult lpcss_supports_evaluate(const LpCssRule *rule);
/* Unknown conditions diagnose and fail closed, including under NOT. */
bool lpcss_supports_matches(const LpCssRule *rule);

typedef struct {
    float      offset; /* [0.0, 1.0] */
    LpCssDecl *decls;
    uint16_t   decl_count;
} LpCssKeyframeStop;

typedef struct {
    const char        *name;
    LpCssKeyframeStop *stops;
    uint16_t           stop_count;
} LpCssKeyframes;

typedef struct {
    const char *name;
    bool        inherits;
    const char *initial_value; /* NULL if guaranteed-invalid (no initial-value) */
    const char *syntax; /* metadata-only fallback; descriptor records admit per compute */
    LpCssDecl *descriptors; /* owned array; strings borrow the stylesheet table */
    uint16_t descriptor_count;
    bool descriptors_present; /* distinguishes empty block from legacy metadata */
} LpCssPropertyDef;

typedef struct {
    char *property; /* owned UTF-8 */
    char *value;    /* owned UTF-8 (up to 32 MB for data: font URIs) */
} LpCssFontFaceRawDecl;

typedef struct {
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssFontFaceRawDecl     *raw_decls;
    uint16_t                  raw_decl_count;
    LpFontFaceDesc            parsed;
} LpCssFontFace;

typedef struct {
    const char *property; /* borrows stylesheet string */
    const char *value;    /* borrows stylesheet string */
} LpCssCounterStyleDecl;

typedef struct {
    const char               *name; /* borrows stylesheet string */
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssCounterStyleDecl    *descriptors;
    uint16_t                  descriptor_count;
} LpCssCounterStyle;

typedef struct {
    const char *property; /* borrows stylesheet string */
    const char *value;    /* borrows stylesheet string */
} LpCssPositionTryDecl;

typedef struct {
    const char               *name; /* borrows stylesheet string (<dashed-ident>) */
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssPositionTryDecl     *descriptors;
    uint16_t                  descriptor_count;
} LpCssPositionTry;

typedef enum {
    LP_FFV_STYLISTIC         = 1,
    LP_FFV_STYLESET          = 2,
    LP_FFV_CHARACTER_VARIANT = 3,
    LP_FFV_SWASH             = 4,
    LP_FFV_ORNAMENTS         = 5,
    LP_FFV_ANNOTATION        = 6
} LpFontFeatureValueKind;

typedef struct {
    uint8_t     kind;  /* LpFontFeatureValueKind (1..6) */
    const char *name;  /* borrows stylesheet string (case-sensitive) */
    const char *value; /* borrows stylesheet string (space-separated uints) */
} LpCssFontFeatureEntry;

typedef struct {
    const char               *families; /* borrows stylesheet string (comma-separated family names) */
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssFontFeatureEntry    *entries;
    uint16_t                  entry_count;
} LpCssFontFeatureValues;

typedef struct {
    const char *property; /* borrows stylesheet string */
    const char *value;    /* borrows stylesheet string */
} LpCssFontPaletteDecl;

typedef struct {
    const char               *name; /* borrows stylesheet string (<dashed-ident>) */
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssFontPaletteDecl     *descriptors;
    uint16_t                  descriptor_count;
} LpCssFontPaletteValues;

typedef struct {
    const char *property; /* borrows stylesheet string ("navigation" or "types") */
    const char *value;    /* borrows stylesheet string */
} LpCssViewTransitionDecl;

typedef struct {
    uint8_t                   media_flags;
    float                     min_width_px;
    float                     max_width_px;
    uint32_t                  media_requirements;
    uint32_t                  ext_media_flags;
    float                     min_height_px;
    float                     max_height_px;
    float                     min_aspect_ratio;
    float                     max_aspect_ratio;
    LpCssSupportsInstruction *supports;
    uint16_t                  supports_count;
    LpCssViewTransitionDecl  *descriptors;
    uint16_t                  descriptor_count;
    uint16_t                  layer_order;
    uint32_t                  source_order;
} LpCssViewTransitionRule;

#define LP_VT_MAX_CLASSES 32u
#define LP_VT_MAX_TYPES   32u

typedef enum {
    LP_VT_NAV_NONE = 0,
    LP_VT_NAV_AUTO = 1
} LpViewTransitionNav;

typedef struct {
    LpViewTransitionNav navigation;
    char               *types[LP_VT_MAX_TYPES]; /* owned */
    uint8_t             type_count;
} LpViewTransitionConfig;

typedef enum {
    LP_VT_NAME_NONE          = 0,
    LP_VT_NAME_IDENT         = 1,
    LP_VT_NAME_MATCH_ELEMENT = 2
} LpViewTransitionNameKind;

typedef struct {
    LpViewTransitionNameKind name_kind;
    bool                     name_explicit; /* true when author explicitly set view-transition-name (incl. none on html) */
    char                    *name;          /* owned when name_kind == LP_VT_NAME_IDENT */
    char                    *classes[LP_VT_MAX_CLASSES]; /* owned */
    uint8_t                  class_count;
} LpViewTransitionProps;

typedef struct {
    char                   **strings;
    uint32_t                 string_count;
    LpCssRule               *rules;
    uint32_t                 rule_count;
    LpCssKeyframes          *keyframes;
    uint32_t                 keyframes_count;
    LpCssPropertyDef        *prop_defs;
    uint32_t                 prop_def_count;
    LpCssFontFace           *font_faces;
    uint32_t                 font_face_count;
    LpCssScope              *scopes;
    uint32_t                 scope_count;
    LpCssCounterStyle       *counter_styles;
    uint32_t                 counter_style_count;
    LpCssPositionTry        *position_tries;
    uint32_t                 position_try_count;
    LpCssFontFeatureValues  *font_feature_values;
    uint32_t                 font_feature_values_count;
    LpCssFontPaletteValues  *font_palette_values;
    uint32_t                 font_palette_values_count;
    LpCssViewTransitionRule *view_transition_rules;
    uint32_t                 view_transition_rule_count;
    bool                     has_before_rules;
    bool                     has_after_rules;
    bool                     has_starting_style_rules;
    bool                     has_placeholder_rules;
    bool                     has_marker_rules;
    bool                     has_selection_rules;
    bool                     has_backdrop_rules;
    bool                     has_first_line_rules;
    bool                     has_first_letter_rules;
    bool                     has_file_selector_button_rules;
    bool                     has_view_transition_rules;
    bool                     has_container_rules;
    bool                     requires_root_context; /* flag256 or supplemental root identities */
    bool                     has_legacy_root_aliases; /* old FE cannot distinguish html/body/:root */
} LpCssStylesheet;

void                  lpcss_stylesheet_free(LpCssStylesheet *s);
bool                  lpcss_parse(const uint8_t *bytes, size_t len, LpCssStylesheet *out, char *err, size_t err_cap);
bool                  lpcss_supplement_from_css(LpCssStylesheet *s, const char *css, size_t len);
const LpCssKeyframes *lpcss_find_keyframes(const LpCssStylesheet *s, const char *name);
bool                  lpcss_font_face_matches(const LpCssFontFace *ff, LpViewport viewport);
bool                  lpcss_counter_style_matches(const LpCssCounterStyle *cs, LpViewport viewport);
bool                  lpcss_build_counter_style_registry(const LpCssStylesheet *sheet, LpViewport viewport, LpCounterStyleRegistry *out_reg);
bool                  lpcss_position_try_matches(const LpCssPositionTry *pt, LpViewport viewport);
bool                  lpcss_font_feature_values_matches(const LpCssFontFeatureValues *ffv, LpViewport viewport);
bool                  lpcss_font_palette_values_matches(const LpCssFontPaletteValues *fpv, LpViewport viewport);
bool                  lpcss_view_transition_rule_matches(const LpCssViewTransitionRule *vt, LpViewport viewport);
void                  lpcss_resolve_view_transition_config(const LpCssStylesheet *sheet, LpViewport viewport, LpViewTransitionConfig *out);
void                  lp_view_transition_config_free(LpViewTransitionConfig *cfg);

/* ---- Computed Style Value Types -------------------------------------------------------------- */
typedef enum {
    LP_LEN_AUTO = 0,
    LP_LEN_NONE,
    LP_LEN_MIN_CONTENT,
    LP_LEN_MAX_CONTENT,
    LP_LEN_FIT_CONTENT,
    LP_LEN_VALUE,      /* px + (pct / 100.0f) * basis */
    LP_LEN_CLAMP       /* clamp/min/max or nested RPN expression when % mixed with px */
} LpLenKind;

#define LP_EXPR_PUSH_TERM 1u
#define LP_EXPR_ADD       2u
#define LP_EXPR_SUB       3u
#define LP_EXPR_MUL       4u
#define LP_EXPR_DIV       5u
#define LP_EXPR_MIN2          6u
#define LP_EXPR_MAX2          7u
#define LP_EXPR_ABS           8u
#define LP_EXPR_SIGN          9u
#define LP_EXPR_ROUND_NEAREST 10u
#define LP_EXPR_ROUND_UP      11u
#define LP_EXPR_ROUND_DOWN    12u
#define LP_EXPR_ROUND_TO_ZERO 13u
#define LP_EXPR_MOD           14u
#define LP_EXPR_REM           15u
#define LP_EXPR_HYPOT2        16u
#define LP_EXPR_PUSH_SIZE     17u
#define LP_EXPR_CALC_SIZE_TAG 18u

typedef enum {
    LP_CS_BASIS_NONE        = 0,
    LP_CS_BASIS_AUTO        = 1,
    LP_CS_BASIS_MIN_CONTENT = 2,
    LP_CS_BASIS_MAX_CONTENT = 3,
    LP_CS_BASIS_FIT_CONTENT = 4,
    LP_CS_BASIS_STRETCH     = 5,
    LP_CS_BASIS_CONTENT     = 6,
    LP_CS_BASIS_ANY         = 7,
    LP_CS_BASIS_LENGTH      = 8
} LpCalcSizeBasis;

typedef struct {
    LpLenKind kind;
    float     px;
    float     pct;
    /* Optional clamp/min/max bounds (used when kind == LP_LEN_CLAMP and expr_len == 0) */
    float     min_px, min_pct;
    float     max_px, max_pct;
    bool      has_min, has_max;
    /* General RPN program for nested min()/max()/clamp()/calc()/calc-size() (used when expr_len > 0) */
    uint8_t   expr_len;
    uint8_t   expr_ops[16];
    float     expr_px[16];
    float     expr_pct[16];
} LpCssLength;

static inline LpCssLength lp_len_px(float px) {
    LpCssLength l = { LP_LEN_VALUE, px, 0.0f, 0, 0, 0, 0, false, false, 0, {0}, {0}, {0} };
    return l;
}
static inline LpCssLength lp_len_pct(float pct) {
    LpCssLength l = { LP_LEN_VALUE, 0.0f, pct, 0, 0, 0, 0, false, false, 0, {0}, {0}, {0} };
    return l;
}
static inline LpCssLength lp_len_auto(void) {
    LpCssLength l = { LP_LEN_AUTO, 0.0f, 0.0f, 0, 0, 0, 0, false, false, 0, {0}, {0}, {0} };
    return l;
}
static inline LpCssLength lp_len_none(void) {
    LpCssLength l = { LP_LEN_NONE, 0.0f, 0.0f, 0, 0, 0, 0, false, false, 0, {0}, {0}, {0} };
    return l;
}
static inline bool lp_len_is_calc_size(LpCssLength l) {
    return l.kind == LP_LEN_CLAMP && l.expr_len > 0 && l.expr_ops[0] == LP_EXPR_CALC_SIZE_TAG;
}
static inline LpCalcSizeBasis lp_len_calc_size_basis(LpCssLength l) {
    if (!lp_len_is_calc_size(l)) return LP_CS_BASIS_NONE;
    int b = (int)l.expr_px[0];
    return (b >= LP_CS_BASIS_AUTO && b <= LP_CS_BASIS_LENGTH) ? (LpCalcSizeBasis)b : LP_CS_BASIS_NONE;
}

bool        lp_len_is_auto(LpCssLength l);
bool        lp_len_is_none(LpCssLength l);
bool        lp_len_is_definite(LpCssLength l, bool basis_definite);
/* Returns NAN if unresolvable (e.g., % against indefinite NAN basis, or auto/none/intrinsic calc-size) */
float       lp_len_resolve(LpCssLength l, float basis);
float       lp_len_resolve_or(LpCssLength l, float basis, float fallback);
/* M8p: Resolves calc-size() (or any LpCssLength) given containing-block basis and intrinsic `size` value. */
float       lp_len_resolve_calc_size(LpCssLength l, float cb_basis, float intrinsic_size);
bool        lp_len_equal(LpCssLength a, LpCssLength b);
bool        lp_len_can_interpolate(LpCssLength a, LpCssLength b, bool allow_keywords);
LpCssLength lp_len_interpolate(LpCssLength a, LpCssLength b, float t, bool allow_keywords);

/* Colors are ARGB32: (A << 24) | (R << 16) | (G << 8) | B */
typedef uint32_t LpColor;

typedef struct {
    float   offset_x;
    float   offset_y;
    float   blur;
    float   spread;
    LpColor color;
    bool    inset;
} LpCssShadow;

typedef enum {
    LP_TF_TRANSLATE   = 1,
    LP_TF_SCALE       = 2,
    LP_TF_ROTATE      = 3,
    LP_TF_ROTATE3D    = 4,
    LP_TF_SKEW        = 5,
    LP_TF_PERSPECTIVE = 6,
    LP_TF_MATRIX      = 7
} LpTransformOpKind;

typedef struct {
    LpTransformOpKind kind;
    LpCssLength       tx;
    LpCssLength       ty;
    float             tz;
    float             sx;
    float             sy;
    float             sz;
    float             deg;
    float             ax;
    float             ay;
    float             az;
    float             skew_x_deg;
    float             skew_y_deg;
    float             persp_px;
    float             m[16];
} LpTransformOp;

typedef struct {
    LpTransformOp ops[16];
    uint8_t       count;
} LpCssTransform;

void lp_transform_resolve(const LpCssTransform *tf, float box_w, float box_h,
                          float *out_tx, float *out_ty, float *out_sx, float *out_sy, float *out_deg);
bool lp_transform_build_mat4(const LpCssTransform *tf, float ox, float oy, float oz,
                             float box_w, float box_h, LpMat4 *out);
bool lp_transform_is_simple_trs_2d(const LpCssTransform *tf);

/* Grid Track Sizing */
typedef enum {
    LP_TRACK_AUTO = 0,
    LP_TRACK_LENGTH,      /* fixed px or % */
    LP_TRACK_FR,          /* <num>fr */
    LP_TRACK_MIN_CONTENT,
    LP_TRACK_MAX_CONTENT,
    LP_TRACK_MINMAX       /* minmax(min_track, max_track) */
} LpTrackKind;

typedef struct {
    LpTrackKind kind;
    LpCssLength len;
    float       fr;
    /* For LP_TRACK_MINMAX: */
    LpTrackKind min_kind;
    LpCssLength min_len;
    LpTrackKind max_kind;
    LpCssLength max_len;
    float       max_fr;
} LpGridTrack;

#define LP_GRID_AUTO_NONE 0u
#define LP_GRID_AUTO_FILL 1u
#define LP_GRID_AUTO_FIT  2u

typedef struct {
    char **names;
    size_t count;
} LpGridLineNames;

typedef struct {
    LpGridTrack     *tracks;      /* explicit tracks (fixed repeat(N, ...) already expanded) */
    size_t           count;
    /* Optional single repeat(auto-fill | auto-fit, pattern) inserted before tracks[auto_index] */
    uint8_t          auto_mode;   /* LP_GRID_AUTO_* */
    size_t           auto_index;
    LpGridTrack     *auto_tracks;
    size_t           auto_count;
    /* M8j: CSS Grid Level 2 subgrid & named grid lines */
    bool             is_subgrid;
    LpGridLineNames *line_names;       /* explicit grid: count+1 entries; subgrid: explicit bracket groups */
    size_t           line_names_count;
    bool             subgrid_has_auto_names;
    size_t           subgrid_auto_index;
    LpGridLineNames *subgrid_auto_names;
    size_t           subgrid_auto_count;
} LpGridTemplate;

/* Display / Position / Flex / Text Enums */
typedef enum {
    LP_DISP_BLOCK = 0,
    LP_DISP_INLINE,
    LP_DISP_INLINE_BLOCK,
    LP_DISP_FLEX,
    LP_DISP_INLINE_FLEX,
    LP_DISP_GRID,
    LP_DISP_INLINE_GRID,
    LP_DISP_NONE,
    LP_DISP_CONTENTS,
    LP_DISP_FLOW_ROOT,
    LP_DISP_LIST_ITEM,
    LP_DISP_TABLE,
    LP_DISP_INLINE_TABLE,
    LP_DISP_TABLE_ROW_GROUP,
    LP_DISP_TABLE_HEADER_GROUP,
    LP_DISP_TABLE_FOOTER_GROUP,
    LP_DISP_TABLE_ROW,
    LP_DISP_TABLE_CELL,
    LP_DISP_TABLE_COLUMN,
    LP_DISP_TABLE_COLUMN_GROUP,
    LP_DISP_TABLE_CAPTION,
    LP_DISP_RUBY,
    LP_DISP_BLOCK_RUBY,
    LP_DISP_RUBY_BASE,
    LP_DISP_RUBY_TEXT,
    LP_DISP_RUBY_BASE_CONTAINER,
    LP_DISP_RUBY_TEXT_CONTAINER
} LpDisplay;

static inline bool lp_display_is_table(LpDisplay d) {
    return d == LP_DISP_TABLE || d == LP_DISP_INLINE_TABLE;
}
static inline bool lp_display_is_table_internal(LpDisplay d) {
    return d == LP_DISP_TABLE_ROW_GROUP || d == LP_DISP_TABLE_HEADER_GROUP ||
           d == LP_DISP_TABLE_FOOTER_GROUP || d == LP_DISP_TABLE_ROW ||
           d == LP_DISP_TABLE_CELL || d == LP_DISP_TABLE_COLUMN ||
           d == LP_DISP_TABLE_COLUMN_GROUP || d == LP_DISP_TABLE_CAPTION;
}
static inline bool lp_display_is_ruby(LpDisplay d) {
    return d == LP_DISP_RUBY || d == LP_DISP_BLOCK_RUBY;
}
static inline bool lp_display_is_ruby_internal(LpDisplay d) {
    return d == LP_DISP_RUBY_BASE || d == LP_DISP_RUBY_TEXT ||
           d == LP_DISP_RUBY_BASE_CONTAINER || d == LP_DISP_RUBY_TEXT_CONTAINER;
}

typedef struct {
    char   *name;
    int32_t r1; /* 1-based inclusive start line */
    int32_t r2; /* 1-based exclusive end line */
    int32_t c1; /* 1-based inclusive start line */
    int32_t c2; /* 1-based exclusive end line */
} LpGridArea;

typedef enum {
    LP_POS_STATIC = 0,
    LP_POS_RELATIVE,
    LP_POS_ABSOLUTE,
    LP_POS_FIXED,
    LP_POS_STICKY      /* in-flow like relative (offset 0); paint-time clamp against scroll ancestor */
} LpPosition;

typedef enum {
    LP_FLEX_ROW = 0,
    LP_FLEX_ROW_REVERSE,
    LP_FLEX_COLUMN,
    LP_FLEX_COLUMN_REVERSE
} LpFlexDir;

typedef enum {
    LP_ALIGN_AUTO = 0,
    LP_ALIGN_FLEX_START,
    LP_ALIGN_CENTER,
    LP_ALIGN_FLEX_END,
    LP_ALIGN_SPACE_BETWEEN,
    LP_ALIGN_SPACE_AROUND,
    LP_ALIGN_SPACE_EVENLY,
    LP_ALIGN_STRETCH,
    LP_ALIGN_BASELINE,
    LP_ALIGN_NORMAL,
    LP_ALIGN_ANCHOR_CENTER
} LpAlign;

typedef enum {
    LP_OVERFLOW_VISIBLE = 0,
    LP_OVERFLOW_HIDDEN,
    LP_OVERFLOW_AUTO,
    LP_OVERFLOW_SCROLL,
    LP_OVERFLOW_CLIP
} LpOverflow;

typedef enum {
    LP_BORDER_NONE = 0,
    LP_BORDER_SOLID,
    LP_BORDER_DASHED,
    LP_BORDER_DOTTED,
    LP_BORDER_HIDDEN,
    LP_BORDER_DOUBLE,
    LP_BORDER_GROOVE,
    LP_BORDER_RIDGE,
    LP_BORDER_INSET,
    LP_BORDER_OUTSET
} LpBorderStyle;

typedef enum {
    LP_OUTLINE_NONE = 0,
    LP_OUTLINE_AUTO,
    LP_OUTLINE_SOLID,
    LP_OUTLINE_DASHED,
    LP_OUTLINE_DOTTED,
    LP_OUTLINE_DOUBLE,
    LP_OUTLINE_GROOVE,
    LP_OUTLINE_RIDGE,
    LP_OUTLINE_INSET,
    LP_OUTLINE_OUTSET
} LpOutlineStyle;

typedef enum {
    LP_TA_START = 0,
    LP_TA_LEFT,
    LP_TA_CENTER,
    LP_TA_RIGHT,
    LP_TA_END,
    LP_TA_JUSTIFY
} LpTextAlign;

typedef enum {
    LP_TAL_AUTO = 0,
    LP_TAL_START,
    LP_TAL_END,
    LP_TAL_LEFT,
    LP_TAL_RIGHT,
    LP_TAL_CENTER,
    LP_TAL_JUSTIFY
} LpTextAlignLast;

typedef enum {
    LP_TT_NONE = 0,
    LP_TT_UPPERCASE,
    LP_TT_LOWERCASE,
    LP_TT_CAPITALIZE
} LpTextTransform;

typedef enum {
    LP_WS_NORMAL = 0,
    LP_WS_NOWRAP,
    LP_WS_PRE,
    LP_WS_PRE_WRAP,
    LP_WS_PRE_LINE
} LpWhiteSpace;

typedef enum {
    LP_WSC_COLLAPSE=0, LP_WSC_PRESERVE, LP_WSC_PRESERVE_BREAKS,
    LP_WSC_PRESERVE_SPACES, LP_WSC_BREAK_SPACES, LP_WSC_DISCARD
} LpWhiteSpaceCollapse;
typedef enum { LP_TWM_WRAP=0, LP_TWM_NOWRAP } LpTextWrapMode;
typedef enum {
    LP_TWS_AUTO=0, LP_TWS_BALANCE, LP_TWS_STABLE, LP_TWS_PRETTY,
    LP_TWS_AVOID_SHORT_LAST_LINE
} LpTextWrapStyle;
typedef enum {
    LP_BOX_ORIENT_HORIZONTAL = 0,
    LP_BOX_ORIENT_VERTICAL   = 1
} LpWebkitBoxOrient;
typedef enum {
    LP_FIELD_SIZING_FIXED   = 0,
    LP_FIELD_SIZING_CONTENT = 1
} LpFieldSizing;

typedef enum {
    LP_OBJ_FIT_FILL       = 0,
    LP_OBJ_FIT_CONTAIN    = 1,
    LP_OBJ_FIT_COVER      = 2,
    LP_OBJ_FIT_NONE       = 3,
    LP_OBJ_FIT_SCALE_DOWN = 4
} LpObjectFit;

typedef enum {
    LP_VA_BASELINE    = 0,
    LP_VA_SUB         = 1,
    LP_VA_SUPER       = 2,
    LP_VA_TEXT_TOP    = 3,
    LP_VA_TEXT_BOTTOM = 4,
    LP_VA_MIDDLE      = 5,
    LP_VA_TOP         = 6,
    LP_VA_BOTTOM      = 7,
    LP_VA_LENGTH      = 8
} LpVerticalAlign;

typedef enum {
    LP_COLOR_MODE_AUTO         = 0,
    LP_COLOR_MODE_COLOR        = 1,
    LP_COLOR_MODE_CURRENTCOLOR = 2
} LpColorMode;

typedef enum {
    LP_CURSOR_AUTO          = 0,
    LP_CURSOR_DEFAULT       = 1,
    LP_CURSOR_NONE          = 2,
    LP_CURSOR_CONTEXT_MENU  = 3,
    LP_CURSOR_HELP          = 4,
    LP_CURSOR_POINTER       = 5,
    LP_CURSOR_PROGRESS      = 6,
    LP_CURSOR_WAIT          = 7,
    LP_CURSOR_CELL          = 8,
    LP_CURSOR_CROSSHAIR     = 9,
    LP_CURSOR_TEXT          = 10,
    LP_CURSOR_VERTICAL_TEXT = 11,
    LP_CURSOR_ALIAS         = 12,
    LP_CURSOR_COPY          = 13,
    LP_CURSOR_MOVE          = 14,
    LP_CURSOR_NO_DROP       = 15,
    LP_CURSOR_NOT_ALLOWED   = 16,
    LP_CURSOR_GRAB          = 17,
    LP_CURSOR_GRABBING      = 18,
    LP_CURSOR_ALL_SCROLL    = 19,
    LP_CURSOR_COL_RESIZE    = 20,
    LP_CURSOR_ROW_RESIZE    = 21,
    LP_CURSOR_N_RESIZE      = 22,
    LP_CURSOR_E_RESIZE      = 23,
    LP_CURSOR_S_RESIZE      = 24,
    LP_CURSOR_W_RESIZE      = 25,
    LP_CURSOR_NE_RESIZE     = 26,
    LP_CURSOR_NW_RESIZE     = 27,
    LP_CURSOR_SE_RESIZE     = 28,
    LP_CURSOR_SW_RESIZE     = 29,
    LP_CURSOR_EW_RESIZE     = 30,
    LP_CURSOR_NS_RESIZE     = 31,
    LP_CURSOR_NESW_RESIZE   = 32,
    LP_CURSOR_NWSE_RESIZE   = 33,
    LP_CURSOR_ZOOM_IN       = 34,
    LP_CURSOR_ZOOM_OUT      = 35
} LpCursor;

typedef enum {
    LP_USER_SELECT_AUTO    = 0,
    LP_USER_SELECT_TEXT    = 1,
    LP_USER_SELECT_NONE    = 2,
    LP_USER_SELECT_ALL     = 3,
    LP_USER_SELECT_CONTAIN = 4
} LpUserSelect;

enum {
    LP_COLOR_SCHEME_NORMAL       = 0x00u,
    LP_COLOR_SCHEME_LIGHT        = 0x01u,
    LP_COLOR_SCHEME_DARK         = 0x02u,
    LP_COLOR_SCHEME_ONLY         = 0x04u,
    LP_COLOR_SCHEME_PREFERS_DARK = 0x08u
};
#define LP_WST_DISCARD_BEFORE 1u
#define LP_WST_DISCARD_AFTER 2u
#define LP_WST_DISCARD_INNER 4u

typedef enum {
    LP_LH_NORMAL = 0,
    LP_LH_NUMBER,
    LP_LH_PX
} LpLineHeightKind;

#define LP_TD_UNDERLINE    0x01u
#define LP_TD_LINE_THROUGH 0x02u
#define LP_TD_OVERLINE     0x04u

typedef enum {
    LP_TDS_SOLID = 0,
    LP_TDS_DOUBLE,
    LP_TDS_DOTTED,
    LP_TDS_DASHED,
    LP_TDS_WAVY
} LpTextDecorationStyle;

typedef enum {
    LP_TDT_AUTO = 0,
    LP_TDT_FROM_FONT,
    LP_TDT_LENGTH
} LpTextDecorationThicknessKind;

/* CSS Text Decoration Level 4: text-underline-position bitmask */
#define LP_TUP_AUTO      0x00u
#define LP_TUP_FROM_FONT 0x01u
#define LP_TUP_UNDER     0x02u
#define LP_TUP_LEFT      0x04u
#define LP_TUP_RIGHT     0x08u

typedef enum {
    LP_TDSI_AUTO = 0,
    LP_TDSI_NONE = 1,
    LP_TDSI_ALL  = 2
} LpTextDecorationSkipInk;

typedef enum {
    LP_TE_SHAPE_NONE          = 0,
    LP_TE_SHAPE_DOT           = 1, /* • U+2022 / ◦ U+25E6 */
    LP_TE_SHAPE_CIRCLE        = 2, /* ● U+25CF / ○ U+25CB */
    LP_TE_SHAPE_DOUBLE_CIRCLE = 3, /* ◉ U+25C9 / ◎ U+25CE */
    LP_TE_SHAPE_TRIANGLE      = 4, /* ▲ U+25B2 / △ U+25B3 */
    LP_TE_SHAPE_SESAME        = 5, /* ﹅ U+FE45 / ﹆ U+FE46 */
    LP_TE_SHAPE_STRING        = 6, /* custom <string> first grapheme cluster */
    LP_TE_SHAPE_AUTO          = 7  /* bare filled/open: circle horiz, sesame vert */
} LpTextEmphasisShape;

/* text-emphasis-position bitmask: default 0 = over right */
#define LP_TE_POS_OVER  0x00u
#define LP_TE_POS_UNDER 0x01u
#define LP_TE_POS_RIGHT 0x00u
#define LP_TE_POS_LEFT  0x02u

/* M8z: CSS Fonts Level 4 (font-variant-*, font-kerning, font-optical-sizing, font-synthesis*) */
typedef enum {
    LP_FVC_NORMAL          = 0,
    LP_FVC_SMALL_CAPS      = 1,
    LP_FVC_ALL_SMALL_CAPS  = 2,
    LP_FVC_PETITE_CAPS     = 3,
    LP_FVC_ALL_PETITE_CAPS = 4,
    LP_FVC_UNICASE         = 5,
    LP_FVC_TITLING_CAPS    = 6
} LpFontVariantCaps;

/* font-variant-ligatures bitmask (0 = normal) */
#define LP_FVL_NONE             0x0001u
#define LP_FVL_COMMON           0x0002u
#define LP_FVL_NO_COMMON        0x0004u
#define LP_FVL_DISCRETIONARY    0x0008u
#define LP_FVL_NO_DISCRETIONARY 0x0010u
#define LP_FVL_HISTORICAL       0x0020u
#define LP_FVL_NO_HISTORICAL    0x0040u
#define LP_FVL_CONTEXTUAL       0x0080u
#define LP_FVL_NO_CONTEXTUAL    0x0100u

typedef enum {
    LP_FVP_NORMAL = 0,
    LP_FVP_SUB    = 1,
    LP_FVP_SUPER  = 2
} LpFontVariantPosition;

/* font-variant-east-asian bitmask (0 = normal) */
#define LP_FVEA_JIS78              0x0001u
#define LP_FVEA_JIS83              0x0002u
#define LP_FVEA_JIS90              0x0004u
#define LP_FVEA_JIS04              0x0008u
#define LP_FVEA_SIMPLIFIED         0x0010u
#define LP_FVEA_TRADITIONAL        0x0020u
#define LP_FVEA_FULL_WIDTH         0x0040u
#define LP_FVEA_PROPORTIONAL_WIDTH 0x0080u
#define LP_FVEA_RUBY               0x0100u

typedef enum {
    LP_FKERN_AUTO   = 0,
    LP_FKERN_NORMAL = 1,
    LP_FKERN_NONE   = 2
} LpFontKerning;

typedef enum {
    LP_FOS_AUTO = 0,
    LP_FOS_NONE = 1
} LpFontOpticalSizing;

typedef enum {
    LP_FSYN_AUTO = 0,
    LP_FSYN_NONE = 1
} LpFontSynthesisMode;

/* M8z: CSS Images Level 4 (image-rendering, image-orientation) */
typedef enum {
    LP_IR_AUTO        = 0,
    LP_IR_CRISP_EDGES = 1,
    LP_IR_PIXELATED   = 2
} LpImageRendering;

typedef enum {
    LP_IO_FROM_IMAGE = 0,
    LP_IO_NONE       = 1
} LpImageOrientation;

/* M9c: Resolved CSS Fonts Level 4 font-palette specification (supports normal, light, dark,
 * @font-palette-values --ident, and arbitrarily nested palette-mix() trees). */
typedef enum {
    LP_FPAL_BASE_NORMAL = 0,
    LP_FPAL_BASE_LIGHT  = 1,
    LP_FPAL_BASE_DARK   = 2,
    LP_FPAL_BASE_INDEX  = 3
} LpFontPaletteBaseKind;

typedef struct {
    uint16_t index;
    LpColor  color; /* 0xAARRGGBB */
} LpFontPaletteOverride;

typedef struct {
    uint8_t  is_mix;           /* 0 = leaf palette, 1 = palette-mix() */
    uint8_t  base_kind;        /* LpFontPaletteBaseKind (leaf) */
    uint16_t base_index;       /* when base_kind == LP_FPAL_BASE_INDEX */
    uint16_t override_offset;  /* start index in spec->overrides */
    uint16_t override_count;   /* count in spec->overrides */
    uint8_t  mix_space;        /* internal color interpolation space id */
    uint8_t  mix_polar;        /* 0 or 1 */
    uint8_t  mix_hue_mode;     /* 0=shorter, 1=longer, 2=increasing, 3=decreasing */
    uint8_t  left_idx;         /* node index of first palette operand */
    uint8_t  right_idx;        /* node index of second palette operand */
    float    w0;               /* raw weight [0..1] for left operand */
    float    w1;               /* raw weight [0..1] for right operand */
} LpFontPaletteNode;

typedef struct {
    uint64_t               hash;            /* FNV-1a 64-bit key for backend font caches */
    uint16_t               node_count;
    uint16_t               root_idx;
    uint16_t               override_count;
    LpFontPaletteNode     *nodes;           /* owned */
    LpFontPaletteOverride *overrides;       /* owned */
} LpFontPaletteSpec;

typedef struct {
    float x0;
    float x1;
} LpSpan1D;

#define LP_MAX_TEXT_SHADOWS 8u

typedef struct {
    float   offset_x;
    float   offset_y;
    float   blur;
    LpColor color;
    bool    use_current_color;
} LpTextShadow;

/* Custom property map inherited down the tree */
typedef struct {
    LpKeyVal *entries;
    size_t    count;
} LpCustomProps;

enum {
 LP_CSS_TRANSITION_OPACITY=1u,
 LP_CSS_TRANSITION_TRANSFORM=2u,
 LP_CSS_TRANSITION_BACKGROUND_COLOR=4u,
 LP_CSS_TRANSITION_COLOR=8u,
 LP_CSS_TRANSITION_BORDER_TOP_COLOR=16u,
 LP_CSS_TRANSITION_BORDER_RIGHT_COLOR=32u,
 LP_CSS_TRANSITION_BORDER_BOTTOM_COLOR=64u,
 LP_CSS_TRANSITION_BORDER_LEFT_COLOR=128u,
 LP_CSS_TRANSITION_BORDER_COLOR_MASK=240u,
 LP_CSS_TRANSITION_VISIBILITY=256u,
 LP_CSS_TRANSITION_DISPLAY=512u,
 LP_CSS_TRANSITION_BORDER_TOP_STYLE=1024u,
 LP_CSS_TRANSITION_BORDER_RIGHT_STYLE=2048u,
 LP_CSS_TRANSITION_BORDER_BOTTOM_STYLE=4096u,
 LP_CSS_TRANSITION_BORDER_LEFT_STYLE=8192u,
 LP_CSS_TRANSITION_BORDER_STYLE_MASK=15360u,
 LP_CSS_TRANSITION_DISCRETE_MASK=15872u,
 LP_CSS_TRANSITION_WIDTH=16384u,
 LP_CSS_TRANSITION_HEIGHT=32768u,
 LP_CSS_TRANSITION_MIN_WIDTH=65536u,
 LP_CSS_TRANSITION_MAX_WIDTH=131072u,
 LP_CSS_TRANSITION_MIN_HEIGHT=262144u,
 LP_CSS_TRANSITION_MAX_HEIGHT=524288u,
 LP_CSS_TRANSITION_FLEX_BASIS=1048576u,
 LP_CSS_TRANSITION_SIZE_MASK=2080768u,
 LP_CSS_TRANSITION_OFFSET_DISTANCE=2097152u,
 LP_CSS_TRANSITION_OFFSET_ROTATE=4194304u,
 LP_CSS_TRANSITION_OFFSET_ANCHOR=8388608u,
 LP_CSS_TRANSITION_OFFSET_POSITION=16777216u,
 LP_CSS_TRANSITION_MOTION_MASK=31457280u,
 LP_CSS_TRANSITION_NATIVE_MASK=33554431u
};
typedef enum {
 LP_INTERPOLATE_SIZE_NUMERIC_ONLY=0,
 LP_INTERPOLATE_SIZE_ALLOW_KEYWORDS=1
} LpInterpolateSize;
typedef enum {
 LP_TRANSITION_BEHAVIOR_NORMAL=0,
 LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE=1
} LpTransitionBehavior;
typedef enum {
 LP_CSS_TRANSITION_NAMED, LP_CSS_TRANSITION_ALL,
 LP_CSS_TRANSITION_NONE, LP_CSS_TRANSITION_UNSUPPORTED
} LpCssTransitionKind;
typedef struct {
 LpCssTransitionKind kind;
 uint32_t property_mask;
 char *property_name; /* Owned exact property token, no fixed name buffer. */
} LpCssTransitionProperty;
enum {
 LP_CSS_TRANSITION_UNRESOLVED_PROPERTY=1u,
 LP_CSS_TRANSITION_UNRESOLVED_DURATION=2u,
 LP_CSS_TRANSITION_UNRESOLVED_DELAY=4u,
 LP_CSS_TRANSITION_UNRESOLVED_TIMING=8u,
 LP_CSS_TRANSITION_UNRESOLVED_BEHAVIOR=16u
};
typedef struct {
 uint32_t unresolved_components; /* Explicit native value gate, never active defaults. */
 LpCssTransitionProperty *properties; size_t property_count;
 float *durations_ms; size_t duration_count;
 float *delays_ms; size_t delay_count;
 LpTimingFn *timings; size_t timing_count;
 uint8_t *behaviors; size_t behavior_count; /* LpTransitionBehavior values; 0 = initial normal */
 /* A zero count means the corresponding initial singleton:
  * all / 0ms / 0ms / ease / normal, ONLY when its unresolved bit is clear.
  * Nonzero lists retain their full computed lengths. */
} LpCssTransitions;
typedef struct {
 LpCssTransitionKind kind;
 uint32_t property_mask;
 const char *property_name; /* Borrowed until owning style/frame is released. */
 float duration_ms, delay_ms;
 LpTimingFn timing;
 LpTransitionBehavior behavior;
 size_t property_index;
} LpCssTransitionItem;

/* CSS Scrollbars 1, Overflow 4 scrollbar-gutter, Overscroll 1, CSSOM View, Scroll Snap 1 (M7d) */
typedef enum {
    LP_SCROLLBAR_WIDTH_AUTO = 0,
    LP_SCROLLBAR_WIDTH_THIN = 1,
    LP_SCROLLBAR_WIDTH_NONE = 2
} LpScrollbarWidth;

typedef enum {
    LP_SCROLLBAR_GUTTER_AUTO        = 0,
    LP_SCROLLBAR_GUTTER_STABLE      = 1,
    LP_SCROLLBAR_GUTTER_STABLE_BOTH = 2
} LpScrollbarGutter;

typedef enum {
    LP_OVERSCROLL_AUTO    = 0,
    LP_OVERSCROLL_CONTAIN = 1,
    LP_OVERSCROLL_NONE    = 2
} LpOverscrollBehavior;

typedef enum {
    LP_SCROLL_BEHAVIOR_AUTO   = 0,
    LP_SCROLL_BEHAVIOR_SMOOTH = 1
} LpScrollBehavior;

typedef enum {
    LP_SCROLL_SNAP_NONE = 0,
    LP_SCROLL_SNAP_X    = 1,
    LP_SCROLL_SNAP_Y    = 2,
    LP_SCROLL_SNAP_BOTH = 3
} LpScrollSnapAxis;

typedef enum {
    LP_SCROLL_SNAP_PROXIMITY = 0,
    LP_SCROLL_SNAP_MANDATORY = 1
} LpScrollSnapStrictness;

typedef enum {
    LP_SCROLL_SNAP_ALIGN_NONE   = 0,
    LP_SCROLL_SNAP_ALIGN_START  = 1,
    LP_SCROLL_SNAP_ALIGN_END    = 2,
    LP_SCROLL_SNAP_ALIGN_CENTER = 3
} LpScrollSnapAlign;

typedef enum {
    LP_SCROLL_SNAP_STOP_NORMAL = 0,
    LP_SCROLL_SNAP_STOP_ALWAYS = 1
} LpScrollSnapStop;

#define LP_SB_COLOR_SET       1u
#define LP_SB_COLOR_THUMB_CUR 2u
#define LP_SB_COLOR_TRACK_CUR 4u

/* CSS Fonts 4, Text 3 hyphens, Multi-column 1, Fragmentation 3, Floats, Basic UI 4, Pointer Events (M7e) */
typedef enum {
    LP_HYPHENS_NONE   = 0,
    LP_HYPHENS_MANUAL = 1,
    LP_HYPHENS_AUTO   = 2
} LpHyphens;

typedef enum {
    LP_LINE_BREAK_AUTO     = 0,
    LP_LINE_BREAK_LOOSE    = 1,
    LP_LINE_BREAK_NORMAL   = 2,
    LP_LINE_BREAK_STRICT   = 3,
    LP_LINE_BREAK_ANYWHERE = 4
} LpLineBreak;

typedef enum {
    LP_COL_SPAN_NONE = 0,
    LP_COL_SPAN_ALL  = 1
} LpColumnSpan;

typedef enum {
    LP_COL_FILL_BALANCE = 0,
    LP_COL_FILL_AUTO    = 1
} LpColumnFill;

typedef enum {
    LP_BREAK_AUTO         = 0,
    LP_BREAK_AVOID        = 1,
    LP_BREAK_ALL          = 2,
    LP_BREAK_AVOID_PAGE   = 3,
    LP_BREAK_PAGE         = 4,
    LP_BREAK_LEFT         = 5,
    LP_BREAK_RIGHT        = 6,
    LP_BREAK_RECTO        = 7,
    LP_BREAK_VERSO        = 8,
    LP_BREAK_AVOID_COLUMN = 9,
    LP_BREAK_COLUMN       = 10,
    LP_BREAK_AVOID_REGION = 11,
    LP_BREAK_REGION       = 12
} LpBreakValue;

typedef enum {
    LP_BREAK_INSIDE_AUTO         = 0,
    LP_BREAK_INSIDE_AVOID        = 1,
    LP_BREAK_INSIDE_AVOID_PAGE   = 2,
    LP_BREAK_INSIDE_AVOID_COLUMN = 3,
    LP_BREAK_INSIDE_AVOID_REGION = 4
} LpBreakInside;

typedef enum {
    LP_FLOAT_NONE         = 0,
    LP_FLOAT_LEFT         = 1,
    LP_FLOAT_RIGHT        = 2,
    LP_FLOAT_INLINE_START = 3,
    LP_FLOAT_INLINE_END   = 4
} LpFloat;

typedef enum {
    LP_CLEAR_NONE         = 0,
    LP_CLEAR_LEFT         = 1,
    LP_CLEAR_RIGHT        = 2,
    LP_CLEAR_BOTH         = 3,
    LP_CLEAR_INLINE_START = 4,
    LP_CLEAR_INLINE_END   = 5
} LpClear;

typedef enum {
    LP_RESIZE_NONE       = 0,
    LP_RESIZE_BOTH       = 1,
    LP_RESIZE_HORIZONTAL = 2,
    LP_RESIZE_VERTICAL   = 3,
    LP_RESIZE_BLOCK      = 4,
    LP_RESIZE_INLINE     = 5
} LpResize;

typedef enum {
    LP_APPEARANCE_AUTO              = 0,
    LP_APPEARANCE_NONE              = 1,
    LP_APPEARANCE_BUTTON            = 2,
    LP_APPEARANCE_TEXTFIELD         = 3,
    LP_APPEARANCE_MENULIST          = 4,
    LP_APPEARANCE_MENULIST_BUTTON   = 5,
    LP_APPEARANCE_SEARCHFIELD       = 6,
    LP_APPEARANCE_TEXTAREA          = 7,
    LP_APPEARANCE_CHECKBOX          = 8,
    LP_APPEARANCE_RADIO             = 9,
    LP_APPEARANCE_LISTBOX           = 10,
    LP_APPEARANCE_METER             = 11,
    LP_APPEARANCE_PROGRESS_BAR      = 12,
    LP_APPEARANCE_SLIDER_HORIZONTAL = 13,
    LP_APPEARANCE_SQUARE_BUTTON     = 14,
    LP_APPEARANCE_PUSH_BUTTON       = 15,
    LP_APPEARANCE_COMPAT_AUTO       = 16
} LpAppearance;

#define LP_TOUCH_AUTO       0x00u
#define LP_TOUCH_NONE       0x01u
#define LP_TOUCH_PAN_X      0x02u
#define LP_TOUCH_PAN_LEFT   0x04u
#define LP_TOUCH_PAN_RIGHT  0x08u
#define LP_TOUCH_PAN_Y      0x10u
#define LP_TOUCH_PAN_UP     0x20u
#define LP_TOUCH_PAN_DOWN   0x40u
#define LP_TOUCH_PINCH_ZOOM 0x80u
#define LP_TOUCH_MANIPULATION (LP_TOUCH_PAN_X | LP_TOUCH_PAN_Y | LP_TOUCH_PINCH_ZOOM)

/* M8a: CSS Containment 2, Viewport 1 zoom, Fragmentation 3, Masking 1 mask-type, Color Adjust, Font Smoothing */
#define LP_CONTAIN_NONE        0x00u
#define LP_CONTAIN_SIZE        0x01u
#define LP_CONTAIN_INLINE_SIZE 0x02u
#define LP_CONTAIN_LAYOUT      0x04u
#define LP_CONTAIN_STYLE       0x08u
#define LP_CONTAIN_PAINT       0x10u
#define LP_CONTAIN_CONTENT     (LP_CONTAIN_LAYOUT | LP_CONTAIN_STYLE | LP_CONTAIN_PAINT)
#define LP_CONTAIN_STRICT      (LP_CONTAIN_SIZE | LP_CONTAIN_LAYOUT | LP_CONTAIN_STYLE | LP_CONTAIN_PAINT)

typedef enum {
    LP_BOX_DEC_SLICE = 0,
    LP_BOX_DEC_CLONE = 1
} LpBoxDecorationBreak;

typedef enum {
    LP_MASK_TYPE_LUMINANCE = 0,
    LP_MASK_TYPE_ALPHA     = 1
} LpMaskType;

typedef enum {
    LP_FORCED_COLOR_AUTO                  = 0,
    LP_FORCED_COLOR_NONE                  = 1,
    LP_FORCED_COLOR_PRESERVE_PARENT_COLOR = 2
} LpForcedColorAdjust;

typedef enum {
    LP_FONT_SMOOTH_AUTO                 = 0,
    LP_FONT_SMOOTH_ANTIALIASED          = 1,
    LP_FONT_SMOOTH_NONE                 = 2,
    LP_FONT_SMOOTH_SUBPIXEL_ANTIALIASED = 3
} LpFontSmoothing;

typedef enum {
    LP_MOZ_FONT_SMOOTH_AUTO      = 0,
    LP_MOZ_FONT_SMOOTH_GRAYSCALE = 1
} LpMozFontSmoothing;

/* M8b: CSS SVG 2 painting properties (fill, stroke, stroke-width, opacity, rule, cap, join, miterlimit) */
typedef enum {
    LP_SVG_PAINT_NONE          = 0,
    LP_SVG_PAINT_COLOR         = 1,
    LP_SVG_PAINT_CURRENT_COLOR = 2,
    LP_SVG_PAINT_URL           = 3
} LpSvgPaintKind;

typedef enum {
    LP_SVG_FILL_RULE_NONZERO = 0,
    LP_SVG_FILL_RULE_EVENODD = 1
} LpSvgFillRule;

typedef enum {
    LP_SVG_LINECAP_BUTT   = 0,
    LP_SVG_LINECAP_ROUND  = 1,
    LP_SVG_LINECAP_SQUARE = 2
} LpSvgLineCap;

typedef enum {
    LP_SVG_LINEJOIN_MITER = 0,
    LP_SVG_LINEJOIN_ROUND = 1,
    LP_SVG_LINEJOIN_BEVEL = 2
} LpSvgLineJoin;

typedef struct {
    LpSvgPaintKind kind;
    LpColor        color;                  /* concrete color, or fallback color when kind == URL */
    bool           has_fallback;           /* true if URL paint includes a fallback color/currentColor */
    bool           fallback_current_color; /* true if URL fallback is currentColor */
    char           url_id[64];             /* paint server id without leading '#' */
} LpSvgPaint;

#define LP_SVG_CSS_FILL              0x0001u
#define LP_SVG_CSS_STROKE            0x0002u
#define LP_SVG_CSS_STROKE_WIDTH      0x0004u
#define LP_SVG_CSS_FILL_OPACITY      0x0008u
#define LP_SVG_CSS_STROKE_OPACITY    0x0010u
#define LP_SVG_CSS_FILL_RULE         0x0020u
#define LP_SVG_CSS_STROKE_LINECAP    0x0040u
#define LP_SVG_CSS_STROKE_LINEJOIN   0x0080u
#define LP_SVG_CSS_STROKE_MITERLIMIT 0x0100u

/* M8m: CSS Anchor Positioning Level 1 */
#define LP_MAX_ANCHOR_NAMES      4u
#define LP_MAX_POS_TRY_FALLBACKS 8u

#define LP_ANC_EXPR_TOP           0u
#define LP_ANC_EXPR_RIGHT         1u
#define LP_ANC_EXPR_BOTTOM        2u
#define LP_ANC_EXPR_LEFT          3u
#define LP_ANC_EXPR_WIDTH         4u
#define LP_ANC_EXPR_HEIGHT        5u
#define LP_ANC_EXPR_MIN_WIDTH     6u
#define LP_ANC_EXPR_MAX_WIDTH     7u
#define LP_ANC_EXPR_MIN_HEIGHT    8u
#define LP_ANC_EXPR_MAX_HEIGHT    9u
#define LP_ANC_EXPR_MARGIN_TOP    10u
#define LP_ANC_EXPR_MARGIN_RIGHT  11u
#define LP_ANC_EXPR_MARGIN_BOTTOM 12u
#define LP_ANC_EXPR_MARGIN_LEFT   13u
#define LP_ANC_EXPR_COUNT         14u

#define LP_TRY_FLIP_BLOCK  1u
#define LP_TRY_FLIP_INLINE 2u
#define LP_TRY_FLIP_START  4u

#define LP_POS_VIS_ALWAYS          0u
#define LP_POS_VIS_ANCHORS_VALID   1u
#define LP_POS_VIS_ANCHORS_VISIBLE 2u
#define LP_POS_VIS_NO_OVERFLOW     4u

typedef enum {
    LP_PAT_NONE = 0,
    LP_PAT_START,
    LP_PAT_CENTER,
    LP_PAT_END,
    LP_PAT_SPAN_START,
    LP_PAT_SPAN_END,
    LP_PAT_SPAN_ALL,
    LP_PAT_LOG_START,
    LP_PAT_LOG_END,
    LP_PAT_LOG_SPAN_START,
    LP_PAT_LOG_SPAN_END,
    LP_PAT_SELF_START,
    LP_PAT_SELF_END,
    LP_PAT_SELF_SPAN_START,
    LP_PAT_SELF_SPAN_END
} LpPosAreaTrack;

typedef enum {
    LP_TRY_ORDER_NORMAL = 0,
    LP_TRY_ORDER_MOST_WIDTH,
    LP_TRY_ORDER_MOST_HEIGHT,
    LP_TRY_ORDER_MOST_BLOCK_SIZE,
    LP_TRY_ORDER_MOST_INLINE_SIZE
} LpPosTryOrder;

#define LP_PTO_TOP           (1u << LP_ANC_EXPR_TOP)
#define LP_PTO_RIGHT         (1u << LP_ANC_EXPR_RIGHT)
#define LP_PTO_BOTTOM        (1u << LP_ANC_EXPR_BOTTOM)
#define LP_PTO_LEFT          (1u << LP_ANC_EXPR_LEFT)
#define LP_PTO_WIDTH         (1u << LP_ANC_EXPR_WIDTH)
#define LP_PTO_HEIGHT        (1u << LP_ANC_EXPR_HEIGHT)
#define LP_PTO_MIN_WIDTH     (1u << LP_ANC_EXPR_MIN_WIDTH)
#define LP_PTO_MAX_WIDTH     (1u << LP_ANC_EXPR_MAX_WIDTH)
#define LP_PTO_MIN_HEIGHT    (1u << LP_ANC_EXPR_MIN_HEIGHT)
#define LP_PTO_MAX_HEIGHT    (1u << LP_ANC_EXPR_MAX_HEIGHT)
#define LP_PTO_MARGIN_TOP    (1u << LP_ANC_EXPR_MARGIN_TOP)
#define LP_PTO_MARGIN_RIGHT  (1u << LP_ANC_EXPR_MARGIN_RIGHT)
#define LP_PTO_MARGIN_BOTTOM (1u << LP_ANC_EXPR_MARGIN_BOTTOM)
#define LP_PTO_MARGIN_LEFT   (1u << LP_ANC_EXPR_MARGIN_LEFT)
#define LP_PTO_ALIGN_SELF    (1u << 14u)
#define LP_PTO_JUSTIFY_SELF  (1u << 15u)
#define LP_PTO_POS_ANCHOR    (1u << 16u)
#define LP_PTO_POS_AREA      (1u << 17u)

typedef struct {
    uint32_t       mask; /* bitmask of LP_PTO_* */
    LpCssLength    lens[LP_ANC_EXPR_COUNT];
    char          *exprs[LP_ANC_EXPR_COUNT];
    LpAlign        align_self;
    LpAlign        justify_self;
    char          *position_anchor;
    bool           position_anchor_none;
    LpPosAreaTrack pos_area_block;
    LpPosAreaTrack pos_area_inline;
} LpPosTryOverride;

typedef struct {
    uint8_t           tactics;      /* bitmask LP_TRY_FLIP_* */
    bool              has_pos_area;
    LpPosAreaTrack    pa_block;
    LpPosAreaTrack    pa_inline;
    char             *try_name;     /* owned <dashed-ident> or NULL */
    bool              missing_rule; /* true when try_name matched no active @position-try */
    LpPosTryOverride *override;     /* owned resolved @position-try override or NULL */
} LpPosTryFallback;

typedef struct {
    uint8_t          anchor_name_count;
    char            *anchor_names[LP_MAX_ANCHOR_NAMES];
    bool             anchor_scope_all;
    uint8_t          anchor_scope_count;
    char            *anchor_scopes[LP_MAX_ANCHOR_NAMES];
    char            *position_anchor;
    bool             position_anchor_none;
    LpPosAreaTrack   pos_area_block;
    LpPosAreaTrack   pos_area_inline;
    LpPosTryOrder    pos_try_order;
    uint8_t          pos_visibility; /* bitmask LP_POS_VIS_* */
    uint8_t          try_fallback_count;
    LpPosTryFallback try_fallbacks[LP_MAX_POS_TRY_FALLBACKS];
    char            *exprs[LP_ANC_EXPR_COUNT];
    float            expr_em;
    float            expr_rem;
    float            expr_vw;
    float            expr_vh;
    float            expr_ch;
    float            expr_rch;
} LpAnchorProps;

/* ---- CSS Scroll-Driven Animations Level 1 (M8n) ---------------------------------------------- */
typedef enum {
    LP_ANIM_TIMELINE_AUTO   = 0, /* document (time-driven) timeline */
    LP_ANIM_TIMELINE_NONE   = 1, /* inactive */
    LP_ANIM_TIMELINE_NAMED  = 2, /* <dashed-ident> */
    LP_ANIM_TIMELINE_SCROLL = 3, /* scroll([<scroller> || <axis>]) */
    LP_ANIM_TIMELINE_VIEW   = 4  /* view([<axis> || <inset>]) */
} LpAnimTimelineKind;

typedef enum {
    LP_SCROLLER_NEAREST = 0,
    LP_SCROLLER_ROOT    = 1,
    LP_SCROLLER_SELF    = 2
} LpScrollerKind;

typedef enum {
    LP_TL_AXIS_BLOCK  = 0,
    LP_TL_AXIS_INLINE = 1,
    LP_TL_AXIS_Y      = 2,
    LP_TL_AXIS_X      = 3
} LpTimelineAxis;

typedef enum {
    LP_ANIM_RANGE_NORMAL         = 0,
    LP_ANIM_RANGE_OFFSET_ONLY    = 1,
    LP_ANIM_RANGE_COVER          = 2,
    LP_ANIM_RANGE_CONTAIN        = 3,
    LP_ANIM_RANGE_ENTRY          = 4,
    LP_ANIM_RANGE_EXIT           = 5,
    LP_ANIM_RANGE_ENTRY_CROSSING = 6,
    LP_ANIM_RANGE_EXIT_CROSSING  = 7
} LpAnimRangeName;

typedef struct {
    LpAnimRangeName name;
    LpCssLength     offset;
    bool            has_offset;
} LpAnimRangeBound;

#define LP_MAX_TIMELINE_DECLS 8

typedef struct {
    bool               anim_duration_auto;
    LpAnimTimelineKind timeline_kind;
    LpScrollerKind     timeline_scroller;
    LpTimelineAxis     timeline_axis;
    LpCssLength        timeline_inset_start;
    LpCssLength        timeline_inset_end;
    char              *timeline_name;
    LpAnimRangeBound   range_start;
    LpAnimRangeBound   range_end;
    char              *scroll_tl_names[LP_MAX_TIMELINE_DECLS];
    uint8_t            scroll_tl_name_count;
    LpTimelineAxis     scroll_tl_axes[LP_MAX_TIMELINE_DECLS];
    uint8_t            scroll_tl_axis_count;
    char              *view_tl_names[LP_MAX_TIMELINE_DECLS];
    uint8_t            view_tl_name_count;
    LpTimelineAxis     view_tl_axes[LP_MAX_TIMELINE_DECLS];
    uint8_t            view_tl_axis_count;
    LpCssLength        view_tl_inset_start[LP_MAX_TIMELINE_DECLS];
    LpCssLength        view_tl_inset_end[LP_MAX_TIMELINE_DECLS];
    uint8_t            view_tl_inset_count;
    char              *timeline_scopes[LP_MAX_TIMELINE_DECLS];
    uint8_t            timeline_scope_count;
} LpScrollAnimProps;

/* M8q: CSS Motion Path Level 1 (NULL on LpComputedStyle when all initial) */
typedef struct {
    LpOffsetPathKind   path_kind;
    /* ray() */
    float              ray_angle_deg;
    LpRaySize          ray_size;
    bool               ray_contain;
    bool               ray_has_at;
    LpClipPos          ray_at;
    LpClipBox          ray_box;
    /* <basic-shape> || <coord-box> | path() */
    LpClipPath         shape;
    bool               shape_has_explicit_at;
    /* offset-distance (default 0px; % resolves against total path length) */
    LpCssLength        distance;
    /* offset-rotate (default auto 0deg; reverse == auto 180deg) */
    LpOffsetRotateKind rotate_kind;
    float              rotate_deg;
    /* offset-anchor (default auto -> falls back to transform-origin) */
    bool               anchor_auto;
    LpClipPos          anchor;
    /* offset-position (default normal) */
    LpOffsetPosKind    position_kind;
    LpClipPos          position;
} LpMotionPathProps;

/* M8r: CSS Animations Level 2 — multi-animation layer list & composition (NULL when single-layer) */
#define LP_MAX_ANIM_LAYERS 8

typedef struct {
    char              *name;
    float              duration_ms;
    bool               duration_auto;
    float              delay_ms;
    LpTimingFn         timing;
    float              iterations;
    LpAnimDirection    direction;
    LpAnimFill         fill;
    bool               paused;
    LpAnimComposite    composition;
    LpAnimTimelineKind timeline_kind;
    LpScrollerKind     timeline_scroller;
    LpTimelineAxis     timeline_axis;
    LpCssLength        timeline_inset_start;
    LpCssLength        timeline_inset_end;
    char              *timeline_name;
    LpAnimRangeBound   range_start;
    LpAnimRangeBound   range_end;
} LpAnimLayer;

typedef struct {
    uint8_t     count;
    LpAnimLayer layers[LP_MAX_ANIM_LAYERS];
    bool        has_under_sizing;
    LpCssLength under_sizing[7]; /* width, height, min-width, min-height, max-width, max-height, flex-basis */
} LpAnimList;

/* CSS Writing Modes Level 4 (M8s) */
typedef enum {
    LP_WM_HORIZONTAL_TB = 0,
    LP_WM_VERTICAL_RL   = 1,
    LP_WM_VERTICAL_LR   = 2,
    LP_WM_SIDEWAYS_RL   = 3,
    LP_WM_SIDEWAYS_LR   = 4
} LpWritingMode;

typedef enum {
    LP_TEXT_ORIENT_MIXED    = 0,
    LP_TEXT_ORIENT_UPRIGHT  = 1,
    LP_TEXT_ORIENT_SIDEWAYS = 2
} LpTextOrientation;

static inline bool lp_wm_is_vertical(LpWritingMode wm) {
    return wm != LP_WM_HORIZONTAL_TB;
}
static inline bool lp_wm_is_block_rl(LpWritingMode wm) {
    return wm == LP_WM_VERTICAL_RL || wm == LP_WM_SIDEWAYS_RL;
}
/* True when inline-start is at the physical max end of the inline axis
 * (right in horizontal-tb RTL, bottom in vertical-rl/lr/sideways-rl RTL
 * or sideways-lr LTR). */
static inline bool lp_wm_is_inline_reversed(LpWritingMode wm, bool rtl) {
    return (wm == LP_WM_SIDEWAYS_LR) ? !rtl : rtl;
}
static inline bool lp_wm_uses_upright(LpWritingMode wm, LpTextOrientation orient) {
    return (wm == LP_WM_VERTICAL_RL || wm == LP_WM_VERTICAL_LR) &&
           orient == LP_TEXT_ORIENT_UPRIGHT;
}

/* CSS Ruby Layout Level 1 (M9d) */
typedef enum {
    LP_RUBY_POS_OVER            = 0,
    LP_RUBY_POS_UNDER           = 1,
    LP_RUBY_POS_ALTERNATE       = 2,
    LP_RUBY_POS_ALTERNATE_OVER  = 3,
    LP_RUBY_POS_ALTERNATE_UNDER = 4,
    LP_RUBY_POS_INTER_CHARACTER = 5
} LpRubyPosition;

typedef enum {
    LP_RUBY_ALIGN_SPACE_AROUND  = 0,
    LP_RUBY_ALIGN_START         = 1,
    LP_RUBY_ALIGN_CENTER        = 2,
    LP_RUBY_ALIGN_SPACE_BETWEEN = 3
} LpRubyAlign;

typedef enum {
    LP_RUBY_OVERHANG_AUTO = 0,
    LP_RUBY_OVERHANG_NONE = 1
} LpRubyOverhang;

/* M9f: CSS Containment 2 content-visibility */
typedef enum {
    LP_CONTENT_VIS_VISIBLE = 0,
    LP_CONTENT_VIS_AUTO    = 1,
    LP_CONTENT_VIS_HIDDEN  = 2
} LpContentVisibility;

/* M9f: CSS Fonts 5 font-size-adjust */
typedef enum {
    LP_FSA_NONE      = 0,
    LP_FSA_NUMBER    = 1,
    LP_FSA_FROM_FONT = 2
} LpFontSizeAdjustKind;

typedef enum {
    LP_FSA_METRIC_EX_HEIGHT = 0,
    LP_FSA_METRIC_CAP_HEIGHT,
    LP_FSA_METRIC_CH_WIDTH,
    LP_FSA_METRIC_IC_WIDTH,
    LP_FSA_METRIC_IC_HEIGHT
} LpFontSizeAdjustMetric;

/* M9f: CSS Writing Modes 3 unicode-bidi (matches LP_UBIDI_MODE_* in lp_hyphen_native.h) */
typedef enum {
    LP_UBIDI_NORMAL           = 0,
    LP_UBIDI_EMBED            = 1,
    LP_UBIDI_ISOLATE          = 2,
    LP_UBIDI_BIDI_OVERRIDE    = 3,
    LP_UBIDI_ISOLATE_OVERRIDE = 4,
    LP_UBIDI_PLAINTEXT        = 5
} LpUnicodeBidi;

/* M9f: CSS Writing Modes 3 text-combine-upright */
typedef enum {
    LP_TCU_NONE = 0,
    LP_TCU_ALL  = 1
} LpTextCombineUpright;

typedef struct {
    int              tag_kind;
    LpDisplay        display;
    LpPosition       position;
    bool             border_box;

    LpCssLength      width;
    LpCssLength      height;
    LpCssLength      min_width;
    LpCssLength      min_height;
    LpCssLength      max_width;
    LpCssLength      max_height;
    float            aspect_ratio; /* 0 = auto, >0 = width / height */
    bool             aspect_ratio_from_css;

    LpCssLength      margin_top;
    LpCssLength      margin_right;
    LpCssLength      margin_bottom;
    LpCssLength      margin_left;

    LpCssLength      padding_top;
    LpCssLength      padding_right;
    LpCssLength      padding_bottom;
    LpCssLength      padding_left;

    float            border_top;
    float            border_right;
    float            border_bottom;
    float            border_left;
    LpBorderStyle    border_top_style;
    LpBorderStyle    border_right_style;
    LpBorderStyle    border_bottom_style;
    LpBorderStyle    border_left_style;
    LpColor          border_top_color;
    LpColor          border_right_color;
    LpColor          border_bottom_color;
    LpColor          border_left_color;

    float            outline_width;   /* computed used width: 0 when outline_style == LP_OUTLINE_NONE */
    LpOutlineStyle   outline_style;
    LpColor          outline_color;
    float            outline_offset;  /* signed CSS px (negative insets outline inside border box) */

    LpCssLength      radii[4]; /* TL, TR, BR, BL */

    LpCssLength      top;
    LpCssLength      right;
    LpCssLength      bottom;
    LpCssLength      left;
    int32_t          z_index;
    bool             z_index_auto;

    LpFlexDir        flex_direction;
    bool             flex_wrap;
    LpAlign          justify_content;
    LpAlign          align_items;
    LpAlign          align_self;
    LpAlign          align_content;
    LpAlign          justify_items;
    LpAlign          justify_self;
    float            flex_grow;
    float            flex_shrink;
    LpCssLength      flex_basis;
    int32_t          order;

    bool             has_row_gap;
    LpCssLength      row_gap;
    bool             has_column_gap;
    LpCssLength      column_gap;

    LpGridTemplate   grid_cols;
    LpGridTemplate   grid_rows;
    bool             has_grid_auto_rows;
    LpGridTrack      grid_auto_rows;
    bool             has_grid_auto_cols;
    LpGridTrack      grid_auto_cols;
    bool             grid_auto_flow_column;
    bool             grid_auto_flow_dense;
    LpGridArea      *grid_areas;
    size_t           grid_area_count;
    char            *grid_area;
    int32_t          grid_col_start;
    int32_t          grid_col_end;
    int32_t          grid_col_span;
    char            *grid_col_start_name;
    char            *grid_col_end_name;
    bool             grid_col_start_is_span;
    bool             grid_col_end_is_span;
    int32_t          grid_row_start;
    int32_t          grid_row_end;
    int32_t          grid_row_span;
    char            *grid_row_start_name;
    char            *grid_row_end_name;
    bool             grid_row_start_is_span;
    bool             grid_row_end_is_span;

    LpOverflow       overflow_x;
    LpOverflow       overflow_y;
    bool             visible;
    float            opacity;
    bool             pointer_events_none;

    LpColor          background_color;
    bool             has_gradient;
    LpPreciseGradient *precise_gradient; /* immutable sparse allocation, owned by this style */
    LpCssBackground  bg;
    LpBlendMode      mix_blend_mode;
    bool             isolation_isolate;
    LpCssShadow      shadows[8];
    uint8_t          shadow_count;
    LpFilterList     filter;
    LpFilterList     backdrop_filter;
    LpCssMask        mask;
    LpClipPath       clip_path;
    bool             author_paint;

    LpColor          color;
    LpColorValue     color_value; /* precise inherited foreground/currentColor */
    bool             color_value_valid;
    LpColor          color_value_mirror; /* detects explicit legacy embedder writes */
    bool             author_color; /* own valid author colour, not inherited ownership */
    bool             author_bg;    /* own valid author background-color, not inherited ownership */
    float            font_size;
    float            root_font_size;
    float            root_ch_px;
    int32_t          font_weight;
    bool             italic;
    char            *font_family;
    LpLineHeightKind line_height_kind;
    float            line_height;
    float            letter_spacing;
    float            word_spacing;
    float            tab_size;
    bool             tab_size_is_length;
    bool             break_anywhere; /* derived OR of the two CSS properties below */
    bool             overflow_wrap_anywhere;
    bool             word_break_anywhere;
    LpTextAlign      text_align;
    LpTextAlignLast  text_align_last;
    LpTextTransform  text_transform;
    uint8_t          text_decoration;
    LpColor          text_decoration_color;
    bool             text_decoration_color_is_current;
    LpTextDecorationStyle text_decoration_style;
    LpTextDecorationThicknessKind text_decoration_thickness_kind;
    LpCssLength      text_decoration_thickness;
    bool             text_underline_offset_auto;
    LpCssLength      text_underline_offset;
    uint8_t          text_underline_position;
    LpTextDecorationSkipInk text_decoration_skip_ink;
    LpTextEmphasisShape text_emphasis_shape;
    bool             text_emphasis_open;
    char             text_emphasis_str[20];
    LpColor          text_emphasis_color;
    bool             text_emphasis_color_is_current;
    uint8_t          text_emphasis_position;
    uint8_t          decorations_in_effect;
    LpColor          decorations_color_in_effect;
    LpTextDecorationStyle decorations_style_in_effect;
    LpTextDecorationThicknessKind decorations_thickness_kind_in_effect;
    LpCssLength      decorations_thickness_in_effect;
    LpTextShadow     text_shadows[LP_MAX_TEXT_SHADOWS];
    uint8_t          text_shadow_count;
    LpCssLength      text_indent;
    LpWhiteSpace     white_space; /* Derived paragraph/paint projection, not cascade storage. */
    LpWhiteSpaceCollapse white_space_collapse;
    LpTextWrapMode   text_wrap_mode;
    LpTextWrapStyle  text_wrap_style;
    uint8_t         white_space_trim;
    bool              text_overflow_ellipsis;
    int32_t           line_clamp;
    int32_t           webkit_line_clamp;
    int32_t           standard_line_clamp;
    bool              webkit_box;
    LpWebkitBoxOrient webkit_box_orient;
    LpFieldSizing     field_sizing;
    LpObjectFit       object_fit;
    bool              object_fit_set;
    LpMaskPosition    object_position;
    LpVerticalAlign   vertical_align;
    LpCssLength       vertical_align_len;
    LpColorMode       accent_color_mode;
    LpColor           accent_color;
    LpColorMode       caret_color_mode;
    LpColor           caret_color;
    LpCursor          cursor;
    LpUserSelect      user_select;
    uint8_t           color_scheme_flags;
    /* container-type / container-name (not inherited). Names borrow stylesheet
     * strings: a name absent from the sheet's string table cannot be queried. */
    uint8_t          container_type;
    uint8_t          container_name_count;
    const char      *container_names[LP_CONTAINER_NAMES_MAX];

    /* Pseudo-element content (NULL == none/normal => no box generated) */
    char            *content;

    LpCssTransform   transform; /* composed consumer view */
    LpCssTransform   transform_list; /* computed transform property before individual composition; frame materializers must preserve separately */
    LpTransformOp    individual_transform[3]; /* translate, rotate, scale (2D/3D) */
    bool             individual_transform_set[3];
    LpCssLength      transform_origin_x;
    LpCssLength      transform_origin_y;
    float            transform_origin_z;
    bool             has_perspective;
    float            perspective;
    LpCssLength      perspective_origin_x;
    LpCssLength      perspective_origin_y;
    bool             preserve_3d;
    bool             backface_hidden;
    LpTransformBox   transform_box;
    uint16_t         will_change_flags;

    /* CSS Lists Level 3 (inherited) */
    LpListStyleType     list_style_type;
    char               *list_style_string;    /* owned UTF-8 for LP_LIST_STYLE_STRING */
    LpListStylePosition list_style_position;
    char               *list_style_image_url; /* owned URL string or NULL for none */

    /* CSS Tables Level 3 / CSS 2.2 §17 */
    LpBorderCollapse border_collapse;   /* inherited, initial separate */
    float            border_spacing_x;  /* inherited, initial 0px */
    float            border_spacing_y;  /* inherited, initial 0px */
    LpTableLayout    table_layout;      /* not inherited, initial auto */
    LpCaptionSide    caption_side;      /* inherited, initial top */
    LpEmptyCells     empty_cells;       /* inherited, initial show */

    /* CSS Scrollbars 1, Overflow 4 scrollbar-gutter, Overscroll 1, CSSOM View, Scroll Snap 1 (M7d) & Writing Modes 4 (M8s) */
    bool                   direction_rtl;              /* inherited, initial false (ltr) */
    LpWritingMode          writing_mode;               /* inherited, initial horizontal-tb */
    LpTextOrientation      text_orientation;           /* inherited, initial mixed */
    LpScrollbarWidth       scrollbar_width;            /* inherited, initial auto */
    uint8_t                scrollbar_color_flags;      /* bit0=set, bit1=thumb currentcolor, bit2=track currentcolor */
    LpColor                scrollbar_thumb_color;      /* inherited */
    LpColor                scrollbar_track_color;      /* inherited */
    LpScrollbarGutter      scrollbar_gutter;           /* not inherited, initial auto */
    LpOverscrollBehavior   overscroll_behavior_x;      /* not inherited, initial auto */
    LpOverscrollBehavior   overscroll_behavior_y;      /* not inherited, initial auto */
    LpScrollBehavior       scroll_behavior;            /* not inherited, initial auto */
    LpScrollSnapAxis       scroll_snap_axis;           /* not inherited, initial none */
    LpScrollSnapStrictness scroll_snap_strictness;     /* not inherited, initial proximity */
    LpScrollSnapAlign      scroll_snap_align_y;        /* block axis (1st token), not inherited */
    LpScrollSnapAlign      scroll_snap_align_x;        /* inline axis (2nd token), not inherited */
    LpScrollSnapStop       scroll_snap_stop;           /* not inherited, initial normal */
    float                  scroll_margin_top;          /* signed px, not inherited, initial 0 */
    float                  scroll_margin_right;
    float                  scroll_margin_bottom;
    float                  scroll_margin_left;
    LpCssLength            scroll_padding_top;         /* auto or non-negative len/pct, not inherited */
    LpCssLength            scroll_padding_right;
    LpCssLength            scroll_padding_bottom;
    LpCssLength            scroll_padding_left;

    /* CSS Fonts 4, Text 3 hyphens, Multi-column 1, Fragmentation 3, Floats, Basic UI 4, Pointer Events (M7e) */
    uint8_t                font_variant_numeric;       /* inherited, bitmask LP_FVN_* (0 = normal) */
    float                  font_stretch;               /* inherited, percentage > 0 (initial 100.0f) */
    LpFontFeature          font_features[LP_MAX_FONT_FEATURES];   /* inherited */
    uint8_t                font_feature_count;         /* inherited, 0 = normal */
    LpFontVariation        font_variations[LP_MAX_FONT_VARIATIONS]; /* inherited */
    uint8_t                font_variation_count;       /* inherited, 0 = normal */
    LpHyphens              hyphens;                    /* inherited, initial manual */
    LpLineBreak            line_break;                 /* inherited, initial auto (CSS Text 3/4) */
    int32_t                column_count;               /* not inherited, 0 = auto, >=1 */
    LpCssLength            column_width;               /* not inherited, initial auto */
    float                  column_rule_width;          /* not inherited, initial 3.0f (medium) */
    LpBorderStyle          column_rule_style;          /* not inherited, initial none */
    LpColor                column_rule_color;          /* not inherited, initial currentcolor */
    bool                   column_rule_color_is_current;
    LpColumnSpan           column_span;                /* not inherited, initial none */
    LpColumnFill           column_fill;                /* not inherited, initial balance */
    LpBreakValue           break_before;               /* not inherited, initial auto */
    LpBreakValue           break_after;                /* not inherited, initial auto */
    LpBreakInside          break_inside;               /* not inherited, initial auto */
    LpFloat                css_float;                  /* not inherited, initial none */
    LpClear                css_clear;                  /* not inherited, initial none */
    LpResize               resize;                     /* not inherited, initial none */
    LpAppearance           appearance;                 /* not inherited, initial auto */
    uint8_t                touch_action;               /* not inherited, bitmask LP_TOUCH_* (0 = auto) */

    /* M8a: CSS Containment 2, Viewport 1 zoom, Fragmentation 3, Masking 1 mask-type, Color Adjust, Font Smoothing, Preflight */
    uint8_t                contain_flags;              /* not inherited, bitmask LP_CONTAIN_* (0 = none) */
    float                  zoom;                       /* not inherited, own factor > 0 (initial 1.0f) */
    float                  effective_zoom;             /* cumulative parent.effective_zoom * zoom (initial 1.0f) */
    float                  unzoomed_font_size;         /* unzoomed computed font_size for child inheritance */
    LpBoxDecorationBreak   box_decoration_break;       /* not inherited, initial slice */
    LpMaskType             mask_type;                  /* not inherited, initial luminance */
    LpForcedColorAdjust    forced_color_adjust;        /* inherited, initial auto */
    LpFontSmoothing        webkit_font_smoothing;      /* inherited, initial auto */
    LpMozFontSmoothing     moz_osx_font_smoothing;     /* inherited, initial auto */
    float                  text_size_adjust;           /* inherited, -1.0f=auto, 0.0f=none, >0=percentage */
    LpColor                webkit_tap_highlight_color; /* inherited, initial transparent (0x00000000u) */

    LpCustomProps    custom;
    LpCssTransitions transitions; /* owns independent full computed longhand lists */

    /* CSS Animations 1 (first animation of the `animation` list; NULL name == none) */
    char            *anim_name;
    float            anim_duration_ms;
    float            anim_delay_ms;
    LpTimingFn       anim_timing;
    float            anim_iterations;   /* INFINITY == infinite */
    LpAnimDirection  anim_direction;
    LpAnimFill       anim_fill;
    bool             anim_paused;       /* animation-play-state: paused */
    bool             anim_fill_applied; /* forwards/both final keyframe applied to this style "at rest" */
    /* Underlying (pre-animation) values for implicit 0% / 100% keyframes of live ticks */
    float            anim_under_opacity;
    LpColor          anim_under_bg;
    LpCssTransform   anim_under_transform;

    /* M8b: CSS SVG 2 painting properties (inherited; svg_css_specified is non-inherited per-element bitmask) */
    LpSvgPaint       svg_fill;
    LpSvgPaint       svg_stroke;
    LpCssLength      svg_stroke_width;
    float            svg_fill_opacity;
    float            svg_stroke_opacity;
    LpSvgFillRule    svg_fill_rule;
    LpSvgLineCap     svg_stroke_linecap;
    LpSvgLineJoin    svg_stroke_linejoin;
    float            svg_stroke_miterlimit;
    uint16_t         svg_css_specified;

    /* M8c: CSS Generated Content 3 & CSS Lists/Counters 3 */
    LpContentValue   content_val;       /* parsed multi-item content list (normal/none/list) */
    LpQuotesValue    quotes;            /* inherited: auto / none / (open,close) pairs */
    LpCounterOpList  counter_reset;     /* non-inherited */
    LpCounterOpList  counter_increment; /* non-inherited */
    LpCounterOpList  counter_set;       /* non-inherited */

    /* M8m: CSS Anchor Positioning Level 1 (NULL when unused; owned) */
    LpAnchorProps   *anchor_props;

    /* M8n: CSS Scroll-Driven Animations Level 1 (NULL when unused; owned) */
    LpScrollAnimProps *scroll_anim_props;

    /* M8p: CSS Values & Units Level 5 interpolate-size (inherited; default numeric-only) */
    LpInterpolateSize  interpolate_size;

    /* M8q: CSS Motion Path Level 1 (NULL when unused; owned) */
    LpMotionPathProps *motion_path;
    /* Underlying (pre-animation) values for implicit 0%/100% keyframes of motion path */
    LpCssLength        anim_under_offset_distance;
    LpOffsetRotateKind anim_under_offset_rotate_kind;
    float              anim_under_offset_rotate_deg;

    /* M8r: CSS Animations Level 2 — animation-composition & multi-animation list */
    LpAnimComposite    anim_composition;
    LpAnimList        *anim_list;

    /* M8u: CSS Backgrounds & Borders Level 3 §6 — border-image */
    LpCssBorderImage   border_image;

    /* M8v: CSS Shapes Level 1 — shape-outside / shape-margin / shape-image-threshold */
    LpShapeOutside    *shape_outside;         /* NULL when none; owned */
    LpCssLength        shape_margin;          /* non-negative len/pct (pct of containing block inline size) */
    float              shape_image_threshold; /* [0.0f .. 1.0f], initial 0.0f */

    /* M8z: CSS Fonts Level 4 (font-variant-*, font-kerning, font-optical-sizing, font-synthesis*)
     *      & CSS Images Level 4 (image-rendering, image-orientation) */
    LpFontVariantCaps     font_variant_caps;          /* inherited, initial normal (0) */
    uint16_t              font_variant_ligatures;     /* inherited, bitmask LP_FVL_* (0 = normal) */
    LpFontVariantPosition font_variant_position;      /* inherited, initial normal (0) */
    uint16_t              font_variant_east_asian;    /* inherited, bitmask LP_FVEA_* (0 = normal) */
    LpFontKerning         font_kerning;               /* inherited, initial auto (0) */
    LpFontOpticalSizing   font_optical_sizing;        /* inherited, initial auto (0) */
    LpFontSynthesisMode   font_synthesis_weight;      /* inherited, initial auto (0) */
    LpFontSynthesisMode   font_synthesis_style;       /* inherited, initial auto (0) */
    LpFontSynthesisMode   font_synthesis_small_caps;  /* inherited, initial auto (0) */
    LpImageRendering      image_rendering;            /* inherited, initial auto (0) */
    LpImageOrientation    image_orientation;          /* inherited, initial from-image (0) */

    /* M9c: CSS Fonts Level 4 Alternates & Color Palettes */
    char                 *font_variant_alternates;    /* inherited, NULL = normal; owned */
    LpFontFeature        *font_alt_features;          /* cascade-resolved OpenType features from alternates; owned */
    uint32_t              font_alt_feature_count;
    char                 *font_palette;               /* inherited, NULL = normal; owned */
    LpFontPaletteSpec    *font_palette_spec;          /* cascade-resolved palette tree; NULL = normal; owned */

    /* M9d: CSS Ruby Layout Level 1 */
    LpRubyPosition        ruby_position;              /* inherited, initial over (0) */
    LpRubyAlign           ruby_align;                 /* inherited, initial space-around (0) */
    LpRubyOverhang        ruby_overhang;              /* inherited, initial auto (0) */

    /* M9e: CSS View Transitions Level 1 & Level 2 Same-Document (NULL when unused; owned) */
    LpViewTransitionProps *vt_props;

    /* M9f: Multi-locale hyphens, hyphenate-*, content-visibility, contain-intrinsic-*,
     *      font-size-adjust, unicode-bidi, text-combine-upright */
    char                   lang[32];                     /* inherited effective BCP 47 tag (empty if absent) */
    char                   hyphenate_character[16];      /* inherited; custom UTF-8 hyphen string when hyphenate_character_custom */
    bool                   hyphenate_character_custom;   /* inherited; false => auto ('-'), true => hyphenate_character */
    uint8_t                hyphenate_limit_word;         /* inherited; 0 => auto (5) */
    uint8_t                hyphenate_limit_before;       /* inherited; 0 => auto (locale leftmin) */
    uint8_t                hyphenate_limit_after;        /* inherited; 0 => auto (locale rightmin) */
    LpContentVisibility    content_visibility;           /* non-inherited; initial visible (0) */
    LpCssLength            contain_intrinsic_width;      /* non-inherited; LP_LEN_NONE => none */
    bool                   contain_intrinsic_width_auto; /* auto <length> remembered-size modifier */
    LpCssLength            contain_intrinsic_height;     /* non-inherited; LP_LEN_NONE => none */
    bool                   contain_intrinsic_height_auto;
    LpFontSizeAdjustKind   font_size_adjust_kind;        /* inherited; initial none (0) */
    LpFontSizeAdjustMetric font_size_adjust_metric;      /* inherited; initial ex-height (0) */
    float                  font_size_adjust_value;       /* inherited; positive aspect ratio when NUMBER */
    LpUnicodeBidi          unicode_bidi;                 /* non-inherited; initial normal (0) */
    LpTextCombineUpright   text_combine_upright;         /* inherited; initial none (0) */
} LpComputedStyle;

static inline uint8_t lp_style_effective_contain(const LpComputedStyle *cs) {
    if (!cs) return LP_CONTAIN_NONE;
    uint8_t c = cs->contain_flags;
    if (cs->content_visibility == LP_CONTENT_VIS_HIDDEN) {
        c |= LP_CONTAIN_STRICT;
    } else if (cs->content_visibility == LP_CONTENT_VIS_AUTO) {
        c |= LP_CONTAIN_CONTENT;
    }
    return c;
}

static inline bool lp_style_skips_contents(const LpComputedStyle *cs) {
    return cs && cs->content_visibility == LP_CONTENT_VIS_HIDDEN;
}

static inline float lp_style_contain_intrinsic_px(LpCssLength l) {
    return (l.kind == LP_LEN_VALUE && l.px == l.px && l.px >= 0.0f && l.px < 1e30f) ? l.px : 0.0f;
}

static inline bool lp_style_has_view_transition_name(const LpComputedStyle *cs) {
    if (!cs) return false;
    if (cs->vt_props) {
        if (cs->vt_props->name_kind == LP_VT_NAME_IDENT &&
            cs->vt_props->name && cs->vt_props->name[0] != '\0')
            return true;
        if (cs->vt_props->name_kind == LP_VT_NAME_MATCH_ELEMENT)
            return true;
        if (cs->vt_props->name_explicit)
            return false;
    }
    return cs->tag_kind == LP_TAG_KIND_HTML;
}

static inline const char *lpcss_computed_view_transition_name(const LpComputedStyle *cs) {
    if (!cs) return NULL;
    if (cs->vt_props) {
        if (cs->vt_props->name_kind == LP_VT_NAME_IDENT &&
            cs->vt_props->name && cs->vt_props->name[0] != '\0')
            return cs->vt_props->name;
        if (cs->vt_props->name_kind == LP_VT_NAME_MATCH_ELEMENT)
            return NULL;
        if (cs->vt_props->name_explicit)
            return NULL;
    }
    return cs->tag_kind == LP_TAG_KIND_HTML ? "root" : NULL;
}

typedef bool (*LpAnchorLookupFn)(void *ctx, const char *name,
                                 float *ax, float *ay, float *aw, float *ah);

/* Evaluates a CSS length/percentage expression containing anchor() and/or anchor-size()
 * (standalone or nested inside calc()/min()/max()/clamp()/math functions).
 * slot is one of LP_ANC_EXPR_* (0..13). Returns false if invalid at computed-value time
 * (e.g. missing anchor without fallback or cross-axis anchor() without fallback). */
bool lpcss_eval_anchor_expr(const char *expr, uint8_t slot,
                            float basis_px, float cb_w, float cb_h,
                            uint8_t tactics, bool cb_rtl, bool self_rtl,
                            float em_px, float rem_px, float vw_px, float vh_px,
                            float ch_px, float rch_px,
                            LpAnchorLookupFn lookup, void *lookup_ctx,
                            float *out_px);

/* Live keyframe sample for ticked visual properties + M8p sizing + M8q motion path */
typedef struct {
    bool        applies;      /* false: no keyframe effect at this time (fill rules) */
    bool        finished;     /* after-phase reached (finite animations) */
    LpAnimPhase phase;
    bool        has_opacity;
    float       opacity;
    bool        has_bg;
    LpColor     bg;
    bool        has_transform;
    float       tx, ty, sx, sy, deg; /* resolved 2D transform parts */
    bool        has_width;
    bool        has_height;
    bool        has_min_width;
    bool        has_max_width;
    bool        has_min_height;
    bool        has_max_height;
    bool        has_flex_basis;
    LpCssLength width;
    LpCssLength height;
    LpCssLength min_width;
    LpCssLength max_width;
    LpCssLength min_height;
    LpCssLength max_height;
    LpCssLength flex_basis;
    /* M8q: CSS Motion Path Level 1 */
    bool               has_offset_distance;
    LpCssLength        offset_distance;
    bool               has_offset_rotate;
    LpOffsetRotateKind offset_rotate_kind;
    float              offset_rotate_deg;
} LpAnimSample;

/* Allocation-free borrowed transition views. Zero list counts mean initial
 * singleton all/0ms/0ms/ease; failed lookup preserves *out. Last matching item wins. */
uint32_t lpcss_transition_unresolved_components(const LpComputedStyle *);
size_t lpcss_transition_item_count(const LpComputedStyle *);
bool lpcss_transition_item_at(const LpComputedStyle *,size_t,LpCssTransitionItem *out);
bool lpcss_transition_for_property(const LpComputedStyle *,uint32_t single_property_bit,LpCssTransitionItem *out);

/* Samples the computed style's animation at elapsed_ms since the animation started. box_w/box_h
 * resolve percentage translates. Returns false when the style has no resolvable animation. */
bool lpcss_animation_sample(const LpCssStylesheet *sheet,
                            const LpComputedStyle *cs,
                            LpViewport vp,
                            float box_w,
                            float box_h,
                            double elapsed_ms,
                            LpAnimSample *out);
LpAnimTiming lpcss_animation_timing(const LpComputedStyle *cs);

/* Public CSS <color> parser: named, hex, rgb/hsl, Lab/LCH/OKLab/OKLCH,
 * color(srgb/srgb-linear/display-p3), color-mix, transparent and currentColor. */
bool lpcss_parse_color(const char *raw, LpColor current_color, LpColor *out);

/* M8b: SVG 2 <paint> parser (none | currentColor | <color> | url(#id) [fallback]?),
 * stroke-width presentation attribute parser, and SVG 2 §7.10 stroke-width resolver. */
bool lpcss_parse_svg_paint_attr(const char *raw, LpColor current_color, bool dark_scheme, LpSvgPaint *out);
bool lpcss_parse_svg_stroke_width_attr(const char *raw, float font_size, float root_font_size,
                                       float vp_w, float vp_h, LpCssLength *out);
float lpcss_resolve_svg_stroke_width(LpCssLength sw, const float viewbox[4]);

void  lp_computed_style_init(LpComputedStyle *cs);
void  lp_computed_style_free(LpComputedStyle *cs);
/* Owning clone into an initialized destination. Failure leaves destination intact.
 * Stack paint views may borrow a shallow copy but must never free or retain it. */
bool lp_computed_style_clone(const LpComputedStyle *source,LpComputedStyle *destination);
float lp_computed_line_height_px(const LpComputedStyle *cs, float font_px);
static inline float lp_outline_outset(const LpComputedStyle *cs) {
    if (!cs || cs->outline_style == LP_OUTLINE_NONE || cs->outline_width <= 0.0f) return 0.0f;
    if (((cs->outline_color >> 24) & 0xFFu) == 0) return 0.0f;
    float e = cs->outline_offset + cs->outline_width;
    return e > 0.0f ? e : 0.0f;
}
static inline float lp_border_image_outset(const LpComputedStyle *cs) {
    if (!cs || !lp_border_image_is_active(&cs->border_image)) return 0.0f;
    double bt = (cs->border_top_style != LP_BORDER_NONE && cs->border_top_style != LP_BORDER_HIDDEN) ? (double)cs->border_top : 0.0;
    double br = (cs->border_right_style != LP_BORDER_NONE && cs->border_right_style != LP_BORDER_HIDDEN) ? (double)cs->border_right : 0.0;
    double bb = (cs->border_bottom_style != LP_BORDER_NONE && cs->border_bottom_style != LP_BORDER_HIDDEN) ? (double)cs->border_bottom : 0.0;
    double bl = (cs->border_left_style != LP_BORDER_NONE && cs->border_left_style != LP_BORDER_HIDDEN) ? (double)cs->border_left : 0.0;
    double m = lp_border_image_max_outset(&cs->border_image, bt, br, bb, bl);
    return m > 0.0 ? (float)m : 0.0f;
}
static inline float lp_resolve_text_indent(const LpComputedStyle *cs, float container_width_px) {
    if (!cs) return 0.0f;
    if (cs->text_indent.kind == LP_LEN_AUTO || cs->text_indent.kind == LP_LEN_NONE) return 0.0f;
    float basis = (container_width_px == container_width_px && container_width_px > 0.0f && container_width_px < 1e8f)
        ? container_width_px : 0.0f;
    float v = lp_len_resolve_or(cs->text_indent, basis, 0.0f);
    return (v == v && v > -1e6f && v < 1e6f) ? v : 0.0f;
}
static inline bool lp_text_indent_has_pct(const LpComputedStyle *cs) {
    if (!cs) return false;
    const LpCssLength *l = &cs->text_indent;
    if (l->kind == LP_LEN_AUTO || l->kind == LP_LEN_NONE) return false;
    if (l->pct != 0.0f) return true;
    if (l->kind == LP_LEN_CLAMP) {
        if ((l->has_min && l->min_pct != 0.0f) || (l->has_max && l->max_pct != 0.0f)) return true;
        for (uint8_t i = 0; i < l->expr_len && i < 16u; i++) {
            if (l->expr_ops[i] == LP_EXPR_PUSH_TERM && l->expr_pct[i] != 0.0f) return true;
        }
    }
    return false;
}
static inline bool lp_text_indent_is_nonzero(const LpComputedStyle *cs) {
    if (!cs) return false;
    if (lp_text_indent_has_pct(cs)) return true;
    float v = lp_resolve_text_indent(cs, 0.0f);
    return v < -1e-4f || v > 1e-4f;
}
static inline bool lp_style_resolve_accent_color(const LpComputedStyle *cs, LpColor *out_color) {
    if (!cs) return false;
    if (cs->accent_color_mode == LP_COLOR_MODE_AUTO) return false;
    if (out_color) *out_color = (cs->accent_color_mode == LP_COLOR_MODE_CURRENTCOLOR) ? cs->color : cs->accent_color;
    return true;
}
static inline LpColor lp_style_resolve_caret_color(const LpComputedStyle *cs) {
    if (!cs) return 0xFF000000u;
    if (cs->caret_color_mode == LP_COLOR_MODE_COLOR) return cs->caret_color;
    return cs->color;
}
static inline bool lp_style_used_color_scheme_is_dark(const LpComputedStyle *cs, bool viewport_dark) {
    if (!cs) return false;
    uint8_t f = cs->color_scheme_flags;
    bool has_light = (f & LP_COLOR_SCHEME_LIGHT) != 0;
    bool has_dark  = (f & LP_COLOR_SCHEME_DARK)  != 0;
    if (has_dark && !has_light) return true;
    if (has_light && !has_dark) return false;
    if (has_light && has_dark)  return viewport_dark;
    return false;
}
static inline const char *lp_cursor_css_name(LpCursor c) {
    switch (c) {
        case LP_CURSOR_AUTO:          return NULL;
        case LP_CURSOR_DEFAULT:       return "default";
        case LP_CURSOR_NONE:          return "none";
        case LP_CURSOR_CONTEXT_MENU:  return "context-menu";
        case LP_CURSOR_HELP:          return "help";
        case LP_CURSOR_POINTER:       return "pointer";
        case LP_CURSOR_PROGRESS:      return "progress";
        case LP_CURSOR_WAIT:          return "wait";
        case LP_CURSOR_CELL:          return "cell";
        case LP_CURSOR_CROSSHAIR:     return "crosshair";
        case LP_CURSOR_TEXT:          return "text";
        case LP_CURSOR_VERTICAL_TEXT: return "vertical-text";
        case LP_CURSOR_ALIAS:         return "alias";
        case LP_CURSOR_COPY:          return "copy";
        case LP_CURSOR_MOVE:          return "move";
        case LP_CURSOR_NO_DROP:       return "no-drop";
        case LP_CURSOR_NOT_ALLOWED:   return "not-allowed";
        case LP_CURSOR_GRAB:          return "grab";
        case LP_CURSOR_GRABBING:      return "grabbing";
        case LP_CURSOR_ALL_SCROLL:    return "all-scroll";
        case LP_CURSOR_COL_RESIZE:    return "col-resize";
        case LP_CURSOR_ROW_RESIZE:    return "row-resize";
        case LP_CURSOR_N_RESIZE:      return "n-resize";
        case LP_CURSOR_E_RESIZE:      return "e-resize";
        case LP_CURSOR_S_RESIZE:      return "s-resize";
        case LP_CURSOR_W_RESIZE:      return "w-resize";
        case LP_CURSOR_NE_RESIZE:     return "ne-resize";
        case LP_CURSOR_NW_RESIZE:     return "nw-resize";
        case LP_CURSOR_SE_RESIZE:     return "se-resize";
        case LP_CURSOR_SW_RESIZE:     return "sw-resize";
        case LP_CURSOR_EW_RESIZE:     return "ew-resize";
        case LP_CURSOR_NS_RESIZE:     return "ns-resize";
        case LP_CURSOR_NESW_RESIZE:   return "nesw-resize";
        case LP_CURSOR_NWSE_RESIZE:   return "nwse-resize";
        case LP_CURSOR_ZOOM_IN:       return "zoom-in";
        case LP_CURSOR_ZOOM_OUT:      return "zoom-out";
        default:                      return NULL;
    }
}
static inline float lp_text_shadow_outset(const LpComputedStyle *cs) {
    if (!cs || cs->text_shadow_count == 0) return 0.0f;
    float out = 0.0f;
    for (uint8_t i = 0; i < cs->text_shadow_count && i < LP_MAX_TEXT_SHADOWS; i++) {
        if (((cs->text_shadows[i].color >> 24) & 0xFFu) == 0) continue;
        float ox = cs->text_shadows[i].offset_x < 0.0f ? -cs->text_shadows[i].offset_x : cs->text_shadows[i].offset_x;
        float oy = cs->text_shadows[i].offset_y < 0.0f ? -cs->text_shadows[i].offset_y : cs->text_shadows[i].offset_y;
        float b  = cs->text_shadows[i].blur > 0.0f ? cs->text_shadows[i].blur * 1.5f : 0.0f;
        float e  = (ox > oy ? ox : oy) + b;
        if (e > out) out = e;
    }
    return out;
}
static inline float lp_text_decoration_thickness_px(LpTextDecorationThicknessKind kind,
                                                    LpCssLength len,
                                                    float font_px,
                                                    float font_thickness_px) {
    if (kind == LP_TDT_LENGTH) {
        float v = lp_len_resolve_or(len, font_px, 0.0f);
        if (v == v && v > 0.0f && v < 1e5f) return v < 1.0f ? 1.0f : v;
    }
    if (kind == LP_TDT_FROM_FONT && font_thickness_px == font_thickness_px &&
        font_thickness_px > 0.0f && font_thickness_px < 1e5f) {
        return font_thickness_px < 1.0f ? 1.0f : font_thickness_px;
    }
    float auto_t = (float)((int)(font_px * 0.09f + 0.5f));
    return auto_t < 1.0f ? 1.0f : auto_t;
}
static inline float lp_text_underline_offset_px(const LpComputedStyle *cs,
                                                float font_px,
                                                float default_offset_px) {
    if (!cs || cs->text_underline_offset_auto) return default_offset_px;
    float v = lp_len_resolve_or(cs->text_underline_offset, font_px, default_offset_px);
    return (v == v && v > -1e5f && v < 1e5f) ? v : default_offset_px;
}

static inline LpTextAlign lp_text_align_resolve(LpTextAlign ta, bool rtl) {
    if (ta == LP_TA_START) return rtl ? LP_TA_RIGHT : LP_TA_LEFT;
    if (ta == LP_TA_END)   return rtl ? LP_TA_LEFT  : LP_TA_RIGHT;
    return ta;
}

static inline LpTextAlign lp_text_align_effective_last(LpTextAlign ta, LpTextAlignLast tal, bool rtl) {
    switch (tal) {
        case LP_TAL_START:   return rtl ? LP_TA_RIGHT : LP_TA_LEFT;
        case LP_TAL_END:     return rtl ? LP_TA_LEFT  : LP_TA_RIGHT;
        case LP_TAL_LEFT:    return LP_TA_LEFT;
        case LP_TAL_RIGHT:   return LP_TA_RIGHT;
        case LP_TAL_CENTER:  return LP_TA_CENTER;
        case LP_TAL_JUSTIFY: return LP_TA_JUSTIFY;
        case LP_TAL_AUTO:
        default:
            if (ta == LP_TA_JUSTIFY) return rtl ? LP_TA_RIGHT : LP_TA_LEFT;
            return lp_text_align_resolve(ta, rtl);
    }
}

static inline bool lp_text_emphasis_active(const LpComputedStyle *cs) {
    if (!cs || cs->text_emphasis_shape == LP_TE_SHAPE_NONE) return false;
    if (cs->text_emphasis_shape == LP_TE_SHAPE_STRING && cs->text_emphasis_str[0] == '\0') return false;
    return true;
}

static inline const char *lp_text_emphasis_mark_utf8(const LpComputedStyle *cs, bool is_vertical) {
    if (!cs) return "";
    LpTextEmphasisShape sh = cs->text_emphasis_shape;
    if (sh == LP_TE_SHAPE_NONE) return "";
    if (sh == LP_TE_SHAPE_STRING) return cs->text_emphasis_str;
    if (sh == LP_TE_SHAPE_AUTO) sh = is_vertical ? LP_TE_SHAPE_SESAME : LP_TE_SHAPE_CIRCLE;
    bool open = cs->text_emphasis_open;
    switch (sh) {
        case LP_TE_SHAPE_DOT:           return open ? "\xE2\x97\xA6" : "\xE2\x80\xA2"; /* ◦ / • */
        case LP_TE_SHAPE_CIRCLE:        return open ? "\xE2\x97\x8B" : "\xE2\x97\x8F"; /* ○ / ● */
        case LP_TE_SHAPE_DOUBLE_CIRCLE: return open ? "\xE2\x97\x8E" : "\xE2\x97\x89"; /* ◎ / ◉ */
        case LP_TE_SHAPE_TRIANGLE:      return open ? "\xE2\x96\xB3" : "\xE2\x96\xB2"; /* △ / ▲ */
        case LP_TE_SHAPE_SESAME:        return open ? "\xEF\xB9\x86" : "\xEF\xB9\x85"; /* ﹆ / ﹅ */
        default: return "";
    }
}

static inline LpColor lp_text_emphasis_resolve_color(const LpComputedStyle *cs, LpColor glyph_color) {
    if (!cs) return glyph_color;
    return cs->text_emphasis_color_is_current ? glyph_color : cs->text_emphasis_color;
}

static inline bool lp_text_emphasis_should_mark_cp(uint32_t cp) {
    /* CSS Text Decoration Level 4 §3.1: skip whitespace/separators, control/format,
     * and Unicode punctuation (except allowlisted # % & @ § ¶ ‰ ‱ ⁊). */
    if (cp <= 0x20u || (cp >= 0x7Fu && cp <= 0xA0u)) return false;
    if (cp == 0x00ADu || cp == 0x1680u || (cp >= 0x2000u && cp <= 0x200Fu) ||
        cp == 0x2028u || cp == 0x2029u || cp == 0x202Fu || cp == 0x205Fu ||
        cp == 0x3000u || cp == 0xFEFFu || cp == 0xFFFCu) return false;
    if (cp < 0x80u) {
        /* Allowlisted ASCII punctuation: # % & @ */
        if (cp == '#' || cp == '%' || cp == '&' || cp == '@') return true;
        /* Letters, digits, symbols (+ < = > ^ ` | ~) get marks; ASCII punctuation skipped */
        if ((cp >= '0' && cp <= '9') || (cp >= 'A' && cp <= 'Z') || (cp >= 'a' && cp <= 'z') ||
            cp == '$' || cp == '+' || cp == '<' || cp == '=' || cp == '>' ||
            cp == '^' || cp == '`' || cp == '|' || cp == '~') return true;
        return false;
    }
    /* Allowlisted non-ASCII punctuation: § ¶ ‰ ‱ ⁊ */
    if (cp == 0x00A7u || cp == 0x00B6u || cp == 0x2030u || cp == 0x2031u || cp == 0x204Au) return true;
    /* Common non-ASCII punctuation blocks */
    if (cp == 0x00A1u || cp == 0x00ABu || cp == 0x00B7u || cp == 0x00BBu || cp == 0x00BFu) return false;
    if ((cp >= 0x2010u && cp <= 0x2027u) || (cp >= 0x2032u && cp <= 0x2049u) ||
        (cp >= 0x204Bu && cp <= 0x205Eu)) return false;
    if (cp >= 0x3001u && cp <= 0x301Fu) return false;
    if ((cp >= 0xFF01u && cp <= 0xFF0Fu && cp != 0xFF03u && cp != 0xFF05u && cp != 0xFF06u) ||
        (cp >= 0xFF1Au && cp <= 0xFF1Fu) || (cp >= 0xFF3Bu && cp <= 0xFF3Fu) ||
        (cp >= 0xFF5Bu && cp <= 0xFF65u)) return false;
    return true;
}

static inline float lp_text_underline_y_px(const LpComputedStyle *cs,
                                           float baseline_y,
                                           float descent_px,
                                           float font_px,
                                           float default_offset_px,
                                           float font_u_pos_px) {
    uint8_t tup = cs ? cs->text_underline_position : LP_TUP_AUTO;
    if (tup & LP_TUP_UNDER) {
        float off = (cs && !cs->text_underline_offset_auto)
            ? lp_text_underline_offset_px(cs, font_px, 0.0f) : 0.0f;
        return baseline_y + (descent_px > 0.0f ? descent_px : font_px * 0.22f) + off;
    }
    if ((tup & LP_TUP_FROM_FONT) && font_u_pos_px == font_u_pos_px && font_u_pos_px > 0.0f && font_u_pos_px < 1e4f) {
        float off = (cs && !cs->text_underline_offset_auto)
            ? lp_text_underline_offset_px(cs, font_px, font_u_pos_px) : font_u_pos_px;
        return baseline_y + off;
    }
    return baseline_y + lp_text_underline_offset_px(cs, font_px, default_offset_px);
}

static inline size_t lp_skip_ink_subtract(float lx0, float lx1,
                                          const LpSpan1D *skips, size_t n_skips,
                                          LpSpan1D *out, size_t max_out) {
    if (!out || max_out == 0u || lx1 <= lx0 + 0.25f) return 0u;
    if (!skips || n_skips == 0u) {
        out[0].x0 = lx0;
        out[0].x1 = lx1;
        return 1u;
    }
    /* Copy and sort clamped skip intervals */
    LpSpan1D buf[64];
    size_t m = 0u;
    for (size_t i = 0u; i < n_skips && m < 64u; i++) {
        float a = skips[i].x0 < lx0 ? lx0 : skips[i].x0;
        float b = skips[i].x1 > lx1 ? lx1 : skips[i].x1;
        if (b <= a) continue;
        size_t pos = m;
        while (pos > 0u && buf[pos - 1u].x0 > a) {
            buf[pos] = buf[pos - 1u];
            pos--;
        }
        buf[pos].x0 = a;
        buf[pos].x1 = b;
        m++;
    }
    size_t cnt = 0u;
    float cur = lx0;
    for (size_t i = 0u; i < m; i++) {
        if (buf[i].x0 > cur + 0.5f && cnt < max_out) {
            out[cnt].x0 = cur;
            out[cnt].x1 = buf[i].x0;
            cnt++;
        }
        if (buf[i].x1 > cur) cur = buf[i].x1;
    }
    if (lx1 > cur + 0.5f && cnt < max_out) {
        out[cnt].x0 = cur;
        out[cnt].x1 = lx1;
        cnt++;
    }
    return cnt;
}

/* ---- Styled Node Query Interface for Cascade ------------------------------------------------- */
typedef struct LpStyleQueryNode LpStyleQueryNode;
typedef enum { LP_SELECTOR_FALSE=0,LP_SELECTOR_TRUE=1,LP_SELECTOR_UNKNOWN=2 } LpSelectorResult;
typedef enum { LP_ATTRIBUTE_UNKNOWN=0,LP_ATTRIBUTE_ABSENT=1,LP_ATTRIBUTE_PRESENT=2 } LpAttributeAvailability;
/* Values are explicit byte spans; SIZE_MAX leaves value unknown even if presence is known. */
typedef LpAttributeAvailability (*LpStandardAttributeQuery)(const LpStyleQueryNode *,const char *,const char **,size_t *,void *);
/* Optional '0' glyph advance measurer in CSS px (<=0 falls back to 0.5*font_size per CSS Values 4). */
typedef float (*LpMeasureChFn)(void *ctx, const LpComputedStyle *font_style);
/* Query-container facts for an element whose own style is already computed.
 * size_known=false (no laid-out size yet) makes every query against it false. */
typedef struct {
    uint8_t type; /* LP_CONTAINER_* bitmask */
    uint8_t name_count;
    const char *const *names;
    bool size_known;
    float content_width, content_height; /* CSS px content box */
    float font_size, root_font_size;
    float ch_px, root_ch_px; /* <= 0 falls back to 0.5*font_size / 0.5*root_font_size */
    const LpComputedStyle *computed_style; /* optional: container's computed style for style() queries */
    bool scroll_state_known;
    uint8_t stuck_edges;      /* LP_SS_EDGE_* */
    uint8_t scrollable_edges; /* LP_SS_EDGE_* */
    uint8_t snapped_axes;     /* LP_SS_SNAP_* */
} LpCssQueryContainer;
#define LP_DIR_INHERIT           0u /* resolve via standard_attribute_query("dir") + style_parent inheritance */
#define LP_DIR_LTR               1u /* explicit known directionality: ltr */
#define LP_DIR_RTL               2u /* explicit known directionality: rtl */
struct LpStyleQueryNode {
    int                             tag_kind;
    uint8_t                         pseudo_flags; /* LP_PSEUDO_* */
    uint8_t                         ext_pseudo_element; /* LP_EXT_PSEUDO_* when LP_PSEUDO_EL(pseudo_flags) == LP_PSEUDO_EXTENDED */
    uint8_t                         directionality; /* LP_DIR_* */
    const LpNodeStyle              *record;       /* immutable projection of committed complete props */
    const LpKeyVal                 *synth_attrs;  /* optional synthetic attrs (e.g. invalid="true") */
    size_t                          synth_attr_count;
    bool                            suppress_inline_vars; /* true on generated pseudo-element queries */
    const LpStyleQueryNode         *style_parent;
    const LpStyleQueryNode         *originating_element; /* generated pseudo selector subject; inheritance parent stays distinct */
    LpStandardAttributeQuery standard_attribute_query;
    void *standard_attribute_context;
    bool disabled_attribute_known; /* only actual button/input enabled state */
    bool disabled_attribute_present;
    const LpStyleQueryNode *const  *children;
    size_t                          child_count;
    const LpCssQueryContainer      *query_container; /* NULL: not a query container */
    LpMeasureChFn                   measure_ch; /* optional; NULL => 0.5*font_size fallback */
    void                           *measure_ch_ctx;
    /* M9e: Active View Transition & ::view-transition* selector/UA-cascade context */
    bool                            vt_active;
    const char *const              *vt_active_types;
    size_t                          vt_active_type_count;
    const char                     *vt_pseudo_name;
    const char *const              *vt_pseudo_classes;
    size_t                          vt_pseudo_class_count;
    bool                            vt_pseudo_paired;
    /* M9f: Optional explicit BCP 47 language tag (NULL => resolve via lang/xml:lang attr + style_parent) */
    const char                     *lang;
};
/* True only when every container query of the rule selects an eligible ancestor
 * container (style_parent chain) with known size/style and all predicates hold. */
bool lpcss_container_matches(const LpCssRule *rule,const LpStyleQueryNode *node);
bool lpcss_container_matches_ex(const LpCssStylesheet *sheet,LpViewport vp,const LpCssRule *rule,const LpStyleQueryNode *node);

/* Full shared matcher uses style-parent children in DOM order, including hidden elements. */
LpSelectorResult lpcss_selector_evaluate(const LpCssRule *rule,const LpStyleQueryNode *node);
bool lpcss_selector_matches(const LpCssRule *rule, const LpStyleQueryNode *node);

/* Declaration identities use array positions, never cascade-priority bits.
 * RULE: container=rules index; KEYFRAME: container=keyframes index, section=stop
 * index; REGISTRATION: container=prop_defs index. INLINE_CUSTOM: declaration=var
 * index. UA has no compiler-side source location. UINT32_MAX means unavailable.
 * These references identify encoded records, not invented source line spans. */
typedef enum {
    LP_CSS_SOURCE_UNKNOWN=0, LP_CSS_SOURCE_RULE, LP_CSS_SOURCE_KEYFRAME,
    LP_CSS_SOURCE_REGISTRATION, LP_CSS_SOURCE_INLINE_CUSTOM, LP_CSS_SOURCE_UA
} LpCssSourceKind;
typedef struct {
    LpCssSourceKind kind;
    uint32_t container_index, section_index, declaration_index;
} LpCssDeclarationRef;
typedef enum {
    LP_CSS_DIAG_RETAINED=0, LP_CSS_DIAG_INVALID_LITERAL,
    LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED, LP_CSS_DIAG_UNSUPPORTED_LOWERING,
    LP_CSS_DIAG_NO_SHARED_CONSUMER, LP_CSS_DIAG_VALUE_UNRESOLVED,
    LP_CSS_DIAG_RESOURCE_FAILURE, LP_CSS_DIAG_APPROXIMATION
} LpCssDiagnosticCode;
typedef enum {
    LP_CSS_PHASE_INVENTORY=0, LP_CSS_PHASE_ADMISSION, LP_CSS_PHASE_WINNER
} LpCssDiagnosticPhase;
typedef struct {
    LpCssDiagnosticCode code;
    LpCssDiagnosticPhase phase;
    LpCssDeclarationRef source;
    const char *original_property, *original_value;
    const char *property, *value;
    const LpStyleQueryNode *node;
    bool conditions_evaluated;
    const char *target;
} LpCssDiagnostic;
/* All pointers, including the diagnostic itself, borrow only for the callback.
 * Copy retained data. Callbacks may run repeatedly; callers own cross-frame
 * deduplication by source/code/property/value/target. No process-global state.
 * NO_SHARED_CONSUMER describes this computed-style stage, not absence of an
 * independent host consumer. RETAINED is not a capability/support assertion. */
typedef void (*LpCssDiagnosticSink)(const LpCssDiagnostic *,void *);
typedef struct {
    LpCssDiagnosticSink sink;
    void *context;
    const char *target; /* label only, default shared-c; never selects semantics */
} LpCssDiagnosticOptions;
const char *lpcss_diagnostic_code_name(LpCssDiagnosticCode);
/* Visits every retained rule/keyframe declaration and registration, including
 * inactive guards, with conditions_evaluated=false. Requires a non-NULL sink.
 * Compiler-side parser skips/source spans remain in the separate JSON sidecar. */
size_t lpcss_audit_declarations(const LpCssStylesheet *,LpCssDiagnosticSink,void *);
void lpcss_cascade_compute_diagnostics(const LpCssStylesheet *sheet,
                           const LpStyleQueryNode *node,
                           const LpComputedStyle *parent_style,
                           LpViewport vp,LpComputedStyle *out,
                           const LpCssDiagnosticOptions *diagnostics);
/* Returns true if at least one rule with declarations matches node under vp (@media/@supports/@container/selector). */
bool lpcss_any_rule_matches(const LpCssStylesheet *sheet,
                            const LpStyleQueryNode *node,
                            LpViewport vp);

/* Checked candidate publication for the portable frame builder. Evaluation owns
 * a call-local resource context; known allocation/budget failures discard the
 * candidate. Destination is zero-initialized or API-owned and failure preserves
 * it. Unsupported CSS remains a separate diagnostic/policy matter. This checks
 * cascade resources, not layout/frame/paint allocation or full CSS conformance. */
typedef enum {
    LP_CSS_COMPUTE_OK=0, LP_CSS_COMPUTE_INVALID_INPUT,
    LP_CSS_COMPUTE_RESOURCE_FAILURE, LP_CSS_COMPUTE_RESOURCE_AUDIT_INCOMPLETE
} LpCssComputeStatus;
LpCssComputeStatus lpcss_cascade_compute_checked(const LpCssStylesheet *,
    const LpStyleQueryNode *,const LpComputedStyle *,LpViewport,
    LpComputedStyle *inout,const LpCssDiagnosticOptions *);
LpCssComputeStatus lpcss_cascade_compute_starting_style_checked(const LpCssStylesheet *,
    const LpStyleQueryNode *,const LpComputedStyle *,LpViewport,
    LpComputedStyle *inout,const LpCssDiagnosticOptions *);

/* Checked sampling shares the actual sampler and its call-local resource context.
 * Invalid/resource/incomplete results preserve both outputs. Missing sheet/name/
 * keyframes gives OK,resolved=false without changing the sample. Resolved means
 * keyframes/timing found (the legacy bool), independently of sample.applies.
 * Finite negative elapsed time is valid. No resource context escapes in outputs. */
LpCssComputeStatus lpcss_animation_sample_checked(const LpCssStylesheet *,
    const LpComputedStyle *,LpViewport,float box_w,float box_h,double elapsed_ms,
    LpAnimSample *inout,bool *resolved,const LpCssDiagnosticOptions *);

/* M8n: Scroll-driven animation progress sampler (progress in (-inf, +inf) relative
 * to [range_start, range_end]; active in [0, 1], with endpoint-inclusive handling when
 * at_timeline_end is true). Inactive timelines return OK with resolved=true, applies=false. */
LpCssComputeStatus lpcss_animation_sample_progress_checked(const LpCssStylesheet *,
    const LpComputedStyle *,LpViewport,float box_w,float box_h,
    bool timeline_active,double overall_progress,bool range_degenerate,bool at_timeline_end,
    LpAnimSample *inout,bool *resolved,const LpCssDiagnosticOptions *);

/* M8r: Multi-layer animation sampler supporting CSS Animations Level 2 animation-composition
 * (replace | add | accumulate), multi-animation stacking, and mixed time/scroll timelines. */
typedef struct {
    bool   use_progress;
    double elapsed_ms;
    bool   timeline_active;
    double overall_progress;
    bool   range_degenerate;
    bool   at_timeline_end;
} LpAnimLayerInput;

LpCssComputeStatus lpcss_animation_sample_layers_checked(const LpCssStylesheet *,
    const LpComputedStyle *,LpViewport,float box_w,float box_h,
    const LpAnimLayerInput *inputs,size_t input_count,
    LpAnimSample *inout,bool *resolved,const LpCssDiagnosticOptions *);

void lpcss_cascade_compute(const LpCssStylesheet *sheet,
                           const LpStyleQueryNode *node,
                           const LpComputedStyle *parent_style,
                           LpViewport vp,
                           LpComputedStyle *out);
void lpcss_cascade_compute_starting_style(const LpCssStylesheet *sheet,
                                          const LpStyleQueryNode *node,
                                          const LpComputedStyle *parent_style,
                                          LpViewport vp,
                                          LpComputedStyle *out);

/* Applies text-transform (uppercase / lowercase / capitalize) returning newly allocated UTF-8 string */
char *lpcss_apply_text_transform(const char *src, LpTextTransform tt);

/* M8z: Full CSS Fonts Level 4 OpenType feature resolver merging (in CSS Fonts 4 §7.2 order):
 *   1. @font-face font-feature-settings (`face_features`)
 *   2. font-kerning (normal -> kern=1, none -> kern=0)
 *   3. font-variant-ligatures (none, [no-]common/discretionary/historical/contextual)
 *   4. font-variant-caps (smcp/c2sc/pcap/c2pc/unic/titl)
 *   5. font-variant-numeric (lnum/onum/pnum/tnum/frac/afrc/ordn/zero)
 *   6. font-variant-position (subs/sups)
 *   7. font-variant-east-asian (jp78..trad, fwid/pwid, ruby)
 *   8. element font-feature-settings (highest priority)
 * Returns number of entries written (<= out_cap). */
size_t lp_font_resolve_all_features(const LpComputedStyle *cs,
                                    const LpFontFeature *face_features,
                                    size_t face_feature_count,
                                    LpFontFeature *out,
                                    size_t out_cap);

/* Formats lp_font_resolve_all_features output as `"tag" val, ...` (Pango & Android Paint). */
size_t lp_font_format_all_features(const LpComputedStyle *cs,
                                   const LpFontFeature *face_features,
                                   size_t face_feature_count,
                                   char *out,
                                   size_t out_cap);

/* Resolves synthesized small-caps mode per CSS Fonts Level 4 §6.5 & font-synthesis-small-caps. */
LpSmallCapsSynthMode lp_font_small_caps_synth_mode(const LpComputedStyle *cs,
                                                   bool font_has_native_caps);

/* M9c: Font color palette (COLR/CPAL) resolver & in-memory SFNT CPAL patcher.
 * All 4 native backends share this exact implementation:
 *  - Linux Cairo 1.18 uses lp_font_cpal_resolve_palette() + cairo_font_options_set_custom_palette_color().
 *  - Windows DirectWrite, Apple CoreText, and Android Skia use lp_font_sfnt_patch_cpal() with an
 *    O(1) cache keyed by (font_identity, cs->font_palette_spec->hash). */
LpFontPaletteSpec *lp_font_palette_spec_clone(const LpFontPaletteSpec *src);
void               lp_font_palette_spec_free(LpFontPaletteSpec *spec);

/* Returns true if raw SFNT (TTF/OTF) bytes contain a valid CPAL table. */
bool lp_font_sfnt_has_cpal(const uint8_t *sfnt, size_t sfnt_len);

/* Resolves a CPAL v0/v1 table with `spec` (NULL = palette 0) into 0xAARRGGBB entries.
 * Returns true on success and writes entry count to *out_count (clamped to out_cap). */
bool lp_font_cpal_resolve_palette(const uint8_t *cpal,
                                  size_t cpal_len,
                                  const LpFontPaletteSpec *spec,
                                  LpColor *out_colors,
                                  size_t out_cap,
                                  size_t *out_count);

/* Resolves `spec` directly against full SFNT bytes (convenience wrapper). */
bool lp_font_sfnt_resolve_palette(const uint8_t *sfnt,
                                  size_t sfnt_len,
                                  const LpFontPaletteSpec *spec,
                                  LpColor *out_colors,
                                  size_t out_cap,
                                  size_t *out_count);

/* Clones SFNT bytes, patches palette 0 in the CPAL table with the resolved palette colors,
 * and updates CPAL + head.checkSumAdjustment checksums. Caller frees *out_sfnt with free(). */
bool lp_font_sfnt_patch_cpal(const uint8_t *sfnt,
                             size_t sfnt_len,
                             const LpFontPaletteSpec *spec,
                             uint8_t **out_sfnt,
                             size_t *out_len);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LPCSS_NATIVE_H */
