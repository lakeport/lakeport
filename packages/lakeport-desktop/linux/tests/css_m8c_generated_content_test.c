/*
 * M8c Unit & Integration Test Suite:
 * CSS Generated Content Level 3 & CSS Lists/Counters Level 3
 *   - content: normal | none | <content-list> [/ <alt-text>]
 *     (<string>, attr(), counter(), counters(), open-quote, close-quote, no-open-quote, no-close-quote)
 *   - quotes: auto | none | [<string> <string>]+ (inherited)
 *   - counter-reset, counter-increment, counter-set (scoping, order, reversed, list-item)
 *   - @supports, CSS-wide keywords, clone independence, invalid-literal diagnostics
 *   - Full layout_native integration (nested counters(), display:none/contents, attr(), quotes, empty boxes)
 */
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../layout_native.h"
#include "../lpcss_native.h"
#include "../text_pango_native.h"
#include "../../../../packages/lakeport-host/native/native_text.h"
#include "../../../../packages/lakeport-host/native/native_style_engine.h"
#include "layout_canonical_fixture.h"

static int g_checks = 0;
#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); \
        exit(1); \
    } \
    g_checks++; \
} while (0)

typedef struct {
    int invalid_count;
    int unresolved_count;
    int total_non_retained;
} DiagCounts;

static void diag_sink(const LpCssDiagnostic *d, void *ctx) {
    DiagCounts *c = (DiagCounts *)ctx;
    if (!d || !c) return;
    if (d->code != LP_CSS_DIAG_RETAINED) c->total_non_retained++;
    if (d->code == LP_CSS_DIAG_INVALID_LITERAL) c->invalid_count++;
    if (d->code == LP_CSS_DIAG_VALUE_UNRESOLVED) c->unresolved_count++;
}

static bool load_sheet(const char *lpcss_path, LpCssStylesheet *sheet) {
    FILE *f = fopen(lpcss_path, "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", lpcss_path); return false; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    assert(buf != NULL);
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    assert(rd == (size_t)sz);
    char err[256] = {0};
    bool ok = lpcss_parse(buf, rd, sheet, err, sizeof(err));
    free(buf);
    if (!ok) fprintf(stderr, "lpcss_parse failed for %s: %s\n", lpcss_path, err);
    return ok;
}

