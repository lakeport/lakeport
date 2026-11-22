/*
 * Lakeport Desktop (Linux C11) — GTK/Cairo/Pango-free pure helpers shared by lpcss_native.c,
 * layout_native.c and lakeport_linux_host.c, and unit-tested by tests/layout_native_test.c.
 *
 *   - Bounded LRU text-measurement cache (hash map + doubly-linked list, hit/miss counters)
 *   - Stable `order` permutation sort
 *   - position: sticky clamp
 *   - Grid repeat(auto-fill | auto-fit, ...) repetition count + auto-fit empty-track collapse
 *   - align-content line distribution
 *   - Viewport culling rectangle test (visible rect +/- one viewport overscan)
 *   - Gradient colour-stop fix-up (CSS Images 3 §3.5.3) + Cairo [0,1] offset normalisation
 *   - Keyframe timing: cubic-bezier / steps easing, iteration/direction/fill-mode phase,
 *     colour & scalar interpolation
 *   - data-lp-svg path parser (M/L/H/V/C/Q/Z abs + rel, Q -> cubic), viewBox, xMidYMid meet
 *   - Pointer drag-and-drop tracker (threshold, drop-over transitions, release decision)
 *
 * No function in this file touches GTK, GDK, Cairo, Pango or Fontconfig.
 */
#ifndef LAKEPORT_LP_NATIVE_PURE_H
#define LAKEPORT_LP_NATIVE_PURE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- 1. LRU text-measurement cache ----------------------------------------------------------- */
#define LP_TEXT_LRU_CAPACITY 2048u

typedef struct {
    const char *text;
    const char *font_family;
    float       font_size;
    int32_t     font_weight;
    float       letter_spacing;
    float       max_width_bucket; /* lp_text_width_bucket(); INFINITY == unbounded */
    /* Additional measurement-affecting inputs (superset key; never weakens correctness) */
    uint32_t    style_bits;       /* italic, white-space, ellipsis, align, decoration ... */
    float       line_height_px;
    int32_t     max_lines;
} LpTextKey;

typedef struct {
    float   width;
    float   height;
    int32_t lines;
    float   half_leading;
} LpTextVal;

typedef struct {
    uint64_t  hash;
    char     *key;      /* serialised key bytes (owned) */
    size_t    key_len;
    LpTextVal val;
    int32_t   prev;     /* LRU list (head = most recent) */
    int32_t   next;
    int32_t   chain;    /* hash bucket chain */
    bool      used;
} LpTextLruEntry;

typedef struct {
    LpTextLruEntry *slots;
    int32_t        *buckets;
    uint32_t        capacity;
    uint32_t        bucket_count;
    uint32_t        count;
    int32_t         head;
    int32_t         tail;
    uint64_t        hits;
    uint64_t        misses;
    uint64_t        evictions;
} LpTextLru;

/* round(max_width * 4) / 4, or INFINITY when unbounded / non-finite / negative */
float lp_text_width_bucket(float max_width_px);
bool  lp_text_lru_init(LpTextLru *c, uint32_t capacity);
void  lp_text_lru_free(LpTextLru *c);
void  lp_text_lru_clear(LpTextLru *c); /* drops entries, keeps counters */
bool  lp_text_lru_get(LpTextLru *c, const LpTextKey *k, LpTextVal *out);
void  lp_text_lru_put(LpTextLru *c, const LpTextKey *k, const LpTextVal *v);

/* ---- 2. Stable order sort -------------------------------------------------------------------- */
/* Convert an explicit CSS dimension to its outer border-box dimension. */
float lp_box_outer_size(float size, float padding_border, bool border_box);
/* Writes a permutation of 0..n-1 into perm, stable-sorted by orders[] ascending. */
void lp_stable_order_perm(const int32_t *orders, size_t n, size_t *perm);

/* ---- 3. position: sticky ---------------------------------------------------------------------- */
/* Start-edge (top / left) contract: scroll <= 0 -> in_flow; else
 * min(max(in_flow, scroll + inset), parent_content_end - box_size). */
float lp_sticky_clamp_start(float in_flow, float scroll, float inset, float parent_content_end, float box_size);
/* End-edge (bottom / right): max(min(in_flow, scroll + view - inset - box), parent_content_start) */
float lp_sticky_clamp_end(float in_flow, float scroll, float view_size, float inset,
                          float parent_content_start, float box_size);

