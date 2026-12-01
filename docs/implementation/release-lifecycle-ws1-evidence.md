# WS1 evidence: hermetic release and consumer lifecycle

Measured results for [release-lifecycle-ws1.md](release-lifecycle-ws1.md), from the plan in
[agent-lifecycle-parity-plan.md](agent-lifecycle-parity-plan.md) (L5, L6, L7, and L1 jointly with WS2). Last updated
2026-12-01.

- Raw receipts, audit reports, checksums and canary results:
  - `~/.cache/lakeport/tasks/release-ws1-20261129/evidence/`, per candidate (`linux-x64-run1/`, `linux-x64-rc2/`,
    `linux-x64-rc3/`, `linux-x64-rc5/`, `darwin-x64-rc3/`), and `~/.cache/lakeport/tasks/release-ws1-20261129/D-win2/evidence/` for
    win32-x64;
  - plus the device probe logs (`ios-probe-darwin-x64-rc3.log`, `android-uiautomator-rc3-verified.xml`).
- Every cell is `passed`, `failed`, `blocked` or `unsupported`, as observed. Nothing is inferred.
- All runs are local. GitHub Actions has not started a job on this repository since 2026-11-25 (account billing or
  spending limit), so every CI check on #30 shows "job was not started".

## Hermetic release pipeline (deliverable 1)

`scripts/release/hermetic/build-release.sh` runs the stages below from a clean clone.
- Inputs:
  - `packages/lakeport-cli/release-inputs.lock.json`, which pins URLs with measured SHA-256 for every host;
  - repository sources.
- `.lakeport/toolchain.json`, developer task caches and `~/Android` are never read. Stage 80 proves it under strace.

Stages: 00 fetch, 10 toolchains, 20 web runtime, 30 Android runtime, 35 Apple runtime (darwin only), 40 CLI, 50 runtime
closure (with Android and Apple framework archives), 60 Emscripten sysroot cache, 65 prebuilt SDK olean/C cache,
70 bundle, 80 audit.

### linux-x64, rc.5 (6b2c2b17 = main e18c9365 + WS1; 12 vCPU, load 19–28, `--jobs 4`, offline)

| Stage | Status | Time |
|---|---|---|
| 00-fetch | passed | 12 s |
| 10-toolchains | passed | 120 s |
| 20-webrt | passed | 2632 s |
| 30-android-runtime | passed | 2371 s |
| 35-apple-runtime | unsupported (needs macOS + Xcode) | — |
| 40-cli | passed | 544 s |
| 50-closure (221 modules + `libLakeportFramework_android.a` for arm64-v8a and x86_64) | passed | 1523 s |
| 60-em-cache (13 non-LTO sysroot archives + record, no `sanity.txt`) | passed | 687 s |
| 65-sdk-cache (31 shipped-SDK entries; 6 probe-app entries dropped) | passed | 114 s |
| 70-bundle (deterministic) | passed | 67 s |
| 80-audit: strace replay of 50/60/65/70 | **passed: 0 forbidden opens in 2,640,340 open/exec calls**; `bundle.py --verify` passed | 5412 s |

Artifacts:

| Artifact | Bytes | sha256 |
|---|---|---|
| `lakeport-1.0.0-rc.5-linux-x64.tar.gz` (CLI) | 212,890,351 | `23b067e7…` |
| `lakeport-runtime-1.0.0-rc.5-linux-x64.tar.gz` (`lakeport.runtime-bundle/3`) | 180,500,661 | `6987cc52…` |

The release manifest records `hermetic: true`, `git_dirty: false` and the input-lock hash. Earlier candidates rc.1–rc.3
passed the same audit, with 2.60 M, 2.61 M and 2.57 M calls and 0 forbidden opens. The CLI build uses the DAG-parallel
`build.sh`: 999 s serial, 303 s at `--jobs 4` and 186 s at `--jobs 6`, on the same tree.

### darwin-x64, rc.3 (macos-vm: x86_64, macOS 26.7.2, Xcode 26.6, `--jobs 6`)

