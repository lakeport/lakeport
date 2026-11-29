# lakeport-cli

`bin/lakeport` is the standalone **Lean 4.35.0** compiler, multi-target bundler, HMR dev server, and Stage 3b verifier for Lakeport projects (zero Python dependencies). Rebuild from source at any time via `./build.sh`.

```
lakeport check <project-dir> [--target web|android|ios|macos|linux|windows] [--no-precheck] [--diagnostics-json FILE] [--progress=text|json]
lakeport build <web|android|ios|macos|linux|windows> <project-dir> [--release] [--ssg|--spa] [--install-udid UDID] [--diagnostics-json FILE] [--progress=text|json]
lakeport prepare-native <project-dir> --target <android|ios|macos|linux|windows> [--diagnostics-json FILE] [--progress=text|json]
lakeport inspect-lpcss <file.lpcss>
lakeport dev <project-dir> [--port PORT] [--host HOST] [--no-mcp]
lakeport mcp [--project <dir>] [--url <http://.../_lakeport/mcp>]
lakeport serve <dist-dir> [--port PORT] [--host HOST]
lakeport doctor
lakeport verify-stage3b [--no-node] [--no-stage3] [--strict]
lakeport test [<project-dir> | --framework] [-k PATTERN] [--progress=text|json]
```

## Live Progress, Heartbeats & `--progress=json` (`lakeport.progress/1`)

Long-running CLI commands (`build` for all targets, `check`, `prepare-native`, and `test`) stream live progress so humans and coding agents know which phase is active without polling:

- **Phase start lines (`stdout`, flushed immediately):** printed when each phase begins, e.g. `▶ wasm:link (release) …`, alongside the existing `✓` phase summary lines at completion.
- **Periodic heartbeats (`stdout`, every 10 s by default):** printed while a long subprocess or batch runs (`lean`, `emcc`, `em++`, `wasm-opt`, `tailwindcss`, Android/iOS/desktop packagers, test runners), e.g. `… wasm:link 40s (em++ running)`. Configure the interval in milliseconds via `LAKEPORT_HEARTBEAT_MS` (default `10000`; `0` disables heartbeats; minimum `50`).
- **Completion line (`stdout`, last line):** every `build`, `check`, `prepare-native`, and `test` invocation ends with a flushed stdout line stating `ok` or `failed`, elapsed time, and the output/project path.
- **Structured NDJSON stream (`--progress=json` or `LAKEPORT_PROGRESS=json`):** emits one JSON object per line on `stderr` (keeping human text on `stdout` untouched) with schema ID `"lakeport.progress/1"`:

```json
{"v":1,"schema":"lakeport.progress/1","event":"phase_start","phase":"wasm:link","elapsed_ms":5120,"ts_ms":1795969006120,"detail":"release"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_start","phase":"wasm:link","elapsed_ms":5410,"ts_ms":1795969006410,"subprocess":"em++","detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"heartbeat","phase":"wasm:link","elapsed_ms":15410,"ts_ms":1795969016410,"subprocess":"em++","status":"running","phase_elapsed_ms":10290,"subprocess_elapsed_ms":10000,"detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"subprocess_end","phase":"wasm:link","elapsed_ms":304726,"ts_ms":1795969305726,"subprocess":"em++","ok":true,"exit_code":0,"ms":299316,"detail":"release lto"}
{"v":1,"schema":"lakeport.progress/1","event":"phase_end","phase":"wasm:link","elapsed_ms":315120,"ts_ms":1795969316120,"ok":true,"ms":310000,"detail":"2258550 B (release, cache 0/16)"}
{"v":1,"schema":"lakeport.progress/1","event":"done","phase":"done","elapsed_ms":341900,"ts_ms":1795969342900,"ok":true,"command":"build","target":"web","output_path":"/abs/path/dist/web","report_path":"/abs/path/.lakeport/build/web/build-manifest.json"}
```

