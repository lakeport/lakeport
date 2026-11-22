/* Metadata parsing does not advertise running native transition capability.
 * Valid declarations remain UNKNOWN (including under NOT), known invalid FALSE.
 */
#define main transition_values_existing_main
#include "css_transition_values_test.c"
#undef main
int main(int argc,char **argv){
 if(argc!=2)return 2;
 if(!load(argv[1]))return 2;
 case_name="capability-query";
 check(lpcss_supports_declaration("transition","opacity 100ms")==LP_SUPPORTS_UNKNOWN,"valid metadata not advertised as renderer capability");
 check(lpcss_supports_declaration("transition-property","opacity, color")==LP_SUPPORTS_UNKNOWN,"valid property list unknown until runtime adoption");
 check(lpcss_supports_declaration("transition-duration","var(--missing)")==LP_SUPPORTS_UNKNOWN,"valid variable syntax does not require current variable value");
 check(lpcss_supports_declaration("transition-timing-function","linear(0, 1)")==LP_SUPPORTS_UNKNOWN,"valid unmodeled timing remains unknown");
 check(lpcss_supports_declaration("transition-duration","-1ms")==LP_SUPPORTS_FALSE,"negative duration known invalid");
 check(lpcss_supports_declaration("transition-property","none, color")==LP_SUPPORTS_FALSE,"mixed none list known invalid");
 LpComputedStyle direct=compute("direct",NULL),negative=compute("negative",NULL),invalid=compute("invalid",NULL),variable=compute("variable",NULL);
 case_name="actual-conditional-rules";
 check(close_value(direct.opacity,.1f),"UNKNOWN direct guard does not match");
 check(close_value(negative.opacity,.2f),"NOT UNKNOWN remains gated, not true");
 check(close_value(invalid.opacity,.7f),"NOT known invalid declaration matches");
 check(close_value(variable.opacity,.4f),"NOT valid variable condition remains gated");
 lp_computed_style_free(&direct);lp_computed_style_free(&negative);lp_computed_style_free(&invalid);lp_computed_style_free(&variable);lpcss_stylesheet_free(&sheet);
 printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
