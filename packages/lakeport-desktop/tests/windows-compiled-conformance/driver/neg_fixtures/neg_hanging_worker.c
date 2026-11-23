/* Negative fixture: clean TLS DLL whose lp_init hangs (sleeps 30s) to exercise bounded WaitForMultipleObjects timeout. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

static int32_t hanging_init(uint32_t h) {
    (void)h;
    Sleep(30000);
    return 0;
}

LPW_NEG_DEFINE_EXPORT(hanging_init)
