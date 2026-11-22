/* M9e Unit + Binary .lpcss + LpNativeFrame Lifecycle + Live Tailwind v4.3.5 Verification:
 * - CSS View Transitions Level 1 & Level 2 (Same-Document):
 *   - view-transition-name: none | <custom-ident> | match-element (+ html UA default "root")
 *   - view-transition-class: none | <custom-ident>+
 *   - ::view-transition, ::view-transition-group(*|name|.cls), ::view-transition-image-pair,
 *     ::view-transition-old, ::view-transition-new (+ Chrome 159 specificity & UA defaults)
 *   - :active-view-transition, :active-view-transition-type(<custom-ident>#)
 *   - @view-transition { navigation; types; } + @layer / @media / @supports cascade
 *   - @supports (view-transition-name/class) and @supports selector(::view-transition* / :active-view-transition*)
 *   - Stacking context & preserve-3d flattening without position:fixed CB trap
 *   - Full LpNativeFrame lifecycle: start -> mid-frame tick -> completion, UA group rect
 *     interpolation, paired vs unpaired plus-lighter/isolate, animation-duration inheritance,
 *     match-element pairing, author @keyframes, object-fit/object-position, duplicate-name skip
 *     in OLD & NEW, explicit LP_VT_REQUEST_SKIP, LP_NATIVE_MOTION_AT_REST, prefers-reduced-motion
 *   - Live minified Tailwind CSS v4.3.5 utilities -> .lpcss (0 diagnostics)
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "native_style_engine.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#include "layout_canonical_fixture.h"

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); } \
} while (0)

#define CHECK_NEAR(actual, expected, eps, msg) do { \
    float _a = (actual), _e = (expected); \
    if (fabsf(_a - _e) <= (eps)) { g_pass++; } \
    else { \
        g_fail++; \
        fprintf(stderr, "FAIL [%s:%d]: %s (got %.3f, expected %.3f, eps %.3f)\n", \
                __FILE__, __LINE__, (msg), (double)_a, (double)_e, (double)(eps)); \
    } \
} while (0)

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = fs * 0.8f;
    out->descent_css_px = fs * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float fs = (req && req->font_css_px > 0.0f) ? req->font_css_px : 16.0f;
    size_t len = req ? req->text.length : 0;
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = (float)len * fs * 0.6f;
    out->logical_height_css_px = fs;
    out->last_line_width_css_px = out->logical_width_css_px;
    out->lines = 1;
    return LP_NATIVE_READY;
}

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    assert(buf != NULL);
    size_t r = fread(buf, 1, (size_t)n, f);
    fclose(f);
    assert(r == (size_t)n);
    *out_len = (size_t)n;
    return buf;
}

static LpNativeEngine *make_engine(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    LpNativeEngine *eng = NULL;
    LpNativeError err = {0};
    LpNativeStatus st = lp_native_engine_create(&cb, &eng, &err);
    assert(st == LP_NATIVE_READY && eng != NULL);
    return eng;
}

static LpNativeStylesheet *load_sheet(const char *path) {
    size_t len = 0;
    uint8_t *bytes = read_file_all(path, &len);
    assert(bytes != NULL && len > 0);
    LpNativeStylesheet *sheet = NULL;
    LpNativeError err = {0};
    LpNativeStatus st = lp_native_stylesheet_parse(bytes, len, &sheet, &err);
    free(bytes);
    if (st != LP_NATIVE_READY) {
        fprintf(stderr, "Failed to parse %s: %s\n", path, err.message);
        assert(st == LP_NATIVE_READY);
    }
    return sheet;
}

static void lp_fx_add_box(LpViewMirror *m, uint32_t id, int64_t parent, const char *classes, const char *tag) {
    (void)tag;
    lc_add(m, LC_CONTAINER, id, parent == 0 ? -1 : parent, "", classes);
}

static LpViewport make_vp(float w, float h, bool reduced_motion) {
    LpViewport vp;
    memset(&vp, 0, sizeof(vp));
    vp.width_px = w;
    vp.height_px = h;
    vp.density = 1.0f;
    vp.font_scale = 1.0f;
    vp.media_environment_set = true;
    vp.media_environment = reduced_motion
        ? ((LP_MEDIA_DESKTOP_DEFAULT & ~LP_MEDIA_REQ_MOTION_NO_PREF) | LP_MEDIA_REQ_MOTION_REDUCE)
        : LP_MEDIA_DESKTOP_DEFAULT;
    return vp;
}

static LpLayoutNode *find_vt_root(const LpStyledDocument *doc) {
    if (!doc) return NULL;
    for (size_t i = doc->fixed_count; i > 0; i--) {
        LpLayoutNode *n = doc->fixed_layer[i - 1];
        if (n && n->id <= -100000) return n;
    }
    return NULL;
}

static void test_props_supports_and_at_rule(const LpNativeStylesheet *sheet) {
    printf("--- [1] Properties, @supports, @view-transition, stacking context ---\n");
    const LpCssStylesheet *css = lp_native_stylesheet_css(sheet);
    CHECK(css->has_view_transition_rules, "sheet marks has_view_transition_rules");
    CHECK(css->view_transition_rule_count >= 2, "decoded >= 2 @view-transition rules");

    LpViewTransitionConfig cfg;
    lpcss_resolve_view_transition_config(css, make_vp(800, 600, false), &cfg);
    CHECK(cfg.navigation == LP_VT_NAV_AUTO, "@view-transition navigation: auto resolves");
    CHECK(cfg.type_count == 2 &&
          strcmp(cfg.types[0], "slide") == 0 &&
          strcmp(cfg.types[1], "forward") == 0,
          "@view-transition types: slide forward resolves in cascade order");
    lp_view_transition_config_free(&cfg);

    /* Reduced-motion @media overrides @view-transition navigation to none */
    lpcss_resolve_view_transition_config(css, make_vp(800, 600, true), &cfg);
    CHECK(cfg.navigation == LP_VT_NAV_NONE, "@media (prefers-reduced-motion: reduce) @view-transition overrides navigation: none");
    lp_view_transition_config_free(&cfg);

    /* Build static document to check view-transition-name, view-transition-class, @supports,
     * var()/IACVT, stacking context & fixed CB independence */
    LpNativeEngine *eng = make_engine();
    LpViewMirror m;
    lp_mirror_init(&m);
    lp_fx_add_box(&m, 1, 0, "stage", "div");
    lp_fx_add_box(&m, 2, 1, "vt-hero", "div");
    lp_fx_add_box(&m, 3, 1, "vt-match", "div");
    lp_fx_add_box(&m, 4, 1, "vt-bad", "div");
    lp_fx_add_box(&m, 5, 1, "vt-var", "div");
    lp_fx_add_box(&m, 6, 1, "vt-iacvt", "div");
    lp_fx_add_box(&m, 7, 1, "sup-ok", "div");
    lp_fx_add_box(&m, 8, 1, "sup-bad", "div");
    lp_fx_add_box(&m, 9, 1, "vt-fixed-host", "div");
    lp_fx_add_box(&m, 10, 9, "vt-fixed-child", "div");
    lp_fx_add_box(&m, 11, 1, "vt-active-only", "div");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = (LpNativeStylesheet *)sheet;
    req.viewport = make_vp(800, 600, false);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep = {0};
    LpNativeError err = {0};
    CHECK(lp_native_frame_build(eng, &req, &frame, &rep, &err) == LP_NATIVE_READY, "static frame build ok");

    const LpLayoutNode *html = lp_native_frame_find(frame, -2);
    CHECK(html != NULL, "html node found");
    const char *html_vtn = lpcss_computed_view_transition_name(&html->style);
    CHECK(html_vtn && strcmp(html_vtn, "root") == 0, "html defaults to view-transition-name: root");

    const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
    CHECK(n2 && n2->style.vt_props && n2->style.vt_props->name_kind == LP_VT_NAME_IDENT &&
          strcmp(n2->style.vt_props->name, "hero-card") == 0, "view-transition-name: hero-card");
    CHECK(n2 && n2->style.vt_props->class_count == 2 &&
          strcmp(n2->style.vt_props->classes[0], "card") == 0 &&
          strcmp(n2->style.vt_props->classes[1], "fast") == 0, "view-transition-class: card fast");

    const LpLayoutNode *n3 = lp_native_frame_find(frame, 3);
    CHECK(n3 && n3->style.vt_props && n3->style.vt_props->name_kind == LP_VT_NAME_MATCH_ELEMENT &&
          lp_style_has_view_transition_name(&n3->style), "view-transition-name: match-element");

    const LpLayoutNode *n4 = lp_native_frame_find(frame, 4);
    CHECK(n4 && !lp_style_has_view_transition_name(&n4->style), "invalid view-transition-name (auto) rejected");
    CHECK(n4 && (!n4->style.vt_props || n4->style.vt_props->class_count == 0), "invalid view-transition-class (none extra) rejected");

    const LpLayoutNode *n5 = lp_native_frame_find(frame, 5);
    CHECK(n5 && n5->style.vt_props && n5->style.vt_props->name_kind == LP_VT_NAME_IDENT &&
          strcmp(n5->style.vt_props->name, "from-var") == 0 &&
          n5->style.vt_props->class_count == 1 && strcmp(n5->style.vt_props->classes[0], "var-cls") == 0,
          "var() substitution works for view-transition-name & view-transition-class");

    const LpLayoutNode *n6 = lp_native_frame_find(frame, 6);
    CHECK(n6 && !lp_style_has_view_transition_name(&n6->style), "IACVT view-transition-name resets to none");
    CHECK(n6 && (!n6->style.vt_props || n6->style.vt_props->class_count == 0), "IACVT view-transition-class resets to none");

    const LpLayoutNode *n7 = lp_native_frame_find(frame, 7);
    const LpLayoutNode *n8 = lp_native_frame_find(frame, 8);
    CHECK_NEAR(n7->style.opacity, 0.5f, 0.01f, "@supports VT properties + selector(::view-transition*) matches");
    CHECK_NEAR(n8->style.opacity, 1.0f, 0.01f, "@supports invalid VT values does not match");

    /* position: fixed descendant of view-transition-name element MUST still escape to viewport */
    const LpLayoutNode *n10 = lp_native_frame_find(frame, 10);
    CHECK(n10 && n10->in_fixed_layer, "view-transition-name does NOT trap position: fixed descendant");

    /* :active-view-transition MUST NOT match when no transition is active */
    const LpLayoutNode *n11 = lp_native_frame_find(frame, 11);
    CHECK_NEAR(n11->style.opacity, 1.0f, 0.01f, ":active-view-transition inactive at rest");

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_engine_release(eng);
}

