#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
static void execute_known(LpwWs *m,uint64_t op,uint64_t id,const char *arg1,const char *arg2) {
    LpEffectReq r={op,id,(char *)arg1,(char *)arg2,strlen(arg1),strlen(arg2),true};
    if(!lpw_ws_execute_request(m,&r))exit(9);
}
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    LpwWs *m = lpw_ws_create(NULL); unsigned tags = 0, sent_acks = 0;
    execute_known(m, 9, 1, argv[1], "");
    ULONGLONG deadline = GetTickCount64() + 10000;
    unsigned expected = (1u<<7)|(1u<<8)|(1u<<9)|(1u<<10)|(1u<<15);
    while (GetTickCount64() < deadline && tags != expected) {
        LpwWsEvent *e = lpw_ws_drain(m);
        while (e) {
            LpwWsEvent *next = e->next;
            if (e->tag != 9 && (tags & (1u << e->tag))) return 3;
            if (e->tag != 9) tags |= 1u << e->tag;
            if (e->tag == 7) { if (e->code != 101) return 4; execute_known(m, 10, 2, "1", "SUB"); execute_known(m, 15, 3, "1", "AP9Cfw=="); }
            if(e->tag==8){if(e->code || e->text_len!=131072 || e->text[1]!=0 || memcmp(e->text+131068,"\xf0\x9f\x98\x80",4))return 5;for(size_t i=2;i<131068;i++)if(e->text[i]!='x')return 5;}
            if(e->tag==15){size_t n=0;uint8_t *raw=NULL;bool decoded=lp_base64_decode(e->text,e->text_len,&raw,&n);if(!decoded || !raw || n!=131072 || raw[0])return 9;for(size_t i=1;i<n;i++)if(raw[i]!=255)return 9;free(raw);}
            if (e->tag == 9) {
                if ((e->id != 2 && e->id != 3) || e->code != 1 || ++sent_acks > 2) return 6;
                if (sent_acks == 2) tags |= 1u << 9;
            }
            if (e->tag == 10 && e->code != 1000) { fprintf(stderr,"close: %llu %s\n",(unsigned long long)e->code,e->text); return 7; }
            free(e->text); free(e); e = next;
        }
        Sleep(1);
    }
    lpw_ws_destroy(m);
    if (tags != expected) return 8;
    puts("native_ws_test PASS"); return 0;
}
