#define NOMINMAX
#include <windows.h>
#include <wincodec.h>
#include "render_d2d.h"
#include "text_dwrite.h"
#include "../linux/tests/selectors_layout_support.h"
#include "selectors_d2d.inc"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
typedef struct {unsigned max_alpha;uint32_t pixel;size_t ink;int min_y,max_y;} Sample;
static Sample draw(LpwPaintCtx *app,const LpLayoutNode *input,const char *path) {
    IWICImagingFactory *wic=NULL;IWICBitmap *bitmap=NULL;ID2D1Factory *factory=NULL;ID2D1RenderTarget *rt=NULL;ID2D1SolidColorBrush *brush=NULL;
    Sample sample={0,0,0,100,-1};
    HRESULT hr=CoCreateInstance(CLSID_WICImagingFactory,NULL,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&wic));
    if(SUCCEEDED(hr))hr=wic->CreateBitmap(400,100,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,&bitmap);
    if(SUCCEEDED(hr))hr=D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,&factory);
    D2D1_RENDER_TARGET_PROPERTIES props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96,96);
    if(SUCCEEDED(hr))hr=factory->CreateWicBitmapRenderTarget(bitmap,props,&rt);
    if(SUCCEEDED(hr))hr=rt->CreateSolidColorBrush(D2D1::ColorF(0,0),&brush);
    CHECK(SUCCEEDED(hr),"create actual Direct2D WIC glyph target");
    if(FAILED(hr))return sample;
    app->rt=rt;Painter painter={};painter.ctx=app;painter.solid=brush;
    rt->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);rt->BeginDraw();rt->Clear(D2D1::ColorF(0,0));paint_text(&painter,input->display_text,&input->style,input->style.color,input->pad_left,input->pad_top,400,100,false);hr=rt->EndDraw();
    CHECK(SUCCEEDED(hr),"actual Direct2D selector pseudo glyph draw succeeds");
    IWICBitmapLock *lock=NULL;WICRect rect={0,0,400,100};hr=bitmap->Lock(&rect,WICBitmapLockRead,&lock);
    if(SUCCEEDED(hr)){UINT stride=0,size=0;BYTE *bytes=NULL;lock->GetStride(&stride);lock->GetDataPointer(&size,&bytes);
      for(int y=0;y<100;y++)for(int x=0;x<400;x++){uint32_t pixel;memcpy(&pixel,bytes+y*stride+x*4,4);unsigned alpha=pixel>>24;if(!alpha)continue;sample.ink++;if(y<sample.min_y)sample.min_y=y;if(y>sample.max_y)sample.max_y=y;if(alpha>sample.max_alpha){sample.max_alpha=alpha;sample.pixel=pixel;}}
      lock->Release();}
    wchar_t filename[4096];MultiByteToWideChar(CP_UTF8,0,path,-1,filename,4096);IWICStream *stream=NULL;IWICBitmapEncoder *encoder=NULL;IWICBitmapFrameEncode *frame=NULL;
    hr=wic->CreateStream(&stream);if(SUCCEEDED(hr))hr=stream->InitializeFromFilename(filename,GENERIC_WRITE);
    if(SUCCEEDED(hr))hr=wic->CreateEncoder(GUID_ContainerFormatPng,NULL,&encoder);
    if(SUCCEEDED(hr))hr=encoder->Initialize(stream,WICBitmapEncoderNoCache);
    if(SUCCEEDED(hr))hr=encoder->CreateNewFrame(&frame,NULL);
    if(SUCCEEDED(hr))hr=frame->Initialize(NULL);
    if(SUCCEEDED(hr))hr=frame->SetSize(400,100);
    WICPixelFormatGUID format=GUID_WICPixelFormat32bppBGRA;if(SUCCEEDED(hr))hr=frame->SetPixelFormat(&format);
    if(SUCCEEDED(hr))hr=frame->WriteSource(bitmap,NULL);
    if(SUCCEEDED(hr))hr=frame->Commit();if(SUCCEEDED(hr))hr=encoder->Commit();
    CHECK(SUCCEEDED(hr),"write actual Direct2D selector pseudo glyph PNG");
    if(frame)frame->Release();if(encoder)encoder->Release();if(stream)stream->Release();brush->Release();rt->Release();factory->Release();bitmap->Release();wic->Release();return sample;
}
int main(int argc,char **argv) {
 CoInitializeEx(NULL,COINIT_MULTITHREADED);if(argc!=3)return 2;
 LpwPaintCtx app={};app.measurer=lp_measurer_create(1,1);CHECK(app.measurer!=NULL,"create actual DirectWrite measurer");LpCssStylesheet sheet;CHECK(ph_load_sheet(argv[2],&sheet),"load actual flag63 selector fixture for native layout and glyphs");LpViewMirror mirror;CHECK(sel_controls(&mirror),"actual enabled and disabled native controls");LpStyledDocument doc;lp_styled_doc_init(&doc);LpInteractionState inter={-1,-1,-1,-1,-1,NULL,0,0};LpViewport vp=lp_viewport_make(640,240,1,1,false);lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,app.measurer,vp,&inter);
 const LpLayoutNode *enabled=lp_styled_doc_find_by_id(&doc,2),*disabled=lp_styled_doc_find_by_id(&doc,3);const LpLayoutNode *green=sel_before(&doc,enabled),*red=sel_before(&doc,disabled);
 CHECK(enabled&&disabled&&enabled->enabled&&!disabled->enabled,"actual enabled state preserved through native tree");
 CHECK(sel_custom(&enabled->style,"--case-20")&&!strcmp(sel_custom(&enabled->style,"--case-20"),"yes")&&!sel_custom(&enabled->style,"--case-21"),"native standard disabled absence drives NOT attribute marker");
 CHECK(sel_custom(&disabled->style,"--case-21")&&!strcmp(sel_custom(&disabled->style,"--case-21"),"yes")&&!sel_custom(&disabled->style,"--case-20"),"native standard disabled presence drives attribute marker");
 CHECK(green&&red&&green->style.color==0xff00aa00&&red->style.color==0xffaa0000,"actual originating-element logical rules materialize green/red before nodes");
 if(green&&red){char path[4096];snprintf(path,sizeof(path),"%s-enabled.png",argv[1]);Sample g=draw(&app,green,path);snprintf(path,sizeof(path),"%s-disabled.png",argv[1]);Sample r=draw(&app,red,path);
 CHECK(g.ink>0&&g.max_alpha>=254&&(g.pixel&0xff00ff)==0&&abs((int)((g.pixel>>8)&255)-170)<=1,"actual enabled logical before glyph matches independent browser green");
 CHECK(r.ink>0&&r.max_alpha>=254&&(r.pixel&0x00ffff)==0&&abs((int)((r.pixel>>16)&255)-170)<=1,"actual disabled logical before glyph matches independent browser red");}
 lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);lp_measurer_destroy(app.measurer);printf("1..%d\n",checks);return failures?1:0;
}
