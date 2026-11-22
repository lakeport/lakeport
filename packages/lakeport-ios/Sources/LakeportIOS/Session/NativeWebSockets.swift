import Foundation

/// All mutable connection state and callbacks are confined to the main queue.
final class NativeWebSockets: NSObject, URLSessionWebSocketDelegate {
    typealias Emit = (Int, UInt64, UInt64, String) -> Void
    private struct PendingSend {
        let request: UInt64
        let message: URLSessionWebSocketTask.Message
        let emit: Emit
    }
    private final class Connection {
        let id: UInt64
        let task: URLSessionWebSocketTask
        let emit: Emit
        var seq: UInt64 = 0
        var binarySeq: UInt64 = 0
        var opened = false
        var closed = false
        var receiving = false
        var completed = false
        var remoteClose: (UInt64, String)?
        var receiveError: Error?
        // Includes the in-flight message; at most sixteen retained sends.
        var outbound: [PendingSend] = []
        var sending = false
        var sendSerial: UInt64 = 0
        var sendDeadline: DispatchWorkItem?
        var pingTimer: DispatchSourceTimer?
        var pingDeadline: DispatchWorkItem?
        var awaitingPing = false
        var pingSerial: UInt64 = 0
        init(_ id: UInt64, _ task: URLSessionWebSocketTask, _ emit: @escaping Emit) {
            self.id = id; self.task = task; self.emit = emit
        }
    }
    private var connections: [UInt64: Connection] = [:]
    private var session: URLSession?
    private var stopped = false
    // Foreground liveness only: the OS may suspend the main queue in background.
    var sendTimeout: TimeInterval = 10
    var heartbeatInterval: TimeInterval = 30
    var heartbeatTimeout: TimeInterval = 10
    var sessionFactory: (URLSessionWebSocketDelegate) -> URLSession = { URLSession(configuration: .default, delegate: $0, delegateQueue: .main) }

