/* Committed canonical props -> native query/cascade against fresh Chrome156
 * dom-renderer attribute captures. Synthetic text metrics; not glyph fidelity.
 * Includes the actual frame implementation to construct owned supplemental
 * test sheets, matching the existing owning-frame harness pattern. */
#include "../../../lakeport-host/native/native_style_engine.c"
#include "../../../lakeport-host/native/json_mini.h"
#include "../../../lakeport-host/native/native_css_attributes.h"
#include <assert.h>
static unsigned checks;
#define CHECK(x) do{checks++;if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);abort();}}while(0)
static LpNativeStatus metrics(void*p,const LpNativeFontRequest*r,LpNativeFontMetrics*out,LpNativeError*e){(void)p;(void)r;(void)e;*out=(LpNativeFontMetrics){10,2, 0};return LP_NATIVE_READY;}
static LpNativeStatus measure(void*p,const LpNativeTextRequest*r,LpNativeShapedText*out,LpNativeError*e){(void)p;(void)r;(void)e;*out=(LpNativeShapedText){0,12,0,1};return LP_NATIVE_READY;}
int main(int argc,char **argv){
 CHECK(argc==4);char error[256];size_t n;char *bytes=jm_read_file(argv[1],&n);CHECK(bytes);
 LpReplyMessage reply={0};CHECK(lp_reply2_decode((uint8_t*)bytes,n,&reply,error,sizeof(error)));free(bytes);
 LpViewMirror mirror;lp_mirror_init(&mirror);CHECK(lp_mirror_install_reply(&mirror,&reply,true,error,sizeof(error)));lp_reply2_free(&reply);
 bytes=jm_read_file(argv[2],&n);CHECK(bytes);JmVal *reference=jm_parse(bytes,n,error,sizeof(error));free(bytes);CHECK(reference);const JmVal *rows=jm_get(reference,"rows");CHECK(rows&&rows->count==16);
 LpNativeEngine *engine=NULL;LpNativeHostCallbacks cb={.font_metrics=metrics,.measure_text=measure};CHECK(lp_native_engine_create(&cb,&engine,NULL)==LP_NATIVE_READY);
 for(size_t i=0;i<rows->count;i++){
  const JmVal *row=rows->items[i],*attrs=jm_get(row,"attributes");uint32_t id=(uint32_t)jm_get_num(row,"id",0);const LpMirrorNode *node=lp_mirror_get(&mirror,id);CHECK(node);
  LpStyleQueryNode query={.record=node->style,.tag_kind=node->style->tag_kind};
  for(size_t j=0;j<attrs->count;j++){
   const char *value=NULL;size_t length=SIZE_MAX;const JmVal *want=attrs->items[j];bool present=want->type==JM_STRING;
   CHECK(lp_canonical_standard_attribute(&query,attrs->keys[j],&value,&length,(void*)node)==(present?LP_ATTRIBUTE_PRESENT:LP_ATTRIBUTE_ABSENT));
   if(present)CHECK(length==want->str_len&&(!length||!memcmp(value,want->str,length)));
   const uint8_t header[24]={'L','P','C','S',1};LpNativeStylesheet *sheet=NULL;CHECK(lp_native_stylesheet_parse(header,sizeof(header),&sheet,NULL)==LP_NATIVE_READY);
   char css[512];int wrote=present?snprintf(css,sizeof(css),"[%s=\"%s\"]{width:23px}",attrs->keys[j],want->str):snprintf(css,sizeof(css),"[%s]{width:23px}",attrs->keys[j]);CHECK(wrote>0&&(size_t)wrote<sizeof(css));
   CHECK(lpcss_supplement_from_css(&sheet->sheet,css,(size_t)wrote));
   LpNativeFrame *frame=NULL;LpNativeFrameRequest request={.stylesheet=sheet,.mirror=&mirror,.host_epoch={42,1,1},.viewport=lp_viewport_make(640,480,1,1,false)};
   LpNativeError failure={0};LpNativeStatus status=lp_native_frame_build(engine,&request,&frame,NULL,&failure);if(status!=LP_NATIVE_READY)fprintf(stderr,"frame %d %lld %s\n",status,(long long)failure.node_id,failure.message);CHECK(status==LP_NATIVE_READY);
   const LpLayoutNode *computed=lp_native_frame_find(frame,id);CHECK(computed);
   CHECK(present?computed->style.width.kind==LP_LEN_VALUE&&lp_len_resolve(computed->style.width,640)==23:computed->style.width.kind==LP_LEN_AUTO);
   lp_native_frame_release(frame);lp_native_stylesheet_release(sheet);
  }
 }
 const LpMirrorNode *first=lp_mirror_get(&mirror,1);const char *unused=NULL;size_t length=SIZE_MAX;
 CHECK(lp_canonical_standard_attribute(NULL,"platform-unknown",&unused,&length,(void*)first)==LP_ATTRIBUTE_UNKNOWN);

 const uint8_t header[24]={'L','P','C','S',1};LpNativeStylesheet *styles=NULL;CHECK(lp_native_stylesheet_parse(header,sizeof(header),&styles,NULL)==LP_NATIVE_READY);
 LpNativeFrame *slot=NULL;LpNativeFrameRequest r={.stylesheet=styles,.mirror=&mirror,.host_epoch={42,1,1},.viewport=lp_viewport_make(640,480,1,1,false)};
 CHECK(lp_native_frame_build(engine,&r,&slot,NULL,NULL)==LP_NATIVE_READY);LpNativeFrame *prior=slot;
 bytes=jm_read_file(argv[3],&n);CHECK(bytes);LpReplyMessage bad_reply={0};CHECK(lp_reply2_decode((uint8_t*)bytes,n,&bad_reply,error,sizeof(error)));free(bytes);
 LpViewMirror bad;lp_mirror_init(&bad);CHECK(lp_mirror_install_reply(&bad,&bad_reply,true,error,sizeof(error)));lp_reply2_free(&bad_reply);
 const LpMirrorNode *bad_node=lp_mirror_get(&bad,1);CHECK(bad_node);
 const LpElementValue *content=lp_element_value_at(bad_node->element,0),*record=lp_element_value_at(content,1),*pairs=lp_element_value_at(record,1),*pair=lp_element_value_at(pairs,0);
 LpElementString id_span;CHECK(lp_element_value_string(lp_element_value_at(pair,1),&id_span)&&id_span.length==3&&id_span.data[0]=='g'&&!id_span.data[1]&&id_span.data[2]=='h');
 r.mirror=&bad;CHECK(lp_native_frame_build(engine,&r,&slot,NULL,NULL)==LP_NATIVE_UNSUPPORTED_NUL&&slot==prior&&lp_native_frame_find(prior,1));
 CHECK(id_span.length==3&&id_span.data[2]=='h');lp_mirror_free(&bad);lp_native_frame_release(slot);lp_native_stylesheet_release(styles);
 jm_free(reference);lp_native_engine_release(engine);lp_mirror_free(&mirror);printf("PASS %u current production constructor attribute/cascade checks; 224 actual parsed selectors and frames\n",checks);return 0;
}
