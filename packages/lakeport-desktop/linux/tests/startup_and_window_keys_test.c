/*
 * Linux Native Host Regression Test:
 *   1. Initial LP_NAMED_NAVIGATE delivery on fresh routed startup (including "/"),
 *      explicit --url override, unrouted no-op, and safe same-URL navigation.
 *   2. Window-level key routing (LP_EVENT_KEY_DOWN / LP_EVENT_KEY_UP) when no
 *      control has keyboard focus (focus_id == -1): BFS root-most subscriber
 *      selection, focused-ancestor priority, and canonical wire payload checks.
 *
 * Includes actual `lakeport_linux_host.c`; only the LP2 dispatch boundary is
 * stubbed so host startup and key routing execute verbatim without a display.
 */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct HostApp;
struct LpElementEvent;

static bool test_element_capture(struct HostApp *app, uint32_t id, uint32_t gen,
                                 const struct LpElementEvent *e,
                                 const uint8_t *bytes, size_t n);
#define LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK test_element_capture

#include "../lakeport_linux_host.c"
#include "complete_element_fixture.h"

/* ---- LP2 mock runtime recording named dispatches and answering with valid frames ---- */

typedef struct {
    uint32_t message_id;
    char     url[256];
} RecordedNamed;

static RecordedNamed g_named[32];
static size_t        g_named_count = 0;
static bool          g_mock_routed = true;
static char          g_mock_route[256] = "/";
static uint32_t      g_mock_commit = 0;
static bool          g_emit_startup_effect = false;
static bool          g_refuse_navigate = false;

static uint8_t       g_in_buf[65536];
static uint8_t       g_pub_buf[65536];
static uint8_t       g_held_buf[65536];
static uint32_t      g_pub_len = 0;
static uint32_t      g_held_len = 0;
static uint32_t      g_token = 0;
static uint32_t      g_lifecycle = LP_UNINIT;
static LpByteBuf     g_pending_effect = {0};

static void mock_reset(bool routed, const char *initial_route, bool emit_startup_effect) {
    g_named_count = 0;
    g_mock_routed = routed;
    snprintf(g_mock_route, sizeof(g_mock_route), "%s", initial_route ? initial_route : "/");
    g_mock_commit = 0;
    g_emit_startup_effect = emit_startup_effect;
    g_refuse_navigate = false;
    g_pub_len = 0;
    g_held_len = 0;
    g_token = 0;
    g_lifecycle = LP_UNINIT;
    lp_buf_free(&g_pending_effect);
    lp_buf_init(&g_pending_effect);
}

static void encode_mock_reply(LpEpoch ep, uint32_t seq, uint32_t commit,
                              uint32_t outcome, uint32_t phase, uint32_t released_through,
                              const LpRawRecord *extra_recs, size_t extra_count,
                              const uint8_t *held_cmd, size_t held_cmd_len,
                              const uint8_t *pres_cmd, size_t pres_cmd_len) {
    bool has_held = (outcome == LP_OUTCOME_COMMITTED);
    uint32_t hdr_nums[18] = {
        outcome, 0u,
        ep.owner, ep.lifetime, ep.reload,
        1u, commit, seq + 1u,
        phase, released_through,
        has_held ? 1u : 0u, has_held ? commit : 0u, held_cmd ? 1u : 0u,
        0u, 0u, 0u,
        1u, 0u
    };
    LpRawRecord recs[16];
    size_t rcount = 0;
    recs[rcount++] = (LpRawRecord){ .tag = LP_TAG_HEADER, .numbers = hdr_nums, .num_count = 18 };
    for (size_t i = 0; i < extra_count && rcount < 15; i++) {
        recs[rcount++] = extra_recs[i];
    }
    uint32_t pres_nums[1024];
    if (pres_cmd && pres_cmd_len > 0 && rcount < 16) {
        size_t words = (pres_cmd_len + 3u) / 4u;
        assert(words + 3u <= 1024u);
        pres_nums[0] = commit;
        pres_nums[1] = 0u;
        pres_nums[2] = (uint32_t)pres_cmd_len;
        memset(&pres_nums[3], 0, words * sizeof(uint32_t));
        memcpy(&pres_nums[3], pres_cmd, pres_cmd_len);
        recs[rcount++] = (LpRawRecord){ .tag = LP_TAG_PRESENTED, .numbers = pres_nums, .num_count = 3u + words };
    }
    LpByteBuf pub = {0};
    lp_buf_init(&pub);
    assert(lp_raw_encode(LP_SCHEMA_VERSION, recs, rcount, &pub));
    assert(pub.len <= sizeof(g_pub_buf));
    memcpy(g_pub_buf, pub.data, pub.len);
    g_pub_len = (uint32_t)pub.len;
    lp_buf_free(&pub);

    g_held_len = 0;
    if (outcome == LP_OUTCOME_COMMITTED) {
        uint32_t sh_nums[9] = {
            ep.owner, ep.lifetime, ep.reload,
            seq, 1u, commit, commit,
            held_cmd ? 1u : 0u, held_cmd ? (uint32_t)held_cmd_len : 0u
        };
        LpRawRecord srecs[2];
        size_t scount = 0;
        srecs[scount++] = (LpRawRecord){ .tag = LP_TAG_SNAP_HEADER, .numbers = sh_nums, .num_count = 9 };
        uint32_t img_nums[1024];
        if (held_cmd && held_cmd_len > 0) {
            size_t words = (held_cmd_len + 3u) / 4u;
            assert(words + 1u <= 1024u);
            img_nums[0] = (uint32_t)held_cmd_len;
            memset(&img_nums[1], 0, words * sizeof(uint32_t));
            memcpy(&img_nums[1], held_cmd, held_cmd_len);
            srecs[scount++] = (LpRawRecord){ .tag = LP_TAG_SNAP_IMAGE, .numbers = img_nums, .num_count = 1u + words };
        }
        LpByteBuf held = {0};
        lp_buf_init(&held);
        assert(lp_raw_encode(LP_SCHEMA_VERSION, srecs, scount, &held));
        assert(held.len <= sizeof(g_held_buf));
        memcpy(g_held_buf, held.data, held.len);
        g_held_len = (uint32_t)held.len;
        lp_buf_free(&held);
    }
}

