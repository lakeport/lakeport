#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failures++;printf("not ok %d - %s\n",checks,n);}}while(0)
int main(int argc,char **argv){
 const char *valid[]={"linear-gradient(in lab,red,red)","linear-gradient(to right in oklab,red,blue)","linear-gradient(in srgb-linear,red,blue)","linear-gradient(in srgb,red,blue)","linear-gradient(red)","radial-gradient(circle closest-side in lab,red,blue)","linear-gradient(red 20cqw,blue)"};
 for(unsigned i=0;i<sizeof(valid)/sizeof(*valid);i++)CHECK(lpcss_supports_declaration("background-image",valid[i])==LP_SUPPORTS_TRUE,"actual parser+shared raster capability supports rectangular gradient method");
 const char *invalid[]={"linear-gradient(red,not-a-color,blue)","linear-gradient(in invented,red,blue)","linear-gradient(red 20zz,blue)","linear-gradient(to left right,red,blue)","linear-gradient(red,,blue)","linear-gradient(red none,blue)"};
 for(unsigned i=0;i<sizeof(invalid)/sizeof(*invalid);i++)CHECK(lpcss_supports_declaration("background-image",invalid[i])==LP_SUPPORTS_FALSE,"independent browser malformed query is definite false");
 LpCssSupportsInstruction ops[]={{1,"background-image","linear-gradient(in lab,red,red)"},{2,NULL,NULL}};LpCssRule rule={0};rule.supports=ops;rule.supports_count=2;CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_FALSE,"NOT supported Lab guard remains false");
 ops[0].value="linear-gradient(in oklch longer hue,red,blue)";CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_FALSE,"NOT supported polar gradient remains false");
 CHECK(lpcss_supports_declaration("background-image","radial-gradient(in lch decreasing hue,red,blue)")==LP_SUPPORTS_TRUE,"shared polar sampler supports centred radial LCH hue method");
 ops[0].value="conic-gradient(in oklch,red,blue)";CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_FALSE,"NOT supported conic gradient remains false");
 const char *future[]={"radial-gradient(10px,red,blue)","radial-gradient(circle 10px,red,blue)","linear-gradient(red 20rlh,blue)"};
 for(unsigned i=0;i<sizeof(future)/sizeof(*future);i++){ops[0].value=future[i];CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_UNKNOWN,"valid unimplemented radius/unit remains unknown under NOT");}
 ops[0].value="linear-gradient(rgb(calc(1 + 2) 0 0),blue)";CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_FALSE,"NOT supported channel math in gradient stop is false");
 ops[0].value="linear-gradient(oklch(from #3b82f6 calc(l + 0.1) c h),blue)";CHECK(lpcss_supports_evaluate(&rule)==LP_SUPPORTS_FALSE,"NOT supported relative color in gradient stop is false");
 const char *bad_radius[]={"radial-gradient(-10px,red,blue)","radial-gradient(circle -10px,red,blue)","radial-gradient(circle 10zz,red,blue)","linear-gradient(red 20zz,blue)"};
 for(unsigned i=0;i<sizeof(bad_radius)/sizeof(*bad_radius);i++)CHECK(lpcss_supports_declaration("background-image",bad_radius[i])==LP_SUPPORTS_FALSE,"known invalid radius/unit syntax remains false");
 char many[8192]="linear-gradient(";for(int i=0;i<65;i++)strcat(many,i?",red":"red");strcat(many,")");CHECK(lpcss_supports_declaration("background-image",many)==LP_SUPPORTS_UNKNOWN,"browser-valid65stop query remains resource unknown");
 const char *css=".literal{background-image:linear-gradient(red,blue);background-image:linear-gradient(red,not-a-color,blue)}.variable{--bad:not-a-color;background-image:linear-gradient(red,blue);background-image:var(--bad)}";
 LpCssStylesheet sheet={0};CHECK(lpcss_supplement_from_css(&sheet,css,strlen(css)),"gradient value admission fixture parses");char *classes[]={"literal"};LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;LpStyleQueryNode node={0};node.record=&rec;node.tag_kind=LP_TAG_KIND_DIV;LpComputedStyle style;LpViewport vp=lp_viewport_make(640,480,1,1,false);lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);CHECK(style.precise_gradient&&style.has_gradient,"parse-time invalid literal does not erase prior valid gradient");lp_computed_style_free(&style);
 classes[0]="variable";lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);CHECK(!style.precise_gradient&&!style.has_gradient,"winning invalid variable gradient becomes initial, not earlier valid gradient");lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);
 if(argc==2){size_t length=0;char *bytes=jm_read_file(argv[1],&length),error[256];bool loaded=bytes&&lpcss_parse((uint8_t*)bytes,length,&sheet,error,sizeof(error));free(bytes);CHECK(loaded,"load actual33rule gradient LPCS producer fixture");if(loaded){classes[0]="gradient-reference-31";lpcss_cascade_compute(&sheet,&node,NULL,vp,&style);bool enhanced=false;for(size_t i=0;i<style.custom.count;i++)if(!strcmp(style.custom.entries[i].key,"--tw-gradient-position")&&!strcmp(style.custom.entries[i].val,"to right in oklab"))enhanced=true;CHECK(enhanced&&style.precise_gradient,"actual Lab supports rule selects Tailwind Oklab custom-property enhancement");lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);}}
 printf("1..%d\n",checks);return failures?1:0;
}
