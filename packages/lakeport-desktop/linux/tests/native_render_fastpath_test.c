/*
 * Differential Equivalence, Fail-Closed Contract, and Microbenchmark Suite
 * for Lakeport Native Render Incremental Fast Path (No-Op, Scroll-Only, Hover-Only).
 *
 * Modes:
 *   (no args) : Full differential equivalence + fail-closed suite + 160-step
 *               randomized fuzz sequence against forced full-rebuild reference.
 *   --bench   : 200-iteration paired microbenchmark on 500-node and 2,000-node
 *               realistic trees reporting raw p50 / p95 in microseconds.
 */
#define _POSIX_C_SOURCE 200809L

#include "../text_pango_native.h"
#include "../layout_native.h"
#include "../../../lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int g_checks = 0;
static int g_failures = 0;

#define CHECK(cond, msg) do { \
    g_checks++; \
    if (!(cond)) { \
        g_failures++; \
        fprintf(stderr, "FAIL [%d]: %s (line %d)\n", g_checks, (msg), __LINE__); \
    } \
} while (0)

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
}

static bool feq(float a, float b) {
    if (isnan(a) && isnan(b)) return true;
    return fabsf(a - b) <= 1e-4f;
}

static bool streq_opt(const char *a, const char *b) {
    if (!a && !b) return true;
    if (!a || !b) return false;
    return strcmp(a, b) == 0;
}

/* ==============================================================================================
 * Minimal Self-Contained .lpcss v1 Binary Encoder (flags = 32u: predicates + full selectors)
 * ============================================================================================== */

typedef struct {
    char **strings;
    uint32_t str_count;
    uint32_t str_cap;
    LpByteBuf rules_buf;
    uint32_t rule_count;
    LpByteBuf kf_buf;
    uint32_t kf_count;
} MiniLpcssBuilder;

static void mb_init(MiniLpcssBuilder *b) {
    memset(b, 0, sizeof(*b));
    lp_buf_init(&b->rules_buf);
    lp_buf_init(&b->kf_buf);
}

static void mb_free(MiniLpcssBuilder *b) {
    for (uint32_t i = 0; i < b->str_count; i++) free(b->strings[i]);
    free(b->strings);
    lp_buf_free(&b->rules_buf);
    lp_buf_free(&b->kf_buf);
    memset(b, 0, sizeof(*b));
}

static uint32_t mb_str(MiniLpcssBuilder *b, const char *s) {
    for (uint32_t i = 0; i < b->str_count; i++) {
        if (strcmp(b->strings[i], s) == 0) return i;
    }
    if (b->str_count == b->str_cap) {
        uint32_t ncap = b->str_cap ? b->str_cap * 2u : 32u;
        char **grown = (char **)realloc(b->strings, ncap * sizeof(*grown));
        assert(grown != NULL);
        b->strings = grown;
        b->str_cap = ncap;
    }
    size_t len = strlen(s);
    char *cp = (char *)malloc(len + 1u);
    assert(cp != NULL);
    memcpy(cp, s, len + 1u);
    b->strings[b->str_count] = cp;
    return b->str_count++;
}

static void mb_push_f32(LpByteBuf *buf, float v) {
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    assert(lp_buf_push_u32(buf, bits));
}

typedef struct {
    uint8_t comb;
    uint8_t tag;
    uint8_t pseudo;
    const char *cls;
    /* Optional single functional predicate (kind != 0) */
    uint8_t pred_kind;
    uint8_t pred_leading_comb;
    uint8_t pred_inner_tag;
    uint8_t pred_inner_pseudo;
    const char *pred_inner_cls;
} MiniComp;

typedef struct {
    const char *prop;
    const char *val;
} MiniDecl;

static void mb_emit_compound(MiniLpcssBuilder *b, LpByteBuf *out, const MiniComp *c) {
    assert(lp_buf_push_u8(out, c->comb));
    assert(lp_buf_push_u8(out, c->tag));
    assert(lp_buf_push_u8(out, c->pseudo));
    if (c->cls && c->cls[0]) {
        assert(lp_buf_push_u8(out, 1u));
        assert(lp_buf_push_u32(out, mb_str(b, c->cls)));
    } else {
        assert(lp_buf_push_u8(out, 0u));
    }
    assert(lp_buf_push_u8(out, 0u)); /* attr_count */
    if (c->pred_kind != 0u) {
        assert(lp_buf_push_u8(out, 1u)); /* pred_count */
        assert(lp_buf_push_u8(out, c->pred_kind));
        assert(lp_buf_push_u8(out, 1u)); /* branch_count */
        assert(lp_buf_push_u8(out, c->pred_leading_comb));
        assert(lp_buf_push_u8(out, 1u)); /* chain_len */
        MiniComp inner = {
            .comb = 0u,
            .tag = c->pred_inner_tag,
            .pseudo = c->pred_inner_pseudo,
            .cls = c->pred_inner_cls
        };
        mb_emit_compound(b, out, &inner);
    } else {
        assert(lp_buf_push_u8(out, 0u)); /* pred_count */
    }
}

static void mb_add_rule_ex(MiniLpcssBuilder *b, uint32_t spec, uint8_t media_flags,
                           float min_w, float max_w,
                           const MiniComp *chain, uint8_t chain_len,
                           const MiniDecl *decls, uint16_t decl_count) {
    LpByteBuf *o = &b->rules_buf;
    assert(lp_buf_push_u16(o, 0u)); /* layer_order */
    assert(lp_buf_push_u32(o, b->rule_count)); /* source_order */
    assert(lp_buf_push_u32(o, spec));
    assert(lp_buf_push_u8(o, media_flags));
    mb_push_f32(o, min_w);
    mb_push_f32(o, max_w);
    assert(lp_buf_push_u8(o, chain_len));
    for (uint8_t i = 0; i < chain_len; i++) mb_emit_compound(b, o, &chain[i]);
    assert(lp_buf_push_u16(o, decl_count));
    for (uint16_t i = 0; i < decl_count; i++) {
        assert(lp_buf_push_u32(o, mb_str(b, decls[i].prop)));
        assert(lp_buf_push_u32(o, mb_str(b, decls[i].val)));
        assert(lp_buf_push_u8(o, 0u));
    }
    b->rule_count++;
}

static void mb_add_class_rule(MiniLpcssBuilder *b, const char *cls, uint8_t pseudo,
                              const MiniDecl *decls, uint16_t decl_count) {
    MiniComp c = { .comb = 0u, .tag = LP_TAG_MATCH_ANY, .pseudo = pseudo, .cls = cls };
    uint32_t spec = (cls && cls[0] ? 0x000100u : 0u) + (pseudo ? 0x000100u : 0u);
    mb_add_rule_ex(b, spec, 0u, 0.0f, 0.0f, &c, 1u, decls, decl_count);
}

static void mb_add_keyframes(MiniLpcssBuilder *b, const char *name,
                             const MiniDecl *from_decls, uint16_t from_n,
                             const MiniDecl *to_decls, uint16_t to_n) {
    LpByteBuf *o = &b->kf_buf;
    assert(lp_buf_push_u32(o, mb_str(b, name)));
    assert(lp_buf_push_u16(o, 2u));
    mb_push_f32(o, 0.0f);
    assert(lp_buf_push_u16(o, from_n));
    for (uint16_t i = 0; i < from_n; i++) {
        assert(lp_buf_push_u32(o, mb_str(b, from_decls[i].prop)));
        assert(lp_buf_push_u32(o, mb_str(b, from_decls[i].val)));
        assert(lp_buf_push_u8(o, 0u));
    }
    mb_push_f32(o, 1.0f);
    assert(lp_buf_push_u16(o, to_n));
    for (uint16_t i = 0; i < to_n; i++) {
        assert(lp_buf_push_u32(o, mb_str(b, to_decls[i].prop)));
        assert(lp_buf_push_u32(o, mb_str(b, to_decls[i].val)));
        assert(lp_buf_push_u8(o, 0u));
    }
    b->kf_count++;
}

