#define _POSIX_C_SOURCE 200809L
#include <stdlib.h>
#include "text_pango_native.h"
#include <pango/pangofc-font.h>
#include <fontconfig/fontconfig.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
int main(int argc,char **argv){
 setvbuf(stdout,NULL,_IOLBF,0);assert(argc==2);LpPangoFontDirectory dir={argv[1],false};
 LpPangoFontConfig config={false,&dir,1};LpTextMeasurer *tm=NULL;
 assert(lp_measurer_create(1,1,&config,&tm,NULL)==LP_PANGO_READY);
 PangoLayout *layout=lp_measurer_pango_layout(tm);
 LpComputedStyle style;lp_computed_style_init(&style);
 const char *stacks[]={"Liberation Sans, DejaVu Sans","-apple-system, Liberation Sans, DejaVu Sans","BlinkMacSystemFont, Liberation Sans, DejaVu Sans","-apple-system, BlinkMacSystemFont, Liberation Sans, DejaVu Sans"};
 int failed=0;float control=0;
 for(unsigned i=0;i<4;i++){
  free(style.font_family);style.font_family=strdup(stacks[i]);assert(style.font_family);
  assert(lp_measurer_configure_pango(tm,layout,"Tailwind native parity",22,&style,1000,0,NULL,NULL,NULL)==LP_NATIVE_READY);
  PangoLayoutIter *it=pango_layout_get_iter(layout);PangoLayoutRun *run=pango_layout_iter_get_run_readonly(it);assert(run);
  FcPattern *pattern=pango_fc_font_get_pattern(PANGO_FC_FONT(run->item->analysis.font));FcChar8 *file=NULL;
  assert(FcPatternGetString(pattern,FC_FILE,0,&file)==FcResultMatch);
  PangoRectangle rect;pango_layout_get_extents(layout,NULL,&rect);float width=(float)rect.width/PANGO_SCALE;
  bool correct=strstr((char *)file,"LiberationSans-Regular.ttf")!=NULL;
  if(i==0)control=width;else correct=correct&&width==control;
  printf("%s family-order-%u width=%.6f file=%s\n",correct?"PASS":"FAIL",i,width,file);
  if(!correct)failed++;
  pango_layout_iter_free(it);
 }
 /* Fractional advances prevent per-glyph rounding from changing CSS wrapping.
  * This fixture explicitly supplies Liberation Sans Regular, not a fallback. */
 assert(!pango_context_get_round_glyph_positions(pango_layout_get_context(layout)));
 free(style.font_family);style.font_family=strdup("Liberation Sans");assert(style.font_family);
 style.font_size=16;style.font_weight=400;
 assert(lp_measurer_configure_pango(tm,layout,"iiiiiiiiWWWW",12,&style,90,0,NULL,NULL,NULL)==LP_NATIVE_READY);
 PangoRectangle logical;pango_layout_get_extents(layout,NULL,&logical);
 assert(fabs((double)logical.width/PANGO_SCALE-88.84375)<1.0/PANGO_SCALE);
 assert(pango_layout_get_line_count(layout)==1);
 puts("PASS fractional advances and wrap threshold");
 lp_computed_style_free(&style);g_object_unref(layout);lp_measurer_destroy(tm);return failed?1:0;
}
