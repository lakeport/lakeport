# Apple iOS Simulator & macOS AppKit Hybrid Conformance Verification

- **Status**: Verified on `macos-vm` (`x86_64` macOS 26.7.2 + `iPhone 17e` / `iPhone 17` iOS 26.5 Simulators) using an **actual compiled-Lean `.lp` application** (no synthetic C producer, no JS/remote fallback). **Unresolved / unrun gates remain**: styled validation-error C-layout overlap (`layout_native.c:8814`, shared-C follow-up), interactive VoiceOver spoken/gesture usability, physical ARM64 iOS hardware & provisioning, and iOS hardware/CJK IME composition.
- **Closes (Bounded)**: Simulated touch, keyboard text entry/Return, secure password masking, `readOnly` edit refusal, multiline `<textarea>`, enabled/disabled buttons, clipped touch-scroll, same-epoch rotation/appearance `<native-view>` identity preservation, macOS AppKit hybrid + `NSTextInputClient` IME checks, and iOS/AppKit accessibility tree presence/role/trait checks for `docs/implementation/259-hybrid-native-controls-and-input-hardening.md`. Does **not** close VoiceOver spoken/gesture ergonomics, physical iOS hardware, iOS CJK IME, or styled validation-error vertical layout reservation (see Sections 5–6).
- **Scope**: Bounded to `packages/lakeport-ios/` and this evidence note.
- **Relocation Receipt (Prefix `263` Collision Resolution)**: Relocated verbatim via `git mv` from `docs/implementation/263-apple-ios-appkit-hybrid-conformance.md` (which collided with the existing `263` completion-register prefix) to `docs/implementation/apple-hybrid-input-conformance.md` before wording and review-repair updates:
  - Pre-relocation `docs/implementation/263-apple-ios-appkit-hybrid-conformance.md` SHA-256: `73fdff4bb57903af0861506020ce831e68290aafb88496e02e2c9928fbb755b3`
  - Post-relocation `docs/implementation/apple-hybrid-input-conformance.md` (pre-edit) SHA-256: `73fdff4bb57903af0861506020ce831e68290aafb88496e02e2c9928fbb755b3`

## 1. Host, Toolchain, Device & Artifact Identity

| Component | Observed Identity |
|---|---|
| Remote Apple Host | `macos-vm` (`macOS 26.7.2`, build `25G332`, `x86_64`) |
| Xcode / SDKs / Swift | Xcode `26.6` (`17F113`), `MacOSX26.5.sdk`, `iPhoneSimulator26.5.sdk`, Swift `6.3.3` (`-swift-version 6 -strict-concurrency=complete -warnings-as-errors`) |
| iOS Simulators | Initial wave: `iPhone 17e` (`iOS 26.5`), UDID `9DB68F25-E924-4093-8BEE-B20493AA16A3`; Review re-verification: `iPhone 17` (`iOS 26.5`), UDID `B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351` (driven via T3 `device_open` / `agent-device` + `device_screenshot`; `iPhone 17e` was occupied by an external session and left untouched) |
| Lean Toolchain (initial generation) | Lean `4.35.0` (commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) via `/home/ubuntu/.local/bin/lakeport prepare-native --target ios` |
| Conformance App Sources | `packages/lakeport-ios/Tests/Standalone/AppleHybridConformanceApp/` (`src/App.lp`, `src/app.css`, `lakefile.toml`, `ios-plugin/ConformanceBadgePlugin.swift`) |
| Durable Runner & Test Harnesses | `packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh`, `AppleHybridUnitRegressionMain.swift`, `AppleAppKitHybridConformanceMain.swift` |

### Compiled Artifacts, Fresh vs. Reused Bindings & Post-Link Symbol Gate

#### A. Initial Commit (`6dde046a`) Receipts (Preserved Intact)

