# WS1: hermetic release pipeline and consumer lifecycle (design and interfaces)

Date: 2026-11-29. Status: design, implementation in progress. Parent plan:
[agent-lifecycle-parity-plan.md](agent-lifecycle-parity-plan.md) (WS1, learnings L5, L6 and L7).
Branch: `t3/release-lifecycle-parity`.

This document fixes the interfaces that parallel workers build against. Change it before changing an interface.

## Failures being fixed

| Id | Observed (2026-11-29 canary and benchmark) | Root cause |
|---|---|---|
| L5a | `APK packager failed: Configure sha256 manifest entry for …/ndk/28.2…/clang in LAKEPORT_TOOLCHAIN_CONFIG` | `Toolchain.validateResource` requires a `sha256` pin for every NDK tool. Only the developer `.lakeport/toolchain.json` has those pins, and `lakeport setup` never writes them. `ApkPackager` also hard-codes `prebuilt/linux-x86_64`. |
| L5b | `no Java sources found in …/toolchains/repo/packages/lakeport-android/java` | The runtime bundle's `sdk/` snapshot (`sdk_tracked_dirs`) leaves out `packages/lakeport-android`, `packages/lakeport-ios` and `packages/lakeport-desktop/{macos,windows}`. |
| L5c | (latent) Android runtime, Android `libStd`, and Android framework closure | `androidRuntimeDir` and `androidClosureDir` exist only in developer task caches (`shared/lakeport-android-runtime`, `tasks/cross-hmr/android-std`). Their receipts bind absolute developer paths. |
| L6a | Setup needs `LAKEPORT_RUNTIME_TARBALL` | Setup resolves the runtime bundle only from GitHub `latest` (a private repo with no releases) or the environment variable. It never looks next to the installed CLI. |
| L6b | `elan: no default toolchain configured` | Setup runs the unpinned `elan-init.sh` from elan `master`, and generated projects have no `lean-toolchain`. Any `lean`/`lake` call through the elan proxy then fails. |
| L6c | Isolation needed `XDG_CACHE_HOME`; LLVM tools on `PATH` | Developer state in `~/.cache/lakeport` leaked into the consumer run. Some step resolved `llvm-*` from `PATH` instead of the pinned emsdk/NDK. |
| L6d | `'Std.o': Invalid/Unsupported object file format` | A host-format/Wasm-format archive mix-up, seen once. Reproduce it in the canary; don't guess. |
| L7 | `package-cli.sh --with-runtime-tarball` reads `.lakeport/toolchain.json` → developer task caches, some archived | There is no producer for the inputs. Their build scripts were deleted in 0838d138 (`experiments/web-runtime/scripts/*`, `experiments/android-runtime/*`), so only their hashes survived in receipts. |
| L1 (shared with WS2) | 1245 s "link" | The bundled `em-cache/sanity.txt` names the build machine's emsdk path. Emscripten clears the cache and rebuilds the sysroot during the link. WS2 owns the CLI reader. WS1 ships the em-cache record (below). |

## Principles

- **Pinned, hashed inputs only.** Every downloaded input is listed in one lock file with a URL and SHA-256. The pipeline never reads `.lakeport/toolchain.json`, `~/.cache/lakeport/tasks/**` (except its own `--work` dir), `~/.cache/lakeport/shared/**`, `~/Android/Sdk`, or any developer emsdk.
- **Host tools are inventoried, not pinned.** cc, cmake, make, python3, git, curl, tar, zstd, unzip, node and a JDK ≥ 17 are recorded with version strings in each stage receipt as trusted host tools.
- **One lock, two readers.** The release pipeline and consumer `lakeport setup` read the same lock, so consumers download exactly the toolchains the bundle was built with. Emscripten clang must hash-match the em-cache record.
- **Explicit gates.** Every stage writes a receipt. A stage that cannot run on a host writes `status: "blocked"` or `"unsupported"` with a reason. It never silently skips.
- **Disk-backed paths.** Work dirs live under `~/.cache/lakeport/tasks/<task>` with `TMPDIR` inside. Never `/dev/shm`. Compiles flock the existing zero-byte locks in `~/.cache/lakeport/locks/` (`pure-compile.lock` → `lean-build.lock`). Lock identity is unchanged.

## Interface 1: input lock `packages/lakeport-cli/release-inputs.lock.json`

The lock is shipped inside the CLI archive as `share/lakeport/release-inputs.lock.json`.

```jsonc
{
  "schema": "lakeport.release-inputs/1",
  "inputs": {
    "lean-toolchain": { "version": "4.35.0", "commit": "eb6cafb7290e8bd5f2937522d8d804f58f02bafc",
      "hosts": { "linux-x64": { "url": "https://github.com/leanprover/lean4/releases/download/v4.35.0/lean-4.35.0-linux.tar.zst", "sha256": "…", "bytes": 0, "strip": 1 },
                 "linux-arm64": {…}, "darwin-arm64": {…}, "darwin-x64": {…}, "win32-x64": {…} } },
    "lean4-src":   { "commit": "eb6cafb7…", "url": "https://github.com/leanprover/lean4/archive/eb6cafb7….tar.gz", "sha256": "…" },
    "libuv-src":   { "tag": "v1.48.0", "commit": "e9f29cb984231524e3931aa0ae2c5dae1a32884e", "url": "…/archive/<commit>.tar.gz", "sha256": "…" },
    "emsdk":       { "version": "3.1.44", "releases_hash": "b90507fcf011da61bacfca613569d882f7749552",
      "hosts": { "linux-x64": { "url": "https://storage.googleapis.com/webassembly/emscripten-releases-builds/linux/b90507…/wasm-binaries.tbz2",
                                "sha256": "5ffa2bab560a9cda6db6ee041a635d10e1ef26c8fc63675d682917b8d3d53263", "clang_sha256": "…" }, … } },
    "android-ndk": { "version": "28.2.13676358", "release": "r28c",
      "source_properties_sha256": "c00aa236fdb205e9be9edd9e2169763e48aca52735efff4e16f34205d49783b5",
      "hosts": { "linux-x64": { "url": "https://dl.google.com/android/repository/android-ndk-r28c-linux.zip", "sha256": "…",
                                "prebuilt": "linux-x86_64",
                                "tools": { "clang": "…", "ld.lld": "…", "llvm-strip": "…", "llvm-readelf": "…", "llvm-nm": "…",
                                           "aarch64-linux-android24-clang": "…", "aarch64-linux-android24-clang++": "…",
                                           "x86_64-linux-android24-clang": "…", "x86_64-linux-android24-clang++": "…" } }, … } },
    "android-sdk-packages": { "build-tools": "35.0.0", "platform": "android-35", "platform-tools": "any",
                              "cmdline-tools": { "hosts": { "linux-x64": { "url": "…", "sha256": "…" }, … } } },
    "tailwind": { "version": "4.3.5", "hosts": { "linux-x64": { "url": "…/tailwindcss-linux-x64", "sha256": "e47695ce…" }, … } }
  },
  "patches": {
    "lean4-v4.35.0-emscripten-get-group-stub.patch": "5657371201aaa112ac2212e8526c466638c5df01e35420058902592c851e363d",
    "libuv-v1.48.0-emscripten.patch": "3593f52a4af559aef7334b3690517d1382c7b5ff94e7189299d7f2cb6d131c05"
  }
}
```

