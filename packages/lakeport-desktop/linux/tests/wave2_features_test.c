#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
/*
 * Lakeport Desktop (Linux C11) — Wave 2 End-to-End Runtime Verification Suite
 *
 * Verifies:
 *   1. WirePack (escSeg/unescSeg, packPair/unpackPair, encodeHeaders/decodeHeaders) + RFC 4648 Base64
 *   2. Full HTTP/1.1 Transports: 12 (httpRequest), 13 (httpStream SSE \n\n framing), 14 (httpCancel instant unblock)
 *   3. Native Plugin Host (16..18) + deterministic Capacitor fallback ("UNSUPPORTED_PLATFORM: <pluginId>")
 *   4. Image Pipeline: EXIF Orientation=6 JPEG rotation, multi-frame animated GIF89a frame advance, HTTP disk cache
 *   5. <native-view>: registered draw_cairo + fallback suppression vs unregistered fallback LPST rendering
 *   6. Inline SVG Cairo rendering: defs, linearGradient, clipPath, groups, rect and path arcs.
 *
 * Host/session entry points are stubbed: these checks do not execute Lean decisions or prove LP2 conformance.
 * The renderer fixture supplies geometry directly; layout_native_test covers layout independently.
 */
#define LAKEPORT_HOST_NO_MAIN 1

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stddef.h>

struct HostApp;
static bool test_capture_effect_resp(struct HostApp *app, uint64_t kind_tag, uint64_t req_id,
                                     uint64_t status_or_found, const char *payload);
static bool test_capture_effect_resp_span(struct HostApp *,uint64_t,uint64_t,uint64_t,const char *,size_t);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK test_capture_effect_resp_span

struct LpElementEvent;
static bool test_element_capture(struct HostApp*,uint32_t,uint32_t,const struct LpElementEvent*,const uint8_t*,size_t);
#define LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK test_element_capture
#include "../lakeport_linux_host.c"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <stdatomic.h>
#include <assert.h>
#include "complete_element_fixture.h"
static LpElementValue *decode_fixture(LpDataTerm *t){LpElementDecodeContext c={0};LpElementValue *v=NULL;g_assert_true(lp_element_props_decode(&c,t,&v));tf(t);return v;}