| Artifact | Size | SHA-256 |
|---|---|---|
| Generated `App.c` | `305,804 B` | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` |
| Generated `LakeportAppRoot.c` | `9,069 B` | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` |
| Compiled `bundle.lpcss` (96 native rules) | `14,162 B` | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` |
| macOS AppKit binary `AppleAppKitHybridConformance` (`x86_64-apple-macos14.0`, initial `6dde046a`) | `11 MiB` | `259b15ff382690c5c60217acee39afb1c776d08cf5e80c422c4b10e12d8670ce` |
| iOS Simulator executable `AppleHybridConformance.app/AppleHybridConformance` (`x86_64-apple-ios17.0-simulator`, initial `6dde046a`) | `11 MiB` | `de9f2ab8b22375ca8207736f4d988ccd6ef6288e9fc47290915f1abd013f6e84` |

#### B. Post-Review-Repair Rebuild Receipts (`run_apple_hybrid_conformance.sh --jobs 2 --ios-app`)

`src/App.lp` (`0b8c9b5d3ccf73c30c42bcccf09ec6eea249c6263042847269b11b0e73f1a653`) and `src/app.css` (`2cab776d0226193d7214cb13e7e24101c7460d602ff367971044cab888cf927e`) were unchanged during review repairs, so the runner hash-verified and reused the unchanged generated Lean C and framework archives while compiling all Swift and C host sources fresh:

| Category | Artifact | SHA-256 |
|---|---|---|
| Fresh Host Sources | Manifest of 118 `packages/lakeport-ios/` Swift/C/header/test/runner sources (`fresh-sources-sha256.json`) | `331e411cae1c07e9050bb5de72060ae1320e3187e2b00134e6138f9bf1475594` |
| Reused Verified Lean C | `App.c` (verified against prior receipt before compile) | `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e` |
| Reused Verified Lean C | `LakeportAppRoot.c` (verified against prior receipt before compile) | `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3` |
| Reused Verified Assets | `bundle.lpcss` (96 native rules, verified before run) | `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415` |
| Reused Lean Closure Archives | `fw-macos.a` (`x86_64-apple-macos`) / `fw-ios.a` (`x86_64-apple-ios-simulator`) | `ab0776d91d2f60112bc3074b068a1d85163eaec8562d5a77e7bc46b73e07a975` / `e13589869d9a0dfb7824982c5d299cd1a4529050893201957174766362e1099d` |
| Built Fresh Output | `AppleHybridUnitRegression` (`x86_64-apple-macos`, `68/68 PASS`) | `407520a2cc4a9b3023298a349f924f40e764f36812723c30ddd186ffd2f520e9` |
| Built Fresh Output | `AppleAppKitHybridConformance` (`x86_64-apple-macos`, `51/51 PASS`) | `5aa2da4488688a4873dbde8e1f7455382621f29ef93e5f1ff278f9513ea02e38` |
| Built Fresh Output | `AppleHybridConformance.app/AppleHybridConformance` (`x86_64-apple-ios17.0-simulator`, pre-codesign / post-codesign) | `68164bf7992b1e0a668a5f79523558ae9895aa04f458b2a5122afd976118ce55` / `ee840182683ca7fd989c07dcbf25e2e77fc1195e86ec658c35574e7d7afd244e` |

Post-link `nm -gU` symbol gates passed on both fresh executables (`appkit` and `ios`):
- Required symbols present: `_lp_dev_module_api`, `_lakeport_create`, `_lakeport_step`, `_lp_native_frame_build`, `_lpam_create`, `_lpai_open` (plus `_lakeport_autolink_register_plugins` on iOS).
- Retired/synthetic/dev-loader symbols absent: `lp_dev_module_load`, `dlopen`, `lean_mini`, `LpstIosDemoRoot`, `lp2i_`, `_lp_native_render_step`, `_lp_native_frame_emit_legacy`, `_lp_sim_fake`.
- Fail-closed transport epoch enforcement was directly observed on iOS in the initial run: launching with mismatched `hostEpoch: [1, 1, 1]` against `LakeportAppRoot.c`'s `[42, 1, 1]` failed closed on-screen with `Lakeport iOS failed closed: Refusal(reason: "Lean request refused: 0/1")` (`RJ_TRANSPORT / TR_EPOCH`) without any fallback. Updating `lakeport-app.json` to `hostEpoch: [42, 1, 1]` booted cleanly.

## 2. Real Bugs Discovered & Fixed in `packages/lakeport-ios/`

### A. Initial Conformance Wave (`6dde046a`) — 10 Defects Fixed

1. **Canonical `readOnly` ignored for compiled-Lean `<input>`** — `Sources/LakeportIOS/Session/NativeFrame.swift` (`isReadOnly`) and `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift`:
   - Compiled Lean encodes `readOnly` in `LP_CONTENT_INPUT` `extras[7]` (`LP_ELEMENT_BOOL`) rather than string attributes. Fixed by reading `extras[7]` with attribute fallback.
2. **Headed `NativeValue` `<native-view props={...}>` vectors silently dropped** — `Sources/LakeportIOS/Session/NativeFrame.swift`:
   - Compiled Lean serializes `props` values as headed `NativeValue` vectors (`[LP_ELEMENT_TAG(z), payload]`). Initial fix unwrapped scalar tags `0..3`; review repair (Section 2B.1) extended this to all canonical ABI5 tags `0..5` with explicit typed vs. flat-projection contracts.
3. **Broken heading & link role detection in accessibility descriptors** — `Sources/LakeportIOS/Session/NativeFrame.swift` and `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift`:
   - Replaced impossible `tagKind` integers (`16..21`, `23`) with canonical tag/content checks; review repair (Section 2B.3) expanded this to full `h1..h6` `ContainerTag`/`TextTag` support and container-level AX grouping to avoid duplicate multi-span reads.
4. **Empty `<button>` accessibility labels when text lives in child `LP_LN_TEXT`** — `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift`:
   - Compiled Lean emits button captions as child `LP_LN_TEXT` nodes; added descendant text collection (refined in review repair to skip hidden/unlaid-out/native-mounted descendants).
5. **Dynamic validation error labels dropped for styled `<input>`** — `Sources/LakeportIOS/Session/NativeSceneDescriptors.swift`:
   - `layout_native.c:8814` returns `error_height = 0.0f` for styled (`n->record != NULL`) inputs even when `ln->error_text` is populated, so the `errHeight > 0` gate suppressed all validation error labels. Removed that gate when `!frameNode.errorText.isEmpty`, deriving a fallback rect below the input (and wrapped in scroll-clip hosts during review repair). **This does not fix the shared-C vertical flow reservation defect; see Section 5 (Unresolved Gates).**
6. **AppKit bitmap vertical anchoring mismatch when `view.height > bitmap.height`** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift`:
   - `NativeAppKitSurface` is a flipped `NSView` (`isFlipped == true`) whose backing layer has `contentsAreFlipped() == true`. Changed `layer?.contentsGravity` from `.topLeft` to `.bottomLeft`, verified by pixel-sampling RGB `(29, 78, 216)` at both matched (`520x820`) and mismatched (`520x920`) sizes.
