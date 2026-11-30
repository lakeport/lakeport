#include <stdarg.h>
#include "../../lakeport-host/native/json_mini.h"
#include <limits.h>
#include <errno.h>
/*
 * Lakeport Desktop (Windows x64) — Native Win32 + Direct2D + DirectWrite Host & Headless PNG Renderer
 *
 * Zero WebView / Chromium / JavaScript. Drives the per-instance public ABI5 runtime over:
 *   - Wire schema3 + LPDT v1           linux/lp2_wire_native.c (unmodified, compiled from linux/)
 *   - .lpcss v1 cascade & values           linux/lpcss_native.c   (unmodified, compiled from linux/)
 *   - Flexbox/Grid/positioned layout       shared C engine + DirectWrite callbacks (text_dwrite)
 *   - Painting                             windows/render_d2d.cpp (+ svg_d2d.cpp)
 *   - LakeportEffects (moduleEpoch = 1, EFFECT_RESPONSE_ID = 5) + moduleEpoch = 0 command ack
 *                                          windows/effects_win.c
 *
 * Session/effect protocol is a line-for-line port of linux/lakeport_linux_host.c §2 (same request
 * encodings, RejectX grow-and-retry, plumbing ack/drain loop, held-command inspection, effect
 * response tags, deterministic headless flush), so a scripted run produces the same Wire2 traffic.
 *
 * Two modes in one binary:
 *   1. Interactive Win32 window (default): per-monitor-v2 DPI aware, ID2D1HwndRenderTarget at the
 *      monitor DPI (1 DIP == 1 CSS px), WM_MOUSE..., WM_KEY..., WM_CHAR, WM_MOUSEWHEEL input, SetTimer-driven
 *      effect timers, save-ack delays, animation frames and smooth scrolling.
 *   2. Headless (--screenshot / --headless-png <out.png>): never creates a window; renders through
 *      ID2D1Factory::CreateWicBitmapRenderTarget at 96 DPI and encodes GUID_ContainerFormatPng with
 *      WIC. Works from a non-interactive SSH session (no desktop needed).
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
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#ifdef LP_NATIVE_DEV
#include <bcrypt.h>
#endif
#include <new>
#include <string>
#include <windowsx.h>
#include <shellapi.h>
#include <d2d1.h>
#include <dwrite.h>
#include <wincodec.h>

#include <ctype.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lakeport.h"
#include "../../lakeport-host/native/dev/runtime_module.h"
#include "../../lakeport-host/native/event_value.h"
#include "lp2_wire_native.h"
#include "lpcss_native.h"
#include "layout_win.h"
#include "text_dwrite.h"
#include "effects_win.h"
#include "render_d2d.h"

/* MSVC-ABI operator new/delete are unavailable in this link (LINK.md §2b); the host never uses
 * `new`, but placement-free COM code may still reference sized delete through vtables of local
 * classes. Provide malloc/free-backed definitions so any such reference links. */

#ifndef LAKEPORT_MSVC_STL_RUNTIME
void *operator new(size_t n) { return malloc(n ? n : 1); }
void operator delete(void *p) noexcept { free(p); }
void operator delete(void *p, size_t) noexcept { free(p); }
#endif

/* ==============================================================================================
 * 1. Host state, metadata & CLI (modularized in windows/host/)
 * ============================================================================================== */

#include "host/host_state.h"

#ifndef LAKEPORT_HOST_NO_BUILTIN_RUNTIME
static const LpDevRuntimeApi builtin_runtime = {LP_DEV_MODULE_ABI, sizeof(LpDevRuntimeApi),
#define LP_WIN_BIND(ret, name, args) lp_##name,
    LP_DEV_RUNTIME_FUNCTIONS(LP_WIN_BIND)
#undef LP_WIN_BIND
};
static const LpDevRuntimeApi *host_api(HostApp *app) { return app->runtime ? app->runtime : &builtin_runtime; }
#else
static const LpDevRuntimeApi *host_api(HostApp *app) { return app->runtime; }
#endif

#include "host/host_cli_headless.inc"

/* ==============================================================================================
 * 2. LP2 session engine & typed host effects (port of the Linux host §2)
 * ============================================================================================== */

static void queue_effect_req(HostApp *app, const LpEffectReq *req) {
    if (app->terminal) return;
    LpEffectReq copy;
    if (!lp_effect_req_clone(&copy, req)) goto failed;
    if (app->queued_effect_count > app->queued_effect_cap) goto failed;
    if (app->queued_effect_count == app->queued_effect_cap) {
        if (app->queued_effect_cap > SIZE_MAX / 2) goto failed;
        size_t nc = app->queued_effect_cap ? app->queued_effect_cap * 2 : 16;
        if (nc > SIZE_MAX / sizeof(LpEffectReq)) goto failed;
        LpEffectReq *arr = (LpEffectReq *)realloc(app->queued_effects, nc * sizeof(LpEffectReq));
        if (!arr) goto failed;
        app->queued_effects = arr;
        app->queued_effect_cap = nc;
    }
    app->queued_effects[app->queued_effect_count++] = copy;
    return;
failed:
    lp_effect_req_free(&copy);
    app->terminal = true;
    snprintf(app->terminal_msg, sizeof(app->terminal_msg), "effect queue admission failed");
}

static void queue_timer(HostApp *app, uint64_t req_id, uint32_t delay_ms) {
    (void)&queue_effect_req;
    if (app->pending_timer_count == app->pending_timer_cap) {
        if(app->pending_timer_cap>SIZE_MAX/2/sizeof(PendingTimer)){app->terminal=true;return;}
        size_t nc = app->pending_timer_cap ? app->pending_timer_cap * 2 : 16;
        PendingTimer *arr = (PendingTimer *)realloc(app->pending_timers, nc * sizeof(PendingTimer));
        if (!arr) {app->terminal=true;return;}
        app->pending_timers = arr;
        app->pending_timer_cap = nc;
    }
    app->pending_timers[app->pending_timer_count].req_id = req_id;
    app->pending_timers[app->pending_timer_count].delay_ms = delay_ms;
    app->pending_timer_count++;
}

static bool host_dispatch_raw(HostApp *app, const uint8_t *req_bytes, size_t req_len, bool is_plumbing);
static void host_process_queued_work(HostApp *app, bool immediate_timers);
static void host_relayout_and_redraw(HostApp *app);

static bool host_send_plumbing_if_needed(HostApp *app) {
    for (int iter = 0; iter < 64 && !app->terminal; iter++) {
        LpByteBuf req;
        lp_buf_init(&req);
        bool need = false;
        if (app->phase == LP_PHASE_AWAIT_ACK || app->phase == LP_PHASE_AWAIT_REMOUNT_ACK) {
            need = lp_req2_encode_ack(app->epoch, app->next_seq, app->generation, app->delivery_commit, &req);
        } else if (app->phase == LP_PHASE_IDLE && app->readiness == LP_READY_DRAIN_OBSERVER) {
            need = lp_req2_encode_drain(app->epoch, app->next_seq, &req);
        }
        if (!need) {
            lp_buf_free(&req);
            return true;
        }
        bool ok = host_dispatch_raw(app, req.data, req.len, true);
        lp_buf_free(&req);
        if (!ok) return false;
    }
    return !app->terminal;
}

static bool host_poll_completion_fault(HostApp *app) {
    if(app->terminal){lpw_plugin_close(&app->plugin_owner);lpw_async_shutdown(&app->async_manager);return true;}
    if(!lpw_plugin_faulted(&app->plugin_owner) && !lpw_async_faulted(&app->async_manager))return false;
    lpw_plugin_close(&app->plugin_owner);
    lpw_async_shutdown(&app->async_manager);
    app->terminal=true;
    snprintf(app->terminal_msg,sizeof(app->terminal_msg),"HostInvariant: completion resource/admission failure; external outcome UNKNOWN");
    return true;
}

