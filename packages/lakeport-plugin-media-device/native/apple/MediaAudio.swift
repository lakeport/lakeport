import Foundation
import CoreFoundation
import AVFoundation
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#else
import AppKit
import CoreAudio
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Local AAC notes. OS codecs, sessions, permission and storage are trusted glue.
/// The subscription owns native resources; late callbacks cannot revive it.
final class LocalVoiceAudio {
    typealias Completion = (Result<String, LakeportPluginError>) -> Void
    static let shared = LocalVoiceAudio()
    static let maxBytes = 32768, maxMs = 8000
    static func microphoneUsageConfigured() -> Bool {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") as? String else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    static func outputAvailable() -> Bool {
        #if canImport(UIKit)
        return true // iOS route/session activation still must succeed at play time.
        #else
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr && device != kAudioObjectUnknown
        #endif
    }
    private var owners: [String: Owner] = [:] // Main executor only.
    private let storage: () throws -> AttachmentStore
    private let foreground: (() -> Bool)?
    init(storage: @escaping () throws -> AttachmentStore = { try AttachmentBridge.shared.audioStore() }, foreground: (() -> Bool)? = nil) {
        self.storage = storage; self.foreground = foreground
    }
    static func error(_ message: String, _ code: LakeportPluginErrorCode = .invalidArgs) -> LakeportPluginError { .init(code: code, message: message) }
    static func failure(_ error: Error) -> LakeportPluginError {
        if let e = error as? LakeportPluginError { return e }
        if case AttachmentStore.Failure.revoked = error { return self.error("Audio owner revoked", .cancelled) }
        return self.error("Native audio codec or private file unavailable", .unavailable)
    }
    static func integer(_ p: [String: Any], _ key: String, _ fallback: Int, _ range: ClosedRange<Int>) throws -> Int {
        guard let raw = p[key] else { return fallback }
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue.isFinite, n.doubleValue == Double(n.intValue), range.contains(n.intValue) else { throw error("Invalid \(key)") }
        return n.intValue
    }
    func subscribe(payload: String, emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        do {
            _ = try MediaDevicePlugin.args(payload)
            let store = try storage(), token = store.createOwner(), scope = LakeportOwnerScope()
            DispatchQueue.main.async {
                guard !scope.isClosed else { return }
                let owner = Owner(store: store, token: token, scope: scope, emit: emit, foreground: self.foreground)
                self.owners[token] = owner; emit(MediaDevicePlugin.json(["owner": token]))
            }
            return {
                scope.close(); store.revoke(token)
                DispatchQueue.main.async { self.owners.removeValue(forKey: token)?.close() }
            }
        } catch { fail(Self.failure(error)); return nil }
    }
    func invoke(method: String, payload: String, completion: @escaping Completion) {
        Task { @MainActor in
            do {
                let p = try MediaDevicePlugin.args(payload)
                if method == "audio.capabilities.v1" {
                    let available = (try? self.storage()) != nil
                    let mic = AVCaptureDevice.default(for: .audio) != nil && Self.microphoneUsageConfigured()
                    completion(.success(MediaDevicePlugin.json(["version": 1, "record": mic && available, "playback": available && Self.outputAvailable(),
                        "persistence": available, "chooseFile": available, "maxBytes": Self.maxBytes, "maxDurationMs": Self.maxMs,
                        "mime": "audio/mp4", "foregroundOnly": true]))); return
                }
                guard let token = p["owner"] as? String, let o = self.owners[token], !o.scope.isClosed else { throw Self.error("Audio owner revoked", .cancelled) }
                let call = Call(scope: o.scope, completion: completion)
                do {
                    guard !o.validating else { throw Self.error("Audio file validation already pending", .unavailable) }
                    let validates = ["audio.play.v1", "audio.note.save.v1", "audio.note.restore.v1"].contains(method)
                    if validates { o.validating = true }
                    defer { if validates { o.validating = false } }
                    func handle() throws -> String { guard let h = p["handle"] as? String else { throw Self.error("Audio handle required") }; return h }
                    switch method {
                    case "audio.record.start.v1": try o.start(call); return
                    case "audio.record.pause.v1": try o.pauseRecording()
                    case "audio.record.resume.v1": try o.resumeRecording()
                    case "audio.record.stop.v1": try o.finishRecording()
                    case "audio.record.cancel.v1": o.abortRecording(); o.send("recordingCancelled")
                    case "audio.play.v1": try await o.play(handle(), volume: Self.integer(p, "volumePermille", 1000, 0...1000), rate: Self.integer(p, "ratePermille", 1000, 500...2000))
                    case "audio.play.pause.v1": try o.pausePlayback()
                    case "audio.play.resume.v1": try o.resumePlayback()
                    case "audio.play.stop.v1": o.clearPlayer(); o.send("stopped")
                    case "audio.play.seek.v1": try o.seek(Self.integer(p, "positionMs", 0, 0...Self.maxMs))
                    case "audio.note.save.v1": call.finish(.success(MediaDevicePlugin.json(try await o.save(handle())))); return
                    case "audio.note.restore.v1": call.finish(.success(MediaDevicePlugin.json(try await o.restore()))); return
                    case "audio.note.choose.v1": try o.choose(call); return
                    default: throw Self.error("Unknown local voice-note method", .notImplemented)
                    }
                    call.finish(.success("{}"))
                } catch { call.finish(.failure(Self.failure(error))) }
            } catch { completion(.failure(Self.failure(error))) }
        }
    }
    private final class Call {
        private var registration: LakeportOwnerScope.Registration!
        private let completion: Completion
        init(scope: LakeportOwnerScope, completion: @escaping Completion) {
            self.completion = completion
            registration = scope.register { DispatchQueue.main.async { completion(.failure(LocalVoiceAudio.error("Audio owner revoked", .cancelled))) } }
        }
        func finish(_ result: Result<String, LakeportPluginError>) { if registration.finish() { completion(result) } }
    }
    private final class Owner: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
        let store: AttachmentStore, token: String, scope: LakeportOwnerScope
        let emit: (String) -> Void, foreground: (() -> Bool)?
        var recorder: AVAudioRecorder?, player: AVAudioPlayer?, recordingURL: URL?, starting: Call?
        var permissionPending = false, recordPaused = false, validating = false, handle = ""
        var observers: [NSObjectProtocol] = [], timer: Timer?, idleTimer: Timer?
        #if canImport(UIKit)
        var picker: UIDocumentPickerViewController?, pickerDelegate: AudioPickerDelegate?
        var priorSession: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
        #else
        var panel: NSOpenPanel?
        #endif
        init(store: AttachmentStore, token: String, scope: LakeportOwnerScope, emit: @escaping (String) -> Void, foreground: (() -> Bool)?) {
            self.store = store; self.token = token; self.scope = scope; self.emit = emit; self.foreground = foreground; super.init()
            #if canImport(UIKit)
            observe(UIApplication.willResignActiveNotification) { self.interrupt() }
            observe(UIApplication.didEnterBackgroundNotification) { self.abortRecording("Recording request interrupted by background") }
            observe(UIApplication.didBecomeActiveNotification) { self.beginIfGranted() }
            observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                    type == AVAudioSession.InterruptionType.began.rawValue else { return }
                self?.interrupt()
            })
            observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                // Our own category activation/restoration also emits route changes.
                // Only route removal is an interruption of an active note here.
                guard let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                    reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                self?.interrupt()
            })
            #else
            observe(NSApplication.didResignActiveNotification) { self.interrupt() }
            observe(NSApplication.didBecomeActiveNotification) { self.beginIfGranted() }
            #endif
        }
        func observe(_ name: Notification.Name, _ body: @escaping () -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self = self, !self.scope.isClosed else { return }; body()
            })
        }
        func send(_ type: String, _ fields: [String: Any] = [:]) {
            guard !scope.isClosed else { return }; var out = fields; out["type"] = type; emit(MediaDevicePlugin.json(out))
        }
        func isForeground() -> Bool {
            if let foreground = foreground { return foreground() }
            #if canImport(UIKit)
            return LakeportApplicationContext.shared.foregroundPresenter(for: scope) != nil
            #else
            return NSApplication.shared.isActive
            #endif
        }
        func requireForeground() throws {
            guard !scope.isClosed else { throw LocalVoiceAudio.error("Audio owner revoked", .cancelled) }
            if !isForeground() { throw LocalVoiceAudio.error("Audio operation requires an active mounted host", .unavailable) }
        }
        func session(record: Bool) throws {
            #if canImport(UIKit)
            let s = AVAudioSession.sharedInstance()
            if priorSession == nil { priorSession = (s.category, s.mode, s.categoryOptions) }
            try s.setCategory(record ? .playAndRecord : .playback, mode: .default, options: record ? [.defaultToSpeaker] : [])
            try s.setActive(true)
            #endif
        }
        func releaseSession() {
            #if canImport(UIKit)
            guard let prior = priorSession else { return }; priorSession = nil
            let s = AVAudioSession.sharedInstance()
            try? s.setActive(false, options: .notifyOthersOnDeactivation)
            try? s.setCategory(prior.0, mode: prior.1, options: prior.2)
            #endif
        }
        func start(_ call: Call) throws {
            try requireForeground(); guard recorder == nil, starting == nil else { throw LocalVoiceAudio.error("Recording already active") }
            guard LocalVoiceAudio.microphoneUsageConfigured() else { throw LocalVoiceAudio.error("Missing microphone usage description", .unavailable) }
            guard AVCaptureDevice.default(for: .audio) != nil else { throw LocalVoiceAudio.error("Microphone unavailable", .unavailable) }
            clearPlayer(); starting = call
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: beginIfGranted()
            case .notDetermined:
                permissionPending = true
                AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in DispatchQueue.main.async {
                    guard let self = self, !self.scope.isClosed else { return }; self.permissionPending = false
                    if granted { self.beginIfGranted() } else { self.abortRecording("Microphone permission denied", code: .permissionDenied) }
                } }
            default: abortRecording("Microphone permission denied", code: .permissionDenied)
            }
        }
        func beginIfGranted() {
            guard !scope.isClosed, !permissionPending, recorder == nil, let call = starting, isForeground() else { return }
            do {
                try session(record: true)
                let url = store.root.appendingPathComponent("record-" + UUID().uuidString + ".m4a"); recordingURL = url
                let r = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 24000])
                r.delegate = self; recorder = r; guard r.record(forDuration: 7.5) else { throw LocalVoiceAudio.error("Native AAC recorder refused start", .unavailable) }
                starting = nil; recordPaused = false; send("recording"); call.finish(.success("{}"))
            } catch { abortRecording("Native audio recorder unavailable"); call.finish(.failure(LocalVoiceAudio.failure(error))) }
        }
        func pauseRecording() throws {
            guard let r = recorder, !recordPaused, r.isRecording else { throw LocalVoiceAudio.error("Recording is not active") }
            r.pause(); recordPaused = true; idleTimer?.invalidate()
            idleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.abortRecording("Paused recording expired") }
            send("recordingPaused")
        }
        func resumeRecording() throws {
            try requireForeground(); guard let r = recorder, recordPaused else { throw LocalVoiceAudio.error("Recording is not paused") }
            idleTimer?.invalidate(); idleTimer = nil
            guard r.record(forDuration: max(0.01, 7.5-r.currentTime)) else { throw LocalVoiceAudio.error("Recorder resume unavailable", .unavailable) }
            recordPaused = false; send("recording")
        }
        func finishRecording() throws {
            guard let r = recorder else { throw LocalVoiceAudio.error("Recording is not active") }; r.stop()
        }
        func abortRecording(_ message: String? = nil, code: LakeportPluginErrorCode = .cancelled) {
            let r = recorder; recorder = nil; r?.delegate = nil; r?.stop(); idleTimer?.invalidate(); idleTimer = nil
            if let url = recordingURL { try? FileManager.default.removeItem(at: url) }; recordingURL = nil; recordPaused = false
            let call = starting; starting = nil; permissionPending = false; releaseSession()
            if let message = message {
                call?.finish(.failure(LocalVoiceAudio.error(message, code)))
                if r != nil { send("error", ["code": code.rawValue, "message": message]) }
            } else { call?.finish(.failure(LocalVoiceAudio.error("Recording cancelled", .cancelled))) }
        }
        func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully flag: Bool) {
            guard !scope.isClosed, recorder === r else { return }
            recorder = nil; r.delegate = nil; idleTimer?.invalidate(); idleTimer = nil; recordPaused = false
            let url = recordingURL; recordingURL = nil; releaseSession(); validating = true
            Task { @MainActor in
                defer { if let url = url { try? FileManager.default.removeItem(at: url) }; self.validating = false }
                do {
                    guard flag, let url = url else { throw LocalVoiceAudio.error("Native recording did not complete", .unavailable) }
                    let value = try await self.importFile(url, name: "voice-note.m4a"); self.send("recorded", value)
                } catch { let e = LocalVoiceAudio.failure(error); self.send("error", ["code": e.code.rawValue, "message": e.message]) }
            }
        }
        func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) { abortRecording("Native AAC encoder failed", code: .runtimeError) }
        func inspect(_ h: String) async throws -> [String: Any] {
            let url = try store.mediaURL(owner: token, handle: h)
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= LocalVoiceAudio.maxBytes else { throw LocalVoiceAudio.error("Voice note exceeds32768bytes or is empty") }
            let file = try AVAudioFile(forReading: url), format = file.fileFormat
            guard format.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC else { throw LocalVoiceAudio.error("Only AAC/M4A voice notes are supported") }
            // Require an actual MP4-family container, not a renamed elementary AAC stream.
            let f = try FileHandle(forReadingFrom: url); defer { try? f.close() }; let head = try f.read(upToCount: 12) ?? Data()
            guard head.count == 12, String(data: head[4..<8], encoding: .ascii) == "ftyp" else { throw LocalVoiceAudio.error("M4A container required") }
            // AVURLAsset cannot identify some extensionless opaque files even
            // though AVAudioFile decodes them. A private hardlink supplies only
            // the container suffix; no path or alias escapes the owner bridge.
            let alias = store.root.appendingPathComponent("inspect-" + UUID().uuidString + ".m4a")
            try FileManager.default.linkItem(at: url, to: alias)
            defer { try? FileManager.default.removeItem(at: alias) }
            let asset = AVURLAsset(url: alias, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
            let video = try await asset.loadTracks(withMediaType: .video), audio = try await asset.loadTracks(withMediaType: .audio)
            guard !scope.isClosed else { throw LocalVoiceAudio.error("Audio owner revoked", .cancelled) }
            guard video.isEmpty, audio.count == 1 else { throw LocalVoiceAudio.error("One audio-only AAC track required") }
            let ms = Int((Double(file.length) / format.sampleRate * 1000).rounded())
            guard ms > 0, ms <= LocalVoiceAudio.maxMs else { throw LocalVoiceAudio.error("Voice note exceeds8000ms or contains no audio duration") }
            let e = try store.entry(owner: token, handle: h)
            return ["handle": h, "name": e.name, "mime": "audio/mp4", "byteLength": size, "durationMs": ms]
        }
        func replace(_ h: String) { if !handle.isEmpty, handle != h { try? store.release(owner: token, handle: handle) }; handle = h }
        func stageFile(_ url: URL, name: String) throws -> String {
            let f = try FileHandle(forReadingFrom: url); defer { try? f.close() }
            var bytes = Data()
            while bytes.count <= LocalVoiceAudio.maxBytes {
                let block = try f.read(upToCount: min(4096, LocalVoiceAudio.maxBytes+1-bytes.count)) ?? Data()
                if block.isEmpty { break }; bytes.append(block)
            }
            guard !bytes.isEmpty, bytes.count <= LocalVoiceAudio.maxBytes else { throw LocalVoiceAudio.error("Voice note exceeds32768bytes or is empty") }
            let descriptor = try store.add(owner: token, data: bytes, mime: "audio/mp4", name: name)
            return descriptor["handle"] as! String
        }
        func importFile(_ url: URL, name: String) async throws -> [String: Any] {
            let h = try stageFile(url, name: name)
            do { let out = try await inspect(h); replace(h); return out }
            catch { try? store.release(owner: token, handle: h); throw error }
        }
        func play(_ h: String, volume: Int, rate: Int) async throws {
            try requireForeground(); guard recorder == nil, starting == nil else { throw LocalVoiceAudio.error("Finish recording before playback") }
            _ = try await inspect(h); try requireForeground(); clearPlayer()
            guard LocalVoiceAudio.outputAvailable() else { throw LocalVoiceAudio.error("No native audio output device available", .unavailable) }
            do {
                try session(record: false)
                let p = try AVAudioPlayer(contentsOf: store.mediaURL(owner: token, handle: h), fileTypeHint: AVFileType.m4a.rawValue); player = p
                p.delegate = self; p.enableRate = true; p.rate = Float(rate)/1000; p.volume = Float(volume)/1000
                guard p.prepareToPlay() else { throw LocalVoiceAudio.error("Native audio output could not prepare playback", .unavailable) }
                guard p.play() else { throw LocalVoiceAudio.error("Native audio output refused playback", .unavailable) }; send("playing"); progress()
            } catch { clearPlayer(); throw error }
        }
        func progress() {
            timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                guard let self = self, !self.scope.isClosed, let p = self.player, p.isPlaying else { return }
                self.send("progress", ["positionMs": min(LocalVoiceAudio.maxMs, Int(p.currentTime*1000)), "durationMs": Int((p.duration*1000).rounded())])
            }
        }
        func pausePlayback() throws {
            guard let p = player else { throw LocalVoiceAudio.error("No prepared voice note") }; p.pause(); timer?.invalidate(); timer = nil; releaseSession(); send("playbackPaused")
        }
        func resumePlayback() throws {
            try requireForeground(); guard let p = player else { throw LocalVoiceAudio.error("No prepared voice note") }; try session(record: false)
            guard p.play() else { releaseSession(); throw LocalVoiceAudio.error("Native audio playback refused", .unavailable) }; send("playing"); progress()
        }
        func seek(_ ms: Int) throws { guard let p = player, Double(ms) <= p.duration*1000 else { throw LocalVoiceAudio.error("Seek outside prepared note") }; p.currentTime = Double(ms)/1000 }
        func clearPlayer() { timer?.invalidate(); timer = nil; player?.delegate = nil; player?.stop(); player = nil; releaseSession() }
        func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
            guard self.player === player else { return }; clearPlayer()
            if flag { send("ended") } else { send("error", ["code": 4, "message": "Audio playback did not finish successfully"]) }
        }
        func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { clearPlayer(); send("error", ["code": 4, "message": "Audio decode failed"]) }
        func pointer() -> URL { store.root.appendingPathComponent("voice-note-v1.json") }
        func save(_ h: String) async throws -> [String: Any] {
            var info = try await inspect(h); let id = try store.persist(owner: token, handle: h)
            try JSONSerialization.data(withJSONObject: ["version": 1, "id": id]).write(to: pointer(), options: [.atomic, .completeFileProtectionUnlessOpen]); info["id"] = id; return info
        }
        func restore() async throws -> [String: Any] {
            guard recorder == nil, starting == nil else { throw LocalVoiceAudio.error("Finish recording before restore") }; clearPlayer()
            let url = pointer(); if !FileManager.default.fileExists(atPath: url.path) { return ["absent": true] }
            let v = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey])
            guard v.isSymbolicLink != true, (v.fileSize ?? 4097) <= 4096,
                let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
                try LocalVoiceAudio.integer(saved, "version", 0, 1...1) == 1, let id = saved["id"] as? String else { throw LocalVoiceAudio.error("Corrupt saved voice note") }
            let restored = try store.restore(owner: token, id: id), h = restored["handle"] as! String
            do { var out = try await inspect(h); replace(h); out["id"] = id; return out }
            catch { try? store.release(owner: token, handle: h); throw error }
        }
        func choose(_ call: Call) throws {
            try requireForeground(); guard recorder == nil, starting == nil else { throw LocalVoiceAudio.error("Finish recording before selecting audio") }; clearPlayer()
            #if canImport(UIKit)
            guard picker == nil, let presenter = LakeportApplicationContext.shared.foregroundPresenter(for: scope), presenter.presentedViewController == nil else { throw LocalVoiceAudio.error("Audio file presenter unavailable", .unavailable) }
            let p = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
            let d = AudioPickerDelegate { [weak self] urls in self?.selected(urls, call: call) }
            picker = p; pickerDelegate = d; p.delegate = d; p.allowsMultipleSelection = false; presenter.present(p, animated: true)
            #else
            guard panel == nil else { throw LocalVoiceAudio.error("Audio file picker already open", .unavailable) }
            let p = NSOpenPanel(); panel = p; p.allowedContentTypes = [.audio]; p.canChooseDirectories = false; p.allowsMultipleSelection = false
            p.begin { [weak self] result in guard let self = self else { return }; self.panel = nil; self.selected(result == .OK ? p.urls : [], call: call) }
            #endif
        }
        func selected(_ urls: [URL], call: Call) {
            #if canImport(UIKit)
            picker = nil; pickerDelegate = nil
            #endif
            guard !scope.isClosed else { return }
            guard urls.count == 1 else { call.finish(.failure(LocalVoiceAudio.error("Audio selection cancelled", .cancelled))); return }
            do {
                let url = urls[0], scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var outcome: Result<String, Error>?, coordinationError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in outcome = Result { try self.stageFile(target, name: "selected-audio.m4a") } }
                if let error = coordinationError { throw error }; guard let value = outcome else { throw LocalVoiceAudio.error("Audio file coordination failed", .unavailable) }
                let h = try value.get()
                guard !validating else { try? store.release(owner: token, handle: h); throw LocalVoiceAudio.error("Audio file validation already pending", .unavailable) }
                validating = true
                Task { @MainActor in
                    defer { self.validating = false }
                    do { let info = try await self.inspect(h); self.replace(h); call.finish(.success(MediaDevicePlugin.json(info))) }
                    catch { try? self.store.release(owner: self.token, handle: h); call.finish(.failure(LocalVoiceAudio.failure(error))) }
                }
            } catch { call.finish(.failure(LocalVoiceAudio.failure(error))) }
        }
        func interrupt() { if recorder != nil { abortRecording("Recording cancelled when app left foreground") }; if player != nil { try? pausePlayback() } }
        func close() {
            abortRecording(); clearPlayer(); observers.forEach { NotificationCenter.default.removeObserver($0) }; observers = []
            #if canImport(UIKit)
            picker?.delegate = nil; picker?.dismiss(animated: false); picker = nil; pickerDelegate = nil
            #else
            panel?.cancel(nil); panel = nil
            #endif
        }
    }
}
#if canImport(UIKit)
private final class AudioPickerDelegate: NSObject, UIDocumentPickerDelegate {
    let done: ([URL]) -> Void
    init(_ done: @escaping ([URL]) -> Void) { self.done = done }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
}
#endif
