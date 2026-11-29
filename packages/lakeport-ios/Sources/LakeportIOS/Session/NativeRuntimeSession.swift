import CLakeportLP2
import Foundation

fileprivate struct StagedInputDraft: Equatable, Sendable {
    let oldNodeId: UInt32
    let key: String
    let inputType: String
    let isMultiline: Bool
    let isPassword: Bool
    var bytes: [UInt8]

    mutating func scrubIfNeeded() {
        guard isPassword, !bytes.isEmpty else { return }
        for idx in bytes.indices { bytes[idx] = 0 }
    }
}

fileprivate final class StagedDraftBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [StagedInputDraft]

    init(_ drafts: [StagedInputDraft]) {
        self.storage = drafts
    }

    var drafts: [StagedInputDraft] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func scrub() {
        lock.lock()
        for idx in storage.indices { storage[idx].scrubIfNeeded() }
        lock.unlock()
    }

    deinit {
        for idx in storage.indices { storage[idx].scrubIfNeeded() }
    }
}

/// Platform resources are constructed in prepare. Commit only publishes already
/// prepared resources; discard retires this presentation's ownership once.
@MainActor
public protocol NativePreparedPresentation: AnyObject, Sendable {
    func commit()
    func discard()
}

@MainActor
public protocol NativePresentationHost: AnyObject, Sendable {
    /// Query physical platform state as well as forwarded semantic captures.
    /// True requires refusal until a host-state migration is available.
    var hasTransientInteraction: Bool { get }
    /// True while a native platform text control has an active IME marked-text session.
    var hasActiveInputComposition: Bool { get }
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation
}

public extension NativePresentationHost {
    /// Resource-only hosts have no physical interaction state. OS adapters
    /// override this for capture, focus, composition and unmigrated drafts.
    var hasTransientInteraction: Bool { false }
    /// True while a native platform text control has an active IME marked-text session.
    var hasActiveInputComposition: Bool { false }
}

/// Interactive UI state preserved across Mach-O HMR generation swaps on iOS & macOS.
public struct NativeScrollOffset: Equatable, Sendable {
    public let x: Float
    public let y: Float
    public init(x: Float, y: Float) { self.x = x; self.y = y }
}

public struct NativeSelectionSpan: Equatable, Sendable {
    public let location: Int
    public let length: Int
    public init(location: Int, length: Int) { self.location = location; self.length = length }
}

public struct NativeInteractiveSnapshot: Equatable, Sendable {
    public let focusedNodeKey: String?
    public let focusedNodeId: Int64?
    public let selectionStart: Int?
    public let selectionEnd: Int?
    public let selectionRangesByKey: [String: NativeSelectionSpan]
    public let selectionRangesById: [Int64: NativeSelectionSpan]
    public let scrollOffsetsByKey: [String: NativeScrollOffset]
    public let scrollOffsetsById: [Int64: NativeScrollOffset]
    public init(focusedNodeKey: String? = nil, focusedNodeId: Int64? = nil,
                selectionStart: Int? = nil, selectionEnd: Int? = nil,
                selectionRangesByKey: [String: NativeSelectionSpan] = [:],
                selectionRangesById: [Int64: NativeSelectionSpan] = [:],
                scrollOffsetsByKey: [String: NativeScrollOffset] = [:],
                scrollOffsetsById: [Int64: NativeScrollOffset] = [:]) {
        self.focusedNodeKey = focusedNodeKey
        self.focusedNodeId = focusedNodeId
        self.selectionStart = selectionStart
        self.selectionEnd = selectionEnd
        self.selectionRangesByKey = selectionRangesByKey
        self.selectionRangesById = selectionRangesById
        self.scrollOffsetsByKey = scrollOffsetsByKey
        self.scrollOffsetsById = scrollOffsetsById
    }
}

/// Optional refinement for platform presenters (UIKit/AppKit) that capture and restore
/// active focus, text selection/caret offset, live uncommitted control text, keyed
/// `<native-view>` mounts, and keyed scroll positions across HMR swaps.
@MainActor
public protocol NativeInteractiveStateHost: NativePresentationHost {
    func captureInteractiveState(frame: NativeFrame?) -> NativeInteractiveSnapshot
    func restoreInteractiveState(_ snapshot: NativeInteractiveSnapshot, frame: NativeFrame)
    func captureLiveControlTexts(frame: NativeFrame?) -> [UInt32: String]
    func rebindControlsForReplacement(from oldFrame: NativeFrame?, to newFrame: NativeFrame)
}

public extension NativeInteractiveStateHost {
    func captureLiveControlTexts(frame: NativeFrame?) -> [UInt32: String] { [:] }
    func rebindControlsForReplacement(from oldFrame: NativeFrame?, to newFrame: NativeFrame) {}
}

/// Admission precedes the Lean acknowledgement. Execution follows complete frame
/// publication. Completion is generation-scoped and is consumed at most once.
@MainActor
public protocol NativeCommandHost: AnyObject, Sendable {
    func admits(_ bytes: Data) -> Bool
    func execute(_ bytes: Data, responses: NativeCommandPort)
    func cancel(_ responses: NativeCommandPort)
}

/// Accepted means queued for Lean admission. Application decoder refusal is
/// reported separately in the session diagnostic; it is not an effect replay.
public enum NativeResponseAdmission: Sendable {
    case accepted, retired, backpressure
    case refused(String)
}

@MainActor
public struct NativeCommandPort: Sendable {
    public let id: UInt64
    fileprivate let deliver: @MainActor @Sendable (Data?, UInt32, Bool) -> NativeResponseAdmission
    /// A streaming operation may emit multiple responses before finishing.
    @discardableResult public func send(_ bytes: Data, message: UInt32 = 5) -> NativeResponseAdmission { deliver(bytes, message, false) }
    @discardableResult public func finish(_ bytes: Data? = nil, message: UInt32 = 5) -> NativeResponseAdmission { deliver(bytes, message, true) }
}

@MainActor
public struct NativeEventSink: Sendable {
    fileprivate let deliver: @MainActor @Sendable (UInt32, NativeElementEvent?, NativeTextCapture?) -> Bool
    @discardableResult public func element(_ serial: UInt32, _ event: NativeElementEvent) -> Bool { deliver(serial, event, nil) }
    @discardableResult public func input(_ serial: UInt32, _ text: String, sequence: UInt32 = 0) -> Bool {
        deliver(serial, nil, .init(.input, sequence: sequence, text: text))
    }
    @discardableResult public func text(_ serial: UInt32, _ capture: NativeTextCapture) -> Bool { deliver(serial, nil, capture) }
}

