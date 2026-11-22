/* Actual standalone Wasm/C acceptance and projection fixture; no JS wire decoder. */
#include "../../lakeport-host/native/web_host.h"
#include "../../lakeport-desktop/linux/tests/complete_element_fixture.h"
#include <assert.h>
#include <stdio.h>
static void emit(LpWebHost *host,unsigned kind,unsigned id){LpByteBuf b={0};assert(lp_web_host_project(host,kind,id,&b));fwrite(b.data,1,b.len,stdout);putchar('\n');lp_buf_free(&b);}
int main(void){
 LpWebHost *host=lp_web_host_new();assert(host);
 LpDataTerm *div=props(ct(3,0,nat(0)),none());
 uint32_t h[]={3,0,7,8,9,1,1,1,2,0,0,0,0,0,0,0,1,0},a[]={4000000000u},t[]={17},place[]={17,0,0,0};
 char text[]={'a',0,'b',(char)0xf0,(char)0x9f,(char)0x98,(char)0x80};LpSpanStr span={text,sizeof text};
 LpRawRecord records[]={ {.tag=LP_TAG_HEADER,.numbers=h,.num_count=18}, {.tag=LP_TAG_CREATE_ELEMENT,.numbers=a,.num_count=1,.payload=div}, {.tag=LP_TAG_CREATE_TEXT,.numbers=t,.num_count=1,.texts=&span,.text_count=1}, {.tag=LP_TAG_PLACE,.numbers=place,.num_count=4} };
 LpByteBuf frame={0};assert(lp_raw_encode(3,records,4,&frame));tf(div);char error[256];LpEpoch epoch={7,8,9};assert(lp_web_host_accept(host,frame.data,frame.len,NULL,0,false,epoch,0,error,sizeof error));
 emit(host,0,0);emit(host,1,17);emit(host,1,4000000000u);emit(host,2,0);emit(host,3,0);emit(host,4,0);
 lp_buf_free(&frame);lp_web_host_free(host);return 0;
}