7. **macOS 26 `NSSecureTextField` KVO storm / hang during repeated frame sync** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift`:
   - Guarded `NSSecureTextField`/`NSTextField`/`NSTextView`/`NSButton`/error label property writes with equality checks to prevent `SPSafariPlatformSupport` KVO re-entrancy on macOS 26.
8. **Native-mount relayout dropped outside `DispatchQueue.main.async` drain loops** — `Sources/LakeportIOS/Session/NativeAppKitSurface.swift` and `Sources/LakeportIOS/Session/NativeBitmapSurface.swift`:
   - Replaced `DispatchQueue.main.async` in `scheduleNativeMountSync` with `CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)` + `CFRunLoopWakeUp` (refined in review repair to read the latest `mountedNativeIds` at execution time instead of capturing a stale snapshot).
9. **UIKit `UITextField` selection restoration & `readOnly` edit guard + opt-in app-shell plugin configurators** — `Sources/LakeportIOS/Session/NativeBitmapSurface.swift`, `Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift`, and `AppShell/LakeportNativeSimAppMain.swift`:
   - Switched `UITextField` selection restoration to clamped UTF-16 integer offsets; guarded `isEnabled`/`isSecureTextEntry`/`handleTextFieldEditingChanged` for `isReadOnly`; added opt-in `NativeAppleViewRegistry` app-shell configurators (hardened in review repair with keyed replacement, unregistration/unload release, and honest process-global documentation).
10. **Spurious `.notEnabled` / `AXEnabled=false` on non-interactive headings and static text** — `Sources/LakeportIOS/Session/NativeAccessibilityBridge.swift`:
    - Gated UIKit `.notEnabled` and AppKit `setAccessibilityEnabled(descriptor.enabled)` strictly to interactive roles (`.button`, `.link`), eliminating `[disabled]` on static text and headings while preserving `[disabled]` on `"Disabled action"`.

### B. Independent Review Repairs Applied Before Integration

1. **Full ABI5 `NativeValue` tags `0..5` decoding + canonical integer validation (`NativeFrame.swift`, `NativeHybridOverlayHost.swift`, `NativeSceneDescriptors.swift`)**:
   - Added `NativePropertyEntry` and `NativePropertyValue` (`null`, `bool`, `integer`, `string`, `array`, `object`) with an iterative (non-recursive) `decodeNativePropertyValueTree` decoder covering all 6 canonical ABI5 tags (`0..5`), exact vector arity checks, strict UTF-8 validation, duplicate-key order preservation, and strict rejection of malformed tags/arities/unheaded primitives/bad descendants.
   - Hardened `decodeElementInteger` with canonical little-endian magnitude validation (`ptr[span.len - 1] != 0`, matching `element_value.c:148`) and exact boundary handling for `Int64.min`, `-(2^63 + 1)`, `UInt64.max`, `-(2^64)`, and arbitrary-precision integers.
   - Added `NativeAppleViewRegistry.registerTyped(viewType:factory:updater:)` delivering `[NativePropertyEntry]` alongside `[String: String]`, and explicitly documented `attributes: [String: String]` as a flat scalar string projection (tags `0..3` + CSS attrs; structured tags `4..5` are intentionally excluded from the flat projection rather than silently coerced).
2. **Honest isolation docs & lifecycle-safe keyed app-shell configurators (`NativeHybridOverlayHost.swift`, `ConformanceBadgePlugin.swift`)**:
   - Replaced the misleading *"zero process-wide mutable singleton state"* doc comment on `NativeAppleViewRegistry` with an accurate contract distinguishing per-instance `entries` from the opt-in `@MainActor` process-level `appShellConfigurators` table (explicitly documenting startup actor safety and that delayed registrations do not retroactively mutate already-initialized registries).
   - Replaced the append-only closure array with keyed `registerAppShellConfigurator(id:_:)` (returning `String` ID token; re-registering the same ID replaces in place without duplication), plus `unregisterAppShellConfigurator(id:)`, `clearAppShellConfigurators()`, and `registeredAppShellConfiguratorIDs` so captured plugin handles are released on unload/teardown.
   - Updated `ConformanceBadgePlugin.swift` to assert `Thread.isMainThread` before `MainActor.assumeIsolated`, register under stable ID `"lakeport.conformance.badge"`, and store `updateCount` per view instance rather than in a cross-instance static counter.
3. **Canonical `h1..h6` detection, grouped heading/link AX descriptors & visible-only descendant text (`NativeFrame.swift`, `NativeSceneDescriptors.swift`)**:
   - Added `NativeFrameNode.isHeadingElement(_:tagKind:)` supporting canonical `ContainerTag` `h1..h6` (`8, 9, 10, 23, 24, 25`) and `TextTag` `h1..h6` (`1, 2, 3, 5, 6, 7`) with `LP_TAG_KIND_H1..H3` fallback.
   - Emitted a single container-anchored `NativeAccessibleDescriptor` for heading (`h1..h6`) and link (`<a>`) containers without interactive descendants (passing `insideGroupedAccessible: true` to children), eliminating duplicate multi-span heading/link reads while preserving `<a>` `enabled` state and `.click` subscription (`subscribes(to: 0)`).
   - Restricted descendant text collection to visible, laid-out, non-`display: none`, non-`native_mounted` paint nodes.
4. **Clipped validation errors, latest-IDs mount sync, symmetric `isReadOnly` guards & non-dev C link fix (`NativeAppKitSurface.swift`, `NativeBitmapSurface.swift`, `Sources/CLakeportLP2/native_instance.c`)**:
   - Wrapped validation error labels in `LakeportNSClipHostView` / `LakeportUIClipHostView` so errors stay clipped to enclosing scroll containers.
   - Fixed `scheduleNativeMountSync()` on both AppKit and UIKit so rapid mount changes do not drop updated IDs or apply stale captured snapshots inside `CFRunLoopPerformBlock` (and guarded `self.active != nil`).
   - Added symmetric `isReadOnly` mutation refusal in AppKit `controlTextDidChange` / `textDidChange` and UIKit `textView(_:shouldChangeTextIn:replacementText:)` / `textViewDidChange`.
   - Guarded `lp_dev_module_unload(&old.module)` in `Sources/CLakeportLP2/native_instance.c` (`lpai_close`) under `#if defined(LP_APPLE_NATIVE_DEV)` so non-dev macOS/iOS builds link cleanly without dev-only `module_loader.c` symbols.
