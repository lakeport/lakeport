#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Explicit font directory, no system fallback or machine-specific metrics. */
int main(int argc,char **argv){
 setvbuf(stdout,NULL,_IOLBF,0);assert(argc==2);
 LpPangoFontDirectory dir={argv[1],false};LpPangoFontConfig cfg={false,&dir,1};LpTextMeasurer *tm=NULL;
 assert(lp_measurer_create(1,1,&cfg,&tm,NULL)==LP_PANGO_READY);PangoLayout *pl=lp_measurer_pango_layout(tm);
 LpComputedStyle s;lp_computed_style_init(&s);free(s.font_family);s.font_family=strdup("Liberation Sans");assert(s.font_family);
 s.font_size=16;s.white_space=LP_WS_PRE_WRAP;s.break_anywhere=true;
 const char *texts[]={"ab\302\255cd","ab\302\255cd\302\255ef","abcdefghij","ab-cdef"};
 float widths[4][2][16]={0};int counts[4][2]={0};
 for(unsigned t=0;t<4;t++)for(unsigned mode=0;mode<2;mode++){
  assert(lp_measurer_configure_pango(tm,pl,texts[t],strlen(texts[t]),&s,25,0,NULL,NULL,NULL)==LP_NATIVE_READY);
  if(mode){PangoAttrList *attrs=pango_attr_list_copy(pango_layout_get_attributes(pl));pango_attr_list_change(attrs,pango_attr_insert_hyphens_new(TRUE));pango_layout_set_attributes(pl,attrs);pango_attr_list_unref(attrs);}
  counts[t][mode]=pango_layout_get_line_count(pl);assert(counts[t][mode]>0&&counts[t][mode]<=16);
  for(int i=0;i<counts[t][mode];i++){PangoRectangle r;pango_layout_line_get_extents(pango_layout_get_line_readonly(pl,i),NULL,&r);widths[t][mode][i]=(float)r.width/PANGO_SCALE;}
 }
 for(unsigned t=0;t<2;t++){
  assert(counts[t][0]==counts[t][1]);
  for(int i=0;i<counts[t][0];i++)assert(widths[t][0][i]==widths[t][1][i]);
 }
 assert(widths[2][0][0]<widths[2][1][0]);
 assert(widths[3][0][0]==widths[3][1][0]);
 puts("PASS two discretionary-soft-hyphen paragraphs, no fabricated hyphen, literal hyphen preserved");
 lp_computed_style_free(&s);g_object_unref(pl);lp_measurer_destroy(tm);return 0;
}
