/* Numeric representation bounds are explicit resource failures, not truncation
 * or syntax invalidity. Negative durations remain invalid even above float range.
 */
#define main transition_values_existing_main
#include "css_transition_values_test.c"
#undef main
static uint64_t hash_bytes(uint64_t hash,const void *data,size_t n){
 const unsigned char*p=data;for(size_t i=0;i<n;i++){hash^=p[i];hash*=UINT64_C(1099511628211);}return hash;
}
static uint64_t transition_hash(const LpComputedStyle *style){
 const LpCssTransitions*t=&style->transitions;uint64_t h=UINT64_C(1469598103934665603);
 for(size_t i=0;i<t->property_count;i++){
  h=hash_bytes(h,&t->properties[i].kind,sizeof(t->properties[i].kind));
  h=hash_bytes(h,&t->properties[i].property_mask,sizeof(t->properties[i].property_mask));
  h=hash_bytes(h,t->properties[i].property_name,strlen(t->properties[i].property_name)+1);
 }
 h=hash_bytes(h,t->durations_ms,t->duration_count*sizeof(float));
 h=hash_bytes(h,t->delays_ms,t->delay_count*sizeof(float));
 return hash_bytes(h,t->timings,t->timing_count*sizeof(LpTimingFn));
}
int main(int argc,char **argv){
 if(argc!=2)return 2;
 if(!load(argv[1]))return 2;
 const char*names[]={"huge-steps","huge-duration","huge-delay"};
 for(size_t i=0;i<3;i++){
  LpComputedStyle out=compute("five",NULL),before_style;
  memcpy(&before_style,&out,sizeof(out));uint64_t before_hash=transition_hash(&out);
  case_name=names[i];observed=(Diagnostics){0};char*classes[]={(char*)names[i]};
  LpNodeStyle record={.classes=classes,.class_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record};
  LpCssDiagnosticOptions options={.sink=diagnostic,.target="shared-c-transition-limit"};
  LpCssComputeStatus status=lpcss_cascade_compute_checked(&sheet,&node,NULL,lp_viewport_make(800,600,1,1,false),&out,&options);
  check(status==LP_CSS_COMPUTE_RESOURCE_FAILURE,"unrepresentable valid value refuses checked candidate");
  check(!memcmp(&out,&before_style,sizeof(out))&&transition_hash(&out)==before_hash,"existing owned destination and lists preserved exactly");
  check(observed.codes[LP_CSS_DIAG_RESOURCE_FAILURE]==1&&!observed.codes[LP_CSS_DIAG_INVALID_LITERAL]&&!observed.bad_source,"exactly one source-bound resource diagnostic, not invalid CSS");
  lp_computed_style_free(&out);
 }
 LpComputedStyle negative=compute("negative-huge-duration",NULL);
 selected(&negative,LP_CSS_TRANSITION_OPACITY,0,150);
 check(observed.codes[LP_CSS_DIAG_INVALID_LITERAL]>0&&!observed.codes[LP_CSS_DIAG_RESOURCE_FAILURE],"negative duration is invalid independently of representable positive magnitude");
 lp_computed_style_free(&negative);lpcss_stylesheet_free(&sheet);
 printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
