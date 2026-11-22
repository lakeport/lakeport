#include "../lp_color_gradient.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failures++;printf("not ok %d - %s\n",checks,n);}}while(0)
static LpColorValue color(const char *s){LpColorValue c={{0},1,LP_COLOR_SRGB,0,true};LpValueStatus status=lp_color_value_parse(s,strlen(s),NULL,&c);CHECK(status==LP_VALUE_OK,s);return c;}
static LpPreparedGradient *gradient(const char *s){LpPreciseGradient *g=NULL;LpPreparedGradient *p=NULL;LpColorValue current=lp_color_value_from_argb(0xff123456);LpGradientUnits u={16,16,640,480};LpValueStatus status=lp_gradient_value_parse(s,strlen(s),&current,u,&g);CHECK(status==LP_VALUE_OK,s);if(status==LP_VALUE_OK)CHECK(lp_gradient_prepare(g,256,64,&p)==LP_VALUE_OK,"prepare used gradient geometry");lp_gradient_value_free(g);return p;}
static LpColorValue sample(LpPreparedGradient *p,double t){LpColorValue c={{0},0,0,0,0};CHECK(lp_gradient_sample(p,t,&c)==LP_VALUE_OK,"sample precise gradient");return c;}
int main(void){
 LpColorValue a=color("color(srgb .123456789012 .234567890123 .345678901234 / .456789012345)");CHECK(fabs(a.c[0]-.123456789012)<1e-12&&fabs(a.alpha-.456789012345)<1e-12&&!a.legacy_srgb,"modern source precision and provenance survive parsing");
 LpColorValue b;CHECK(lp_color_value_convert(&a,LP_COLOR_LAB,&b)==LP_VALUE_OK,"convert extended double colour to D50 Lab");LpColorValue c;CHECK(lp_color_value_convert(&b,LP_COLOR_SRGB,&c)==LP_VALUE_OK&&fabs(a.c[0]-c.c[0])<1e-6&&fabs(a.c[2]-c.c[2])<1e-6,"D50 adaptation round trip bounded error");
 a=color("color(srgb 1.1 -.05 .25)");CHECK(a.c[0]>1&&a.c[1]<0,"extended coordinates not prematurely clamped");
 /* CSS Color4 §14.2.2 steps12-14: all four original-to-clipped deltaEOK
  * values are <.007 (independently evaluated with the reference matrices),
  * hence below .02. Return the original clip before reducing chroma. */
 const double near_boundary[][3]={{1.01,.05,.4},{-.01,.5,.9},{.7,1.01,.2},{.1,.6,1.01}};
 const uint32_t clipped_argb[]={0xffff0d66,0xff0080e6,0xffb3ff33,0xff1a99ff};
 for(size_t i=0;i<4;i++){
  LpColorValue v={{near_boundary[i][0],near_boundary[i][1],near_boundary[i][2]},1,LP_COLOR_SRGB,0,false};uint32_t packed=0;
  CHECK(lp_color_value_argb(&v,&packed)==LP_VALUE_OK&&packed==clipped_argb[i],"local-MINDE preserves original clipped colour below JND");
 }
 LpColorValue far_boundary={{1.4,0,0},1,LP_COLOR_SRGB,0,false};uint32_t mapped=0;
 CHECK(lp_color_value_argb(&far_boundary,&mapped)==LP_VALUE_OK&&mapped!=0xffff0000,"far out-of-gamut colour still requires chroma mapping");
 a=color("color-mix(in srgb, color(srgb .123456789 0 0), color(srgb .123456789 0 0))");CHECK(fabs(a.c[0]-.123456789)<1e-10,"nested mix never recurses through ARGB8");
 LpPreparedGradient *p=gradient("linear-gradient(to right, red, blue)");a=sample(p,.5);CHECK(a.space==LP_COLOR_SRGB&&fabs(a.c[0]-.5)<1e-12&&fabs(a.c[2]-.5)<1e-12,"legacy default interpolation encoded sRGB");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right, color(srgb 1 0 0), color(srgb 0 0 1))");a=sample(p,.5);CHECK(a.space==LP_COLOR_OKLAB,"modern colour syntax selects default Oklab");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in srgb-linear, red, blue)");a=sample(p,.5);CHECK(a.space==LP_COLOR_LINEAR_SRGB&&fabs(a.c[0]-.5)<1e-9,"explicit linear-light interpolation");CHECK(lp_color_value_convert(&a,LP_COLOR_SRGB,&b)==LP_VALUE_OK&&fabs(b.c[0]-.735356983)<1e-8,"linear-light midpoint converts only after interpolation");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in srgb, rgb(255 0 0 / .2), rgb(0 0 255 / .8))");a=sample(p,.5);CHECK(fabs(a.alpha-.5)<1e-12&&fabs(a.c[0]-.2)<1e-12&&fabs(a.c[2]-.8)<1e-12,"interpolation uses premultiplied alpha");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in oklab, oklab(.6 none .1), oklab(.8 -.1 none))");a=sample(p,.5);CHECK(fabs(a.c[0]-.7)<1e-12&&fabs(a.c[1]+.1)<1e-12&&fabs(a.c[2]-.1)<1e-12&&!a.missing,"missing analogous coordinates carry across before mixing");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in srgb, red 60%, lime 20%, blue)");a=sample(p,.4);CHECK(a.c[0]==1&&a.c[1]==0,"decreasing stops monotone fixup retains red before hard edge");a=sample(p,.6);CHECK(a.c[1]>.999999,"coincident stop selects last stop at boundary");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in srgb, red, 25%, blue)");a=sample(p,.25);CHECK(fabs(a.c[0]-.5)<1e-12&&fabs(a.c[2]-.5)<1e-12,"transition hint defines colour midpoint");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in lab, red -25%, blue 125%)");CHECK(fabs(lp_gradient_parameter(p,128,32)-.5)<1e-12,"used line maps box centre to midpoint");LpGradientRaster r;CHECK(lp_gradient_raster(p,2,.5,.5,&r)==LP_VALUE_OK&&r.width==513&&fabs(r.x+.25)<1e-12,"raster retains physical origin phase");lp_gradient_raster_free(&r);CHECK(lp_gradient_raster(p,9,0,0,&r)==LP_VALUE_INVALID,"raster unsupported scale rejected");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(red)");a=sample(p,.5);CHECK(a.c[0]>.999999&&a.c[2]<1e-6,"modern Images4 single stop remains constant");lp_gradient_prepared_free(p);
 p=gradient("radial-gradient(ellipse closest-side in oklab, red, blue)");CHECK(fabs(lp_gradient_parameter(p,128,32))<1e-12&&fabs(lp_gradient_parameter(p,256,32)-1)<1e-12&&fabs(lp_gradient_parameter(p,128,64)-1)<1e-12,"centred ellipse geometry uses separate horizontal/vertical radii");lp_gradient_prepared_free(p);
 p=gradient("radial-gradient(circle farthest-side,red,blue)");CHECK(fabs(lp_gradient_parameter(p,256,32)-1)<1e-12&&fabs(lp_gradient_parameter(p,128,64)-.25)<1e-12,"centred circle farthest-side uses maximum side extent");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(in oklab to right,red,blue)");CHECK(fabs(lp_gradient_parameter(p,256,32)-1)<1e-12,"interpolation method and direction grammar allow either order");lp_gradient_prepared_free(p);
 p=gradient("linear-gradient(to right in srgb,red 0%,80%,blue 50%,white)");LpColorValue boundary;double position=0;CHECK(lp_gradient_prepared_stop(p,1,&boundary,&position)==LP_VALUE_OK&&fabs(position-.8)<1e-6,"hint participates in monotone fixup before later positioned colour");lp_gradient_prepared_free(p);
 LpColorValue unchanged=lp_color_value_from_argb(0xff123456),large={{1e300,1e300,1e300},1,LP_COLOR_SRGB,0,false};b=unchanged;CHECK(lp_color_value_convert(&large,LP_COLOR_LAB,&b)==LP_VALUE_RESOURCE&&b.c[0]==unchanged.c[0],"overflowing finite colour conversion refuses without publishing partial output");
 CHECK(lp_color_value_parse("x",65537,NULL,&a)==LP_VALUE_RESOURCE,"oversize span refused before reading beyond bounded input");
 p=gradient("radial-gradient(oklch(.6 .1 200),white)");CHECK(lp_gradient_prepared_stop_count(p)==2,"radial modern colour first stop is not mistaken for radius header");lp_gradient_prepared_free(p);
 const char *bad_rgb[]={"rgb(1,,2,3)","rgb(1 2 3 .5)","rgb(1 2/3)","rgb(1,2,3/.5)"};for(unsigned i=0;i<sizeof(bad_rgb)/sizeof(*bad_rgb);i++)CHECK(lp_color_value_parse(bad_rgb[i],strlen(bad_rgb[i]),NULL,&a)!=LP_VALUE_OK,"malformed rgb alpha/separator grammar never succeeds");
 const char *invalid[]={"linear-gradient(red, not-a-color, blue)","linear-gradient(red 20zz, blue)","linear-gradient(red,,blue)","linear-gradient(to left right, red, blue)","linear-gradient(red 20%, 30%)"};LpGradientUnits u={16,16,640,480};LpPreciseGradient *g=NULL;
 for(unsigned i=0;i<sizeof(invalid)/sizeof(*invalid);i++){LpValueStatus s=lp_gradient_value_parse(invalid[i],strlen(invalid[i]),NULL,u,&g);CHECK(s!=LP_VALUE_OK&&g==NULL,"bad stop or grammar refuses whole value without partial/truncated success");}
 char many[8192]="linear-gradient(to right,";for(int i=0;i<64;i++)strcat(many,i?",red":"red");strcat(many,")");
 CHECK(lp_gradient_value_parse(many,strlen(many),NULL,u,&g)==LP_VALUE_OK&&lp_gradient_prepare(g,256,64,&p)==LP_VALUE_OK&&lp_gradient_prepared_stop_count(p)==64,"all64 valid stops retained authoritatively without16stop inspection truncation");lp_gradient_value_free(g);lp_gradient_prepared_free(p);g=NULL;
 many[strlen(many)-1]=0;strcat(many,",red)");CHECK(lp_gradient_value_parse(many,strlen(many),NULL,u,&g)==LP_VALUE_RESOURCE&&!g,"65th valid stop explicit resource rejection");
 const char nul[]="red\0blue";CHECK(lp_color_value_parse(nul,sizeof(nul)-1,NULL,&a)==LP_VALUE_INVALID,"embedded NUL cannot silently truncate colour span");
 const char *source="linear-gradient(in oklab, red, blue)";CHECK(lp_gradient_value_parse(source,strlen(source),NULL,u,&g)==LP_VALUE_OK,"parse clone source");LpPreciseGradient *clone=lp_gradient_value_clone(g);lp_gradient_value_free(g);CHECK(clone&&lp_gradient_prepare(clone,256,64,&p)==LP_VALUE_OK,"sparse gradient clone independent of freed original");lp_gradient_value_free(clone);lp_gradient_prepared_free(p);
 printf("1..%d\n",checks);return failures?1:0;
}
