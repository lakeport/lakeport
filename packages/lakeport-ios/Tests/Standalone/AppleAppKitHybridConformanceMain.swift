#if canImport(AppKit) && !canImport(UIKit)
import AppKit
import CoreGraphics
import Foundation
import QuartzCore
#if canImport(LakeportIOS)
import LakeportIOS
#endif

@MainActor
private final class ConformanceAppKitBadgeView: NSView {
    let instanceId: Int
    let label = NSTextField(labelWithString: "")

    init(instanceId: Int) {
        self.instanceId = instanceId
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemGreen.cgColor
        label.textColor = .white
        label.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: 4, dy: 4)
    }
}

@MainActor
private final class RecordingAppKitPresenter: NativePresentationHost {
    let surface: NativeAppKitSurface
    var latestFrame: NativeFrame?

    init(surface: NativeAppKitSurface) {
        self.surface = surface
    }

    var hasTransientInteraction: Bool {
        surface.hasTransientInteraction
    }

    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        let inner = try surface.prepare(frame: frame, events: events)
        return PreparedWrapper(frame: frame, inner: inner, onCommit: { [weak self] committed in
            self?.latestFrame = committed
        })
    }

    @MainActor
    private final class PreparedWrapper: NativePreparedPresentation {
        let frame: NativeFrame
        let inner: any NativePreparedPresentation
        let onCommit: @MainActor (NativeFrame) -> Void
        init(frame: NativeFrame, inner: any NativePreparedPresentation, onCommit: @escaping @MainActor (NativeFrame) -> Void) {
            self.frame = frame
            self.inner = inner
            self.onCommit = onCommit
        }
        func commit() {
            inner.commit()
            onCommit(frame)
        }
        func discard() {
            inner.discard()
        }
    }
}

@MainActor
private final class SuiteTracker {
    var failures: [String] = []
    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            print("PASS: \(message)")
        } else {
            print("FAIL: \(message)")
            failures.append(message)
        }
        fflush(stdout)
    }
}

@MainActor
private func pumpRunLoop(_ seconds: TimeInterval = 0.05) {
    _ = CFRunLoopRunInMode(.defaultMode, seconds, false)
}

@MainActor
private func findAllSubviews<T: NSView>(in root: NSView, ofType: T.Type) -> [T] {
    var result: [T] = []
    for sub in root.subviews {
        if let typed = sub as? T {
            result.append(typed)
        }
        result.append(contentsOf: findAllSubviews(in: sub, ofType: T.self))
    }
    return result
}

private func sampleLayerPixelRGB(layer: CALayer, width: Int, height: Int, x: Int, yFromTop: Int) -> (r: UInt8, g: UInt8, b: UInt8)? {
    guard width > 0, height > 0, x >= 0, x < width, yFromTop >= 0, yFromTop < height else { return nil }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }
    if layer.isGeometryFlipped {
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
    }
    layer.render(in: ctx)
    let offset = (yFromTop * width + x) * 4
    return (pixels[offset], pixels[offset + 1], pixels[offset + 2])
}

