#if canImport(CoreGraphics) && canImport(CoreText)
import Foundation

// MARK: - iOS VoiceOver Accessibility Bridge

#if canImport(UIKit)
import UIKit

@MainActor
internal final class NativeUIKitAccessibleElement: UIAccessibilityElement {
    let node: NativeFrameNode
    let events: NativeEventSink

    init(container: Any, descriptor: NativeAccessibleDescriptor, events: NativeEventSink) {
        self.node = descriptor.node
        self.events = events
        super.init(accessibilityContainer: container)
        accessibilityLabel = descriptor.label.isEmpty ? nil : descriptor.label
        accessibilityIdentifier = descriptor.testId
        accessibilityFrameInContainerSpace = descriptor.rect
        let isInteractiveRole: Bool
        switch descriptor.role {
        case .heading:
            accessibilityTraits = [.staticText, .header]
            isInteractiveRole = false
        case .button:
            accessibilityTraits = .button
            isInteractiveRole = true
        case .link:
            accessibilityTraits = .link
            isInteractiveRole = true
        case .image:
            accessibilityTraits = .image
            isInteractiveRole = false
        case .text:
            accessibilityTraits = .staticText
            isInteractiveRole = false
        case .container:
            accessibilityTraits = .none
            isInteractiveRole = false
        }
        if isInteractiveRole && !descriptor.enabled { accessibilityTraits.insert(.notEnabled) }
    }

    override func accessibilityActivate() -> Bool {
        guard node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else { return false }
        if node.subscribes(to: 0) {
            return events.element(UInt32(node.id), .click)
        }
        if node.isLink, let url = NativeBitmapPointer.safeExternalURL(for: node.attribute("href")) {
            return NativeBitmapPointer.openExternalURL(url)
        }
        return false
    }
}

@MainActor
internal func buildUIKitAccessibilityElements(
    container: Any,
    snapshot: NativeHybridSceneSnapshot,
    events: NativeEventSink,
    buttons: [UInt32: LakeportUIButton],
    textFields: [UInt32: LakeportUITextField],
    textViews: [UInt32: LakeportUITextView],
    errorLabels: [UInt32: UILabel],
    nativeViewHosts: [UInt32: (host: LakeportUIClipHostView, view: UIView, viewType: String)]
) -> [Any] {
    var orderedA11y: [(Int, Any)] = []
    for desc in snapshot.accessibles {
        orderedA11y.append((desc.order, NativeUIKitAccessibleElement(container: container, descriptor: desc, events: events)))
    }
    for desc in snapshot.buttons {
        if let btn = buttons[desc.nodeId] { orderedA11y.append((desc.order, btn)) }
    }
    for desc in snapshot.inputs {
        if let field = textFields[desc.nodeId] { orderedA11y.append((desc.order, field)) }
        else if let tv = textViews[desc.nodeId] { orderedA11y.append((desc.order, tv)) }
        if let err = errorLabels[desc.nodeId] { orderedA11y.append((desc.order + 1, err)) }
    }
    for desc in snapshot.nativeViews {
        if let entry = nativeViewHosts[desc.nodeId] { orderedA11y.append((desc.order, entry.view)) }
    }
    orderedA11y.sort { $0.0 < $1.0 }
    return orderedA11y.map(\.1)
}

// MARK: - macOS NSAccessibility Bridge

#elseif canImport(AppKit)
import AppKit

internal final class NativeAppKitAccessibleElement: NSAccessibilityElement {
    private let frameProvider: @MainActor @Sendable () -> NSRect
    private let pressAction: @MainActor @Sendable () -> Bool

    @MainActor
    init(parent: NSView, descriptor: NativeAccessibleDescriptor, events: NativeEventSink) {
        let localRect = descriptor.rect
        let nodeId = descriptor.node.id
        let nodeEnabled = descriptor.enabled
        let subscribesClick = descriptor.node.subscribes(to: 0)
        let externalURL = descriptor.node.isLink
            ? NativeBitmapPointer.safeExternalURL(for: descriptor.node.attribute("href"))
            : nil
        self.frameProvider = { [weak parent] in
            guard let parent, let window = parent.window else { return localRect }
            let winRect = parent.convert(localRect, to: nil)
            return window.convertToScreen(winRect)
        }
        self.pressAction = {
            guard nodeId >= 0, nodeId <= Int64(UInt32.max), nodeEnabled else { return false }
            if subscribesClick {
                return events.element(UInt32(nodeId), .click)
            }
            if let externalURL {
                return NativeBitmapPointer.openExternalURL(externalURL)
            }
            return false
        }
        super.init()
        setAccessibilityParent(parent)
        if !descriptor.label.isEmpty {
            setAccessibilityLabel(descriptor.label)
        }
        setAccessibilityIdentifier(descriptor.testId)
        let isInteractiveRole: Bool
        switch descriptor.role {
        case .heading:
            setAccessibilityRole(.staticText)
            setAccessibilitySubrole(NSAccessibility.Subrole(rawValue: "AXHeading"))
            isInteractiveRole = false
        case .button:
            setAccessibilityRole(.button)
            isInteractiveRole = true
        case .link:
            setAccessibilityRole(.link)
            isInteractiveRole = true
        case .image:
            setAccessibilityRole(.image)
            isInteractiveRole = false
        case .text:
            setAccessibilityRole(.staticText)
            isInteractiveRole = false
        case .container:
            setAccessibilityRole(.group)
            isInteractiveRole = false
        }
        setAccessibilityEnabled(isInteractiveRole ? descriptor.enabled : true)
    }

    override func accessibilityFrame() -> NSRect {
        let provider = frameProvider
        return MainActor.assumeIsolated { provider() }
    }

    override func accessibilityPerformPress() -> Bool {
        let action = pressAction
        return MainActor.assumeIsolated { action() }
    }
}

@MainActor
internal func buildAppKitAccessibilityElements(
    parent: NSView,
    snapshot: NativeHybridSceneSnapshot,
    events: NativeEventSink,
    buttons: [UInt32: LakeportNSButton],
    textFields: [UInt32: NSTextField],
    textViewScrolls: [UInt32: (scroll: NSScrollView, textView: LakeportNSTextView)],
    errorLabels: [UInt32: NSTextField],
    nativeViewHosts: [UInt32: (host: LakeportNSClipHostView, view: NSView, viewType: String)]
) -> [Any] {
    var orderedA11y: [(Int, Any)] = []
    for desc in snapshot.accessibles {
        orderedA11y.append((desc.order, NativeAppKitAccessibleElement(parent: parent, descriptor: desc, events: events)))
    }
    for desc in snapshot.buttons {
        if let btn = buttons[desc.nodeId] { orderedA11y.append((desc.order, btn)) }
    }
    for desc in snapshot.inputs {
        if let field = textFields[desc.nodeId] { orderedA11y.append((desc.order, field)) }
        else if let pair = textViewScrolls[desc.nodeId] { orderedA11y.append((desc.order, pair.textView)) }
        if let err = errorLabels[desc.nodeId] { orderedA11y.append((desc.order + 1, err)) }
    }
    for desc in snapshot.nativeViews {
        if let entry = nativeViewHosts[desc.nodeId] { orderedA11y.append((desc.order, entry.view)) }
    }
    orderedA11y.sort { $0.0 < $1.0 }
    return orderedA11y.map(\.1)
}
#endif
#endif