static bool host_dispatch_raw(HostApp *app, const uint8_t *req_bytes, size_t req_len, bool is_plumbing) {
    if(host_poll_completion_fault(app))return false;
    if (app->terminal) return false;
    if (req_len > LP_MAX_FRAME_BYTES) return false;
    if (req_len > host_api(app)->in_cap(app->runtime_handle) && host_api(app)->reserve(app->runtime_handle, (uint32_t)req_len, host_api(app)->public_cap(app->runtime_handle), host_api(app)->held_cap(app->runtime_handle)) != LP_OK) return false;
    uint32_t in_cap = host_api(app)->in_cap(app->runtime_handle);
    uintptr_t in_off = host_api(app)->in_buf(app->runtime_handle);
    if (in_off == 0 || req_len > in_cap) {
        app->terminal = true;
        snprintf(app->terminal_msg, sizeof(app->terminal_msg),
                 "LP2 input buffer error (in_off=%zu, req_len=%zu, in_cap=%u)", in_off, req_len, in_cap);
        return false;
    }

    uint32_t cur_pub_cap = app->pub_cap;
    uint32_t cur_held_cap = app->held_cap;

    for (int attempt = 0; attempt < 4; attempt++) {
        in_off = host_api(app)->in_buf(app->runtime_handle);
        if (!in_off) return false;
        uint8_t *in_ptr = (uint8_t *)(uintptr_t)in_off;
        if (req_len > 0) memcpy(in_ptr, req_bytes, req_len);

        app->dispatch_count++;
        int32_t status = host_api(app)->dispatch(app->runtime_handle, (uint32_t)req_len, cur_pub_cap, cur_held_cap);
        uint32_t tok = host_api(app)->call_token(app->runtime_handle);

        if (status == LP_FRAME_REFUSED) {
            uint32_t plen = host_api(app)->public_len(app->runtime_handle, tok);
            uintptr_t poff = host_api(app)->public_buf(app->runtime_handle, tok);
            if (plen == LP_REJECTX_BYTES && poff != 0) {
                uint8_t rbuf[LP_REJECTX_BYTES];
                memcpy(rbuf, (const void *)(uintptr_t)poff, LP_REJECTX_BYTES);
                LpRejectX rx;
                char err[128];
                bool decoded_refusal = lp_rejectx_decode(rbuf, LP_REJECTX_BYTES, &rx, err, sizeof(err));
                if (decoded_refusal && (rx.kind == 4u || rx.kind == 7u)) {
                    lp_rejectx_describe(&rx, lp_request2_is_drain(req_bytes, req_len),
                                        app->terminal_msg, sizeof(app->terminal_msg));
                    fprintf(stderr, "[lakeport-windows] %s\n", app->terminal_msg);
                } else {
                    snprintf(app->terminal_msg, sizeof(app->terminal_msg),
                             "dispatch refused: decoded=%d kind=%u code=%u public=%u held=%u error=%.100s",
                             decoded_refusal, decoded_refusal ? rx.kind : 0u,
                             decoded_refusal ? rx.code : 0u, decoded_refusal ? rx.need_public : 0u,
                             decoded_refusal ? rx.need_held : 0u, decoded_refusal ? "" : err);
                }
                if (decoded_refusal && rx.is_capacity) {
                    if (rx.need_public > LP_MAX_FRAME_BYTES || rx.need_held > LP_MAX_FRAME_BYTES) return false;
                    uint32_t next_p = rx.need_public > cur_pub_cap ? rx.need_public : cur_pub_cap;
                    uint32_t next_h = rx.need_held > cur_held_cap ? rx.need_held : cur_held_cap;
                    if (next_p > cur_pub_cap || next_h > cur_held_cap) {
                        if (host_api(app)->reserve(app->runtime_handle,host_api(app)->in_cap(app->runtime_handle),next_p,next_h)!=LP_OK) return false;
                        cur_pub_cap = next_p;
                        cur_held_cap = next_h;
                        app->pub_cap = cur_pub_cap;
                        app->held_cap = cur_held_cap;
                        continue;
                    }
                }
            }
            return false;
        }

        if (status != LP_FRAME_INSTALLED) {
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "lp2_dispatch failed with status %d", status);
            return false;
        }

        uint32_t pub_len = host_api(app)->public_len(app->runtime_handle, tok);
        uintptr_t pub_off = host_api(app)->public_buf(app->runtime_handle, tok);
        uint32_t held_len = host_api(app)->held_len(app->runtime_handle, tok);
        uintptr_t held_off = held_len ? host_api(app)->held_buf(app->runtime_handle, tok) : 0u;
        if (pub_len == 0 || pub_off == 0) {
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "empty LP2 installed packet");
            return false;
        }

        uint8_t *pub_copy = (uint8_t *)malloc(pub_len);
        uint8_t *held_copy = held_len ? (uint8_t *)malloc(held_len) : NULL;
        if (!pub_copy || (held_len && (!held_copy || !held_off))) { free(pub_copy); free(held_copy); app->terminal = true; snprintf(app->terminal_msg, sizeof(app->terminal_msg), "packet copy allocation or held pointer failed"); return false; }
        memcpy(pub_copy, (const void *)(uintptr_t)pub_off, pub_len);
        if (held_len && held_off) memcpy(held_copy, (const void *)(uintptr_t)held_off, held_len);

        char err[256] = {0};
        LpReplyMessage reply;
        if (!lp_reply2_decode(pub_copy, pub_len, &reply, err, sizeof(err))) {
            free(pub_copy);
            free(held_copy);
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "Reply2 decode failed: %.200s", err);
            return false;
        }

        LpSnapshot snap;
        if (!lp_snapshot_decode(held_copy, held_len, &snap, err, sizeof(err))) {
            lp_reply2_free(&reply); free(pub_copy); free(held_copy);
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "Snapshot decode failed: %.200s", err);
            return false;
        }
        bool bound = lp_reply_validate_binding(&reply, held_len ? &snap : NULL,
                                               app->epoch, app->next_seq, err, sizeof err);
        lp_snapshot_free(&snap);
        if (!bound) {
            lp_reply2_free(&reply); free(pub_copy); free(held_copy);
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "Packet binding failed: %.200s", err);
            return false;
        }
        free(held_copy);

        /* Decode the entire released batch once, before mirror/header publication.
         * The temporary array owns decoded spans until the install succeeds. */
        if(app->dev_staging && reply.presented_count){
            lp_reply2_free(&reply);free(pub_copy);app->terminal=true;
            snprintf(app->terminal_msg,sizeof app->terminal_msg,"candidate commands require reconciliation");return false;
        }
        size_t old_count=app->queued_effect_count, count=reply.presented_count;
        LpEffectReq *staged=NULL;
        bool admitted=old_count<=app->queued_effect_cap && old_count<=SIZE_MAX/sizeof(LpEffectReq) &&
            count<=SIZE_MAX/sizeof(LpEffectReq)-old_count;
        size_t total=admitted?old_count+count:0;
        if(admitted && total) {staged=(LpEffectReq *)calloc(total,sizeof(*staged));admitted=staged!=NULL;}
        for(size_t i=0;admitted && i<count;i++) {
            uint64_t revision=0;
            LpCommandAdmission kind=lp_codec_classify_command(reply.presented[i].bytes,
                reply.presented[i].len,&staged[old_count+i],&revision);
            /* There is no durable save executor. Never echo a commit ack. */
            if(kind!=LP_COMMAND_EFFECT) {
                admitted=false;
                snprintf(err,sizeof err,"released command refused: classification %u%s",(unsigned)kind,kind==LP_COMMAND_SAVE?" (durable save unsupported)":"");
            }
        }
        if(!admitted || !lp_reply_require_c_strings(&reply,err,sizeof err) ||
            !lp_mirror_install_reply(&app->mirror,&reply,
                reply.header.outcome==LP_OUTCOME_REMOUNTING,err,sizeof err)) {
            if(staged){for(size_t i=0;i<count;i++)lp_effect_req_free(&staged[old_count+i]);free(staged);}
            lp_reply2_free(&reply);free(pub_copy);app->terminal=true;
            snprintf(app->terminal_msg,sizeof app->terminal_msg,"Host install failed: %.200s",err[0]?err:"released command allocation refused");
            return false;
        }
        if(old_count)memcpy(staged,app->queued_effects,old_count*sizeof(*staged));
        free(app->queued_effects);app->queued_effects=staged;
        app->queued_effect_count=total;app->queued_effect_cap=total;
        app->terminal_msg[0]='\0';
        app->epoch=reply.header.epoch;app->generation=reply.header.generation;
        app->delivery_commit=reply.header.host_delivery_commit;
        app->next_seq=reply.header.next_transport_seq;
        app->phase=reply.header.phase;app->readiness=reply.header.readiness;

        bool retired = (reply.header.outcome == LP_OUTCOME_RETIRED || reply.header.phase == LP_PHASE_RETIRED);
        lp_reply2_free(&reply);
        free(pub_copy);
        if (retired) {
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "session retired");
            return true;
        }
        if (!is_plumbing) host_send_plumbing_if_needed(app);
        return true;
    }
    return false;
}

