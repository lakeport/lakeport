/* Read-only JSON projection. No wire decoding or mirror mutation. */
#include "web_host.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#ifdef LP_WIRE_TEST_HOOKS
static size_t projection_fail, projection_attempts;
void lp_web_projection_fail_allocation(size_t at) { projection_fail=at; projection_attempts=0; }
static void *projection_calloc(size_t n,size_t s) { if(++projection_attempts==projection_fail)return NULL;return calloc(n,s); }
#define calloc projection_calloc
#endif
typedef struct { LpByteBuf b; bool ok; } J;
static void raw(J*j,const char*s){if(j->ok)j->ok=lp_buf_push_bytes(&j->b,(const uint8_t*)s,strlen(s));}
static void num(J*j,size_t n){char b[32];snprintf(b,sizeof b,"%zu",n);raw(j,b);}
static void boolean(J*j,bool b){raw(j,b?"true":"false");}
static void str(J*j,const void*p,size_t n){if(!p){raw(j,"null");return;} const unsigned char*s=p;raw(j,"\"");for(size_t i=0;i<n&&j->ok;i++){unsigned c=s[i];if(c<32||c=='"'||c=='\\'){char b[7];snprintf(b,sizeof b,"\\u%04x",c);raw(j,b);}else j->ok=lp_buf_push_u8(&j->b,c);}raw(j,"\"");}
static void key(J*j,const char*s){str(j,s,strlen(s));raw(j,":");}
static void field(J*j,const char*s,size_t n){key(j,s);num(j,n);raw(j,",");}
static void bytes(J*j,const uint8_t*b,size_t n){raw(j,"[");for(size_t i=0;i<n;i++){if(i)raw(j,",");num(j,b[i]);}raw(j,"]");}
static void ids(J*j,const uint32_t*b,size_t n){raw(j,"[");for(size_t i=0;i<n;i++){if(i)raw(j,",");num(j,b[i]);}raw(j,"]");}
/* Decimal digits little endian; negative integers use -(magnitude+1). */
static void decimal(J*j,const uint8_t*b,size_t n,bool neg){
 if(n>(SIZE_MAX-2)/3){j->ok=false;return;}size_t cap=n*3+2;uint8_t*d=calloc(cap,1);if(!d){j->ok=false;return;}size_t used=1;
 for(size_t i=n;i>0;i--){unsigned carry=b[i-1];for(size_t k=0;k<used;k++){unsigned v=d[k]*256u+carry;d[k]=v%10;carry=v/10;}while(carry){d[used++]=carry%10;carry/=10;}}
 if(neg){size_t k=0;while(k<used&&d[k]==9)d[k++]=0;if(k==used)d[used++]=1;else d[k]++;}
 raw(j,"\"");if(neg)raw(j,"-");while(used&&j->ok)j->ok=lp_buf_push_u8(&j->b,'0'+d[--used]);raw(j,"\"");free(d);
}
static void value(J*j,const LpElementValue*v){
 if(!v){raw(j,"null");return;}switch(v->kind){
 case LP_ELEMENT_NONE:case LP_ELEMENT_UNIT:raw(j,"null");break;
 case LP_ELEMENT_BOOL:boolean(j,v->as.boolean);break;
 case LP_ELEMENT_TAG:num(j,v->as.tag);break;
 case LP_ELEMENT_INTEGER:decimal(j,v->as.span.ptr,v->as.span.len,v->as.span.negative);break;
 case LP_ELEMENT_STRING:str(j,v->as.span.ptr,v->as.span.len);break;
 case LP_ELEMENT_VECTOR:raw(j,"[");for(size_t i=0;i<v->as.vector.count;i++){if(i)raw(j,",");value(j,v->as.vector.items[i]);}raw(j,"]");break;
 default:j->ok=false;
 }}
