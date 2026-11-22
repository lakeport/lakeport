# Hybrid Native OS Controls on Apple (UIKit/AppKit) & Native Input/Scrolling Hardening across Linux, Windows, and Android

2026-11-19. Continues [255-apple-paint-resources-and-surface-gates.md](255-apple-paint-resources-and-surface-gates.md).

## Architectural Principle

Across all five native platforms, **the canonical ABI5 C11 CSS/layout engine (`lpcss_native.c` + `layout_native.c` + `native_style_engine.c`) remains the single source of truth** for box geometry, CSS v4 cascade, gradients, shadows, borders, transforms, clipping, and typography. No platform regresses to the retired ABI4 Swift CSS parser.

Instead of painting interactive inputs into flat pixels or duplicating CSS layout in platform widgets, Apple now uses a **hybrid native-view + ABI5 CSS paint** model (matching Android's existing native-control model) while Linux and Windows harden native text editing, IME, clipboard, smooth/precision scrolling, and accessibility directly on top of ABI5 frames.

---

## Summary of Changes by Platform

### 1. Apple Shared Model & Session (`packages/lakeport-ios/Sources/CLakeportLP2/`, `Sources/LakeportIOS/Session/`)
- **`CLakeportLP2/native_model.c` & `include/lp2_native_model.h`**:
  - Added canonical local interaction state (`lpam_set_interaction`), scroll offset tracking (`lpam_set_scroll`, `lpam_clear_scrolls`), mounted `<native-view>` tracking (`lpam_set_native_mounts` with fallback child suppression via `LpNativeFrameRequest.native_mounts`), and same-epoch local relayout (`lpam_prepare_relayout`) without invoking Lean or HMR cutover.
- **`NativeFrame.swift`**:
  - Exposed input/control/scroll/native-view metadata accessors (`rawText`, `placeholderText`, `errorText`, `errorHeight`, `isMultiline`, `isNativeMounted`, `scrollX`/`scrollY`, `userScrollX`/`userScrollY`, `scrollWidth`/`scrollHeight`, `scrollOffsetX`/`scrollOffsetY`, `cursorRawValue`, `nativeViewType`, `attributes`, `attribute(_:)`, `semanticLabel`, `nativeNode`).
  - Fixed `allNodes` to iterate `document.pointee.node_count`.
- **`NativeCoreGraphicsFrame.swift`**:
  - Added `nativeInputControls: Bool` and `nativeViewAdopter: Bool` flags to `init(assets:...)` so hybrid surfaces paint CSS input chrome (backgrounds, borders, shadows, radii) while skipping flat CG text/caret/error drawing when real UIKit/AppKit controls are mounted.
- **`NativeRuntimeSession.swift`**:
  - Exposed `setInteraction(...)`, `setScroll(...)`, `clearScrolls()`, `setNativeMounts(_:)`, and `relayoutInteraction()`.
  - Updated `hostHandoffSupported(allowNativeViews:)` so same-epoch `prepareStyle`/`commit(PreparedStyle)` (viewport/safe-area resizes & CSS updates) preserves mounted `<native-view>` instances while keeping HMR module replacement (`prepareReplacement`/`commit(PreparedReplacement)`) and active-composition/draft handoff gates strict.
- **`NativeBitmapSurface.swift`**:
  - Added `NativeHybridSceneSnapshot` to extract keyed `NativeInputDescriptor`, `NativeButtonDescriptor`, `NativeScrollDescriptor`, `NativeEmbeddedViewDescriptor`, and `NativeAccessibleDescriptor` lists directly from `NativePaintAssets` in canonical paint order.
  - Added `NativeAppleViewRegistry` (`UIView` on iOS, `NSView` on macOS) for `<native-view viewType="...">` factory/updater registration.
  - **`NativeUIKitSurface` (iOS)**:
    - Mounts keyed `LakeportUITextField` (with CSS padding `textInsets`, keyboard/autocorrect/spellcheck/autofill `UITextContentType`, password secure entry, `maxLength`, `readOnly`, IME `markedTextRange` composition protocol), `LakeportUITextView` (multiline + placeholder + IME), `LakeportUIScrollView` (120Hz rubber-band physics, momentum deceleration, scroll indicators, tap-status-bar-to-scroll-top, `lp_scroll_snap_resolve`), `LakeportUIButton` (transparent hit/a11y overlay over ABI5 CSS button paint), and `<native-view>` `UIView` subviews inside rounded/transformed clip hosts.
    - Multi-touch `touchesBegan/Moved/Ended/Cancelled`, `UIPinchGestureRecognizer`, `UILongPressGestureRecognizer`, directional `UISwipeGestureRecognizer`, keyboard avoidance (`keyboardWillChangeFrameNotification`), `safeAreaInsetsDidChange` callback, and unified VoiceOver `accessibilityElements`.
  - **`NativeAppKitSurface` (macOS)**:
    - Mounts keyed `LakeportNSTextField` / `LakeportNSSecureTextField`, `NSScrollView` + `LakeportNSTextView` (`NSTextInputClient` IME/spellcheck/undo), `LakeportNSButton`, and `<native-view>` `NSView` subviews.
    - Native trackpad momentum/elastic scrolling + `lp_scroll_snap_resolve`, CSS `NSCursor` mapping, `:hover`/`:active`/`:focus` pseudo-class relayout via `NSTrackingArea`, and unified `NSAccessibility` children.

### 2. macOS Host Shell (`packages/lakeport-desktop/macos/`)
- **`LakeportNativeMacAppMain.swift`**:
  - Wired `NativeAppKitSurface` inside an `NSWindow` with live resize -> `replaceViewport` propagation, backing-scale change handling, `NativeAppleViewRegistry` forwarding, and graceful shutdown.

### 3. Linux GTK4 Host (`packages/lakeport-desktop/linux/`)
- **`lakeport_linux_host.c`**:
  - Hardened GTK4 `GtkIMMulticontext` IME preedit/commit, selection/caret/word-jump/clipboard (`GdkClipboard` Ctrl+C/X/V + headless re-entrancy fix in `host_edit_insert_sanitized`), post-edit mirror pointer refresh (`&app->mirror` in `host_edit_replace_range`), smooth/kinetic scroll + `lp_scroll_snap_resolve`, and GTK4/AT-SPI focus sync (`host_a11y_sync_focus` reading latest `app->frame`).
- **`tests/native_controls_input_test.c`**:
  - Added dedicated regression suite covering selection, clipboard, word-jump, IME composition, scroll, and accessibility focus under plain and ASan/UBSan/LSan builds.

### 4. Windows Win32/Direct2D Host (`packages/lakeport-desktop/windows/`)
- **`render_d2d.h`, `render_d2d.cpp`, `lakeport_windows_host.cpp`**:
  - Added Direct2D input selection highlight, IME preedit underline, and caret rendering.
  - Added UTF-8 caret/selection/word-jump/clipboard editing (`Ctrl+A/C/X/V`, `Shift+Arrow`, `Ctrl+Arrow`), dynamic `imm32.dll` IME (`WM_IME_STARTCOMPOSITION`/`WM_IME_COMPOSITION`/`WM_IME_ENDCOMPOSITION` + composition window placement + Win32 caret), precision touchpad vs smooth wheel scroll with `lp_scroll_snap_resolve`, and dynamic `uiautomationcore.dll` + `oleaut32.dll` COM UI Automation provider (`WM_GETOBJECT`) with zero extra static `.lib` link dependencies.

### 5. Android Renderer (`packages/lakeport-android/java/dev/lakeport/runtime/ui/`)
- **`NativeSemantic.java` & `LakeportAndroidRenderer.java`**:
  - Hardened `EditText` with IME composing-span guard (`BaseInputConnection.getComposingSpanStart/End`) and full selection range preservation across ABI5 frame reconciliations, `OnEditorActionListener`, `InputType`/IME options, API 26+ `setAutofillHints`, `AccessibilityDelegate` announcements, nested scroll handling, and rounded `ViewOutlineProvider` clipping for `<native-view>` subviews.

---

## Live Runtime Bugs Caught & Fixed During Real-Device Verification

1. **iOS & macOS full-viewport clip host touch/click occlusion (`NativeBitmapSurface.swift`)**:
   - *Symptom*: Live `agent-device fill @e4 "Ada"` on `iPhone 17e` failed with `TEXT_ENTRY_MISMATCH: expected "Ada", observed ""`.
   - *Root cause*: `LakeportUIClipHostView` and `LakeportNSClipHostView` set `frame = desc.clipRect` (which defaults to the full viewport when no ancestor overflow clip exists) without pass-through `hitTest`, and `NativeUIKitSurface.controlsLayerHost` was a plain `UIView` above `scrollLayerHost`. As a result, the topmost mounted control host occluded earlier inputs and blocked `UIScrollView` touches.
   - *Fix*: Added `LakeportUIPassThroughView` for `scrollLayerHost`/`controlsLayerHost`, pass-through `hitTest` on both `LakeportUIClipHostView` and `LakeportNSClipHostView`, tightened non-transformed clip host bounds to `clipRect.intersection(contentFrame)`, and sized UIKit inputs to `desc.boxFrame` with CSS padding `textInsets` / `textContainerInset`.
2. **iOS `CALayer.contentsGravity` vertical flip mismatch (`NativeBitmapSurface.swift`)**:
   - *Symptom*: On `iPhone 17e`, when `hostSurface.frame` adjusted for `safeAreaInsets`, the ABI5 `CGImage` anchored to the bottom-left and shifted upward into the status bar (~93pt vertical offset relative to UIKit subviews).
   - *Root cause*: `UIView.layer` has `contentsAreFlipped() == true` while `CALayer.contentsGravity` uses unflipped Y-up names, so `.topLeft` anchored to bottom-left.
   - *Fix*: Changed `NativeUIKitSurface` to `layer.contentsGravity = .bottomLeft` and `clipsToBounds = true` (and `layer?.masksToBounds = true` on `NativeAppKitSurface`).
3. **Same-epoch viewport resize refused while `<native-view>` mounted (`NativeRuntimeSession.swift`)**:
   - *Symptom*: `hostSurface.replaceViewport(vp)` after `safeAreaInsetsDidChange()` was refused when a `<native-view>` was present on the page, leaving the initial full-screen `CGImage` dimensions stale.
   - *Root cause*: `prepareStyle` / `commit(PreparedStyle)` called `hostHandoffSupported()` which rejected any mounted `<native-view>` (intended for cross-epoch HMR replacement, not same-epoch resize).
   - *Fix*: Parameterized `hostHandoffSupported(allowNativeViews:)` so same-epoch viewport/style relayout preserves mounted `<native-view>` instances while HMR module replacement keeps its strict handoff gate.
4. **Linux GTK4 clipboard paste re-entrancy & post-edit mirror invalidation (`lakeport_linux_host.c`)**:
   - Caught by ASan/UBSan/LSan headless GTK input tests; fixed via `host_edit_insert_sanitized`, reading `&app->mirror` post-edit, and reading latest `app->frame` in `host_a11y_sync_focus`.

---

## Verification Matrix

> **Evidence taxonomy & reconciliation note (2026-11-22, baseline `850eee95`):** None of the host C/C++/Swift/Java UI checks below are Lean 4 kernel proofs; no theorems cover platform widget, IME, or accessibility glue. Earlier `Proved` labels in this table were misapplied to compile, sanitizer, and empirical runs and have been relabeled honestly below while preserving the dated 2026-11-19 observations. At pinned baseline `850eee95`, the historical `hue2rgb` missing-symbol link blocker is no longer present in `packages/` (`0` occurrences) and MSVC compiles `lpcss_native.c` + the Windows host cleanly through M9f ([doc 258](258-css-native-pathway.md)); however, **both** post-fix iOS interactive touch/VoiceOver verification and interactive Win32/D2D runtime execution remain **unrun**. See [263 — Completion Register](263-completion-register-and-plan.md).

| Platform / Suite | Status (Empirical / Build — Not Lean-Proved) | Evidence (2026-11-19 run unless noted) |
| --- | --- | --- |
| **Linux GTK4** (`native_controls_input_test`, `run_gtk_input_tests.sh`, `run_owning_host_frame_tests.sh`) | **Runtime / Sanitizer-Verified** | Passed plain + ASan/UBSan/LSan (`-Wall -Wextra -Werror`), 6 + 53 captures, 0 leaks. |
| **Android** (`packages/lakeport-android/test-owning-frames.sh`) | **Compile / JNI / NDK-Verified** | Passed javac + Android SDK + JNI C frame tests + ASan/UBSan + NDK arm64/x86_64 API24. Physical arm64 device input/TalkBack remains unrun. |
| **macOS AppKit** (`swift build -Xswiftc -warnings-as-errors` + live `mac-hybrid-verify` on `macos-vm`) | **Build / Live-Verified** | Zero warnings/errors; live `NSWindow` + `NativeAppKitSurface` verified `NSTextField=1`, `NSSecureTextField=1`, `NSTextView=1`, `NSButton=1`, `NativeView=1 (preserved-on-resize)`, `HitTest=4/4`, `A11yChildren=10`, `CGImage=880x1360` -> `920x1400` -> `880x1360`, `liveRoundTrip='Hello, Ada \| clicks: 1'`, and visual PNG inspection. |
| **iOS Simulator build & install** (`LakeportHybridDemo.app`, `x86_64-apple-ios17.0-simulator`, Swift 6 strict concurrency `-warnings-as-errors`) | **Build / Install-Verified (pre-fix live run)** | Built warning-free and installed onto `iPhone 17e` (iOS 26.5, `9DB68F25-E924-4093-8BEE-B20493AA16A3`). Initial live run observed real UIKit `UITextField`, `NSSecureTextField`/`securetextfield`, `UITextView`, `UIButton`, hosted `<native-view>` `UIView`, and VoiceOver elements in the accessibility tree and caught Bugs 1–3 above. |
| **iOS Simulator post-fix interactive re-check** (`iPhone 17e` via T3 `device_screenshot` / `agent-device`) | **Unrun / Blocked by remote device hub** | Rebuilt & reinstalled fixed `.app` cleanly, then T3 `device_screenshot` returned `"Device screenshot failed: The device hub could not complete the request"` and `agent-device` timed out (`Error (COMMAND_FAILED): Daemon request timed out` / `Runner did not accept connection`). Per device rules, did not bypass the hub via `simctl`/SSH; post-fix iOS interactive touch/VoiceOver/screenshot verification remains **unrun** as of 2026-11-22 (`850eee95`) until the `macos-vm` device hub recovers. |
| **Windows Win32/D2D** (`render_d2d.obj`, `lakeport_windows_host.obj` via MSVC on `windows-dev`) | **Compile-Verified / Runtime Unrun** | *2026-11-19 historical note:* Both `render_d2d.obj` (0 errors, 0 warnings) and `lakeport_windows_host.obj` (0 errors) compiled cleanly under MSVC; final standalone `.exe` link then hit an unrelated missing `hue2rgb` symbol in CSS M8f-owned `lpcss_native.c`. *2026-11-22 (`850eee95`) update:* `hue2rgb` is no longer present in `packages/` and MSVC compiles `lpcss_native.c` + Windows host cleanly through M9f, but **interactive Win32/D2D runtime execution** (IME, clipboard, scroll snap, UIA `WM_GETOBJECT`, D2D caret/selection) remains **unrun**. |
