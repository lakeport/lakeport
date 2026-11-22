/*
 * Linux Transport Parity v2 (C11 / libcurl.so.4 + libjson-c.so.5 + GLib/GIO):
 * - Binary & multipart FormData bodies, chunked upload staging
 * - Upload & download progress events (`transfer.progress.v2`) via CURLOPT_XFERINFOFUNCTION
 * - AbortToken cancellation (`abort.transfer.v2`)
 * - Scoped RFC 6265 CookieJar (ephemeral + XDG app-data persistent JSON)
 * - WebSocket v2 (`ws.capabilities.v2`, `ws.connect/send/close.v2`, `ws.events.v2`) via GIO TLS/TCP + RFC 6455
 */
#include "transport_curl.h"
#include "transport_json.h"
#include "lakeport_plugin.h"
#include <glib.h>
#include <gio/gio.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static GMutex tv2_lock;
static gsize tv2_once;
static GHashTable *tv2_progress_subs;   /* uint64_t* -> uint64_t* */
static GHashTable *tv2_ws_subs;         /* uint64_t* -> uint64_t* */
static GHashTable *tv2_aborts;          /* tokenId -> gint* (aborted flag) */
static GHashTable *tv2_uploads;         /* uploadId -> Tv2Upload* */
static GHashTable *tv2_ephemeral_jars;  /* jarId -> GPtrArray(Tv2Cookie*) */
static GHashTable *tv2_persistent_jars; /* jarId -> GPtrArray(Tv2Cookie*) */
static GHashTable *tv2_ws_conns;        /* wsId -> Tv2WsConn* */
static guint64 tv2_upload_seq;

typedef struct {
    char *content_type;
    GByteArray *data;
    gboolean finished;
} Tv2Upload;

typedef struct {
    char *name;
    char *value;
    char *domain;
    char *path;
    gint64 expires_ms; /* -1 if session */
    gboolean secure;
    gboolean http_only;
    char *same_site;
} Tv2Cookie;

typedef struct {
    char *id;
    GSocketConnection *conn;
    GOutputStream *out;
    GMutex write_lock;
    volatile gint closed;
} Tv2WsConn;

static void tv2_cookie_free(gpointer p) {
    Tv2Cookie *c = (Tv2Cookie *)p;
    if (!c) return;
    g_free(c->name); g_free(c->value); g_free(c->domain);
    g_free(c->path); g_free(c->same_site);
    g_free(c);
}

static void tv2_upload_free(gpointer p) {
    Tv2Upload *u = (Tv2Upload *)p;
    if (!u) return;
    g_free(u->content_type);
    if (u->data) g_byte_array_unref(u->data);
    g_free(u);
}

static void tv2_init(void) {
    if (g_once_init_enter(&tv2_once)) {
        tv2_progress_subs = g_hash_table_new_full(g_int64_hash, g_int64_equal, g_free, NULL);
        tv2_ws_subs = g_hash_table_new_full(g_int64_hash, g_int64_equal, g_free, NULL);
        tv2_aborts = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
        tv2_uploads = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, tv2_upload_free);
        tv2_ephemeral_jars = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, (GDestroyNotify)g_ptr_array_unref);
        tv2_persistent_jars = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, (GDestroyNotify)g_ptr_array_unref);
        tv2_ws_conns = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, NULL);
        g_once_init_leave(&tv2_once, 1);
    }
}

static gint64 now_epoch_ms(void) {
    return g_get_real_time() / 1000;
}

static struct json_object *parse_json_any(const char *raw) {
    TransportJSON *j = transport_json_api();
    if (!j->available || !raw) return NULL;
    size_t len = strlen(raw);
    if (len > 1047552 || !g_utf8_validate(raw, (gssize)len, NULL)) return NULL;
    struct json_tokener *tok = j->tokener_new(32);
    if (!tok) return NULL;
    struct json_object *obj = j->parse(tok, raw, (int)len + 1);
    gboolean ok = j->error(tok) == json_tokener_success && obj && j->type(obj) == json_type_object;
    j->tokener_free(tok);
    if (!ok) { if (obj) j->put(obj); return NULL; }
    return obj;
}

static void emit_to_table(GHashTable *subs, const char *json) {
    if (!json) return;
    size_t len = strlen(json);
    g_mutex_lock(&tv2_lock);
    GList *keys = g_hash_table_get_keys(subs);
    GArray *ids = g_array_new(FALSE, FALSE, sizeof(uint64_t));
    for (GList *it = keys; it; it = it->next) {
        uint64_t call = *(uint64_t *)it->data;
        g_array_append_val(ids, call);
    }
    g_list_free(keys);
    g_mutex_unlock(&tv2_lock);
    for (guint i = 0; i < ids->len; i++) {
        uint64_t call = g_array_index(ids, uint64_t, i);
        lakeport_plugin_emit_event(call, json, len);
    }
    g_array_free(ids, TRUE);
}

static gboolean domain_matches(const char *host, const char *domain) {
    if (!host || !domain) return FALSE;
    const char *d = domain[0] == '.' ? domain + 1 : domain;
    size_t hl = strlen(host), dl = strlen(d);
    if (dl == 0 || hl < dl) return FALSE;
    if (hl == dl) return g_ascii_strcasecmp(host, d) == 0;
    return host[hl - dl - 1] == '.' && g_ascii_strcasecmp(host + hl - dl, d) == 0;
}

static gboolean path_matches(const char *req_path, const char *cookie_path) {
    if (!req_path || !*req_path) req_path = "/";
    if (!cookie_path || !*cookie_path) cookie_path = "/";
    if (!strcmp(req_path, cookie_path)) return TRUE;
    size_t cl = strlen(cookie_path);
    if (!strncmp(req_path, cookie_path, cl)) {
        return cookie_path[cl - 1] == '/' || req_path[cl] == '/';
    }
    return FALSE;
}

static char *jar_file_path(const char *jar_id) {
    const char *base = g_get_user_data_dir();
    char *dir = g_build_filename(base ? base : "/tmp", "lakeport", "cookiejars-v2", NULL);
    g_mkdir_with_parents(dir, 0700);
    GString *safe = g_string_new(NULL);
    for (const char *p = jar_id; *p; p++) {
        g_string_append_c(safe, (g_ascii_isalnum(*p) || *p == '-' || *p == '_' || *p == '.') ? *p : '_');
    }
    g_string_append(safe, ".json");
    char *full = g_build_filename(dir, safe->str, NULL);
    g_string_free(safe, TRUE);
    g_free(dir);
    return full;
}

