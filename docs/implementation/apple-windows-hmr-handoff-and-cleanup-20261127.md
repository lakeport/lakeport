# Apple & Windows HMR Parity (`<native-view>` + Draft Handoff) and Legacy Swift Cleanup

**Date:** 2026-11-27
**Worktree Branch:** `t3/apple-windows-hmr-parity`
**Parent Register:** [263-completion-register-and-plan.md](263-completion-register-and-plan.md) (Area 5: HMR Input / Effects; Apple legacy Swift cleanup)
**Reference Implementation:** [packages/lakeport-desktop/linux/dev_hmr.inc](../../packages/lakeport-desktop/linux/dev_hmr.inc)

---

## 1. Evidence Classification

Per Section 1 of [263-completion-register-and-plan.md](263-completion-register-and-plan.md), none of the C11, C++17, or Swift host HMR runtime changes in this tranche are Lean kernel theorems. Evidence is classified strictly by what was compiled and executed:

| Surface | Classification | Substantiated Scope | Remaining Unrun / Open Scope |
|---|---|---|---|
| **macOS (`LakeportIOS` AppKit + `CLakeportLP2`)** | **Compile / Link-Verified** & **Runtime / Sanitizer-Verified** (host runtime execution on `macos-vm`) | `swift build -Xswiftc -warnings-as-errors -j 1` passes in both production and `LP_APPLE_NATIVE_DEV=1` modes (`0` warnings, `0` orphan `.swift` files); 74/74 `AppleHybridUnitRegression` checks; 106-swap `AppleHmrEndToEnd` Mach-O `.dylib` soak; live `NSWindow` + `NativeAppKitSurface` 4-generation HMR (`AppleAppKitHmrHandoff`) across 15 Mach-O `.dylib`s. | Developer ID / notarized `.app` bundle HMR; ASan/TSan multi-session stress run. |
| **iOS (`LakeportIOS` UIKit)** | **Compile / Link-Verified** (`swiftc -typecheck -strict-concurrency=complete -warnings-as-errors` against `iPhoneSimulator26.5.sdk`) | All 25 `LakeportIOS` `.swift` files (including `NativeUIKitSurface` keyed `<native-view>`/`UITextField`/`UITextView`/`UIButton`/`UIScrollView` rebind, UTF-16 surrogate selection clamping, marked-text composition guard, and `LakeportApplicationContext`) typecheck cleanly with `0` warnings for `arm64-apple-ios17.0-simulator`. | Live interactive UIKit Simulator / physical iOS device HMR execution (per operational constraint, no simulator/device hub sessions were touched in this tranche). |
| **Windows (`lakeport-desktop/windows`)** | **Compile / Link-Verified** & **Runtime / Sanitizer-Verified** (host runtime execution on `windows-dev`) | MSVC `14.44.35207` compiles `lakeport_windows_host.cpp` cleanly in both production and `LP_NATIVE_DEV=1` modes (`0` errors, `0` warnings); 120-swap `hmr_reclamation_win_test.exe` soak; live Win32 `HWND` + DirectWrite 4-generation HMR (`hmr_native_view_draft_win_test.exe`) across 15 PE64 `.dll`s with `FreeLibrary` + `DeleteFileA` verification. | Interactive Direct2D visual pixel diff and UIA screen-reader tree inspection across HMR swaps. |

---

## 2. Apple Implementation Summary (`packages/lakeport-ios/`)

### 2.1 Keyed `<native-view>` & Half-Typed Input Draft Handoff

- **C11 Mirror & Staging Helpers** ([lp2_native_model.h](../../packages/lakeport-ios/Sources/CLakeportLP2/include/lp2_native_model.h), [native_model.c](../../packages/lakeport-ios/Sources/CLakeportLP2/native_model.c)):
  - Added canonical HMR node key extraction (`hmr_node_key`: Lean lifecycle key `el[10][2][0]`, `id`, `data-key`, `key`, `name`, `aria-label`, `label`) and mirror-wide uniqueness verification (`lpam_frame_node_hmr_key`).
  - Added `lpam_validate_live_native_views` and `lpam_stage_replacement_state` to validate live and candidate `<native-view>` nodes (requiring unique HMR keys, unchanged `viewType`, and valid `lp_element_native_properties`), map `native_mounts` across numeric `node_id` shifts onto the staged candidate `LpAppleModel` before `lpam_build_frame` (preventing fallback flashes on Frame 0), and map `focus_id`, `hover_id`, and scroll states.
  - Added `lpam_validate_live_input_drafts`, `lpam_collect_mirror_draft_ids`, `lpam_inspect_input_control`, `lpam_prepare_draft_target`, and `lpam_verify_draft_applied` so uncommitted drafts are replayed onto the isolated candidate runtime via `lpam_prepare_input` and verified byte-for-byte after candidate dispatch; if a candidate removes, disables, makes `readOnly`, changes `type`/multiline, or overwrites/drops a user draft, staging fails closed before touching the live session.
