/* Included after host_send_effect_resp: workers never dispatch into Lean. */
#include <pthread.h>
#include <gio/gio.h>

typedef struct NativeWsEvent {
    uint64_t tag, id, code;
    char *text;
    struct NativeWsEvent *next;
    size_t text_len;
} NativeWsEvent;
typedef struct NativeWs NativeWs;
typedef struct NativeWsCommand {
    unsigned op;
    uint64_t req, close_code;
    unsigned char *data;
    size_t size;
    char *reason;
    size_t reason_len;
    struct NativeWsCommand *next;
} NativeWsCommand;
typedef struct NativeWsManager {
    HostApp *app;
    GMutex lock;
    NativeWs *connections;
    NativeWsEvent *first, *last;
    guint idle;
    bool stopped, cleaned;
    unsigned draining;
    size_t queued_count, queued_bytes;
} NativeWsManager;
struct NativeWs {
    NativeWsManager *owner;
    NativeWs *next;
    pthread_t thread, writer;
    GMutex write_lock;
    GCond write_ready;
    GSocketConnection *connection;
    GCancellable *cancel;
    char *url, *protocol;
    uint64_t id, seq, binary_seq;
    bool open, started, writer_started, reader_done, writer_done, writing;
    gint closed, closing, done;
    NativeWsCommand *first, *last;
    size_t data_count, control_count, queue_bytes;
};
static int native_ws_b64_val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return (int)(c - 'A');
    if (c >= 'a' && c <= 'z') return (int)(c - 'a') + 26;
    if (c >= '0' && c <= '9') return (int)(c - '0') + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}
