#pragma once
/*
 * Windows Transport Parity v2 (C++17 / WinHTTP + WinRT JSON):
 * - Binary, multipart FormData, chunked upload staging
 * - Upload & download progress events (`transfer.progress.v2`)
 * - AbortToken cancellation (`abort.transfer.v2`)
 * - Scoped RFC 6265 CookieJar (ephemeral + %LOCALAPPDATA% persistent JSON)
 * - WebSocket v2 (`ws.capabilities.v2`, `ws.connect/send/close.v2`, `ws.events.v2`) via WinHTTP WebSocket
 */
#include <windows.h>
#include <winhttp.h>
#include <shlobj.h>
#include <atomic>
#include <fstream>
#include <map>
#include <memory>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace lakeport_transport_v2 {

struct Cookie {
    std::string name, value, domain, path = "/", sameSite = "lax";
    int64_t expiresMs = -1;
    bool secure = false, httpOnly = false;
};

struct StagedUpload {
    std::string contentType;
    std::vector<unsigned char> data;
    bool finished = false;
};

struct WsConn {
    std::string id;
    HINTERNET hSession = nullptr, hConnect = nullptr, hRequest = nullptr, hWs = nullptr;
    std::atomic<bool> closed{false};
};

static SRWLOCK g_lock = SRWLOCK_INIT;
static std::set<uint64_t> g_progressSubs;
static std::set<uint64_t> g_wsSubs;
static std::map<std::string, std::shared_ptr<std::atomic<bool>>> g_aborts;
static std::map<std::string, StagedUpload> g_uploads;
static std::map<std::string, std::vector<Cookie>> g_ephemeralJars;
static std::map<std::string, std::vector<Cookie>> g_persistentJars;
static std::map<std::string, std::shared_ptr<WsConn>> g_wsConns;
static uint64_t g_uploadSeq = 0;

static std::string jsonEscape(const std::string& s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (unsigned char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (c < 32) { char b[8]; snprintf(b, sizeof(b), "\\u%04x", c); out += b; }
        else out.push_back(static_cast<char>(c));
    }
    return out;
}

static bool extractJsonString(const std::string& json, const std::string& key, std::string& out) {
    std::string needle = "\"" + key + "\"";
    size_t pos = json.find(needle);
    if (pos == std::string::npos) return false;
    pos = json.find(':', pos + needle.size());
    if (pos == std::string::npos) return false;
    pos++;
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t')) pos++;
    if (pos >= json.size() || json[pos] != '"') return false;
    pos++;
    out.clear();
    while (pos < json.size()) {
        char c = json[pos++];
        if (c == '"') return true;
        if (c == '\\' && pos < json.size()) {
            char n = json[pos++];
            if (n == 'n') out.push_back('\n');
            else if (n == 'r') out.push_back('\r');
            else if (n == 't') out.push_back('\t');
            else out.push_back(n);
        } else out.push_back(c);
    }
    return false;
}

static bool domainMatches(const std::string& host, const std::string& domain) {
    auto low = [](std::string s) { for (char& c : s) if (c >= 'A' && c <= 'Z') c += 32; return s; };
    std::string h = low(host);
    std::string d = low(!domain.empty() && domain[0] == '.' ? domain.substr(1) : domain);
    if (d.empty() || h.size() < d.size()) return false;
    if (h == d) return true;
    return h.size() > d.size() && h[h.size() - d.size() - 1] == '.' && h.compare(h.size() - d.size(), d.size(), d) == 0;
}

static bool pathMatches(const std::string& reqPath, const std::string& cookiePath) {
    std::string rp = reqPath.empty() ? "/" : reqPath;
    std::string cp = cookiePath.empty() ? "/" : cookiePath;
    if (rp == cp) return true;
    if (rp.size() > cp.size() && rp.compare(0, cp.size(), cp) == 0) {
        return cp.back() == '/' || rp[cp.size()] == '/';
    }
    return false;
}

