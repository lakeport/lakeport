/* Actual production callbacks over canonical C frames. Only dispatch and
 * observation/encode failure seams are synthetic; no Lean/application claim. */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <assert.h>
#include <gtk/gtk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../lp2_wire_native.h"
struct HostApp;
static bool test_input_capture(struct HostApp *,uint32_t,const uint8_t *,size_t);
static unsigned dispatches;
static int response;
static bool fail_duplicate,fail_encode,input_multiline,input_enabled=true;
static const char *expected;
static char *test_strdup(const char *text){return fail_duplicate?NULL:strdup(text);}
static bool test_observe(LpViewMirror *mirror,uint32_t id,uint32_t generation,const uint8_t *bytes,size_t length,char *error,size_t capacity) {
 if(fail_duplicate){snprintf(error,capacity,"injected observation allocation failure");return false;}
 return lp_mirror_observe_input(mirror,id,generation,bytes,length,error,capacity);
}
static bool test_encode(LpEpoch epoch,uint32_t seq,uint32_t generation,uint32_t id,uint32_t kind,uint32_t comp,uint32_t origin,const char *text,size_t length,LpByteBuf *out) {
 return !fail_encode&&lp_req2_encode_capture(epoch,seq,generation,id,kind,comp,origin,text,length,out);
}
#define strdup test_strdup
#define lp_req2_encode_capture test_encode
#define lp_mirror_observe_input test_observe
#define LAKEPORT_TEST_INPUT_CAPTURE_HOOK test_input_capture
#include "../lakeport_linux_host.c"
#undef strdup
#undef lp_req2_encode_capture
#undef lp_mirror_observe_input
#include "complete_element_fixture.h"
static LpNativeStatus test_font(void *context,const LpNativeFontRequest *request,LpNativeFontMetrics *out,LpNativeError *error) {
 (void)context;(void)request;(void)error;*out=(LpNativeFontMetrics){10,2, 0};return LP_NATIVE_READY;
}
static LpNativeStatus test_shape(void *context,const LpNativeTextRequest *request,LpNativeShapedText *out,LpNativeError *error) {
 (void)context;(void)error;float width=fminf((float)request->text.length*8,request->max_width_css_px);
 *out=(LpNativeShapedText){width,16,width,1};return LP_NATIVE_READY;
}
static void patch(HostApp *app,LpOpKind kind,const char *value) {
 LpReplyOp operation={.kind=LP_OP_REMOVE,.id=7};LpElementValue *props_value=NULL,*policy=NULL;
 if(kind!=LP_OP_REMOVE) {
  LpDataTerm *term=props(ct(3,2,R(s(value),unit(),none(),s(""),nat(input_multiline?1:0))),none());
  LpDataTerm *enabled=term->a->b->b->a;enabled->tag=input_enabled?LP_TERM_BOOL_TRUE:LP_TERM_BOOL_FALSE;
  LpElementDecodeContext context={0};assert(lp_element_props_decode(&context,term,&props_value));tf(term);
  term=ct(5,1,s(value));assert(lp_element_policy_decode(&context,term,&policy));tf(term);
  operation.kind=kind==LP_OP_CREATE_ELEMENT?LP_OP_CREATE_ELEMENT:LP_OP_SET_ELEMENT;
  operation.element=props_value;operation.value_write=policy;
 }
 char error[128];assert(lp_mirror_apply_op(&app->mirror,&operation,error,sizeof error));
 lp_element_value_free(props_value);lp_element_value_free(policy);host_layout(app);assert(!app->terminal);
}
static bool test_input_capture(HostApp *app,uint32_t id,const uint8_t *bytes,size_t length) {
 assert(id==7);dispatches++;
 const LpMirrorNode *node=lp_mirror_get(&app->mirror,id);assert(node&&expected&&!strcmp(node->value,expected));
 LpByteBuf wanted={0};assert(lp_req2_encode_capture(app->epoch,app->next_seq,app->generation,id,LP_CAPTURE_INPUT,0,0,expected,strlen(expected),&wanted));
 assert(wanted.len==length&&!memcmp(wanted.data,bytes,length));lp_buf_free(&wanted);
 if(response==1)patch(app,LP_OP_SET_ELEMENT,"corrected");
 else if(response==2)patch(app,LP_OP_REMOVE,NULL);
 else if(response==3){app->generation++;lp_mirror_reset(&app->mirror);app->mirror.generation=app->generation;patch(app,LP_OP_CREATE_ELEMENT,"snapshot");}
 else host_layout(app);
 return response!=4;
}
uint32_t lp_open(void) { return 1; }
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t held) { (void)h;(void)i;(void)p;(void)held;return 0; }
int32_t lp_release(uint32_t h) { (void)h;return 0; }
/* Stubs for LP2 symbols referenced by unused session helpers in lakeport_linux_host.c */
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t  lp_init(uint32_t handle) { (void)handle; return LP_OK; }
int32_t  lp_dispose(uint32_t handle) { (void)handle; return LP_OK; }
uint32_t lp_lifecycle(uint32_t handle) { (void)handle; return LP_UNINIT; }
uint32_t lp_in_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_public_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_held_cap(uint32_t handle) { (void)handle; return 65536u; }
uintptr_t lp_in_buf(uint32_t handle) { (void)handle; return 0u; }
int32_t  lp_dispatch(uint32_t handle, uint32_t a, uint32_t b, uint32_t c) { (void)handle; (void)a; (void)b; (void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t handle) { (void)handle; return 0u; }
uintptr_t lp_public_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_public_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uintptr_t lp_held_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_held_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
int32_t lp_output_status(uint32_t handle, uint32_t t) { (void)handle; (void)t; return LP_E_CONTRACT; }
uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

static const char *value(HostApp *a){return lp_mirror_get(&a->mirror,7)->value;}
static void key(HostApp *a,guint k,const char *next){expected=next;assert(on_gtk_key_pressed(NULL,k,0,0,a));assert(!strcmp(value(a),next));}
int main(int argc,char **argv){
 assert(argc==2);
 HostApp a={0};a.cfg.headless=true;a.cfg.anim_time_ms=-1;a.vp=lp_viewport_make(320,240,1,1,false);
 lp_mirror_init(&a.mirror);a.inter=(LpInteractionState){-1,-1,7,-1,-1,NULL,0,0};
 LpNativeHostCallbacks callbacks={.font_metrics=test_font,.measure_text=test_shape};LpNativeError error={0};
 assert(lp_native_engine_create(&callbacks,&a.engine,&error)==LP_NATIVE_READY);
 size_t style_length=0;uint8_t *style=read_entire_file(argv[1],&style_length);assert(style);
 assert(lp_native_stylesheet_parse(style,style_length,&a.styles,&error)==LP_NATIVE_READY);free(style);patch(&a,LP_OP_CREATE_ELEMENT,"http://192.0.2.9:8787");
 char buf[256];strcpy(buf,value(&a));
 while(*buf){buf[strlen(buf)-1]=0;key(&a,GDK_KEY_BackSpace,buf);}
 const char *url="http://127.0.0.1:18789";buf[0]=0;
 for(size_t i=0;url[i];i++){size_t n=strlen(buf);buf[n]=url[i];buf[n+1]=0;key(&a,gdk_unicode_to_keyval((gunichar)url[i]),buf);}
 assert(!strcmp(value(&a),url));
 patch(&a,LP_OP_SET_ELEMENT,"");key(&a,gdk_unicode_to_keyval(0x00e9),"é");key(&a,gdk_unicode_to_keyval(0x1f642),"é🙂");key(&a,GDK_KEY_BackSpace,"é");key(&a,GDK_KEY_BackSpace,"");
 input_multiline=true;lp_mirror_reset(&a.mirror);patch(&a,LP_OP_CREATE_ELEMENT,"");key(&a,GDK_KEY_Return,"\n");
 expected="aliased";patch(&a,LP_OP_SET_ELEMENT,expected);assert(host_send_input(&a,7,value(&a)));assert(!strcmp(value(&a),expected));
 response=1;expected="uncorrected";assert(host_send_input(&a,7,expected));assert(!strcmp(value(&a),"corrected"));
 response=2;expected="removed";assert(host_send_input(&a,7,expected));assert(!lp_mirror_get(&a.mirror,7));patch(&a,LP_OP_CREATE_ELEMENT,"");
 response=3;expected="replace";assert(host_send_input(&a,7,expected));assert(!strcmp(value(&a),"snapshot"));
 response=4;expected="local edit retained on refusal";assert(!host_send_input(&a,7,expected));assert(!strcmp(value(&a),expected));
 response=0;unsigned before=dispatches;fail_duplicate=true;assert(!host_send_input(&a,7,"no allocation"));fail_duplicate=false;assert(dispatches==before && !strcmp(value(&a),expected));
 fail_encode=true;assert(!host_send_input(&a,7,"no encode"));fail_encode=false;assert(dispatches==before && !strcmp(value(&a),expected));
 a.terminal=true;assert(!host_send_input(&a,7,"terminal"));assert(dispatches==before && !strcmp(value(&a),expected));a.terminal=false;
 input_enabled=false;patch(&a,LP_OP_SET_ELEMENT,expected);assert(!on_gtk_key_pressed(NULL,GDK_KEY_a,0,0,&a));assert(dispatches==before);
 {
  HOST_READ(&a);uint32_t generation=a.generation;a.generation++;
  assert(!host_send_input(&a,7,"stale generation"));a.generation=generation;
  a.epoch.reload++;assert(!host_send_input(&a,7,"stale epoch"));a.epoch.reload--;
 }
 assert(dispatches==before);
 lp_mirror_free(&a.mirror);lp_native_frame_release(a.frame);lp_native_stylesheet_release(a.styles);lp_native_engine_release(a.engine);free(a.input_scrolls);printf("PASS GTK callback endpoint replacement, Unicode/backspace/newline, aliasing, reply correction/removal/snapshot, refusal, allocation/encode failure, terminal and disabled input (%u captures)\n",dispatches);
}