Event types: `phase_start`, `phase_end` (`ok`, `ms`), `heartbeat` (`subprocess`, `status`, `phase_elapsed_ms`, `subprocess_elapsed_ms`), `subprocess_start` (`subprocess`), `subprocess_end` (`subprocess`, `ok`, `exit_code`, `ms`), `diagnostic` (`severity`, `file`, `line`, `col`, `code`, `message`), and `done` (`ok`, `command`, `target`, `output_path`, `report_path`, optional `error`). `phase_start` and `phase_end` are balanced on both success and failure. See `docs/cookbook/build-progress.md` for full details and agent recipes.

## Windows source build

Use Lean 4.35 and a standalone Clang on PATH. From the repository root,
prepare the MinGW headers and static zlib in a local build directory, then
build the Windows CLI in the same PowerShell session:

```powershell
./scripts/release/windows-cli-deps.ps1 -OutDir "$env:LOCALAPPDATA/lakeport/tasks/cli-deps"
./packages/lakeport-cli/build.ps1
```

`ZLIB_INCLUDE_DIR` and `ZLIB_LIB_DIR` can also point to an existing MinGW UCRT
installation with `libz.a`.

## Project model (Doc 135)

A project is a stock Lake package: a `lakefile.toml` and an optional `lake-manifest.json`. The `[lakeport]` table holds the Lakeport settings, and Lake ignores it.

- `[lakeport]` keys: `entry`, `app`, `css`, `bundleId`, `hostEpoch`, `nodeCapacity`, `outDir`
- `[lakeport.web]` keys: `title`, `description`, `themeColor`, `loading`, `failure`, `caps`, `commandAck`
- `[lakeport.android]` keys: `applicationId`, `title`, `minSdk`, `targetSdk`, `versionCode`, `versionName`
- `[lakeport.ios]` keys: `bundleId`, `title`, `minIos`, `archs`
- `[lakeport.desktop]` keys: `bundleId`, `title`, `width`, `height`

Packages & modules:
- `[[require]] path = "../pkg"` packages are resolved recursively. Their `.lp` and `.css` compile identically to the app's own.
- The Lakeport SDK (`packages/lakeport-style`) is added implicitly.
- `X.web.lp`, `X.android.lp`, `X.ios.lp`, and `X.desktop.lp` override `X.lp` for their target (`macos` and `linux` normalize to `desktop`).

## Plugin packages

A consumed dependency may declare `[lakeport.plugin]` in `lakefile.toml`. Use `[[require]] path = "../plugin"` or `name = "@lakeport/on-device-ai"`. Scoped packages resolve offline from the application's `lakeport_modules/@lakeport/<slug>` first, then bundled `packages/lakeport-plugin-<slug>` or `packages/<slug>`. Discovery follows the actual dependency graph in deterministic dependency order. Shared diamond dependencies register once; distinct packages declaring the same plugin ID fail with both manifest paths.

The manifest requires a nonempty `id` and supports these optional fields:

| Target | Sources and registration | Link configuration |
|---|---|---|
| Web | `webModule` (relative ES module path) | Module's directory is copied as a public resource tree, preserving sibling/subdirectory imports and assets. |
| Android | `androidJava` (files or Java source directories), `androidClasses` (fully qualified classes) | `androidPermissions` |
| iOS | `iosSwift` (files), `iosRegisterExprs` (Swift registration statements) | `iosFrameworks` |
| macOS | `macosSwift` (files), `macosRegisterExprs` (Swift registration statements) | `macosFrameworks` |
| Linux | `linuxC` (files), `linuxInitSymbols` (zero-argument C registration functions) | `linuxLibs` (linker arguments) |
| Windows | `windowsCpp` (C/C++ files), `windowsInitSymbols` (C-linkage registration functions) | `windowsLibs` (linker arguments) |

Source paths are relative to the declaring package; parent traversal and absolute/drive paths are rejected. Web staging rejects symlinks and removes stale plugin resources. Treat the web module's parent directory as public: all its ordinary files are published, excluding build/dependency directories. Keep relative imports/assets within that directory; imports above it and bare npm specifiers require a separately bundled module. Apple Swift and Windows C/C++ sources are staged individually, so accompanying headers/resources are not automatically copied. Linux C sources compile from the package with its root as an include directory. Framework names may use `weak:FoundationModels` for weak Apple framework linkage.