- **Session & Coordinator** ([NativeRuntimeSession.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/NativeRuntimeSession.swift), [AppleHmrCoordinator.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Hmr/AppleHmrCoordinator.swift), [NativeFrame.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/NativeFrame.swift)):
  - Promoted `var hasActiveInputComposition: Bool { get }` into `NativePresentationHost` (with default `false` in `extension NativePresentationHost`) so existential `presenter.hasActiveInputComposition` dynamically dispatches to `NativeAppKitSurface` / `NativeUIKitSurface` during active `NSTextInputClient` / `UITextInput` marked-text sessions.
  - Added `StagedDraftBox` (`nonisolated` lock-protected password zero-scrubbing in `cancel()`, `commit(_:)`, and `deinit`) and a commit-time stale-draft guard rejecting `PreparedReplacement` if live control text changed while staging.
  - Wired `rebindControlsForReplacement(from: oldFrame, to: prepared.frame)` immediately prior to `prepared.presentation.commit()` so live platform views rebind to shifted `nodeId`s without destruction or recreation.
- **AppKit & UIKit Hybrid Surfaces** ([NativeAppKitSurface.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/NativeAppKitSurface.swift), [NativeBitmapSurface.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/NativeBitmapSurface.swift), [NativeHybridOverlayHost.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/NativeHybridOverlayHost.swift)):
  - Conformed both `NativeAppKitSurface` and `NativeUIKitSurface` to `NativeInteractiveStateHost`.
  - Implemented `rebindControlsForReplacement` to re-key `nativeViewHosts`, `inputHosts`, `textFields`, `textViewScrolls`/`textViews`, `errorLabels`, `buttonHosts`/`buttons`, and `scrollViews` in-place while updating `nodeId` on each control so post-HMR events target the new generation's `nodeId`.
  - Added `setMarkedText` / `unmarkText` / `insertText` overrides on `LakeportNSTextView` to notify `session.notifyMarkedTextCompositionEnded()` and auto-flush deferred HMR generations as soon as marked text commits.
  - Added UTF-16 surrogate-pair-safe selection clamping (`clampUTF16Range`) so carets and non-collapsed selections never split high/low surrogate pairs across Astral Plane codepoints.

### 2.2 Legacy Swift Audit & Pruning

Audited all 60 `.swift` files previously under `packages/lakeport-ios/Sources/LakeportIOS/` against [Package.swift](../../packages/lakeport-ios/Package.swift) and all repository callers (`packages/`, `examples/`, `tools/`, `scripts/`):

- **Deleted 35 unused legacy `.swift` files** (`34` excluded files under `Sources/LakeportIOS/` superseded by the shared C11 ABI5 CSS/layout/CoreGraphics engine and `AppleHmrCoordinator`, plus `1` orphaned test file `Tests/LakeportIOSTests/CssModernColorTests.swift` that tested only deleted `CssColor.swift`):
  - `Sources/LakeportIOS/CSS/` (19 files): `ComputedStyle.swift`, `CoreTextFontRegistry.swift`, `CssAnimation.swift`, `CssColor.swift`, `CssGradient.swift`, `CssInteractionState.swift`, `CssLength.swift`, `CssMathEvaluator.swift`, `CssParse.swift`, `CssProperties.swift`, `CssSelector.swift`, `CssShadow.swift`, `CssStylesheetCompiler.swift`, `CssSupports.swift`, `CssTransform.swift`, `CustomProperties.swift`, `GridTemplate.swift`, `LpCssStylesheet.swift`, `ValueParser.swift`.
  - `Sources/LakeportIOS/Layout/` (7 files): `LayoutNode.swift`, `MonospaceTextMeasurer.swift`, `StickyPosition.swift`, `SvgGeometry.swift`, `TextMeasureCache.swift`, `TextTransform.swift`, `ViewportCulling.swift`.
  - `Sources/LakeportIOS/Session/` (2 files): `HmrClient.swift`, `NativeWebSockets.swift`.
  - `Sources/LakeportIOS/` (1 file): `SharedContracts.swift`.
  - `Sources/LakeportIOS/UI/` (5 files): `CoreTextMeasurer.swift`, `CssLayerDecorations.swift`, `CssPressObserver.swift`, `LakeportImagePipeline.swift`, `PlaceholderTextPainter.swift`.
  - `Tests/LakeportIOSTests/` (1 file): `CssModernColorTests.swift`.
