/*
 * M8o CSS Values & Units Level 5 Unit + Live Tailwind CSS v4.3.5 Test Suite
 * Tests:
 *   1. if() inline conditionals (style(), media(), supports(), else, compound boolean,
 *      nested if(), cycles, IACVT, inheritance, @property typed, shorthands, calc()).
 *   2. Typed attr() across all CSS properties (unit, %, em on own font-size, type(<syntax>),
 *      raw-string/string/omitted, missing vs present empty, fallbacks, IACVT, pseudo-element,
 *      M8c content: attr() preservation, Lean-wire stripped data- keys).
 *   3. sibling-index() & sibling-count() (bare integers, calc(), colors, times, grid lines,
 *      column-count, text-node skipping, display:none inclusion, pseudo-element, root,
 *      unregistered custom prop inheritance).
 *   4. @supports validation for Values 5 (positive & negative cases).
 *   5. Live minified Tailwind CSS v4.3.5 arbitrary Values 5 utilities with 0 diagnostics.
 */
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lpcss_native.h"
#include "lp2_wire_native.h"

static uint8_t *read_file_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    assert(fseek(f, 0, SEEK_END) == 0);
    long sz = ftell(f);
    assert(sz >= 0);
    assert(fseek(f, 0, SEEK_SET) == 0);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    assert(buf != NULL);
    if (sz > 0) assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    buf[sz] = 0;
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); g_fail++; } \
} while (0)

#define CHECK_NEAR(a, b, eps, msg) CHECK(fabsf((float)(a) - (float)(b)) <= (eps), msg)

static void diag_counter(const LpCssDiagnostic *ev, void *ctx) {
    fprintf(stderr, "[diag] code=%d phase=%u prop=%s val=%s\n",
            (int)ev->code, (unsigned)ev->phase,
            ev->property ? ev->property : "(null)",
            ev->value ? ev->value : "(null)");
    int *cnt = (int *)ctx;
    (*cnt)++;
}

static const char *find_custom(const LpComputedStyle *cs, const char *key) {
    for (size_t i = 0; i < cs->custom.count; i++) {
        if (strcmp(cs->custom.entries[i].key, key) == 0) return cs->custom.entries[i].val;
    }
    return NULL;
}

static LpAttributeAvailability test_std_attr_query(const LpStyleQueryNode *node, const char *name,
                                                   const char **out_val, size_t *out_len, void *ctx) {
    (void)node; (void)name; (void)out_val; (void)out_len; (void)ctx;
    return LP_ATTRIBUTE_ABSENT;
}

typedef struct {
    LpNodeStyle rec;
    char cls_buf[512];
    char *cls_ptrs[32];
} TestNodeRec;

