#include <lean/lean.h>
static bool _G_initialized = false;
LEAN_EXPORT lean_object* initialize_ProvenanceProbe(uint8_t builtin) {
if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));
_G_initialized = true;
return lean_io_result_mk_ok(lean_box(0));
}
