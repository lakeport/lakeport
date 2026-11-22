#ifndef LAKEPORT_NATIVE_HTTP_BUFFERED_H
#define LAKEPORT_NATIVE_HTTP_BUFFERED_H
/* Legacy text HTTP: authoritative spans at admission; binary clients use the
 * separately negotiated transport plugin. No prefix-success body truncation. */
#include <fcntl.h>
/* HTTP-only regular-file reader: size checks refer to the opened descriptor,
 * and a bounded lookahead detects growth without trusting an earlier stat. */
static uint8_t *native_http_read_file_bounded(const char *path,size_t limit,size_t *length,bool *exceeded) {
    if(!length || !exceeded || limit>LP_DATA_MAX_BYTES) return NULL;
    *length=0;*exceeded=false;
    int fd=open(path,O_RDONLY|O_NONBLOCK|O_CLOEXEC);if(fd<0)return NULL;
    struct stat st;
    if(fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_size<0) {close(fd);return NULL;}
    if((uint64_t)st.st_size>limit) {*exceeded=true;close(fd);return NULL;}
    uint8_t *bytes=malloc(limit+2u);if(!bytes){close(fd);return NULL;}
    size_t used=0;
    while(used<=limit) {
        ssize_t got=read(fd,bytes+used,limit+1u-used);
        if(got<0 && errno==EINTR)continue;
        if(got<0){free(bytes);close(fd);return NULL;}
        if(!got)break;
        used+=(size_t)got;
    }
    close(fd);
    if(used>limit){*exceeded=true;free(bytes);return NULL;}
    bytes[used]=0;*length=used;return bytes;
}
static void native_http_buffered_error(uint64_t status, const char *message,
                                      uint64_t *out_status, char **out_body, size_t *out_len) {
    *out_status = status; *out_body = strdup(message); *out_len = strlen(message);
}
static bool execute_http_effect_span(HostApp *app, const LpEffectReq *r,
                                     uint64_t *out_status, char **out_body, size_t *out_len) {
    if (!app || !r || !out_status || !out_body || !out_len ||
        (r->op_tag != 1 && r->op_tag != 2) || !r->arg_lengths_known ||
        (r->arg1_len && !r->arg1) || (r->arg2_len && !r->arg2) ||
        r->arg1_len > LP_DATA_MAX_BYTES || r->arg2_len > LP_DATA_MAX_BYTES) return false;
    *out_status = 0; *out_body = NULL; *out_len = 0;
    const char *raw_url = r->arg1 ? r->arg1 : "";
    const char *body = r->arg2 ? r->arg2 : "";
    if (memchr(raw_url, 0, r->arg1_len) ||
        !lp_utf8_valid((const uint8_t *)raw_url, r->arg1_len) ||
        !lp_utf8_valid((const uint8_t *)body, r->arg2_len)) return false;
    if (!r->arg1_len) {
        native_http_buffered_error(400, "{\"ok\":false,\"error\":\"empty_url\"}", out_status, out_body, out_len);
        return *out_body != NULL;
    }
    if (r->arg1_len > LP_DATA_MAX_BYTES || r->arg2_len > LP_DATA_MAX_BYTES) {
        native_http_buffered_error(413, "{\"ok\":false,\"error\":\"request_body_limit\"}", out_status, out_body, out_len);
        return *out_body != NULL;
    }
    char *url = malloc(r->arg1_len + 1);
    if (!url) return false;
    memcpy(url, raw_url, r->arg1_len); url[r->arg1_len] = 0;
    uint8_t *response = NULL; size_t response_len = 0; uint64_t status = 0;
    bool received = false;
    char network_error[128]={0};
    if (!strncmp(url, "file://", 7) || url[0] == '/') {
        const char *fpath = !strncmp(url, "file://", 7) ? url + 7 : url;
        char resolved[PATH_MAX];
        if (url[0] == '/' && access(fpath, R_OK) != 0) {
            int n = snprintf(resolved, sizeof(resolved), "%s%s", app->cfg.exe_dir, fpath);
            if (n < 0 || (size_t)n >= sizeof(resolved)) { free(url); return false; }
            fpath = resolved;
        }
        bool exceeded=false;
        LpByteBuf overhead={0};
        bool sized=lp_codec_encode_effect_resp(1,r->req_id,200,"",0,&overhead);
        size_t body_limit=sized?LP_DATA_MAX_BYTES-overhead.len:0;lp_buf_free(&overhead);
        response=sized?native_http_read_file_bounded(fpath,body_limit,&response_len,&exceeded):NULL;
        if(exceeded) {
            free(url);
            native_http_buffered_error(0,"{\"ok\":false,\"error\":\"response_body_limit\"}",out_status,out_body,out_len);
            return *out_body!=NULL;
        }
        if (!response) {
            free(url);
            native_http_buffered_error(404, "{\"ok\":false,\"error\":\"not_found\"}", out_status, out_body, out_len);
            return *out_body != NULL;
        }
        status = 200; received = true;
    } else if (!strncmp(url, "http://", 7) || !strncmp(url, "https://", 8)) {
        received = gio_http_exchange_limited(r->op_tag == 2 ? "POST" : "GET", url, NULL, 0,
                     (const uint8_t *)body, r->op_tag == 2 ? r->arg2_len : 0,
                     NULL, NULL, LP_DATA_MAX_BYTES, &status, NULL, NULL, &response, &response_len, network_error, sizeof(network_error))
                     && status >= 100 && status < 600;
    }
    free(url);
    if (!received) {
        g_free(response);
        native_http_buffered_error(0, !strcmp(network_error,"response_wire_limit") ?
            "{\"ok\":false,\"error\":\"response_body_limit\"}" :
            "{\"ok\":false,\"error\":\"network_or_scheme_failure\"}", out_status, out_body, out_len);
        return *out_body != NULL;
    }
    if (response_len > LP_DATA_MAX_BYTES || !lp_utf8_valid(response, response_len)) {
        bool large = response_len > LP_DATA_MAX_BYTES; g_free(response);
        native_http_buffered_error(0, large ? "{\"ok\":false,\"error\":\"response_body_limit\"}" :
                                   "{\"ok\":false,\"error\":\"invalid_utf8_response\"}", out_status, out_body, out_len);
        return *out_body != NULL;
    }
    LpByteBuf admission={0};
    bool admitted=lp_codec_encode_effect_resp(1,r->req_id,status,(const char *)response,response_len,&admission);
    lp_buf_free(&admission);
    if(!admitted){g_free(response);native_http_buffered_error(0,"{\"ok\":false,\"error\":\"response_body_limit\"}",out_status,out_body,out_len);return *out_body!=NULL;}
    *out_status = status; *out_body = response ? (char *)response : strdup(""); *out_len = response_len;
    return *out_body != NULL;
}

#endif
