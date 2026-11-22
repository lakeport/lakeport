/* Number results must remain multipliers, rather than becoming absolute px. */
#include "../lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks, failures;
#define CHECK(v,n) do { checks++; if (!(v)) { failures++; printf("not ok %d - %s\n",checks,n); } else printf("ok %d - %s\n",checks,n); } while (0)
static int near(float a, float b) { return isfinite(a) && fabsf(a-b)<0.001f; }
static void height(const char *value, LpLineHeightKind kind, float expected) {
    char css[4096];
    snprintf(css,sizeof(css),".parent {font-size:24px;line-height:1.5;} .child {font-size:12px;line-height:%s;} .grand {font-size:30px;}",value);
    LpCssStylesheet sheet={0};
    CHECK(lpcss_supplement_from_css(&sheet,css,strlen(css)),value);
    char *pc[]={"parent"}, *cc[]={"child"}, *gc[]={"grand"};
    LpNodeStyle pr={0}, cr={0}, gr={0};
    pr.classes=pc;pr.class_count=1;cr.classes=cc;cr.class_count=1;gr.classes=gc;gr.class_count=1;
    LpStyleQueryNode parent={0},child={0},grand={0};
    parent.record=&pr;child.record=&cr;grand.record=&gr;child.style_parent=&parent;grand.style_parent=&child;
    LpComputedStyle p,c,g;LpViewport vp=lp_viewport_make(640,640,1,1,false);
    lpcss_cascade_compute(&sheet,&parent,NULL,vp,&p);
    lpcss_cascade_compute(&sheet,&child,&p,vp,&c);
    lpcss_cascade_compute(&sheet,&grand,&c,vp,&g);
    CHECK(c.line_height_kind==kind && near(c.line_height,expected),"typed computed line height");
    CHECK(near(lp_computed_line_height_px(&c,c.font_size),kind==LP_LH_NUMBER?12*expected:expected),"child font-relative result");
    CHECK(g.line_height_kind==kind && near(lp_computed_line_height_px(&g,g.font_size),kind==LP_LH_NUMBER?30*expected:expected),"inherit number as multiplier and length as px");
    lp_computed_style_free(&g);lp_computed_style_free(&c);lp_computed_style_free(&p);lpcss_stylesheet_free(&sheet);
}
static void consumers(void) {
    const char *css=".a { --n: calc(2 / 1.5);font-size:24px;line-height:var(--n);flex-grow:calc(6 / 3);flex-shrink:clamp(.25,.5,1);opacity:calc(1 / 4);scale:calc(3 / 2); }";
    LpCssStylesheet sheet={0};CHECK(lpcss_supplement_from_css(&sheet,css,strlen(css)),"dynamic scalar fixture");
    char *classes[]={"a"};LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;
    LpStyleQueryNode node={0};node.record=&rec;LpComputedStyle style;
    lpcss_cascade_compute(&sheet,&node,NULL,lp_viewport_make(640,640,1,1,false),&style);
    CHECK(near(lp_computed_line_height_px(&style,24),32),"Tailwind var chain computes 32px line-height");
    CHECK(near(style.flex_grow,2)&&near(style.flex_shrink,.5f),"flex longhands consume typed scalar math");
    CHECK(near(style.opacity,.25f),"opacity consumes scalar math");
    CHECK(style.individual_transform_set[2] && near(style.individual_transform[2].sx,1.5f),"scale consumes scalar math");
    lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);
}
int main(void) {
    height("calc(2 / 1.5)",LP_LH_NUMBER,4.0f/3.0f);
    height("min(2,1.25)",LP_LH_NUMBER,1.25f);
    height("max(.5,1.25)",LP_LH_NUMBER,1.25f);
    height("clamp(1,calc(4 / 3),2)",LP_LH_NUMBER,4.0f/3.0f);
    height("calc(16px)",LP_LH_PX,16);
    height("200%",LP_LH_PX,24);
    const char *invalid[]={"min(1,2px)","min(2px,1)","min(1,0px)","calc(1 / 0)","calc(1e38 * 1e38)","calc(1) + 2","1.2garbage","0x1p2","NaN"};
    for(size_t i=0;i<sizeof(invalid)/sizeof(*invalid);i++)height(invalid[i],LP_LH_NUMBER,1.5f);
    consumers();printf("1..%d\n",checks);return failures?1:0;
}
