/* Actual Tailwind supports programs and computed preflight/ring effects. */
#include "lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    size_t length=0;char *bytes=jm_read_file(argv[1],&length),error[128];LpCssStylesheet sheet={0},control={0};bool ok=bytes&&lpcss_parse((const uint8_t *)bytes,length,&sheet,error,sizeof(error));free(bytes);
    CHECK(ok,"decode actual108-rule Tailwind supports binary");if(!ok)return 1;
    unsigned guarded=0,states[3]={0};for(uint32_t i=0;i<sheet.rule_count;i++)if(sheet.rules[i].supports_count){guarded++;states[lpcss_supports_evaluate(&sheet.rules[i])]++;}
    printf("# Tailwind guards: total=%u true=%u false=%u unknown=%u\n",guarded,states[1],states[0],states[2]);
    CHECK(sheet.rule_count==108 && guarded==7,"actual Tailwind program count retained");CHECK(states[1]==3 && states[0]==3 && states[2]==1,"vendor/property fallback false; Lab mix true; unverified Lab gradient unknown");
    const char *css="input,textarea{color:#123456;}";lpcss_supplement_from_css(&control,css,strlen(css));
    uint32_t original=sheet.rule_count;LpCssRule *rules=realloc(sheet.rules,(original+control.rule_count)*sizeof(*rules));if(!rules)return 2;sheet.rules=rules;
    for(uint32_t i=0;i<control.rule_count;i++){control.rules[i].source_order=original+i;sheet.rules[original+i]=control.rules[i];}sheet.rule_count+=control.rule_count;free(control.rules);control.rules=NULL;control.rule_count=0;
    LpViewport vp=lp_viewport_make(800,600,1,1,false);LpStyleQueryNode root={0},owner={0};root.tag_kind=LP_TAG_KIND_DOCUMENT;owner.tag_kind=LP_TAG_KIND_INPUT;owner.style_parent=&root;const LpStyleQueryNode *children[]={&owner};root.children=children;root.child_count=1;
    LpComputedStyle root_style,body,hint;lpcss_cascade_compute(&sheet,&root,NULL,vp,&root_style);lpcss_cascade_compute(&sheet,&owner,&root_style,vp,&body);
    LpStyleQueryNode pseudo=owner;pseudo.pseudo_flags=LP_PSEUDO_PLACEHOLDER;pseudo.suppress_inline_vars=true;pseudo.style_parent=&owner;pseudo.originating_element=&owner;lpcss_cascade_compute(&sheet,&pseudo,&body,vp,&hint);
    CHECK(body.color==0xff123456,"actual CSS owner colour control reaches input");printf("# actual preflight placeholder=%08x\n",hint.color);
    CHECK(hint.author_color && hint.color==0x80123456,"actual guarded Tailwind preflight Lab enhancement enables half-alpha currentColor placeholder");
    lp_computed_style_free(&hint);lp_computed_style_free(&body);
    char *classes[]={"ring-1","ring-teal-600/20"};LpNodeStyle record={0};record.classes=classes;record.class_count=2;owner.tag_kind=LP_TAG_KIND_DIV;owner.record=&record;lpcss_cascade_compute(&sheet,&owner,&root_style,vp,&body);
    bool ring=false;for(uint8_t i=0;i<body.shadow_count;i++){LpColor c=body.shadows[i].color;printf("# actual ring shadow%u=%08x\n",i,c);if(abs((int)(c>>24)-51)<=1 && abs((int)((c>>16)&255))<=1 && abs((int)((c>>8)&255)-150)<=1 && abs((int)(c&255)-137)<=1)ring=true;}
    CHECK(ring,"actual guarded Tailwind ring uses resolved teal60020percent browser palette value");
    lp_computed_style_free(&body);lp_computed_style_free(&root_style);lpcss_stylesheet_free(&sheet);lpcss_stylesheet_free(&control);printf("1..%d\n",checks);return failures?1:0;
}
