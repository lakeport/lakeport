#include "../lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failed++;printf("not ok %d - %s\n",checks,n);}}while(0)
static LpComputedStyle compute(const char *declarations,const LpComputedStyle *parent){
 char css[8192];snprintf(css,sizeof(css),".x{%s}",declarations);LpCssStylesheet sheet={0};
 if(!lpcss_supplement_from_css(&sheet,css,strlen(css)))exit(2);
 char *classes[]={"x"};LpNodeStyle record={0};record.classes=classes;record.class_count=1;
 LpStyleQueryNode node={0};node.tag_kind=LP_TAG_KIND_DIV;node.record=&record;
 LpComputedStyle style;lpcss_cascade_compute(&sheet,&node,parent,lp_viewport_make(800,600,1,1,false),&style);lpcss_stylesheet_free(&sheet);return style;
}
int main(void){
 LpComputedStyle s=compute("width:10px;width:var(potato)",NULL);CHECK(s.width.kind==LP_LEN_VALUE&&s.width.px==10,"malformed var argument is invalid before winner selection");lp_computed_style_free(&s);
 s=compute("--a:12px;--a:var(potato);width:var(--a)",NULL);CHECK(s.width.px==12,"invalid custom-property declaration does not erase prior value");lp_computed_style_free(&s);
 s=compute("--a:12px;width:var(--a/**/)",NULL);CHECK(s.width.px==12,"comment after custom-property name does not become part of the key");lp_computed_style_free(&s);
 s=compute("font-size:32px;font-size:auto",NULL);CHECK(s.font_size==32,"sizing keyword auto is not valid font-size");lp_computed_style_free(&s);
 s=compute("width:10px;width:none",NULL);CHECK(s.width.px==10,"none is not width grammar");lp_computed_style_free(&s);
 s=compute("max-width:10px;max-width:none",NULL);CHECK(s.max_width.kind==LP_LEN_NONE,"none remains valid max-width grammar");lp_computed_style_free(&s);
 s=compute("margin:9px;margin:min-content",NULL);CHECK(s.margin_left.px==9,"intrinsic sizing keyword is not margin grammar");lp_computed_style_free(&s);
 s=compute("padding:9px;padding:-1px",NULL);CHECK(s.padding_left.px==9,"negative literal padding is discarded");lp_computed_style_free(&s);
 s=compute("padding:9px;padding:calc(-1px)",NULL);CHECK(s.padding_left.px==0,"negative math padding remains valid and clamps at computed stage");lp_computed_style_free(&s);
 s=compute("width:10px;width:10 px",NULL);CHECK(s.width.px==10,"split dimension is invalid rather than a native evaluator fallback");lp_computed_style_free(&s);
 s=compute("width:10px;width:65ch",NULL);CHECK(s.width.kind==LP_LEN_AUTO,"valid unimplemented ch remains winner; unresolved native value is a separate gate");lp_computed_style_free(&s);
 s=compute("width:10px;width:anchor-size(--a width,20px)",NULL);CHECK(s.width.kind==LP_LEN_AUTO,"valid unimplemented function is retained rather than classified invalid CSS");lp_computed_style_free(&s);
 s=compute("margin:9px;--bad:1px 2px 3px 4px 5px;margin:var(--bad)",NULL);CHECK(s.margin_left.px==0&&s.margin_top.px==0,"invalid substituted shorthand resets every component");lp_computed_style_free(&s);
 LpComputedStyle parent;lp_computed_style_init(&parent);parent.white_space=LP_WS_PRE;parent.white_space_collapse=LP_WSC_PRESERVE;parent.text_wrap_mode=LP_TWM_NOWRAP;parent.visible=false;parent.pointer_events_none=true;parent.text_align=LP_TA_CENTER;parent.text_transform=LP_TT_UPPERCASE;
 s=compute("white-space:normal;white-space:var(--missing);visibility:visible;visibility:var(--missing);pointer-events:auto;pointer-events:var(--missing);text-align:left;text-align:var(--missing);text-transform:none;text-transform:var(--missing)",&parent);
 CHECK(s.white_space==LP_WS_PRE&&!s.visible&&s.pointer_events_none&&s.text_align==LP_TA_CENTER&&s.text_transform==LP_TT_UPPERCASE,"generic unset preserves inherited fields beyond colour/font");lp_computed_style_free(&s);lp_computed_style_free(&parent);
 char expansive[4096]="--a0:'a';";for(unsigned i=1;i<=20;i++){char decl[128];snprintf(decl,sizeof(decl),"--a%u:var(--a%u) var(--a%u);",i,i-1,i-1);strcat(expansive,decl);}strcat(expansive,"content:'earlier';content:var(--a20)");
 s=compute(expansive,NULL);CHECK(!s.content,"bounded expansion exhaustion uses IACVT and does not revive earlier content");lp_computed_style_free(&s);
 printf("1..%d\n",checks);return failed?1:0;
}
