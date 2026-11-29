/*
 * Lakeport Desktop (Linux C11) — Native GTK4 + PangoCairo Desktop Host & Headless PNG Renderer
 *
 * Drives the per-instance packages/lakeport-web/host/lakeport_runtime.c over:
 *   - Wire2 + LPST v1 + LPDT v1 (lp2_wire_native.c)
 *   - .lpcss v1 Cascade & Value Evaluator (lpcss_native.c)
 *   - PangoCairo + Flexbox/Grid/Positioned Layout Engine (layout_native.c)
 *   - LakeportEffects (moduleEpoch = 1, EFFECT_RESPONSE_ID = 5: HTTP, disk KV, timers,
 *     clipboard, haptics) + moduleEpoch = 0 commandAck save echo (messageId = 1)
 *
 * Supports two execution modes in the same binary:
 *   1. Interactive GTK4 Desktop Window (default)
 *   2. Headless Cairo PNG Render Mode (--headless-png <out.png>) — NEVER calls gtk_init(),
 *      requiring zero X11/Wayland display server.
 */
#define _POSIX_C_SOURCE 200809L
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE 700
#endif

#include <ctype.h>
#include <errno.h>
#include <float.h>
#include <gtk/gtk.h>
#include <limits.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#include "lakeport.h"
#include "../../lakeport-host/native/dev/runtime_module.h"
#include "lp2_wire_native.h"
#include "lpcss_native.h"
#include "layout_native.h"
#include "../../lakeport-host/native/native_style_engine.h"
#include "text_pango_native.h"
#include "lp_shadow_native.h"
#include "lakeport_plugin.h"
#include "kv_task_path.h"
#include "native_effect_kv.h"
#include "../../lakeport-host/native/json_mini.h"
#include "../../lakeport-host/native/event_value.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#define M_PI_F 3.14159265358979323846f


#include "host/host_state.h"

#include "host/host_cli_headless.inc"

static void queue_effect_req(HostApp *app, const LpEffectReq *req) {
    if (app->terminal) return;
    LpEffectReq copy;
    if (!lp_effect_req_clone(&copy, req)) goto failed;
    if (app->queued_effect_count > app->queued_effect_cap) goto failed;
    if (app->queued_effect_count == app->queued_effect_cap) {
        if (app->queued_effect_cap > SIZE_MAX / 2) goto failed;
        size_t nc = app->queued_effect_cap ? app->queued_effect_cap * 2 : 16;
        if (nc > SIZE_MAX / sizeof(LpEffectReq)) goto failed;
        LpEffectReq *arr = realloc(app->queued_effects, nc * sizeof(LpEffectReq));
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

static void queue_timer(HostApp *app, uint64_t req_id, uint64_t delay_ms) {
    if (app->pending_timer_count > app->pending_timer_cap) goto failed;
    if (app->pending_timer_count == app->pending_timer_cap) {
        if (app->pending_timer_cap > SIZE_MAX / 2) goto failed;
        size_t nc = app->pending_timer_cap ? app->pending_timer_cap * 2 : 16;
        if (nc > SIZE_MAX / sizeof(PendingTimer)) goto failed;
        PendingTimer *arr = realloc(app->pending_timers, nc * sizeof(PendingTimer));
        if (!arr) goto failed;
        app->pending_timers = arr;
        app->pending_timer_cap = nc;
    }
    app->pending_timers[app->pending_timer_count++] = (PendingTimer){ req_id, delay_ms };
    return;
failed:
    app->terminal=true;
    snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer queue admission failed");
}

static bool native_async_check_fault(HostApp *app);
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

static bool host_dispatch_raw(HostApp *app, const uint8_t *req_bytes, size_t req_len, bool is_plumbing) {
    if (native_async_check_fault(app) || app->terminal) return false;

    if (req_len > LP_RAW_MAX_BYTES) return false;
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
                if (lp_rejectx_decode(rbuf, LP_REJECTX_BYTES, &rx, err, sizeof(err))) {
                    if (rx.is_capacity) {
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
                    } else if (rx.kind == 4u || rx.kind == 7u) {
                        lp_rejectx_describe(&rx, lp_request2_is_drain(req_bytes, req_len),
                                            app->terminal_msg, sizeof(app->terminal_msg));
                        fprintf(stderr, "[lakeport-linux] %s\n", app->terminal_msg);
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

        uint8_t *pub_copy = malloc(pub_len);
        uint8_t *held_copy = held_len ? malloc(held_len) : NULL;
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
            lp_reply2_free(&reply);free(pub_copy);free(held_copy);
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "Snapshot decode failed: %.200s", err);
            return false;
        }
        bool bound = lp_reply_validate_binding(&reply,held_len?&snap:NULL,
                                               app->epoch,app->next_seq,err,sizeof err);
        lp_snapshot_free(&snap);
        if (!bound) {
            lp_reply2_free(&reply);free(pub_copy);free(held_copy);
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "Packet binding failed: %.200s", err);
            return false;
        }
        free(held_copy);

        /* Decode once, classify the full batch, before changing the accepted mirror/header. */
        LpEffectReq *released=NULL;
        if(reply.presented_count) {
            if(reply.presented_count>SIZE_MAX/sizeof(*released) ||
               !(released=calloc(reply.presented_count,sizeof(*released)))) {
                app->terminal=true;
                snprintf(app->terminal_msg,sizeof app->terminal_msg,"released batch allocation refused");
            }
        }
        if(!app->terminal) for(size_t i=0;i<reply.presented_count;i++) {
            uint64_t rev;
            LpCommandAdmission admission=lp_codec_classify_command(
                reply.presented[i].bytes,reply.presented[i].len,&released[i],&rev);
            /* No durable app-save executor is installed in this host. An echo
             * cannot attest a commit, even when commandAckEnabled is set. */
            if(admission!=LP_COMMAND_EFFECT) {
                app->terminal=true;
                snprintf(app->terminal_msg,sizeof app->terminal_msg,
                    "released command refused: admission=%u (save executor unavailable)",(unsigned)admission);
                break;
            }
        }
        if(app->terminal) {
            if(released)for(size_t i=0;i<reply.presented_count;i++)lp_effect_req_free(&released[i]);
            free(released);lp_reply2_free(&reply);free(pub_copy);return false;
        }

        /* Validate platform capability and install a complete mirror transaction
         * before publishing any header or running a released command. */
        if (!lp_reply_require_c_strings(&reply,err,sizeof err) ||
            !lp_mirror_install_reply(&app->mirror,&reply,
                reply.header.outcome==LP_OUTCOME_REMOUNTING,err,sizeof err)) {
            if(released)for(size_t i=0;i<reply.presented_count;i++)lp_effect_req_free(&released[i]);
            free(released);lp_reply2_free(&reply);free(pub_copy);
            app->terminal=true;
            snprintf(app->terminal_msg,sizeof app->terminal_msg,"Host install failed: %.200s",err);
            return false;
        }
        app->epoch = reply.header.epoch;
        app->generation = reply.header.generation;
        app->delivery_commit = reply.header.host_delivery_commit;
        app->next_seq = reply.header.next_transport_seq;
        app->phase = reply.header.phase;
        app->readiness = reply.header.readiness;

        if(!app->terminal) for(size_t i=0;i<reply.presented_count;i++) {
            queue_effect_req(app,&released[i]);
            if(app->terminal)break;
        }
        if(released) {
            for(size_t i=0;i<reply.presented_count;i++)lp_effect_req_free(&released[i]);
            free(released);
        }

        bool retired = (reply.header.outcome == LP_OUTCOME_RETIRED || reply.header.phase == LP_PHASE_RETIRED);
        lp_reply2_free(&reply);
        free(pub_copy);

        if (retired) {
            app->terminal = true;
            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "session retired");
            return true;
        }

        if (!is_plumbing) {
            host_send_plumbing_if_needed(app);
        }
        return true;
    }
    return false;
}

static bool host_send_initialize(HostApp *app) {
    LpByteBuf b;
    lp_buf_init(&b);
    bool ok = lp_req2_encode_initialize(app->epoch, app->next_seq, &b) &&
              host_dispatch_raw(app, b.data, b.len, false);
    lp_buf_free(&b);
    return ok;
}

static LpNativeFrame *host_frame(HostApp *app) { return app->read_frame ? app->read_frame : app->frame; }
static const LpStyledDocument *host_doc(HostApp *app) { return lp_native_frame_document(host_frame(app)); }
static const LpViewMirror *host_mirror(HostApp *app) { return lp_native_frame_mirror(host_frame(app)); }
typedef struct { HostApp *app; LpNativeFrame *held, *previous; } HostRead;
static HostRead host_read_begin(HostApp *app) {
    HostRead r={app,host_frame(app),app->read_frame};
    if(r.held && lp_native_frame_retain(r.held)) app->read_frame=r.held;
    else { r.held=NULL; app->terminal=true; snprintf(app->terminal_msg,sizeof(app->terminal_msg),"frame reader unavailable"); }
    return r;
}
static void host_read_end(HostRead *r) { r->app->read_frame=r->previous; lp_native_frame_release(r->held); }
#define HOST_READ(app) HostRead host_reader __attribute__((cleanup(host_read_end)))=host_read_begin(app)
static uint32_t host_frame_generation(HostApp *app) { return lp_native_frame_generation(host_frame(app)); }
static bool host_capture_current(HostApp *app) {
    if(!app->read_frame)return true;
    LpEpoch epoch;return lp_native_frame_epoch(app->read_frame,&epoch) && lp_epoch_eq(epoch,app->epoch) && host_frame_generation(app)==app->generation;
}
static bool host_set_scroll(HostApp *app,int64_t id,float x,float y) {
    for(size_t i=0;i<app->input_scroll_count;i++) if(app->input_scrolls[i].node_id==id) {
        app->input_scrolls[i].scroll_x=x; app->input_scrolls[i].scroll_y=y; return true;
    }
    if(app->input_scroll_count>=SIZE_MAX/sizeof(*app->input_scrolls)) {
        app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"scroll snapshot size overflow");return false;
    }
    LpScrollState *v=realloc(app->input_scrolls,(app->input_scroll_count+1)*sizeof(*v));
    if(!v){app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"scroll snapshot allocation failed");return false;}
    app->input_scrolls=v;v[app->input_scroll_count++]=(LpScrollState){id,x,y};return true;
}
static bool host_send_element_event(HostApp *app,uint32_t id,uint32_t generation,const LpElementEvent *event) {
    LpEpoch captured=app->epoch;
    if(app->read_frame && !lp_native_frame_epoch(app->read_frame,&captured))return false;
    if(app->terminal || generation!=app->generation || !lp_epoch_eq(captured,app->epoch))return false;
    LpMirrorNode *node=lp_mirror_get(app->read_frame?host_mirror(app):&app->mirror,id);
    const char *kind=lp_element_event_name(event->kind);
    if(!node||!node->enabled||!node->element||!kind||!lp_element_props_subscribed(node->element,event->kind))return false;
    LpByteBuf b={0};
    bool ok=lp_req2_encode_element_capture(captured,app->next_seq,generation,id,event,&b);
#ifdef LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK
    if(ok)ok=LAKEPORT_TEST_ELEMENT_CAPTURE_HOOK(app,id,generation,event,b.data,b.len);
#else
    if(ok)ok=host_dispatch_raw(app,b.data,b.len,false);
#endif
    lp_buf_free(&b);return ok;
}

static bool host_send_press(HostApp *app, uint32_t serial) {
    if(!host_capture_current(app))return false;
    LpElementEvent event={.kind=LP_EVENT_CLICK};
    return host_send_element_event(app,serial,app->generation,&event);
}

static bool host_send_input(HostApp *app, uint32_t serial, const char *text) {
    if (app->terminal) return false;
    if(!host_capture_current(app))return false;
    LpByteBuf b;
    lp_buf_init(&b);
    const char *s = text ? text : "";
    size_t text_len=strlen(s);
    LpMirrorNode *node = lp_mirror_get(app->read_frame?host_mirror(app):&app->mirror, serial);
    if (!node || !node->enabled) return false;
    if (node->kind != LP_NODE_INPUT) return false;
    bool ok = lp_req2_encode_capture(app->epoch, app->next_seq, app->generation,
                                     serial, LP_CAPTURE_INPUT, 0u, 0u, s, text_len, &b);
    if (ok) {
        /* A native input edit, like a browser DOM edit, precedes its capture.
         * The app may omit SetValue when it accepts the supplied value. Update
         * before dispatch so an explicit correction/removal in the reply wins.
         * Do not touch node afterward: dispatch can replace the mirror. */
        char err[256];
        ok = lp_mirror_observe_input(&app->mirror, serial, app->generation,
                                     (const uint8_t *)s, text_len, err, sizeof err);
        if (!ok) fprintf(stderr, "[lakeport-linux] input observation refused: %s\n", err);
        else {
#ifdef LAKEPORT_TEST_INPUT_CAPTURE_HOOK
            ok=LAKEPORT_TEST_INPUT_CAPTURE_HOOK(app,serial,b.data,b.len);
#else
            ok = host_dispatch_raw(app, b.data, b.len, false);
#endif
        }
    }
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
static bool host_send_effect_resp(HostApp *app, uint64_t kind_tag, uint64_t req_id,
                                       uint64_t status_or_found, const char *payload, size_t payload_len) {
#ifdef LAKEPORT_TEST_EFFECT_RESP_HOOK
    return LAKEPORT_TEST_EFFECT_RESP_HOOK(app, kind_tag, req_id, status_or_found, payload, payload_len);
#else
    LpByteBuf p;
    lp_buf_init(&p);
    if (!lp_codec_encode_effect_resp(kind_tag, req_id, status_or_found, payload, payload_len, &p)) {
        lp_buf_free(&p);
        return false;
    }
    bool ok = host_send_named(app, LP_NAMED_EFFECT_RESP, p.data, p.len);
    lp_buf_free(&p);
    return ok;
#endif
}

#include "native_ws.h"


#include "host/host_async_effects.inc"

/* ==============================================================================================
 * 3. Crisp Cairo Vector + Pango Subpixel Renderer
 * ============================================================================================== */

static inline void cairo_set_argb(cairo_t *cr, LpColor c, float alpha_mul) {
    double a = ((double)((c >> 24) & 0xFFu) / 255.0) * (double)alpha_mul;
    double r = (double)((c >> 16) & 0xFFu) / 255.0;
    double g = (double)((c >> 8) & 0xFFu) / 255.0;
    double b = (double)(c & 0xFFu) / 255.0;
    cairo_set_source_rgba(cr, r, g, b, a);
}

static void resolve_corner_radii(const LpComputedStyle *cs, float w, float h, float r[4]) {
    float min_dim = fminf(w, h);
    for (int i = 0; i < 4; i++) {
        LpCssLength l = cs->radii[i];
        float v = (l.kind == LP_LEN_VALUE || l.kind == LP_LEN_CLAMP)
            ? lp_len_resolve_or(l, min_dim, 0.0f)
            : 0.0f;
        r[i] = fmaxf(0.0f, v);
    }
    /* W3C CSS Backgrounds 3 §5.5 proportional corner clamping */
    float scale = 1.0f;
    if (r[0] + r[1] > w && r[0] + r[1] > 0.0f) scale = fminf(scale, w / (r[0] + r[1]));
    if (r[3] + r[2] > w && r[3] + r[2] > 0.0f) scale = fminf(scale, w / (r[3] + r[2]));
    if (r[0] + r[3] > h && r[0] + r[3] > 0.0f) scale = fminf(scale, h / (r[0] + r[3]));
    if (r[1] + r[2] > h && r[1] + r[2] > 0.0f) scale = fminf(scale, h / (r[1] + r[2]));
    if (scale < 1.0f) {
        for (int i = 0; i < 4; i++) r[i] *= scale;
    }
}

static void append_rounded_rect_path(cairo_t *cr, double x, double y, double w, double h, const float r_in[4]) {
    if (w <= 0.0 || h <= 0.0) return;
    double tl = r_in[0], tr = r_in[1], br = r_in[2], bl = r_in[3];
    double s = 1.0;
    if (tl + tr > w && tl + tr > 0) s = fmin(s, w / (tl + tr));
    if (bl + br > w && bl + br > 0) s = fmin(s, w / (bl + br));
    if (tl + bl > h && tl + bl > 0) s = fmin(s, h / (tl + bl));
    if (tr + br > h && tr + br > 0) s = fmin(s, h / (tr + br));
    tl *= s; tr *= s; br *= s; bl *= s;

    cairo_new_sub_path(cr);
    cairo_move_to(cr, x + tl, y);
    cairo_line_to(cr, x + w - tr, y);
    if (tr > 0.0) cairo_arc(cr, x + w - tr, y + tr, tr, -M_PI * 0.5, 0.0);
    cairo_line_to(cr, x + w, y + h - br);
    if (br > 0.0) cairo_arc(cr, x + w - br, y + h - br, br, 0.0, M_PI * 0.5);
    cairo_line_to(cr, x + bl, y + h);
    if (bl > 0.0) cairo_arc(cr, x + bl, y + h - bl, bl, M_PI * 0.5, M_PI);
    cairo_line_to(cr, x, y + tl);
    if (tl > 0.0) cairo_arc(cr, x + tl, y + tl, tl, M_PI, M_PI * 1.5);
    cairo_close_path(cr);
}

static void paint_one_shadow(cairo_t *cr, const LpComputedStyle *cs, const LpCssShadow *sh,
                             float w, float h, const float radii[4]) {
    LpShadowRequest q = {0};
    q.width=w; q.height=h; q.dx=sh->offset_x; q.dy=sh->offset_y;
    q.blur=sh->blur; q.spread=sh->spread; q.inset=sh->inset ? 1 : 0;
    q.border[0]=cs->border_top; q.border[1]=cs->border_right;
    q.border[2]=cs->border_bottom; q.border[3]=cs->border_left;
    for(int c=0;c<4;c++) q.rx[c]=q.ry[c]=radii[c];
    cairo_matrix_t matrix; cairo_get_matrix(cr,&matrix);
    double dsx=1,dsy=1; cairo_surface_get_device_scale(cairo_get_target(cr),&dsx,&dsy);
    q.scale=fmax(hypot(matrix.xx*dsx,matrix.yx*dsy),hypot(matrix.xy*dsx,matrix.yy*dsy));
    q.phase_x=matrix.x0*dsx-floor(matrix.x0*dsx);
    q.phase_y=matrix.y0*dsy-floor(matrix.y0*dsy);
    LpShadowMask mask; LpShadowStatus status=lp_shadow_mask_build(&q,&mask);
    if(status==LP_SHADOW_EMPTY)return;
    if(status!=LP_SHADOW_OK){fprintf(stderr,"Lakeport.shadow.mask: status=%d\n",(int)status);return;}
    int stride=cairo_format_stride_for_width(CAIRO_FORMAT_A8,(int)mask.width);
    cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_A8,(int)mask.width,(int)mask.height);
    if(cairo_surface_status(surface)!=CAIRO_STATUS_SUCCESS){
        fprintf(stderr,"Lakeport.shadow.cairo: %s\n",cairo_status_to_string(cairo_surface_status(surface)));
        cairo_surface_destroy(surface);lp_shadow_mask_free(&mask);return;
    }
    uint8_t *data=cairo_image_surface_get_data(surface);
    for(uint32_t y=0;y<mask.height;y++)memcpy(data+(size_t)y*(size_t)stride,mask.alpha+(size_t)y*mask.stride,mask.width);
    cairo_surface_mark_dirty(surface);
    cairo_save(cr);cairo_translate(cr,mask.x,mask.y);cairo_scale(cr,1/mask.scale,1/mask.scale);
    cairo_set_argb(cr,sh->color,1);cairo_mask_surface(cr,surface,0,0);cairo_restore(cr);
    cairo_surface_destroy(surface);lp_shadow_mask_free(&mask);
}
static void paint_outer_shadows(cairo_t *cr, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    for(int i=(int)cs->shadow_count-1;i>=0;i--)if(!cs->shadows[i].inset&&(cs->shadows[i].color>>24))
        paint_one_shadow(cr,cs,&cs->shadows[i],w,h,radii);
}
static void paint_inset_shadows(cairo_t *cr, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    for(int i=(int)cs->shadow_count-1;i>=0;i--)if(cs->shadows[i].inset&&(cs->shadows[i].color>>24))
        paint_one_shadow(cr,cs,&cs->shadows[i],w,h,radii);
}

