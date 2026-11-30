#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Shared Hybrid Scene Descriptors & Pointer Helpers

internal struct NativeHybridClip {
    let rect: CGRect
    let radii: (CGFloat, CGFloat, CGFloat, CGFloat)
}

internal struct NativeScrollDescriptor {
    let nodeId: UInt32
    let frame: CGRect
    let clipRect: CGRect
    let contentSize: CGSize
    let scrollOffset: CGPoint
    let scrollX: Bool
    let scrollY: Bool
    let userScrollX: Bool
    let userScrollY: Bool
    let backgroundARGB: UInt32
    let enclosingScrollIds: [UInt32]
    let order: Int
}

internal struct NativeInputDescriptor {
    let nodeId: UInt32
    let boxFrame: CGRect
    let contentFrame: CGRect
    let errorFrame: CGRect?
    let clipRect: CGRect
    let world: CGAffineTransform
    let opacity: CGFloat
    let radii: (CGFloat, CGFloat, CGFloat, CGFloat)
    let rawText: String
    let placeholderText: String
    let errorText: String
    let isMultiline: Bool
    let enabled: Bool
    let readOnly: Bool
    let fontSize: CGFloat
    let fontWeight: Int
    let italic: Bool
    let textColorARGB: UInt32
    let caretColorARGB: UInt32
    let placeholderColorARGB: UInt32
    let textAlign: UInt32
    let inputType: String
    let autocomplete: String?
    let autocorrect: String?
    let spellcheck: String?
    let dataSubmit: String?
    let maxLength: Int?
    let semanticLabel: String?
    let testId: String?
    let enclosingScrollIds: [UInt32]
    let order: Int
}

internal struct NativeButtonDescriptor {
    let nodeId: UInt32
    let frame: CGRect
    let clipRect: CGRect
    let world: CGAffineTransform
    let opacity: CGFloat
    let radii: (CGFloat, CGFloat, CGFloat, CGFloat)
    let label: String
    let testId: String?
    let enabled: Bool
    let subscribesClick: Bool
    let cursorRawValue: UInt32
    let enclosingScrollIds: [UInt32]
    let order: Int
}

internal struct NativeEmbeddedViewDescriptor {
    let nodeId: UInt32
    let viewType: String
    let properties: [NativePropertyEntry]
    let attributes: [String: String]
    let testId: String?
    let frame: CGRect
    let clipRect: CGRect
    let world: CGAffineTransform
    let opacity: CGFloat
    let radii: (CGFloat, CGFloat, CGFloat, CGFloat)
    let enclosingScrollIds: [UInt32]
    let order: Int
}

internal struct NativeAccessibleDescriptor {
    let node: NativeFrameNode
    let rect: CGRect
    let role: Role
    let label: String
    let testId: String?
    let enabled: Bool
    let order: Int

    enum Role {
        case text
        case heading
        case button
        case link
        case image
        case container
    }
}

@MainActor
internal final class NativeHybridSceneSnapshot {
    let viewportRect: CGRect
    var scrolls: [NativeScrollDescriptor] = []
    var inputs: [NativeInputDescriptor] = []
    var buttons: [NativeButtonDescriptor] = []
    var nativeViews: [NativeEmbeddedViewDescriptor] = []
    var accessibles: [NativeAccessibleDescriptor] = []

