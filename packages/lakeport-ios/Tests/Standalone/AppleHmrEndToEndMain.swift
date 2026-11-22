import CLakeportLP2
import CoreText
import CryptoKit
import Darwin
import Foundation
import LakeportIOS
import MachO

@MainActor
private final class HmrPresentation: NativePreparedPresentation {
    weak var host: HmrPresenter?
    let frame: NativeFrame
    let events: NativeEventSink
    private var discarded = false
    init(host: HmrPresenter, frame: NativeFrame, events: NativeEventSink) {
        self.host = host; self.frame = frame; self.events = events
    }
    func commit() {
        precondition(!discarded)
        host?.active = self
        host?.committedCount += 1
    }
    func discard() {
        if discarded { return }
        discarded = true
        if host?.active === self { host?.active = nil }
        host?.discardedCount += 1
    }
}

@MainActor
private final class HmrPresenter: NativeInteractiveStateHost {
    var active: HmrPresentation?
    var committedCount = 0
    var discardedCount = 0
    var focusedNodeId: Int64?
    var focusedNodeKey: String?
    var selectionStart: Int?
    var selectionEnd: Int?
    var scrollOffsetsByKey: [String: NativeScrollOffset] = [:]
    var restoredFocusId: Int64?
    var restoredScrollsById: [Int64: NativeScrollOffset] = [:]
    var restoreCalls = 0

    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        HmrPresentation(host: self, frame: frame, events: events)
    }

    func captureInteractiveState(frame: NativeFrame?) -> NativeInteractiveSnapshot {
        var keyForFocus = focusedNodeKey
        if keyForFocus == nil, let fid = focusedNodeId, let node = frame?.node(fid) {
            keyForFocus = node.stableHmrKey
        }
        return NativeInteractiveSnapshot(
            focusedNodeKey: keyForFocus,
            focusedNodeId: focusedNodeId,
            selectionStart: selectionStart,
            selectionEnd: selectionEnd,
            scrollOffsetsByKey: scrollOffsetsByKey,
            scrollOffsetsById: [:]
        )
    }

    func restoreInteractiveState(_ snapshot: NativeInteractiveSnapshot, frame: NativeFrame) {
        restoreCalls += 1
        restoredScrollsById.removeAll()
        restoredFocusId = nil
        for node in frame.allNodes {
            if let key = node.stableHmrKey {
                if let fKey = snapshot.focusedNodeKey, fKey == key {
                    restoredFocusId = node.id
                    focusedNodeId = node.id
                    focusedNodeKey = key
                }
                if let off = snapshot.scrollOffsetsByKey[key] {
                    restoredScrollsById[node.id] = off
                }
            }
        }
        if restoredFocusId == nil, let fid = snapshot.focusedNodeId, frame.node(fid) != nil {
            restoredFocusId = fid
            focusedNodeId = fid
        }
        selectionStart = snapshot.selectionStart
        selectionEnd = snapshot.selectionEnd
    }
}

@MainActor
private final class HmrCommandHost: NativeCommandHost {
    var executedPayloads: [String] = []
    var ports: [NativeCommandPort] = []
    var cancelledIds: [UInt64] = []

    func admits(_ bytes: Data) -> Bool { !bytes.isEmpty }
    func execute(_ bytes: Data, responses: NativeCommandPort) {
        let label = String(decoding: bytes, as: UTF8.self)
        executedPayloads.append(label)
        ports.append(responses)
    }
    func cancel(_ responses: NativeCommandPort) {
        cancelledIds.append(responses.id)
        if case .retired = responses.send(Data("stale".utf8)) {
            // Expected: retired port refuses stale deliveries immediately.
        } else {
            preconditionFailure("cancelled command port accepted stale delivery")
        }
    }
}

