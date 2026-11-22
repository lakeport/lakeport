/*
 * M8w Unit + End-to-End Layout + Wire Fail-Closed + Live Tailwind v4.3.5 Test Suite
 * CSS Counter Styles Level 3 (@counter-style & symbols())
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>

#include "lpcss_native.h"
#include "layout_native.h"
#include "lp2_wire_native.h"
#include "native_text.h"
#include "layout_canonical_fixture.h"

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { g_fail++; fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); } \
} while (0)

static void check_streq_fn(const char *file, int line, const char *got, const char *exp, const char *msg) {
    const char *g = got ? got : "(null)";
    const char *e = exp ? exp : "(null)";
    if (strcmp(g, e) == 0) {
        g_pass++;
    } else {
        g_fail++;
        fprintf(stderr, "FAIL [%s:%d]: %s (got=\"%s\", expected=\"%s\")\n", file, line, msg, g, e);
    }
}

#define CHECK_STREQ(got, exp, msg) check_streq_fn(__FILE__, __LINE__, (got), (exp), (msg))

static uint8_t *read_file_bytes(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz < 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1u);
    if (!buf) { fclose(f); return NULL; }
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = 0;
    *out_len = n;
    return buf;
}

static LpNativeStatus mock_font_metrics(void *ctx, const LpNativeFontRequest *req,
                                        LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req ? req->font_css_px : 16.0f;
    memset(out, 0, sizeof(*out));
    out->ascent_css_px = px * 0.8f;
    out->descent_css_px = px * 0.2f;
    return LP_NATIVE_READY;
}

static LpNativeStatus mock_measure_text(void *ctx, const LpNativeTextRequest *req,
                                        LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float px = req->font_css_px > 0.0f ? req->font_css_px : 16.0f;
    float cw = px * 0.5f;
    size_t len = req->text.length;
    memset(out, 0, sizeof(*out));
    out->logical_width_css_px = (float)len * cw;
    out->logical_height_css_px = px;
    out->last_line_width_css_px = out->logical_width_css_px;
    out->lines = 1;
    return LP_NATIVE_READY;
}

static LpTextMeasurer *make_mock_measurer(void) {
    LpNativeHostCallbacks cb;
    memset(&cb, 0, sizeof(cb));
    cb.font_metrics = mock_font_metrics;
    cb.measure_text = mock_measure_text;
    return lp_measurer_create_callbacks(&cb, 1.0f);
}

static uint32_t g_next_id = 1u;

static uint32_t add_box(LpViewMirror *m, int64_t parent, const char *cls) {
    uint32_t id = g_next_id++;
    lc_add(m, LC_CONTAINER, id, parent, "", cls ? cls : "");
    return id;
}

static uint32_t add_txt(LpViewMirror *m, int64_t parent, const char *txt) {
    uint32_t id = g_next_id++;
    lc_add(m, LC_TEXT, id, parent, txt ? txt : "", "");
    return id;
}

static const LpLayoutNode *find_node_by_id(const LpStyledDocument *doc, int64_t id) {
    for (size_t i = 0; i < doc->node_count; i++) {
        if (doc->all_nodes[i] && doc->all_nodes[i]->id == id) return doc->all_nodes[i];
    }
    return NULL;
}

static const LpLayoutNode *find_marker_child(const LpLayoutNode *li) {
    if (!li) return NULL;
    for (size_t i = 0; i < li->child_count; i++) {
        if (li->children[i] && li->children[i]->is_list_marker) return li->children[i];
    }
    return NULL;
}

static const LpLayoutNode *find_pseudo_child(const LpLayoutNode *el, bool is_before) {
    if (!el) return NULL;
    if (is_before) {
        for (size_t i = 0; i < el->child_count; i++) {
            const LpLayoutNode *c = el->children[i];
            if (c && c->is_pseudo && !c->is_list_marker) return c;
        }
    } else {
        for (size_t i = el->child_count; i > 0; i--) {
            const LpLayoutNode *c = el->children[i - 1];
            if (c && c->is_pseudo && !c->is_list_marker) return c;
        }
    }
    return NULL;
}

static const char *pseudo_text(const LpLayoutNode *p) {
    if (!p) return NULL;
    if (p->display_text) return p->display_text;
    for (size_t i = 0; i < p->child_count; i++) {
        if (p->children[i] && p->children[i]->display_text) return p->children[i]->display_text;
    }
    return NULL;
}

/* ---- 1. Pure-C11 Counter Style Engine Tests ---- */
static void test_pure_engine(void) {
    LpCounterStyleRegistry reg;
    lp_counter_style_registry_init(&reg);
    char buf[256];

    /* 1a. cyclic */
    {
        const char *p[] = { "system", "symbols", "prefix", "suffix" };
        const char *v[] = { "cyclic", "\"*\" \"+\" \"-\"", "\"[\"", "\"] \"" };
        CHECK(lp_counter_style_registry_add(&reg, "cyc", p, v, 4), "add cyc");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cyc", 1, buf, sizeof(buf));
        CHECK_STREQ(buf, "[*] ", "cyc marker 1");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cyc", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "[+] ", "cyc marker 2");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cyc", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "[*] ", "cyc marker 4 wraps");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cyc", 0, buf, sizeof(buf));
        CHECK_STREQ(buf, "[-] ", "cyc marker 0 wraps");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cyc", -1, buf, sizeof(buf));
        CHECK_STREQ(buf, "[+] ", "cyc marker -1 wraps without negative sign");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "cyc", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "+", "cyc counter() omits prefix/suffix");
    }

    /* 1b. fixed + explicit first-symbol-value */
    {
        const char *p[] = { "system", "symbols", "suffix" };
        const char *v[] = { "fixed 5", "\"V\" \"VI\" \"VII\"", "\") \"" };
        CHECK(lp_counter_style_registry_add(&reg, "fix5", p, v, 3), "add fix5");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "fix5", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "V) ", "fix5 5");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "fix5", 7, buf, sizeof(buf));
        CHECK_STREQ(buf, "VII) ", "fix5 7");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "fix5", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "4) ", "fix5 4 fallback keeps primary suffix");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "fix5", 8, buf, sizeof(buf));
        CHECK_STREQ(buf, "8) ", "fix5 8 fallback keeps primary suffix");
    }

    /* 1c. symbolic (default system when omitted) */
    {
        const char *p[] = { "symbols" };
        const char *v[] = { "\"*\" \"!\"" };
        CHECK(lp_counter_style_registry_add(&reg, "sym", p, v, 1), "add sym");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 1, buf, sizeof(buf));
        CHECK_STREQ(buf, "*", "sym 1");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "!", "sym 2");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 3, buf, sizeof(buf));
        CHECK_STREQ(buf, "**", "sym 3");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "!!", "sym 4");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "***", "sym 5");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "sym", 0, buf, sizeof(buf));
        CHECK_STREQ(buf, "0", "sym 0 falls back to decimal");
    }

    /* 1d. alphabetic */
    {
        const char *p[] = { "system", "symbols" };
        const char *v[] = { "alphabetic", "A B" };
        CHECK(lp_counter_style_registry_add(&reg, "ab", p, v, 2), "add ab");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 1, buf, sizeof(buf));
        CHECK_STREQ(buf, "A", "ab 1");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "B", "ab 2");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 3, buf, sizeof(buf));
        CHECK_STREQ(buf, "AA", "ab 3");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "AB", "ab 4");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "BA", "ab 5");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 6, buf, sizeof(buf));
        CHECK_STREQ(buf, "BB", "ab 6");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "ab", 0, buf, sizeof(buf));
        CHECK_STREQ(buf, "0", "ab 0 fallback");
    }

    /* 1e. numeric + pad + negative (§5.1 exact Chrome 159 parity) */
    {
        const char *p[] = { "system", "symbols", "pad", "negative" };
        const char *v[] = { "numeric", "\"0\" \"1\" \"2\" \"3\" \"4\" \"5\" \"6\" \"7\" \"8\" \"9\"", "4 \"0\"", "\"-\"" };
        CHECK(lp_counter_style_registry_add(&reg, "padneg", p, v, 4), "add padneg");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "padneg", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "0005", "padneg 5");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "padneg", -5, buf, sizeof(buf));
        CHECK_STREQ(buf, "-005", "padneg -5 (width 4 includes '-')");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "padneg", -1234, buf, sizeof(buf));
        CHECK_STREQ(buf, "-1234", "padneg -1234");
    }
    {
        const char *p[] = { "system", "symbols", "pad", "negative" };
        const char *v[] = { "numeric", "\"0\" \"1\" \"2\" \"3\" \"4\" \"5\" \"6\" \"7\" \"8\" \"9\"", "4 \"0\"", "\"(\" \")\"" };
        CHECK(lp_counter_style_registry_add(&reg, "padparen", p, v, 4), "add padparen");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "padparen", -5, buf, sizeof(buf));
        CHECK_STREQ(buf, "(05)", "padparen -5 (width 4 includes '(' and ')')");
    }
    {
        const char *p[] = { "system", "symbols", "pad" };
        const char *v[] = { "numeric", "\"0\" \"1\" \"2\" \"3\" \"4\" \"5\" \"6\" \"7\" \"8\" \"9\"", "3 \"\xE2\x98\x85\"" };
        CHECK(lp_counter_style_registry_add(&reg, "padutf8", p, v, 3), "add padutf8");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "padutf8", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "\xE2\x98\x85\xE2\x98\x85" "5", "pad UTF-8 code-point count");
    }
    {
        const char *p[] = { "system", "symbols" };
        const char *v[] = { "numeric", "\"0\" \"1\"" };
        CHECK(lp_counter_style_registry_add(&reg, "bin", p, v, 2), "add bin");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "bin", 0, buf, sizeof(buf));
        CHECK_STREQ(buf, "0", "bin 0");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "bin", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "101", "bin 5");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "bin", -10, buf, sizeof(buf));
        CHECK_STREQ(buf, "-1010", "bin -10");
    }

    /* 1f. additive */
    {
        const char *p[] = { "system", "additive-symbols" };
        const char *v[] = { "additive", "10 \"X\", 5 \"V\", 1 \"I\", 0 \"N\"" };
        CHECK(lp_counter_style_registry_add(&reg, "add1", p, v, 2), "add add1");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "add1", 0, buf, sizeof(buf));
        CHECK_STREQ(buf, "N", "add1 0");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "add1", 17, buf, sizeof(buf));
        CHECK_STREQ(buf, "XVII", "add1 17");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "add1", -2, buf, sizeof(buf));
        CHECK_STREQ(buf, "-2", "add1 -2 out of auto range falls back to decimal");
    }
    {
        const char *p[] = { "system", "additive-symbols" };
        const char *v[] = { "additive", "5 \"V\", 10 \"X\"" };
        CHECK(lp_counter_style_registry_add(&reg, "badadd", p, v, 2), "add badadd returns true");
        CHECK(!lp_counter_style_registry_has(&reg, "badadd"), "badadd rejected");
    }

    /* 1g. range + fallback chain + fallback cycle detection */
    {
        const char *p[] = { "system", "symbols", "range", "fallback", "prefix", "suffix" };
        const char *v[] = { "numeric", "\"0\" \"1\"", "1 3, 5 6", "lower-alpha", "\"<\"", "\"> \"" };
        CHECK(lp_counter_style_registry_add(&reg, "rng1", p, v, 6), "add rng1");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "rng1", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "<10> ", "rng1 2 in range");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "rng1", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "<d> ", "rng1 4 falls back to lower-alpha keeping primary < >");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "rng1", 5, buf, sizeof(buf));
        CHECK_STREQ(buf, "<101> ", "rng1 5 in second range");
    }
    {
        const char *pa[] = { "system", "symbols", "range", "fallback" };
        const char *va[] = { "fixed 1", "\"A\"", "1 1", "fbB" };
        const char *pb[] = { "system", "symbols", "range", "fallback" };
        const char *vb[] = { "fixed 2", "\"B\"", "2 2", "fbA" };
        CHECK(lp_counter_style_registry_add(&reg, "fbA", pa, va, 4), "add fbA");
        CHECK(lp_counter_style_registry_add(&reg, "fbB", pb, vb, 4), "add fbB");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "fbA", 2, buf, sizeof(buf));
        CHECK_STREQ(buf, "B", "fbA 2 -> fbB");
        lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "fbA", 3, buf, sizeof(buf));
        CHECK_STREQ(buf, "3", "fbA <-> fbB cycle breaks to decimal");
    }

    /* 1h. extends + extends with symbols rejected + extends cycle */
    {
        const char *p[] = { "system", "prefix", "suffix" };
        const char *v[] = { "extends lower-roman", "\"(\"", "\") \"" };
        CHECK(lp_counter_style_registry_add(&reg, "ext-rom", p, v, 3), "add ext-rom");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "ext-rom", 4, buf, sizeof(buf));
        CHECK_STREQ(buf, "(iv) ", "ext-rom 4");
    }
    {
        const char *p[] = { "system", "symbols" };
        const char *v[] = { "extends decimal", "\"a\"" };
        CHECK(lp_counter_style_registry_add(&reg, "bad-ext", p, v, 2), "add bad-ext");
        CHECK(!lp_counter_style_registry_has(&reg, "bad-ext"), "extends+symbols rejected");
    }
    {
        const char *p1[] = { "system", "suffix" };
        const char *v1[] = { "extends cycE2", "\": \"" };
        const char *p2[] = { "system", "suffix" };
        const char *v2[] = { "extends cycE1", "\"; \"" };
        CHECK(lp_counter_style_registry_add(&reg, "cycE1", p1, v1, 2), "add cycE1");
        CHECK(lp_counter_style_registry_add(&reg, "cycE2", p2, v2, 2), "add cycE2");
        lp_counter_style_format_marker(&reg, LP_LIST_STYLE_CUSTOM, "cycE1", 3, buf, sizeof(buf));
        CHECK_STREQ(buf, "3: ", "extends cycle falls back to decimal system with own suffix");
    }

    /* 1i. Non-overridable names rejected; custom names case-sensitive */
    {
        const char *p[] = { "system", "symbols" };
        const char *v[] = { "cyclic", "\"X\"" };
        CHECK(lp_counter_style_registry_add(&reg, "decimal", p, v, 2), "add decimal");
        CHECK(!lp_counter_style_registry_has(&reg, "decimal"), "decimal is non-overridable");
        CHECK(lp_counter_style_registry_add(&reg, "DISC", p, v, 2), "add DISC");
        CHECK(!lp_counter_style_registry_has(&reg, "disc"), "DISC is non-overridable");
        CHECK(lp_counter_style_registry_add(&reg, "CaseTest", p, v, 2), "add CaseTest");
        CHECK(lp_counter_style_registry_has(&reg, "CaseTest"), "CaseTest present");
        CHECK(!lp_counter_style_registry_has(&reg, "casetest"), "custom names case-sensitive");
    }

    /* 1j. Predefined extra built-ins & symbols() */
    lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "lower-greek", 1, buf, sizeof(buf));
    CHECK_STREQ(buf, "\xCE\xB1", "lower-greek 1 = alpha");
    lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "cjk-decimal", 23, buf, sizeof(buf));
    CHECK_STREQ(buf, "\xE4\xBA\x8C\xE4\xB8\x89", "cjk-decimal 23");
    lp_counter_style_format_counter(&reg, LP_LIST_STYLE_CUSTOM, "arabic-indic", 12, buf, sizeof(buf));
    CHECK_STREQ(buf, "\xD9\xA1\xD9\xA2", "arabic-indic 12");

    CHECK(lp_counter_style_validate_symbols_fn("symbols(\"*\" \"+\")"), "symbols default symbolic valid");
    CHECK(lp_counter_style_validate_symbols_fn("symbols(cyclic \"*\" \"+\")"), "symbols cyclic valid");
    CHECK(lp_counter_style_validate_symbols_fn("symbols(numeric \"0\" \"1\")"), "symbols numeric valid");
    CHECK(!lp_counter_style_validate_symbols_fn("symbols(numeric \"0\")"), "symbols numeric <2 invalid");
    CHECK(!lp_counter_style_validate_symbols_fn("symbols(additive \"a\")"), "symbols additive invalid");
    CHECK(!lp_counter_style_validate_symbols_fn("symbols(extends decimal)"), "symbols extends invalid");
    CHECK(!lp_counter_style_validate_symbols_fn("symbols()"), "symbols empty invalid");

    lp_counter_style_format_marker(&reg, LP_LIST_STYLE_SYMBOLS_FN, "symbols(\"*\" \"+\")", 3, buf, sizeof(buf));
    CHECK_STREQ(buf, "** ", "symbols() default symbolic + single space suffix");
    lp_counter_style_format_counter(&reg, LP_LIST_STYLE_SYMBOLS_FN, "symbols(numeric \"0\" \"1\")", 6, buf, sizeof(buf));
    CHECK_STREQ(buf, "110", "symbols(numeric) counter() has no suffix");

    lp_counter_style_registry_free(&reg);
}