/* ---- 4. Grid auto-repeat ---------------------------------------------------------------------- */
/* Repetitions for repeat(auto-fill|auto-fit, pattern): max(1, floor((avail - fixed_sum - gap*fixed_count
 * + gap) / (pattern_sum + gap*pattern_count))). NaN/inf avail or non-positive pattern -> 1. Capped. */
int    lp_grid_auto_repeat_count(float avail, float gap, float fixed_sum, int fixed_count,
                                 float pattern_sum, int pattern_count, int max_reps);
/* Auto-fit: tracks that are both in_auto[i] and !occupied[i] collapse. Writes map[i] = compact index
 * or -1, returns compact count (>= 1 when C >= 1: if everything would collapse, track 0 is kept). */
size_t lp_grid_autofit_compact(const bool *occupied, const bool *in_auto, size_t C, int *map);

/* ---- 5. align-content distribution ------------------------------------------------------------ */
typedef enum {
    LP_AC_NORMAL = 0, /* behaves as stretch for flex lines */
    LP_AC_START,
    LP_AC_END,
    LP_AC_CENTER,
    LP_AC_SPACE_BETWEEN,
    LP_AC_SPACE_AROUND,
    LP_AC_SPACE_EVENLY,
    LP_AC_STRETCH
} LpAlignContentMode;

/* Given free space and line count, returns leading offset, extra between-line spacing and per-line
 * stretch addition. Negative free space: start/end/center still shift (CSS overflow), distribution
 * modes fall back to start (space-between) or center (around/evenly); stretch adds nothing. */
void lp_align_content_distribute(LpAlignContentMode mode, float free_space, size_t lines,
                                 float *out_start, float *out_between, float *out_stretch_each);

/* ---- 6. Viewport culling ----------------------------------------------------------------------- */
#define LP_CULL_MIN_CHILDREN 64u
typedef struct {
    float x0, y0, x1, y1; /* visible content rect expanded by one viewport overscan on each side */
} LpCullRect;

LpCullRect lp_cull_rect(float scroll_x, float scroll_y, float client_w, float client_h);
bool       lp_cull_intersects(const LpCullRect *r, float x, float y, float w, float h);

/* ---- 7. Gradient colour-stop fix-up ------------------------------------------------------------ */
/* has[i]/frac[i]: positioned stops as fractions of the gradient line (may be < 0 or > 1).
 * Output: CSS fixed-up fractions (first default 0, last default 1, monotone clamp, even distribution). */
void lp_gradient_fixup(const bool *has, const float *frac, size_t n, float *out);
/* Maps fixed-up fractions into Cairo's [0,1] offsets by extending the gradient line to [t0, t1]. */
void lp_gradient_normalize(float *offs, size_t n, float *out_t0, float *out_t1);

/* ---- 8. Keyframe timing & interpolation -------------------------------------------------------- */
#define LP_TF_LINEAR_MAX_STOPS 48

typedef enum {
    LP_TF_LINEAR    = 0,
    LP_TF_CUBIC     = 1,
    LP_TF_STEPS     = 2,
    LP_TF_LINEAR_FN = 3
} LpTimingKind;

typedef struct {
    float input;
    float output;
} LpLinearStop;

typedef struct {
    LpTimingKind kind;
    float        x1, y1, x2, y2; /* cubic-bezier control points */
    int32_t      steps;
    uint8_t      step_pos;       /* 0 = jump-end (end), 1 = jump-start (start), 2 = jump-none, 3 = jump-both */
    uint8_t      linear_count;   /* number of canonicalized linear() stops (2..LP_TF_LINEAR_MAX_STOPS) */
    LpLinearStop linear_stops[LP_TF_LINEAR_MAX_STOPS];
} LpTimingFn;

LpTimingFn lp_timing_linear(void);
LpTimingFn lp_timing_ease(void);
float      lp_timing_eval(const LpTimingFn *tf, float x);

typedef enum { LP_ANIM_DIR_NORMAL = 0, LP_ANIM_DIR_REVERSE, LP_ANIM_DIR_ALTERNATE, LP_ANIM_DIR_ALT_REVERSE } LpAnimDirection;
typedef enum { LP_ANIM_FILL_NONE = 0, LP_ANIM_FILL_FORWARDS, LP_ANIM_FILL_BACKWARDS, LP_ANIM_FILL_BOTH } LpAnimFill;
typedef enum { LP_ANIM_PHASE_BEFORE = 0, LP_ANIM_PHASE_ACTIVE, LP_ANIM_PHASE_AFTER } LpAnimPhase;
typedef enum { LP_ANIM_COMP_REPLACE = 0, LP_ANIM_COMP_ADD = 1, LP_ANIM_COMP_ACCUMULATE = 2 } LpAnimComposite;

