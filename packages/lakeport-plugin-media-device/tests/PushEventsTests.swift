import Foundation
@main struct PushEventsTests {
    static func main() {
        LakeportPushEvents.send("launch", ["lakeportURL": "lakeport://g/lakeport/general"])
        var values: [String] = []
        let cancel = LakeportPushEvents.subscribe { kind, _ in values.append(kind) }
        precondition(values == ["launch"])
        LakeportPushEvents.send("tap", [:]); precondition(values == ["launch", "tap"])
        cancel(); cancel()
        LakeportPushEvents.send("registrationError", [:]); precondition(values.count == 2)
        var drained: [String] = []
        let second = LakeportPushEvents.subscribe { kind, _ in drained.append(kind) }
        precondition(drained == ["registrationError"]); second()
        for _ in 0..<20 { LakeportPushEvents.send("received", [:]) }
        var bounded = 0; let third = LakeportPushEvents.subscribe { _, _ in bounded += 1 }
        precondition(bounded == 16); third()
        print("Push callback queue: retained launch, tap delivery, disposed listener, bounded pending drain passed; not remote APNs evidence")
    }
}
