#include "web_codec.h"
#include <stdlib.h>
struct LpWebCodec { LpByteBuf output; uint32_t nonce; };
LpWebCodec *lp_web_codec_new(void) { return calloc(1, sizeof(LpWebCodec)); }
void lp_web_codec_free(LpWebCodec *c) {
 if(c) { lp_buf_free(&c->output); free(c); }
}
static uint32_t publish(LpWebCodec *c, LpByteBuf *b) {
 lp_buf_free(&c->output); c->output=*b; return ++c->nonce;
}
uint32_t lp_web_codec_encode_raw(LpWebCodec *c,const LpRawFrame *f) {
 if(!c || !f || c->nonce==UINT32_MAX) return 0;
 LpByteBuf b={0};
 if(!lp_raw_encode(f->schema_version,f->records,f->record_count,&b)) {
  lp_buf_free(&b); return 0;
 }
 return publish(c,&b);
}
uint32_t lp_web_codec_encode_data(LpWebCodec *c,const LpDataPayload *p,char *e,size_t n) {
 if(!c || !p || c->nonce==UINT32_MAX) return 0;
 LpByteBuf b={0};
 if(!lp_data_encode(p,&b,e,n)) { lp_buf_free(&b); return 0; }
 return publish(c,&b);
}
bool lp_web_codec_output(const LpWebCodec *c,uint32_t nonce,const uint8_t **p,size_t *n) {
 if(p) *p=NULL;
 if(n) *n=0;
 if(!c || !p || !n || !nonce || nonce!=c->nonce) return false;
 *p=c->output.data; *n=c->output.len; return true;
}
bool lp_web_codec_decode_raw(const uint8_t *b,size_t n,LpRawFrame *f,char *e,size_t cap) {
 if(!f || (n&&!b)) return false;
 return lp_raw_decode(b,n,f,e,cap);
}
bool lp_web_codec_decode_data(const uint8_t *b,size_t n,LpDataPayload *p,char *e,size_t cap) {
 if(!p || (n&&!b)) return false;
 return lp_data_decode(b,n,p,e,cap);
}