static void test_transition_lifecycle_and_interpolation(const LpNativeStylesheet *sheet) {
    printf("--- [2] Lifecycle: start -> mid-tick -> finish, geometry morph, types, classes, match-element ---\n");
    LpNativeEngine *eng = make_engine();

    /* OLD mirror: card at (20, 20, 100x60), match-element id=30 at (20, 100, 80x40), old-only id=40 */
    LpViewMirror m_old;
    lp_mirror_init(&m_old);
    m_old.generation = 1;
    lp_fx_add_box(&m_old, 1, 0, "stage", "div");
    lp_fx_add_box(&m_old, 20, 1, "card-old", "div");
    lp_fx_add_box(&m_old, 30, 1, "match-old", "div");
    lp_fx_add_box(&m_old, 40, 1, "leaving-only", "div");
    lp_fx_add_box(&m_old, 50, 1, "vt-active-only", "div");

    /* NEW mirror: card at (180, 100, 200x120), match-element id=30 at (220, 180, 120x60), new-only id=41 */
    LpViewMirror m_new;
    lp_mirror_init(&m_new);
    m_new.generation = 2;
    lp_fx_add_box(&m_new, 1, 0, "stage", "div");
    lp_fx_add_box(&m_new, 20, 1, "card-new", "div");
    lp_fx_add_box(&m_new, 30, 1, "match-new", "div");
    lp_fx_add_box(&m_new, 41, 1, "entering-only", "div");
    lp_fx_add_box(&m_new, 50, 1, "vt-active-only", "div");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m_old;
    req.stylesheet = (LpNativeStylesheet *)sheet;
    req.viewport = make_vp(600, 400, false);
    req.sample_time_ms = 0.0;
    req.motion_policy = LP_NATIVE_MOTION_LIVE;

    LpNativeFrame *frame = NULL;
    LpNativeError err = {0};
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "Frame 0 (OLD) builds");
    CHECK(!lp_native_frame_view_transition_active(frame), "Frame 0 has no active VT");

    /* Start View Transition at t = 100ms with type "slide" */
    const char *types[] = { "slide" };
    LpViewTransitionRequest vtr = { .action = LP_VT_REQUEST_START, .types = types, .type_count = 1 };
    req.mirror = &m_new;
    req.sample_time_ms = 100.0;
    req.view_transition = &vtr;
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "Frame 1 (START) builds");
    CHECK(lp_native_frame_view_transition_active(frame), "Frame 1 has active VT");
    CHECK(!lp_native_frame_view_transition_skipped(frame), "Frame 1 not skipped");
    CHECK(lp_native_frame_animations_running(frame), "Frame 1 marks animations_running");

    /* Check :active-view-transition-type(slide) matched on real DOM node 50! */
    const LpLayoutNode *n50 = lp_native_frame_find(frame, 50);
    CHECK_NEAR(n50->style.opacity, 0.35f, 0.01f, ":active-view-transition-type(slide) matched during transition");

    /* Real participating DOM node 20 MUST have visual.opacity == 0 while transition is active */
    const LpLayoutNode *real20 = lp_native_frame_find(frame, 20);
    CHECK(real20 && (real20->visual.mask & LP_CSS_TRANSITION_OPACITY) && real20->visual.opacity == 0.0f,
          "real participating element hidden while VT active");

    /* Tick to t = 300ms (200ms elapsed out of 400ms linear on .card-cls group = 50% progress!) */
    req.sample_time_ms = 300.0;
    req.view_transition = NULL; /* LP_VT_REQUEST_NONE continues active VT */
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "Frame 2 (mid-tick 50%) builds");
    CHECK(lp_native_frame_view_transition_active(frame), "Frame 2 stays active at t=300ms");

    const LpStyledDocument *doc2 = lp_native_frame_document(frame);
    LpLayoutNode *vt_root = find_vt_root(doc2);
    CHECK(vt_root != NULL, "synthetic ::view-transition root present in fixed_layer");
    /* Expected 5 groups: root, morph-card, -lp-vt-match-30, entering-box, leaving-box */
    CHECK(vt_root && vt_root->host_child_count == 5, "5 VT groups projected (root, morph-card, match-30, entering, leaving)");

    if (vt_root && vt_root->host_child_count == 5) {
        /* Group 0 = root (paired) */
        LpLayoutNode *g_root = vt_root->host_children[0];
        CHECK_NEAR(g_root->width, 600.0f, 0.5f, "root group width == viewport");
        CHECK_NEAR(g_root->height, 400.0f, 0.5f, "root group height == viewport");
        LpLayoutNode *p_root = g_root->host_children[0];
        CHECK(p_root->style.isolation_isolate, "paired root image-pair has UA isolation: isolate");
        CHECK(p_root->host_child_count == 2, "paired root has old + new children");
        CHECK(p_root->host_children[0]->style.mix_blend_mode == LP_BLEND_PLUS_LIGHTER,
              "paired root old has UA mix-blend-mode: plus-lighter");
        CHECK(p_root->host_children[1]->style.mix_blend_mode == LP_BLEND_PLUS_LIGHTER,
              "paired root new has UA mix-blend-mode: plus-lighter");

        /* Group 1 = morph-card (class .card-cls -> 400ms linear; at 200ms elapsed = exact 50%!) */
        LpLayoutNode *g_card = vt_root->host_children[1];
        CHECK_NEAR(g_card->x, 0.0f, 0.01f, "morph-card group x == 0 (positioned via UA transform)");
        CHECK_NEAR(g_card->y, 0.0f, 0.01f, "morph-card group y == 0 (positioned via UA transform)");
        CHECK_NEAR(g_card->visual.tx, 100.0f, 1.0f, "morph-card tx interpolated 20->180 at 50% == 100");
        CHECK_NEAR(g_card->visual.ty, 60.0f, 1.0f, "morph-card ty interpolated 20->100 at 50% == 60");
        CHECK_NEAR(g_card->width, 150.0f, 1.0f, "morph-card width interpolated 100->200 at 50% == 150");
        CHECK_NEAR(g_card->height, 90.0f, 1.0f, "morph-card height interpolated 60->120 at 50% == 90");

        /* Inherited animation-duration: 400ms from ::view-transition-group(.card-cls) down to old/new!
         * With UA ease at 50% elapsed (200ms/400ms), fade-out opacity is ~0.20 (NOT 0.0 as 250ms default would be!) */
        LpLayoutNode *p_card = g_card->host_children[0];
        LpLayoutNode *old_card = p_card->host_children[0];
        LpLayoutNode *new_card = p_card->host_children[1];
        CHECK(old_card->visual.opacity > 0.05f && old_card->visual.opacity < 0.95f,
              "old snapshot inherited 400ms duration from group (still mid-fade at 200ms)");
        CHECK(new_card->visual.opacity > 0.05f && new_card->visual.opacity < 0.95f,
              "new snapshot inherited 400ms duration from group (still mid-fade at 200ms)");
        CHECK_NEAR(old_card->visual.opacity + new_card->visual.opacity, 1.0f, 0.02f,
                   "paired fade-out + fade-in opacities sum to 1.0");

        /* Group 2 = match-element id=30 (paired! old (20,100,80x40) -> new (220,180,120x60), linear 400ms) */
        LpLayoutNode *g_match = vt_root->host_children[2];
        CHECK_NEAR(g_match->visual.tx, 120.0f, 1.0f, "match-element paired & tx interpolated 20->220 at 50% == 120");
        CHECK_NEAR(g_match->width, 100.0f, 1.0f, "match-element width interpolated 80->120 at 50% == 100");

        /* Group 3 = entering-box (NEW-only -> unpaired -> mix-blend-mode: normal, 1 child) */
        LpLayoutNode *g_enter = vt_root->host_children[3];
        LpLayoutNode *p_enter = g_enter->host_children[0];
        CHECK(!p_enter->style.isolation_isolate, "unpaired entering image-pair has isolation: auto");
        CHECK(p_enter->host_child_count == 1, "entering-only group has only ::view-transition-new");
        CHECK(p_enter->host_children[0]->style.mix_blend_mode == LP_BLEND_NORMAL,
              "unpaired entering new has mix-blend-mode: normal");

        /* Group 4 = leaving-box (OLD-only -> unpaired -> 1 child) */
        LpLayoutNode *g_leave = vt_root->host_children[4];
        LpLayoutNode *p_leave = g_leave->host_children[0];
        CHECK(p_leave->host_child_count == 1, "leaving-only group has only ::view-transition-old");
        CHECK(p_leave->host_children[0]->style.mix_blend_mode == LP_BLEND_NORMAL,
              "unpaired leaving old has mix-blend-mode: normal");
    }

    /* Tick past end (t = 600ms >= 100ms + 400ms): transition finishes cleanly! */
    req.sample_time_ms = 600.0;
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "Frame 3 (finished) builds");
    CHECK(!lp_native_frame_view_transition_active(frame), "Frame 3 VT completed");
    CHECK(find_vt_root(lp_native_frame_document(frame)) == NULL, "no synthetic VT tree after completion");
    const LpLayoutNode *n50_end = lp_native_frame_find(frame, 50);
    CHECK_NEAR(n50_end->style.opacity, 1.0f, 0.01f, ":active-view-transition-type deactivated after completion");
    const LpLayoutNode *real20_end = lp_native_frame_find(frame, 20);
    CHECK_NEAR(real20_end->visual.opacity, 1.0f, 0.01f, "real element visible again after completion");

    lp_native_frame_release(frame);
    lp_mirror_free(&m_old);
    lp_mirror_free(&m_new);
    lp_native_engine_release(eng);
}