static GPtrArray *load_jar_locked(const char *jar_id, gboolean persistent) {
    GHashTable *map = persistent ? tv2_persistent_jars : tv2_ephemeral_jars;
    GPtrArray *arr = g_hash_table_lookup(map, jar_id);
    if (arr) return arr;
    arr = g_ptr_array_new_with_free_func(tv2_cookie_free);
    if (persistent) {
        char *path = jar_file_path(jar_id);
        char *contents = NULL;
        gsize len = 0;
        if (g_file_get_contents(path, &contents, &len, NULL)) {
            TransportJSON *j = transport_json_api();
            if (j->available) {
                struct json_object *root = parse_json_any(contents);
                struct json_object *list = NULL;
                if (root && j->get(root, "cookies", &list) && j->type(list) == json_type_array && j->array_len && j->array_get) {
                    size_t n = j->array_len(list);
                    for (size_t i = 0; i < n; i++) {
                        struct json_object *item = j->array_get(list, i);
                        if (!item || j->type(item) != json_type_object) continue;
                        const char *cn = transport_json_string(item, "name");
                        const char *cv = transport_json_string(item, "value");
                        const char *cd = transport_json_string(item, "domain");
                        if (!cn || !cv || !cd) continue;
                        Tv2Cookie *c = g_new0(Tv2Cookie, 1);
                        c->name = g_strdup(cn);
                        c->value = g_strdup(cv);
                        c->domain = g_strdup(cd);
                        const char *cp = transport_json_string(item, "path");
                        c->path = g_strdup(cp ? cp : "/");
                        const char *ss = transport_json_string(item, "sameSite");
                        c->same_site = g_strdup(ss ? ss : "lax");
                        guint64 exp = 0;
                        c->expires_ms = transport_json_integer(item, "expiresEpochMs", &exp) ? (gint64)exp : -1;
                        struct json_object *bo = NULL;
                        if (j->get(item, "secure", &bo) && j->type(bo) == json_type_boolean) c->secure = j->number(bo) != 0;
                        if (j->get(item, "httpOnly", &bo) && j->type(bo) == json_type_boolean) c->http_only = j->number(bo) != 0;
                        g_ptr_array_add(arr, c);
                    }
                }
                if (root) j->put(root);
            }
            g_free(contents);
        }
        g_free(path);
    }
    g_hash_table_insert(map, g_strdup(jar_id), arr);
    return arr;
}

static void save_jar_locked(const char *jar_id, gboolean persistent, GPtrArray *arr) {
    if (!persistent) return;
    TransportJSON *j = transport_json_api();
    if (!j->available) return;
    struct json_object *root = j->object();
    struct json_object *jarr = j->array();
    for (guint i = 0; i < arr->len; i++) {
        Tv2Cookie *c = g_ptr_array_index(arr, i);
        struct json_object *o = j->object();
        transport_json_add_text(o, "name", c->name);
        transport_json_add_text(o, "value", c->value);
        transport_json_add_text(o, "domain", c->domain);
        transport_json_add_text(o, "path", c->path);
        j->add(o, "expiresEpochMs", c->expires_ms >= 0 ? j->integer(c->expires_ms) : NULL);
        j->add(o, "secure", j->boolean(c->secure));
        j->add(o, "httpOnly", j->boolean(c->http_only));
        transport_json_add_text(o, "sameSite", c->same_site ? c->same_site : "lax");
        j->append(jarr, o);
    }
    j->add(root, "cookies", jarr);
    char *out = transport_json_output(root);
    if (out) {
        char *path = jar_file_path(jar_id);
        g_file_set_contents(path, out, -1, NULL);
        g_free(path);
        g_free(out);
    }
}

static void tv2_set_cookie(const char *jar_id, gboolean persistent, Tv2Cookie *c) {
    gint64 now = now_epoch_ms();
    g_mutex_lock(&tv2_lock);
    GPtrArray *arr = load_jar_locked(jar_id, persistent);
    for (guint i = 0; i < arr->len; ) {
        Tv2Cookie *ex = g_ptr_array_index(arr, i);
        if (!strcmp(ex->name, c->name) && !strcmp(ex->domain, c->domain) && !strcmp(ex->path, c->path)) {
            g_ptr_array_remove_index(arr, i);
        } else i++;
    }
    if (c->expires_ms < 0 || c->expires_ms > now) {
        g_ptr_array_add(arr, c);
    } else {
        tv2_cookie_free(c);
    }
    save_jar_locked(jar_id, persistent, arr);
    g_mutex_unlock(&tv2_lock);
}

static void parse_and_store_set_cookie(const char *jar_id, gboolean persistent, const char *hdr, const char *host) {
    if (!hdr || !host) return;
    char **parts = g_strsplit(hdr, ";", -1);
    if (!parts || !parts[0]) { g_strfreev(parts); return; }
    char *eq = strchr(parts[0], '=');
    if (!eq || eq == parts[0]) { g_strfreev(parts); return; }
    Tv2Cookie *c = g_new0(Tv2Cookie, 1);
    c->name = g_strstrip(g_strndup(parts[0], (gsize)(eq - parts[0])));
    c->value = g_strstrip(g_strdup(eq + 1));
    c->domain = g_ascii_strdown(host, -1);
    c->path = g_strdup("/");
    c->expires_ms = -1;
    c->same_site = g_strdup("lax");
    for (int i = 1; parts[i]; i++) {
        char *p = g_strstrip(parts[i]);
        char *sep = strchr(p, '=');
        char *k = sep ? g_ascii_strdown(p, (gssize)(sep - p)) : g_ascii_strdown(p, -1);
        g_strstrip(k);
        const char *v = sep ? sep + 1 : "";
        while (*v == ' ' || *v == '\t') v++;
        if (!strcmp(k, "domain") && *v) {
            const char *clean = *v == '.' ? v + 1 : v;
            if (domain_matches(host, clean)) { g_free(c->domain); c->domain = g_ascii_strdown(clean, -1); }
        } else if (!strcmp(k, "path") && *v == '/') {
            g_free(c->path); c->path = g_strdup(v);
        } else if (!strcmp(k, "max-age")) {
            char *end = NULL;
            gint64 secs = g_ascii_strtoll(v, &end, 10);
            if (end && *end == '\0') c->expires_ms = secs <= 0 ? 0 : now_epoch_ms() + secs * 1000;
        } else if (!strcmp(k, "secure")) {
            c->secure = TRUE;
        } else if (!strcmp(k, "httponly")) {
            c->http_only = TRUE;
        } else if (!strcmp(k, "samesite")) {
            g_free(c->same_site); c->same_site = g_ascii_strdown(v, -1);
        }
        g_free(k);
    }
    g_strfreev(parts);
    tv2_set_cookie(jar_id, persistent, c);
}

