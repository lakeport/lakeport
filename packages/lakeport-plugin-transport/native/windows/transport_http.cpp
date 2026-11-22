// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
#define _CRT_RAND_S
#include <cstdlib>
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <wincrypt.h>
#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

#include "lakeport_plugin_win.h"
#include <winhttp.h>
#include <roapi.h>
#include <windows.data.json.h>
#include <wrl/client.h>
#include <cmath>
#include <map>
#include <new>
#include "transport_transfer_v2.hpp"

// Trusted WinHTTP/SChannel glue. Only async request handles are cancelled, on
// their worker, retaining callback context/physical slot through HANDLE_CLOSING.
namespace lakeport_transport {
std::string pack(const std::string& a,const std::string& b){
    std::string out;out.reserve(a.size()+b.size()+1);
    for(char c:a){if(c=='\\')out+="\\\\";else if(c=='|')out+="\\p";else out+=c;}
    out+='|';out+=b;return out;
}
bool take(const std::string& input,std::string& first,std::string& rest){
    first.clear();
    for(size_t i=0;i<input.size();i++){
        char c=input[i];if(c=='|'){rest=input.substr(i+1);return true;}
        if(c=='\\'){if(++i==input.size())return false;c=input[i];if(c!='\\'&&c!='p')return false;first+=c=='p'?'|':'\\';}
        else first+=c;
    }return false;
}
bool fields(const std::string& raw,size_t count,std::vector<std::string>& out){
    std::string rest=raw;out.clear();
    for(size_t i=1;i<count;i++){std::string field,next;if(!take(rest,field,next))return false;out.push_back(field);rest=next;}
    out.push_back(rest);return true;
}
bool widen(const std::string& input,std::wstring& output){
    if(input.empty()){output.clear();return true;}
    if(input.size()>1047552||input.find('\0')!=std::string::npos)return false;
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,input.data(),static_cast<int>(input.size()),nullptr,0);
    if(n<=0)return false;output.resize(n);
    return MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,input.data(),static_cast<int>(input.size()),output.data(),n)==n;
}
bool narrow(const std::wstring& input,std::string& output){
    if(input.empty()){output.clear();return true;}
    if(input.size()>1047552||input.find(L'\0')!=std::wstring::npos)return false;
    int n=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,input.data(),static_cast<int>(input.size()),nullptr,0,nullptr,nullptr);
    if(n<=0||n>1047552)return false;output.resize(n);
    return WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,input.data(),static_cast<int>(input.size()),output.data(),n,nullptr,nullptr)==n;
}
std::string encode64(const std::vector<unsigned char>& bytes){
    if(bytes.empty())return "";DWORD size=0;
    if(!CryptBinaryToStringA(bytes.data(),static_cast<DWORD>(bytes.size()),CRYPT_STRING_BASE64|CRYPT_STRING_NOCRLF,nullptr,&size))return "!";
    std::string out(size,'\0');
    if(!CryptBinaryToStringA(bytes.data(),static_cast<DWORD>(bytes.size()),CRYPT_STRING_BASE64|CRYPT_STRING_NOCRLF,out.data(),&size))return "!";
    while(!out.empty()&&out.back()=='\0')out.pop_back();return out;
}
bool decode64(const std::string& input,std::vector<unsigned char>& out,size_t encodedLimit=1047552,size_t decodedLimit=785664){
    if(input.empty()){out.clear();return true;}
    if(input.size()>encodedLimit)return false;DWORD size=0;
    if(!CryptStringToBinaryA(input.data(),static_cast<DWORD>(input.size()),CRYPT_STRING_BASE64,nullptr,&size,nullptr,nullptr)||size>decodedLimit)return false;
    out.resize(size);
    if(!CryptStringToBinaryA(input.data(),static_cast<DWORD>(input.size()),CRYPT_STRING_BASE64,out.data(),&size,nullptr,nullptr))return false;
    out.resize(size);return encode64(out)==input;
}
bool digits(const std::string& input,uint64_t max,uint64_t& value,bool zero=false){
    if(input.empty()||(!zero&&input.front()=='0'))return false;
    uint64_t n=0;
    for(unsigned char c:input){if(c<'0'||c>'9'||n>(max-static_cast<uint64_t>(c-'0'))/10)return false;n=n*10+(c-'0');}
    if(n>max||(!zero&&!n))return false;value=n;return true;
}
bool alnum(unsigned char c){return (c>='0'&&c<='9')||(c>='A'&&c<='Z')||(c>='a'&&c<='z');}
bool id(const std::string& input){
    if(input.empty()||input.size()>64)return false;
    for(unsigned char c:input)if(!alnum(c)&&c!='_'&&c!='-')return false;return true;
}
bool headerKey(const std::string& input){
    if(input.empty())return false;
    for(unsigned char c:input)if(!alnum(c)&&std::string("!#$%&'*+.^_`|~-").find(c)==std::string::npos)return false;return true;
}
std::string lower(std::string input){for(char& c:input)if(c>='A'&&c<='Z')c=static_cast<char>(c+32);return input;}
bool sensitive(const std::string& name){
    const std::string key=lower(name);
    for(const char *blocked:{"cookie","cookie2","host","content-length","connection","transfer-encoding","authorization","proxy-authorization"})if(key==blocked)return true;
    return false;
}
struct Guard {
    SRWLOCK *lock;
    explicit Guard(SRWLOCK& target):lock(&target){AcquireSRWLockExclusive(lock);}
    ~Guard(){ReleaseSRWLockExclusive(lock);}
};
// Adapter-private Windows Runtime JSON; HRESULT-only, no exception wrapper.
// Balanced initialization honors an already established STA or MTA apartment.
struct JsonApartment {
    HRESULT code;
    JsonApartment():code(RoInitialize(RO_INIT_MULTITHREADED)) {if(code==RPC_E_CHANGED_MODE)code=RoInitialize(RO_INIT_SINGLETHREADED);}
    ~JsonApartment(){if(SUCCEEDED(code))RoUninitialize();}
};
struct HText {
    HSTRING value=nullptr;
    explicit HText(const std::wstring& text){WindowsCreateString(text.data(),static_cast<UINT32>(text.size()),&value);}
    ~HText(){WindowsDeleteString(value);}
};
using Microsoft::WRL::ComPtr;
using ABI::Windows::Data::Json::IJsonObject;
using ABI::Windows::Data::Json::IJsonObjectStatics;
using ABI::Windows::Data::Json::IJsonValue;
struct JsonInput {
    JsonApartment apartment;
    ComPtr<IJsonObject> object;
    bool parse(const char *raw,const std::string& schema,std::initializer_list<const wchar_t*> keys){
        if(FAILED(apartment.code))return false;
        std::wstring checked;if(!raw||!widen(raw,checked))return false;
        HText name(L"Windows.Data.Json.JsonObject"),input(checked);ComPtr<IJsonObjectStatics> factory;
        if(!name.value||!input.value||FAILED(RoGetActivationFactory(name.value,IID_PPV_ARGS(&factory))))return false;
        boolean valid=false;if(FAILED(factory->TryParse(input.value,&object,&valid))||!valid)return false;
        ComPtr<ABI::Windows::Foundation::Collections::IMap<HSTRING,IJsonValue*>> map;UINT32 count=0;
        if(FAILED(object.As(&map))||FAILED(map->get_Size(&count))||count!=keys.size()+1)return false;
        std::string value;if(!string(L"schema",value)||value!=schema)return false;
        for(const auto key:keys){HText field(key);ComPtr<IJsonValue> item;if(FAILED(object->GetNamedValue(field.value,&item)))return false;}
        return true;
    }
    bool string(const wchar_t *key,std::string& out){
        HText field(key);HSTRING value=nullptr;
        if(!field.value||FAILED(object->GetNamedString(field.value,&value)))return false;
        UINT32 count=0;const wchar_t *data=WindowsGetStringRawBuffer(value,&count);
        bool valid=narrow(std::wstring(data,count),out);WindowsDeleteString(value);return valid;
    }
    bool integer(const wchar_t *key,uint64_t& out){
        HText field(key);double number=0;
        if(!field.value||FAILED(object->GetNamedNumber(field.value,&number))||!std::isfinite(number)||number<0||number>9007199254740991.0||std::floor(number)!=number)return false;
        out=static_cast<uint64_t>(number);return true;
    }
};
static bool jsonAvailable(){JsonInput input;return input.parse("{\"schema\":\"probe\"}","probe",{});}
static std::string quote(const std::string& raw){
    const char hex[]="0123456789abcdef";std::string out="\"";
    for(unsigned char c:raw){if(c=='\\'||c=='\"'){out+='\\';out+=static_cast<char>(c);}else if(c<32){out+="\\u00";out+=hex[c>>4];out+=hex[c&15];}else out+=static_cast<char>(c);}
    return out+'\"';
}
struct Operation;
struct OwnedFailure {int code;std::string message;uint64_t order;};
struct Owner {
    volatile LONG refs=1,closed=0;
    uint64_t subscription=0;
    std::string epoch;
    std::map<std::string,Operation*> resources;
    std::map<std::string,OwnedFailure> failures;
    uint64_t failureOrder=0;
};
static void releaseOwner(Owner *owner){if(InterlockedDecrement(&owner->refs)==0)delete owner;}

