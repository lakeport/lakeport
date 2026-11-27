# Wave 6 Implementation Report: Storage 1.0 Web Scope, Android ML Kit GenAI Adapter, CLI Self-Update/Rollback, and OS Packaging

**Date:** 2026-11-27  
**Worktree Branch:** `t3/plugins-cli-packaging`  
**Task Cache Root:** `/home/ubuntu/.cache/lakeport/tasks/wave6-packaging-plugins-20261127` (zero `/dev/shm` artifacts)  
**Authority Context:** [AGENTS.md](../../AGENTS.md), [docs/architecture.md](../architecture.md), [docs/implementation-roadmap.md](../implementation-roadmap.md), [docs/research/08-decisions-and-counsel.md](../research/08-decisions-and-counsel.md), [docs/release-strategy.md](../release-strategy.md), and [263 — Completion Register and Plan](263-completion-register-and-plan.md).

---

## 1. Evidence & Trust Boundary Summary

Following the taxonomy in [263 — Completion Register and Plan](263-completion-register-and-plan.md), every deliverable below separates Lean kernel checks from compile/DEX checks, sanitizer/JVM/CLI runtime tests, and unrun hardware/signing gates:

| Workstream | Verification Class Achieved | Explicit Unrun / Trust Boundary |
|---|---|---|
| **Part 1: Web SQLite Wasm 1.0 Scope & `lakeport-plugin-storage` Fail-Closed Gates** | **Kernel-Proved (Model / Codec Definitions)** (`LakeportStorage` + `leanchecker` + 3-axiom allowlist over 55 subjects) + **Runtime / Sanitizer-Verified** (Linux ASan/UBSan + real `libsqlite3` `3.45.1`, Web Node contract/negative tests, Android JVM codec 53 checks, Lean cross-decode) | Browser-bundled SQLite Wasm is **formally out-of-scope for Lakeport 1.0**; Web `sqlite.*` fails closed (`available: false`, `UNAVAILABLE` / `UNSUPPORTED_PLATFORM`) unless an application explicitly injects an audited contract-v2 driver. |
| **Part 2: Android ML Kit GenAI / Google AICore Adapter (`lakeport-plugin-on-device-ai`)** | **Compile / Link-Verified** (`javac --release 11 -Xlint:all -Werror` against Android SDK 35 + `d8 --min-api 24` DEX `037` + `lakeport api-check` min-SDK 24 `0` violations across 132 framework refs) + **Runtime-Verified (Host JVM)** (`AndroidAvailabilityTest`: absent/pre-34/`DOWNLOADABLE` fail-closed + injected mock GenAI `summarize`/`rewrite`/`streamPrompt`/cooperative `cancel`) | **Unrun on physical Android 14+ AICore hardware:** live Gemini Nano inference via Google AICore IPC (`com.google.android.aicore`) requires a provisioned physical Android 14+ device and is **not** claimed by host JVM/DEX verification. |
| **Part 3A: CLI `lakeport upgrade` & `lakeport rollback` + `scripts/install.sh`** | **Compile / Link-Verified** (`packages/lakeport-cli/build.sh` on Lean `4.35.0`) + **Runtime-Verified** (end-to-end temp-prefix `install.sh` -> `upgrade` -> `rollback`, SHA-256 tamper refusal, `/dev/shm` refusal, missing-`previous` refusal, `--dry-run` non-mutation, exact binary SHA-256 restoration) | Same-origin `SHA256SUMS.txt` verifies archive **byte integrity** (truncation/corruption detection), not independent offline publisher signature authenticity. |
| **Part 3B: Linux `.deb` / `tarball` (`AppDir`) Packaging & Cross-OS Fail-Closed Format Checks** | **Runtime-Verified** (`lakeport package deb|tarball`, `ar t`, `dpkg-deb --info`, `dpkg-deb --contents`, `md5sum -c`, `sha256sum -c`, extracted wrapper/`AppRun` execution, negative metadata/icon/ELF/`--distribute` refusals, and fail-closed `dmg`/`ipa`/`msix`/`aab` missing-tool & missing-credential checks) | Emitted `.deb` and `.tar.gz` artifacts report `signingStatus: "unsigned"` and `distributionVerified: false`. `dmg`, `ipa`, `msix`, and `aab` fail closed when native host tools (`hdiutil`, `xcodebuild`, `makeappx`, `bundletool`) or verified distribution signing credentials are absent. |

