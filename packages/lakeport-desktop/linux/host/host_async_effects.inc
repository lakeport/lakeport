/*
 * Lakeport Desktop (Linux C11) — Async HTTP/SSE/WS Transports, Plugin SDK & Work Timers
 * Included by lakeport_linux_host.c (single-TU compatible).
 */

/* ==============================================================================================
 * 2b. Full Transports (12..14 Async HTTP/1.1 + SSE + Cancel) & Native Plugin Host SDK (16..18)
 * ============================================================================================== */

typedef struct NativeAsyncEvent {
    uint64_t tag;
    uint64_t req_id;
    uint64_t code;
    char    *payload;
    size_t   payload_len;
    bool     is_http;
    bool     redraw_only;
    struct NativeAsyncEvent *next;
} NativeAsyncEvent;

typedef struct NativeHttpReq {
    struct NativeHttpManager *mgr;
    uint64_t                  req_id;
    bool                      is_stream;
    char                     *method;
    char                     *url;
    LpWireHeader             *headers;
    size_t                    header_count;
    char                     *body;
    size_t                    body_len;
    gint                      response_failed;
    char                      exe_dir[PATH_MAX];
    gint                      cancelled;
    gint                      finished;
    GCancellable             *cancel;
    GSocketConnection        *conn;
    pthread_t                 thread;
    bool                      started;
    struct NativeHttpReq     *next;
} NativeHttpReq;

typedef struct NativeHttpManager {
    HostApp          *app;
    GMutex            lock;
    GCond             cond;
    NativeHttpReq    *reqs;
    NativeAsyncEvent *first;
    NativeAsyncEvent *last;
    guint             idle_id;
    guint             fault_poll_id;
    bool              completion_fault;
    bool              stopped;
    /* Only pending HTTP events are charged; plugin events have separate policy. */
    size_t            http_queued_count;
    size_t            http_queued_bytes;
    uint64_t          cancelled_ids[256];
    size_t            cancelled_count;
    bool              admission_closed;
} NativeHttpManager;

typedef struct {
    char                       *plugin_id;
    LakeportPluginInvokeFn      invoke;
    LakeportPluginSubscribeFn   subscribe;
    LakeportPluginUnsubscribeFn unsubscribe;
    void                       *user_data;
} RegisteredPlugin;

typedef struct {
    LakeportPluginCall token;
    HostApp *app;
    uint64_t sub_id, seq;
    bool stream, active;
    LakeportPluginUnsubscribeFn unsubscribe;
    void *user_data;
} ActivePluginSub;

typedef struct {
    char                         *view_type;
    LakeportNativeViewCreateFn    create_widget;
    LakeportNativeViewUpdateFn    update_widget;
    LakeportNativeViewCairoDrawFn draw_cairo;
    void                         *user_data;
} RegisteredNativeView;

static GMutex                g_sdk_lock;
static uint64_t g_next_call = 1; /* Never reset, even by SDK reset. */
static RegisteredPlugin     *g_plugins        = NULL;
static size_t                g_plugin_count   = 0;
static size_t                g_plugin_cap     = 0;
static ActivePluginSub      *g_subs           = NULL;
static size_t                g_sub_count      = 0;
static size_t                g_sub_cap        = 0;
static RegisteredNativeView *g_nviews         = NULL;
static size_t                g_nview_count    = 0;
static size_t                g_nview_cap      = 0;

static NativeHttpManager *native_http_ensure(HostApp *app);
static bool native_http_is_cancelled(NativeHttpManager *m, uint64_t req_id);

/* Lock order: SDK registry -> manager. Never invoke plugin code under either.
 * Callback failure only latches; owner cleanup runs after releasing both. */
static void plugin_close(HostApp *app);
static void native_async_fault(NativeHttpManager *m) {
    g_mutex_lock(&m->lock);
    if (!m->stopped) m->completion_fault = true;
    g_cond_broadcast(&m->cond);
    g_mutex_unlock(&m->lock);
}
static bool native_async_check_fault(HostApp *app) {
    NativeHttpManager *m=app ? app->http : NULL;
    if (!m) return false;
    g_mutex_lock(&m->lock);
    bool fault=m->completion_fault;
    g_mutex_unlock(&m->lock);
    if (!fault) return false;
    app->terminal=true;
    snprintf(app->terminal_msg,sizeof(app->terminal_msg),
             "HostInvariant: async completion resource/admission failure; external outcome unknown");
    plugin_close(app);
    return true;
}
static gboolean native_async_fault_poll(gpointer data) {
    native_async_check_fault(data);
    return G_SOURCE_CONTINUE;
}

static size_t utf8_safe_prefix(const char *s, size_t len, size_t max_bytes) {
    size_t n = len < max_bytes ? len : max_bytes;
    const char *invalid = NULL;
    if (!g_utf8_validate(s, (gssize)n, &invalid)) {
        n = (size_t)(invalid - s);
    }
    return n;
}

/* Detaching transfers one bounded HTTP batch to the single consumer. Generic
 * plugin events retain their independent policy. Tests use this actual handoff. */
static NativeAsyncEvent *native_async_take_events(NativeHttpManager *m) {
    if (!m) return NULL;
    g_mutex_lock(&m->lock);
    NativeAsyncEvent *e = m->first;
    m->first = m->last = NULL;
    m->http_queued_count = m->http_queued_bytes = 0;
    g_cond_broadcast(&m->cond);
    g_mutex_unlock(&m->lock);
    return e;
}

static bool native_async_drain_once(HostApp *app) {
    NativeHttpManager *m = app ? app->http : NULL;
    if (!m) return false;
    bool fault=native_async_check_fault(app);
    NativeAsyncEvent *e = native_async_take_events(m);
    if (!e) return fault;
    bool did_effect = false;
    bool need_redraw = false;
    while (e) {
        NativeAsyncEvent *next = e->next;
        if (e->redraw_only) {
            need_redraw = true;
        } else if (!app->terminal) {
            bool drop = (e->tag == 11u || e->tag == 12u || e->tag == 13u) &&
                        native_http_is_cancelled(m, e->req_id);
            if (!drop) {
                if (!host_send_effect_resp(app,e->tag,e->req_id,e->code,e->payload,e->payload_len)) {
                    app->terminal=true;
                    snprintf(app->terminal_msg,sizeof(app->terminal_msg),"effect response encoding failed");
                }
                did_effect = true;
                need_redraw = true;
            }
        }
        g_free(e->payload);
        g_free(e);
        e = next;
    }
    if (need_redraw && !did_effect && app->drawing_area) {
        gtk_widget_queue_draw(app->drawing_area);
    }
    return did_effect;
}

static gboolean native_async_idle_cb(gpointer data) {
    HostApp *app = (HostApp *)data;
    NativeHttpManager *m = app->http;
    if (m) {
        g_mutex_lock(&m->lock);
        m->idle_id = 0;
        g_mutex_unlock(&m->lock);
    }
    if (native_async_drain_once(app)) {
        host_process_queued_work(app, false);
        host_relayout_and_redraw(app);
    }
    return G_SOURCE_REMOVE;
}

static bool native_http_is_cancelled_locked(NativeHttpManager *m, uint64_t req_id) {
    for (size_t i = 0; i < m->cancelled_count; i++)
        if (m->cancelled_ids[i] == req_id) return true;
    for (NativeHttpReq *r = m->reqs; r; r = r->next)
        if (r->req_id == req_id && g_atomic_int_get(&r->cancelled)) return true;
    return false;
}

static bool native_async_enqueue(HostApp *app, uint64_t tag, uint64_t req_id, uint64_t code,
                                 const char *payload, size_t payload_len, bool redraw_only) {
    if (!app) return false;
    NativeHttpManager *m = native_http_ensure(app);
    if (!m) return false;
    bool is_http = !redraw_only && tag >= 11u && tag <= 14u;
    LpByteBuf admitted={0};
    bool invalid_response=!redraw_only && !lp_codec_encode_effect_resp(tag,req_id,code,payload,payload_len,&admitted);
    lp_buf_free(&admitted);
    NativeHttpReq *failed_req = NULL;
    if (is_http) {
        g_mutex_lock(&m->lock);
        for (NativeHttpReq *r = m->reqs; r; r = r->next) {
            if (r->req_id != req_id) continue;
            if (g_atomic_int_get(&r->response_failed)) { g_mutex_unlock(&m->lock); return false; }
            if (invalid_response) { g_atomic_int_set(&r->response_failed, 1); failed_req = r; }
            break;
        }
        g_mutex_unlock(&m->lock);
    }
    if (invalid_response) {
        const char *reason = payload_len > LP_DATA_MAX_BYTES-64u ? "response_wire_limit" : "invalid_utf8_response";
        payload = tag == 11u ? (payload_len > LP_DATA_MAX_BYTES-64u ? "|response_wire_limit" : "|invalid_utf8_response") : reason;
        payload_len = strlen(payload); tag = is_http ? (tag == 11u ? 11u : 13u) : 17u; code = is_http ? 0 : LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR;
        if (failed_req) g_cancellable_cancel(failed_req->cancel);
    }
#ifdef LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC
    if(!LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC(1))return false;
#endif
    NativeAsyncEvent *e = g_try_new0(NativeAsyncEvent, 1);
    if(!e)return false;
    e->is_http = is_http;
    e->tag = tag;
    e->req_id = req_id;
    e->code = code;
    e->redraw_only = redraw_only;
#ifdef LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC
    if(!LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC(2)){g_free(e);return false;}
#endif
    e->payload = g_try_malloc(payload_len + 1);
    if (!e->payload) { g_free(e); return false; }
    if (payload_len) memcpy(e->payload,payload,payload_len);
    e->payload[payload_len]=0; e->payload_len=payload_len;
    g_mutex_lock(&m->lock);
    /* This path's HTTP events originate on network/file worker threads.
     * The detached consumer batch is bounded separately by the same ceiling. */
    while (is_http && !m->stopped &&
           !native_http_is_cancelled_locked(m, req_id) &&
           (m->http_queued_count >= 64u || payload_len > (2u*LP_DATA_MAX_BYTES) - m->http_queued_bytes)) {
        g_cond_wait(&m->cond, &m->lock);
    }
    if (m->stopped || (is_http && native_http_is_cancelled_locked(m, req_id))) {
        g_mutex_unlock(&m->lock);
        g_free(e->payload);
        g_free(e);
        return false;
    }
    if (is_http) { m->http_queued_count++; m->http_queued_bytes += payload_len; }
    if (m->last) m->last->next = e;
    else m->first = e;
    m->last = e;
    if (!app->cfg.headless && m->idle_id == 0) {
        m->idle_id = g_idle_add(native_async_idle_cb, app);
    }
    g_cond_broadcast(&m->cond);
    g_mutex_unlock(&m->lock);
    return true;
}

