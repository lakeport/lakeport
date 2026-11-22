import Foundation

@main
struct AvailabilityTests {
    static func main() {
        let plugin = OnDeviceAiPlugin()
        var unavailable = false
        plugin.invoke(method: "availability", payload: "") { result in
            guard case .success(let wire) = result else { fatalError("Probe must settle") }
            unavailable = wire.hasPrefix("0|unavailable|0|")
            precondition(unavailable || wire.hasPrefix("1|apple-intelligence|1|"))
            print("availability: \(wire)")
        }
        if unavailable {
            for (method, payload) in [("summarize", "2|Text"), ("rewrite", "friendly|Text")] {
                var rejected = false
                plugin.invoke(method: method, payload: payload) { result in
                    if case .failure(let error) = result { rejected = error.code == .unavailable }
                }
                precondition(rejected, "Unavailable models must never return generated text")
            }
            var rejected = false
            let cancel = plugin.subscribe(event: "streamPrompt", payload: "Text",
                emit: { _ in fatalError("Unavailable stream emitted text") },
                fail: { rejected = $0.code == .unavailable })
            precondition(rejected && cancel == nil)
        }
        print("Apple capability/rejection tests passed; available-device inference is a separate gate")
    }
}
