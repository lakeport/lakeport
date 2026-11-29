#if canImport(UIKit) && canImport(CoreGraphics) && canImport(CoreText)
import CryptoKit
import Foundation
import UIKit
#if canImport(LakeportIOS)
import LakeportIOS
#endif

#if LAKEPORT_HAS_AUTOLINK_PLUGINS
@_silgen_name("lakeport_autolink_register_plugins")
private func lakeportAutolinkRegisterPlugins()
#endif

private func lakeportSha256Hex(_ data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
}

private func lakeportLoadVerifiedAsset(bundleURL: URL, relativePath: String, expectedSha256: String) throws -> Data {
    guard NativeAppConfiguration.validRelativeAsset(relativePath) else {
        throw NativeAppConfiguration.Failure("invalid bundled asset path: \(relativePath)")
    }
    let fileURL = bundleURL.appendingPathComponent(relativePath, isDirectory: false)
    let data = try Data(contentsOf: fileURL)
    let actualSha = lakeportSha256Hex(data)
    guard actualSha == expectedSha256 else {
        throw NativeAppConfiguration.Failure("asset SHA-256 mismatch for \(relativePath)")
    }
    return data
}

@MainActor
private final class LakeportNativeRootViewController: UIViewController {
    private let launchUrl: String?
    private var config: NativeAppConfiguration?
    private var textProvider: NativeTextProvider?
    private var surface: NativeUIKitSurface?
    private var session: NativeRuntimeSession?
    private var errorLabel: UILabel?
    private var lastViewport: NativeViewport?