- **Retained & Promoted 4 Active Plugin-Facing Swift Files into `Package.swift` `sources:`** (achieving `25/25` declared-to-disk bijection with `0` orphan `.swift` files):
  1. [LakeportApplicationContext.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportApplicationContext.swift) — referenced by `examples/lakeport-chat/native/apple/HarborAccountPlugin.swift` and `packages/lakeport-plugin-media-device/native/apple/MediaAudio.swift` (updated with `@unchecked Sendable` and `MainActor.assumeIsolated` for UIKit Swift 6 strict concurrency without altering public signatures).
  2. [LakeportOwnerScope.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportOwnerScope.swift) — referenced by `HarborAccountPlugin.swift`, `lakeport-plugin-media-device`, `lakeport-plugin-transport`, and [OwnerScopeRaceMain.swift](../../packages/lakeport-ios/Tests/Standalone/OwnerScopeRaceMain.swift).
  3. [LakeportPluginRegistry.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportPluginRegistry.swift) — referenced across all 5 `packages/lakeport-plugin-*` Apple adapters, `examples/lakeport-chat/native/apple/*`, and `packages/lakeport-cli` autolink fixtures.
  4. [LakeportPushEvents.swift](../../packages/lakeport-ios/Sources/LakeportIOS/Session/LakeportPushEvents.swift) — referenced by `HarborPushPlugin.swift` and `packages/lakeport-plugin-media-device/tests/PushEventsTests.swift`.
- **Explicitly Excluded 3 Standalone C Fixtures in `CLakeportLP2`** ([Package.swift](../../packages/lakeport-ios/Package.swift)): `lean_mini_rt.c`, `lp2_ios_adapter.c`, and `lpst_ios_demo_root.c` so SwiftPM emits zero unhandled-file warnings across both targets.

---

## 3. Windows Implementation Summary (`packages/lakeport-desktop/windows/`)

- **Staging Frame Isolation** ([host_frame_pipeline.inc](../../packages/lakeport-desktop/windows/host/host_frame_pipeline.inc)): Guarded post-build live window mutations (`lpw_sync_window_title`, `sync_native_hwnds`, `lpw_reconcile_native_edits`, `lpw_a11y_apply_focus_commands`) with `if (!app->dev_staging)` so candidate `host_relayout(&next)` never mutates live Win32 `HWND`s prior to cutover.
- **Stylesheet HMR Compatibility** ([dev_watch.inc](../../packages/lakeport-desktop/windows/dev_watch.inc)): Added IME composition deferral, live `<native-view>` validation, `next.dev_staging = true` + `next.native_hwnds` staging, and post-cutover `sync_native_hwnds` + `lpw_reconcile_native_edits`.
- **Module HMR Handoff & Reclamation** ([dev_hmr.inc](../../packages/lakeport-desktop/windows/dev_hmr.inc)):
  - Ported canonical HMR key extraction (`el[10][2][0]` lifecycle key + attribute/a11y keys) and mirror-wide uniqueness enforcement.
  - Added `host_hmr_validate_live_native_views` and `host_hmr_stage_native_views` to validate `<native-view>` continuity, fail closed on removed, unkeyed, duplicate-keyed, or `viewType`-changed views, rebind `MountedNativeHwnd` slots across `node_id` shifts, force `props_generation` refresh after cutover so `update_hwnd` receives updated `NativeValue` props, and run an extra `host_relayout` when a reload introduces newly-mounted `<native-view>` nodes (`host_hmr_has_unmounted_native_views`).
  - Added `host_hmr_capture_drafts`, `host_hmr_stage_drafts`, `host_hmr_send_staging_input`, `host_hmr_prepare_edit_slot_map`, `host_hmr_rebind_edit_slots`, and `host_hmr_restore_win_edit_state`:
    - Reads live UTF-8 text from mounted Win32 `EDIT` controls (`lpw_read_edit_utf8`, normalizing CRLF to LF) and scrubs password buffers with `SecureZeroMemory`.
    - Maps Win32 `EM_GETSEL` / `EM_SETSEL` UTF-16 `WCHAR` indices (accounting for CRLF `\r\n` pairs in multiline `EDIT` controls and UTF-16 surrogate pairs) bijectively to/from UTF-8 LF byte offsets (`host_hmr_edit_wpos_to_utf8_byte`, `host_hmr_utf8_byte_to_edit_wpos`).
    - Replays drafts onto `next` before candidate layout and verifies `after->value` matches `d->text` byte-for-byte; fails closed and unloads the rejected candidate worker/DLL via `lpw_dev_worker_stop_and_unload` (`FreeLibrary`) on any incompatibility.

---

## 4. Verification Results & Receipts

### 4.1 Apple (`macos-vm` via SSH, `-j 1`)

