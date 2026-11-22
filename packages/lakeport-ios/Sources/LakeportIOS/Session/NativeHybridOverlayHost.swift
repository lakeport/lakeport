#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import Foundation
import QuartzCore

// MARK: - iOS Hybrid Overlay Host & Per-Instance View Registry

#if canImport(UIKit)
import UIKit

/// Per-instance MainActor registry for `<native-view viewType="...">` UIKit subviews.
/// Scoped to each `NativeUIKitSurface` instance so side-by-side embedded Lakeport views
/// remain completely isolated with zero process-wide mutable singleton state.
@MainActor
public final class NativeAppleViewRegistry {
    public typealias PlatformView = UIView
    public typealias Factory = @MainActor (_ nodeId: UInt32, _ viewType: String, _ attributes: [String: String]) -> PlatformView
    public typealias Updater = @MainActor (_ view: PlatformView, _ attributes: [String: String]) -> Void
    public typealias AppShellConfigurator = @MainActor (NativeAppleViewRegistry) -> Void

    private struct Entry {
        let factory: Factory
        let updater: Updater?
    }

    private static var appShellConfigurators: [AppShellConfigurator] = []
    private var entries: [String: Entry] = [:]

    public init() {}

    /// Registers an autolinked plugin configurator invoked explicitly by the app shell
    /// via `applyAppShellConfigurators()`. Standalone `NativeAppleViewRegistry()` instances
    /// remain completely isolated unless they opt in.
    public static func registerAppShellConfigurator(_ configurator: @escaping AppShellConfigurator) {
        appShellConfigurators.append(configurator)
    }

    public func applyAppShellConfigurators() {
        for configure in Self.appShellConfigurators {
            configure(self)
        }
    }

    public func register(viewType: String, factory: @escaping Factory, updater: Updater? = nil) {
        entries[viewType] = Entry(factory: factory, updater: updater)
    }

    public func unregister(viewType: String) {
        entries.removeValue(forKey: viewType)
    }

    public func hasRegistration(for viewType: String) -> Bool {
        entries[viewType] != nil
    }

    internal func createView(nodeId: UInt32, viewType: String, attributes: [String: String]) -> PlatformView? {
        entries[viewType]?.factory(nodeId, viewType, attributes)
    }

    internal func updateView(_ view: PlatformView, viewType: String, attributes: [String: String]) {
        entries[viewType]?.updater?(view, attributes)
    }
}

internal func uiColor(argb: UInt32) -> UIColor {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
}

internal func uiFont(size: CGFloat, weight: Int, italic: Bool) -> UIFont {
    let w: UIFont.Weight
    switch weight {
    case ..<250: w = .ultraLight
    case 250..<350: w = .light
    case 350..<450: w = .regular
    case 450..<550: w = .medium
    case 550..<650: w = .semibold
    case 650..<750: w = .bold
    case 750..<850: w = .heavy
    default: w = .black
    }
    let base = UIFont.systemFont(ofSize: max(8, size), weight: w)
    if italic, let desc = base.fontDescriptor.withSymbolicTraits(.traitItalic) {
        return UIFont(descriptor: desc, size: max(8, size))
    }
    return base
}

internal func uiTextAlignment(_ raw: UInt32) -> NSTextAlignment {
    switch raw {
    case LP_TA_CENTER.rawValue: return .center
    case LP_TA_RIGHT.rawValue, LP_TA_END.rawValue: return .right
    case LP_TA_JUSTIFY.rawValue: return .justified
    default: return .left
    }
}

internal func uiContentType(for autocomplete: String?) -> UITextContentType? {
    guard let token = autocomplete?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
        return nil
    }
    switch token {
    case "username": return .username
    case "current-password": return .password
    case "new-password": return .newPassword
    case "one-time-code": return .oneTimeCode
    case "email": return .emailAddress
    case "tel": return .telephoneNumber
    case "name": return .name
    case "given-name": return .givenName
    case "family-name": return .familyName
    case "street-address", "address-line1": return .streetAddressLine1
    case "address-line2": return .streetAddressLine2
    case "address-level2": return .addressCity
    case "address-level1": return .addressState
    case "postal-code": return .postalCode
    case "country-name": return .countryName
    case "cc-number": return .creditCardNumber
    case "url": return .URL
    default: return nil
    }
}

