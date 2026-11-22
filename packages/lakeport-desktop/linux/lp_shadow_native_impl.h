/* Private implementation included once by lp_native_pure.c. */
#include "lp_shadow_native.h"
typedef struct { double x,y,w,h,rx[4],ry[4]; } LpShadowRect;
static double lps_min(double a,double b) { return a<b?a:b; }
static double lps_max(double a,double b) { return a>b?a:b; }
static void lps_normalize(LpShadowRect *r) {
    double f=1, sums[4]={r->rx[0]+r->rx[1],r->rx[3]+r->rx[2],r->ry[0]+r->ry[3],r->ry[1]+r->ry[2]};
    for(int i=0;i<4;i++) if(sums[i]>0) f=lps_min(f,(i<2?r->w:r->h)/sums[i]);
    for(int i=0;i<4;i++){r->rx[i]*=f;r->ry[i]*=f;}
}
static double lps_grow_radius(double radius,double grow) {
    if(grow>0 && radius<grow) { double t=radius/grow-1; return radius+grow*(1+t*t*t); }
    return lps_max(0,radius+grow);
}
static LpShadowRect lps_grow(LpShadowRect r,double grow,double dx,double dy) {
    r.x+=dx-grow;r.y+=dy-grow;r.w+=2*grow;r.h+=2*grow;
    for(int i=0;i<4;i++){r.rx[i]=lps_grow_radius(r.rx[i],grow);r.ry[i]=lps_grow_radius(r.ry[i],grow);}
    if(r.w>0&&r.h>0)lps_normalize(&r);
    return r;
}
/* Exact vertical interval inside an elliptical rounded rectangle. */
static void lps_interval(const LpShadowRect *r,double x,double *lo,double *hi) {
    *lo=0;*hi=0;
    if(r->w<=0||r->h<=0||x<r->x||x>r->x+r->w)return;
    double a=r->y,b=r->y+r->h;
    for(int i=0;i<4;i++) {
        double rx=r->rx[i],ry=r->ry[i]; if(rx<=0||ry<=0)continue;
        int right=i==1||i==2,bottom=i>=2;
        double cx=right?r->x+r->w-rx:r->x+rx;
        if((right&&x>cx)||(!right&&x<cx)){
            double t=(x-cx)/rx,v=ry*(1-sqrt(lps_max(0,1-t*t)));
            if(bottom)b=lps_min(b,r->y+r->h-v);else a=lps_max(a,r->y+v);
        }
    }
    *lo=a;*hi=b;
}
/* 16-point Gauss-Legendre area integration. Analytic straight-edge coverage;
 * integration restricted to the pixel and the shape's horizontal extent. */
static double lps_cover(const LpShadowRect *r,double x,double y,double step) {
    static const double nodes[8]={.09501250983763744,.2816035507792589,.4580167776572274,.6178762444026438,.755404408355003,.8656312023878318,.9445750230732326,.9894009349916499};
    static const double weights[8]={.1894506104550685,.1826034150449236,.1691565193950025,.1495959888165767,.1246289712555339,.0951585116824928,.0622535239386479,.0271524594117541};
    if(r->w<=0||r->h<=0||x+step<=r->x||x>=r->x+r->w||y+step<=r->y||y>=r->y+r->h)return 0;
    double lo0,hi0,lo1,hi1;
    lps_interval(r,x,&lo0,&hi0);lps_interval(r,x+step,&lo1,&hi1);
    if(x>=r->x&&x+step<=r->x+r->w&&y>=lps_max(lo0,lo1)&&y+step<=lps_min(hi0,hi1))return 1;
    double left=lps_max(x,r->x),right=lps_min(x+step,r->x+r->w),mid=(left+right)*.5,half=(right-left)*.5,sum=0;
    for(int i=0;i<8;i++)for(int sign=-1;sign<=1;sign+=2){
        double lo,hi;lps_interval(r,mid+sign*nodes[i]*half,&lo,&hi);
        sum+=weights[i]*lps_max(0,lps_min(y+step,hi)-lps_max(y,lo));
    }
    return lps_min(1,sum*half/(step*step));
}
/* Hard shadows are geometric set differences, not products of independently
 * antialiased coverages (which would darken fractional coincident edges). */
