#ifndef LAKEPORT_APPLE_NATIVE_INSTANCE_H
#define LAKEPORT_APPLE_NATIVE_INSTANCE_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Current native byte boundary. IDs are never reused. Each instance slot is
 * owned by its creating thread; foreign callers fail without entering Lean. No
 * Lean object, runtime allocator, or borrowed packet pointer crosses into Swift. */
typedef uint64_t LpAppleInstance;
LpAppleInstance lpai_open(void);
/* Dev-only. Caller must authenticate an immutable app-private module first.
 * OS signature validation remains mandatory; this API bypasses no loader policy.
 * Initialized images remain mapped until exit, with explicit retention caps. */
LpAppleInstance lpai_open_module(const char *absolute_path,char *error,size_t error_cap);
int32_t lpai_close(LpAppleInstance);
int32_t lpai_reserve(LpAppleInstance,uint32_t input,uint32_t public_cap,uint32_t held_cap);
uint32_t lpai_glue_abi(LpAppleInstance);
uint32_t lpai_wire_schema(LpAppleInstance);
uint32_t lpai_ptr_bytes(LpAppleInstance);
uint32_t lpai_min_public_cap(LpAppleInstance);
uint32_t lpai_in_cap(LpAppleInstance);
uint32_t lpai_public_cap(LpAppleInstance);
uint32_t lpai_held_cap(LpAppleInstance);
uint32_t lpai_lifecycle(LpAppleInstance);
uint32_t lpai_call_token(LpAppleInstance);
int32_t lpai_init(LpAppleInstance);
int32_t lpai_dispose(LpAppleInstance);
int32_t lpai_dispatch(LpAppleInstance,uint32_t input_length,uint32_t public_cap,uint32_t held_cap);
int32_t lpai_output_status(LpAppleInstance,uint32_t token);
uint32_t lpai_public_len(LpAppleInstance,uint32_t token);
uint32_t lpai_held_len(LpAppleInstance,uint32_t token);
/* UINT32_MAX indicates refusal. Empty held data is valid without a pointer. */
uint32_t lpai_write_input(LpAppleInstance,const uint8_t *,uint32_t length);
uint32_t lpai_read_public(LpAppleInstance,uint32_t token,uint8_t *,uint32_t capacity);
uint32_t lpai_read_held(LpAppleInstance,uint32_t token,uint8_t *,uint32_t capacity);
/* Owned host malloc copy. On success caller frees with lpai_free_bytes;
 * no module allocator ownership is transferred. Failure leaves outputs intact. */
int32_t lpai_checkpoint(LpAppleInstance,uint8_t **out,uint32_t *length);
int32_t lpai_restore(LpAppleInstance,const uint8_t *,uint32_t length,uint32_t reload);
void lpai_free_bytes(uint8_t *);
#ifdef __cplusplus
}
#endif
#endif
