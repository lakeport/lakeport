#ifndef LAKEPORT_NATIVE_HTTP_BUFFERED_WIN_H
#define LAKEPORT_NATIVE_HTTP_BUFFERED_WIN_H
/* HTTP-only bounded file read. General native FS/KV readers are unchanged. */
static uint8_t *lpw_http_read_file_bounded(const char *path,size_t limit,size_t *length,bool *exceeded) {
    if(!length || !exceeded || limit>LP_DATA_MAX_BYTES)return NULL;
    *length=0;*exceeded=false;
    wchar_t *wide=lpw_utf8_to_wide(path);if(!wide)return NULL;
    HANDLE file=CreateFileW(wide,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
        NULL,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,NULL);free(wide);
    if(file==INVALID_HANDLE_VALUE)return NULL;
    LARGE_INTEGER size;
    if(GetFileType(file)!=FILE_TYPE_DISK || !GetFileSizeEx(file,&size) || size.QuadPart<0){CloseHandle(file);return NULL;}
    if((uint64_t)size.QuadPart>limit){*exceeded=true;CloseHandle(file);return NULL;}
    uint8_t *bytes=(uint8_t *)malloc(limit+2u);if(!bytes){CloseHandle(file);return NULL;}
    size_t used=0;
    while(used<=limit) {
        DWORD got=0;
        if(!ReadFile(file,bytes+used,(DWORD)(limit+1u-used),&got,NULL)){CloseHandle(file);free(bytes);return NULL;}
        if(!got)break;used+=got;
    }
    CloseHandle(file);
    if(used>limit){*exceeded=true;free(bytes);return NULL;}
    bytes[used]=0;*length=used;return bytes;
}
static bool lpw_http_span_error(uint64_t status, const char *message,
                                uint64_t *out_status, char **out_body, size_t *out_len) {
    *out_status = status; *out_body = _strdup(message); *out_len = strlen(message);
    return *out_body != NULL;
}
bool lpw_http_execute_request(const char *exe_dir, const LpEffectReq *r,
                              uint64_t *out_status, char **out_body, size_t *out_len) {
    if (!r || !out_status || !out_body || !out_len || (r->op_tag != 1 && r->op_tag != 2) ||
        !r->arg_lengths_known || (r->arg1_len && !r->arg1) || (r->arg2_len && !r->arg2) ||
        r->arg1_len > LP_DATA_MAX_BYTES || r->arg2_len > LP_DATA_MAX_BYTES) return false;
    *out_status = 0; *out_body = NULL; *out_len = 0;
    const char *arg1 = r->arg1 ? r->arg1 : "", *arg2 = r->arg2 ? r->arg2 : "";
    if (memchr(arg1, 0, r->arg1_len) || !lp_utf8_valid((const uint8_t *)arg1, r->arg1_len) ||
        !lp_utf8_valid((const uint8_t *)arg2, r->arg2_len)) return false;
    if (!r->arg1_len) return lpw_http_span_error(400,"{\"ok\":false,\"error\":\"empty_url\"}",out_status,out_body,out_len);
    if (r->arg1_len > LP_DATA_MAX_BYTES || r->arg2_len > LP_DATA_MAX_BYTES)
        return lpw_http_span_error(413,"{\"ok\":false,\"error\":\"request_body_limit\"}",out_status,out_body,out_len);
    char *url = (char *)malloc(r->arg1_len + 1);
    if (!url) return false;
    memcpy(url, arg1, r->arg1_len); url[r->arg1_len] = 0;
    char *response = NULL; size_t response_len = 0; uint64_t status = 0; bool received = false, body_exceeded=false;
    if (!strncmp(url,"file://",7) || url[0]=='/') {
        const char *fpath = !strncmp(url,"file://",7) ? url+7 : url;
        if(fpath[0]=='/' && fpath[1] && fpath[2]==':') fpath++;
        char resolved[2048];
        if(url[0]=='/' && !lpw_file_readable(fpath)) {
            int n=snprintf(resolved,sizeof(resolved),"%s%s",exe_dir?exe_dir:".",fpath);
            if(n<0 || (size_t)n>=sizeof(resolved)){free(url);return false;}
            for(char *at=resolved;*at;at++)if(*at=='/')*at='\\';fpath=resolved;
        }
        response=(char *)lpw_http_read_file_bounded(fpath,LP_DATA_MAX_BYTES,&response_len,&body_exceeded);
        if(body_exceeded){free(url);return lpw_http_span_error(0,"{\"ok\":false,\"error\":\"response_body_limit\"}",out_status,out_body,out_len);}
        if(!response){free(url);return lpw_http_span_error(404,"{\"ok\":false,\"error\":\"not_found\"}",out_status,out_body,out_len);}
        status=200;received=true;
    } else if(!strncmp(url,"http://",7) || !strncmp(url,"https://",8)) {
        char *fragment=strchr(url,'#');if(fragment)*fragment=0;
        received=http_winhttp(r->op_tag==2,url,arg2,r->arg2_len,&status,&response,&response_len,&body_exceeded);
    }
    free(url);
    if(!received){free(response);return lpw_http_span_error(0,body_exceeded?
        "{\"ok\":false,\"error\":\"response_body_limit\"}":"{\"ok\":false,\"error\":\"network_or_scheme_failure\"}",out_status,out_body,out_len);}
    if(!lpw_response_admit(1,r->req_id,status,response,response_len) || !lp_utf8_valid((const uint8_t *)response,response_len)) {
        bool large=response_len>lpw_response_budget(1,r->req_id,status);free(response);
        return lpw_http_span_error(0,large?"{\"ok\":false,\"error\":\"response_body_limit\"}":"{\"ok\":false,\"error\":\"invalid_utf8_response\"}",out_status,out_body,out_len);
    }
    *out_status=status;*out_body=response;*out_len=response_len;return true;
}


#endif