@MainActor
private func runSuite() throws {
    let args = CommandLine.arguments
    guard args.count >= 2 else {
        fputs("usage: AppleAppKitHybridConformance <path-to-bundle.lpcss>\n", stderr)
        exit(2)
    }
    let lpcssPath = args[1]
    let lpcssData = try Data(contentsOf: URL(fileURLWithPath: lpcssPath))
    let tracker = SuiteTracker()

    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    var faces: [NativeCoreTextFontFace] = []
    let interURL = URL(fileURLWithPath: lpcssPath).deletingLastPathComponent().appendingPathComponent("fonts/Inter-Regular.ttf")
    if let interData = try? Data(contentsOf: interURL) {
        faces.append(try NativeCoreTextFontFace(data: interData, aliases: ["Inter", "sans-serif"], weight: 400, italic: false))
    }
    let fonts = try NativeCoreTextFonts(faces: faces, includeSystemGenerics: true, fallbackFamily: "sans-serif")
    let backend = try fonts.backend()
    let provider = try NativeTextProvider(backend: backend)

    let registry = NativeAppleViewRegistry()
    var badgeCreateCount = 0
    var badgeUpdateCount = 0
    var lastBadgeAttrs: [String: String] = [:]
    var lastBadgeProps: [NativePropertyEntry] = []
    weak var firstBadgeRef: ConformanceAppKitBadgeView?

    registry.registerTyped(
        viewType: "lakeport.conformance.badge",
        factory: { _, _, props, attrs in
            badgeCreateCount += 1
            lastBadgeProps = props
            lastBadgeAttrs = attrs
            let v = ConformanceAppKitBadgeView(instanceId: badgeCreateCount)
            v.label.stringValue = "NV#\(badgeCreateCount) \(attrs["status"] ?? "")"
            v.setAccessibilityLabel("Conformance native badge #\(badgeCreateCount)")
            if firstBadgeRef == nil { firstBadgeRef = v }
            return v
        },
        updater: { view, props, attrs in
            badgeUpdateCount += 1
            lastBadgeProps = props
            lastBadgeAttrs = attrs
            if let badge = view as? ConformanceAppKitBadgeView {
                badge.label.stringValue = "NV#\(badge.instanceId) \(attrs["status"] ?? "")"
            }
        }
    )

    let initialViewport = NativeViewport(width: 520, height: 820, density: 2, fontScale: 1, dark: false)
    let surface = NativeAppKitSurface(viewport: initialViewport, text: backend, viewRegistry: registry)
    let presenter = RecordingAppKitPresenter(surface: surface)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 820),
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false
    )
    window.contentView = surface
    surface.frame = NSRect(x: 0, y: 0, width: 520, height: 820)
    window.orderBack(nil)

    let session = try NativeRuntimeSession(
        epoch: NativeEpoch(owner: 42, lifetime: 1, reload: 1),
        callbacks: provider.callbacks,
        viewport: initialViewport,
        stylesheet: lpcssData,
        presenter: presenter
    )
    surface.session = session
    try session.start()
    pumpRunLoop(0.1)

    func currentFrame() throws -> NativeFrame {
        guard let f = presenter.latestFrame else {
            throw NativeRuntimeClient.Failure("no published frame")
        }
        return f
    }

    // 1. Verify initial Lean frame + <native-view> mount + props + fallback suppression
    let initialFrame = try currentFrame()
    let initialTexts = initialFrame.texts.joined(separator: " | ")
    tracker.check(initialTexts.contains("LAKEPORT HYBRID CONFORMANCE"), "initial compiled-Lean title present")
    tracker.check(initialTexts.contains("N=|PL=0|L=LOCKED-42|B=|C=0|E=0|F=0|SC=0|DH=0"), "initial compiled-Lean status line exact")
    tracker.check(badgeCreateCount == 1, "native-view created exactly once (got \(badgeCreateCount))")
    tracker.check(firstBadgeRef?.superview != nil, "native-view mounted in AppKit hierarchy")
    tracker.check(lastBadgeAttrs["status"] == "clicks=0;enter=0;scroll=0", "native-view string prop 'status' decoded from compiled Lean (got \(String(describing: lastBadgeAttrs["status"])))")
    tracker.check(lastBadgeAttrs["ready"] == "true", "native-view bool prop 'ready' decoded from compiled Lean (got \(String(describing: lastBadgeAttrs["ready"])))")
    tracker.check(lastBadgeProps.contains(NativePropertyEntry(key: "status", value: .string("clicks=0;enter=0;scroll=0"))) &&
                  lastBadgeProps.contains(NativePropertyEntry(key: "ready", value: .bool(true))),
                  "native-view typed NativePropertyEntry list preserves exact structured values (got \(lastBadgeProps))")

    let nativeNode = initialFrame.allNodes.first(where: { $0.nativeViewType == "lakeport.conformance.badge" })
    tracker.check(nativeNode?.isNativeMounted == true, "native-view reports native_mounted=true (fallback suppressed, id=\(String(describing: nativeNode?.id)), upd=\(badgeUpdateCount))")

    // 2. Verify bitmap orientation (no vertical flip) at initial size AND when view height > image height
    if let hostLayer = surface.layer {
        let flippedContents = hostLayer.contentsAreFlipped()
        if let topPx = sampleLayerPixelRGB(layer: hostLayer, width: 520, height: 820, x: 10, yFromTop: 10),
           let botPx = sampleLayerPixelRGB(layer: hostLayer, width: 520, height: 820, x: 10, yFromTop: 810) {
            tracker.check(Int(topPx.b) > Int(topPx.r) + 100, "top banner is blue at y=10 (no vertical flip, contentsAreFlipped=\(flippedContents)), topRgb=\(topPx) botRgb=\(botPx)")
        } else {
            tracker.check(false, "could not sample top banner pixel")
        }
        // Test mismatched frame height (simulating transient resize frame taller than backing bitmap)
        surface.frame = NSRect(x: 0, y: 0, width: 520, height: 920)
        if let topMismatchPx = sampleLayerPixelRGB(layer: hostLayer, width: 520, height: 920, x: 10, yFromTop: 10),
           let botMismatchPx = sampleLayerPixelRGB(layer: hostLayer, width: 520, height: 920, x: 10, yFromTop: 910) {
            tracker.check(Int(topMismatchPx.b) > Int(topMismatchPx.r) + 100, "top banner stays anchored at top (y=10) when view height > bitmap height, topRgb=\(topMismatchPx) botRgb=\(botMismatchPx)")
        } else {
            tracker.check(false, "could not sample mismatched-height top pixel")
        }
        surface.frame = NSRect(x: 0, y: 0, width: 520, height: 820)
    } else {
        tracker.check(false, "surface has backing CALayer")
    }

    // 3. Locate native AppKit controls & verify hit-test occlusion (stacked controls must NOT occlude each other!)
    let allTextFields = findAllSubviews(in: surface, ofType: NSTextField.self)
        .filter { $0.superview !== firstBadgeRef }
    let allTextViews = findAllSubviews(in: surface, ofType: NSTextView.self)
    let allButtons = findAllSubviews(in: surface, ofType: NSButton.self)

    let nameField = allTextFields.first(where: { $0.accessibilityLabel() == "Display name" })
    let passField = allTextFields.first(where: { $0.accessibilityLabel() == "Passcode" })
    let lockedField = allTextFields.first(where: { $0.accessibilityLabel() == "Locked code" })
    let notesView = allTextViews.first(where: { $0.accessibilityLabel() == "Bio notes" })
    let incBtn = allButtons.first(where: { $0.accessibilityLabel() == "Increment counter" })
    let disabledBtn = allButtons.first(where: { $0.accessibilityLabel() == "Disabled action" })
    let resetBtn = allButtons.first(where: { $0.accessibilityLabel() == "Reset" })
    let scrollBtn = allButtons.first(where: { $0.accessibilityLabel() == "Scroll bottom action" })

    tracker.check(nameField != nil, "Display name NSTextField mounted")
    tracker.check(passField != nil && (passField is NSSecureTextField), "Passcode mounted as NSSecureTextField")
    tracker.check(lockedField != nil, "Locked code NSTextField mounted")
    tracker.check(lockedField?.isEditable == false, "Locked code (compiled-Lean readOnly=true) has isEditable == false")
    tracker.check(notesView != nil, "Bio notes NSTextView mounted")
    tracker.check(incBtn != nil && incBtn?.isEnabled == true, "Increment counter NSButton mounted & enabled (found labels: \(allButtons.map { $0.accessibilityLabel() ?? "<nil>" }))")
    tracker.check(disabledBtn != nil && disabledBtn?.isEnabled == false, "Disabled action NSButton mounted & disabled")
    tracker.check(resetBtn != nil, "Reset NSButton mounted")
    tracker.check(scrollBtn != nil, "Scroll bottom action NSButton mounted")

    func centerInSurfaceSuperview(_ view: NSView) -> NSPoint {
        let localCenter = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        if let sv = surface.superview {
            return sv.convert(localCenter, from: view)
        }
        return surface.convert(localCenter, from: view)
    }

    if let nf = nameField {
        let hit = surface.hitTest(centerInSurfaceSuperview(nf))
        tracker.check(hit === nf || hit?.isDescendant(of: nf) == true, "hitTest(nameField) reaches Display name without occlusion (got \(String(describing: hit)))")
    }
    if let pf = passField {
        let hit = surface.hitTest(centerInSurfaceSuperview(pf))
        tracker.check(hit === pf || hit?.isDescendant(of: pf) == true, "hitTest(passField) reaches Passcode without occlusion (got \(String(describing: hit)))")
    }
    if let lf = lockedField {
        let hit = surface.hitTest(centerInSurfaceSuperview(lf))
        tracker.check(hit === lf || hit?.isDescendant(of: lf) == true, "hitTest(lockedField) reaches Locked code without occlusion (got \(String(describing: hit)))")
    }
    if let nv = notesView {
        let hit = surface.hitTest(centerInSurfaceSuperview(nv))
        tracker.check(hit === nv || hit?.isDescendant(of: nv) == true, "hitTest(notesView) reaches Bio notes without occlusion (got \(String(describing: hit)))")
    }
    if let ib = incBtn {
        let hit = surface.hitTest(centerInSurfaceSuperview(ib))
        tracker.check(hit === ib || hit?.isDescendant(of: ib) == true, "hitTest(incBtn) reaches Increment counter without occlusion (got \(String(describing: hit)))")
    }
    if let badge = firstBadgeRef {
        let hit = surface.hitTest(centerInSurfaceSuperview(badge))
        tracker.check(hit === badge || hit?.isDescendant(of: badge) == true, "hitTest(nativeBadge) reaches mounted NSView without occlusion (got \(String(describing: hit)))")
    }

    // 4. Interactive typing, validation error, Enter key, password, multiline, button click, disabled click
    if let nf = nameField {
        func rectInSurface(_ view: NSView) -> CGRect {
            surface.convert(view.bounds, from: view)
        }
        let nameBeforeRect = rectInSurface(nf)
        let passBeforeRect = passField.map(rectInSurface)
        let nameNodeBefore = initialFrame.allNodes.first(where: { $0.attribute("id") == "name-input" })
        let passNodeBefore = initialFrame.allNodes.first(where: { $0.attribute("id") == "pass-input" })
        tracker.check(nameNodeBefore != nil && abs(CGFloat(nameNodeBefore!.height - nameNodeBefore!.errorHeight) - 36.0) <= 1.0 &&
                      abs(nameBeforeRect.height - 22.0) <= 1.5,
                      "Display name initial border-box height matches CSS height:36px and AppKit contentFrame is 22px (nodeH=\(String(describing: nameNodeBefore?.height)) contentH=\(nameBeforeRect.height))")

        window.makeFirstResponder(nf)
        surface.controlTextDidBeginEditing(Notification(name: NSControl.textDidBeginEditingNotification, object: nf))
        nf.stringValue = "bad"
        surface.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: nf))
        pumpRunLoop(0.05)

        let badFrame = try currentFrame()
        let badTexts = badFrame.texts.joined(separator: " | ")
        tracker.check(badTexts.contains("N=bad|"), "typing 'bad' updates compiled-Lean state")
        let errLabel = findAllSubviews(in: surface, ofType: NSTextField.self)
            .first(where: { $0.stringValue == "Name cannot be bad" })
        tracker.check(errLabel != nil, "dynamic validation error label 'Name cannot be bad' rendered")

        let nameBadRect = rectInSurface(nf)
        let nameNodeBad = badFrame.allNodes.first(where: { $0.attribute("id") == "name-input" })
        let passNodeBad = badFrame.allNodes.first(where: { $0.attribute("id") == "pass-input" })
        let nameBadBoxH = nameNodeBad.map { CGFloat($0.height - $0.errorHeight) } ?? -1
        let nameBadErrH = nameNodeBad.map { CGFloat($0.errorHeight) } ?? 0
        tracker.check(abs(nameBadBoxH - 36.0) <= 1.0 && abs(nameBadRect.height - nameBeforeRect.height) <= 1.0 && nameBadErrH >= 14.0,
                      "Display name border-box stays 36px and contentFrame stays 22px while C reserves errorHeight (boxH=\(nameBadBoxH) errH=\(nameBadErrH) contentBefore=\(nameBeforeRect.height) contentBad=\(nameBadRect.height))")
        if let el = errLabel, let pf = passField, let pb = passBeforeRect,
           let nb = nameNodeBad, let pnb = passNodeBefore, let pbad = passNodeBad {
            let errRect = rectInSurface(el)
            let passBadRect = rectInSurface(pf)
            let passShift = passBadRect.minY - pb.minY
            let passNodeShift = CGFloat(pbad.y - pnb.y)
            let nameBoxMaxY = CGFloat(nb.y + nb.height - nb.errorHeight)
            let passBoxMinY = CGFloat(pbad.y)
            tracker.check(passShift >= 14.0 && abs(passNodeShift - nameBadErrH) <= 1.0,
                          "Passcode shifts down in flow by C-reserved errorHeight (nodeBeforeY=\(pnb.y) nodeBadY=\(pbad.y) nodeShift=\(passNodeShift) viewShift=\(passShift) errH=\(nameBadErrH))")
            tracker.check(errRect.minY >= nameBoxMaxY + 2.0 && errRect.maxY <= passBoxMinY - 2.0,
                          "Validation error label fits strictly between Display name border-box bottom and Passcode border-box top with zero overlap (nameBoxMaxY=\(nameBoxMaxY) err=[\(errRect.minY),\(errRect.maxY)] passBoxMinY=\(passBoxMinY))")
            let errHit = surface.hitTest(centerInSurfaceSuperview(el))
            tracker.check(errHit !== el && errHit !== nf && errHit?.isDescendant(of: nf) != true,
                          "hitTest over validation error row passes through without hitting error label or Display name (got \(String(describing: errHit)))")
            let passBadHit = surface.hitTest(centerInSurfaceSuperview(pf))
            tracker.check(passBadHit === pf || passBadHit?.isDescendant(of: pf) == true,
                          "hitTest(passField) still reaches Passcode at its shifted-down position (got \(String(describing: passBadHit)))")

            // Narrow-viewport wrapped multi-line error reservation check while error is active
            let narrowVp = NativeViewport(width: 120, height: 820, density: 2, fontScale: 1, dark: false)
            surface.frame = NSRect(x: 0, y: 0, width: 120, height: 820)
            try surface.replaceViewport(narrowVp)
            pumpRunLoop(0.05)
            let wrappedFrame = try currentFrame()
            let nameNodeWrap = wrappedFrame.allNodes.first(where: { $0.attribute("id") == "name-input" })
            let passNodeWrap = wrappedFrame.allNodes.first(where: { $0.attribute("id") == "pass-input" })
            let wrapErrLabel = findAllSubviews(in: surface, ofType: NSTextField.self)
                .first(where: { $0.stringValue == "Name cannot be bad" })
            let wrapBoxH = nameNodeWrap.map { CGFloat($0.height - $0.errorHeight) } ?? -1
            let wrapErrH = nameNodeWrap.map { CGFloat($0.errorHeight) } ?? 0
            let wrapErrRect = wrapErrLabel.map(rectInSurface)
            let wrapPassBoxMinY = passNodeWrap.map { CGFloat($0.y) } ?? -1
            tracker.check(wrapErrH > nameBadErrH + 8.0 && abs(wrapBoxH - 36.0) <= 1.0 &&
                          wrapErrRect != nil && wrapErrRect!.maxY <= wrapPassBoxMinY - 2.0,
                          "Narrow-width wrapped validation error expands errorHeight while keeping 36px box and clearing Passcode border-box (singleErrH=\(nameBadErrH) wrapErrH=\(wrapErrH) wrapBoxH=\(wrapBoxH) wrapErr=\(String(describing: wrapErrRect)) passBoxMinY=\(wrapPassBoxMinY))")
            surface.frame = NSRect(x: 0, y: 0, width: 520, height: 820)
            try surface.replaceViewport(initialViewport)
            pumpRunLoop(0.05)
        }

        nf.stringValue = "Alice"
        surface.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: nf))
        pumpRunLoop(0.05)

        let clearFrame = try currentFrame()
        let nameNodeClear = clearFrame.allNodes.first(where: { $0.attribute("id") == "name-input" })
        let passNodeClear = clearFrame.allNodes.first(where: { $0.attribute("id") == "pass-input" })
        let errLabelCleared = !findAllSubviews(in: surface, ofType: NSTextField.self)
            .contains(where: { $0.stringValue == "Name cannot be bad" })
        tracker.check(errLabelCleared, "validation error label cleared when valid text entered")
        if let pf = passField, let pb = passBeforeRect, let pnb = passNodeBefore, let pnc = passNodeClear, let nnc = nameNodeClear {
            let nameClearRect = rectInSurface(nf)
            let passClearRect = rectInSurface(pf)
            tracker.check(abs(CGFloat(nnc.height) - 36.0) <= 1.0 && abs(CGFloat(nnc.errorHeight)) <= 0.5 &&
                          abs(CGFloat(pnc.y - pnb.y)) <= 1.0 &&
                          abs(nameClearRect.height - nameBeforeRect.height) <= 1.0 && abs(passClearRect.minY - pb.minY) <= 1.0,
                          "Display name height and Passcode Y snap back cleanly when error clears (nodeH=\(nnc.height) errH=\(nnc.errorHeight) nodePassY=\(pnc.y) contentH=\(nameClearRect.height) passBeforeY=\(pb.minY) passClearY=\(passClearRect.minY))")
        }

        let editor = (nf.currentEditor() as? NSTextView) ?? NSTextView()
        let enterHandled = surface.control(nf, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        tracker.check(enterHandled, "Enter key handled via control(_:textView:doCommandBy:)")
        pumpRunLoop(0.05)
    }

    if let lf = lockedField {
        lf.stringValue = "TAMPERED"
        surface.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: lf))
        pumpRunLoop(0.05)
        tracker.check(lf.stringValue == "LOCKED-42", "AppKit readOnly controlTextDidChange reverts mutation to 'LOCKED-42' (got \(lf.stringValue))")
    }

    if let pf = passField {
        pf.stringValue = "s3cr3t!"
        surface.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: pf))
        pumpRunLoop(0.05)
    }

    if let nv = notesView {
        window.makeFirstResponder(nv)
        nv.string = "Line 1\nLine 2"
        surface.textDidChange(Notification(name: NSText.didChangeNotification, object: nv))
        pumpRunLoop(0.05)
    }

    if let ib = incBtn {
        ib.performClick(nil)
        pumpRunLoop(0.05)
    }
    if let db = disabledBtn {
        db.performClick(nil)
        pumpRunLoop(0.05)
    }

    let postEditFrame = try currentFrame()
    let postEditTexts = postEditFrame.texts.joined(separator: " | ")
    tracker.check(postEditTexts.contains("N=Alice|PL=7|L=LOCKED-42|B=Line 1\nLine 2|C=1|E=1|"), "compiled-Lean state reflects name, password len, locked, multiline notes, click, enter (got: \(postEditTexts))")
    tracker.check(!postEditTexts.contains("s3cr3t!"), "password plaintext not leaked into status line")
    tracker.check(postEditTexts.contains("DH=0"), "disabled button click refused (DH=0)")
    tracker.check(lastBadgeAttrs["status"] == "clicks=1;enter=1;scroll=0", "native-view prop updated after Lean commit (got \(String(describing: lastBadgeAttrs["status"])))")
    tracker.check(badgeCreateCount == 1 && badgeUpdateCount >= 1, "native-view reused (create=\(badgeCreateCount), update=\(badgeUpdateCount))")

    // 5. Selection preservation & real NSTextInputClient IME composition on NSTextView
    if let nv = notesView {
        let savedRange = NSRange(location: 2, length: 4)
        nv.setSelectedRange(savedRange)
        incBtn?.performClick(nil)
        pumpRunLoop(0.05)
        tracker.check(nv.selectedRange() == savedRange, "NSTextView selection preserved across Lean frame update (got \(nv.selectedRange()))")

        nv.setMarkedText("かん", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: nv.string.utf16.count, length: 0))
        surface.textDidChange(Notification(name: NSText.didChangeNotification, object: nv))
        tracker.check(nv.hasMarkedText() && surface.hasTransientInteraction, "active NSTextInputClient marked text gates hasTransientInteraction == true")

        nv.insertText("漢", replacementRange: nv.markedRange())
        nv.unmarkText()
        surface.textDidChange(Notification(name: NSText.didChangeNotification, object: nv))
        pumpRunLoop(0.05)
        tracker.check(!nv.hasMarkedText() && !surface.hasTransientInteraction, "committed IME composition clears hasTransientInteraction == false")
        let imeFrame = try currentFrame()
        tracker.check(imeFrame.texts.joined(separator: " ").contains("漢"), "committed IME kanji text reached compiled-Lean state")
    }

    // 6. Same-epoch resize preserving <native-view> identity (doc 259 fix!)
    let badgeIdBeforeResize = firstBadgeRef.map { ObjectIdentifier($0) }
    let resizeVp1 = NativeViewport(width: 680, height: 760, density: 2, fontScale: 1, dark: false)
    surface.frame = NSRect(x: 0, y: 0, width: 680, height: 760)
    try surface.replaceViewport(resizeVp1)
    pumpRunLoop(0.05)
    let resizeVp2 = NativeViewport(width: 440, height: 860, density: 2, fontScale: 1, dark: true)
    surface.frame = NSRect(x: 0, y: 0, width: 440, height: 860)
    try surface.replaceViewport(resizeVp2)
    pumpRunLoop(0.05)
    let badgeIdAfterResize = firstBadgeRef.map { ObjectIdentifier($0) }
    tracker.check(badgeCreateCount == 1 && badgeIdBeforeResize != nil && badgeIdBeforeResize == badgeIdAfterResize && firstBadgeRef?.superview != nil,
                  "same-epoch replaceViewport x2 preserved exact mounted NSView identity (createCount=\(badgeCreateCount))")
    surface.frame = NSRect(x: 0, y: 0, width: 520, height: 820)
    try surface.replaceViewport(initialViewport)
    pumpRunLoop(0.05)

    // 7. Scroll container + overlay shift + bottom scroll button click
    let preScrollFrame = try currentFrame()
    let scrollContainer = preScrollFrame.allNodes.first(where: { $0.attribute("id") == "scroll-box" })
        ?? preScrollFrame.allNodes.first(where: { $0.userScrollY && $0.scrollHeight > $0.height + 10 })
    tracker.check(scrollContainer != nil && (scrollContainer?.scrollHeight ?? 0) > (scrollContainer?.height ?? 0) + 10,
                  "scroll container detected with vertical overflow (h=\(scrollContainer?.height ?? 0), scrollH=\(scrollContainer?.scrollHeight ?? 0))")
    if let sc = scrollContainer {
        let maxY = max(0, sc.scrollHeight - sc.height)
        _ = session.setScroll(nodeId: sc.id, x: 0, y: maxY)
        try session.relayoutInteraction()
        pumpRunLoop(0.05)
        let scrolledFrame = try currentFrame()
        let updatedSc = scrolledFrame.node(sc.id)
        tracker.check((updatedSc?.scrollOffsetY ?? 0) > 20, "scroll container offset advanced to \(updatedSc?.scrollOffsetY ?? 0)")
        if let sb = scrollBtn {
            let hit = surface.hitTest(centerInSurfaceSuperview(sb))
            tracker.check(hit === sb || hit?.isDescendant(of: sb) == true, "scrolled bottom button is hit-testable inside clip rect (got \(String(describing: hit)))")
            sb.performClick(nil)
            pumpRunLoop(0.05)
            let afterScrollClick = try currentFrame().texts.joined(separator: " | ")
            tracker.check(afterScrollClick.contains("SC=1|"), "tapping scrolled bottom button updates compiled-Lean state (SC=1)")
        }
    }

    // 8. NSAccessibility tree semantics (node presence + roles + labels; explicitly NOT VoiceOver screen-reader usability)
    let axChildren = surface.accessibilityChildren() ?? []
    tracker.check(!axChildren.isEmpty, "NSAccessibility children populated (\(axChildren.count) elements)")
    let axElements = axChildren.compactMap { $0 as? NSAccessibilityElement }
    let matchingHeadings = axElements.filter {
        $0.accessibilityLabel() == "LAKEPORT HYBRID CONFORMANCE"
    }
    tracker.check(matchingHeadings.count == 1, "heading 'LAKEPORT HYBRID CONFORMANCE' appears exactly once without duplicate reads (count=\(matchingHeadings.count))")
    let axHeading = matchingHeadings.first
    tracker.check(axHeading?.accessibilitySubrole()?.rawValue == "AXHeading",
                  "heading has AXHeading subrole (got \(String(describing: axHeading?.accessibilitySubrole()?.rawValue)))")
    let passiveStaticTexts = axElements.filter { $0.accessibilityRole() == .staticText }
    tracker.check(!passiveStaticTexts.isEmpty && passiveStaticTexts.allSatisfy { $0.isAccessibilityEnabled() },
                  "all passive AXStaticText/AXHeading elements remain enabled (count=\(passiveStaticTexts.count))")
    let axButtonLabels = axChildren.compactMap { ($0 as? NSButton)?.accessibilityLabel() }
    tracker.check(axButtonLabels.contains("Increment counter") && axButtonLabels.contains("Disabled action") && axButtonLabels.contains("Scroll bottom action"),
                  "NSButton accessibility labels match visible button text (got \(axButtonLabels))")

    try session.close()
    window.close()

    if tracker.failures.isEmpty {
        print("ALL_APPKIT_CONFORMANCE_CHECKS_PASSED")
    } else {
        fputs("APPKIT_CONFORMANCE_FAILURES (\(tracker.failures.count)):\n" + tracker.failures.joined(separator: "\n") + "\n", stderr)
        exit(1)
    }
}

@main
@MainActor
enum AppleAppKitHybridConformanceEntry {
    static func main() throws {
        try runSuite()
    }
}
#endif