    init(assets: NativePaintAssets) {
        let viewport = CGRect(x: 0, y: 0, width: CGFloat(assets.viewport.width), height: CGFloat(assets.viewport.height))
        self.viewportRect = viewport
        var nextOrder = 0

        func worldBounds(_ m: NativePaintTransform, width w: Double, height h: Double) -> CGRect {
            let p0 = CGPoint(x: m.tx, y: m.ty)
            let p1 = CGPoint(x: m.a * w + m.tx, y: m.b * w + m.ty)
            let p2 = CGPoint(x: m.a * w + m.c * h + m.tx, y: m.b * w + m.d * h + m.ty)
            let p3 = CGPoint(x: m.c * h + m.tx, y: m.d * h + m.ty)
            let minX = min(min(p0.x, p1.x), min(p2.x, p3.x))
            let maxX = max(max(p0.x, p1.x), max(p2.x, p3.x))
            let minY = min(min(p0.y, p1.y), min(p2.y, p3.y))
            let maxY = max(max(p0.y, p1.y), max(p2.y, p3.y))
            return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
        }

        func cgTransform(_ m: NativePaintTransform) -> CGAffineTransform {
            CGAffineTransform(a: CGFloat(m.a), b: CGFloat(m.b), c: CGFloat(m.c), d: CGFloat(m.d), tx: CGFloat(m.tx), ty: CGFloat(m.ty))
        }

        func isSimpleTranslation(_ m: NativePaintTransform) -> Bool {
            abs(m.a - 1.0) < 1e-4 && abs(m.d - 1.0) < 1e-4 && abs(m.b) < 1e-4 && abs(m.c) < 1e-4
        }

        func collectVisibleDescendantText(_ item: NativePaintNode) -> String {
            let frameNode = item.frameNode
            let nodePtr = frameNode.nativeNode
            let stylePtr = nodePtr.stylePtr
            guard nodePtr.pointee.laid_out,
                  nodePtr.pointee.visual.opacity > 0.002,
                  stylePtr.pointee.display != LP_DISP_NONE else {
                return ""
            }
            if stylePtr.pointee.visible && !frameNode.text.isEmpty {
                return frameNode.text
            }
            guard !nodePtr.pointee.native_mounted else { return "" }
            var parts: [String] = []
            for child in item.children {
                let t = collectVisibleDescendantText(child)
                if !t.isEmpty { parts.append(t) }
            }
            return parts.joined(separator: " ")
        }

        func containsInteractiveDescendant(_ item: NativePaintNode) -> Bool {
            for child in item.children {
                let fn = child.frameNode
                let np = fn.nativeNode
                let sp = np.stylePtr
                guard np.pointee.laid_out,
                      np.pointee.visual.opacity > 0.002,
                      sp.pointee.display != LP_DISP_NONE else { continue }
                if sp.pointee.visible {
                    let k = np.pointee.kind
                    if k == LP_LN_BUTTON || k == LP_LN_INPUT || fn.nativeViewType != nil || fn.isLink {
                        return true
                    }
                    let role = fn.attribute("role")?.lowercased()
                    if role == "button" || role == "link" {
                        return true
                    }
                }
                if !np.pointee.native_mounted && containsInteractiveDescendant(child) {
                    return true
                }
            }
            return false
        }

        func semanticTextRole(for frameNode: NativeFrameNode) -> NativeAccessibleDescriptor.Role? {
            let ariaRole = frameNode.attribute("role")?.lowercased()
            if frameNode.isHeading || ariaRole == "heading" {
                return .heading
            }
            if frameNode.isLink || ariaRole == "link" {
                return .link
            }
            return nil
        }

        func visit(_ item: NativePaintNode, clip: CGRect, scrollStack: [UInt32], insideButton: Bool, insideGroupedAccessible: Bool, shown: Bool) {
            let frameNode = item.frameNode
            let nodePtr = frameNode.nativeNode
            let stylePtr = nodePtr.stylePtr
            let isShown = shown && nodePtr.pointee.laid_out && nodePtr.pointee.visual.opacity > 0.002 && stylePtr.pointee.display != LP_DISP_NONE
            guard isShown else { return }

            let w = Double(max(0, nodePtr.pointee.width))
            let boxH = Double(max(0, nodePtr.pointee.paint_facts.box_height))
            let totalH = Double(max(0, nodePtr.pointee.height))
            let worldRect = worldBounds(item.world, width: w, height: boxH)
            let visibleClip = clip
            let rTuple = nodePtr.pointee.paint_facts.radii
            let radii = (
                CGFloat(rTuple.0),
                CGFloat(rTuple.1),
                CGFloat(rTuple.2),
                CGFloat(rTuple.3)
            )
            let order = nextOrder
            nextOrder += 1

            let validId = frameNode.id >= 0 && frameNode.id <= Int64(UInt32.max)
            let nodeId: UInt32 = validId ? UInt32(frameNode.id) : 0
            let nodeKind = nodePtr.pointee.kind
            let ownRole = semanticTextRole(for: frameNode)

            var childScrollStack = scrollStack
            var groupedHere = false

            if validId && stylePtr.pointee.visible {
                // Scroll container
                let canScrollX = nodePtr.pointee.paint_facts.user_scroll_x && Double(nodePtr.pointee.scroll_width) > w + 0.5
                let canScrollY = nodePtr.pointee.paint_facts.user_scroll_y && Double(nodePtr.pointee.scroll_height) > boxH + 0.5
                if (canScrollX || canScrollY) && worldRect.width > 1 && worldRect.height > 1 && !worldRect.intersection(visibleClip).isEmpty {
                    let contentW = CGFloat(max(Double(nodePtr.pointee.scroll_width), w))
                    let contentH = CGFloat(max(Double(nodePtr.pointee.scroll_height), boxH))
                    scrolls.append(NativeScrollDescriptor(
                        nodeId: nodeId,
                        frame: worldRect,
                        clipRect: visibleClip,
                        contentSize: CGSize(width: contentW, height: contentH),
                        scrollOffset: CGPoint(x: CGFloat(nodePtr.pointee.scroll_offset_x), y: CGFloat(nodePtr.pointee.scroll_offset_y)),
                        scrollX: nodePtr.pointee.scroll_x,
                        scrollY: nodePtr.pointee.scroll_y,
                        userScrollX: canScrollX,
                        userScrollY: canScrollY,
                        backgroundARGB: nodePtr.pointee.visual.background_color,
                        enclosingScrollIds: scrollStack,
                        order: order
                    ))
                    childScrollStack.append(nodeId)
                }

                // Native embedded view (<native-view>)
                if let vt = frameNode.nativeViewType {
                    let frame = isSimpleTranslation(item.world)
                        ? CGRect(x: CGFloat(item.world.tx), y: CGFloat(item.world.ty), width: CGFloat(w), height: CGFloat(boxH))
                        : CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(boxH))
                    nativeViews.append(NativeEmbeddedViewDescriptor(
                        nodeId: nodeId,
                        viewType: vt,
                        properties: frameNode.nativeProperties,
                        attributes: frameNode.attributes,
                        testId: frameNode.testIdentifier,
                        frame: frame,
                        clipRect: visibleClip,
                        world: cgTransform(item.world),
                        opacity: CGFloat(nodePtr.pointee.visual.opacity),
                        radii: radii,
                        enclosingScrollIds: scrollStack,
                        order: order
                    ))
                }

                // Native input (<input> / <textarea>; <input type="file"> renders via its synthetic CoreGraphics children)
                if nodeKind == LP_LN_INPUT && nodePtr.pointee.host_child_count == 0 {
                    let padL = CGFloat(nodePtr.pointee.pad_left), padT = CGFloat(nodePtr.pointee.pad_top)
                    let padR = CGFloat(nodePtr.pointee.pad_right), padB = CGFloat(nodePtr.pointee.pad_bottom)
                    let innerW = max(1, CGFloat(w) - padL - padR)
                    let innerH = max(1, CGFloat(boxH) - padT - padB)
                    let boxFrame = CGRect(x: CGFloat(item.world.tx), y: CGFloat(item.world.ty), width: CGFloat(w), height: CGFloat(boxH))
                    let contentFrame = CGRect(x: CGFloat(item.world.tx) + padL, y: CGFloat(item.world.ty) + padT, width: innerW, height: innerH)
                    let errRect = Self.computeErrorFrame(
                        originX: CGFloat(item.world.tx),
                        originY: CGFloat(item.world.ty),
                        width: CGFloat(w),
                        boxHeight: CGFloat(boxH),
                        totalHeight: CGFloat(totalH),
                        errorHeight: CGFloat(nodePtr.pointee.error_height),
                        errorText: frameNode.errorText
                    )
                    let placeholderColor: UInt32 = lp_layout_placeholder_color(nodePtr)
                    let caretColor: UInt32 = lp_style_resolve_caret_color(stylePtr)
                    let typoPx = nodePtr.pointee.paint_facts.typography.font_css_px
                    let fontSize = CGFloat(typoPx > 0 ? typoPx : max(12, stylePtr.pointee.font_size))
                    let maxLen = frameNode.attribute("maxlength").flatMap { Int($0) }
                    inputs.append(NativeInputDescriptor(
                        nodeId: nodeId,
                        boxFrame: boxFrame,
                        contentFrame: contentFrame,
                        errorFrame: errRect,
                        clipRect: visibleClip,
                        world: cgTransform(item.world),
                        opacity: CGFloat(nodePtr.pointee.visual.opacity),
                        radii: radii,
                        rawText: frameNode.rawText,
                        placeholderText: frameNode.placeholderText,
                        errorText: frameNode.errorText,
                        isMultiline: nodePtr.pointee.multiline,
                        enabled: nodePtr.pointee.enabled,
                        readOnly: frameNode.isReadOnly,
                        fontSize: fontSize,
                        fontWeight: Int(stylePtr.pointee.font_weight),
                        italic: stylePtr.pointee.italic,
                        textColorARGB: nodePtr.pointee.visual.color,
                        caretColorARGB: caretColor,
                        placeholderColorARGB: placeholderColor,
                        textAlign: stylePtr.pointee.text_align.rawValue,
                        inputType: (frameNode.attribute("type") ?? "text").lowercased(),
                        autocomplete: frameNode.attribute("autoComplete") ?? frameNode.attribute("autocomplete"),
                        autocorrect: frameNode.attribute("autoCorrect") ?? frameNode.attribute("autocorrect"),
                        spellcheck: frameNode.attribute("spellCheck") ?? frameNode.attribute("spellcheck"),
                        dataSubmit: frameNode.attribute("data-submit") ?? frameNode.attribute("submit"),
                        maxLength: maxLen,
                        semanticLabel: frameNode.attribute("aria-label") ?? frameNode.semanticLabel,
                        testId: frameNode.testIdentifier,
                        enclosingScrollIds: scrollStack,
                        order: order
                    ))
                } else if nodeKind == LP_LN_BUTTON {
                    let explicitLabel = frameNode.attribute("aria-label") ?? frameNode.semanticLabel
                    let label: String
                    if let explicitLabel, !explicitLabel.isEmpty {
                        label = explicitLabel
                    } else if !frameNode.text.isEmpty {
                        label = frameNode.text
                    } else {
                        label = collectVisibleDescendantText(item)
                    }
                    buttons.append(NativeButtonDescriptor(
                        nodeId: nodeId,
                        frame: worldRect,
                        clipRect: visibleClip,
                        world: cgTransform(item.world),
                        opacity: CGFloat(nodePtr.pointee.visual.opacity),
                        radii: radii,
                        label: label,
                        testId: frameNode.testIdentifier,
                        enabled: nodePtr.pointee.enabled,
                        subscribesClick: frameNode.subscribes(to: 0),
                        cursorRawValue: stylePtr.pointee.cursor.rawValue,
                        enclosingScrollIds: scrollStack,
                        order: order
                    ))
                } else if !insideButton && !insideGroupedAccessible,
                          !frameNode.isAccessibilityHidden,
                          let role = ownRole,
                          (role == .heading || role == .link),
                          nodeKind != LP_LN_TEXT,
                          !containsInteractiveDescendant(item) {
                    // Group heading/link containers on their owning semantic node so:
                    // 1. Multi-child headings/links emit a single AX element (no duplicate reads).
                    // 2. Links retain the container's `enabled` state and `.click` subscription
                    //    rather than inheriting `enabled == false` from child `LP_LN_TEXT` leaves.
                    let explicitLabel = frameNode.attribute("aria-label") ?? frameNode.semanticLabel
                    let label: String
                    if let explicitLabel, !explicitLabel.isEmpty {
                        label = explicitLabel
                    } else if !frameNode.text.isEmpty {
                        label = frameNode.text
                    } else {
                        label = collectVisibleDescendantText(item)
                    }
                    let clipped = worldRect.intersection(visibleClip)
                    let tid = frameNode.testIdentifier
                    if (!label.isEmpty || tid != nil) && !clipped.isNull && !clipped.isEmpty {
                        accessibles.append(NativeAccessibleDescriptor(
                            node: frameNode,
                            rect: clipped,
                            role: role,
                            label: label,
                            testId: tid,
                            enabled: nodePtr.pointee.enabled,
                            order: order
                        ))
                        if !label.isEmpty { groupedHere = true }
                    }
                } else if nodeKind == LP_LN_TEXT && !insideButton && !insideGroupedAccessible && !frameNode.isAccessibilityHidden && !frameNode.text.isEmpty {
                    let clipped = worldRect.intersection(visibleClip)
                    if !clipped.isNull && !clipped.isEmpty {
                        let role = ownRole ?? .text
                        let explicitAria = frameNode.attribute("aria-label")
                        let resolvedLabel: String
                        if let explicitAria, !explicitAria.isEmpty {
                            resolvedLabel = explicitAria
                        } else if let sem = frameNode.semanticLabel, !sem.isEmpty {
                            resolvedLabel = sem
                        } else {
                            resolvedLabel = frameNode.text
                        }
                        accessibles.append(NativeAccessibleDescriptor(
                            node: frameNode,
                            rect: clipped,
                            role: role,
                            label: resolvedLabel,
                            testId: frameNode.testIdentifier,
                            enabled: nodePtr.pointee.enabled,
                            order: order
                        ))
                    }
                } else if !insideButton && !insideGroupedAccessible,
                          !frameNode.isAccessibilityHidden,
                          let alt = frameNode.attribute("alt"), !alt.isEmpty {
                    let clipped = worldRect.intersection(visibleClip)
                    if !clipped.isNull && !clipped.isEmpty {
                        accessibles.append(NativeAccessibleDescriptor(
                            node: frameNode,
                            rect: clipped,
                            role: .image,
                            label: alt,
                            testId: frameNode.testIdentifier,
                            enabled: nodePtr.pointee.enabled,
                            order: order
                        ))
                    }
                } else if !insideButton && !insideGroupedAccessible,
                          !frameNode.isAccessibilityHidden,
                          frameNode.nativeViewType == nil,
                          let tid = frameNode.testIdentifier {
                    // Expose non-semantic containers carrying `data-testid` to automation
                    // without inventing a spoken name or swallowing child accessible elements.
                    let clipped = worldRect.intersection(visibleClip)
                    if !clipped.isNull && !clipped.isEmpty {
                        let explicitLabel = frameNode.attribute("aria-label") ?? frameNode.semanticLabel ?? ""
                        accessibles.append(NativeAccessibleDescriptor(
                            node: frameNode,
                            rect: clipped,
                            role: .container,
                            label: explicitLabel,
                            testId: tid,
                            enabled: nodePtr.pointee.enabled,
                            order: order
                        ))
                    }
                }
            }

            // Compute child clip rect if this node clips overflow.
            var childClip = visibleClip
            let clipX = nodePtr.pointee.paint_facts.clip_x, clipY = nodePtr.pointee.paint_facts.clip_y
            if clipX || clipY {
                let bl = stylePtr.pointee.border_left, br = stylePtr.pointee.border_right
                let bt = stylePtr.pointee.border_top, bb = stylePtr.pointee.border_bottom
                let innerX = CGFloat(item.world.tx) + CGFloat(bl)
                let innerY = CGFloat(item.world.ty) + CGFloat(bt)
                let innerW = CGFloat(max(0, nodePtr.pointee.width - bl - br))
                let innerH = CGFloat(max(0, nodePtr.pointee.paint_facts.box_height - bt - bb))
                let boxClip = CGRect(
                    x: clipX ? innerX : visibleClip.minX,
                    y: clipY ? innerY : visibleClip.minY,
                    width: clipX ? innerW : visibleClip.width,
                    height: clipY ? innerH : visibleClip.height
                )
                childClip = visibleClip.intersection(boxClip)
            }
            if !nodePtr.pointee.native_mounted {
                let childInsideButton = insideButton || nodeKind == LP_LN_BUTTON
                let childInsideGrouped = insideGroupedAccessible || groupedHere
                for child in item.children {
                    visit(child, clip: childClip, scrollStack: childScrollStack, insideButton: childInsideButton, insideGroupedAccessible: childInsideGrouped, shown: isShown)
                }
            }
        }

