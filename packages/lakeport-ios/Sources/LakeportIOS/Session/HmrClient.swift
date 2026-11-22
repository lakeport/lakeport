import Foundation

/// Live CSS Hot-Module-Replacement (`text/event-stream` SSE) client for `LakeportIOS`.
///
/// Streams SSE reload events via `URLSessionDataDelegate`, auto-reconnects with exponential backoff,
/// fetches `<baseUrl>/bundle.lpcss` on `data:` events, parses `LpCssStylesheet`, and delivers the updated
/// stylesheet on `DispatchQueue.main` without resetting `LakeportSession` (`LP2` state is preserved).
public final class HmrClient: NSObject, URLSessionDataDelegate {
    public typealias StylesheetCallback = (LpCssStylesheet) -> Void
    public typealias ErrorCallback = (String) -> Void
    public typealias Dispatcher = (@escaping () -> Void) -> Void

    private static let sseSuffixes = [
        "/__lakeport_hmr",
        "/__hmr/events",
        "/hmr/events",
        "/__hmr",
        "/events",
        "/sse",
        "/hmr"
    ]

    public let configuredUrl: String
    public let baseUrl: String

    private let onStylesheet: StylesheetCallback
    private let onError: ErrorCallback?
    private let mainDispatcher: Dispatcher
    private let lock = NSLock()
    private let reconnectQueue = DispatchQueue(label: "dev.lakeport.ios.hmr.reconnect")

    private var streamSession: URLSession?
    private var fetchSession: URLSession
    private var streamTask: URLSessionDataTask?
    private var deliveryGeneration: UInt64 = 0
    private var running: Bool = false
    private var useEventsSuffixFallback: Bool = false
    private var backoffMs: Int = 250
    private var lineBuffer = Data()
    private var curEventName: String = ""
    private var curDataLines: [String] = []
    private var appliedCountValue: Int = 0

    public init(
        hmrUrl: String,
        onStylesheet: @escaping StylesheetCallback,
        onError: ErrorCallback? = nil,
        mainDispatcher: @escaping Dispatcher = { work in
            if Thread.isMainThread {
                work()
            } else {
                DispatchQueue.main.async(execute: work)
            }
        }
    ) {
        let trimmed = Self.stripTrailingSlash(hmrUrl.trimmingCharacters(in: .whitespacesAndNewlines))
        self.configuredUrl = trimmed
        self.baseUrl = Self.deriveBaseUrl(trimmed)
        self.onStylesheet = onStylesheet
        self.onError = onError
        self.mainDispatcher = mainDispatcher

        let fetchCfg = URLSessionConfiguration.ephemeral
        fetchCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        fetchCfg.urlCache = nil
        fetchCfg.timeoutIntervalForRequest = 10
        fetchCfg.timeoutIntervalForResource = 20
        self.fetchSession = URLSession(configuration: fetchCfg)

        super.init()
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    public var appliedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return appliedCountValue
    }

    /// Derives `<baseUrl>` (for `<baseUrl>/bundle.lpcss`) from either a bare server origin or an SSE endpoint URL.
    public static func deriveBaseUrl(_ hmrUrl: String) -> String {
        let trimmed = stripTrailingSlash(hmrUrl.trimmingCharacters(in: .whitespacesAndNewlines))
        let lower = trimmed.lowercased()
        for suffix in sseSuffixes {
            if lower.hasSuffix(suffix) && trimmed.count > suffix.count + 7 {
                let cut = trimmed.index(trimmed.endIndex, offsetBy: -suffix.count)
                return stripTrailingSlash(String(trimmed[..<cut]))
            }
        }
        return trimmed
    }