/* Shared C precision raster is authoritative for every parsed gradient. The
 * backend uploads pixels; it never reinterpolates packed endpoint colours. */
#include "canvas_cairo_native.h"

static void paint_background(cairo_t *cr, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    bool has_bg = ((cs->background_color >> 24) & 0xFFu) > 0;
    if (!has_bg && !cs->has_gradient) return;
    cairo_save(cr);
    cairo_new_path(cr);
    append_rounded_rect_path(cr, 0, 0, w, h, radii);
    cairo_clip(cr);
    if (has_bg) {
        cairo_set_argb(cr, cs->background_color, 1.0f);
        cairo_paint(cr);
    }
    if (cs->has_gradient) {
        LpPreparedGradient *prepared = NULL;
        LpGradientRaster raster = {0};
        LpValueStatus status = cs->precise_gradient
            ? lp_gradient_prepare(cs->precise_gradient, w, h, &prepared)
            : LP_VALUE_INVALID;
        if (status == LP_VALUE_OK) {
            cairo_matrix_t matrix;
            cairo_get_matrix(cr, &matrix);
            double dsx=1, dsy=1;
            cairo_surface_get_device_scale(cairo_get_target(cr), &dsx, &dsy);
            double scale=fmax(hypot(matrix.xx*dsx,matrix.yx*dsy),
                              hypot(matrix.xy*dsx,matrix.yy*dsy));
            double phase_x=matrix.x0*dsx-floor(matrix.x0*dsx);
            double phase_y=matrix.y0*dsy-floor(matrix.y0*dsy);
            status=lp_gradient_raster(prepared, scale, phase_x, phase_y, &raster);
        }
        if (status == LP_VALUE_OK) {
            cairo_surface_t *surface=cairo_image_surface_create_for_data(
                (unsigned char *)raster.pixels, CAIRO_FORMAT_ARGB32,
                (int)raster.width, (int)raster.height, (int)raster.stride);
            if (cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS) {
                cairo_save(cr);
                cairo_translate(cr, raster.x, raster.y);
                cairo_scale(cr, 1/raster.scale, 1/raster.scale);
                cairo_set_source_surface(cr, surface, 0, 0);
                /* Device-aligned texels carry already sampled hard edges. */
                cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
                cairo_paint(cr);
                cairo_restore(cr);
            } else {
                fprintf(stderr, "Lakeport.gradient.cairo: %s\n",
                        cairo_status_to_string(cairo_surface_status(surface)));
            }
            cairo_surface_destroy(surface);
        } else {
            fprintf(stderr, "Lakeport.gradient: status=%d\n", (int)status);
        }
        lp_gradient_raster_free(&raster);
        lp_gradient_prepared_free(prepared);
    }
    cairo_restore(cr);
}

static void apply_border_dash(cairo_t *cr, LpBorderStyle st, double bw) {
    if (st == LP_BORDER_DASHED) {
        double dashes[2] = { fmax(3.0, bw * 3.0), fmax(2.0, bw * 2.0) };
        cairo_set_dash(cr, dashes, 2, 0.0);
    } else if (st == LP_BORDER_DOTTED) {
        double dashes[2] = { fmax(1.0, bw), fmax(1.5, bw * 1.5) };
        cairo_set_dash(cr, dashes, 2, 0.0);
    } else {
        cairo_set_dash(cr, NULL, 0, 0.0);
    }
}

/* The padding edge of a nonuniform border has elliptical corner radii even
 * when the outer border edge has circular corners. */
static void append_border_inner_path(cairo_t *cr, double x, double y, double w, double h,
                                     const float outer[4], float bt, float br, float bb, float bl) {
    double rx[4], ry[4];
    for (int i=0;i<4;i++) {
        rx[i]=fmax(0,outer[i]-(i==1||i==2?br:bl));
        ry[i]=fmax(0,outer[i]-(i>=2?bb:bt));
        if (rx[i]==0 || ry[i]==0) rx[i]=ry[i]=0;
    }
    double f=1;
    if(rx[0]+rx[1]>w)f=fmin(f,w/(rx[0]+rx[1]));
    if(rx[3]+rx[2]>w)f=fmin(f,w/(rx[3]+rx[2]));
    if(ry[0]+ry[3]>h)f=fmin(f,h/(ry[0]+ry[3]));
    if(ry[1]+ry[2]>h)f=fmin(f,h/(ry[1]+ry[2]));
    for(int i=0;i<4;i++){rx[i]*=f;ry[i]*=f;}
    cairo_new_sub_path(cr);cairo_move_to(cr,x+rx[0],y);
    const double ends[4][2]={{x+w,y},{x+w,y+h},{x,y+h},{x,y}};
    const int corners[4]={1,2,3,0};
    for(int edge=0;edge<4;edge++) {
        int i=corners[edge];double cx=ends[edge][0]+(edge<2?-rx[i]:rx[i]);
        double cy=ends[edge][1]+(edge==0||edge==3?ry[i]:-ry[i]);
        double start=-M_PI*.5+edge*M_PI*.5;
        cairo_line_to(cr,cx+rx[i]*cos(start),cy+ry[i]*sin(start));
        if(rx[i]>0 && ry[i]>0) {
            cairo_save(cr);cairo_translate(cr,cx,cy);cairo_scale(cr,rx[i],ry[i]);
            cairo_arc(cr,0,0,1,start,start+M_PI*.5);cairo_restore(cr);
        } else cairo_line_to(cr,ends[edge][0],ends[edge][1]);
    }
    cairo_close_path(cr);
}

static void paint_borders(cairo_t *cr, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    float bt = (cs->border_top_style != LP_BORDER_NONE && cs->border_top_style != LP_BORDER_HIDDEN) ? cs->border_top : 0.0f;
    float br = (cs->border_right_style != LP_BORDER_NONE && cs->border_right_style != LP_BORDER_HIDDEN) ? cs->border_right : 0.0f;
    float bb = (cs->border_bottom_style != LP_BORDER_NONE && cs->border_bottom_style != LP_BORDER_HIDDEN) ? cs->border_bottom : 0.0f;
    float bl = (cs->border_left_style != LP_BORDER_NONE && cs->border_left_style != LP_BORDER_HIDDEN) ? cs->border_left : 0.0f;
    if (bt <= 0.0f && br <= 0.0f && bb <= 0.0f && bl <= 0.0f) return;

    LpColor solid = bt>0 ? cs->border_top_color : br>0 ? cs->border_right_color : bb>0 ? cs->border_bottom_color : cs->border_left_color;
    bool single_solid = (bt<=0 || (cs->border_top_style==LP_BORDER_SOLID && cs->border_top_color==solid)) &&
        (br<=0 || (cs->border_right_style==LP_BORDER_SOLID && cs->border_right_color==solid)) &&
        (bb<=0 || (cs->border_bottom_style==LP_BORDER_SOLID && cs->border_bottom_color==solid)) &&
        (bl<=0 || (cs->border_left_style==LP_BORDER_SOLID && cs->border_left_color==solid));
    if(single_solid) {
        if(!(solid>>24))return;
        /* One fill prevents antialiased seams and repeated alpha at side joins. */
        float r[4];float f=1;
        if(radii[0]+radii[1]>w)f=fminf(f,w/(radii[0]+radii[1]));
        if(radii[3]+radii[2]>w)f=fminf(f,w/(radii[3]+radii[2]));
        if(radii[0]+radii[3]>h)f=fminf(f,h/(radii[0]+radii[3]));
        if(radii[1]+radii[2]>h)f=fminf(f,h/(radii[1]+radii[2]));
        for(int i=0;i<4;i++)r[i]=radii[i]*f;
        cairo_save(cr);cairo_set_fill_rule(cr,CAIRO_FILL_RULE_EVEN_ODD);cairo_new_path(cr);
        append_rounded_rect_path(cr,0,0,w,h,r);
        if(w>bl+br && h>bt+bb)append_border_inner_path(cr,bl,bt,w-bl-br,h-bt-bb,r,bt,br,bb,bl);
        cairo_set_argb(cr,solid,1);cairo_fill(cr);cairo_restore(cr);return;
    }

    bool uniform = (fabsf(bt - br) < 0.05f && fabsf(bt - bb) < 0.05f && fabsf(bt - bl) < 0.05f &&
                    cs->border_top_color == cs->border_right_color &&
                    cs->border_top_color == cs->border_bottom_color &&
                    cs->border_top_color == cs->border_left_color &&
                    cs->border_top_style == cs->border_right_style &&
                    cs->border_top_style == cs->border_bottom_style &&
                    cs->border_top_style == cs->border_left_style);

    if (uniform && bt > 0.0f) {
        if (((cs->border_top_color >> 24) & 0xFFu) == 0) return;
        if (cs->border_top_style == LP_BORDER_DOUBLE && bt >= 3.0f) {
            float bar = fmaxf(1.0f, floorf(bt / 3.0f));
            float r[4]; float f = 1.0f;
            if (radii[0] + radii[1] > w) f = fminf(f, w / (radii[0] + radii[1]));
            if (radii[3] + radii[2] > w) f = fminf(f, w / (radii[3] + radii[2]));
            if (radii[0] + radii[3] > h) f = fminf(f, h / (radii[0] + radii[3]));
            if (radii[1] + radii[2] > h) f = fminf(f, h / (radii[1] + radii[2]));
            for (int i = 0; i < 4; i++) r[i] = radii[i] * f;
            cairo_save(cr);
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD);
            cairo_set_argb(cr, cs->border_top_color, 1.0f);
            /* Outer bar [0, bar] */
            cairo_new_path(cr);
            append_rounded_rect_path(cr, 0, 0, w, h, r);
            if (w > 2.0f * bar && h > 2.0f * bar)
                append_border_inner_path(cr, bar, bar, w - 2.0f * bar, h - 2.0f * bar, r, bar, bar, bar, bar);
            cairo_fill(cr);
            /* Inner bar [bt - bar, bt] */
            float ins = bt - bar;
            if (w > 2.0f * ins && h > 2.0f * ins) {
                cairo_new_path(cr);
                append_border_inner_path(cr, ins, ins, w - 2.0f * ins, h - 2.0f * ins, r, ins, ins, ins, ins);
                if (w > 2.0f * bt && h > 2.0f * bt)
                    append_border_inner_path(cr, bt, bt, w - 2.0f * bt, h - 2.0f * bt, r, bt, bt, bt, bt);
                cairo_fill(cr);
            }
            cairo_restore(cr);
            return;
        }
        cairo_save(cr);
        float half = bt * 0.5f;
        float mr[4] = {
            fmaxf(0.0f, radii[0] - half), fmaxf(0.0f, radii[1] - half),
            fmaxf(0.0f, radii[2] - half), fmaxf(0.0f, radii[3] - half)
        };
        cairo_new_path(cr);
        append_rounded_rect_path(cr, half, half, fmaxf(0.0f, w - bt), fmaxf(0.0f, h - bt), mr);
        cairo_set_argb(cr, cs->border_top_color, 1.0f);
        cairo_set_line_width(cr, bt);
        apply_border_dash(cr, cs->border_top_style, bt);
        cairo_stroke(cr);
        cairo_restore(cr);
        return;
    }

    /* Non-uniform per-side borders (e.g. Kanban card accent border-left or header border-bottom) */
    cairo_save(cr);
    cairo_new_path(cr);
    append_rounded_rect_path(cr, 0, 0, w, h, radii);
    cairo_clip(cr);

    if (bt > 0.0f && ((cs->border_top_color >> 24) & 0xFFu) > 0) {
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, 0, 0);
        cairo_line_to(cr, w, 0);
        cairo_line_to(cr, w - br, bt);
        cairo_line_to(cr, bl, bt);
        cairo_close_path(cr);
        cairo_set_argb(cr, cs->border_top_color, 1.0f);
        if (cs->border_top_style == LP_BORDER_DASHED || cs->border_top_style == LP_BORDER_DOTTED) {
            cairo_clip(cr);
            cairo_new_path(cr);
            cairo_move_to(cr, 0, bt * 0.5);
            cairo_line_to(cr, w, bt * 0.5);
            cairo_set_line_width(cr, bt);
            apply_border_dash(cr, cs->border_top_style, bt);
            cairo_stroke(cr);
        } else {
            cairo_fill(cr);
        }
        cairo_restore(cr);
    }
    if (bb > 0.0f && ((cs->border_bottom_color >> 24) & 0xFFu) > 0) {
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, bl, h - bb);
        cairo_line_to(cr, w - br, h - bb);
        cairo_line_to(cr, w, h);
        cairo_line_to(cr, 0, h);
        cairo_close_path(cr);
        cairo_set_argb(cr, cs->border_bottom_color, 1.0f);
        if (cs->border_bottom_style == LP_BORDER_DASHED || cs->border_bottom_style == LP_BORDER_DOTTED) {
            cairo_clip(cr);
            cairo_new_path(cr);
            cairo_move_to(cr, 0, h - bb * 0.5);
            cairo_line_to(cr, w, h - bb * 0.5);
            cairo_set_line_width(cr, bb);
            apply_border_dash(cr, cs->border_bottom_style, bb);
            cairo_stroke(cr);
        } else {
            cairo_fill(cr);
        }
        cairo_restore(cr);
    }
    if (bl > 0.0f && ((cs->border_left_color >> 24) & 0xFFu) > 0) {
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, 0, 0);
        cairo_line_to(cr, bl, bt);
        cairo_line_to(cr, bl, h - bb);
        cairo_line_to(cr, 0, h);
        cairo_close_path(cr);
        cairo_set_argb(cr, cs->border_left_color, 1.0f);
        if (cs->border_left_style == LP_BORDER_DASHED || cs->border_left_style == LP_BORDER_DOTTED) {
            cairo_clip(cr);
            cairo_new_path(cr);
            cairo_move_to(cr, bl * 0.5, 0);
            cairo_line_to(cr, bl * 0.5, h);
            cairo_set_line_width(cr, bl);
            apply_border_dash(cr, cs->border_left_style, bl);
            cairo_stroke(cr);
        } else {
            cairo_fill(cr);
        }
        cairo_restore(cr);
    }
    if (br > 0.0f && ((cs->border_right_color >> 24) & 0xFFu) > 0) {
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, w - br, bt);
        cairo_line_to(cr, w, 0);
        cairo_line_to(cr, w, h);
        cairo_line_to(cr, w - br, h - bb);
        cairo_close_path(cr);
        cairo_set_argb(cr, cs->border_right_color, 1.0f);
        if (cs->border_right_style == LP_BORDER_DASHED || cs->border_right_style == LP_BORDER_DOTTED) {
            cairo_clip(cr);
            cairo_new_path(cr);
            cairo_move_to(cr, w - br * 0.5, 0);
            cairo_line_to(cr, w - br * 0.5, h);
            cairo_set_line_width(cr, br);
            apply_border_dash(cr, cs->border_right_style, br);
            cairo_stroke(cr);
        } else {
            cairo_fill(cr);
        }
        cairo_restore(cr);
    }

    cairo_restore(cr);
}

