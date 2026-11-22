#include "../lp_color_gradient.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failed++;printf("not ok %d - %s\n",checks,n);}}while(0)
static bool parse(const char *s,LpColorValue *v){return lp_color_value_parse(s,strlen(s),NULL,v)==LP_VALUE_OK;}
int main(void){
 /* CSS Color4 §13.4: direct analogous axes plus the residual analogous set.
  * Expected masks are fixed by component categories, not converter output. */
 const struct {const char *css;LpColorSpace target;unsigned mask;} cases[]={
  {"rgb(none none none)",LP_COLOR_OKLAB,7},
  {"rgb(none none none / none)",LP_COLOR_LAB,15},
  {"lab(50 none none)",LP_COLOR_LCH,6},
  {"lch(50 none none)",LP_COLOR_LAB,6},
  {"oklab(.65 none none)",LP_COLOR_OKLCH,6},
  {"oklch(.65 none none)",LP_COLOR_OKLAB,6},
  {"rgb(none none 80)",LP_COLOR_OKLAB,0},
  {"lab(50 none 20)",LP_COLOR_LCH,0},
  {"lab(none 10 20)",LP_COLOR_LCH,1},
  {"color(display-p3 none .5 none)",LP_COLOR_SRGB,5},
  {"oklch(none .1 none)",LP_COLOR_LCH,5},
  {"lab(none none none / none)",LP_COLOR_P3,15},
  {"rgb(none none none / .5)",LP_COLOR_OKLAB,7},
  {"lab(50 none none)",LP_COLOR_SRGB,0}
 };
 for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
  LpColorValue a,b;bool ok=parse(cases[i].css,&a)&&lp_color_value_convert(&a,cases[i].target,&b)==LP_VALUE_OK&&b.missing==cases[i].mask;
  CHECK(ok,"conversion carries exact analogous components and complete residual sets");
 }
 LpColorValue v;
 CHECK(parse("color-mix(in lch,lab(50 none none),lch(50 20 80))",&v)&&fabs(v.c[1]-20)<1e-6&&fabs(v.c[2]-80)<1e-6,"missing opponent pair borrows both polar components before interpolation");
 CHECK(parse("color-mix(in oklab,rgb(none none none),oklab(.6 .1 .1))",&v)&&fabs(v.c[0]-.6)<1e-6&&fabs(v.c[1]-.1)<1e-6&&fabs(v.c[2]-.1)<1e-6,"all missing RGB axes borrow all target axes rather than introducing black");
 CHECK(parse("color-mix(in oklab,oklab(.4 .1 .2 / none),oklab(.8 .3 .4 / none))",&v)&&v.missing==8&&fabs(v.c[0]-.6)<1e-6&&fabs(v.c[1]-.2)<1e-6&&fabs(v.c[2]-.3)<1e-6,"both missing alphas preserve unpremultiplied colour coordinates");
 CHECK(parse("color-mix(in oklab,color-mix(in oklab,oklab(.4 .1 .2 / none),oklab(.8 .3 .4 / none)),oklab(.2 0 0))",&v)&&!v.missing&&fabs(v.alpha-1)<1e-6&&fabs(v.c[0]-.4)<1e-6&&fabs(v.c[1]-.1)<1e-6&&fabs(v.c[2]-.15)<1e-6,"nested mixing carries the later alpha without losing the inner colour");
 CHECK(parse("color-mix(in oklab,oklab(none .1 .2),oklab(none .3 .4))",&v)&&v.missing==1&&fabs(v.c[1]-.2)<1e-6&&fabs(v.c[2]-.3)<1e-6,"both missing colour components remain missing without erasing other axes");
 const char *css="linear-gradient(in oklab,rgb(none none none),oklab(.65 .02 .04))";LpPreciseGradient *g=NULL;LpPreparedGradient *p=NULL;LpGradientUnits units={16,16,640,480};
 bool ok=lp_gradient_value_parse(css,strlen(css),NULL,units,&g)==LP_VALUE_OK&&lp_gradient_prepare(g,256,64,&p)==LP_VALUE_OK&&lp_gradient_sample(p,.5,&v)==LP_VALUE_OK&&fabs(v.c[0]-.65)<1e-6&&fabs(v.c[1]-.02)<1e-6&&fabs(v.c[2]-.04)<1e-6;
 CHECK(ok,"prepared gradient preserves cross-space missing sets");lp_gradient_prepared_free(p);lp_gradient_value_free(g);
 printf("1..%d\n",checks);return failed?1:0;
}