/* ---- 1. Pure C11 counter formatting & counter scope stack ---- */
static void test_pure_counter_engine(void) {
    char buf[128];
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DECIMAL, 42, buf, sizeof(buf)) == 2 && strcmp(buf, "42") == 0, "decimal 42");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DECIMAL, -7, buf, sizeof(buf)) == 2 && strcmp(buf, "-7") == 0, "decimal -7");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, 3, buf, sizeof(buf)) == 2 && strcmp(buf, "03") == 0, "dlz 03");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, -4, buf, sizeof(buf)) == 3 && strcmp(buf, "-04") == 0, "dlz -04");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DECIMAL_LEADING_ZERO, 12, buf, sizeof(buf)) == 2 && strcmp(buf, "12") == 0, "dlz 12");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_LOWER_ROMAN, 14, buf, sizeof(buf)) == 3 && strcmp(buf, "xiv") == 0, "lower-roman xiv");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_UPPER_ROMAN, 2024, buf, sizeof(buf)) == 6 && strcmp(buf, "MMXXIV") == 0, "upper-roman MMXXIV");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_LOWER_ROMAN, 0, buf, sizeof(buf)) == 1 && strcmp(buf, "0") == 0, "roman 0 fallback");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_LOWER_ALPHA, 1, buf, sizeof(buf)) == 1 && strcmp(buf, "a") == 0, "lower-alpha a");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_LOWER_ALPHA, 27, buf, sizeof(buf)) == 2 && strcmp(buf, "aa") == 0, "lower-alpha aa");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_UPPER_ALPHA, 26, buf, sizeof(buf)) == 1 && strcmp(buf, "Z") == 0, "upper-alpha Z");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_NONE, 5, buf, sizeof(buf)) == 0 && strcmp(buf, "") == 0, "none empty");
    CHECK(lp_list_format_counter(LP_LIST_STYLE_DISC, 1, buf, sizeof(buf)) > 0 && strcmp(buf, "\xE2\x80\xA2") == 0, "disc bullet");

    LpCounterState st;
    lp_counter_state_init(&st);
    LpCounterOp r1 = { (char *)"sec", 0, false };
    LpCounterOpList rl1 = { &r1, 1 };
    LpCounterOp i1 = { (char *)"sec", 1, false };
    LpCounterOpList il1 = { &i1, 1 };
    LpCounterOp s1 = { (char *)"sec", 10, false };
    LpCounterOpList sl1 = { &s1, 1 };

    /* Depth 1: reset sec=0 */
    CHECK(lp_counter_state_apply_ops(&st, 1, &rl1, NULL, NULL, false), "reset depth 1");
    /* Depth 2: inc -> 1 */
    CHECK(lp_counter_state_apply_ops(&st, 2, NULL, NULL, &il1, false), "inc depth 2 -> 1");
    lp_counter_state_format_nested(&st, "sec", ".", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "1") == 0, "counters 1");
    /* Depth 3: nested reset sec=0 */
    CHECK(lp_counter_state_apply_ops(&st, 3, &rl1, NULL, NULL, false), "nested reset depth 3");
    /* Depth 4: inc -> 1 => 1.1 */
    CHECK(lp_counter_state_apply_ops(&st, 4, NULL, NULL, &il1, false), "inc depth 4 -> 1.1");
    lp_counter_state_format_nested(&st, "sec", ".", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "1.1") == 0, "counters 1.1");
    /* Depth 4: inc -> 2 => 1.2 */
    CHECK(lp_counter_state_apply_ops(&st, 4, NULL, NULL, &il1, false), "inc depth 4 -> 1.2");
    lp_counter_state_format_nested(&st, "sec", ".", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "1.2") == 0, "counters 1.2");
    /* Leave depth 2: pops depth 3 */
    lp_counter_state_pop_deeper_than(&st, 2);
    /* Depth 2 sibling: CSS Lists 3 §5.3 order: increment runs before set, so set=10 wins! */
    CHECK(lp_counter_state_apply_ops(&st, 2, NULL, &sl1, &il1, false), "inc 1 then set 10 -> 10");
    lp_counter_state_format_single(&st, "sec", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "10") == 0, "counter 10 after inc+set on same element");
    /* Next sibling inc 1 => 11 */
    CHECK(lp_counter_state_apply_ops(&st, 2, NULL, NULL, &il1, false), "next sibling inc 1 -> 11");
    lp_counter_state_format_single(&st, "sec", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "11") == 0, "counter 11 on sibling after set");
    /* Sibling reset=5 + inc=1 on same element => 6 (reset before inc), replaces depth 1 */
    LpCounterOp r2 = { (char *)"sec", 5, false };
    LpCounterOpList rl2 = { &r2, 1 };
    CHECK(lp_counter_state_apply_ops(&st, 1, &rl2, NULL, &il1, false), "sibling reset 5 + inc 1 at depth 1 -> 6");
    lp_counter_state_format_nested(&st, "sec", ".", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "6") == 0, "sibling reset replaced rather than nested and incremented to 6");
    /* Uninstantiated counter formats as 0 */
    lp_counter_state_format_single(&st, "missing", LP_LIST_STYLE_DECIMAL, buf, sizeof(buf));
    CHECK(strcmp(buf, "0") == 0, "missing counter formats as 0");
    lp_counter_state_free(&st);

    /* Quote nesting tests */
    int qd = 0;
    LpQuotesValue qauto = { LP_QUOTES_AUTO, NULL, 0 };
    CHECK(strcmp(lp_quotes_next_open(&qauto, &qd), "\xE2\x80\x9C") == 0 && qd == 1, "auto open 0");
    CHECK(strcmp(lp_quotes_next_open(&qauto, &qd), "\xE2\x80\x98") == 0 && qd == 2, "auto open 1");
    CHECK(strcmp(lp_quotes_next_close(&qauto, &qd), "\xE2\x80\x99") == 0 && qd == 1, "auto close 1");
    CHECK(strcmp(lp_quotes_next_close(&qauto, &qd), "\xE2\x80\x9D") == 0 && qd == 0, "auto close 0");
    CHECK(strcmp(lp_quotes_next_close(&qauto, &qd), "\xE2\x80\x9D") == 0 && qd == 0, "auto close underflow clamps 0");

    LpQuotesValue qnone = { LP_QUOTES_NONE, NULL, 0 };
    LpQuotePair qpairs[2] = { { (char *)"[", (char *)"]" }, { (char *)"<", (char *)">" } };
    LpQuotesValue qcust = { LP_QUOTES_PAIRS, qpairs, 2 };
    CHECK(strcmp(lp_quotes_next_open(&qnone, &qd), "") == 0 && qd == 1, "quotes:none still increments depth");
    CHECK(strcmp(lp_quotes_next_open(&qcust, &qd), "<") == 0 && qd == 2, "child after quotes:none gets depth 1");
    CHECK(strcmp(lp_quotes_next_close(&qcust, &qd), ">") == 0 && qd == 1, "close depth 1");
    CHECK(strcmp(lp_quotes_next_close(&qnone, &qd), "") == 0 && qd == 0, "quotes:none close decrements depth");
}

