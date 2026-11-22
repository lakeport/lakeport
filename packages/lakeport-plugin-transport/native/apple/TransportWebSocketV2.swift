import Foundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// RFC 9110 §7.6.1 / RFC 6455 §4.2.2 `Connection` header normalization for Apple WebSockets.
/// Fixes multi-token (`Connection: keep-alive, Upgrade`), mixed-case, and duplicate hop-by-hop
/// `Connection` header conflicts when building `URLRequest` for `URLSessionWebSocketTask` or
/// validating upgrade handshake responses.
public enum TransportConnectionHeader {
    private static let hopByHopBlocked: Set<String> = [
        "connection", "upgrade", "keep-alive", "proxy-connection", "transfer-encoding",
        "host", "content-length", "sec-websocket-key", "sec-websocket-version",
        "sec-websocket-extensions", "sec-websocket-accept"
    ]

    public static func normalizeTokens(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    public static func normalize(_ raw: String) -> String {
        var seen = Set<String>()
        var out: [String] = []
        for tok in normalizeTokens(raw) where !seen.contains(tok) {
            seen.insert(tok)
            out.append(tok)
        }
        return out.joined(separator: ", ")
    }

    public static func containsUpgradeToken(_ raw: String) -> Bool {
        normalizeTokens(raw).contains("upgrade")
    }

    /// Strips hop-by-hop and WebSocket handshake-managed headers from caller-supplied headers
    /// before attaching them to a `URLRequest` for `URLSessionWebSocketTask`, preventing CFNetwork
    /// from rejecting or emitting malformed duplicate `Connection` headers.
    public static func sanitizeRequestHeaders(_ headers: [(String, String)]) -> [(String, String)] {
        headers.compactMap { pair in
            let key = pair.0.trimmingCharacters(in: .whitespacesAndNewlines)
            let lk = key.lowercased()
            guard !key.isEmpty, !hopByHopBlocked.contains(lk),
                  !pair.1.contains("\r"), !pair.1.contains("\n") else { return nil }
            return (key, pair.1)
        }
    }

    /// Validates an HTTP 101 WebSocket handshake response's `Connection` and `Upgrade` headers
    /// using normalized RFC 9110 comma-separated token matching.
    public static func validateUpgradeResponse(_ http: HTTPURLResponse) -> Bool {
        guard http.statusCode == 101 else { return false }
        var connValues: [String] = []
        var upgradeValues: [String] = []
        for (k, v) in http.allHeaderFields {
            let lk = String(describing: k).lowercased()
            if lk == "connection" { connValues.append(String(describing: v)) }
            else if lk == "upgrade" { upgradeValues.append(String(describing: v)) }
        }
        let hasConnUpgrade = containsUpgradeToken(connValues.joined(separator: ", "))
        let hasWsUpgrade = normalizeTokens(upgradeValues.joined(separator: ", ")).contains("websocket")
        return hasConnUpgrade && hasWsUpgrade
    }
}

/// Versioned WebSocket v2 plugin adapter for iOS & macOS (`ws.capabilities.v2`, `ws.events.v2`,
/// `ws.connect.v2`, `ws.send.v2`, `ws.close.v2`).
final class TransportWebSocketV2: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var listeners: [UUID: (String) -> Void] = [:]
    private var sockets: [String: SocketEntry] = [:]
    private var session: URLSession?

    private final class SocketEntry {
        let id: String
        let task: URLSessionWebSocketTask
        var opened = false
        var closed = false
        init(id: String, task: URLSessionWebSocketTask) { self.id = id; self.task = task }
    }

    func subscribeEvents(emit: @escaping (String) -> Void) -> (() -> Void) {
        let id = UUID()
        lock.lock(); listeners[id] = emit; lock.unlock()
        return { [weak self] in
            self?.lock.lock(); self?.listeners.removeValue(forKey: id); self?.lock.unlock()
        }
    }

    private func emitEvent(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else { return }
        lock.lock()
        let ls = Array(listeners.values)
        lock.unlock()
        for l in ls { l(str) }
    }

    private func ensureSession() -> URLSession {
        if let s = session { return s }
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        session = s
        return s
    }

