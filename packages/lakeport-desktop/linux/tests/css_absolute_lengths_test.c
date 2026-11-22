/* Absolute units are CSS pixels, independent of viewport and native density.
 * Expected ratios come from CSS Values4; no physical-screen-size assertion. */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned checks,failures,resources,unresolved;
static LpCssStylesheet sheet;
static bool bad_source;
static const char *subject;
static void check(bool ok,const char *label){checks++;if(!ok)failures++;printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);}
static bool near(float a,float b){return isfinite(a)&&fabsf(a-b)<.002f;}
static void diagnostic(const LpCssDiagnostic *d,void *unused){
    (void)unused;
    if(d->code==LP_CSS_DIAG_RESOURCE_FAILURE)resources++;
    if(d->code==LP_CSS_DIAG_VALUE_UNRESOLVED||d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)unresolved++;
    if(d->source.kind!=LP_CSS_SOURCE_RULE||d->source.container_index>=sheet.rule_count){bad_source=true;return;}
    const LpCssRule *r=&sheet.rules[d->source.container_index];
    if(d->source.declaration_index>=r->decl_count){bad_source=true;return;}
    const LpCssDecl *v=&r->decls[d->source.declaration_index];
    if(!d->original_property||!d->original_value||strcmp(v->property,d->original_property)||strcmp(v->raw_value,d->original_value))bad_source=true;
}
static LpCssComputeStatus compute(const char *name,LpViewport vp,LpComputedStyle *out){
    subject=name;resources=unresolved=0;bad_source=false;
    char *classes[]={(char*)name};LpNodeStyle record={.classes=classes,.class_count=1};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};
    LpCssDiagnosticOptions options={.sink=diagnostic,.target="absolute-length-independent"};
    return lpcss_cascade_compute_checked(&sheet,&node,NULL,vp,out,&options);
}
int main(int argc,char **argv){
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);char error[256]={0};
    bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    const struct {const char *name;float width;} cases[]={
        {"in",96},{"cm",96},{"mm",96},{"q",96},{"pc",96},{"pt",96},{"px",96},
        {"upper-in",96},{"upper-cm",96},{"upper-mm",96},{"upper-q",96},{"upper-pc",96},{"upper-pt",96},{"upper-px",96},
        {"sum",64},{"minimum",96},{"maximum",100},{"clamped",96},{"percentage",116},{"variable",48},
        {"negative",70},{"cap-in",91},{"cap-cm",92},{"cap-mm",93},{"cap-q",94},{"cap-pc",95}
    };
    for(unsigned density=1;density<=3;density++){
        LpViewport vp=lp_viewport_make(800,600,(float)density,(float)density,false);
        for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
            LpComputedStyle out={0};
            check(compute(cases[i].name,vp,&out)==LP_CSS_COMPUTE_OK,"checked computation succeeds");
            check(near(lp_len_resolve(out.width,200),cases[i].width),"independent CSS-pixel width at 200px basis");
            check(!resources&&!unresolved&&!bad_source,"no unresolved or resource diagnostics; exact sources");
            lp_computed_style_free(&out);
        }
        LpComputedStyle out={0};check(compute("consumers",vp,&out)==LP_CSS_COMPUTE_OK,"other length consumers succeed");
        check(near(lp_len_resolve(out.margin_left,0),-16),"negative margin uses absolute conversion");
        check(near(lp_len_resolve(out.padding_top,0),96.0f/2.54f),"padding uses same conversion");
        check(near(out.font_size,16)&&near(out.line_height,24)&&out.line_height_kind==LP_LH_PX,"font shorthand and percent line-height use converted size");
        check(out.italic&&out.font_weight==700&&out.font_family&&!strcmp(out.font_family,"serif"),"other shorthand components retained");
        lp_computed_style_free(&out);
        const char *overflow[]={"overflow-in","overflow-cm","overflow-pc","overflow-font"};
        for(size_t i=0;i<sizeof(overflow)/sizeof(*overflow);i++){
            out=(LpComputedStyle){0};check(compute("keep",vp,&out)==LP_CSS_COMPUTE_OK,"own destination before refusal");
            unsigned char before[sizeof(out)];memcpy(before,&out,sizeof(out));
            LpCssComputeStatus status=compute(overflow[i],vp,&out);
            check(status==LP_CSS_COMPUTE_RESOURCE_FAILURE,"finite CSS exceeds native float representation: resource refusal");
            check(resources&&!bad_source,"resource diagnostic points to original declaration");
            check(!memcmp(before,&out,sizeof(out))&&out.font_family&&!strcmp(out.font_family,"\"Owned Length Destination\""),"destination graph preserved on refusal");
            lp_computed_style_free(&out);
        }
    }
    lpcss_stylesheet_free(&sheet);printf("1..%u\n# %u checks, %u failures\n",checks,checks,failures);return failures?1:0;
}