static bool host_send_initialize(HostApp *app) {
    LpByteBuf b;
    lp_buf_init(&b);
    bool ok = lp_req2_encode_initialize(app->epoch, app->next_seq, &b) && host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

static LpNativeFrame *host_frame(HostApp *app) {return app->read_frame?app->read_frame:app->frame;}
static const LpStyledDocument *host_doc(HostApp *app) {return lp_native_frame_document(host_frame(app));}
struct HostRead {
 HostApp *app; LpNativeFrame *held,*previous;
 explicit HostRead(HostApp *a,bool current=false):app(a),held(current?a->frame:host_frame(a)),previous(a->read_frame) {
  if(held && lp_native_frame_retain(held)) a->read_frame=held;
  else {held=nullptr;a->read_frame=nullptr;a->terminal=true;}
 }
 explicit operator bool() const {return held!=nullptr;}
 ~HostRead(){app->read_frame=previous;lp_native_frame_release(held);}
};
#define HOST_READ(app) HostRead host_reader(app)
static bool host_set_scroll(HostApp *app,int64_t id,float x,float y) {
 if(app->input_scroll_count>=SIZE_MAX/sizeof(LpScrollState)){app->terminal=true;return false;}
 for(size_t i=0;i<app->input_scroll_count;i++)if(app->input_scrolls[i].node_id==id){app->input_scrolls[i].scroll_x=x;app->input_scrolls[i].scroll_y=y;return true;}
 auto *v=(LpScrollState *)realloc(app->input_scrolls,(app->input_scroll_count+1)*sizeof(LpScrollState));
 if(!v){app->terminal=true;return false;}app->input_scrolls=v;v[app->input_scroll_count++]={id,x,y};return true;
}
static bool host_send_press(HostApp *app, uint32_t serial) {
    HOST_READ(app);if(!host_reader)return false;
    LpEpoch captured=app->epoch;uint32_t generation=app->generation;
    if(app->read_frame){lp_native_frame_epoch(app->read_frame,&captured);generation=lp_native_frame_generation(app->read_frame);}
    if(generation!=app->generation || memcmp(&captured,&app->epoch,sizeof(captured)))return false;
    LpByteBuf b;
    lp_buf_init(&b);
    LpElementEvent event = {}; event.kind = LP_EVENT_CLICK;
    bool ok = lp_req2_encode_element_capture(captured, app->next_seq, generation, serial, &event, &b) &&
              host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

static bool host_send_element_event(HostApp *app, uint32_t serial, uint32_t event_gen,
                                    const LpElementEvent *event) {
    if (!app || app->terminal || !event) return false;
    HOST_READ(app);
    if (!host_reader) return false;
    LpEpoch captured = app->epoch;
    uint32_t generation = app->generation;
    if (app->read_frame) {
        lp_native_frame_epoch(app->read_frame, &captured);
        generation = lp_native_frame_generation(app->read_frame);
    }
    if (generation != app->generation || memcmp(&captured, &app->epoch, sizeof(captured))) return false;
    uint32_t use_gen = event_gen ? event_gen : generation;
    if (use_gen != app->generation) return false;
    LpByteBuf b;
    lp_buf_init(&b);
    bool ok = lp_req2_encode_element_capture(captured, app->next_seq, use_gen, serial, event, &b) &&
              host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

static bool host_send_input(HostApp *app, uint32_t serial, const char *text) {
    HOST_READ(app);if(!host_reader)return false;
    LpEpoch captured=app->epoch;uint32_t generation=app->generation;
    if(app->read_frame){lp_native_frame_epoch(app->read_frame,&captured);generation=lp_native_frame_generation(app->read_frame);}
    if(generation!=app->generation || memcmp(&captured,&app->epoch,sizeof(captured)))return false;
    LpByteBuf b;
    lp_buf_init(&b);
    const char *s = text ? text : "";
    char err[256];
    if (!lp_mirror_observe_input(&app->mirror, serial, app->generation, (const uint8_t *)s, strlen(s), err, sizeof err)) { lp_buf_free(&b); return false; }
    bool ok = lp_req2_encode_capture(captured, app->next_seq, generation, serial, LP_CAPTURE_INPUT, 0u, 0u, s,
                                     strlen(s), &b) &&
              host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

static bool host_send_named(HostApp *app, uint32_t msg_id, const uint8_t *payload, size_t len) {
    LpByteBuf b;
    lp_buf_init(&b);
    bool ok = lp_req2_encode_named(app->epoch, app->next_seq, msg_id, payload, len, &b) &&
              host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

/* WS payloads are byte spans, including valid UTF8 NUL; no C-string truncation. */
static bool host_send_effect_resp_span(HostApp *app, uint64_t kind_tag, uint64_t req_id,
                                       uint64_t status_or_found, const char *payload, size_t payload_len) {
    LpByteBuf p;
    lp_buf_init(&p);
    if (!lp_codec_encode_effect_resp(kind_tag, req_id, status_or_found, payload, payload_len, &p)) {
        lp_buf_free(&p);
        return false;
    }
    bool ok = host_send_named(app, LP_NAMED_EFFECT_RESP, p.data, p.len);
    lp_buf_free(&p);
    return ok;
}

static bool host_send_effect_resp(HostApp *app, uint64_t kind_tag, uint64_t req_id, uint64_t status_or_found,
                                  const char *payload) {
    LpByteBuf p;
    lp_buf_init(&p);
    if (!lp_codec_encode_effect_resp(kind_tag, req_id, status_or_found, payload ? payload : "", payload ? strlen(payload) : 0, &p)) {
        lp_buf_free(&p);
        return false;
    }
    bool ok = host_send_named(app, LP_NAMED_EFFECT_RESP, p.data, p.len);
    lp_buf_free(&p);
    return ok;
}

static void add_win_timer(HostApp *app, uint64_t value, uint32_t delay_ms) {
    if (!app->hwnd) {app->terminal=true;return;}
    if (app->win_timer_count == app->win_timer_cap) {
        if(app->win_timer_cap>SIZE_MAX/2/sizeof(WinTimer)){app->terminal=true;return;}
        size_t nc = app->win_timer_cap ? app->win_timer_cap * 2 : 16;
        WinTimer *arr = (WinTimer *)realloc(app->win_timers, nc * sizeof(WinTimer));
        if (!arr) {app->terminal=true;return;}
        app->win_timers = arr;
        app->win_timer_cap = nc;
    }
    UINT_PTR id = app->next_timer_id++;
    if (!SetTimer(app->hwnd, id, delay_ms > 0 ? delay_ms : 1u, NULL)) {app->terminal=true;return;}
    app->win_timers[app->win_timer_count].timer_id = id;
    app->win_timers[app->win_timer_count].value = value;
    app->win_timer_count++;
}

static bool drain_async_effects(HostApp *app, bool *out_redraw) {
    if(host_poll_completion_fault(app))return false;
    bool any_resp = false;
    /* HWND notifications are wakeups only. Headless uses the same real queue. */
    if(app->cfg.headless && app->ws) {
        LpwWsEvent *event=lpw_ws_drain(app->ws);
        while(event) {
            LpwWsEvent *next=event->next;
            if(!app->terminal && !host_send_effect_resp_span(app,event->tag,event->id,event->code,event->text,event->text_len)) {
                app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"WebSocket completion encoding failed");
            }
            free(event->text);free(event);event=next;any_resp=true;
        }
    }
    LpwAsyncEvent *ev = lpw_plugin_drain(&app->plugin_owner);
    LpwAsyncEvent *shared = lpw_async_drain(&app->async_manager);
    if (!ev) ev=shared; else { LpwAsyncEvent *tail=ev; while(tail->next)tail=tail->next; tail->next=shared; }
    while (ev) {
        LpwAsyncEvent *next = ev->next;
        if (ev->redraw_only) {
            if (out_redraw) *out_redraw = true;
        } else if (!app->terminal) {
            {
                if (!host_send_effect_resp_span(app, ev->tag, ev->req_id, ev->code, ev->payload, ev->payload_len)) {
                    app->terminal = true;
                    snprintf(app->terminal_msg, sizeof(app->terminal_msg), "effect response span encoding failed");
                }
            }
            any_resp = true;
        }
        free(ev->payload);
        free(ev);
        ev = next;
    }
    return any_resp;
}

static void host_process_queued_work(HostApp *app, bool immediate_timers) {
    for (int guard = 0; guard < 256 && !app->terminal; guard++) {
        bool did_any = false;

        if (drain_async_effects(app, NULL)) did_any = true;
        if(app->terminal)break;

        /* 2. moduleEpoch = 1 LakeportEffects */
        if (app->queued_effect_count > 0) {
            size_t cnt = app->queued_effect_count;
            LpEffectReq *batch = (LpEffectReq *)malloc(cnt * sizeof(LpEffectReq));
            if(!batch){app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"effect batch allocation failed");break;}
            memcpy(batch, app->queued_effects, cnt * sizeof(LpEffectReq));
            app->queued_effect_count = 0;
            for (size_t i = 0; i < cnt; i++) {
                host_poll_completion_fault(app);
                LpEffectReq *r = &batch[i];
                if (app->terminal) {
                    lp_effect_req_free(r);
                    continue;
                }
                app->effects_executed++;
                switch (r->op_tag) {
                    case 9: case 10: case 11: case 15:
                        { if (!app->ws) app->ws = lpw_ws_create(app->hwnd); if (!app->ws || !lpw_ws_execute_request(app->ws, r)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "WS request span admission failed");
                        } }
                        did_any = true; break;
                    case 1: /* httpGet */
                    case 2: /* httpPost */ {
                        uint64_t status = 200;
                        char *body = NULL;
                        size_t body_len = 0;
                        if (!lpw_http_execute_request(app->cfg.exe_dir, r, &status, &body, &body_len)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP request span admission failed");
                        } else if (!host_send_effect_resp_span(app, 1u, r->req_id, status, body, body_len)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "effect response span encoding failed");
                        }
                        free(body);
                        did_any = true;
                        break;
                    }
                    case 3:
                    case 4:
                    case 5: {
                        LpKvResult result=lpw_kv_effect(&app->kv,r->op_tag-3,r->arg1,r->arg1_len,r->arg2,r->arg2_len);
                        bool delivered;
                        if(r->op_tag==3) delivered=host_send_effect_resp_span(app,2u,r->req_id,result.error?result.error+1:(result.found?1:0),result.value?(char*)result.value:"",result.length);
                        else delivered=host_send_effect_resp_span(app,3u,r->req_id,result.error,r->arg1,r->arg1_len);
                        if(!delivered) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"KV result admission failed");}
                        free(result.value);did_any=true;break;
                    }
                    case 6: { /* sleepMs */
                        uint32_t ms = (uint32_t)strtoul(r->arg1 ? r->arg1 : "0", NULL, 10);
                        if (immediate_timers || app->cfg.headless || !app->hwnd) {
                            queue_timer(app, r->req_id, ms);
                        } else {
                            add_win_timer(app, r->req_id, ms);
                        }
                        break;
                    }
                    case 7: {
                        unsigned status=1;
                        if(!app->cfg.headless && app->hwnd) status=lpw_clipboard_write(app->hwnd,r->arg1,r->arg1_len);
                        if(!host_send_effect_resp(app,5u,r->req_id,status,"")) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"effect result admission failed");}did_any=true;break;
                    }
                    case 8:
                        if(!host_send_effect_resp(app,6u,r->req_id,1u,"")) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"effect result admission failed");}did_any=true;break;
                    case 12: /* httpRequest */
                    case 13: /* httpStream */
                    case 14: /* httpCancel */
                        if (!lpw_http_async_execute_request(&app->async_manager, app->cfg.exe_dir, r)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP request span admission failed");
                        }
                        did_any = true;
                        break;
                    case 16: /* pluginInvoke */
                    case 17: /* pluginSubscribe */
                    case 18: /* pluginUnsubscribe */
                        if (!lpw_plugin_execute(&app->plugin_owner, r)) { app->terminal=true; snprintf(app->terminal_msg,sizeof(app->terminal_msg),"plugin admission failed"); }
                        did_any = true;
                        break;
                    default:
                        app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"unhandled typed effect");break;
                }
                lp_effect_req_free(r);
            }
            free(batch);
        }

        if (drain_async_effects(app, NULL)) did_any = true;
        if(app->terminal)break;

        /* 3. deterministic headless timer & in-flight HTTP flush */
        if ((immediate_timers || (app->cfg.headless && app->cfg.flush_effects)) && app->pending_timer_count > 0) {
            size_t tcnt = app->pending_timer_count;
            PendingTimer *tb = (PendingTimer *)malloc(tcnt * sizeof(PendingTimer));
            if(!tb){app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer batch allocation failed");break;}
            memcpy(tb, app->pending_timers, tcnt * sizeof(PendingTimer));
            app->pending_timer_count = 0;
            for (size_t i = 0; i < tcnt && !app->terminal; i++) {
                if(!host_send_effect_resp(app, 4u, tb[i].req_id, 0u, ""))app->terminal=true;
                did_any = true;
            }
            free(tb);
        }
        if (!did_any && (immediate_timers || (app->cfg.headless && app->cfg.flush_effects)) &&
            lpw_async_has_inflight_http(&app->async_manager)) {
            lpw_async_wait(&app->async_manager, 25);
            if (drain_async_effects(app, NULL)) did_any = true;
        if(app->terminal)break;
        }
        if (!did_any) break;
    }
}