typedef struct {
    uint64_t call;
    char *transfer_id;
    char *abort_token;
    char *method;
    char *url;
    char *jar_id;
    gboolean use_jar;
    gboolean persistent_jar;
    gboolean follow;
    gboolean report_progress;
    guint64 timeout_ms;
    guint64 max_resp;
    struct curl_slist *headers;
    guint8 *body;
    gsize body_len;
    GByteArray *resp_body;
    struct json_object *resp_headers;
    gsize bytes_uploaded;
    gint *abort_flag;
} Tv2Job;

static void tv2_job_free(Tv2Job *job) {
    if (!job) return;
    CurlAPI *curl = lakeport_transport_curl_api();
    g_free(job->transfer_id); g_free(job->abort_token);
    g_free(job->method); g_free(job->url); g_free(job->jar_id);
    if (job->headers && curl->free_headers) curl->free_headers(job->headers);
    g_free(job->body);
    if (job->resp_body) g_byte_array_unref(job->resp_body);
    if (job->resp_headers) transport_json_api()->put(job->resp_headers);
    g_free(job);
}

static void emit_progress_ev(const char *transfer_id, const char *phase, gint64 bytes, gint64 total) {
    TransportJSON *j = transport_json_api();
    if (!j->available) return;
    struct json_object *o = j->object();
    transport_json_add_text(o, "transferId", transfer_id);
    transport_json_add_text(o, "phase", phase);
    j->add(o, "bytesTransferred", j->integer(bytes));
    j->add(o, "totalBytes", total >= 0 ? j->integer(total) : NULL);
    char *s = transport_json_output(o);
    if (s) { emit_to_table(tv2_progress_subs, s); g_free(s); }
}

static size_t tv2_write_cb(char *ptr, size_t size, size_t nmemb, void *userdata) {
    Tv2Job *job = (Tv2Job *)userdata;
    size_t n = size * nmemb;
    if (job->abort_flag && g_atomic_int_get(job->abort_flag)) return 0;
    if (job->resp_body->len + n > job->max_resp) return 0;
    g_byte_array_append(job->resp_body, (const guint8 *)ptr, (guint)n);
    return n;
}

static size_t tv2_header_cb(char *buf, size_t size, size_t nmemb, void *userdata) {
    Tv2Job *job = (Tv2Job *)userdata;
    size_t n = size * nmemb;
    if (n >= 5 && !g_ascii_strncasecmp(buf, "HTTP/", 5)) return n;
    char *line = g_strndup(buf, n);
    char *colon = strchr(line, ':');
    if (colon) {
        *colon = '\0';
        char *k = g_strstrip(line);
        char *v = g_strstrip(colon + 1);
        if (!g_ascii_strcasecmp(k, "set-cookie")) {
            if (job->use_jar) {
                GUri *uri = g_uri_parse(job->url, G_URI_FLAGS_NONE, NULL);
                const char *host = uri ? g_uri_get_host(uri) : NULL;
                parse_and_store_set_cookie(job->jar_id, job->persistent_jar, v, host);
                if (uri) g_uri_unref(uri);
            }
        } else {
            TransportJSON *j = transport_json_api();
            struct json_object *pair = j->array();
            j->append(pair, transport_json_text(k));
            j->append(pair, transport_json_text(v));
            j->append(job->resp_headers, pair);
        }
    }
    g_free(line);
    return n;
}

static int tv2_xfer_cb(void *clientp, curl_off_t dltotal, curl_off_t dlnow, curl_off_t ultotal, curl_off_t ulnow) {
    Tv2Job *job = (Tv2Job *)clientp;
    if (job->abort_flag && g_atomic_int_get(job->abort_flag)) return 1;
    if (ulnow > 0) job->bytes_uploaded = (gsize)ulnow;
    if (job->report_progress) {
        if (ultotal > 0 && ulnow > 0 && dlnow == 0) {
            emit_progress_ev(job->transfer_id, "uploading", (gint64)ulnow, (gint64)ultotal);
        } else if (dlnow > 0) {
            emit_progress_ev(job->transfer_id, "downloading", (gint64)dlnow, dltotal > 0 ? (gint64)dltotal : -1);
        }
    }
    return 0;
}

static gpointer tv2_worker(gpointer data) {
    Tv2Job *job = (Tv2Job *)data;
    CurlAPI *curl = lakeport_transport_curl_api();
    TransportJSON *j = transport_json_api();
    CURL *easy = curl->easy_init();
    if (!easy) {
        lakeport_plugin_reject(job->call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "curl_easy_init failed", 21);
        tv2_job_free(job);
        return NULL;
    }
    curl->setopt(easy, CURLOPT_URL, job->url);
    curl->setopt(easy, CURLOPT_CUSTOMREQUEST, job->method);
    curl->setopt(easy, CURLOPT_FOLLOWLOCATION, job->follow ? 1L : 0L);
    curl->setopt(easy, CURLOPT_MAXREDIRS, 10L);
    curl->setopt(easy, CURLOPT_TIMEOUT_MS, (long)job->timeout_ms);
    curl->setopt(easy, CURLOPT_NOSIGNAL, 1L);
    curl->setopt(easy, CURLOPT_SSL_VERIFYPEER, 1L);
    curl->setopt(easy, CURLOPT_SSL_VERIFYHOST, 2L);
    curl->setopt(easy, CURLOPT_WRITEFUNCTION, tv2_write_cb);
    curl->setopt(easy, CURLOPT_WRITEDATA, job);
    curl->setopt(easy, CURLOPT_HEADERFUNCTION, tv2_header_cb);
    curl->setopt(easy, CURLOPT_HEADERDATA, job);
    curl->setopt(easy, CURLOPT_NOPROGRESS, 0L);
    curl->setopt(easy, CURLOPT_XFERINFOFUNCTION, tv2_xfer_cb);
    curl->setopt(easy, CURLOPT_XFERINFODATA, job);
    if (job->headers) curl->setopt(easy, CURLOPT_HTTPHEADER, job->headers);
    if (job->body && job->body_len > 0 && strcmp(job->method, "GET") && strcmp(job->method, "HEAD")) {
        curl->setopt(easy, CURLOPT_POSTFIELDS, job->body);
        curl->setopt(easy, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)job->body_len);
    }

    CURLcode rc = curl->perform(easy);
    if (job->abort_flag && g_atomic_int_get(job->abort_flag)) {
        lakeport_plugin_reject(job->call, LAKEPORT_PLUGIN_ERR_CANCELLED, "CANCELLED_UNKNOWN_OUTCOME", 25);
    } else if (rc != CURLE_OK) {
        const char *msg = rc == CURLE_OPERATION_TIMEDOUT ? "TIMEOUT_UNKNOWN_OUTCOME" : "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME";
        lakeport_plugin_reject(job->call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg, strlen(msg));
    } else {
        long status = 0;
        char *eff_url = NULL;
        curl->getinfo(easy, CURLINFO_RESPONSE_CODE, &status);
        curl->getinfo(easy, CURLINFO_EFFECTIVE_URL, &eff_url);
        if (job->report_progress) {
            emit_progress_ev(job->transfer_id, "complete", (gint64)job->resp_body->len, (gint64)job->resp_body->len);
        }
        char *b64 = g_base64_encode(job->resp_body->data, job->resp_body->len);
        struct json_object *out = j->object();
        j->add(out, "status", j->integer((int64_t)status));
        transport_json_add_text(out, "url", eff_url ? eff_url : job->url);
        j->add(out, "headers", job->resp_headers);
        job->resp_headers = NULL;
        transport_json_add_text(out, "bodyBase64", b64 ? b64 : "");
        j->add(out, "bytesUploaded", j->integer((int64_t)(job->bytes_uploaded ? job->bytes_uploaded : job->body_len)));
        j->add(out, "bytesDownloaded", j->integer((int64_t)job->resp_body->len));
        g_free(b64);
        char *json_str = transport_json_output(out);
        if (json_str) {
            lakeport_plugin_resolve(job->call, json_str, strlen(json_str));
            g_free(json_str);
        } else {
            lakeport_plugin_reject(job->call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "RESPONSE_WIRE_LIMIT", 19);
        }
    }
    curl->cleanup(easy);
    tv2_job_free(job);
    return NULL;
}

