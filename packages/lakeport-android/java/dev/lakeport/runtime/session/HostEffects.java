package dev.lakeport.runtime.session;

import dev.lakeport.runtime.LakeportSession;
import dev.lakeport.runtime.Wire2;
import dev.lakeport.runtime.plugin.LakeportPlugin;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginErrorCode;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.math.BigInteger;
import java.net.HttpURLConnection;
import java.net.ProtocolException;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharsetDecoder;
import java.nio.charset.CoderResult;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Typed Host Effects runtime ({@code moduleEpoch = 1}, {@code NAMED_EFFECT_RESPONSE = 5}).
 *
 * <p>Uses the canonical LakeportEffects request and response tuple protocol.
 */
public final class HostEffects {
    private HostEffects() {}

    public static final int NAMED_EFFECT_RESPONSE = 5;
    public static final int EFFECT_RESPONSE_ID = 5;
    public static final BigInteger MODULE_EPOCH = BigInteger.ONE;

    public static final int OP_HTTP_FETCH = 1;
    public static final int OP_KV_GET = 2;
    public static final int OP_KV_SET = 3;
    public static final int OP_KV_DELETE = 4;
    public static final int OP_SLEEP_MS = 5;
    public static final int OP_CLIPBOARD_WRITE = 7;
    public static final int OP_HAPTICS = 8;

    /* Canonical LakeportEffects 4-tuple outbound wire tags (1..18) */
    public static final int TUPLE_OP_HTTP_GET = 1;
    public static final int TUPLE_OP_HTTP_POST = 2;
    public static final int TUPLE_OP_KV_GET = 3;
    public static final int TUPLE_OP_KV_SET = 4;
    public static final int TUPLE_OP_KV_DELETE = 5;
    public static final int TUPLE_OP_SLEEP_MS = 6;
    public static final int TUPLE_OP_CLIPBOARD_WRITE = 7;
    public static final int TUPLE_OP_HAPTIC = 8;
    public static final int TUPLE_OP_WS_CONNECT = 9;
    public static final int TUPLE_OP_WS_SEND = 10;
    public static final int TUPLE_OP_WS_CLOSE = 11;
    public static final int TUPLE_OP_HTTP_REQUEST = 12;
    public static final int TUPLE_OP_HTTP_STREAM = 13;
    public static final int TUPLE_OP_HTTP_CANCEL = 14;
    public static final int TUPLE_OP_WS_SEND_BYTES = 15;
    public static final int TUPLE_OP_PLUGIN_INVOKE = 16;
    public static final int TUPLE_OP_PLUGIN_SUBSCRIBE = 17;
    public static final int TUPLE_OP_PLUGIN_UNSUBSCRIBE = 18;

    /* Canonical LakeportEffects 4-tuple inbound wire tags (1..18) */
    public static final int TUPLE_RESP_HTTP_RESULT = 1;
    public static final int TUPLE_RESP_KV_VALUE = 2;
    public static final int TUPLE_RESP_KV_ACK = 3;
    public static final int TUPLE_RESP_TIMER_FIRED = 4;
    public static final int TUPLE_RESP_CLIPBOARD_ACK = 5;
    public static final int TUPLE_RESP_HAPTIC_ACK = 6;
    public static final int TUPLE_RESP_WS_OPENED = 7;
    public static final int TUPLE_RESP_WS_MESSAGE = 8;
    public static final int TUPLE_RESP_WS_SENT = 9;
    public static final int TUPLE_RESP_WS_CLOSED = 10;
    public static final int TUPLE_RESP_HTTP_RESPONSE = 11;
    public static final int TUPLE_RESP_HTTP_STREAM_CHUNK = 12;
    public static final int TUPLE_RESP_HTTP_STREAM_END = 13;
    public static final int TUPLE_RESP_HTTP_CANCELLED = 14;
    public static final int TUPLE_RESP_WS_BINARY = 15;
    public static final int TUPLE_RESP_PLUGIN_RESULT = 16;
    public static final int TUPLE_RESP_PLUGIN_ERROR = 17;
    public static final int TUPLE_RESP_PLUGIN_EVENT = 18;

    public static final int HAPTIC_LIGHT = 0;
    public static final int HAPTIC_MEDIUM = 1;
    public static final int HAPTIC_HEAVY = 2;
    public static final int HAPTIC_SUCCESS = 3;
    public static final int HAPTIC_WARNING = 4;
    public static final int HAPTIC_ERROR = 5;

    public static final int HTTP_TIMEOUT_MS = 10_000;

    /* ------------------------------ Canonical WirePack ------------------------------ */

    /**
     * Canonical bijective ASCII-escaped field and HTTP header wire packing matching
     * {@code LakeportEffects.WirePack}: {@code \} -> {@code \\}, {@code |} -> {@code \p},
     * terminated by unescaped {@code |}.
     */
    public static final class WirePack {
        private WirePack() {}

        public static String escSeg(String s) {
            String src = s != null ? s : "";
            StringBuilder sb = new StringBuilder(src.length() + 4);
            for (int i = 0; i < src.length(); i++) {
                char c = src.charAt(i);
                if (c == '\\') {
                    sb.append("\\\\");
                } else if (c == '|') {
                    sb.append("\\p");
                } else {
                    sb.append(c);
                }
            }
            sb.append('|');
            return sb.toString();
        }

        static String unescSegAt(String s, int start, int[] nextPos) {
            if (s == null || start >= s.length()) return null;
            StringBuilder out = new StringBuilder();
            int n = s.length();
            int i = start;
            while (i < n) {
                char c = s.charAt(i);
                if (c == '|') {
                    nextPos[0] = i + 1;
                    return out.toString();
                }
                if (c == '\\') {
                    if (i + 1 >= n) return null;
                    char esc = s.charAt(i + 1);
                    if (esc == '\\') {
                        out.append('\\');
                    } else if (esc == 'p') {
                        out.append('|');
                    } else {
                        return null;
                    }
                    i += 2;
                } else {
                    out.append(c);
                    i++;
                }
            }
            return null;
        }

        /** Splits off one {@code |}-terminated segment into {@code {decoded, rest}}, or {@code null} if malformed. */
        public static String[] unescSeg(String s) {
            if (s == null) return null;
            int[] next = new int[1];
            String first = unescSegAt(s, 0, next);
            if (first == null) return null;
            return new String[] { first, s.substring(next[0]) };
        }

        public static String packPair(String a, String b) {
            return escSeg(a != null ? a : "") + (b != null ? b : "");
        }

        public static String[] unpackPair(String s) {
            return unescSeg(s);
        }

        public static String encodeHeaders(List<String[]> headers) {
            if (headers == null || headers.isEmpty()) return "";
            StringBuilder sb = new StringBuilder();
            for (String[] kv : headers) {
                if (kv == null || kv.length < 2) continue;
                sb.append(escSeg(kv[0] != null ? kv[0] : ""));
                sb.append(escSeg(kv[1] != null ? kv[1] : ""));
            }
            return sb.toString();
        }

        public static List<String[]> decodeHeaders(String s) {
            if (s == null) return null;
            if (s.isEmpty()) return Collections.emptyList();
            List<String[]> out = new ArrayList<String[]>();
            int[] next = new int[1];
            int pos = 0;
            int n = s.length();
            while (pos < n) {
                String k = unescSegAt(s, pos, next);
                if (k == null) return null;
                String v = unescSegAt(s, next[0], next);
                if (v == null) return null;
                out.add(new String[] { k, v });
                pos = next[0];
            }
            return out;
        }
    }

    /* ------------------------------ Pure-Java RFC 4648 Base64 (minSdk 24 safe) ------------------------------ */

    private static final String B64_ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    private static final int[] B64_INV = new int[128];
    static {
        for (int i = 0; i < B64_INV.length; i++) B64_INV[i] = -1;
        for (int i = 0; i < B64_ALPHA.length(); i++) B64_INV[B64_ALPHA.charAt(i)] = i;
    }

    public static String base64Encode(byte[] src) {
        if (src == null || src.length == 0) return "";
        StringBuilder sb = new StringBuilder(((src.length + 2) / 3) * 4);
        for (int i = 0; i < src.length; i += 3) {
            int b0 = src[i] & 0xFF;
            int b1 = (i + 1 < src.length) ? (src[i + 1] & 0xFF) : 0;
            int b2 = (i + 2 < src.length) ? (src[i + 2] & 0xFF) : 0;
            int v = (b0 << 16) | (b1 << 8) | b2;
            sb.append(B64_ALPHA.charAt((v >>> 18) & 0x3F));
            sb.append(B64_ALPHA.charAt((v >>> 12) & 0x3F));
            sb.append(i + 1 < src.length ? B64_ALPHA.charAt((v >>> 6) & 0x3F) : '=');
            sb.append(i + 2 < src.length ? B64_ALPHA.charAt(v & 0x3F) : '=');
        }
        return sb.toString();
    }

    /** Decodes RFC 4648 Base64 into raw bytes, or returns {@code null} on malformed input. */
    public static byte[] base64Decode(String s) {
        if (s == null) return null;
        int n = s.length();
        int[] quad = new int[4];
        int qLen = 0;
        int pad = 0;
        ByteArrayOutputStream out = new ByteArrayOutputStream((n * 3) / 4);
        for (int i = 0; i < n; i++) {
            char c = s.charAt(i);
            if (c == ' ' || c == '\n' || c == '\r' || c == '\t') continue;
            if (c == '=') {
                pad++;
                if (pad > 2 || qLen < 2) return null;
                quad[qLen++] = 0;
            } else {
                if (pad > 0 || c >= 128) return null;
                int v = B64_INV[c];
                if (v < 0) return null;
                quad[qLen++] = v;
            }
            if (qLen == 4) {
                int bits = (quad[0] << 18) | (quad[1] << 12) | (quad[2] << 6) | quad[3];
                out.write((bits >>> 16) & 0xFF);
                if (pad < 2) out.write((bits >>> 8) & 0xFF);
                if (pad < 1) out.write(bits & 0xFF);
                qLen = 0;
                if (pad > 0) {
                    for (int j = i + 1; j < n; j++) {
                        char trailing = s.charAt(j);
                        if (trailing != ' ' && trailing != '\n' && trailing != '\r' && trailing != '\t') return null;
                    }
                    break;
                }
            }
        }
        if (qLen == 1) return null;
        if (qLen == 2) {
            int bits = (quad[0] << 18) | (quad[1] << 12);
            out.write((bits >>> 16) & 0xFF);
        } else if (qLen == 3) {
            int bits = (quad[0] << 18) | (quad[1] << 12) | (quad[2] << 6);
            out.write((bits >>> 16) & 0xFF);
            out.write((bits >>> 8) & 0xFF);
        }
        return out.toByteArray();
    }

    /* ------------------------------ Request / Response Models ------------------------------ */

    /** Decoded moduleEpoch=1 host effect request. */
    public static final class Request {
        public final long reqId;
        public final int opTag;
        public final String method;
        public final String url;
        public final String body;
        public final String key;
        public final String value;
        public final long sleepMs;
        public final int hapticStyle;
        public final List<String[]> headers;
        public final long targetId;

        Request(long reqId, int opTag, String method, String url, String body,
                String key, String value, long sleepMs, int hapticStyle) {
            this(reqId, opTag, method, url, body, key, value, sleepMs, hapticStyle, Collections.<String[]>emptyList(), 0L);
        }

        Request(long reqId, int opTag, String method, String url, String body,
                String key, String value, long sleepMs, int hapticStyle,
                List<String[]> headers, long targetId) {
            this.reqId = reqId;
            this.opTag = opTag;
            this.method = method;
            this.url = url;
            this.body = body;
            this.key = key;
            this.value = value;
            this.sleepMs = sleepMs;
            this.hapticStyle = hapticStyle;
            this.headers = headers != null ? Collections.unmodifiableList(headers) : Collections.<String[]>emptyList();
            this.targetId = targetId;
        }

