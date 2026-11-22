/* Admission edge: counted LPST UTF-8 must never become a truncated selector value. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <string.h>
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void span(LpByteBuf *b,const char *s,size_t n){lp_buf_push_u16(b,(uint16_t)n);lp_buf_push_bytes(b,(const uint8_t *)s,n);}
static void op(LpByteBuf *b,uint32_t id,const char *value,size_t len){lp_buf_push_u8(b,LP_LPST_OP_UPSERT);lp_buf_push_u32(b,id);lp_buf_push_u8(b,LP_TAG_KIND_DIV);lp_buf_push_u8(b,0);lp_buf_push_u16(b,0);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);span(b,"",0);span(b,"",0);lp_buf_push_u16(b,0);lp_buf_push_u16(b,1);span(b,"edge",4);span(b,value,len);}
int main(void){LpByteBuf bytes;lp_buf_init(&bytes);lp_buf_push_u32(&bytes,2);op(&bytes,1,"safe",4);const char value[]={'f','o','o',0,'b','a','r'};op(&bytes,2,value,sizeof(value));LpLpstPatch patch;char error[128];bool ok=lp_lpst_decode_patch(bytes.data,bytes.len,&patch,error,sizeof(error));
 CHECK(!ok,"LPST containing embedded NUL refused before char-only data-attribute length is lost");
 if(ok){LpCssAttrMatch attr={"edge",1,"foo",0,0};LpCssCompound compound={0};compound.tag_match=LP_TAG_MATCH_ANY;compound.attrs=&attr;compound.attr_count=1;LpCssRule rule={0};rule.chain=&compound;rule.chain_len=1;LpStyleQueryNode query={0};query.tag_kind=LP_TAG_KIND_DIV;query.record=&patch.ops[1].style;printf("# UNSUPPORTED baseline: decoded foo-NUL-bar erroneously equals foo=%d; no NUL conformance claim\n",lpcss_selector_evaluate(&rule,&query)==LP_SELECTOR_TRUE);lp_lpst_patch_free(&patch);}
 else CHECK(patch.count==0&&patch.ops==NULL,"rejected multi-op LPST patch fully rolls back rather than exposing prefix mutations");
 const char css[]="div{color:red;}\0div{color:blue;}";LpCssStylesheet sheet={0};CHECK(!lpcss_supplement_from_css(&sheet,css,sizeof(css)-1)&&sheet.rule_count==0,"raw embedded NUL CSS explicitly refused without prefix-rule success");lpcss_stylesheet_free(&sheet);lp_buf_free(&bytes);printf("1..%d\n",checks);return failures?1:0;}