static LpDataTerm *make_root_props_term(bool routed, const char *route_url) {
    LpDataTerm *term = props(ct(3, 0, nat(0)), none());
    if (routed) {
        LpDataTerm *field = term->a;
        for (unsigned i = 0; i < 4; i++) field = field->b;
        tf(field->a);
        field->a = some(R(s(route_url), node(LP_TERM_BOOL_FALSE)));
    }
    return term;
}

static void encode_kv_set_effect(uint64_t req_id, const char *key, const char *val, LpByteBuf *out) {
    /* moduleEpoch=1, Code.prod nat (prod nat (prod string string)) */
    LpDataTerm *t = pair(nat(4u), pair(nat(req_id), pair(s(key), s(val))));
    LpDataCode *c_nat = NULL;
    /* Code tags: 6=prod, 2=nat, 4=string -> prod(nat, prod(nat, prod(string, string))) */
    const uint8_t code_bytes[] = { 6, 2, 6, 2, 6, 4, 4 };
    assert(lp_data_code_decode(code_bytes, sizeof(code_bytes), &c_nat, NULL, 0));
    LpDataPayload p = {0};
    p.module_epoch_len = lp_u64_to_nat(1u, p.module_epoch_le);
    p.code = c_nat;
    p.term = t;
    assert(lp_data_encode(&p, out, NULL, 0));
    lp_data_code_free(c_nat);
    tf(t);
}

uint32_t lp_open(void) { return 1u; }
int32_t lp_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t held) { (void)h; (void)i; (void)p; (void)held; return LP_OK; }
int32_t lp_release(uint32_t h) { (void)h; return LP_OK; }
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t lp_init(uint32_t h) { (void)h; g_lifecycle = LP_READY; return LP_OK; }
int32_t lp_dispose(uint32_t h) { (void)h; g_lifecycle = LP_DISPOSED; return LP_OK; }
uint32_t lp_lifecycle(uint32_t h) { (void)h; return g_lifecycle; }
uint32_t lp_in_cap(uint32_t h) { (void)h; return (uint32_t)sizeof(g_in_buf); }
uint32_t lp_public_cap(uint32_t h) { (void)h; return (uint32_t)sizeof(g_pub_buf); }
uint32_t lp_held_cap(uint32_t h) { (void)h; return (uint32_t)sizeof(g_held_buf); }
uintptr_t lp_in_buf(uint32_t h) { (void)h; return (uintptr_t)g_in_buf; }
uint32_t lp_call_token(uint32_t h) { (void)h; return g_token; }
uintptr_t lp_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; return (uintptr_t)g_pub_buf; }
uint32_t lp_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; return g_pub_len; }
uintptr_t lp_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; return (uintptr_t)g_held_buf; }
uint32_t lp_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; return g_held_len; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
int32_t lp_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; return LP_FRAME_INSTALLED; }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

