#include <cassert>
#include <cstring>
#include <cstdio>
#include "../../linux/native_http_request_codec.h"
int main(){const char encoded[]="X|a\\pb|X|\\\\|";LpWireHeader *headers=nullptr;size_t count=0;assert(lp_http_request_decode_headers(encoded,sizeof(encoded)-1,&headers,&count)==LP_HTTP_HEADERS_OK);assert(count==2&&!std::strcmp(headers[0].val,"a|b")&&!std::strcmp(headers[1].val,"\\"));lp_wire_free_headers(headers,count);headers=reinterpret_cast<LpWireHeader *>(1);count=99;assert(lp_http_request_decode_headers("broken",6,&headers,&count)==LP_HTTP_HEADERS_INVALID&&!headers&&!count);std::puts("C++17 caller with actual C backend: valid escapes/error atomicity PASS");}