5. **Durable reproducible runner & unit/boundary regression suite (`Tests/Standalone/run_apple_hybrid_conformance.sh`, `Tests/Standalone/AppleHybridUnitRegressionMain.swift`)**:
   - Added a single reproducible runner that records fresh Swift/C source hashes, hash-verifies reused `App.c`/`LakeportAppRoot.c`/`bundle.lpcss`/`fw-*.a`, builds `LakeportIOS` (`-j 2`), executes the 68-check unit/boundary/malformed/lifetime suite, builds + symbol-gates + runs the 51-check AppKit conformance suite, optionally builds + symbol-gates + ad-hoc codesigns `AppleHybridConformance.app`, and writes `receipt.json`.

## 3. Proof Subjects & Lean Axiom Audit (Executed Definitions vs. Empirical Observations)

We strictly distinguish **(A) machine-checked Lean 4 theorems over the executed application definitions** from **(B) empirical Apple OS runtime observations**:

### A. Lean 4.35.0 Proofs Over Executed `App.applyEvent` / `App.applyEdit`

Audited in the initial wave via Lean 4.35.0 `#print axioms` against `app-src/.lakeport/build/ios/olean/App.olean` (`src/App.lp` unchanged, SHA-256 `0b8c9b5d3ccf73c30c42bcccf09ec6eea249c6263042847269b11b0e73f1a653`):