/* ==============================================================================================
 * 3. Layout, rendering & headless PNG
 * ============================================================================================== */

static bool lpw_compute_ancestor_clip_px(const HostApp *app, const LpLayoutNode *n,
                                         int *out_l, int *out_t, int *out_r, int *out_b) {
    if (!app || !n || !out_l || !out_t || !out_r || !out_b) return false;
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    int cl = 0;
    int ct = 0;
    int cr = (int)ceilf(app->vp.width_px * sc);
    int cb = (int)ceilf(app->vp.height_px * sc);
    for (const LpLayoutNode *p = n->parent; p; p = p->parent) {
        LpOverflow ox = lp_layout_used_overflow_x(p);
        LpOverflow oy = lp_layout_used_overflow_y(p);
        if (ox == LP_OVERFLOW_VISIBLE && oy == LP_OVERFLOW_VISIBLE) continue;
        float pox = 0.0f, poy = 0.0f;
        lp_styled_doc_viewport_origin(p, &pox, &poy);
        if (ox != LP_OVERFLOW_VISIBLE) {
            int pl = (int)floorf(pox * sc);
            int pr = (int)ceilf((pox + p->width) * sc);
            if (pl > cl) cl = pl;
            if (pr < cr) cr = pr;
        }
        if (oy != LP_OVERFLOW_VISIBLE) {
            int pt = (int)floorf(poy * sc);
            int pb = (int)ceilf((poy + p->height) * sc);
            if (pt > ct) ct = pt;
            if (pb < cb) cb = pb;
        }
    }
    *out_l = cl;
    *out_t = ct;
    *out_r = cr;
    *out_b = cb;
    return cr > cl && cb > ct;
}

static bool lpw_apply_child_hwnd_clip(HWND hwnd, bool *rgn_active,
                                      int rx, int ry, int rw, int rh,
                                      int cl, int ct, int cr, int cb) {
    int il = rx > cl ? rx : cl;
    int it = ry > ct ? ry : ct;
    int ir = (rx + rw) < cr ? (rx + rw) : cr;
    int ib = (ry + rh) < cb ? (ry + rh) : cb;
    if (ir <= il || ib <= it) return false;
    bool partial = (il > rx) || (it > ry) || (ir < rx + rw) || (ib < ry + rh);
    if (hwnd) {
        if (partial) {
            HRGN rgn = CreateRectRgn(il - rx, it - ry, ir - rx, ib - ry);
            if (rgn) {
                if (!SetWindowRgn(hwnd, rgn, TRUE)) {
                    DeleteObject(rgn);
                } else if (rgn_active) {
                    *rgn_active = true;
                }
            }
        } else if (rgn_active && *rgn_active) {
            SetWindowRgn(hwnd, NULL, TRUE);
            *rgn_active = false;
        }
    }
    return true;
}

static void sync_native_hwnds(HostApp *app) {
    HostRead sync_reader(app,true);
    if (!sync_reader || !app->hwnd || app->cfg.headless) return;
    for (size_t i = 0; i < app->native_hwnd_count; i++) app->native_hwnds[i].seen = false;

    if(host_poll_completion_fault(app))return;
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    for (size_t i = 0; i < host_doc(app)->node_count; i++) {
        const LpLayoutNode *n = host_doc(app)->all_nodes[i];
        if (!n || !n->native_mounted || !n->laid_out || n->style.display == LP_DISP_NONE || !n->style.visible || n->style.opacity <= 0.002f) {
            continue;
        }
        if (!n->record) continue;
        const char *nv_type = lp_element_attr(lp_mirror_get(lp_native_frame_mirror(host_frame(app)),n->mirror_id)->element, "viewType");
        if (!nv_type || !*nv_type) continue;
        LpwNativeViewInfo nv_info;
        memset(&nv_info, 0, sizeof(nv_info));
        if (!lpw_lookup_native_view(nv_type, &nv_info) || !nv_info.create_hwnd) continue;

        const LpElementValue *props = lp_element_native_properties(lp_mirror_get(lp_native_frame_mirror(host_frame(app)),n->mirror_id)->element);

        float ox = 0.0f, oy = 0.0f;
        lp_styled_doc_viewport_origin(n, &ox, &oy);
        float cw = fmaxf(0.0f, n->width - n->pad_left - n->pad_right);
        float ch = fmaxf(0.0f, n->height - n->pad_top - n->pad_bottom);
        int px = (int)lroundf((ox + n->pad_left) * sc);
        int py = (int)lroundf((oy + n->pad_top) * sc);
        int pw = (int)lroundf(cw * sc);
        int ph = (int)lroundf(ch * sc);

        MountedNativeHwnd *slot = NULL;
        for (size_t j = 0; j < app->native_hwnd_count; j++) {
            if (!app->native_hwnds[j].seen && app->native_hwnds[j].node_id == n->id &&
                strcmp(app->native_hwnds[j].view_type, nv_type) == 0) {
                slot = &app->native_hwnds[j];
                break;
            }
        }
        if (!slot) continue;
        {
            slot->props_generation = lp_native_frame_generation(sync_reader.held);
            if (nv_info.update_hwnd && slot->child_hwnd) {
                const auto seq=app->next_seq;const auto epoch=app->epoch;
                nv_info.update_hwnd(slot->child_hwnd, props, nv_info.user_data);
                if(app->frame!=sync_reader.held || seq!=app->next_seq || !lp_epoch_eq(epoch,app->epoch) || app->terminal)return;
            }
        }
        slot->seen = true;
        if (slot->child_hwnd) {
            int cl = 0, ct = 0, cr = 0, cb = 0;
            bool visible = (pw > 0 && ph > 0) &&
                           lpw_compute_ancestor_clip_px(app, n, &cl, &ct, &cr, &cb) &&
                           lpw_apply_child_hwnd_clip(slot->child_hwnd, &slot->clip_rgn_active,
                                                     px, py, pw, ph, cl, ct, cr, cb);
            const auto seq=app->next_seq;const auto epoch=app->epoch;
            if (!SetWindowPos(slot->child_hwnd, HWND_TOP, px, py, pw > 0 ? pw : 0, ph > 0 ? ph : 0,
                         SWP_NOACTIVATE | (visible ? SWP_SHOWWINDOW : SWP_HIDEWINDOW))) {
                app->terminal=true;
                snprintf(app->terminal_msg,sizeof(app->terminal_msg),"native HWND position failed (%lu)",(unsigned long)GetLastError());
                return;
            }
            if(app->frame!=sync_reader.held || seq!=app->next_seq || !lp_epoch_eq(epoch,app->epoch) || app->terminal)return;
        }
    }

    size_t keep = 0;
    for (size_t i = 0; i < app->native_hwnd_count; i++) {
        if (app->native_hwnds[i].seen) {
            app->native_hwnds[keep++] = app->native_hwnds[i];
        } else {
            if (app->native_hwnds[i].child_hwnd && IsWindow(app->native_hwnds[i].child_hwnd)) {
                DestroyWindow(app->native_hwnds[i].child_hwnd);
            }
            free(app->native_hwnds[i].view_type);
        }
    }
    app->native_hwnd_count = keep;
}

