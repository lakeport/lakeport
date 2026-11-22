#include "transport_wire.hpp"
#include "lakeport_plugin_win.h"
#include <cstdio>
#include <iostream>
#include <string>
using namespace lakeport_transport;
static LakeportPluginInvokeFn call;
static void *context;
static LakeportPluginSubscribeFn subscribeFn;
static LakeportPluginUnsubscribeFn unsubscribeFn;
static SRWLOCK output=SRWLOCK_INIT;
static HANDLE finished;
static bool serverMode;
extern "C" void lakeport_transport_windows_register();
extern "C" bool lakeport_register_plugin(const char*,LakeportPluginInvokeFn invoke,LakeportPluginSubscribeFn sub,LakeportPluginUnsubscribeFn unsub,void *data){call=invoke;context=data;subscribeFn=sub;unsubscribeFn=unsub;return true;}
// This protocol probe has no application host resource registry. Unscoped
// host-owned streams fail closed; scoped subscription ownership is exercised.
extern "C" bool lakeport_plugin_bind_resource(LakeportPluginCall, LakeportPluginUnsubscribeFn, void *) { return false; }
extern "C" bool lakeport_plugin_retire_resource(LakeportPluginCall) { return false; }
static void emit(uint64_t id,const std::string& code,const std::string& body){
    if(!serverMode&&id!=1)return;
    std::string raw=serverMode?pack(std::to_string(id),pack(code,body)):body;
    std::vector<unsigned char> bytes(raw.begin(),raw.end());std::string encoded=encode64(bytes),line;
    if(serverMode)line=encoded;else line=code=="ok"?"OK:"+encoded:"ERR:"+code+":"+body;
    AcquireSRWLockExclusive(&output);std::puts(line.c_str());std::fflush(stdout);ReleaseSRWLockExclusive(&output);
    if(!serverMode)SetEvent(finished);
}
extern "C" bool lakeport_plugin_resolve(LakeportPluginCall id,const char *body,size_t n){emit(id,"ok",std::string(body,n));return true;}
extern "C" bool lakeport_plugin_reject(LakeportPluginCall id,LakeportPluginErrorCode code,const char *body,size_t n){emit(id,std::to_string(static_cast<int>(code)),std::string(body,n));return true;}
extern "C" bool lakeport_plugin_emit_event(LakeportPluginCall id,const char *body,size_t n){if(!serverMode)return false;emit(id,"event",std::string(body,n));return true;}
int main(int argc,char **argv){
    finished=CreateEventW(nullptr,TRUE,FALSE,nullptr);lakeport_transport_windows_register();
    if(argc==2&&std::string(argv[1])=="--server"){
        serverMode=true;std::string line;
        while(std::getline(std::cin,line)){
            std::vector<unsigned char> bytes;if(!decode64(line,bytes,2097152,1572864))return 2;
            std::vector<std::string> f;if(!fields(std::string(bytes.begin(),bytes.end()),3,f))return 2;
            uint64_t id=0;if(!digits(f[0],UINT64_MAX,id,true))return 2;if(f[1].rfind("subscribe:",0)==0&&subscribeFn)subscribeFn(id,f[1].substr(10).c_str(),f[2].c_str(),f[2].size(),context);
            else if(f[1]=="unsubscribe"&&unsubscribeFn){uint64_t sub=0;if(!digits(f[2],UINT64_MAX,sub,true))return 2;unsubscribeFn(sub,context);emit(id,"ok","");}
            else call(id,f[1].c_str(),f[2].c_str(),f[2].size(),context);
        }return 0;
    }
    if(argc<3)return 2;call(1,argv[1],argv[2],strlen(argv[2]),context);if(argc>3)call(2,"cancel.v1",argv[3],strlen(argv[3]),context);
    DWORD wait=WaitForSingleObject(finished,15000);CloseHandle(finished);return wait==WAIT_OBJECT_0?0:3;
}