Every `sha256` is measured from the real download. If an entry is not measured yet, its value is `"unmeasured"`, and both readers refuse it. They never accept it as a wildcard. NDK tool hashes are per host because the prebuilt directory differs (`linux-x86_64`, `darwin-x86_64`, `windows-x86_64`). Patches live in `scripts/release/hermetic/patches/`.

The content-addressed input cache is `--inputs <dir>/sha256/<hex>`. The default is `${XDG_CACHE_HOME:-~/.cache}/lakeport/release-inputs`. A file is admitted only when its hash matches. `--offline` fails rather than fetches.

## Interface 2: pipeline `scripts/release/hermetic/build-release.sh`

```
scripts/release/hermetic/build-release.sh --target linux-x64 --version <ver> --work <dir> --out <dir>
    [--inputs <dir>] [--offline] [--stages 00-fetch,…] [--jobs N]
```

Each stage is `scripts/release/hermetic/stages/NN-name.sh`. It writes `<work>/stages/NN-name/receipt.json`
(`schema: "lakeport.release-stage/1"`). The receipt holds `status`, `inputs {rel: sha256}`, `outputs {rel: sha256}`, `host_tools {name: version}`, `commands[]`, `started`, `duration_s` and `reason`.
Outputs are stage-relative so receipts relocate. A rerun skips a stage whose receipt input set is unchanged.
The environment is `env -i` with `HOME=<work>/home`, `XDG_CACHE_HOME=<work>/home/.cache`, `TMPDIR=<work>/tmp`, `PATH` = pinned tool dirs + `/usr/bin:/bin`, `LANG=C LC_ALL=C`, `SOURCE_DATE_EPOCH=1767225600`.