Android plugins compile with the host Java sources and are registered from `lakeport-app.json`. Apple and desktop manifests generate registration entry points consumed by their platform registries. The macOS CLI invokes the full AppKit host builder and fails on build errors; it has no preview-host fallback. Its current Swift build uses `-Onone`, including when `--release` is requested; the receipt records both facts.

External Android AAR/Maven artifacts, Kotlin/Gradle dependency resolution, Swift Package Manager dependencies, external Apple framework bundles and native resource bundles are not installed or linked by this manifest. Supplying those APIs in source will require extending the build integration. Plugin registration expressions, native source, platform SDKs, host glue and compilers are trusted executable inputs; Lean proofs of core decisions do not prove plugin code or OS behavior.

## Lean 4.35 Architecture (`src/` & `c/cli_ffi.c`)

| Module | Role |
|---|---|
| `src/LakeportCli/Ffi.lean` + `c/cli_ffi.c` | C11 FFI: embedded FIPS-180-4 SHA-256, `flock`-wrapped `fork`/`execve` process runner with sanitized environment, monotonic clocks, and non-blocking IPv4 TCP/SSE/HTTP client & server primitives. |
| `src/LakeportCli/Toml.lean` & `Project.lean` | Pure Lean TOML parser, `[lakeport.*]` schema validator, recursive Lake dependency discovery, and variant resolution. |
| `src/LakeportCli/LpTsx.lean` | `.lp` → `.lean` compiler with Lean-aware lexer, TSX expression lowering to `LakeportStyle`, line-count preservation, and `<Module>.lean.map.json` diagnostic translation. |
| `src/LakeportCli/CssParser.lean`, `Utilities.lean`, `LpCss.lean` | Standard CSS + `@keyframes` + `calc()` + `@layer` (Cascade 5) + `@media` + Tailwind-compatible utility generator + byte-exact `.lpcss` v1 encoder/decoder/verifier. |
| `src/LakeportCli/WasmNatLit.lean` | Pure Lean `wasm32` `[2^31, 2^63)` `Nat` literal persistence lowerer, byte-exact inverse self-auditor, and Stage 3b 840-file manifest verifier. |
| `src/LakeportCli/Build.lean` | Unified check/web/native pipeline with stamp-cached Lean `-j1` and `emcc` compilation, Stage 3b + P2-1 symbol audits, and `dist/<target>` staging. |
| `src/LakeportCli/ApkPackager.lean`, `ApiCheck.lean`, `IosPackager.lean`, `DesktopPackager.lean` | Multi-target native packagers for Android APK (NDK r27c + `aapt2` + `d8` + `apksigner` + API 26 DEX/ELF gate), iOS Simulator `.app` (remote macOS/Xcode builder), macOS `.app`, and Linux GTK4+Cairo desktop binaries. |
| `src/LakeportCli/DevServer.lean` | `lakeport serve` & `lakeport dev`: HTTP/1.1 static + SPA fallback server with `/__lakeport_hmr` SSE and built-in `/_lakeport/mcp` Streamable HTTP MCP endpoint. |
| `src/LakeportCli/Mcp/*.lean` & `Mcp.lean` | Two-tier MCP stack (`/_lakeport/mcp` live dev server endpoint + `lakeport mcp` thin stdio gateway, active server registry, offline docs indexer, and formal proof/trust inventory). |
| `src/LakeportCli/VerifyStage3b.lean`, `TestCompiler.lean` & `TestMcp.lean` | Pure Lean Stage 3b 7-gate verifier and compiler/HMR/effects/MCP end-to-end test suite. |

## Generic Web Runtime (`web-runtime/`)