static NativeHttpManager *native_http_ensure(HostApp *app) {
    if (!app->http) {
        NativeHttpManager *m = NULL;
#ifdef LAKEPORT_TEST_PLUGIN_MANAGER_ALLOC
        if(LAKEPORT_TEST_PLUGIN_MANAGER_ALLOC())
#endif
        m = g_try_new0(NativeHttpManager, 1);
        if(!m)return NULL;
        m->app = app;
        g_mutex_init(&m->lock);
        g_cond_init(&m->cond);
        app->http = m;
        if(!app->cfg.headless) m->fault_poll_id=g_timeout_add(10,native_async_fault_poll,app);
    }
    return app->http;
}

static bool native_http_is_cancelled(NativeHttpManager *m, uint64_t req_id) {
    if (!m) return false;
    g_mutex_lock(&m->lock);
    bool cancelled = native_http_is_cancelled_locked(m, req_id);
    g_mutex_unlock(&m->lock);
    return cancelled;
}

/* ---- Public C Plugin & Native View SDK Implementation (`lakeport_plugin.h`) ------------------- */

bool lakeport_register_plugin(
    const char                 *plugin_id,
    LakeportPluginInvokeFn      invoke,
    LakeportPluginSubscribeFn   subscribe,
    LakeportPluginUnsubscribeFn unsubscribe,
    void                       *user_data) {
    if (!plugin_id || !*plugin_id) return false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_plugin_count; i++) {
        if (strcmp(g_plugins[i].plugin_id, plugin_id) == 0) {
            g_plugins[i].invoke = invoke;
            g_plugins[i].subscribe = subscribe;
            g_plugins[i].unsubscribe = unsubscribe;
            g_plugins[i].user_data = user_data;
            g_mutex_unlock(&g_sdk_lock);
            return true;
        }
    }
    if (g_plugin_count == g_plugin_cap) {
        size_t nc = g_plugin_cap ? g_plugin_cap * 2 : 8;
        RegisteredPlugin *arr = nc <= SIZE_MAX/sizeof(RegisteredPlugin) ? realloc(g_plugins, nc * sizeof(RegisteredPlugin)) : NULL;
        if (!arr) {
            g_mutex_unlock(&g_sdk_lock);
            return false;
        }
        g_plugins = arr;
        g_plugin_cap = nc;
    }
    char *owned_id=strdup(plugin_id);
    if(!owned_id){g_mutex_unlock(&g_sdk_lock);return false;}
    g_plugins[g_plugin_count++] = (RegisteredPlugin){
        .plugin_id   = owned_id,
        .invoke      = invoke,
        .subscribe   = subscribe,
        .unsubscribe = unsubscribe,
        .user_data   = user_data
    };
    g_mutex_unlock(&g_sdk_lock);
    return true;
}

/* The SDK lock pins the owning app through enqueue; close takes the same lock
 * before releasing any app storage. Tokens carry no dereferenceable pointers. */
static bool plugin_complete(LakeportPluginCall token, uint64_t tag, uint64_t code,
                            const char *payload, size_t len) {
    if ((!payload && len) || len > G_MAXSSIZE) return false;
    bool ok = false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i=0;i<g_sub_count;i++) {
        ActivePluginSub *c=&g_subs[i];
        if(c->token!=token || !c->active) continue;
        if((tag==16u && c->stream) || (tag==18u && !c->stream) ||
           (tag==18u && c->seq==UINT64_MAX)) break;
        g_mutex_lock(&c->app->http->lock);
        bool fault=c->app->http->completion_fault || c->app->http->stopped;
        g_mutex_unlock(&c->app->http->lock);
        if(fault)break;
        LpByteBuf checked={0};
        bool valid=lp_codec_encode_effect_resp(tag,c->sub_id,tag==18u?c->seq:code,payload?payload:"",len,&checked);
        lp_buf_free(&checked);
        if(!valid){native_async_fault(c->app->http);break;}
        ok=native_async_enqueue(c->app,tag,c->sub_id,tag==18u?c->seq:code,
                                payload?payload:"",len,false);
        if(!ok) native_async_fault(c->app->http);
        if(ok) { if(tag==18u)c->seq++; else {g_subs[i]=g_subs[--g_sub_count];} }
        break;
    }
    g_mutex_unlock(&g_sdk_lock);
    return ok;
}
bool lakeport_plugin_resolve(LakeportPluginCall call, const char *payload, size_t len) {
    return plugin_complete(call,16u,0,payload,len);
}
bool lakeport_plugin_reject(LakeportPluginCall call, LakeportPluginErrorCode code, const char *payload, size_t len) {
    if(code<0 || code>LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR) return false;
    return plugin_complete(call,17u,(uint64_t)code,payload,len);
}
bool lakeport_plugin_emit_event(LakeportPluginCall call, const char *payload, size_t len) {
    return plugin_complete(call,18u,0,payload,len);
}

static void plugin_close(HostApp *app) {
    /* Invalidate under lock before calling cancellation code outside it. */
    for (;;) {
        LakeportPluginUnsubscribeFn fn=NULL; void *ud=NULL; LakeportPluginCall token=0;
        g_mutex_lock(&g_sdk_lock);
        for(size_t i=0;i<g_sub_count;i++) if(g_subs[i].app==app) {
            ActivePluginSub c=g_subs[i];
            g_subs[i]=g_subs[--g_sub_count];
            if(c.active && c.stream){fn=c.unsubscribe;ud=c.user_data;token=c.token;}
            break;
        }
        bool remaining=false;
        for(size_t i=0;i<g_sub_count;i++) if(g_subs[i].app==app) remaining=true;
        g_mutex_unlock(&g_sdk_lock);
        if(fn)fn(token,ud);
        if(!remaining)break;
    }
}

bool lakeport_register_native_view(
    const char                   *view_type,
    LakeportNativeViewCreateFn    create_widget,
    LakeportNativeViewUpdateFn    update_widget,
    LakeportNativeViewCairoDrawFn draw_cairo,
    void                         *user_data) {
    if (!view_type || !*view_type) return false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_nview_count; i++) {
        if (strcmp(g_nviews[i].view_type, view_type) == 0) {
            g_nviews[i].create_widget = create_widget;
            g_nviews[i].update_widget = update_widget;
            g_nviews[i].draw_cairo = draw_cairo;
            g_nviews[i].user_data = user_data;
            g_mutex_unlock(&g_sdk_lock);
            return true;
        }
    }
    if (g_nview_count == g_nview_cap) {
        size_t nc = g_nview_cap ? g_nview_cap * 2 : 8;
        RegisteredNativeView *arr = realloc(g_nviews, nc * sizeof(RegisteredNativeView));
        if (!arr) {
            g_mutex_unlock(&g_sdk_lock);
            return false;
        }
        g_nviews = arr;
        g_nview_cap = nc;
    }
    g_nviews[g_nview_count++] = (RegisteredNativeView){
        .view_type     = strdup(view_type),
        .create_widget = create_widget,
        .update_widget = update_widget,
        .draw_cairo    = draw_cairo,
        .user_data     = user_data
    };
    g_mutex_unlock(&g_sdk_lock);
    return true;
}

bool lakeport_has_native_view(const char *view_type) {
    if (!view_type || !*view_type) return false;
    bool found = false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_nview_count; i++) {
        if (strcmp(g_nviews[i].view_type, view_type) == 0) {
            found = true;
            break;
        }
    }
    g_mutex_unlock(&g_sdk_lock);
    return found;
}

static bool lookup_native_view_entry(const char *view_type, RegisteredNativeView *out) {
    if (!view_type || !*view_type) return false;
    bool found = false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_nview_count; i++) {
        if (strcmp(g_nviews[i].view_type, view_type) == 0) {
            *out = g_nviews[i];
            found = true;
            break;
        }
    }
    g_mutex_unlock(&g_sdk_lock);
    return found;
}

void lakeport_clear_registered_plugins(void) {
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_plugin_count; i++) free(g_plugins[i].plugin_id);
    free(g_plugins);
    g_plugins = NULL;
    g_plugin_count = g_plugin_cap = 0;
    free(g_subs);
    g_subs = NULL;
    g_sub_count = g_sub_cap = 0;
    for (size_t i = 0; i < g_nview_count; i++) free(g_nviews[i].view_type);
    free(g_nviews);
    g_nviews = NULL;
    g_nview_count = g_nview_cap = 0;
    g_mutex_unlock(&g_sdk_lock);
}

