#include "lpcss_native.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static unsigned invalid,unsupported,approx,substitution;
static void observe(const LpCssDiagnostic*d,void*ctx){
 (void)ctx;
 if(d->code==LP_CSS_DIAG_INVALID_LITERAL){assert(d->phase==LP_CSS_PHASE_ADMISSION);invalid++;}
 if(d->code==LP_CSS_DIAG_UNSUPPORTED_LOWERING)unsupported++;
 if(d->code==LP_CSS_DIAG_APPROXIMATION)approx++;
 if(d->code==LP_CSS_DIAG_SUBSTITUTION_UNRESOLVED)substitution++;
}
static LpComputedStyle compute(const char *value){
 invalid=unsupported=approx=substitution=0;
 LpCssCompound compound={.tag_match=LP_TAG_MATCH_ANY};
 LpCssDecl declarations[]={{"display","flex",false,0},{"--d","garbage",false,1},{"display",value,false,2}};
 LpCssRule rule={.chain=&compound,.chain_len=1,.decls=declarations,.decl_count=3};
 LpCssStylesheet sheet={.rules=&rule,.rule_count=1};LpStyleQueryNode node={.tag_kind=LP_TAG_KIND_DIV};
 LpComputedStyle out={0};LpCssDiagnosticOptions options={.sink=observe};
 assert(lpcss_cascade_compute_checked(&sheet,&node,NULL,lp_viewport_make(800,600,1,1,false),&out,&options)==LP_CSS_COMPUTE_OK);
 return out;
}
int main(void){
 const char *bad[]={"garbage","block block","inline inline","flow flow","flex grid","none none","inline grid garbage","flex list-item"};
 unsigned checks=0;
 for(unsigned i=0;i<sizeof(bad)/sizeof(*bad);i++){
  LpComputedStyle out=compute(bad[i]);assert(out.display==LP_DISP_FLEX&&invalid==1&&!unsupported);checks++;lp_computed_style_free(&out);
 }
 const char *unmodeled[]={"inline math","block flow-root list-item"};
 for(unsigned i=0;i<sizeof(unmodeled)/sizeof(*unmodeled);i++){
  LpComputedStyle out=compute(unmodeled[i]);assert(!invalid&&unsupported==1);checks++;lp_computed_style_free(&out);
 }
 const char *rubies[]={"ruby","inline ruby","ruby inline","block ruby","ruby block","ruby-base","ruby-text","ruby-base-container","ruby-text-container"};
 const LpDisplay rmodes[]={LP_DISP_RUBY,LP_DISP_RUBY,LP_DISP_RUBY,LP_DISP_BLOCK_RUBY,LP_DISP_BLOCK_RUBY,LP_DISP_RUBY_BASE,LP_DISP_RUBY_TEXT,LP_DISP_RUBY_BASE_CONTAINER,LP_DISP_RUBY_TEXT_CONTAINER};
 for(unsigned i=0;i<sizeof(rubies)/sizeof(*rubies);i++){
  LpComputedStyle out=compute(rubies[i]);assert(out.display==rmodes[i]&&!invalid&&!unsupported&&!approx&&!substitution);
  assert(lpcss_supports_declaration("display",rubies[i])==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 }
 LpComputedStyle out=compute("-webkit-box");assert(out.display==LP_DISP_BLOCK&&out.webkit_box&&!invalid&&!unsupported&&!approx&&!substitution);assert(lpcss_supports_declaration("display","-webkit-box")==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 out=compute("-webkit-inline-box");assert(out.display==LP_DISP_INLINE_BLOCK&&out.webkit_box&&!invalid&&!unsupported&&!approx&&!substitution);assert(lpcss_supports_declaration("display","-webkit-inline-box")==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 out=compute("var(--d)");assert(!invalid&&substitution&&out.display==LP_DISP_INLINE);checks++;lp_computed_style_free(&out);
 out=compute("flow-root");assert(out.display==LP_DISP_FLOW_ROOT&&!invalid&&!unsupported&&!approx&&!substitution);checks++;lp_computed_style_free(&out);
 out=compute("list-item");assert(out.display==LP_DISP_LIST_ITEM&&!invalid&&!unsupported&&!approx&&!substitution);assert(lpcss_supports_declaration("display","list-item")==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 const char *tables[]={"table","block table","table block","inline-table","inline table","table-row-group","table-header-group","table-footer-group","table-row","table-column-group","table-column","table-cell","table-caption"};
 const LpDisplay tmodes[]={LP_DISP_TABLE,LP_DISP_TABLE,LP_DISP_TABLE,LP_DISP_INLINE_TABLE,LP_DISP_INLINE_TABLE,LP_DISP_TABLE_ROW_GROUP,LP_DISP_TABLE_HEADER_GROUP,LP_DISP_TABLE_FOOTER_GROUP,LP_DISP_TABLE_ROW,LP_DISP_TABLE_COLUMN_GROUP,LP_DISP_TABLE_COLUMN,LP_DISP_TABLE_CELL,LP_DISP_TABLE_CAPTION};
 for(unsigned i=0;i<sizeof(tables)/sizeof(*tables);i++){
  out=compute(tables[i]);assert(out.display==tmodes[i]&&!invalid&&!unsupported&&!approx&&!substitution);
  assert(lpcss_supports_declaration("display",tables[i])==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 }
 out=compute("grid");assert(out.display==LP_DISP_GRID&&!invalid&&!unsupported&&!approx&&!substitution);checks++;lp_computed_style_free(&out);
 const char *blocks[]={"block flow","flow block","block flex","flex block","block grid","grid block","block/**/grid","flow"};
 const LpDisplay modes[]={LP_DISP_BLOCK,LP_DISP_BLOCK,LP_DISP_FLEX,LP_DISP_FLEX,LP_DISP_GRID,LP_DISP_GRID,LP_DISP_GRID,LP_DISP_BLOCK};
 for(unsigned i=0;i<8;i++){
  out=compute(blocks[i]);assert(out.display==modes[i]&&!invalid&&!unsupported&&!approx&&!substitution);
  assert(lpcss_supports_declaration("display",blocks[i])==LP_SUPPORTS_TRUE);checks++;lp_computed_style_free(&out);
 }
 const char *flow_root_pairs[]={"block flow-root","flow-root block"};
 for(unsigned i=0;i<2;i++){
  out=compute(flow_root_pairs[i]);assert(out.display==LP_DISP_FLOW_ROOT&&!invalid&&!unsupported&&!approx&&!substitution);
  assert(lpcss_supports_declaration("display",flow_root_pairs[i])==LP_SUPPORTS_UNKNOWN);checks++;lp_computed_style_free(&out);
 }
 const char *partial_pairs[]={"inline flow","flow inline","inline flow-root","flow-root inline","inline flex","flex inline","inline grid","grid inline","INLINE\tFLEX","inline /*x*/ flow-root"};
 for(unsigned i=0;i<10;i++){
  out=compute(partial_pairs[i]);assert(!invalid&&!unsupported&&approx==1);
  assert(lpcss_supports_declaration("display",partial_pairs[i])==LP_SUPPORTS_UNKNOWN);checks++;lp_computed_style_free(&out);
 }
 printf("PASS %u live-ABI display admission/diagnostic cases\n",checks);
}