typedef struct {
    float           duration_ms;
    float           delay_ms;
    float           iterations;   /* INFINITY for infinite */
    LpAnimDirection direction;
    LpAnimFill      fill;
} LpAnimTiming;

/* Computes the directed iteration progress (0..1, before easing) at elapsed_ms. Returns false when no
 * keyframe effect applies (before-phase without backwards fill, after-phase without forwards fill). */
bool lp_anim_progress(const LpAnimTiming *t, double elapsed_ms, float *out_progress, LpAnimPhase *out_phase);
/* Directed progress of the final frame used by forwards fill (CSS Animations 1 §4 / Web Animations). */
float lp_anim_final_progress(const LpAnimTiming *t);
/* Locates keyframe segment for progress p over sorted offsets; returns local t in [0,1]. */
bool lp_keyframe_locate(const float *offsets, size_t n, float p, size_t *lo, size_t *hi, float *local_t);

uint32_t lp_color_lerp(uint32_t a_argb, uint32_t b_argb, float t); /* premultiplied interpolation */
uint32_t lp_color_add(uint32_t base_argb, uint32_t delta_argb);    /* premultiplied additive composition */
float    lp_lerpf(float a, float b, float t);

/* ---- 9. data-lp-svg vector shapes -------------------------------------------------------------- */
typedef enum {
    LP_SVG_MOVE  = 1,
    LP_SVG_LINE  = 2,
    LP_SVG_CUBIC = 3,
    LP_SVG_CLOSE = 4
} LpSvgSegKind;

typedef struct {
    LpSvgSegKind kind;
    float x1, y1, x2, y2; /* cubic control points */
    float x, y;           /* end point (absolute) */
} LpSvgSeg;

typedef struct {
    LpSvgSeg *segs;
    size_t    count;
    size_t    cap;
} LpSvgPath;

void lp_svg_path_init(LpSvgPath *p);
void lp_svg_path_free(LpSvgPath *p);
/* Parses SVG path data. On a syntax error, keeps segments parsed before the error (SVG 2 §9.5.4
 * "render up to the error") and returns false. */
bool lp_svg_parse_path(const char *d, LpSvgPath *out);
/* "minx miny w h" (comma/space separated); false when malformed or w/h <= 0. */
bool lp_svg_parse_viewbox(const char *s, float vb[4]);
/* Uniform xMidYMid meet mapping of the viewBox into the content box. */
void lp_svg_meet_transform(const float vb[4], float box_x, float box_y, float box_w, float box_h,
                           float *out_scale, float *out_tx, float *out_ty);
/* Strict number parse (optional surrounding whitespace, optional "px"); false when not a number. */
bool lp_svg_parse_number(const char *s, float *out);
/* Parses SVG points="x1,y1 x2,y2 ..." into malloc'd interleaved [x0,y0,x1,y1,...]; false on odd/malformed tokens. */
bool lp_svg_parse_points(const char *s, float **out_xy, size_t *out_pair_count);
/* Parses SVG transform="..." list into 2D affine [a, b, c, d, e, f] (x' = a*x + c*y + e, y' = b*x + d*y + f). */
bool lp_svg_parse_transform(const char *s, float out_m[6]);
/* Parses url(#id) / url('#id') / url("#id") into out_id; returns false when not a local fragment url(). */
bool lp_svg_parse_url_id(const char *s, char *out_id, size_t cap);

/* ---- 10. Pointer drag tracker ------------------------------------------------------------------- */
#define LP_DRAG_THRESHOLD_PX 6.0f
typedef struct {
    bool     candidate;      /* pressed on a draggable payload node */
    bool     dragging;       /* moved past threshold */
    int64_t  source_id;
    uint32_t payload_id;
    float    start_x, start_y;
    float    cur_x, cur_y;
    float    grab_dx, grab_dy; /* pointer offset inside the source box at press time */
    int64_t  over_zone_node;   /* -1 if none */
    uint32_t over_zone_id;
} LpDragTracker;

void lp_drag_reset(LpDragTracker *d);
void lp_drag_begin(LpDragTracker *d, int64_t source_id, uint32_t payload_id, float x, float y,
                   float source_vx, float source_vy);
