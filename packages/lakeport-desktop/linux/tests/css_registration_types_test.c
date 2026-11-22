/* Browser-derived registration typing inventory. Exact token serialization and
 * numeric consumer checks are reported separately; neither is a glyph proof. */
#include "lpcss_native.h"
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static LpCssStylesheet sheet;
static unsigned checks,failures;
static const char *subject;
static void check(bool ok,const char *label){checks++;if(!ok)failures++;printf("%s %u - %s: %s\n",ok?"ok":"not ok",checks,subject,label);}
static const char *property(const LpComputedStyle *s,const char *name){for(size_t i=0;i<s->custom.count;i++)if(!strcmp(s->custom.entries[i].key,name))return s->custom.entries[i].val;return "";}
static LpComputedStyle compute(const char *name,const LpComputedStyle *parent){
    subject=name;char *classes[]={(char*)name};LpNodeStyle record={.classes=classes,.class_count=1};
    LpStyleQueryNode ancestor={.tag_kind=LP_TAG_KIND_DIV};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=parent?&ancestor:NULL};
    LpComputedStyle out={0};
    check(lpcss_cascade_compute_checked(&sheet,&node,parent,lp_viewport_make(800,600,1,1,false),&out,NULL)==LP_CSS_COMPUTE_OK,"checked compute status");
    return out;
}
int main(int argc,char **argv){
    if(argc!=3)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);char error[256]={0};bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    LpComputedStyle parent=compute("parent",NULL);
    f=fopen(argv[2],"r");if(!f)return 2;char line[4096];unsigned rows=0;
    while(fgets(line,sizeof(line),f)){
        char *fields[8];fields[0]=line;
        for(unsigned i=1;i<8;i++){char *tab=strchr(fields[i-1],'\t');if(!tab)return 2;*tab=0;fields[i]=tab+1;}
        char *nl=strchr(fields[7],'\n');if(nl)*nl=0;
        unsigned char before[sizeof(parent)];memcpy(before,&parent,sizeof(parent));
        LpComputedStyle out=compute(fields[0],&parent);
        const char *value=property(&out,fields[1]);float expected_width=strtof(fields[3],NULL);
        check(!strcmp(value,fields[2]),"registered computed token serialization");
        check(out.width.kind==LP_LEN_AUTO?expected_width==200:fabsf(lp_len_resolve(out.width,200)-expected_width)<.002f,"width consumer (AUTO compared in known 200px containing box)");
        check(fabsf(lp_len_resolve(out.margin_left,200)-strtof(fields[4],NULL))<.002f,"margin consumer");
        check(fabsf(out.font_size-strtof(fields[5],NULL))<.002f,"font-size consumer");
        check(out.font_family&&!strcmp(out.font_family,fields[6]),"font-family consumer");
        uint32_t background=(uint32_t)strtoul(fields[7],NULL,10);
        check(out.background_color==background,"quantized background consumer (browser canvas sRGB normalization)");
        check(!memcmp(before,&parent,sizeof(parent)),"borrowed parent graph unchanged");
        printf("DATA\t%s\t%s\t%s\t%s\t%.9g\t%.9g\t%d\t%u\t%u\n",fields[0],fields[1],fields[2],value,expected_width,lp_len_resolve_or(out.width,200,200),out.width.kind,background,out.background_color);
        lp_computed_style_free(&out);rows++;
    }
    fclose(f);lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);
    printf("# rows=%u\n# %u checks, %u failures\n",rows,checks,failures);return failures?1:0;
}