@MainActor
internal func applyUITextInputTraits(_ target: UITextInputTraits, desc: NativeInputDescriptor) {
    if let field = target as? UITextField {
        switch desc.inputType {
        case "email": field.keyboardType = .emailAddress; field.autocapitalizationType = .none
        case "number": field.keyboardType = .decimalPad
        case "tel": field.keyboardType = .phonePad
        case "url": field.keyboardType = .URL; field.autocapitalizationType = .none
        case "search": field.keyboardType = .webSearch; field.returnKeyType = .search
        case "password": field.keyboardType = .default; field.autocapitalizationType = .none
        default: field.keyboardType = .default; field.autocapitalizationType = .sentences
        }
        if desc.dataSubmit != nil && desc.inputType != "search" { field.returnKeyType = .send }
        if let ac = desc.autocorrect?.lowercased() {
            field.autocorrectionType = (ac == "off" || ac == "false") ? .no : .yes
        } else {
            field.autocorrectionType = (desc.inputType == "password" || desc.inputType == "email" || desc.inputType == "url") ? .no : .default
        }
        if let sc = desc.spellcheck?.lowercased() {
            field.spellCheckingType = (sc == "false" || sc == "off") ? .no : .yes
        } else {
            field.spellCheckingType = (desc.inputType == "password") ? .no : .default
        }
    } else if let tv = target as? UITextView {
        if let ac = desc.autocorrect?.lowercased() {
            tv.autocorrectionType = (ac == "off" || ac == "false") ? .no : .yes
        } else {
            tv.autocorrectionType = .default
        }
        if let sc = desc.spellcheck?.lowercased() {
            tv.spellCheckingType = (sc == "false" || sc == "off") ? .no : .yes
        } else {
            tv.spellCheckingType = .default
        }
    }
}

@MainActor
internal final class LakeportUIPassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

@MainActor
internal final class LakeportUIClipHostView: UIView {
    let contentView = UIView()
    private let maskLayer = CAShapeLayer()
    var enclosingScrollIds: [UInt32] = []
    private var baseClipRect: CGRect = .zero
    private var baseContentFrame: CGRect = .zero
    private var baseWorld: CGAffineTransform = .identity
    private var baseOpacity: CGFloat = 1
    private var baseRadii: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    private var baseZOrder: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .clear
        isOpaque = false
        contentView.backgroundColor = .clear
        contentView.isOpaque = false
        addSubview(contentView)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else { return nil }
        let hit = super.hitTest(point, with: event)
        return (hit === self || hit === contentView) ? nil : hit
    }

    func apply(clipRect: CGRect, contentFrame: CGRect, world: CGAffineTransform,
               opacity: CGFloat, radii: (CGFloat, CGFloat, CGFloat, CGFloat),
               zOrder: Int, enclosingScrollIds: [UInt32] = []) {
        self.baseClipRect = clipRect
        self.baseContentFrame = contentFrame
        self.baseWorld = world
        self.baseOpacity = opacity
        self.baseRadii = radii
        self.baseZOrder = zOrder
        self.enclosingScrollIds = enclosingScrollIds
        applyGeometry(clipRect: clipRect, contentFrame: contentFrame, world: world,
                      opacity: opacity, radii: radii, zOrder: zOrder)
    }

    /// Shifts this overlay host in lockstep with a GPU CoreAnimation scroll transform
    /// while preserving its enclosing scroll container's clip rect.
    func applyScrollDelta(_ delta: CGPoint) {
        let shifted = baseContentFrame.offsetBy(dx: -delta.x, dy: -delta.y)
        applyGeometry(clipRect: baseClipRect, contentFrame: shifted, world: baseWorld,
                      opacity: baseOpacity, radii: baseRadii, zOrder: baseZOrder)
    }

    private func applyGeometry(clipRect: CGRect, contentFrame: CGRect, world: CGAffineTransform,
                               opacity: CGFloat, radii: (CGFloat, CGFloat, CGFloat, CGFloat), zOrder: Int) {
        let hasNonTranslation = abs(world.a - 1) > 1e-4 || abs(world.d - 1) > 1e-4 || abs(world.b) > 1e-4 || abs(world.c) > 1e-4
        let hostRect: CGRect
        if hasNonTranslation {
            hostRect = clipRect
        } else {
            let inter = clipRect.intersection(contentFrame)
            hostRect = inter.isNull ? .zero : inter
        }
        self.frame = hostRect
        self.alpha = opacity
        self.layer.zPosition = CGFloat(zOrder)
        let localOrigin = CGPoint(x: contentFrame.minX - hostRect.minX, y: contentFrame.minY - hostRect.minY)
        contentView.transform = .identity
        contentView.frame = CGRect(origin: localOrigin, size: contentFrame.size)
        if hasNonTranslation {
            var linear = world
            linear.tx = 0
            linear.ty = 0
            contentView.transform = linear
        }
        let hasRadii = radii.0 > 0.5 || radii.1 > 0.5 || radii.2 > 0.5 || radii.3 > 0.5
        if hasRadii {
            maskLayer.path = makeRoundedMaskPath(rect: contentView.bounds, radii: radii)
            contentView.layer.mask = maskLayer
        } else {
            contentView.layer.mask = nil
        }
    }
}

