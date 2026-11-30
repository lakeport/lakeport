# WS1 evidence: hermetic release and consumer lifecycle (2026-11-30)

Measured results for [release-lifecycle-ws1.md](release-lifecycle-ws1.md), from the plan in
[agent-lifecycle-parity-plan.md](agent-lifecycle-parity-plan.md) (L5, L6, L7, and L1 jointly with WS2).
Raw receipts, logs and canary results are kept under `~/.cache/lakeport/tasks/release-ws1-20261129/evidence/`
(`linux-x64-run1/`, `linux-x64-rc2/`, `ios-probe-darwin-x64.log`) and in each worker task dir named below.
Every cell below is `passed`, `failed`, `blocked` or `unsupported`, as observed. Nothing is inferred.

## Hermetic release pipeline (deliverable 1)

`scripts/release/hermetic/build-release.sh` runs stages 00–80 from a clean clone. Its only inputs are
`packages/lakeport-cli/release-inputs.lock.json` (pinned URLs with measured SHA-256) and repository sources.
`.lakeport/toolchain.json` and developer task caches are never read.

### linux-x64 (t3-dev, 12 vCPU, load 12–20, `--jobs 4`, offline after one fetch)

| Stage | rc.1 (0df6c721) | Notes |
|---|---|---|
| 00-fetch | passed, 5.8 s | content-addressed cache, sha256-verified |
| 10-toolchains | passed, 93 s | Lean 4.35.0, emsdk 3.1.44 (clang sha pinned), NDK r28c (9 tool hashes), SDK 35, Tailwind 4.3.5 |
| 20-webrt | passed, 1302 s | Wasm `libInit`/`libleanrt`/`libuv`/`libStd`. `libInit.a` has 653/653 objects and `libStd.a` 494/494 objects byte-identical to the historical developer build |
| 30-android-runtime | passed, 1526 s | `arm64-v8a`, `x86_64`; relocatable `lakeport.android-runtime/2` receipts |
| 40-cli | passed, 454 s | DAG-parallel `build.sh` (serial 999 s → 303 s at `--jobs 4`, 186 s at `--jobs 6` under lower load) |
| 50-closure | passed, 1501 s | 221 modules ACCEPTED + `libLakeportFramework_android.a` for both ABIs |
| 60-em-cache | passed, 573 s | 13 non-LTO sysroot archives + `lakeport-em-cache.json`, no `sanity.txt` |
| 70-bundle | passed, 44 s | deterministic: byte-identical across two builds |
| 80-audit | passed, 3075 s | strace replay of 50/60/70: **0 forbidden opens in 2,598,531 open/exec calls**; `bundle.py --verify` and CLI smoke passed |

rc.1 artifacts:
- `lakeport-1.0.0-rc.1-linux-x64.tar.gz`: 187,593,444 B.
- `lakeport-runtime-1.0.0-rc.1-linux-x64.tar.gz`: 155,426,648 B, `lakeport.runtime-bundle/3`, 2,020 files, `hermetic: true`.

rc.2 (a589a1c4, which adds the Linux native closure objects and Node discovery):
- Stages 40–70 rebuilt, and 80-audit passed again: 0 forbidden opens in 2,608,963 calls.
- CLI archive 190,888,969 B; runtime bundle 158,754,061 B.

### darwin-x64 (macos-vm, x86_64, macOS 26.7.2, Xcode 26.6, `--jobs 6`)

Stages 00–70 all passed, including the darwin-only `35-apple-runtime`. That stage builds Lean runtime/Init/Std/libuv for
`macos-x86_64`, `macos-arm64`, `ios-sim-x86_64`, `ios-sim-arm64` and `ios-arm64` in 1055 s.

- 70-bundle is deterministic. CLI archive 242,740,207 B; runtime bundle 209,162,446 B (2,085 files).
- 80-audit is `unsupported`, because strace is not available on Darwin. `bundle.py --verify` and the CLI smoke test passed.
- Wasm outputs:
  - `libInit.a`, `libStd.a` and `libuv.a` are byte-identical to linux-x64.
  - `libleanrt.a` previously embedded absolute source paths in 9 objects. Stages 20/30/35 now pass `-ffile-prefix-map`, so it becomes host-independent. A Linux/Windows rebuild is still needed to confirm convergence.

### win32-x64 (windows-dev, 2 vCPU)

Stages 00–30 passed (fetch 26 s, toolchains 275 s, webrt 70 min, android-runtime 64 min). Lock entries are measured.
Wasm outputs `libInit.a`, `libStd.a` and `libuv.a` are byte-identical to linux-x64. Stages 40–80 and the consumer
canary are **in progress**; until they land, Windows cells are `blocked`.