static size_t stage_native_mounts(HostApp *app,const LpViewMirror *snapshot,uint32_t *mounts) {
 size_t count=0;
 const LpEpoch epoch=app->epoch;const uint32_t seq=app->next_seq;auto *frame=app->frame;
 for(size_t i=0;i<snapshot->bucket_cap;i++) {
  const LpMirrorNode *m=snapshot->buckets[i];if(!m || !m->element)continue;
  const char *type=lp_element_attr(m->element,"viewType");LpwNativeViewInfo info={};
  if(!type || !lpw_lookup_native_view(type,&info))continue;
  if(app->cfg.headless){if(info.draw_d2d)mounts[count++]=m->id;continue;}
  MountedNativeHwnd *slot=nullptr;
  for(size_t j=0;j<app->native_hwnd_count;j++)if(app->native_hwnds[j].node_id==m->id && !strcmp(app->native_hwnds[j].view_type,type)){slot=&app->native_hwnds[j];break;}
  if(!slot && app->hwnd && info.create_hwnd) {
   HWND child=info.create_hwnd(app->hwnd,lp_element_native_properties(m->element),info.user_data);
   if(seq!=app->next_seq || !lp_epoch_eq(epoch,app->epoch) || frame!=app->frame || app->terminal){if(child)DestroyWindow(child);app->terminal=true;return 0;}
   if(!child)continue;
   if(app->native_hwnd_count>=SIZE_MAX/sizeof(MountedNativeHwnd)){DestroyWindow(child);app->terminal=true;return 0;}
   auto *v=(MountedNativeHwnd *)realloc(app->native_hwnds,(app->native_hwnd_count+1)*sizeof(MountedNativeHwnd));
   char *name=_strdup(type);
   if(!v || !name){if(v)app->native_hwnds=v;free(name);DestroyWindow(child);continue;}
   app->native_hwnds=v;app->native_hwnd_cap=app->native_hwnd_count+1;
   slot=&v[app->native_hwnd_count++];*slot={};slot->node_id=m->id;slot->view_type=name;slot->child_hwnd=child;slot->props_generation=app->generation;
  }
  if(slot && slot->child_hwnd)mounts[count++]=m->id;
 }
 return count;
}
static const LpLayoutNode *host_find_click_text(HostApp *app,const char *text) {
 const auto *doc=host_doc(app);
 if(!doc || !text || !*text)return nullptr;
 for(size_t i=0;i<doc->node_count;i++) {
  const auto *leaf=doc->all_nodes[i];
  if(!leaf)continue;
  const auto *subject=leaf->id>=0?lp_mirror_get(lp_native_frame_mirror(host_frame(app)),leaf->mirror_id):nullptr;
  bool matches=(leaf->text && strstr(leaf->text,text)) || (subject && subject->label && strstr(subject->label,text));
  if(!matches)continue;
  for(const auto *n=leaf;n;n=n->dom_parent) {
   if(n->id<0)continue;
   const auto *m=lp_mirror_get(lp_native_frame_mirror(host_frame(app)),n->mirror_id);
   if(m && !m->enabled)break;
   if(m && lp_element_props_subscribed(m->element,LP_EVENT_CLICK))return n;
  }
 }
 return nullptr;
}

/* ==============================================================================================
 * 3. Native Controls, UI Automation, Events & Frame Pipeline (modularized in windows/host/)
 * ============================================================================================== */

#ifdef LP_NATIVE_DEV
static void host_dev_poll(HostApp *app);
#endif

#include "host/host_native_inputs.inc"
#include "host/host_uia.inc"
#include "host/host_events.inc"
#include "host/host_frame_pipeline.inc"

#ifdef LP_NATIVE_DEV
#include "dev_hmr.inc"
#endif

/* ==============================================================================================
 * 4. Interactive Win32 window
 * ============================================================================================== */

/* OS queries report available pointing capabilities. Hybrid primary-pointer choice
 * is not exposed by these APIs, so do not infer it from the union of devices. */
static void update_media_environment(HostApp *app) {
    uint32_t env=LP_MEDIA_REQ_SCREEN;
    BOOL animations=TRUE;
    if(SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animations,0))
        env|=animations ? LP_MEDIA_REQ_MOTION_NO_PREF : LP_MEDIA_REQ_MOTION_REDUCE;
    int digitizer=GetSystemMetrics(SM_DIGITIZER);
    bool coarse=(digitizer&NID_READY) && (digitizer&(NID_INTEGRATED_TOUCH|NID_EXTERNAL_TOUCH));
    bool pen=(digitizer&NID_READY) && (digitizer&(NID_INTEGRATED_PEN|NID_EXTERNAL_PEN));
    bool mouse=GetSystemMetrics(SM_MOUSEPRESENT)!=0;
    bool fine=mouse || pen;
    if(coarse)env|=LP_MEDIA_REQ_ANY_POINTER_COARSE;
    if(fine)env|=LP_MEDIA_REQ_ANY_POINTER_FINE;
    if(mouse)env|=LP_MEDIA_REQ_ANY_HOVER;
    else if(!pen)env|=LP_MEDIA_REQ_ANY_HOVER_NONE;
    if(fine && !coarse) {
        env|=LP_MEDIA_REQ_POINTER_FINE;
        if(mouse && !pen)env|=LP_MEDIA_REQ_HOVER;
    } else if(coarse && !fine)env|=LP_MEDIA_REQ_POINTER_COARSE|LP_MEDIA_REQ_HOVER_NONE;
    else if(!fine && !coarse)env|=LP_MEDIA_REQ_POINTER_NONE|LP_MEDIA_REQ_ANY_POINTER_NONE|LP_MEDIA_REQ_HOVER_NONE;
    lp_viewport_set_media_environment(&app->vp,env);
}

static void update_viewport_from_client(HostApp *app) {
    RECT rc;
    GetClientRect(app->hwnd, &rc);
    float wpx = (float)(rc.right - rc.left), hpx = (float)(rc.bottom - rc.top);
    app->vp.width_px = fmaxf(1.0f, wpx / app->scale);
    app->vp.height_px = fmaxf(1.0f, hpx / app->scale);
}

static void on_timer(HostApp *app, UINT_PTR id) {
#ifdef LP_NATIVE_DEV
    if (id == DEV_WATCH_TIMER_ID) {
        host_poll_completion_fault(app);
        host_dev_poll(app);
        ensure_dev_watch_timer(app);
        return;
    }
#endif
    if (id == FRAME_TIMER_ID) {
        smooth_scroll_tick(app);
        bool anim = app->has_anim_imgs || (app->frame && lp_native_frame_animations_running(app->frame));
        if (anim) {
            host_relayout(app);
            InvalidateRect(app->hwnd, NULL, FALSE);
        }
        ensure_frame_timer(app);
        if (!app->smooth_on && !app->has_anim_imgs &&
            !(app->frame && lp_native_frame_animations_running(app->frame))) {
            InvalidateRect(app->hwnd, NULL, FALSE); /* final settled frame */
        }
        return;
    }
    if (id == SMOKE_TIMER_ID) {
        KillTimer(app->hwnd, id);
        fprintf(stdout, LPW_LOG_PREFIX "smoke: window alive, frames_painted=%llu, closing\n",
                (unsigned long long)app->frames_painted);
        fflush(stdout);
        DestroyWindow(app->hwnd);
        return;
    }
    for (size_t i = 0; i < app->win_timer_count; i++) {
        if (app->win_timers[i].timer_id != id) continue;
        WinTimer t = app->win_timers[i];
        KillTimer(app->hwnd, id);
        app->win_timers[i] = app->win_timers[--app->win_timer_count];
        if (app->terminal) return;
        if (!host_send_effect_resp(app, 4u, t.value, 0u, "")) app->terminal = true;
        host_process_queued_work(app, false);
        host_mark_layout_dirty(app);
        host_relayout_and_redraw(app);
        return;
    }
    KillTimer(app->hwnd, id);
}

static LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    HostApp *app = (HostApp *)GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    if (msg == WM_NCCREATE) {
        CREATESTRUCTW *cs = (CREATESTRUCTW *)lp;
        app = (HostApp *)cs->lpCreateParams;
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR)app);
        app->hwnd = hwnd;
        InterlockedIncrement(&g_lpw_live_windows);
        if (app->ws) lpw_ws_set_window(app->ws, hwnd);
        lpw_async_set_window(&app->async_manager, hwnd);
        lpw_plugin_set_window(&app->plugin_owner, hwnd);
        lpw_img_register_wake_hwnd(hwnd, LPW_MSG_ASYNC_WAKE);
#ifdef LP_NATIVE_DEV
        ensure_dev_watch_timer(app);