static unsigned char *native_ws_b64_decode(const char *b64, size_t slen, size_t *out_len) {
    *out_len = 0;
    if (!b64) return NULL;
    size_t clean = 0;
    for (size_t i = 0; i < slen; i++) {
        unsigned char c = (unsigned char)b64[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        clean++;
    }
    if (clean == 0) return g_malloc0(1);
    if ((clean & 3u) != 0) return NULL;
    unsigned char *out = g_malloc((clean / 4u) * 3u + 1u);
    size_t o = 0;
    unsigned char q[4];
    int qi = 0;
    bool seen_pad = false;
    for (size_t i = 0; i < slen; i++) {
        unsigned char c = (unsigned char)b64[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
        q[qi++] = c;
        if (qi == 4) {
            if (seen_pad) { g_free(out); return NULL; }
            int v0 = native_ws_b64_val(q[0]), v1 = native_ws_b64_val(q[1]);
            if (v0 < 0 || v1 < 0) { g_free(out); return NULL; }
            if (q[2] == '=') {
                if (q[3] != '=' || (v1 & 15)) { g_free(out); return NULL; }
                out[o++] = (unsigned char)((v0 << 2) | (v1 >> 4));
                seen_pad = true;
            } else if (q[3] == '=') {
                int v2 = native_ws_b64_val(q[2]);
                if (v2 < 0 || (v2 & 3)) { g_free(out); return NULL; }
                out[o++] = (unsigned char)((v0 << 2) | (v1 >> 4));
                out[o++] = (unsigned char)(((v1 & 0x0F) << 4) | (v2 >> 2));
                seen_pad = true;
            } else {
                int v2 = native_ws_b64_val(q[2]), v3 = native_ws_b64_val(q[3]);
                if (v2 < 0 || v3 < 0) { g_free(out); return NULL; }
                out[o++] = (unsigned char)((v0 << 2) | (v1 >> 4));
                out[o++] = (unsigned char)(((v1 & 0x0F) << 4) | (v2 >> 2));
                out[o++] = (unsigned char)(((v2 & 0x03) << 6) | v3);
            }
            qi = 0;
        }
    }
    *out_len = o;
    return out;
}
static gboolean native_ws_drain(gpointer data) {
    NativeWsManager *m = data;
    g_mutex_lock(&m->lock);
    m->draining++;
    NativeWsEvent *e = m->first;
    m->first = m->last = NULL; m->idle = 0;
    m->queued_count = m->queued_bytes = 0;
    g_mutex_unlock(&m->lock);
    while (e) {
        NativeWsEvent *next = e->next;
        if (!m->stopped) host_send_effect_resp(m->app, e->tag, e->id, e->code, e->text, e->text_len);
        if (!m->stopped) host_process_queued_work(m->app, false);
        g_free(e->text); g_free(e); e = next;
    }
    if (!m->stopped) host_relayout_and_redraw(m->app);
    g_mutex_lock(&m->lock); m->draining--; bool dispose = m->cleaned && !m->draining; g_mutex_unlock(&m->lock);
    if (dispose) { g_mutex_clear(&m->lock); g_free(m); }
    return G_SOURCE_REMOVE;
}
static void native_ws_finish(NativeWs *c, uint64_t code, const char *reason);
static void native_ws_finish_span(NativeWs *c, uint64_t code, const char *reason, size_t reason_len);
static char *native_ws_copy_span(const char *s, size_t n) {
    char *out = g_malloc(n+1); if (n) memcpy(out, s, n); out[n] = 0; return out;
}
/* Four retained physical connections, sixty queued ordinary events and four
 * terminal reservations. Overflow fails the connection; no message is truncated. */
static void native_ws_emit(NativeWs *c, uint64_t tag, uint64_t id, uint64_t code, const char *text, size_t len) {
    NativeWsManager *m = c->owner;
    LpByteBuf admitted={0};
    bool valid=lp_codec_encode_effect_resp(tag,id,code,text,len,&admitted);lp_buf_free(&admitted);
    if (!valid) {
        native_ws_finish(c, 1007, "invalid_payload"); return;
    }
    NativeWsEvent *e = g_new0(NativeWsEvent, 1);
    e->tag = tag; e->id = id; e->code = code; e->text = native_ws_copy_span(text, len); e->text_len = len;
    g_mutex_lock(&m->lock);
    bool overflow = tag != 10 && (m->queued_count >= 60 || m->queued_bytes > 1048576u || len > 1048576u - m->queued_bytes);
    if (m->stopped || (tag != 10 && (g_atomic_int_get(&c->closed) || g_atomic_int_get(&c->closing))) || overflow) {
        g_mutex_unlock(&m->lock); g_free(e->text); g_free(e);
        if (overflow) native_ws_finish(c, 1013, "event_queue_full");
        return;
    }
    if (m->last) m->last->next = e; else m->first = e;
    m->last = e; m->queued_count++; m->queued_bytes += len;
    if (!m->idle) m->idle = g_idle_add(native_ws_drain, m);
    g_mutex_unlock(&m->lock);
}
static void native_ws_free_command(NativeWsCommand *cmd) {
    g_free(cmd->data); g_free(cmd->reason); g_free(cmd);
}
static void native_ws_clear_commands(NativeWs *c) {
    NativeWsCommand *cmd = c->first;
    while (cmd) { NativeWsCommand *next = cmd->next; native_ws_free_command(cmd); cmd = next; }
    c->first = c->last = NULL; c->data_count = c->control_count = c->queue_bytes = 0;
}
static void native_ws_finish_span(NativeWs *c, uint64_t code, const char *reason, size_t reason_len) {
    if (!g_atomic_int_compare_and_exchange(&c->closed, 0, 1)) return;
    g_mutex_lock(&c->write_lock);
    c->open = false; native_ws_clear_commands(c); g_cond_signal(&c->write_ready);
    g_mutex_unlock(&c->write_lock);
    // Cancellation never waits for the writer's network operation or mutex.
    g_cancellable_cancel(c->cancel);
    native_ws_emit(c, 10, c->id, code, reason, reason_len);
}
/* Internal literal/C-string error messages only; request spans never fall back. */
static void native_ws_finish(NativeWs *c, uint64_t code, const char *reason) {
    native_ws_finish_span(c, code, reason, strlen(reason));
}
static NativeWsCommand *native_ws_command(unsigned op, uint64_t req, const unsigned char *data, size_t n) {
    NativeWsCommand *cmd = g_new0(NativeWsCommand, 1);
    cmd->op = op; cmd->req = req; cmd->size = n; cmd->data = g_malloc(n ? n : 1);
    if (n) memcpy(cmd->data, data, n);
    return cmd;
}
static bool native_ws_queue(NativeWs *c, unsigned op, uint64_t req, const unsigned char *data, size_t n) {
    NativeWsCommand *cmd = native_ws_command(op, req, data, n);
    g_mutex_lock(&c->write_lock);
    bool stale = g_atomic_int_get(&c->closed) || g_atomic_int_get(&c->closing);
    bool open = c->open;
    bool full = (op < 8 ? c->data_count >= 16 : c->control_count >= 4) || n > 1048576u - c->queue_bytes;
    if (!stale && open && !full) {
        if (c->last) c->last->next = cmd; else c->first = cmd;
        c->last = cmd; c->queue_bytes += n;
        if (op < 8) c->data_count++; else c->control_count++;
        g_cond_signal(&c->write_ready);
    }
    g_mutex_unlock(&c->write_lock);
    if (stale || !open || full) {
        native_ws_free_command(cmd);
        if (!stale) native_ws_finish(c, full ? 1013 : 1006, full ? "send_queue_full" : "not_open");
        return false;
    }
    return true;
}
static void native_ws_request_close(NativeWs *c, uint64_t code, const char *reason, size_t reason_len, const unsigned char *payload, size_t n) {
    g_mutex_lock(&c->write_lock);
    if (g_atomic_int_get(&c->closed) || g_atomic_int_get(&c->closing)) { g_mutex_unlock(&c->write_lock); return; }
    g_atomic_int_set(&c->closing, 1);
    // A partly written data frame cannot be replaced by a close frame. Abort
    // that native operation rather than report rollback or block the caller.
    bool abort_io = !c->open || c->writing;
    if (!abort_io) {
        native_ws_clear_commands(c);
        NativeWsCommand *cmd = native_ws_command(8, 0, payload, n);
        cmd->close_code = code; cmd->reason = native_ws_copy_span(reason, reason_len); cmd->reason_len = reason_len;
        c->first = c->last = cmd; c->control_count = 1; c->queue_bytes = n;
        g_cond_signal(&c->write_ready);
    }
    g_mutex_unlock(&c->write_lock);
    if (abort_io) native_ws_finish_span(c, code, reason, reason_len);
}
typedef struct NativeWsWrite {
    NativeWs *connection;
    NativeWsCommand *command;
    bool done, ok;
} NativeWsWrite;
static void native_ws_write_complete(GObject *source, GAsyncResult *result, gpointer data) {
    NativeWsWrite *write = data;
    write->ok = g_output_stream_write_all_finish(G_OUTPUT_STREAM(source), result, NULL, NULL);
    write->done = true;
}
static gboolean native_ws_write_deadline(gpointer data) {
    NativeWsWrite *write = data;
    NativeWsCommand *cmd = write->command;
    if (cmd->op == 8) native_ws_finish_span(write->connection, cmd->close_code, cmd->reason, cmd->reason_len);
    else native_ws_finish(write->connection, 1006, "send_timeout");
    return G_SOURCE_REMOVE;
}
static bool native_ws_frame(NativeWs *c, NativeWsCommand *cmd, GMainContext *context) {
    size_t n = cmd->size;
    unsigned char header[14], mask[4]; size_t h = 0;
    header[h++] = (unsigned char)(128 | cmd->op);
    if (n < 126) header[h++] = (unsigned char)(128 | n);
    else if(n<=UINT16_MAX) { header[h++] = 254; header[h++] = (unsigned char)(n >> 8); header[h++] = (unsigned char)n; }
    else { header[h++]=255; for(unsigned i=0;i<8;i++)header[h++]=(unsigned char)((uint64_t)n>>(56u-8u*i)); }
    FILE *rng = fopen("/dev/urandom", "rb");
    if (!rng) return false;
    bool random_ok = fread(mask, 1, 4, rng) == 4; fclose(rng); if (!random_ok) return false;
    memcpy(header + h, mask, 4); h += 4;
    if(n>SIZE_MAX-h)return false;
    unsigned char *packet = g_try_malloc(h + n); if(!packet)return false; memcpy(packet, header, h);
    for (size_t i = 0; i < n; i++) packet[h+i] = cmd->data[i] ^ mask[i % 4];
    NativeWsWrite write = {c, cmd, false, false};
    GSource *deadline = g_timeout_source_new(cmd->op == 8 ? 250 : 10000);
    g_source_set_callback(deadline, native_ws_write_deadline, &write, NULL); g_source_attach(deadline, context);
    g_output_stream_write_all_async(g_io_stream_get_output_stream(G_IO_STREAM(c->connection)), packet, h+n,
                                   G_PRIORITY_DEFAULT, c->cancel, native_ws_write_complete, &write);
    // Buffer/callback state survive cancellation until the actual GIO callback.
    while (!write.done) g_main_context_iteration(context, TRUE);
    g_source_destroy(deadline); g_source_unref(deadline); g_free(packet);
    return write.ok;
}
static void native_ws_thread_done(NativeWs *c, bool writer) {
    g_mutex_lock(&c->write_lock);
    if (writer) c->writer_done = true;
    else { c->reader_done = true; if (!c->writer_started) c->writer_done = true; }
    bool last = c->reader_done && c->writer_done;
    g_mutex_unlock(&c->write_lock);
    if (last) {
        if (c->connection) {
            // Stop TCP before TLS close_notify, after both IO operations ended.
            g_socket_close(g_socket_connection_get_socket(c->connection), NULL);
            g_io_stream_close(G_IO_STREAM(c->connection), NULL, NULL);
        }
        g_atomic_int_set(&c->done, 1);
    }
}
static void *native_ws_write_run(void *data) {
    NativeWs *c = data;
    GMainContext *context = g_main_context_new(); g_main_context_push_thread_default(context);
    for (;;) {
        g_mutex_lock(&c->write_lock);
        while (!g_atomic_int_get(&c->closed) && !c->first) g_cond_wait(&c->write_ready, &c->write_lock);
        if (g_atomic_int_get(&c->closed)) { g_mutex_unlock(&c->write_lock); break; }
        NativeWsCommand *cmd = c->first; c->first = cmd->next; if (!c->first) c->last = NULL;
        if (cmd->op < 8) c->data_count--; else c->control_count--;
        c->queue_bytes -= cmd->size; c->writing = true;
        g_mutex_unlock(&c->write_lock);
        bool ok = native_ws_frame(c, cmd, context);
        g_mutex_lock(&c->write_lock); c->writing = false; g_mutex_unlock(&c->write_lock);
        if (cmd->op == 8) native_ws_finish_span(c, cmd->close_code, cmd->reason, cmd->reason_len);
        else if (!ok) native_ws_finish(c, 1006, "send_error");
        else if (cmd->op == 1 || cmd->op == 2) native_ws_emit(c, 9, cmd->req, c->id, "", 0);
        native_ws_free_command(cmd);
    }
    g_main_context_pop_thread_default(context); g_main_context_unref(context);
    native_ws_thread_done(c, true); return NULL;
}
static bool native_ws_read(NativeWs *c, void *data, size_t n) {
    gsize got = 0;
    return g_input_stream_read_all(g_io_stream_get_input_stream(G_IO_STREAM(c->connection)), data, n, &got, c->cancel, NULL) && got == n;
}
static void *native_ws_run_inner(void *data) {
    NativeWs *c = data;
    GUri *uri = g_uri_parse(c->url, G_URI_FLAGS_ENCODED, NULL);
    if (!uri) goto failed;
    const char *scheme = g_uri_get_scheme(uri), *host = g_uri_get_host(uri);
    bool tls = scheme && !strcmp(scheme, "wss");
    if (!host || !scheme || (!tls && strcmp(scheme, "ws")) || g_uri_get_userinfo(uri) || g_uri_get_fragment(uri) || strspn(c->protocol, "!#$%&' *+.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-") != strlen(c->protocol) || strchr(c->protocol, ' ')) { g_uri_unref(uri); goto failed; }
    GSocketClient *client = g_socket_client_new();
    g_socket_client_set_tls(client, tls); g_socket_client_set_timeout(client, 10);
    int port = g_uri_get_port(uri); if (port < 0) port = tls ? 443 : 80;
    GSocketConnection *connection = g_socket_client_connect_to_host(client, host, (guint16)port, c->cancel, NULL);
    g_object_unref(client);
    if (!connection) { g_uri_unref(uri); goto failed; }
    g_mutex_lock(&c->write_lock); c->connection = connection; g_mutex_unlock(&c->write_lock);
    unsigned char nonce[16]; FILE *rng = fopen("/dev/urandom", "rb");
    if (!rng) { g_uri_unref(uri); goto failed; }
    bool random_ok = fread(nonce, 1, sizeof(nonce), rng) == sizeof(nonce); fclose(rng);
    if (!random_ok) { g_uri_unref(uri); goto failed; }
    char *key = g_base64_encode(nonce, sizeof(nonce));
    const char *path = g_uri_get_path(uri), *query = g_uri_get_query(uri);
    char *request = g_strdup_printf("GET %s%s%s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: %s\r\n%s%s%s\r\n", path && *path ? path : "/", query ? "?" : "", query ? query : "", host, port, key, *c->protocol ? "Sec-WebSocket-Protocol: " : "", c->protocol, *c->protocol ? "\r\n" : "");
    char *challenge = g_strconcat(key, "258EAFA5-E914-47DA-95CA-C5AB0DC85B11", NULL);
    GChecksum *sha = g_checksum_new(G_CHECKSUM_SHA1); g_checksum_update(sha, (guchar *)challenge, strlen(challenge));
    unsigned char digest[20]; gsize digest_len = 20; g_checksum_get_digest(sha, digest, &digest_len);
    char *expected = g_base64_encode(digest, digest_len);
    g_checksum_free(sha); g_free(challenge); g_free(key); g_uri_unref(uri);
    bool wrote = g_output_stream_write_all(g_io_stream_get_output_stream(G_IO_STREAM(connection)), request, strlen(request), NULL, c->cancel, NULL);
    g_free(request);
    char headers[16385] = {0}; size_t used = 0;
    while (wrote && used < 16384) { if (!native_ws_read(c, headers + used, 1)) { wrote = false; break; } used++; headers[used] = 0; if (used >= 4 && !memcmp(headers + used - 4, "\r\n\r\n", 4)) break; }
    char *protocol = g_strdup(""); bool accepted = false, upgrade = false, connection_upgrade = false, extensions = false; unsigned accept_count = 0, protocol_count = 0;
    char **lines = g_strsplit(headers, "\r\n", -1);
    for (size_t i = 1; lines[i]; i++) {
        char *colon = strchr(lines[i], ':'); if (!colon) continue; *colon = 0; char *value = g_strstrip(colon + 1);
        if (!g_ascii_strcasecmp(lines[i], "Sec-WebSocket-Accept")) { accept_count++; accepted = !strcmp(value, expected); }
        if (!g_ascii_strcasecmp(lines[i], "Upgrade")) upgrade = !g_ascii_strcasecmp(value, "websocket");
        if (!g_ascii_strcasecmp(lines[i], "Connection")) { char **tokens = g_strsplit(value, ",", -1); for (size_t j = 0; tokens[j]; j++) if (!g_ascii_strcasecmp(g_strstrip(tokens[j]), "upgrade")) connection_upgrade = true; g_strfreev(tokens); }
        if (!g_ascii_strcasecmp(lines[i], "Sec-WebSocket-Protocol")) { protocol_count++; g_free(protocol); protocol = g_strdup(value); }
        if (!g_ascii_strcasecmp(lines[i], "Sec-WebSocket-Extensions")) extensions = true;
    }
    bool valid = wrote && used >= 4 && !memcmp(headers + used - 4, "\r\n\r\n", 4) && g_str_has_prefix(headers, "HTTP/1.1 101 ") && accepted && accept_count == 1 && protocol_count <= 1 && !extensions && upgrade && connection_upgrade && (!*protocol || !strcmp(protocol, c->protocol));
    g_strfreev(lines); g_free(expected);
    if (!valid) { g_free(protocol); goto failed; }
    g_socket_set_timeout(g_socket_connection_get_socket(connection), 0);
    g_mutex_lock(&c->write_lock); bool live = !g_atomic_int_get(&c->closed); c->open = live; g_mutex_unlock(&c->write_lock);
    if (!live) { g_free(protocol); return NULL; }
    c->writer_started = true;
    if (pthread_create(&c->writer, NULL, native_ws_write_run, c)) {
        c->writer_started = false; g_free(protocol); native_ws_finish(c, 1006, "thread_error"); return NULL;
    }
    native_ws_emit(c, 7, c->id, 101, protocol, strlen(protocol)); g_free(protocol);
    unsigned char *msg_buf=g_try_malloc(LP_DATA_MAX_BYTES);
    if(!msg_buf){native_ws_finish(c,1011,"allocation_failure");return NULL;}
    size_t msg_len = 0; unsigned frag_op = 0;
    uint64_t fail_code = 1006; const char *fail_reason = "connection_error";
    for (;;) {
        unsigned char h[2]; if (!native_ws_read(c, h, 2)) break;
        unsigned op = h[0] & 15; bool fin = (h[0] & 128) != 0; uint64_t n = h[1] & 127;
        if ((h[0] & 112) || (h[1] & 128) || (op > 2 && op < 8) || op > 10) goto protocol_error;
        if (n >= 126) {
            unsigned count = n == 126 ? 2 : 8; unsigned char ext[8];
            if (!native_ws_read(c, ext, count)) break;
            if (count == 8 && (ext[0] & 128)) goto protocol_error;
            n = 0; for (unsigned i = 0; i < count; i++) n = (n << 8) | ext[i];
            if ((count == 2 && n < 126) || (count == 8 && n <= 65535)) goto protocol_error;
        }
        if (op >= 8 && (!fin || n > 125)) goto protocol_error;
        if (op == 1 || op == 2) { if (frag_op != 0) goto protocol_error; frag_op = op; msg_len = 0; }
        else if (op == 0 && frag_op == 0) goto protocol_error;
        size_t max_buf = frag_op == 2 ? (LP_DATA_MAX_BYTES/4u)*3u : LP_DATA_MAX_BYTES;
        if (op < 8 && n > max_buf - msg_len) { fail_code = 1009; fail_reason = "message_too_large"; break; }
        unsigned char control[125];
        if (op >= 8) { if (!native_ws_read(c, control, (size_t)n)) break; }
        else { if (!native_ws_read(c, msg_buf + msg_len, (size_t)n)) break; msg_len += (size_t)n; }
        if (op == 8) {
            if (n == 1) goto protocol_error;
            uint64_t code = n >= 2 ? ((uint64_t)control[0] << 8) | control[1] : 1005;
            if (n >= 2 && !((code >= 1000 && code <= 1014 && code != 1004 && code != 1005 && code != 1006) || (code >= 3000 && code <= 4999))) goto protocol_error;
            if (n > 2 && !lp_utf8_valid(control + 2, (size_t)n - 2)) { fail_code = 1007; fail_reason = "invalid_utf8"; break; }
            native_ws_request_close(c, code, n > 2 ? (const char *)control+2 : "", n > 2 ? (size_t)n-2 : 0, control, (size_t)n); g_free(msg_buf); return NULL;
        }
        if (op == 9) (void)native_ws_queue(c, 10, 0, control, (size_t)n);
        if (op <= 2 && fin) {
            if (frag_op == 1) {
                if (!lp_utf8_valid(msg_buf, msg_len)) { fail_code = 1007; fail_reason = "invalid_utf8"; break; }
                native_ws_emit(c, 8, c->id, c->seq++, (char *)msg_buf, msg_len);
            } else {
                char *b64 = g_base64_encode(msg_buf, msg_len);
                native_ws_emit(c, 15, c->id, c->binary_seq++, b64, strlen(b64)); g_free(b64);
            }
            frag_op = 0; msg_len = 0;
        }
        continue;
protocol_error:
        fail_code = 1002; fail_reason = "protocol_error"; break;
    }
    g_free(msg_buf);
    if (fail_code != 1006) {
        unsigned char status[2] = {(unsigned char)(fail_code >> 8), (unsigned char)fail_code};
        native_ws_request_close(c, fail_code, fail_reason, strlen(fail_reason), status, 2); return NULL;
    }
    native_ws_finish(c, fail_code, fail_reason); return NULL;
failed:
    native_ws_finish(c, 1006, "connection_error"); return NULL;
}
static void *native_ws_run(void *data) {
    NativeWs *c = data; (void)native_ws_run_inner(data);
    native_ws_thread_done(c, false); return NULL;
}
static void native_ws_dispose(NativeWs *c) {
    if (c->started) pthread_join(c->thread, NULL);
    if (c->writer_started) pthread_join(c->writer, NULL);
    if (c->connection) { g_io_stream_close(G_IO_STREAM(c->connection), NULL, NULL); g_object_unref(c->connection); }
    native_ws_clear_commands(c); g_object_unref(c->cancel); g_cond_clear(&c->write_ready); g_mutex_clear(&c->write_lock); g_free(c->url); g_free(c->protocol); g_free(c);
}
static bool native_ws_parse_id(const char *s, size_t n, uint64_t *out) {
    if (!n) return false;
    uint64_t value = 0;
    for (size_t i = 0; i < n; i++) {
        unsigned char b = (unsigned char)s[i];
        if (b < '0' || b > '9' || value > (UINT64_MAX - (b-'0')) / 10u) return false;
        value = value*10u + (b-'0');
    }
    *out = value; return true;
}
static bool native_ws_execute(HostApp *app, const LpEffectReq *r) {
    if (!app || !r) return false;
    /* Unknown lengths cannot stand in for an empty argument or a C-string
     * prefix. The decoder and queued clone must preserve authoritative counts. */
    if (!r->arg_lengths_known || (r->arg1_len && !r->arg1) || (r->arg2_len && !r->arg2)) {
        return false;
    }
    if (r->arg1_len > LP_DATA_MAX_BYTES || r->arg2_len > LP_DATA_MAX_BYTES) {
        return false;
    }
    const char *arg1 = r->arg1 ? r->arg1 : "", *arg2 = r->arg2 ? r->arg2 : "";
    if (memchr(arg1, 0, r->arg1_len) || (r->op_tag == 9 && memchr(arg2, 0, r->arg2_len))) {
        return false;
    }
    if (r->op_tag != 9 && r->op_tag != 10 && r->op_tag != 11 && r->op_tag != 15) return false;
    uint64_t id = r->req_id;
    if (r->op_tag != 9 && !native_ws_parse_id(arg1, r->arg1_len, &id)) return false;
    NativeWsManager *m = app->ws;
    if (!m) { m = g_new0(NativeWsManager, 1); m->app = app; g_mutex_init(&m->lock); app->ws = m; }
    NativeWs *c = m->connections; while (c && c->id != id) c = c->next;
    if (r->op_tag == 9) {
        if (c) return true;
        size_t count = 0; NativeWs **at = &m->connections;
        while (*at) {
            NativeWs *old = *at;
            if (g_atomic_int_get(&old->done)) { *at = old->next; native_ws_dispose(old); }
            else { count++; at = &old->next; }
        }
        if (count >= 4) { host_send_effect_resp(app, 10, id, 1013, "connection_limit", strlen("connection_limit")); return true; }
        c = g_new0(NativeWs, 1); c->id = id; c->owner = m; c->url = native_ws_copy_span(arg1, r->arg1_len); c->protocol = native_ws_copy_span(arg2, r->arg2_len); c->cancel = g_cancellable_new(); g_mutex_init(&c->write_lock); g_cond_init(&c->write_ready);
        c->next = m->connections; m->connections = c;
        if (pthread_create(&c->thread, NULL, native_ws_run, c)) { native_ws_finish(c, 1006, "thread_error"); g_atomic_int_set(&c->done, 1); } else c->started = true;
    } else if (c) {
        if (g_atomic_int_get(&c->closed) || g_atomic_int_get(&c->closing)) return true;
        size_t n = r->arg2_len;
        if (n > LP_DATA_MAX_BYTES) { native_ws_finish(c, 1009, "message_too_large"); return true; }
        if (r->op_tag == 11) {
            if (!lp_utf8_valid((const uint8_t *)arg2, n)) { native_ws_finish(c, 1007, "invalid_utf8"); return true; }
            unsigned char close[125] = {3, 232}; if (n > 123) { native_ws_finish(c,1009,"close_reason_too_large"); return true; }
            while (n && !lp_utf8_valid((const uint8_t *)arg2, n)) n--;
            memcpy(close + 2, arg2, n); native_ws_request_close(c, 1000, arg2, r->arg2_len, close, n + 2); return true;
        }
        if (r->op_tag == 15) {
            size_t size = 0; unsigned char *raw = native_ws_b64_decode(arg2, n, &size);
            if (!raw) { native_ws_finish(c, 1003, "invalid_base64"); return true; }
            if (size > (LP_DATA_MAX_BYTES/4u)*3u) native_ws_finish(c, 1009, "message_too_large");
            else (void)native_ws_queue(c, 2, r->req_id, raw, size);
            g_free(raw);
        } else if (r->op_tag == 10) {
            if (!lp_utf8_valid((const uint8_t *)arg2, n)) native_ws_finish(c, 1007, "invalid_utf8");
            else (void)native_ws_queue(c, 1, r->req_id, (const unsigned char *)arg2, n);
        }
    } else host_send_effect_resp(app, 10, id, 1006, "not_open", strlen("not_open"));
    return true;
}
static void native_ws_cleanup(HostApp *app) {
    NativeWsManager *m = app->ws; if (!m) return;
    g_mutex_lock(&m->lock); m->stopped = true; if (m->idle) g_source_remove(m->idle); g_mutex_unlock(&m->lock);
    for (NativeWs *c = m->connections; c; c = c->next) native_ws_finish(c, 1000, "shutdown");
    NativeWs *c = m->connections;
    while (c) { NativeWs *next = c->next; native_ws_dispose(c); c = next; }
    NativeWsEvent *e = m->first; while (e) { NativeWsEvent *next = e->next; g_free(e->text); g_free(e); e = next; }
    app->ws = NULL;
    g_mutex_lock(&m->lock); m->cleaned = true; bool dispose = !m->draining; g_mutex_unlock(&m->lock);
    if (dispose) { g_mutex_clear(&m->lock); g_free(m); }
}