static LpStyleQueryNode make_node(TestNodeRec *tr, const char *cls,
                                  LpKeyVal *attrs, size_t attr_count,
                                  LpKeyVal *vars, size_t var_count,
                                  const LpStyleQueryNode *parent,
                                  const LpStyleQueryNode **children, size_t child_count) {
    memset(tr, 0, sizeof(*tr));
    if (cls && cls[0]) {
        size_t len = strlen(cls);
        assert(len < sizeof(tr->cls_buf));
        memcpy(tr->cls_buf, cls, len + 1);
        tr->rec.class_name = (char *)cls;
        char *p = tr->cls_buf;
        while (*p) {
            while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
            if (!*p) break;
            assert(tr->rec.class_count < 32);
            tr->cls_ptrs[tr->rec.class_count++] = p;
            while (*p && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r') p++;
            if (*p) *p++ = '\0';
        }
        tr->rec.classes = tr->cls_ptrs;
    }
    tr->rec.attrs = attrs;
    tr->rec.attr_count = attr_count;
    tr->rec.vars = vars;
    tr->rec.var_count = var_count;

    LpStyleQueryNode q;
    memset(&q, 0, sizeof(q));
    q.tag_kind = LP_TAG_KIND_DIV;
    q.record = &tr->rec;
    q.style_parent = parent;
    q.children = children;
    q.child_count = child_count;
    q.standard_attribute_query = test_std_attr_query;
    return q;
}

static void run_m8o_cases(const LpCssStylesheet *sheet) {
    LpViewport vp_wide_light = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpViewport vp_narrow_dark = lp_viewport_make(400.0f, 700.0f, 1.0f, 1.0f, true);

    /* ---- Section 1: if() inline conditionals ---- */
    {
        TestNodeRec r_a, r_b, r_c, r_noelse, r_empty, r_p, r_ch, r_cyc, r_untaken;
        LpStyleQueryNode n_a = make_node(&r_a, "if-style-a", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_b = make_node(&r_b, "if-style-b", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_c = make_node(&r_c, "if-style-c", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_noelse = make_node(&r_noelse, "if-no-else", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_empty = make_node(&r_empty, "if-empty-branch", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_cyc = make_node(&r_cyc, "if-cycle", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_untaken = make_node(&r_untaken, "if-untaken", NULL, 0, NULL, 0, NULL, NULL, 0);

        LpComputedStyle cs;
        lpcss_cascade_compute(sheet, &n_a, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 100.0f) < 0.01f, "if(style(--v: a)) -> 100px");
        CHECK(cs.background_color == 0xFFEF4444u, "if(style(--v: a)) bg -> #ef4444");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_b, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 150.0f) < 0.01f, "if(style(--v: b)) -> 150px");
        CHECK(cs.background_color == 0xFF10B981u, "if(style(--v: b)) bg -> #10b981");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_c, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 50.0f) < 0.01f, "if(else) -> 50px");
        CHECK(cs.background_color == 0xFF3B82F6u, "if(else) bg -> #3b82f6");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_noelse, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_AUTO, "if() no matching branch -> IACVT (auto, not 99px fallback)");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_empty, NULL, vp_wide_light, &cs);
        CHECK(cs.background_color == 0x00000000u, "if() empty winning branch on non-custom prop -> IACVT transparent");
        lp_computed_style_free(&cs);

        /* Parent custom prop if() evaluated on parent, inherited by child */
        LpStyleQueryNode n_p = make_node(&r_p, "if-inh-parent", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_ch = make_node(&r_ch, "if-inh-child", NULL, 0, NULL, 0, &n_p, NULL, 0);
        LpComputedStyle cs_p, cs_ch;
        lpcss_cascade_compute(sheet, &n_p, NULL, vp_wide_light, &cs_p);
        lpcss_cascade_compute(sheet, &n_ch, &cs_p, vp_wide_light, &cs_ch);
        CHECK(cs_ch.width.kind == LP_LEN_VALUE && fabsf(cs_ch.width.px - 120.0f) < 0.01f,
              "if() inside parent --c evaluated on parent (120px inherited despite child --a: 2)");
        CHECK(cs_ch.height.kind == LP_LEN_VALUE && fabsf(cs_ch.height.px - 44.0f) < 0.01f,
              "if(style(--a: 2)) on child queries child's own --a (44px)");
        lp_computed_style_free(&cs_ch);
        lp_computed_style_free(&cs_p);

        /* Self-cycle & mutual cycle -> IACVT */
        lpcss_cascade_compute(sheet, &n_cyc, NULL, vp_wide_light, &cs);
        CHECK(find_custom(&cs, "--self") == NULL, "self-cyclic --self: if(style(--self: 1): ...) -> guaranteed-invalid");
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 33.0f) < 0.01f, "var(--self, 33px) uses fallback on cycle");
        CHECK(find_custom(&cs, "--m1") == NULL && find_custom(&cs, "--m2") == NULL, "mutual cycle via if(style()) -> guaranteed-invalid");
        lp_computed_style_free(&cs);

        /* Untaken branch with missing var(--missing) does not fail */
        lpcss_cascade_compute(sheet, &n_untaken, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 77.0f) < 0.01f, "untaken branch with missing var() succeeds");
        lp_computed_style_free(&cs);
    }

    /* media(), supports(), compound, nested, calc(), shorthands, @property typed */
    {
        TestNodeRec r_m, r_s, r_comp, r_nest, r_sh, r_reg, r_trail;
        LpStyleQueryNode n_m = make_node(&r_m, "if-media", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_s = make_node(&r_s, "if-supports", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_comp = make_node(&r_comp, "if-compound", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_nest = make_node(&r_nest, "if-nested", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_sh = make_node(&r_sh, "if-shorthand", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_reg = make_node(&r_reg, "if-reg", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_trail = make_node(&r_trail, "if-trailing-semi", NULL, 0, NULL, 0, NULL, NULL, 0);

        LpComputedStyle cs;
        lpcss_cascade_compute(sheet, &n_m, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 240.0f) < 0.01f, "if(media(width >= 600px)) at 800px -> 240px");
        CHECK(cs.background_color == 0xFFF8FAFCu, "if(media(prefers-color-scheme: dark)) in light -> #f8fafc");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 60.0f) < 0.01f, "if(media(orientation: portrait)) in 800x600 -> else 60px");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_m, NULL, vp_narrow_dark, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 120.0f) < 0.01f, "if(media(width >= 600px)) at 400px -> 120px");
        CHECK(cs.background_color == 0xFF0F172Au, "if(media(prefers-color-scheme: dark)) in dark -> #0f172a");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 90.0f) < 0.01f, "if(media(orientation: portrait)) in 400x700 -> 90px");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_s, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 111.0f) < 0.01f, "if(supports(display: grid)) -> 111px");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 222.0f) < 0.01f, "if(supports(selector(:has(> div)))) -> 222px");
        CHECK(cs.background_color == 0xFF22C55Eu, "if(supports(foo-bar: baz)) -> else #22c55e");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_comp, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 180.0f) < 0.01f, "if(media(...) and supports(...)) -> 180px");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 72.0f) < 0.01f, "if(style((--a: 1) and (--b: 2))) -> 72px");
        CHECK(cs.background_color == 0xFF6366F1u, "if(style(not (--a: 9))) -> #6366f1");
        CHECK_NEAR(cs.opacity, 0.75f, 0.01f, "if((style(--a: 9) or style(--b: 2)) and media(width >= 600px)) -> 0.75");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_nest, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 135.0f) < 0.01f, "nested if() + calc(if(...) + 35px) -> 135px");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 64.0f) < 0.01f, "var(--missing, if(...)) -> 64px");
        CHECK(cs.background_color == 0xFFF59E0Bu, "style(--a: var(--target)) -> #f59e0b");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_sh, NULL, vp_wide_light, &cs);
        CHECK_NEAR(cs.padding_top.px, 20.0f, 0.01f, "partial shorthand padding top via if() -> 20px");
        CHECK_NEAR(cs.padding_right.px, 12.0f, 0.01f, "partial shorthand padding right -> 12px");
        CHECK_NEAR(cs.margin_top.px, 8.0f, 0.01f, "full shorthand margin via if() -> 8px");
        CHECK_NEAR(cs.margin_left.px, 16.0f, 0.01f, "full shorthand margin left via if() -> 16px");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_reg, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 88.0f) < 0.01f,
              "if(style(--reg-len: 16px)) matches @property <length> set to 1rem -> 88px");
        lp_computed_style_free(&cs);

        lpcss_cascade_compute(sheet, &n_trail, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 44.0f) < 0.01f, "if(else: 44px;) trailing semicolon -> 44px");
        lp_computed_style_free(&cs);
    }

    /* ---- Section 2: Typed attr() across all CSS properties ---- */
    {
        LpKeyVal attrs_ok[] = {
            { "data-w", "120" },
            { "h", "48" }, /* Lean-wire stripped data- key */
            { "data-p", "50" },
            { "data-e", "3" },
            { "data-rot", "45" },
            { "data-op", "0.4" },
            { "data-z", "7" },
            { "data-c", "#e11d48" },
            { "data-okc", "oklch(0.6 0.2 260)" },
            { "data-len", "3em" },
            { "data-dir", "column" },
            { "data-empty", "" },
            { "data-badnum", "abc" },
            { "data-badint", "3.5" },
            { "data-badcol", "notacolor" },
            { "data-label", "Hello" },
            { "data-inject", "var(--secret)" },
        };
        TestNodeRec r_ok, r_miss;
        LpStyleQueryNode n_ok = make_node(&r_ok, "attr-all", attrs_ok, sizeof(attrs_ok)/sizeof(attrs_ok[0]), NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_miss = make_node(&r_miss, "attr-miss", NULL, 0, NULL, 0, NULL, NULL, 0);

        LpComputedStyle cs;
        lpcss_cascade_compute(sheet, &n_ok, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 120.0f) < 0.01f, "attr(data-w px) -> 120px");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 48.0f) < 0.01f, "attr(data-h px) via stripped key 'h' -> 48px");
        CHECK(cs.min_width.kind == LP_LEN_VALUE && fabsf(cs.min_width.pct - 50.0f) < 0.01f, "attr(data-p %) -> 50%");
        CHECK(cs.max_width.kind == LP_LEN_VALUE && fabsf(cs.max_width.px - 60.0f) < 0.01f, "attr(data-e em) on font-size:20px -> 60px");
        CHECK(cs.padding_left.kind == LP_LEN_VALUE && fabsf(cs.padding_left.px - 60.0f) < 0.01f, "attr(data-len type(<length>)) '3em' on font-size:20px -> 60px");
        CHECK(cs.margin_top.kind == LP_LEN_VALUE && fabsf(cs.margin_top.px - 250.0f) < 0.01f, "calc(attr(data-w px) * 2 + 10px) -> 250px");
        CHECK(cs.margin_bottom.kind == LP_LEN_VALUE && fabsf(cs.margin_bottom.px - 42.0f) < 0.01f, "attr(data-badnum px, 42px) fallback -> 42px");
        CHECK(cs.margin_left.kind == LP_LEN_VALUE && fabsf(cs.margin_left.px - 28.0f) < 0.01f, "attr(data-w bogusunit, 28px) fallback -> 28px");
        CHECK_NEAR(cs.opacity, 0.4f, 0.01f, "attr(data-op type(<number>)) -> 0.4");
        CHECK(!cs.z_index_auto && cs.z_index == 7, "attr(data-z type(<integer>)) -> 7");
        CHECK(cs.order == 5, "attr(data-badint type(<integer>), 5) fallback -> 5");
        CHECK(cs.background_color == 0xFFE11D48u, "attr(data-c type(<color>)) -> #e11d48");
        CHECK(cs.color == 0xFF112233u, "attr(data-badcol type(<color>), #112233) fallback -> #112233");
        CHECK(cs.flex_direction == LP_FLEX_COLUMN, "attr(data-dir type(row | column)) -> column");
        CHECK(cs.transform.count == 1 &&
              cs.transform.ops[0].kind == LP_TF_ROTATE && fabsf(cs.transform.ops[0].deg - 45.0f) < 0.01f,
              "transform: rotate(attr(data-rot deg)) -> 45deg");
        const char *emp_s = find_custom(&cs, "--emp");
        CHECK(emp_s && strcmp(emp_s, "\"\"") == 0, "attr(data-empty raw-string, \"fb\") with present empty attr -> \"\" (not fb)");
        const char *inj_s = find_custom(&cs, "--inj");
        CHECK(inj_s && strcmp(inj_s, "\"var(--secret)\"") == 0, "attr(data-inject raw-string) does not expand var() inside attr value");
        lp_computed_style_free(&cs);

        /* Missing attributes: omitted type -> "", explicit raw-string/px without fallback -> IACVT */
        lpcss_cascade_compute(sheet, &n_miss, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_AUTO, "attr(data-w px) missing w/o fallback -> IACVT auto");
        CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 36.0f) < 0.01f, "attr(data-h px, 36px) missing -> 36px");
        const char *om_s = find_custom(&cs, "--omitted");
        CHECK(om_s && strcmp(om_s, "\"\"") == 0, "attr(data-none) omitted type w/o fallback -> \"\"");
        CHECK(find_custom(&cs, "--explicit-miss") == NULL, "attr(data-none raw-string) missing w/o fallback -> guaranteed-invalid");
        lp_computed_style_free(&cs);

        /* Pseudo-element ::before reads originating element attrs AND preserves M8c LP_CONTENT_ITEM_ATTR */
        LpStyleQueryNode n_before;
        memset(&n_before, 0, sizeof(n_before));
        n_before.tag_kind = LP_TAG_KIND_DIV;
        n_before.pseudo_flags = LP_PSEUDO_BEFORE;
        n_before.record = n_ok.record;
        n_before.suppress_inline_vars = true;
        n_before.originating_element = &n_ok;
        n_before.style_parent = &n_ok;
        n_before.standard_attribute_query = test_std_attr_query;
        lpcss_cascade_compute(sheet, &n_before, NULL, vp_wide_light, &cs);
        CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 120.0f) < 0.01f, "::before width: attr(data-w px) reads originating element");
        CHECK(cs.content_val.mode == LP_CONTENT_LIST && cs.content_val.item_count == 1 &&
              cs.content_val.items[0].kind == LP_CONTENT_ITEM_ATTR &&
              strcmp(cs.content_val.items[0].text, "data-label") == 0,
              "::before content: attr(data-label raw-string, \"fb\") preserves M8c LP_CONTENT_ITEM_ATTR");
        lp_computed_style_free(&cs);
    }

    /* ---- Section 3: sibling-index() & sibling-count() ---- */
    {
        TestNodeRec r_par, r_c1, r_txt, r_c2, r_c3, r_c4, r_root;
        LpStyleQueryNode n_par = make_node(&r_par, "sib-parent", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpStyleQueryNode n_c1 = make_node(&r_c1, "sib-item", NULL, 0, NULL, 0, &n_par, NULL, 0);
        LpStyleQueryNode n_txt;
        memset(&n_txt, 0, sizeof(n_txt));
        n_txt.tag_kind = LP_TAG_KIND_RAW_TEXT;
        memset(&r_txt, 0, sizeof(r_txt));
        n_txt.record = &r_txt.rec;
        n_txt.style_parent = &n_par;
        n_txt.standard_attribute_query = test_std_attr_query;
        LpStyleQueryNode n_c2 = make_node(&r_c2, "sib-item sib-hidden", NULL, 0, NULL, 0, &n_par, NULL, 0);
        LpStyleQueryNode n_c3 = make_node(&r_c3, "sib-item", NULL, 0, NULL, 0, &n_par, NULL, 0);
        LpStyleQueryNode n_c4 = make_node(&r_c4, "sib-item", NULL, 0, NULL, 0, &n_par, NULL, 0);

        const LpStyleQueryNode *kids[5] = { &n_c1, &n_txt, &n_c2, &n_c3, &n_c4 };
        n_par.children = kids;
        n_par.child_count = 5;

        LpComputedStyle cs_par, cs1, cs3, cs4;
        lpcss_cascade_compute(sheet, &n_par, NULL, vp_wide_light, &cs_par);
        lpcss_cascade_compute(sheet, &n_c1, &cs_par, vp_wide_light, &cs1);
        lpcss_cascade_compute(sheet, &n_c3, &cs_par, vp_wide_light, &cs3);
        lpcss_cascade_compute(sheet, &n_c4, &cs_par, vp_wide_light, &cs4);

        /* 4 element siblings (text node ignored, display:none n_c2 counted!) */
        CHECK(cs1.width.kind == LP_LEN_VALUE && fabsf(cs1.width.px - 30.0f) < 0.01f, "sib[1/4] width: calc(sibling-index()*30px) -> 30px");
        CHECK(cs3.width.kind == LP_LEN_VALUE && fabsf(cs3.width.px - 90.0f) < 0.01f, "sib[3/4] width (skipping text, counting display:none) -> 90px");
        CHECK(cs4.width.kind == LP_LEN_VALUE && fabsf(cs4.width.px - 120.0f) < 0.01f, "sib[4/4] width -> 120px");
        CHECK_NEAR(cs1.opacity, 0.25f, 0.01f, "sib[1/4] opacity: calc(sibling-index()/sibling-count()) -> 0.25");
        CHECK_NEAR(cs3.opacity, 0.75f, 0.01f, "sib[3/4] opacity -> 0.75");
        CHECK(!cs3.z_index_auto && cs3.z_index == 3, "sib[3/4] z-index: sibling-index() -> 3");
        CHECK(cs3.order == 4, "sib[3/4] order: sibling-count() -> 4");
        CHECK(cs3.column_count == 4, "sib[3/4] column-count: sibling-count() -> 4");
        CHECK(cs3.grid_col_start == 3, "sib[3/4] grid-column-start: sibling-index() -> 3");
        CHECK(cs3.grid_row_span == 3, "sib[3/4] grid-row: span sibling-index() -> span 3");
        CHECK(cs3.height.kind == LP_LEN_VALUE && fabsf(cs3.height.px - 75.0f) < 0.01f,
              "unregistered parent --idx: sibling-index() evaluates on child (3 * 25px = 75px)");
        CHECK_NEAR(cs3.anim_delay_ms, 200.0f, 0.5f, "animation-delay: calc((sibling-index() - 1) * 100ms) -> 200ms");
        CHECK_NEAR(cs3.anim_duration_ms, 1000.0f, 0.5f, "animation-duration: calc(sibling-count() * 0.25s) -> 1000ms");
        /* Color with sibling-index(): rgb(calc(sibling-index() * 50) 0 0) -> R=150 for sib 3 */
        CHECK(((cs3.background_color >> 16) & 0xFFu) == 150u, "bg rgb(calc(sibling-index()*50) 0 0) -> R=150");

        /* Pseudo-element ::before on n_c3 inherits sibling-index=3 / sibling-count=4 */
        LpStyleQueryNode n_b3;
        memset(&n_b3, 0, sizeof(n_b3));
        n_b3.tag_kind = LP_TAG_KIND_DIV;
        n_b3.pseudo_flags = LP_PSEUDO_BEFORE;
        n_b3.record = n_c3.record;
        n_b3.suppress_inline_vars = true;
        n_b3.originating_element = &n_c3;
        n_b3.style_parent = &n_c3;
        n_b3.standard_attribute_query = test_std_attr_query;
        LpComputedStyle cs_b3;
        lpcss_cascade_compute(sheet, &n_b3, &cs3, vp_wide_light, &cs_b3);
        CHECK(cs_b3.width.kind == LP_LEN_VALUE && fabsf(cs_b3.width.px - 60.0f) < 0.01f,
              "::before calc(sibling-index() * 20px) inherits originating index 3 -> 60px");
        lp_computed_style_free(&cs_b3);

        /* Standalone / root element returns 1 / 1 */
        LpStyleQueryNode n_root = make_node(&r_root, "sib-item", NULL, 0, NULL, 0, NULL, NULL, 0);
        LpComputedStyle cs_root;
        lpcss_cascade_compute(sheet, &n_root, NULL, vp_wide_light, &cs_root);
        CHECK(!cs_root.z_index_auto && cs_root.z_index == 1 && cs_root.order == 1, "root/standalone sibling-index=1, sibling-count=1");
        lp_computed_style_free(&cs_root);

        lp_computed_style_free(&cs4);
        lp_computed_style_free(&cs3);
        lp_computed_style_free(&cs1);
        lp_computed_style_free(&cs_par);
    }

    /* ---- Section 4: @supports validation ---- */
    {
        CHECK(lpcss_supports_declaration("width", "if(style(--x: 1): 1px; else: 2px)") == LP_SUPPORTS_TRUE,
              "@supports width: if(style(...)) == TRUE");
        CHECK(lpcss_supports_declaration("width", "if(media(width >= 100px): 1px; else: 2px)") == LP_SUPPORTS_TRUE,
              "@supports width: if(media(...)) == TRUE");
        CHECK(lpcss_supports_declaration("width", "if(supports(display: grid): 1px; else: 2px)") == LP_SUPPORTS_TRUE,
              "@supports width: if(supports(...)) == TRUE");
        CHECK(lpcss_supports_declaration("width", "if(else: 1px;)") == LP_SUPPORTS_TRUE,
              "@supports width: if(else: 1px;) == TRUE");
        CHECK(lpcss_supports_declaration("width", "attr(data-w px)") == LP_SUPPORTS_TRUE,
              "@supports width: attr(data-w px) == TRUE");
        CHECK(lpcss_supports_declaration("color", "attr(data-c type(<color>))") == LP_SUPPORTS_TRUE,
              "@supports color: attr(data-c type(<color>)) == TRUE");
        CHECK(lpcss_supports_declaration("width", "attr(data-w bogusunit)") == LP_SUPPORTS_TRUE,
              "@supports width: attr(data-w bogusunit) == TRUE (Chrome 159)");
        CHECK(lpcss_supports_declaration("z-index", "sibling-index()") == LP_SUPPORTS_TRUE,
              "@supports z-index: sibling-index() == TRUE");
        CHECK(lpcss_supports_declaration("z-index", "sibling-count()") == LP_SUPPORTS_TRUE,
              "@supports z-index: sibling-count() == TRUE");
        CHECK(lpcss_supports_declaration("order", "sibling-index()") == LP_SUPPORTS_TRUE,
              "@supports order: sibling-index() == TRUE");
        CHECK(lpcss_supports_declaration("column-count", "sibling-count()") == LP_SUPPORTS_TRUE,
              "@supports column-count: sibling-count() == TRUE");
        CHECK(lpcss_supports_declaration("width", "calc(sibling-index() * 10px)") == LP_SUPPORTS_TRUE,
              "@supports width: calc(sibling-index() * 10px) == TRUE");
        CHECK(lpcss_supports_declaration("content", "attr(data-x raw-string)") == LP_SUPPORTS_TRUE,
              "@supports content: attr(data-x raw-string) == TRUE");

        /* Negative @supports checks */
        CHECK(lpcss_supports_declaration("width", "sibling-index()") == LP_SUPPORTS_FALSE,
              "@supports width: sibling-index() == FALSE");
        CHECK(lpcss_supports_declaration("width", "if()") == LP_SUPPORTS_FALSE,
              "@supports width: if() == FALSE");
        CHECK(lpcss_supports_declaration("foo-bar-baz", "if(else: 1px)") == LP_SUPPORTS_FALSE,
              "@supports unknown prop with if() == FALSE");
        CHECK(lpcss_supports_declaration("width", "attr(123 px)") == LP_SUPPORTS_FALSE,
              "@supports width: attr(123 px) == FALSE");
        CHECK(lpcss_supports_declaration("width", "attr(data-w type(<bogus>))") == LP_SUPPORTS_FALSE,
              "@supports width: attr(data-w type(<bogus>)) == FALSE");
        CHECK(lpcss_supports_declaration("width", "attr(data-u type(<url>))") == LP_SUPPORTS_FALSE,
              "@supports width: attr(data-u type(<url>)) == FALSE");
    }
}

