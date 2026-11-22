#include "../lpcss_native.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#ifdef LP_TEST_ALLOC_FAULT
void *__real_malloc(size_t);void *__real_calloc(size_t,size_t);
static unsigned calls,fail_at;static bool tracking;
void *__wrap_malloc(size_t n){if(tracking&&++calls==fail_at)return NULL;return __real_malloc(n);}
void *__wrap_calloc(size_t n,size_t size){if(tracking&&++calls==fail_at)return NULL;return __real_calloc(n,size);}
#endif
static int checks,failures;
#define CHECK(v,n) do{checks++;if(v)printf("ok %d - %s\n",checks,n);else{failures++;printf("not ok %d - %s\n",checks,n);}}while(0)
int main(void){
 const char *css=".p{color:color(srgb .123456789 .234567891 .345678912);background-image:linear-gradient(to right in oklab,currentColor,white);--x:teal;grid-template-columns:10px 1fr;grid-template-rows:20px;grid-template-areas:'a b';grid-area:a;content:'content';font-family:Example;animation-name:sample}.c{background-image:inherit}";
 LpCssStylesheet sheet={0};CHECK(lpcss_supplement_from_css(&sheet,css,strlen(css)),"parse ownership fixture");char *classes[]={"p"};LpNodeStyle rec={0};rec.classes=classes;rec.class_count=1;LpStyleQueryNode node={0};node.record=&rec;node.tag_kind=LP_TAG_KIND_DIV;
 LpComputedStyle source,destination;LpViewport vp=lp_viewport_make(640,480,1,1,false);lpcss_cascade_compute(&sheet,&node,NULL,vp,&source);lp_computed_style_init(&destination);
 CHECK(source.precise_gradient&&source.color_value_valid&&source.color_value.c[0]>.123456788,"cascade owns sparse gradient and precise foreground");
#ifdef LP_TEST_ALLOC_FAULT
 tracking=true;calls=0;fail_at=0;
#endif
 CHECK(lp_computed_style_clone(&source,&destination),"owning deep clone succeeds");
#ifdef LP_TEST_ALLOC_FAULT
 tracking=false;unsigned allocations=calls;
#endif
 CHECK(destination.precise_gradient&&destination.precise_gradient!=source.precise_gradient&&destination.font_family!=source.font_family,"clone gradient and strings are independent allocations");
#ifdef LP_TEST_ALLOC_FAULT
 for(unsigned i=1;i<=allocations;i++){
  char *family=destination.font_family;LpPreciseGradient *gradient=destination.precise_gradient;tracking=true;calls=0;fail_at=i;bool ok=lp_computed_style_clone(&source,&destination);tracking=false;
  CHECK(!ok&&destination.font_family==family&&destination.precise_gradient==gradient,"each clone allocation failure preserves initialized destination");
 }
#endif
 classes[0]="c";LpStyleQueryNode child=node;child.style_parent=&node;LpComputedStyle inherited;lpcss_cascade_compute(&sheet,&child,&source,vp,&inherited);
 CHECK(inherited.precise_gradient&&inherited.precise_gradient!=source.precise_gradient,"explicit gradient inherit deep clones sparse value");
 CHECK(inherited.color_value.space==LP_COLOR_SRGB&&!inherited.color_value.legacy_srgb&&inherited.color_value.c[0]==source.color_value.c[0],"inheritance preserves exact foreground source coordinates and provenance");
 lp_computed_style_free(&source);LpPreparedGradient *prepared=NULL;CHECK(lp_gradient_prepare(destination.precise_gradient,256,64,&prepared)==LP_VALUE_OK,"clone remains valid after source style free");lp_gradient_prepared_free(prepared);
 CHECK(lp_gradient_prepare(inherited.precise_gradient,256,64,&prepared)==LP_VALUE_OK,"inherited clone remains valid after parent style free");lp_gradient_prepared_free(prepared);
 lp_computed_style_free(&inherited);lp_computed_style_free(&destination);lpcss_stylesheet_free(&sheet);printf("1..%d\n",checks);return failures?1:0;
}
