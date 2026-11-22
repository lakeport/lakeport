/* M5 Container Queries & Container Query Length Units test suite:
 * - Flag 2048 boolean grammar (or, comma-separated <container-condition>#,
 *   nested parens, compound not, per-branch container names, ch/rch units)
 * - Kleene 3-valued axis-eligibility semantics matching Chrome 156
 * - Container query length units (cqw, cqh, cqi, cqb, cqmin, cqmax) across
 *   nested size > inline-size containers, collapsed 0-height size containers,
 *   viewport fallback, calc/clamp/font-size/@property/@supports/gradients
 * - Container-units-only stylesheet (zero @container rules)
 * - Real Tailwind CSS v4 container query & cq* utility integration
 * - Pass-count optimization (eliminating redundant reporting pass on convergence)
 * - Fail-closed wire validation (truncation, unknown flag 4096, corrupt ops)
 */
#include "../layout_native.c"
#include "complete_element_fixture.h"
#include <assert.h>

static unsigned checks;
#define CK(v, msg) do { checks++; if (!(v)) { fprintf(stderr, "FAIL %s:%d: %s (%s)\n", __FILE__, __LINE__, msg, #v); exit(1); } } while (0)
#define CK_NEAR(a, b, eps, msg) do { float _a = (a), _b = (b); checks++; if (!isfinite(_a) || fabsf(_a - _b) > (eps)) { fprintf(stderr, "FAIL %s:%d: %s (got %.4f expected %.4f)\n", __FILE__, __LINE__, msg, _a, _b); exit(1); } } while (0)

static LpNativeStatus font_cb(void *ctx, const LpNativeFontRequest *r, LpNativeFontMetrics *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    *m = (LpNativeFontMetrics){ fs * 0.75f, fs * 0.25f , 0};
    return LP_NATIVE_READY;
}

static LpNativeStatus text_cb(void *ctx, const LpNativeTextRequest *r, LpNativeShapedText *m, LpNativeError *e) {
    (void)ctx; (void)e;
    float fs = r->font_css_px > 0.0f ? r->font_css_px : 16.0f;
    float w = (float)r->text.length * (fs * 0.5f);
    if (isfinite(r->max_width_css_px)) w = fminf(w, r->max_width_css_px);
    *m = (LpNativeShapedText){ w, fs, w, 1 };
    return LP_NATIVE_READY;
}

static void add_el(LpViewMirror *mirror, uint32_t id, uint32_t parent, const char *classes, LpDataTerm *content) {
    LpDataTerm *term = props(content, none()), *field = term->a;
    for (int i = 0; i < 6; i++) field = field->b;
    tf(field->a);
    field->a = R(s(classes), empty(), empty());
    LpElementValue *value = NULL;
    LpElementDecodeContext dc = {0};
    if (!lp_element_props_decode(&dc, term, &value)) {
        fprintf(stderr, "decode id %u: %s\n", id, dc.error);
        abort();
    }
    tf(term);
    LpReplyOp op = { .kind = LP_OP_CREATE_ELEMENT, .id = id, .element = value };
    assert(lp_mirror_apply_op(mirror, &op, NULL, 0));
    lp_element_value_free(value);
    if (parent) {
        LpMirrorNode *p = lp_mirror_get(mirror, parent);
        LpReplyOp place = { .kind = LP_OP_PLACE, .id = id, .has_parent = true, .parent = parent, .index = (uint32_t)p->child_count };
        assert(lp_mirror_apply_op(mirror, &place, NULL, 0));
    }
}

static void box(LpViewMirror *m, uint32_t id, uint32_t parent, const char *c) { add_el(m, id, parent, c, ct(3, 0, nat(0))); }

static const LpComputedStyle *st(const LpStyledDocument *d, int64_t id) {
    const LpLayoutNode *n = lp_styled_doc_find_by_id(d, id);
    CK(n != NULL, "node present");
    return &n->style;
}

static const LpLayoutNode *ln(const LpStyledDocument *d, int64_t id) {
    const LpLayoutNode *n = lp_styled_doc_find_by_id(d, id);
    CK(n != NULL, "node present");
    return n;
}