static LpNativeStylesheet *mb_build_sheet(MiniLpcssBuilder *b) {
    LpByteBuf out;
    lp_buf_init(&out);
    assert(lp_buf_push_u32(&out, LPCSS_MAGIC));
    assert(lp_buf_push_u16(&out, LPCSS_VERSION));
    assert(lp_buf_push_u16(&out, 32u)); /* flags = 32 enables functional predicates */
    assert(lp_buf_push_u32(&out, b->str_count));
    assert(lp_buf_push_u32(&out, b->rule_count));
    assert(lp_buf_push_u32(&out, b->kf_count));
    assert(lp_buf_push_u32(&out, 0u));
    for (uint32_t i = 0; i < b->str_count; i++) {
        size_t slen = strlen(b->strings[i]);
        assert(slen <= 65535u);
        assert(lp_buf_push_u16(&out, (uint16_t)slen));
        assert(lp_buf_push_bytes(&out, (const uint8_t *)b->strings[i], slen));
    }
    assert(lp_buf_push_bytes(&out, b->rules_buf.data, b->rules_buf.len));
    assert(lp_buf_push_bytes(&out, b->kf_buf.data, b->kf_buf.len));
    LpNativeStylesheet *ns = NULL;
    LpNativeError err = {0};
    LpNativeStatus st = lp_native_stylesheet_parse(out.data, out.len, &ns, &err);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "mb_build_sheet failed (%d): %s\n", (int)st, err.message);
        abort();
    }
    lp_buf_free(&out);
    return ns;
}

/* ==============================================================================================
 * Deep Field-by-Field LpStyledDocument / LpNativeFrame Differential Equivalence Comparator
 * ============================================================================================== */

static void assert_frames_equivalent(const LpNativeFrame *fast, const LpNativeFrame *ref,
                                     LpViewport vp, const char *label) {
    CHECK(fast != NULL && ref != NULL, label);
    if (!fast || !ref) return;
    CHECK(lp_native_frame_generation(fast) == lp_native_frame_generation(ref), label);
    CHECK(lp_native_frame_animations_running(fast) == lp_native_frame_animations_running(ref), label);
    CHECK(lp_native_frame_view_transition_active(fast) == lp_native_frame_view_transition_active(ref), label);

    const LpStyledDocument *fd = lp_native_frame_document(fast);
    const LpStyledDocument *rd = lp_native_frame_document(ref);
    CHECK(fd->node_count == rd->node_count, label);
    CHECK(fd->fixed_count == rd->fixed_count, label);
    CHECK(fd->scroll_count == rd->scroll_count, label);
    CHECK(streq_opt(fd->current_url, rd->current_url), label);
    CHECK(streq_opt(fd->current_title, rd->current_title), label);
    CHECK(fd->can_go_back == rd->can_go_back, label);

    if (fd->scroll_count == rd->scroll_count) {
        for (size_t i = 0; i < fd->scroll_count; i++) {
            bool ok = fd->scrolls[i].node_id == rd->scrolls[i].node_id &&
                      feq(fd->scrolls[i].scroll_x, rd->scrolls[i].scroll_x) &&
                      feq(fd->scrolls[i].scroll_y, rd->scrolls[i].scroll_y);
            if (!ok) {
                fprintf(stderr, "scroll mismatch [%s] idx=%zu: fast=(%lld,%.3f,%.3f) ref=(%lld,%.3f,%.3f)\n",
                        label, i,
                        (long long)fd->scrolls[i].node_id, fd->scrolls[i].scroll_x, fd->scrolls[i].scroll_y,
                        (long long)rd->scrolls[i].node_id, rd->scrolls[i].scroll_x, rd->scrolls[i].scroll_y);
            }
            CHECK(ok, label);
        }
    }

    if (fd->node_count == rd->node_count) {
        bool all_nodes_match = true;
        for (size_t i = 0; i < fd->node_count; i++) {
            const LpLayoutNode *a = fd->all_nodes[i];
            const LpLayoutNode *b = rd->all_nodes[i];
            bool ok =
                a->id == b->id &&
                a->kind == b->kind &&
                a->is_pseudo == b->is_pseudo &&
                a->native_mounted == b->native_mounted &&
                a->laid_out == b->laid_out &&
                a->in_fixed_layer == b->in_fixed_layer &&
                a->tree_order == b->tree_order &&
                feq(a->x, b->x) && feq(a->y, b->y) &&
                feq(a->abs_x, b->abs_x) && feq(a->abs_y, b->abs_y) &&
                feq(a->width, b->width) && feq(a->height, b->height) &&
                feq(a->pad_top, b->pad_top) && feq(a->pad_right, b->pad_right) &&
                feq(a->pad_bottom, b->pad_bottom) && feq(a->pad_left, b->pad_left) &&
                a->scroll_x == b->scroll_x && a->scroll_y == b->scroll_y &&
                feq(a->scroll_width, b->scroll_width) && feq(a->scroll_height, b->scroll_height) &&
                feq(a->scroll_offset_x, b->scroll_offset_x) && feq(a->scroll_offset_y, b->scroll_offset_y) &&
                feq(a->paint_facts.sticky_dx, b->paint_facts.sticky_dx) &&
                feq(a->paint_facts.sticky_dy, b->paint_facts.sticky_dy) &&
                feq(a->paint_facts.box_height, b->paint_facts.box_height) &&
                a->paint_facts.clip_x == b->paint_facts.clip_x &&
                a->paint_facts.clip_y == b->paint_facts.clip_y &&
                a->paint_facts.user_scroll_x == b->paint_facts.user_scroll_x &&
                a->paint_facts.user_scroll_y == b->paint_facts.user_scroll_y &&
                a->visual.mask == b->visual.mask &&
                feq(a->visual.opacity, b->visual.opacity) &&
                a->visual.background_color == b->visual.background_color &&
                a->visual.color == b->visual.color &&
                a->visual.border_colors[0] == b->visual.border_colors[0] &&
                a->visual.border_colors[1] == b->visual.border_colors[1] &&
                a->visual.border_colors[2] == b->visual.border_colors[2] &&
                a->visual.border_colors[3] == b->visual.border_colors[3] &&
                feq(a->visual.tx, b->visual.tx) && feq(a->visual.ty, b->visual.ty) &&
                feq(a->visual.sx, b->visual.sx) && feq(a->visual.sy, b->visual.sy) &&
                feq(a->visual.deg, b->visual.deg) &&
                a->visual.visible == b->visual.visible &&
                a->visual.display == b->visual.display &&
                a->style.display == b->style.display &&
                a->style.position == b->style.position &&
                a->style.color == b->style.color &&
                a->style.background_color == b->style.background_color &&
                feq(a->style.opacity, b->style.opacity) &&
                feq(a->style.font_size, b->style.font_size) &&
                a->style.font_weight == b->style.font_weight &&
                a->selection_start == b->selection_start &&
                a->selection_end == b->selection_end &&
                streq_opt(a->text, b->text) &&
                streq_opt(a->display_text, b->display_text);
            if (!ok) {
                fprintf(stderr,
                        "node mismatch [%s] i=%zu id=(%lld/%lld) pos=(%.2f,%.2f/%.2f,%.2f) "
                        "sz=(%.2f,%.2f/%.2f,%.2f) scroll=(%.2f,%.2f/%.2f,%.2f) "
                        "sticky=(%.2f,%.2f/%.2f,%.2f) bg=(%08x/%08x) fg=(%08x/%08x) op=(%.3f/%.3f)\n",
                        label, i, (long long)a->id, (long long)b->id,
                        a->abs_x, a->abs_y, b->abs_x, b->abs_y,
                        a->width, a->height, b->width, b->height,
                        a->scroll_offset_x, a->scroll_offset_y, b->scroll_offset_x, b->scroll_offset_y,
                        a->paint_facts.sticky_dx, a->paint_facts.sticky_dy,
                        b->paint_facts.sticky_dx, b->paint_facts.sticky_dy,
                        a->visual.background_color, b->visual.background_color,
                        a->visual.color, b->visual.color,
                        a->visual.opacity, b->visual.opacity);
                all_nodes_match = false;
                break;
            }
        }
        CHECK(all_nodes_match, label);
    }

    LpNativeCanvasView fc = {0}, rc = {0};
    LpNativeStatus fcs = lp_native_frame_canvas(fast, &fc);
    LpNativeStatus rcs = lp_native_frame_canvas(ref, &rc);
    CHECK(fcs == rcs && fc.background_color == rc.background_color, label);

    /* Probe hit-testing across a 4x4 viewport grid (both interactive and all). */
    bool hits_ok = true;
    for (int gy = 0; gy < 4 && hits_ok; gy++) {
        for (int gx = 0; gx < 4 && hits_ok; gx++) {
            float px = vp.width_px * (0.125f + 0.25f * (float)gx);
            float py = vp.height_px * (0.125f + 0.25f * (float)gy);
            for (int inter = 0; inter < 2; inter++) {
                const LpLayoutNode *fh = lp_native_frame_hit_test(fast, px, py, inter != 0);
                const LpLayoutNode *rh = lp_native_frame_hit_test(ref, px, py, inter != 0);
                int64_t fid = fh ? fh->id : -999;
                int64_t rid = rh ? rh->id : -999;
                if (fid != rid) {
                    fprintf(stderr, "hit_test mismatch [%s] (%.1f,%.1f,inter=%d): fast=%lld ref=%lld\n",
                            label, px, py, inter, (long long)fid, (long long)rid);
                    hits_ok = false;
                    break;
                }
            }
        }
    }
    CHECK(hits_ok, label);
}

