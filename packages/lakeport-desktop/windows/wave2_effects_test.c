/* Executes the production Windows effect queue against a local HTTP peer.
 * Does not execute Lean or validate Direct2D/image pixels. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); } } while (0)
static LpwAsyncManager async_manager;
static uint64_t unsubscribed, sub_token;
static LpwPluginOwner owner;
static LpwAsyncEvent *await_event(uint64_t tag, uint64_t id) {
    ULONGLONG deadline = GetTickCount64() + 5000;
    while (GetTickCount64() < deadline) {
        LpwAsyncEvent *ev = lpw_plugin_drain(&owner);
        if(!ev)ev=lpw_async_drain(&async_manager);
        if (ev) {
            CHECK(ev->tag == tag && ev->req_id == id && ev->next == NULL);
            return ev;
        }
        Sleep(1);
    }
    fprintf(stderr,"FAIL event timeout\n");exit(1);
}
static void invoke(uint64_t id, const char *method, const char *payload, size_t len, void *ud) {
    (void)ud;
    if (!strcmp(method, "ping")) lakeport_plugin_resolve(id, payload, len);
    else lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_PERMISSION_DENIED, "denied_by_test",14);
}
static void subscribe(uint64_t id, const char *event, const char *payload, size_t len, void *ud) {
    (void)payload; (void)len; (void)ud; sub_token=id; CHECK(!strcmp(event, "ticks"));
    CHECK(lakeport_plugin_emit_event(id, "{\"t\":1}",7));
    CHECK(lakeport_plugin_emit_event(id, "{\"t\":2}",7));
}
static void unsubscribe(uint64_t id, void *ud) { (void)ud; unsubscribed = id; }
static void plugin_call(uint64_t op, uint64_t id, const char *plugin, const char *method) {
    char *pair = lp_wire_pack_pair(plugin, method); CHECK(pair);
    LpEffectReq r={op,id,pair,"{}",strlen(pair),2,true}; CHECK(lpw_plugin_execute(&owner,&r)); free(pair);
}
static void test_plugins(void) {
    plugin_call(16, 201, "dev.lakeport.unknown", "ping");
    LpwAsyncEvent *e = await_event(17, 201);
    CHECK(e->code == 0 && !strcmp(e->payload, "UNSUPPORTED_PLATFORM"));
    lpw_async_free_events(e);
    CHECK(lakeport_register_plugin("dev.lakeport.echo", invoke, subscribe, unsubscribe, NULL));
    plugin_call(16, 202, "dev.lakeport.echo", "ping");
    e = await_event(16, 202); CHECK(!strcmp(e->payload, "{}")); lpw_async_free_events(e);
    plugin_call(16, 203, "dev.lakeport.echo", "denied");
    e = await_event(17, 203); CHECK(e->code == LAKEPORT_PLUGIN_ERR_PERMISSION_DENIED);
    CHECK(!strcmp(e->payload, "denied_by_test")); lpw_async_free_events(e);
    plugin_call(17, 204, "dev.lakeport.echo", "ticks");
    e = lpw_plugin_drain(&owner);
    CHECK(e && e->tag == 18 && e->req_id == 204 && e->code == 0 && !strcmp(e->payload, "{\"t\":1}"));
    CHECK(e->next && e->next->tag == 18 && e->next->req_id == 204 && e->next->code == 1);
    CHECK(!strcmp(e->next->payload, "{\"t\":2}") && !e->next->next); lpw_async_free_events(e);
    LpEffectReq r={18,205,"204","",3,0,true}; CHECK(lpw_plugin_execute(&owner,&r)); CHECK(unsubscribed == sub_token);
    CHECK(!lakeport_plugin_emit_event(sub_token, "{}",2));
    lakeport_clear_registered_plugins();
}
static void request(uint64_t op, uint64_t id, const char *base, const char *path, const char *method, const char *headers, const char *body) {
    char url[512]; snprintf(url, sizeof(url), "%s%s", base, path);
    char *a = lp_wire_pack_pair(method, url), *b = lp_wire_pack_pair(headers, body);
    CHECK(a && b); LpEffectReq r={op,id,a,b,strlen(a),strlen(b),true};CHECK(lpw_http_async_execute_request(&async_manager,".",&r));free(a);free(b);
}
static void test_http(const char *base) {
    LpWireHeader h = { "X-Test", "pipe|slash\\ok" };
    char *headers = lp_wire_encode_headers(&h, 1); CHECK(headers);
    request(12, 101, base, "/echo", "POST", headers, "{\"n\":42}"); free(headers);
    LpwAsyncEvent *e = await_event(11, 101); CHECK(e->code == 201);
    char *rh = NULL, *body = NULL; CHECK(lp_wire_unpack_pair(e->payload, &rh, &body));
    CHECK(!strcmp(body, "{\"hdr\":true,\"echo\":{\"n\":42}}"));
    LpWireHeader *decoded = NULL; size_t count = 0; bool found = false;
    CHECK(lp_wire_decode_headers(rh, &decoded, &count));
    for (size_t i = 0; i < count; i++) if (!_stricmp(decoded[i].key, "X-Resp") && !strcmp(decoded[i].val, "r|1")) found = true;
    CHECK(found); lp_wire_free_headers(decoded, count); free(rh); free(body); lpw_async_free_events(e);
    request(13, 102, base, "/sse", "GET", "", "");
    unsigned chunks = 0; bool done = false; ULONGLONG deadline = GetTickCount64() + 5000;
    const char *expected[] = { "event: delta\ndata: hello", "data: world|2", "data: done" };
    while (!done && GetTickCount64() < deadline) {
        e = lpw_async_drain(&async_manager);
        for (LpwAsyncEvent *it = e; it; it = it->next) {
            CHECK(it->req_id == 102);
            if (it->tag == 12) { CHECK(chunks < 3 && it->code == chunks && !strcmp(it->payload, expected[chunks])); chunks++; }
            else { CHECK(it->tag == 13 && it->code == 200 && !strcmp(it->payload, "")); done = true; }
        }
        lpw_async_free_events(e); Sleep(1);
    }
    CHECK(done && chunks == 3);
    request(13, 103, base, "/hang", "GET", "", "");
    e = await_event(12, 103); CHECK(!strcmp(e->payload, "data: ready")); lpw_async_free_events(e);
    ULONGLONG start = GetTickCount64();
    LpEffectReq cancel={14,104,"103","",3,0,true};CHECK(lpw_http_async_execute_request(&async_manager,".",&cancel));
    e = await_event(14, 104); CHECK(e->code == 103); lpw_async_free_events(e);
    lpw_async_shutdown(&async_manager); CHECK(GetTickCount64() - start < 2000);
    CHECK(lpw_async_drain(&async_manager) == NULL);
}
int main(int argc, char **argv) {
    CHECK(argc == 2); test_plugins(); test_http(argv[1]); puts("wave2_effects_test PASS"); return 0;
}
