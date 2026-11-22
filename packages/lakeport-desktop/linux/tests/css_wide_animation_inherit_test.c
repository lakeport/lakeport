/* Effective animated computed transform inheritance; no live host clock. */
#define main css_wide_existing_main
#include "css_wide_keywords_test.c"
#undef main
int main(int argc,char **argv){
 if(argc!=2)return 2;
 LpCssStylesheet sheet={0};if(!load(argv[1],&sheet))return 2;
 case_name="fractional-at-rest-transform-inherit";
 LpComputedStyle parent=compute(&sheet,"animated-parent",NULL),child=compute(&sheet,"animated-child",&parent);
 float ptx,pty,psx,psy,pdeg,ctx,cty,csx,csy,cdeg;
 lp_transform_resolve(&parent.transform,100,100,&ptx,&pty,&psx,&psy,&pdeg);
 lp_transform_resolve(&child.transform,100,100,&ctx,&cty,&csx,&csy,&cdeg);
 check("parent fractional fill50px control",close_value(ptx,50));
 check("child inherits effective parent transform50px",close_value(ctx,50));
 printf("# parentTx=%g childTx=%g\n",ptx,ctx);
 lp_computed_style_free(&child);lp_computed_style_free(&parent);lpcss_stylesheet_free(&sheet);
 printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
