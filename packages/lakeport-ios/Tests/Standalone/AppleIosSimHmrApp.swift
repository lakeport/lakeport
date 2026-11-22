#if os(iOS)
import CLakeportLP2
import CoreText
import CryptoKit
import Darwin
import Foundation
import LakeportIOS
import MachO
import UIKit

@MainActor
private final class SimPresentation: NativePreparedPresentation {
    weak var host: SimPresenter?
    let frame: NativeFrame
    let events: NativeEventSink
    private var discarded = false
    init(host: SimPresenter, frame: NativeFrame, events: NativeEventSink) {
        self.host = host; self.frame = frame; self.events = events
    }
    func commit() { precondition(!discarded); host?.active = self }
    func discard() {
        if discarded { return }
        discarded = true
        if host?.active === self { host?.active = nil }
    }
}

@MainActor
private final class SimPresenter: NativeInteractiveStateHost {
    var active: SimPresentation?
    var focusedNodeId: Int64?
    var focusedNodeKey: String?
    var selectionStart: Int?
    var selectionEnd: Int?
    var scrollOffsetsByKey: [String: NativeScrollOffset] = [:]
    var restoredFocusId: Int64?
    var restoredScrollsById: [Int64: NativeScrollOffset] = [:]
    var restoreCalls = 0

    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        SimPresentation(host: self, frame: frame, events: events)
    }

    func captureInteractiveState(frame: NativeFrame?) -> NativeInteractiveSnapshot {
        NativeInteractiveSnapshot(
            focusedNodeKey: focusedNodeKey,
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
        selectionStart = snapshot.selectionStart
        selectionEnd = snapshot.selectionEnd
    }
}

@MainActor
private final class SimCommandHost: NativeCommandHost {
    var executedPayloads: [String] = []
    var ports: [NativeCommandPort] = []
    var cancelledIds: [UInt64] = []
    func admits(_ bytes: Data) -> Bool { !bytes.isEmpty }
    func execute(_ bytes: Data, responses: NativeCommandPort) {
        executedPayloads.append(String(decoding: bytes, as: UTF8.self))
        ports.append(responses)
    }
    func cancel(_ responses: NativeCommandPort) {
        cancelledIds.append(responses.id)
        if case .retired = responses.send(Data("stale".utf8)) {} else {
            preconditionFailure("retired port accepted stale delivery")
        }
    }
}

private func signSimManifest(
    kind: AppleHmrManifest.Kind,
    sequence: UInt64,
    nonce: String,
    issuedAt: Int64,
    styleData: Data,
    modulePath: String? = nil,
    moduleData: Data? = nil,
    baseModuleSha256: String? = nil,
    privateKey: P256.Signing.PrivateKey,
    hmacKeyHex: String
) throws -> Data {
    let stylePath = "styles/app.lpcss"
    let styleSha = AppleHmrVerifier.sha256Hex(styleData)
    let modSha = moduleData.map { AppleHmrVerifier.sha256Hex($0) }
    let fields: [String] = [
        "lakeport.native-dev/1", "ios", kind.rawValue, String(sequence), nonce, String(issuedAt),
        "5", "3", "2", stylePath, styleSha, modulePath ?? "", modSha ?? "", (baseModuleSha256 ?? "").lowercased()
    ]
    let canonical = Data(fields.joined(separator: "\n").utf8)
    let (ecdsaB64, hmacHex) = try AppleHmrVerifier.signCanonicalPayload(canonical, privateKey: privateKey, hmacKeyHex: hmacKeyHex)
    var obj: [String: Any] = [
        "schema": "lakeport.native-dev/1",
        "platform": "ios",
        "kind": kind.rawValue,
        "sequence": sequence,
        "nonce": nonce,
        "issuedAtEpochSeconds": issuedAt,
        "runtimeAbi": 5, "wireSchema": 3, "moduleAbi": 2,
        "stylePath": stylePath, "styleSha256": styleSha,
        "ecdsaSignature": ecdsaB64, "hmacSha256": hmacHex ?? ""
    ]
    if let modulePath { obj["modulePath"] = modulePath }
    if let modSha { obj["moduleSha256"] = modSha }
    if let baseModuleSha256 { obj["baseModuleSha256"] = baseModuleSha256 }
    return try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
}

