# 263 — Apple iOS Simulator & macOS AppKit Hybrid Conformance Verification

- **Status**: Verified on `macos-vm` (`x86_64` macOS 26.7.2 + `iPhone 17e` iOS 26.5 Simulator); physical ARM64 iOS hardware and full VoiceOver screen-reader usability remain explicitly untested.
- **Closes**: `docs/implementation/259-hybrid-native-controls-and-input-hardening.md` post-fix iOS interactive `UNKNOWN` gate using an **actual compiled-Lean `.lp` application** (no synthetic C producer, no JS/remote fallback).
- **Scope**: Bounded to `packages/lakeport-ios/` and this evidence note.

## 1. Host, Toolchain, Device & Artifact Identity

| Component | Observed Identity |
|---|---|
| Remote Apple Host | `macos-vm` (`macOS 26.7.2`, build `25G332`, `x86_64`) |
| Xcode / SDKs / Swift | Xcode `26.6` (`17F113`), `MacOSX26.5.sdk`, `iPhoneSimulator26.5.sdk`, Swift `6.3.3` (`-swift-version 6 -strict-concurrency=complete -warnings-as-errors`) |
| iOS Simulator | `iPhone 17e` (`iOS 26.5`), UDID `9DB68F25-E924-4093-8BEE-B20493AA16A3`, driven via T3 `device_open` / `agent-device` + `device_screenshot` |
| Lean Toolchain (local Linux) | Lean `4.35.0` (commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) via `/home/ubuntu/.local/bin/lakeport prepare-native --target ios` |
| Conformance App Sources | `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/` (`src/App.lp`, `src/app.css`, `lakefile.toml`, `ios-plugin/ConformanceBadgePlugin.swift`) |
| AppKit Harness Source | `packages/lakeport-ios/Tests/Standalone/AppleAppKitHybridConformanceMain.swift` |

### Compiled Artifacts & Post-Link Symbol Gate

