#include "../lp_shadow_native.h"
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <time.h>
static int count,failures;
#define CHECK(c,n) do{count++;if(c)printf("ok %d - %s\n",count,n);else{failures++;printf("not ok %d - %s\n",count,n);}}while(0)
static double sample(const LpShadowMask *m,double x,double y){int ix=(int)floor((x-m->x)*m->scale),iy=(int)floor((y-m->y)*m->scale);return ix<0||iy<0||ix>=(int)m->width||iy>=(int)m->height?0:m->alpha[(size_t)iy*m->stride+(unsigned)ix]/255.;}
int main(void){
 LpShadowRequest q={0};q.width=128;q.height=72;q.scale=2;q.blur=8;LpShadowMask m;
 CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"build sigma4 Gaussian mask");
 double error=0;for(int k=0;k<32;k++){
  double x=-.25-k*.5,expected=.5*erfc(-x/(sqrt(2.)*4)),actual=sample(&m,x,36.25),d=fabs(expected-actual);if(d>error)error=d;
 }
 CHECK(error<=.5/255.+.0001,"straight edge matches independent analytic Gaussian CDF within A8 quantization");
 CHECK(sample(&m,64.25,36.25)==0,"outer knockout removes whole opaque border-box regardless background");
 CHECK(sample(&m,-50,36.25)==0,"finite4sigma bounds have zero outside support");
 lp_shadow_mask_free(&m);CHECK(m.alpha==NULL&&m.width==0,"free clears owned mask");
 q.blur=0;q.dx=8;q.dy=6;
 CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"zero blur hard shadow");
 CHECK(sample(&m,130.25,40.25)==1&&sample(&m,126.25,40.25)==0,"zero blur exact offset and knockout");lp_shadow_mask_free(&m);
 q.dx=.25;q.dy=0;q.scale=1;q.phase_x=.5;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"fractional hard-shadow set difference");CHECK(fabs(sample(&m,128,36)-.25)<=.5/255.,"coincident fractional edges use geometric difference not coverage product");lp_shadow_mask_free(&m);q.scale=2;q.phase_x=0;
 q.dx=0;q.dy=0;q.spread=-65;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_EMPTY,"collapsed outer source is empty");
 q.spread=100;q.inset=1;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"collapsed inset hole gives full padding shadow");CHECK(sample(&m,64.25,36.25)==1,"collapsed inset hole opaque centre");lp_shadow_mask_free(&m);
 q.spread=0;q.border[0]=4;q.border[1]=8;q.border[2]=6;q.border[3]=2;q.dx=8;
 CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"nonuniform inset padding clip");CHECK(sample(&m,1.25,20.25)==0&&sample(&m,3.25,20.25)==1,"inset clip respects actual left border width");lp_shadow_mask_free(&m);
 q.phase_x=.25;q.phase_y=.75;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_OK,"fractional device origin accepted");CHECK(fabs(m.x*q.scale+q.phase_x-round(m.x*q.scale+q.phase_x))<1e-9,"mask origin aligns to physical pixels including phase");lp_shadow_mask_free(&m);
 q.blur=-1;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_INVALID&&!m.alpha,"negative blur rejected without fallback");q.blur=8;q.scale=9;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_INVALID,"unsupported raster scale rejected");q.scale=2;q.width=100000;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_RESOURCE,"oversize mask explicit resource rejection");q.width=1000;q.height=1000;q.blur=200;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_RESOURCE,"convolution work budget explicit rejection");q.width=NAN;CHECK(lp_shadow_mask_build(&q,&m)==LP_SHADOW_INVALID,"nonfinite input rejected");
 memset(&q,0,sizeof(q));q.width=256;q.height=96;q.scale=2;q.blur=15;q.spread=-3;q.dy=10;clock_t start=clock();for(int i=0;i<5;i++){LpShadowStatus status=lp_shadow_mask_build(&q,&m);if(status!=LP_SHADOW_OK)return 2;lp_shadow_mask_free(&m);}printf("COST tailwind-shadow-lg-first mean_ms=%.3f scale2 iterations5\n",1000.*(double)(clock()-start)/CLOCKS_PER_SEC/5);
 printf("1..%d\n",count);return failures?1:0;
}