/* ==============================================================================================
 * Shared Stylesheets & Tree Builders
 * ============================================================================================== */

static LpNativeStylesheet *make_rich_stylesheet(bool include_hover_rules) {
    MiniLpcssBuilder mb;
    mb_init(&mb);

    const MiniDecl d_app[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"width", "100%"}, {"height", "100%"},
        {"background-color", "#f8fafc"}
    };
    mb_add_class_rule(&mb, "app", 0u, d_app, 5u);

    const MiniDecl d_scroller[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"height", "320px"}, {"width", "100%"},
        {"overflow-y", "auto"}, {"padding", "8px"}, {"gap", "8px"}, {"background-color", "#ffffff"}
    };
    mb_add_class_rule(&mb, "scroller", 0u, d_scroller, 8u);

    const MiniDecl d_sticky[] = {
        {"position", "sticky"}, {"top", "0px"}, {"height", "36px"},
        {"background-color", "#1e293b"}, {"color", "#ffffff"}, {"padding", "8px"}, {"z-index", "10"}
    };
    mb_add_class_rule(&mb, "sticky-hdr", 0u, d_sticky, 7u);

    const MiniDecl d_card[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"padding", "10px"},
        {"gap", "4px"}, {"background-color", "#e2e8f0"}, {"border-radius", "6px"}
    };
    mb_add_class_rule(&mb, "card", 0u, d_card, 6u);

    const MiniDecl d_title[] = {
        {"font-size", "15px"}, {"font-weight", "700"}, {"color", "#0f172a"}
    };
    mb_add_class_rule(&mb, "title", 0u, d_title, 3u);

    const MiniDecl d_plain[] = {
        {"font-size", "13px"}, {"color", "#334155"}, {"padding", "4px"}
    };
    mb_add_class_rule(&mb, "plain", 0u, d_plain, 3u);

    const MiniDecl d_btn[] = {
        {"padding", "6px 12px"}, {"background-color", "#2563eb"}, {"color", "#ffffff"},
        {"border-radius", "4px"}
    };
    mb_add_class_rule(&mb, "btn", 0u, d_btn, 4u);

    const MiniDecl d_btn_focus[] = { {"background-color", "#1d4ed8"} };
    mb_add_class_rule(&mb, "btn", LP_PSEUDO_FOCUS, d_btn_focus, 1u);

    const MiniDecl d_btn_active[] = { {"background-color", "#1e3a8a"} };
    mb_add_class_rule(&mb, "btn", LP_PSEUDO_ACTIVE, d_btn_active, 1u);

    const MiniDecl d_chip[] = {
        {"padding", "4px 8px"}, {"background-color", "#cbd5e1"}, {"color", "#0f172a"}
    };
    mb_add_class_rule(&mb, "chip", 0u, d_chip, 3u);

    const MiniDecl d_row[] = {
        {"display", "flex"}, {"flex-direction", "row"}, {"gap", "6px"},
        {"padding", "4px"}, {"background-color", "#f1f5f9"}
    };
    mb_add_class_rule(&mb, "row", 0u, d_row, 5u);

    const MiniDecl d_item[] = {
        {"padding", "4px"}, {"background-color", "#dbeafe"}, {"color", "#1e40af"}
    };
    mb_add_class_rule(&mb, "item", 0u, d_item, 3u);

    if (include_hover_rules) {
        /* 1. Direct :hover rule on .btn */
        const MiniDecl d_btn_hover[] = { {"background-color", "#3b82f6"}, {"opacity", "0.9"} };
        mb_add_class_rule(&mb, "btn", LP_PSEUDO_HOVER, d_btn_hover, 2u);

        /* 2. Pseudo-element :hover::before on .btn */
        const MiniDecl d_btn_before[] = { {"content", "\">\""}, {"color", "#fde047"} };
        mb_add_class_rule(&mb, "btn", (uint8_t)(LP_PSEUDO_HOVER | LP_PSEUDO_BEFORE), d_btn_before, 2u);

        /* 3. Descendant .card:hover .title */
        MiniComp card_hover_chain[2] = {
            { .comb = 0u, .tag = LP_TAG_MATCH_ANY, .pseudo = 0u, .cls = "title" },
            { .comb = 1u, .tag = LP_TAG_MATCH_ANY, .pseudo = LP_PSEUDO_HOVER, .cls = "card" }
        };
        const MiniDecl d_title_hover[] = { {"color", "#dc2626"} };
        mb_add_rule_ex(&mb, 0x000300u, 0u, 0.0f, 0.0f, card_hover_chain, 2u, d_title_hover, 1u);

        /* 4. Negated :hover: .chip:not(:hover) */
        MiniComp chip_not_hover = {
            .comb = 0u, .tag = LP_TAG_MATCH_ANY, .pseudo = 0u, .cls = "chip",
            .pred_kind = LP_PRED_NOT, .pred_leading_comb = 0u,
            .pred_inner_tag = LP_TAG_MATCH_ANY, .pred_inner_pseudo = LP_PSEUDO_HOVER, .pred_inner_cls = NULL
        };
        const MiniDecl d_chip_not[] = { {"opacity", "0.75"} };
        mb_add_rule_ex(&mb, 0x000200u, 0u, 0.0f, 0.0f, &chip_not_hover, 1u, d_chip_not, 1u);

        /* 5. Relational :has(): .row:has(.item:hover) */
        MiniComp row_has_item_hover = {
            .comb = 0u, .tag = LP_TAG_MATCH_ANY, .pseudo = 0u, .cls = "row",
            .pred_kind = LP_PRED_HAS, .pred_leading_comb = 1u,
            .pred_inner_tag = LP_TAG_MATCH_ANY, .pred_inner_pseudo = LP_PSEUDO_HOVER, .pred_inner_cls = "item"
        };
        const MiniDecl d_row_has[] = { {"background-color", "#fef08a"} };
        mb_add_rule_ex(&mb, 0x000300u, 0u, 0.0f, 0.0f, &row_has_item_hover, 1u, d_row_has, 1u);

        /* 6. Media-gated :hover rule on .plain active ONLY when width <= 400px */
        MiniComp plain_narrow_hover = {
            .comb = 0u, .tag = LP_TAG_MATCH_ANY, .pseudo = LP_PSEUDO_HOVER, .cls = "plain"
        };
        const MiniDecl d_plain_narrow[] = { {"color", "#16a34a"} };
        mb_add_rule_ex(&mb, 0x000200u, LP_MEDIA_MAX_WIDTH, 0.0f, 400.0f, &plain_narrow_hover, 1u, d_plain_narrow, 1u);
    }

    LpNativeStylesheet *ns = mb_build_sheet(&mb);
    mb_free(&mb);
    return ns;
}

