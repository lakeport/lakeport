package dev.lakeport.plugins.transport;

import android.content.Context;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArraySet;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Android API24+ Transport Parity v2: binary/multipart/chunked uploads,
 * upload & download progress callbacks, AbortToken cancellation, and
 * scoped RFC 6265 CookieJar (ephemeral + app-private persistent JSON storage,
 * never mutating global CookieHandler.setDefault).
 */
public final class TransportTransferV2 {
    public interface Callback { void complete(String result, int code, String message); }
    public interface ProgressSink { void emit(String json); }

    private static final ExecutorService WORKERS = Executors.newFixedThreadPool(4, r -> {
        Thread t = new Thread(r, "lakeport-transfer-v2");
        t.setDaemon(true);
        return t;
    });

    private static final class AbortGroup {
        boolean aborted;
        final List<HttpURLConnection> conns = new ArrayList<>();
    }

    private static final class StagedUpload {
        final String contentType;
        final ByteArrayOutputStream data = new ByteArrayOutputStream();
        boolean finished;
        StagedUpload(String ct) { this.contentType = ct; }
    }

    private final Set<ProgressSink> progressSinks = new CopyOnWriteArraySet<>();
    private final Map<String, AbortGroup> abortGroups = new HashMap<>();
    private final Map<String, StagedUpload> uploads = new HashMap<>();
    private final Map<String, List<JSONObject>> ephemeralJars = new HashMap<>();
    private final Map<String, List<JSONObject>> persistentJars = new HashMap<>();

    public Runnable subscribeProgress(ProgressSink sink) {
        progressSinks.add(sink);
        return () -> progressSinks.remove(sink);
    }

    private void emitProgress(String transferId, String phase, long transferred, Long total) {
        try {
            JSONObject obj = new JSONObject();
            obj.put("transferId", transferId);
            obj.put("phase", phase);
            obj.put("bytesTransferred", transferred);
            obj.put("totalBytes", total == null ? JSONObject.NULL : total.longValue());
            String s = obj.toString();
            for (ProgressSink sink : progressSinks) {
                try { sink.emit(s); } catch (RuntimeException ignored) {}
            }
        } catch (Exception ignored) {}
    }

    static boolean domainMatches(String host, String domain) {
        if (host == null || domain == null) return false;
        String h = host.toLowerCase(Locale.ROOT);
        String d = (domain.startsWith(".") ? domain.substring(1) : domain).toLowerCase(Locale.ROOT);
        if (d.isEmpty()) return false;
        return h.equals(d) || h.endsWith("." + d);
    }

    static boolean pathMatches(String reqPath, String cookiePath) {
        if (reqPath == null) reqPath = "/";
        if (cookiePath == null || cookiePath.isEmpty()) cookiePath = "/";
        if (reqPath.equals(cookiePath)) return true;
        if (reqPath.startsWith(cookiePath)) {
            return cookiePath.endsWith("/") || reqPath.charAt(cookiePath.length()) == '/';
        }
        return false;
    }

    private File jarFile(Context ctx, String jarId) {
        File dir = ctx != null ? new File(ctx.getFilesDir(), "lakeport-cookiejars-v2")
                : new File(System.getProperty("java.io.tmpdir", "/tmp"), "lakeport-cookiejars-v2");
        if (!dir.exists()) dir.mkdirs();
        String safe = jarId.replaceAll("[^A-Za-z0-9_.-]", "_");
        return new File(dir, safe + ".json");
    }

