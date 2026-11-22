#ifndef LP_FILTER_NATIVE_H
#define LP_FILTER_NATIVE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Filter Effects Level 1 & 2 (filter / backdrop-filter) shared pure-C types
 * and bounded pixel processor. No platform graphics dependencies. */

typedef enum {
    LP_FILTER_NONE = 0,
    LP_FILTER_BLUR,         /* amount = radius in resolved CSS px (>= 0) */
    LP_FILTER_BRIGHTNESS,   /* amount = factor >= 0 (1.0 = identity) */
    LP_FILTER_CONTRAST,     /* amount = factor >= 0 (1.0 = identity) */
    LP_FILTER_GRAYSCALE,    /* amount = 0..1 (0.0 = identity) */
    LP_FILTER_HUE_ROTATE,   /* amount = angle in degrees (0.0 = identity) */
    LP_FILTER_INVERT,       /* amount = 0..1 (0.0 = identity) */
    LP_FILTER_OPACITY,      /* amount = 0..1 (1.0 = identity) */
    LP_FILTER_SATURATE,     /* amount = factor >= 0 (1.0 = identity) */
    LP_FILTER_SEPIA,        /* amount = 0..1 (0.0 = identity) */
    LP_FILTER_DROP_SHADOW,  /* dx, dy, blur in CSS px; color ARGB32 */
    LP_FILTER_SVG_URL       /* M9b: url(#id) SVG <filter> graph reference */
} LpFilterOpKind;

/* M9b: Compiled in-document SVG <filter id="..."> graph */
#define LP_SVG_FILTER_MAX_PRIMS   32
#define LP_SVG_FILTER_MAX_MERGE   8
#define LP_SVG_FILTER_MAX_TABLE   32
#define LP_SVG_FILTER_NAME_CAP    32

typedef enum {
    LP_FE_NONE = 0,
    LP_FE_GAUSSIAN_BLUR,
    LP_FE_OFFSET,
    LP_FE_COLOR_MATRIX,
    LP_FE_DROP_SHADOW,
    LP_FE_FLOOD,
    LP_FE_COMPOSITE,
    LP_FE_BLEND,
    LP_FE_MERGE,
    LP_FE_COMPONENT_TRANSFER,
    LP_FE_MORPHOLOGY
} LpSvgFeKind;

typedef enum {
    LP_FE_EDGE_DUPLICATE = 0,
    LP_FE_EDGE_WRAP = 1,
    LP_FE_EDGE_NONE = 2
} LpSvgFeEdgeMode;

typedef enum {
    LP_FE_COMP_OVER = 0,
    LP_FE_COMP_IN = 1,
    LP_FE_COMP_OUT = 2,
    LP_FE_COMP_ATOP = 3,
    LP_FE_COMP_XOR = 4,
    LP_FE_COMP_LIGHTER = 5,
    LP_FE_COMP_ARITHMETIC = 6
} LpSvgFeCompOp;

typedef enum {
    LP_FE_BLEND_NORMAL = 0,
    LP_FE_BLEND_MULTIPLY = 1,
    LP_FE_BLEND_SCREEN = 2,
    LP_FE_BLEND_OVERLAY = 3,
    LP_FE_BLEND_DARKEN = 4,
    LP_FE_BLEND_LIGHTEN = 5,
    LP_FE_BLEND_COLOR_DODGE = 6,
    LP_FE_BLEND_COLOR_BURN = 7,
    LP_FE_BLEND_HARD_LIGHT = 8,
    LP_FE_BLEND_SOFT_LIGHT = 9,
    LP_FE_BLEND_DIFFERENCE = 10,
    LP_FE_BLEND_EXCLUSION = 11
} LpSvgFeBlendMode;

typedef enum {
    LP_FE_FUNC_IDENTITY = 0,
    LP_FE_FUNC_TABLE = 1,
    LP_FE_FUNC_DISCRETE = 2,
    LP_FE_FUNC_LINEAR = 3,
    LP_FE_FUNC_GAMMA = 4
} LpSvgFeFuncType;

typedef struct {
    LpSvgFeFuncType type;
    float           slope;
    float           intercept;
    float           amplitude;
    float           exponent;
    float           offset;
    float           table[LP_SVG_FILTER_MAX_TABLE];
    uint8_t         table_count;
} LpSvgFeTransferFunc;

