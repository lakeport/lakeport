/*
 * Lakeport Storage Plugin — Windows Adapter (`dev.lakeport.storage`)
 *
 * 1. Secure KV: Windows DPAPI (`CryptProtectData`/`CryptUnprotectData`) + Windows Credential
 *    Manager (`CredWriteW`/`CredReadW`/`CredDeleteW`/`CredEnumerateW`), advertising
 *    `securityLevel: "osCredentialStore"`.
 * 2. Embedded SQLite: Dynamic loader for Windows inbox `winsqlite3.dll` (with fallback to
 *    `sqlite3.dll`) executed on a dedicated Win32 worker thread with parameterized queries,
 *    WAL mode, atomic transactions, and `PRAGMA user_version` migrations.
 */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <wincrypt.h>
#include <wincred.h>
#include <shlobj.h>
#include "lakeport_plugin_win.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

namespace lakeport_storage_win {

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
    int64_t (__cdecl *last_insert_rowid)(sqlite3*) = nullptr;
    bool available = false;
    std::string dllName;
};

static SqliteApi g_sql;
static INIT_ONCE g_once = INIT_ONCE_STATIC_INIT;
static SRWLOCK g_qLock = SRWLOCK_INIT;
static CONDITION_VARIABLE g_qCv = CONDITION_VARIABLE_INIT;
struct SqlTask { LakeportPluginCall call; std::string method; std::string payload; };
static std::deque<SqlTask> g_queue;
static std::map<std::string, sqlite3*> g_dbs;
static uint64_t g_dbSeq = 0;

/* ---------------- Minimal Strict JSON Parser & Helpers ---------------- */
struct JVal {
    enum Kind { Null, Bool, Num, Str, Arr, Obj } kind = Null;
    bool b = false;
    double num = 0;
    int64_t i64 = 0;
    bool isInt = false;
    std::string str;
    std::vector<JVal> arr;
    std::map<std::string, JVal> obj;
};