/* ---- 2. @supports evaluation ---- */
static void test_supports(void) {
    CHECK(lpcss_supports_declaration("content", "none") == LP_SUPPORTS_TRUE, "@supports content: none");
    CHECK(lpcss_supports_declaration("content", "normal") == LP_SUPPORTS_TRUE, "@supports content: normal");
    CHECK(lpcss_supports_declaration("content", "\"hello\"") == LP_SUPPORTS_TRUE, "@supports content: string");
    CHECK(lpcss_supports_declaration("content", "\"A\" \"B\" / \"alt\"") == LP_SUPPORTS_TRUE, "@supports content: list / alt");
    CHECK(lpcss_supports_declaration("content", "attr(data-x)") == LP_SUPPORTS_TRUE, "@supports content: attr()");
    CHECK(lpcss_supports_declaration("content", "attr(data-x, \"fb\")") == LP_SUPPORTS_TRUE, "@supports content: attr() fallback");
    CHECK(lpcss_supports_declaration("content", "counter(sec, upper-roman)") == LP_SUPPORTS_TRUE, "@supports content: counter()");
    CHECK(lpcss_supports_declaration("content", "counters(sec, \".\", lower-alpha)") == LP_SUPPORTS_TRUE, "@supports content: counters()");
    CHECK(lpcss_supports_declaration("content", "open-quote close-quote no-open-quote no-close-quote") == LP_SUPPORTS_TRUE, "@supports content: quotes keywords");
    CHECK(lpcss_supports_declaration("content", "bogus") == LP_SUPPORTS_FALSE, "@supports content: bogus false");
    CHECK(lpcss_supports_declaration("content", "counter(none)") == LP_SUPPORTS_FALSE, "@supports content: counter(none) false");
    CHECK(lpcss_supports_declaration("content", "\"x\" /") == LP_SUPPORTS_FALSE, "@supports content: trailing slash false");

    CHECK(lpcss_supports_declaration("quotes", "auto") == LP_SUPPORTS_TRUE, "@supports quotes: auto");
    CHECK(lpcss_supports_declaration("quotes", "none") == LP_SUPPORTS_TRUE, "@supports quotes: none");
    CHECK(lpcss_supports_declaration("quotes", "\"[\" \"]\" \"(\" \")\"") == LP_SUPPORTS_TRUE, "@supports quotes: pairs");
    CHECK(lpcss_supports_declaration("quotes", "\"[\"") == LP_SUPPORTS_FALSE, "@supports quotes: odd string false");

    CHECK(lpcss_supports_declaration("counter-reset", "none") == LP_SUPPORTS_TRUE, "@supports counter-reset: none");
    CHECK(lpcss_supports_declaration("counter-reset", "sec 0 sub -2") == LP_SUPPORTS_TRUE, "@supports counter-reset: multi");
    CHECK(lpcss_supports_declaration("counter-reset", "reversed(item) 10") == LP_SUPPORTS_TRUE, "@supports counter-reset: reversed()");
    CHECK(lpcss_supports_declaration("counter-reset", "none 1") == LP_SUPPORTS_FALSE, "@supports counter-reset: none 1 false");
    CHECK(lpcss_supports_declaration("counter-reset", "sec 1.5") == LP_SUPPORTS_FALSE, "@supports counter-reset: float false");

    CHECK(lpcss_supports_declaration("counter-increment", "sec 2 sub") == LP_SUPPORTS_TRUE, "@supports counter-increment: valid");
    CHECK(lpcss_supports_declaration("counter-increment", "reversed(sec)") == LP_SUPPORTS_FALSE, "@supports counter-increment: reversed invalid");
    CHECK(lpcss_supports_declaration("counter-set", "sec 5") == LP_SUPPORTS_TRUE, "@supports counter-set: valid");
    CHECK(lpcss_supports_declaration("counter-set", "sec 5px") == LP_SUPPORTS_FALSE, "@supports counter-set: length invalid");
}