static gboolean ws_send_frame(Tv2WsConn *c, guint8 opcode, const guint8 *payload, gsize len) {
    if (!c || g_atomic_int_get(&c->closed)) return FALSE;
    g_mutex_lock(&c->write_lock);
    guint8 hdr[14];
    gsize hlen = 0;
    hdr[hlen++] = (guint8)(0x80 | (opcode & 0x0F));
    if (len < 126) {
        hdr[hlen++] = (guint8)(0x80 | len);
    } else if (len <= 65535) {
        hdr[hlen++] = 0x80 | 126;
        hdr[hlen++] = (guint8)((len >> 8) & 0xFF);
        hdr[hlen++] = (guint8)(len & 0xFF);
    } else {
        hdr[hlen++] = 0x80 | 127;
        for (int i = 7; i >= 0; i--) hdr[hlen++] = (guint8)((len >> (8 * i)) & 0xFF);
    }
    guint8 mask[4];
    guint32 r = g_random_int();
    memcpy(mask, &r, 4);
    memcpy(hdr + hlen, mask, 4);
    hlen += 4;
    guint8 *masked = len ? g_malloc(len) : NULL;
    for (gsize i = 0; i < len; i++) masked[i] = payload[i] ^ mask[i & 3];
    gboolean ok = g_output_stream_write_all(c->out, hdr, hlen, NULL, NULL, NULL);
    if (ok && len > 0) ok = g_output_stream_write_all(c->out, masked, len, NULL, NULL, NULL);
    g_free(masked);
    g_mutex_unlock(&c->write_lock);
    return ok;
}

typedef struct {
    char *id;
    char *url;
} Tv2WsArg;

static gboolean read_exact_gio(GInputStream *in, guint8 *buf, gsize len) {
    gsize done = 0;
    while (done < len) {
        gssize n = g_input_stream_read(in, buf + done, len - done, NULL, NULL);
        if (n <= 0) return FALSE;
        done += (gsize)n;
    }
    return TRUE;
}

