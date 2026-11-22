/* Reuse Core's complete-element fixture API; CSS does not decode numeric fields.
 * Canonical props -> shared mirror -> immutable projection -> cascade only.
 * Embedded-NUL placeholder span is observed, never passed to a C-string painter. */
#include "../lpcss_native.h"
#include "complete_element_fixture.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(!(v)){failed++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
int main(void){
    LpDataTerm *term=props(input(),none());LpElementValue *value=NULL;LpElementDecodeContext context={0};
    bool decoded=lp_element_props_decode(&context,term,&value);tf(term);
    CHECK(decoded,"canonical complete-element props decode");if(!decoded)return 1;
    LpViewMirror mirror;lp_mirror_init(&mirror);LpReplyOp create={.kind=LP_OP_CREATE_ELEMENT,.id=17,.element=value};char error[128];
    bool committed=lp_mirror_apply_op(&mirror,&create,error,sizeof(error));lp_element_value_free(value);
    CHECK(committed,"mirror commits complete props without a style patch");if(!committed){lp_mirror_free(&mirror);return 1;}
    const LpMirrorNode *mounted=lp_mirror_get(&mirror,17);const LpNodeStyle *projection=mounted?mounted->style:NULL;
    CHECK(projection&&projection->class_name_len==5&&!memcmp(projection->class_name,"class",5)&&projection->tag_kind==LP_TAG_KIND_TEXTAREA,"Core owns class and typed semantic selector projection");
    CHECK(projection&&projection->placeholder_len==5&&projection->placeholder[0]==0&&!memcmp(projection->placeholder+1,"\xf0\x9f\x98\x80",4),"canonical embedded NUL survives length-bearing placeholder projection");
    LpCssStylesheet sheet={0};const char *css=".class{width:calc(3 * 4px);opacity:.5}";
    if(!lpcss_supplement_from_css(&sheet,css,strlen(css))){lp_mirror_free(&mirror);return 2;}
    LpStyleQueryNode query={.tag_kind=projection?projection->tag_kind:0,.record=projection};LpComputedStyle style;
    lpcss_cascade_compute(&sheet,&query,NULL,lp_viewport_make(800,600,1,1,false),&style);
    CHECK(style.width.kind==LP_LEN_VALUE&&fabsf(style.width.px-12)<.001f&&fabsf(style.opacity-.5f)<.001f,"shared cascade consumes committed read-only class projection");
    lp_computed_style_free(&style);lpcss_stylesheet_free(&sheet);lp_mirror_free(&mirror);
    printf("1..%d\n",checks);return failed?1:0;
}
