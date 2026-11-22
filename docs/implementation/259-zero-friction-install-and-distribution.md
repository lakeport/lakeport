# 259 — Zero-Friction Install & Cross-Platform CLI/Toolchain Distribution

## Goal

Replace Lakeport's Linux-x64-only npm shim and manual multi-tool onboarding (Lean 4.35 via `elan`, EMSDK `3.1.44`, standalone Tailwind CSS `v4.3.5`, Android SDK/NDK, Xcode/Swift, and prebuilt runtime closures) with a single zero-friction onboarding flow across npm, shell installers, starter templates, `lakeport setup`, and `lakeport doctor`.

---

## Architecture & Owned Deliverables

### 1. Cross-Platform npm & Shell Distribution
- **Platform subpackages (`packages/lakeport-npm/`)**:
  - `@lakeport/cli-linux-x64` (`packages/lakeport-npm/cli-linux-x64/`)
  - `@lakeport/cli-linux-arm64` (`packages/lakeport-npm/cli-linux-arm64/`)
  - `@lakeport/cli-darwin-arm64` (`packages/lakeport-npm/cli-darwin-arm64/`)
  - `@lakeport/cli-darwin-x64` (`packages/lakeport-npm/cli-darwin-x64/`)
  - `@lakeport/cli-win32-x64` (`packages/lakeport-npm/cli-win32-x64/`)
  - Each subpackage pins `os`/`cpu` (plus `libc: ["glibc"]` on Linux) and ships a `checksums.json` (`schema: "lakeport.cli-checksums/1"`). Targets not yet built on their native runners honestly carry `"status": "unbuilt"` rather than fabricated hashes.
- **Dispatcher & SHA-256 verification (`packages/lakeport-npm/lakeport/`)**:
  - `package.json` declares all 5 platform packages in `optionalDependencies`.
  - `lib/resolve.cjs` resolves `process.platform`/`process.arch` to the matching platform package, checks `LAKEPORT_CLI_BIN` / `LAKEPORT_CLI_SHA256` overrides, enforces SHA-256 integrity against `checksums.json` (fail-closed on missing files, `"status": "unbuilt"`, placeholder hashes, or digest mismatches), and prints actionable fallback guidance (`npm install --include=optional`, `install.sh` / `install.ps1`, glibc/musl detection).
  - `cli.cjs` dispatches `lakeport init` to `lakeport-init` (fast standalone binary) and all other subcommands to `lakeport`, with executable `chmod` and exit-code/signal propagation.
- **One-liner installers**:
  - `scripts/install.sh` (macOS/Linux): detects OS/arch (including macOS Rosetta 2 arm64 detection), stages on disk (rejecting `/dev/shm`), downloads CLI archive + `SHA256SUMS.txt` (supporting HTTPS and `file://` for offline tests), verifies SHA-256 before extraction, rejects tar path traversal (`..` / leading `/`), installs atomically into `~/.lakeport/bin` (or `$LAKEPORT_INSTALL_DIR`), updates shell rc PATH, and supports `--dry-run`, `--version`, `--no-path`, and `--setup`.
  - `scripts/install.ps1` (Windows x64 PowerShell 5.1+): verifies SHA-256 via `Get-FileHash`, prevents Zip Slip during extraction, installs into `%LOCALAPPDATA%\Lakeport\bin`, and updates User `PATH`.
- **Reproducible release pipeline**:
  - `scripts/release/package-cli.sh`: produces versioned + latest CLI archives, optional prebuilt Lakeport runtime tarballs (`--with-runtime-tarball`), `SHA256SUMS.txt`, `release-manifest.json`, and optional npm tarballs (`--npm-pack`) with generated `checksums.json`, preserving dual compile locks on Linux and refusing `/dev/shm` output paths.
  - `.github/workflows/release-cli.yml`: 5-platform CI build matrix (`ubuntu-24.04`, `ubuntu-24.04-arm`, `macos-15`, `macos-13`, `windows-2022`), native smoke tests, unified `SHA256SUMS.txt`, GitHub Release creation, and gated npm publish.

