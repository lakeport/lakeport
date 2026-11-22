package dev.lakeport.plugins.transport;

import org.json.JSONArray;
import org.json.JSONObject;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLSession;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;
import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CopyOnWriteArraySet;

/**
 * Pure API24+ RFC 6455 WebSocket v2 client for Android/JVM (`ws.capabilities.v2`,
 * `ws.events.v2`, `ws.connect.v2`, `ws.send.v2`, `ws.close.v2`) with TLS hostname
 * verification and normalized Connection header validation.
 */
public final class TransportWebSocketV2 {
    public interface Callback { void complete(String result, int code, String message); }
    public interface EventSink { void emit(String json); }

    private static final String WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
    private final Set<EventSink> sinks = new CopyOnWriteArraySet<>();
    private final Map<String, Conn> sockets = new HashMap<>();
    private final SecureRandom rng = new SecureRandom();

    private final class Conn {
        final String id;
        final Socket socket;
        final OutputStream out;
        volatile boolean closed;
        Conn(String id, Socket s, OutputStream o) { this.id = id; this.socket = s; this.out = o; }
        synchronized void sendFrame(int opcode, byte[] payload) throws Exception {
            if (closed) throw new IllegalStateException("closed");
            out.write(0x80 | (opcode & 0x0F));
            int len = payload.length;
            if (len < 126) {
                out.write(0x80 | len);
            } else if (len <= 65535) {
                out.write(0x80 | 126);
                out.write((len >>> 8) & 0xFF);
                out.write(len & 0xFF);
            } else {
                out.write(0x80 | 127);
                for (int i = 7; i >= 0; i--) out.write((int) (((long) len >>> (8 * i)) & 0xFF));
            }
            byte[] mask = new byte[4];
            rng.nextBytes(mask);
            out.write(mask);
            byte[] masked = new byte[len];
            for (int i = 0; i < len; i++) masked[i] = (byte) (payload[i] ^ mask[i & 3]);
            out.write(masked);
            out.flush();
        }
        void close(int code, String reason) {
            if (closed) return;
            closed = true;
            try {
                byte[] r = reason == null ? new byte[0] : reason.getBytes(StandardCharsets.UTF_8);
                byte[] p = new byte[2 + r.length];
                p[0] = (byte) ((code >>> 8) & 0xFF);
                p[1] = (byte) (code & 0xFF);
                System.arraycopy(r, 0, p, 2, r.length);
                sendFrame(0x8, p);
            } catch (Exception ignored) {}
            try { socket.close(); } catch (Exception ignored) {}
        }
    }

    public Runnable subscribeEvents(EventSink sink) {
        sinks.add(sink);
        return () -> sinks.remove(sink);
    }

    private void emit(JSONObject obj) {
        String s = obj.toString();
        for (EventSink sink : sinks) {
            try { sink.emit(s); } catch (RuntimeException ignored) {}
        }
    }

    static boolean hasUpgradeToken(String headerVal) {
        if (headerVal == null) return false;
        for (String tok : headerVal.split(",")) {
            if ("upgrade".equals(tok.trim().toLowerCase(Locale.ROOT))) return true;
        }
        return false;
    }

    public boolean invoke(String method, String payload, Callback cb) {
        try {
            switch (method) {
                case "ws.capabilities.v2":
                    cb.complete("ws.v2", 0, null);
                    return true;
                case "ws.connect.v2": {
                    JSONObject p = new JSONObject(payload);
                    String id = p.getString("id");
                    URI uri = new URI(p.getString("url"));
                    String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
                    if (!scheme.equals("ws") && !scheme.equals("wss")) { cb.complete(null, 3, "ws/wss URL required"); return true; }
                    synchronized (sockets) {
                        if (sockets.containsKey(id)) { cb.complete(null, 3, "duplicate ws id"); return true; }
                        if (sockets.size() >= 8) { cb.complete(null, 4, "ws limit"); return true; }
                    }
                    int timeoutMs = p.optInt("connectTimeoutMs", 15000);
                    Thread t = new Thread(() -> connectAndRead(id, uri, p, timeoutMs), "lakeport-ws-" + id);
                    t.setDaemon(true);
                    t.start();
                    cb.complete("1", 0, null);
                    return true;
                }
                case "ws.send.v2": {
                    JSONObject p = new JSONObject(payload);
                    String id = p.getString("id");
                    Conn c;
                    synchronized (sockets) { c = sockets.get(id); }
                    if (c == null || c.closed) { cb.complete(null, 4, "socket not open"); return true; }
                    String kind = p.getString("kind");
                    if ("text".equals(kind)) {
                        c.sendFrame(0x1, p.getString("data").getBytes(StandardCharsets.UTF_8));
                    } else if ("binary".equals(kind)) {
                        c.sendFrame(0x2, TransportHttp.decode64(p.optString("dataBase64", "")));
                    } else {
                        cb.complete(null, 3, "invalid frame kind");
                        return true;
                    }
                    cb.complete("1", 0, null);
                    return true;
                }
                case "ws.close.v2": {
                    JSONObject p = new JSONObject(payload);
                    String id = p.getString("id");
                    Conn c;
                    synchronized (sockets) { c = sockets.remove(id); }
                    if (c != null) c.close(p.optInt("code", 1000), p.optString("reason", ""));
                    cb.complete(c != null ? "1" : "0", 0, null);
                    return true;
                }
                default:
                    return false;
            }
        } catch (Exception e) {
            cb.complete(null, 3, e.getMessage() == null ? "invalid ws.v2 args" : e.getMessage());
            return true;
        }
    }

