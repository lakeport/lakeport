/* Audit fixture: records GetCurrentThreadId() for every one of the 23 LpDevRuntimeApi methods. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <string.h>
#ifndef LP_DEV_MODULE_BUILD
#define LP_DEV_MODULE_BUILD 1
#endif
#include "native/dev/runtime_module.h"

#ifndef LP_GLUE_ABI
#define LP_GLUE_ABI 5u
#endif
#ifndef LP_WIRE_SCHEMA
#define LP_WIRE_SCHEMA 3u
#endif

typedef struct ApiAuditState {
    uint32_t call_mask;
    uint32_t call_count;
    DWORD tids[23];
} ApiAuditState;

static ApiAuditState g_audit;
static uint8_t g_in_buf[256];
static uint8_t g_pub_buf[256];
static uint8_t g_held_buf[256];

static void rec(int idx) {
    g_audit.call_mask |= (1u << idx);
    g_audit.call_count++;
    g_audit.tids[idx] = GetCurrentThreadId();
}

static uint32_t a_open(void) { rec(0); return 1u; }
static int32_t  a_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t d) { (void)h; (void)i; (void)p; (void)d; rec(1); return 0; }
static int32_t  a_release(uint32_t h) { (void)h; rec(2); return 0; }
static uint32_t a_glue_abi(void) { rec(3); return LP_GLUE_ABI; }
static uint32_t a_wire_schema(void) { rec(4); return LP_WIRE_SCHEMA; }
static uint32_t a_ptr_bytes(void) { rec(5); return (uint32_t)sizeof(uintptr_t); }
static uint32_t a_in_cap(uint32_t h) { (void)h; rec(6); return (uint32_t)sizeof(g_in_buf); }
static uint32_t a_public_cap(uint32_t h) { (void)h; rec(7); return (uint32_t)sizeof(g_pub_buf); }
static uint32_t a_held_cap(uint32_t h) { (void)h; rec(8); return (uint32_t)sizeof(g_held_buf); }
static uintptr_t a_in_buf(uint32_t h) { (void)h; rec(9); return (uintptr_t)g_in_buf; }
static uint32_t a_lifecycle(uint32_t h) { (void)h; rec(10); return 0u; }
static int32_t  a_init(uint32_t h) { (void)h; rec(11); return 0; }
static int32_t  a_dispose(uint32_t h) { (void)h; rec(12); return 0; }
static int32_t  a_dispatch(uint32_t h, uint32_t n, uint32_t p, uint32_t d) { (void)h; (void)n; (void)p; (void)d; rec(13); return 0; }
static uint32_t a_call_token(uint32_t h) { (void)h; rec(14); return 7u; }
static uint32_t a_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; rec(15); return 0u; }
static uint32_t a_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; rec(16); return 0u; }
static uintptr_t a_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; rec(17); return (uintptr_t)g_pub_buf; }
static uintptr_t a_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; rec(18); return (uintptr_t)g_held_buf; }
static int32_t  a_hmr_save(uint32_t h) { (void)h; rec(19); return 0; }
static int32_t  a_hmr_restore(uint32_t h, uint32_t n, uint32_t e) { (void)h; (void)n; (void)e; rec(20); return 0; }
static int32_t  a_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; rec(21); return 0; }
static uint32_t a_min_public_cap(void) { rec(22); return (uint32_t)sizeof(g_pub_buf); }

static const LpDevRuntimeApi g_audit_api = {
    LP_DEV_MODULE_ABI, (uint32_t)sizeof(LpDevRuntimeApi),
    a_open, a_reserve, a_release, a_glue_abi, a_wire_schema, a_ptr_bytes,
    a_in_cap, a_public_cap, a_held_cap, a_in_buf, a_lifecycle, a_init,
    a_dispose, a_dispatch, a_call_token, a_public_len, a_held_len,
    a_public_buf, a_held_buf, a_hmr_save, a_hmr_restore, a_output_status,
    a_min_public_cap
};

__declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &g_audit_api;
}

__declspec(dllexport) const ApiAuditState *lp_dev_audit_state(void) {
    return &g_audit;
}

__declspec(dllexport) void lp_dev_audit_reset(void) {
    memset(&g_audit, 0, sizeof(g_audit));
}
