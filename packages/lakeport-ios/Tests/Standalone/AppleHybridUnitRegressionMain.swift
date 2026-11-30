import CLakeportLP2
import Foundation
@testable import LakeportIOS
#if canImport(AppKit) && !canImport(UIKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

@MainActor
private final class UnitTracker {
    var passed = 0
    var failures: [String] = []

    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
            print("PASS: \(message)")
        } else {
            print("FAIL: \(message)")
            failures.append(message)
        }
        fflush(stdout)
    }
}

/// Arena helper that owns heap-allocated `LpElementValue` nodes, byte buffers,
/// and child pointer arrays for the lifetime of a unit test without leaking.
private final class ElementArena {
    private var values: [UnsafeMutablePointer<LpElementValue>] = []
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    private var pointerArrays: [UnsafeMutablePointer<UnsafeMutablePointer<LpElementValue>?>] = []

    deinit {
        for p in pointerArrays { p.deallocate() }
        for b in buffers { b.deallocate() }
        for v in values { v.deallocate() }
    }

    private func allocValue(_ val: LpElementValue) -> UnsafeMutablePointer<LpElementValue> {
        let p = UnsafeMutablePointer<LpElementValue>.allocate(capacity: 1)
        p.initialize(to: val)
        values.append(p)
        return p
    }

    func none() -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_NONE
        return allocValue(v)
    }

    func tag(_ value: UInt32) -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_TAG
        v.as.tag = value
        return allocValue(v)
    }

    func bool(_ value: Bool) -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_BOOL
        v.as.boolean = value
        return allocValue(v)
    }

    func rawInteger(bytes: [UInt8]?, lenOverride: Int? = nil, negative: Bool) -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_INTEGER
        v.as.span.negative = negative
        if let bytes {
            if !bytes.isEmpty {
                let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
                buf.initialize(from: bytes, count: bytes.count)
                buffers.append(buf)
                v.as.span.ptr = buf
            } else {
                v.as.span.ptr = nil
            }
            v.as.span.len = lenOverride ?? bytes.count
        } else {
            v.as.span.ptr = nil
            v.as.span.len = lenOverride ?? 0
        }
        return allocValue(v)
    }

    func rawString(bytes: [UInt8]?, lenOverride: Int? = nil) -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_STRING
        v.as.span.negative = false
        if let bytes {
            if !bytes.isEmpty {
                let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
                buf.initialize(from: bytes, count: bytes.count)
                buffers.append(buf)
                v.as.span.ptr = buf
            } else {
                v.as.span.ptr = nil
            }
            v.as.span.len = lenOverride ?? bytes.count
        } else {
            v.as.span.ptr = nil
            v.as.span.len = lenOverride ?? 0
        }
        return allocValue(v)
    }

    func string(_ text: String) -> UnsafeMutablePointer<LpElementValue> {
        let bytes = Array(text.utf8)
        var v = LpElementValue()
        v.kind = LP_ELEMENT_STRING
        v.as.span.negative = false
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count + 1)
        if !bytes.isEmpty {
            buf.initialize(from: bytes, count: bytes.count)
        }
        buf[bytes.count] = 0
        buffers.append(buf)
        v.as.span.ptr = buf
        v.as.span.len = bytes.count
        return allocValue(v)
    }

    func vector(_ items: [UnsafeMutablePointer<LpElementValue>]) -> UnsafeMutablePointer<LpElementValue> {
        var v = LpElementValue()
        v.kind = LP_ELEMENT_VECTOR
        v.as.vector.count = items.count
        if !items.isEmpty {
            let arr = UnsafeMutablePointer<UnsafeMutablePointer<LpElementValue>?>.allocate(capacity: items.count)
            for (i, item) in items.enumerated() {
                arr[i] = item
            }
            pointerArrays.append(arr)
            v.as.vector.items = arr
        } else {
            v.as.vector.items = nil
        }
        return allocValue(v)
    }

    func nvNull() -> UnsafeMutablePointer<LpElementValue> { vector([tag(0)]) }
    func nvBool(_ b: Bool) -> UnsafeMutablePointer<LpElementValue> { vector([tag(1), bool(b)]) }
    func nvInt(_ bytes: [UInt8], negative: Bool = false) -> UnsafeMutablePointer<LpElementValue> {
        vector([tag(2), rawInteger(bytes: bytes, negative: negative)])
    }
    func nvString(_ s: String) -> UnsafeMutablePointer<LpElementValue> { vector([tag(3), string(s)]) }
    func nvArray(_ items: [UnsafeMutablePointer<LpElementValue>]) -> UnsafeMutablePointer<LpElementValue> {
        vector([tag(4), vector(items)])
    }
    func nvObject(_ entries: [(String, UnsafeMutablePointer<LpElementValue>)]) -> UnsafeMutablePointer<LpElementValue> {
        let pairs = entries.map { vector([string($0.0), $0.1]) }
        return vector([tag(5), vector(pairs)])
    }

    func elementProps(contentKind: UInt32, innerTag: UInt32) -> UnsafeMutablePointer<LpElementValue> {
        let content = vector([tag(contentKind), tag(innerTag)])
        return vector([content])
    }
}

