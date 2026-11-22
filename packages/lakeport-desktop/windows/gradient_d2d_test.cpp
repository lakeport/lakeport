#define NOMINMAX
#include <windows.h>
#include <wincodec.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "render_d2d.h"
#include "lp_native_pure.h"
#include "lp_shadow_native.h"
#define M_PI 3.14159265358979323846
static inline float fmaxf_(float a,float b){return a>b?a:b;}
static inline float fminf_(float a,float b){return a<b?a:b;}
#include "gradient_d2d.inc"
static IWICImagingFactory *wic;static IWICBitmap *bitmap;static ID2D1Factory *factory;static ID2D1RenderTarget *rt;static ID2D1SolidColorBrush *brush;
static LpCssStylesheet sheet;static LpComputedStyle style;static int origin_device_x,origin_device_y;
static const char *case_name;static int total,failed,case_failed;static unsigned max_delta;static UINT width,height;
static void need(HRESULT hr){if(FAILED(hr)){fprintf(stderr,"SHADOW_D2D_ERROR %08lx\n",(unsigned long)hr);exit(2);}}
static void begin_case(const char *name,const char *class_name,double w,double h,double dpr,double phase_x,double phase_y){
 case_name=name;case_failed=0;width=(UINT)(320*dpr);height=(UINT)(160*dpr);
 char *classes[]={(char*)class_name};LpNodeStyle record={};record.classes=classes;record.class_count=1;LpStyleQueryNode query={};query.record=&record;query.tag_kind=LP_TAG_KIND_DIV;
 LpViewport viewport=lp_viewport_make(640,480,1,1,false);lpcss_cascade_compute(&sheet,&query,NULL,viewport,&style);
 need(wic->CreateBitmap(width,height,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,&bitmap));
 D2D1_RENDER_TARGET_PROPERTIES props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),(float)(96*dpr),(float)(96*dpr));
 need(factory->CreateWicBitmapRenderTarget(bitmap,props,&rt));need(rt->CreateSolidColorBrush(D2D1::ColorF(0,0),&brush));
 LpwPaintCtx app={};app.rt=rt;app.factory=factory;Painter p={};p.ctx=&app;p.solid=brush;
 double x=32+phase_x/dpr,y=48+phase_y/dpr;origin_device_x=(int)floor(x*dpr);origin_device_y=(int)floor(y*dpr);
 rt->BeginDraw();rt->Clear(D2D1::ColorF(1,1,1));rt->SetTransform(D2D1::Matrix3x2F::Translation((float)x,(float)y));
 float radii[4]={0,0,0,0};paint_background(&p,&style,(float)w,(float)h,radii);need(rt->EndDraw());
}
static void probe(const char *name,int x,int y,uint32_t expected){
 uint32_t actual;WICRect rect={x+origin_device_x,y+origin_device_y,1,1};need(bitmap->CopyPixels(&rect,4,4,(BYTE*)&actual));unsigned delta=0;
 for(unsigned k=0;k<4;k++){unsigned a=(actual>>(8*k))&255,b=(expected>>(8*k))&255,d=a>b?a-b:b-a;if(d>delta)delta=d;}
 total++;if(delta>max_delta)max_delta=delta;if(delta>1){failed++;case_failed++;printf("FAIL %s/%s expected=%08x actual=%08x delta=%u\n",case_name,name,expected,actual,delta);}
}
static const char *output_directory;
static void end_case(void){
 const char *directory=output_directory;
 char path[4096];snprintf(path,sizeof(path),"%s/%s.png",directory,case_name);wchar_t filename[4096];MultiByteToWideChar(CP_UTF8,0,path,-1,filename,4096);
 IWICStream *stream=NULL;IWICBitmapEncoder *encoder=NULL;IWICBitmapFrameEncode *frame=NULL;
 need(wic->CreateStream(&stream));need(stream->InitializeFromFilename(filename,GENERIC_WRITE));need(wic->CreateEncoder(GUID_ContainerFormatPng,NULL,&encoder));need(encoder->Initialize(stream,WICBitmapEncoderNoCache));need(encoder->CreateNewFrame(&frame,NULL));need(frame->Initialize(NULL));need(frame->SetSize(width,height));WICPixelFormatGUID format=GUID_WICPixelFormat32bppBGRA;need(frame->SetPixelFormat(&format));need(frame->WriteSource(bitmap,NULL));need(frame->Commit());need(encoder->Commit());
 frame->Release();encoder->Release();stream->Release();brush->Release();rt->Release();bitmap->Release();lp_computed_style_free(&style);printf("CASE %s failures=%d\n",case_name,case_failed);
}
#include "gradient_cases.inc"
int main(int argc,char **argv){
 if(argc!=3)return 2;size_t length=0;char *bytes=jm_read_file(argv[2],&length),error[256];
 if(!bytes||!lpcss_parse((const uint8_t*)bytes,length,&sheet,error,sizeof(error))){free(bytes);return 2;}free(bytes);
 need(CoInitializeEx(NULL,COINIT_MULTITHREADED));need(CoCreateInstance(CLSID_WICImagingFactory,NULL,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&wic)));need(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,&factory));
 output_directory=argv[1];run_matrix();factory->Release();wic->Release();CoUninitialize();lpcss_stylesheet_free(&sheet);printf("GRADIENT_D2D total=%d failed=%d max_delta=%u tolerance=1\n",total,failed,max_delta);return failed?1:0;
}
