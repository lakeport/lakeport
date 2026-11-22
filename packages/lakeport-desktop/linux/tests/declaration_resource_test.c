/* Exercise actual DeclMap growth refusal with copied, source-bound callbacks.
 * Per-insert cleanup is tested; whole-frame transaction rollback is NOT asserted. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
void *__real_realloc(void *,size_t);
static unsigned attempts,fail_on;
static bool tracking;
void *__wrap_realloc(void *p,size_t n){
    if(tracking&&++attempts==fail_on)return NULL;
    return __real_realloc(p,n);
}
typedef struct {unsigned count;LpCssDeclarationRef source;LpCssDiagnosticPhase phase;char property[32];bool raw_matches;} Resource;
static void collect(const LpCssDiagnostic *d,void *context){
    if(d->code!=LP_CSS_DIAG_RESOURCE_FAILURE)return;
    Resource *r=context;r->count++;r->source=d->source;r->phase=d->phase;
    snprintf(r->property,sizeof(r->property),"%s",d->original_property?d->original_property:"");
    r->raw_matches=d->original_value&&d->value&&!strcmp(d->original_value,d->value);
}
static int checks,failed;
#define CHECK(v,n) do{checks++;if(!(v)){failed++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
int main(void){
    LpCssDecl declarations[40];char names[40][16];
    for(unsigned i=0;i<40;i++){snprintf(names[i],sizeof(names[i]),"--p%u",i);declarations[i]=(LpCssDecl){names[i],"0",false,(uint16_t)(700+i)};}
    LpCssCompound compound={.tag_match=255};LpCssRule rule={.rule_index=123,.chain=&compound,.chain_len=1,.decls=declarations,.decl_count=40,.layer_order=65535};
    LpCssStylesheet sheet={.rules=&rule,.rule_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV};LpViewport viewport=lp_viewport_make(800,600,1,1,false);
    Resource ua={0};LpCssDiagnosticOptions options={collect,&ua,"fault-test"};LpComputedStyle style;
    attempts=0;fail_on=1;tracking=true;lpcss_cascade_compute_diagnostics(&sheet,&node,NULL,viewport,&style,&options);tracking=false;
    CHECK(ua.count==1&&ua.phase==LP_CSS_PHASE_ADMISSION,"one resource diagnostic on first map growth refusal");
    CHECK(ua.source.kind==LP_CSS_SOURCE_UA&&ua.source.container_index==UINT32_MAX&&ua.source.declaration_index==UINT32_MAX,"UA allocation refusal has no invented compiler source position");
    CHECK(!strcmp(ua.property,"display")&&ua.raw_matches,"UA callback owns copied identity of refused insertion");lp_computed_style_free(&style);
    Resource author={0};options.context=&author;attempts=0;fail_on=2;tracking=true;
    lpcss_cascade_compute_diagnostics(&sheet,&node,NULL,viewport,&style,&options);tracking=false;
    CHECK(author.count==1&&author.phase==LP_CSS_PHASE_ADMISSION,"author growth refusal is reported once");
    CHECK(author.source.kind==LP_CSS_SOURCE_RULE&&author.source.container_index==0&&author.source.section_index==UINT32_MAX&&author.source.declaration_index==31,"resource reference uses source array positions rather than priority fields");
    CHECK(!strcmp(author.property,"--p31")&&author.raw_matches,"author diagnostic preserves refused property and original value");lp_computed_style_free(&style);
    Resource copied={0};options.context=&copied;attempts=0;fail_on=3;tracking=true;
    lpcss_cascade_compute_diagnostics(&sheet,&node,NULL,viewport,&style,&options);tracking=false;
    CHECK(copied.count==1&&copied.phase==LP_CSS_PHASE_ADMISSION,"internal custom-declaration copy reports its map-growth refusal");
    CHECK(copied.source.kind==LP_CSS_SOURCE_RULE&&copied.source.container_index==0&&copied.source.declaration_index==0&&!strcmp(copied.property,"--p0")&&copied.raw_matches,"internal copy keeps the original author declaration reference");lp_computed_style_free(&style);
    printf("1..%d\n",checks);return failed?1:0;
}