static size_t read_file(const char *path, uint8_t *buf, size_t cap) {
    FILE *f = fopen(path, "rb");
    CK(f != NULL, "open lpcss file");
    size_t n = fread(buf, 1, cap, f);
    fclose(f);
    CK(n > 0 && n < cap, "lpcss file non-empty");
    return n;
}

typedef struct { unsigned total, zoom, node_nonnull; } DiagCount;
static void diag_sink(const LpCssDiagnostic *d, void *ctx) {
    DiagCount *g = ctx;
    g->total++;
    if (d->property && !strcmp(d->property, "zoom")) g->zoom++;
    if (d->node != NULL) g->node_nonnull++;
}

int main(int argc, char **argv) {
    CK(argc == 4, "usage: test m5_container_queries.lpcss m5_cq_units_only.lpcss m5_tailwind_cq.lpcss");

    static uint8_t buf1[1 << 16], buf2[1 << 16], buf3[1 << 16];
    size_t n1 = read_file(argv[1], buf1, sizeof(buf1));
    size_t n2 = read_file(argv[2], buf2, sizeof(buf2));
    size_t n3 = read_file(argv[3], buf3, sizeof(buf3));

    LpCssStylesheet s1 = {0}, s2 = {0}, s3 = {0};
    char err[256] = {0};
    CK(lpcss_parse(buf1, n1, &s1, err, sizeof(err)), err);
    CK(s1.has_container_rules, "s1 marks container rules");
    CK(lpcss_parse(buf2, n2, &s2, err, sizeof(err)), err);
    CK(s2.has_container_rules, "units-only sheet marks has_container_rules from container-type");
    CK(lpcss_parse(buf3, n3, &s3, err, sizeof(err)), err);
    CK(s3.has_container_rules, "tailwind v4 sheet marks has_container_rules");

    /* 1. Wire fail-closed checks on flag-2048 payload */
    for (size_t cut = n1 - 1; cut + 80 > n1 && cut > 16; cut--) {
        LpCssStylesheet bad = {0};
        CK(!lpcss_parse(buf1, cut, &bad, err, sizeof(err)), "truncated flag-2048 sheet refused");
    }
    {
        uint8_t copy[1 << 16];
        memcpy(copy, buf1, n1);
        copy[7] |= 0x10; /* unknown flag 4096 */
        LpCssStylesheet bad = {0};
        CK(!lpcss_parse(copy, n1, &bad, err, sizeof(err)), "unknown flag 4096 refused");
    }

    LpNativeHostCallbacks cb = { .font_metrics = font_cb, .measure_text = text_cb };
    LpTextMeasurer *tm = lp_measurer_create_callbacks(&cb, 1.0f);
    CK(tm != NULL, "measurer created");
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);

    /* 2. Full M5 spec matrix (boolean grammar, axis eligibility, ch/rch, cq* units) */
    LpViewMirror m = {0};
    /* A: inline-size 400x200 (name=sidebar, font=24 => ch=12, rch=8) */
    box(&m, 1, 0, "c-inline-400");
    box(&m, 2, 1, "q-or q-or-axis q-comma-axis q-comma-named q-not-range q-not-or q-not-height q-nested q-ch-lo q-ch-hi q-rch-lo q-rch-hi");
    box(&m, 3, 1, "u-math u-supports");
    /* B: inline-size 300x200 (name=card, font=16 => ch=8, rch=8) */
    box(&m, 10, 0, "c-inline-300");
    box(&m, 11, 10, "q-or q-or-axis q-comma-axis q-comma-named q-not-range q-not-or q-not-height q-nested");
    box(&m, 12, 10, "u-basic");
    /* C: inline-size 250x200 (unnamed) */
    box(&m, 20, 0, "c-inline-250");
    box(&m, 21, 20, "q-or q-comma-named q-not-range q-not-or q-nested");
    /* D: inline-size 120x200 (unnamed) */
    box(&m, 30, 0, "c-inline-120");
    box(&m, 31, 30, "q-or q-not-range q-not-or q-nested");
    /* E: nested size(600x150) > inline-size(300x200) */
    box(&m, 40, 0, "c-size-600x150");
    box(&m, 41, 40, "c-inline-300");
    box(&m, 42, 41, "q-or-axis q-not-height");
    box(&m, 43, 41, "u-basic");
    /* F: collapsed auto-height size container (300x0) */
    box(&m, 50, 0, "c-size-zero");
    box(&m, 51, 50, "u-basic");
    /* G: size(300x50) */
    box(&m, 60, 0, "c-size-300x50");
    box(&m, 61, 60, "q-or-axis q-not-height");
    /* H: no ancestor container (viewport fallback 800x600) */
    box(&m, 70, 0, "plain-wrap");
    box(&m, 71, 70, "u-basic");

    LpStyledDocument doc = {0};
    LpNativeFrameReport rep = {0};
    LpNativeError nerr = {0};
    CK(lp_styled_doc_build_checked(&doc, &m, &s1, tm, vp, NULL, NULL, 0, NULL, true, &rep, &nerr) == LP_NATIVE_READY,
       "strict M5 build succeeds with zero diagnostics");
    CK(rep.diagnostic_count == 0 && rep.unresolved_css_count == 0, "strict M5 build has 0 diagnostics");

    /* Check A: inline-size 400 (sidebar, font=24 => ch=12, rch=8) */
    CK_NEAR(st(&doc, 2)->padding_left.px, 31.0f, 0.01f, "q-ch-lo wins last (30ch=360<=400 TRUE)");
    /* Wait: multiple classes on node 2 all set padding-left! Let's verify each query on dedicated nodes below. */
    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);

    /* Dedicated per-query nodes so every single padding-left rule is asserted independently! */
    memset(&m, 0, sizeof(m));
    /* A: inline-size 400x200 (sidebar, font=24 => ch=12, rch=8) */
    box(&m, 1, 0, "c-inline-400");
    box(&m, 2, 1, "q-or");
    box(&m, 3, 1, "q-or-axis");
    box(&m, 4, 1, "q-comma-axis");
    box(&m, 5, 1, "q-comma-named");
    box(&m, 6, 1, "q-not-range");
    box(&m, 7, 1, "q-not-or");
    box(&m, 8, 1, "q-not-height");
    box(&m, 9, 1, "q-nested");
    box(&m, 10, 1, "q-ch-lo q-ch-hi q-rch-lo q-rch-hi");
    box(&m, 11, 1, "u-math u-supports");

    /* B: inline-size 300x200 (card) */
    box(&m, 20, 0, "c-inline-300");
    box(&m, 21, 20, "q-or");
    box(&m, 22, 20, "q-or-axis");
    box(&m, 23, 20, "q-comma-axis");
    box(&m, 24, 20, "q-comma-named");
    box(&m, 25, 20, "q-not-range");
    box(&m, 26, 20, "q-not-or");
    box(&m, 27, 20, "q-not-height");
    box(&m, 28, 20, "q-nested");
    box(&m, 29, 20, "u-basic");

    /* C: inline-size 250x200 (unnamed) */
    box(&m, 30, 0, "c-inline-250");
    box(&m, 31, 30, "q-or");
    box(&m, 32, 30, "q-comma-named");
    box(&m, 33, 30, "q-not-range");
    box(&m, 34, 30, "q-not-or");
    box(&m, 35, 30, "q-nested");

    /* D: inline-size 120x200 (unnamed) */
    box(&m, 40, 0, "c-inline-120");
    box(&m, 41, 40, "q-or");
    box(&m, 42, 40, "q-not-range");
    box(&m, 43, 40, "q-not-or");
    box(&m, 44, 40, "q-nested");

    /* E: nested size(600x150) > inline-size(300x200) */
    box(&m, 50, 0, "c-size-600x150");
    box(&m, 51, 50, "c-inline-300");
    box(&m, 52, 51, "q-or-axis");
    box(&m, 53, 51, "q-not-height");
    box(&m, 54, 51, "u-basic");

    /* F: collapsed auto-height size container (300x0) */
    box(&m, 60, 0, "c-size-zero");
    box(&m, 61, 60, "u-basic");

    /* G: size(300x50) */
    box(&m, 70, 0, "c-size-300x50");
    box(&m, 71, 70, "q-or-axis");
    box(&m, 72, 70, "q-not-height");

    /* H: no ancestor container (viewport fallback 800x600) */
    box(&m, 80, 0, "plain-wrap");
    box(&m, 81, 80, "u-basic");

    memset(&doc, 0, sizeof(doc));
    CK(lp_styled_doc_build_checked(&doc, &m, &s1, tm, vp, NULL, NULL, 0, NULL, true, &rep, &nerr) == LP_NATIVE_READY,
       "dedicated M5 strict build succeeds");

    /* A: inline-size 400 (sidebar, font=24 => ch=12, rch=8) */
    CK_NEAR(st(&doc, 2)->padding_left.px, 11.0f, 0.01f, "A: (w>350) or (w<150) TRUE at 400");
    CK_NEAR(st(&doc, 3)->padding_left.px, 0.0f, 0.01f, "A: (w>100) or (h>100) FALSE on inline-size only (Kleene UNKNOWN)");
    CK_NEAR(st(&doc, 4)->padding_left.px, 15.0f, 0.01f, "A: (w>100), (h>100) TRUE on inline-size (branch 1 matches)");
    CK_NEAR(st(&doc, 5)->padding_left.px, 17.0f, 0.01f, "A: sidebar(w>=350), card(w>=280) TRUE via sidebar");
    CK_NEAR(st(&doc, 6)->padding_left.px, 19.0f, 0.01f, "A: not (200<=w<=350) TRUE at 400");
    CK_NEAR(st(&doc, 7)->padding_left.px, 0.0f, 0.01f, "A: not ((w>350) or (w<200)) FALSE at 400");
    CK_NEAR(st(&doc, 8)->padding_left.px, 0.0f, 0.01f, "A: not (h>100) FALSE on inline-size (not UNKNOWN = UNKNOWN)");
    CK_NEAR(st(&doc, 9)->padding_left.px, 29.0f, 0.01f, "A: nested @container TRUE at 400");
    CK_NEAR(st(&doc, 10)->padding_left.px, 31.0f, 0.01f, "A: 30ch (360px) <= 400 TRUE");
    CK_NEAR(st(&doc, 10)->padding_right.px, 0.0f, 0.01f, "A: 35ch (420px) <= 400 FALSE (uses container 24px ch=12, not root 8)");
    CK_NEAR(st(&doc, 10)->padding_top.px, 35.0f, 0.01f, "A: 45rch (360px) <= 400 TRUE");
    CK_NEAR(st(&doc, 10)->padding_bottom.px, 0.0f, 0.01f, "A: 55rch (440px) <= 400 FALSE");
    /* A: u-math (cqw=400): calc(20cqw+10px)=90px, clamp(12px,5cqw=20px,24px)=20px, --cq-pad:10cqw=40px, @supports=7px, gradient stops */
    CK_NEAR(st(&doc, 11)->width.px, 90.0f, 0.01f, "A: calc(20cqw + 10px) computed width = 90px");
    CK_NEAR(ln(&doc, 11)->width, 130.0f, 0.01f, "A: border-box width = 90px + 40px padding-left = 130px");
    CK_NEAR(st(&doc, 11)->font_size, 20.0f, 0.01f, "A: clamp(12px, 5cqw, 24px) = 20px");
    CK_NEAR(st(&doc, 11)->padding_left.px, 40.0f, 0.01f, "A: @property --cq-pad: 10cqw = 40px");
    CK_NEAR(st(&doc, 11)->margin_top.px, 7.0f, 0.01f, "A: @supports (width: 50cqw) TRUE");
    CK(st(&doc, 11)->has_gradient && st(&doc, 11)->precise_gradient != NULL, "A: gradient with cqw stops parsed");
    {
        LpPreparedGradient *pg = NULL;
        CK(lp_gradient_prepare(st(&doc, 11)->precise_gradient, 400.0, 40.0, &pg) == LP_VALUE_OK && pg != NULL,
           "A: prepare cqw gradient on 400x40");
        CK(lp_gradient_prepared_stop_count(pg) == 2, "A: cqw gradient has 2 stops");
        LpColorValue sc; double pos0 = -1.0, pos1 = -1.0;
        CK(lp_gradient_prepared_stop(pg, 0, &sc, &pos0) == LP_VALUE_OK, "A: read stop 0");
        CK(lp_gradient_prepared_stop(pg, 1, &sc, &pos1) == LP_VALUE_OK, "A: read stop 1");
        CK_NEAR((float)pos0, 0.25f, 0.001f, "A: gradient stop 0 = 25cqw / 400px = 0.25");
        CK_NEAR((float)pos1, 0.75f, 0.001f, "A: gradient stop 1 = 75cqw / 400px = 0.75");
        lp_gradient_prepared_free(pg);
    }

    /* B: inline-size 300x200 (card) in 800x600 viewport */
    CK_NEAR(st(&doc, 21)->padding_left.px, 0.0f, 0.01f, "B: (w>350) or (w<150) FALSE at 300");
    CK_NEAR(st(&doc, 22)->padding_left.px, 0.0f, 0.01f, "B: (w>100) or (h>100) FALSE on inline-size");
    CK_NEAR(st(&doc, 23)->padding_left.px, 15.0f, 0.01f, "B: (w>100), (h>100) TRUE on inline-size");
    CK_NEAR(st(&doc, 24)->padding_left.px, 17.0f, 0.01f, "B: sidebar(w>=350), card(w>=280) TRUE via card");
    CK_NEAR(st(&doc, 25)->padding_left.px, 0.0f, 0.01f, "B: not (200<=w<=350) FALSE at 300");
    CK_NEAR(st(&doc, 26)->padding_left.px, 21.0f, 0.01f, "B: not ((w>350) or (w<200)) TRUE at 300");
    CK_NEAR(st(&doc, 27)->padding_left.px, 0.0f, 0.01f, "B: not (h>100) FALSE on inline-size");
    CK_NEAR(st(&doc, 28)->padding_left.px, 0.0f, 0.01f, "B: nested @container FALSE at 300");
    /* B u-basic: inline-size(300x200), no outer size => cqw=300, cqh=600 (viewport height!) */
    CK_NEAR(st(&doc, 29)->width.px, 150.0f, 0.01f, "B: 50cqw = 150px");
    CK_NEAR(st(&doc, 29)->height.px, 300.0f, 0.01f, "B: 50cqh = 300px (viewport fallback when no size container)");
    CK_NEAR(st(&doc, 29)->padding_left.px, 30.0f, 0.01f, "B: 10cqi = 30px");
    CK_NEAR(st(&doc, 29)->padding_top.px, 60.0f, 0.01f, "B: 10cqb = 60px");
    CK_NEAR(st(&doc, 29)->margin_left.px, 75.0f, 0.01f, "B: 25cqmin = 75px");
    CK_NEAR(st(&doc, 29)->margin_right.px, 150.0f, 0.01f, "B: 25cqmax = 150px");

    /* C: inline-size 250 (unnamed) */
    CK_NEAR(st(&doc, 31)->padding_left.px, 0.0f, 0.01f, "C: or FALSE at 250");
    CK_NEAR(st(&doc, 32)->padding_left.px, 0.0f, 0.01f, "C: comma-named FALSE (unnamed)");
    CK_NEAR(st(&doc, 33)->padding_left.px, 0.0f, 0.01f, "C: not range FALSE at 250");
    CK_NEAR(st(&doc, 34)->padding_left.px, 21.0f, 0.01f, "C: not or TRUE at 250");
    CK_NEAR(st(&doc, 35)->padding_left.px, 29.0f, 0.01f, "C: nested @container TRUE at 250");

    /* D: inline-size 120 (unnamed) */
    CK_NEAR(st(&doc, 41)->padding_left.px, 11.0f, 0.01f, "D: or TRUE at 120 (<150)");
    CK_NEAR(st(&doc, 42)->padding_left.px, 19.0f, 0.01f, "D: not range TRUE at 120");
    CK_NEAR(st(&doc, 43)->padding_left.px, 0.0f, 0.01f, "D: not or FALSE at 120");
    CK_NEAR(st(&doc, 44)->padding_left.px, 0.0f, 0.01f, "D: nested @container FALSE at 120 (outer >=200 fails)");

    /* E: nested size(600x150) > inline-size(300x200) */
    CK_NEAR(st(&doc, 52)->padding_left.px, 13.0f, 0.01f, "E: (w>100) or (h>100) skips inline-size, selects outer size(600x150) => TRUE");
    CK_NEAR(st(&doc, 53)->padding_left.px, 0.0f, 0.01f, "E: not (h>100) selects outer size(600x150), h=150>100 => FALSE");
    /* E u-basic: independent per-axis container lookup! cqw=300 (inner inline-size), cqh=150 (outer size)! */
    CK_NEAR(st(&doc, 54)->width.px, 150.0f, 0.01f, "E: 50cqw = 150px (inner inline-size 300)");
    CK_NEAR(st(&doc, 54)->height.px, 75.0f, 0.01f, "E: 50cqh = 75px (outer size 150)");
    CK_NEAR(st(&doc, 54)->margin_left.px, 37.5f, 0.01f, "E: 25cqmin = 37.5px (min(300,150)*0.25)");
    CK_NEAR(st(&doc, 54)->margin_right.px, 75.0f, 0.01f, "E: 25cqmax = 75px (max(300,150)*0.25)");

    /* F: collapsed auto-height size container (300x0): 50cqh MUST be 0px, NOT viewport fallback! */
    CK_NEAR(ln(&doc, 60)->height, 0.0f, 0.01f, "F: size container auto height collapses to 0");
    CK_NEAR(st(&doc, 61)->width.px, 150.0f, 0.01f, "F: 50cqw = 150px");
    CK_NEAR(st(&doc, 61)->height.px, 0.0f, 0.01f, "F: 50cqh = 0px (NOT viewport fallback!)");
    CK_NEAR(st(&doc, 61)->margin_left.px, 0.0f, 0.01f, "F: 25cqmin = 0px");
    CK_NEAR(st(&doc, 61)->margin_right.px, 75.0f, 0.01f, "F: 25cqmax = 75px");

    /* G: size(300x50) */
    CK_NEAR(st(&doc, 71)->padding_left.px, 13.0f, 0.01f, "G: (w>100) or (h>100) TRUE on size(300x50)");
    CK_NEAR(st(&doc, 72)->padding_left.px, 23.0f, 0.01f, "G: not (h>100) TRUE on size(300x50) (h=50<=100)");

    /* H: no ancestor container -> viewport fallback 800x600 */
    CK_NEAR(st(&doc, 81)->width.px, 400.0f, 0.01f, "H: 50cqw = 400px (viewport fallback)");
    CK_NEAR(st(&doc, 81)->height.px, 300.0f, 0.01f, "H: 50cqh = 300px (viewport fallback)");
    CK_NEAR(st(&doc, 81)->margin_left.px, 150.0f, 0.01f, "H: 25cqmin = 150px");
    CK_NEAR(st(&doc, 81)->margin_right.px, 200.0f, 0.01f, "H: 25cqmax = 200px");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);

    /* 3. Container-units-only stylesheet (zero @container rules) + Pass-count optimization assertions */
    {
        /* 3a: 0 containers in DOM -> 1 pass even though sheet has container rules! */
        LpViewMirror m0 = {0};
        box(&m0, 1, 0, "kid");
        LpStyledDocument d0 = {0};
        CK(lp_styled_doc_build_checked(&d0, &m0, &s2, tm, vp, NULL, NULL, 0, NULL, true, &rep, &nerr) == LP_NATIVE_READY,
           "0-container DOM with units-only sheet succeeds");
        CK(g_lp_last_container_passes == 1, "0-container DOM takes exactly 1 pass (no redundant pass)");
        CK_NEAR(st(&d0, 1)->width.px, 400.0f, 0.01f, "0-container DOM falls back to 50% of 800px viewport");
        CK_NEAR(ln(&d0, 1)->width, 480.0f, 0.01f, "0-container border-box = 400 + 80 padding-left");
        lp_styled_doc_free(&d0);
        lp_mirror_free(&m0);

        /* 3b: 1-level container with units-only sheet -> 2 passes (Pass 0 discovers 400px, Pass 1 converges & commits!) */
        LpViewMirror m1 = {0};
        box(&m1, 1, 0, "box");
        box(&m1, 2, 1, "kid");
        LpStyledDocument d1 = {0};
        CK(lp_styled_doc_build_checked(&d1, &m1, &s2, tm, vp, NULL, NULL, 0, NULL, true, &rep, &nerr) == LP_NATIVE_READY,
           "1-level container units-only build succeeds");
        CK(g_lp_last_container_passes == 2, "1-level container converges in 2 passes (eliminated redundant 3rd pass)");
        CK_NEAR(st(&d1, 2)->width.px, 200.0f, 0.01f, "units-only sheet: 50cqw inside 400px container = 200px");
        CK_NEAR(ln(&d1, 2)->width, 240.0f, 0.01f, "units-only sheet: border-box = 200 + 40 padding-left");
        CK_NEAR(st(&d1, 2)->padding_left.px, 40.0f, 0.01f, "units-only sheet: 10cqi = 40px");
        lp_styled_doc_free(&d1);
        lp_mirror_free(&m1);

        /* 3c: Diagnostic replay on converged 1-level container -> 2 passes, exact 1 diagnostic, non-NULL live d->node! */
        LpViewMirror md = {0};
        box(&md, 1, 0, "c-inline-400");
        box(&md, 2, 1, "q-or diag-node");
        LpStyledDocument dd = {0};
        DiagCount dc = {0};
        LpCssDiagnosticOptions dopts = { diag_sink, &dc, "m5-test" };
        CK(lp_styled_doc_build_checked(&dd, &md, &s1, tm, vp, NULL, NULL, 0, &dopts, false, &rep, &nerr) == LP_NATIVE_READY,
           "permissive diagnostic replay build succeeds");
        CK(g_lp_last_container_passes == 2, "permissive 1-level build with diagnostics still takes only 2 passes");
        CK(dc.zoom == 1 && dc.total == rep.diagnostic_count && dc.node_nonnull == dc.total,
           "buffered diagnostic replay delivers exact count with live d->node");
        lp_styled_doc_free(&dd);

        /* 3d: Strict mode refuses frame with unresolved diagnostic (zoom) and leaves doc empty */
        memset(&dd, 0, sizeof(dd));
        DiagCount dc_strict = {0};
        LpCssDiagnosticOptions sopts = { diag_sink, &dc_strict, "m5-strict" };
        CK(lp_styled_doc_build_checked(&dd, &md, &s1, tm, vp, NULL, NULL, 0, &sopts, true, &rep, &nerr) == LP_NATIVE_CSS_POLICY_REJECTED,
           "strict mode still refuses frame with zoom diagnostic");
        CK(dd.root == NULL && dd.all_nodes == NULL && dc_strict.zoom == 1, "strict refusal cleans doc and reports diagnostic");
        lp_mirror_free(&md);
    }

    /* 4. Real Tailwind CSS v4 container queries & cq* length units */
    {
        LpViewMirror tw = {0};
        /* Narrow 200px container: @max-[240px]:mr-3 (12px), p-2 (8px), w-[50cqw]=100px, text-[5cqw]=10px, pl-[10cqi]=20px */
        box(&tw, 1, 0, "@container w-[200px] h-[200px]");
        box(&tw, 2, 1, "p-2 @sm:p-4 @md:p-6 @lg:p-8 @min-[320px]:ml-5 @max-[240px]:mr-3 @md/sidebar:pt-7 w-[50cqw] text-[5cqw] pl-[10cqi]");
        /* Medium 400px unnamed container: @sm (384px) => p-4 (16px), @min-[320px]:ml-5 (20px), @md (448px) FALSE, w-[50cqw]=200px, text-[5cqw]=20px */
        box(&tw, 3, 0, "@container w-[400px] h-[200px]");
        box(&tw, 4, 3, "p-2 @sm:p-4 @md:p-6 @lg:p-8 @min-[320px]:ml-5 @max-[240px]:mr-3 @md/sidebar:pt-7 w-[50cqw] text-[5cqw] pl-[10cqi]");
        /* Wide 480px named sidebar container: @md (448px) => p-6 (24px), @md/sidebar:pt-7 (28px), @lg (512px) FALSE, w-[50cqw]=240px, text-[5cqw]=24px */
        box(&tw, 5, 0, "@container/sidebar w-[480px] h-[200px]");
        box(&tw, 6, 5, "p-2 @sm:p-4 @md:p-6 @lg:p-8 @min-[320px]:ml-5 @max-[240px]:mr-3 @md/sidebar:pt-7 w-[50cqw] text-[5cqw] pl-[10cqi]");

        LpStyledDocument dtw = {0};
        CK(lp_styled_doc_build_checked(&dtw, &tw, &s3, tm, vp, NULL, NULL, 0, NULL, false, &rep, &nerr) == LP_NATIVE_READY,
           "real Tailwind v4 container query build succeeds");
        CK(g_lp_last_container_passes == 2, "real Tailwind v4 container query build converges in 2 passes");

        /* Narrow 200px */
        CK_NEAR(st(&dtw, 2)->padding_top.px, 8.0f, 0.01f, "TW 200px: p-2 = 8px");
        CK_NEAR(st(&dtw, 2)->margin_right.px, 12.0f, 0.01f, "TW 200px: @max-[240px]:mr-3 = 12px");
        CK_NEAR(st(&dtw, 2)->margin_left.px, 0.0f, 0.01f, "TW 200px: @min-[320px]:ml-5 FALSE");
        CK_NEAR(ln(&dtw, 2)->width, 100.0f, 0.01f, "TW 200px: w-[50cqw] = 100px");
        CK_NEAR(st(&dtw, 2)->font_size, 10.0f, 0.01f, "TW 200px: text-[5cqw] = 10px");
        CK_NEAR(st(&dtw, 2)->padding_left.px, 20.0f, 0.01f, "TW 200px: pl-[10cqi] = 20px");

        /* Medium 400px */
        CK_NEAR(st(&dtw, 4)->padding_top.px, 16.0f, 0.01f, "TW 400px: @sm:p-4 = 16px");
        CK_NEAR(st(&dtw, 4)->margin_left.px, 20.0f, 0.01f, "TW 400px: @min-[320px]:ml-5 = 20px");
        CK_NEAR(st(&dtw, 4)->margin_right.px, 0.0f, 0.01f, "TW 400px: @max-[240px]:mr-3 FALSE");
        CK_NEAR(ln(&dtw, 4)->width, 200.0f, 0.01f, "TW 400px: w-[50cqw] = 200px");
        CK_NEAR(st(&dtw, 4)->font_size, 20.0f, 0.01f, "TW 400px: text-[5cqw] = 20px");

        /* Wide 480px named sidebar */
        CK_NEAR(st(&dtw, 6)->padding_bottom.px, 24.0f, 0.01f, "TW 480px sidebar: @md:p-6 = 24px");
        CK_NEAR(st(&dtw, 6)->padding_top.px, 28.0f, 0.01f, "TW 480px sidebar: @md/sidebar:pt-7 = 28px");
        CK_NEAR(ln(&dtw, 6)->width, 240.0f, 0.01f, "TW 480px sidebar: w-[50cqw] = 240px");
        CK_NEAR(st(&dtw, 6)->font_size, 24.0f, 0.01f, "TW 480px sidebar: text-[5cqw] = 24px");

        lp_styled_doc_free(&dtw);
        lp_mirror_free(&tw);
    }

    lp_measurer_destroy_callbacks(tm);
    lpcss_stylesheet_free(&s1);
    lpcss_stylesheet_free(&s2);
    lpcss_stylesheet_free(&s3);
    printf("PASS M5 container queries & cq units checks=%u\n", checks);
    return 0;
}
