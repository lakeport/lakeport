#include "../lp_color_gradient.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failed++;printf("not ok %d - %s\n",checks,n);}}while(0)
static double hue(double v){v=fmod(v,360);return v<0?v+360:v;}
static void midpoint(const char *css,double expected_hue,double lightness,double alpha){
 LpPreciseGradient *g=NULL;LpPreparedGradient *p=NULL;LpColorValue v;LpGradientUnits units={16,16,640,480};
 LpValueStatus status=lp_gradient_value_parse(css,strlen(css),NULL,units,&g);
 CHECK(status==LP_VALUE_OK,"polar gradient parses without skipping its interpolation method");
 if(status==LP_VALUE_OK){
  status=lp_gradient_prepare(g,256,64,&p);CHECK(status==LP_VALUE_OK,"prepare polar ramp");
  if(status==LP_VALUE_OK){status=lp_gradient_sample(p,.5,&v);CHECK(status==LP_VALUE_OK&&fabs(hue(v.c[2])-expected_hue)<1e-6&&fabs(v.c[0]-lightness)<1e-6&&fabs(v.alpha-alpha)<1e-6,"independent angular midpoint, premultiplied lightness and alpha");}
 }
 lp_gradient_prepared_free(p);lp_gradient_value_free(g);
}
int main(void){
 const char *modes[]={"shorter","longer","increasing","decreasing"};
 const double expected[]={75,255,75,255};char css[256];
 for(unsigned i=0;i<4;i++){
  snprintf(css,sizeof(css),"linear-gradient(to right in oklch %s hue,oklch(.65 .05 30),oklch(.65 .05 120))",modes[i]);midpoint(css,expected[i],.65,1);
  snprintf(css,sizeof(css),"linear-gradient(in lch %s hue to right,lch(65 20 30),lch(65 20 120))",modes[i]);midpoint(css,expected[i],65,1);
 }
 midpoint("linear-gradient(in oklch,oklch(.65 .05 350),oklch(.65 .05 10))",0,.65,1);
 midpoint("linear-gradient(in oklch longer hue,oklch(.65 .05 350),oklch(.65 .05 10))",180,.65,1);
 midpoint("linear-gradient(in oklch longer hue,oklch(.65 .05 30),oklch(.65 .05 30))",210,.65,1);
 midpoint("linear-gradient(in oklch,oklch(.4 .05 30/.2),oklch(.8 .05 120/.8))",75,.72,.5);
 midpoint("radial-gradient(ellipse closest-side in oklch,oklch(.65 .05 none),oklch(.65 .05 120))",120,.65,1);
 midpoint("linear-gradient(in oklch,oklch(.65 .000003 30),oklch(.65 .05 120))",75,.65,1);
 midpoint("linear-gradient(in lch,lch(65 .001 30),lch(65 20 120))",75,65,1);
 midpoint("linear-gradient(in oklch,oklab(.65 .000003 0),oklch(.65 .05 120))",120,.65,1);
 midpoint("linear-gradient(in lch,lab(65 .001 0),lch(65 20 120))",120,65,1);
 const char *mixes[]={"color-mix(in oklch,oklch(.65 .000003 30),oklch(.65 .05 120))","color-mix(in lch,lch(65 .001 30),lch(65 20 120))"};
 for(unsigned i=0;i<2;i++){LpColorValue v;CHECK(lp_color_value_parse(mixes[i],strlen(mixes[i]),NULL,&v)==LP_VALUE_OK&&fabs(hue(v.c[2])-75)<1e-6,"authored same-space powerless hues remain explicit in colour-mix");}
 const char *bad[]={"linear-gradient(in srgb longer hue,red,blue)","linear-gradient(in oklch longer,red,blue)","linear-gradient(in oklch sideways hue,red,blue)","linear-gradient(in oklch shorter hue longer hue,red,blue)"};
 for(unsigned i=0;i<4;i++){LpPreciseGradient *g=NULL;LpGradientUnits units={16,16,640,480};CHECK(lp_gradient_value_parse(bad[i],strlen(bad[i]),NULL,units,&g)==LP_VALUE_INVALID&&!g,"malformed hue grammar is invalid, not supported or merely unknown");lp_gradient_value_free(g);}
 printf("1..%d\n",checks);return failed?1:0;
}
