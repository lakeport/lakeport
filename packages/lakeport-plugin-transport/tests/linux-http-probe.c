#ifndef LAKEPORT_PLUGIN_NO_GTK
#define LAKEPORT_PLUGIN_NO_GTK
#endif
#include "lakeport_plugin.h"
#include "lp_native_pure.h"
#include <glib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static LakeportPluginInvokeFn invoke;
static void *context;
static LakeportPluginSubscribeFn subscribe_fn;
static LakeportPluginUnsubscribeFn unsubscribe_fn;
static GMutex lock;
static GCond finished;
static gboolean done;
static gboolean server_mode;
extern void lakeport_transport_linux_register(void);
#ifdef LAKEPORT_TRANSPORT_TEST
extern char *lakeport_transport_linux_pull_snapshot(const char *id);
extern unsigned lakeport_transport_curl_test_slots(void);
#endif
bool lakeport_register_plugin(const char *id,LakeportPluginInvokeFn call,LakeportPluginSubscribeFn sub,LakeportPluginUnsubscribeFn unsub,void *data){
    (void)id;subscribe_fn=sub;unsubscribe_fn=unsub;invoke=call;context=data;return true;
}
bool lakeport_plugin_resolve(LakeportPluginCall id,const char *body, size_t payload_len){
    g_assert_cmpuint(payload_len,==,strlen(body));
    if(server_mode){
        char *number=g_strdup_printf("%" G_GUINT64_FORMAT,id),*tail=lp_wire_pack_pair("ok",body),*wire=lp_wire_pack_pair(number,tail),*encoded=g_base64_encode((const guchar*)wire,strlen(wire));
        g_mutex_lock(&lock);puts(encoded);fflush(stdout);g_mutex_unlock(&lock);g_free(number);free(tail);free(wire);g_free(encoded);return true;
    }
    if(id!=1)return true;
    g_mutex_lock(&lock);char *encoded=g_base64_encode((const guchar*)body,strlen(body));printf("OK:%s\n",encoded);fflush(stdout);g_free(encoded);done=TRUE;g_cond_signal(&finished);g_mutex_unlock(&lock);return true;
}
bool lakeport_plugin_reject(LakeportPluginCall id,LakeportPluginErrorCode code,const char *message, size_t payload_len){
    g_assert_cmpuint(payload_len,==,strlen(message));
    if(server_mode){
        char *number=g_strdup_printf("%" G_GUINT64_FORMAT,id),*tag=g_strdup_printf("%d",(int)code),*tail=lp_wire_pack_pair(tag,message),*wire=lp_wire_pack_pair(number,tail),*encoded=g_base64_encode((const guchar*)wire,strlen(wire));
        g_mutex_lock(&lock);puts(encoded);fflush(stdout);g_mutex_unlock(&lock);g_free(number);g_free(tag);free(tail);free(wire);g_free(encoded);return true;
    }
    if(id!=1)return true;
    g_mutex_lock(&lock);printf("ERR:%d:%s\n",(int)code,message);fflush(stdout);done=TRUE;g_cond_signal(&finished);g_mutex_unlock(&lock);return true;
}
bool lakeport_plugin_emit_event(uint64_t id,const char *body, size_t payload_len){
    g_assert_cmpuint(payload_len,==,strlen(body));
    if(!server_mode)return false;
    char *number=g_strdup_printf("%" G_GUINT64_FORMAT,id),*tail=lp_wire_pack_pair("event",body),*wire=lp_wire_pack_pair(number,tail),*encoded=g_base64_encode((const guchar*)wire,strlen(wire));
    g_mutex_lock(&lock);puts(encoded);fflush(stdout);g_mutex_unlock(&lock);g_free(number);free(tail);free(wire);g_free(encoded);return true;
}
static void dispatch(uint64_t id,const char *method,const char *payload){
#ifdef LAKEPORT_TRANSPORT_TEST
    if(!strcmp(method,"__test.physicalSlots")){
        char *count=g_strdup_printf("%u",lakeport_transport_curl_test_slots());lakeport_plugin_resolve(id, count, strlen(count));g_free(count);return;
    }
    if(!strcmp(method,"__test.pull.stats")){
        char *stats=lakeport_transport_linux_pull_snapshot(payload);
        if(stats){lakeport_plugin_resolve(id, stats, strlen(stats));g_free(stats);}else lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "UNKNOWN_STREAM", strlen("UNKNOWN_STREAM"));return;
    }
#endif
    if(g_str_has_prefix(method,"subscribe:")&&subscribe_fn)subscribe_fn(id,method+10,payload,strlen(payload),context);
    else if(!strcmp(method,"unsubscribe")&&unsubscribe_fn){unsubscribe_fn(g_ascii_strtoull(payload,NULL,10),context);lakeport_plugin_resolve(id, "", strlen(""));}
    else invoke(id,method,payload,strlen(payload),context);
}
int main(int argc,char **argv){
    if(argc==2&&!strcmp(argv[1],"--server")){
        server_mode=TRUE;lakeport_transport_linux_register();char *line=NULL;size_t capacity=0;
        while(getline(&line,&capacity,stdin)>0){
            g_strchomp(line);gsize length=0;guchar *decoded=g_base64_decode(line,&length);char *wire=g_strndup((char*)decoded,length),*id=NULL,*rest=NULL,*method=NULL,*payload=NULL;
            if(!lp_wire_unpack_pair(wire,&id,&rest)||!lp_wire_unpack_pair(rest,&method,&payload))return 2;
            dispatch(g_ascii_strtoull(id,NULL,10),method,payload);
            g_free(decoded);g_free(wire);free(id);free(rest);free(method);free(payload);
        }
        free(line);return 0;
    }
    if(argc<3)return 2;
    lakeport_transport_linux_register();dispatch(1,argv[1],argv[2]);
    if(argc>3)dispatch(2,"cancel.v1",argv[3]);
    g_mutex_lock(&lock);gint64 deadline=g_get_monotonic_time()+15*G_TIME_SPAN_SECOND;
    while(!done)if(!g_cond_wait_until(&finished,&lock,deadline)){g_mutex_unlock(&lock);return 3;}
    g_mutex_unlock(&lock);return 0;
}
