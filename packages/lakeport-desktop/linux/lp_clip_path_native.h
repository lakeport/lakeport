#ifndef LP_CLIP_PATH_NATIVE_H
#define LP_CLIP_PATH_NATIVE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* CSS Masking Level 1 (clip-path, -webkit-clip-path), CSS Transforms Level 1
 * (transform-box), and CSS Will Change Level 1 (will-change) shared pure-C11
 * types, vector command-list builder, and exact geometric hit-testing.
 * Zero platform graphics dependencies. */

#define LP_CLIP_MAX_POLYGON_POINTS 1024u
#define LP_CLIP_MAX_PATH_LEN       32768u
#define LP_CLIP_MAX_CMDS           16384u

typedef enum {
    LP_CLIP_BOX_NONE = 0,
    LP_CLIP_BOX_BORDER = 1,
    LP_CLIP_BOX_PADDING = 2,
    LP_CLIP_BOX_CONTENT = 3,
    LP_CLIP_BOX_MARGIN = 4,
    LP_CLIP_BOX_FILL = 5,
    LP_CLIP_BOX_STROKE = 6,
    LP_CLIP_BOX_VIEW = 7
} LpClipBox;

typedef enum {
    LP_CLIP_SHAPE_NONE = 0,
    LP_CLIP_SHAPE_BOX = 1,
    LP_CLIP_SHAPE_INSET = 2,
    LP_CLIP_SHAPE_RECT = 3,
    LP_CLIP_SHAPE_XYWH = 4,
    LP_CLIP_SHAPE_CIRCLE = 5,
    LP_CLIP_SHAPE_ELLIPSE = 6,
    LP_CLIP_SHAPE_POLYGON = 7,
    LP_CLIP_SHAPE_PATH = 8,
    LP_CLIP_SHAPE_URL = 9
} LpClipShapeKind;

typedef enum {
    LP_CLIP_FILL_NONZERO = 0,
    LP_CLIP_FILL_EVENODD = 1
} LpClipFillRule;

typedef enum {
    LP_CLIP_RADIUS_LEN = 0,
    LP_CLIP_RADIUS_CLOSEST_SIDE = 1,
    LP_CLIP_RADIUS_FARTHEST_SIDE = 2
} LpClipRadiusKind;

typedef enum {
    LP_TRANSFORM_BOX_VIEW = 0,
    LP_TRANSFORM_BOX_BORDER = 1,
    LP_TRANSFORM_BOX_CONTENT = 2,
    LP_TRANSFORM_BOX_FILL = 3,
    LP_TRANSFORM_BOX_STROKE = 4
} LpTransformBox;

/* CSS Will Change Level 1 flags stored in LpComputedStyle.will_change_flags */
#define LP_WILL_CHANGE_NONE            0x0000u
#define LP_WILL_CHANGE_SCROLL_POSITION 0x0001u
#define LP_WILL_CHANGE_CONTENTS        0x0002u
#define LP_WILL_CHANGE_TRANSFORM       0x0004u
#define LP_WILL_CHANGE_OPACITY         0x0008u
#define LP_WILL_CHANGE_FILTER          0x0010u
#define LP_WILL_CHANGE_CLIP_PATH       0x0020u
#define LP_WILL_CHANGE_FIXED_CB        0x0040u
#define LP_WILL_CHANGE_STACKING        0x0080u
#define LP_WILL_CHANGE_OTHER           0x0100u

typedef struct {
    bool  is_auto;
    float px;
    float pct;
} LpClipLength;

typedef struct {
    LpClipRadiusKind kind;
    float            px;
    float            pct;
} LpClipRadius;

typedef struct {
    LpClipLength x;
    LpClipLength y;
    bool         from_right;
    bool         from_bottom;
} LpClipPos;

typedef struct {
    LpClipLength x;
    LpClipLength y;
} LpClipPoint;

typedef enum {
    LP_CLIP_CMD_MOVE_TO = 1,
    LP_CLIP_CMD_LINE_TO = 2,
    LP_CLIP_CMD_CUBIC_TO = 3,
    LP_CLIP_CMD_CLOSE = 4
} LpClipCmdKind;

typedef struct {
    LpClipCmdKind kind;
    double        x1;
    double        y1;
    double        x2;
    double        y2;
    double        x;
    double        y;
} LpClipCmd;

typedef struct {
    LpClipCmd     *cmds;
    size_t         count;
    size_t         cap;
    LpClipFillRule fill_rule;
} LpClipCmdList;