        /**
         * True when this effect is safe to cancel cooperatively on HMR cutover without
         * risking half-committed local or remote mutations. Timers, KV reads, read-only
         * HTTP ({@code GET}/{@code HEAD}/{@code OPTIONS}), and explicit HTTP cancel
         * signals are cancelable; local writes, remote HTTP writes, WebSockets, and
         * native plugins require quiescence before behavior HMR.
         */
        public boolean isCancelableForHmr() {
            switch (opTag) {
                case OP_SLEEP_MS:
                case OP_KV_GET:
                case TUPLE_OP_HTTP_CANCEL:
                    return true;
                case OP_HTTP_FETCH:
                case TUPLE_OP_HTTP_REQUEST:
                case TUPLE_OP_HTTP_STREAM:
                    return isSafeReadHttpMethod(method);
                default:
                    return false;
            }
        }

        /** Human-readable HMR policy category for diagnostics and refusal messages. */
        public String hmrCategory() {
            switch (opTag) {
                case OP_SLEEP_MS:
                    return "timer";
                case OP_KV_GET:
                    return "local KV read";
                case OP_KV_SET:
                    return "local KV write (set)";
                case OP_KV_DELETE:
                    return "local KV write (delete)";
                case OP_CLIPBOARD_WRITE:
                    return "clipboard write";
                case OP_HAPTICS:
                    return "haptic effect";
                case OP_HTTP_FETCH:
                case TUPLE_OP_HTTP_REQUEST:
                case TUPLE_OP_HTTP_STREAM: {
                    String m = normalizedHttpMethod(method);
                    return isSafeReadHttpMethod(m) ? ("read-only HTTP " + m) : ("remote HTTP write (" + m + ")");
                }
                case TUPLE_OP_HTTP_CANCEL:
                    return "HTTP cancel";
                case TUPLE_OP_WS_CONNECT:
                case TUPLE_OP_WS_SEND:
                case TUPLE_OP_WS_SEND_BYTES:
                case TUPLE_OP_WS_CLOSE:
                    return "WebSocket effect";
                case TUPLE_OP_PLUGIN_INVOKE:
                    return "plugin invocation";
                case TUPLE_OP_PLUGIN_SUBSCRIBE:
                case TUPLE_OP_PLUGIN_UNSUBSCRIBE:
                    return "plugin subscription";
                default:
                    return "effect op " + opTag;
            }
        }
    }

    public static String normalizedHttpMethod(String method) {
        return (method == null || method.trim().isEmpty()) ? "GET" : method.trim().toUpperCase(Locale.ROOT);
    }

    public static boolean isSafeReadHttpMethod(String method) {
        String m = normalizedHttpMethod(method);
        return "GET".equals(m) || "HEAD".equals(m) || "OPTIONS".equals(m);
    }

    /** Decoded canonical LakeportEffects 4-tuple response `(respTag, reqId, statusOrFound, payload)`. */
    public static final class TupleResponse {
        public final int respTag;
        public final long reqId;
        public final int statusOrFound;
        public final String payload;

        TupleResponse(int respTag, long reqId, int statusOrFound, String payload) {
            this.respTag = respTag;
            this.reqId = reqId;
            this.statusOrFound = statusOrFound;
            this.payload = payload;
        }
    }

    /** Explicit host adapter. Success means API acceptance, not proof of future durability or hardware behavior. */
    public interface Platform {
        String kvGet(String key);
        void kvSet(String key, String value);
        void kvDelete(String key);
        void clipboardWrite(String text);
        void haptics(int style);
        default Object appContext() { return null; }
    }

    /** Explicit platform refusal; tags match EffectError. */
    public static final class PlatformFailure extends RuntimeException {
        public final int errorTag;
        public PlatformFailure(int errorTag, String message) {
            super(message);
            if (errorTag < 1 || errorTag > 4) throw new IllegalArgumentException("errorTag");
            this.errorTag = errorTag;
        }
    }

    public static int platformErrorTag(Throwable failure) {
        if (failure instanceof PlatformFailure) return ((PlatformFailure) failure).errorTag;
        if (failure instanceof SecurityException) return 2;
        if (failure instanceof UnsupportedOperationException) return 1;
        return 4;
    }

    private static Platform requirePlatform(Platform platform) {
        if (platform == null) throw new PlatformFailure(1, "platform provider unavailable");
        return platform;
    }

    /** Headless / JVM in-memory Platform implementation. */
    public static final class InMemoryPlatform implements Platform {
        private final Map<String, String> kv = new ConcurrentHashMap<String, String>();
        private final AtomicReference<String> clipboard = new AtomicReference<String>(null);
        private final AtomicInteger lastHaptic = new AtomicInteger(-1);
        private final AtomicInteger hapticCount = new AtomicInteger(0);

        @Override
        public String kvGet(String key) { return key == null ? null : kv.get(key); }

        @Override
        public void kvSet(String key, String value) {
            if (key != null && value != null) kv.put(key, value);
        }

        @Override
        public void kvDelete(String key) {
            if (key != null) kv.remove(key);
        }

        @Override
        public void clipboardWrite(String text) { clipboard.set(text == null ? "" : text); }

        @Override
        public void haptics(int style) {
            lastHaptic.set(style);
            hapticCount.incrementAndGet();
        }

        public int lastHapticStyle() { return lastHaptic.get(); }
        public int hapticCount() { return hapticCount.get(); }
        public Map<String, String> snapshotKv() { return kv; }
    }

    private static long checkU63(BigInteger n, String field) {
        if (n == null || n.signum() < 0 || n.bitLength() > 63) {
            throw new IllegalArgumentException(field + " out of range");
        }
        return n.longValue();
    }

    public static Request tryDecodeRequest(byte[] bytes) {
        if (bytes == null) return null;
        final Wire2.DataPayload p;
        try {
            p = Wire2.decodeDataPayload(bytes, Wire2.EFFECT_LIMIT_MAX_BYTES);
        } catch (Wire2.Wire2Error e) {
            return null;
        }
        if (!MODULE_EPOCH.equals(p.moduleEpoch)) {
            return null;
        }
        return decodeEpoch1Payload(p);
    }