/* ---- 3. Cascade, inheritance, CSS-wide keywords, clone & diagnostics ---- */
static void compute_cls(const LpCssStylesheet *sheet, const char *cls, uint8_t pseudo_flags,
                        const LpComputedStyle *parent, LpComputedStyle *out, DiagCounts *dc) {
    char *classes[1] = { (char *)cls };
    LpNodeStyle rec = {0};
    rec.classes = classes;
    rec.class_count = 1;
    LpStyleQueryNode html_qn = { .tag_kind = LP_TAG_KIND_HTML };
    LpStyleQueryNode body_qn = { .tag_kind = LP_TAG_KIND_BODY, .style_parent = &html_qn };
    LpStyleQueryNode orig = {0};
    orig.tag_kind = LP_TAG_KIND_DIV;
    orig.record = &rec;
    orig.style_parent = &body_qn;
    LpStyleQueryNode qn = orig;
    if (pseudo_flags) {
        qn.pseudo_flags = pseudo_flags;
        qn.originating_element = &orig;
        qn.style_parent = &orig;
    }
    LpViewport vp = lp_viewport_make(800, 600, 1, 1, false);
    LpCssDiagnosticOptions opts = { diag_sink, dc, "m8c-test" };
    LpCssComputeStatus st = lpcss_cascade_compute_checked(sheet, &qn, parent, vp, out, dc ? &opts : NULL);
    CHECK(st == LP_CSS_COMPUTE_OK, "cascade compute checked OK");
}

