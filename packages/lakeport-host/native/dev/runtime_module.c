#define LP_DEV_MODULE_BUILD 1
#include "runtime_module.h"
#include "../../../lakeport-web/host/lakeport.h"
static const LpDevRuntimeApi api={LP_DEV_MODULE_ABI,sizeof(LpDevRuntimeApi),
#define LP_DEV_BIND(ret,name,args) .name=lp_##name,
 LP_DEV_RUNTIME_FUNCTIONS(LP_DEV_BIND)
#undef LP_DEV_BIND
};
#if defined(_WIN32)
__declspec(dllexport)
#elif defined(__GNUC__)
__attribute__((visibility("default")))
#endif
const LpDevRuntimeApi *lp_dev_module_api(void){return &api;}
