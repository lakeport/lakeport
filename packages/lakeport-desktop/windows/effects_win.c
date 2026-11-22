/*
 * Lakeport Desktop (Windows) — LakeportEffects host executors. See effects_win.h.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define _CRT_SECURE_NO_WARNINGS 1

#include <windows.h>
#include <winhttp.h>

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "effects_win.h"
#include "lp_native_pure.h"

/* ==============================================================================================
 * UTF-8 / UTF-16 & file helpers
 * ============================================================================================== */

wchar_t *lpw_utf8_to_wide(const char *s) {
    if (!s) s = "";
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (n <= 0) {
        wchar_t *e = (wchar_t *)calloc(1, sizeof(wchar_t));
        return e;
    }
    wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
    if (!w) return (wchar_t *)calloc(1, sizeof(wchar_t));
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
    return w;
}

char *lpw_wide_to_utf8(const wchar_t *s) {
    if (!s) s = L"";
    int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
    if (n <= 0) return (char *)calloc(1, 1);
    char *u = (char *)malloc((size_t)n);
    if (!u) return (char *)calloc(1, 1);
    WideCharToMultiByte(CP_UTF8, 0, s, -1, u, n, NULL, NULL);
    return u;
}

uint8_t *lpw_read_file(const char *utf8_path, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!utf8_path || !*utf8_path) return NULL;
    wchar_t *wp = lpw_utf8_to_wide(utf8_path);
    HANDLE h = CreateFileW(wp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    free(wp);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    LARGE_INTEGER sz;
    if (!GetFileSizeEx(h, &sz) || sz.QuadPart < 0 || sz.QuadPart > (LONGLONG)0x7FFFFFFF) {
        CloseHandle(h);
        return NULL;
    }
    size_t len = (size_t)sz.QuadPart;
    uint8_t *buf = (uint8_t *)malloc(len + 1);
    if (!buf) {
        CloseHandle(h);
        return NULL;
    }
    size_t got = 0;
    while (got < len) {
        DWORD rd = 0;
        DWORD want = (DWORD)((len - got) > 0x10000000u ? 0x10000000u : (len - got));
        if (!ReadFile(h, buf + got, want, &rd, NULL) || rd == 0) break;
        got += rd;
    }
    CloseHandle(h);
    buf[got] = '\0';
    if (out_len) *out_len = got;
    return buf;
}

bool lpw_write_file(const char *utf8_path, const uint8_t *data, size_t len) {
    wchar_t *wp = lpw_utf8_to_wide(utf8_path);
    HANDLE h = CreateFileW(wp, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    free(wp);
    if (h == INVALID_HANDLE_VALUE) return false;
    size_t put = 0;
    bool ok = true;
    while (put < len) {
        DWORD wr = 0;
        DWORD want = (DWORD)((len - put) > 0x10000000u ? 0x10000000u : (len - put));
        if (!WriteFile(h, data + put, want, &wr, NULL) || wr == 0) {
            ok = false;
            break;
        }
        put += wr;
    }
    if (ok) FlushFileBuffers(h);
    CloseHandle(h);
    return ok;
}

bool lpw_file_readable(const char *utf8_path) {
    wchar_t *wp = lpw_utf8_to_wide(utf8_path);
    DWORD attr = GetFileAttributesW(wp);
    free(wp);
    return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

void lpw_ensure_dir_tree(const char *utf8_dir) {
    if (!utf8_dir || !*utf8_dir) return;
    wchar_t *w = lpw_utf8_to_wide(utf8_dir);
    size_t n = wcslen(w);
    for (size_t i = 0; i < n; i++) if (w[i] == L'/') w[i] = L'\\';
    for (size_t i = 1; i < n; i++) {
        if (w[i] == L'\\' && w[i - 1] != L':') {
            w[i] = 0;
            CreateDirectoryW(w, NULL);
            w[i] = L'\\';
        }
    }
    CreateDirectoryW(w, NULL);
    free(w);
}

/* The codec uses fixed u32 blob lengths. Encoding the empty completion gives
 * its exact envelope cost, including the actual natural widths. */
static size_t lpw_response_budget(uint64_t tag,uint64_t id,uint64_t code) {
    LpByteBuf b={0};
    bool ok=lp_codec_encode_effect_resp(tag,id,code,"",0,&b);
    size_t n=ok && b.len<=LP_DATA_MAX_BYTES?LP_DATA_MAX_BYTES-b.len:0;
    lp_buf_free(&b);return n;
}
static bool lpw_response_admit(uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n) {
    LpByteBuf b={0};bool ok=lp_codec_encode_effect_resp(tag,id,code,p,n,&b);
    lp_buf_free(&b);return ok;
}
/* ==============================================================================================
 * JSON KV store
 * ============================================================================================== */

typedef struct {char *data;size_t len,cap;} SBuf;
static bool sb_put(SBuf *b,const char *s,size_t n) {
    if(n>SIZE_MAX-b->len-1) return false;
    size_t need=b->len+n+1;
    if(need>b->cap) {char *p=(char*)realloc(b->data,need);if(!p)return false;b->data=p;b->cap=need;}
    if(n) memcpy(b->data+b->len,s,n);
    b->len+=n;b->data[b->len]=0;return true;
}
#include "../linux/native_effect_kv.h"
void lpw_kv_open(LpwKvStore *kv, const char *app) {
    kv->file_path=NULL;
    if(!app || !*app || strpbrk(app,"<>:\"/\\|?*") || !strcmp(app,".") || !strcmp(app,"..")) return;
    const char *dir=getenv("LAKEPORT_KV_DIR"); char *owned=NULL;
    if(!dir) {
        DWORD n=GetEnvironmentVariableW(L"LOCALAPPDATA",NULL,0);
        if(!n) return;
        wchar_t *w=(wchar_t*)malloc((size_t)n*sizeof(wchar_t)); if(!w) return;
        if(!GetEnvironmentVariableW(L"LOCALAPPDATA",w,n)) {free(w);return;}
        int bytes=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w,-1,NULL,0,NULL,NULL);
        if(bytes>0) {owned=(char*)malloc((size_t)bytes+14);if(owned){WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,w,-1,owned,bytes,NULL,NULL);strcat(owned,"\\Lakeport\\kv");}}
        free(w);dir=owned;
    }
    if(dir && *dir) {
        size_t dn=strlen(dir),an=strlen(app);
        if(dn<SIZE_MAX-an-8) {kv->file_path=(char*)malloc(dn+an+8);if(kv->file_path) {snprintf(kv->file_path,dn+an+8,"%s\\%s.json",dir,app);lpw_ensure_dir_tree(dir);}}
    }
    free(owned);
}
LpKvResult lpw_kv_effect(LpwKvStore *kv,unsigned op,const void *key,size_t kn,const void *value,size_t vn) {
    return lp_kv_operate(kv->file_path,op,key,kn,value,vn);
}
void lpw_kv_free(LpwKvStore *kv) {free(kv->file_path);kv->file_path=NULL;}

/* ==============================================================================================
 * HTTP (file:// + '/'-relative assets + WinHTTP + deterministic offline fallback)
 * ============================================================================================== */

#include "../linux/native_http_framing.h"
#include "../linux/native_http_request_codec.h"

static bool lpw_http_request_metadata(const char *method,const LpWireHeader *headers,size_t count,size_t body_length) {
    if(!method || !lp_http1_request_method(method,strlen(method)) || count>128u || (count&&!headers))return false;
    LpHttpRequestFields state={0};
    for(size_t i=0;i<count;i++) {
        const char *key=headers[i].key,*value=headers[i].val;
        if(!key||!value)return false;
        size_t kn=strlen(key),vn=strlen(value);
        if(!lp_utf8_valid((const uint8_t *)value,vn) || !lp_http1_request_field(&state,key,kn,value,vn,body_length))return false;
    }
    return true;
}

typedef struct {bool has_length;uint64_t length;} LpwHttpFraming;
static bool lpw_http_response_headers(HINTERNET request,LpWireHeader **out_headers,size_t *out_count,bool *out_sse,LpwHttpFraming *framing);
static bool lpw_http_header_policy(HINTERNET request) {
    DWORD maximum=32768u,interim=16u;
    return WinHttpSetOption(request,WINHTTP_OPTION_MAX_RESPONSE_HEADER_SIZE,&maximum,sizeof(maximum)) &&
           WinHttpSetOption(request,WINHTTP_OPTION_MAX_HTTP_STATUS_CONTINUE,&interim,sizeof(interim));
}

static bool http_winhttp(bool is_post, const char *url, const char *req_body, size_t req_body_len, uint64_t *out_status, char **out_body, size_t *out_len, bool *body_exceeded) {
    bool ok = false;
    *body_exceeded=false;
    wchar_t *wurl = lpw_utf8_to_wide(url);
    URL_COMPONENTS uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    uc.lpszHostName = host;
    uc.dwHostNameLength = (DWORD)(sizeof(host) / sizeof(host[0]));
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = (DWORD)(sizeof(path) / sizeof(path[0]));
    wchar_t extra[2048] = {0};
    uc.lpszExtraInfo = extra;
    uc.dwExtraInfoLength = (DWORD)(sizeof(extra) / sizeof(extra[0]));
    HINTERNET ses = NULL, con = NULL, req = NULL;
    if (!WinHttpCrackUrl(wurl, 0, 0, &uc)) goto done;

    ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                      WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) {
        ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                          WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    }
    if (!ses) goto done;
    /* Same 3 s budget as the Linux curl --max-time 3 path */
    WinHttpSetTimeouts(ses, 3000, 3000, 3000, 3000);
    con = WinHttpConnect(ses, host, uc.nPort, 0);
    if (!con) goto done;
    wchar_t full_path[4096];
    full_path[0] = 0;
    wcsncat(full_path, path[0] ? path : L"/", 2047);
    wcsncat(full_path, extra, 2047);
    req = WinHttpOpenRequest(con, is_post ? L"POST" : L"GET", full_path, NULL, WINHTTP_NO_REFERER,
                             WINHTTP_DEFAULT_ACCEPT_TYPES,
                             uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!req || !lpw_http_header_policy(req)) goto done;
    const char *body = (is_post && req_body) ? req_body : "";
    DWORD body_len = is_post ? (DWORD)req_body_len : 0;
    if (!WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0,
                            body_len ? (LPVOID)body : WINHTTP_NO_REQUEST_DATA, body_len, body_len, 0)) goto done;
    if (!WinHttpReceiveResponse(req, NULL)) goto done;
    DWORD code = 0, sz = sizeof(code);
    if (!WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX, &code, &sz, WINHTTP_NO_HEADER_INDEX)) goto done;
    LpwHttpFraming framing={0};
    if (code < 200 || code >= 600 || !lpw_http_response_headers(req,NULL,NULL,NULL,&framing)) goto done;
    SBuf b = {0};
    sb_put(&b, "", 0);
    for (;;) {
        DWORD avail = 0;
        if (!WinHttpQueryDataAvailable(req, &avail)) { free(b.data); goto done; }
        if (avail == 0) break;
        if (b.len > LP_DATA_MAX_BYTES || avail > LP_DATA_MAX_BYTES - b.len) { *body_exceeded=true; free(b.data); goto done; }
        char *chunk = (char *)malloc(avail);
        if (!chunk) { free(b.data); goto done; }
        DWORD rd = 0;
        if (!WinHttpReadData(req, chunk, avail, &rd) || rd == 0) {
            free(chunk);
            free(b.data);
            goto done;
        }
        if(!sb_put(&b, chunk, rd)){free(chunk);free(b.data);goto done;}
        free(chunk);

    }
    if(framing.has_length && code!=204 && code!=304 && (uint64_t)b.len!=framing.length){free(b.data);goto done;}
    *out_status = code;
    *out_body = b.data ? b.data : _strdup("");
    *out_len = b.len;
    ok = *out_body != NULL;
done:
    if (req) WinHttpCloseHandle(req);
    if (con) WinHttpCloseHandle(con);
    if (ses) WinHttpCloseHandle(ses);
    free(wurl);
    return ok;
}

#include "native_http_buffered_win.h"

/* ==============================================================================================
 * Clipboard
 * ============================================================================================== */

unsigned lpw_clipboard_write(void *hwnd, const char *utf8, size_t length) {
    if (!hwnd) return 1;
    if ((length && !utf8) || length>INT_MAX || (length && memchr(utf8,0,length))) return 4;
    int n=length ? MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,utf8,(int)length,NULL,0) : 0;
    if((length && n<=0) || (size_t)n>=SIZE_MAX/sizeof(wchar_t)) return 4;
    HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,((size_t)n+1)*sizeof(wchar_t));
    if(!mem) return 3;
    wchar_t *dst=(wchar_t*)GlobalLock(mem);
    if(!dst) {GlobalFree(mem);return 3;}
    bool converted=!length || MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,utf8,(int)length,dst,n)==n;
    dst[n]=0;GlobalUnlock(mem);
    if(!converted) {GlobalFree(mem);return 4;}
    if(!OpenClipboard((HWND)hwnd)) {unsigned e=GetLastError()==ERROR_ACCESS_DENIED?2:4;GlobalFree(mem);return e;}
    bool ok=EmptyClipboard() && SetClipboardData(CF_UNICODETEXT,mem)!=NULL;
    if(!ok) GlobalFree(mem);
    if(!CloseClipboard()) ok=false;
    return ok?0:4;
}

char *lpw_clipboard_read(void *hwnd) {
    if (!hwnd) return NULL;
    if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) return NULL;
    if (!OpenClipboard((HWND)hwnd)) return NULL;
    char *out = NULL;
    HANDLE h = GetClipboardData(CF_UNICODETEXT);
    if (h) {
        const wchar_t *w = (const wchar_t *)GlobalLock(h);
        if (w) {
            out = lpw_wide_to_utf8(w);
            GlobalUnlock(h);
        }
    }
    CloseClipboard();
    return out;
}

/* ==============================================================================================
 * WebSocket (9..11 text + 15 binary wsSendBytes / wsBinary)
 * Session-owned WinHTTP sockets. No Lean/session calls occur on reader threads.
 * ============================================================================================== */

