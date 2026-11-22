import CLakeportLP2
import Foundation

/// Current ABI5/schema3 transport. Application decisions execute in compiled
/// Lean. The old singleton/Wire2 Swift implementation is not used by this client.
/// One semantic owner uses copied bytes; runtime pointers never escape the C bridge.
@MainActor
public final class NativeRuntimeClient {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
        public init(_ description: String) { self.description = description }
    }

    public struct Packet: Sendable {
        public let status: Int32
        public let tokenBefore: UInt32
        public let token: UInt32
        public let lifecycle: UInt32
        public let publicBytes: Data
        public let heldBytes: Data
    }

    public struct Versions: Sendable {
        public let abi: UInt32
        public let schema: UInt32
        public let pointerBytes: UInt32
        public let minimumPublicCapacity: UInt32
    }

    public let versions: Versions
    private let instance: UInt64
    public private(set) var isClosed = false

    public init(moduleURL: URL? = nil, inputCapacity: UInt32 = 65_536,
                publicCapacity: UInt32 = 1_048_576, heldCapacity: UInt32 = 1_048_576) throws {
        let id: UInt64
        if let url = moduleURL {
            guard url.isFileURL, url.path.hasPrefix("/") else { throw Failure("native module needs an absolute file URL") }
            var error = [CChar](repeating: 0, count: 256)
            id = error.withUnsafeMutableBufferPointer { buffer in
                url.path.withCString { lpai_open_module($0, buffer.baseAddress, buffer.count) }
            }
            guard id != 0 else { throw Failure(String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)) }
        } else {
            id = lpai_open()
            guard id != 0 else { throw Failure("native instance allocation or semantic owner refused") }
        }
        let info = Versions(abi: lpai_glue_abi(id), schema: lpai_wire_schema(id),
                            pointerBytes: lpai_ptr_bytes(id), minimumPublicCapacity: lpai_min_public_cap(id))
        guard info.abi == 5, info.schema == 3, info.pointerBytes == 8, info.minimumPublicCapacity == 56 else {
            _ = lpai_close(id)
            throw Failure("native ABI/schema/width/minimum mismatch")
        }
        let status = lpai_reserve(id, inputCapacity, publicCapacity, heldCapacity)
        guard status == 0 else {
            _ = lpai_close(id)
            throw Failure("native reserve refused: \(status)")
        }
        instance = id
        versions = info
    }

    deinit {
        // IDs are never reused: a deferred destructor cannot close a new client.
        // UIKit/AppKit semantic owners use the main executor. Explicit close at
        // adoption is preferred; a foreign-thread deinit marshals final cleanup.
        let id = instance
        if Thread.isMainThread { _ = lpai_close(id) }
        else { DispatchQueue.main.async { _ = lpai_close(id) } }
    }

    public var lifecycle: UInt32 { isClosed ? 2 : lpai_lifecycle(instance) }
    public var token: UInt32 { isClosed ? 0 : lpai_call_token(instance) }

    public func initialize() throws {
        guard !isClosed else { throw Failure("native instance closed") }
        let status = lpai_init(instance)
        guard status == 0, lpai_lifecycle(instance) == 1 else { throw Failure("native initialization refused: \(status)") }
    }

    public func close() throws {
        if isClosed { return }
        let status = lpai_close(instance)
        guard status == 0 else { throw Failure("native instance close refused: \(status)") }
        isClosed = true
    }

    private func reserve(input: UInt32, publicCap: UInt32, heldCap: UInt32) throws {
        let currentInput = lpai_in_cap(instance), currentPublic = lpai_public_cap(instance), currentHeld = lpai_held_cap(instance)
        if input <= currentInput, publicCap <= currentPublic, heldCap <= currentHeld { return }
        let status = lpai_reserve(instance, max(input, currentInput), max(publicCap, currentPublic), max(heldCap, currentHeld))
        guard status == 0 else { throw Failure("native capacity growth refused: \(status)") }
    }

    public func dispatch(_ request: Data, publicCap: UInt32 = 262_144, heldCap: UInt32 = 262_144) throws -> Packet {
        guard !isClosed else { throw Failure("native instance closed") }
        guard request.count <= Int(Int32.max) else { throw Failure("native request exceeds the wire bound") }
        let length = UInt32(request.count)
        try reserve(input: length, publicCap: publicCap, heldCap: heldCap)
        let written = request.withUnsafeBytes { raw in
            lpai_write_input(instance, raw.bindMemory(to: UInt8.self).baseAddress, length)
        }
        guard written == length else { throw Failure("native input copy refused") }
        let before = lpai_call_token(instance)
        let status = lpai_dispatch(instance, length, publicCap, heldCap)
        let after = lpai_call_token(instance)
        if status != 1 && status != 2 {
            return Packet(status: status, tokenBefore: before, token: after, lifecycle: lpai_lifecycle(instance),
                          publicBytes: Data(), heldBytes: Data())
        }
        guard before != UInt32.max, after == before + 1, lpai_output_status(instance, after) == status else {
            throw Failure("native packet token/status contract failed")
        }
        let pubLength = lpai_public_len(instance, after), heldLength = lpai_held_len(instance, after)
        guard pubLength <= publicCap, heldLength <= heldCap, (status != 1 || (pubLength == 56 && heldLength == 0)) else {
            throw Failure("native packet length contract failed")
        }
        var pub = Data(count: Int(pubLength)), held = Data(count: Int(heldLength))
        let readPublic = pub.withUnsafeMutableBytes { raw in
            lpai_read_public(instance, after, raw.bindMemory(to: UInt8.self).baseAddress, pubLength)
        }
        let readHeld = held.withUnsafeMutableBytes { raw in
            lpai_read_held(instance, after, raw.bindMemory(to: UInt8.self).baseAddress, heldLength)
        }
        guard readPublic == pubLength, readHeld == heldLength, lpai_output_status(instance, after) == status else {
            throw Failure("native token-checked packet copy failed")
        }
        if before != 0, lpai_output_status(instance, before) != -9 { throw Failure("native previous packet was not invalidated") }
        return Packet(status: status, tokenBefore: before, token: after, lifecycle: lpai_lifecycle(instance), publicBytes: pub, heldBytes: held)
    }

    public func checkpoint() throws -> Data {
        guard !isClosed else { throw Failure("native instance closed") }
        var bytes: UnsafeMutablePointer<UInt8>?, length: UInt32 = 0
        let status = lpai_checkpoint(instance, &bytes, &length)
        guard status == 0, let copy = bytes else { throw Failure("canonical checkpoint refused: \(status)") }
        defer { lpai_free_bytes(copy) }
        return Data(bytes: copy, count: Int(length))
    }

    public func restore(_ checkpoint: Data, reload: UInt32) throws {
        guard !isClosed, reload != 0, checkpoint.count <= Int(Int32.max) else { throw Failure("invalid native restore") }
        try reserve(input: UInt32(checkpoint.count), publicCap: lpai_public_cap(instance), heldCap: lpai_held_cap(instance))
        let status = checkpoint.withUnsafeBytes { raw in
            lpai_restore(instance, raw.bindMemory(to: UInt8.self).baseAddress, UInt32(checkpoint.count), reload)
        }
        guard status == 0 else { throw Failure("application decoder refused checkpoint: \(status)") }
    }
}