---

## 2. Part 1: Web SQLite Wasm 1.0 Scope Decision

### Policy & Documentation Update
- Updated [docs/release-strategy.md](../release-strategy.md) (` Web SQLite Wasm 1.0 scope`) to formally record that bundling an official Web SQLite Wasm binary inside Lakeport's default web runtime is **out of scope for Lakeport 1.0**:
  - Lakeport refuses unverified or opaque third-party Wasm/JS blobs and refuses silent `localStorage`, IndexedDB, or in-memory SQL emulation fallbacks.
  - [packages/lakeport-plugin-storage/native/web/storage.mjs](../../packages/lakeport-plugin-storage/native/web/storage.mjs) and [packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs](../../packages/lakeport-plugin-storage/native/web/sqlite-wasm-driver.mjs) remain strictly **fail-closed** by default (`available: false`, `capabilityProvenance: "no_driver_installed"`, returning typed `UNAVAILABLE` / `UNSUPPORTED_PLATFORM` errors on `sqlite.*` invocations).
  - Recommended 1.0 patterns for web apps: (1) [packages/lakeport-plugin-storage/src/LakeportStorage/SecureKV.lean](../../packages/lakeport-plugin-storage/src/LakeportStorage/SecureKV.lean) / browser KV for bounded client state, or (2) backend/edge-worker relational SQLite over versioned shared Lean contracts (`HarborContract`-style capability negotiation).
  - Forward compatibility is preserved via [packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean](../../packages/lakeport-plugin-storage/src/LakeportStorage/Sqlite.lean) (`capabilitiesV2`): under frontend-before-backend / capability-gated UX, web clients inspect `capabilitiesV2` before enabling relational controls, allowing future verified OPFS/Worker SQLite Wasm opt-in without breaking deployed 1.0 contracts.

### Verification Receipts (`lakeport-plugin-storage`)
Executed via [packages/lakeport-plugin-storage/tests/run_all.sh](../../packages/lakeport-plugin-storage/tests/run_all.sh) and standalone Node/Python suites under `/home/ubuntu/.cache/lakeport/tasks/wave6-packaging-plugins-20261127/storage-tests`:
- **Gate 1 (Lean 4.35 `-DwarningAsError=true` + `leanchecker` + axiom audit):** Passed (`{"ok": true, "subject_count": 55, "axiom_union": ["Classical.choice", "Quot.sound", "propext"]}`).
- **Gate 2 (Linux C11 `storage_linux.c` + `-fsanitize=address,undefined` + real `libsqlite3` `3.45.1`):** `LINUX_REAL_SQLITE_TESTS_ALL_PASSED`.
- **Gate 3 (Web fail-closed & contract suites):**
  - `test_web_storage.mjs` (with Lean wire fixtures): `11/11` contract/adversarial/fail-closed checks passed (`1` optional external `@sqlite.org/sqlite-wasm` check skipped as expected when unconfigured).
  - `test_official_driver_capability.mjs`: `9/9` passed.
  - `test_browser_opfs_admission.mjs`: `6/6` passed.
  - `test_web_test_provider.mjs`: `8/8` passed.
- **Gate 4 (Android `StoragePlugin.java` `javac` + JVM codec suite):** `ANDROID_JVM_CODEC_TESTS_ALL_PASSED checks=53`.
- **Gate 5 (Lean cross-host SQLite output decode) & Python safety/axiom unit tests:** Passed (`9/9` Python `unittest` checks in `test_runner_safety.py` and `test_axiom_log.py`).

---

## 3. Part 2: Android ML Kit GenAI / Google AICore Adapter