#include <limits.h>
#include <wchar.h>
/* Session-owned asynchronous WinHTTP. Only the worker calls WinHTTP; buffers and
 * callback context survive through every HANDLE_CLOSING notification. */
typedef struct LpwWsConnection LpwWsConnection;
typedef struct LpwWsCommand {
    uint64_t op, req;
    size_t size;
    char *data;
    struct LpwWsCommand *next;
} LpwWsCommand;
struct LpwWs {
    CRITICAL_SECTION lock;
    void *hwnd;
    bool stopped;
    size_t queued_count, queued_bytes;
    LpwWsConnection *connections;
    LpwWsEvent *first, *last;
};
struct LpwWsConnection {
    LpwWs *owner;
    LpwWsConnection *next;
    uint64_t id, seq, binary_seq;
    char *url, *protocol;
    HANDLE thread, wake;
    HINTERNET session, connection, request, socket;
    CRITICAL_SECTION write_lock;
    bool open, peer_closed;
    volatile LONG closed, done, phase;
    DWORD flags, error, received, secure_failure;
    WINHTTP_WEB_SOCKET_BUFFER_TYPE receive_type;
    unsigned handles;
    LpwWsCommand *first, *last, *sending;
    size_t command_count, command_bytes;
    USHORT shutdown_code;
    char shutdown_reason[124];
    DWORD shutdown_reason_len;
};
enum { LPW_WS_REQUEST_SENT=1, LPW_WS_HEADERS=2, LPW_WS_RECEIVED=4, LPW_WS_SENT=8, LPW_WS_SHUT=16 };
static void lpw_ws_finish(LpwWsConnection *, uint64_t, const char *);
static void lpw_ws_finish_span(LpwWsConnection *, uint64_t, const char *, size_t);
static bool lpw_ws_utf8(const char *s, size_t n) {
    return n == 0 || (n <= INT_MAX && MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, (int)n, NULL, 0) > 0);
}
/* Canonical RFC4648 bridge input; tolerate only the four existing ASCII
 * whitespace characters. The shared general decoder also accepts raw/URL tails,
 * so validate by independent canonical re-encoding in this WS-only boundary. */
