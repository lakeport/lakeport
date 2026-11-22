#ifndef LAKEPORT_WEB_HOST_H
#define LAKEPORT_WEB_HOST_H
#include "../../lakeport-desktop/linux/lp2_wire_native.h"
/* Private C interface. Never export these context pointers to JavaScript. */
typedef struct LpWebHost LpWebHost;
LpWebHost *lp_web_host_new(void);
void lp_web_host_free(LpWebHost *);
/* Atomic publication: failure leaves the accepted state and all borrowed views intact.
 * expected epoch/sequence come from the runtime's installed request, not JS. */
bool lp_web_host_accept(LpWebHost *, const uint8_t *, size_t,
                        const uint8_t *, size_t, bool refused,
                        LpEpoch expected, uint32_t request_seq, char *, size_t);
const LpViewMirror *lp_web_host_mirror(const LpWebHost *);
const LpReplyMessage *lp_web_host_reply(const LpWebHost *);
const LpSnapshot *lp_web_host_snapshot(const LpWebHost *);
const LpRejectX *lp_web_host_reject(const LpWebHost *);
bool lp_web_host_project(const LpWebHost *, uint32_t kind, uint32_t arg, LpByteBuf *);
bool lp_web_host_observe_input(LpWebHost *, uint32_t, uint32_t, const uint8_t *, size_t, char *, size_t);
#endif
