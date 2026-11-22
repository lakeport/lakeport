/*
 * Clean-room minimal Lean 4 runtime symbols for standalone LP2 + C-stub builds.
 *
 * Guarded by #ifndef LP2_EXTERNAL_LEAN_RT so linking against full libInit_ios.a + libleanrt_ios.a
 * with -DLP2_EXTERNAL_LEAN_RT omits these definitions completely.
 */
#ifndef LP2_EXTERNAL_LEAN_RT

#include <lean/lean.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(sizeof(lean_object) == 8, "Lean 4 64-bit object header must be 8 bytes");

lean_object *lean_alloc_ctor(unsigned tag, unsigned num_objs, unsigned scalar_sz) {
    size_t total = sizeof(lean_ctor_object) + sizeof(lean_object *) * (size_t)num_objs + (size_t)scalar_sz;
    lean_ctor_object *o = (lean_ctor_object *)calloc(1, total);
    if (o == NULL) abort();
    o->m_header.m_rc = 1;
    o->m_header.m_cs_sz = total <= 0xffffu ? (unsigned)total : 0u;
    o->m_header.m_other = num_objs & 0xffu;
    o->m_header.m_tag = tag & 0xffu;
    return &o->m_header;
}

lean_object *lean_alloc_sarray(unsigned elem_size, size_t size, size_t capacity) {
    size_t cap = capacity < size ? size : capacity;
    size_t payload = (size_t)elem_size * cap;
    lean_sarray_object *o = (lean_sarray_object *)calloc(1, sizeof(lean_sarray_object) + payload);
    if (o == NULL) abort();
    o->m_header.m_rc = 1;
    o->m_header.m_cs_sz = 0;
    o->m_header.m_other = elem_size & 0xffu;
    o->m_header.m_tag = LeanScalarArray;
    o->m_size = size;
    o->m_capacity = cap;
    return &o->m_header;
}

void lean_inc(lean_object *o) {
    if (o == NULL || lean_is_scalar(o)) return;
    if (o->m_rc > 0) {
        o->m_rc += 1;
    }
}

void lean_dec(lean_object *o) {
    if (o == NULL || lean_is_scalar(o)) return;
    if (o->m_rc <= 0) return; /* persistent / immortal (m_rc == 0) */
    o->m_rc -= 1;
    if (o->m_rc == 0) {
        unsigned tag = lean_ptr_tag(o);
        if (tag <= LeanMaxCtorTag) {
            unsigned n = lean_ctor_num_objs(o);
            unsigned i;
            for (i = 0; i < n; i++) {
                lean_dec(lean_ctor_get(o, i));
            }
        }
        free(o);
    }
}

lean_object *lean_io_result_mk_ok(lean_obj_arg a) {
    lean_object *r = lean_alloc_ctor(0u, 2u, 0u);
    lean_ctor_set(r, 0u, a);
    lean_ctor_set(r, 1u, lean_box(0));
    return r;
}

void lean_initialize_runtime_module(void) {}

void lean_set_exit_on_panic(bool flag) {
    (void)flag;
}

void lean_io_mark_end_initialization(void) {}

#else
typedef int lp2_lean_mini_rt_omitted_t;
#endif /* !LP2_EXTERNAL_LEAN_RT */