static void test_skip_duplicates_and_reduced_motion(const LpNativeStylesheet *sheet) {
    printf("--- [3] Duplicate-name skip (OLD & NEW), explicit SKIP, AT_REST, prefers-reduced-motion ---\n");
    LpNativeEngine *eng = make_engine();

    LpViewMirror m_clean, m_dup;
    lp_mirror_init(&m_clean); m_clean.generation = 1;
    lp_fx_add_box(&m_clean, 1, 0, "stage", "div");
    lp_fx_add_box(&m_clean, 20, 1, "card-old", "div");
    lp_fx_add_box(&m_clean, 50, 1, "vt-active-only", "div");

    lp_mirror_init(&m_dup); m_dup.generation = 2;
    lp_fx_add_box(&m_dup, 1, 0, "stage", "div");
    lp_fx_add_box(&m_dup, 20, 1, "card-new", "div");
    lp_fx_add_box(&m_dup, 21, 1, "card-new", "div"); /* duplicate view-transition-name: morph-card! */
    lp_fx_add_box(&m_dup, 50, 1, "vt-active-only", "div");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m_clean;
    req.stylesheet = (LpNativeStylesheet *)sheet;
    req.viewport = make_vp(600, 400, false);
    req.sample_time_ms = 0.0;
    req.motion_policy = LP_NATIVE_MOTION_LIVE;

    LpNativeFrame *frame = NULL;
    LpNativeError err = {0};
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);

    /* Duplicate in NEW -> skipped cleanly & rebuilt without :active-view-transition */
    const char *types[] = { "slide" };
    LpViewTransitionRequest vtr = { .action = LP_VT_REQUEST_START, .types = types, .type_count = 1 };
    req.mirror = &m_dup;
    req.sample_time_ms = 50.0;
    req.view_transition = &vtr;
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "duplicate NEW builds without error");
    CHECK(!lp_native_frame_view_transition_active(frame), "duplicate NEW does NOT activate VT");
    CHECK(lp_native_frame_view_transition_skipped(frame), "duplicate NEW marks vt_skipped");
    CHECK_NEAR(lp_native_frame_find(frame, 50)->style.opacity, 1.0f, 0.01f,
               "duplicate NEW rebuilds without :active-view-transition");

    /* Duplicate in OLD -> skipped cleanly */
    req.mirror = &m_clean;
    req.sample_time_ms = 100.0;
    req.view_transition = &vtr;
    CHECK(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY, "duplicate OLD builds without error");
    CHECK(!lp_native_frame_view_transition_active(frame), "duplicate OLD does NOT activate VT");
    CHECK(lp_native_frame_view_transition_skipped(frame), "duplicate OLD marks vt_skipped");

    /* Start valid transition, then explicitly LP_VT_REQUEST_SKIP */
    LpViewMirror m_clean2;
    lp_mirror_init(&m_clean2); m_clean2.generation = 3;
    lp_fx_add_box(&m_clean2, 1, 0, "stage", "div");
    lp_fx_add_box(&m_clean2, 20, 1, "card-new", "div");
    lp_fx_add_box(&m_clean2, 50, 1, "vt-active-only", "div");

    req.mirror = &m_clean2;
    req.sample_time_ms = 200.0;
    req.view_transition = &vtr;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    CHECK(lp_native_frame_view_transition_active(frame), "valid VT started before explicit skip");

    LpViewTransitionRequest vskip = { .action = LP_VT_REQUEST_SKIP };
    req.sample_time_ms = 250.0;
    req.view_transition = &vskip;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    CHECK(!lp_native_frame_view_transition_active(frame) && lp_native_frame_view_transition_skipped(frame),
          "LP_VT_REQUEST_SKIP aborts active VT cleanly");

    /* prefers-reduced-motion: reduce (CSS sets animation-duration: 0s) finishes immediately */
    req.viewport = make_vp(600, 400, true);
    req.mirror = &m_clean;
    req.sample_time_ms = 300.0;
    req.view_transition = &vtr;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    CHECK(!lp_native_frame_view_transition_active(frame),
          "prefers-reduced-motion: reduce (0s duration) finishes instantaneously");
    CHECK_NEAR(lp_native_frame_find(frame, 50)->style.opacity, 1.0f, 0.01f,
               "0s reduced-motion rebuilds clean final state without :active-view-transition");

    /* LP_NATIVE_MOTION_AT_REST skips VT */
    req.viewport = make_vp(600, 400, false);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.mirror = &m_clean2;
    req.sample_time_ms = 400.0;
    req.view_transition = &vtr;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    CHECK(!lp_native_frame_view_transition_active(frame) && lp_native_frame_view_transition_skipped(frame),
          "LP_NATIVE_MOTION_AT_REST skips VT cleanly");

    lp_native_frame_release(frame);
    lp_mirror_free(&m_clean);
    lp_mirror_free(&m_clean2);
    lp_mirror_free(&m_dup);
    lp_native_engine_release(eng);
}

