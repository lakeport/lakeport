/* Numerical observations of the shared desktop C evaluator. This is not a
 * visual parity test and makes no claim about Windows execution. */
#include "../../lakeport-desktop/linux/lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void result(const char *name, const LpComputedStyle *s, int comma) {
    printf("%s\n  \"%s\": {\"maxWidthKind\": %d, \"maxWidthPx\": %.9g, \"display\": %d, \"transformCount\": %zu}",
           comma ? "," : "", name, (int)s->max_width.kind, s->max_width.px,
           (int)s->display, (size_t)s->transform.count);
}
static int textual(void) {
    const char *css = ".px {max-width:65px} .ch {max-width:65ch} .legacy {display:-webkit-box} "
                      ".two {transform:rotate(12deg)} .three {transform:rotateX(12deg)}";
    LpCssStylesheet sheet = {0};
    if (!lpcss_supplement_from_css(&sheet, css, strlen(css))) return 1;
    const char *names[] = {"baseline", "px", "ch", "legacy", "two", "three"};
    LpViewport vp = {.width_px=800, .height_px=600, .density=1, .font_scale=1};
    int failed=0;
    for (int i=0; i<6; i++) {
        char *classes[] = {(char *)names[i]};
        LpNodeStyle record = {.classes=classes, .class_count=1};
        LpStyleQueryNode node = {.tag_kind=LP_TAG_KIND_SPAN, .record=&record};
        LpComputedStyle style;
        lpcss_cascade_compute(&sheet, &node, NULL, vp, &style);
        result(names[i], &style, i);
        if (i==1 && (style.max_width.kind!=LP_LEN_VALUE || style.max_width.px!=65)) failed=1;
        if (i==4 && style.transform.count!=1) failed=1;
        lp_computed_style_free(&style);
    }
    lpcss_stylesheet_free(&sheet);
    return failed;
}
static int binary(const char *path) {
    FILE *f=fopen(path,"rb"); if(!f) return 1;
    if(fseek(f,0,SEEK_END)) {fclose(f);return 1;}
    long length=ftell(f);rewind(f);
    if(length<=0) {fclose(f);return 1;}
    unsigned char *bytes=malloc((size_t)length);
    if(!bytes || fread(bytes,1,(size_t)length,f)!=(size_t)length) {free(bytes);fclose(f);return 1;}
    fclose(f);LpCssStylesheet sheet={0};char error[256];
    int ok=lpcss_parse(bytes,(size_t)length,&sheet,error,sizeof(error));free(bytes);
    if(!ok) {fprintf(stderr,"binary decode: %s\n",error);return 1;}
    LpViewport vp={.width_px=800,.height_px=600,.density=1,.font_scale=1};
    LpStyleQueryNode root={.tag_kind=LP_TAG_KIND_DOCUMENT};LpComputedStyle base;
    lpcss_cascade_compute(&sheet,&root,NULL,vp,&base);
    const char *names[]={"max-w-prose","line-clamp-3","rotate-x-12","rotate-6"};
    for(int i=0;i<4;i++) {
        char *classes[]={(char *)names[i]};LpNodeStyle record={.classes=classes,.class_count=1};
        LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_SPAN,.record=&record,.style_parent=&root};LpComputedStyle style;
        lpcss_cascade_compute(&sheet,&node,&base,vp,&style);result(names[i],&style,1);lp_computed_style_free(&style);
    }
    lp_computed_style_free(&base);lpcss_stylesheet_free(&sheet);return 0;
}
int main(int argc,char **argv) {
    puts("{");int failed=textual();if(argc>1) failed|=binary(argv[1]);puts("\n}");return failed;
}