        for root in assets.roots {
            visit(root, clip: viewport, scrollStack: [], insideButton: false, insideGroupedAccessible: false, shown: true)
        }
    }

    internal static func computeErrorFrame(
        originX: CGFloat,
        originY: CGFloat,
        width: CGFloat,
        boxHeight: CGFloat,
        totalHeight: CGFloat,
        errorHeight: CGFloat,
        errorText: String
    ) -> CGRect? {
        guard !errorText.isEmpty else { return nil }
        // Shared C layout reserves error_height below boxHeight (totalHeight = boxHeight + error_height),
        // including 4px vertical spacing (3px top gap + 1px bottom slack). Place the label strictly inside
        // the reserved band so errRect.maxY <= originY + totalHeight.
        let reservedH = errorHeight > 0 ? max(errorHeight, totalHeight - boxHeight) : 16
        let topGap: CGFloat = errorHeight > 0 ? min(3, max(0, reservedH - 1)) : 2
        let labelH = max(1, reservedH - topGap)
        return CGRect(x: originX, y: originY + boxHeight + topGap, width: width, height: labelH)
    }
}

/// Immutable event capability per published presentation. Retired OS/accessibility
/// closures retain their old sink, whose session admission nonce is revoked.
@MainActor
internal final class NativeBitmapPresentation: NativePreparedPresentation {
    let bitmap: NativeCoreGraphicsFrame
    let events: NativeEventSink
    let snapshot: NativeHybridSceneSnapshot
    var platformResources: AnyObject?
    private let publish: @MainActor (NativeBitmapPresentation) -> Void
    private let retire: @MainActor (NativeBitmapPresentation) -> Void
    private var discarded = false