static void test_author_keyframes_and_object_fit(const LpNativeStylesheet *sheet) {
    printf("--- [4] Author @keyframes + object-fit/object-position on ::view-transition-old/new ---\n");
    LpNativeEngine *eng = make_engine();

    LpViewMirror m_old, m_new;
    lp_mirror_init(&m_old); m_old.generation = 1;
    lp_fx_add_box(&m_old, 1, 0, "stage", "div");
    lp_fx_add_box(&m_old, 60, 1, "cover-old", "div"); /* 100x50 */

    lp_mirror_init(&m_new); m_new.generation = 2;
    lp_fx_add_box(&m_new, 1, 0, "stage", "div");
    lp_fx_add_box(&m_new, 60, 1, "cover-new", "div"); /* 100x200 */

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m_old;
    req.stylesheet = (LpNativeStylesheet *)sheet;
    req.viewport = make_vp(600, 400, false);
    req.sample_time_ms = 0.0;
    req.motion_policy = LP_NATIVE_MOTION_LIVE;

    LpNativeFrame *frame = NULL;
    LpNativeError err = {0};
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);

    LpViewTransitionRequest vtr = { .action = LP_VT_REQUEST_START };
    req.mirror = &m_new;
    req.sample_time_ms = 0.0;
    req.view_transition = &vtr;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);

    /* Tick to 100ms out of 200ms linear (50%) */
    req.sample_time_ms = 100.0;
    req.view_transition = NULL;
    assert(lp_native_frame_build(eng, &req, &frame, NULL, &err) == LP_NATIVE_READY);
    CHECK(lp_native_frame_view_transition_active(frame), "cover-box VT active at 50%");

    LpLayoutNode *vt_root = find_vt_root(lp_native_frame_document(frame));
    CHECK(vt_root && vt_root->host_child_count == 2, "2 groups (root + cover-box)");
    if (vt_root && vt_root->host_child_count == 2) {
        LpLayoutNode *g_cov = vt_root->host_children[1];
        /* Height interpolated 50 -> 200 at 50% == 125; width stays 100 */
        CHECK_NEAR(g_cov->width, 100.0f, 1.0f, "cover-box group width == 100");
        CHECK_NEAR(g_cov->height, 125.0f, 1.0f, "cover-box group height == 125");
        LpLayoutNode *p_cov = g_cov->host_children[0];
        LpLayoutNode *old_cov = p_cov->host_children[0];
        LpLayoutNode *new_cov = p_cov->host_children[1];
        /* Author keyframe slide-out translates old by -40px at 50% (-80px total) */
        CHECK_NEAR(old_cov->visual.tx, -40.0f, 1.5f, "author @keyframes slide-out translates ::view-transition-old");
        /* object-fit: cover on 100x50 snapshot inside 100x125 box -> scale = max(100/100, 125/50) = 2.5 */
        LpLayoutNode *old_wrap = old_cov->host_children[0];
        CHECK_NEAR(old_wrap->visual.sx, 2.5f, 0.05f, "object-fit: cover scales old snapshot by 2.5x");
        CHECK_NEAR(old_wrap->visual.sy, 2.5f, 0.05f, "object-fit: cover preserves aspect ratio (2.5y)");
        CHECK(!old_cov->overflow_override && old_cov->style.overflow_x == LP_OVERFLOW_VISIBLE,
              "object-fit: cover preserves default overflow: visible on ::view-transition-old");
        /* object-fit: contain on 100x200 snapshot inside 100x125 box -> scale = min(100/100, 125/200) = 0.625 */
        LpLayoutNode *new_wrap = new_cov->host_children[0];
        CHECK_NEAR(new_wrap->visual.sx, 0.625f, 0.02f, "object-fit: contain scales new snapshot by 0.625x");
        CHECK_NEAR(new_wrap->x, 18.75f, 0.5f, "object-position: 50% 50% centers contained snapshot horizontally");
    }

    lp_native_frame_release(frame);
    lp_mirror_free(&m_old);
    lp_mirror_free(&m_new);
    lp_native_engine_release(eng);
}

