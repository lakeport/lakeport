# Apple Current-221 SSH Closeout & Post-Fix iOS Simulator Verification (2026-11-26)

**Date:** 2026-11-26 / 2026-11-27 (UTC)  
**Base Commit:** `e8b45cbe03a4c55e38d04183d2effcf0e7773410`  
**Remote Host (SSH-only):** `macos-vm` (`macOS 26.7.2` / `25G332`, Darwin `25.6.0` `x86_64`, Xcode `26.6` Build `17F113`, Apple Swift `6.3.3`, Apple clang `21.0.0`, `24.0 GiB` RAM, `55–61 GiB` free disk on `/`)  
**Interaction Policy:** `macos-vm` over **SSH only** (`ssh macos-vm`; zero T3 device tools, zero bare-metal host access, zero interference with unowned simulators or processes; all Apple builds executed sequentially at `-j1` with preflight `>= 16.0 GiB` RAM and `>= 10.0 GiB` disk checks)  
**Local Evidence Root:** `/home/ubuntu/.cache/lakeport/tasks/apple-ssh-verify-20261126/` (disk-backed; zero `/dev/shm` usage)  
**Gate 1 Status (Current-221 SSH Closeout):** **PASS** (empirical archive bijection, linker-map attribution, call-chain disassembly, runtime conformance, and Linux offline `--expected-fw-archive-raw` replay)  
**Gate 2 Status (iOS Simulator Post-Fix Re-Check):** **PASS** (empirical XCUITest UI interaction, VoiceOver/AX tree inspection, `xcrun simctl io` light/dark screenshots, and `8/8` pixel-to-UIKit-frame checks on owned `iPhone 17` simulator `B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`)

> **Honest Evidence Taxonomy (Proofs vs. Empirical Checks):**
> - **Lean 4 kernel proofs:** Zero Lean `.lean` files were modified in this verification pass. The 7 authored `App.lp` model transition theorems recorded in [Apple hybrid input conformance](apple-hybrid-input-conformance.md) and the framework theorems in the 221-module closure remain unchanged kernel-checked statements about pure Lean models. They do **not** prove the C11 layout/paint engine, Swift `LakeportIOS` host bindings, CoreGraphics/CoreText/QuartzCore compositing, UIKit/AppKit view hierarchies, or OS simulator behavior.
> - **Empirical build, linker, runtime, XCUITest, and pixel evidence:** All results earned in this report — 221-module Mach-O archive compilation, `ld64 -map` symbol attribution, `otool -tvV` call-chain verification, `74/74` unit checks, `57/57` AppKit checks, live iOS Simulator XCUITest interaction across `AppleHybridConformance.app` and `LakeportHybridDemo.app`, and `8/8` screenshot pixel-to-frame checks — are **bounded empirical observations**, never mathematical proofs.
> - **Reused fixture provenance & open gates:** Gate 1 links fresh current-HEAD host Swift/C sources (`121` package files + `77` canonical shared C/header files) and fresh `eff0e335...` 221-module framework archives against hash-verified 219-era compiled-Lean app fixtures (`App.c`, `LakeportAppRoot.c`, `bundle.lpcss`) and 8 pinned Lean `4.35.0` runtime archives under ad-hoc code signing (`-`). Physical ARM64 iOS hardware, production signing/entitlements, interactive spoken VoiceOver/rotor ergonomics, and live iOS hardware/CJK marked-text IME composition remain **UNRUN**.

---

## 1. Executive Gate Matrix

