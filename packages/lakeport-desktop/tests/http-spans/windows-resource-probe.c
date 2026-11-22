#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include "../../windows/effects_win.c"
static LpwAsyncManager async_manager;

static unsigned acks,quota_errors,duplicate_errors,successes;static bool stream_mode;
static void event(uint64_t tag,uint64_t id,uint64_t code,const char *data,size_t n) {
 if(tag==14){acks++;return;}
 if(tag==13){assert(id==7 && code==0 && n==22 && !memcmp(data,"http_concurrency_limit",22));quota_errors++;return;}
 assert(tag==11);LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,data,n,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==n && !memcmp(p->blob,data,n));
 char *h=NULL,*b=NULL;size_t hn=0,bn=0;assert(lp_wire_unpack_pair_n(data,n,&h,&hn,&b,&bn));
 if(code==0){if(bn==22 && !memcmp(b,"http_concurrency_limit",22))quota_errors++;else {assert(bn==17 && !memcmp(b,"duplicate_http_id",17));duplicate_errors++;}}
 else {assert(code==200 && bn==2 && !memcmp(b,"ok",2));successes++;}
 free(h);free(b);lp_data_payload_free(&decoded);lp_buf_free(&wire);
}

static void drain(void){LpwAsyncEvent *e=lpw_async_drain(&async_manager);for(LpwAsyncEvent *p=e;p;p=p->next)event(p->tag,p->req_id,p->code,p->payload,p->payload_len);lpw_async_free_events(e);}
static bool start(uint64_t id,const char *url){char target[2048];int count=snprintf(target,sizeof(target),"%s?id=%llu",url,(unsigned long long)id);assert(count>0 && (size_t)count<sizeof(target));char *x=lp_wire_pack_pair("GET",target),*y=lp_wire_pack_pair("","");assert(x&&y);LpEffectReq r={stream_mode?13u:12u,id,x,y,strlen(x),strlen(y),true};bool ok=lpw_http_async_execute_request(&async_manager, ".",&r);free(x);free(y);return ok;}
static bool cancel(uint64_t target){char text[32];snprintf(text,sizeof(text),"%llu",(unsigned long long)target);LpEffectReq r={14,10000+target,text,"",strlen(text),0,true};return lpw_http_async_execute_request(&async_manager, ".",&r);}
static bool malformed_duplicate(const char *url,bool bad_wire){LpWireHeader h={"Bad Name","fixture"};char *headers=lp_wire_encode_headers(&h,1),*a=lp_wire_pack_pair("GET",url),*b=lp_wire_pack_pair(headers,"");assert(a&&b&&headers);LpEffectReq r={12,1,a,b,strlen(a),strlen(b),true};if(bad_wire){r.arg1="broken";r.arg1_len=6;}bool ok=lpw_http_async_execute_request(&async_manager, ".",&r);free(headers);free(a);free(b);return ok;}

int main(int argc,char **argv){
 assert(argc==3);
 if(!strcmp(argv[2],"history-active")){
  assert(start(5000,argv[1]));puts("started1");fflush(stdout);char go[16];assert(fgets(go,sizeof(go),stdin));
  for(uint64_t i=0;i<256;i++){assert(cancel(i));drain();}assert(acks==256);
  assert(!cancel(5000));drain();assert(acks==256 && async_manager.g_http_admission_closed);
  bool done=false;ULONGLONG until=GetTickCount64()+3000;
  while(!done && GetTickCount64()<until){AcquireSRWLockExclusive(&async_manager.g_async_lock);done=!async_manager.g_http_jobs || async_manager.g_http_jobs->done;ReleaseSRWLockExclusive(&async_manager.g_async_lock);Sleep(1);}assert(done);
  assert(!start(5000,argv[1]));lpw_async_shutdown(&async_manager);puts("history exhaustion physically cancelled active target/noACK PASS");return 0;
 }
 if(!strcmp(argv[2],"reap")){
  for(unsigned i=0;i<64;i++){
   assert(start(100+i,argv[1]));ULONGLONG until=GetTickCount64()+3000;
   while(successes<i+1 && GetTickCount64()<until){drain();Sleep(1);}assert(successes==i+1);
   AcquireSRWLockExclusive(&async_manager.g_async_lock);size_t retained=0;for(LpwHttpJob *j=async_manager.g_http_jobs;j;j=j->next)retained++;ReleaseSRWLockExclusive(&async_manager.g_async_lock);assert(retained<=2);
  }
  lpw_async_shutdown(&async_manager);puts("64 actual sequential responses/reaping PASS");return 0;
 }
 if(!strcmp(argv[2],"history")){
  for(uint64_t i=0;i<256;i++){assert(cancel(i));drain();}assert(acks==256 && async_manager.g_cancelled_cnt==256 && !async_manager.g_http_jobs);
  assert(cancel(0));drain();assert(acks==257 && async_manager.g_cancelled_cnt==256);
  assert(!cancel(256));drain();assert(acks==257 && async_manager.g_http_admission_closed);
  assert(!start(0,argv[1]) && !start(999,argv[1]) && !async_manager.g_http_jobs);
  lpw_async_shutdown(&async_manager);assert(cancel(0));drain();assert(async_manager.g_cancelled_cnt==1 && !async_manager.g_http_admission_closed);lpw_async_shutdown(&async_manager);puts("history failclosed/reset PASS");return 0;
 }
 for(uint64_t i=1;i<=4;i++)assert(start(i,argv[1]));puts("started4");fflush(stdout);char go[16];assert(fgets(go,sizeof(go),stdin));
 assert(start(5,argv[1]));drain();assert(quota_errors==1);stream_mode=true;assert(start(7,argv[1]));drain();assert(quota_errors==2);stream_mode=false;assert(!start(1,argv[1]));assert(!malformed_duplicate(argv[1],false));assert(!malformed_duplicate(argv[1],true));drain();assert(duplicate_errors==0);
 assert(cancel(1));ULONGLONG until=GetTickCount64()+3000;bool done=false;
 while(!done && GetTickCount64()<until){AcquireSRWLockExclusive(&async_manager.g_async_lock);for(LpwHttpJob *j=async_manager.g_http_jobs;j;j=j->next)if(j->req_id==1)done=j->done;ReleaseSRWLockExclusive(&async_manager.g_async_lock);Sleep(1);}assert(done);
 assert(start(6,argv[1]));until=GetTickCount64()+3000;while(!successes && GetTickCount64()<until){drain();Sleep(1);}assert(successes==1);
 for(uint64_t i=2;i<=4;i++)assert(cancel(i));drain();lpw_async_shutdown(&async_manager);assert(acks==4 && quota_errors==2 && duplicate_errors==0);puts("active4/quota/duplicate/physical-cancel/reuse PASS");return 0;
}