static void test_live_tailwind(const char *tw_lpcss_path) {
    printf("--- [5] Live Minified Tailwind CSS v4.3.5 Utilities (0 diagnostics) ---\n");
    LpNativeStylesheet *sheet = load_sheet(tw_lpcss_path);
    LpNativeEngine *eng = make_engine();

    LpViewMirror m;
    lp_mirror_init(&m);
    lp_fx_add_box(&m, 1, 0, "[view-transition-name:hero-card] [view-transition-class:vt-card]", "div");
    lp_fx_add_box(&m, 2, 0, "[view-transition-name:match-element]", "div");

    LpNativeFrameRequest req;
    memset(&req, 0, sizeof(req));
    req.mirror = &m;
    req.stylesheet = sheet;
    req.viewport = make_vp(600, 400, false);
    req.motion_policy = LP_NATIVE_MOTION_AT_REST;
    req.reject_unresolved_css = true;

    LpNativeFrame *frame = NULL;
    LpNativeFrameReport rep = {0};
    LpNativeError err = {0};
    LpNativeStatus st = lp_native_frame_build(eng, &req, &frame, &rep, &err);
    CHECK(st == LP_NATIVE_READY, "Tailwind v4.3.5 VT utilities build cleanly with reject_unresolved_css=true");
    CHECK(rep.unresolved_css_count == 0, "Tailwind v4.3.5 VT utilities produce 0 unresolved diagnostics");

    const LpLayoutNode *n1 = lp_native_frame_find(frame, 1);
    const LpLayoutNode *n2 = lp_native_frame_find(frame, 2);
    CHECK(n1 && n1->style.vt_props && n1->style.vt_props->name_kind == LP_VT_NAME_IDENT &&
          strcmp(n1->style.vt_props->name, "hero-card") == 0 &&
          n1->style.vt_props->class_count == 1 && strcmp(n1->style.vt_props->classes[0], "vt-card") == 0,
          "Tailwind [view-transition-name:hero-card] [view-transition-class:vt-card] resolved");
    CHECK(n2 && n2->style.vt_props && n2->style.vt_props->name_kind == LP_VT_NAME_MATCH_ELEMENT,
          "Tailwind [view-transition-name:match-element] resolved");

    lp_native_frame_release(frame);
    lp_mirror_free(&m);
    lp_native_engine_release(eng);
    lp_native_stylesheet_release(sheet);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <m9e_fixture.lpcss> <tw_m9e.lpcss>\n", argv[0]);
        return 2;
    }
    LpNativeStylesheet *sheet = load_sheet(argv[1]);
    test_props_supports_and_at_rule(sheet);
    test_transition_lifecycle_and_interpolation(sheet);
    test_skip_duplicates_and_reduced_motion(sheet);
    test_author_keyframes_and_object_fit(sheet);
    test_live_tailwind(argv[2]);
    lp_native_stylesheet_release(sheet);

    printf("\nM9e View Transitions Test Summary: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
