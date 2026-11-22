/* M3 native verification: :checked (flag 1024 / LP_PSEUDO_CHECKED),
 * :dir(ltr|rtl|other) (flag 1024 / LP_PRED_DIR_*), HTML directionality
 * resolution matching Chrome 159, LpInteractionState checked_ids &
 * root_directionality, and canonical standard-attribute context. */
#include "../../../lakeport-host/native/native_style_engine.c"
#include "../../../lakeport-host/native/json_mini.h"
#include "../../../lakeport-host/native/native_css_attributes.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks, failures;
#define CHECK(v, n) do { checks++; if (!(v)) { failures++; fprintf(stderr, "not ok %d - %s (line %d)\n", checks, n, __LINE__); } else printf("ok %d - %s\n", checks, n); } while (0)

static LpNativeStatus test_metrics(void *p, const LpNativeFontRequest *r, LpNativeFontMetrics *out, LpNativeError *e) {
    (void)p; (void)r; (void)e; *out = (LpNativeFontMetrics){10, 2, 0}; return LP_NATIVE_READY;
}
static LpNativeStatus test_measure(void *p, const LpNativeTextRequest *r, LpNativeShapedText *out, LpNativeError *e) {
    (void)p; (void)r; (void)e; *out = (LpNativeShapedText){0, 12, 0, 1}; return LP_NATIVE_READY;
}

static void push_str(LpByteBuf *b, const char *s) {
    lp_buf_push_u16(b, (uint16_t)strlen(s));
    lp_buf_push_bytes(b, (const uint8_t *)s, strlen(s));
}

/* Independent hand-encoded flag 1024 wire fixture. */
static void make_dir_checked_wire(LpByteBuf *b, uint16_t flags, uint8_t pseudo, uint8_t pred_kind, uint8_t pred_branches) {
    lp_buf_init(b);
    lp_buf_push_u32(b, LPCSS_MAGIC);
    lp_buf_push_u16(b, 1);
    lp_buf_push_u16(b, flags);
    lp_buf_push_u32(b, 2); /* string count */
    lp_buf_push_u32(b, 1); /* rule count */
    lp_buf_push_u32(b, 0); /* kf count */
    lp_buf_push_u32(b, 0); /* reg count */
    push_str(b, "color");
    push_str(b, "red");
    /* rule header */
    lp_buf_push_u16(b, 0xffff);
    lp_buf_push_u32(b, 0);
    lp_buf_push_u32(b, 0x00000100u);
    lp_buf_push_u8(b, 0);
    lp_buf_push_u32(b, 0);
    lp_buf_push_u32(b, 0);
    lp_buf_push_u8(b, 1); /* chain len */
    /* compound 0 */
    lp_buf_push_u8(b, 0); /* comb */
    lp_buf_push_u8(b, LP_TAG_MATCH_ANY);
    lp_buf_push_u8(b, pseudo);
    lp_buf_push_u8(b, 0); /* classes */
    lp_buf_push_u8(b, 0); /* attrs */
    if (flags & 4u) lp_buf_push_u8(b, 0); /* structural tests */
    if (flags & 32u) {
        if (pred_kind) {
            lp_buf_push_u8(b, 1); /* pred_count */
            lp_buf_push_u8(b, pred_kind);
            lp_buf_push_u8(b, pred_branches);
            for (uint8_t bi = 0; bi < pred_branches; bi++) {
                lp_buf_push_u8(b, 0); /* leading_comb */
                lp_buf_push_u8(b, 1); /* branch chain len */
                lp_buf_push_u8(b, 0);
                lp_buf_push_u8(b, LP_TAG_MATCH_ANY);
                lp_buf_push_u8(b, 0);
                lp_buf_push_u8(b, 0);
                lp_buf_push_u8(b, 0);
                if (flags & 4u) lp_buf_push_u8(b, 0);
                lp_buf_push_u8(b, 0); /* nested pred_count */
            }
        } else {
            lp_buf_push_u8(b, 0);
        }
    }
    /* decls */
    lp_buf_push_u16(b, 1);
    lp_buf_push_u32(b, 0);
    lp_buf_push_u32(b, 1);
    lp_buf_push_u8(b, 0);
}

static bool wire_ok(const LpByteBuf *b, LpCssStylesheet *s) {
    char err[128] = {0};
    return lpcss_parse(b->data, b->len, s, err, sizeof(err));
}