| Artifact | Size | SHA-256 |
|---|---|---|
| Generated `App.c` | `305,804 B` | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` |
| Generated `LakeportAppRoot.c` | `9,069 B` | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` |
| Compiled `bundle.lpcss` (96 native rules) | `14,162 B` | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` |
| macOS AppKit binary `AppleAppKitHybridConformance` (`x86_64-apple-macos14.0`) | `11 MiB` | `259b15ff382690c5c60217acee39afb1c776d08cf5e80c422c4b10e12d8670ce` |
| iOS Simulator executable `AppleHybridConformance.app/AppleHybridConformance` (`x86_64-apple-ios17.0-simulator`) | `11 MiB` | `de9f2ab8b22375ca8207736f4d988ccd6ef6288e9fc47290915f1abd013f6e84` |

Post-link `nm -gU` symbol gates passed on both executables:
- Required symbols present: `_lp_dev_module_api`, `_lakeport_create`, `_lakeport_step`, `_lp_native_frame_build`, `_lpam_create`, `_lpai_open` (plus `_lakeport_autolink_register_plugins` on iOS).
- Retired/synthetic symbols absent: `_lp_native_render_step`, `_lp_native_frame_emit_legacy`, `_lp_sim_fake`.
- Fail-closed transport epoch enforcement was also directly observed on iOS: launching with mismatched `hostEpoch: [1, 1, 1]` against `LakeportAppRoot.c`'s `[42, 1, 1]` failed closed on-screen with `Lakeport iOS failed closed: Refusal(reason: "Lean request refused: 0/1")` (`RJ_TRANSPORT / TR_EPOCH`) without any fallback. Updating `lakeport-app.json` to `hostEpoch: [42, 1, 1]` booted cleanly.

## 2. Real Bugs Discovered & Fixed in `packages/lakeport-ios/`

Testing an actual compiled-Lean `.lp` application (rather than a hand-crafted C fixture) uncovered **10 concrete defects** across `packages/lakeport-ios/`:

1. **Canonical `readOnly` ignored for compiled-Lean `<input>`** — `Sources/LakeportIOS/Session/NativeFrame.swift` (`isReadOnly`, lines 155–190) and `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` (line 245):
   - Compiled Lean encodes `readOnly` in `LP_CONTENT_INPUT` `extras[7]` (`LP_ELEMENT_BOOL`) rather than string attributes. Previously `isReadOnly` always evaluated to `false` on compiled-Lean apps. Fixed by reading `extras[7]` with attribute fallback.
2. **Headed `NativeValue` `<native-view props={...}>` vectors silently dropped** — `Sources/LakeportIOS/Session/NativeFrame.swift` (`attributes`, lines 192–296):
   - Compiled Lean serializes `props` values as headed `NativeValue` vectors (`[LP_ELEMENT_TAG(z), payload]` for null/bool/integer/string). Previously `attributes` expected raw scalar values and silently discarded every prop passed to `<native-view>`. Fixed to unwrap headed `NativeValue` vectors while retaining direct-value fallback.
3. **Broken heading & link role detection in accessibility descriptors** — `Sources/LakeportIOS/Session/NativeFrame.swift` (`isLink`) and `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` (lines 141–162, 187, 359–367):
   - Previously checked impossible `tagKind` integers (`16..21`, `23`) instead of `LP_TAG_KIND_H1..LP_TAG_KIND_H3` (`8...10`) and `LP_CONTENT_LINK`, and did not propagate container roles (`<h1>`/`<a>`) to child `LP_LN_TEXT` nodes. Fixed both tag/content checks and `inheritedRole` propagation.
4. **Empty `<button>` accessibility labels when text lives in child `LP_LN_TEXT`** — `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` (`collectDescendantText`, lines 141–162, 269):
   - Compiled Lean emits button captions as child `LP_LN_TEXT` nodes; added recursive descendant text collection when direct node text is empty.
5. **Dynamic validation error labels dropped for styled `<input>`** — `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift` (lines 288–296, 314):
   - `layout_native.c:8814` returns `error_height = 0.0f` for styled (`n->record != NULL`) inputs even when `ln->error_text` is populated, so the `errHeight > 0` gate suppressed all validation error labels. Removed that gate when `!frameNode.errorText.isEmpty`, deriving a fallback rect below the input. *(Note: because `layout_native.c` is outside this bounded package scope, reserving extra vertical flow margin in C layout remains a follow-up; see Section 6.)*
6. **AppKit bitmap vertical anchoring mismatch when `view.height > bitmap.height`** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift` (lines 78–80):
   - `NativeAppKitSurface` is a flipped `NSView` (`isFlipped == true`) whose backing layer has `contentsAreFlipped() == true`. Setting `layer?.contentsGravity = .topLeft` anchored the rasterized bitmap to the **bottom** of the view when the window/view height exceeded the bitmap height, leaving blank `(0, 0, 0)` space at the top. Changed to `.bottomLeft`, verified by pixel-sampling RGB `(29, 78, 216)` at both matched (`520x820`) and mismatched (`520x920`) sizes.
7. **macOS 26 `NSSecureTextField` KVO storm / hang during repeated frame sync** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift` (lines 325–359, 391–416, 449, 489–495):
   - Unconditional writes to `NSSecureTextField`/`NSTextField`/`NSTextView`/`NSButton`/error label properties triggered `SPSafariPlatformSupport` KVO re-entrancy on macOS 26. Guarded property updates with equality checks.
8. **Native-mount relayout dropped outside `DispatchQueue.main.async` drain loops** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift` (lines 553–564) and `Sources/LakeportIOS/Session/NativeBitmapSurface.swift` (lines 618–629):
   - Replaced `DispatchQueue.main.async` in `scheduleNativeMountSync` with `CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)` + `CFRunLoopWakeUp` so native-mount relayout drains reliably under `NSApp.run()`, UIKit, and `CFRunLoopRunInMode` harnesses.
