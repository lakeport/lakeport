# Lakeport Application Lifecycle

This guide covers the complete Lakeport CLI lifecycle—from installing the CLI on a fresh machine to scaffolding, verifying proofs, building signed release artifacts for Web, Android, iOS, macOS, Linux, and Windows, upgrading, and running CI canaries. It is structured for both humans and coding agents, mirroring the command lifecycles of Expo and `nsh`.

> **Honest status note:** Commands and flags documented below are verified directly against `packages/lakeport-cli/src/LakeportCli/Cli.lean`, `Init.lean`, `Doctor.lean`, `Setup.lean`, `Build/Common.lean`, `Build/NativeBuild.lean`, and `SelfUpdate.lean`. Flags that are specified in the WS1 interface spec ([release-lifecycle-ws1.md](implementation/release-lifecycle-ws1.md)) but not yet merged are marked **(pending)**.

---

## Quick Mapping: Expo & `nsh` → Lakeport

| Lifecycle stage | Expo | `nsh` | Lakeport |
|---|---|---|---|
| Install CLI | `npm i -g eas-cli` | One-line installer (`curl \| sh`) | `curl -fsSL https://lakeport.dev/install.sh \| sh` (or `install.ps1`) |
| Create project | `npx create-expo-app my-app` | `nsh init my-app` | `lakeport init my-app [--template default\|tailwind\|mobile\|blank]` |
| Diagnose environment | `npx expo-doctor` | `nsh doctor` | `lakeport doctor [--target web\|android\|ios\|desktop\|all] [--json]` |
| Bootstrap toolchains | Managed via npm / Android Studio / Xcode | Managed by `nsh` | `lakeport setup [--web] [--android] [--ios] [--desktop] [--all]` |
| Start dev server / HMR | `npx expo start` | `nsh dev` | `lakeport dev . [--platform web\|android\|ios\|macos\|linux\|windows]` |
| Type-check & verify proofs | `tsc --noEmit` | `nsh check` | `lakeport check . [--target <target>] [--fail-on-unused]` |
| Export web bundle | `npx expo export --platform web` | `nsh package --target web` | `lakeport build web . [--release] [--ssg\|--spa] [--split\|--no-split]` |
| Build signed Android release | `eas build -p android` / `npx expo run:android --variant release` | `nsh package --target android` | `lakeport build android . --release` / `--distribute [--package aab]` |
| Build iOS / macOS / Linux / Windows | `eas build -p ios` | `nsh package --target ios\|macos\|linux\|windows` | `lakeport build <ios\|macos\|linux\|windows> . [--release] [--distribute] [--package <fmt>]` |
| Upgrade / Rollback CLI | `npm i -g eas-cli@latest` | `nsh upgrade` | `lakeport upgrade` / `lakeport rollback` |

---

## 1. Install

### macOS & Linux

```sh
curl -fsSL https://lakeport.dev/install.sh | sh
```

Install a specific version and run post-install setup:

```sh
curl -fsSL https://lakeport.dev/install.sh | sh -s -- --version v1.0.0 --setup
```

Supported `install.sh` flags:

| Flag | Purpose |
|---|---|
| `--version <ver>` | Release tag to install (default: `latest`) |
| `--dir`, `--prefix <path>` | Managed install root (default: `~/.lakeport`, binaries in `<dir>/bin`) |
| `--base-url <url>` | Override release base URL (`https://`, `http://`, or `file://`) |
| `--source <url-or-file>` | Override release base URL/directory or direct archive file/URL |
| `--archive <file>` | Install from a local CLI archive verified against its sibling `SHA256SUMS.txt` |
| `--no-modify-path` | Do not edit shell profiles (`.zshrc`, `.bashrc`, `.profile`, `config.fish`) |
| `--setup` / `--setup=<flags>` / `--setup-args <flags>` | Run `lakeport setup` after verified activation (default flags: `--web`) |
| `--rollback` | Atomically switch back to the recorded previous generation |
| `--dry-run` | Print platform, URLs, and install root without modifying disk |

