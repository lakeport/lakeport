/* Independent CSS Syntax3 token-boundary controls; see CLI fixtures/css-variable-tokens.
 * Requires the actual compiled cases.lpcss argument. AUTO is not browser used width.
 * No transport decoder, host layout or painter is exercised by these assertions. */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef enum {WIDTH,OPACITY,FONT_SIZE,FONT_WEIGHT,COLOR,MARGIN,PADDING,BORDER,CONTENT,WIDTH_PERCENT,GRADIENT,SHADOW} Field;
typedef struct {const char *name;Field field;bool auto_width;double expected[4];const char *text;} Case;
static const Case cases[]={
  {"number-ident",WIDTH,true, {0,0,0,0},NULL},
  {"adjacent-number-unit",WIDTH,true, {0,0,0,0},NULL},
  {"ident-ident",COLOR,false, {4279383126,0,0,0},NULL},
  {"ident-suffix",COLOR,false, {4279383126,0,0,0},NULL},
  {"ident-prefix",COLOR,false, {4279383126,0,0,0},NULL},
  {"hash-ident",COLOR,false, {4279383126,0,0,0},NULL},
  {"hash-delim-ident",COLOR,false, {4279383126,0,0,0},NULL},
  {"hash-literal-suffix",COLOR,false, {4279383126,0,0,0},NULL},
  {"number-percent",WIDTH,true, {0,0,0,0},NULL},
  {"adjacent-number-percent",WIDTH,true, {0,0,0,0},NULL},
  {"exponent-ident",WIDTH,true, {0,0,0,0},NULL},
  {"exponent-suffix",OPACITY,false, {1,0,0,0},NULL},
  {"number-number",OPACITY,false, {1,0,0,0},NULL},
  {"dot-number",OPACITY,false, {1,0,0,0},NULL},
  {"minus-number",WIDTH,true, {0,0,0,0},NULL},
  {"ident-function",COLOR,false, {4279383126,0,0,0},NULL},
  {"ident-calc",WIDTH,true, {0,0,0,0},NULL},
  {"empty-between-ident",COLOR,false, {4279383126,0,0,0},NULL},
  {"empty-between-num-unit",WIDTH,true, {0,0,0,0},NULL},
  {"nested-chain",WIDTH,true, {0,0,0,0},NULL},
  {"fallback-unit",WIDTH,true, {0,0,0,0},NULL},
  {"nested-fallback-unit",WIDTH,true, {0,0,0,0},NULL},
  {"mixedcase-unit",WIDTH,true, {0,0,0,0},NULL},
  {"escaped-ident-tail",COLOR,false, {4279383126,0,0,0},NULL},
  {"utf8-ident",COLOR,false, {4279383126,0,0,0},NULL},
  {"calc-number-unit-control",WIDTH,false, {10,0,0,0},NULL},
  {"dimension-control",WIDTH,false, {10,0,0,0},NULL},
  {"percentage-control",WIDTH_PERCENT,false, {50,0,0,0},NULL},
  {"signed-number-control",OPACITY,false, {0.5,0,0,0},NULL},
  {"plus-number-control",WIDTH,false, {6,0,0,0},NULL},
  {"color-control",COLOR,false, {4294901760,0,0,0},NULL},
  {"quoted-literal",CONTENT,false, {0,0,0,0},"var(--missing)px"},
  {"quoted-custom",CONTENT,false, {0,0,0,0},"var(--missing)px"},
  {"text-concat-control",CONTENT,false, {0,0,0,0},"ab"},
  {"empty-fallback-control",WIDTH,false, {10,0,0,0},NULL},
  {"tw-spacing-calc",WIDTH,false, {16,0,0,0},NULL},
  {"tw-gradient",GRADIENT,false, {1,0,0,0},NULL},
  {"tw-shadow",SHADOW,false, {1,0,0,0},NULL},
  {"tw-opacity-calc",OPACITY,false, {0.5,0,0,0},NULL},
  {"math-no-space-plus",WIDTH,true, {0,0,0,0},NULL},
  {"math-no-space-minus",WIDTH,true, {0,0,0,0},NULL},
  {"math-compact-plus",WIDTH,true, {0,0,0,0},NULL},
  {"math-space-control",WIDTH,false, {12,0,0,0},NULL},
};
static int checks,failures;
static void check(bool ok,const char *name){checks++;if(!ok)failures++;printf("%s %d - %s\n",ok?"ok":"not ok",checks,name);}
static bool load(const char *path,LpCssStylesheet *sheet){FILE*f=fopen(path,"rb");if(!f)return false;if(fseek(f,0,SEEK_END)){fclose(f);return false;}long size=ftell(f);rewind(f);if(size<=0){fclose(f);return false;}uint8_t*b=malloc((size_t)size);if(!b){fclose(f);return false;}bool ok=fread(b,1,(size_t)size,f)==(size_t)size;fclose(f);char error[256]={0};if(ok)ok=lpcss_parse(b,(size_t)size,sheet,error,sizeof(error));free(b);if(!ok)fprintf(stderr,"fixture decode: %s\n",error);return ok;}
int main(int argc,char**argv){
 if(argc!=2){fprintf(stderr,"usage: variable_token_test cases.lpcss\n");return 2;}
 LpCssStylesheet sheet={0};if(!load(argv[1],&sheet))return 2;
 LpViewport vp={.width_px=800,.height_px=600,.density=1,.font_scale=1,.media_environment=LP_MEDIA_DESKTOP_DEFAULT};
 char *parent_classes[]={"parent"};LpNodeStyle parent_record={.classes=parent_classes,.class_count=1};LpStyleQueryNode parent_node={.tag_kind=LP_TAG_KIND_DIV,.record=&parent_record};LpComputedStyle parent;lpcss_cascade_compute(&sheet,&parent_node,NULL,vp,&parent);
 check(fabsf(parent.font_size-20)<.001f&&parent.font_weight==600&&parent.color==0xff123456u,"parent inherited-value positive control");
 for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
  const Case*t=&cases[i];char *classes[]={(char*)t->name};LpNodeStyle record={.classes=classes,.class_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=&parent_node};LpComputedStyle s;lpcss_cascade_compute(&sheet,&node,&parent,vp,&s);double actual[4]={0};bool ok=true;
  switch(t->field){
   case WIDTH:actual[0]=s.width.px;ok=t->auto_width?s.width.kind==LP_LEN_AUTO:(s.width.kind==LP_LEN_VALUE&&fabs(actual[0]-t->expected[0])<.001);break;
   case OPACITY:actual[0]=s.opacity;break;
   case FONT_SIZE:actual[0]=s.font_size;break;
   case FONT_WEIGHT:actual[0]=s.font_weight;break;
   case COLOR:actual[0]=s.color;break;
   case MARGIN:actual[0]=lp_len_resolve_or(s.margin_top,320,-999);actual[1]=lp_len_resolve_or(s.margin_right,320,-999);actual[2]=lp_len_resolve_or(s.margin_bottom,320,-999);actual[3]=lp_len_resolve_or(s.margin_left,320,-999);break;
   case PADDING:actual[0]=lp_len_resolve_or(s.padding_top,320,-999);actual[1]=lp_len_resolve_or(s.padding_right,320,-999);actual[2]=lp_len_resolve_or(s.padding_bottom,320,-999);actual[3]=lp_len_resolve_or(s.padding_left,320,-999);break;
   case BORDER:actual[0]=s.border_top;actual[1]=s.border_right;actual[2]=s.border_bottom;actual[3]=s.border_left;break;
   case WIDTH_PERCENT:actual[0]=s.width.pct;ok=s.width.kind==LP_LEN_VALUE;break;
   case GRADIENT:actual[0]=s.has_gradient;break;
   case SHADOW:actual[0]=(double)s.shadow_count;break;
   case CONTENT:ok=s.content&&strcmp(s.content,t->text)==0;break;
  }
  if(t->field!=WIDTH&&t->field!=CONTENT){size_t count=(t->field==MARGIN||t->field==PADDING||t->field==BORDER)?4:1;for(size_t j=0;j<count;j++)if(fabs(actual[j]-t->expected[j])>.001)ok=false;}
  check(ok,t->name);printf("# actual %.9g %.9g %.9g %.9g width-kind=%d content=%s\n",actual[0],actual[1],actual[2],actual[3],(int)s.width.kind,s.content?s.content:"<none>");lp_computed_style_free(&s);
 }
 lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
