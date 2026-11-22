#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
static LpwAsyncManager async_manager;
static unsigned acks,replies;
static void drain(void){LpwAsyncEvent *e=lpw_async_drain(&async_manager);for(LpwAsyncEvent *p=e;p;p=p->next){if(p->tag==14)acks++;else{assert(p->tag==11 && p->req_id==0 && p->code==200);replies++;}}lpw_async_free_events(e);}
int main(int argc,char **argv){assert(argc==2);bool refused=false;unsigned i;
 for(i=0;i<257;i++){char id[32];snprintf(id,sizeof(id),"%u",i);LpEffectReq c={14,10000+i,id,"",strlen(id),0,true};if(!lpw_http_async_execute_request(&async_manager, ".",&c)){refused=true;break;}drain();}
 char *a=lp_wire_pack_pair("POST",argv[1]),*b=lp_wire_pack_pair("","cancelled-write-fixture");assert(a&&b);LpEffectReq r={12,0,a,b,strlen(a),strlen(b),true};bool admitted=lpw_http_async_execute_request(&async_manager, ".",&r);free(a);free(b);
 ULONGLONG until=GetTickCount64()+3000;while(admitted && !replies && GetTickCount64()<until){drain();Sleep(1);}
 printf("{\"cancelACKs\":%u,\"cancelRefused\":%s,\"startAdmitted\":%s,\"responses\":%u}\n",acks,refused?"true":"false",admitted?"true":"false",replies);lpw_async_shutdown(&async_manager);return 0;}