static bool lpw_ws_decode(const char *s,size_t len,uint8_t **raw,size_t *size) {
    char *compact=(char *)malloc(len+1);if(!compact)return false;
    size_t n=0;for(size_t i=0;i<len;i++){char b=s[i];if(b!=' ' && b!='\t' && b!='\r' && b!='\n')compact[n++]=b;}compact[n]=0;
    bool valid=lp_base64_decode(compact,n,raw,size);
    if(valid){size_t encoded_len=0;char *encoded=lp_base64_encode(*raw,*size,&encoded_len);valid=encoded && encoded_len==n && !memcmp(encoded,compact,n);free(encoded);}
    if(!valid){free(*raw);*raw=NULL;*size=0;}free(compact);return valid;
}
static char *lpw_ws_copy(const char *s, size_t n) {
    char *out=(char *)calloc(n+1,1); if(out && n) memcpy(out,s,n); return out;
}
static size_t lpw_ws_reason_span(const char *s,size_t n) {
    if(n>123)n=123;
    while(n && !lpw_ws_utf8(s,n))n--;return n;
}
static void lpw_ws_emit(LpwWsConnection *c,uint64_t tag,uint64_t id,uint64_t code,const char *text,size_t len) {
    if(tag!=10 && InterlockedCompareExchange(&c->closed,0,0))return;
    if(!lpw_response_admit(tag,id,code,text,len)){if(tag!=10)lpw_ws_finish(c,1009,"response_wire_limit");return;}
    LpwWs *m=c->owner;
    LpwWsEvent *e=(LpwWsEvent *)calloc(1,sizeof(*e));if(!e){if(tag!=10)lpw_ws_finish(c,1011,"out_of_memory");return;}
    e->tag=tag;e->id=id;e->code=code;e->text=lpw_ws_copy(text,len);e->text_len=len;
    if(!e->text){free(e);if(c->wake)lpw_ws_finish(c,1011,"out_of_memory");return;}
    EnterCriticalSection(&m->lock);
    bool overflow=tag!=10 && (m->queued_count>=60 || m->queued_bytes>1048576u || len>1048576u-m->queued_bytes);
    if(m->stopped || overflow){LeaveCriticalSection(&m->lock);free(e->text);free(e);if(overflow)lpw_ws_finish(c,1013,"event_queue_full");return;}
    if(m->last)m->last->next=e;else m->first=e;m->last=e;m->queued_count++;m->queued_bytes+=len;
    if(m->hwnd)PostMessageW((HWND)m->hwnd,WM_APP+7,0,0);
    LeaveCriticalSection(&m->lock);
}
static void lpw_ws_finish_span(LpwWsConnection *c,uint64_t code,const char *reason,size_t reason_len) {
    if(InterlockedCompareExchange(&c->closed,1,0)!=0)return;
    EnterCriticalSection(&c->write_lock);
    c->open=false;c->shutdown_code=(USHORT)(code==1006?1001:code);
    size_t n=lpw_ws_reason_span(reason,reason_len);memcpy(c->shutdown_reason,reason,n);c->shutdown_reason[n]=0;c->shutdown_reason_len=(DWORD)n;
    LeaveCriticalSection(&c->write_lock);
    lpw_ws_emit(c,10,c->id,code,reason,n);SetEvent(c->wake);
}
/* Literal/native C-string diagnostic only, never request/event length inference. */
static void lpw_ws_finish(LpwWsConnection *c,uint64_t code,const char *reason) {
    lpw_ws_finish_span(c,code,reason,strlen(reason));
}
static void CALLBACK lpw_ws_callback(HINTERNET h,DWORD_PTR context,DWORD status,void *info,DWORD length) {
    (void)h;LpwWsConnection *c=(LpwWsConnection *)context;if(!c)return;
    EnterCriticalSection(&c->write_lock);
    if(status==WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE)c->flags|=LPW_WS_REQUEST_SENT;
    else if(status==WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE)c->flags|=LPW_WS_HEADERS;
    else if(status==WINHTTP_CALLBACK_STATUS_SECURE_FAILURE && length==sizeof(DWORD))c->secure_failure|=*(DWORD *)info;
    else if(status==WINHTTP_CALLBACK_STATUS_REQUEST_ERROR){
        if(length==sizeof(WINHTTP_ASYNC_RESULT))c->error=((WINHTTP_ASYNC_RESULT *)info)->dwError;
        else if(length==sizeof(WINHTTP_WEB_SOCKET_ASYNC_RESULT))c->error=((WINHTTP_WEB_SOCKET_ASYNC_RESULT *)info)->AsyncResult.dwError;
        else c->error=ERROR_INVALID_DATA;
    }
    else if(status==WINHTTP_CALLBACK_STATUS_READ_COMPLETE && length==sizeof(WINHTTP_WEB_SOCKET_STATUS)){
        WINHTTP_WEB_SOCKET_STATUS *s=(WINHTTP_WEB_SOCKET_STATUS *)info;c->received=s->dwBytesTransferred;c->receive_type=s->eBufferType;c->flags|=LPW_WS_RECEIVED;
    } else if(status==WINHTTP_CALLBACK_STATUS_WRITE_COMPLETE)c->flags|=LPW_WS_SENT;
    else if(status==WINHTTP_CALLBACK_STATUS_SHUTDOWN_COMPLETE || status==WINHTTP_CALLBACK_STATUS_CLOSE_COMPLETE)c->flags|=LPW_WS_SHUT;
    else if(status==WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING){if(c->handles)c->handles--;}
    LeaveCriticalSection(&c->write_lock);SetEvent(c->wake);
}
static bool lpw_ws_watch(LpwWsConnection *c,HINTERNET h) {
    DWORD_PTR value=(DWORD_PTR)c;
    if(!WinHttpSetOption(h,WINHTTP_OPTION_CONTEXT_VALUE,&value,sizeof(value)))return false;
    if(WinHttpSetStatusCallback(h,lpw_ws_callback,WINHTTP_CALLBACK_FLAG_ALL_NOTIFICATIONS,0)==WINHTTP_INVALID_STATUS_CALLBACK)return false;
    EnterCriticalSection(&c->write_lock);c->handles++;LeaveCriticalSection(&c->write_lock);return true;
}
static bool lpw_ws_wait(LpwWsConnection *c,DWORD flag,DWORD timeout) {
    ULONGLONG until=GetTickCount64()+timeout;
    for(;;){
        EnterCriticalSection(&c->write_lock);bool ready=(c->flags&flag)!=0;DWORD error=c->error;if(ready)c->flags&=~flag;LeaveCriticalSection(&c->write_lock);
        if(error || InterlockedCompareExchange(&c->closed,0,0))return false;
        if(ready)return true;
        ULONGLONG now=GetTickCount64();if(now>=until)return false;WaitForSingleObject(c->wake,(DWORD)(until-now));
    }
}
static void lpw_ws_free_command(LpwWsCommand *cmd){if(cmd){free(cmd->data);free(cmd);}}
static void lpw_ws_close_handles(LpwWsConnection *c) {
    /* Shutdown is send-only and may overlap a receive. CloseHandle cancels only
     * after each asynchronous API call has returned. Never WebSocketClose while
     * another receive/send is executing. Close is used only after peer close
     * completed the receive and all sends completed (documented concurrency). */
    char close_reason[124]={0};USHORT close_code;DWORD reason_length;
    EnterCriticalSection(&c->write_lock);close_code=c->shutdown_code;reason_length=c->shutdown_reason_len;memcpy(close_reason,c->shutdown_reason,sizeof(close_reason));LeaveCriticalSection(&c->write_lock);
    if(c->socket){
        ULONGLONG until=GetTickCount64()+250;
        while(c->sending && GetTickCount64()<until){
            EnterCriticalSection(&c->write_lock);bool sent=(c->flags&LPW_WS_SENT)!=0;if(sent)c->flags&=~LPW_WS_SENT;LeaveCriticalSection(&c->write_lock);
            if(sent){lpw_ws_free_command(c->sending);c->sending=NULL;break;}WaitForSingleObject(c->wake,10);
        }
        if(!c->sending && close_code){
            PVOID reason=reason_length?close_reason:NULL;
            DWORD error=c->peer_closed
                ?WinHttpWebSocketClose(c->socket,close_code,reason,reason_length)
                :WinHttpWebSocketShutdown(c->socket,close_code,reason,reason_length);
            if(error==NO_ERROR || error==ERROR_IO_PENDING){
                until=GetTickCount64()+250;
                while(GetTickCount64()<until){EnterCriticalSection(&c->write_lock);bool shut=(c->flags&LPW_WS_SHUT)!=0;LeaveCriticalSection(&c->write_lock);if(shut)break;WaitForSingleObject(c->wake,10);}
            }
        }
        WinHttpCloseHandle(c->socket);c->socket=NULL;
    }
    if(c->request){WinHttpCloseHandle(c->request);c->request=NULL;}
    for(;;){EnterCriticalSection(&c->write_lock);unsigned handles=c->handles;LeaveCriticalSection(&c->write_lock);if(!handles)break;WaitForSingleObject(c->wake,100);}
    if(c->connection){WinHttpCloseHandle(c->connection);c->connection=NULL;}
    if(c->session){WinHttpCloseHandle(c->session);c->session=NULL;}
    lpw_ws_free_command(c->sending);c->sending=NULL;
}
static DWORD WINAPI lpw_ws_reader(void *data) {
    LpwWsConnection *c=(LpwWsConnection *)data;
    SBuf message={0};
    char *http_url=NULL,*selected=NULL;wchar_t *url=NULL,*host=NULL,*path=NULL;
    bool tls=strncmp(c->url,"wss://",6)==0;
    if(!tls && strncmp(c->url,"ws://",5)!=0)goto failed;
    if(strlen(c->protocol)>255 || strspn(c->protocol,"!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")!=strlen(c->protocol))goto failed;
    http_url=(char *)calloc(strlen(c->url)+3,1);if(!http_url)goto failed;
    snprintf(http_url,strlen(c->url)+3,"%s%s",tls?"https":"http",strchr(c->url,':'));
    url=lpw_utf8_to_wide(http_url);free(http_url);http_url=NULL;
    URL_COMPONENTS u;memset(&u,0,sizeof(u));u.dwStructSize=sizeof(u);
    u.dwSchemeLength=u.dwHostNameLength=u.dwUrlPathLength=u.dwExtraInfoLength=u.dwUserNameLength=u.dwPasswordLength=(DWORD)-1;
    if(!WinHttpCrackUrl(url,0,0,&u) || !u.dwHostNameLength || u.dwUserNameLength || u.dwPasswordLength || strchr(c->url,'#'))goto failed;
    host=(wchar_t *)calloc((size_t)u.dwHostNameLength+1,sizeof(wchar_t));path=(wchar_t *)calloc((size_t)u.dwUrlPathLength+u.dwExtraInfoLength+2,sizeof(wchar_t));if(!host || !path)goto failed;
    memcpy(host,u.lpszHostName,u.dwHostNameLength*sizeof(wchar_t));
    if(u.dwUrlPathLength)memcpy(path,u.lpszUrlPath,u.dwUrlPathLength*sizeof(wchar_t));else path[0]=L'/';
    if(u.dwExtraInfoLength)memcpy(path+wcslen(path),u.lpszExtraInfo,u.dwExtraInfoLength*sizeof(wchar_t));
    c->session=WinHttpOpen(L"Lakeport/1",WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,NULL,NULL,WINHTTP_FLAG_ASYNC);
    BOOL callbacksNonBlocking=TRUE;
    if(c->session && !WinHttpSetOption(c->session,WINHTTP_OPTION_ASSURED_NON_BLOCKING_CALLBACKS,&callbacksNonBlocking,sizeof(callbacksNonBlocking)))goto failed;
    if(c->session){WinHttpSetTimeouts(c->session,10000,10000,10000,10000);c->connection=WinHttpConnect(c->session,host,u.nPort,0);}
    if(c->connection)c->request=WinHttpOpenRequest(c->connection,L"GET",path,NULL,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,tls?WINHTTP_FLAG_SECURE:0);
    free(host);host=NULL;free(path);path=NULL;free(url);url=NULL;
    if(!c->request || !lpw_ws_watch(c,c->request))goto failed;
    DWORD disabled=WINHTTP_DISABLE_COOKIES|WINHTTP_DISABLE_AUTHENTICATION,redirect=WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if(!WinHttpSetOption(c->request,WINHTTP_OPTION_DISABLE_FEATURE,&disabled,sizeof(disabled)) || !WinHttpSetOption(c->request,WINHTTP_OPTION_REDIRECT_POLICY,&redirect,sizeof(redirect)) || !WinHttpSetOption(c->request,WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET,NULL,0))goto failed;
    if(*c->protocol){
        wchar_t *proto=lpw_utf8_to_wide(c->protocol);wchar_t header[300];swprintf(header,300,L"Sec-WebSocket-Protocol: %s\r\n",proto);free(proto);
        if(!WinHttpAddRequestHeaders(c->request,header,(DWORD)-1,WINHTTP_ADDREQ_FLAG_ADD))goto failed;
    }
    InterlockedExchange(&c->phase,1);
    if(!WinHttpSendRequest(c->request,NULL,0,NULL,0,0,(DWORD_PTR)c) && GetLastError()!=ERROR_IO_PENDING)goto failed;
    if(!lpw_ws_wait(c,LPW_WS_REQUEST_SENT,10000))goto failed;
    InterlockedExchange(&c->phase,2);
    if(!WinHttpReceiveResponse(c->request,NULL) && GetLastError()!=ERROR_IO_PENDING)goto failed;
    if(!lpw_ws_wait(c,LPW_WS_HEADERS,10000))goto failed;
    DWORD status=0,size=sizeof(status);if(!WinHttpQueryHeaders(c->request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,NULL,&status,&size,NULL) || status!=101)goto failed;
    wchar_t protocol[256]={0};size=sizeof(protocol);
    if(!WinHttpQueryHeaders(c->request,WINHTTP_QUERY_CUSTOM,L"Sec-WebSocket-Protocol",protocol,&size,NULL) && GetLastError()!=ERROR_WINHTTP_HEADER_NOT_FOUND)goto failed;
    selected=lpw_wide_to_utf8(protocol);if(*selected && strcmp(selected,c->protocol))goto failed;
    if(InterlockedCompareExchange(&c->closed,0,0))goto failed;
    c->socket=WinHttpWebSocketCompleteUpgrade(c->request,(DWORD_PTR)c);if(!c->socket)goto failed;
    EnterCriticalSection(&c->write_lock);c->handles++;LeaveCriticalSection(&c->write_lock);
    if(WinHttpSetStatusCallback(c->socket,lpw_ws_callback,WINHTTP_CALLBACK_FLAG_ALL_NOTIFICATIONS,0)==WINHTTP_INVALID_STATUS_CALLBACK)goto failed;
    EnterCriticalSection(&c->write_lock);c->open=!c->closed;LeaveCriticalSection(&c->write_lock);
    InterlockedExchange(&c->phase,3);
    lpw_ws_emit(c,7,c->id,101,selected,strlen(selected));free(selected);selected=NULL;
    unsigned char chunk[4096];size_t used=0;unsigned kind=0;bool receiving=false;ULONGLONG send_deadline=0;
    while(!InterlockedCompareExchange(&c->closed,0,0)){
        EnterCriticalSection(&c->write_lock);DWORD flags=c->flags,error=c->error,got=c->received;WINHTTP_WEB_SOCKET_BUFFER_TYPE type=c->receive_type;c->flags=0;LeaveCriticalSection(&c->write_lock);
        if((flags&LPW_WS_SENT) && c->sending){LpwWsCommand *cmd=c->sending;c->sending=NULL;lpw_ws_emit(c,9,cmd->req,c->id,"",0);lpw_ws_free_command(cmd);}
        if(flags&LPW_WS_RECEIVED){
            receiving=false;
            if(type==WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE){
                c->peer_closed=true;
                USHORT close=1005;char reason[124]={0};DWORD n=0;
                if(WinHttpWebSocketQueryCloseStatus(c->socket,&close,reason,123,&n)!=NO_ERROR){lpw_ws_finish(c,1006,"connection_error");break;}
                if(n>123 || !lpw_ws_utf8(reason,n)){lpw_ws_finish(c,1007,"invalid_utf8");break;}
                reason[n]=0;lpw_ws_finish_span(c,close,reason,n);break;
            }
            unsigned next=(type==WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE || type==WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE)?1u:2u;
            bool final=type==WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE || type==WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE;
            if(kind && kind!=next){lpw_ws_finish(c,1002,"protocol_error");break;}kind=next;
            size_t budget=lpw_response_budget(kind==1?8:15,c->id,kind==1?c->seq:c->binary_seq);
            size_t max=kind==1?budget:(budget/4u)*3u;
            if(got>sizeof(chunk) || (size_t)got>max-used){lpw_ws_finish(c,1009,"message_too_large");break;}
            if(!sb_put(&message,(const char *)chunk,got)){lpw_ws_finish(c,1011,"out_of_memory");break;}used+=got;
            if(final){
                if(kind==1){
                    if(!lpw_ws_utf8(message.data?message.data:"",used)){lpw_ws_finish(c,1007,"invalid_utf8");break;}
                    lpw_ws_emit(c,8,c->id,c->seq++,message.data?message.data:"",used);
                }else{
                    size_t n=0;char *b64=lp_base64_encode((const uint8_t *)message.data,used,&n);if(!b64){lpw_ws_finish(c,1011,"out_of_memory");break;}
                    lpw_ws_emit(c,15,c->id,c->binary_seq++,b64,n);free(b64);
                }
                used=0;message.len=0;kind=0;
            }
        }
        if(error){lpw_ws_finish(c,1006,"connection_error");break;}
        if(InterlockedCompareExchange(&c->closed,0,0))break;
        if(!c->sending){
            EnterCriticalSection(&c->write_lock);LpwWsCommand *cmd=c->first;if(cmd){c->first=cmd->next;if(!c->first)c->last=NULL;c->command_count--;c->command_bytes-=cmd->size;}LeaveCriticalSection(&c->write_lock);
            if(cmd){c->sending=cmd;send_deadline=GetTickCount64()+10000;DWORD e=WinHttpWebSocketSend(c->socket,cmd->op==15?WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE:WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE,cmd->size?cmd->data:NULL,(DWORD)cmd->size);if(e && e!=ERROR_IO_PENDING){lpw_ws_finish(c,1006,"send_error");break;}}
        }
        if(!receiving){receiving=true;DWORD e=WinHttpWebSocketReceive(c->socket,chunk,sizeof(chunk),NULL,NULL);if(e && e!=ERROR_IO_PENDING){lpw_ws_finish(c,1006,"receive_error");break;}}
        DWORD wait=INFINITE;
        if(c->sending){ULONGLONG now=GetTickCount64();if(now>=send_deadline){lpw_ws_finish(c,1006,"send_timeout");break;}wait=(DWORD)(send_deadline-now);}
        WaitForSingleObject(c->wake,wait);
    }
    goto cleanup;
failed:
    lpw_ws_finish(c,1006,"connection_error");
cleanup:
    free(message.data);free(http_url);free(url);free(host);free(path);free(selected);
    InterlockedExchange(&c->phase,4);lpw_ws_close_handles(c);InterlockedExchange(&c->phase,5);InterlockedExchange(&c->done,1);return 0;
}
static void lpw_ws_dispose_connection(LpwWsConnection *c){
    if(c->thread){WaitForSingleObject(c->thread,INFINITE);CloseHandle(c->thread);}
    LpwWsCommand *cmd=c->first;while(cmd){LpwWsCommand *next=cmd->next;lpw_ws_free_command(cmd);cmd=next;}
    CloseHandle(c->wake);DeleteCriticalSection(&c->write_lock);free(c->url);free(c->protocol);free(c);
}
LpwWs *lpw_ws_create(void *hwnd){LpwWs *m=(LpwWs *)calloc(1,sizeof(*m));if(m){InitializeCriticalSection(&m->lock);m->hwnd=hwnd;}return m;}
void lpw_ws_set_window(LpwWs *m,void *hwnd){EnterCriticalSection(&m->lock);m->hwnd=hwnd;if(hwnd && m->first)PostMessageW((HWND)hwnd,WM_APP+7,0,0);LeaveCriticalSection(&m->lock);}
static bool lpw_ws_parse_id(const char *s,size_t n,uint64_t *out) {
    if(!n)return false;uint64_t value=0;
    for(size_t i=0;i<n;i++){unsigned char b=(unsigned char)s[i];if(b<'0' || b>'9' || value>(UINT64_MAX-(b-'0'))/10u)return false;value=value*10u+(b-'0');}
    *out=value;return true;
}
bool lpw_ws_execute_request(LpwWs *m,const LpEffectReq *r){
    if(!m || !r)return false;
    uint64_t op=r->op_tag,req=r->req_id;
    if(!r->arg_lengths_known || (r->arg1_len && !r->arg1) || (r->arg2_len && !r->arg2)) {
        return false;
    }
    if(r->arg1_len>LP_DATA_MAX_BYTES || r->arg2_len>LP_DATA_MAX_BYTES) {
        return false;
    }
    const char *arg1=r->arg1?r->arg1:"",*arg2=r->arg2?r->arg2:"";
    if(memchr(arg1,0,r->arg1_len) || (op==9 && memchr(arg2,0,r->arg2_len))) {
        return false;
    }
    if(m->stopped)return true;
    if(op!=9 && op!=10 && op!=11 && op!=15)return false;
    uint64_t id=req;if(op!=9 && !lpw_ws_parse_id(arg1,r->arg1_len,&id)) {
        return false;
    }
    LpwWsConnection *c=m->connections;while(c && c->id!=id)c=c->next;
    if(op==9){
        if(c)return true;
        size_t count=0;LpwWsConnection **at=&m->connections;
        while(*at){LpwWsConnection *old=*at;if(InterlockedCompareExchange(&old->done,0,0)){*at=old->next;lpw_ws_dispose_connection(old);}else{count++;at=&old->next;}}
        if(count>=4){LpwWsConnection missing;memset(&missing,0,sizeof(missing));missing.owner=m;lpw_ws_emit(&missing,10,id,1013,"connection_limit",16);return true;}
        c=(LpwWsConnection *)calloc(1,sizeof(*c));if(!c)return true;c->owner=m;c->id=id;c->url=lpw_ws_copy(arg1,r->arg1_len);c->protocol=lpw_ws_copy(arg2,r->arg2_len);InitializeCriticalSection(&c->write_lock);c->wake=CreateEventW(NULL,FALSE,FALSE,NULL);c->next=m->connections;m->connections=c;
        if(!c->url || !c->protocol || !c->wake){lpw_ws_finish(c,1011,"out_of_memory");InterlockedExchange(&c->done,1);return true;}
        c->thread=CreateThread(NULL,0,lpw_ws_reader,c,0,NULL);if(!c->thread){lpw_ws_finish(c,1006,"thread_error");InterlockedExchange(&c->done,1);}return true;
    }
    if(!c){LpwWsConnection missing;memset(&missing,0,sizeof(missing));missing.owner=m;lpw_ws_emit(&missing,10,id,1006,"not_open",8);return true;}
    const char *text=arg2;
    size_t n=r->arg2_len;uint8_t *raw=NULL;
    if(n>LP_DATA_MAX_BYTES){lpw_ws_finish(c,1009,"message_too_large");return true;}
    if(op==11){if(!lpw_ws_utf8(text,n))lpw_ws_finish(c,1007,"invalid_utf8");else lpw_ws_finish_span(c,1000,text,n);return true;}
    if(op==15 && !lpw_ws_decode(text,n,&raw,&n)){lpw_ws_finish(c,1003,"invalid_base64");return true;}
    if(n>LP_DATA_MAX_BYTES){free(raw);lpw_ws_finish(c,1009,"message_too_large");return true;}
    if(op==10 && !lpw_ws_utf8(text,n)){free(raw);lpw_ws_finish(c,1007,"invalid_utf8");return true;}
    LpwWsCommand *cmd=(LpwWsCommand *)calloc(1,sizeof(*cmd));if(!cmd){free(raw);lpw_ws_finish(c,1011,"out_of_memory");return true;}
    cmd->op=op;cmd->req=req;cmd->size=n;cmd->data=lpw_ws_copy(op==15?(const char *)raw:text,n);free(raw);
    if(!cmd->data){lpw_ws_free_command(cmd);lpw_ws_finish(c,1011,"out_of_memory");return true;}
    EnterCriticalSection(&c->write_lock);bool open=c->open && !c->closed;bool full=c->command_count>=16 || n>1048576u-c->command_bytes;
    if(open && !full){if(c->last)c->last->next=cmd;else c->first=cmd;c->last=cmd;c->command_count++;c->command_bytes+=n;}LeaveCriticalSection(&c->write_lock);
    if(!open || full){lpw_ws_free_command(cmd);lpw_ws_finish(c,full?1013:1006,full?"send_queue_full":"not_open");}else SetEvent(c->wake);
    return true;
}

LpwWsEvent *lpw_ws_drain(LpwWs *m){EnterCriticalSection(&m->lock);LpwWsEvent *first=m->first;m->first=m->last=NULL;m->queued_count=m->queued_bytes=0;LeaveCriticalSection(&m->lock);return first;}
void lpw_ws_destroy(LpwWs *m){
    if(!m)return;EnterCriticalSection(&m->lock);m->stopped=true;LeaveCriticalSection(&m->lock);
    for(LpwWsConnection *c=m->connections;c;c=c->next){EnterCriticalSection(&c->write_lock);if(InterlockedCompareExchange(&c->closed,1,0)==0){c->shutdown_code=1000;strcpy(c->shutdown_reason,"shutdown");c->shutdown_reason_len=sizeof("shutdown")-1;}LeaveCriticalSection(&c->write_lock);SetEvent(c->wake);}
    LpwWsConnection *c=m->connections;while(c){LpwWsConnection *next=c->next;lpw_ws_dispose_connection(c);c=next;}
    LpwWsEvent *e=lpw_ws_drain(m);while(e){LpwWsEvent *next=e->next;free(e->text);free(e);e=next;}DeleteCriticalSection(&m->lock);free(m);
}