    func sendBytes(connId: UInt64, reqId: UInt64 = 0, base64: String, emit: Emit? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.queueBytes(connId, reqId, base64, emit)
        }
    }
    private func queueBytes(_ id: UInt64, _ request: UInt64, _ base64: String, _ emit: Emit?) {
        guard let c = connections[id] else { emit?(10, id, 1006, "not_open"); return }
        guard !c.closed else { return }
        guard base64.utf8.count <= 65000 else { finish(c, 1009, "message_too_large"); return }
        // Ignore only the established four ASCII whitespace characters. A
        // decode/re-encode comparison rejects unused bits, raw tails and garbage.
        let compact = base64.utf8.filter { $0 != 32 && $0 != 9 && $0 != 13 && $0 != 10 }
        guard let encoded = String(bytes: compact, encoding: .utf8),
              let data = Data(base64Encoded: encoded), data.base64EncodedString() == encoded else {
            finish(c, 1003, "invalid_base64"); return
        }
        guard data.count <= 48750 else { finish(c, 1009, "message_too_large"); return }
        enqueue(c, PendingSend(request: request, message: .data(data), emit: emit ?? c.emit))
    }
    private func enqueue(_ c: Connection, _ send: PendingSend) {
        guard !c.closed else { return }
        guard c.opened else { finish(c, 1006, "not_open"); return }
        guard c.outbound.count < 16 else { finish(c, 1013, "send_queue_full"); return }
        c.outbound.append(send); sendNext(c)
    }
    private func sendNext(_ c: Connection) {
        guard !stopped, !c.closed, !c.sending, let next = c.outbound.first else { return }
        c.sending = true; c.sendSerial += 1
        let serial = c.sendSerial
        let deadline = DispatchWorkItem { [weak self, weak c] in
            guard let self, let c, !c.closed, c.sending, c.sendSerial == serial else { return }
            self.finish(c, 1006, "send_timeout")
        }
        c.sendDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + sendTimeout, execute: deadline)
        c.task.send(next.message) { [weak self, weak c] error in
            DispatchQueue.main.async {
                guard let self, let c, !self.stopped, !c.closed, c.sending, c.sendSerial == serial else { return }
                c.sendDeadline?.cancel(); c.sendDeadline = nil; c.sending = false
                if error != nil { self.finish(c, 1006, "send_error"); return }
                c.outbound.removeFirst()
                next.emit(9, next.request, c.id, "")
                self.sendNext(c)
            }
        }
    }

    func execute(_ op: Int, _ req: UInt64, _ arg1: String, _ arg2: String, emit: @escaping Emit) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.stopped else { return }
            if op == 9 {
                guard self.connections[req] == nil else { return }
                guard self.connections.count < 4 else { emit(10, req, 1013, "connection_limit"); return }
                guard let url = URL(string: arg1), ["ws", "wss"].contains(url.scheme ?? ""), url.host != nil,
                      url.user == nil, url.password == nil, url.fragment == nil,
                      arg2.utf8.allSatisfy({ Array("!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8).contains($0) }) else {
                    emit(10, req, 1006, "invalid_url"); return
                }
                if self.session == nil { self.session = self.sessionFactory(self) }
                let task = arg2.isEmpty ? self.session!.webSocketTask(with: url) : self.session!.webSocketTask(with: url, protocols: [arg2])
                task.maximumMessageSize = 65000
                self.connections[req] = Connection(req, task, emit)
                task.resume()
            } else {
                guard !arg1.isEmpty, arg1.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let id = UInt64(arg1) else { return }
                if op == 15 {
                    self.queueBytes(id, req, arg2, emit)
                    return
                }
                guard let c = self.connections[id] else { emit(10, id, 1006, "not_open"); return }
                guard !c.closed else { return }
                guard c.opened else { self.finish(c, 1006, "not_open"); return }
                if op == 10 {
                    guard arg2.utf8.count <= 65000 else { self.finish(c, 1009, "message_too_large"); return }
                    self.enqueue(c, PendingSend(request: req, message: .string(arg2), emit: c.emit))
                } else if op == 11 {
                    self.finish(c, 1000, arg2)
                }
            }
        }
    }
    static func cap(_ s: String, _ n: Int = 65000) -> String {
        var bytes = Array(s.utf8.prefix(n))
        while !bytes.isEmpty {
            if let text = String(bytes: bytes, encoding: .utf8) { return text }
            bytes.removeLast()
        }
        return ""
    }
    private func finish(_ c: Connection, _ code: UInt64, _ reason: String) {
        guard !c.closed else { return }; c.closed = true
        c.sendDeadline?.cancel(); c.sendDeadline = nil; c.outbound.removeAll(); c.sending = false
        c.pingTimer?.cancel(); c.pingTimer = nil
        c.pingDeadline?.cancel(); c.pingDeadline = nil
        let close: URLSessionWebSocketTask.CloseCode = code == 1000 ? .normalClosure : (code == 1009 ? .messageTooBig : (code == 1007 ? .invalidFramePayloadData : .goingAway))
        c.task.cancel(with: close, reason: code == 1000 ? Data(Self.cap(reason, 123).utf8) : nil)
        if !stopped { c.emit(10, c.id, code, Self.cap(reason)) }
        retire(c)
    }
    private func retire(_ c: Connection) {
        if c.completed && c.closed && !c.receiving { connections.removeValue(forKey: c.id) }
    }
    private func receive(_ c: Connection) {
        c.receiving = true
        c.task.receive { [weak self, weak c] result in
            DispatchQueue.main.async {
                guard let self, let c, !self.stopped else { return }
                c.receiving = false
                if c.closed { self.retire(c); return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        guard text.utf8.count <= 65000 else { self.finish(c, 1009, "message_too_large"); return }
                        c.emit(8, c.id, c.seq, text)
                        c.seq += 1
                    case .data(let bytes):
                        guard bytes.count <= 48750 else { self.finish(c, 1009, "message_too_large"); return }
                        c.emit(15, c.id, c.binarySeq, bytes.base64EncodedString())
                        c.binarySeq += 1
                    @unknown default:
                        break
                    }
                    if let (code, reason) = c.remoteClose { self.finish(c, code, reason) }
                    else { self.receive(c) }
                case .failure(let error):
                    c.receiveError = error
                    self.finishAfterCompletion(c, error)
                }
            }
        }
    }
    private func finishAfterCompletion(_ c: Connection, _ error: Error?) {
        if let (code, reason) = c.remoteClose { finish(c, code, reason); return }
        // receive callbacks race the serial delegate queue. Wait for its terminal
        // decision so a normal close cannot overtake the last complete message.
        guard c.completed else { return }
        let e = error as NSError?
        let tooLarge = c.task.closeCode == .messageTooBig || (e?.domain == NSURLErrorDomain && e?.code == NSURLErrorDataLengthExceedsMaximum) || (e?.domain == NSPOSIXErrorDomain && e?.code == Int(POSIXErrorCode.EMSGSIZE.rawValue))
        let close = c.task.closeCode.rawValue
        if tooLarge { finish(c, 1009, "message_too_large") }
        else if close > 0 && close != 1006 { finish(c, UInt64(close), "") }
        else { finish(c, 1006, "connection_error") }
    }
    private func startHeartbeat(_ c: Connection) {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + heartbeatInterval, repeating: heartbeatInterval)
        timer.setEventHandler { [weak self, weak c] in
            guard let self, let c, !self.stopped, !c.closed, !c.awaitingPing else { return }
            c.awaitingPing = true; c.pingSerial += 1
            let serial = c.pingSerial
            let deadline = DispatchWorkItem { [weak self, weak c] in
                guard let self, let c, !c.closed, c.awaitingPing, c.pingSerial == serial else { return }
                self.finish(c, 1006, "heartbeat_timeout")
            }
            c.pingDeadline = deadline
            DispatchQueue.main.asyncAfter(deadline: .now() + self.heartbeatTimeout, execute: deadline)
            c.task.sendPing { [weak self, weak c] error in
                DispatchQueue.main.async {
                    guard let self, let c, !self.stopped, !c.closed, c.pingSerial == serial else { return }
                    c.pingDeadline?.cancel(); c.pingDeadline = nil; c.awaitingPing = false
                    if error != nil { self.finish(c, 1006, "heartbeat_error") }
                }
            }
        }
        c.pingTimer = timer; timer.resume()
    }
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        guard let c = connections.values.first(where: { $0.task === webSocketTask }), !c.closed, !c.opened else { return }
        c.opened = true; c.emit(7, c.id, 101, `protocol` ?? ""); startHeartbeat(c); receive(c)
    }
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard let c = connections.values.first(where: { $0.task === webSocketTask }) else { return }
        if let reason, String(data: reason, encoding: .utf8) == nil { c.remoteClose = (1007, "invalid_utf8") }
        else { c.remoteClose = (UInt64(max(0, closeCode.rawValue)), reason.flatMap { String(data: $0, encoding: .utf8) } ?? "") }
        if !c.receiving, let (code, text) = c.remoteClose { finish(c, code, text) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let c = connections.values.first(where: { $0.task === task }) else { return }
        c.completed = true
        if !c.closed && !c.receiving { finishAfterCompletion(c, error ?? c.receiveError) }
        retire(c)
    }
    func cancelAll() {
        // Callers own this object on the UI thread, matching session dispatch.
        stopped = true
        for c in connections.values { c.closed = true; c.sendDeadline?.cancel(); c.outbound.removeAll(); c.sending = false; c.pingTimer?.cancel(); c.pingDeadline?.cancel(); c.task.cancel(with: .goingAway, reason: nil) }
        connections.removeAll(); session?.invalidateAndCancel(); session = nil
    }
    deinit { session?.invalidateAndCancel() }
}
