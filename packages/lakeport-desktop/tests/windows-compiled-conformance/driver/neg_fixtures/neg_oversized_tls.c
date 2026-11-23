/* Negative fixture: oversized TLS footprint (8192 bytes > 4096 byte bound). */
#include "neg_stub.h"

__declspec(thread) unsigned char g_neg_oversized_tls[8192];

static int32_t neg_init(uint32_t h) {
    (void)h;
    g_neg_oversized_tls[0] = 1u;
    g_neg_oversized_tls[8191] = 2u;
    return (int32_t)(g_neg_oversized_tls[0] - 1u);
}

LPW_NEG_DEFINE_EXPORT(neg_init)
