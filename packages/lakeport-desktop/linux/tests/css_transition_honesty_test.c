/* The native ALL subset is explicit; valid unimplemented origin revert is gated.
 * This test deliberately does not claim full origin rollback is implemented.
 */
#define main transition_values_existing_main
#include "css_transition_values_test.c"
#undef main
int main(int argc,char **argv){
 if(argc!=2)return 2;
 if(!load(argv[1]))return 2;
 const char*active[]={"explicit-all","implicit-all","delay-all"};
 for(size_t i=0;i<3;i++){
  LpComputedStyle style=compute(active[i],NULL);
  check(observed.codes[LP_CSS_DIAG_APPROXIMATION]==1,"active ALL native subset emits one source-associated warning");
  LpCssTransitionItem out=item(&style,0);
  check(out.kind==LP_CSS_TRANSITION_ALL&&out.property_mask==LP_CSS_TRANSITION_NATIVE_MASK,"known native categories remain usable");
  if(i<2)selected(&style,LP_CSS_TRANSITION_COLOR,0,100);
  else check(close_value(out.duration_ms,0)&&close_value(out.delay_ms,100),"positive delay also exposes partial native ALL behavior");
  lp_computed_style_free(&style);
 }
 const char*inactive[]={"zero-all","negative-delay-only","none-active"};
 for(size_t i=0;i<3;i++){
  LpComputedStyle style=compute(inactive[i],NULL);
  check(observed.codes[LP_CSS_DIAG_APPROXIMATION]==0,"disabled or nonpositive combined duration has no partial ALL warning");
  lp_computed_style_free(&style);
 }
 LpComputedStyle style=compute("origin-revert",NULL);
 gated(&style,LP_CSS_TRANSITION_UNRESOLVED_PROPERTY,true);
 check(lpcss_transition_item_count(&style)==0,"unimplemented origin rollback cannot revive lower transition list");lp_computed_style_free(&style);
 style=compute("origin-longhand",NULL);gated(&style,LP_CSS_TRANSITION_UNRESOLVED_DURATION,true);lp_computed_style_free(&style);
 lpcss_stylesheet_free(&sheet);printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
