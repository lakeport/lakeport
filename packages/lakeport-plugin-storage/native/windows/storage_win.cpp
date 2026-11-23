/*
 * Lakeport Storage Plugin — Windows Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: Windows DPAPI (`CryptProtectData`/`CryptUnprotectData`) + Windows Credential
 *    Manager (`CredWriteW`/`CredReadW`/`CredDeleteW`/`CredEnumerateW`), advertising
 *    `securityLevel: "osCredentialStore"`.
 * 2. Embedded SQLite: Dynamic loader for Windows inbox `winsqlite3.dll` (with fallback to
 *    `sqlite3.dll`) executed on a dedicated Win32 worker thread with parameterized queries,
 *    WAL mode, atomic transactions, `PRAGMA user_version` migrations, native signed 64-bit
 *    V1 (`v1IntegerDomain: "int64"`), and V2 lossless signed 64-bit canonical decimal integer wire encoding.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <wincrypt.h>
#include <wincred.h>
#include <shlobj.h>
#include "lakeport_plugin_win.h"

#include <algorithm>
#include <cctype>
#include <clocale>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <iomanip>
#include <limits>
#include <locale>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

namespace lakeport_storage_win {

/* ---------------- Domain Bounds ---------------- */
constexpr int64_t LP_JS_SAFE_INT_MIN = -9007199254740991LL;
constexpr int64_t LP_JS_SAFE_INT_MAX = 9007199254740991LL;
constexpr size_t LP_MAX_SQL_BYTES = 262144;
constexpr size_t LP_MAX_PARAMS = 256;
constexpr size_t LP_MAX_TX_STATEMENTS = 256;
constexpr size_t LP_MAX_MIGRATIONS = 256;
constexpr int64_t LP_MAX_MIGRATION_VERSION = 2147483647LL;
constexpr int64_t LP_MAX_BUSY_TIMEOUT_MS = 60000;

/* ---------------- Dynamic winsqlite3.dll / sqlite3.dll ABI ---------------- */
struct sqlite3;
struct sqlite3_stmt;
using sqlite3_destructor_type = void (*)(void*);

constexpr int LP_SQLITE_OK = 0;
constexpr int LP_SQLITE_ROW = 100;
constexpr int LP_SQLITE_DONE = 101;
constexpr int LP_SQLITE_INTEGER = 1;
constexpr int LP_SQLITE_FLOAT = 2;
constexpr int LP_SQLITE_TEXT = 3;
constexpr int LP_SQLITE_BLOB = 4;
constexpr int LP_SQLITE_OPEN_READONLY = 0x00000001;
constexpr int LP_SQLITE_OPEN_READWRITE = 0x00000002;
constexpr int LP_SQLITE_OPEN_CREATE = 0x00000004;
constexpr int LP_SQLITE_OPEN_FULLMUTEX = 0x00010000;
#define LP_SQLITE_TRANSIENT ((sqlite3_destructor_type)-1)

struct SqliteApi {
    HMODULE lib = nullptr;
    const char* (__cdecl *libversion)() = nullptr;
    int (__cdecl *open_v2)(const char*, sqlite3**, int, const char*) = nullptr;
    int (__cdecl *close_v2)(sqlite3*) = nullptr;
    int (__cdecl *busy_timeout)(sqlite3*, int) = nullptr;
    int (__cdecl *exec)(sqlite3*, const char*, int (*)(void*, int, char**, char**), void*, char**) = nullptr;
    const char* (__cdecl *errmsg)(sqlite3*) = nullptr;
    int (__cdecl *prepare_v2)(sqlite3*, const char*, int, sqlite3_stmt**, const char**) = nullptr;
    int (__cdecl *stmt_readonly)(sqlite3_stmt*) = nullptr;
    int (__cdecl *bind_parameter_count)(sqlite3_stmt*) = nullptr;
    int (__cdecl *step)(sqlite3_stmt*) = nullptr;
    int (__cdecl *finalize)(sqlite3_stmt*) = nullptr;
    int (__cdecl *bind_null)(sqlite3_stmt*, int) = nullptr;
    int (__cdecl *bind_int64)(sqlite3_stmt*, int, int64_t) = nullptr;
    int (__cdecl *bind_double)(sqlite3_stmt*, int, double) = nullptr;
    int (__cdecl *bind_text)(sqlite3_stmt*, int, const char*, int, sqlite3_destructor_type) = nullptr;
    int (__cdecl *bind_blob)(sqlite3_stmt*, int, const void*, int, sqlite3_destructor_type) = nullptr;
    int (__cdecl *column_count)(sqlite3_stmt*) = nullptr;
    const char* (__cdecl *column_name)(sqlite3_stmt*, int) = nullptr;
    int (__cdecl *column_type)(sqlite3_stmt*, int) = nullptr;
    int64_t (__cdecl *column_int64)(sqlite3_stmt*, int) = nullptr;
    double (__cdecl *column_double)(sqlite3_stmt*, int) = nullptr;
    const unsigned char* (__cdecl *column_text)(sqlite3_stmt*, int) = nullptr;
    const void* (__cdecl *column_blob)(sqlite3_stmt*, int) = nullptr;
    int (__cdecl *column_bytes)(sqlite3_stmt*, int) = nullptr;
    int (__cdecl *changes)(sqlite3*) = nullptr;
    int64_t (__cdecl *changes64)(sqlite3*) = nullptr;
    int64_t (__cdecl *last_insert_rowid)(sqlite3*) = nullptr;
    bool available = false;
    bool workerStarted = false;
    std::string dllName;
};

struct DbEntry {
    sqlite3* db = nullptr;
    bool readOnly = false;
};

static SqliteApi g_sql;
static INIT_ONCE g_once = INIT_ONCE_STATIC_INIT;
static SRWLOCK g_qLock = SRWLOCK_INIT;
static CONDITION_VARIABLE g_qCv = CONDITION_VARIABLE_INIT;
struct SqlTask { LakeportPluginCall call; std::string method; std::string payload; };
static std::deque<SqlTask> g_queue;
static std::map<std::string, DbEntry> g_dbs;
static uint64_t g_dbSeq = 0;

/* ---------------- Strict Canonical Integer, Base64 & JSON Parser ---------------- */
struct JVal {
    enum Kind { Null, Bool, Num, Str, Arr, Obj } kind = Null;
    bool b = false;
    double num = 0;
    bool numFinite = false;
    int64_t i64 = 0;
    bool isCanonicalInt64 = false;
    std::string rawNum;
    std::string str;
    std::vector<JVal> arr;
    std::map<std::string, JVal> obj;
};

static bool isJsSafeInt64(int64_t v) {
    return v >= LP_JS_SAFE_INT_MIN && v <= LP_JS_SAFE_INT_MAX;
}

