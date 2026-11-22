/* Actual scoped Tailwind variants, matching and native computed-effect checks. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static bool class_in(const LpCssCompound *c,const char *name){for(uint8_t i=0;i<c->class_count;i++)if(!strcmp(c->classes[i],name))return true;for(uint8_t i=0;i<c->pred_count;i++)for(uint8_t j=0;j<c->preds[i].branch_count;j++)for(uint8_t k=0;k<c->preds[i].branches[j].chain_len;k++)if(class_in(&c->preds[i].branches[j].chain[k],name))return true;return false;}
static const LpCssRule *find(const LpCssStylesheet *s,const char *name){for(uint32_t i=0;i<s->rule_count;i++)for(uint8_t j=0;j<s->rules[i].chain_len;j++)if(class_in(&s->rules[i].chain[j],name))return &s->rules[i];return NULL;}
/* A variant can emit both a pseudo-state rule and a media fallback. Evaluate
 * all such rules, including their capability conditions, rather than first hit. */
static LpSelectorResult candidate(const LpCssStylesheet *s,const char *name,const LpStyleQueryNode *node,LpViewport vp){
 LpSelectorResult result=LP_SELECTOR_FALSE;
 for(uint32_t i=0;i<s->rule_count;i++){
  const LpCssRule *r=&s->rules[i];bool owns=false;for(uint8_t j=0;j<r->chain_len;j++)if(class_in(&r->chain[j],name))owns=true;
  if(!owns||!lpcss_media_matches(r,vp)||!lpcss_supports_matches(r))continue;
  LpSelectorResult v=lpcss_selector_evaluate(r,node);if(v==LP_SELECTOR_TRUE)return v;if(v==LP_SELECTOR_UNKNOWN)result=v;
 }return result;
}
static LpAttributeAvailability stdattr(const LpStyleQueryNode *n,const char *name,const char **value,size_t *length,void *context){(void)n;if(!strcmp(name,"aria-expanded")&&*(bool *)context){*value="true";*length=4;return LP_ATTRIBUTE_PRESENT;}return LP_ATTRIBUTE_ABSENT;}
static bool near(LpColor a,LpColor b){for(int i=0;i<4;i++)if(abs((int)((a>>(i*8))&255)-(int)((b>>(i*8))&255))>1)return false;return true;}
int main(int argc,char **argv) {
 if(argc!=2)return 2;
 size_t len=0;char *bytes=jm_read_file(argv[1],&len),error[128];LpCssStylesheet sheet={0};bool loaded=bytes&&lpcss_parse((uint8_t *)bytes,len,&sheet,error,sizeof(error));free(bytes);CHECK(loaded,"actual scoped Tailwind selector binary decodes");if(!loaded)return 1;
 const struct{const char *name;int target,kind,mutation;LpColor color;float number;} cases[]={
 {"not-hover:bg-teal-600",7,0,0,0xff009689,0},{"not-disabled:opacity-100",7,2,1,0,1},{"not-data-[state=busy]:bg-teal-50",7,0,2,0xfff0fdfa,0},{"not-[.off]:font-bold",7,3,3,0,700},
 {"has-[>_.choice]:bg-teal-600",2,0,4,0xff009689,0},{"has-[+_.peer]:border-2",2,4,5,0,2},{"has-[~_.later]:bg-teal-50",2,0,6,0xfff0fdfa,0},{"group-has-[>_.choice]:opacity-50",8,2,4,0,.5f},{"peer-has-[>_.deep]:opacity-75",7,2,7,0,.75f},{"peer-not-disabled:block",7,5,8,0,0},
 {"in-[.scope]:text-teal-700",7,1,9,0xff00786f,0},{"[.scope_&]:bg-white",7,0,9,0xffffffff,0},{"[&:is(.enabled,.disabled)]:font-bold",7,3,10,0,700},{"[&:not(.off,.disabled)]:opacity-100",7,2,3,0,1},{"[&:where(.scope_*)]:bg-teal-50",7,0,9,0xfff0fdfa,0},
 {"data-[mode|=dark]:text-teal-700",7,1,11,0xff00786f,0},{"data-[words~=beta]:font-bold",7,3,12,0,700},{"data-[mode^=dark]:opacity-75",7,2,11,0,.75f},{"data-[mode$=mode]:border-2",7,4,11,0,2},{"data-[mode*=ark]:bg-teal-50",7,0,11,0xfff0fdfa,0},{"data-[label=abc_i]:bg-teal-600",7,0,13,0xff009689,0},{"aria-expanded:bg-teal-50",7,0,14,0xfff0fdfa,0},{"dark:bg-teal-600",7,0,15,0xff009689,0}};
 CHECK(!find(&sheet,"peer-checked:block"),"unsupported checked variant is not fabricated");CHECK(!find(&sheet,"group-not-hover:bg-teal-50"),"unemitted group-not-hover remains explicit compiler gate");
 for(size_t c=0;c<sizeof(cases)/sizeof(*cases);c++) {
  LpStyleQueryNode n[9];LpNodeStyle records[9];memset(n,0,sizeof(n));memset(records,0,sizeof(records));char *classes[9][4]={{0}};LpKeyVal data[]={{"state","idle"},{"mode","dark-mode"},{"words","alpha beta"},{"label","AbC"},{"aria-expanded","true"}},theme[]={{"theme","dark"}};bool aria=true;
  for(int i=0;i<9;i++){n[i].tag_kind=LP_TAG_KIND_DIV;n[i].record=&records[i];n[i].standard_attribute_query=stdattr;n[i].standard_attribute_context=&aria;records[i].classes=classes[i];records[i].attrs=data;records[i].attr_count=5;}
  n[0].tag_kind=LP_TAG_KIND_DOCUMENT;records[0].attrs=NULL;records[0].attr_count=0;classes[1][0]="scope";records[1].class_count=1;records[1].attrs=theme;records[1].attr_count=1;classes[2][0]="group";classes[2][1]="card";records[2].class_count=2;classes[3][0]="choice";records[3].class_count=1;classes[4][0]="peer";records[4].class_count=1;classes[5][0]="deep";records[5].class_count=1;classes[6][0]="later";records[6].class_count=1;
  n[1].style_parent=&n[0];n[2].style_parent=n[4].style_parent=n[6].style_parent=n[7].style_parent=&n[1];n[3].style_parent=n[8].style_parent=&n[2];n[5].style_parent=&n[4];
  const LpStyleQueryNode *r[]={&n[1]},*s[]={&n[2],&n[4],&n[6],&n[7]},*a[]={&n[3],&n[8]},*p[]={&n[5]};n[0].children=r;n[0].child_count=1;n[1].children=s;n[1].child_count=4;n[2].children=a;n[2].child_count=2;n[4].children=p;n[4].child_count=1;
  int t=cases[c].target;classes[t][records[t].class_count++]=(char *)cases[c].name;if(cases[c].mutation==10)classes[t][records[t].class_count++]="enabled";if(cases[c].mutation==1)n[t].tag_kind=LP_TAG_KIND_BUTTON;
  const LpCssRule *rule=find(&sheet,cases[c].name);CHECK(rule!=NULL,cases[c].name);if(!rule)continue;LpViewport vp=lp_viewport_make(800,600,1,1,false);
  if(cases[c].mutation==0){n[t].pseudo_flags=LP_PSEUDO_HOVER;lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_HOVER_NONE);}
  CHECK(candidate(&sheet,cases[c].name,&n[t],vp)==LP_SELECTOR_TRUE,"actual utility matches positive tree and explicit media environment");
  LpComputedStyle computed[9];memset(computed,0,sizeof(computed));for(int i=0;i<9;i++)lpcss_cascade_compute(&sheet,&n[i],n[i].style_parent?&computed[n[i].style_parent-n]:NULL,vp,&computed[i]);
  const LpComputedStyle *style=&computed[t];bool effect=false;switch(cases[c].kind){case 0:effect=near(style->background_color,cases[c].color);break;case 1:effect=near(style->color,cases[c].color);break;case 2:effect=fabsf(style->opacity-cases[c].number)<.001f;break;case 3:effect=style->font_weight==(int)cases[c].number;break;case 4:effect=style->border_right==cases[c].number&&style->border_right_style==LP_BORDER_SOLID;break;case 5:effect=style->display==LP_DISP_BLOCK;break;}CHECK(effect,"actual matched utility declaration reaches native computed paint/layout field");for(int i=0;i<9;i++)lp_computed_style_free(&computed[i]);
  switch(cases[c].mutation){case 0:n[t].pseudo_flags=LP_PSEUDO_HOVER;lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_HOVER);break;case 1:n[t].pseudo_flags=LP_PSEUDO_DISABLED;break;case 2:data[0].val="busy";break;case 3:classes[t][records[t].class_count++]="off";break;case 4:classes[3][0]="other";break;case 5:classes[4][0]="other";break;case 6:classes[6][0]="other";break;case 7:classes[5][0]="other";break;case 8:n[4].tag_kind=LP_TAG_KIND_BUTTON;n[4].pseudo_flags=LP_PSEUDO_DISABLED;break;case 9:classes[1][0]="other";break;case 10:classes[t][records[t].class_count-1]="other";break;case 11:data[1].val="light";break;case 12:data[2].val="alpha";break;case 13:data[3].val="xyz";break;case 14:aria=false;break;case 15:theme[0].val="light";break;}
  CHECK(candidate(&sheet,cases[c].name,&n[t],vp)==LP_SELECTOR_FALSE,"actual utility does not match negative tree/capability environment");
  if(cases[c].mutation==14){n[t].standard_attribute_query=NULL;CHECK(lpcss_selector_evaluate(rule,&n[t])==LP_SELECTOR_UNKNOWN,"production-unavailable ARIA remains unknown despite similarly named data metadata");}
 }
 lpcss_stylesheet_free(&sheet);printf("1..%d\n",checks);return failures?1:0;
}