Stages 00–70 passed, including `35-apple-runtime`. That stage builds Lean runtime/Init/Std/libuv for `macos-x86_64`,
`macos-arm64`, `ios-sim-x86_64`, `ios-sim-arm64` and `ios-arm64`. Stage 50 also builds the Apple framework archives.

- 80-audit is `unsupported`, because strace is unavailable on Darwin. `bundle.py --verify` and the CLI smoke test
  passed.
- Archives:
  - CLI: 243,618,700 B, `d6b6e6ad…`;
  - runtime bundle: 209,539,951 B, `9284a680…`.
- The Wasm `libInit.a`, `libStd.a` and `libuv.a` are byte-identical to linux-x64. Stages 20/30/35 compile with
  `-ffile-prefix-map`, so no build-directory paths are embedded.

### darwin-x64, rc.5 (`a307b9f3` = main e18c9365 + WS1; macos-vm, load 33–52 from other sessions, `--jobs 6`, offline)

| Stage | Status | Time |
|---|---|---|
| 00-fetch | passed | 195 s |
| 10-toolchains | passed | 996 s |
| 20-webrt | passed | 2762 s |
| 30-android-runtime | passed | 2325 s |
| 35-apple-runtime (5 slices) | passed | 2924 s |
| 40-cli | passed | 989 s |
| 50-closure (web + Android + Apple framework archives) | passed | 3779 s |
| 60-em-cache (dev link 2441 s, release 124 s) | passed | 2577 s |
| 65-sdk-cache (31 SDK entries kept, 6 dropped) | passed | 143 s |
| 70-bundle | passed | 158 s |
| 80-audit | unsupported (no strace on Darwin); `bundle.py --verify` passed | 60 s |

- First macOS run of the #31 compile-lock code. Timed compiles use `Toolchain.runTimedCancellable` (the process-group
  runner's own TERM→KILL timeout, since macOS has no GNU `timeout`); no timeouts or lock errors occurred.
- Archives:
  - CLI `lakeport-1.0.0-rc.5-darwin-x64.tar.gz`: 264,797,769 B, `0e0a72f7…`;
  - runtime bundle: 230,930,431 B, `ff7eab94…`.
- The rc.5 consumer canary on darwin was not run (stopped after `install` passed in 25.1 s, by decision); rc.3's
  canary below is the latest darwin consumer evidence.

### win32-x64, `0.1.0-ws1` (windows-dev, 2 vCPU, Git Bash; measured at `251b85d5`)

| Stage | Status | Time |
|---|---|---|
| 00-fetch | passed | 26 s |
| 10-toolchains | passed | 275 s |
| 20-webrt | passed | 70 min |
| 30-android-runtime | passed | 64 min |
| 35-apple-runtime | unsupported (needs macOS) | — |
| 40-cli (`--jobs 2`; pinned zlib 1.3.1 linked statically; system DLLs only) | passed | 1623 s (serial: 2389 s) |
| 50-closure (Android ABIs + `windows/x64/libComponentEntry2Closure.a`, 221 COFF objects, 13,787,912 B) | passed | 678 s |
| 60-em-cache | passed | 1879 s |
| 65-sdk-cache | not run: the stage landed after this candidate | — |
| 70-bundle (double build byte-identical) | passed | 156 s |
| 80-audit | strace unsupported on Windows; `bundle.py --verify` (2049 files) and CLI smoke passed | 94 s |

- Archives:
  - CLI `lakeport-0.1.0-ws1-win32-x64.zip`: 198,692,053 B, `b6fe2e8a…`;
  - runtime bundle: 158,894,363 B, `da3bf84a…`.
- Lock entries are measured. The Wasm `libInit.a`, `libStd.a` and `libuv.a` are byte-identical to linux-x64.
- `libleanrt.a` still differs from the Unix hosts (`449bf3be…`): clang embeds Windows path separators that
  `-ffile-prefix-map` does not rewrite. Each host is deterministic on its own.
