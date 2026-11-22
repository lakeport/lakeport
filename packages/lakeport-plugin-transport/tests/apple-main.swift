import Foundation
@main struct Probe {
    static func main() {
        let plugin = TransportPlugin()
        let sem = DispatchSemaphore(value: 0)
        let args = CommandLine.arguments
        let method = args[1], payload = args[2]
        plugin.invoke(method: method, payload: payload) { result in
            switch result {
            case .success(let s): print("OK:" + Data(s.utf8).base64EncodedString())
            case .failure(let e): print("ERR:\(e.code.rawValue):\(e.message)")
            }
            sem.signal()
        }
        if method == "request.v1", args.count > 3 {
            plugin.invoke(method: "cancel.v1", payload: args[3]) { _ in }
        }
        if sem.wait(timeout: .now() + 10) == .timedOut { fatalError("probe timeout") }
    }
}
