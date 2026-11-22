/* Synthetic boundary fixtures: exercise exact spans before any CSS callback.
 * These fixtures do not claim canonical decoder or frame-publication coverage. */
#include "../../../lakeport-host/native/native_style_engine.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
static int calls;
static LpNativeStatus metrics(void *p,const LpNativeFontRequest *r,LpNativeFontMetrics *m,LpNativeError *e){
 (void)p;(void)r;(void)m;(void)e;calls++;return LP_NATIVE_MEASUREMENT_FAILED;
}
static LpNativeStatus measure(void *p,const LpNativeTextRequest *r,LpNativeShapedText *m,LpNativeError *e){
 (void)p;(void)r;(void)m;(void)e;calls++;return LP_NATIVE_MEASUREMENT_FAILED;
}
int main(void){
 const uint8_t bytes[24]={'L','P','C','S',1};
 LpNativeStylesheet *sheet=NULL;LpNativeEngine *engine=NULL;LpNativeError error;
 assert(lp_native_stylesheet_parse(bytes,sizeof bytes,&sheet,&error)==LP_NATIVE_READY);
 LpNativeHostCallbacks callbacks={.font_metrics=metrics,.measure_text=measure};
 assert(lp_native_engine_create(&callbacks,&engine,&error)==LP_NATIVE_READY);
 char bad[]={'a',0,'b',0};LpMirrorNode node={.id=17};LpMirrorNode *buckets[]={&node};
 LpViewMirror mirror={.buckets=buckets,.bucket_cap=1,.count=1};
 LpNativeFrameRequest request={.mirror=&mirror,.stylesheet=sheet,
  .viewport=lp_viewport_make(640,480,1,1,false)};LpNativeFrame *frame=NULL;
 char **strings[]={&node.label,&node.value,&node.error};
 size_t *lengths[]={&node.label_len,&node.value_len,&node.error_len};
 const char *names[]={"label","value","error"};
 for(size_t i=0;i<3;i++){
  *strings[i]=bad;*lengths[i]=3;
  assert(lp_native_frame_build(engine,&request,&frame,NULL,&error)==LP_NATIVE_UNSUPPORTED_NUL);
  assert(frame==NULL&&error.node_id==17&&!strcmp(error.message,names[i])&&calls==0);
  *strings[i]=NULL;*lengths[i]=0;
 }
 /* Presentation is examined in its original length-bearing DTO, even when
  * a projected C string would hide the bytes after the first zero. */
 LpElementValue text={.kind=LP_ELEMENT_STRING,.as.span={.ptr=(unsigned char *)bad,.len=3}};
 LpElementValue none={.kind=LP_ELEMENT_NONE};
 LpElementValue tag={.kind=LP_ELEMENT_TAG,.as.tag=0};
 LpElementValue boolean={.kind=LP_ELEMENT_BOOL,.as.boolean=true};
 LpElementValue empty={.kind=LP_ELEMENT_STRING,.as.span={.ptr=(unsigned char *)"",.len=0}};
 LpElementValue vector={.kind=LP_ELEMENT_VECTOR,.as.vector={NULL,0}};
 LpElementValue *content_items[]={&tag,&tag};
 LpElementValue content={.kind=LP_ELEMENT_VECTOR,.as.vector={content_items,2}};
 LpElementValue *presentation_items[]={&text,&vector,&vector};
 LpElementValue presentation={.kind=LP_ELEMENT_VECTOR,.as.vector={presentation_items,3}};
 LpElementValue *items[]={&content,&empty,&boolean,&vector,&none,&none,&presentation,&none,&none};
 LpElementValue props={.kind=LP_ELEMENT_VECTOR,.as.vector={items,9}};node.element=&props;
 assert(lp_native_frame_build(engine,&request,&frame,NULL,&error)==LP_NATIVE_UNSUPPORTED_NUL);
 assert(error.node_id==17&&strstr(error.message,"presentation")&&calls==0&&frame==NULL);
 lp_native_engine_release(engine);lp_native_stylesheet_release(sheet);
 puts("PASS: exact label/value/error/presentation NUL spans, node/field diagnostics, no callback/publication");
}