- This candidate predates the merge with #31 and the signing split, so a win32 rc on the merged branch is still to run.

## Consumer lifecycle canaries (deliverables 3–5)

`scripts/release/consumer-canary.sh` runs as a fresh consumer:
`env -i HOME=<new> PATH=<installed>:/usr/bin:/bin`, with no `LAKEPORT_*`/`XDG_*` variables. The Android SDK is found as an
existing `~/Android/Sdk`.

The template's test IDs use `data-testid` only:

| Platform | Identifier |
|---|---|
| web | DOM attribute |
| Android | `resource-id` = `<appId>:id/<testid>` |
| iOS | `accessibilityIdentifier` |
| Windows | UIA `AutomationId` |
| Linux | unsupported (GTK 4.14 exposes no AT-SPI accessible-id) |

Spoken names (`content-desc`, accessibility labels) are never test IDs.

### linux-x64, rc.5

| Target | check | build | probe |
|---|---|---|---|
| install / init / doctor | — | passed 13.5 s / 197 s / 1.6 s | — |
| web | passed 7.9 s | passed, `--release` 68.8 s (LTO link; the benchmark took 1631 s total, 1245 s of it link) | passed: Wasm booted in headless Chromium, `data-testid` 3/3 |
| android | passed | passed, `--release` 112.5 s: signed APK with native `liblakeport_lp2.so` for arm64-v8a and x86_64 | passed: **sha-verified** fresh install on `agent-api35` (Android 15) via T3 device tools; visible names rendered |
| android test IDs | — | — | blocked in the canary (agent-device cannot read `resource-id`). **Verified by uiautomator dump** on a sha-verified rc.3 install (session closed): `resource-id=dev.lakeport.probe:id/<testid>` on all 5 nodes, `content-desc` empty on the containers, `Main tabs` on the footer |
| linux | passed | passed 57.7 s | passed: GTK app under Xvfb; AT-SPI matched `Welcome to Probe`, `Main tabs`, `Camera & Media` |
| linux test IDs | — | — | unsupported (GTK 4.14) |
| ios, macos, windows | unsupported (host) | | |

**Prebuilt SDK cache (stage 65) from a consumer install.** Cold `check` of a fresh template copy on the same install, at
load 19–24:

| | Modules compiled | Times |
|---|---|---|
| With the bundled cache | 3 of 8 (`MobileRoutes`, `App`, `LakeportAppRoot`) | 10.9 / 10.9 / 10.3 s |
| Cache moved aside | 8 of 8 | 16.9 / 12.7 / 15.6 s |

### win32-x64, `0.1.0-ws1` (canary: 10 passed, 2 blocked)

| Target | check | build | probe |
|---|---|---|---|
| install / init / doctor | — | passed 23.5 s / 315.2 s / 28.4 s (doctor also passed from plain `cmd.exe` and PowerShell) | — |
| web | passed 224.6 s | passed, `--release` 324.7 s | passed: Wasm booted in headless Microsoft Edge, `data-testid` 3/3 |
| android | passed 20.1 s | passed, `--release` 261.5 s: signed APK with native `liblakeport_lp2.so` | blocked: no emulator on windows-dev |
| windows | passed 21.4 s | passed 167.5 s: `probe.exe` 9,482,752 B, Direct2D host, app-local CRT | blocked: UIA `AutomationId` probe needs an interactive desktop, not headless SSH |
| ios, macos, linux | unsupported (host) | | |

The Windows signing check on this candidate showed `--release` refusing an unsigned build, as that branch required at
the time. The merged branch applies the approved split: `--release` without `--cert` is unsigned with a notice, and
`--distribute` refuses it. The merged behaviour is unit-tested but not yet re-run on windows-dev.

### darwin-x64, rc.3