static void test_cascade_and_keywords(const LpCssStylesheet *sheet) {
    DiagCounts dc = {0};
    LpComputedStyle p = {0};
    compute_cls(sheet, "parent-q", 0, NULL, &p, &dc);
    CHECK(dc.total_non_retained == 0, "parent-q 0 diagnostics");
    CHECK(p.quotes.mode == LP_QUOTES_PAIRS && p.quotes.pair_count == 2, "parent-q 2 quote pairs");
    CHECK(strcmp(p.quotes.pairs[0].open_str, "\xC2\xAB") == 0 && strcmp(p.quotes.pairs[0].close_str, "\xC2\xBB") == 0, "parent-q guillemets");
    CHECK(p.counter_reset.op_count == 2 && strcmp(p.counter_reset.ops[0].name, "sec") == 0 && p.counter_reset.ops[0].value == 0, "counter-reset sec=0");
    CHECK(strcmp(p.counter_reset.ops[1].name, "rev") == 0 && p.counter_reset.ops[1].value == 10 && p.counter_reset.ops[1].reversed, "counter-reset reversed(rev)=10");

    /* Inheritance: quotes inherits, counter-reset does NOT inherit */
    LpComputedStyle ch = {0};
    compute_cls(sheet, "plain-child", 0, &p, &ch, &dc);
    CHECK(ch.quotes.mode == LP_QUOTES_PAIRS && ch.quotes.pair_count == 2 && ch.quotes.pairs != p.quotes.pairs, "quotes inherited & independently owned");
    CHECK(ch.counter_reset.op_count == 0, "counter-reset does not inherit");

    /* CSS-wide keywords: quotes: initial, counter-reset: inherit */
    LpComputedStyle kw = {0};
    compute_cls(sheet, "kw-test", 0, &p, &kw, &dc);
    CHECK(kw.quotes.mode == LP_QUOTES_AUTO && kw.quotes.pair_count == 0, "quotes: initial resets to auto");
    CHECK(kw.counter_reset.op_count == 2 && kw.counter_reset.ops != p.counter_reset.ops, "counter-reset: inherit deep copies");

    /* Multi-item content + / alt text + clone independence */
    LpComputedStyle cb = {0};
    compute_cls(sheet, "multi-content", LP_PSEUDO_BEFORE, &p, &cb, &dc);
    CHECK(dc.total_non_retained == 0, "multi-content 0 diagnostics");
    CHECK(cb.content_val.mode == LP_CONTENT_LIST && cb.content_val.item_count == 4, "multi-content 4 items");
    CHECK(cb.content_val.items[0].kind == LP_CONTENT_ITEM_STRING && strcmp(cb.content_val.items[0].text, "[") == 0, "item 0 string");
    CHECK(cb.content_val.items[1].kind == LP_CONTENT_ITEM_COUNTER && strcmp(cb.content_val.items[1].text, "sec") == 0 && cb.content_val.items[1].counter_style == LP_LIST_STYLE_UPPER_ROMAN, "item 1 counter");
    CHECK(cb.content_val.items[2].kind == LP_CONTENT_ITEM_ATTR && strcmp(cb.content_val.items[2].text, "data-tag") == 0 && cb.content_val.items[2].secondary && strcmp(cb.content_val.items[2].secondary, "def") == 0, "item 2 attr fallback");
    CHECK(cb.content_val.items[3].kind == LP_CONTENT_ITEM_OPEN_QUOTE, "item 3 open-quote");

    LpComputedStyle cloned = {0};
    CHECK(lp_computed_style_clone(&cb, &cloned), "clone multi-content");
    CHECK(cloned.content_val.mode == LP_CONTENT_LIST && cloned.content_val.item_count == 4 && cloned.content_val.items != cb.content_val.items, "cloned content_val independent");
    CHECK(cloned.quotes.pair_count == 2 && cloned.quotes.pairs != cb.quotes.pairs, "cloned quotes independent");
    lp_computed_style_free(&cb);
    CHECK(strcmp(cloned.content_val.items[1].text, "sec") == 0 && strcmp(cloned.quotes.pairs[0].open_str, "\xC2\xAB") == 0, "clone survives source free");
    lp_computed_style_free(&cloned);

    /* Invalid literal diagnostic & fallback */
    DiagCounts bad_dc = {0};
    LpComputedStyle bad = {0};
    compute_cls(sheet, "invalid-fallback", LP_PSEUDO_BEFORE, NULL, &bad, &bad_dc);
    CHECK(bad_dc.invalid_count >= 3, "invalid content/quotes/counter-reset emitted INVALID_LITERAL diagnostics");
    CHECK(bad.content && strcmp(bad.content, "ok") == 0, "earlier valid content won after invalid literal rejected");
    CHECK(bad.counter_increment.op_count == 1 && bad.counter_increment.ops[0].value == 3, "earlier valid counter-increment won");

    lp_computed_style_free(&bad);
    lp_computed_style_free(&kw);
    lp_computed_style_free(&ch);
    lp_computed_style_free(&p);
}

/* ---- 4. Full layout_native integration test ---- */
static void add_group(LpViewMirror *m, uint32_t id, int64_t parent, const char *cls,
                      const char *dk1, const char *dv1) {
    const char *kv[3] = { NULL, NULL, NULL };
    if (dk1 && dv1) {
        kv[0] = dk1;
        kv[1] = dv1;
    }
    lc_install(m, id, lc_content(LC_CONTAINER, NULL), cls, NULL, (dk1 && dv1) ? kv : NULL, 0, 0, 0, false);
    if (parent >= 0) {
        LpMirrorNode *p = lp_mirror_get(m, (uint32_t)parent);
        assert(p != NULL);
        LpReplyOp op = {
            .kind = LP_OP_PLACE,
            .id = id,
            .has_parent = true,
            .parent = (uint32_t)parent,
            .index = (uint32_t)p->child_count
        };
        assert(lp_mirror_apply_op(m, &op, NULL, 0));
    }
}

static const LpLayoutNode *find_pseudo(const LpStyledDocument *doc, int64_t owner_id, bool is_after) {
    int64_t target = -1000000LL - owner_id * 2LL - (is_after ? 1LL : 0LL);
    return lp_styled_doc_find_by_id(doc, target);
}

