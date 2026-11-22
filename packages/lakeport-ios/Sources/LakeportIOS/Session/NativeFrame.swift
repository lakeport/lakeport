import CLakeportLP2
import Foundation

public struct NativeEpoch: Hashable, Sendable {
    public let owner: UInt32, lifetime: UInt32, reload: UInt32
    public init(owner: UInt32, lifetime: UInt32, reload: UInt32) { self.owner = owner; self.lifetime = lifetime; self.reload = reload }
    internal var cValue: LpEpoch { LpEpoch(owner: owner, lifetime: lifetime, reload: reload) }
}

public struct NativeViewport: Equatable, Sendable {
    public let width: Float, height: Float, density: Float, fontScale: Float
    public let dark: Bool
    public let mediaEnvironment: UInt32?
    public init(width: Float, height: Float, density: Float = 1, fontScale: Float = 1,
                dark: Bool = false, mediaEnvironment: UInt32? = nil) {
        self.width = width; self.height = height; self.density = density; self.fontScale = fontScale
        self.dark = dark; self.mediaEnvironment = mediaEnvironment
    }
    internal var cValue: LpViewport {
        var value = lp_viewport_make(width, height, density, fontScale, dark)
        if let flags = mediaEnvironment { lp_viewport_set_media_environment(&value, flags) }
        return value
    }
}

/// One immutable shared-C frame lease. Its mirror, styles, geometry and provider
/// references outlive semantic-model retirement. Painting never borrows a model.
@MainActor
public final class NativeFrame {
    private let address: UInt
    public let epoch: NativeEpoch
    public let generation: UInt32
    internal var pointer: OpaquePointer { OpaquePointer(bitPattern: address)! }

    internal init(owned pointer: OpaquePointer) throws {
        var value = LpEpoch()
        guard lp_native_frame_epoch(pointer, &value) else {
            lp_native_frame_release(pointer); throw NativeRuntimeClient.Failure("native frame has no epoch")
        }
        address = UInt(bitPattern: pointer); epoch = NativeEpoch(owner: value.owner, lifetime: value.lifetime, reload: value.reload)
        generation = lp_native_frame_generation(pointer)
    }
    deinit { lp_native_frame_release(OpaquePointer(bitPattern: address)) }

    public var root: NativeFrameNode? { lp_native_frame_root(pointer).map { NativeFrameNode(frame: self, node: $0) } }
    internal var canvas: LpNativeCanvasView? {
        var view = LpNativeCanvasView()
        return lp_native_frame_canvas(pointer, &view) == LP_NATIVE_READY ? view : nil
    }
    public var fixedRoots: [NativeFrameNode] {
        guard let document = lp_native_frame_document(pointer), let roots = document.pointee.fixed_layer else { return [] }
        return (0..<document.pointee.fixed_count).compactMap { roots[$0].map { NativeFrameNode(frame: self, node: $0) } }
    }
    public func node(_ id: Int64) -> NativeFrameNode? { lp_native_frame_find(pointer, id).map { NativeFrameNode(frame: self, node: $0) } }
    public func hitTest(x: Float, y: Float, interactive: Bool = true) -> NativeFrameNode? {
        lp_native_frame_hit_test(pointer, x, y, interactive).map { NativeFrameNode(frame: self, node: $0) }
    }
    public var allNodes: [NativeFrameNode] {
        guard let document = lp_native_frame_document(pointer), let nodes = document.pointee.all_nodes else { return [] }
        return (0..<document.pointee.node_count).compactMap { nodes[$0].map { NativeFrameNode(frame: self, node: $0) } }
    }
    public var animationsRunning: Bool { lp_native_frame_animations_running(pointer) }
    public var texts: [String] {
        guard let mirror = lp_native_frame_mirror(pointer) else { return [] }
        var result: [String] = []
        for index in 0..<mirror.pointee.bucket_cap {
            guard let node = mirror.pointee.buckets[index] else { continue }
            if node.pointee.kind == LP_NODE_TEXT, let bytes = node.pointee.value {
                result.append(String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer(bytes).assumingMemoryBound(to: UInt8.self), count: node.pointee.value_len), as: UTF8.self))
            }
        }
        return result
    }
}

