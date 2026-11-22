/* Independent CSS Variables 1 winner controls; see CLI fixtures/css-variable-winners.
 * Requires the actual compiled cases.lpcss argument. AUTO is not browser used width.
 * No transport decoder, host layout or painter is exercised by these assertions. */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef enum {WIDTH,OPACITY,FONT_SIZE,FONT_WEIGHT,COLOR,MARGIN,PADDING,BORDER,CONTENT} Field;
typedef struct {const char *name;Field field;bool auto_width;double expected[4];const char *text;} Case;
static const Case cases[]={
  {"width-control",WIDTH,false, {10,0,0,0},NULL},
  {"width-missing",WIDTH,true, {0,0,0,0},NULL},
  {"width-cycle",WIDTH,true, {0,0,0,0},NULL},
  {"width-wrong",WIDTH,true, {0,0,0,0},NULL},
  {"width-literal",WIDTH,false, {10,0,0,0},NULL},
  {"width-fallback",WIDTH,false, {12,0,0,0},NULL},
  {"width-nested",WIDTH,false, {13,0,0,0},NULL},
  {"width-mixedcase",WIDTH,false, {14,0,0,0},NULL},
  {"width-important-invalid",WIDTH,true, {0,0,0,0},NULL},
  {"width-important-control",WIDTH,false, {10,0,0,0},NULL},
  {"opacity-missing",OPACITY,false, {1,0,0,0},NULL},
  {"opacity-cycle",OPACITY,false, {1,0,0,0},NULL},
  {"opacity-wrong",OPACITY,false, {1,0,0,0},NULL},
  {"opacity-literal",OPACITY,false, {0.25,0,0,0},NULL},
  {"opacity-fallback",OPACITY,false, {0.375,0,0,0},NULL},
  {"opacity-mixedcase",OPACITY,false, {0.625,0,0,0},NULL},
  {"font-size-missing",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-size-cycle",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-size-wrong",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-size-literal",FONT_SIZE,false, {32,0,0,0},NULL},
  {"font-weight-missing",FONT_WEIGHT,false, {600,0,0,0},NULL},
  {"font-weight-wrong",FONT_WEIGHT,false, {600,0,0,0},NULL},
  {"color-missing",COLOR,false, {4279383126,0,0,0},NULL},
  {"color-cycle",COLOR,false, {4279383126,0,0,0},NULL},
  {"color-wrong",COLOR,false, {4279383126,0,0,0},NULL},
  {"color-literal",COLOR,false, {4278190335,0,0,0},NULL},
  {"color-fallback",COLOR,false, {4294901760,0,0,0},NULL},
  {"margin-missing",MARGIN,false, {0,0,0,0},NULL},
  {"margin-cycle",MARGIN,false, {0,0,0,0},NULL},
  {"margin-wrong",MARGIN,false, {0,0,0,0},NULL},
  {"margin-longhand-after",MARGIN,false, {0,0,0,7},NULL},
  {"margin-shorthand-after",MARGIN,false, {0,0,0,0},NULL},
  {"margin-fallback",MARGIN,false, {1,2,3,4},NULL},
  {"padding-missing",PADDING,false, {0,0,0,0},NULL},
  {"padding-wrong",PADDING,false, {0,0,0,0},NULL},
  {"padding-literal",PADDING,false, {9,9,9,9},NULL},
  {"border-missing",BORDER,false, {0,0,0,0},NULL},
  {"border-wrong",BORDER,false, {0,0,0,0},NULL},
  {"border-longhand-after",BORDER,false, {0,0,0,2},NULL},
  {"font-shorthand-missing",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-shorthand-wrong",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-longhand-before",FONT_SIZE,false, {20,0,0,0},NULL},
  {"font-longhand-after",FONT_SIZE,false, {28,0,0,0},NULL},
  {"quoted-content",CONTENT,false, {0,0,0,0},"var(--missing)"},
  {"quoted-custom-content",CONTENT,false, {0,0,0,0},"var(--missing)"},
  {"case-sensitive-custom",WIDTH,false, {11,0,0,0},NULL},
  {"layer-winner",WIDTH,true, {0,0,0,0},NULL},
  {"layer-important",WIDTH,true, {0,0,0,0},NULL},
  {"cycle-fallback",WIDTH,false, {17,0,0,0},NULL},
  {"empty-fallback",WIDTH,true, {0,0,0,0},NULL},
  {"nested-fallback-wrong",WIDTH,true, {0,0,0,0},NULL},
  {"margin-important",MARGIN,false, {0,0,0,0},NULL},
};
static int checks,failures;
static void check(bool ok,const char *name){checks++;if(!ok)failures++;printf("%s %d - %s\n",ok?"ok":"not ok",checks,name);}
static bool load(const char *path,LpCssStylesheet *sheet){FILE*f=fopen(path,"rb");if(!f)return false;if(fseek(f,0,SEEK_END)){fclose(f);return false;}long size=ftell(f);rewind(f);if(size<=0){fclose(f);return false;}uint8_t*b=malloc((size_t)size);if(!b){fclose(f);return false;}bool ok=fread(b,1,(size_t)size,f)==(size_t)size;fclose(f);char error[256]={0};if(ok)ok=lpcss_parse(b,(size_t)size,sheet,error,sizeof(error));free(b);if(!ok)fprintf(stderr,"fixture decode: %s\n",error);return ok;}
int main(int argc,char**argv){
 if(argc!=2){fprintf(stderr,"usage: variable_winner_test cases.lpcss\n");return 2;}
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
   case CONTENT:ok=s.content&&strcmp(s.content,t->text)==0;break;
  }
  if(t->field!=WIDTH&&t->field!=CONTENT){size_t count=(t->field==MARGIN||t->field==PADDING||t->field==BORDER)?4:1;for(size_t j=0;j<count;j++)if(fabs(actual[j]-t->expected[j])>.001)ok=false;}
  check(ok,t->name);printf("# actual %.9g %.9g %.9g %.9g width-kind=%d content=%s\n",actual[0],actual[1],actual[2],actual[3],(int)s.width.kind,s.content?s.content:"<none>");lp_computed_style_free(&s);
 }
 lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
