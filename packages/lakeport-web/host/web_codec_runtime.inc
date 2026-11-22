/* Included in lakeport_runtime.c: registry ownership is deliberately private. */
typedef struct { const void *p; uint32_t kind, arena; } CodecNode;
typedef struct CodecOwner { uint32_t kind; union { LpRawFrame raw; LpDataPayload data; } v; struct CodecOwner *next; } CodecOwner;
struct RuntimeCodec {
 LpWebValues *values; CodecNode *nodes; uint32_t count, base;
 CodecOwner *owners; LpRawFrame frame; LpByteBuf output; uint32_t nonce;
};
static void codec_clear(struct RuntimeCodec *c) {
 if(!c)return;
 lp_web_values_free(c->values);c->values=NULL;
 while(c->owners){CodecOwner *o=c->owners;c->owners=o->next;if(o->kind==3)lp_raw_frame_free(&o->v.raw);else lp_data_payload_free(&o->v.data);free(o);}
 for(size_t i=0;i<c->frame.record_count;i++){free(c->frame.records[i].numbers);for(size_t j=0;j<c->frame.records[i].text_count;j++)free(c->frame.records[i].texts[j].str);free(c->frame.records[i].texts);}
 free(c->frame.records);memset(&c->frame,0,sizeof(c->frame));
 free(c->nodes);c->nodes=NULL;c->base+=c->count;c->count=0;lp_buf_free(&c->output);
}
static void codec_destroy(struct RuntimeCodec *c){codec_clear(c);free(c);}
static struct RuntimeCodec *codec_instance(uint32_t h) {
 Instance *s=lookup(h);if(!s)return NULL;
 if(s->busy){lp_reentered(s);return NULL;}
 if(s->lifecycle!=LP_UNINIT&&s->lifecycle!=LP_READY)return NULL;
 if(!s->codec)s->codec=calloc(1,sizeof(*s->codec));
 return s->codec;
}
static const uint8_t *codec_input(uint32_t h,uint32_t off,uint32_t len){Instance *s=lookup(h);if(!s||off>s->input_cap||len>s->input_cap-off)return NULL;return s->input_buf?s->input_buf+off:(len?NULL:(const uint8_t *)"");}
static CodecNode *codec_node(struct RuntimeCodec *c,uint32_t id,uint32_t kind){if(!c||id<=c->base||id-c->base>c->count)return NULL;CodecNode *n=&c->nodes[id-c->base-1];return !kind||n->kind==kind?n:NULL;}
static uint32_t codec_add(struct RuntimeCodec *c,const void *p,uint32_t kind,uint32_t arena){if(!p||c->count==UINT32_MAX-c->base)return 0;CodecNode *n=realloc(c->nodes,((size_t)c->count+1)*sizeof(*n));if(!n)return 0;c->nodes=n;n[c->count++]=(CodecNode){p,kind,arena};return c->base+c->count;}
static uint32_t codec_child(struct RuntimeCodec *c,const void *p,uint32_t kind){if(!p)return 0;for(uint32_t i=0;i<c->count;i++)if(c->nodes[i].p==p&&c->nodes[i].kind==kind)return c->base+i+1;return codec_add(c,p,kind,0);}
static uint32_t codec_arena(struct RuntimeCodec *c,uint32_t id,uint32_t kind){CodecNode *n=codec_node(c,id,kind);return n?n->arena:0;}
static int codec_values(struct RuntimeCodec *c){if(!c)return 0;if(!c->values)c->values=lp_web_values_new();return c->values!=NULL;}
static uint32_t codec_publish(struct RuntimeCodec *c,LpByteBuf *b){if(!c||c->nonce==UINT32_MAX){lp_buf_free(b);return 0;}lp_buf_free(&c->output);c->output=*b;memset(b,0,sizeof(*b));return ++c->nonce;}
LP_EXPORT uint32_t lp_codec_reset(uint32_t h){struct RuntimeCodec *c=codec_instance(h);if(!c||c->nonce==UINT32_MAX)return 0;codec_clear(c);return ++c->nonce;}
LP_EXPORT uint32_t lp_codec_code(uint32_t h,uint32_t tag,uint32_t a,uint32_t b,uint32_t off,uint32_t len){struct RuntimeCodec *c=codec_instance(h);const uint8_t *p=codec_input(h,off,len);if(!codec_values(c)||!p||(a&&!codec_arena(c,a,1))||(b&&!codec_arena(c,b,1)))return 0;uint32_t id=lp_web_values_code(c->values,tag,codec_arena(c,a,1),codec_arena(c,b,1),p,len);return codec_add(c,lp_web_values_get_code(c->values,id),1,id);}
LP_EXPORT uint32_t lp_codec_term(uint32_t h,uint32_t tag,uint32_t a,uint32_t b,uint32_t off,uint32_t len,uint32_t off2,uint32_t len2){struct RuntimeCodec *c=codec_instance(h);const uint8_t *p=codec_input(h,off,len),*q=codec_input(h,off2,len2);if(!codec_values(c)||!p||!q||(a&&!codec_arena(c,a,2))||(b&&!codec_arena(c,b,2)))return 0;uint32_t id=lp_web_values_term(c->values,tag,codec_arena(c,a,2),codec_arena(c,b,2),0,p,len,q,len2);return codec_add(c,lp_web_values_get_term(c->values,id),2,id);}
LP_EXPORT uint32_t lp_codec_handle(uint32_t h,uint32_t code,uint32_t off,uint32_t len){struct RuntimeCodec *c=codec_instance(h);const uint8_t *p=codec_input(h,off,len);if(!codec_values(c)||!p||len!=102||!codec_arena(c,code,1))return 0;const uint8_t *ps[6];size_t ns[6];for(unsigned i=0;i<6;i++){ps[i]=p+16*i;ns[i]=p[96+i];if(ns[i]>16)return 0;for(size_t j=ns[i];j<16;j++)if(ps[i][j])return 0;}uint32_t id=lp_web_values_handle(c->values,codec_arena(c,code,1),ps,ns);return codec_add(c,lp_web_values_get_term(c->values,id),2,id);}
LP_EXPORT uint32_t lp_codec_data(uint32_t h,uint32_t code,uint32_t term,uint32_t off,uint32_t len){struct RuntimeCodec *c=codec_instance(h);const uint8_t *p=codec_input(h,off,len);CodecNode *a=codec_node(c,code,1),*b=codec_node(c,term,2);if(!c||!p||!a||!b||len>16||(len&&!p[len-1]))return 0;LpDataPayload v={0};v.code=(LpDataCode *)a->p;v.term=(LpDataTerm *)b->p;v.module_epoch_len=(uint8_t)len;memcpy(v.module_epoch_le,p,len);LpByteBuf out={0};if(!lp_data_encode(&v,&out,NULL,0))return 0;return codec_publish(c,&out);}
LP_EXPORT uint32_t lp_codec_frame(uint32_t h,uint32_t schema){struct RuntimeCodec *c=codec_instance(h);if(!c||c->frame.record_count)return 0;c->frame.schema_version=schema;return 1;}
LP_EXPORT uint32_t lp_codec_record(uint32_t h,uint32_t tag,uint32_t payload){struct RuntimeCodec *c=codec_instance(h);CodecNode *n=codec_node(c,payload,2);if(!c||(payload&&!n)||c->frame.record_count>=LP_RAW_MAX_BYTES/16)return 0;size_t k=c->frame.record_count;LpRawRecord *r=realloc(c->frame.records,(k+1)*sizeof(*r));if(!r)return 0;c->frame.records=r;r[k]=(LpRawRecord){.tag=tag,.payload=n?(LpDataTerm *)n->p:NULL};c->frame.record_count++;return 1;}
static LpRawRecord *codec_last(struct RuntimeCodec *c){return c&&c->frame.record_count?&c->frame.records[c->frame.record_count-1]:NULL;}
LP_EXPORT uint32_t lp_codec_number(uint32_t h,uint32_t value){LpRawRecord *r=codec_last(codec_instance(h));if(!r||r->num_count>=LP_RAW_MAX_BYTES/4)return 0;uint32_t *p=realloc(r->numbers,(r->num_count+1)*sizeof(*p));if(!p)return 0;r->numbers=p;p[r->num_count++]=value;return 1;}
LP_EXPORT uint32_t lp_codec_text(uint32_t h,uint32_t off,uint32_t len){LpRawRecord *r=codec_last(codec_instance(h));const uint8_t *p=codec_input(h,off,len);if(!r||!p||!lp_utf8_valid(p,len)||r->text_count>=LP_RAW_MAX_BYTES/4)return 0;char *s=malloc((size_t)len+1);if(!s)return 0;memcpy(s,p,len);s[len]=0;LpSpanStr *t=realloc(r->texts,(r->text_count+1)*sizeof(*t));if(!t){free(s);return 0;}r->texts=t;t[r->text_count++]=(LpSpanStr){s,len};return 1;}
LP_EXPORT uint32_t lp_codec_raw(uint32_t h){struct RuntimeCodec *c=codec_instance(h);if(!c)return 0;LpByteBuf out={0};if(!lp_raw_encode(c->frame.schema_version,c->frame.records,c->frame.record_count,&out)){lp_buf_free(&out);return 0;}return codec_publish(c,&out);}
LP_EXPORT uint32_t lp_codec_decode(uint32_t h,uint32_t kind,uint32_t len){struct RuntimeCodec *c=codec_instance(h);const uint8_t *p=codec_input(h,0,len);if(!c||!p||kind>1)return 0;CodecOwner *o=calloc(1,sizeof(*o));if(!o)return 0;o->kind=kind?5:3;bool ok=kind?lp_web_codec_decode_data(p,len,&o->v.data,NULL,0):lp_web_codec_decode_raw(p,len,&o->v.raw,NULL,0);if(!ok){free(o);return 0;}uint32_t id=codec_add(c,kind?(void *)&o->v.data:(void *)&o->v.raw,o->kind,0);if(!id){if(kind)lp_data_payload_free(&o->v.data);else lp_raw_frame_free(&o->v.raw);free(o);return 0;}o->next=c->owners;c->owners=o;return id;}
LP_EXPORT uint32_t lp_codec_get(uint32_t h,uint32_t id,uint32_t field,uint32_t index){struct RuntimeCodec *c=codec_instance(h);CodecNode *n=codec_node(c,id,0);if(!n)return 0;uint32_t kind=n->kind;const void *p=n->p;if(!field)return kind;
 if(kind==1){const LpDataCode *v=p;if(field==1)return v->tag;if(field==2)return codec_child(c,v->a,1);if(field==3)return codec_child(c,v->b,1);}
 if(kind==2){const LpDataTerm *v=p;if(field==1)return v->tag;if(field==2)return codec_child(c,v->a,2);if(field==3)return codec_child(c,v->b,2);if(field==4)return codec_child(c,v->h_code,1);}
 if(kind==3){const LpRawFrame *v=p;if(field==1)return v->schema_version;if(field==6)return (uint32_t)v->record_count;if(field==2&&index<v->record_count)return codec_child(c,&v->records[index],4);}
 if(kind==4){const LpRawRecord *v=p;if(field==1)return v->tag;if(field==4)return codec_child(c,v->payload,2);if(field==5&&index<v->num_count)return v->numbers[index];if(field==6)return (uint32_t)v->num_count;if(field==7)return (uint32_t)v->text_count;}
 if(kind==5){const LpDataPayload *v=p;if(field==2)return codec_child(c,v->code,1);if(field==3)return codec_child(c,v->term,2);}return 0;}