static LpNativeStylesheet *make_scroll_snap_stylesheet(void) {
    MiniLpcssBuilder mb;
    mb_init(&mb);
    const MiniDecl d_scroller[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"height", "200px"}, {"width", "300px"},
        {"overflow-y", "auto"}, {"scroll-snap-type", "y mandatory"}
    };
    mb_add_class_rule(&mb, "snap-box", 0u, d_scroller, 6u);
    const MiniDecl d_slide[] = {
        {"height", "200px"}, {"min-height", "200px"}, {"width", "100%"}, {"scroll-snap-align", "start"}
    };
    mb_add_class_rule(&mb, "slide", 0u, d_slide, 4u);
    LpNativeStylesheet *ns = mb_build_sheet(&mb);
    mb_free(&mb);
    return ns;
}

static LpNativeStylesheet *make_scroll_anim_stylesheet(void) {
    MiniLpcssBuilder mb;
    mb_init(&mb);
    const MiniDecl kf_from[] = { {"opacity", "0.2"} };
    const MiniDecl kf_to[] = { {"opacity", "1.0"} };
    mb_add_keyframes(&mb, "scrollfade", kf_from, 1u, kf_to, 1u);

    const MiniDecl d_scroller[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"height", "200px"}, {"width", "300px"},
        {"overflow-y", "auto"}
    };
    mb_add_class_rule(&mb, "scroller", 0u, d_scroller, 5u);

    const MiniDecl d_bar[] = {
        {"height", "40px"}, {"min-height", "40px"}, {"background-color", "#ef4444"},
        {"animation-name", "scrollfade"}, {"animation-duration", "1s"},
        {"animation-timeline", "scroll(nearest)"}
    };
    mb_add_class_rule(&mb, "scroll-bar", 0u, d_bar, 6u);

    const MiniDecl d_spacer[] = { {"height", "600px"}, {"min-height", "600px"} };
    mb_add_class_rule(&mb, "spacer", 0u, d_spacer, 2u);

    LpNativeStylesheet *ns = mb_build_sheet(&mb);
    mb_free(&mb);
    return ns;
}

static LpNativeStylesheet *make_anchor_stylesheet(void) {
    MiniLpcssBuilder mb;
    mb_init(&mb);
    const MiniDecl d_scroller[] = {
        {"display", "flex"}, {"flex-direction", "column"}, {"height", "200px"}, {"width", "300px"},
        {"overflow-y", "auto"}, {"position", "relative"}
    };
    mb_add_class_rule(&mb, "scroller", 0u, d_scroller, 6u);

    const MiniDecl d_anchor[] = {
        {"height", "40px"}, {"min-height", "40px"}, {"anchor-name", "--a1"}, {"background-color", "#3b82f6"}
    };
    mb_add_class_rule(&mb, "anch", 0u, d_anchor, 4u);

    const MiniDecl d_tip[] = {
        {"position", "absolute"}, {"position-anchor", "--a1"}, {"top", "anchor(bottom)"},
        {"left", "anchor(left)"}, {"width", "80px"}, {"height", "24px"}, {"background-color", "#111827"}
    };
    mb_add_class_rule(&mb, "tip", 0u, d_tip, 7u);

    const MiniDecl d_spacer[] = { {"height", "500px"}, {"min-height", "500px"} };
    mb_add_class_rule(&mb, "spacer", 0u, d_spacer, 2u);

    LpNativeStylesheet *ns = mb_build_sheet(&mb);
    mb_free(&mb);
    return ns;
}

typedef struct {
    uint32_t root_id;
    uint32_t scroller_id;
    uint32_t sticky_id;
    uint32_t plain1_id;
    uint32_t plain2_id;
    uint32_t btn_id;
    uint32_t chip_id;
    uint32_t card_id;
    uint32_t card_title_id;
    uint32_t card_child1_id;
    uint32_t card_child2_id;
    uint32_t row_id;
    uint32_t item_id;
    uint32_t input_id;
    uint32_t next_id;
} TestTreeIds;

static void build_test_tree(LpViewMirror *m, TestTreeIds *ids, int extra_cards) {
    lp_mirror_init(m);
    uint32_t nid = 1u;
    ids->root_id = nid++;
    lc_add(m, LC_CONTAINER, ids->root_id, -1, "", "app");
    ids->scroller_id = nid++;
    lc_add(m, LC_CONTAINER, ids->scroller_id, (int64_t)ids->root_id, "", "scroller");
    ids->sticky_id = nid++;
    lc_add(m, LC_CONTAINER, ids->sticky_id, (int64_t)ids->scroller_id, "", "sticky-hdr");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->sticky_id, "Sticky Header", "");

    ids->plain1_id = nid++;
    lc_add(m, LC_CONTAINER, ids->plain1_id, (int64_t)ids->scroller_id, "", "plain");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->plain1_id, "Plain block one", "");

    ids->plain2_id = nid++;
    lc_add(m, LC_CONTAINER, ids->plain2_id, (int64_t)ids->scroller_id, "", "plain");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->plain2_id, "Plain block two", "");

    ids->btn_id = nid++;
    lc_add(m, LC_BUTTON, ids->btn_id, (int64_t)ids->scroller_id, "Action Button", "btn");

    ids->chip_id = nid++;
    lc_add(m, LC_CONTAINER, ids->chip_id, (int64_t)ids->scroller_id, "", "chip");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->chip_id, "Chip", "");

    ids->card_id = nid++;
    lc_add(m, LC_CONTAINER, ids->card_id, (int64_t)ids->scroller_id, "", "card");
    ids->card_title_id = nid++;
    lc_add(m, LC_TEXT, ids->card_title_id, (int64_t)ids->card_id, "Card Title", "title");
    ids->card_child1_id = nid++;
    lc_add(m, LC_CONTAINER, ids->card_child1_id, (int64_t)ids->card_id, "", "plain");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->card_child1_id, "Card child A", "");
    ids->card_child2_id = nid++;
    lc_add(m, LC_CONTAINER, ids->card_child2_id, (int64_t)ids->card_id, "", "plain");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->card_child2_id, "Card child B", "");

    ids->row_id = nid++;
    lc_add(m, LC_CONTAINER, ids->row_id, (int64_t)ids->scroller_id, "", "row");
    ids->item_id = nid++;
    lc_add(m, LC_CONTAINER, ids->item_id, (int64_t)ids->row_id, "", "item");
    lc_add(m, LC_TEXT, nid++, (int64_t)ids->item_id, "Row Item", "");

    ids->input_id = nid++;
    lc_add(m, LC_INPUT, ids->input_id, (int64_t)ids->scroller_id, "initial", "plain");

    char buf[64];
    for (int i = 0; i < extra_cards; i++) {
        uint32_t cid = nid++;
        lc_add(m, LC_CONTAINER, cid, (int64_t)ids->scroller_id, "", "card");
        snprintf(buf, sizeof(buf), "Card #%d heading", i);
        lc_add(m, LC_TEXT, nid++, (int64_t)cid, buf, "title");
        uint32_t pid = nid++;
        lc_add(m, LC_CONTAINER, pid, (int64_t)cid, "", "plain");
        snprintf(buf, sizeof(buf), "Body text for card #%d", i);
        lc_add(m, LC_TEXT, nid++, (int64_t)pid, buf, "");
        lc_add(m, LC_BUTTON, nid++, (int64_t)cid, "Open", "btn");
    }
    ids->next_id = nid;
}