#endif
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
    if (!app) return DefWindowProcW(hwnd, msg, wp, lp);
    host_poll_completion_fault(app);
    float sc = app->scale > 0.0f ? app->scale : 1.0f;
    switch (msg) {
        case LPW_MSG_WS_EVENT: {
            LpwWsEvent *e = app->ws ? lpw_ws_drain(app->ws) : NULL;
            while (e) {
                LpwWsEvent *next = e->next;
                host_send_effect_resp_span(app, e->tag, e->id, e->code, e->text, e->text_len);
                host_process_queued_work(app, false);
                free(e->text);
                free(e);
                e = next;
            }
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
            return 0;
        }
        case LPW_MSG_ASYNC_EVENT: {
            bool redraw = false;
            bool any = drain_async_effects(app, &redraw);
            if (any) {
                host_process_queued_work(app, false);
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
            } else if (redraw) {
                host_mark_paint_dirty(app);
            }
            return 0;
        }
        case LPW_MSG_ASYNC_WAKE:
            lpw_handle_async_wake(app);
            return 0;
        case WM_COMMAND:
            lpw_native_edit_handle_command(app, wp, lp);
            return 0;
        case WM_CTLCOLOREDIT:
        case WM_CTLCOLORSTATIC: {
            LRESULT r = lpw_native_edit_handle_ctlcolor(app, (HDC)wp, (HWND)lp);
            if (r) return r;
            break;
        }
        case WM_ERASEBKGND:
            return 1;
        case WM_PAINT:
            on_paint(app);
            return 0;
        case WM_SIZE:
            if (app->hwnd_rt) app->hwnd_rt->Resize(D2D1::SizeU(LOWORD(lp), HIWORD(lp)));
            if (LOWORD(lp) > 0 && HIWORD(lp) > 0) {
                update_viewport_from_client(app);
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
            }
            return 0;
        case WM_SETTINGCHANGE:
        case WM_DEVICECHANGE:
        case WM_INPUT_DEVICE_CHANGE:
            update_media_environment(app);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
            return 0;
        case WM_DPICHANGED: {
            app->dpi = HIWORD(wp);
            app->scale = (float)app->dpi / 96.0f;
            if (app->hwnd_rt) app->hwnd_rt->SetDpi((float)app->dpi, (float)app->dpi);
            if (app->dc_rt) app->dc_rt->SetDpi((float)app->dpi, (float)app->dpi);
            RECT *r = (RECT *)lp;
            SetWindowPos(hwnd, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top,
                         SWP_NOZORDER | SWP_NOACTIVATE);
            update_viewport_from_client(app);
            host_mark_layout_dirty(app);
            host_relayout_and_redraw(app);
            return 0;
        }
        case WM_POINTERDOWN:
        case WM_POINTERUPDATE:
        case WM_POINTERUP:
        case WM_POINTERCAPTURECHANGED:
            if (on_win_pointer(app, msg, wp)) return 0;
            break;
        case WM_MOUSEMOVE:
            on_mouse_move(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, wp);
            return 0;
        case WM_MOUSELEAVE:
            app->tracking_leave = false;
            if (app->inter.hover_id != -1 && !app->mouse_down) {
                app->inter.hover_id = -1;
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
            }
            return 0;
        case WM_LBUTTONDOWN:
            on_mouse_down(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, false, wp);
            return 0;
        case WM_LBUTTONDBLCLK:
            on_mouse_down(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, true, wp);
            return 0;
        case WM_LBUTTONUP:
            on_mouse_up(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, wp);
            return 0;
        case WM_RBUTTONDOWN:
            on_right_button(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, true, wp);
            return 0;
        case WM_RBUTTONUP:
            on_right_button(app, (float)GET_X_LPARAM(lp) / sc, (float)GET_Y_LPARAM(lp) / sc, false, wp);
            return 0;
        case WM_CONTEXTMENU:
            app->context_menu_count++;
            if ((HWND)wp != hwnd && lpw_native_edit_find_hwnd(app, (HWND)wp)) {
                break; /* Preserve native Win32 EDIT system context menu */
            }
            return 0;
        case WM_SETFOCUS:
            lpw_ime_sync_caret(app);
            lpw_uia_notify_focus(app);
            return 0;
        case WM_KILLFOCUS:
            if (app->win_caret_created) {
                DestroyCaret();
                app->win_caret_created = false;
            }
            lpw_ime_clear_preedit(app);
            InvalidateRect(hwnd, NULL, FALSE);
            return 0;
        case WM_CAPTURECHANGED:
            if (app->mouse_down && (HWND)lp != hwnd) {
                app->mouse_down = false;
                app->drag_candidate = false;
                app->inter.dragging_id = -1;
                app->inter.drop_over_id = -1;
                app->inter.active_id = -1;
                host_mark_layout_dirty(app);
                host_relayout_and_redraw(app);
            }
            return 0;
        case WM_XBUTTONUP:
            if (GET_XBUTTON_WPARAM(wp) == XBUTTON1 && host_doc(app)->can_go_back) {
                LpByteBuf p;
                lp_buf_init(&p);
                if (lp_codec_encode_back(&p)) {
                    host_send_named(app, LP_NAMED_BACK, p.data, p.len);
                    host_process_queued_work(app, false);
                    host_mark_layout_dirty(app);
                    host_relayout_and_redraw(app);
                }
                lp_buf_free(&p);
            }
            return TRUE;
        case WM_MOUSEWHEEL:
        case WM_MOUSEHWHEEL: {
            POINT pt = {GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
            ScreenToClient(hwnd, &pt);
            float notches = (float)GET_WHEEL_DELTA_WPARAM(wp) / (float)WHEEL_DELTA;
            if (msg == WM_MOUSEWHEEL) on_wheel(app, pt.x / sc, pt.y / sc, -notches, 0.0f);
            else on_wheel(app, pt.x / sc, pt.y / sc, 0.0f, notches);
            return 0;
        }
        case WM_SETCURSOR:
            if (LOWORD(lp) == HTCLIENT) {
                const LpLayoutNode *hit = lp_styled_doc_hit_test(host_doc(app), app->pointer_x, app->pointer_y, false);
                if (hit && hit->style.cursor == LP_CURSOR_NONE) {
                    SetCursor(NULL);
                    return TRUE;
                }
                LPCWSTR cur = IDC_ARROW;
                if (hit && hit->style.cursor != LP_CURSOR_AUTO) {
                    switch (hit->style.cursor) {
                        case LP_CURSOR_DEFAULT:      cur = IDC_ARROW; break;
                        case LP_CURSOR_POINTER:      cur = IDC_HAND; break;
                        case LP_CURSOR_TEXT:
                        case LP_CURSOR_VERTICAL_TEXT:cur = IDC_IBEAM; break;
                        case LP_CURSOR_WAIT:         cur = IDC_WAIT; break;
                        case LP_CURSOR_PROGRESS:     cur = IDC_APPSTARTING; break;
                        case LP_CURSOR_CROSSHAIR:
                        case LP_CURSOR_CELL:         cur = IDC_CROSS; break;
                        case LP_CURSOR_HELP:         cur = IDC_HELP; break;
                        case LP_CURSOR_NOT_ALLOWED:
                        case LP_CURSOR_NO_DROP:      cur = IDC_NO; break;
                        case LP_CURSOR_MOVE:
                        case LP_CURSOR_ALL_SCROLL:
                        case LP_CURSOR_GRAB:
                        case LP_CURSOR_GRABBING:     cur = IDC_SIZEALL; break;
                        case LP_CURSOR_E_RESIZE:
                        case LP_CURSOR_W_RESIZE:
                        case LP_CURSOR_EW_RESIZE:
                        case LP_CURSOR_COL_RESIZE:   cur = IDC_SIZEWE; break;
                        case LP_CURSOR_N_RESIZE:
                        case LP_CURSOR_S_RESIZE:
                        case LP_CURSOR_NS_RESIZE:
                        case LP_CURSOR_ROW_RESIZE:   cur = IDC_SIZENS; break;
                        case LP_CURSOR_NE_RESIZE:
                        case LP_CURSOR_SW_RESIZE:
                        case LP_CURSOR_NESW_RESIZE:  cur = IDC_SIZENESW; break;
                        case LP_CURSOR_NW_RESIZE:
                        case LP_CURSOR_SE_RESIZE:
                        case LP_CURSOR_NWSE_RESIZE:  cur = IDC_SIZENWSE; break;
                        default:                     cur = IDC_ARROW; break;
                    }
                } else if (hit && hit->kind == LP_LN_INPUT && hit->enabled) cur = IDC_IBEAM;
                else if (hit && hit->kind == LP_LN_BUTTON && hit->enabled) cur = IDC_HAND;
                else if (hit && lpw_enclosing_link(app, hit) != NULL) cur = IDC_HAND;
                else if (app->inter.dragging_id != -1) cur = IDC_SIZEALL;
                SetCursor(LoadCursorW(NULL, cur));
                return TRUE;
            }
            break;
        case WM_IME_STARTCOMPOSITION:
            app->ime_composing = true;
            lpw_ime_sync_caret(app);
            return 0;
        case WM_IME_COMPOSITION:
            if (on_ime_composition(app, lp)) return 0;
            break;
        case WM_IME_ENDCOMPOSITION:
            lpw_ime_clear_preedit(app);
#ifdef LP_NATIVE_DEV
            if (app->dev_hmr_deferred) {
                app->dev_hmr_deferred = false;
                host_dev_poll(app);
            }
#endif
            InvalidateRect(hwnd, NULL, FALSE);
            return 0;
        case WM_GETOBJECT:
            if ((LONG)lp == LPW_UiaRootObjectId) {
                LpwUiaRootProvider *prov = lpw_uia_get_provider(app);
                if (prov && g_lpw_uia.return_provider) {
                    return g_lpw_uia.return_provider(hwnd, wp, lp, static_cast<LpwIRawElementProviderSimple *>(prov));
                }
            }
            break;
        case WM_KEYDOWN:
        case WM_SYSKEYDOWN:
            if (on_key_down(app, wp, lp)) return 0;
            break;
        case WM_KEYUP:
        case WM_SYSKEYUP:
            on_key_up(app, wp, lp);
            return 0;
        case WM_CHAR:
            on_char(app, (wchar_t)wp);
            return 0;
        case WM_TIMER:
            on_timer(app, (UINT_PTR)wp);
            return 0;
        case WM_DESTROY:
            if (app->win_caret_created) {
                DestroyCaret();
                app->win_caret_created = false;
            }
            if (app->frame_timer_on) {
                KillTimer(hwnd, FRAME_TIMER_ID);
                app->frame_timer_on = false;
            }
#ifdef LP_NATIVE_DEV
            if (app->dev_watch_timer_on) {
                KillTimer(hwnd, DEV_WATCH_TIMER_ID);
                app->dev_watch_timer_on = false;
            }
#endif
            lpw_img_unregister_wake_hwnd(hwnd);
            lpw_native_edits_destroy(app);
            if (app->uia_provider) {
                LpwUiaRootProvider *prov = (LpwUiaRootProvider *)app->uia_provider;
                prov->detach();
                prov->Release();
                app->uia_provider = NULL;
            }
            lpw_plugin_set_window(&app->plugin_owner, NULL);
            lpw_async_set_window(&app->async_manager, NULL);
            discard_device_resources(app);
            app->hwnd = NULL;
            if (InterlockedDecrement(&g_lpw_live_windows) <= 0) {
                PostQuitMessage(0);
            }
            return 0;
        default:
            break;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

typedef BOOL(WINAPI *PFN_SetDpiCtx)(HANDLE);
typedef UINT(WINAPI *PFN_GetDpiForWindow)(HWND);
typedef BOOL(WINAPI *PFN_AdjustForDpi)(LPRECT, DWORD, BOOL, DWORD, UINT);
typedef UINT(WINAPI *PFN_GetDpiForSystem)(void);

static int run_window(HostApp *app) {
    /* Per-monitor v2 DPI awareness at runtime (Lean's embedded manifest declares none, LINK.md §6) */
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    PFN_SetDpiCtx set_ctx = user32 ? (PFN_SetDpiCtx)(void *)GetProcAddress(user32, "SetProcessDpiAwarenessContext") : NULL;
    if (!set_ctx || !set_ctx((HANDLE)-4 /* DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 */)) SetProcessDPIAware();
    PFN_GetDpiForSystem dpi_sys = user32 ? (PFN_GetDpiForSystem)(void *)GetProcAddress(user32, "GetDpiForSystem") : NULL;
    PFN_GetDpiForWindow dpi_win = user32 ? (PFN_GetDpiForWindow)(void *)GetProcAddress(user32, "GetDpiForWindow") : NULL;
    PFN_AdjustForDpi adjust = user32 ? (PFN_AdjustForDpi)(void *)GetProcAddress(user32, "AdjustWindowRectExForDpi") : NULL;

    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
    wc.hIcon = LoadIconW(NULL, IDI_APPLICATION);
    wc.lpszClassName = L"LakeportDesktopWindow";
    RegisterClassExW(&wc);

    app->dpi = dpi_sys ? dpi_sys() : 96;
    app->scale = (float)app->dpi / 96.0f;
    DWORD style = WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN;
    RECT r = {0, 0, (LONG)lroundf(app->cfg.width * app->scale), (LONG)lroundf(app->cfg.height * app->scale)};
    if (adjust) adjust(&r, style, FALSE, 0, app->dpi);
    else AdjustWindowRectEx(&r, style, FALSE, 0);
    wchar_t *wtitle = config_wide(app->cfg.title);
    if (!wtitle) return 1;
    app->next_timer_id = FIRST_DYNAMIC_TIMER_ID;
    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, wtitle, style, CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left,
                                r.bottom - r.top, NULL, NULL, inst, app);
    free(wtitle);
    if (!hwnd) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: CreateWindowExW failed (%lu)\n", (unsigned long)GetLastError());
        return 1;
    }
    if (dpi_win) {
        UINT d = dpi_win(hwnd);
        if (d && d != app->dpi) {
            app->dpi = d;
            app->scale = (float)d / 96.0f;
        }
    }
    update_viewport_from_client(app);
    host_relayout(app);
    ShowWindow(hwnd, SW_SHOWNORMAL);
    /* Guarantee synchronous initial interactive paint without any background polling timer */
    InvalidateRect(hwnd, NULL, FALSE);
    UpdateWindow(hwnd);
    if (app->frames_painted == 0) {
        RedrawWindow(hwnd, NULL, NULL, RDW_INVALIDATE | RDW_UPDATENOW | RDW_FRAME);
    }
    if (app->cfg.smoke_seconds > 0 && !SetTimer(hwnd, SMOKE_TIMER_ID, (UINT)(app->cfg.smoke_seconds * 1000.0), NULL)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: smoke timer allocation failed (%lu)\n", (unsigned long)GetLastError());
        return 1;
    }
    fprintf(stdout, LPW_LOG_PREFIX "window up: hwnd=%p dpi=%u viewport=%.0fx%.0f visible=%d frames=%llu\n",
            (void *)hwnd, app->dpi, app->vp.width_px, app->vp.height_px, IsWindowVisible(hwnd) ? 1 : 0,
            (unsigned long long)app->frames_painted);
    fflush(stdout);

    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    return app->terminal ? 1 : (int)m.wParam;
}

