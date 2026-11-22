
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#include "selectors_layout_support.h"
#include "../lp_native_pure.h"
typedef struct { LpTextMeasurer *measurer; } HostApp;
/* Exact production Cairo colour/text/placeholder helpers extracted by the runner. */
#include "selectors_cairo.inc"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
typedef struct {unsigned max_alpha;uint32_t pixel;size_t ink;int min_y,max_y;} Sample;
static Sample draw(HostApp *app,const LpLayoutNode *input,const char *path) {
    cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,400,100);cairo_t *cr=cairo_create(surface);
    cairo_set_operator(cr,CAIRO_OPERATOR_SOURCE);cairo_set_source_rgba(cr,0,0,0,0);cairo_paint(cr);cairo_set_operator(cr,CAIRO_OPERATOR_OVER);
    paint_pango_text(app,cr,input->display_text,&input->style,input->style.color,input->pad_left,input->pad_top,400,100,false);cairo_destroy(cr);cairo_surface_flush(surface);
    Sample sample={0,0,0,100,-1};unsigned char *bytes=cairo_image_surface_get_data(surface);int stride=cairo_image_surface_get_stride(surface);
    for(int y=0;y<100;y++)for(int x=0;x<400;x++) {
        uint32_t pixel;memcpy(&pixel,bytes+y*stride+x*4,4);unsigned alpha=pixel>>24;if(!alpha)continue;sample.ink++;
        if(y<sample.min_y)sample.min_y=y;
        if(y>sample.max_y)sample.max_y=y;
        if(alpha>sample.max_alpha){sample.max_alpha=alpha;sample.pixel=pixel;}
    }
    CHECK(cairo_surface_write_to_png(surface,path)==CAIRO_STATUS_SUCCESS,"write actual Cairo selector pseudo glyph PNG");cairo_surface_destroy(surface);return sample;
}
int main(int argc,char **argv) {
 if(argc!=3)return 2;
 HostApp app={test_pango_create(1,1)};CHECK(app.measurer!=NULL,"create actual Pango measurer");LpCssStylesheet sheet;CHECK(ph_load_sheet(argv[2],&sheet),"load actual flag63 selector fixture for native layout and glyphs");LpViewMirror mirror;CHECK(sel_controls(&mirror),"actual enabled and disabled native controls");LpStyledDocument doc;lp_styled_doc_init(&doc);LpInteractionState inter={-1,-1,-1,-1,-1,NULL,0,0};LpViewport vp=lp_viewport_make(640,240,1,1,false);lp_styled_doc_build_and_layout(&doc,&mirror,&sheet,app.measurer,vp,&inter);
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