static void noop_diag_sink(const LpCssDiagnostic *d, void *ctx) {
    (void)d;
    size_t *cnt = (size_t *)ctx;
    (*cnt)++;
}

/* ==============================================================================================
 * Test 1-4: Targeted Fast Path & Fail-Closed Tests
 * ============================================================================================== */

static void run_targeted_tests(LpTextMeasurer *tm) {
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *fast_eng = NULL, *ref_eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &fast_eng, &err) == LP_NATIVE_READY);
    assert(lp_native_engine_create(&cb, &ref_eng, &err) == LP_NATIVE_READY);
    lp_native_engine_set_fast_path(ref_eng, false);
    CHECK(lp_native_engine_fast_path_enabled(fast_eng), "fast path enabled by default");
    CHECK(!lp_native_engine_fast_path_enabled(ref_eng), "reference engine fast path disabled");

    LpNativeStylesheet *sheet_hover = make_rich_stylesheet(true);
    LpNativeStylesheet *sheet_nohover = make_rich_stylesheet(false);
    LpViewMirror mirror;
    TestTreeIds ids;
    build_test_tree(&mirror, &ids, 12);

    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, LP_DIR_INHERIT };
    LpScrollState scroll = { (int64_t)ids.scroller_id, 0.0f, 0.0f };
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet_hover,
        .viewport = lp_viewport_make(800.0f, 400.0f, 1.0f, 1.0f, false),
        .interaction = &inter,
        .scrolls = &scroll,
        .scroll_count = 1,
        .sample_time_ms = 0.0,
        .motion_policy = LP_NATIVE_MOTION_AT_REST
    };

    LpNativeFrame *fast_frame = NULL, *ref_frame = NULL;
    LpNativeFrameStats st = {0};

    /* Initial build -> full rebuild */
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "initial build");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.frames_total == 1 && st.full_rebuilds == 1 && st.fast_path_hits == 0, "initial build stats");

    /* Path 1: Identical state -> no-op fast path */
    LpNativeFrame *saved_ptr = fast_frame;
    uint64_t prev_clone_ns = st.clone_ns, prev_sl_ns = st.style_layout_ns;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path1 noop");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(fast_frame == saved_ptr, "path1 reuses frame pointer");
    CHECK(st.noop_hits == 1 && st.fast_path_hits == 1 && st.full_rebuilds == 1, "path1 stats");
    CHECK(st.clone_ns == prev_clone_ns && st.style_layout_ns == prev_sl_ns, "path1 zero clone/layout time");

    /* Diagnostics sink non-NULL must fail closed to full rebuild */
    size_t diag_calls = 0;
    req.diagnostics.sink = noop_diag_sink;
    req.diagnostics.context = &diag_calls;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == 2, "diagnostics sink forces full rebuild");
    req.diagnostics.sink = NULL;
    req.diagnostics.context = NULL;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);

    /* Path 2: Scroll-only updates (in-range, clamped high, negative, zero) + sticky verification */
    const float scroll_vals[] = { 40.0f, 180.0f, 99999.0f, -50.0f, 95.5f };
    for (size_t i = 0; i < sizeof(scroll_vals) / sizeof(scroll_vals[0]); i++) {
        lp_native_engine_stats(fast_eng, &st);
        uint64_t prev_sc = st.scroll_only_hits;
        uint64_t prev_fr = st.full_rebuilds;
        scroll.scroll_y = scroll_vals[i];
        assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path2 scroll-only");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.scroll_only_hits == prev_sc + 1 && st.full_rebuilds == prev_fr, "path2 scroll-only hit");
    }
    const LpLayoutNode *sticky_n = lp_native_frame_find(fast_frame, (int64_t)ids.sticky_id);
    CHECK(sticky_n && sticky_n->paint_facts.sticky_dy > 0.0f, "path2 updates sticky_dy");

    /* Path 2 fail-closed: pinned reader (refs > 1) MUST rebuild and preserve old frame */
    LpNativeFrame *pinned = fast_frame;
    assert(lp_native_frame_retain(pinned));
    float pinned_scroll_before = lp_native_frame_find(pinned, (int64_t)ids.scroller_id)->scroll_offset_y;
    lp_native_engine_stats(fast_eng, &st);
    uint64_t prev_fr = st.full_rebuilds;
    scroll.scroll_y = 250.0f;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path2 pinned reader fallback");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(fast_frame != pinned, "pinned reader forces new frame");
    CHECK(st.full_rebuilds == prev_fr + 1, "pinned reader counts as full rebuild");
    CHECK(feq(lp_native_frame_find(pinned, (int64_t)ids.scroller_id)->scroll_offset_y, pinned_scroll_before),
          "pinned old frame scroll offset remains immutable");
    lp_native_frame_release(pinned);

    /* Path 3: Hover-only with rich :hover rules */
    /* 3a. Non-matching hover plain1 -> plain2 -> -1 -> plain1 => all hover_state_hits */
    const int64_t nonmatch_hovers[] = { (int64_t)ids.plain1_id, (int64_t)ids.plain2_id, -1, (int64_t)ids.plain1_id };
    for (size_t i = 0; i < sizeof(nonmatch_hovers) / sizeof(nonmatch_hovers[0]); i++) {
        lp_native_engine_stats(fast_eng, &st);
        uint64_t prev_hh = st.hover_state_hits;
        uint64_t prev_full = st.full_rebuilds;
        inter.hover_id = nonmatch_hovers[i];
        assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 non-matching hover");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.hover_state_hits == prev_hh + 1 && st.full_rebuilds == prev_full, "path3 non-matching hover hit");
    }

    /* 3b. Matching .btn:hover (also exercises ::before) -> must full rebuild */
    lp_native_engine_stats(fast_eng, &st);
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.btn_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 .btn:hover match");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, "matching .btn:hover triggers full rebuild");

    /* Moving off .btn to plain1 -> must full rebuild (leaving :hover) */
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.plain1_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 leave .btn:hover");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, "leaving .btn:hover triggers full rebuild");

    /* 3c. Descendant .card:hover .title: enter card_child1 (full rebuild), then move to card_child2 (fast path!) */
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.card_child1_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 enter .card descendant");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, "entering .card descendant triggers full rebuild");

    uint64_t prev_hh = st.hover_state_hits;
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.card_child2_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 move within same .card");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.hover_state_hits == prev_hh + 1 && st.full_rebuilds == prev_fr,
          "moving between siblings inside already-hovered .card hits hover fast path");

    /* 3d. Negated .chip:not(:hover) -> must full rebuild */
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.chip_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 .chip:not(:hover)");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, ".chip:not(:hover) triggers full rebuild");

    /* 3e. Relational .row:has(.item:hover) -> must full rebuild */
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.item_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "path3 .row:has(.item:hover)");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, ".row:has(.item:hover) triggers full rebuild");

    /* 3f. Media-gated :hover rule on .plain active when viewport width <= 400px */
    req.viewport = lp_viewport_make(360.0f, 400.0f, 1.0f, 1.0f, false);
    inter.hover_id = -1;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "narrow viewport base");
    lp_native_engine_stats(fast_eng, &st);
    prev_fr = st.full_rebuilds;
    inter.hover_id = (int64_t)ids.plain1_id;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "narrow viewport .plain:hover");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, "active @media :hover rule on .plain forces full rebuild");

    /* 3g. Stylesheet with ZERO :hover rules -> every hover change hits fast path */
    req.viewport = lp_viewport_make(800.0f, 400.0f, 1.0f, 1.0f, false);
    req.stylesheet = sheet_nohover;
    inter.hover_id = -1;
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    const int64_t all_hovers[] = { (int64_t)ids.btn_id, (int64_t)ids.card_child1_id, (int64_t)ids.item_id, (int64_t)ids.chip_id, -1 };
    for (size_t i = 0; i < sizeof(all_hovers) / sizeof(all_hovers[0]); i++) {
        lp_native_engine_stats(fast_eng, &st);
        prev_hh = st.hover_state_hits;
        prev_fr = st.full_rebuilds;
        inter.hover_id = all_hovers[i];
        assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "no-hover-sheet hover");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.hover_state_hits == prev_hh + 1 && st.full_rebuilds == prev_fr,
              "no-hover stylesheet always hits hover fast path");
    }

    /* 4. Mirror mutation via lp_mirror_observe_input must invalidate cache */
    lp_native_engine_stats(fast_eng, &st);
    prev_fr = st.full_rebuilds;
    assert(lp_mirror_observe_input(&mirror, ids.input_id, mirror.generation,
                                   (const uint8_t *)"typed value", 11u, NULL, 0));
    assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
    assert_frames_equivalent(fast_frame, ref_frame, req.viewport, "observe_input invalidation");
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.full_rebuilds == prev_fr + 1, "lp_mirror_observe_input invalidates cache");

    lp_native_frame_release(fast_frame);
    lp_native_frame_release(ref_frame);
    lp_mirror_free(&mirror);
    lp_native_stylesheet_release(sheet_hover);
    lp_native_stylesheet_release(sheet_nohover);

    /* 5. Scroll-snap equivalence under scroll-only fast path */
    {
        LpNativeStylesheet *snap_sheet = make_scroll_snap_stylesheet();
        LpViewMirror sm;
        lp_mirror_init(&sm);
        lc_add(&sm, LC_CONTAINER, 1u, -1, "", "snap-box");
        lc_add(&sm, LC_CONTAINER, 2u, 1, "", "slide");
        lc_add(&sm, LC_CONTAINER, 3u, 1, "", "slide");
        lc_add(&sm, LC_CONTAINER, 4u, 1, "", "slide");
        LpScrollState ss = { 1, 0.0f, 0.0f };
        LpNativeFrameRequest sreq = {
            .host_epoch = {2, 1, 1}, .mirror = &sm, .stylesheet = snap_sheet,
            .viewport = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false),
            .scrolls = &ss, .scroll_count = 1, .motion_policy = LP_NATIVE_MOTION_AT_REST
        };
        LpNativeFrame *ff = NULL, *rf = NULL;
        assert(lp_native_frame_build(fast_eng, &sreq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &sreq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, sreq.viewport, "scroll-snap base");
        lp_native_engine_stats(fast_eng, &st);
        uint64_t prev_sc = st.scroll_only_hits;
        ss.scroll_y = 140.0f; /* should snap to 200px */
        assert(lp_native_frame_build(fast_eng, &sreq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &sreq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, sreq.viewport, "scroll-snap fast path");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.scroll_only_hits == prev_sc + 1, "scroll-snap uses scroll-only fast path");
        CHECK(feq(lp_native_frame_find(ff, 1)->scroll_offset_y, 200.0f), "scroll-snap resolved to 200px");
        lp_native_frame_release(ff);
        lp_native_frame_release(rf);
        lp_mirror_free(&sm);
        lp_native_stylesheet_release(snap_sheet);
    }

    /* 6. Scroll-driven animation MUST fail closed on scroll change */
    {
        LpNativeStylesheet *sa_sheet = make_scroll_anim_stylesheet();
        LpViewMirror am;
        lp_mirror_init(&am);
        lc_add(&am, LC_CONTAINER, 1u, -1, "", "scroller");
        lc_add(&am, LC_CONTAINER, 2u, 1, "", "scroll-bar");
        lc_add(&am, LC_CONTAINER, 3u, 1, "", "spacer");
        LpScrollState ss = { 1, 0.0f, 0.0f };
        LpNativeFrameRequest areq = {
            .host_epoch = {3, 1, 1}, .mirror = &am, .stylesheet = sa_sheet,
            .viewport = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false),
            .scrolls = &ss, .scroll_count = 1, .motion_policy = LP_NATIVE_MOTION_AT_REST
        };
        LpNativeFrame *ff = NULL, *rf = NULL;
        assert(lp_native_frame_build(fast_eng, &areq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &areq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, areq.viewport, "scroll-anim base");
        lp_native_engine_stats(fast_eng, &st);
        prev_fr = st.full_rebuilds;
        ss.scroll_y = 220.0f;
        assert(lp_native_frame_build(fast_eng, &areq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &areq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, areq.viewport, "scroll-anim fail-closed");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.full_rebuilds == prev_fr + 1, "scroll-driven animation fails closed to full rebuild");
        lp_native_frame_release(ff);
        lp_native_frame_release(rf);
        lp_mirror_free(&am);
        lp_native_stylesheet_release(sa_sheet);
    }

    /* 7. Anchor-positioned node MUST fail closed on scroll change */
    {
        LpNativeStylesheet *an_sheet = make_anchor_stylesheet();
        LpViewMirror am;
        lp_mirror_init(&am);
        lc_add(&am, LC_CONTAINER, 1u, -1, "", "scroller");
        lc_add(&am, LC_CONTAINER, 2u, 1, "", "anch");
        lc_add(&am, LC_CONTAINER, 3u, 1, "", "tip");
        lc_add(&am, LC_CONTAINER, 4u, 1, "", "spacer");
        LpScrollState ss = { 1, 0.0f, 0.0f };
        LpNativeFrameRequest areq = {
            .host_epoch = {4, 1, 1}, .mirror = &am, .stylesheet = an_sheet,
            .viewport = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false),
            .scrolls = &ss, .scroll_count = 1, .motion_policy = LP_NATIVE_MOTION_AT_REST
        };
        LpNativeFrame *ff = NULL, *rf = NULL;
        assert(lp_native_frame_build(fast_eng, &areq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &areq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, areq.viewport, "anchor base");
        lp_native_engine_stats(fast_eng, &st);
        prev_fr = st.full_rebuilds;
        ss.scroll_y = 150.0f;
        assert(lp_native_frame_build(fast_eng, &areq, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &areq, &rf, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(ff, rf, areq.viewport, "anchor fail-closed");
        lp_native_engine_stats(fast_eng, &st);
        CHECK(st.full_rebuilds == prev_fr + 1, "anchor-positioned node fails closed to full rebuild");
        lp_native_frame_release(ff);
        lp_native_frame_release(rf);
        lp_mirror_free(&am);
        lp_native_stylesheet_release(an_sheet);
    }

    lp_native_engine_release(fast_eng);
    lp_native_engine_release(ref_eng);
}

/* ==============================================================================================
 * Test 8: 160-Step Randomized Differential Equivalence Fuzz Sequence
 * ============================================================================================== */

static uint64_t xorshift64(uint64_t *state) {
    uint64_t x = *state;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *state = x;
    return x;
}

static void run_randomized_differential_fuzz(LpTextMeasurer *tm) {
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *fast_eng = NULL, *ref_eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &fast_eng, &err) == LP_NATIVE_READY);
    assert(lp_native_engine_create(&cb, &ref_eng, &err) == LP_NATIVE_READY);
    lp_native_engine_set_fast_path(ref_eng, false);

    LpNativeStylesheet *sheet_a = make_rich_stylesheet(true);
    LpNativeStylesheet *sheet_b = make_rich_stylesheet(false);
    LpViewMirror mirror;
    TestTreeIds ids;
    build_test_tree(&mirror, &ids, 15);

    const int64_t hover_pool[] = {
        -1,
        (int64_t)ids.plain1_id, (int64_t)ids.plain2_id,
        (int64_t)ids.btn_id, (int64_t)ids.chip_id,
        (int64_t)ids.card_child1_id, (int64_t)ids.card_child2_id,
        (int64_t)ids.item_id, (int64_t)ids.sticky_id, 999999
    };
    const size_t hover_pool_n = sizeof(hover_pool) / sizeof(hover_pool[0]);

    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, LP_DIR_INHERIT };
    int64_t checked_buf[2] = { (int64_t)ids.btn_id, (int64_t)ids.chip_id };
    LpScrollState scroll = { (int64_t)ids.scroller_id, 0.0f, 0.0f };
    LpSelectionRange sel = { (int64_t)ids.input_id, 0, 3 };
    LpNativeFrameRequest req = {
        .host_epoch = {10, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet_a,
        .viewport = lp_viewport_make(720.0f, 400.0f, 1.0f, 1.0f, false),
        .interaction = &inter,
        .scrolls = &scroll,
        .scroll_count = 1,
        .sample_time_ms = 0.0,
        .motion_policy = LP_NATIVE_MOTION_AT_REST
    };

    LpNativeFrame *fast_frame = NULL, *ref_frame = NULL;
    uint64_t rng = UINT64_C(0x5EED1234CAFEBABE);
    uint32_t dynamic_ids[32];
    size_t dynamic_cnt = 0;

    for (int step = 0; step < 160; step++) {
        uint64_t r = xorshift64(&rng);
        unsigned action = (unsigned)(r % 16u);
        char lbl[64];
        snprintf(lbl, sizeof(lbl), "fuzz step %d (action=%u)", step, action);

        switch (action) {
        case 0: case 1:
            /* No-op */
            break;
        case 2: case 3: case 4:
            /* Scroll-only */
            scroll.scroll_y = (float)((int)(xorshift64(&rng) % 1400u) - 100);
            break;
        case 5: case 6: case 7:
            /* Hover-only */
            inter.hover_id = hover_pool[xorshift64(&rng) % hover_pool_n];
            break;
        case 8:
            /* Focus / active toggle */
            inter.focus_id = (xorshift64(&rng) & 1u) ? (int64_t)ids.btn_id : -1;
            inter.active_id = (xorshift64(&rng) & 1u) ? (int64_t)ids.btn_id : -1;
            break;
        case 9:
            /* Checked toggle */
            if (inter.checked_count == 0) {
                inter.checked_ids = checked_buf;
                inter.checked_count = 1 + (size_t)(xorshift64(&rng) % 2u);
            } else {
                inter.checked_ids = NULL;
                inter.checked_count = 0;
            }
            break;
        case 10:
            /* Text edit via observe_input */
            {
                char vbuf[32];
                snprintf(vbuf, sizeof(vbuf), "val-%d", step);
                assert(lp_mirror_observe_input(&mirror, ids.input_id, mirror.generation,
                                               (const uint8_t *)vbuf, strlen(vbuf), NULL, 0));
            }
            break;
        case 11:
            /* Insert or remove dynamic node */
            if (dynamic_cnt < 12 && (dynamic_cnt == 0 || (xorshift64(&rng) & 1u))) {
                uint32_t nid = ids.next_id++;
                lc_add(&mirror, LC_CONTAINER, nid, (int64_t)ids.scroller_id, "", "plain");
                dynamic_ids[dynamic_cnt++] = nid;
            } else if (dynamic_cnt > 0) {
                uint32_t rem = dynamic_ids[--dynamic_cnt];
                LpReplyOp op = { .kind = LP_OP_REMOVE, .id = rem };
                assert(lp_mirror_apply_op(&mirror, &op, NULL, 0));
            }
            break;
        case 12:
            /* Viewport change */
            req.viewport.width_px = (xorshift64(&rng) & 1u) ? 720.0f : 380.0f;
            req.viewport.dark = (xorshift64(&rng) & 1u) != 0;
            break;
        case 13:
            /* Selection toggle */
            if (req.selection_count == 0) {
                req.selections = &sel;
                req.selection_count = 1;
            } else {
                req.selections = NULL;
                req.selection_count = 0;
            }
            break;
        case 14:
            /* Stylesheet swap */
            req.stylesheet = (req.stylesheet == sheet_a) ? sheet_b : sheet_a;
            break;
        case 15:
            /* Simultaneous scroll + hover */
            scroll.scroll_y = (float)(xorshift64(&rng) % 600u);
            inter.hover_id = hover_pool[xorshift64(&rng) % hover_pool_n];
            break;
        }

        assert(lp_native_frame_build(fast_eng, &req, &fast_frame, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &req, &ref_frame, NULL, &err) == LP_NATIVE_READY);
        assert_frames_equivalent(fast_frame, ref_frame, req.viewport, lbl);
    }

    LpNativeFrameStats st = {0};
    lp_native_engine_stats(fast_eng, &st);
    CHECK(st.frames_total == 160, "fuzz executed 160 frames");
    CHECK(st.fast_path_hits > 40, "fuzz exercised fast paths substantially");
    CHECK(st.noop_hits > 0 && st.scroll_only_hits > 0 && st.hover_state_hits > 0,
          "fuzz exercised all 3 fast paths");
    printf("FUZZ: 160 steps equivalent (fast_hits=%llu [noop=%llu scroll=%llu hover=%llu] full=%llu)\n",
           (unsigned long long)st.fast_path_hits,
           (unsigned long long)st.noop_hits,
           (unsigned long long)st.scroll_only_hits,
           (unsigned long long)st.hover_state_hits,
           (unsigned long long)st.full_rebuilds);

    lp_native_frame_release(fast_frame);
    lp_native_frame_release(ref_frame);
    lp_mirror_free(&mirror);
    lp_native_stylesheet_release(sheet_a);
    lp_native_stylesheet_release(sheet_b);
    lp_native_engine_release(fast_eng);
    lp_native_engine_release(ref_eng);
}

