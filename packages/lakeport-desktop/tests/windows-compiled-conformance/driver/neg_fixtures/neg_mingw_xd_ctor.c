/* Negative fixture: MinGW-linked DLL importing libInit_shared.dll with the exact
 * MinGW tlssup.o __dyn_tls_init / __dyn_tls_dtor callbacks (cb_count == 2,
 * raw_len == 8 zero bytes, zero_fill == 0, gs58 == 0) PLUS a non-empty .CRT$XDB
 * dynamic TLS initializer entry that __dyn_tls_init executes on DLL_THREAD_ATTACH. */
#include <stddef.h>
#include <stdint.h>
#include "neg_stub.h"

__declspec(dllimport) int __stdcall SetEnvironmentVariableW(const uint16_t *name, const uint16_t *value);
__declspec(dllimport) void lean_initialize_runtime_module(void);

static void neg_mingw_xd_ctor_fn(void) {
    static const uint16_t kName[] = {
        'L','P','W','_','N','E','G','_','M','I','N','G','W','_','X','D','_','C','T','O','R',0
    };
    static const uint16_t kVal[] = {'1', 0};
    SetEnvironmentVariableW(kName, kVal);
}

__attribute__((used, section(".CRT$XDB")))
void (*const p_neg_mingw_xd_ctor)(void) = neg_mingw_xd_ctor_fn;

static int32_t neg_xd_init(uint32_t h) {
    if (h == 0x7FFFFFFFu) lean_initialize_runtime_module();
    return 0;
}

static const LpDevRuntimeApi g_bad_abi_xd_api = {
    0xBAD00002u, (uint32_t)sizeof(LpDevRuntimeApi),
    stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes,
    stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, neg_xd_init,
    stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len,
    stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status,
    stub_min_public_cap
};

__declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &g_bad_abi_xd_api;
}