/* ---- 2. Wire Fail-Closed & Byte-Identity Tests ---- */
static void test_wire_and_fail_closed(const char *cases_lpcss, const char *plain_lpcss) {
    size_t plen = 0;
    uint8_t *pbytes = read_file_bytes(plain_lpcss, &plen);
    CHECK(pbytes != NULL && plen >= 24, "read plain.lpcss");
    if (pbytes) {
        uint16_t flags = (uint16_t)pbytes[6] | ((uint16_t)pbytes[7] << 8);
        CHECK((flags & 0x8000u) == 0u, "plain sheet without @counter-style has bit-15 clear");
        LpCssStylesheet ps;
        char err[128] = {0};
        CHECK(lpcss_parse(pbytes, plen, &ps, err, sizeof(err)), "parse plain.lpcss");
        CHECK(ps.counter_style_count == 0u, "plain sheet has 0 counter_styles");
        lpcss_stylesheet_free(&ps);
        free(pbytes);
    }

    size_t clen = 0;
    uint8_t *cbytes = read_file_bytes(cases_lpcss, &clen);
    CHECK(cbytes != NULL && clen >= 24, "read cases.lpcss");
    if (!cbytes) return;

    uint16_t cflags = (uint16_t)cbytes[6] | ((uint16_t)cbytes[7] << 8);
    CHECK((cflags & 0x8000u) != 0u, "cases.lpcss sets header bit 15");

    LpCssStylesheet cs;
    char err[128] = {0};
    CHECK(lpcss_parse(cbytes, clen, &cs, err, sizeof(err)), "parse cases.lpcss");
    CHECK(cs.counter_style_count >= 10u, "cases.lpcss decoded >= 10 @counter-style rules");
    lpcss_stylesheet_free(&cs);

    /* Fail-closed: truncated payload */
    {
        LpCssStylesheet bad;
        char berr[128] = {0};
        CHECK(!lpcss_parse(cbytes, clen - 4u, &bad, berr, sizeof(berr)), "truncated @counter-style fails closed");
    }
    /* Fail-closed: trailing garbage byte */
    {
        uint8_t *ext = (uint8_t *)malloc(clen + 1u);
        memcpy(ext, cbytes, clen);
        ext[clen] = 0xAA;
        LpCssStylesheet bad;
        char berr[128] = {0};
        CHECK(!lpcss_parse(ext, clen + 1u, &bad, berr, sizeof(berr)), "trailing byte fails closed");
        free(ext);
    }
    /* Fail-closed: unknown ext_flags bit (0x10) on synthetic minimal LPCS */
    {
        uint8_t syn[24] = {
            'L','P','C','S', 1,0, 0x00,0x80,
            0,0,0,0, 0,0,0,0, 0,0,0,0,
            0x10,0,0,0
        };
        LpCssStylesheet bad;
        char berr[128] = {0};
        CHECK(!lpcss_parse(syn, sizeof(syn), &bad, berr, sizeof(berr)), "unknown ext_flags bit 0x10 fails closed");
    }
    /* Fail-closed: LP_EXT_FLAG_COUNTER_STYLE with cs_cnt == 0 */
    {
        uint8_t syn[28] = {
            'L','P','C','S', 1,0, 0x00,0x80,
            0,0,0,0, 0,0,0,0, 0,0,0,0,
            0x08,0,0,0, 0,0,0,0
        };
        LpCssStylesheet bad;
        char berr[128] = {0};
        CHECK(!lpcss_parse(syn, sizeof(syn), &bad, berr, sizeof(berr)), "counter_style cs_cnt==0 fails closed");
    }

    free(cbytes);
}

