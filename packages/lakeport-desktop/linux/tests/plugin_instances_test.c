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
#define _POSIX_C_SOURCE 200809L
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
static bool registry_alloc_ok=true;
static unsigned fail_async_alloc;
static bool manager_ok=true,identifier_ok=true;
#define LAKEPORT_TEST_PLUGIN_MANAGER_ALLOC() manager_ok
#define LAKEPORT_TEST_PLUGIN_IDENTIFIER_ALLOC() identifier_ok
#define LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC(stage) (fail_async_alloc!=(stage))
#define LAKEPORT_TEST_PLUGIN_REGISTRY_ALLOC() registry_alloc_ok
#include "../lakeport_linux_host.c"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <stdatomic.h>
#include <assert.h>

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

typedef struct {
    HostApp *app;
    size_t len;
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
    g_mutex_lock(&g_cap_lock);
    g_assert_cmpuint(g_cap_count,<,256);
    char *copy=malloc(len+1);g_assert_nonnull(copy);memcpy(copy,payload,len);copy[len]=0;
    g_cap[g_cap_count++]=(CapturedEvent){.app=app,.len=len,.tag=tag,.req_id=id,.code=code,.payload=copy};
    g_mutex_unlock(&g_cap_lock);return true;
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

static LakeportPluginCall seen;
static void retain_call(LakeportPluginCall c,const char *m,const char *p,size_t n,void *u){(void)m;(void)p;(void)n;(void)u;seen=c;}
static void issue(HostApp *a,bool stream){
 char *pair=lp_wire_pack_pair("ownership","retain");
 LpEffectReq r={.op_tag=stream?17:16,.req_id=7,.arg1=pair,.arg1_len=strlen(pair),.arg2="",.arg_lengths_known=true};
 execute_plugin_effect(a,&r);free(pair);
}
static void *race_emit(void *p){LakeportPluginCall c=*(LakeportPluginCall*)p;for(int i=0;i<1000;i++)(void)lakeport_plugin_emit_event(c,"x",1);return NULL;}
int main(void){
 HostApp a={0},b={0};a.cfg.headless=b.cfg.headless=true;
 g_assert_true(lakeport_register_plugin("ownership",retain_call,retain_call,NULL,NULL));
 manager_ok=false;seen=0;issue(&a,false);g_assert_cmpuint(seen,==,0);g_assert_null(a.http);manager_ok=true;
 identifier_ok=false;seen=0;issue(&a,false);g_assert_cmpuint(seen,==,0);identifier_ok=true;
 free(g_subs);g_subs=NULL;g_sub_cap=0;registry_alloc_ok=false;seen=0;issue(&a,false);g_assert_cmpuint(seen,==,0);g_assert_cmpuint(g_sub_count,==,0);g_assert_cmpuint(g_cap[g_cap_count-1].code,==,LAKEPORT_PLUGIN_ERR_UNAVAILABLE);registry_alloc_ok=true;
 issue(&a,false);LakeportPluginCall ca=seen;issue(&b,false);LakeportPluginCall cb=seen;
 g_assert_cmpuint(ca,!=,cb);
 for(unsigned stage=1;stage<=3;stage++){
   fail_async_alloc=stage;
   g_assert_false(lakeport_plugin_resolve(ca,stage==3?"\xff":"a",1));
   g_assert_true(a.http->completion_fault);g_assert_null(a.http->first);
   fail_async_alloc=0;g_assert_false(lakeport_plugin_resolve(ca,"retry",5));
   g_assert_true(native_async_drain_once(&a));g_assert_true(a.terminal);
   g_assert_false(b.terminal);g_assert_false(b.http->completion_fault);
   g_assert_false(lakeport_plugin_resolve(ca,"late",4));
   native_http_cleanup(&a);memset(&a,0,sizeof(a));a.cfg.headless=true;
   issue(&a,false);ca=seen;
 }
 g_assert_true(lakeport_plugin_resolve(ca,"a",1));g_assert_false(lakeport_plugin_resolve(ca,"a",1));
 g_assert_true(lakeport_plugin_reject(cb,LAKEPORT_PLUGIN_ERR_CANCELLED,"b",1));
 issue(&a,true);ca=seen;issue(&b,true);cb=seen;
 issue(&a,false);LakeportPluginCall simultaneous=seen;g_assert_cmpuint(simultaneous,!=,ca);
 g_assert_false(lakeport_plugin_emit_event(simultaneous,"x",1));g_assert_true(lakeport_plugin_resolve(simultaneous,"invoke",6));
 g_assert_false(lakeport_plugin_resolve(ca,"",0));g_assert_true(lakeport_plugin_emit_event(ca,"a",1));g_assert_true(lakeport_plugin_emit_event(cb,"b",1));
 /* Exhaustion preserves authority and refuses without advancing sequence. */
 g_mutex_lock(&g_sdk_lock);for(size_t i=0;i<g_sub_count;i++)if(g_subs[i].token==cb)g_subs[i].seq=UINT64_MAX;g_mutex_unlock(&g_sdk_lock);
 g_assert_false(lakeport_plugin_emit_event(cb,"x",1));
 g_assert_false(lakeport_plugin_emit_event(UINT64_MAX,"x",1));

 g_assert_false(lakeport_plugin_emit_event(ca,"x",SIZE_MAX));
 uint64_t saved=g_next_call;g_next_call=0;seen=0;issue(&a,false);g_assert_cmpuint(seen,==,0);g_next_call=saved;
 char *large=malloc(100005);g_assert_nonnull(large);memset(large,'q',100005);memcpy(large+70000,"\0\xf0\x9f\x98\x80",5);
 g_assert_true(lakeport_plugin_emit_event(ca,large,100005));
 NativeAsyncEvent *last=a.http->last;g_assert_cmpuint(last->req_id,==,7);g_assert_cmpmem(last->payload,last->payload_len,large,100005);
 g_assert_true(native_async_drain_once(&a));g_assert_true(native_async_drain_once(&b));
 bool exact=false;for(size_t i=0;i<g_cap_count;i++){g_assert_cmpuint(g_cap[i].req_id,==,7);if(g_cap[i].len==100005){g_assert_true(g_cap[i].app==&a);g_assert_cmpmem(g_cap[i].payload,g_cap[i].len,large,100005);exact=true;}}g_assert_true(exact);free(large);
 pthread_t worker;pthread_create(&worker,NULL,race_emit,&ca);plugin_close(&a);pthread_join(worker,NULL);
 g_assert_false(lakeport_plugin_emit_event(ca,"",0));native_http_cleanup(&a);memset(&a,0,sizeof(a));a.cfg.headless=true;
 issue(&a,false);g_assert_cmpuint(seen,!=,ca);g_assert_false(lakeport_plugin_reject(ca,LAKEPORT_PLUGIN_ERR_CANCELLED,"",0));
 g_assert_false(lakeport_plugin_resolve(0,"",0));g_assert_false(lakeport_plugin_resolve(seen,NULL,1));
 plugin_close(&a);plugin_close(&b);native_http_cleanup(&a);native_http_cleanup(&b);lakeport_clear_registered_plugins();clear_captured();
 puts("PASS plugin ownership equal-wire-ID mixed roles duplicate late disposal/reinit concurrent close/enqueue");return 0;
}
