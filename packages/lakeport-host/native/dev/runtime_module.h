#ifndef LAKEPORT_DEV_RUNTIME_MODULE_H
#define LAKEPORT_DEV_RUNTIME_MODULE_H
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Versioned, native-width, byte-only interface. No Lean object or allocator
 * ownership crosses the module boundary. Memory returned by a module is borrowed
 * only until its next call; hosts copy before retaining it. */
#define LP_DEV_MODULE_ABI 2u
#define LP_DEV_RUNTIME_FUNCTIONS(X) \
 X(uint32_t,open,(void)) \
 X(int32_t,reserve,(uint32_t,uint32_t,uint32_t,uint32_t)) \
 X(int32_t,release,(uint32_t)) \
 X(uint32_t,glue_abi,(void)) \
 X(uint32_t,wire_schema,(void)) \
 X(uint32_t,ptr_bytes,(void)) \
 X(uint32_t,in_cap,(uint32_t)) \
 X(uint32_t,public_cap,(uint32_t)) \
 X(uint32_t,held_cap,(uint32_t)) \
 X(uintptr_t,in_buf,(uint32_t)) \
 X(uint32_t,lifecycle,(uint32_t)) \
 X(int32_t,init,(uint32_t)) \
 X(int32_t,dispose,(uint32_t)) \
 X(int32_t,dispatch,(uint32_t,uint32_t,uint32_t,uint32_t)) \
 X(uint32_t,call_token,(uint32_t)) \
 X(uint32_t,public_len,(uint32_t,uint32_t)) \
 X(uint32_t,held_len,(uint32_t,uint32_t)) \
 X(uintptr_t,public_buf,(uint32_t,uint32_t)) \
 X(uintptr_t,held_buf,(uint32_t,uint32_t)) \
 X(int32_t,hmr_save,(uint32_t)) \
 X(int32_t,hmr_restore,(uint32_t,uint32_t,uint32_t)) \
 X(int32_t,output_status,(uint32_t,uint32_t)) \
 X(uint32_t,min_public_cap,(void))
typedef struct LpDevRuntimeApi {
 uint32_t module_abi,struct_bytes;
#define LP_DEV_FIELD(ret,name,args) ret (*name) args;
 LP_DEV_RUNTIME_FUNCTIONS(LP_DEV_FIELD)
#undef LP_DEV_FIELD
} LpDevRuntimeApi;
typedef const LpDevRuntimeApi *(*LpDevGetApi)(void);
/* Built-in runtime table, also exported by isolated generation libraries. */
#if defined(_WIN32) && defined(LP_DEV_MODULE_BUILD)
__declspec(dllexport)
#endif
const LpDevRuntimeApi *lp_dev_module_api(void);
typedef struct { void *library; const LpDevRuntimeApi *api; } LpDevModule;
/* Caller must authenticate/admit the immutable artifact before loading it.
 * Constructors are trusted code: this is not a native-code sandbox. */
int lp_dev_module_load(const char *absolute_path,LpDevModule *out,char *error,size_t cap);
/* Unload a dynamically loaded generation library after all its runtime handles
 * have been disposed and released. Zeroes *module. Returns 1 on success, 0 on
 * platform unload failure. */
int lp_dev_module_unload(LpDevModule *module);
/* Backwards-compatible alias for discarding a module before initialization. */
void lp_dev_module_discard_uninitialized(LpDevModule *module);
#ifdef __cplusplus
}
#endif
#endif