static void outline_norm_radii(const float in[4], float w, float h, float out[4]) {
    for (int i = 0; i < 4; i++) out[i] = fmaxf(0.0f, in[i]);
    float f = 1.0f;
    if (out[0] + out[1] > w && out[0] + out[1] > 0.0f) f = fminf(f, w / (out[0] + out[1]));
    if (out[3] + out[2] > w && out[3] + out[2] > 0.0f) f = fminf(f, w / (out[3] + out[2]));
    if (out[0] + out[3] > h && out[0] + out[3] > 0.0f) f = fminf(f, h / (out[0] + out[3]));
    if (out[1] + out[2] > h && out[1] + out[2] > 0.0f) f = fminf(f, h / (out[1] + out[2]));
    for (int i = 0; i < 4; i++) out[i] *= f;
}

static void outline_expand_radii(const float base[4], float expand, float rw, float rh, float out[4]) {
    for (int i = 0; i < 4; i++) out[i] = (base[i] > 0.0f) ? fmaxf(0.0f, base[i] + expand) : 0.0f;
    outline_norm_radii(out, rw, rh, out);
}

static LpColor outline_shade_color(LpColor c, bool dark) {
    uint32_t a = (c >> 24) & 0xFFu;
    uint32_t r = (c >> 16) & 0xFFu;
    uint32_t g = (c >> 8) & 0xFFu;
    uint32_t b = c & 0xFFu;
    if (dark) {
        r = (r * 2u) / 3u; g = (g * 2u) / 3u; b = (b * 2u) / 3u;
    } else {
        r = r + ((255u - r) / 3u); g = g + ((255u - g) / 3u); b = b + ((255u - b) / 3u);
    }
    return (a << 24) | (r << 16) | (g << 8) | b;
}

static void paint_column_rules(cairo_t *cr, const LpLayoutNode *n, const LpComputedStyle *cs) {
    if (!n || !n->col_rules || n->col_rule_count == 0) return;
    LpBorderStyle st = cs->column_rule_style;
    if (st == LP_BORDER_NONE || st == LP_BORDER_HIDDEN) return;
    LpColor col = cs->column_rule_color;
    if (((col >> 24) & 0xFFu) == 0u) return;
    cairo_save(cr);
    if (n->scroll_offset_x != 0.0f || n->scroll_offset_y != 0.0f) {
        cairo_translate(cr, -(double)n->scroll_offset_x, -(double)n->scroll_offset_y);
    }
    for (size_t i = 0; i < n->col_rule_count; i++) {
        const LpColumnRuleRect *r = &n->col_rules[i];
        if (r->w <= 0.0f || r->h <= 0.0f) continue;
        double rx = (double)r->x, ry = (double)r->y, rw = (double)r->w, rh = (double)r->h;
        switch (st) {
        case LP_BORDER_SOLID:
            cairo_set_argb(cr, col, 1.0);
            cairo_rectangle(cr, rx, ry, rw, rh);
            cairo_fill(cr);
            break;
        case LP_BORDER_DASHED:
        case LP_BORDER_DOTTED:
            cairo_save(cr);
            cairo_set_argb(cr, col, 1.0);
            cairo_set_line_width(cr, rw);
            cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
            apply_border_dash(cr, st, rw);
            cairo_move_to(cr, rx + rw * 0.5, ry);
            cairo_line_to(cr, rx + rw * 0.5, ry + rh);
            cairo_stroke(cr);
            cairo_restore(cr);
            break;
        case LP_BORDER_DOUBLE:
            cairo_set_argb(cr, col, 1.0);
            if (rw < 3.0) {
                cairo_rectangle(cr, rx, ry, rw, rh);
                cairo_fill(cr);
            } else {
                double bar = floor(rw / 3.0);
                if (bar < 1.0) bar = 1.0;
                cairo_rectangle(cr, rx, ry, bar, rh);
                cairo_rectangle(cr, rx + rw - bar, ry, bar, rh);
                cairo_fill(cr);
            }
            break;
        case LP_BORDER_GROOVE:
        case LP_BORDER_RIDGE: {
            LpColor left_c = outline_shade_color(col, st == LP_BORDER_GROOVE);
            LpColor right_c = outline_shade_color(col, st != LP_BORDER_GROOVE);
            double half = rw * 0.5;
            cairo_set_argb(cr, left_c, 1.0);
            cairo_rectangle(cr, rx, ry, half, rh);
            cairo_fill(cr);
            cairo_set_argb(cr, right_c, 1.0);
            cairo_rectangle(cr, rx + half, ry, rw - half, rh);
            cairo_fill(cr);
            break;
        }
        case LP_BORDER_INSET:
        case LP_BORDER_OUTSET:
            cairo_set_argb(cr, outline_shade_color(col, st == LP_BORDER_INSET), 1.0);
            cairo_rectangle(cr, rx, ry, rw, rh);
            cairo_fill(cr);
            break;
        default:
            break;
        }
    }
    cairo_restore(cr);
}

static void fill_outline_ring(cairo_t *cr, float w, float h, const float base_r[4],
                              float outer_exp, float inner_exp, LpColor color) {
    float ow = w + 2.0f * outer_exp;
    float oh = h + 2.0f * outer_exp;
    if (ow <= 0.0f || oh <= 0.0f) return;
    float orad[4];
    outline_expand_radii(base_r, outer_exp, ow, oh, orad);
    cairo_save(cr);
    cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD);
    cairo_new_path(cr);
    append_rounded_rect_path(cr, -outer_exp, -outer_exp, ow, oh, orad);
    float iw = w + 2.0f * inner_exp;
    float ih = h + 2.0f * inner_exp;
    if (iw > 0.0f && ih > 0.0f) {
        float irad[4];
        outline_expand_radii(base_r, inner_exp, iw, ih, irad);
        cairo_new_sub_path(cr);
        append_rounded_rect_path(cr, -inner_exp, -inner_exp, iw, ih, irad);
    }
    cairo_set_argb(cr, color, 1.0f);
    cairo_fill(cr);
    cairo_restore(cr);
}

static void paint_scrollbars(cairo_t *cr, const LpLayoutNode *n, float w, float box_h, const float radii[4]) {
    if (!cr || !n || n->parent == NULL) return;
    LpScrollbarGeom sb;
    if (!lp_layout_scrollbar_geometry(n, &sb)) return;
    const LpComputedStyle *cs = &n->style;
    float ix = cs->border_left, iy = cs->border_top;
    float iw = fmaxf(0.0f, w - cs->border_left - cs->border_right);
    float ih = fmaxf(0.0f, box_h - cs->border_top - cs->border_bottom);
    if (iw <= 0.0f || ih <= 0.0f) return;
    float ir[4] = {
        fmaxf(0.0f, radii[0] - cs->border_left),
        fmaxf(0.0f, radii[1] - cs->border_right),
        fmaxf(0.0f, radii[2] - cs->border_right),
        fmaxf(0.0f, radii[3] - cs->border_left)
    };
    cairo_save(cr);
    cairo_new_path(cr);
    append_rounded_rect_path(cr, ix, iy, iw, ih, ir);
    cairo_clip(cr);

    bool track_vis = ((sb.track_color >> 24) & 0xFFu) != 0;
    bool thumb_vis = ((sb.thumb_color >> 24) & 0xFFu) != 0;

    if (sb.has_v) {
        if (track_vis && sb.v_track.w > 0.0f && sb.v_track.h > 0.0f) {
            cairo_set_argb(cr, sb.track_color, 1.0f);
            cairo_rectangle(cr, sb.v_track.x, sb.v_track.y, sb.v_track.w, sb.v_track.h);
            cairo_fill(cr);
        }
        if (thumb_vis && sb.v_thumb.w > 0.0f && sb.v_thumb.h > 0.0f) {
            float tr[4] = { sb.v_thumb_radius, sb.v_thumb_radius, sb.v_thumb_radius, sb.v_thumb_radius };
            cairo_new_path(cr);
            append_rounded_rect_path(cr, sb.v_thumb.x, sb.v_thumb.y, sb.v_thumb.w, sb.v_thumb.h, tr);
            cairo_set_argb(cr, sb.thumb_color, 1.0f);
            cairo_fill(cr);
        }
    }
    if (sb.has_h) {
        if (track_vis && sb.h_track.w > 0.0f && sb.h_track.h > 0.0f) {
            cairo_set_argb(cr, sb.track_color, 1.0f);
            cairo_rectangle(cr, sb.h_track.x, sb.h_track.y, sb.h_track.w, sb.h_track.h);
            cairo_fill(cr);
        }
        if (thumb_vis && sb.h_thumb.w > 0.0f && sb.h_thumb.h > 0.0f) {
            float tr[4] = { sb.h_thumb_radius, sb.h_thumb_radius, sb.h_thumb_radius, sb.h_thumb_radius };
            cairo_new_path(cr);
            append_rounded_rect_path(cr, sb.h_thumb.x, sb.h_thumb.y, sb.h_thumb.w, sb.h_thumb.h, tr);
            cairo_set_argb(cr, sb.thumb_color, 1.0f);
            cairo_fill(cr);
        }
    }
    if (sb.has_corner && track_vis && sb.corner.w > 0.0f && sb.corner.h > 0.0f) {
        cairo_set_argb(cr, sb.track_color, 1.0f);
        cairo_rectangle(cr, sb.corner.x, sb.corner.y, sb.corner.w, sb.corner.h);
        cairo_fill(cr);
    }
    cairo_restore(cr);
}

static void paint_outline(cairo_t *cr, const LpComputedStyle *cs, float w, float h, const float radii[4]) {
    if (!cs || cs->outline_style == LP_OUTLINE_NONE || cs->outline_width <= 0.0f) return;
    LpColor col = cs->outline_color;
    if (((col >> 24) & 0xFFu) == 0) return;
    float ow_px = cs->outline_width;
    float in_exp = cs->outline_offset;
    float out_exp = in_exp + ow_px;
    if (w + 2.0f * out_exp <= 0.0f || h + 2.0f * out_exp <= 0.0f) return;

    float base_r[4];
    outline_norm_radii(radii, w, h, base_r);

    switch (cs->outline_style) {
    case LP_OUTLINE_SOLID:
    case LP_OUTLINE_AUTO:
        fill_outline_ring(cr, w, h, base_r, out_exp, in_exp, col);
        break;
    case LP_OUTLINE_DOUBLE:
        if (ow_px < 3.0f) {
            fill_outline_ring(cr, w, h, base_r, out_exp, in_exp, col);
        } else {
            float ring = ow_px / 3.0f;
            fill_outline_ring(cr, w, h, base_r, out_exp, out_exp - ring, col);
            fill_outline_ring(cr, w, h, base_r, in_exp + ring, in_exp, col);
        }
        break;
    case LP_OUTLINE_DASHED:
    case LP_OUTLINE_DOTTED: {
        float mid_exp = in_exp + ow_px * 0.5f;
        float mw = w + 2.0f * mid_exp;
        float mh = h + 2.0f * mid_exp;
        if (mw <= 0.0f || mh <= 0.0f) break;
        float mrad[4];
        outline_expand_radii(base_r, mid_exp, mw, mh, mrad);
        cairo_save(cr);
        cairo_new_path(cr);
        append_rounded_rect_path(cr, -mid_exp, -mid_exp, mw, mh, mrad);
        cairo_set_argb(cr, col, 1.0f);
        cairo_set_line_width(cr, (double)ow_px);
        apply_border_dash(cr, cs->outline_style == LP_OUTLINE_DASHED ? LP_BORDER_DASHED : LP_BORDER_DOTTED, (double)ow_px);
        cairo_stroke(cr);
        cairo_restore(cr);
        break;
    }
    case LP_OUTLINE_GROOVE:
    case LP_OUTLINE_RIDGE:
    case LP_OUTLINE_INSET:
    case LP_OUTLINE_OUTSET: {
        LpColor dark = outline_shade_color(col, true);
        LpColor light = outline_shade_color(col, false);
        bool tl_light = (cs->outline_style == LP_OUTLINE_RIDGE || cs->outline_style == LP_OUTLINE_OUTSET);
        LpColor tl_col = tl_light ? light : dark;
        LpColor br_col = tl_light ? dark : light;
        bool is_double_bevel = (cs->outline_style == LP_OUTLINE_GROOVE || cs->outline_style == LP_OUTLINE_RIDGE);
        float half_exp = in_exp + ow_px * 0.5f;
        float ow = w + 2.0f * out_exp, oh = h + 2.0f * out_exp;
        /* Top-left triangle clip */
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, -out_exp, -out_exp);
        cairo_line_to(cr, -out_exp + ow, -out_exp);
        cairo_line_to(cr, -out_exp, -out_exp + oh);
        cairo_close_path(cr);
        cairo_clip(cr);
        if (is_double_bevel) {
            fill_outline_ring(cr, w, h, base_r, out_exp, half_exp, tl_col);
            fill_outline_ring(cr, w, h, base_r, half_exp, in_exp, br_col);
        } else {
            fill_outline_ring(cr, w, h, base_r, out_exp, in_exp, tl_col);
        }
        cairo_restore(cr);
        /* Bottom-right triangle clip */
        cairo_save(cr);
        cairo_new_path(cr);
        cairo_move_to(cr, -out_exp + ow, -out_exp);
        cairo_line_to(cr, -out_exp + ow, -out_exp + oh);
        cairo_line_to(cr, -out_exp, -out_exp + oh);
        cairo_close_path(cr);
        cairo_clip(cr);
        if (is_double_bevel) {
            fill_outline_ring(cr, w, h, base_r, out_exp, half_exp, br_col);
            fill_outline_ring(cr, w, h, base_r, half_exp, in_exp, tl_col);
        } else {
            fill_outline_ring(cr, w, h, base_r, out_exp, in_exp, br_col);
        }
        cairo_restore(cr);
        break;
    }
    default:
        break;
    }
}