int32_t lp_dispatch(uint32_t h, uint32_t in_len, uint32_t pub_cap, uint32_t held_cap) {
    (void)h; (void)pub_cap; (void)held_cap;
    g_token++;
    LpRawFrame frame = {0};
    char err[128] = {0};
    assert(lp_raw_decode(g_in_buf, in_len, &frame, err, sizeof(err)));
    assert(frame.record_count >= 1);
    const LpRawRecord *req = &frame.records[0];
    LpEpoch ep = { req->numbers[0], req->numbers[1], req->numbers[2] };
    uint32_t seq = req->numbers[3];

    if (req->tag == LP_TAG_INITIALIZE) {
        g_mock_commit = 1u;
        LpDataTerm *root_term = make_root_props_term(g_mock_routed, g_mock_route);
        uint32_t create_nums[1] = { 1u };
        uint32_t place_nums[4] = { 1u, 0u, 0u, 0u };
        LpRawRecord ops[2] = {
            { .tag = LP_TAG_CREATE_ELEMENT, .numbers = create_nums, .num_count = 1, .payload = root_term },
            { .tag = LP_TAG_PLACE, .numbers = place_nums, .num_count = 4 }
        };
        encode_mock_reply(ep, seq, g_mock_commit, LP_OUTCOME_COMMITTED, LP_PHASE_AWAIT_ACK, 0u,
                          ops, 2, NULL, 0, NULL, 0);
        tf(root_term);
    } else if (req->tag == LP_TAG_ACK) {
        const uint8_t *pres = g_pending_effect.len ? g_pending_effect.data : NULL;
        size_t pres_len = g_pending_effect.len;
        encode_mock_reply(ep, seq, g_mock_commit, LP_OUTCOME_PRESENTED, LP_PHASE_IDLE, g_mock_commit,
                          NULL, 0, NULL, 0, pres, pres_len);
        g_pending_effect.len = 0;
    } else if (req->tag == LP_TAG_NAMED) {
        uint32_t msg_id = req->numbers[5];
        if (msg_id == LP_NAMED_NAVIGATE) {
            uint32_t blen = req->numbers[6];
            uint8_t payload_bytes[1024];
            assert(blen <= sizeof(payload_bytes));
            memcpy(payload_bytes, &req->numbers[7], blen);
            LpDataPayload dp = {0};
            assert(lp_data_decode(payload_bytes, blen, &dp, err, sizeof(err)));
            assert(dp.term && dp.term->tag == LP_TERM_STRING);
            size_t ulen = dp.term->blob_len < sizeof(g_mock_route) - 1 ? dp.term->blob_len : sizeof(g_mock_route) - 1;
            memcpy(g_mock_route, dp.term->blob, ulen);
            g_mock_route[ulen] = '\0';
            if (g_named_count < 32) {
                g_named[g_named_count].message_id = msg_id;
                snprintf(g_named[g_named_count].url, sizeof(g_named[g_named_count].url), "%s", g_mock_route);
                g_named_count++;
            }
            lp_data_payload_free(&dp);

            if (g_refuse_navigate) {
                g_pub_len = 0;
                g_held_len = 0;
                lp_raw_frame_free(&frame);
                return LP_FRAME_REFUSED;
            }

            g_mock_commit++;
            LpDataTerm *root_term = make_root_props_term(true, g_mock_route);
            LpDataTerm *set_pair = pair(root_term, ct(5, 0, unit()));
            uint32_t set_nums[1] = { 1u };
            LpRawRecord ops[1] = {
                { .tag = LP_TAG_SET_ELEMENT, .numbers = set_nums, .num_count = 1, .payload = set_pair }
            };
            g_pending_effect.len = 0;
            if (g_emit_startup_effect) {
                encode_kv_set_effect(1u, "boot_route", g_mock_route, &g_pending_effect);
            }
            encode_mock_reply(ep, seq, g_mock_commit, LP_OUTCOME_COMMITTED, LP_PHASE_AWAIT_ACK, g_mock_commit - 1u,
                              ops, 1,
                              g_pending_effect.len ? g_pending_effect.data : NULL, g_pending_effect.len,
                              NULL, 0);
            tf(set_pair);
        } else if (msg_id == LP_NAMED_EFFECT_RESP) {
            if (g_named_count < 32) {
                g_named[g_named_count].message_id = msg_id;
                snprintf(g_named[g_named_count].url, sizeof(g_named[g_named_count].url), "effect_resp");
                g_named_count++;
            }
            g_mock_commit++;
            encode_mock_reply(ep, seq, g_mock_commit, LP_OUTCOME_COMMITTED, LP_PHASE_AWAIT_ACK, g_mock_commit - 1u,
                              NULL, 0, NULL, 0, NULL, 0);
        } else {
            assert(!"unexpected named message id");
        }
    } else {
        assert(!"unexpected request tag");
    }

    lp_raw_frame_free(&frame);
    return LP_FRAME_INSTALLED;
}

/* ---- Captured key element events ---- */

typedef struct {
    uint32_t           id;
    LpElementEventKind kind;
    char               key[32];
    char               code[32];
    bool               repeat;
    LpModifiers        modifiers;
} CapturedKey;

static CapturedKey g_keys[16];
static size_t      g_key_count = 0;

static bool test_element_capture(HostApp *app, uint32_t id, uint32_t gen,
                                 const LpElementEvent *e,
                                 const uint8_t *bytes, size_t n) {
    (void)app; (void)gen;
    LpRawFrame f = {0};
    assert(lp_raw_decode(bytes, n, &f, NULL, 0));
    lp_raw_frame_free(&f);
    if (g_key_count < 16 && (e->kind == LP_EVENT_KEY_DOWN || e->kind == LP_EVENT_KEY_UP)) {
        CapturedKey *ck = &g_keys[g_key_count++];
        ck->id = id;
        ck->kind = e->kind;
        snprintf(ck->key, sizeof(ck->key), "%.*s", (int)e->data.key.key_len, e->data.key.key ? e->data.key.key : "");
        snprintf(ck->code, sizeof(ck->code), "%.*s", (int)e->data.key.code_len, e->data.key.code ? e->data.key.code : "");
        ck->repeat = e->data.key.repeat;
        ck->modifiers = e->data.key.modifiers;
    }
    return true;
}

static LpElementValue *decode_fixture(LpDataTerm *t) {
    LpElementDecodeContext c = {0};
    LpElementValue *v = NULL;
    assert(lp_element_props_decode(&c, t, &v));
    tf(t);
    return v;
}