| Target | check | build | probe |
|---|---|---|---|
| install / init / doctor | — | passed (init installs Lean, emsdk, Tailwind, the v3 runtime and a managed JDK 17); doctor: all targets ready | — |
| web | passed | passed `--release` | blocked: no headless Chromium on macos-vm |
| android | passed | passed `--release`, signed APK | blocked: no Android emulator on macos-vm |
| ios (simulator) | passed | passed, universal `x86_64+arm64` `.app` | passed (T3 device tools, iPhone 17 simulator, iOS 26.5, installed binary sha-matched). `identifier` is set on all 5 nodes; labels `Welcome to Probe` / `Main tabs` are intact; no label equals a test ID |
| macos | passed | passed `.app` | blocked: `codesign --verify --deep --strict` passed; UI accessibility probe not run |

### Corrections recorded during the run

- **rc.2 and the first rc.3 Android probe results were invalid.**
  - Each canary signs with a new throwaway key, so reinstalling over the previous app failed with
    `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. That failure was masked, and those probes inspected the rc.1 app.
  - The canary now uninstalls, installs, compares the device's `base.apk` sha256 with the built APK, and checks every
    step's exit status.
  - rc.1 and rc.3 (re-run) onward are valid.
- **An "Android test IDs land in content-desc" report was withdrawn.** It came from the same stale rc.1 app.
- **rc.4's SDK cache missed `LakeportRouter` and `LakeportRouter.UI`.** They are `.lp` sources whose admission hash
  covers the lowered Lean. Stage 65 now selects `.lp` modules by shipped module identity, and the CLI cache key still
  binds the consumer's own lowering.

## L1 diagnosis (with WS2)

The 1245 s release "link" was Emscripten rebuilding sysroot libraries inside the link.
- The v2 bundle shipped the `-noexcept` libc++/libc++abi/compiler_rt archives, but real `-fwasm-exceptions` builds link
  the `-except`/`-wasm-sjlj` set.
- It also shipped a machine-path `sanity.txt`, which made Emscripten clear the cache.

v3 ships exactly what stage-60 reference builds produce, plus a provenance record, and the contract requires the
per-schema set (`v2_/v3_required_em_cache_files`). Consumer release web builds now take 46–77 s in total, and the LTO
link is about 27 s.

## Decisions (approved by Russell, 2026-11-30)

- **Signing, Expo-style split.**
  - `--release` uses signing flags when given. Otherwise it is debug-key (Android) or ad-hoc (Apple) signed, announced on
    stderr, and recorded as `signingStatus` with `distributionVerified=false`.
  - `--distribute` always requires real credentials and fails closed.
  - Partial credentials are always an error.
- **Compile-lock wait policy** (`compile-lock-fairness-proposal.md`, #31).
  - WS1's `lib.sh` implements the pipeline class: one bounded deadline for both locks (default 3600 s), so a timeout
    becomes a `blocked` receipt; waits over 10 s are reported; a 30 s unlocked yield; lockdir owners in the canonical #32 format, so stale-owner reclaim interoperates with `build.sh`, `build.ps1`, the CLI and `build-runtime-closure.py`. #32 was checked on windows-dev (Git Bash): every live holder was respected and every dead holder reclaimed.
  - `touch $WORK/.lock-hold` gives another owner a guaranteed slot without signals.

## Not done / open

- **CI:** blocked by GitHub billing (above).
- **Hosts:**
  - darwin-arm64 is blocked: no arm64 Mac was reachable, and some lock entries for it are `unmeasured`.
  - linux-arm64 is unsupported: there are no upstream emsdk/NDK host binaries for it.
- **win32-x64:**
  - Android and Windows UI probes are blocked: no emulator, and no interactive desktop over SSH.
  - A candidate built on the merged branch (with #31, stage 65 and the signing split) has not run yet.
- **Android ABIs:** `armeabi-v7a` and `x86` are unsupported; the packager targets `arm64-v8a` and `x86_64`.
- **Unverified:**
  - real Apple distribution signing, since no Developer identity is installed;
  - Windows `--cert` signing with a real `.pfx`. Flags, config and `signtool.exe` discovery are tested.
- **Linux AT-SPI probe:** it asserts visible names. `banner`/`status` roles are not yet covered; GTK 4.14 blanks their
  labels.
