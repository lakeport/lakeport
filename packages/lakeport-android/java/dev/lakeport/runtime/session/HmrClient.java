package dev.lakeport.runtime.session;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Live HMR Server-Sent Events (SSE) client for hot-swapping {@code bundle.lpcss} and coordinating
 * code/module reload notifications with IME composition deferral and effect cancel/rebind hooks.
 *
 * <p>Runs on a daemon background thread, sends {@code Accept: text/event-stream}, reads {@code data:} lines
 * with exponential reconnect backoff, fetches {@code <baseUrl>/bundle.lpcss} on CSS reload events, and
 * dispatches code/module reload events ({@code type} / {@code event} in {@code module}, {@code code},
 * {@code reload}, {@code wasm}, {@code behavior}) to the main thread. When an active IME composing span
 * is detected via {@link ComposingStateProvider} (or {@link #isEditTextComposing}), code reloads are
 * queued (latest supersedes stale) and flushed only after composition ends, bracketed by explicit
 * {@link EffectLifecycleHook#cancelEffects()} and {@link EffectLifecycleHook#rebindEffects()} callbacks.
 */
public final class HmrClient {
    public interface Listener {
        void onStylesheetReloaded(byte[] bytes);
    }

    public interface MainDispatcher {
        void post(Runnable action);
    }

    /** Optional dispatcher extension supporting delayed retry polling while IME composition is active. */
    public interface DelayedDispatcher extends MainDispatcher {
        void postDelayed(Runnable action, long delayMs);
    }

    /** Immutable descriptor for a code/module HMR reload event delivered over SSE. */
    public static final class CodeReloadEvent {
        public final String kind;
        public final long sequence;
        public final String rawPayload;
        public final String sha256;
        public final String url;

        public CodeReloadEvent(String kind, long sequence, String rawPayload, String sha256, String url) {
            this.kind = kind;
            this.sequence = sequence;
            this.rawPayload = rawPayload;
            this.sha256 = sha256;
            this.url = url;
        }
    }

    /** Callback invoked on the main thread when a code/module reload is ready to swap. */
    public interface CodeReloadListener {
        void onCodeReload(CodeReloadEvent event);
    }

    /** Reports whether a focused text control currently has an active IME composing span. */
    public interface ComposingStateProvider {
        boolean isImeComposing();
    }

    /** Explicit lifecycle hook invoked around a code/module reload swap to cancel and rebind effects. */
    public interface EffectLifecycleHook {
        void cancelEffects();
        void rebindEffects();
    }

    private static final AtomicInteger THREAD_SEQ = new AtomicInteger(1);
    private static final long INITIAL_BACKOFF_MS = 250L;
    private static final long MAX_BACKOFF_MS = 5_000L;
    private static final long DEFAULT_DEFERRAL_POLL_MS = 60L;

    private final String configuredUrl;
    private final String baseUrl;
    private final Listener listener;
    private final MainDispatcher dispatcher;

    private final AtomicInteger deliveryGeneration = new AtomicInteger();
    private final AtomicInteger codeDeliveryGeneration = new AtomicInteger();
    private final AtomicLong codeReloadSequence = new AtomicLong();
    private volatile boolean running;
    private volatile HttpURLConnection activeSseConnection;
    private Thread worker;

    private volatile CodeReloadListener codeReloadListener;
    private volatile ComposingStateProvider composingStateProvider;
    private volatile EffectLifecycleHook effectLifecycleHook;
    private volatile long deferralPollMs = DEFAULT_DEFERRAL_POLL_MS;

    private final Object deferredLock = new Object();
    private CodeReloadEvent deferredCodeReload;
    private int deferredCodeGeneration;
    private boolean deferralRetryScheduled;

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

    public HmrClient setCodeReloadListener(CodeReloadListener codeReloadListener) {
        this.codeReloadListener = codeReloadListener;
        return this;
    }

    public HmrClient setComposingStateProvider(ComposingStateProvider composingStateProvider) {
        this.composingStateProvider = composingStateProvider;
        return this;
    }

    public HmrClient setEffectLifecycleHook(EffectLifecycleHook effectLifecycleHook) {
        this.effectLifecycleHook = effectLifecycleHook;
        return this;
    }

    public HmrClient setDeferralPollMs(long pollMs) {
        if (pollMs <= 0L) throw new IllegalArgumentException("pollMs must be > 0");
        this.deferralPollMs = pollMs;
        return this;
    }

    /** Android helper checking whether an {@link android.widget.EditText} has an active IME composing span. */
    public static boolean isEditTextComposing(android.widget.EditText editText) {
        if (editText == null) return false;
        android.text.Editable editable = editText.getText();
        return editable != null && android.view.inputmethod.BaseInputConnection.getComposingSpanStart(editable) >= 0;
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
        codeDeliveryGeneration.incrementAndGet();
        synchronized (deferredLock) {
            deferredCodeReload = null;
            deferredCodeGeneration = 0;
            deferralRetryScheduled = false;
        }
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

    /** True if a code/module reload is currently queued waiting for IME composition to finish. */
    public boolean hasDeferredCodeReload() {
        synchronized (deferredLock) {
            return deferredCodeReload != null && deferredCodeGeneration == codeDeliveryGeneration.get();
        }
    }

    /**
     * Attempts to flush a queued code/module reload on the caller's thread (expected to be the main thread).
     * Returns {@code true} if a deferred reload was delivered, {@code false} if none was queued, if the
     * reload was superseded/stopped, or if IME composition is still active.
     */
    public boolean flushDeferredCodeReload() {
        CodeReloadEvent pending;
        int gen;
        synchronized (deferredLock) {
            pending = deferredCodeReload;
            gen = deferredCodeGeneration;
            if (pending == null) return false;
            if (codeDeliveryGeneration.get() != gen) {
                deferredCodeReload = null;
                deferredCodeGeneration = 0;
                deferralRetryScheduled = false;
                return false;
            }
        }
        ComposingStateProvider check = composingStateProvider;
        if (check != null && check.isImeComposing()) {
            scheduleDeferredRetry();
            return false;
        }
        synchronized (deferredLock) {
            if (deferredCodeReload != pending || deferredCodeGeneration != gen || codeDeliveryGeneration.get() != gen) {
                return false;
            }
            deferredCodeReload = null;
            deferredCodeGeneration = 0;
            deferralRetryScheduled = false;
        }
        applyCodeReloadNow(pending);
        return true;
    }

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
            if (ct != null && !ct.toLowerCase(Locale.ROOT).contains("event-stream") && sseUrl.equals(baseUrl)) {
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

    private static boolean isCodeReloadKind(String kind) {
        if (kind == null || kind.isEmpty()) return false;
        String k = kind.trim().toLowerCase(Locale.ROOT);
        return "module".equals(k) || "code".equals(k) || "reload".equals(k)
                || "wasm".equals(k) || "behavior".equals(k);
    }

    /** Zero-dependency JSON string property extractor for flat SSE control messages. */
    static String extractJsonString(String json, String key) {
        if (json == null || key == null) return null;
        String needle = "\"" + key + "\"";
        int idx = 0;
        while ((idx = json.indexOf(needle, idx)) >= 0) {
            int pos = idx + needle.length();
            while (pos < json.length() && Character.isWhitespace(json.charAt(pos))) pos++;
            if (pos < json.length() && json.charAt(pos) == ':') {
                pos++;
                while (pos < json.length() && Character.isWhitespace(json.charAt(pos))) pos++;
                if (pos < json.length() && json.charAt(pos) == '"') {
                    StringBuilder sb = new StringBuilder();
                    pos++;
                    while (pos < json.length()) {
                        char c = json.charAt(pos++);
                        if (c == '"') return sb.toString();
                        if (c == '\\' && pos < json.length()) {
                            char esc = json.charAt(pos++);
                            if (esc == '"' || esc == '\\' || esc == '/') sb.append(esc);
                            else if (esc == 'n') sb.append('\n');
                            else if (esc == 'r') sb.append('\r');
                            else if (esc == 't') sb.append('\t');
                            else sb.append(esc);
                        } else {
                            sb.append(c);
                        }
                    }
                }
            }
            idx += needle.length();
        }
        return null;
    }

    /** Handles a single parsed SSE event; package-private for deterministic unit tests. */
    void processSseEvent(String eventType, String data) {
        if (data == null) return;
        String trimmed = data.trim();
        String lower = trimmed.toLowerCase(Locale.ROOT);
        if ("ping".equals(lower) || "heartbeat".equals(lower) || "keepalive".equals(lower)
                || "ping".equalsIgnoreCase(eventType) || "heartbeat".equalsIgnoreCase(eventType)) {
            return;
        }
        String jsonType = trimmed.startsWith("{") ? extractJsonString(trimmed, "type") : null;
        if (isCodeReloadKind(jsonType) || isCodeReloadKind(eventType)) {
            String kind = isCodeReloadKind(jsonType)
                    ? jsonType.trim().toLowerCase(Locale.ROOT)
                    : eventType.trim().toLowerCase(Locale.ROOT);
            enqueueCodeReload(kind, trimmed);
            return;
        }
        if (trimmed.startsWith("{")) {
            if (!"css".equalsIgnoreCase(jsonType)) return;
        }
        try {
            fetchAndApplyNow();
        } catch (IOException | RuntimeException ignored) {
            // Keep SSE connection alive if one transient bundle fetch/parse fails.
        }
    }

    private void handleSseEvent(String eventType, String data) {
        if (!running) return;
        processSseEvent(eventType, data);
    }

    private void enqueueCodeReload(String kind, String rawPayload) {
        int gen = codeDeliveryGeneration.incrementAndGet();
        long seq = codeReloadSequence.incrementAndGet();
        String sha = extractJsonString(rawPayload, "sha256");
        if (sha == null) sha = extractJsonString(rawPayload, "moduleSha256");
        String url = extractJsonString(rawPayload, "url");
        if (url == null) url = extractJsonString(rawPayload, "moduleUrl");
        if (url == null) url = extractJsonString(rawPayload, "wasmUrl");
        CodeReloadEvent event = new CodeReloadEvent(kind, seq, rawPayload, sha, url);
        dispatcher.post(() -> deliverCodeReloadOnMain(event, gen));
    }

    private void deliverCodeReloadOnMain(CodeReloadEvent event, int gen) {
        if (codeDeliveryGeneration.get() != gen) return;
        ComposingStateProvider check = composingStateProvider;
        if (check != null && check.isImeComposing()) {
            synchronized (deferredLock) {
                if (codeDeliveryGeneration.get() != gen) return;
                deferredCodeReload = event;
                deferredCodeGeneration = gen;
            }
            scheduleDeferredRetry();
            return;
        }
        synchronized (deferredLock) {
            if (deferredCodeGeneration <= gen) {
                deferredCodeReload = null;
                deferredCodeGeneration = 0;
                deferralRetryScheduled = false;
            }
        }
        applyCodeReloadNow(event);
    }

    private void scheduleDeferredRetry() {
        if (!(dispatcher instanceof DelayedDispatcher)) return;
        synchronized (deferredLock) {
            if (deferralRetryScheduled || deferredCodeReload == null) return;
            deferralRetryScheduled = true;
        }
        ((DelayedDispatcher) dispatcher).postDelayed(() -> {
            synchronized (deferredLock) {
                deferralRetryScheduled = false;
            }
            flushDeferredCodeReload();
        }, deferralPollMs);
    }

    private void applyCodeReloadNow(CodeReloadEvent event) {
        CodeReloadListener cb = codeReloadListener;
        if (cb == null) return;
        EffectLifecycleHook hook = effectLifecycleHook;
        if (hook != null) hook.cancelEffects();
        try {
            cb.onCodeReload(event);
        } finally {
            if (hook != null) hook.rebindEffects();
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
