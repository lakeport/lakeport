// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
#pragma once
// Test-probe declarations for the actual production translation unit. The
// packaged .cpp is self-contained; no flattened-header staging assumption.
#include <cstdint>
#include <string>
#include <vector>
namespace lakeport_transport {
std::string pack(const std::string&,const std::string&);
bool fields(const std::string&,size_t,std::vector<std::string>&);
std::string encode64(const std::vector<unsigned char>&);
bool decode64(const std::string&,std::vector<unsigned char>&,size_t encodedLimit=1047552,size_t decodedLimit=785664);
bool digits(const std::string&,uint64_t,uint64_t&,bool zero=false);
}