/* Admission failures must either reach the consumer or make the host failure explicit. */
static bool plugin_send_refusal(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *message,size_t len){
    bool ok=host_send_effect_resp(app,tag,id,code,message,len);
    if(!ok){app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"plugin refusal delivery failed");}
    return ok;
}
static void execute_plugin_effect(HostApp *app, const LpEffectReq *r) {
    if(native_async_check_fault(app) || app->terminal)return;
    if (r->op_tag == 18u) {
        if(!r->arg_lengths_known || !r->arg1 || !r->arg1_len || memchr(r->arg1,0,r->arg1_len)) return;
        uint64_t sub_id=0;
        for(size_t j=0;j<r->arg1_len;j++){
            unsigned digit=(unsigned char)r->arg1[j]-'0';
            if(digit>9 || sub_id>(UINT64_MAX-digit)/10)return;
            sub_id=sub_id*10+digit;
        }
        LakeportPluginUnsubscribeFn unsub_fn = NULL;
        void *ud = NULL;
        g_mutex_lock(&g_sdk_lock);
        LakeportPluginCall token=0;
        for (size_t i=0;i<g_sub_count;i++) {
            ActivePluginSub *c=&g_subs[i];
            if(c->app==app && c->stream && c->sub_id==sub_id && c->active) {
                token=c->token; unsub_fn=c->unsubscribe;ud=c->user_data;g_subs[i]=g_subs[--g_sub_count];break;
            }
        }
        g_mutex_unlock(&g_sdk_lock);
        if(unsub_fn)unsub_fn(token,ud);
        return;
    }

    if(!r->arg_lengths_known || (r->arg1_len&&!r->arg1) || (r->arg2_len&&!r->arg2) || r->arg1_len>LP_DATA_MAX_BYTES || r->arg2_len>LP_DATA_MAX_BYTES || memchr(r->arg1?r->arg1:"",0,r->arg1_len)){
        const char *reason="INVALID_ARGS: plugin identifier span";
        plugin_send_refusal(app,17u,r->req_id,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,reason,strlen(reason));return;
    }
    char *plugin_id = NULL, *target = NULL;
    char *identifier=NULL;
#ifdef LAKEPORT_TEST_PLUGIN_IDENTIFIER_ALLOC
    if(LAKEPORT_TEST_PLUGIN_IDENTIFIER_ALLOC())
#endif
    identifier=g_try_malloc(r->arg1_len+1);
    if(!identifier){plugin_send_refusal(app,17u,r->req_id,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"PLUGIN_ALLOCATION_FAILED",24);return;}
    memcpy(identifier,r->arg1?r->arg1:"",r->arg1_len);identifier[r->arg1_len]=0;
    bool unpacked=lp_wire_unpack_pair(identifier,&plugin_id,&target);g_free(identifier);
    if (!unpacked) {
        plugin_send_refusal(app, 17u, r->req_id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "INVALID_ARGS: malformed plugin wire pair", strlen("INVALID_ARGS: malformed plugin wire pair"));
        return;
    }
    RegisteredPlugin entry = {0};
    bool found = false;
    g_mutex_lock(&g_sdk_lock);
    for (size_t i = 0; i < g_plugin_count; i++) {
        if (strcmp(g_plugins[i].plugin_id, plugin_id) == 0) {
            entry = g_plugins[i];
            found = true;
            break;
        }
    }
    LakeportPluginCall token=0;
    if(found && ((r->op_tag==16u && entry.invoke)||(r->op_tag==17u && entry.subscribe)) && g_next_call) {
        if(g_sub_count==g_sub_cap) {
            size_t nc=g_sub_cap?g_sub_cap*2:8;
            ActivePluginSub *arr=NULL;
#ifdef LAKEPORT_TEST_PLUGIN_REGISTRY_ALLOC
            if(LAKEPORT_TEST_PLUGIN_REGISTRY_ALLOC())
#endif
            arr=nc<=SIZE_MAX/sizeof(*arr)?realloc(g_subs,nc*sizeof(*arr)):NULL;
            if(arr){g_subs=arr;g_sub_cap=nc;}
        }
        if(g_sub_count<g_sub_cap && native_http_ensure(app)) {
            token=g_next_call++;
            g_subs[g_sub_count++]=(ActivePluginSub){.token=token,.app=app,.sub_id=r->req_id,
                .stream=r->op_tag==17u,.active=true,.unsubscribe=entry.unsubscribe,.user_data=entry.user_data};

        }
    }
    g_mutex_unlock(&g_sdk_lock);

    if (found && ((r->op_tag==16u && entry.invoke)||(r->op_tag==17u && entry.subscribe)) && !token) {
        plugin_send_refusal(app,17u,r->req_id,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"PLUGIN_CALL_EXHAUSTED",21);
    } else if (!found) {
        char msg[512];
        snprintf(msg, sizeof(msg), "UNSUPPORTED_PLATFORM: %s", plugin_id);
        plugin_send_refusal(app, 17u, r->req_id, LAKEPORT_PLUGIN_ERR_UNSUPPORTED_PLATFORM, msg, strlen(msg));
    } else if (r->op_tag == 16u) {
        if (!entry.invoke) {
            plugin_send_refusal(app, 17u, r->req_id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "NOT_IMPLEMENTED", strlen("NOT_IMPLEMENTED"));
        } else {
            entry.invoke(token, target, r->arg2 ? r->arg2 : "", r->arg2_len, entry.user_data);
        }
    } else if (r->op_tag == 17u) {
        if (!entry.subscribe) {
            plugin_send_refusal(app, 17u, r->req_id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "NOT_IMPLEMENTED", strlen("NOT_IMPLEMENTED"));
        } else {
            entry.subscribe(token, target, r->arg2 ? r->arg2 : "", r->arg2_len, entry.user_data);
        }
    }
    free(plugin_id);
    free(target);
}

/* ---- GIO HTTP/1.1 Socket Reader & Streaming SSE / Chunked Client ----------------------------- */

#include "native_http_framing.h"
#include "native_http_request_codec.h"


