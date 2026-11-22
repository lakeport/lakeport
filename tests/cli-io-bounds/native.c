/* Actual production implementation + real Lean runtime, no mirrored parser. */
#include "../../packages/lakeport-cli/c/cli_ffi.c"
#include <assert.h>
#include <sys/wait.h>
extern void lean_initialize_runtime_module(void);
static void ok(lean_object *r) { assert(lean_io_result_is_ok(r)); lean_dec(r); }
static void bad(lean_object *r) { assert(!lean_io_result_is_ok(r)); lean_dec(r); }
static lean_object *str(const char *s) { return lean_mk_string(s); }
static void framing(const char *r, bool expected) {
 int f[2]; assert(!socketpair(AF_UNIX, SOCK_STREAM, 0, f));
 assert(write(f[0],r,strlen(r))==(ssize_t)strlen(r)); shutdown(f[0],SHUT_WR);
 size_t n,h; char *p=read_full_http_request(f[1],&n,&h);
 assert((p!=NULL)==expected); if(p) {assert(n==h+4+3);free(p);} close(f[0]);close(f[1]);
}
static void server_request(const char *request,const char *root,int expected) {
 int f[2];assert(!socketpair(AF_UNIX,SOCK_STREAM,0,f));
 assert(write(f[0],request,strlen(request))==(ssize_t)strlen(request));shutdown(f[0],SHUT_WR);
 int dummy[64];size_t ns=0;handle_http_client(f[1],root,false,dummy,&ns,NULL,NULL,NULL);
 char reply[1024]={0};assert(read(f[0],reply,sizeof(reply)-1)>0);int code=0;assert(sscanf(reply,"HTTP/1.1 %d",&code)==1);assert(code==expected);close(f[0]);
}
static void client_case(const char *path,const char *method,const char *response,bool success) {
 int fd=socket(AF_INET,SOCK_STREAM,0);assert(fd>=0);struct sockaddr_in a={.sin_family=AF_INET,.sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
 assert(!bind(fd,(void*)&a,sizeof(a)));socklen_t al=sizeof(a);assert(!getsockname(fd,(void*)&a,&al));assert(!listen(fd,1));
 pid_t pid=fork();assert(pid>=0);if(!pid){int c=accept(fd,NULL,NULL);assert(c>=0);str_buf b={0};char x[4096];
 while(!b.data||!strstr(b.data,"\r\n\r\n")){ssize_t n=read(c,x,sizeof(x));assert(n>0);sb_append(&b,x,(size_t)n);}
 assert(!memcmp(b.data,method,strlen(method)));assert(!memcmp(b.data+strlen(method)+1,path,strlen(path)));
 assert(strstr(b.data,"HTTP/1.1\r\nHost: 127.0.0.1:"));free(b.data);assert(write(c,response,strlen(response))==(ssize_t)strlen(response));close(c);close(fd);_exit(0);}
 lean_object *h=str("127.0.0.1"),*m=str(method),*p=str(path),*e=str("");lean_object *r=lp_http_request_raw(h,ntohs(a.sin_port),m,p,e,e,3000,lean_box(0));if(success)ok(r);else bad(r);lean_dec(h);lean_dec(m);lean_dec(p);lean_dec(e);close(fd);int st;waitpid(pid,&st,0);assert(WIFEXITED(st)&&!WEXITSTATUS(st));
}
static char callback_result[512];
static lean_object *callback(lean_object *arg, lean_object *world) {
 (void)world; lean_dec(arg); return lean_io_result_mk_ok(str(callback_result));
}
static void callback_case(size_t ctlen, int expected) {
 strcpy(callback_result,"200\n");memset(callback_result+4,'c',ctlen);strcpy(callback_result+4+ctlen,"\nbody");
 int f[2];assert(!socketpair(AF_UNIX,SOCK_STREAM,0,f));const char *q="GET /_lakeport/test HTTP/1.1\r\n\r\n";
 assert(write(f[0],q,strlen(q))==(ssize_t)strlen(q));shutdown(f[0],SHUT_WR);
 lean_object *cb=lean_alloc_closure((void*)callback,2,0);int ds[64];size_t ns=0;
 handle_http_client(f[1],".",false,ds,&ns,NULL,NULL,cb);lean_dec(cb);
 char r[2048]={0};assert(read(f[0],r,sizeof(r)-1)>0);int code;assert(sscanf(r,"HTTP/1.1 %d",&code)==1&&code==expected);close(f[0]);
}
int main(void){lean_initialize_runtime_module();signal(SIGPIPE,SIG_IGN);
 /* Text-only C APIs must reject a Lean string containing a valid C prefix plus
  * NUL and suffix. Binary bodies remain length-aware in the implementation. */
 const char raw_nul[] = "base.zip\0suffix";
 lean_object *nul = lean_mk_string_from_bytes(raw_nul, sizeof(raw_nul) - 1);
 lean_object *normal = str("base.zip"), *none = str("");
 bad(lp_sha256_file(nul,lean_box(0))); bad(lp_file_mtime_ns(nul,lean_box(0)));
 bad(lp_is_symlink(nul,lean_box(0))); bad(lp_readlink(nul,lean_box(0)));
 bad(lp_disk_free_bytes(nul,lean_box(0))); bad(lp_zip_read_entries(nul,lean_box(0)));
 bad(lp_zip_extract_entry(normal,nul,lean_box(0)));
 bad(lp_zip_build_apk(normal,nul,none,lean_box(0)));
 bad(lp_zip_build_apk(normal,normal,nul,lean_box(0)));
 bad(lp_http_request_raw(nul,1,normal,normal,none,none,1,lean_box(0)));
 bad(lp_http_request_raw(normal,1,nul,normal,none,none,1,lean_box(0)));
 bad(lp_http_request_raw(normal,1,normal,nul,none,none,1,lean_box(0)));
 bad(lp_http_request_raw(normal,1,normal,normal,nul,none,1,lean_box(0)));
 bad(lp_http_serve(nul,normal,0,lean_box(0)));
 bad(lp_hmr_dev_serve(normal,normal,0,0,1,nul,NULL,lean_box(0)));
 bad(lp_dev_serve_ext(normal,normal,0,0,0,1,nul,NULL,NULL,NULL,lean_box(0)));
 lean_dec(nul);lean_dec(normal);lean_dec(none);

 framing("POST / HTTP/1.1\r\nContent-Length: 3\r\n\r\nabcTRAIL",true);
 framing("POST / HTTP/1.1\r\nContent-Length: 3\r\n\r\nab",false);
 framing("POST / HTTP/1.1\r\nContent-Length: 3x\r\n\r\nabc",false);
 framing("POST / HTTP/1.1\r\nContent-Length: 3\r\nContent-Length: 3\r\n\r\nabc",false);
 framing("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",false);
 callback_case(127,200);callback_case(128,200);callback_case(400,200);
 str_buf b={0};sb_append(&b,"abc",3);assert(!b.failed&&!strcmp(b.data,"abc"));sb_append(&b,"x",SIZE_MAX);assert(b.failed&&b.len==3);free(b.data);
 char target[6000];memset(target,'a',sizeof(target));target[0]='/';target[sizeof(target)-1]=0;
 char request[6200];snprintf(request,sizeof(request),"GET %s HTTP/1.1\r\n\r\n",target);server_request(request,".",400);
 char root[5000];memset(root,'r',sizeof(root)-1);root[sizeof(root)-1]=0;server_request("GET / HTTP/1.1\r\n\r\n",root,400);
 client_case(target,"GET","HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc",true);
 client_case("/","GET","HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nab",false);
 client_case("/","GET","HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\n",false);
 client_case("/","GET","HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",false);
 char method[5000];memset(method,'M',sizeof(method)-1);method[sizeof(method)-1]=0;client_case("/",method,"HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n",true);
 char linktarget[4000];memset(linktarget,'s',sizeof(linktarget)-1);linktarget[sizeof(linktarget)-1]=0;assert(!symlink(linktarget,"full-link"));lean_object *lp=str("full-link");lean_object *lr=lp_readlink(lp,lean_box(0));assert(lean_io_result_is_ok(lr));assert(!strcmp(lean_string_cstr(lean_io_result_get_value(lr)),linktarget));lean_dec(lr);lean_dec(lp);unlink("full-link");
 /* Independent Python zipfile fixture; mutated CD/LH fields must be refused. */
 size_t zlen;uint8_t *z=slurp_file("base.zip",&zlen);assert(z);uint16_t count;uint32_t co,cs;assert(find_eocd(z,zlen,&count,&co,&cs));
 for(size_t i=0;i<46;i++){uint8_t saved=z[co+i];z[co+i]=255;if(i==28||i==29||i==42||i==43||i==44||i==45)assert(!find_eocd(z,zlen,&count,&co,&cs));z[co+i]=saved;}free(z);
 lean_object *base=str("base.zip"),*out=str("out.zip"),*spec=str("DEFLATE\tempty\tempty");ok(lp_zip_build_apk(base,out,spec,lean_box(0)));lean_dec(spec);lean_object *entry=str("empty");ok(lp_zip_extract_entry(out,entry,lean_box(0)));lean_dec(entry);spec=str("STORE\textra\tempty");ok(lp_zip_build_apk(base,out,spec,lean_box(0)));lean_dec(spec);
 spec=str("UNKNOWN\textra\tempty");bad(lp_zip_build_apk(base,out,spec,lean_box(0)));lean_dec(spec);
 char *longspec=malloc(66000);strcpy(longspec,"STORE\t");memset(longspec+6,'x',65536);strcpy(longspec+65542,"\tempty");spec=str(longspec);bad(lp_zip_build_apk(base,out,spec,lean_box(0)));lean_dec(spec);free(longspec);
 lean_object *full=str("/dev/full"),*empty=str("");bad(lp_zip_build_apk(base,full,empty,lean_box(0)));lean_dec(full);lean_dec(empty);lean_dec(base);lean_dec(out);
 puts("PASS native CLI IO bounds");return 0;}