| Theorem (in `AppleHybridConformanceApp/src/App.lp`) | Axioms |
|---|---|
| `App.applyEvent_increment_clicks` | `[propext]` |
| `App.applyEvent_scrollClick_increments` | `[propext]` |
| `App.applyEvent_submitName_enter` | `[propext, Classical.choice, Quot.sound]` |
| `App.applyEvent_submitName_nonEnter` | `[propext]` |
| `App.applyEdit_name_updates` | *(none)* |
| `App.applyEdit_passcode_preserves_name` | *(none)* |
| `App.applyEvent_reset_restores_locked` | `[propext]` |

Zero `sorryAx`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`. These theorems prove state-transition properties of the executed Lean functions `App.applyEvent` and `App.applyEdit`; **none of the Swift/C host bridge, UIKit, AppKit, CoreGraphics, CoreText, or iOS/macOS OS behavior is Lean-proved**.

### B. Empirical Verification Matrix (Unit Regression, macOS AppKit & Live iOS 26.5 Simulator)

#### 1. Swift/ABI5 Unit & Boundary Regression Suite (`68/68 PASS`, Post-Repair)

Executed via `run_apple_hybrid_conformance.sh` (`AppleHybridUnitRegression`, SHA-256 `407520a2cc4a9b3023298a349f924f40e764f36812723c30ddd186ffd2f520e9`):
- `decodeElementInteger` exact boundaries (`0`, `-1`, `1`, `-2`, `Int64.max`, `Int64.min`, `2^63`, `-(2^63+1)`, `UInt64.max`, `-(2^64)`, 9-byte `±2^64`, 16-byte `±2^128`) and malformed rejection (null pointer with nonzero len, non-canonical trailing `0x00` bytes on positive/negative values, wrong element kind).
- `NativeValue` tags `0..5` decoding: scalars (`null`, `bool`, negative `integer`, UTF-8 `string`, empty string with nil pointer), nested arrays/objects with duplicate-key order preserved, `scalarStringProjection == nil` on tags `4..5`, iterative depth-200 nesting without recursion, and malformed rejection (wrong arity for tags `0..1`, unknown tag `6`, unheaded direct scalars, invalid UTF-8, bad descendant inside array, malformed object pair arity).
- Canonical `h1..h6` `ContainerTag` (`8,9,10,23,24,25`) and `TextTag` (`1,2,3,5,6,7`) heading detection + non-heading rejection + `LP_TAG_KIND_H1..H3` fallback.
- `NativeAppleViewRegistry` contracts: explicit opt-in isolation, keyed replacement without duplication, captured plugin-handle deallocation on replace/unregister, delayed-registration non-retroactivity, per-instance isolation, and `registerTyped` structured `[NativePropertyEntry]` delivery.

#### 2. macOS AppKit Conformance Suite (`51/51 PASS` Post-Repair; `47/47 PASS` Initial `6dde046a`)

Executed via `run_apple_hybrid_conformance.sh` (`AppleAppKitHybridConformance`, SHA-256 `5aa2da4488688a4873dbde8e1f7455382621f29ef93e5f1ff278f9513ea02e38`) -> `ALL_APPKIT_CONFORMANCE_CHECKS_PASSED`:
- Compiled-Lean initial frame, `<native-view>` mount (`createCount=1`), decoded flat string/bool props (`ready="true"`, `status="clicks=0;enter=0;scroll=0"`), **typed `[NativePropertyEntry]` structured delivery**, `native_mounted=true`, fallback text suppressed.
- Top banner exact RGB `(29, 78, 216)` sampled at both `520x820` and mismatched `520x920` (`contentsAreFlipped=true`, no vertical inversion or bottom-anchoring gap).
- Hit-test occlusion regression: all 6 stacked native controls (`name`, `passcode`, `locked`, `bio`, `Increment counter`, `Reset`) hit-test to their own native control rather than an occluding parent/scroll overlay.
- `readOnly` (`isEditable == false`) **plus AppKit `controlTextDidChange` mutation refusal reverting to `LOCKED-42`**, `NSSecureTextField`, dynamic validation error label (`"Name cannot be bad"` render + clear), Enter key (`E=1`), multiline `NSTextView`, disabled button refusal (`DH=0`).
- Selection preservation across round-trip (`NSRange(location: 2, length: 4)`), live `NSTextInputClient` IME composition (`かん` marked text holding `hasTransientInteraction == true`, committing `漢` clearing `hasTransientInteraction == false` and reaching Lean state).
- Same-epoch `replaceViewport` x2 preserving exact mounted `NSView` identity (`createCount=1`).
- `#scroll-box` overflow (`h=120.0, scrollH=264.0`), programmatic scroll (`144.0`), hit-testable scrolled `LakeportNSButton`, and click updating Lean state (`SC=1`).
- `NSAccessibility` children (`14` elements), **single non-duplicate heading read (`count=1`)** with `AXHeading` subrole, **all 5 passive `AXStaticText`/`AXHeading` elements enabled (`isAccessibilityEnabled() == true`)**, visible `NSButton` labels.

