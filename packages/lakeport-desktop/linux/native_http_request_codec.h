#ifndef LAKEPORT_NATIVE_HTTP_REQUEST_CODEC_H
#define LAKEPORT_NATIVE_HTTP_REQUEST_CODEC_H
#include <stdlib.h>
#include <string.h>
#include "lp_native_pure.h"

/* Transport-local WirePack header decoding. Caller must supply a known span.
 * The general codec is unchanged. Limits match the admitted HTTP field budget;
 * decoded strings use their actual size, not the unconsumed encoded suffix. */
typedef enum {
    LP_HTTP_HEADERS_OK,
    LP_HTTP_HEADERS_INVALID,
    LP_HTTP_HEADERS_LIMIT,
    LP_HTTP_HEADERS_UNAVAILABLE
} LpHttpHeaderDecodeResult;

static inline const char *lp_http_request_header_error(LpHttpHeaderDecodeResult result) {
    if(result==LP_HTTP_HEADERS_LIMIT)return "request_header_limit";
    if(result==LP_HTTP_HEADERS_UNAVAILABLE)return "request_header_unavailable";
    return "invalid_http_request_metadata";
}
static inline bool lp_http_request_segment(const char *s,size_t length,size_t *consumed,size_t *decoded) {
    size_t count=0;
    for(size_t i=0;i<length;) {
        unsigned char c=(unsigned char)s[i];
        if(!c)return false;
        if(c=='|'){*consumed=i+1u;*decoded=count;return true;}
        if(c=='\\') {
            if(i+1u>=length || (s[i+1u]!='\\' && s[i+1u]!='p'))return false;
            i+=2u;
        } else i++;
        count++;
    }
    return false;
}
static inline void lp_http_request_segment_copy(char *out,const char *s,size_t consumed) {
    size_t at=0;
    for(size_t i=0;i+1u<consumed;i++) {
        char c=s[i];
        if(c=='\\'){i++;c=s[i]=='p'?'|':'\\';}
        out[at++]=c;
    }
    out[at]=0;
}

static inline LpHttpHeaderDecodeResult lp_http_request_decode_headers(
    const char *encoded,size_t length,LpWireHeader **out,size_t *out_count) {
    if(out)*out=NULL;
    if(out_count)*out_count=0;
    if(!encoded || !out || !out_count)return LP_HTTP_HEADERS_INVALID;
    if(length>65536u)return LP_HTTP_HEADERS_LIMIT;
    if(!length)return LP_HTTP_HEADERS_OK;
    /* Validate the entire shape/budget first. Offsets live on a bounded stack;
     * small requests allocate a small array, not the maximum field capacity. */
    struct Field {size_t offset,key_used,key_length,value_used,value_length;} fields[128];
    size_t count=0,position=0,logical=0;
    while(position<length) {
        if(count==128u)return LP_HTTP_HEADERS_LIMIT;
        struct Field *field=&fields[count];field->offset=position;
        if(!lp_http_request_segment(encoded+position,length-position,&field->key_used,&field->key_length))return LP_HTTP_HEADERS_INVALID;
        position+=field->key_used;
        if(!lp_http_request_segment(encoded+position,length-position,&field->value_used,&field->value_length))return LP_HTTP_HEADERS_INVALID;
        position+=field->value_used;
        if(field->key_length>32764u || field->value_length>32764u-field->key_length || field->key_length+field->value_length+4u>32768u-logical)return LP_HTTP_HEADERS_LIMIT;
        logical+=field->key_length+field->value_length+4u;count++;
    }
    LpWireHeader *headers=(LpWireHeader *)malloc(count*sizeof(*headers));
    if(!headers)return LP_HTTP_HEADERS_UNAVAILABLE;
    for(size_t i=0;i<count;i++) {
        const struct Field *field=&fields[i];
        char *key=(char *)malloc(field->key_length+1u),*value=(char *)malloc(field->value_length+1u);
        if(!key || !value){free(key);free(value);lp_wire_free_headers(headers,i);return LP_HTTP_HEADERS_UNAVAILABLE;}
        lp_http_request_segment_copy(key,encoded+field->offset,field->key_used);
        lp_http_request_segment_copy(value,encoded+field->offset+field->key_used,field->value_used);
        headers[i].key=key;headers[i].val=value;
    }
    *out=headers;*out_count=count;return LP_HTTP_HEADERS_OK;
}
#endif
