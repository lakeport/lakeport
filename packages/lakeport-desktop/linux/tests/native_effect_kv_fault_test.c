#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <unistd.h>
#include <assert.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <string.h>
static int fault;
static void *test_malloc(size_t n) {if(fault==1){errno=ENOMEM;return NULL;}return malloc(n);}
static void *test_realloc(void *p,size_t n) {if(fault==2){errno=ENOMEM;return NULL;}return realloc(p,n);}
static size_t test_read(void *p,size_t a,size_t b,FILE *f) {if(fault==3){errno=EIO;return 0;}return fread(p,a,b,f);}
static size_t test_write(const void *p,size_t a,size_t b,FILE *f) {if(fault==4){errno=ENOSPC;return 0;}return fwrite(p,a,b,f);}
static int test_close(FILE *f) {int n=fclose(f);if(fault==5){errno=EIO;return EOF;}return n;}
static int test_rename(const char *a,const char *b) {if(fault==6){errno=EACCES;return -1;}if(fault==7){assert(rename(a,b)==0);errno=EIO;return -1;}return rename(a,b);}
#define malloc test_malloc
#define realloc test_realloc
#define fread test_read
#define fwrite test_write
#define fclose test_close
#define rename test_rename
#include "../native_effect_kv.h"
#undef malloc
#undef realloc
#undef fread
#undef fwrite
#undef fclose
#undef rename
int main(int argc,char **argv) {
 assert(argc==2);const char *path=argv[1];LpKvResult r=lp_kv_operate(path,1,"key",3,"old",3);assert(!r.error);free(r.value);
 for(fault=1;fault<=6;fault++) {
  r=lp_kv_operate(path,1,"key",3,"new",3);assert(r.error);free(r.value);
  int saved=fault;fault=0;r=lp_kv_operate(path,0,"key",3,NULL,0);assert(!r.error&&r.found&&r.length==3&&!memcmp(r.value,"old",3));free(r.value);fault=saved;
 }
 fault=3;r=lp_kv_operate(path,0,"key",3,NULL,0);assert(r.error&&!r.found&&!r.value);fault=0;
 for(int child=0;child<2;child++) {
  pid_t pid=fork();assert(pid>=0);
  if(!pid) {for(int j=0;j<30;j++) {char key[40];snprintf(key,sizeof(key),"child%d-key%d",child,j);LpKvResult x=lp_kv_operate(path,1,key,strlen(key),"x",1);if(x.error)_exit(2);free(x.value);} _exit(0);}
 }
 for(int i=0;i<2;i++) {int status;assert(wait(&status)>0);assert(WIFEXITED(status)&&WEXITSTATUS(status)==0);}
 for(int child=0;child<2;child++) for(int j=0;j<30;j++) {char key[40];snprintf(key,sizeof(key),"child%d-key%d",child,j);r=lp_kv_operate(path,0,key,strlen(key),NULL,0);assert(!r.error&&r.found&&r.length==1);free(r.value);}
 puts("KV two concurrent processes retain all 60 independent keys: PASS");
 fault=7;r=lp_kv_operate(path,1,"key",3,"new",3);assert(r.error);fault=0;
 r=lp_kv_operate(path,0,"key",3,NULL,0);assert(!r.error&&r.found&&r.length==3&&!memcmp(r.value,"new",3));free(r.value);
 if(geteuid()!=0) {assert(!chmod(path,0));r=lp_kv_operate(path,0,"key",3,NULL,0);assert(r.error==2&&!r.found);assert(!chmod(path,0600));}
 puts("KV uncertain applied replacement reconciles from disk; denied read never missing: PASS");
 puts("KV allocation/read/quota-write/close/replace failures refuse, pre-replace state retained, read failure never missing: PASS");
}
