/* Production Direct2D painter, DirectWrite and owning frame; no application or GUI. */
#include "render_d2d.cpp"
#include <assert.h>
extern "C" void motion_add(LpViewMirror*);
extern "C" void motion_target(LpViewMirror*);
extern "C" void motion_flip(LpViewMirror*,bool,bool);
static void near_color(uint32_t a,uint32_t b){for(unsigned s=0;s<32;s+=8)if(abs((int)((a>>s)&255)-(int)((b>>s)&255))>2){fprintf(stderr,"pixel %08x expected %08x\n",a,b);abort();}}
static void render(LpNativeFrame *frame,LpTextMeasurer *tm,ID2D1Factory *factory,IWICImagingFactory *wic,uint32_t *pixels){
 IWICBitmap *bmp=NULL;assert(SUCCEEDED(wic->CreateBitmap(240,60,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,&bmp)));
 ID2D1RenderTarget *rt=NULL;assert(SUCCEEDED(factory->CreateWicBitmapRenderTarget(bmp,D2D1::RenderTargetProperties(),&rt)));
 LpwPaintCtx ctx={};ctx.factory=factory;ctx.rt=rt;ctx.measurer=tm;ctx.mirror=lp_native_frame_mirror(frame);ctx.doc=lp_native_frame_document(frame);ctx.vp=lp_viewport_make(640,480,1,1,false);ctx.ghost_id=-1;
 Painter p={};p.ctx=&ctx;p.vw=240;p.vh=60;assert(SUCCEEDED(rt->CreateSolidColorBrush(D2D1::ColorF(0,0,0,1),&p.solid)));
 rt->BeginDraw();rt->Clear(D2D1::ColorF(0,0));{PaintMirrorScope scope(ctx.mirror);paint_node(&p,lp_native_frame_find(frame,100),D2D1::IdentityMatrix(),true,D2D1::RectF(0,0,240,60));}assert(SUCCEEDED(rt->EndDraw()));
 assert(SUCCEEDED(bmp->CopyPixels(NULL,240*4,240*60*4,(BYTE*)pixels)));p.solid->Release();free(p.bounds);free(p.bounds_state);rt->Release();bmp->Release();
}
int main(int argc,char **argv){assert(argc==2);CoInitializeEx(NULL,COINIT_MULTITHREADED);IWICImagingFactory *wic=NULL;assert(SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory,NULL,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&wic))));ID2D1Factory *factory=NULL;assert(SUCCEEDED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,&factory)));
 FILE *f=fopen(argv[1],"rb");assert(f);fseek(f,0,SEEK_END);size_t len=ftell(f);rewind(f);unsigned char *bytes=(unsigned char*)malloc(len);assert(fread(bytes,1,len,f)==len);fclose(f);
 LpTextMeasurer *tm=lp_measurer_create(1,1);assert(tm);LpNativeHostCallbacks cb=lp_measurer_dwrite_callbacks(tm);LpNativeError err={};LpNativeEngine *engine=NULL;assert(lp_native_engine_create(&cb,&engine,&err)==LP_NATIVE_READY);LpNativeStylesheet *sheet=NULL;assert(lp_native_stylesheet_parse(bytes,len,&sheet,&err)==LP_NATIVE_READY);free(bytes);
 LpViewMirror mirror;lp_mirror_init(&mirror);motion_add(&mirror);LpInteractionState inter={-1,-1,-1,-1,-1,NULL,0,0};LpNativeFrameRequest r={};r.host_epoch=LpEpoch{42,1,1};r.mirror=&mirror;r.stylesheet=sheet;r.viewport=lp_viewport_make(640,480,1,1,false);r.interaction=&inter;LpNativeFrame *frame=NULL;
 assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);motion_target(&mirror);r.sample_time_ms=100;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);r.sample_time_ms=600;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);
 uint32_t pixels[240*60];render(frame,tm,factory,wic,pixels);near_color(pixels[20*240+5],0);near_color(pixels[20*240+40],0x994d4d4d);near_color(pixels[240+75],0x994d0000);near_color(pixels[20*240+128],0x99004d00);near_color(pixels[43*240+75],0x9900004d);near_color(pixels[20*240+25],0x994d4d00);bool red=false;for(int y=8;y<32;y++)for(int x=27;x<128;x++){uint32_t p=pixels[y*240+x];if(((p>>16)&255)>((p>>8)&255)+10&&((p>>16)&255)>(p&255)+10)red=true;}assert(red);
 r.motion_policy=LP_NATIVE_MOTION_AT_REST;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);render(frame,tm,factory,wic,pixels);near_color(pixels[20*240+40],0);near_color(pixels[20*240+140],0x33333333);
 lp_native_frame_release(frame);frame=NULL;lp_mirror_free(&mirror);lp_mirror_init(&mirror);motion_flip(&mirror,false,false);r.motion_policy=LP_NATIVE_MOTION_LIVE;r.sample_time_ms=0;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);motion_flip(&mirror,true,true);r.sample_time_ms=100;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);r.sample_time_ms=200;assert(lp_native_frame_build(engine,&r,&frame,NULL,&err)==LP_NATIVE_READY);const LpLayoutNode *n=lp_native_frame_find(frame,100);assert(fabs(n->visual.tx+50)<.01);assert(lp_native_frame_hit_test(frame,60,20,false)==n);assert(lp_native_frame_hit_test(frame,10,20,false)!=n);render(frame,tm,factory,wic,pixels);near_color(pixels[20*240+10],0);near_color(pixels[20*240+60],0xff000000);
 lp_native_frame_release(frame);lp_mirror_free(&mirror);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);lp_measurer_destroy(tm);factory->Release();wic->Release();CoUninitialize();puts("PASS actual D2D pixels: all eight final visual values FLIP/transform/hit and AT_REST versus LIVE");}