static LpElementValue *make_box_props(bool enabled, bool sub_down, bool sub_up) {
    LpDataTerm *term = props(ct(3, 0, nat(0)), none());
    LpDataTerm *enabled_field = term->a->b->b->a;
    enabled_field->tag = enabled ? LP_TERM_BOOL_TRUE : LP_TERM_BOOL_FALSE;
    LpDataTerm *ev_field = term->a->b->b->b;
    LpDataTerm *evs[2];
    size_t n = 0;
    if (sub_down) evs[n++] = R(nat(LP_EVENT_KEY_DOWN), unit());
    if (sub_up) evs[n++] = R(nat(LP_EVENT_KEY_UP), unit());
    if (n > 0) {
        tf(ev_field->a);
        ev_field->a = seq(evs, n);
    }
    return decode_fixture(term);
}

static LpNativeStatus test_font(void *ctx, const LpNativeFontRequest *req,
                                LpNativeFontMetrics *out, LpNativeError *err) {
    (void)ctx; (void)req; (void)err;
    *out = (LpNativeFontMetrics){ 10.0f, 2.0f, 0.0f };
    return LP_NATIVE_READY;
}

static LpNativeStatus test_shape(void *ctx, const LpNativeTextRequest *req,
                                 LpNativeShapedText *out, LpNativeError *err) {
    (void)ctx; (void)err;
    float w = (float)req->text.length * 8.0f;
    *out = (LpNativeShapedText){ w, 16.0f, w, 1 };
    return LP_NATIVE_READY;
}

static void init_app_for_test(HostApp *app, const char *css_path, const char *initial_url) {
    memset(app, 0, sizeof(*app));
    app->inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_drag_reset(&app->drag);
    app->cfg.headless = true;
    app->cfg.flush_effects = true;
    app->cfg.anim_time_ms = -1;
    app->cfg.width = 400;
    app->cfg.height = 300;
    app->cfg.epoch = (LpEpoch){ 42u, 1u, 1u };
    app->cfg.public_cap = 65536u;
    app->cfg.held_cap = 65536u;
    app->cfg.app_name = strdup("startup-keys-test");
    if (initial_url) app->cfg.initial_url = strdup(initial_url);

    app->runtime_handle = lp_open();
    assert(lp_init(app->runtime_handle) == LP_OK);
    app->epoch = app->cfg.epoch;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    lp_mirror_init(&app->mirror);

    LpNativeHostCallbacks cb = { .font_metrics = test_font, .measure_text = test_shape };
    LpNativeError err = {0};
    assert(lp_native_engine_create(&cb, &app->engine, &err) == LP_NATIVE_READY);
    size_t css_len = 0;
    uint8_t *css_bytes = read_entire_file(css_path, &css_len);
    assert(css_bytes != NULL);
    assert(lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &err) == LP_NATIVE_READY);
    free(css_bytes);
    app->vp = lp_viewport_make(400.0f, 300.0f, 1.0f, 1.0f, false);
}

static void test_initial_navigate_at_root(const char *css_path) {
    mock_reset(true, "/", true);
    HostApp app;
    init_app_for_test(&app, css_path, NULL);
    assert(host_send_initialize(&app));
    host_process_queued_work(&app, true);
    assert(g_named_count == 0);

    /* Fresh routed session at "/" with no --url must deliver one initial navigate for "/" and run its startup KV effect. */
    execute_cli_actions(&app, true);
    assert(!app.terminal);
    assert(g_named_count >= 1);
    assert(g_named[0].message_id == LP_NAMED_NAVIGATE);
    assert(strcmp(g_named[0].url, "/") == 0);

    size_t nav_count = 0;
    for (size_t i = 0; i < g_named_count; i++) {
        if (g_named[i].message_id == LP_NAMED_NAVIGATE) nav_count++;
    }
    assert(nav_count == 1);

    /* Startup KV_SET effect emitted by navigate("/") must have executed in host KV store and delivered response. */
    assert(app.kv_loaded && app.kv_file_path[0] != '\0');
    LpKvResult kvr = lp_kv_operate(app.kv_file_path, 0u, "boot_route", 10u, NULL, 0u);
    assert(kvr.error == 0 && kvr.found == 1 && kvr.length == 1 && kvr.value && memcmp(kvr.value, "/", 1) == 0);
    free(kvr.value);
    assert(g_named_count >= 2 && g_named[1].message_id == LP_NAMED_EFFECT_RESP);

    /* Also verify navigating again to the URL the state is already at ("/") is safe. */
    LpByteBuf same_nav = {0};
    lp_buf_init(&same_nav);
    assert(lp_codec_encode_navigate("/", &same_nav));
    assert(host_send_named(&app, LP_NAMED_NAVIGATE, same_nav.data, same_nav.len));
    host_process_queued_work(&app, true);
    lp_buf_free(&same_nav);
    assert(!app.terminal);

    host_cleanup(&app);
    printf("PASS [linux] fresh routed startup at \"/\" delivers exactly 1 LP_NAMED_NAVIGATE, executes startup KV effect, and same-URL navigate is safe\n");
}