    private void connectAndRead(String id, URI uri, JSONObject cfg, int timeoutMs) {
        Socket socket = null;
        try {
            boolean tls = "wss".equalsIgnoreCase(uri.getScheme());
            String host = uri.getHost();
            int port = uri.getPort() > 0 ? uri.getPort() : (tls ? 443 : 80);
            String path = (uri.getRawPath() == null || uri.getRawPath().isEmpty()) ? "/" : uri.getRawPath();
            if (uri.getRawQuery() != null) path += "?" + uri.getRawQuery();

            Socket raw = new Socket();
            raw.connect(new InetSocketAddress(host, port), timeoutMs);
            if (tls) {
                SSLSocket ssl = (SSLSocket) ((SSLSocketFactory) SSLSocketFactory.getDefault()).createSocket(raw, host, port, true);
                ssl.startHandshake();
                SSLSession sess = ssl.getSession();
                if (!HttpsURLConnection.getDefaultHostnameVerifier().verify(host, sess)) {
                    ssl.close();
                    throw new SecurityException("TLS hostname verification failed");
                }
                socket = ssl;
            } else {
                socket = raw;
            }

            byte[] keyBytes = new byte[16];
            rng.nextBytes(keyBytes);
            String key = TransportHttp.encode64(keyBytes);
            StringBuilder req = new StringBuilder();
            req.append("GET ").append(path).append(" HTTP/1.1\r\n");
            req.append("Host: ").append(host).append((port == (tls ? 443 : 80)) ? "" : ":" + port).append("\r\n");
            req.append("Upgrade: websocket\r\n");
            req.append("Connection: Upgrade\r\n");
            req.append("Sec-WebSocket-Key: ").append(key).append("\r\n");
            req.append("Sec-WebSocket-Version: 13\r\n");
            JSONArray protos = cfg.optJSONArray("protocols");
            if (protos != null && protos.length() > 0) {
                StringBuilder ps = new StringBuilder();
                for (int i = 0; i < protos.length(); i++) {
                    if (i > 0) ps.append(", ");
                    ps.append(protos.getString(i));
                }
                req.append("Sec-WebSocket-Protocol: ").append(ps).append("\r\n");
            }
            JSONArray hdrs = cfg.optJSONArray("headers");
            if (hdrs != null) {
                for (int i = 0; i < hdrs.length(); i++) {
                    JSONArray pair = hdrs.getJSONArray(i);
                    String k = pair.getString(0), v = pair.getString(1);
                    String lk = k.toLowerCase(Locale.ROOT);
                    if (lk.equals("connection") || lk.equals("upgrade") || lk.equals("host") || lk.startsWith("sec-websocket-")) continue;
                    req.append(k).append(": ").append(v).append("\r\n");
                }
            }
            req.append("\r\n");
            OutputStream out = socket.getOutputStream();
            out.write(req.toString().getBytes(StandardCharsets.US_ASCII));
            out.flush();

            BufferedInputStream in = new BufferedInputStream(socket.getInputStream());
            String statusLine = readLine(in);
            if (statusLine == null || !statusLine.contains(" 101")) throw new IllegalStateException("Expected 101 Switching Protocols");
            String accept = null, connHdr = "", upgradeHdr = "", protoHdr = "";
            String line;
            while ((line = readLine(in)) != null && !line.isEmpty()) {
                int colon = line.indexOf(':');
                if (colon > 0) {
                    String k = line.substring(0, colon).trim().toLowerCase(Locale.ROOT);
                    String v = line.substring(colon + 1).trim();
                    if (k.equals("sec-websocket-accept")) accept = v;
                    else if (k.equals("connection")) connHdr = connHdr.isEmpty() ? v : connHdr + ", " + v;
                    else if (k.equals("upgrade")) upgradeHdr = v;
                    else if (k.equals("sec-websocket-protocol")) protoHdr = v;
                }
            }
            MessageDigest sha1 = MessageDigest.getInstance("SHA-1");
            String expected = TransportHttp.encode64(sha1.digest((key + WS_GUID).getBytes(StandardCharsets.US_ASCII)));
            if (!expected.equals(accept) || !hasUpgradeToken(connHdr) || !"websocket".equalsIgnoreCase(upgradeHdr.trim())) {
                throw new IllegalStateException("Invalid WebSocket upgrade response");
            }

            Conn conn = new Conn(id, socket, out);
            synchronized (sockets) { sockets.put(id, conn); }
            JSONObject openEv = new JSONObject();
            openEv.put("id", id);
            openEv.put("type", "open");
            openEv.put("protocol", protoHdr);
            emit(openEv);

            while (!conn.closed) {
                int b1 = in.read();
                if (b1 < 0) break;
                int b2 = in.read();
                if (b2 < 0) break;
                int opcode = b1 & 0x0F;
                long len = b2 & 0x7F;
                if (len == 126) len = ((in.read() & 0xFF) << 8) | (in.read() & 0xFF);
                else if (len == 127) {
                    len = 0;
                    for (int i = 0; i < 8; i++) len = (len << 8) | (in.read() & 0xFF);
                }
                if (len > 1048576) { conn.close(1009, "message_too_large"); break; }
                byte[] data = readExact(in, (int) len);
                if (opcode == 0x1) {
                    JSONObject ev = new JSONObject();
                    ev.put("id", id); ev.put("type", "text");
                    ev.put("data", new String(data, StandardCharsets.UTF_8));
                    emit(ev);
                } else if (opcode == 0x2) {
                    JSONObject ev = new JSONObject();
                    ev.put("id", id); ev.put("type", "binary");
                    ev.put("dataBase64", TransportHttp.encode64(data));
                    emit(ev);
                } else if (opcode == 0x9) {
                    conn.sendFrame(0xA, data);
                } else if (opcode == 0x8) {
                    int code = data.length >= 2 ? (((data[0] & 0xFF) << 8) | (data[1] & 0xFF)) : 1000;
                    String reason = data.length > 2 ? new String(data, 2, data.length - 2, StandardCharsets.UTF_8) : "";
                    synchronized (sockets) { sockets.remove(id); }
                    conn.closed = true;
                    JSONObject ev = new JSONObject();
                    ev.put("id", id); ev.put("type", "close"); ev.put("code", code); ev.put("reason", reason);
                    emit(ev);
                    return;
                }
            }
            synchronized (sockets) { sockets.remove(id); }
            JSONObject ev = new JSONObject();
            ev.put("id", id); ev.put("type", "close"); ev.put("code", 1006); ev.put("reason", "eof");
            emit(ev);
        } catch (Exception e) {
            synchronized (sockets) { sockets.remove(id); }
            try {
                JSONObject err = new JSONObject();
                err.put("id", id); err.put("type", "error");
                err.put("message", e.getMessage() == null ? "ws error" : e.getMessage());
                emit(err);
                JSONObject cls = new JSONObject();
                cls.put("id", id); cls.put("type", "close"); cls.put("code", 1006);
                cls.put("reason", e.getMessage() == null ? "error" : e.getMessage());
                emit(cls);
            } catch (Exception ignored) {}
        } finally {
            if (socket != null) try { socket.close(); } catch (Exception ignored) {}
        }
    }

    private static String readLine(InputStream in) throws Exception {
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        int prev = -1, c;
        while ((c = in.read()) >= 0) {
            if (prev == '\r' && c == '\n') {
                byte[] b = bos.toByteArray();
                return new String(b, 0, Math.max(0, b.length - 1), StandardCharsets.US_ASCII);
            }
            bos.write(c);
            prev = c;
            if (bos.size() > 16384) throw new IllegalStateException("header line too long");
        }
        return null;
    }

    private static byte[] readExact(InputStream in, int len) throws Exception {
        byte[] buf = new byte[len];
        int off = 0;
        while (off < len) {
            int n = in.read(buf, off, len - off);
            if (n < 0) throw new EOFException();
            off += n;
        }
        return buf;
    }
}