uint32_t lp_open(void) { return 1; }
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t held) { (void)h;(void)i;(void)p;(void)held;return 0; }
int32_t lp_release(uint32_t h) { (void)h;return 0; }
/* Stubs for LP2 symbols referenced by unused session helpers in lakeport_linux_host.c */
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t  lp_init(uint32_t handle) { (void)handle; return LP_OK; }
int32_t  lp_dispose(uint32_t handle) { (void)handle; return LP_OK; }
uint32_t lp_lifecycle(uint32_t handle) { (void)handle; return LP_UNINIT; }
uint32_t lp_in_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_public_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_held_cap(uint32_t handle) { (void)handle; return 65536u; }
uintptr_t lp_in_buf(uint32_t handle) { (void)handle; return 0u; }
int32_t  lp_dispatch(uint32_t handle, uint32_t a, uint32_t b, uint32_t c) { (void)handle; (void)a; (void)b; (void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t handle) { (void)handle; return 0u; }
uintptr_t lp_public_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_public_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uintptr_t lp_held_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_held_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
int32_t lp_output_status(uint32_t handle, uint32_t t) { (void)handle; (void)t; return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

typedef struct {
    uint64_t tag;
    uint64_t req_id;
    uint64_t code;
    char    *payload;
} CapturedEvent;

static GMutex        g_cap_lock;
static CapturedEvent g_cap[256];
static size_t        g_cap_count = 0;

static void clear_captured(void) {
    g_mutex_lock(&g_cap_lock);
    for (size_t i = 0; i < g_cap_count; i++) free(g_cap[i].payload);
    g_cap_count = 0;
    g_mutex_unlock(&g_cap_lock);
}

static bool test_capture_effect_resp(HostApp *app, uint64_t kind_tag, uint64_t req_id,
                                     uint64_t status_or_found, const char *payload) {
    (void)app;
    g_mutex_lock(&g_cap_lock);
    if (g_cap_count < 256) {
        g_cap[g_cap_count++] = (CapturedEvent){
            .tag     = kind_tag,
            .req_id  = req_id,
            .code    = status_or_found,
            .payload = strdup(payload ? payload : "")
        };
    }
    g_mutex_unlock(&g_cap_lock);
    return true;
}

static bool test_capture_effect_resp_span(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len) {
    LpByteBuf bytes;lp_buf_init(&bytes);g_assert_true(lp_codec_encode_effect_resp(tag,id,code,payload,len,&bytes));
    LpDataPayload decoded;g_assert_true(lp_data_decode(bytes.data,bytes.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;
    g_assert_cmpuint(p->blob_len,==,len);if(len)g_assert_cmpmem(p->blob,p->blob_len,payload,len);
    lp_data_payload_free(&decoded);lp_buf_free(&bytes);
    /* Existing wave2 expectations are ASCII; NUL fidelity is checked separately
     * by the actual byte-count corpus, not this legacy string-only recorder. */
    return test_capture_effect_resp(app,tag,id,code,payload);
}

static bool find_captured(uint64_t tag, uint64_t req_id, uint64_t *out_code, char **out_payload) {
    bool found = false;
    g_mutex_lock(&g_cap_lock);
    for (size_t i = 0; i < g_cap_count; i++) {
        if (g_cap[i].tag == tag && g_cap[i].req_id == req_id) {
            if (out_code) *out_code = g_cap[i].code;
            if (out_payload) *out_payload = strdup(g_cap[i].payload);
            found = true;
            break;
        }
    }
    g_mutex_unlock(&g_cap_lock);
    return found;
}

static unsigned element_captures;
static bool test_element_capture(HostApp *app,uint32_t id,uint32_t gen,const LpElementEvent *e,const uint8_t *bytes,size_t n){
    (void)e;g_assert_cmpuint(id,==,42);g_assert_cmpuint(gen,==,7);
    LpRawFrame f;g_assert_true(lp_raw_decode(bytes,n,&f,NULL,0));
    g_assert_cmpuint(f.records[0].numbers[5],==,7);g_assert_cmpuint(f.records[0].numbers[6],==,42);
    lp_raw_frame_free(&f);element_captures++;
    /* Deliberately dispose every mounted node during dispatch to expose held-pointer use. */
    lp_mirror_reset(&app->mirror);return true;
}
static void test_element_admission(void){
 HostApp app={0};app.generation=7;lp_mirror_init(&app.mirror);
 for(unsigned k=0;k<17;k++){
  LpDataTerm *term=props(ct(3,0,nat(0)),none());
  LpDataTerm *field=term->a->b->b->b;
  tf(field->a);LpDataTerm *event=R(nat(k),unit());field->a=seq(&event,1);
  LpElementValue *v=decode_fixture(term);
  LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=42,.element=v};g_assert_true(lp_mirror_apply_op(&app.mirror,&op,NULL,0));lp_element_value_free(v);
  LpElementEvent e={.kind=(LpElementEventKind)k};if(k==5||k==6){e.data.key.key="";e.data.key.code="";}
  g_assert_false(host_send_element_event(&app,42,6,&e));app.terminal=true;g_assert_false(host_send_element_event(&app,42,7,&e));app.terminal=false;
  LpMirrorNode *m=lp_mirror_get(&app.mirror,42);m->enabled=false;g_assert_false(host_send_element_event(&app,42,7,&e));m->enabled=true;
  g_assert_false(host_send_element_event(&app,99,7,&e));
  if(k){LpElementEvent other={.kind=LP_EVENT_CLICK};g_assert_false(host_send_element_event(&app,42,7,&other));}
  g_assert_true(host_send_element_event(&app,42,7,&e));g_assert_null(lp_mirror_get(&app.mirror,42));
 }
 g_assert_cmpuint(element_captures,==,17);lp_mirror_free(&app.mirror);
}

static void test_universal_async_payload(void){
 HostApp app={0};app.cfg.headless=true;char *body=malloc(100001);g_assert_nonnull(body);memset(body,'x',100001);body[64001]=0;
 for(uint64_t tag=16;tag<=18;tag++){
  g_assert_true(native_async_enqueue(&app,tag,91,0,body,100001,false));
  NativeAsyncEvent *e=native_async_take_events(app.http);g_assert_nonnull(e);g_assert_false(e->is_http);g_assert_cmpuint(e->payload_len,==,100001);g_assert_cmpmem(e->payload,e->payload_len,body,100001);
  LpByteBuf b={0};g_assert_true(lp_codec_encode_effect_resp(e->tag,e->req_id,e->code,e->payload,e->payload_len,&b));lp_buf_free(&b);g_free(e->payload);g_free(e);
 }
 g_assert_true(native_async_enqueue(&app,16,91,0,"\xff",1,false));NativeAsyncEvent *e=native_async_take_events(app.http);g_assert_nonnull(e);g_assert_cmpuint(e->tag,==,17);g_assert_cmpuint(e->code,==,LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR);g_free(e->payload);g_free(e);
 free(body);native_http_cleanup(&app);
}

static void test_engine_setup(HostApp *app) {
 app->cfg.headless=true;app->cfg.anim_time_ms=-1;
 app->vp=lp_viewport_make(200,100,1,1,false);
 app->measurer=test_pango_create(1,1);g_assert_nonnull(app->measurer);
 LpNativeHostCallbacks cb=lp_measurer_pango_callbacks(app->measurer);LpNativeError error={0};
 g_assert_cmpint(lp_native_engine_create(&cb,&app->engine,&error),==,LP_NATIVE_READY);
 const char *fixture=getenv("LAKEPORT_TEST_STYLESHEET");g_assert_nonnull(fixture);
 size_t n=0;uint8_t *bytes=read_entire_file(fixture,&n);g_assert_nonnull(bytes);
 g_assert_cmpint(lp_native_stylesheet_parse(bytes,n,&app->styles,&error),==,LP_NATIVE_READY);free(bytes);
}
static void test_engine_cleanup(HostApp *app) {
 lp_native_frame_release(app->frame);lp_native_stylesheet_release(app->styles);
 lp_native_engine_release(app->engine);lp_measurer_destroy(app->measurer);
}

static void test_typed_router(void){
 HostApp app={0};lp_mirror_init(&app.mirror);test_engine_setup(&app);
 LpDataTerm *term=props(ct(3,0,nat(0)),none()),*field=term->a;
 for(unsigned i=0;i<4;i++)field=field->b;
 tf(field->a);field->a=some(R(s("/p?a=&a=2#fragment"),node(LP_TERM_BOOL_TRUE)));
 LpElementValue *v=decode_fixture(term);
 LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=1,.element=v};g_assert_true(lp_mirror_apply_op(&app.mirror,&op,NULL,0));lp_element_value_free(v);
 host_layout(&app);g_assert_false(app.terminal);g_assert_cmpstr(host_doc(&app)->current_url,==,"/p?a=&a=2#fragment");g_assert_true(host_doc(&app)->can_go_back);
 test_engine_cleanup(&app);lp_mirror_free(&app.mirror);
}

/* ---- 1. WirePack + Base64 -------------------------------------------------------------------- */
static void test_wirepack_and_base64(void) {
    const char *a = "alpha|beta\\gamma|";
    const char *b = "raw|body\\tail";
    char *packed = lp_wire_pack_pair(a, b);
    g_assert_nonnull(packed);
    char *ua = NULL, *ub = NULL;
    g_assert_true(lp_wire_unpack_pair(packed, &ua, &ub));
    g_assert_cmpstr(ua, ==, a);
    g_assert_cmpstr(ub, ==, b);
    free(packed); free(ua); free(ub);

    LpWireHeader hs[3] = {
        { "Content-Type", "application/json; charset=utf-8" },
        { "X-Pipe-Back",  "left|right\\slash" },
        { "X-Empty",      "" }
    };
    char *enc_h = lp_wire_encode_headers(hs, 3);
    g_assert_nonnull(enc_h);
    LpWireHeader *dec_h = NULL;
    size_t dec_cnt = 0;
    g_assert_true(lp_wire_decode_headers(enc_h, &dec_h, &dec_cnt));
    g_assert_cmpuint(dec_cnt, ==, 3);
    g_assert_cmpstr(dec_h[0].key, ==, "Content-Type");
    g_assert_cmpstr(dec_h[1].val, ==, "left|right\\slash");
    g_assert_cmpstr(dec_h[2].val, ==, "");
    lp_wire_free_headers(dec_h, dec_cnt);
    free(enc_h);

    const uint8_t raw_bin[7] = { 0x00, 0xFF, 0x10, 0x83, 0x7E, 0x42, 0x99 };
    size_t b64_len = 0;
    char *b64 = lp_base64_encode(raw_bin, sizeof(raw_bin), &b64_len);
    g_assert_nonnull(b64);
    uint8_t *dec_bin = NULL;
    size_t dec_len = 0;
    g_assert_true(lp_base64_decode(b64, b64_len, &dec_bin, &dec_len));
    g_assert_cmpuint(dec_len, ==, sizeof(raw_bin));
    g_assert_cmpmem(dec_bin, dec_len, raw_bin, sizeof(raw_bin));
    free(b64);
    free(dec_bin);
}

/* ---- 2. Loopback HTTP Server for 12 (httpRequest), 13 (httpStream SSE), 14 (httpCancel) ------ */
typedef struct {
    int           listen_fd;
    atomic_bool   stop;
} HttpTestServer;

static atomic_bool g_hang_accepted;
static atomic_uint g_image_requests;

/* Minimal 1x1 red PNG for HTTP image cache test */
static const uint8_t k_red_1x1_png[] = {
    0x89,0x50,0x4E,0x47,0x0D,0x0A,0x1A,0x0A, 0x00,0x00,0x00,0x0D,0x49,0x48,0x44,0x52,
    0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x01, 0x08,0x02,0x00,0x00,0x00,0x90,0x77,0x53,
    0xDE,0x00,0x00,0x00,0x0C,0x49,0x44,0x41, 0x54,0x08,0xD7,0x63,0xF8,0xCF,0xC0,0x00,
    0x00,0x03,0x01,0x01,0x00,0x18,0xDD,0x8D, 0xB0,0x00,0x00,0x00,0x00,0x49,0x45,0x4E,
    0x44,0xAE,0x42,0x60,0x82
};

static void *http_client_thread(void *arg) {
    int fd = (int)(intptr_t)arg;
    char buf[8192];
    size_t used = 0;
    while (used + 1 < sizeof(buf)) {
        ssize_t n = recv(fd, buf + used, sizeof(buf) - 1 - used, 0);
        if (n <= 0) break;
        used += (size_t)n;
        buf[used] = '\0';
        char *hdr_end = strstr(buf, "\r\n\r\n");
        if (hdr_end) {
            size_t hdr_bytes = (size_t)(hdr_end + 4 - buf);
            size_t cl = 0;
            const char *clp = strstr(buf, "Content-Length:");
            if (!clp) clp = strstr(buf, "content-length:");
            if (clp) cl = (size_t)strtoul(clp + 15, NULL, 10);
            while (used < hdr_bytes + cl && used + 1 < sizeof(buf)) {
                ssize_t m = recv(fd, buf + used, sizeof(buf) - 1 - used, 0);
                if (m <= 0) break;
                used += (size_t)m;
                buf[used] = '\0';
            }
            break;
        }
    }
    buf[used] = '\0';
    if (strncmp(buf, "POST /echo ", 11) == 0) {
        const char *body = strstr(buf, "\r\n\r\n");
        body = body ? body + 4 : "";
        bool saw_custom = strstr(buf, "X-Test: pipe|slash\\ok") != NULL;
        char resp_body[512];
        int blen = snprintf(resp_body, sizeof(resp_body), "{\"hdr\":%s,\"echo\":%s}",
                            saw_custom ? "true" : "false", body);
        char hdr[512];
        int hlen = snprintf(hdr, sizeof(hdr),
                            "HTTP/1.1 201 Created\r\n"
                            "Content-Type: application/json\r\n"
                            "X-Resp: r|1\r\n"
                            "Content-Length: %d\r\n"
                            "Connection: close\r\n\r\n", blen);
        (void)send(fd, hdr, (size_t)hlen, 0);
        (void)send(fd, resp_body, (size_t)blen, 0);
    } else if (strncmp(buf, "GET /sse ", 9) == 0) {
        const char *hdr =
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream; charset=utf-8\r\n"
            "Connection: close\r\n\r\n";
        (void)send(fd, hdr, strlen(hdr), 0);
        const char *e0 = "event: delta\r\ndata: hello\r\n\r\n";
        const char *e1 = "data: world|2\n\n";
        const char *e2 = "data: done\n\n";
        (void)send(fd, e0, strlen(e0), 0);
        g_usleep(10000);
        (void)send(fd, e1, strlen(e1), 0);
        g_usleep(10000);
        (void)send(fd, e2, strlen(e2), 0);
    } else if (strncmp(buf, "GET /hang ", 10) == 0) {
        const char *hdr =
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream\r\n\r\n";
        (void)send(fd, hdr, strlen(hdr), 0);
        atomic_store(&g_hang_accepted, true);
        /* Hold socket open until peer cancels/closes or 15s safety timeout */
        char tmp[16];
        struct timeval tv = { .tv_sec = 15, .tv_usec = 0 };
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        (void)recv(fd, tmp, sizeof(tmp), 0);
    } else if (strncmp(buf, "GET /red.png ", 13) == 0) {
        atomic_fetch_add(&g_image_requests, 1);
        char hdr[256];
        int hlen = snprintf(hdr, sizeof(hdr),
                            "HTTP/1.1 200 OK\r\n"
                            "Content-Type: image/png\r\n"
                            "Content-Length: %zu\r\n"
                            "Connection: close\r\n\r\n", sizeof(k_red_1x1_png));
        (void)send(fd, hdr, (size_t)hlen, 0);
        (void)send(fd, k_red_1x1_png, sizeof(k_red_1x1_png), 0);
    }
    close(fd);
    return NULL;
}

static void *http_accept_loop(void *arg) {
    HttpTestServer *srv = (HttpTestServer *)arg;
    while (!atomic_load(&srv->stop)) {
        int cfd = accept(srv->listen_fd, NULL, NULL);
        if (cfd < 0) break;
        pthread_t th;
        if (pthread_create(&th, NULL, http_client_thread, (void *)(intptr_t)cfd) == 0) {
            pthread_detach(th);
        } else {
            close(cfd);
        }
    }
    return NULL;
}

static void pump_async_until(HostApp *app, uint64_t want_tag, uint64_t want_req_id, int64_t timeout_us) {
    int64_t deadline = g_get_monotonic_time() + timeout_us;
    while (g_get_monotonic_time() < deadline) {
        while (g_main_context_iteration(NULL, FALSE)) {}
        native_async_drain_once(app);
        if (find_captured(want_tag, want_req_id, NULL, NULL)) return;
        g_usleep(2000);
    }
}

static void test_http_transports(uint16_t port) {
    clear_captured();
    HostApp app;
    memset(&app, 0, sizeof(app));
    lp_mirror_init(&app.mirror);test_engine_setup(&app);
    app.cfg.headless = false;
    app.cfg.exe_dir = strdup(".");
    g_assert_nonnull(app.cfg.exe_dir);

    /* 12: httpRequest POST /echo */
    char url[128];
    snprintf(url, sizeof(url), "http://127.0.0.1:%u/echo", port);
    LpWireHeader req_hs[1] = {{ "X-Test", "pipe|slash\\ok" }};
    char *enc_hs = lp_wire_encode_headers(req_hs, 1);
    char *arg1 = lp_wire_pack_pair("POST", url);
    char *arg2 = lp_wire_pack_pair(enc_hs, "{\"n\":42}");
    LpEffectReq r12 = { .op_tag = 12u, .req_id = 101u, .arg1 = arg1, .arg2 = arg2 };
    r12.arg1_len=strlen(r12.arg1);r12.arg2_len=strlen(r12.arg2);r12.arg_lengths_known=true;
    native_http_start(&app, &r12, false);
    free(enc_hs); free(arg1); free(arg2);

    pump_async_until(&app, 11u, 101u, 5 * G_TIME_SPAN_SECOND);
    uint64_t st12 = 0;
    char *pay12 = NULL;
    g_assert_true(find_captured(11u, 101u, &st12, &pay12));
    g_assert_cmpuint(st12, ==, 201u);
    char *rh_enc = NULL, *rbody = NULL;
    g_assert_true(lp_wire_unpack_pair(pay12, &rh_enc, &rbody));
    g_assert_cmpstr(rbody, ==, "{\"hdr\":true,\"echo\":{\"n\":42}}");
    LpWireHeader *rhs = NULL;
    size_t rh_cnt = 0;
    g_assert_true(lp_wire_decode_headers(rh_enc, &rhs, &rh_cnt));
    bool found_xresp = false;
    for (size_t i = 0; i < rh_cnt; i++) {
        if (g_ascii_strcasecmp(rhs[i].key, "X-Resp") == 0 && strcmp(rhs[i].val, "r|1") == 0) found_xresp = true;
    }
    g_assert_true(found_xresp);
    lp_wire_free_headers(rhs, rh_cnt);
    free(rh_enc); free(rbody); free(pay12);

    /* 13: httpStream GET /sse */
    snprintf(url, sizeof(url), "http://127.0.0.1:%u/sse", port);
    char *s_arg1 = lp_wire_pack_pair("GET", url);
    char *s_arg2 = lp_wire_pack_pair("", "");
    LpEffectReq r13 = { .op_tag = 13u, .req_id = 102u, .arg1 = s_arg1, .arg2 = s_arg2 };
    r13.arg1_len=strlen(r13.arg1);r13.arg2_len=strlen(r13.arg2);r13.arg_lengths_known=true;
    native_http_start(&app, &r13, true);
    free(s_arg1); free(s_arg2);

    pump_async_until(&app, 13u, 102u, 5 * G_TIME_SPAN_SECOND);
    uint64_t end_st = 0;
    char *end_err = NULL;
    g_assert_true(find_captured(13u, 102u, &end_st, &end_err));
    g_assert_cmpuint(end_st, ==, 200u);
    g_assert_cmpstr(end_err, ==, "");
    free(end_err);

    /* Verify exact 3 SSE chunks seq=0,1,2 */
    g_mutex_lock(&g_cap_lock);
    size_t chunk_seen = 0;
    for (size_t i = 0; i < g_cap_count; i++) {
        if (g_cap[i].tag == 12u && g_cap[i].req_id == 102u) {
            g_assert_cmpuint(g_cap[i].code, ==, chunk_seen);
            if (chunk_seen == 0) g_assert_cmpstr(g_cap[i].payload, ==, "event: delta\ndata: hello");
            if (chunk_seen == 1) g_assert_cmpstr(g_cap[i].payload, ==, "data: world|2");
            if (chunk_seen == 2) g_assert_cmpstr(g_cap[i].payload, ==, "data: done");
            chunk_seen++;
        }
    }
    g_mutex_unlock(&g_cap_lock);
    g_assert_cmpuint(chunk_seen, ==, 3u);

    /* 14: httpCancel GET /hang (must unblock immediately and emit 14 httpCancelled, suppressing 12/13) */
    snprintf(url, sizeof(url), "http://127.0.0.1:%u/hang", port);
    char *h_arg1 = lp_wire_pack_pair("GET", url);
    char *h_arg2 = lp_wire_pack_pair("", "");
    LpEffectReq r_hang = { .op_tag = 13u, .req_id = 103u, .arg1 = h_arg1, .arg2 = h_arg2 };
    r_hang.arg1_len=strlen(r_hang.arg1);r_hang.arg2_len=strlen(r_hang.arg2);r_hang.arg_lengths_known=true;
    native_http_start(&app, &r_hang, true);
    free(h_arg1); free(h_arg2);
    int64_t connect_deadline = g_get_monotonic_time() + 5 * G_TIME_SPAN_SECOND;
    while (!atomic_load(&g_hang_accepted) && g_get_monotonic_time() < connect_deadline) g_usleep(1000);
    g_assert_true(atomic_load(&g_hang_accepted));

    int64_t t0 = g_get_monotonic_time();
    LpEffectReq r_cancel = { .op_tag = 14u, .req_id = 104u, .arg1 = "103", .arg2 = "" };
    r_cancel.arg1_len=strlen(r_cancel.arg1);r_cancel.arg2_len=strlen(r_cancel.arg2);r_cancel.arg_lengths_known=true;
    g_assert_true(native_http_cancel_span(&app, &r_cancel));
    uint64_t cancelled_target = 0;
    g_assert_true(find_captured(14u, 104u, &cancelled_target, NULL));
    g_assert_cmpuint(cancelled_target, ==, 103u);

    /* Cleanup joins worker threads — proves blocked read unblocked quickly rather than waiting 15s */
    plugin_close(&app);
    native_http_cleanup(&app);
    test_engine_cleanup(&app);
    lp_mirror_free(&app.mirror);
    free(app.cfg.exe_dir);
    int64_t elapsed_ms = (g_get_monotonic_time() - t0) / 1000;
    g_assert_cmpint((int)elapsed_ms, <, 2000);
    g_assert_false(find_captured(13u, 103u, NULL, NULL));
    g_assert_false(find_captured(12u, 103u, NULL, NULL));
}

/* ---- 3. Native C Plugin SDK (16..18) + Capacitor Fallback ------------------------------------ */
static uint64_t g_last_unsub = 0;

static void echo_plugin_invoke(uint64_t req_id, const char *method, const char *payload_json, size_t payload_len, void *ud) {
    (void)payload_len; (void)ud;
    if (strcmp(method, "ping") == 0) {
        char resp[256];
        snprintf(resp, sizeof(resp), "{\"pong\":%s}", payload_json);
        lakeport_plugin_resolve(req_id, resp, strlen(resp));
    } else {
        lakeport_plugin_reject(req_id, LAKEPORT_PLUGIN_ERR_PERMISSION_DENIED, "denied_by_test", strlen("denied_by_test"));
    }
}

static void echo_plugin_sub(uint64_t sub_id, const char *event_name, const char *payload_json, size_t payload_len, void *ud) {
    (void)payload_len; (void)ud; (void)payload_json;
    if (strcmp(event_name, "ticks") == 0) {
        g_assert_true(lakeport_plugin_emit_event(sub_id, "{\"t\":1}", strlen("{\"t\":1}")));
        g_assert_true(lakeport_plugin_emit_event(sub_id, "{\"t\":2}", strlen("{\"t\":2}")));
    }
}

static void echo_plugin_unsub(uint64_t sub_id, void *ud) {
    (void)ud;
    g_last_unsub = sub_id;
}

static void test_plugins(void) {
    clear_captured();
    lakeport_clear_registered_plugins();
    HostApp app;
    memset(&app, 0, sizeof(app));
    lp_mirror_init(&app.mirror);test_engine_setup(&app);
    app.cfg.headless = true;
    g_mutex_lock(&g_sdk_lock);
    g_mutex_unlock(&g_sdk_lock);

    /* Unregistered plugin fallback -> deterministic (17, reqId, 0, "UNSUPPORTED_PLATFORM: dev.lakeport.on-device-ai") */
    char *u_arg1 = lp_wire_pack_pair("dev.lakeport.on-device-ai", "generate");
    LpEffectReq ru = { .op_tag = 16u, .req_id = 201u, .arg1 = u_arg1, .arg2 = "{}" };
    ru.arg1_len=strlen(ru.arg1);ru.arg2_len=strlen(ru.arg2);ru.arg_lengths_known=true;
    execute_plugin_effect(&app, &ru);
    free(u_arg1);
    uint64_t u_code = 99;
    char *u_msg = NULL;
    g_assert_true(find_captured(17u, 201u, &u_code, &u_msg));
    g_assert_cmpuint(u_code, ==, 0u);
    g_assert_cmpstr(u_msg, ==, "UNSUPPORTED_PLATFORM: dev.lakeport.on-device-ai");
    free(u_msg);

    /* Registered plugin invoke + reject + subscribe + unsubscribe */
    g_assert_true(lakeport_register_plugin("dev.lakeport.echo", echo_plugin_invoke, echo_plugin_sub, echo_plugin_unsub, NULL));

    char *p_arg1 = lp_wire_pack_pair("dev.lakeport.echo", "ping");
    LpEffectReq rp = { .op_tag = 16u, .req_id = 202u, .arg1 = p_arg1, .arg2 = "123" };
    rp.arg1_len=strlen(rp.arg1);rp.arg2_len=strlen(rp.arg2);rp.arg_lengths_known=true;
    execute_plugin_effect(&app, &rp);
    free(p_arg1);
    native_async_drain_once(&app);
    uint64_t p_code = 99;
    char *p_res = NULL;
    g_assert_true(find_captured(16u, 202u, &p_code, &p_res));
    g_assert_cmpuint(p_code, ==, 0u);
    g_assert_cmpstr(p_res, ==, "{\"pong\":123}");
    free(p_res);

    char *e_arg1 = lp_wire_pack_pair("dev.lakeport.echo", "forbidden");
    LpEffectReq re = { .op_tag = 16u, .req_id = 203u, .arg1 = e_arg1, .arg2 = "{}" };
    re.arg1_len=strlen(re.arg1);re.arg2_len=strlen(re.arg2);re.arg_lengths_known=true;
    execute_plugin_effect(&app, &re);
    free(e_arg1);
    native_async_drain_once(&app);
    uint64_t e_code = 0;
    char *e_msg = NULL;
    g_assert_true(find_captured(17u, 203u, &e_code, &e_msg));
    g_assert_cmpuint(e_code, ==, (uint64_t)LAKEPORT_PLUGIN_ERR_PERMISSION_DENIED);
    g_assert_cmpstr(e_msg, ==, "denied_by_test");
    free(e_msg);

    char *sub_arg1 = lp_wire_pack_pair("dev.lakeport.echo", "ticks");
    LpEffectReq rsub = { .op_tag = 17u, .req_id = 204u, .arg1 = sub_arg1, .arg2 = "{}" };
    rsub.arg1_len=strlen(rsub.arg1);rsub.arg2_len=strlen(rsub.arg2);rsub.arg_lengths_known=true;
    execute_plugin_effect(&app, &rsub);
    free(sub_arg1);
    native_async_drain_once(&app);

    LpEffectReq runsub = { .op_tag = 18u, .req_id = 205u, .arg1 = "204", .arg2 = "" };
    runsub.arg1_len=strlen(runsub.arg1);runsub.arg2_len=strlen(runsub.arg2);runsub.arg_lengths_known=true;
    execute_plugin_effect(&app, &runsub);
    g_assert_cmpuint(g_last_unsub, !=, 0u);
    g_assert_false(lakeport_plugin_emit_event(g_last_unsub, "{\"t\":3}", strlen("{\"t\":3}")));

    size_t ev_cnt = 0;
    g_mutex_lock(&g_cap_lock);
    for (size_t i = 0; i < g_cap_count; i++) {
        if (g_cap[i].tag == 18u && g_cap[i].req_id == 204u) {
            g_assert_cmpuint(g_cap[i].code, ==, ev_cnt);
            ev_cnt++;
        }
    }
    g_mutex_unlock(&g_cap_lock);
    g_assert_cmpuint(ev_cnt, ==, 2u);

    plugin_close(&app);
    native_http_cleanup(&app);
    test_engine_cleanup(&app);
    lp_mirror_free(&app.mirror);
    g_mutex_lock(&g_sdk_lock);
    g_mutex_unlock(&g_sdk_lock);
    lakeport_clear_registered_plugins();
}

/* ---- 4. EXIF Orientation=6 JPEG + Multi-frame Animated GIF89a + HTTP Disk Cache -------------- */
static void test_images(uint16_t port, const char *tmp_dir) {
    /* 4a. Generate 4x2 JPEG via GdkPixbuf (left 2x2 red, right 2x2 blue), inject APP1 EXIF Orientation=6 (90 CW) */
    GdkPixbuf *src_pb = gdk_pixbuf_new(GDK_COLORSPACE_RGB, FALSE, 8, 4, 2);
    guchar *px = gdk_pixbuf_get_pixels(src_pb);
    int rs = gdk_pixbuf_get_rowstride(src_pb);
    for (int y = 0; y < 2; y++) {
        for (int x = 0; x < 4; x++) {
            guchar *p = px + y * rs + x * 3;
            p[0] = (x < 2) ? 255 : 0;
            p[1] = 0;
            p[2] = (x < 2) ? 0 : 255;
        }
    }
    gchar *jpg_buf = NULL;
    gsize jpg_len = 0;
    g_assert_true(gdk_pixbuf_save_to_buffer(src_pb, &jpg_buf, &jpg_len, "jpeg", NULL, "quality", "100", NULL));
    g_object_unref(src_pb);
    g_assert_cmpuint(jpg_len, >, 4);
    g_assert_cmpuint((uint8_t)jpg_buf[0], ==, 0xFF);
    g_assert_cmpuint((uint8_t)jpg_buf[1], ==, 0xD8);

    /* Minimal big-endian APP1 EXIF with Orientation (0x0112) = 6 */
    static const uint8_t exif_app1[] = {
        0xFF, 0xE1, 0x00, 0x22,
        'E', 'x', 'i', 'f', 0x00, 0x00,
        'M', 'M', 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08,
        0x00, 0x01,
        0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00
    };
    size_t exif_jpg_len = sizeof(exif_app1) + jpg_len;
    uint8_t *exif_jpg = malloc(exif_jpg_len);
    exif_jpg[0] = 0xFF; exif_jpg[1] = 0xD8;
    memcpy(exif_jpg + 2, exif_app1, sizeof(exif_app1));
    memcpy(exif_jpg + 2 + sizeof(exif_app1), jpg_buf + 2, jpg_len - 2);
    g_free(jpg_buf);

    g_assert_cmpint(lp_img_parse_exif_orientation(exif_jpg, exif_jpg_len), ==, 6);
    cairo_surface_t *jsurf = NULL;
    GdkPixbufAnimation *janim = NULL;
    GdkPixbufAnimationIter *jiter = NULL;
    bool j_is_anim = false;
    int jw = 0, jh = 0;
    g_assert_true(decode_image_bytes(exif_jpg, exif_jpg_len, &jsurf, &janim, &jiter, &j_is_anim, &jw, &jh));
    free(exif_jpg);
    /* 4x2 rotated 90 CW -> 2x4: top 2x2 is red, bottom 2x2 is blue */
    g_assert_cmpint(jw, ==, 2);
    g_assert_cmpint(jh, ==, 4);
    uint32_t *jpx = (uint32_t *)cairo_image_surface_get_data(jsurf);
    int jstride = cairo_image_surface_get_stride(jsurf) / 4;
    uint32_t top_px = jpx[0];
    uint32_t bot_px = jpx[3 * jstride];
    g_assert_cmpuint((top_px >> 16) & 0xFFu, >, 200u); /* red */
    g_assert_cmpuint(top_px & 0xFFu, <, 40u);
    g_assert_cmpuint(bot_px & 0xFFu, >, 200u);         /* blue */
    g_assert_cmpuint((bot_px >> 16) & 0xFFu, <, 40u);
    cairo_surface_destroy(jsurf);

    /* 4b. Minimal 2-frame 1x1 animated GIF89a (frame 0 green #00FF00 50ms, frame 1 red #FF0000 50ms) */
    static const uint8_t anim_gif[] = {
        'G','I','F','8','9','a',
        0x01,0x00, 0x01,0x00, 0xF0, 0x00, 0x00,
        0x00,0xFF,0x00,  0xFF,0x00,0x00, /* GCT: index 0 = green, index 1 = red */
        /* Graphic Control Extension (5 cs = 50 ms) */
        0x21,0xF9,0x04, 0x00, 0x05,0x00, 0x00, 0x00,
        /* Frame 0 Image Descriptor (1x1 at 0,0) + LZW index 0 */
        0x2C, 0x00,0x00, 0x00,0x00, 0x01,0x00, 0x01,0x00, 0x00,
        0x02, 0x02, 0x44, 0x01, 0x00,
        /* Graphic Control Extension (5 cs = 50 ms) */
        0x21,0xF9,0x04, 0x00, 0x05,0x00, 0x00, 0x00,
        /* Frame 1 Image Descriptor (1x1 at 0,0) + LZW index 1 */
        0x2C, 0x00,0x00, 0x00,0x00, 0x01,0x00, 0x01,0x00, 0x00,
        0x02, 0x02, 0x4C, 0x01, 0x00,
        0x3B
    };
    cairo_surface_t *gsurf = NULL;
    GdkPixbufAnimation *ganim = NULL;
    GdkPixbufAnimationIter *giter = NULL;
    bool g_is_anim = false;
    int gw = 0, gh = 0;
    #pragma GCC diagnostic push
    #pragma GCC diagnostic ignored "-Wdeprecated-declarations"
    GTimeVal tv = { .tv_sec = 1000, .tv_usec = 0 };
    g_assert_true(decode_image_bytes(anim_gif, sizeof(anim_gif), &gsurf, &ganim, &giter, &g_is_anim, &gw, &gh));
    g_assert_true(g_is_anim);
    g_object_unref(giter);
    giter = gdk_pixbuf_animation_get_iter(ganim, &tv);
    cairo_surface_destroy(gsurf);
    gsurf = pixbuf_to_cairo_surface(gdk_pixbuf_animation_iter_get_pixbuf(giter));
    uint32_t f0_argb = *(uint32_t *)cairo_image_surface_get_data(gsurf);
    g_assert_cmpuint(f0_argb, ==, 0xFF00FF00u); /* green */
    tv.tv_usec += 70000; /* +70ms -> frame 1 */
    gdk_pixbuf_animation_iter_advance(giter, &tv);
    cairo_surface_destroy(gsurf);
    gsurf = pixbuf_to_cairo_surface(gdk_pixbuf_animation_iter_get_pixbuf(giter));
    uint32_t f1_argb = *(uint32_t *)cairo_image_surface_get_data(gsurf);
    g_assert_cmpuint(f1_argb, ==, 0xFFFF0000u); /* red */
    cairo_surface_destroy(gsurf);
    g_object_unref(giter);
    g_object_unref(ganim);
    #pragma GCC diagnostic pop

    /* 4c. HTTP image fetch + SHA-256 disk cache verification */
    const char *prev_xdg = getenv("XDG_CACHE_HOME");
    char *saved_xdg = prev_xdg ? strdup(prev_xdg) : NULL;
    setenv("XDG_CACHE_HOME", tmp_dir, 1);
    char img_url[128];
    snprintf(img_url, sizeof(img_url), "http://127.0.0.1:%u/red.png", port);
    size_t net_len = 0;
    uint8_t *net_raw = load_raw_img_source(img_url, ".", &net_len);
    g_assert_nonnull(net_raw);
    g_assert_cmpuint(net_len, ==, sizeof(k_red_1x1_png));
    free(net_raw);

    gchar *sha = g_compute_checksum_for_string(G_CHECKSUM_SHA256, img_url, -1);
    char expected_cache[PATH_MAX];
    snprintf(expected_cache, sizeof(expected_cache), "%s/lakeport-img-cache/%s.img", tmp_dir, sha);
    g_free(sha);
    g_assert_cmpint(access(expected_cache, R_OK), ==, 0);
    g_assert_cmpuint(atomic_load(&g_image_requests), ==, 1u);
    net_raw = load_raw_img_source(img_url, ".", &net_len);
    g_assert_nonnull(net_raw);
    g_assert_cmpmem(net_raw, net_len, k_red_1x1_png, sizeof(k_red_1x1_png));
    free(net_raw);
    g_assert_cmpuint(atomic_load(&g_image_requests), ==, 1u);
    g_assert_cmpint(unlink(expected_cache), ==, 0);
    char *cache_dir = g_path_get_dirname(expected_cache);
    g_assert_cmpint(rmdir(cache_dir), ==, 0);
    g_free(cache_dir);
    if (saved_xdg) { setenv("XDG_CACHE_HOME", saved_xdg, 1); free(saved_xdg); }
    else unsetenv("XDG_CACHE_HOME");
}

/* ---- 5. <native-view> + Complete Inline <svg> Cairo Verification ----------------------------- */
static void test_custom_nv_draw(cairo_t *cr, double w, double h, const LpElementValue *properties, void *ud) {
    int *calls = (int *)ud;
    (*calls)++;
    g_assert_nonnull(properties);
    LpElementString key;g_assert_true(lp_element_value_string(lp_element_value_at(lp_element_value_at(properties,0),0),&key));g_assert_cmpmem(key.data,key.length,"zoom",4);
    cairo_set_source_rgb(cr, 1.0, 0.0, 1.0); /* solid magenta */
    cairo_rectangle(cr, 0, 0, w, h);
    cairo_fill(cr);
}

static LpNodeStyle *make_style(uint16_t kv_cnt, const LpKeyVal *kvs) {
    LpNodeStyle *s = calloc(1, sizeof(LpNodeStyle));
    s->tag_kind = LP_TAG_KIND_DIV;
    s->attr_count = kv_cnt;
    if (kv_cnt > 0) {
        s->attrs = calloc(kv_cnt, sizeof(LpKeyVal));
        for (uint16_t i = 0; i < kv_cnt; i++) {
            s->attrs[i].key = strdup(kvs[i].key);
            s->attrs[i].val = strdup(kvs[i].val);
        }
    }
    return s;
}

/* Canonical typed content fixtures retain the renderer's original geometry and attributes. */
static LpDataTerm *render_content(unsigned id){
 if(id==2){LpDataTerm *p=pair(s("zoom"),nv(2,node(LP_TERM_INT_NONNEG)));p->b->a->a->nat_le=calloc(1,1);p->b->a->a->nat_le[0]=2;p->b->a->a->nat_len=1;return ct(3,5,R(s("dev.lakeport.custom-map"),seq(&p,1)));}
 if(id==4)return ct(3,5,R(s("dev.lakeport.unknown"),empty()));
 if(id<6)return ct(3,0,nat(0));
 static const unsigned kinds[]={0,9,10,13,13,12,2,8,3,1};
 static const unsigned keys[][6]={{0},{0},{28,11,12,13,14},{29,30},{29,30},{28},{2,3,4},{27},{5,6,7,8,16},{1,16}};
 static const char *vals[][6]={{"0 0 100 100"},{0},{"g1","0%","0%","100%","0%"},{"0%","#ff0000"},{"100%","#0000ff"},{"c1"},{"50","50","40"},{"url(#c1)"},{"0","0","100","100","url(#g1)"},{"M 45 50 A 5 5 0 1 1 55 50 A 5 5 0 1 1 45 50 Z","#00ff00"}};
 unsigned index=id-6;LpDataTerm *attrs[6];size_t count=0;while(count<6&&vals[index][count]){attrs[count]=pair(nat(keys[index][count]),s(vals[index][count]));count++;}
 return ct(3,4,R(nat(kinds[index]),seq(attrs,count)));
}

static void add_mirror_box(LpViewMirror *m, uint32_t id, int32_t parent_id, LpNodeStyle *st, const uint8_t *content, size_t content_len) {
    (void)content;(void)content_len;
    LpElementValue *value=decode_fixture(props(render_content(id),none()));
    LpReplyOp op = { .kind = LP_OP_CREATE_ELEMENT, .id = id, .element=value };
    char err[64];
    g_assert_true(lp_mirror_apply_op(m, &op, err, sizeof(err)));
    lp_element_value_free(op.element);
    if (parent_id >= 0) {
        LpMirrorNode *parent = lp_mirror_get(m, (uint32_t)parent_id);
        LpReplyOp place = { .kind = LP_OP_PLACE, .id = id, .has_parent = true,
            .parent = (uint32_t)parent_id, .index = (uint32_t)parent->child_count };
        g_assert_true(lp_mirror_apply_op(m, &place, err, sizeof(err)));
    } else {
        LpReplyOp place={.kind=LP_OP_PLACE,.id=id,.has_parent=false,.index=0};
        g_assert_true(lp_mirror_apply_op(m,&place,err,sizeof(err)));
    }
    st->node_id = id;
    LpMirrorNode *mn = lp_mirror_get(m, id);
    g_assert_nonnull(mn);
    lp_node_style_free(mn->style);free(mn->style);mn->style = st;
}

static void test_native_view_and_svg(void) {
    lakeport_clear_registered_plugins();
    int nv_draws = 0;
    g_assert_true(lakeport_register_native_view("dev.lakeport.custom-map", NULL, NULL, test_custom_nv_draw, &nv_draws));

    HostApp app;
    memset(&app, 0, sizeof(app));
    app.cfg.headless = true;
    app.cfg.width = 200;
    app.cfg.height = 100;
    app.vp = (LpViewport){ .width_px = 200.0f, .height_px = 100.0f, .density = 1.0f, .font_scale = 1.0f, .dark = false };
    app.inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };
    test_engine_setup(&app);
    lp_mirror_init(&app.mirror);


    /* Root flex row (200x100):
     *   - child 2 (0..50, 0..100): registered <native-view view="dev.lakeport.custom-map"> with green fallback child 3
     *   - child 4 (50..100, 0..100): unregistered <native-view view="dev.lakeport.unknown"> with green fallback child 5
     *   - child 6 (100..200, 0..100): <svg viewBox="0 0 100 100"> with <defs> linearGradient + clipPath + shapes */
    add_mirror_box(&app.mirror, 1, -1, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 2, 1, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 3, 2, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 4, 1, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 5, 4, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 6, 1, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 7, 6, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 8, 7, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 9, 8, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 10, 8, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 11, 7, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 12, 11, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 13, 6, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 14, 13, make_style(0, NULL), NULL, 0);
    add_mirror_box(&app.mirror, 15, 13, make_style(0, NULL), NULL, 0);
    host_layout(&app);

    g_assert_false(app.terminal);
    /* Private mutable paint fixture, never installed in an owning frame. Semantic
     * reads remain pinned to the real production frame built above. */
    LpStyledDocument paint_doc;lp_styled_doc_init(&paint_doc);
    lp_styled_doc_build_and_layout(&paint_doc,&app.mirror,NULL,app.measurer,app.vp,&app.inter);
    for(size_t i=0;i<paint_doc.node_count;i++){
        LpLayoutNode *n=paint_doc.all_nodes[i];const LpLayoutNode *published=lp_native_frame_find(app.frame,n->id);
        if(published){n->laid_out=published->laid_out;n->native_mounted=published->native_mounted;}
    }
    /* Fixed renderer fixture: layout mathematics is covered by layout_native_test. */
    for (int64_t sid = -4; sid <= -2; sid++) {
        LpLayoutNode *s = lp_styled_doc_find_by_id(&paint_doc, sid);
        if (s) { s->x = 0; s->y = 0; s->width = 200; s->height = 100; }
    }
    for (uint32_t id = 1; id <= 6; id++) {
        LpLayoutNode *n = lp_styled_doc_find_by_id(&paint_doc, id);
        g_assert_nonnull(n);
        n->x = (id == 4 ? 50 : id == 6 ? 100 : 0);
        n->y = 0;
        n->width = id == 1 ? 200 : id == 6 ? 100 : 50;
        n->height = 100;
        n->style.background_color = (id == 3 || id == 5) ? 0xFF00FF00u : 0;
    }
    paint_doc.root->style.background_color = 0xFFFFFFFFu;
    cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 200, 100);
    cairo_t *cr = cairo_create(surf);
    { HOST_READ(&app);
      cairo_set_source_rgb(cr,1,1,1);cairo_paint(cr);
      paint_node_rec(&app,cr,paint_doc.root);
    }
    cairo_surface_flush(surf);

    g_assert_cmpint(nv_draws, ==, 1);
    uint32_t *px = (uint32_t *)cairo_image_surface_get_data(surf);
    int st = cairo_image_surface_get_stride(surf) / 4;

    /* Registered <native-view> at x=25, y=50 -> magenta (0xFFFF00FF), fallback green suppressed */
    g_assert_cmpuint(px[50 * st + 25], ==, 0xFFFF00FFu);
    /* Unregistered <native-view> at x=75, y=50 -> fallback green rendered (0xFF00FF00) */
    g_assert_cmpuint(px[50 * st + 75], ==, 0xFF00FF00u);
    /* SVG outside circle clip at x=103, y=3 -> white background (0xFFFFFFFF) */
    g_assert_cmpuint(px[3 * st + 103], ==, 0xFFFFFFFFu);
    /* SVG inside circle clip left (x=120, y=50) -> predominantly red from linearGradient */
    uint32_t svg_left = px[50 * st + 120];
    g_assert_cmpuint((svg_left >> 16) & 0xFFu, >, 160u);
    g_assert_cmpuint(svg_left & 0xFFu, <, 100u);
    /* SVG inside circle clip right (x=180, y=50) -> predominantly blue from linearGradient */
    uint32_t svg_right = px[50 * st + 180];
    g_assert_cmpuint(svg_right & 0xFFu, >, 160u);
    g_assert_cmpuint((svg_right >> 16) & 0xFFu, <, 100u);
    /* SVG center (x=150, y=50) -> green A-arc circle */
    g_assert_cmpuint(px[50 * st + 150], ==, 0xFF00FF00u);

    cairo_destroy(cr);
    cairo_surface_destroy(surf);
    lp_native_frame_release(app.frame);
    lp_mirror_free(&app.mirror);
    lp_styled_doc_free(&paint_doc);
    lp_native_stylesheet_release(app.styles);lp_native_engine_release(app.engine);
    lp_measurer_destroy(app.measurer);
    lakeport_clear_registered_plugins();
}

