package dev.lakeport.runtime.session;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Live HMR Server-Sent Events (SSE) client for hot-swapping {@code bundle.lpcss} without resetting
 * {@code LakeportSession} state.
 *
 * <p>Runs on a daemon background thread, sends {@code Accept: text/event-stream}, reads {@code data:} lines
 * with exponential reconnect backoff, fetches {@code <baseUrl>/bundle.lpcss} on reload events, posts the exact stylesheet bytes to the UI thread. Admission and parsing occur in the shared C frame build.
 */
public final class HmrClient {
    public interface Listener {
        void onStylesheetReloaded(byte[] bytes);
    }

    public interface MainDispatcher {
        void post(Runnable action);
    }

    private static final AtomicInteger THREAD_SEQ = new AtomicInteger(1);
    private static final long INITIAL_BACKOFF_MS = 250L;
    private static final long MAX_BACKOFF_MS = 5_000L;

    private final String configuredUrl;
    private final String baseUrl;
    private final Listener listener;
    private final MainDispatcher dispatcher;

    private final AtomicInteger deliveryGeneration = new AtomicInteger();
    private volatile boolean running;
    private volatile HttpURLConnection activeSseConnection;
    private Thread worker;

    public HmrClient(String hmrUrl, MainDispatcher dispatcher, Listener listener) {
        if (hmrUrl == null || hmrUrl.trim().isEmpty()) {
            throw new IllegalArgumentException("hmrUrl must be non-empty");
        }
        if (dispatcher == null || listener == null) {
            throw new IllegalArgumentException("dispatcher and listener are required");
        }
        this.configuredUrl = stripTrailingSlash(hmrUrl.trim());
        this.baseUrl = deriveBaseUrl(this.configuredUrl);
        this.dispatcher = dispatcher;
        this.listener = listener;
    }

    public String baseUrl() { return baseUrl; }

    public String configuredUrl() { return configuredUrl; }

    static String stripTrailingSlash(String u) {
        int end = u.length();
        while (end > 0 && u.charAt(end - 1) == '/') end--;
        return u.substring(0, end);
    }

    static String deriveBaseUrl(String trimmed) {
        String[] suffixes = {"/__lakeport_hmr","/__hmr/events", "/hmr/events", "/__hmr", "/events", "/sse", "/hmr"};
        for (String suf : suffixes) {
            if (trimmed.endsWith(suf) && trimmed.length() > suf.length() + 7) {
                return trimmed.substring(0, trimmed.length() - suf.length());
            }
        }
        return trimmed;
    }

    public synchronized void start() {
        if (running) return;
        running = true;
        Thread t = new Thread(this::runLoop, "lakeport-hmr-sse-" + THREAD_SEQ.getAndIncrement());
        t.setDaemon(true);
        worker = t;
        t.start();
    }

    public synchronized void stop() {
        running = false;
        deliveryGeneration.incrementAndGet();
        HttpURLConnection conn = activeSseConnection;
        activeSseConnection = null;
        if (conn != null) {
            try {
                conn.disconnect();
            } catch (RuntimeException ignored) {
            }
        }
        Thread t = worker;
        worker = null;
        if (t != null) {
            t.interrupt();
        }
    }

    public boolean isRunning() { return running; }

    private void runLoop() {
        long backoff = INITIAL_BACKOFF_MS;
        boolean useEventsSuffixFallback = false;
        while (running && !Thread.currentThread().isInterrupted()) {
            String target = useEventsSuffixFallback && configuredUrl.equals(baseUrl)
                    ? baseUrl + "/__lakeport_hmr"
                    : configuredUrl;
            try {
                boolean connectedOk = streamSse(target);
                if (connectedOk) {
                    backoff = INITIAL_BACKOFF_MS;
                }
            } catch (FallbackToEventsPathException f) {
                useEventsSuffixFallback = true;
                continue;
            } catch (IOException | RuntimeException ignored) {
                if (configuredUrl.equals(baseUrl) && !useEventsSuffixFallback) {
                    useEventsSuffixFallback = true;
                }
            }
            if (!running || Thread.currentThread().isInterrupted()) break;
            try {
                Thread.sleep(backoff);
            } catch (InterruptedException ie) {
                Thread.currentThread().interrupt();
                break;
            }
            backoff = Math.min(MAX_BACKOFF_MS, backoff * 2L);
        }
    }