#### 3. Live iOS 26.5 Simulator Verification (`iPhone 17e` Initial + `iPhone 17` Post-Repair Rebuild)

Initial wave driven on `iPhone 17e` (`9DB68F25-E924-4093-8BEE-B20493AA16A3`, executable `de9f2ab8...`; PNGs archived under `/home/ubuntu/.cache/lakeport/tasks/apple-conformance-20261122/evidence/`). Post-repair rebuild (`ee840182683ca7fd989c07dcbf25e2e77fc1195e86ec658c35574e7d7afd244e`) independently re-verified end-to-end on `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) via T3 `device_open` -> bound `agent-device` + `device_screenshot`:

| Check | Live iOS Action (`agent-device`) | Observed Result (Initial `iPhone 17e` + Rebuilt `iPhone 17`) | Screenshot / Evidence |
|---|---|---|---|
| Initial portrait render, safe-area, AX traits & single heading | `open dev.lakeport.applehybridconformance --relaunch`, `snapshot` | Blue `#1d4ed8` banner immediately below safe area; `NV#1 upd=3 ready=true clicks=0;enter=0;scroll=0` green badge mounted; no fallback text; red footer; single heading read; zero `[disabled]` on static text/headings; `"Disabled action"` `[disabled]` | `01-initial-portrait.png`, `06-post-ax-fix-portrait.png`, fresh `iPhone 17` `device_screenshot` |
| Typing + dynamic validation error (overlap confirmed) | `fill @e4 "bad"` | Status `N=bad\|...\|F=1\|...`; red `"Name cannot be bad"` rendered and **visually intersects top border of `"Enter passcode"`** (unresolved shared-C gate, Section 5); `NV#1` preserved (`upd=8`) | `02-validation-error.png`, fresh `iPhone 17` `device_screenshot` |
| Valid input + Enter key | `fill @e4 "Alice"`, `press` keyboard `return` | Validation error cleared; `N=Alice\|...\|E=1\|...`; `NV#1` updated to `enter=1` | AX snapshots (both runs) |
| Secure `type="password"` | `fill` Passcode `"s3cr3t!"` | `PL=7`; 7 masked bullets rendered on screen; AX reports `[securetextfield] "Passcode"` with zero plaintext leak | `03-after-edits-and-scroll.png`, fresh `iPhone 17` `device_screenshot` |
| `readOnly={true}` protection | `fill` `LOCKED-42` `"HACK"` | Refused (`TEXT_ENTRY_MISMATCH` / `TEXT_INPUT_CLEAR_NOT_OBSERVED`); `L=LOCKED-42` unchanged in Lean state while iOS text-selection grabbers remain available | `03-after-edits-and-scroll.png`, fresh `iPhone 17` `device_screenshot` |
| Multiline `<textarea>` + Return | Initial: `fill @e7 "Line 1"`, `return`, `"Line 2"` | Placeholder hid; newline `\n` entered (`B=Line 1\nLine 2`) in initial run; rebuilt run verified text entry (`B=L`) before XCTest watchdog timeout on software keyboard | `03-after-edits-and-scroll.png` (initial); AX snapshot (rebuilt) |
| Enabled vs. disabled button | `press` `"Increment counter"`, `press` `"Disabled action"` | Enabled button incremented `C=1` and updated `NV#1` (`clicks=1`); disabled button kept `DH=0` unchanged | `03-after-edits-and-scroll.png`, fresh `iPhone 17` AX snapshot |
| Touch scroll + scrolled button click | `swipe` inside `#scroll-box`, `press` `"Scroll bottom action"` | `#scroll-box` scrolled to Rows 4–5 + `"Scroll bottom action"` cleanly clipped; tapping button updated `SC=1` and `NV#1` (`scroll=1`) | `03a-scrolled.png`, `03-after-edits-and-scroll.png`, fresh `iPhone 17` AX snapshot |
| Same-epoch orientation resize | `orientation landscape-left` | Clean landscape reflow; **exact `NV#1` preserved** (`upd=53 -> 54` initial; `upd=40 -> 41` rebuilt) | `04-landscape.png`, fresh `iPhone 17` AX snapshot |
| Dark/light appearance change | `orientation portrait`, `settings appearance dark` | `replaceViewport(..., dark: true)` ran cleanly; **`NV#1` preserved** (`upd=56` initial; `upd=43` rebuilt) | `05-dark-mode.png`, fresh `iPhone 17` AX snapshot |
| Reset + light restore | `press` `"Reset"`, `settings appearance light` | State reset to `N=\|PL=0\|L=LOCKED-42\|B=\|C=0\|E=0\|F=0\|SC=0\|DH=0`; **`NV#1` preserved** (`upd=60` initial; `upd=47` rebuilt) | AX snapshots (both runs) |