static void test_wire_flag_1024(void) {
    LpByteBuf b;
    LpCssStylesheet s = {0};

    /* Standalone :checked with flag 1024 succeeds; without flag 1024 rejects. */
    make_dir_checked_wire(&b, 1024u, LP_PSEUDO_CHECKED, 0, 0);
    CHECK(wire_ok(&b, &s), "hand-encoded flag1024 :checked parses");
    CHECK(s.rule_count == 1 && (s.rules[0].chain[0].pseudo_flags & LP_PSEUDO_CHECKED) != 0, ":checked bit preserved");
    lpcss_stylesheet_free(&s);
    for (size_t i = 0; i < b.len; i++) {
        char err[128];
        CHECK(!lpcss_parse(b.data, i, &s, err, sizeof(err)), "truncated flag1024 :checked prefix rejects");
    }
    lp_buf_free(&b);

    make_dir_checked_wire(&b, 0u, LP_PSEUDO_CHECKED, 0, 0);
    CHECK(!wire_ok(&b, &s), ":checked without flag1024 rejects");
    lp_buf_free(&b);

    /* :dir(ltr), :dir(rtl), :dir(other) require flags 32|1024 and branch_count == 0. */
    for (uint8_t k = LP_PRED_DIR_LTR; k <= LP_PRED_DIR_OTHER; k++) {
        make_dir_checked_wire(&b, 1024u | 32u, LP_PSEUDO_CHECKED, k, 0);
        CHECK(wire_ok(&b, &s), "hand-encoded flag1056 :dir() + :checked parses");
        CHECK(s.rule_count == 1 && s.rules[0].chain[0].pred_count == 1 && s.rules[0].chain[0].preds[0].kind == k, ":dir() kind preserved");
        lpcss_stylesheet_free(&s);
        lp_buf_free(&b);

        make_dir_checked_wire(&b, 32u, 0, k, 0);
        CHECK(!wire_ok(&b, &s), ":dir() without flag1024 rejects");
        lp_buf_free(&b);

        make_dir_checked_wire(&b, 1024u | 32u, 0, k, 1);
        CHECK(!wire_ok(&b, &s), ":dir() with non-zero branches rejects");
        lp_buf_free(&b);
    }

    /* Unknown flag 4096 rejects. */
    make_dir_checked_wire(&b, 4096u, 0, 0, 0);
    CHECK(!wire_ok(&b, &s), "unknown flag 4096 rejects");
    lp_buf_free(&b);
}

/* Test callback supplying a single "dir" attribute value (or NULL for absent). */
static LpAttributeAvailability dir_attr_cb(const LpStyleQueryNode *node, const char *name,
                                           const char **value, size_t *length, void *ctx) {
    (void)node;
    if (strcmp(name, "dir") == 0) {
        const char *d = (const char *)ctx;
        if (!d) return LP_ATTRIBUTE_ABSENT;
        *value = d;
        *length = strlen(d);
        return LP_ATTRIBUTE_PRESENT;
    }
    return LP_ATTRIBUTE_ABSENT;
}

static LpAttributeAvailability unknown_attr_cb(const LpStyleQueryNode *node, const char *name,
                                               const char **value, size_t *length, void *ctx) {
    (void)node; (void)name; (void)value; (void)length; (void)ctx;
    return LP_ATTRIBUTE_UNKNOWN;
}

static LpSelectorResult eval_sel(const char *selector, const LpStyleQueryNode *node) {
    char css[2048];
    snprintf(css, sizeof(css), "%s { color: red; }", selector);
    LpCssStylesheet s = {0};
    lpcss_supplement_from_css(&s, css, strlen(css));
    LpSelectorResult r = s.rule_count ? lpcss_selector_evaluate(&s.rules[0], node) : LP_SELECTOR_UNKNOWN;
    lpcss_stylesheet_free(&s);
    return r;
}

