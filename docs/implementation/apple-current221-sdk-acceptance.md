# Apple Current 221-Module SDK Compiled-Component Acceptance

**Date:** 2026-11-23  
**Worktree / Base Commit:** `/home/ubuntu/.t3/worktrees/lakeport/t3-ff16b3b9` (branch `t3/apple-current221-acceptance`, base `79bd36ad348204a7a5d810416a0fb7ad647c9ed7`)  
**Current 221 SDK Reference Worktree (read-only):** `/home/ubuntu/.t3/worktrees/lakeport/t3-4d640d7a` (`22be75c7907fe073af455c24bc2306361d1978e0`)  
**Remote Build Host:** `macos-vm` (`x86_64`, Xcode 26.6 / Build `17F113`, Apple Swift `6.3.3`, Apple clang `21.0.0`, 24 GiB RAM)

> **Explicit Scope & Provenance Separation:** This acceptance builds **fresh 221-module macOS (`x86_64-apple-macos14.0`) and iOS Simulator (`x86_64-apple-ios17.0-simulator`) framework archives** from the verified current 221-module Entry2+Style emitted C closure, compiles **fresh Swift 6 + canonical C11 Apple host bridges**, proves **zero mixed/stale archive fallback** via Apple `ld64` `-map` attribution and `otool -tV` disassembly, and executes fresh macOS unit (**74/74 PASS**) and compiled-Lean AppKit (**57/57 PASS**) conformance plus ad-hoc signed iOS Simulator `.app` packaging.  
> It **explicitly separates** (a) **fresh 221 SDK archives & fresh Apple host code** from (b) **reused 219-era fixture `App.c`/`LakeportAppRoot.c`/`bundle.lpcss`** (no local Lean/C compiler wave allowed and `macos-vm` has no `lean`/`lake` installed) and (c) **reused pinned Lean 4.35.0 platform runtime archives** (`libStd`, `libInit`, `libleanrt`, `libuv`).  
> It does **not** claim to fix the open Wasm 1 MiB stack overflow on flat 10,000 `>4` `setProps` (source-only tail patch is separate and unapplied), does **not** silently relabel historical 219 results, and records live iOS Simulator visual verification as **partial** (initial portrait rendered and visually verified on `iPhone 17`, after which `macos-vm` T3 device support failed with `"Could not communicate with device support. Try refreshing devices."`).

---

## 1. Read-Only Input Coherence & 219 vs. 221 ABI Analysis

1. **Current 221-Module Closure Verification:**
   - Verified `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` (SHA-256 `7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd`, roots `LakeportWeb.Entry2.Root` + `LakeportStyle`, 133 hash-verified reuse + 88 fresh modules = **221 modules**) with `python3 tools/verify-runtime-closure.py`: **`verified 221 current modules`**.
   - Verified **0 source mismatches** against both `/home/ubuntu/.t3/worktrees/lakeport/t3-ff16b3b9` (`79bd36ad`) and `/home/ubuntu/.t3/worktrees/lakeport/t3-4d640d7a` (`22be75c7`).
   - Verified key current-221 indexed renderer sources:
     - `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean`: `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d`
     - `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean`: `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a`
   - Preserved local coherence manifest: `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/receipts/local-closure-221-coherence.json`.

2. **Exact 219 vs. 221 Closure Diff & ABI Compatibility of Reused App Fixture C:**
   - Diffing the current 221 closure against the archived 219 closure (`unify-history`) confirmed:
     - **+2 added modules:** `LakeportHost.Renderer.Diff.BaseIndex`, `LakeportHost.Renderer.Diff.FastPlacement`
     - **2 modified modules:** `LakeportHost.Renderer.CompleteDiff`, `LakeportHost.Renderer.Diff.Placement`
     - **217 unchanged modules:** byte-for-byte identical across 219 and 221, including all `LakeportStyle` / `LakeportWeb.Entry2` entry points called by `App.c` and `LakeportAppRoot.c` (`_lakeport_step` -> `_l_LakeportStyle_StyledApp_step___redArg`).
   - Therefore the explicitly reused 219-era fixture C/CSS (`App.c`, `LakeportAppRoot.c`, `bundle.lpcss`) links cleanly against the fresh 221-module framework archives with zero ABI mismatch while exercising the current 221 indexed renderer pipeline on every render step.

