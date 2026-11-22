/* Independent browser8-case comment/whitespace oracle. Pass the actual
 * comment-preserving compiler math8.lpcss, not supplemental CSS. */
#include "../lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc,char **argv){
    if(argc!=2)return 2;
    FILE *f=fopen(argv[1],"rb");if(!f)return 2;
    if(fseek(f,0,SEEK_END)){fclose(f);return 2;}long n=ftell(f);rewind(f);
    if(n<=0){fclose(f);return 2;}uint8_t *bytes=malloc((size_t)n);if(!bytes){fclose(f);return 2;}
    bool read=fread(bytes,1,(size_t)n,f)==(size_t)n;fclose(f);LpCssStylesheet sheet={0};char error[128];
    bool decoded=read&&lpcss_parse(bytes,(size_t)n,&sheet,error,sizeof(error));free(bytes);if(!decoded)return 2;
    const char *names[]={"space-plus-space","comment-plus-space","space-plus-comment","space-comment-plus-comment-space","multiply-comments","number-comment-unit","opacity-space-plus-space","opacity-two-values"};
    const float expected[]={12,-1,-1,12,10,-1,.5f,1};int failed=0;
    for(unsigned i=0;i<8;i++){
        char *classes[]={(char*)names[i]};LpNodeStyle record={.classes=classes,.class_count=1};
        LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};LpComputedStyle s;
        lpcss_cascade_compute(&sheet,&node,NULL,lp_viewport_make(800,600,1,1,false),&s);
        bool ok=i>=6?fabsf(s.opacity-expected[i])<.001f:expected[i]<0?s.width.kind==LP_LEN_AUTO:s.width.kind==LP_LEN_VALUE&&fabsf(s.width.px-expected[i])<.001f;
        if(!ok)failed++;
        printf("%s %u - %s\n",ok?"ok":"not ok",i+1,names[i]);lp_computed_style_free(&s);
    }
    lpcss_stylesheet_free(&sheet);puts("1..8");return failed?1:0;
}
