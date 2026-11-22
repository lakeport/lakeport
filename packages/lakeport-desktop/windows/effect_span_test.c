/* Execute the production enqueue/drain path, including non-HTTP binary spans. */
#include "effects_win.c"
#include <assert.h>
static LpwAsyncManager async_manager;
int main(void) {
    size_t lengths[]={0,63999,64000,64001,65535,65536,65537,131072};
    for(size_t i=0;i<sizeof lengths/sizeof lengths[0];i++) {
        size_t n=lengths[i]; char *p=(char *)malloc(n+1); assert(p);
        memset(p,'x',n);p[n]=0;if(n>3){p[1]=0;p[n-2]=(char)0xc3;p[n-1]=(char)0xa9;}
        assert(lpw_async_enqueue(&async_manager, 18,42,0,p,n,false));
        LpwAsyncEvent *e=lpw_async_drain(&async_manager);assert(e && !e->next);
        assert(e->payload_len==n && memcmp(e->payload,p,n)==0);
        LpByteBuf encoded={0};assert(lp_codec_encode_effect_resp(e->tag,e->req_id,e->code,e->payload,e->payload_len,&encoded));
        lp_buf_free(&encoded);lpw_async_free_events(e);free(p);
    }
    assert(!lpw_async_enqueue(&async_manager, 18,42,0,"\xff",1,false));
    assert(!lpw_async_enqueue(&async_manager, 18,42,0,NULL,1,false));
    char *huge=(char *)malloc(LP_DATA_MAX_BYTES+1);assert(huge);memset(huge,'x',LP_DATA_MAX_BYTES+1);
    assert(!lpw_async_enqueue(&async_manager, 18,42,0,huge,LP_DATA_MAX_BYTES+1,false));free(huge);
    assert(!lpw_async_drain(&async_manager));
    puts("PASS production effect spans: old 64KiB boundaries, NUL, Unicode, invalid UTF8 and actual codec refusal");
}