@MainActor
internal final class LakeportUITextField: UITextField {
    let nodeId: UInt32
    var isSyncing = false
    var compositionSeq: UInt32 = 0
    var activeComposition = false
    var maxLength: Int?
    var isReadOnly = false
    var dataSubmit: String?
    var lastObservedText: String = ""
    var textInsets: UIEdgeInsets = .zero

    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        borderStyle = .none
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = true
        clearButtonMode = .never
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: textInsets) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: textInsets) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: textInsets) }
}

@MainActor
internal final class LakeportUITextView: UITextView {
    let nodeId: UInt32
    var isSyncing = false
    var compositionSeq: UInt32 = 0
    var activeComposition = false
    var maxLength: Int?
    var isReadOnly = false
    var dataSubmit: String?
    var lastObservedText: String = ""
    let placeholderLabel = UILabel()

    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        isOpaque = false
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.backgroundColor = .clear
        addSubview(placeholderLabel)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = textContainerInset
        let w = max(1, bounds.width - inset.left - inset.right)
        let hLimit = max(1, bounds.height - inset.top - inset.bottom)
        let size = placeholderLabel.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: inset.left, y: inset.top, width: w, height: min(hLimit, size.height))
    }

    func updatePlaceholderVisibility() {
        placeholderLabel.isHidden = !text.isEmpty
    }
}

@MainActor
internal final class LakeportUIButton: UIButton {
    let nodeId: UInt32
    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

@MainActor
internal final class LakeportUIScrollView: UIScrollView {
    let nodeId: UInt32
    var isSyncingOffset = false
    var allowsHorizontalScroll = false
    var allowsVerticalScroll = false
    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        delaysContentTouches = false
        canCancelContentTouches = true
        contentInsetAdjustmentBehavior = .never
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

// MARK: - macOS Hybrid Overlay Host & Per-Instance View Registry

#elseif canImport(AppKit)
import AppKit

/// Per-instance MainActor registry for `<native-view viewType="...">` AppKit subviews.
/// Scoped to each `NativeAppKitSurface` instance so side-by-side embedded Lakeport views
/// remain completely isolated with zero process-wide mutable singleton state.
@MainActor
public final class NativeAppleViewRegistry {
    public typealias PlatformView = NSView
    public typealias Factory = @MainActor (_ nodeId: UInt32, _ viewType: String, _ attributes: [String: String]) -> PlatformView
    public typealias Updater = @MainActor (_ view: PlatformView, _ attributes: [String: String]) -> Void
    public typealias AppShellConfigurator = @MainActor (NativeAppleViewRegistry) -> Void

    private struct Entry {
        let factory: Factory
        let updater: Updater?
    }

    private static var appShellConfigurators: [AppShellConfigurator] = []
    private var entries: [String: Entry] = [:]

    public init() {}

    /// Registers an autolinked plugin configurator invoked explicitly by the app shell
    /// via `applyAppShellConfigurators()`. Standalone `NativeAppleViewRegistry()` instances
    /// remain completely isolated unless they opt in.
    public static func registerAppShellConfigurator(_ configurator: @escaping AppShellConfigurator) {
        appShellConfigurators.append(configurator)
    }

    public func applyAppShellConfigurators() {
        for configure in Self.appShellConfigurators {
            configure(self)
        }
    }

    public func register(viewType: String, factory: @escaping Factory, updater: Updater? = nil) {
        entries[viewType] = Entry(factory: factory, updater: updater)
    }

    public func unregister(viewType: String) {
        entries.removeValue(forKey: viewType)
    }

    public func hasRegistration(for viewType: String) -> Bool {
        entries[viewType] != nil
    }

    internal func createView(nodeId: UInt32, viewType: String, attributes: [String: String]) -> PlatformView? {
        entries[viewType]?.factory(nodeId, viewType, attributes)
    }

