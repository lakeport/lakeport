#include "../lp2_wire_native.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static size_t calls,fail_at=SIZE_MAX;
void *lp_span_test_malloc(size_t n){return ++calls==fail_at?NULL:malloc(n);}
void *lp_span_test_calloc(size_t n,size_t z){return ++calls==fail_at?NULL:calloc(n,z);}
void *lp_span_test_realloc(void *p,size_t n){return ++calls==fail_at?NULL:realloc(p,n);}
void lp_span_test_free(void *p){free(p);}
static void effect(size_t failure){
 LpByteBuf out={0};fail_at=SIZE_MAX;assert(lp_buf_push_u8(&out,42));size_t len=out.len;uint8_t *previous=out.data;
 char body[100000];memset(body,'x',sizeof(body));body[65001]=0;
 calls=0;fail_at=failure;bool ok=lp_codec_encode_effect_resp(16,9,0,body,sizeof(body),&out);
 if(!ok){assert(out.len==len&&out.data==previous&&out.data[0]==42);}else assert(out.len>sizeof(body));
 fail_at=SIZE_MAX;lp_buf_free(&out);
}
static void event(size_t failure){
 LpByteBuf out={0};fail_at=SIZE_MAX;assert(lp_buf_push_u8(&out,42));uint8_t *previous=out.data;
 LpElementEvent e={.kind=LP_EVENT_KEY_DOWN};char key[10000];memset(key,'x',sizeof(key));e.data.key.key=key;e.data.key.key_len=sizeof(key);e.data.key.code="KeyX";e.data.key.code_len=4;
 calls=0;fail_at=failure;bool ok=lp_req2_encode_element_capture((LpEpoch){1,2,3},4,5,6,&e,&out);
 if(!ok)assert(out.len==1&&out.data==previous&&out.data[0]==42);else assert(out.len>sizeof(key));
 fail_at=SIZE_MAX;lp_buf_free(&out);
}
int main(void){for(size_t i=1;i<24;i++){effect(i);event(i);}puts("PASS atomic event/effect output preserved at all injected allocation points");}
