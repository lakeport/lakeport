package dev.lakeport.plugins.storage;

import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.database.sqlite.SQLiteCursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteProgram;
import android.database.sqlite.SQLiteStatement;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicLong;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Lakeport Storage Plugin — Android Adapter ({@code dev.lakeport.storage}, API 24+ safe).
 *
 * <ul>
 *   <li>Secure KV: {@code AndroidKeyStore} AES-256-GCM key wrapping ciphertext stored in private
 *       {@code SharedPreferences}.</li>
 *   <li>Embedded SQLite: {@link SQLiteDatabase} executed on a dedicated single-thread
 *       {@link ExecutorService} with strict RFC 8259 JSON token parsing (bypassing
 *       {@code org.json.JSONObject} double coercion), native signed 64-bit V1
 *       ({@code v1IntegerDomain: "int64"}), V2 lossless signed 64-bit canonical decimal
 *       integer wire encoding, typed parameter binding for both queries and statements,
 *       WAL mode, atomic transactions, and {@code PRAGMA user_version} migrations.</li>
 * </ul>
 */
public final class StoragePlugin implements LakeportPlugin {
    private static final String PLUGIN_ID = "dev.lakeport.storage";
    private static final String KEYSTORE_PROVIDER = "AndroidKeyStore";
    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int GCM_TAG_BITS = 128;

    private static final long JS_SAFE_INT_MIN = -9_007_199_254_740_991L;
    private static final long JS_SAFE_INT_MAX =  9_007_199_254_740_991L;
    private static final int MAX_SQL_BYTES = 262_144;
    private static final int MAX_PARAMS = 256;
    private static final int MAX_TX_STATEMENTS = 256;
    private static final int MAX_MIGRATIONS = 256;
    private static final long MAX_MIGRATION_VERSION = 2_147_483_647L;
    private static final long MAX_BUSY_TIMEOUT_MS = 60_000L;

    private static final int ERR_NOT_IMPLEMENTED = 1;
    private static final int ERR_INVALID_ARGS = 3;
    private static final int ERR_UNAVAILABLE = 4;
    private static final int ERR_RUNTIME = 6;

    private static final class DbEntry {
        final SQLiteDatabase db;
        final boolean readOnly;
        DbEntry(SQLiteDatabase db, boolean readOnly) {
            this.db = db;
            this.readOnly = readOnly;
        }
    }