### Windows (PowerShell 5.1+ / PowerShell 7+)

```powershell
irm https://lakeport.dev/install.ps1 | iex
```

With explicit options:

```powershell
.\scripts\install.ps1 -Version v1.0.0 -Setup
```

Install root defaults to `%LOCALAPPDATA%\lakeport` (`$env:LOCALAPPDATA\lakeport`).

### Local Archive Install (Offline / Release Testing)

When verifying a locally built CLI tarball and its sibling `SHA256SUMS.txt`:

```sh
sh scripts/install.sh \
  --archive /path/to/lakeport-<ver>-<target>.tar.gz \
  --dir "$HOME/.lakeport" \
  --no-modify-path
```

`install.sh` verifies the archive's SHA-256 against the sibling `SHA256SUMS.txt`, audits every tar entry (rejecting symlinks, hardlinks, special files, setuid/setgid/sticky bits, and traversal), validates ELF/Mach-O format and dynamic loader dependencies, smoke-tests `bin/lakeport --version` in staging, and activates the generation atomically via `rename(2)`.

---

## 2. Scaffold a Project (`lakeport init`)

```sh
lakeport init <dir> [options]
```

### Templates (`--template`)

| Template | Description | Default `--targets` |
|---|---|---|
| `default` | `.lp` + Tailwind CSS v4 + `LakeportRouter` + Counter & Todo with starter proofs | `web` |
| `tailwind` (alias `shadcn`) | Tailwind CSS v4 + copy-owned semantic design tokens + light/dark theme | `web` |
| `mobile` | Tabbed mobile shell with safe-area insets, stack navigation, native plugin scaffold, and stable test IDs (`mobile-home-title`, `mobile-tab-bar`, `mobile-capability-1`) | `web,android,ios` |
| `blank` | Minimal `.lp` Counter starter with HMR state serialization law | `web` |

### Flags

| Flag | Purpose |
|---|---|
| `--template <name>`, `-t <name>` | `default \| tailwind \| mobile \| blank` (default: `default`) |
| `--targets <list>` | Comma-separated targets: `web,android,ios,desktop` (`linux`, `macos`, `windows` normalize to `desktop`) |
| `--tailwind` / `--no-tailwind` | Enable or disable Tailwind CSS v4.3.5 entry (`src/tailwind.css`) |
| `--name <pkg-name>` | Package name written to `lakefile.toml` (default: derived from `<dir>`) |
| `--bundle-id <id>` | Reverse-DNS bundle/application ID (default: `dev.lakeport.<name>`) |
| `--yes`, `-y` | Accept defaults without prompting |
| `--force` | Allow writing into a non-empty directory |
| `--list-templates` | List starter templates and exit |
| `--no-setup` | Skip the automatic `lakeport setup` that `init` runs for the selected targets |

> `init` writes `lean-toolchain` (`leanprover/lean4:v4.35.0`) so `elan`/`lake` proxies resolve, and runs `lakeport setup` for any selected target that `doctor` reports missing, printing each step (skip with `--no-setup`).

---

## 3. Diagnose Toolchains (`lakeport doctor`)

```sh
lakeport doctor [--target web|android|ios|desktop|all] [--fix] [--json] [--strict]
```

| Flag | Purpose |
|---|---|
| `--target <t>` | Limit checks to `web`, `android`, `ios`, `desktop` (`linux`/`macos`/`windows` map to `desktop`), or `all` (default: `all`) |
| `--fix` | Run `lakeport setup` for the selected targets before printing the report |
| `--json` | Emit structured JSON diagnostics for scripts and agents |
| `--strict` | Exit non-zero on any check whose status is not `ok` (including warnings and missing optional targets) |

Exit code is `0` when core (and any explicitly requested target) is ready with no `fail` checks, and `1` otherwise.

---

## 4. Bootstrap Toolchains & Runtime Cache (`lakeport setup`)