### Implementation
- Added [packages/lakeport-plugin-on-device-ai/native/android/MlKitGenAiAdapter.java](../../packages/lakeport-plugin-on-device-ai/native/android/MlKitGenAiAdapter.java) (`dev.lakeport.plugins.ai.MlKitGenAiAdapter`):
  - Compiles cleanly against the local Android SDK (`platforms/android-35/android.jar`, `--release 11`, API 24+ bytecode) with **zero network Maven downloads**.
  - Defines typed `Backend`, `CapabilityReport`, `Cancellable`, `TextCallback`, and `StreamSink` interfaces plus `ReflectiveMlKitGenAiBackend` probing:
    1. `android.os.Build.VERSION.SDK_INT >= 34` (returns `UNSUPPORTED_PLATFORM` on API `1..33`, and `UNAVAILABLE` on unconfigured host JVM `SDK_INT == 0`).
    2. `com.google.android.aicore` package presence and `ApplicationInfo.enabled` status via `PackageManager`.
    3. `com.google.mlkit.genai.common.{FeatureStatus,DownloadCallback,GenAiException}` plus task-specific `Summarization` (`summarize`), `Rewriting` (`rewrite`), and `Prompt` (`streamPrompt`) client classes.
    4. Live `checkFeatureStatus().get()` == `FeatureStatus.AVAILABLE` (`2`), explicitly rejecting `UNAVAILABLE` (`0`), `DOWNLOADABLE` (`1`), and `DOWNLOADING` (`2` vs `AVAILABLE` resolved dynamically from `FeatureStatus` static fields) with typed `LakeportPluginErrorCode.UNAVAILABLE` and closing probed clients in `finally` blocks (zero silent download triggers, zero cloud/JS/mock fallbacks).
- Updated [packages/lakeport-plugin-on-device-ai/native/android/OnDeviceAiPlugin.java](../../packages/lakeport-plugin-on-device-ai/native/android/OnDeviceAiPlugin.java):
  - Delegates `capabilities`, `summarize`, `rewrite`, and `streamPrompt` through `MlKitGenAiAdapter.Backend` (production `ReflectiveMlKitGenAiBackend` constructor + package-testable backend injection constructor).
  - Enforces strict request validation (`maxSentences` in `1..8`, `tone` in `concise|friendly|professional|proofread`, non-empty input text), canonical WirePack framing, cumulative-snapshot-to-delta conversion on `streamPrompt` (failing closed with `RUNTIME_ERROR` if a backend mutates an already-emitted prefix), and cooperative `LakeportPlugin.CancelToken` propagation.
- Registered `MlKitGenAiAdapter.java` in [packages/lakeport-plugin-on-device-ai/lakefile.toml](../../packages/lakeport-plugin-on-device-ai/lakefile.toml), expanded [packages/lakeport-plugin-on-device-ai/tests/AndroidAvailabilityTest.java](../../packages/lakeport-plugin-on-device-ai/tests/AndroidAvailabilityTest.java), and updated [packages/lakeport-plugin-on-device-ai/README.md](../../packages/lakeport-plugin-on-device-ai/README.md).

### Verification Receipts
- **`javac` strict compile:** `javac -Xlint:all,-serial,-options -Werror --release 11` against `android-35/android.jar` + `packages/lakeport-android/java` -> `0` errors, `0` warnings.
- **Host JVM unit suite (`AndroidAvailabilityTest`):**
  - Absent runtime (`SDK_INT=0`, missing AICore, missing ML Kit GenAI classes): fails closed with `UNAVAILABLE` across `capabilities`, `summarize`, `rewrite`, and `streamPrompt`.
  - Pre-Android-14 (`SDK_INT=33`): fails closed with `UNSUPPORTED_PLATFORM`.
  - AICore present + ML Kit classes present + `FeatureStatus.DOWNLOADABLE`: fails closed with `UNAVAILABLE` and closes client cleanly (`closeCalls == 1`).
  - Injected mock GenAI backend: verifies `capabilities` (`available=true`, all 3 task flags `true`), `summarize` (`maxSentences` clamping/rejection), `rewrite` (`tone` mapping + invalid-tone `INVALID_REQUEST`), `streamPrompt` cumulative-to-delta chunk framing + mutated-prefix `RUNTIME_ERROR` rejection, and mid-stream cooperative `cancel()` (`cancelled == true`, no post-cancel chunks/errors).