    init(bitmap: NativeCoreGraphicsFrame, events: NativeEventSink,
         snapshot: NativeHybridSceneSnapshot,
         publish: @escaping @MainActor (NativeBitmapPresentation) -> Void,
         retire: @escaping @MainActor (NativeBitmapPresentation) -> Void) {
        self.bitmap = bitmap
        self.events = events
        self.snapshot = snapshot
        self.publish = publish
        self.retire = retire
    }

    func commit() { if !discarded { publish(self) } }
    func discard() { if !discarded { discarded = true; retire(self) } }
}

internal struct NativeBitmapGesture {
    let epoch: NativeEpoch, serial: UInt32, pointer: UInt64
}

@MainActor
internal enum NativeBitmapPointer {
    static func event(_ point: CGPoint, id: UInt64, down: Bool,
                      modifiers: NativeEventModifiers = .init()) -> NativePointerEvent? {
        let x = Double(point.x), y = Double(point.y)
        guard x.isFinite, y.isFinite, abs(x) <= 9e12, abs(y) <= 9e12 else { return nil }
        return .init(id: id, x: Int64((x * 1000).rounded()), y: Int64((y * 1000).rounded()),
                     buttons: down ? 1 : 0, pressure: down ? 1000 : 0, modifiers: modifiers)
    }

