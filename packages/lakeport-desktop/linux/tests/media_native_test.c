/* Shared Linux/Windows LPCS media-vector decoding and real cascade admission.
 * Uses explicit environment facts: absent facts are unknown, not guessed. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(value,name) do { checks++; if(!(value)){failures++;printf("not ok %d - %s\n",checks,name);}else printf("ok %d - %s\n",checks,name); } while(0)
static void f32(LpByteBuf *b,float v){uint32_t bits;memcpy(&bits,&v,4);lp_buf_push_u32(b,bits);}
static void str(LpByteBuf *b,const char *v){lp_buf_push_u16(b,(uint16_t)strlen(v));lp_buf_push_bytes(b,(const uint8_t *)v,strlen(v));}
static void rule(LpByteBuf *b,uint32_t index,uint8_t legacy){
    lp_buf_push_u16(b,0xffff);lp_buf_push_u32(b,index);lp_buf_push_u32(b,0);lp_buf_push_u8(b,legacy);
    f32(b,400);f32(b,1000);lp_buf_push_u8(b,1);
    lp_buf_push_u8(b,0);lp_buf_push_u8(b,0xff);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);lp_buf_push_u8(b,0);
    lp_buf_push_u16(b,1);lp_buf_push_u32(b,0);lp_buf_push_u32(b,1+index);lp_buf_push_u8(b,0);
}
static void fixture(LpByteBuf *b,uint16_t flags,uint32_t rules,bool keyframes,bool registration){
    lp_buf_init(b);lp_buf_push_u32(b,LPCSS_MAGIC);lp_buf_push_u16(b,1);lp_buf_push_u16(b,flags);
    lp_buf_push_u32(b,8);lp_buf_push_u32(b,rules);lp_buf_push_u32(b,keyframes?1:0);lp_buf_push_u32(b,registration?1:0);
    const char *strings[]={"color","#123456","#abcdef","#987654","--registered","*","red","pulse"};
    for(size_t i=0;i<8;i++)str(b,strings[i]);
    for(uint32_t i=0;i<rules;i++)rule(b,i,i==0?LP_MEDIA_HOVER|LP_MEDIA_MIN_WIDTH:0);
    if(keyframes){lp_buf_push_u32(b,7);lp_buf_push_u16(b,1);f32(b,0);lp_buf_push_u16(b,0);}
    if(registration){lp_buf_push_u32(b,4);lp_buf_push_u32(b,5);lp_buf_push_u8(b,0);lp_buf_push_u32(b,6);}
    if(flags&2){
        const uint32_t requirements[]={LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_HOVER,
            LP_MEDIA_REQ_PRINT|LP_MEDIA_REQ_POINTER_COARSE,LP_MEDIA_REQ_ANY_POINTER_COARSE|LP_MEDIA_REQ_ANY_POINTER_FINE};
        for(uint32_t i=0;i<rules;i++)lp_buf_push_u32(b,requirements[i]);
    }
}
static LpColor computed(const LpCssStylesheet *sheet,LpViewport vp){
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;
    LpComputedStyle style;lpcss_cascade_compute(sheet,&node,NULL,vp,&style);
    LpColor color=style.color;lp_computed_style_free(&style);return color;
}
static void binary_tests(void){
    LpByteBuf bytes;fixture(&bytes,3,3,true,true);LpCssStylesheet sheet;char err[128];
    CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"decode flags3 media vector following keyframes and registrations");
    CHECK(sheet.rule_count==3 && sheet.keyframes_count==1 && sheet.prop_def_count==1,"extended tables preserve independent counts");
    CHECK(sheet.rules[0].media_requirements==(LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_HOVER) &&
        sheet.rules[1].media_requirements==(LP_MEDIA_REQ_PRINT|LP_MEDIA_REQ_POINTER_COARSE),"vector positions bind exact rule requirements");
    LpViewport vp=lp_viewport_make(800,600,1,1,false);
    CHECK(computed(&sheet,vp)==0xff000000,"legacy viewport defaults screen no-preference desktop");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_HOVER|LP_MEDIA_REQ_POINTER_FINE);
    CHECK(computed(&sheet,vp)==0xff123456,"actual binary cascade admits motion reduce screen hover conjunction");
    vp.width_px=300;CHECK(computed(&sheet,vp)==0xff000000,"new vector conjoins legacy width requirement");vp.width_px=800;
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_PRINT|LP_MEDIA_REQ_MOTION_NO_PREF|LP_MEDIA_REQ_HOVER_NONE|LP_MEDIA_REQ_POINTER_COARSE);
    CHECK(computed(&sheet,vp)==0xffabcdef,"explicit print context selects print rule and excludes screen");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_ANY_POINTER_COARSE|LP_MEDIA_REQ_ANY_POINTER_FINE);
    CHECK(computed(&sheet,vp)==0xff987654,"hybrid any-pointer coarse and fine conjunctively match");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN);
    CHECK(computed(&sheet,vp)==0xff000000,"unknown input and preference facts do not match positive conditions");
    lpcss_stylesheet_free(&sheet);
    CHECK(!lpcss_parse(bytes.data,bytes.len-1,&sheet,err,sizeof(err)),"reject truncated final u32 media requirement");
    CHECK(!lpcss_parse(bytes.data,bytes.len-12,&sheet,err,sizeof(err)),"reject missing complete media vector");
    bytes.data[bytes.len-1]|=0x80;
    CHECK(!lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"reject unknown high requirement bit");bytes.data[bytes.len-1]&=0x7f;
    bytes.data[6]=67;CHECK(!lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"reject unknown header flag");bytes.data[6]=3;
    lp_buf_push_u8(&bytes,0);CHECK(!lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"reject extra media-vector bytes");lp_buf_free(&bytes);
    fixture(&bytes,0,3,true,false);CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"old flags0 file remains compatible");
    CHECK(sheet.rules[0].media_requirements==0,"old files have no added requirements");lpcss_stylesheet_free(&sheet);lp_buf_free(&bytes);
    fixture(&bytes,1,3,true,true);CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"registration-only flags1 remains compatible");lpcss_stylesheet_free(&sheet);lp_buf_free(&bytes);
    fixture(&bytes,2,3,false,false);CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"media-only flags2 needs neither keyframes nor registrations");lpcss_stylesheet_free(&sheet);lp_buf_free(&bytes);
    fixture(&bytes,2,0,false,false);CHECK(lpcss_parse(bytes.data,bytes.len,&sheet,err,sizeof(err)),"zero-rule media vector is exactly empty");lpcss_stylesheet_free(&sheet);lp_buf_free(&bytes);
}
static void matching_tests(void){
    LpCssRule rule={0};LpViewport vp=lp_viewport_make(800,600,1,1,false);
    for(unsigned i=0;i<14;i++){
        rule.media_requirements=1u<<i;lp_viewport_set_media_environment(&vp,1u<<i);
        CHECK(lpcss_media_matches(&rule,vp),"each supported media fact matches its explicit environment");
        lp_viewport_set_media_environment(&vp,0);CHECK(!lpcss_media_matches(&rule,vp),"unknown media fact does not match");
    }
    const uint32_t impossible[]={3,12,48,LP_MEDIA_REQ_POINTER_NONE|LP_MEDIA_REQ_POINTER_COARSE,
        LP_MEDIA_REQ_POINTER_COARSE|LP_MEDIA_REQ_POINTER_FINE,LP_MEDIA_REQ_ANY_HOVER|LP_MEDIA_REQ_ANY_HOVER_NONE,
        LP_MEDIA_REQ_ANY_POINTER_NONE|LP_MEDIA_REQ_ANY_POINTER_FINE};
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQUIREMENTS_KNOWN);
    for(size_t i=0;i<sizeof(impossible)/sizeof(*impossible);i++){rule.media_requirements=impossible[i];CHECK(!lpcss_media_matches(&rule,vp),"contradictory requirement never matches even an invalid all-true environment");}
    rule.media_requirements=0x4000;CHECK(!lpcss_media_matches(&rule,vp),"unknown in-memory requirement fails closed");
    rule.media_requirements=0;rule.media_flags=LP_MEDIA_HOVER;
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_HOVER_NONE);CHECK(!lpcss_media_matches(&rule,vp),"legacy hover bit checks actual primary hover capability");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_ANY_HOVER);CHECK(!lpcss_media_matches(&rule,vp),"any-hover does not imply primary hover");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_HOVER);CHECK(lpcss_media_matches(&rule,vp),"legacy hover bit admits explicit hover capability");
}
static void supplement_tests(void){
    const char *css="@media print { div { color:#abcdef; } } @media screen and (prefers-reduced-motion:reduce) and (pointer:fine) { div { color:#123456; } }";
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));
    LpViewport vp=lp_viewport_make(800,600,1,1,false);
    CHECK(computed(&sheet,vp)==0xff000000,"supplement print and reduced-motion do not widen to screen defaults");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_PRINT);CHECK(computed(&sheet,vp)==0xffabcdef,"supplement print matches explicit output context");
    lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_POINTER_FINE);
    CHECK(computed(&sheet,vp)==0xff123456,"supplement positive conjunction matches explicit facts");lpcss_stylesheet_free(&sheet);
}
static const char *custom_value(const LpComputedStyle *style,const char *name) {
    for(size_t i=0;i<style->custom.count;i++)if(!strcmp(style->custom.entries[i].key,name))return style->custom.entries[i].val;
    return NULL;
}
static void emitted_fixture(const char *path) {
    FILE *file=fopen(path,"rb");CHECK(file!=NULL,"open actual Lean-emitted media fixture");if(!file)return;
    fseek(file,0,SEEK_END);long size=ftell(file);rewind(file);
    uint8_t *bytes=malloc((size_t)size);
    if(!bytes || fread(bytes,1,(size_t)size,file)!=(size_t)size){fclose(file);free(bytes);CHECK(false,"read actual media fixture");return;}
    fclose(file);LpCssStylesheet sheet;char error[128];
    bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    CHECK(parsed,"decode Lean registration and 17-rule media-vector tables");if(!parsed)return;
    CHECK(sheet.rule_count==17 && sheet.prop_def_count==1,"actual fixture retains registration and every rule");
    char *classes[]={"sample"};LpNodeStyle record={0};record.classes=classes;record.class_count=1;
    LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&record;
    const uint32_t environments[]={LP_MEDIA_DESKTOP_DEFAULT,
        LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_POINTER_COARSE|LP_MEDIA_REQ_HOVER_NONE|LP_MEDIA_REQ_ANY_POINTER_COARSE|LP_MEDIA_REQ_ANY_HOVER_NONE,
        LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_NO_PREF|LP_MEDIA_REQ_ANY_POINTER_FINE|LP_MEDIA_REQ_ANY_POINTER_COARSE|LP_MEDIA_REQ_ANY_HOVER,
        LP_MEDIA_REQ_PRINT|LP_MEDIA_REQ_MOTION_NO_PREF|LP_MEDIA_REQ_POINTER_NONE|LP_MEDIA_REQ_HOVER_NONE|LP_MEDIA_REQ_ANY_POINTER_NONE|LP_MEDIA_REQ_ANY_HOVER_NONE,
        LP_MEDIA_REQ_SCREEN};
    const char *names[]={"--screen","--print","--reduced","--motion","--hover","--touch","--pointer-none","--coarse","--fine","--hybrid","--no-pointers","--any-hover","--no-hover","--conjunction","--negated"};
    const uint32_t masks[]={LP_MEDIA_REQ_SCREEN,LP_MEDIA_REQ_PRINT,LP_MEDIA_REQ_MOTION_REDUCE,LP_MEDIA_REQ_MOTION_NO_PREF,
        LP_MEDIA_REQ_HOVER,LP_MEDIA_REQ_HOVER_NONE,LP_MEDIA_REQ_POINTER_NONE,LP_MEDIA_REQ_POINTER_COARSE,LP_MEDIA_REQ_POINTER_FINE,
        LP_MEDIA_REQ_ANY_POINTER_COARSE|LP_MEDIA_REQ_ANY_POINTER_FINE,LP_MEDIA_REQ_ANY_POINTER_NONE,LP_MEDIA_REQ_ANY_HOVER,LP_MEDIA_REQ_ANY_HOVER_NONE,
        LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_MOTION_REDUCE|LP_MEDIA_REQ_POINTER_COARSE,LP_MEDIA_REQ_MOTION_NO_PREF};
    for(size_t i=0;i<sizeof(environments)/sizeof(*environments);i++) {
        LpViewport vp=lp_viewport_make(800,600,1,1,false);lp_viewport_set_media_environment(&vp,environments[i]);
        LpComputedStyle style;lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);
        CHECK(style.color==0xff010203,"actual binary baseline colour remains visible across environment changes");
        const char *base=custom_value(&style,"--media-marker");CHECK(base && !strcmp(base,"base"),"actual binary registered initial survives media admission");
        for(size_t j=0;j<sizeof(names)/sizeof(*names);j++) {
            bool expected=(environments[i]&masks[j])==masks[j];const char *got=custom_value(&style,names[j]);
            CHECK(expected ? got && !strcmp(got,"yes") : !got,names[j]);
        }
        CHECK(!custom_value(&style,"--impossible"),"contradictory nested media never reaches actual cascade");
        lp_computed_style_free(&style);
    }
    lpcss_stylesheet_free(&sheet);
}
int main(int argc,char **argv){binary_tests();matching_tests();supplement_tests();if(argc>1)emitted_fixture(argv[1]);printf("1..%d\n",checks);return failures?1:0;}
