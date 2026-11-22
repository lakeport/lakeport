import Foundation
import AVFoundation

@main struct AppleTests {
    static func pump(_ done: () -> Bool, seconds: Double = 8) {
        let limit = Date().addingTimeInterval(seconds)
        while !done() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(done(), "Timed out")
    }
    static func main() throws {
        let p = MediaDevicePlugin()
        func call(_ method: String, _ raw: String = "{}") -> Result<String,LakeportPluginError> {
            var result: Result<String,LakeportPluginError>?
            p.invoke(method: method, payload: raw) { result = $0 }; pump { result != nil }; return result!
        }
        guard case .success(let cap) = call("v1.capabilities") else { fatalError() }
        precondition(cap.contains("v1.network"))
        guard case .failure(let invalid) = call("v1.capabilities", "[]") else { fatalError() }
        precondition(invalid.code == .invalidArgs)
        guard case .failure(let unknown) = call("v2.device") else { fatalError() }
        precondition(unknown.code == .notImplemented)
        guard case .success(let device) = call("v1.device") else { fatalError() }
        print("native device: \(device)")
        var path: String?
        let stop = p.subscribe(event: "v1.network", payload: "{}", emit: { path = $0 }, fail: { fatalError("\($0)") })!
        pump { path != nil }; stop(); print("native path: \(path!)")
        var leaked = 0
        let cancel = p.subscribe(event: "v1.appState", payload: "{}", emit: { _ in leaked += 1 }, fail: { _ in leaked += 1 })!
        cancel();RunLoop.main.run(until: Date().addingTimeInterval(0.1));precondition(leaked == 0)
        var audioError: LakeportPluginError?
        _ = p.subscribe(event: "v1.audio", payload: "{\"uri\":\"https://example.org/a.wav\"}", emit: { _ in fatalError() }, fail: { audioError = $0 })
        pump { audioError != nil };precondition(audioError!.code == .invalidArgs)
        // Real AVFoundation decode of a generated PCM file, no fake player.
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!)
        let file = root.appendingPathComponent("silence.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        buffer.frameLength = 800
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
        let player = try AVAudioPlayer(contentsOf: file)
        precondition(abs(player.duration - 0.1) < 0.001)
        print("native AVAudioPlayer decoded PCM duration \(player.duration); audible playback remains unverified")
        print("Apple adapter execution checks passed")
    }
}
