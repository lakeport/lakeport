#define _POSIX_C_SOURCE 200809L
#include <gtk/gtk.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <pthread.h>
#include "lp2_wire_native.h"
typedef struct HostApp {
    struct NativeWsManager *ws;
    unsigned events;
    unsigned sent_acks;
} HostApp;
static bool test_record_text(HostApp *, uint64_t, uint64_t, uint64_t, const char *);
static bool host_send_effect_resp(HostApp *, uint64_t, uint64_t, uint64_t, const char *, size_t);
static void host_process_queued_work(HostApp *app, bool immediate) { (void)app; (void)immediate; }
static void host_relayout_and_redraw(HostApp *app) { (void)app; }
#include "native_ws.h"
static bool test_record_text(HostApp *app, uint64_t tag, uint64_t id, uint64_t code, const char *text) {
    if (tag == 9) {
        g_assert_true(id == 2 || id == 3);
        g_assert_cmpuint(code, ==, 1);
        app->sent_acks++;
        if (app->sent_acks == 2) app->events |= 1u << 9;
        return true;
    }
    g_assert_cmpuint(id, ==, 1);
    g_assert_cmpuint(app->events & (1u << tag), ==, 0);
    app->events |= 1u << tag;
    if (tag == 7) {
        g_assert_cmpuint(code, ==, 101);
        LpEffectReq send_req = {10, 2, "1", "SUB", 1, 3, true}; native_ws_execute(app, &send_req);
        /* 4 bytes {0x00, 0xFF, 0x42, 0x7F} -> "AP9Cfw==" */
        LpEffectReq bin_req = {15, 3, "1", "AP9Cfw==", 1, 8, true}; native_ws_execute(app, &bin_req);
    }
    if (tag == 8) { g_assert_cmpuint(code, ==, 0); g_assert_cmpstr(text, ==, "hello"); }
    if (tag == 15) { g_assert_cmpuint(code, ==, 0); g_assert_cmpstr(text, ==, "3q2+7w=="); }
    if (tag == 10) g_assert_cmpuint(code, ==, 1000);
    return true;
}
static bool host_send_effect_resp(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *text,size_t len) {
    g_assert_cmpuint(len,==,strlen(text));return test_record_text(app,tag,id,code,text);
}
static void *server_run(void *arg) {
    int server = *(int *)arg, fd = accept(server, NULL, NULL); g_assert_cmpint(fd, >=, 0);
    char headers[16384] = {0}; size_t n = 0;
    while (n < sizeof(headers)-1 && !strstr(headers, "\r\n\r\n")) { g_assert_cmpint(read(fd, headers+n, 1), ==, 1); n++; }
    char *start = strstr(headers, "Sec-WebSocket-Key: "); g_assert_nonnull(start); start += 19;
    char *end = strstr(start, "\r\n"); *end = 0;
    char *challenge = g_strconcat(start, "258EAFA5-E914-47DA-95CA-C5AB0DC85B11", NULL);
    GChecksum *sha = g_checksum_new(G_CHECKSUM_SHA1); g_checksum_update(sha, (guchar *)challenge, strlen(challenge));
    unsigned char digest[20]; gsize len = 20; g_checksum_get_digest(sha, digest, &len); char *accept_key = g_base64_encode(digest, len);
    char *reply = g_strdup_printf("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n", accept_key);
    g_assert_cmpint(write(fd, reply, strlen(reply)), ==, (ssize_t)strlen(reply));
    /* Fragmented text ("he" + ping 'x' + "llo") followed by fragmented binary (0xDE,0xAD + 0xBE,0xEF -> "3q2+7w==") */
    unsigned char frames[] = {
        1,2,'h','e', 137,1,'x', 128,3,'l','l','o',
        2,2,0xDE,0xAD, 128,2,0xBE,0xEF
    };
    g_assert_cmpint(write(fd, frames, sizeof(frames)), ==, sizeof(frames));
    bool sent_txt = false, sent_bin = false, pong = false;
    while (!sent_txt || !sent_bin || !pong) {
        unsigned char h[2], mask[4], data[125];
        g_assert_cmpint(recv(fd,h,2,MSG_WAITALL), ==, 2); g_assert_true((h[1]&128)!=0);
        size_t size=h[1]&127; g_assert_cmpuint(size, <=, sizeof(data));
        g_assert_cmpint(recv(fd,mask,4,MSG_WAITALL), ==, 4);
        g_assert_cmpint(recv(fd,data,size,MSG_WAITALL), ==, (ssize_t)size);
        for(size_t i=0;i<size;i++) data[i]^=mask[i%4];
        if((h[0]&15)==1) { g_assert_cmpmem(data,size,"SUB",3); sent_txt=true; }
        if((h[0]&15)==2) {
            const unsigned char exp_bin[4] = {0x00, 0xFF, 0x42, 0x7F};
            g_assert_cmpmem(data,size,exp_bin,4); sent_bin=true;
        }
        if((h[0]&15)==10) { g_assert_cmpuint(data[0],==,'x'); pong=true; }
    }
    unsigned char close_frame[]={136,2,3,232}; ssize_t wr = write(fd,close_frame,sizeof(close_frame)); (void)wr;
    unsigned char ack[8]; (void)recv(fd,ack,8,MSG_WAITALL); close(fd);
    g_free(challenge); g_checksum_free(sha); g_free(accept_key); g_free(reply); return NULL;
}
int main(void) {
    int server=socket(AF_INET,SOCK_STREAM,0); g_assert_cmpint(server,>=,0);
    struct sockaddr_in addr={0}; addr.sin_family=AF_INET; addr.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    g_assert_cmpint(bind(server,(struct sockaddr *)&addr,sizeof(addr)),==,0); g_assert_cmpint(listen(server,1),==,0);
    socklen_t len=sizeof(addr); g_assert_cmpint(getsockname(server,(struct sockaddr *)&addr,&len),==,0);
    pthread_t peer; g_assert_cmpint(pthread_create(&peer,NULL,server_run,&server),==,0);
    HostApp app={0}; char url[128]; snprintf(url,sizeof(url),"ws://127.0.0.1:%u/",ntohs(addr.sin_port));
    LpEffectReq req={9,1,url,"",strlen(url),0,true}; native_ws_execute(&app,&req);
    gint64 deadline=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;
    unsigned expected=(1u<<7)|(1u<<8)|(1u<<9)|(1u<<10)|(1u<<15);
    while(app.events!=expected && g_get_monotonic_time()<deadline) { while(g_main_context_iteration(NULL,FALSE)) {} g_usleep(1000); }
    g_assert_cmpuint(app.events,==,expected); native_ws_cleanup(&app); pthread_join(peer,NULL); close(server);
    puts("native_ws_test PASS"); return 0;
}
