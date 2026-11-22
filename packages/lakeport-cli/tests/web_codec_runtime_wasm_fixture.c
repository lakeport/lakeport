#undef __EMSCRIPTEN__
#define main codec_native_main
#include "web_codec_runtime_test.c"
#undef main
void lean_dec_ref_cold(lean_object *o){(void)o;abort();}
int main(void){return codec_native_main();}