static void skipWs(const std::string& s, size_t& i) {
    while (i < s.size() && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++;
}

static bool parseJStr(const std::string& s, size_t& i, std::string& out) {
    if (i >= s.size() || s[i] != '"') return false;
    i++;
    out.clear();
    while (i < s.size() && s[i] != '"') {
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
            else if (c == 'u' && i + 4 <= s.size()) {
                unsigned code = static_cast<unsigned>(std::strtoul(s.substr(i, 4).c_str(), nullptr, 16));
                i += 4;
                if (code < 0x80) out.push_back(static_cast<char>(code));
                else if (code < 0x800) {
                    out.push_back(static_cast<char>(0xC0 | (code >> 6)));
                    out.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                } else {
                    out.push_back(static_cast<char>(0xE0 | (code >> 12)));
                    out.push_back(static_cast<char>(0x80 | ((code >> 6) & 0x3F)));
                    out.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                }
            } else return false;
        } else {
            out.push_back(s[i++]);
        }
    }
    if (i >= s.size() || s[i] != '"') return false;
    i++;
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
        const char* start = s.c_str() + i;
        char* end = nullptr;
        double d = std::strtod(start, &end);
        if (end == start) return false;
        out.kind = JVal::Num; out.num = d;
        bool hasDot = false;
        for (const char* p = start; p < end; p++) if (*p == '.' || *p == 'e' || *p == 'E') hasDot = true;
        out.isInt = !hasDot;
        out.i64 = out.isInt ? std::strtoll(start, nullptr, 10) : static_cast<int64_t>(d);
        i = static_cast<size_t>(end - s.c_str());
        return true;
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

static std::vector<unsigned char> b64Decode(const std::string& s) {
    std::vector<unsigned char> out;
    if (s.empty()) return out;
    DWORD len = 0;
    if (!CryptStringToBinaryA(s.data(), static_cast<DWORD>(s.size()), CRYPT_STRING_BASE64, nullptr, &len, nullptr, nullptr)) return out;
    out.resize(len);
    if (!CryptStringToBinaryA(s.data(), static_cast<DWORD>(s.size()), CRYPT_STRING_BASE64, out.data(), &len, nullptr, nullptr)) { out.clear(); return out; }
    out.resize(len);
    return out;
}

static bool validIdent(const std::string& s) {
    if (s.empty() || s.size() > 64 || s.find("..") != std::string::npos) return false;
    for (unsigned char c : s) {
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-')) return false;
    }
    return true;
}

static bool validDbName(const std::string& s) {
    return s == ":memory:" || validIdent(s);
}

/* ---------------- SQLite Worker ---------------- */
static bool bindParams(sqlite3_stmt* stmt, const JVal* params, std::string& errOut) {
    if (!params || params->kind != JVal::Arr) return true;
    for (size_t i = 0; i < params->arr.size(); i++) {
        int idx = static_cast<int>(i + 1);
        const JVal& p = params->arr[i];
        std::string t;
        jstr(p, "t", t);
        int rc = LP_SQLITE_OK;
        if (t == "int") {
            const JVal* vv = jget(p, "v");
            rc = g_sql.bind_int64(stmt, idx, (vv && vv->kind == JVal::Num) ? vv->i64 : 0);
        } else if (t == "real") {
            const JVal* vv = jget(p, "v");
            rc = g_sql.bind_double(stmt, idx, (vv && vv->kind == JVal::Num) ? vv->num : 0.0);
        } else if (t == "text") {
            std::string s; jstr(p, "v", s);
            rc = g_sql.bind_text(stmt, idx, s.c_str(), static_cast<int>(s.size()), LP_SQLITE_TRANSIENT);
        } else if (t == "blob") {
            std::string b64; jstr(p, "v", b64);
            auto raw = b64Decode(b64);
            rc = g_sql.bind_blob(stmt, idx, raw.empty() ? "" : reinterpret_cast<const void*>(raw.data()), static_cast<int>(raw.size()), LP_SQLITE_TRANSIENT);
        } else {
            rc = g_sql.bind_null(stmt, idx);
        }
        if (rc != LP_SQLITE_OK) {
            errOut = "sqlite3_bind failed at index " + std::to_string(idx);
            return false;
        }
    }
    return true;
}

static bool execOne(sqlite3* db, const std::string& sql, const JVal* params, int& changes, int64_t& rowId, std::string& errOut) {
    sqlite3_stmt* stmt = nullptr;
    if (g_sql.prepare_v2(db, sql.c_str(), -1, &stmt, nullptr) != LP_SQLITE_OK) {
        errOut = g_sql.errmsg(db);
        return false;
    }
    if (!bindParams(stmt, params, errOut)) {
        g_sql.finalize(stmt);
        return false;
    }
    int rc = g_sql.step(stmt);
    g_sql.finalize(stmt);
    if (rc != LP_SQLITE_DONE && rc != LP_SQLITE_ROW) {
        errOut = g_sql.errmsg(db);
        return false;
    }
    changes = g_sql.changes(db);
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
        if (task.method == "sqlite.open.v1") {
            std::string dbName;
            if (!jstr(root, "dbName", dbName) || !validDbName(dbName)) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid dbName", 14);
                continue;
            }
            const JVal* roV = jget(root, "readOnly");
            const JVal* walV = jget(root, "walMode");
            const JVal* busyV = jget(root, "busyTimeoutMs");
            bool ro = roV && roV->kind == JVal::Bool && roV->b;
            bool wal = !walV || (walV->kind == JVal::Bool && walV->b);
            int busy = (busyV && busyV->kind == JVal::Num) ? static_cast<int>(busyV->i64) : 5000;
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
            if (wal && !ro && dbName != ":memory:") g_sql.exec(db, "PRAGMA journal_mode = WAL;", nullptr, nullptr, nullptr);
            std::string hid = "win-db-" + std::to_string(++g_dbSeq);
            g_dbs[hid] = db;
            std::string res = "{\"handleId\":" + jquote(hid) + "}";
            lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            continue;
        }
        std::string hid;
        jstr(root, "handleId", hid);
        if (task.method == "sqlite.close.v1") {
            auto it = g_dbs.find(hid);
            if (it != g_dbs.end()) { g_sql.close_v2(it->second); g_dbs.erase(it); }
            lakeport_plugin_resolve(task.call, "1", 1);
            continue;
        }
        auto it = g_dbs.find(hid);
        if (it == g_dbs.end()) {
            lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "unknown handleId", 16);
            continue;
        }
        sqlite3* db = it->second;
        if (task.method == "sqlite.query.v1") {
            std::string sql;
            if (!jstr(root, "sql", sql)) { lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "missing sql", 11); continue; }
            sqlite3_stmt* stmt = nullptr;
            if (g_sql.prepare_v2(db, sql.c_str(), -1, &stmt, nullptr) != LP_SQLITE_OK) {
                std::string m = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
                continue;
            }
            std::string berr;
            if (!bindParams(stmt, jget(root, "params"), berr)) {
                g_sql.finalize(stmt);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, berr.c_str(), berr.size());
                continue;
            }
            int ncols = g_sql.column_count(stmt);
            std::ostringstream oss;
            oss << "{\"columns\":[";
            for (int i = 0; i < ncols; i++) {
                if (i > 0) oss << ",";
                const char* cn = g_sql.column_name(stmt, i);
                oss << jquote(cn ? cn : "");
            }
            oss << "],\"rows\":[";
            bool firstRow = true;
            int step = LP_SQLITE_DONE;
            while ((step = g_sql.step(stmt)) == LP_SQLITE_ROW) {
                if (!firstRow) oss << ",";
                firstRow = false;
                oss << "[";
                for (int i = 0; i < ncols; i++) {
                    if (i > 0) oss << ",";
                    int ct = g_sql.column_type(stmt, i);
                    if (ct == LP_SQLITE_INTEGER) oss << "{\"t\":\"int\",\"v\":" << g_sql.column_int64(stmt, i) << "}";
                    else if (ct == LP_SQLITE_FLOAT) oss << "{\"t\":\"real\",\"v\":" << g_sql.column_double(stmt, i) << "}";
                    else if (ct == LP_SQLITE_TEXT) {
                        const unsigned char* txt = g_sql.column_text(stmt, i);
                        oss << "{\"t\":\"text\",\"v\":" << jquote(txt ? reinterpret_cast<const char*>(txt) : "") << "}";
                    } else if (ct == LP_SQLITE_BLOB) {
                        int blen = g_sql.column_bytes(stmt, i);
                        const void* bptr = g_sql.column_blob(stmt, i);
                        oss << "{\"t\":\"blob\",\"v\":" << jquote(b64Encode(static_cast<const unsigned char*>(bptr), static_cast<size_t>(blen))) << "}";
                    } else oss << "{\"t\":\"null\"}";
                }
                oss << "]";
            }
            oss << "]}";
            g_sql.finalize(stmt);
            if (step != LP_SQLITE_DONE) {
                std::string m = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
            } else {
                std::string res = oss.str();
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            }
        } else if (task.method == "sqlite.exec.v1") {
            std::string sql, err;
            int changes = 0; int64_t rowId = 0;
            if (!jstr(root, "sql", sql) || !execOne(db, sql, jget(root, "params"), changes, rowId, err)) {
                if (err.empty()) err = "exec failed";
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            } else {
                std::string res = "{\"changes\":" + std::to_string(changes) + ",\"lastInsertRowId\":" + std::to_string(rowId) + "}";
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            }
        } else if (task.method == "sqlite.transaction.v1") {
            const JVal* stmts = jget(root, "statements");
            if (!stmts || stmts->kind != JVal::Arr) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "missing statements", 18);
                continue;
            }
            if (g_sql.exec(db, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                std::string m = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, m.c_str(), m.size());
                continue;
            }
            std::ostringstream oss; oss << "{\"results\":[";
            bool ok = true; std::string err;
            for (size_t i = 0; i < stmts->arr.size(); i++) {
                std::string sql; int ch = 0; int64_t rid = 0;
                if (!jstr(stmts->arr[i], "sql", sql) || !execOne(db, sql, jget(stmts->arr[i], "params"), ch, rid, err)) {
                    ok = false; break;
                }
                if (i > 0) oss << ",";
                oss << "{\"changes\":" << ch << ",\"lastInsertRowId\":" << rid << "}";
            }
            if (ok && g_sql.exec(db, "COMMIT;", nullptr, nullptr, nullptr) == LP_SQLITE_OK) {
                oss << "]}";
                std::string res = oss.str();
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            } else {
                g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr);
                if (err.empty()) err = g_sql.errmsg(db);
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            }
        } else if (task.method == "sqlite.migrate.v1") {
            const JVal* migs = jget(root, "migrations");
            if (!migs || migs->kind != JVal::Arr) {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "missing migrations", 18);
                continue;
            }
            int prev = 0;
            sqlite3_stmt* vs = nullptr;
            if (g_sql.prepare_v2(db, "PRAGMA user_version;", -1, &vs, nullptr) == LP_SQLITE_OK) {
                if (g_sql.step(vs) == LP_SQLITE_ROW) prev = static_cast<int>(g_sql.column_int64(vs, 0));
                g_sql.finalize(vs);
            }
            int cur = prev;
            std::vector<int> applied;
            bool ok = true; std::string err;
            for (const auto& m : migs->arr) {
                const JVal* vv = jget(m, "version");
                const JVal* sts = jget(m, "statements");
                int v = (vv && vv->kind == JVal::Num) ? static_cast<int>(vv->i64) : 0;
                if (v <= cur) continue;
                if (g_sql.exec(db, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                    ok = false; err = g_sql.errmsg(db); break;
                }
                if (sts && sts->kind == JVal::Arr) {
                    for (const auto& sv : sts->arr) {
                        if (sv.kind != JVal::Str || g_sql.exec(db, sv.str.c_str(), nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                            ok = false; err = g_sql.errmsg(db); break;
                        }
                    }
                }
                if (ok) {
                    std::string pv = "PRAGMA user_version = " + std::to_string(v) + ";";
                    if (g_sql.exec(db, pv.c_str(), nullptr, nullptr, nullptr) != LP_SQLITE_OK ||
                        g_sql.exec(db, "COMMIT;", nullptr, nullptr, nullptr) != LP_SQLITE_OK) {
                        ok = false; err = g_sql.errmsg(db);
                    }
                }
                if (!ok) { g_sql.exec(db, "ROLLBACK;", nullptr, nullptr, nullptr); break; }
                cur = v;
                applied.push_back(v);
            }
            if (ok) {
                std::ostringstream oss;
                oss << "{\"previousVersion\":" << prev << ",\"currentVersion\":" << cur << ",\"appliedVersions\":[";
                for (size_t i = 0; i < applied.size(); i++) { if (i > 0) oss << ","; oss << applied[i]; }
                oss << "]}";
                std::string res = oss.str();
                lakeport_plugin_resolve(task.call, res.c_str(), res.size());
            } else {
                lakeport_plugin_reject(task.call, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, err.c_str(), err.size());
            }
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
        g_sql.available = ok;
    }
    if (g_sql.available) {
        HANDLE h = CreateThread(nullptr, 0, sqliteWorkerProc, nullptr, 0, nullptr);
        if (h) CloseHandle(h);
    }
    return TRUE;
}