@MainActor
private func runIntegerBoundaryTests(_ t: UnitTracker) {
    let arena = ElementArena()

    // Lean Int canonical encoding: non-negative -> mag, negative -> -(mag + 1)
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [], negative: false)) == "0",
            "int boundary: len=0 neg=false -> 0")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [], negative: true)) == "-1",
            "int boundary: len=0 neg=true -> -1")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [1], negative: false)) == "1",
            "int boundary: [1] neg=false -> 1")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [1], negative: true)) == "-2",
            "int boundary: [1] neg=true -> -2")

    // Int64.max = 2^63 - 1 = [0xFF..0xFF, 0x7F]
    let int64MaxLE: [UInt8] = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F]
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: int64MaxLE, negative: false)) == "9223372036854775807",
            "int boundary: Int64.max exact")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: int64MaxLE, negative: true)) == "-9223372036854775808",
            "int boundary: Int64.min (-Int64.max - 1) exact")

    // 2^63 = [0,0,0,0,0,0,0,0x80]
    let twoPow63LE: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80]
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: twoPow63LE, negative: false)) == "9223372036854775808",
            "int boundary: 2^63 exact")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: twoPow63LE, negative: true)) == "-9223372036854775809",
            "int boundary: -(2^63 + 1) exact")

    // UInt64.max = 2^64 - 1
    let uint64MaxLE: [UInt8] = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: uint64MaxLE, negative: false)) == "18446744073709551615",
            "int boundary: UInt64.max exact")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: uint64MaxLE, negative: true)) == "-18446744073709551616",
            "int boundary: -(2^64) exact")

    // Arbitrary precision: 2^64 (9 bytes) and 2^128 - 1 (16 bytes)
    let twoPow64LE: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0, 1]
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: twoPow64LE, negative: false)) == "18446744073709551616",
            "int boundary: 9-byte 2^64 exact")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: twoPow64LE, negative: true)) == "-18446744073709551617",
            "int boundary: 9-byte -(2^64 + 1) exact")

    let u128MaxLE = [UInt8](repeating: 0xFF, count: 16)
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: u128MaxLE, negative: false)) == "340282366920938463463374607431768211455",
            "int boundary: 16-byte 2^128 - 1 exact")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: u128MaxLE, negative: true)) == "-340282366920938463463374607431768211456",
            "int boundary: 16-byte -(2^128) exact")

    // Malformed integer representations MUST be rejected
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: nil, lenOverride: 4, negative: false)) == nil,
            "malformed int: null ptr with nonzero len rejected")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [0x00], negative: false)) == nil,
            "malformed int: non-canonical [0x00] rejected")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [0x05, 0x00], negative: false)) == nil,
            "malformed int: non-canonical trailing zero [0x05, 0x00] rejected")
    t.check(NativeFrameNode.decodeElementInteger(arena.rawInteger(bytes: [0x05, 0x00], negative: true)) == nil,
            "malformed int: negative non-canonical trailing zero rejected")
    t.check(NativeFrameNode.decodeElementInteger(arena.bool(true)) == nil,
            "malformed int: non-integer kind rejected")
}