static void paint_cairo_decoration_stroke(cairo_t *cr,
                                          double x0,
                                          double y_top,
                                          double width,
                                          double thick,
                                          LpTextDecorationStyle style,
                                          int double_dir) {
    if (width <= 0.25 || thick <= 0.0) return;
    if (style == LP_TDS_SOLID) {
        cairo_rectangle(cr, x0, y_top, width, thick);
        cairo_fill(cr);
    } else if (style == LP_TDS_DOUBLE) {
        double gap = fmax(1.0, thick * 0.33);
        cairo_rectangle(cr, x0, y_top, width, thick);
        cairo_rectangle(cr, x0, y_top + (double)double_dir * (thick + gap), width, thick);
        cairo_fill(cr);
    } else if (style == LP_TDS_DASHED) {
        double dashes[2] = { thick * 2.0, thick };
        double ym = y_top + thick * 0.5;
        cairo_save(cr);
        cairo_set_line_width(cr, thick);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
        cairo_set_dash(cr, dashes, 2, 0.0);
        cairo_move_to(cr, x0, ym);
        cairo_line_to(cr, x0 + width, ym);
        cairo_stroke(cr);
        cairo_restore(cr);
    } else if (style == LP_TDS_DOTTED) {
        double dashes[2] = { thick, thick };
        double ym = y_top + thick * 0.5;
        cairo_save(cr);
        cairo_set_line_width(cr, thick);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_BUTT);
        cairo_set_dash(cr, dashes, 2, 0.0);
        cairo_move_to(cr, x0, ym);
        cairo_line_to(cr, x0 + width, ym);
        cairo_stroke(cr);
        cairo_restore(cr);
    } else if (style == LP_TDS_WAVY) {
        double amp = fmax(1.5, thick * 1.0);
        double half_p = fmax(3.0, thick * 2.25);
        double yc = y_top + (double_dir >= 0 ? (amp + thick * 0.5) : (thick * 0.5 - amp));
        cairo_save(cr);
        cairo_rectangle(cr, x0, yc - amp - thick * 1.25, width, (amp + thick * 1.25) * 2.0);
        cairo_clip(cr);
        cairo_set_line_width(cr, thick);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
        cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
        double x = x0;
        int dir = -1;
        cairo_move_to(cr, x, yc);
        while (x < x0 + width + half_p) {
            double x_next = x + half_p;
            double x_mid = x + half_p * 0.5;
            double y_ctrl = yc + (double)dir * amp * 1.6;
            cairo_curve_to(cr, x_mid, y_ctrl, x_mid, y_ctrl, x_next, yc);
            x = x_next;
            dir = -dir;
        }
        cairo_stroke(cr);
        cairo_restore(cr);
    }
}

static bool pango_line_is_last_in_para(PangoLayout *pl, PangoLayoutIter *it, PangoLayoutLine *line) {
    if (pango_layout_iter_at_last_line(it)) return true;
    const char *txt = pango_layout_get_text(pl);
    if (txt && line && line->start_index >= 0 && line->length >= 0) {
        int end = line->start_index + line->length;
        if (txt[end] == '\n' || txt[end] == '\r') return true;
    }
    return false;
}

static double pango_line_align_dx(PangoLayout *pl,
                                  PangoLayoutIter *it,
                                  PangoLayoutLine *line,
                                  const PangoRectangle *lrect,
                                  const LpComputedStyle *cs,
                                  double avail_w) {
    if (!cs || cs->text_align_last == LP_TAL_AUTO || !isfinite(avail_w) || avail_w <= 0.5) return 0.0;
    if (!pango_line_is_last_in_para(pl, it, line)) return 0.0;
    LpTextAlign ta_norm = lp_text_align_resolve(cs->text_align, cs->direction_rtl);
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);
    if (ta_last == ta_norm || ta_last == LP_TA_JUSTIFY) return 0.0;
    double lw = (double)lrect->width / PANGO_SCALE;
    double lx_cur = (double)lrect->x / PANGO_SCALE;
    double target = 0.0;
    if (ta_last == LP_TA_CENTER) target = fmax(0.0, (avail_w - lw) * 0.5);
    else if (ta_last == LP_TA_RIGHT) target = fmax(0.0, avail_w - lw);
    return target - lx_cur;
}

static void paint_cairo_pango_layout_shifted(cairo_t *cr,
                                             PangoLayout *pl,
                                             const LpComputedStyle *cs,
                                             double avail_w,
                                             double draw_x,
                                             double draw_y,
                                             double line0_dx) {
    cairo_font_options_t *saved_pal_opts = NULL;
    bool pushed_pal = false;
    if (cs && cs->font_palette_spec) {
        cairo_save(cr);
        pushed_pal = lp_pango_apply_font_palette(pl, cr, cs, &saved_pal_opts);
        if (!pushed_pal) cairo_restore(cr);
    }
    bool has_tal = (cs && cs->text_align_last != LP_TAL_AUTO && isfinite(avail_w) && avail_w > 0.5);
    if (fabs(line0_dx) < 1e-4 && !has_tal) {
        cairo_move_to(cr, draw_x, draw_y);
        pango_cairo_show_layout(cr, pl);
        if (pushed_pal) {
            cairo_restore(cr);
            lp_pango_restore_font_palette(pl, saved_pal_opts);
        }
        return;
    }
    LpTextAlign ta_norm = cs ? lp_text_align_resolve(cs->text_align, cs->direction_rtl) : LP_TA_LEFT;
    LpTextAlign ta_last = cs ? lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl) : LP_TA_LEFT;
    const char *full_txt = pango_layout_get_text(pl);
    PangoLayoutIter *it = pango_layout_get_iter(pl);
    if (!it) {
        if (pushed_pal) {
            cairo_restore(cr);
            lp_pango_restore_font_palette(pl, saved_pal_opts);
        }
        return;
    }
    int idx = 0;
    do {
        PangoLayoutLine *line = pango_layout_iter_get_line_readonly(it);
        PangoRectangle lrect;
        pango_layout_iter_get_line_extents(it, NULL, &lrect);
        double by = draw_y + (double)pango_layout_iter_get_baseline(it) / PANGO_SCALE;
        bool is_last = has_tal && pango_line_is_last_in_para(pl, it, line);
#if PANGO_VERSION_CHECK(1, 50, 0)
        if (is_last && ta_last == LP_TA_JUSTIFY && ta_norm != LP_TA_JUSTIFY &&
            full_txt && line->length > 0) {
            int len = line->length;
            while (len > 0 && (full_txt[line->start_index + len - 1] == ' ' ||
                               full_txt[line->start_index + len - 1] == '\t')) len--;
            if (len > 0 && memchr(full_txt + line->start_index, ' ', (size_t)len) != NULL) {
                PangoLayout *jpl = pango_layout_copy(pl);
                if (jpl) {
                    pango_layout_set_text(jpl, full_txt + line->start_index, len);
                    pango_layout_set_indent(jpl, 0);
                    pango_layout_set_alignment(jpl, PANGO_ALIGN_LEFT);
                    pango_layout_set_justify(jpl, TRUE);
                    pango_layout_set_justify_last_line(jpl, TRUE);
                    pango_layout_set_width(jpl, (int)ceil(fmax(1.0, avail_w) * PANGO_SCALE));
                    PangoLayoutLine *jline = pango_layout_get_line_readonly(jpl, 0);
                    if (jline && pango_layout_get_line_count(jpl) == 1) {
                        cairo_move_to(cr, draw_x + (idx == 0 ? line0_dx : 0.0), by);
                        pango_cairo_show_layout_line(cr, jline);
                        g_object_unref(jpl);
                        idx++;
                        continue;
                    }
                    g_object_unref(jpl);
                }
            }
        }
#else
        (void)is_last; (void)ta_norm; (void)ta_last; (void)full_txt;
#endif
        double extra_dx = has_tal ? pango_line_align_dx(pl, it, line, &lrect, cs, avail_w) : 0.0;
        double bx = draw_x + (idx == 0 ? line0_dx : 0.0) + extra_dx + (double)lrect.x / PANGO_SCALE;
        cairo_move_to(cr, bx, by);
        pango_cairo_show_layout_line(cr, line);
        idx++;
    } while (pango_layout_iter_next_line(it));
    pango_layout_iter_free(it);
    if (pushed_pal) {
        cairo_restore(cr);
        lp_pango_restore_font_palette(pl, saved_pal_opts);
    }
}

static size_t pango_collect_line_skip_ink(cairo_t *cr,
                                          PangoLayoutLine *line,
                                          double lx_origin,
                                          double baseline_y,
                                          double stroke_y,
                                          double thick,
                                          LpSpan1D *skips,
                                          size_t max_skips) {
    if (!cr || !line || !skips || max_skips == 0u) return 0u;
    double gap = fmax(1.0, thick * 0.65);
    double band_top = stroke_y - 0.5;
    double band_bot = stroke_y + thick + 0.5;

    cairo_save(cr);
    cairo_new_path(cr);
    cairo_move_to(cr, lx_origin, baseline_y);
    pango_cairo_layout_line_path(cr, line);
    cairo_path_t *flat = cairo_copy_path_flat(cr);
    cairo_new_path(cr);
    cairo_restore(cr);
    if (!flat) return 0u;

    size_t n = 0u;
    bool have_cur = false, have_start = false, hit_contour = false;
    double cx = 0.0, cy = 0.0, sx = 0.0, sy = 0.0;
    double cmin_x = 1e30, cmax_x = -1e30;

    for (int i = 0; i < flat->num_data; i += flat->data[i].header.length) {
        cairo_path_data_t *d = &flat->data[i];
        if (d->header.type == CAIRO_PATH_MOVE_TO) {
            if (hit_contour && n < max_skips) {
                skips[n].x0 = (float)(cmin_x - gap);
                skips[n].x1 = (float)(cmax_x + gap);
                n++;
            }
            cx = sx = d[1].point.x;
            cy = sy = d[1].point.y;
            have_cur = have_start = true;
            hit_contour = false;
            cmin_x = 1e30;
            cmax_x = -1e30;
        } else if (d->header.type == CAIRO_PATH_LINE_TO || d->header.type == CAIRO_PATH_CLOSE_PATH) {
            double nx = (d->header.type == CAIRO_PATH_LINE_TO) ? d[1].point.x : sx;
            double ny = (d->header.type == CAIRO_PATH_LINE_TO) ? d[1].point.y : sy;
            if (have_cur && !((cy < band_top && ny < band_top) || (cy > band_bot && ny > band_bot))) {
                double t0 = 0.0, t1 = 1.0;
                double dy = ny - cy;
                if (fabs(dy) > 1e-6) {
                    double ta = (band_top - cy) / dy;
                    double tb = (band_bot - cy) / dy;
                    t0 = fmax(0.0, fmin(ta, tb));
                    t1 = fmin(1.0, fmax(ta, tb));
                }
                if (t0 <= t1) {
                    double ix0 = cx + t0 * (nx - cx);
                    double ix1 = cx + t1 * (nx - cx);
                    double lo = fmin(ix0, ix1), hi = fmax(ix0, ix1);
                    if (lo < cmin_x) cmin_x = lo;
                    if (hi > cmax_x) cmax_x = hi;
                    hit_contour = true;
                }
            }
            cx = nx;
            cy = ny;
            if (d->header.type == CAIRO_PATH_CLOSE_PATH) {
                if (hit_contour && n < max_skips) {
                    skips[n].x0 = (float)(cmin_x - gap);
                    skips[n].x1 = (float)(cmax_x + gap);
                    n++;
                }
                hit_contour = false;
                have_cur = have_start = false;
            }
        }
    }
    if (hit_contour && n < max_skips) {
        skips[n].x0 = (float)(cmin_x - gap);
        skips[n].x1 = (float)(cmax_x + gap);
        n++;
    }
    (void)have_start;
    cairo_path_destroy(flat);
    return n;
}

static void paint_cairo_text_decorations(cairo_t *cr,
                                         PangoLayout *pl,
                                         const LpComputedStyle *cs,
                                         float font_px,
                                         uint8_t mask_filter,
                                         LpColor color,
                                         double avail_w,
                                         bool ul_local_over,
                                         double draw_x,
                                         double draw_y,
                                         double line0_dx) {
    uint8_t td = (cs->decorations_in_effect ? cs->decorations_in_effect : cs->text_decoration) & mask_filter;
    if (!td || ((color >> 24) & 0xFFu) == 0) return;

    LpTextDecorationStyle td_style = cs->decorations_in_effect ? cs->decorations_style_in_effect : cs->text_decoration_style;
    LpTextDecorationThicknessKind td_tkind = cs->decorations_in_effect ? cs->decorations_thickness_kind_in_effect : cs->text_decoration_thickness_kind;
    LpCssLength td_tlen = cs->decorations_in_effect ? cs->decorations_thickness_in_effect : cs->text_decoration_thickness;

    float font_u_thick = 0.0f;
    float font_u_pos = 0.0f;
    PangoContext *pctx = pango_layout_get_context(pl);
    const PangoFontDescription *fdesc = pango_layout_get_font_description(pl);
    if (pctx && fdesc) {
        PangoFontMetrics *fm = pango_context_get_metrics(pctx, fdesc, pango_language_get_default());
        if (fm) {
            int ut = pango_font_metrics_get_underline_thickness(fm);
            if (ut > 0) font_u_thick = (float)ut / (float)PANGO_SCALE;
            int up = pango_font_metrics_get_underline_position(fm);
            if (up < 0) font_u_pos = -(float)up / (float)PANGO_SCALE;
            pango_font_metrics_unref(fm);
        }
    }
    double thick = (double)lp_text_decoration_thickness_px(td_tkind, td_tlen, font_px, font_u_thick);
    bool do_skip_ink = (cs->text_decoration_skip_ink != LP_TDSI_NONE);

    const char *pl_text = pango_layout_get_text(pl);
    bool has_indent_spacer = (pl_text && (unsigned char)pl_text[0] == 0xEF &&
                              (unsigned char)pl_text[1] == 0xBF &&
                              (unsigned char)pl_text[2] == 0xBC);
    LpTextAlign ta_norm = lp_text_align_resolve(cs->text_align, cs->direction_rtl);
    LpTextAlign ta_last = lp_text_align_effective_last(cs->text_align, cs->text_align_last, cs->direction_rtl);

    PangoLayoutIter *it = pango_layout_get_iter(pl);
    if (!it) return;
    cairo_save(cr);
    cairo_set_argb(cr, color, 1.0f);
    int idx = 0;
    do {
        PangoLayoutLine *line = pango_layout_iter_get_line_readonly(it);
        PangoRectangle lrect;
        pango_layout_iter_get_line_extents(it, NULL, &lrect);
        double extra_dx = pango_line_align_dx(pl, it, line, &lrect, cs, avail_w);
        double lx_line_origin = draw_x + (idx == 0 ? line0_dx : 0.0) + extra_dx + (double)lrect.x / PANGO_SCALE;
        double lx = lx_line_origin;
        double lw = (double)lrect.width / PANGO_SCALE;
        if (cs->text_align_last != LP_TAL_AUTO && ta_last == LP_TA_JUSTIFY && ta_norm != LP_TA_JUSTIFY &&
            isfinite(avail_w) && avail_w > lw && pl_text && line->length > 0 &&
            pango_line_is_last_in_para(pl, it, line)) {
            int len = line->length;
            while (len > 0 && (pl_text[line->start_index + len - 1] == ' ' ||
                               pl_text[line->start_index + len - 1] == '\t')) len--;
            if (len > 0 && memchr(pl_text + line->start_index, ' ', (size_t)len) != NULL) {
                lx_line_origin = draw_x + (idx == 0 ? line0_dx : 0.0);
                lx = lx_line_origin;
                lw = avail_w;
            }
        }
        if (idx == 0 && has_indent_spacer && line->length >= 3) {
            int x3 = 0;
            pango_layout_line_index_to_x(line, 3, FALSE, &x3);
            double dx3 = (double)x3 / PANGO_SCALE;
            if (dx3 > 0.0 && dx3 < lw) { lx += dx3; lw -= dx3; }
        }
        if (lw > 0.25) {
            double baseline_y = draw_y + (double)pango_layout_iter_get_baseline(it) / PANGO_SCALE;
            double line_top_y = draw_y + (double)lrect.y / PANGO_SCALE;
            double line_bot_y = line_top_y + (double)lrect.height / PANGO_SCALE;
            double ascent = fmax(1.0, baseline_y - line_top_y);
            double descent = fmax(1.0, line_bot_y - baseline_y);
            if (td & LP_TD_UNDERLINE) {
                double ul_y;
                int ddir = 1;
                if (ul_local_over) {
                    double u_off = (double)lp_text_underline_offset_px(cs, font_px, 0.0f);
                    ul_y = line_top_y - thick - u_off;
                    ddir = -1;
                } else {
                    ul_y = (double)lp_text_underline_y_px(cs, (float)baseline_y, (float)descent, font_px, fmaxf(0.5f, font_px * 0.03f), font_u_pos);
                }
                if (do_skip_ink) {
                    LpSpan1D skips[64], segs[64];
                    size_t ns = pango_collect_line_skip_ink(cr, line, lx_line_origin, baseline_y, ul_y, thick, skips, 64u);
                    size_t nseg = lp_skip_ink_subtract((float)lx, (float)(lx + lw), skips, ns, segs, 64u);
                    for (size_t si = 0; si < nseg; si++) {
                        paint_cairo_decoration_stroke(cr, segs[si].x0, ul_y, segs[si].x1 - segs[si].x0, thick, td_style, ddir);
                    }
                } else {
                    paint_cairo_decoration_stroke(cr, lx, ul_y, lw, thick, td_style, ddir);
                }
            }
            if (td & LP_TD_OVERLINE) {
                double ol_y = line_top_y - thick;
                if (do_skip_ink) {
                    LpSpan1D skips[64], segs[64];
                    size_t ns = pango_collect_line_skip_ink(cr, line, lx_line_origin, baseline_y, ol_y, thick, skips, 64u);
                    size_t nseg = lp_skip_ink_subtract((float)lx, (float)(lx + lw), skips, ns, segs, 64u);
                    for (size_t si = 0; si < nseg; si++) {
                        paint_cairo_decoration_stroke(cr, segs[si].x0, ol_y, segs[si].x1 - segs[si].x0, thick, td_style, -1);
                    }
                } else {
                    paint_cairo_decoration_stroke(cr, lx, ol_y, lw, thick, td_style, -1);
                }
            }
            if (td & LP_TD_LINE_THROUGH) {
                paint_cairo_decoration_stroke(cr, lx, baseline_y - 0.35 * ascent - thick * 0.5, lw, thick, td_style, 1);
            }
        }
        idx++;
    } while (pango_layout_iter_next_line(it));
    cairo_restore(cr);
    pango_layout_iter_free(it);
}