static bool parseCanonicalInt64(const std::string& s, int64_t& out) {
    if (s.empty()) return false;
    if (s[0] == '0') {
        if (s.size() != 1) return false;
        out = 0;
        return true;
    }
    size_t idx = 0;
    bool neg = false;
    if (s[idx] == '-') {
        neg = true;
        idx++;
    }
    if (idx >= s.size() || s[idx] < '1' || s[idx] > '9') return false;
    uint64_t acc = 0;
    const uint64_t maxPos = static_cast<uint64_t>((std::numeric_limits<int64_t>::max)());
    const uint64_t limit = neg ? (maxPos + 1ULL) : maxPos;
    size_t digits = 0;
    while (idx < s.size()) {
        char c = s[idx++];
        if (c < '0' || c > '9') return false;
        digits++;
        if (digits > 19) return false;
        uint64_t d = static_cast<uint64_t>(c - '0');
        if (acc > (limit - d) / 10ULL) return false;
        acc = acc * 10ULL + d;
    }
    if (neg) {
        if (acc == maxPos + 1ULL) out = (std::numeric_limits<int64_t>::min)();
        else out = -static_cast<int64_t>(acc);
    } else {
        out = static_cast<int64_t>(acc);
    }
    return true;
}

static bool isB64DataChar(char c) {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           (c >= '0' && c <= '9') || c == '+' || c == '/';
}

static int b64Val(char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    return (c == '+') ? 62 : 63;
}

static bool validStrictBase64(const std::string& s) {
    if (s.empty()) return true;
    if ((s.size() % 4) != 0) return false;
    size_t pad = 0;
    if (s[s.size() - 1] == '=') pad++;
    if (s.size() >= 2 && s[s.size() - 2] == '=') pad++;
    for (size_t i = 0; i < s.size() - pad; i++) {
        if (!isB64DataChar(s[i])) return false;
    }
    if (pad == 1 && (b64Val(s[s.size() - 2]) & 0x03) != 0) return false;
    if (pad == 2 && (b64Val(s[s.size() - 3]) & 0x0F) != 0) return false;
    return true;
}