static double lps_difference(const LpShadowRect *shape,const LpShadowRect *hole,double x,double y,double step) {
    static const double nodes[8]={.09501250983763744,.2816035507792589,.4580167776572274,.6178762444026438,.755404408355003,.8656312023878318,.9445750230732326,.9894009349916499};
    static const double weights[8]={.1894506104550685,.1826034150449236,.1691565193950025,.1495959888165767,.1246289712555339,.0951585116824928,.0622535239386479,.0271524594117541};
    if(lps_cover(shape,x,y,step)==0)return 0;
    double cuts[6]={x,x+step,shape->x,shape->x+shape->w,hole->x,hole->x+hole->w},sum=0;
    for(int i=1;i<6;i++){double v=cuts[i];int j=i;while(j>0&&cuts[j-1]>v){cuts[j]=cuts[j-1];j--;}cuts[j]=v;}
    for(int j=0;j<5;j++){
        double left=lps_max(x,cuts[j]),right=lps_min(x+step,cuts[j+1]);if(right<=left)continue;
        double mid=(left+right)*.5,half=(right-left)*.5;
        for(int i=0;i<8;i++)for(int sign=-1;sign<=1;sign+=2){
            double a,b,c,d,xx=mid+sign*nodes[i]*half;lps_interval(shape,xx,&a,&b);lps_interval(hole,xx,&c,&d);
            a=lps_max(y,a);b=lps_min(y+step,b);
            double length=lps_max(0,b-a)-lps_max(0,lps_min(b,d)-lps_max(a,c));sum+=weights[i]*lps_max(0,length)*half;
        }
    }
    return lps_min(1,sum/(step*step));
}
void lp_shadow_mask_free(LpShadowMask *m) { if(m){free(m->alpha);memset(m,0,sizeof(*m));} }
LpShadowStatus lp_shadow_mask_build(const LpShadowRequest *q,LpShadowMask *out) {
    if(!out)return LP_SHADOW_INVALID;
    memset(out,0,sizeof(*out));
    if(!q)return LP_SHADOW_INVALID;
    double vals[]={q->width,q->height,q->dx,q->dy,q->blur,q->spread,q->scale,q->phase_x,q->phase_y};
    for(unsigned i=0;i<sizeof(vals)/sizeof(vals[0]);i++)if(!isfinite(vals[i]))return LP_SHADOW_INVALID;
    if(q->width<0||q->height<0||q->blur<0||q->scale<=0||q->scale>8||q->phase_x<0||q->phase_x>=1||q->phase_y<0||q->phase_y>=1||(q->inset!=0&&q->inset!=1))return LP_SHADOW_INVALID;
    LpShadowRect border={0,0,q->width,q->height,{0},{0}};
    for(int i=0;i<4;i++){
        if(!isfinite(q->rx[i])||!isfinite(q->ry[i])||!isfinite(q->border[i])||q->rx[i]<0||q->ry[i]<0||q->border[i]<0)return LP_SHADOW_INVALID;
        border.rx[i]=q->rx[i];border.ry[i]=q->ry[i];
    }
    if(q->width==0||q->height==0)return LP_SHADOW_EMPTY;
    lps_normalize(&border);
    LpShadowRect clip=border;
    if(q->inset){
        clip.x=q->border[3];clip.y=q->border[0];clip.w-=q->border[1]+q->border[3];clip.h-=q->border[0]+q->border[2];
        if(clip.w<=0||clip.h<=0)return LP_SHADOW_EMPTY;
        for(int i=0;i<4;i++){
            clip.rx[i]=lps_max(0,border.rx[i]-q->border[(i==1||i==2)?1:3]);
            clip.ry[i]=lps_max(0,border.ry[i]-q->border[i>=2?2:0]);
        }
        lps_normalize(&clip);
    }
    LpShadowRect source=lps_grow(clip,q->inset?-q->spread:q->spread,q->dx,q->dy);
    if(!q->inset&&(source.w<=0||source.h<=0))return LP_SHADOW_EMPTY;
    double sigma=q->blur*.5*q->scale, radius_d=ceil(4*sigma);
    if(radius_d>4096)return LP_SHADOW_RESOURCE;
    int radius=(int)radius_d;
    LpShadowRect bounds=q->inset?clip:source;
    double x0=floor(bounds.x*q->scale+q->phase_x)-radius-1,y0=floor(bounds.y*q->scale+q->phase_y)-radius-1;
    double x1=ceil((bounds.x+bounds.w)*q->scale+q->phase_x)+radius+1,y1=ceil((bounds.y+bounds.h)*q->scale+q->phase_y)+radius+1;
    double wd=x1-x0,hd=y1-y0;
    if(!isfinite(wd)||!isfinite(hd)||wd>4096||hd>4096||wd<1||hd<1)return LP_SHADOW_RESOURCE;
    uint32_t w=(uint32_t)wd,h=(uint32_t)hd;size_t n=(size_t)w*h;
    if(n>4u*1024u*1024u || (radius && (double)n*(2*radius+1)*2>1024000000.0))return LP_SHADOW_RESOURCE;
    float *a=(float*)malloc(n*sizeof(float)),*b=radius?(float*)malloc(n*sizeof(float)):NULL;
    uint8_t *pixels=(uint8_t*)malloc(n);
    double *kernel=radius?(double*)malloc((size_t)(2*radius+1)*sizeof(double)):NULL;
    if(!a||!pixels||(radius&&(!b||!kernel))){free(a);free(b);free(pixels);free(kernel);return LP_SHADOW_OOM;}
    double ox=(x0-q->phase_x)/q->scale,oy=(y0-q->phase_y)/q->scale,step=1/q->scale;
    for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++){
        double c=lps_cover(&source,ox+x*step,oy+y*step,step);
        a[(size_t)y*w+x]=(float)(q->inset?1-c:c);
    }
    if(radius){
        double sum=0,den=sqrt(2.0)*sigma;
        for(int k=-radius;k<=radius;k++){double v=.5*(erf((k+.5)/den)-erf((k-.5)/den));kernel[k+radius]=v;sum+=v;}
        for(int k=0;k<2*radius+1;k++)kernel[k]/=sum;
        for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++){
            double v=0;for(int k=-radius;k<=radius;k++){int xx=(int)x+k;v+=kernel[k+radius]*(xx<0||xx>=(int)w?(q->inset?1:0):a[(size_t)y*w+(uint32_t)xx]);}b[(size_t)y*w+x]=(float)v;
        }
        for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++){
            double v=0;for(int k=-radius;k<=radius;k++){int yy=(int)y+k;v+=kernel[k+radius]*(yy<0||yy>=(int)h?(q->inset?1:0):b[(size_t)(uint32_t)yy*w+x]);}a[(size_t)y*w+x]=(float)v;
        }
    }
    for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++){
        double px=ox+x*step,py=oy+y*step;
        double c=lps_cover(&clip,px,py,step),v=a[(size_t)y*w+x]*(q->inset?c:1-c);
        if(!radius)v=q->inset?lps_difference(&clip,&source,px,py,step):lps_difference(&source,&clip,px,py,step);
        pixels[(size_t)y*w+x]=(uint8_t)floor(lps_min(1,lps_max(0,v))*255+.5);
    }
    free(a);free(b);free(kernel);
    out->alpha=pixels;out->width=w;out->height=h;out->stride=w;out->x=ox;out->y=oy;out->scale=q->scale;
    return LP_SHADOW_OK;
}
