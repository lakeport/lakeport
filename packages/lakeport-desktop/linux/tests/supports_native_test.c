/* Independent hand-encoded LPCS supports decoder, Kleene algebra and real cascade tests. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void str(LpByteBuf *b,const char *s){lp_buf_push_u16(b,(uint16_t)strlen(s));lp_buf_push_bytes(b,(const uint8_t *)s,strlen(s));}
static void f32(LpByteBuf *b,float f){uint32_t n;memcpy(&n,&f,4);lp_buf_push_u32(b,n);}
static void atom(LpByteBuf *b,uint8_t op,uint32_t prop,uint32_t value){lp_buf_push_u8(b,op);if(op==1||op==5||op==6)lp_buf_push_u32(b,prop);if(op==1)lp_buf_push_u32(b,value);}
static void fixture(LpByteBuf *b,uint16_t flags,const LpByteBuf *ops,uint16_t count) {
    lp_buf_init(b);lp_buf_push_u32(b,LPCSS_MAGIC);lp_buf_push_u16(b,1);lp_buf_push_u16(b,flags);lp_buf_push_u32(b,11);lp_buf_push_u32(b,1);lp_buf_push_u32(b,1);lp_buf_push_u32(b,(flags&1)?1:0);
    const char *strings[]={"color","red","display","flex","-webkit-appearance","-apple-pay-button","selector(.x)","--registered","*","blue",""};
    for(size_t i=0;i<11;i++)str(b,strings[i]);
    lp_buf_push_u16(b,0xffff);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);lp_buf_push_u8(b,0);f32(b,0);f32(b,0);lp_buf_push_u8(b,1);
    lp_buf_push_u8(b,0);lp_buf_push_u8(b,0xff);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);if(flags&4)lp_buf_push_u8(b,0);
    lp_buf_push_u16(b,1);lp_buf_push_u32(b,0);lp_buf_push_u32(b,1);lp_buf_push_u8(b,0);
    lp_buf_push_u32(b,6);lp_buf_push_u16(b,1);f32(b,0);lp_buf_push_u16(b,0);
    if(flags&1){lp_buf_push_u32(b,7);lp_buf_push_u32(b,8);lp_buf_push_u8(b,0);lp_buf_push_u32(b,9);}
    if(flags&2)lp_buf_push_u32(b,LP_MEDIA_REQ_SCREEN);
    if(flags&16){lp_buf_push_u16(b,count);if(ops)lp_buf_push_bytes(b,ops->data,ops->len);}
}
static bool parse(const LpByteBuf *b,LpCssStylesheet *sheet){char error[128];return lpcss_parse(b->data,b->len,sheet,error,sizeof(error));}
static void wire_tests(void) {
    LpByteBuf ops,b;lp_buf_init(&ops);atom(&ops,1,2,3);fixture(&b,31,&ops,1);LpCssStylesheet sheet;
    CHECK(parse(&b,&sheet),"hand-encoded flag31 file decodes supports after keyframes, registrations and media");
    CHECK(sheet.prop_def_count==1 && sheet.keyframes_count==1 && sheet.rules[0].media_requirements==LP_MEDIA_REQ_SCREEN && sheet.rules[0].supports_count==1,"extension tables remain independent and correctly ordered");
    CHECK(lpcss_supports_evaluate(&sheet.rules[0])==LP_SUPPORTS_TRUE,"actual decoded declaration support evaluates true");
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;LpComputedStyle style;LpViewport vp=lp_viewport_make(800,600,1,1,false);
    lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);CHECK(style.color==0xffff0000,"true supports condition admits actual native cascade");lp_computed_style_free(&style);
    sheet.rules[0].supports[0].opcode=5;CHECK(lpcss_supports_evaluate(&sheet.rules[0])==LP_SUPPORTS_UNKNOWN,"opaque query retains unknown");
    lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);CHECK(style.color!=0xffff0000,"unknown condition withholds real declarations");lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);
    for(size_t n=0;n<b.len;n++){char error[80];CHECK(!lpcss_parse(b.data,n,&sheet,error,sizeof(error)),"all truncated extensions reject and safely roll back");}lp_buf_free(&b);
    for(unsigned flags=0;flags<16;flags++){fixture(&b,(uint16_t)flags,NULL,0);bool ok=parse(&b,&sheet);CHECK(ok,"legacy files decode without a supports table");if(ok){CHECK(lpcss_supports_evaluate(&sheet.rules[0])==LP_SUPPORTS_TRUE,"legacy empty supports is unconditional");lpcss_stylesheet_free(&sheet);}lp_buf_free(&b);}
    fixture(&b,64,NULL,0);CHECK(!parse(&b,&sheet),"unknown header capability rejects");lp_buf_free(&b);
    const struct{uint8_t opcode;uint32_t a,b;uint16_t count;} bad[]={ {7,0,0,1},{0,0,0,1},{1,11,3,1},{1,2,11,1},{5,11,0,1},{6,11,0,1},{1,10,3,1},{5,10,0,1},{6,10,0,1},{2,0,0,1},{3,0,0,1},{4,0,0,1} };
    for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++){ops.len=0;atom(&ops,bad[i].opcode,bad[i].a,bad[i].b);fixture(&b,16,&ops,bad[i].count);CHECK(!parse(&b,&sheet),"bad opcode/index/operand count rejects");lp_buf_free(&b);}
    ops.len=0;atom(&ops,1,7,10);fixture(&b,16,&ops,1);CHECK(parse(&b,&sheet),"empty declaration value remains valid wire data");CHECK(lpcss_supports_evaluate(&sheet.rules[0])==LP_SUPPORTS_TRUE,"decoded empty custom property query true");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    ops.len=0;atom(&ops,6,6,0);atom(&ops,6,6,0);fixture(&b,16,&ops,2);CHECK(!parse(&b,&sheet),"multiple final stack results reject");lp_buf_free(&b);
    ops.len=0;for(int i=0;i<65;i++)atom(&ops,6,6,0);fixture(&b,16,&ops,65);CHECK(!parse(&b,&sheet),"stack depth65 rejects");lp_buf_free(&b);
    ops.len=0;for(int i=0;i<64;i++)atom(&ops,6,6,0);for(int i=0;i<63;i++)atom(&ops,4,0,0);fixture(&b,16,&ops,127);CHECK(parse(&b,&sheet),"stack depth64 accepts");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    ops.len=0;atom(&ops,6,6,0);for(int i=0;i<255;i++)atom(&ops,2,0,0);fixture(&b,16,&ops,256);CHECK(parse(&b,&sheet),"program256 instructions accepts");lpcss_stylesheet_free(&sheet);lp_buf_free(&b);
    fixture(&b,16,&ops,257);CHECK(!parse(&b,&sheet),"program257 instructions rejects");lp_buf_free(&b);
    fixture(&b,16,NULL,0);CHECK(parse(&b,&sheet),"empty program valid");CHECK(lpcss_supports_evaluate(&sheet.rules[0])==LP_SUPPORTS_TRUE,"empty program true");lpcss_stylesheet_free(&sheet);lp_buf_push_u8(&b,0);CHECK(!parse(&b,&sheet),"extra trailing byte rejects");lp_buf_free(&b);lp_buf_free(&ops);
}
static LpCssSupportsInstruction state(int i){LpCssSupportsInstruction op={0};op.opcode=i==2?5:1;op.property=i==0?"margin-trim":"display";op.value=i==0?"block":"flex";return op;}
static void algebra(void) {
    LpCssSupportsInstruction ops[3];LpCssRule r={0};r.supports=ops;
    for(int a=0;a<3;a++){ops[0]=state(a);ops[1]=(LpCssSupportsInstruction){2,NULL,NULL};r.supports_count=2;CHECK((int)lpcss_supports_evaluate(&r)==(a==2?2:!a),"NOT preserves unknown and inverts only known states");
      for(int b=0;b<3;b++)for(int op=3;op<=4;op++){ops[0]=state(a);ops[1]=state(b);ops[2]=(LpCssSupportsInstruction){(uint8_t)op,NULL,NULL};r.supports_count=3;
        int expect=op==3?((a==0||b==0)?0:((a==1&&b==1)?1:2)):((a==1||b==1)?1:((a==0&&b==0)?0:2));CHECK((int)lpcss_supports_evaluate(&r)==expect,"complete Kleene AND/OR truth table");}}
    const char *props[]={"color","display","width"},*values[]={"not-a-color","invented","20zz"};
    for(int i=0;i<3;i++){ops[0]=(LpCssSupportsInstruction){1,props[i],values[i]};ops[1]=(LpCssSupportsInstruction){2,NULL,NULL};r.supports_count=2;CHECK(lpcss_supports_evaluate(&r)==LP_SUPPORTS_TRUE,"NOT definite invalid property value enables fallback");}
    ops[0]=(LpCssSupportsInstruction){6,"future(foo)",NULL};ops[1]=(LpCssSupportsInstruction){2,NULL,NULL};r.supports_count=2;CHECK(lpcss_supports_evaluate(&r)==LP_SUPPORTS_TRUE,"general-enclosed is defined false, negation true");
}
static void declarations(void) {
    const struct{const char *p,*v;LpSupportsResult expected;} rows[]={
      {"--empty","",LP_SUPPORTS_TRUE},{"--x","var(--value)",LP_SUPPORTS_TRUE},{"--x","(unclosed",LP_SUPPORTS_FALSE},{"--x","red!important",LP_SUPPORTS_FALSE},{"display","flex",LP_SUPPORTS_TRUE},{"display","grid",LP_SUPPORTS_TRUE},{"width","20zz",LP_SUPPORTS_FALSE},{"width","20cqw",LP_SUPPORTS_TRUE},{"width","20rlh",LP_SUPPORTS_UNKNOWN},{"width","fit-content(nonsense)",LP_SUPPORTS_UNKNOWN},{"font-weight","calc(600)",LP_SUPPORTS_UNKNOWN},{"line-height","calc(1.2 + .3)",LP_SUPPORTS_TRUE},{"display","bogus",LP_SUPPORTS_FALSE},{"display","table",LP_SUPPORTS_TRUE},{"display","ruby",LP_SUPPORTS_TRUE},{"color","not-a-color",LP_SUPPORTS_FALSE},{"color","CanvasText",LP_SUPPORTS_UNKNOWN},{"opacity","calc(.2 + .3)",LP_SUPPORTS_TRUE},{"opacity","50%",LP_SUPPORTS_TRUE},{"flex-grow","-1",LP_SUPPORTS_FALSE},{"line-height","-1",LP_SUPPORTS_FALSE},
      {"width","calc(10px + 20%)",LP_SUPPORTS_TRUE},{"padding","1px 2px",LP_SUPPORTS_TRUE},{"padding","min-content",LP_SUPPORTS_UNKNOWN},{"font-size","min-content",LP_SUPPORTS_UNKNOWN},
      {"font-weight","600",LP_SUPPORTS_TRUE},{"color","oklch(.7 .15 180)",LP_SUPPORTS_TRUE},{"color","color-mix(in lab,red,red)",LP_SUPPORTS_TRUE},
      {"color","color-mix(in lch longer hue,red,blue)",LP_SUPPORTS_TRUE},{"color","rgb(from red r g b)",LP_SUPPORTS_TRUE},
      {"color","oklch(from #3b82f6 calc(l + 0.1) c h)",LP_SUPPORTS_TRUE},{"color","rgb(from red h s l)",LP_SUPPORTS_FALSE},
      {"-webkit-appearance","-apple-pay-button",LP_SUPPORTS_FALSE},{"contain-intrinsic-size","auto 1px",LP_SUPPORTS_TRUE},{"-webkit-hyphens","none",LP_SUPPORTS_TRUE},
      {"margin-trim","block",LP_SUPPORTS_FALSE},{"-moz-orient","inline",LP_SUPPORTS_FALSE},{"does-not-exist","yes",LP_SUPPORTS_FALSE},{"transform","perspective(10px)",LP_SUPPORTS_TRUE},{"transform","perspective(-10px)",LP_SUPPORTS_FALSE}};
    for(size_t i=0;i<sizeof(rows)/sizeof(*rows);i++)CHECK(lpcss_supports_declaration(rows[i].p,rows[i].v)==rows[i].expected,"capability requires actual property and value evidence");
    const char *css="div{color:blue;}@supports(display:flex){div{color:red;}}";LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));CHECK(sheet.rule_count==1,"direct-CSS incomplete supports is diagnosed and guarded body never hoisted");lpcss_stylesheet_free(&sheet);
}
static void color_reference(const char *path) {
    size_t length=0;char *json=jm_read_file(path,&length);char error[128];JmVal *root=json?jm_parse(json,length,error,sizeof(error)):NULL;free(json);
    const JmVal *rows=jm_get(jm_get(root,"colorMix"),"colors");CHECK(rows&&rows->type==JM_ARRAY&&rows->count==12,"load independent12-case browser sRGB unorm8 reference");
    if(rows&&rows->type==JM_ARRAY)for(size_t i=0;i<rows->count;i++) {
        const char *value=jm_get_str(rows->items[i],"value");const JmVal *rgba=jm_get(rows->items[i],"rgba");LpColor got=0;
        bool ok=value&&rgba&&rgba->type==JM_ARRAY&&rgba->count==4&&lpcss_parse_color(value,0xff123456,&got);int delta=0;
        if(ok)for(int c=0;c<4;c++){int shift=c==3?24:16-c*8;int d=abs((int)((got>>shift)&255)-(int)rgba->items[c]->num);if(d>delta)delta=d;}
        printf("# browser mix %zu %s native=%08x maxChannelDelta=%d fixedTolerance=1\n",i,value?value:"",got,delta);
        CHECK(ok&&delta<=1,"Lab/LCH mix agrees with independent browser at fixed channel tolerance1");
    }
    jm_free(root);
}
static const char *custom_value(const LpComputedStyle *style,const char *name) {
    for(size_t i=0;i<style->custom.count;i++)if(!strcmp(style->custom.entries[i].key,name))return style->custom.entries[i].val;
    return NULL;
}
static void emitted_fixture(const char *path) {
    size_t length=0;char *bytes=jm_read_file(path,&length);LpCssStylesheet sheet={0};char error[128];
    bool ok=bytes&&lpcss_parse((const uint8_t *)bytes,length,&sheet,error,sizeof(error));free(bytes);CHECK(ok,"decode actual Lean-emitted supports fixture");if(!ok)return;
    CHECK(sheet.prop_def_count==1 && sheet.has_placeholder_rules && sheet.rule_count>=18,"actual fixture composes registration/supports/media/structural/placeholder tables");
    char *classes[]={"probe"};LpKeyVal vars[]={{"--registered","red"}};LpNodeStyle record={0};record.classes=classes;record.class_count=1;record.vars=vars;record.var_count=1;
    LpStyleQueryNode owner={0};owner.tag_kind=LP_TAG_KIND_INPUT;owner.record=&record;owner.pseudo_flags=LP_PSEUDO_HOVER;
    LpViewport vp=lp_viewport_make(800,600,1,1,false);LpComputedStyle body;lpcss_cascade_compute(&sheet,&owner,NULL,vp,&body);
    const char *yes[]={"--baseline","--oklch","--lab","--and","--not","--or","--nested","--empty-custom","--not-future","--true-or-opaque"};
    for(size_t i=0;i<sizeof(yes)/sizeof(*yes);i++)CHECK(custom_value(&body,yes[i])&&!strcmp(custom_value(&body,yes[i]),"yes"),yes[i]);
    const char *no[]={"--invalid-color","--invalid-width","--future","--opaque","--not-opaque","--false-and-opaque","--print"};
    for(size_t i=0;i<sizeof(no)/sizeof(*no);i++)CHECK(!custom_value(&body,no[i]),no[i]);
    CHECK(body.color==0xff123456 && body.width.kind==LP_LEN_VALUE && body.width.px==85,"supports admitted declarations reach actual computed colour and width");
    CHECK(body.background_color==0xffc10088,"actual Lab enhancement paints browser-reference background colour");
    LpStyleQueryNode pseudo=owner;pseudo.pseudo_flags|=LP_PSEUDO_PLACEHOLDER;pseudo.suppress_inline_vars=true;pseudo.style_parent=&owner;pseudo.originating_element=&owner;
    LpComputedStyle hint;lpcss_cascade_compute(&sheet,&pseudo,&body,vp,&hint);CHECK(hint.color==0xff2b7fff && hint.author_color,"supports/media/first-child/hover placeholder uses registered initial, not owner inline variable");lp_computed_style_free(&hint);lp_computed_style_free(&body);
    vp.media_environment_set=true;vp.media_environment=LP_MEDIA_REQ_PRINT|LP_MEDIA_REQ_MOTION_NO_PREF|LP_MEDIA_REQ_HOVER|LP_MEDIA_REQ_POINTER_FINE|LP_MEDIA_REQ_ANY_HOVER|LP_MEDIA_REQ_ANY_POINTER_FINE;
    lpcss_cascade_compute(&sheet,&owner,NULL,vp,&body);CHECK(custom_value(&body,"--print")&&!strcmp(custom_value(&body,"--print"),"yes"),"print and supports conjoin in actual emitted fixture");lp_computed_style_free(&body);lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv){wire_tests();algebra();declarations();if(argc>1)color_reference(argv[1]);if(argc>2)emitted_fixture(argv[2]);printf("1..%d\n",checks);return failures?1:0;}
