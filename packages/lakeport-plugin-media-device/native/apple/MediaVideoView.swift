import Foundation
import CoreFoundation
import AVKit
import AVFoundation
#if canImport(UIKit)
import UIKit
typealias MediaVideoBase = UIView
#else
import AppKit
typealias MediaVideoBase = NSView
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

// A real AVPlayer-backed view. All state/resource access runs on the UI executor.
final class MediaVideoView: MediaVideoBase, MediaOwnedView {
    #if canImport(UIKit)
    private let controller = AVPlayerViewController()
    #else
    private let video = AVPlayerView()
    #endif
    private let player = AVPlayer()
    private var itemObservation: NSKeyValueObservation?
    private var stateObservation: NSKeyValueObservation?
    private var endToken: NSObjectProtocol?
    private var timeToken: Any?
    private var owner = "", id = "", source = "", seekId = ""
    private var closed = false, paused = true, repeats = false
    private var rate: Float = 1
    private var epoch = 0
    private var interval = 250
    private let bundleRoot: URL?
    init(propsJson: String, bundleRoot: URL? = Bundle.main.resourceURL) {
        self.bundleRoot = bundleRoot
        super.init(frame: .zero)
        #if canImport(UIKit)
        controller.player = player; controller.view.frame = bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(controller.view)
        #else
        video.player = player; video.frame = bounds; video.autoresizingMask = [.width, .height]; addSubview(video)
        #endif
        update(propsJson)
    }
    required init?(coder: NSCoder) { fatalError("Use media view factory") }
    #if canImport(UIKit)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !closed, controller.parent == nil else { return }
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let host = next as? UIViewController { host.addChild(controller); controller.didMove(toParent: host); break }
            responder = next
        }
    }
    #endif
    private func emit(_ type: String, _ fields: [String: Any] = [:]) {
        if !closed { MediaViewHub.shared.send(owner: owner, id: id, kind: type, fields: fields) }
    }
    private func fail(_ error: LakeportPluginError) {
        clearItem(); emit("error", ["code": error.code.rawValue, "message": error.message])
        #if canImport(UIKit)
        accessibilityLabel = error.message
        #else
        setAccessibilityLabel(error.message)
        #endif
    }
    private func boolean(_ p: [String: Any], _ key: String, _ fallback: Bool) throws -> Bool {
        guard let v = p[key] else { return fallback }
        guard let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { throw AttachmentStore.Failure.invalid }
        return n.boolValue
    }
    private func integer(_ p: [String: Any], _ key: String, _ fallback: Int, _ range: ClosedRange<Int>) throws -> Int {
        guard let v = p[key] else { return fallback }
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
              n.doubleValue.rounded() == n.doubleValue, range.contains(n.intValue) else { throw AttachmentStore.Failure.invalid }
        return n.intValue
    }
    private func resolve(_ p: [String: Any]) throws -> URL {
        if let handle = p["handle"] as? String, !handle.isEmpty { return try AttachmentBridge.shared.mediaURL(owner: owner, handle: handle) }
        guard let src = p["src"] as? String, src.utf8.count <= 8192 else { throw AttachmentStore.Failure.invalid }
        if src.hasPrefix("asset:/") {
            let path = String(src.dropFirst(7))
            guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains(".."),
                  let root = bundleRoot?.resolvingSymlinksInPath() else { throw AttachmentStore.Failure.invalid }
            let url = root.appendingPathComponent(path).resolvingSymlinksInPath()
            guard url.path.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: url.path) else { throw AttachmentStore.Failure.missing }
            return url
        }
        guard let url = URL(string: src), ["https", "http"].contains(url.scheme ?? ""),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { throw AttachmentStore.Failure.invalid }
        return url
    }
    func update(_ raw: String) {
        guard !closed else { return }
        do {
            let p = try MediaDevicePlugin.args(raw)
            guard let nextOwner = p["owner"] as? String, let nextId = p["id"] as? String,
                  !nextId.isEmpty, nextId.utf8.count <= 64 else { throw AttachmentStore.Failure.invalid }
            if !owner.isEmpty && (nextOwner != owner || nextId != id) { throw AttachmentStore.Failure.invalid }
            owner = nextOwner; id = nextId
            guard MediaViewHub.shared.attach(owner: owner, id: id, view: self) else {
                throw LakeportPluginError(code: .cancelled, message: "Media owner revoked or view ID already mounted")
            }
            let nextPaused = try boolean(p, "paused", true)
            let nextRepeats = try boolean(p, "repeat", false)
            let muted = try boolean(p, "muted", false)
            let controls = try boolean(p, "controls", false)
            let volume = try integer(p, "volumePermille", 1000, 0...1000)
            let rate = try integer(p, "ratePermille", 1000, 0...4000)
            let nextInterval = try integer(p, "progressMs", 250, 50...5000)
            let fit = (p["fit"] as? String) ?? "contain"
            guard ["contain", "cover", "fill"].contains(fit) else { throw AttachmentStore.Failure.invalid }
            let url = try resolve(p)
            paused = nextPaused; repeats = nextRepeats; self.rate = Float(rate) / 1000
            player.isMuted = muted; player.volume = Float(volume) / 1000
            #if canImport(UIKit)
            controller.showsPlaybackControls = controls
            controller.videoGravity = fit == "cover" ? .resizeAspectFill : fit == "fill" ? .resize : .resizeAspect
            #else
            video.controlsStyle = controls ? .inline : .none
            video.videoGravity = fit == "cover" ? .resizeAspectFill : fit == "fill" ? .resize : .resizeAspect
            #endif
            if source != url.absoluteString || player.currentItem == nil {
                clearItem(); source = url.absoluteString; interval = nextInterval
                let item = AVPlayerItem(url: url); player.replaceCurrentItem(with: item); epoch += 1
                let currentEpoch = epoch
                emit("loadStart")
                itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    DispatchQueue.main.async {
                        guard let self = self, !self.closed, self.epoch == currentEpoch else { return }
                        if item.status == .readyToPlay { self.emit("load", ["durationMs": Self.milliseconds(item.duration)]) }
                        else if item.status == .failed { self.fail(.init(code: .runtimeError, message: item.error?.localizedDescription ?? "Video decode failed")) }
                    }
                }
                stateObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                    DispatchQueue.main.async {
                        guard let self = self, !self.closed, self.epoch == currentEpoch else { return }
                        self.emit(player.timeControlStatus == .playing ? "playing" : player.timeControlStatus == .paused ? "paused" : "waiting")
                    }
                }
                endToken = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    guard let self = self, !self.closed, self.epoch == currentEpoch else { return }
                    self.emit("end")
                    if self.repeats { self.player.seek(to: .zero); if !self.paused { self.player.playImmediately(atRate: self.rate) } }
                }
                installProgress()
            } else if interval != nextInterval { interval = nextInterval; installProgress() }
            if let token = p["seekId"] as? String, token != seekId {
                let target = try integer(p, "seekMillis", 0, 0...86400000)
                seekId = token; let currentEpoch = epoch
                player.seek(to: CMTime(value: Int64(target), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                    DispatchQueue.main.async {
                        guard let self = self, !self.closed, self.epoch == currentEpoch, self.seekId == token else { return }
                        self.emit("seeked", ["finished": finished])
                    }
                }
            }
            if paused { player.pause() } else { player.playImmediately(atRate: self.rate) }
        } catch { fail(AttachmentBridge.map(error)) }
    }
    private static func milliseconds(_ time: CMTime) -> Any {
        let value = CMTimeGetSeconds(time) * 1000
        return value.isFinite && value >= 0 ? value : NSNull()
    }
    private func installProgress() {
        if let token = timeToken { player.removeTimeObserver(token) }
        let currentEpoch = epoch
        timeToken = player.addPeriodicTimeObserver(forInterval: CMTime(value: Int64(interval), timescale: 1000), queue: .main) { [weak self] time in
            guard let self = self, !self.closed, self.epoch == currentEpoch else { return }
            self.emit("progress", ["currentMs": Self.milliseconds(time), "durationMs": self.player.currentItem.map { Self.milliseconds($0.duration) } ?? NSNull()])
        }
    }
    private func clearItem() {
        epoch += 1
        itemObservation?.invalidate(); itemObservation = nil
        stateObservation?.invalidate(); stateObservation = nil
        if let token = endToken { NotificationCenter.default.removeObserver(token) }; endToken = nil
        if let token = timeToken { player.removeTimeObserver(token) }; timeToken = nil
        player.pause(); player.replaceCurrentItem(with: nil)
    }
    func closeMediaView() {
        guard !closed else { return }; closed = true
        clearItem(); MediaViewHub.shared.detach(owner: owner, id: id, view: self)
        #if canImport(UIKit)
        controller.player = nil; controller.willMove(toParent: nil); controller.view.removeFromSuperview(); controller.removeFromParent()
        #else
        video.player = nil
        #endif
    }
    deinit { closeMediaView() }
    static func register() {
        LakeportPluginRegistry.shared.registerView(type: "dev.lakeport.media.video", create: { MediaVideoView(propsJson: $0) },
            update: { ($0 as? MediaVideoView)?.update($1) }, dispose: { ($0 as? MediaVideoView)?.closeMediaView() })
    }
}
