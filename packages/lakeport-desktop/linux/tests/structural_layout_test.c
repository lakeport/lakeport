
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
/* Real native ViewMirror -> pre-query -> pseudo materialisation -> layout path. */
#ifdef _WIN32
#define NOMINMAX
#include <windows.h>
#include "../../windows/layout_win.h"
#else
#include "../layout_native.h"
#include "../text_pango_native.h"
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "layout_canonical_fixture.h"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void add(LpViewMirror *mirror,LcContentKind kind,uint32_t id,int64_t parent,const char *classes) {
    if(kind==LC_TEXT) {
      LpReplyOp op={.kind=LP_OP_CREATE_TEXT,.id=id,.value="raw",.value_len=3};assert(lp_mirror_apply_op(mirror,&op,NULL,0));
      if(parent>=0){LpMirrorNode *p=lp_mirror_get(mirror,(uint32_t)parent);op=(LpReplyOp){.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=(uint32_t)parent,.index=(uint32_t)p->child_count};assert(lp_mirror_apply_op(mirror,&op,NULL,0));}
    } else lc_add(mirror,kind,id,parent,"raw",classes);
}
static const char *custom(const LpComputedStyle *style,const char *name) {
    for(size_t i=0;i<style->custom.count;i++)if(!strcmp(style->custom.entries[i].key,name))return style->custom.entries[i].val;
    return NULL;
}
static void hidden_and_contents(LpTextMeasurer *measurer) {
    const char *css=".hidden{display:none}.contents{display:contents}.parent::before{content:\"P\"}.parent::after{content:\"Q\"}.item:first-child{font-weight:777}.item:nth-child(2){color:#123456}.hidden + .contents{background-color:#654321}.contents ~ .last{border:2px solid red}.last:last-child{opacity:.5}.desc:only-child{color:#abcdef}";
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));LpViewMirror mirror;lp_mirror_init(&mirror);
    add(&mirror,LC_CONTAINER,1,-1,"parent");add(&mirror,LC_TEXT,2,1,NULL);
    add(&mirror,LC_CONTAINER,3,1,"hidden item");add(&mirror,LC_CONTAINER,4,1,"contents item");
    add(&mirror,LC_CONTAINER,5,4,"desc");add(&mirror,LC_CONTAINER,6,1,"last item");
    LpStyledDocument doc;lp_styled_doc_init(&doc);LpInteractionState interaction={-1,-1,-1,-1,-1,NULL,0,0};
    lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,measurer,lp_viewport_make(640,480,1,1,false),&interaction);
    LpLayoutNode *hidden=lp_styled_doc_find_by_id(&doc,3),*contents=lp_styled_doc_find_by_id(&doc,4),*desc=lp_styled_doc_find_by_id(&doc,5),*last=lp_styled_doc_find_by_id(&doc,6);
    CHECK(hidden && hidden->style.display==LP_DISP_NONE && hidden->style.font_weight==777,"display:none element still participates as first DOM element");
    CHECK(contents && contents->style.display==LP_DISP_CONTENTS && contents->style.color==0xff123456,"display:contents retains second-child structural position");
    CHECK(contents && contents->style.background_color==0xff654321,"adjacent sibling includes hidden element despite no rendered box");
    CHECK(last && last->style.border_right==2 && last->style.opacity==.5f,"general sibling and last-child use DOM tree after contents hoisting");
    CHECK(desc && desc->style.color==0xffabcdef && desc->dom_parent==contents,"only-child keeps actual style parent through contents hoisting");
    size_t pseudos=0;for(size_t i=0;i<doc.node_count;i++)if(doc.all_nodes[i]->is_pseudo)pseudos++;
    CHECK(pseudos==2,"generated before/after boxes do not alter DOM sibling indices");
    LpReplyOp place={0};place.kind=LP_OP_PLACE;place.id=6;place.has_parent=true;place.parent=1;place.index=0;char error[128];
    CHECK(lp_mirror_apply_op(&mirror,&place,error,sizeof(error)),"reorder actual ViewMirror siblings");
    lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,measurer,lp_viewport_make(640,480,1,1,false),&interaction);
    last=lp_styled_doc_find_by_id(&doc,6);hidden=lp_styled_doc_find_by_id(&doc,3);
    CHECK(last && last->style.font_weight==777 && last->style.opacity==1,"DOM reorder updates first/last matching on rebuilt native tree");
    CHECK(hidden && hidden->style.color==0xff123456,"hidden element reindexes after DOM reorder");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
}
static void actual_pseudo_binary(LpTextMeasurer *measurer,const char *path) {
    FILE *f=fopen(path,"rb");CHECK(f!=NULL,"open actual Lean pseudo-selector binary");if(!f)return;
    fseek(f,0,SEEK_END);long size=ftell(f);rewind(f);uint8_t *bytes=malloc((size_t)size);
    if(!bytes || fread(bytes,1,(size_t)size,f)!=(size_t)size){fclose(f);free(bytes);CHECK(false,"read actual pseudo fixture");return;}fclose(f);
    LpCssStylesheet sheet={0};char error[128];bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    CHECK(parsed && sheet.rule_count==3,"actual pseudo binary extended compounds decode");if(!parsed)return;
    LpViewMirror mirror;lp_mirror_init(&mirror);add(&mirror,LC_CONTAINER,1,-1,"parent");
    add(&mirror,LC_CONTAINER,2,1,"before item");add(&mirror,LC_TEXT,3,1,NULL);add(&mirror,LC_CONTAINER,4,1,"item");
    LpStyledDocument doc;lp_styled_doc_init(&doc);LpInteractionState interaction={-1,-1,-1,-1,-1,NULL,0,0};
    lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,measurer,lp_viewport_make(640,480,1,1,false),&interaction);
    bool first=false,adjacent=false,not_last=false;size_t count=0;
    for(size_t i=0;i<doc.node_count;i++) {
        const LpLayoutNode *node=doc.all_nodes[i];if(!node->is_pseudo)continue;count++;
        if(node->dom_parent && node->dom_parent->id==2 && node->text && !strcmp(node->text,"X"))first=custom(&node->style,"--pseudo-first")!=NULL && node->laid_out && node->height>0;
        if(node->dom_parent && node->dom_parent->id==4 && node->text && !strcmp(node->text,"Y"))adjacent=custom(&node->style,"--pseudo-adjacent")!=NULL && node->laid_out && node->height>0;
        if(node->dom_parent && node->dom_parent->id==2 && node->text && !strcmp(node->text,"Z"))not_last=custom(&node->style,"--pseudo-not-last")!=NULL && node->laid_out && node->height>0;
    }
    CHECK(first,"real native before box matches parent > item:first-child using originating element");
    CHECK(adjacent,"real native after box matches adjacent element axis across raw text");
    CHECK(not_last,"real native pseudo negation uses originating element membership");
    CHECK(count==3,"only admitted actual pseudo boxes are materialised");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv) {
#ifdef _WIN32
    CoInitializeEx(NULL,COINIT_MULTITHREADED);
#endif
    LpTextMeasurer *measurer=test_pango_create(1,1);CHECK(measurer!=NULL,"create actual native text measurer");
    if(measurer){hidden_and_contents(measurer);if(argc>1)actual_pseudo_binary(measurer,argv[1]);lp_measurer_destroy(measurer);}
#ifdef _WIN32
    CoUninitialize();
#else
    lp_native_text_shutdown();
#endif
    printf("1..%d\n",checks);return failures?1:0;
}