@MainActor
private func runNativeValueContractTests(_ t: UnitTracker) {
    let arena = ElementArena()

    // Tags 0..3 scalars
    let nullVal = NativeFrameNode.decodeNativePropertyValueTree(arena.nvNull())
    t.check(nullVal == .null && nullVal?.scalarStringProjection == "null",
            "NativeValue tag 0 (null) decoded and projected")
    let boolVal = NativeFrameNode.decodeNativePropertyValueTree(arena.nvBool(true))
    t.check(boolVal == .bool(true) && boolVal?.scalarStringProjection == "true",
            "NativeValue tag 1 (bool) decoded and projected")
    let intVal = NativeFrameNode.decodeNativePropertyValueTree(arena.nvInt([41], negative: true))
    t.check(intVal == .integer("-42") && intVal?.scalarStringProjection == "-42",
            "NativeValue tag 2 (integer -42) decoded and projected")
    let strVal = NativeFrameNode.decodeNativePropertyValueTree(arena.nvString("hello 漢字"))
    t.check(strVal == .string("hello 漢字") && strVal?.scalarStringProjection == "hello 漢字",
            "NativeValue tag 3 (UTF-8 string) decoded and projected")
    let emptyStrVal = NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(3), arena.rawString(bytes: nil, lenOverride: 0)]))
    t.check(emptyStrVal == .string("") && emptyStrVal?.scalarStringProjection == "",
            "NativeValue tag 3 (empty string with nil ptr) decoded cleanly")

    // Tag 4 (array) and Tag 5 (object) structured trees + duplicate key order preservation
    let nested = arena.nvObject([
        ("dup", arena.nvString("first")),
        ("dup", arena.nvString("second")),
        ("arr", arena.nvArray([
            arena.nvNull(),
            arena.nvBool(false),
            arena.nvInt([0, 0, 0, 0, 0, 0, 0, 0, 1], negative: true),
            arena.nvObject([("inner", arena.nvString("ok"))])
        ]))
    ])
    let decodedNested = NativeFrameNode.decodeNativePropertyValueTree(nested)
    let expectedNested: NativePropertyValue = .object([
        NativePropertyEntry(key: "dup", value: .string("first")),
        NativePropertyEntry(key: "dup", value: .string("second")),
        NativePropertyEntry(key: "arr", value: .array([
            .null,
            .bool(false),
            .integer("-18446744073709551617"),
            .object([NativePropertyEntry(key: "inner", value: .string("ok"))])
        ]))
    ])
    t.check(decodedNested == expectedNested,
            "NativeValue tags 4..5 nested array/object with duplicate-key order decoded losslessly")
    t.check(decodedNested?.scalarStringProjection == nil,
            "NativeValue tag 5 object has nil scalarStringProjection (not silently coerced)")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.nvArray([])) == .array([]) &&
            NativeFrameNode.decodeNativePropertyValueTree(arena.nvArray([]))?.scalarStringProjection == nil,
            "NativeValue tag 4 empty array decoded with nil scalarStringProjection")

    // Deep iterative nesting safety (200 nested arrays)
    var deep = arena.nvInt([7])
    for _ in 0..<200 {
        deep = arena.nvArray([deep])
    }
    let decodedDeep = NativeFrameNode.decodeNativePropertyValueTree(deep)
    var depthCount = 0
    var cursor = decodedDeep
    while case .array(let items)? = cursor, items.count == 1 {
        depthCount += 1
        cursor = items[0]
    }
    t.check(depthCount == 200 && cursor == .integer("7"),
            "NativeValue iterative decoder handles depth=200 without recursion (depth=\(depthCount))")

    // Malformed arities, invalid tags, unheaded primitives, invalid UTF-8, bad nested items
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(0), arena.bool(false)])) == nil,
            "malformed NativeValue: tag 0 with extra item rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(1)])) == nil,
            "malformed NativeValue: tag 1 missing payload rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(1), arena.bool(true), arena.bool(false)])) == nil,
            "malformed NativeValue: tag 1 extra item rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(6), arena.bool(true)])) == nil,
            "malformed NativeValue: unknown tag 6 rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.string("unheaded")) == nil,
            "malformed NativeValue: unheaded direct string rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.rawInteger(bytes: [1], negative: false)) == nil,
            "malformed NativeValue: unheaded direct integer rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(3), arena.rawString(bytes: [0xFF, 0xFE])])) == nil,
            "malformed NativeValue: invalid UTF-8 string rejected")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.nvArray([arena.nvInt([0x00])])) == nil,
            "malformed NativeValue: malformed descendant inside array fails whole value")
    t.check(NativeFrameNode.decodeNativePropertyValueTree(arena.vector([arena.tag(5), arena.vector([arena.vector([arena.string("k")])])])) == nil,
            "malformed NativeValue: object pair with arity 1 rejected")
}