/* ==============================================================================================
 * 5. Bootstrap, scripted actions & entry point
 * ============================================================================================== */

static char *host_mirror_default_route_url(const LpViewMirror *mirror) {
    if (!mirror || mirror->router_count == 0) return NULL;
    const LpMirrorNode *mn = lp_mirror_get(mirror, mirror->router_ids[0]);
    if (mn && mn->element) {
        const LpElementValue *router = lp_element_value_at(mn->element, 4);
        if (router && router->kind != LP_ELEMENT_NONE) {
            const LpElementValue *url = lp_element_value_at(router, 0);
            if (url && url->kind == LP_ELEMENT_STRING && url->as.span.ptr && url->as.span.len > 0) {
                char *copy = (char *)malloc(url->as.span.len + 1);
                if (!copy) return NULL;
                memcpy(copy, url->as.span.ptr, url->as.span.len);
                copy[url->as.span.len] = '\0';
                return copy;
            }
        }
    }
    return _strdup("/");
}

static void host_deliver_initial_navigate(HostApp *app, bool flush_timers) {
    if (!app || app->terminal) return;
    const char *explicit_url = (app->cfg.initial_url && *app->cfg.initial_url) ? app->cfg.initial_url : NULL;
    char *default_url = NULL;
    const char *launch_url = explicit_url;
    if (!launch_url && app->mirror.router_count > 0) {
        default_url = host_mirror_default_route_url(&app->mirror);
        launch_url = default_url ? default_url : "/";
    }
    if (!launch_url) return;
    LpByteBuf nav;
    lp_buf_init(&nav);
    if (lp_codec_encode_navigate(launch_url, &nav)) {
        host_send_named(app, LP_NAMED_NAVIGATE, nav.data, nav.len);
        host_process_queued_work(app, flush_timers);
    }
    lp_buf_free(&nav);
    free(default_url);
}

static void execute_cli_actions(HostApp *app, bool flush_timers) {
    host_deliver_initial_navigate(app, flush_timers);
    for (size_t i = 0; i < app->cfg.action_count && !app->terminal; i++) {
        const CliAction *act = &app->cfg.actions[i];
        if (act->kind == ACT_EXPECT_TEXT) {
            bool found = false;
            for (size_t j = 0; j < app->mirror.bucket_cap; j++) {
                const LpMirrorNode *node = app->mirror.buckets[j];
                if (node && node->kind == LP_NODE_TEXT && node->value && act->text && !strcmp(node->value, act->text)) found = true;
            }
            if (!found) {
                app->terminal = true;
                snprintf(app->terminal_msg, sizeof app->terminal_msg, "expected text missing: %.160s", act->text ? act->text : "");
            }
#ifdef LP_NATIVE_DEV
        } else if (act->kind == ACT_DEV_MODULE) {
            char error[512] = {};
            if (host_admit_module_styled(app, act->text, nullptr, error, sizeof error))
                fprintf(stderr, LPW_LOG_PREFIX "native HMR admitted reload=%u\n", app->epoch.reload);
            else fprintf(stderr, LPW_LOG_PREFIX "native HMR refused: %s\n", error);
        } else if (act->kind == ACT_EXPECT_STALE) {
            if (!host_expect_stale_epoch(app)) {
                app->terminal = true;
                snprintf(app->terminal_msg, sizeof app->terminal_msg, "old epoch was not refused");
            }
#endif
        } else if (act->kind == ACT_CLICK_SERIAL) {
            host_send_press(app, act->serial);
            host_process_queued_work(app, flush_timers);
        } else if (act->kind == ACT_CLICK_TEXT) {
            host_relayout(app);
            const LpLayoutNode *btn = host_find_click_text(app, act->text);
            if (btn && btn->id >= 0) {
                host_send_press(app, (uint32_t)btn->id);
                host_process_queued_work(app, flush_timers);
            } else {
                app->terminal = true;
                fprintf(stderr, LPW_LOG_PREFIX "error: --click-text '%s' matched no enabled click binding\n",
                        act->text ? act->text : "");
            }
        } else if (act->kind == ACT_INPUT_SERIAL) {
            host_send_input(app, act->serial, act->text);
            host_process_queued_work(app, flush_timers);
        }
    }
}

#ifdef LP_NATIVE_DEV
#include "dev_watch.inc"
#endif