### 2. `npx create-lakeport` & Starter Templates
- **Standalone zero-dependency npm scaffolder (`packages/create-lakeport/`)**:
  - `bin/create-lakeport.cjs`: interactive TTY wizard plus full non-interactive flags (`--template`, `--targets`, `--tailwind` / `--no-tailwind`, `--name`, `--bundle-id`, `--yes`, `--force`, `--list-templates`).
  - `src/templates.cjs`: generates all 4 starter templates byte-for-byte identically to `packages/lakeport-cli/src/LakeportCli/Init.lean`:
    1. `default` — `.lp` + Tailwind CSS v4 + `LakeportRouter` (`RouterShell` / `NavTabs`) + Counter & Todo with proved state invariants (`AppLaws.lean`).
    2. `shadcn` — Tailwind CSS v4 + `lakeport-shadcn` semantic design tokens + light/dark mode toggle + proved involutivity laws (`ThemeLaws.lean`) + proved HMR round-trip (`Hmr.lean`).
    3. `mobile` — tabbed mobile shell with safe-area CSS insets, `RouterState` stack navigation (`StackHeader` / `NavTabs`), native plugin bridge scaffold, and proved navigation laws (`RouteLaws.lean`).
    4. `blank` — minimal `.lp` Counter starter with proved `CounterLaws.lean` and `Hmr.lean`.
- **`lakeport init` (`packages/lakeport-cli/src/LakeportCli/Init.lean`)**:
  - Kept strictly self-contained (zero `Toolchain` imports) so standalone `lakeport-init` runs instantaneously with no repo or Lean toolchain required.
  - `packages/lakeport-npm/create-lakeport/cli.cjs` delegates to the standalone scaffolder for backward compatibility.

### 3. One-Command Toolchain Bootstrap (`lakeport setup`) & Readiness Diagnostics (`lakeport doctor`)
- **Non-crashing standalone toolchain discovery (`packages/lakeport-cli/src/LakeportCli/Toolchain.lean`)**:
  - Added `LAKEPORT_HOME` / `~/.cache/lakeport/toolchains` fallback discovery so `lakeport doctor`, `lakeport setup`, and `--help` work cleanly outside a Lakeport git checkout and before Lean is installed, while preserving all pinned SHA-256 tamper checks (`portable-toolchain.py`).
- **`lakeport doctor` (`packages/lakeport-cli/src/LakeportCli/Doctor.lean`)**:
  - Fast per-target readiness checks (`core`, `web`, `android`, `ios`, `desktop`) against exact pins: Lean `4.35.0`, EMSDK `3.1.44`, Tailwind CSS CLI `v4.3.5`, Android NDK `28.2.13676358` / Build-Tools `35.0.0` / API `35`, iOS `17.0+` / Xcode.
  - Supports `--target <list>`, `--json`, `--strict`, and `--fix` (delegating remediation to `Setup.runFromDoctor`).
  - Verifies pinned SHA-256 manifests and reports copy-pasteable remediation commands.
- **`lakeport setup` (`packages/lakeport-cli/src/LakeportCli/Setup.lean`)**:
  - Flags: `--web`, `--android`, `--ios`, `--desktop`, `--all`, `--check`, `--dry-run`, `--offline`, `--force`, `--json`.
  - Installs/caches into `$LAKEPORT_HOME/toolchains` (`~/.cache/lakeport/toolchains` by default):
    - Pinned Lean `4.35.0` via `elan` (when absent)
    - Pinned EMSDK `3.1.44` for Web Wasm
    - Standalone Tailwind CSS `v4.3.5` CLI binary (with SHA-256 verification)
    - Prebuilt Lakeport runtime tarballs (`LAKEPORT_RUNTIME_TARBALL` + required `LAKEPORT_RUNTIME_SHA256`, tar path-traversal check, atomic directory promotion, managed `toolchain.json` emission)
  - Emits exact OS-native setup steps for Xcode / CocoaPods (iOS on macOS), Android SDK/NDK (`sdkmanager`), and desktop native toolchains.
- **Minimal CLI wiring (`packages/lakeport-cli/src/LakeportCli/Cli.lean`, `packages/lakeport-cli/build.sh`)**:
  - Registered `setup` and upgraded `doctor` (`--fix`, `--json`, `--target`, `--strict`) with minimal diff alongside concurrent sibling edits.

---

## Verification Receipts

All temporary verification workspaces were kept disk-backed under `/home/ubuntu/.cache/lakeport/tasks/install-dist` (zero `/dev/shm` artifacts).

