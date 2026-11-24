/* Negative fixture: nonzero TLS initial template data. */
#include "neg_stub.h"

__declspec(thread) uint32_t g_neg_nonzero_tls = 0xDEADBEEFu;

static int32_t neg_init(uint32_t h) {
    (void)h;
    return (g_neg_nonzero_tls == 0xDEADBEEFu) ? 0 : -1;
}

LPW_NEG_DEFINE_EXPORT(neg_init)
