/* Production codec linked unchanged except allocation hooks; queue_under_test.inc
 * is extracted verbatim from the named host by run_effect_req_spans_tests.sh.
 * This proves the codec/queue seam, not WebSocket admission or full-host behavior. */
#include "../lp2_wire_native.h"
#include "effect_req_test_alloc.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static size_t alloc_calls, fail_at, outstanding;
static int should_fail(void) { return ++alloc_calls == fail_at && fail_at != 0; }
void *lp_span_test_malloc(size_t n) {
    if (should_fail()) return NULL;
    void *p = malloc(n); if (p) outstanding++; return p;
}
void *lp_span_test_calloc(size_t n, size_t s) {
    if (should_fail()) return NULL;
    void *p = calloc(n, s); if (p) outstanding++; return p;
}
void *lp_span_test_realloc(void *p, size_t n) {
    assert(n != 0);
    if (should_fail()) return NULL;
    int was_null = p == NULL;
    void *r = realloc(p, n); if (r && was_null) outstanding++; return r;
}
void lp_span_test_free(void *p) {
    if (p) { assert(outstanding > 0); outstanding--; free(p); }
}
static void inject(size_t nth) { alloc_calls = 0; fail_at = nth; }

typedef struct {
    LpEffectReq *queued_effects;
    size_t queued_effect_count, queued_effect_cap;
    bool terminal;
    char terminal_msg[256];
} HostApp;
#define realloc lp_span_test_realloc
#include "queue_under_test.inc"
#undef realloc