int main(void) {
    test_element_admission();
    test_universal_async_payload();
    test_typed_router();
    test_wirepack_and_base64();

    int srv_fd = socket(AF_INET, SOCK_STREAM, 0);
    g_assert_cmpint(srv_fd, >=, 0);
    int one = 1;
    setsockopt(srv_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    g_assert_cmpint(bind(srv_fd, (struct sockaddr *)&addr, sizeof(addr)), ==, 0);
    g_assert_cmpint(listen(srv_fd, 16), ==, 0);
    socklen_t alen = sizeof(addr);
    g_assert_cmpint(getsockname(srv_fd, (struct sockaddr *)&addr, &alen), ==, 0);
    uint16_t port = ntohs(addr.sin_port);

    HttpTestServer srv = { .listen_fd = srv_fd, .stop = false };
    pthread_t srv_th;
    g_assert_cmpint(pthread_create(&srv_th, NULL, http_accept_loop, &srv), ==, 0);

    const char *task_tmp = getenv("TMPDIR");
    g_assert_nonnull(task_tmp);
    char *tmp_tpl = g_build_filename(task_tmp, "lp-wave2-linux-test-XXXXXX", NULL);
    char *tmp_dir = mkdtemp(tmp_tpl);
    g_assert_nonnull(tmp_dir);

    test_http_transports(port);
    test_plugins();
    test_images(port, tmp_dir);
    test_native_view_and_svg();

    atomic_store(&srv.stop, true);
    shutdown(srv_fd, SHUT_RDWR);
    close(srv_fd);
    pthread_join(srv_th, NULL);
    clear_captured();

    g_assert_cmpint(rmdir(tmp_dir), ==, 0);
    g_free(tmp_tpl);
    puts("wave2_features_test PASS");
    return 0;
}