static void paint_cairo_text_emphasis(cairo_t *cr,
                                      PangoLayout *pl,
                                      const LpComputedStyle *cs,
                                      float font_px,
                                      LpColor glyph_color,
                                      double avail_w,
                                      double draw_x,
                                      double draw_y,
                                      double line0_dx) {
    if (!lp_text_emphasis_active(cs)) return;
    const char *mark = lp_text_emphasis_mark_utf8(cs, false);
    if (!mark || !*mark) return;
    LpColor em_col = lp_text_emphasis_resolve_color(cs, glyph_color);
    if (((em_col >> 24) & 0xFFu) == 0u) return;

    PangoContext *pctx = pango_layout_get_context(pl);
    const PangoFontDescription *fdesc = pango_layout_get_font_description(pl);
    if (!pctx || !fdesc) return;

    PangoLayout *mpl = pango_layout_new(pctx);
    if (!mpl) return;
    PangoFontDescription *mdesc = pango_font_description_copy(fdesc);
    if (!mdesc) { g_object_unref(mpl); return; }
    pango_font_description_set_absolute_size(mdesc, (int)lround(fmax(2.0, (double)font_px * 0.5) * PANGO_SCALE));
    pango_layout_set_font_description(mpl, mdesc);
    pango_font_description_free(mdesc);
    pango_layout_set_text(mpl, mark, -1);

    PangoRectangle m_log;
    pango_layout_get_extents(mpl, NULL, &m_log);
    double mw = (double)m_log.width / PANGO_SCALE;
    double m_base = (double)pango_layout_get_baseline(mpl) / PANGO_SCALE;
    double mx_off = (double)m_log.x / PANGO_SCALE + mw * 0.5;
    bool is_under = (cs->text_emphasis_position & LP_TE_POS_UNDER) != 0u;

    const char *pl_text = pango_layout_get_text(pl);
    PangoLayoutIter *it = pango_layout_get_iter(pl);
    if (!it || !pl_text) {
        if (it) pango_layout_iter_free(it);
        g_object_unref(mpl);
        return;
    }

    cairo_save(cr);
    cairo_set_argb(cr, em_col, 1.0f);
    int idx = 0;
    do {
        PangoLayoutLine *line = pango_layout_iter_get_line_readonly(it);
        PangoRectangle lrect;
        pango_layout_iter_get_line_extents(it, NULL, &lrect);
        double extra_dx = pango_line_align_dx(pl, it, line, &lrect, cs, avail_w);
        double lx_origin = draw_x + (idx == 0 ? line0_dx : 0.0) + extra_dx + (double)lrect.x / PANGO_SCALE;
        double line_top_y = draw_y + (double)lrect.y / PANGO_SCALE;
        double line_bot_y = line_top_y + (double)lrect.height / PANGO_SCALE;
        double my = is_under ? line_bot_y : (line_top_y - m_base);

        int pos = line->start_index;
        int end = line->start_index + line->length;
        while (pos < end) {
            const unsigned char *p = (const unsigned char *)(pl_text + pos);
            uint32_t cp = 0u;
            int clen = 1;
            if (*p < 0x80u) { cp = *p; clen = 1; }
            else if ((*p & 0xE0u) == 0xC0u && pos + 1 < end) {
                cp = ((uint32_t)(p[0] & 0x1Fu) << 6) | (uint32_t)(p[1] & 0x3Fu);
                clen = 2;
            } else if ((*p & 0xF0u) == 0xE0u && pos + 2 < end) {
                cp = ((uint32_t)(p[0] & 0x0Fu) << 12) | ((uint32_t)(p[1] & 0x3Fu) << 6) | (uint32_t)(p[2] & 0x3Fu);
                clen = 3;
            } else if ((*p & 0xF8u) == 0xF0u && pos + 3 < end) {
                cp = ((uint32_t)(p[0] & 0x07u) << 18) | ((uint32_t)(p[1] & 0x3Fu) << 12) |
                     ((uint32_t)(p[2] & 0x3Fu) << 6) | (uint32_t)(p[3] & 0x3Fu);
                clen = 4;
            }
            /* Skip combining marks attached to previous base character */
            bool is_comb = (cp >= 0x0300u && cp <= 0x036Fu) || (cp >= 0x1AB0u && cp <= 0x1AFFu) ||
                           (cp >= 0x1DC0u && cp <= 0x1DFFu) || (cp >= 0x20D0u && cp <= 0x20FFu) ||
                           (cp >= 0xFE00u && cp <= 0xFE0Fu) || (cp >= 0xFE20u && cp <= 0xFE2Fu);
            if (!is_comb && lp_text_emphasis_should_mark_cp(cp)) {
                int x0_p = 0, x1_p = 0;
                pango_layout_line_index_to_x(line, pos, FALSE, &x0_p);
                pango_layout_line_index_to_x(line, pos, TRUE, &x1_p);
                double cx = lx_origin + (double)(x0_p + x1_p) * 0.5 / PANGO_SCALE;
                cairo_move_to(cr, cx - mx_off, my);
                pango_cairo_show_layout(cr, mpl);
            }
            pos += clen;
        }
        idx++;
    } while (pango_layout_iter_next_line(it));
    cairo_restore(cr);
    pango_layout_iter_free(it);
    g_object_unref(mpl);
}

static void paint_pango_selection_rects(cairo_t *cr,
                                        PangoLayout *pl,
                                        const LpComputedStyle *cs,
                                        int s_start,
                                        int s_end,
                                        double draw_x,
                                        double draw_y,
                                        double line0_dx,
                                        double half_lead,
                                        LpColor sel_bg) {
    if (((sel_bg >> 24) & 0xFFu) == 0u || s_end <= s_start) return;
    PangoLayoutIter *it = pango_layout_get_iter(pl);
    if (!it) return;
    const char *txt = pango_layout_get_text(pl);
    double wrap_space_adv = -1.0;
    cairo_save(cr);
    cairo_set_argb(cr, sel_bg, 1.0f);
    int li = 0;
    do {
        PangoLayoutLine *line = pango_layout_iter_get_line_readonly(it);
        int ls = line->start_index;
        int le = ls + line->length;
        int r0 = (s_start > ls) ? s_start : ls;
        int r1 = (s_end < le) ? s_end : le;
        if (r0 < r1) {
            PangoRectangle lrect;
            pango_layout_iter_get_line_extents(it, NULL, &lrect);
            int *ranges = NULL;
            int n_ranges = 0;
            pango_layout_line_get_x_ranges(line, r0, r1, &ranges, &n_ranges);
            double ldx = (li == 0) ? line0_dx : 0.0;
            double ry = draw_y + (double)lrect.y / PANGO_SCALE - half_lead;
            double rh = (double)lrect.height / PANGO_SCALE + 2.0 * half_lead;
            if (rh <= 0.0) {
                ry = draw_y + (double)lrect.y / PANGO_SCALE;
                rh = (double)lrect.height / PANGO_SCALE;
            }
            bool add_wrap_sp = (s_end > le && !pango_layout_iter_at_last_line(it) &&
                                txt && (txt[le] == ' ' || (le > ls && txt[le - 1] == ' ')));
            if (add_wrap_sp && wrap_space_adv < 0.0) {
                wrap_space_adv = 0.0;
                PangoContext *pctx = pango_layout_get_context(pl);
                if (pctx) {
                    PangoLayout *sp = pango_layout_new(pctx);
                    if (sp) {
                        const PangoFontDescription *fd = pango_layout_get_font_description(pl);
                        if (fd) pango_layout_set_font_description(sp, fd);
                        pango_layout_set_text(sp, " ", 1);
                        PangoRectangle srect;
                        pango_layout_get_extents(sp, NULL, &srect);
                        wrap_space_adv = (double)srect.width / PANGO_SCALE;
                        if (cs) {
                            if (isfinite(cs->letter_spacing)) wrap_space_adv += (double)cs->letter_spacing;
                            if (isfinite(cs->word_spacing)) wrap_space_adv += (double)cs->word_spacing;
                        }
                        if (wrap_space_adv < 0.0) wrap_space_adv = 0.0;
                        g_object_unref(sp);
                    }
                }
            }
            for (int k = 0; k < n_ranges; k++) {
                double rx0 = draw_x + ldx + (double)ranges[2 * k] / PANGO_SCALE;
                double rx1 = draw_x + ldx + (double)ranges[2 * k + 1] / PANGO_SCALE;
                if (add_wrap_sp && k == n_ranges - 1) {
                    rx1 += wrap_space_adv;
                }
                if (rx1 > rx0 && rh > 0.0) {
                    cairo_rectangle(cr, rx0, ry, rx1 - rx0, rh);
                    cairo_fill(cr);
                }
            }
            g_free(ranges);
        }
        li++;
    } while (pango_layout_iter_next_line(it));
    cairo_restore(cr);
    pango_layout_iter_free(it);
}

static void paint_pango_text_shadows(cairo_t *cr,
                                     PangoLayout *pl,
                                     const LpComputedStyle *cs,
                                     const LpTextShadow *shadows,
                                     uint8_t shadow_count,
                                     float font_px,
                                     uint8_t td_eff,
                                     double avail_w,
                                     bool ul_local_over,
                                     double draw_x,
                                     double draw_y,
                                     double line0_dx,
                                     const PangoRectangle *logical) {
    if (!shadows || shadow_count == 0) return;
    double dsx = 1.0, dsy = 1.0;
    cairo_surface_t *tgt = cairo_get_target(cr);
    if (tgt) cairo_surface_get_device_scale(tgt, &dsx, &dsy);
    double scale = fmax(1.0, fmax(dsx, dsy));
    if (scale > 8.0) scale = 8.0;
    PangoRectangle ink_r;
    pango_layout_get_extents(pl, &ink_r, NULL);
    double min_x = fmin((double)ink_r.x, (double)logical->x) / PANGO_SCALE + fmin(0.0, line0_dx);
    double max_x = fmax((double)(ink_r.x + ink_r.width), (double)(logical->x + logical->width)) / PANGO_SCALE + fmax(0.0, line0_dx);
    if (cs && cs->text_align_last != LP_TAL_AUTO && isfinite(avail_w) && avail_w > max_x) max_x = avail_w;
    double min_y = fmin((double)ink_r.y, (double)logical->y) / PANGO_SCALE - (td_eff ? font_px * 0.5 : 0.0);
    double max_y = fmax((double)(ink_r.y + ink_r.height), (double)(logical->y + logical->height)) / PANGO_SCALE + (td_eff ? font_px * 0.5 : 0.0);

    for (int si = (int)shadow_count - 1; si >= 0; si--) {
        const LpTextShadow *sh = &shadows[si];
        if (((sh->color >> 24) & 0xFFu) == 0) continue;
        if (sh->blur <= 1e-4f) {
            cairo_save(cr);
            if (td_eff & (LP_TD_UNDERLINE | LP_TD_OVERLINE)) {
                paint_cairo_text_decorations(cr, pl, cs, font_px, LP_TD_UNDERLINE | LP_TD_OVERLINE,
                                             sh->color, avail_w, ul_local_over,
                                             draw_x + sh->offset_x, draw_y + sh->offset_y, line0_dx);
            }
            cairo_set_argb(cr, sh->color, 1.0f);
            paint_cairo_pango_layout_shifted(cr, pl, cs, avail_w, draw_x + sh->offset_x, draw_y + sh->offset_y, line0_dx);
            if (td_eff & LP_TD_LINE_THROUGH) {
                paint_cairo_text_decorations(cr, pl, cs, font_px, LP_TD_LINE_THROUGH,
                                             sh->color, avail_w, ul_local_over,
                                             draw_x + sh->offset_x, draw_y + sh->offset_y, line0_dx);
            }
            cairo_restore(cr);
        } else {
            double pad = ceil((double)sh->blur * 1.5) + 2.0;
            double bx0 = floor(min_x - pad);
            double by0 = floor(min_y - pad);
            double bw = ceil(max_x + pad) - bx0;
            double bh = ceil(max_y + pad) - by0;
            int pw = (int)ceil(bw * scale);
            int ph = (int)ceil(bh * scale);
            if (pw > 0 && ph > 0 && pw <= 8192 && ph <= 8192 && (int64_t)pw * ph <= 16000000) {
                cairo_surface_t *ss = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
                if (cairo_surface_status(ss) == CAIRO_STATUS_SUCCESS) {
                    cairo_t *scr = cairo_create(ss);
                    cairo_scale(scr, scale, scale);
                    if (td_eff & (LP_TD_UNDERLINE | LP_TD_OVERLINE)) {
                        paint_cairo_text_decorations(scr, pl, cs, font_px, LP_TD_UNDERLINE | LP_TD_OVERLINE,
                                                     sh->color, avail_w, ul_local_over, -bx0, -by0, line0_dx);
                    }
                    cairo_set_argb(scr, sh->color, 1.0f);
                    paint_cairo_pango_layout_shifted(scr, pl, cs, avail_w, -bx0, -by0, line0_dx);
                    if (td_eff & LP_TD_LINE_THROUGH) {
                        paint_cairo_text_decorations(scr, pl, cs, font_px, LP_TD_LINE_THROUGH,
                                                     sh->color, avail_w, ul_local_over, -bx0, -by0, line0_dx);
                    }
                    cairo_destroy(scr);
                    cairo_surface_flush(ss);
                    LpFilterList fl;
                    memset(&fl, 0, sizeof(fl));
                    fl.count = 1;
                    fl.ops[0].kind = LP_FILTER_BLUR;
                    fl.ops[0].amount = sh->blur * 0.5f;
                    lp_filter_apply_buffer(&fl, cairo_image_surface_get_data(ss),
                                           (uint32_t)pw, (uint32_t)ph,
                                           (uint32_t)cairo_image_surface_get_stride(ss),
                                           LP_FILTER_FMT_BGRA8_PREMUL, scale, false);
                    cairo_surface_mark_dirty(ss);
                    cairo_save(cr);
                    cairo_translate(cr, draw_x + sh->offset_x + bx0, draw_y + sh->offset_y + by0);
                    cairo_scale(cr, 1.0 / scale, 1.0 / scale);
                    cairo_set_source_surface(cr, ss, 0.0, 0.0);
                    cairo_paint(cr);
                    cairo_restore(cr);
                }
                cairo_surface_destroy(ss);
            }
        }
    }
}