    static func target(_ presentation: NativeBitmapPresentation?, point: CGPoint) -> NativeFrameNode? {
        presentation?.bitmap.assets.frame.hitTest(x: Float(point.x), y: Float(point.y))
    }

    static func send(_ kind: NativeElementEvent.PointerKind, point: CGPoint, gesture: NativeBitmapGesture,
                     current: NativeBitmapPresentation?, modifiers: NativeEventModifiers = .init()) {
        guard let current, current.bitmap.assets.frame.epoch == gesture.epoch,
              let node = current.bitmap.assets.frame.node(Int64(gesture.serial)), node.enabled,
              node.subscribes(to: kind.rawValue),
              let event = event(point, id: gesture.pointer, down: kind == .down || kind == .move, modifiers: modifiers) else { return }
        _ = current.events.element(gesture.serial, .pointer(kind, event))
    }

    static func safeExternalURL(for href: String?) -> URL? {
        guard let href, !href.isEmpty, let url = URL(string: href),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" || scheme == "mailto" else { return nil }
        return url
    }

    @discardableResult
    static func openExternalURL(_ url: URL) -> Bool {
        #if canImport(UIKit)
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return true
        #elseif canImport(AppKit)
        return NSWorkspace.shared.open(url)
        #else
        return false
        #endif
    }