static void test_initial_navigate_default_and_explicit(const char *css_path) {
    /* Routed app whose initial router URL is "/board" with no --url navigates to "/board". */
    mock_reset(true, "/board", false);
    HostApp app;
    init_app_for_test(&app, css_path, NULL);
    assert(host_send_initialize(&app));
    execute_cli_actions(&app, true);
    assert(!app.terminal);
    assert(g_named_count == 1);
    assert(g_named[0].message_id == LP_NAMED_NAVIGATE);
    assert(strcmp(g_named[0].url, "/board") == 0);
    host_cleanup(&app);

    /* Explicit --url "/inbox?tab=all" overrides default route. */
    mock_reset(true, "/", false);
    init_app_for_test(&app, css_path, "/inbox?tab=all");
    assert(host_send_initialize(&app));
    execute_cli_actions(&app, true);
    assert(!app.terminal);
    assert(g_named_count == 1);
    assert(g_named[0].message_id == LP_NAMED_NAVIGATE);
    assert(strcmp(g_named[0].url, "/inbox?tab=all") == 0);
    host_cleanup(&app);

    /* Unrouted app with no --url must NOT send LP_NAMED_NAVIGATE. */
    mock_reset(false, "/", false);
    init_app_for_test(&app, css_path, NULL);
    assert(host_send_initialize(&app));
    execute_cli_actions(&app, true);
    assert(!app.terminal);
    assert(g_named_count == 0);
    host_cleanup(&app);

    /* Proactive default-route navigate tolerates clean Refusal (e.g. RouterShell without decodeRouterNamed?). */
    mock_reset(true, "/", false);
    g_refuse_navigate = true;
    init_app_for_test(&app, css_path, NULL);
    assert(host_send_initialize(&app));
    execute_cli_actions(&app, true);
    assert(!app.terminal);
    assert(g_named_count == 1 && g_named[0].message_id == LP_NAMED_NAVIGATE);
    host_cleanup(&app);

    /* Explicit --url refusal MUST fail the scripted launch action. */
    mock_reset(true, "/", false);
    g_refuse_navigate = true;
    init_app_for_test(&app, css_path, "/bad");
    assert(host_send_initialize(&app));
    execute_cli_actions(&app, true);
    assert(app.terminal);
    host_cleanup(&app);

    printf("PASS [linux] default route, explicit --url, unrouted no-op, and refusal semantics verified\n");
}

static void test_window_level_key_routing(const char *css_path) {
    HostApp app;
    init_app_for_test(&app, css_path, NULL);
    app.generation = 3u;
    app.mirror.generation = 3u;

    /*
     * Tree structure:
     *   1 (shell, no key sub)
     *     ├── 2 (panel A, no key sub)
     *     │     └── 4 (deep leaf, subscribes keyDown + keyUp) [depth 2]
     *     └── 3 (app root container, subscribes keyDown + keyUp) [depth 1]
     *           └── 5 (child button, subscribes keyDown) [depth 2]
     *
     * BFS root-most subscriber MUST pick node 3 (depth 1), NOT node 4 (depth 2).
     */
    LpElementValue *v1 = make_box_props(true, false, false);
    LpElementValue *v2 = make_box_props(true, false, false);
    LpElementValue *v3 = make_box_props(true, true, true);
    LpElementValue *v4 = make_box_props(true, true, true);
    LpElementValue *v5 = make_box_props(true, true, false);

    LpReplyOp creates[5] = {
        { .kind = LP_OP_CREATE_ELEMENT, .id = 1, .element = v1 },
        { .kind = LP_OP_CREATE_ELEMENT, .id = 2, .element = v2 },
        { .kind = LP_OP_CREATE_ELEMENT, .id = 3, .element = v3 },
        { .kind = LP_OP_CREATE_ELEMENT, .id = 4, .element = v4 },
        { .kind = LP_OP_CREATE_ELEMENT, .id = 5, .element = v5 },
    };
    for (size_t i = 0; i < 5; i++) assert(lp_mirror_apply_op(&app.mirror, &creates[i], NULL, 0));
    lp_element_value_free(v1); lp_element_value_free(v2); lp_element_value_free(v3);
    lp_element_value_free(v4); lp_element_value_free(v5);

    LpReplyOp places[5] = {
        { .kind = LP_OP_PLACE, .id = 1, .has_parent = false, .index = 0 },
        { .kind = LP_OP_PLACE, .id = 2, .has_parent = true, .parent = 1, .index = 0 },
        { .kind = LP_OP_PLACE, .id = 4, .has_parent = true, .parent = 2, .index = 0 },
        { .kind = LP_OP_PLACE, .id = 3, .has_parent = true, .parent = 1, .index = 1 },
        { .kind = LP_OP_PLACE, .id = 5, .has_parent = true, .parent = 3, .index = 0 },
    };
    for (size_t i = 0; i < 5; i++) assert(lp_mirror_apply_op(&app.mirror, &places[i], NULL, 0));
    host_layout(&app);
    assert(!app.terminal);

    /* Case 1: No control has focus (focus_id == -1) -> BFS selects root-most subscriber (node 3). */
    app.inter.focus_id = -1;
    assert(host_key_target(&app, LP_EVENT_KEY_DOWN) == 3);
    assert(host_key_target(&app, LP_EVENT_KEY_UP) == 3);

    g_key_count = 0;
    LpElementEvent slash_down = {
        .kind = LP_EVENT_KEY_DOWN,
        .data.key = { .key = "/", .key_len = 1, .code = "Hardware61", .code_len = 10, .repeat = false }
    };
    LpElementEvent slash_up = {
        .kind = LP_EVENT_KEY_UP,
        .data.key = { .key = "/", .key_len = 1, .code = "Hardware61", .code_len = 10, .repeat = false }
    };
    int64_t t_down = host_key_target(&app, slash_down.kind);
    assert(t_down == 3);
    assert(host_send_element_event(&app, (uint32_t)t_down, host_frame_generation(&app), &slash_down));
    int64_t t_up = host_key_target(&app, slash_up.kind);
    assert(t_up == 3);
    assert(host_send_element_event(&app, (uint32_t)t_up, host_frame_generation(&app), &slash_up));

    assert(g_key_count == 2);
    assert(g_keys[0].id == 3 && g_keys[0].kind == LP_EVENT_KEY_DOWN && strcmp(g_keys[0].key, "/") == 0);
    assert(g_keys[1].id == 3 && g_keys[1].kind == LP_EVENT_KEY_UP && strcmp(g_keys[1].key, "/") == 0);

    /* Case 2: Focused node 5 -> focused node itself receives keyDown, and its ancestor node 3 receives keyUp. */
    app.inter.focus_id = 5;
    assert(host_key_target(&app, LP_EVENT_KEY_DOWN) == 5);
    assert(host_key_target(&app, LP_EVENT_KEY_UP) == 3);

    /* Case 3: Focused node 2 (no subscriber on 2 or its ancestor 1) -> returns -1 (does not steal to sibling 3). */
    app.inter.focus_id = 2;
    assert(host_key_target(&app, LP_EVENT_KEY_DOWN) == -1);

    host_cleanup(&app);
    printf("PASS [linux] window-level key routing: BFS root-most target when unfocused + focused ancestor precedence\n");
}