typedef struct {
    LpSvgFeKind      kind;
    uint8_t          cif_mode; /* 0 = inherit filter, 1 = sRGB, 2 = linearRGB */
    char             in1[LP_SVG_FILTER_NAME_CAP];
    char             in2[LP_SVG_FILTER_NAME_CAP];
    char             result[LP_SVG_FILTER_NAME_CAP];
    /* feGaussianBlur / feDropShadow */
    float            std_x;
    float            std_y;
    LpSvgFeEdgeMode  edge_mode;
    /* feOffset / feDropShadow */
    float            dx;
    float            dy;
    /* feColorMatrix (pre-compiled 4x5 matrix) */
    float            matrix[20];
    /* feFlood / feDropShadow */
    uint32_t         flood_color;
    float            flood_opacity;
    /* feComposite */
    LpSvgFeCompOp    comp_op;
    float            k1, k2, k3, k4;
    /* feBlend */
    LpSvgFeBlendMode blend_mode;
    /* feMerge */
    char             merge_ins[LP_SVG_FILTER_MAX_MERGE][LP_SVG_FILTER_NAME_CAP];
    uint8_t          merge_count;
    /* feComponentTransfer (0=R, 1=G, 2=B, 3=A) */
    LpSvgFeTransferFunc funcs[4];
    /* feMorphology */
    bool             morph_dilate;
    float            morph_rx;
    float            morph_ry;
} LpSvgFilterPrim;

typedef struct LpSvgFilterDef {
    bool             resolved;       /* true iff #id matched an in-document <filter> */
    bool             linear_rgb;     /* true = linearRGB (SVG default), false = sRGB */
    bool             prim_units_bbox;
    float            box_w;          /* resolved element width in CSS px (for objectBoundingBox) */
    float            box_h;          /* resolved element height in CSS px */
    LpSvgFilterPrim *prims;
    uint8_t          prim_count;
} LpSvgFilterDef;

#define LP_FILTER_MAX_OPS 16

typedef struct {
    LpFilterOpKind  kind;
    float           amount;
    float           dx;
    float           dy;
    float           blur;
    uint32_t        color;
    bool            has_color;
    char            url_id[64];
    LpSvgFilterDef *svg_def;         /* owned when kind == LP_FILTER_SVG_URL */
} LpFilterOp;

typedef struct {
    LpFilterOp ops[LP_FILTER_MAX_OPS];
    uint8_t    count;
} LpFilterList;

typedef enum {
    LP_FILTER_FMT_BGRA8_PREMUL = 0, /* Cairo ARGB32 LE, D2D BGRA8, CG byteOrder32Little|premulFirst */
    LP_FILTER_FMT_RGBA8_PREMUL = 1  /* RGBA8 premul in byte order R,G,B,A */
} LpFilterPixelFormat;

typedef struct {
    int32_t left;
    int32_t top;
    int32_t right;
    int32_t bottom;
} LpFilterOutset;

/* Lifecycle helpers for LpFilterList & LpSvgFilterDef. */
void lp_svg_filter_def_free(LpSvgFilterDef *def);
LpSvgFilterDef *lp_svg_filter_def_clone(const LpSvgFilterDef *src);
void lp_filter_list_init(LpFilterList *list);
void lp_filter_list_free(LpFilterList *list);
bool lp_filter_list_copy(const LpFilterList *src, LpFilterList *dst);

/* Conservative physical-pixel outset needed around a box to avoid clipping
 * blur / drop-shadow / SVG filter tails at device scale `scale`. */
LpFilterOutset lp_filter_compute_outset(const LpFilterList *list, double scale);

/* Applies a CSS Filter Effects list in-place to a premultiplied 8-bit/channel
 * buffer (width x height, `stride` bytes per row) at device scale `scale`.
 * `edge_clamp`: false => transparent outside buffer (`filter`),
 *               true  => clamp-to-edge outside buffer (`backdrop-filter`).
 * Bounded: <= 8192/axis, <= 16M pixels, scale in (0, 8]. Returns false on
 * invalid input, budget overflow, or allocation failure (buffer preserved or
 * untouched on pre-check failure). */
bool lp_filter_apply_buffer(const LpFilterList *list,
                            uint8_t *pixels,
                            uint32_t width,
                            uint32_t height,
                            uint32_t stride,
                            LpFilterPixelFormat format,
                            double scale,
                            bool edge_clamp);

#ifdef __cplusplus
}
#endif

#endif /* LP_FILTER_NATIVE_H */