static std::wstring credTarget(const std::string& ns, const std::string& key) {
    return utf8ToWide("LakeportStorage:" + ns + ":" + key);
}

static void invoke(LakeportPluginCall call, const char* name, const char* payload, size_t payloadLen, void*) {
    InitOnceExecuteOnce(&g_once, initOnce, nullptr, nullptr);
    std::string method = name ? name : "";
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

    if (method == "sqlite.capabilities.v1") {
        std::string ver = g_sql.available ? g_sql.libversion() : "";
        std::ostringstream oss;
        oss << "{\"available\":" << (g_sql.available ? "true" : "false")
            << ",\"backend\":" << jquote(g_sql.available ? ("Windows:" + g_sql.dllName) : "unavailable")
            << ",\"sqliteVersion\":" << jquote(ver)
            << ",\"walSupported\":" << (g_sql.available ? "true" : "false")
            << ",\"persistent\":" << (g_sql.available ? "true" : "false")
            << ",\"asyncWorker\":true,\"note\":"
            << jquote(g_sql.available ? "Dynamic winsqlite3/sqlite3 on dedicated Win32 worker thread" : "winsqlite3.dll / sqlite3.dll unavailable")
            << "}";
        std::string res = oss.str();
        lakeport_plugin_resolve(call, res.c_str(), res.size());
        return;
    }

    if (method.rfind("sqlite.", 0) == 0) {
        if (!g_sql.available) {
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
