#define _XOPEN_SOURCE 700
#include "kv_task_path.h"
#include <assert.h>
#include <errno.h>
int main(int argc,char **argv){
 assert(argc==3);char out[PATH_MAX+256],bad[PATH_MAX+256];const char *dir=argv[1],*home=argv[2];
 assert(lp_kv_task_store_path(dir,home,"harbor",out,sizeof(out)));assert(strstr(out,"/harbor.kv"));
 assert(!lp_kv_task_store_path("relative",home,"harbor",out,sizeof(out)) && !out[0]);
 assert(!lp_kv_task_store_path("",home,"harbor",out,sizeof(out)));
 assert(!lp_kv_task_store_path(dir,home,"../escape",out,sizeof(out)));
 snprintf(bad,sizeof(bad),"%s/../private",dir);assert(!lp_kv_task_store_path(bad,home,"harbor",out,sizeof(out)));
 snprintf(bad,sizeof(bad),"%s/./",dir);assert(!lp_kv_task_store_path(bad,home,"harbor",out,sizeof(out)));
 snprintf(bad,sizeof(bad),"%s/missing",dir);assert(!lp_kv_task_store_path(bad,home,"harbor",out,sizeof(out)));
 assert(!lp_kv_task_store_path(dir,home,"harbor",out,3) && !out[0]);
 assert(chmod(dir,0755)==0);assert(!lp_kv_task_store_path(dir,home,"harbor",out,sizeof(out)));assert(chmod(dir,0700)==0);
 snprintf(bad,sizeof(bad),"%s/outside",dir);assert(symlink("/tmp",bad)==0);assert(!lp_kv_task_store_path(bad,home,"harbor",out,sizeof(out)));assert(unlink(bad)==0);
 snprintf(bad,sizeof(bad),"%s/harbor.kv",dir);assert(symlink("/tmp/not-a-store",bad)==0);assert(!lp_kv_task_store_path(dir,home,"harbor",out,sizeof(out)) && !out[0]);assert(unlink(bad)==0);
 memset(bad,'x',sizeof(bad));bad[0]='/';bad[sizeof(bad)-1]=0;assert(!lp_kv_task_store_path(bad,home,"harbor",out,sizeof(out)));
 assert(lp_kv_task_store_path(dir,home,"harbor",out,sizeof(out)));puts("PASS task KV path positive, traversal/relative/missing/length/mode/directory+file symlink negatives");return 0;
}
