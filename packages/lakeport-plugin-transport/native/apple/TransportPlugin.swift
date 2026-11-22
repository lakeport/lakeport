import Foundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

enum TransportWire {
    static func pack(_ a: String, _ b: String) -> String {
        a.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\p") + "|" + b
    }
    static func join(_ a: [String]) -> String { a.dropLast().reversed().reduce(a.last ?? "") { pack($1, $0) } }
    static func take(_ s: String) throws -> (String, String) {
        var out = "", escaped = false
        for i in s.unicodeScalars.indices {
            let c = s.unicodeScalars[i]
            if escaped {
                guard c == "p" || c == "\\" else { throw invalid("wire escape") }
                out.unicodeScalars.append(c == "p" ? "|" : c); escaped = false
            } else if c == "\\" { escaped = true }
            else if c == "|" { return (out, String(s.unicodeScalars[s.unicodeScalars.index(after: i)...])) }
            else { out.unicodeScalars.append(c) }
        }
        throw invalid("missing field")
    }
    static func fields(_ s: String, _ n: Int) throws -> [String] {
        var rest = s, out: [String] = []
        for _ in 1..<n { let (a, b) = try take(rest); out.append(a); rest = b }
        out.append(rest); return out
    }
    static func invalid(_ s: String) -> LakeportPluginError { .init(code: .invalidArgs, message: s) }
    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
}

struct TransportRequest {
    let id: String, request: URLRequest, limit: Int, timeout: Int, follow: Bool
    init(_ raw: String) throws {
        guard raw.utf8.count <= 60000 else { throw TransportWire.invalid("request wire limit") }
        let f = try TransportWire.fields(raw, 9)
        guard TransportWire.matches(f[0], "^[A-Za-z0-9_-]{1,64}$"),
              ["GET","HEAD","POST","PUT","PATCH","DELETE","OPTIONS"].contains(f[1]),
              let url = URL(string: f[2]), ["http","https"].contains(url.scheme ?? ""),
              url.host != nil, url.user == nil, url.password == nil,
              TransportWire.matches(f[5], "^[1-9][0-9]*$"), let timeout = Int(f[5]), timeout <= 300000,
              TransportWire.matches(f[6], "^[1-9][0-9]*$"), let limit = Int(f[6]), limit <= 8388608,
              let body = Data(base64Encoded: f[4]), body.base64EncodedString() == f[4], body.count <= limit,
              !(["GET","HEAD"].contains(f[1]) && !body.isEmpty) else { throw TransportWire.invalid("invalid request or bounds") }
        guard ["follow","error"].contains(f[7]), f[8] == "omit" else {
            throw LakeportPluginError(code: .unavailable, message: "v1 supports follow/error and isolated omit cookies only")
        }
        var req = URLRequest(url: url); req.httpMethod = f[1]
        if !["GET","HEAD"].contains(f[1]) { req.httpBody = body }
        var rest = f[3], count = 0
        guard rest.utf8.count <= 65536 else { throw TransportWire.invalid("header limit") }
        while !rest.isEmpty {
            let (k, r) = try TransportWire.take(rest); let (v, tail) = try TransportWire.take(r); rest = tail; count += 1
            guard count <= 128, TransportWire.matches(k, "^[!#$%&'*+.^_`|~0-9A-Za-z-]+$"),
                  !v.contains("\r"), !v.contains("\n"), !v.contains("\0") else { throw TransportWire.invalid("invalid header") }
            guard !["cookie","cookie2","host","content-length","connection","transfer-encoding","authorization","proxy-authorization"].contains(k.lowercased()) else {
                throw LakeportPluginError(code: .unavailable, message: "v1 rejects ambient/security-sensitive headers")
            }
            req.addValue(v, forHTTPHeaderField: k)
        }
        self.id = f[0]; self.request = req; self.timeout = timeout; self.limit = limit; self.follow = f[7] == "follow"
    }
}