static void paint_pango_text_ex(HostApp *app,
                                cairo_t *cr,
                                const char *txt,
                                const LpComputedStyle *cs,
                                LpColor color_override,
                                float x,
                                float y,
                                float avail_w,
                                float avail_h,
                                float wrap_w_override,
                                int32_t max_lines_override,
                                bool vertical_center);

static void paint_pango_text_sel_impl(HostApp *app,
                                      cairo_t *cr,
                                      const char *txt,
                                      const LpComputedStyle *cs,
                                      LpColor color_override,
                                      float x,
                                      float y,
                                      float avail_w,
                                      float avail_h,
                                      float wrap_w_override,
                                      int32_t max_lines_override,
                                      bool vertical_center,
                                      const LpLayoutNode *sel_node,
                                      bool ul_local_over) {
    if (!txt || !*txt || avail_w <= 0.5f) return;
    if (cs && lp_wm_is_vertical(cs->writing_mode)) {
        const double kHalfPi = 1.57079632679489661923;
        LpComputedStyle *cs_h = (LpComputedStyle *)malloc(sizeof(*cs_h));
        if (!cs_h) return;
        *cs_h = *cs;
        cs_h->writing_mode = LP_WM_HORIZONTAL_TB;
        cs_h->text_orientation = LP_TEXT_ORIENT_MIXED;
        if (cs->text_combine_upright == LP_TCU_ALL) {
            cs_h->white_space = LP_WS_NOWRAP;
            cs_h->text_align = LP_TA_LEFT;
            cs_h->text_combine_upright = LP_TCU_NONE;
            LpTextMetrics m;
            memset(&m, 0, sizeof(m));
            lp_measurer_measure(app->measurer, txt, cs_h, INFINITY, 1, &m);
            float target_w = fmaxf(cs->font_size * 1.1f, 1.0f);
            float sx = (m.width > target_w && m.width > 0.5f) ? (target_w / m.width) : 1.0f;
            float draw_w = m.width * sx;
            float dx = (avail_w - draw_w) * 0.5f;
            float dy = (avail_h > 0.5f) ? (avail_h - m.height) * 0.5f : 0.0f;
            cairo_save(cr);
            cairo_translate(cr, (double)(x + dx), (double)(y + dy));
            if (sx < 0.999f) cairo_scale(cr, (double)sx, 1.0);
            paint_pango_text_sel_impl(app, cr, txt, cs_h, color_override,
                                      0.0f, 0.0f, fmaxf(m.width + 2.0f, 1.0f), fmaxf(m.height, 1.0f),
                                      INFINITY, max_lines_override, false, sel_node, ul_local_over);
            cairo_restore(cr);
            free(cs_h);
            return;
        }
        if (lp_wm_uses_upright(cs->writing_mode, cs->text_orientation)) {
            LpNativeTypography tp;
            LpNativeError tp_err;
            memset(&tp, 0, sizeof(tp));
            memset(&tp_err, 0, sizeof(tp_err));
            float step = roundf(cs->font_size * 1.1875f);
            if (lp_measurer_typography(app->measurer, cs, &tp, &tp_err) == LP_NATIVE_READY &&
                isfinite(tp.ascent_css_px) && isfinite(tp.descent_css_px) &&
                (tp.ascent_css_px + tp.descent_css_px) > 0.5f) {
                step = roundf(tp.ascent_css_px + tp.descent_css_px);
            }
            step += cs->letter_spacing;
            if (step < 1.0f) step = 1.0f;
            float col_w = lp_measurer_line_height(app->measurer, cs);
            if (!isfinite(col_w) || col_w < 1.0f) col_w = cs->font_size;
            bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
            bool preserve_ws = (cs->white_space == LP_WS_PRE || cs->white_space == LP_WS_PRE_WRAP ||
                                cs->white_space_collapse == LP_WSC_BREAK_SPACES);
            bool preserve_nl = preserve_ws || (cs->white_space == LP_WS_PRE_LINE);
            bool block_rl = lp_wm_is_block_rl(cs->writing_mode);
            int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
            int32_t col_idx = 0;
            float cur_y = 0.0f;
            bool prev_space = !preserve_ws;
            cs_h->line_height_kind = LP_LH_PX;
            cs_h->line_height = step;
            cs_h->text_align = LP_TA_LEFT;
            cs_h->text_align_last = LP_TAL_AUTO;
            cs_h->white_space = LP_WS_PRE;
            cs_h->letter_spacing = 0.0f;
            cs_h->text_emphasis_shape = LP_TE_SHAPE_NONE;
            bool has_em = lp_text_emphasis_active(cs);
            const char *em_mark = has_em ? lp_text_emphasis_mark_utf8(cs, true) : NULL;
            LpColor em_col = has_em ? lp_text_emphasis_resolve_color(cs, color_override) : 0u;
            bool em_left = (cs->text_emphasis_position & LP_TE_POS_LEFT) != 0u;
            LpComputedStyle *cs_em = NULL;
            LpTextMetrics em_m;
            memset(&em_m, 0, sizeof(em_m));
            if (has_em && em_mark && *em_mark && ((em_col >> 24) & 0xFFu) > 0u) {
                cs_em = (LpComputedStyle *)malloc(sizeof(*cs_em));
                if (cs_em) {
                    *cs_em = *cs_h;
                    cs_em->font_size = fmaxf(2.0f, cs->font_size * 0.5f);
                    cs_em->line_height = step;
                    cs_em->text_decoration = 0u;
                    cs_em->decorations_in_effect = 0u;
                    cs_em->text_shadow_count = 0u;
                    lp_measurer_measure(app->measurer, em_mark, cs_em, INFINITY, 0, &em_m);
                }
            }
            const char *p = txt;
            while (*p) {
                if (*p == '\r') { p++; continue; }
                if (*p == '\n' && preserve_nl) {
                    cur_y = 0.0f;
                    col_idx++;
                    prev_space = !preserve_ws;
                    p++;
                    continue;
                }
                bool is_ws = (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\f');
                char gbuf[8];
                size_t glen = 0;
                uint32_t gcp = 0u;
                if (is_ws && !preserve_ws) {
                    if (prev_space) { p++; continue; }
                    const char *q = p + 1;
                    while (*q == ' ' || *q == '\t' || *q == '\n' || *q == '\r' || *q == '\f') q++;
                    if (!*q) break;
                    prev_space = true;
                    p++;
                } else {
                    prev_space = false;
                    unsigned char uc = (unsigned char)*p;
                    if (uc < 0x80u) { glen = 1u; gcp = uc; }
                    else if ((uc & 0xE0u) == 0xC0u && p[1]) {
                        glen = 2u;
                        gcp = ((uint32_t)(uc & 0x1Fu) << 6) | (uint32_t)((unsigned char)p[1] & 0x3Fu);
                    } else if ((uc & 0xF0u) == 0xE0u && p[1] && p[2]) {
                        glen = 3u;
                        gcp = ((uint32_t)(uc & 0x0Fu) << 12) | ((uint32_t)((unsigned char)p[1] & 0x3Fu) << 6) |
                              (uint32_t)((unsigned char)p[2] & 0x3Fu);
                    } else if ((uc & 0xF8u) == 0xF0u && p[1] && p[2] && p[3]) {
                        glen = 4u;
                        gcp = ((uint32_t)(uc & 0x07u) << 18) | ((uint32_t)((unsigned char)p[1] & 0x3Fu) << 12) |
                              ((uint32_t)((unsigned char)p[2] & 0x3Fu) << 6) | (uint32_t)((unsigned char)p[3] & 0x3Fu);
                    } else { glen = 1u; gcp = uc; }
                    if (!is_ws) {
                        memcpy(gbuf, p, glen);
                        gbuf[glen] = '\0';
                    }
                    p += glen;
                }
                if (wraps && avail_h > 0.5f && cur_y > 0.0f && cur_y + step > avail_h + 0.01f) {
                    cur_y = 0.0f;
                    col_idx++;
                }
                if (clamp > 0 && col_idx >= clamp) break;
                if (glen > 0 && !is_ws) {
                    LpTextMetrics gm;
                    memset(&gm, 0, sizeof(gm));
                    lp_measurer_measure(app->measurer, gbuf, cs_h, INFINITY, 0, &gm);
                    float col_x = block_rl ? (x + avail_w - (float)(col_idx + 1) * col_w)
                                           : (x + (float)col_idx * col_w);
                    float gx = col_x + (col_w - gm.width) * 0.5f;
                    paint_pango_text_sel_impl(app, cr, gbuf, cs_h, color_override,
                                              gx, y + cur_y, fmaxf(col_w, gm.width + 4.0f), step,
                                              0.0f, 0, false, NULL, false);
                    if (cs_em && lp_text_emphasis_should_mark_cp(gcp)) {
                        float em_w = fmaxf(em_m.width, cs_em->font_size);
                        float em_x = em_left ? (col_x - em_w) : (col_x + col_w);
                        paint_pango_text_sel_impl(app, cr, em_mark, cs_em, em_col,
                                                  em_x, y + cur_y, em_w + 4.0f, step,
                                                  0.0f, 0, true, NULL, false);
                    }
                }
                cur_y += step;
            }
            free(cs_em);
            free(cs_h);
            return;
        }
        if (avail_h <= 0.5f) {
            free(cs_h);
            return;
        }
        if (cs_h->text_emphasis_shape == LP_TE_SHAPE_AUTO) {
            cs_h->text_emphasis_shape = LP_TE_SHAPE_SESAME;
        }
        if (cs->writing_mode == LP_WM_VERTICAL_RL || cs->writing_mode == LP_WM_SIDEWAYS_RL) {
            /* +90 deg CW: local -Y (over) = visual right, local +Y (under) = visual left */
            cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_UNDER : LP_TE_POS_OVER;
            bool v_ul_over = (cs->text_underline_position & LP_TUP_RIGHT) != 0u &&
                             (cs->text_underline_position & LP_TUP_LEFT) == 0u;
            cairo_save(cr);
            cairo_translate(cr, (double)(x + avail_w), (double)y);
            cairo_rotate(cr, kHalfPi);
            paint_pango_text_sel_impl(app, cr, txt, cs_h, color_override, 0.0f, 0.0f, avail_h, avail_w,
                                      0.0f, max_lines_override, false, sel_node, v_ul_over);
            cairo_restore(cr);
            free(cs_h);
            return;
        }
        if (cs->writing_mode == LP_WM_SIDEWAYS_LR) {
            /* -90 deg CCW: local -Y (over) = visual left, local +Y (under) = visual right */
            cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_OVER : LP_TE_POS_UNDER;
            bool v_ul_over = (cs->text_underline_position & LP_TUP_LEFT) != 0u &&
                             (cs->text_underline_position & LP_TUP_RIGHT) == 0u;
            cairo_save(cr);
            cairo_translate(cr, (double)x, (double)(y + avail_h));
            cairo_rotate(cr, -kHalfPi);
            paint_pango_text_sel_impl(app, cr, txt, cs_h, color_override, 0.0f, 0.0f, avail_h, avail_w,
                                      0.0f, max_lines_override, false, sel_node, v_ul_over);
            cairo_restore(cr);
            free(cs_h);
            return;
        }
        /* vertical-lr (mixed/sideways): each line rotated +90 deg CW, lines progress left-to-right. */
        cs_h->text_emphasis_position = (cs->text_emphasis_position & LP_TE_POS_LEFT) ? LP_TE_POS_UNDER : LP_TE_POS_OVER;
        bool v_ul_over = (cs->text_underline_position & LP_TUP_RIGHT) != 0u &&
                         (cs->text_underline_position & LP_TUP_LEFT) == 0u;
        float line_h = lp_measurer_line_height(app->measurer, cs);
        if (!isfinite(line_h) || line_h < 1.0f) line_h = cs->font_size;
        LpTextMetrics hm;
        memset(&hm, 0, sizeof(hm));
        bool wraps = (cs->white_space != LP_WS_NOWRAP && cs->white_space != LP_WS_PRE);
        int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
        lp_measurer_measure(app->measurer, txt, cs_h, wraps ? avail_h : INFINITY, clamp, &hm);
        int32_t nlines = hm.lines > 1 ? hm.lines : 1;
        if (nlines == 1) {
            cairo_save(cr);
            cairo_translate(cr, (double)(x + line_h), (double)y);
            cairo_rotate(cr, kHalfPi);
            paint_pango_text_sel_impl(app, cr, txt, cs_h, color_override, 0.0f, 0.0f, avail_h, line_h,
                                      0.0f, max_lines_override, false, sel_node, v_ul_over);
            cairo_restore(cr);
        } else {
            for (int32_t li = 0; li < nlines; li++) {
                float y0 = (float)li * line_h;
                float y1 = y0 + line_h;
                cairo_save(cr);
                cairo_translate(cr, (double)(x + y0 + y1), (double)y);
                cairo_rotate(cr, kHalfPi);
                cairo_rectangle(cr, -64.0, (double)y0, (double)avail_h + 128.0, (double)line_h);
                cairo_clip(cr);
                paint_pango_text_sel_impl(app, cr, txt, cs_h, color_override, 0.0f, 0.0f, avail_h, avail_w,
                                          0.0f, max_lines_override, false, sel_node, v_ul_over);
                cairo_restore(cr);
            }
        }
        free(cs_h);
        return;
    }
    size_t txt_len = strlen(txt);

    PangoLayout *pl = lp_measurer_pango_layout(app->measurer);
    if(!pl){fprintf(stderr,"paint provider layout failure\n");abort();}

    float half_lead = 0.0f;
    float target_lh = 0.0f;
    bool narrowed = isfinite(wrap_w_override) && wrap_w_override > 0.5f && wrap_w_override < avail_w - 0.125f;
    float target_w = narrowed ? wrap_w_override : avail_w;
    /* Same 0.25px width bucket as the LRU measurement so wrap/ellipsis decisions match layout */
    float layout_w = lp_text_width_bucket(target_w);
    if (!isfinite(layout_w) || layout_w > target_w + 0.125f) layout_w = target_w;
    int32_t clamp = max_lines_override > 0 ? max_lines_override : cs->line_clamp;
    if(lp_measurer_configure_pango(app->measurer, pl, txt, txt_len, cs, layout_w, clamp, &half_lead, &target_lh,NULL)!=LP_NATIVE_READY){g_object_unref(pl);fprintf(stderr,"paint provider refused configuration\n");abort();}

    float indent_px = lp_resolve_text_indent(cs, layout_w);
    bool pango_neg_hang = (pango_layout_get_indent(pl) < 0);
    double draw_neg_shift = pango_neg_hang ? (double)indent_px : 0.0;
    double line0_dx = (!pango_neg_hang && indent_px < -1e-4f) ? (double)indent_px : 0.0;

    float align_dx = 0.0f;
    double eff_avail_w = (double)target_w;
    if (narrowed) {
        if (cs->text_align == LP_TA_CENTER) align_dx = (avail_w - layout_w) * 0.5f;
        else if (cs->text_align == LP_TA_RIGHT || cs->text_align == LP_TA_END) align_dx = avail_w - layout_w;
    } else if (cs->text_align == LP_TA_CENTER || cs->text_align == LP_TA_RIGHT ||
               cs->text_align == LP_TA_END || cs->text_align == LP_TA_JUSTIFY) {
        double eff_avail = (double)avail_w + (pango_neg_hang ? -(double)indent_px : 0.0);
        if(!isfinite(eff_avail)||ceil(fmax(1.0,eff_avail)*PANGO_SCALE)>INT_MAX){g_object_unref(pl);abort();}
        pango_layout_set_width(pl, (int)ceil(fmax(1.0, eff_avail) * PANGO_SCALE));
        eff_avail_w = eff_avail;
    }

    PangoRectangle logical;
    pango_layout_get_extents(pl, NULL, &logical);
    float layout_h = (float)logical.height / (float)PANGO_SCALE;
    float draw_y = y + half_lead;
    if (vertical_center && avail_h > layout_h) {
        draw_y = y + (avail_h - layout_h) * 0.5f;
    }
    double draw_x = (double)x + (double)align_dx + (double)lp_measurer_pango_tracking_offset(cs) + draw_neg_shift;
    float font_px = fmaxf(1.0f, cs->font_size * app->vp.font_scale);
    uint8_t td_eff = cs->decorations_in_effect ? cs->decorations_in_effect : cs->text_decoration;
    LpColor td_col = cs->decorations_in_effect ? cs->decorations_color_in_effect : cs->text_decoration_color;

    /* Active ::selection range (CSS Pseudo-Elements 4 §3.2) */
    bool has_sel = false;
    int s_start = 0, s_end = 0;
    LpColor sel_bg = 0, sel_fg = color_override;
    const LpComputedStyle *sel_style = NULL;
    if (sel_node && sel_node->selection_end > sel_node->selection_start) {
        int ilen = (txt_len > (size_t)INT_MAX) ? INT_MAX : (int)txt_len;
        s_start = sel_node->selection_start < 0 ? 0 : sel_node->selection_start;
        s_end = sel_node->selection_end > ilen ? ilen : sel_node->selection_end;
        if (s_end > s_start && lp_layout_selection_colors(sel_node, &sel_bg, &sel_fg)) {
            has_sel = true;
            sel_style = lp_layout_selection_style(sel_node);
        }
    }

    /* 0. Paint ::selection highlight background behind text shadows & glyphs */
    if (has_sel) {
        paint_pango_selection_rects(cr, pl, cs, s_start, s_end, draw_x, (double)draw_y, line0_dx, (double)half_lead, sel_bg);
    }

    /* 1. Paint text-shadow layers in reverse order (last on bottom, first on top) */
    if (cs->text_shadow_count > 0) {
        paint_pango_text_shadows(cr, pl, cs, cs->text_shadows, cs->text_shadow_count,
                                 font_px, td_eff, eff_avail_w, ul_local_over,
                                 draw_x, (double)draw_y, line0_dx, &logical);
    }
    if (has_sel && sel_style && sel_style->text_shadow_count > 0) {
        PangoAttrList *orig_attrs = pango_layout_get_attributes(pl);
        PangoAttrList *mask_attrs = orig_attrs ? pango_attr_list_copy(orig_attrs) : pango_attr_list_new();
        int ilen = (txt_len > (size_t)INT_MAX) ? INT_MAX : (int)txt_len;
        if (s_start > 0) {
            PangoAttribute *a0 = pango_attr_foreground_alpha_new(1);
            a0->start_index = 0;
            a0->end_index = (guint)s_start;
            pango_attr_list_change(mask_attrs, a0);
        }
        if (s_end < ilen) {
            PangoAttribute *a1 = pango_attr_foreground_alpha_new(1);
            a1->start_index = (guint)s_end;
            a1->end_index = (guint)ilen;
            pango_attr_list_change(mask_attrs, a1);
        }
        pango_layout_set_attributes(pl, mask_attrs);
        paint_pango_text_shadows(cr, pl, cs, sel_style->text_shadows, sel_style->text_shadow_count,
                                 font_px, 0, eff_avail_w, ul_local_over,
                                 draw_x, (double)draw_y, line0_dx, &logical);
        pango_layout_set_attributes(pl, orig_attrs);
        pango_attr_list_unref(mask_attrs);
    }

    /* 2. Paint underline & overline behind glyphs */
    if (td_eff & (LP_TD_UNDERLINE | LP_TD_OVERLINE)) {
        paint_cairo_text_decorations(cr, pl, cs, font_px, LP_TD_UNDERLINE | LP_TD_OVERLINE,
                                     td_col, eff_avail_w, ul_local_over,
                                     draw_x, (double)draw_y, line0_dx);
    }

    /* 3. Paint foreground glyphs (with ::selection foreground color on [s_start, s_end)) */
    if (has_sel && sel_fg != color_override) {
        PangoAttrList *orig_attrs = pango_layout_get_attributes(pl);
        PangoAttrList *fg_attrs = orig_attrs ? pango_attr_list_copy(orig_attrs) : pango_attr_list_new();
        uint16_t r16 = (uint16_t)(((sel_fg >> 16) & 0xFFu) * 257u);
        uint16_t g16 = (uint16_t)(((sel_fg >> 8) & 0xFFu) * 257u);
        uint16_t b16 = (uint16_t)((sel_fg & 0xFFu) * 257u);
        uint16_t a16 = (uint16_t)(((sel_fg >> 24) & 0xFFu) * 257u);
        PangoAttribute *ca = pango_attr_foreground_new(r16, g16, b16);
        ca->start_index = (guint)s_start;
        ca->end_index = (guint)s_end;
        pango_attr_list_change(fg_attrs, ca);
        if (a16 < 65535u) {
            PangoAttribute *aa = pango_attr_foreground_alpha_new(a16 == 0u ? 1u : a16);
            aa->start_index = (guint)s_start;
            aa->end_index = (guint)s_end;
            pango_attr_list_change(fg_attrs, aa);
        }
        pango_layout_set_attributes(pl, fg_attrs);
        cairo_save(cr);
        cairo_set_argb(cr, color_override, 1.0f);
        paint_cairo_pango_layout_shifted(cr, pl, cs, eff_avail_w, draw_x, (double)draw_y, line0_dx);
        cairo_restore(cr);
        pango_layout_set_attributes(pl, orig_attrs);
        pango_attr_list_unref(fg_attrs);
    } else {
        cairo_save(cr);
        cairo_set_argb(cr, color_override, 1.0f);
        paint_cairo_pango_layout_shifted(cr, pl, cs, eff_avail_w, draw_x, (double)draw_y, line0_dx);
        cairo_restore(cr);
    }

    /* 4. Paint line-through over glyphs */
    if (td_eff & LP_TD_LINE_THROUGH) {
        paint_cairo_text_decorations(cr, pl, cs, font_px, LP_TD_LINE_THROUGH,
                                     td_col, eff_avail_w, ul_local_over,
                                     draw_x, (double)draw_y, line0_dx);
    }

    /* 5. Paint text-emphasis marks (CSS Text Decoration 4 §3) */
    if (lp_text_emphasis_active(cs)) {
        paint_cairo_text_emphasis(cr, pl, cs, font_px, color_override, eff_avail_w,
                                  draw_x, (double)draw_y, line0_dx);
    }

    g_object_unref(pl);
}

static void paint_pango_text_sel(HostApp *app,
                                 cairo_t *cr,
                                 const char *txt,
                                 const LpComputedStyle *cs,
                                 LpColor color_override,
                                 float x,
                                 float y,
                                 float avail_w,
                                 float avail_h,
                                 float wrap_w_override,
                                 int32_t max_lines_override,
                                 bool vertical_center,
                                 const LpLayoutNode *sel_node) {
    paint_pango_text_sel_impl(app, cr, txt, cs, color_override, x, y, avail_w, avail_h,
                              wrap_w_override, max_lines_override, vertical_center, sel_node, false);
}

static void paint_pango_text_ex(HostApp *app,
                                cairo_t *cr,
                                const char *txt,
                                const LpComputedStyle *cs,
                                LpColor color_override,
                                float x,
                                float y,
                                float avail_w,
                                float avail_h,
                                float wrap_w_override,
                                int32_t max_lines_override,
                                bool vertical_center) {
    paint_pango_text_sel(app, cr, txt, cs, color_override, x, y, avail_w, avail_h,
                         wrap_w_override, max_lines_override, vertical_center, NULL);
}

static void paint_pango_text(HostApp *app,
                             cairo_t *cr,
                             const char *txt,
                             const LpComputedStyle *cs,
                             LpColor color_override,
                             float x,
                             float y,
                             float avail_w,
                             float avail_h,
                             bool vertical_center) {
    paint_pango_text_ex(app, cr, txt, cs, color_override, x, y, avail_w, avail_h, 0.0f, 0, vertical_center);
}

static void paint_input_placeholder(HostApp *app,cairo_t *cr,const LpLayoutNode *node,float width,float height) {
    const char *text=lp_layout_placeholder_text(node);
    if(!text)return;
    const LpComputedStyle *ps=lp_layout_placeholder_style(node);
    LpColor bg=lp_layout_placeholder_bg_color(node);
    if(((bg>>24)&255u)>0u){
        float lh=(app&&app->measurer)?lp_measurer_line_height(app->measurer,ps):ps->font_size*1.2f;
        float py=node->multiline?node->pad_top:(node->pad_top+fmaxf(0.0f,(height-lh)*0.5f));
        float ph=node->multiline?height:fminf(height,lh);
        cairo_set_argb(cr,bg,1.0f);
        cairo_rectangle(cr,node->pad_left,py,width,ph);
        cairo_fill(cr);
    }
    paint_pango_text(app,cr,text,ps,lp_layout_placeholder_color(node),
                     node->pad_left,node->pad_top,width,height,!node->multiline);
}

/* Native plugin properties use validated typed values; no JSON, encoded only at the platform boundary from typed values. */
static const LpElementValue *host_plugin_props(HostApp *app,int64_t id){
 LpMirrorNode *m=id<0?NULL:lp_mirror_get(host_mirror(app),(uint32_t)id);
 if(!m||!m->element||strcmp(lp_element_attr(m->element,"kind"),"nativeView"))return NULL;
 return lp_element_native_properties(m->element);
}
static const char *host_plugin_type(HostApp *app,int64_t id){
 LpMirrorNode *m=id<0?NULL:lp_mirror_get(host_mirror(app),(uint32_t)id);
 return m?lp_element_attr(m->element,"viewType"):NULL;
}

/* Semantic drawing reads never inspect user data attributes. */
static const char *host_element_property(HostApp *app, const LpLayoutNode *node, const char *name) {
    if (!app || !node || node->id < 0) return NULL;
    LpMirrorNode *mounted = lp_mirror_get(host_mirror(app), (uint32_t)node->id);
    return mounted ? lp_element_attr(mounted->element, name) : NULL;
}


#include "host/host_svg_img_paint.inc"

/* ==============================================================================================
 * 4. Hybrid Native GTK4 Controls, AT-SPI2 A11y Tree, Frame Pipeline & Gesture Arena
 * ============================================================================================== */

#include "host/host_password_surface.inc"
#include "host/host_native_inputs.inc"
#include "host/host_a11y.inc"
#include "host/host_frame_pipeline.inc"
#ifdef LP_NATIVE_DEV
#include "dev_hmr.inc"
#endif

/* GTK input enumeration distinguishes known capabilities from ambiguous hybrid-primary
 * policy. Missing/unknown backend facts stay absent in the explicit environment mask. */
static uint32_t gtk_media_environment(void) {
    uint32_t env=LP_MEDIA_REQ_SCREEN;
    GtkSettings *settings=gtk_settings_get_default();
    if(settings) {
        GParamSpec *pref=g_object_class_find_property(G_OBJECT_GET_CLASS(settings),"gtk-interface-reduced-motion");
        if(pref && G_IS_PARAM_SPEC_ENUM(pref)) {
            gint value=0;g_object_get(settings,"gtk-interface-reduced-motion",&value,NULL);
            GEnumClass *values=(GEnumClass *)g_type_class_ref(G_PARAM_SPEC_VALUE_TYPE(pref));
            GEnumValue *v=g_enum_get_value(values,value);
            if(v && !strcmp(v->value_nick,"reduce"))env|=LP_MEDIA_REQ_MOTION_REDUCE;
            else if(v && !strcmp(v->value_nick,"no-preference"))env|=LP_MEDIA_REQ_MOTION_NO_PREF;
            g_type_class_unref(values);
        } else {
            /* GTK <4.22: toolkit animation preference is the available platform proxy. */
            gboolean animations=TRUE;g_object_get(settings,"gtk-enable-animations",&animations,NULL);
            env|=animations ? LP_MEDIA_REQ_MOTION_NO_PREF : LP_MEDIA_REQ_MOTION_REDUCE;
        }
    }
    GdkDisplay *display=gdk_display_get_default();
    GdkSeat *seat=display ? gdk_display_get_default_seat(display) : NULL;
    if(!seat)return env;
    bool fine=false,coarse=false,hover=false,pen=false;
    GList *devices=gdk_seat_get_devices(seat,GDK_SEAT_CAPABILITY_ALL_POINTING);
    for(GList *it=devices;it;it=it->next) {
        GdkInputSource source=gdk_device_get_source(GDK_DEVICE(it->data));
        if(source==GDK_SOURCE_TOUCHSCREEN)coarse=true;
        else if(source==GDK_SOURCE_PEN){fine=true;pen=true;}
        else if(source==GDK_SOURCE_MOUSE || source==GDK_SOURCE_TOUCHPAD || source==GDK_SOURCE_TRACKPOINT){fine=true;hover=true;}
    }
    g_list_free(devices);
    if(fine)env|=LP_MEDIA_REQ_ANY_POINTER_FINE;
    if(coarse)env|=LP_MEDIA_REQ_ANY_POINTER_COARSE;
    if(hover)env|=LP_MEDIA_REQ_ANY_HOVER;
    else if((fine || coarse) && !pen)env|=LP_MEDIA_REQ_ANY_HOVER_NONE;
    if(fine && !coarse) {
        env|=LP_MEDIA_REQ_POINTER_FINE;
        if(!pen)env|=LP_MEDIA_REQ_HOVER;
    } else if(coarse && !fine)env|=LP_MEDIA_REQ_POINTER_COARSE | LP_MEDIA_REQ_HOVER_NONE;
    else if(!(gdk_seat_get_capabilities(seat)&GDK_SEAT_CAPABILITY_ALL_POINTING))
        env|=LP_MEDIA_REQ_POINTER_NONE | LP_MEDIA_REQ_ANY_POINTER_NONE | LP_MEDIA_REQ_HOVER_NONE | LP_MEDIA_REQ_ANY_HOVER_NONE;
    return env;
}
static void gtk_refresh_media_environment(HostApp *app) {
    uint32_t env=app->cfg.media_environment_set ? app->cfg.media_environment : gtk_media_environment();
    if(!app->vp.media_environment_set || app->vp.media_environment!=env) {
        lp_viewport_set_media_environment(&app->vp,env);
        host_relayout_and_redraw(app);
    }
}
static void on_gtk_media_settings_changed(GObject *settings,GParamSpec *property,gpointer data) {
    (void)settings;(void)property;gtk_refresh_media_environment((HostApp *)data);
}
static void on_gtk_media_device_changed(GdkSeat *seat,GdkDevice *device,gpointer data) {
    (void)seat;(void)device;gtk_refresh_media_environment((HostApp *)data);
}


#include "host/host_gestures.inc"

/* ==============================================================================================
 * 5. Bootstrap, Scripted Actions & Entry Point
 * ============================================================================================== */



static bool host_label_matches(const char *text,size_t len,const char *needle,int pass) {
    size_t n=strlen(needle);if(!text||!n||len<n)return false;
    if(!pass)return len==n&&!strncasecmp(text,needle,n);
    for(size_t i=0;i<=len-n;i++)if(!memcmp(text+i,needle,n))return true;
    return false;
}
/* Headless actions select subscribed mounted elements by semantic label or text child. */
static const LpLayoutNode *host_find_click_label(HostApp *app,const char *needle) {
    if(!needle||!*needle)return NULL;
    for(int pass=0;pass<2;pass++)for(size_t i=0;i<host_doc(app)->node_count;i++) {
        const LpLayoutNode *node=host_doc(app)->all_nodes[i];
        if(node->id<0||!node->laid_out||lp_layout_used_display(node)==LP_DISP_NONE||!lp_layout_used_visible(node))continue;
        const LpMirrorNode *m=lp_mirror_get(host_mirror(app),(uint32_t)node->id);
        if(!m||!m->enabled||(!m->element||!lp_element_props_subscribed(m->element,LP_EVENT_CLICK)))continue;
        if(host_label_matches(m->label,m->label_len,needle,pass))return node;
        for(size_t j=0;j<m->child_count;j++) {
            const LpMirrorNode *child=lp_mirror_get(host_mirror(app),m->children[j]);
            if(child&&child->kind==LP_NODE_TEXT&&host_label_matches(child->value,child->value_len,needle,pass))return node;
        }
    }
    return NULL;
}

static void cli_action_failed(HostApp *app,const char *message){
    app->terminal=true;
    snprintf(app->terminal_msg,sizeof(app->terminal_msg),"scripted action failed: %s",message);
}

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
    return strdup("/");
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
        if (!host_send_named(app, LP_NAMED_NAVIGATE, nav.data, nav.len)) {
            if (explicit_url) cli_action_failed(app, "navigate refused");
        } else {
            host_process_queued_work(app, flush_timers);
        }
    } else if (explicit_url) {
        cli_action_failed(app, "navigate encoding refused");
    }
    lp_buf_free(&nav);
    free(default_url);
}