static gpointer tv2_ws_thread(gpointer data) {
    Tv2WsArg *arg = (Tv2WsArg *)data;
    TransportJSON *j = transport_json_api();
    GUri *uri = g_uri_parse(arg->url, G_URI_FLAGS_NONE, NULL);
    if (!uri || !g_uri_get_host(uri)) {
        if (uri) g_uri_unref(uri);
        g_free(arg->id); g_free(arg->url); g_free(arg);
        return NULL;
    }
    gboolean tls = !g_ascii_strcasecmp(g_uri_get_scheme(uri), "wss");
    const char *host = g_uri_get_host(uri);
    int port = g_uri_get_port(uri) > 0 ? g_uri_get_port(uri) : (tls ? 443 : 80);
    const char *path = g_uri_get_path(uri);
    if (!path || !*path) path = "/";

    GSocketClient *client = g_socket_client_new();
    g_socket_client_set_tls(client, tls);
    GSocketConnection *conn = g_socket_client_connect_to_host(client, host, (guint16)port, NULL, NULL);
    g_object_unref(client);
    if (!conn) {
        struct json_object *cls = j->object();
        transport_json_add_text(cls, "id", arg->id);
        transport_json_add_text(cls, "type", "close");
        j->add(cls, "code", j->integer(1006));
        transport_json_add_text(cls, "reason", "connect_failed");
        char *s = transport_json_output(cls);
        if (s) { emit_to_table(tv2_ws_subs, s); g_free(s); }
        g_uri_unref(uri); g_free(arg->id); g_free(arg->url); g_free(arg);
        return NULL;
    }

    guint8 key_raw[16];
    for (int i = 0; i < 4; i++) { guint32 r = g_random_int(); memcpy(key_raw + i * 4, &r, 4); }
    char *key = g_base64_encode(key_raw, 16);
    char *req = g_strdup_printf(
        "GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
        "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n",
        path, host, port, key);
    GOutputStream *out = g_io_stream_get_output_stream(G_IO_STREAM(conn));
    GInputStream *in = g_io_stream_get_input_stream(G_IO_STREAM(conn));
    gboolean ok = g_output_stream_write_all(out, req, strlen(req), NULL, NULL, NULL);
    g_free(req); g_free(key); g_uri_unref(uri);

    /* Read HTTP upgrade response headers until \r\n\r\n */
    GString *hdr = g_string_new(NULL);
    while (ok && hdr->len < 16384) {
        char ch;
        gssize n = g_input_stream_read(in, &ch, 1, NULL, NULL);
        if (n <= 0) { ok = FALSE; break; }
        g_string_append_c(hdr, ch);
        if (hdr->len >= 4 && !memcmp(hdr->str + hdr->len - 4, "\r\n\r\n", 4)) break;
    }
    if (!ok || !strstr(hdr->str, " 101")) {
        g_string_free(hdr, TRUE);
        g_object_unref(conn);
        struct json_object *cls = j->object();
        transport_json_add_text(cls, "id", arg->id);
        transport_json_add_text(cls, "type", "close");
        j->add(cls, "code", j->integer(1006));
        transport_json_add_text(cls, "reason", "handshake_failed");
        char *s = transport_json_output(cls);
        if (s) { emit_to_table(tv2_ws_subs, s); g_free(s); }
        g_free(arg->id); g_free(arg->url); g_free(arg);
        return NULL;
    }
    g_string_free(hdr, TRUE);

    Tv2WsConn *ws = g_new0(Tv2WsConn, 1);
    ws->id = g_strdup(arg->id);
    ws->conn = conn;
    ws->out = out;
    g_mutex_init(&ws->write_lock);
    g_mutex_lock(&tv2_lock);
    g_hash_table_insert(tv2_ws_conns, g_strdup(ws->id), ws);
    g_mutex_unlock(&tv2_lock);

    struct json_object *open_ev = j->object();
    transport_json_add_text(open_ev, "id", ws->id);
    transport_json_add_text(open_ev, "type", "open");
    transport_json_add_text(open_ev, "protocol", "");
    char *os = transport_json_output(open_ev);
    if (os) { emit_to_table(tv2_ws_subs, os); g_free(os); }

    while (!g_atomic_int_get(&ws->closed)) {
        guint8 h2[2];
        if (!read_exact_gio(in, h2, 2)) break;
        guint8 opcode = h2[0] & 0x0F;
        guint64 flen = h2[1] & 0x7F;
        if (flen == 126) {
            guint8 ext[2]; if (!read_exact_gio(in, ext, 2)) break;
            flen = ((guint64)ext[0] << 8) | ext[1];
        } else if (flen == 127) {
            guint8 ext[8]; if (!read_exact_gio(in, ext, 8)) break;
            flen = 0; for (int i = 0; i < 8; i++) flen = (flen << 8) | ext[i];
        }
        if (flen > 1048576) break;
        guint8 *buf = g_malloc0((gsize)flen + 1);
        if (flen > 0 && !read_exact_gio(in, buf, (gsize)flen)) { g_free(buf); break; }
        if (opcode == 0x1) {
            struct json_object *ev = j->object();
            transport_json_add_text(ev, "id", ws->id);
            transport_json_add_text(ev, "type", "text");
            j->add(ev, "data", j->new_string((const char *)buf, (int)flen));
            char *es = transport_json_output(ev);
            if (es) { emit_to_table(tv2_ws_subs, es); g_free(es); }
        } else if (opcode == 0x2) {
            char *b64 = g_base64_encode(buf, (gsize)flen);
            struct json_object *ev = j->object();
            transport_json_add_text(ev, "id", ws->id);
            transport_json_add_text(ev, "type", "binary");
            transport_json_add_text(ev, "dataBase64", b64 ? b64 : "");
            g_free(b64);
            char *es = transport_json_output(ev);
            if (es) { emit_to_table(tv2_ws_subs, es); g_free(es); }
        } else if (opcode == 0x9) {
            ws_send_frame(ws, 0xA, buf, (gsize)flen);
        } else if (opcode == 0x8) {
            g_free(buf);
            break;
        }
        g_free(buf);
    }

    g_atomic_int_set(&ws->closed, 1);
    g_mutex_lock(&tv2_lock);
    g_hash_table_remove(tv2_ws_conns, ws->id);
    g_mutex_unlock(&tv2_lock);

    struct json_object *cls = j->object();
    transport_json_add_text(cls, "id", ws->id);
    transport_json_add_text(cls, "type", "close");
    j->add(cls, "code", j->integer(1000));
    transport_json_add_text(cls, "reason", "closed");
    char *cs = transport_json_output(cls);
    if (cs) { emit_to_table(tv2_ws_subs, cs); g_free(cs); }

    g_io_stream_close(G_IO_STREAM(ws->conn), NULL, NULL);
    g_object_unref(ws->conn);
    g_mutex_clear(&ws->write_lock);
    g_free(ws->id); g_free(ws);
    g_free(arg->id); g_free(arg->url); g_free(arg);
    return NULL;
}

gboolean lakeport_transport_linux_v2_subscribe(uint64_t call, const char *event, const char *payload) {
    (void)payload;
    tv2_init();
    if (!strcmp(event, "transfer.progress.v2")) {
        g_mutex_lock(&tv2_lock);
        uint64_t *k = g_new(uint64_t, 1); *k = call;
        g_hash_table_insert(tv2_progress_subs, k, k);
        g_mutex_unlock(&tv2_lock);
        return TRUE;
    }
    if (!strcmp(event, "ws.events.v2")) {
        g_mutex_lock(&tv2_lock);
        uint64_t *k = g_new(uint64_t, 1); *k = call;
        g_hash_table_insert(tv2_ws_subs, k, k);
        g_mutex_unlock(&tv2_lock);
        return TRUE;
    }
    return FALSE;
}

gboolean lakeport_transport_linux_v2_unsubscribe(uint64_t call) {
    tv2_init();
    g_mutex_lock(&tv2_lock);
    gboolean r1 = g_hash_table_remove(tv2_progress_subs, &call);
    gboolean r2 = g_hash_table_remove(tv2_ws_subs, &call);
    g_mutex_unlock(&tv2_lock);
    return r1 || r2;
}

