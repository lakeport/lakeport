/* First8 expectations captured independently in css-variable-tokens/frontend/math-supplement.
 * Remaining controls exercise comment-safe variable argument scanning and lexical boundaries.
 * Computed fields only; no used layout, paint or current transport assertion. */
#include "../lpcss_native.h"
#include "../lp_css_token_boundary.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int checks,failed;
#define CHECK(v,n) do{checks++;if(!(v)){failed++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static LpComputedStyle compute_css(const char *css){
    LpCssStylesheet sheet={0};
    if(!lpcss_supplement_from_css(&sheet,css,strlen(css)))exit(2);
    char *classes[]={"x"};LpNodeStyle record={.classes=classes,.class_count=1};
    LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};LpComputedStyle style;
    lpcss_cascade_compute(&sheet,&node,NULL,lp_viewport_make(800,600,1,1,false),&style);
    lpcss_stylesheet_free(&sheet);return style;
}
static LpComputedStyle compute(const char *declarations){
    char css[4096];snprintf(css,sizeof(css),".x{%s}",declarations);return compute_css(css);
}
static void width_case(const char *css,bool auto_width,float px,const char *name){
    LpComputedStyle s=compute(css);CHECK(auto_width?s.width.kind==LP_LEN_AUTO:s.width.kind==LP_LEN_VALUE&&fabsf(s.width.px-px)<.001f,name);lp_computed_style_free(&s);
}
int main(void){
    width_case("width:calc(10px/**/ + /**/2px)",false,12,"comments around spaced plus preserve valid math");
    width_case("width:calc(10px/**/+ 2px)",true,0,"comment does not supply whitespace before plus");
    width_case("width:calc(10px +/**/2px)",true,0,"comment does not supply whitespace after plus");
    width_case("width:calc(10px /**/+/**/ 2px)",false,12,"actual whitespace across comments surrounds plus");
    width_case("width:calc(2/**/ * /**/5px)",false,10,"comments separate product tokens without changing math");
    width_case("width:10/**/px",true,0,"comment does not synthesize a dimension");
    LpComputedStyle s=compute("opacity:calc(.2/**/ + /**/.3)");CHECK(fabsf(s.opacity-.5f)<.001f,"number math accepts comments between tokens");lp_computed_style_free(&s);
    s=compute("opacity:.5/**/ .5");CHECK(s.opacity==1,"two numbers separated by comment remain invalid opacity");lp_computed_style_free(&s);
    width_case("width:var(--missing,/* ) , */ 12px)",false,12,"parentheses and commas in fallback comments do not terminate var");
    width_case("--a:12px;width:var(--a/* ) , */)",false,12,"comment punctuation after variable name is ignored");
    width_case("--a:12px;width:var(/* ) , */--a)",false,12,"leading comment punctuation before variable name is ignored");
    width_case("--a:2;width:calc(var(--a)/**/ * 5px)",false,10,"comments after replacement preserve complete numeric token");
    s=compute("opacity:.5/**/");CHECK(fabsf(s.opacity-.5f)<.001f,"trailing comment preserves complete opacity number");lp_computed_style_free(&s);
    LpCssBoundaryToken t=lp_css_boundary_token("1e+2px",6);CHECK(t.kind==LP_CT_DIMENSION&&t.length==6,"scientific dimension is one lexical token");
    t=lp_css_boundary_token("\\61 b",5);CHECK(t.kind==LP_CT_IDENT&&t.length==5,"hex escape consumes its terminator within the identifier");
    t=lp_css_boundary_token("url(var(--x))",13);CHECK(t.kind==LP_CT_URL&&t.length==12,"unquoted URL is atomic through first closing parenthesis");
    CHECK(lp_css_boundary_needs_comment(LP_CT_NUMBER,LP_CT_PERCENT)&&!lp_css_boundary_needs_comment(LP_CT_NUMBER,LP_CT_PLUS),"separator protects percentage joins without adding math whitespace");
    s=compute_css("/*lead*/.x{width:10px}");CHECK(s.width.kind==LP_LEN_VALUE&&s.width.px==10,"leading structural comment preserves following selector");lp_computed_style_free(&s);
    s=compute_css("@layer /*name*/ a{.x{width:10px}}");CHECK(s.width.kind==LP_LEN_VALUE&&s.width.px==10,"comment trivia before layer name preserves rule");lp_computed_style_free(&s);
    width_case("/*before*/width:10px",false,10,"comment trivia before declaration name preserves property");
    width_case("width:10px!important/**/;width:20px",false,10,"comment after important does not lose priority");
    s=compute_css("@property /*name*/ --n{/*field*/syntax:\"<length>\"/**/;inherits:false/**/;initial-value:12px/**/}.x{width:var(--n)}");
    CHECK(s.width.kind==LP_LEN_VALUE&&s.width.px==12,"registration descriptors distinguish structural trivia and initial-value tokens");lp_computed_style_free(&s);
    LpCssStylesheet refused={0};CHECK(!lpcss_supplement_from_css(&refused,"/*",2),"unterminated supplemental comment refuses without overwriting input-sized buffer");lpcss_stylesheet_free(&refused);
    printf("1..%d\n",checks);return failed?1:0;
}
