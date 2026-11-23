/* Negative fixture: candidate DLL importing an unknown/unapproved runtime DLL. */
#include "neg_stub.h"

__declspec(dllimport) int neg_unapproved_rt_ping(void);

static int32_t neg_init(uint32_t h) {
    (void)h;
    return (neg_unapproved_rt_ping() == 77) ? 0 : -1;
}

LPW_NEG_DEFINE_EXPORT(neg_init)
