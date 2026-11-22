/* Container size queries through the real reader, cascade, layout passes and
 * containment. Stylesheet bytes come from the Lean producer (argv[1]). */
#include "../layout_native.c"
#include "complete_element_fixture.h"
#include <assert.h>
static unsigned checks;
#define CK(v,msg) do{checks++;if(!(v)){fprintf(stderr,"FAIL %s:%d: %s (%s)\n",__FILE__,__LINE__,msg,#v);exit(1);}}while(0)
static LpNativeStatus font(void *ctx,const LpNativeFontRequest *r,LpNativeFontMetrics *m,LpNativeError *e){(void)ctx;(void)r;(void)e;*m=(LpNativeFontMetrics){12,4, 0};return LP_NATIVE_READY;}
static LpNativeStatus text(void *ctx,const LpNativeTextRequest *r,LpNativeShapedText *m,LpNativeError *e){
 (void)ctx;(void)e;float w=(float)r->text.length*8;if(isfinite(r->max_width_css_px))w=fminf(w,r->max_width_css_px);
 *m=(LpNativeShapedText){w,16,w,1};return LP_NATIVE_READY;}
static void add(LpViewMirror *mirror,uint32_t id,uint32_t parent,const char *classes,LpDataTerm *content){
 LpDataTerm *term=props(content,none()),*field=term->a;for(int i=0;i<6;i++)field=field->b;
 tf(field->a);field->a=R(s(classes),empty(),empty());
 LpElementValue *value=NULL;LpElementDecodeContext dc={0};
 if(!lp_element_props_decode(&dc,term,&value)){fprintf(stderr,"decode id %u: %s\n",id,dc.error);abort();}tf(term);
 LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=id,.element=value};
 assert(lp_mirror_apply_op(mirror,&op,NULL,0));lp_element_value_free(value);
 if(parent){LpMirrorNode *p=lp_mirror_get(mirror,parent);
  LpReplyOp place={.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=parent,.index=(uint32_t)p->child_count};
  assert(lp_mirror_apply_op(mirror,&place,NULL,0));}
}
static void box(LpViewMirror *m,uint32_t id,uint32_t parent,const char *c){add(m,id,parent,c,ct(3,0,nat(0)));}
static void words(LpViewMirror *m,uint32_t id,uint32_t parent,const char *c){add(m,id,parent,c,ct(3,6,pair(nat(0),s("some words"))));}
typedef struct{unsigned total,zoom,container;}Diags;
static void sink(const LpCssDiagnostic *d,void *ctx){Diags *g=ctx;g->total++;
 if(d->property&&!strcmp(d->property,"zoom"))g->zoom++;
 if(d->property&&!strcmp(d->property,"container-type"))g->container++;}