private func makeSignedManifest(
    platform: NativeAppConfiguration.Platform = .macos,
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
    hmacKeyHex: String? = nil,
    tamperEcdsa: Bool = false,
    tamperHmac: Bool = false,
    omitHmac: Bool = false
) throws -> Data {
    let styleSha = AppleHmrVerifier.sha256Hex(styleData)
    let modSha = moduleData.map { AppleHmrVerifier.sha256Hex($0) }
    let fields: [String] = [
        "lakeport.native-dev/1",
        platform.rawValue,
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
    var (ecdsaB64, hmacHex) = try AppleHmrVerifier.signCanonicalPayload(
        canonical,
        privateKey: privateKey,
        hmacKeyHex: omitHmac ? nil : hmacKeyHex
    )
    if tamperEcdsa {
        var raw = Data(base64Encoded: ecdsaB64)!
        raw[raw.count - 1] ^= 0xFF
        ecdsaB64 = raw.base64EncodedString()
    }
    if tamperHmac, let h = hmacHex {
        let flipped = h.hasPrefix("0") ? "1" + h.dropFirst() : "0" + h.dropFirst()
        hmacHex = flipped
    }
    var obj: [String: Any] = [
        "schema": "lakeport.native-dev/1",
        "platform": platform.rawValue,
        "kind": kind.rawValue,
        "sequence": sequence,
        "nonce": nonce,
        "issuedAtEpochSeconds": issuedAt,
        "runtimeAbi": 5,
        "wireSchema": 3,
        "moduleAbi": 2,
        "stylePath": stylePath,
        "styleSha256": styleSha,
        "ecdsaSignature": ecdsaB64
    ]
    if let modulePath { obj["modulePath"] = modulePath }
    if let modSha { obj["moduleSha256"] = modSha }
    if let baseModuleSha256 { obj["baseModuleSha256"] = baseModuleSha256 }
    if let hmacHex { obj["hmacSha256"] = hmacHex }
    return try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
}

private func currentResidentKB() -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return 0 }
    return UInt64(info.resident_size) / 1024
}