/* ==============================================================================================
 * Binary HTTP(S) Fetch Helper (used by async <img> WIC decoder)
 * ============================================================================================== */

bool lpw_http_fetch_bytes(const char *url, uint8_t **out_bytes, size_t *out_len) {
    if (out_bytes) *out_bytes = NULL;
    if (out_len) *out_len = 0;
    if (!url || (strncmp(url, "http://", 7) != 0 && strncmp(url, "https://", 8) != 0)) return false;
    const char *offline = getenv("LAKEPORT_HTTP_OFFLINE");
    if (offline && strcmp(offline, "1") == 0) return false;

    bool ok = false;
    wchar_t *wurl = lpw_utf8_to_wide(url);
    URL_COMPONENTS uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    wchar_t extra[2048] = {0};
    uc.lpszHostName = host; uc.dwHostNameLength = (DWORD)(sizeof(host) / sizeof(host[0]));
    uc.lpszUrlPath = path; uc.dwUrlPathLength = (DWORD)(sizeof(path) / sizeof(path[0]));
    uc.lpszExtraInfo = extra; uc.dwExtraInfoLength = (DWORD)(sizeof(extra) / sizeof(extra[0]));
    HINTERNET ses = NULL, con = NULL, req = NULL;
    if (!WinHttpCrackUrl(wurl, 0, 0, &uc)) goto done;
    ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                      WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                                WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) goto done;
    WinHttpSetTimeouts(ses, 10000, 10000, 10000, 15000);
    con = WinHttpConnect(ses, host, uc.nPort, 0);
    if (!con) goto done;
    wchar_t full_path[4096];
    full_path[0] = 0;
    wcsncat(full_path, path[0] ? path : L"/", 2047);
    wcsncat(full_path, extra, 2047);
    req = WinHttpOpenRequest(con, L"GET", full_path, NULL, WINHTTP_NO_REFERER,
                             WINHTTP_DEFAULT_ACCEPT_TYPES,
                             uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!req) goto done;
    if (!WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0)) goto done;
    if (!WinHttpReceiveResponse(req, NULL)) goto done;
    DWORD code = 0, sz = sizeof(code);
    if (!WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX, &code, &sz, WINHTTP_NO_HEADER_INDEX)) goto done;
    if (code < 200 || code >= 300) goto done;
    SBuf b = {0};
    sb_put(&b, "", 0);
    for (;;) {
        DWORD avail = 0;
        if (!WinHttpQueryDataAvailable(req, &avail)) { free(b.data); goto done; }
        if (avail == 0) break;
        if (avail > (32u << 20) - b.len) { free(b.data); goto done; }
        char *chunk = (char *)malloc(avail);
        if (!chunk) { free(b.data); goto done; }
        DWORD rd = 0;
        if (!WinHttpReadData(req, chunk, avail, &rd) || rd == 0) {
            free(chunk); free(b.data); goto done;
        }
        if(!sb_put(&b,chunk,rd)){free(chunk);free(b.data);goto done;}
        free(chunk);
        if (b.len > (32u << 20)) { free(b.data); goto done; }
    }
    if (out_bytes) *out_bytes = (uint8_t *)b.data; else free(b.data);
    if (out_len) *out_len = b.len;
    ok = true;
done:
    if (req) WinHttpCloseHandle(req);
    if (con) WinHttpCloseHandle(con);
    if (ses) WinHttpCloseHandle(ses);
    free(wurl);
    return ok;
}

/* ==============================================================================================
 * Unified Async Effect Queue + Full HTTP/SSE/Cancel (12..14) + Native Plugin SDK (16..18)
 * ============================================================================================== */

struct LpwHttpJob {
    LpwAsyncManager *manager;
    uint64_t           req_id;
    bool               is_stream;
    volatile LONG      cancelled;
    bool               done;
    HINTERNET          request; /* stolen under g_async_lock by cancel OR worker cleanup */
    HANDLE             thread;
    char              *exe_dir;
    char              *method;
    char              *url;
    LpWireHeader      *headers;
    size_t             header_count;
    char              *body;
    size_t             body_len;
    volatile LONG      response_failed;
    wchar_t            redirect_origin_host[256];
    INTERNET_PORT      redirect_origin_port;
    INTERNET_SCHEME    redirect_origin_scheme;
    volatile LONG      redirect_crossed;
    volatile LONG      redirect_failed;
    volatile LONG      redirect_dropped_body;
    HANDLE             redirect_closed; /* HANDLE_CLOSING barrier before job reaping */
    struct LpwHttpJob *next;
};

typedef struct {
    char                       *plugin_id;
    LakeportPluginInvokeFn      invoke;
    LakeportPluginSubscribeFn   subscribe;
    LakeportPluginUnsubscribeFn unsubscribe;
    void                       *user_data;
} LpwRegisteredPlugin;

typedef struct LpwPluginCap {
    LakeportPluginCall token;
    LpwPluginOwner *owner;
    uint64_t wire, seq;
    bool subscription, resource, completed;
    LakeportPluginUnsubscribeFn cancel;
    void *ud;
    struct LpwPluginCap *next;
} LpwPluginCap;
static LpwPluginCap *g_calls;
static uint64_t g_next_call = 1;
#ifdef LP_PLUGIN_TEST
static bool g_plugin_fail_alloc;
static int g_plugin_fail_stage; /* 1 codec, 2 queue entry, 3 payload */
#endif
static bool plugin_allocation_allowed(void) {
#ifdef LP_PLUGIN_TEST
    return !g_plugin_fail_alloc;
#else
    return true;
#endif
}

typedef struct {
    char                          *view_type;
    LakeportWinNativeViewCreateFn  create_hwnd;
    LakeportWinNativeViewUpdateFn  update_hwnd;
    LakeportWinNativeViewDrawD2DFn draw_d2d;
    void                          *user_data;
} LpwRegisteredNativeView;

static SRWLOCK                 g_sdk_lock    = SRWLOCK_INIT;
static LpwRegisteredPlugin    *g_plugins     = NULL;
static size_t                  g_plugin_cnt  = 0;
static size_t                  g_plugin_cap  = 0;
static LpwRegisteredNativeView *g_nviews     = NULL;
static size_t                  g_nview_cnt   = 0;
static size_t                  g_nview_cap   = 0;

static size_t lpw_utf8_complete_len(const char *s, size_t len) {
    if (len == 0) return 0;
    size_t back = 0;
    while (back < 3 && back < len && (((unsigned char)s[len - 1 - back] & 0xC0u) == 0x80u)) back++;
    if (back < len) {
        unsigned char lead = (unsigned char)s[len - 1 - back];
        size_t need = 1;
        if ((lead & 0x80u) == 0x00u) need = 1;
        else if ((lead & 0xE0u) == 0xC0u) need = 2;
        else if ((lead & 0xF0u) == 0xE0u) need = 3;
        else if ((lead & 0xF8u) == 0xF0u) need = 4;
        if (back + 1 < need) return len - (back + 1);
    }
    return len;
}

static bool is_req_cancelled_locked(LpwAsyncManager *m, uint64_t req_id) {
    for (size_t i = 0; i < m->g_cancelled_cnt; i++) {
        if (m->g_cancelled_ids[i] == req_id) return true;
    }
    return false;
}

static bool mark_req_cancelled_locked(LpwAsyncManager *m, uint64_t req_id) {
    if (is_req_cancelled_locked(m, req_id)) return true;
    if (m->g_cancelled_cnt == sizeof(m->g_cancelled_ids)/sizeof(m->g_cancelled_ids[0])) {
        m->g_http_admission_closed=true; return false;
    }
    m->g_cancelled_ids[m->g_cancelled_cnt++]=req_id;
    return true;
}

/* Active jobs retain cancellation even if the older compatibility tombstone
 * ring has wrapped. Caller holds m->g_async_lock. */
static bool lpw_http_cancelled_locked(LpwAsyncManager *m, uint64_t req_id) {
    if(is_req_cancelled_locked(m, req_id)) return true;
    for(LpwHttpJob *j=m->g_http_jobs;j;j=j->next)
        if(j->req_id==req_id && InterlockedCompareExchange(&j->cancelled,0,0)) return true;
    return false;
}

static bool lpw_async_enqueue(LpwAsyncManager *m, uint64_t tag, uint64_t req_id, uint64_t code,
                              const char *payload, size_t payload_len, bool redraw_only) {
    if(lpw_async_faulted(m))return false;
    bool http_span = !redraw_only && tag >= 11u && tag <= 14u;
    LpByteBuf admission;
    lp_buf_init(&admission);
    bool admitted = redraw_only || lp_codec_encode_effect_resp(tag, req_id, code,
        payload, payload_len, &admission);
    lp_buf_free(&admission);
    /* Queue memory bound is separate from the actual codec admission limit. */
    bool queue_too_large = http_span && payload_len > 262144u;
    bool invalid_response = http_span && (!admitted || queue_too_large);
    if (!http_span && !admitted) return false;
    HINTERNET abort_request = NULL;
    if (http_span) {
        AcquireSRWLockExclusive(&m->g_async_lock);
        for (LpwHttpJob *job = m->g_http_jobs; job; job = job->next) {
            if (job->req_id != req_id) continue;
            if (InterlockedCompareExchange(&job->response_failed,0,0)) { ReleaseSRWLockExclusive(&m->g_async_lock); return true; }
            if (invalid_response) {
                InterlockedExchange(&job->response_failed,1); abort_request=job->request; job->request=NULL;
            }
            break;
        }
        ReleaseSRWLockExclusive(&m->g_async_lock);
    }
    if (abort_request) WinHttpCloseHandle(abort_request);
    if (invalid_response) {
        AcquireSRWLockExclusive(&m->g_async_lock);m->completion_fault=true;WakeAllConditionVariable(&m->g_async_cv);ReleaseSRWLockExclusive(&m->g_async_lock);return false;

    }
    LpwAsyncEvent *e = (LpwAsyncEvent *)calloc(1, sizeof(*e));
    if (!e) { AcquireSRWLockExclusive(&m->g_async_lock);m->completion_fault=true;WakeAllConditionVariable(&m->g_async_cv);ReleaseSRWLockExclusive(&m->g_async_lock);return false; }
    e->http_span = http_span;
    e->tag = tag;
    e->req_id = req_id;
    e->code = code;
    e->redraw_only = redraw_only;
    if (redraw_only) { payload = ""; payload_len = 0; }
    e->payload=(char *)malloc(payload_len+1);
    if(!e->payload){free(e);AcquireSRWLockExclusive(&m->g_async_lock);m->completion_fault=true;WakeAllConditionVariable(&m->g_async_cv);ReleaseSRWLockExclusive(&m->g_async_lock);return false;}
    if(payload_len)memcpy(e->payload,payload,payload_len);
    e->payload[payload_len]=0;e->payload_len=payload_len;

    AcquireSRWLockExclusive(&m->g_async_lock);
    bool worker = false;
    if (http_span) {
        for (LpwHttpJob *job = m->g_http_jobs; job; job = job->next) {
            if (job->req_id == req_id && job->thread &&
                GetThreadId(job->thread) == GetCurrentThreadId()) { worker = true; break; }
        }
        while (!m->completion_fault && !m->g_http_stopped && (tag == 14u || !lpw_http_cancelled_locked(m, req_id)) &&
               (m->g_http_queued_count >= 64u || payload_len > 262144u - m->g_http_queued_bytes)) {
            /* UI-side local files/errors/cancel ACKs must never block the consumer. */
            if (!worker) {
                m->completion_fault=true;WakeAllConditionVariable(&m->g_async_cv);ReleaseSRWLockExclusive(&m->g_async_lock); free(e->payload); free(e); return false;
            }
            SleepConditionVariableSRW(&m->g_async_cv, &m->g_async_lock, INFINITE, 0);
        }
    }
    if (http_span && (m->completion_fault || m->g_http_stopped ||
        (tag != 14u && lpw_http_cancelled_locked(m, req_id)))) {
        ReleaseSRWLockExclusive(&m->g_async_lock);
        free(e->payload);
        free(e);
        return true;
    }
    if (http_span) { m->g_http_queued_count++; m->g_http_queued_bytes += payload_len; }
    if (m->g_async_last) m->g_async_last->next = e;
    else m->g_async_first = e;
    m->g_async_last = e;
    void *hwnd = m->g_async_hwnd;
    WakeAllConditionVariable(&m->g_async_cv);
    ReleaseSRWLockExclusive(&m->g_async_lock);

    if (hwnd) PostMessageW((HWND)hwnd, WM_APP + 8, 0, 0);
    return true;
}

static void reap_finished_http_jobs(LpwAsyncManager *m) {
    HANDLE to_join[64];
    size_t join_cnt = 0;
    AcquireSRWLockExclusive(&m->g_async_lock);
    LpwHttpJob **pp = &m->g_http_jobs;
    while (*pp && join_cnt < 64) {
        LpwHttpJob *j = *pp;
        if (j->done) {
            *pp = j->next;
            if (j->thread) to_join[join_cnt++] = j->thread;
            free(j->exe_dir);
            free(j->method);
            free(j->url);
            lp_wire_free_headers(j->headers, j->header_count);
            free(j->body);
            free(j);
        } else {
            pp = &j->next;
        }
    }
    ReleaseSRWLockExclusive(&m->g_async_lock);
    for (size_t i = 0; i < join_cnt; i++) {
        WaitForSingleObject(to_join[i], INFINITE);
        CloseHandle(to_join[i]);
    }
}

void lpw_async_set_window(LpwAsyncManager *m, void *hwnd) {
    bool has_pending = false;
    AcquireSRWLockExclusive(&m->g_async_lock);
    m->g_async_hwnd = hwnd;
    has_pending = (m->g_async_first != NULL);
    ReleaseSRWLockExclusive(&m->g_async_lock);
    if (hwnd && has_pending) PostMessageW((HWND)hwnd, WM_APP + 8, 0, 0);
}

void lpw_async_notify_redraw(LpwAsyncManager *m) {
    lpw_async_enqueue(m, 0, 0, 0, "", 0, true);
}