struct Operation {
    volatile LONG refs=1;
    SRWLOCK gate=SRWLOCK_INIT;
    CONDITION_VARIABLE changed=CONDITION_VARIABLE_INIT;
    bool settled=false,cancelled=false,closing=false,attached=false,follow=false;
    bool stream=false,opening=false,pending=false,retired=false;
    bool hostResource=false;
    std::string streamId,publicId;
    Owner *owner=nullptr;
    uint64_t readRequest=0,delivered=0;
    DWORD maxRead=0;
    uint64_t readCalls=0,queryCalls=0;
    DWORD stages=0,networkError=0,available=0,read=0;
    uint64_t requestId=0,deadline=0,limit=0;
    std::vector<std::string> input;
    std::vector<unsigned char> upload,body,buffer=std::vector<unsigned char>(16384);
    std::wstring url,host,path,verb,headers;
    INTERNET_PORT port=0;
    bool tls=false;
    HINTERNET session=nullptr,connection=nullptr,request=nullptr;
    int failure=0;
    const char *message="NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME";
    bool fail(int code,const char *text){failure=code;message=text;return false;}
};
static bool cancelled(Operation *op){return op->cancelled||(op->owner&&InterlockedCompareExchange(&op->owner->closed,0,0));}
static std::string scopedOpened(Operation*,DWORD,const std::string&,const std::string&);
static SRWLOCK pool=SRWLOCK_INIT;
static std::map<std::string,Operation*> active;
static size_t physical=0;
static std::map<std::string,Operation*> streams;
struct StreamFailure {int code;std::string message;uint64_t order;};
static std::map<std::string,StreamFailure> streamFailures;
static uint64_t failureOrder=0;
static Operation *findStream(const std::string& key){
    Guard lock(pool);auto found=streams.find(key);if(found==streams.end())return nullptr;
    InterlockedIncrement(&found->second->refs);return found->second;
}
static bool streamId(std::string& out){
    static const char hex[]="0123456789abcdef";out="win-";
    for(int i=0;i<4;i++){unsigned int word=0;if(rand_s(&word))return false;
        for(int j=0;j<8;j++)out+=hex[(word>>(j*4))&15];}
    return true;
}
static void release(Operation *op);
static void retireStream(Operation *op,int code,const std::string& message,bool retain){
    bool opening=false,pending=false;uint64_t reading=0;
    {Guard lock(op->gate);if(op->retired)return;op->retired=true;
        if(code)op->cancelled=true;
        opening=op->opening;pending=op->pending;reading=op->readRequest;
        op->opening=op->pending=false;WakeAllConditionVariable(&op->changed);}
    {Guard lock(pool);streams.erase(op->streamId);if(op->owner){
            auto *owner=op->owner;owner->resources.erase(op->publicId);
            if(retain&&code&&!opening&&!InterlockedCompareExchange(&owner->closed,0,0)){
                owner->failures[op->publicId]={code,message,++owner->failureOrder};
                if(owner->failures.size()>16){auto oldest=owner->failures.begin();
                    for(auto it=owner->failures.begin();it!=owner->failures.end();++it)if(it->second.order<oldest->second.order)oldest=it;
                    owner->failures.erase(oldest);}}
        }
        if(retain&&code&&!op->owner){streamFailures[op->streamId]={code,message,++failureOrder};
            if(streamFailures.size()>16){auto oldest=streamFailures.begin();
                for(auto it=streamFailures.begin();it!=streamFailures.end();++it)if(it->second.order<oldest->second.order)oldest=it;
                streamFailures.erase(oldest);}}}
    if(opening)lakeport_plugin_reject(op->requestId,static_cast<LakeportPluginErrorCode>(code),message.c_str(),strlen(message.c_str()));
    if(pending)lakeport_plugin_reject(reading,static_cast<LakeportPluginErrorCode>(code),message.c_str(),strlen(message.c_str()));
    if(op->hostResource&&lakeport_plugin_retire_resource(op->requestId))release(op);
}
static void hostCancelResource(uint64_t,void *context){
 auto *op=static_cast<Operation*>(context);
 retireStream(op,5,"HOST_OWNER_TERMINAL_UNKNOWN_OUTCOME",false);release(op);
}
static INIT_ONCE capabilityOnce=INIT_ONCE_STATIC_INIT;
static bool capable=false;
static BOOL CALLBACK probeCapabilities(PINIT_ONCE,void*,void**){
    HINTERNET session=WinHttpOpen(L"Lakeport-Transport/1",WINHTTP_ACCESS_TYPE_NO_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,WINHTTP_FLAG_ASYNC);
    HINTERNET connection=nullptr,request=nullptr;BOOL rejectUserinfo=TRUE;
    if(session&&WinHttpSetOption(session,WINHTTP_OPTION_REJECT_USERPWD_IN_URL,&rejectUserinfo,sizeof(rejectUserinfo))){
        // Local handle/options only: WinHttpConnect performs no HTTP exchange.
        connection=WinHttpConnect(session,L"localhost",80,0);
        if(connection)request=WinHttpOpenRequest(connection,L"HEAD",L"/",nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,0);
        DWORD disabled=WINHTTP_DISABLE_AUTHENTICATION|WINHTTP_DISABLE_COOKIES|WINHTTP_DISABLE_REDIRECTS;
        DWORD redirect=WINHTTP_OPTION_REDIRECT_POLICY_NEVER,maxRedirects=10,decompression=WINHTTP_DECOMPRESSION_FLAG_GZIP|WINHTTP_DECOMPRESSION_FLAG_DEFLATE;
        capable=request&&WinHttpSetOption(request,WINHTTP_OPTION_DISABLE_FEATURE,&disabled,sizeof(disabled))&&
            WinHttpSetOption(request,WINHTTP_OPTION_REDIRECT_POLICY,&redirect,sizeof(redirect))&&
            WinHttpSetOption(request,WINHTTP_OPTION_MAX_HTTP_AUTOMATIC_REDIRECTS,&maxRedirects,sizeof(maxRedirects))&&
            WinHttpSetOption(request,WINHTTP_OPTION_DECOMPRESSION,&decompression,sizeof(decompression));
    }
    if(request)WinHttpCloseHandle(request);if(connection)WinHttpCloseHandle(connection);if(session)WinHttpCloseHandle(session);
    return TRUE;
}
static bool available(){InitOnceExecuteOnce(&capabilityOnce,probeCapabilities,nullptr,nullptr);return capable;}
static void release(Operation *op){if(InterlockedDecrement(&op->refs)==0){if(op->owner)releaseOwner(op->owner);delete op;}}
static void settle(Operation *op,int code,const std::string& result){
    bool emit=false;const char *body=result.c_str();
    {Guard lock(op->gate);emit=!op->settled;op->settled=true;
        if(code==0&&cancelled(op)){code=5;body="CANCELLED_UNKNOWN_OUTCOME";}
        else if(code==0&&GetTickCount64()>=op->deadline){code=6;body="TIMEOUT_UNKNOWN_OUTCOME";}
    }
    if(emit){
        if(!op->input.empty()){Guard lock(pool);auto found=active.find(op->input[0]);if(found!=active.end()&&found->second==op)active.erase(found);}
        if(code)lakeport_plugin_reject(op->requestId,static_cast<LakeportPluginErrorCode>(code),body,strlen(body));else lakeport_plugin_resolve(op->requestId,body,strlen(body));
    }
}
static void CALLBACK status(HINTERNET,DWORD_PTR context,DWORD code,LPVOID data,DWORD length){
    if(!context)return;auto *op=reinterpret_cast<Operation*>(context);Guard lock(op->gate);
    if(code==WINHTTP_CALLBACK_STATUS_HANDLE_CLOSING)op->closing=true;
    else if(code==WINHTTP_CALLBACK_STATUS_REQUEST_ERROR&&length>=sizeof(WINHTTP_ASYNC_RESULT))op->networkError=static_cast<WINHTTP_ASYNC_RESULT*>(data)->dwError;
    else if(code==WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE&&length==sizeof(DWORD)){op->available=*static_cast<DWORD*>(data);op->stages|=code;}
    else if(code==WINHTTP_CALLBACK_STATUS_READ_COMPLETE){op->read=length;op->stages|=code;}
    else op->stages|=code;
    WakeAllConditionVariable(&op->changed);
}
static bool wait(Operation *op,DWORD stage){
    Guard lock(op->gate);
    while(!(op->stages&stage)&&!op->networkError&&!cancelled(op)){
        uint64_t now=GetTickCount64();if(now>=op->deadline)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
        DWORD left=static_cast<DWORD>(op->deadline-now);
        if(!SleepConditionVariableSRW(&op->changed,&op->gate,left,0)&&GetLastError()==ERROR_TIMEOUT)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
    }
    if(cancelled(op))return op->fail(5,"CANCELLED_UNKNOWN_OUTCOME");
    if(op->networkError)return op->fail(6,op->networkError==ERROR_WINHTTP_TIMEOUT?"TIMEOUT_UNKNOWN_OUTCOME":"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
    op->stages&=~stage;return true;
}
static bool started(Operation *op,BOOL success){
    if(success||GetLastError()==ERROR_IO_PENDING)return true;
    return op->fail(6,GetLastError()==ERROR_WINHTTP_TIMEOUT?"TIMEOUT_UNKNOWN_OUTCOME":"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
}
static bool parse(Operation *op,const char *payload){
    if(!payload||strlen(payload)>1047552||!fields(payload,9,op->input))return op->fail(3,"invalid bounded HTTP wire");
    std::wstring checked;if(!widen(payload,checked))return op->fail(3,"invalid UTF8 HTTP wire");
    auto& f=op->input;uint64_t timeout=0;
    if(!id(f[0])||!digits(f[5],300000,timeout)||!digits(f[6],8388608,op->limit))return op->fail(3,"invalid request id/bounds");
    bool known=false;for(const char *allowed:{"GET","HEAD","POST","PUT","PATCH","DELETE","OPTIONS"})if(f[1]==allowed)known=true;
    if(!known||!widen(f[1],op->verb)||!widen(f[2],op->url))return op->fail(3,"invalid method/URL");
    size_t authority=f[2].find("://");
    if(authority==std::string::npos)return op->fail(3,"HTTP URL without userinfo required");
    size_t authorityEnd=f[2].find_first_of("/?#",authority+3),at=f[2].find('@',authority+3);
    if(at!=std::string::npos&&(authorityEnd==std::string::npos||at<authorityEnd))return op->fail(3,"HTTP URL without userinfo required");
    op->deadline=GetTickCount64()+timeout;
    if(f[8]!="omit"||(f[7]!="follow"&&f[7]!="error"))return op->fail(4,"v1 requires follow/error and isolated omit cookies");
    op->follow=f[7]=="follow";
    URL_COMPONENTS components{};components.dwStructSize=sizeof(components);
    components.dwHostNameLength=components.dwUrlPathLength=components.dwExtraInfoLength=components.dwUserNameLength=components.dwPasswordLength=static_cast<DWORD>(-1);
    if(!WinHttpCrackUrl(op->url.c_str(),0,0,&components)||!components.dwHostNameLength||components.dwUserNameLength||components.dwPasswordLength||
        (components.nScheme!=INTERNET_SCHEME_HTTP&&components.nScheme!=INTERNET_SCHEME_HTTPS))return op->fail(3,"HTTP URL without userinfo required");
    op->tls=components.nScheme==INTERNET_SCHEME_HTTPS;op->port=components.nPort;
    op->host.assign(components.lpszHostName,components.dwHostNameLength);
    if(components.dwUrlPathLength)op->path.assign(components.lpszUrlPath,components.dwUrlPathLength);
    if(components.dwExtraInfoLength)op->path.append(components.lpszExtraInfo,components.dwExtraInfoLength);
    auto fragment=op->path.find(L'#');if(fragment!=std::wstring::npos)op->path.resize(fragment);if(op->path.empty())op->path=L"/";
    if(!decode64(f[4],op->upload)||op->upload.size()>op->limit||((f[1]=="GET"||f[1]=="HEAD")&&!op->upload.empty()))return op->fail(3,"invalid canonical body/bounds");
    std::string rest=f[3];size_t count=0;
    while(!rest.empty()){
        std::string key,value,next,tail;if(++count>128||!take(rest,key,next)||!take(next,value,tail)||!headerKey(key)||value.find_first_of("\r\n")!=std::string::npos)return op->fail(3,"invalid bounded headers");
        if(sensitive(key))return op->fail(4,"v1 rejects ambient/security-sensitive headers");
        std::wstring header;if(!widen(key+": "+value+"\r\n",header))return op->fail(3,"invalid UTF8 headers");op->headers+=header;rest=tail;
    }
    return true;
}
static bool query(Operation *op,DWORD kind,std::wstring& out){
    DWORD size=0;WinHttpQueryHeaders(op->request,kind,WINHTTP_HEADER_NAME_BY_INDEX,nullptr,&size,WINHTTP_NO_HEADER_INDEX);
    if(GetLastError()!=ERROR_INSUFFICIENT_BUFFER||size>120000||size%sizeof(wchar_t))return op->fail(6,"RESPONSE_HEADERS_LIMIT_OR_INVALID");
    std::vector<wchar_t> buffer(size/sizeof(wchar_t)+1);
    if(!WinHttpQueryHeaders(op->request,kind,WINHTTP_HEADER_NAME_BY_INDEX,buffer.data(),&size,WINHTTP_NO_HEADER_INDEX))return op->fail(6,"INVALID_HTTP_HEADERS");
    out=buffer.data();return true;
}
// WinHTTP owns its private socket buffers. Adapter issues no QueryDataAvailable
// or ReadData until one pending frontend demand; no additional push queue.
static bool demand(Operation *op){
    Guard lock(op->gate);
    while(!op->pending&&!op->retired&&!op->cancelled&&!op->networkError){
        uint64_t now=GetTickCount64();if(now>=op->deadline)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
        if(!SleepConditionVariableSRW(&op->changed,&op->gate,static_cast<DWORD>(op->deadline-now),0)&&GetLastError()==ERROR_TIMEOUT)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
    }
    if(op->retired||cancelled(op))return op->fail(5,"CANCELLED_UNKNOWN_OUTCOME");
    if(op->networkError)return op->fail(6,"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
    if(GetTickCount64()>=op->deadline)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
    return true;
}
static bool pullBody(Operation *op,const std::string& metadata,bool bodyExpected,bool checkLength,uint64_t expected){
    {Guard lock(op->gate);if(op->retired||cancelled(op))return op->fail(5,"CANCELLED_UNKNOWN_OUTCOME");
        if(GetTickCount64()>=op->deadline)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");op->opening=false;}
    if(!lakeport_plugin_resolve(op->requestId,metadata.c_str(),strlen(metadata.c_str()))){
        retireStream(op,6,"HOST_COMPLETION_ADMISSION_UNKNOWN_OUTCOME",false);return false;
    }
    for(;;){
        if(!demand(op))return false;
        DWORD count=0;bool eof=!bodyExpected;
        if(bodyExpected){
            {Guard lock(op->gate);op->queryCalls++;}
            if(!started(op,WinHttpQueryDataAvailable(op->request,nullptr))||!wait(op,WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE))return false;
            eof=op->available==0;
            if(!eof){
                {Guard lock(op->gate);count=static_cast<DWORD>(std::min<size_t>(op->available,std::min<size_t>(op->maxRead,op->buffer.size())));op->readCalls++;}
                if(!started(op,WinHttpReadData(op->request,op->buffer.data(),count,nullptr))||!wait(op,WINHTTP_CALLBACK_STATUS_READ_COMPLETE))return false;
                count=op->read;eof=count==0;
            }
        }
        uint64_t request=0;std::string wire;
        {Guard lock(op->gate);
            if(op->retired||cancelled(op))return op->fail(5,"CANCELLED_UNKNOWN_OUTCOME");
            if(GetTickCount64()>=op->deadline)return op->fail(6,"TIMEOUT_UNKNOWN_OUTCOME");
            if(count>op->limit-op->delivered)return op->fail(6,"RESPONSE_LIMIT");
            if(eof&&checkLength&&expected!=op->delivered)return op->fail(6,"TRUNCATED_HTTP_BODY");
            std::vector<unsigned char> bytes(op->buffer.begin(),op->buffer.begin()+count);std::string encoded=encode64(bytes);
            if(encoded=="!")return op->fail(6,"BINARY_ENCODING_FAILURE");
            wire=op->owner?"{\"schema\":\"lakeport.resource.chunk/1\",\"ownerEpoch\":"+quote(op->owner->epoch)+",\"id\":"+quote(op->publicId)+",\"offset\":"+std::to_string(op->delivered)+",\"dataBase64\":"+quote(encoded)+",\"eof\":"+(eof?"true":"false")+"}":pack(std::to_string(op->delivered),pack(eof?"1":"0",encoded));
            request=op->readRequest;op->pending=false;op->delivered+=count;}
        if(eof)retireStream(op,0,"",false);
        if(!lakeport_plugin_resolve(request,wire.c_str(),strlen(wire.c_str()))){
            retireStream(op,6,"HOST_COMPLETION_ADMISSION_UNKNOWN_OUTCOME",false);return false;
        }
        if(eof)return true;
    }
}
static bool perform(Operation *op,std::string& result){
    {Guard lock(op->gate);if(cancelled(op))return op->fail(5,"CANCELLED_UNKNOWN_OUTCOME");}
    op->session=WinHttpOpen(L"Lakeport-Transport/1",WINHTTP_ACCESS_TYPE_NO_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,WINHTTP_FLAG_ASYNC);
    if(!op->session)return op->fail(4,"WinHTTP session unavailable");
    BOOL rejectUserinfo=TRUE;
    if(!WinHttpSetOption(op->session,WINHTTP_OPTION_REJECT_USERPWD_IN_URL,&rejectUserinfo,sizeof(rejectUserinfo)))return op->fail(4,"WinHTTP redirect userinfo policy unavailable");
    op->connection=WinHttpConnect(op->session,op->host.c_str(),op->port,0);
    if(!op->connection)return op->fail(6,"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
    op->request=WinHttpOpenRequest(op->connection,op->verb.c_str(),op->path.c_str(),nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,op->tls?WINHTTP_FLAG_SECURE:0);
    if(!op->request)return op->fail(6,"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
    if(WinHttpSetStatusCallback(op->request,status,WINHTTP_CALLBACK_FLAG_ALL_COMPLETIONS|WINHTTP_CALLBACK_FLAG_HANDLES,0)==WINHTTP_INVALID_STATUS_CALLBACK)return op->fail(4,"WinHTTP callbacks unavailable");
    DWORD_PTR context=reinterpret_cast<DWORD_PTR>(op);
    if(!WinHttpSetOption(op->request,WINHTTP_OPTION_CONTEXT_VALUE,&context,sizeof(context)))return op->fail(4,"WinHTTP context unavailable");op->attached=true;
    bool safeRedirect=op->input[1]=="GET"||op->input[1]=="HEAD";
    DWORD disabled=WINHTTP_DISABLE_AUTHENTICATION|WINHTTP_DISABLE_COOKIES;
    if(!op->follow||!safeRedirect)disabled|=WINHTTP_DISABLE_REDIRECTS;
    DWORD redirect=op->follow&&safeRedirect?WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP:WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    DWORD maxRedirects=10,decompression=WINHTTP_DECOMPRESSION_FLAG_GZIP|WINHTTP_DECOMPRESSION_FLAG_DEFLATE;
    if(!WinHttpSetOption(op->request,WINHTTP_OPTION_DISABLE_FEATURE,&disabled,sizeof(disabled))||
        !WinHttpSetOption(op->request,WINHTTP_OPTION_REDIRECT_POLICY,&redirect,sizeof(redirect))||
        !WinHttpSetOption(op->request,WINHTTP_OPTION_MAX_HTTP_AUTOMATIC_REDIRECTS,&maxRedirects,sizeof(maxRedirects))||
        !WinHttpSetOption(op->request,WINHTTP_OPTION_DECOMPRESSION,&decompression,sizeof(decompression)))return op->fail(4,"WinHTTP security/redirect/decoder policy unavailable");
    if(!started(op,WinHttpSendRequest(op->request,op->headers.empty()?WINHTTP_NO_ADDITIONAL_HEADERS:op->headers.c_str(),static_cast<DWORD>(op->headers.size()),
        op->upload.empty()?WINHTTP_NO_REQUEST_DATA:op->upload.data(),static_cast<DWORD>(op->upload.size()),static_cast<DWORD>(op->upload.size()),context))||!wait(op,WINHTTP_CALLBACK_STATUS_SENDREQUEST_COMPLETE))return false;
    if(!started(op,WinHttpReceiveResponse(op->request,nullptr))||!wait(op,WINHTTP_CALLBACK_STATUS_HEADERS_AVAILABLE))return false;
    DWORD statusCode=0,size=sizeof(statusCode);
    if(!WinHttpQueryHeaders(op->request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,&statusCode,&size,WINHTTP_NO_HEADER_INDEX))return op->fail(6,"INVALID_HTTP_STATUS");
    if(statusCode<100||statusCode>599)return op->fail(6,"INVALID_HTTP_STATUS");
    std::wstring raw;std::string rawUtf8;
    if(!query(op,WINHTTP_QUERY_RAW_HEADERS_CRLF,raw)||!narrow(raw,rawUtf8))return op->fail(6,"INVALID_HTTP_HEADERS");
    std::string responseHeaders;bool location=false,encoded=false,transfer=false;uint64_t expected=0;bool hasLength=false;
    size_t offset=rawUtf8.find("\r\n");if(offset==std::string::npos)return op->fail(6,"INVALID_HTTP_HEADERS");offset+=2;
    while(offset<rawUtf8.size()){
        size_t end=rawUtf8.find("\r\n",offset);if(end==std::string::npos)return op->fail(6,"INVALID_HTTP_HEADERS");
        std::string line=rawUtf8.substr(offset,end-offset);offset=end+2;if(line.empty())break;
        size_t colon=line.find(':');if(colon==std::string::npos)return op->fail(6,"INVALID_HTTP_HEADERS");
        std::string key=line.substr(0,colon),value=line.substr(colon+1);size_t trim=value.find_first_not_of(" \t");value=trim==std::string::npos?"":value.substr(trim);
        if(!headerKey(key)||value.find_first_of("\r\n")!=std::string::npos)return op->fail(6,"INVALID_HTTP_HEADERS");
        std::string normalized=lower(key);if(normalized=="location")location=true;
        if(normalized=="content-encoding"&&lower(value)!="identity")encoded=true;
        if(normalized=="transfer-encoding")transfer=true;
        if(normalized=="content-length"){
            uint64_t n=0;if(!digits(value,UINT64_MAX,n,true)||(hasLength&&n!=expected))return op->fail(6,"HTTP_LENGTH_MISMATCH");expected=n;hasLength=true;
        }
        if(normalized!="set-cookie")responseHeaders+=pack(key,pack(value,""));
        if(responseHeaders.size()>1047552)return op->fail(6,"RESPONSE_HEADERS_LIMIT");
    }
    if(location&&statusCode>=300&&statusCode<=399){
        if(!op->follow)return op->fail(6,"REDIRECT_DISALLOWED_UNKNOWN_OUTCOME");
        if(!safeRedirect)return op->fail(4,"mutation redirect unavailable");
        return op->fail(4,"unsafe or unsupported redirect");
    }
    bool bodyExpected=op->input[1]!="HEAD"&&statusCode!=204&&statusCode!=304&&statusCode>=200;
    size=0;WinHttpQueryOption(op->request,WINHTTP_OPTION_URL,nullptr,&size);
    if(GetLastError()!=ERROR_INSUFFICIENT_BUFFER||size>120000||size%sizeof(wchar_t))return op->fail(6,"RESPONSE_URL_LIMIT");
    std::vector<wchar_t> finalUrl(size/sizeof(wchar_t)+1);
    if(!WinHttpQueryOption(op->request,WINHTTP_OPTION_URL,finalUrl.data(),&size))return op->fail(6,"INVALID_RESPONSE_URL");
    std::string url;if(!narrow(finalUrl.data(),url))return op->fail(6,"INVALID_RESPONSE_URL");
    if(op->stream){
        std::string metadata=op->owner?scopedOpened(op,statusCode,url,responseHeaders):pack(op->streamId,pack(std::to_string(statusCode),pack(url,responseHeaders)));
        if(metadata.size()>1047552)return op->fail(6,"RESPONSE_HEADERS_LIMIT");
        return pullBody(op,metadata,bodyExpected,bodyExpected&&hasLength&&!encoded&&!transfer,expected);
    }
    if(bodyExpected)for(;;){
        if(!started(op,WinHttpQueryDataAvailable(op->request,nullptr))||!wait(op,WINHTTP_CALLBACK_STATUS_DATA_AVAILABLE))return false;
        if(op->available==0)break;
        DWORD count=static_cast<DWORD>(std::min<size_t>(op->available,op->buffer.size()));
        if(!started(op,WinHttpReadData(op->request,op->buffer.data(),count,nullptr))||!wait(op,WINHTTP_CALLBACK_STATUS_READ_COMPLETE))return false;
        if(op->read==0)break;
        if(op->read>op->limit-op->body.size())return op->fail(6,"RESPONSE_LIMIT");
        if(op->read>785664-op->body.size())return op->fail(6,"RESPONSE_WIRE_LIMIT");
        op->body.insert(op->body.end(),op->buffer.begin(),op->buffer.begin()+op->read);
    }
    if(bodyExpected&&hasLength&&!encoded&&!transfer&&expected!=op->body.size())return op->fail(6,"TRUNCATED_HTTP_BODY");
    std::string body=encode64(op->body);if(body=="!")return op->fail(6,"BINARY_ENCODING_FAILURE");
    result=pack(std::to_string(statusCode),pack(url,pack(responseHeaders,body)));
    if(result.size()>1047552)return op->fail(6,"RESPONSE_WIRE_LIMIT");return true;
}
static DWORD WINAPI worker(void *context){
    auto *op=static_cast<Operation*>(context);std::string result;bool success=perform(op,result);
    if(op->stream){if(!success)retireStream(op,op->failure?op->failure:6,op->message,true);}
    else settle(op,success?0:(op->failure?op->failure:6),success?result:op->message);
    if(op->request){
        WinHttpCloseHandle(op->request);
        if(op->attached){Guard lock(op->gate);while(!op->closing)SleepConditionVariableSRW(&op->changed,&op->gate,INFINITE,0);}
    }
    if(op->connection)WinHttpCloseHandle(op->connection);if(op->session)WinHttpCloseHandle(op->session);
    {Guard lock(pool);if(!op->stream){auto found=active.find(op->input[0]);if(found!=active.end()&&found->second==op)active.erase(found);}physical--;}
    release(op);return 0;
}
// Private resource registry is authoritative; public IDs never enter v1 lookup.
static std::map<std::string,Owner*> owners;
static std::map<uint64_t,Owner*> subscriptions;
static Owner *findOwner(const std::string& epoch){
    Guard lock(pool);auto found=owners.find(epoch);if(found==owners.end()||InterlockedCompareExchange(&found->second->closed,0,0))return nullptr;
    InterlockedIncrement(&found->second->refs);return found->second;
}
static bool uuid(std::string& out){
    std::string random;if(!streamId(random))return false;random=random.substr(4);random[12]='4';random[16]="89ab"[(random[16]%4)];
    out=random.substr(0,8)+"-"+random.substr(8,4)+"-"+random.substr(12,4)+"-"+random.substr(16,4)+"-"+random.substr(20);return true;
}
static std::string scopedOpened(Operation *op,DWORD statusCode,const std::string& url,const std::string& rawHeaders){
    std::string rest=rawHeaders,headers="[",mime="application/octet-stream";bool first=true;
    while(!rest.empty()){
        std::string key,tail,value,next;if(!take(rest,key,tail)||!take(tail,value,next))return "";rest=next;
        if(!first)headers+=",";first=false;headers+="["+quote(key)+","+quote(value)+"]";
        if(lower(key)=="content-type"&&!value.empty()&&value.size()<=255&&value.find_first_of("\r\n\0",0,3)==std::string::npos)mime=value;
    }
    headers+="]";
    return "{\"schema\":\"lakeport.http.opened/2\",\"resource\":{\"schema\":\"lakeport.resource/1\",\"ownerEpoch\":"+quote(op->owner->epoch)+",\"id\":"+quote(op->publicId)+",\"kind\":\"stream\",\"mime\":"+quote(mime)+",\"byteLength\":null},\"status\":"+std::to_string(statusCode)+",\"url\":"+quote(url)+",\"headers\":"+headers+"}";
}
static void closeOwner(Owner *owner){
    std::vector<Operation*> retired;
    {Guard lock(pool);if(InterlockedExchange(&owner->closed,1))return;
        owners.erase(owner->epoch);subscriptions.erase(owner->subscription);
        for(auto& entry:owner->resources){InterlockedIncrement(&entry.second->refs);retired.push_back(entry.second);}owner->resources.clear();owner->failures.clear();}
    for(auto *op:retired){retireStream(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",false);release(op);}
    releaseOwner(owner); // registry lease; caller retains its own temporary lease
}
static void unsubscribe(uint64_t id,void*){
    if(lakeport_transport_v2::unsubscribe(id))return;
    Owner *owner=nullptr;{Guard lock(pool);auto found=subscriptions.find(id);if(found!=subscriptions.end()){owner=found->second;InterlockedIncrement(&owner->refs);}}
    if(owner){closeOwner(owner);releaseOwner(owner);}
}
static void subscribe(LakeportPluginCall id,const char *event,const char *payload,size_t payload_len,void*){
    if ((!payload && payload_len) || (payload_len && memchr(payload,0,payload_len))) { lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"embedded NUL",12); return; }
    std::string payloadStorage(payload ? payload : "",payload_len); payload=payloadStorage.c_str();

    if(event&&lakeport_transport_v2::subscribe(id,event))return;
    if(!event||std::string(event)!="owner.stream.v2"){lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED,"unknown transport event",strlen("unknown transport event"));return;}
    if(payload&&*payload){lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"OWNER_SESSION_EXPECTS_EMPTY_CONFIG",strlen("OWNER_SESSION_EXPECTS_EMPTY_CONFIG"));return;}
    if(!available()||!jsonAvailable()){lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"SCOPED_STREAM_UNAVAILABLE",strlen("SCOPED_STREAM_UNAVAILABLE"));return;}
    auto *owner=new(std::nothrow) Owner();if(!owner||!uuid(owner->epoch)){if(owner)releaseOwner(owner);lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"owner allocation unavailable",strlen("owner allocation unavailable"));return;}
    owner->subscription=id;bool full=false,duplicate=false;
    {Guard lock(pool);full=owners.size()>=4;duplicate=subscriptions.count(id)!=0;
        if(!full&&!duplicate){owners[owner->epoch]=owner;subscriptions[id]=owner;InterlockedIncrement(&owner->refs);}}
    if(full||duplicate){releaseOwner(owner);lakeport_plugin_reject(id,static_cast<LakeportPluginErrorCode>(duplicate?3:4),duplicate?"DUPLICATE_OWNER_SUBSCRIPTION":"OWNER_SESSION_LIMIT",strlen(duplicate?"DUPLICATE_OWNER_SUBSCRIPTION":"OWNER_SESSION_LIMIT"));return;}
    std::string eventPayload="{\"schema\":\"lakeport.http.owner/2\",\"ownerEpoch\":"+quote(owner->epoch)+",\"maxHandles\":4,\"maxReadBytes\":262144,\"maxBufferedBytes\":1048576}";
    if(!lakeport_plugin_emit_event(id,eventPayload.c_str(),strlen(eventPayload.c_str())))closeOwner(owner);
    releaseOwner(owner);
}
static bool scopedInvoke(uint64_t requestId,const std::string& method,const char *payload){
    if(method=="capabilities.scoped.stream.v2"){lakeport_plugin_resolve(requestId,available()&&jsonAvailable()?"http-pull-owned.v2":"",strlen(available()&&jsonAvailable()?"http-pull-owned.v2":""));return true;}
    if(method!="open.scoped.stream.v2"&&method!="read.scoped.stream.v2"&&method!="release.scoped.stream.v2")return false;
    if(!available()||!jsonAvailable()){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"SCOPED_STREAM_UNAVAILABLE",strlen("SCOPED_STREAM_UNAVAILABLE"));return true;}
    JsonInput input;std::string epoch,key,raw;uint64_t offset=0,count=0;
    bool opening=method=="open.scoped.stream.v2",reading=method=="read.scoped.stream.v2";
    bool valid=opening?input.parse(payload,"lakeport.http.open/2",{L"ownerEpoch",L"request"}):reading?
        input.parse(payload,"lakeport.resource.read/1",{L"ownerEpoch",L"id",L"offset",L"maxBytes"}):input.parse(payload,"lakeport.resource.release/1",{L"ownerEpoch",L"id"});
    valid=valid&&input.string(L"ownerEpoch",epoch);
    if(opening)valid=valid&&input.string(L"request",raw);
    else valid=valid&&input.string(L"id",key)&&(!reading||(input.integer(L"offset",offset)&&input.integer(L"maxBytes",count)&&count>=1&&count<=262144));
    if(!valid){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"INVALID_SCOPED_JSON_OR_SHAPE",strlen("INVALID_SCOPED_JSON_OR_SHAPE"));return true;}
    Owner *owner=findOwner(epoch);if(!owner){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_CANCELLED,"UNKNOWN_OR_REVOKED_OWNER",strlen("UNKNOWN_OR_REVOKED_OWNER"));return true;}
    if(opening){
        auto *op=new(std::nothrow) Operation();if(!op){releaseOwner(owner);lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"HTTP allocation unavailable",strlen("HTTP allocation unavailable"));return true;}
        op->requestId=requestId;op->stream=op->opening=true;op->owner=owner;
        if(!parse(op,raw.c_str())){lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(op->failure?op->failure:3),op->message,strlen(op->message));release(op);return true;}
        if(!streamId(op->streamId)||!uuid(op->publicId)){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"resource identity unavailable",strlen("resource identity unavailable"));release(op);return true;}
        int error=0;const char *message="";
        {Guard lock(pool);if(InterlockedCompareExchange(&owner->closed,0,0)){error=5;message="OWNER_REVOKED_UNKNOWN_OUTCOME";}
            else if(owner->resources.size()>=4||physical>=4){error=4;message="OWNER_RESOURCE_OR_PHYSICAL_LIMIT";}
            else if(owner->resources.count(op->publicId)){error=4;message="RESOURCE_ID_COLLISION";}
            else{owner->resources[op->publicId]=op;physical++;}}
        if(error){lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(error),message,strlen(message));release(op);return true;}
    HANDLE thread=CreateThread(nullptr,0,worker,op,0,nullptr);if(thread)CloseHandle(thread);
        else{{Guard lock(pool);physical--;}retireStream(op,4,"STREAM_WORKER_UNAVAILABLE",false);release(op);}return true;
    }
    Operation *op=nullptr;{Guard lock(pool);auto found=owner->resources.find(key);if(found!=owner->resources.end()){op=found->second;InterlockedIncrement(&op->refs);}}
    if(!reading){{Guard lock(pool);owner->failures.erase(key);}bool had=op!=nullptr;if(op){retireStream(op,5,"RESOURCE_RELEASED_UNKNOWN_OUTCOME",false);release(op);}releaseOwner(owner);lakeport_plugin_resolve(requestId,had?"1":"0",strlen(had?"1":"0"));return true;}
    if(!op){OwnedFailure failure{4,"UNKNOWN_OR_RELEASED_RESOURCE",0};
        {Guard lock(pool);if(InterlockedCompareExchange(&owner->closed,0,0))failure={5,"UNKNOWN_OR_REVOKED_OWNER",0};
            else {auto found=owner->failures.find(key);if(found!=owner->failures.end()){failure=found->second;owner->failures.erase(found);}}}
        releaseOwner(owner);lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(failure.code),failure.message.c_str(),strlen(failure.message.c_str()));return true;}
    int error=0;const char *message="";bool timeout=false;
    {Guard lock(op->gate);
        if(cancelled(op)||op->retired){error=5;message="OWNER_REVOKED_OR_RESOURCE_RELEASED";}
        else if(op->opening||op->pending||offset!=op->delivered){error=3;message="INVALID_OFFSET_OR_PENDING_READ";}
        else if(GetTickCount64()>=op->deadline){error=6;message="TIMEOUT_UNKNOWN_OUTCOME";timeout=true;}
        else{op->pending=true;op->readRequest=requestId;op->maxRead=static_cast<DWORD>(count);WakeAllConditionVariable(&op->changed);}}
    if(timeout)retireStream(op,6,message,true);release(op);releaseOwner(owner);
    if(error)lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(error),message,strlen(message));return true;
}