    static func click(point: CGPoint, gesture: NativeBitmapGesture, current: NativeBitmapPresentation?) {
        guard let current, current.bitmap.assets.frame.epoch == gesture.epoch,
              let node = target(current, point: point), node.id == Int64(gesture.serial), node.enabled else { return }
        if node.subscribes(to: 0) {
            _ = current.events.element(gesture.serial, .click)
        } else if node.isLink, let url = safeExternalURL(for: node.attribute("href")) {
            _ = openExternalURL(url)
        }
    }

    static func milli(_ value: CGFloat) -> Int64 {
        let d = Double(value)
        guard d.isFinite, abs(d) <= 9e12 else { return 0 }
        return Int64((d * 1000.0).rounded())
    }
}

internal func makeRoundedMaskPath(rect: CGRect, radii: (CGFloat, CGFloat, CGFloat, CGFloat)) -> CGPath {
    let p = CGMutablePath()
    let k: CGFloat = 0.5522847498307936
    let x = rect.minX, y = rect.minY, r = rect.maxX, b = rect.maxY
    let inputX = [radii.0, radii.1, radii.2, radii.3]
    var scale: CGFloat = 1
    for (sum, limit) in [(inputX[0] + inputX[1], rect.width), (inputX[3] + inputX[2], rect.width),
                         (inputX[0] + inputX[3], rect.height), (inputX[1] + inputX[2], rect.height)] where sum > 0 {
        scale = min(scale, max(0, limit) / sum)
    }
    let rx = inputX.map { $0 * scale }
    p.move(to: CGPoint(x: x + rx[0], y: y))
    p.addLine(to: CGPoint(x: r - rx[1], y: y))
    p.addCurve(to: CGPoint(x: r, y: y + rx[1]),
               control1: CGPoint(x: r - rx[1] * (1 - k), y: y),
               control2: CGPoint(x: r, y: y + rx[1] * (1 - k)))
    p.addLine(to: CGPoint(x: r, y: b - rx[2]))
    p.addCurve(to: CGPoint(x: r - rx[2], y: b),
               control1: CGPoint(x: r, y: b - rx[2] * (1 - k)),
               control2: CGPoint(x: r - rx[2] * (1 - k), y: b))
    p.addLine(to: CGPoint(x: x + rx[3], y: b))
    p.addCurve(to: CGPoint(x: x, y: b - rx[3]),
               control1: CGPoint(x: x + rx[3] * (1 - k), y: b),
               control2: CGPoint(x: x, y: b - rx[3] * (1 - k)))
    p.addLine(to: CGPoint(x: x, y: y + rx[0]))
    p.addCurve(to: CGPoint(x: x + rx[0], y: y),
               control1: CGPoint(x: x, y: y + rx[0] * (1 - k)),
               control2: CGPoint(x: x + rx[0] * (1 - k), y: y))
    p.closeSubpath()
    return p
}
#endif
