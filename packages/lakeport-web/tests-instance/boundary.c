/* Explicit test root only. Production packaging never uses this file. */
#include <assert.h>
#include <string.h>
#define LP_INTERNAL_SHIM
#define LP_ROOT_INIT initialize_Test
#include "lakeport.h"
static unsigned inits, creates;
static uint32_t hook_handle;
static unsigned hook_site;
void lp_test_set_hook(void (*fn)(uint32_t));
void lp_test_set_token(uint32_t handle,uint32_t token);
void lp_test_set_kind_override(int32_t kind);
void lp_test_fail_reserve_after(int32_t successful_allocations);
static void reenter(uint32_t site) { if(site==hook_site) lp_lifecycle(hook_handle); }
static int fail_create;
static int malformed_result;

lean_object *initialize_Test(uint8_t b) { (void)b; ++inits;return lean_io_result_mk_ok(lean_box(0)); }
lean_object *lakeport_create(lean_object *u) { (void)u;++creates;
if(fail_create==2) return lean_alloc_sarray(1,0,0);
if(fail_create) {lean_object *e=lean_alloc_ctor(0,1,0);lean_ctor_set(e,0,lean_box(0));return e;}
lean_object *r=lean_alloc_ctor(1,1,0);lean_ctor_set(r,0,lean_alloc_ctor(0,0,0));return r; }
lean_object *lakeport_step(lean_object *ctx,lean_object *req,uint32_t p,uint32_t h) {
 (void)p;(void)h; lean_dec(req);
 lean_object *r=lean_alloc_ctor(0,3,malformed_result==1?0:1);lean_ctor_set(r,0,ctx);
 lean_object *a=lean_alloc_sarray(1,malformed_result==2?1:56,malformed_result==2?1:56);
 if(malformed_result==2) lean_to_sarray(a)->m_size=56; else memset(lean_sarray_cptr(a),0x42,56);
 lean_ctor_set(r,1,a);lean_ctor_set(r,2,lean_alloc_sarray(1,0,0));
 if(malformed_result!=1) lean_ctor_set_uint8(r,3*sizeof(void *),2);
 return r;
}
int main(void) {
 uint32_t a=lp_open(),b=lp_open();assert(a&&b&&a!=b);
 assert(lp_reserve(a,90000,100000,100000)==0);assert(lp_reserve(b,100,56,0)==0);
 uintptr_t ptr=lp_in_buf(a);if(sizeof(void *)==8) assert(ptr>UINT32_MAX);assert(ptr && ptr!=(uintptr_t)lp_in_buf(b));
 memset((void *)ptr,0x33,90000);
 assert(lp_init(a)==0&&lp_init(b)==0&&inits==1&&creates==2);
 assert(lp_dispatch(a,90000,100000,100000)==1);uint32_t t=lp_call_token(a);
 assert(lp_public_len(a,t)==56&&lp_public_buf(a,t));
 assert(lp_public_len(b,t)==0);assert(lp_reserve(a,1,55,1)==LP_E_BAD_CAPS);
 assert(lp_in_buf(a)==ptr&&lp_public_len(a,t)==56);
 for(int32_t slot=0;slot<3;slot++) {
   lp_test_fail_reserve_after(slot);
   assert(lp_reserve(a,90000,100000,100000)==LP_E_ALLOCATION);
   assert(lp_in_buf(a)==ptr&&lp_public_len(a,t)==56&&lp_call_token(a)==t);
 }
 assert(lp_reserve(a,UINT32_MAX,100000,100000)==LP_E_BAD_CAPS);
 assert(lp_reserve(a,90000,UINT32_MAX,100000)==LP_E_BAD_CAPS);
 assert(lp_reserve(a,90000,100000,UINT32_MAX)==LP_E_BAD_CAPS);
 assert(lp_in_buf(a)==ptr&&lp_public_len(a,t)==56);
 assert(lp_dispatch(a,0,UINT32_MAX,0)==LP_E_BAD_CAPS);
 assert(lp_dispatch(a,0,56,UINT32_MAX)==LP_E_BAD_CAPS);
 assert(lp_dispatch(a,90001,56,0)==LP_E_BAD_INPUT_LENGTH);assert(lp_public_len(a,t)==0);
 assert(lp_dispose(a)==0);assert(lp_release(a)==0);assert(lp_init(a)==LP_E_INVALID_HANDLE);
 assert(lp_dispatch(b,0,56,0)==1);assert(lp_dispose(b)==0);assert(lp_release(b)==0);
 uint32_t next_h=lp_open(); assert(next_h>b); assert(lp_release(next_h)==0);
 uint32_t unused=lp_open(); assert(lp_release(unused)==0);
 assert(lp_init(unused)==LP_E_INVALID_HANDLE);
 fail_create=1; uint32_t f=lp_open();assert(lp_init(f)==LP_E_CONTEXT_MOUNT);
 fail_create=0;assert(lp_init(f)==LP_E_CONTEXT_MOUNT);assert(lp_release(f)==0);
 for(unsigned site=2;site<=7;site++) {
   uint32_t h=lp_open();assert(lp_reserve(h,100,100,100)==0);
   hook_handle=h;hook_site=site;
   if(site==2) {lp_test_set_hook(reenter);assert(lp_init(h)==LP_E_RETIRED);}
   else {assert(lp_init(h)==0);lp_test_set_hook(reenter);
     if(site==7) assert(lp_dispose(h)==LP_E_RETIRED);
     else assert(lp_dispatch(h,0,100,100)==LP_E_RETIRED);
   }
   lp_test_set_hook(0);assert(lp_lifecycle(h)==LP_RETIRED);
   assert(lp_public_len(h,lp_call_token(h))==0);assert(lp_release(h)==0);
 }
 uint32_t h=lp_open();assert(lp_reserve(h,100,100,100)==0);assert(lp_init(h)==0);
 lp_test_set_token(h,UINT32_MAX);assert(lp_dispatch(h,0,100,100)==LP_E_TOKEN_EXHAUSTED);
 assert(lp_dispatch(h,0,100,100)==LP_E_RETIRED);assert(lp_release(h)==0);
 h=lp_open();assert(lp_reserve(h,100,100,100)==0);assert(lp_init(h)==0);
 lp_test_set_kind_override(0);assert(lp_dispatch(h,0,100,100)==LP_E_CONTRACT);
 assert(lp_release(h)==0);
 for(malformed_result=1;malformed_result<=2;malformed_result++) {
   h=lp_open();assert(lp_reserve(h,100,100,100)==0);assert(lp_init(h)==0);
   assert(lp_dispatch(h,0,100,100)==LP_E_CONTRACT);assert(lp_release(h)==0);
 }
 fail_create=2;h=lp_open();assert(lp_init(h)==LP_E_CONTRACT);assert(lp_release(h)==0);
 return 0;
}