LpwAsyncEvent *lpw_async_drain(LpwAsyncManager *m) {
    reap_finished_http_jobs(m);
    AcquireSRWLockExclusive(&m->g_async_lock);
    LpwAsyncEvent *list = m->g_async_first;
    m->g_async_first = m->g_async_last = NULL;
    m->g_http_queued_count = m->g_http_queued_bytes = 0;
    WakeAllConditionVariable(&m->g_async_cv);
    ReleaseSRWLockExclusive(&m->g_async_lock);
    return list;
}

void lpw_async_free_events(LpwAsyncEvent *list) {
    while (list) {
        LpwAsyncEvent *next = list->next;
        free(list->payload);
        free(list);
        list = next;
    }
}

bool lpw_async_has_inflight_http(LpwAsyncManager *m) {
    bool any = false;
    AcquireSRWLockExclusive(&m->g_async_lock);
    for (LpwHttpJob *j = m->g_http_jobs; j; j = j->next) {
        if (!j->done && InterlockedCompareExchange(&j->cancelled, 0, 0) == 0) {
            any = true;
            break;
        }
    }
    ReleaseSRWLockExclusive(&m->g_async_lock);
    return any;
}

bool lpw_async_wait(LpwAsyncManager *m, uint32_t timeout_ms) {
    AcquireSRWLockExclusive(&m->g_async_lock);
    if (m->g_async_first == NULL) {
        bool any_job = false;
        for (LpwHttpJob *j = m->g_http_jobs; j; j = j->next) {
            if (!j->done) { any_job = true; break; }
        }
        if (any_job || timeout_ms > 0) {
            SleepConditionVariableSRW(&m->g_async_cv, &m->g_async_lock, timeout_ms, 0);
        }
    }
    bool has_ev = (m->g_async_first != NULL);
    ReleaseSRWLockExclusive(&m->g_async_lock);
    reap_finished_http_jobs(m);
    return has_ev;
}

void lpw_async_shutdown(LpwAsyncManager *m) {
    AcquireSRWLockExclusive(&m->g_async_lock);
    m->g_async_hwnd = NULL;
    m->g_http_stopped = true;
    WakeAllConditionVariable(&m->g_async_cv);
    for (LpwHttpJob *j = m->g_http_jobs; j; j = j->next) {
        InterlockedExchange(&j->cancelled, 1);
        HINTERNET hreq = j->request;
        j->request = NULL;
        if (hreq) WinHttpCloseHandle(hreq);
    }
    ReleaseSRWLockExclusive(&m->g_async_lock);

    for (;;) {
        bool any_alive = false;
        AcquireSRWLockExclusive(&m->g_async_lock);
        for (LpwHttpJob *j = m->g_http_jobs; j; j = j->next) {
            if (!j->done) { any_alive = true; break; }
        }
        if (any_alive) SleepConditionVariableSRW(&m->g_async_cv, &m->g_async_lock, 50, 0);
        ReleaseSRWLockExclusive(&m->g_async_lock);
        reap_finished_http_jobs(m);
        if (!any_alive) break;
    }
    LpwAsyncEvent *ev = lpw_async_drain(m);
    lpw_async_free_events(ev);
    AcquireSRWLockExclusive(&m->g_async_lock);
    m->g_http_stopped = false;
    m->g_cancelled_cnt = 0; m->g_http_admission_closed = false;
    ReleaseSRWLockExclusive(&m->g_async_lock);
}

/* ---- SSE & Streaming Framer ------------------------------------------------------------------ */

typedef struct {
    LpwHttpJob *job;
    bool        is_sse;
    uint64_t    seq;
    SBuf        acc;
    bool        prev_cr;
} LpwStreamFramer;

static void lpw_sf_emit_chunk(LpwStreamFramer *sf, const char *data, size_t len) {
    LpwAsyncManager *m=sf->job->manager;
    if (InterlockedCompareExchange(&sf->job->cancelled, 0, 0) != 0) return;
    size_t off = 0;
    do {
        size_t rem = len - off;
        size_t take = rem > 48000u ? lpw_utf8_complete_len(data + off, 48000u) : rem;
        if (take == 0 && rem > 0) take = 1;
        lpw_async_enqueue(m, 12u, sf->job->req_id, sf->seq++, data + off, take, false);
        off += take;
    } while (off < len && InterlockedCompareExchange(&sf->job->cancelled, 0, 0) == 0);
}

static void lpw_sf_erase_prefix(SBuf *b, size_t n) {
    if (!b->data || n == 0) return;
    if (n >= b->len) {
        b->len = 0;
        b->data[0] = '\0';
    } else {
        memmove(b->data, b->data + n, b->len - n + 1);
        b->len -= n;
    }
}

static void lpw_sf_fail(LpwStreamFramer *sf) {
    LpwAsyncManager *m=sf->job->manager;
    if (InterlockedCompareExchange(&sf->job->response_failed,0,0)) return;
    lpw_async_enqueue(m, 13u,sf->job->req_id,0u,"sse_frame_limit",15u,false);
    AcquireSRWLockExclusive(&m->g_async_lock);
    InterlockedExchange(&sf->job->response_failed,1);
    HINTERNET request=sf->job->request; sf->job->request=NULL;
    ReleaseSRWLockExclusive(&m->g_async_lock);
    if(request) WinHttpCloseHandle(request);
    sf->acc.len=0;
    if(sf->acc.data) sf->acc.data[0]=0;
}

static void lpw_sf_feed(LpwStreamFramer *sf, const char *chunk, size_t len) {
    if (!len || InterlockedCompareExchange(&sf->job->cancelled,0,0) ||
        InterlockedCompareExchange(&sf->job->response_failed,0,0)) return;
    if (sf->is_sse) {
        for (size_t i=0;i<len;i++) {
            char c=chunk[i];
            if(sf->prev_cr) { sf->prev_cr=false; if(c=='\n') continue; }
            if(c=='\r') { c='\n'; sf->prev_cr=true; }
            if(!sb_put(&sf->acc,&c,1)){lpw_sf_fail(sf);return;}
            size_t n=sf->acc.len;
            if(n>=2 && sf->acc.data[n-2]=='\n' && c=='\n') {
                if(n>2) lpw_sf_emit_chunk(sf,sf->acc.data,n-2);
                lpw_sf_erase_prefix(&sf->acc,n);
            } else if(n>lpw_response_budget(12,sf->job->req_id,sf->seq)+1u) { lpw_sf_fail(sf); return; }
            if(InterlockedCompareExchange(&sf->job->cancelled,0,0) ||
               InterlockedCompareExchange(&sf->job->response_failed,0,0)) return;
        }
    } else {
        if(!sb_put(&sf->acc,chunk,len)){lpw_sf_fail(sf);return;}
        size_t ready=lpw_utf8_complete_len(sf->acc.data,sf->acc.len);
        if(ready) { lpw_sf_emit_chunk(sf,sf->acc.data,ready); lpw_sf_erase_prefix(&sf->acc,ready); }
    }
}

static void lpw_sf_finish(LpwStreamFramer *sf) {
    if(InterlockedCompareExchange(&sf->job->cancelled,0,0) ||
       InterlockedCompareExchange(&sf->job->response_failed,0,0)) return;
    if(sf->is_sse) {
        while(sf->acc.len && sf->acc.data[sf->acc.len-1]=='\n') sf->acc.data[--sf->acc.len]=0;
        if(sf->acc.len>LP_DATA_MAX_BYTES) { lpw_sf_fail(sf); return; }
    }
    if(sf->acc.len) lpw_sf_emit_chunk(sf,sf->acc.data,sf->acc.len);
    sf->acc.len=0;
}

static bool ascii_contains_icase(const char *hay, const char *needle) {
    if (!hay || !needle || !*needle) return false;
    size_t nl = strlen(needle);
    for (const char *p = hay; *p; p++) {
        if (_strnicmp(p, needle, nl) == 0) return true;
    }
    return false;
}

static bool lpw_http_parse_headers(const char *raw,LpWireHeader **out,size_t *out_count,bool *out_sse,LpwHttpFraming *framing) {
    if(framing){framing->has_length=false;framing->length=0;}
    LpWireHeader *headers=NULL;size_t count=0,owned_count=0,total=raw?strlen(raw):0;bool first=true,sse=false,has_cl=false,chunked=false;
    uint64_t content_length=0;
    if(out)*out=NULL;if(out_count)*out_count=0;if(out_sse)*out_sse=false;
    if(!raw || !total || total>65536u || !lp_utf8_valid((const uint8_t *)raw,total))return false;
    const char *line=raw,*end=raw+total;
    while(line<end) {
        const char *eol=strstr(line,"\r\n");size_t length=eol?(size_t)(eol-line):(size_t)(end-line);
        if(first){first=false;} else if(!length)break;
        else {
            size_t colon=0;
            if(++count>128u || !lp_http1_field(line,length,&colon))goto failed;
            size_t begin=colon+1,last=length;
            while(begin<last && (line[begin]==' '||line[begin]=='\t'))begin++;
            while(last>begin && (line[last-1]==' '||line[last-1]=='\t'))last--;
            if(colon==14 && !_strnicmp(line,"Content-Length",14)) {
                uint64_t value=0;
                if(!lp_http1_decimal(line+begin,last-begin,&value) || (has_cl && value!=content_length))goto failed;
                has_cl=true;content_length=value;
            } else if(colon==17 && !_strnicmp(line,"Transfer-Encoding",17)) {
                if(chunked || last-begin!=7 || _strnicmp(line+begin,"chunked",7))goto failed;
                chunked=true;
            }
            if(out) {
                LpWireHeader *grown=(LpWireHeader *)realloc(headers,count*sizeof(*headers));
                if(!grown)goto failed;headers=grown;owned_count=count;headers[count-1].key=NULL;headers[count-1].val=NULL;
                headers[count-1].key=(char *)malloc(colon+1);headers[count-1].val=(char *)malloc(last-begin+1);
                if(!headers[count-1].key||!headers[count-1].val)goto failed;
                memcpy(headers[count-1].key,line,colon);headers[count-1].key[colon]=0;
                memcpy(headers[count-1].val,line+begin,last-begin);headers[count-1].val[last-begin]=0;
                if(colon==12 && !_strnicmp(line,"Content-Type",12))sse=ascii_contains_icase(headers[count-1].val,"text/event-stream");
            }
        }
        if(!eol)break;line=eol+2;
    }
    if(has_cl&&chunked)goto failed;
    if(framing){framing->has_length=has_cl;framing->length=content_length;}
    if(out)*out=headers;if(out_count)*out_count=count;if(out_sse)*out_sse=sse;return true;
failed:
    if(headers)lp_wire_free_headers(headers,owned_count);return false;
}

static bool lpw_http_response_headers(HINTERNET request,LpWireHeader **out,size_t *out_count,bool *out_sse,LpwHttpFraming *framing) {
    DWORD bytes=0;
    WinHttpQueryHeaders(request,WINHTTP_QUERY_RAW_HEADERS_CRLF,WINHTTP_HEADER_NAME_BY_INDEX,NULL,&bytes,WINHTTP_NO_HEADER_INDEX);
    if(GetLastError()!=ERROR_INSUFFICIENT_BUFFER || !bytes || bytes>2u*(32768u+1u))return false;
    wchar_t *wide=(wchar_t *)calloc((size_t)bytes+sizeof(wchar_t),1);if(!wide)return false;
    bool queried=WinHttpQueryHeaders(request,WINHTTP_QUERY_RAW_HEADERS_CRLF,WINHTTP_HEADER_NAME_BY_INDEX,wide,&bytes,WINHTTP_NO_HEADER_INDEX)!=FALSE;
    if(!queried || bytes%sizeof(wchar_t)){free(wide);return false;}
    size_t chars=bytes/sizeof(wchar_t);
    while(chars && !wide[chars-1])chars--;
    if(!chars){free(wide);return false;}
    for(size_t i=0;i<chars;i++)if(!wide[i]){free(wide);return false;}
    int needed=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,wide,(int)chars,NULL,0,NULL,NULL);
    if(needed<=0 || needed>65536){free(wide);return false;}
    char *text=(char *)malloc((size_t)needed+1u);
    if(!text){free(wide);return false;}
    bool converted=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,wide,(int)chars,text,needed,NULL,NULL)==needed;
    free(wide);text[needed]=0;
    bool valid=converted && lpw_http_parse_headers(text,out,out_count,out_sse,framing);free(text);return valid;
}

/* WinHTTP owns resolution and method rewriting. This callback handles caller
 * credential boundaries before the native redirect is sent. The closing event
 * is the final callback barrier, so job storage outlives every notification. */