@MainActor
public final class NativeRuntimeSession {
    public struct Limits: Sendable {
        public var inputBytes: UInt32 = 16 * 1024 * 1024
        public var publicBytes: UInt32 = 32 * 1024 * 1024
        public var heldBytes: UInt32 = 32 * 1024 * 1024
        public var pendingEffects: Int = 1024
        public var queuedResponses: Int = 4096
        public var queuedResponseBytes: Int = 32 * 1024 * 1024
        public var activeTextCompositions: Int = 32
        public init() {}
    }
    public enum Motion: Sendable { case live, atRest
        fileprivate var cValue: LpNativeMotionPolicy { self == .live ? LP_NATIVE_MOTION_LIVE : LP_NATIVE_MOTION_AT_REST }
    }
    private struct Refusal: Error { let reason: String }
    fileprivate struct CommandKey: Hashable {
        let commit: UInt32, index: UInt32
        func follows(_ other: CommandKey?) -> Bool {
            guard let other else { return true }
            return commit > other.commit || (commit == other.commit && index > other.index)
        }
    }
    fileprivate struct ReleasedCommand { let key: CommandKey, bytes: Data, identifier: UInt64 }
    private struct Ticket: Hashable { let generation: UInt64, command: CommandKey, identifier: UInt64 }
    private struct Completion { let ticket: Ticket, response: Data?, message: UInt32, terminal: Bool }
    private static var nextIdentity: UInt64 = 1
    private static func identity() throws -> UInt64 {
        guard nextIdentity < UInt64.max else { throw NativeRuntimeClient.Failure("native admission identity exhausted") }
        let value = nextIdentity; nextIdentity += 1; return value
    }

    private var runtime: NativeRuntimeClient
    private var model: NativeModelOwner
    private let presenter: any NativePresentationHost
    private let commandHost: (any NativeCommandHost)?
    private let limits: Limits
    private let motion: Motion
    private let sample: @MainActor @Sendable () -> Double
    private var presentation: (any NativePreparedPresentation)?
    private var styles: Data
    private var codeIdentity: UInt64
    private var eventIdentity: UInt64 = 0
    private var busy = false, failed = false, emittingCommands = false
    private var lastReleasedCommand: CommandKey?
    private var inFlight = Set<Ticket>()
    private var ports: [Ticket: NativeCommandPort] = [:]
    private var finishing = Set<Ticket>()
    private var deferredCompletions: [Completion] = []
    private var completionBytes = 0
    private var completionDrainScheduled = false
    private var drainingCompletions = false
    private var compositions: [UInt32: UInt32] = [:]
    public private(set) var frame: NativeFrame?
    public private(set) var epoch: NativeEpoch
    public private(set) var isStarted = false
    public private(set) var isClosed = false
    public private(set) var lastDiagnostic: String?
    public var hasActiveTextComposition: Bool { !compositions.isEmpty || presenter.hasActiveInputComposition }
    /// Called on the main actor when the last active IME composition commits/ends
    /// so HMR coordinators can automatically flush deferred generation swaps.
    public var onCompositionEnd: (@MainActor @Sendable () -> Void)?
    /// Platform text controls call this when marked-text IME composition finishes.
    public func notifyMarkedTextCompositionEnded() {
        if compositions.isEmpty && !presenter.hasActiveInputComposition {
            onCompositionEnd?()
        }
    }
    /// The platform owns composition, capture and other transient input state.
    /// Until a corresponding host-state migrator exists, replacement refuses it.
    public var transientInteractionActive = false