static void invoke(LakeportPluginCall requestId,const char *name,const char *payload,size_t payload_len,void*){
    if ((!payload && payload_len) || (payload_len && memchr(payload,0,payload_len))) { lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"embedded NUL",12); return; }
    std::string payloadStorage(payload ? payload : "",payload_len); payload=payloadStorage.c_str();

    std::string method=name?name:"";
    if(lakeport_transport_v2::invoke(requestId,method,payloadStorage))return;
    if(scopedInvoke(requestId,method,payload))return;
    if(method=="capabilities.v1"){lakeport_plugin_resolve(requestId,available()?"http-binary.v1":"",strlen(available()?"http-binary.v1":""));return;}
    if(method=="capabilities.stream.v1"){lakeport_plugin_resolve(requestId,available()?"http-pull.v1":"",strlen(available()?"http-pull.v1":""));return;}
#ifdef LAKEPORT_TRANSPORT_TEST
    if(method=="__test.physicalSlots"){std::string n;{Guard lock(pool);n=std::to_string(physical);}lakeport_plugin_resolve(requestId,n.c_str(),strlen(n.c_str()));return;}
    if(method=="__test.pull.stats"){
        Operation *op=findStream(payload?payload:"");if(!op){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"retired",strlen("retired"));return;}
        std::string result;{Guard lock(op->gate);result=std::to_string(op->queryCalls)+"|"+std::to_string(op->readCalls)+"|"+std::to_string(op->delivered)+"|"+(op->pending?"1":"0");}
        release(op);lakeport_plugin_resolve(requestId,result.c_str(),strlen(result.c_str()));return;
    }
