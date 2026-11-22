#include "web_host.h"
#include <stdlib.h>
#include <stdio.h>
struct LpWebHost {
 LpViewMirror mirror;
 LpReplyMessage reply;
 LpSnapshot snapshot;
 LpRejectX reject;
 bool accepted, refused;
};
LpWebHost *lp_web_host_new(void) { return calloc(1,sizeof(LpWebHost)); }
void lp_web_host_free(LpWebHost *c) {
 if(!c) return;
 lp_mirror_free(&c->mirror); lp_reply2_free(&c->reply);
 lp_snapshot_free(&c->snapshot); free(c);
}
static bool bad(char *err,size_t cap,const char *s) {
 if(err && cap) snprintf(err,cap,"%s",s);
 return false;
}
bool lp_web_host_accept(LpWebHost *c,const uint8_t *pub,size_t pn,
 const uint8_t *held,size_t hn,bool refused,LpEpoch ep,uint32_t seq,char *err,size_t cap) {
 if(!c || !pub || !pn || (hn&&!held)) return bad(err,cap,"Web.invalidPacket");
 if(refused) {
  LpRejectX r={0};
  if(hn || !lp_rejectx_decode(pub,pn,&r,err,cap)) return false;
  c->reject=r; c->refused=true; return true;
 }
 LpReplyMessage r={0}; LpSnapshot s={0};
 if(!lp_reply2_decode(pub,pn,&r,err,cap)) return false;
 if(!lp_snapshot_decode(held,hn,&s,err,cap)) { lp_reply2_free(&r); return false; }
 if(!lp_reply_validate_binding(&r,hn?&s:NULL,ep,seq,err,cap)) goto fail;
 if(c->accepted && (!lp_epoch_eq(c->reply.header.epoch,ep) || c->reply.header.next_transport_seq!=seq)) {
  bad(err,cap,"Web.packetSequence"); goto fail;
 }
 if(!lp_mirror_install_reply(&c->mirror,&r,r.header.outcome==LP_OUTCOME_REMOUNTING,err,cap)) goto fail;
 lp_reply2_free(&c->reply); lp_snapshot_free(&c->snapshot);
 c->reply=r; c->snapshot=s; c->accepted=true; c->refused=false; return true;
fail:
 lp_reply2_free(&r); lp_snapshot_free(&s); return false;
}
const LpViewMirror *lp_web_host_mirror(const LpWebHost *c) { return c?&c->mirror:NULL; }
const LpReplyMessage *lp_web_host_reply(const LpWebHost *c) { return c&&c->accepted?&c->reply:NULL; }
const LpSnapshot *lp_web_host_snapshot(const LpWebHost *c) { return c&&c->accepted?&c->snapshot:NULL; }
const LpRejectX *lp_web_host_reject(const LpWebHost *c) { return c&&c->refused?&c->reject:NULL; }

bool lp_web_host_observe_input(LpWebHost *h,uint32_t id,uint32_t gen,const uint8_t *b,size_t n,char *e,size_t c) {
 return h && h->accepted && lp_mirror_observe_input(&h->mirror,id,gen,b,n,e,c);
}
