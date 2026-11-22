#ifndef LAKEPORT_TRANSPORT_CURL_H
#define LAKEPORT_TRANSPORT_CURL_H
#define CURL_DISABLE_TYPECHECK
#include "vendor/curl/curl.h"
#include <glib.h>
#include <stdint.h>

/* Internal adapter interface only: never exposed as a Lean pointer/resource. */
typedef struct {
    void *library;
    CURLcode (*global_init)(long);
    curl_version_info_data *(*version_info)(CURLversion);
    CURL *(*easy_init)(void);
    CURLcode (*setopt)(CURL *,CURLoption,...);
    CURLcode (*perform)(CURL *);
    CURLcode (*getinfo)(CURL *,CURLINFO,...);
    void (*cleanup)(CURL *);
    struct curl_slist *(*append)(struct curl_slist *,const char *);
    void (*free_headers)(struct curl_slist *);
    gboolean available;
} CurlAPI;
typedef struct {
    const char *method,*url;
    const guint8 *body;
    gsize body_length,limit;
    gint64 deadline;
    gboolean follow;
    struct curl_slist *headers;
    void *storage;
} TransportCurlRequest;
CurlAPI *lakeport_transport_curl_api(void);
gboolean lakeport_transport_curl_request(const char *,TransportCurlRequest *,int *,const char **);
void lakeport_transport_curl_request_free(TransportCurlRequest *);
gboolean lakeport_transport_curl_slot_acquire(void);
void lakeport_transport_curl_slot_release(void);
gboolean lakeport_transport_linux_pull_invoke(uint64_t,const char *,const char *);
gboolean lakeport_transport_linux_v2_invoke(uint64_t,const char *,const char *);
gboolean lakeport_transport_linux_v2_subscribe(uint64_t,const char *,const char *);
gboolean lakeport_transport_linux_v2_unsubscribe(uint64_t);
void lakeport_transport_linux_subscribe(uint64_t,const char*,const char*,size_t,void*);
void lakeport_transport_linux_unsubscribe(uint64_t,void*);
#endif
