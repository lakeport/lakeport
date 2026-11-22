#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"
void motion_add(LpViewMirror *m){lc_add(m,LC_TEXT,100,-1,"A","motion");}
void motion_target(LpViewMirror *m){lc_install(m,100,lc_content(LC_TEXT,"A"),"motion target colored","A",NULL,0,0,0,true);m->generation++;}
static void install_flip(LpViewMirror *mirror,uint32_t id,const char *identity,uint64_t duration,const char *classes,bool update) {
 LpDataTerm *term=ct(4,0,R(lc_content(LC_BUTTON,""),s(""),node(LP_TERM_BOOL_TRUE),empty(),none(),
  some(R(s(identity),nat(duration),nat(0))),R(s(classes),empty(),empty()),none(),none()));
 LpElementValue *props=NULL,*policy=NULL;LpElementDecodeContext dc={0};assert(lp_element_props_decode(&dc,term,&props));tf(term);
 term=ct(5,0,unit());assert(lp_element_policy_decode(&dc,term,&policy));tf(term);
 LpReplyOp op={.kind=update?LP_OP_SET_ELEMENT:LP_OP_CREATE_ELEMENT,.id=id,.element=props,.value_write=policy};
 assert(lp_mirror_apply_op(mirror,&op,NULL,0));lp_element_value_free(props);lp_element_value_free(policy);mirror->generation++;
}
void motion_flip(LpViewMirror *m,bool update,bool moved){install_flip(m,100,"windows-paint",200,moved?"motion moved":"motion",update);}
