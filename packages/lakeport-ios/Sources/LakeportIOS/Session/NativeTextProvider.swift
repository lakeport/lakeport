import CLakeportLP2
import Foundation

/// Platform shaping only. The shared C engine owns cascade, layout, typography
/// policy, cache and rounding. Request/style/text pointers borrow synchronously
/// for this call and must not be stored by a backend.
@MainActor
public protocol NativeTextBackend: AnyObject, Sendable {
    func fontMetrics(_ request: UnsafePointer<LpNativeFontRequest>) throws -> LpNativeFontMetrics
    func measureText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> LpNativeShapedText
}

public struct NativeTextFailure: Error, CustomStringConvertible {
    public let statusCode: UInt32
    public let description: String
    public init(_ status: LpNativeStatus, _ message: String) {
        statusCode = status.rawValue; description = message
    }
}

/// An owning C callback context for a configured platform text backend. A C
/// engine/frame retain keeps the backend alive after the session/UI retires.
/// Final release is marshalled to main; frame-reader threads never destroy a
/// platform-affine shaping context. Font configuration stays fixed for its ID.
@MainActor
public final class NativeTextProvider {
    private static var nextEnvironment: UInt64 = 1
    private let backend: any NativeTextBackend
    public let environment: UInt64

    public init(backend: any NativeTextBackend) throws {
        guard Self.nextEnvironment < UInt64.max else { throw NativeTextFailure(LP_NATIVE_RESOURCE_FAILURE, "font environment identity exhausted") }
        self.backend = backend; environment = Self.nextEnvironment; Self.nextEnvironment += 1
    }

    /// Keep this Swift owner alive until the receiving C engine has retained its
    /// context. NativeRuntimeSession's constructor does so synchronously.
    public var callbacks: LpNativeHostCallbacks {
        var value = LpNativeHostCallbacks()
        value.context = Unmanaged.passUnretained(self).toOpaque()
        value.retain_context = nativeTextRetain
        value.release_context = nativeTextRelease
        value.font_metrics = nativeTextMetrics
        value.measure_text = nativeTextMeasure
        value.font_environment_id = environment
        return value
    }

    fileprivate func metrics(_ request: UnsafePointer<LpNativeFontRequest>) throws -> LpNativeFontMetrics { try backend.fontMetrics(request) }
    fileprivate func measure(_ request: UnsafePointer<LpNativeTextRequest>) throws -> LpNativeShapedText { try backend.measureText(request) }
}

private func nativeTextRetain(_ context: UnsafeMutableRawPointer?) -> Bool {
    guard let context else { return false }
    _ = Unmanaged<NativeTextProvider>.fromOpaque(context).retain(); return true
}
private func nativeTextRelease(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    // The C retain is transferred into this queued release without first
    // decrementing it. A reader cannot leave a dangling context while queued.
    let address = UInt(bitPattern: context)
    if Thread.isMainThread { Unmanaged<NativeTextProvider>.fromOpaque(context).release() }
    else { DispatchQueue.main.async { Unmanaged<NativeTextProvider>.fromOpaque(UnsafeMutableRawPointer(bitPattern: address)!).release() } }
}
private func nativeTextDiagnostic(_ error: UnsafeMutablePointer<LpNativeError>?, _ status: LpNativeStatus, _ message: String) -> LpNativeStatus {
    if let error {
        error.pointee.status = status; error.pointee.node_id = -1
        withUnsafeMutableBytes(of: &error.pointee.message) { bytes in
            bytes.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in message.utf8.prefix(max(0, bytes.count-1)).enumerated() { bytes[index] = byte }
        }
    }
    return status
}
private func nativeTextCaught(_ failure: any Error, _ error: UnsafeMutablePointer<LpNativeError>?) -> LpNativeStatus {
    if let failure = failure as? NativeTextFailure {
        let status = failure.statusCode == LP_NATIVE_READY.rawValue ? LP_NATIVE_MEASUREMENT_FAILED : LpNativeStatus(rawValue: failure.statusCode)
        return nativeTextDiagnostic(error, status, failure.description)
    }
    return nativeTextDiagnostic(error, LP_NATIVE_MEASUREMENT_FAILED, "platform text backend failed")
}
private func nativeTextMetrics(_ context: UnsafeMutableRawPointer?, _ request: UnsafePointer<LpNativeFontRequest>?,
                               _ output: UnsafeMutablePointer<LpNativeFontMetrics>?, _ error: UnsafeMutablePointer<LpNativeError>?) -> LpNativeStatus {
    guard Thread.isMainThread, let context, let request, let output else {
        return nativeTextDiagnostic(error, LP_NATIVE_INVALID_INPUT, "platform font callback needs its main owner and valid spans")
    }
    let contextAddress = UInt(bitPattern: context), requestAddress = UInt(bitPattern: request)
    let outputAddress = UInt(bitPattern: output), errorAddress = error.map { UInt(bitPattern: $0) }
    return MainActor.assumeIsolated {
        let owner = Unmanaged<NativeTextProvider>.fromOpaque(UnsafeMutableRawPointer(bitPattern: contextAddress)!).takeUnretainedValue()
        let request = UnsafePointer<LpNativeFontRequest>(bitPattern: requestAddress)!
        let output = UnsafeMutablePointer<LpNativeFontMetrics>(bitPattern: outputAddress)!
        do { let candidate = try owner.metrics(request); output.pointee = candidate; return LP_NATIVE_READY }
        catch { return nativeTextCaught(error, errorAddress.flatMap { UnsafeMutablePointer<LpNativeError>(bitPattern: $0) }) }
    }
}
private func nativeTextMeasure(_ context: UnsafeMutableRawPointer?, _ request: UnsafePointer<LpNativeTextRequest>?,
                               _ output: UnsafeMutablePointer<LpNativeShapedText>?, _ error: UnsafeMutablePointer<LpNativeError>?) -> LpNativeStatus {
    guard Thread.isMainThread, let context, let request, let output else {
        return nativeTextDiagnostic(error, LP_NATIVE_INVALID_INPUT, "platform text callback needs its main owner and valid spans")
    }
    let contextAddress = UInt(bitPattern: context), requestAddress = UInt(bitPattern: request)
    let outputAddress = UInt(bitPattern: output), errorAddress = error.map { UInt(bitPattern: $0) }
    return MainActor.assumeIsolated {
        let owner = Unmanaged<NativeTextProvider>.fromOpaque(UnsafeMutableRawPointer(bitPattern: contextAddress)!).takeUnretainedValue()
        let request = UnsafePointer<LpNativeTextRequest>(bitPattern: requestAddress)!
        let output = UnsafeMutablePointer<LpNativeShapedText>(bitPattern: outputAddress)!
        do { let candidate = try owner.measure(request); output.pointee = candidate; return LP_NATIVE_READY }
        catch { return nativeTextCaught(error, errorAddress.flatMap { UnsafeMutablePointer<LpNativeError>(bitPattern: $0) }) }
    }
}
