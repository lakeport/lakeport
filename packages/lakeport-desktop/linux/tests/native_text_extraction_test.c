
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#include "../text_pango_native.h"
#include "../../../lakeport-host/native/native_style_engine.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#ifndef LP_TEXT_BASELINE
static int refs,calls,refuse;
static bool retain(void *p){(void)p;refs++;return true;}
static void release(void *p){(void)p;refs--;}
static LpNativeStatus metrics(void *p,const LpNativeFontRequest *r,LpNativeFontMetrics *m,LpNativeError *e){
 (void)p;(void)e;assert(r->font_css_px>0);m->ascent_css_px=8;m->descent_css_px=2;return LP_NATIVE_READY;
}
static LpNativeStatus measure(void *p,const LpNativeTextRequest *r,LpNativeShapedText *m,LpNativeError *e){
 (void)p;(void)e;calls++;if(refuse)return LP_NATIVE_MEASUREMENT_FAILED;
 assert(r->text.length==3 && memcmp(r->text.data,"abc",3)==0);
 *m=(LpNativeShapedText){15,10,15,1};return LP_NATIVE_READY;
}
#endif
int main(int argc,char **argv){
 LpComputedStyle s;lp_computed_style_init(&s);
 LpTextMeasurer *tm=test_pango_create(1,1);assert(tm);
 const char *texts[]={"Hello world","Unfreeze input ✓ 猫","one two three four five","a\nb\nc",""};
 for(size_t i=0;i<5;i++)for(int j=0;j<3;j++){
  LpTextMetrics m;lp_measurer_measure(tm,texts[i],&s,j==0?INFINITY:(j==1?32:127.5f),0,&m);
  printf("%zu %d %.9g %.9g %d %.9g %.9g %.9g\n",i,j,m.width,m.height,m.lines,m.half_leading,m.last_line_width,lp_measurer_min_content_width(tm,texts[i],&s));
 }
 if(argc>1 && strcmp(argv[1],"baseline")==0){lp_measurer_destroy(tm);lp_computed_style_free(&s);lp_native_text_shutdown();return 0;}
#ifndef LP_TEXT_BASELINE
 /* Dropping the caller's Pango reference cannot invalidate a retained engine
  * measurement context. Use the real Pango provider after that release. */
 LpNativeHostCallbacks pango=lp_measurer_pango_callbacks(tm);
 LpTextMeasurer *retained=lp_measurer_create_callbacks(&pango,1);assert(retained);
 lp_measurer_destroy(tm);
 LpTextMetrics retained_result={0};LpNativeError retained_error;
 assert(lp_measurer_measure_span(retained,(LpElementString){(const unsigned char *)"retained Pango",14},&s,INFINITY,0,&retained_result,&retained_error)==LP_NATIVE_READY);
 assert(retained_result.width>0);
 lp_measurer_destroy_callbacks(retained);
 LpNativeHostCallbacks cb={.retain_context=retain,.release_context=release,.font_metrics=metrics,.measure_text=measure};
 tm=lp_measurer_create_callbacks(&cb,1);assert(tm && refs==1);
 LpTextMetrics out={.width=123};LpNativeError err;
 refuse=1;assert(lp_measurer_measure_span(tm,(LpElementString){(const unsigned char *)"abc",3},&s,INFINITY,0,&out,&err)==LP_NATIVE_MEASUREMENT_FAILED);assert(out.width==123);
 refuse=0;assert(lp_measurer_measure_span(tm,(LpElementString){(const unsigned char *)"abc",3},&s,INFINITY,0,&out,&err)==LP_NATIVE_READY);assert(out.width==15);
 int before=calls;assert(lp_measurer_measure_span(tm,(LpElementString){(const unsigned char *)"a\0b",3},&s,INFINITY,0,&out,&err)==LP_NATIVE_UNSUPPORTED_NUL);assert(calls==before && out.width==15);
 lp_measurer_destroy_callbacks(tm);assert(refs==0);
#else
 lp_measurer_destroy(tm);
#endif
 lp_computed_style_free(&s);lp_native_text_shutdown();return 0;
}