## Consumer lifecycle canaries (deliverables 3–5)

`scripts/release/consumer-canary.sh` runs as a fresh consumer under `env -i HOME=<new> PATH=<installed>:/usr/bin:/bin`,
with no `LAKEPORT_*` or `XDG_*` variables. The Android SDK is found as an existing `~/Android/Sdk` install.
The test IDs asserted are `mobile-home-title`, `mobile-tab-bar` and `mobile-capability-1`.

### linux-x64, rc.2

| Target | check | build | probe |
|---|---|---|---|
| install / init / doctor | — | passed 7.2 s / 141 s / 2.1 s | — |
| web | passed 21.3 s | passed, `--release` **45.8 s total, LTO link 27.2 s** (benchmark: 1631 s total / 1245 s link) | passed: Wasm booted in headless Chromium, 3/3 test IDs |
| android | passed 6.3 s | passed, `--release` 76.9 s: 13.0 MB APK, release-signed (canary keystore), native `liblakeport_lp2.so` for `arm64-v8a` and `x86_64` | passed: installed and launched on the `agent-api35` emulator via T3 device tools; accessibility tree has all test IDs |
| linux | passed 5.4 s | passed 37.5 s | failed: the AT-SPI probe found `mobile-home-title` and `mobile-tab-bar` but not `mobile-capability-1`. GTK 4.14 drops names on generic containers; fixed in #29 `fe76b270`, which the probe verified 5/5 on that branch |
| ios, macos, windows | unsupported (host) | unsupported | unsupported |

### darwin-x64

| Target | check | build | probe |
|---|---|---|---|
| install / init / doctor | — | passed 18.6 s / 219 s (installs Lean, emsdk, Tailwind, the v3 runtime and a managed JDK 17) / 16 s, all targets ready | — |
| web | passed 78.6 s | passed, `--release` 132 s | blocked: no headless Chromium on macos-vm |
| android | passed 9.2 s | passed, `--release` 174 s, signed APK 13.0 MB | blocked: no Android emulator on macos-vm |
| ios (simulator) | passed 9.8 s | passed 185 s, universal `x86_64+arm64` `.app` | failed: renders correctly on the iOS 26.5 simulator (T3 device tools), but only `mobile-home-title` is exposed, and as a label (see below) |
| macos | passed 19.8 s | passed 102 s, `.app` 39.7 MB | blocked: `codesign --verify --deep --strict` passed; UI accessibility probe not run |

### Test IDs: known defect and owner

The canary template puts test IDs in `aria-label`. That overwrites the spoken name (VoiceOver reads
"mobile-home-title"), and only hosts that export labels show them. The agent-DX thread (WS3/WS4) is mapping
`data-testid` to each platform's identifier on `t3/testid-platform-identifiers`. Once that lands, the template uses
`data-testid` only and every probe asserts identifiers:

| Platform | Identifier |
|---|---|
| iOS | `accessibilityIdentifier` |
| macOS | `NSAccessibilityIdentifier` |
| Android | `resource-id` |
| Windows | UIA `AutomationId` |
| Linux | AT-SPI `AccessibleId`, or an explicit unsupported cell |
| web | `data-testid` |

## L1 diagnosis (with WS2)

The 1245 s release "link" was Emscripten rebuilding sysroot libraries inside the link:

- The v2 bundle shipped the `-noexcept` libc++/libc++abi/compiler_rt archives, but real `-fwasm-exceptions` builds link
  the `-except` / `-wasm-sjlj` set.
- It also shipped a machine-path `sanity.txt`, which made Emscripten clear the cache.

v3 ships exactly what stage-60 reference builds produce, plus a provenance record, and the contract now requires the
per-schema set (`v2_/v3_required_em_cache_files`). A consumer release link takes 27.2 s.

## Not done / open

- **GitHub Actions.** `consumer-canary.yml` and `release-cli.yml` are written, but no GitHub Actions job has started on
  this repository since 2026-11-25 (billing or spending limit). All results above are local runs.
- **darwin-arm64.** Blocked: no arm64 Mac was reachable. The lock entries for it are partly `unmeasured`.
- **linux-arm64.** Unsupported: upstream publishes no emsdk/NDK host binaries for it.
- **Android ABIs.** `armeabi-v7a` and `x86` are unsupported; the packager targets `arm64-v8a` and `x86_64`.
- **Signing.** iOS/macOS distribution signing with a real Apple identity is unverified, since no Developer identity is
  installed. Windows `--cert` signing is pending Windows phase 2.
- **Compile-lock fairness.** The proposal (#27 `compile-lock-fairness-proposal.md`) is agreed by WS1 and WS2–4, and is
  awaiting the edit-loop thread and Russell.
