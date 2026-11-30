#if canImport(AppKit) && canImport(CoreGraphics) && canImport(CoreText)
import AppKit
import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import ImageIO
import QuartzCore
import UniformTypeIdentifiers
#if canImport(LakeportIOS)
import LakeportIOS
#endif

#if LAKEPORT_HAS_AUTOLINK_PLUGINS
@_silgen_name("lakeport_autolink_register_plugins")
private func lakeportAutolinkRegisterPlugins()
#endif

private func lakeportMacSha256Hex(_ data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
}

private func lakeportMacLoadVerifiedAsset(baseURL: URL, relativePath: String, expectedSha256: String) throws -> Data {
    guard NativeAppConfiguration.validRelativeAsset(relativePath) else {
        throw NativeAppConfiguration.Failure("invalid bundled asset path: \(relativePath)")
    }
    let fileURL = baseURL.appendingPathComponent(relativePath, isDirectory: false)
    let data = try Data(contentsOf: fileURL)
    let actualSha = lakeportMacSha256Hex(data)
    guard actualSha == expectedSha256 else {
        throw NativeAppConfiguration.Failure("asset SHA-256 mismatch for \(relativePath)")
    }
    return data
}

private func lakeportMacWritePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NativeAppConfiguration.Failure("failed to create PNG destination: \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NativeAppConfiguration.Failure("failed to finalize PNG: \(url.path)")
    }
}

private struct LakeportMacLaunchOptions {
    var headlessPNG: String?
    var postClickPNG: String?
    var clickPoint: CGPoint?
    var initialUrl: String?
    var width: Float?
    var height: Float?
    var scale: Float?
    var dark: Bool?

    static func parse(_ args: [String]) -> Self {
        var opts = Self()
        var i = 1
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--headless-png" where i + 1 < args.count:
                opts.headlessPNG = args[i + 1]; i += 2
            case "--post-click-png" where i + 1 < args.count:
                opts.postClickPNG = args[i + 1]; i += 2
            case "--url" where i + 1 < args.count:
                opts.initialUrl = args[i + 1]; i += 2
            case "--click" where i + 1 < args.count:
                let parts = args[i + 1].split(separator: ",")
                if parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) {
                    opts.clickPoint = CGPoint(x: x, y: y)
                }
                i += 2
            case "--width" where i + 1 < args.count:
                opts.width = Float(args[i + 1]); i += 2
            case "--height" where i + 1 < args.count:
                opts.height = Float(args[i + 1]); i += 2
            case "--scale" where i + 1 < args.count:
                opts.scale = Float(args[i + 1]); i += 2
            case "--dark":
                opts.dark = true; i += 1
            case "--light":
                opts.dark = false; i += 1
            default:
                i += 1
            }
        }
        return opts
    }
}

@MainActor
private struct LakeportMacLoadedBundle {
    let config: NativeAppConfiguration
    let lpcss: Data
    let backend: NativeCoreTextBackend
    let provider: NativeTextProvider