#endif
    if(method=="read.stream.v1"){
        std::vector<std::string> f;uint64_t amount=0;
        if(!payload||strlen(payload)>256||!fields(payload,2,f)||!digits(f[1],262144,amount)){
            lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"read maxBytes must be1...262144",strlen("read maxBytes must be1...262144"));return;}
        Operation *op=findStream(f[0]);
        if(!op){StreamFailure failure{4,"UNKNOWN_OR_RETIRED_STREAM",0};
            {Guard lock(pool);auto found=streamFailures.find(f[0]);if(found!=streamFailures.end()){failure=found->second;streamFailures.erase(found);}}
            lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(failure.code),failure.message.c_str(),strlen(failure.message.c_str()));return;}
        int error=0;const char *message="";bool timeout=false;
        {Guard lock(op->gate);
            if(op->retired){error=4;message="STREAM_NOT_OPEN";}
            else if(GetTickCount64()>=op->deadline){error=6;message="TIMEOUT_UNKNOWN_OUTCOME";timeout=true;}
            else if(op->opening){error=4;message="STREAM_NOT_OPEN";}
            else if(op->pending){error=3;message="ONE_PENDING_READ_PER_STREAM";}
            else{op->pending=true;op->readRequest=requestId;op->maxRead=static_cast<DWORD>(amount);WakeAllConditionVariable(&op->changed);}}
        if(timeout)retireStream(op,6,message,true);release(op);
        if(error)lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(error),message,strlen(message));return;
    }
    if(method=="close.stream.v1"){
        Operation *op=findStream(payload?payload:"");if(op){retireStream(op,5,"CANCELLED_UNKNOWN_OUTCOME",false);release(op);}
        {Guard lock(pool);streamFailures.erase(payload?payload:"");}lakeport_plugin_resolve(requestId,op?"1":"0",strlen(op?"1":"0"));return;
    }
    if(method=="cancel.v1"){
        Operation *op=nullptr;{Guard lock(pool);auto found=active.find(payload?payload:"");if(found!=active.end()){op=found->second;InterlockedIncrement(&op->refs);}}
        if(op){{Guard lock(op->gate);op->cancelled=true;WakeAllConditionVariable(&op->changed);}settle(op,5,"CANCELLED_UNKNOWN_OUTCOME");release(op);}
        lakeport_plugin_resolve(requestId,op?"1":"0",strlen(op?"1":"0"));return;
    }
    if(method!="request.v1"&&method!="open.stream.v1"){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED,"unknown transport version/method",strlen("unknown transport version/method"));return;}
    if(!available()){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"WinHTTP security/decoder policy unavailable",strlen("WinHTTP security/decoder policy unavailable"));return;}
    auto *op=new(std::nothrow) Operation();if(!op){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"HTTP allocation unavailable",strlen("HTTP allocation unavailable"));return;}
    op->requestId=requestId;op->stream=method=="open.stream.v1";op->opening=op->stream;
    if(!parse(op,payload)){lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(op->failure?op->failure:3),op->message,strlen(op->message));release(op);return;}
    if(op->stream&&!streamId(op->streamId)){lakeport_plugin_reject(requestId,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"stream identity unavailable",strlen("stream identity unavailable"));release(op);return;}
    bool duplicate=false,full=false;{Guard lock(pool);duplicate=op->stream?streams.count(op->streamId)!=0:active.count(op->input[0])!=0;full=physical>=4;
        if(!duplicate&&!full){if(op->stream)streams[op->streamId]=op;else active[op->input[0]]=op;physical++;}}
    if(duplicate||full){lakeport_plugin_reject(requestId,static_cast<LakeportPluginErrorCode>(duplicate?3:4),duplicate?"duplicate active request id":op->stream?"STREAM_HANDLE_LIMIT":"HTTP concurrency limit",strlen(duplicate?"duplicate active request id":op->stream?"STREAM_HANDLE_LIMIT":"HTTP concurrency limit"));release(op);return;}
    if(op->stream){
        InterlockedIncrement(&op->refs);op->hostResource=true;
        if(!lakeport_plugin_bind_resource(requestId,hostCancelResource,op)){
            op->hostResource=false;release(op);{Guard lock(pool);physical--;}
            retireStream(op,5,"HOST_OWNER_UNAVAILABLE_UNKNOWN_OUTCOME",false);release(op);return;
        }
    }
    HANDLE thread=CreateThread(nullptr,0,worker,op,0,nullptr);
    if(thread)CloseHandle(thread);
    else{{Guard lock(pool);physical--;}
        if(op->stream)retireStream(op,4,"STREAM_WORKER_UNAVAILABLE",false);else settle(op,4,"HTTP worker unavailable");release(op);}
}
}
extern "C" void lakeport_transport_windows_register(){
    lakeport_register_plugin("dev.lakeport.transport",lakeport_transport::invoke,lakeport_transport::subscribe,lakeport_transport::unsubscribe,nullptr);
}