9. **UIKit `UITextField` selection restoration & `readOnly` edit guard + opt-in app-shell plugin configurators** — `Sources/LakeportIOS/Session/NativeBitmapSurface.swift` (lines 461–496, 666–673), `Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift` (lines 20–45, 368–393), and `AppShell/LakeportNativeSimAppMain.swift` (lines 134–136):
   - Switched `UITextField` selection restoration to clamped UTF-16 integer offsets instead of stale `UITextRange` references; guarded `isEnabled`/`isSecureTextEntry` and `handleTextFieldEditingChanged` for `isReadOnly`; added opt-in `NativeAppleViewRegistry.registerAppShellConfigurator` / `applyAppShellConfigurators()` used exclusively by `LakeportNativeSimAppMain.swift` so standalone registries remain isolated per instance while autolinked plugins mount `<native-view>`s in the app shell.
10. **Spurious `.notEnabled` / `AXEnabled=false` on non-interactive headings and static text** — `Sources/LakeportIOS/Session/NativeAccessibilityBridge.swift` (lines 20–38, 104–123):
    - Live iOS 26.5 accessibility snapshots revealed `[disabled]` on every static text and heading because `layout_native.c` only sets `node.enabled = true` on interactive controls. Gated UIKit `.notEnabled` and AppKit `setAccessibilityEnabled(descriptor.enabled)` strictly to interactive roles (`.button`, `.link`), re-verifying on iOS that static text/headings no longer carry `[disabled]` while `"Disabled action"` still accurately reports `[disabled]`.

## 3. Proof Subjects & Lean Axiom Audit (Executed Definitions vs. Empirical Observations)

We strictly distinguish **(A) machine-checked Lean 4 theorems over the executed application definitions** from **(B) empirical Apple OS runtime observations**:

### A. Lean 4.35.0 Proofs Over Executed `App.applyEvent` / `App.applyEdit`

Audited via Lean 4.35.0 `#print axioms` against `app-src/.lakeport/build/ios/olean/App.olean`:

| Theorem (in `AppleHybridConformanceApp/src/App.lp`) | Axioms |
|---|---|
| `App.applyEvent_increment_clicks` | `[propext]` |
| `App.applyEvent_scrollClick_increments` | `[propext]` |
| `App.applyEvent_submitName_enter` | `[propext, Classical.choice, Quot.sound]` |
| `App.applyEvent_submitName_nonEnter` | `[propext]` |
| `App.applyEdit_name_updates` | *(none)* |
| `App.applyEdit_passcode_preserves_name` | *(none)* |
| `App.applyEvent_reset_restores_locked` | `[propext]` |

Zero `sorryAx`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`. These theorems prove state-transition properties of the executed Lean functions `App.applyEvent` and `App.applyEdit`; they do **not** prove UIKit, AppKit, CoreGraphics, CoreText, or iOS/macOS OS behavior.

### B. Empirical Verification Matrix (macOS AppKit & Live iOS 26.5 Simulator)

#### macOS AppKit Conformance Suite (`47/47 PASS`)

Command on `macos-vm`:
- Incremental SPM build: `swift build -j 2 --scratch-path ~/lakeport-tasks/apple-conformance-20261122/spm-build` -> `Build complete! (12.67s)`
- Conformance binary: `~/lakeport-tasks/apple-conformance-20261122/build-macos/AppleAppKitHybridConformance ~/lakeport-tasks/apple-conformance-20261122/stage/bundle.lpcss` -> `ALL_APPKIT_CONFORMANCE_CHECKS_PASSED`

Verified empirically on AppKit (`macOS 26.7.2`, `x86_64`):
- Compiled-Lean initial frame, `<native-view>` mount (`createCount=1`), decoded string/bool props (`ready="true"`, `status="clicks=0;enter=0;scroll=0"`), `native_mounted=true`, fallback text suppressed.
- Top banner exact RGB `(29, 78, 216)` sampled at both `520x820` and mismatched `520x920` (`contentsAreFlipped=true`, no vertical inversion or bottom-anchoring gap).
- Hit-test occlusion regression: all 6 stacked native controls (`name`, `passcode`, `locked`, `bio`, `Increment counter`, `Reset`) hit-test to their own native control rather than an occluding parent/scroll overlay.
- `readOnly` (`isEditable == false`), `NSSecureTextField`, dynamic validation error label (`"Name cannot be bad"` render + clear), Enter key (`E=1`), multiline `NSTextView`, disabled button refusal (`DH=0`).
- Selection preservation across round-trip (`NSRange(location: 2, length: 4)`), live `NSTextInputClient` IME composition (`かん` marked text holding `hasTransientInteraction == true`, committing `漢` clearing `hasTransientInteraction == false` and reaching Lean state).
- Same-epoch `replaceViewport` x2 preserving exact mounted `NSView` identity (`createCount=1`).
- `#scroll-box` overflow (`h=120.0, scrollH=264.0`), programmatic scroll (`144.0`), hit-testable scrolled `LakeportNSButton`, and click updating Lean state (`SC=1`).
- `NSAccessibility` children (`14` elements), heading with `AXHeading` subrole, visible `NSButton` labels.