| Gate | Target / Scope | Status | Exact Measurement & Retained Evidence |
| --- | --- | --- | --- |
| Darwin XNU watchdog race fix | [`apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py) + [`test_apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py) | **PASS (`26/26` Linux & Darwin)** | Fixed Darwin `exit1()` transient zero-RSS teardown race (3-sample ~60 ms grace; persistent zero RSS still fails closed) and zombie leader `os.killpg` `EPERM` handling; `26/26` unit tests pass on both Linux and `macos-vm` |
| Gate 1.1 — 221-module closure coherence | `verify-closure` against `HEAD` (`e8b45cbe...`) | **PASS (`221/221`)** | Closure receipt `eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d`, `lean_imports: []`, `0` source mismatches, `0` emitted-C mismatches (`logs/closure-221-coherence.json`) |
| Gate 1.2a — Fresh `fw-macos-221.a` (`-j1`) | `x86_64-apple-macos14.0` (SDK `26.5`) | **PASS (`221` members)** | Preflight `72%` free RAM (`17.28 GiB >= 16.0 GiB`), `57 GiB` free disk; SHA-256 `453273a98b82b49f155d694fbedd03e58220f8306bce858bb8573806b7209833` (`33,072,176` B, `exact_bijection=true`, `324.601s`, peak child RSS `161.46 MiB`; `retained/fw-macos-221-receipt.json`) |
| Gate 1.2b — Fresh `fw-ios-221.a` (`-j1`) | `x86_64-apple-ios17.0-simulator` (SDK `26.5`) | **PASS (`221` members)** | Preflight `72%` free RAM (`17.28 GiB >= 16.0 GiB`), `56 GiB` free disk; SHA-256 `91518be9250ad10912cf7545128d4bd416ef2479feb9ab946fc199935f38348f` (`29,031,176` B, `exact_bijection=true`, `354.93s`, peak child RSS `145.99 MiB`; `retained/fw-ios-221-receipt.json`) |
| Gate 1.3 — Hardened Apple hybrid conformance (`-j1`) | [`run_apple_hybrid_conformance.sh`](../../packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh) (`--ios-app --require-221-bijection --jobs 1`) | **PASS (`74/74` unit, `57/57` AppKit, iOS `.app`)** | `AppleHybridUnitRegression` (`74/74`), `AppleAppKitHybridConformance` (`57/57`), and `AppleHybridConformance.app` built, verified, and retained (`retained/receipt.json`) |
| Gate 1.4 — Linux offline cross-host link-proof replay | `verify-linked-binary --expected-fw-archive-raw` on local Linux | **PASS (AppKit + iOS)** | Both binaries verified with `expected_fw_archive_match_mode="raw"`, `secondary_framework_archive_linked=false`, `221` linked framework members (`108,087` symbols), `9/9` indexed-renderer symbols attributed, `8/8` call-chain edges (`retained/offline-appkit-link-proof.json`, `retained/offline-ios-link-proof.json`) |
| Gate 2.1 — `AppleHybridConformance.app` live iOS Simulator XCUITest | `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, iOS `26.5`) | **PASS** | Verified Bugs 1–3 + shared-C validation-error layout (`passShiftPt=19.0`, `errorToPassClearancePt=10.0`, zero overlap), all 4 input kinds (`N=Ada\|PL=6\|L=LOCKED-42\|B=Line1\nLine2\|C=1\|E=1\|F=1\|SC=1\|DH=0`), scrolled clip tap, and portrait -> landscape (`722pt`) -> portrait (`374pt`) preserving `NV#1` (`screenshots/conformance-xcuitest-report.json`) |
| Gate 2.2 — `LakeportHybridDemo.app` live iOS Simulator XCUITest | `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, iOS `26.5`) | **PASS** | Rebuilt from current HEAD `LakeportIOS` + `CLakeportLP2`; verified Bug 1 reproducer (`"Ada"` -> `"Hello, Ada \| clicks: 0"` -> `"Increment (+1)"` -> `"Hello, Ada \| clicks: 1"`), Bug 2 safe-area top alignment (`y=132pt >= 62pt`), and Bug 3 landscape/portrait `replaceViewport` reflow with `UIKit Native [LIVE]` mounted (`screenshots/hybriddemo-xcuitest-report.json`) |
| Gate 2.3 — Screenshot & pixel-to-frame alignment check | `XCUIScreen` (`01`–`08`) + `xcrun simctl io` (light & dark) | **PASS (`8/8` pixel checks)** | `11` `1206x2622` (`@3x`) PNGs retained under `/home/ubuntu/.cache/lakeport/tasks/apple-ssh-verify-20261126/screenshots/`; `0pt` vertical CGImage flip confirmed (`logs/screenshot-pixel-verification.json`) |
| Gate 2.4 — Simulator shutdown & remote staging cleanup | `macos-vm` post-verification state | **PASS** | Owned `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) shut down cleanly; temporary `~/lakeport-tasks/apple-ssh-verify-20261126` deleted; `macos-vm` restored to `91%` free RAM (`21.84 GiB`) and `61 GiB` free disk (`logs/macos-cleanup-and-shutdown.log`) |
| Physical ARM64 device, production signing, spoken VoiceOver, hardware/CJK IME | Out-of-simulator hardware/OS gates | **UNRUN** | Explicitly outside simulator SSH scope; must remain open until physical device & signing runs |