static LpDataTerm *make_a11y_term(const char *id, int role_tag, const char *aria_label,
                                const char *aria_labelledby, bool aria_hidden) {
    LpDataTerm *f[17];
    f[0] = id ? some(s(id)) : none();
    f[1] = role_tag >= 0 ? some(nat((uint64_t)role_tag)) : none();
    f[2] = none();
    f[3] = aria_label ? some(s(aria_label)) : none();
    f[4] = aria_labelledby ? some(s(aria_labelledby)) : none();
    for (int i = 5; i < 17; i++) f[i] = none();
    if (aria_hidden) {
        tf(f[11]);
        f[11] = some(node(LP_TERM_BOOL_TRUE));
    }
    return some(r(f, 17));
}

static LpElementValue *make_keyed_div_props(const char *key, LpDataTerm *a11y_opt) {
    LpDataTerm *extras = R(empty(), none(), some(R(s(key), none(), none())));
    LpDataTerm *term = ct(4, 0,
                          R(ct(3, 0, nat(0)), s(""), node(LP_TERM_BOOL_TRUE),
                            empty(), none(), none(),
                            R(s("mobile-card"), empty(), empty()),
                            none(), none(),
                            a11y_opt ? a11y_opt : none(),
                            extras));
    return decode_fixture(term);
}

static LpElementValue *make_text_with_id_props(const char *id, const char *text) {
    LpDataTerm *term = ct(4, 0,
                          R(ct(3, 6, pair(nat(0), s(text))), s(""), node(LP_TERM_BOOL_TRUE),
                            empty(), none(), none(),
                            R(s(""), empty(), empty()),
                            none(), none(),
                            make_a11y_term(id, -1, NULL, NULL, false)));
    return decode_fixture(term);
}

