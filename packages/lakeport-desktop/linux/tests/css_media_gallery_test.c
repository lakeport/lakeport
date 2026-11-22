/* Computed-value recovery for the seven failed media oracle subjects.
 * These assertions do not claim a layout, paint or Windows rerun.
 */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static unsigned checks,failures;
static const char *subject;
static void check(bool ok,const char *label) {
    checks++;if(!ok)failures++;
    printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);
}
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long n=ftell(f);if(n<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)n);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)n,f)!=(size_t)n)return 2;
    fclose(f);LpCssStylesheet sheet={0};char error[256]={0};
    bool ok=lpcss_parse(bytes,(size_t)n,&sheet,error,sizeof(error));free(bytes);
    if(!ok){fprintf(stderr,"%s\n",error);return 2;}
    const struct {const char *id;float w,h;bool dark;float pw,ph,gap;} cases[]={
        {"11-media-responsive-033",375,812,false,100,60,8},
        {"11-media-responsive-034",812,375,false,200,30,20},
        {"11-media-responsive-035",768,1024,false,100,60,20},
        {"11-media-responsive-037",1280,800,false,200,40,8},
        {"11-media-responsive-038",1440,900,false,200,40,8},
        {"11-media-responsive-039",600,600,true,100,30,20},
        {"11-media-responsive-040",900,1200,true,150,60,20}
    };
    for(size_t i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        subject=cases[i].id;
        LpViewport vp=lp_viewport_make(cases[i].w,cases[i].h,1,1,cases[i].dark);
        char *panel_classes[]={"panel"},*layout_classes[]={"layout"};
        LpNodeStyle panel_record={.classes=panel_classes,.class_count=1};
        LpNodeStyle layout_record={.classes=layout_classes,.class_count=1};
        LpStyleQueryNode panel={.tag_kind=LP_TAG_KIND_DIV,.record=&panel_record};
        LpStyleQueryNode layout={.tag_kind=LP_TAG_KIND_DIV,.record=&layout_record};
        LpComputedStyle p={0},l={0};
        check(lpcss_cascade_compute_checked(&sheet,&panel,NULL,vp,&p,NULL)==LP_CSS_COMPUTE_OK,"panel checked cascade succeeds");
        check(lpcss_cascade_compute_checked(&sheet,&layout,NULL,vp,&l,NULL)==LP_CSS_COMPUTE_OK,"layout checked cascade succeeds");
        check(p.width.kind==LP_LEN_VALUE&&p.width.pct==0&&fabsf(p.width.px-cases[i].pw)<.001f,"panel width follows orientation/aspect/dark cascade");
        check(p.height.kind==LP_LEN_VALUE&&p.height.pct==0&&fabsf(p.height.px-cases[i].ph)<.001f,"panel height follows orientation/height cascade");
        check(l.has_row_gap&&l.has_column_gap&&fabsf(l.row_gap.px-cases[i].gap)<.001f&&fabsf(l.column_gap.px-cases[i].gap)<.001f,"inclusive chained width controls both gaps");
        lp_computed_style_free(&p);lp_computed_style_free(&l);
    }
    lpcss_stylesheet_free(&sheet);printf("1..%u\n",checks);return failures?1:0;
}