### 1. Starter Templates: Compilation, Proofs, WebAssembly Build & Parity
Verified against an isolated clean `HEAD` SDK mirror + remapped closure receipt (avoiding unrelated uncommitted CSS changes in the shared root checkout):
- `default`: `lakeport check` -> **`ok` (11 modules, 0 warnings)**; `lakeport build web` -> **`ok`** (`app_lp2.wasm` 2,641,089 bytes / 430,063 bytes gzipped, `bundle.css`, `bundle.lpcss`, `index.html`, `runtime/`, `wasm/`).
- `shadcn`: `lakeport check` -> **`ok` (7 modules, 0 warnings)** (including proved `ThemeLaws.lean` and `Hmr.law`).
- `mobile`: `lakeport check` -> **`ok` (11 modules, 0 warnings)** (including proved `RouteLaws.lean`).
- `blank`: `lakeport check` -> **`ok` (7 modules, 0 warnings)** (including proved `CounterLaws.lean` and `Hmr.law`).
- **Byte-for-byte parity (`diff -ru`)**: Passed across all 4 templates (`default`: 8 files, `shadcn`: 9 files, `mobile`: 8 files, `blank`: 8 files) between `packages/create-lakeport/bin/create-lakeport.cjs` and Lean `LakeportCli.Init` (`lakeport-harness init`).

### 2. Cross-Platform npm Layout, Dispatcher & Integrity Enforcement
- `npm pack --dry-run` passed for all 5 platform subpackages (`@lakeport/cli-linux-x64`, `cli-linux-arm64`, `cli-darwin-arm64`, `cli-darwin-x64`, `cli-win32-x64`), `lakeport`, `packages/lakeport-npm/create-lakeport`, and `packages/create-lakeport`.
- `packages/lakeport-npm/lakeport/lib/resolve.cjs` unit tests passed:
  - All 5 platform targets map to the expected package & executable (`lakeport` / `lakeport.exe`).
  - Unsupported platforms and missing optional packages return actionable fallback instructions.
  - Valid SHA-256 passes; tampered binary and all-zeros placeholder checksum fail closed.
- Live offline `npm install` of packed `.tgz` tarballs passed `npx lakeport init` (with SHA-256 verification) and `npx create-lakeport`.

### 3. Reproducible Release Packager & `scripts/install.sh`
- `scripts/release/package-cli.sh --target linux-x64 --version v1.0.0-test --with-runtime-tarball --npm-pack --skip-build` produced:
  - `lakeport-v1.0.0-test-linux-x64.tar.gz` (`9d9e42badb5eef437caace62fe2378fdc703e6a5c7dfe4d5d49eff4e61507d54`)
  - `lakeport-runtime-v1.0.0-test-linux-x64.tar.gz` (`84beade0c2e0de15614258637bde728cd90aace3ec33009566da3d4474c9e0ef`)
  - `lakeport-cli-linux-x64-0.0.0-starter.1.tgz`, `lakeport-0.0.0-starter.1.tgz`, `create-lakeport-0.0.0-starter.1.tgz`, `SHA256SUMS.txt`, and `release-manifest.json`.
- `scripts/install.sh` tested end-to-end against local `file://` release artifacts: verified SHA-256, extracted atomically, executed installed `lakeport --version` and `lakeport-init --list-templates`, and rejected tampered `SHA256SUMS.txt`.

### 4. Isolated `lakeport doctor` & `lakeport setup`
- Owned Lean modules (`Ffi`, `Init`, `Types`, `Toolchain`, `Doctor`, `Setup`) compiled cleanly with Lean `4.35.0` and linked into standalone `lakeport-harness`.
- Inside repo: `doctor` / `doctor --json` reported `core: ready`, `android: ready`, `desktop: ready`, `web: missing Tailwind CLI`, `ios: os_required`, `pinsVerified: true`.
- Clean-machine isolated `LAKEPORT_HOME` (`PATH=/usr/bin:/bin`, outside repo, no Lean): `doctor --json` exited cleanly with missing-tool diagnostics (no startup crash); `setup --all --dry-run` printed the full bootstrap plan; `setup --web --check --json` returned `ready: false` (exit 1).
- Live offline `setup --web --offline`: rejected mismatched `LAKEPORT_RUNTIME_SHA256`; with valid hashes installed standalone Tailwind + extracted prebuilt runtime tarball + generated isolated `toolchain.json`, after which `doctor --json` reported `web.tailwind: ok`, `web.runtime: ok`, `core.runtime_archives: ok`.
- Portable tamper checks passed 3/3 (valid toolchain passes; tampered Lean binary fails; tampered `closureArchive` fails).