/* Returns true when the hovered drop zone changed (caller restyles [data-drag-over]). */
bool lp_drag_update(LpDragTracker *d, float x, float y, int64_t zone_node, uint32_t zone_id);
/* Returns true when a Named dragDropId=2 (payload, zone) must be dispatched. Resets the tracker. */
bool lp_drag_end(LpDragTracker *d, int64_t zone_node, uint32_t zone_id, uint32_t *out_payload, uint32_t *out_zone);

/* ---- 11. LakeportEffects WirePack (bijective ASCII-escaped field & header packing) ------------- */
typedef struct {
    char *key;
    char *val;
} LpWireHeader;

/* Escapes `\` -> `\\`, `|` -> `\p`, appends terminating `|`. Returns malloc'd NUL-terminated buffer. */
char *lp_wire_esc_seg_n(const char *s, size_t len, size_t *out_len);
char *lp_wire_esc_seg(const char *s);
/* Splits one `|`-terminated escaped segment from s[0..len). Returns false on missing `|` or invalid `\x`. */
bool  lp_wire_unesc_seg_n(const char *s, size_t len, char **out_seg, size_t *out_seg_len, size_t *out_consumed);
bool  lp_wire_unesc_seg(const char *s, char **out_seg, const char **out_rest);

/* Packs (a, b) into escSeg(a) ++ b (malloc'd NUL-terminated string). */
char *lp_wire_pack_pair_n(const char *a, size_t a_len, const char *b, size_t b_len, size_t *out_len);
char *lp_wire_pack_pair(const char *a, const char *b);
/* Unpacks a packPair-encoded string into malloc'd (*out_a, *out_b). */
bool  lp_wire_unpack_pair_n(const char *s, size_t len, char **out_a, size_t *out_a_len, char **out_b, size_t *out_b_len);
bool  lp_wire_unpack_pair(const char *s, char **out_a, char **out_b);

/* Encodes/decodes HTTP header pairs [(k, v), ...] <-> escSeg(k1) ++ escSeg(v1) ++ ... */
char *lp_wire_encode_headers(const LpWireHeader *hs, size_t count);
bool  lp_wire_decode_headers(const char *s, LpWireHeader **out_hs, size_t *out_count);
void  lp_wire_free_headers(LpWireHeader *hs, size_t count);

/* ---- 12. RFC 4648 Base64 codec ----------------------------------------------------------------- */
char *lp_base64_encode(const uint8_t *data, size_t len, size_t *out_len);
bool  lp_base64_decode(const char *b64, size_t b64_len, uint8_t **out_data, size_t *out_len);

/* ---- 13. Image EXIF Orientation & CSS object-fit geometry -------------------------------------- */
/* Parses EXIF TIFF IFD0 Orientation tag (0x0112, values 1..8) from JPEG APP1, WebP EXIF chunk, or
 * raw TIFF header. Returns 1 when absent or unrecognised. */
int  lp_img_parse_exif_orientation(const uint8_t *data, size_t len);
/* Computes CSS object-fit scale (sx, sy) and top-left offset (ox, oy) inside box (bx, by, bw, bh).
 * `fit` may be "cover", "contain", "fill", "none", or "scale-down" (when NULL/empty, uses `fill`
 * if `is_img_element` is true, or `cover` for legacy `data-lp-img` background boxes). */
void lp_img_object_fit(const char *fit, bool is_img_element,
                       float iw, float ih,
                       float bx, float by, float bw, float bh,
                       float *out_sx, float *out_sy, float *out_ox, float *out_oy);
/* Full CSS Images 3 object-fit + object-position geometry.
 * `css_fit`: 0=fill, 1=contain, 2=cover, 3=none, 4=scale-down.
 * When `css_fit_set` is false and `fit_attr` is non-empty, `fit_attr` takes precedence.
 * Position follows CSS <position>: offset = px + (box - rendered) * (pct / 100),
 * measured from the right/bottom edge when from_right/from_bottom is true. */
void lp_img_object_fit_pos(int css_fit, bool css_fit_set,
                           float pos_x_px, float pos_x_pct, bool pos_x_from_right,
                           float pos_y_px, float pos_y_pct, bool pos_y_from_bottom,
                           const char *fit_attr, bool is_img_element,
                           float iw, float ih,
                           float bx, float by, float bw, float bh,
                           float *out_sx, float *out_sy, float *out_ox, float *out_oy);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_NATIVE_PURE_H */