@MainActor
private func runHeadingTagTests(_ t: UnitTracker) {
    let arena = ElementArena()

    // Canonical ContainerTag h1..h6: 8, 9, 10, 23, 24, 25 (with style.tag_kind == 0)
    for (idx, tagNum) in [8, 9, 10, 23, 24, 25].enumerated() {
        let el = arena.elementProps(contentKind: LP_CONTENT_CONTAINER.rawValue, innerTag: UInt32(tagNum))
        t.check(NativeFrameNode.isHeadingElement(el, tagKind: 0) == true,
                "ContainerTag h\(idx + 1) (tag=\(tagNum)) recognized as heading even with style.tag_kind=0")
    }
    for nonHeading in [0, 1, 11, 12] {
        let el = arena.elementProps(contentKind: LP_CONTENT_CONTAINER.rawValue, innerTag: UInt32(nonHeading))
        t.check(NativeFrameNode.isHeadingElement(el, tagKind: 0) == false,
                "ContainerTag non-heading (tag=\(nonHeading)) not marked heading")
    }

    // Canonical TextTag h1..h6: 1, 2, 3, 5, 6, 7
    for (idx, tagNum) in [1, 2, 3, 5, 6, 7].enumerated() {
        let el = arena.elementProps(contentKind: LP_CONTENT_TEXT.rawValue, innerTag: UInt32(tagNum))
        t.check(NativeFrameNode.isHeadingElement(el, tagKind: 0) == true,
                "TextTag h\(idx + 1) (tag=\(tagNum)) recognized as heading even with style.tag_kind=0")
    }
    for nonHeading in [0, 4, 8, 9] {
        let el = arena.elementProps(contentKind: LP_CONTENT_TEXT.rawValue, innerTag: UInt32(nonHeading))
        t.check(NativeFrameNode.isHeadingElement(el, tagKind: 0) == false,
                "TextTag non-heading (tag=\(nonHeading)) not marked heading")
    }

    // Fallback style.tag_kind when element == nil
    t.check(NativeFrameNode.isHeadingElement(nil, tagKind: LP_TAG_KIND_H1) == true &&
            NativeFrameNode.isHeadingElement(nil, tagKind: LP_TAG_KIND_H3) == true &&
            NativeFrameNode.isHeadingElement(nil, tagKind: 0) == false,
            "fallback style.tag_kind H1..H3 works when element is nil")
}

#if canImport(AppKit) || canImport(UIKit)
@MainActor
private final class CapturedPluginHandle {}

