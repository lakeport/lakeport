#ifndef LP_LAYOUT_CANONICAL_FIXTURE_H
#define LP_LAYOUT_CANONICAL_FIXTURE_H
#include "complete_element_fixture.h"
#include "../lp2_wire_native.h"
/* Fixture content selection is independent of executable host operations. */
typedef enum { LC_CONTAINER, LC_BUTTON, LC_INPUT, LC_TEXT } LcContentKind;
static inline LpDataTerm *lc_content(LcContentKind kind,const char *value) {
 if(kind==LC_CONTAINER)return ct(3,0,nat(0));
 if(kind==LC_BUTTON)return ct(3,1,unit());
 if(kind==LC_INPUT)return ct(3,2,R(s(value?value:""),unit(),none(),s(""),nat(0)));
 return ct(3,6,pair(nat(0),s(value?value:"")));
}
static inline void lc_install(LpViewMirror *m,uint32_t id,LpDataTerm *content,const char *classes,const char *label,
 const char *const *kv,uint8_t flags,uint32_t payload,uint32_t zone,bool update) {
 size_t count=0;while(kv&&kv[count*2])count++;
 LpDataTerm **attrs=count?calloc(count,sizeof(*attrs)):NULL;
 for(size_t i=0;i<count;i++)attrs[i]=pair(s(kv[2*i]),s(kv[2*i+1]));
 LpDataTerm *drag=none();
 /* Drag capabilities are typed optional ids in complete presentation props. */
 LpDataTerm *term=ct(4,0,R(content,s(label?label:""),node(LP_TERM_BOOL_TRUE),empty(),none(),none(),
 R(s(classes?classes:""),empty(),seq(attrs,count)),drag,none()));free(attrs);
 if(flags&(LP_LPST_FLAG_DRAGGABLE|LP_LPST_FLAG_DROP_TARGET)) {
   LpDataTerm *field=term->a;for(int i=0;i<7;i++)field=field->b;
   tf(field->a);field->a=(flags&LP_LPST_FLAG_DRAGGABLE)?some(nat(payload)):none();
   field=field->b;tf(field->a);field->a=(flags&LP_LPST_FLAG_DROP_TARGET)?some(nat(zone)):none();
 }
 LpElementValue *v=NULL;LpElementDecodeContext dc={0};
 if(!lp_element_props_decode(&dc,term,&v)){fprintf(stderr,"canonical layout fixture %u: %s\n",id,dc.error);abort();}tf(term);
 LpReplyOp op={.kind=update?LP_OP_SET_ELEMENT:LP_OP_CREATE_ELEMENT,.id=id,.element=v};
 LpElementValue *policy=NULL;LpDataTerm *pt=ct(5,0,unit());assert(lp_element_policy_decode(&dc,pt,&policy));tf(pt);op.value_write=policy;
 char error[192];if(!lp_mirror_apply_op(m,&op,error,sizeof(error))){fprintf(stderr,"fixture %u: %s\n",id,error);abort();}lp_element_value_free(v);lp_element_value_free(policy);
}
static inline void lc_add(LpViewMirror *m,LcContentKind kind,uint32_t id,int64_t parent,const char *value,const char *classes) {
 lc_install(m,id,lc_content(kind,value),classes,value,NULL,0,0,0,false);
 if(parent>=0){LpMirrorNode *p=lp_mirror_get(m,(uint32_t)parent);LpReplyOp op={.kind=LP_OP_PLACE,.id=id,.has_parent=true,.parent=(uint32_t)parent,.index=(uint32_t)p->child_count};assert(lp_mirror_apply_op(m,&op,NULL,0));}
}
#endif
