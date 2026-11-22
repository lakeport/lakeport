import CLakeportLP2
import Foundation

/// Typed text capture uses the shared renderer protocol, including its checked
/// composition sequence. Platform controllers retain that sequence for the
/// lifetime of their input node; stale sequences are refused by Lean.
public struct NativeTextCapture: Sendable {
    public enum Kind: UInt32, Sendable { case input = 1, compositionStart = 2, compositionUpdate = 3, compositionEnd = 4 }
    public enum Origin: UInt32, Sendable { case captured = 0, resync = 1 }
    public let kind: Kind
    public let sequence: UInt32
    public let text: String
    public let origin: Origin
    public init(_ kind: Kind, sequence: UInt32 = 0, text: String, origin: Origin = .captured) {
        self.kind = kind; self.sequence = sequence; self.text = text; self.origin = origin
    }
}

public struct NativeEventModifiers: Sendable {
    public var shift = false, control = false, alt = false, meta = false
    public init(shift: Bool = false, control: Bool = false, alt: Bool = false, meta: Bool = false) {
        self.shift = shift; self.control = control; self.alt = alt; self.meta = meta
    }
    fileprivate var cValue: LpModifiers { LpModifiers(shift: shift, control: control, alt: alt, meta: meta) }
}

public struct NativePointerEvent: Sendable {
    public var id: UInt64, x: Int64, y: Int64, buttons: UInt64, pressure: UInt64
    public var modifiers: NativeEventModifiers
    /// Coordinates and pressure use the shared protocol's thousandths convention.
    public init(id: UInt64, x: Int64, y: Int64, buttons: UInt64 = 0, pressure: UInt64 = 0,
                modifiers: NativeEventModifiers = .init()) {
        self.id = id; self.x = x; self.y = y; self.buttons = buttons; self.pressure = pressure; self.modifiers = modifiers
    }
    fileprivate var cValue: LpPointerData {
        LpPointerData(pointer_id: id, x: x, y: y, buttons: buttons, pressure: pressure, modifiers: modifiers.cValue)
    }
}

/// Payload kinds are distinct so a key payload cannot be sent as a pointer.
public enum NativeElementEvent: Sendable {
    public enum PointerKind: UInt32, Sendable { case down = 1, move = 2, up = 3, cancel = 4 }
    public enum TouchKind: UInt32, Sendable { case start = 10, move = 11, end = 12, cancel = 13 }
    public enum GestureKind: UInt32, Sendable { case pan = 14, pinch = 15, swipe = 16 }
    case click
    case pointer(PointerKind, NativePointerEvent)
    case key(down: Bool, key: String, code: String, repeatKey: Bool, modifiers: NativeEventModifiers)
    case focus(Bool)
    case scroll(x: Int64, y: Int64, deltaX: Int64, deltaY: Int64)
    case touch(TouchKind, [NativePointerEvent])
    case gesture(GestureKind, x: Int64, y: Int64, deltaX: Int64, deltaY: Int64, scale: UInt64)

    /// The callback is synchronous. All pointer spans live through the shared C
    /// encoder call and are copied there; no retained platform event enters Lean.
    internal func withCEvent<T>(_ body: (UnsafePointer<LpElementEvent>) throws -> T) rethrows -> T {
        var event = LpElementEvent()
        switch self {
        case .click: event.kind = LP_EVENT_CLICK
        case let .pointer(kind, pointer):
            event.kind = LpElementEventKind(rawValue: kind.rawValue); event.data.pointer = pointer.cValue
        case let .key(down, key, code, repeatKey, modifiers):
            event.kind = down ? LP_EVENT_KEY_DOWN : LP_EVENT_KEY_UP
            return try key.withCString { keyPointer in
                try code.withCString { codePointer in
                    event.data.key.key = keyPointer; event.data.key.key_len = key.utf8.count
                    event.data.key.code = codePointer; event.data.key.code_len = code.utf8.count
                    event.data.key.repeat = repeatKey; event.data.key.modifiers = modifiers.cValue
                    return try withUnsafePointer(to: &event, body)
                }
            }
        case let .focus(focused): event.kind = focused ? LP_EVENT_FOCUS : LP_EVENT_BLUR
        case let .scroll(x, y, dx, dy):
            event.kind = LP_EVENT_SCROLL; event.data.scroll.x = x; event.data.scroll.y = y
            event.data.scroll.delta_x = dx; event.data.scroll.delta_y = dy
        case let .touch(kind, contacts):
            event.kind = LpElementEventKind(rawValue: kind.rawValue)
            return try contacts.map(\.cValue).withUnsafeBufferPointer { buffer in
                event.data.touch.contacts = buffer.baseAddress; event.data.touch.count = buffer.count
                return try withUnsafePointer(to: &event, body)
            }
        case let .gesture(kind, x, y, dx, dy, scale):
            event.kind = LpElementEventKind(rawValue: kind.rawValue)
            event.data.gesture.x = x; event.data.gesture.y = y; event.data.gesture.delta_x = dx
            event.data.gesture.delta_y = dy; event.data.gesture.scale = scale
        }
        return try withUnsafePointer(to: &event, body)
    }
}