    internal func updateView(_ view: PlatformView, viewType: String, attributes: [String: String]) {
        entries[viewType]?.updater?(view, attributes)
    }
}

internal func nsColor(argb: UInt32) -> NSColor {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

internal func nsFont(size: CGFloat, weight: Int, italic: Bool) -> NSFont {
    let w: NSFont.Weight
    switch weight {
    case ..<250: w = .ultraLight
    case 250..<350: w = .light
    case 350..<450: w = .regular
    case 450..<550: w = .medium
    case 550..<650: w = .semibold
    case 650..<750: w = .bold
    case 750..<850: w = .heavy
    default: w = .black
    }
    let base = NSFont.systemFont(ofSize: max(8, size), weight: w)
    if italic {
        return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
    }
    return base
}

internal func nsTextAlignment(_ raw: UInt32) -> NSTextAlignment {
    switch raw {
    case LP_TA_CENTER.rawValue: return .center
    case LP_TA_RIGHT.rawValue, LP_TA_END.rawValue: return .right
    case LP_TA_JUSTIFY.rawValue: return .justified
    default: return .left
    }
}

internal func nsModifiers(from flags: NSEvent.ModifierFlags) -> NativeEventModifiers {
    NativeEventModifiers(
        shift: flags.contains(.shift),
        control: flags.contains(.control),
        alt: flags.contains(.option),
        meta: flags.contains(.command)
    )
}

@MainActor
internal func nsCursor(for rawValue: UInt32, nodeKind: UInt32) -> NSCursor {
    switch rawValue {
    case LP_CURSOR_POINTER.rawValue: return .pointingHand
    case LP_CURSOR_TEXT.rawValue: return .iBeam
    case LP_CURSOR_VERTICAL_TEXT.rawValue: return .iBeamCursorForVerticalLayout
    case LP_CURSOR_CROSSHAIR.rawValue: return .crosshair
    case LP_CURSOR_GRAB.rawValue: return .openHand
    case LP_CURSOR_GRABBING.rawValue: return .closedHand
    case LP_CURSOR_NOT_ALLOWED.rawValue, LP_CURSOR_NO_DROP.rawValue: return .operationNotAllowed
    case LP_CURSOR_COPY.rawValue: return .dragCopy
    case LP_CURSOR_ALIAS.rawValue: return .dragLink
    case LP_CURSOR_CONTEXT_MENU.rawValue: return .contextualMenu
    case LP_CURSOR_COL_RESIZE.rawValue, LP_CURSOR_E_RESIZE.rawValue, LP_CURSOR_W_RESIZE.rawValue, LP_CURSOR_EW_RESIZE.rawValue:
        return .resizeLeftRight
    case LP_CURSOR_ROW_RESIZE.rawValue, LP_CURSOR_N_RESIZE.rawValue, LP_CURSOR_S_RESIZE.rawValue, LP_CURSOR_NS_RESIZE.rawValue:
        return .resizeUpDown
    case LP_CURSOR_AUTO.rawValue:
        if nodeKind == LP_LN_INPUT.rawValue { return .iBeam }
        return .arrow
    default:
        return .arrow
    }
}

@MainActor
internal final class LakeportNSFlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
internal final class LakeportNSClipHostView: NSView {
    let contentView = LakeportNSFlippedView()
    private let maskLayer = CAShapeLayer()
    var enclosingScrollIds: [UInt32] = []
    private var baseClipRect: CGRect = .zero
    private var baseContentFrame: CGRect = .zero
    private var baseWorld: CGAffineTransform = .identity
    private var baseOpacity: CGFloat = 1
    private var baseRadii: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    private var baseZOrder: Int = 0
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        contentView.wantsLayer = true
        addSubview(contentView)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0.01 else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let hit = super.hitTest(point)
        return (hit === self || hit === contentView) ? nil : hit
    }

    func apply(clipRect: CGRect, contentFrame: CGRect, world: CGAffineTransform,
               opacity: CGFloat, radii: (CGFloat, CGFloat, CGFloat, CGFloat),
               zOrder: Int, enclosingScrollIds: [UInt32] = []) {
        self.baseClipRect = clipRect
        self.baseContentFrame = contentFrame
        self.baseWorld = world
        self.baseOpacity = opacity
        self.baseRadii = radii
        self.baseZOrder = zOrder
        self.enclosingScrollIds = enclosingScrollIds
        applyGeometry(clipRect: clipRect, contentFrame: contentFrame, world: world,
                      opacity: opacity, radii: radii, zOrder: zOrder)
    }

    /// Shifts this overlay host in lockstep with a GPU CoreAnimation scroll transform
    /// while preserving its enclosing scroll container's clip rect.
    func applyScrollDelta(_ delta: CGPoint) {
        let shifted = baseContentFrame.offsetBy(dx: -delta.x, dy: -delta.y)
        applyGeometry(clipRect: baseClipRect, contentFrame: shifted, world: baseWorld,
                      opacity: baseOpacity, radii: baseRadii, zOrder: baseZOrder)
    }

    private func applyGeometry(clipRect: CGRect, contentFrame: CGRect, world: CGAffineTransform,
                               opacity: CGFloat, radii: (CGFloat, CGFloat, CGFloat, CGFloat), zOrder: Int) {
        let hasNonTranslation = abs(world.a - 1) > 1e-4 || abs(world.d - 1) > 1e-4 || abs(world.b) > 1e-4 || abs(world.c) > 1e-4
        let hostRect: CGRect
        if hasNonTranslation {
            hostRect = clipRect
        } else {
            let inter = clipRect.intersection(contentFrame)
            hostRect = inter.isNull ? .zero : inter
        }
        self.frame = hostRect
        self.alphaValue = opacity
        self.layer?.zPosition = CGFloat(zOrder)
        let localOrigin = CGPoint(x: contentFrame.minX - hostRect.minX, y: contentFrame.minY - hostRect.minY)
        contentView.frame = CGRect(origin: localOrigin, size: contentFrame.size)
        if hasNonTranslation {
            var linear = world
            linear.tx = 0
            linear.ty = 0
            contentView.layer?.setAffineTransform(linear)
        } else {
            contentView.layer?.setAffineTransform(.identity)
        }
        let hasRadii = radii.0 > 0.5 || radii.1 > 0.5 || radii.2 > 0.5 || radii.3 > 0.5
        if hasRadii {
            maskLayer.path = makeRoundedMaskPath(rect: contentView.bounds, radii: radii)
            contentView.layer?.mask = maskLayer
        } else {
            contentView.layer?.mask = nil
        }
    }
}

@MainActor
internal protocol LakeportNSTextControl: AnyObject {
    var nodeId: UInt32 { get }
    var isSyncing: Bool { get set }
    var compositionSeq: UInt32 { get set }
    var activeComposition: Bool { get set }
    var maxLength: Int? { get set }
    var isReadOnly: Bool { get set }
    var dataSubmit: String? { get set }
    var lastObservedText: String { get set }
}

@MainActor
internal final class LakeportNSTextField: NSTextField, LakeportNSTextControl {
    let nodeId: UInt32
    var isSyncing = false
    var compositionSeq: UInt32 = 0
    var activeComposition = false
    var maxLength: Int?
    var isReadOnly = false
    var dataSubmit: String?
    var lastObservedText = ""

    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.wraps = false
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

@MainActor
internal final class LakeportNSSecureTextField: NSSecureTextField, LakeportNSTextControl {
    let nodeId: UInt32
    var isSyncing = false
    var compositionSeq: UInt32 = 0
    var activeComposition = false
    var maxLength: Int?
    var isReadOnly = false
    var dataSubmit: String?
    var lastObservedText = ""

    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        wantsLayer = true
        usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.wraps = false
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

@MainActor
internal final class LakeportNSTextView: NSTextView, LakeportNSTextControl {
    let nodeId: UInt32
    var isSyncing = false
    var compositionSeq: UInt32 = 0
    var activeComposition = false
    var maxLength: Int?
    var isReadOnly = false
    var dataSubmit: String?
    var lastObservedText = ""
    var placeholderStringValue: String = ""
    var placeholderColor: NSColor = .placeholderTextColor
    var onFocusChanged: (@MainActor (Bool) -> Void)?

    init(nodeId: UInt32) {
        self.nodeId = nodeId
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        super.init(frame: .zero, textContainer: container)
        drawsBackground = false
        isRichText = false
        allowsUndo = true
        importsGraphics = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        textContainerInset = .zero
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChanged?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChanged?(false) }
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderStringValue.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: placeholderColor,
                .font: font ?? NSFont.systemFont(ofSize: 13)
            ]
            NSAttributedString(string: placeholderStringValue, attributes: attrs).draw(in: bounds)
        }
    }
}

@MainActor
internal final class LakeportNSButton: NSButton {
    let nodeId: UInt32
    init(nodeId: UInt32) {
        self.nodeId = nodeId
        super.init(frame: .zero)
        isBordered = false
        isTransparent = true
        title = ""
        focusRingType = .none
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
#endif
#endif
