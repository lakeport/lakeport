/*
 * Clean-room minimal Lean 4 C runtime header for LP2 shim + C-stub compilation.
 *
 * Struct field order and sizes match Lean 4's 64-bit object header ABI byte-for-byte:
 *   lean_object:        int m_rc; uint16_t m_cs_sz; uint8_t m_other; uint8_t m_tag; (8 bytes)
 *   lean_ctor_object:   lean_object m_header; lean_object *m_objs[];
 *   lean_sarray_object: lean_object m_header; size_t m_size; size_t m_capacity; uint8_t m_data[];
 *
 * When linking against an external Lean 4 SDK (-DLP2_EXTERNAL_LEAN_RT) with its include directory
 * on the search path, #include_next forwards to the full Lean SDK header if available.
 */
#if defined(LP2_EXTERNAL_LEAN_RT) && defined(__has_include_next)
#if __has_include_next(<lean/lean.h>)
#include_next <lean/lean.h>
#define LAKEPORT_MINI_LEAN_H_DELEGATED 1
#endif
#endif

#ifndef LAKEPORT_MINI_LEAN_H_DELEGATED
#ifndef LEAN_H
#define LEAN_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LeanMaxCtorTag 244u
#define LeanClosure 245u
#define LeanArray 246u
#define LeanStructArray 247u
#define LeanScalarArray 248u
#define LeanString 249u
#define LeanMPZ 250u
#define LeanThunk 251u
#define LeanTask 252u
#define LeanRef 253u
#define LeanExternal 254u
#define LeanReserved 255u

typedef struct {
    int m_rc;
    unsigned m_cs_sz : 16;
    unsigned m_other : 8;
    unsigned m_tag : 8;
} lean_object;

typedef struct {
    lean_object m_header;
    lean_object *m_objs[];
} lean_ctor_object;

typedef struct {
    lean_object m_header;
    size_t m_size;
    size_t m_capacity;
    uint8_t m_data[];
} lean_sarray_object;

typedef lean_object *lean_obj_arg;
typedef lean_object *b_lean_obj_arg;
typedef lean_object *lean_obj_res;

static inline bool lean_is_scalar(const lean_object *o) {
    return (((uintptr_t)o) & 1u) == 1u;
}

static inline lean_object *lean_box(size_t n) {
    return (lean_object *)((((uintptr_t)n) << 1u) | 1u);
}

static inline size_t lean_unbox(const lean_object *o) {
    return (size_t)(((uintptr_t)o) >> 1u);
}

static inline unsigned lean_ptr_tag(const lean_object *o) {
    return (unsigned)(o->m_tag);
}

static inline unsigned lean_ctor_num_objs(const lean_object *o) {
    return (unsigned)(o->m_other);
}

static inline lean_object **lean_ctor_obj_cptr(lean_object *o) {
    return ((lean_ctor_object *)o)->m_objs;
}

static inline lean_object *lean_ctor_get(b_lean_obj_arg o, unsigned i) {
    return ((const lean_ctor_object *)o)->m_objs[i];
}

static inline void lean_ctor_set(b_lean_obj_arg o, unsigned i, lean_obj_arg v) {
    ((lean_ctor_object *)o)->m_objs[i] = v;
}

static inline uint8_t lean_ctor_get_uint8(b_lean_obj_arg o, unsigned offset) {
    const uint8_t *base = (const uint8_t *)(((const lean_ctor_object *)o)->m_objs);
    return base[offset];
}

static inline void lean_ctor_set_uint8(b_lean_obj_arg o, unsigned offset, uint8_t v) {
    uint8_t *base = (uint8_t *)(((lean_ctor_object *)o)->m_objs);
    base[offset] = v;
}

static inline void lean_ctor_set_uint64(b_lean_obj_arg o, unsigned offset, uint64_t v) {
    uint8_t *base = (uint8_t *)(((lean_ctor_object *)o)->m_objs);
    memcpy(base + offset, &v, sizeof(uint64_t));
}

static inline unsigned lean_sarray_elem_size(const lean_object *o) {
    return (unsigned)(o->m_other);
}

static inline size_t lean_sarray_size(b_lean_obj_arg o) {
    return ((const lean_sarray_object *)o)->m_size;
}

static inline uint8_t *lean_sarray_cptr(b_lean_obj_arg o) {
    return ((lean_sarray_object *)o)->m_data;
}

lean_object *lean_alloc_ctor(unsigned tag, unsigned num_objs, unsigned scalar_sz);
lean_object *lean_alloc_sarray(unsigned elem_size, size_t size, size_t capacity);
void lean_inc(lean_object *o);
void lean_dec(lean_object *o);

lean_object *lean_io_result_mk_ok(lean_obj_arg a);
static inline bool lean_io_result_is_error(b_lean_obj_arg r) {
    return lean_ptr_tag(r) == 1u;
}

void lean_initialize_runtime_module(void);
void lean_set_exit_on_panic(bool flag);
void lean_io_mark_end_initialization(void);

#ifdef __cplusplus
}
#endif

#endif /* LEAN_H */
#endif /* !LAKEPORT_MINI_LEAN_H_DELEGATED */
