import Foundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Transport Parity v2 (Apple iOS & macOS):
/// - Binary & multipart FormData bodies, chunked upload staging
/// - Upload & download progress events (`transfer.progress.v2`)
/// - AbortController-style cancellation (`abort.transfer.v2`)
/// - Scoped ephemeral + persistent RFC 6265 CookieJar (`cookies.get/set/clear.v2`)
final class TransportTransferV2: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private var progressListeners: [UUID: (String) -> Void] = [:]
    private var abortTokens: [String: AbortGroup] = [:]
    private var uploads: [String: StagedUpload] = [:]
    private var ephemeralJars: [String: [StoredCookie]] = [:]
    private var persistentJars: [String: [StoredCookie]] = [:]
    private let storageDir: URL

    private final class AbortGroup {
        var aborted = false
        var reason = ""
        var tasks: [URLSessionTask] = []
    }

    private final class StagedUpload {
        var contentType: String
        var data = Data()
        var finished = false
        init(contentType: String) { self.contentType = contentType }
    }

    struct StoredCookie: Codable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let expiresEpochMs: Int64?
        let secure: Bool
        let httpOnly: Bool
        let sameSite: String
    }

    override init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.storageDir = base.appendingPathComponent("lakeport-transport-cookies-v2", isDirectory: true)
        super.init()
    }

    func subscribeProgress(emit: @escaping (String) -> Void) -> (() -> Void) {
        let id = UUID()
        lock.lock()
        progressListeners[id] = emit
        lock.unlock()
        return { [weak self] in
            self?.lock.lock()
            self?.progressListeners.removeValue(forKey: id)
            self?.lock.unlock()
        }
    }

    private func emitProgress(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else { return }
        lock.lock()
        let listeners = Array(progressListeners.values)
        lock.unlock()
        for l in listeners { l(str) }
    }

    private static func jsonString(_ obj: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    private static func parseObj(_ raw: String) throws -> [String: Any] {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LakeportPluginError(code: .invalidArgs, message: "Expected JSON object")
        }
        return obj
    }

    static func domainMatches(host: String, domain: String) -> Bool {
        let h = host.lowercased()
        let d = (domain.hasPrefix(".") ? String(domain.dropFirst()) : domain).lowercased()
        if d.isEmpty { return false }
        return h == d || h.hasSuffix("." + d)
    }

    static func pathMatches(reqPath: String, cookiePath: String) -> Bool {
        if reqPath == cookiePath { return true }
        if reqPath.hasPrefix(cookiePath) {
            if cookiePath.hasSuffix("/") { return true }
            let idx = reqPath.index(reqPath.startIndex, offsetBy: cookiePath.count)
            return idx < reqPath.endIndex && reqPath[idx] == "/"
        }
        return false
    }

    private func jarFileURL(_ jarId: String) -> URL {
        let safe = jarId.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        return storageDir.appendingPathComponent("\(safe).json")
    }

    private func loadJarLocked(_ jarId: String, persistent: Bool) -> [StoredCookie] {
        if !persistent { return ephemeralJars[jarId] ?? [] }
        if let cached = persistentJars[jarId] { return cached }
        let file = jarFileURL(jarId)
        if let data = try? Data(contentsOf: file),
           let decoded = try? JSONDecoder().decode([StoredCookie].self, from: data) {
            persistentJars[jarId] = decoded
            return decoded
        }
        persistentJars[jarId] = []
        return []
    }

    private func saveJarLocked(_ jarId: String, persistent: Bool, cookies: [StoredCookie]) {
        if !persistent {
            ephemeralJars[jarId] = cookies
            return
        }
        persistentJars[jarId] = cookies
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(cookies) {
            try? data.write(to: jarFileURL(jarId), options: .atomic)
        }
    }

    private func setCookie(_ jarId: String, persistent: Bool, cookie: StoredCookie) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        lock.lock()
        var list = loadJarLocked(jarId, persistent: persistent).filter {
            !($0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path)
        }
        if cookie.expiresEpochMs == nil || cookie.expiresEpochMs! > nowMs {
            list.append(cookie)
        }
        saveJarLocked(jarId, persistent: persistent, cookies: list)
        lock.unlock()
    }

    private func queryCookies(_ jarId: String, persistent: Bool, url: URL) -> [StoredCookie] {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let isHttps = url.scheme?.lowercased() == "https"
        let host = url.host ?? ""
        let path = url.path.isEmpty ? "/" : url.path
        lock.lock()
        let list = loadJarLocked(jarId, persistent: persistent)
        lock.unlock()
        return list.filter { c in
            (!c.secure || isHttps) &&
            (c.expiresEpochMs == nil || nowMs < c.expiresEpochMs!) &&
            Self.domainMatches(host: host, domain: c.domain) &&
            Self.pathMatches(reqPath: path, cookiePath: c.path)
        }
    }

    private func captureSetCookies(response: HTTPURLResponse, url: URL, jarId: String, persistent: Bool) {
        var stringHeaders: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            stringHeaders[String(describing: k)] = String(describing: v)
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        for c in parsed {
            let exp: Int64? = c.expiresDate.map { Int64($0.timeIntervalSince1970 * 1000) }
            let stored = StoredCookie(
                name: c.name, value: c.value, domain: c.domain, path: c.path,
                expiresEpochMs: exp, secure: c.isSecure, httpOnly: c.isHTTPOnly,
                sameSite: c.sameSitePolicy?.rawValue.lowercased() ?? "lax"
            )
            setCookie(jarId, persistent: persistent, cookie: stored)
        }
    }

    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) -> Bool {
        switch method {
        case "capabilities.transfer.v2":
            completion(.success("http-transfer.v2"))
            return true
        case "abort.transfer.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let tok = p["tokenId"] as? String, !tok.isEmpty else {
                    throw LakeportPluginError(code: .invalidArgs, message: "tokenId required")
                }
                lock.lock()
                let group = abortTokens[tok]
                let tasks: [URLSessionTask]
                if let g = group {
                    g.aborted = true
                    g.reason = (p["reason"] as? String) ?? "aborted"
                    tasks = g.tasks
                } else {
                    tasks = []
                }
                lock.unlock()
                for t in tasks { t.cancel() }
                completion(.success(group == nil ? "0" : "1"))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid abort payload"))) }
            return true
        case "upload.open.v2":
            do {
                let p = try Self.parseObj(payload)
                let ct = (p["contentType"] as? String) ?? "application/octet-stream"
                let uid = "up-\(UUID().uuidString.lowercased())"
                lock.lock()
                guard uploads.count < 16 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "upload concurrency limit") }
                uploads[uid] = StagedUpload(contentType: ct)
                lock.unlock()
                completion(.success(Self.jsonString(["uploadId": uid])))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid upload.open"))) }
            return true
        case "upload.chunk.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let uid = p["uploadId"] as? String, let b64 = p["dataBase64"] as? String,
                      let chunk = Data(base64Encoded: b64) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "invalid upload chunk")
                }
                lock.lock()
                guard let u = uploads[uid], !u.finished else { lock.unlock(); throw LakeportPluginError(code: .invalidArgs, message: "unknown uploadId") }
                guard u.data.count + chunk.count <= 67_108_864 else { lock.unlock(); throw LakeportPluginError(code: .invalidArgs, message: "upload exceeds 64MiB") }
                u.data.append(chunk)
                let total = u.data.count
                lock.unlock()
                completion(.success(Self.jsonString(["totalBytes": total])))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid upload.chunk"))) }
            return true
        case "upload.finish.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let uid = p["uploadId"] as? String else { throw LakeportPluginError(code: .invalidArgs, message: "uploadId required") }
                lock.lock()
                guard let u = uploads[uid] else { lock.unlock(); throw LakeportPluginError(code: .invalidArgs, message: "unknown uploadId") }
                u.finished = true
                let total = u.data.count
                lock.unlock()
                completion(.success(Self.jsonString(["totalBytes": total])))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid upload.finish"))) }
            return true
        case "cookies.set.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let jarId = p["jarId"] as? String, !jarId.isEmpty,
                      let c = p["cookie"] as? [String: Any],
                      let name = c["name"] as? String, let value = c["value"] as? String,
                      let domain = c["domain"] as? String else {
                    throw LakeportPluginError(code: .invalidArgs, message: "invalid cookie payload")
                }
                let persistent = (p["persistent"] as? Bool) ?? true
                let stored = StoredCookie(
                    name: name, value: value, domain: domain,
                    path: (c["path"] as? String) ?? "/",
                    expiresEpochMs: (c["expiresEpochMs"] as? NSNumber)?.int64Value,
                    secure: (c["secure"] as? Bool) ?? false,
                    httpOnly: (c["httpOnly"] as? Bool) ?? false,
                    sameSite: (c["sameSite"] as? String) ?? "lax"
                )
                setCookie(jarId, persistent: persistent, cookie: stored)
                completion(.success("1"))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid cookies.set"))) }
            return true
        case "cookies.get.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let jarId = p["jarId"] as? String, !jarId.isEmpty,
                      let urlStr = p["url"] as? String, let url = URL(string: urlStr) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "jarId and url required")
                }
                let persistent = (p["persistent"] as? Bool) ?? true
                let list = queryCookies(jarId, persistent: persistent, url: url).map { c -> [String: Any] in
                    var d: [String: Any] = [
                        "name": c.name, "value": c.value, "domain": c.domain, "path": c.path,
                        "secure": c.secure, "httpOnly": c.httpOnly, "sameSite": c.sameSite
                    ]
                    d["expiresEpochMs"] = c.expiresEpochMs ?? NSNull()
                    return d
                }
                completion(.success(Self.jsonString(["cookies": list])))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid cookies.get"))) }
            return true
        case "cookies.clear.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let jarId = p["jarId"] as? String, !jarId.isEmpty else {
                    throw LakeportPluginError(code: .invalidArgs, message: "jarId required")
                }
                let persistent = (p["persistent"] as? Bool) ?? true
                lock.lock()
                saveJarLocked(jarId, persistent: persistent, cookies: [])
                lock.unlock()
                completion(.success("1"))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid cookies.clear"))) }
            return true
        case "transfer.v2":
            startTransfer(payload: payload, completion: completion)
            return true
        default:
            return false
        }
    }

    private func buildMultipart(boundary: String, parts: [[String: Any]]) throws -> (String, Data) {
        guard boundary.count >= 16 && boundary.count <= 70 else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid multipart boundary")
        }
        var out = Data()
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "%5C")
             .replacingOccurrences(of: "\r", with: "%0D")
             .replacingOccurrences(of: "\n", with: "%0A")
             .replacingOccurrences(of: "\"", with: "%22")
        }
        for p in parts {
            guard let name = p["name"] as? String, (p["kind"] as? String) == "bytes",
                  let b64 = p["dataBase64"] as? String, let data = Data(base64Encoded: b64) else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid multipart part")
            }
            let fn = (p["filename"] as? String).map { "; filename=\"\(esc($0))\"" } ?? ""
            let ct = (p["contentType"] as? String) ?? "application/octet-stream"
            let hdr = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(esc(name))\"\(fn)\r\nContent-Type: \(ct)\r\n\r\n"
            out.append(Data(hdr.utf8))
            out.append(data)
            out.append(Data("\r\n".utf8))
            if out.count > 67_108_864 { throw LakeportPluginError(code: .invalidArgs, message: "multipart limit exceeded") }
        }
        out.append(Data("--\(boundary)--\r\n".utf8))
        return ("multipart/form-data; boundary=\(boundary)", out)
    }

    private func startTransfer(payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        do {
            let p = try Self.parseObj(payload)
            guard (p["schema"] as? String) == "lakeport.transfer.request/2",
                  let id = p["id"] as? String, !id.isEmpty, id.count <= 64,
                  let method = (p["method"] as? String)?.uppercased(),
                  ["GET","HEAD","POST","PUT","PATCH","DELETE","OPTIONS"].contains(method),
                  let urlStr = p["url"] as? String, let url = URL(string: urlStr),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                throw LakeportPluginError(code: .invalidArgs, message: "invalid transfer.v2 request")
            }
            let timeoutMs = (p["timeoutMs"] as? Int) ?? 30_000
            let maxResp = (p["maxResponseBytes"] as? Int) ?? 8_388_608
            let follow = (p["followRedirects"] as? Bool) ?? true
            let reportProgress = (p["reportProgress"] as? Bool) ?? false
            let abortTok = (p["abortToken"] as? String) ?? id

            var req = URLRequest(url: url)
            req.httpMethod = method
            if let hdrs = p["headers"] as? [[String]] {
                for pair in hdrs where pair.count == 2 {
                    req.addValue(pair[1], forHTTPHeaderField: pair[0])
                }
            }

            var bodyData: Data? = nil
            if let body = p["body"] as? [String: Any], let kind = body["kind"] as? String {
                switch kind {
                case "bytes":
                    guard let b64 = body["dataBase64"] as? String, let d = Data(base64Encoded: b64) else {
                        throw LakeportPluginError(code: .invalidArgs, message: "invalid body base64")
                    }
                    bodyData = d
                case "multipart":
                    guard let boundary = body["boundary"] as? String, let parts = body["parts"] as? [[String: Any]] else {
                        throw LakeportPluginError(code: .invalidArgs, message: "invalid multipart body")
                    }
                    let (ct, d) = try buildMultipart(boundary: boundary, parts: parts)
                    req.setValue(ct, forHTTPHeaderField: "Content-Type")
                    bodyData = d
                case "chunkedUpload":
                    guard let uid = body["uploadId"] as? String else {
                        throw LakeportPluginError(code: .invalidArgs, message: "uploadId required")
                    }
                    lock.lock()
                    let staged = uploads.removeValue(forKey: uid)
                    lock.unlock()
                    guard let s = staged else { throw LakeportPluginError(code: .invalidArgs, message: "unknown uploadId") }
                    if req.value(forHTTPHeaderField: "Content-Type") == nil {
                        req.setValue(s.contentType, forHTTPHeaderField: "Content-Type")
                    }
                    bodyData = s.data
                default:
                    break
                }
            }
            if !["GET", "HEAD"].contains(method), let d = bodyData {
                req.httpBody = d
            }

            let cp = (p["cookiePolicy"] as? [String: Any]) ?? ["mode": "omit"]
            let mode = (cp["mode"] as? String) ?? "omit"
            let jarId = (cp["jarId"] as? String) ?? ""
            let useJar = (mode == "ephemeral" || mode == "persistent") && !jarId.isEmpty
            let persistentJar = mode == "persistent"
            if useJar {
                let matched = queryCookies(jarId, persistent: persistentJar, url: url)
                if !matched.isEmpty {
                    let header = matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                    req.setValue(header, forHTTPHeaderField: "Cookie")
                }
            }

            let delegate = TransferDelegate(
                transferId: id,
                maxResp: maxResp,
                follow: follow,
                reportProgress: reportProgress,
                bytesToUpload: bodyData?.count ?? 0,
                emitProgress: { [weak self] ev in self?.emitProgress(ev) },
                onResponseCookies: { [weak self] http, respUrl in
                    if useJar { self?.captureSetCookies(response: http, url: respUrl, jarId: jarId, persistent: persistentJar) }
                },
                onComplete: { [weak self] result, task in
                    self?.detachTask(token: abortTok, task: task)
                    completion(result)
                }
            )
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.timeoutIntervalForRequest = Double(timeoutMs) / 1000.0
            config.timeoutIntervalForResource = Double(timeoutMs) / 1000.0
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            let task = session.dataTask(with: req)
            delegate.attach(session: session, task: task, timeoutMs: timeoutMs)

            lock.lock()
            let group = abortTokens[abortTok] ?? AbortGroup()
            abortTokens[abortTok] = group
            if group.aborted {
                lock.unlock()
                session.invalidateAndCancel()
                completion(.failure(.init(code: .cancelled, message: "CANCELLED_UNKNOWN_OUTCOME")))
                return
            }
            group.tasks.append(task)
            lock.unlock()
            task.resume()
        } catch let e as LakeportPluginError {
            completion(.failure(e))
        } catch {
            completion(.failure(.init(code: .invalidArgs, message: "invalid transfer.v2 request")))
        }
    }

    private func detachTask(token: String, task: URLSessionTask?) {
        lock.lock()
        if let g = abortTokens[token] {
            if let t = task { g.tasks.removeAll { $0 === t } }
            if g.tasks.isEmpty { abortTokens.removeValue(forKey: token) }
        }
        lock.unlock()
    }

    private final class TransferDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let transferId: String
        let maxResp: Int
        let follow: Bool
        let reportProgress: Bool
        let bytesToUpload: Int
        let emitProgress: ([String: Any]) -> Void
        let onResponseCookies: (HTTPURLResponse, URL) -> Void
        let onComplete: (Result<String, LakeportPluginError>, URLSessionTask?) -> Void

        private let gate = NSLock()
        private var ended = false
        private var data = Data()
        private var expectedTotal: Int64 = -1
        private var bytesUploaded: Int64 = 0
        private var response: HTTPURLResponse?
        private weak var session: URLSession?
        private weak var task: URLSessionTask?
        private var deadline: DispatchWorkItem?

        init(transferId: String, maxResp: Int, follow: Bool, reportProgress: Bool, bytesToUpload: Int,
             emitProgress: @escaping ([String: Any]) -> Void,
             onResponseCookies: @escaping (HTTPURLResponse, URL) -> Void,
             onComplete: @escaping (Result<String, LakeportPluginError>, URLSessionTask?) -> Void) {
            self.transferId = transferId
            self.maxResp = maxResp
            self.follow = follow
            self.reportProgress = reportProgress
            self.bytesToUpload = bytesToUpload
            self.emitProgress = emitProgress
            self.onResponseCookies = onResponseCookies
            self.onComplete = onComplete
        }

        func attach(session: URLSession, task: URLSessionTask, timeoutMs: Int) {
            self.session = session
            self.task = task
            let item = DispatchWorkItem { [weak self] in
                self?.finish(.failure(.init(code: .runtimeError, message: "TIMEOUT_UNKNOWN_OUTCOME")))
            }
            self.deadline = item
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(timeoutMs), execute: item)
        }

        private func finish(_ result: Result<String, LakeportPluginError>) {
            gate.lock()
            if ended { gate.unlock(); return }
            ended = true
            let s = session; session = nil
            let t = task; task = nil
            deadline?.cancel(); deadline = nil
            data.removeAll()
            gate.unlock()
            s?.invalidateAndCancel()
            onComplete(result, t)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                        totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
            gate.lock(); bytesUploaded = totalBytesSent; gate.unlock()
            if reportProgress {
                let total: Any
                if totalBytesExpectedToSend > 0 {
                    total = totalBytesExpectedToSend
                } else if bytesToUpload > 0 {
                    total = bytesToUpload
                } else {
                    total = NSNull()
                }
                emitProgress(["transferId": transferId, "phase": "uploading", "bytesTransferred": totalBytesSent, "totalBytes": total])
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                finish(.failure(.init(code: .runtimeError, message: "INVALID_HTTP_RESPONSE")))
                return
            }
            gate.lock()
            let live = !ended
            if live {
                self.response = http
                self.expectedTotal = http.expectedContentLength
            }
            gate.unlock()
            if live, let url = http.url { onResponseCookies(http, url) }
            completionHandler(live ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            gate.lock()
            if ended { gate.unlock(); return }
            if chunk.count > maxResp - data.count {
                gate.unlock()
                finish(.failure(.init(code: .runtimeError, message: "RESPONSE_LIMIT")))
                return
            }
            data.append(chunk)
            let count = data.count
            let expected = expectedTotal
            gate.unlock()
            if reportProgress {
                let total: Any = expected >= 0 ? expected : NSNull()
                emitProgress(["transferId": transferId, "phase": "downloading", "bytesTransferred": count, "totalBytes": total])
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            if let url = response.url { onResponseCookies(response, url) }
            if !follow {
                completionHandler(nil)
                finish(.failure(.init(code: .runtimeError, message: "REDIRECT_DISALLOWED_UNKNOWN_OUTCOME")))
                return
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let err = error as NSError? {
                if err.code == NSURLErrorCancelled {
                    finish(.failure(.init(code: .cancelled, message: "CANCELLED_UNKNOWN_OUTCOME")))
                } else if err.code == NSURLErrorTimedOut {
                    finish(.failure(.init(code: .runtimeError, message: "TIMEOUT_UNKNOWN_OUTCOME")))
                } else {
                    finish(.failure(.init(code: .runtimeError, message: "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME")))
                }
                return
            }
            gate.lock()
            guard !ended, let http = response else { gate.unlock(); return }
            let body = data
            let uploaded = bytesUploaded > 0 ? Int(bytesUploaded) : bytesToUpload
            gate.unlock()

            if reportProgress {
                emitProgress(["transferId": transferId, "phase": "complete", "bytesTransferred": body.count, "totalBytes": body.count])
            }

            var hdrPairs: [[String]] = []
            for (k, v) in http.allHeaderFields {
                let ks = String(describing: k)
                if ks.lowercased() != "set-cookie" {
                    hdrPairs.append([ks, String(describing: v)])
                }
            }
            let obj: [String: Any] = [
                "status": http.statusCode,
                "url": http.url?.absoluteString ?? "",
                "headers": hdrPairs,
                "bodyBase64": body.base64EncodedString(),
                "bytesUploaded": uploaded,
                "bytesDownloaded": body.count
            ]
            finish(.success(TransportTransferV2.jsonString(obj)))
        }
    }
}
