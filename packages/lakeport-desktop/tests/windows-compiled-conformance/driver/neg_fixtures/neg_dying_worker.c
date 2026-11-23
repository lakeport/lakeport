/* Negative fixture: clean TLS DLL whose lp_init kills the generation worker thread via ExitThread. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

static int32_t dying_init(uint32_t h) {
    (void)h;
    ExitThread(0xBEEFu);
    return 0;
}

LPW_NEG_DEFINE_EXPORT(dying_init)
