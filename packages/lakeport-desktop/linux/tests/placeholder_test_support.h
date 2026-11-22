#ifndef LAKEPORT_PLACEHOLDER_TEST_SUPPORT_H
#define LAKEPORT_PLACEHOLDER_TEST_SUPPORT_H
#ifdef _WIN32
#define NOMINMAX
#include <windows.h>
#include "../../windows/layout_win.h"
#else
#include "../layout_native.h"
#include "../text_pango_native.h"
#endif
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static inline bool ph_load_sheet(const char *path,LpCssStylesheet *sheet) {
    FILE *file=fopen(path,"rb");if(!file)return false;
    fseek(file,0,SEEK_END);long size=ftell(file);rewind(file);uint8_t *bytes=(uint8_t *)malloc((size_t)size);
    if(!bytes || fread(bytes,1,(size_t)size,file)!=(size_t)size){fclose(file);free(bytes);return false;}fclose(file);
    char error[128];bool ok=lpcss_parse(bytes,(size_t)size,sheet,error,sizeof(error));if(!ok)fprintf(stderr,"%s: %s\n",path,error);free(bytes);return ok;
}
#include "layout_canonical_fixture.h"
static inline bool ph_install(LpViewMirror *mirror,uint32_t id,LcContentKind kind,int tag,const char *classes,
 const char *value,const char *placeholder,const LpKeyVal *vars,size_t count,bool enabled,bool update,bool write) {
 LpDataTerm **pairs=count?calloc(count,sizeof(*pairs)):NULL;
 for(size_t i=0;i<count;i++)pairs[i]=pair(s(vars[i].key),s(vars[i].val));
 LpDataTerm *content=kind==LC_CONTAINER?ct(3,0,nat(tag)):kind==LC_INPUT?
 ct(3,2,R(s(value?value:""),unit(),none(),s(placeholder?placeholder:""),nat(tag==LP_TAG_KIND_TEXTAREA?1:0))):lc_content(kind,value);
 LpDataTerm *term=ct(4,0,R(content,s(""),node(enabled?LP_TERM_BOOL_TRUE:LP_TERM_BOOL_FALSE),empty(),none(),none(),
 R(s(classes?classes:""),seq(pairs,count),empty()),none(),none()));free(pairs);
 LpElementDecodeContext dc={0};LpElementValue *props=NULL,*policy=NULL;
 bool ok=lp_element_props_decode(&dc,term,&props);tf(term);
 LpDataTerm *pt=ct(5,write?1:0,write?s(value?value:""):unit());
 ok=ok&&lp_element_policy_decode(&dc,pt,&policy);tf(pt);
 LpReplyOp op={.kind=update?LP_OP_SET_ELEMENT:LP_OP_CREATE_ELEMENT,.id=id,.element=props,.value_write=policy};
 char error[128];ok=ok&&lp_mirror_apply_op(mirror,&op,error,sizeof error);
 lp_element_value_free(props);lp_element_value_free(policy);return ok;
}
static inline bool ph_add(LpViewMirror *mirror,LcContentKind kind,uint32_t id,int64_t parent,const char *value) {
 bool ok;
 if(kind==LC_TEXT){LpReplyOp op={.kind=LP_OP_CREATE_TEXT,.id=id,.value=(char *)(value?value:""),.value_len=value?strlen(value):0};ok=lp_mirror_apply_op(mirror,&op,NULL,0);}
 else ok=ph_install(mirror,id,kind,0,"",value,"",NULL,0,true,false,false);
 if(!ok)return false;
 if(parent>=0){LpMirrorNode *p=lp_mirror_get(mirror,(uint32_t)parent);LpReplyOp op={.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=(uint32_t)parent,.index=p?(uint32_t)p->child_count:0};return lp_mirror_apply_op(mirror,&op,NULL,0);}return true;
}
static inline void ph_style(LpViewMirror *mirror,uint32_t id,int tag,const char *classes,const char *placeholder,LpKeyVal *vars,size_t count) {
 LpMirrorNode *n=lp_mirror_get(mirror,id);assert(n&&n->element);
 LcContentKind kind=n->kind==LP_NODE_INPUT?LC_INPUT:n->kind==LP_NODE_BUTTON?LC_BUTTON:n->kind==LP_NODE_TEXT?LC_TEXT:LC_CONTAINER;
 assert(ph_install(mirror,id,kind,tag,classes,n->value,placeholder,vars,count,n->enabled,true,false));
}
static inline bool ph_make_tree(LpViewMirror *mirror,int tag,const char *classes,const char *value) {
    lp_mirror_init(mirror);if(!ph_add(mirror,LC_CONTAINER,1,-1,NULL) ||
      !ph_install(mirror,2,LC_INPUT,tag,classes,value,"MMMM",NULL,0,true,false,false))return false;
    LpReplyOp place={.kind=LP_OP_PLACE,.id=2,.has_parent=true,.parent=1};if(!lp_mirror_apply_op(mirror,&place,NULL,0))return false;
    ph_style(mirror,1,LP_TAG_KIND_DIV,"parent","",NULL,0);return true;
}
static inline LpLayoutNode *ph_build(LpStyledDocument *doc,const LpViewMirror *mirror,const LpCssStylesheet *sheet,LpTextMeasurer *measurer,bool focus,bool print) {
    LpInteractionState interaction={-1,-1,focus?2:-1,-1,-1,NULL,0,0};LpViewport vp=lp_viewport_make(640,240,1,1,false);
    if(print)lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_PRINT);
    lp_styled_doc_build_and_layout(doc,mirror,sheet,measurer,vp,&interaction);return lp_styled_doc_find_by_id(doc,2);
}
static inline bool ph_set_value(LpViewMirror *mirror,const char *text) {
 LpMirrorNode *n=lp_mirror_get(mirror,2);assert(n&&n->style);
 return ph_install(mirror,2,LC_INPUT,n->style->tag_kind,n->style->class_name,text,n->style->placeholder,
 n->style->vars,n->style->var_count,n->enabled,true,true);
}
static inline bool ph_owner_control_css(LpCssStylesheet *sheet,LpCssStylesheet *control) {
    const char *css="input,textarea {color:#123456;}";memset(control,0,sizeof(*control));
    if(!lpcss_supplement_from_css(control,css,strlen(css)) || !control->rule_count)return false;
    uint32_t original=sheet->rule_count;LpCssRule *rules=(LpCssRule *)realloc(sheet->rules,(size_t)(original+control->rule_count)*sizeof(LpCssRule));if(!rules)return false;
    sheet->rules=rules;
    for(uint32_t i=0;i<control->rule_count;i++){control->rules[i].source_order=original+i;rules[original+i]=control->rules[i];}
    sheet->rule_count+=control->rule_count;free(control->rules);control->rules=NULL;control->rule_count=0;return true;
}
#endif