| Stage | Produces (under `<work>/stages/<stage>/out/`) | Owner |
|---|---|---|
| 00-fetch | verified inputs in the input cache | worker A |
| 10-toolchains | `lean/`, `emsdk/` (wasm-binaries + `.emscripten`), `ndk/`, `android-sdk/` (build-tools 35, platform 35) | worker A |
| 20-webrt | `webrt/build/{include,init/libInit.a,init/cflags.txt,leanrt/libleanrt.a,leanrt/cxxflags.txt,libuv/libuv.a}` (incl. the `List.nil` `lean_box(0)` correction from `tools/rebuild-web-runtime.py`), `webrt/std/libStd.a` (Wasm Std from `lean -c` on toolchain `src/lean/Std`) | worker A |
| 30-android-runtime | `android/<abi>/{libInit_android.a,libleanrt_android.a,libuv.a,libStd_android.a,include/lean/*.h,include/githash.h}` + `android/<abi>/receipt.json` (schema `lakeport.android-runtime/2`, relative paths) for `arm64-v8a`, `x86_64` | worker A |
| 40-cli | `bin/lakeport`, `bin/lakeport-init` built with the pinned Lean, module compiles parallelised by import DAG | worker B |
| 50-closure | `closure/{archives/libComponentEntry2Closure.a,lib/**.olean,c/*.c,receipt.json}` via `tools/build-runtime-closure.py` with a generated config; `android/<abi>/libLakeportFramework_android.a` via `lakeport internal android-framework` (interface 4) | worker B |
| 60-em-cache | `em-cache/` populated by reference `lakeport build web` (dev and `--release`) of the `mobile` template against an empty `EM_CACHE`, plus `em-cache/lakeport-em-cache.json` (interface 5); no `sanity.txt` | worker B |
| 65-sdk-cache | `sdk-cache/olean-c-cache-v1/` (schema `lakeport-lean-cache/6` entries for the shipped SDK modules only, produced by `lakeport check --emit-c` of a probe that imports every SDK entrypoint, with a clean `XDG_CACHE_HOME`) + `manifest.json` (`lakeport.sdk-cache-manifest/1`). Contract: WS2 `docs/implementation/check-speed-profile.md` §3 (PR #27). Wired after #27 is merged into the WS1 base. | orchestrator |
| 70-bundle | `lakeport-runtime-<ver>-<target>.tar.gz` (schema `lakeport.runtime-bundle/3`), `lakeport-<ver>-<target>.tar.gz` (CLI + `share/lakeport/runtime/<runtime tarball>` + `SHA256SUMS.txt` + `release-inputs.lock.json`), `SHA256SUMS.txt`, `release-manifest.json` | worker B |
| 80-audit | `strace -f -e trace=%file` replay of 50/60/70 (Linux) proving no open under forbidden prefixes, plus `verify-bundle` on the outputs | worker B |

Shared helper API `scripts/release/hermetic/lib.sh`. Worker A writes it. Stage scripts `source` it and call only these functions:

| Function | Contract |
|---|---|
| `hermetic_init <work> <target>` | Exports `WORK`, `TARGET`, `HERMETIC_ROOT` (repo root), `INPUTS`, and the hermetic env (`HOME`, `XDG_CACHE_HOME`, `TMPDIR`, `LANG`, `SOURCE_DATE_EPOCH`); creates dirs; refuses `/dev/shm`. |
| `lock_get <dotted.path>` | Prints one lock value (e.g. `inputs.emsdk.hosts.linux-x64.url`). Fails on a missing value or `unmeasured`. |
| `fetch_input <input-id> [host]` | Prints the verified content-addressed cache path. Honors `OFFLINE=1`. |
| `stage_begin <NN-name>` | Sets `STAGE_DIR` and `STAGE_OUT`. Returns 0 to run, or 10 when an existing passed receipt has an identical input set. |
| `stage_input <path>…` | Registers input files/dirs (sha256 recorded, relative to `WORK` or `HERMETIC_ROOT`). |
| `stage_out_of <NN-name>` | Prints another stage's `out/` dir; fails unless that stage's receipt is `passed`. |
| `run_clean <cmd>…` | Runs under `env -i` with the hermetic env and the pinned `PATH` and appends the command to the receipt. |
| `with_compile_locks <cmd>…` | Runs while holding `~/.cache/lakeport/locks/pure-compile.lock` then `lean-build.lock` (bounded `flock -w`; on macOS/Windows a mkdir lockdir with the canonical #32 owner file `pid`/`start_time`/`token`/`cmd`/`pgids`, start-time kinds `digits`/`sec_usec`/`lstart`, Windows PID and native liveness under Git Bash). |
| `stage_end <passed\|failed\|blocked\|unsupported> [reason]` | Hashes everything under `STAGE_OUT` into `receipt.json`. |

`scripts/release/package-cli.sh --with-runtime-tarball` becomes a thin wrapper over stages 40–70. It refuses a `.lakeport/toolchain.json` input unless `--developer-config` is given. Output made that way is labelled `non-hermetic`.

## Interface 3: runtime bundle v3

v3 = v2 plus the following. The CLI accepts v2 and v3. Only v3 enables Android/iOS/desktop from a consumer install. A v2 bundle gives an explicit `unsupported: runtime bundle v2 lacks android/` error.

- `sdk/` tracks more dirs: `packages/lakeport-android/{java,c}`, `packages/lakeport-ios/{Sources,AppShell,Package.swift}`, `packages/lakeport-desktop/{linux,macos,windows}` (no `tests/`), and `packages/lakeport-host/native` (already). `repoDir` (`toolchains/repo` → `runtime/sdk`) then resolves for every packager without code changes.
- `android/<abi>/…` as produced by stages 30 and 50, for `abi ∈ {arm64-v8a, x86_64}`. `armeabi-v7a` and `x86` are explicit `unsupported` cells in this release. `ApkPackager.abiTriple` supports only these two.
- `em-cache/lakeport-em-cache.json` (interface 5).
- `sdk-cache/olean-c-cache-v1/` (stage 65, additive; requested by WS2 on 2026-11-29). The CLI looks it up read-only and validates it by artifact sha256 and admission receipt. If it is absent, the CLI compiles the SDK. `allowed_top_level_dirs += "sdk-cache"`.
  - Stage 65 keeps an entry only when its `<cacheKey>.admission.json` `module` maps to a `.lean` file under a shipped `sdk/packages/<pkg>/` (`A.B.C` → `<pkgRoot>/A/B/C.lean`), and that bundled file's sha256 equals the entry's `source_sha256`. The probe imports LakeportStyle, LakeportRouter, LakeportEffects, LakeportJson and LakeportXml. A cache hit on darwin and win32 is a canary gate: pins use host-native file names, and this is unverified off Linux.
- Docs for `lakeport docs` ship through the contract field `sdk_optional_tracked_dirs` (git-tracked; it may be empty on a given base): `docs/api`, `docs/cookbook` (excluding `docs/cookbook/fixtures/`) and `site/content/docs`, at repo-relative paths under `sdk/`.
- `manifest.json` adds `capabilities += ["android-runtime-v2", "host-sources-v1", "em-cache-record-v1"]` and `android_abis`.
- Desktop/Apple native closure archives are per host. A darwin bundle adds `apple/<platform-arch>/…` (worker D designs this within the same pattern).

## Interface 4: CLI managed mode (worker C)

- **Bundle discovery.** `lakeport setup` with no env vars looks for `<dirname(appPath)>/../share/lakeport/runtime/lakeport-runtime-*-<target>.tar.gz` with a sibling `SHA256SUMS.txt`. Only then does it try the network. `LAKEPORT_RUNTIME_TARBALL` stays as an override.
- **Toolchain downloads come from the lock.** Lean comes from the lock tarball into `toolchains/lean-4.35.0` (no elan bootstrap). emsdk comes from the lock wasm-binaries into `toolchains/emsdk-3.1.44`, with a generated `.emscripten`. Tailwind comes from the lock. elan is optional. `lakeport init` writes `lean-toolchain` = `leanprover/lean4:v4.35.0`.
- **Android.** Setup locates the SDK: `ANDROID_HOME`, `ANDROID_SDK_ROOT`, then `~/Android/Sdk`, `~/Library/Android/sdk`, `%LOCALAPPDATA%\Android\Sdk`. It verifies NDK `source.properties` and each NDK tool against the lock's per-host hashes. On a match it writes `sha256` pins plus `androidNdkDir`, `androidRuntimeDir=<runtime>/android`, `androidClosureDir=<runtime>/android` into `toolchains/toolchain.json`. On a mismatch it fails and names the file. There is no trust-on-first-use. If NDK 28.2 is missing and `sdkmanager` exists, `setup --android` runs `sdkmanager "ndk;28.2.13676358" "build-tools;35.0.0" "platforms;android-35"` after printing the plan.
- **Host-aware NDK.** `ApkPackager` takes `prebuilt/<host>` from the lock. It reads the relocatable `lakeport.android-runtime/2` receipts and links `libLakeportFramework_android.a` when present. It compiles framework C only in developer mode.
- **`lakeport internal android-framework --abi <abi> --closure <dir> --out <a>`** compiles framework closure C with the exact flags `ApkPackager` uses today and writes a receipt.
- **`lakeport init`** runs `setup` for the selected targets when doctor would report them missing, unless `--no-setup` is given. It prints each step. The aim is install → `lakeport init app` → `lakeport doctor` green.
- **No PATH-resolved LLVM.** Every `llvm-*`, `wasm-ld` and `clang` invocation uses the pinned emsdk or NDK path.
- **Signing parity.** Android: `--keystore`, `--key-alias`, `--keystore-password-env`, `--key-password-env`. A release requires a keystore. Dev builds use a per-project generated debug keystore under `.lakeport/`. iOS/macOS: `--signing-identity`, `--provisioning-profile`, `--team-id`. Windows: `--cert`, `--cert-password-env`. Flag names follow `nsh package` and Expo/EAS (see `docs/lifecycle.md`).

## Interface 5: em-cache record (agreed with the WS2 thread, 2026-11-29)

`runtime/em-cache/lakeport-em-cache.json`:
`{schema:"lakeport.em-cache/1", emscripten_version, emsdk_releases_hash, clang_sha256, llvm_major_minor, variants:[…], archives:{"sysroot/lib/wasm32-emscripten/libc.a": sha256, …}}`.
`symbol_lists/` ships. `sanity.txt` does not ship, and the WS2 CLI reader writes the local value after verifying the record. The archive set is exactly what the stage-60 reference builds produced, for the link configurations WS2 makes default.

## Interface 6: consumer canary `scripts/release/consumer-canary.sh` (worker E)

```
scripts/release/consumer-canary.sh --cli-archive <lakeport-<ver>-<target>.tar.gz> --evidence <dir>
    [--targets web,android,ios,macos,linux,windows] [--android-sdk <dir>] [--device-cmd '<agent-device …>'] [--ci]
```

The canary runs as a fresh consumer: `env -i HOME=<evidence>/home PATH=/usr/bin:/bin TMPDIR=<evidence>/tmp`. It sets no `LAKEPORT_*` or `XDG_*` variables. Android SDK discovery uses a `$HOME/Android/Sdk` symlink to `--android-sdk`, matching an existing Android Studio install.

Steps: install (`scripts/install.sh --archive <file>`) → `lakeport init probe --template mobile --yes` → `lakeport doctor` → `lakeport check` → `lakeport build <t> --release` per target → launch a probe and assert the template's test IDs. Web uses headless Chromium. Android uses `--device-cmd` (the agent-device command from T3 `device_open`). Under `--ci` only, adb/uiautomator is used.

Output: `results.json` (`schema: "lakeport.consumer-canary/1"`) with one cell per (host, target, step): `status ∈ {passed, failed, blocked, unsupported}`, `duration_s`, `artifact`, `bytes`, `sha256`, `log`, `reason`.

## Host matrix and current state

| Host | Bundle | Web | Android | iOS | macOS | Linux | Windows |
|---|---|---|---|---|---|---|---|
| linux-x64 (t3-dev) | rc.5 | passed (check + `--release` + headless Chromium 3/3 test IDs) | passed (check + `--release` signed APK + sha-verified emulator probe; test IDs verified by uiautomator dump) | unsupported (needs macOS) | unsupported | passed (check + build + AT-SPI visible names; test IDs unsupported on GTK 4.14) | unsupported (needs Windows) |
| darwin-x64 (macos-vm, x86_64, macOS 26.7.2, Xcode 26.6) | rc.3 | passed (check + `--release`; probe blocked: no headless Chromium) | passed (check + `--release`; probe blocked: no emulator) | passed (simulator `.app`; identifiers verified on iPhone 17 / iOS 26.5) | passed (`.app`, `codesign --verify`; UI probe not run) | unsupported | unsupported |
| darwin-arm64 | worker D | blocked: both linked MacBooks unreachable on 2026-11-29 | | | | | |
| win32-x64 (windows-dev, 2 CPUs) | worker D (`251b85d5`, v3 deterministic) | passed (check + `--release` + headless Edge probe 3/3 test IDs) | passed (check + `--release` signed APK; emulator probe blocked) | unsupported | unsupported | unsupported | passed (check + dev `probe.exe`; UIA probe blocked on headless SSH). Measured before the merge into WS1, where unsigned `--release` was refused; the merged branch applies the approved split (unsigned `--release` with a notice), which is not yet re-run on windows-dev |
| linux-arm64 | | blocked: no linux-arm64 host | | | | | |

GitHub Actions on `lakeport/lakeport` has not started a job since 2026-11-25 ("recent account payments have failed or your spending limit needs to be increased"). The CI workflow is written and the canaries are run locally on each host until billing is fixed.

## Addendum: darwin-x64 native bundle contents

Audit of `IosPackager.lean`, `DesktopPackager.lean`, `NativeOpt.lean`, `ApkPackager.lean`, `Toolchain.lean`, `packages/lakeport-ios`, and `packages/lakeport-desktop/macos` for a consumer install on a `darwin-x64` v3 bundle.

### Current state: exists vs. missing

| Target | Host C/Swift sources | Lean runtime (`libleanrt`, `libInit`, `libStd`, `libuv`) | Framework closure | Consumer gaps blocking v3 install |
|---|---|---|---|---|
| **iOS Simulator** (`x86_64`, `arm64`) | **Exists in v3**: `runtime-bundle-contract.json:141-149,156` tracks `packages/lakeport-ios/{Sources,AppShell,Package.swift}`, `lakeport-web/host`, `lakeport-host/native`, `lakeport-desktop/linux`. Staged by `IosPackager.lean:745-763`. | **Missing from v3**: `IosPackager.lean:414-438,480,538-547` hardcodes developer dirs `/Users/Shared/lakeport-ios-runtime/<arch>` and `$HOME/lakeport-ios-runtime/<arch>` (`lib{Init,Std,leanrt}_ios.a`, `libuv.a`, `include/`). Cannot reuse `leanTcDir/lib/lean` (macOS Mach-O `LC_BUILD_VERSION`, not `IOSSIMULATOR`). | **Compiled on demand from v3 `closure/c/*.c`**: `IosPackager.lean:811-816` calls `ApkPackager.frameworkSources` (`ApkPackager.lean:430-507`); `NativeOpt.appleFwCacheShellLines` (`NativeOpt.lean:531-563`, called at `IosPackager.lean:519`) compiles with `xcrun --sdk iphonesimulator clang` into `$HOME/.cache/lakeport/apple-fw-cache/`. | 1. No `apple/ios-sim-<arch>/` runtime in bundle. 2. `IosPackager.lean:896-913` unconditionally requires `LAKEPORT_APPLE_REMOTE` (`ssh` + `rsync`) even on local macOS. 3. `Toolchain.lean:662-663,707-708,765-780` hardcodes Linux `/usr/bin/flock` and `/usr/bin/timeout` (absent on stock macOS). |
| **iOS Device** (`arm64` / `iphoneos`) | **Exists in v3** (same Apple Swift 6 / `CLakeportLP2` sources). | **Missing from v3 & packager**: no `iphoneos` cross-compiled runtime exists; `IosPackager.lean:391-397,472` hardcodes `--sdk iphonesimulator` and `${ARCH}-apple-ios${MIN_IOS}-simulator`. | Same as Simulator (no `iphoneos` prebuilt archive or SDK flag). | 1. Needs `apple/ios-arm64/` built against `xcrun --sdk iphoneos` (`arm64-apple-ios17.0`). 2. `IosPackager.lean:391-472` needs `--sdk iphoneos` target selection. 3. `IosPackager.lean:683-708` explicitly refuses `--package ipa` (`xcodebuild -exportArchive` not yet implemented). |
| **macOS Desktop** (`x86_64`, `arm64`) | **Exists in v3**: `runtime-bundle-contract.json:147,150` tracks `packages/lakeport-ios/Sources` and `packages/lakeport-desktop/macos` (excluding `tests/`). Staged by `DesktopPackager.lean:769-789`. | **Missing from v3**: `DesktopPackager.lean:453-483,594-605` hardcodes `/Users/Shared/lakeport-macos-runtime/<arch>` and `$HOME/lakeport-macos-runtime/<arch>` (`lib{Init,Std,leanrt}_macos.a`, `libuv.a`). (Standalone `packages/lakeport-desktop/macos/build_macos_app.sh:352-367,480-497` can link a Lean Darwin toolchain's `lib/lean` + `libgmp.a`, whereas `DesktopPackager.lean` expects GMP-free static `macos14.0` archives.) | **Compiled on demand from v3 `closure/c/*.c`**: `DesktopPackager.lean:830-834,547` uses `ApkPackager.frameworkSources` + `NativeOpt.appleFwCacheShellLines` (`NativeOpt.lean:531-563`). | 1. No `apple/macos-<arch>/` runtime in bundle. 2. `DesktopPackager.lean:900-912` unconditionally requires `LAKEPORT_APPLE_REMOTE` (`ssh` + `rsync`) even on local macOS. 3. `DesktopPackager.lean:703-731` refuses `--package dmg`. 4. Same `Toolchain.lean` `flock`/`timeout` blocker. |
| **Android from `darwin-x64`** (`arm64-v8a`, `x86_64`) | **Exists in v3**: `runtime-bundle-contract.json:145-146` tracks `packages/lakeport-android/{java,c}`. | **Exists in v3**: stage `30-android-runtime` produces `android/<abi>/{libInit_android.a,libleanrt_android.a,libuv.a,libStd_android.a,include/,receipt.json}` (`lakeport.android-runtime/2`), consumed by `ApkPackager.lean:217-365`. `ApkPackager.lean:178-206` resolves `prebuilt/darwin-x86_64` from the lock; `Toolchain.lean:74-85` discovers `~/Library/Android/sdk`. | **Exists in v3** via stage `50-closure` (`android/<abi>/libLakeportFramework_android.a`, verified by `ApkPackager.lean:269-316`). | 1. `Toolchain.lean:662-663,707-708,765-780` `flock`/`timeout` blocker on macOS. 2. `ApkPackager` / `Setup` need `JAVA_HOME` or user-local JDK discovery when macOS has no system JDK. |

Note on framework closure verification: `ApkPackager.frameworkSourcesFrom` (`ApkPackager.lean:450-486`) validates every closure module's `.lean` source hash against `Toolchain.repoDir`. On a consumer install, either `sdk/` must include every `.lean` file in the closure receipt or Apple packagers should consume prebuilt, receipt-bound `libLakeportFramework_<platform>.a` archives (matching `ApkPackager.lean:269-316`). Also note `NativeOpt.appleInitTreeshakeShellLines` (`NativeOpt.lean:568-585`) intentionally retains the full compiled reference (no Mach-O VD-NFIE bridge yet).

### Proposed darwin bundle layout and producing stages

Mirror `android/<abi>/` under a new top-level `apple/` directory (`allowed_top_level_dirs += "apple"`, `manifest.json` capability `"apple-runtime-v1"`, `apple_targets`):

```
apple/
  macos-x86_64/       # target x86_64-apple-macos14.0, SDK macosx
  macos-arm64/        # target arm64-apple-macos14.0, SDK macosx (cross-compilable on darwin-x64 Xcode)
  ios-sim-x86_64/     # target x86_64-apple-ios17.0-simulator, SDK iphonesimulator
  ios-sim-arm64/      # target arm64-apple-ios17.0-simulator, SDK iphonesimulator
  ios-arm64/          # target arm64-apple-ios17.0, SDK iphoneos (device)
    libInit_<ios|macos>.a
    libleanrt_<ios|macos>.a
    libuv.a
    libStd_<ios|macos>.a
    libLakeportFramework_<ios|macos>.a   # optional prebuilt from stage 50
    include/lean/{lean.h,lean_gmp.h,lean_libuv.h,config.h,version.h}
    include/githash.h
    receipt.json      # schema "lakeport.apple-runtime/1" (relative paths, target triple, sdk, min_os, sha256 map)
```

- **Producing stage `35-apple-runtime`** (implemented in phase 2; `darwin-*` hosts only, writes `status: "unsupported"` on Linux/Windows): mirrors `30-android-runtime.sh`. Emits Init (653) and Std (494) C once from `10-toolchains/out/lean`, then compiles pristine `lean4-src` (`runtime/`, omitting `openssl.cpp`, GMP-free, mimalloc-free) and `libuv-src` via `xcrun --sdk <sdk> clang/clang++` with `-ffile-prefix-map` / `-fmacro-prefix-map` and `libtool -static -D` (deterministic Mach-O archives) for all 5 slices (`macos-x86_64`, `macos-arm64`, `ios-sim-x86_64`, `ios-sim-arm64`, `ios-arm64`), validating `LC_BUILD_VERSION` platform/arch via `vtool`/`lipo` and writing `lakeport.apple-runtime/1`.
- **Producing stage `50-closure`** (on `darwin-*`): compiles the verified closure C (`closure/c/*.c`) for each `apple/<slice>/` into `libLakeportFramework_<ios|macos>.a` + `lakeport.apple-framework/1` receipt.
- **Phase-2 packager & runtime implementations**: (a) local `Darwin` execution path in `IosPackager.lean` and `DesktopPackager.lean` without `LAKEPORT_APPLE_REMOTE`; (b) runtime lookup in `Toolchain.toolchainsDir / "runtime/apple/<slice>"` with `lakeport.apple-runtime/1` + `lakeport.apple-framework/1` SHA-256 verification; (c) `iphoneos` vs `iphonesimulator` SDK selection in `IosPackager.lean`; (d) portable mkdir-based lockdirs (`pure-compile.lockdir` -> `lean-build.lockdir`, stale dead-PID recovery, never removing live-PID locks) and portable timeout (`/usr/bin/perl` `setsid`+`alarm` returning `124` on timeout) in `Toolchain.lean`, `WasmCache.lean`, `Setup.lean`, and `tools/build-runtime-closure.py`; (e) JDK 17+ discovery (`JAVA_HOME` → `/usr/libexec/java_home -v 17+` → Android Studio JBR → managed `toolchains/jdk-17`), `doctor` `android.jdk` check, and pinned Temurin 17 archives for all 5 hosts under `host-prereqs.jdk` in `release-inputs.lock.json`; (f) iOS/macOS signing CLI flags (`--signing-identity`, `--provisioning-profile`, `--team-id`) and `[ios.signing]` / `[macos.signing]` TOML config, enforcing non-ad-hoc signing under `--release` and `--distribute` while allowing ad-hoc signing for dev/simulator builds; (g) bundled standalone `bin/zstd` in `darwin-*` CLI archives (`40-cli.sh` / `bundle.py` / `scripts/install.sh`) so zero-env macOS consumers can extract `.tar.zst` toolchains without Homebrew.

## Addendum: win32-x64 native bundle contents

This addendum documents how Windows desktop (`x86_64`) and Android-from-Windows builds obtain their Lean runtime, `Init`/`Std`, and framework closure today, what already exists in a v3 bundle, and what is missing for a zero-developer-state consumer install on `win32-x64`.

### 1. Windows desktop (`x86_64`) — current state vs. consumer v3 gaps

**How native Lean libraries are obtained today:**
- **Lean runtime, `Init`, `Std`, and support libs — from the pinned Lean 4.35.0 Windows toolchain (`lib/lean/` and `lib/`), NOT rebuilt from source:** `packages/lakeport-desktop/windows/build_windows_app.sh:406-411` links `<tc>/lib/lean/libInit.a`, `<tc>/lib/lean/libleanrt.a`, `<tc>/lib/lean/libleanmanifest.a` (`-lleanmanifest`), and `<tc>/lib/{libc++.a,libc++abi.a,libunwind.a,libuv.a,libgmp.a,libmsvcrt.a,libucrtbase.a,libmingwex.a}` directly from the official `lean-4.35.0-windows.zip`. `libStd.a` is likewise copied byte-for-byte from `<tc>/lib/lean/libStd.a` (`packages/lakeport-desktop/windows/build_windows_runtime.sh:12,327-328`). For `--dev-module`, `build_windows_app.sh:379,430` links `<tc>/lib/lean/libInit_shared.dll.a` and stages `<tc>/bin/libInit_shared.dll`.
- **Framework closure (`libComponentEntry2Closure.a`) — compiled from closure C on Windows:** `packages/lakeport-desktop/windows/build_windows_runtime.sh:304-325` compiles the emitted closure C sources (excluding `ComponentEntry2Root.c`) using `<tc>/bin/clang.exe --target=x86_64-w64-windows-gnu -O3 -DNDEBUG -w -nostdinc --sysroot=<tc> -isystem <tc>/include/clang -I <tc>/include -pthread -fstack-clash-protection -ffp-contract=off -mno-incremental-linker-compatible -fdata-sections -ffunction-sections` and archives them with `<tc>/bin/llvm-ar.exe --format=gnu rcsD`.
- **Win32/Direct2D/DirectWrite host sources — compiled at app build time against host Visual Studio BuildTools + Windows SDK:** `build_windows_app.sh:307-348` compiles C/C++ host TUs (`lakeport_windows_host.cpp`, `render_d2d.cpp`, `svg_d2d.cpp`, `effects_win.c`, `lp2_win_msvc_compat.c`, shared `lakeport-host/native` and `lakeport-desktop/linux` pure C files) with `<tc>/bin/clang.exe --target=x86_64-pc-windows-msvc -fms-runtime-lib=dll`, compiles `text_dwrite.cpp` with MSVC `cl.exe -std:c++17 -EHsc -MD -O2` (`build_windows_app.sh:341-344`), links against Windows SDK import libs (`d2d1.lib`, `dwrite.lib`, `windowscodecs.lib`, `dwmapi.lib`, `winhttp.lib`, `vcruntime.lib`, `build_windows_app.sh:410-412`), and audits/stages app-local VC runtime DLLs via `packages/lakeport-desktop/windows/runtime/stage_msvc_runtime.sh:20-30`.

**What exists for a v3 bundle:**
- `sdk_tracked_dirs` in `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json:135-152` already ships `packages/lakeport-desktop/windows`, `packages/lakeport-desktop/linux`, `packages/lakeport-host/native`, `packages/lakeport-web/host`, and `packages/lakeport-style` (fonts + styles).
- The pinned Lean 4.35.0 Windows toolchain (`lean-4.35.0-windows.zip`) is already in `release-inputs.lock.json` and contains `clang.exe`, `lld.exe`/`ld.lld.exe`, `llvm-ar.exe`, `lib/lean/{libInit.a,libleanrt.a,libStd.a,libleanmanifest.a,libInit_shared.dll.a}`, `bin/libInit_shared.dll`, and `lib/lib{uv,gmp,c++,c++abi,unwind,msvcrt,ucrtbase,mingwex}.a`.

**What is missing for a consumer `win32-x64` install on a v3 bundle:**
1. **Prebuilt Windows framework closure in the runtime bundle:** `runtime-bundle-contract.json:48-56` (`allowed_top_level_dirs`) does not yet permit `windows/`, and no stage currently produces a Windows COFF `libComponentEntry2Closure.a` + relocatable receipt for the bundle.
2. **Local-Windows execution in `DesktopPackager.packageWindows`:** `packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean:2316-2333` delegates to `bash packages/lakeport-desktop/windows/build_windows_app.sh`, which is a Linux-to-Windows SSH remote driver requiring `LAKEPORT_WIN_HOST`, `LAKEPORT_WIN_REMOTE_BASE`, `LAKEPORT_WIN_LEAN_TC`, and `LAKEPORT_WIN_RUNTIME_CACHE` (`build_windows_app.sh:47-51,74-75`) plus `python3`, `jq`, and `rg` (`build_windows_app.sh:125-132,174`). A consumer Windows host needs native local compilation/linking directly in `DesktopPackager.lean` (no SSH, no bash/jq/rg/python3).
3. **Relocatable closure receipt instead of developer `.lakeport/toolchain.json`:** `packages/lakeport-desktop/windows/validate_current_closure.py:20-41` reads `.lakeport/toolchain.json` → `closureReleaseDir` and requires absolute developer paths in `receipt.json`; consumer builds must read the bundled `windows/x64/receipt.json` (and `windows/x64/libComponentEntry2Closure.a`) directly.
4. **Dynamic Visual Studio BuildTools & Windows SDK discovery:** `build_windows_app.sh:292-296` hardcodes `C:/Program Files (x86)/Windows Kits/10` (`10.0.26100.0`), `C:/BuildTools/VC/Tools/MSVC/14.44.35207`, and `C:/BuildTools/VC/Redist/MSVC/14.44.35112/x64/Microsoft.VC143.CRT`. Consumer `lakeport doctor` / `DesktopPackager` must discover installed VS BuildTools (`vswhere.exe` / `VCToolsInstallDir`), Windows SDK (`WindowsSdkDir` + latest installed version), `cl.exe`, `dumpbin.exe`, and `Microsoft.VC*.CRT` redistributables, and fail closed with an actionable install message when absent.
5. **Cross-platform host probes and file ops in CLI:** `packages/lakeport-cli/src/LakeportCli/Build/NativeBuild.lean:639-645` invokes `/usr/bin/which`; `DesktopPackager.lean:2346-2349` invokes `cp -a`/`rm -rf`; `Toolchain.lean:353-359` pins Linux `.so` names (`libleanshared.so`) instead of Windows `.dll` names (`libleanshared.dll`, `bin/lean.exe`).
6. **Distribution signing / MSIX:** `DesktopPackager.lean:2177-2223` intentionally fails closed on `--distribute` and `--package msix` until `signtool.exe` / `makeappx.exe` integration is added.

### 2. Android from a `win32-x64` host — current state vs. consumer v3 gaps

**What exists:**
- `android/{arm64-v8a,x86_64}/` runtime archives (`libInit_android.a`, `libleanrt_android.a`, `libuv.a`, `libStd_android.a`, `include/`, `receipt.json` schema `lakeport.android-runtime/2`) are produced on `win32-x64` by stage `30-android-runtime` using the pinned Windows NDK r28c (`prebuilt/windows-x86_64`). Stage `50-closure` adds `android/{arm64-v8a,x86_64}/libLakeportFramework_android.a`.
- `sdk/packages/lakeport-android/{java,c}` ships in `sdk/` (`runtime-bundle-contract.json:145-146`).
- `Toolchain.lean:67-70,83-84,1300-1308` already maps `win32-x64` to `prebuilt/windows-x86_64` and discovers `%LOCALAPPDATA%\Android\Sdk`.

**What is missing for consumer `lakeport setup --android` and `lakeport build android` on `win32-x64`:**
1. **`.exe`/`.cmd` NDK tool resolution:** `packages/lakeport-cli/src/LakeportCli/Setup.lean:2529-2539` (`verifyAndroidNdkAgainstLock`), `ApkPackager.lean:722-728,900-901,925,994,1027-1122,1274-1275`, and `Toolchain.lean:1312-1332` (`resolvePinnedLlvmTool`) look up extensionless filenames (`clang`, `ld.lld`, `llvm-strip`, `llvm-readelf`, `llvm-nm`, `llvm-ar`, `{triple}24-clang`, `{triple}24-clang++`). Under `prebuilt/windows-x86_64/bin`, the real binaries are `.exe` (`clang.exe`, `ld.lld.exe`, `llvm-strip.exe`, `llvm-readelf.exe`, `llvm-nm.exe`, `llvm-ar.exe`) and the Windows target wrappers are `.cmd` (`{triple}24-clang.cmd`, `{triple}24-clang++.cmd`).
2. **`.exe`/`.bat` Android build-tools and `sdkmanager` resolution:** `ApkPackager.lean:1474,1514,1559,1583-1585,1592` invokes extensionless `aapt2`, `d8`, `zipalign`, `apksigner` instead of `aapt2.exe`, `d8.bat`, `zipalign.exe`, `apksigner.bat`. `Setup.lean:2542-2550` (`findSdkManagerBin`) checks only extensionless `sdkmanager` instead of `sdkmanager.bat` / `android.exe` (and note `sdkmanager.bat` in cmdline-tools `16111833` requires quoted `";"` package specs under `cmd.exe`).
3. **Windows `javac` classpath separator:** `ApkPackager.lean:1530` joins `-classpath` with `":"` instead of `";"` on Windows.
4. **Non-Unix lock & cleanup commands:** `Setup.lean:2558-2559` and `Toolchain.lean:829-830` rely on `/usr/bin/flock` and `/usr/bin/timeout`; `ApkPackager.lean:792,795` runs `rm -rf`. On Windows these must use native directory locks (aligned on `pure-compile.lockdir`/`lean-build.lockdir`) and `IO.FS.removeDirAll`.

### 3. Implemented `win32-x64` runtime bundle paths, producing stage, and phase-2 interfaces

Only the Windows COFF framework closure archive is added to the `win32-x64` runtime bundle (Lean `libInit.a`, `libleanrt.a`, `libStd.a`, `libuv.a`, `libgmp.a`, `libc++.a`, and `libInit_shared.dll` are supplied by the pinned `lean-4.35.0-windows.zip` installed by `lakeport setup`):

- **Bundle paths** (`allowed_top_level_dirs += "windows"`, `v3_capabilities += "windows-desktop-v1"`, `manifest.json` `windows_targets: ["x64"]` in `runtime-bundle-contract.json` and `scripts/release/hermetic/bundle.py`):
  - `windows/x64/libComponentEntry2Closure.a` — deterministic GNU-format archive (`llvm-ar.exe --format=gnu rcsD`) of the 221 framework closure C modules compiled with pinned `<tc>/bin/clang.exe --target=x86_64-w64-windows-gnu` (matching `leanc.exe` flags), excluding `ComponentEntry2Root`.
  - `windows/x64/receipt.json` — relocatable receipt (`schema: "lakeport.windows-closure/1"`) recording `arch: "x64"`, `triple`, `archive`, `archive_sha256`, `archive_bytes`, `object_count`, `excluded_stems`, `modules`, `lean_version`, `lean_commit`, `clang_sha256`, `llvm_ar_sha256`, `compile_flags`, `closure_receipt_sha256`, and `files: {"libComponentEntry2Closure.a": "<sha256>"}`.
- **Producing stages & pinned inputs:**
  - `packages/lakeport-cli/release-inputs.lock.json` adds `host-prereqs.zlib` (`1.3.1`, sha256 `9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23`) built as a static `libz.a` in stage `40-cli` on `win32-x64` with the pinned stage-10 `clang.exe`/`llvm-ar.exe` and linked statically into `lakeport.exe` / `lakeport-init.exe` (system DLLs only; `scripts/install.ps1` accepts statically linked CLI zips without `lib/`).
  - **Stage `50-closure`** on `TARGET=win32-x64` compiles the verified `closure/c/*.c` into `windows/x64/{libComponentEntry2Closure.a,receipt.json}` alongside `android/{arm64-v8a,x86_64}/libLakeportFramework_android.a`; stage `70-bundle` packages `windows/x64/` into the deterministic v3 runtime bundle and self-contained `lakeport-<ver>-win32-x64.zip`.
- **Phase-2 CLI & packager implementations:**
  - Local Windows packaging in `DesktopPackager.lean` (no SSH/bash/`jq`/`rg` on Windows): dynamic VS BuildTools (`vswhere.exe` / `VCToolsInstallDir`) and Windows 10/11 SDK (`Windows Kits\10`) discovery, `cl.exe` + pinned `clang.exe` + `lld-link`/`clang.exe` linking against bundled `windows/x64/libComponentEntry2Closure.a` (verified by `lakeport.windows-closure/1`), app-local `Microsoft.VC*.CRT` staging, and `doctor` diagnostics with actionable remediation.
  - Windows Authenticode signing: `--cert` and `--cert-password-env` CLI flags, `[windows.signing]` in `lakefile.toml`, `LAKEPORT_WINDOWS_CERT` / `LAKEPORT_WINDOWS_CERT_PASSWORD`, and `signtool.exe` from the discovered Windows SDK; `--distribute` refuses unsigned builds; `--release` without a certificate produces an unsigned build, announced on stderr and recorded as `signingStatus=unsigned` with `distributionVerified=false` (the approved Expo split); dev builds are unsigned.
  - Plain-shell Windows portability (`cmd.exe`, PowerShell, Git Bash): `.exe`/`.cmd`/`.bat` tool names, `;` Java classpath, direct `java.exe` invocation of `d8.jar`/`apksigner.jar` with `classes.jar` (avoiding `cmd.exe`'s 8,191-char command-line limit), POSIX `/` ZIP entry normalization in `cli_ffi.c` (`lp_zip_build_apk`), `classes*.dex` extraction before `dexdump.exe` (avoiding Windows anonymous `mmap` failure), `\r` stripping on Windows tool output, PowerShell NTFS junction creation (`Setup.lean`/`Tailwind.lean`), and `Toolchain.discoverPythonExe` (`EMSDK_PYTHON` skipping the WindowsApps store stub).
  - Host Visual Studio BuildTools (`cl.exe`, Windows SDK `.lib`s, `signtool.exe`, `Microsoft.VC*.CRT` DLLs) remain inventoried host prerequisites (not redistributed inside the Lakeport bundle) due to Microsoft redistribution terms.