```sh
lakeport setup [--web] [--android] [--ios] [--desktop] [--all] [--check] [--dry-run] [--offline] [--force] [--json]
```

If no target flag is provided, `lakeport setup` defaults to `--web`.

### Pinned Inputs & Cache Layout

Lakeport pins exact toolchain versions in `packages/lakeport-cli/release-inputs.lock.json` (shipped inside v3 CLI archives as `share/lakeport/release-inputs.lock.json`; every URL has a measured SHA-256 and setup refuses `unmeasured` entries) and validates runtime bundles against `runtime-bundle-contract.json`:

| Component | Pinned version | Managed cache location |
|---|---|---|
| Lean 4 | `4.35.0` (`leanprover/lean4:v4.35.0`) | `~/.cache/lakeport/toolchains/lean-4.35.0` (pinned release tarball from the lock; `elan` is optional) |
| Emscripten SDK | `3.1.44` (`releases_hash: b90507fcf011da61bacfca613569d882f7749552`) | `~/.cache/lakeport/toolchains/emsdk-3.1.44` |
| Tailwind CSS CLI | `4.3.5` | `~/.cache/lakeport/toolchains/tailwind-4.3.5` |
| Prebuilt runtime bundle | `lakeport.runtime-bundle/3` (Wasm runtime + closure, Emscripten sysroot cache, Android runtimes for `arm64-v8a`/`x86_64`, host sources; darwin bundles add `apple/<slice>/`; v2 bundles still work for web only) | `~/.cache/lakeport/toolchains/runtime` |
| JDK (Android) | Temurin `17.0.21.1+2` from the lock when no JDK 17+ is found (`JAVA_HOME`, `/usr/libexec/java_home`, Android Studio JBR) | `~/.cache/lakeport/toolchains/jdk-17` |
| Node.js | 18+ (required by Emscripten; not installed by setup) | discovered on `PATH` or standard install locations |
| Android NDK / SDK | NDK `28.2.13676358` (r28c), Build-Tools `35.0.0`, Platform `android-35` | Discovered from `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `~/Android/Sdk`, `~/Library/Android/sdk`, or `%LOCALAPPDATA%\Android\Sdk` |
| Toolchain manifest | Generated `sha256` pins & paths | `~/.cache/lakeport/toolchains/toolchain.json` |

### Flags & Modes

| Flag | Purpose |
|---|---|
| `--web`, `--android`, `--ios`, `--desktop`, `--all` | Select target prerequisites to install or verify |
| `--check` | Check readiness without modifying disk; exits non-zero if anything is missing |
| `--dry-run` | Print the exact bootstrap plan without downloading or mutating files |
| `--offline` | Refuse network downloads; use only local caches and local `file://` / `LAKEPORT_RUNTIME_TARBALL` / `LAKEPORT_TAILWIND_URL` inputs |
| `--force` | Re-install managed cache entries even if already present |
| `--json` | Emit structured `lakeport.setup/1` JSON |

> **Zero environment variables.** `lakeport setup` first looks for the runtime bundle next to the installed CLI (`<install>/share/lakeport/runtime/lakeport-runtime-<ver>-<target>.tar.gz` + `SHA256SUMS.txt`), then the network. For Android it verifies NDK `source.properties` and every NDK tool against the lock's per-host SHA-256 (no trust-on-first-use) and writes the pins plus `androidRuntimeDir`/`androidClosureDir` into `toolchains/toolchain.json`. `LAKEPORT_RUNTIME_TARBALL` remains an explicit override.

---

## 5. Develop, Check & Test

### Live Development Server (`lakeport dev`)

```sh
lakeport dev <project-dir> [--platform web|linux|windows|android|macos|ios] [--port PORT] [--host HOST] [--no-mcp] [--ready-port-file FILE]
```