static void test_keyed_div_a11y_label(const char *css_path) {
    HostApp app;
    init_app_for_test(&app, css_path, NULL);
    app.generation = 4u;
    app.mirror.generation = 4u;

    /*
     * Tree structure mirroring mobile template capabilityCard (KeyedView):
     *   1: root div
     *   2..4: keyed divs ("1".."3") with aria-label="mobile-capability-{1..3}" and no explicit role
     *   5: keyed div with no a11y (must stay excluded)
     *   6: keyed div with aria-hidden="true" + aria-label (must stay excluded)
     *   7: keyed div with role="presentation" (tag 58) + aria-label (must stay excluded)
     *   8: keyed div with explicit role="region" (tag 6) + aria-label (must keep ROLE_REGION)
     *   9: span id="card-title-src" text="Referenced Title"
     *  10: keyed div with aria-labelledby="card-title-src" and no explicit role (must promote to GROUP)
     */
    LpElementValue *vals[10] = {
        make_box_props(true, false, false),
        make_keyed_div_props("1", make_a11y_term("mobile-capability-1", -1, "mobile-capability-1", NULL, false)),
        make_keyed_div_props("2", make_a11y_term("mobile-capability-2", -1, "mobile-capability-2", NULL, false)),
        make_keyed_div_props("3", make_a11y_term("mobile-capability-3", -1, "mobile-capability-3", NULL, false)),
        make_keyed_div_props("plain", NULL),
        make_keyed_div_props("hidden", make_a11y_term("hidden-card", -1, "hidden-card", NULL, true)),
        make_keyed_div_props("pres", make_a11y_term("pres-card", 58, "pres-card", NULL, false)),
        make_keyed_div_props("reg", make_a11y_term("explicit-region", 6, "explicit-region", NULL, false)),
        make_text_with_id_props("card-title-src", "Referenced Title"),
        make_keyed_div_props("lby", make_a11y_term(NULL, -1, NULL, "card-title-src", false)),
    };

    for (size_t i = 0; i < 10; i++) {
        LpReplyOp op = { .kind = LP_OP_CREATE_ELEMENT, .id = (uint32_t)(i + 1u), .element = vals[i] };
        assert(lp_mirror_apply_op(&app.mirror, &op, NULL, 0));
        lp_element_value_free(vals[i]);
    }

    LpReplyOp root_place = { .kind = LP_OP_PLACE, .id = 1u, .has_parent = false, .index = 0u };
    assert(lp_mirror_apply_op(&app.mirror, &root_place, NULL, 0));
    for (uint32_t id = 2u; id <= 10u; id++) {
        LpReplyOp p = { .kind = LP_OP_PLACE, .id = id, .has_parent = true, .parent = 1u, .index = id - 2u };
        assert(lp_mirror_apply_op(&app.mirror, &p, NULL, 0));
    }

    host_layout(&app);
    assert(!app.terminal);
    const LpViewMirror *mirror = lp_native_frame_mirror(app.frame);
    assert(mirror != NULL);

    /* Keyed divs with aria-label must be included and promoted from GENERIC to GROUP so GTK4 AT-SPI2 exports Name. */
    const char *want_cards[3] = { "mobile-capability-1", "mobile-capability-2", "mobile-capability-3" };
    for (uint32_t i = 0; i < 3u; i++) {
        uint32_t id = 2u + i;
        const LpMirrorNode *mn = lp_mirror_get(mirror, id);
        const LpLayoutNode *ln = lp_native_frame_find(app.frame, (int64_t)id);
        assert(mn && ln);
        HostA11yInfo info;
        host_a11y_extract_info(mirror, mn, ln, &info);
        assert(info.include_in_tree);
        assert(info.role == GTK_ACCESSIBLE_ROLE_GROUP);
        assert(info.role != GTK_ACCESSIBLE_ROLE_GENERIC);
        assert(strcmp(info.label, want_cards[i]) == 0);
    }

    /* Negative controls: plain, aria-hidden, and role="presentation" keyed divs stay excluded. */
    for (uint32_t id = 5u; id <= 7u; id++) {
        const LpMirrorNode *mn = lp_mirror_get(mirror, id);
        const LpLayoutNode *ln = lp_native_frame_find(app.frame, (int64_t)id);
        assert(mn && ln);
        HostA11yInfo info;
        host_a11y_extract_info(mirror, mn, ln, &info);
        assert(!info.include_in_tree);
    }

    /* Explicit role="region" is preserved. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 8u), lp_native_frame_find(app.frame, 8), &info);
        assert(info.include_in_tree);
        assert(info.role == GTK_ACCESSIBLE_ROLE_REGION);
        assert(strcmp(info.label, "explicit-region") == 0);
    }

    /* Keyed div named via aria-labelledby also promotes from GENERIC to GROUP. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 10u), lp_native_frame_find(app.frame, 10), &info);
        assert(info.include_in_tree);
        assert(info.role == GTK_ACCESSIBLE_ROLE_GROUP);
        assert(strcmp(info.label, "Referenced Title") == 0);
    }

    host_cleanup(&app);
    printf("PASS [linux] keyed div aria-label/aria-labelledby promotes GENERIC -> GROUP and preserves accessible names\n");
}

static LpElementValue *make_testid_props(LpDataTerm *content, const char *label_str,
                                         LpDataTerm *data_attrs_seq, LpDataTerm *a11y_opt) {
    LpDataTerm *term = ct(4, 0,
                          R(content, s(label_str ? label_str : ""), node(LP_TERM_BOOL_TRUE),
                            empty(), none(), none(),
                            R(s(""), empty(), data_attrs_seq ? data_attrs_seq : empty()),
                            none(), none(),
                            a11y_opt ? a11y_opt : none()));
    return decode_fixture(term);
}

static void test_data_testid_a11y(const char *css_path) {
    HostApp app;
    init_app_for_test(&app, css_path, NULL);
    app.generation = 5u;
    app.mirror.generation = 5u;

    /* Helper pairs for presentation.dataAttrs */
    LpDataTerm *p_title[1] = { pair(s("testid"), s("mobile-home-title")) };
    LpDataTerm *p_card[1]  = { pair(s("testid"), s("mobile-capability-1")) };
    LpDataTerm *p_btn[1]   = { pair(s("testid"), s("save-btn")) };
    LpDataTerm *p_dup[2]   = { pair(s("testid"), s("first-id")), pair(s("testid"), s("last-id")) };
    LpDataTerm *p_hid[1]   = { pair(s("testid"), s("hidden-hook")) };
    LpDataTerm *p_pres[1]  = { pair(s("testid"), s("pres-hook")) };
    LpDataTerm *p_empty[1] = { pair(s("testid"), s("")) };

    /*
     *   1: root div
     *   2: <h1 data-testid="mobile-home-title">Welcome to Probe</h1> (visible label + test ID)
     *   3: <div data-testid="mobile-capability-1"> (plain container, no label/role)
     *   4: <button data-testid="save-btn" aria-label="Save changes">Save</button>
     *   5: <div data-testid="first-id" data-testid="last-id"> (duplicate: last wins)
     *   6: <div data-testid="hidden-hook" aria-hidden="true"> (excluded)
     *   7: <div data-testid="pres-hook" role="presentation"> (excluded)
     *   8: <div data-testid=""> (empty testid must not include plain container)
     */
    LpElementValue *vals[8] = {
        make_box_props(true, false, false),
        make_testid_props(ct(3, 6, pair(nat(1), s("Welcome to Probe"))), "", seq(p_title, 1), NULL),
        make_testid_props(ct(3, 0, nat(0)), "", seq(p_card, 1), NULL),
        make_testid_props(ct(3, 1, unit()), "Save", seq(p_btn, 1),
                          make_a11y_term(NULL, -1, "Save changes", NULL, false)),
        make_testid_props(ct(3, 0, nat(0)), "", seq(p_dup, 2), NULL),
        make_testid_props(ct(3, 0, nat(0)), "", seq(p_hid, 1),
                          make_a11y_term(NULL, -1, NULL, NULL, true)),
        make_testid_props(ct(3, 0, nat(0)), "", seq(p_pres, 1),
                          make_a11y_term(NULL, 58, NULL, NULL, false)),
        make_testid_props(ct(3, 0, nat(0)), "", seq(p_empty, 1), NULL),
    };

    /* Verify lp_element_attr("data-testid") directly before freeing */
    assert(strcmp(lp_element_attr(vals[1], "data-testid"), "mobile-home-title") == 0);
    assert(strcmp(lp_element_attr(vals[4], "data-testid"), "last-id") == 0);
    assert(lp_element_attr(vals[1], "data-other") == NULL);

    for (size_t i = 0; i < 8; i++) {
        LpReplyOp op = { .kind = LP_OP_CREATE_ELEMENT, .id = (uint32_t)(i + 1u), .element = vals[i] };
        assert(lp_mirror_apply_op(&app.mirror, &op, NULL, 0));
        lp_element_value_free(vals[i]);
    }

    LpReplyOp root_place = { .kind = LP_OP_PLACE, .id = 1u, .has_parent = false, .index = 0u };
    assert(lp_mirror_apply_op(&app.mirror, &root_place, NULL, 0));
    for (uint32_t id = 2u; id <= 8u; id++) {
        LpReplyOp p = { .kind = LP_OP_PLACE, .id = id, .has_parent = true, .parent = 1u, .index = id - 2u };
        assert(lp_mirror_apply_op(&app.mirror, &p, NULL, 0));
    }

    host_layout(&app);
    assert(!app.terminal);
    const LpViewMirror *mirror = lp_native_frame_mirror(app.frame);
    assert(mirror != NULL);

    /* Node 2: visible text is exported as accessible Name; data-testid only in test_id. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 2u), lp_native_frame_find(app.frame, 2), &info);
        assert(info.include_in_tree);
        assert(info.role == GTK_ACCESSIBLE_ROLE_HEADING);
        assert(info.heading_level == 1u);
        assert(strcmp(info.label, "Welcome to Probe") == 0);
        assert(strcmp(info.test_id, "mobile-home-title") == 0);
        assert(info.description[0] == '\0');
    }

    /* Node 3: plain div with data-testid only is included WITHOUT inventing a spoken name. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 3u), lp_native_frame_find(app.frame, 3), &info);
        assert(info.include_in_tree);
        assert(info.label[0] == '\0');
        assert(info.description[0] == '\0');
        assert(strcmp(info.test_id, "mobile-capability-1") == 0);
    }

    /* Node 4: button with explicit aria-label + data-testid keeps both separate. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 4u), lp_native_frame_find(app.frame, 4), &info);
        assert(info.include_in_tree);
        assert(info.role == GTK_ACCESSIBLE_ROLE_BUTTON);
        assert(strcmp(info.label, "Save changes") == 0);
        assert(strcmp(info.test_id, "save-btn") == 0);
    }

    /* Node 5: duplicate data-testid pairs -> last authored pair wins. */
    {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, 5u), lp_native_frame_find(app.frame, 5), &info);
        assert(info.include_in_tree);
        assert(info.label[0] == '\0');
        assert(strcmp(info.test_id, "last-id") == 0);
    }

    /* Nodes 6..8: aria-hidden, role=presentation, and empty testid stay excluded. */
    for (uint32_t id = 6u; id <= 8u; id++) {
        HostA11yInfo info;
        host_a11y_extract_info(mirror, lp_mirror_get(mirror, id), lp_native_frame_find(app.frame, (int64_t)id), &info);
        assert(!info.include_in_tree);
    }

    host_cleanup(&app);
    printf("PASS [linux] data-testid extracted into HostA11yInfo.test_id without altering spoken label/description/role\n");
}

int main(int argc, char **argv) {
    assert(argc == 2);
    const char *css_path = argv[1];
    test_initial_navigate_at_root(css_path);
    test_initial_navigate_default_and_explicit(css_path);
    test_window_level_key_routing(css_path);
    test_keyed_div_a11y_label(css_path);
    test_data_testid_a11y(css_path);
    lp_buf_free(&g_pending_effect);
    printf("ALL LINUX STARTUP & WINDOW KEY TESTS PASSED\n");
    return 0;
}
