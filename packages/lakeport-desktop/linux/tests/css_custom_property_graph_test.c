/* Independent computed custom-property dependencies, not raw textual lookup.
 * Uses real compiler output. AUTO is a computed width, not a used layout width. */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static LpCssStylesheet sheet;
static unsigned checks,failures;
static const char *subject;
static void check(bool ok,const char *label){checks++;if(!ok)failures++;printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);}
static LpComputedStyle compute(const char *name,const LpComputedStyle *parent){
    subject=name;char *classes[]={(char*)name};LpNodeStyle record={.classes=classes,.class_count=1};
    LpStyleQueryNode ancestor={.tag_kind=LP_TAG_KIND_DIV};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=parent?&ancestor:NULL};
    LpComputedStyle out={0};
    check(lpcss_cascade_compute_checked(&sheet,&node,parent,lp_viewport_make(800,600,1,1,false),&out,NULL)==LP_CSS_COMPUTE_OK,"checked compute succeeds without treating cycles as resources");
    return out;
}
int main(int argc,char **argv){
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);char error[256]={0};bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    LpComputedStyle parent=compute("parent",NULL);
    const struct {const char *name;float width;} cases[]={
        {"invalid-reference",21},{"invalid-reference-reordered",21},{"initial-reference",22},
        {"initial-shadows-inherited",23},{"inherit-reference",13},{"unset-reference",13},
        {"unused-self-fallback",24},{"unrelated-cycle",26},{"cycle-reference-fallback",28},
        {"bridge-cycle",99},{"plain-cycle",31},{"nested-fallback",32},{"comment-reference",33},
        {"case-sensitive",35},{"inherited-computed",13},{"inherited-dependency",13}
    };
    for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
        unsigned char before[sizeof(parent)];memcpy(before,&parent,sizeof(parent));
        LpComputedStyle out=compute(cases[i].name,&parent);
        check(out.width.kind==LP_LEN_VALUE&&fabsf(out.width.px-cases[i].width)<.001f,"independent computed width expectation");
        check(!memcmp(before,&parent,sizeof(parent)),"borrowed parent graph unchanged");
        lp_computed_style_free(&out);
    }
    const char *automatic[]={"boundary","empty-valid"};
    for(size_t i=0;i<sizeof(automatic)/sizeof(*automatic);i++){
        LpComputedStyle out=compute(automatic[i],&parent);
        check(out.width.kind==LP_LEN_AUTO,"valid token sequence prevents fallback and remains invalid for width");
        lp_computed_style_free(&out);
    }
    LpComputedStyle quoted=compute("quoted-reference",&parent);
    check(quoted.content&&!strcmp(quoted.content,"var(--a)"),"quoted var text creates no dependency edge");
    lp_computed_style_free(&quoted);lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);
    printf("1..%u\n# %u checks, %u failures\n",checks,checks,failures);return failures?1:0;
}