static void skipWs(const std::string& s, size_t& i) {
    while (i < s.size() && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++;
}

static bool isValidUtf8(const std::string& s) {
    const unsigned char* p = reinterpret_cast<const unsigned char*>(s.data());
    size_t n = s.size();
    size_t i = 0;
    while (i < n) {
        unsigned char c = p[i];
        if (c < 0x80) {
            i++;
        } else if ((c & 0xE0) == 0xC0) {
            if (i + 1 >= n) return false;
            unsigned char c1 = p[i + 1];
            if ((c1 & 0xC0) != 0x80) return false;
            unsigned cp = ((c & 0x1F) << 6) | (c1 & 0x3F);
            if (cp < 0x80) return false;
            i += 2;
        } else if ((c & 0xF0) == 0xE0) {
            if (i + 2 >= n) return false;
            unsigned char c1 = p[i + 1], c2 = p[i + 2];
            if ((c1 & 0xC0) != 0x80 || (c2 & 0xC0) != 0x80) return false;
            unsigned cp = ((c & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F);
            if (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF)) return false;
            i += 3;
        } else if ((c & 0xF8) == 0xF0) {
            if (i + 3 >= n) return false;
            unsigned char c1 = p[i + 1], c2 = p[i + 2], c3 = p[i + 3];
            if ((c1 & 0xC0) != 0x80 || (c2 & 0xC0) != 0x80 || (c3 & 0xC0) != 0x80) return false;
            unsigned cp = ((c & 0x07) << 18) | ((c1 & 0x3F) << 12) | ((c2 & 0x3F) << 6) | (c3 & 0x3F);
            if (cp < 0x10000 || cp > 0x10FFFF) return false;
            i += 4;
        } else {
            return false;
        }
    }
    return true;
}

static bool parseHex4(const std::string& s, size_t& i, unsigned& out) {
    if (i + 4 > s.size()) return false;
    unsigned v = 0;
    for (size_t k = 0; k < 4; k++) {
        char h = s[i++];
        v <<= 4;
        if (h >= '0' && h <= '9') v |= static_cast<unsigned>(h - '0');
        else if (h >= 'a' && h <= 'f') v |= static_cast<unsigned>(h - 'a' + 10);
        else if (h >= 'A' && h <= 'F') v |= static_cast<unsigned>(h - 'A' + 10);
        else return false;
    }
    out = v;
    return true;
}

static void appendUtf8(std::string& out, unsigned cp) {
    if (cp < 0x80) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

static bool parseJStr(const std::string& s, size_t& i, std::string& out) {
    if (i >= s.size() || s[i] != '"') return false;
    i++;
    out.clear();
    while (i < s.size() && s[i] != '"') {
        unsigned char uc = static_cast<unsigned char>(s[i]);
        if (uc < 0x20) return false;
        if (s[i] == '\\') {
            i++;
            if (i >= s.size()) return false;
            char c = s[i++];
            if (c == '"' || c == '\\' || c == '/') out.push_back(c);
            else if (c == 'n') out.push_back('\n');
            else if (c == 'r') out.push_back('\r');
            else if (c == 't') out.push_back('\t');
            else if (c == 'b') out.push_back('\b');
            else if (c == 'f') out.push_back('\f');
            else if (c == 'u') {
                unsigned code = 0;
                if (!parseHex4(s, i, code)) return false;
                if (code >= 0xD800 && code <= 0xDBFF) {
                    if (i + 2 > s.size() || s[i] != '\\' || s[i + 1] != 'u') return false;
                    i += 2;
                    unsigned low = 0;
                    if (!parseHex4(s, i, low) || low < 0xDC00 || low > 0xDFFF) return false;
                    unsigned cp = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                    appendUtf8(out, cp);
                } else if (code >= 0xDC00 && code <= 0xDFFF) {
                    return false;
                } else {
                    appendUtf8(out, code);
                }
            } else return false;
        } else {
            out.push_back(s[i++]);
        }
    }
    if (i >= s.size() || s[i] != '"') return false;
    i++;
    return isValidUtf8(out);
}

static _locale_t getClassicLocale() {
    static _locale_t loc = _create_locale(LC_ALL, "C");
    return loc;
}

static bool parseDoubleClassic(const std::string& tok, double& out) {
    if (tok.empty()) return false;
    char* end = nullptr;
    errno = 0;
    _locale_t loc = getClassicLocale();
    double d = loc ? _strtod_l(tok.c_str(), &end, loc) : std::strtod(tok.c_str(), &end);
    if (end != tok.c_str() + tok.size() || !std::isfinite(d)) return false;
    out = d;
    return true;
}

static std::string formatDoubleClassic(double d) {
    if (d == 0.0) d = 0.0; /* normalize -0.0 */
    std::ostringstream oss;
    oss.imbue(std::locale::classic());
    oss << std::setprecision(17) << d;
    return oss.str();
}

static bool parseJNum(const std::string& s, size_t& i, JVal& out) {
    size_t start = i;
    size_t q = start;
    if (q < s.size() && s[q] == '-') q++;
    if (q >= s.size()) return false;
    if (s[q] == '0') {
        q++;
        if (q < s.size() && s[q] >= '0' && s[q] <= '9') return false;
    } else if (s[q] >= '1' && s[q] <= '9') {
        while (q < s.size() && s[q] >= '0' && s[q] <= '9') q++;
    } else {
        return false;
    }
    bool hasFracOrExp = false;
    if (q < s.size() && s[q] == '.') {
        hasFracOrExp = true;
        q++;
        if (q >= s.size() || s[q] < '0' || s[q] > '9') return false;
        while (q < s.size() && s[q] >= '0' && s[q] <= '9') q++;
    }
    if (q < s.size() && (s[q] == 'e' || s[q] == 'E')) {
        hasFracOrExp = true;
        q++;
        if (q < s.size() && (s[q] == '+' || s[q] == '-')) q++;
        if (q >= s.size() || s[q] < '0' || s[q] > '9') return false;
        while (q < s.size() && s[q] >= '0' && s[q] <= '9') q++;
    }
    std::string tok = s.substr(start, q - start);
    double d = 0.0;
    bool finite = parseDoubleClassic(tok, d);
    int64_t parsedI64 = 0;
    bool canonI64 = !hasFracOrExp && parseCanonicalInt64(tok, parsedI64);
    out.kind = JVal::Num;
    out.rawNum = tok;
    out.num = d;
    out.numFinite = finite;
    out.i64 = parsedI64;
    out.isCanonicalInt64 = canonI64;
    i = q;
    return true;
}

static bool parseJVal(const std::string& s, size_t& i, JVal& out, int depth = 0) {
    if (depth > 32) return false;
    skipWs(s, i);
    if (i >= s.size()) return false;
    if (s[i] == '"') { out.kind = JVal::Str; return parseJStr(s, i, out.str); }
    if (s[i] == '{') {
        i++; out.kind = JVal::Obj; skipWs(s, i);
        if (i < s.size() && s[i] == '}') { i++; return true; }
        while (i < s.size()) {
            skipWs(s, i);
            std::string k;
            if (!parseJStr(s, i, k)) return false;
            if (out.obj.find(k) != out.obj.end()) return false;
            skipWs(s, i);
            if (i >= s.size() || s[i] != ':') return false;
            i++;
            JVal v;
            if (!parseJVal(s, i, v, depth + 1)) return false;
            out.obj[k] = std::move(v);
            skipWs(s, i);
            if (i < s.size() && s[i] == ',') { i++; continue; }
            if (i < s.size() && s[i] == '}') { i++; return true; }
            return false;
        }
        return false;
    }
    if (s[i] == '[') {
        i++; out.kind = JVal::Arr; skipWs(s, i);
        if (i < s.size() && s[i] == ']') { i++; return true; }
        while (i < s.size()) {
            JVal v;
            if (!parseJVal(s, i, v, depth + 1)) return false;
            out.arr.push_back(std::move(v));
            skipWs(s, i);
            if (i < s.size() && s[i] == ',') { i++; continue; }
            if (i < s.size() && s[i] == ']') { i++; return true; }
            return false;
        }
        return false;
    }
    if (s.compare(i, 4, "true") == 0) { i += 4; out.kind = JVal::Bool; out.b = true; return true; }
    if (s.compare(i, 5, "false") == 0) { i += 5; out.kind = JVal::Bool; out.b = false; return true; }
    if (s.compare(i, 4, "null") == 0) { i += 4; out.kind = JVal::Null; return true; }
    if (s[i] == '-' || (s[i] >= '0' && s[i] <= '9')) {
        return parseJNum(s, i, out);
    }
    return false;
}

static bool jparse(const std::string& raw, JVal& out) {
    size_t i = 0;
    if (!parseJVal(raw, i, out)) return false;
    skipWs(raw, i);
    return i == raw.size();
}

static const JVal* jget(const JVal& obj, const std::string& k) {
    if (obj.kind != JVal::Obj) return nullptr;
    auto it = obj.obj.find(k);
    return it == obj.obj.end() ? nullptr : &it->second;
}

static bool jstr(const JVal& obj, const std::string& k, std::string& out) {
    const JVal* v = jget(obj, k);
    if (!v || v->kind != JVal::Str) return false;
    out = v->str;
    return true;
}

static std::string jquote(const std::string& s) {
    std::string out = "\"";
    for (unsigned char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (c < 32) { char b[8]; std::snprintf(b, sizeof(b), "\\u%04x", c); out += b; }
        else out.push_back(static_cast<char>(c));
    }
    out.push_back('"');
    return out;
}

static std::wstring utf8ToWide(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (n <= 0) return L"";
    std::wstring w(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
    return w;
}

static std::string wideToUtf8(const std::wstring& w) {
    if (w.empty()) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return "";
    std::string s(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}

static std::string b64Encode(const unsigned char* data, size_t len) {
    if (!data || len == 0) return "";
    DWORD outLen = 0;
    if (!CryptBinaryToStringA(data, static_cast<DWORD>(len), CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &outLen)) return "";
    std::string s(outLen, '\0');
    if (!CryptBinaryToStringA(data, static_cast<DWORD>(len), CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, s.data(), &outLen)) return "";
    while (!s.empty() && s.back() == '\0') s.pop_back();
    return s;
}

static bool b64DecodeStrict(const std::string& s, std::vector<unsigned char>& out) {
    out.clear();
    if (!validStrictBase64(s)) return false;
    if (s.empty()) return true;
    DWORD len = 0;
    if (!CryptStringToBinaryA(s.data(), static_cast<DWORD>(s.size()), CRYPT_STRING_BASE64, nullptr, &len, nullptr, nullptr)) return false;
    out.resize(len);
    if (!CryptStringToBinaryA(s.data(), static_cast<DWORD>(s.size()), CRYPT_STRING_BASE64, out.data(), &len, nullptr, nullptr)) { out.clear(); return false; }
    out.resize(len);
    return true;
}

static bool validIdent(const std::string& s) {
    if (s.empty() || s == "." || s.size() > 64 || s.find("..") != std::string::npos) return false;
    for (unsigned char c : s) {
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-')) return false;
    }
    return true;
}

static bool validDbName(const std::string& s) {
    return s == ":memory:" || validIdent(s);
}

/* ---------------- Typed Parameter Validation & Binding ---------------- */
struct LpParam {
    enum Kind { Null, Int64, Real, Text, Blob } kind = Null;
    int64_t i64 = 0;
    double d = 0.0;
    std::string text;
    std::vector<unsigned char> blob;
};

static bool decodeParamsChecked(const JVal* params, int wireVersion, std::vector<LpParam>& out, std::string& errOut) {
    out.clear();
    if (!params) return true;
    if (params->kind != JVal::Arr) {
        errOut = "params must be a JSON array";
        return false;
    }
    if (params->arr.size() > LP_MAX_PARAMS) {
        errOut = "params exceeds maximum count (256)";
        return false;
    }
    out.reserve(params->arr.size());
    for (size_t i = 0; i < params->arr.size(); i++) {
        const JVal& p = params->arr[i];
        if (p.kind != JVal::Obj) {
            errOut = "param " + std::to_string(i) + " must be an object";
            return false;
        }
        std::string t;
        if (!jstr(p, "t", t)) {
            errOut = "param " + std::to_string(i) + " missing string tag 't'";
            return false;
        }
        LpParam item;
        if (t == "null") {
            const JVal* vv = jget(p, "v");
            if (vv && vv->kind != JVal::Null) {
                errOut = "param " + std::to_string(i) + " null tag must not carry non-null value";
                return false;
            }
            item.kind = LpParam::Null;
        } else if (t == "int") {
            if (wireVersion != 1) {
                errOut = "param " + std::to_string(i) + " uses legacy 'int' tag on v2 wire; use 'int64'";
                return false;
            }
            const JVal* vv = jget(p, "v");
            if (!vv || vv->kind != JVal::Num || !vv->isCanonicalInt64) {
                errOut = "param " + std::to_string(i) + " 'int' requires canonical signed 64-bit JSON integer token";
                return false;
            }
            /* Native Windows preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
            item.kind = LpParam::Int64;
            item.i64 = vv->i64;
        } else if (t == "int64") {
            if (wireVersion != 2) {
                errOut = "param " + std::to_string(i) + " uses 'int64' tag on v1 wire; negotiate v2 wire";
                return false;
            }
            std::string s;
            if (!jstr(p, "v", s) || s.find('\0') != std::string::npos) {
                errOut = "param " + std::to_string(i) + " 'int64' requires canonical decimal string 'v'";
                return false;
            }
            int64_t val = 0;
            if (!parseCanonicalInt64(s, val)) {
                errOut = "param " + std::to_string(i) + " 'int64' invalid or out-of-range signed 64-bit canonical decimal";
                return false;
            }
            item.kind = LpParam::Int64;
            item.i64 = val;
        } else if (t == "real") {
            const JVal* vv = jget(p, "v");
            if (!vv || vv->kind != JVal::Num || !vv->numFinite) {
                errOut = "param " + std::to_string(i) + " 'real' requires finite JSON number";
                return false;
            }
            item.kind = LpParam::Real;
            item.d = vv->num;
        } else if (t == "text") {
            std::string s;
            if (!jstr(p, "v", s)) {
                errOut = "param " + std::to_string(i) + " 'text' requires string 'v'";
                return false;
            }
            item.kind = LpParam::Text;
            item.text = std::move(s);
        } else if (t == "blob") {
            std::string b64;
            if (!jstr(p, "v", b64) || b64.find('\0') != std::string::npos || !b64DecodeStrict(b64, item.blob)) {
                errOut = "param " + std::to_string(i) + " 'blob' requires valid base64 string 'v'";
                return false;
            }
            item.kind = LpParam::Blob;
        } else {
            errOut = "param " + std::to_string(i) + " unknown SQL value tag '" + t + "'";
            return false;
        }
        out.push_back(std::move(item));
    }
    return true;
}

static bool bindValidatedParams(sqlite3_stmt* stmt, const std::vector<LpParam>& params, std::string& errOut) {
    int expected = g_sql.bind_parameter_count(stmt);
    if (expected != static_cast<int>(params.size())) {
        errOut = "SQLite parameter count mismatch: statement expects " + std::to_string(expected) +
            ", got " + std::to_string(params.size());
        return false;
    }
    for (size_t i = 0; i < params.size(); i++) {
        int idx = static_cast<int>(i + 1);
        int rc = LP_SQLITE_OK;
        switch (params[i].kind) {
            case LpParam::Null:
                rc = g_sql.bind_null(stmt, idx);
                break;
            case LpParam::Int64:
                rc = g_sql.bind_int64(stmt, idx, params[i].i64);
                break;
            case LpParam::Real:
                rc = g_sql.bind_double(stmt, idx, params[i].d);
                break;
            case LpParam::Text:
                rc = g_sql.bind_text(stmt, idx, params[i].text.data(), static_cast<int>(params[i].text.size()), LP_SQLITE_TRANSIENT);
                break;
            case LpParam::Blob:
                rc = g_sql.bind_blob(stmt, idx,
                    params[i].blob.empty() ? "" : reinterpret_cast<const void*>(params[i].blob.data()),
                    static_cast<int>(params[i].blob.size()), LP_SQLITE_TRANSIENT);
                break;
        }
        if (rc != LP_SQLITE_OK) {
            errOut = "sqlite3_bind failed at index " + std::to_string(idx);
            return false;
        }
    }
    return true;
}

static bool validateSqlText(const std::string& sql, std::string& errOut) {
    if (sql.empty()) { errOut = "sql must be a non-empty string"; return false; }
    if (sql.find('\0') != std::string::npos) { errOut = "sql must not contain NUL bytes"; return false; }
    if (sql.size() > LP_MAX_SQL_BYTES) { errOut = "sql exceeds maximum byte size"; return false; }
    return true;
}

static bool tailIsEmpty(const char* tail) {
    if (!tail) return true;
    while (*tail) {
        if (*tail != ' ' && *tail != '\t' && *tail != '\r' && *tail != '\n' && *tail != ';') {
            return false;
        }
        tail++;
    }
    return true;
}

static bool sqlContainsQueryOnlyPragma(const std::string& sql) {
    std::string lower = sql;
    std::transform(lower.begin(), lower.end(), lower.begin(),
        [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return lower.find("query_only") != std::string::npos;
}

static bool prepareSingleStmt(sqlite3* db, const std::string& sql, sqlite3_stmt** outStmt, std::string& errOut) {
    const char* tail = nullptr;
    sqlite3_stmt* stmt = nullptr;
    if (g_sql.prepare_v2(db, sql.c_str(), -1, &stmt, &tail) != LP_SQLITE_OK) {
        errOut = g_sql.errmsg(db);
        return false;
    }
    if (!stmt) {
        errOut = "empty SQL statement";
        return false;
    }
    if (!tailIsEmpty(tail)) {
        g_sql.finalize(stmt);
        errOut = "multi-statement SQL is not permitted in single-statement query/exec";
        return false;
    }
    *outStmt = stmt;
    return true;
}

static bool formatExecResultJson(int wireVersion, int64_t changes, int64_t rowId, std::string& out, std::string& errOut) {
    if (changes < 0) {
        errOut = "SQLite reported negative changes count";
        return false;
    }
    if (wireVersion == 1) {
        /* Native Windows preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
        out = "{\"changes\":" + std::to_string(changes) + ",\"lastInsertRowId\":" + std::to_string(rowId) + "}";
    } else {
        out = "{\"changes\":\"" + std::to_string(changes) + "\",\"lastInsertRowId\":\"" + std::to_string(rowId) + "\"}";
    }
    return true;
}

static bool execValidated(sqlite3* db, const std::string& sql, const std::vector<LpParam>& params,
                          int64_t& changes, int64_t& rowId, std::string& errOut) {
    sqlite3_stmt* stmt = nullptr;
    if (!prepareSingleStmt(db, sql, &stmt, errOut)) {
        return false;
    }
    if (!bindValidatedParams(stmt, params, errOut)) {
        g_sql.finalize(stmt);
        return false;
    }
    int rc = g_sql.step(stmt);
    while (rc == LP_SQLITE_ROW) {
        rc = g_sql.step(stmt);
    }
    g_sql.finalize(stmt);
    if (rc != LP_SQLITE_DONE) {
        errOut = g_sql.errmsg(db);
        return false;
    }
    changes = g_sql.changes64 ? g_sql.changes64(db) : static_cast<int64_t>(g_sql.changes(db));
    rowId = g_sql.last_insert_rowid(db);
    return true;
}

static std::string sqliteDbPath(const std::string& dbName) {
    if (dbName == ":memory:") return ":memory:";
    wchar_t* appData = nullptr;
    std::wstring dir = L".";
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &appData)) && appData) {
        dir = std::wstring(appData) + L"\\Lakeport";
        CreateDirectoryW(dir.c_str(), nullptr);
        dir += L"\\sqlite-v1";
        CreateDirectoryW(dir.c_str(), nullptr);
        CoTaskMemFree(appData);
    }
    return wideToUtf8(dir + L"\\" + utf8ToWide(dbName));
}

static int parseWireVersionSuffix(const std::string& method, const std::string& prefix) {
    if (method.size() < prefix.size() + 2 || method.compare(0, prefix.size(), prefix) != 0) return 0;
    std::string suf = method.substr(prefix.size());
    if (suf == "v1") return 1;
    if (suf == "v2") return 2;
    return 0;
}

static DWORD WINAPI sqliteWorkerProc(LPVOID) {
    for (;;) {
        SqlTask task;
        AcquireSRWLockExclusive(&g_qLock);
        while (g_queue.empty()) SleepConditionVariableSRW(&g_qCv, &g_qLock, INFINITE, 0);
        task = std::move(g_queue.front());
        g_queue.pop_front();
        ReleaseSRWLockExclusive(&g_qLock);

        JVal root;
        if (!jparse(task.payload, root) || root.kind != JVal::Obj) {
            lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid sqlite JSON", 19);
            continue;
        }
        int openWv = parseWireVersionSuffix(task.method, "sqlite.open.");
        int closeWv = parseWireVersionSuffix(task.method, "sqlite.close.");
        int queryWv = parseWireVersionSuffix(task.method, "sqlite.query.");
        int execWv = parseWireVersionSuffix(task.method, "sqlite.exec.");
        int txWv = parseWireVersionSuffix(task.method, "sqlite.transaction.");
        int migWv = parseWireVersionSuffix(task.method, "sqlite.migrate.");

        if (openWv > 0) {
            std::string dbName;
            const JVal* roV = jget(root, "readOnly");
            const JVal* walV = jget(root, "walMode");
            const JVal* busyV = jget(root, "busyTimeoutMs");
            bool argsOk = jstr(root, "dbName", dbName) && validDbName(dbName);
            if (roV && roV->kind != JVal::Bool) argsOk = false;
            if (walV && walV->kind != JVal::Bool) argsOk = false;
            int busy = 5000;
            if (busyV) {
                if (busyV->kind != JVal::Num || !busyV->isCanonicalInt64 ||
                    busyV->i64 < 0 || busyV->i64 > LP_MAX_BUSY_TIMEOUT_MS) {
                    argsOk = false;
                } else {
                    busy = static_cast<int>(busyV->i64);
                }
            }
            if (!argsOk) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid sqlite.open arguments", 29);
                continue;
            }
            bool ro = roV && roV->b;
            bool wal = !walV || walV->b;
            std::string path = sqliteDbPath(dbName);
            int flags = (ro ? LP_SQLITE_OPEN_READONLY : (LP_SQLITE_OPEN_READWRITE | LP_SQLITE_OPEN_CREATE)) | LP_SQLITE_OPEN_FULLMUTEX;
            sqlite3* db = nullptr;
            int rc = g_sql.open_v2(path.c_str(), &db, flags, nullptr);
            if (rc != LP_SQLITE_OK || !db) {
                std::string m = db ? g_sql.errmsg(db) : "sqlite open failed";
                if (db) g_sql.close_v2(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
                continue;
            }
            g_sql.busy_timeout(db, busy);
            g_sql.exec(db, "PRAGMA foreign_keys = ON;", nullptr, nullptr, nullptr);
            if (ro) {
                g_sql.exec(db, "PRAGMA query_only = ON;", nullptr, nullptr, nullptr);
            } else if (wal && dbName != ":memory:") {
                g_sql.exec(db, "PRAGMA journal_mode = WAL;", nullptr, nullptr, nullptr);
            }
            std::string hid = "win-db-" + std::to_string(++g_dbSeq);
            g_dbs[hid] = DbEntry{db, ro};
            std::string res = "{\"handleId\":" + jquote(hid) + "}";
            lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            continue;
        }
        std::string hid;
        bool hasHid = jstr(root, "handleId", hid) && !hid.empty();
        if (closeWv > 0) {
            if (!hasHid) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid handleId", 16);
                continue;
            }
            auto it = g_dbs.find(hid);
            if (it != g_dbs.end()) { g_sql.close_v2(it->second.db); g_dbs.erase(it); }
            lakeport_plugin_resolve(task.call, "1", 1);
            continue;
        }
        auto it = hasHid ? g_dbs.find(hid) : g_dbs.end();
        if (it == g_dbs.end()) {
            lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown handleId", 16);
            continue;
        }
        sqlite3* db = it->second.db;
        bool isRo = it->second.readOnly;
        if (queryWv > 0) {
            std::string sql, verr;
            std::vector<LpParam> params;
            if (!jstr(root, "sql", sql) || !validateSqlText(sql, verr) ||
                !decodeParamsChecked(jget(root, "params"), queryWv, params, verr)) {
                if (verr.empty()) verr = "missing sql";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr.c_str(), verr.size());
                continue;
            }
            if (isRo && sqlContainsQueryOnlyPragma(sql)) {
                const char* m = "readOnly handle rejected query_only PRAGMA";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            sqlite3_stmt* stmt = nullptr;
            std::string perr;
            if (!prepareSingleStmt(db, sql, &stmt, perr)) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, perr.c_str(), perr.size());
                continue;
            }
            if (isRo && g_sql.stmt_readonly(stmt) == 0) {
                g_sql.finalize(stmt);
                const char* m = "readOnly handle rejected non-readonly SQL statement";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            std::string berr;
            if (!bindValidatedParams(stmt, params, berr)) {
                g_sql.finalize(stmt);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, berr.c_str(), berr.size());
                continue;
            }
            int ncols = g_sql.column_count(stmt);
            std::ostringstream oss;
            oss.imbue(std::locale::classic());
            oss << "{\"columns\":[";
            for (int i = 0; i < ncols; i++) {
                if (i > 0) oss << ",";
                const char* cn = g_sql.column_name(stmt, i);
                oss << jquote(cn ? cn : "");
            }
            oss << "],\"rows\":[";
            bool firstRow = true;
            bool encodeOk = true;
            std::string encodeErr;
            int step = LP_SQLITE_DONE;
            while ((step = g_sql.step(stmt)) == LP_SQLITE_ROW) {
                if (!firstRow) oss << ",";
                firstRow = false;
                oss << "[";
                for (int i = 0; i < ncols; i++) {
                    if (i > 0) oss << ",";
                    int ct = g_sql.column_type(stmt, i);
                    if (ct == LP_SQLITE_INTEGER) {
                        int64_t iv = g_sql.column_int64(stmt, i);
                        if (queryWv == 1) {
                            /* Native Windows preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64"). */
                            oss << "{\"t\":\"int\",\"v\":" << iv << "}";
                        } else {
                            oss << "{\"t\":\"int64\",\"v\":\"" << iv << "\"}";
                        }
                    } else if (ct == LP_SQLITE_FLOAT) {
                        double dv = g_sql.column_double(stmt, i);
                        if (!std::isfinite(dv)) {
                            encodeOk = false;
                            encodeErr = "SQLite returned non-finite REAL value unrepresentable in JSON";
                            break;
                        }
                        oss << "{\"t\":\"real\",\"v\":" << formatDoubleClassic(dv) << "}";
                    } else if (ct == LP_SQLITE_TEXT) {
                        const unsigned char* txt = g_sql.column_text(stmt, i);
                        int tlen = g_sql.column_bytes(stmt, i);
                        std::string ts = (txt && tlen > 0) ? std::string(reinterpret_cast<const char*>(txt), static_cast<size_t>(tlen)) : std::string();
                        oss << "{\"t\":\"text\",\"v\":" << jquote(ts) << "}";
                    } else if (ct == LP_SQLITE_BLOB) {
                        int blen = g_sql.column_bytes(stmt, i);
                        const void* bptr = g_sql.column_blob(stmt, i);
                        std::string b64 = (blen > 0 && bptr) ? b64Encode(static_cast<const unsigned char*>(bptr), static_cast<size_t>(blen)) : std::string();
                        oss << "{\"t\":\"blob\",\"v\":" << jquote(b64) << "}";
                    } else {
                        oss << "{\"t\":\"null\"}";
                    }
                }
                if (!encodeOk) break;
                oss << "]";
            }
            oss << "]}";
            g_sql.finalize(stmt);
            if (!encodeOk) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, encodeErr.c_str(), encodeErr.size());
            } else if (step != LP_SQLITE_DONE) {
                std::string m = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
            } else {
                std::string res = oss.str();
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            }
        } else if (execWv > 0) {
            std::string sql, verr;
            std::vector<LpParam> params;
            if (!jstr(root, "sql", sql) || !validateSqlText(sql, verr) ||
                !decodeParamsChecked(jget(root, "params"), execWv, params, verr)) {
                if (verr.empty()) verr = "missing sql";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr.c_str(), verr.size());
                continue;
            }
            if (isRo) {
                const char* m = "attempt to execute write on readOnly sqlite handle";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            int64_t changes = 0; int64_t rowId = 0; std::string err;
            if (!execValidated(db, sql, params, changes, rowId, err)) {
                if (err.empty()) err = "exec failed";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            } else {
                std::string res, ferr;
                if (!formatExecResultJson(execWv, changes, rowId, res, ferr)) {
                    std::string honest = "EFFECT_OUTCOME_UNKNOWN_OR_COMMITTED: statement executed, but result formatting failed (" + ferr + ")";
                    lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, honest.c_str(), honest.size());
                } else {
                    lakeport_plugin_resolve(task.call, res.c_str(), res.size());
                }
            }
        } else if (txWv > 0) {
            const JVal* stmts = jget(root, "statements");
            if (!stmts || stmts->kind != JVal::Arr || stmts->arr.size() > LP_MAX_TX_STATEMENTS) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid statements array", 24);
                continue;
            }
            if (isRo) {
                const char* m = "attempt to execute transaction on readOnly sqlite handle";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            /* Pre-validate EVERY statement and parameter BEFORE BEGIN IMMEDIATE */
            std::vector<std::string> sqls(stmts->arr.size());
            std::vector<std::vector<LpParam>> paramLists(stmts->arr.size());
            bool validAll = true;
            std::string verr;
            for (size_t i = 0; i < stmts->arr.size(); i++) {
                const JVal& st = stmts->arr[i];
                if (st.kind != JVal::Obj || !jstr(st, "sql", sqls[i]) ||
                    !validateSqlText(sqls[i], verr) ||
                    !decodeParamsChecked(jget(st, "params"), txWv, paramLists[i], verr)) {
                    if (verr.empty()) verr = "invalid transaction statement";
                    validAll = false;
                    break;
                }
            }
            if (!validAll) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, verr.c_str(), verr.size());
                continue;
            }
            if (g_sql.exec(db, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                std::string m = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
                continue;
            }
            std::ostringstream oss;
            oss.imbue(std::locale::classic());
            oss << "{\"results\":[";
            bool ok = true; std::string err;
            for (size_t i = 0; i < stmts->arr.size(); i++) {
                int64_t ch = 0; int64_t rid = 0;
                if (!execValidated(db, sqls[i], paramLists[i], ch, rid, err)) {
                    ok = false; break;
                }
                std::string itemJson;
                if (!formatExecResultJson(txWv, ch, rid, itemJson, err)) {
                    ok = false; break;
                }
                if (i > 0) oss << ",";
                oss << itemJson;
            }
            if (ok) {
                oss << "]}";
                std::string res = oss.str();
                if (g_sql.exec(db, "COMMIT;", nullptr, nullptr, nullptr) == LP_SQLITE_OK) {
                    lakeport_plugin_resolve(task.call, res.c_str(), res.size());
                } else {
                    std::string commitErr = g_sql.errmsg(db);
                    int rbRc = g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr);
                    std::string msg = "EFFECT_OUTCOME_UNKNOWN: COMMIT failed: " + commitErr +
                        (rbRc == LP_SQLITE_OK ? " (rollback succeeded)" : " (rollback failed)");
                    lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg.c_str(), msg.size());
                }
            } else {
                if (err.empty()) err = g_sql.errmsg(db);
                int rbRc = g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr);
                if (rbRc != LP_SQLITE_OK) {
                    err = "EFFECT_OUTCOME_UNKNOWN: " + err + " (ROLLBACK failed: " + std::string(g_sql.errmsg(db)) + ")";
                }
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            }
        } else if (migWv > 0) {
            const JVal* migs = jget(root, "migrations");
            if (!migs || migs->kind != JVal::Arr || migs->arr.size() > LP_MAX_MIGRATIONS) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid migrations array", 24);
                continue;
            }
            if (isRo) {
                const char* m = "attempt to run migrations on readOnly sqlite handle";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            /* Pre-validate migration plan before executing anything */
            bool planOk = true;
            std::string planErr;
            int64_t lastVer = 0;
            for (const auto& m : migs->arr) {
                if (m.kind != JVal::Obj) { planOk = false; planErr = "migration must be object"; break; }
                const JVal* vv = jget(m, "version");
                const JVal* sts = jget(m, "statements");
                const JVal* nv = jget(m, "name");
                if (!vv || vv->kind != JVal::Num || !vv->isCanonicalInt64 ||
                    vv->i64 <= 0 || vv->i64 > LP_MAX_MIGRATION_VERSION || vv->i64 <= lastVer) {
                    planOk = false;
                    planErr = "migration versions must be strictly ascending integers in 1..2147483647";
                    break;
                }
                if (nv) {
                    if (nv->kind != JVal::Str) {
                        planOk = false; planErr = "migration name must be a string"; break;
                    }
                    if (migWv >= 2 && nv->str.empty()) {
                        planOk = false; planErr = "migration name must be non-empty on v2"; break;
                    }
                } else if (migWv >= 2) {
                    planOk = false; planErr = "migration name is required on v2"; break;
                }
                lastVer = vv->i64;
                if (!sts || sts->kind != JVal::Arr || sts->arr.empty()) {
                    planOk = false;
                    planErr = "migration statements must be a non-empty array";
                    break;
                }
                for (const auto& sv : sts->arr) {
                    if (sv.kind != JVal::Str || !validateSqlText(sv.str, planErr)) {
                        planOk = false;
                        if (planErr.empty()) planErr = "migration statement must be non-empty string";
                        break;
                    }
                }
                if (!planOk) break;
            }
            if (!planOk) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, planErr.c_str(), planErr.size());
                continue;
            }
            int prev = 0;
            sqlite3_stmt* vs = nullptr;
            if (g_sql.prepare_v2(db, "PRAGMA user_version;", -1, &vs, nullptr) != LP_SQLITE_OK || !vs) {
                std::string m = "failed to read PRAGMA user_version: " + std::string(g_sql.errmsg(db));
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
                continue;
            }
            int vrc = g_sql.step(vs);
            if (vrc == LP_SQLITE_ROW) prev = static_cast<int>(g_sql.column_int64(vs, 0));
            g_sql.finalize(vs);
            if (vrc != LP_SQLITE_ROW) {
                const char* m = "PRAGMA user_version did not return a row";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m, std::strlen(m));
                continue;
            }
            int cur = prev;
            std::vector<int> applied;
            bool ok = true; std::string err;
            for (const auto& m : migs->arr) {
                const JVal* vv = jget(m, "version");
                const JVal* sts = jget(m, "statements");
                int v = static_cast<int>(vv->i64);
                if (v <= cur) continue;
                if (g_sql.exec(db, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                    ok = false; err = g_sql.errmsg(db); break;
                }
                for (const auto& sv : sts->arr) {
                    if (g_sql.exec(db, sv.str.c_str(), nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                        ok = false; err = g_sql.errmsg(db); break;
                    }
                }
                if (ok) {
                    std::string pv = "PRAGMA user_version = " + std::to_string(v) + ";";
                    if (g_sql.exec(db, pv.c_str(), nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                        ok = false; err = g_sql.errmsg(db);
                    } else if (g_sql.exec(db, "COMMIT;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                        std::string commitErr = g_sql.errmsg(db);
                        int rbRc = g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr);
                        ok = false;
                        err = "EFFECT_OUTCOME_UNKNOWN: migration COMMIT failed: " + commitErr +
                            (rbRc == LP_SQLITE_OK ? " (rollback succeeded)" : " (rollback failed)");
                        break;
                    }
                }
                if (!ok) {
                    int rbRc = g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr);
                    if (rbRc != LP_SQLITE_OK) {
                        err = "EFFECT_OUTCOME_UNKNOWN: " + err + " (ROLLBACK failed: " + std::string(g_sql.errmsg(db)) + ")";
                    }
                    break;
                }
                cur = v;
                applied.push_back(v);
            }
            if (ok) {
                std::ostringstream oss;
                oss.imbue(std::locale::classic());
                oss << "{\"previousVersion\":" << prev << ",\"currentVersion\":" << cur << ",\"appliedVersions\":[";
                for (size_t i = 0; i < applied.size(); i++) { if (i > 0) oss << ","; oss << applied[i]; }
                oss << "]}";
                std::string res = oss.str();
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            } else {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            }
        } else {
            lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown sqlite method", 21);
        }
    }
    return 0;
}