#### Live iOS 26.5 Simulator Verification (`iPhone 17e`, UDID `9DB68F25-E924-4093-8BEE-B20493AA16A3`)

Driven end-to-end via T3 `device_open` bound `agent-device` CLI and visually inspected via `device_screenshot` (PNGs archived under `/home/ubuntu/.cache/lakeport/tasks/apple-conformance-20261122/evidence/`):

| Check | Live iOS Action (`agent-device`) | Observed Result | Screenshot |
|---|---|---|---|
| Initial portrait render, safe-area & orientation | `open dev.lakeport.applehybridconformance --relaunch` | Blue `#1d4ed8` banner immediately below safe area (no vertical flip, no safe-area overlap); `NV#1 upd=3 ready=true clicks=0;enter=0;scroll=0` green badge mounted; no fallback text; red footer at bottom | `01-initial-portrait.png` |
| Typing + dynamic validation error | `fill @e4 "bad"` | Status `N=bad\|...\|F=1\|...`; red `"Name cannot be bad"` error label rendered below Display name; `NV#1` preserved | `02-validation-error.png` |
| Valid input + Enter key | `fill @e4 "Alice"`, `press` keyboard `return` | Validation error cleared; `N=Alice\|...\|E=1\|...`; `NV#1` updated to `enter=1` | *(verified in AX snapshot)* |
| Secure `type="password"` | `fill @e5 "s3cr3t!"` | `PL=7`; 7 masked bullets rendered on screen; AX reports `[securetextfield] "Passcode"` with zero plaintext leak | `03-after-edits-and-scroll.png` |
| `readOnly={true}` protection | `fill @e6 "HACK"` | Refused (`TEXT_ENTRY_MISMATCH`: observed `"LOCKED-42"`); `L=LOCKED-42` unchanged in Lean state while text selection menu (`Select`, `Select All`) remains available | `03-after-edits-and-scroll.png` |
| Multiline `<textarea>` + Return | `fill @e7 "Line 1"`, `press` `return`, `type "Line 2"` | Placeholder hid; true newline `\n` entered (`B=Line 1\nLine 2`) and round-tripped through compiled Lean | `03-after-edits-and-scroll.png` |
| Enabled vs. disabled button | `press` `"Increment counter"`, `press` `"Disabled action"` | Enabled button incremented `C=1` and updated `NV#1` (`clicks=1`); disabled button kept `DH=0` unchanged | `03-after-edits-and-scroll.png` |
| Touch scroll + scrolled button click | `swipe 195 530 195 360`, `press` `"Scroll bottom action"` | `#scroll-box` scrolled from Rows 1–3 to Rows 4–5 + `"Scroll bottom action"` cleanly clipped inside container; tapping button updated `SC=1` and `NV#1` (`scroll=1`) | `03a-scrolled.png`, `03-after-edits-and-scroll.png` |
| Same-epoch orientation resize | `orientation landscape-left` | Clean landscape reflow, zero bitmap flip/safe-area mismatch, **exact `NV#1` preserved** (`upd=53 -> upd=54`, not `NV#2`) | `04-landscape.png` |
| Dark/light appearance change | `orientation portrait`, `settings appearance dark` | System background adapted, `replaceViewport(..., dark: true)` ran cleanly, **`NV#1` preserved** (`upd=56`) and scroll offset preserved | `05-dark-mode.png` |
| Reset + light restore | `press` `"Reset"`, `settings appearance light` | State reset to `N=\|PL=0\|L=LOCKED-42\|B=\|C=0\|E=0\|F=0\|SC=0\|DH=0`, textarea placeholder restored, `NV#1` preserved (`upd=60`) | *(verified in AX snapshot)* |
| Post-AX-fix rebuild verification | Rebuild + reinstall (`de9f2ab8...`), `open --relaunch`, `snapshot`, `press` `"Increment counter"` | Zero spurious `[disabled]` on headings/static texts (`LAKEPORT HYBRID CONFORMANCE`, status text, rows, footer); `"Disabled action"` still `[disabled]`; tap updates `C=1` and `NV#1` | `06-post-ax-fix-portrait.png` |

