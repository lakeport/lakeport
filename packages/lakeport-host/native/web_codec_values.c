#include "web_codec_values.h"
#include <stdlib.h>
#include <string.h>
typedef struct { void *value; uint32_t depth; unsigned kind; bool consumed; } Slot;
struct LpWebValues { Slot *slots; size_t count, capacity; };
LpWebValues *lp_web_values_new(void) { return calloc(1,sizeof(LpWebValues)); }
static Slot *get(const LpWebValues *v,uint32_t id,unsigned kind) {
 if(!v || !id || id>v->count || v->slots[id-1].kind!=kind) return NULL;
 return &v->slots[id-1];
}
const LpDataCode *lp_web_values_get_code(const LpWebValues *v,uint32_t id) {
 Slot *s=get(v,id,1);return s?s->value:NULL;
}
const LpDataTerm *lp_web_values_get_term(const LpWebValues *v,uint32_t id) {
 Slot *s=get(v,id,2);return s?s->value:NULL;
}
/* Every allocation is shallow-owned by exactly one slot. Freeing does not
 * recurse through borrowed edges and remains safe at the maximum depth. */
void lp_web_values_free(LpWebValues *v) {
 if(!v)return;
 for(size_t i=0;i<v->count;i++) {
  if(v->slots[i].kind==1) { LpDataCode *c=v->slots[i].value;free(c->named_bytes);free(c); }
  else { LpDataTerm *t=v->slots[i].value;free(t->nat_le);free(t->nat2_le);free(t->blob);free(t); }
 }
 free(v->slots);free(v);
}
static uint8_t *copy(const uint8_t *p,size_t n) {
 if(!n)return NULL;
 if(!p || n>LP_RAW_MAX_BYTES)return NULL;
 uint8_t *r=malloc(n);if(r)memcpy(r,p,n);return r;
}
static bool mag(const uint8_t *p,size_t n) { return !n || (p && n<=LP_RAW_MAX_BYTES && p[n-1]); }
static uint32_t insert(LpWebValues *v,void *p,unsigned kind,uint32_t depth) {
 if(!v || v->count==UINT32_MAX)return 0;
 if(v->count==v->capacity) {
  size_t cap=v->capacity?v->capacity*2:16;
  if(cap<v->capacity || cap>SIZE_MAX/sizeof(Slot))return 0;
  Slot *s=realloc(v->slots,cap*sizeof(Slot));if(!s)return 0;
  v->slots=s;v->capacity=cap;
 }
 v->slots[v->count++]=(Slot){p,depth,kind,false};return (uint32_t)v->count;
}
static bool child(const LpWebValues *v,uint32_t id,unsigned kind,uint32_t *depth) {
 Slot *s=get(v,id,kind);if(!s || s->consumed || s->depth>=LP_RAW_MAX_DEPTH)return false;
 if(*depth<=s->depth)*depth=s->depth+1;
 return true;
}
static void consume(LpWebValues *v,uint32_t id) { if(id)v->slots[id-1].consumed=true; }
uint32_t lp_web_values_code(LpWebValues *v,uint32_t tag,uint32_t a,uint32_t b,const uint8_t *p,size_t n) {
 uint32_t depth=1;bool unary=tag>=LP_CODE_LIST&&tag<=LP_CODE_HANDLE;
 bool binary=tag==LP_CODE_PROD||tag==LP_CODE_SUM;
 if(tag>LP_CODE_NAMED || (binary&&a==b) ||
    ((unary||binary)?!child(v,a,1,&depth):a!=0) ||
    (binary?!child(v,b,1,&depth):b!=0) ||
    (tag==LP_CODE_NAMED?!mag(p,n):n!=0))return 0;
 LpDataCode *c=calloc(1,sizeof(*c));if(!c)return 0;
 c->tag=(LpCodeTag)tag;c->a=(LpDataCode *)lp_web_values_get_code(v,a);c->b=(LpDataCode *)lp_web_values_get_code(v,b);
 if(n && !(c->named_bytes=copy(p,n))){free(c);return 0;}c->named_bytes_len=n;
 uint32_t id=insert(v,c,1,depth);if(!id){free(c->named_bytes);free(c);return 0;}
 consume(v,a);consume(v,b);return id;
}
uint32_t lp_web_values_term(LpWebValues *v,uint32_t tag,uint32_t a,uint32_t b,uint32_t code,
 const uint8_t *p,size_t n,const uint8_t *q,size_t m) {
 uint32_t depth=1;bool binary=tag==LP_TERM_PAIR||tag==LP_TERM_CONS;
 bool unary=tag==LP_TERM_LEFT||tag==LP_TERM_RIGHT||tag==LP_TERM_SOME||tag==LP_TERM_CTOR;
 bool numeric=tag==LP_TERM_NAT||tag==LP_TERM_INT_NONNEG||tag==LP_TERM_INT_NEG_M1||tag==LP_TERM_CTOR;
 bool blob=tag==LP_TERM_STRING||tag==LP_TERM_BYTES;
 /* Handle's six natural fields require a dedicated length-bearing setter. */
 if(tag>LP_TERM_CTOR || tag==LP_TERM_HANDLE || code || (binary&&a==b) ||
 ((unary||binary)?!child(v,a,2,&depth):a!=0) || (binary?!child(v,b,2,&depth):b!=0) ||
 (numeric?!mag(p,n):(!blob&&n!=0)) || (tag==LP_TERM_CTOR?!mag(q,m):m!=0) ||
 (blob && ((n&&!p)||n>LP_RAW_MAX_BYTES)) || (tag==LP_TERM_STRING&&!lp_utf8_valid(p,n)))return 0;
 LpDataTerm *t=calloc(1,sizeof(*t));if(!t)return 0;
 t->tag=(LpTermTag)tag;t->a=(LpDataTerm *)lp_web_values_get_term(v,a);t->b=(LpDataTerm *)lp_web_values_get_term(v,b);
 if(n) { uint8_t *r=copy(p,n);if(!r){free(t);return 0;}
 if(blob){t->blob=r;t->blob_len=n;}else{t->nat_le=r;t->nat_len=n;} }
 if(m && !(t->nat2_le=copy(q,m))){free(t->nat_le);free(t->blob);free(t);return 0;}t->nat2_len=m;
 uint32_t id=insert(v,t,2,depth);if(!id){free(t->nat_le);free(t->nat2_le);free(t->blob);free(t);return 0;}
 consume(v,a);consume(v,b);return id;
}

uint32_t lp_web_values_handle(LpWebValues *v,uint32_t code,
 const uint8_t *const magnitudes[6],const size_t lengths[6]) {
 uint32_t depth=1;
 if(!magnitudes || !lengths || !child(v,code,1,&depth))return 0;
 for(unsigned i=0;i<6;i++)
  if(lengths[i]>LP_DATA_MAX_NAT_BYTES || !mag(magnitudes[i],lengths[i]))return 0;
 LpDataTerm *t=calloc(1,sizeof(*t));if(!t)return 0;
 t->tag=LP_TERM_HANDLE;t->h_code=(LpDataCode *)lp_web_values_get_code(v,code);
 for(unsigned i=0;i<6;i++) {
  t->h_lens[i]=(uint8_t)lengths[i];
  if(lengths[i])memcpy(t->h_nats[i],magnitudes[i],lengths[i]);
 }
 uint32_t id=insert(v,t,2,depth);if(!id){free(t);return 0;}
 consume(v,code);return id;
}