static bool native_http_request_metadata(const char *method,const LpWireHeader *headers,size_t count,size_t body_length) {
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

typedef struct {
    GInputStream *in;
    GCancellable *cancel;
    uint8_t       buf[8192];
    size_t        pos;
    size_t        len;
} GioBufReader;

static gssize gio_br_fill(GioBufReader *br, GError **err) {
    if (br->pos < br->len) return (gssize)(br->len - br->pos);
    br->pos = br->len = 0;
    gssize n = g_input_stream_read(br->in, br->buf, sizeof(br->buf), br->cancel, err);
    if (n > 0) br->len = (size_t)n;
    return n;
}

static gssize gio_br_read_some(GioBufReader *br, uint8_t *dst, size_t max_len, GError **err) {
    if (max_len == 0) return 0;
    if (br->pos < br->len) {
        size_t avail = br->len - br->pos;
        size_t take = avail < max_len ? avail : max_len;
        memcpy(dst, br->buf + br->pos, take);
        br->pos += take;
        return (gssize)take;
    }
    return g_input_stream_read(br->in, dst, max_len, br->cancel, err);
}

static bool gio_br_read_line(GioBufReader *br, GString *line, size_t max_len, GError **err) {
    g_string_set_size(line, 0);
    while (line->len < max_len) {
        if (br->pos >= br->len) {
            gssize n = gio_br_fill(br, err);
            if (n <= 0) return false;
        }
        uint8_t c = br->buf[br->pos++];
        g_string_append_c(line, (char)c);
        if (c == '\n') return true;
    }
    return false;
}

typedef struct {
    NativeHttpReq *req;
    bool           is_sse;
    uint64_t       seq;
    GString       *acc;
    bool           prev_cr;
} StreamFramer;

static size_t utf8_complete_len(const char *s, size_t len) {
    if (len == 0) return 0;
    /* Hold back 1..3 trailing bytes of an incomplete multi-byte UTF-8 sequence */
    size_t back = 0;
    while (back < 3 && back < len && (((unsigned char)s[len - 1 - back] & 0xC0u) == 0x80u)) {
        back++;
    }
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

static void stream_framer_emit_chunk(StreamFramer *sf, const char *data, size_t len) {
    if (g_atomic_int_get(&sf->req->cancelled) != 0) return;
    size_t off = 0;
    do {
        size_t rem = len - off;
        size_t take = rem > 48000u ? utf8_safe_prefix(data + off, rem, 48000u) : rem;
        if (take == 0 && rem > 0) take = 1;
        native_async_enqueue(sf->req->mgr->app, 12u, sf->req->req_id, sf->seq++, data + off, take, false);
        off += take;
    } while (off < len && g_atomic_int_get(&sf->req->cancelled) == 0);
}

/* Legacy stream text records have an explicit frame budget. No unbounded
 * delimiter-free SSE accumulation, and no successful partial record on failure. */
static void stream_framer_fail(StreamFramer *sf) {
    if (g_atomic_int_get(&sf->req->response_failed)) return;
    native_async_enqueue(sf->req->mgr->app, 13u, sf->req->req_id, 0u,
                         "sse_frame_limit", 15u, false);
    g_atomic_int_set(&sf->req->response_failed, 1);
    g_cancellable_cancel(sf->req->cancel);
    g_string_set_size(sf->acc, 0);
}

static void stream_framer_feed(StreamFramer *sf, const uint8_t *chunk, size_t len) {
    if (!len || g_atomic_int_get(&sf->req->cancelled) ||
        g_atomic_int_get(&sf->req->response_failed)) return;
    if (sf->is_sse) {
        for (size_t i = 0; i < len; i++) {
            char c = (char)chunk[i];
            if (sf->prev_cr) { sf->prev_cr = false; if (c == '\n') continue; }
            if (c == '\r') { c = '\n'; sf->prev_cr = true; }
            g_string_append_c(sf->acc, c);
            size_t n = sf->acc->len;
            if (n >= 2 && sf->acc->str[n-2] == '\n' && c == '\n') {
                if (n > 2) stream_framer_emit_chunk(sf, sf->acc->str, n-2);
                g_string_set_size(sf->acc, 0);
            } else if (n > LP_DATA_MAX_BYTES+1u) { stream_framer_fail(sf); return; }
            if (g_atomic_int_get(&sf->req->cancelled) ||
                g_atomic_int_get(&sf->req->response_failed)) return;
        }
    } else {
        g_string_append_len(sf->acc, (const char *)chunk, (gssize)len);
        size_t ready = utf8_complete_len(sf->acc->str, sf->acc->len);
        if (ready) { stream_framer_emit_chunk(sf, sf->acc->str, ready); g_string_erase(sf->acc, 0, (gssize)ready); }
    }
}

static void stream_framer_finish(StreamFramer *sf) {
    if (g_atomic_int_get(&sf->req->cancelled) ||
        g_atomic_int_get(&sf->req->response_failed)) return;
    if (sf->is_sse) {
        while (sf->acc->len && sf->acc->str[sf->acc->len-1] == '\n') g_string_truncate(sf->acc, sf->acc->len-1);
        if (sf->acc->len > LP_DATA_MAX_BYTES) { stream_framer_fail(sf); return; }
    }
    if (sf->acc->len) stream_framer_emit_chunk(sf, sf->acc->str, sf->acc->len);
    g_string_set_size(sf->acc, 0);
}

/* Redirect stripping is sticky: a chain returning to its first origin must not
 * restore credentials already removed on an earlier cross-origin hop. */
static bool http_redirect_header_allowed(const char *key,bool crossed_origin,bool dropped_body) {
    if(crossed_origin && (!g_ascii_strcasecmp(key,"Authorization") ||
        !g_ascii_strcasecmp(key,"Proxy-Authorization") || !g_ascii_strcasecmp(key,"Cookie") ||
        !g_ascii_strcasecmp(key,"Host")))return false;
    if(dropped_body && (!g_ascii_strcasecmp(key,"Content-Encoding") ||
        !g_ascii_strcasecmp(key,"Content-Language") || !g_ascii_strcasecmp(key,"Content-Location") ||
        !g_ascii_strcasecmp(key,"Content-Type") || !g_ascii_strcasecmp(key,"Content-Length") ||
        !g_ascii_strcasecmp(key,"Digest") || !g_ascii_strcasecmp(key,"Last-Modified")))return false;
    return true;
}
static bool header_list_has(const LpWireHeader *hs,size_t count,const char *name,
                            bool crossed_origin,bool dropped_body) {
    for(size_t i=0;i<count;i++)if(hs[i].key && !g_ascii_strcasecmp(hs[i].key,name) &&
        http_redirect_header_allowed(hs[i].key,crossed_origin,dropped_body))return true;
    return false;
}
static int http_uri_port(GUri *uri) {
    int port=g_uri_get_port(uri);
    return port<0 ? (!g_ascii_strcasecmp(g_uri_get_scheme(uri),"https")?443:80) : port;
}
static bool http_same_origin(GUri *a,GUri *b) {
    return !g_ascii_strcasecmp(g_uri_get_scheme(a),g_uri_get_scheme(b)) &&
        !g_ascii_strcasecmp(g_uri_get_host(a),g_uri_get_host(b)) && http_uri_port(a)==http_uri_port(b);
}

/* Performs an HTTP/1.1 exchange via GIO GSocketClient (also used for async http(s) <img> fetches).
 * If `sf != NULL`, streams body chunks incrementally to `sf`; otherwise accumulates into `out_body`. */
static bool gio_http_exchange_limited(
    const char         *method_in,
    const char         *url_in,
    const LpWireHeader *req_hdrs,
    size_t              req_hdr_count,
    const uint8_t      *req_body,
    size_t              req_body_len,
    NativeHttpReq      *owner_req,
    StreamFramer       *sf,
    size_t              max_body_bytes,
    uint64_t           *out_status,
    LpWireHeader      **out_hdrs,
    size_t             *out_hdr_count,
    uint8_t           **out_body,
    size_t             *out_body_len,
    char               *err_buf,
    size_t              err_cap) {
    *out_status = 0;
    if (out_hdrs) *out_hdrs = NULL;
    if (out_hdr_count) *out_hdr_count = 0;
    if (out_body) *out_body = NULL;
    if (out_body_len) *out_body_len = 0;
    if (err_buf && err_cap) err_buf[0] = '\0';

    if(!native_http_request_metadata((method_in&&*method_in)?method_in:"GET",req_hdrs,req_hdr_count,req_body_len)){
        if(err_buf&&err_cap)snprintf(err_buf,err_cap,"invalid_http_request_metadata");
        return false;
    }
    char *cur_url = g_strdup(url_in ? url_in : "");
    char *cur_method = g_strdup((method_in && *method_in) ? method_in : "GET");
    const uint8_t *cur_body = req_body;
    size_t cur_body_len = req_body_len;
    bool crossed_origin=false,dropped_body=false;

    for (int redir = 0; redir <= 5; redir++) {
        if (owner_req && g_atomic_int_get(&owner_req->cancelled) != 0) {
            if (err_buf && err_cap) snprintf(err_buf, err_cap, "cancelled");
            g_free(cur_url);
            g_free(cur_method);
            return false;
        }
        GUri *uri = g_uri_parse(cur_url, G_URI_FLAGS_ENCODED, NULL);
        if (!uri) uri = g_uri_parse(cur_url, G_URI_FLAGS_NONE, NULL);
        if (!uri) {
            if (err_buf && err_cap) snprintf(err_buf, err_cap, "invalid_url");
            g_free(cur_url);
            g_free(cur_method);
            return false;
        }
        const char *scheme = g_uri_get_scheme(uri);
        const char *host = g_uri_get_host(uri);
        bool tls = scheme && g_ascii_strcasecmp(scheme, "https") == 0;
        if (!host || !*host || !scheme || (!tls && g_ascii_strcasecmp(scheme, "http") != 0)) {
            g_uri_unref(uri);
            if (err_buf && err_cap) snprintf(err_buf, err_cap, "unsupported_scheme");
            g_free(cur_url);
            g_free(cur_method);
            return false;
        }
        int port = g_uri_get_port(uri);
        int def_port = tls ? 443 : 80;
        if (port <= 0) port = def_port;

        GCancellable *cancel = owner_req ? owner_req->cancel : NULL;
        GSocketClient *client = g_socket_client_new();
        g_socket_client_set_tls(client, tls);
        g_socket_client_set_timeout(client, 15);
        GError *gerr = NULL;
        GSocketConnection *conn = g_socket_client_connect_to_host(client, host, (guint16)port, cancel, &gerr);
        g_object_unref(client);
        if (!conn) {
            if (err_buf && err_cap) snprintf(err_buf, err_cap, "%s", (gerr && gerr->message) ? gerr->message : "connect_failed");
            if (gerr) g_error_free(gerr);
            g_uri_unref(uri);
            g_free(cur_url);
            g_free(cur_method);
            return false;
        }
        if (sf) {
            /* Allow long-lived SSE streams without idle socket timeout; cancellation uses GCancellable + shutdown */
            GSocket *sock = g_socket_connection_get_socket(conn);
            if (sock) g_socket_set_timeout(sock, 0);
        }
        if (owner_req) {
            g_mutex_lock(&owner_req->mgr->lock);
            if (owner_req->conn) g_object_unref(owner_req->conn);
            owner_req->conn = g_object_ref(conn);
            bool already_cancelled = g_atomic_int_get(&owner_req->cancelled) != 0;
            g_mutex_unlock(&owner_req->mgr->lock);
            if (already_cancelled) {
                g_io_stream_close(G_IO_STREAM(conn), NULL, NULL);
                g_object_unref(conn);
                g_uri_unref(uri);
                g_free(cur_url);
                g_free(cur_method);
                if (err_buf && err_cap) snprintf(err_buf, err_cap, "cancelled");
                return false;
            }
        }

        const char *path = g_uri_get_path(uri);
        const char *query = g_uri_get_query(uri);
        GString *req_str = g_string_sized_new(512);
        g_string_append_printf(req_str, "%s %s%s%s HTTP/1.1\r\n",
                               cur_method,
                               (path && *path) ? path : "/",
                               (query && *query) ? "?" : "",
                               (query && *query) ? query : "");
        if (!header_list_has(req_hdrs, req_hdr_count, "Host",crossed_origin,dropped_body)) {
            if (port != def_port) g_string_append_printf(req_str, "Host: %s:%d\r\n", host, port);
            else g_string_append_printf(req_str, "Host: %s\r\n", host);
        }
        if (!header_list_has(req_hdrs, req_hdr_count, "Connection",crossed_origin,dropped_body)) {
            g_string_append(req_str, "Connection: close\r\n");
        }
        if (!header_list_has(req_hdrs, req_hdr_count, "Accept-Encoding",crossed_origin,dropped_body)) {
            g_string_append(req_str, "Accept-Encoding: identity\r\n");
        }
        if (!header_list_has(req_hdrs, req_hdr_count, "User-Agent",crossed_origin,dropped_body)) {
            g_string_append(req_str, "User-Agent: Lakeport-Desktop-Linux/1\r\n");
        }
        bool send_cl = cur_body_len > 0 ||
                       g_ascii_strcasecmp(cur_method, "POST") == 0 ||
                       g_ascii_strcasecmp(cur_method, "PUT") == 0 ||
                       g_ascii_strcasecmp(cur_method, "PATCH") == 0;
        if (send_cl || header_list_has(req_hdrs, req_hdr_count, "Content-Length",crossed_origin,dropped_body)) {
            g_string_append_printf(req_str, "Content-Length: %zu\r\n", cur_body_len);
        }
        for (size_t i = 0; i < req_hdr_count; i++) {
            const char *hk = req_hdrs[i].key ? req_hdrs[i].key : "";
            const char *hv = req_hdrs[i].val ? req_hdrs[i].val : "";
            if(!http_redirect_header_allowed(hk,crossed_origin,dropped_body) || g_ascii_strcasecmp(hk,"Content-Length")==0)continue; /* serialize the actual current body once, including after redirect rewrite */
            g_string_append_printf(req_str, "%s: %s\r\n", hk, hv);
        }
        g_string_append(req_str, "\r\n");

        GOutputStream *out_st = g_io_stream_get_output_stream(G_IO_STREAM(conn));
        bool wrote = g_output_stream_write_all(out_st, req_str->str, req_str->len, NULL, cancel, &gerr);
        g_string_free(req_str, TRUE);
        if (wrote && cur_body_len > 0) {
            wrote = g_output_stream_write_all(out_st, cur_body, cur_body_len, NULL, cancel, &gerr);
        }
        if (!wrote) {
            if (err_buf && err_cap) snprintf(err_buf, err_cap, "%s", (gerr && gerr->message) ? gerr->message : "write_failed");
            if (gerr) g_error_free(gerr);
            g_io_stream_close(G_IO_STREAM(conn), NULL, NULL);
            g_object_unref(conn);
            g_uri_unref(uri);
            g_free(cur_url);
            g_free(cur_method);
            return false;
        }

        GioBufReader br = {
            .in = g_io_stream_get_input_stream(G_IO_STREAM(conn)),
            .cancel = cancel,
            .pos = 0,
            .len = 0
        };
        GString *line = g_string_sized_new(256);
        uint64_t status = 0, content_len = 0;
        LpWireHeader *rh = NULL;
        size_t rh_count = 0, rh_cap = 0;
        size_t header_bytes = 0, header_fields = 0;
        unsigned interim_count = 0;
        bool is_chunked = false, has_cl = false, is_sse = false;
        char *location = NULL;
        const char *header_error = "invalid_http_headers";
        for (;;) {
            size_t text_len = 0;
            if (!gio_br_read_line(&br,line,16384u,&gerr) ||
                !lp_http1_line(line->str,line->len,&text_len)) {header_error="header_eof_or_limit";goto headers_failed;}
            if (line->len > 32768u-header_bytes) {header_error="response_header_limit";goto headers_failed;}
            header_bytes += line->len;
            if (!lp_http1_status(line->str,text_len,&status)) {header_error="invalid_http_status";goto headers_failed;}
            bool interim = status < 200u;
            if (status==101u) {header_error="unsupported_http_upgrade";goto headers_failed;}
            if (interim && ++interim_count > 16u) {header_error="interim_response_limit";goto headers_failed;}
            for (;;) {
                if (!gio_br_read_line(&br,line,32768u,&gerr) ||
                    !lp_http1_line(line->str,line->len,&text_len)) {header_error="header_eof_or_limit";goto headers_failed;}
                if (line->len > 32768u-header_bytes) {header_error="response_header_limit";goto headers_failed;}
                header_bytes += line->len;
                if (!text_len) break;
                if (++header_fields > 128u) {header_error="response_header_limit";goto headers_failed;}
                size_t colon=0;
                if (!lp_http1_field(line->str,text_len,&colon)) goto headers_failed;
                size_t first=colon+1,last=text_len;
                while(first<last && (line->str[first]==' '||line->str[first]=='\t'))first++;
                while(last>first && (line->str[last-1]==' '||line->str[last-1]=='\t'))last--;
                if(!lp_utf8_valid((const uint8_t *)line->str+first,last-first)){header_error="invalid_utf8_headers";goto headers_failed;}
                if(interim) continue;
                char *k=malloc(colon+1),*v=malloc(last-first+1);
                if(!k||!v){free(k);free(v);header_error="out_of_memory";goto headers_failed;}
                memcpy(k,line->str,colon);k[colon]=0;memcpy(v,line->str+first,last-first);v[last-first]=0;
                if(rh_count==rh_cap) {
                    size_t next=rh_cap?rh_cap*2u:16u;
                    LpWireHeader *grown=realloc(rh,next*sizeof(*rh));
                    if(!grown){free(k);free(v);header_error="out_of_memory";goto headers_failed;}
                    rh=grown;rh_cap=next;
                }
                rh[rh_count++]=(LpWireHeader){k,v};
                if(g_ascii_strcasecmp(k,"Transfer-Encoding")==0) {
                    if(is_chunked || g_ascii_strcasecmp(v,"chunked")) {header_error="unsupported_transfer_encoding";goto headers_failed;}
                    is_chunked=true;
                } else if(g_ascii_strcasecmp(k,"Content-Length")==0) {
                    uint64_t parsed=0;
                    if(!lp_http1_decimal(v,last-first,&parsed) || (has_cl && parsed!=content_len)) {header_error="invalid_content_length";goto headers_failed;}
                    content_len=parsed;has_cl=true;
                } else if(g_ascii_strcasecmp(k,"Content-Type")==0) {
                    char *lower=g_ascii_strdown(v,-1);is_sse=strstr(lower,"text/event-stream")!=NULL;g_free(lower);
                } else if(g_ascii_strcasecmp(k,"Location")==0 && !location) location=strdup(v);
            }
            if(!interim)break;
        }
        if(is_chunked && has_cl){header_error="ambiguous_transfer_length";goto headers_failed;}

        if ((status == 301 || status == 302 || status == 303 || status == 307 || status == 308) &&
            location && *location) {
            if(redir==5){header_error="too_many_redirects";goto headers_failed;}
            GUri *next_uri=g_uri_parse_relative(uri,location,G_URI_FLAGS_ENCODED,NULL);
            const char *next_scheme=next_uri?g_uri_get_scheme(next_uri):NULL;
            const char *next_host=next_uri?g_uri_get_host(next_uri):NULL;
            if(!next_uri || !next_scheme || !next_host || !*next_host ||
               (g_ascii_strcasecmp(next_scheme,"http") && g_ascii_strcasecmp(next_scheme,"https")) ||
               g_uri_get_userinfo(next_uri)!=NULL ||
               (tls && !g_ascii_strcasecmp(next_scheme,"http"))) {
                if(next_uri)g_uri_unref(next_uri);
                header_error="invalid_or_disallowed_redirect";goto headers_failed;
            }
            crossed_origin=crossed_origin || !http_same_origin(uri,next_uri);
            char *next_url=g_uri_to_string(next_uri);g_uri_unref(next_uri);
            if(!next_url){header_error="out_of_memory";goto headers_failed;}
            g_free(location);
            lp_wire_free_headers(rh, rh_count);
            g_string_free(line, TRUE);
            g_io_stream_close(G_IO_STREAM(conn), NULL, NULL);
            g_object_unref(conn);
            g_uri_unref(uri);
            g_free(cur_url);
            cur_url = next_url;
            if ((status == 303 && g_ascii_strcasecmp(cur_method,"GET") && g_ascii_strcasecmp(cur_method,"HEAD")) ||
                ((status == 301 || status == 302) && !g_ascii_strcasecmp(cur_method,"POST"))) {
                g_free(cur_method);
                cur_method = g_strdup("GET");
                cur_body = NULL;
                cur_body_len = 0;
                dropped_body = true;
            }
            continue;
        }
        g_free(location);
        g_uri_unref(uri);

        if (sf) sf->is_sse = is_sse;
        GByteArray *body_acc = sf ? NULL : g_byte_array_sized_new(4096);
        bool body_ok = true, body_exceeded = false;
        const char *body_error = "stream_read_error";
        bool no_body = (g_ascii_strcasecmp(cur_method, "HEAD") == 0) ||
                       status == 204 || status == 304 || (status >= 100 && status < 200);

        if (!no_body) {
            uint8_t chunk[4096];
            if (is_chunked) {
                for (;;) {
                    if (!gio_br_read_line(&br, line, 1024u, &gerr)) { body_ok = false; break; }
                    size_t chunk_line_len=0;uint64_t csz=0;
                    if(!lp_http1_line(line->str,line->len,&chunk_line_len) ||
                       !lp_http1_chunk(line->str,chunk_line_len,&csz)) {body_ok=false;body_error="invalid_chunk_size";break;}
                    if(csz==0) {
                        size_t trailer_bytes=0,trailer_count=0;bool ended=false;
                        while(gio_br_read_line(&br,line,32768u,&gerr)) {
                            size_t n=0,colon=0;
                            if(!lp_http1_line(line->str,line->len,&n) || line->len>32768u-trailer_bytes){body_error="invalid_or_large_trailer";break;}
                            trailer_bytes+=line->len;
                            if(!n){ended=true;break;}
                            if(++trailer_count>128u || !lp_http1_field(line->str,n,&colon)){body_error="invalid_or_large_trailer";break;}
                        }
                        if(!ended){body_ok=false;body_error="incomplete_or_invalid_trailer";}
                        break;
                    }
                    uint64_t rem = csz;
                    while (rem > 0) {
                        size_t want = rem < sizeof(chunk) ? (size_t)rem : sizeof(chunk);
                        gssize got = gio_br_read_some(&br, chunk, want, &gerr);
                        if (got <= 0) { body_ok = false; break; }
                        if (sf) stream_framer_feed(sf, chunk, (size_t)got);
                        else if ((size_t)got > max_body_bytes - body_acc->len) { body_exceeded = true; body_ok = false; break; }
                        else g_byte_array_append(body_acc, chunk, (guint)got);
                        rem -= (uint64_t)got;
                    }
                    if (!body_ok) break;
                    /* Consume CRLF after chunk data */
                    if (!gio_br_read_line(&br,line,16u,&gerr) ||
                        (strcmp(line->str,"\r\n") && strcmp(line->str,"\n"))) {body_ok=false;body_error="invalid_chunk_terminator";break;}
                }
            } else if (has_cl) {
                uint64_t rem = content_len;
                while (rem > 0) {
                    size_t want = rem < sizeof(chunk) ? (size_t)rem : sizeof(chunk);
                    gssize got = gio_br_read_some(&br, chunk, want, &gerr);
                    if (got <= 0) { body_ok = false; break; }
                    if (sf) stream_framer_feed(sf, chunk, (size_t)got);
                    else if ((size_t)got > max_body_bytes - body_acc->len) { body_exceeded = true; body_ok = false; break; }
                        else g_byte_array_append(body_acc, chunk, (guint)got);
                    rem -= (uint64_t)got;
                }
            } else {
                for (;;) {
                    gssize got = gio_br_read_some(&br, chunk, sizeof(chunk), &gerr);
                    if (got == 0) break;
                    if (got < 0) { body_ok = false; break; }
                    if (sf) stream_framer_feed(sf, chunk, (size_t)got);
                    else if ((size_t)got > max_body_bytes - body_acc->len) { body_exceeded = true; body_ok = false; break; }
                        else g_byte_array_append(body_acc, chunk, (guint)got);
                }
            }
        }
        if (sf && body_ok) stream_framer_finish(sf);
        if (!body_ok && err_buf && err_cap) {
            snprintf(err_buf, err_cap, "%s", body_exceeded ? "response_wire_limit" : ((gerr && gerr->message) ? gerr->message : body_error));
        }
        if (gerr) g_error_free(gerr);
        g_string_free(line, TRUE);
        g_io_stream_close(G_IO_STREAM(conn), NULL, NULL);
        g_object_unref(conn);
        g_free(cur_url);
        g_free(cur_method);

        *out_status = status;
        if (out_hdrs) *out_hdrs = rh;
        else lp_wire_free_headers(rh, rh_count);
        if (out_hdr_count) *out_hdr_count = rh_count;
        if (body_acc) {
            size_t blen = body_acc->len;
            g_byte_array_append(body_acc, (const guint8 *)"", 1);
            uint8_t *raw = g_byte_array_free(body_acc, FALSE);
            if (out_body) *out_body = raw;
            else g_free(raw);
            if (out_body_len) *out_body_len = blen;
        }
        return body_ok;
headers_failed:
        if(err_buf && err_cap)snprintf(err_buf,err_cap,"%s",header_error);
        if(gerr)g_error_free(gerr);
        g_free(location);lp_wire_free_headers(rh,rh_count);g_string_free(line,TRUE);
        g_io_stream_close(G_IO_STREAM(conn),NULL,NULL);g_object_unref(conn);g_uri_unref(uri);
        g_free(cur_url);g_free(cur_method);return false;

    }

    g_free(cur_url);
    g_free(cur_method);
    if (err_buf && err_cap) snprintf(err_buf, err_cap, "too_many_redirects");
    return false;
}

/* Preserve the image fetcher's old signature and64MiB body budget. Legacy
 * text effects call the limited entry with their own smaller wire ceilings. */
static bool gio_http_exchange(const char *method,const char *url,const LpWireHeader *headers,
    size_t header_count,const uint8_t *body,size_t body_len,NativeHttpReq *owner,StreamFramer *sf,
    uint64_t *status,LpWireHeader **response_headers,size_t *response_header_count,
    uint8_t **response_body,size_t *response_body_len,char *error,size_t error_cap) {
    return gio_http_exchange_limited(method,url,headers,header_count,body,body_len,owner,sf,
        64u<<20,status,response_headers,response_header_count,response_body,response_body_len,error,error_cap);
}
static uint8_t *native_http_read_file_bounded(const char *path,size_t limit,size_t *length,bool *exceeded);

static void *native_http_worker(void *arg) {
    NativeHttpReq *r = (NativeHttpReq *)arg;
    NativeHttpManager *m = r->mgr;

    if (g_atomic_int_get(&r->cancelled) != 0) goto done;

    /* Local file:// or /-relative assets */
    if (strncmp(r->url, "file://", 7) == 0 || r->url[0] == '/') {
        const char *fpath = strncmp(r->url, "file://", 7) == 0 ? (r->url + 7) : r->url;
        char resolved[PATH_MAX * 2];
        if (r->url[0] == '/' && access(fpath, R_OK) != 0) {
            snprintf(resolved, sizeof(resolved), "%s%s", r->exe_dir, fpath);
            fpath = resolved;
        }
        size_t flen = 0;
        bool exceeded=false;
        LpByteBuf overhead={0};
        bool sized=lp_codec_encode_effect_resp(r->is_stream?12u:11u,r->req_id,r->is_stream?0u:200u,"",0,&overhead);
        size_t body_limit=sized?LP_DATA_MAX_BYTES-overhead.len-(r->is_stream?0:1):0;
        lp_buf_free(&overhead);
        uint8_t *raw = sized?native_http_read_file_bounded(fpath,body_limit,&flen,&exceeded):NULL;
        if (exceeded) {
            const char *reason=r->is_stream?"response_wire_limit":"|response_wire_limit";
            native_async_enqueue(m->app,r->is_stream?13u:11u,r->req_id,0u,reason,strlen(reason),false);
            goto done;
        }
        if (g_atomic_int_get(&r->cancelled) == 0) {
            if (r->is_stream) {
                if (raw) {
                    if (flen > 0) native_async_enqueue(m->app, 12u, r->req_id, 0u, (const char *)raw, flen, false);
                    native_async_enqueue(m->app, 13u, r->req_id, 200u, "", 0, false);
                } else {
                    native_async_enqueue(m->app, 13u, r->req_id, 404u, "not_found", 9, false);
                }
            } else {
                char cl_buf[32];
                snprintf(cl_buf, sizeof(cl_buf), "%zu", flen);
                LpWireHeader fh[1] = {{ "content-length", cl_buf }};
                char *enc_h = lp_wire_encode_headers(fh, raw ? 1u : 0u);
                const char *bstr = raw ? (const char *)raw : "{\"ok\":false,\"error\":\"not_found\"}";
                size_t blen = raw ? flen : strlen(bstr);
                size_t plen = 0;
                char *packed = lp_wire_pack_pair_n(enc_h ? enc_h : "", enc_h ? strlen(enc_h) : 0, bstr, blen, &plen);
                native_async_enqueue(m->app, 11u, r->req_id, raw ? 200u : 404u, packed ? packed : "|", plen, false);
                free(packed);
                free(enc_h);
            }
        }
        free(raw);
        goto done;
    }

    uint64_t status = 0;
    char err_msg[256] = {0};
    if (r->is_stream) {
        StreamFramer sf = {
            .req = r,
            .is_sse = false,
            .seq = 0,
            .acc = g_string_sized_new(1024),
            .prev_cr = false
        };
        bool ok = gio_http_exchange_limited(r->method, r->url, r->headers, r->header_count,
                                    (const uint8_t *)r->body, r->body_len,
                                    r, &sf, 0, &status, NULL, NULL, NULL, NULL, err_msg, sizeof(err_msg));
        g_string_free(sf.acc, TRUE);
        if (g_atomic_int_get(&r->cancelled) == 0) {
            const char *em = ok ? "" : (err_msg[0] ? err_msg : "network_error");
            native_async_enqueue(m->app, 13u, r->req_id, ok ? status : 0u, em, strlen(em), false);
        }
    } else {
        LpWireHeader *rh = NULL;
        size_t rh_count = 0;
        uint8_t *resp_body = NULL;
        size_t resp_len = 0;
        bool ok = gio_http_exchange_limited(r->method, r->url, r->headers, r->header_count,
                                    (const uint8_t *)r->body, r->body_len,
                                    r, NULL, LP_DATA_MAX_BYTES, &status, &rh, &rh_count, &resp_body, &resp_len,
                                    err_msg, sizeof(err_msg));
        if (g_atomic_int_get(&r->cancelled) == 0) {
            char *enc_h = lp_wire_encode_headers(rh, rh_count);
            size_t eh_len = enc_h ? strlen(enc_h) : 0;
            const char *bptr = ok && resp_body ? (const char *)resp_body : (err_msg[0] ? err_msg : "network_error");
            size_t blen = ok && resp_body ? resp_len : strlen(bptr);
            /* An oversized/invalid text response is a client error, never a
             * successful prefix of the server response. Enqueue validates the
             * final packed span too, since escaped header bytes add overhead. */
            bool invalid_text = !lp_utf8_valid((const uint8_t *)bptr, blen);
            bool oversized = eh_len > LP_DATA_MAX_BYTES || blen > LP_DATA_MAX_BYTES || eh_len + blen > LP_DATA_MAX_BYTES;
            if (invalid_text || oversized) {
                bptr = oversized ? "response_wire_limit" : "invalid_utf8_response";
                blen = strlen(bptr); free(enc_h); enc_h = NULL; eh_len = 0; ok = false; status = 0;
            }
            size_t plen = 0;
            char *packed = lp_wire_pack_pair_n(enc_h ? enc_h : "", eh_len, bptr, blen, &plen);
            native_async_enqueue(m->app, 11u, r->req_id, ok ? status : 0u,
                                 packed ? packed : "|", plen, false);
            free(packed);
            free(enc_h);
        }
        lp_wire_free_headers(rh, rh_count);
        g_free(resp_body);
    }

done:
    g_mutex_lock(&m->lock);
    g_atomic_int_set(&r->finished, 1);
    g_cond_broadcast(&m->cond);
    g_mutex_unlock(&m->lock);
    return NULL;
}

/* Finished workers no longer retain request payloads until app shutdown.
 * Cancellation identity lives in the compact, non-evicting manager ledger. */
static void native_http_reap(NativeHttpManager *m) {
    NativeHttpReq *finished = NULL;
    g_mutex_lock(&m->lock);
    NativeHttpReq **at = &m->reqs;
    while (*at) {
        NativeHttpReq *r = *at;
        if (g_atomic_int_get(&r->finished)) { *at = r->next; r->next = finished; finished = r; }
        else at = &r->next;
    }
    g_mutex_unlock(&m->lock);
    while (finished) {
        NativeHttpReq *r = finished; finished = r->next;
        if (r->started) pthread_join(r->thread, NULL);
        if (r->conn) g_object_unref(r->conn);
        if (r->cancel) g_object_unref(r->cancel);
        free(r->method); free(r->url); free(r->body);
        lp_wire_free_headers(r->headers, r->header_count); g_free(r);
    }
}

static bool native_http_request_failure(HostApp *app,uint64_t id,bool stream,const char *reason) {
    if(stream)return host_send_effect_resp(app,13u,id,0u,reason,strlen(reason));
    char *packed=lp_wire_pack_pair("",reason);
    bool sent=packed&&host_send_effect_resp(app,11u,id,0u,packed,strlen(packed));
    free(packed);return sent;
}

static bool native_http_start(HostApp *app, const LpEffectReq *er, bool is_stream) {
    if (!app || !er || (er->op_tag != 12u && er->op_tag != 13u) ||
        is_stream != (er->op_tag == 13u) || !er->arg_lengths_known ||
        (er->arg1_len && !er->arg1) || (er->arg2_len && !er->arg2) ||
        er->arg1_len > LP_DATA_MAX_BYTES || er->arg2_len > LP_DATA_MAX_BYTES) return false;
    /* Never let malformed metadata complete an already-owned live ID. The
     * host dispatch executor serializes admission; retain the later slot check. */
    NativeHttpManager *existing=app->http;
    if(existing){
        g_mutex_lock(&existing->lock);
        bool refused=existing->stopped||existing->admission_closed;
        bool cancelled=native_http_is_cancelled_locked(existing,er->req_id);
        for(NativeHttpReq *live=existing->reqs;live;live=live->next)
            if(live->req_id==er->req_id&&!g_atomic_int_get(&live->finished))refused=true;
        g_mutex_unlock(&existing->lock);
        if(refused)return false;
        if(cancelled)return true;
    }
    char *method = NULL, *url = NULL, *enc_h = NULL, *body = NULL;
    size_t method_len = 0, url_len = 0, header_len = 0, body_len = 0;
    LpWireHeader *hdrs = NULL;
    size_t hdr_count = 0;
    if (!lp_wire_unpack_pair_n(er->arg1 ? er->arg1 : "", er->arg1_len, &method, &method_len, &url, &url_len) ||
        !lp_wire_unpack_pair_n(er->arg2 ? er->arg2 : "", er->arg2_len, &enc_h, &header_len, &body, &body_len)) {
        free(method); free(url); free(enc_h); free(body);
        if (is_stream) host_send_effect_resp(app, 13u, er->req_id, 400u, "malformed_http_wire", strlen("malformed_http_wire"));
        else host_send_effect_resp(app, 11u, er->req_id, 400u, "|malformed_http_wire", strlen("|malformed_http_wire"));
        return true;
    }
    bool strings_valid = !memchr(method, 0, method_len) && !memchr(url, 0, url_len) &&
                         !memchr(enc_h, 0, header_len) &&
                         lp_utf8_valid((const uint8_t *)method, method_len) &&
                         lp_utf8_valid((const uint8_t *)url, url_len) &&
                         lp_utf8_valid((const uint8_t *)enc_h, header_len) &&
                         lp_utf8_valid((const uint8_t *)body, body_len);
    if (!strings_valid) {
        free(method);free(url);free(enc_h);free(body);return false;
    }
    LpHttpHeaderDecodeResult decoded=lp_http_request_decode_headers(enc_h,header_len,&hdrs,&hdr_count);
    free(enc_h);
    if(decoded!=LP_HTTP_HEADERS_OK) {
        free(method);free(url);free(body);
        return native_http_request_failure(app,er->req_id,is_stream,lp_http_request_header_error(decoded));
    }
    if(!native_http_request_metadata(method,hdrs,hdr_count,body_len)) {
        free(method);free(url);free(body);lp_wire_free_headers(hdrs,hdr_count);
        return native_http_request_failure(app,er->req_id,is_stream,"invalid_http_request_metadata");
    }
    NativeHttpManager *m = native_http_ensure(app);
    if(!m)return native_http_request_failure(app,er->req_id,is_stream,"manager_allocation_failed");
    native_http_reap(m);
    g_mutex_lock(&m->lock);
    bool cancelled = native_http_is_cancelled_locked(m, er->req_id);
    const char *reason = NULL;
    size_t active = 0;
    for (NativeHttpReq *cur = m->reqs; cur; cur = cur->next) {
        if (!g_atomic_int_get(&cur->finished)) {
            active++;
            if (cur->req_id == er->req_id) reason = "duplicate_http_id";
        }
    }
    if (!reason && active >= 4u) reason = "http_concurrency_limit";
    if (cancelled || m->admission_closed || m->stopped || reason) {
        bool closed = m->admission_closed || m->stopped;
        g_mutex_unlock(&m->lock);
        free(method); free(url); free(body); lp_wire_free_headers(hdrs, hdr_count);
        if (closed || (reason && strcmp(reason,"duplicate_http_id")==0)) return false;
        if (cancelled) return true;
        if (is_stream) return host_send_effect_resp(app,13u,er->req_id,0u,reason,strlen(reason));
        size_t packed_len=0;char *packed=lp_wire_pack_pair_n("",0,reason,strlen(reason),&packed_len);
        bool sent=packed && host_send_effect_resp(app,11u,er->req_id,0u,packed,packed_len);
        free(packed);return sent;
    }
    NativeHttpReq *hr = g_new0(NativeHttpReq, 1);
    hr->mgr = m;
    hr->req_id = er->req_id;
    hr->is_stream = is_stream;
    hr->method = method;
    hr->url = url;
    hr->headers = hdrs;
    hr->header_count = hdr_count;
    hr->body = body;
    hr->body_len = body_len;
    snprintf(hr->exe_dir, sizeof(hr->exe_dir), "%s", app->cfg.exe_dir);
    hr->cancel = g_cancellable_new();
    hr->next = m->reqs;
    m->reqs = hr;
    g_mutex_unlock(&m->lock);

    if (pthread_create(&hr->thread, NULL, native_http_worker, hr) == 0) {
        hr->started = true;
    } else {
        g_atomic_int_set(&hr->finished, 1);
        if (is_stream) host_send_effect_resp(app, 13u, er->req_id, 0u, "thread_error", strlen("thread_error"));
        else host_send_effect_resp(app, 11u, er->req_id, 0u, "|thread_error", strlen("|thread_error"));
    }
    return true;
}

static bool native_http_cancel(HostApp *app, uint64_t cancel_req_id, const char *target_str) {
    char *end = NULL;
    uint64_t target_id = g_ascii_strtoull(target_str ? target_str : "", &end, 10);
    if (!target_str || !*target_str || !end || *end) return false;
    NativeHttpManager *m = native_http_ensure(app);
    if(!m)return false;
    GSocketConnection *conn_ref = NULL;
    GCancellable *cancel_ref = NULL;
    g_mutex_lock(&m->lock);
    bool recorded = false;
    for (size_t i=0;i<m->cancelled_count;i++)
        if(m->cancelled_ids[i]==target_id) { recorded=true; break; }
    if(!recorded) {
        if(m->cancelled_count < 256u) { m->cancelled_ids[m->cancelled_count++]=target_id; recorded=true; }
        else m->admission_closed=true;
    }
    for (NativeHttpReq *r=m->reqs;r;r=r->next) {
        if(r->req_id!=target_id) continue;
        g_atomic_int_set(&r->cancelled,1);
        if(r->cancel) cancel_ref=g_object_ref(r->cancel);
        if(r->conn) conn_ref=g_object_ref(r->conn);
        break;
    }
    NativeAsyncEvent **at=&m->first; m->last=NULL;
    while(*at) {
        NativeAsyncEvent *e=*at;
        if(e->is_http && e->req_id==target_id && e->tag!=14u) {
            *at=e->next;m->http_queued_count--;m->http_queued_bytes-=e->payload_len;
            g_free(e->payload);g_free(e);
        } else {m->last=e;at=&e->next;}
    }
    g_cond_broadcast(&m->cond);
    g_mutex_unlock(&m->lock);
    if(cancel_ref) {g_cancellable_cancel(cancel_ref);g_object_unref(cancel_ref);}
    if(conn_ref) {
        GSocket *sock=g_socket_connection_get_socket(conn_ref);
        if(sock) g_socket_shutdown(sock,TRUE,TRUE,NULL);
        g_io_stream_close(G_IO_STREAM(conn_ref),NULL,NULL);g_object_unref(conn_ref);
    }
    /* Never ACK an unretained cancellation or evict an older cancelled ID. */
    if(!recorded) return false;
    return host_send_effect_resp(app, 14u, cancel_req_id, target_id, "", strlen(""));
}

static bool native_http_cancel_span(HostApp *app,const LpEffectReq *r) {
    if(!app || !r || r->op_tag!=14 || !r->arg_lengths_known || !r->arg1_len ||
       !r->arg1 || r->arg2_len || r->arg1_len>LP_DATA_MAX_BYTES) return false;
    uint64_t target=0;
    for(size_t at=0;at<r->arg1_len;at++) {
        unsigned char c=(unsigned char)r->arg1[at];
        if(c<'0' || c>'9' || target>(UINT64_MAX-(c-'0'))/10u)return false;
        target=target*10u+(c-'0');
    }
    char *text=malloc(r->arg1_len+1);if(!text)return false;
    memcpy(text,r->arg1,r->arg1_len);text[r->arg1_len]=0;
    bool ok=native_http_cancel(app,r->req_id,text);free(text);return ok;
}

static void native_http_wait_all(HostApp *app, gint64 timeout_us) {
    NativeHttpManager *m = app ? app->http : NULL;
    if (!m) return;
    gint64 deadline = g_get_monotonic_time() + timeout_us;
    g_mutex_lock(&m->lock);
    for (;;) {
        bool any_running = false;
        for (NativeHttpReq *r = m->reqs; r; r = r->next) {
            if (r->started && g_atomic_int_get(&r->finished) == 0 && g_atomic_int_get(&r->cancelled) == 0) {
                any_running = true;
                break;
            }
        }
        if (!any_running) break;
        if (!g_cond_wait_until(&m->cond, &m->lock, deadline)) break;
    }
    g_mutex_unlock(&m->lock);
}

static void native_http_cleanup(HostApp *app) {
    NativeHttpManager *m = app ? app->http : NULL;
    if (!m) return;
    g_mutex_lock(&m->lock);
    m->stopped = true;
    g_cond_broadcast(&m->cond);
    if(m->fault_poll_id){g_source_remove(m->fault_poll_id);m->fault_poll_id=0;}
    if (m->idle_id) {
        g_source_remove(m->idle_id);
        m->idle_id = 0;
    }
    for (NativeHttpReq *r = m->reqs; r; r = r->next) {
        g_atomic_int_set(&r->cancelled, 1);
        if (r->cancel) g_cancellable_cancel(r->cancel);
        if (r->conn) {
            GSocket *sock = g_socket_connection_get_socket(r->conn);
            if (sock) g_socket_shutdown(sock, TRUE, TRUE, NULL);
            g_io_stream_close(G_IO_STREAM(r->conn), NULL, NULL);
        }
    }
    g_mutex_unlock(&m->lock);

    NativeHttpReq *r = m->reqs;
    while (r) {
        NativeHttpReq *next = r->next;
        if (r->started) pthread_join(r->thread, NULL);
        if (r->conn) g_object_unref(r->conn);
        if (r->cancel) g_object_unref(r->cancel);
        free(r->method);
        free(r->url);
        free(r->body);
        lp_wire_free_headers(r->headers, r->header_count);
        g_free(r);
        r = next;
    }
    NativeAsyncEvent *e = m->first;
    while (e) {
        NativeAsyncEvent *next = e->next;
        g_free(e->payload);
        g_free(e);
        e = next;
    }
    g_cond_clear(&m->cond);
    g_mutex_clear(&m->lock);
    g_free(m);
    app->http = NULL;
}

/* ---- Legacy Synchronous HTTP Effect Executor (ops 1 & 2) -------------------------------------- */

#include "native_http_buffered.h"

typedef struct HostWorkTimer {
    HostApp *app;
    struct HostWorkTimer *next;
    GSource *source; /* borrows active main-context ownership; callback owns this context */
    uint64_t value, remaining_ms;
    uint32_t chunk_ms;
} HostWorkTimer;
static bool host_schedule_work_timer(HostApp *, uint64_t, uint64_t);
static void host_unlink_work_timer(HostWorkTimer *timer) {
    HostWorkTimer **at=&timer->app->work_timers;
    while(*at && *at!=timer)at=&(*at)->next;
    if(*at)*at=timer->next;
}
static void host_work_timer_destroy(gpointer data) { free(data); }
static void host_cancel_work_timers(HostApp *app) {
    while(app->work_timers) {
        HostWorkTimer *timer=app->work_timers;
        GSource *source=g_source_ref(timer->source);
        /* Unlink now: notify may be deferred until a current dispatch returns. */
        host_unlink_work_timer(timer);
        g_source_destroy(source);
        g_source_unref(source);
    }
}
static gboolean on_host_work_timer(gpointer data) {
    HostWorkTimer *timer=data;
    HostApp *app=timer->app;
    host_unlink_work_timer(timer);
    uint64_t value=timer->value,remaining=timer->remaining_ms;
    uint32_t chunk=timer->chunk_ms;
    if(app->terminal)return G_SOURCE_REMOVE;
    if(remaining>chunk) {
        host_schedule_work_timer(app,value,remaining-chunk);
        return G_SOURCE_REMOVE;
    }
    /* Everything needed from timer was captured before application reentry. */
    bool delivered=host_send_effect_resp(app,4u,value,0u,"",0);
    if(!delivered) {
        app->terminal=true;
        snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer completion admission failed");
    }
    if(!app->terminal) {
        host_process_queued_work(app,false);
        host_relayout_and_redraw(app);
    }
    return G_SOURCE_REMOVE;
}
static bool host_schedule_work_timer(HostApp *app,uint64_t value,uint64_t delay_ms) {
    if(app->terminal)return false;
    HostWorkTimer *timer=malloc(sizeof(*timer));
    if(!timer)goto failed;
    uint32_t chunk=delay_ms>UINT32_MAX?UINT32_MAX:delay_ms?(uint32_t)delay_ms:1u;
    GSource *source=g_timeout_source_new(chunk);
    if(!source){free(timer);goto failed;}
    *timer=(HostWorkTimer){.app=app,.next=app->work_timers,.source=source,
        .value=value,.remaining_ms=delay_ms,.chunk_ms=chunk};
    app->work_timers=timer;
    g_source_set_callback(source,on_host_work_timer,timer,host_work_timer_destroy);
    if(!g_source_attach(source,NULL)) {
        host_unlink_work_timer(timer);
        g_source_destroy(source);g_source_unref(source);
        goto failed;
    }
    g_source_unref(source); /* main context owns it until removal */
    return true;
failed:
    app->terminal=true;
    snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer source admission failed");
    return false;
}

static void host_process_queued_work(HostApp *app, bool immediate_timers) {
    for (int guard = 0; guard < 64 && !app->terminal; guard++) {
        bool did_any = false;

        /* 0. Drain completed async HTTP / plugin events */
        if (native_async_drain_once(app)) {
            did_any = true;
        }

        if(app->terminal) break;

        /* 2. Drain queued moduleEpoch = 1 LakeportEffects */
        if (app->queued_effect_count > 0) {
            size_t cnt = app->queued_effect_count;
            if (cnt > app->queued_effect_cap || cnt > SIZE_MAX / sizeof(LpEffectReq)) {
                app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"effect batch capacity invalid");break;
            }
            LpEffectReq *batch = malloc(cnt * sizeof(LpEffectReq));
            if (!batch) {app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"effect batch allocation failed");break;}
            memcpy(batch, app->queued_effects, cnt * sizeof(LpEffectReq));
            app->queued_effect_count = 0;

            for (size_t i = 0; i < cnt; i++) {
                LpEffectReq *r = &batch[i];
                if (app->terminal) {lp_effect_req_free(r);continue;}
                switch (r->op_tag) {
                    case 9: case 10: case 11: case 15:
                        if (!native_ws_execute(app, r)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "WS request span admission failed");
                        }
                        did_any = true; break;
                    case 1: /* httpGet */
                    case 2: /* httpPost */ {
                        uint64_t status = 200;
                        char *body = NULL;
                        size_t body_len = 0;
                        if (!execute_http_effect_span(app, r, &status, &body, &body_len)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP request span admission failed");
                        } else if (!host_send_effect_resp(app, 1u, r->req_id, status, body, body_len)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP response span encoding failed");
                        }
                        free(body);
                        did_any = true;
                        break;
                    }
                    case 12: /* httpRequest */
                    case 13: /* httpStream */
                        if (!native_http_start(app, r, r->op_tag == 13u)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP request span admission failed");
                        }
                        if (immediate_timers || (app->cfg.headless && app->cfg.flush_effects)) {
                            native_http_wait_all(app, 5 * G_TIME_SPAN_SECOND);
                        }
                        did_any = true;
                        break;
                    case 14: /* httpCancel */
                        if (!native_http_cancel_span(app, r)) {
                            app->terminal = true;
                            snprintf(app->terminal_msg, sizeof(app->terminal_msg), "HTTP cancel span admission failed");
                        }
                        did_any = true;
                        break;
                    case 16: /* pluginInvoke */
                    case 17: /* pluginSubscribe */
                    case 18: /* pluginUnsubscribe */
                        execute_plugin_effect(app, r);
                        did_any = true;
                        break;
                    case 3: /* kvGet */
                    case 4: /* kvSet */
                    case 5: /* kvDelete */ {
                        LpKvResult result = kv_effect(app, r->op_tag-3, r->arg1, r->arg1_len, r->arg2, r->arg2_len);
                        bool delivered;
                        if(r->op_tag==3) delivered=host_send_effect_resp(app,2u,r->req_id,result.error ? result.error+1 : (result.found?1:0),result.value ? (char*)result.value : "",result.length);
                        else delivered=host_send_effect_resp(app,3u,r->req_id,result.error,r->arg1,r->arg1_len);
                        if(!delivered) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"KV result admission failed");}
                        free(result.value);
                        did_any=true;
                        break;
                    }
                    case 6: /* sleepMs */ {
                        uint64_t ms;
                        if (!r->arg_lengths_known || r->arg2_len ||
                            !lp_http1_decimal(r->arg1,r->arg1_len,&ms)) {
                            app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer duration outside native clock representation");break;
                        }
                        if (immediate_timers || app->cfg.headless) queue_timer(app,r->req_id,ms);
                        else host_schedule_work_timer(app,r->req_id,ms);
                        break;
                    }
                    case 7: /* clipboardWrite */ {
                        unsigned status=1;
                        if (!app->cfg.headless && app->window) {
                            GdkDisplay *disp=gtk_widget_get_display(app->window);
                            GdkClipboard *cb=disp ? gdk_display_get_clipboard(disp) : NULL;
                            if(cb && !memchr(r->arg1,0,r->arg1_len)) {
                                /* GDK set_text has no acceptance result; use set_content. */
                                GdkContentProvider *provider=gdk_content_provider_new_typed(G_TYPE_STRING,r->arg1);
                                if(provider) {status=gdk_clipboard_set_content(cb,provider)?0:4;g_object_unref(provider);} else status=3;
                            } else if(cb) status=4;
                        }
                        if(!host_send_effect_resp(app,5u,r->req_id,status,"",0)) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"effect result admission failed");}
                        did_any=true;break;
                    }
                    case 8: /* no native haptic provider */
                        if(!host_send_effect_resp(app,6u,r->req_id,1u,"",0)) {app->terminal=true;snprintf(app->terminal_msg,sizeof(app->terminal_msg),"effect result admission failed");}
                        did_any=true;break;
                    default:
                        app->terminal=true;
                        snprintf(app->terminal_msg,sizeof app->terminal_msg,"unsupported effect operation");
                        break;
                }
                lp_effect_req_free(r);
            }
            free(batch);
        }

        /* 3. Flush immediate headless timers if enabled */
        if ((immediate_timers || (app->cfg.headless && app->cfg.flush_effects)) && app->pending_timer_count > 0) {
            size_t tcnt = app->pending_timer_count;
            if (tcnt > app->pending_timer_cap || tcnt > SIZE_MAX / sizeof(PendingTimer)) {
                app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer batch capacity invalid");break;
            }
            PendingTimer *tbatch = malloc(tcnt * sizeof(PendingTimer));
            if (!tbatch) {app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer batch allocation failed");break;}
            memcpy(tbatch, app->pending_timers, tcnt * sizeof(PendingTimer));
            app->pending_timer_count = 0;
            for (size_t i = 0; i < tcnt && !app->terminal; i++) {
                if(!host_send_effect_resp(app,4u,tbatch[i].req_id,0u,"",0)) {
                    app->terminal=true;snprintf(app->terminal_msg,sizeof app->terminal_msg,"timer completion admission failed");
                }
                did_any = true;
            }
            free(tbatch);
        }

        if (native_async_drain_once(app)) {
            did_any = true;
        }

        if (!did_any) break;
    }
}

