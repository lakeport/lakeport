/* Canonical schema3 subjects for the actual Windows host TU tests. */
#include <stdio.h>
#include "../linux/tests/layout_canonical_fixture.h"
void windows_runtime_fixture(LpViewMirror *m) {
 lc_add(m,LC_CONTAINER,1,-1,"",NULL);
 lc_add(m,LC_TEXT,2,1,"releases",NULL);

 /* Construct via the actual complete-props decoder, including click binding. */
 LpDataTerm *binding=R(nat(0),unit());
 LpDataTerm *bindings[]={binding};
 LpDataTerm *term=ct(4,0,R(ct(3,0,nat(0)),s("card"),node(LP_TERM_BOOL_TRUE),seq(bindings,1),none(),none(),R(s(""),empty(),empty()),none(),none()));
 LpElementDecodeContext dc={0};LpElementValue *v=NULL;
 assert(lp_element_props_decode(&dc,term,&v));tf(term);
 LpDataTerm *pt=ct(5,0,unit());LpElementValue *policy=NULL;
 assert(lp_element_policy_decode(&dc,pt,&policy));tf(pt);
 LpReplyOp op={.kind=LP_OP_SET_ELEMENT,.id=1,.element=v,.value_write=policy};
 assert(lp_mirror_apply_op(m,&op,NULL,0));lp_element_value_free(v);lp_element_value_free(policy);
}
void windows_native_fixture(LpViewMirror *m) {
 lc_install(m,9,ct(3,5,R(s("runtime-test"),empty())),NULL,"native",NULL,0,0,0,false);
}