static void code(J*j,const LpDataCode*c){
 typedef struct{const LpDataCode*c;unsigned stage;} F; F *stack=calloc(4098,sizeof(F));if(!stack){j->ok=false;return;}size_t n=1;stack[0].c=c;
 while(n&&j->ok){F*f=&stack[n-1];if(!f->c){raw(j,"null");n--;continue;}if(f->stage==0){raw(j,"[");num(j,f->c->tag);raw(j,",");if(f->c->tag==LP_CODE_NAMED)decimal(j,f->c->named_bytes?f->c->named_bytes:f->c->named_le,f->c->named_bytes?f->c->named_bytes_len:f->c->named_len,false);else raw(j,"null");raw(j,",");f->stage=1;if(n==4098){j->ok=false;break;}stack[n++]=(F){f->c->a,0};}else if(f->stage==1){raw(j,",");f->stage=2;if(n==4098){j->ok=false;break;}stack[n++]=(F){f->c->b,0};}else{raw(j,"]");n--;}}
 free(stack);
}
static void epoch(J*j,LpEpoch e){raw(j,"{");field(j,"owner",e.owner);field(j,"lifetime",e.lifetime);key(j,"reload");num(j,e.reload);raw(j,"}");}
static void summary(J*j,LpSummary s){if(!s.present){raw(j,"null");return;}raw(j,"{");field(j,"commitId",s.commit_id);key(j,"count");num(j,s.count);raw(j,"}");}
static void header(J*j,const LpReplyHeader*h){
 const char*o[]={"noCommit","committed","presented","remounting","retired"},*r[]={"denied","noHandler","observationOnly"},*p[]={"idle","awaitAck","awaitRemountAck","retired"},*rd[]={"acceptExternal","drainObserver","halted"};
 raw(j,"{");key(j,"outcome");str(j,o[h->outcome],strlen(o[h->outcome]));raw(j,",");key(j,"noCommit");if(h->outcome==0)str(j,r[h->no_commit_reason],strlen(r[h->no_commit_reason]));else raw(j,"null");raw(j,",");key(j,"epoch");epoch(j,h->epoch);raw(j,",");field(j,"generation",h->generation);field(j,"hostDeliveryCommit",h->host_delivery_commit);field(j,"nextTransportSeq",h->next_transport_seq);key(j,"phase");str(j,p[h->phase],strlen(p[h->phase]));raw(j,",");field(j,"releasedThrough",h->released_through);key(j,"held");summary(j,h->held);raw(j,",");key(j,"undispatched");summary(j,h->undispatched);raw(j,",");key(j,"inputConsumed");boolean(j,h->input_consumed);raw(j,",");key(j,"readiness");str(j,rd[h->readiness],strlen(rd[h->readiness]));raw(j,"}");
}
static void metadata(J*j,const LpReplyMessage*r){if(!r->has_metadata){raw(j,"null");return;}const LpReplyMetadata*m=&r->metadata;const LpDiagnostic*d=&m->diagnostic;const LpOldLive*l=&d->old_live;
 raw(j,"{");field(j,"kind",m->kind);field(j,"disposition",m->disposition);field(j,"legacy",m->legacy);key(j,"has_diagnostic");boolean(j,m->has_diagnostic);raw(j,",");key(j,"diagnostic");raw(j,"{");field(j,"category",d->category);field(j,"detail",d->detail);field(j,"step",d->step);field(j,"subject",d->subject);field(j,"tentative_index",d->tentative_index);key(j,"old_live");raw(j,"{");field(j,"graph_epoch",l->graph_epoch);field(j,"module_epoch",l->module_epoch);field(j,"namespace_id",l->namespace_id);field(j,"owner",l->owner);field(j,"index",l->index);field(j,"generation",l->generation);key(j,"output_code");code(j,l->output_code);raw(j,"}}}");
}
static void packet(J*j,const LpWebHost*c){const LpRejectX*x=lp_web_host_reject(c);if(x){raw(j,"{\"status\":\"refused\",\"rejectDTO\":[");num(j,x->kind);raw(j,",");num(j,x->code);raw(j,",");num(j,x->need_public);raw(j,",");num(j,x->need_held);raw(j,"]}");return;}
 const LpReplyMessage*r=lp_web_host_reply(c);if(!r){j->ok=false;return;}raw(j,"{\"status\":\"installed\",\"header\":");header(j,&r->header);raw(j,",\"ops\":[");
 for(size_t i=0;i<r->op_count;i++){const LpReplyOp*o=&r->ops[i];const char*name=lp_op_kind_name(o->kind);if(!name){j->ok=false;return;}if(i)raw(j,",");raw(j,"{");key(j,"type");str(j,name,strlen(name));raw(j,",");field(j,"id",o->id);key(j,"enabled");boolean(j,o->enabled);raw(j,",");key(j,"parent");if(o->has_parent)num(j,o->parent);else raw(j,"null");raw(j,",");field(j,"index",o->index);key(j,"label");str(j,o->label,o->label_len);raw(j,",");key(j,"value");str(j,o->value,o->value_len);raw(j,",");key(j,"error");str(j,o->error,o->error_len);raw(j,",");key(j,"props");value(j,o->element);raw(j,",");key(j,"valueWrite");value(j,o->value_write);raw(j,"}");}
 raw(j,"],\"presented\":[");for(size_t i=0;i<r->presented_count;i++){const LpPresented*p=&r->presented[i];if(i)raw(j,",");raw(j,"{");field(j,"commitId",p->commit_id);field(j,"index",p->index);key(j,"bytes");bytes(j,p->bytes,p->len);raw(j,"}");}raw(j,"],\"metadataDTO\":");metadata(j,r);raw(j,",\"appInfoDTO\":");if(r->has_app_info){raw(j,"[");num(j,r->app_info.mode);raw(j,",");bytes(j,r->app_info.descriptor,r->app_info.descriptor_len);raw(j,"]");}else raw(j,"null");
 raw(j,",\"snapshot\":");const LpSnapshot*s=lp_web_host_snapshot(c);if(!r->header.held.present)raw(j,"null");else{raw(j,"{\"binding\":{\"hostEpoch\":");epoch(j,s->host_epoch);raw(j,",");field(j,"requestSeq",s->request_seq);field(j,"generation",s->generation);field(j,"presentationCommit",s->presentation_commit);field(j,"appCommit",s->app_commit);field(j,"count",s->count);key(j,"imageBytes");num(j,s->image_bytes);raw(j,"},\"images\":[");for(size_t i=0;i<s->image_count;i++){if(i)raw(j,",");bytes(j,s->images[i].bytes,s->images[i].len);}raw(j,"]}");}raw(j,"}");
}
static void node(J*j,const LpMirrorNode*n){if(!n){raw(j,"null");return;}if(!n->element && n->kind!=LP_NODE_TEXT){j->ok=false;return;}const char*t=n->element?"element":"text";raw(j,"{");field(j,"id",n->id);key(j,"type");str(j,t,strlen(t));raw(j,",");key(j,"parent");if(n->has_parent)num(j,n->parent_id);else raw(j,"null");raw(j,",\"children\":");ids(j,n->children,n->child_count);raw(j,",\"enabled\":");boolean(j,n->enabled);raw(j,",\"label\":");str(j,n->label,n->label_len);raw(j,",\"value\":");str(j,n->value,n->value_len);raw(j,",\"error\":");str(j,n->error,n->error_len);raw(j,",\"props\":");value(j,n->element);raw(j,"}");}
bool lp_web_host_project(const LpWebHost*c,uint32_t kind,uint32_t arg,LpByteBuf*out){
 J j={.ok=true};lp_buf_free(out);const LpViewMirror*m=lp_web_host_mirror(c);if(!m)return false;
 switch(kind){case 0:packet(&j,c);break;case 1:node(&j,lp_mirror_get(m,arg));break;case 2:ids(&j,m->root_ids,m->root_count);break;case 3:raw(&j,"[");{bool first=true;for(size_t i=0;i<m->bucket_cap;i++)if(m->buckets[i]){if(!first)raw(&j,",");first=false;num(&j,m->buckets[i]->id);}}raw(&j,"]");break;
 case 4: ids(&j,m->router_ids,m->router_count);break;
 default:j.ok=false;
 }if(!j.ok||j.b.len>UINT32_MAX){lp_buf_free(&j.b);return false;}*out=j.b;return true;
}
