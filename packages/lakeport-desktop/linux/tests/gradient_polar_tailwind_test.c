#include "../lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* Exercise actual Tailwind4.3.5 emitted utility classes and registered/default
 * variable chains. Midpoints derive from its independently specified teal/sky
 * palette coordinates, never from the implementation's packed colour parser. */
int main(int argc,char **argv){
 if(argc!=2)return 2;
 size_t length=0;char *bytes=jm_read_file(argv[1],&length),error[256];LpCssStylesheet sheet={0};
 if(!bytes||!lpcss_parse((uint8_t*)bytes,length,&sheet,error,sizeof(error))){free(bytes);return 2;}free(bytes);
 LpStyleQueryNode root={0},leaf={0};root.tag_kind=LP_TAG_KIND_DOCUMENT;leaf.tag_kind=LP_TAG_KIND_DIV;leaf.style_parent=&root;
 const LpStyleQueryNode *children[]={&leaf};root.children=children;root.child_count=1;
 char *classes[]={NULL,"from-teal-500","to-sky-500"};LpNodeStyle record={0};record.classes=classes;record.class_count=3;leaf.record=&record;
 LpViewport viewport=lp_viewport_make(640,480,1,1,false);LpComputedStyle inherited;lpcss_cascade_compute(&sheet,&root,NULL,viewport,&inherited);
 const char *utilities[]={"bg-linear-to-r/oklch","bg-linear-to-r/shorter","bg-linear-to-r/longer","bg-linear-to-r/increasing","bg-linear-to-r/decreasing"};
 const double expected_hue[]={209.913,209.913,29.913,209.913,29.913};int failed=0;
 for(unsigned i=0;i<5;i++){
  classes[0]=(char*)utilities[i];LpComputedStyle style;lpcss_cascade_compute(&sheet,&leaf,&inherited,viewport,&style);LpPreparedGradient *prepared=NULL;LpColorValue value;
  bool ok=style.precise_gradient&&lp_gradient_prepare(style.precise_gradient,256,64,&prepared)==LP_VALUE_OK&&lp_gradient_sample(prepared,.5,&value)==LP_VALUE_OK;
  if(ok){double h=fmod(value.c[2],360);if(h<0)h+=360;ok=value.space==LP_COLOR_OKLCH&&fabs(value.c[0]-.6945)<1e-6&&fabs(value.c[1]-.1545)<1e-6&&fabs(h-expected_hue[i])<1e-3;}
  printf("%s %u - actual Tailwind utility %s retains polar method and precise palette midpoint\n",ok?"ok":"not ok",i+1,utilities[i]);if(!ok)failed++;
  lp_gradient_prepared_free(prepared);lp_computed_style_free(&style);
 }
 lp_computed_style_free(&inherited);lpcss_stylesheet_free(&sheet);printf("1..5\n");return failed?1:0;
}
