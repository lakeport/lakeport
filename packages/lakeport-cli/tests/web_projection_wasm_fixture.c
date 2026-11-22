/* Real runtime hooks with directly installed packet fixture, no Lean app execution.
 * A refcount path into Lean is a test failure, never a successful stub. */
#undef __EMSCRIPTEN__
#define main native_hook_test_main
#include "web_projection_runtime_test.c"
#undef main
void lean_dec_ref_cold(lean_object *o){(void)o;abort();}
uint32_t fixture_open(void){uint32_t h=lp_open();install(h);return h;}
void fixture_exhaust(uint32_t h){lookup(h)->json_nonce=UINT32_MAX;}
