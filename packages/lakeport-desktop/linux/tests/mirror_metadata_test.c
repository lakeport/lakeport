#include "../lp2_wire_native.h"
#include "complete_element_fixture.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
static bool decode(uint32_t *n,size_t count,LpReplyMessage *m) {
 uint32_t h[18]={3,0,42,1,1,1,1,1,2,0,0,0,0,0,0,0,1,0};
 uint32_t app[]={1,3,0x620061};
 LpRawRecord r[]={{.tag=LP_TAG_HEADER,.numbers=h,.num_count=18},
 {.tag=LP_TAG_METADATA,.numbers=n,.num_count=count},
 {.tag=LP_TAG_APP_INFO,.numbers=app,.num_count=3}};
 LpByteBuf b={0};assert(lp_raw_encode(3,r,3,&b));
 bool ok=lp_reply2_decode(b.data,b.len,m,NULL,0);lp_buf_free(&b);return ok;
}
int main(void) {
 LpViewMirror a={0},b={0};
 LpDataTerm *input_term=ct(4,0,R(ct(3,2,R(strn("c\0d",3),unit(),some(s("")),s(""),nat(0))),strn("a\0b",3),node(LP_TERM_BOOL_TRUE),empty(),none(),none(),R(s(""),empty(),empty()),none(),none()));
 LpDataTerm *div_term=props(ct(3,0,nat(0)),none());
 LpElementValue *input_props=NULL,*div_props=NULL;LpElementDecodeContext setup={0};
 assert(lp_element_props_decode(&setup,input_term,&input_props));assert(lp_element_props_decode(&setup,div_term,&div_props));tf(input_term);tf(div_term);
 LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=3,.element=input_props};
 assert(lp_mirror_apply_op(&a,&op,NULL,0));
 LpReplyOp group={.kind=LP_OP_CREATE_ELEMENT,.id=9,.element=div_props},place={.kind=LP_OP_PLACE,.id=3,.has_parent=true,.parent=9};
 assert(lp_mirror_apply_op(&a,&group,NULL,0));assert(lp_mirror_apply_op(&a,&place,NULL,0));
 LpDataTerm *attrs[]={pair(s("role"),s("input"))};
 LpDataTerm *term=ct(4,0,R(ct(3,0,nat(0)),s("group"),node(LP_TERM_BOOL_TRUE),empty(),none(),none(),
   R(s("x"),empty(),seq(attrs,1)),none(),none()));
 LpElementValue *element=NULL;LpElementDecodeContext ctx={0};
 assert(lp_element_props_decode(&ctx,term,&element));
 LpReplyOp generic={.kind=LP_OP_CREATE_ELEMENT,.id=5,.element=element};
 assert(lp_mirror_apply_op(&a,&generic,NULL,0));lp_element_value_free(element);tf(term);
 LpMirrorNode *source=lp_mirror_get(&a,5);assert(source->style);
 assert(lp_mirror_clone(&b,&a,NULL,0));
 LpMirrorNode *n=lp_mirror_get(&b,3);assert(n&&n->error&&n->error_len==0);
 LpMirrorNode *projected=lp_mirror_get(&b,5);
 assert(projected->element!=source->element&&projected->style!=source->style);
 assert(projected->style->class_name!=source->style->class_name&&!strcmp(projected->style->class_name,"x"));
 assert(projected->style->attrs[0].val!=source->style->attrs[0].val&&!strcmp(projected->style->attrs[0].val,"input"));
 assert(lp_mirror_get(&b,9)->child_count==1&&lp_mirror_get(&b,9)->children[0]==3);
 assert(n->label_len==3&&!memcmp(n->label,"a\0b",3)&&n->label!=lp_mirror_get(&a,3)->label);
 LpReplyOp ops[]={{.kind=LP_OP_CREATE_ELEMENT,.id=4,.element=div_props},{.kind=LP_OP_PLACE,.id=4,.has_parent=true,.parent=999}};
 LpReplyMessage r={.ops=ops,.op_count=2};
 assert(!lp_mirror_install_reply(&b,&r,false,NULL,0));assert(lp_mirror_get(&b,3)==n&&!lp_mirror_get(&b,4));
 assert(!lp_mirror_install_reply(&b,&r,true,NULL,0));assert(lp_mirror_get(&b,3)==n);
 assert(!lp_mirror_clone(&b,&b,NULL,0));
 r.op_count=1;assert(lp_mirror_install_reply(&b,&r,true,NULL,0));assert(!lp_mirror_get(&b,3)&&lp_mirror_get(&b,4));
 lp_mirror_free(&a);lp_mirror_free(&b);lp_element_value_free(input_props);lp_element_value_free(div_props);
 uint32_t meta[16]={0};LpReplyMessage m;
 assert(decode(meta,15,&m));assert(m.has_metadata&&m.has_app_info&&m.app_info.mode==1&&m.app_info.descriptor_len==3&&!memcmp(m.app_info.descriptor,"a\0b",3));lp_reply2_free(&m);
 for(unsigned i=3;i<15;i++){meta[i]=1;assert(!decode(meta,15,&m));meta[i]=0;}
 meta[0]=1;meta[1]=2;assert(decode(meta,15,&m));assert(m.metadata.legacy==2);lp_reply2_free(&m);
 meta[1]=3;assert(!decode(meta,15,&m));
 memset(meta,0,sizeof(meta));meta[2]=1;
 for(unsigned c=0;c<8;c++){meta[3]=c;meta[4]=(c==0?8:c==1?9:0);assert(decode(meta,15,&m));lp_reply2_free(&m);meta[4]++;assert(!decode(meta,15,&m));}
 meta[3]=0;meta[4]=0;meta[6]=2;meta[13]=99;assert(decode(meta,15,&m));assert(m.metadata.diagnostic.tentative_index==99);lp_reply2_free(&m);
 meta[6]=1;meta[13]=0;meta[14]=1;meta[15]=0;assert(decode(meta,16,&m));assert(m.metadata.diagnostic.old_live.output_code->tag==LP_CODE_UNIT);lp_reply2_free(&m);
 meta[15]=0x100;assert(!decode(meta,16,&m));meta[15]=12;assert(!decode(meta,16,&m));
 uint32_t deepmeta[32]={0};deepmeta[2]=1;deepmeta[6]=1;
 deepmeta[7]=12;deepmeta[8]=13;deepmeta[9]=14;deepmeta[10]=15;deepmeta[11]=16;deepmeta[12]=17;
 deepmeta[14]=65;for(size_t j=15;j<31;j++)deepmeta[j]=0x08080808;
 assert(decode(deepmeta,32,&m));
 assert(m.metadata.diagnostic.old_live.generation==17);
 LpDataCode *walk=m.metadata.diagnostic.old_live.output_code;
 for(int j=0;j<64;j++){assert(walk->tag==LP_CODE_LIST);walk=walk->a;}
 assert(walk->tag==LP_CODE_UNIT);lp_reply2_free(&m);
 size_t depth=100000;uint8_t *code=malloc(depth+1);assert(code);memset(code,8,depth);code[depth]=0;
 LpDataCode *out=NULL;assert(lp_data_code_decode(code,depth+1,&out,NULL,0));lp_data_code_free(out);
 for(size_t j=1;j<depth;j*=2)assert(!lp_data_code_decode(code,j,&out,NULL,0));
 free(code);
 uint8_t named[205]={11,200,0,0,0};memset(named+5,255,200);
 assert(lp_data_code_decode(named,sizeof(named),&out,NULL,0));assert(out->named_bytes_len==200);lp_data_code_free(out);
 named[204]=0;assert(!lp_data_code_decode(named,sizeof(named),&out,NULL,0));
 puts("PASS mirror transactions, spans, exact metadata, binary app info, iterative deep/wide code");
}
