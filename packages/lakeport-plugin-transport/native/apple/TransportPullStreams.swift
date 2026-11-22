import Foundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

// Trusted URLSession transport glue. Bounded pull and explicit retirement;
// no credential/header fallback and no owner-lifetime ABI claim.
@available(macOS 12.0, iOS 15.0, *)
final class TransportPullStreams {
    private let lock = NSLock()
    private var operations: [String: PullOperation] = [:]
    private var failures: [String: LakeportPluginError] = [:]
    private var failureOrder: [String] = []
    private var ownedPhysical = 0
    func openOwned(payload: String, owner: LakeportOwnerScope, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        open(payload: payload, owner: owner, completion: completion)
    }
    private func open(payload: String, owner: LakeportOwnerScope?, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        do {
            let request = try TransportRequest(payload), id = UUID().uuidString
            lock.lock()
            guard operations.count < 4 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "STREAM_HANDLE_LIMIT") }
            guard owner == nil || ownedPhysical < 4 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "STREAM_CLEANUP_PENDING_LIMIT") }
            if owner != nil { ownedPhysical += 1 }
            let op = PullOperation(id: id, spec: request, opened: completion, physicalRelease: { [weak self] in
                guard owner != nil, let self = self else { return }
                self.lock.lock(); self.ownedPhysical -= 1; self.lock.unlock()
            }) { [weak self] error in
                guard let self = self else { return }
                self.lock.lock(); self.operations.removeValue(forKey: id)
                if let error = error {
                    self.failures[id] = error; self.failureOrder.append(id)
                    if self.failureOrder.count > 16 { self.failures.removeValue(forKey: self.failureOrder.removeFirst()) }
                }
                self.lock.unlock()
            }
            operations[id] = op; lock.unlock()
            if let owner = owner { op.bind(owner) }
            op.start()
        } catch let e as LakeportPluginError { completion(.failure(e)) }
        catch { completion(.failure(.init(code: .invalidArgs, message: "invalid stream request"))) }
    }
    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) -> Bool {
        switch method {
        case "capabilities.stream.v1": completion(.success("http-pull.v1"))
        case "open.stream.v1":
            open(payload: payload, owner: nil, completion: completion)
        case "read.stream.v1":
            do {
                guard payload.utf8.count <= 256 else { throw TransportWire.invalid("read wire limit") }
                let fields = try TransportWire.fields(payload, 2)
                guard TransportWire.matches(fields[1], "^[1-9][0-9]*$"), let count = Int(fields[1]), count <= 24576 else { throw TransportWire.invalid("read maxBytes must be 1...24576") }
                lock.lock(); let op = operations[fields[0]]
                let failure = op == nil ? failures.removeValue(forKey: fields[0]) : nil
                if failure != nil { failureOrder.removeAll { $0 == fields[0] } }
                lock.unlock()
                if let failure = failure { throw failure }
                guard let op = op else { throw LakeportPluginError(code: .unavailable, message: "UNKNOWN_OR_RETIRED_STREAM") }
                op.read(count: count, completion: completion)
            } catch let e as LakeportPluginError { completion(.failure(e)) }
            catch { completion(.failure(.init(code: .invalidArgs, message: "invalid read"))) }
        case "close.stream.v1":
            lock.lock(); let op = operations[payload]; lock.unlock()
            op?.fail(.init(code: .cancelled, message: "CANCELLED_UNKNOWN_OUTCOME"))
            lock.lock(); failures.removeValue(forKey: payload); failureOrder.removeAll { $0 == payload }; lock.unlock()
            completion(.success(op == nil ? "0" : "1"))
        default: return false
        }
        return true
    }
}