    private synchronized List<JSONObject> loadJar(Context ctx, String jarId, boolean persistent) {
        if (!persistent) {
            return ephemeralJars.computeIfAbsent(jarId, k -> new ArrayList<>());
        }
        List<JSONObject> cached = persistentJars.get(jarId);
        if (cached != null) return cached;
        List<JSONObject> list = new ArrayList<>();
        File f = jarFile(ctx, jarId);
        if (f.isFile()) {
            try (FileInputStream fis = new FileInputStream(f)) {
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                byte[] buf = new byte[4096];
                int n;
                while ((n = fis.read(buf)) > 0) bos.write(buf, 0, n);
                JSONArray arr = new JSONArray(new String(bos.toByteArray(), StandardCharsets.UTF_8));
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject c = arr.optJSONObject(i);
                    if (c != null) list.add(c);
                }
            } catch (Exception ignored) {}
        }
        persistentJars.put(jarId, list);
        return list;
    }

    private synchronized void saveJar(Context ctx, String jarId, boolean persistent, List<JSONObject> list) {
        if (!persistent) {
            ephemeralJars.put(jarId, list);
            return;
        }
        persistentJars.put(jarId, list);
        File f = jarFile(ctx, jarId);
        try (FileOutputStream fos = new FileOutputStream(f)) {
            JSONArray arr = new JSONArray();
            for (JSONObject c : list) arr.put(c);
            fos.write(arr.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Exception ignored) {}
    }

    private synchronized void setCookie(Context ctx, String jarId, boolean persistent, JSONObject cookie) {
        long now = System.currentTimeMillis();
        String name = cookie.optString("name", "");
        String domain = cookie.optString("domain", "");
        String path = cookie.optString("path", "/");
        List<JSONObject> existing = loadJar(ctx, jarId, persistent);
        List<JSONObject> next = new ArrayList<>();
        for (JSONObject c : existing) {
            if (!(name.equals(c.optString("name")) && domain.equals(c.optString("domain")) && path.equals(c.optString("path")))) {
                next.add(c);
            }
        }
        if (cookie.isNull("expiresEpochMs") || cookie.optLong("expiresEpochMs", Long.MAX_VALUE) > now) {
            next.add(cookie);
        }
        saveJar(ctx, jarId, persistent, next);
    }

    private synchronized List<JSONObject> queryCookies(Context ctx, String jarId, boolean persistent, URL url) {
        long now = System.currentTimeMillis();
        boolean isHttps = "https".equalsIgnoreCase(url.getProtocol());
        String host = url.getHost();
        String path = url.getPath() == null || url.getPath().isEmpty() ? "/" : url.getPath();
        List<JSONObject> out = new ArrayList<>();
        for (JSONObject c : loadJar(ctx, jarId, persistent)) {
            boolean sec = c.optBoolean("secure", false);
            if (sec && !isHttps) continue;
            if (!c.isNull("expiresEpochMs") && now >= c.optLong("expiresEpochMs", 0L)) continue;
            if (!domainMatches(host, c.optString("domain", ""))) continue;
            if (!pathMatches(path, c.optString("path", "/"))) continue;
            out.add(c);
        }
        return out;
    }

    private void captureSetCookies(Context ctx, HttpURLConnection conn, URL url, String jarId, boolean persistent) {
        Map<String, List<String>> fields = conn.getHeaderFields();
        if (fields == null) return;
        for (Map.Entry<String, List<String>> e : fields.entrySet()) {
            if (e.getKey() == null || !e.getKey().equalsIgnoreCase("set-cookie")) continue;
            for (String raw : e.getValue()) {
                JSONObject parsed = parseSetCookie(raw, url);
                if (parsed != null) setCookie(ctx, jarId, persistent, parsed);
            }
        }
    }

    private static JSONObject parseSetCookie(String raw, URL url) {
        if (raw == null) return null;
        String[] parts = raw.split(";");
        if (parts.length == 0) return null;
        int eq = parts[0].indexOf('=');
        if (eq <= 0) return null;
        String name = parts[0].substring(0, eq).trim();
        String value = parts[0].substring(eq + 1).trim();
        if (name.isEmpty()) return null;
        try {
            JSONObject c = new JSONObject();
            c.put("name", name);
            c.put("value", value);
            c.put("domain", url.getHost().toLowerCase(Locale.ROOT));
            c.put("path", "/");
            c.put("expiresEpochMs", JSONObject.NULL);
            c.put("secure", false);
            c.put("httpOnly", false);
            c.put("sameSite", "lax");
            for (int i = 1; i < parts.length; i++) {
                String p = parts[i].trim();
                int sep = p.indexOf('=');
                String k = (sep >= 0 ? p.substring(0, sep) : p).trim().toLowerCase(Locale.ROOT);
                String v = sep >= 0 ? p.substring(sep + 1).trim() : "";
                if (k.equals("domain") && !v.isEmpty()) {
                    String clean = (v.startsWith(".") ? v.substring(1) : v).toLowerCase(Locale.ROOT);
                    if (domainMatches(url.getHost(), clean)) c.put("domain", clean);
                } else if (k.equals("path") && v.startsWith("/")) {
                    c.put("path", v);
                } else if (k.equals("max-age") && v.matches("-?[0-9]+")) {
                    long secs = Long.parseLong(v);
                    c.put("expiresEpochMs", secs <= 0 ? 0L : System.currentTimeMillis() + secs * 1000L);
                } else if (k.equals("secure")) {
                    c.put("secure", true);
                } else if (k.equals("httponly")) {
                    c.put("httpOnly", true);
                } else if (k.equals("samesite")) {
                    String lv = v.toLowerCase(Locale.ROOT);
                    if (lv.equals("strict") || lv.equals("lax") || lv.equals("none")) c.put("sameSite", lv);
                }
            }
            return c;
        } catch (Exception e) {
            return null;
        }
    }

    private static byte[] buildMultipart(String boundary, JSONArray parts) throws Exception {
        if (boundary == null || boundary.length() < 16 || boundary.length() > 70) {
            throw new IllegalArgumentException("invalid multipart boundary");
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (int i = 0; i < parts.length(); i++) {
            JSONObject p = parts.getJSONObject(i);
            String name = p.getString("name");
            String ct = p.optString("contentType", "application/octet-stream");
            String fn = p.has("filename") && !p.isNull("filename") ? p.getString("filename") : null;
            byte[] data = TransportHttp.decode64(p.optString("dataBase64", ""));
            StringBuilder hdr = new StringBuilder();
            hdr.append("--").append(boundary).append("\r\n");
            hdr.append("Content-Disposition: form-data; name=\"").append(esc(name)).append("\"");
            if (fn != null) hdr.append("; filename=\"").append(esc(fn)).append("\"");
            hdr.append("\r\nContent-Type: ").append(ct).append("\r\n\r\n");
            out.write(hdr.toString().getBytes(StandardCharsets.UTF_8));
            out.write(data);
            out.write("\r\n".getBytes(StandardCharsets.UTF_8));
            if (out.size() > 67108864) throw new IllegalArgumentException("multipart limit");
        }
        out.write(("--" + boundary + "--\r\n").getBytes(StandardCharsets.UTF_8));
        return out.toByteArray();
    }

    private static String esc(String s) {
        return s.replace("\\", "%5C").replace("\r", "%0D").replace("\n", "%0A").replace("\"", "%22");
    }

    public boolean invoke(Context ctx, String method, String payload, Callback cb) {
        try {
            switch (method) {
                case "capabilities.transfer.v2":
                    cb.complete("http-transfer-get-head-post-put-delete-options.v2", 0, null);
                    return true;
                case "abort.transfer.v2": {
                    JSONObject p = new JSONObject(payload);
                    String tok = p.getString("tokenId");
                    List<HttpURLConnection> toClose;
                    boolean found;
                    synchronized (abortGroups) {
                        AbortGroup g = abortGroups.get(tok);
                        found = g != null;
                        toClose = new ArrayList<>();
                        if (g != null) {
                            g.aborted = true;
                            toClose.addAll(g.conns);
                        }
                    }
                    for (HttpURLConnection c : toClose) { try { c.disconnect(); } catch (Exception ignored) {} }
                    cb.complete(found ? "1" : "0", 0, null);
                    return true;
                }
                case "upload.open.v2": {
                    JSONObject p = new JSONObject(payload);
                    String uid = "up-" + UUID.randomUUID().toString();
                    synchronized (uploads) {
                        if (uploads.size() >= 16) { cb.complete(null, 4, "upload concurrency limit"); return true; }
                        uploads.put(uid, new StagedUpload(p.optString("contentType", "application/octet-stream")));
                    }
                    JSONObject res = new JSONObject();
                    res.put("uploadId", uid);
                    cb.complete(res.toString(), 0, null);
                    return true;
                }
                case "upload.chunk.v2": {
                    JSONObject p = new JSONObject(payload);
                    String uid = p.getString("uploadId");
                    byte[] chunk = TransportHttp.decode64(p.optString("dataBase64", ""));
                    int total;
                    synchronized (uploads) {
                        StagedUpload u = uploads.get(uid);
                        if (u == null || u.finished) { cb.complete(null, 3, "unknown uploadId"); return true; }
                        if (u.data.size() + chunk.length > 67108864) { cb.complete(null, 3, "upload limit exceeded"); return true; }
                        u.data.write(chunk);
                        total = u.data.size();
                    }
                    JSONObject res = new JSONObject();
                    res.put("totalBytes", total);
                    cb.complete(res.toString(), 0, null);
                    return true;
                }
                case "upload.finish.v2": {
                    JSONObject p = new JSONObject(payload);
                    String uid = p.getString("uploadId");
                    int total;
                    synchronized (uploads) {
                        StagedUpload u = uploads.get(uid);
                        if (u == null) { cb.complete(null, 3, "unknown uploadId"); return true; }
                        u.finished = true;
                        total = u.data.size();
                    }
                    JSONObject res = new JSONObject();
                    res.put("totalBytes", total);
                    cb.complete(res.toString(), 0, null);
                    return true;
                }
                case "cookies.set.v2": {
                    JSONObject p = new JSONObject(payload);
                    setCookie(ctx, p.getString("jarId"), p.optBoolean("persistent", true), p.getJSONObject("cookie"));
                    cb.complete("1", 0, null);
                    return true;
                }
                case "cookies.get.v2": {
                    JSONObject p = new JSONObject(payload);
                    List<JSONObject> list = queryCookies(ctx, p.getString("jarId"), p.optBoolean("persistent", true), new URL(p.getString("url")));
                    JSONObject res = new JSONObject();
                    JSONArray arr = new JSONArray();
                    for (JSONObject c : list) arr.put(c);
                    res.put("cookies", arr);
                    cb.complete(res.toString(), 0, null);
                    return true;
                }
                case "cookies.clear.v2": {
                    JSONObject p = new JSONObject(payload);
                    saveJar(ctx, p.getString("jarId"), p.optBoolean("persistent", true), new ArrayList<>());
                    cb.complete("1", 0, null);
                    return true;
                }
                case "transfer.v2": {
                    JSONObject req = new JSONObject(payload);
                    WORKERS.execute(() -> runTransfer(ctx, req, cb));
                    return true;
                }
                default:
                    return false;
            }
        } catch (Exception e) {
            cb.complete(null, 3, e.getMessage() == null ? "invalid transfer.v2 args" : e.getMessage());
            return true;
        }
    }

    private void runTransfer(Context ctx, JSONObject req, Callback cb) {
        String id = req.optString("id", "");
        String tok = req.optString("abortToken", id);
        HttpURLConnection conn = null;
        AbortGroup group;
        synchronized (abortGroups) {
            group = abortGroups.computeIfAbsent(tok, k -> new AbortGroup());
            if (group.aborted) { cb.complete(null, 5, "CANCELLED_UNKNOWN_OUTCOME"); return; }
        }
        try {
            if (!"lakeport.transfer.request/2".equals(req.optString("schema"))) {
                cb.complete(null, 3, "invalid transfer schema");
                return;
            }
            String method = req.optString("method", "GET").toUpperCase(Locale.ROOT);
            if ("PATCH".equals(method)) { cb.complete(null, 4, "PATCH unavailable on HttpURLConnection"); return; }
            URL url = new URL(req.getString("url"));
            int timeoutMs = req.optInt("timeoutMs", 30000);
            int maxResp = req.optInt("maxResponseBytes", 8388608);
            boolean follow = req.optBoolean("followRedirects", true);
            boolean reportProgress = req.optBoolean("reportProgress", false);

            byte[] bodyBytes = null;
            String forcedContentType = null;
            JSONObject bodyObj = req.optJSONObject("body");
            if (bodyObj != null) {
                String kind = bodyObj.optString("kind", "empty");
                if ("bytes".equals(kind)) {
                    bodyBytes = TransportHttp.decode64(bodyObj.optString("dataBase64", ""));
                } else if ("multipart".equals(kind)) {
                    String boundary = bodyObj.getString("boundary");
                    bodyBytes = buildMultipart(boundary, bodyObj.getJSONArray("parts"));
                    forcedContentType = "multipart/form-data; boundary=" + boundary;
                } else if ("chunkedUpload".equals(kind)) {
                    String uid = bodyObj.getString("uploadId");
                    StagedUpload staged;
                    synchronized (uploads) { staged = uploads.remove(uid); }
                    if (staged == null) { cb.complete(null, 3, "unknown uploadId"); return; }
                    bodyBytes = staged.data.toByteArray();
                    forcedContentType = staged.contentType;
                }
            }

            JSONObject cp = req.optJSONObject("cookiePolicy");
            String mode = cp != null ? cp.optString("mode", "omit") : "omit";
            String jarId = cp != null ? cp.optString("jarId", "") : "";
            boolean useJar = ("ephemeral".equals(mode) || "persistent".equals(mode)) && !jarId.isEmpty();
            boolean persistentJar = "persistent".equals(mode);

            conn = (HttpURLConnection) url.openConnection();
            synchronized (abortGroups) {
                if (group.aborted) { conn.disconnect(); cb.complete(null, 5, "CANCELLED_UNKNOWN_OUTCOME"); return; }
                group.conns.add(conn);
            }
            conn.setRequestMethod(method);
            conn.setConnectTimeout(timeoutMs);
            conn.setReadTimeout(timeoutMs);
            conn.setInstanceFollowRedirects(follow);
            conn.setUseCaches(false);

            boolean hasContentType = false;
            JSONArray hdrs = req.optJSONArray("headers");
            if (hdrs != null) {
                for (int i = 0; i < hdrs.length(); i++) {
                    JSONArray pair = hdrs.getJSONArray(i);
                    String k = pair.getString(0), v = pair.getString(1);
                    if (k.equalsIgnoreCase("content-type")) hasContentType = true;
                    conn.addRequestProperty(k, v);
                }
            }
            if (forcedContentType != null && !hasContentType) {
                conn.setRequestProperty("Content-Type", forcedContentType);
            }
            if (useJar) {
                List<JSONObject> matched = queryCookies(ctx, jarId, persistentJar, url);
                if (!matched.isEmpty()) {
                    StringBuilder sb = new StringBuilder();
                    for (int i = 0; i < matched.size(); i++) {
                        if (i > 0) sb.append("; ");
                        sb.append(matched.get(i).getString("name")).append("=").append(matched.get(i).getString("value"));
                    }
                    conn.setRequestProperty("Cookie", sb.toString());
                }
            }

            long uploaded = 0;
            if (bodyBytes != null && !method.equals("GET") && !method.equals("HEAD")) {
                conn.setDoOutput(true);
                conn.setFixedLengthStreamingMode(bodyBytes.length);
                try (OutputStream os = conn.getOutputStream()) {
                    int off = 0;
                    while (off < bodyBytes.length) {
                        if (group.aborted) throw new InterruptedException("aborted");
                        int step = Math.min(8192, bodyBytes.length - off);
                        os.write(bodyBytes, off, step);
                        off += step;
                        uploaded = off;
                        if (reportProgress) emitProgress(id, "uploading", uploaded, (long) bodyBytes.length);
                    }
                    os.flush();
                }
            }

            int status = conn.getResponseCode();
            URL finalUrl = conn.getURL() != null ? conn.getURL() : url;
            if (useJar) captureSetCookies(ctx, conn, finalUrl, jarId, persistentJar);

            long contentLength = conn.getContentLengthLong();
            Long totalDown = contentLength >= 0 ? contentLength : null;
            InputStream is = status >= 400 ? conn.getErrorStream() : conn.getInputStream();
            ByteArrayOutputStream respBytes = new ByteArrayOutputStream();
            if (is != null) {
                try (InputStream in = is) {
                    byte[] buf = new byte[8192];
                    int n;
                    while ((n = in.read(buf)) >= 0) {
                        if (group.aborted) throw new InterruptedException("aborted");
                        if (respBytes.size() + n > maxResp) { cb.complete(null, 6, "RESPONSE_LIMIT"); return; }
                        respBytes.write(buf, 0, n);
                        if (reportProgress) emitProgress(id, "downloading", respBytes.size(), totalDown);
                    }
                }
            }
            if (reportProgress) emitProgress(id, "complete", respBytes.size(), totalDown != null ? totalDown : (long) respBytes.size());

            JSONArray respHdrs = new JSONArray();
            Map<String, List<String>> hf = conn.getHeaderFields();
            if (hf != null) {
                for (Map.Entry<String, List<String>> e : hf.entrySet()) {
                    if (e.getKey() == null || e.getKey().equalsIgnoreCase("set-cookie")) continue;
                    for (String v : e.getValue()) {
                        JSONArray pair = new JSONArray();
                        pair.put(e.getKey());
                        pair.put(v);
                        respHdrs.put(pair);
                    }
                }
            }
            byte[] finalBody = respBytes.toByteArray();
            JSONObject out = new JSONObject();
            out.put("status", status);
            out.put("url", finalUrl.toString());
            out.put("headers", respHdrs);
            out.put("bodyBase64", TransportHttp.encode64(finalBody));
            out.put("bytesUploaded", uploaded);
            out.put("bytesDownloaded", finalBody.length);
            cb.complete(out.toString(), 0, null);
        } catch (Exception e) {
            if (group.aborted) cb.complete(null, 5, "CANCELLED_UNKNOWN_OUTCOME");
            else cb.complete(null, 6, e.getMessage() == null ? "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME" : e.getMessage());
        } finally {
            if (conn != null) {
                try { conn.disconnect(); } catch (Exception ignored) {}
                synchronized (abortGroups) {
                    group.conns.remove(conn);
                    if (group.conns.isEmpty()) abortGroups.remove(tok);
                }
            }
        }
    }
}
