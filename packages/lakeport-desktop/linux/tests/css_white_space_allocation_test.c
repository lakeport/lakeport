#define _POSIX_C_SOURCE 200809L
#include "lpcss_native.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
void *__real_malloc(size_t);void *__real_calloc(size_t,size_t);void *__real_realloc(void*,size_t);void __real_free(void*);
static bool tracking,injected;static size_t calls,fail_at;static unsigned resource;
static bool refuse(void){if(!tracking)return false;calls++;if(fail_at&&calls==fail_at){injected=true;return true;}return false;}
void *__wrap_malloc(size_t n){return refuse()?NULL:__real_malloc(n);}
void *__wrap_calloc(size_t n,size_t z){return refuse()?NULL:__real_calloc(n,z);}
void *__wrap_realloc(void *p,size_t n){return refuse()?NULL:__real_realloc(p,n);}
void __wrap_free(void *p){__real_free(p);}
static void diag(const LpCssDiagnostic *d,void *p){(void)p;if(d->code==LP_CSS_DIAG_RESOURCE_FAILURE)resource++;}
int main(void){
 LpComputedStyle parent;lp_computed_style_init(&parent);free(parent.font_family);parent.font_family=strdup("owned-parent");parent.white_space=LP_WS_PRE_LINE;parent.white_space_collapse=LP_WSC_PRESERVE_BREAKS;
 parent.custom.entries=calloc(1,sizeof(LpKeyVal));assert(parent.custom.entries);parent.custom.count=1;parent.custom.entries[0]=(LpKeyVal){strdup("--w"),strdup("preserve nowrap")};
 assert(parent.custom.entries[0].key&&parent.custom.entries[0].val);LpComputedStyle parent_before=parent;
 const char *values[]={"var(--w)","preserve nowrap","preserve-breaks nowrap","banana","inherit","unset","initial"};const LpWhiteSpace expected[]={LP_WS_PRE,LP_WS_PRE,LP_WS_NORMAL,LP_WS_PRE_LINE,LP_WS_PRE_LINE,LP_WS_PRE_LINE,LP_WS_NORMAL};
 size_t faults=0;
 for(unsigned c=0;c<7;c++){
  LpCssCompound compound={.tag_match=LP_TAG_MATCH_ANY};LpCssDecl decl={"white-space",values[c],false,0};LpCssRule rule={.chain=&compound,.chain_len=1,.decls=&decl,.decl_count=1};LpCssStylesheet sheet={.rules=&rule,.rule_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV};
  size_t baseline=0;
  for(size_t n=0;n<=baseline+1;n++){
   LpComputedStyle out;lp_computed_style_init(&out);free(out.font_family);out.font_family=strdup("owned-destination");assert(out.font_family);out.white_space=LP_WS_PRE_WRAP;LpComputedStyle before=out;
   LpCssDiagnosticOptions opts={.sink=diag,.target="white-space-allocation"};calls=0;fail_at=n;injected=false;resource=0;tracking=true;
   LpCssComputeStatus status=lpcss_cascade_compute_checked(&sheet,&node,&parent,lp_viewport_make(320,240,1,1,false),&out,&opts);tracking=false;
   assert(!memcmp(&parent,&parent_before,sizeof(parent))&&!strcmp(parent.font_family,"owned-parent")&&!strcmp(parent.custom.entries[0].key,"--w")&&!strcmp(parent.custom.entries[0].val,"preserve nowrap"));
   if(!n){assert(status==LP_CSS_COMPUTE_OK);baseline=calls;assert(baseline<1000);}
   if(injected){assert(status==LP_CSS_COMPUTE_RESOURCE_FAILURE&&resource==1);assert(!memcmp(&out,&before,sizeof(out))&&!strcmp(out.font_family,"owned-destination"));faults++;}
   else{assert(status==LP_CSS_COMPUTE_OK&&!resource&&out.white_space==expected[c]);assert(out.font_family!=parent.font_family);}
   lp_computed_style_free(&out);
  }
  printf("PASS %s %zu allocation positions preserve destination and parent\n",values[c],baseline);
 }
 lp_computed_style_free(&parent);printf("PASS %zu injected allocation failures across seven actual cascade paths\n",faults);return 0;
}
