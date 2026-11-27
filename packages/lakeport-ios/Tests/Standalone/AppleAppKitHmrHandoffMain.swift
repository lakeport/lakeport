#if canImport(AppKit) && !canImport(UIKit)
import AppKit
import CLakeportLP2
import CoreText
import CryptoKit
import Darwin
import Foundation
import LakeportIOS
import MachO

@MainActor
private final class BadgeProbeTracker {
    var createCount = 0
    var updateCount = 0
    var deinitCount = 0
    var createdNodeIds: [UInt32] = []
    var lastProperties: [NativePropertyEntry] = []
    var lastAttributes: [String: String] = [:]
}

private final class BadgeProbeNSView: NSView {
    let tracker: BadgeProbeTracker
    init(tracker: BadgeProbeTracker) {
        self.tracker = tracker
        super.init(frame: .zero)
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    deinit {
        let tracker = self.tracker
        if Thread.isMainThread {
            MainActor.assumeIsolated { tracker.deinitCount += 1 }
        } else {
            Task { @MainActor in tracker.deinitCount += 1 }
        }
    }
}

private func drainMainRunLoop(seconds: TimeInterval = 0.03) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

@MainActor
private func findSubviews<T: NSView>(in root: NSView, of type: T.Type) -> [T] {
    var out: [T] = []
    for sub in root.subviews {
        if let hit = sub as? T { out.append(hit) }
        out.append(contentsOf: findSubviews(in: sub, of: type))
    }
    return out
}

private func makeSignedManifest(
    kind: AppleHmrManifest.Kind,
    sequence: UInt64,
    nonce: String,
    issuedAt: Int64,
    stylePath: String = "styles/app.lpcss",
    styleData: Data,
    modulePath: String? = nil,
    moduleData: Data? = nil,
    baseModuleSha256: String? = nil,
    privateKey: P256.Signing.PrivateKey,
    hmacKeyHex: String
) throws -> Data {
    let styleSha = AppleHmrVerifier.sha256Hex(styleData)
    let modSha = moduleData.map { AppleHmrVerifier.sha256Hex($0) }
    let fields: [String] = [
        "lakeport.native-dev/1",
        NativeAppConfiguration.Platform.macos.rawValue,
        kind.rawValue,
        String(sequence),
        nonce,
        String(issuedAt),
        "5", "3", "2",
        stylePath,
        styleSha,
        modulePath ?? "",
        modSha ?? "",
        (baseModuleSha256 ?? "").lowercased()
    ]
    let canonical = Data(fields.joined(separator: "\n").utf8)
    let (ecdsaB64, hmacHex) = try AppleHmrVerifier.signCanonicalPayload(
        canonical,
        privateKey: privateKey,
        hmacKeyHex: hmacKeyHex
    )
    var obj: [String: Any] = [
        "schema": "lakeport.native-dev/1",
        "platform": "macos",
        "kind": kind.rawValue,
        "sequence": sequence,
        "nonce": nonce,
        "issuedAtEpochSeconds": issuedAt,
        "runtimeAbi": 5,
        "wireSchema": 3,
        "moduleAbi": 2,
        "stylePath": stylePath,
        "styleSha256": styleSha,
        "ecdsaSignature": ecdsaB64,
        "hmacSha256": hmacHex!
    ]
    if let modulePath { obj["modulePath"] = modulePath }
    if let modSha { obj["moduleSha256"] = modSha }
    if let baseModuleSha256 { obj["baseModuleSha256"] = baseModuleSha256 }
    return try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
}

@main
@MainActor
struct AppleAppKitHmrHandoffMain {
    static func main() throws {
        // Args:
        //  1: gen1.dylib (base=10, noCommit, zoom="10", tag="gen1")
        //  2: gen2_shift20.dylib (base=30, noCommit, zoom="20", tag="gen2")
        //  3: gen3_shift50_commit.dylib (base=60, commit, zoom="35", tag="gen3")
        //  4: gen4_ime_flush.dylib (base=80, commit, zoom="45", tag="gen4")
        //  5: bad_rm_nv.dylib (NV_MODE=1)
        //  6: bad_vt_nv.dylib (NV_MODE=2)
        //  7: bad_dup_nv.dylib (NV_MODE=3)
        //  8: bad_unkey_nv.dylib (NV_MODE=4)
        //  9: bad_rm_draft.dylib (DRAFT_VARIANT=1)
        // 10: bad_type_draft.dylib (DRAFT_VARIANT=2)
        // 11: bad_multi_draft.dylib (DRAFT_VARIANT=3)
        // 12: bad_dis_draft.dylib (DRAFT_VARIANT=4)
        // 13: bad_ro_draft.dylib (DRAFT_VARIANT=5)
        // 14: bad_wipe_draft.dylib (INPUT_STEP=2)
        // 15: unkey_draft_live.dylib (DRAFT_VARIANT=6)
        // 16: styleA.lpcss
        // 17: styleB.lpcss
        // 18: stageDir (disk-backed staging directory)
        precondition(CommandLine.arguments.count == 19, "expected 18 arguments, got \(CommandLine.arguments.count - 1)")
        let args = CommandLine.arguments
        let gen1URL = URL(fileURLWithPath: args[1])
        let gen2URL = URL(fileURLWithPath: args[2])
        let gen3URL = URL(fileURLWithPath: args[3])
        let gen4URL = URL(fileURLWithPath: args[4])
        let badRmNvURL = URL(fileURLWithPath: args[5])
        let badVtNvURL = URL(fileURLWithPath: args[6])
        let badDupNvURL = URL(fileURLWithPath: args[7])
        let badUnkeyNvURL = URL(fileURLWithPath: args[8])
        let badRmDraftURL = URL(fileURLWithPath: args[9])
        let badTypeDraftURL = URL(fileURLWithPath: args[10])
        let badMultiDraftURL = URL(fileURLWithPath: args[11])
        let badDisDraftURL = URL(fileURLWithPath: args[12])
        let badRoDraftURL = URL(fileURLWithPath: args[13])
        let badWipeDraftURL = URL(fileURLWithPath: args[14])
        let unkeyDraftLiveURL = URL(fileURLWithPath: args[15])
        let styleA = try Data(contentsOf: URL(fileURLWithPath: args[16]))
        let styleB = try Data(contentsOf: URL(fileURLWithPath: args[17]))
        let stageDir = URL(fileURLWithPath: args[18], isDirectory: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let viewport = NativeViewport(width: 900, height: 700, density: 2.0, fontScale: 1.0)
        let textBackend = try NativeCoreTextBackend { req in
            CTFontCreateWithName("Helvetica" as CFString, max(req.size, 1), nil)
        }
        let textProvider = try NativeTextProvider(backend: textBackend)
        let tracker = BadgeProbeTracker()
        let registry = NativeAppleViewRegistry()
        registry.registerTyped(
            viewType: "lakeport.test.badge",
            factory: { nodeId, _, props, attrs in
                tracker.createCount += 1
                tracker.createdNodeIds.append(nodeId)
                tracker.lastProperties = props
                tracker.lastAttributes = attrs
                return BadgeProbeNSView(tracker: tracker)
            },
            updater: { view, props, attrs in
                precondition(view is BadgeProbeNSView)
                tracker.updateCount += 1
                tracker.lastProperties = props
                tracker.lastAttributes = attrs
            }
        )

        weak var weakBadge: BadgeProbeNSView?
        try autoreleasepool {
        let surface = NativeAppKitSurface(viewport: viewport, text: textBackend, viewRegistry: registry)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.makeKeyAndOrderFront(nil as Any?)

        let session = try NativeRuntimeSession(
            epoch: .init(owner: 77, lifetime: 1, reload: 1),
            callbacks: textProvider.callbacks,
            viewport: viewport,
            stylesheet: styleA,
            presenter: surface,
            initialModule: gen1URL,
            motion: .atRest,
            sampleTime: { 0 }
        )
        surface.session = session
        try session.start()
        drainMainRunLoop()

        // Verify Generation 1 mounted <native-view> (#main-map at nodeId 14) and suppressed fallback.
        let badgeIdentity: ObjectIdentifier = {
            let badges = findSubviews(in: surface, of: BadgeProbeNSView.self)
            precondition(badges.count == 1, "expected 1 mounted BadgeProbeNSView, got \(badges.count)")
            weakBadge = badges[0]
            return ObjectIdentifier(badges[0])
        }()
        precondition(tracker.createCount == 1 && tracker.deinitCount == 0)
        precondition(session.frame?.node(14)?.isNativeMounted == true, "expected gen1 native-view node 14 isNativeMounted == true")
        precondition(tracker.lastAttributes["tag"] == "gen1" && tracker.lastAttributes["zoom"] == "10")

        // Click button (#inc-btn at nodeId 18) twice so committed counter == 2 before HMR.
        let buttonsGen1 = findSubviews(in: surface, of: NSButton.self)
        precondition(buttonsGen1.count == 1)
        buttonsGen1[0].performClick(nil as Any?)
        buttonsGen1[0].performClick(nil as Any?)
        precondition(session.frame!.texts.contains { $0.contains("STATUS:gen1|C=2|") })

        // Enter half-typed noCommit drafts in single-line (#draft-input=13), multiline (#notes-input=15), and password (#secret-input=17)!
        let allFieldsGen1 = findSubviews(in: surface, of: NSTextField.self).filter { $0.isEditable }
        let singleFieldsGen1 = allFieldsGen1.filter { !($0 is NSSecureTextField) }
        let secureFieldsGen1 = allFieldsGen1.compactMap { $0 as? NSSecureTextField }
        let textViewsGen1 = findSubviews(in: surface, of: NSTextView.self).filter { $0.window != nil && !($0.superview?.superview is NSTextField) }
        precondition(singleFieldsGen1.count == 1 && secureFieldsGen1.count == 1 && textViewsGen1.count >= 1)

        let draftField = singleFieldsGen1[0]
        let secretField = secureFieldsGen1[0]
        let notesView = textViewsGen1[0]
        let draftFieldId = ObjectIdentifier(draftField)
        let secretFieldId = ObjectIdentifier(secretField)
        let notesViewId = ObjectIdentifier(notesView)

        let draftText = "Héllo 東京 🚀 draft"
        // UTF-16 indices in "Héllo 東京 🚀 draft":
        // "Héllo " = 6 UTF-16 units; "東京 " = 3 UTF-16 units; "🚀" = 2 UTF-16 units (surrogate pair) -> (6, 5) selects "東京 🚀"!
        let draftSel = NSRange(location: 6, length: 5)

        let notesText = "Line 1 αβγ\nLine 2 🚀\nLine 3 uncommitted"
        // "Line 1 αβγ\n" = 11 UTF-16 units; "Line 2 🚀" = 9 UTF-16 units -> (11, 9) selects "Line 2 🚀"!
        let notesSel = NSRange(location: 11, length: 9)

        let secretText = "p@ss🔑99"

        // Type into notesView first and set its non-collapsed selection.
        precondition(window.makeFirstResponder(notesView))
        notesView.string = notesText
        notesView.didChangeText()
        notesView.setSelectedRange(notesSel)

        // Type into secretField.
        precondition(window.makeFirstResponder(secretField))
        secretField.stringValue = secretText
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: secretField)

        // Focus draftField, type half-typed draft, and select "東京 🚀" across surrogate pair.
        precondition(window.makeFirstResponder(draftField))
        draftField.stringValue = draftText
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: draftField)
        let editorGen1 = draftField.currentEditor() as! NSTextView
        editorGen1.setSelectedRange(draftSel)

        // Confirm gen1 kept drafts uncommitted (STATUS still shows D=|N=|SL=0).
        precondition(session.frame!.texts.contains { $0.contains("STATUS:gen1|C=2|D=|N=|SL=0") },
                     "expected gen1 noCommit drafts to remain uncommitted in Lean state")

        // === GATE 1 & 2A: Explicit prepareReplacement / commit(PreparedReplacement) into Gen 2 (+20 nodeId shift, noCommit) ===
        let prep2 = try session.prepareReplacement(moduleURL: gen2URL, stylesheet: styleB)
        // Before commit, live session is still reload 1!
        precondition(session.epoch.reload == 1)
        try session.commit(prep2)
        drainMainRunLoop()

        precondition(session.epoch.reload == 2, "expected reload == 2")
        // Domain counter migrated (2 + 10 = 12) while drafts stayed uncommitted in Gen 2's noCommit state AND survived in mirror + AppKit controls!
        precondition(session.frame!.texts.contains { $0.contains("STATUS:gen2|C=12|D=|N=|SL=0") },
                     "unexpected gen2 status: \(session.frame!.texts)")
        // <native-view> rebound from node 14 -> 34 with ZERO recreation, ZERO deinit, fallback suppressed on Frame 0, and updated props!
        do {
            let badgesGen2 = findSubviews(in: surface, of: BadgeProbeNSView.self)
            precondition(badgesGen2.count == 1 && ObjectIdentifier(badgesGen2[0]) == badgeIdentity,
                         "BadgeProbeNSView must be preserved in-place across gen1->gen2")
        }
        precondition(tracker.createCount == 1 && tracker.deinitCount == 0 && tracker.updateCount >= 1,
                     "expected create=1 deinit=0 update>=1, got create=\(tracker.createCount) deinit=\(tracker.deinitCount) update=\(tracker.updateCount)")
        precondition(session.frame?.node(34)?.isNativeMounted == true, "expected gen2 node 34 isNativeMounted == true immediately")
        precondition(tracker.lastAttributes["tag"] == "gen2" && tracker.lastAttributes["zoom"] == "20")
        precondition(tracker.lastProperties.contains(NativePropertyEntry(key: "items", value: .array([.string("gen2"), .string("20")]))))

        // Verify all 3 AppKit text controls preserved exact instance identity, draft strings, focus, and UTF-16 selections!
        let singleFieldsGen2 = findSubviews(in: surface, of: NSTextField.self).filter { $0.isEditable && !($0 is NSSecureTextField) }
        let secureFieldsGen2 = findSubviews(in: surface, of: NSSecureTextField.self)
        precondition(singleFieldsGen2.count == 1 && ObjectIdentifier(singleFieldsGen2[0]) == draftFieldId)
        precondition(secureFieldsGen2.count == 1 && ObjectIdentifier(secureFieldsGen2[0]) == secretFieldId)
        precondition(notesView.window === window && ObjectIdentifier(notesView) == notesViewId)
        precondition(draftField.stringValue == draftText, "draftField text mismatch: \(draftField.stringValue)")
        precondition(notesView.string == notesText, "notesView text mismatch: \(notesView.string)")
        precondition(secretField.stringValue == secretText, "secretField text mismatch: \(secretField.stringValue)")
        let editorGen2 = draftField.currentEditor() as? NSTextView
        precondition(editorGen2 != nil && window.firstResponder === editorGen2, "draftField editor must remain firstResponder")
        precondition(editorGen2!.selectedRange() == draftSel, "expected selection \(draftSel), got \(editorGen2!.selectedRange())")
        precondition(notesView.selectedRange() == notesSel, "expected notes selection \(notesSel), got \(notesView.selectedRange())")

        // === GATE 3: Fail-Closed Refusal Matrix (while holding live <native-view> + active drafts!) ===
        let refusalCases: [(String, URL)] = [
            ("removed <native-view>", badRmNvURL),
            ("changed <native-view> viewType", badVtNvURL),
            ("duplicate-keyed <native-view>", badDupNvURL),
            ("unkeyed <native-view>", badUnkeyNvURL),
            ("removed draft input", badRmDraftURL),
            ("changed draft input type (text->password)", badTypeDraftURL),
            ("changed draft input multiline (<input>-><textarea>)", badMultiDraftURL),
            ("disabled draft input", badDisDraftURL),
            ("readOnly draft input", badRoDraftURL),
            ("candidate clobbered draft (WIPED)", badWipeDraftURL)
        ]
        for (label, badURL) in refusalCases {
            var refused = false
            do {
                _ = try session.prepareReplacement(moduleURL: badURL, stylesheet: styleB)
            } catch {
                refused = true
            }
            precondition(refused, "FAIL: expected fail-closed refusal for \(label), but prepareReplacement succeeded!")
            precondition(session.epoch.reload == 2, "reload changed after refused \(label)")
            precondition(tracker.createCount == 1 && tracker.deinitCount == 0, "live <native-view> disturbed by refused \(label)")
            precondition(draftField.stringValue == draftText && (draftField.currentEditor() as? NSTextView)?.selectedRange() == draftSel,
                         "live draft/selection disturbed by refused \(label)")
            precondition(notesView.string == notesText && notesView.selectedRange() == notesSel,
                         "live multiline draft/selection disturbed by refused \(label)")
        }

        // === GATE 2B: Reload via AppleHmrCoordinator into Gen 3 (+50 nodeId shift, committing drafts!) ===
        let signingKey = P256.Signing.PrivateKey()
        let pubKeyPEM = signingKey.publicKey.pemRepresentation
        let hmacHex = "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
        let verifier = try AppleHmrVerifier(policy: .init(
            expectedPlatform: .macos,
            ecdsaPublicKey: pubKeyPEM,
            hmacKeyHex: hmacHex,
            requireHmac: true,
            maxAgeSeconds: 120,
            stagingDirectory: stageDir
        ))
        let gen2Bytes = try Data(contentsOf: gen2URL)
        let coordinator = AppleHmrCoordinator(
            session: session,
            verifier: verifier,
            initialModuleSha256: AppleHmrVerifier.sha256Hex(gen2Bytes)
        )

        let gen3Bytes = try Data(contentsOf: gen3URL)
        let nowSec: Int64 = 1_795_000_000
        let m3 = try makeSignedManifest(
            kind: .module, sequence: 1, nonce: "appkit-hmr-nonce-0001", issuedAt: nowSec,
            styleData: styleA, modulePath: "mods/gen3.dylib", moduleData: gen3Bytes,
            privateKey: signingKey, hmacKeyHex: hmacHex
        )
        let out3 = coordinator.admit(manifestBytes: m3, nowEpochSeconds: nowSec, fetchStylesheet: { _ in styleA }, fetchModule: { _ in gen3Bytes })
        precondition(out3 == .admittedModule(reload: 3, sequence: 1), "expected admittedModule reload 3, got \(out3)")
        drainMainRunLoop()

        // Gen 3 accepted & committed all 3 migrated drafts into Lean state AND rebound <native-view> to node 64!
        precondition(session.frame!.texts.contains { $0.contains("STATUS:gen3|C=22|D=\(draftText)|N=\(notesText)|SL=\(secretText.utf8.count)") },
                     "expected gen3 committed drafts in status, got \(session.frame!.texts)")
        precondition(session.frame?.node(64)?.isNativeMounted == true)
        precondition(tracker.createCount == 1 && tracker.deinitCount == 0 && tracker.lastAttributes["zoom"] == "35")
        precondition((draftField.currentEditor() as? NSTextView)?.selectedRange() == draftSel)
        precondition(notesView.selectedRange() == notesSel)

        // Verify post-rebind typing on #draft-input (now nodeId 63!) dispatches to the new nodeId!
        let postRebindDraft = "Héllo 東京 🚀 updated!"
        draftField.stringValue = postRebindDraft
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: draftField)
        precondition(session.frame!.texts.contains { $0.contains("D=\(postRebindDraft)|") },
                     "post-rebind typing did not reach new nodeId 63: \(session.frame!.texts)")

