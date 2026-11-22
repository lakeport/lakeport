/*
 * Lakeport LP2 iOS/macOS C-ABI surface for Swift module CLakeportLP2 (glue ABI 4, wire schema 2).
 *
 * Exposes the frozen 18-function lp2_* surface (packages/lakeport-web/host/lp2.h) plus 64-bit
 * PIE/PIC-safe pointer and token-checked copy-out helpers (lp2i_*, lp2_read_public, lp2_read_held).
 */
#ifndef LAKEPORT_LP2_IOS_ADAPTER_H
#define LAKEPORT_LP2_IOS_ADAPTER_H

#include <stdint.h>
#include "lp2_native_instance.h"
#include "lp2_native_model.h"

#ifdef __cplusplus
extern "C" {
#endif

#ifndef LAKEPORT_LP2_H
/* ---- Exact-equality versions and fixed minima ---------------------------------------------- */
#define LP2_GLUE_ABI 4u
#define LP2_WIRE_SCHEMA 2u
#define LP2_MIN_PUBLIC_CAP 52u

#define LP2_PROVISIONAL_IN_CAP 65536u
#define LP2_PROVISIONAL_PUBLIC_CAP 1048576u
#define LP2_PROVISIONAL_HELD_CAP 1048576u

/* ---- Lifecycle (lp2_lifecycle) --------------------------------------------------------------- */
#define LP2_UNINIT 0u
#define LP2_READY 1u
#define LP2_DISPOSED 2u
#define LP2_INIT_FAILED 3u
#define LP2_RETIRED 4u

/* ---- Status codes ---------------------------------------------------------------------------- */
#define LP2_OK 0
#define LP2_FRAME_REFUSED 1
#define LP2_FRAME_INSTALLED 2
#define LP2_E_NOT_READY (-1)
#define LP2_E_BAD_INPUT_LENGTH (-2)
#define LP2_E_BAD_CAPS (-3)
#define LP2_E_INIT_FAILED (-4)
#define LP2_E_ALREADY_READY (-5)
#define LP2_E_DISPOSED (-6)
#define LP2_E_RETIRED (-7)
#define LP2_E_CONTRACT (-8)
#define LP2_E_STALE_TOKEN (-9)
#define LP2_E_TOKEN_EXHAUSTED (-10)
#define LP2_E_TERMINAL (-11)
#define LP2_E_CONTEXT_MOUNT (-12)
#define LP2_E_CONTEXT_GENESIS (-13)
#endif /* !LAKEPORT_LP2_H */

/* ---- Frozen 18-function lp2_* export surface ------------------------------------------------- */
uint32_t lp2_glue_abi(void);
uint32_t lp2_wire_schema(void);
uint32_t lp2_ptr_bytes(void);
uint32_t lp2_in_cap(void);
uint32_t lp2_public_cap(void);
uint32_t lp2_held_cap(void);
uint32_t lp2_min_public_cap(void);
uint32_t lp2_in_buf(void);
uint32_t lp2_lifecycle(void);
int32_t lp2_init(void);
int32_t lp2_dispose(void);
int32_t lp2_dispatch(uint32_t inputLength, uint32_t publicCap, uint32_t heldCap);
uint32_t lp2_call_token(void);
int32_t lp2_output_status(uint32_t token);
uint32_t lp2_public_len(uint32_t token);
uint32_t lp2_held_len(uint32_t token);
uint32_t lp2_public_buf(uint32_t token);
uint32_t lp2_held_buf(uint32_t token);

/* ---- 64-bit native pointer and token-checked copy-out helpers -------------------------------- */
uint32_t lp2i_write_input(const uint8_t *src, uint32_t len);
uint8_t *lp2i_input_ptr(void);
const uint8_t *lp2i_public_ptr(uint32_t token);
const uint8_t *lp2i_held_ptr(uint32_t token);
uint32_t lp2_read_public(uint32_t token, uint8_t *dst, uint32_t cap);
uint32_t lp2_read_held(uint32_t token, uint8_t *dst, uint32_t cap);

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP2_IOS_ADAPTER_H */