    private final ExecutorService sqliteExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "lakeport-storage-sqlite");
        t.setDaemon(true);
        return t;
    });
    private final ConcurrentHashMap<String, DbEntry> openDbs = new ConcurrentHashMap<>();
    private final AtomicLong dbSeq = new AtomicLong(0);

    static final class PluginError extends Exception {
        final int code;
        PluginError(int code, String message) {
            super(message);
            this.code = code;
        }
    }

    // ---------------- Strict RFC 8259 JSON & Canonical Int64 Codec ----------------

    static final class JVal {
        enum Kind { NULL, BOOL, NUM, STR, ARR, OBJ }
        final Kind kind;
        final boolean boolVal;
        final String strOrNum;
        final List<JVal> arr;
        final Map<String, JVal> obj;

        private JVal(Kind kind, boolean boolVal, String strOrNum, List<JVal> arr, Map<String, JVal> obj) {
            this.kind = kind;
            this.boolVal = boolVal;
            this.strOrNum = strOrNum;
            this.arr = arr;
            this.obj = obj;
        }

        static JVal ofNull() { return new JVal(Kind.NULL, false, null, null, null); }
        static JVal ofBool(boolean b) { return new JVal(Kind.BOOL, b, null, null, null); }
        static JVal ofNum(String tok) { return new JVal(Kind.NUM, false, tok, null, null); }
        static JVal ofStr(String s) { return new JVal(Kind.STR, false, s, null, null); }
        static JVal ofArr(List<JVal> a) { return new JVal(Kind.ARR, false, null, a, null); }
        static JVal ofObj(Map<String, JVal> o) { return new JVal(Kind.OBJ, false, null, null, o); }

        JVal get(String key) { return kind == Kind.OBJ ? obj.get(key) : null; }
        String getString(String key) {
            JVal v = get(key);
            return (v != null && v.kind == Kind.STR) ? v.strOrNum : null;
        }
    }

    static final class StrictJsonParser {
        private final String s;
        private int pos = 0;

        StrictJsonParser(String s) {
            this.s = s != null ? s : "";
        }

        JVal parseDocument() {
            JVal v = parseValue(0);
            if (v == null) return null;
            skipWs();
            return pos == s.length() ? v : null;
        }

        private void skipWs() {
            while (pos < s.length()) {
                char c = s.charAt(pos);
                if (c == ' ' || c == '\t' || c == '\r' || c == '\n') pos++;
                else break;
            }
        }

        private JVal parseValue(int depth) {
            if (depth > 32) return null;
            skipWs();
            if (pos >= s.length()) return null;
            char c = s.charAt(pos);
            if (c == '"') {
                String str = parseString();
                return str != null ? JVal.ofStr(str) : null;
            }
            if (c == '{') return parseObject(depth + 1);
            if (c == '[') return parseArray(depth + 1);
            if (c == 't' && s.startsWith("true", pos)) { pos += 4; return JVal.ofBool(true); }
            if (c == 'f' && s.startsWith("false", pos)) { pos += 5; return JVal.ofBool(false); }
            if (c == 'n' && s.startsWith("null", pos)) { pos += 4; return JVal.ofNull(); }
            if (c == '-' || (c >= '0' && c <= '9')) {
                String tok = parseNumberToken();
                return tok != null ? JVal.ofNum(tok) : null;
            }
            return null;
        }

        private int parseHex4() {
            if (pos + 4 > s.length()) return -1;
            int code = 0;
            for (int i = 0; i < 4; i++) {
                char h = s.charAt(pos++);
                int d = Character.digit(h, 16);
                if (d < 0) return -1;
                code = (code << 4) | d;
            }
            return code;
        }

        private String parseString() {
            if (pos >= s.length() || s.charAt(pos) != '"') return null;
            pos++;
            StringBuilder sb = new StringBuilder();
            while (pos < s.length()) {
                char c = s.charAt(pos++);
                if (c == '"') return sb.toString();
                if (c < 0x20) return null;
                if (c == '\\') {
                    if (pos >= s.length()) return null;
                    char esc = s.charAt(pos++);
                    switch (esc) {
                        case '"': sb.append('"'); break;
                        case '\\': sb.append('\\'); break;
                        case '/': sb.append('/'); break;
                        case 'b': sb.append('\b'); break;
                        case 'f': sb.append('\f'); break;
                        case 'n': sb.append('\n'); break;
                        case 'r': sb.append('\r'); break;
                        case 't': sb.append('\t'); break;
                        case 'u':
                            int code = parseHex4();
                            if (code < 0) return null;
                            if (code >= 0xD800 && code <= 0xDBFF) {
                                if (pos + 2 > s.length() || s.charAt(pos) != '\\' || s.charAt(pos + 1) != 'u') {
                                    return null;
                                }
                                pos += 2;
                                int low = parseHex4();
                                if (low < 0xDC00 || low > 0xDFFF) return null;
                                sb.append((char) code);
                                sb.append((char) low);
                            } else if (code >= 0xDC00 && code <= 0xDFFF) {
                                return null;
                            } else {
                                sb.append((char) code);
                            }
                            break;
                        default:
                            return null;
                    }
                } else if (Character.isHighSurrogate(c)) {
                    if (pos >= s.length() || !Character.isLowSurrogate(s.charAt(pos))) return null;
                    sb.append(c);
                    sb.append(s.charAt(pos++));
                } else if (Character.isLowSurrogate(c)) {
                    return null;
                } else {
                    sb.append(c);
                }
            }
            return null;
        }

        private String parseNumberToken() {
            int start = pos;
            if (pos < s.length() && s.charAt(pos) == '-') pos++;
            if (pos >= s.length()) return null;
            char c = s.charAt(pos);
            if (c == '0') {
                pos++;
                if (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') return null;
            } else if (c >= '1' && c <= '9') {
                while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            } else {
                return null;
            }
            if (pos < s.length() && s.charAt(pos) == '.') {
                pos++;
                if (pos >= s.length() || s.charAt(pos) < '0' || s.charAt(pos) > '9') return null;
                while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            }
            if (pos < s.length() && (s.charAt(pos) == 'e' || s.charAt(pos) == 'E')) {
                pos++;
                if (pos < s.length() && (s.charAt(pos) == '+' || s.charAt(pos) == '-')) pos++;
                if (pos >= s.length() || s.charAt(pos) < '0' || s.charAt(pos) > '9') return null;
                while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            }
            return s.substring(start, pos);
        }

        private JVal parseArray(int depth) {
            pos++; // '['
            skipWs();
            List<JVal> arr = new ArrayList<>();
            if (pos < s.length() && s.charAt(pos) == ']') {
                pos++;
                return JVal.ofArr(arr);
            }
            while (pos < s.length()) {
                JVal elem = parseValue(depth);
                if (elem == null) return null;
                arr.add(elem);
                skipWs();
                if (pos >= s.length()) return null;
                char next = s.charAt(pos);
                if (next == ',') { pos++; continue; }
                if (next == ']') { pos++; return JVal.ofArr(arr); }
                return null;
            }
            return null;
        }

        private JVal parseObject(int depth) {
            pos++; // '{'
            skipWs();
            Map<String, JVal> obj = new LinkedHashMap<>();
            if (pos < s.length() && s.charAt(pos) == '}') {
                pos++;
                return JVal.ofObj(obj);
            }
            while (pos < s.length()) {
                skipWs();
                String key = parseString();
                if (key == null || obj.containsKey(key)) return null;
                skipWs();
                if (pos >= s.length() || s.charAt(pos) != ':') return null;
                pos++;
                JVal val = parseValue(depth);
                if (val == null) return null;
                obj.put(key, val);
                skipWs();
                if (pos >= s.length()) return null;
                char next = s.charAt(pos);
                if (next == ',') { pos++; continue; }
                if (next == '}') { pos++; return JVal.ofObj(obj); }
                return null;
            }
            return null;
        }
    }

    static boolean isJsSafeInt64(long v) {
        return v >= JS_SAFE_INT_MIN && v <= JS_SAFE_INT_MAX;
    }

    static Long parseCanonicalInt64(String s) {
        if (s == null || s.isEmpty()) return null;
        if (s.charAt(0) == '0') {
            return s.length() == 1 ? 0L : null;
        }
        int idx = 0;
        boolean neg = false;
        if (s.charAt(idx) == '-') {
            neg = true;
            idx++;
        }
        if (idx >= s.length()) return null;
        char first = s.charAt(idx);
        if (first < '1' || first > '9') return null;
        int digits = s.length() - idx;
        if (digits > 19) return null;
        // Accumulate as negative signed long to safely represent Long.MIN_VALUE without overflow.
        long limit = neg ? Long.MIN_VALUE : -Long.MAX_VALUE;
        long multmin = limit / 10L;
        long acc = 0L;
        while (idx < s.length()) {
            char c = s.charAt(idx++);
            if (c < '0' || c > '9') return null;
            int d = c - '0';
            if (acc < multmin) return null;
            acc *= 10L;
            if (acc < limit + d) return null;
            acc -= d;
        }
        return neg ? acc : -acc;
    }

    private static int b64Val(char c) {
        if (c >= 'A' && c <= 'Z') return c - 'A';
        if (c >= 'a' && c <= 'z') return c - 'a' + 26;
        if (c >= '0' && c <= '9') return c - '0' + 52;
        if (c == '+') return 62;
        if (c == '/') return 63;
        return -1;
    }

    static byte[] decodeStrictBase64(String s) {
        if (s == null) return null;
        if (s.isEmpty()) return new byte[0];
        int n = s.length();
        if ((n % 4) != 0) return null;
        int pad = 0;
        if (s.charAt(n - 1) == '=') pad++;
        if (n >= 2 && s.charAt(n - 2) == '=') pad++;
        for (int i = 0; i < n - pad; i++) {
            if (b64Val(s.charAt(i)) < 0) return null;
        }
        if (pad == 1 && (b64Val(s.charAt(n - 2)) & 0x03) != 0) return null;
        if (pad == 2 && (b64Val(s.charAt(n - 3)) & 0x0F) != 0) return null;
        int outLen = (n / 4) * 3 - pad;
        byte[] out = new byte[outLen];
        int oi = 0;
        for (int i = 0; i < n; i += 4) {
            int v0 = b64Val(s.charAt(i));
            int v1 = b64Val(s.charAt(i + 1));
            char c2 = s.charAt(i + 2);
            char c3 = s.charAt(i + 3);
            int v2 = c2 == '=' ? 0 : b64Val(c2);
            int v3 = c3 == '=' ? 0 : b64Val(c3);
            int triple = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3;
            out[oi++] = (byte) ((triple >> 16) & 0xFF);
            if (c2 != '=') out[oi++] = (byte) ((triple >> 8) & 0xFF);
            if (c3 != '=') out[oi++] = (byte) (triple & 0xFF);
        }
        return out;
    }

    private static String jsonEscape(String s) {
        StringBuilder sb = new StringBuilder();
        sb.append('"');
        if (s != null) {
            for (int i = 0; i < s.length(); i++) {
                char c = s.charAt(i);
                switch (c) {
                    case '"': sb.append("\\\""); break;
                    case '\\': sb.append("\\\\"); break;
                    case '\b': sb.append("\\b"); break;
                    case '\f': sb.append("\\f"); break;
                    case '\n': sb.append("\\n"); break;
                    case '\r': sb.append("\\r"); break;
                    case '\t': sb.append("\\t"); break;
                    default:
                        if (c < 0x20) sb.append(String.format(Locale.US, "\\u%04x", (int) c));
                        else sb.append(c);
                        break;
                }
            }
        }
        sb.append('"');
        return sb.toString();
    }

    // ---------------- Typed SQLite Parameters ----------------

    static final class BoundParam {
        enum Kind { NULL, INT64, REAL, TEXT, BLOB }
        final Kind kind;
        final long i64;
        final double real;
        final String text;
        final byte[] blob;

        private BoundParam(Kind kind, long i64, double real, String text, byte[] blob) {
            this.kind = kind;
            this.i64 = i64;
            this.real = real;
            this.text = text;
            this.blob = blob;
        }

        static BoundParam ofNull() { return new BoundParam(Kind.NULL, 0L, 0.0, null, null); }
        static BoundParam ofInt64(long v) { return new BoundParam(Kind.INT64, v, 0.0, null, null); }
        static BoundParam ofReal(double d) { return new BoundParam(Kind.REAL, 0L, d, null, null); }
        static BoundParam ofText(String s) { return new BoundParam(Kind.TEXT, 0L, 0.0, s, null); }
        static BoundParam ofBlob(byte[] b) { return new BoundParam(Kind.BLOB, 0L, 0.0, null, b); }
    }

    static List<BoundParam> decodeParamsChecked(JVal raw, int wireVersion) throws PluginError {
        List<BoundParam> out = new ArrayList<>();
        if (raw == null) return out;
        if (raw.kind != JVal.Kind.ARR) {
            throw new PluginError(ERR_INVALID_ARGS, "params must be a JSON array");
        }
        if (raw.arr.size() > MAX_PARAMS) {
            throw new PluginError(ERR_INVALID_ARGS, "params exceeds maximum count (256)");
        }
        for (int i = 0; i < raw.arr.size(); i++) {
            JVal elem = raw.arr.get(i);
            if (elem == null || elem.kind != JVal.Kind.OBJ) {
                throw new PluginError(ERR_INVALID_ARGS, "param " + i + " must be an object");
            }
            String tag = elem.getString("t");
            if (tag == null) {
                throw new PluginError(ERR_INVALID_ARGS, "param " + i + " missing string tag 't'");
            }
            if ("null".equals(tag)) {
                JVal vv = elem.get("v");
                if (vv != null && vv.kind != JVal.Kind.NULL) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " null tag must not carry non-null value");
                }
                out.add(BoundParam.ofNull());
            } else if ("int".equals(tag)) {
                if (wireVersion != 1) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " uses legacy 'int' tag on v2 wire; use 'int64'");
                }
                JVal vv = elem.get("v");
                if (vv == null || vv.kind != JVal.Kind.NUM) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'int' requires JSON number token");
                }
                Long val = parseCanonicalInt64(vv.strOrNum);
                if (val == null) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'int' requires canonical signed 64-bit JSON integer token");
                }
                // Native Android preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
                out.add(BoundParam.ofInt64(val));
            } else if ("int64".equals(tag)) {
                if (wireVersion != 2) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " uses 'int64' tag on v1 wire; negotiate v2 wire");
                }
                String str = elem.getString("v");
                if (str == null || str.indexOf('\0') >= 0) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'int64' requires canonical signed 64-bit decimal string");
                }
                Long val = parseCanonicalInt64(str);
                if (val == null) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'int64' requires canonical signed 64-bit decimal string");
                }
                out.add(BoundParam.ofInt64(val));
            } else if ("real".equals(tag)) {
                JVal vv = elem.get("v");
                if (vv == null || vv.kind != JVal.Kind.NUM) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'real' requires JSON number");
                }
                double d;
                try {
                    d = Double.parseDouble(vv.strOrNum);
                } catch (NumberFormatException e) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'real' invalid number");
                }
                if (!Double.isFinite(d)) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'real' must be finite");
                }
                out.add(BoundParam.ofReal(d));
            } else if ("text".equals(tag)) {
                String s = elem.getString("v");
                if (s == null) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'text' requires string 'v'");
                }
                out.add(BoundParam.ofText(s));
            } else if ("blob".equals(tag)) {
                String b64 = elem.getString("v");
                byte[] decoded = (b64 != null && b64.indexOf('\0') < 0) ? decodeStrictBase64(b64) : null;
                if (decoded == null) {
                    throw new PluginError(ERR_INVALID_ARGS, "param " + i + " 'blob' requires valid base64 string 'v'");
                }
                out.add(BoundParam.ofBlob(decoded));
            } else {
                throw new PluginError(ERR_INVALID_ARGS, "param " + i + " unknown SQL value tag '" + tag + "'");
            }
        }
        return out;
    }

    private static void bindProgramParams(SQLiteProgram prog, List<BoundParam> params) {
        if (params == null) return;
        for (int i = 0; i < params.size(); i++) {
            int idx = i + 1;
            BoundParam p = params.get(i);
            switch (p.kind) {
                case NULL: prog.bindNull(idx); break;
                case INT64: prog.bindLong(idx, p.i64); break;
                case REAL: prog.bindDouble(idx, p.real); break;
                case TEXT: prog.bindString(idx, p.text); break;
                case BLOB: prog.bindBlob(idx, p.blob); break;
            }
        }
    }

    static void validateSqlText(String sql) throws PluginError {
        if (sql == null || sql.isEmpty()) {
            throw new PluginError(ERR_INVALID_ARGS, "sql must be a non-empty string");
        }
        if (sql.indexOf('\0') >= 0) {
            throw new PluginError(ERR_INVALID_ARGS, "sql must not contain NUL bytes");
        }
        if (sql.getBytes(StandardCharsets.UTF_8).length > MAX_SQL_BYTES) {
            throw new PluginError(ERR_INVALID_ARGS, "sql exceeds maximum byte size");
        }
    }

    static boolean isReadOnlySafeQuerySql(String sql) {
        if (sql == null) return false;
        String lower = sql.toLowerCase(Locale.US);
        if (lower.contains("query_only")) return false;
        // Strip leading ASCII whitespace and SQL comments to inspect the leading statement keyword.
        int i = 0;
        int n = lower.length();
        while (i < n) {
            char c = lower.charAt(i);
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
                i++;
            } else if (c == '-' && i + 1 < n && lower.charAt(i + 1) == '-') {
                i += 2;
                while (i < n && lower.charAt(i) != '\n') i++;
            } else if (c == '/' && i + 1 < n && lower.charAt(i + 1) == '*') {
                int end = lower.indexOf("*/", i + 2);
                if (end < 0) return false;
                i = end + 2;
            } else {
                break;
            }
        }
        String rest = lower.substring(i);
        // Reject mutating PRAGMA assignments (`PRAGMA x = y`) and non-read statement roots.
        if (rest.startsWith("pragma")) {
            return !rest.contains("=");
        }
        if (rest.startsWith("select") || rest.startsWith("values") || rest.startsWith("explain")) {
            return true;
        }
        if (rest.startsWith("with")) {
            // Allow read-only CTEs only if they do not contain DML keywords outside quotes.
            return !rest.contains("insert") && !rest.contains("update") && !rest.contains("delete")
                && !rest.contains("replace") && !rest.contains("drop") && !rest.contains("alter")
                && !rest.contains("create");
        }
        return false;
    }

    private static boolean isTransactionForbiddenSql(String sql) {
        String s = sql.trim().toUpperCase(Locale.US);
        return s.startsWith("PRAGMA") || s.startsWith("VACUUM") || s.startsWith("BEGIN") ||
            s.startsWith("COMMIT") || s.startsWith("END") || s.startsWith("ROLLBACK") ||
            s.startsWith("SAVEPOINT") || s.startsWith("RELEASE") ||
            s.startsWith("ATTACH") || s.startsWith("DETACH");
    }

    static String formatExecResultJson(int wireVersion, long changes, long rowId) throws PluginError {
        if (changes < 0) {
            throw new PluginError(ERR_RUNTIME, "SQLite reported negative changes count");
        }
        if (wireVersion == 1) {
            // Native Android preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
            return "{\"changes\":" + changes + ",\"lastInsertRowId\":" + rowId + "}";
        }
        return "{\"changes\":\"" + changes + "\",\"lastInsertRowId\":\"" + rowId + "\"}";
    }

    // ---------------- Plugin Interface ----------------

    @Override
    public String pluginId() {
        return PLUGIN_ID;
    }

    @Override
    public Runnable subscribe(Context context, String event, String raw, LakeportPluginEventSink sink) {
        sink.error(ERR_NOT_IMPLEMENTED, "unknown storage event: " + event);
        return () -> {};
    }

    static boolean validNamespace(String ns) {
        if (ns == null || ns.isEmpty() || ".".equals(ns) || ns.length() > 64 || ns.contains("..")) return false;
        for (int i = 0; i < ns.length(); i++) {
            char c = ns.charAt(i);
            boolean ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
            if (!ok) return false;
        }
        return true;
    }

    static boolean validDbName(String name) {
        return ":memory:".equals(name) || validNamespace(name);
    }

    private static SecretKey getOrCreateKey(String namespace) throws Exception {
        String alias = "lakeport_storage_" + namespace;
        KeyStore ks = KeyStore.getInstance(KEYSTORE_PROVIDER);
        ks.load(null);
        if (ks.containsAlias(alias)) {
            KeyStore.Entry entry = ks.getEntry(alias, null);
            if (entry instanceof KeyStore.SecretKeyEntry) {
                return ((KeyStore.SecretKeyEntry) entry).getSecretKey();
            }
        }
        KeyGenerator kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER);
        KeyGenParameterSpec spec = new KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build();
        kg.init(spec);
        return kg.generateKey();
    }

    private static SharedPreferences prefsFor(Context ctx, String ns) {
        return ctx.getSharedPreferences("lakeport_secure_kv_" + ns, Context.MODE_PRIVATE);
    }

    private static String encryptValue(String ns, String plaintext) throws Exception {
        SecretKey key = getOrCreateKey(ns);
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.ENCRYPT_MODE, key);
        byte[] iv = cipher.getIV();
        byte[] ct = cipher.doFinal(plaintext.getBytes(StandardCharsets.UTF_8));
        JSONObject env = new JSONObject();
        env.put("iv", Base64.encodeToString(iv, Base64.NO_WRAP));
        env.put("ct", Base64.encodeToString(ct, Base64.NO_WRAP));
        return env.toString();
    }

    private static String decryptValue(String ns, String envelope) throws Exception {
        JSONObject env = new JSONObject(envelope);
        byte[] iv = Base64.decode(env.getString("iv"), Base64.DEFAULT);
        byte[] ct = Base64.decode(env.getString("ct"), Base64.DEFAULT);
        SecretKey key = getOrCreateKey(ns);
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(GCM_TAG_BITS, iv));
        return new String(cipher.doFinal(ct), StandardCharsets.UTF_8);
    }

    @Override
    public void invoke(Context context, String method, String argsJson, LakeportPluginCallback cb) {
        try {
            if ("secure.capabilities.v1".equals(method)) {
                boolean ok = context != null;
                JSONObject cap = new JSONObject();
                cap.put("available", ok);
                cap.put("securityLevel", ok ? "encryptedPrefsKeystore" : "unavailable");
                cap.put("hardwareBacked", ok);
                cap.put("persistent", ok);
                cap.put("backend", ok ? "AndroidKeyStore(AES-256-GCM)+SharedPreferences" : "none");
                cap.put("note", ok ? "AndroidKeyStore AES-256-GCM encrypted SharedPreferences" : "Android Context unavailable");
                cb.resolve(cap.toString());
                return;
            }
            if ("secure.set.v1".equals(method)) {
                if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                String val = p.optString("value", "");
                if (!validNamespace(ns) || key.isEmpty() || key.length() > 256) {
                    cb.reject(ERR_INVALID_ARGS, "invalid secure.set.v1 args"); return;
                }
                String enc = encryptValue(ns, val);
                prefsFor(context, ns).edit().putString(key, enc).apply();
                cb.resolve("1");
                return;
            }
            if ("secure.get.v1".equals(method)) {
                if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                if (!validNamespace(ns) || key.isEmpty()) { cb.reject(ERR_INVALID_ARGS, "invalid secure.get.v1 args"); return; }
                String enc = prefsFor(context, ns).getString(key, null);
                JSONObject out = new JSONObject();
                out.put("securityLevel", "encryptedPrefsKeystore");
                if (enc == null) {
                    out.put("found", false);
                    out.put("value", JSONObject.NULL);
                } else {
                    out.put("found", true);
                    out.put("value", decryptValue(ns, enc));
                }
                cb.resolve(out.toString());
                return;
            }
            if ("secure.delete.v1".equals(method)) {
                if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                String key = p.optString("key", "");
                if (!validNamespace(ns) || key.isEmpty()) { cb.reject(ERR_INVALID_ARGS, "invalid secure.delete.v1 args"); return; }
                SharedPreferences prefs = prefsFor(context, ns);
                boolean existed = prefs.contains(key);
                prefs.edit().remove(key).apply();
                cb.resolve(existed ? "1" : "0");
                return;
            }
            if ("secure.keys.v1".equals(method)) {
                if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                if (!validNamespace(ns)) { cb.reject(ERR_INVALID_ARGS, "invalid namespace"); return; }
                Map<String, ?> all = prefsFor(context, ns).getAll();
                JSONArray arr = new JSONArray();
                for (String k : all.keySet()) arr.put(k);
                cb.resolve(new JSONObject().put("keys", arr).toString());
                return;
            }
            if ("secure.clear.v1".equals(method)) {
                if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                JSONObject p = new JSONObject(argsJson);
                String ns = p.optString("namespace", "");
                if (!validNamespace(ns)) { cb.reject(ERR_INVALID_ARGS, "invalid namespace"); return; }
                prefsFor(context, ns).edit().clear().apply();
                cb.resolve("1");
                return;
            }
            if ("sqlite.capabilities.v1".equals(method) || "sqlite.capabilities.v2".equals(method)) {
                boolean persistent = context != null;
                boolean wal = persistent;
                String res = "{\"available\":true,\"backend\":\"AndroidSQLiteDatabase\"," +
                    "\"sqliteVersion\":\"android-system\"," +
                    "\"walSupported\":" + (wal ? "true" : "false") + "," +
                    "\"persistent\":" + (persistent ? "true" : "false") + "," +
                    "\"asyncWorker\":true,\"exactInt64\":true,\"v1IntegerDomain\":\"int64\"," +
                    "\"supportedWireVersions\":[1,2]," +
                    "\"capabilityProvenance\":\"native_android_sqlite\"," +
                    "\"unavailabilityReason\":\"\"," +
                    "\"note\":\"android.database.sqlite.SQLiteDatabase on dedicated worker (v1 native int64 + v2 exact int64)\"}";
                cb.resolve(res);
                return;
            }
            if (method.startsWith("sqlite.")) {
                sqliteExecutor.execute(() -> handleSqlite(context, method, argsJson, cb));
                return;
            }
            cb.reject(ERR_NOT_IMPLEMENTED, "unknown storage method: " + method);
        } catch (Exception e) {
            cb.reject(ERR_RUNTIME, String.valueOf(e.getMessage()));
        }
    }

    private static int parseWireVersionSuffix(String method, String prefix) {
        if (!method.startsWith(prefix)) return 0;
        String suf = method.substring(prefix.length());
        if ("v1".equals(suf)) return 1;
        if ("v2".equals(suf)) return 2;
        return 0;
    }

    private void handleSqlite(Context context, String method, String argsJson, LakeportPluginCallback cb) {
        try {
            JVal root = new StrictJsonParser(argsJson).parseDocument();
            if (root == null || root.kind != JVal.Kind.OBJ) {
                cb.reject(ERR_INVALID_ARGS, "invalid sqlite JSON");
                return;
            }
            int openWv = parseWireVersionSuffix(method, "sqlite.open.");
            int closeWv = parseWireVersionSuffix(method, "sqlite.close.");
            int queryWv = parseWireVersionSuffix(method, "sqlite.query.");
            int execWv = parseWireVersionSuffix(method, "sqlite.exec.");
            int txWv = parseWireVersionSuffix(method, "sqlite.transaction.");
            int migWv = parseWireVersionSuffix(method, "sqlite.migrate.");

            if (openWv > 0) {
                String dbName = root.getString("dbName");
                if (!validDbName(dbName)) { cb.reject(ERR_INVALID_ARGS, "invalid dbName"); return; }
                JVal roV = root.get("readOnly");
                JVal walV = root.get("walMode");
                JVal busyV = root.get("busyTimeoutMs");
                if (roV != null && roV.kind != JVal.Kind.BOOL) { cb.reject(ERR_INVALID_ARGS, "readOnly must be boolean"); return; }
                if (walV != null && walV.kind != JVal.Kind.BOOL) { cb.reject(ERR_INVALID_ARGS, "walMode must be boolean"); return; }
                if (busyV != null) {
                    Long b = busyV.kind == JVal.Kind.NUM ? parseCanonicalInt64(busyV.strOrNum) : null;
                    if (b == null || b < 0 || b > MAX_BUSY_TIMEOUT_MS) {
                        cb.reject(ERR_INVALID_ARGS, "busyTimeoutMs must be integer in 0..60000");
                        return;
                    }
                }
                boolean readOnly = roV != null && roV.boolVal;
                boolean walMode = walV == null || walV.boolVal;
                SQLiteDatabase db;
                if (":memory:".equals(dbName)) {
                    db = SQLiteDatabase.create(null);
                } else {
                    if (context == null) { cb.reject(ERR_UNAVAILABLE, "Android Context unavailable"); return; }
                    File dbFile = context.getDatabasePath(dbName);
                    File parent = dbFile.getParentFile();
                    if (parent != null && !parent.exists()) parent.mkdirs();
                    int flags = readOnly ? SQLiteDatabase.OPEN_READONLY
                        : (SQLiteDatabase.OPEN_READWRITE | SQLiteDatabase.CREATE_IF_NECESSARY);
                    db = SQLiteDatabase.openDatabase(dbFile.getAbsolutePath(), null, flags);
                }
                db.setForeignKeyConstraintsEnabled(true);
                if (readOnly) {
                    db.execSQL("PRAGMA query_only = ON;");
                } else if (walMode && !":memory:".equals(dbName)) {
                    db.enableWriteAheadLogging();
                }
                String hid = "android-db-" + dbSeq.incrementAndGet();
                openDbs.put(hid, new DbEntry(db, readOnly));
                cb.resolve("{\"handleId\":" + jsonEscape(hid) + "}");
                return;
            }
            String hid = root.getString("handleId");
            if (closeWv > 0) {
                if (hid == null || hid.isEmpty()) { cb.reject(ERR_INVALID_ARGS, "invalid handleId"); return; }
                DbEntry removed = openDbs.remove(hid);
                if (removed != null) removed.db.close();
                cb.resolve("1");
                return;
            }
            DbEntry entry = (hid != null && !hid.isEmpty()) ? openDbs.get(hid) : null;
            if (entry == null) { cb.reject(ERR_UNAVAILABLE, "unknown sqlite handleId"); return; }
            SQLiteDatabase db = entry.db;

            if (queryWv > 0) {
                String sql = root.getString("sql");
                validateSqlText(sql);
                List<BoundParam> params = decodeParamsChecked(root.get("params"), queryWv);
                if (entry.readOnly && !isReadOnlySafeQuerySql(sql)) {
                    throw new PluginError(ERR_RUNTIME, "readOnly handle rejected non-readonly or unsafe query SQL");
                }
                SQLiteDatabase.CursorFactory factory = (sqLiteDatabase, masterQuery, editTable, query) -> {
                    bindProgramParams(query, params);
                    return new SQLiteCursor(masterQuery, editTable, query);
                };
                try (Cursor c = db.rawQueryWithFactory(factory, sql, null, null)) {
                    int n = c.getColumnCount();
                    StringBuilder out = new StringBuilder("{\"columns\":[");
                    for (int i = 0; i < n; i++) {
                        if (i > 0) out.append(',');
                        out.append(jsonEscape(c.getColumnName(i)));
                    }
                    out.append("],\"rows\":[");
                    boolean firstRow = true;
                    while (c.moveToNext()) {
                        if (!firstRow) out.append(',');
                        firstRow = false;
                        out.append('[');
                        for (int i = 0; i < n; i++) {
                            if (i > 0) out.append(',');
                            int type = c.getType(i);
                            if (type == Cursor.FIELD_TYPE_INTEGER) {
                                long iv = c.getLong(i);
                                if (queryWv == 1) {
                                    // Native Android preserves exact signed 64-bit on V1 (v1IntegerDomain = "int64").
                                    out.append("{\"t\":\"int\",\"v\":").append(iv).append('}');
                                } else {
                                    out.append("{\"t\":\"int64\",\"v\":\"").append(iv).append("\"}");
                                }
                            } else if (type == Cursor.FIELD_TYPE_FLOAT) {
                                double dv = c.getDouble(i);
                                if (!Double.isFinite(dv)) {
                                    throw new PluginError(ERR_RUNTIME, "SQLite returned non-finite REAL value unrepresentable in JSON");
                                }
                                double norm = (dv == 0.0) ? 0.0 : dv;
                                out.append("{\"t\":\"real\",\"v\":").append(norm).append('}');
                            } else if (type == Cursor.FIELD_TYPE_STRING) {
                                out.append("{\"t\":\"text\",\"v\":").append(jsonEscape(c.getString(i))).append('}');
                            } else if (type == Cursor.FIELD_TYPE_BLOB) {
                                byte[] blob = c.getBlob(i);
                                String b64 = (blob != null && blob.length > 0) ? Base64.encodeToString(blob, Base64.NO_WRAP) : "";
                                out.append("{\"t\":\"blob\",\"v\":").append(jsonEscape(b64)).append('}');
                            } else {
                                out.append("{\"t\":\"null\"}");
                            }
                        }
                        out.append(']');
                    }
                    out.append("]}");
                    cb.resolve(out.toString());
                }
                return;
            }

            if (execWv > 0) {
                String sql = root.getString("sql");
                validateSqlText(sql);
                List<BoundParam> params = decodeParamsChecked(root.get("params"), execWv);
                if (entry.readOnly) {
                    throw new PluginError(ERR_RUNTIME, "attempt to execute write on readOnly sqlite handle");
                }
                String res = execOneChecked(db, sql, params, execWv);
                cb.resolve(res);
                return;
            }

            if (txWv > 0) {
                JVal stmtsVal = root.get("statements");
                if (stmtsVal == null || stmtsVal.kind != JVal.Kind.ARR || stmtsVal.arr.size() > MAX_TX_STATEMENTS) {
                    throw new PluginError(ERR_INVALID_ARGS, "invalid statements array");
                }
                if (entry.readOnly) {
                    throw new PluginError(ERR_RUNTIME, "attempt to execute transaction on readOnly sqlite handle");
                }
                // Pre-validate ALL statements and params BEFORE opening transaction.
                List<String> sqls = new ArrayList<>(stmtsVal.arr.size());
                List<List<BoundParam>> paramLists = new ArrayList<>(stmtsVal.arr.size());
                for (int i = 0; i < stmtsVal.arr.size(); i++) {
                    JVal st = stmtsVal.arr.get(i);
                    if (st == null || st.kind != JVal.Kind.OBJ) {
                        throw new PluginError(ERR_INVALID_ARGS, "statement " + i + " must be an object");
                    }
                    String sql = st.getString("sql");
                    validateSqlText(sql);
                    List<BoundParam> params = decodeParamsChecked(st.get("params"), txWv);
                    sqls.add(sql);
                    paramLists.add(params);
                }
                StringBuilder out = new StringBuilder("{\"results\":[");
                db.beginTransactionNonExclusive();
                boolean markedSuccessful = false;
                String responseJson = null;
                try {
                    for (int i = 0; i < sqls.size(); i++) {
                        if (i > 0) out.append(',');
                        out.append(execInActiveTx(db, sqls.get(i), paramLists.get(i), txWv));
                    }
                    out.append("]}");
                    responseJson = out.toString();
                    db.setTransactionSuccessful();
                    markedSuccessful = true;
                } finally {
                    try {
                        db.endTransaction();
                    } catch (RuntimeException endErr) {
                        if (markedSuccessful) {
                            throw new PluginError(
                                ERR_RUNTIME,
                                "EFFECT_OUTCOME_UNKNOWN: COMMIT via endTransaction failed: " + endErr.getMessage()
                            );
                        }
                        throw new PluginError(
                            ERR_RUNTIME,
                            "EFFECT_OUTCOME_UNKNOWN: ROLLBACK via endTransaction failed: " + endErr.getMessage()
                        );
                    }
                }
                cb.resolve(responseJson);
                return;
            }

            if (migWv > 0) {
                JVal migsVal = root.get("migrations");
                if (migsVal == null || migsVal.kind != JVal.Kind.ARR || migsVal.arr.size() > MAX_MIGRATIONS) {
                    throw new PluginError(ERR_INVALID_ARGS, "invalid migrations array");
                }
                if (entry.readOnly) {
                    throw new PluginError(ERR_RUNTIME, "attempt to run migrations on readOnly sqlite handle");
                }
                // Pre-validate migration plan before executing anything.
                List<Integer> versions = new ArrayList<>(migsVal.arr.size());
                List<List<String>> migSqls = new ArrayList<>(migsVal.arr.size());
                long lastVer = 0;
                for (JVal m : migsVal.arr) {
                    if (m == null || m.kind != JVal.Kind.OBJ) {
                        throw new PluginError(ERR_INVALID_ARGS, "migration must be an object");
                    }
                    JVal vv = m.get("version");
                    Long v64 = (vv != null && vv.kind == JVal.Kind.NUM) ? parseCanonicalInt64(vv.strOrNum) : null;
                    if (v64 == null || v64 <= 0 || v64 > MAX_MIGRATION_VERSION || v64 <= lastVer) {
                        throw new PluginError(ERR_INVALID_ARGS, "migration versions must be strictly ascending integers in 1..2147483647");
                    }
                    JVal nameVal = m.get("name");
                    if (nameVal != null) {
                        if (nameVal.kind != JVal.Kind.STR) {
                            throw new PluginError(ERR_INVALID_ARGS, "migration name must be a string");
                        }
                        if (migWv >= 2 && nameVal.strOrNum.isEmpty()) {
                            throw new PluginError(ERR_INVALID_ARGS, "migration name must be non-empty on v2");
                        }
                    } else if (migWv >= 2) {
                        throw new PluginError(ERR_INVALID_ARGS, "migration name is required on v2");
                    }
                    lastVer = v64;
                    JVal sts = m.get("statements");
                    if (sts == null || sts.kind != JVal.Kind.ARR || sts.arr.isEmpty()) {
                        throw new PluginError(ERR_INVALID_ARGS, "migration statements must be non-empty array");
                    }
                    List<String> list = new ArrayList<>(sts.arr.size());
                    for (JVal sv : sts.arr) {
                        if (sv == null || sv.kind != JVal.Kind.STR) {
                            throw new PluginError(ERR_INVALID_ARGS, "migration statement must be string");
                        }
                        validateSqlText(sv.strOrNum);
                        list.add(sv.strOrNum);
                    }
                    versions.add(v64.intValue());
                    migSqls.add(list);
                }
                int prev = db.getVersion();
                int current = prev;
                List<Integer> applied = new ArrayList<>();
                for (int i = 0; i < versions.size(); i++) {
                    int v = versions.get(i);
                    if (v <= current) continue;
                    db.beginTransaction();
                    boolean markedSuccessful = false;
                    try {
                        for (String sql : migSqls.get(i)) {
                            db.execSQL(sql);
                        }
                        db.setVersion(v);
                        db.setTransactionSuccessful();
                        markedSuccessful = true;
                        current = v;
                        applied.add(v);
                    } finally {
                        try {
                            db.endTransaction();
                        } catch (RuntimeException endErr) {
                            if (markedSuccessful) {
                                throw new PluginError(
                                    ERR_RUNTIME,
                                    "EFFECT_OUTCOME_UNKNOWN: migration COMMIT failed: " + endErr.getMessage()
                                );
                            }
                            throw new PluginError(
                                ERR_RUNTIME,
                                "EFFECT_OUTCOME_UNKNOWN: migration ROLLBACK failed: " + endErr.getMessage()
                            );
                        }
                    }
                }
                StringBuilder out = new StringBuilder();
                out.append("{\"previousVersion\":").append(prev)
                    .append(",\"currentVersion\":").append(current)
                    .append(",\"appliedVersions\":[");
                for (int i = 0; i < applied.size(); i++) {
                    if (i > 0) out.append(',');
                    out.append(applied.get(i));
                }
                out.append("]}");
                cb.resolve(out.toString());
                return;
            }
            cb.reject(ERR_NOT_IMPLEMENTED, "unknown sqlite method: " + method);
        } catch (PluginError e) {
            cb.reject(e.code, e.getMessage());
        } catch (Exception e) {
            cb.reject(ERR_RUNTIME, String.valueOf(e.getMessage()));
        }
    }

    private static String execInActiveTx(SQLiteDatabase db, String sql, List<BoundParam> params, int wireVersion) throws PluginError {
        try (SQLiteStatement stmt = db.compileStatement(sql)) {
            bindProgramParams(stmt, params);
            stmt.execute();
        }
        long changes = 0L;
        long rowId = 0L;
        try (Cursor c = db.rawQuery("SELECT changes(), last_insert_rowid()", null)) {
            if (c.moveToFirst()) {
                changes = c.getLong(0);
                rowId = c.getLong(1);
            }
        }
        return formatExecResultJson(wireVersion, changes, rowId);
    }

    private static String execOneChecked(SQLiteDatabase db, String sql, List<BoundParam> params, int wireVersion) throws PluginError {
        if (db.inTransaction()) {
            return execInActiveTx(db, sql, params, wireVersion);
        }
        if (isTransactionForbiddenSql(sql)) {
            try (SQLiteStatement stmt = db.compileStatement(sql)) {
                bindProgramParams(stmt, params);
                stmt.execute();
            }
            return formatExecResultJson(wireVersion, 0L, 0L);
        }
        // Wrap single-statement DML in a transaction so changes()/last_insert_rowid() execute on the
        // exact same connection AND formatting errors roll back cleanly without partial commit.
        String result;
        db.beginTransactionNonExclusive();
        boolean markedSuccessful = false;
        try {
            result = execInActiveTx(db, sql, params, wireVersion);
            db.setTransactionSuccessful();
            markedSuccessful = true;
        } finally {
            try {
                db.endTransaction();
            } catch (RuntimeException endErr) {
                if (markedSuccessful) {
                    throw new PluginError(
                        ERR_RUNTIME,
                        "EFFECT_OUTCOME_UNKNOWN: exec COMMIT failed: " + endErr.getMessage()
                    );
                }
                throw new PluginError(
                    ERR_RUNTIME,
                    "EFFECT_OUTCOME_UNKNOWN: exec ROLLBACK failed: " + endErr.getMessage()
                );
            }
        }
        return result;
    }
}
