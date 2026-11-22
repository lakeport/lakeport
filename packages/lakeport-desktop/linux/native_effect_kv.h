#ifndef LP_NATIVE_EFFECT_KV_H
#define LP_NATIVE_EFFECT_KV_H
/* One versioned binary snapshot engine. No resident cache, legacy conversion,
 * or fallback. A failed replacement has unknown external outcome; reread next time.
 * Caller owns returned value. Error numbers are EffectError tags. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <limits.h>
#ifdef _WIN32
#include <windows.h>
#include <io.h>
#else
#include <unistd.h>
#include <fcntl.h>
#include <sys/file.h>
#endif
#ifndef LP_KV_RESULT_DEFINED
#define LP_KV_RESULT_DEFINED
typedef struct { unsigned error; int found; unsigned char *value; size_t length; } LpKvResult;
#endif
static unsigned lp_kv_errno(void) {
    return errno==EACCES || errno==EPERM ? 2u : errno==ENOMEM || errno==ENOSPC ? 3u : 4u;
}
static int lp_kv_u32(FILE *f, uint32_t *n, int write_mode) {
    unsigned char b[4];
    if(write_mode) { for(unsigned i=0;i<4;i++) b[i]=(unsigned char)(*n>>(8*i)); return fwrite(b,1,4,f)==4; }
    if(fread(b,1,4,f)!=4) return 0;
    *n=(uint32_t)b[0]|((uint32_t)b[1]<<8)|((uint32_t)b[2]<<16)|((uint32_t)b[3]<<24); return 1;
}
/* op 0 get, 1 set, 2 delete. Bounds are format bounds, checked before narrowing. */
static LpKvResult lp_kv_operate(const char *path, unsigned op, const void *key, size_t kn, const void *val, size_t vn) {
    LpKvResult r={0,0,NULL,0}; FILE *in=NULL,*out=NULL; char *lockpath=NULL,*tmp=NULL;
    unsigned char *data=NULL; size_t used=0,cap=0; int replaced=0, staged=0;
#ifdef _WIN32
    HANDLE lock=INVALID_HANDLE_VALUE; OVERLAPPED ov={0}; wchar_t *wp=NULL,*wl=NULL,*wt=NULL;
#else
    int lock=-1;
#endif
    if(!path || !*path) { r.error=1; return r; }
    if(op>2 || kn>UINT32_MAX || vn>UINT32_MAX || (kn&&!key) || (vn&&!val)) {r.error=3;return r;}
    size_t pn=strlen(path); if(pn>SIZE_MAX-40) {r.error=3;return r;}
    lockpath=(char*)malloc(pn+6); tmp=(char*)calloc(pn+40,1);
    if(!lockpath || !tmp) {r.error=3;goto done;}
    memcpy(lockpath,path,pn); memcpy(lockpath+pn,".lock",6);
#ifdef _WIN32
    if(pn>INT_MAX-40) {r.error=3;goto done;}
    int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0);
    if(!count) {r.error=4;goto done;}
    wp=(wchar_t*)malloc((size_t)count*sizeof(wchar_t)); wl=(wchar_t*)malloc(((size_t)count+6)*sizeof(wchar_t)); wt=(wchar_t*)malloc(((size_t)count+40)*sizeof(wchar_t));
    if(!wp||!wl||!wt) {r.error=3;goto done;}
    MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,wp,count);
    wcscpy(wl,wp); wcscat(wl,L".lock"); wcscpy(wt,wp); wcscat(wt,L".pending");
    lock=CreateFileW(wl,GENERIC_READ|GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,NULL,OPEN_ALWAYS,FILE_ATTRIBUTE_NORMAL,NULL);
    if(lock==INVALID_HANDLE_VALUE || !LockFileEx(lock,LOCKFILE_EXCLUSIVE_LOCK,0,1,0,&ov)) {r.error=4;goto done;}
    in=_wfopen(wp,L"rb");
#else
    lock=open(lockpath,O_CREAT|O_RDWR,0600); if(lock<0 || flock(lock,LOCK_EX)) {r.error=lp_kv_errno();goto done;}
    in=fopen(path,"rb");