@MainActor
private func runRegistryIsolationTests(_ t: UnitTracker) {
    NativeAppleViewRegistry.clearAppShellConfigurators()
    defer { NativeAppleViewRegistry.clearAppShellConfigurators() }

    var callCountV1 = 0
    var callCountV2 = 0
    weak var weakHandle: CapturedPluginHandle?

    do {
        let handle = CapturedPluginHandle()
        weakHandle = handle
        let id1 = NativeAppleViewRegistry.registerAppShellConfigurator(id: "plugin.alpha") { reg in
            _ = handle
            callCountV1 += 1
            reg.register(viewType: "alpha.view", factory: { _, _, _ in NativeAppleViewRegistry.PlatformView() })
        }
        t.check(id1 == "plugin.alpha", "explicit configurator ID preserved")

        // Standalone instance must NOT opt in implicitly
        let standalone = NativeAppleViewRegistry()
        t.check(!standalone.hasRegistration(for: "alpha.view"),
                "standalone NativeAppleViewRegistry does not inherit process configurators without opt-in")

        // Re-registering same ID replaces prior closure (dedup + releases captured handle!)
        let id2 = NativeAppleViewRegistry.registerAppShellConfigurator(id: "plugin.alpha") { reg in
            callCountV2 += 1
            reg.register(viewType: "alpha.view.v2", factory: { _, _, _ in NativeAppleViewRegistry.PlatformView() })
        }
        t.check(id2 == "plugin.alpha" && NativeAppleViewRegistry.registeredAppShellConfiguratorIDs == ["plugin.alpha"],
                "duplicate configurator ID replaces in place without growing table")
    }
    t.check(weakHandle == nil,
            "replacing configurator releases prior captured plugin handle (no unload leak)")

    // Explicit opt-in on regA
    let regA = NativeAppleViewRegistry()
    regA.applyAppShellConfigurators()
    t.check(callCountV1 == 0 && callCountV2 == 1 && regA.hasRegistration(for: "alpha.view.v2"),
            "applyAppShellConfigurators invokes replacement once (v1=\(callCountV1), v2=\(callCountV2))")

    // Delayed registration must NOT mutate already-configured regA, but applies to regB
    let betaId = NativeAppleViewRegistry.registerAppShellConfigurator(id: "plugin.beta") { reg in
        reg.register(viewType: "beta.view", factory: { _, _, _ in NativeAppleViewRegistry.PlatformView() })
    }
    t.check(!regA.hasRegistration(for: "beta.view"),
            "delayed configurator registration does not silently mutate existing regA")
    let regB = NativeAppleViewRegistry()
    regB.applyAppShellConfigurators()
    t.check(regB.hasRegistration(for: "alpha.view.v2") && regB.hasRegistration(for: "beta.view"),
            "new regB receives both configurators on explicit applyAppShellConfigurators()")

    // Multi-instance isolation
    regA.register(viewType: "only.in.a", factory: { _, _, _ in NativeAppleViewRegistry.PlatformView() })
    t.check(regA.hasRegistration(for: "only.in.a") && !regB.hasRegistration(for: "only.in.a"),
            "per-instance registry entries remain isolated across regA and regB")

    // Explicit unregistration releases captured closure
    weak var betaHandle: CapturedPluginHandle?
    do {
        let h = CapturedPluginHandle()
        betaHandle = h
        _ = NativeAppleViewRegistry.registerAppShellConfigurator(id: betaId) { _ in _ = h }
    }
    t.check(NativeAppleViewRegistry.unregisterAppShellConfigurator(id: betaId) == true && betaHandle == nil,
            "unregisterAppShellConfigurator removes entry and releases captured object")

    // Typed registration receives structured NativeValue trees while flat register receives scalar attrs
    var receivedProps: [NativePropertyEntry] = []
    var receivedAttrs: [String: String] = [:]
    regA.registerTyped(
        viewType: "typed.widget",
        factory: { _, _, props, attrs in
            receivedProps = props
            receivedAttrs = attrs
            return NativeAppleViewRegistry.PlatformView()
        }
    )
    let sampleProps = [
        NativePropertyEntry(key: "count", value: .integer("99999999999999999999")),
        NativePropertyEntry(key: "items", value: .array([.string("a"), .bool(true)]))
    ]
    _ = regA.createView(nodeId: 7, viewType: "typed.widget", properties: sampleProps, attributes: ["count": "99999999999999999999"])
    t.check(receivedProps == sampleProps && receivedAttrs == ["count": "99999999999999999999"],
            "registerTyped delivers full structured NativePropertyEntry alongside flat scalar attributes")
}

@MainActor
private func runValidationErrorConsumerTests(_ t: UnitTracker) {
    // 1. Empty error text emits nil frame even if errorHeight > 0
    let nilRect = NativeHybridSceneSnapshot.computeErrorFrame(
        originX: 12, originY: 100, width: 296, boxHeight: 36, totalHeight: 57, errorHeight: 21, errorText: ""
    )
    t.check(nilRect == nil, "computeErrorFrame returns nil when errorText is empty")

    // 2. Single-line C-reserved errorHeight (21pt) stays strictly inside [originY + boxH + 3, originY + totalH]
    let single = NativeHybridSceneSnapshot.computeErrorFrame(
        originX: 12, originY: 100, width: 296, boxHeight: 36, totalHeight: 57, errorHeight: 21, errorText: "Name cannot be bad"
    )
    t.check(single == CGRect(x: 12, y: 139, width: 296, height: 18),
            "computeErrorFrame places single-line error strictly inside C-reserved band [139, 157] (got \(String(describing: single)))")

    // 3. Multi-line wrapped C-reserved errorHeight (54.7pt) stays strictly bounded without overflowing totalHeight
    let wrapped = NativeHybridSceneSnapshot.computeErrorFrame(
        originX: 10, originY: 20, width: 100, boxHeight: 32, totalHeight: 86.7, errorHeight: 54.7, errorText: "Must be at least twelve chars"
    )
    t.check(wrapped != nil && abs(wrapped!.minY - 55.0) < 1e-3 && wrapped!.maxY <= 20.0 + 86.7 + 1e-3,
            "computeErrorFrame bounds multi-line wrapped error within totalHeight (got \(String(describing: wrapped)))")

    // 4. Fallback when errorHeight == 0 still renders a non-empty band below control box
    let fallback = NativeHybridSceneSnapshot.computeErrorFrame(
        originX: 0, originY: 10, width: 200, boxHeight: 36, totalHeight: 36, errorHeight: 0, errorText: "Fallback"
    )
    t.check(fallback == CGRect(x: 0, y: 48, width: 200, height: 14),
            "computeErrorFrame fallback path emits 14pt band at +2pt when errorHeight == 0 (got \(String(describing: fallback)))")

    // 5. AppKit LakeportNSClipHostView hit-test pass-through for non-interactive error overlays
    #if canImport(AppKit) && !canImport(UIKit)
    let parent = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
    let host = LakeportNSClipHostView(frame: CGRect(x: 12, y: 40, width: 240, height: 20))
    let child = NSTextField(labelWithString: "Name cannot be bad")
    child.frame = host.bounds
    host.addSubview(child)
    parent.addSubview(host)

    host.ignoresHitTest = false
    let hitWhenEnabled = host.hitTest(NSPoint(x: 40, y: 50))
    t.check(hitWhenEnabled != nil, "LakeportNSClipHostView hits child when ignoresHitTest == false")

    host.ignoresHitTest = true
    let hitWhenIgnored = host.hitTest(NSPoint(x: 40, y: 50))
    t.check(hitWhenIgnored == nil, "LakeportNSClipHostView passes through hit-testing when ignoresHitTest == true")
    #endif
}