static void run_tailwind_cases(const LpCssStylesheet *tw_sheet) {
    LpViewport vp_wide = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpViewport vp_narrow = lp_viewport_make(400.0f, 600.0f, 1.0f, 1.0f, false);
    int diag_count = 0;
    LpCssDiagnosticOptions diag_opts = { diag_counter, &diag_count, "m8o-tw" };

    LpKeyVal v_lg[] = { { "--lg", "1" } };
    LpKeyVal a_tw[] = { { "data-h", "56" }, { "data-c", "#0ea5e9" } };
    TestNodeRec r_html, r_body, r_p, r_k1, r_k2, r_k3;
    LpStyleQueryNode n_html = make_node(&r_html, "", NULL, 0, NULL, 0, NULL, NULL, 0);
    n_html.tag_kind = LP_TAG_KIND_HTML;
    LpStyleQueryNode n_body = make_node(&r_body, "", NULL, 0, NULL, 0, &n_html, NULL, 0);
    n_body.tag_kind = LP_TAG_KIND_BODY;
    LpStyleQueryNode n_p = make_node(&r_p, "flex", NULL, 0, NULL, 0, &n_body, NULL, 0);
    LpStyleQueryNode n_k1 = make_node(&r_k1,
        "w-[if(style(--lg:1):160px;else:80px)] bg-[if(media(width>=600px):#2563eb;else:#dc2626)] h-[attr(data-h_px,24px)] text-[attr(data-c_type(<color>),#111111)]",
        a_tw, 2, v_lg, 1, &n_p, NULL, 0);
    LpStyleQueryNode n_k2 = make_node(&r_k2,
        "w-[calc(sibling-index()*32px)] z-[sibling-index()] opacity-[calc(sibling-index()/sibling-count())]",
        NULL, 0, NULL, 0, &n_p, NULL, 0);
    LpStyleQueryNode n_k3 = make_node(&r_k3,
        "w-[calc(sibling-index()*32px)] z-[sibling-index()] opacity-[calc(sibling-index()/sibling-count())]",
        NULL, 0, NULL, 0, &n_p, NULL, 0);
    const LpStyleQueryNode *kids[3] = { &n_k1, &n_k2, &n_k3 };
    n_p.children = kids;
    n_p.child_count = 3;

    LpComputedStyle cs_html = {0}, cs_body = {0}, cs_p = {0}, cs = {0};
    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_html, NULL, vp_wide, &cs_html, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 html compute OK");
    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_body, &cs_html, vp_wide, &cs_body, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 body compute OK");
    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_p, &cs_body, vp_wide, &cs_p, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 flex parent compute OK");

    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_k1, &cs_p, vp_wide, &cs, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 k1 wide compute OK");
    CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 160.0f) < 0.01f, "TW4 w-[if(style(--lg:1):160px;else:80px)] -> 160px");
    CHECK(cs.background_color == 0xFF2563EBu, "TW4 bg-[if(media(width>=600px):#2563eb;else:#dc2626)] at 800px -> #2563eb");
    CHECK(cs.height.kind == LP_LEN_VALUE && fabsf(cs.height.px - 56.0f) < 0.01f, "TW4 h-[attr(data-h_px,24px)] -> 56px");
    CHECK(cs.color == 0xFF0EA5E9u, "TW4 text-[attr(data-c_type(<color>),#111111)] -> #0ea5e9");
    lp_computed_style_free(&cs);

    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_k1, &cs_p, vp_narrow, &cs, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 k1 narrow compute OK");
    CHECK(cs.background_color == 0xFFDC2626u, "TW4 bg-[if(media(width>=600px):...)] at 400px -> #dc2626");
    lp_computed_style_free(&cs);

    CHECK(lpcss_cascade_compute_checked(tw_sheet, &n_k2, &cs_p, vp_wide, &cs, &diag_opts) == LP_CSS_COMPUTE_OK, "TW4 k2 compute OK");
    CHECK(cs.width.kind == LP_LEN_VALUE && fabsf(cs.width.px - 64.0f) < 0.01f, "TW4 sib[2/3] w-[calc(sibling-index()*32px)] -> 64px");
    CHECK(!cs.z_index_auto && cs.z_index == 2, "TW4 sib[2/3] z-[sibling-index()] -> 2");
    CHECK_NEAR(cs.opacity, 2.0f / 3.0f, 0.01f, "TW4 sib[2/3] opacity-[calc(sibling-index()/sibling-count())] -> 0.667");
    lp_computed_style_free(&cs);
    lp_computed_style_free(&cs_p);
    lp_computed_style_free(&cs_body);
    lp_computed_style_free(&cs_html);

    CHECK(diag_count == 0, "TW4 live Values 5 cascade emits 0 diagnostics");
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <m8o_cases.lpcss> <tw_out.lpcss>\n", argv[0]);
        return 2;
    }
    size_t l1 = 0, l2 = 0;
    uint8_t *b1 = read_file_all(argv[1], &l1);
    uint8_t *b2 = read_file_all(argv[2], &l2);

    LpCssStylesheet s1 = {0}, s2 = {0};
    char err[256] = {0};
    assert(lpcss_parse(b1, l1, &s1, err, sizeof(err)));
    assert(lpcss_parse(b2, l2, &s2, err, sizeof(err)));
    free(b1);
    free(b2);

    run_m8o_cases(&s1);
    run_tailwind_cases(&s2);

    lpcss_stylesheet_free(&s1);
    lpcss_stylesheet_free(&s2);

    printf("M8o CSS Values 5 unit tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