- Serves the app with `/__lakeport_hmr` SSE hot-module reload and a built-in `/_lakeport/mcp` Streamable HTTP MCP endpoint (disable with `--no-mcp`).
- Default bind: `0.0.0.0:8787`.
- Static serving without watch/HMR: `lakeport serve <dist-dir> [--port PORT] [--host HOST] [--ready-port-file FILE]`.
- Stdio MCP gateway for agents: `lakeport mcp [--project <dir>] [--url <http://.../_lakeport/mcp>]`.

### Type-Check, Proof Audit & Reachability (`lakeport check`)

```sh
lakeport check <project-dir> [--target web|android|ios|macos|linux|windows] \
  [--no-precheck] [--no-reachability] [--fail-on-unused] [--include-deps] \
  [--exclude-symbol SYM] [--exclude-module MOD] \
  [--diagnostics-json FILE] [--reachability-json FILE]
```

Compiles `.lp` modules to Lean, type-checks all `.lean` and `.lp` sources, verifies every proof with no `sorry` or extra axioms (proofs are erased at codegen), and runs declaration reachability analysis.

### Tests (`lakeport test`)

```sh
lakeport test [<project-dir>] [--target web|android|ios|macos|linux|windows] [-k PATTERN]
lakeport test --framework [-k PATTERN]
```

---

## 6. Build & Sign (`lakeport build` and `lakeport package`)

```sh
lakeport build <web|android|ios|macos|linux|windows> <project-dir> \
  [--release] [--distribute] \
  [--package deb|tarball|appdir|dmg|ipa|msix|aab] \
  [--ssg|--spa] [--split|--no-split] \
  [--install-udid UDID] [--diagnostics-json FILE]
```

### Build Profiles

| Flag | Behavior |
|---|---|
| *(default / debug)* | Fast development build; debug/ad-hoc/unsigned native output |
| `--release` | Optimized release build (`-Oz`, LTO, `gc-sections`, plus `wasm-opt -Oz` on Web). Local release artifacts may remain debug/ad-hoc signed unless `--distribute` is set |
| `--distribute` | Verified production distribution (implies `--release`). Fails closed unless real signing credentials/profiles are configured—never falls back to debug or ad-hoc signing |
| `--package <fmt>` | Emit an OS distribution package: Linux (`deb`, `tarball`, `appdir`), macOS (`dmg`), iOS (`ipa`), Windows (`msix`), Android (`aab`) |

### Web-Specific Flags

- `--ssg` / `--spa`: Override `[lakeport.web].mode` (`ssg` pre-renders routes at build time with zero SSR; `spa` emits a single-page shell).
- `--split` / `--no-split`: Enable or disable Binaryen `wasm-split` multi-chunk code splitting.
- Compiled Lean WebAssembly is always used on Web; there is no silent JavaScript or remote-execution fallback.

### Signing Flags & Environment Variables

Signing follows Expo's intent split. `lakeport build <target>` is a dev build. `--release` is an optimized build that uses
your signing flags when you pass them; otherwise it is debug-key (Android) or ad-hoc (Apple) signed, or unsigned (Windows), says so on stderr,
and records `signingStatus` and `distributionVerified=false` in the build receipt. `--distribute` always requires real
credentials and fails closed. Partially supplied credentials are always an error.

