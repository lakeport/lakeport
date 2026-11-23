/* Negative fixture: matching-shape user TLS callbacks (cb_count == 2,
 * raw_len == 8 all-zero bytes, zero_fill == 0, gs58_total == 0, imports
 * libInit_shared.dll) with owned process-local markers and deliberate bad
 * module_abi so even an unfixed loader fails safely before candidate activation. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "neg_stub.h"

__declspec(dllimport) void lean_initialize_runtime_module(void);

/* Pad MSVC .tls raw template to exactly 8 zero bytes (4B aligned _tls_start + 4B pad). */
#pragma section(".tls$AAA", read, write)
EXTERN_C __declspec(allocate(".tls$AAA")) unsigned char g_neg_tls_zero_pad[4] = {0, 0, 0, 0};

static void NTAPI neg_matching_shape_cb_1(PVOID dll, DWORD reason, PVOID reserved) {
    (void)dll;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        SetEnvironmentVariableW(L"LPW_NEG_MATCHING_SHAPE_CB1", L"1");
    }
}

static void NTAPI neg_matching_shape_cb_2(PVOID dll, DWORD reason, PVOID reserved) {
    (void)dll;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        SetEnvironmentVariableW(L"LPW_NEG_MATCHING_SHAPE_CB2", L"1");
    }
}

#pragma comment(linker, "/INCLUDE:_tls_used")
#pragma comment(linker, "/INCLUDE:p_neg_ms_cb_1")
#pragma comment(linker, "/INCLUDE:p_neg_ms_cb_2")
#pragma comment(linker, "/INCLUDE:g_neg_tls_zero_pad")

#pragma const_seg(".CRT$XLB")
EXTERN_C const PIMAGE_TLS_CALLBACK p_neg_ms_cb_1 = neg_matching_shape_cb_1;
#pragma const_seg()

#pragma const_seg(".CRT$XLC")
EXTERN_C const PIMAGE_TLS_CALLBACK p_neg_ms_cb_2 = neg_matching_shape_cb_2;
#pragma const_seg()

static int32_t neg_ms_init(uint32_t h) {
    if (h == 0x7FFFFFFFu) lean_initialize_runtime_module();
    return 0;
}

/* Deliberately invalid module_abi so before-fix reproduction demonstrates
 * admission past PE/TLS inspection and callback execution safely without
 * activating a candidate generation. */
static const LpDevRuntimeApi g_bad_abi_api = {
    0xBAD00001u, (uint32_t)sizeof(LpDevRuntimeApi),
    stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes,
    stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, neg_ms_init,
    stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len,
    stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status,
    stub_min_public_cap
};

__declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &g_bad_abi_api;
}