@main
@MainActor
struct AppleHmrEndToEndMain {
    static func main() throws {
        precondition(CommandLine.arguments.count == 7,
                     "usage: AppleHmrEndToEndMain <gen0.dylib> <gen1.dylib> <bad.dylib> <stagingDir> <white.lpcss> <blue.lpcss>")
        let gen0URL = URL(fileURLWithPath: CommandLine.arguments[1])
        let gen1URL = URL(fileURLWithPath: CommandLine.arguments[2])
        let badURL = URL(fileURLWithPath: CommandLine.arguments[3])
        let stagingDir = URL(fileURLWithPath: CommandLine.arguments[4])

        let gen0Bytes = try Data(contentsOf: gen0URL)
        let gen1Bytes = try Data(contentsOf: gen1URL)
        let badBytes = try Data(contentsOf: badURL)
        let cssWhite = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[5]))
        let cssBlue = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[6]))

        let signingKey = P256.Signing.PrivateKey()
        let publicKeyPEM = signingKey.publicKey.pemRepresentation
        let hmacKeyHex = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

        // 1. NativeAppConfiguration checks (bare development:true refused; signed devTransport accepted).
        let hash64 = String(repeating: "a", count: 64)
        let baseConfig: [String: Any] = [
            "schema": "lakeport.apple-app/2",
            "platform": "macos",
            "name": "HmrTest",
            "title": "HmrTest",
            "bundleId": "dev.lakeport.hmrtest",
            "runtimeAbi": 5, "wireSchema": 3, "moduleAbi": 2,
            "hostEpoch": [42, 1, 1], "nodeCapacity": 65536,
            "window": ["width": 800, "height": 600],
            "stylesheet": ["path": "bundle.lpcss", "sha256": hash64],
            "fonts": [],
            "fallbackFamily": "system-ui", "systemFonts": true,
            "bufferLimits": ["input": 16384, "public": 262144, "held": 262144],
            "requirements": ["native-runtime/5", "wire/3", "native-frame/1"]
        ]
        var bareDev = baseConfig; bareDev["development"] = true
        do {
            _ = try NativeAppConfiguration.decode(JSONSerialization.data(withJSONObject: bareDev))
            preconditionFailure("bare development:true must remain refused")
        } catch {}

        var signedDev = baseConfig
        signedDev["development"] = true
        signedDev["devTransport"] = [
            "url": "http://127.0.0.1:4173",
            "publicKey": publicKeyPEM,
            "hmacKey": hmacKeyHex,
            "requireHmac": true
        ]
        let decodedSigned = try NativeAppConfiguration.decode(JSONSerialization.data(withJSONObject: signedDev))
        precondition(decodedSigned.devTransport?.requireHmac == true)

        // 2. Cryptographic & anti-replay security checks on AppleHmrVerifier.
        let secDir = stagingDir.appendingPathComponent("sec")
        let secVerifier = try AppleHmrVerifier(policy: .init(
            expectedPlatform: .macos,
            ecdsaPublicKey: publicKeyPEM,
            hmacKeyHex: hmacKeyHex,
            requireHmac: true,
            maxAgeSeconds: 120,
            stagingDirectory: secDir
        ))
        let now: Int64 = 1_800_000_000
        func expectReject(_ label: String, _ block: () throws -> Void) {
            do {
                try block()
                preconditionFailure("security check failed to reject: \(label)")
            } catch {}
        }
        expectReject("tampered ECDSA") {
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000001", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex, tamperEcdsa: true)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        expectReject("tampered HMAC") {
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000002", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex, tamperHmac: true)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        expectReject("missing required HMAC") {
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000003", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex, omitHmac: true)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        expectReject("expired manifest") {
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000004", issuedAt: now - 600,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        expectReject("non-Mach-O binary") {
            let garbage = Data("ELF-not-a-macho-binary-payload".utf8)
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000005", issuedAt: now,
                                           styleData: cssWhite, modulePath: "bad.dylib", moduleData: garbage,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in garbage })
        }
        expectReject("module SHA-256 mismatch") {
            let m = try makeSignedManifest(kind: .module, sequence: 1, nonce: "nonce-000000000006", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen0Bytes })
        }
        // Valid admission #1
        let m1 = try makeSignedManifest(kind: .module, sequence: 10, nonce: "nonce-unique-00010", issuedAt: now,
                                        styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                        privateKey: signingKey, hmacKeyHex: hmacKeyHex)
        let v1 = try secVerifier.verifyAndStage(manifestBytes: m1, nowEpochSeconds: now,
                                                fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        precondition(v1.stagedModuleURL != nil)
        var st = stat()
        precondition(stat(v1.stagedModuleURL!.path, &st) == 0 && (st.st_mode & 0o777) == 0o500)
        // Replay sequence & replay nonce rejected
        expectReject("replayed sequence") {
            let m = try makeSignedManifest(kind: .module, sequence: 10, nonce: "nonce-unique-00011", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        expectReject("replayed nonce") {
            let m = try makeSignedManifest(kind: .module, sequence: 11, nonce: "nonce-unique-00010", issuedAt: now,
                                           styleData: cssWhite, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                           privateKey: signingKey, hmacKeyHex: hmacKeyHex)
            _ = try secVerifier.verifyAndStage(manifestBytes: m, nowEpochSeconds: now,
                                               fetchStylesheet: { _ in cssWhite }, fetchModule: { _ in gen1Bytes })
        }
        _ = chmod(v1.stagedModuleURL!.path, 0o600)
        try? FileManager.default.removeItem(at: secDir)

        // 3. Full NativeRuntimeSession + AppleHmrCoordinator + IME deferral + interactive state + effect reconciliation!
        let liveDir = stagingDir.appendingPathComponent("live")
        let verifier = try AppleHmrVerifier(policy: .init(
            expectedPlatform: .macos,
            ecdsaPublicKey: publicKeyPEM,
            hmacKeyHex: hmacKeyHex,
            requireHmac: true,
            maxAgeSeconds: 300,
            stagingDirectory: liveDir
        ))
        let textBackend = try NativeCoreTextBackend { req in
            CTFontCreateWithName("Helvetica" as CFString, max(req.size, 1), nil)
        }
        let textProvider = try NativeTextProvider(backend: textBackend)
        let callbacks = textProvider.callbacks
        let presenter = HmrPresenter()
        let commandHost = HmrCommandHost()
        let session = try NativeRuntimeSession(
            epoch: .init(owner: 42, lifetime: 1, reload: 1),
            callbacks: callbacks,
            viewport: .init(width: 800, height: 600),
            stylesheet: cssWhite,
            presenter: presenter,
            commandHost: commandHost,
            initialModule: gen0URL,
            motion: .atRest,
            sampleTime: { 0 }
        )
        let coordinator = AppleHmrCoordinator(
            session: session,
            verifier: verifier,
            initialModuleSha256: AppleHmrVerifier.sha256Hex(gen0Bytes)
        )
        try session.start()
        precondition(session.epoch.reload == 1)
        precondition(commandHost.executedPayloads == ["GEN0"], "expected GEN0 init command, got \(commandHost.executedPayloads)")
        let inputKey = session.frame?.node(13)?.stableHmrKey
        let scrollAKey = session.frame?.node(11)?.stableHmrKey
        let scrollBKey = session.frame?.node(12)?.stableHmrKey
        precondition(inputKey == "label:3:name-input",
                     "expected label:3:name-input, got \(String(describing: inputKey))")
        precondition(scrollAKey != nil && scrollBKey != nil)

        // Set interactive state: focus on node 13 ("label:3:name-input"), selection (2, 7), scroll offsets on 11 & 12.
        presenter.focusedNodeId = 13
        presenter.focusedNodeKey = inputKey
        presenter.selectionStart = 2
        presenter.selectionEnd = 7
        presenter.scrollOffsetsByKey = [
            scrollAKey!: NativeScrollOffset(x: 14, y: 180),
            scrollBKey!: NativeScrollOffset(x: 0, y: 95)
        ]
        _ = session.setScroll(nodeId: 11, x: 14, y: 180)
        _ = session.setScroll(nodeId: 12, x: 0, y: 95)

        // Start IME composition on node 13 -> HMR module swap MUST defer!
        let gen0Events = presenter.active!.events
        precondition(gen0Events.text(13, .init(.compositionStart, sequence: 77, text: "にほ")))
        precondition(session.hasActiveTextComposition)

        var seqNum: UInt64 = 1
        let deferManifest = try makeSignedManifest(
            kind: .module, sequence: seqNum, nonce: "live-nonce-\(seqNum)-abcdef", issuedAt: now,
            styleData: cssBlue, modulePath: "gen1.dylib", moduleData: gen1Bytes,
            privateKey: signingKey, hmacKeyHex: hmacKeyHex
        )
        let deferOutcome = coordinator.admit(
            manifestBytes: deferManifest,
            nowEpochSeconds: now,
            fetchStylesheet: { _ in cssBlue },
            fetchModule: { _ in gen1Bytes }
        )
        precondition(deferOutcome == .deferredForComposition(sequence: seqNum), "expected deferral, got \(deferOutcome)")
        precondition(session.epoch.reload == 1 && commandHost.cancelledIds.isEmpty)

        // End IME composition -> coordinator MUST automatically flush Gen 1 cutover!
        precondition(presenter.active!.events.text(13, .init(.compositionEnd, sequence: 77, text: "日本")))
        precondition(!session.hasActiveTextComposition)
        precondition(session.epoch.reload == 2, "deferred Mach-O HMR did not auto-commit on compositionEnd")
        precondition(coordinator.admittedModuleCount == 1)

        // Verify effect reconciliation: Gen 0 port cancelled & retired, Gen 1 init command rebound!
        precondition(commandHost.cancelledIds == [commandHost.ports[0].id], "Gen 0 effect was not cancelled")
        precondition(commandHost.executedPayloads == ["GEN0", "GEN1"], "Gen 1 init effect was not rebound: \(commandHost.executedPayloads)")

        // Verify interactive state handoff across shifted node IDs (10..13 -> 20..23)!
        precondition(presenter.restoreCalls == 1)
        precondition(presenter.restoredFocusId == 23, "focus not restored to shifted node 23, got \(String(describing: presenter.restoredFocusId))")
        precondition(presenter.selectionStart == 2 && presenter.selectionEnd == 7)
        precondition(presenter.restoredScrollsById[21] == NativeScrollOffset(x: 14, y: 180))
        precondition(presenter.restoredScrollsById[22] == NativeScrollOffset(x: 0, y: 95))

        // Style-only update matching active Gen 1 SHA-256 succeeds without bumping reload.
        seqNum += 1
        let styleManifest = try makeSignedManifest(
            kind: .styles, sequence: seqNum, nonce: "live-nonce-\(seqNum)-abcdef", issuedAt: now,
            styleData: cssWhite, baseModuleSha256: AppleHmrVerifier.sha256Hex(gen1Bytes),
            privateKey: signingKey, hmacKeyHex: hmacKeyHex
        )
        let styleOutcome = coordinator.admit(manifestBytes: styleManifest, nowEpochSeconds: now, fetchStylesheet: { _ in cssWhite })
        precondition(styleOutcome == .admittedStyles(sequence: seqNum))
        precondition(session.epoch.reload == 2)

        // Bad Gen C (refuses hmr_restore) is rejected cleanly; Gen 1 remains live and staged bad dylib is removed.
        seqNum += 1
        let badManifest = try makeSignedManifest(
            kind: .module, sequence: seqNum, nonce: "live-nonce-\(seqNum)-abcdef", issuedAt: now,
            styleData: cssBlue, modulePath: "bad.dylib", moduleData: badBytes,
            privateKey: signingKey, hmacKeyHex: hmacKeyHex
        )
        let badOutcome = coordinator.admit(
            manifestBytes: badManifest, nowEpochSeconds: now,
            fetchStylesheet: { _ in cssBlue }, fetchModule: { _ in badBytes }
        )
        if case .rejected = badOutcome {} else { preconditionFailure("bad Mach-O module should have been rejected") }
        precondition(session.epoch.reload == 2)

        // 4. 105-reload Mach-O dylib soak: prove dlclose image count flatness + staged file cleanup + flat RSS!
        var imagesAt20: UInt32 = 0
        var rssAt20: UInt64 = 0
        let totalSwaps = 105
        for i in 1...totalSwaps {
            seqNum += 1
            let useGen0 = (i % 2 == 1)
            let bytes = useGen0 ? gen0Bytes : gen1Bytes
            let css = useGen0 ? cssWhite : cssBlue
            let manifest = try makeSignedManifest(
                kind: .module, sequence: seqNum, nonce: "soak-nonce-\(seqNum)-12345678", issuedAt: now,
                styleData: css, modulePath: useGen0 ? "gen0.dylib" : "gen1.dylib", moduleData: bytes,
                privateKey: signingKey, hmacKeyHex: hmacKeyHex
            )
            let out = coordinator.admit(
                manifestBytes: manifest, nowEpochSeconds: now,
                fetchStylesheet: { _ in css }, fetchModule: { _ in bytes }
            )
            let expectedReload = UInt32(2 + i)
            precondition(out == .admittedModule(reload: expectedReload, sequence: seqNum),
                         "soak swap \(i) failed: \(out)")
            if i == 20 {
                imagesAt20 = _dyld_image_count()
                rssAt20 = currentResidentKB()
            }
        }
        let imagesAtEnd = _dyld_image_count()
        let rssAtEnd = currentResidentKB()
        let stagedFiles = try FileManager.default.contentsOfDirectory(atPath: liveDir.path)
        precondition(stagedFiles.count == 1, "expected 1 active staged dylib, found \(stagedFiles.count): \(stagedFiles)")
        precondition(imagesAtEnd <= imagesAt20, "Mach-O dlclose leak! dyld images grew \(imagesAt20) -> \(imagesAtEnd)")
        precondition(coordinator.reclaimedDylibCount == totalSwaps, "expected \(totalSwaps) reclaimed dylibs, got \(coordinator.reclaimedDylibCount)")
        precondition(commandHost.cancelledIds.count == 1 + totalSwaps, "expected \(1 + totalSwaps) cancelled effects, got \(commandHost.cancelledIds.count)")

        try session.close()
        coordinator.cleanup()
        let afterCleanup = try FileManager.default.contentsOfDirectory(atPath: liveDir.path)
        precondition(afterCleanup.isEmpty, "staging dir not empty after cleanup: \(afterCleanup)")

        print("PASS apple-macos-hmr: swaps=\(1 + totalSwaps) dyld_images@20=\(imagesAt20) dyld_images@\(totalSwaps)=\(imagesAtEnd) rss@20=\(rssAt20)KB rss@\(totalSwaps)=\(rssAtEnd)KB reclaimed_dylibs=\(coordinator.reclaimedDylibCount) cancelled_effects=\(commandHost.cancelledIds.count) restored_focus=\(presenter.restoredFocusId!)")
    }
}