/* M9b: Compiled in-document SVG <clipPath id="..."> definition. */
typedef struct {
    bool           object_bbox;  /* clipPathUnits="objectBoundingBox" */
    bool           resolved;     /* true iff #id resolved to an SVG <clipPath> */
    LpClipFillRule fill_rule;    /* clip-rule on <clipPath> or child shapes */
    double         transform[6]; /* 2D affine [a,b,c,d,e,f] from <clipPath transform> */
    LpClipCmd     *cmds;         /* flattened child shape commands in <clipPath> user space */
    size_t         cmd_count;
} LpClipSvgDef;

typedef struct {
    bool            active;
    LpClipShapeKind shape;
    LpClipBox       ref_box;     /* LP_CLIP_BOX_NONE => defaults to BORDER for shapes */
    LpClipFillRule  fill_rule;   /* used by POLYGON and PATH */
    /* inset(t,r,b,l) / rect(t,r,b,l) / xywh(x,y,w,h) */
    LpClipLength    rect_vals[4];
    bool            has_round;
    LpClipLength    round_rx[4]; /* TL, TR, BR, BL horizontal corner radii */
    LpClipLength    round_ry[4]; /* TL, TR, BR, BL vertical corner radii */
    /* circle(r at pos) / ellipse(rx ry at pos) */
    LpClipRadius    radius_x;
    LpClipRadius    radius_y;
    LpClipPos       center;
    /* polygon(...) */
    LpClipPoint    *points;
    uint16_t        point_count;
    /* path("...") */
    char           *path_d;
    /* M9b: url(#id) SVG <clipPath> reference */
    char           *url_id;
    LpClipSvgDef   *svg_def;
} LpClipPath;

/* Element box geometry in element-local border-box coordinates (origin at border-box TL). */
typedef struct {
    double box_w;
    double box_h;
    double border_top;
    double border_right;
    double border_bottom;
    double border_left;
    double padding_top;
    double padding_right;
    double padding_bottom;
    double padding_left;
    double margin_top;
    double margin_right;
    double margin_bottom;
    double margin_left;
    double radii[4]; /* border-radius TL, TR, BR, BL in CSS px */
} LpClipMetrics;

/* Lifecycle helpers for LpClipPath (clone/free owned polygon points, path_d, url_id, svg_def). */
void lp_clip_path_init(LpClipPath *cp);
void lp_clip_path_free(LpClipPath *cp);
bool lp_clip_path_copy(const LpClipPath *src, LpClipPath *dst);
bool lp_clip_path_is_active(const LpClipPath *cp);

/* M9b: Lifecycle & builder helpers for compiled SVG <clipPath> definitions. */
void lp_clip_svg_def_free(LpClipSvgDef *def);
LpClipSvgDef *lp_clip_svg_def_clone(const LpClipSvgDef *src);
bool lp_clip_cmd_list_append_rect(LpClipCmdList *out, double x, double y, double w, double h,
                                  double rx, double ry, const double mat[6]);
bool lp_clip_cmd_list_append_ellipse(LpClipCmdList *out, double cx, double cy, double rx, double ry,
                                     const double mat[6]);
bool lp_clip_cmd_list_append_polygon(LpClipCmdList *out, const double *xy, size_t pair_count,
                                     bool closed, const double mat[6]);
bool lp_clip_cmd_list_append_svg_path_d(LpClipCmdList *out, const char *d, const double mat[6]);

/* Resolves reference box (x, y, w, h) in element-local border-box coordinates. */
void lp_clip_resolve_ref_box(LpClipBox box, const LpClipMetrics *m,
                             double *out_x, double *out_y, double *out_w, double *out_h);

/* Builds flat cubic-Bezier/line vector command list for cp in element-local
 * border-box coordinates (shifted by offset_x, offset_y).
 * Returns false on allocation failure or invalid input. On success with an
 * empty path (e.g. path("") or collapsed 0x0 inset or empty <clipPath>), returns
 * true with count==0, meaning the element is completely clipped out (nothing visible). */
bool lp_clip_path_build_commands(const LpClipPath *cp, const LpClipMetrics *m,
                                 double offset_x, double offset_y,
                                 LpClipCmdList *out);
void lp_clip_path_cmd_list_free(LpClipCmdList *list);

/* Exact geometric point-in-clip-path test in element-local border-box coordinates.
 * Returns true if !cp || !cp->active (unclipped), or if (x, y) is inside the shape. */
bool lp_clip_path_hit_test(const LpClipPath *cp, const LpClipMetrics *m,
                           double x, double y);

#ifdef __cplusplus
}
#endif

#endif /* LP_CLIP_PATH_NATIVE_H */
