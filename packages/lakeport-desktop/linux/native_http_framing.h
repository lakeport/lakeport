#ifndef LAKEPORT_NATIVE_HTTP_FRAMING_H
#define LAKEPORT_NATIVE_HTTP_FRAMING_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
/* Bounded HTTP/1 token/number/line syntax only. Native IO and caller policy
 * remain separate; this is not a proof of all HTTP protocol conformance. */
static inline bool lp_http1_token(unsigned char c) {
    return (c>='0'&&c<='9')||(c>='a'&&c<='z')||(c>='A'&&c<='Z')||
        (c && strchr("!#$%&'*+-.^_`|~",c)!=NULL);
}
static inline bool lp_http1_line(const char *s,size_t n,size_t *length) {
    if(!s||!n||s[n-1]!='\n')return false;
    n--;if(n&&s[n-1]=='\r')n--;
    if(memchr(s,0,n))return false;
    *length=n;return true;
}
static inline bool lp_http1_decimal(const char *s,size_t n,uint64_t *value) {
    if(!s||!n)return false;
    uint64_t v=0;
    for(size_t i=0;i<n;i++) {
        unsigned char c=(unsigned char)s[i];
        if(c<'0'||c>'9'||v>(UINT64_MAX-(c-'0'))/10u)return false;
        v=v*10u+(c-'0');
    }
    *value=v;return true;
}
static inline bool lp_http1_status(const char *s,size_t n,uint64_t *status) {
    if(!s||n<12||(memcmp(s,"HTTP/1.1 ",9)&&memcmp(s,"HTTP/1.0 ",9)))return false;
    if(n>12&&s[12]!=' ')return false;
    if(s[9]<'1'||s[9]>'5'||s[10]<'0'||s[10]>'9'||s[11]<'0'||s[11]>'9')return false;
    for(size_t i=12;i<n;i++)if(((unsigned char)s[i]<32u && s[i]!='\t')||(unsigned char)s[i]==127u)return false;
    *status=(uint64_t)(s[9]-'0')*100u+(uint64_t)(s[10]-'0')*10u+(uint64_t)(s[11]-'0');return true;
}
static inline bool lp_http1_field(const char *s,size_t n,size_t *colon) {
    if(!s||!n)return false;
    size_t i=0;while(i<n && s[i]!=':'){if(!lp_http1_token((unsigned char)s[i]))return false;i++;}
    if(!i||i==n)return false;
    *colon=i;
    for(i++;i<n;i++)if(((unsigned char)s[i]<32u && s[i]!='\t')||(unsigned char)s[i]==127u)return false;
    return true;
}
static inline int lp_http1_hex(unsigned char c) {
    if(c>='0'&&c<='9')return c-'0';
    if(c>='a'&&c<='f')return c-'a'+10;
    if(c>='A'&&c<='F')return c-'A'+10;
    return -1;
}
static inline void lp_http1_ows(const char *s,size_t n,size_t *at) {
    while(*at<n&&(s[*at]==' '||s[*at]=='\t'))(*at)++;
}
static inline bool lp_http1_chunk(const char *s,size_t n,uint64_t *size) {
    if(!s||!n)return false;
    uint64_t value=0;size_t at=0;
    while(at<n) {
        int digit=lp_http1_hex((unsigned char)s[at]);if(digit<0)break;
        if(value>(UINT64_MAX-(unsigned)digit)/16u)return false;
        value=value*16u+(unsigned)digit;at++;
    }
    if(!at)return false;
    while(at<n) {
        lp_http1_ows(s,n,&at);if(at==n)break;
        if(s[at++]!=';')return false;
        lp_http1_ows(s,n,&at);size_t start=at;
        while(at<n&&lp_http1_token((unsigned char)s[at]))at++;
        if(at==start)return false;
        lp_http1_ows(s,n,&at);
        if(at<n&&s[at]=='=') {
            at++;lp_http1_ows(s,n,&at);if(at==n)return false;
            if(s[at]=='"') {
                at++;bool closed=false;
                while(at<n) {
                    unsigned char c=(unsigned char)s[at++];
                    if(c=='"'){closed=true;break;}
                    if(c=='\\'){if(at==n)return false;c=(unsigned char)s[at++];}
                    if((c<32u&&c!='\t')||c==127u)return false;
                }
                if(!closed)return false;
            } else {
                start=at;while(at<n&&lp_http1_token((unsigned char)s[at]))at++;
                if(at==start)return false;
            }
        }
    }
    *size=value;return true;
}

/* Caller-supplied request metadata budget, distinct from generated headers and
 * the LP2/body budget. No IO/allocation; invalid framing is never silently sent. */
typedef struct {size_t count,bytes;bool host_seen;} LpHttpRequestFields;
static inline bool lp_http1_name_is(const char *name,size_t n,const char *word) {
    size_t i=0;for(;i<n&&word[i];i++){unsigned char c=(unsigned char)name[i];if(c>='A'&&c<='Z')c=(unsigned char)(c+('a'-'A'));if(c!=(unsigned char)word[i])return false;}return i==n&&!word[i];
}
static inline bool lp_http1_request_method(const char *method,size_t n) {
    if(!method||!n)return false;
    for(size_t i=0;i<n;i++)if(!lp_http1_token((unsigned char)method[i]))return false;
    return true;
}
static inline bool lp_http1_request_field(LpHttpRequestFields *state,const char *key,size_t kn,const char *value,size_t vn,uint64_t body_length) {
    if(!state||!key||!kn||(!value&&vn)||state->count>=128u||state->bytes>32768u||kn>32764u||vn>32764u-kn)return false;
    if(!value)value="";
    size_t bytes=kn+vn+4u;if(bytes>32768u-state->bytes)return false;
    for(size_t i=0;i<kn;i++)if(!lp_http1_token((unsigned char)key[i]))return false;
    for(size_t i=0;i<vn;i++){unsigned char c=(unsigned char)value[i];if((c<32u&&c!='\t')||c==127u)return false;}
    if(lp_http1_name_is(key,kn,"transfer-encoding"))return false; /* no request chunk encoder in this interface */
    if(lp_http1_name_is(key,kn,"host")){if(state->host_seen)return false;}
    if(lp_http1_name_is(key,kn,"content-length")){
        size_t start=0,end=vn;while(start<end&&(value[start]==' '||value[start]=='\t'))start++;
        while(end>start&&(value[end-1]==' '||value[end-1]=='\t'))end--;
        uint64_t declared=0;if(!lp_http1_decimal(value+start,end-start,&declared)||declared!=body_length)return false;
    }
    if(lp_http1_name_is(key,kn,"host"))state->host_seen=true;
    state->count++;state->bytes+=bytes;return true;
}
#endif