- **Pre-flight headroom:** `ram_total_gib=24.00 free_pct=91% avail_gib=21.84 disk_free_gib=61.67` (`>= 16 GiB` RAM and `>= 10 GiB` disk satisfied).
- **Orphan Swift check:** `declared_swift=25 actual_swift=25 orphans=0 missing=0`.
- **SwiftPM builds (`-Xswiftc -warnings-as-errors -j 1`):**
  - Production (`LP_APPLE_NATIVE_DEV` unset): `Build complete! (70.30s)`, `0` warnings.
  - Development (`LP_APPLE_NATIVE_DEV=1`): `Build complete! (74.95s)`, `0` warnings.
  - iOS Simulator SDK UIKit typecheck (`arm64-apple-ios17.0-simulator`, `-strict-concurrency=complete -warnings-as-errors -j 1`): `PASS iOS Simulator SDK UIKit typecheck (0 warnings)`.
- **Runtime suites executed on `macos-vm`:**
  - `AppleHybridUnitRegression`: `ALL_UNIT_REGRESSION_CHECKS_PASSED (74 checks)`.
  - `AppleHmrEndToEnd` ([AppleHmrEndToEndMain.swift](../../packages/lakeport-ios/Tests/Standalone/AppleHmrEndToEndMain.swift)): `PASS apple-macos-hmr: swaps=106 dyld_images@20=514 dyld_images@105=514 rss@20=44336KB rss@105=44992KB reclaimed_dylibs=105 cancelled_effects=107 restored_focus=13`.
  - `AppleAppKitHmrHandoff` ([AppleAppKitHmrHandoffMain.swift](../../packages/lakeport-ios/Tests/Standalone/AppleAppKitHmrHandoffMain.swift), [apple_hmr_nv_draft_fixture.c](../../packages/lakeport-ios/Tests/Standalone/apple_hmr_nv_draft_fixture.c)):
    `PASS AppleAppKitHmrHandoffMain pid=44268: live NSWindow+NativeAppKitSurface multi-gen HMR reload=1->2->3->4; keyed <native-view> preserved (create=1, update=21, deinit=1 after close, nodeId 14->34->64->84); single-line/multiline/password UTF-8+CJK+emoji drafts & UTF-16 surrogate selections preserved; marked-text IME deferred & auto-flushed; 11 fail-closed refusal cases retained live generation`.
- **Local receipts (remote `~/lakeport-hmr-verify-20261127` removed and verified clean):**
  - Log: `/home/ubuntu/.cache/lakeport/tasks/apple-windows-hmr-20261127/macos-vm/verify.log`
  - Receipt JSON: `/home/ubuntu/.cache/lakeport/tasks/apple-windows-hmr-20261127/macos-vm/receipt.json`

### 4.2 Windows (`windows-dev` via SSH, MSVC `14.44.35207`)

- **MSVC host compilation (`-std:c++17 -EHsc`):**
  - Production `lakeport_windows_host.cpp`: `PASS MSVC production host compile` (`0` errors, `0` warnings).
  - Development `lakeport_windows_host.cpp` (`-DLP_NATIVE_DEV=1`): `PASS MSVC LP_NATIVE_DEV=1 host compile` (`0` errors, `0` warnings).
- **Runtime suites executed on `windows-dev`:**
  - `hmr_reclamation_win_test.exe` ([hmr_reclamation_win_test.cpp](../../packages/lakeport-desktop/windows/hmr_reclamation_win_test.cpp)): `PASS windows-hmr-soak: swaps=120 deleted_all_dlls=true ws@20=4860KB ws@120=4856KB`.
  - `hmr_native_view_draft_win_test.exe` ([hmr_native_view_draft_win_test.cpp](../../packages/lakeport-desktop/windows/hmr_native_view_draft_win_test.cpp), [hmr_nv_draft_win_module.c](../../packages/lakeport-desktop/windows/hmr_nv_draft_win_module.c)):
    `PASS windows-hmr-native-view-draft: reload=1->2->3->4; nv_hwnd_preserved=true (create=2, update=14, nodeId=14->34->64->84); drafts_and_utf16_surrogate_sel_preserved=true; ime_deferred_and_auto_flushed=true; fail_closed_refusals=11; freelibrary_deleted_all_dlls=true; pinned=0; unloaded=15`.
- **Local receipts (remote `~/lakeport-win-hmr-20261127` removed and verified clean):**
  - Log: `/home/ubuntu/.cache/lakeport/tasks/apple-windows-hmr-20261127/windows-dev/verify.log`
  - Receipt JSON: `/home/ubuntu/.cache/lakeport/tasks/apple-windows-hmr-20261127/windows-dev/receipt.json`