    init(launchUrl: String? = nil) {
        self.launchUrl = launchUrl
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: LakeportNativeRootViewController, _) in
                self.syncViewport()
            }
        }
        bootstrap()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        syncViewport()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        syncViewport()
    }

    private func currentContentRect() -> CGRect {
        let insetRect = view.bounds.inset(by: view.safeAreaInsets)
        if insetRect.width >= 1, insetRect.height >= 1 {
            return insetRect
        }
        if view.bounds.width >= 1, view.bounds.height >= 1 {
            return view.bounds
        }
        if let cfg = config {
            return CGRect(x: 0, y: 0, width: CGFloat(cfg.window.width), height: CGFloat(cfg.window.height))
        }
        return CGRect(x: 0, y: 0, width: 393, height: 852)
    }

    private func makeViewport(rect: CGRect) -> NativeViewport {
        let rawScale = traitCollection.displayScale > 0
            ? traitCollection.displayScale
            : (view.window?.windowScene?.screen.scale ?? 2.0)
        let density = Float(max(1.0, rawScale))
        let dark = traitCollection.userInterfaceStyle == .dark
        let w = Float(max(1.0, min(8192.0, rect.width)))
        let h = Float(max(1.0, min(8192.0, rect.height)))
        return NativeViewport(width: w, height: h, density: density, fontScale: 1.0, dark: dark)
    }

    private func bootstrap() {
        do {
            let bundleURL = Bundle.main.bundleURL
            let configURL = bundleURL.appendingPathComponent("lakeport-app.json", isDirectory: false)
            let configBytes = try Data(contentsOf: configURL)
            let cfg = try NativeAppConfiguration.decode(configBytes)
            guard cfg.platform == .ios else {
                throw NativeAppConfiguration.Failure("lakeport-app.json platform must be ios")
            }
            self.config = cfg

            let lpcssData = try lakeportLoadVerifiedAsset(
                bundleURL: bundleURL,
                relativePath: cfg.stylesheet.path,
                expectedSha256: cfg.stylesheet.sha256
            )

            var faces: [NativeCoreTextFontFace] = []
            faces.reserveCapacity(cfg.fonts.count)
            for font in cfg.fonts {
                let fontData = try lakeportLoadVerifiedAsset(
                    bundleURL: bundleURL,
                    relativePath: font.path,
                    expectedSha256: font.sha256
                )
                let face = try NativeCoreTextFontFace(
                    data: fontData,
                    aliases: font.families,
                    weight: font.weight,
                    italic: font.italic
                )
                faces.append(face)
            }

            let fontEnv = try NativeCoreTextFonts(
                faces: faces,
                includeSystemGenerics: cfg.systemFonts,
                fallbackFamily: cfg.fallbackFamily
            )
            let backend = try fontEnv.backend()
            let provider = try NativeTextProvider(backend: backend)
            self.textProvider = provider

            let rect = currentContentRect()
            let viewport = makeViewport(rect: rect)
            backend.registerFontFaces(lpcssData: lpcssData, viewport: viewport, baseDirectory: bundleURL)

            let viewRegistry = NativeAppleViewRegistry()
            viewRegistry.applyAppShellConfigurators()
            let hostSurface = NativeUIKitSurface(viewport: viewport, text: backend, viewRegistry: viewRegistry)
            hostSurface.frame = rect
            view.addSubview(hostSurface)
            self.surface = hostSurface

            var limits = NativeRuntimeSession.Limits()
            limits.inputBytes = cfg.bufferLimits.input
            limits.publicBytes = cfg.bufferLimits.publicBytes
            limits.heldBytes = cfg.bufferLimits.held

            let epoch = NativeEpoch(
                owner: cfg.hostEpoch[0],
                lifetime: cfg.hostEpoch[1],
                reload: cfg.hostEpoch[2]
            )
            let runtimeSession = try NativeRuntimeSession(
                epoch: epoch,
                callbacks: provider.callbacks,
                viewport: viewport,
                stylesheet: lpcssData,
                presenter: hostSurface,
                limits: limits
            )
            hostSurface.session = runtimeSession
            self.session = runtimeSession
            self.lastViewport = viewport

            try runtimeSession.start()
            try runtimeSession.deliverInitialNavigateIfRouted(launchUrl: launchUrl)
        } catch {
            showFailure(String(describing: error))
        }
    }

    private func syncViewport() {
        guard let hostSurface = surface, let activeSession = session, activeSession.isStarted, !activeSession.isClosed else {
            return
        }
        let rect = currentContentRect()
        if hostSurface.frame != rect {
            hostSurface.frame = rect
        }
        let next = makeViewport(rect: rect)
        if next == lastViewport {
            return
        }
        do {
            try hostSurface.replaceViewport(next)
            lastViewport = next
        } catch {
            fputs("lakeport-ios viewport update refused: \(error)\n", stderr)
        }
    }

    private func showFailure(_ message: String) {
        fputs("lakeport-ios bootstrap failed: \(message)\n", stderr)
        surface?.removeFromSuperview()
        surface = nil
        if let active = session, !active.isClosed {
            try? active.close()
        }
        session = nil

        let label = errorLabel ?? UILabel()
        label.text = "Lakeport iOS failed closed:\n\(message)"
        label.textColor = .systemRed
        label.numberOfLines = 0
        label.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        if label.superview == nil {
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
                label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            ])
        }
        errorLabel = label
    }
}

@MainActor
final class LakeportSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private static func routeString(from url: URL) -> String {
        let host = url.host ?? ""
        let rawPath = url.path
        var out: String
        if !host.isEmpty {
            out = "/" + host + rawPath
        } else {
            out = rawPath.isEmpty ? "/" : rawPath
        }
        if let q = url.query, !q.isEmpty { out += "?" + q }
        if let f = url.fragment { out += "#" + f }
        return out
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let launchUrl = connectionOptions.urlContexts.first.map { Self.routeString(from: $0.url) }
        let win = UIWindow(windowScene: windowScene)
        win.rootViewController = LakeportNativeRootViewController(launchUrl: launchUrl)
        win.makeKeyAndVisible()
        self.window = win
    }
}

@main
@MainActor
final class LakeportNativeSimAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if LAKEPORT_HAS_AUTOLINK_PLUGINS
        lakeportAutolinkRegisterPlugins()
        #endif
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let cfg = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        cfg.delegateClass = LakeportSceneDelegate.self
        return cfg
    }
}
#endif