/// Node views retain their owning frame. Public properties return values, not
/// borrowed C pointers. Platform paint adapters in this module use checked C
/// styles/semantic DTOs without a second cascade, layout or motion engine.
@MainActor
public struct NativeFrameNode {
    private let frame: NativeFrame
    private let node: UnsafePointer<LpLayoutNode>
    fileprivate init(frame: NativeFrame, node: UnsafePointer<LpLayoutNode>) { self.frame = frame; self.node = node }
    public var id: Int64 { node.pointee.id }
    public var kind: UInt32 { node.pointee.kind.rawValue }
    public var x: Float { node.pointee.abs_x }
    public var y: Float { node.pointee.abs_y }
    public var width: Float { node.pointee.width }
    public var height: Float { node.pointee.height }
    public var enabled: Bool { node.pointee.enabled }
    public var laidOut: Bool { node.pointee.laid_out }
    public var text: String { node.pointee.display_text.map { String(cString: $0) } ?? "" }
    public var rawText: String { node.pointee.text.map { String(cString: $0) } ?? "" }
    public var placeholderText: String {
        if let p = node.pointee.placeholder_display_text { return String(cString: p) }
        if let p = node.pointee.placeholder { return String(cString: p) }
        return ""
    }
    public var errorText: String { node.pointee.error_text.map { String(cString: $0) } ?? "" }
    public var errorHeight: Float { node.pointee.error_height }
    public var isMultiline: Bool { node.pointee.multiline }
    public var isNativeMounted: Bool { node.pointee.native_mounted }
    public var scrollX: Bool { node.pointee.scroll_x }
    public var scrollY: Bool { node.pointee.scroll_y }
    public var userScrollX: Bool { node.pointee.paint_facts.user_scroll_x }
    public var userScrollY: Bool { node.pointee.paint_facts.user_scroll_y }
    public var scrollWidth: Float { node.pointee.scroll_width }
    public var scrollHeight: Float { node.pointee.scroll_height }
    public var scrollOffsetX: Float { node.pointee.scroll_offset_x }
    public var scrollOffsetY: Float { node.pointee.scroll_offset_y }
    public var cursorRawValue: UInt32 { node.pointee.style.cursor.rawValue }
    public var tagKindRawValue: Int32 { node.pointee.style.tag_kind }
    public var backgroundARGB: UInt32 { node.pointee.visual.background_color }
    public var colorARGB: UInt32 { node.pointee.visual.color }
    public var children: [NativeFrameNode] {
        guard let children = node.pointee.host_children else { return [] }
        return (0..<node.pointee.host_child_count).compactMap { index in
            children[index].map { NativeFrameNode(frame: frame, node: $0) }
        }
    }
    internal var nativeNode: UnsafePointer<LpLayoutNode> { node }
    internal var element: UnsafePointer<LpElementValue>? {
        guard id >= 0, let mirror = lp_native_frame_mirror(frame.pointer), let semantic = lp_mirror_get(mirror, node.pointee.mirror_id) else { return nil }
        return semantic.pointee.element.map { UnsafePointer($0) }
    }
    internal func element(for raw: UnsafePointer<LpLayoutNode>) -> UnsafePointer<LpElementValue>? {
        guard raw.pointee.id >= 0, let mirror = lp_native_frame_mirror(frame.pointer),
              let semantic = lp_mirror_get(mirror, raw.pointee.mirror_id) else { return nil }
        return semantic.pointee.element.map { UnsafePointer($0) }
    }
    public func attribute(_ name: String) -> String? {
        if let el = element, let ptr = lp_element_attr(el, name) {
            return String(cString: ptr)
        }
        if let rec = node.pointee.record, let ptr = lp_node_style_attr(rec, name) {
            return String(cString: ptr)
        }
        return nil
    }
    /// Stable cross-HMR-generation identity key (id -> data-key -> key -> name -> aria-label -> label).
    public var stableHmrKey: String? {
        for attr in ["id", "data-key", "key", "name", "aria-label"] {
            if let value = attribute(attr), !value.isEmpty {
                return "\(attr):\(value)"
            }
        }
        if id >= 0, let mirror = lp_native_frame_mirror(frame.pointer),
           let semantic = lp_mirror_get(mirror, node.pointee.mirror_id),
           let lbl = semantic.pointee.label, semantic.pointee.label_len > 0 {
            let s = String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer(lbl).assumingMemoryBound(to: UInt8.self), count: semantic.pointee.label_len), as: UTF8.self)
            return "label:\(kind):\(s)"
        }
        return nil
    }
    private static func decodeElementInteger(_ value: UnsafePointer<LpElementValue>) -> String? {
        guard value.pointee.kind == LP_ELEMENT_INTEGER else { return nil }
        let span = value.pointee.as.span
        if span.len == 0 {
            return span.negative ? "-1" : "0"
        }
        guard let ptr = span.ptr else { return nil }
        if span.len <= 8 {
            var mag: UInt64 = 0
            for i in 0..<span.len {
                mag |= UInt64(ptr[i]) << (UInt64(i) * 8)
            }
            if span.negative {
                if mag < UInt64(Int64.max) {
                    return "-\(mag + 1)"
                }
                if mag == UInt64(Int64.max) {
                    return String(Int64.min)
                }
            } else {
                return String(mag)
            }
        }
        // Arbitrary-precision little-endian base-256 to decimal fallback.
        var digits: [UInt8] = [0]
        for byte in UnsafeBufferPointer(start: ptr, count: span.len).reversed() {
            var carry = Int(byte)
            for idx in 0..<digits.count {
                let acc = Int(digits[idx]) * 256 + carry
                digits[idx] = UInt8(acc % 10)
                carry = acc / 10
            }
            while carry > 0 {
                digits.append(UInt8(carry % 10))
                carry /= 10
            }
        }
        if span.negative {
            var carry = 1
            for idx in 0..<digits.count {
                let acc = Int(digits[idx]) + carry
                digits[idx] = UInt8(acc % 10)
                carry = acc / 10
            }
            if carry > 0 { digits.append(UInt8(carry)) }
            return "-" + digits.reversed().map(String.init).joined()
        }
        return digits.reversed().map(String.init).joined()
    }
    private static func decodeNativePropertyValue(_ vNode: UnsafePointer<LpElementValue>) -> String? {
        // Canonical ABI5 NativeValue encoding: vector headed by LP_ELEMENT_TAG
        // (0=null, 1=bool, 2=integer, 3=string, 4=array, 5=object).
        if vNode.pointee.kind == LP_ELEMENT_VECTOR {
            var tag: UInt32 = 0
            if lp_element_value_tag(lp_element_value_at(vNode, 0), &tag) {
                switch tag {
                case 0:
                    return "null"
                case 1:
                    if let payload = lp_element_value_at(vNode, 1), payload.pointee.kind == LP_ELEMENT_BOOL {
                        return payload.pointee.as.boolean ? "true" : "false"
                    }
                    return nil
                case 2:
                    if let payload = lp_element_value_at(vNode, 1) {
                        return decodeElementInteger(payload)
                    }
                    return nil
                case 3:
                    var vSpan = LpElementString()
                    if lp_element_value_string(lp_element_value_at(vNode, 1), &vSpan), let vData = vSpan.data {
                        return String(decoding: UnsafeBufferPointer(start: vData, count: vSpan.length), as: UTF8.self)
                    }
                    return nil
                default:
                    return nil
                }
            }
        }
        // Fallback for direct primitive DTOs in synthetic fixtures.
        var vSpan = LpElementString()
        if lp_element_value_string(vNode, &vSpan), let vData = vSpan.data {
            return String(decoding: UnsafeBufferPointer(start: vData, count: vSpan.length), as: UTF8.self)
        }
        if vNode.pointee.kind == LP_ELEMENT_BOOL {
            return vNode.pointee.as.boolean ? "true" : "false"
        }
        if vNode.pointee.kind == LP_ELEMENT_INTEGER {
            return decodeElementInteger(vNode)
        }
        return nil
    }
    public var attributes: [String: String] {
        var out: [String: String] = [:]
        if let rec = node.pointee.record, let attrs = rec.pointee.attrs {
            for i in 0..<rec.pointee.attr_count {
                let kv = attrs[i]
                if let k = kv.key, let v = kv.val {
                    out[String(cString: k)] = String(cString: v)
                }
            }
        }
        if let el = element, let props = lp_element_native_properties(el),
           props.pointee.kind == LP_ELEMENT_VECTOR {
            for i in 0..<props.pointee.as.vector.count {
                guard let pair = lp_element_value_at(props, i) else { continue }
                var kSpan = LpElementString()
                guard lp_element_value_string(lp_element_value_at(pair, 0), &kSpan),
                      let kData = kSpan.data else { continue }
                let key = String(decoding: UnsafeBufferPointer(start: kData, count: kSpan.length), as: UTF8.self)
                if let vNode = lp_element_value_at(pair, 1),
                   let decoded = Self.decodeNativePropertyValue(vNode) {
                    out[key] = decoded
                }
            }
        }
        return out
    }
    public var isReadOnly: Bool {
        if let el = element {
            var ck = LP_CONTENT_CONTAINER
            if lp_element_props_kind(el, &ck), ck == LP_CONTENT_INPUT,
               let content = lp_element_value_at(el, 0),
               let extras = lp_element_value_at(content, 5),
               extras.pointee.kind == LP_ELEMENT_VECTOR,
               let ro = lp_element_value_at(extras, 7),
               ro.pointee.kind == LP_ELEMENT_BOOL {
                return ro.pointee.as.boolean
            }
        }
        if let raw = attribute("readOnly") ?? attribute("readonly") {
            let lower = raw.lowercased()
            return !(lower == "false" || lower == "0")
        }
        return false
    }
    public var isLink: Bool {
        guard let el = element else { return false }
        var ck = LP_CONTENT_CONTAINER
        return lp_element_props_kind(el, &ck) && ck == LP_CONTENT_LINK
    }
    public var nativeViewType: String? {
        guard let el = element else { return nil }
        var ck = LP_CONTENT_CONTAINER
        guard lp_element_props_kind(el, &ck), ck == LP_CONTENT_NATIVE_VIEW else { return nil }
        if let ptr = lp_element_attr(el, "viewType") {
            let value = String(cString: ptr)
            if !value.isEmpty { return value }
        }
        return nil
    }
    public var semanticLabel: String? {
        guard id >= 0, let mirror = lp_native_frame_mirror(frame.pointer),
              let semantic = lp_mirror_get(mirror, node.pointee.mirror_id),
              let ptr = semantic.pointee.label, semantic.pointee.label_len > 0 else { return nil }
        return String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self),
                                                    count: semantic.pointee.label_len), as: UTF8.self)
    }
    public func subscribes(to kind: UInt32) -> Bool { lp_element_props_subscribed(element, kind) }
}

@MainActor
internal final class NativeModelOwner {
    private var address: UInt
    var pointer: OpaquePointer { OpaquePointer(bitPattern: address)! }
    init(owned pointer: OpaquePointer) { address = UInt(bitPattern: pointer) }
    deinit {
        let value = address
        if value != 0 {
            if Thread.isMainThread { lpam_free(OpaquePointer(bitPattern: value)) }
            else { DispatchQueue.main.async { lpam_free(OpaquePointer(bitPattern: value)) } }
        }
    }
    func close() { let value = address; address = 0; if value != 0 { lpam_free(OpaquePointer(bitPattern: value)) } }
    var clock: LpAppleClock {
        var value = LpAppleClock(); precondition(address != 0 && lpam_clock(pointer, &value), "native model owner refused")
        return value
    }
    func frame() throws -> NativeFrame {
        guard let value = lpam_acquire_frame(pointer) else { throw NativeRuntimeClient.Failure("no complete native frame") }
        return try NativeFrame(owned: value)
    }
    static func diagnostic(_ error: LpNativeError) -> String {
        withUnsafeBytes(of: error.message) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