    private static func parseObj(_ raw: String) throws -> [String: Any] {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LakeportPluginError(code: .invalidArgs, message: "Expected JSON object")
        }
        return obj
    }

    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) -> Bool {
        switch method {
        case "ws.capabilities.v2":
            completion(.success("ws.v2"))
            return true
        case "ws.connect.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let id = p["id"] as? String, !id.isEmpty, id.count <= 64,
                      let urlStr = p["url"] as? String, let url = URL(string: urlStr),
                      ["ws", "wss"].contains(url.scheme?.lowercased() ?? "") else {
                    throw LakeportPluginError(code: .invalidArgs, message: "invalid ws.connect.v2 request")
                }
                let protocols = (p["protocols"] as? [String]) ?? []
                let rawHeaders = ((p["headers"] as? [[String]]) ?? []).compactMap { pair -> (String, String)? in
                    pair.count == 2 ? (pair[0], pair[1]) : nil
                }
                let sanitized = TransportConnectionHeader.sanitizeRequestHeaders(rawHeaders)
                var req = URLRequest(url: url)
                for (k, v) in sanitized { req.addValue(v, forHTTPHeaderField: k) }
                if !protocols.isEmpty {
                    req.setValue(protocols.joined(separator: ", "), forHTTPHeaderField: "Sec-WebSocket-Protocol")
                }
                lock.lock()
                guard sockets[id] == nil else { lock.unlock(); throw LakeportPluginError(code: .invalidArgs, message: "duplicate ws id") }
                guard sockets.count < 8 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "ws limit") }
                let task = ensureSession().webSocketTask(with: req)
                task.maximumMessageSize = 1_048_576
                let entry = SocketEntry(id: id, task: task)
                sockets[id] = entry
                lock.unlock()
                task.resume()
                receiveLoop(entry)
                completion(.success("1"))
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid ws.connect.v2"))) }
            return true
        case "ws.send.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let id = p["id"] as? String, let kind = p["kind"] as? String else {
                    throw LakeportPluginError(code: .invalidArgs, message: "invalid ws.send.v2")
                }
                lock.lock()
                let entry = sockets[id]
                lock.unlock()
                guard let e = entry, !e.closed else {
                    throw LakeportPluginError(code: .unavailable, message: "socket not open")
                }
                let msg: URLSessionWebSocketTask.Message
                if kind == "text", let text = p["data"] as? String {
                    msg = .string(text)
                } else if kind == "binary", let b64 = p["dataBase64"] as? String, let data = Data(base64Encoded: b64) {
                    msg = .data(data)
                } else {
                    throw LakeportPluginError(code: .invalidArgs, message: "invalid ws frame")
                }
                e.task.send(msg) { err in
                    if let err = err {
                        completion(.failure(.init(code: .runtimeError, message: err.localizedDescription)))
                    } else {
                        completion(.success("1"))
                    }
                }
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid ws.send.v2"))) }
            return true
        case "ws.close.v2":
            do {
                let p = try Self.parseObj(payload)
                guard let id = p["id"] as? String else { throw LakeportPluginError(code: .invalidArgs, message: "id required") }
                let codeNum = (p["code"] as? Int) ?? 1000
                let reasonStr = (p["reason"] as? String) ?? ""
                lock.lock()
                let entry = sockets.removeValue(forKey: id)
                entry?.closed = true
                lock.unlock()
                if let e = entry {
                    let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: codeNum) ?? .normalClosure
                    e.task.cancel(with: closeCode, reason: reasonStr.data(using: .utf8))
                    completion(.success("1"))
                } else {
                    completion(.success("0"))
                }
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .invalidArgs, message: "invalid ws.close.v2"))) }
            return true
        default:
            return false
        }
    }

    private func receiveLoop(_ entry: SocketEntry) {
        entry.task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(.string(let text)):
                self.emitEvent(["id": entry.id, "type": "text", "data": text])
                self.receiveLoop(entry)
            case .success(.data(let data)):
                self.emitEvent(["id": entry.id, "type": "binary", "dataBase64": data.base64EncodedString()])
                self.receiveLoop(entry)
            case .success:
                self.receiveLoop(entry)
            case .failure(let err):
                self.finishSocket(entry, code: 1006, reason: err.localizedDescription)
            }
        }
    }

    private func finishSocket(_ entry: SocketEntry, code: Int, reason: String) {
        lock.lock()
        let wasClosed = entry.closed
        entry.closed = true
        sockets.removeValue(forKey: entry.id)
        lock.unlock()
        if !wasClosed {
            emitEvent(["id": entry.id, "type": "close", "code": code, "reason": reason])
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        lock.lock()
        let entry = sockets.values.first { $0.task === webSocketTask }
        entry?.opened = true
        lock.unlock()
        if let e = entry {
            emitEvent(["id": e.id, "type": "open", "protocol": `protocol` ?? ""])
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        lock.lock()
        let entry = sockets.values.first { $0.task === webSocketTask }
        lock.unlock()
        if let e = entry {
            let reasonText = reason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            finishSocket(e, code: closeCode.rawValue, reason: reasonText)
        }
    }
}