    static func load() throws -> Self {
        let baseURL = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        let configURL = baseURL.appendingPathComponent("lakeport-app.json", isDirectory: false)
        let configBytes = try Data(contentsOf: configURL)
        let cfg = try NativeAppConfiguration.decode(configBytes)
        guard cfg.platform == .macos else {
            throw NativeAppConfiguration.Failure("lakeport-app.json platform must be macos")
        }
        let lpcssData = try lakeportMacLoadVerifiedAsset(
            baseURL: baseURL,
            relativePath: cfg.stylesheet.path,
            expectedSha256: cfg.stylesheet.sha256
        )
        var faces: [NativeCoreTextFontFace] = []
        faces.reserveCapacity(cfg.fonts.count)
        for font in cfg.fonts {
            let fontData = try lakeportMacLoadVerifiedAsset(
                baseURL: baseURL,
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
        return Self(config: cfg, lpcss: lpcssData, backend: backend, provider: provider)
    }

    func makeLimits() -> NativeRuntimeSession.Limits {
        var limits = NativeRuntimeSession.Limits()
        limits.inputBytes = config.bufferLimits.input
        limits.publicBytes = config.bufferLimits.publicBytes
        limits.heldBytes = config.bufferLimits.held
        return limits
    }

    func makeEpoch() -> NativeEpoch {
        NativeEpoch(owner: config.hostEpoch[0], lifetime: config.hostEpoch[1], reload: config.hostEpoch[2])
    }
}

@MainActor
private final class LakeportMacContainerView: NSView {
    var onLayoutOrAppearanceChanged: (() -> Void)?

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        onLayoutOrAppearanceChanged?()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onLayoutOrAppearanceChanged?()
    }
}

@MainActor
private final class LakeportNativeMacAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var container: LakeportMacContainerView?
    private var textProvider: NativeTextProvider?
    private var surface: NativeAppKitSurface?
    private var session: NativeRuntimeSession?
    private var lastViewport: NativeViewport?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if LAKEPORT_HAS_AUTOLINK_PLUGINS
        lakeportAutolinkRegisterPlugins()
        #endif
        installMainMenu()
        bootstrapWindow()
        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let active = session, !active.isClosed {
            try? active.close()
        }
    }

    func windowDidResize(_ notification: Notification) {
        syncViewport()
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        syncViewport()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let appTitle = ProcessInfo.processInfo.processName
        appMenu.addItem(withTitle: "Quit \(appTitle)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    private func isDarkAppearance(for view: NSView) -> Bool {
        view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func makeViewport(size: NSSize, window: NSWindow, view: NSView) -> NativeViewport {
        let density = Float(max(1.0, window.backingScaleFactor))
        let w = Float(max(1.0, min(8192.0, size.width)))
        let h = Float(max(1.0, min(8192.0, size.height)))
        return NativeViewport(width: w, height: h, density: density, fontScale: 1.0, dark: isDarkAppearance(for: view))
    }

    private func bootstrapWindow() {
        do {
            let loaded = try LakeportMacLoadedBundle.load()
            self.textProvider = loaded.provider

            let initialSize = NSSize(width: CGFloat(loaded.config.window.width), height: CGFloat(loaded.config.window.height))
            let win = NSWindow(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = loaded.config.title
            win.delegate = self
            win.center()

            let root = LakeportMacContainerView(frame: NSRect(origin: .zero, size: initialSize))
            root.autoresizingMask = [.width, .height]
            win.contentView = root
            self.container = root
            self.window = win

            let viewport = makeViewport(size: root.bounds.size, window: win, view: root)
            let hostSurface = NativeAppKitSurface(viewport: viewport, text: loaded.backend)
            hostSurface.frame = root.bounds
            hostSurface.autoresizingMask = [.width, .height]
            let defaultTitle = loaded.config.title
            hostSurface.onRouterTitleChanged = { [weak win] routerTitle in
                guard let win else { return }
                let desired = (routerTitle?.isEmpty == false) ? routerTitle! : defaultTitle
                if win.title != desired {
                    win.title = desired
                }
            }
            root.addSubview(hostSurface)
            self.surface = hostSurface

            let runtimeSession = try NativeRuntimeSession(
                epoch: loaded.makeEpoch(),
                callbacks: loaded.provider.callbacks,
                viewport: viewport,
                stylesheet: loaded.lpcss,
                presenter: hostSurface,
                limits: loaded.makeLimits()
            )
            hostSurface.session = runtimeSession
            self.session = runtimeSession
            self.lastViewport = viewport

            root.onLayoutOrAppearanceChanged = { [weak self] in
                self?.syncViewport()
            }

            try runtimeSession.start()
            try runtimeSession.deliverInitialNavigateIfRouted(launchUrl: LakeportMacLaunchOptions.parse(CommandLine.arguments).initialUrl)
            win.makeKeyAndOrderFront(nil)
            win.makeFirstResponder(hostSurface)
        } catch {
            showFailure(String(describing: error))
        }
    }

    private func syncViewport() {
        guard let win = window, let root = container, let hostSurface = surface,
              let activeSession = session, activeSession.isStarted, !activeSession.isClosed else {
            return
        }
        if hostSurface.frame != root.bounds {
            hostSurface.frame = root.bounds
        }
        let next = makeViewport(size: root.bounds.size, window: win, view: root)
        if next == lastViewport {
            return
        }
        do {
            try hostSurface.replaceViewport(next)
            lastViewport = next
        } catch {
            fputs("lakeport-macos viewport update refused: \(error)\n", stderr)
        }
    }

    private func showFailure(_ message: String) {
        fputs("lakeport-macos bootstrap failed: \(message)\n", stderr)
        let win = window ?? NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Lakeport macOS Error"
        let field = NSTextField(wrappingLabelWithString: "Lakeport macOS failed closed:\n\(message)")
        field.textColor = .systemRed
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.frame = NSRect(x: 20, y: 20, width: 600, height: 200)
        win.contentView = field
        win.center()
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }
}

@MainActor
private func runHeadlessPNG(options: LakeportMacLaunchOptions, outPath: String) throws {
    #if LAKEPORT_HAS_AUTOLINK_PLUGINS
    lakeportAutolinkRegisterPlugins()
    #endif
    let loaded = try LakeportMacLoadedBundle.load()
    let w = max(1.0, min(8192.0, options.width ?? loaded.config.window.width))
    let h = max(1.0, min(8192.0, options.height ?? loaded.config.window.height))
    let scale = max(1.0, min(4.0, options.scale ?? 2.0))
    let dark = options.dark ?? false
    let viewport = NativeViewport(width: w, height: h, density: scale, fontScale: 1.0, dark: dark)

    let surface = NativeAppKitSurface(viewport: viewport, text: loaded.backend)
    let session = try NativeRuntimeSession(
        epoch: loaded.makeEpoch(),
        callbacks: loaded.provider.callbacks,
        viewport: viewport,
        stylesheet: loaded.lpcss,
        presenter: surface,
        limits: loaded.makeLimits()
    )
    surface.session = session
    defer { try? session.close() }
    try session.start()
    try session.deliverInitialNavigateIfRouted(launchUrl: options.initialUrl)

    guard let rawContents = surface.layer?.contents, CFGetTypeID(rawContents as CFTypeRef) == CGImage.typeID else {
        throw NativeAppConfiguration.Failure("NativeAppKitSurface did not publish a CGImage")
    }
    let image = rawContents as! CGImage
    try lakeportMacWritePNG(image, to: URL(fileURLWithPath: outPath))

    if let pt = options.clickPoint {
        let windowPt = surface.convert(pt, to: nil)
        guard let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: windowPt,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ), let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: windowPt,
            modifierFlags: [],
            timestamp: 0.05,
            windowNumber: 0,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) else {
            throw NativeAppConfiguration.Failure("failed to construct synthetic NSEvent for click verification")
        }
        surface.mouseDown(with: down)
        surface.mouseUp(with: up)

        if let postPath = options.postClickPNG {
            guard let postRaw = surface.layer?.contents, CFGetTypeID(postRaw as CFTypeRef) == CGImage.typeID else {
                throw NativeAppConfiguration.Failure("NativeAppKitSurface missing CGImage after click")
            }
            let postImage = postRaw as! CGImage
            try lakeportMacWritePNG(postImage, to: URL(fileURLWithPath: postPath))
        }
    }
}

@main
@MainActor
enum LakeportNativeMacAppMain {
    static func main() {
        let options = LakeportMacLaunchOptions.parse(CommandLine.arguments)
        if let outPath = options.headlessPNG {
            do {
                try runHeadlessPNG(options: options, outPath: outPath)
                exit(0)
            } catch {
                fputs("lakeport-macos headless failed: \(error)\n", stderr)
                exit(1)
            }
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = LakeportNativeMacAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
#endif
