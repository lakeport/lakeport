#ifndef LAKEPORT_LP_H
#define LAKEPORT_LP_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Exact ABI/schema equality is required. Capacities belong to each instance. */
#define LP_GLUE_ABI 5u
#define LP_WIRE_SCHEMA 3u
#define LP_MIN_PUBLIC_CAP 56u
#define LP_MAX_FRAME_BYTES 2147483647u /* Wire.Raw.maxBytes */

/* ---- Lifecycle (lp_lifecycle) --------------------------------------------------------------- */
#define LP_UNINIT 0u      /* module initializer not yet run */
#define LP_READY 1u       /* initializer and create() succeeded; a context is held */
#define LP_DISPOSED 2u    /* normal disposal; re-initialization is forbidden */
#define LP_INIT_FAILED 3u /* sticky: initializer or create() failed (-4 / -12 / -13 repeated) */
#define LP_RETIRED 4u     /* sticky: reentry, trap, contract violation, terminal, token exhaustion */
/* Observing an instance while busy retires that instance. */

/* ---- Status codes ---------------------------------------------------------------------------- */
#define LP_OK 0                /* lp_init / lp_dispose success only */
#define LP_FRAME_REFUSED 1     /* kind undecoded(1)/refused(2); exactly pub == 56, held == 0; READY */
#define LP_FRAME_INSTALLED 2   /* kind installed(3), incl. NoCommit and protocol-retired replies;
                                   1 <= pub <= publicCap, held <= heldCap; READY */
#define LP_E_NOT_READY (-1)        /* UNINIT only; unchanged */
#define LP_E_BAD_INPUT_LENGTH (-2) /* inputLength exceeds reserved input capacity; prior context untouched */
#define LP_E_BAD_CAPS (-3)         /* output capacities exceed reservations or the physical wire limit,
                                    or public capacity is below LP_MIN_PUBLIC_CAP; prior context untouched */
#define LP_E_INIT_FAILED (-4)      /* module initializer failure; sticky INIT_FAILED */
#define LP_E_ALREADY_READY (-5)    /* lp_init while READY; unchanged */
#define LP_E_DISPOSED (-6)         /* DISPOSED; unchanged */
#define LP_E_RETIRED (-7)          /* already retired / reentry / trapped call; sticky RETIRED,
                                       wins over every other outcome if reentry occurs mid-call */
#define LP_E_CONTRACT (-8)         /* impossible kind 0, bad ctor/sarray tag, size contract
                                       violation; references abandoned; sticky RETIRED */
#define LP_E_STALE_TOKEN (-9)      /* lp_output_status(uint32_t handle, token) mismatch or no packet; unchanged */
#define LP_E_TOKEN_EXHAUSTED (-10) /* dispatch at token == UINT32_MAX retires once with -10;
                                       later calls return -7; the token never wraps */
#define LP_E_TERMINAL (-11)        /* kind terminal(4) with (0, 0) outputs; references abandoned;
                                       sticky RETIRED */
#define LP_E_CONTEXT_MOUNT (-12)   /* create() = .error .mount; sticky INIT_FAILED */
#define LP_E_CONTEXT_GENESIS (-13) /* create() = .error .genesis; sticky INIT_FAILED */

/* ---- Lean wire scalars (pinned by Root.lean code laws and the Stage 1 emitted C) -------------- */
/* InitStage (boxed scalar in field 0 of Except.error). */
#define LP_STAGE_MOUNT 0u
#define LP_STAGE_GENESIS 1u
/* ResultClass (uint8_t `kind` scalar of Stepped). */
#define LP_KIND_PREFLIGHT 0u /* impossible after the C preflight (Root.allowed_of_c_preflight_u32) */
#define LP_KIND_UNDECODED 1u
#define LP_KIND_REFUSED 2u
#define LP_KIND_INSTALLED 3u
#define LP_KIND_TERMINAL 4u

/* Except constructor tags of create()'s result: error = 0, ok = 1, one object field each. */
#define LP_EXCEPT_ERROR_TAG 0u
#define LP_EXCEPT_OK_TAG 1u

/* Stepped: lean_alloc_ctor(0, 3, 1); obj[0] = next, obj[1] = pub, obj[2] = held (ByteArray),
 * uint8_t kind at scalar offset sizeof(void*) * 3. */
#define LP_STEPPED_TAG 0u
#define LP_STEPPED_NUM_OBJS 3u
#define LP_STEPPED_NEXT 0u
#define LP_STEPPED_PUB 1u
#define LP_STEPPED_HELD 2u
#define LP_STEPPED_KIND_OFFSET (sizeof(void *) * 3)

#define LP_E_INVALID_HANDLE (-14)
#define LP_E_ALLOCATION (-15)
uint32_t lp_open(void);
int32_t lp_reserve(uint32_t handle, uint32_t input, uint32_t publicCap, uint32_t held);
int32_t lp_release(uint32_t handle);
/* ---- Public lp_* export surface --------------------------------------------------
 * Concurrency & borrowing contract:
 *  - Every lp_*, lp_web_*, and lp_codec_* export pins its Instance for the call
 *    duration and serializes per-instance state under the owning instance lock.
 *    Threaded/shared-memory Emscripten builds are rejected at compile time; the
 *    selected Wasm route is threadless compiled Lean Wasm.
 *  - Raw-pointer accessors (lp_in_buf, lp_public_buf, lp_held_buf, lp_web_json_ptr,
 *    lp_codec_ptr) return UNLEASED borrowed addresses after releasing the lock and
 *    pin. Returned pointers do NOT survive concurrent lp_reserve, lp_dispatch,
 *    codec reset/publish, web projection/accept, retirement, lp_dispose, or
 *    lp_release on the same handle; callers dereferencing a returned pointer must
 *    externally serialize access to that handle (as single-threaded Wasm does). */