        // === GATE 2C: Active AppKit NSTextInputClient Marked-Text IME Deferral & Auto-Flush ===
        precondition(window.makeFirstResponder(notesView))
        notesView.setSelectedRange(NSRange(location: (notesView.string as NSString).length, length: 0))
        notesView.setMarkedText("かんじ", selectedRange: NSRange(location: 3, length: 0), replacementRange: notesView.selectedRange())
        precondition(notesView.hasMarkedText() && session.hasActiveTextComposition,
                     "expected active marked-text composition on notesView")

        // Direct prepareReplacement must also refuse while marked text is active!
        var directImeRefused = false
        do { _ = try session.prepareReplacement(moduleURL: gen4URL, stylesheet: styleB) } catch { directImeRefused = true }
        precondition(directImeRefused, "prepareReplacement must refuse during active marked-text IME")

        // Coordinator must defer Gen 4 without losing staged artifact!
        let gen4Bytes = try Data(contentsOf: gen4URL)
        let m4 = try makeSignedManifest(
            kind: .module, sequence: 2, nonce: "appkit-hmr-nonce-0002", issuedAt: nowSec + 1,
            styleData: styleB, modulePath: "mods/gen4.dylib", moduleData: gen4Bytes,
            privateKey: signingKey, hmacKeyHex: hmacHex
        )
        let out4Deferred = coordinator.admit(manifestBytes: m4, nowEpochSeconds: nowSec + 1, fetchStylesheet: { _ in styleB }, fetchModule: { _ in gen4Bytes })
        precondition(out4Deferred == .deferredForComposition(sequence: 2), "expected deferredForComposition, got \(out4Deferred)")
        precondition(session.epoch.reload == 3 && coordinator.deferredCount == 1)

