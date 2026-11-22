#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <assert.h>
struct Slot {void *pointer;size_t bytes;};
static struct Slot slots[4096];
static bool tracking;
static size_t live,peak,calls,allocator_total,attempts,fail_at;
static void record(void *p,size_t n){if(!tracking||!p)return;for(size_t i=0;i<4096;i++)if(!slots[i].pointer){slots[i]=(struct Slot){p,n};live+=n;if(live>peak)peak=live;calls++;allocator_total+=n;return;}abort();}
static void forget(void *p){if(!p)return;for(size_t i=0;i<4096;i++)if(slots[i].pointer==p){live-=slots[i].bytes;slots[i]=(struct Slot){0};return;}}
static void *tracked_malloc(size_t n){if(tracking&&++attempts==fail_at)return NULL;void *p=malloc(n);record(p,n);return p;}
static void tracked_free(void *p){forget(p);free(p);}
static void *tracked_realloc(void *p,size_t n){size_t index=4096;for(size_t i=0;i<4096;i++)if(slots[i].pointer==p&&p){index=i;break;}void *q=realloc(p,n);if(q){if(index<4096){live-=slots[index].bytes;slots[index]=(struct Slot){0};}record(q,n);}return q;}
#define malloc tracked_malloc
#define realloc tracked_realloc
#define free tracked_free
#include "../../linux/lp_native_pure.c"
#include "../../linux/native_http_request_codec.h"
#undef malloc
#undef realloc
#undef free
#include "../../linux/native_http_framing.h"

static size_t comparisons;
static void compare(const char *bytes,size_t length){
 char *input=(char *)malloc(length+1u);assert(input);memcpy(input,bytes,length);input[length]=0;
 LpWireHeader *old=NULL,*now=(LpWireHeader *)(uintptr_t)1;size_t old_count=0,count=999;
 bool accepted=lp_wire_decode_headers(input,&old,&old_count);
 LpHttpHeaderDecodeResult result=lp_http_request_decode_headers(input,length,&now,&count);
 if(accepted){size_t logical=0;for(size_t i=0;i<old_count;i++)logical+=strlen(old[i].key)+strlen(old[i].val)+4u;
  if(old_count<=128 && logical<=32768 && length<=65536){assert(result==LP_HTTP_HEADERS_OK && count==old_count);for(size_t i=0;i<count;i++){assert(!strcmp(old[i].key,now[i].key));assert(!strcmp(old[i].val,now[i].val));}}
  else assert(result==LP_HTTP_HEADERS_LIMIT && !now && !count);
 }else assert(result!=LP_HTTP_HEADERS_OK && !now && !count);
 lp_wire_free_headers(old,old_count);lp_wire_free_headers(now,count);free(input);assert(live==0);comparisons++;
}
static uint32_t random_state=0x9e3779b9u;
static uint32_t random_word(void){random_state^=random_state<<13;random_state^=random_state>>17;random_state^=random_state<<5;return random_state;}
int main(void){
 const char *goldens[]={"","|","||","X|a|","X|\\p|","X|\\\\|","X|\\q|","X|\\","X|a|Y|b|","\200|\377|","|x|"};
 for(size_t i=0;i<sizeof(goldens)/sizeof(*goldens);i++)compare(goldens[i],strlen(goldens[i]));
 for(unsigned a=1;a<256;a++){char one=(char)a;compare(&one,1);for(unsigned b=1;b<256;b++){char two[2]={(char)a,(char)b};compare(two,2);char field[5]={'X','|',(char)a,(char)b,'|'};compare(field,5);}}
 for(unsigned i=0;i<200000;i++){char bytes[256];size_t n=random_word()%sizeof(bytes);for(size_t j=0;j<n;j++){uint32_t word=random_word();bytes[j]=(word%4u==0)?'|':(word%4u==1)?'\\':(char)(1u+word%255u);}compare(bytes,n);}
 static char large[32129];memset(large,'x',32128);LpWireHeader source[129];for(size_t i=0;i<129;i++)source[i]=(LpWireHeader){"X",i==127?large:""};
 char *encoded=lp_wire_encode_headers(source,128);assert(encoded);compare(encoded,strlen(encoded));
 tracking=true;
 for(size_t failure=1;failure<=257;failure++){assert(!live);attempts=0;fail_at=failure;LpWireHeader *headers=(LpWireHeader *)(uintptr_t)1;size_t count=999;assert(lp_http_request_decode_headers(encoded,strlen(encoded),&headers,&count)==LP_HTTP_HEADERS_UNAVAILABLE);assert(!headers && !count && !live);}
 fail_at=0;attempts=0;peak=0;calls=0;allocator_total=0;LpWireHeader *headers=NULL;size_t count=0;assert(lp_http_request_decode_headers(encoded,strlen(encoded),&headers,&count)==LP_HTTP_HEADERS_OK);assert(count==128 && peak==32768u-256u+128u*sizeof(LpWireHeader));lp_wire_free_headers(headers,count);assert(!live);tracking=false;free(encoded);
 source[127].val="";encoded=lp_wire_encode_headers(source,129);assert(encoded);compare(encoded,strlen(encoded));free(encoded);
 char embedded[5]={'X','|',0,'a','|'};headers=(LpWireHeader *)(uintptr_t)1;count=999;assert(lp_http_request_decode_headers(embedded,sizeof(embedded),&headers,&count)==LP_HTTP_HEADERS_INVALID && !headers && !count);
 assert(lp_http_request_decode_headers(NULL,0,&headers,&count)==LP_HTTP_HEADERS_INVALID);
 assert(lp_http_request_decode_headers((const char *)(uintptr_t)1,65537,&headers,&count)==LP_HTTP_HEADERS_LIMIT && !headers && !count);
 printf("{\"referenceComparisons\":%zu,\"allocationFaults\":257,\"fixturePeakRequestedBytes\":%zu,\"afterFreeBytes\":%zu}\n",comparisons,peak,live);return 0;
}
