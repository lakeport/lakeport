/* Negative fixture: zero-TLS candidate importing lean_initialize_runtime_module
 * from libInit_shared.dll. Calls the imported symbol in DllMain(DLL_PROCESS_ATTACH)
 * and returns bad module_abi so before-fix reproduction safely demonstrates binding
 * to an already-loaded wrong libInit_shared.dll without activating a generation. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

__declspec(dllimport) void lean_initialize_runtime_module(void);

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
    (void)hinst;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        lean_initialize_runtime_module();
    }
    return TRUE;
}

static const LpDevRuntimeApi g_bad_abi_rt_api = {
    0xBAD00003u, (uint32_t)sizeof(LpDevRuntimeApi),
    stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes,
    stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, stub_init,
    stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len,
    stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status,
    stub_min_public_cap
};

__declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &g_bad_abi_rt_api;
}