        // Commit marked text -> coordinator must auto-flush Gen 4, reclaim Gen 3's staged dylib, and preserve committed IME text + <native-view>!
        notesView.insertText("漢字", replacementRange: notesView.markedRange())
        drainMainRunLoop()
        precondition(!notesView.hasMarkedText() && !session.hasActiveTextComposition)
        precondition(session.epoch.reload == 4, "expected auto-flushed reload == 4 after IME commit, got \(session.epoch.reload)")
        precondition(coordinator.admittedModuleCount == 2 && coordinator.reclaimedDylibCount == 1,
                     "expected admitted=2 reclaimed=1, got admitted=\(coordinator.admittedModuleCount) reclaimed=\(coordinator.reclaimedDylibCount)")
        precondition(notesView.string.hasSuffix("漢字"), "expected committed IME suffix '漢字', got \(notesView.string)")
        precondition(session.frame?.node(84)?.isNativeMounted == true && tracker.createCount == 1 && tracker.deinitCount == 0)
        precondition(tracker.lastAttributes["tag"] == "gen4" && tracker.lastAttributes["zoom"] == "45")

        // === GATE 3B: Unkeyed live input draft refusal ===
        let unkeySurface = NativeAppKitSurface(viewport: viewport, text: textBackend, viewRegistry: NativeAppleViewRegistry())
        let unkeySession = try NativeRuntimeSession(
            epoch: .init(owner: 78, lifetime: 1, reload: 1),
            callbacks: textProvider.callbacks,
            viewport: viewport,
            stylesheet: styleA,
            presenter: unkeySurface,
            initialModule: unkeyDraftLiveURL,
            motion: .atRest,
            sampleTime: { 0 }
        )
        unkeySurface.session = unkeySession
        try unkeySession.start()
        let unkeyFields = findSubviews(in: unkeySurface, of: NSTextField.self).filter { $0.isEditable && !($0 is NSSecureTextField) }
        precondition(unkeyFields.count == 1)
        unkeyFields[0].stringValue = "unkeyed-draft"
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: unkeyFields[0])
        var unkeyRefused = false
        do { _ = try unkeySession.prepareReplacement(moduleURL: gen2URL, stylesheet: styleA) } catch { unkeyRefused = true }
        precondition(unkeyRefused, "unkeyed live input draft must fail closed")
        try unkeySession.close()

        // Clean teardown of primary session & window -> BadgeProbeNSView must release cleanly (deinitCount == 1).
        coordinator.cleanup()
        try session.close()
        window.contentView = nil
        window.orderOut(nil as Any?)
        window.close()
        } // end autoreleasepool
        drainMainRunLoop(seconds: 0.08)
        precondition(weakBadge == nil && tracker.createCount == 1 && tracker.deinitCount == 1,
                     "expected zero NSView leak on close (create=1 deinit=1 weakNil=\(weakBadge == nil)), got create=\(tracker.createCount) deinit=\(tracker.deinitCount)")

        print("PASS AppleAppKitHmrHandoffMain pid=\(ProcessInfo.processInfo.processIdentifier): live NSWindow+NativeAppKitSurface multi-gen HMR reload=1->2->3->4; keyed <native-view> preserved (create=1, update=\(tracker.updateCount), deinit=1 after close, nodeId 14->34->64->84); single-line/multiline/password UTF-8+CJK+emoji drafts & UTF-16 surrogate selections preserved; marked-text IME deferred & auto-flushed; 11 fail-closed refusal cases retained live generation")
    }
}
#endif
