import Foundation
import AVFoundation
import Darwin

/// Actual production LocalVoiceAudio/AttachmentStore + AVAudioPlayer. The injected
/// foreground predicate isolates this native fixture from app-host UI admission.
/// A generated tone is playback data only; recording is never synthesized.
@main struct AudioAppleTests {
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fatalError(message) }
    }
    static func pump(_ until: () -> Bool, _ message: String) {
        let limit = Date().addingTimeInterval(12)
        while !until() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        check(until(), message)
    }
    static func object(_ raw: String) -> [String: Any] {
        (try! JSONSerialization.jsonObject(with: Data(raw.utf8))) as! [String: Any]
    }
    static func main() {
        do { try run() } catch { fputs("FAIL native audio fixture: \(error)\n", stderr); exit(1) }
    }
    static func run() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let stage = CommandLine.arguments[2], fixture = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let store = try AttachmentStore(root: root)
        var active = true
        let audio = LocalVoiceAudio(storage: { store }, foreground: { active })
        var events: [[String: Any]] = [], cancellations: [() -> Void] = []
        func owner() -> String {
            var token: String?
            let close = audio.subscribe(payload: "{}", emit: { raw in
                let event = object(raw)
                if let value = event["owner"] as? String { token = value } else { events.append(event) }
            }, fail: { fatalError("subscribe \($0)") })!
            cancellations.append(close); pump({ token != nil }, "owner not ready"); return token!
        }
        func invoke(_ method: String, _ p: [String: Any]) -> Result<[String: Any], LakeportPluginError> {
            var reply: Result<String, LakeportPluginError>?
            let raw = String(data: try! JSONSerialization.data(withJSONObject: p), encoding: .utf8)!
            audio.invoke(method: "audio." + method + ".v1", payload: raw) { value in check(reply == nil, "duplicate native completion"); reply = value }
            pump({ reply != nil }, "operation timed out \(method)")
            return reply!.map { object($0) }
        }
        func ok(_ method: String, _ p: [String: Any]) throws -> [String: Any] { try invoke(method, p).get() }
        func error(_ method: String, _ p: [String: Any], _ code: LakeportPluginErrorCode? = nil) {
            switch invoke(method, p) {
            case .success: fatalError("unexpected success \(method)")
            case .failure(let e): if let code = code { check(e.code == code, "wrong error code \(e)") }
            }
        }
        let caps = try ok("capabilities", [:]); let output = caps["playback"] as? Bool == true
        check(output == LocalVoiceAudio.outputAvailable(), "output capability contradicts native device query")
        let token = owner()
        var info: [String: Any]
        if stage == "restore" { info = try ok("note.restore", ["owner": token]) }
        else {
            let file = try store.add(owner: token, data: fixture, mime: "audio/mp4", name: "fixture-tone.m4a")
            info = try ok("note.save", ["owner": token, "handle": file["handle"]!])
        }
        check(info["byteLength"] as? Int == fixture.count && (info["durationMs"] as? Int ?? 0) > 0, "file descriptor mismatch \(info)")
        let handle = info["handle"] as! String
        let restoredBytes = try Data(contentsOf: store.mediaURL(owner: token, handle: handle))
        check(restoredBytes == fixture, "saved/restored bytes differ")
        if output {
            _ = try ok("play", ["owner": token, "handle": handle, "volumePermille": 250, "ratePermille": 1000])
            pump({ events.contains { $0["type"] as? String == "playing" } }, "no native playing event")
            pump({ events.contains { $0["type"] as? String == "progress" && ($0["positionMs"] as? Int ?? 0) > 0 } }, "no native progress")
            check(events.filter { $0["type"] as? String == "progress" }.allSatisfy { $0["durationMs"] as? Int == info["durationMs"] as? Int }, "progress duration differs from descriptor")
            _ = try ok("play.pause", ["owner": token]); check(events.last?["type"] as? String == "playbackPaused", "pause absent")
            _ = try ok("play.seek", ["owner": token, "positionMs": 0]); _ = try ok("play.resume", ["owner": token])
            pump({ events.contains { $0["type"] as? String == "ended" } }, "native completion absent")
        } else {
            error("play", ["owner": token, "handle": handle], .unavailable)
            check(!events.contains { $0["type"] as? String == "playing" }, "false playing event without output hardware")
            print("BLOCKED playback: actual CoreAudio default output device absent; explicit unavailable, no fabricated playing/progress/end")
        }
        error("play", ["owner": token, "handle": handle, "ratePermille": 4001], .invalidArgs)
        error("play", ["owner": token, "handle": handle, "volumePermille": true], .invalidArgs)
        let other = owner(); error("play", ["owner": other, "handle": handle])
        let bad = try store.add(owner: token, data: Data([1,2,3]), mime: "audio/mp4", name: "invalid.m4a")
        error("play", ["owner": token, "handle": bad["handle"]!])
        let large = try store.add(owner: token, data: Data(repeating: 0, count: 32769), mime: "audio/mp4", name: "oversize.m4a")
        error("note.save", ["owner": token, "handle": large["handle"]!], .invalidArgs)
        for path in CommandLine.arguments.dropFirst(4) {
            let rejected = try store.add(owner: token, data: Data(contentsOf: URL(fileURLWithPath: path)), mime: "audio/mp4", name: "rejected-audio.m4a")
            error("note.save", ["owner": token, "handle": rejected["handle"]!], .invalidArgs)
        }
        active = false; error("play", ["owner": token, "handle": handle], .unavailable); active = true
        // No usage key in this standalone executable: refuse before any OS prompt.
        error("record.start", ["owner": token], .unavailable)
        events = []; if output { _ = try ok("play", ["owner": token, "handle": handle]) }
        for cancel in cancellations { cancel() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05)); let count = events.count
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)); check(events.count == count, "event after owner disposal")
        error("note.restore", ["owner": token], .cancelled)
        check(!FileManager.default.fileExists(atPath: store.root.appendingPathComponent("live-" + handle).path), "live file survived owner revoke")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: store.root.path)
        check(!leftovers.contains { $0.hasPrefix("inspect-") }, "inspection alias survived completion")
        let duration = info["durationMs"]!
        print("PASS real macOS AAC decode/privateFS \(stage) PID=\(ProcessInfo.processInfo.processIdentifier) bytes=\(fixture.count) durationMs=\(duration); playbackHardwareAvailable=\(output); malformed/foreign/range/boolean/configuration/revoked guards + owner/FS disposal; generated playback fixture, no microphone/audibility/app-host-foreground claim")
    }
}