gboolean lakeport_transport_linux_v2_invoke(uint64_t call, const char *name, const char *payload) {
    tv2_init();
    CurlAPI *curl = lakeport_transport_curl_api();
    TransportJSON *j = transport_json_api();

    if (!strcmp(name, "capabilities.transfer.v2")) {
        const char *cap = (curl->available && j->available) ? "http-transfer.v2" : "";
        lakeport_plugin_resolve(call, cap, strlen(cap));
        return TRUE;
    }
    if (!strcmp(name, "ws.capabilities.v2")) {
        const char *cap = j->available ? "ws.v2" : "";
        lakeport_plugin_resolve(call, cap, strlen(cap));
        return TRUE;
    }
    if (!strcmp(name, "abort.transfer.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *tok = p ? transport_json_string(p, "tokenId") : NULL;
        if (!tok) { if (p) j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "tokenId required", 16); return TRUE; }
        g_mutex_lock(&tv2_lock);
        gint *flag = g_hash_table_lookup(tv2_aborts, tok);
        if (flag) g_atomic_int_set(flag, 1);
        g_mutex_unlock(&tv2_lock);
        j->put(p);
        lakeport_plugin_resolve(call, flag ? "1" : "0", 1);
        return TRUE;
    }
    if (!strcmp(name, "upload.open.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *ct = p ? transport_json_string(p, "contentType") : NULL;
        g_mutex_lock(&tv2_lock);
        char *uid = g_strdup_printf("up-%" G_GUINT64_FORMAT, ++tv2_upload_seq);
        Tv2Upload *u = g_new0(Tv2Upload, 1);
        u->content_type = g_strdup(ct ? ct : "application/octet-stream");
        u->data = g_byte_array_new();
        g_hash_table_insert(tv2_uploads, g_strdup(uid), u);
        g_mutex_unlock(&tv2_lock);
        if (p) j->put(p);
        struct json_object *res = j->object();
        transport_json_add_text(res, "uploadId", uid);
        g_free(uid);
        char *s = transport_json_output(res);
        lakeport_plugin_resolve(call, s, strlen(s));
        g_free(s);
        return TRUE;
    }
    if (!strcmp(name, "upload.chunk.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *uid = p ? transport_json_string(p, "uploadId") : NULL;
        const char *b64 = p ? transport_json_string(p, "dataBase64") : NULL;
        if (!uid || !b64) { if (p) j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid upload chunk", 20); return TRUE; }
        gsize decoded_len = 0;
        guchar *decoded = g_base64_decode(b64, &decoded_len);
        g_mutex_lock(&tv2_lock);
        Tv2Upload *u = g_hash_table_lookup(tv2_uploads, uid);
        if (!u || u->finished) {
            g_mutex_unlock(&tv2_lock); g_free(decoded); j->put(p);
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "unknown uploadId", 16);
            return TRUE;
        }
        g_byte_array_append(u->data, decoded, (guint)decoded_len);
        gsize total = u->data->len;
        g_mutex_unlock(&tv2_lock);
        g_free(decoded); j->put(p);
        struct json_object *res = j->object();
        j->add(res, "totalBytes", j->integer((int64_t)total));
        char *s = transport_json_output(res);
        lakeport_plugin_resolve(call, s, strlen(s));
        g_free(s);
        return TRUE;
    }
    if (!strcmp(name, "upload.finish.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *uid = p ? transport_json_string(p, "uploadId") : NULL;
        g_mutex_lock(&tv2_lock);
        Tv2Upload *u = uid ? g_hash_table_lookup(tv2_uploads, uid) : NULL;
        gsize total = 0;
        if (u) { u->finished = TRUE; total = u->data->len; }
        g_mutex_unlock(&tv2_lock);
        if (p) j->put(p);
        if (!u) { lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "unknown uploadId", 16); return TRUE; }
        struct json_object *res = j->object();
        j->add(res, "totalBytes", j->integer((int64_t)total));
        char *s = transport_json_output(res);
        lakeport_plugin_resolve(call, s, strlen(s));
        g_free(s);
        return TRUE;
    }
    if (!strcmp(name, "cookies.set.v2")) {
        struct json_object *p = parse_json_any(payload);
        struct json_object *co = NULL;
        const char *jar = p ? transport_json_string(p, "jarId") : NULL;
        if (!p || !jar || !j->get(p, "cookie", &co) || j->type(co) != json_type_object) {
            if (p) j->put(p);
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid cookies.set", 19);
            return TRUE;
        }
        const char *cname = transport_json_string(co, "name");
        const char *cval = transport_json_string(co, "value");
        const char *cdom = transport_json_string(co, "domain");
        const char *cpath = transport_json_string(co, "path");
        if (!cname || !cval || !cdom) { j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid cookie", 14); return TRUE; }
        struct json_object *pers_o = NULL;
        gboolean persistent = TRUE;
        if (j->get(p, "persistent", &pers_o) && j->type(pers_o) == json_type_boolean) persistent = (gboolean)j->number(pers_o);
        Tv2Cookie *c = g_new0(Tv2Cookie, 1);
        c->name = g_strdup(cname); c->value = g_strdup(cval); c->domain = g_strdup(cdom);
        c->path = g_strdup(cpath ? cpath : "/");
        guint64 exp = 0;
        c->expires_ms = transport_json_integer(co, "expiresEpochMs", &exp) ? (gint64)exp : -1;
        struct json_object *bo = NULL;
        if (j->get(co, "secure", &bo) && j->type(bo) == json_type_boolean) c->secure = j->number(bo) != 0;
        if (j->get(co, "httpOnly", &bo) && j->type(bo) == json_type_boolean) c->http_only = j->number(bo) != 0;
        const char *ss = transport_json_string(co, "sameSite");
        c->same_site = g_strdup(ss ? ss : "lax");
        tv2_set_cookie(jar, persistent, c);
        j->put(p);
        lakeport_plugin_resolve(call, "1", 1);
        return TRUE;
    }
    if (!strcmp(name, "cookies.get.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *jar = p ? transport_json_string(p, "jarId") : NULL;
        const char *url_s = p ? transport_json_string(p, "url") : NULL;
        GUri *uri = url_s ? g_uri_parse(url_s, G_URI_FLAGS_NONE, NULL) : NULL;
        if (!p || !jar || !uri || !g_uri_get_host(uri)) {
            if (uri) g_uri_unref(uri);
            if (p) j->put(p);
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid cookies.get", 19);
            return TRUE;
        }
        struct json_object *pers_o = NULL;
        gboolean persistent = TRUE;
        if (j->get(p, "persistent", &pers_o) && j->type(pers_o) == json_type_boolean) persistent = j->number(pers_o) != 0;
        gboolean is_https = !g_ascii_strcasecmp(g_uri_get_scheme(uri), "https");
        const char *host = g_uri_get_host(uri);
        const char *path = g_uri_get_path(uri);
        gint64 now = now_epoch_ms();
        struct json_object *res = j->object();
        struct json_object *jarr = j->array();
        g_mutex_lock(&tv2_lock);
        GPtrArray *arr = load_jar_locked(jar, persistent);
        for (guint i = 0; i < arr->len; i++) {
            Tv2Cookie *c = g_ptr_array_index(arr, i);
            if (c->secure && !is_https) continue;
            if (c->expires_ms >= 0 && now >= c->expires_ms) continue;
            if (!domain_matches(host, c->domain) || !path_matches(path, c->path)) continue;
            struct json_object *o = j->object();
            transport_json_add_text(o, "name", c->name);
            transport_json_add_text(o, "value", c->value);
            transport_json_add_text(o, "domain", c->domain);
            transport_json_add_text(o, "path", c->path);
            j->add(o, "expiresEpochMs", c->expires_ms >= 0 ? j->integer(c->expires_ms) : NULL);
            j->add(o, "secure", j->boolean(c->secure));
            j->add(o, "httpOnly", j->boolean(c->http_only));
            transport_json_add_text(o, "sameSite", c->same_site ? c->same_site : "lax");
            j->append(jarr, o);
        }
        g_mutex_unlock(&tv2_lock);
        g_uri_unref(uri); j->put(p);
        j->add(res, "cookies", jarr);
        char *s = transport_json_output(res);
        lakeport_plugin_resolve(call, s, strlen(s));
        g_free(s);
        return TRUE;
    }
    if (!strcmp(name, "cookies.clear.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *jar = p ? transport_json_string(p, "jarId") : NULL;
        if (!jar) { if (p) j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "jarId required", 14); return TRUE; }
        struct json_object *pers_o = NULL;
        gboolean persistent = TRUE;
        if (j->get(p, "persistent", &pers_o) && j->type(pers_o) == json_type_boolean) persistent = j->number(pers_o) != 0;
        g_mutex_lock(&tv2_lock);
        GPtrArray *arr = load_jar_locked(jar, persistent);
        g_ptr_array_set_size(arr, 0);
        save_jar_locked(jar, persistent, arr);
        g_mutex_unlock(&tv2_lock);
        j->put(p);
        lakeport_plugin_resolve(call, "1", 1);
        return TRUE;
    }
    if (!strcmp(name, "transfer.v2")) {
        if (!curl->available || !j->available) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "libcurl or libjson-c unavailable", 32);
            return TRUE;
        }
        struct json_object *p = parse_json_any(payload);
        const char *schema = p ? transport_json_string(p, "schema") : NULL;
        const char *tid = p ? transport_json_string(p, "id") : NULL;
        const char *m = p ? transport_json_string(p, "method") : NULL;
        const char *url = p ? transport_json_string(p, "url") : NULL;
        if (!p || !schema || strcmp(schema, "lakeport.transfer.request/2") || !tid || !m || !url) {
            if (p) j->put(p);
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid transfer.v2 request", 27);
            return TRUE;
        }
        Tv2Job *job = g_new0(Tv2Job, 1);
        job->call = call;
        job->transfer_id = g_strdup(tid);
        const char *tok = transport_json_string(p, "abortToken");
        job->abort_token = g_strdup(tok ? tok : tid);
        job->method = g_strdup(m);
        job->url = g_strdup(url);
        job->timeout_ms = 30000;
        job->max_resp = 8388608;
        transport_json_integer(p, "timeoutMs", &job->timeout_ms);
        transport_json_integer(p, "maxResponseBytes", &job->max_resp);
        struct json_object *bo = NULL;
        job->follow = TRUE;
        if (j->get(p, "followRedirects", &bo) && j->type(bo) == json_type_boolean) job->follow = j->number(bo) != 0;
        if (j->get(p, "reportProgress", &bo) && j->type(bo) == json_type_boolean) job->report_progress = j->number(bo) != 0;
        job->resp_body = g_byte_array_new();
        job->resp_headers = j->array();

        /* Custom request headers */
        struct json_object *hdrs_o = NULL;
        if (j->get(p, "headers", &hdrs_o) && j->type(hdrs_o) == json_type_array && j->array_len && j->array_get) {
            size_t hn = j->array_len(hdrs_o);
            for (size_t hi = 0; hi < hn; hi++) {
                struct json_object *pair = j->array_get(hdrs_o, hi);
                if (!pair || j->type(pair) != json_type_array || j->array_len(pair) != 2) continue;
                struct json_object *ko = j->array_get(pair, 0);
                struct json_object *vo = j->array_get(pair, 1);
                if (ko && vo && j->type(ko) == json_type_string && j->type(vo) == json_type_string) {
                    char *line = g_strdup_printf("%s: %s", j->string(ko), j->string(vo));
                    job->headers = curl->append(job->headers, line);
                    g_free(line);
                }
            }
        }

        /* Body */
        struct json_object *body_o = NULL;
        if (j->get(p, "body", &body_o) && j->type(body_o) == json_type_object) {
            const char *kind = transport_json_string(body_o, "kind");
            if (kind && !strcmp(kind, "bytes")) {
                const char *b64 = transport_json_string(body_o, "dataBase64");
                if (b64 && *b64) job->body = g_base64_decode(b64, &job->body_len);
                const char *ct = transport_json_string(body_o, "contentType");
                if (ct && *ct) {
                    char *ct_hdr = g_strdup_printf("Content-Type: %s", ct);
                    job->headers = curl->append(job->headers, ct_hdr);
                    g_free(ct_hdr);
                }
            } else if (kind && !strcmp(kind, "multipart") && j->array_len && j->array_get) {
                const char *boundary = transport_json_string(body_o, "boundary");
                if (!boundary || !*boundary) boundary = "----LakeportBoundary7MA4YWxkTrZu0gW";
                struct json_object *parts_o = NULL;
                GByteArray *mp = g_byte_array_new();
                if (j->get(body_o, "parts", &parts_o) && j->type(parts_o) == json_type_array) {
                    size_t pn = j->array_len(parts_o);
                    for (size_t pi = 0; pi < pn; pi++) {
                        struct json_object *part = j->array_get(parts_o, pi);
                        if (!part || j->type(part) != json_type_object) continue;
                        const char *pkind = transport_json_string(part, "kind");
                        const char *pname = transport_json_string(part, "name");
                        if (!pkind || !pname) continue;
                        if (!strcmp(pkind, "field")) {
                            const char *val = transport_json_string(part, "value");
                            char *hdr = g_strdup_printf("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n",
                                boundary, pname, val ? val : "");
                            g_byte_array_append(mp, (const guint8 *)hdr, (guint)strlen(hdr));
                            g_free(hdr);
                        } else if (!strcmp(pkind, "file")) {
                            const char *fname = transport_json_string(part, "filename");
                            const char *ct = transport_json_string(part, "contentType");
                            const char *b64 = transport_json_string(part, "dataBase64");
                            char *hdr = g_strdup_printf("--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: %s\r\n\r\n",
                                boundary, pname, fname ? fname : "file", ct ? ct : "application/octet-stream");
                            g_byte_array_append(mp, (const guint8 *)hdr, (guint)strlen(hdr));
                            g_free(hdr);
                            if (b64 && *b64) {
                                gsize blen = 0;
                                guchar *raw = g_base64_decode(b64, &blen);
                                if (raw && blen > 0) g_byte_array_append(mp, raw, (guint)blen);
                                g_free(raw);
                            }
                            g_byte_array_append(mp, (const guint8 *)"\r\n", 2);
                        }
                    }
                }
                char *end = g_strdup_printf("--%s--\r\n", boundary);
                g_byte_array_append(mp, (const guint8 *)end, (guint)strlen(end));
                g_free(end);
                job->body_len = mp->len;
                job->body = g_byte_array_free(mp, FALSE);
                char *ct_hdr = g_strdup_printf("Content-Type: multipart/form-data; boundary=%s", boundary);
                job->headers = curl->append(job->headers, ct_hdr);
                g_free(ct_hdr);
            } else if (kind && !strcmp(kind, "chunkedUpload")) {
                const char *uid = transport_json_string(body_o, "uploadId");
                g_mutex_lock(&tv2_lock);
                Tv2Upload *u = uid ? g_hash_table_lookup(tv2_uploads, uid) : NULL;
                if (u) {
                    job->body_len = u->data->len;
                    job->body = g_memdup2(u->data->data, u->data->len);
                    char *ct_hdr = g_strdup_printf("Content-Type: %s", u->content_type);
                    job->headers = curl->append(job->headers, ct_hdr);
                    g_free(ct_hdr);
                    g_hash_table_remove(tv2_uploads, uid);
                }
                g_mutex_unlock(&tv2_lock);
            }
        }

        /* Cookie policy */
        struct json_object *cp = NULL;
        if (j->get(p, "cookiePolicy", &cp) && j->type(cp) == json_type_object) {
            const char *mode = transport_json_string(cp, "mode");
            const char *jar = transport_json_string(cp, "jarId");
            if (mode && jar && (!strcmp(mode, "ephemeral") || !strcmp(mode, "persistent"))) {
                job->use_jar = TRUE;
                job->persistent_jar = !strcmp(mode, "persistent");
                job->jar_id = g_strdup(jar);
                GUri *uri = g_uri_parse(job->url, G_URI_FLAGS_NONE, NULL);
                if (uri && g_uri_get_host(uri)) {
                    gboolean is_https = !g_ascii_strcasecmp(g_uri_get_scheme(uri), "https");
                    GString *ch = g_string_new("Cookie: ");
                    gboolean any = FALSE;
                    gint64 now = now_epoch_ms();
                    g_mutex_lock(&tv2_lock);
                    GPtrArray *arr = load_jar_locked(jar, job->persistent_jar);
                    for (guint i = 0; i < arr->len; i++) {
                        Tv2Cookie *c = g_ptr_array_index(arr, i);
                        if (c->secure && !is_https) continue;
                        if (c->expires_ms >= 0 && now >= c->expires_ms) continue;
                        if (!domain_matches(g_uri_get_host(uri), c->domain) || !path_matches(g_uri_get_path(uri), c->path)) continue;
                        if (any) g_string_append(ch, "; ");
                        g_string_append_printf(ch, "%s=%s", c->name, c->value);
                        any = TRUE;
                    }
                    g_mutex_unlock(&tv2_lock);
                    if (any) job->headers = curl->append(job->headers, ch->str);
                    g_string_free(ch, TRUE);
                }
                if (uri) g_uri_unref(uri);
            }
        }

        g_mutex_lock(&tv2_lock);
        gint *flag = g_hash_table_lookup(tv2_aborts, job->abort_token);
        if (!flag) {
            flag = g_new0(gint, 1);
            g_hash_table_insert(tv2_aborts, g_strdup(job->abort_token), flag);
        }
        job->abort_flag = flag;
        g_mutex_unlock(&tv2_lock);
        j->put(p);

        GThread *th = g_thread_new("lakeport-transfer-v2", tv2_worker, job);
        g_thread_unref(th);
        return TRUE;
    }
    if (!strcmp(name, "ws.connect.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *id = p ? transport_json_string(p, "id") : NULL;
        const char *url = p ? transport_json_string(p, "url") : NULL;
        if (!id || !url) { if (p) j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid ws.connect.v2", 21); return TRUE; }
        Tv2WsArg *arg = g_new0(Tv2WsArg, 1);
        arg->id = g_strdup(id); arg->url = g_strdup(url);
        j->put(p);
        GThread *th = g_thread_new("lakeport-ws-v2", tv2_ws_thread, arg);
        g_thread_unref(th);
        lakeport_plugin_resolve(call, "1", 1);
        return TRUE;
    }
    if (!strcmp(name, "ws.send.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *id = p ? transport_json_string(p, "id") : NULL;
        const char *kind = p ? transport_json_string(p, "kind") : NULL;
        g_mutex_lock(&tv2_lock);
        Tv2WsConn *ws = id ? g_hash_table_lookup(tv2_ws_conns, id) : NULL;
        g_mutex_unlock(&tv2_lock);
        if (!ws || !kind) { if (p) j->put(p); lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "socket not open", 15); return TRUE; }
        gboolean ok = FALSE;
        if (!strcmp(kind, "text")) {
            const char *txt = transport_json_string(p, "data");
            if (txt) ok = ws_send_frame(ws, 0x1, (const guint8 *)txt, strlen(txt));
        } else if (!strcmp(kind, "binary")) {
            const char *b64 = transport_json_string(p, "dataBase64");
            if (b64) {
                gsize blen = 0; guchar *b = g_base64_decode(b64, &blen);
                ok = ws_send_frame(ws, 0x2, b, blen);
                g_free(b);
            }
        }
        j->put(p);
        if (ok) lakeport_plugin_resolve(call, "1", 1);
        else lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "ws send failed", 14);
        return TRUE;
    }
    if (!strcmp(name, "ws.close.v2")) {
        struct json_object *p = parse_json_any(payload);
        const char *id = p ? transport_json_string(p, "id") : NULL;
        g_mutex_lock(&tv2_lock);
        Tv2WsConn *ws = id ? g_hash_table_lookup(tv2_ws_conns, id) : NULL;
        g_mutex_unlock(&tv2_lock);
        if (ws) {
            g_atomic_int_set(&ws->closed, 1);
            ws_send_frame(ws, 0x8, NULL, 0);
            g_io_stream_close(G_IO_STREAM(ws->conn), NULL, NULL);
        }
        if (p) j->put(p);
        lakeport_plugin_resolve(call, ws ? "1" : "0", 1);
        return TRUE;
    }
    return FALSE;
}