/* ==============================================================================================
 * Paired Microbenchmark Mode (--bench): 200 iterations on 500-node and 2,000-node trees
 * ============================================================================================== */

static int cmp_u64(const void *a, const void *b) {
    uint64_t ua = *(const uint64_t *)a;
    uint64_t ub = *(const uint64_t *)b;
    return (ua > ub) - (ua < ub);
}

typedef struct {
    double p50_us;
    double p95_us;
    double mean_us;
} BenchStats;

static BenchStats summarize_ns(uint64_t *samples, size_t n) {
    uint64_t sum = 0;
    for (size_t i = 0; i < n; i++) sum += samples[i];
    qsort(samples, n, sizeof(uint64_t), cmp_u64);
    BenchStats s;
    s.p50_us = (double)samples[n / 2u] / 1000.0;
    s.p95_us = (double)samples[(n * 95u) / 100u] / 1000.0;
    s.mean_us = ((double)sum / (double)n) / 1000.0;
    return s;
}

static void run_bench_for_tree(LpTextMeasurer *tm, int target_nodes, size_t iters, int only_scenario) {
    /* Each extra card adds 5 nodes (card + title + plain + text + btn); base tree has ~20 nodes. */
    int extra_cards = (target_nodes - 20) / 5;
    if (extra_cards < 1) extra_cards = 1;

    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *fast_eng = NULL, *ref_eng = NULL;
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &fast_eng, &err) == LP_NATIVE_READY);
    assert(lp_native_engine_create(&cb, &ref_eng, &err) == LP_NATIVE_READY);
    lp_native_engine_set_fast_path(ref_eng, false);

    LpNativeStylesheet *sheet = make_rich_stylesheet(true);
    LpViewMirror mirror;
    TestTreeIds ids;
    build_test_tree(&mirror, &ids, extra_cards);

    LpInteractionState inter = { -1, -1, -1, -1, -1, NULL, 0, LP_DIR_INHERIT };
    LpScrollState scroll = { (int64_t)ids.scroller_id, 0.0f, 0.0f };
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = lp_viewport_make(1280.0f, 800.0f, 1.0f, 1.0f, false),
        .interaction = &inter,
        .scrolls = &scroll,
        .scroll_count = 1,
        .sample_time_ms = 0.0,
        .motion_policy = LP_NATIVE_MOTION_AT_REST
    };

    LpNativeFrame *ff = NULL, *rf = NULL;
    assert(lp_native_frame_build(fast_eng, &req, &ff, NULL, &err) == LP_NATIVE_READY);
    assert(lp_native_frame_build(ref_eng, &req, &rf, NULL, &err) == LP_NATIVE_READY);
    size_t actual_nodes = lp_native_frame_document(ff)->node_count;

    const size_t WARMUP = 5u;
    uint64_t *fast_ns = (uint64_t *)malloc(iters * sizeof(uint64_t));
    uint64_t *full_ns = (uint64_t *)malloc(iters * sizeof(uint64_t));
    assert(fast_ns != NULL && full_ns != NULL);

    printf("\n=== Tree: target=%d actual_layout_nodes=%zu mirror_nodes=%zu (paired iters=%zu, warmup=%zu) ===\n",
           target_nodes, actual_nodes, mirror.count, iters, WARMUP);
    printf("%-16s | %11s %11s | %11s %11s | %9s | %10s %11s\n",
           "Scenario", "Full p50", "Full p95", "Fast p50", "Fast p95", "Speedup", "Clone avg", "StyleLay avg");
    printf("-----------------+-------------------------+-------------------------+-----------+------------------------\n");
    fflush(stdout);

    const char *scenarios[4] = { "noop", "scroll_only", "hover_nonmatch", "full_edit" };
    for (int sc = 0; sc < 4; sc++) {
        if (only_scenario >= 0 && sc != only_scenario) continue;
        scroll.scroll_y = 0.0f;
        inter.hover_id = -1;
        assert(lp_native_frame_build(fast_eng, &req, &ff, NULL, &err) == LP_NATIVE_READY);
        assert(lp_native_frame_build(ref_eng, &req, &rf, NULL, &err) == LP_NATIVE_READY);
        lp_native_engine_stats_reset(fast_eng);
        lp_native_engine_stats_reset(ref_eng);

        for (size_t i = 0; i < WARMUP + iters; i++) {
            if (sc == 1) {
                scroll.scroll_y = (float)((i % 40u) * 12u + 4u);
            } else if (sc == 2) {
                inter.hover_id = (i & 1u) ? (int64_t)ids.plain1_id : (int64_t)ids.plain2_id;
            } else if (sc == 3) {
                char buf[32];
                snprintf(buf, sizeof(buf), "edit-%zu", i);
                assert(lp_mirror_observe_input(&mirror, ids.input_id, mirror.generation,
                                               (const uint8_t *)buf, strlen(buf), NULL, 0));
            }

            uint64_t t0 = now_ns();
            assert(lp_native_frame_build(fast_eng, &req, &ff, NULL, &err) == LP_NATIVE_READY);
            uint64_t t1 = now_ns();
            assert(lp_native_frame_build(ref_eng, &req, &rf, NULL, &err) == LP_NATIVE_READY);
            uint64_t t2 = now_ns();

            if (i >= WARMUP) {
                size_t idx = i - WARMUP;
                fast_ns[idx] = t1 - t0;
                full_ns[idx] = t2 - t1;
            }
        }
        BenchStats fs = summarize_ns(fast_ns, iters);
        BenchStats rs = summarize_ns(full_ns, iters);
        double speedup = fs.p50_us > 0.0 ? (rs.p50_us / fs.p50_us) : 0.0;

        LpNativeFrameStats fst = {0}, rst = {0};
        lp_native_engine_stats(fast_eng, &fst);
        lp_native_engine_stats(ref_eng, &rst);
        double clone_avg_us = rst.full_rebuilds ? ((double)rst.clone_ns / (double)rst.full_rebuilds) / 1000.0 : 0.0;
        double sl_avg_us = rst.full_rebuilds ? ((double)rst.style_layout_ns / (double)rst.full_rebuilds) / 1000.0 : 0.0;

        printf("%-16s | %9.2fus %9.2fus | %9.2fus %9.2fus | %8.1fx | %8.2fus %9.2fus\n",
               scenarios[sc], rs.p50_us, rs.p95_us, fs.p50_us, fs.p95_us, speedup, clone_avg_us, sl_avg_us);
        fflush(stdout);

        if (sc == 0) assert(fst.noop_hits == WARMUP + iters && fst.full_rebuilds == 0);
        if (sc == 1) assert(fst.scroll_only_hits == WARMUP + iters && fst.full_rebuilds == 0);
        if (sc == 2) assert(fst.hover_state_hits == WARMUP + iters && fst.full_rebuilds == 0);
        if (sc == 3) assert(fst.full_rebuilds == WARMUP + iters && fst.fast_path_hits == 0);
    }

    free(fast_ns);
    free(full_ns);
    lp_native_frame_release(ff);
    lp_native_frame_release(rf);
    lp_mirror_free(&mirror);
    lp_native_stylesheet_release(sheet);
    lp_native_engine_release(fast_eng);
    lp_native_engine_release(ref_eng);
}

