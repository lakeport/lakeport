#define _POSIX_C_SOURCE 200809L
#include "../native_effect_kv.h"
#include <assert.h>
static void check(LpKvResult r,unsigned error,int found,const void *v,size_t n) {
    assert(r.error==error);if(!error){assert(r.found==found);assert(r.length==n);if(n)assert(!memcmp(r.value,v,n));}free(r.value);
}
int main(int argc,char **argv) {
    assert(argc==2); const char *p=argv[1];
    const char key[]={0,'k',0,(char)0xc3,(char)0xa9};
    const char value[]={'a',0,'b'};
    check(lp_kv_operate(p,0,key,sizeof(key),NULL,0),0,0,NULL,0);
    check(lp_kv_operate(p,1,key,sizeof(key),value,sizeof(value)),0,0,NULL,0);
    check(lp_kv_operate(p,0,key,sizeof(key),NULL,0),0,1,value,sizeof(value));
    check(lp_kv_operate(p,1,"other",5,"",0),0,0,NULL,0);
    check(lp_kv_operate(p,0,"other",5,NULL,0),0,1,NULL,0);
    check(lp_kv_operate(p,0,key,sizeof(key),NULL,0),0,1,value,sizeof(value));
    size_t n=2*1024*1024;char *large=(char*)malloc(n);assert(large);memset(large,42,n);
    LpKvResult r=lp_kv_operate(p,1,"large",5,large,n);assert(!r.error);free(r.value);
    check(lp_kv_operate(p,0,"large",5,NULL,0),0,1,large,n);free(large);
    check(lp_kv_operate(p,2,key,sizeof(key),NULL,0),0,1,NULL,0);
    check(lp_kv_operate(p,0,key,sizeof(key),NULL,0),0,0,NULL,0);
    FILE *f=fopen(p,"wb");assert(f);assert(fwrite("legacy",1,6,f)==6);assert(!fclose(f));
    check(lp_kv_operate(p,0,"other",5,NULL,0),4,0,NULL,0);
    check(lp_kv_operate(p,1,"other",5,"x",1),4,0,NULL,0);
    char b[7]={0};f=fopen(p,"rb");assert(f);assert(fread(b,1,7,f)==6);assert(!memcmp(b,"legacy",6));assert(!fclose(f));
    puts("native KV binary spans, present-empty, large values, independent operations, strict legacy refusal: PASS");
}
