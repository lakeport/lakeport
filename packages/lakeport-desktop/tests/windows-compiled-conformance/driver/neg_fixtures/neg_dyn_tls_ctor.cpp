/* Negative fixture: C++ dynamic thread_local constructor & destructor. */
#include "neg_stub.h"

struct DynamicTlsObject {
    int value;
    DynamicTlsObject() : value(42) {}
    ~DynamicTlsObject() { value = 0; }
};

thread_local DynamicTlsObject g_neg_dyn_tls;

static int32_t neg_init(uint32_t h) {
    (void)h;
    return (g_neg_dyn_tls.value == 42) ? 0 : -1;
}

extern "C" {
LPW_NEG_DEFINE_EXPORT(neg_init)
}
