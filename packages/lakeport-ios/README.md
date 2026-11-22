# `lakeport-ios`

Native Apple (iOS UIKit & macOS AppKit) ABI5 / Wire Schema 3 host package for Lakeport.

`lakeport-ios` links directly against the canonical C11 ABI5 engine (`CLakeportLP2`: `native_instance.c`, `native_model.c`, and shared C11 CSS/layout/wire/projection sources), shapes text through CoreText (`NativeCoreTextBackend` + `NativeTextProvider`), renders via CoreGraphics + CoreAnimation (`NativeCoreGraphicsFrame` + `NativeBitmapRasterizer`), clocks animations and momentum with real `CADisplayLink` (iOS) / `NSView.displayLink` + `CVDisplayLink` (macOS), and hosts keyed native UIKit/AppKit hybrid controls (`UITextField`/`UITextView`/`UIScrollView`/`UIButton`, `NSTextField`/`NSTextView`/`NSButton`, and per-instance `<native-view>` registries) with zero `WKWebView` usage.

---

## Package Layout

- `Package.swift` — Swift 6.0 package (`CLakeportLP2`, `LakeportIOS`) with `-strict-concurrency=complete -warnings-as-errors`.
- `Sources/CLakeportLP2/`
  - `include/lp2_native_instance.h`, `native_instance.c` — ABI5 64-bit byte bridge with per-slot thread ownership and mutex-protected instance/module tables.
  - `include/lp2_native_model.h`, `native_model.c` — Canonical C11 session model, mirror, and frame builder bridge.
  - `include/lp2_native_paint.h`, `shared/` — Shared C11 CSS cascade, Flexbox/Grid layout, wire schema 3, and paint-facts engines.
- `Sources/LakeportIOS/Session/`
  - `NativeAppConfiguration.swift`, `NativeRuntimeClient.swift`, `NativeElementEvent.swift`, `NativeFrame.swift`, `NativeRuntimeSession.swift` — ABI5 session lifecycle, wire events, and HMR replacement staging.
  - `NativeTextProvider.swift`, `NativeFontFamilies.swift`, `NativeCoreTextBackend.swift`, `NativeCoreTextFonts.swift` — CoreText font loading and text shaping provider.
  - `NativePaintAssets.swift`, `NativeCoreGraphicsFrame.swift` — Prepared paint assets and CoreGraphics frame rasterization.
  - `NativeSceneDescriptors.swift` — Immutable hybrid scene descriptors and pointer/hit-test helpers.
  - `NativeDisplayClock.swift` — `CADisplayLink` (iOS) and `NSView.displayLink` / `CVDisplayLink` (macOS) frame clock that runs only while animations or scroll deceleration are active.
  - `NativeBitmapRasterizer.swift` — CoreAnimation scroll-offset sublayer compositor and cached backing layer manager.
  - `NativeHybridOverlayHost.swift` — Per-instance `NativeAppleViewRegistry` and keyed UIKit/AppKit control wrappers.
  - `NativeGestureCoordinator.swift` — Disambiguated pan, long-press, pinch, rotation, and swipe gesture coordination for UIKit and AppKit.
  - `NativeAccessibilityBridge.swift` — Unified VoiceOver (`UIAccessibilityElement`) and macOS `NSAccessibilityElement` bridge.
  - `NativeBitmapSurface.swift` — `NativeUIKitSurface` and `NativeAppKitSurface` orchestration hosts.
- `Sources/LakeportIOS/Hmr/` — Signed Mach-O HMR manifest verification (`AppleHmrManifest.swift`) and coordinator (`AppleHmrCoordinator.swift`).
- `AppShell/LakeportNativeSimAppMain.swift` — `@main` iOS UIKit ABI5 application shell.
- `Tests/Standalone/` — Standalone C11 and SwiftPM validation suites.