    public init(epoch: NativeEpoch = .init(owner: 42, lifetime: 1, reload: 1),
                callbacks: LpNativeHostCallbacks, viewport: NativeViewport, stylesheet: Data,
                presenter: any NativePresentationHost, commandHost: (any NativeCommandHost)? = nil,
                initialModule: URL? = nil, limits: Limits = .init(), motion: Motion = .live,
                sampleTime: @escaping @MainActor @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }) throws {
        guard limits.inputBytes > 0, limits.inputBytes <= Int32.max, limits.publicBytes >= 56,
              limits.publicBytes <= Int32.max, limits.heldBytes <= Int32.max,
              limits.pendingEffects > 0, limits.queuedResponses > 0, limits.queuedResponseBytes > 0, limits.activeTextCompositions > 0 else {
            throw NativeRuntimeClient.Failure("native session limits exceed the wire representation")
        }
        let client = try NativeRuntimeClient(moduleURL: initialModule, inputCapacity: limits.inputBytes,
                                            publicCapacity: min(262_144, limits.publicBytes), heldCapacity: min(262_144, limits.heldBytes))
        var error = LpNativeError(), cb = callbacks
        let state = stylesheet.withUnsafeBytes { raw in
            lpam_create(epoch.cValue, &cb, viewport.cValue, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, &error)
        }
        guard let state else { try? client.close(); throw NativeRuntimeClient.Failure(NativeModelOwner.diagnostic(error)) }
        runtime = client; model = NativeModelOwner(owned: state); self.epoch = epoch; styles = stylesheet
        self.presenter = presenter; self.commandHost = commandHost; self.limits = limits; self.motion = motion
        sample = sampleTime; codeIdentity = try Self.identity()
    }

    deinit {
        let client = runtime, state = model, old = presentation, host = commandHost, cancellations = Array(ports.values)
        Task { @MainActor in
            for port in cancellations { host?.cancel(port) }
            old?.discard(); try? client.close(); state.close()
        }
    }

    private func available() throws {
        guard !isClosed, !failed, !busy, !emittingCommands else { throw Refusal(reason: "native session is closed, failed, publishing or releasing commands") }
    }
    private func sink(_ identity: UInt64) -> NativeEventSink {
        NativeEventSink { [weak self] serial, event, input in
            guard let self, self.eventIdentity == identity, self.isStarted, !self.isClosed, !self.failed, !self.busy, !self.emittingCommands else { return false }
            do {
                if let event { try self.perform { event.withCEvent { lpam_prepare_element(self.model.pointer, serial, $0) } } }
                else if let input {
                    if input.kind == .compositionStart && self.compositions[serial] == nil && self.compositions.count >= self.limits.activeTextCompositions {
                        throw Refusal(reason: "native active composition budget exhausted")
                    }
                    let wasComposing = !self.compositions.isEmpty
                    try self.perform { input.text.utf8CString.withUnsafeBufferPointer { buffer in
                        lpam_prepare_text_capture(self.model.pointer, serial, input.kind.rawValue, input.sequence, input.origin.rawValue,
                            UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: UInt8.self), input.text.utf8.count)
                    } }
                    if input.origin == .captured {
                        if input.kind == .compositionStart && self.frame?.node(Int64(serial))?.kind == 3 { self.compositions[serial] = input.sequence }
                        else if input.kind == .compositionEnd && self.compositions[serial] == input.sequence {
                            self.compositions.removeValue(forKey: serial)
                            if wasComposing && self.compositions.isEmpty && !self.presenter.hasActiveInputComposition {
                                self.onCompositionEnd?()
                            }
                        }
                    }
                }
                else { return false }
                return true
            } catch { self.lastDiagnostic = String(describing: error); return false }
        }
    }

    private static func data(_ pointer: UnsafePointer<UInt8>?, _ count: Int) throws -> Data {
        guard count >= 0, count <= Int(Int32.max), count == 0 || pointer != nil else {
            throw NativeRuntimeClient.Failure("invalid native byte span")
        }
        return count == 0 ? Data() : Data(bytes: pointer!, count: count)
    }

    private static func describeReject(_ reject: LpRejectX, isDrain: Bool) -> String {
        if reject.kind == 4 && reject.code == 0 {
            let field = isDrain ? "StyledApp.profile.drain.maxCount" : "StyledApp.profile.input.maxCount"
            let example = isDrain
                ? "profile := ⟨⟨64, 131072⟩, ⟨128, 131072⟩⟩"
                : "profile := ⟨⟨128, 131072⟩, ⟨64, 131072⟩⟩"
            return "commandTooMany: step emitted more commands than \(field) (default 64). Override `profile` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp record (e.g. `\(example)`); see `lakeport docs command-limits`."
        }
        if reject.kind == 7 && reject.code == 0 {
            let field = isDrain ? "StyledApp.profile.drain.maxTotalBytes" : "StyledApp.profile.input.maxTotalBytes"
            let example = isDrain
                ? "profile := ⟨⟨64, 131072⟩, ⟨64, 262144⟩⟩"
                : "profile := ⟨⟨64, 262144⟩, ⟨64, 131072⟩⟩"
            return "commandTotalTooLarge: step encoded command bytes exceeded \(field) (default 131072 bytes). Override `profile` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp record (e.g. `\(example)`); see `lakeport docs command-limits`."
        }
        return "Lean request refused: \(reject.kind)/\(reject.code)"
    }

    private func exchange(_ client: NativeRuntimeClient, _ state: NativeModelOwner,
                          isDrain: Bool = false,
                          prepare: () -> Bool) throws -> [ReleasedCommand] {
        guard prepare() else { throw Refusal(reason: "native request preparation refused") }
        var publicCap: UInt32 = min(262_144, limits.publicBytes), heldCap: UInt32 = min(262_144, limits.heldBytes)
        for _ in 0..<5 {
            var size = 0
            let request = try Self.data(lpam_request_bytes(state.pointer, &size), size)
            guard request.count <= limits.inputBytes else {
                _ = lpam_cancel_unexecuted_request(state.pointer); throw Refusal(reason: "native request exceeds the configured input budget")
            }
            let token = client.token
            let packet: NativeRuntimeClient.Packet
            do { packet = try client.dispatch(request, publicCap: publicCap, heldCap: heldCap) }
            catch {
                if client.token == token { _ = lpam_cancel_unexecuted_request(state.pointer) }
                throw error
            }
            if packet.status == -2 || packet.status == -3 {
                _ = lpam_cancel_unexecuted_request(state.pointer); throw Refusal(reason: "native C preflight refused capacity/input")
            }
            guard packet.status == 1 || packet.status == 2 else { throw NativeRuntimeClient.Failure("native runtime failed: \(packet.status)") }
            var error = [CChar](repeating: 0, count: 256)
            let accepted = packet.publicBytes.withUnsafeBytes { pub in packet.heldBytes.withUnsafeBytes { held in
                error.withUnsafeMutableBufferPointer { diagnostic in
                    lpam_accept(state.pointer, packet.status, pub.bindMemory(to: UInt8.self).baseAddress, pub.count,
                                held.bindMemory(to: UInt8.self).baseAddress, held.count, diagnostic.baseAddress, diagnostic.count)
                }
            } }
            guard accepted else {
                throw NativeRuntimeClient.Failure(String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
            }
            if packet.status == 1 {
                var reject = LpRejectX()
                guard lpam_reject(state.pointer, &reject) else { throw NativeRuntimeClient.Failure("missing native refusal metadata") }
                if reject.kind != 9 {
                    let message = Self.describeReject(reject, isDrain: isDrain)
                    if reject.kind == 4 || reject.kind == 7 {
                        fputs("[lakeport-apple] \(message)\n", stderr)
                    }
                    throw Refusal(reason: message)
                }
                let nextPublic = max(publicCap, reject.need_public), nextHeld = max(heldCap, reject.need_held)
                guard nextPublic > publicCap || nextHeld > heldCap, nextPublic <= limits.publicBytes, nextHeld <= limits.heldBytes else {
                    throw Refusal(reason: "native output exceeds the configured budget")
                }
                publicCap = nextPublic; heldCap = nextHeld
                guard lpam_retry_capacity(state.pointer) else { throw NativeRuntimeClient.Failure("native capacity retry refused") }
                continue
            }
            var released: [ReleasedCommand] = []
            for index in 0..<lpam_command_count(state.pointer) {
                var count = 0, commit: UInt32 = 0, command: UInt32 = 0
                let pointer = lpam_command(state.pointer, index, &count, &commit, &command)
                released.append(ReleasedCommand(key: CommandKey(commit: commit, index: command), bytes: try Self.data(pointer, count), identifier: try Self.identity()))
            }
            return released
        }
        throw Refusal(reason: "native capacity retry budget exhausted")
    }

    /// Ordinary initialize/ack/drain, with a complete private C frame built before
    /// every acknowledgement. No command is executed in this function.
    private func advance(_ client: NativeRuntimeClient, _ state: NativeModelOwner, candidate: Bool,
                         allowCandidateCommands: Bool = false,
                         prepare: () -> Bool) throws -> (NativeFrame, [ReleasedCommand]) {
        var released = try exchange(client, state, prepare: prepare)
        for _ in 0..<16 {
            if candidate && !allowCandidateCommands && (lpam_has_held_commands(state.pointer) || !released.isEmpty) {
                throw Refusal(reason: "candidate commands require an explicit reconciliation contract")
            }
            for index in 0..<lpam_held_command_count(state.pointer) {
                var count = 0
                let bytes = try Self.data(lpam_held_command(state.pointer, index, &count), count)
                guard commandHost?.admits(bytes) == true else { throw Refusal(reason: "host does not admit a pending command") }
            }
            var error = LpNativeError()
            guard lpam_build_frame(state.pointer, sample(), motion.cValue, &error) == LP_NATIVE_READY else {
                throw NativeRuntimeClient.Failure("native frame refused: \(NativeModelOwner.diagnostic(error))")
            }
            let clock = state.clock
            if clock.phase == UInt32(LP_PHASE_AWAIT_ACK.rawValue) || clock.phase == UInt32(LP_PHASE_AWAIT_REMOUNT_ACK.rawValue) {
                released += try exchange(client, state) { lpam_prepare_ack(state.pointer) }
            } else if clock.phase == UInt32(LP_PHASE_IDLE.rawValue) && clock.readiness == UInt32(LP_READY_DRAIN_OBSERVER.rawValue) {
                released += try exchange(client, state, isDrain: true) { lpam_prepare_drain(state.pointer) }
            } else {
                guard clock.phase == UInt32(LP_PHASE_IDLE.rawValue), clock.readiness == UInt32(LP_READY_ACCEPT_EXTERNAL.rawValue) else {
                    throw Refusal(reason: "native protocol is not ready for external input")
                }
                let budget = allowCandidateCommands ? limits.pendingEffects : (limits.pendingEffects - inFlight.count)
                guard released.count <= budget else { throw Refusal(reason: "native pending effect budget exhausted") }
                var previous = candidate ? nil : lastReleasedCommand
                for command in released {
                    guard command.key.follows(previous), commandHost?.admits(command.bytes) == true else {
                        throw Refusal(reason: "host command replay/admission refused")
                    }
                    previous = command.key
                }
                return (try state.frame(), released)
            }
        }
        throw Refusal(reason: "native acknowledgement/drain budget exhausted")
    }

    private func emit(_ commands: [ReleasedCommand]) {
        guard let host = commandHost, !commands.isEmpty else { return }
        emittingCommands = true
        let tickets = commands.map { Ticket(generation: codeIdentity, command: $0.key, identifier: $0.identifier) }
        for ticket in tickets {
            lastReleasedCommand = ticket.command; inFlight.insert(ticket)
            ports[ticket] = NativeCommandPort(id: ticket.identifier) { [weak self] data, message, terminal in
                self?.enqueueCompletion(ticket, response: data, message: message, terminal: terminal) ?? .retired
            }
        }
        for (command, ticket) in zip(commands, tickets) { host.execute(command.bytes, responses: ports[ticket]!) }
        emittingCommands = false; flushCompletions()
    }

    private func enqueueCompletion(_ ticket: Ticket, response: Data?, message: UInt32, terminal: Bool) -> NativeResponseAdmission {
        guard !isClosed, !failed, codeIdentity == ticket.generation, inFlight.contains(ticket), !finishing.contains(ticket) else { return .retired }
        let count = response?.count ?? 0
        if let response {
            let admission = response.withUnsafeBytes { raw in
                lpam_named_response_fits(raw.bindMemory(to: UInt8.self).baseAddress, raw.count, limits.inputBytes)
            }
            if admission == 0 {
                let reason = "native response exceeds the encoded request input budget"
                lastDiagnostic = reason; return .refused(reason)
            }
            if admission < 0 { lastDiagnostic = "native response encoder allocation unavailable"; return .backpressure }
        }
        guard deferredCompletions.count < limits.queuedResponses, count <= limits.queuedResponseBytes - completionBytes else {
            lastDiagnostic = "native response queue budget exhausted"; return .backpressure
        }
        if terminal { finishing.insert(ticket) }
        deferredCompletions.append(Completion(ticket: ticket, response: response, message: message, terminal: terminal))
        completionBytes += count; flushCompletions(); return .accepted
    }
    private func flushCompletions() {
        guard !busy, !emittingCommands, !drainingCompletions, !completionDrainScheduled, !deferredCompletions.isEmpty else { return }
        completionDrainScheduled = true
        Task { @MainActor [weak self] in self?.drainCompletions() }
    }
    private func drainCompletions() {
        completionDrainScheduled = false
        guard !busy, !emittingCommands, !drainingCompletions else { return }
        drainingCompletions = true
        // Keep native event delivery cooperative even for immediate effect chains.
        for _ in 0..<64 {
            if busy || deferredCompletions.isEmpty { break }
            let completion = deferredCompletions.removeFirst(); completionBytes -= completion.response?.count ?? 0
            let ticket = completion.ticket
            guard !isClosed, !failed, codeIdentity == ticket.generation, inFlight.contains(ticket) else { continue }
            if completion.terminal { inFlight.remove(ticket); finishing.remove(ticket); ports.removeValue(forKey: ticket) }
            if let response = completion.response {
                do { try sendNamed(completion.message, bytes: response) }
                catch { lastDiagnostic = String(describing: error) }
            }
        }
        drainingCompletions = false; flushCompletions()
    }

    private func perform(_ prepare: () -> Bool) throws {
        try available(); busy = true
        let sequence = model.clock.next_sequence
        do {
            let (next, commands) = try advance(runtime, model, candidate: false, prepare: prepare)
            let events = try Self.identity()
            let staged = try presenter.prepare(frame: next, events: sink(events))
            let old = presentation
            compositions = compositions.filter { next.node(Int64($0.key))?.kind == 3 }
            eventIdentity = events; frame = next; presentation = staged
            staged.commit(); old?.discard(); busy = false; lastDiagnostic = nil
            emit(commands); flushCompletions()
        } catch {
            let clock = model.clock
            if !(error is Refusal) || clock.request_pending || clock.next_sequence != sequence || clock.phase != UInt32(LP_PHASE_IDLE.rawValue) { failed = true }
            busy = false; flushCompletions(); lastDiagnostic = String(describing: error); throw error
        }
    }

    public func start() throws {
        try available(); guard !isStarted else { throw Refusal(reason: "native session already started") }
        try runtime.initialize(); isStarted = true
        try perform { lpam_prepare_initialize(model.pointer) }
    }
    public var currentUrl: String? { frame?.currentUrl }

    public func navigate(_ url: String) throws {
        guard isStarted else { throw Refusal(reason: "native session not started") }
        var buf = LpByteBuf()
        lp_buf_init(&buf)
        defer { lp_buf_free(&buf) }
        let encoded = url.withCString { lp_codec_encode_navigate($0, &buf) }
        guard encoded, let ptr = buf.data else {
            throw Refusal(reason: "native navigate payload encoding refused")
        }
        try sendNamed(UInt32(LP_NAMED_NAVIGATE), bytes: Data(bytes: ptr, count: buf.len))
    }

    /// Deliver exactly one initial navigate for a fresh routed session (launch URL or default route).
    /// Never called on HMR replacement / checkpoint restore.
    public func deliverInitialNavigateIfRouted(launchUrl: String? = nil) throws {
        if let explicit = launchUrl, !explicit.isEmpty {
            try navigate(explicit)
            return
        }
        guard let defaultUrl = currentUrl else { return }
        do {
            try navigate(defaultUrl.isEmpty ? "/" : defaultUrl)
        } catch is Refusal where !failed && !isClosed {
            // App reflects RouterShell metadata without decoding LP_NAMED_NAVIGATE; keep session alive.
        }
    }

    public func sendNamed(_ message: UInt32, bytes: Data) throws {
        guard isStarted else { throw Refusal(reason: "native session not started") }
        try perform { bytes.withUnsafeBytes { raw in
            lpam_prepare_named(model.pointer, message, raw.bindMemory(to: UInt8.self).baseAddress, raw.count)
        } }
    }

    public func close() throws {
        if isClosed { return }; guard !busy, !emittingCommands else { throw Refusal(reason: "native publication or command release in progress") }
        busy = true; isClosed = true; eventIdentity = 0
        let cancellations = Array(ports.values)
        inFlight.removeAll(); ports.removeAll(); finishing.removeAll(); deferredCompletions.removeAll(); completionBytes = 0; compositions.removeAll()
        for port in cancellations { commandHost?.cancel(port) }
        let old = presentation; presentation = nil; frame = nil
        defer { model.close(); busy = false }
        old?.discard(); try runtime.close()
    }

    private nonisolated static func scrubDrafts(_ drafts: inout [StagedInputDraft]) {
        for idx in drafts.indices { drafts[idx].scrubIfNeeded() }
    }

    private static func cErrorString(_ buffer: [CChar], fallback: String) -> String {
        let text = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return text.isEmpty ? fallback : text
    }

    private func collectAndValidateDrafts() throws -> [StagedInputDraft] {
        var diag = [CChar](repeating: 0, count: 256)
        let nvOk = diag.withUnsafeMutableBufferPointer { buf in
            lpam_validate_live_native_views(model.pointer, buf.baseAddress, buf.count)
        }
        guard nvOk else {
            throw Refusal(reason: Self.cErrorString(diag, fallback: "HMR refused: invalid or unkeyed live native-view"))
        }
        diag = [CChar](repeating: 0, count: 256)
        let draftsOk = diag.withUnsafeMutableBufferPointer { buf in
            lpam_validate_live_input_drafts(model.pointer, buf.baseAddress, buf.count)
        }
        guard draftsOk else {
            throw Refusal(reason: Self.cErrorString(diag, fallback: "HMR refused: invalid or unkeyed input draft"))
        }

        let liveControlTexts: [UInt32: String] = {
            let wasBusy = busy; busy = true
            defer { busy = wasBusy }
            return (presenter as? any NativeInteractiveStateHost)?.captureLiveControlTexts(frame: frame) ?? [:]
        }()

        let mirrorDraftCount = lpam_collect_mirror_draft_ids(model.pointer, nil, 0)
        var candidateIds = Set<UInt32>(liveControlTexts.keys)
        if mirrorDraftCount > 0 {
            var mirrorIds = [UInt32](repeating: 0, count: mirrorDraftCount)
            let got = mirrorIds.withUnsafeMutableBufferPointer { buf in
                lpam_collect_mirror_draft_ids(model.pointer, buf.baseAddress, buf.count)
            }
            for idx in 0..<min(got, mirrorIds.count) {
                candidateIds.insert(mirrorIds[idx])
            }
        }
        guard !candidateIds.isEmpty else { return [] }

        var drafts: [StagedInputDraft] = []
        do {
            for nodeId in candidateIds.sorted() {
                var keyBuf = [CChar](repeating: 0, count: 512)
                var typeBuf = [CChar](repeating: 0, count: 64)
                var errBuf = [CChar](repeating: 0, count: 256)
                var commPtr: UnsafePointer<UInt8>?
                var commLen = 0
                var mirPtr: UnsafePointer<UInt8>?
                var mirLen = 0
                var isMultiline = false
                var isPassword = false

                // If nodeId came only from liveControlTexts, first check if its text actually differs
                // from the mirror/committed text before requiring a unique key on untouched controls.
                let inspected = keyBuf.withUnsafeMutableBufferPointer { kPtr in
                    typeBuf.withUnsafeMutableBufferPointer { tPtr in
                        errBuf.withUnsafeMutableBufferPointer { ePtr in
                            lpam_inspect_input_control(
                                model.pointer, nodeId,
                                kPtr.baseAddress, kPtr.count,
                                &commPtr, &commLen,
                                &mirPtr, &mirLen,
                                &isMultiline, &isPassword,
                                tPtr.baseAddress, tPtr.count,
                                ePtr.baseAddress, ePtr.count
                            )
                        }
                    }
                }

                if !inspected {
                    // If a mounted physical control has uncommitted text on an unkeyed/readOnly/disabled node, fail closed;
                    // if its physical text equals the node's current rawText (no draft), ignore it cleanly.
                    if let phys = liveControlTexts[nodeId],
                       let fnode = frame?.node(Int64(nodeId)),
                       phys == fnode.rawText {
                        continue
                    }
                    throw Refusal(reason: Self.cErrorString(errBuf, fallback: "HMR refused: active input draft requires a valid uniquely keyed text control"))
                }

                let committedBytes: [UInt8] = (commLen > 0 && commPtr != nil)
                    ? Array(UnsafeBufferPointer(start: commPtr!, count: commLen))
                    : []
                let mirrorBytes: [UInt8] = (mirLen > 0 && mirPtr != nil)
                    ? Array(UnsafeBufferPointer(start: mirPtr!, count: mirLen))
                    : []
                let effectiveBytes: [UInt8]
                if let phys = liveControlTexts[nodeId] {
                    effectiveBytes = Array(phys.utf8)
                } else {
                    effectiveBytes = mirrorBytes
                }
                guard !effectiveBytes.contains(0) else {
                    throw Refusal(reason: "HMR refused: input draft contains NUL byte")
                }
                if effectiveBytes == committedBytes {
                    continue
                }
                let key = String(decoding: keyBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                let inputType = String(decoding: typeBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                drafts.append(StagedInputDraft(
                    oldNodeId: nodeId,
                    key: key,
                    inputType: inputType,
                    isMultiline: isMultiline,
                    isPassword: isPassword,
                    bytes: effectiveBytes
                ))
            }
            return drafts
        } catch {
            Self.scrubDrafts(&drafts)
            throw error
        }
    }

    private func quiescent(reconcileEffects: Bool = false) throws {
        try available(); let clock = model.clock
        guard isStarted, !emittingCommands, !drainingCompletions,
              (reconcileEffects || (inFlight.isEmpty && deferredCompletions.isEmpty)),
              !clock.request_pending,
              clock.phase == UInt32(LP_PHASE_IDLE.rawValue), clock.readiness == UInt32(LP_READY_ACCEPT_EXTERNAL.rawValue),
              hostHandoffSupported(allowNativeViews: true, allowMigratedDrafts: true) else {
            throw Refusal(reason: "native replacement needs quiescent effects and a supported host-state handoff")
        }
    }

    private func hostHandoffSupported(allowNativeViews: Bool = false, allowMigratedDrafts: Bool = false) -> Bool {
        // Even a platform getter can run callbacks. Keep semantic entry/close
        // blocked while reading physical state, then resume queued responses.
        let wasBusy = busy; busy = true
        defer { busy = wasBusy; flushCompletions() }
        let physical = presenter.hasTransientInteraction || presenter.hasActiveInputComposition
        let nativeViewsOk = allowNativeViews || !lpam_has_native_views(model.pointer)
        let draftsOk = allowMigratedDrafts || !lpam_has_input_drafts(model.pointer)
        return !physical && !transientInteractionActive && compositions.isEmpty &&
            draftsOk && nativeViewsOk
    }

    @MainActor public final class PreparedReplacement {
        fileprivate weak var owner: NativeRuntimeSession?
        fileprivate let baseModel: NativeModelOwner, baseRevision: UInt64, baseToken: UInt32, baseCode: UInt64
        fileprivate let client: NativeRuntimeClient, model: NativeModelOwner, frame: NativeFrame
        fileprivate let presentation: any NativePreparedPresentation
        fileprivate let code: UInt64, events: UInt64, styles: Data, epoch: NativeEpoch
        fileprivate let reconcileEffects: Bool
        fileprivate let candidateCommands: [ReleasedCommand]
        fileprivate let stagedDrafts: StagedDraftBox
        fileprivate var consumed = false
        fileprivate init(owner: NativeRuntimeSession, baseRevision: UInt64, baseToken: UInt32,
                         client: NativeRuntimeClient, model: NativeModelOwner, frame: NativeFrame,
                         presentation: any NativePreparedPresentation, code: UInt64, events: UInt64, styles: Data,
                         reconcileEffects: Bool, candidateCommands: [ReleasedCommand],
                         stagedDrafts: [StagedInputDraft]) {
            self.owner = owner; baseModel = owner.model; self.baseRevision = baseRevision; self.baseToken = baseToken; baseCode = owner.codeIdentity
            self.client = client; self.model = model; self.frame = frame; self.presentation = presentation
            self.code = code; self.events = events; self.styles = styles; epoch = frame.epoch
            self.reconcileEffects = reconcileEffects; self.candidateCommands = candidateCommands
            self.stagedDrafts = StagedDraftBox(stagedDrafts)
        }
        deinit {
            stagedDrafts.scrub()
            if !consumed { let view = presentation, client = client, model = model, parent = owner
                Task { @MainActor in
                    if let parent { parent.discardCandidate(view, client, model) }
                    else { view.discard(); try? client.close(); model.close() }
                }
            }
        }
        public func cancel() {
            stagedDrafts.scrub()
            if consumed { return }; consumed = true
            if let owner { owner.discardCandidate(presentation, client, model) }
            else { presentation.discard(); try? client.close(); model.close() }
        }
    }

    private func discardCandidate(_ view: any NativePreparedPresentation, _ client: NativeRuntimeClient, _ state: NativeModelOwner) {
        let wasBusy = busy; busy = true
        view.discard(); try? client.close(); state.close(); busy = wasBusy; flushCompletions()
    }

    /// Caller supplies an already authenticated, immutable native generation.
    /// Loading/signing and compiler receipt admission are separate prerequisites.
    /// When `reconcileEffects` is true, in-flight effects from the superseded
    /// generation are cancelled at `commit(_:)` and candidate initialization
    /// commands are rebound on the adopted generation after cutover.
    public func prepareReplacement(moduleURL: URL, stylesheet: Data, reconcileEffects: Bool = false) throws -> PreparedReplacement {
        try quiescent(reconcileEffects: reconcileEffects); guard epoch.reload < UInt32.max else { throw Refusal(reason: "native reload epoch exhausted") }
        var stagedDrafts = try collectAndValidateDrafts()
        busy = true; defer { busy = false; flushCompletions() }
        let checkpoint: Data
        do {
            checkpoint = try runtime.checkpoint()
        } catch {
            Self.scrubDrafts(&stagedDrafts)
            throw error
        }
        let revision = model.clock.revision, token = runtime.token
        let client: NativeRuntimeClient
        do {
            client = try NativeRuntimeClient(moduleURL: moduleURL, inputCapacity: limits.inputBytes,
                                             publicCapacity: min(262_144, limits.publicBytes), heldCapacity: min(262_144, limits.heldBytes))
        } catch {
            Self.scrubDrafts(&stagedDrafts)
            throw error
        }
        var candidate: NativeModelOwner?
        do {
            try client.initialize(); try client.restore(checkpoint, reload: epoch.reload + 1)
            var error = LpNativeError()
            let pointer = stylesheet.withUnsafeBytes { raw in
                lpam_candidate(model.pointer, epoch.reload + 1, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, &error)
            }
            guard let pointer else { throw NativeRuntimeClient.Failure(NativeModelOwner.diagnostic(error)) }
            let state = NativeModelOwner(owned: pointer); candidate = state
            var (_, candidateCommands) = try advance(client, state, candidate: true, allowCandidateCommands: reconcileEffects) {
                lpam_prepare_initialize(state.pointer)
            }

            // Stage uncommitted half-typed drafts onto the isolated candidate runtime & mirror.
            var usedTargetIds = Set<UInt32>()
            for draft in stagedDrafts {
                var targetId: UInt32 = 0
                var errBuf = [CChar](repeating: 0, count: 256)
                let targetOk = draft.key.withCString { kStr in
                    draft.inputType.withCString { tStr in
                        errBuf.withUnsafeMutableBufferPointer { ePtr in
                            lpam_prepare_draft_target(state.pointer, kStr, draft.isMultiline, tStr, &targetId, ePtr.baseAddress, ePtr.count)
                        }
                    }
                }
                guard targetOk else {
                    throw Refusal(reason: Self.cErrorString(errBuf, fallback: "HMR input draft handoff refused"))
                }
                guard usedTargetIds.insert(targetId).inserted else {
                    throw Refusal(reason: "HMR input draft handoff refused: duplicate candidate target")
                }
                let (_, draftCommands) = try advance(client, state, candidate: true, allowCandidateCommands: reconcileEffects) {
                    draft.bytes.withUnsafeBufferPointer { buf in
                        lpam_prepare_input(state.pointer, targetId, buf.baseAddress, buf.count)
                    }
                }
                candidateCommands += draftCommands

                errBuf = [CChar](repeating: 0, count: 256)
                let verified = draft.key.withCString { kStr in
                    draft.inputType.withCString { tStr in
                        draft.bytes.withUnsafeBufferPointer { bPtr in
                            errBuf.withUnsafeMutableBufferPointer { ePtr in
                                lpam_verify_draft_applied(
                                    state.pointer, kStr,
                                    bPtr.baseAddress, bPtr.count,
                                    draft.isMultiline, tStr,
                                    ePtr.baseAddress, ePtr.count
                                )
                            }
                        }
                    }
                }
                guard verified else {
                    throw Refusal(reason: Self.cErrorString(errBuf, fallback: "HMR input draft handoff refused: candidate altered draft"))
                }
            }

            // Validate <native-view> compatibility and map native mounts, focus/hover, and scrolls.
            var nvErr = [CChar](repeating: 0, count: 256)
            let nvStaged = nvErr.withUnsafeMutableBufferPointer { ePtr in
                lpam_stage_replacement_state(model.pointer, state.pointer, ePtr.baseAddress, ePtr.count)
            }
            guard nvStaged else {
                throw Refusal(reason: Self.cErrorString(nvErr, fallback: "HMR native-view handoff refused"))
            }

            var frameErr = LpNativeError()
            guard lpam_build_frame(state.pointer, sample(), motion.cValue, &frameErr) == LP_NATIVE_READY else {
                throw NativeRuntimeClient.Failure("native frame refused: \(NativeModelOwner.diagnostic(frameErr))")
            }
            let next = try state.frame()

            let code = try Self.identity(), events = try Self.identity()
            let staged = try presenter.prepare(frame: next, events: sink(events))
            guard model.clock.revision == revision, runtime.token == token, !isClosed else {
                staged.discard(); throw Refusal(reason: "native checkpoint cut changed during staging")
            }
            return PreparedReplacement(owner: self, baseRevision: revision, baseToken: token, client: client, model: state,
                                       frame: next, presentation: staged, code: code, events: events, styles: stylesheet,
                                       reconcileEffects: reconcileEffects, candidateCommands: candidateCommands,
                                       stagedDrafts: stagedDrafts)
        } catch {
            Self.scrubDrafts(&stagedDrafts)
            try? client.close(); candidate?.close(); throw error
        }
    }

    public func commit(_ prepared: PreparedReplacement) throws {
        try quiescent(reconcileEffects: prepared.reconcileEffects)
        guard !prepared.consumed, prepared.owner === self, prepared.baseModel === model, prepared.baseRevision == model.clock.revision,
              prepared.baseToken == runtime.token, prepared.baseCode == codeIdentity else { throw Refusal(reason: "stale native replacement candidate") }
        var liveDrafts = try collectAndValidateDrafts()
        defer {
            Self.scrubDrafts(&liveDrafts)
            prepared.stagedDrafts.scrub()
        }
        guard liveDrafts == prepared.stagedDrafts.drafts else {
            throw Refusal(reason: "stale native replacement candidate: live input draft changed during staging")
        }
        let oldFrame = frame
        let interactiveState = (presenter as? any NativeInteractiveStateHost)?.captureInteractiveState(frame: oldFrame)
        busy = true; prepared.consumed = true
        let oldClient = runtime, oldModel = model, oldPresentation = presentation
        let oldPorts = Array(ports.values)
        runtime = prepared.client; model = prepared.model; frame = prepared.frame; epoch = prepared.epoch
        codeIdentity = prepared.code; eventIdentity = prepared.events; styles = prepared.styles; presentation = prepared.presentation
        lastReleasedCommand = nil; inFlight.removeAll(); ports.removeAll(); finishing.removeAll()
        deferredCompletions.removeAll(); completionBytes = 0
        // Cancel superseded timers/HTTP/WebSocket commands before retiring the old Mach-O dylib.
        for port in oldPorts { commandHost?.cancel(port) }
        // Rebind live <native-view> and interactive control instances by unique HMR key before publishing.
        (presenter as? any NativeInteractiveStateHost)?.rebindControlsForReplacement(from: oldFrame, to: prepared.frame)
        prepared.presentation.commit(); oldPresentation?.discard(); try? oldClient.close(); oldModel.close()
        if let interactiveState {
            for node in prepared.frame.allNodes {
                if let key = node.stableHmrKey, let offset = interactiveState.scrollOffsetsByKey[key] {
                    _ = lpam_set_scroll(model.pointer, node.id, offset.x, offset.y)
                } else if let ukey = node.uniqueHmrKey, let offset = interactiveState.scrollOffsetsByKey[ukey] {
                    _ = lpam_set_scroll(model.pointer, node.id, offset.x, offset.y)
                } else if let offset = interactiveState.scrollOffsetsById[node.id] {
                    _ = lpam_set_scroll(model.pointer, node.id, offset.x, offset.y)
                }
            }
            (presenter as? any NativeInteractiveStateHost)?.restoreInteractiveState(interactiveState, frame: prepared.frame)
        }
        busy = false; lastDiagnostic = nil
        if prepared.reconcileEffects && !prepared.candidateCommands.isEmpty {
            emit(prepared.candidateCommands)
        }
        flushCompletions()
    }

    public func replace(moduleURL: URL, stylesheet: Data, reconcileEffects: Bool = false) throws {
        let candidate = try prepareReplacement(moduleURL: moduleURL, stylesheet: stylesheet, reconcileEffects: reconcileEffects)
        do { try commit(candidate) } catch { candidate.cancel(); throw error }
    }

    @MainActor public final class PreparedStyle {
        fileprivate weak var owner: NativeRuntimeSession?
        fileprivate let baseModel: NativeModelOwner, revision: UInt64, token: UInt32, code: UInt64
        fileprivate let frame: NativeFrame, presentation: any NativePreparedPresentation, events: UInt64
        fileprivate let styles: Data?
        private var address: UInt
        fileprivate var consumed = false
        fileprivate var pointer: OpaquePointer { OpaquePointer(bitPattern: address)! }
        fileprivate init(owner: NativeRuntimeSession, pointer: OpaquePointer, frame: NativeFrame,
                         presentation: any NativePreparedPresentation, events: UInt64, styles: Data?) {
            self.owner = owner; baseModel = owner.model; revision = owner.model.clock.revision
            token = owner.runtime.token; code = owner.codeIdentity; self.frame = frame; self.presentation = presentation
            self.events = events; self.styles = styles; address = UInt(bitPattern: pointer)
        }
        deinit {
            let value = address, view = presentation, parent = owner, retireView = !consumed
            if value != 0 {
                Task { @MainActor in
                    if retireView { if let parent { parent.discardStylePresentation(view) } else { view.discard() } }
                    lpam_free_styles(OpaquePointer(bitPattern: value))
                }
            }
        }
        public func cancel() {
            if consumed { return }; consumed = true
            if let owner { owner.discardStylePresentation(presentation) } else { presentation.discard() }
            let value = address; address = 0; lpam_free_styles(OpaquePointer(bitPattern: value))
        }
        fileprivate func retireContainer() { let value = address; address = 0; lpam_free_styles(OpaquePointer(bitPattern: value)) }
    }

    private func discardStylePresentation(_ view: any NativePreparedPresentation) {
        let wasBusy = busy; busy = true; view.discard(); busy = wasBusy; flushCompletions()
    }
    private func prepareStyle(stylesheet: Data?, viewport: NativeViewport?) throws -> PreparedStyle {
        try available(); guard isStarted, hostHandoffSupported(allowNativeViews: true, allowMigratedDrafts: true) else {
            throw Refusal(reason: "native style preparation needs a supported live presentation")
        }
        busy = true; defer { busy = false; flushCompletions() }
        let revision = model.clock.revision, token = runtime.token
        var error = LpNativeError()
        let candidate: OpaquePointer?
        if let stylesheet {
            candidate = stylesheet.withUnsafeBytes { raw in
                lpam_prepare_styles(model.pointer, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, sample(), motion.cValue, &error)
            }
        } else if let viewport {
            candidate = lpam_prepare_viewport(model.pointer, viewport.cValue, sample(), motion.cValue, &error)
        } else { throw Refusal(reason: "missing native style/viewport candidate") }
        guard let candidate else { throw NativeRuntimeClient.Failure(NativeModelOwner.diagnostic(error)) }
        do {
            guard let owned = lpam_acquire_style_frame(candidate) else { throw NativeRuntimeClient.Failure("no complete native style frame") }
            let next = try NativeFrame(owned: owned), events = try Self.identity()
            let staged = try presenter.prepare(frame: next, events: sink(events))
            guard model.clock.revision == revision, runtime.token == token, !isClosed else {
                staged.discard(); throw Refusal(reason: "native style cut changed during staging")
            }
            return PreparedStyle(owner: self, pointer: candidate, frame: next, presentation: staged, events: events, styles: stylesheet)
        } catch { lpam_free_styles(candidate); throw error }
    }

    public func prepareStylesheet(_ bytes: Data) throws -> PreparedStyle { try prepareStyle(stylesheet: bytes, viewport: nil) }
    public func prepareViewport(_ viewport: NativeViewport) throws -> PreparedStyle { try prepareStyle(stylesheet: nil, viewport: viewport) }
    public func commit(_ prepared: PreparedStyle) throws {
        try available()
        guard !prepared.consumed, prepared.owner === self, prepared.baseModel === model,
              prepared.revision == model.clock.revision, prepared.token == runtime.token, prepared.code == codeIdentity,
              hostHandoffSupported(allowNativeViews: true, allowMigratedDrafts: true) else {
            throw Refusal(reason: "stale native style candidate")
        }
        busy = true; defer { busy = false; flushCompletions() }
        guard lpam_commit_styles(model.pointer, prepared.pointer) else { throw Refusal(reason: "native style admission refused") }
        prepared.consumed = true
        let old = presentation; frame = prepared.frame; presentation = prepared.presentation; eventIdentity = prepared.events
        if let stylesheet = prepared.styles { styles = stylesheet }
        prepared.presentation.commit(); old?.discard(); prepared.retireContainer(); lastDiagnostic = nil
    }
    public func replaceStylesheet(_ bytes: Data) throws {
        let candidate = try prepareStylesheet(bytes)
        do { try commit(candidate) } catch { candidate.cancel(); throw error }
    }
    public func updateViewport(_ viewport: NativeViewport) throws {
        let candidate = try prepareViewport(viewport)
        do { try commit(candidate) } catch { candidate.cancel(); throw error }
    }
    /// Update local CSS pseudo-class interaction state (`:hover`, `:active`, `:focus`, drag/drop)
    /// in the canonical C11 model. Call `relayoutInteraction()` to publish a new frame.
    @discardableResult
    public func setInteraction(hover: Int64 = -1, active: Int64 = -1, focus: Int64 = -1,
                               dragging: Int64 = -1, dropOver: Int64 = -1) -> Bool {
        guard isStarted, !isClosed, !failed, !busy else { return false }
        return lpam_set_interaction(model.pointer, hover, active, focus, dragging, dropOver)
    }
    /// Update a scroll container offset in CSS pixels in the canonical C11 model.
    @discardableResult
    public func setScroll(nodeId: Int64, x: Float, y: Float) -> Bool {
        guard isStarted, !isClosed, !failed, !busy, x.isFinite, y.isFinite else { return false }
        return lpam_set_scroll(model.pointer, nodeId, x, y)
    }
    @discardableResult
    public func clearScrolls() -> Bool {
        guard isStarted, !isClosed, !failed, !busy else { return false }
        return lpam_clear_scrolls(model.pointer)
    }
    /// Inform the canonical C11 frame builder which `<native-view>` node IDs have
    /// live platform views mounted so their fallback children are suppressed cleanly.
    @discardableResult
    public func setNativeMounts(_ ids: [UInt32]) -> Bool {
        guard isStarted, !isClosed, !failed, !busy else { return false }
        if ids.isEmpty { return lpam_set_native_mounts(model.pointer, nil, 0) }
        return ids.withUnsafeBufferPointer { buf in
            lpam_set_native_mounts(model.pointer, buf.baseAddress, buf.count)
        }
    }
    /// Re-layout and re-present the active epoch after local interaction, scroll,
    /// animation, or native-mount updates without invoking Lean or HMR cutover.
    public func relayoutInteraction() throws {
        try available()
        guard isStarted else { throw Refusal(reason: "native session not started") }
        busy = true; defer { busy = false; flushCompletions() }
        var error = LpNativeError()
        guard let candidate = lpam_prepare_relayout(model.pointer, sample(), motion.cValue, &error) else {
            throw NativeRuntimeClient.Failure(NativeModelOwner.diagnostic(error))
        }
        do {
            guard let owned = lpam_acquire_style_frame(candidate) else {
                throw NativeRuntimeClient.Failure("no complete native relayout frame")
            }
            let next = try NativeFrame(owned: owned)
            let events = try Self.identity()
            let staged = try presenter.prepare(frame: next, events: sink(events))
            guard lpam_commit_styles(model.pointer, candidate) else {
                staged.discard()
                throw Refusal(reason: "native relayout commit refused")
            }
            let old = presentation
            frame = next; presentation = staged; eventIdentity = events
            staged.commit(); old?.discard(); lpam_free_styles(candidate); lastDiagnostic = nil
        } catch {
            lpam_free_styles(candidate)
            throw error
        }
    }
}