static void test_chrome159_dir_and_checked_semantics(void) {
    char *peer_cls[] = {"peer"};
    char *target_cls[] = {"peer-checked:block", "rtl:ps-6", "target"};
    LpNodeStyle peer_rec = {.classes = peer_cls, .class_count = 1};
    LpNodeStyle target_rec = {.classes = target_cls, .class_count = 3};

    /* Document -> html(no dir) -> body -> div(dir=rtl) -> span(dir=ltr) -> leaf(no dir) */
    LpStyleQueryNode doc = {.tag_kind = LP_TAG_KIND_DOCUMENT};
    LpStyleQueryNode html = {.tag_kind = LP_TAG_KIND_HTML, .style_parent = &doc, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = NULL};
    LpStyleQueryNode body = {.tag_kind = LP_TAG_KIND_BODY, .style_parent = &html, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = NULL};
    LpStyleQueryNode rtl_div = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)"RTL"};
    LpStyleQueryNode rtl_child = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &rtl_div, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = NULL, .record = &target_rec};
    LpStyleQueryNode bogus_in_rtl = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &rtl_div, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)"bogus"};
    LpStyleQueryNode ws_in_rtl = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &rtl_div, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)" ltr "};
    LpStyleQueryNode ltr_override = {.tag_kind = LP_TAG_KIND_SPAN, .style_parent = &rtl_div, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)"LtR"};
    LpStyleQueryNode ltr_leaf = {.tag_kind = LP_TAG_KIND_P, .style_parent = &ltr_override, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = NULL};
    LpStyleQueryNode auto_dir = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &rtl_div, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)"auto"};
    LpStyleQueryNode foo_dir = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = (void *)"foo"};
    LpStyleQueryNode no_cb = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body};
    LpStyleQueryNode unk_cb = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body, .standard_attribute_query = unknown_attr_cb};

    /* Default document directionality is LTR (Chrome 159). */
    CHECK(eval_sel(":dir(ltr)", &html) == LP_SELECTOR_TRUE, "html default :dir(ltr) is TRUE");
    CHECK(eval_sel(":dir(rtl)", &html) == LP_SELECTOR_FALSE, "html default :dir(rtl) is FALSE");
    CHECK(eval_sel(":dir(LTR)", &body) == LP_SELECTOR_TRUE, "body inherits case-insensitive :dir(LTR)");

    /* Explicit RTL + inheritance + case insensitivity. */
    CHECK(eval_sel(":dir(rtl)", &rtl_div) == LP_SELECTOR_TRUE, "dir=RTL matches :dir(rtl)");
    CHECK(eval_sel(":dir(ltr)", &rtl_div) == LP_SELECTOR_FALSE, "dir=RTL does not match :dir(ltr)");
    CHECK(eval_sel(":dir(rtl)", &rtl_child) == LP_SELECTOR_TRUE, "child inherits rtl");
    CHECK(eval_sel(":not(:dir(ltr))", &rtl_child) == LP_SELECTOR_TRUE, ":not(:dir(ltr)) in rtl is TRUE");

    /* Invalid dir values ("bogus", " ltr ") inherit parent directionality (Chrome 159). */
    CHECK(eval_sel(":dir(rtl)", &bogus_in_rtl) == LP_SELECTOR_TRUE, "dir=bogus inherits parent rtl");
    CHECK(eval_sel(":dir(rtl)", &ws_in_rtl) == LP_SELECTOR_TRUE, "dir=' ltr ' with whitespace is invalid and inherits parent rtl");

    /* Nested LTR override inside RTL. */
    CHECK(eval_sel(":dir(ltr)", &ltr_override) == LP_SELECTOR_TRUE, "dir=LtR overrides rtl to ltr");
    CHECK(eval_sel(":dir(ltr)", &ltr_leaf) == LP_SELECTOR_TRUE, "leaf inherits overridden ltr");
    CHECK(eval_sel(":dir(rtl)", &ltr_leaf) == LP_SELECTOR_FALSE, "leaf in overridden ltr is not rtl");

    /* :dir(foo) is ALWAYS false, even when dir="foo" (Chrome 159). */
    CHECK(eval_sel(":dir(foo)", &foo_dir) == LP_SELECTOR_FALSE, ":dir(foo) is always FALSE even on dir=foo");
    CHECK(eval_sel(":not(:dir(foo))", &foo_dir) == LP_SELECTOR_TRUE, ":not(:dir(foo)) is always TRUE");
    CHECK(eval_sel(":dir(ltr)", &foo_dir) == LP_SELECTOR_TRUE, "dir=foo inherits default ltr");

    /* Fail-closed UNKNOWN cases: dir="auto", missing callback, UNKNOWN callback. */
    CHECK(eval_sel(":dir(rtl)", &auto_dir) == LP_SELECTOR_UNKNOWN, "dir=auto resolves UNKNOWN for :dir(rtl)");
    CHECK(eval_sel(":not(:dir(rtl))", &auto_dir) == LP_SELECTOR_UNKNOWN, "dir=auto stays UNKNOWN under :not()");
    CHECK(eval_sel(":dir(rtl)", &no_cb) == LP_SELECTOR_UNKNOWN, "missing standard_attribute_query resolves UNKNOWN");
    CHECK(eval_sel(":dir(rtl)", &unk_cb) == LP_SELECTOR_UNKNOWN, "UNKNOWN attribute callback resolves UNKNOWN");
    CHECK(eval_sel(":dir(foo)", &no_cb) == LP_SELECTOR_FALSE, ":dir(foo) is FALSE even without callback");

    /* Pseudo-element inherits originating element directionality. */
    LpStyleQueryNode rtl_before = rtl_child;
    rtl_before.pseudo_flags = LP_PSEUDO_BEFORE;
    rtl_before.style_parent = &rtl_child;
    rtl_before.originating_element = &rtl_child;
    CHECK(eval_sel(".target:dir(rtl)::before", &rtl_before) == LP_SELECTOR_TRUE, "::before inherits originating rtl");
    LpStyleQueryNode orphan_before = rtl_before;
    orphan_before.originating_element = NULL;
    CHECK(eval_sel(".target:dir(rtl)::before", &orphan_before) == LP_SELECTOR_UNKNOWN, "::before without originating element is UNKNOWN");

    /* Tailwind rtl: selector pattern (exact v4 output). */
    const char *tw_rtl = ".rtl\\:ps-6:where(:dir(rtl), [dir=\"rtl\"], [dir=\"rtl\"] *)";
    CHECK(eval_sel(tw_rtl, &rtl_child) == LP_SELECTOR_TRUE, "Tailwind rtl: matches inside dir=RTL");
    LpStyleQueryNode ltr_target = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body, .standard_attribute_query = dir_attr_cb, .standard_attribute_context = NULL, .record = &target_rec};
    CHECK(eval_sel(tw_rtl, &ltr_target) == LP_SELECTOR_FALSE, "Tailwind rtl: is FALSE (never UNKNOWN) in default LTR");

    /* :checked and Tailwind peer-checked: pattern. */
    LpStyleQueryNode peer = {.tag_kind = LP_TAG_KIND_INPUT, .style_parent = &body, .record = &peer_rec};
    LpStyleQueryNode sib = {.tag_kind = LP_TAG_KIND_DIV, .style_parent = &body, .record = &target_rec};
    const LpStyleQueryNode *kids[] = {&peer, &sib};
    body.children = kids;
    body.child_count = 2;

    const char *tw_peer_checked = ".peer-checked\\:block:is(:where(.peer):checked ~ *)";
    CHECK(eval_sel("input:checked", &peer) == LP_SELECTOR_FALSE, "unchecked input does not match :checked");
    CHECK(eval_sel("input:not(:checked)", &peer) == LP_SELECTOR_TRUE, "unchecked input matches :not(:checked)");
    CHECK(eval_sel(tw_peer_checked, &sib) == LP_SELECTOR_FALSE, "peer-checked:block false when peer unchecked");

    peer.pseudo_flags = LP_PSEUDO_CHECKED;
    CHECK(eval_sel("input:checked", &peer) == LP_SELECTOR_TRUE, "checked input matches :checked");
    CHECK(eval_sel("input:not(:checked)", &peer) == LP_SELECTOR_FALSE, "checked input fails :not(:checked)");
    CHECK(eval_sel(tw_peer_checked, &sib) == LP_SELECTOR_TRUE, "peer-checked:block true when peer checked");
    CHECK(eval_sel(":has(~ .peer-checked\\:block)", &peer) == LP_SELECTOR_TRUE, ":has composes with checked peer");
}