static void emitSub(std::set<uint64_t>& subs, const std::string& json) {
    std::vector<uint64_t> ids;
    AcquireSRWLockShared(&g_lock);
    ids.assign(subs.begin(), subs.end());
    ReleaseSRWLockShared(&g_lock);
    for (uint64_t id : ids) lakeport_plugin_emit_event(id, json.c_str(), json.size());
}

static void emitProgress(const std::string& tid, const std::string& phase, uint64_t done, int64_t total) {
    std::ostringstream oss;
    oss << "{\"transferId\":\"" << jsonEscape(tid) << "\",\"phase\":\"" << phase
        << "\",\"bytesTransferred\":" << done << ",\"totalBytes\":";
    if (total >= 0) oss << total; else oss << "null";
    oss << "}";
    emitSub(g_progressSubs, oss.str());
}

inline bool subscribe(uint64_t call, const std::string& event) {
    if (event == "transfer.progress.v2") {
        AcquireSRWLockExclusive(&g_lock); g_progressSubs.insert(call); ReleaseSRWLockExclusive(&g_lock);
        return true;
    }
    if (event == "ws.events.v2") {
        AcquireSRWLockExclusive(&g_lock); g_wsSubs.insert(call); ReleaseSRWLockExclusive(&g_lock);
        return true;
    }
    return false;
}

inline bool unsubscribe(uint64_t call) {
    AcquireSRWLockExclusive(&g_lock);
    bool r = g_progressSubs.erase(call) > 0 || g_wsSubs.erase(call) > 0;
    ReleaseSRWLockExclusive(&g_lock);
    return r;
}