static const unsigned char first[] = {'1', 0, 'x'};
static const unsigned char second[] = {'a', 0, 'b', 0xe2, 0x82, 0xac};
/* Independently assembled canonical LPDT, not a round trip through the encoder. */
static size_t fixture(unsigned char *out, const unsigned char *a, size_t n,
                      const unsigned char *b, size_t m) {
    const unsigned char prefix[] = {
        'L','P','D','T',1,0,0,0, 1,0,0,0,1,
        6,2,6,2,6,4,4, 8,3,1,0,0,0,10, 8,3,1,0,0,0,77, 8,6
    };
    size_t at = sizeof(prefix); memcpy(out, prefix, at);
    for (unsigned i = 0; i < 4; i++) out[at++] = (unsigned char)(n >> (8*i));
    if (n) { memcpy(out + at, a, n); }
    at += n; out[at++] = 6;
    for (unsigned i = 0; i < 4; i++) out[at++] = (unsigned char)(m >> (8*i));
    if (m) { memcpy(out + at, b, m); }
    return at + m;
}
static LpEffectReq view(void) {
    LpEffectReq r; memset(&r, 0, sizeof(r));
    r.op_tag = 10; r.req_id = 77;
    r.arg1 = (char *)first; r.arg2 = (char *)second;
    r.arg1_len = sizeof(first); r.arg2_len = sizeof(second); r.arg_lengths_known = true;
    return r;
}
static void spans(const LpEffectReq *r) {
    assert(r->op_tag == 10 && r->req_id == 77 && r->arg_lengths_known);
    assert(r->arg1_len == sizeof(first) && r->arg2_len == sizeof(second));
    assert(memcmp(r->arg1, first, sizeof(first)) == 0);
    assert(memcmp(r->arg2, second, sizeof(second)) == 0);
    assert(r->arg1[r->arg1_len] == 0 && r->arg2[r->arg2_len] == 0);
}
static void empty(const LpEffectReq *r) {
    assert(!r->arg_lengths_known && !r->arg1 && !r->arg2 && !r->arg1_len && !r->arg2_len);
    assert(!r->op_tag && !r->req_id);
}
static void clean_host(HostApp *app) {
    for (size_t i=0; i<app->queued_effect_count; i++) lp_effect_req_free(&app->queued_effects[i]);
    lp_span_test_free(app->queued_effects); memset(app, 0, sizeof(*app));
}
int main(void) {
    unsigned char bytes[128]; size_t n = fixture(bytes, first, sizeof(first), second, sizeof(second));
    LpEffectReq decoded, copy, src = view();
    inject(0); assert(lp_codec_decode_effect_req(bytes, n, &decoded)); spans(&decoded);
    assert(strlen(decoded.arg2) == 1); /* Shows why the legacy char* alone loses data. */
    assert(lp_effect_req_clone(&copy, &decoded)); spans(&copy);
    assert(copy.arg1 != decoded.arg1 && copy.arg2 != decoded.arg2);
    decoded.arg2[0] = 'z'; lp_effect_req_free(&decoded); spans(&copy);
    assert(!lp_effect_req_clone(&copy, &copy)); spans(&copy);
    lp_effect_req_free(&copy); lp_effect_req_free(&copy); empty(&copy); assert(!outstanding);
    puts("PASS independent LPDT embedded-NUL/UTF8 decode, exact independent clone, source lifetime and free/reset");

    LpEffectReq zero; memset(&zero, 0, sizeof(zero)); zero.arg_lengths_known = true;
    assert(lp_effect_req_clone(&copy, &zero));
    assert(copy.arg_lengths_known && copy.arg1 && copy.arg2 && !copy.arg1_len && !copy.arg2_len);
    assert(copy.arg1[0] == 0 && copy.arg2[0] == 0); lp_effect_req_free(&copy);
    zero.arg_lengths_known = false; zero.arg1 = (char *)(uintptr_t)1;
    inject(0); assert(!lp_effect_req_clone(&copy, &zero)); empty(&copy); assert(!alloc_calls);
    for (unsigned which=0; which<4; which++) {
        LpEffectReq bad = src;
        if (which==0) bad.arg1_len=SIZE_MAX;
        if (which==1) bad.arg2_len=SIZE_MAX;
        if (which==2) bad.arg1=NULL;
        if (which==3) bad.arg2=NULL;
        inject(0); assert(!lp_effect_req_clone(&copy,&bad)); empty(&copy); assert(!alloc_calls);
    }
    assert(!lp_effect_req_clone(NULL,&src)); assert(!lp_effect_req_clone(&copy,NULL)); empty(&copy);
    for(size_t fail=1;fail<=2;fail++) {
        inject(fail); assert(!lp_effect_req_clone(&copy,&src)); empty(&copy); assert(!outstanding);
    }
    puts("PASS known-empty versus unknown, null spans, overflow and both clone allocation failures");

    inject(0); assert(lp_codec_decode_effect_req(bytes,n,&decoded)); size_t total=alloc_calls;
    lp_effect_req_free(&decoded); assert(!outstanding);
    for(size_t fail=1;fail<=total;fail++) {
        inject(fail); assert(!lp_codec_decode_effect_req(bytes,n,&decoded)); empty(&decoded); assert(!outstanding);
    }
    inject(0);
    for(size_t cut=0;cut<n;cut++) { assert(!lp_codec_decode_effect_req(bytes,cut,&decoded)); empty(&decoded); assert(!outstanding); }
    bytes[n]=0; assert(!lp_codec_decode_effect_req(bytes,n+1,&decoded)); empty(&decoded);
    unsigned char bom[] = {0xef,0xbb,0xbf,0,'x'};
    size_t k=fixture(bytes,NULL,0,bom,sizeof(bom)); assert(lp_codec_decode_effect_req(bytes,k,&decoded));
    assert(decoded.arg_lengths_known && decoded.arg1_len==0 && decoded.arg2_len==sizeof(bom));
    assert(!memcmp(decoded.arg2,bom,sizeof(bom))); lp_effect_req_free(&decoded); assert(!outstanding);
    printf("PASS all %zu decode allocation failures, truncated/trailing bytes, known empty and BOM/NUL bytes\n",total);

    HostApp app; memset(&app,0,sizeof(app));
    n=fixture(bytes,first,sizeof(first),second,sizeof(second));
    assert(lp_codec_decode_effect_req(bytes,n,&decoded)); queue_effect_req(&app,&decoded);
    assert(!app.terminal && app.queued_effect_count==1); lp_effect_req_free(&decoded);
    spans(&app.queued_effects[0]); clean_host(&app); assert(!outstanding);
    for(size_t fail=1;fail<=3;fail++) {
        inject(fail); queue_effect_req(&app,&src);
        assert(app.terminal && !app.queued_effect_count && !app.queued_effect_cap && !app.queued_effects);
        assert(!outstanding); size_t calls=alloc_calls; queue_effect_req(&app,&src); assert(alloc_calls==calls);
        memset(&app,0,sizeof(app));
    }
    inject(0); zero.arg1=NULL; queue_effect_req(&app,&zero);
    assert(app.terminal && !app.queued_effect_count && !outstanding); memset(&app,0,sizeof(app));
    for(unsigned i=0;i<16;i++) queue_effect_req(&app,&src);
    assert(app.queued_effect_count==16 && app.queued_effect_cap==16);
    size_t live=outstanding; LpEffectReq *saved=app.queued_effects;
    inject(3); queue_effect_req(&app,&src);
    assert(app.terminal && app.queued_effect_count==16 && app.queued_effect_cap==16 && app.queued_effects==saved);
    assert(outstanding==live); for(unsigned i=0;i<16;i++) spans(&app.queued_effects[i]);
    clean_host(&app); assert(!outstanding);
    inject(0); for(unsigned i=0;i<17;i++) queue_effect_req(&app,&src);
    assert(!app.terminal && app.queued_effect_count==17 && app.queued_effect_cap==32); clean_host(&app);
    for(unsigned i=0;i<2;i++) {
        app.queued_effect_count=app.queued_effect_cap=i ? SIZE_MAX/sizeof(LpEffectReq) : SIZE_MAX;
        queue_effect_req(&app,&src); assert(app.terminal && !app.queued_effects && !outstanding);
        memset(&app,0,sizeof(app));
    }
    printf("PASS production host queue NUL/lifetime, growth, terminal admission, allocation and capacity-overflow failures (struct=%zu)\n",sizeof(LpEffectReq));
    return 0;
}
