// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The framework compiles independently of an application. An executable must
// link its actual compiled Lean root/runtime table (lp_dev_module_api). There
// is no default synthetic root, miniature Lean runtime or retired ABI adapter.
let env = ProcessInfo.processInfo.environment
let development = env["LP_APPLE_NATIVE_DEV"] == "1"
var cSettings: [CSetting] = [.define("_POSIX_C_SOURCE", to: "200809L", .when(platforms: [.linux])),
                           .define("_DARWIN_C_SOURCE", to: "1", .when(platforms: [.iOS, .macOS])),
                           .unsafeFlags(["-std=c11", "-Wall", "-Wextra", "-Werror"])]
var swiftSettings: [SwiftSetting] = [.unsafeFlags(["-strict-concurrency=complete", "-warnings-as-errors"])]
if development {
    cSettings.append(.define("LP_APPLE_NATIVE_DEV", to: "1"))
    swiftSettings.append(.define("LP_APPLE_NATIVE_DEV"))
}
var linkerSettings: [LinkerSetting] = [
    .linkedLibrary("pthread"), .linkedLibrary("m"),
    .linkedLibrary("dl", .when(platforms: [.linux])),
    .linkedLibrary("c++", .when(platforms: [.iOS, .macOS])),
    .linkedFramework("CoreText", .when(platforms: [.iOS, .macOS])),
    .linkedFramework("CoreGraphics", .when(platforms: [.iOS, .macOS])),
    .linkedFramework("ImageIO", .when(platforms: [.iOS, .macOS])),
    .linkedFramework("QuartzCore", .when(platforms: [.iOS, .macOS])),
    .linkedFramework("UIKit", .when(platforms: [.iOS])),
    .linkedFramework("AppKit", .when(platforms: [.macOS]))
]
if let archive = env["LP_APPLE_APPLICATION_ARCHIVE"] {
    precondition(archive.hasPrefix("/") && archive.hasSuffix(".a") && FileManager.default.fileExists(atPath: archive),
                 "LP_APPLE_APPLICATION_ARCHIVE must name an existing absolute compiled Lean application/runtime archive")
    linkerSettings.append(.unsafeFlags([archive]))
}

let package = Package(
    name: "LakeportIOS",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "LakeportIOS", targets: ["LakeportIOS"])],
    targets: [
        .target(name: "CLakeportLP2", path: "Sources/CLakeportLP2",
                exclude: ["lean_mini_rt.c", "lp2_ios_adapter.c", "lpst_ios_demo_root.c"],
                sources: ["native_instance.c", "native_model.c", "shared"],
                publicHeadersPath: "include", cSettings: cSettings, linkerSettings: linkerSettings),
        .target(name: "LakeportIOS", dependencies: ["CLakeportLP2"], path: "Sources/LakeportIOS",
                sources: ["Session/LakeportApplicationContext.swift",
                          "Session/LakeportOwnerScope.swift",
                          "Session/LakeportPluginRegistry.swift",
                          "Session/LakeportPushEvents.swift",
                          "Session/NativeAppConfiguration.swift",
                          "Session/NativeRuntimeClient.swift", "Session/NativeElementEvent.swift",
                          "Session/NativeFrame.swift", "Session/NativeRuntimeSession.swift",
                          "Session/NativeTextProvider.swift", "Session/NativeFontFamilies.swift",
                          "Session/NativePaintAssets.swift",
                          "Session/NativeCoreGraphicsFrame.swift",
                          "Session/NativeSceneDescriptors.swift",
                          "Session/NativeDisplayClock.swift",
                          "Session/NativeBitmapRasterizer.swift",
                          "Session/NativeHybridOverlayHost.swift",
                          "Session/NativeGestureCoordinator.swift",
                          "Session/NativeAccessibilityBridge.swift",
                          "Session/NativeBitmapSurface.swift",
                          "Session/NativeAppKitSurface.swift",
                          "Session/NativeCoreTextBackend.swift", "Session/NativeCoreTextFonts.swift",
                          "Hmr/AppleHmrManifest.swift", "Hmr/AppleHmrCoordinator.swift"],
                swiftSettings: swiftSettings)
    ]
)
