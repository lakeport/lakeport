/*
 * Lakeport Desktop (Windows) — LakeportEffects host executors (KV store, WinHTTP, clipboard, files)
 *
 * Protocol parity with packages/lakeport-desktop/linux/lakeport_linux_host.c (moduleEpoch = 1,
 * EFFECT_RESPONSE_ID = 5). Only the OS backends differ:
 *   - kvGet/kvSet/kvDelete  -> %LOCALAPPDATA%\Lakeport\kv\<app>.json (versioned LPKV binary snapshot; legacy JSON refused),
 *                              locked read-modify-write via an exclusive staging file + MoveFileExW(REPLACE_EXISTING|WRITE_THROUGH).
 *                              LAKEPORT_KV_DIR overrides the directory (tests / portable installs).
 *   - httpGet/httpPost      -> file:// and '/'-relative asset reads (exe-dir fallback, as Linux) and
 *                              checked byte spans and WinHTTP for http(s)://; client errors use
 *                              status 0. Requests carry authoritative byte lengths.
 *   - clipboard             -> Win32 CF_UNICODETEXT; headless reports unavailable.
 */
#ifndef LAKEPORT_EFFECTS_WIN_H
#define LAKEPORT_EFFECTS_WIN_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "lp2_wire_native.h" /* LpKeyVal */
#include "lakeport_plugin_win.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ---- UTF-8 <-> UTF-16 & file helpers --------------------------------------------------------- */
wchar_t *lpw_utf8_to_wide(const char *s);         /* malloc'd, never NULL */
char    *lpw_wide_to_utf8(const wchar_t *s);      /* malloc'd, never NULL */
uint8_t *lpw_read_file(const char *utf8_path, size_t *out_len); /* NUL-terminated, NULL on failure */
bool     lpw_write_file(const char *utf8_path, const uint8_t *data, size_t len);
bool     lpw_file_readable(const char *utf8_path);
void     lpw_ensure_dir_tree(const char *utf8_dir);

/* ---- Disk-backed length-bearing KV store ----------------------------------------------------------------- */
#ifndef LP_KV_RESULT_DEFINED
#define LP_KV_RESULT_DEFINED
typedef struct { unsigned error; int found; unsigned char *value; size_t length; } LpKvResult;
#endif
typedef struct { char *file_path; } LpwKvStore;
void lpw_kv_open(LpwKvStore *, const char *);
LpKvResult lpw_kv_effect(LpwKvStore *, unsigned, const void *, size_t, const void *, size_t);
void lpw_kv_free(LpwKvStore *);

/* ---- HTTP (1..2 sync legacy + 12..14 async full transports) ----------------------------------- */
bool lpw_http_execute_request(const char *exe_dir, const LpEffectReq *, uint64_t *, char **, size_t *);
bool lpw_http_fetch_bytes(const char *url, uint8_t **out_bytes, size_t *out_len);

/* ---- WebSocket (9..11 text + 15 binary wsSendBytes / wsBinary) -------------------------------- */
typedef struct LpwWs LpwWs;
typedef struct LpwWsEvent {
    uint64_t tag, id, code;
    char *text;
    struct LpwWsEvent *next;
    size_t text_len;
} LpwWsEvent;
LpwWs *lpw_ws_create(void *hwnd);
void lpw_ws_set_window(LpwWs *, void *hwnd);
/* false means host admission failure; use the host terminal-failure path.
 */
bool lpw_ws_execute_request(LpwWs *, const LpEffectReq *);
LpwWsEvent *lpw_ws_drain(LpwWs *);
void lpw_ws_destroy(LpwWs *);

/* ---- Unified Async Effect Queue (HTTP 12..14 + Native Plugins 16..18 + async img wakeup) ------ */
/* Posts WM_APP + 8 when hwnd != NULL; headless/tests can wait with lpw_async_wait_inflight(). */
typedef struct LpwAsyncEvent {
    uint64_t tag;
    uint64_t req_id;
    uint64_t code;
    char    *payload;
    size_t   payload_len;
    bool     http_span;
    bool     redraw_only;
    struct LpwAsyncEvent *next;
} LpwAsyncEvent;

typedef struct LpwHttpJob LpwHttpJob;
typedef struct LpwAsyncManager {
SRWLOCK                 g_async_lock;
CONDITION_VARIABLE      g_async_cv;
void                   *g_async_hwnd;
LpwAsyncEvent          *g_async_first;
LpwAsyncEvent          *g_async_last;
LpwHttpJob             *g_http_jobs;
uint64_t                g_cancelled_ids[256];
size_t                  g_cancelled_cnt;
bool                    g_http_admission_closed;
size_t                  g_http_queued_count;
size_t                  g_http_queued_bytes;
bool                    g_http_stopped;

    bool completion_fault;
} LpwAsyncManager;
bool lpw_async_faulted(LpwAsyncManager *);
void           lpw_async_set_window(LpwAsyncManager *, void *hwnd);
void           lpw_async_notify_redraw(LpwAsyncManager *);
bool           lpw_http_async_execute_request(LpwAsyncManager *, const char *exe_dir, const LpEffectReq *);
typedef struct LpwPluginOwner { bool closed, completion_fault; void *hwnd; LpwAsyncEvent *first, *last; } LpwPluginOwner;
bool lpw_plugin_faulted(LpwPluginOwner *);
bool lpw_plugin_execute(LpwPluginOwner *, const LpEffectReq *);
LpwAsyncEvent *lpw_plugin_drain(LpwPluginOwner *);
void lpw_plugin_close(LpwPluginOwner *);
void lpw_plugin_set_window(LpwPluginOwner *, void *);
LpwAsyncEvent *lpw_async_drain(LpwAsyncManager *);
void           lpw_async_free_events(LpwAsyncEvent *list);
/* Waits up to timeout_ms until either an async event is ready or no HTTP jobs remain in flight. */
bool           lpw_async_wait(LpwAsyncManager *, uint32_t timeout_ms);
bool           lpw_async_has_inflight_http(LpwAsyncManager *);
void           lpw_async_shutdown(LpwAsyncManager *);

/* ---- Native View lookup for render_d2d.cpp / lakeport_windows_host.cpp ------------------------ */
typedef struct {
    LakeportWinNativeViewCreateFn  create_hwnd;
    LakeportWinNativeViewUpdateFn  update_hwnd;
    LakeportWinNativeViewDrawD2DFn draw_d2d;
    void                          *user_data;
} LpwNativeViewInfo;

bool lpw_lookup_native_view(const char *view_type, LpwNativeViewInfo *out);

/* ---- Clipboard (hwnd may be NULL -> uses the in-memory buffer only) --------------------------- */
unsigned lpw_clipboard_write(void *hwnd, const char *utf8, size_t length);
char *lpw_clipboard_read(void *hwnd); /* malloc'd or NULL */

#ifdef __cplusplus
}
#endif

#endif /* LAKEPORT_EFFECTS_WIN_H */