- **Android API 24+ DEX & `api-check`:**
  - `d8 --release --min-api 24` emitted `classes.dex` (`37,772` bytes, DEX version `037`).
  - `lakeport api-check classes.dex api-versions.xml dexdump 24` passed: `{"problems": [], "pass": true, "framework_refs": 132, "above_min_sdk": []}`.
- **Physical device boundary:** Execution on physical Android 14+ hardware with provisioned Google AICore / Gemini Nano weights remains **Unrun**.

---

## 4. Part 3: CLI `upgrade` / `rollback` & OS Packaging Formats

### Transactional CLI `upgrade` and `rollback`
- Added standalone [packages/lakeport-cli/src/LakeportCli/SelfUpdate.lean](../../packages/lakeport-cli/src/LakeportCli/SelfUpdate.lean) and wired `lakeport upgrade` and `lakeport rollback` into [packages/lakeport-cli/src/LakeportCli/Cli.lean](../../packages/lakeport-cli/src/LakeportCli/Cli.lean), [packages/lakeport-cli/build.sh](../../packages/lakeport-cli/build.sh), and [packages/lakeport-cli/build.ps1](../../packages/lakeport-cli/build.ps1):
  - Supports `lakeport upgrade [--version <v>] [--prefix <dir>] [--source <url-or-file>] [--dry-run]` and `lakeport rollback [--prefix <dir>] [--dry-run]`.
  - Extended [scripts/install.sh](../../scripts/install.sh) with `--prefix <dir>` (alias for `--dir`) and `--source <url-or-file>` (accepting release roots, local mirrors, or direct `.tar.gz`/`.zip` archive paths with `SHA256SUMS.txt` or `.sha256` sidecar verification).
  - Enforces disk-backed staging (refusing `/` and `/dev/shm`), pre-extraction SHA-256 verification, `tar` member mode/type/path safety checks + iterative post-extraction no-symlink audit, in-archive `MANIFEST.sha256` / `checksums.json` verification, ELF64/Mach-O/PE header checks, clean-env `--version` smoke checks, `.install.lock` + `.tx-journal` recovery, and atomic `rename(2)` (`IO.FS.rename`) symlink swaps across `releases/<gen>`, `current`, and `previous`.