LP_EXPORT uint32_t lp_codec_span(uint32_t h,uint32_t id,uint32_t field,uint32_t index){struct RuntimeCodec *c=codec_instance(h);CodecNode *n=codec_node(c,id,0);if(!n)return 0;const uint8_t *p=NULL;size_t len=0;bool valid=false;
 if(n->kind==1&&field==0){const LpDataCode *v=n->p;p=v->named_bytes?v->named_bytes:v->named_le;len=v->named_bytes?v->named_bytes_len:v->named_len;valid=true;}
 if(n->kind==2){const LpDataTerm *v=n->p;if(field==0){p=v->nat_le;len=v->nat_len;valid=true;}if(field==1){p=v->nat2_le;len=v->nat2_len;valid=true;}if(field==2){p=v->blob;len=v->blob_len;valid=true;}if(field==3&&index<6&&v->tag==LP_TERM_HANDLE){p=v->h_nats[index];len=v->h_lens[index];valid=true;}}
 if(n->kind==4&&field==0){const LpRawRecord *v=n->p;if(index<v->text_count){p=(const uint8_t *)v->texts[index].str;len=v->texts[index].len;valid=true;}}
 if(n->kind==5&&field==0){const LpDataPayload *v=n->p;p=v->module_epoch_le;len=v->module_epoch_len;valid=true;}
 if(!valid)return 0;
 LpByteBuf b={0};if(!lp_buf_push_bytes(&b,p,len)){lp_buf_free(&b);return 0;}return codec_publish(c,&b);}
LP_EXPORT uintptr_t lp_codec_ptr(uint32_t h,uint32_t nonce){struct RuntimeCodec *c=codec_instance(h);return c&&nonce&&nonce==c->nonce?(uintptr_t)c->output.data:0;}
LP_EXPORT uint32_t lp_codec_len(uint32_t h,uint32_t nonce){struct RuntimeCodec *c=codec_instance(h);return c&&nonce&&nonce==c->nonce?(uint32_t)c->output.len:0;}
