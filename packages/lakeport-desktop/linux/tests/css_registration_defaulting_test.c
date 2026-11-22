#define main registration_types_inventory_main
#include "css_registration_types_test.c"
#undef main
int main(int argc,char **argv){
    if(argc!=3)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END))return 2;
    long size=ftell(f);if(size<=0||fseek(f,0,SEEK_SET))return 2;
    unsigned char *bytes=malloc((size_t)size);if(!bytes)return 2;
    if(fread(bytes,1,(size_t)size,f)!=(size_t)size)return 2;
    fclose(f);char error[256]={0};bool parsed=lpcss_parse(bytes,(size_t)size,&sheet,error,sizeof(error));free(bytes);
    if(!parsed){fprintf(stderr,"%s\n",error);return 2;}
    LpComputedStyle parents[]={compute("parent-good",NULL),compute("parent-bad",NULL)};
    f=fopen(argv[2],"r");if(!f)return 2;char line[4096];unsigned rows=0;
    while(fgets(line,sizeof(line),f)){
        char *fields[8];fields[0]=line;
        for(unsigned i=1;i<8;i++){char *tab=strchr(fields[i-1],'\t');if(!tab)return 2;*tab=0;fields[i]=tab+1;}
        char *nl=strchr(fields[7],'\n');if(nl)*nl=0;
        LpComputedStyle *parent=&parents[!strncmp(fields[0],"bad-",4)];
        unsigned char before[sizeof(*parent)];memcpy(before,parent,sizeof(*parent));
        LpComputedStyle out=compute(fields[0],parent);const char *value=property(&out,fields[1]);
        float width=strtof(fields[3],NULL);
        check(!strcmp(value,fields[2]),"computed default/inherit/guaranteed-invalid tokens match browser");
        check(out.width.kind==LP_LEN_AUTO?width==200:fabsf(lp_len_resolve(out.width,200)-width)<.002f,"dependent width or explicit fallback matches browser");
        check(fabsf(lp_len_resolve(out.margin_left,200)-strtof(fields[4],NULL))<.002f,"margin consumer");
        check(fabsf(out.font_size-strtof(fields[5],NULL))<.002f,"font-size consumer");
        check(out.font_family&&!strcmp(out.font_family,fields[6]),"font-family consumer");
        check(out.background_color==(uint32_t)strtoul(fields[7],NULL,10),"background consumer");
        check(!memcmp(before,parent,sizeof(*parent)),"borrowed parent remains unchanged");
        lp_computed_style_free(&out);rows++;
    }
    fclose(f);lp_computed_style_free(&parents[0]);lp_computed_style_free(&parents[1]);lpcss_stylesheet_free(&sheet);
    printf("# rows=%u\n# %u checks, %u failures\n",rows,checks,failures);return failures?1:0;
}