static void CALLBACK lpw_http_redirect_callback(HINTERNET request,DWORD_PTR context,DWORD state,
                                               LPVOID information,DWORD length) {
    LpwHttpJob *job=(LpwHttpJob *)context;
    if(!job)return;
    LpwAsyncManager *m=job->manager;
    if(state==WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING){SetEvent(job->redirect_closed);return;}
    if(state!=WINHTTP_CALLBACK_STATUS_REDIRECT)return;
    bool valid=information && length && length<=65536u;
    URL_COMPONENTS target;memset(&target,0,sizeof(target));target.dwStructSize=sizeof(target);
    target.dwHostNameLength=target.dwUserNameLength=target.dwPasswordLength=(DWORD)-1;
    const wchar_t *url=(const wchar_t *)information;
    if(valid && !url[length-1])length--;
    if(!length || !valid || !WinHttpCrackUrl(url,length,0,&target) || !target.dwHostNameLength ||
       target.dwUserNameLength || target.dwPasswordLength ||
       (target.nScheme!=INTERNET_SCHEME_HTTP && target.nScheme!=INTERNET_SCHEME_HTTPS) ||
       (job->redirect_origin_scheme==INTERNET_SCHEME_HTTPS && target.nScheme==INTERNET_SCHEME_HTTP))valid=false;
    if(valid) {
        bool same=target.nScheme==job->redirect_origin_scheme && target.nPort==job->redirect_origin_port &&
            CompareStringOrdinal(target.lpszHostName,(int)target.dwHostNameLength,
                                 job->redirect_origin_host,-1,TRUE)==CSTR_EQUAL;
        if(!same)InterlockedExchange(&job->redirect_crossed,1);
        if(InterlockedCompareExchange(&job->redirect_crossed,0,0)) {
            const wchar_t *remove[]={L"Authorization:",L"Cookie:",L"Proxy-Authorization:"};
            for(size_t i=0;i<sizeof(remove)/sizeof(*remove);i++) {
                if(!WinHttpAddRequestHeaders(request,remove[i],(DWORD)-1,WINHTTP_ADDREQ_FLAG_REPLACE) &&
                   GetLastError()!=ERROR_WINHTTP_HEADER_NOT_FOUND){valid=false;break;}
            }
        }
    }
    if(valid) {
        DWORD code=0,bytes=sizeof(code);
        if(!WinHttpQueryHeaders(request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,
            WINHTTP_HEADER_NAME_BY_INDEX,&code,&bytes,WINHTTP_NO_HEADER_INDEX))valid=false;
        bool dropped=InterlockedCompareExchange(&job->redirect_dropped_body,0,0)!=0;
        if(!dropped && (((code==301 || code==302) && !_stricmp(job->method,"POST")) ||
            (code==303 && _stricmp(job->method,"HEAD")))) {
            InterlockedExchange(&job->redirect_dropped_body,1);dropped=true;
        }
        if(valid && dropped) {
            const wchar_t *remove[]={L"Content-Encoding:",L"Content-Language:",L"Content-Location:",
                L"Content-Type:",L"Content-Length:",L"Digest:",L"Last-Modified:"};
            for(size_t i=0;i<sizeof(remove)/sizeof(*remove);i++) {
                if(!WinHttpAddRequestHeaders(request,remove[i],(DWORD)-1,WINHTTP_ADDREQ_FLAG_REPLACE) &&
                   GetLastError()!=ERROR_WINHTTP_HEADER_NOT_FOUND){valid=false;break;}
            }
        }
    }
    if(!valid) {
        InterlockedExchange(&job->redirect_failed,1);
        AcquireSRWLockExclusive(&m->g_async_lock);
        HINTERNET closing=job->request==request?job->request:NULL;
        if(closing)job->request=NULL;
        ReleaseSRWLockExclusive(&m->g_async_lock);
        if(closing)WinHttpCloseHandle(closing);
    }
}

static DWORD WINAPI lpw_http_worker(void *param) {
    LpwHttpJob *j = (LpwHttpJob *)param;
    LpwAsyncManager *m=j->manager;
    wchar_t *wurl = lpw_utf8_to_wide(j->url);
    wchar_t *wmethod = lpw_utf8_to_wide(j->method && *j->method ? j->method : "GET");
    URL_COMPONENTS uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    wchar_t extra[2048] = {0};
    uc.lpszHostName = host; uc.dwHostNameLength = (DWORD)(sizeof(host) / sizeof(host[0]));
    uc.lpszUrlPath = path; uc.dwUrlPathLength = (DWORD)(sizeof(path) / sizeof(path[0]));
    uc.lpszExtraInfo = extra; uc.dwExtraInfoLength = (DWORD)(sizeof(extra) / sizeof(extra[0]));

    HINTERNET ses = NULL, con = NULL, req = NULL;
    uint64_t status = 0;
    LpWireHeader *resp_hs = NULL;
    size_t resp_hcnt = 0;
    bool is_sse = false;
    LpwHttpFraming framing={0};
    uint64_t received_bytes=0;
    const char *err_msg = "network_error";

    if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) goto cleanup;
    if (!WinHttpCrackUrl(wurl, 0, 0, &uc)) { err_msg = "invalid_url"; goto fail; }

    ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                      WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) ses = WinHttpOpen(L"Lakeport-Desktop-Windows/1", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                                WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) { err_msg = "winhttp_open_failed"; goto fail; }

    if (j->is_stream) {
        /* Infinite receive timeout for SSE/streaming; httpCancel unblocks via WinHttpCloseHandle */
        WinHttpSetTimeouts(ses, 10000, 10000, 15000, 0);
    } else {
        WinHttpSetTimeouts(ses, 10000, 10000, 15000, 30000);
    }

    con = WinHttpConnect(ses, host, uc.nPort, 0);
    if (!con) { err_msg = "connect_failed"; goto fail; }

    wchar_t full_path[4096];
    full_path[0] = 0;
    wcsncat(full_path, path[0] ? path : L"/", 2047);
    wcsncat(full_path, extra, 2047);
    req = WinHttpOpenRequest(con, wmethod, full_path, NULL, WINHTTP_NO_REFERER,
                             WINHTTP_DEFAULT_ACCEPT_TYPES,
                             uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!req) { err_msg = "open_request_failed"; goto fail; }
    DWORD maximum_redirects=5,redirect_policy=WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP;
    if (!lpw_http_header_policy(req) ||
        !WinHttpSetOption(req,WINHTTP_OPTION_MAX_HTTP_AUTOMATIC_REDIRECTS,&maximum_redirects,sizeof(maximum_redirects)) ||
        !WinHttpSetOption(req,WINHTTP_OPTION_REDIRECT_POLICY,&redirect_policy,sizeof(redirect_policy))) {
        WinHttpCloseHandle(req);req=NULL;err_msg="redirect_policy_unavailable";goto fail;
    }
    wcscpy(j->redirect_origin_host,host);j->redirect_origin_port=uc.nPort;j->redirect_origin_scheme=uc.nScheme;
    j->redirect_closed=CreateEventW(NULL,TRUE,FALSE,NULL);
    DWORD_PTR redirect_context=(DWORD_PTR)j;
    if(!j->redirect_closed || !WinHttpSetOption(req,WINHTTP_OPTION_CONTEXT_VALUE,&redirect_context,sizeof(redirect_context)) ||
       WinHttpSetStatusCallback(req,lpw_http_redirect_callback,
           WINHTTP_CALLBACK_FLAG_REDIRECT|WINHTTP_CALLBACK_FLAG_HANDLES,0)==WINHTTP_INVALID_STATUS_CALLBACK) {
        if(j->redirect_closed){CloseHandle(j->redirect_closed);j->redirect_closed=NULL;}
        WinHttpCloseHandle(req);req=NULL;err_msg="redirect_policy_unavailable";goto fail;
    }

    AcquireSRWLockExclusive(&m->g_async_lock);
    if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) {
        ReleaseSRWLockExclusive(&m->g_async_lock);
        WinHttpCloseHandle(req);
        req = NULL;
        goto cleanup;
    }
    j->request = req;
    ReleaseSRWLockExclusive(&m->g_async_lock);

    for (size_t i = 0; i < j->header_count; i++) {
        const char *hk=j->headers[i].key,*hv=j->headers[i].val;
        if(!_stricmp(hk,"Content-Length"))continue; /* WinHTTP owns the actual body length. */
        bool repeated=false;for(size_t k=0;k<i;k++)if(!_stricmp(hk,j->headers[k].key)){repeated=true;break;}
        size_t lcap=strlen(hk)+strlen(hv)+5u;char *line=(char *)malloc(lcap);
        if(!line){err_msg="oom";goto fail;}
        snprintf(line,lcap,"%s: %s\r\n",hk,hv);wchar_t *wide=lpw_utf8_to_wide(line);free(line);
        DWORD flags=WINHTTP_ADDREQ_FLAG_ADD;
        if(repeated)flags|=!_stricmp(hk,"Cookie")?WINHTTP_ADDREQ_FLAG_COALESCE_WITH_SEMICOLON:WINHTTP_ADDREQ_FLAG_COALESCE_WITH_COMMA;
        else if(*hv)flags|=WINHTTP_ADDREQ_FLAG_REPLACE;
        bool added=wide && WinHttpAddRequestHeaders(req,wide,(DWORD)-1,flags);free(wide);
        if(!added){err_msg="request_header_unavailable";goto fail;}
    }

    DWORD blen = (DWORD)j->body_len;
    if (!WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0,
                            blen ? (LPVOID)j->body : WINHTTP_NO_REQUEST_DATA, blen, blen, (DWORD_PTR)j)) {
        err_msg = "send_failed";
        goto fail;
    }
    if (!WinHttpReceiveResponse(req, NULL)) {
        err_msg = "receive_failed";
        goto fail;
    }

    DWORD code = 0, csz = sizeof(code);
    if (!WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX, &code, &csz, WINHTTP_NO_HEADER_INDEX)) {
        err_msg = "status_failed";
        goto fail;
    }
    status = (uint64_t)code;
    if(code<200 || code>=600){err_msg="unsupported_http_status";goto fail;}

    if(!lpw_http_response_headers(req,&resp_hs,&resp_hcnt,&is_sse,&framing)){err_msg="invalid_or_large_headers";goto fail;}
    /* A malformed nonempty Location may be returned as an unfollowed 3xx
     * without a redirect callback. Do not report that as a completed follow. */
    if(status==301 || status==302 || status==303 || status==307 || status==308) {
        for(size_t i=0;i<resp_hcnt;i++)if(!_stricmp(resp_hs[i].key,"Location") && *resp_hs[i].val) {
            err_msg="invalid_or_disallowed_redirect";goto fail;
        }
    }

    if(status==204 || status==304 || !_stricmp(j->method,"HEAD"))framing.has_length=false;
    if (!j->is_stream) {
        SBuf b = {0};
        sb_put(&b, "", 0);
        for (;;) {
            if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) { free(b.data); goto cleanup; }
            DWORD avail = 0;
            if (!WinHttpQueryDataAvailable(req, &avail)) { free(b.data); err_msg = "read_failed"; goto fail; }
            if (avail == 0) break;
            DWORD want = avail > 16384u ? 16384u : avail;
            char *chunk = (char *)malloc(want);
            if (!chunk) { free(b.data); err_msg = "oom"; goto fail; }
            DWORD rd = 0;
            if (!WinHttpReadData(req, chunk, want, &rd) || rd == 0) {
                free(chunk);
                if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) { free(b.data); goto cleanup; }
                free(b.data);
                err_msg = "read_failed";
                goto fail;
            }
            if (rd > LP_DATA_MAX_BYTES || b.len > LP_DATA_MAX_BYTES - rd) {
                free(chunk);free(b.data);err_msg="response_wire_limit";status=0;goto fail;
            }
            if(!sb_put(&b,chunk,rd)){free(chunk);free(b.data);err_msg="oom";goto fail;}
            free(chunk);
        }
        if(framing.has_length && (uint64_t)b.len!=framing.length){free(b.data);err_msg="incomplete_body";goto fail;}
        if (InterlockedCompareExchange(&j->cancelled, 0, 0) == 0) {
            char *enc_h = lp_wire_encode_headers(resp_hs, resp_hcnt);
            if (!enc_h) {free(b.data);err_msg="oom";goto fail;}
            if (!lp_utf8_valid((const uint8_t *)b.data,b.len)) {
                free(enc_h);free(b.data);err_msg="invalid_utf8_response";status=0;goto fail;
            }
            size_t packed_len=0;
            char *packed = lp_wire_pack_pair_n(enc_h ? enc_h : "",enc_h?strlen(enc_h):0,b.data?b.data:"",b.len,&packed_len);
            if(!packed){free(enc_h);free(b.data);err_msg="oom";goto fail;}
            lpw_async_enqueue(m, 11u, j->req_id, status, packed, packed_len, false);
            free(packed);
            free(enc_h);
        }
        free(b.data);
    } else {
        LpwStreamFramer sf;
        memset(&sf, 0, sizeof(sf));
        sf.job = j;
        sf.is_sse = is_sse;
        sb_put(&sf.acc, "", 0);
        for (;;) {
            if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) { free(sf.acc.data); goto cleanup; }
            DWORD avail = 0;
            if (!WinHttpQueryDataAvailable(req, &avail)) {
                free(sf.acc.data);
                if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) goto cleanup;
                err_msg = "stream_read_error";
                goto fail;
            }
            if (avail == 0) break;
            DWORD want = avail > 4096u ? 4096u : avail;
            char chunk[4096];
            DWORD rd = 0;
            if (!WinHttpReadData(req, chunk, want, &rd) || rd == 0) {
                free(sf.acc.data);
                if (InterlockedCompareExchange(&j->cancelled, 0, 0) != 0) goto cleanup;
                err_msg = "stream_read_error";
                goto fail;
            }
            if(UINT64_MAX-received_bytes<rd || (framing.has_length && received_bytes+rd>framing.length)){free(sf.acc.data);err_msg="invalid_body_length";goto fail;}
            received_bytes+=rd;
            lpw_sf_feed(&sf, chunk, rd);
        }
        if(framing.has_length && received_bytes!=framing.length){free(sf.acc.data);err_msg="incomplete_body";goto fail;}
        lpw_sf_finish(&sf);
        free(sf.acc.data);
        if (InterlockedCompareExchange(&j->cancelled, 0, 0) == 0) {
            lpw_async_enqueue(m, 13u, j->req_id, status, "", 0, false);
        }
    }
    goto cleanup;

fail:
    if(InterlockedCompareExchange(&j->redirect_failed,0,0))err_msg="invalid_or_disallowed_redirect";
    if (InterlockedCompareExchange(&j->cancelled, 0, 0) == 0) {
        if (!j->is_stream) {
            char body_json[256];
            snprintf(body_json, sizeof(body_json), "{\"ok\":false,\"error\":\"%s\"}", err_msg);
            char *packed = lp_wire_pack_pair("", body_json);
            lpw_async_enqueue(m, 11u, j->req_id, 0u, packed ? packed : "|", packed ? strlen(packed) : 1u, false);
            free(packed);
        } else {
            lpw_async_enqueue(m, 13u, j->req_id, 0u, err_msg, strlen(err_msg), false);
        }
    }

cleanup:
    lp_wire_free_headers(resp_hs, resp_hcnt);
    free(wurl);
    free(wmethod);
    AcquireSRWLockExclusive(&m->g_async_lock);
    HINTERNET hreq = j->request;
    j->request = NULL;
    ReleaseSRWLockExclusive(&m->g_async_lock);
    if (hreq) WinHttpCloseHandle(hreq);
    if(j->redirect_closed) {
        WaitForSingleObject(j->redirect_closed,INFINITE);
        CloseHandle(j->redirect_closed);j->redirect_closed=NULL;
    }
    if (con) WinHttpCloseHandle(con);
    if (ses) WinHttpCloseHandle(ses);

    AcquireSRWLockExclusive(&m->g_async_lock);
    j->done = true;
    WakeAllConditionVariable(&m->g_async_cv);
    ReleaseSRWLockExclusive(&m->g_async_lock);
    return 0;
}

