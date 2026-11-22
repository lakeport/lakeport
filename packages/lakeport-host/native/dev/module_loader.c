#include "runtime_module.h"
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif
static int fail(char *error,size_t cap,const char *message){if(error&&cap)snprintf(error,cap,"%s",message);return 0;}
int lp_dev_module_unload(LpDevModule *m){
 if(!m)return 1;
 if(!m->library){memset(m,0,sizeof(*m));return 1;}
 int ok=1;
#ifdef _WIN32
 ok=FreeLibrary((HMODULE)m->library)!=0;
#else
 ok=dlclose(m->library)==0;
#endif
 memset(m,0,sizeof(*m));
 return ok;
}
void lp_dev_module_discard_uninitialized(LpDevModule *m){
 (void)lp_dev_module_unload(m);
}
int lp_dev_module_load(const char *path,LpDevModule *out,char *error,size_t cap){
 if(!path||!out)return fail(error,cap,"missing module path/output");
 LpDevModule m={0};LpDevGetApi get=NULL;
#ifdef _WIN32
 size_t length=strlen(path);
 int drive=length>=3 && ((path[0]>='A'&&path[0]<='Z')||(path[0]>='a'&&path[0]<='z')) && path[1]==':' && (path[2]=='/'||path[2]=='\\');
 int unc=length>=3 && path[0]=='\\'&&path[1]=='\\';
 if(!drive&&!unc)return fail(error,cap,"module path must be fully qualified");
 /* Dependency search excludes the working directory. Packaged module dependencies
  * must be system libraries or in the immutable module directory. */
 int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0);
 if(!count)return fail(error,cap,"invalid UTF-8 module path");
 wchar_t *wide=HeapAlloc(GetProcessHeap(),0,(size_t)count*sizeof(wchar_t));
 if(!wide)return fail(error,cap,"module path allocation");
 MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,wide,count);
 m.library=LoadLibraryExW(wide,NULL,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
 HeapFree(GetProcessHeap(),0,wide);
 if(!m.library){char why[160];snprintf(why,sizeof why,"LoadLibraryExW refused module (error %lu)",(unsigned long)GetLastError());return fail(error,cap,why);}
 get=(LpDevGetApi)GetProcAddress((HMODULE)m.library,"lp_dev_module_api");
#else
 if(path[0]!='/')return fail(error,cap,"module path must be absolute");
 /* Modules are linked with a single exported symbol and all their Lean/runtime
  * symbols localized. RTLD_LOCAL alone is not the isolation guarantee. */
 m.library=dlopen(path,RTLD_NOW|RTLD_LOCAL);
 if(!m.library)return fail(error,cap,dlerror());
 void *symbol=dlsym(m.library,"lp_dev_module_api");memcpy(&get,&symbol,sizeof(get));
#endif
 if(!get){lp_dev_module_discard_uninitialized(&m);return fail(error,cap,"module API export missing");}
 m.api=get();
 if(!m.api||m.api->module_abi!=LP_DEV_MODULE_ABI||m.api->struct_bytes!=sizeof(LpDevRuntimeApi)){
  lp_dev_module_discard_uninitialized(&m);return fail(error,cap,"module API version/size mismatch");
 }
#define LP_DEV_CHECK(ret,name,args) if(!m.api->name){lp_dev_module_discard_uninitialized(&m);return fail(error,cap,"module function missing: " #name);}
 LP_DEV_RUNTIME_FUNCTIONS(LP_DEV_CHECK)
#undef LP_DEV_CHECK
 if(m.api->glue_abi()!=5||m.api->wire_schema()!=3||m.api->ptr_bytes()!=sizeof(void*)){
  lp_dev_module_discard_uninitialized(&m);return fail(error,cap,"module runtime ABI/schema/width mismatch");
 }
 *out=m;return 1;
}
