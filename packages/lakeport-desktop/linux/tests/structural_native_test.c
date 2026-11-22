/* Selector metadata and semantic DOM sibling tests; rendering is a separate gate. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static LpCssStylesheet read_sheet(const char *path) {
    LpCssStylesheet sheet={0};FILE *f=fopen(path,"rb");if(!f){CHECK(false,"open emitted fixture");return sheet;}
    fseek(f,0,SEEK_END);long size=ftell(f);rewind(f);uint8_t *bytes=malloc((size_t)size);
    if(!bytes || fread(bytes,1,(size_t)size,f)!=(size_t)size){fclose(f);free(bytes);CHECK(false,"read emitted fixture");return sheet;}
    fclose(f);char error[128];bool ok=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));
    if(!ok)fprintf(stderr,"%s: %s\n",path,error);
    CHECK(ok,"decode actual emitted fixture");free(bytes);return sheet;
}
static const char *custom(const LpComputedStyle *style,const char *name) {
    for(size_t i=0;i<style->custom.count;i++)if(!strcmp(style->custom.entries[i].key,name))return style->custom.entries[i].val;
    return NULL;
}
static bool matches(const char *selector,const LpStyleQueryNode *node) {
    char css[1024];snprintf(css,sizeof(css),"%s {color:#abcdef;}",selector);
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));
    bool result=sheet.rule_count==1 && lpcss_selector_matches(&sheet.rules[0],node);lpcss_stylesheet_free(&sheet);return result;
}
static void binary_fixture(LpByteBuf *b,uint16_t flags,uint8_t combinator,uint8_t kind,uint8_t negated,int32_t a,int32_t c) {
    lp_buf_init(b);lp_buf_push_u32(b,LPCSS_MAGIC);lp_buf_push_u16(b,1);lp_buf_push_u16(b,flags);
    lp_buf_push_u32(b,0);lp_buf_push_u32(b,1);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);
    lp_buf_push_u16(b,0xffff);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,0);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,combinator?2:1);
    for(int i=0;i<(combinator?2:1);i++) {
        lp_buf_push_u8(b,i?combinator:0);lp_buf_push_u8(b,LP_TAG_KIND_DIV);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);
        if(flags&4) {
            lp_buf_push_u8(b,i?0:1);
            if(!i){lp_buf_push_u8(b,kind);lp_buf_push_u8(b,negated);lp_buf_push_u32(b,(uint32_t)a);lp_buf_push_u32(b,(uint32_t)c);}
        }
    }
    lp_buf_push_u16(b,0);
}
static void binary_tests(void) {
    LpByteBuf bytes;LpCssStylesheet sheet;char error[128];
    binary_fixture(&bytes,4,0,LP_STRUCT_NTH_CHILD,1,INT32_MIN,INT32_MAX);
    CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,error,sizeof(error)),"flag4 structural record decodes");
    CHECK(sheet.rules[0].chain[0].structural_tests[0].a==INT32_MIN && sheet.rules[0].chain[0].structural_tests[0].b==INT32_MAX && sheet.rules[0].chain[0].structural_tests[0].negated,"signed i32 extremes and boolean negation survive decoding");
    lpcss_stylesheet_free(&sheet);
    for(size_t n=0;n<bytes.len;n++)CHECK(!lpcss_parse(bytes.data,n,&sheet,error,sizeof(error)),"every truncated structural fixture fails closed and frees allocations");
    lp_buf_free(&bytes);
    const struct {uint16_t flags;uint8_t comb,kind,neg;int32_t a,b;bool valid;} cases[]={
        {4,3,1,0,0,1,true},{4,4,1,0,0,1,true},{0,3,1,0,0,1,false},{0,4,1,0,0,1,false},
        {4,5,1,0,0,1,false},{4,0,0,0,0,1,false},{4,0,7,0,0,1,false},{4,0,1,2,0,1,false},
        {4,0,3,0,1,0,false},{4,0,3,0,0,1,false},{4,0,6,0,1,0,false},{4,0,6,0,0,0,true},
        {64,0,1,0,0,1,false},{0,0,1,0,0,1,true}};
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++) {
        binary_fixture(&bytes,cases[i].flags,cases[i].comb,cases[i].kind,cases[i].neg,cases[i].a,cases[i].b);
        bool parsed=lpcss_parse(bytes.data,bytes.len,&sheet,error,sizeof(error));CHECK(parsed==cases[i].valid,"structural kind/negation/only-coefficients/combinator/header contract");
        if(parsed)lpcss_stylesheet_free(&sheet);
        lp_buf_free(&bytes);
    }
}
typedef struct {
    LpStyleQueryNode parent,items[5],raw,pseudo;
    LpNodeStyle records[6];
    const LpStyleQueryNode *children[7];
    char *parent_classes[1],*first_classes[2],*item_classes[1];
} Tree;
static void tree_init(Tree *t) {
    memset(t,0,sizeof(*t));t->parent.tag_kind=LP_TAG_KIND_DIV;
    t->parent_classes[0]="parent";t->first_classes[0]="before";t->first_classes[1]="item";t->item_classes[0]="item";
    t->records[0].classes=t->parent_classes;t->records[0].class_count=1;t->parent.record=&t->records[0];
    int tags[]={LP_TAG_KIND_DIV,LP_TAG_KIND_SPAN,LP_TAG_KIND_DIV,LP_TAG_KIND_DIV,LP_TAG_KIND_BUTTON};
    for(int i=0;i<5;i++){t->items[i].tag_kind=tags[i];t->items[i].style_parent=&t->parent;t->records[i+1].classes=i?t->item_classes:t->first_classes;t->records[i+1].class_count=i?1:2;t->items[i].record=&t->records[i+1];}
    t->raw.tag_kind=LP_TAG_KIND_RAW_TEXT;t->raw.style_parent=&t->parent;
    t->pseudo.tag_kind=LP_TAG_KIND_DIV;t->pseudo.pseudo_flags=LP_PSEUDO_BEFORE;t->pseudo.style_parent=&t->parent;
    t->children[0]=&t->items[0];t->children[1]=&t->raw;t->children[2]=&t->pseudo;t->children[3]=&t->items[1];t->children[4]=&t->items[2];t->children[5]=&t->items[3];t->children[6]=&t->items[4];
    t->parent.children=t->children;t->parent.child_count=7;
}
static void semantic_tests(void) {
    Tree t;tree_init(&t);
    CHECK(matches(".item:first-child",&t.items[0]),"first-child excludes raw text and generated pseudo siblings");
    CHECK(matches(".item:last-child",&t.items[4]),"last-child counts actual ordered element siblings");
    CHECK(matches(".before + .item",&t.items[1]) && !matches(".before + .item",&t.items[2]),"adjacent sibling skips raw text/pseudo but does not skip other elements");
    CHECK(matches(".before ~ .item",&t.items[4]) && !matches(".item + .before",&t.items[0]),"general sibling searches preceding elements only");
    CHECK(matches(".parent > .item:nth-child(-n + 3)",&t.items[2]) && !matches(".item:nth-child(-n + 3)",&t.items[3]),"negative An+B has finite prefix semantics");
    CHECK(matches(".item:nth-of-type(2)",&t.items[2]) && matches(".item:nth-last-of-type(2)",&t.items[2]),"of-type indices count the target tag independently");
    CHECK(matches(".item:only-of-type",&t.items[1]) && !matches(".item:only-of-type",&t.items[0]),"only-of-type differs from only-child");
    CHECK(matches(".item:is(:first-child,:last-child)",&t.items[0]) && matches(".item:not(:first-child,:last-child)",&t.items[2]),"functional predicates compose structural branches");
    CHECK(matches(":where(.parent > :not(:last-child))",&t.items[3]) && !matches(":where(.parent > :not(:last-child))",&t.items[4]),"where and negation preserve child relation");
    LpStyleQueryNode orphan={0};orphan.tag_kind=LP_TAG_KIND_DIV;
    CHECK(matches(":first-child:last-child:only-child:first-of-type:last-of-type:only-of-type",&orphan),"known parentless element is a singleton under Selectors4");
    CHECK(!matches(":not(:first-child)",&orphan),"standalone singleton is not negated first-child");
    orphan.style_parent=&t.parent;
    CHECK(!matches(":not(:first-child)",&orphan),"known parent with absent membership never inverts into success");
    CHECK(!matches(":first-child",&t.raw) && !matches(":not(:first-child)",&t.raw),"raw text cannot become structural subject through negation");
    LpStyleQueryNode pseudo=t.items[0];pseudo.pseudo_flags=LP_PSEUDO_BEFORE;pseudo.style_parent=&t.items[0];pseudo.originating_element=&t.items[0];
    CHECK(matches(".parent > .item:first-child::before",&pseudo),"pseudo selector child axes and structural tests use explicit originating element");
    pseudo=t.items[1];pseudo.pseudo_flags=LP_PSEUDO_AFTER;pseudo.style_parent=&t.items[1];pseudo.originating_element=&t.items[1];
    CHECK(matches(".before + .item::after",&pseudo),"pseudo adjacent selector uses origin sibling axis");
    CHECK(matches(".item:is(:nth-child(2))::after",&pseudo),"pseudo functional structural predicate uses origin subject");
    pseudo.originating_element=NULL;CHECK(!matches(".item:first-child::after",&pseudo),"pseudo missing explicit origin does not guess from inherited record");
    LpCssStructuralTest test={LP_STRUCT_NTH_CHILD,false,1,INT32_MIN};LpCssCompound compound={0};compound.tag_match=LP_TAG_MATCH_ANY;compound.structural_tests=&test;compound.structural_test_count=1;LpCssRule rule={0};rule.chain=&compound;rule.chain_len=1;
    CHECK(lpcss_selector_matches(&rule,&t.items[0]),"An+B handles n beyond signed32 without overflow");
    test.a=INT32_MIN;test.b=1;CHECK(lpcss_selector_matches(&rule,&t.items[0]),"INT32_MIN coefficient handles zero n safely");
    test.a=INT32_MAX;test.b=INT32_MIN;CHECK(!lpcss_selector_matches(&rule,&t.items[0]),"extreme signed coefficients do not overflow matching");
    test.a=0;test.b=1;test.negated=true;CHECK(!lpcss_selector_matches(&rule,&t.items[0]) && lpcss_selector_matches(&rule,&t.items[1]),"wire-level negation applies exactly once");
    const int pairs[][2]={{-2,5},{-1,3},{0,0},{0,2},{1,0},{2,-1},{3,2},{-3,-1}};
    for(size_t p=0;p<sizeof(pairs)/sizeof(*pairs);p++)for(int i=0;i<5;i++) {
        test.a=pairs[p][0];test.b=pairs[p][1];test.negated=false;bool expected=false;
        for(int n=0;n<20;n++)if((int64_t)test.a*n+test.b==i+1)expected=true;
        CHECK(lpcss_selector_matches(&rule,&t.items[i])==expected,"bounded independent sequence oracle checks positive/negative/zero coefficients");
    }
    CHECK(!matches(":nth-child(2 n + 1)",&t.items[0]) && !matches(":nth-child(n + -1)",&t.items[0]) &&
          !matches(":nth-child(2147483648n + 1)",&t.items[0]),"malformed or out-of-range An+B text is not partially accepted");
    /* The recursive predicate extension documents64 branches (doc219).
     * Exercise both the admitted boundary and one excess branch. */
    char branches[1024]=":is(";
    for(unsigned i=0;i<64;i++)strcat(branches,i?",:first-child":":first-child");
    strcat(branches,")");
    CHECK(matches(branches,&t.items[0]),"documented64-branch boundary is admitted");
    branches[strlen(branches)-1]=0;strcat(branches,",:first-child)");
    CHECK(!matches(branches,&t.items[0]),"functional branch limit rejects65 alternatives instead of dropping them");
    const char *css=":where(.item:first-child){color:red}.item:is(:first-child,:last-child){color:blue}.item:checked{color:green}";
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));
    CHECK(sheet.rule_count==2 && sheet.rules[0].specificity==0 && sheet.rules[1].specificity==0x200,"where specificity stays zero and unsupported checked is not invented");lpcss_stylesheet_free(&sheet);
}
static void emitted_tests(const char *path) {
    LpCssStylesheet sheet=read_sheet(path);if(!sheet.rule_count)return;
    CHECK(sheet.rule_count==19 && sheet.prop_def_count==1,"actual fixture retains all structural rules and registration");
    Tree t;tree_init(&t);LpViewport vp=lp_viewport_make(800,600,1,1,false);
    const char *names[]={"--first","--last","--only","--odd","--even","--first-three","--reverse-odd","--first-type","--last-type","--only-type","--second-type","--reverse-second-type","--not-last","--middle","--space","--adjacent","--general"};
    for(int i=0;i<5;i++) {
        bool expected[]={i==0,i==4,false,i%2==0,i%2==1,i<3,i%2==0,i==0||i==1||i==4,i==1||i==3||i==4,i==1||i==4,i==2,i==2,i!=4,i>0&&i<4,i!=4,i==1,i>0};
        LpComputedStyle style;lpcss_cascade_compute(&sheet,&t.items[i],NULL,vp,&style);
        CHECK(style.color==0xff010203,"actual binary base colour applies");const char *registered=custom(&style,"--registered");CHECK(registered && !strcmp(registered,"retained"),"actual binary registered default survives selector metadata");
        for(size_t j=0;j<sizeof(names)/sizeof(*names);j++){const char *value=custom(&style,names[j]);CHECK(expected[j] ? value && !strcmp(value,"yes") : !value,names[j]);}
        CHECK(!custom(&style,"--printed-second"),"screen does not admit print structural rule");lp_computed_style_free(&style);
    }
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_PRINT);LpComputedStyle style;lpcss_cascade_compute(&sheet,&t.items[1],NULL,vp,&style);
    CHECK(custom(&style,"--printed-second")!=NULL,"print condition conjoins nth-child in actual binary");lp_computed_style_free(&style);
    LpStyleQueryNode singleton=t.items[0];singleton.style_parent=NULL;lpcss_cascade_compute(&sheet,&singleton,NULL,vp,&style);
    CHECK(custom(&style,"--only") && custom(&style,"--first") && custom(&style,"--last"),"actual binary parentless element has singleton structural markers");lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);
}
static void utility_test(const char *path) {
    LpCssStylesheet sheet=read_sheet(path);if(!sheet.rule_count)return;
    LpStyleQueryNode doc={0},parent={0},children[2]={{0}};doc.tag_kind=LP_TAG_KIND_DOCUMENT;parent.tag_kind=LP_TAG_KIND_DIV;parent.style_parent=&doc;
    char *classes[]={"space-x-4","divide-x-2"};LpNodeStyle record={0};record.classes=classes;record.class_count=2;parent.record=&record;
    const LpStyleQueryNode *roots[]={&parent},*siblings[]={&children[0],&children[1]};doc.children=roots;doc.child_count=1;parent.children=siblings;parent.child_count=2;
    for(int i=0;i<2;i++){children[i].tag_kind=LP_TAG_KIND_DIV;children[i].style_parent=&parent;}
    LpViewport vp=lp_viewport_make(800,600,1,1,false);LpComputedStyle root_style,parent_style,first,last;
    lpcss_cascade_compute(&sheet,&doc,NULL,vp,&root_style);lpcss_cascade_compute(&sheet,&parent,&root_style,vp,&parent_style);
    lpcss_cascade_compute(&sheet,&children[0],&parent_style,vp,&first);lpcss_cascade_compute(&sheet,&children[1],&parent_style,vp,&last);
    float first_margin=lp_len_resolve_or(first.margin_right,800,0),last_margin=lp_len_resolve_or(last.margin_right,800,0);
    printf("Tailwind utility values: first margin-right=%g border-right=%g; last margin-right=%g border-right=%g\n",first_margin,first.border_right,last_margin,last.border_right);
    CHECK(first_margin==16 && last_margin==0,"actual Tailwind space-x-4 contributes only before last child");
    CHECK(first.border_right==2 && last.border_right==0,"actual Tailwind divide-x-2 consumes logical width/style only before last child");
    lp_computed_style_free(&last);lp_computed_style_free(&first);lp_computed_style_free(&parent_style);lp_computed_style_free(&root_style);lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv){binary_tests();semantic_tests();if(argc>1)emitted_tests(argv[1]);if(argc>2)utility_test(argv[2]);printf("1..%d\n",checks);return failures?1:0;}