@MainActor
private func runIosSimHmrVerification() throws -> String {
    let bundle = Bundle.main
    guard let gen0URL = bundle.url(forResource: "libhmr_gen0", withExtension: "dylib"),
          let gen1URL = bundle.url(forResource: "libhmr_gen1", withExtension: "dylib"),
          let badURL = bundle.url(forResource: "libhmr_bad", withExtension: "dylib"),
          let whiteURL = bundle.url(forResource: "white", withExtension: "lpcss"),
          let blueURL = bundle.url(forResource: "blue", withExtension: "lpcss") else {
        throw AppleHmrManifest.Failure("missing bundled iOS Simulator Mach-O dylib/lpcss resources")
    }
    let gen0Bytes = try Data(contentsOf: gen0URL)
    let gen1Bytes = try Data(contentsOf: gen1URL)
    let badBytes = try Data(contentsOf: badURL)
    let cssWhite = try Data(contentsOf: whiteURL)
    let cssBlue = try Data(contentsOf: blueURL)

    let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let stagingDir = cachesDir.appendingPathComponent("lakeport-ios-hmr-staging", isDirectory: true)
    try? FileManager.default.removeItem(at: stagingDir)
    try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

    // Stage immutable gen0 initial dylib in private caches dir (0o500).
    let initDylib = stagingDir.appendingPathComponent("init-gen0.dylib")
    try gen0Bytes.write(to: initDylib, options: .atomic)
    _ = chmod(initDylib.path, 0o500)

    let key = P256.Signing.PrivateKey()
    let hmacHex = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    let verifier = try AppleHmrVerifier(policy: .init(
        expectedPlatform: .ios,
        ecdsaPublicKey: key.publicKey.pemRepresentation,
        hmacKeyHex: hmacHex,
        requireHmac: true,
        maxAgeSeconds: 300,
        stagingDirectory: stagingDir
    ))
    let textBackend = try NativeCoreTextBackend { req in
        CTFontCreateWithName("Helvetica" as CFString, max(req.size, 1), nil)
    }
    let textProvider = try NativeTextProvider(backend: textBackend)
    let presenter = SimPresenter()
    let commandHost = SimCommandHost()
    let session = try NativeRuntimeSession(
        epoch: .init(owner: 42, lifetime: 1, reload: 1),
        callbacks: textProvider.callbacks,
        viewport: .init(width: 393, height: 852),
        stylesheet: cssWhite,
        presenter: presenter,
        commandHost: commandHost,
        initialModule: initDylib,
        motion: .atRest,
        sampleTime: { 0 }
    )
    let coordinator = AppleHmrCoordinator(
        session: session,
        verifier: verifier,
        initialModuleSha256: AppleHmrVerifier.sha256Hex(gen0Bytes)
    )
    try session.start()
    guard commandHost.executedPayloads == ["GEN0"] else {
        throw AppleHmrManifest.Failure("initial GEN0 effect missing")
    }

    let inputKey = session.frame?.node(13)?.stableHmrKey ?? ""
    let scrollAKey = session.frame?.node(11)?.stableHmrKey ?? ""
    let scrollBKey = session.frame?.node(12)?.stableHmrKey ?? ""
    presenter.focusedNodeId = 13
    presenter.focusedNodeKey = inputKey
    presenter.selectionStart = 2
    presenter.selectionEnd = 7
    presenter.scrollOffsetsByKey = [
        scrollAKey: NativeScrollOffset(x: 14, y: 180),
        scrollBKey: NativeScrollOffset(x: 0, y: 95)
    ]

    // IME deferral -> auto-commit on compositionEnd
    guard presenter.active!.events.text(13, .init(.compositionStart, sequence: 77, text: "にほ")) else {
        throw AppleHmrManifest.Failure("compositionStart refused")
    }
    let now: Int64 = 1_800_000_000
    var seq: UInt64 = 1
    let m1 = try signSimManifest(kind: .module, sequence: seq, nonce: "ios-nonce-\(seq)-abcdef01", issuedAt: now,
                                 styleData: cssBlue, modulePath: "gen1.dylib", moduleData: gen1Bytes,
                                 privateKey: key, hmacKeyHex: hmacHex)
    let out1 = coordinator.admit(manifestBytes: m1, nowEpochSeconds: now,
                                 fetchStylesheet: { _ in cssBlue }, fetchModule: { _ in gen1Bytes })
    guard out1 == .deferredForComposition(sequence: seq) else {
        throw AppleHmrManifest.Failure("expected composition deferral, got \(out1)")
    }
    guard presenter.active!.events.text(13, .init(.compositionEnd, sequence: 77, text: "日本")) else {
        throw AppleHmrManifest.Failure("compositionEnd refused")
    }
    guard session.epoch.reload == 2,
          presenter.restoredFocusId == 23,
          presenter.selectionStart == 2, presenter.selectionEnd == 7,
          presenter.restoredScrollsById[21] == NativeScrollOffset(x: 14, y: 180),
          presenter.restoredScrollsById[22] == NativeScrollOffset(x: 0, y: 95),
          commandHost.cancelledIds.count == 1,
          commandHost.executedPayloads == ["GEN0", "GEN1"] else {
        throw AppleHmrManifest.Failure("state/effect handoff mismatch after iOS Simulator Gen 1 swap")
    }

    // Bad Gen C rejected cleanly
    seq += 1
    let mBad = try signSimManifest(kind: .module, sequence: seq, nonce: "ios-nonce-\(seq)-abcdef01", issuedAt: now,
                                   styleData: cssBlue, modulePath: "bad.dylib", moduleData: badBytes,
                                   privateKey: key, hmacKeyHex: hmacHex)
    let outBad = coordinator.admit(manifestBytes: mBad, nowEpochSeconds: now,
                                   fetchStylesheet: { _ in cssBlue }, fetchModule: { _ in badBytes })
    if case .rejected = outBad {} else {
        throw AppleHmrManifest.Failure("bad dylib was not rejected on iOS Simulator")
    }

    // 105-reload Mach-O dylib soak on iOS Simulator
    let totalSwaps = 105
    var imagesAt20: UInt32 = 0
    for i in 1...totalSwaps {
        seq += 1
        let useGen0 = (i % 2 == 1)
        let bytes = useGen0 ? gen0Bytes : gen1Bytes
        let css = useGen0 ? cssWhite : cssBlue
        let m = try signSimManifest(kind: .module, sequence: seq, nonce: "ios-soak-\(seq)-abcdef01", issuedAt: now,
                                    styleData: css, modulePath: useGen0 ? "gen0.dylib" : "gen1.dylib", moduleData: bytes,
                                    privateKey: key, hmacKeyHex: hmacHex)
        let out = coordinator.admit(manifestBytes: m, nowEpochSeconds: now,
                                    fetchStylesheet: { _ in css }, fetchModule: { _ in bytes })
        guard out == .admittedModule(reload: UInt32(2 + i), sequence: seq) else {
            throw AppleHmrManifest.Failure("iOS Sim soak swap \(i) failed: \(out)")
        }
        if i == 20 { imagesAt20 = _dyld_image_count() }
    }
    let imagesAtEnd = _dyld_image_count()
    guard imagesAtEnd <= imagesAt20 else {
        throw AppleHmrManifest.Failure("iOS Sim dyld image leak: \(imagesAt20) -> \(imagesAtEnd)")
    }
    try session.close()
    coordinator.cleanup()
    _ = chmod(initDylib.path, 0o600)
    try? FileManager.default.removeItem(at: initDylib)

    return "PASS iOS Simulator Mach-O HMR\n\nSwaps: \(1 + totalSwaps)\nDyld Images @20: \(imagesAt20)\nDyld Images @\(totalSwaps): \(imagesAtEnd)\nReclaimed Dylibs: \(coordinator.reclaimedDylibCount)\nCancelled Effects: \(commandHost.cancelledIds.count)\nRestored Focus: node \(presenter.restoredFocusId!) (sel 2..7)\nScrolls: (14,180) & (0,95)\nIME Deferral: PASS\nCrypto: P-256 ECDSA + HMAC-SHA256"
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let win = UIWindow(frame: UIScreen.main.bounds)
        let vc = UIViewController()
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .left
        label.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false

        do {
            let summary = try runIosSimHmrVerification()
            vc.view.backgroundColor = UIColor(red: 0.06, green: 0.24, blue: 0.14, alpha: 1.0)
            label.textColor = .white
            label.text = summary
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? summary.write(to: docs.appendingPathComponent("ios_hmr_receipt.txt"), atomically: true, encoding: .utf8)
        } catch {
            vc.view.backgroundColor = UIColor(red: 0.35, green: 0.06, blue: 0.06, alpha: 1.0)
            label.textColor = .white
            label.text = "FAIL iOS Simulator Mach-O HMR\n\n\(error)"
        }

        vc.view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            label.centerYAnchor.constraint(equalTo: vc.view.centerYAnchor)
        ])
        win.rootViewController = vc
        win.makeKeyAndVisible()
        self.window = win
        return true
    }
}
#endif