    private static long parseStrictDecimalNat(String s, String field) {
        if (s == null || s.isEmpty()) {
            throw new IllegalArgumentException(field + " must be non-empty ASCII digits");
        }
        BigInteger acc = BigInteger.ZERO;
        BigInteger ten = BigInteger.TEN;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c < '0' || c > '9') {
                throw new IllegalArgumentException(field + " contains non-digit: " + s);
            }
            acc = acc.multiply(ten).add(BigInteger.valueOf(c - '0'));
        }
        return checkU63(acc, field);
    }

    private static boolean isValidHttpMethod(String m) {
        return "GET".equals(m) || "POST".equals(m) || "PUT".equals(m) || "PATCH".equals(m)
                || "DELETE".equals(m) || "HEAD".equals(m) || "OPTIONS".equals(m);
    }

    private static int parseHapticStyleString(String s) {
        if ("light".equals(s)) return HAPTIC_LIGHT;
        if ("medium".equals(s)) return HAPTIC_MEDIUM;
        if ("heavy".equals(s)) return HAPTIC_HEAVY;
        if ("success".equals(s)) return HAPTIC_SUCCESS;
        if ("warning".equals(s)) return HAPTIC_WARNING;
        if ("error".equals(s)) return HAPTIC_ERROR;
        throw new IllegalArgumentException("invalid haptic style string: " + s);
    }

    public static String hapticStyleToString(int style) {
        switch (style) {
            case HAPTIC_LIGHT: return "light";
            case HAPTIC_MEDIUM: return "medium";
            case HAPTIC_HEAVY: return "heavy";
            case HAPTIC_SUCCESS: return "success";
            case HAPTIC_WARNING: return "warning";
            case HAPTIC_ERROR: return "error";
            default: throw new IllegalArgumentException("invalid haptic style tag: " + style);
        }
    }

    public static Request decodeEpoch1Payload(Wire2.DataPayload p) {
        if (p == null || !MODULE_EPOCH.equals(p.moduleEpoch)) {
            throw new IllegalArgumentException("expected moduleEpoch == 1");
        }
        if (!"prod".equals(p.code.tag) || !"nat".equals(p.code.a.tag)
                || !"prod".equals(p.code.b.tag) || !"nat".equals(p.code.b.a.tag)) {
            throw new IllegalArgumentException("invalid HostEffects request code");
        }
        Wire2.Code argCode = p.code.b.b;
        if (!"pair".equals(p.term.tag) || !"nat".equals(p.term.a.tag)
                || !"pair".equals(p.term.b.tag) || !"nat".equals(p.term.b.a.tag)) {
            throw new IllegalArgumentException("invalid HostEffects request term");
        }
        long firstNat = checkU63(p.term.a.n, "firstNat");
        long secondNat = checkU63(p.term.b.a.n, "secondNat");
        Wire2.Term arg = p.term.b.b;

        // Canonical LakeportEffects 4-tuple wire contract:
        // code = prod(nat, prod(nat, prod(string, string))), term = (opTag, (reqId, (arg1, arg2))) with opTag in 1..18.
        if (argCode.eq(Wire2.Code.prod(Wire2.Code.STRING, Wire2.Code.STRING))
                && firstNat >= 1L && firstNat <= 18L) {
            if (!"pair".equals(arg.tag) || !"string".equals(arg.a.tag) || !"string".equals(arg.b.tag)) {
                throw new IllegalArgumentException("invalid LakeportEffects 4-tuple string pair");
            }
            String arg1 = arg.a.s != null ? arg.a.s : "";
            String arg2 = arg.b.s != null ? arg.b.s : "";
            {
                int tupleOp = (int) firstNat;
                long reqId = secondNat;
                switch (tupleOp) {
                    case TUPLE_OP_HTTP_GET:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("httpGet arg2 must be empty");
                        return new Request(reqId, OP_HTTP_FETCH, "GET", arg1, "", null, null, 0L, 0);
                    case TUPLE_OP_HTTP_POST:
                        return new Request(reqId, OP_HTTP_FETCH, "POST", arg1, arg2, null, null, 0L, 0);
                    case TUPLE_OP_KV_GET:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("kvGet arg2 must be empty");
                        return new Request(reqId, OP_KV_GET, null, null, null, arg1, null, 0L, 0);
                    case TUPLE_OP_KV_SET:
                        return new Request(reqId, OP_KV_SET, null, null, null, arg1, arg2, 0L, 0);
                    case TUPLE_OP_KV_DELETE:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("kvDelete arg2 must be empty");
                        return new Request(reqId, OP_KV_DELETE, null, null, null, arg1, null, 0L, 0);
                    case TUPLE_OP_SLEEP_MS:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("sleepMs arg2 must be empty");
                        long ms = parseStrictDecimalNat(arg1, "sleepMs");
                        return new Request(reqId, OP_SLEEP_MS, null, null, null, null, null, ms, 0);
                    case TUPLE_OP_CLIPBOARD_WRITE:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("clipboardWrite arg2 must be empty");
                        return new Request(reqId, OP_CLIPBOARD_WRITE, null, null, null, null, arg1, 0L, 0);
                    case TUPLE_OP_HAPTIC:
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("haptic arg2 must be empty");
                        int style = parseHapticStyleString(arg1);
                        return new Request(reqId, OP_HAPTICS, null, null, null, null, null, 0L, style);
                    case TUPLE_OP_WS_CONNECT:
                        return new Request(reqId, tupleOp, null, arg1, arg2, null, null, 0L, 0);
                    case TUPLE_OP_WS_SEND:
                    case TUPLE_OP_WS_CLOSE:
                    case TUPLE_OP_WS_SEND_BYTES: {
                        long cid = parseStrictDecimalNat(arg1, "connId");
                        return new Request(reqId, tupleOp, null, arg1, arg2, null, null, 0L, 0,
                                Collections.<String[]>emptyList(), cid);
                    }
                    case TUPLE_OP_HTTP_REQUEST:
                    case TUPLE_OP_HTTP_STREAM: {
                        String[] p1 = WirePack.unpackPair(arg1);
                        String[] p2 = WirePack.unpackPair(arg2);
                        if (p1 == null || p2 == null) {
                            throw new IllegalArgumentException("invalid packed pair in HTTP tuple request");
                        }
                        if (!isValidHttpMethod(p1[0])) {
                            throw new IllegalArgumentException("invalid HTTP method: " + p1[0]);
                        }
                        List<String[]> hdrs = WirePack.decodeHeaders(p2[0]);
                        if (hdrs == null) {
                            throw new IllegalArgumentException("invalid encoded HTTP headers");
                        }
                        return new Request(reqId, tupleOp, p1[0], p1[1], p2[1], null, null, 0L, 0, hdrs, 0L);
                    }
                    case TUPLE_OP_HTTP_CANCEL: {
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("httpCancel arg2 must be empty");
                        long targetReqId = parseStrictDecimalNat(arg1, "targetReqId");
                        return new Request(reqId, tupleOp, null, arg1, "", null, null, 0L, 0,
                                Collections.<String[]>emptyList(), targetReqId);
                    }
                    case TUPLE_OP_PLUGIN_INVOKE:
                    case TUPLE_OP_PLUGIN_SUBSCRIBE: {
                        String[] p1 = WirePack.unpackPair(arg1);
                        if (p1 == null) {
                            throw new IllegalArgumentException("invalid plugin packed pair");
                        }
                        return new Request(reqId, tupleOp, p1[1], null, arg2, p1[0], null, 0L, 0);
                    }
                    case TUPLE_OP_PLUGIN_UNSUBSCRIBE: {
                        if (!arg2.isEmpty()) throw new IllegalArgumentException("pluginUnsubscribe arg2 must be empty");
                        long subId = parseStrictDecimalNat(arg1, "subId");
                        return new Request(reqId, tupleOp, null, arg1, "", null, null, 0L, 0,
                                Collections.<String[]>emptyList(), subId);
                    }
                    default:
                        throw new IllegalArgumentException("unsupported LakeportEffects tuple op " + tupleOp);
                }
            }
        }

        throw new IllegalArgumentException("expected canonical effect request tuple");
    }

    public static byte[] encodeTupleRequest(int tupleOpTag, long reqId, String arg1, String arg2) {
        Wire2.Code code = Wire2.Code.prod(Wire2.Code.NAT,
                Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.prod(Wire2.Code.STRING, Wire2.Code.STRING)));
        Wire2.Term term = Wire2.Term.pair(Wire2.Term.nat(tupleOpTag),
                Wire2.Term.pair(Wire2.Term.nat(reqId),
                        Wire2.Term.pair(Wire2.Term.string(arg1 != null ? arg1 : ""),
                                Wire2.Term.string(arg2 != null ? arg2 : ""))));
        return Wire2.encodeDataPayload(MODULE_EPOCH, code, term, Wire2.EFFECT_LIMIT_MAX_BYTES);
    }

    /* ------------------------------ Response encoders & decoder ------------------------------ */

    /** Encodes a canonical LakeportEffects 4-tuple inbound response `(respTag, reqId, statusOrFound, payload)`. */
    public static byte[] encodeTupleResponse(int respTag, long reqId, long statusOrFound, String payload) {
        String safe = payload != null ? payload : "";
        if (respTag < 1 || respTag > 18 || statusOrFound > Integer.MAX_VALUE)
            throw new IllegalArgumentException("effect response tag/status out of range");
        if ((respTag == 2 && (statusOrFound > 5 || (statusOrFound != 1 && !safe.isEmpty())))
                || ((respTag == 3 || respTag == 5 || respTag == 6) && statusOrFound > 4)
                || (respTag == 4 && statusOrFound != 0)
                || (respTag >= 4 && respTag <= 6 && !safe.isEmpty()))
            throw new IllegalArgumentException("noncanonical typed effect outcome");
        if (reqId < 0) throw new IllegalArgumentException("reqId outside 0..Long.MAX_VALUE");
        if (statusOrFound < 0) throw new IllegalArgumentException("negative effect response status");
        Wire2.Code respCode = Wire2.Code.prod(Wire2.Code.NAT,
                Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.STRING)));
        Wire2.Term respTerm = Wire2.Term.pair(Wire2.Term.nat(respTag),
                Wire2.Term.pair(Wire2.Term.nat(reqId),
                        Wire2.Term.pair(Wire2.Term.nat(statusOrFound), Wire2.Term.string(safe))));
        return Wire2.encodeDataPayload(MODULE_EPOCH, respCode, respTerm, Wire2.EFFECT_LIMIT_MAX_BYTES);
    }

    /** Decodes a canonical LakeportEffects 4-tuple inbound response `(respTag, reqId, statusOrFound, payload)`. */
    public static TupleResponse decodeTupleResponse(byte[] bytes) {
        Wire2.DataPayload p = Wire2.decodeDataPayload(bytes, Wire2.EFFECT_LIMIT_MAX_BYTES);
        if (!MODULE_EPOCH.equals(p.moduleEpoch)) {
            throw new IllegalArgumentException("tuple response moduleEpoch != 1");
        }
        Wire2.Code expected = Wire2.Code.prod(Wire2.Code.NAT,
                Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.prod(Wire2.Code.NAT, Wire2.Code.STRING)));
        if (!p.code.eq(expected)) {
            throw new IllegalArgumentException("invalid tuple response code");
        }
        if (!"pair".equals(p.term.tag) || !"nat".equals(p.term.a.tag)
                || !"pair".equals(p.term.b.tag) || !"nat".equals(p.term.b.a.tag)
                || !"pair".equals(p.term.b.b.tag) || !"nat".equals(p.term.b.b.a.tag)
                || !"string".equals(p.term.b.b.b.tag)) {
            throw new IllegalArgumentException("invalid tuple response term");
        }
        long rawTag = checkU63(p.term.a.n, "respTag");
        if (rawTag < 1 || rawTag > 18) throw new IllegalArgumentException("respTag out of range");
        int respTag = (int) rawTag;
        long reqId = checkU63(p.term.b.a.n, "reqId");
        long rawStatus = checkU63(p.term.b.b.a.n, "statusOrFound");
        if (rawStatus > Integer.MAX_VALUE) throw new IllegalArgumentException("status out of Java range");
        int statusOrFound = (int) rawStatus;
        String payload = p.term.b.b.b.s != null ? p.term.b.b.b.s : "";
        if (respTag < 1 || respTag > 18) {
            throw new IllegalArgumentException("invalid tuple respTag " + respTag);
        }
        if (respTag == TUPLE_RESP_KV_VALUE && (statusOrFound < 0 || statusOrFound > 5)) {
            throw new IllegalArgumentException("invalid kvValue found flag " + statusOrFound);
        }
        if (((respTag == 3 || respTag == 5 || respTag == 6) && statusOrFound > 4) || (respTag == 4 && statusOrFound != 0)) {
            throw new IllegalArgumentException("expected statusOrFound == 0 for respTag " + respTag);
        }
        if (respTag == 2 && statusOrFound != 1 && !payload.isEmpty()) throw new IllegalArgumentException("noncanonical kvValue body");
        if (respTag >= TUPLE_RESP_TIMER_FIRED && respTag <= 6 && !payload.isEmpty()) {
            throw new IllegalArgumentException("expected empty payload for respTag " + respTag);
        }
        if (respTag == TUPLE_RESP_WS_SENT && !payload.isEmpty()) {
            throw new IllegalArgumentException("expected empty payload for wsSent");
        }
        if (respTag == TUPLE_RESP_HTTP_RESPONSE) {
            String[] up = WirePack.unpackPair(payload);
            if (up == null || WirePack.decodeHeaders(up[0]) == null) {
                throw new IllegalArgumentException("invalid httpResponse packed headers/body");
            }
        }
        if (respTag == TUPLE_RESP_HTTP_CANCELLED && !payload.isEmpty()) {
            throw new IllegalArgumentException("expected empty payload for httpCancelled");
        }
        if (respTag == TUPLE_RESP_PLUGIN_RESULT && statusOrFound != 0) {
            throw new IllegalArgumentException("expected statusOrFound == 0 for pluginResult");
        }
        if (respTag == TUPLE_RESP_PLUGIN_ERROR && (statusOrFound < 0 || statusOrFound > 6)) {
            throw new IllegalArgumentException("invalid pluginError code " + statusOrFound);
        }
        return new TupleResponse(respTag, reqId, statusOrFound, payload);
    }

    /* ------------------------------ Async / Session Execution ------------------------------ */

    public interface ResponseSink {
        void onEffectResponse(int messageId, byte[] responseBytes);
    }

    static final class ActiveHttp {
        final AtomicBoolean cancelled = new AtomicBoolean(false);
        final String method;
        final boolean isWrite;
        volatile HttpURLConnection conn;
        volatile java.net.Socket rawSocket;
        volatile InputStream stream;
        volatile Future<?> future;

        ActiveHttp(String method) {
            this.method = normalizedHttpMethod(method);
            this.isWrite = !isSafeReadHttpMethod(this.method);
        }

        void cancel() {
            if (cancelled.compareAndSet(false, true)) {
                InputStream in = stream;
                if (in != null) {
                    try { in.close(); } catch (Throwable ignored) {}
                }
                java.net.Socket s = rawSocket;
                if (s != null) {
                    try { s.close(); } catch (Throwable ignored) {}
                }
                HttpURLConnection c = conn;
                if (c != null) {
                    try { c.disconnect(); } catch (Throwable ignored) {}
                }
                Future<?> f = future;
                if (f != null) {
                    f.cancel(true);
                }
            }
        }
    }

    static final class PluginSubscription {
        final AtomicBoolean active = new AtomicBoolean(true);
        volatile Runnable unsubscribe;
        long seq;

        synchronized long nextSeq() {
            return seq++;
        }

        void bind(Runnable u) {
            unsubscribe = u;
            if (!active.get() && u != null) {
                try { u.run(); } catch (Throwable ignored) {}
            }
        }

        void cancel() {
            if (active.compareAndSet(true, false)) {
                Runnable u = unsubscribe;
                if (u != null) {
                    try { u.run(); } catch (Throwable ignored) {}
                }
            }
        }
    }

    /**
     * Session-owned transports & plugin executor (HTTP fetch/request/stream/cancel, text & binary WebSockets,
     * timers, KV/clipboard/haptics, and native plugin invoke/subscribe/unsubscribe).
     */
    public static final class Executor implements AutoCloseable {
        private final Map<Long, SocketConnection> sockets = new ConcurrentHashMap<Long, SocketConnection>();
        private final Map<Long, ActiveHttp> activeHttpRequests = new ConcurrentHashMap<Long, ActiveHttp>();
        private final Set<Long> cancelledHttpIds = Collections.newSetFromMap(new ConcurrentHashMap<Long, Boolean>());
        private final Map<Long, PluginSubscription> pluginSubscriptions = new ConcurrentHashMap<Long, PluginSubscription>();
        private final Map<Long, AtomicBoolean> activePluginInvokes = new ConcurrentHashMap<Long, AtomicBoolean>();
        private final Set<AtomicBoolean> activeTimers = Collections.newSetFromMap(new ConcurrentHashMap<AtomicBoolean, Boolean>());
        private final Set<AtomicBoolean> activeLocalReads = Collections.newSetFromMap(new ConcurrentHashMap<AtomicBoolean, Boolean>());
        private final Map<AtomicBoolean, String> activeLocalWrites = new ConcurrentHashMap<AtomicBoolean, String>();
        private final LakeportPluginRegistry pluginRegistry;
        private volatile boolean stopped;

        public Executor() {
            this(LakeportPluginRegistry.getInstance());
        }

        public Executor(LakeportPluginRegistry pluginRegistry) {
            this.pluginRegistry = pluginRegistry != null ? pluginRegistry : LakeportPluginRegistry.getInstance();
        }

        /** True when any timer, local op, HTTP request, WebSocket, or plugin call/subscription is currently active. */
        public boolean hasInFlightEffects() {
            return !activeTimers.isEmpty() || !activeLocalReads.isEmpty() || !activeLocalWrites.isEmpty()
                    || !activeHttpRequests.isEmpty() || !sockets.isEmpty()
                    || !activePluginInvokes.isEmpty() || !pluginSubscriptions.isEmpty();
        }

        /**
         * Returns {@code null} when every currently in-flight effect is safe to cancel
         * cooperatively on HMR cutover (timers, local KV reads, read-only HTTP GET/HEAD/OPTIONS),
         * or a descriptive refusal reason when a non-cancelable effect requires quiescence.
         */
        public String hotReplacementBlocker() {
            if (!activeLocalWrites.isEmpty()) {
                return "pending local side effect (" + activeLocalWrites.values().iterator().next()
                        + ") requires quiescence before HMR";
            }
            for (ActiveHttp h : activeHttpRequests.values()) {
                if (h.isWrite && !h.cancelled.get()) {
                    return "in-flight remote HTTP write (" + h.method
                            + ") requires quiescence before HMR (cooperative cancellation cannot guarantee server rollback)";
                }
            }
            if (!sockets.isEmpty()) {
                return "active WebSocket connection requires quiescence before HMR";
            }
            if (!activePluginInvokes.isEmpty()) {
                return "in-flight plugin invocation requires quiescence before HMR";
            }
            if (!pluginSubscriptions.isEmpty()) {
                return "active plugin subscription requires quiescence before HMR";
            }
            return null;
        }

        private void emitTuple(LakeportSession.Scheduler scheduler, ResponseSink sink,
                int respTag, long reqId, long statusOrFound, String payload) {
            if (stopped) return;
            final byte[] bytes = encodeTupleResponse(respTag, reqId, statusOrFound, payload);
            scheduler.schedule(() -> {
                if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes);
            }, 0L);
        }

        public void execute(Request req, Platform platform, LakeportSession.Scheduler scheduler, ResponseSink sink) {
            if (stopped) return;
            final Platform pf = platform;

            if (req.opTag == OP_HTTP_FETCH) {
                executeSimpleHttp(req, scheduler, sink);
                return;
            }
            if (req.opTag >= 2 && req.opTag <= 8) {
                executeLocalOrTimer(req, pf, scheduler, sink);
                return;
            }
            switch (req.opTag) {
                case TUPLE_OP_WS_CONNECT: {
                    SocketConnection c = new SocketConnection(req.reqId, scheduler, sink);
                    synchronized (sockets) {
                        if (sockets.containsKey(req.reqId)) return;
                        if (sockets.size() >= 4) { c.finish(1013, "connection_limit"); return; }
                        sockets.put(req.reqId, c);
                    }
                    HTTP_POOL.execute(() -> c.connect(req.url, req.body));
                    return;
                }
                case TUPLE_OP_WS_SEND:
                case TUPLE_OP_WS_CLOSE:
                case TUPLE_OP_WS_SEND_BYTES: {
                    final long id = parseStrictDecimalNat(req.url, "connId");
                    final SocketConnection c = sockets.get(id);
                    if (c == null) {
                        emitTuple(scheduler, sink, TUPLE_RESP_WS_CLOSED, id, 1006, "not_open");
                        return;
                    }
                    if (req.opTag == TUPLE_OP_WS_CLOSE) { c.requestClose(req.body); return; }
                    final byte[] payload;
                    try { encodeTupleRequest(req.opTag,req.reqId,req.url,req.body); } catch (Wire2.Wire2Error tooLarge) {
                        c.finish(1009, "message_too_large"); return;
                    }
                    if (req.opTag == TUPLE_OP_WS_SEND_BYTES) {
                        payload = base64Decode(req.body);
                        String compact = req.body.replace(" ", "").replace("\t", "").replace("\r", "").replace("\n", "");
                        if (payload == null || !base64Encode(payload).equals(compact)) {
                            c.finish(1003, "invalid_base64"); return;
                        }
                    } else { payload = req.body.getBytes(StandardCharsets.UTF_8); }
                    c.write(() -> {
                        try {
                            if (c.closing.get()) return;
                            if (!c.open || c.closed.get()) { c.finish(1006, "not_open"); return; }
                            c.frame(req.opTag == TUPLE_OP_WS_SEND ? 1 : 2, payload);
                            c.emit(TUPLE_RESP_WS_SENT, req.reqId, id, "");
                        } catch (Exception e) { c.finish(1006, "io_error"); }
                    });
                    return;
                }
                case TUPLE_OP_HTTP_REQUEST:
                    executeHttpRequest(req, scheduler, sink);
                    return;
                case TUPLE_OP_HTTP_STREAM:
                    executeHttpStream(req, scheduler, sink);
                    return;
                case TUPLE_OP_HTTP_CANCEL: {
                    long targetReqId = req.targetId;
                    cancelledHttpIds.add(targetReqId);
                    ActiveHttp active = activeHttpRequests.remove(targetReqId);
                    if (active != null) {
                        active.cancel();
                    }
                    emitTuple(scheduler, sink, TUPLE_RESP_HTTP_CANCELLED, req.reqId, targetReqId, "");
                    return;
                }
                case TUPLE_OP_PLUGIN_INVOKE:
                    executePluginInvoke(req, pf, scheduler, sink);
                    return;
                case TUPLE_OP_PLUGIN_SUBSCRIBE:
                    executePluginSubscribe(req, pf, scheduler, sink);
                    return;
                case TUPLE_OP_PLUGIN_UNSUBSCRIBE: {
                    long subId = req.targetId;
                    PluginSubscription sub = pluginSubscriptions.remove(subId);
                    if (sub != null) {
                        sub.cancel();
                    }
                    emitTuple(scheduler, sink, TUPLE_RESP_PLUGIN_RESULT, req.reqId, 0L, "");
                    return;
                }
                default:
                    throw new IllegalArgumentException("unsupported opTag " + req.opTag);
            }
        }

        private void executeLocalOrTimer(final Request req, final Platform pf,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final AtomicBoolean token = new AtomicBoolean(true);
            switch (req.opTag) {
                case OP_SLEEP_MS: {
                    activeTimers.add(token);
                    long delay = Math.max(0L, req.sleepMs);
                    scheduler.schedule(() -> {
                        activeTimers.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out = encodeTupleResponse(TUPLE_RESP_TIMER_FIRED, req.reqId, 0, "");
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, delay);
                    break;
                }
                case OP_KV_GET: {
                    activeLocalReads.add(token);
                    scheduler.schedule(() -> {
                        activeLocalReads.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out;
                        try {
                            String val = requirePlatform(pf).kvGet(req.key);
                            out = val != null
                                    ? encodeTupleResponse(TUPLE_RESP_KV_VALUE, req.reqId, 1, val)
                                    : encodeTupleResponse(TUPLE_RESP_KV_VALUE, req.reqId, 0, "");
                        } catch (Throwable t) {
                            out = encodeTupleResponse(TUPLE_RESP_KV_VALUE, req.reqId, 1 + platformErrorTag(t), "");
                        }
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, 0L);
                    break;
                }
                case OP_KV_SET: {
                    activeLocalWrites.put(token, req.hmrCategory());
                    scheduler.schedule(() -> {
                        activeLocalWrites.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out;
                        String safeKey = req.key != null ? req.key : "";
                        try {
                            requirePlatform(pf).kvSet(req.key, req.value);
                            out = encodeTupleResponse(TUPLE_RESP_KV_ACK, req.reqId, 0, safeKey);
                        } catch (Throwable t) {
                            out = encodeTupleResponse(TUPLE_RESP_KV_ACK, req.reqId, platformErrorTag(t), safeKey);
                        }
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, 0L);
                    break;
                }
                case OP_KV_DELETE: {
                    activeLocalWrites.put(token, req.hmrCategory());
                    scheduler.schedule(() -> {
                        activeLocalWrites.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out;
                        String safeKey = req.key != null ? req.key : "";
                        try {
                            requirePlatform(pf).kvDelete(req.key);
                            out = encodeTupleResponse(TUPLE_RESP_KV_ACK, req.reqId, 0, safeKey);
                        } catch (Throwable t) {
                            out = encodeTupleResponse(TUPLE_RESP_KV_ACK, req.reqId, platformErrorTag(t), safeKey);
                        }
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, 0L);
                    break;
                }
                case OP_CLIPBOARD_WRITE: {
                    activeLocalWrites.put(token, req.hmrCategory());
                    scheduler.schedule(() -> {
                        activeLocalWrites.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out;
                        try {
                            requirePlatform(pf).clipboardWrite(req.value);
                            out = encodeTupleResponse(TUPLE_RESP_CLIPBOARD_ACK, req.reqId, 0, "");
                        } catch (Throwable t) {
                            out = encodeTupleResponse(TUPLE_RESP_CLIPBOARD_ACK, req.reqId, platformErrorTag(t), "");
                        }
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, 0L);
                    break;
                }
                case OP_HAPTICS: {
                    activeLocalWrites.put(token, req.hmrCategory());
                    scheduler.schedule(() -> {
                        activeLocalWrites.remove(token);
                        if (!token.compareAndSet(true, false) || stopped) return;
                        byte[] out;
                        try {
                            requirePlatform(pf).haptics(req.hapticStyle);
                            out = encodeTupleResponse(TUPLE_RESP_HAPTIC_ACK, req.reqId, 0, "");
                        } catch (Throwable t) {
                            out = encodeTupleResponse(TUPLE_RESP_HAPTIC_ACK, req.reqId, platformErrorTag(t), "");
                        }
                        if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                    }, 0L);
                    break;
                }
                default:
                    throw new IllegalArgumentException("unsupported opTag " + req.opTag);
            }
        }

        private void executeSimpleHttp(final Request req,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final ActiveHttp active = new ActiveHttp(req.method);
            if (cancelledHttpIds.remove(req.reqId)) {
                return;
            }
            activeHttpRequests.put(req.reqId, active);
            Future<?> f = HTTP_POOL.submit(() -> {
                boolean deliveryScheduled = false;
                try {
                    if (active.cancelled.get() || cancelledHttpIds.remove(req.reqId)) return;
                    HttpResult hr = performHttpTracked(req.method, req.url, req.headers, req.body,
                            true, active);
                    if (active.cancelled.get() || stopped) return;
                    byte[] payload = encodeTupleResponse(TUPLE_RESP_HTTP_RESULT, req.reqId, Math.max(0, hr.statusCode), hr.body);
                    deliveryScheduled = true;
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, payload);
                            } finally {
                                activeHttpRequests.remove(req.reqId, active);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        deliveryScheduled = false;
                        throw scheduleErr;
                    }
                } catch (Throwable t) {
                    if (active.cancelled.get() || stopped) return;
                    String msg = t.getMessage();
                    String errText = msg != null && !msg.isEmpty() ? msg : t.getClass().getSimpleName();
                    byte[] payload = encodeTupleResponse(TUPLE_RESP_HTTP_RESULT, req.reqId, 0, errText);
                    deliveryScheduled = true;
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, payload);
                            } finally {
                                activeHttpRequests.remove(req.reqId, active);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        deliveryScheduled = false;
                        throw scheduleErr;
                    }
                } finally {
                    if (!deliveryScheduled) activeHttpRequests.remove(req.reqId, active);
                }
            });
            active.future = f;
            if (cancelledHttpIds.remove(req.reqId)) {
                activeHttpRequests.remove(req.reqId, active);
                active.cancel();
            }
        }

        private void executeHttpRequest(final Request req,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final ActiveHttp active = new ActiveHttp(req.method);
            if (cancelledHttpIds.remove(req.reqId)) {
                return;
            }
            activeHttpRequests.put(req.reqId, active);
            Future<?> f = HTTP_POOL.submit(() -> {
                boolean deliveryScheduled = false;
                try {
                    if (active.cancelled.get() || cancelledHttpIds.remove(req.reqId)) return;
                    HttpResult hr = performHttpTracked(req.method, req.url, req.headers, req.body, false, active);
                    if (active.cancelled.get() || stopped) return;
                    String encodedHeaders = WirePack.encodeHeaders(hr.headers);
                    String packed = WirePack.packPair(encodedHeaders, hr.body);
                    final byte[] out = encodeTupleResponse(
                            TUPLE_RESP_HTTP_RESPONSE, req.reqId, Math.max(0, hr.statusCode), packed);
                    deliveryScheduled = true;
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                            } finally {
                                activeHttpRequests.remove(req.reqId, active);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        deliveryScheduled = false;
                        throw scheduleErr;
                    }
                } catch (Throwable t) {
                    if (active.cancelled.get() || stopped) return;
                    String msg = t.getMessage();
                    String errText = msg != null && !msg.isEmpty() ? msg : t.getClass().getSimpleName();
                    String packedErr = WirePack.packPair("", errText);
                    final byte[] out = encodeTupleResponse(TUPLE_RESP_HTTP_RESPONSE, req.reqId, 0L, packedErr);
                    deliveryScheduled = true;
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, out);
                            } finally {
                                activeHttpRequests.remove(req.reqId, active);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        deliveryScheduled = false;
                        throw scheduleErr;
                    }
                } finally {
                    if (!deliveryScheduled) activeHttpRequests.remove(req.reqId, active);
                }
            });
            active.future = f;
            if (cancelledHttpIds.remove(req.reqId)) {
                activeHttpRequests.remove(req.reqId, active);
                active.cancel();
            }
        }

        private void executeHttpStream(final Request req,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final ActiveHttp active = new ActiveHttp(req.method);
            if (cancelledHttpIds.remove(req.reqId)) {
                return;
            }
            activeHttpRequests.put(req.reqId, active);
            Future<?> f = HTTP_POOL.submit(() -> {
                boolean deliveryScheduled = false;
                int status = 0;
                HttpURLConnection conn = null;
                RawHttpExchange rawEx = null;
                try {
                    if (active.cancelled.get() || cancelledHttpIds.remove(req.reqId)) return;
                    URL url = new URL(req.url);
                    conn = (HttpURLConnection) url.openConnection();
                    active.conn = conn;
                    if (active.cancelled.get()) {
                        conn.disconnect();
                        return;
                    }
                    conn.setConnectTimeout(HTTP_TIMEOUT_MS);
                    conn.setReadTimeout(0);
                    conn.setUseCaches(false);
                    InputStream in;
                    String contentType;
                    try {
                        String m = configureMethodAndHeaders(conn, req.method, req.headers, false);
                        writeBodyIfNeeded(conn, m, req.body);
                        status = conn.getResponseCode();
                        contentType = conn.getContentType();
                        in = status >= 400 ? conn.getErrorStream() : conn.getInputStream();
                    } catch (ProtocolException pe) {
                        try { conn.disconnect(); } catch (Throwable ignored) {}
                        conn = null;
                        active.conn = null;
                        rawEx = openRawHttpExchange(url, req.method, req.headers, req.body, false, 0, active);
                        status = rawEx.statusCode;
                        contentType = rawEx.contentType;
                        in = rawEx.bodyStream;
                    }
                    boolean isSse = contentType != null
                            && contentType.toLowerCase(Locale.ROOT).contains("text/event-stream");
                    active.stream = in;
                    long seq = 0L;
                    if (in != null) {
                        try {
                            CharsetDecoder decoder = StandardCharsets.UTF_8.newDecoder()
                                    .onMalformedInput(CodingErrorAction.REPLACE)
                                    .onUnmappableCharacter(CodingErrorAction.REPLACE);
                            byte[] rawBuf = new byte[4096];
                            ByteBuffer byteBuf = ByteBuffer.allocate(8192);
                            CharBuffer charBuf = CharBuffer.allocate(8192);
                            String[] sseBuf = isSse ? new String[] { "" } : null;
                            boolean pendingCr = false;

                            int n;
                            while (!active.cancelled.get() && !stopped && (n = in.read(rawBuf)) != -1) {
                                if (n == 0) continue;
                                int offset = 0;
                                while (offset < n) {
                                    int copy = Math.min(n - offset, byteBuf.remaining());
                                    byteBuf.put(rawBuf, offset, copy);
                                    offset += copy;
                                    byteBuf.flip();
                                    charBuf.clear();
                                    decoder.decode(byteBuf, charBuf, false);
                                    byteBuf.compact();
                                    charBuf.flip();
                                    if (charBuf.hasRemaining()) {
                                        String decoded = charBuf.toString();
                                        if (isSse) {
                                            pendingCr = appendNormalizedLf(sseBuf, decoded, pendingCr);
                                            seq = drainSseEvents(sseBuf, req.reqId, seq, active, scheduler, sink);
                                        } else {
                                            emitStreamChunk(req.reqId, seq++, decoded, active, scheduler, sink);
                                        }
                                    }
                                }
                            }
                            if (!active.cancelled.get() && !stopped) {
                                byteBuf.flip();
                                charBuf.clear();
                                CoderResult cr = decoder.decode(byteBuf, charBuf, true);
                                if (!cr.isUnderflow()) {
                                    // Flush replacement if trailing incomplete UTF-8 bytes remained at EOF
                                    charBuf.flip();
                                } else {
                                    decoder.flush(charBuf);
                                    charBuf.flip();
                                }
                                String tail = charBuf.hasRemaining() ? charBuf.toString() : "";
                                if (isSse) {
                                    if (pendingCr) sseBuf[0] = sseBuf[0] + "\n";
                                    if (!tail.isEmpty()) appendNormalizedLf(sseBuf, tail, false);
                                    seq = drainSseEvents(sseBuf, req.reqId, seq, active, scheduler, sink);
                                    String rem = trimTrailingNewlines(sseBuf[0]);
                                    if (!rem.isEmpty()) {
                                        emitStreamChunk(req.reqId, seq++, rem, active, scheduler, sink);
                                    }
                                } else if (!tail.isEmpty()) {
                                    emitStreamChunk(req.reqId, seq++, tail, active, scheduler, sink);
                                }
                            }
                        } finally {
                            try { in.close(); } catch (IOException ignored) {}
                        }
                    }
                    if (!active.cancelled.get() && !stopped) {
                        final int finalStatus = Math.max(0, status);
                        final byte[] endBytes = encodeTupleResponse(
                                TUPLE_RESP_HTTP_STREAM_END, req.reqId, finalStatus, "");
                        deliveryScheduled = true;
                        try {
                            scheduler.schedule(() -> {
                                try {
                                    if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, endBytes);
                                } finally {
                                    activeHttpRequests.remove(req.reqId, active);
                                }
                            }, 0L);
                        } catch (RuntimeException | Error scheduleErr) {
                            deliveryScheduled = false;
                            throw scheduleErr;
                        }
                    }
                } catch (Throwable t) {
                    if (active.cancelled.get() || stopped) return;
                    String msg = t.getMessage();
                    String errText = msg != null && !msg.isEmpty() ? msg : t.getClass().getSimpleName();
                    final int statusOrZero = Math.max(0, status);
                    final byte[] errBytes = encodeTupleResponse(
                            TUPLE_RESP_HTTP_STREAM_END, req.reqId, statusOrZero, errText);
                    deliveryScheduled = true;
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, errBytes);
                            } finally {
                                activeHttpRequests.remove(req.reqId, active);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        deliveryScheduled = false;
                        throw scheduleErr;
                    }
                } finally {
                    if (!deliveryScheduled) activeHttpRequests.remove(req.reqId, active);
                    if (rawEx != null) {
                        rawEx.close();
                    }
                    if (conn != null) {
                        try { conn.disconnect(); } catch (Throwable ignored) {}
                    }
                }
            });
            active.future = f;
            if (cancelledHttpIds.remove(req.reqId)) {
                activeHttpRequests.remove(req.reqId, active);
                active.cancel();
            }
        }

        private void emitStreamChunk(final long reqId, final long seq, String chunk,
                final ActiveHttp active, final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            if (chunk == null || chunk.isEmpty() || active.cancelled.get() || stopped) return;
            final byte[] bytes = encodeTupleResponse(TUPLE_RESP_HTTP_STREAM_CHUNK, reqId, seq, chunk);
            scheduler.schedule(() -> {
                if (!stopped && !active.cancelled.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes);
            }, 0L);
        }

        private static boolean appendNormalizedLf(String[] sseBuf, String s, boolean pendingCr) {
            StringBuilder sb = new StringBuilder(sseBuf[0].length() + s.length());
            sb.append(sseBuf[0]);
            boolean cr = pendingCr;
            for (int i = 0; i < s.length(); i++) {
                char c = s.charAt(i);
                if (cr) {
                    sb.append('\n');
                    cr = false;
                    if (c == '\n') continue;
                }
                if (c == '\r') {
                    cr = true;
                } else {
                    sb.append(c);
                }
            }
            sseBuf[0] = sb.toString();
            return cr;
        }

        private long drainSseEvents(String[] sseBuf, long reqId, long seq,
                ActiveHttp active, LakeportSession.Scheduler scheduler, ResponseSink sink) {
            String cur = sseBuf[0];
            int sep;
            while (!active.cancelled.get() && !stopped && (sep = cur.indexOf("\n\n")) >= 0) {
                String block = cur.substring(0, sep);
                cur = cur.substring(sep + 2);
                if (!block.isEmpty()) {
                    emitStreamChunk(reqId, seq++, block, active, scheduler, sink);
                }
            }
            sseBuf[0] = cur;
            return seq;
        }

        private static String trimTrailingNewlines(String s) {
            int end = s.length();
            while (end > 0 && (s.charAt(end - 1) == '\n' || s.charAt(end - 1) == '\r')) {
                end--;
            }
            return s.substring(0, end);
        }

        private void executePluginInvoke(final Request req, final Platform pf,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final String pluginId = req.key != null ? req.key : "";
            final String method = req.method != null ? req.method : "";
            final String payload = req.body != null ? req.body : "";
            final LakeportPlugin plugin = pluginRegistry.getPlugin(pluginId);
            if (plugin == null) {
                emitTuple(scheduler, sink, TUPLE_RESP_PLUGIN_ERROR, req.reqId,
                        LakeportPluginErrorCode.UNSUPPORTED_PLATFORM, "UNSUPPORTED_PLATFORM: " + pluginId);
                return;
            }
            final AtomicBoolean settled = new AtomicBoolean(false);
            activePluginInvokes.put(req.reqId, settled);
            final android.content.Context appCtx = ((pf == null ? null : pf.appContext()) instanceof android.content.Context)
                    ? (android.content.Context) (pf == null ? null : pf.appContext()) : null;
            final LakeportPluginCallback cb = new LakeportPluginCallback() {
                private void scheduleCompletion(int respTag, long statusOrCode, String text) {
                    if (stopped) {
                        activePluginInvokes.remove(req.reqId, settled);
                        return;
                    }
                    final byte[] bytes = encodeTupleResponse(respTag, req.reqId, statusOrCode, text);
                    try {
                        scheduler.schedule(() -> {
                            try {
                                if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes);
                            } finally {
                                activePluginInvokes.remove(req.reqId, settled);
                            }
                        }, 0L);
                    } catch (RuntimeException | Error scheduleErr) {
                        activePluginInvokes.remove(req.reqId, settled);
                        throw scheduleErr;
                    }
                }

                @Override
                public void resolve(String res) {
                    if (!settled.compareAndSet(false, true)) return;
                    scheduleCompletion(TUPLE_RESP_PLUGIN_RESULT, 0L, res != null ? res : "");
                }

                @Override
                public void reject(int code, String message) {
                    if (!settled.compareAndSet(false, true)) return;
                    int safeCode = (code >= 0 && code <= 6) ? code : LakeportPluginErrorCode.RUNTIME_ERROR;
                    scheduleCompletion(TUPLE_RESP_PLUGIN_ERROR, safeCode, message != null ? message : "");
                }
            };
            try {
                plugin.invoke(appCtx, method, payload, cb);
            } catch (Throwable t) {
                cb.reject(LakeportPluginErrorCode.RUNTIME_ERROR,
                        t.getMessage() != null ? t.getMessage() : t.getClass().getSimpleName());
            }
        }

        private void executePluginSubscribe(final Request req, final Platform pf,
                final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
            final long subId = req.reqId;
            final String pluginId = req.key != null ? req.key : "";
            final String event = req.method != null ? req.method : "";
            final String payload = req.body != null ? req.body : "";
            final LakeportPlugin plugin = pluginRegistry.getPlugin(pluginId);
            if (plugin == null) {
                emitTuple(scheduler, sink, TUPLE_RESP_PLUGIN_ERROR, subId,
                        LakeportPluginErrorCode.UNSUPPORTED_PLATFORM, "UNSUPPORTED_PLATFORM: " + pluginId);
                return;
            }
            final PluginSubscription sub = new PluginSubscription();
            pluginSubscriptions.put(subId, sub);
            final android.content.Context appCtx = ((pf == null ? null : pf.appContext()) instanceof android.content.Context)
                    ? (android.content.Context) (pf == null ? null : pf.appContext()) : null;
            final LakeportPluginEventSink eventSink = new LakeportPluginEventSink() {
                @Override
                public void emit(String ev) {
                    if (!sub.active.get() || stopped) return;
                    final byte[] bytes;
                    synchronized (sub) {
                        if (!sub.active.get() || stopped) return;
                        long s = sub.nextSeq();
                        bytes = encodeTupleResponse(TUPLE_RESP_PLUGIN_EVENT, subId, s, ev != null ? ev : "");
                    }
                    scheduler.schedule(() -> {
                        if (!stopped && sub.active.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes);
                    }, 0L);
                }

                @Override
                public void error(int code, String message) {
                    if (!sub.active.get() || stopped) return;
                    int safeCode = (code >= 0 && code <= 6) ? code : LakeportPluginErrorCode.RUNTIME_ERROR;
                    final byte[] bytes = encodeTupleResponse(
                            TUPLE_RESP_PLUGIN_ERROR, subId, safeCode, message != null ? message : "");
                    scheduler.schedule(() -> {
                        if (!stopped && sub.active.get()) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes);
                    }, 0L);
                }
            };
            try {
                Runnable unsub = plugin.subscribe(appCtx, event, payload, eventSink);
                sub.bind(unsub);
            } catch (Throwable t) {
                pluginSubscriptions.remove(subId, sub);
                sub.cancel();
                emitTuple(scheduler, sink, TUPLE_RESP_PLUGIN_ERROR, subId,
                        LakeportPluginErrorCode.RUNTIME_ERROR,
                        t.getMessage() != null ? t.getMessage() : t.getClass().getSimpleName());
            }
        }

        public void shutdown() { close(); }

        @Override
        public void close() {
            stopped = true;
            for (AtomicBoolean t : activeTimers) t.set(false);
            activeTimers.clear();
            for (AtomicBoolean t : activeLocalReads) t.set(false);
            activeLocalReads.clear();
            for (AtomicBoolean t : activeLocalWrites.keySet()) t.set(false);
            activeLocalWrites.clear();
            for (AtomicBoolean settled : activePluginInvokes.values()) settled.set(true);
            activePluginInvokes.clear();
            for (ActiveHttp h : activeHttpRequests.values()) {
                h.cancel();
            }
            activeHttpRequests.clear();
            cancelledHttpIds.clear();
            for (PluginSubscription s : pluginSubscriptions.values()) {
                s.cancel();
            }
            pluginSubscriptions.clear();
            for (SocketConnection c : sockets.values()) {
                // Owner disposal must interrupt native IO, never wait for a
                // protocol close or queued write on the caller's executor.
                c.finish(1000, "shutdown");
            }
            sockets.clear();
        }

        private static final class WsFailure extends IOException {
            final int code;
            WsFailure(int code, String reason) { super(reason); this.code = code; }
        }

        private final class SocketConnection {
            final long id;
            final LakeportSession.Scheduler scheduler;
            final ResponseSink sink;
            final AtomicBoolean closed = new AtomicBoolean();
            final AtomicBoolean closing = new AtomicBoolean();
            volatile java.net.Socket rawSocket;
            volatile java.net.Socket socket;
            volatile boolean open;
            OutputStream out;
            long seq;
            long binarySeq;
            final AtomicInteger pendingEvents = new AtomicInteger();
            final java.util.ArrayDeque<Runnable> writes = new java.util.ArrayDeque<Runnable>();
            boolean writerRunning;
            final java.security.SecureRandom random = new java.security.SecureRandom();

            SocketConnection(long id, LakeportSession.Scheduler scheduler, ResponseSink sink) {
                this.id = id;
                this.scheduler = scheduler;
                this.sink = sink;
            }

            void emit(int tag, long req, long code, String text) {
                if (tag != TUPLE_RESP_WS_CLOSED && (closed.get() || (tag == TUPLE_RESP_WS_SENT && closing.get()))) return;
                // Sixteen ordinary events plus one terminal reservation per connection.
                if (tag != TUPLE_RESP_WS_CLOSED && pendingEvents.incrementAndGet() > 16) {
                    pendingEvents.decrementAndGet(); finish(1013, "event_queue_full"); return;
                }
                final boolean counted = tag != TUPLE_RESP_WS_CLOSED;
                final byte[] bytes;
                try { bytes=encodeTupleResponse(tag,req,code,text); }
                catch(Wire2.Wire2Error rejected) {
                    if(counted)pendingEvents.decrementAndGet();
                    if(tag!=TUPLE_RESP_WS_CLOSED)finish(1009,"message_too_large");
                    return;
                }
                scheduler.schedule(() -> {
                    try { if (!stopped) sink.onEffectResponse(NAMED_EFFECT_RESPONSE, bytes); }
                    finally { if (counted) pendingEvents.decrementAndGet(); }
                }, 0);
            }

            void write(Runnable action) {
                synchronized (writes) {
                    if (closed.get() || closing.get()) return;
                    if (writes.size() >= 16) { finish(1013, "send_queue_full"); return; }
                    writes.addLast(action);
                    if (writerRunning) return;
                    writerRunning = true;
                }
                drainWrites();
            }

            void drainWrites() {
                HTTP_POOL.execute(() -> {
                    for (;;) {
                        Runnable next;
                        synchronized (writes) {
                            next = writes.pollFirst();
                            if (next == null) { writerRunning = false; return; }
                        }
                        if (!closed.get() && !stopped) next.run();
                    }
                });
            }

            void requestClose(String reason) {
                if (closed.get() || !closing.compareAndSet(false, true)) return;
                if (reason.getBytes(StandardCharsets.UTF_8).length > 123) { finish(1009, "close_reason_too_large"); return; }
                // Stop queued data immediately. An in-flight write has at most
                // 250ms to yield for a normal close frame, then abort native IO.
                final java.util.concurrent.ScheduledFuture<?> deadline = WS_DEADLINES.schedule(
                        () -> finish(1000, reason), 250, java.util.concurrent.TimeUnit.MILLISECONDS);
                boolean start;
                synchronized (writes) {
                    writes.clear();
                    writes.addLast(() -> {
                        try {
                            byte[] text = reason.getBytes(StandardCharsets.UTF_8);
                            byte[] body = new byte[text.length + 2]; body[0] = 3; body[1] = (byte)232;
                            System.arraycopy(text, 0, body, 2, text.length); frame(8, body);
                        } catch (IOException ignored) {} finally { deadline.cancel(false); finish(1000, reason); }
                    });
                    start = !writerRunning; if (start) writerRunning = true;
                }
                if (start) drainWrites();
            }

            String strictText(byte[] bytes, int offset, int length) throws WsFailure {
                try {
                    return StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                            .onUnmappableCharacter(CodingErrorAction.REPORT)
                            .decode(ByteBuffer.wrap(bytes, offset, length)).toString();
                } catch (java.nio.charset.CharacterCodingException bad) { throw new WsFailure(1007, "invalid_utf8"); }
            }

            void finish(int code, String reason) {
                if (!closed.compareAndSet(false, true)) return;
                open = false;
                synchronized (writes) { writes.clear(); }
                // Closing the underlying TCP first also interrupts an SSL write
                // without waiting for the TLS wrapper's close_notify path.
                try { if (rawSocket != null) rawSocket.close(); } catch (IOException ignored) {}
                try { if (socket != null) socket.close(); } catch (IOException ignored) {}
                emit(TUPLE_RESP_WS_CLOSED, id, code, reason);
            }

            synchronized void frame(int opcode, byte[] data) throws IOException {
                if (closed.get() || out == null) throw new IOException("closed");
                ByteArrayOutputStream b = new ByteArrayOutputStream();
                b.write(128 | opcode);
                int n = data.length;
                if (n < 126) {
                    b.write(128 | n);
                } else if (n <= 65535) {
                    b.write(254);
                    b.write(n >>> 8);
                    b.write(n);
                } else {
                    b.write(255);
                    for (int i = 7; i >= 0; i--) b.write((int) ((long) n >>> (8 * i)));
                }
                byte[] mask = new byte[4];
                random.nextBytes(mask);
                b.write(mask);
                for (int i = 0; i < n; i++) b.write(data[i] ^ mask[i % 4]);
                java.util.concurrent.ScheduledFuture<?> deadline = WS_DEADLINES.schedule(
                        () -> finish(1006, "send_timeout"), 10, java.util.concurrent.TimeUnit.SECONDS);
                try { out.write(b.toByteArray()); out.flush(); }
                finally { deadline.cancel(false); }
            }

            int read(InputStream in) throws IOException {
                int b = in.read();
                if (b < 0) throw new java.io.EOFException();
                return b;
            }

            void connect(String address, String protocol) {
                try {
                    java.net.URI uri = new java.net.URI(address);
                    boolean tls = "wss".equals(uri.getScheme());
                    if ((!tls && !"ws".equals(uri.getScheme())) || uri.getHost() == null || uri.getRawFragment() != null
                            || uri.getUserInfo() != null || !protocol.matches("[!#$%&'*+.^_`|~0-9A-Za-z-]*")) {
                        throw new IOException("invalid_url_or_protocol");
                    }
                    int port = uri.getPort() < 0 ? (tls ? 443 : 80) : uri.getPort();
                    java.net.Socket s = new java.net.Socket();
                    rawSocket = s; socket = s;
                    if (closed.get() || stopped) { s.close(); return; }
                    s.connect(new java.net.InetSocketAddress(uri.getHost(), port), HTTP_TIMEOUT_MS);
                    if (tls) {
                        javax.net.ssl.SSLSocket ssl = (javax.net.ssl.SSLSocket) ((javax.net.ssl.SSLSocketFactory) javax.net.ssl.SSLSocketFactory.getDefault()).createSocket(s, uri.getHost(), port, true);
                        javax.net.ssl.SSLParameters params = ssl.getSSLParameters();
                        params.setEndpointIdentificationAlgorithm("HTTPS");
                        ssl.setSSLParameters(params);
                        socket = ssl;
                        ssl.startHandshake();
                        s = ssl;
                    }
                    s.setSoTimeout(HTTP_TIMEOUT_MS);
                    out = s.getOutputStream();
                    InputStream in = s.getInputStream();
                    byte[] nonce = new byte[16];
                    random.nextBytes(nonce);
                    String key = base64Encode(nonce);
                    String path = uri.getRawPath();
                    if (path == null || path.isEmpty()) path = "/";
                    if (uri.getRawQuery() != null) path += "?" + uri.getRawQuery();
                    String host = uri.getHost();
                    if (host.contains(":")) host = "[" + host + "]";
                    out.write(("GET " + path + " HTTP/1.1\r\nHost: " + host + ":" + port
                            + "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: "
                            + key + "\r\n" + (protocol.isEmpty() ? "" : "Sec-WebSocket-Protocol: " + protocol + "\r\n")
                            + "\r\n").getBytes(StandardCharsets.US_ASCII));
                    out.flush();
                    ByteArrayOutputStream headers = new ByteArrayOutputStream();
                    String h;
                    do {
                        headers.write(read(in));
                        if (headers.size() > 16384) throw new IOException("headers");
                        h = headers.toString("US-ASCII");
                    } while (!h.endsWith("\r\n\r\n"));
                    String[] lines = h.split("\r\n");
                    if (!lines[0].matches("HTTP/1\\.[01] 101(?: .*)?")) throw new IOException("upgrade");
                    Map<String, String> fields = new java.util.HashMap<String, String>();
                    for (int i = 1; i < lines.length; i++) {
                        int p = lines[i].indexOf(':');
                        if (p > 0) {
                            String name = lines[i].substring(0, p).toLowerCase(Locale.ROOT);
                            String value = lines[i].substring(p + 1).trim();
                            if (fields.containsKey(name)) {
                                if (!"connection".equals(name)) throw new IOException("duplicate_header");
                                value = fields.get(name) + "," + value;
                            }
                            fields.put(name, value);
                        }
                    }
                    String accept = base64Encode(java.security.MessageDigest.getInstance("SHA-1")
                            .digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.US_ASCII)));
                    String negotiated = fields.getOrDefault("sec-websocket-protocol", "");
                    if (fields.containsKey("sec-websocket-extensions") || !accept.equals(fields.get("sec-websocket-accept"))
                            || !"websocket".equalsIgnoreCase(fields.get("upgrade"))
                            || !java.util.Arrays.asList(fields.getOrDefault("connection", "").toLowerCase(Locale.ROOT).split("\\s*,\\s*")).contains("upgrade")
                            || (!negotiated.isEmpty() && !negotiated.equals(protocol))) {
                        throw new IOException("invalid_upgrade");
                    }
                    s.setSoTimeout(0);
                    if (closed.get() || stopped) { s.close(); return; }
                    open = true;
                    emit(TUPLE_RESP_WS_OPENED, id, 101, negotiated);
                    ByteArrayOutputStream msgBuf = null;
                    int msgOp = 0;
                    while (!closed.get()) {
                        int a = read(in), b = read(in), op = a & 15;
                        boolean fin = (a & 128) != 0;
                        if ((a & 112) != 0 || (b & 128) != 0 || (op > 2 && op < 8) || op > 10)
                            throw new WsFailure(1002, "protocol_error");
                        long n = b & 127;
                        if (n == 126) {
                            n = (read(in) << 8) | read(in);
                            if (n < 126) throw new WsFailure(1002, "protocol_error");
                        } else if (n == 127) {
                            n = 0;
                            for (int i = 0; i < 8; i++) {
                                int v = read(in);
                                if (i == 0 && (v & 128) != 0) throw new WsFailure(1002, "protocol_error");
                                n = (n << 8) | v;
                            }
                            if (n <= 65535) throw new WsFailure(1002, "protocol_error");
                        }
                        if (op >= 8 && (!fin || n > 125)) throw new WsFailure(1002, "protocol_error");
                        if (op == 1 || op == 2) {
                            if (msgBuf != null) throw new WsFailure(1002, "protocol_error");
                            msgBuf = new ByteArrayOutputStream(); msgOp = op;
                        } else if (op == 0 && msgBuf == null) throw new WsFailure(1002, "protocol_error");
                        int maxCap = Wire2.EFFECT_LIMIT_MAX_BYTES;
                        if (op < 8 && n > maxCap - msgBuf.size()) throw new WsFailure(1009, "message_too_large");
                        byte[] payload = new byte[(int)n];
                        for (int at = 0; at < payload.length;) {
                            int got = in.read(payload, at, payload.length - at);
                            if (got < 0) throw new java.io.EOFException(); at += got;
                        }
                        if (op == 8) {
                            if (n == 1) throw new WsFailure(1002, "protocol_error");
                            int code = n >= 2 ? ((payload[0] & 255) << 8) | (payload[1] & 255) : 1005;
                            if (n >= 2 && !((code >= 1000 && code <= 1014 && code != 1004 && code != 1005 && code != 1006)
                                    || (code >= 3000 && code <= 4999))) throw new WsFailure(1002, "protocol_error");
                            String reason = n > 2 ? strictText(payload, 2, payload.length - 2) : "";
                            frame(8, payload); finish(code, reason); return;
                        } else if (op == 9) frame(10, payload);
                        else if (op < 8) {
                            msgBuf.write(payload);
                            if (fin) {
                                byte[] assembled = msgBuf.toByteArray();
                                if (msgOp == 1) emit(TUPLE_RESP_WS_MESSAGE, id, seq++, strictText(assembled, 0, assembled.length));
                                else emit(TUPLE_RESP_WS_BINARY, id, binarySeq++, base64Encode(assembled));
                                msgBuf = null; msgOp = 0;
                            }
                        }
                    }
                } catch (WsFailure bad) {
                    try { frame(8, new byte[]{(byte)(bad.code >>> 8), (byte)bad.code}); } catch (IOException ignored) {}
                    finish(bad.code, bad.getMessage());
                } catch (Exception e) {
                    finish(1006, "connection_error");
                } finally {
                    sockets.remove(id, this);
                }
            }
        }
    }

    private static final java.util.concurrent.ScheduledExecutorService WS_DEADLINES =
            Executors.newSingleThreadScheduledExecutor(r -> {
                Thread t = new Thread(r, "lakeport-websocket-deadlines"); t.setDaemon(true); return t;
            });

    private static final ExecutorService HTTP_POOL = Executors.newCachedThreadPool(new ThreadFactory() {
        private final AtomicInteger seq = new AtomicInteger(1);

        @Override
        public Thread newThread(Runnable r) {
            Thread t = new Thread(r, "lakeport-effect-http-" + seq.getAndIncrement());
            t.setDaemon(true);
            return t;
        }
    });

    private static final Executor DEFAULT_EXECUTOR = new Executor();

    public static void execute(final Request req, final Platform platform,
            final LakeportSession.Scheduler scheduler, final ResponseSink sink) {
        DEFAULT_EXECUTOR.execute(req, platform, scheduler, sink);
    }

    static final class HttpResult {
        final int statusCode;
        final List<String[]> headers;
        final String body;

        HttpResult(int statusCode, String body) {
            this(statusCode, Collections.<String[]>emptyList(), body);
        }

        HttpResult(int statusCode, List<String[]> headers, String body) {
            this.statusCode = statusCode;
            this.headers = headers != null ? headers : Collections.<String[]>emptyList();
            this.body = body;
        }
    }

    static String configureMethodAndHeaders(HttpURLConnection conn, String method,
            List<String[]> headers, boolean jsonPostContentType) throws ProtocolException {
        String m = (method == null || method.trim().isEmpty()) ? "GET" : method.trim().toUpperCase(Locale.ROOT);
        conn.setRequestMethod(m);
        Set<String> seenKeys = new HashSet<String>();
        if (headers != null) {
            for (String[] kv : headers) {
                if (kv == null || kv.length < 2 || kv[0] == null) continue;
                String k = kv[0].trim();
                if (k.isEmpty()) continue;
                String v = kv[1] != null ? kv[1] : "";
                String lower = k.toLowerCase(Locale.ROOT);
                if (seenKeys.add(lower)) {
                    conn.setRequestProperty(k, v);
                } else {
                    conn.addRequestProperty(k, v);
                }
            }
        }
        if (jsonPostContentType && "POST".equals(m) && !seenKeys.contains("content-type")) {
            conn.setRequestProperty("Content-Type", "application/json");
        }
        return m;
    }

    static void writeBodyIfNeeded(HttpURLConnection conn, String method, String body) throws IOException {
        if (body != null && !body.isEmpty() && !"GET".equals(method) && !"HEAD".equals(method)) {
            byte[] outBytes = body.getBytes(StandardCharsets.UTF_8);
            conn.setDoOutput(true);
            conn.setFixedLengthStreamingMode(outBytes.length);
            OutputStream os = conn.getOutputStream();
            try {
                os.write(outBytes);
                os.flush();
            } finally {
                os.close();
            }
        }
    }

    static HttpResult performHttp(String method, String urlStr, String body) throws IOException {
        return performHttp(method, urlStr, body, false);
    }

    static HttpResult performHttp(String method, String urlStr, String body, boolean jsonPostContentType) throws IOException {
        return performHttpTracked(method, urlStr, Collections.<String[]>emptyList(), body, jsonPostContentType, null);
    }

    static HttpResult performHttpTracked(String method, String urlStr, List<String[]> reqHeaders,
            String body, boolean jsonPostContentType, ActiveHttp active) throws IOException {
        URL url = new URL(urlStr);
        HttpURLConnection conn = (HttpURLConnection) url.openConnection();
        if (active != null) {
            active.conn = conn;
            if (active.cancelled.get()) {
                conn.disconnect();
                throw new IOException("cancelled");
            }
        }
        try {
            conn.setConnectTimeout(HTTP_TIMEOUT_MS);
            conn.setReadTimeout(HTTP_TIMEOUT_MS);
            conn.setUseCaches(false);
            String m;
            try {
                m = configureMethodAndHeaders(conn, method, reqHeaders, jsonPostContentType);
            } catch (ProtocolException pe) {
                try { conn.disconnect(); } catch (Throwable ignored) {}
                conn = null;
                if (active != null) active.conn = null;
                return performRawHttpTracked(url, method, reqHeaders, body, jsonPostContentType, active);
            }
            writeBodyIfNeeded(conn, m, body);
            int code = conn.getResponseCode();
            List<String[]> respHeaders = new ArrayList<String[]>();
            Map<String, List<String>> rawFields = conn.getHeaderFields();
            if (rawFields != null) {
                int headerBudget = 16384;
                int used = 0;
                for (Map.Entry<String, List<String>> entry : rawFields.entrySet()) {
                    String k = entry.getKey();
                    if (k == null) continue; // skip HTTP status line
                    List<String> vals = entry.getValue();
                    if (vals == null) continue;
                    for (String val : vals) {
                        String v = val != null ? val : "";
                        int cost = k.length() + v.length() + 4;
                        if (used + cost <= headerBudget) {
                            respHeaders.add(new String[] { k, v });
                            used += cost;
                        }
                    }
                }
            }
            InputStream in = code >= 400 ? conn.getErrorStream() : conn.getInputStream();
            if (active != null) active.stream = in;
            String respText = "";
            if (in != null) {
                try {
                    ByteArrayOutputStream bos = new ByteArrayOutputStream();
                    byte[] buf = new byte[8192];
                    int cap = Wire2.EFFECT_LIMIT_MAX_BYTES;
                    int n;
                    while ((n = in.read(buf)) > 0) {
                        if (active != null && active.cancelled.get()) throw new IOException("cancelled");
                        if (n > cap - bos.size()) throw new IOException("response_too_large");
                        bos.write(buf, 0, n);
                    }
                    respText = new String(bos.toByteArray(), StandardCharsets.UTF_8);
                } finally {
                    in.close();
                }
            }
            return new HttpResult(code, respHeaders, respText);
        } finally {
            if (conn != null) {
                conn.disconnect();
            }
        }
    }

    static final class RawHttpExchange {
        final java.net.Socket socket;
        final int statusCode;
        final List<String[]> headers;
        final String contentType;
        final InputStream bodyStream;

        RawHttpExchange(java.net.Socket socket, int statusCode, List<String[]> headers,
                String contentType, InputStream bodyStream) {
            this.socket = socket;
            this.statusCode = statusCode;
            this.headers = headers;
            this.contentType = contentType;
            this.bodyStream = bodyStream;
        }

        void close() {
            try { if (bodyStream != null) bodyStream.close(); } catch (Throwable ignored) {}
            try { if (socket != null) socket.close(); } catch (Throwable ignored) {}
        }
    }

    private static HttpResult performRawHttpTracked(URL url, String method, List<String[]> reqHeaders,
            String body, boolean jsonPostContentType, ActiveHttp active) throws IOException {
        RawHttpExchange ex = openRawHttpExchange(
                url, method, reqHeaders, body, jsonPostContentType, HTTP_TIMEOUT_MS, active);
        try {
            if (active != null) active.stream = ex.bodyStream;
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int cap = Wire2.EFFECT_LIMIT_MAX_BYTES;
            int n;
            while ((n = ex.bodyStream.read(buf)) > 0) {
                if (active != null && active.cancelled.get()) throw new IOException("cancelled");
                if (n > cap - bos.size()) throw new IOException("response_too_large");
                bos.write(buf, 0, n);
            }
            return new HttpResult(ex.statusCode, ex.headers, new String(bos.toByteArray(), StandardCharsets.UTF_8));
        } finally {
            ex.close();
        }
    }

    static RawHttpExchange openRawHttpExchange(URL url, String method, List<String[]> reqHeaders,
            String body, boolean jsonPostContentType, int readTimeoutMs, ActiveHttp active) throws IOException {
        String proto = url.getProtocol() != null ? url.getProtocol().toLowerCase(Locale.ROOT) : "";
        boolean tls = "https".equals(proto);
        if (!tls && !"http".equals(proto)) {
            throw new IOException("unsupported scheme: " + proto);
        }
        String host = url.getHost();
        if (host == null || host.isEmpty()) {
            throw new IOException("missing host");
        }
        int port = url.getPort();
        int effectivePort = port < 0 ? (tls ? 443 : 80) : port;
        String m = (method == null || method.trim().isEmpty()) ? "GET" : method.trim().toUpperCase(Locale.ROOT);
        if (!isValidHttpMethod(m)) {
            throw new ProtocolException("invalid HTTP method: " + m);
        }

        java.net.Socket s = new java.net.Socket();
        if (active != null) {
            active.rawSocket = s;
            if (active.cancelled.get()) {
                s.close();
                throw new IOException("cancelled");
            }
        }
        boolean handedOff = false;
        try {
            s.connect(new java.net.InetSocketAddress(host, effectivePort), HTTP_TIMEOUT_MS);
            if (tls) {
                javax.net.ssl.SSLSocket ssl = (javax.net.ssl.SSLSocket)
                        ((javax.net.ssl.SSLSocketFactory) javax.net.ssl.SSLSocketFactory.getDefault())
                                .createSocket(s, host, effectivePort, true);
                javax.net.ssl.SSLParameters params = ssl.getSSLParameters();
                params.setEndpointIdentificationAlgorithm("HTTPS");
                ssl.setSSLParameters(params);
                if (active != null) active.rawSocket = ssl;
                ssl.startHandshake();
                s = ssl;
            }
            s.setSoTimeout(readTimeoutMs);

            String path = url.getFile();
            if (path == null || path.isEmpty()) path = "/";
            String hostHdr = host.contains(":") && !host.startsWith("[") ? ("[" + host + "]") : host;
            if (port >= 0 && port != (tls ? 443 : 80)) {
                hostHdr = hostHdr + ":" + port;
            }

            boolean sendBody = body != null && !body.isEmpty() && !"GET".equals(m) && !"HEAD".equals(m);
            byte[] bodyBytes = sendBody ? body.getBytes(StandardCharsets.UTF_8) : new byte[0];

            StringBuilder reqSb = new StringBuilder(256);
            reqSb.append(m).append(' ').append(path).append(" HTTP/1.1\r\n");
            Set<String> seen = new HashSet<String>();
            if (reqHeaders != null) {
                for (String[] kv : reqHeaders) {
                    if (kv == null || kv.length < 2 || kv[0] == null) continue;
                    String k = kv[0].trim();
                    if (k.isEmpty() || k.indexOf('\r') >= 0 || k.indexOf('\n') >= 0) continue;
                    String v = kv[1] != null ? kv[1] : "";
                    if (v.indexOf('\r') >= 0 || v.indexOf('\n') >= 0) continue;
                    seen.add(k.toLowerCase(Locale.ROOT));
                    reqSb.append(k).append(": ").append(v).append("\r\n");
                }
            }
            if (!seen.contains("host")) {
                reqSb.append("Host: ").append(hostHdr).append("\r\n");
            }
            if (!seen.contains("connection")) {
                reqSb.append("Connection: close\r\n");
            }
            if (jsonPostContentType && "POST".equals(m) && !seen.contains("content-type")) {
                reqSb.append("Content-Type: application/json\r\n");
            }
            if (sendBody && !seen.contains("content-length") && !seen.contains("transfer-encoding")) {
                reqSb.append("Content-Length: ").append(bodyBytes.length).append("\r\n");
            }
            reqSb.append("\r\n");

            OutputStream os = s.getOutputStream();
            os.write(reqSb.toString().getBytes(StandardCharsets.UTF_8));
            if (sendBody) {
                os.write(bodyBytes);
            }
            os.flush();

            InputStream rawIn = s.getInputStream();
            ByteArrayOutputStream headBuf = new ByteArrayOutputStream(512);
            int crlfState = 0;
            while (crlfState < 4) {
                int b = rawIn.read();
                if (b < 0) throw new java.io.EOFException("unexpected EOF in HTTP response headers");
                headBuf.write(b);
                if (headBuf.size() > 32768) throw new IOException("HTTP response headers too large");
                if ((crlfState == 0 || crlfState == 2) && b == '\r') crlfState++;
                else if ((crlfState == 1 || crlfState == 3) && b == '\n') crlfState++;
                else crlfState = (b == '\r') ? 1 : 0;
            }
            String headStr = new String(headBuf.toByteArray(), StandardCharsets.ISO_8859_1);
            String[] lines = headStr.split("\r\n");
            if (lines.length == 0 || !lines[0].startsWith("HTTP/")) {
                throw new IOException("invalid HTTP status line");
            }
            String[] statusParts = lines[0].split(" ", 3);
            if (statusParts.length < 2) throw new IOException("invalid HTTP status line: " + lines[0]);
            int statusCode;
            try {
                statusCode = Integer.parseInt(statusParts[1].trim());
            } catch (NumberFormatException nfe) {
                throw new IOException("invalid HTTP status code: " + statusParts[1]);
            }

            List<String[]> respHeaders = new ArrayList<String[]>();
            String contentType = null;
            long contentLength = -1L;
            boolean chunked = false;
            int headerBudget = 16384;
            int used = 0;
            for (int i = 1; i < lines.length; i++) {
                String ln = lines[i];
                int colon = ln.indexOf(':');
                if (colon <= 0) continue;
                String k = ln.substring(0, colon).trim();
                String v = ln.substring(colon + 1).trim();
                String kl = k.toLowerCase(Locale.ROOT);
                if ("content-type".equals(kl) && contentType == null) contentType = v;
                if ("transfer-encoding".equals(kl) && v.toLowerCase(Locale.ROOT).contains("chunked")) chunked = true;
                if ("content-length".equals(kl)) {
                    try { contentLength = Long.parseLong(v); } catch (NumberFormatException ignored) {}
                }
                int cost = k.length() + v.length() + 4;
                if (used + cost <= headerBudget) {
                    respHeaders.add(new String[] { k, v });
                    used += cost;
                }
            }

            InputStream bodyIn;
            if ("HEAD".equals(m) || statusCode == 204 || statusCode == 304 || contentLength == 0L) {
                bodyIn = new java.io.ByteArrayInputStream(new byte[0]);
            } else if (chunked) {
                bodyIn = new ChunkedBodyInputStream(rawIn);
            } else if (contentLength > 0L) {
                bodyIn = new FixedLengthBodyInputStream(rawIn, contentLength);
            } else {
                bodyIn = rawIn;
            }
            handedOff = true;
            return new RawHttpExchange(s, statusCode, respHeaders, contentType, bodyIn);
        } finally {
            if (!handedOff) {
                try { s.close(); } catch (Throwable ignored) {}
            }
        }
    }

    private static final class FixedLengthBodyInputStream extends InputStream {
        private final InputStream in;
        private long remaining;

        FixedLengthBodyInputStream(InputStream in, long len) {
            this.in = in;
            this.remaining = len;
        }

        @Override
        public int read() throws IOException {
            if (remaining <= 0L) return -1;
            int b = in.read();
            if (b >= 0) remaining--;
            return b;
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            if (len == 0) return 0;
            if (remaining <= 0L) return -1;
            int toRead = (int) Math.min((long) len, remaining);
            int n = in.read(b, off, toRead);
            if (n > 0) remaining -= n;
            return n;
        }

        @Override
        public void close() throws IOException {
            in.close();
        }
    }

    private static final class ChunkedBodyInputStream extends InputStream {
        private final InputStream in;
        private long chunkRem = 0L;
        private boolean eof = false;
        private boolean firstChunk = true;

        ChunkedBodyInputStream(InputStream in) {
            this.in = in;
        }

        private boolean advanceChunk() throws IOException {
            if (eof) return false;
            if (!firstChunk) {
                int cr = in.read();
                int lf = in.read();
                if (cr != '\r' || lf != '\n') throw new IOException("malformed chunked CRLF");
            }
            firstChunk = false;
            StringBuilder line = new StringBuilder(16);
            while (true) {
                int b = in.read();
                if (b < 0) throw new java.io.EOFException("EOF in chunk size");
                if (b == '\r') {
                    int lf = in.read();
                    if (lf != '\n') throw new IOException("malformed chunk size CRLF");
                    break;
                }
                if (line.length() < 64) line.append((char) b);
            }
            String s = line.toString();
            int semi = s.indexOf(';');
            if (semi >= 0) s = s.substring(0, semi);
            try {
                chunkRem = Long.parseLong(s.trim(), 16);
            } catch (NumberFormatException nfe) {
                throw new IOException("invalid chunk size: " + s);
            }
            if (chunkRem <= 0L) {
                eof = true;
                return false;
            }
            return true;
        }

        @Override
        public int read() throws IOException {
            if (eof) return -1;
            if (chunkRem <= 0L && !advanceChunk()) return -1;
            int b = in.read();
            if (b < 0) throw new java.io.EOFException("EOF inside chunk");
            chunkRem--;
            return b;
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            if (len == 0) return 0;
            if (eof) return -1;
            if (chunkRem <= 0L && !advanceChunk()) return -1;
            int toRead = (int) Math.min((long) len, chunkRem);
            int n = in.read(b, off, toRead);
            if (n < 0) throw new java.io.EOFException("EOF inside chunk");
            chunkRem -= n;
            return n;
        }

        @Override
        public void close() throws IOException {
            eof = true;
            in.close();
        }
    }
}