static bool lpw_http_async_execute_spans(LpwAsyncManager *m, const char *exe_dir, uint64_t op_tag, uint64_t req_id,
                            const char *arg1, size_t arg1_len, const char *arg2, size_t arg2_len) {
    bool admitted = true;
#define LPW_HTTP_ENQUEUE(...) do { if (!lpw_async_enqueue(m, __VA_ARGS__)) admitted = false; } while (0)
    reap_finished_http_jobs(m);

    if (op_tag == 14u) { /* httpCancel */
        char *end = NULL;
        uint64_t target_id = _strtoui64(arg1 ? arg1 : "", &end, 10);
        if (!arg1 || !*arg1 || !end || *end) return admitted;

        HINTERNET to_close = NULL;
        AcquireSRWLockExclusive(&m->g_async_lock);
        bool recorded = mark_req_cancelled_locked(m, target_id);
        /* Strip any queued un-drained HTTP responses/chunks for target_id */
        LpwAsyncEvent **ep = &m->g_async_first;
        m->g_async_last = NULL;
        while (*ep) {
            LpwAsyncEvent *ev = *ep;
            if (!ev->redraw_only && (ev->tag == 11u || ev->tag == 12u || ev->tag == 13u) && ev->req_id == target_id) {
                *ep = ev->next;
                if (ev->http_span) { m->g_http_queued_count--; m->g_http_queued_bytes -= ev->payload_len; }
                free(ev->payload);
                free(ev);
            } else {
                m->g_async_last = ev;
                ep = &ev->next;
            }
        }
        for (LpwHttpJob *j = m->g_http_jobs; j; j = j->next) {
            if (j->req_id == target_id) {
                InterlockedExchange(&j->cancelled, 1);
                if (j->request) {
                    to_close = j->request;
                    j->request = NULL;
                }
                break;
            }
        }
        WakeAllConditionVariable(&m->g_async_cv);
        ReleaseSRWLockExclusive(&m->g_async_lock);
        if (to_close) WinHttpCloseHandle(to_close);
        if (!recorded) return false;
        LPW_HTTP_ENQUEUE(14u, req_id, target_id, "", 0, false);
        return admitted;
    }

    if (op_tag != 12u && op_tag != 13u) return admitted;
    bool is_stream = (op_tag == 13u);
    AcquireSRWLockExclusive(&m->g_async_lock);
    bool closed = m->g_http_admission_closed || m->g_http_stopped;
    bool cancelled = is_req_cancelled_locked(m, req_id),duplicate=false;
    for(LpwHttpJob *live=m->g_http_jobs;live;live=live->next)
        if(live->req_id==req_id&&!live->done)duplicate=true;
    ReleaseSRWLockExclusive(&m->g_async_lock);
    if (closed) return false;
    if (cancelled) return true;
    if (duplicate) return false;

    char *method = NULL, *url = NULL;
    char *enc_hdrs = NULL, *req_body = NULL;
    size_t enc_hdrs_len = 0, req_body_len = 0;
    size_t method_len=0,url_len=0;
    if (!lp_wire_unpack_pair_n(arg1,arg1_len,&method,&method_len,&url,&url_len) ||
        !lp_wire_unpack_pair_n(arg2,arg2_len,&enc_hdrs,&enc_hdrs_len,&req_body,&req_body_len) ||
        memchr(method,0,method_len) || memchr(url,0,url_len) || memchr(enc_hdrs,0,enc_hdrs_len)) {
        free(method); free(url); free(enc_hdrs); free(req_body);
        if (!is_stream) {
            char *p = lp_wire_pack_pair("", "{\"ok\":false,\"error\":\"bad_wire_pair\"}");
            LPW_HTTP_ENQUEUE(11u, req_id, 400u, p ? p : "|", p ? strlen(p) : 1u, false);
            free(p);
        } else {
            LPW_HTTP_ENQUEUE(13u, req_id, 400u, "bad_wire_pair", 13u, false);
        }
        return admitted;
    }

    LpWireHeader *hdrs = NULL;
    size_t hdr_cnt = 0;
    LpHttpHeaderDecodeResult decoded=lp_http_request_decode_headers(enc_hdrs,enc_hdrs_len,&hdrs,&hdr_cnt);
    free(enc_hdrs);
    if(decoded!=LP_HTTP_HEADERS_OK) {
        const char *reason=lp_http_request_header_error(decoded);
        if(is_stream)LPW_HTTP_ENQUEUE(13u,req_id,0u,reason,strlen(reason),false);
        else {
            char *packed=lp_wire_pack_pair("",reason);
            if(packed){LPW_HTTP_ENQUEUE(11u,req_id,0u,packed,strlen(packed),false);free(packed);}
            else admitted=false;
        }
        free(method);free(url);free(req_body);return admitted;
    }
    if(!lpw_http_request_metadata(method,hdrs,hdr_cnt,req_body_len)) {
        const char *reason=is_stream?"invalid_http_request_metadata":"|invalid_http_request_metadata";
        LPW_HTTP_ENQUEUE(is_stream?13u:11u,req_id,0u,reason,strlen(reason),false);
        free(method);free(url);free(req_body);lp_wire_free_headers(hdrs,hdr_cnt);return admitted;
    }

    /* URI fragments are client-side references, never part of an HTTP target.
     * Keep percent-encoded %23 octets untouched. Local legacy file paths retain
     * their separate existing interpretation. */
    if(!strncmp(url,"http://",7) || !strncmp(url,"https://",8)) {
        char *fragment=strchr(url,'#');if(fragment)*fragment=0;
    }

    /* Local file:// or '/'-relative asset reads settle deterministically */
    if (url && (strncmp(url, "file://", 7) == 0 || url[0] == '/')) {
        const char *fpath = strncmp(url, "file://", 7) == 0 ? (url + 7) : url;
        if (fpath[0] == '/' && fpath[1] && fpath[2] == ':') fpath++;
        char resolved[2048];
        if (url[0] == '/' && !lpw_file_readable(fpath)) {
            snprintf(resolved, sizeof(resolved), "%s%s", exe_dir ? exe_dir : ".", fpath);
            for (char *c = resolved; *c; c++) if (*c == '/') *c = '\\';
            fpath = resolved;
        }
        size_t flen = 0;
        bool exceeded=false;
        uint8_t *raw = lpw_http_read_file_bounded(fpath,LP_DATA_MAX_BYTES,&flen,&exceeded);
        if(exceeded) {
            const char *reason=is_stream?"response_wire_limit":"|response_wire_limit";
            LPW_HTTP_ENQUEUE(is_stream?13u:11u,req_id,0u,reason,strlen(reason),false);
            free(method);free(url);free(req_body);lp_wire_free_headers(hdrs,hdr_cnt);return admitted;
        }
        if (!is_stream) {
            if (raw) {
                bool invalid = !lp_utf8_valid(raw,flen), large = flen > LP_DATA_MAX_BYTES;
                const char *data = invalid || large ? (large?"response_wire_limit":"invalid_utf8_response") : (const char *)raw;
                size_t data_len = invalid || large ? strlen(data) : flen, packed_len=0;
                char *packed=lp_wire_pack_pair_n("",0,data,data_len,&packed_len);
                if(!packed)admitted=false;
                else LPW_HTTP_ENQUEUE(11u,req_id,invalid||large?0u:200u,packed,packed_len,false);
                free(packed); free(raw);
            } else {
                char *packed = lp_wire_pack_pair("", "{\"ok\":false,\"error\":\"not_found\"}");
                LPW_HTTP_ENQUEUE(11u, req_id, 404u, packed ? packed : "|", packed ? strlen(packed) : 1u, false);
                free(packed);
            }
        } else {
            if (raw) {
                if (flen > LP_DATA_MAX_BYTES || !lp_utf8_valid(raw,flen)) {
                    const char *reason=flen>LP_DATA_MAX_BYTES?"response_wire_limit":"invalid_utf8_response";
                    LPW_HTTP_ENQUEUE(13u,req_id,0u,reason,strlen(reason),false);
                } else {
                    if(flen)LPW_HTTP_ENQUEUE(12u,req_id,0u,(const char *)raw,flen,false);
                    LPW_HTTP_ENQUEUE(13u,req_id,200u,"",0,false);
                }
                free(raw);
            } else {
                LPW_HTTP_ENQUEUE(13u, req_id, 404u, "not_found", 9u, false);
            }
        }
        free(method); free(url); free(req_body);
        lp_wire_free_headers(hdrs, hdr_cnt);
        return admitted;
    }

    const char *offline = getenv("LAKEPORT_HTTP_OFFLINE");
    if (offline && strcmp(offline, "1") == 0) {
        size_t cap = strlen(url) + strlen(method) + 160;
        char *off = (char *)malloc(cap);
        snprintf(off, cap, "{\"ok\":true,\"offline\":true,\"method\":\"%s\",\"url\":\"%s\"}", method, url);
        if (!is_stream) {
            char *packed = lp_wire_pack_pair("", off);
            LPW_HTTP_ENQUEUE(11u, req_id, 200u, packed ? packed : "|", packed ? strlen(packed) : 1u, false);
            free(packed);
        } else {
            LPW_HTTP_ENQUEUE(12u, req_id, 0u, off, strlen(off), false);
            LPW_HTTP_ENQUEUE(13u, req_id, 200u, "", 0, false);
        }
        free(off); free(method); free(url); free(req_body);
        lp_wire_free_headers(hdrs, hdr_cnt);
        return admitted;
    }

    LpwHttpJob *j = (LpwHttpJob *)calloc(1, sizeof(*j));
    if (!j) {
        free(method); free(url); free(req_body);
        lp_wire_free_headers(hdrs, hdr_cnt);
        return false;
    }
    j->req_id = req_id;
    j->is_stream = is_stream;
    j->manager=m;
    j->exe_dir = _strdup(exe_dir ? exe_dir : ".");
    if(!j->exe_dir) {free(j);free(method);free(url);free(req_body);lp_wire_free_headers(hdrs,hdr_cnt);return false;}
    j->method = method;
    j->url = url;
    j->headers = hdrs;
    j->header_count = hdr_cnt;
    j->body = req_body;
    j->body_len = req_body_len;

    AcquireSRWLockExclusive(&m->g_async_lock);
    size_t active=0;const char *reason=NULL;
    for(LpwHttpJob *cur=m->g_http_jobs;cur;cur=cur->next) {
        if(!cur->done) {active++;if(cur->req_id==req_id) reason="duplicate_http_id";}
    }
    if(!reason && active>=4u) reason="http_concurrency_limit";
    closed=m->g_http_admission_closed || m->g_http_stopped;
    cancelled=is_req_cancelled_locked(m, req_id);
    if(closed || cancelled || reason) {
        ReleaseSRWLockExclusive(&m->g_async_lock);
        free(j->exe_dir);free(j->method);free(j->url);free(j->body);
        lp_wire_free_headers(j->headers,j->header_count);free(j);
        if(closed || (reason && strcmp(reason,"duplicate_http_id")==0)) return false;
        if(cancelled) return admitted;
        if(is_stream) LPW_HTTP_ENQUEUE(13u,req_id,0u,reason,strlen(reason),false);
        else {char *p=lp_wire_pack_pair("",reason);if(!p)return false;
            LPW_HTTP_ENQUEUE(11u,req_id,0u,p,strlen(p),false);free(p);}
        return admitted;
    }
    j->next = m->g_http_jobs;
    m->g_http_jobs = j;
    j->thread = CreateThread(NULL, 0, lpw_http_worker, j, 0, NULL);
    bool thread_error = !j->thread;
    if (thread_error) j->done = true;
    ReleaseSRWLockExclusive(&m->g_async_lock);
    if(thread_error) {
        const char *thread_reason=is_stream?"thread_error":"|thread_error";
        LPW_HTTP_ENQUEUE(is_stream?13u:11u,req_id,0u,thread_reason,strlen(thread_reason),false);
    }
    return admitted;
#undef LPW_HTTP_ENQUEUE
}

bool lpw_http_async_execute_request(LpwAsyncManager *m, const char *exe_dir,const LpEffectReq *r) {
    if(lpw_async_faulted(m))return false;
    if(!r || (r->op_tag!=12 && r->op_tag!=13 && r->op_tag!=14) || !r->arg_lengths_known ||
       (r->arg1_len && !r->arg1) || (r->arg2_len && !r->arg2) ||
       r->arg1_len>LP_DATA_MAX_BYTES || r->arg2_len>LP_DATA_MAX_BYTES) return false;
    const char *a=r->arg1?r->arg1:"",*b=r->arg2?r->arg2:"";
    if(!lp_utf8_valid((const uint8_t *)a,r->arg1_len) || !lp_utf8_valid((const uint8_t *)b,r->arg2_len) || memchr(a,0,r->arg1_len))return false;
    if(r->op_tag==14) {
        if(!r->arg1_len || r->arg2_len)return false;uint64_t n=0;
        for(size_t i=0;i<r->arg1_len;i++){unsigned char c=(unsigned char)a[i];if(c<'0'||c>'9'||n>(UINT64_MAX-(c-'0'))/10u)return false;n=n*10u+(c-'0');}
    }
    char *aa=(char *)malloc(r->arg1_len+1),*bb=(char *)malloc(r->arg2_len+1);
    if(!aa||!bb){free(aa);free(bb);return false;}
    if(r->arg1_len)memcpy(aa,a,r->arg1_len);aa[r->arg1_len]=0;
    if(r->arg2_len)memcpy(bb,b,r->arg2_len);bb[r->arg2_len]=0;
    bool admitted = lpw_http_async_execute_spans(m, exe_dir,r->op_tag,r->req_id,aa,r->arg1_len,bb,r->arg2_len);
    free(aa);free(bb);return admitted;
}