| Target | Current `lakeport build` / `lakeport.json` config | Current `lakeport package` CLI flags | `lakeport build` CLI flags |
|---|---|---|---|
| **Android** | `LAKEPORT_ANDROID_KEYSTORE`, `LAKEPORT_ANDROID_KEY_ALIAS`, `LAKEPORT_ANDROID_STORE_PASSWORD`, `LAKEPORT_ANDROID_KEY_PASSWORD` (or `lakeport.json` `distribution.android.*`) | `--keystore <path>`, `--key-alias <alias>` | `--keystore <path>`, `--key-alias <alias>`, `--keystore-password-env <VAR>`, `--key-password-env <VAR>` (required for `--distribute`; without them `--release` is signed with the project `.lakeport/debug.keystore` and reported as `signing=debug-key`) |
| **iOS** | `LAKEPORT_IOS_SIGNING_IDENTITY`, `LAKEPORT_IOS_PROVISIONING_PROFILE` (or `lakeport.json` `distribution.ios.*`) | `--signing-identity <id>`, `--provisioning-profile <path>` | `--signing-identity <id>`, `--provisioning-profile <path>`, `--team-id <id>` (required for `--distribute`; without an identity `--release` is ad-hoc signed and reported as `signing=ad-hoc`) |
| **macOS** | `LAKEPORT_MACOS_SIGNING_IDENTITY` (or `lakeport.json` `distribution.macos.*`) | `--signing-identity <id>` | `--signing-identity <id>`, `--provisioning-profile <path>`, `--team-id <id>` (required for `--distribute`; without an identity `--release` is ad-hoc signed and reported as `signing=ad-hoc`) |
| **Windows** | `LAKEPORT_WINDOWS_CERT` (or `lakeport.json` `distribution.desktop.windowsCertificate`) | `--windows-cert <cert>` | `--cert <path>`, `--cert-password-env <VAR>` (required for `--distribute`; without them `--release` is unsigned and reported as `signing=unsigned`) |
| **Linux** | `LAKEPORT_LINUX_SIGNER` (or `lakeport.json` `distribution.desktop.linuxSigner`) | `--linux-signer <signer>` | — |

Standalone packaging command (currently implemented end-to-end for Linux `deb`, `tarball`, and `appdir`; Apple/Android/Windows format validators enforce fail-closed credential checks):

```sh
lakeport package <deb|tarball|appdir|dmg|ipa|msix|aab> \
  --binary <file> --lpcss <file> --icon <file> \
  --name <name> --bundle-id <id> --version <ver> \
  --title <title> --description <desc> [--maintainer <maint>] \
  --out <path> [--distribute]
```

Internal helper for hermetic release builds: `lakeport internal android-framework --abi <abi> --closure <dir> --out <a>`.

### Artifact Locations

By default (`outDir = "dist"` in `lakefile.toml`):

| Target | Primary artifact | Notes |
|---|---|---|
| `web` | `dist/web/index.html`, `dist/web/app_lp2.wasm`, `dist/web/*.mjs`, `dist/web/app.css` | Compiled Lean Wasm + DOM runtime |
| `android` | `dist/android/<app>.apk` (or `--package aab`) | Native compiled Lean `.so` (`arm64-v8a`, `x86_64`), never WebView |
| `ios` | `dist/ios/<app>.app` (or `--package ipa`) | Built on macOS with Xcode; `--install-udid <UDID>` installs to simulator |
| `macos` | `dist/macos/<app>.app` (or `--package dmg`) | Native AppKit host built on macOS |
| `linux` | `dist/linux/<app>` (+ `--package deb\|tarball\|appdir`) | Native GTK4+Cairo ELF binary |
| `windows` | `dist/windows/<app>.exe` (or `--package msix`) | Native Direct2D PE binary built on Windows |

Intermediate build and native-preparation artifacts live under `<project>/.lakeport/`.

---

## 7. Upgrade, Rollback & Uninstall

### Upgrade & Rollback

Lakeport installs into immutable versioned generations (`~/.lakeport/releases/<gen-id>/`) with atomic `rename(2)` swaps of `current` and `previous`:

```sh
# Upgrade to latest or a pinned version/local archive
lakeport upgrade [--version <v>] [--prefix <dir>] [--source <url-or-file>] [--dry-run]

# Atomically restore the previous generation
lakeport rollback [--prefix <dir>] [--dry-run]
```

The standalone installers also support rollback directly:

```sh
sh scripts/install.sh --rollback --dir ~/.lakeport
```

```powershell
.\scripts\install.ps1 -Rollback -InstallRoot "$env:LOCALAPPDATA\lakeport"
```

### Uninstall

**macOS & Linux:**

```sh
rm -rf "$HOME/.lakeport" "${XDG_CACHE_HOME:-$HOME/.cache}/lakeport"
```

