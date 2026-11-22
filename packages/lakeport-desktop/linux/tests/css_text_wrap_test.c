#include "lpcss_native.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static unsigned checks,failures,invalid,substitution,unsupported;static bool bad_origin;static const LpCssDecl *current;static size_t current_count;static const char *subject;
static void check(bool ok,const char *label){checks++;if(!ok){failures++;fprintf(stderr,"FAIL %s: %s\n",subject,label);}}
static void diag(const LpCssDiagnostic *d,void *p){
 (void)p;
 if(d->source.kind==LP_CSS_SOURCE_UNKNOWN){if(d->original_property||d->original_value)bad_origin=true;}
 else if(d->source.kind!=LP_CSS_SOURCE_RULE||d->source.container_index!=0||d->source.declaration_index>=current_count)bad_origin=true;
 else {const LpCssDecl *s=&current[d->source.declaration_index];if(!d->original_property||!d->original_value||strcmp(s->property,d->original_property)||strcmp(s->raw_value,d->original_value))bad_origin=true;}
 if(d->code==LP_CSS_DIAG_INVALID_LITERAL)invalid++;
 if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)substitution++;
 if(d->code==LP_CSS_DIAG_UNSUPPORTED_LOWERING)unsupported++;
}
static LpComputedStyle compute(LpCssDecl *decls,size_t n,const LpComputedStyle *parent){
 current=decls;current_count=n;invalid=substitution=unsupported=0;bad_origin=false;
 for(size_t i=0;i<n;i++)decls[i].decl_index=(uint16_t)i;
 LpCssCompound all={.tag_match=LP_TAG_MATCH_ANY};LpCssRule rule={.chain=&all,.chain_len=1,.decls=decls,.decl_count=(uint16_t)n,.layer_order=0xffff};LpCssStylesheet sheet={.rules=&rule,.rule_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV};LpComputedStyle out={0};LpCssDiagnosticOptions opts={.sink=diag};
 check(lpcss_cascade_compute_checked(&sheet,&node,parent,lp_viewport_make(320,240,1,1,false),&out,&opts)==LP_CSS_COMPUTE_OK,"checked compute");return out;
}
#define D(p,v) {p,v,false,0}
#define I(p,v) {p,v,true,0}
typedef struct {LpWhiteSpace projection;LpWhiteSpaceCollapse collapse;LpTextWrapMode wrap;LpTextWrapStyle style;uint8_t trim;unsigned invalid,substitution,unsupported;} Expected;
typedef struct {const char *name;LpCssDecl ds[6];Expected e;} Case;
#define NORMAL {LP_WS_NORMAL,LP_WSC_COLLAPSE,LP_TWM_WRAP,LP_TWS_AUTO,0,0,0,0}
#define PRE {LP_WS_PRE,LP_WSC_PRESERVE,LP_TWM_NOWRAP,LP_TWS_AUTO,0,0,0,0}
#define PREWRAP {LP_WS_PRE_WRAP,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_AUTO,0,0,0,0}
#define NOWRAP {LP_WS_NOWRAP,LP_WSC_COLLAPSE,LP_TWM_NOWRAP,LP_TWS_AUTO,0,0,0,0}
int main(void){
 subject="parent";LpCssDecl pd[]={D("white-space","pre-wrap")};LpComputedStyle parent=compute(pd,1,NULL),parent_before=parent;
 Case cases[]={
 {"inherit components",{D("color","red")},PREWRAP},
 {"wrap changes only mode",{D("white-space","pre"),D("text-wrap","wrap")},PREWRAP},
 {"nowrap changes only mode",{D("white-space","pre-wrap"),D("text-wrap-mode","nowrap")},PRE},
 {"white-space later resets wrap",{D("text-wrap","nowrap"),D("white-space","normal")},NORMAL},
 {"collapse keeps nowrap",{D("white-space","pre"),D("white-space-collapse","collapse")},NOWRAP},
 {"wrap shorthand resets style",{D("text-wrap-style","balance"),D("text-wrap","wrap")},PREWRAP},
 {"white-space keeps wrap style",{D("text-wrap-style","balance"),D("white-space","normal")},{LP_WS_NORMAL,LP_WSC_COLLAPSE,LP_TWM_WRAP,LP_TWS_BALANCE,0,0,0,0}},
 {"style-only shorthand resets mode",{D("text-wrap-mode","nowrap"),D("text-wrap","pretty")},{LP_WS_PRE_WRAP,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_PRETTY,0,0,0,0}},
 {"unordered wrap shorthand",{D("text-wrap","stable nowrap")},{LP_WS_PRE,LP_WSC_PRESERVE,LP_TWM_NOWRAP,LP_TWS_STABLE,0,0,0,0}},
 {"comment and case",{D("text-wrap","NoWrAp/**/AuTo")},PRE},
 {"invalid literal preserves earlier",{D("text-wrap","nowrap"),D("text-wrap","banana")},{LP_WS_PRE,LP_WSC_PRESERVE,LP_TWM_NOWRAP,LP_TWS_AUTO,0,1,0,0}},
 {"invalid duplicate",{D("text-wrap","nowrap"),D("text-wrap","wrap nowrap")},{LP_WS_PRE,LP_WSC_PRESERVE,LP_TWM_NOWRAP,LP_TWS_AUTO,0,1,0,0}},
 {"invalid collapse preserves earlier",{D("white-space-collapse","collapse"),D("white-space-collapse","banana")},{LP_WS_NORMAL,LP_WSC_COLLAPSE,LP_TWM_WRAP,LP_TWS_AUTO,0,1,0,0}},
 {"valid substituted shorthand",{D("--w","nowrap auto"),D("text-wrap","var(--w)")},PRE},
 {"invalid substituted shorthand blocks lower",{D("text-wrap","nowrap"),D("--w","banana"),D("text-wrap","var(--w)")},{LP_WS_PRE_WRAP,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_AUTO,0,0,2,0}},
 {"missing shorthand blocks lower",{D("text-wrap","nowrap"),D("text-wrap","var(--missing)")},{LP_WS_PRE_WRAP,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_AUTO,0,0,2,0}},
 {"invalid substituted whitespace blocks lower",{D("white-space","normal"),D("--w","banana"),D("white-space","var(--w)")},{LP_WS_PRE_WRAP,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_AUTO,0,0,3,0}},
 {"important mode independent",{I("text-wrap-mode","nowrap"),D("white-space","normal")},NOWRAP},
 {"important shorthand independent",{I("text-wrap","nowrap"),D("white-space-collapse","collapse"),D("text-wrap-style","pretty")},NOWRAP},
 {"collapse initial keeps mode",{D("white-space","pre"),D("white-space-collapse","initial")},NOWRAP},
 {"mode unset inherits only mode",{D("white-space","pre"),D("text-wrap-mode","unset")},PREWRAP},
 {"white-space initial leaves style",{D("text-wrap-style","pretty"),D("white-space","initial")},{LP_WS_NORMAL,LP_WSC_COLLAPSE,LP_TWM_WRAP,LP_TWS_PRETTY,0,0,0,0}},
 {"text-wrap initial keeps collapse",{D("white-space","pre"),D("text-wrap","initial")},PREWRAP},
 {"preserve-breaks nowrap metadata retained",{D("white-space","preserve-breaks nowrap")},{LP_WS_NORMAL,LP_WSC_PRESERVE_BREAKS,LP_TWM_NOWRAP,LP_TWS_AUTO,0,0,0,1}},
 {"break-spaces metadata retained",{D("white-space","break-spaces")},{LP_WS_NORMAL,LP_WSC_BREAK_SPACES,LP_TWM_WRAP,LP_TWS_AUTO,0,0,0,1}},
 {"trim metadata retained",{D("white-space-trim","discard-before discard-inner")},{LP_WS_NORMAL,LP_WSC_PRESERVE,LP_TWM_WRAP,LP_TWS_AUTO,5,0,0,1}},
 {"whitespace shorthand resets trim",{D("white-space-trim","discard-before"),D("white-space","pre")},PRE},
 {"text-wrap keeps trim",{D("white-space-trim","discard-before"),D("text-wrap","nowrap")},{LP_WS_NORMAL,LP_WSC_PRESERVE,LP_TWM_NOWRAP,LP_TWS_AUTO,1,0,0,1}},
 {"trim unset is noninherited",{D("white-space-trim","discard-before"),D("white-space-trim","unset")},PREWRAP}
 };
 for(size_t i=0;i<sizeof(cases)/sizeof(*cases);i++){
  Case *c=&cases[i];subject=c->name;size_t n=0;while(n<6&&c->ds[n].property)n++;LpComputedStyle out=compute(c->ds,n,&parent);Expected e=c->e;
  check(out.white_space==e.projection,"derived paint projection");check(out.white_space_collapse==e.collapse&&out.text_wrap_mode==e.wrap&&out.text_wrap_style==e.style&&out.white_space_trim==e.trim,"independent typed computed values");
  if(invalid!=e.invalid||substitution!=e.substitution||unsupported!=e.unsupported)fprintf(stderr,"diagnostics actual %u/%u/%u expected %u/%u/%u\n",invalid,substitution,unsupported,e.invalid,e.substitution,e.unsupported);
  check(invalid==e.invalid&&substitution==e.substitution&&unsupported==e.unsupported,"exact diagnostics");check(!bad_origin,"exact origin or explicitly unknown inherited origin");check(!memcmp(&parent,&parent_before,sizeof(parent)),"parent unchanged");
  LpComputedStyle clone={0};check(lp_computed_style_clone(&out,&clone),"owned clone");check(clone.white_space_collapse==out.white_space_collapse&&clone.text_wrap_mode==out.text_wrap_mode&&clone.text_wrap_style==out.text_wrap_style&&clone.white_space_trim==out.white_space_trim,"clone retains typed state");lp_computed_style_free(&clone);lp_computed_style_free(&out);
 }
 subject="inherited unsupported state";LpCssDecl unsupported_parent[]={D("white-space","pre"),D("white-space-collapse","break-spaces"),D("white-space-trim","discard-inner"),D("text-wrap-style","balance")};LpComputedStyle u=compute(unsupported_parent,4,NULL);
 LpCssDecl child[]={D("color","red")};LpComputedStyle c=compute(child,1,&u);check(c.white_space_trim==0&&c.white_space_collapse==LP_WSC_BREAK_SPACES&&c.text_wrap_mode==LP_TWM_NOWRAP&&c.text_wrap_style==LP_TWS_BALANCE,"trim initial, inherited wrap/style retained");check(unsupported==1&&!bad_origin,"inherited unsupported collapse remains diagnosed without invented origin");lp_computed_style_free(&c);
 LpCssDecl inherited[]={D("white-space","inherit"),D("white-space-collapse","preserve"),D("text-wrap-style","auto")};c=compute(inherited,3,&u);check(c.white_space_trim==4&&unsupported==1,"explicit shorthand inherit includes noninherited trim");lp_computed_style_free(&c);lp_computed_style_free(&u);lp_computed_style_free(&parent);
 printf("%s %u independent wrapping/cascade checks; %u failures\n",failures?"FAIL":"PASS",checks,failures);return failures?1:0;
}