@available(macOS 12.0, iOS 15.0, *)
private final class PullOperation: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private typealias Iterator = URLSession.AsyncBytes.AsyncIterator
    let id: String, spec: TransportRequest
    private let gate = NSLock()
    private var opened: ((Result<String, LakeportPluginError>) -> Void)?
    private let retired: (LakeportPluginError?) -> Void
    private var pending: ((Result<String, LakeportPluginError>) -> Void)?
    private var session: URLSession?, deadline: DispatchWorkItem?
    private var networkTask: URLSessionTask?
    private var openingTask: Task<Void, Never>?, readingTask: Task<Void, Never>?
    private var iterator: Iterator?
    private var delivered = 0
    private var ended = false, closed = false
    private var ownerLease: LakeportOwnerScope.Registration?
    private let physicalRelease: () -> Void
    private var physicalReleased = false
    private var workers = 0
    init(id: String, spec: TransportRequest, opened: @escaping (Result<String, LakeportPluginError>) -> Void,
         physicalRelease: @escaping () -> Void, retired: @escaping (LakeportPluginError?) -> Void) {
        self.id = id; self.spec = spec; self.opened = opened; self.retired = retired; self.physicalRelease = physicalRelease
    }
    func bind(_ owner: LakeportOwnerScope) {
        let registration = owner.register { [weak self] in self?.fail(.init(code: .cancelled, message: "OWNER_REVOKED_UNKNOWN_OUTCOME")) }
        gate.lock(); let closed = self.closed
        if !closed { ownerLease = registration }; gate.unlock()
        if closed { registration.unregister() }
    }
    private func releasePhysical() {
        gate.lock(); let release = !physicalReleased; physicalReleased = true; gate.unlock()
        if release { physicalRelease() }
    }
    private func releaseIfClosed() {
        gate.lock(); let closed = self.closed && workers == 0; gate.unlock()
        if closed { releasePhysical() }
    }
    private func workerFinished() {
        gate.lock(); workers -= 1; gate.unlock(); releaseIfClosed()
    }
    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
        releaseIfClosed()
    }
    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = Double(spec.timeout) / 1000
        config.timeoutIntervalForResource = Double(spec.timeout) / 1000
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        let deadline = DispatchWorkItem { [weak self] in self?.fail(.init(code: .runtimeError, message: "TIMEOUT_UNKNOWN_OUTCOME")) }
        gate.lock()
        if closed { gate.unlock(); session.invalidateAndCancel(); return }
        self.session = session; self.deadline = deadline
        workers += 1
        openingTask = Task {
            defer { self.workerFinished() }
            do {
                let (bytes, response) = try await session.bytes(for: self.spec.request, delegate: self)
                self.completeOpen(bytes, response)
            } catch { self.networkFailure(error) }
        }
        gate.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(spec.timeout), execute: deadline)
    }
    private func networkFailure(_ error: Error) {
        fail(.init(code: .runtimeError, message: (error as NSError).code == NSURLErrorTimedOut ? "TIMEOUT_UNKNOWN_OUTCOME" : "NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME"))
    }
    func fail(_ error: LakeportPluginError) {
        gate.lock(); if closed { gate.unlock(); return }; closed = true
        let opened = self.opened, pending = self.pending, session = self.session, network = networkTask
        let opening = openingTask, reading = readingTask, abandoned = iterator
        let drain = opening == nil && reading == nil && abandoned != nil
        if drain { workers += 1 }
        let lease = ownerLease; ownerLease = nil
        self.opened = nil; self.pending = nil; self.session = nil; iterator = nil; networkTask = nil
        openingTask = nil; readingTask = nil; deadline?.cancel(); deadline = nil; gate.unlock()
        lease?.unregister(); opening?.cancel(); reading?.cancel(); network?.cancel(); session?.invalidateAndCancel(); retired(error)
        if drain, let abandoned = abandoned {
            // AsyncBytes can retain its terminal delivery until next() is driven.
            // Finish the cancelled iterator on one bounded cleanup task; do not
            // strand an idle stream's lease waiting only for session invalidation.
            Task {
                defer { self.workerFinished() }
                var discarded = abandoned
                do { while try await discarded.next() != nil {} } catch { /* expected cancellation */ }
            }
        } else if session == nil { releaseIfClosed() }
        opened?(.failure(error)); pending?(.failure(error))
    }
    private func completeOpen(_ bytes: URLSession.AsyncBytes, _ response: URLResponse) {
        guard let http = response as? HTTPURLResponse else { fail(.init(code: .runtimeError, message: "INVALID_HTTP_RESPONSE")); return }
        var headers = ""
        for (key, value) in http.allHeaderFields {
            if String(describing: key).lowercased() != "set-cookie" { headers += TransportWire.pack(String(describing: key), TransportWire.pack(String(describing: value), "")) }
        }
        let wire = TransportWire.join([id, String(http.statusCode), http.url?.absoluteString ?? "", headers])
        guard wire.utf8.count <= 60000 else { fail(.init(code: .runtimeError, message: "RESPONSE_HEADERS_LIMIT")); return }
        gate.lock(); if closed { gate.unlock(); return }
        iterator = bytes.makeAsyncIterator(); networkTask = bytes.task
        let opened = self.opened; self.opened = nil; openingTask = nil; gate.unlock()
        opened?(.success(wire))
    }
    func read(count: Int, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        gate.lock()
        if closed { gate.unlock(); completion(.failure(.init(code: .unavailable, message: "UNKNOWN_OR_RETIRED_STREAM"))); return }
        if pending != nil { gate.unlock(); completion(.failure(.init(code: .invalidArgs, message: "ONE_PENDING_READ_PER_STREAM"))); return }
        pending = completion
        if ended { gate.unlock(); completeRead(nil, Data(), true); return }
        guard let iterator = iterator else { pending = nil; gate.unlock(); completion(.failure(.init(code: .unavailable, message: "STREAM_NOT_OPEN"))); return }
        workers += 1
        readingTask = Task {
            defer { self.workerFinished() }
            do {
                var iterator = iterator, data = Data(), eof = false
                data.reserveCapacity(count)
                while data.count < count {
                    guard let byte = try await iterator.next() else { eof = true; break }
                    data.append(byte)
                }
                self.completeRead(iterator, data, eof)
            } catch { self.networkFailure(error) }
        }
        gate.unlock()
    }
    private func completeRead(_ iterator: Iterator?, _ data: Data, _ eof: Bool) {
        gate.lock(); if closed { gate.unlock(); return }
        guard data.count <= spec.limit - delivered else { gate.unlock(); fail(.init(code: .runtimeError, message: "RESPONSE_LIMIT")); return }
        let completion = pending; pending = nil; readingTask = nil
        let offset = delivered; delivered += data.count; ended = eof; self.iterator = iterator
        let terminal = eof && data.isEmpty
        let wire = TransportWire.join([String(offset), terminal ? "1" : "0", data.base64EncodedString()])
        let session = terminal ? self.session : nil
        let lease = terminal ? ownerLease : nil
        if terminal { closed = true; deadline?.cancel(); deadline = nil; self.session = nil; self.iterator = nil; networkTask = nil }
        if terminal { ownerLease = nil }
        gate.unlock()
        if terminal { lease?.unregister(); session?.finishTasksAndInvalidate(); retired(nil) }
        completion?(.success(wire))
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if !spec.follow { completionHandler(nil); fail(.init(code: .runtimeError, message: "REDIRECT_DISALLOWED_UNKNOWN_OUTCOME")); return }
        completionHandler(request)
    }
}
