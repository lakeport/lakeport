package dev.lakeport.plugins.media;

import android.annotation.SuppressLint;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import dev.lakeport.runtime.plugin.LakeportPluginCallback;
import dev.lakeport.runtime.plugin.LakeportPluginEventSink;
import dev.lakeport.runtime.plugin.NativeProperties;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Embedded WebView Surface & Bidirectional {@code postMessage} Bridge — Android ({@code dev.lakeport.media.webview}).
 */
public final class MediaWebView {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final ConcurrentHashMap<String, WebView> VIEWS = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, List<String>> ALLOWED_ORIGINS = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, CopyOnWriteArrayList<LakeportPluginEventSink>> SUBS = new ConcurrentHashMap<>();

    public static boolean validUrl(String url) {
        if (url == null || url.length() > 8192) return false;
        String low = url.toLowerCase();
        return (low.startsWith("https://") && url.length() > 8) || (low.startsWith("http://") && url.length() > 7);
    }

    private static final class BridgeObject {
        private final String viewId;
        private final WebView webView;
        BridgeObject(String viewId, WebView webView) {
            this.viewId = viewId;
            this.webView = webView;
        }
        @JavascriptInterface
        public void postMessage(String channel, String payloadJson) {
            MAIN.post(() -> {
                String url = webView.getUrl();
                String origin = "";
                if (url != null) {
                    android.net.Uri u = android.net.Uri.parse(url);
                    if (u.getScheme() != null && u.getHost() != null) {
                        origin = u.getScheme() + "://" + u.getHost() + (u.getPort() > 0 ? (":" + u.getPort()) : "");
                    }
                }
                List<String> allow = ALLOWED_ORIGINS.get(viewId);
                if (allow != null && !allow.isEmpty() && !allow.contains(origin)) return;
                try {
                    JSONObject msg = new JSONObject();
                    msg.put("viewId", viewId);
                    msg.put("origin", origin);
                    msg.put("channel", channel != null ? channel : "default");
                    msg.put("payloadJson", payloadJson != null ? payloadJson : "null");
                    CopyOnWriteArrayList<LakeportPluginEventSink> list = SUBS.get(viewId);
                    if (list != null) {
                        String wire = msg.toString();
                        for (LakeportPluginEventSink sink : list) sink.emit(wire);
                    }
                } catch (Exception ignored) {}
            });
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    public static WebView create(Context context, NativeProperties props) {
        WebView wv = new WebView(context);
        String vid = props != null ? props.getString("viewId") : null;
        if (vid == null || vid.isEmpty()) vid = "wv-" + System.identityHashCode(wv);
        wv.setTag(vid);
        WebSettings settings = wv.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        wv.setWebViewClient(new WebViewClient());
        wv.addJavascriptInterface(new BridgeObject(vid, wv), "LakeportBridge");
        VIEWS.put(vid, wv);
        update(wv, props);
        return wv;
    }

    public static void update(WebView wv, NativeProperties props) {
        if (props == null) return;
        String url = props.getString("url");
        if (url != null && validUrl(url)) wv.loadUrl(url);
        String html = props.getString("html");
        if (html != null) wv.loadDataWithBaseURL(props.getString("baseUrl"), html, "text/html", "UTF-8", null);
    }

    public static void dispose(WebView wv) {
        Object tag = wv.getTag();
        if (tag instanceof String) {
            VIEWS.remove(tag);
            ALLOWED_ORIGINS.remove(tag);
        }
        wv.destroy();
    }

    public static Runnable subscribe(String raw, LakeportPluginEventSink sink) {
        String vid = "";
        try { vid = new JSONObject(raw).optString("viewId", ""); } catch (Exception ignored) {}
        final String key = vid;
        CopyOnWriteArrayList<LakeportPluginEventSink> list = SUBS.computeIfAbsent(key, k -> new CopyOnWriteArrayList<>());
        list.add(sink);
        return () -> {
            CopyOnWriteArrayList<LakeportPluginEventSink> cur = SUBS.get(key);
            if (cur != null) cur.remove(sink);
        };
    }

    public static void invoke(Context context, String method, String raw, LakeportPluginCallback cb) {
        if ("webview.capabilities.v1".equals(method)) {
            try {
                JSONObject out = new JSONObject();
                out.put("available", context != null);
                out.put("backend", "AndroidWebView");
                out.put("bidirectionalPostMessage", true);
                out.put("evalJavascript", true);
                out.put("note", "android.webkit.WebView with @JavascriptInterface LakeportBridge");
                cb.resolve(out.toString());
            } catch (Exception e) { cb.reject(6, String.valueOf(e.getMessage())); }
            return;
        }
        MAIN.post(() -> {
            try {
                JSONObject p = new JSONObject(raw);
                String vid = p.optString("viewId", "");
                if (vid.isEmpty()) { cb.reject(3, "viewId required"); return; }
                if ("webview.navigate.v1".equals(method)) {
                    WebView wv = VIEWS.get(vid);
                    if (wv == null) { cb.reject(4, "WebView not mounted"); return; }
                    JSONArray allowArr = p.optJSONArray("allowedOrigins");
                    List<String> allow = new ArrayList<>();
                    if (allowArr != null) {
                        for (int i = 0; i < allowArr.length(); i++) allow.add(allowArr.optString(i));
                    }
                    ALLOWED_ORIGINS.put(vid, allow);
                    String kind = p.optString("kind", "url");
                    if ("url".equals(kind)) {
                        String u = p.optString("url", "");
                        if (!validUrl(u)) { cb.reject(3, "disallowed URL scheme"); return; }
                        wv.loadUrl(u);
                    } else if ("html".equals(kind)) {
                        wv.loadDataWithBaseURL(p.optString("baseUrl", null), p.optString("html", ""), "text/html", "UTF-8", null);
                    }
                    cb.resolve("1");
                    return;
                }
                if ("webview.postMessage.v1".equals(method)) {
                    WebView wv = VIEWS.get(vid);
                    if (wv == null) { cb.reject(4, "WebView not mounted"); return; }
                    String ch = p.optString("channel", "default");
                    String msg = p.optString("payloadJson", "null");
                    String js = "window.dispatchEvent(new MessageEvent('message', { data: { lakeport: true, channel: " +
                        JSONObject.quote(ch) + ", payload: " + JSONObject.quote(msg) + " } }));";
                    wv.evaluateJavascript(js, val -> cb.resolve("1"));
                    return;
                }
                if ("webview.eval.v1".equals(method)) {
                    WebView wv = VIEWS.get(vid);
                    if (wv == null) { cb.reject(4, "WebView not mounted"); return; }
                    wv.evaluateJavascript(p.optString("script", ""), val -> cb.resolve(val != null ? val : ""));
                    return;
                }
                cb.reject(1, "unknown webview method: " + method);
            } catch (Exception e) {
                cb.reject(6, String.valueOf(e.getMessage()));
            }
        });
    }
}
