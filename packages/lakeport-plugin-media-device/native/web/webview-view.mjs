/**
 * Embedded WebView Surface & Bidirectional postMessage Bridge — Web Adapter (`dev.lakeport.media.webview`)
 * Uses sandboxed `<iframe>` with explicit URL scheme enforcement and origin allowlist validation.
 */

const views = new Map(); // viewId -> { iframe, allowedOrigins }
const listeners = new Map(); // viewId -> Set<emit>

export function validWebViewUrl(url) {
  if (typeof url !== "string" || url.length > 8192) return false;
  const low = url.toLowerCase();
  return (low.startsWith("https://") && url.length > 8) || (low.startsWith("http://") && url.length > 7);
}

export function isOriginAllowed(allowlist, origin) {
  if (!origin || !Array.isArray(allowlist) || allowlist.length === 0) return false;
  return allowlist.includes(origin);
}

let globalWindowListenerAttached = false;
function ensureGlobalMessageListener() {
  if (globalWindowListenerAttached || typeof globalThis.addEventListener !== "function") return;
  globalWindowListenerAttached = true;
  globalThis.addEventListener("message", (ev) => {
    for (const [viewId, rec] of views.entries()) {
      if (rec.iframe && ev.source === rec.iframe.contentWindow) {
        if (rec.allowedOrigins.length > 0 && !isOriginAllowed(rec.allowedOrigins, ev.origin)) {
          continue;
        }
        const subs = listeners.get(viewId);
        if (!subs) continue;
        const msg = JSON.stringify({
          viewId,
          origin: ev.origin || "",
          channel: (ev.data && typeof ev.data === "object" && ev.data.channel) ? String(ev.data.channel) : "default",
          payloadJson: typeof ev.data === "string" ? ev.data : JSON.stringify(ev.data?.payload ?? ev.data ?? null),
        });
        for (const emit of subs) emit(msg);
      }
    }
  });
}

export function installWebView(plugin) {
  const hasDom = () => typeof globalThis.document?.createElement === "function";

  plugin.methods["webview.capabilities.v1"] = () =>
    JSON.stringify({
      available: hasDom(),
      backend: hasDom() ? "SandboxedIframe" : "unavailable",
      bidirectionalPostMessage: hasDom(),
      evalJavascript: false,
      note: hasDom()
        ? "Sandboxed <iframe> with postMessage bridge; cross-origin eval blocked by browser SOP"
        : "DOM document unavailable in headless JS runtime",
    });

  plugin.methods["webview.navigate.v1"] = (raw) => {
    const p = JSON.parse(raw);
    if (!p.viewId) throw Object.assign(new Error("viewId required"), { code: 3 });
    if (p.kind === "url" && !validWebViewUrl(p.url)) {
      throw Object.assign(new Error("disallowed URL scheme; only http/https allowed"), { code: 3 });
    }
    const rec = views.get(p.viewId);
    if (!rec) throw Object.assign(new Error("WebView not mounted"), { code: 4 });
    rec.allowedOrigins = Array.isArray(p.allowedOrigins) ? p.allowedOrigins : [];
    if (p.kind === "url") {
      rec.iframe.removeAttribute("srcdoc");
      rec.iframe.src = p.url;
    } else if (p.kind === "html") {
      rec.iframe.srcdoc = String(p.html ?? "");
    }
    return "1";
  };

  plugin.methods["webview.postMessage.v1"] = (raw) => {
    const p = JSON.parse(raw);
    const rec = views.get(p.viewId);
    if (!rec || !rec.iframe?.contentWindow) {
      throw Object.assign(new Error("WebView not mounted"), { code: 4 });
    }
    rec.iframe.contentWindow.postMessage(
      { lakeport: true, channel: p.channel || "default", payload: p.payloadJson },
      p.targetOrigin || "*"
    );
    return "1";
  };

  plugin.methods["webview.eval.v1"] = () => {
    throw Object.assign(new Error("cross-origin eval unavailable in sandboxed Web iframe; use postMessage"), { code: 4 });
  };

  plugin.events["webview.messages.v1"] = (raw, emit) => {
    ensureGlobalMessageListener();
    const p = JSON.parse(raw || "{}");
    const vid = String(p.viewId || "");
    if (!listeners.has(vid)) listeners.set(vid, new Set());
    listeners.get(vid).add(emit);
    return () => {
      const set = listeners.get(vid);
      if (set) {
        set.delete(emit);
        if (set.size === 0) listeners.delete(vid);
      }
    };
  };

  plugin.views = plugin.views || {};
  plugin.views["dev.lakeport.media.webview"] = {
    create(props) {
      ensureGlobalMessageListener();
      const iframe = document.createElement("iframe");
      iframe.setAttribute("sandbox", props?.javaScriptEnabled === false ? "" : "allow-scripts allow-same-origin");
      iframe.style.border = "0";
      iframe.style.width = "100%";
      iframe.style.height = "100%";
      const vid = props?.viewId || props?.id || `wv-${views.size + 1}`;
      iframe.dataset.lakeportWebviewId = vid;
      const rec = { iframe, allowedOrigins: Array.isArray(props?.allowedOrigins) ? props.allowedOrigins : [] };
      views.set(vid, rec);
      if (props?.kind === "url" && validWebViewUrl(props.url)) iframe.src = props.url;
      else if (props?.kind === "html") iframe.srcdoc = String(props.html ?? "");
      return iframe;
    },
    update(iframe, props) {
      const vid = props?.viewId || iframe.dataset.lakeportWebviewId;
      const rec = views.get(vid);
      if (rec && Array.isArray(props?.allowedOrigins)) rec.allowedOrigins = props.allowedOrigins;
      if (props?.kind === "url" && validWebViewUrl(props.url) && iframe.src !== props.url) iframe.src = props.url;
      else if (props?.kind === "html") iframe.srcdoc = String(props.html ?? "");
    },
    dispose(iframe) {
      const vid = iframe?.dataset?.lakeportWebviewId;
      if (vid) views.delete(vid);
    },
  };
}
