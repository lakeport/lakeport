import CLakeportLP2
import Foundation

/// Real Lean behavior through the actual Swift/C byte client. Linux execution
/// validates this boundary, not CoreText/UIKit/AppKit, Mach-O or Apple signing.
@main
@MainActor
struct NativeRuntimeClientMain {
    static func send(_ client: NativeRuntimeClient, _ host: OpaquePointer, _ action: UInt32) throws -> NativeRuntimeClient.Packet {
        var length = 0
        guard let pointer = lpai_fixture_request(host, action, &length) else { throw NativeRuntimeClient.Failure("C fixture request refused") }
        let packet = try client.dispatch(Data(bytes: pointer, count: length))
        let ok = packet.publicBytes.withUnsafeBytes { pub in
            packet.heldBytes.withUnsafeBytes { held in
                lpai_fixture_accept(host, packet.status, pub.bindMemory(to: UInt8.self).baseAddress, pub.count,
                                    held.bindMemory(to: UInt8.self).baseAddress, held.count)
            }
        }
        guard ok == 1 else { throw NativeRuntimeClient.Failure(String(cString: lpai_fixture_error(host))) }
        return packet
    }
    static func plumbing(_ client: NativeRuntimeClient, _ host: OpaquePointer) throws {
        var steps = 0
        while lpai_fixture_phase(host) != 0 {
            precondition(steps < 8); _ = try send(client, host, 1); steps += 1
        }
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 3)
        let old = try NativeRuntimeClient()
        try old.initialize()
        guard let live = lpai_fixture_new(1), let candidate = lpai_fixture_new(2) else { fatalError("fixture allocation") }
        defer { lpai_fixture_free(live); lpai_fixture_free(candidate) }
        let first = try send(old, live, 0); let firstBytes = Array(first.publicBytes)
        try plumbing(old, live)
        _ = try send(old, live, 2); try plumbing(old, live)
        _ = try send(old, live, 2); try plumbing(old, live)
        precondition(lpai_fixture_count_is(live, "2") == 1)
        precondition(Array(first.publicBytes) == firstBytes, "Swift packet must own copied bytes")
        let bad = try NativeRuntimeClient(moduleURL: URL(fileURLWithPath: CommandLine.arguments[2]))
        try bad.initialize()
        let beforeRefusal = try old.checkpoint()
        var refused = false
        do { try bad.restore(beforeRefusal, reload: 2) } catch { refused = true }
        precondition(refused); try bad.close()
        _ = try send(old, live, 2); try plumbing(old, live)
        precondition(lpai_fixture_count_is(live, "3") == 1)
        let next = try NativeRuntimeClient(moduleURL: URL(fileURLWithPath: CommandLine.arguments[1]))
        try next.initialize(); try next.restore(old.checkpoint(), reload: 2)
        _ = try send(next, candidate, 0); try plumbing(next, candidate)
        precondition(lpai_fixture_count_is(candidate, "3") == 1)
        try old.close()
        var stale = false
        do { _ = try old.dispatch(Data()) } catch { stale = true }
        precondition(stale)
        _ = try send(next, candidate, 2); try plumbing(next, candidate)
        precondition(lpai_fixture_count_is(candidate, "5") == 1)
        let oldEpochReply = try send(next, candidate, 4)
        precondition(oldEpochReply.status == 1)
        try next.close()
        print("PASS actual Swift/C client + compiled Lean: retained3->new5, incompatible retains old, copied packet, old client/epoch refusal; Apple UI/signing unrun")
    }
}
