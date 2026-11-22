#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc,char **argv){
 setvbuf(stdout,NULL,_IOLBF,0);assert(argc==2);
 LpPangoFontDirectory dir={argv[1],false};LpPangoFontConfig cfg={false,&dir,1};LpTextMeasurer *tm=NULL;
 assert(lp_measurer_create(1,1,&cfg,&tm,NULL)==LP_PANGO_READY);PangoLayout *pl=lp_measurer_pango_layout(tm);
 LpComputedStyle s;lp_computed_style_init(&s);free(s.font_family);s.font_family=strdup("Liberation Sans");assert(s.font_family);
 s.font_size=16;s.white_space=LP_WS_PRE;s.break_anywhere=true;
 LpNativeHostCallbacks cb=lp_measurer_pango_callbacks(tm);
 LpNativeTextRequest request={.text={(const unsigned char*)"X",1},.style=&s,.font_css_px=16,.line_height_css_px=20,.max_width_css_px=INFINITY};
 LpNativeShapedText out;assert(cb.measure_text(cb.context,&request,&out,NULL)==LP_NATIVE_READY);float glyph=out.logical_width_css_px;
 const float spaces[]={-2,0,1.5f,2},widths[]={24,32,36,42,64};const LpTextAlign aligns[]={LP_TA_LEFT,LP_TA_CENTER,LP_TA_RIGHT};unsigned checks=0;
 for(unsigned sp=0;sp<4;sp++){
  s.letter_spacing=spaces[sp];s.white_space=LP_WS_PRE;s.text_align=LP_TA_LEFT;
  request.text=(LpElementString){(const unsigned char*)"XXXXXX\nXX",9};
  assert(cb.measure_text(cb.context,&request,&out,NULL)==LP_NATIVE_READY);
  assert(out.lines==2&&fabsf(out.logical_width_css_px-6*(glyph+spaces[sp]))<=1.0f/64&&fabsf(out.last_line_width_css_px-2*(glyph+spaces[sp]))<=1.0f/64);checks++;
  request.text=(LpElementString){(const unsigned char*)"\n",1};
  assert(cb.measure_text(cb.context,&request,&out,NULL)==LP_NATIVE_READY);assert(out.logical_width_css_px==0&&out.last_line_width_css_px==0);checks++;
  s.white_space=LP_WS_PRE_WRAP;
  for(unsigned w=0;w<5;w++)for(unsigned a=0;a<3;a++){
   s.text_align=aligns[a];
   assert(lp_measurer_configure_pango(tm,pl,"XXXXXXXXXXXX",12,&s,widths[w],0,NULL,NULL,NULL)==LP_NATIVE_READY);
   unsigned fit=(unsigned)floorf(widths[w]/(glyph+spaces[sp]));assert(fit>0);
   unsigned remaining=12,start=0;assert(pango_layout_get_line_count(pl)==(int)((12+fit-1)/fit));checks++;
   PangoLayoutIter *it=pango_layout_get_iter(pl);
   do{PangoLayoutLine *line=pango_layout_iter_get_line_readonly(it);PangoRectangle logical;pango_layout_iter_get_line_extents(it,NULL,&logical);
    unsigned n=remaining<fit?remaining:fit;float expected=n*(glyph+spaces[sp]);
    assert(line->start_index==(int)start&&line->length==(int)n);
    assert(fabsf((float)logical.width/PANGO_SCALE+spaces[sp]-expected)<=1.0f/64);
    float x=(float)logical.x/PANGO_SCALE+lp_measurer_pango_tracking_offset(&s);
    assert(fabsf(x-(widths[w]-expected)*(a==0?0:a==1?.5f:1))<=1.0f/64);checks+=3;
    remaining-=n;start+=n;
   }while(pango_layout_iter_next_line(it));assert(!remaining);pango_layout_iter_free(it);
  }
 }
 printf("PASS %u explicit-font tracking width/wrap/alignment checks\n",checks);
 lp_computed_style_free(&s);g_object_unref(pl);lp_measurer_destroy(tm);return 0;
}