    private static final class FallbackToEventsPathException extends IOException {
        private static final long serialVersionUID = 1L;
    }

    private boolean streamSse(String sseUrl) throws IOException {
        HttpURLConnection conn = (HttpURLConnection) new URL(sseUrl).openConnection();
        activeSseConnection = conn;
        try {
            conn.setConnectTimeout(5_000);
            conn.setReadTimeout(0); // SSE stream stays open indefinitely
            conn.setUseCaches(false);
            conn.setRequestMethod("GET");
            conn.setRequestProperty("Accept", "text/event-stream");
            conn.setRequestProperty("Cache-Control", "no-cache");
            int status = conn.getResponseCode();
            if (status == 404 && sseUrl.equals(baseUrl)) {
                throw new FallbackToEventsPathException();
            }
            if (status < 200 || status >= 300) {
                throw new IOException("SSE status " + status);
            }
            String ct = conn.getContentType();
            if (ct != null && !ct.toLowerCase().contains("event-stream") && sseUrl.equals(baseUrl)) {
                throw new FallbackToEventsPathException();
            }
            InputStream in = conn.getInputStream();
            BufferedReader reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8));
            StringBuilder dataBuf = new StringBuilder();
            String eventType = "";
            String line;
            while (running && (line = reader.readLine()) != null) {
                if (line.isEmpty()) {
                    if (dataBuf.length() > 0) {
                        String payload = dataBuf.toString().trim();
                        dataBuf = new StringBuilder();
                        handleSseEvent(eventType, payload);
                    }
                    eventType = "";
                } else if (line.startsWith(":")) {
                    // SSE comment / heartbeat
                } else if (line.startsWith("event:")) {
                    eventType = line.substring(6).trim();
                } else if (line.startsWith("data:")) {
                    if (dataBuf.length() > 0) dataBuf.append('\n');
                    dataBuf.append(line.substring(5).trim());
                }
            }
            if (running && dataBuf.length() > 0) {
                handleSseEvent(eventType, dataBuf.toString().trim());
            }
            return true;
        } finally {
            if (activeSseConnection == conn) activeSseConnection = null;
            conn.disconnect();
        }
    }

    private void handleSseEvent(String eventType, String data) {
        if (!running) return;
        String lower = data.toLowerCase();
        if ("ping".equals(lower) || "heartbeat".equals(lower) || "keepalive".equals(lower)
                || "ping".equalsIgnoreCase(eventType) || "heartbeat".equalsIgnoreCase(eventType)) {
            return;
        }
        // Canonical behavior candidates are not stylesheet admission.
        if (data.startsWith("{") && !data.startsWith("{\"type\":\"css\",")) return;
        try {
            fetchAndApplyNow();
        } catch (IOException | RuntimeException ignored) {
            // Keep SSE connection alive if one transient bundle fetch/parse fails.
        }
    }

    /** Fetch exact bytes; the owning C engine validates a candidate before publication. */
    public byte[] fetchAndApplyNow() throws IOException {
        int generation=deliveryGeneration.incrementAndGet();
        byte[] bytes=fetchBundleBytes(baseUrl+"/bundle.lpcss");
        dispatcher.post(()->{if(deliveryGeneration.get()==generation) listener.onStylesheetReloaded(bytes.clone());});
        return bytes;
    }

    static byte[] fetchBundleBytes(String bundleUrl) throws IOException {
        HttpURLConnection conn = (HttpURLConnection) new URL(bundleUrl).openConnection();
        try {
            conn.setConnectTimeout(5_000);
            conn.setReadTimeout(10_000);
            conn.setUseCaches(false);
            conn.setRequestMethod("GET");
            int code = conn.getResponseCode();
            if (code < 200 || code >= 300) {
                throw new IOException("HMR bundle HTTP " + code);
            }
            InputStream in = conn.getInputStream();
            try {
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0) {
                    bos.write(buf, 0, n);
                }
                return bos.toByteArray();
            } finally {
                in.close();
            }
        } finally {
            conn.disconnect();
        }
    }
}