static BOOL CALLBACK initOnce(PINIT_ONCE, PVOID, PVOID*) {
    g_sql.lib = LoadLibraryW(L"winsqlite3.dll");
    if (g_sql.lib) g_sql.dllName = "winsqlite3.dll";
    else {
        g_sql.lib = LoadLibraryW(L"sqlite3.dll");
        if (g_sql.lib) g_sql.dllName = "sqlite3.dll";
    }
    if (g_sql.lib) {
        bool ok = true;
#define WLOAD(f, sym) do { auto p = GetProcAddress(g_sql.lib, sym); if (!p) ok = false; else g_sql.f = reinterpret_cast<decltype(g_sql.f)>(p); } while(0)
        WLOAD(libversion, "sqlite3_libversion");
        WLOAD(open_v2, "sqlite3_open_v2");
        WLOAD(close_v2, "sqlite3_close_v2");
        WLOAD(busy_timeout, "sqlite3_busy_timeout");
        WLOAD(exec, "sqlite3_exec");
        WLOAD(errmsg, "sqlite3_errmsg");
        WLOAD(prepare_v2, "sqlite3_prepare_v2");
        WLOAD(stmt_readonly, "sqlite3_stmt_readonly");
        WLOAD(bind_parameter_count, "sqlite3_bind_parameter_count");
        WLOAD(step, "sqlite3_step");
        WLOAD(finalize, "sqlite3_finalize");
        WLOAD(bind_null, "sqlite3_bind_null");
        WLOAD(bind_int64, "sqlite3_bind_int64");
        WLOAD(bind_double, "sqlite3_bind_double");
        WLOAD(bind_text, "sqlite3_bind_text");
        WLOAD(bind_blob, "sqlite3_bind_blob");
        WLOAD(column_count, "sqlite3_column_count");
        WLOAD(column_name, "sqlite3_column_name");
        WLOAD(column_type, "sqlite3_column_type");
        WLOAD(column_int64, "sqlite3_column_int64");
        WLOAD(column_double, "sqlite3_column_double");
        WLOAD(column_text, "sqlite3_column_text");
        WLOAD(column_blob, "sqlite3_column_blob");
        WLOAD(column_bytes, "sqlite3_column_bytes");
        WLOAD(changes, "sqlite3_changes");
        WLOAD(last_insert_rowid, "sqlite3_last_insert_rowid");
#undef WLOAD
        if (auto p64 = GetProcAddress(g_sql.lib, "sqlite3_changes64")) {
            g_sql.changes64 = reinterpret_cast<decltype(g_sql.changes64)>(p64);
        }
        g_sql.available = ok;
    }
    if (g_sql.available) {
        HANDLE h = CreateThread(nullptr, 0, sqliteWorkerProc, nullptr, 0, nullptr);
        if (h) {
            g_sql.workerStarted = true;
            CloseHandle(h);
        } else {
            g_sql.available = false;
            g_sql.workerStarted = false;
        }
    }
    return TRUE;
}