---

## 2. Darwin XNU Process-Group Watchdog Fix (`apple_archive_verifier.py`)

When executing the first live 221-module Darwin compilation after commits `3fa267b6` and `9c7d690b` (which tightened `run_bounded_child` and `_kill_owned_pgid` in [`packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py)), module 4 of `fw-macos-221.a` exposed two Darwin (`XNU`) kernel lifecycle races that do not occur on Linux `/proc`:

1. **Transient `exit1()` VM teardown window (`rss == 0.0` before `SZOMB`):** In Darwin `bsd/kern/kern_exit.c` (`exit1()`), an exiting `clang` child tears down its `vm_map` (`ps -o rss= -g <pgid>` reports `0`) a few milliseconds before transitioning to `SZOMB` where `wait4(..., WNOHANG)` (`proc.poll()`) reaps the exit status. Immediately raising `VerificationError("Process-group RSS unavailable while child is running")` on the first `0.0` sample aborted clean sub-second compiles during normal exit.
2. **Session-leader zombie `os.killpg(pgid, SIGKILL)` `EPERM`:** On Darwin, calling `os.killpg(pgid, signal.SIGKILL)` on an owned process group whose session leader has already entered `SZOMB` (with zero remaining non-zombie processes) raises `PermissionError` (`EPERM`) rather than `ProcessLookupError` (`ESRCH`).

### Repair & Regression Test

- **`run_bounded_child`:** Always checks the wall-clock timeout first, then permits up to `max_zero_rss_polls = 3` consecutive ~20 ms re-polls for `proc.poll()` to observe normal child exit before failing closed with `VerificationError("Process-group RSS unavailable while child is running")`. Persistent zero-RSS telemetry while a child continues running still fails closed.
- **`_kill_owned_pgid`:** On `sys.platform == "darwin"`, catches `PermissionError` from `os.killpg`, reaps `proc.wait(timeout=0.05)` if available, and checks `read_pgid_rss_mib(pgid) <= 0.0`; if any live process remains in the group (`rss > 0`), the original `PermissionError` is re-raised fail-closed.
- **Unit test coverage:** Added `test_darwin_transient_zero_rss_grace_and_persistent_zero_refusal` in [`packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py). All **26/26** tests passed on both Linux (`logs/linux-verifier-unittest.log`) and `macos-vm` (`logs/build-fw-macos-221.log`).

### Updated Standalone Harness Digests

| File | SHA-256 |
| --- | --- |
| `packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py` | `d3fe27b75b270ce5948f48fef1c7a32f5814ffbf46c0ae2df657afb3a9fcef7e` |
| `packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py` | `e162367a4da51a4fb4d11a4c2d9a808ddad29f973496b8125786e8a05e97f441` |
| `packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py` | `828f666ba1155b5277ceece433bfcdd90273d944af4dcca1ed65f05c7efc6a87` |
| `packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh` | `c089058d14ccea0f47b0de2ac315f2c1d98146f2c6c02c53f6dc643ebe3e33b9` |

---

## 3. Gate 1 — Apple Current-221 SSH Closeout Results

Following [Apple current-221 SSH closeout checkpoint (2026-11-25)](apple-current221-ssh-closeout-20261125.md) §4 sequentially at `-j1`:

### 3.1 Closure Coherence & Fresh Host Source Manifests

- **221-module closure coherence (`verify-closure`):** Verified all `221` modules in `/home/ubuntu/.cache/lakeport/tasks/renderer-detach-sdk-stress-20261123/closure/receipt.json` (`eff0e3353bb5fa18018159650ce9cc077df11b6d43150ea2e3459430baf7377d`) against worktree `HEAD` (`e8b45cbe03a4c55e38d04183d2effcf0e7773410`) with `lean_imports: []`, `0` Lean source SHA-256 mismatches, and `0` emitted-C SHA-256 mismatches (`logs/closure-221-coherence.json`).
- **Fresh host source manifests (`retained/receipt.json`):**
  - `fresh-sources-sha256.json` (`121` files in `packages/lakeport-ios/`): `c2f2de614fc26180fc787348f465cb857e1e21ef389db2097bc61d68af77b660`
  - `canonical-shared-c-sha256.json` (`77` files in `packages/lakeport-desktop/linux/`): `be50b5f90856051c4442f005861cd760234d7292aea167b0da82b84308768c8d`
- **Reused 219-era app fixtures (explicitly recorded, not freshly re-emitted from Lean):**
  - `App.c`: `1247bc3d009a182a26c1ebde23d05d597618f91674c486dea496689d3aca167e`
  - `LakeportAppRoot.c`: `6603f074311528781c6720121a174a37f8c97781b7cce2a8332fffff525e2ae3`
  - `bundle.lpcss`: `b33303873fb196ae93b8f9ff0eb71db2cedda9b55a624a4344bb2a45706bf415`
  - `Info.plist`: `83e1f108c935c99f538f359b37116e0b7349a2efb950be7eead861adb6de7359`
  - `lakeport-app.json`: `479c5ad0c97ad8c8d310144f77f36ca6506364b4f264a738f1c0ee2b5e14a9a5`

### 3.2 Fresh 221-Module Archives & Conformance Executables

| Artifact | Target / Platform | Bytes | SHA-256 | Key Verification Metrics |
| --- | --- | --- | --- | --- |
| `fw-macos-221.a` | `x86_64-apple-macos14.0` (`MACOS`, SDK `26.5.0`) | `33,072,176` | `453273a98b82b49f155d694fbedd03e58220f8306bce858bb8573806b7209833` | `221` Mach-O `.o` members, `exact_bijection=true`, `324.601s`, max child RSS `161.46 MiB` |
| `fw-ios-221.a` | `x86_64-apple-ios17.0-simulator` (`IOSSIMULATOR`, SDK `26.5.0`) | `29,031,176` | `91518be9250ad10912cf7545128d4bd416ef2479feb9ab946fc199935f38348f` | `221` Mach-O `.o` members, `exact_bijection=true`, `354.93s`, max child RSS `145.99 MiB` |
| `AppleHybridUnitRegression` | `x86_64` `MACOS` | `6,312,440` | `347b3dc394c179cbd5a997826b2c3abc6be29fd343bf5f6b30b5d2950781e156` | **`74/74` PASS** (`ALL_UNIT_REGRESSION_CHECKS_PASSED (74 checks)`) |
| `AppleAppKitHybridConformance` | `x86_64` `MACOS` | `52,510,344` | `1892fb2ab23cbf1b6bfc2174588302ca16ee3656be9e038293ca7fc4aac61c88` | **`57/57` PASS** (`ALL_APPKIT_CONFORMANCE_CHECKS_PASSED`) |
| `AppleHybridConformance.app/AppleHybridConformance` | `x86_64` `IOSSIMULATOR` (`minos 17.0`) | `51,968,368` | `53dd928bcfd6233ff0f8f9eb85f118236f8cd91a9caa4fca429115d0b5e2d778` | Pre-codesign SHA-256 `f0eefdb2db84fb2bf8766b2ef0ef3883d4ae24bcac0ae192824c1170727900c8`; ad-hoc signed (`-`) |

### 3.3 Linux Offline Cross-Host `verify-linked-binary --expected-fw-archive-raw` Replay

Pulled all post-link executables, `ld64 -map` files, `nm` symbol tables, `otool -tvV` disassemblies, and receipts to `/home/ubuntu/.cache/lakeport/tasks/apple-ssh-verify-20261126/retained/` and replayed [`apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py) offline on Linux:

- **AppKit (`retained/offline-appkit-link-proof.json`):** `expected_fw_archive_match_mode="raw"`, `expected_fw_archive="/Users/russell/lakeport-tasks/apple-ssh-verify-20261126/fw-macos-221/fw-macos-221.a"`, `secondary_framework_archive_linked=false`, `221` linked framework members (`108,087` symbols) + `libInit_macos.a` (`653` members), `libStd_macos.a` (`494`), `libleanrt_macos.a` (`32`), `libuv.a` (`34`). All `9` indexed-renderer symbols (`_l_Lakeport_Host_Renderer_emitPresented___redArg`, `_Complete_emit`, `_Complete_emitFastCore`, `_placeFast`, `_indexForest`, `_indexForestCount`, `_trimCheckedIndexed`, `_updatePropsIndexed`, `_Complete_setKeptCheckedRev`) attributed to `CompleteDiff.o`, `Diff.Placement.o`, and `Diff.BaseIndex.o`; all `8/8` call-chain edges verified in disassembly.
- **iOS Simulator (`retained/offline-ios-link-proof.json`):** `expected_fw_archive_match_mode="raw"`, `expected_fw_archive="/Users/russell/lakeport-tasks/apple-ssh-verify-20261126/fw-ios-221/fw-ios-221.a"`, `secondary_framework_archive_linked=false`, `221` linked framework members (`108,087` symbols) + `libInit_ios.a` (`653`), `libStd_ios.a` (`494`), `libleanrt_ios.a` (`32`), `libuv.a` (`34`). All `9` indexed-renderer symbols attributed and `8/8` call-chain edges verified (`0x100358895`..`0x100873f8d`).

---

## 4. Gate 2 — Post-Fix iOS Simulator Interactive & Visual Re-Check

Reviewed [Increment 259 — Hybrid Native Controls & Input Hardening](259-hybrid-native-controls-and-input-hardening.md) and [Shared Input Validation-Error Layout Repair](shared-input-error-layout-repair.md), booted **only** Lakeport's owned `iPhone 17` simulator (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, iOS `26.5` build `23F77`, `402x874` pt `@3x` = `1206x2622` px, portrait `safeAreaInsets.top = 62pt`, `bottom = 34pt`) via `xcrun simctl boot`, and drove both apps with a real Swift 6 XCUITest bundle (`LakeportIOSUITests.xctest`, `-jobs 1`) over SSH.

### 4.1 Rebuilt `LakeportHybridDemo.app` Adaptation Note

The historical `macos-vm:~/lakeport-tasks/native-controls/apple-hybrid/` demo sources from 2026-11-19 targeted pre-current-HEAD APIs (`NativeAppleViewRegistry.shared` and `g_epoch = {1, 1, 0}`, which `lpam_create` now rejects fail-closed with `"zero reload epoch"`), and its minimal `Info.plist` omitted `UISupportedInterfaceOrientations`. In our isolated staging copy (retained at `/home/ubuntu/.cache/lakeport/tasks/apple-ssh-verify-20261126/retained/hybrid-demo/`), `LakeportHybridDemo.app` (`dev.lakeport.hybrid-demo`, binary SHA-256 `d5a505463e942ed521aedc30e98a8894d533d7a3bc4c8fd640725eef912477a1`) was compiled from current HEAD `LakeportIOS` + `CLakeportLP2` using per-instance `NativeAppleViewRegistry()`, epoch `{42, 1, 1}`, and portrait + landscape `UISupportedInterfaceOrientations`.

### 4.2 Empirical Verification of Bugs 1–3 & Shared-C Validation-Error Layout

1. **Bug 1 (`LakeportUIClipHostView` / `LakeportUIPassThroughView` touch pass-through & stacked input hit-testing):**
   - **`AppleHybridConformance.app` (`testAppleHybridConformancePostFixInteractiveAndA11y`):**
     - Tapped `Display name` (`UITextField` at `{{14, 131}, {374, 36}}`), typed `"bad"` -> Lean state updated to `N=bad|...`; cleared and typed `"Ada\n"` -> Lean state updated to `N=Ada|...|E=1|...`.
     - Tapped `Passcode` (`UISecureTextField` at `{{14, 177}, {374, 36}}`, previously occluded by `LakeportUIClipHostView`) and typed `"secret"` -> Lean state updated to `|PL=6|` with zero plaintext leakage in status text.
     - Verified `Locked code` (`readOnly` `UITextField` at `{{14, 223}, {374, 34}}`) retained `"LOCKED-42"` and rejected `"HACK"` (`|L=LOCKED-42|`).
     - Tapped `Bio notes` (`UITextView` at `y=267pt`) and typed `"Line1\nLine2"` -> Lean state updated to `|B=Line1\nLine2|`.
     - Tapped `Increment counter` (`|C=1|`) and `Disabled action` (`isEnabled == false`, `|DH=0`).
     - Dragged `#scroll-box` so `Scroll bottom action` moved inside the `[443, 563]` scroll clip above `FOOTER_RED_SENTINEL` (`y=590pt`) and tapped it -> `|SC=1|`, updating `<native-view>` to `NV#1 upd=48 ready=true clicks=1;enter=1;scroll=1`.
   - **`LakeportHybridDemo.app` (`testLakeportHybridDemoPostFixInteractive`):**
     - Exact Nov 19 Bug 1 reproducer: tapped `Name` (`{{39, 192}, {324, 40}}`), typed `"Ada"` -> live status updated from `"Hello, World | clicks: 0"` to `"Hello, Ada | clicks: 0"`, tapped `"Increment (+1)"` -> `"Hello, Ada | clicks: 1"`.
2. **Bug 2 (`NativeUIKitSurface` `CALayer.contentsGravity = .bottomLeft` + `clipsToBounds = true` & `safeAreaInsets` alignment):**
   - `AppleHybridConformance.app` heading frame `{{14, 72}, {374, 20}}` sits cleanly below the `62pt` iPhone 17 Dynamic Island safe area (`0pt` vertical CGImage flip).
   - `LakeportHybridDemo.app` status line `{{40, 132}, {147, 17}}` sits cleanly inside the gradient header below the `62pt` top safe area (eliminating the Nov 19 `~93pt` upward CGImage flip into the status bar).
   - Automated pixel sampler (`verify_ios_screenshots.py`, `8/8` checks passed in `logs/screenshot-pixel-verification.json`) verified status-bar pixels at `(20, 50)` (`RGB(255,255,255)`) and `(20, 48)` (`RGB(241,245,249)`), banner start at `(20, 65)` (`RGB(29,78,216)`), locked-input background at `(200, 240)` (`RGB(226,232,240)`), button chrome at `(30, 355)` (`RGB(37,99,235)`), `<native-view>` green slot at `(30, 395)` (`RGB(5,150,105)`), and red footer sentinel at `(200, 595)` (`RGB(220,38,38)`).
3. **Bug 3 (`NativeRuntimeSession.updateViewport` same-epoch `replaceViewport` without `<native-view>` remount/refusal):**
   - **`AppleHybridConformance.app`:** Rotating `.portrait` -> `.landscapeLeft` reflowed `<native-view>` from `{{14, 389}, {374, 44}}` to `{{76, 341}, {722, 44}}` with label `"NV#1 upd=49 ready=true clicks=1;enter=1;scroll=1"`; rotating back to `.portrait` restored `{{14, 403}, {374, 44}}` with `"NV#1 upd=50 ready=true clicks=1;enter=1;scroll=1"` (instance `NV#1` preserved throughout, zero `surface viewport owner/reentry refused` errors).
   - **`LakeportHybridDemo.app`:** Rotating `.portrait` -> `.landscapeLeft` -> `.portrait` reflowed `Name` from `{{39, 192}, {324, 40}}` to `{{101, 130}, {324, 40}}` (`+62pt` landscape `safeAreaInsets.left`, `-62pt` `safeAreaInsets.top`) and back to `{{39, 192}, {324, 40}}` with `UIKit Native [LIVE]` preserved.
4. **Shared-C Validation-Error Layout (`lp2_renderer.c` / `NativeBitmapSurface.swift`):**
   - Typing `"bad"` into `Display name` preserved the input box height at `36.0pt` (`{{14, 131}, {374, 36}}`), mounted `"Name cannot be bad"` at `{{14, 170}, {374, 16}}` (`maxY = 186.0pt`), and shifted `Passcode` down by `+19.0pt` (`y = 177.0 -> 196.0pt`), leaving `+10.0pt` clear vertical separation (`zero` overlap), then snapped `Passcode` back to `y = 177.0pt` when `"Ada"` cleared the error.
5. **VoiceOver / Accessibility Hierarchy (XCTest AX Snapshot Level):**
   - Single non-duplicate heading (`LAKEPORT HYBRID CONFORMANCE` match count `== 1`), accessible labels/values on all `UITextField` / `UISecureTextField` / `UITextView` / `UIButton` controls, `Disabled action` reporting `isEnabled == false` (`.notEnabled`), `<native-view>` (`conformance-native-badge`) exposed in paint order, and fallback child text (`FALLBACK_VISIBLE`) suppressed while mounted.

### 4.3 Retained iOS Simulator Screenshots (`1206x2622` px `@3x`)

All screenshots are retained under `/home/ubuntu/.cache/lakeport/tasks/apple-ssh-verify-20261126/screenshots/`:

| Screenshot Filename | Bytes | SHA-256 | Captured State |
| --- | --- | --- | --- |
| `01-conformance-initial-portrait.png` | `156,332` | `f2cd954acaaf9870eb34d8e2647a0b82c44753c330765d48f6ec2fe297a8c412` | Initial portrait render (`NV#1`, safe-area top `62pt`, footer sentinel aligned) |
| `02-conformance-validation-error.png` | `159,387` | `33395322340f51fa84062f48fc7d668cfd224e10c395343a717bc821c47e9574` | `"bad"` entered -> red `"Name cannot be bad"` with `+10pt` clearance above shifted `Passcode` |
| `03-conformance-after-edits-and-scroll.png` | `150,971` | `f11229257d1dd1137f6d0e838c3ed0c95ec61c03bd68c53bc74d8c845f911bf3` | `N=Ada\|PL=6\|L=LOCKED-42\|B=Line1\nLine2\|C=1\|E=1\|F=1\|SC=1\|DH=0`, `#scroll-box` scrolled & tapped |
| `04-conformance-landscape.png` | `147,562` | `22480b64ddabde78a0c0ae954f90e7da60f5b7712c3125a10bf55a8798296dee` | Landscape `replaceViewport` (`width=722pt`), `NV#1 upd=49` preserved |
| `05-conformance-restored-portrait.png` | `153,755` | `4afd5cb9cba8b187f86c6a04d05645bda1096bc595aaca4f95bc43cbe3a508ae` | Restored portrait (`width=374pt`), `NV#1 upd=50` preserved |
| `06-hybriddemo-initial-portrait.png` | `238,346` | `8495230bf0fff6ab670ff2c198d910b8de397fdb792968f58ce5e056aa9e6f57` | `LakeportHybridDemo.app` initial portrait (`Hello, World \| clicks: 0`, `0pt` CGImage flip) |
| `07-hybriddemo-after-ada-and-click.png` | `235,187` | `e7789c4de98522e09947100e01402955313d523e0a7b48fc14bb72ba1fb1e07b` | `LakeportHybridDemo.app` after typing `"Ada"` + clicking `"Increment (+1)"` -> `"Hello, Ada \| clicks: 1"` |
| `08-hybriddemo-landscape.png` | `211,114` | `4290ca730559cdb44b42baf476f8211e7d66952897a3e28d19ba08940e070f9a` | `LakeportHybridDemo.app` landscape `replaceViewport` with `UIKit Native [LIVE]` mounted |
| `simctl-conformance-light.png` | `178,928` | `c89569046294e50bba645e201efbfa83ff86752b88e7a61493652d7b660a5b30` | Direct `xcrun simctl io` light-appearance full-device capture (with Dynamic Island mask) |
| `simctl-conformance-dark.png` | `176,977` | `0c8462b356bc427954a19e15f6208330e4a59444e24d92705f724cc815c3b8dc` | Direct `xcrun simctl io` dark-appearance full-device capture |
| `simctl-hybriddemo-light.png` | `74,290` | `20467be73d178125f3b557b418e94adf0d8b3c9bb05e1dbe1e4db5c15b4ff770` | Cold-launch `xcrun simctl io` splash capture (interactive rendered states captured in `06`–`08` above) |

---

## 5. Remaining Open Gates (Not Claimed Here)

1. **Physical ARM64 Apple Silicon / iPhone / iPad hardware execution:** All Apple binaries tested here are `x86_64` macOS (`MACOS`) and `x86_64` iOS Simulator (`IOSSIMULATOR`) builds on `macos-vm` (`120Hz` ProMotion physics, GPU driver paths, and thermal/memory behavior on physical `arm64-apple-ios` hardware remain **UNRUN**).
2. **Production code signing & entitlements:** Tested binaries use ad-hoc signing (`codesign --sign -`); Developer ID / App Store provisioning profiles, hardened runtime / sandbox entitlements, and notarization remain **UNRUN**.
3. **Interactive spoken VoiceOver & rotor navigation:** Accessibility traits, non-duplicate labels, frames, and `.notEnabled` state were verified through XCTest's Accessibility snapshot queries, not human/spoken VoiceOver swipe-and-rotor sessions (**UNRUN**).
4. **Live iOS hardware keyboard & CJK marked-text IME composition:** Programmatic marked-text sequencing is covered in `AppleHybridUnitRegression` and `AppleAppKitHybridConformance`, while XCUITest exercised Latin `UITextField` / `UISecureTextField` / `UITextView` entry; live iOS Kana/Romaji/Pinyin candidate-bar composition on device/simulator remains **UNRUN**.
5. **Fresh Lean-to-C re-emission of `App.lp` demo module:** Gate 1 rebuilt all 221 framework C modules (`eff0e335...`) and all 198 Swift/shared-C host files from current HEAD, while linking the hash-verified 219-era `App.c` / `LakeportAppRoot.c` / `bundle.lpcss` conformance app fixtures.