### Linux `.deb` & Portable `tarball` (`AppDir`) + Cross-OS Fail-Closed Validation
- Extended [packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean](../../packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean), [packages/lakeport-cli/src/LakeportCli/ApkPackager.lean](../../packages/lakeport-cli/src/LakeportCli/ApkPackager.lean), [packages/lakeport-cli/src/LakeportCli/IosPackager.lean](../../packages/lakeport-cli/src/LakeportCli/IosPackager.lean), [packages/lakeport-cli/src/LakeportCli/Build/Common.lean](../../packages/lakeport-cli/src/LakeportCli/Build/Common.lean), [packages/lakeport-cli/src/LakeportCli/Build/NativeBuild.lean](../../packages/lakeport-cli/src/LakeportCli/Build/NativeBuild.lean), [packages/lakeport-cli/src/LakeportCli/Project.lean](../../packages/lakeport-cli/src/LakeportCli/Project.lean), and [packages/lakeport-cli/src/LakeportCli/Types.lean](../../packages/lakeport-cli/src/LakeportCli/Types.lean):
  - **Linux `.deb` (`packageLinuxDeb`):** Pure Lean RFC 1321 `md5HexBytes` + pure `ar` archive builder (`debian-binary` `2.0`, deterministic `control.tar.gz` with `control`, `md5sums`, and `sha256sums`, and deterministic FHS `data.tar.gz` staging `/usr/bin/<pkg>`, `/usr/lib/<pkg>/...`, `.desktop` entry, PNG/SVG icon, and `/usr/share/doc/<pkg>/SHA256SUMS`), self-verified via `dpkg-deb --info` and `dpkg-deb --contents`. Fails closed if binary (64-bit ELF), `.lpcss`, PNG/SVG icon magic, Debian version, description, or maintainer is missing/corrupt, or if `--distribute` is requested without verified Linux repository/package signing integration.
  - **Linux `tarball` / `AppDir` (`packageLinuxTarball`):** Emits portable `<pkg>.AppDir` (or deterministic `<pkg>_<ver>_<arch>.tar.gz`) with `AppRun`, desktop entry, icon, `/usr/lib/<pkg>` payload, and `SHA256SUMS`.
  - **Cross-OS fail-closed format validators:** Added explicit preflight and packager validation for `--package dmg` ([DesktopPackager.lean](../../packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean) `validateMacosPackageFormat` — checks `hdiutil` + Developer ID `--distribute` credentials), `--package ipa` ([IosPackager.lean](../../packages/lakeport-cli/src/LakeportCli/IosPackager.lean) `validateIosPackageFormat` — checks `xcodebuild` + Apple Distribution identity & provisioning profile), `--package msix` ([DesktopPackager.lean](../../packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean) `validateWindowsPackageFormat` — checks `makeappx` + Authenticode certificate), and `--package aab` ([ApkPackager.lean](../../packages/lakeport-cli/src/LakeportCli/ApkPackager.lean) `validateAndroidPackageFormat` — checks `bundletool` + release keystore credentials), refusing stub/unsigned distribution artifacts.

### Verification Receipts (CLI Build & End-to-End Packaging/Self-Update Suite)
- **CLI Build:** `bash packages/lakeport-cli/build.sh` succeeded (`lakeport 1.0.0 (Lean 4.35.0 native)`), `--dump-tsx-schema` matched `packages/lakeport-cli/lp-tsx-schema.json`, and `lakeport test --framework -k lpcss` passed (`9/9`).
- **End-to-End Suite ([packages/lakeport-cli/tests/test_upgrade_rollback_and_packaging.py](../../packages/lakeport-cli/tests/test_upgrade_rollback_and_packaging.py)):** `3/3` test suites passed (`28.46s`):
  1. `test_01_end_to_end_install_upgrade_corrupt_refusal_and_rollback`: Verified initial temp-prefix install via `scripts/install.sh`, fail-closed rollback when `previous` is absent, `--dry-run` non-mutation, `/dev/shm` prefix refusal, 1-byte tampered archive SHA-256 refusal, live `lakeport upgrade` atomic symlink swap (`current` + `previous`), and standalone `lakeport rollback` restoring the exact generation-1 binary SHA-256.
  2. `test_02_linux_deb_dpkg_deb_and_tarball_appdir_packaging`: Verified `.deb` emission, `ar t` member order, `dpkg-deb --info` & `dpkg-deb --contents`, independent `md5sum -c` and `sha256sum -c` over extracted payload files, wrapper execution, `.tar.gz` `AppDir`/`AppRun` execution, and fail-closed refusals on missing icon, corrupt PNG, non-ELF script binary, missing maintainer, and `--distribute`.
  3. `test_03_fail_closed_cross_os_formats_missing_tools_and_credentials`: Verified target/format mismatch rejection (`web --package deb`, `linux --package dmg`), Linux project metadata preflight refusal, and both missing-tool (`hdiutil`, `xcodebuild`, `makeappx`, `bundletool`) and missing-credential (`LAKEPORT_MACOS_SIGNING_IDENTITY`, `LAKEPORT_IOS_SIGNING_IDENTITY`, `LAKEPORT_WINDOWS_CERT`, `LAKEPORT_ANDROID_KEYSTORE`) fail-closed rejections across `dmg`, `ipa`, `msix`, and `aab`.
