#include "effects_win.c"
#include <assert.h>
int main(int argc,char **argv){
 size_t max=lpw_response_budget(1,UINT64_MAX,200);char *p=malloc(LP_DATA_MAX_BYTES+1);assert(p);memset(p,'x',LP_DATA_MAX_BYTES+1);
 assert(lpw_response_admit(1,UINT64_MAX,200,p,max));assert(!lpw_response_admit(1,UINT64_MAX,200,p,max+1));
 SBuf b={0};assert(sb_put(&b,"abc",3));char *old=b.data;assert(!sb_put(&b,"",SIZE_MAX));assert(b.data==old && b.len==3 && !memcmp(b.data,"abc",3));free(b.data);
 size_t lengths[]={100001,131072,max,max+1};
 for(size_t i=0;i<4;i++){
 size_t n=lengths[i];p[1]=0;memcpy(p+n-4,"\xf0\x9f\x98\x80",4);
 assert(lpw_write_file("budget-body.tmp",(uint8_t *)p,n));
 char path[MAX_PATH],url[MAX_PATH+10];GetFullPathNameA("budget-body.tmp",MAX_PATH,path,NULL);snprintf(url,sizeof url,"file:///%s",path);
 LpEffectReq r={1,UINT64_MAX,url,"",strlen(url),0,true};uint64_t status;char *body=NULL;size_t got=0;
 assert(lpw_http_execute_request(".",&r,&status,&body,&got));
 if(n<=max)assert(status==200 && got==n && !memcmp(p,body,n));else assert(status==0 && strstr(body,"response_body_limit"));free(body);memset(p,'x',LP_DATA_MAX_BYTES+1);
 }
 DeleteFileA("budget-body.tmp");
 LpwAsyncManager manager={0};
 assert(lpw_async_enqueue(&manager,11,99,200,p,131072,false));
 LpwAsyncEvent *event=lpw_async_drain(&manager);assert(event && event->payload_len==131072 && !memcmp(event->payload,p,131072));lpw_async_free_events(event);
 assert(!lpw_async_enqueue(&manager,11,100,200,p,262145,false));
 assert(lpw_async_faulted(&manager));assert(!lpw_async_drain(&manager));

 if(argc==2){LpEffectReq r={1,42,argv[1],"",strlen(argv[1]),0,true};uint64_t status;char *body;size_t n;assert(lpw_http_execute_request(".",&r,&status,&body,&n));assert(status==200 && n==131072 && body[1]==0 && !memcmp(body+n-4,"\xf0\x9f\x98\x80",4));free(body);}
 free(p);puts("PASS transport codec exact/over, file spans, allocation ownership, WinHTTP large body");return 0;
}
