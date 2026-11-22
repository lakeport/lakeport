/* Test-only CSS seam: the real layout algorithms and canonical mirror are used.
 * This executable deliberately cannot establish the external CSS resource audit. */
#include "../layout_native.c"
#include "complete_element_fixture.h"
#include <assert.h>
static LpCssComputeStatus injected_css_status=LP_CSS_COMPUTE_OK;
LpCssComputeStatus __wrap_lpcss_cascade_compute_checked(const LpCssStylesheet *sheet,
 const LpStyleQueryNode *q,const LpComputedStyle *parent,LpViewport vp,LpComputedStyle *out,
 const LpCssDiagnosticOptions *opts) {
    if(injected_css_status!=LP_CSS_COMPUTE_OK)return injected_css_status;
    LpComputedStyle candidate={0};
    lpcss_cascade_compute_diagnostics(sheet,q,parent,vp,&candidate,opts);
    lp_computed_style_free(out); *out=candidate; return LP_CSS_COMPUTE_OK;
}
static LpNativeStatus font(void *ctx,const LpNativeFontRequest *r,LpNativeFontMetrics *m,LpNativeError *e) {
    (void)r;(void)e;if(ctx && *(int *)ctx==2)return LP_NATIVE_MEASUREMENT_FAILED;
    if(ctx && *(int *)ctx==3){*m=(LpNativeFontMetrics){FLT_MAX,FLT_MAX, 0};return LP_NATIVE_READY;} *m=(LpNativeFontMetrics){12,4, 0};return LP_NATIVE_READY;
}
static LpNativeStatus text(void *ctx,const LpNativeTextRequest *r,LpNativeShapedText *m,LpNativeError *e) {
    (void)e; if(ctx && *(int *)ctx==1)return LP_NATIVE_MEASUREMENT_FAILED;
    float w=(float)r->text.length*8; if(isfinite(r->max_width_css_px))w=fminf(w,r->max_width_css_px);
    *m=(LpNativeShapedText){w,16,w,1}; return LP_NATIVE_READY;
}
static void add(LpViewMirror *mirror,uint32_t id,uint32_t parent,const char *classes,LpDataTerm *content) {
    LpDataTerm *term=props(content,none()),*field=term->a;
    for(int i=0;i<6;i++)field=field->b;
    tf(field->a); field->a=R(s(classes),empty(),empty());
    LpElementValue *value=NULL;LpElementDecodeContext dc={0};
    if(!lp_element_props_decode(&dc,term,&value)){fprintf(stderr,"decode id %u: %s\n",id,dc.error);abort();}tf(term);
    LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=id,.element=value};
    assert(lp_mirror_apply_op(mirror,&op,NULL,0));lp_element_value_free(value);
    if(parent) { LpMirrorNode *p=lp_mirror_get(mirror,parent);
        LpReplyOp place={.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=parent,.index=(uint32_t)p->child_count};
        assert(lp_mirror_apply_op(mirror,&place,NULL,0)); }
}
int main(void) {
#ifdef LP_LAYOUT_PRODUCTION_CSS
 LpNativeHostCallbacks real_cb={.font_metrics=font,.measure_text=text};
 LpTextMeasurer *real_tm=lp_measurer_create_callbacks(&real_cb,1);LpStyledDocument real_doc={0};
 LpNativeStatus real_status=lp_styled_doc_build_checked(&real_doc,NULL,NULL,real_tm,lp_viewport_make(640,480,1,1,false),NULL,NULL,0,NULL,false,NULL,NULL);
 assert(real_status==LP_NATIVE_READY);assert(real_doc.root&&real_doc.node_count==4&&lp_styled_doc_find_by_id(&real_doc,-2)&&lp_styled_doc_find_by_id(&real_doc,-3)&&lp_styled_doc_find_by_id(&real_doc,-4));
 lp_styled_doc_free(&real_doc);
 LpViewport invalid=lp_viewport_make(640,480,1,1,false);invalid.width_px=NAN;
 assert(lp_styled_doc_build_checked(&real_doc,NULL,NULL,real_tm,invalid,NULL,NULL,0,NULL,false,NULL,NULL)==LP_NATIVE_INVALID_INPUT);
 assert(!real_doc.root&&!real_doc.all_nodes);lp_measurer_destroy_callbacks(real_tm);
 puts("PASS: production checked CSS empty document and invalid viewport rollback");return 0;
#endif
 const char *modes[]={"grid","flex","block"};size_t total=0;
 for(size_t mode=0;mode<3;mode++) {
    LpViewMirror mirror={0};add(&mirror,1,0,"parent",ct(3,0,nat(0)));
    for(uint32_t id=2;id<(mode==1?72:14);id++) add(&mirror,id,1,id==2?"input":"item",id==2?
      ct(3,2,R(s(""),unit(),none(),s("placeholder"),nat(0))):ct(3,6,pair(nat(0),s("some words"))));
    /* Typed input exercises the owned error-label measurement path. */
    LpDataTerm *input_term=props(ct(3,2,R(s("value"),unit(),some(s("error")),s("hint"),nat(0))),none());
    LpElementValue *input_props=NULL;LpElementDecodeContext input_context={0};assert(lp_element_props_decode(&input_context,input_term,&input_props));tf(input_term);
    LpReplyOp raw_input={.kind=LP_OP_CREATE_ELEMENT,.id=100,.element=input_props};
    assert(lp_mirror_apply_op(&mirror,&raw_input,NULL,0));lp_element_value_free(input_props);
    LpReplyOp raw_place={.kind=LP_OP_PLACE,.id=100,.has_parent=true,.parent=1,.index=(uint32_t)lp_mirror_get(&mirror,1)->child_count};
    assert(lp_mirror_apply_op(&mirror,&raw_place,NULL,0));
    if (mode == 2) {
        add(&mirror,101,1,"ruby",ct(3,0,nat(0)));
        add(&mirror,102,101,"ruby-base",ct(3,6,pair(nat(0),s("base"))));
        add(&mirror,103,101,"ruby-text",ct(3,6,pair(nat(0),s("reading"))));
        add(&mirror,104,1,"hidden",ct(3,6,pair(nat(0),s("hidden content"))));
    }
    char css[1024];snprintf(css,sizeof(css),".parent{display:%s;grid-template-columns:repeat(auto-fit,minmax(40px,1fr));width:320px;flex-wrap:wrap}.item{display:inline;order:2;flex:1 1 40px}.parent:has(.input){padding:2px}.input::placeholder{text-transform:uppercase}.parent::before{content:'before'}.item:nth-child(3){position:absolute;left:4px;top:6px}.item:nth-child(4){position:fixed;right:5px;bottom:7px}.item:nth-child(5){grid-column:2 / span 2;grid-row:2 / span 2}.ruby{display:ruby}.ruby-base{display:ruby-base}.ruby-text{display:ruby-text}.hidden{content-visibility:hidden}",modes[mode]);
    LpCssStylesheet sheet={0};assert(lpcss_supplement_from_css(&sheet,css,strlen(css)));
    int reject=0;LpNativeHostCallbacks cb={.context=&reject,.font_metrics=font,.measure_text=text};
    LpTextMeasurer *tm=lp_measurer_create_callbacks(&cb,1);assert(tm);
    LpViewport vp=lp_viewport_make(640,480,1,1,false);LpStyledDocument doc={0};LpScrollState scroll={1,3,4};size_t attempts=0;
    injected_css_status=LP_CSS_COMPUTE_RESOURCE_AUDIT_INCOMPLETE;
    assert(lp_styled_doc_build_checked(&doc,&mirror,&sheet,tm,vp,NULL,&scroll,1,NULL,false,NULL,NULL)==LP_NATIVE_CSS_AUDIT_INCOMPLETE);
    assert(!doc.root&&!doc.all_nodes&&!doc.scrolls);
    injected_css_status=LP_CSS_COMPUTE_OK;
    assert(construct_candidate(&doc,&mirror,&sheet,tm,vp,NULL,&scroll,1,NULL,false,NULL,NULL,true,0,&attempts,NULL,NULL,false)==LP_NATIVE_READY);
    assert(doc.root && doc.fixed_count==1 && doc.node_count>=14 && doc.scrolls!=&scroll && doc.scroll_count==1);
    assert(!strcmp(lp_styled_doc_find_by_id(&doc,2)->placeholder_display_text,"PLACEHOLDER"));
    assert(lp_styled_doc_find_by_id(&doc,1)->style.padding_left.px==2);
    assert(lp_styled_doc_find_by_id(&doc,5)->style.position==LP_POS_FIXED);
    if (mode == 2) assert(lp_styled_doc_find_by_id(&doc,101)->has_ruby_metrics);
    LpStyledDocument independent={0};
    assert(lp_styled_doc_build_checked(&independent,&mirror,&sheet,tm,vp,NULL,NULL,0,NULL,false,NULL,NULL)==LP_NATIVE_READY);
    assert(independent.root!=doc.root && independent.node_count==doc.node_count);
    lp_styled_doc_free(&independent);
    lp_styled_doc_free(&doc);
    for(size_t i=1;i<=attempts;i++) {
      lp_measurer_cache_reset(tm);
      LpNativeStatus status=construct_candidate(&doc,&mirror,&sheet,tm,vp,NULL,&scroll,1,NULL,false,NULL,NULL,true,i,NULL,NULL,NULL,false);
      assert(status==LP_NATIVE_RESOURCE_FAILURE);assert(!doc.root&&!doc.all_nodes&&!doc.scrolls&&!doc.node_count);
    }
    reject=1;lp_measurer_cache_reset(tm);
    assert(lp_styled_doc_build_checked(&doc,&mirror,&sheet,tm,vp,NULL,NULL,0,NULL,false,NULL,NULL)==LP_NATIVE_MEASUREMENT_FAILED);
    assert(!doc.root&&!doc.all_nodes);
    reject=2;lp_measurer_cache_reset(tm);
    assert(lp_styled_doc_build_checked(&doc,&mirror,&sheet,tm,vp,NULL,NULL,0,NULL,false,NULL,NULL)==LP_NATIVE_MEASUREMENT_FAILED);
    assert(!doc.root&&!doc.all_nodes);
    reject=3;lp_measurer_cache_reset(tm);
    assert(lp_styled_doc_build_checked(&doc,&mirror,&sheet,tm,vp,NULL,NULL,0,NULL,false,NULL,NULL)==LP_NATIVE_INVALID_METRICS);
    assert(!doc.root&&!doc.all_nodes);
    reject=0;
    assert(lp_styled_doc_build_checked(&doc,&mirror,&sheet,tm,vp,NULL,&scroll,SIZE_MAX,NULL,false,NULL,NULL)==LP_NATIVE_RESOURCE_FAILURE);
    assert(!doc.root&&!doc.all_nodes&&!doc.scrolls);
    printf("%s: %zu allocation faults, callback rejection and scroll ownership pass\n",modes[mode],attempts);total+=attempts;
    lp_measurer_destroy_callbacks(tm);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
 }
 printf("PASS: %zu deterministic layout allocation faults\n",total);return 0;
}