#endif
    if(!in && errno!=ENOENT) {r.error=lp_kv_errno();goto done;}
    if(in) {
        unsigned char magic[8]; if(fread(magic,1,8,in)!=8 || memcmp(magic,"LPKV\1\0\0\0",8)) {r.error=4;goto done;}
        for(;;) {
            int c=fgetc(in); if(c==EOF) {if(ferror(in)) r.error=4;break;} if(ungetc(c,in)==EOF) {r.error=4;break;}
            uint32_t a,b; if(!lp_kv_u32(in,&a,0)||!lp_kv_u32(in,&b,0)) {r.error=4;break;}
            size_t n=(size_t)a+(size_t)b; if(n<(size_t)a || n>SIZE_MAX-8 || used>SIZE_MAX-n-8) {r.error=3;break;}
            size_t need=used+n+8; if(need>cap) {unsigned char *p=(unsigned char*)realloc(data,need);if(!p){r.error=3;break;}data=p;cap=need;}
            memcpy(data+used,&a,4);memcpy(data+used+4,&b,4);
            if(fread(data+used+8,1,n,in)!=n) {r.error=4;break;}
            used=need;
        }
        if(fclose(in)) r.error=4;
        in=NULL; if(r.error) goto done;
    }
    if(op) {
#ifdef _WIN32
        HANDLE stage=CreateFileW(wt,GENERIC_WRITE,0,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
        if(stage!=INVALID_HANDLE_VALUE) {staged=1;int fd=_open_osfhandle((intptr_t)stage,0);if(fd>=0) {out=_fdopen(fd,"wb");if(!out)_close(fd);} else CloseHandle(stage);}
#else
        snprintf(tmp,pn+40,"%s.pending.XXXXXX",path); int fd=mkstemp(tmp);
        if(fd>=0) {staged=1;out=fdopen(fd,"wb");if(!out) close(fd);}
#endif
        if(!out) {r.error=lp_kv_errno();goto done;}
        if(fwrite("LPKV\1\0\0\0",1,8,out)!=8) {r.error=lp_kv_errno();goto done;}
    }
    for(size_t p=0;p<used;) {
        uint32_t a,b;memcpy(&a,data+p,4);memcpy(&b,data+p+4,4);unsigned char *k=data+p+8,*v=k+a;
        for(size_t q=0;q<p;) {
            uint32_t qa,qb;memcpy(&qa,data+q,4);memcpy(&qb,data+q+4,4);
            if(qa==a && (!a || !memcmp(data+q+8,k,a))) {r.error=4;goto done;}
            q+=8+(size_t)qa+qb;
        }
        int match=a==kn && (!kn || !memcmp(k,key,kn));
        if(match) {
            if(r.found) {r.error=4;goto done;}
            r.found=1;
            if(!op) {r.value=(unsigned char*)malloc(b?b:1);if(!r.value){r.error=3;goto done;}memcpy(r.value,v,b);r.length=b;}
        } else if(op && (!lp_kv_u32(out,&a,1)||!lp_kv_u32(out,&b,1)||fwrite(k,1,a,out)!=a||fwrite(v,1,b,out)!=b)) {r.error=lp_kv_errno();goto done;}
        p+=8+(size_t)a+b;
    }
    if(op==1) {uint32_t a=(uint32_t)kn,b=(uint32_t)vn;if(!lp_kv_u32(out,&a,1)||!lp_kv_u32(out,&b,1)||(kn&&fwrite(key,1,kn,out)!=kn)||(vn&&fwrite(val,1,vn,out)!=vn)){r.error=lp_kv_errno();goto done;}}
    if(out) {
        if(fflush(out)) {r.error=lp_kv_errno();goto done;}
#ifdef _WIN32
        if(_commit(_fileno(out))) {r.error=4;goto done;}
#else
        if(fsync(fileno(out))) {r.error=lp_kv_errno();goto done;}
#endif
        if(fclose(out)) {out=NULL;r.error=4;goto done;}out=NULL;
#ifdef _WIN32
        if(!MoveFileExW(wt,wp,MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) {r.error=4;goto done;}
#else
        if(rename(tmp,path)) {r.error=lp_kv_errno();goto done;}
#endif
        replaced=1;
    }
done:
    if(in && fclose(in)) r.error=4;
    if(out && fclose(out)) r.error=4;
#ifdef _WIN32
    if(staged && !replaced && wt) DeleteFileW(wt);
    if(lock!=INVALID_HANDLE_VALUE) {UnlockFileEx(lock,0,1,0,&ov);CloseHandle(lock);} free(wp);free(wl);free(wt);
#else
    if(staged && !replaced && tmp && *tmp) unlink(tmp);
    if(lock>=0) {flock(lock,LOCK_UN);close(lock);}
#endif
    free(lockpath);free(tmp);free(data);if(r.error){free(r.value);r.value=NULL;r.length=0;r.found=0;}return r;
}
#endif