static std::wstring credTarget(const std::string& ns, const std::string& key) {
    return utf8ToWide("LakeportStorage:" + ns + ":" + key);
}

static void invoke(LakeportPluginCall call, const char* name, const char* payload, size_t payloadLen, void*) {
    InitOnceExecuteOnce(&g_once, initOnce, nullptr, nullptr);
    std::string method = name ? name : "";
    if (payload && payloadLen > 0 && std::memchr(payload, '\0', payloadLen) != nullptr) {
        const char* m = "NUL_IN_PAYLOAD: payload contains embedded NUL byte";
        lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, m, std::strlen(m));
        return;
    }
    std::string body(payload ? payload : "", payloadLen);

    if (method == "secure.capabilities.v1") {
        std::string res = "{\"available\":true,\"securityLevel\":\"osCredentialStore\",\"hardwareBacked\":false,"
            "\"persistent\":true,\"backend\":\"WindowsDPAPI+CredentialManager\","
            "\"note\":\"DPAPI CryptProtectData stored in Windows Credential Manager\"}";
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return;
    }
    if (method == "secure.set.v1" || method == "secure.get.v1" || method == "secure.delete.v1" ||
        method == "secure.keys.v1" || method == "secure.clear.v1") {
        JVal root;
        std::string ns, key;
        if (!jparse(body, root) || !jstr(root, "namespace", ns) || !validIdent(ns)) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid namespace", 17);
            return;
        }
        if (method == "secure.set.v1") {
            std::string val;
            if (!jstr(root, "key", key) || key.empty() || !jstr(root, "value", val)) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key/value", 17);
                return;
            }
            DATA_BLOB inBlob{ static_cast<DWORD>(val.size()), reinterpret_cast<BYTE*>(val.data()) };
            DATA_BLOB outBlob{};
            if (!CryptProtectData(&inBlob, L"LakeportStorage", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &outBlob)) {
                DWORD gle = GetLastError();
                std::string msg = "CryptProtectData failed (err=" + std::to_string(gle) + ")";
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg.c_str(), msg.size());
                return;
            }
            std::wstring target = credTarget(ns, key);
            CREDENTIALW cred{};
            cred.Type = CRED_TYPE_GENERIC;
            cred.TargetName = target.data();
            cred.CredentialBlobSize = outBlob.cbData;
            cred.CredentialBlob = outBlob.pbData;
            cred.Persist = CRED_PERSIST_LOCAL_MACHINE;
            cred.UserName = const_cast<LPWSTR>(L"lakeport");
            BOOL ok = CredWriteW(&cred, 0);
            DWORD gle = ok ? 0 : GetLastError();
            LocalFree(outBlob.pbData);
            if (!ok) {
                std::string msg = "CredWriteW failed (err=" + std::to_string(gle) + ")";
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, msg.c_str(), msg.size());
            } else {
                lakeport_plugin_resolve(call, "1", 1);
            }
            return;
        }
        if (method == "secure.get.v1") {
            if (!jstr(root, "key", key) || key.empty()) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key", 11);
                return;
            }
            std::wstring target = credTarget(ns, key);
            PCREDENTIALW cred = nullptr;
            if (!CredReadW(target.c_str(), CRED_TYPE_GENERIC, 0, &cred)) {
                std::string nf = "{\"found\":false,\"value\":null,\"securityLevel\":\"osCredentialStore\"}";
                lakeport_plugin_resolve(call, nf.c_str(), nf.size());
                return;
            }
            DATA_BLOB inBlob{ cred->CredentialBlobSize, cred->CredentialBlob };
            DATA_BLOB outBlob{};
            BOOL ok = CryptUnprotectData(&inBlob, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &outBlob);
            CredFree(cred);
            if (!ok) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "CryptUnprotectData failed", 25);
                return;
            }
            std::string plain(reinterpret_cast<const char*>(outBlob.pbData), outBlob.cbData);
            LocalFree(outBlob.pbData);
            std::string res = "{\"found\":true,\"value\":" + jquote(plain) + ",\"securityLevel\":\"osCredentialStore\"}";
            lakeport_plugin_resolve(call, res.c_str(), res.size());
            return;
        }
        if (method == "secure.delete.v1") {
            if (!jstr(root, "key", key) || key.empty()) {
                lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid key", 11);
                return;
            }
            std::wstring target = credTarget(ns, key);
            BOOL ok = CredDeleteW(target.c_str(), CRED_TYPE_GENERIC, 0);
            lakeport_plugin_resolve(call, ok ? "1" : "0", 1);
            return;
        }
        if (method == "secure.keys.v1" || method == "secure.clear.v1") {
            std::wstring filter = utf8ToWide("LakeportStorage:" + ns + ":*");
            std::string prefix = "LakeportStorage:" + ns + ":";
            DWORD count = 0;
            PCREDENTIALW* creds = nullptr;
            std::vector<std::string> keys;
            if (CredEnumerateW(filter.c_str(), 0, &count, &creds)) {
                for (DWORD i = 0; i < count; i++) {
                    if (method == "secure.clear.v1") {
                        CredDeleteW(creds[i]->TargetName, CRED_TYPE_GENERIC, 0);
                    } else {
                        std::string full = wideToUtf8(creds[i]->TargetName);
                        if (full.rfind(prefix, 0) == 0) keys.push_back(full.substr(prefix.size()));
                    }
                }
                CredFree(creds);
            }
            if (method == "secure.clear.v1") {
                lakeport_plugin_resolve(call, "1", 1);
            } else {
                std::ostringstream oss; oss << "{\"keys\":[";
                for (size_t i = 0; i < keys.size(); i++) { if (i > 0) oss << ","; oss << jquote(keys[i]); }
                oss << "]}";
                std::string res = oss.str();
                lakeport_plugin_resolve(call, res.c_str(), res.size());
            }
            return;
        }
    }

    if (method == "sqlite.capabilities.v1" || method == "sqlite.capabilities.v2") {
        bool ready = g_sql.available && g_sql.workerStarted;
        std::string ver = ready ? g_sql.libversion() : "";
        std::ostringstream oss;
        oss.imbue(std::locale::classic());
        oss << "{\"available\":" << (ready ? "true" : "false")
            << ",\"backend\":" << jquote(ready ? ("Windows:" + g_sql.dllName) : "unavailable")
            << ",\"sqliteVersion\":" << jquote(ver)
            << ",\"walSupported\":" << (ready ? "true" : "false")
            << ",\"persistent\":" << (ready ? "true" : "false")
            << ",\"asyncWorker\":" << (ready ? "true" : "false")
            << ",\"exactInt64\":" << (ready ? "true" : "false")
            << ",\"v1IntegerDomain\":" << jquote(ready ? "int64" : "safe53")
            << ",\"supportedWireVersions\":" << (ready ? "[1,2]" : "[]")
            << ",\"capabilityProvenance\":" << jquote(ready ? "native_dll_verified" : "native_dll_unavailable")
            << ",\"unavailabilityReason\":" << jquote(ready ? "" : "winsqlite3_unavailable")
            << ",\"note\":"
            << jquote(ready
                ? "Dynamic winsqlite3/sqlite3 on dedicated Win32 worker thread (v1 native int64 + v2 exact int64)"
                : "winsqlite3.dll / sqlite3.dll unavailable or worker thread failed to start")
            << "}";
        std::string res = oss.str();
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return;
    }

    if (method.rfind("sqlite.", 0) == 0) {
        if (!g_sql.available || !g_sql.workerStarted) {
            lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "winsqlite3.dll unavailable", 26);
            return;
        }
        AcquireSRWLockExclusive(&g_qLock);
        g_queue.push_back(SqlTask{call, method, body});
        ReleaseSRWLockExclusive(&g_qLock);
        WakeConditionVariable(&g_qCv);
        return;
    }

    lakeport_plugin_reject(call, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown storage method", 22);
}

} // namespace lakeport_storage_win

extern "C" void lakeport_storage_windows_register(void) {
    lakeport_register_plugin("dev.lakeport.storage", lakeport_storage_win::invoke, nullptr, nullptr, nullptr);
}
