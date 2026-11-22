/*
 * Lakeport Desktop (Windows) — Direct2D + DirectWrite painter & CSS animation/transition engine
 *
 * Painting parity with the Linux Cairo painter (linux/lakeport_linux_host.c §3): same box model
 * order (outer shadows -> background colour -> gradient -> inset shadows -> borders -> content ->
 * z-sorted host children), same per-corner radius clamping (CSS Backgrounds 3 §5.5), same gradient
 * stop resolution, same multi-ring box-shadow blur approximation (layered translucent fills, no
 * Gaussian), same unstyled control fallback paint, same input caret/error text, same transform
 * order (translate to centre + tx/ty, rotate, scale, translate back) and the same overflow clip
 * (padding box, inner radii) + scroll offset. Text is drawn with the exact IDWriteTextLayout the
 * DirectWrite measurer used (text_dwrite.h).
 *
 * Windows-only additions (documented divergences, none of which change the static render of a page
 * that does not use them):
 *   - `data-lp-svg` icons (svg_d2d.h).
 *   - Virtualized culling: a host child whose painted subtree bounds (own box + shadow extents +
 *     descendants, intersected with clipping ancestors) lie wholly outside the active clip rect or the
 *     viewport is skipped. Nodes under a non-translation transform are never culled.
 *   - Drag ghost: the dragged node is re-painted at the pointer at 0.72 opacity on top of the scene.
 *   - Motion consumes authoritative owning-frame Node.visual values. Clocks,
 *     transitions, FLIP and AT_REST/LIVE policy belong to the shared engine.
 */
#ifndef LAKEPORT_RENDER_D2D_H
#define LAKEPORT_RENDER_D2D_H

#include <d2d1.h>
#include <dwrite.h>
#include <stdbool.h>
#include <stdint.h>

#include "layout_win.h"
#include "../../lakeport-host/native/native_style_engine.h"

typedef struct {
    ID2D1Factory            *factory;
    ID2D1RenderTarget       *rt;
    LpTextMeasurer          *measurer;
    const LpViewMirror *mirror;
    const LpStyledDocument  *doc;
    /* Borrowed pinned frame; doc must be its immutable document. */
    const LpNativeFrame     *frame;
    const LpInteractionState *inter;
    LpViewport               vp;
    bool                     headless;
    bool                     show_caret;
    double                   now_ms;

    /* Drag ghost (ghost_id < 0 => none): viewport position of the ghost's border-box top-left */
    int64_t                  ghost_id;
    float                    ghost_x;
    float                    ghost_y;

    /* Stats of the last frame */
    uint32_t                 painted_nodes;
    uint32_t                 culled_subtrees;
    uint32_t                 svg_shapes;
    bool                     has_animated_images;

    /* Executable directory for resolving bundled assets/<rel> in data-lp-img (may be NULL) */
    const char              *exe_dir;

    /* Native input caret, selection range, and IME preedit state (zero-defaulted when inactive) */
    bool                     edit_active;
    int64_t                  edit_node_id;
    size_t                   edit_cursor;
    size_t                   edit_anchor;
    const char              *ime_preedit;
    int                      ime_preedit_cursor;

    /* Mounted native Win32 child EDIT node IDs: skip duplicate D2D text/placeholder/caret inside them
     * in interactive mode while keeping full DirectWrite text in headless WIC PNG renders. */
    const int64_t           *native_input_ids;
    size_t                   native_input_count;

    /* Optional partial invalidation rect (CSS px / DIPs) for virtualized subtree culling */
    bool                     has_dirty_rect;
    D2D1_RECT_F              dirty_rect;
} LpwPaintCtx;

/* Paints the full scene (canvas background, root, fixed layer, drag ghost) into ctx->rt between
 * BeginDraw/EndDraw owned by the caller. width/height are in CSS px (DIPs).
 * False reports invalid frame/document inputs or canvas preparation refusal before
 * clearing. True does not certify all later paint allocations; caller must still
 * check EndDraw. Full scene resource atomicity remains outside this seam. */
bool lpw_render_scene(LpwPaintCtx *ctx, float width, float height);

/* Font/text rendering parameters shared by headless + windowed targets (grayscale AA,
 * natural-symmetric outlines, like the Linux host's CAIRO_ANTIALIAS_GRAY + no metric hinting). */
void lpw_configure_text_rendering(ID2D1RenderTarget *rt, IDWriteFactory *dw);

/* Async/cached WIC image pipeline helpers (EXIF 1..8 + animated GIF/WebP + SHA-256 disk cache) */
void     lpw_img_register_wake_hwnd(void *hwnd, uint32_t msg);
void     lpw_img_unregister_wake_hwnd(void *hwnd);
bool     lpw_img_wait_all(uint32_t timeout_ms);
void     lpw_img_cache_clear(void);
uint32_t lpw_decode_image_bytes(const uint8_t *bytes, size_t len,
                                uint32_t *out_w, uint32_t *out_h,
                                uint8_t **out_frame0_bgra,
                                uint32_t *out_total_duration_ms);
bool     lpw_sample_cached_img(const char *exe_dir, const char *raw_src, bool async_http,
                               double now_ms, uint32_t *out_w, uint32_t *out_h,
                               uint32_t *out_top_left_bgra, uint32_t *out_frame_count);

#endif /* LAKEPORT_RENDER_D2D_H */
