#include "../lp2_wire_native.h"
#include "complete_element_fixture.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
static size_t calls,fail_at=SIZE_MAX;
void *lp_span_test_malloc(size_t n){return ++calls==fail_at?NULL:malloc(n);}
void *lp_span_test_calloc(size_t n,size_t z){return ++calls==fail_at?NULL:calloc(n,z);}
void *lp_span_test_realloc(void *p,size_t n){return ++calls==fail_at?NULL:realloc(p,n);}
void lp_span_test_free(void *p){free(p);}
int main(void){
 LpDataTerm *term=props(input(),none());LpElementValue *value=NULL;LpElementDecodeContext dc={0};assert(lp_element_props_decode(&dc,term,&value));tf(term);
 LpViewMirror src={0},dst={0};LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=1,.element=value};
 assert(lp_mirror_apply_op(&src,&op,NULL,0));op.id=2;assert(lp_mirror_apply_op(&dst,&op,NULL,0));
 calls=0;assert(lp_mirror_clone(&dst,&src,NULL,0));size_t clone_allocations=calls;
 lp_mirror_free(&dst);assert(lp_mirror_apply_op(&dst,&op,NULL,0));
 LpMirrorNode *original=lp_mirror_get(&dst,2);
 for(size_t i=1;i<=clone_allocations;i++){
  calls=0;fail_at=i;bool ok=lp_mirror_clone(&dst,&src,NULL,0);fail_at=SIZE_MAX;
  assert(!ok);assert(lp_mirror_get(&dst,2)==original);assert(!lp_mirror_get(&dst,1));
 }
 printf("PASS all %zu typed mirror clone allocation refusals preserve exact prior destination\n",clone_allocations);
 lp_mirror_free(&src);lp_mirror_free(&dst);lp_element_value_free(value);
 uint8_t code[1001];memset(code,8,1000);code[1000]=0;
 for(size_t i=1;i<=1003;i++){
  LpDataCode *out=NULL;calls=0;fail_at=i;
  bool ok=lp_data_code_decode(code,sizeof(code),&out,NULL,0);fail_at=SIZE_MAX;
  if(ok)lp_data_code_free(out);else assert(out==NULL);
 }
 puts("PASS clone transaction and deep code allocation failures");
}
