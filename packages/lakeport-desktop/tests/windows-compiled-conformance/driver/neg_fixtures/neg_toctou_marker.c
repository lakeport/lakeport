/* Negative fixture: replacement DLL used in deterministic TOCTOU tests between
 * PE inspection and LoadLibraryExW. Sets an owned process-local marker in
 * DllMain(DLL_PROCESS_ATTACH) and returns bad module_abi for safe reproduction. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
    (void)hinst;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        SetEnvironmentVariableW(L"LPW_TOCTOU_REPLACED_LOADED", L"1");
    }
    return TRUE;
}

static const LpDevRuntimeApi g_bad_abi_toctou_api = {
    0xBAD00004u, (uint32_t)sizeof(LpDevRuntimeApi),
    stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes,
    stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, stub_init,
    stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len,
    stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status,
    stub_min_public_cap
};

__declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &g_bad_abi_toctou_api;
}