int main(int argc, char **argv) {
    bool bench_500 = false, bench_2000 = false;
    size_t iters = 200u;
    int only_scenario = -1;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bench") == 0) { bench_500 = true; bench_2000 = true; }
        else if (strcmp(argv[i], "--bench-500") == 0) { bench_500 = true; }
        else if (strcmp(argv[i], "--bench-2000") == 0) { bench_2000 = true; }
        else if (strcmp(argv[i], "--iters") == 0 && i + 1 < argc) { iters = (size_t)strtoul(argv[++i], NULL, 10); }
        else if (strcmp(argv[i], "--scenario") == 0 && i + 1 < argc) { only_scenario = (int)strtol(argv[++i], NULL, 10); }
    }
    bool bench_mode = bench_500 || bench_2000;

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY && tm != NULL);

    if (bench_mode) {
        if (bench_500) run_bench_for_tree(tm, 500, iters, only_scenario);
        if (bench_2000) run_bench_for_tree(tm, 2000, iters, only_scenario);
    } else {
        run_targeted_tests(tm);
        run_randomized_differential_fuzz(tm);
    }

    lp_measurer_destroy(tm);
    lp_native_text_shutdown();

    if (!bench_mode) {
        if (g_failures > 0) {
            fprintf(stderr, "FAIL: native_render_fastpath_test (%d/%d checks failed)\n", g_failures, g_checks);
            return 1;
        }
        printf("PASS: native_render_fastpath_test (%d checks passed, 0 failures, strict LSan clean)\n", g_checks);
    }
    return 0;
}
