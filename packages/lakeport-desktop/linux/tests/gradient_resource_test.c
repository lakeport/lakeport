#include "../lp_color_gradient.h"
#include <stdio.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failed++;printf("not ok %d - %s\n",checks,n);}}while(0)
static LpPreparedGradient *prepare(const char *css,double width,double height){
 LpPreciseGradient *g=NULL;LpPreparedGradient *p=NULL;LpGradientUnits units={16,16,1920,1080};
 bool ok=lp_gradient_value_parse(css,strlen(css),NULL,units,&g)==LP_VALUE_OK&&lp_gradient_prepare(g,width,height,&p)==LP_VALUE_OK;
 CHECK(ok,"prepare resource-bound gradient without changing authored stops");lp_gradient_value_free(g);return p;
}
int main(void){
 LpPreparedGradient *full=prepare("linear-gradient(to right,#123456,#123456)",1920,1080);LpGradientRaster raster={0};
 LpValueStatus status=lp_gradient_raster(full,1,0,0,&raster);
 CHECK(status==LP_VALUE_OK&&raster.width==1920&&raster.height==1080,"simple full-HD gradient fits actual work and memory bounds");
 if(status==LP_VALUE_OK)CHECK(raster.pixels[0]==0xff123456&&raster.pixels[960+540*1920]==0xff123456&&raster.pixels[1919+1079*1920]==0xff123456,"large constant gradient retains independently specified opaque pixel colour");
 lp_gradient_raster_free(&raster);
 LpPreparedGradient *maximum=prepare("linear-gradient(to right,red,blue)",1024,1024);status=lp_gradient_raster(maximum,2,0,0,&raster);
 CHECK(status==LP_VALUE_OK&&raster.width==2048&&raster.height==2048,"simple DPR2 gradient reaches existing4M-pixel cap");
 if(status==LP_VALUE_OK)CHECK(raster.pixels[0]==0xffff0000&&raster.pixels[1024]==0xff7f0080&&raster.pixels[2047]==0xff0000ff,"maximum-size legacy-sRGB ramp samples exact analytical endpoints and midpoint");
 lp_gradient_raster_free(&raster);
 CHECK(lp_gradient_raster(maximum,2,.5,.5,&raster)==LP_VALUE_RESOURCE&&!raster.pixels&&!raster.width,"fractional phase cannot bypass4M-pixel cap");lp_gradient_prepared_free(maximum);
 LpPreparedGradient *wide=prepare("linear-gradient(red,blue)",4097,1);
 CHECK(lp_gradient_raster(wide,1,0,0,&raster)==LP_VALUE_RESOURCE&&!raster.pixels,"4096-axis bound remains enforced");lp_gradient_prepared_free(wide);
 LpPreparedGradient *area=prepare("linear-gradient(red,blue)",2048,2049);
 CHECK(lp_gradient_raster(area,1,0,0,&raster)==LP_VALUE_RESOURCE&&!raster.pixels,"4M-pixel area bound remains enforced");lp_gradient_prepared_free(area);
 char dense[4096]="linear-gradient(to right,";
 for(unsigned i=0;i<64;i++){strcat(dense,i?",#123456 0%":"#123456 0%");}strcat(dense,")");
 LpPreparedGradient *expensive=prepare(dense,2048,1024);
 CHECK(lp_gradient_prepared_stop_count(expensive)==64,"resource stress retains all64 coincident stops");
 CHECK(lp_gradient_raster(expensive,1,0,0,&raster)==LP_VALUE_RESOURCE&&!raster.pixels&&!raster.width&&!raster.height,"actual stop-probe work exhausts128M budget without publishing partial pixels");lp_gradient_prepared_free(expensive);
 CHECK(lp_gradient_raster(full,1,0,0,&raster)==LP_VALUE_OK,"resource failure does not spend a later raster's call-local budget");lp_gradient_raster_free(&raster);lp_gradient_prepared_free(full);
 printf("1..%d\n",checks);return failed?1:0;
}