| File | Role |
|---|---|
| `runtime-abi.mjs`, `canonical-codec.mjs`, `wire2.mjs`, `view-mirror.mjs`, `element.mjs` | Per-instance `lp_*` ABI adapter and owned projections from the canonical shared C codec/mirror. No independent JavaScript wire parser. |
| Shared C style/effect projection | Validated style patches and length-delimited effect data are projected by the canonical C adapter. Router, disabled, SVG, image, native props and FLIP are typed element properties. |
| `dom-renderer.mjs` | DOM renderer driven strictly from Reply2 ops + LPST metadata, HTML5 + touch/pen drag-and-drop, inputs, hotkeys, and FLIP layout transitions. |
| `boot.mjs` | Generic per-instance session with Persistent-Session HMR (`hotSwapCss`, `hotSwapWasm` with deterministic `actionLog` replay and fail-closed fallback) and Standardized Typed Host Effects (`fetch`, `kv.*`, `clipboard.writeText`, `timer.sleep`, `nav.*`, `download.blob`). |

## Tests

- `packages/lakeport-cli/bin/lakeport test` — runs the pure Lean compiler, `.lpcss` keyframes/calc, native manifest, HMR, and Stage 3b test suite.
- `node --test packages/lakeport-cli/tests/hmr_effects.test.mjs` — runs the Node unit tests for Persistent-Session HMR and Typed Host Effects.

- `lakeport test -k plugin` — package parsing/discovery, duplicate-ID rejection, actual staged ESM relative imports/assets and the transport/media/plugin runtime suite.
- `tests/native_plugin_packaging.sh linux` — builds a real app consuming the fixture and on-device-AI plugin packages, launches the full host headlessly, verifies registration, then requires a deliberate plugin compile failure to fail packaging.
- `tests/native_plugin_packaging.sh macos` — builds through the CLI and linked Xcode environment, launches the resulting full AppKit app headlessly, and verifies generated registration executed. These opt-in integration checks require the configured native toolchains; artifacts remain under the disk-backed task directory for inspection.

### Portable current toolchain configuration

`lakeport doctor` validates current Lean/runtime binary hashes and configured base
archives. `verify-stage3b` is historical replay and alone enforces the historical
Stage 3b source/document pins. Editing governance documents does not invalidate
current builds. Build manifests continue to hash actual source inputs.

Repository discovery uses `LAKEPORT_REPO`, then executable ancestors, then working
directory ancestors. Local deployment data is read once into `Toolchain.Config`
from `LAKEPORT_TOOLCHAIN_CONFIG` or `<repo>/.lakeport/toolchain.json` (ignored).
There are no compiled workstation paths. Configure these JSON string fields:
`leanTcDir`, `emsdkDir`, `webrtDir`, `oleanBaseSource`, `closureArchive`,
`stdArchive`, `emCacheSource` (a prepared Emscripten cache). The `sha256` object maps absolute archive paths to expected SHA256
values from trusted release manifests; missing hashes and changed bytes fail.
Lean additionally supports `LAKEPORT_LEAN_TC`, or `lean --print-prefix` on PATH.
Emscripten supports `EMSDK`, `LAKEPORT_EMSDK_DIR`, or `emcc` on PATH.
Resource overrides are `LAKEPORT_WEBRT_DIR`, `LAKEPORT_OLEAN_BASE_SOURCE`,
`LAKEPORT_CLOSURE_ARCHIVE`, and `LAKEPORT_STD_ARCHIVE`; update the trusted manifest
when relocating archives. Historical replay cache locations are optional JSON
fields `s3TaskCache`, `s3bTaskCache`, `stage2AttemptDir`, `closureReleaseDir`.

Caches use `XDG_CACHE_HOME` or `$HOME/.cache`. `LAKEPORT_TASK_DIR` controls command
artifacts; `LAKEPORT_CLI_BUILD_DIR` and `LAKEPORT_CLI_TMPDIR` control CLI compilation.
Compile locks retain their existing identities. Android SDK discovery uses
`ANDROID_HOME`/`ANDROID_SDK_ROOT` and user cache/home locations; external closure
archives can use `LAKEPORT_ANDROID_CLOSURE_DIR/<abi>`. Apple packaging requires
an explicit nonempty `LAKEPORT_APPLE_REMOTE`; Apple execution remains deferred.
Native dependency manifests still require exact file hashes; no fixture fallback
is enabled. Run portable validation with a disk-backed `TMPDIR`:
`python3 packages/lakeport-cli/tests/portable-toolchain.py`.
