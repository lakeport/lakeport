import Foundation

@main struct NativeWebSocketSmoke {
    static func main() {
        let executor = MacEffectsExecutor(appName: "native-ws-test", baseDirectoryURL: URL(fileURLWithPath: NSTemporaryDirectory()), headlessMode: true)
        var replies = 0
        executor.execute(MacEffectRequest(opTag: 9, reqId: 42, arg1: "ws://127.0.0.1:1/", arg2: "")) { bytes in
            precondition(bytes == MacEffectsCodec.encodeEffectResp(kindTag: 10, reqId: 42, statusOrFound: 1001, payload: "headless"))
            replies += 1
        }
        for op: UInt64 in [10, 11] {
            executor.execute(MacEffectRequest(opTag: op, reqId: 43, arg1: "42", arg2: "")) { _ in preconditionFailure("headless send/close must be inert") }
        }
        precondition(replies == 1)
        print("NativeWebSocketSmoke PASS")
    }
}