/* ---- 3. End-to-End Cascade, @supports, @media, @layer & Layout Tests ---- */
static void test_end_to_end(const char *cases_lpcss, LpTextMeasurer *tm) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(cases_lpcss, &len);
    CHECK(bytes != NULL, "read cases.lpcss for e2e");
    if (!bytes) return;

    LpCssStylesheet sheet;
    char err[128] = {0};
    CHECK(lpcss_parse(bytes, len, &sheet, err, sizeof(err)), "parse cases.lpcss e2e");

    /* @supports direct API checks */
    CHECK(lpcss_supports_declaration("list-style-type", "my-custom") == LP_SUPPORTS_TRUE, "@supports list-style-type custom");
    CHECK(lpcss_supports_declaration("list-style-type", "symbols(cyclic \"*\" \"+\")") == LP_SUPPORTS_TRUE, "@supports list-style-type symbols()");
    CHECK(lpcss_supports_declaration("list-style-type", "symbols(additive \"a\")") == LP_SUPPORTS_FALSE, "@supports rejects symbols(additive)");
    CHECK(lpcss_supports_declaration("list-style-type", "123invalid") == LP_SUPPORTS_FALSE, "@supports rejects 123invalid");
    CHECK(lpcss_supports_declaration("list-style", "my-custom inside") == LP_SUPPORTS_TRUE, "@supports list-style custom inside");
    CHECK(lpcss_supports_declaration("list-style", "square disc") == LP_SUPPORTS_FALSE, "@supports rejects list-style square disc");
    CHECK(lpcss_supports_declaration("content", "counter(x, my-custom)") == LP_SUPPORTS_TRUE, "@supports content counter(custom)");
    CHECK(lpcss_supports_declaration("content", "counter(x, symbols(numeric \"0\" \"1\"))") == LP_SUPPORTS_TRUE, "@supports content counter(symbols)");
    CHECK(lpcss_supports_declaration("content", "counter(x, symbols(extends decimal))") == LP_SUPPORTS_FALSE, "@supports rejects counter(symbols(extends))");

    g_next_id = 1u;
    LpViewMirror m;
    lp_mirror_init(&m);
    uint32_t root = add_box(&m, -1, "stage");

    uint32_t ul_layer = add_box(&m, root, "list-layer");
    uint32_t li_l1 = add_box(&m, ul_layer, "li"); add_txt(&m, li_l1, "A");
    uint32_t li_l2 = add_box(&m, ul_layer, "li"); add_txt(&m, li_l2, "B");

    uint32_t ul_media = add_box(&m, root, "list-media");
    uint32_t li_m1 = add_box(&m, ul_media, "li"); add_txt(&m, li_m1, "M");

    uint32_t ul_sup = add_box(&m, root, "list-sup");
    uint32_t li_s1 = add_box(&m, ul_sup, "li"); add_txt(&m, li_s1, "S");

    uint32_t ul_rom = add_box(&m, root, "list-rom-override");
    uint32_t li_r1 = add_box(&m, ul_rom, "li"); add_txt(&m, li_r1, "R1");
    uint32_t li_r2 = add_box(&m, ul_rom, "li"); add_txt(&m, li_r2, "R2");

    uint32_t ul_sym = add_box(&m, root, "list-symfn");
    uint32_t li_y1 = add_box(&m, ul_sym, "li"); add_txt(&m, li_y1, "Y1");
    uint32_t li_y2 = add_box(&m, ul_sym, "li"); add_txt(&m, li_y2, "Y2");
    uint32_t li_y3 = add_box(&m, ul_sym, "li"); add_txt(&m, li_y3, "Y3");

    uint32_t gc_box = add_box(&m, root, "gc-root");
    uint32_t gc_a = add_box(&m, gc_box, "gc-item"); add_txt(&m, gc_a, "One");
    uint32_t gc_b = add_box(&m, gc_box, "gc-item"); add_txt(&m, gc_b, "Two");
    uint32_t gc_sub = add_box(&m, gc_b, "gc-sub");
    uint32_t gc_b1 = add_box(&m, gc_sub, "gc-item"); add_txt(&m, gc_b1, "Sub");

    uint32_t sup_ok = add_box(&m, root, "sup-ok");
    uint32_t sup_no = add_box(&m, root, "sup-no");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpViewport vp_wide = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));

    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp_wide, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "layout build wide viewport READY");

    const LpLayoutNode *mk_l1 = find_marker_child(find_node_by_id(&doc, li_l1));
    const LpLayoutNode *mk_l2 = find_marker_child(find_node_by_id(&doc, li_l2));
    CHECK(mk_l1 != NULL && mk_l1->marker_explicit_content, "layer marker 1 exists");
    CHECK_STREQ(mk_l1 ? mk_l1->display_text : NULL, "[P] ", "layer override marker 1");
    CHECK_STREQ(mk_l2 ? mk_l2->display_text : NULL, "[Q] ", "layer override marker 2");

    const LpLayoutNode *mk_m1_wide = find_marker_child(find_node_by_id(&doc, li_m1));
    CHECK_STREQ(mk_m1_wide ? mk_m1_wide->display_text : NULL, "W1: ", "@media wide counter-style active at 800px");

    const LpLayoutNode *mk_s1 = find_marker_child(find_node_by_id(&doc, li_s1));
    CHECK_STREQ(mk_s1 ? mk_s1->display_text : NULL, "OK1. ", "@supports counter-style active");

    const LpLayoutNode *mk_r1 = find_marker_child(find_node_by_id(&doc, li_r1));
    const LpLayoutNode *mk_r2 = find_marker_child(find_node_by_id(&doc, li_r2));
    CHECK_STREQ(mk_r1 ? mk_r1->display_text : NULL, "(I) ", "overridden lower-roman 1");
    CHECK_STREQ(mk_r2 ? mk_r2->display_text : NULL, "(II) ", "overridden lower-roman 2");

    const LpLayoutNode *mk_y1 = find_marker_child(find_node_by_id(&doc, li_y1));
    const LpLayoutNode *mk_y2 = find_marker_child(find_node_by_id(&doc, li_y2));
    const LpLayoutNode *mk_y3 = find_marker_child(find_node_by_id(&doc, li_y3));
    CHECK_STREQ(mk_y1 ? mk_y1->display_text : NULL, "* ", "symbols() 1");
    CHECK_STREQ(mk_y2 ? mk_y2->display_text : NULL, "+ ", "symbols() 2");
    CHECK_STREQ(mk_y3 ? mk_y3->display_text : NULL, "** ", "symbols() 3");

    const LpLayoutNode *p_ga = find_pseudo_child(find_node_by_id(&doc, gc_a), true);
    const LpLayoutNode *p_gb1 = find_pseudo_child(find_node_by_id(&doc, gc_b1), true);
    const LpLayoutNode *p_gb1_after = find_pseudo_child(find_node_by_id(&doc, gc_b1), false);
    CHECK_STREQ(pseudo_text(p_ga), "P", "counter(sec, layered-cs) omits prefix/suffix");
    CHECK_STREQ(pseudo_text(p_gb1), "Q.P", "counters(sec, '.', layered-cs) nested");
    CHECK_STREQ(pseudo_text(p_gb1_after), "10-1", "counters(sec, '-', symbols(numeric '0' '1'))");

    const LpLayoutNode *n_ok = find_node_by_id(&doc, sup_ok);
    const LpLayoutNode *n_no = find_node_by_id(&doc, sup_no);
    CHECK(n_ok && n_ok->style.color == 0xFF16A34Au, "@supports positive rule matched");
    CHECK(n_no && n_no->style.color == 0xFF000000u, "@supports negative rules did not match");

    lp_styled_doc_free(&doc);

    /* Re-layout at 400px viewport: @media (min-width: 600px) counter-style must NOT be active! */
    lp_styled_doc_init(&doc);
    LpViewport vp_narrow = lp_viewport_make(400.0f, 600.0f, 1.0f, 1.0f, false);
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));
    st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp_narrow, &inter,
                                     NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "layout build narrow viewport READY");
    const LpLayoutNode *mk_m1_narrow = find_marker_child(find_node_by_id(&doc, li_m1));
    CHECK_STREQ(mk_m1_narrow ? mk_m1_narrow->display_text : NULL, "N1: ", "@media narrow counter-style active at 400px");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    free(bytes);
}

