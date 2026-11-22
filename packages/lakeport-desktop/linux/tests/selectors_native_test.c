/* Independent byte construction: no producer/parser used to validate new LPCS metadata. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void str(LpByteBuf *b,const char *s){lp_buf_push_u16(b,(uint16_t)strlen(s));lp_buf_push_bytes(b,(const uint8_t *)s,strlen(s));}
static void compound(LpByteBuf *b,uint16_t flags,uint8_t comb,uint8_t pseudo,int op,uint32_t name,uint32_t value,uint8_t af,uint8_t ns,uint8_t count,const LpByteBuf *preds) {
    lp_buf_push_u8(b,comb);lp_buf_push_u8(b,LP_TAG_MATCH_ANY);lp_buf_push_u8(b,pseudo);lp_buf_push_u8(b,0);lp_buf_push_u8(b,op>=0?1:0);
    if(op>=0){lp_buf_push_u32(b,name);lp_buf_push_u8(b,(uint8_t)op);lp_buf_push_u32(b,value);if(flags&32){lp_buf_push_u8(b,af);lp_buf_push_u8(b,ns);}}
    if(flags&4)lp_buf_push_u8(b,0);
    if(flags&32){lp_buf_push_u8(b,count);if(preds)lp_buf_push_bytes(b,preds->data,preds->len);}
}
static void branch(LpByteBuf *b,uint16_t flags,uint8_t kind,uint8_t branches,uint8_t leading,uint8_t pseudo) {
    lp_buf_push_u8(b,kind);lp_buf_push_u8(b,branches);for(uint8_t i=0;i<branches;i++){lp_buf_push_u8(b,leading);lp_buf_push_u8(b,1);compound(b,flags,0,pseudo,-1,0,0,0,0,0,NULL);}
}
static void fixture(LpByteBuf *b,uint16_t flags,int op,uint32_t name,uint32_t value,uint8_t af,uint8_t ns,uint8_t count,const LpByteBuf *preds) {
    lp_buf_init(b);lp_buf_push_u32(b,LPCSS_MAGIC);lp_buf_push_u16(b,1);lp_buf_push_u16(b,flags);lp_buf_push_u32(b,13);lp_buf_push_u32(b,1);lp_buf_push_u32(b,0);lp_buf_push_u32(b,(flags&1)?1:0);
    const char *strings[]={"","label","AbC","data-x","disabled","id","actual-id","É","é","--registered","*","red","color"};for(int i=0;i<13;i++)str(b,strings[i]);
    lp_buf_push_u16(b,0xffff);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,0);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,1);
    compound(b,flags,0,0,op,name,value,af,ns,count,preds);lp_buf_push_u16(b,1);lp_buf_push_u32(b,12);lp_buf_push_u32(b,11);lp_buf_push_u8(b,0);
    if(flags&1){lp_buf_push_u32(b,9);lp_buf_push_u32(b,10);lp_buf_push_u8(b,0);lp_buf_push_u32(b,11);}
    if(flags&2)lp_buf_push_u32(b,0);
    if(flags&16)lp_buf_push_u16(b,0);
}
static bool parse(const LpByteBuf *b,LpCssStylesheet *s){char error[128];return lpcss_parse(b->data,b->len,s,error,sizeof(error));}
static void nested(LpByteBuf *p,unsigned levels,bool has_outer,bool has_inner) {
    p->len=0;for(unsigned i=0;i<levels;i++){uint8_t kind=(has_outer&&i==0)||(has_inner&&i==levels-1)?4:1;lp_buf_push_u8(p,kind);lp_buf_push_u8(p,1);lp_buf_push_u8(p,kind==4?1:0);lp_buf_push_u8(p,1);compound(p,32,0,0,-1,0,0,0,0,i+1<levels?1:0,NULL);}
}
static void wire_tests(void) {
    LpByteBuf b,preds;lp_buf_init(&preds);branch(&preds,63,LP_PRED_IS,1,0,0);fixture(&b,63,-1,0,0,0,0,1,&preds);LpCssStylesheet sheet={0};
    CHECK(parse(&b,&sheet),"hand-encoded flag63 predicates+attrs+structural+registrations+media+supports decode");CHECK(sheet.rule_count==1&&sheet.prop_def_count==1&&sheet.rules[0].chain[0].pred_count==1,"all extension tables preserve independent ordering");lpcss_stylesheet_free(&sheet);
    for(size_t i=0;i<b.len;i++){char error[100];CHECK(!lpcss_parse(b.data,i,&sheet,error,sizeof(error)),"every truncated prefix rejects with recursive rollback");}lp_buf_free(&b);
    for(unsigned flags=0;flags<32;flags++){fixture(&b,(uint16_t)flags,1,1,2,0,0,0,NULL);CHECK(parse(&b,&sheet),"all legacy flag combinations retain exact previous compound layout");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);}
    for(int op=0;op<=6;op++)for(int af=0;af<=2;af++)for(int ns=0;ns<=1;ns++){fixture(&b,32,op,1,op?2:0,(uint8_t)af,(uint8_t)ns,0,NULL);bool expected=op||!af;bool ok=parse(&b,&sheet);CHECK(ok==expected,"attribute operator/case/namespace wire contract");if(ok)lpcss_stylesheet_free(&sheet);lp_buf_free(&b);}
    const struct{int op;uint32_t name,value;uint8_t af,ns;} bad[]={ {7,1,2,0,0},{1,13,2,0,0},{1,1,13,0,0},{1,0,2,0,0},{1,1,2,3,0},{1,1,2,0,2},{0,1,2,0,0} };
    for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++){fixture(&b,32,bad[i].op,bad[i].name,bad[i].value,bad[i].af,bad[i].ns,0,NULL);CHECK(!parse(&b,&sheet),"invalid attr operation/indices/empty name/flags/namespace/existence value reject");lp_buf_free(&b);}
    for(int kind=0;kind<=5;kind++)for(int leading=0;leading<=5;leading++){preds.len=0;branch(&preds,32,(uint8_t)kind,1,(uint8_t)leading,0);fixture(&b,32,-1,0,0,0,0,1,&preds);bool expected=kind>=1&&kind<=4&&(kind==4?(leading>=1&&leading<=4):leading==0);bool ok=parse(&b,&sheet);CHECK(ok==expected,"predicate kind and leading combinator validation");if(ok)lpcss_stylesheet_free(&sheet);lp_buf_free(&b);}
    for(int kind=1;kind<=4;kind++){preds.len=0;branch(&preds,32,(uint8_t)kind,0,0,0);fixture(&b,32,-1,0,0,0,0,1,&preds);bool ok=parse(&b,&sheet);CHECK(ok==(kind<=2),"only IS/WHERE permit zero branches");if(ok)lpcss_stylesheet_free(&sheet);lp_buf_free(&b);}
    preds.len=0;branch(&preds,40,1,1,0,LP_PSEUDO_PLACEHOLDER);fixture(&b,40,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"argument pseudo-elements reject");lp_buf_free(&b);
    preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,0);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"empty branch chain rejects");lp_buf_free(&b);
    preds.len=0;branch(&preds,32,1,65,0,0);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"65 branches reject");lp_buf_free(&b);
    preds.len=0;for(int i=0;i<33;i++)branch(&preds,32,1,0,0,0);fixture(&b,32,-1,0,0,0,0,33,&preds);CHECK(!parse(&b,&sheet),"33 predicates reject");lp_buf_free(&b);
    for(unsigned levels=16;levels<=17;levels++){nested(&preds,levels,false,false);fixture(&b,32,-1,0,0,0,0,1,&preds);bool ok=parse(&b,&sheet);CHECK(ok==(levels==16),"predicate depth16 accepts17 rejects");if(ok)lpcss_stylesheet_free(&sheet);lp_buf_free(&b);}
    nested(&preds,3,true,true);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"nested HAS through IS rejects");lp_buf_free(&b);
    for(unsigned last=63;last<=64;last++) {
        preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,64);
        for(unsigned branch_index=0;branch_index<64;branch_index++){unsigned len=branch_index==63?last:64;lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,(uint8_t)len);for(unsigned j=0;j<len;j++)compound(&preds,32,j?1:0,0,-1,0,0,0,0,0,NULL);}
        fixture(&b,32,-1,0,0,0,0,1,&preds);bool ok=parse(&b,&sheet);CHECK(ok==(last==63),"compound node budget4096 accepts4097 rejects");if(ok)lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    }
    preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,255);for(unsigned j=0;j<255;j++)compound(&preds,32,j?1:0,0,-1,0,0,0,0,0,NULL);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(parse(&b,&sheet),"255-compound argument chain accepts");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    preds.len=0;for(int j=0;j<32;j++)branch(&preds,32,1,0,0,0);fixture(&b,32,-1,0,0,0,0,32,&preds);CHECK(parse(&b,&sheet),"32 predicates accept");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,1);compound(&preds,32,0,0,1,13,2,0,0,0,NULL);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"recursive attribute string index validation rejects");lp_buf_free(&b);
    preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,LP_TAG_MATCH_ANY);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,1);lp_buf_push_u32(&preds,13);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,0);fixture(&b,32,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"recursive class string index validation rejects");lp_buf_free(&b);
    preds.len=0;lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,LP_TAG_MATCH_ANY);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,1);lp_buf_push_u8(&preds,0);lp_buf_push_u8(&preds,0);lp_buf_push_u32(&preds,0);lp_buf_push_u32(&preds,0);lp_buf_push_u8(&preds,0);fixture(&b,36,-1,0,0,0,0,1,&preds);CHECK(!parse(&b,&sheet),"recursive structural kind validation rejects");lp_buf_free(&b);
    fixture(&b,32,1,1,2,0,0,0,NULL);for(size_t i=24;i+5<b.len;i++)if(!memcmp(b.data+i,"label",5)){b.data[i+2]=0;break;}char nul_error[100];CHECK(!lpcss_parse(b.data,b.len,&sheet,nul_error,sizeof(nul_error))&&strstr(nul_error,"unsupportedNul"),"NUL LPCS strings explicitly refused before selector names/values lose length");lp_buf_free(&b);
    fixture(&b,64,-1,0,0,0,0,0,NULL);CHECK(!parse(&b,&sheet),"unknown capability64 rejects");lp_buf_free(&b);lp_buf_free(&preds);
}
static LpAttributeAvailability attrs(const LpStyleQueryNode *node,const char *name,const char **value,size_t *length,void *ctx){(void)node;(void)ctx;if(!strcmp(name,"id")){*value="actual-id";*length=9;return LP_ATTRIBUTE_PRESENT;}if(!strcmp(name,"title")){static const char span[]={'f','o','o',0,'b','a','r'};*value=span;*length=sizeof(span);return LP_ATTRIBUTE_PRESENT;}if(!strcmp(name,"unspanned")){*value="foo";return LP_ATTRIBUTE_PRESENT;}if(!strcmp(name,"hidden"))return LP_ATTRIBUTE_ABSENT;return LP_ATTRIBUTE_UNKNOWN;}
static LpSelectorResult match(const char *selector,const LpStyleQueryNode *node){char css[2048];snprintf(css,sizeof(css),"%s{color:red;}",selector);LpCssStylesheet s={0};lpcss_supplement_from_css(&s,css,strlen(css));LpSelectorResult r=s.rule_count?lpcss_selector_evaluate(&s.rules[0],node):LP_SELECTOR_UNKNOWN;lpcss_stylesheet_free(&s);return r;}
static void match_tests(void) {
    char *classes[]={"item","known"};LpKeyVal data[]={{"label","AbC foo-bar one\ttwo"},{"data-x","yes"},{"É","É"},{"vertical","one\vtwo"}};LpNodeStyle record={0};record.classes=classes;record.class_count=2;record.attrs=data;record.attr_count=4;
    LpStyleQueryNode n={0};n.tag_kind=LP_TAG_KIND_DIV;n.record=&record;
    const struct{const char *s;LpSelectorResult r;} rows[]={
      {"[DATA-LABEL^='abc' i]",LP_SELECTOR_TRUE},{"[data-label^='abc' s]",LP_SELECTOR_FALSE},{"[data-label~='two']",LP_SELECTOR_TRUE},{"[data-label~='']",LP_SELECTOR_FALSE},{"[data-label~='one two']",LP_SELECTOR_FALSE},
      {"[data-label*='foo']",LP_SELECTOR_TRUE},{"[data-label$='two']",LP_SELECTOR_TRUE},{"[data-label^='']",LP_SELECTOR_FALSE},{"[data-label$='']",LP_SELECTOR_FALSE},{"[data-label*='']",LP_SELECTOR_FALSE},
      {"[data-data-x=yes]",LP_SELECTOR_TRUE},{"[data-x]",LP_SELECTOR_FALSE},{"[data-É='é' i]",LP_SELECTOR_FALSE},{"[data-é]",LP_SELECTOR_FALSE},{"[data-vertical~=two]",LP_SELECTOR_FALSE},
      {":not([aria-hidden])",LP_SELECTOR_UNKNOWN},{":is([aria-hidden],.known)",LP_SELECTOR_TRUE},{":is(.known,[aria-hidden])",LP_SELECTOR_TRUE},{":not([aria-hidden],.known)",LP_SELECTOR_FALSE},{":not(.known,[aria-hidden])",LP_SELECTOR_FALSE},{":where()",LP_SELECTOR_FALSE},{":is()",LP_SELECTOR_FALSE},{":not(:is())",LP_SELECTOR_TRUE},{":not(:where())",LP_SELECTOR_TRUE}};
    for(size_t i=0;i<sizeof(rows)/sizeof(*rows);i++)CHECK(match(rows[i].s,&n)==rows[i].r,rows[i].s);
    CHECK(match(":is(.known,:indeterminate)",&n)==LP_SELECTOR_UNKNOWN,"valid unimplemented forgiving branch is diagnosed and whole selector gated, never silently dropped");
    CHECK(match(":not(:indeterminate)",&n)==LP_SELECTOR_UNKNOWN,"valid unimplemented NOT atom is diagnosed and withheld");
    n.child_count=1;n.children=NULL;CHECK(match(":not(:has(.item))",&n)==LP_SELECTOR_UNKNOWN,"NOT missing child context cannot become empty-subtree success");CHECK(match(":is(:not(:has(.item)),.known)",&n)==LP_SELECTOR_TRUE&&match(":is(.known,:not(:has(.item)))",&n)==LP_SELECTOR_TRUE,"known branch dominates missing child context in either order");n.child_count=0;
    n.standard_attribute_query=attrs;CHECK(match("#actual-id",&n)==LP_SELECTOR_TRUE,"ID uses real standard-attribute callback");CHECK(match(":not([hidden])",&n)==LP_SELECTOR_TRUE,"known absent standard attribute negates true");CHECK(match("[data-id]",&n)==LP_SELECTOR_FALSE,"standard attributes never tunnel into data namespace");
    CHECK(match("[title=foo]",&n)==LP_SELECTOR_FALSE&&match("[title$=bar]",&n)==LP_SELECTOR_TRUE&&match("[title~=foo]",&n)==LP_SELECTOR_FALSE,"standard callback compares explicit foo-NUL-bar span without truncating or treating NUL as whitespace");
    CHECK(match(":not([unspanned=foo])",&n)==LP_SELECTOR_UNKNOWN,"standard provider missing explicit length cannot become true through NOT");
    n.disabled_attribute_known=true;n.disabled_attribute_present=true;CHECK(match("[disabled]",&n)==LP_SELECTOR_TRUE,"actual disabled control source known present");n.disabled_attribute_present=false;CHECK(match(":not([disabled])",&n)==LP_SELECTOR_TRUE,"actual enabled control source known absent");
    LpStyleQueryNode parent={0};parent.tag_kind=LP_TAG_KIND_DIV;n.style_parent=&parent;CHECK(match(":is(:first-child,.known)",&n)==LP_SELECTOR_TRUE,"known true branch dominates inconsistent sibling context");CHECK(match(":is(.known,:first-child)",&n)==LP_SELECTOR_TRUE,"branch order independent with missing structural context");CHECK(match(":not(:first-child)",&n)==LP_SELECTOR_UNKNOWN,"NOT missing sibling membership cannot become true");
    LpStyleQueryNode peer={0},leaf={0},raw={0},pseudo={0};peer.tag_kind=LP_TAG_KIND_DIV;leaf.tag_kind=LP_TAG_KIND_SPAN;raw.tag_kind=LP_TAG_KIND_RAW_TEXT;pseudo.tag_kind=LP_TAG_KIND_DIV;pseudo.pseudo_flags=LP_PSEUDO_BEFORE;peer.record=&record;leaf.record=&record;
    const LpStyleQueryNode *siblings[]={&n,&raw,&pseudo,&peer};parent.children=siblings;parent.child_count=4;peer.style_parent=&parent;raw.style_parent=&parent;pseudo.style_parent=&parent;const LpStyleQueryNode *descendants[]={&leaf};peer.children=descendants;peer.child_count=1;leaf.style_parent=&peer;
    CHECK(match(":has(+ .item)",&n)==LP_SELECTOR_TRUE,"HAS adjacent skips text and generated nodes");CHECK(match(":has(+ .item > span.known)",&n)==LP_SELECTOR_TRUE,"HAS adjacent-relative descends later sibling");CHECK(match(":has(~ .item span)",&n)==LP_SELECTOR_TRUE,"HAS general sibling relative descendant semantics");CHECK(match(":has(+ span)",&n)==LP_SELECTOR_FALSE,"HAS adjacent does not treat later descendant as direct sibling");CHECK(match(":has(> span)",&peer)==LP_SELECTOR_TRUE,"HAS child relation");CHECK(match(":has(span)",&peer)==LP_SELECTOR_TRUE,"HAS descendant relation");
    LpStyleQueryNode origin=n;origin.style_parent=&parent;const LpStyleQueryNode *real[]={&origin,&peer};parent.children=real;parent.child_count=2;LpStyleQueryNode before=origin;before.pseudo_flags=LP_PSEUDO_BEFORE;before.style_parent=&origin;before.originating_element=&origin;
    CHECK(match(".item:is(:first-child)::before",&before)==LP_SELECTOR_TRUE,"logical and structural argument uses originating element");
}
int main(void){wire_tests();match_tests();printf("1..%d\n",checks);return failures?1:0;}