static void test_canonical_frame_and_tailwind(const char *vectors_pub, const char *tw_lpcss_path) {
    char error[256] = {0};
    size_t n = 0;
    char *bytes = jm_read_file(vectors_pub, &n);
    CHECK(bytes != NULL, "read canonical vectors.pub");
    if (!bytes) return;
    LpReplyMessage reply = {0};
    CHECK(lp_reply2_decode((uint8_t *)bytes, n, &reply, error, sizeof(error)), "decode vectors.pub");
    free(bytes);

    LpViewMirror mirror;
    lp_mirror_init(&mirror);
    CHECK(lp_mirror_install_reply(&mirror, &reply, true, error, sizeof(error)), "install canonical mirror");
    lp_reply2_free(&reply);

    LpNativeEngine *engine = NULL;
    LpNativeHostCallbacks cb = {.font_metrics = test_metrics, .measure_text = test_measure};
    CHECK(lp_native_engine_create(&cb, &engine, NULL) == LP_NATIVE_READY, "create native engine");

    /* Check expanded canonical known-absent standard attributes on a canonical element (id=1). */
    const LpMirrorNode *first = lp_mirror_get(&mirror, 1);
    CHECK(first != NULL, "find canonical node 1");
    const char *known_absent[] = {
        "dir", "hidden", "open", "inert", "readonly", "required", "checked", "selected", "multiple",
        "aria-expanded", "aria-busy", "aria-checked", "aria-current", "aria-hidden",
        "aria-pressed", "aria-readonly", "aria-required", "aria-selected"
    };
    for (size_t i = 0; i < sizeof(known_absent) / sizeof(known_absent[0]); i++) {
        const char *val = NULL;
        size_t len = SIZE_MAX;
        CHECK(lp_canonical_standard_attribute(NULL, known_absent[i], &val, &len, (void *)first) == LP_ATTRIBUTE_ABSENT,
              known_absent[i]);
    }
    /* Negative control: unknown platform attributes remain UNKNOWN. */
    {
        const char *val = NULL;
        size_t len = SIZE_MAX;
        CHECK(lp_canonical_standard_attribute(NULL, "aria-controls", &val, &len, (void *)first) == LP_ATTRIBUTE_UNKNOWN,
              "unmodeled aria-controls remains LP_ATTRIBUTE_UNKNOWN");
    }

    /* Full layout test with LpInteractionState.checked_ids & root_directionality. */
    const uint8_t hdr[24] = {'L', 'P', 'C', 'S', 1};
    LpNativeStylesheet *sheet = NULL;
    CHECK(lp_native_stylesheet_parse(hdr, sizeof(hdr), &sheet, NULL) == LP_NATIVE_READY, "parse empty base sheet");
    const char *rules_css =
        "html[dir=\"rtl\"] { font-size: 20px; }\n"
        "div:dir(rtl) { padding-left: 24px; }\n"
        "div:dir(ltr) { padding-left: 8px; }\n"
        "div:checked { padding-top: 19px; }\n"
        "div:not([hidden]):not([aria-expanded=\"true\"]) { margin-top: 7px; }\n";
    CHECK(lpcss_supplement_from_css(&sheet->sheet, rules_css, strlen(rules_css)), "supplement M3 layout rules");

    int64_t checked[] = {1};
    LpInteractionState inter_ltr = {-1, -1, -1, -1, -1, NULL, 0, LP_DIR_INHERIT};
    LpNativeFrame *frame = NULL;
    LpNativeFrameRequest req = {
        .host_epoch = {1, 1, 1},
        .mirror = &mirror,
        .stylesheet = sheet,
        .viewport = lp_viewport_make(640, 480, 1, 1, false),
        .interaction = &inter_ltr
    };
    CHECK(lp_native_frame_build(engine, &req, &frame, NULL, NULL) == LP_NATIVE_READY, "build canonical LTR frame");
    const LpLayoutNode *n1 = lp_native_frame_find(frame, 1);
    CHECK(n1 != NULL, "find node 1 in LTR frame");
    if (n1) {
        CHECK(n1->style.padding_left.kind == LP_LEN_VALUE && lp_len_resolve(n1->style.padding_left, 640) == 8.0f, "LTR :dir(ltr) sets padding-left: 8px");
        CHECK(n1->style.padding_top.kind == LP_LEN_AUTO || lp_len_resolve(n1->style.padding_top, 640) == 0.0f, "unchecked node 1 has no :checked padding-top");
        CHECK(n1->style.margin_top.kind == LP_LEN_VALUE && lp_len_resolve(n1->style.margin_top, 640) == 7.0f, "canonical :not([hidden]):not([aria-expanded=true]) matches");
    }
    lp_native_frame_release(frame);
    frame = NULL;

    LpInteractionState inter_rtl = {-1, -1, -1, -1, -1, checked, 1, LP_DIR_RTL};
    req.interaction = &inter_rtl;
    CHECK(lp_native_frame_build(engine, &req, &frame, NULL, NULL) == LP_NATIVE_READY, "build canonical RTL + checked frame");
    n1 = lp_native_frame_find(frame, 1);
    CHECK(n1 != NULL, "find node 1 in RTL frame");
    if (n1) {
        CHECK(n1->style.padding_left.kind == LP_LEN_VALUE && lp_len_resolve(n1->style.padding_left, 640) == 24.0f, "RTL :dir(rtl) sets padding-left: 24px");
        CHECK(n1->style.padding_top.kind == LP_LEN_VALUE && lp_len_resolve(n1->style.padding_top, 640) == 19.0f, "checked_ids={1} activates :checked padding-top: 19px");
        CHECK(n1->style.font_size == 20.0f, "html[dir=\"rtl\"] inherits font-size: 20px into document tree");
    }
    lp_native_frame_release(frame);
    frame = NULL;

    /* Invalid root_directionality=99 must fail closed (UNKNOWN -> neither :dir(ltr) nor :dir(rtl)). */
    LpInteractionState inter_bad_dir = {-1, -1, -1, -1, -1, NULL, 0, 99};
    req.interaction = &inter_bad_dir;
    CHECK(lp_native_frame_build(engine, &req, &frame, NULL, NULL) == LP_NATIVE_READY, "build frame with invalid root_directionality=99");
    n1 = lp_native_frame_find(frame, 1);
    CHECK(n1 != NULL && (n1->style.padding_left.kind == LP_LEN_AUTO || lp_len_resolve(n1->style.padding_left, 640) == 0.0f),
          "invalid root_directionality fails closed without matching :dir(ltr) or :dir(rtl)");
    lp_native_frame_release(frame);
    frame = NULL;
    lp_native_stylesheet_release(sheet);

    /* Optional: live compiled Tailwind v4 .lpcss parse + cascade verification. */
    if (tw_lpcss_path && *tw_lpcss_path) {
        size_t tlen = 0;
        char *tbytes = jm_read_file(tw_lpcss_path, &tlen);
        CHECK(tbytes != NULL && tlen > 24, "read compiled Tailwind v4 .lpcss");
        if (tbytes) {
            LpNativeStylesheet *tw_sheet = NULL;
            LpNativeError tw_err = {0};
            LpNativeStatus st = lp_native_stylesheet_parse((const uint8_t *)tbytes, tlen, &tw_sheet, &tw_err);
            CHECK(st == LP_NATIVE_READY, "lp_native_stylesheet_parse accepts compiled Tailwind v4 .lpcss with flag 1024");
            free(tbytes);
            if (tw_sheet) {
                req.stylesheet = tw_sheet;
                req.interaction = &inter_ltr;
                CHECK(lp_native_frame_build(engine, &req, &frame, NULL, NULL) == LP_NATIVE_READY, "Tailwind v4 .lpcss builds canonical LTR frame");
                lp_native_frame_release(frame);
                frame = NULL;
                req.interaction = &inter_rtl;
                CHECK(lp_native_frame_build(engine, &req, &frame, NULL, NULL) == LP_NATIVE_READY, "Tailwind v4 .lpcss builds canonical RTL frame");
                lp_native_frame_release(frame);
                frame = NULL;
                lp_native_stylesheet_release(tw_sheet);
            }
        }
    }

    lp_native_engine_release(engine);
    lp_mirror_free(&mirror);
}

int main(int argc, char **argv) {
    if (argc < 2 || argc > 3) {
        fprintf(stderr, "usage: %s <vectors.pub> [tailwind.lpcss]\n", argv[0]);
        return 2;
    }
    test_wire_flag_1024();
    test_chrome159_dir_and_checked_semantics();
    test_canonical_frame_and_tailwind(argv[1], argc == 3 ? argv[2] : NULL);
    printf("1..%d\n", checks);
    return failures ? 1 : 0;
}