static void execute_cli_actions(HostApp *app, bool flush_timers) {
    host_deliver_initial_navigate(app, flush_timers);

    for (size_t i = 0; i < app->cfg.action_count && !app->terminal; i++) {
        const CliAction *act = &app->cfg.actions[i];
        if (act->kind == ACT_RELOAD_MODULE) {
#ifdef LP_NATIVE_DEV
            char error[256]={0};
            if(!host_admit_module(app,act->text,error,sizeof(error))){
                /* Explicit refusal keeps the old generation interactive. */
                fprintf(stderr,"[lakeport-hmr] refused: %s\n",error);
            } else fprintf(stderr,"[lakeport-hmr] admitted reload=%u\n",app->epoch.reload);
#else
            cli_action_failed(app,"native HMR is development-only");
#endif
        } else if (act->kind == ACT_STALE_EPOCH) {
            LpEpoch stale=app->epoch;LpByteBuf bytes;lp_buf_init(&bytes);
            if(!stale.reload)cli_action_failed(app,"no earlier reload epoch");
            else {
                stale.reload--;
                if(!lp_req2_encode_drain(stale,app->next_seq,&bytes) ||
                   host_dispatch_raw(app,bytes.data,bytes.len,false) || app->terminal)
                    cli_action_failed(app,"stale epoch was not refused cleanly");
            }
            lp_buf_free(&bytes);
        } else if (act->kind == ACT_EXPECT_TEXT) {
            bool found=false;
            for(size_t n=0;n<app->mirror.bucket_cap;n++){
                const LpMirrorNode *node=app->mirror.buckets[n];
                if(node && node->kind==LP_NODE_TEXT && node->value && !strcmp(node->value,act->text))found=true;
            }
            if(!found)cli_action_failed(app,"expected exact text node absent");
        } else if (act->kind == ACT_POINTER) {
            host_layout(app);
            on_gtk_motion(NULL, act->pointer_x, act->pointer_y, app);
        } else if (act->kind == ACT_CLICK_SERIAL) {
            if(!host_send_press(app, act->serial))cli_action_failed(app,"click target missing, disabled or refused");
            host_process_queued_work(app, flush_timers);
        } else if (act->kind == ACT_CLICK_TEXT) {
            host_layout(app);
            if(app->terminal)break;
            HOST_READ(app);
            const LpLayoutNode *btn = host_find_click_label(app, act->text);
            if (btn && btn->id >= 0) {
                if(!host_send_press(app, (uint32_t)btn->id))cli_action_failed(app,"label click refused");
                host_process_queued_work(app, flush_timers);
            } else {
                cli_action_failed(app,"click label matched no enabled subscribed element");
                fprintf(stderr, "[lakeport-linux] error: --click-text '%s' matched no enabled subscribed element\n",
                        act->text ? act->text : "");
            }
        } else if (act->kind == ACT_DRAG_DROP) {
            /* Pointer simulation through the same tracker/hit-test path as GtkGestureDrag */
            host_layout(app);
            if(app->terminal)break;
            HOST_READ(app);
            const LpLayoutNode *src = lp_styled_doc_find_by_id(host_doc(app), (int64_t)act->serial);
            const LpLayoutNode *zone = lp_styled_doc_find_by_id(host_doc(app), (int64_t)act->serial2);
            if (!src || !zone || !src->draggable || !zone->drop_target) {
                cli_action_failed(app,"invalid drag source or drop target");
                fprintf(stderr, "[lakeport-linux] error: --drag-drop %u %u: source draggable=%d, zone dropTarget=%d\n",
                        act->serial, act->serial2, src ? (int)src->draggable : -1, zone ? (int)zone->drop_target : -1);
                continue;
            }
            float sx, sy, zx, zy;
            lp_styled_doc_viewport_origin(src, &sx, &sy);
            lp_styled_doc_viewport_origin(zone, &zx, &zy);
            float px = sx + src->width * 0.5f, py = sy + src->height * 0.5f;
            float qx = zx + zone->width * 0.5f, qy = zy + zone->height * 0.5f;
            host_drag_begin_at(app, src, px, py);
            for (int step = 1; step <= 8; step++) {
                float f = (float)step / 8.0f;
                host_drag_motion(app, px + (qx - px) * f, py + (qy - py) * f);
            }
            if (!host_drag_release(app, qx, qy)) {
                cli_action_failed(app,"drop dispatched nothing");
                fprintf(stderr, "[lakeport-linux] error: --drag-drop %u %u: release over (%.1f, %.1f) dispatched nothing\n",
                        act->serial, act->serial2, qx, qy);
            }
        } else if (act->kind == ACT_INPUT_SERIAL) {
            if(!host_send_input(app, act->serial, act->text))cli_action_failed(app,"input target missing, disabled or refused");
            host_process_queued_work(app, flush_timers);
        }
    }
}

