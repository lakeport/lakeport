/* Trusted string-vector ABI and Lean runtime lifecycle; no application decisions. */
#include <lean/lean.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
extern void lean_initialize_runtime_module(void);
extern lean_obj_res initialize_Harbor_Backend(uint8_t);
extern lean_obj_res harbor_policy(lean_obj_arg);
static lean_object *input = NULL;
static lean_object *output = NULL;
static int initialized = 0;
LEAN_EXPORT int hb_init(void) {
  if (initialized) return 1;
  lean_initialize_runtime_module();
  lean_object *r = initialize_Harbor_Backend(1);
  if (lean_io_result_is_error(r)) { lean_dec(r); return 0; }
  lean_dec(r); lean_io_mark_end_initialization(); initialized = 1; return 1;
}
LEAN_EXPORT void hb_begin(void) {
  if (input) lean_dec(input);
  input = lean_alloc_array(0, 28);
}
LEAN_EXPORT void hb_push(const char *p, uint32_t n) {
  input = lean_array_push(input, lean_mk_string_from_bytes(p, n));
}
LEAN_EXPORT uint32_t hb_run(void) {
  if (output) lean_dec(output);
  output = harbor_policy(input); input = NULL;
  return (uint32_t)lean_array_size(output);
}
LEAN_EXPORT const char *hb_field(uint32_t i) { return lean_string_cstr(lean_array_get_core(output, i)); }
LEAN_EXPORT uint32_t hb_length(uint32_t i) { return (uint32_t)lean_string_size(lean_array_get_core(output, i)) - 1; }
/* Stock 4.35 string_data uses a boxed UInt32 nil on wasm32; mirror the CLI's audited workaround. */
LEAN_EXPORT lean_obj_res __wrap_lean_string_data(lean_obj_arg s) {
  size_t len = lean_string_len(s), n = 0;
  uint32_t *cps = malloc((len ? len : 1) * sizeof(uint32_t));
  if (!cps) lean_internal_panic_out_of_memory();
  lean_object *pos = lean_box(0);
  while (!lean_string_utf8_at_end(s, pos) && n < len) {
    cps[n++] = lean_string_utf8_get_fast(s, pos);
    pos = lean_string_utf8_next_fast(s, pos);
  }
  lean_dec(s);
  lean_object *r = lean_box(0);
  while (n) { lean_object *c = lean_alloc_ctor(1, 2, 0); lean_ctor_set(c, 0, lean_box_uint32(cps[--n])); lean_ctor_set(c, 1, r); r = c; }
  free(cps); return r;
}
