/* Independent modeled font fields, cascade/vars and capability conditions.
 * Expected scalar metadata does not claim face selection or glyph parity.
 */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static LpCssStylesheet sheet;
static unsigned checks,failures,unsupported,invalid,substitution;
static bool bad_source;
static const char *subject;
static LpViewport viewport;
static void check(bool ok,const char *label){checks++;if(!ok)failures++;printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);}
static void diagnostic(const LpCssDiagnostic *d,void *unused){
    (void)unused;
    if(d->source.kind!=LP_CSS_SOURCE_RULE||d->source.container_index>=sheet.rule_count){bad_source=true;return;}
    const LpCssRule *r=&sheet.rules[d->source.container_index];
    if(d->source.declaration_index>=r->decl_count){bad_source=true;return;}
    const LpCssDecl *decl=&r->decls[d->source.declaration_index];
    if(!d->original_property||!d->original_value||strcmp(decl->property,d->original_property)||strcmp(decl->raw_value,d->original_value))bad_source=true;
    if(d->code==LP_CSS_DIAG_UNSUPPORTED_LOWERING)unsupported++;
    if(d->code==LP_CSS_DIAG_INVALID_LITERAL)invalid++;
    if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)substitution++;
}
static LpComputedStyle compute(const char *name,const LpComputedStyle *parent,const char *weight){
    subject=name;unsupported=invalid=substitution=0;bad_source=false;
    char *classes[]={(char*)name};LpKeyVal vars[]={{"--parent-weight",(char*)weight}};
    LpNodeStyle record={.classes=classes,.class_count=1,.vars=weight?vars:NULL,.var_count=weight?1:0};
    LpStyleQueryNode ancestor={.tag_kind=LP_TAG_KIND_DIV};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=parent?&ancestor:NULL};
    LpComputedStyle out={0};LpCssDiagnosticOptions options={.sink=diagnostic,.target="font-independent-matrix"};
    check(lpcss_cascade_compute_checked(&sheet,&node,parent,viewport,&out,&options)==LP_CSS_COMPUTE_OK,"checked compute succeeds");
    check(!bad_source,"all diagnostics point to exact original declaration tokens");return out;
}
typedef struct {const char *name;float size;int weight;bool italic;LpLineHeightKind kind;float lh;const char *family;unsigned u,i,s;} Case;
int main(int argc,char **argv){
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;fclose(f);
    char error[256]={0};bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    viewport=lp_viewport_make(800,600,1,1,false);LpComputedStyle parent=compute("parent",NULL,NULL);
    const Case cases[]={
        {"ordinary",14,400,false,LP_LH_PX,18,"\"Matrix Face\", serif",0,0,0},
        {"percent",30,650,true,LP_LH_NUMBER,1.25f,"MatrixFace",0,0,0},
        {"reset",16,400,false,LP_LH_NORMAL,0,"MatrixFace",0,0,0},
        {"reverse",18,700,true,LP_LH_NORMAL,0,"MatrixFace",0,0,0},
        {"inherit",20,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",0,0,0},
        {"unset",20,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",0,0,0},
        {"initial",16,400,false,LP_LH_NORMAL,0,"sans-serif",0,0,0},
        {"variable",25,700,false,LP_LH_NUMBER,2,"\"Runtime Face\", sans-serif",0,0,0},
        {"override",14,450,true,LP_LH_PX,18,"MatrixFace",0,0,0},
        {"before",14,600,true,LP_LH_PX,18,"MatrixFace",0,0,0},
        {"important",14,450,true,LP_LH_PX,18,"MatrixFace",0,0,0},
        {"important-font",14,600,true,LP_LH_PX,18,"MatrixFace",0,0,0},
        {"invalid",18,400,false,LP_LH_NORMAL,0,"Target",0,1,0},
        {"bad-variable",20,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",0,0,5},
        {"unknown",20,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",5,0,0},
        {"unknown-override",25,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",4,0,0},
        {"fully-overridden",22,650,false,LP_LH_PX,30,"FinalFace",0,0,0},
        {"system",20,500,true,LP_LH_NUMBER,1.5f,"Parent Face, serif",5,0,0},
        {"layer",20,400,false,LP_LH_NORMAL,0,"One",0,0,0},
        {"guard",21,400,false,LP_LH_NORMAL,0,"GuardFace",0,0,0},
        {"guard-unknown",17,400,false,LP_LH_NORMAL,0,"KnownFace",0,0,0}
    };
    for(size_t n=0;n<sizeof(cases)/sizeof(cases[0]);n++){
        unsigned char before[sizeof(parent)];memcpy(before,&parent,sizeof(parent));
        const Case *c=&cases[n];LpComputedStyle out=compute(c->name,&parent,NULL);
        check(fabsf(out.font_size-c->size)<.001f&&out.font_weight==c->weight&&out.italic==c->italic,"size/weight/style match independent expectation");
        check(out.line_height_kind==c->kind&&fabsf(out.line_height-c->lh)<.001f,"line-height type and value match");
        check(out.font_family&&!strcmp(out.font_family,c->family),"owned family list retains quoted/multiword/comma spelling");
        check(unsupported==c->u&&invalid==c->i&&substitution==c->s,"only winning unsupported/IACVT slots or invalid literals are diagnosed");
        check(!memcmp(before,&parent,sizeof(parent))&&parent.font_family&&!strcmp(parent.font_family,"Parent Face, serif"),"borrowed parent remains intact");
        lp_computed_style_free(&out);
    }
    const struct {const char *name;int expected;} weights[]={{"low",1},{"high",1000},{"exponent",1000},{"out-of-range",600},{"bolder",700},{"lighter",100},{"fraction",500}};
    for(size_t i=0;i<sizeof(weights)/sizeof(weights[0]);i++){
        LpComputedStyle out=compute(weights[i].name,&parent,NULL);check(out.font_weight==weights[i].expected,"font-weight does not truncate, revive or lose represented range");
        if(!strcmp(weights[i].name,"fraction"))check(unsupported==1&&!invalid,"valid fractional weight has explicit native fallback gate");
        lp_computed_style_free(&out);
    }
    const int inherited[]={1,99,100,349,350,549,550,749,750,899,900,1000};
    const int bolder[]={400,400,400,400,700,700,900,900,900,900,900,1000};
    const int lighter[]={1,99,100,100,100,100,400,400,700,700,700,700};
    for(size_t i=0;i<sizeof(inherited)/sizeof(inherited[0]);i++){
        char value[32];snprintf(value,sizeof(value),"%d",inherited[i]);LpComputedStyle p=compute("weight-parent",NULL,value);
        check(p.font_weight==inherited[i],"actual CSS parent has exact inherited weight");
        LpComputedStyle b=compute("bolder",&p,NULL),l=compute("lighter",&p,NULL);
        check(b.font_weight==bolder[i]&&l.font_weight==lighter[i],"relative weight table matches both range endpoints");
        lp_computed_style_free(&b);lp_computed_style_free(&l);lp_computed_style_free(&p);
    }
    subject="capability";
    check(lpcss_supports_declaration("font","italic 14px MatrixFace")==LP_SUPPORTS_TRUE,"modeled font shorthand capability uses same grammar");
    check(lpcss_supports_declaration("font","italic bogus")==LP_SUPPORTS_FALSE,"invalid shorthand capability is false");
    check(lpcss_supports_declaration("font","small-caps 14px MatrixFace")==LP_SUPPORTS_UNKNOWN,"unmodeled valid shorthand remains unknown");
    check(lpcss_supports_declaration("font-weight","1")==LP_SUPPORTS_TRUE&&lpcss_supports_declaration("font-weight","1000")==LP_SUPPORTS_TRUE,"represented weight capability includes range endpoints");
    check(lpcss_supports_declaration("font-weight","450.5")==LP_SUPPORTS_UNKNOWN,"valid unrepresentable fractional capability is not false");
    lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);printf("1..%u\n",checks);return failures?1:0;
}