@MainActor
private func runTestIdentifierTests(_ t: UnitTracker) {
    let arena = ElementArena()

    func makeProps(dataPairs: [(String, String)], ariaLabel: String? = nil) -> UnsafeMutablePointer<LpElementValue> {
        let content = arena.vector([arena.tag(LP_CONTENT_TEXT.rawValue), arena.tag(1), arena.string("Welcome to Probe")])
        let pairs = dataPairs.map { arena.vector([arena.string($0.0), arena.string($0.1)]) }
        let presentation = arena.vector([arena.string(""), arena.vector([]), arena.vector(pairs)])
        var a11yFields: [UnsafeMutablePointer<LpElementValue>] = (0..<17).map { _ in arena.none() }
        if let ariaLabel {
            a11yFields[3] = arena.string(ariaLabel)
        }
        let a11y = arena.vector(a11yFields)
        return arena.vector([
            content,
            arena.string(""),
            arena.bool(true),
            arena.vector([]),
            arena.none(),
            arena.none(),
            presentation,
            arena.none(),
            arena.none(),
            a11y,
        ])
    }

    let p1 = makeProps(dataPairs: [("testid", "mobile-home-title")])
    let tid1 = lp_element_attr(p1, "data-testid").map { String(cString: $0) }
    let lbl1 = lp_element_attr(p1, "aria-label").map { String(cString: $0) }
    t.check(tid1 == "mobile-home-title", "lp_element_attr extracts data-testid from presentation.dataAttrs")
    t.check(lbl1 == nil, "data-testid does not populate aria-label")

    let p2 = makeProps(dataPairs: [("testid", "old-id"), ("testid", "new-id")], ariaLabel: "Welcome to Probe")
    let tid2 = lp_element_attr(p2, "data-testid").map { String(cString: $0) }
    let lbl2 = lp_element_attr(p2, "aria-label").map { String(cString: $0) }
    t.check(tid2 == "new-id", "lp_element_attr selects last authored duplicate data-testid")
    t.check(lbl2 == "Welcome to Probe", "explicit aria-label stays independent of data-testid")
    t.check(lp_element_attr(p2, "data-missing") == nil, "missing data-* attribute returns nil")
}
#endif

@main
@MainActor
enum AppleHybridUnitRegressionEntry {
    static func main() {
        let tracker = UnitTracker()
        runIntegerBoundaryTests(tracker)
        runNativeValueContractTests(tracker)
        runHeadingTagTests(tracker)
        #if canImport(AppKit) || canImport(UIKit)
        runRegistryIsolationTests(tracker)
        runValidationErrorConsumerTests(tracker)
        runTestIdentifierTests(tracker)
        #endif
        if tracker.failures.isEmpty {
            print("ALL_UNIT_REGRESSION_CHECKS_PASSED (\(tracker.passed) checks)")
        } else {
            fputs("UNIT_REGRESSION_FAILURES (\(tracker.failures.count)):\n" + tracker.failures.joined(separator: "\n") + "\n", stderr)
            exit(1)
        }
    }
}