static const LpComputedStyle *st(const LpStyledDocument *d,int64_t id){const LpLayoutNode *n=lp_styled_doc_find_by_id(d,id);CK(n,"node present");return &n->style;}
static const LpLayoutNode *ln(const LpStyledDocument *d,int64_t id){const LpLayoutNode *n=lp_styled_doc_find_by_id(d,id);CK(n,"node present");return n;}
int main(int argc,char **argv){
 CK(argc==2,"usage: test sheet.lpcss");
 FILE *f=fopen(argv[1],"rb");CK(f,"open sheet");static uint8_t buf[1<<16];size_t n=fread(buf,1,sizeof(buf),f);fclose(f);
 LpCssStylesheet sheet={0};char err[128]={0};CK(lpcss_parse(buf,n,&sheet,err,sizeof(err)),err);
 CK(sheet.has_container_rules,"reader marks container rules");
 /* Truncation and corruption of the container extension fail closed. */
 for(size_t cut=n-1;cut>n-40;cut--){LpCssStylesheet bad={0};CK(!lpcss_parse(buf,cut,&bad,err,sizeof(err)),"truncated container body refused");}
 { uint8_t copy[1<<16];memcpy(copy,buf,n);copy[6]|=0x00;copy[7]|=0x20; /* unknown flag 8192 */
   LpCssStylesheet bad={0};CK(!lpcss_parse(copy,n,&bad,err,sizeof(err)),"unknown header flag refused"); }
 LpViewMirror m={0};
 box(&m,1,0,"box outer");words(&m,2,1,"inner");
 box(&m,4,0,"box narrow");words(&m,5,4,"inner");
 box(&m,6,0,"box");words(&m,7,6,"inner");
 box(&m,10,0,"size");words(&m,11,10,"sz");
 box(&m,13,0,"size2");words(&m,14,13,"sz");
 box(&m,15,0,"row");words(&m,16,15,"cflex");
 box(&m,18,0,"emc");words(&m,19,18,"em1");words(&m,20,18,"em2");words(&m,21,18,"em3");
 box(&m,30,0,"c c0");box(&m,31,30,"c");box(&m,32,31,"c");box(&m,33,32,"c");words(&m,34,33,"leaf");
 LpNativeHostCallbacks cb={.font_metrics=font,.measure_text=text};LpTextMeasurer *tm=lp_measurer_create_callbacks(&cb,1);CK(tm,"measurer");
 LpViewport vp=lp_viewport_make(800,600,1,1,false);
 Diags g={0};LpCssDiagnosticOptions opts={sink,&g,"test"};LpNativeFrameReport rep={0};LpNativeError e={0};
 LpStyledDocument doc={0};
 CK(lp_styled_doc_build_checked(&doc,&m,&sheet,tm,vp,NULL,NULL,0,&opts,false,&rep,&e)==LP_NATIVE_READY,"build");
 CK(st(&doc,1)->container_type==LP_CONTAINER_INLINE_SIZE&&st(&doc,1)->container_name_count==1&&!strcmp(st(&doc,1)->container_names[0],"card"),"container longhands");
 CK(st(&doc,4)->container_type==LP_CONTAINER_INLINE_SIZE&&st(&doc,4)->container_name_count==1,"container shorthand");
 CK(st(&doc,2)->padding_left.px==10,"named query on 400px container");
 CK(st(&doc,5)->padding_left.px==20,"named query on 200px container");
 CK(st(&doc,7)->padding_left.px==1,"no container: queries unknown => false");
 CK(st(&doc,2)->margin_left.px==0&&st(&doc,5)->margin_left.px==0,"other name never selected");
 CK(st(&doc,2)->padding_right.px==5&&st(&doc,5)->padding_right.px==5&&st(&doc,7)->padding_right.px==0,"unnamed query selects nearest container");
 CK(st(&doc,2)->padding_top.px==0,"height query ineligible on inline-size container");
 CK(ln(&doc,10)->height==0,"size containment collapses auto block size");
 CK(st(&doc,11)->padding_bottom.px==0,"height 0 fails height>10");
 CK(st(&doc,11)->margin_top.px==4,"0-height container: landscape and infinite aspect");
 CK(ln(&doc,13)->height==100&&st(&doc,14)->padding_bottom.px==3&&st(&doc,14)->margin_top.px==4,"explicit-height size container");
 CK(ln(&doc,16)->width==4,"inline-size containment: intrinsic width ignores content");
 CK(st(&doc,19)->padding_left.px==1&&st(&doc,20)->padding_left.px==0,"em resolves against container font-size");
 CK(st(&doc,21)->padding_left.px==3,"rem resolves against root font-size");
 CK(ln(&doc,31)->width==100&&ln(&doc,32)->width==100&&ln(&doc,33)->width==100,"nested dependent containers converge");
 CK(st(&doc,34)->margin_left.px==7,"leaf sees converged innermost container");
 CK(g.zoom==3,"unsupported declaration diagnosed exactly once per node despite extra passes");
 CK(g.container==0,"no non-convergence diagnostic when stable");
 CK(rep.diagnostic_count==g.total,"report counts only the published pass");
 lp_styled_doc_free(&doc);
 /* Deep dependency chain beyond the pass bound: explicit approximation, strict refusal. */
 LpViewMirror deep={0};box(&deep,100,0,"c c0");for(uint32_t i=101;i<=112;i++)box(&deep,i,i-1,"c");
 Diags g2={0};LpCssDiagnosticOptions o2={sink,&g2,"test"};
 CK(lp_styled_doc_build_checked(&doc,&deep,&sheet,tm,vp,NULL,NULL,0,&o2,false,NULL,&e)==LP_NATIVE_READY,"permissive deep build");
 CK(g2.container>0,"non-convergence is an explicit diagnostic");
 lp_styled_doc_free(&doc);
 Diags g3={0};LpCssDiagnosticOptions o3={sink,&g3,"test"};
 CK(lp_styled_doc_build_checked(&doc,&deep,&sheet,tm,vp,NULL,NULL,0,&o3,true,NULL,&e)==LP_NATIVE_CSS_POLICY_REJECTED,"strict refuses unstable container layout");
 CK(!doc.root&&!doc.all_nodes,"refused candidate leaves destination empty");
 /* Unchecked legacy entry point uses the same pass driver. */
 LpStyledDocument legacy={0};lp_styled_doc_build_and_layout(&legacy,&m,&sheet,tm,vp,NULL);
 CK(legacy.root&&st(&legacy,34)->margin_left.px==7&&st(&legacy,2)->padding_left.px==10,"unchecked build converges");
 lp_styled_doc_free(&legacy);
 lp_mirror_free(&m);lp_mirror_free(&deep);lp_measurer_destroy_callbacks(tm);lpcss_stylesheet_free(&sheet);
 printf("PASS container queries checks=%u\n",checks);return 0;
}
