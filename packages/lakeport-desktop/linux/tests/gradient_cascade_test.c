#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static LpCssStylesheet sheet;static LpComputedStyle style;static LpGradientRaster raster;static const char *case_name;static int total,failed,case_failed,gates;static unsigned max_delta;
static void begin_case(const char *name,const char *class_name,double width,double height,double scale,double phase_x,double phase_y){
 case_name=name;case_failed=0;char *classes[]={(char*)class_name};LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;LpStyleQueryNode node={0};node.record=&rec;node.tag_kind=LP_TAG_KIND_DIV;LpViewport viewport=lp_viewport_make(640,480,1,1,false);lpcss_cascade_compute(&sheet,&node,NULL,viewport,&style);memset(&raster,0,sizeof(raster));
 LpPreparedGradient *prepared=NULL;LpValueStatus status=style.precise_gradient?lp_gradient_prepare(style.precise_gradient,width,height,&prepared):LP_VALUE_UNSUPPORTED;
 if(status==LP_VALUE_OK)status=lp_gradient_raster(prepared,scale,phase_x,phase_y,&raster);
 lp_gradient_prepared_free(prepared);
 if(status!=LP_VALUE_OK){gates++;printf("GATE %s status=%d\n",name,(int)status);}
}
static void probe(const char *name,int x,int y,uint32_t expected){
 uint32_t actual=style.background_color;if(!actual)actual=0xffffffff;
 if(raster.pixels&&x>=0&&y>=0&&x<(int)raster.width&&y<(int)raster.height){
  uint32_t p=raster.pixels[(size_t)y*raster.width+(unsigned)x],a=p>>24,channels[3];
  for(unsigned i=0;i<3;i++){unsigned shift=(2-i)*8,c=(p>>shift)&255,b=(actual>>shift)&255;channels[i]=c+(b*(255-a)+127)/255;}
  actual=0xff000000u|(channels[0]<<16)|(channels[1]<<8)|channels[2];
 }
 unsigned delta=0;for(unsigned i=0;i<4;i++){unsigned a=(actual>>(i*8))&255,b=(expected>>(i*8))&255,d=a>b?a-b:b-a;if(d>delta)delta=d;}if(delta>max_delta)max_delta=delta;
 total++;if(delta>1){failed++;case_failed++;printf("FAIL %s/%s expected=%08x actual=%08x delta=%u\n",case_name,name,expected,actual,delta);}
}
static void end_case(void){printf("CASE %s failures=%d\n",case_name,case_failed);lp_gradient_raster_free(&raster);lp_computed_style_free(&style);}
#include "gradient_cases.inc"
int main(int argc,char **argv){if(argc!=2)return 2;size_t length=0;char *bytes=jm_read_file(argv[1],&length),error[256];if(!bytes||!lpcss_parse((uint8_t*)bytes,length,&sheet,error,sizeof(error))){fprintf(stderr,"actual LPCS decode failed\n");free(bytes);return 2;}free(bytes);run_matrix();lpcss_stylesheet_free(&sheet);printf("GRADIENT_SAMPLES total=%d failed=%d gates=%d max_delta=%u tolerance=1\n",total,failed,gates,max_delta);return failed||gates?1:0;}