/* ---- 4. Live Minified Tailwind CSS v4.3.5 Integration Test ---- */
static void test_tailwind_v4(const char *tw_lpcss, LpTextMeasurer *tm) {
    size_t len = 0;
    uint8_t *bytes = read_file_bytes(tw_lpcss, &len);
    CHECK(bytes != NULL, "read tw4.lpcss");
    if (!bytes) return;

    LpCssStylesheet sheet;
    char err[128] = {0};
    CHECK(lpcss_parse(bytes, len, &sheet, err, sizeof(err)), "parse live Tailwind v4.3.5 .lpcss");
    CHECK(sheet.counter_style_count >= 1u, "Tailwind v4.3.5 preserved @counter-style rule");

    g_next_id = 1u;
    LpViewMirror m;
    lp_mirror_init(&m);
    uint32_t root = add_box(&m, -1, "w-[320px] p-2");
    uint32_t li1 = add_box(&m, root, "list-item ml-8 [list-style-type:tw-steps]");
    add_txt(&m, li1, "Step One");
    uint32_t li2 = add_box(&m, root, "list-item ml-8 [list-style-type:tw-steps]");
    add_txt(&m, li2, "Step Two");
    uint32_t li3 = add_box(&m, root, "list-item ml-8 [list-style-type:symbols(cyclic_'*'_'#')]");
    add_txt(&m, li3, "Starred");

    LpInteractionState inter = {-1, -1, -1, -1, -1, NULL, 0, 0};
    LpStyledDocument doc;
    lp_styled_doc_init(&doc);
    LpViewport vp = lp_viewport_make(800.0f, 600.0f, 1.0f, 1.0f, false);
    LpNativeFrameReport rep;
    LpNativeError nerr;
    memset(&rep, 0, sizeof(rep));
    memset(&nerr, 0, sizeof(nerr));

    LpNativeStatus st = lp_styled_doc_build_checked(&doc, &m, &sheet, tm, vp, &inter,
                                                    NULL, 0, NULL, false, &rep, &nerr);
    CHECK(st == LP_NATIVE_READY, "Tailwind v4.3.5 layout build READY");
    CHECK(rep.diagnostic_count == 0u, "Tailwind v4.3.5 0 diagnostics");

    const LpLayoutNode *mk1 = find_marker_child(find_node_by_id(&doc, li1));
    const LpLayoutNode *mk2 = find_marker_child(find_node_by_id(&doc, li2));
    const LpLayoutNode *mk3 = find_marker_child(find_node_by_id(&doc, li3));
    CHECK_STREQ(mk1 ? mk1->display_text : NULL, "S01) ", "TW4 custom @counter-style item 1");
    CHECK_STREQ(mk2 ? mk2->display_text : NULL, "S02) ", "TW4 custom @counter-style item 2");
    CHECK_STREQ(mk3 ? mk3->display_text : NULL, "* ", "TW4 arbitrary symbols() item 1");

    lp_styled_doc_free(&doc);
    lp_mirror_free(&m);
    lpcss_stylesheet_free(&sheet);
    free(bytes);
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "Usage: %s <cases.lpcss> <plain.lpcss> <tw4.lpcss>\n", argv[0]);
        return 2;
    }
    LpTextMeasurer *tm = make_mock_measurer();
    CHECK(tm != NULL, "mock measurer created");
    if (tm) {
        test_pure_engine();
        test_wire_and_fail_closed(argv[1], argv[2]);
        test_end_to_end(argv[1], tm);
        test_tailwind_v4(argv[3], tm);
        lp_measurer_destroy_callbacks(tm);
    }

    printf("M8w CSS Counter Styles 3 tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