static void test_layout_integration(const char *lpcss_path) {
    FILE *f = fopen(lpcss_path, "rb");
    assert(f != NULL);
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    assert(sz > 0);
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    assert(buf && fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    fclose(f);
    LpNativeStylesheet *nsheet = NULL;
    LpNativeError err = {0};
    CHECK(lp_native_stylesheet_parse(buf, (size_t)sz, &nsheet, &err) == LP_NATIVE_READY, "native stylesheet parse READY");
    free(buf);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    /* Root container id=1 */
    add_group(&mirror, 1, -1, "root-box", NULL, NULL);
    /* Nested counters: wrap id=2 (counter-reset: sec) */
    add_group(&mirror, 2, 1, "toc-wrap", NULL, NULL);
    add_group(&mirror, 3, 2, "toc-item", NULL, NULL); /* 1 */
    add_group(&mirror, 4, 3, "toc-wrap", NULL, NULL); /* nested reset */
    add_group(&mirror, 5, 4, "toc-item", NULL, NULL); /* 1.1 */
    add_group(&mirror, 6, 4, "toc-item", NULL, NULL); /* 1.2 */
    add_group(&mirror, 7, 2, "toc-dnone", NULL, NULL); /* display:none (skipped!) */
    add_group(&mirror, 8, 7, "toc-item", NULL, NULL); /* inside display:none (skipped!) */
    add_group(&mirror, 9, 2, "toc-dcont", NULL, NULL); /* display:contents (own inc skipped!) */
    add_group(&mirror, 10, 9, "toc-item", NULL, NULL); /* 2 */
    add_group(&mirror, 11, 2, "toc-set", NULL, NULL); /* counter-set: sec 10; inc 2 => 12 */

    /* attr() + fallback */
    add_group(&mirror, 20, 1, "attr-box", "data-tag", "BETA");
    add_group(&mirror, 21, 1, "attr-box", NULL, NULL); /* uses fallback "NONE" */

    /* Nested quotes: auto + custom */
    add_group(&mirror, 30, 1, "q-auto", NULL, NULL);
    add_group(&mirror, 31, 30, "q-auto", NULL, NULL);
    add_group(&mirror, 32, 1, "q-french", NULL, NULL);
    add_group(&mirror, 33, 32, "q-french", NULL, NULL);

    /* List-item integrated with counter-reset: list-item 10 */
    add_group(&mirror, 40, 1, "li-wrap", NULL, NULL);
    add_group(&mirror, 41, 40, "li-row", NULL, NULL);
    add_group(&mirror, 42, 40, "li-row", NULL, NULL);

    /* Decorative empty inline-block ::before + content: none suppression */
    add_group(&mirror, 50, 1, "dot-box", NULL, NULL);
    add_group(&mirror, 51, 1, "none-box", NULL, NULL);

    LpTextMeasurer *tm = NULL;
    assert(lp_measurer_create(1.0f, 1.0f, NULL, &tm, NULL) == LP_PANGO_READY);
    LpNativeHostCallbacks cb = lp_measurer_pango_callbacks(tm);
    LpNativeEngine *engine = NULL;
    assert(lp_native_engine_create(&cb, &engine, &err) == LP_NATIVE_READY);
    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpViewport vp = lp_viewport_make(800, 600, 1, 1, false);
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = nsheet,
        .viewport = vp,
        .interaction = &inter,
    };
    LpNativeFrame *frame = NULL;
    LpNativeStatus st = lp_native_frame_build(engine, &req, &frame, NULL, &err);
    CHECK(st == LP_NATIVE_READY, "layout build checked READY");
    const LpStyledDocument *doc = lp_native_frame_document(frame);
    assert(doc != NULL);

    const LpLayoutNode *p3  = find_pseudo(doc, 3, false);
    const LpLayoutNode *p5  = find_pseudo(doc, 5, false);
    const LpLayoutNode *p6  = find_pseudo(doc, 6, false);
    const LpLayoutNode *p10 = find_pseudo(doc, 10, false);
    const LpLayoutNode *p11 = find_pseudo(doc, 11, false);
    CHECK(p3  && p3->display_text  && strcmp(p3->display_text,  "1")   == 0, "toc item 3 == 1");
    CHECK(p5  && p5->display_text  && strcmp(p5->display_text,  "1.1") == 0, "toc item 5 == 1.1");
    CHECK(p6  && p6->display_text  && strcmp(p6->display_text,  "1.2") == 0, "toc item 6 == 1.2");
    CHECK(p10 && p10->display_text && strcmp(p10->display_text, "2")   == 0, "toc item 10 == 2 (display:none & contents skipped)");
    CHECK(p11 && p11->display_text && strcmp(p11->display_text, "10")  == 0, "toc item 11 == 10 (CSS Lists 3 §5.3: inc 2 then set 10)");

    const LpLayoutNode *p20 = find_pseudo(doc, 20, false);
    const LpLayoutNode *p21 = find_pseudo(doc, 21, false);
    CHECK(p20 && p20->display_text && strcmp(p20->display_text, "[BETA]") == 0, "attr(data-tag) == [BETA]");
    CHECK(p21 && p21->display_text && strcmp(p21->display_text, "[NONE]") == 0, "attr fallback == [NONE]");

    const LpLayoutNode *q30b = find_pseudo(doc, 30, false);
    const LpLayoutNode *q31b = find_pseudo(doc, 31, false);
    const LpLayoutNode *q31a = find_pseudo(doc, 31, true);
    const LpLayoutNode *q30a = find_pseudo(doc, 30, true);
    CHECK(q30b && strcmp(q30b->display_text, "\xE2\x80\x9C") == 0, "outer auto open-quote");
    CHECK(q31b && strcmp(q31b->display_text, "\xE2\x80\x98") == 0, "inner auto open-quote");
    CHECK(q31a && strcmp(q31a->display_text, "\xE2\x80\x99") == 0, "inner auto close-quote");
    CHECK(q30a && strcmp(q30a->display_text, "\xE2\x80\x9D") == 0, "outer auto close-quote");

    const LpLayoutNode *q32b = find_pseudo(doc, 32, false);
    const LpLayoutNode *q33b = find_pseudo(doc, 33, false);
    const LpLayoutNode *q33a = find_pseudo(doc, 33, true);
    const LpLayoutNode *q32a = find_pseudo(doc, 32, true);
    CHECK(q32b && strcmp(q32b->display_text, "\xC2\xAB") == 0, "outer french open");
    CHECK(q33b && strcmp(q33b->display_text, "\xE2\x80\xB9") == 0, "inner french open");
    CHECK(q33a && strcmp(q33a->display_text, "\xE2\x80\xBA") == 0, "inner french close");
    CHECK(q32a && strcmp(q32a->display_text, "\xC2\xBB") == 0, "outer french close");

    const LpLayoutNode *li41 = lp_styled_doc_find_by_id(doc, 41);
    const LpLayoutNode *li42 = lp_styled_doc_find_by_id(doc, 42);
    const LpLayoutNode *li41a = find_pseudo(doc, 41, true);
    const LpLayoutNode *li42a = find_pseudo(doc, 42, true);
    CHECK(li41 && li41->list_item_ordinal == 11, "list-item 41 ordinal == 11");
    CHECK(li42 && li42->list_item_ordinal == 12, "list-item 42 ordinal == 12");
    CHECK(li41a && strcmp(li41a->display_text, "#11") == 0, "counter(list-item) 41 == #11");
    CHECK(li42a && strcmp(li42a->display_text, "#12") == 0, "counter(list-item) 42 == #12");

    const LpLayoutNode *dot = find_pseudo(doc, 50, false);
    CHECK(dot && dot->laid_out && fabsf(dot->width - 12.0f) < 0.5f && fabsf(dot->height - 12.0f) < 0.5f, "decorative empty ::before 12x12");
    CHECK(find_pseudo(doc, 51, false) == NULL, "content: none generates no box");

    lp_native_frame_release(frame);
    lp_native_stylesheet_release(nsheet);
    lp_native_engine_release(engine);
    lp_measurer_destroy(tm);
    lp_mirror_free(&mirror);
}