Then remove the `# Lakeport CLI` `export PATH="..."` block from your shell profile (`~/.zshrc`, `~/.bashrc`, `~/.profile`, or `~/.config/fish/config.fish`).

**Windows (PowerShell):**

```powershell
Remove-Item -LiteralPath "$env:LOCALAPPDATA\lakeport" -Recurse -Force
```

And remove `%LOCALAPPDATA%\lakeport\bin` from your user `PATH` environment variable.

---

## 8. CI Usage & Consumer Canary

Lakeport verifies the end-to-end fresh-consumer lifecycle via `scripts/release/consumer-canary.sh` and `.github/workflows/consumer-canary.yml`.

### Running the Consumer Canary Locally

```sh
bash scripts/release/consumer-canary.sh \
  --cli-archive /path/to/lakeport-<ver>-<target>.tar.gz \
  --evidence "$HOME/.cache/lakeport/tasks/canary-run" \
  --targets web,android,ios,macos,linux,windows \
  --android-sdk "$HOME/Android/Sdk"
```

Every consumer CLI step (`install`, `init`, `doctor`, `check`, `build`) executes under a scrubbed environment:

```sh
env -i HOME=<evidence>/home PATH=<installed-bin>:/usr/bin:/bin TMPDIR=<evidence>/tmp LANG=C.UTF-8
```

No `LAKEPORT_*` or `XDG_*` variables are set. For Android SDK discovery, the canary symlinks (or junctions on Windows) `--android-sdk` into `$HOME/Android/Sdk` (Linux), `$HOME/Library/Android/sdk` (macOS), or `%LOCALAPPDATA%\Android\Sdk` (Windows).

- **Web probe:** Serves `dist/web` on `127.0.0.1` (random free port), opens it in headless Chromium, asserts that Lean Wasm boots and renders the `mobile` template test IDs (`mobile-home-title`, `mobile-tab-bar`, `mobile-capability-1`), and saves `<evidence>/artifacts/web-probe.png`.
- **Android probe:** Verifies native compiled Lean `.so` libraries inside the APK. Locally, pass `--device-cmd '<agent-device command>'` (never drives an emulator unasked); under `--ci`, uses `adb` + `uiautomator dump`.
- **Host matrix & honest gates:** Outputs `<evidence>/results.json` (`schema: "lakeport.consumer-canary/1"`) and `<evidence>/results.md`. Every cell is recorded as `passed`, `failed`, `blocked`, or `unsupported` with duration, command, log path, and artifact size/SHA-256. Targets a host cannot build are explicitly marked `unsupported` rather than skipped. The script exits non-zero if any cell is `failed`.

| Host | Web | Android | iOS | macOS | Linux | Windows |
|---|---|---|---|---|---|---|
| `linux-x64` (`ubuntu-24.04`) | supported | supported (native Lean) | unsupported (needs macOS) | unsupported (needs macOS) | supported | unsupported (needs Windows) |
| `darwin-arm64` (`macos-15`) | supported | supported (native Lean) | supported (Xcode) | supported (Xcode) | unsupported (needs Linux) | unsupported (needs Windows) |
| `darwin-x64` (`macos-13`) | supported | supported (native Lean) | supported (Xcode) | supported (Xcode) | unsupported (needs Linux) | unsupported (needs Windows) |
| `win32-x64` (`windows-2022`) | supported | supported (native Lean) | unsupported (needs macOS) | unsupported (needs macOS) | unsupported (needs Linux) | supported |

---

## See Also

- [CLI README](../packages/lakeport-cli/README.md) — Project configuration (`lakefile.toml`), plugin manifests, and developer toolchain overrides
- [WS1 Design & Interfaces](implementation/release-lifecycle-ws1.md) — Hermetic release pipeline, runtime bundle v3, and consumer canary contracts
- [Frontend-First Release Strategy](release-strategy.md) — Shared versioned contracts and capability negotiation
- [Architecture](architecture.md) — Core framework architecture and verification boundaries
