/* Independent computed transition metadata and lookup cases over actual LPCS.
 * CSS Transitions1: matching/repeating lists, last match, shorthand and times.
 * No clock, cross-frame interpolation, layout or paint proof is claimed.
 */
#include "lpcss_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {size_t total,codes[8];bool bad_source;} Diagnostics;
static LpCssStylesheet sheet;
static Diagnostics observed;
static int checks,failures;
static const char *case_name;
static void check(bool ok,const char *label){checks++;if(!ok)failures++;printf("%s %d - %s: %s\n",ok?"ok":"not ok",checks,case_name,label);}
static bool close_value(float a,float b){return fabsf(a-b)<.001f;}
static void diagnostic(const LpCssDiagnostic *d,void *unused){
 (void)unused;observed.total++;
 if((unsigned)d->code<8)observed.codes[d->code]++;
 if(d->source.kind!=LP_CSS_SOURCE_RULE){observed.bad_source=true;return;}
 uint32_t ri=d->source.container_index,di=d->source.declaration_index;
 if(ri>=sheet.rule_count||di>=sheet.rules[ri].decl_count){observed.bad_source=true;return;}
 const LpCssDecl *decl=&sheet.rules[ri].decls[di];
 if(!d->original_property||!d->original_value||strcmp(d->original_property,decl->property)||strcmp(d->original_value,decl->raw_value))observed.bad_source=true;
 if(d->code==LP_CSS_DIAG_INVALID_LITERAL&&d->phase!=LP_CSS_PHASE_ADMISSION)observed.bad_source=true;
 if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED&&d->phase!=LP_CSS_PHASE_WINNER)observed.bad_source=true;
}
static bool load(const char *path){
 FILE*f=fopen(path,"rb");if(!f)return false;
 if(fseek(f,0,SEEK_END)){fclose(f);return false;}long n=ftell(f);
 if(n<=0||fseek(f,0,SEEK_SET)){fclose(f);return false;}
 unsigned char*b=malloc((size_t)n);if(!b){fclose(f);return false;}
 bool ok=fread(b,1,(size_t)n,f)==(size_t)n;fclose(f);char error[256]={0};
 if(ok)ok=lpcss_parse(b,(size_t)n,&sheet,error,sizeof(error));
 free(b);
 if(!ok)fprintf(stderr,"fixture: %s\n",error);
 return ok;
}
static LpComputedStyle compute(const char *name,const LpComputedStyle *parent){
 case_name=name;observed=(Diagnostics){0};char*classes[]={(char*)name};
 LpNodeStyle record={.classes=classes,.class_count=1};LpStyleQueryNode ancestor={.tag_kind=LP_TAG_KIND_DIV};
 LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV,.record=&record,.style_parent=parent?&ancestor:NULL};
 LpCssDiagnosticOptions options={.sink=diagnostic,.target="shared-c-transition-test"};LpComputedStyle out={0};
 check(lpcss_cascade_compute_checked(&sheet,&node,parent,lp_viewport_make(800,600,1,1,false),&out,&options)==LP_CSS_COMPUTE_OK,"checked compute succeeds");
 check(!observed.bad_source,"all diagnostics reference exact original declaration tokens");return out;
}
static LpCssTransitionItem item(const LpComputedStyle *style,size_t index){
 LpCssTransitionItem out={0};check(lpcss_transition_item_at(style,index,&out),"resolved item lookup succeeds");
 check(out.property_index==index,"property-list index retained");return out;
}
static void selected(const LpComputedStyle *style,uint32_t bit,size_t index,float duration){
 LpCssTransitionItem out={0};check(lpcss_transition_for_property(style,bit,&out),"last matching property selected");
 check(out.property_index==index&&close_value(out.duration_ms,duration),"selected index and duration match independent expectation");
}
static void initial(const LpComputedStyle *style){
 check(lpcss_transition_unresolved_components(style)==0,"initial metadata is resolved");
 check(lpcss_transition_item_count(style)==1,"initial property singleton all");LpCssTransitionItem out=item(style,0);
 check(out.kind==LP_CSS_TRANSITION_ALL&&out.property_mask==LP_CSS_TRANSITION_NATIVE_MASK,"all has explicit kind and native mask");
 check(close_value(out.duration_ms,0)&&close_value(out.delay_ms,0),"initial time singletons zero");
 check(out.timing.kind==LP_TF_CUBIC&&close_value(out.timing.x1,.25f)&&close_value(out.timing.y1,.1f)&&close_value(out.timing.x2,.25f)&&close_value(out.timing.y2,1),"initial ease curve");
}
static void gated(const LpComputedStyle *style,uint32_t flag,bool diagnostic_expected){
 check((lpcss_transition_unresolved_components(style)&flag)!=0,"native-unimplemented component gate retained");
 LpCssTransitionItem out,before;memset(&out,0xa5,sizeof(out));before=out;
 check(!lpcss_transition_item_at(style,0,&out)&&!memcmp(&out,&before,sizeof(out)),"gated item lookup preserves destination");
 check(!lpcss_transition_for_property(style,LP_CSS_TRANSITION_OPACITY,&out)&&!memcmp(&out,&before,sizeof(out)),"gated selection preserves destination");
 check((!diagnostic_expected||observed.total>0)&&observed.codes[LP_CSS_DIAG_INVALID_LITERAL]==0,"unsupported gate is distinct from invalid CSS; direct authored values diagnosed");
}
int main(int argc,char **argv){
 if(argc!=2){fprintf(stderr,"usage: css_transition_values_test cases.lpcss\n");return 2;}
 if(!load(argv[1]))return 2;
 LpComputedStyle style=compute("default",NULL);initial(&style);lp_computed_style_free(&style);
 style=compute("none",NULL);check(lpcss_transition_item_count(&style)==1,"none retained as an explicit singleton");
 LpCssTransitionItem out=item(&style,0);check(out.kind==LP_CSS_TRANSITION_NONE&&out.property_mask==0,"none differs from all");
 LpCssTransitionItem sentinel,before;memset(&sentinel,0xa5,sizeof(sentinel));before=sentinel;
 check(!lpcss_transition_for_property(&style,LP_CSS_TRANSITION_OPACITY,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"none selection absent, output unchanged");lp_computed_style_free(&style);

 style=compute("five",NULL);check(lpcss_transition_item_count(&style)==5,"all five preserved motion categories represented");
 const uint32_t masks[]={LP_CSS_TRANSITION_OPACITY,LP_CSS_TRANSITION_BACKGROUND_COLOR,LP_CSS_TRANSITION_TRANSFORM,LP_CSS_TRANSITION_COLOR,LP_CSS_TRANSITION_BORDER_COLOR_MASK};
 const float durations[]={100,200,300,400,500},delays[]={10,-20,0,0,0};
 for(size_t i=0;i<5;i++){out=item(&style,i);check(out.kind==LP_CSS_TRANSITION_NAMED&&out.property_mask==masks[i],"property mask exact");check(close_value(out.duration_ms,durations[i])&&close_value(out.delay_ms,delays[i]),"shorthand duration and signed delay exact");}
 out=item(&style,4);check(out.timing.kind==LP_TF_STEPS&&out.timing.steps==3&&out.timing.step_pos==0,"steps timing typed without token splitting at comma");
 for(uint32_t bit=LP_CSS_TRANSITION_BORDER_TOP_COLOR;bit<=LP_CSS_TRANSITION_BORDER_LEFT_COLOR;bit<<=1)selected(&style,bit,4,500);
 lp_computed_style_free(&style);

 style=compute("last-match",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,3,400);selected(&style,LP_CSS_TRANSITION_COLOR,0,100);selected(&style,LP_CSS_TRANSITION_BORDER_LEFT_COLOR,2,300);selected(&style,LP_CSS_TRANSITION_BORDER_RIGHT_COLOR,1,200);lp_computed_style_free(&style);
 style=compute("last-all",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,1,200);lp_computed_style_free(&style);
 style=compute("zero-last",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,1,0);lp_computed_style_free(&style);
 style=compute("long",NULL);check(lpcss_transition_item_count(&style)==12,"lists beyond old eight-item cap survive");
 for(size_t i=0;i<12;i++){out=item(&style,i);check(close_value(out.duration_ms,10*(float)(i%3+1))&&close_value(out.delay_ms,i%2?2:-1),"shorter time lists cycle");check(out.timing.kind==(i%2?LP_TF_CUBIC:LP_TF_LINEAR),"shorter timing list cycles");}lp_computed_style_free(&style);

 LpComputedStyle parent=compute("list-parent",NULL);check(parent.transitions.duration_count==2&&parent.transitions.delay_count==3&&parent.transitions.timing_count==4,"unused computed longhand tails retained");
 LpComputedStyle child=compute("list-child",&parent);check(lpcss_transition_item_count(&child)==4,"child has its own longer property list");
 const float child_delays[]={0,-50,30,0};
 for(size_t i=0;i<4;i++){out=item(&child,i);check(close_value(out.duration_ms,i%2?200:100)&&close_value(out.delay_ms,child_delays[i]),"inherited unused list tails become active");}
 check(child.transitions.durations_ms!=parent.transitions.durations_ms&&child.transitions.delays_ms!=parent.transitions.delays_ms&&child.transitions.timings!=parent.transitions.timings,"inherited component arrays independently owned");
 LpComputedStyle inherited=compute("inherit-all",&parent);check(inherited.transitions.property_count==parent.transitions.property_count&&inherited.transitions.duration_count==2&&inherited.transitions.delay_count==3&&inherited.transitions.timing_count==4,"shorthand inherit retains independent computed lengths");
 check(inherited.transitions.properties!=parent.transitions.properties&&inherited.transitions.properties[0].property_name!=parent.transitions.properties[0].property_name,"inherited property array and name independently owned");
 style=compute("initial",&parent);initial(&style);lp_computed_style_free(&style);style=compute("unset",&parent);initial(&style);lp_computed_style_free(&style);
 style=compute("inherit-all",NULL);initial(&style);lp_computed_style_free(&style);

 style=compute("unknown",NULL);check(lpcss_transition_item_count(&style)==2&&observed.total==0,"width is natively supported since M8p");out=item(&style,0);check(out.kind==LP_CSS_TRANSITION_NAMED&&out.property_mask==LP_CSS_TRANSITION_WIDTH&&!strcmp(out.property_name,"width"),"width has native transition mask");selected(&style,LP_CSS_TRANSITION_OPACITY,1,200);lp_computed_style_free(&style);
 LpComputedStyle long_name=compute("long-name",NULL);out=item(&long_name,0);check(out.kind==LP_CSS_TRANSITION_UNSUPPORTED&&strlen(out.property_name)==241&&!strncmp(out.property_name,"future-",7),"unknown exact241-byte name survives, no fixed token buffer");
 style=compute("variables",NULL);out=item(&style,0);check(close_value(out.duration_ms,125)&&close_value(out.delay_ms,-25)&&out.timing.kind==LP_TF_CUBIC&&close_value(out.timing.x1,.2f)&&close_value(out.timing.y1,.3f)&&close_value(out.timing.x2,.4f)&&close_value(out.timing.y2,.5f),"shared variable substitution reaches all shorthand components");lp_computed_style_free(&style);

 style=compute("shorthand-first",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,300);selected(&style,LP_CSS_TRANSITION_COLOR,1,300);lp_computed_style_free(&style);
 style=compute("longhand-first",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,100);selected(&style,LP_CSS_TRANSITION_COLOR,1,200);lp_computed_style_free(&style);
 style=compute("important",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,300);lp_computed_style_free(&style);
 const char *invalid[]={"invalid-duration","invalid-unitless","invalid-shorthand","invalid-none-list","invalid-none-shorthand","invalid-timing","invalid-steps"};
 for(size_t i=0;i<sizeof(invalid)/sizeof(invalid[0]);i++){style=compute(invalid[i],NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,150);out=item(&style,0);check(out.timing.kind==LP_TF_LINEAR,"invalid literal does not erase earlier valid timing");check(observed.codes[LP_CSS_DIAG_INVALID_LITERAL]>0,"known-invalid literal diagnosed at admission");lp_computed_style_free(&style);}
 style=compute("badvar-duration",NULL);out=item(&style,0);check(out.kind==LP_CSS_TRANSITION_NAMED&&out.property_mask==LP_CSS_TRANSITION_OPACITY&&close_value(out.duration_ms,0),"invalid computed duration takes initial, not lower150ms");check(observed.codes[LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED]>0,"invalid substituted duration distinguished from literal invalidity");lp_computed_style_free(&style);
 const char *badshort[]={"badvar-shorthand","missingvar"};
 for(size_t i=0;i<2;i++){style=compute(badshort[i],NULL);initial(&style);check(observed.codes[LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED]>0,"invalid variable shorthand remains winner with unset semantics");lp_computed_style_free(&style);}

 LpComputedStyle timing_parent=compute("gate-timing",NULL);check(lpcss_transition_unresolved_components(&timing_parent)==0,"linear() timing is resolved");out=item(&timing_parent,0);check(out.timing.kind==LP_TF_LINEAR_FN&&out.timing.linear_count==2&&close_value(out.timing.linear_stops[0].input,0)&&close_value(out.timing.linear_stops[0].output,0)&&close_value(out.timing.linear_stops[1].input,1)&&close_value(out.timing.linear_stops[1].output,1),"linear(0, 1) timing value retained");
 style=compute("gate-time",NULL);gated(&style,LP_CSS_TRANSITION_UNRESOLVED_DURATION,true);lp_computed_style_free(&style);
 LpComputedStyle behavior_parent=compute("gate-behavior",NULL);check(lpcss_transition_unresolved_components(&behavior_parent)==0,"allow-discrete behavior is resolved");out=item(&behavior_parent,0);check(out.behavior==LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE,"allow-discrete behavior value retained");
 style=compute("gate-reset",NULL);check(lpcss_transition_unresolved_components(&style)==0,"reset clears timing component gate");selected(&style,LP_CSS_TRANSITION_OPACITY,0,100);lp_computed_style_free(&style);
 style=compute("gate-reset-other",NULL);check(lpcss_transition_unresolved_components(&style)==0,"other component override keeps resolved linear() timing");out=item(&style,0);check(out.timing.kind==LP_TF_LINEAR_FN&&out.timing.linear_count==2,"linear() timing survives other longhand override");lp_computed_style_free(&style);
 style=compute("gate-inherit",&timing_parent);check(lpcss_transition_unresolved_components(&style)==0,"inherited linear() timing resolved");out=item(&style,0);check(out.timing.kind==LP_TF_LINEAR_FN&&out.timing.linear_count==2,"inherited linear() timing value retained");check(style.transitions.timings!=timing_parent.transitions.timings,"inherited linear() timing array independently owned");lp_computed_style_free(&style);
 style=compute("behavior-reset",NULL);check(lpcss_transition_unresolved_components(&style)==0,"normal resets behavior");out=item(&style,0);check(out.behavior==LP_TRANSITION_BEHAVIOR_NORMAL,"normal behavior value retained");selected(&style,LP_CSS_TRANSITION_OPACITY,0,100);lp_computed_style_free(&style);
 style=compute("behavior-inherit",&behavior_parent);check(lpcss_transition_unresolved_components(&style)==0,"inherited behavior resolved");out=item(&style,0);check(out.behavior==LP_TRANSITION_BEHAVIOR_ALLOW_DISCRETE,"inherited allow-discrete retained");check(style.transitions.behaviors!=behavior_parent.transitions.behaviors,"inherited behavior array independently owned");lp_computed_style_free(&style);
 style=compute("aliases",NULL);selected(&style,LP_CSS_TRANSITION_BACKGROUND_COLOR,0,10);selected(&style,LP_CSS_TRANSITION_BORDER_RIGHT_COLOR,1,20);selected(&style,LP_CSS_TRANSITION_BORDER_LEFT_COLOR,2,30);selected(&style,LP_CSS_TRANSITION_TRANSFORM,5,60);lp_computed_style_free(&style);
 style=compute("layered",NULL);selected(&style,LP_CSS_TRANSITION_COLOR,0,200);lp_computed_style_free(&style);
 style=compute("revert-property",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,200);lp_computed_style_free(&style);
 style=compute("revert-shorthand",NULL);selected(&style,LP_CSS_TRANSITION_OPACITY,0,100);lp_computed_style_free(&style);

 case_name="lookup-refusal";memset(&sentinel,0xa5,sizeof(sentinel));before=sentinel;
 check(!lpcss_transition_item_at(&child,SIZE_MAX,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"out-of-range lookup preserves output");
 check(!lpcss_transition_for_property(&child,0,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"zero property bit refused");
 check(!lpcss_transition_for_property(&child,3,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"multi-bit property selector refused");
 check(!lpcss_transition_for_property(&child,UINT32_C(1)<<25,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"unrepresented property bit refused");
 check(!lpcss_transition_item_at(NULL,0,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"null style refused");
 LpComputedStyle opaque_gate=compute("default",NULL),gate_clone={0};case_name="whole-clone-preserves-entire-gate";
 opaque_gate.transitions.unresolved_components=UINT32_C(0x80000000);
 check(!lpcss_transition_item_at(&opaque_gate,0,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"any nonzero gate refuses source lookup");
 check(lp_computed_style_clone(&opaque_gate,&gate_clone),"gated style clone succeeds");
 check(gate_clone.transitions.unresolved_components==opaque_gate.transitions.unresolved_components,"full clone preserves even unrecognized gate bits");
 check(!lpcss_transition_item_at(&gate_clone,0,&sentinel)&&!memcmp(&sentinel,&before,sizeof(sentinel)),"clone does not turn unavailable data into active defaults");
 lp_computed_style_free(&opaque_gate);lp_computed_style_free(&gate_clone);case_name="lookup-refusal";
 LpComputedStyle clone={0};check(lp_computed_style_clone(&child,&clone),"public owned style clone succeeds");
 check(clone.transitions.properties!=child.transitions.properties&&clone.transitions.properties[0].property_name!=child.transitions.properties[0].property_name&&clone.transitions.durations_ms!=child.transitions.durations_ms,"clone owns arrays and names independently");
 lp_computed_style_free(&parent);lp_computed_style_free(&child);lp_computed_style_free(&timing_parent);lp_computed_style_free(&behavior_parent);lpcss_stylesheet_free(&sheet);
 case_name="after-parent-and-sheet-free";selected(&clone,LP_CSS_TRANSITION_TRANSFORM,1,200);out=item(&clone,1);check(!strcmp(out.property_name,"transform")&&close_value(out.delay_ms,-50),"cloned item strings and time tails remain usable");
 out=item(&long_name,0);check(strlen(out.property_name)==241&&out.property_name[240]=='x',"long name survives source and parent release");
 out=item(&inherited,0);check(!strcmp(out.property_name,"opacity")&&close_value(out.duration_ms,100),"inherited name remains usable");
 lp_computed_style_free(&clone);lp_computed_style_free(&long_name);lp_computed_style_free(&inherited);
 printf("# %d checks, %d failures\n",checks,failures);return failures?1:0;
}