uint32_t lp_glue_abi(void);       /* == LP_GLUE_ABI */
uint32_t lp_wire_schema(void);    /* == LP_WIRE_SCHEMA */
uint32_t lp_ptr_bytes(void);      /* sizeof(void*): 4 on wasm32, 8 on native 64-bit */
uint32_t lp_in_cap(uint32_t handle);
uint32_t lp_public_cap(uint32_t handle);
uint32_t lp_held_cap(uint32_t handle);
uint32_t lp_min_public_cap(void); /* == LP_MIN_PUBLIC_CAP */
uintptr_t lp_in_buf(uint32_t handle);         /* unleased borrowed address of the input buffer */
uint32_t lp_lifecycle(uint32_t handle);      /* LP_UNINIT .. LP_RETIRED */
int32_t lp_hmr_save(uint32_t handle);
int32_t lp_hmr_restore(uint32_t handle, uint32_t length, uint32_t reload);
int32_t lp_init(uint32_t handle);            /* single-shot: LP_OK, -4, -5, -6, -7, -12, -13 */
int32_t lp_dispose(uint32_t handle);
int32_t lp_dispatch(uint32_t handle, uint32_t inputLength, uint32_t publicCap, uint32_t heldCap);
uint32_t lp_call_token(uint32_t handle);     /* starts at 0, which is never a valid packet token */
/* Web canonical packet admission; no pointer-based mutation API. */
#if defined(__EMSCRIPTEN__) || defined(LP_WEB_HOST)
uint32_t lp_codec_reset(uint32_t h);
uint32_t lp_codec_code(uint32_t h,uint32_t tag,uint32_t a,uint32_t b,uint32_t off,uint32_t len);
uint32_t lp_codec_term(uint32_t h,uint32_t tag,uint32_t a,uint32_t b,uint32_t off,uint32_t len,uint32_t off2,uint32_t len2);
uint32_t lp_codec_handle(uint32_t h,uint32_t code,uint32_t off,uint32_t len);
uint32_t lp_codec_data(uint32_t h,uint32_t code,uint32_t term,uint32_t off,uint32_t len);
uint32_t lp_codec_frame(uint32_t h,uint32_t schema);
uint32_t lp_codec_record(uint32_t h,uint32_t tag,uint32_t payload);
uint32_t lp_codec_number(uint32_t h,uint32_t value);
uint32_t lp_codec_text(uint32_t h,uint32_t off,uint32_t len);
uint32_t lp_codec_raw(uint32_t h);
uint32_t lp_codec_decode(uint32_t h,uint32_t kind,uint32_t len);
uint32_t lp_codec_get(uint32_t h,uint32_t id,uint32_t field,uint32_t index);
uint32_t lp_codec_span(uint32_t h,uint32_t id,uint32_t field,uint32_t index);
uintptr_t lp_codec_ptr(uint32_t h,uint32_t nonce); /* unleased borrowed address; see contract above */
uint32_t lp_codec_len(uint32_t h,uint32_t nonce);
int32_t lp_web_observe_input(uint32_t handle, uint32_t id, uint32_t captured_generation, uint32_t byte_length);
int32_t lp_web_accept(uint32_t handle, uint32_t token);
uint32_t lp_web_project(uint32_t handle, uint32_t kind, uint32_t argument);
uintptr_t lp_web_json_ptr(uint32_t handle, uint32_t nonce); /* unleased borrowed address; see contract above */
uint32_t lp_web_json_len(uint32_t handle, uint32_t nonce);
#endif
int32_t lp_output_status(uint32_t handle, uint32_t token);
uint32_t lp_public_len(uint32_t handle, uint32_t token);
uint32_t lp_held_len(uint32_t handle, uint32_t token);
uintptr_t lp_public_buf(uint32_t handle, uint32_t token); /* unleased borrowed address; see contract above */
uintptr_t lp_held_buf(uint32_t handle, uint32_t token);   /* unleased borrowed address; held length 0 has pointer 0 */

/* ---- Root symbols bound by the shim only ------------------------------------------------------ */
#ifdef LP_INTERNAL_SHIM
#include <lean/lean.h>
#ifndef LP_ROOT_INIT
#error "bind -DLP_ROOT_INIT=initialize_<RootModule> (e.g. initialize_Entry2BringupRoot)"
#endif
/* Generated module initializer of the selected production root. Ctx stays opaque to C, so exactly
 * one root links per instance and the shim bytes are identical across root swaps. */
lean_object *LP_ROOT_INIT(uint8_t builtin);
/* @[export lakeport_create] create (_ : Unit) : Except InitStage Ctx. Unit argument ignored;
 * the result may be a persistent once-cell value (m_rc == 0): treat as an ordinary owned Except,
 * borrow ctx, lean_inc(ctx), lean_dec(res) once; never assert rc or exclusivity. */
lean_object *lakeport_create(lean_object *unit);
/* @[export lakeport_step] step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32)
 * : Stepped Ctx. ctx and req are owned and consumed. */
lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t publicCap,
                               uint32_t heldCap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_LP_H */