## 4. Resource Telemetry

- **Local Linux host**: `MemAvailable` observed between `31 GiB` and `49 GiB` (always `>= 16 GiB` floor); disk `/home/ubuntu/.cache/lakeport/tasks` free `62–69 GiB`.
- **Shared agent cgroup** (`app-t3code-agents.slice`, `memory.max = 59,889,623,040`): `memory.current` observed between `20.8 GB` and `34.3 GB` (headroom `25.6–39.1 GB`, always `>= 16 GiB`); `oom_kill = 11` unchanged throughout (0 new OOM kills).
- **Remote `macos-vm`**: `memory_pressure` system-wide free percentage `71–73%` (~17 GiB of 24 GiB); disk free `63 GiB`; compiler concurrency strictly capped at `-P 2` / `-j 2`.

## 5. Explicit Untested Boundaries & Follow-Up Observations

- **Physical ARM64 iOS device & provisioning**: Not tested; verification ran on `x86_64-apple-ios17.0-simulator` (`iPhone 17e`, iOS 26.5) with ad-hoc signing.
- **VoiceOver screen-reader usability**: Accessibility tree presence, labels, roles/subroles, and enabled/disabled traits were verified via `NSAccessibility` and iOS AX/XCTest snapshots, **not** interactive VoiceOver spoken-output/swipe-navigation ergonomics on a real device.
- **iOS hardware/CJK IME composition**: Live marked-text IME composition (`かん` -> `漢`) with `hasTransientInteraction` gating was exercised via `NSTextInputClient` on macOS AppKit; physical/CJK IME composition on iOS hardware was not tested beyond iOS software keyboard typing/return/multiline entry.
- **Validation error layout spacing for styled inputs (`layout_native.c:8814`)**: Our Swift fix in `NativeSceneDescriptors.swift` ensures validation error labels render when `ln->error_text` is non-empty, but because `layout_native.c` returns `0.0f` error height for styled (`n->record != NULL`) inputs and shared C files are outside this wave's bounded `packages/lakeport-ios/` scope, the rendered red error text (`"Name cannot be bad"`) sits tightly in the vertical margin above the next input (`02-validation-error.png`). Reserving styled error-text height in `layout_native.c` is a clean follow-up for a shared-C wave.
- **macOS `swift build` unhandled-file warning**: `Package.swift` explicitly compiles the 21 current Swift 6 files; 38 retired legacy Swift files remain in `Sources/LakeportIOS/` and emit SPM unhandled-file warnings (left untouched in this bounded verification wave).
