/* Negative HMR candidate DLL exporting an intentionally incompatible module_abi
 * (999u != LP_DEV_MODULE_ABI) to verify fail-closed refusal + FreeLibrary cleanup
 * in packages/lakeport-host/native/dev/module_loader.c. */
#include <stddef.h>
#include <stdint.h>
#include "native/dev/runtime_module.h"

static const LpDevRuntimeApi bad_abi_api = {
    999u,
    (uint32_t)sizeof(LpDevRuntimeApi),
};

#ifdef _WIN32
__declspec(dllexport)
#endif
const LpDevRuntimeApi *lp_dev_module_api(void) {
    return &bad_abi_api;
}
