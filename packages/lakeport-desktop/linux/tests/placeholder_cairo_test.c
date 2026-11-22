
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#include "placeholder_test_support.h"
#include "../lp_native_pure.h"
typedef struct { LpTextMeasurer *measurer; } HostApp;
/* Exact production Cairo colour/text/placeholder helpers extracted by the runner. */
#include "placeholder_cairo.inc"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
typedef struct {unsigned max_alpha;uint32_t pixel;size_t ink;int min_y,max_y;} Sample;
static Sample draw(HostApp *app,const LpLayoutNode *input,const char *path) {
    cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,400,100);cairo_t *cr=cairo_create(surface);
    cairo_set_operator(cr,CAIRO_OPERATOR_SOURCE);cairo_set_source_rgba(cr,0,0,0,0);cairo_paint(cr);cairo_set_operator(cr,CAIRO_OPERATOR_OVER);
    paint_input_placeholder(app,cr,input,400,100);cairo_destroy(cr);cairo_surface_flush(surface);
    Sample sample={0,0,0,100,-1};unsigned char *bytes=cairo_image_surface_get_data(surface);int stride=cairo_image_surface_get_stride(surface);
    for(int y=0;y<100;y++)for(int x=0;x<400;x++) {
        uint32_t pixel;memcpy(&pixel,bytes+y*stride+x*4,4);unsigned alpha=pixel>>24;if(!alpha)continue;sample.ink++;
        if(y<sample.min_y)sample.min_y=y;
        if(y>sample.max_y)sample.max_y=y;
        if(alpha>sample.max_alpha){sample.max_alpha=alpha;sample.pixel=pixel;}
    }
    CHECK(cairo_surface_write_to_png(surface,path)==CAIRO_STATUS_SUCCESS,"write actual Cairo placeholder glyph PNG");cairo_surface_destroy(surface);return sample;
}
int main(int argc,char **argv) {
    if(argc!=4&&argc!=5){fprintf(stderr,"usage: placeholder_cairo_test output-prefix actual-fixture.lpcss actual-tailwind.lpcss\n");return 2;}
    HostApp app={test_pango_create(1,1)};CHECK(app.measurer!=NULL,"create actual Pango text measurer");if(!app.measurer)return 2;
    const char *css="input{color:blue;font-size:16px;padding:0;border:0;width:400px;height:100px;line-height:1;}input::placeholder{color:red;font-size:64px;font-weight:700;opacity:.5;}input:focus::placeholder{color:lime;opacity:1;}";
    LpCssStylesheet sheet={0};lpcss_supplement_from_css(&sheet,css,strlen(css));LpViewMirror mirror;ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"","");LpStyledDocument doc;lp_styled_doc_init(&doc);char path[4096];
    LpLayoutNode *input=ph_build(&doc,&mirror,&sheet,app.measurer,false,false);snprintf(path,sizeof(path),"%s-red.png",argv[1]);Sample red=draw(&app,input,path);
    CHECK(red.ink>100 && abs((int)red.max_alpha-128)<=1 && ((red.pixel>>16)&255)==red.max_alpha && (red.pixel&0xffff)==0,"actual glyph consumer paints author red and half opacity");
    CHECK(red.max_y-red.min_y>25 && input->style.font_size==16,"actual glyph consumer uses independent64px placeholder font, body stays16px");
    input=ph_build(&doc,&mirror,&sheet,app.measurer,true,false);snprintf(path,sizeof(path),"%s-focus.png",argv[1]);Sample focus=draw(&app,input,path);
    CHECK(focus.max_alpha>=254 && ((focus.pixel>>8)&255)>=254 && (focus.pixel&0xff00ff)==0,"focus selector changes actual placeholder glyph colour to lime");
    ph_set_value(&mirror,"typed value");input=ph_build(&doc,&mirror,&sheet,app.measurer,true,false);snprintf(path,sizeof(path),"%s-filled-value-plane.png",argv[1]);Sample filled=draw(&app,input,path);
    CHECK(filled.ink==0 && !strcmp(input->text,"typed value") && input->style.color==0xff0000ff,"filled value emits no placeholder-plane glyph and retains body text/colour");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
    CHECK(ph_load_sheet(argv[2],&sheet),"load actual emitted fixture for glyph consumer");ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"hint","");lp_styled_doc_init(&doc);input=ph_build(&doc,&mirror,&sheet,app.measurer,false,false);
    snprintf(path,sizeof(path),"%s-actual-fixture.png",argv[1]);Sample actual=draw(&app,input,path);
    int alpha=(int)actual.max_alpha;int g=alpha?((int)((actual.pixel>>8)&255)*255+alpha/2)/alpha:0;int b=alpha?((int)(actual.pixel&255)*255+alpha/2)/alpha:0;
    CHECK(alpha>100 && alpha<=192 && ((actual.pixel>>16)&255)==0 && abs(g-188)<=2 && abs(b-162)<=2,"actual emitted fixture paints independent browser-reference teal within premultiplication rounding");
    printf("Cairo actual-fixture glyph: maxAlpha=%u unpremultipliedRGB=[0,%d,%d] inkPixels=%zu\n",actual.max_alpha,g,b,actual.ink);
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
    CHECK(ph_load_sheet(argv[3],&sheet),"load actual Tailwind emitted placeholder utilities");ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"placeholder-red-500","");lp_styled_doc_init(&doc);input=ph_build(&doc,&mirror,&sheet,app.measurer,false,false);
    snprintf(path,sizeof(path),"%s-tailwind-red-500.png",argv[1]);Sample tw=draw(&app,input,path);
    CHECK(tw.max_alpha==255 && abs((int)((tw.pixel>>16)&255)-251)<=1 && abs((int)((tw.pixel>>8)&255)-44)<=1 && abs((int)(tw.pixel&255)-54)<=1,"actual Tailwind placeholder-red-500 glyph matches independent browser RGBA within1");
    lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
    if(argc>4) {
        CHECK(ph_load_sheet(argv[4],&sheet),"load actual Lean supports/media/structural/placeholder fixture for glyph consumer");
        ph_make_tree(&mirror,LP_TAG_KIND_INPUT,"probe","");LpKeyVal vars[]={{(char *)"--registered",(char *)"red"}};ph_style(&mirror,2,LP_TAG_KIND_INPUT,"probe","MMMM",vars,1);lp_styled_doc_init(&doc);
        LpInteractionState inter={2,-1,-1,-1,-1,NULL,0,0};LpViewport vp=lp_viewport_make(640,240,1,1,false);lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,app.measurer,vp,&inter);input=lp_styled_doc_find_by_id(&doc,2);
        snprintf(path,sizeof(path),"%s-actual-supports-hover.png",argv[1]);Sample guard=draw(&app,input,path);
        CHECK(guard.max_alpha>=254 && abs((int)((guard.pixel>>16)&255)-43)<=1 && abs((int)((guard.pixel>>8)&255)-127)<=1 && (guard.pixel&255)==255 && input->style.color==0xff123456 && input->style.width.px==85,"actual supports/media/first-child/hover guarded glyph paints registered initial blue; body remains intact");
        lp_viewport_set_media_environment(&vp,LP_MEDIA_REQ_SCREEN|LP_MEDIA_REQ_HOVER_NONE);lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,app.measurer,vp,&inter);input=lp_styled_doc_find_by_id(&doc,2);
        snprintf(path,sizeof(path),"%s-actual-supports-no-hover.png",argv[1]);Sample withheld=draw(&app,input,path);
        CHECK(withheld.max_alpha>0 && withheld.max_alpha<=136 && !input->placeholder_style->author_color && lp_layout_placeholder_color(input)==0x88123456,"explicit no-hover environment withholds guarded placeholder style in actual glyph consumer");
        lp_styled_doc_free(&doc);lp_mirror_free(&mirror);lpcss_stylesheet_free(&sheet);
    }
    lp_measurer_destroy(app.measurer);printf("1..%d\n",checks);return failures?1:0;
}