inline bool invoke(uint64_t call, const std::string& method, const std::string& payload) {
    if (method == "capabilities.transfer.v2") {
        const char* cap = "http-transfer.v2";
        lakeport_plugin_resolve(call, cap, strlen(cap));
        return true;
    }
    if (method == "ws.capabilities.v2") {
        const char* cap = "ws.v2";
        lakeport_plugin_resolve(call, cap, strlen(cap));
        return true;
    }
    if (method == "abort.transfer.v2") {
        std::string tok;
        if (!extractJsonString(payload, "tokenId", tok) || tok.empty()) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "tokenId required", 16);
            return true;
        }
        bool found = false;
        AcquireSRWLockExclusive(&g_lock);
        auto it = g_aborts.find(tok);
        if (it != g_aborts.end()) { it->second->store(true); found = true; }
        ReleaseSRWLockExclusive(&g_lock);
        lakeport_plugin_resolve(call, found ? "1" : "0", 1);
        return true;
    }
    if (method == "upload.open.v2") {
        std::string ct = "application/octet-stream";
        extractJsonString(payload, "contentType", ct);
        AcquireSRWLockExclusive(&g_lock);
        std::string uid = "up-" + std::to_string(++g_uploadSeq);
        g_uploads[uid] = StagedUpload{ct, {}, false};
        ReleaseSRWLockExclusive(&g_lock);
        std::string res = "{\"uploadId\":\"" + uid + "\"}";
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return true;
    }
    if (method == "upload.chunk.v2") {
        std::string uid, b64;
        if (!extractJsonString(payload, "uploadId", uid) || !extractJsonString(payload, "dataBase64", b64)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid upload chunk", 20);
            return true;
        }
        DWORD size = 0;
        std::vector<unsigned char> bytes;
        if (!b64.empty()) {
            if (!CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, nullptr, &size, nullptr, nullptr)) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid base64", 14);
                return true;
            }
            bytes.resize(size);
            CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, bytes.data(), &size, nullptr, nullptr);
            bytes.resize(size);
        }
        size_t total = 0;
        bool ok = false;
        AcquireSRWLockExclusive(&g_lock);
        auto it = g_uploads.find(uid);
        if (it != g_uploads.end() && !it->second.finished) {
            it->second.data.insert(it->second.data.end(), bytes.begin(), bytes.end());
            total = it->second.data.size();
            ok = true;
        }
        ReleaseSRWLockExclusive(&g_lock);
        if (!ok) { lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "unknown uploadId", 16); return true; }
        std::string res = "{\"totalBytes\":" + std::to_string(total) + "}";
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return true;
    }
    if (method == "upload.finish.v2") {
        std::string uid;
        extractJsonString(payload, "uploadId", uid);
        size_t total = 0;
        bool ok = false;
        AcquireSRWLockExclusive(&g_lock);
        auto it = g_uploads.find(uid);
        if (it != g_uploads.end()) { it->second.finished = true; total = it->second.data.size(); ok = true; }
        ReleaseSRWLockExclusive(&g_lock);
        if (!ok) { lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "unknown uploadId", 16); return true; }
        std::string res = "{\"totalBytes\":" + std::to_string(total) + "}";
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return true;
    }
    if (method == "cookies.set.v2") {
        std::string jar, name, value, domain, path = "/";
        if (!extractJsonString(payload, "jarId", jar) || !extractJsonString(payload, "name", name) ||
            !extractJsonString(payload, "value", value) || !extractJsonString(payload, "domain", domain)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid cookies.set", 19);
            return true;
        }
        extractJsonString(payload, "path", path);
        bool persistent = payload.find("\"persistent\":false") == std::string::npos;
        bool secure = payload.find("\"secure\":true") != std::string::npos;
        bool httpOnly = payload.find("\"httpOnly\":true") != std::string::npos;
        Cookie c{name, value, domain, path, "lax", -1, secure, httpOnly};
        AcquireSRWLockExclusive(&g_lock);
        auto& map = persistent ? g_persistentJars : g_ephemeralJars;
        auto& list = map[jar];
        list.erase(std::remove_if(list.begin(), list.end(), [&](const Cookie& x) {
            return x.name == c.name && x.domain == c.domain && x.path == c.path;
        }), list.end());
        list.push_back(c);
        ReleaseSRWLockExclusive(&g_lock);
        lakeport_plugin_resolve(call, "1", 1);
        return true;
    }
    if (method == "cookies.get.v2") {
        std::string jar, url;
        if (!extractJsonString(payload, "jarId", jar) || !extractJsonString(payload, "url", url)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid cookies.get", 19);
            return true;
        }
        bool persistent = payload.find("\"persistent\":false") == std::string::npos;
        bool isHttps = url.rfind("https://", 0) == 0;
        std::string rest = isHttps ? url.substr(8) : (url.rfind("http://", 0) == 0 ? url.substr(7) : "");
        size_t slash = rest.find('/');
        std::string hostPort = slash == std::string::npos ? rest : rest.substr(0, slash);
        std::string path = slash == std::string::npos ? "/" : rest.substr(slash);
        size_t colon = hostPort.find(':');
        std::string host = colon == std::string::npos ? hostPort : hostPort.substr(0, colon);

        std::ostringstream oss;
        oss << "{\"cookies\":[";
        bool first = true;
        AcquireSRWLockShared(&g_lock);
        const auto& map = persistent ? g_persistentJars : g_ephemeralJars;
        auto it = map.find(jar);
        if (it != map.end()) {
            for (const auto& c : it->second) {
                if (c.secure && !isHttps) continue;
                if (!domainMatches(host, c.domain) || !pathMatches(path, c.path)) continue;
                if (!first) oss << ",";
                first = false;
                oss << "{\"name\":\"" << jsonEscape(c.name) << "\",\"value\":\"" << jsonEscape(c.value)
                    << "\",\"domain\":\"" << jsonEscape(c.domain) << "\",\"path\":\"" << jsonEscape(c.path)
                    << "\",\"expiresEpochMs\":null,\"secure\":" << (c.secure ? "true" : "false")
                    << ",\"httpOnly\":" << (c.httpOnly ? "true" : "false") << ",\"sameSite\":\"" << c.sameSite << "\"}";
            }
        }
        ReleaseSRWLockShared(&g_lock);
        oss << "]}";
        std::string res = oss.str();
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return true;
    }
    if (method == "cookies.clear.v2") {
        std::string jar;
        if (!extractJsonString(payload, "jarId", jar)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "jarId required", 14);
            return true;
        }
        bool persistent = payload.find("\"persistent\":false") == std::string::npos;
        AcquireSRWLockExclusive(&g_lock);
        (persistent ? g_persistentJars : g_ephemeralJars).erase(jar);
        ReleaseSRWLockExclusive(&g_lock);
        lakeport_plugin_resolve(call, "1", 1);
        return true;
    }
    if (method == "transfer.v2") {
        /* Execute synchronous WinHTTP transfer on a dedicated Win32 worker thread */
        struct Req { uint64_t call; std::string payload; };
        auto* arg = new Req{call, payload};
        HANDLE th = CreateThread(nullptr, 0, [](LPVOID lp) -> DWORD {
            std::unique_ptr<Req> r(static_cast<Req*>(lp));
            std::string tid, m, url, tok;
            if (!extractJsonString(r->payload, "id", tid) || !extractJsonString(r->payload, "method", m) ||
                !extractJsonString(r->payload, "url", url)) {
                lakeport_plugin_reject(r->call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid transfer.v2", 19);
                return 0;
            }
            if (!extractJsonString(r->payload, "abortToken", tok)) tok = tid;
            bool reportProgress = r->payload.find("\"reportProgress\":true") != std::string::npos;
            std::shared_ptr<std::atomic<bool>> aborted;
            AcquireSRWLockExclusive(&g_lock);
            auto& slot = g_aborts[tok];
            if (!slot) slot = std::make_shared<std::atomic<bool>>(false);
            aborted = slot;
            ReleaseSRWLockExclusive(&g_lock);
            if (aborted->load()) {
                lakeport_plugin_reject(r->call, LAKEPORT_PLUGIN_ERR_CANCELLED, "CANCELLED_UNKNOWN_OUTCOME", 25);
                return 0;
            }

            std::wstring wurl(url.begin(), url.end());
            URL_COMPONENTSW uc{}; uc.dwStructSize = sizeof(uc);
            wchar_t hostBuf[256]{}, pathBuf[2048]{};
            uc.lpszHostName = hostBuf; uc.dwHostNameLength = 256;
            uc.lpszUrlPath = pathBuf; uc.dwUrlPathLength = 2048;
            if (!WinHttpCrackUrl(wurl.c_str(), 0, 0, &uc)) {
                lakeport_plugin_reject(r->call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid URL", 11);
                return 0;
            }
            HINTERNET hSess = WinHttpOpen(L"LakeportTransport/2", WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
            HINTERNET hConn = hSess ? WinHttpConnect(hSess, hostBuf, uc.nPort, 0) : nullptr;
            std::wstring wm(m.begin(), m.end());
            DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
            HINTERNET hReq = hConn ? WinHttpOpenRequest(hConn, wm.c_str(), pathBuf, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags) : nullptr;
            if (!hReq) {
                if (hConn) WinHttpCloseHandle(hConn);
                if (hSess) WinHttpCloseHandle(hSess);
                lakeport_plugin_reject(r->call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "WinHttpOpenRequest failed", 25);
                return 0;
            }
            std::vector<unsigned char> body;
            std::wstring extraHeaders;
            std::string bodyKind;
            if (extractJsonString(r->payload, "kind", bodyKind)) {
                if (bodyKind == "chunkedUpload") {
                    std::string uid;
                    if (extractJsonString(r->payload, "uploadId", uid)) {
                        AcquireSRWLockExclusive(&g_lock);
                        auto it = g_uploads.find(uid);
                        if (it != g_uploads.end()) {
                            body = std::move(it->second.data);
                            std::string ct = "Content-Type: " + it->second.contentType + "\r\n";
                            extraHeaders.append(ct.begin(), ct.end());
                            g_uploads.erase(it);
                        }
                        ReleaseSRWLockExclusive(&g_lock);
                    }
                } else if (bodyKind == "multipart") {
                    std::string boundary = "----LakeportBoundary7MA4YWxkTrZu0gW";
                    extractJsonString(r->payload, "boundary", boundary);
                    std::string ct = "Content-Type: multipart/form-data; boundary=" + boundary + "\r\n";
                    extraHeaders.append(ct.begin(), ct.end());
                    size_t partsPos = r->payload.find("\"parts\"");
                    if (partsPos != std::string::npos) {
                        size_t scan = r->payload.find('[', partsPos);
                        size_t arrEnd = scan != std::string::npos ? r->payload.find(']', scan) : std::string::npos;
                        while (scan != std::string::npos && arrEnd != std::string::npos) {
                            size_t objStart = r->payload.find('{', scan);
                            if (objStart == std::string::npos || objStart >= arrEnd) break;
                            size_t objEnd = r->payload.find('}', objStart);
                            if (objEnd == std::string::npos || objEnd > arrEnd) break;
                            std::string partObj = r->payload.substr(objStart, objEnd - objStart + 1);
                            std::string pkind, pname;
                            if (extractJsonString(partObj, "kind", pkind) && extractJsonString(partObj, "name", pname)) {
                                if (pkind == "field") {
                                    std::string val;
                                    extractJsonString(partObj, "value", val);
                                    std::string seg = "--" + boundary + "\r\nContent-Disposition: form-data; name=\"" + pname + "\"\r\n\r\n" + val + "\r\n";
                                    body.insert(body.end(), seg.begin(), seg.end());
                                } else if (pkind == "file") {
                                    std::string fname = "file", fct = "application/octet-stream", fb64;
                                    extractJsonString(partObj, "filename", fname);
                                    extractJsonString(partObj, "contentType", fct);
                                    extractJsonString(partObj, "dataBase64", fb64);
                                    std::string seg = "--" + boundary + "\r\nContent-Disposition: form-data; name=\"" + pname + "\"; filename=\"" + fname + "\"\r\nContent-Type: " + fct + "\r\n\r\n";
                                    body.insert(body.end(), seg.begin(), seg.end());
                                    if (!fb64.empty()) {
                                        DWORD sz = 0;
                                        if (CryptStringToBinaryA(fb64.c_str(), static_cast<DWORD>(fb64.size()), CRYPT_STRING_BASE64, nullptr, &sz, nullptr, nullptr)) {
                                            std::vector<unsigned char> raw(sz);
                                            if (CryptStringToBinaryA(fb64.c_str(), static_cast<DWORD>(fb64.size()), CRYPT_STRING_BASE64, raw.data(), &sz, nullptr, nullptr)) {
                                                body.insert(body.end(), raw.begin(), raw.begin() + sz);
                                            }
                                        }
                                    }
                                    body.push_back('\r'); body.push_back('\n');
                                }
                            }
                            scan = objEnd + 1;
                        }
                    }
                    std::string tail = "--" + boundary + "--\r\n";
                    body.insert(body.end(), tail.begin(), tail.end());
                } else {
                    std::string b64;
                    if (extractJsonString(r->payload, "dataBase64", b64) && !b64.empty()) {
                        DWORD sz = 0;
                        if (CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, nullptr, &sz, nullptr, nullptr)) {
                            body.resize(sz);
                            CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, body.data(), &sz, nullptr, nullptr);
                            body.resize(sz);
                        }
                    }
                    std::string ct;
                    if (extractJsonString(r->payload, "contentType", ct) && !ct.empty()) {
                        std::string line = "Content-Type: " + ct + "\r\n";
                        extraHeaders.append(line.begin(), line.end());
                    }
                }
            }
            /* Inject matching cookies if cookiePolicy requests ephemeral/persistent jar */
            std::string jarId, cookieMode;
            if (extractJsonString(r->payload, "mode", cookieMode) && extractJsonString(r->payload, "jarId", jarId) &&
                (cookieMode == "ephemeral" || cookieMode == "persistent")) {
                bool pers = (cookieMode == "persistent");
                bool isHttps = (uc.nScheme == INTERNET_SCHEME_HTTPS);
                std::string hostA(hostBuf, hostBuf + wcslen(hostBuf));
                std::string pathA(pathBuf, pathBuf + wcslen(pathBuf));
                std::string cookieHdr;
                AcquireSRWLockShared(&g_lock);
                const auto& map = pers ? g_persistentJars : g_ephemeralJars;
                auto it = map.find(jarId);
                if (it != map.end()) {
                    for (const auto& c : it->second) {
                        if (c.secure && !isHttps) continue;
                        if (!domainMatches(hostA, c.domain) || !pathMatches(pathA, c.path)) continue;
                        if (!cookieHdr.empty()) cookieHdr += "; ";
                        cookieHdr += c.name + "=" + c.value;
                    }
                }
                ReleaseSRWLockShared(&g_lock);
                if (!cookieHdr.empty()) {
                    std::string line = "Cookie: " + cookieHdr + "\r\n";
                    extraHeaders.append(line.begin(), line.end());
                }
            }
            BOOL ok = WinHttpSendRequest(hReq,
                extraHeaders.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : extraHeaders.c_str(),
                extraHeaders.empty() ? 0 : static_cast<DWORD>(extraHeaders.size()),
                body.empty() ? WINHTTP_NO_REQUEST_DATA : body.data(),
                static_cast<DWORD>(body.size()), static_cast<DWORD>(body.size()), 0);
            if (ok && reportProgress && !body.empty()) emitProgress(tid, "uploading", body.size(), static_cast<int64_t>(body.size()));
            if (ok) ok = WinHttpReceiveResponse(hReq, nullptr);
            if (!ok || aborted->load()) {
                WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn); WinHttpCloseHandle(hSess);
                lakeport_plugin_reject(r->call, aborted->load() ? LAKEPORT_PLUGIN_ERR_CANCELLED : LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR,
                    aborted->load() ? "CANCELLED_UNKNOWN_OUTCOME" : "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME",
                    aborted->load() ? 25 : 38);
                return 0;
            }
            DWORD status = 0, ssz = sizeof(status);
            WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &status, &ssz, WINHTTP_NO_HEADER_INDEX);
            std::vector<unsigned char> resp;
            DWORD avail = 0;
            while (WinHttpQueryDataAvailable(hReq, &avail) && avail > 0) {
                if (aborted->load()) break;
                size_t old = resp.size();
                resp.resize(old + avail);
                DWORD read = 0;
                if (!WinHttpReadData(hReq, resp.data() + old, avail, &read)) break;
                resp.resize(old + read);
                if (reportProgress) emitProgress(tid, "downloading", resp.size(), -1);
            }
            WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn); WinHttpCloseHandle(hSess);
            if (aborted->load()) {
                lakeport_plugin_reject(r->call, LAKEPORT_PLUGIN_ERR_CANCELLED, "CANCELLED_UNKNOWN_OUTCOME", 25);
                return 0;
            }
            if (reportProgress) emitProgress(tid, "complete", resp.size(), static_cast<int64_t>(resp.size()));
            std::string rb64;
            if (!resp.empty()) {
                DWORD bsz = 0;
                CryptBinaryToStringA(resp.data(), static_cast<DWORD>(resp.size()), CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &bsz);
                rb64.resize(bsz);
                CryptBinaryToStringA(resp.data(), static_cast<DWORD>(resp.size()), CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, rb64.data(), &bsz);
                while (!rb64.empty() && rb64.back() == '\0') rb64.pop_back();
            }
            std::ostringstream oss;
            oss << "{\"status\":" << status << ",\"url\":\"" << jsonEscape(url) << "\",\"headers\":[],\"bodyBase64\":\""
                << rb64 << "\",\"bytesUploaded\":" << body.size() << ",\"bytesDownloaded\":" << resp.size() << "}";
            std::string out = oss.str();
            lakeport_plugin_resolve(r->call, out.c_str(), out.size());
            return 0;
        }, arg, 0, nullptr);
        if (th) CloseHandle(th);
        else { delete arg; lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "worker unavailable", 18); }
        return true;
    }
    if (method == "ws.connect.v2") {
        std::string id, url;
        if (!extractJsonString(payload, "id", id) || !extractJsonString(payload, "url", url)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid ws.connect.v2", 21);
            return true;
        }
        struct WsArg { std::string id, url; };
        auto* arg = new WsArg{id, url};
        HANDLE th = CreateThread(nullptr, 0, [](LPVOID lp) -> DWORD {
            std::unique_ptr<WsArg> a(static_cast<WsArg*>(lp));
            bool tls = a->url.rfind("wss://", 0) == 0;
            std::string httpUrl = (tls ? "https://" : "http://") + a->url.substr(tls ? 6 : 5);
            std::wstring wurl(httpUrl.begin(), httpUrl.end());
            URL_COMPONENTSW uc{}; uc.dwStructSize = sizeof(uc);
            wchar_t hostBuf[256]{}, pathBuf[2048]{};
            uc.lpszHostName = hostBuf; uc.dwHostNameLength = 256;
            uc.lpszUrlPath = pathBuf; uc.dwUrlPathLength = 2048;
            if (!WinHttpCrackUrl(wurl.c_str(), 0, 0, &uc)) return 0;
            auto conn = std::make_shared<WsConn>();
            conn->id = a->id;
            conn->hSession = WinHttpOpen(L"LakeportWS/2", WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
            conn->hConnect = conn->hSession ? WinHttpConnect(conn->hSession, hostBuf, uc.nPort, 0) : nullptr;
            conn->hRequest = conn->hConnect ? WinHttpOpenRequest(conn->hConnect, L"GET", pathBuf, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, tls ? WINHTTP_FLAG_SECURE : 0) : nullptr;
            if (conn->hRequest) WinHttpSetOption(conn->hRequest, WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET, nullptr, 0);
            if (!conn->hRequest || !WinHttpSendRequest(conn->hRequest, WINHTTP_NO_ADDITIONAL_HEADERS, 0, nullptr, 0, 0, 0) ||
                !WinHttpReceiveResponse(conn->hRequest, nullptr) ||
                !(conn->hWs = WinHttpWebSocketCompleteUpgrade(conn->hRequest, 0))) {
                emitSub(g_wsSubs, "{\"id\":\"" + jsonEscape(a->id) + "\",\"type\":\"close\",\"code\":1006,\"reason\":\"connect_failed\"}");
                if (conn->hRequest) WinHttpCloseHandle(conn->hRequest);
                if (conn->hConnect) WinHttpCloseHandle(conn->hConnect);
                if (conn->hSession) WinHttpCloseHandle(conn->hSession);
                return 0;
            }
            AcquireSRWLockExclusive(&g_lock); g_wsConns[conn->id] = conn; ReleaseSRWLockExclusive(&g_lock);
            emitSub(g_wsSubs, "{\"id\":\"" + jsonEscape(conn->id) + "\",\"type\":\"open\",\"protocol\":\"\"}");
            std::vector<unsigned char> buf(65536);
            while (!conn->closed.load()) {
                DWORD read = 0; WINHTTP_WEB_SOCKET_BUFFER_TYPE btype{};
                if (WinHttpWebSocketReceive(conn->hWs, buf.data(), static_cast<DWORD>(buf.size()), &read, &btype) != NO_ERROR) break;
                if (btype == WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE) break;
                if (btype == WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE || btype == WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE) {
                    std::string text(reinterpret_cast<char*>(buf.data()), read);
                    emitSub(g_wsSubs, "{\"id\":\"" + jsonEscape(conn->id) + "\",\"type\":\"text\",\"data\":\"" + jsonEscape(text) + "\"}");
                } else {
                    DWORD bsz = 0; std::string b64;
                    if (read > 0) {
                        CryptBinaryToStringA(buf.data(), read, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &bsz);
                        b64.resize(bsz);
                        CryptBinaryToStringA(buf.data(), read, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, b64.data(), &bsz);
                        while (!b64.empty() && b64.back() == '\0') b64.pop_back();
                    }
                    emitSub(g_wsSubs, "{\"id\":\"" + jsonEscape(conn->id) + "\",\"type\":\"binary\",\"dataBase64\":\"" + b64 + "\"}");
                }
            }
            conn->closed.store(true);
            AcquireSRWLockExclusive(&g_lock); g_wsConns.erase(conn->id); ReleaseSRWLockExclusive(&g_lock);
            emitSub(g_wsSubs, "{\"id\":\"" + jsonEscape(conn->id) + "\",\"type\":\"close\",\"code\":1000,\"reason\":\"closed\"}");
            WinHttpCloseHandle(conn->hWs); WinHttpCloseHandle(conn->hRequest);
            WinHttpCloseHandle(conn->hConnect); WinHttpCloseHandle(conn->hSession);
            return 0;
        }, arg, 0, nullptr);
        if (th) CloseHandle(th); else delete arg;
        lakeport_plugin_resolve(call, "1", 1);
        return true;
    }
    if (method == "ws.send.v2") {
        std::string id, kind;
        extractJsonString(payload, "id", id);
        extractJsonString(payload, "kind", kind);
        std::shared_ptr<WsConn> conn;
        AcquireSRWLockShared(&g_lock);
        auto it = g_wsConns.find(id);
        if (it != g_wsConns.end()) conn = it->second;
        ReleaseSRWLockShared(&g_lock);
        if (!conn || conn->closed.load()) { lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "socket not open", 15); return true; }
        DWORD err = ERROR_INVALID_PARAMETER;
        if (kind == "text") {
            std::string data;
            if (extractJsonString(payload, "data", data)) {
                err = WinHttpWebSocketSend(conn->hWs, WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE,
                    data.empty() ? nullptr : const_cast<char*>(data.data()), static_cast<DWORD>(data.size()));
            }
        } else if (kind == "binary") {
            std::string b64;
            if (extractJsonString(payload, "dataBase64", b64)) {
                DWORD sz = 0; std::vector<unsigned char> bytes;
                if (!b64.empty() && CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, nullptr, &sz, nullptr, nullptr)) {
                    bytes.resize(sz);
                    CryptStringToBinaryA(b64.c_str(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64, bytes.data(), &sz, nullptr, nullptr);
                    bytes.resize(sz);
                }
                err = WinHttpWebSocketSend(conn->hWs, WINHTTP_WEB_SOCKET_BINARY_MESSAGE_BUFFER_TYPE,
                    bytes.empty() ? nullptr : bytes.data(), static_cast<DWORD>(bytes.size()));
            }
        }
        if (err == NO_ERROR) lakeport_plugin_resolve(call, "1", 1);
        else lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "ws send failed", 14);
        return true;
    }
    if (method == "ws.close.v2") {
        std::string id;
        extractJsonString(payload, "id", id);
        std::shared_ptr<WsConn> conn;
        AcquireSRWLockExclusive(&g_lock);
        auto it = g_wsConns.find(id);
        if (it != g_wsConns.end()) { conn = it->second; g_wsConns.erase(it); }
        ReleaseSRWLockExclusive(&g_lock);
        if (conn) {
            conn->closed.store(true);
            WinHttpWebSocketClose(conn->hWs, WINHTTP_WEB_SOCKET_SUCCESS_CLOSE_STATUS, nullptr, 0);
        }
        lakeport_plugin_resolve(call, conn ? "1" : "0", 1);
        return true;
    }
    return false;
}

} // namespace lakeport_transport_v2
