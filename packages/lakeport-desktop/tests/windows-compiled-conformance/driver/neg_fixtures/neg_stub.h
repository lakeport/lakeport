/* Minimal valid ABI5 stub header shared by negative PE/TLS/worker acceptance fixtures. */
#ifndef LPW_NEG_STUB_H
#define LPW_NEG_STUB_H

#include <stdint.h>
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

static uint32_t stub_open(void) { return 1u; }
static int32_t  stub_reserve(uint32_t h, uint32_t i, uint32_t p, uint32_t d) { (void)h; (void)i; (void)p; (void)d; return 0; }
static int32_t  stub_release(uint32_t h) { (void)h; return 0; }
static uint32_t stub_glue_abi(void) { return LP_GLUE_ABI; }
static uint32_t stub_wire_schema(void) { return LP_WIRE_SCHEMA; }
static uint32_t stub_ptr_bytes(void) { return (uint32_t)sizeof(uintptr_t); }
static uint32_t stub_in_cap(uint32_t h) { (void)h; return 4096u; }
static uint32_t stub_public_cap(uint32_t h) { (void)h; return 4096u; }
static uint32_t stub_held_cap(uint32_t h) { (void)h; return 4096u; }
static uintptr_t stub_in_buf(uint32_t h) { (void)h; static uint8_t b[4096]; return (uintptr_t)b; }
static uint32_t stub_lifecycle(uint32_t h) { (void)h; return 0u; }
static int32_t  stub_init(uint32_t h) { (void)h; return 0; }
static int32_t  stub_dispose(uint32_t h) { (void)h; return 0; }
static int32_t  stub_dispatch(uint32_t h, uint32_t n, uint32_t p, uint32_t d) { (void)h; (void)n; (void)p; (void)d; return -1; }
static uint32_t stub_call_token(uint32_t h) { (void)h; return 1u; }
static uint32_t stub_public_len(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
static uint32_t stub_held_len(uint32_t h, uint32_t t) { (void)h; (void)t; return 0u; }
static uintptr_t stub_public_buf(uint32_t h, uint32_t t) { (void)h; (void)t; static uint8_t b[64]; return (uintptr_t)b; }
static uintptr_t stub_held_buf(uint32_t h, uint32_t t) { (void)h; (void)t; static uint8_t b[64]; return (uintptr_t)b; }
static int32_t  stub_hmr_save(uint32_t h) { (void)h; return 0; }
static int32_t  stub_hmr_restore(uint32_t h, uint32_t n, uint32_t e) { (void)h; (void)n; (void)e; return 0; }
static int32_t  stub_output_status(uint32_t h, uint32_t t) { (void)h; (void)t; return 0; }
static uint32_t stub_min_public_cap(void) { return 4096u; }

#define LPW_NEG_DEFINE_EXPORT(init_fn) \
    static const LpDevRuntimeApi g_neg_api = { \
        LP_DEV_MODULE_ABI, (uint32_t)sizeof(LpDevRuntimeApi), \
        stub_open, stub_reserve, stub_release, stub_glue_abi, stub_wire_schema, stub_ptr_bytes, \
        stub_in_cap, stub_public_cap, stub_held_cap, stub_in_buf, stub_lifecycle, (init_fn), \
        stub_dispose, stub_dispatch, stub_call_token, stub_public_len, stub_held_len, \
        stub_public_buf, stub_held_buf, stub_hmr_save, stub_hmr_restore, stub_output_status, \
        stub_min_public_cap \
    }; \
    __declspec(dllexport) const LpDevRuntimeApi *lp_dev_module_api(void) { return &g_neg_api; }

#endif