// URLSession and its TLS trust evaluation are trusted glue. No challenge bypass.
private final class TransportOperation: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let spec: TransportRequest
    let complete: (Result<String, LakeportPluginError>) -> Void
    private let gate = NSLock()
    private var ended = false, data = Data()
    private var response: HTTPURLResponse?
    private var session: URLSession?, task: URLSessionDataTask?, deadline: DispatchWorkItem?
    init(_ spec: TransportRequest, _ complete: @escaping (Result<String, LakeportPluginError>) -> Void) { self.spec = spec; self.complete = complete }
    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = Double(spec.timeout) / 1000
        config.timeoutIntervalForResource = Double(spec.timeout) / 1000
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: spec.request)
        let deadline = DispatchWorkItem { [weak self] in self?.fail(.runtimeError, "TIMEOUT_UNKNOWN_OUTCOME") }
        gate.lock()
        if ended { gate.unlock(); session.invalidateAndCancel(); return }
        self.session = session; self.task = task; self.deadline = deadline
        task.resume(); gate.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(spec.timeout), execute: deadline)
    }
    func cancel() { fail(.cancelled, "CANCELLED_UNKNOWN_OUTCOME") }
    private func finish(_ result: Result<String, LakeportPluginError>) {
        gate.lock(); if ended { gate.unlock(); return }; ended = true
        let session = self.session; self.session = nil; self.task = nil
        deadline?.cancel(); deadline = nil; data.removeAll(); gate.unlock()
        session?.invalidateAndCancel(); complete(result)
    }
    private func fail(_ code: LakeportPluginErrorCode, _ message: String) { finish(.failure(.init(code: code, message: message))) }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else { completionHandler(.cancel); fail(.runtimeError, "INVALID_HTTP_RESPONSE"); return }
        gate.lock(); let live = !ended; if live { self.response = http }; gate.unlock()
        completionHandler(live ? .allow : .cancel)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        gate.lock(); if ended { gate.unlock(); return }
        if chunk.count > spec.limit - data.count { gate.unlock(); fail(.runtimeError, "RESPONSE_LIMIT"); return }
        data.append(chunk); gate.unlock()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if !spec.follow { completionHandler(nil); fail(.runtimeError, "REDIRECT_DISALLOWED_UNKNOWN_OUTCOME"); return }
        // No credentials/cookies/custom authorization are admitted in v1.
        completionHandler(request)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error as NSError? {
            fail(.runtimeError, error.code == NSURLErrorTimedOut ? "TIMEOUT_UNKNOWN_OUTCOME" : "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME"); return
        }
        gate.lock()
        guard !ended, let response = response else { gate.unlock(); return }
        let body = data.base64EncodedString(); gate.unlock()
        var headers = ""
        for (k, v) in response.allHeaderFields {
            // Cookie values are not an application-visible credential channel.
            if String(describing: k).lowercased() != "set-cookie" { headers += TransportWire.pack(String(describing: k), TransportWire.pack(String(describing: v), "")) }
        }
        guard headers.utf8.count <= 65536 else { fail(.runtimeError, "RESPONSE_HEADERS_LIMIT"); return }
        let wire = TransportWire.join([String(response.statusCode), response.url?.absoluteString ?? "", headers, body])
        guard wire.utf8.count <= 60000 else { fail(.runtimeError, "RESPONSE_WIRE_LIMIT"); return }
        finish(.success(wire))
    }
}

public final class TransportPlugin: LakeportNativePlugin {
    public let pluginId = "dev.lakeport.transport"
    private let lock = NSLock()
    private var streamStorage: AnyObject?
    private var scopedStorage: AnyObject?
    private let transferV2 = TransportTransferV2()
    private let wsV2 = TransportWebSocketV2()
    private var active: [String: TransportOperation] = [:]
    public init() {}
    public static func register() { LakeportPluginRegistry.shared.register(plugin: TransportPlugin()) }
    @available(macOS 12.0, iOS 15.0, *)
    private func scopedAdapter() -> TransportScopedStreams {
        lock.lock(); defer { lock.unlock() }
        let core = (streamStorage as? TransportPullStreams) ?? TransportPullStreams()
        streamStorage = core
        let scoped = (scopedStorage as? TransportScopedStreams) ?? TransportScopedStreams(core: core)
        scopedStorage = scoped; return scoped
    }
    public func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                          fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        if event == "transfer.progress.v2" { return transferV2.subscribeProgress(emit: emit) }
        if event == "ws.events.v2" { return wsV2.subscribeEvents(emit: emit) }
        guard event == "owner.stream.v2" else { fail(.init(code: .notImplemented, message: "unknown transport stream")); return nil }
        if #available(macOS 12.0, iOS 15.0, *) { return scopedAdapter().subscribe(payload: payload, emit: emit, fail: fail) }
        fail(.init(code: .unavailable, message: "scoped streaming requires macOS12 or iOS15")); return nil
    }
    public func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        if transferV2.invoke(method: method, payload: payload, completion: completion) { return }
        if wsV2.invoke(method: method, payload: payload, completion: completion) { return }
        if ["capabilities.scoped.stream.v2", "open.scoped.stream.v2", "read.scoped.stream.v2", "release.scoped.stream.v2"].contains(method) {
            if #available(macOS 12.0, iOS 15.0, *) { _ = scopedAdapter().invoke(method: method, payload: payload, completion: completion) }
            else if method == "capabilities.scoped.stream.v2" { completion(.success("")) }
            else { completion(.failure(.init(code: .unavailable, message: "scoped streaming requires macOS12 or iOS15"))) }
            return
        }
        if ["capabilities.stream.v1", "open.stream.v1", "read.stream.v1", "close.stream.v1"].contains(method) {
            if #available(macOS 12.0, iOS 15.0, *) {
                lock.lock()
                let streams = (streamStorage as? TransportPullStreams) ?? TransportPullStreams()
                streamStorage = streams; lock.unlock()
                _ = streams.invoke(method: method, payload: payload, completion: completion)
            } else if method == "capabilities.stream.v1" { completion(.success("")) }
            else { completion(.failure(.init(code: .unavailable, message: "pull streaming requires macOS12 or iOS15"))) }
            return
        }
        switch method {
        case "capabilities.v1": completion(.success("http-binary.v1"))
        case "cancel.v1":
            lock.lock(); let op = active[payload]; lock.unlock()
            op?.cancel(); completion(.success(op == nil ? "0" : "1"))
        case "request.v1":
            do {
                let spec = try TransportRequest(payload)
                lock.lock()
                guard active[spec.id] == nil else { lock.unlock(); throw TransportWire.invalid("duplicate active request id") }
                guard active.count < 4 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "HTTP concurrency limit") }
                let op = TransportOperation(spec) { [weak self] result in
                    self?.lock.lock(); self?.active.removeValue(forKey: spec.id); self?.lock.unlock(); completion(result)
                }
                active[spec.id] = op; lock.unlock(); op.start()
            } catch let error as LakeportPluginError { completion(.failure(error)) }
            catch { completion(.failure(.init(code: .invalidArgs, message: "invalid transport request"))) }
        default: completion(.failure(.init(code: .notImplemented, message: "unknown transport version/method")))
        }
    }
}