## 4. Resource Telemetry

- **Local Linux host**: `MemAvailable` observed between `31 GiB` and `49 GiB` during initial wave and `>= 43 GiB` during review repairs (always `>= 16 GiB` floor); disk free `54–69 GiB`; zero `/dev/shm` scratch used.
- **Shared agent cgroup** (`app-t3code-agents.slice`, `memory.max = 59,889,623,040`): headroom `24.8–39.1 GB` (always `>= 16 GiB`); `oom_kill = 11` unchanged throughout (0 new OOM kills).
- **Remote `macos-vm`**: `memory_pressure` system-wide free percentage `71–73%` (~17 GiB of 24 GiB); disk free `~63 GiB`; compiler concurrency strictly capped at `-j 2` with a single test process at a time; review temp directory `~/lakeport-tasks/apple-review-20261122` cleaned up after recording receipts.

## 5. Unresolved Affected Gates & Explicit Untested Boundaries

1. **UNRESOLVED AFFECTED GATE (at `15a22d6f`; shared-C layout repaired in follow-up `docs/implementation/shared-input-error-layout-repair.md`) — Styled validation-error visual overlap (`packages/lakeport-desktop/linux/layout_native.c`, included by `packages/lakeport-ios/Sources/CLakeportLP2/shared/layout_native.c`)**:
   - **Observed defect**: Both `02-validation-error.png` (initial `iPhone 17e`) and the post-repair `iPhone 17` screenshot confirm that the rendered red validation message (`"Name cannot be bad"`) **visually overlaps and intersects the top border of the next input (`"Enter passcode"`)**. This is **not** polish-complete; it is an active visual-layout defect.
   - **Root cause**: Canonical shared C `measure_input_error` in `packages/lakeport-desktop/linux/layout_native.c` (previously mis-cited here as `packages/lakeport-host/native/shared/layout_native.c`; `packages/lakeport-ios/Sources/CLakeportLP2/shared/layout_native.c` is a 1-line `#include` wrapper) returned `0.0f` whenever `n->record != NULL` (all CSS-styled inputs), so C layout reserved zero vertical flow space below styled inputs when `ln->error_text` was populated.
   - **Why not changed in `15a22d6f`**: Shared C (`packages/lakeport-desktop/linux/layout_native.c`) was outside that review's bounded `packages/lakeport-ios/` ownership. The Swift host's fallback error rect + scroll-clip host (`NativeSceneDescriptors.swift`, `NativeBitmapSurface.swift`, `NativeAppKitSurface.swift`) was the minimal host-side accommodation for the `error_height == 0` contract so errors remained visible and scroll-clipped.
   - **Follow-up repair**: Repaired in canonical `packages/lakeport-desktop/linux/layout_native.c` plus Apple/Linux consumer alignment and deterministic C + ASan/UBSan + macOS/iOS typecheck/unit regressions; see `docs/implementation/shared-input-error-layout-repair.md` for full verification receipts and remaining compiled-Lean/interactive-host gates.
2. **UNRUN GATE — VoiceOver spoken-output & gesture usability**: Accessibility tree presence, labels, roles/subroles, single heading emission, and interactive-only enabled/disabled traits were verified via `NSAccessibility` and iOS AX/XCTest snapshots. That is **not** interactive VoiceOver spoken-output, rotor, or swipe-navigation usability testing on a real device.
3. **UNRUN GATE — Physical ARM64 iOS hardware & provisioning**: Verification ran only on `x86_64-apple-ios17.0-simulator` (`iPhone 17e` / `iPhone 17`, iOS 26.5) with ad-hoc signing (`codesign --sign -`).
4. **UNRUN GATE — iOS hardware & CJK IME composition**: Live marked-text IME composition (`かん` -> `漢`) with `hasTransientInteraction` gating was verified via `NSTextInputClient` on macOS AppKit; physical/CJK IME composition on iOS was not tested beyond software-keyboard ASCII entry, Return, and multiline input.
5. **Known SPM warning**: `Package.swift` explicitly compiles the 21 current Swift 6 files; 38 retired legacy Swift files remain in `Sources/LakeportIOS/` and emit SPM unhandled-file warnings (left untouched in this bounded scope).