---

## Honest Verification Matrix (Lean-Checked / Verified / Trusted / Unknown / Failed)

> **Evidence taxonomy & reconciliation note (2026-11-22, pinned baseline `850eee95`):** Only the starter-template Lean theorem files checked by `lakeport check` (`AppLaws.lean`, `ThemeLaws.lean`, `RouteLaws.lean`, `CounterLaws.lean`, `Hmr.lean`) are Lean 4 kernel checks. The Wasm build, `diff -ru` parity, CLI compilation, `npm pack`, `package-cli.sh` / `install.sh`, `doctor` / `setup`, and `bash -n` / `node --check` rows below are compile, packaging, syntax, or runtime **empirical verifications**, not Lean proofs. Earlier blanket `Proved` labels in this table have been relabeled accurately while preserving every original observation and receipt verbatim. See [263 — Completion Register](263-completion-register-and-plan.md).

| Gate | Status | Notes |
| --- | --- | --- |
| All 4 starter templates (`default`, `shadcn`, `mobile`, `blank`) `lakeport check` + Lean proofs | **Lean-Checked (Template Laws)** | Zero errors, zero warnings; verified against clean `HEAD` SDK closure (template law theorems checked by Lean; CLI harness execution is empirical) |
| `default` starter `lakeport build web` (Lean 4.35 -> Wasm) | **Build / Artifact-Verified (Empirical)** | `app_lp2.wasm` (2.64 MB / 430 KB gz) + `bundle.css` + `index.html` emitted |
| 4-template byte-for-byte parity (`Init.lean` vs `packages/create-lakeport`) | **Runtime / Diff-Verified (Empirical)** | `diff -ru` clean across all 4 templates |
| Owned Lean CLI modules (`Init`, `Toolchain`, `Doctor`, `Setup`) compile & run | **Compile / Runtime-Verified (Empirical)** | Compiled under Lean `4.35.0` and verified via `lakeport-harness` + `lakeport-init` |
| `npm pack --dry-run` (all 5 `@lakeport/cli-*` + `lakeport` + `create-lakeport`) | **Runtime / Packaging-Verified (Empirical)** | Verified clean package layouts & SHA-256 verification tests (`resolve.cjs`) |
| `scripts/release/package-cli.sh` + `scripts/install.sh` (Linux x64) | **Runtime / Packaging-Verified (Empirical)** | Real tarball packaging, `file://` install, and tampered-hash rejection tested |
| `lakeport doctor` & `lakeport setup --offline` isolated flows | **Runtime-Verified (Empirical)** | Clean-machine no-crash, dry-run, hash-mismatch rejection, and offline bootstrap tested |
| `bash -n`, `node --check`, JSON & YAML workflow validation | **Syntax / Static-Verified (Empirical)** | All shell, Node, JSON, and `.github/workflows/release-cli.yml` files parse cleanly |
| `packages/lakeport-cli/build.sh` full unified `bin/lakeport` rebuild | **Unknown / Externally Blocked** | Shared checkout contains in-flight sibling edits in `NativeDeps/XmlMerge.lean` (thread #5, outside owned paths); not touched. Re-run `packages/lakeport-cli/build.sh` and `tests/portable-toolchain.py` once sibling branch settles. |
| Native builds & execution on `linux-arm64`, `darwin-arm64`, `darwin-x64`, `win32-x64` (`install.ps1`, `.github/workflows/release-cli.yml`) | **Unknown (Host OS Constraint)** | Host is Linux x64; non-linux-x64 packages carry `"status": "unbuilt"` until built on their respective GitHub Actions runners. |
| Online network downloads in `lakeport setup` (`elan`, EMSDK, Tailwind GitHub release) | **Trusted / Unexecuted Online** | Command invocations, pinned URLs/versions, and SHA-256 verification paths implemented and tested offline/dry-run; live external network installs were not executed in this environment. |
