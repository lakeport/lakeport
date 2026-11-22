import Foundation
import WebKit
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Embedded WKWebView Surface & Bidirectional `postMessage` Bridge — Apple (iOS & macOS) (`dev.lakeport.media.webview`)
public final class MediaWebViewHub: NSObject, WKScriptMessageHandler {
    public static let shared = MediaWebViewHub()
    private var views: [String: WKWebView] = [:]
    private var allowedOrigins: [String: [String]] = [:]
    private var subscribers: [String: [(UUID, (String) -> Void)]] = [:]

    private override init() { super.init() }

    public static func validUrl(_ url: String) -> Bool {
        guard url.utf8.count <= 8192 else { return false }
        let low = url.lowercased()
        return (low.hasPrefix("https://") && url.count > 8) || (low.hasPrefix("http://") && url.count > 7)
    }

    private static func jsString(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s], options: []),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else {
            return "\"\""
        }
        return String(arr.dropFirst().dropLast())
    }

    public func getOrCreateWebView(viewId: String, jsEnabled: Bool = true) -> WKWebView {
        if let existing = views[viewId] { return existing }
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "lakeport")
        let bridgeScript = """
        window.lakeport = {
          postMessage: function(channel, payload) {
            window.webkit.messageHandlers.lakeport.postMessage({
              viewId: \(Self.jsString(viewId)),
              channel: String(channel || "default"),
              payloadJson: typeof payload === "string" ? payload : JSON.stringify(payload)
            });
          }
        };
        """
        config.userContentController.addUserScript(WKUserScript(
            source: bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.defaultWebpagePreferences.allowsContentJavaScript = jsEnabled
        let webView = WKWebView(frame: .zero, configuration: config)
        views[viewId] = webView
        return webView
    }

    public func userContentController(_ userContentController: WKUserContentController,
                                      didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let viewId = body["viewId"] as? String else { return }
        let origin = message.frameInfo.securityOrigin.protocol + "://" + message.frameInfo.securityOrigin.host
        if let allow = allowedOrigins[viewId], !allow.isEmpty, !allow.contains(origin) {
            return
        }
        let payload = MediaDevicePlugin.json([
            "viewId": viewId,
            "origin": origin,
            "channel": body["channel"] as? String ?? "default",
            "payloadJson": body["payloadJson"] as? String ?? "null"
        ])
        for (_, emit) in (subscribers[viewId] ?? []) {
            emit(payload)
        }
    }

    public func subscribe(payload: String, emit: @escaping (String) -> Void) -> (() -> Void) {
        let p = (try? MediaDevicePlugin.args(payload)) ?? [:]
        let viewId = p["viewId"] as? String ?? ""
        let token = UUID()
        DispatchQueue.main.async {
            var list = self.subscribers[viewId] ?? []
            list.append((token, emit))
            self.subscribers[viewId] = list
        }
        return {
            DispatchQueue.main.async {
                self.subscribers[viewId]?.removeAll { $0.0 == token }
            }
        }
    }

    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        DispatchQueue.main.async {
            do {
                switch method {
                case "webview.capabilities.v1":
                    completion(.success(MediaDevicePlugin.json([
                        "available": true,
                        "backend": "WKWebView",
                        "bidirectionalPostMessage": true,
                        "evalJavascript": true,
                        "note": "WebKit WKWebView with WKScriptMessageHandler lakeport bridge"
                    ])))
                case "webview.navigate.v1":
                    let p = try MediaDevicePlugin.args(payload)
                    guard let vid = p["viewId"] as? String, !vid.isEmpty else {
                        throw LakeportPluginError(code: .invalidArgs, message: "viewId required")
                    }
                    let kind = p["kind"] as? String ?? "url"
                    if kind == "url" {
                        guard let urlStr = p["url"] as? String, Self.validUrl(urlStr), let u = URL(string: urlStr) else {
                            throw LakeportPluginError(code: .invalidArgs, message: "disallowed or invalid WebView URL")
                        }
                        let jsEnabled = p["javaScriptEnabled"] as? Bool ?? true
                        let wv = self.getOrCreateWebView(viewId: vid, jsEnabled: jsEnabled)
                        self.allowedOrigins[vid] = p["allowedOrigins"] as? [String] ?? []
                        wv.load(URLRequest(url: u))
                    } else if kind == "html" {
                        let jsEnabled = p["javaScriptEnabled"] as? Bool ?? true
                        let wv = self.getOrCreateWebView(viewId: vid, jsEnabled: jsEnabled)
                        self.allowedOrigins[vid] = p["allowedOrigins"] as? [String] ?? []
                        let html = p["html"] as? String ?? ""
                        let base = (p["baseUrl"] as? String).flatMap { URL(string: $0) }
                        wv.loadHTMLString(html, baseURL: base)
                    } else {
                        throw LakeportPluginError(code: .invalidArgs, message: "unsupported WebView navigation kind")
                    }
                    completion(.success("1"))
                case "webview.postMessage.v1":
                    let p = try MediaDevicePlugin.args(payload)
                    guard let vid = p["viewId"] as? String, let wv = self.views[vid] else {
                        throw LakeportPluginError(code: .unavailable, message: "WebView not mounted")
                    }
                    let ch = p["channel"] as? String ?? "default"
                    let msgJson = p["payloadJson"] as? String ?? "null"
                    let js = "window.dispatchEvent(new MessageEvent('message', { data: { lakeport: true, channel: \(Self.jsString(ch)), payload: \(Self.jsString(msgJson)) } }));"
                    wv.evaluateJavaScript(js) { _, err in
                        if let err {
                            completion(.failure(LakeportPluginError(code: .runtimeError, message: err.localizedDescription)))
                        } else {
                            completion(.success("1"))
                        }
                    }
                case "webview.eval.v1":
                    let p = try MediaDevicePlugin.args(payload)
                    guard let vid = p["viewId"] as? String, let wv = self.views[vid],
                          let script = p["script"] as? String else {
                        throw LakeportPluginError(code: .invalidArgs, message: "invalid webview.eval.v1")
                    }
                    wv.evaluateJavaScript(script) { res, err in
                        if let err {
                            completion(.failure(LakeportPluginError(code: .runtimeError, message: err.localizedDescription)))
                        } else {
                            completion(.success(res.map { String(describing: $0) } ?? ""))
                        }
                    }
                default:
                    completion(.failure(LakeportPluginError(code: .notImplemented, message: "unknown webview method \(method)")))
                }
            } catch let e as LakeportPluginError {
                completion(.failure(e))
            } catch {
                completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
            }
        }
    }

    public static func register() {
        LakeportPluginRegistry.shared.registerView(
            type: "dev.lakeport.media.webview",
            create: { propsJson in
                let p = (try? MediaDevicePlugin.args(propsJson)) ?? [:]
                let vid = (p["viewId"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "wv-\(UUID().uuidString)"
                let jsEnabled = p["javaScriptEnabled"] as? Bool ?? true
                let wv = MediaWebViewHub.shared.getOrCreateWebView(viewId: vid, jsEnabled: jsEnabled)
                MediaWebViewHub.shared.allowedOrigins[vid] = p["allowedOrigins"] as? [String] ?? []
                if let urlStr = p["url"] as? String, MediaWebViewHub.validUrl(urlStr), let u = URL(string: urlStr) {
                    wv.load(URLRequest(url: u))
                } else if let html = p["html"] as? String {
                    let base = (p["baseUrl"] as? String).flatMap { URL(string: $0) }
                    wv.loadHTMLString(html, baseURL: base)
                }
                return wv
            },
            update: { view, propsJson in
                guard let wv = view as? WKWebView, let p = try? MediaDevicePlugin.args(propsJson) else { return }
                if let vid = p["viewId"] as? String, !vid.isEmpty {
                    MediaWebViewHub.shared.views[vid] = wv
                    if let allow = p["allowedOrigins"] as? [String] {
                        MediaWebViewHub.shared.allowedOrigins[vid] = allow
                    }
                }
                if let urlStr = p["url"] as? String, MediaWebViewHub.validUrl(urlStr), let u = URL(string: urlStr) {
                    wv.load(URLRequest(url: u))
                } else if let html = p["html"] as? String {
                    let base = (p["baseUrl"] as? String).flatMap { URL(string: $0) }
                    wv.loadHTMLString(html, baseURL: base)
                }
            },
            dispose: { view in
                guard let wv = view as? WKWebView else { return }
                wv.stopLoading()
                for (k, v) in MediaWebViewHub.shared.views where v === wv {
                    MediaWebViewHub.shared.views.removeValue(forKey: k)
                    MediaWebViewHub.shared.allowedOrigins.removeValue(forKey: k)
                }
            }
        )
    }
}

