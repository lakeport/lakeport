#include "lpcss_native.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static unsigned failures,checks,invalid,unresolved,substitution;static bool bad_source;
static const char *value;
static void diag(const LpCssDiagnostic *d,void *unused){
 (void)unused;
 if(d->source.kind!=LP_CSS_SOURCE_RULE||d->source.container_index!=0||d->source.declaration_index!=2||!d->original_property||strcmp(d->original_property,"white-space")||!d->original_value||strcmp(d->original_value,value))bad_source=true;
 if(d->code==LP_CSS_DIAG_INVALID_LITERAL)invalid++;
 if(d->code==LP_CSS_DIAG_UNSUPPORTED_LOWERING)unresolved++;
 if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)substitution++;
}
static void check(bool ok,const char *label){checks++;if(!ok){failures++;fprintf(stderr,"FAIL %s: %s\n",value,label);}}
static void run(const char *v,LpWhiteSpace expected,unsigned inv,unsigned uns,unsigned sub){
 value=v;invalid=unresolved=substitution=0;bad_source=false;
 LpCssDecl decls[]={{"white-space","pre",false,0},{"--w","banana",false,1},{"white-space",v,false,2}};
 LpCssCompound all={.tag_match=LP_TAG_MATCH_ANY};LpCssRule rule={.chain=&all,.chain_len=1,.decls=decls,.decl_count=3};LpCssStylesheet sheet={.rules=&rule,.rule_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV};
 LpComputedStyle parent={0},out={0};lp_computed_style_init(&parent);parent.white_space=LP_WS_PRE_LINE;parent.white_space_collapse=LP_WSC_PRESERVE_BREAKS;
 LpCssDiagnosticOptions opts={.sink=diag};
 check(lpcss_cascade_compute_checked(&sheet,&node,&parent,lp_viewport_make(320,240,1,1,false),&out,&opts)==LP_CSS_COMPUTE_OK,"checked compute");
 check(out.white_space==expected,"computed mode");check(invalid==inv&&unresolved==uns&&substitution==sub,"exact diagnostics");check(!bad_source,"original declaration provenance");
 lp_computed_style_free(&out);lp_computed_style_free(&parent);
}
int main(void){
 run("normal",LP_WS_NORMAL,0,0,0);run("pre",LP_WS_PRE,0,0,0);run("pre-wrap",LP_WS_PRE_WRAP,0,0,0);run("pre-line",LP_WS_PRE_LINE,0,0,0);run("nowrap",LP_WS_NOWRAP,0,0,0);
 run("preserve nowrap",LP_WS_PRE,0,0,0);run("nowrap preserve",LP_WS_PRE,0,0,0);run("collapse wrap",LP_WS_NORMAL,0,0,0);run("wrap collapse",LP_WS_NORMAL,0,0,0);run("collapse nowrap",LP_WS_NOWRAP,0,0,0);run("preserve wrap",LP_WS_PRE_WRAP,0,0,0);run("preserve-breaks wrap",LP_WS_PRE_LINE,0,0,0);run("wrap",LP_WS_NORMAL,0,0,0);run("collapse",LP_WS_NORMAL,0,0,0);run("preserve",LP_WS_PRE_WRAP,0,0,0);run("preserve-breaks",LP_WS_PRE_LINE,0,0,0);run("PRESerVE/**/NOWRAP",LP_WS_PRE,0,0,0);run("none preserve nowrap",LP_WS_PRE,0,0,0);
 run("banana",LP_WS_PRE,1,0,0);run("normal nowrap",LP_WS_PRE,1,0,0);run("preserve collapse",LP_WS_PRE,1,0,0);run("wrap nowrap",LP_WS_PRE,1,0,0);run("pre pre",LP_WS_PRE,1,0,0);run("none discard-before",LP_WS_PRE,1,0,0);run("discard-inner discard-inner",LP_WS_PRE,1,0,0);run("1px",LP_WS_PRE,1,0,0);
 run("break-spaces",LP_WS_NORMAL,0,1,0);run("preserve-breaks nowrap",LP_WS_NORMAL,0,1,0);run("discard-before preserve wrap",LP_WS_NORMAL,0,1,0);run("preserve-spaces",LP_WS_NORMAL,0,1,0);run("discard",LP_WS_NORMAL,0,1,0);run("p\\72 e",LP_WS_PRE_LINE,0,3,0);
 run("var(--w)",LP_WS_PRE_LINE,0,0,3);run("var(--missing, preserve nowrap)",LP_WS_PRE,0,0,0);run("inherit",LP_WS_PRE_LINE,0,0,0);run("unset",LP_WS_PRE_LINE,0,0,0);run("initial",LP_WS_NORMAL,0,0,0);
 const struct {const char *value;LpSupportsResult result;} queries[]={
 {"pre",LP_SUPPORTS_TRUE},{"preserve nowrap",LP_SUPPORTS_TRUE},{"wrap collapse",LP_SUPPORTS_TRUE},{"none preserve wrap",LP_SUPPORTS_TRUE},{"PRESerVE/**/NOWRAP",LP_SUPPORTS_TRUE},
 {"banana",LP_SUPPORTS_FALSE},{"wrap nowrap",LP_SUPPORTS_FALSE},{"normal nowrap",LP_SUPPORTS_FALSE},{"none discard-before",LP_SUPPORTS_FALSE},
 {"preserve-breaks nowrap",LP_SUPPORTS_UNKNOWN},{"break-spaces",LP_SUPPORTS_UNKNOWN},{"discard-before preserve wrap",LP_SUPPORTS_UNKNOWN},{"var(--w)",LP_SUPPORTS_UNKNOWN}};
 for(size_t i=0;i<sizeof(queries)/sizeof(queries[0]);i++){value=queries[i].value;check(lpcss_supports_declaration("white-space",value)==queries[i].result,"independent capability result");}
 printf("%s %u checks across 37 cascade cases + 13 capability queries; %u failures\n",failures?"FAIL":"PASS",checks,failures);return failures?1:0;
}
