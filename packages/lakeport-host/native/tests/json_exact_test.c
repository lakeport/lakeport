#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
static size_t calls, fail_at;
static int short_read, extra_byte;
static size_t tfread(void *p,size_t s,size_t n,FILE *f) { return fread(p,s,short_read && n ? n-1 : n,f); }
static int tfgetc(FILE *f) { return extra_byte ? 1 : fgetc(f); }
static void *tm(size_t n) { return ++calls == fail_at ? NULL : malloc(n); }
static void *tc(size_t n,size_t s) { return ++calls == fail_at ? NULL : calloc(n,s); }
static void *tr(void *p,size_t n) { return ++calls == fail_at ? NULL : realloc(p,n); }
#define fread tfread
#define fgetc tfgetc
#define malloc tm
#define calloc tc
#define realloc tr
#include "../json_mini.c"
#undef fread
#undef fgetc
#undef malloc
#undef calloc
#undef realloc
static JmVal *parse(const char *s) { char e[128]; return jm_parse(s,strlen(s),e,sizeof e); }
int main(int argc,char **argv) {
    (void)argc;
    const char *bad[]={"01","-01","+1","1.",".1","1e","1e+","--1","1+2","1e9999","1e-9999","NaN","Infinity","[1,]","{\"x\":1,}","true false","\"\\uD800\"","\"\\uDC00\"","\"\\uD800\\u0041\"","\"\\u12\"","\"\\x\"","\"\n\"","\"\xC0\x80\"","\"\xED\xA0\x80\"","\"\xF4\x90\x80\x80\"","\"\x80\"","{\"a\":1,\"\\u0061\":2}","{\"x\\u0000y\":1,\"x\\u0000y\":2}","\xEF\xBB\xBF{}"};
    for(size_t i=0;i<sizeof bad/sizeof *bad;i++) assert(!parse(bad[i]));
    const char *good[]={"0","-0","1.25e-2","1E+2","[]","{}","true","false","null","\"\\\"\\\\\\/\\b\\f\\n\\r\\t\"","\"\\uD83D\\uDE00\"","\"e\\u0301\""};
    for(size_t i=0;i<sizeof good/sizeof *good;i++){ JmVal *v=parse(good[i]);assert(v);jm_free(v); }
    JmVal *v=parse("{\"title\\u0000evil\":1,\"title\":2,\"\\uD83D\\uDE00\":\"e\\u0301\"}");
    assert(v && jm_get(v,"title")->num==2 && jm_get_n(v,"title\0evil",10)->num==1);
    assert(v->key_lens[0]==10 && v->key_lens[2]==4 && v->items[2]->str_len==3);jm_free(v);
    char depth[514];for(size_t i=0;i<256;i++)depth[i]='[';for(size_t i=256;i<512;i++)depth[i]=']';depth[512]=0;
    v=parse(depth);assert(v);jm_free(v);depth[256]='0';for(size_t i=257;i<513;i++)depth[i]=']';depth[513]=0;assert(!parse(depth));
    const char *sample="{\"a\":[0,true,false,null,\"a\\u0000b\",{},[],1.5],\"b\":1,\"c\":2,\"d\":3,\"e\":4,\"f\":5,\"g\":6,\"h\":7,\"i\":8}";
    calls=0;v=parse(sample);assert(v);size_t total=calls;jm_free(v);
    for(size_t i=1;i<=total;i++){calls=0;fail_at=i;char e[128];v=jm_parse(sample,strlen(sample),e,sizeof e);assert(!v && e[0]);}fail_at=0;
    for(size_t n=0;n<strlen(sample);n++){char e[128];v=jm_parse(sample,n,e,sizeof e);assert(!v);}
    char e[128];assert(!jm_parse(NULL,0,e,sizeof e));assert(!jm_parse("",SIZE_MAX,e,sizeof e));
    FILE *f=fopen(argv[1],"wb");assert(f);assert(fwrite("a\0b",1,3,f)==3);assert(!fclose(f));size_t n=99;char *b=jm_read_file(argv[1],&n);assert(b && n==3 && !memcmp(b,"a\0b",3));free(b);
    short_read=1;assert(!jm_read_file(argv[1],&n) && n==0);short_read=0;
    extra_byte=1;assert(!jm_read_file(argv[1],&n) && n==0);extra_byte=0;
    calls=0;fail_at=1;b=jm_read_file(argv[1],&n);assert(!b && n==0);fail_at=0;remove(argv[1]);
    printf("PASS strict JSON, boundaries, exact keys, file reads; %zu allocation failure points\n",total);
    return 0;
}