/* ---- 5. Live Minified Tailwind CSS v4.3.5 Integration Audit ---- */
static void test_tw4_sheet(const LpCssStylesheet *tw_sheet) {
    DiagCounts dc = {0};
    LpComputedStyle root = {0};
    LpStyleQueryNode root_qn = { .tag_kind = LP_TAG_KIND_HTML };
    LpViewport vp = lp_viewport_make(800, 600, 1, 1, false);
    LpCssDiagnosticOptions opts = { diag_sink, &dc, "tw4-m8c" };
    CHECK(lpcss_cascade_compute_checked(tw_sheet, &root_qn, NULL, vp, &root, &opts) == LP_CSS_COMPUTE_OK, "tw4 root OK");

    const char *test_classes[] = {
        "before:content-['★']",
        "before:content-empty",
        "before:content-none",
        "before:block",
        "before:w-3",
        "before:h-3",
        "before:bg-rose-500",
        "after:content-[attr(data-badge)]",
        "after:content-[counter(step)]",
        "[counter-reset:step]",
        "[counter-increment:step]",
        "[counter-set:step_5]",
        "[quotes:'«'_'»'_'‹'_'›']"
    };
    for (size_t i = 0; i < sizeof(test_classes) / sizeof(test_classes[0]); i++) {
        LpComputedStyle cs = {0};
        uint8_t pf = 0;
        if (strncmp(test_classes[i], "before:", 7) == 0) pf = LP_PSEUDO_BEFORE;
        else if (strncmp(test_classes[i], "after:", 6) == 0) pf = LP_PSEUDO_AFTER;
        compute_cls(tw_sheet, test_classes[i], pf, &root, &cs, &dc);
        if (strcmp(test_classes[i], "before:content-['★']") == 0) {
            CHECK(cs.content_val.mode == LP_CONTENT_LIST && cs.content && strcmp(cs.content, "\xE2\x98\x85") == 0, "tw4 before:content-['★']");
        } else if (strcmp(test_classes[i], "before:content-none") == 0) {
            CHECK(cs.content_val.mode == LP_CONTENT_NONE && cs.content == NULL, "tw4 before:content-none");
        } else if (strcmp(test_classes[i], "after:content-[attr(data-badge)]") == 0) {
            /* Under CSS Values 5 (M8o), Tailwind v4's `--tw-content: attr(data-badge); content: var(--tw-content)`
             * evaluates `attr(data-badge)` at custom-property computed-value time (to `""` when absent, matching Chrome 159). */
            CHECK(cs.content_val.mode == LP_CONTENT_LIST && cs.content_val.item_count == 1 &&
                  cs.content_val.items[0].kind == LP_CONTENT_ITEM_STRING &&
                  strcmp(cs.content_val.items[0].text, "") == 0, "tw4 after:content-[attr(data-badge)]");
        } else if (strcmp(test_classes[i], "after:content-[counter(step)]") == 0) {
            CHECK(cs.content_val.mode == LP_CONTENT_LIST && cs.content_val.item_count == 1 &&
                  cs.content_val.items[0].kind == LP_CONTENT_ITEM_COUNTER &&
                  strcmp(cs.content_val.items[0].text, "step") == 0, "tw4 after:content-[counter(step)]");
        } else if (strcmp(test_classes[i], "[counter-reset:step]") == 0) {
            CHECK(cs.counter_reset.op_count == 1 && strcmp(cs.counter_reset.ops[0].name, "step") == 0 && cs.counter_reset.ops[0].value == 0, "tw4 counter-reset");
        } else if (strcmp(test_classes[i], "[counter-increment:step]") == 0) {
            CHECK(cs.counter_increment.op_count == 1 && strcmp(cs.counter_increment.ops[0].name, "step") == 0 && cs.counter_increment.ops[0].value == 1, "tw4 counter-increment");
        } else if (strcmp(test_classes[i], "[counter-set:step_5]") == 0) {
            CHECK(cs.counter_set.op_count == 1 && strcmp(cs.counter_set.ops[0].name, "step") == 0 && cs.counter_set.ops[0].value == 5, "tw4 counter-set");
        } else if (strcmp(test_classes[i], "[quotes:'«'_'»'_'‹'_'›']") == 0) {
            CHECK(cs.quotes.mode == LP_QUOTES_PAIRS && cs.quotes.pair_count == 2, "tw4 quotes");
        }
        lp_computed_style_free(&cs);
    }
    CHECK(dc.total_non_retained == 0, "tw4 M8c classes produced 0 diagnostics");
    lp_computed_style_free(&root);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <m8c.lpcss> <tw4_m8c.lpcss>\n", argv[0]);
        return 2;
    }
    test_pure_counter_engine();
    test_supports();

    LpCssStylesheet sheet = {0};
    CHECK(load_sheet(argv[1], &sheet), "load m8c.lpcss");
    test_cascade_and_keywords(&sheet);
    test_layout_integration(argv[1]);
    lpcss_stylesheet_free(&sheet);

    LpCssStylesheet tw_sheet = {0};
    CHECK(load_sheet(argv[2], &tw_sheet), "load tw4_m8c.lpcss");
    test_tw4_sheet(&tw_sheet);
    lpcss_stylesheet_free(&tw_sheet);

    printf("M8c Generated Content & Counters tests PASS (%d checks)\n", g_checks);
    return 0;
}