3. **Pinned Lean 4.35.0 Header Parity Check (`macos-vm` vs. Linux pinned 4.35.0):**
   - `lean/lean.h` (`eb951e1171d39b828e7ad60aed0b90759598b678bfe58cf85c65a1559c021bf9`), `lean/lean_gmp.h` (`f4dd6a073992fa8b9d776e9ff44b70133afdfd68f72823b19d1bfe63b247939d`), and `lean/lean_libuv.h` (`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`) on `macos-vm` match the pinned Linux Lean 4.35.0 headers byte-for-byte.
   - `lean/config.h` (`1863590299a50d68867004c1b235bee456de3f36a21b320e6e08a60447934129`) and `lean/version.h` (`9ff16b18e8e15f1d1b0afbb80c6af57490d0966e4c3052d2d4d28c408d40bb76` macOS / `247a255ebaafab98a4bc9691cd90b531b9c3e5fa03411fc8968920ea4d39d93e` iOS Simulator) pin Lean `4.35.0` (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`).
   - `macos-vm` has **no** `lean` or `lake` binary installed (`~/.elan` absent), so remote Lean 4.35 app re-emission is unavailable in this pass (and local Lean/C compilation is owned exclusively by Linux wave `1c18b1f7`).

---

## 2. Owned Tooling & Conformance Runner Hardening

All repository edits are restricted to `packages/lakeport-ios/Tests/Standalone/**` (plus documentation):

1. **[`packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py)** — Pure-Python Mach-O 64-bit (`MH_MAGIC_64` / `LC_BUILD_VERSION`) and BSD/GNU `ar` parser + Apple `ld64` `-map` / `otool -tV` post-link verifier:
   - Rejects non-Mach-O objects (ELF, Wasm, COFF), wrong architecture (e.g. `arm64` when `x86_64` required), wrong platform (`MACOS` vs. `IOSSIMULATOR`), duplicate members (strict by default for Lakeport `fw-*.a`; `--allow-duplicate-basenames` permitted only for upstream Lean `libStd`/`libInit`/`libleanrt`/`libuv`), missing/extra/stale modules (exact 221-module bijection against `closure/receipt.json`), and `/dev/shm` paths (including symlinks) **before** `mkdir`.
   - Enforces conservative RAM (`>= 16 GiB`) and disk (`>= 10 GiB`) headroom gates before heavy remote compiler waves.
   - Proves post-link executables carry zero secondary framework archives (`libComponentEntry2Closure_*.a`) and that all 9 current-221 indexed-renderer symbols come exclusively from `fw-{macos,ios}-221.a` with live `otool -tV` callchain edges.
2. **[`packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py`](../../packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py)** — Sequential `-j1` Apple framework archive compiler:
   - Compiles each of the 221 closure `.c` files sequentially (`start_new_session=True`), enforces per-process-group RSS watchdog (`<= 3072 MiB`), samples remote `memory_pressure -Q` + disk every 20 modules, builds the archive with `ar rcs` + `ranlib`, verifies 221-member Mach-O bijection, and writes full tool/header/flag/object/member/archive JSON receipts.
3. **[`packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py)** — Pure-Python negative/positive regression suite:
   - **7/7 PASS** on both localhost Linux (`0.025s`) and `macos-vm` (`0.149s`): rejects ELF, Wasm, COFF, ARM64 Mach-O, wrong Apple platform (`MACOS` in `IOSSIMULATOR` slot), mixed/stale/duplicate members, `/dev/shm` symlink paths before `mkdir`, and secondary framework archive fallback in `ld64` maps.
   - Direct CLI negative verification also confirmed rejection of real Linux ELF `libComponentEntry2Closure_linux.a`, real Wasm `libComponentEntry2Closure.a`, and `/dev/shm/lakeport-should-never-exist` before `mkdir`.
4. **[`packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh`](../../packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh)** — Hardened conformance harness:
   - **Removed latent mixed-archive bug:** deleted duplicate stale `$LEAN_RUNTIME/libComponentEntry2Closure_{macos,ios}.a` (178-member Nov 12 archives) link lines that previously followed `--fw-archive`.
   - Defaults `--jobs 1` (passed to both `swift build -j 1` and `swiftc -j 1`), enforces canonical disk-backed path guard before `mkdir`, enforces resource guards (`>= 16 GiB` RAM, `>= 10 GiB` disk) before every heavy compiler wave, hashes all 77 canonical shared C/header files under `packages/lakeport-desktop/linux/` included by `CLakeportLP2/shared/*.c`, emits Apple `ld64` `-map` files, and runs `verify-linked-binary` on both AppKit and iOS Simulator executables.

---

## 3. Fresh 221-Module Apple Framework Archives (Waves 1 & 2)

Compiled sequentially (`-j1`) on `macos-vm` with Xcode 26.6 (`17F113`), `Apple clang version 21.0.0 (clang-2100.1.1.101)` (`d2e4bf622758eee1bf7267c060497fb2c41e098d37b0fca8be73898dc7e14eda`), `ar` (`796d3d310da783252c83ae4a9a9f3c5c92dba0747bb81de3753ce61809be6947`), and `ranlib` (`0d41e97fd26c5dd2a268ddb1a5c07b7f8f9e6f0cd28922d92b5b19aec7c42849`), into **new owned paths** without touching prior `fw-macos.a`, `fw-ios.a`, or runtime caches:

| Wave / Archive | Target Triple & SDK | Flags | Bytes | Archive SHA-256 | Mach-O Verification | Bijection | Elapsed / Peak RSS / Remote Headroom |
| --- | --- | --- | ---: | --- | --- | --- | --- |
| **Wave 1: `fw-macos-221.a`** | `x86_64-apple-macos14.0`, `MacOSX26.5.sdk` | `-O1 -ffunction-sections -fdata-sections -w` + pinned Lean 4.35.0 headers | 32,647,808 | `d61d1fea3129c9649570b8e3d91c193ec88dcf83d15a360d9005a6e05515ae8b` | 221/221 `MH_MAGIC_64` `x86_64` `MACOS` (`minos 14.0.0`, `sdk 26.5.0`) | **Exact 221/221** | `263.035s`; `72%` free RAM (`17.28 GiB`), `62.43 GiB` disk *(driver RSS `7.82 MiB` pre-pgid patch)* |
| **Wave 2: `fw-ios-221.a`** | `x86_64-apple-ios17.0-simulator`, `iPhoneSimulator26.5.sdk` | `-O1 -ffunction-sections -fdata-sections -w` + pinned Lean 4.35.0 headers | 28,658,712 | `3cad62bf0529343c1d6e2dd86a7618465bf66ce22114a8581f78c3e3382ba2e7` | 221/221 `MH_MAGIC_64` `x86_64` `IOSSIMULATOR` (`minos 17.0.0`, `sdk 26.5.0`) | **Exact 221/221** | `312.453s`; peak pgid RSS `141.37 MiB` (`ru_maxrss 134.37 MiB` `<= 3072 MiB`), `72%` free RAM (`17.28 GiB`), `62.36 GiB` disk |

Preserved archives and receipts:
- Local disk cache: `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/archives/{fw-macos-221.a,fw-ios-221.a}` and `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/receipts/{fw-macos-221-receipt.json,fw-ios-221-receipt.json}`.
- Remote `macos-vm` (retained 59 MiB only; scratch removed): `~/lakeport-tasks/apple-current221-acceptance-20261123/{fw-macos-221,fw-ios-221}`.

---

## 4. Fresh vs. Reused Component Matrix (Wave 3)

| Category | Component | Provenance Status | Exact Digest / Count |
| --- | --- | --- | --- |
| **Fresh 221 SDK** | `fw-macos-221.a` | **Freshly compiled** from verified 221 closure (`7c1c9858...`) | `d61d1fea3129c9649570b8e3d91c193ec88dcf83d15a360d9005a6e05515ae8b` (221 members) |
| **Fresh 221 SDK** | `fw-ios-221.a` | **Freshly compiled** from verified 221 closure (`7c1c9858...`) | `3cad62bf0529343c1d6e2dd86a7618465bf66ce22114a8581f78c3e3382ba2e7` (221 members) |
| **Fresh Apple Host** | `packages/lakeport-ios` Swift/C sources (121 files) | **Freshly compiled** (`Apple Swift 6.3.3`, `-strict-concurrency=complete -warnings-as-errors -j1`) | Manifest `4948c579c152977874889be30f3e71751918d74159d8112e45a53f4b48f159e3` |
| **Fresh Canonical Shared C** | `packages/lakeport-desktop/linux/*.{c,h}` (77 files, incl. `layout_native.c` `95d6ffed...`, `lp2_wire_native.c` `909c450f...`) | **Freshly compiled** into `CLakeportLP2` (`-Werror`) | Manifest `a51899f6d267a435dda41f7d5dfc9a12cf61490e4ade61dcb8e0967708a3fb69` |
| **Reused App Fixture C/CSS** | `App.c`, `LakeportAppRoot.c`, `bundle.lpcss` | **Explicitly reused 219-era generated fixture** from `apple-acceptance-closeout-20261122/artifacts` (NOT fresh Lean re-emission; compiled fresh into Mach-O `.o` by Xcode clang) | `App.c` `1247bc3d...`, `LakeportAppRoot.c` `6603f074...`, `bundle.lpcss` `b3330387...` |
| **Reused Platform Runtime (macOS)** | `libStd_macos.a`, `libInit_macos.a`, `libleanrt_macos.a`, `libuv.a` | **Reused pinned Lean 4.35.0 platform runtime** (verified `x86_64 MACOS` Mach-O + header parity; NOT claimed new SDK) | `b02baeef...`, `59894758...`, `b5c59418...`, `04a5df31...` |
| **Reused Platform Runtime (iOS Sim)** | `libStd_ios.a`, `libInit_ios.a`, `libleanrt_ios.a`, `libuv.a` | **Reused pinned Lean 4.35.0 platform runtime** (verified `x86_64 IOSSIMULATOR` Mach-O + header parity; NOT claimed new SDK) | `e0cd82e5...`, `9e094c91...`, `c6c09364...`, `821a86ec...` |

---

## 5. Wave 3 Conformance Results & Post-Link Indexed-Renderer Proofs

Executed sequentially (`--jobs 1 --ios-app`) on `macos-vm` with `72%` free RAM (`17.28 GiB`) and `62.10–62.30 GiB` free disk across all 5 resource checkpoints (`init`, `swiftBuild`, `unitCompile`, `appkitCompile`, `iosCompile`). Full receipts and logs are preserved in `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/receipts/`.

| Built Executable | SHA-256 | Result |
| --- | --- | --- |
| `AppleHybridUnitRegression` | `8647e6a74530e00f561276007edbbb7cf88746619c3b192ea7f20a0dad4b2b8f` | **74/74 PASS** |
| `AppleAppKitHybridConformance` (`x86_64 MACOS`) | `37ebec96ce4224746ca8a60ab5ac8af13ef78c1dbe4768e2bbc131ecf7c0005c` | **57/57 PASS** (`ALL_APPKIT_CONFORMANCE_CHECKS_PASSED`; actual `^PASS:` count in `AppleAppKitHybridConformanceMain.swift` is 57, not 59) |
| `AppleHybridConformance.app/AppleHybridConformance` (`x86_64 IOSSIMULATOR`) | Pre-codesign `743bf28d1db277f5a6f6c299038176a0eb998e9e4f06786f6f458886bbbc1160`; Post-codesign (ad-hoc `codesign --force --sign -`, **NOT** production authority) `4e03ab4e98713af89e45a144e56bc2c5388901ef3d8b64485e0368e52a23b9f4` | **Compiled, linked, verified, ad-hoc signed** |

### Post-Link Verification (`appkit-link-proof.json` & `ios-link-proof.json`)

Both `AppleAppKitHybridConformance` and `AppleHybridConformance.app/AppleHybridConformance` passed every post-link check:

- **`secondary_framework_archive_linked: false`:** Zero old `libComponentEntry2Closure_{macos,ios}.a` members linked.
- **Exact 5 linked archives only:** `fw-{macos,ios}-221.a` (**221/221 members**, 106,795 symbols), `libInit_{macos,ios}.a` (653 members), `libStd_{macos,ios}.a` (494 members), `libleanrt_{macos,ios}.a` (32 members), `libuv.a` (34 members).
- **All 9 current-221 indexed-renderer symbols attributed by `ld64` `-map` strictly to `fw-{macos,ios}-221.a`:**
  - `LakeportHost.Renderer.CompleteDiff.o`: `_l_Lakeport_Host_Renderer_emitPresented___redArg`, `_l_Lakeport_Host_Renderer_Complete_emit`, `_l_Lakeport_Host_Renderer_Complete_emitFastCore`, `_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev`
  - `LakeportHost.Renderer.Diff.Placement.o`: `_l_Lakeport_Host_Renderer_placeFast`
  - `LakeportHost.Renderer.Diff.BaseIndex.o`: `_l_Lakeport_Host_Renderer_indexForest`, `_l_Lakeport_Host_Renderer_indexForestCount`, `_l_Lakeport_Host_Renderer_trimCheckedIndexed`, `_l_Lakeport_Host_Renderer_updatePropsIndexed`
- **All 8 live disassembly callchain edges verified in `otool -tV` on both executables:**
  1. `_lakeport_step` -> `_l_LakeportStyle_StyledApp_step___redArg` (`jmp`)
  2. `_l_Lakeport_Host_Renderer_emitPresented___redArg` -> `_l_Lakeport_Host_Renderer_Complete_emit` (`jmp`)
  3. `_l_Lakeport_Host_Renderer_Complete_emit` -> `_l_Lakeport_Host_Renderer_Complete_emitFastCore` (`callq`)
  4. `_l_Lakeport_Host_Renderer_Complete_emit` -> `_l_Lakeport_Host_Renderer_placeFast` (`callq`)
  5. `_l_Lakeport_Host_Renderer_Complete_emitFastCore` -> `_l_Lakeport_Host_Renderer_indexForest` (`callq`)
  6. `_l_Lakeport_Host_Renderer_Complete_emitFastCore` -> `_l_Lakeport_Host_Renderer_trimCheckedIndexed` (`callq`)
  7. `_l_Lakeport_Host_Renderer_Complete_emitFastCore` -> `_l_Lakeport_Host_Renderer_updatePropsIndexed` (`callq`)
  8. `_l_Lakeport_Host_Renderer_Complete_emitFastCore` -> `_l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev` (`callq`)

---

## 6. Secondary Live iOS Simulator Visual Verification (Partial)

Installed fresh 221-module `AppleHybridConformance.app` (`4e03ab4e...`) onto `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, iOS 26.5, `macos-vm`) and drove it via T3 `device_open` -> bound `agent-device` + `device_screenshot` (never touching pre-existing booted simulators `iPhone 17 Pro`, `iPhone 17e`, or `HA-Portfolio-20261119`):

- **Step 1 (Initial portrait — PASS, visually inspected):**
  - Evidence preserved in `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/evidence/`:
    - `01-initial-portrait.png` (`1206x2622 @3x`, 179,361 B, SHA-256 `140448aac1b023418cdac6a5532201c4e41c0063459fd8f029f50e68c5465ab2`)
    - `01-initial-ax.json` (9,174 B, SHA-256 `dc8c1f0840d736865296351d7e22368957e6c124bfcd57a95a0e7e0afddc593f`)
  - Visually verified blue header below safe area, `Display name` `(14,131,374,36)`, `Passcode` `(14,177,374,36)`, `Locked code` `(14,223,374,34)`, `Bio notes` `(14,267,374,68)`, `Disabled action` `enabled=False`, `NV#1 upd=3 ready=true clicks=0;enter=0;scroll=0` `(14,389,374,44)`, and `FOOTER_RED_SENTINEL` at `y=590` with clean layout and zero clipping/overlap.
- **Step 2+ interactive UI walkthrough — STOPPED due to remote device-support failure (partial):**
  - `agent-device fill @eN "bad" --settle` initially timed out in XCTest quiescence on the blinking cursor; following `agent-device`'s guidance, Step 2 switched to `press 120 149` + `type "bad"`, which stalled after `Opened: dev.lakeport.applehybridconformance`.
  - Subsequent `device_screenshot` failed with: `"Device screenshot failed: Could not communicate with device support. Try refreshing devices."`
  - Following that error's advice once via `device_list` returned `macos-vm` status `"failed"` with: `"Device list failed: Could not communicate with device support. Try refreshing devices."`
  - Attempting to close our `iPhone 17` session via `device_close(shutdown=true)` also failed with: `"Device close failed: Could not communicate with device support. Try refreshing devices."`
  - Per T3 device rules, simulator UI automation stopped cleanly without falling back to SSH/simctl UI driving; Steps 2–6 live simulator interactions remain **unrun** against the 221 binary (though identical input-error layout, focus, masked passcode, multiline, scroll-clip, and AppKit hit-testing semantics passed 57/57 compiled-Lean AppKit checks against the fresh 221 macOS binary).

---

## 7. Explicit Unrun Gates, Known Issues & Trust Boundaries

- **Wasm 1 MiB stack overflow on flat 10,000 `>4` `setProps`:** Known renderer issue addressed by a separate source-only tail patch (not applied in this closure). Passing macOS/iOS Simulator builds and tests here do **not** prove or claim that Wasm stack overflow is fixed.
- **Fresh Lean 4.35 app re-emission:** `App.c` and `LakeportAppRoot.c` were explicitly reused from the verified 219-era fixture (`1247bc3d...`, `6603f074...`); fresh Lean 4.35 app re-emission against the 221 `.olean`s remains unrun here because Linux `1c18b1f7` owns local Lean/C waves and `macos-vm` has no `lean`/`lake` installation.
- **Interactive live iOS Simulator Steps 2–6 on the 221 binary:** Stopped after Step 1 visual verification due to `macos-vm` T3 device-support outage (`Could not communicate with device support. Try refreshing devices.`).
- **Physical ARM64 iOS hardware & production signing:** Verified on `x86_64` macOS and `x86_64-apple-ios17.0-simulator` with ad-hoc `codesign --sign -`, not physical ARM64 devices or production Apple signing authority.
- **Interactive VoiceOver speech/gestures & hardware/CJK IME:** AX snapshot presence is not spoken VoiceOver usability proof; hardware keyboard shortcuts and CJK IME marked-text composition were not exercised interactively.
- **Proof vs. Trusted Host Boundary:** The 7 kernel-checked `App` theorems (`proof-axioms.log`, standard axioms only) cover pure Lean state transitions only; C11 layout/style (`layout_native.c`), Swift/UIKit/AppKit bridges, Apple toolchains, and OS runtimes remain empirical test targets.

---

## 8. Resource Telemetry & Cleanup

- **Localhost (Ubuntu):** All staging disk-backed under `/home/ubuntu/.cache/lakeport/tasks/apple-current221-acceptance-20261123/` (zero `/dev/shm` usage). Post-run `audit.read_cgroup_resources()`: `MemAvailable = 44.59 GiB`, `cgroup_headroom_gib = 23.12 GiB` (`>= 16 GiB`), `disk_free_GiB = 26.11 GiB` (`>= 10 GiB`), `cgroup_oom_kill = 11` unchanged (`0` in this agent scope). Zero borrowed artifacts or protected toolchains modified.
- **Remote `macos-vm`:** All 3 compiler waves ran sequentially (`-j1`) at `72%` free RAM (`17.28 GiB >= 16 GiB`) and `62.10–62.43 GiB` free disk (`>= 10 GiB`); Wave 2 peak process-group RSS `141.37 MiB` (`ru_maxrss 134.37 MiB <= 3072 MiB`). Post-cleanup removed ~401 MiB of remote scratch (`closure-221`, `conformance-run`, `repo`, `reused-app-fixture`, `fw-*/obj`), retaining only the two verified 221 archives (`59 MiB` total) under `~/lakeport-tasks/apple-current221-acceptance-20261123/{fw-macos-221,fw-ios-221}`; post-run `macos-vm` disk `62 GiB` free (`memory_pressure -Q` `61%` free while `iPhone 17` remains booted due to the T3 `device_close` device-support failure). Prior `~/lakeport-tasks/apple-conformance-20261122`, `~/lakeport-macos-runtime`, and `~/lakeport-ios-runtime` were untouched.


## 9. Parent handoff preservation and verifier review

The task reported completion with six files still uncommitted at `79bd36ad`. Parent preserved those exact files before copying them into the audit checkout: `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/apple-current221-uncommitted-handoff/handoff.tar`, SHA-256 `5c251a1dea08b7912c671a287e1b3ece587983c88f96819e2a63ac932d64535c`. There was no author commit to cherry-pick at handoff. After preserving and verifying the bytes, parent committed the original six files unchanged as `c7c3eab0` on the source branch to leave a clean preservation checkpoint. The audit checkout separately includes the verifier corrections below; historical receipts retain their original identities.

Parent directly re-inspected both retained archives: all 442 Mach-O object digests match the per-module compilation receipts, with exact 221-module inventory and platform checks. All 121 original Apple inventory hashes and 77 shared C/header hashes match the author worktree. The parent subsequently changed only three Python tooling files in that inventory; the Swift/C sources remain identical. Retained run logs contain exactly 74 unit and 57 AppKit PASS lines. Recorded linker JSON attributes all nine indexed symbols to the exact expected framework path, records eight call edges and lists five linked archives.

The archived conformance executables, raw linker maps, nm output and disassembly were pruned during remote cleanup. Parent therefore inspected the recorded linker JSON but could not independently regenerate it from retained executable bytes. A follow-up must retain those outputs and repeat the strengthened post-link checks before final promotion.

Four added negative fixtures exposed real false passes in the original verifier: same archive basename at a different path, undefined symbols counted as definitions, duplicate linker-map object indices and duplicate required-symbol records. Parent corrected those cases, added normalized module-alias rejection and resource/output-path safeguards, and now passes fourteen lightweight Python groups. The builder now checks resources before each compiler launch (the recorded original waves sampled every twenty modules), rejects unsafe archive names/non-finite RSS limits and requires a fresh output directory. These wrapper changes have not yet repeated the remote compiler wave.

Device discovery responded as ready during parent review, with no open session. The historical outage and incomplete live Steps 2–6 remain recorded above; a newly bound device session and fresh evidence are required to close them. No SSH/simctl UI fallback is authorized by this recovery.

## 10. Artifact-retention follow-up checkpoint (2026-11-23)

See [Apple Current-221 Artifact Retention & Live iOS Closeout Checkpoint](apple-current221-artifact-retention-closeout.md). That follow-up hardened `apple_archive_verifier.py`, `build_apple_framework_archive.py`, `run_apple_hybrid_conformance.sh`, and `test_apple_archive_verifier.py` (disk-spooled owned-pgid watchdog, targeted Darwin `ps -g <pgid>` RSS tracking, streaming `otool -tV` disassembly verification, strict new-`--out` enforcement, and pinned archive/runtime/fixture digests; **20/20** unit tests PASS on both Linux and `macos-vm`), verified all 221 closure/archive/runtime/header/fixture hashes, and cleanly shut down the leftover owned `iPhone 17` simulator (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) via T3 `device_open` + `device_close(shutdown=true)` (`macos-vm` free RAM rose `61%` -> `66%`, `15.84 GiB`). Because `macos-vm` remained below the `16.00 GiB` conservative RAM floor due to unowned host occupancy (three unrelated booted iOS 26.5 simulators plus active unowned `swift-frontend` builds), the remote conformance run halted fail-closed before creating any output directory; post-link artifact retention, offline verifier replay, and live iOS Simulator Steps 1–6 remain pending until `macos-vm` clears `>= 16.00 GiB` conservative free RAM.

