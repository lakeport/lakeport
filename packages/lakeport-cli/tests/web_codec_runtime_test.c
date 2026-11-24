#define LP_WEB_HOST 1
#define LP_ROOT_INIT initialize_Test
#include "../../lakeport-web/host/lakeport_runtime.c"
#include <assert.h>
#include <stdio.h>
static Instance *lookup(uint32_t id){for(Instance *s=registry;s;s=s->next)if(s->id==id)return s;return NULL;}
int main(void){
 uint32_t a=lp_open(),b=lp_open();assert(a&&b&&a!=b);assert(!lp_codec_raw(999999));
 assert(lp_reserve(a,2048,56,0)==0&&lp_reserve(b,2048,56,0)==0);
 uint32_t code=lp_codec_code(a,LP_CODE_NAT,0,0,0,0);lookup(a)->input_buf[0]=42;
 uint32_t term=lp_codec_term(a,LP_TERM_NAT,0,0,0,1,0,0);assert(code&&term);
 uint32_t n=lp_codec_data(a,code,term,0,0);assert(n&&lp_codec_ptr(a,n));
 assert(!lp_codec_data(a,9999,term,0,0)&&lp_codec_ptr(a,n));assert(!lp_codec_ptr(b,n));
 assert(!lp_codec_term(a,LP_TERM_BYTES,0,0,2047,2,0,0));assert(!lp_codec_term(a,LP_TERM_BYTES,0,0,UINT32_MAX,1,0,0));
 uint32_t len=lp_codec_len(a,n);memcpy(lookup(a)->input_buf,(void *)lp_codec_ptr(a,n),len);
 uint32_t d=lp_codec_decode(a,1,len);assert(d&&lp_codec_get(a,d,0,0)==5);
 uint32_t t=lp_codec_get(a,d,3,0);assert(t&&lp_codec_get(a,t,1,0)==LP_TERM_NAT);
 assert(lp_reserve(a,4096,56,0)==0);memset(lookup(a)->input_buf,255,4096);
 uint32_t span=lp_codec_span(a,t,0,0);assert(span&&lp_codec_len(a,span)==1&&*(uint8_t *)lp_codec_ptr(a,span)==42);assert(!lp_codec_ptr(a,n));
 assert(!lp_codec_decode(a,1,4096)&&lp_codec_ptr(a,span));
 assert(lp_codec_frame(a,3)&&lp_codec_record(a,0x2404,term)&&lp_codec_number(a,UINT32_MAX));
 lookup(a)->input_buf[0]='x';lookup(a)->input_buf[1]=0;assert(lp_codec_text(a,0,2));
 n=lp_codec_raw(a);assert(n);len=lp_codec_len(a,n);memcpy(lookup(a)->input_buf,(void *)lp_codec_ptr(a,n),len);d=lp_codec_decode(a,0,len);assert(d);
 uint32_t r=lp_codec_get(a,d,2,0);assert(lp_codec_get(a,r,5,0)==UINT32_MAX);assert(lp_codec_get(a,r,4,0));assert(lp_codec_span(a,r,0,0));
 assert(lp_codec_reset(a));assert(!lp_codec_get(a,t,0,0)&&!lp_codec_ptr(a,n));assert(lp_codec_code(a,0,0,0,0,0)>t);
 assert(lp_reserve(b,32u*1024u*1024u,56,0)==0);
 memset(lookup(b)->input_buf,1,64);uint32_t named=lp_codec_code(b,LP_CODE_NAMED,0,0,0,64);assert(named);uint32_t sn=lp_codec_span(b,named,0,0);assert(sn&&lp_codec_len(b,sn)==64);
 memset(lookup(b)->input_buf,0,102);lookup(b)->input_buf[96]=17;assert(!lp_codec_handle(b,named,0,102));lookup(b)->input_buf[96]=0;uint32_t hv=lp_codec_handle(b,named,0,102);assert(hv);
 uint32_t leaf=lp_codec_term(b,LP_TERM_UNIT,0,0,0,0,0,0);assert(leaf);assert(!lp_codec_term(b,LP_TERM_PAIR,leaf,leaf,0,0,0,0));
 for(unsigned i=1;i<512;i++){leaf=lp_codec_term(b,LP_TERM_SOME,leaf,0,0,0,0,0);assert(leaf);}assert(!lp_codec_term(b,LP_TERM_SOME,leaf,0,0,0,0,0));
 memset(lookup(b)->input_buf,1,17);uint32_t wide=lp_codec_term(b,LP_TERM_NAT,0,0,0,17,0,0);uint32_t nc=lp_codec_code(b,LP_CODE_NAT,0,0,0,0);assert(wide&&nc&&!lp_codec_data(b,nc,wide,0,0));
 uint32_t narrow=lp_codec_term(b,LP_TERM_NAT,0,0,0,16,0,0);uint32_t good=lp_codec_data(b,nc,narrow,0,0);assert(good);sn=good;
 uint32_t unit=lp_codec_code(b,LP_CODE_UNIT,0,0,0,0);assert(unit);assert(!lp_codec_data(b,unit,leaf,0,0));assert(lp_codec_ptr(b,sn));
 lookup(b)->lifecycle=LP_READY;lookup(b)->context=lean_box(0);assert(lp_dispose(b)==0);assert(!lookup(b)->codec&&!lp_codec_get(b,named,0,0));
 assert(lp_release(a)==0&&lp_release(b)==0);assert(!lp_codec_get(a,d,0,0));puts("actual codec runtime exports PASS");return 0;
}