static void host_cleanup(HostApp *app) {
    if (!app) return;
    lpw_ime_clear_preedit(app);
    lpw_native_edits_destroy(app);
    if (app->uia_provider) {
        LpwUiaRootProvider *prov = (LpwUiaRootProvider *)app->uia_provider;
        prov->detach();
        prov->Release();
        app->uia_provider = NULL;
    }
    lpw_plugin_close(&app->plugin_owner);
    lpw_async_set_window(&app->async_manager, NULL);
    lpw_async_shutdown(&app->async_manager);
    lpw_ws_destroy(app->ws);
    app->ws = NULL;
    for (size_t i = 0; i < app->native_hwnd_count; i++) {
        if (app->native_hwnds[i].child_hwnd && IsWindow(app->native_hwnds[i].child_hwnd)) {
            DestroyWindow(app->native_hwnds[i].child_hwnd);
        }
        free(app->native_hwnds[i].view_type);
    }
    free(app->native_hwnds);
    app->native_hwnds = NULL;
    app->native_hwnd_count = app->native_hwnd_cap = 0;
    if (InterlockedCompareExchange(&g_lpw_live_windows, 0, 0) <= 0) {
        lpw_img_cache_clear();
    }
    if (app->runtime_handle) {
        if (host_api(app)->lifecycle(app->runtime_handle) == LP_READY) host_api(app)->dispose(app->runtime_handle);
        host_api(app)->release(app->runtime_handle);
        app->runtime_handle = 0;
    }
#ifdef LP_NATIVE_DEV
    app->runtime = nullptr;
    host_dev_unload_active_module();
#endif
    lp_native_frame_release(app->frame);
    lp_native_stylesheet_release(app->styles);
    lp_native_engine_release(app->engine);
    free(app->input_scrolls);
    lp_mirror_free(&app->mirror);

    if (app->wic) app->wic->Release();
    if (app->d2d) app->d2d->Release();
    lp_measurer_destroy(app->measurer);
    free(app->clipboard_buf);
    free(app->last_window_title);
    app->last_window_title = NULL;
    lpw_kv_free(&app->kv);
    for (size_t i = 0; i < app->queued_effect_count; i++) lp_effect_req_free(&app->queued_effects[i]);
    free(app->queued_effects);
    free(app->pending_timers);
    free(app->win_timers);
    free(app->cfg.dev_manifest);
    free(app->cfg.dev_initial_module_sha);
    free(app->cfg.headless_png);
    free(app->cfg.receipt_path);
    free(app->cfg.initial_url);
    for (size_t i = 0; i < app->cfg.action_count; i++) free(app->cfg.actions[i].text);
    free(app->cfg.actions);
    free(app->cfg.app_name);
    free(app->cfg.title);
    free(app->cfg.bundle_id);
    free(app->cfg.exe_dir);
    free(app->cfg.css_path);
}

#ifndef LAKEPORT_HOST_NO_MAIN
int main(int argc_ansi, char **argv_ansi) {
    (void)argc_ansi;
    (void)argv_ansi;
    /* UTF-8 argv from the wide command line */
    int wargc = 0;
    wchar_t **wargv = CommandLineToArgvW(GetCommandLineW(), &wargc);
    char **argv = (char **)calloc((size_t)(wargc > 0 ? wargc : 1) + 1, sizeof(char *));
    if (!wargv || !argv) return config_error("argv allocation") ? 0 : 2;
    for (int i = 0; i < wargc; i++) {
        int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wargv[i], -1, NULL, 0, NULL, NULL);
        argv[i] = n ? (char *)malloc((size_t)n) : NULL;
        if (!argv[i] || !WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wargv[i], -1, argv[i], n, NULL, NULL)) {
            return config_error("UTF16 argv") ? 0 : 2;
        }
    }
    int argc = wargc;
    if (wargv) LocalFree(wargv);

    /* Per-instance heap allocation (replaces process-global static HostApp singleton) */
    HostApp *app = (HostApp *)calloc(1, sizeof(HostApp));
    if (!app) {
        for (int i = 0; i < argc; i++) free(argv[i]);
        free(argv);
        return config_error("HostApp allocation") ? 0 : 2;
    }
    app->inter.hover_id = app->inter.active_id = app->inter.focus_id = app->inter.dragging_id = app->inter.drop_over_id = -1;
    app->edit_node_id = -1;
    if (!parse_cli(argc, argv, &app->cfg)) {
        host_cleanup(app);
        free(app);
        for (int i = 0; i < argc; i++) free(argv[i]);
        free(argv);
        return 2;
    }
#ifdef LP_NATIVE_DEV
    app->dev_sequence = app->cfg.dev_initial_sequence;
    if (app->cfg.dev_initial_module_sha) {
        if (!dev_sha_valid(app->cfg.dev_initial_module_sha)) {
            host_cleanup(app);
            free(app);
            for (int i = 0; i < argc; i++) free(argv[i]);
            free(argv);
            return config_error("invalid initial module hash") ? 0 : 2;
        }
        memcpy(app->dev_module_sha, app->cfg.dev_initial_module_sha, 65);
    }
#endif

#ifdef LAKEPORT_HAS_AUTOLINK_PLUGINS
    lakeport_autolink_register_plugins();
#endif

    int rc = 1;
    bool com_inited = false;
    if (lp_glue_abi() != LP_GLUE_ABI || lp_wire_schema() != LP_WIRE_SCHEMA || lp_ptr_bytes() != sizeof(uintptr_t)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: runtime ABI mismatch: glue=%u expected=%u wire=%u expected=%u pointer=%u expected=%zu\n",
                lp_glue_abi(), LP_GLUE_ABI, lp_wire_schema(), LP_WIRE_SCHEMA, lp_ptr_bytes(), sizeof(uintptr_t));
        goto done;
    }
    app->runtime_handle = lp_open();
    if (!app->runtime_handle) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: lp_open failed\n");
        goto done;
    }
    {
        int32_t reserve_rc = lp_reserve(app->runtime_handle, 65536, app->cfg.public_cap, app->cfg.held_cap);
        if (reserve_rc != LP_OK) {
            fprintf(stderr, LPW_LOG_PREFIX "fatal: lp_reserve failed (%d), public=%u held=%u\n",
                    reserve_rc, app->cfg.public_cap, app->cfg.held_cap);
            goto done;
        }
    }
    {
        HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
        if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) {
            fprintf(stderr, LPW_LOG_PREFIX "fatal: CoInitializeEx failed (0x%08lx)\n", (unsigned long)hr);
            goto done;
        }
        com_inited = SUCCEEDED(hr);
        hr = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &app->d2d);
        if (FAILED(hr) || !app->d2d) {
            fprintf(stderr, LPW_LOG_PREFIX "fatal: D2D1CreateFactory failed (0x%08lx)\n", (unsigned long)hr);
            goto done;
        }
    }
    {
        int32_t init_rc = lp_init(app->runtime_handle);
        if (init_rc != LP_OK) {
            fprintf(stderr, LPW_LOG_PREFIX "fatal: lp_init(app->runtime_handle) failed (%d)\n", init_rc);
            goto done;
        }
    }
    app->epoch = app->cfg.epoch;
    app->next_seq = 0u;
    app->pub_cap = app->cfg.public_cap;
    app->held_cap = app->cfg.held_cap;
    if (app->pub_cap > lp_public_cap(app->runtime_handle) || app->held_cap > lp_held_cap(app->runtime_handle)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: reserved runtime buffers do not cover configured capacities\n");
        goto done;
    }

    lp_mirror_init(&app->mirror);
    lpw_kv_open(&app->kv, app->cfg.app_name);
    app->measurer = lp_measurer_create(1.0f, 1.0f);
    if (!app->measurer) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: DirectWrite measurer unavailable\n");
        goto done;
    }
    /* Bundled fonts: <exe>/fonts (Windows bundle layout), else <exe>/assets/fonts (Linux layout) */
    {
        std::string fonts_dir = std::string(app->cfg.exe_dir) + "\\fonts";
        if (!dir_has_fonts(fonts_dir.c_str())) fonts_dir = std::string(app->cfg.exe_dir) + "\\assets\\fonts";
        if (dir_has_fonts(fonts_dir.c_str())) {
            app->font_files = lp_measurer_register_fonts_dir(app->measurer, fonts_dir.c_str());
            if (!app->font_files) {
                fprintf(stderr, LPW_LOG_PREFIX "fatal: private font environment refused\n");
                goto done;
            }
        }
    }
    {
        size_t css_len = 0;
        uint8_t *css_bytes = lpw_read_file(app->cfg.css_path, &css_len);
        if (css_bytes) {
            LpNativeError style_error = {};
            if (lp_native_stylesheet_parse(css_bytes, css_len, &app->styles, &style_error) == LP_NATIVE_READY) {
                app->has_sheet = true;
            } else {
                fprintf(stderr, LPW_LOG_PREFIX "warning: failed to parse %s: %s\n",
                        app->cfg.css_path, style_error.message);
            }
            free(css_bytes);
        } else {
            fprintf(stderr, LPW_LOG_PREFIX "warning: stylesheet %s not found\n", app->cfg.css_path);
        }
    }
    {
        LpNativeHostCallbacks callbacks = lp_measurer_dwrite_callbacks(app->measurer);
        LpNativeError engine_error = {};
        if (lp_native_engine_create(&callbacks, &app->engine, &engine_error) != LP_NATIVE_READY) {
            fprintf(stderr, LPW_LOG_PREFIX "fatal: native engine creation failed (%d node=%lld): %s\n",
                    (int)engine_error.status, (long long)engine_error.node_id, engine_error.message);
            goto done;
        }
    }

    app->vp.width_px = (float)app->cfg.width;
    app->vp.height_px = (float)app->cfg.height;
    app->vp.density = 1.0f;
    app->vp.font_scale = 1.0f;
    app->vp.dark = app->cfg.dark;
    update_media_environment(app);

    if (!host_send_initialize(app)) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: session initialize failed (%s)\n", app->terminal_msg);
        goto done;
    }
    {
        bool flush = app->cfg.headless && app->cfg.flush_effects;
        host_process_queued_work(app, flush);
        execute_cli_actions(app, flush);
    }

    if (app->terminal) {
        fprintf(stderr, LPW_LOG_PREFIX "fatal: %s\n", app->terminal_msg);
        rc = 1;
    }
#ifdef LP_NATIVE_DEV
    else if (app->cfg.dev_session) {
        rc = host_dev_session(app);
    }
#endif
    else if (app->cfg.headless) {
        rc = run_headless(app);
    } else {
        rc = run_window(app);
    }

done:
    host_cleanup(app);
    free(app);
    if (com_inited) CoUninitialize();
    for (int i = 0; i < argc; i++) free(argv[i]);
    free(argv);
    return rc;
}
#endif /* LAKEPORT_HOST_NO_MAIN */
