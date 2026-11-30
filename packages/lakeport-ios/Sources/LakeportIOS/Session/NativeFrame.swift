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

/// Ordered key/value entry inside a canonical ABI5 `<native-view>` property list
/// or nested `NativeValue.object`, preserving source order and duplicate keys.
public struct NativePropertyEntry: Equatable, Sendable {
    public let key: String
    public let value: NativePropertyValue
    public init(key: String, value: NativePropertyValue) {
        self.key = key
        self.value = value
    }
}

/// Canonical ABI5 `NativeValue` tree (`0=null`, `1=boolean`, `2=integer`, `3=string`,
/// `4=array`, `5=object`). Integers are preserved as exact base-10 arbitrary-precision
/// decimal strings matching Lean `Int`.
public enum NativePropertyValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(String)
    case string(String)
    case array([NativePropertyValue])
    case object([NativePropertyEntry])

    /// Flat string projection for scalar tags `0..3` only. Structured `.array` (tag 4)
    /// and `.object` (tag 5) return `nil` so callers explicitly consume structured trees
    /// via `NativeFrameNode.nativeProperties` or `NativeAppleViewRegistry.registerTyped`.
    public var scalarStringProjection: String? {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .integer(let s): return s
        case .string(let s): return s
        case .array, .object: return nil
        }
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
    public var currentUrl: String? {
        guard let document = lp_native_frame_document(pointer),
              let ptr = document.pointee.current_url else { return nil }
        return String(cString: ptr)
    }
    public var currentTitle: String? {
        guard let document = lp_native_frame_document(pointer),
              let ptr = document.pointee.current_title else { return nil }
        let title = String(cString: ptr)
        return title.isEmpty ? nil : title
    }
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
    public var parent: NativeFrameNode? {
        node.pointee.parent.map { NativeFrameNode(frame: frame, node: $0) }
    }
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
    /// Cross-platform automation test identifier from `data-testid` (does not affect accessible name/label).
    public var testIdentifier: String? {
        if let v = attribute("data-testid") ?? attribute("testid"), !v.isEmpty {
            return v
        }
        return nil
    }
    internal var isAccessibilityHidden: Bool {
        if let el = element,
           let a11y = lp_element_props_a11y(el),
           a11y.pointee.kind == LP_ELEMENT_VECTOR {
            if let hid = lp_element_value_at(a11y, 11),
               hid.pointee.kind == LP_ELEMENT_BOOL,
               hid.pointee.as.boolean {
                return true
            }
        }
        if let role = attribute("role")?.lowercased(),
           role == "none" || role == "presentation" {
            return true
        }
        return false
    }
    /// Stable cross-HMR-generation identity key (lifecycle key -> id -> data-key -> key -> name -> aria-label -> label).
    public var stableHmrKey: String? {
        if let el = element,
           let lc = lp_element_value_at(lp_element_value_at(el, 10), 2),
           let keyVal = lp_element_value_at(lc, 0),
           let k = Self.decodeElementString(keyVal),
           !k.isEmpty, !k.utf8.contains(0) {
            return "key:\(k)"
        }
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
    /// Unique canonical HMR key resolved by the shared C11 mirror (`nil` when unkeyed or ambiguous).
    public var uniqueHmrKey: String? {
        guard id >= 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 512)
        var unique = false
        let ok = buf.withUnsafeMutableBufferPointer { ptr in
            lpam_frame_node_hmr_key(frame.pointer, id, ptr.baseAddress, ptr.count, &unique)
        }
        guard ok, unique else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
    /// Canonical ABI5 integer decoder (`LP_ELEMENT_INTEGER`).
    /// Lean `Int` encodes negative numbers as `-mag - 1` (`span.negative == true`,
    /// `span.len == 0` -> `-1`). Enforces canonical little-endian magnitude representation
    /// (matching `element_value.c`: `span.len == 0 || ptr[span.len - 1] != 0`) and rejects
    /// null pointers with non-zero length.
    internal static func decodeElementInteger(_ value: UnsafePointer<LpElementValue>) -> String? {
        guard value.pointee.kind == LP_ELEMENT_INTEGER else { return nil }
        let span = value.pointee.as.span
        if span.len == 0 {
            return span.negative ? "-1" : "0"
        }
        guard let ptr = span.ptr else { return nil }
        // Canonical magnitude contract: most-significant LE byte must be non-zero.
        guard ptr[span.len - 1] != 0 else { return nil }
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
                if mag < UInt64.max {
                    return "-\(mag + 1)"
                }
                // mag == UInt64.max -> -(2^64)
                return "-18446744073709551616"
            } else {
                return String(mag)
            }
        }
        // Arbitrary-precision little-endian base-256 to decimal conversion.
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

    internal static func decodeElementString(_ value: UnsafePointer<LpElementValue>) -> String? {
        var span = LpElementString()
        guard lp_element_value_string(value, &span) else { return nil }
        if span.length == 0 { return "" }
        guard let data = span.data else { return nil }
        return String(bytes: UnsafeBufferPointer(start: data, count: span.length), encoding: .utf8)
    }

    /// Iterative canonical ABI5 `NativeValue` decoder supporting all 6 tags:
    /// `0=null`, `1=boolean`, `2=integer`, `3=string`, `4=array`, `5=object`.
    /// Enforces exact vector arities, canonical integer magnitudes, UTF-8 strings,
    /// and strict rejection of malformed tags or descendants without stack recursion.
    internal static func decodeNativePropertyValueTree(_ root: UnsafePointer<LpElementValue>) -> NativePropertyValue? {
        enum ContainerFrame {
            case array(vec: UnsafePointer<LpElementValue>, nextIndex: Int, results: [NativePropertyValue])
            case object(vec: UnsafePointer<LpElementValue>, currentKey: String, nextIndex: Int, results: [NativePropertyEntry])
        }

        var stack: [ContainerFrame] = []
        var current: UnsafePointer<LpElementValue>? = root

        while let node = current {
            guard node.pointee.kind == LP_ELEMENT_VECTOR else { return nil }
            let count = node.pointee.as.vector.count
            var tag: UInt32 = 0
            guard lp_element_value_tag(lp_element_value_at(node, 0), &tag) else { return nil }

            var resolved: NativePropertyValue?
            switch tag {
            case 0:
                guard count == 1 else { return nil }
                resolved = .null
            case 1:
                guard count == 2,
                      let payload = lp_element_value_at(node, 1),
                      payload.pointee.kind == LP_ELEMENT_BOOL else { return nil }
                resolved = .bool(payload.pointee.as.boolean)
            case 2:
                guard count == 2,
                      let payload = lp_element_value_at(node, 1),
                      let intStr = decodeElementInteger(payload) else { return nil }
                resolved = .integer(intStr)
            case 3:
                guard count == 2,
                      let payload = lp_element_value_at(node, 1),
                      let str = decodeElementString(payload) else { return nil }
                resolved = .string(str)
            case 4:
                guard count == 2,
                      let vec = lp_element_value_at(node, 1),
                      vec.pointee.kind == LP_ELEMENT_VECTOR else { return nil }
                let n = vec.pointee.as.vector.count
                if n == 0 {
                    resolved = .array([])
                } else {
                    guard let first = lp_element_value_at(vec, 0) else { return nil }
                    stack.append(.array(vec: vec, nextIndex: 1, results: []))
                    current = first
                    continue
                }
            case 5:
                guard count == 2,
                      let vec = lp_element_value_at(node, 1),
                      vec.pointee.kind == LP_ELEMENT_VECTOR else { return nil }
                let n = vec.pointee.as.vector.count
                if n == 0 {
                    resolved = .object([])
                } else {
                    guard let pair = lp_element_value_at(vec, 0),
                          pair.pointee.kind == LP_ELEMENT_VECTOR,
                          pair.pointee.as.vector.count == 2,
                          let keyNode = lp_element_value_at(pair, 0),
                          let valNode = lp_element_value_at(pair, 1),
                          let key = decodeElementString(keyNode) else { return nil }
                    stack.append(.object(vec: vec, currentKey: key, nextIndex: 1, results: []))
                    current = valNode
                    continue
                }
            default:
                return nil
            }

            current = nil
            while let value = resolved {
                guard let top = stack.popLast() else {
                    return value
                }
                switch top {
                case .array(let vec, let nextIndex, var results):
                    results.append(value)
                    if nextIndex < vec.pointee.as.vector.count {
                        guard let nextNode = lp_element_value_at(vec, nextIndex) else { return nil }
                        stack.append(.array(vec: vec, nextIndex: nextIndex + 1, results: results))
                        current = nextNode
                        resolved = nil
                    } else {
                        resolved = .array(results)
                    }
                case .object(let vec, let currentKey, let nextIndex, var results):
                    results.append(NativePropertyEntry(key: currentKey, value: value))
                    if nextIndex < vec.pointee.as.vector.count {
                        guard let pair = lp_element_value_at(vec, nextIndex),
                              pair.pointee.kind == LP_ELEMENT_VECTOR,
                              pair.pointee.as.vector.count == 2,
                              let keyNode = lp_element_value_at(pair, 0),
                              let valNode = lp_element_value_at(pair, 1),
                              let nextKey = decodeElementString(keyNode) else { return nil }
                        stack.append(.object(vec: vec, currentKey: nextKey, nextIndex: nextIndex + 1, results: results))
                        current = valNode
                        resolved = nil
                    } else {
                        resolved = .object(results)
                    }
                }
            }
        }
        return nil
    }

    internal static func decodeNativePropertyEntries(_ props: UnsafePointer<LpElementValue>) -> [NativePropertyEntry] {
        guard props.pointee.kind == LP_ELEMENT_VECTOR else { return [] }
        var entries: [NativePropertyEntry] = []
        entries.reserveCapacity(props.pointee.as.vector.count)
        for i in 0..<props.pointee.as.vector.count {
            guard let pair = lp_element_value_at(props, i),
                  pair.pointee.kind == LP_ELEMENT_VECTOR,
                  pair.pointee.as.vector.count == 2,
                  let keyNode = lp_element_value_at(pair, 0),
                  let valNode = lp_element_value_at(pair, 1),
                  let key = decodeElementString(keyNode),
                  let decoded = decodeNativePropertyValueTree(valNode) else { continue }
            entries.append(NativePropertyEntry(key: key, value: decoded))
        }
        return entries
    }

    /// Ordered structured ABI5 `NativeValue` properties (`tags 0..5`) attached to a
    /// `<native-view>` node, preserving duplicate-key order and nested arrays/objects.
    public var nativeProperties: [NativePropertyEntry] {
        guard let el = element, let props = lp_element_native_properties(el) else { return [] }
        return Self.decodeNativePropertyEntries(props)
    }

    /// Flat string attribute projection combining CSS/element attributes with scalar
    /// `NativeValue` properties (`tags 0..3`: null, boolean, integer, string; last-write-wins).
    /// Structured `.array` (tag 4) and `.object` (tag 5) properties are intentionally excluded
    /// from this flat dictionary and delivered losslessly via `nativeProperties` and
    /// `NativeAppleViewRegistry.registerTyped(viewType:factory:updater:)`.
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
        for entry in nativeProperties {
            if let scalar = entry.value.scalarStringProjection {
                out[entry.key] = scalar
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
    internal static func isHeadingElement(_ el: UnsafePointer<LpElementValue>?, tagKind: Int32) -> Bool {
        if let el {
            var ck = LP_CONTENT_CONTAINER
            if lp_element_props_kind(el, &ck),
               let content = lp_element_value_at(el, 0) {
                var tag: UInt32 = 0
                if lp_element_value_tag(lp_element_value_at(content, 1), &tag) {
                    if ck == LP_CONTENT_CONTAINER {
                        switch tag {
                        case 8, 9, 10, 23, 24, 25: return true
                        default: break
                        }
                    } else if ck == LP_CONTENT_TEXT {
                        switch tag {
                        case 1, 2, 3, 5, 6, 7: return true
                        default: break
                        }
                    }
                }
            }
        }
        return tagKind >= LP_TAG_KIND_H1 && tagKind <= LP_TAG_KIND_H3
    }
    /// Canonical heading detection across all `h1..h6` tags (`ContainerTag` 8..10, 23..25
    /// and `TextTag` 1..3, 5..7) with fallback to `style.tag_kind` (`LP_TAG_KIND_H1..H3`).
    public var isHeading: Bool {
        Self.isHeadingElement(element, tagKind: tagKindRawValue)
    }
    public var isLink: Bool {
        guard let el = element else { return false }
        var ck = LP_CONTENT_CONTAINER
        return lp_element_props_kind(el, &ck) && ck == LP_CONTENT_LINK
    }
    internal var enclosingLink: NativeFrameNode? {
        var cur: UnsafePointer<LpLayoutNode>? = node
        while let ptr = cur {
            let candidate = NativeFrameNode(frame: frame, node: ptr)
            if candidate.id >= 0 && candidate.enabled && candidate.isLink {
                return candidate
            }
            cur = ptr.pointee.parent.map { UnsafePointer($0) }
        }
        return nil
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