    /// Extracts the HMR endpoint URL from `lakeport://hmr?url=<encoded>` (or `lakeport:///hmr?url=<encoded>`).
    public static func parseHmrDeepLink(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "lakeport" else {
            return nil
        }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let isHmrTarget = (host == "hmr" && (path.isEmpty || path == "/"))
            || (host.isEmpty && (path == "/hmr" || path == "hmr"))
        guard isHmrTarget else {
            return nil
        }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else {
            return nil
        }
        for item in items where item.name.lowercased() == "url" {
            if let val = item.value?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                return val
            }
        }
        return nil
    }

    private static func stripTrailingSlash(_ s: String) -> String {
        var out = s
        while out.count > 1 && out.hasSuffix("/") {
            out.removeLast()
        }
        return out
    }

    // MARK: - Lifecycle

    public func start() {
        lock.lock()
        if running || configuredUrl.isEmpty {
            lock.unlock()
            return
        }
        running = true
        backoffMs = 250
        lineBuffer.removeAll(keepingCapacity: false)
        curEventName = ""
        curDataLines.removeAll(keepingCapacity: false)

        let streamCfg = URLSessionConfiguration.ephemeral
        streamCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        streamCfg.urlCache = nil
        streamCfg.timeoutIntervalForRequest = 3600 * 24
        streamCfg.timeoutIntervalForResource = 3600 * 24 * 7
        let session = URLSession(configuration: streamCfg, delegate: self, delegateQueue: nil)
        self.streamSession = session
        lock.unlock()

        openStreamTask()
    }

    public func stop() {
        lock.lock()
        running = false
        deliveryGeneration &+= 1
        let task = streamTask
        streamTask = nil
        let session = streamSession
        streamSession = nil
        lineBuffer.removeAll(keepingCapacity: false)
        curEventName = ""
        curDataLines.removeAll(keepingCapacity: false)
        lock.unlock()

        task?.cancel()
        session?.invalidateAndCancel()
    }

    private func openStreamTask() {
        lock.lock()
        guard running, let session = streamSession else {
            lock.unlock()
            return
        }
        let targetUrlStr = (useEventsSuffixFallback && configuredUrl == baseUrl)
            ? (baseUrl + "/__lakeport_hmr")
            : configuredUrl
        lineBuffer.removeAll(keepingCapacity: true)
        curEventName = ""
        curDataLines.removeAll(keepingCapacity: true)
        lock.unlock()

        guard let url = URL(string: targetUrlStr) else {
            onError?("Invalid HMR URL: \(targetUrlStr)")
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let task = session.dataTask(with: req)
        lock.lock()
        if running {
            streamTask = task
            lock.unlock()
            task.resume()
        } else {
            lock.unlock()
            task.cancel()
        }
    }

    private func scheduleReconnect() {
        lock.lock()
        guard running else {
            lock.unlock()
            return
        }
        let delayMs = backoffMs
        backoffMs = min(5000, backoffMs * 2)
        lock.unlock()

        reconnectQueue.asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
            guard let self = self, self.isRunning else { return }
            self.openStreamTask()
        }
    }

    // MARK: - URLSessionDataDelegate

    public func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if http.statusCode == 404 && configuredUrl == baseUrl {
                lock.lock()
                if !useEventsSuffixFallback {
                    useEventsSuffixFallback = true
                    backoffMs = 100
                    lock.unlock()
                    completionHandler(.cancel)
                    scheduleReconnect()
                    return
                }
                lock.unlock()
            }
            if !(200..<300).contains(http.statusCode) {
                onError?("HMR SSE HTTP \(http.statusCode)")
                completionHandler(.cancel)
                scheduleReconnect()
                return
            }
            if !ct.isEmpty && !ct.contains("event-stream") && configuredUrl == baseUrl {
                lock.lock()
                if !useEventsSuffixFallback {
                    useEventsSuffixFallback = true
                    backoffMs = 100
                    lock.unlock()
                    completionHandler(.cancel)
                    scheduleReconnect()
                    return
                }
                lock.unlock()
            }
        }
        lock.lock()
        backoffMs = 250
        lock.unlock()
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        processSseData(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let active = running && (streamTask == nil || streamTask === task)
        if streamTask === task {
            streamTask = nil
        }
        lock.unlock()
        guard active else { return }
        if let err = error as NSError?, err.code == NSURLErrorCancelled {
            return
        }
        if let error = error {
            onError?(String(describing: error))
        }
        scheduleReconnect()
    }

    // MARK: - SSE Framing & Bundle Reload

    /// Feeds raw UTF-8 SSE stream bytes into the incremental event parser.
    public func processSseData(_ chunk: Data) {
        var triggers: [(event: String, payload: String)] = []

        lock.lock()
        lineBuffer.append(chunk)
        while let nlIdx = lineBuffer.firstIndex(of: 0x0A) { // '\n'
            var lineBytes = lineBuffer.subdata(in: 0..<nlIdx)
            lineBuffer.removeSubrange(0...nlIdx)
            if lineBytes.last == 0x0D { // '\r'
                lineBytes.removeLast()
            }
            let line = String(decoding: lineBytes, as: UTF8.self)
            if line.isEmpty {
                if !curDataLines.isEmpty {
                    let payload = curDataLines.joined(separator: "\n")
                    let ev = curEventName
                    triggers.append((ev, payload))
                }
                curEventName = ""
                curDataLines.removeAll(keepingCapacity: true)
            } else if line.hasPrefix(":") {
                continue
            } else if line.hasPrefix("event:") {
                var v = String(line.dropFirst(6))
                if v.hasPrefix(" ") { v.removeFirst() }
                curEventName = v.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if line.hasPrefix("data:") {
                var v = String(line.dropFirst(5))
                if v.hasPrefix(" ") { v.removeFirst() }
                curDataLines.append(v)
            }
        }
        lock.unlock()

        for trig in triggers {
            let lowerEv = trig.event.lowercased()
            let trimmedData = trig.payload.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowerEv == "ping" || lowerEv == "heartbeat" || lowerEv == "keepalive" {
                continue
            }
            if trimmedData == "ping" || trimmedData == "heartbeat" || trimmedData == "keepalive" {
                continue
            }
            if trig.payload.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                guard let bytes = trig.payload.data(using: .utf8),
                      let message = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                      message["type"] as? String == "css" else { continue }
            }
            fetchAndApplyStylesheet()
        }
    }

    /// Fetches `<baseUrl>/bundle.lpcss`, parses `LpCssStylesheet`, and dispatches `onStylesheet` on the main queue.
    public func fetchAndApplyStylesheet(completion: ((Bool) -> Void)? = nil) {
        lock.lock()
        deliveryGeneration &+= 1
        let generation = deliveryGeneration
        lock.unlock()
        let bundleUrlStr = baseUrl + "/bundle.lpcss"
        guard let url = URL(string: bundleUrlStr) else {
            onError?("Invalid bundle URL: \(bundleUrlStr)")
            completion?(false)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let task = fetchSession.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else {
                completion?(false)
                return
            }
            if let error = error {
                self.onError?(String(describing: error))
                completion?(false)
                return
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                self.onError?("HMR bundle HTTP \(http.statusCode)")
                completion?(false)
                return
            }
            guard let raw = data, !raw.isEmpty else {
                self.onError?("Empty bundle.lpcss")
                completion?(false)
                return
            }
            do {
                let sheet = try LpCssStylesheet.parse(raw)
                self.mainDispatcher { [weak self] in
                    guard let self = self else { completion?(false); return }
                    self.lock.lock()
                    let current = self.deliveryGeneration == generation
                    if current { self.appliedCountValue += 1 }
                    self.lock.unlock()
                    guard current else { completion?(false); return }
                    self.onStylesheet(sheet)
                    completion?(true)
                }
            } catch {
                self.onError?("Failed to parse HMR bundle.lpcss: \(error)")
                completion?(false)
            }
        }
        task.resume()
    }
}
