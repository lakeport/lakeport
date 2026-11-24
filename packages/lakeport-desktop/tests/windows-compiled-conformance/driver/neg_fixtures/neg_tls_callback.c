/* Negative fixture: explicit PE .CRT$XLB TLS callback table entry. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

static volatile LONG g_cb_hits = 0;

static void NTAPI neg_tls_cb(PVOID dll, DWORD reason, PVOID reserved) {
    (void)dll;
    (void)reason;
    (void)reserved;
    InterlockedIncrement(&g_cb_hits);
}

#pragma comment(linker, "/INCLUDE:_tls_used")
#pragma comment(linker, "/INCLUDE:p_neg_tls_cb")
#pragma const_seg(".CRT$XLB")
EXTERN_C const PIMAGE_TLS_CALLBACK p_neg_tls_cb = neg_tls_cb;
#pragma const_seg()

static int32_t neg_init(uint32_t h) {
    (void)h;
    return (g_cb_hits >= 0) ? 0 : -1;
}

LPW_NEG_DEFINE_EXPORT(neg_init)