#ifdef LP_NATIVE_DEV
#include "dev_watch.inc"
#endif
static void host_cleanup(HostApp *app) {
    app->terminal=true;
#ifdef LP_NATIVE_DEV
    if(app->dev_watch_source){g_source_remove(app->dev_watch_source);app->dev_watch_source=0;}
    if(app->dev_input_source){g_source_remove(app->dev_input_source);app->dev_input_source=0;}
    if(app->dev_loop){g_main_loop_unref(app->dev_loop);app->dev_loop=NULL;}
#endif
    host_cancel_work_timers(app);
    host_smooth_scroll_stop(app);
    host_im_clear_preedit(app);
    if (app->im_context) {
        if (app->drawing_area && GTK_IS_WIDGET(app->drawing_area)) {
            gtk_im_context_set_client_widget(app->im_context, NULL);
        }
        g_clear_object(&app->im_context);
    }
    app->a11y_last_label[0] = '\0';
    plugin_close(app);

    if (app->img_anim_timer_id != 0) {
        g_source_remove(app->img_anim_timer_id);
        app->img_anim_timer_id = 0;
    }

    /* Join any in-flight image decode workers before freeing image cache */
    if (app->img_lock_inited) {
        g_mutex_lock(&app->img_lock);
        for (size_t i = 0; i < app->img_cache_count; i++) {
            if (app->img_cache[i].thread_started) {
                pthread_t th = app->img_cache[i].thread;
                app->img_cache[i].thread_started = false;
                g_mutex_unlock(&app->img_lock);
                pthread_join(th, NULL);
                g_mutex_lock(&app->img_lock);
            }
        }
        g_mutex_unlock(&app->img_lock);
    }

    native_http_cleanup(app);
    native_ws_cleanup(app);

    if (app->runtime_handle) {
        if (host_api(app)->lifecycle(app->runtime_handle) == LP_READY) host_api(app)->dispose(app->runtime_handle);
        host_api(app)->release(app->runtime_handle);
        app->runtime_handle=0;
    }
#ifdef LP_NATIVE_DEV
    app->runtime = NULL;
    host_dev_unload_active_module();
#endif
    lp_native_frame_release(app->frame);
    lp_native_stylesheet_release(app->styles);
    lp_native_engine_release(app->engine);
    free(app->input_scrolls);
    lp_mirror_free(&app->mirror);

    lp_measurer_destroy(app->measurer);

    host_native_inputs_destroy(app);
    host_a11y_destroy(app);

    for (size_t i = 0; i < app->native_view_count; i++) {
        free(app->native_views[i].view_type);
    }
    free(app->native_views);
    app->native_views = NULL;
    app->native_view_count = app->native_view_cap = 0;

    free(app->clipboard_buf);
    for (size_t i = 0; i < app->kv_count; i++) {
        free(app->kv_entries[i].key);
        free(app->kv_entries[i].val);
    }
    free(app->kv_entries);
    for (size_t i = 0; i < app->queued_effect_count; i++) {
        lp_effect_req_free(&app->queued_effects[i]);
    }
    free(app->queued_effects);
    free(app->pending_timers);

    for (size_t i = 0; i < app->img_cache_count; i++) {
        free(app->img_cache[i].key);
        if (app->img_cache[i].iter) g_object_unref(app->img_cache[i].iter);
        if (app->img_cache[i].anim) g_object_unref(app->img_cache[i].anim);
        if (app->img_cache[i].surf) cairo_surface_destroy(app->img_cache[i].surf);
    }
    free(app->img_cache);
    if (app->img_lock_inited) {
        g_mutex_clear(&app->img_lock);
        app->img_lock_inited = false;
    }

    config_free(&app->cfg);
}

#ifndef LAKEPORT_HOST_NO_MAIN
int main(int argc, char **argv) {
    HostApp app;
    memset(&app, 0, sizeof(app));
    app.inter = (LpInteractionState){ -1, -1, -1, -1, -1, NULL, 0, 0 };
    lp_drag_reset(&app.drag);
    

    void (*autolink_fn)(void) = lakeport_autolink_register_plugins;
    if (autolink_fn != NULL) {
        autolink_fn();
    }

    if (!parse_cli(argc, argv, &app.cfg)) {
        fprintf(stderr,"[lakeport-linux] invalid configuration or arguments\n"); config_free(&app.cfg);
        return 2;
    }

    /* Verify the compiled runtime ABI and wire schema before opening an instance. */
    if (lp_glue_abi() != LP_GLUE_ABI || lp_wire_schema() != LP_WIRE_SCHEMA) {
        fprintf(stderr, "[lakeport-linux] fatal: runtime ABI/schema mismatch (%u/%u)\n",
                lp_glue_abi(), lp_wire_schema());
        
        return 1;
    }
    app.runtime_handle=lp_open();
    if (!app.runtime_handle || lp_reserve(app.runtime_handle, 65536, 1048576, 1048576)!=LP_OK) return 1;
    if (lp_in_buf(app.runtime_handle) == 0) {
        fprintf(stderr, "[lakeport-linux] fatal: runtime input allocation is unavailable\n");
        
        return 1;
    }

    int32_t init_rc = lp_init(app.runtime_handle);
    if (init_rc != LP_OK) {
        fprintf(stderr, "[lakeport-linux] fatal: lp_init(app.runtime_handle) failed (%d)\n", init_rc);
        
        return 1;
    }

    app.epoch = app.cfg.epoch;
    app.next_seq = 0u;
    app.pub_cap = app.cfg.public_cap;
    app.held_cap = app.cfg.held_cap;
    if (app.pub_cap < LP_MIN_PUBLIC_CAP || app.pub_cap > LP_MAX_FRAME_BYTES || app.held_cap > LP_MAX_FRAME_BYTES ||
        lp_reserve(app.runtime_handle,lp_in_cap(app.runtime_handle),app.pub_cap,app.held_cap)!=LP_OK) {
        fprintf(stderr,"[lakeport-linux] invalid output capacities or buffer allocation failed\n");
        lp_dispose(app.runtime_handle);lp_release(app.runtime_handle);return 1;
    }

    lp_mirror_init(&app.mirror);

    char *bundle_fonts=config_path(app.cfg.exe_dir,"assets/fonts");
    char *local_fonts=config_path(app.cfg.exe_dir,"fonts");
    if(!bundle_fonts || !local_fonts){free(bundle_fonts);free(local_fonts);host_cleanup(&app);return 1;}
    const LpPangoFontDirectory dirs[]={{bundle_fonts,true},{local_fonts,true}};
    const LpPangoFontConfig font_config={true,dirs,2};
    size_t missing_dirs=0;
    LpPangoStatus font_status=lp_measurer_create(1,1,&font_config,&app.measurer,&missing_dirs);
    free(bundle_fonts); free(local_fonts);
    if(font_status!=LP_PANGO_READY){fprintf(stderr,"font provider: %d\n",font_status);host_cleanup(&app);return 1;}

    LpNativeHostCallbacks callbacks=lp_measurer_pango_callbacks(app.measurer);
    LpNativeError engine_error={0};
    if(lp_native_engine_create(&callbacks,&app.engine,&engine_error)!=LP_NATIVE_READY){fprintf(stderr,"engine: %s\n",engine_error.message);host_cleanup(&app);return 1;}

    /* The packaged stylesheet is required, including an explicitly empty sheet. */
    size_t css_len = 0;
    uint8_t *css_bytes = read_entire_file(app.cfg.css_path, &css_len);
    if (!css_bytes) {
        fprintf(stderr,"[lakeport-linux] required stylesheet is unreadable: %s\n",app.cfg.css_path);
        host_cleanup(&app);return 1;
    }
    if (css_bytes) {
        LpNativeError error={0};
        if(lp_native_stylesheet_parse(css_bytes,css_len,&app.styles,&error)!=LP_NATIVE_READY){
            fprintf(stderr,"stylesheet: %s\n",error.message);free(css_bytes);host_cleanup(&app);return 1;
        }
        free(css_bytes);
    }

    app.vp = (LpViewport){
        .width_px = (float)app.cfg.width,
        .height_px = (float)app.cfg.height,
        .density = 1.0f,
        .font_scale = 1.0f,
        .dark = app.cfg.dark
    };

    /* Headless mode deliberately has no GTK preference/input backend. */
    lp_viewport_set_media_environment(&app.vp,app.cfg.media_environment_set ? app.cfg.media_environment : LP_MEDIA_REQ_SCREEN);

    if (!host_send_initialize(&app)) {
        fprintf(stderr, "[lakeport-linux] fatal: session initialize failed (%s)\n", app.terminal_msg);
        host_cleanup(&app);
        return 1;
    }
    host_process_queued_work(&app, app.cfg.headless && app.cfg.flush_effects);
    execute_cli_actions(&app, app.cfg.headless && app.cfg.flush_effects);
    if (app.terminal) {
        fprintf(stderr, "[lakeport-linux] fatal: startup effects failed (%s)\n", app.terminal_msg);
        host_cleanup(&app);
        return 1;
    }

#ifdef LP_NATIVE_DEV
    if(app.cfg.dev_session){
        host_layout(&app);
        if(!app.terminal)host_dev_session(&app);
        int result=app.terminal?1:0;host_cleanup(&app);return result;
    }
#endif
    /* Mode 1: Deterministic Headless Cairo PNG Render / Smoke Mode (NO gtk_init!) */
    if (app.cfg.headless) {
        host_layout(&app);
        if(app.terminal){host_cleanup(&app);return 1;}
        if (app.cfg.smoke_only || !app.cfg.headless_png) {
            printf("{\"ok\":true,\"status\":2,\"nodes\":%zu}\n", host_doc(&app)->node_count);
            host_cleanup(&app);
            return 0;
        }
        if (app.cfg.has_scroll) {
            host_set_scroll(&app, app.cfg.scroll_node, app.cfg.scroll_x, app.cfg.scroll_y);
            host_layout(&app); /* re-sample animations with final geometry */
            if(app.terminal){host_cleanup(&app);return 1;}
        }

        cairo_surface_t *surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, app.cfg.width, app.cfg.height);
        cairo_t *cr = cairo_create(surf);
        if(!render_scene(&app, cr, app.cfg.width, app.cfg.height)){
            cairo_destroy(cr);cairo_surface_destroy(surf);host_cleanup(&app);return 1;
        }
        cairo_surface_flush(surf);
        if (app.cfg.print_stats) {
            size_t live=0;
            for(size_t i=0;i<host_doc(&app)->node_count;i++)if(host_doc(&app)->all_nodes[i]->visual.mask)live++;
            fprintf(stderr,"[lakeport-linux] stats: nodes=%zu painted=%zu culled=%zu animations{live_overrides=%zu}\n",
                host_doc(&app)->node_count,app.paint_painted,app.paint_culled,live);
        }

        /* Ensure parent directory of output PNG exists */
        char out_dir[PATH_MAX];
        snprintf(out_dir, sizeof(out_dir), "%s", app.cfg.headless_png);
        char *slash = strrchr(out_dir, '/');
        if (slash && slash != out_dir) {
            *slash = '\0';
            ensure_dir_tree(out_dir);
        }

        cairo_status_t st = cairo_surface_write_to_png(surf, app.cfg.headless_png);
        cairo_destroy(cr);
        cairo_surface_destroy(surf);

        if (st != CAIRO_STATUS_SUCCESS) {
            fprintf(stderr, "[lakeport-linux] fatal: cairo_surface_write_to_png(%s) failed: %s\n",
                    app.cfg.headless_png, cairo_status_to_string(st));
            host_cleanup(&app);
            return 1;
        }
        host_cleanup(&app);
        return 0;
    }

    /* Mode 2: Interactive GTK4 Desktop Window */
    app.gtk_app = gtk_application_new(app.cfg.bundle_id, G_APPLICATION_NON_UNIQUE);
    g_signal_connect(app.gtk_app, "activate", G_CALLBACK(on_gtk_activate), &app);
    char *gtk_argv[2] = { argv[0], NULL };
    int rc = g_application_run(G_APPLICATION(app.gtk_app), 1, gtk_argv);
    if(app.terminal)rc=1;
    g_object_unref(app.gtk_app);
    host_cleanup(&app);
    return rc;
}
#endif
