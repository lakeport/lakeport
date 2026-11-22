#define _POSIX_C_SOURCE 200809L
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <assert.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "effects_win.h"
#include "effects_win.c"
#else
#include <gtk/gtk.h>
#include "lp2_wire_native.h"
typedef struct HostApp {struct NativeWsManager *ws;} HostApp;
static unsigned replies;
static bool host_send_effect_resp(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *s,size_t n){
 (void)app;assert(tag==10 && (id==1 || id==4) && code==1006 && n==8 && !memcmp(s,"not_open",8));replies++;return true;
}
static void host_process_queued_work(HostApp *app,bool now){(void)app;(void)now;}
static void host_relayout_and_redraw(HostApp *app){(void)app;}
#include "native_ws.h"
#endif
int main(void){
#ifdef _WIN32
 LpwWs *app=lpw_ws_create(NULL);assert(app);
#define EXEC(r) lpw_ws_execute_request(app,(r))
#define NO_IO() assert(!app->connections && !app->first)
 LpEffectReq unknown={.op_tag=9,.req_id=1,.arg1="ws://127.0.0.1/",.arg1_len=15,.arg_lengths_known=false};
 assert(!lpw_ws_execute_request(app,&unknown));NO_IO();
#else
 HostApp storage;memset(&storage,0,sizeof(storage));HostApp *app=&storage;
#define EXEC(r) native_ws_execute(app,(r))
#define NO_IO() assert(!app->ws)
#endif
 LpEffectReq r;memset(&r,0,sizeof(r));r.op_tag=9;r.req_id=1;
 assert(!EXEC(NULL));NO_IO();assert(!EXEC(&r));NO_IO();
 r.arg_lengths_known=true;r.arg1_len=1;assert(!EXEC(&r));NO_IO();
 r.arg1="1";r.arg1_len=SIZE_MAX;assert(!EXEC(&r));NO_IO();
 const char nulid[]={'1',0,'2'};r.op_tag=10;r.arg1=(char *)(uintptr_t)nulid;r.arg1_len=sizeof(nulid);assert(!EXEC(&r));NO_IO();
 r.arg1="18446744073709551616";r.arg1_len=20;assert(!EXEC(&r));NO_IO();
 r.arg1="+1";r.arg1_len=2;assert(!EXEC(&r));NO_IO();
 r.arg1="";r.arg1_len=0;assert(!EXEC(&r));NO_IO();
 r.op_tag=999;assert(!EXEC(&r));NO_IO();
 const char id1[]={'1'};r.op_tag=15;r.arg1=(char *)(uintptr_t)id1;r.arg1_len=1;assert(EXEC(&r));
 const char id4[]={'4'};r.arg1=(char *)(uintptr_t)id4;assert(EXEC(&r));
 r.arg_lengths_known=false;assert(!EXEC(&r));
#ifdef _WIN32
 assert(!app->connections);unsigned count=0;LpwWsEvent *e=lpw_ws_drain(app);
 while(e){LpwWsEvent *next=e->next;assert(e->tag==10 && (e->id==1 || e->id==4) && e->code==1006 && e->text_len==8 && !memcmp(e->text,"not_open",8));count++;free(e->text);free(e);e=next;}
 assert(count==2);lpw_ws_destroy(app);
#else
 assert(replies==2 && !app->ws->connections);native_ws_cleanup(app);
#endif
 puts("span admission PASS unknown/null/overflow/NUL/invalid-id rejected without IO; explicit empty/nonterminated-id spans distinct");return 0;
}