/* ---- Public Native Plugin & Native View SDK (`lakeport_plugin_win.h`) ------------------------ */

bool lakeport_register_plugin(
    const char                 *plugin_id,
    LakeportPluginInvokeFn      invoke,
    LakeportPluginSubscribeFn   subscribe,
    LakeportPluginUnsubscribeFn unsubscribe,
    void                       *user_data) {
    if (!plugin_id || !*plugin_id) return false;
    AcquireSRWLockExclusive(&g_sdk_lock);
    for (size_t i = 0; i < g_plugin_cnt; i++) {
        if (strcmp(g_plugins[i].plugin_id, plugin_id) == 0) {
            ReleaseSRWLockExclusive(&g_sdk_lock);
            return false;
        }
    }
    if (g_plugin_cnt == g_plugin_cap) {
        size_t nc = g_plugin_cap ? g_plugin_cap * 2 : 8;
        LpwRegisteredPlugin *arr = (LpwRegisteredPlugin *)realloc(g_plugins, nc * sizeof(LpwRegisteredPlugin));
        if (!arr) {
            ReleaseSRWLockExclusive(&g_sdk_lock);
            return false;
        }
        g_plugins = arr;
        g_plugin_cap = nc;
    }
    g_plugins[g_plugin_cnt].plugin_id = _strdup(plugin_id);
    if(!g_plugins[g_plugin_cnt].plugin_id){ReleaseSRWLockExclusive(&g_sdk_lock);return false;}
    g_plugins[g_plugin_cnt].invoke = invoke;
    g_plugins[g_plugin_cnt].subscribe = subscribe;
    g_plugins[g_plugin_cnt].unsubscribe = unsubscribe;
    g_plugins[g_plugin_cnt].user_data = user_data;
    g_plugin_cnt++;
    ReleaseSRWLockExclusive(&g_sdk_lock);
    return true;
}

/* Registry and manager queue share g_sdk_lock: no reverse manager -> registry
 * acquisition exists. This pins owner storage through enqueue/close. Fault is
 * preallocated; cancellation callbacks run after releasing the lock. */
static bool plugin_queue(LpwPluginOwner *o, uint64_t tag, uint64_t wire, uint64_t code, const char *p, size_t n) {
    if (!plugin_allocation_allowed() || o->closed || (!p && n) || n == SIZE_MAX) return false;
#ifdef LP_PLUGIN_TEST
    if(g_plugin_fail_stage==1)return false;
#endif
    LpByteBuf b; lp_buf_init(&b);
    bool ok = lp_codec_encode_effect_resp(tag, wire, code, p, n, &b); lp_buf_free(&b);
    if (!ok) return false;
#ifdef LP_PLUGIN_TEST
    if(g_plugin_fail_stage==2)return false;
#endif
    LpwAsyncEvent *e = (LpwAsyncEvent *)calloc(1,sizeof(*e));
    if (!e) return false;
#ifdef LP_PLUGIN_TEST
    if(g_plugin_fail_stage==3){free(e);return false;}
#endif
    e->payload = (char *)malloc(n+1);
    if (!e->payload) { free(e); return false; }
    if(n) memcpy(e->payload,p,n); e->payload[n]=0;
    e->payload_len=n; e->tag=tag; e->req_id=wire; e->code=code;
    if(o->last) o->last->next=e; else o->first=e; o->last=e;
    if(o->hwnd) PostMessageW((HWND)o->hwnd, WM_APP+8, 0, 0);
    return true;
}
static bool plugin_complete(LakeportPluginCall token, uint64_t tag, uint64_t code, const char *p, size_t n) {
    bool ok=false; AcquireSRWLockExclusive(&g_sdk_lock);
    LpwPluginCap **at=&g_calls;
    while(*at && (*at)->token!=token) at=&(*at)->next;
    LpwPluginCap *c=*at;
    if(c && !c->completed && !c->owner->closed && !c->owner->completion_fault && (!n || p) && n!=SIZE_MAX && (tag!=16 || !c->subscription) && (tag!=18 || (c->subscription && c->seq!=UINT64_MAX))) {
        ok=plugin_queue(c->owner,tag,c->wire,tag==18?c->seq:code,p,n);
        if(!ok) {
            c->owner->completion_fault=true;
            if(c->owner->hwnd)PostMessageW((HWND)c->owner->hwnd,WM_APP+8,0,0);
        }
        if(ok) { if(tag==18) c->seq++; else if(c->resource)c->completed=true; else { *at=c->next; free(c); } }
    }
    ReleaseSRWLockExclusive(&g_sdk_lock); return ok;
}
bool lakeport_plugin_resolve(LakeportPluginCall t,const char *p,size_t n) { return plugin_complete(t,16,0,p,n); }
bool lakeport_plugin_reject(LakeportPluginCall t,LakeportPluginErrorCode c,const char *p,size_t n) {
    if(c<0 || c>LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR) return false;
    return plugin_complete(t,17,(uint64_t)c,p,n);
}
bool lakeport_plugin_emit_event(LakeportPluginCall t,const char *p,size_t n) { return plugin_complete(t,18,0,p,n); }
void lpw_plugin_set_window(LpwPluginOwner *o, void *hwnd) {
    AcquireSRWLockExclusive(&g_sdk_lock); if(!o->closed)o->hwnd=hwnd; ReleaseSRWLockExclusive(&g_sdk_lock);
}
bool lpw_plugin_faulted(LpwPluginOwner *o) {
    AcquireSRWLockExclusive(&g_sdk_lock); bool fault=o->completion_fault;
    ReleaseSRWLockExclusive(&g_sdk_lock);
    if(fault)lpw_plugin_close(o);
    return fault;
}
LpwAsyncEvent *lpw_plugin_drain(LpwPluginOwner *o) {
    if(lpw_plugin_faulted(o))return NULL;
    AcquireSRWLockExclusive(&g_sdk_lock); LpwAsyncEvent *e=o->first; o->first=o->last=NULL;
    ReleaseSRWLockExclusive(&g_sdk_lock); return e;
}
void lpw_plugin_close(LpwPluginOwner *o) {
    LpwPluginCap *removed=NULL;
    AcquireSRWLockExclusive(&g_sdk_lock); o->closed=true;
    LpwPluginCap **at=&g_calls;
    while(*at) { LpwPluginCap *c=*at; if(c->owner==o) { *at=c->next; c->next=removed; removed=c; } else at=&c->next; }
    LpwAsyncEvent *events=o->first; o->first=o->last=NULL;
    ReleaseSRWLockExclusive(&g_sdk_lock);
    lpw_async_free_events(events);
    while(removed) { LpwPluginCap *c=removed; removed=c->next; if((c->subscription || c->resource) && c->cancel)c->cancel(c->token,c->ud); free(c); }
}

bool lakeport_register_native_view(
    const char                    *view_type,
    LakeportWinNativeViewCreateFn  create_hwnd,
    LakeportWinNativeViewUpdateFn  update_hwnd,
    LakeportWinNativeViewDrawD2DFn draw_d2d,
    void                          *user_data) {
    if (!view_type || !*view_type) return false;
    AcquireSRWLockExclusive(&g_sdk_lock);
    for (size_t i = 0; i < g_nview_cnt; i++) {
        if (strcmp(g_nviews[i].view_type, view_type) == 0) {
            ReleaseSRWLockExclusive(&g_sdk_lock);
            return false;
        }
    }
    if (g_nview_cnt == g_nview_cap) {
        size_t nc = g_nview_cap ? g_nview_cap * 2 : 8;
        LpwRegisteredNativeView *arr = (LpwRegisteredNativeView *)realloc(g_nviews, nc * sizeof(LpwRegisteredNativeView));
        if (!arr) {
            ReleaseSRWLockExclusive(&g_sdk_lock);
            return false;
        }
        g_nviews = arr;
        g_nview_cap = nc;
    }
    g_nviews[g_nview_cnt].view_type = _strdup(view_type);
    if(!g_nviews[g_nview_cnt].view_type){ReleaseSRWLockExclusive(&g_sdk_lock);return false;}
    g_nviews[g_nview_cnt].create_hwnd = create_hwnd;
    g_nviews[g_nview_cnt].update_hwnd = update_hwnd;
    g_nviews[g_nview_cnt].draw_d2d = draw_d2d;
    g_nviews[g_nview_cnt].user_data = user_data;
    g_nview_cnt++;
    ReleaseSRWLockExclusive(&g_sdk_lock);
    return true;
}

bool lakeport_has_native_view(const char *view_type) {
    LpwNativeViewInfo info;
    return lpw_lookup_native_view(view_type, &info);
}

bool lpw_lookup_native_view(const char *view_type, LpwNativeViewInfo *out) {
    if (!view_type || !*view_type) return false;
    bool found = false;
    AcquireSRWLockExclusive(&g_sdk_lock);
    for (size_t i = 0; i < g_nview_cnt; i++) {
        if (strcmp(g_nviews[i].view_type, view_type) == 0) {
            if (out) {
                out->create_hwnd = g_nviews[i].create_hwnd;
                out->update_hwnd = g_nviews[i].update_hwnd;
                out->draw_d2d    = g_nviews[i].draw_d2d;
                out->user_data   = g_nviews[i].user_data;
            }
            found = true;
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_sdk_lock);
    return found;
}

void lakeport_clear_registered_plugins(void) { /* Process definitions are immutable. */ }

bool lpw_plugin_execute(LpwPluginOwner *o, const LpEffectReq *r) {
    if(!o || !r) return false;
    if(r->op_tag==18) {
        uint64_t wire=0; if(!r->arg1_len || r->arg2_len || !r->arg1)return false;
        for(size_t i=0;i<r->arg1_len;i++){ unsigned char ch=r->arg1[i]; if(ch<'0'||ch>'9'||wire>(UINT64_MAX-(ch-'0'))/10)return false; wire=wire*10+ch-'0'; }
        AcquireSRWLockExclusive(&g_sdk_lock); LpwPluginCap **at=&g_calls;
        while(*at && !((*at)->owner==o && (*at)->wire==wire && (*at)->subscription))at=&(*at)->next;
        LpwPluginCap *c=*at; if(c)*at=c->next;
        ReleaseSRWLockExclusive(&g_sdk_lock);
        if(c){if(c->cancel)c->cancel(c->token,c->ud);free(c);} return true;
    }
    if(r->op_tag!=16 && r->op_tag!=17)return false;
    char *id=NULL,*target=NULL; size_t il=0,tl=0;
    if((!r->arg2 && r->arg2_len) || !lp_wire_unpack_pair_n(r->arg1,r->arg1_len,&id,&il,&target,&tl))return false;
    if(memchr(id,0,il)||memchr(target,0,tl)){free(id);free(target);return false;}
    LpwRegisteredPlugin entry; memset(&entry,0,sizeof(entry));
    AcquireSRWLockExclusive(&g_sdk_lock);
    for(size_t i=0;i<g_plugin_cnt;i++)if(strcmp(id,g_plugins[i].plugin_id)==0){entry=g_plugins[i];break;}
    LpwPluginCap *c=NULL;
    bool duplicate=false;
    for(LpwPluginCap *it=g_calls;it;it=it->next)if(it->owner==o && it->wire==r->req_id && it->subscription && r->op_tag==17)duplicate=true;
    if(!duplicate && plugin_allocation_allowed() && !o->closed && !o->completion_fault && g_next_call) c=(LpwPluginCap *)calloc(1,sizeof(*c));
    if(c){ c->token=g_next_call; g_next_call=g_next_call==UINT64_MAX?0:g_next_call+1;
        c->owner=o;c->wire=r->req_id;c->subscription=r->op_tag==17;c->cancel=entry.unsubscribe;c->ud=entry.user_data;c->next=g_calls;g_calls=c; }
    LakeportPluginCall token=c?c->token:0;
    ReleaseSRWLockExclusive(&g_sdk_lock);
    free(id);
    if(!token){free(target);return false;}
    if(r->op_tag==16 && entry.invoke)entry.invoke(token,target,r->arg2,r->arg2_len,entry.user_data);
    else if(r->op_tag==17 && entry.subscribe)entry.subscribe(token,target,r->arg2,r->arg2_len,entry.user_data);
    else if(!lakeport_plugin_reject(token,LAKEPORT_PLUGIN_ERR_UNSUPPORTED_PLATFORM,"UNSUPPORTED_PLATFORM",20)) {
        AcquireSRWLockExclusive(&g_sdk_lock); LpwPluginCap **at=&g_calls;
        while(*at && (*at)->token!=token)at=&(*at)->next;
        if(*at){LpwPluginCap *dead=*at;*at=dead->next;free(dead);}
        ReleaseSRWLockExclusive(&g_sdk_lock);free(target);return false;
    }
    free(target);return true;
}

bool lpw_async_faulted(LpwAsyncManager *m){AcquireSRWLockExclusive(&m->g_async_lock);bool f=m->completion_fault;ReleaseSRWLockExclusive(&m->g_async_lock);return f;}

/* Existing authority entry also owns a producer after its one-shot reply.
 * Completion remains consumed; retirement releases the entry, close cancels it.
 * No new token, retry authority or owner pointer escapes the registry. */
bool lakeport_plugin_bind_resource(LakeportPluginCall t,LakeportPluginUnsubscribeFn cancel,void *ud){
 bool ok=false;AcquireSRWLockExclusive(&g_sdk_lock);
 for(LpwPluginCap *c=g_calls;c;c=c->next)if(c->token==t){
  if(!c->subscription&&!c->resource&&!c->completed&&!c->owner->closed&&!c->owner->completion_fault){c->resource=true;c->cancel=cancel;c->ud=ud;ok=true;}break;
 }
 ReleaseSRWLockExclusive(&g_sdk_lock);return ok;
}
bool lakeport_plugin_retire_resource(LakeportPluginCall t){
 bool ok=false;AcquireSRWLockExclusive(&g_sdk_lock);LpwPluginCap **at=&g_calls;
 while(*at&&(*at)->token!=t)at=&(*at)->next;
 if(*at&&(*at)->resource){LpwPluginCap *c=*at;*at=c->next;free(c);ok=true;}
 ReleaseSRWLockExclusive(&g_sdk_lock);return ok;
}
