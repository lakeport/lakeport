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
#include "shadow_d2d.inc"
static IWICImagingFactory *wic;static IWICBitmap *bitmap;static ID2D1Factory *factory;static ID2D1RenderTarget *rt;static ID2D1SolidColorBrush *brush;
static const char *case_name;static int total,failed,case_failed;static unsigned max_delta;static UINT width,height;
static void need(HRESULT hr){if(FAILED(hr)){fprintf(stderr,"SHADOW_D2D_ERROR %08lx\n",(unsigned long)hr);exit(2);}}
static void begin_case(const char *name,LpComputedStyle *cs,float w,float h,float *radii,int dpr,float origin_x,float origin_y){
 case_name=name;case_failed=0;width=360*dpr;height=240*dpr;
 need(wic->CreateBitmap(width,height,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,&bitmap));
 D2D1_RENDER_TARGET_PROPERTIES props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96*dpr,96*dpr);
 need(factory->CreateWicBitmapRenderTarget(bitmap,props,&rt));need(rt->CreateSolidColorBrush(D2D1::ColorF(0,0),&brush));
 LpwPaintCtx app={};app.rt=rt;app.factory=factory;Painter p={};p.ctx=&app;p.solid=brush;
 rt->BeginDraw();rt->Clear(D2D1::ColorF(1,1,1));rt->SetTransform(D2D1::Matrix3x2F::Translation(origin_x,origin_y));
 paint_outer_shadows(&p,cs,w,h,radii);paint_background(&p,cs,w,h,radii);paint_inset_shadows(&p,cs,w,h,radii);paint_borders(&p,cs,w,h,radii);need(rt->EndDraw());
}
static void probe(const char *name,int x,int y,uint32_t expected){
 uint32_t actual;WICRect rect={x,y,1,1};need(bitmap->CopyPixels(&rect,4,4,(BYTE*)&actual));unsigned delta=0;
 for(unsigned k=0;k<4;k++){unsigned a=(actual>>(8*k))&255,b=(expected>>(8*k))&255,d=a>b?a-b:b-a;if(d>delta)delta=d;}
 total++;if(delta>max_delta)max_delta=delta;if(delta>1){failed++;case_failed++;printf("FAIL %s/%s expected=%08x actual=%08x delta=%u\n",case_name,name,expected,actual,delta);}
}
static void end_case(const char *directory){
 char path[4096];snprintf(path,sizeof(path),"%s/%s.png",directory,case_name);wchar_t filename[4096];MultiByteToWideChar(CP_UTF8,0,path,-1,filename,4096);
 IWICStream *stream=NULL;IWICBitmapEncoder *encoder=NULL;IWICBitmapFrameEncode *frame=NULL;
 need(wic->CreateStream(&stream));need(stream->InitializeFromFilename(filename,GENERIC_WRITE));need(wic->CreateEncoder(GUID_ContainerFormatPng,NULL,&encoder));need(encoder->Initialize(stream,WICBitmapEncoderNoCache));need(encoder->CreateNewFrame(&frame,NULL));need(frame->Initialize(NULL));need(frame->SetSize(width,height));WICPixelFormatGUID format=GUID_WICPixelFormat32bppBGRA;need(frame->SetPixelFormat(&format));need(frame->WriteSource(bitmap,NULL));need(frame->Commit());need(encoder->Commit());
 frame->Release();encoder->Release();stream->Release();brush->Release();rt->Release();bitmap->Release();printf("CASE %s failures=%d\n",case_name,case_failed);
}
#include "shadow_cases.inc"
int main(int argc,char **argv){if(argc!=2)return 2;need(CoInitializeEx(NULL,COINIT_MULTITHREADED));need(CoCreateInstance(CLSID_WICImagingFactory,NULL,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&wic)));need(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,&factory));run_matrix(argv[1]);factory->Release();wic->Release();CoUninitialize();printf("SHADOW_SAMPLES total=%d failed=%d max_delta=%u tolerance=1\n",total,failed,max_delta);return failed?1:0;}
