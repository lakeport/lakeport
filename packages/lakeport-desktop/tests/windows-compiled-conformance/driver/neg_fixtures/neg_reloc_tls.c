/* Negative fixture: base relocation inside .tls raw template (pointer initializer). */
#include "neg_stub.h"

static int g_reloc_target = 0x1234;
__declspec(thread) void *g_neg_reloc_tls_ptr = &g_reloc_target;

static int32_t neg_init(uint32_t h) {
    (void)h;
    return (g_neg_reloc_tls_ptr == &g_reloc_target) ? 0 : -1;
}

LPW_NEG_DEFINE_EXPORT(neg_init)
