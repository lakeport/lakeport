import Foundation
import AppKit
import AVKit
@main struct NativeVideoTests {
    static func pump(_ done: () -> Bool, seconds: Double = 10) {
        let limit = Date().addingTimeInterval(seconds)
        while !done() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(done(), "Timed out waiting for actual AVPlayer events")
    }
    static func main() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!)
        var owner = ""; var events: [[String: Any]] = []
        let cancel = AttachmentBridge.shared.subscribeMedia(emit: { raw in
            let value = try! JSONSerialization.jsonObject(with: raw.data(using: .utf8)!) as! [String: Any]
            if let token = value["owner"] as? String { owner = token } else { events.append(value) }
        }, fail: { fatalError("\($0)") })!
        precondition(!owner.isEmpty)
        func props(_ changes: [String: Any] = [:]) -> String {
            var p: [String: Any] = ["owner": owner, "id": "clip", "src": "asset:/clip.mp4", "paused": false, "muted": true, "controls": true, "progressMs": 50]
            changes.forEach { p[$0.key] = $0.value }; return MediaDevicePlugin.json(p)
        }
        let view = MediaVideoView(propsJson: props(), bundleRoot: root)
        let control = view.subviews.first as! AVPlayerView
        let native = control.player!
        pump { events.contains { $0["type"] as? String == "end" } }
        precondition(events.contains { $0["type"] as? String == "load" })
        precondition(events.contains { $0["type"] as? String == "progress" })
        precondition(!events.contains { $0["type"] as? String == "error" })
        view.update(props(["paused": true, "seekId": "restart", "seekMillis": 0, "volumePermille": 250, "ratePermille": 1500]))
        pump { events.contains { $0["type"] as? String == "seeked" && $0["finished"] as? Bool == true } }
        precondition(native.rate == 0 && abs(native.volume - 0.25) < 0.001 && native.isMuted)
        view.update(props(["ratePermille": 5000]))
        precondition(events.last?["type"] as? String == "error" && (events.last?["code"] as? NSNumber)?.intValue == 3)
        view.update(props(["src": "asset:/../outside.mp4"]))
        precondition(events.last?["type"] as? String == "error" && (events.last?["code"] as? NSNumber)?.intValue == 3)
        let count = events.count; cancel(); cancel(); view.closeMediaView()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(events.count == count && native.currentItem == nil && control.player == nil)
        print("Real macOS AVPlayer/AVPlayerView: H264 load/progress/end, pause/seek, mute/volume, malformed rate/path rejection, owner cancellation and no late events passed; rendered pixels/audibility not asserted")
    }
}
