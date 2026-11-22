# Lakeport Completion Register and Next-Tranche Plan

**Date:** 2026-11-22
**Pinned Source Audit Baseline SHA:** `850eee9506a25189d43d5612b544fc4492fbc21b` (`Fetch Windows dependencies from the MSYS2 package repository`)
**Audit Scope:** Read-only source and hosted CI audit pinned to `850eee9506a25189d43d5612b544fc4492fbc21b` (observed 2026-11-22; does not assume the moving `main` / `origin/main` branch remains identical after this snapshot). Zero runtime, Apple, CLI, workflow, or brand source edits are included in this documentation register.
**Authority Context:** [AGENTS.md](../../AGENTS.md), [docs/architecture.md](../architecture.md), [docs/implementation-roadmap.md](../implementation-roadmap.md), [docs/research/08-decisions-and-counsel.md](../research/08-decisions-and-counsel.md), [docs/release-strategy.md](../release-strategy.md), and [214 — Pre-release unfreeze](214-pre-release-unfreeze-plan.md).

---

## 1. Evidence, Proof Taxonomy & Measurement Policy

Claims across Lakeport documentation must never conflate compile checks, sanitizers, or empirical test runs with Lean kernel proofs. Furthermore, proof classification is **strictly per exact theorem, referenced Lean definitions, and compiled target artifact closure** — never a blanket label over an entire package (such as `lakeport-core`, `lakeport-session`, or `lakeport-signals`).

| Label | Meaning (Per Exact Theorem / Artifact Linkage) | What it does **not** prove |
|---|---|---|
| **Kernel-Proved (Executed Definition)** | Lean 4 kernel-checked `theorem` (zero `sorry`, audited standard axiom closure) whose exact statement refers directly to Lean definitions compiled into the named target artifact closure (verified by build/closure receipt). | C/C++/Swift/Java/JS host glue, Emscripten/Clang/LLVM codegen, OS/driver behavior, or wall-clock timing. |
| **Kernel-Proved (Model / Reference)** | Lean 4 kernel-checked `theorem` over a standalone specification or reference definition not directly executed in the named target artifact. | Does **not** transfer to an executed Lean implementation without a formal **refinement theorem** connecting the exact reference and executed definitions, and does **not** prove C/Wasm/native host conformance. |
| **Differential / Empirical Correspondence** | Observed output/trace equality across finite tested inputs (e.g., native vs Wasm corpus, incremental vs full-rebuild C11 frame oracle, or Chrome pixel MAE comparisons). | **Not a refinement theorem.** Provides falsification and empirical correspondence only over the exercised inputs, toolchain, and host build. |
| **Runtime / Sanitizer-Verified** | Executed binary/VM/browser/device test run (plain or ASan/UBSan/LSan/TSan) with observed pass output. | Universal correctness or formal theorem status. |
| **Compile / Link-Verified** | Source compiled/linked (`emcc`, `clang`, `msvc`, `javac`/`d8`, `swift build`, `xcodebuild`) with zero errors. | Runtime correctness, interactive behavior, or ABI fidelity. |
| **Unrun / Blocked / Unknown** | Not executed on pinned baseline `850eee95`, blocked on external runner/device hub, or missing measurement. | Never counted as passed; absence of failure is not completion. |

> **Refinement theorem vs. differential receipt:** A **refinement theorem** is a Lean kernel-checked theorem relating an exact model/reference definition to an exact executed Lean definition (for example, `lakeport-memo` recursive evaluator refinement theorems relating optimized memo evaluation to the `lakeport-signals` reference semantics inside the compiled closure). A **differential receipt** records empirical agreement over finite test cases or compiled targets; it is valuable falsification evidence, **never** a substitute for a refinement theorem.

### Measurement, Budget & Operational Guard Policy

- **Adopted operational guards (host safety, always enforced):** Check `free -h` and `df -h` before work; do not launch heavy builds when `MemAvailable < 16 GiB`; cap compiler parallelism at `<= 4` jobs (no unbounded `lake -j`); store all build/scratch/TMPDIR artifacts on disk under `/home/ubuntu/.cache/lakeport/tasks`, never `/dev/shm`.
- **No unadopted numerical product budgets or wall-clock proof claims:** Per [docs/architecture.md](../architecture.md) and [docs/research/08-decisions-and-counsel.md](../research/08-decisions-and-counsel.md), numerical timings, speedups, RSS ceilings, and CI durations are **unmeasured exploratory hypotheses or rough planning estimates**, not adopted user requirements. Gates below require **reproducible baseline capture (raw samples + p50/p95) and non-regression checks** rather than invented numeric targets. Lean theorems over executed code prove semantic, structural, or logical work-count properties — **never wall-clock time**.

### Repository Lean Theorem & Runtime-Closure Inventory (Static Source Scan at `850eee95`)

1. **Compiled runtime closure (`tools/build-runtime-closure.py` roots `LakeportWeb.Entry2.Root` + `LakeportStyle`):** Static import-graph traversal at `850eee95` yields **219 transitive Lean modules** containing **2,043 `theorem` declarations** across 12 packages (`lakeport-web`: 803 across 108 modules; `lakeport-host`: 543 across 23 modules; `lakeport-app`: 149 across 13 modules; `lakeport-memo`: 96 across 18 modules; `lakeport-data-codec`: 84 across 7 modules; `lakeport-signals`: 83 across 10 modules; `lakeport-style`: 78 across 9 modules; `lakeport-core`: 57 across 6 modules; `lakeport-producer`: 50 across 3 modules; `lakeport-command-bytes`: 40 across 5 modules; `lakeport-app-memo`: 35 across 15 modules; `lakeport-codec`: 25 across 2 modules). Whether any individual theorem in these 219 modules is *Executed Definition* or *Model / Reference* depends on the exact definitions named in its statement and its target artifact linkage — not the package directory name.
2. **Full repository static scan (`packages/**/*.lean`, excluding `.lake`/`.lakeport`):** **6,536 `theorem` declarations** across 28 Lean packages (`lakeport-session`: 3,581; `lakeport-web`: 1,043; `lakeport-host`: 580; `lakeport-app`: 170; `lakeport-style`: 113; `lakeport-signals`: 99; `lakeport-memo`: 96; `lakeport-data-codec`: 84; `lakeport-virtual`: 78; `lakeport-effects`: 68; `lakeport-json`: 59; `lakeport-core`: 57; `lakeport-producer`: 50; `lakeport-primitives`: 41; `lakeport-command-bytes`: 40; `lakeport-xml`: 40; `lakeport-app-memo`: 35; `lakeport-router`: 35; `lakeport-plugin-transport`: 34; `lakeport-codec`: 29; `lakeport-plugin-media-device`: 22; `lakeport-plugin-storage`: 21; `lakeport-plugin-device-platform`: 17; `lakeport-context`: 14; `lakeport-plugin-on-device-ai`: 14; `lakeport-desktop`: 4; `lakeport-view`: 4; `lakeport-context-display`: 2). Every occurrence of `sorry` in `packages/` is a comment (`0 sorry`), string/JSON key, or negative test fixture (`packages/lakeport-context/prefreeze/Fixture.lean:28`, `packages/lakeport-cli/src/LakeportCli/TestMcp.lean:125`). **No Lean proof builds or axiom replays were executed during this doc-only pass**; kernel replay and per-theorem definition/artifact linkage auditing at `850eee95` remain a separate verification gate.

### Hosted CI Run `45060041817` (Verified Against Pinned `850eee95` `.github/workflows/ci.yml`)

- **Workflow:** `Lakeport CI` (`.github/workflows/ci.yml`) at pinned baseline `850eee9506a25189d43d5612b544fc4492fbc21b`
- **Timestamps / Conclusion:** `2026-11-22T19:18:55Z` – `2026-11-22T19:28:34Z`, `completed / success` (`https://github.com/lakeport/lakeport/actions/runs/45060041817`)
- **Jobs Passed (5/5) — exact commands in `850eee95:.github/workflows/ci.yml`:**
  1. `Scripts & npm Manifests` (`ubuntu-24.04`, `.github/workflows/ci.yml:17-59`) — runs `bash -n` on 6 shell scripts (`packages/lakeport-cli/build.sh`, `scripts/install.sh`, `scripts/release/package-cli.sh`, `tools/lean-verify/build.sh`, `packages/lakeport-context/build.sh`, `packages/lakeport-context/check.sh`) and an **inline `node -e`** JSON parse + `name`/`version` presence check over 10 `package.json` manifests (no `node --check`, and no external manifest checker script).
  2. `C FFI & Native Motion ASan/UBSan` (`ubuntu-24.04`, `.github/workflows/ci.yml:61-79`) — **compile-only check** of `packages/lakeport-cli/c/cli_ffi.c` (`cc -std=c11 -O1 -g -Wall -Wextra -fsanitize=address,undefined -I"$TC/include" -c packages/lakeport-cli/c/cli_ffi.c -o /tmp/cli_ffi_asan.o`, then `rm -f /tmp/cli_ffi_asan.o`); **does not build or run `lakeport-native-motion` or execute any sanitizer binary**.
  3. `CLI, LSP, Lean Verifier & Router` (`ubuntu-24.04`, `.github/workflows/ci.yml:81-145`) — builds `lakeport` CLI (`bash packages/lakeport-cli/build.sh`) and runs `--version` (L99–102); checks `packages/lakeport-cli/lp-tsx-schema.json` against `lakeport --dump-tsx-schema` via inline `node -e` (L104–116); builds `--olean-only --root LakeportStyle` SDK via `tools/build-runtime-closure.py` (L118–122); runs `npm ci --ignore-scripts --no-audit --no-fund && npm run build && npm test` in `tools/lakeport-lsp` (L124–130); builds and self-tests `tools/lean-verify` (`bash tools/lean-verify/build.sh`, `verify-packages --self-test`, L132–135); runs `lake -d packages/lakeport-router build` (L137–139); and runs only 3 offline-safe CLI framework filters (`lakeport test --framework -k tsx.`, `lpcss`, `native_inputs`, L141–145).
  4. `Cross-Platform CLI Build (darwin-arm64)` (`macos-15`, `.github/workflows/ci.yml:147-187`) — installs Lean `4.35.0` via `elan` (L164–170), builds `lakeport` (`bash packages/lakeport-cli/build.sh`), and checks `--version` only (L182–187).
  5. `Cross-Platform CLI Build (win32-x64)` (`windows-2022`, `.github/workflows/ci.yml:147-200`) — installs Lean `4.35.0` via `elan-init.ps1` (L172–180), fetches MSYS2 MinGW headers and static zlib (`./scripts/release/windows-cli-deps.ps1`, L189–192), runs `packages/lakeport-cli/build.ps1`, and checks `lakeport.exe --version` only (L194–200).
- **What `45060041817` does NOT cover:** No Android job; no native C11 CSS/layout/OOM tests; no Linux GTK4/Xvfb tests; no Windows Win32/D2D host build or run; no macOS/iOS SwiftPM or Xcode host build or run; no Web Wasm/Node/browser/HMR tests; no `wasm.split_multi_chunk_binaryen`, `pipeline.*`, or MCP tests; no docs hygiene check; and no full Lean package proof replay (`lakeport-session`, `lakeport-web`, `lakeport-host`, etc.).

---

## 2. Executive Host Matrix (Baseline `850eee95`, 2026-11-22)

No platform family has a production release gate pass. Claims below reflect only what is substantiated by inspected source and dated receipts at `850eee95`:

| Platform | Runtime / Host Engine | Input & A11y | HMR (Input & Effects) | Plugins / Capabilities | Packaging & Signing |
|---|---|---|---|---|---|
| **Web** | Runtime/Sanitizer-Verified (C ABI5/Wasm/Node; Vite pipeline & Tailwind v4 CLI e2e; 1,600-mount heap test) | Runtime-Verified (DOM/pre-hydration/forms/ARIA in Node/Chromium) | Runtime-Verified (`deferOnComposition`, `cancel-and-rebind`, keyed focus/scroll; refuses unmigrated drafts) | Partial (`localStorage` fails closed; SQLite Wasm absent; browser-only permissions) | SPA/SSG dist + gzip/brotli; no signed/CDN rollback workflow |
| **Linux** | Runtime/Sanitizer-Verified (GTK4/Cairo/Pango, ABI5 CSS M1–M9f, 546 layout OOM checks, Xvfb) | Runtime/Sanitizer-Verified (`native_controls_input_test` plain + ASan/UBSan/LSan; AT-SPI focus sync) | Runtime-Verified (`dev_hmr.inc`: IME defer, keyed state, effect cancel, `dlclose`; refuses `<native-view>` & active drafts) | Partial (headless D-Bus `libsecret`/Polkit/GeoClue2/haptics unavailable; `on-device-ai` returns `UNSUPPORTED_PLATFORM`) | Unpackaged ELF binary; no `.deb`/`.rpm`/AppImage/Flatpak signing or upgrade |
| **Windows** | Compile-Verified (MSVC `lpcss_native.c` + Win32/D2D host M9f; CI builds `lakeport.exe --version`) | **Unrun** (Win32 IME/clipboard/UIA `WM_GETOBJECT`/D2D caret compiled; interactive runtime unrun) | Compile-Verified (`windows/dev_hmr.inc` mirrors Linux; interactive Win32 HMR **Unrun**) | Partial (CredMan fails under SSH S4U `ERROR_NO_SUCH_LOGON_SESSION`; `on-device-ai` returns `UNSUPPORTED_PLATFORM`) | Unsigned `.exe`; no Authenticode/MSIX/NSIS installer or upgrade |
| **Android** | Runtime/JNI-Verified (2,024 host checks, API 24 DEX, x86_64 emulator smoke) | Compile/JNI-Verified (`EditText` composing-span guard, autofill, `AccessibilityDelegate`; scroll a11y count gap; arm64 device **Unrun**) | Partial (x86_64 single-PID live reload ran; effect cancel/rebind, native-view/IME handoff, CSS widget rollback, module unload, arm64 device open) | Compile/DEX-Verified only (no physical-device biometrics/GPS/camera/push/haptics runs; no ML Kit GenAI adapter) | Debug-key `v2+v3` APK only (`ApkPackager.lean:1154-1194, 1357`); no release keystore or AAB |
| **iOS** | Compile/Install-Verified (arm64/x86_64 Sim Swift 6 `-warnings-as-errors`, ABI5 CG/UIKit hybrid) | **Blocked / Unrun post-fix** (Bugs 1–3 fixed & reinstalled on `iPhone 17e`, post-fix touch/VoiceOver/screenshot blocked by remote device hub) | Partial (`NativeRuntimeSession.swift`: `reconcileEffects`, `onCompositionEnd`, `NativeInteractiveStateHost`; refuses `<native-view>`; live device HMR **Unrun**) | Compile-Verified only (OS-availability guarded Apple Intelligence/device plugins; physical device **Unrun**) | Ad-hoc `codesign --sign -` only (`IosPackager.lean:607-610`); no provisioning profile/IPA/TestFlight |
| **macOS** | Build/Live-Verified (`mac-hybrid-verify` on `macos-vm`, Swift 6 `-warnings-as-errors`, ABI5 CG/AppKit) | Build/Live-Verified (`NSTextField`/`NSTextView`/`NSButton`/`<native-view>`/`NSAccessibility` live round-trip on `macos-vm`) | Partial (shares `NativeRuntimeSession.swift`; live AppKit multi-gen HMR & `<native-view>` handoff **Unrun**) | Partial (shares Apple Swift plugins; physical Apple Intelligence/hardware sensor runs **Unrun**) | Ad-hoc `codesign --sign -` only (`DesktopPackager.lean:648-651`); no Developer ID/notarization/DMG |

---

## 3. Detailed Completion Register (All 10 Audit Areas)

### Area 1: Compiler / Cache Correctness and Timings

- **Source Evidence:**
  - Transitive Lean cache v3 (`lakeport-lean-stamp/3`, `lakeport-lean-cache/3`): `packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean:850-931` (tracks `dependency_build_keys`, `runtime_base_sha256`, split companions `.olean.server`, `.olean.private`, `.ir`, `.ir.sig`; verified by `transitive_ownership_cache_test.py` in [doc 253](253-transitive-native-cache-identity.md)).
  - Hardcoded parallel job counts ignoring host memory/job budgets: `packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean:722` (`private def leanWaveParallelism : Nat := 8`) and `packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean:20` (`def objCacheParallelism : Nat := 8`).
  - Wasm L1/L2 object cache, warm Emscripten cache seeding, and link-time `Init`/`Std`/`Closure` initializer tree-shaker: `packages/lakeport-cli/src/LakeportCli/WasmCache.lean:107-136` (`ensureWarmEmCache`), `289-537` (`compileObjectsFast`, default `parallelism := 8`), `657-878` (`computeTreeshakePlan`, `buildWasmInitTreeshake` using `llvm-nm -g -P` BFS with no formal proof of completeness against indirect/weak/reflection calls).
  - Phase timings and Tailwind v4 content-addressed cache (`.lakeport/cache/tailwind/`): `packages/lakeport-cli/src/LakeportCli/Build/Common.lean:130`, [doc 262](262-vite-pipeline-tailwind-v4.md).
  - Asymmetric MCP dev startup timeout: `packages/lakeport-cli/src/LakeportCli/TestMcp.lean:548-553` adapts `devReadyTimeoutMs` (`240000` warm / `900000` cold), while `TestMcp.lean:772` (`noMcpChild`) hardcodes `240000`.
- **Status per Host:**
  - **Web:** Runtime-Verified (L1/L2 `.o` cache, Lean cache v3, Tailwind cache, tree-shaker active in `WebBuild.lean:615, 641`). Cold/warm timing matrix and tree-shaker soundness edge cases open.
  - **Linux / macOS / Windows / Android / iOS:** Lean cache v3 shared across all targets; native C/C++ object caching and per-phase timing budgets across non-web packagers remain uneven/unmeasured; `leanWaveParallelism := 8` and `objCacheParallelism := 8` can overshoot 4-job / 16 GiB RAM limits on constrained builders.
- **Smallest Next Implementation Tranche:**
  1. Add a shared `LAKEPORT_JOBS` / bounded-concurrency helper in `Build/Common.lean` (default capped by `min(4, cpuCount)` or memory-aware clamp) wired into `LeanCompile.lean:722`, `WebBuild.lean:20`, and `WasmCache.lean:289`.
  2. Fix `TestMcp.lean:772` to reuse `devReadyTimeoutMs`.
  3. Add a differential test comparing `LAKEPORT_NO_INIT_TREESHAKE=1` vs default tree-shaken Wasm behavior across `examples/lakeport-chat` and plugin-heavy apps.
- **Dependencies:** None (self-contained inside `packages/lakeport-cli`).
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof:* Prove pure `computeDagWaves` (`LeanCompile.lean:705`) preserves topological dependency ordering and covers all input modules with zero duplicates; prove cache-key canonical serialization injectivity over the executed stamp struct.
  - *Executed Lean proof:* Prove pure `computeTreeshakePlan` (`WasmCache.lean:657-811`) retains every initializer transitively reachable from root symbols in the parsed `nm` graph (binding to actual `llvm-nm` output remains empirical).
- **Measurable Gates:**
  - `lakeport test --filter cache` + `transitive_ownership_cache_test.py` + tree-shaker differential pass (empirical correspondence: identical ABI5 outputs with/without `LAKEPORT_NO_INIT_TREESHAKE=1`; not a formal refinement proof).
  - Reproducible cold vs warm `phaseTimings` (p50/p95 across repeated runs) and peak RSS baseline JSON recorded under `LAKEPORT_JOBS <= 4` and the adopted `MemAvailable >= 16 GiB` host headroom guard, establishing a non-regression baseline (no unadopted RSS ceiling or wall-clock proof claim).
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low–Medium (RAM: ~3–6 GiB; Disk: ~1–2 GiB under `/home/ubuntu/.cache/lakeport/tasks`; CPU: `<= 4` jobs; Wall time: ~5–15 min; Host: local Linux VM).

---

### Area 2: Rendering / CSS Consumption and Optimizations

- **Source Evidence:**
  - Shared C11 ABI5 CSS/layout/frame engine: `packages/lakeport-desktop/linux/lpcss_native.c` (30,228 LOC; mirrored for Apple SwiftPM at `packages/lakeport-ios/Sources/CLakeportLP2/shared/lpcss_native.c`), `packages/lakeport-desktop/linux/layout_native.c` (14,333 LOC), `packages/lakeport-host/native/native_style_engine.c` (2,510 LOC).
  - Full-document rebuild on every frame/interaction: `packages/lakeport-host/native/native_style_engine.c:2320-2465` (`lp_native_frame_build` unconditionally calls `lp_mirror_clone` at L2353 and full-tree `lp_styled_doc_build_checked_ex` at L2392/2405/2423/2460 — up to multiple times for transitions/view-transitions — with **zero** cross-frame dirty-subtree, selector-bloom, or damage-rect tracking).
  - Intra-frame intrinsic measurement caches exist in `layout_native.c` (`min_content_cache`, `max_content_cache`, `LP_LAYOUT_CACHE_SLOTS`), and Pango 0.25px width-bucket measurement LRU exists in `lakeport_linux_host.c:1988-1992`, but every scroll/hover/keystroke on native hosts triggers full `host_layout` (`lakeport_linux_host.c:2272, 2360, 2366, 2380`) or `relayoutInteraction()` (`NativeRuntimeSession.swift:679-705`).
  - Tailwind v4.3.5 coverage (284/284 non-custom properties through M9f) and remaining paint/browser parity items are tracked in [doc 258](258-css-native-pathway.md) and [doc 225](225-native-declaration-admission-audit.md) / [doc 232](232-native-isolated-rule-diagnostics.md).
- **Status per Host:**
  - **Web:** Native browser CSS/DOM engine (Runtime-Verified); Tailwind v4 Vite pipeline verified in [doc 262](262-vite-pipeline-tailwind-v4.md).
  - **Linux:** Runtime/Sanitizer-Verified through M9f (546 layout OOM checks, Chrome pixel comparisons — empirical, not Lean-proved); full-frame repaint/relayout optimization unimplemented.
  - **macOS:** Build/Live-Verified (CoreGraphics ABI5 M9f paint via `NativeCoreGraphicsFrame.swift`); no incremental dirty-rect/subtree cache.
  - **iOS:** Compile/Install-Verified (shares CG ABI5 painter); post-fix visual parity on `iPhone 17e` blocked by device hub.
  - **Android:** Compile/JNI-Verified (`NativePaintStyle.java` + C11 ABI5); full M9f visual parity on real device unrun.
  - **Windows:** Compile-Verified (`render_d2d.cpp` + C11 ABI5 M9f); real D2D visual render parity **Unrun**.
- **Smallest Next Implementation Tranche:**
  1. Instrument `lp_native_frame_build` (`native_style_engine.c:2320`) with per-stage microsecond counters (mirror clone, cascade, layout, animation/transition sampling) and capture a reproducible p50/p95 baseline on a 500-node scrolling/typing fixture.
  2. Implement a scroll-only / hover-only fast path that reuses unchanged `LpComputedStyle` entries when `sheet` and DOM structure are unchanged, bounded by an exact differential oracle against full rebuild (empirical correspondence, not a formal refinement proof).
- **Dependencies:** Area 9 (running native C11 CSS/layout tests in CI prevents regressions).
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof:* Prove CSS IR / stylesheet compiler lowering invariants in `lakeport-style` and `lakeport-cli` (`LpCss`) over executed Lean IR encoders (round-trip / bounded-size / deterministic rule order).
  - *Differential / empirical (not a refinement theorem):* C11 cascade/layout/paint incremental equivalence against full-rebuild oracle + Chrome headless pixel diff + ASan/UBSan/OOM fault injection.
- **Measurable Gates:**
  - Byte-for-byte identical `LpNativeFrame` geometry/visual output between incremental and full-rebuild modes across the full M1–M9f suite + 546 OOM fault checks under ASan/UBSan/LSan.
  - Reproducible p50/p95 frame-build baseline recorded on scroll-only and hover-only updates (500-node tree), with measurable p50/p95 reduction over baseline and zero regression on full-rebuild fallback (any multi-x speedup factor is an unadopted exploratory hypothesis until measured, not a requirement; no wall-clock proof claim).
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Medium (RAM: ~2–4 GiB; Disk: `< 500 MiB`; CPU: `<= 4` jobs; Wall time: ~10–20 min per C11 + sanitizer run; Host: local Linux VM; D2D/CG visual checks require Windows/macOS runners).

---

### Area 3: Threading

- **Source Evidence:**
  - Core C runtime synchronization & quarantine: `packages/lakeport-web/host/lakeport_runtime.c:18-67`, `176-185`, `651-1148` (`g_registry_lock`, `g_module_lock`, `g_module_cond`, per-instance `s->lock`, ref-counted `lp_acquire`/`lp_unpin`, `lp_abandon_locked`). Tested by 8-pthread ASan/UBSan/LSan stress test `packages/lakeport-web/tests-instance/thread_and_quarantine.c`.
  - **Three concrete threading defects / gaps verified in `lakeport_runtime.c`:**
    1. **MSVC non-atomic `lp_atomic_int` (`lakeport_runtime.c:58-67`):** Under `_MSC_VER`, `lp_atomic_int` degrades to `volatile int` with plain loads/stores (`return *p;`, `*p = v;`) instead of `Interlocked*` / `<stdatomic.h>` (C11 atomics on MSVC `/std:c11` or `InterlockedCompareExchange` / `MemoryBarrier`).
    2. **Unpinned / unlocked `lookup()` in `web_codec_runtime.inc` (`lakeport_runtime.c:176-185`, `packages/lakeport-web/host/web_codec_runtime.inc:18, 24`):** All `lp_web_*` entrypoints (`lakeport_runtime.c:990-1037`) properly use `lp_acquire` + `s->lock` + `lp_unpin`, **but** `web_codec_runtime.inc` (`lp_codec_*`) calls `lookup(h)` without pinning `s` or locking `s->lock` — safe only on single-threaded Wasm, unsafe if `LP_WEB_HOST` is ever exercised concurrently with `lp_release` in native builds.
    3. **Emscripten no-op locks (`lakeport_runtime.c:18-28`):** All mutexes/condvars compile to no-ops under `__EMSCRIPTEN__`, restricting Wasm builds strictly to single-threaded main-thread execution (incompatible with Wasm pthreads / Web Workers without guarded pthread support).
  - Native host main-thread confinement:
    - Apple: `@MainActor` enforced statically in `NativeRuntimeSession.swift` (Swift 6 strict concurrency).
    - Android: `Handler(Looper.getMainLooper())` dispatch in `LakeportActivity.java:70, 86, 236` and `HmrClient.java:213`, plus background image decode threads in `LakeportImageLoader.java`.
    - Linux: GTK main loop + joined background image decode pthreads (`lakeport_linux_host.c:2440-2450`).
    - Windows: Win32 message loop (`lakeport_windows_host.cpp`), no runtime TSan/AppVerifier multi-thread stress run yet.
- **Status per Host:**
  - **Web:** Runtime-Verified (single-threaded Wasm only; Wasm Workers/pthreads unsupported).
  - **Linux:** Runtime/Sanitizer-Verified (`thread_and_quarantine.c` 8-pthread ASan/UBSan/LSan pass; GTK image decode thread join implemented).
  - **macOS / iOS:** Compile-Verified (`@MainActor` Swift 6 strict concurrency; no TSan multi-session stress run recorded).
  - **Android:** Compile/JNI-Verified (main-looper posting; no multi-thread JNI stress test under TSan).
  - **Windows:** **Defect present** (`volatile int` atomics under `_MSC_VER`); native multi-thread stress test **Unrun**.
- **Smallest Next Implementation Tranche:**
  1. Replace `_MSC_VER` `volatile int` fallback in `lakeport_runtime.c:58-67` with Win32 `InterlockedExchange` / `InterlockedCompareExchange` (or MSVC `<stdatomic.h>`), and compile+run `thread_and_quarantine.c` on Windows.
  2. Convert `web_codec_runtime.inc:18-57` to use `lp_acquire`/`s->lock`/`lp_unpin` (matching `lp_web_*`), eliminating the raw `lookup()` hazard in native `LP_WEB_HOST` builds.
  3. Add `#if defined(__EMSCRIPTEN__) && !defined(__EMSCRIPTEN_PTHREADS__)` guard so enabling Wasm pthreads never silently compiles no-op mutexes.
- **Dependencies:** Windows runner for Win32 `thread_and_quarantine` verification; local Linux VM sufficient for `web_codec_runtime.inc` + TSan.
- **Proof Opportunities over Executed Code:**
  - *Existing Lean theorem linkage (per exact theorem/artifact):* Individual theorems in `lakeport-session` (e.g., supervisor single-writer epoch/token/retirement invariants) prove properties of those pure Lean state-machine definitions (outside the 219-module `Entry2`/`LakeportStyle` closure); they do not prove C11 mutex/atomic locking in `lakeport_runtime.c`.
  - *Empirical (not Lean-proved):* C11 memory-model / pthread / Win32 SRWLOCK concurrency requires TSan + ASan/UBSan/LSan + stress harnesses (`thread_and_quarantine.c` extended to `lp_codec_*` and Win32).
- **Measurable Gates:**
  - `thread_and_quarantine.c` + new `lp_codec_*` concurrent-release test pass under **both** ASan/UBSan/LSan and TSan on Linux (`0` data races, `0` leaks).
  - Windows MSVC build compiles and runs `thread_and_quarantine.c` (with `Interlocked*` atomics) with `0` failures.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low (RAM: `< 2 GiB`; Disk: `< 200 MiB`; CPU: `<= 4` jobs; Wall time: ~3–5 min; Host: local Linux VM + Windows CI/dev runner).

---

### Area 4: Host Input / Accessibility (iOS Post-Fix & Windows Real Runtime)

- **Source Evidence:**
  - Linux GTK4 (`packages/lakeport-desktop/linux/lakeport_linux_host.c`, 2,685 LOC; `tests/native_controls_input_test.c`): `GtkIMMulticontext` IME, selection/word-jump/clipboard, scroll snap, AT-SPI focus sync; Runtime/Sanitizer-Verified ([doc 259](259-hybrid-native-controls-and-input-hardening.md)).
  - macOS AppKit (`packages/lakeport-ios/Sources/LakeportIOS/Session/NativeBitmapSurface.swift`, 991 LOC; `packages/lakeport-desktop/macos/LakeportNativeMacAppMain.swift`): `NSTextField`, `NSSecureTextField`, `NSTextView`, `NSButton`, `<native-view>`, `NSAccessibility`; Build/Live-Verified on `macos-vm` ([doc 259](259-hybrid-native-controls-and-input-hardening.md)).
  - iOS UIKit (`NativeBitmapSurface.swift`, `NativeRuntimeSession.swift`): Bugs 1–3 (clip-host hit occlusion, `CALayer.contentsGravity` flip, `<native-view>` same-epoch resize refusal) fixed and `.app` reinstalled, **but post-fix interactive touch/VoiceOver/screenshot verification on `iPhone 17e` remains BLOCKED/UNRUN** due to remote device hub timeout ([doc 259](259-hybrid-native-controls-and-input-hardening.md)).
  - Windows Win32/D2D (`packages/lakeport-desktop/windows/lakeport_windows_host.cpp:969-1105`, `render_d2d.cpp`): IME (`WM_IME_STARTCOMPOSITION`/`WM_IME_COMPOSITION`/`WM_IME_ENDCOMPOSITION` via dynamic `imm32.dll`), clipboard, precision scroll (`WM_MOUSEWHEEL`), dynamic UIA COM provider (`WM_GETOBJECT` via `uiautomationcore.dll`), D2D caret/selection. Note: the historical `hue2rgb` link error from 2026-11-19 is **no longer present** in `packages/` at `850eee95` (`0` matches) and MSVC compiles `lpcss_native.c` + Windows host cleanly through M9f ([doc 258](258-css-native-pathway.md)), **but interactive Win32/D2D runtime execution remains UNRUN**.
  - Android (`packages/lakeport-android/java/dev/lakeport/runtime/ui/LakeportAndroidRenderer.java:1287, 1590-1596, 1766-1841`): `FrameEditText`, `BaseInputConnection.getComposingSpanStart/End` guard, API 26+ autofill, `AccessibilityDelegate`. Open gaps: scroll-root accessibility label omits count text ([doc 256](256-android-device-hmr-and-text-pointer-fix.md)) and real arm64 device input/TalkBack is unrun.
- **Status per Host:**
  - **Web:** Runtime-Verified (DOM input/forms/ARIA in Node/Chromium).
  - **Linux:** Runtime/Sanitizer-Verified (`native_controls_input_test` + Xvfb).
  - **macOS:** Build/Live-Verified (`mac-hybrid-verify` on `macos-vm`).
  - **iOS:** **Blocked / Unrun post-fix** (device hub recovery required for `iPhone 17e` touch/VoiceOver/screenshot re-check).
  - **Windows:** **Compile-Verified; Real Runtime Unrun** (Win32/D2D IME, clipboard, scroll, UIA `WM_GETOBJECT` never executed live).
  - **Android:** Compile/JNI-Verified; scroll-root a11y label gap + physical arm64 TalkBack/IME **Unrun**.
- **Smallest Next Implementation Tranche:**
  1. **iOS post-fix re-check:** Once the `macos-vm` T3 device hub is healthy, run `device_open` + `agent-device` touch/fill/VoiceOver/scroll + `device_screenshot` against the fixed `LakeportHybridDemo.app` on `iPhone 17e` and record exact receipt.
  2. **Windows real runtime harness:** Build and execute a standalone Win32/D2D interactive & automated message-injection test binary on `windows-dev` (or Windows CI runner) exercising `WM_CHAR`, `WM_IME_COMPOSITION`, `Ctrl+A/C/X/V`, `WM_MOUSEWHEEL`, `WM_GETOBJECT` (UIA tree inspection), and D2D screenshot capture.
  3. **Android a11y fix:** Fix the scroll-root accessibility label omission noted in [doc 256](256-android-device-hmr-and-text-pointer-fix.md) and add a unit assertion in `packages/lakeport-android/test/`.
- **Dependencies:** Healthy `macos-vm` device hub for iOS; `windows-dev` or `windows-2022` desktop session for Windows UIA/D2D.
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof:* Prove ARIA/form/link/title contract invariants in `lakeport-view` / `lakeport-web` ([doc 259-elements](259-elements-forms-links-titles-a11y-contract.md)) over the executed Lean element/attribute encoders (no duplicate IDs/invalid roles emitted into Wire2).
  - *Empirical (not Lean-proved):* Platform UIKit/AppKit/GTK4/Win32/Android IME, touch hit-testing, VoiceOver/UIA/AT-SPI/TalkBack trees require real host/device execution receipts.
- **Measurable Gates:**
  - iOS `iPhone 17e`: `agent-device fill` on all text/secure/multiline inputs matches expected text (`0` occlusion), `<native-view>` survives safe-area resize, `CGImage` aligns with UIKit overlays (0pt offset), VoiceOver exposes expected controls.
  - Windows: standalone `.exe` links with `0` errors and passes automated Win32 message + UIA `IUIAutomationElement` inspection + D2D caret/selection render check.
  - Android: scroll-root a11y assertion passes in `test-owning-frames.sh`.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low local compute; requires external `macos-vm` (iOS Sim) and `windows-dev` (Win32/D2D) sessions (~10–20 min each).

---

### Area 5: HMR Input / Effects

- **Source Evidence:**
  - **Web** (`packages/lakeport-cli/web-runtime/boot.mjs:970-1097, 1916-1919`): `wireHmrEventSource` invokes HMR with `deferOnComposition: true` and `reconcileEffects: 'cancel-and-rebind'`; captures/restores focus/selection/scroll, cancels superseded timers/HTTP/WS/plugins via `#cancelPendingEffects()`, re-queues candidate `#stagedCommands`. Still rejects `hasUnmigratedInputState()` drafts and relies on application decoders without a formally proved cross-version migration relation.
  - **Linux & Windows** (`packages/lakeport-desktop/linux/dev_hmr.inc:1-200`, `packages/lakeport-desktop/windows/dev_hmr.inc:1-200`): defer while `host_hmr_ime_active`, refuse mounted `<native-view>`, preserve keyed focus/hover/scroll/caret/selection, cancel old-gen timers/HTTP/WS/queued effects via `host_cancel_generation_effects`, reclaim modules via `dlclose`/`FreeLibrary`. Still refuse active unmigrated drafts and mounted `<native-view>` across code reloads; Windows interactive HMR is unrun.
  - **Apple (macOS / iOS)** (`packages/lakeport-ios/Sources/LakeportIOS/Session/NativeRuntimeSession.swift:429-451, 496-556`): `prepareReplacement(moduleURL:stylesheet:reconcileEffects:)` and `commit(_:)` support `reconcileEffects: true` (cancelling `oldPorts` before closing old dylib, emitting `candidateCommands` after commit, migrating scroll + `NativeInteractiveStateHost` state including `canMigrateDrafts` when `reconcileEffects` is enabled); still explicitly refuses `lpam_has_native_views` during code replacement (L447, L514).
  - **Android** (`packages/lakeport-android/java/dev/lakeport/runtime/session/HmrClient.java:18-221`, `LakeportActivity.java:280-335`, [doc 256](256-android-device-hmr-and-text-pointer-fix.md)): live single-PID x86_64 emulator reload ran for `.so` + stylesheet, **but** effect cancel-and-rebind, native-view/focus/IME draft handoff, CSS-only widget rollback, old `.so` module reclamation, and physical arm64 device HMR remain open.
- **Status per Host:**
  - **Web:** Runtime-Verified (composition defer + effect cancel/rebind + focus/scroll restore); unmigrated draft handoff & proved migration open.
  - **Linux:** Runtime-Verified (`dev_hmr.inc` + `dlclose`); `<native-view>` & active-draft handoff open.
  - **Windows:** Compile-Verified (`windows/dev_hmr.inc`); live multi-gen HMR & `FreeLibrary` reclamation **Unrun**.
  - **macOS / iOS:** Compile/Unit-Verified (`NativeRuntimeSession.swift`); `<native-view>` handoff refused; live multi-gen AppKit/UIKit HMR **Unrun**.
  - **Android:** Partial (x86_64 live reload only; effect cancel/rebind, IME/focus/native-view handoff, rollback, reclamation, arm64 **Unrun/Unimplemented**).
- **Smallest Next Implementation Tranche:**
  1. **Android effect reconciliation & IME defer:** Mirror `NativeRuntimeSession.swift`'s `reconcileEffects` cancel-old-ports + rebind-candidate-commands and `hasActiveComposingSpan()` deferral inside Android's `NativeDevClient`/`LakeportActivity` reload path, with JVM unit tests in `packages/lakeport-android/test/dev/lakeport/runtime/session/HmrDeliveryTest.java`.
  2. **Windows live HMR test:** Run a two-generation DLL swap test (`FreeLibrary` + active timer cancel + focus/caret preservation) on `windows-dev`.
- **Dependencies:** Area 4 (Windows runtime harness) for Windows HMR; local Linux/JDK for Android JVM unit tests.
- **Proof Opportunities over Executed Code:**
  - *Existing Lean theorem linkage (per exact theorem/artifact):* Individual theorems in `lakeport-session` prove reservation/activation/copy/ack causality over their pure Lean supervisor state-machine definitions (outside the 219-module `Entry2`/`LakeportStyle` closure; [doc 78](78-supervisor-stage1-parent-acceptance.md), [doc 100](100-supervisor-stage2-parent-acceptance.md)). They do not prove the JS/C/Swift/Java host reload adapters.
  - *Executed Lean proof opportunity:* Prove the generated `lakeport_checkpoint` / `lakeport_restore` canonical state encoder/decoder pair in `lakeport-cli` codegen satisfies round-trip (`restore (checkpoint s) = some s`) for unchanged schemas and fail-closed rejection on version/tag mismatch.
- **Measurable Gates:**
  - Android `HmrDeliveryTest` verifies: (a) reload deferred while composing span active and fires on composition end; (b) superseded generation timers/HTTP/WS callbacks dropped/cancelled; (c) candidate init commands rebound once.
  - Windows two-generation DLL swap verifies old timer cancelled (`0` stale callbacks), caret/selection preserved, old DLL unlocked/deletable after `FreeLibrary`.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low–Medium (RAM: `< 3 GiB`; Disk: `< 500 MiB`; CPU: `<= 4` jobs; Wall time: ~5–10 min on Linux/Android JVM + ~10 min on `windows-dev`).

---

### Area 6: Progressive Hydration

- **Source Evidence:**
  - **Implemented compiler & scheduler building blocks (verified at `850eee95`):**
    - `packages/lakeport-cli/src/LakeportCli/WasmSplit.lean` (662 LOC): Wasm binary function parser (`inspectWasmFuncs`), deferred target selector (`computeDeferredTargets` — note: uses symbol-prefix matching with an upper-half function-index heuristic fallback on stripped binaries at L345–361), real Binaryen `wasm-split` runner (`runBinaryenWasmSplit`: `--placeholder-namespace=lakeport_placeholders --import-namespace=lakeport_primary --export-prefix=lp_split_ --placeholdermap -o1 core.wasm -o2 chunk-deferred.wasm`), `.gz`/`.br` compression, optional Node `WebAssembly.compile` check (`verifySplitModulesInNode`), deterministic `dist/web/hydration-manifest.json` (`lakeport-hydration-manifest/1`).
    - Wired into `Build/WebBuild.lean:969-990` and `Cli.lean:35, 256-327` (`--split`/`--no-split`).
    - Synthetic unit test: `packages/lakeport-cli/src/LakeportCli/TestCompiler.lean:1967-2046` (`wasm.split_multi_chunk_binaryen` — tests `emitHydrationManifest` + `wasm-split` + `WebAssembly.compile` on a synthetic 3-function `.wat` module).
    - JS scheduler module: `packages/lakeport-cli/web-runtime/hydration-scheduler.mjs` (357 LOC: `createStreamingWasmHook`, `validateHydrationPlan`, `capturePendingInputs`/`restorePendingInputs`, `HydrationScheduler` with `IntersectionObserver`, 5-tier priority queue, `advanceEpoch`, bounded-yield `drainSync`).
    - Partial `boot.mjs` wiring: `packages/lakeport-cli/web-runtime/boot.mjs:59-63, 293, 2044-2048, 2061` uses `createStreamingWasmHook(wasmBinaryUrl)` and creates `session.hydrationScheduler = new HydrationScheduler()`; `templates/index.html:12` preloads `/runtime/hydration-scheduler.mjs`.
  - **NOT implemented / NOT proved / NOT verified:**
    - `boot.mjs:2044` always loads monolithic `cfg.wasm` (`app_lp2.wasm`); **no code** fetches `hydration-manifest.json`, instantiates `core.wasm` with `lakeport_placeholders`, patches table placeholders, or loads `chunk-deferred.wasm`.
    - **Zero callers** of `session.hydrationScheduler.registerRoot(...)`, `advanceEpoch()`, `promote()`, or `dispose()` exist anywhere in `packages/`; `boot.mjs:2083` unconditionally runs synchronous `session.attachRenderer(root)`.
    - **Zero Lean proofs** cover split dependency closure, manifest validation, or scheduler invariants (`lakeport-cli` has `0` theorems).
    - **Zero real compiled-Lean Wasm split execution** or browser byte/latency/long-task measurements exist.
- **Status per Host:**
  - **Web:** **Partial (scaffolding only)** — compiler manifest/Binaryen split & JS scheduler classes exist, but runtime chunk loading, `registerRoot` wiring, real Lean Wasm execution, proofs, and browser benchmarks are **Unimplemented / Unmeasured**.
  - **Linux / Windows / Android / iOS / macOS:** N/A (native AOT hosts do not use browser Wasm progressive hydration).
- **Smallest Next Implementation Tranche:**
  1. **Bounded compiled-Lean Wasm split spike (no fallback to JS):** Run `lakeport build web --split` on a real 2-route compiled-Lean app (with `wasm-split` preserving name section or explicit manifest exports — **remove or fail-closed** the stripped-binary upper-half index heuristic in `WasmSplit.lean:345-361`!). Verify actual `core.wasm` instantiation with placeholder imports, deferred `chunk-deferred.wasm` table patching, and identical ABI5 frame outputs vs `--no-split` in Node/Chromium (differential empirical correspondence, not a refinement theorem).
  2. Only if the spike succeeds with shared Lean RC/heap/table fidelity, wire `boot.mjs` to consume `hydration-manifest.json` and call `session.hydrationScheduler.registerRoot(...)` for deferred route roots (keeping `--no-split` monolithic Wasm as the conservative default until measured gain is demonstrated).
- **Dependencies:** Binaryen `wasm-split` in toolchain; Area 1 (`WasmCache` / `WebBuild`) for clean symbol retention.
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof:* Move the hydration plan validator (`validateHydrationPlan` currently in `hydration-scheduler.mjs`) into a small pure Lean module compiled into the CLI (and optionally Wasm), and prove over the executed validator: (1) every admitted root's transitive chunk closure is acyclic/condensed and present in the manifest; (2) stale-epoch activation is rejected; (3) priority promotion preserves dependency closure and ready sets.
  - *Empirical / differential (not Lean-proved):* Linker symbol/indirect-call completeness, Emscripten table patching, and browser wall-clock/long-task latency.
- **Measurable Gates:**
  - Real compiled-Lean 2-route app executes under `--split` in Node + headless Chromium with `0` traps, `0` ABI5 diffs vs `--no-split`, and explicit failure-handling test on simulated 404/timeout for `chunk-deferred.wasm`.
  - Measured baseline comparison table (p50/p95 across repeated runs): initial `core.wasm.br` vs monolithic `.wasm.br` bytes, cold/warm startup ms, main-thread long tasks, peak heap, and first-input latency. Do **not** enable `--split` by default unless measured initial bytes/startup improve without regressing total correctness.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Medium (RAM: ~4–6 GiB for Lean+Emscripten web build + headless Chromium; Disk: ~1 GiB under `/home/ubuntu/.cache/lakeport/tasks`; CPU: `<= 4` jobs; Wall time: ~10–20 min; Host: local Linux VM).

---

### Area 7: Interop / Device Capability Stubs

- **Source Evidence:**
  - Web KV storage fail-closed fix verified: `packages/lakeport-cli/web-runtime/boot.mjs:1154-1188` throws `NotSupportedError` when `localStorage` is absent (no silent in-memory fallback).
  - Full plugin & transport coverage documented in [doc 261](261-device-media-transport-ecosystem-parity.md) and [doc 150](150-native-plugins-and-transport-coverage.md):
    - `lakeport-plugin-on-device-ai`: Linux/Windows return `UNSUPPORTED_PLATFORM` (`0`); Android has **no ML Kit GenAI adapter** (`packages/lakeport-plugin-on-device-ai/README.md:18`); Apple is OS-availability guarded (`#available`), unverified on physical Apple Intelligence hardware.
    - `lakeport-plugin-storage`: Web SQLite Wasm bundle absent (`available: false`, fails closed); Linux `libsecret` unavailable headless; Windows CredMan fails under SSH S4U (`ERROR_NO_SUCH_LOGON_SESSION`).
    - `lakeport-plugin-media-device`, `lakeport-plugin-device-platform`, `lakeport-plugin-transport`: Web/Linux/Windows unit/capability checks run where hardware/daemon exists; Android & iOS plugins are **Compile/DEX/typecheck-verified only** — zero physical-device hardware runs for biometrics, GPS, camera, push notifications, or haptics.
- **Status per Host:**
  - **Web:** Partial (KV fail-closed, browser WebSocket/SSE/Fetch/WebAuthn stubs; SQLite Wasm bundle missing `available: false`).
  - **Linux:** Partial (SQLite/HTTP/WS/SSE runtime-verified; `libsecret`/Polkit/GeoClue2/haptics headless-unavailable; `on-device-ai` explicitly unsupported).
  - **Windows:** Partial (SQLite/WinHTTP/DPAPI/CredMan compiled; CredMan S4U login-session limit; `on-device-ai` explicitly unsupported; interactive desktop plugin tests unrun).
  - **Android:** Compile/DEX-Verified only; physical device hardware checks **Unrun**; ML Kit GenAI adapter **Unimplemented**.
  - **iOS / macOS:** Compile-Verified only; physical device biometrics/camera/GPS/push/Apple Intelligence **Unrun**.
- **Smallest Next Implementation Tranche:**
  1. **Machine-readable capability & stub audit test:** Add a single cross-plugin contract test asserting every unsupported/missing capability on every host returns a typed `PluginError` (`UNSUPPORTED_PLATFORM` / `UNAVAILABLE`) with zero silent in-memory or JS-simulated fallbacks, and generates a deterministic JSON capability matrix per host.
  2. **Web SQLite Wasm decision/tranche:** Either vendor/pin an audited SQLite Wasm artifact with SHA-256 verification for `lakeport-plugin-storage` Web, or formally mark Web SQLite as out-of-scope for 1.0 in `docs/release-strategy.md`.
- **Dependencies:** Physical Android arm64 / iOS / macOS Apple Silicon hardware for non-mock hardware gates (explicitly deferred until physical device access is scheduled).
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof (per exact theorem/definition/artifact — 108 static theorems across the 5 `lakeport-plugin-*` packages):* Replay axiom closures and extend proofs directly over executed Lean payload encoder/decoder definitions so every plugin error code and capability negotiation envelope round-trips canonically and never confuses `UNAVAILABLE` with success.
  - *Empirical (not Lean-proved):* OS keychain, camera, GPS, biometrics, push, and on-device ML runtime adapters.
- **Measurable Gates:**
  - Zero silent fallbacks verified by negative capability tests across Web, Linux, Windows, Android JVM, and Apple SwiftPM.
  - Physical-device plugin receipts remain explicitly listed as **Unrun** until executed on real hardware.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low for contract/negative tests (RAM: `< 2 GiB`, ~5 min on local Linux VM); physical hardware tests require dedicated device lab runs.

---

### Area 8: Production Signing / Install / Upgrade / Rollback & Frontend-First Compatibility

- **Source Evidence:**
  - **macOS signing (`packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean:648-651`):** Ad-hoc `codesign --force --sign -` only — no Developer ID identity, hardened runtime, notarization (`notarytool`), stapling, or `.dmg`/`.pkg` / Sparkle upgrade-rollback flow.
  - **iOS signing (`packages/lakeport-cli/src/LakeportCli/IosPackager.lean:607-610, 852`):** Ad-hoc `codesign --force --sign -` + `simctl install` only — no Apple Distribution certificate, provisioning profile embedding, `.ipa` export, or TestFlight upload.
  - **Android signing (`packages/lakeport-cli/src/LakeportCli/ApkPackager.lean:1154-1194, 1357`):** Generates reusable `debug.keystore` via `keytool` and signs `v2+v3 (debug key)` only — no release keystore configuration (`--keystore`/env/secret), no Android App Bundle (`.aab`), and no Play App Signing support.
  - **Linux & Windows app packaging (`DesktopPackager.lean:1008+`):** Emits raw binary/`.exe` only — no `.deb`/`.rpm`/AppImage/Flatpak, no Windows Authenticode signing (`signtool`), no MSIX/NSIS installer, and no app-level atomic upgrade/rollback mechanism.
  - **CLI distribution (`.github/workflows/release-cli.yml`, `scripts/install.sh`, `scripts/install.ps1`, `packages/lakeport-npm/`, [doc 259-zero-friction](259-zero-friction-install-and-distribution.md)):** SHA-256 verification and npm `--provenance` (gated on `NPM_TOKEN`) exist; non-`linux-x64` npm platform subpackages remain unbuilt until a tagged release run; no `lakeport upgrade` / `lakeport rollback <version>` command exists.
  - **Frontend-first compatibility (`examples/lakeport-chat/shared/README.md`, `backend/README.md`, `cloudflare-worker/README.md`):** Shared Lean contract (`HarborContract.Types`, `HarborContract.Wire`, `HarborContract.V1`, `HarborContract.Api` indexed by closed `Version` inventory with exhaustive frontend `Domain.ContractClient.handler` and compiled-Lean Wasm backend running locally in Cloudflare `workerd` with zero JS fallback). Gap: version-skew / old-frontend-vs-new-backend and new-frontend-vs-old-backend compatibility tests exist only for Harbor Chat's V1/V2 demo, not yet as a reusable Lakeport CLI/framework contract gate or rolling-upgrade verification suite.
- **Status per Host:**
  - **Web:** Partial (static assets + deterministic hashes; no signed-manifest SRI / atomic rollback CLI).
  - **Linux:** CLI installer SHA-256 verified; app packaging/signing/upgrade/rollback **Unimplemented**.
  - **Windows:** CLI `install.ps1` + CI `lakeport.exe` build; Authenticode/MSIX/upgrade/rollback **Unimplemented**.
  - **Android:** Debug-signed APK only; release keystore signing & `.aab` **Unimplemented**.
  - **iOS:** Simulator ad-hoc signed `.app` only; device provisioning/IPA/TestFlight **Unimplemented**.
  - **macOS:** Ad-hoc signed `.app` only; Developer ID/notarization/stapling/DMG **Unimplemented**.
- **Smallest Next Implementation Tranche:**
  1. **Release signing opt-in flags (zero hardcoded secrets):** Add `--keystore` / `--key-alias` / env-file password support to `ApkPackager.lean:1154-1188` (failing closed if `--release` is passed without explicit `--debug-sign` or a valid release keystore) and `--sign-identity` / `--entitlements` / `--notarize` options to `DesktopPackager.lean:648` and `IosPackager.lean:607`, retaining ad-hoc signing strictly for non-release dev builds.
  2. **CLI versioned install/rollback:** Add `--version` + symlink-swap rollback (`lakeport-prev` retention) to `scripts/install.sh` and `scripts/install.ps1`, verified in a local temp-prefix install -> upgrade -> rollback test.
  3. **Frontend-first skew gate:** Run `examples/lakeport-chat/cloudflare-worker` `npm test` (real local `workerd` + compiled-Lean backend Wasm) and add an explicit N / N-1 contract-skew test matrix covering `/api/capabilities` negotiation.
- **Dependencies:** Apple Developer / Windows Authenticode / Play Store signing credentials (from user/CI secrets) for live store-signing verification; local test keystores / self-signed test certs suffice for automated packager plumbing tests.
- **Proof Opportunities over Executed Code:**
  - *Executed Lean proof:* Prove executed `HarborContract.Api` / framework version-negotiation functions reject unknown versions without silent downgrade and preserve V1/V2 wire round-trip (already started in `examples/lakeport-chat/shared`, generalize into a reusable contract package).
  - *Empirical (not Lean-proved):* `apksigner`, `codesign --verify --deep --strict`, `spctl`, `signtool`, installer rollback scripts.
- **Measurable Gates:**
  - `ApkPackager` fails closed on `--release` with no keystore, succeeds with an ephemeral test release keystore, and `apksigner verify --verbose` reports v2+v3 with the supplied cert DN (not debug key).
  - `install.sh` temp-prefix install -> upgrade -> rollback test passes with SHA-256 verification and exact binary hash restoration.
  - Harbor Chat `npm test` + N/N-1 skew matrix passes against compiled-Lean Wasm in local `workerd`.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Low–Medium (RAM: ~2–4 GiB; Disk: `< 1 GiB` under `/home/ubuntu/.cache/lakeport/tasks`; CPU: `<= 4` jobs; Wall time: ~5–15 min on Linux VM).

---

### Area 9: CI Breadth

- **Source Evidence:**
  - `.github/workflows/ci.yml` at pinned baseline `850eee95` (verified live in run `45060041817`, 2026-11-22):
    - Line 17–59 (`scripts-and-manifests`): runs `bash -n` on 6 shell scripts and inline `node -e` JSON parse + `name`/`version` check on 10 `package.json` manifests (does not run `scripts/check-docs-hygiene.py`).
    - Line 61–79 (`c-sanitizers`, named `C FFI & Native Motion ASan/UBSan`): **only compiles** `packages/lakeport-cli/c/cli_ffi.c` into `/tmp/cli_ffi_asan.o` and removes it — does **not** compile or execute `lakeport-native-motion` or run any sanitizer binary!
    - Line 81–145 (`cli-and-lean-verify`): builds `lakeport` CLI + `--version`, checks `lp-tsx-schema.json` against `--dump-tsx-schema`, builds `--olean-only --root LakeportStyle`, builds/tests `tools/lakeport-lsp`, builds/self-tests `tools/lean-verify`, builds `packages/lakeport-router`, and runs only 3 CLI filters (`lakeport test --framework -k tsx.`, `lpcss`, `native_inputs`), omitting: `wasm.split_multi_chunk_binaryen`, `pipeline.`, cache tests (`transitive_ownership_cache_test.py`), C11 CSS/layout/546-OOM sanitizer tests, `thread_and_quarantine.c`, Linux GTK4 `native_controls_input_test` under Xvfb, Web/Node/Wasm runtime suites, and 27 of 28 Lean proof packages (only `lakeport-router` builds).
    - Line 147–200 (`cross-platform-cli-build` matrix: `darwin-arm64` Unix steps L182–187 and `win32-x64` Windows steps L189–200): build `lakeport --version` / `lakeport.exe --version` only (zero tests, zero SwiftPM/Xcode/MSVC native host compile checks).
    - **Zero Android CI job** (no `javac`/SDK/NDK/JNI/API 24 DEX check).
- **Status per Host (in Hosted CI `ci.yml` at `850eee95`):**
  - **Web:** Minimal (CLI `tsx.`/`lpcss` filters + `lakeport-lsp` only; no Wasm/Node/Chromium/HMR/split tests).
  - **Linux:** Minimal (CLI 3 filters + `lp-tsx-schema.json` + `lakeport-lsp` + `verify-packages --self-test` + `lakeport-router` + `packages/lakeport-cli/c/cli_ffi.c` compile-only; no C11 CSS/layout/OOM/GTK4/pthread sanitizer execution).
  - **macOS:** Build-only (`lakeport --version`; no `swift build`, no `LakeportIOS`/`macos` host check).
  - **Windows:** Build-only (`lakeport.exe --version`; no MSVC Win32/D2D host compile or `thread_and_quarantine` test).
  - **Android:** **Absent** (0 CI jobs).
  - **iOS:** **Absent** (0 CI jobs).
- **Smallest Next Implementation Tranche (owned by separate CI workflow agent):**
  1. **Wire standalone docs hygiene gate into `scripts-and-manifests`:** run `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` and `python3 scripts/test-check-docs-hygiene.py`.
  2. **Fix misleading sanitizer job (`ci.yml:61-79`):** Actually compile and **execute** `packages/lakeport-web/tests-instance/thread_and_quarantine.c`, Linux native CSS/layout sanitizer tests, and `packages/lakeport-desktop/linux/tests/native_controls_input_test.c` under ASan/UBSan/LSan (or split into honest, accurately named jobs).
  3. **Expand Linux CLI test filters (`ci.yml:141-145`):** Add `transitive_ownership_cache_test.py` and `wasm.split_multi_chunk_binaryen` + `pipeline.` (fast when cached).
  4. **Add `swift build -Xswiftc -warnings-as-errors` on `macos-15`**, **MSVC `render_d2d.cpp` + `lakeport_windows_host.cpp` compile check on `windows-2022`**, and an **Android host-unit + NDK/DEX compile job on `ubuntu-24.04`**.
- **Dependencies:** Area 1 (bounded `LAKEPORT_JOBS <= 4` so GitHub runners do not OOM); Area 3 (MSVC atomic fix before running Windows pthread/threading test).
- **Proof Opportunities over Executed Code:**
  - *CI kernel-proof gate:* Add a scheduled or path-triggered `lake build` + `lean-verify` job checking zero `sorry` and standard-axiom-only closures per exact theorem and target closure across core Lean proof packages (`lakeport-core`, `lakeport-codec`, `lakeport-data-codec`, `lakeport-command-bytes`, `lakeport-signals`, `lakeport-session`, `lakeport-web`, `lakeport-host`).
- **Measurable Gates:**
  - Hosted CI run executes real ASan/UBSan/LSan test binaries (non-zero assertion count logged) on Linux, runs `check-docs-hygiene.py`, compiles macOS Swift + Windows MSVC host + Android NDK/DEX, records per-job wall-time baselines (non-regression check), and fails immediately on any regression.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Medium on GitHub-hosted runners (`ubuntu-24.04` 16 GiB RAM, `macos-15`, `windows-2022`; enforce `<= 4` compiler jobs and Lean/MSYS2/NDK caching; record PR critical-path wall-time baseline before setting any numerical CI budget — any `< 20 min` target is an unadopted planning hypothesis).

---

### Area 10: Cleanup & Evidence Hygiene

- **Source Evidence:**
  - **165 historical missing/external link occurrences across 34 files under `docs/`** (including 42 missing relative links in `docs/implementation/README.md` pointing to external historical archives `../../experiments/...`, `../../evidence/...`, `../../packages/lakeport-core/evidence/...`, `../../packages/lakeport-web/evidence/...`, `../../packages/lakeport-codec/tests/receipt.json`, `../../packages/lakeport-web/session2-pure/final-receipt.json`, plus 1 historical machine-local path `/home/ubuntu/.cache/lakeport/tasks/...` in `docs/implementation/214-pre-release-unfreeze-plan.md:1282`). Every single one is now explicitly enumerated in `scripts/docs-hygiene-baseline.json` (never skipped by trusting vague `"archived"` prose text), while all 437 active relative links across `docs/` and `README.md` resolve cleanly with zero missing targets or fragments.
  - **7 historical duplicate doc-number prefixes in `docs/implementation/`:** `214` (×2), `215` (×2), `216` (×2), `217` (×2), `250` (×2), `259` (×3: `259-elements...`, `259-hybrid...`, `259-zero-friction...`), `262` (×2: `262-primitives...`, `262-vite...`). Explicitly baselined in `scripts/docs-hygiene-baseline.json` without renaming historical filenames; any new duplicate prefix or extra file added to a historical duplicate prefix fails `scripts/check-docs-hygiene.py`. Reserve unique monotonic IDs (`264+`) going forward.
  - **Empirical `Proved` misuse cleaned up (2026-11-22, preserving dates & historic claims):**
    - [doc 258](258-css-native-pathway.md): added dated evidence taxonomy note and relabeled all 50 empirical Chrome-MAE / build / live-render `**PROVED**` / `**PROVED LIVE**` markers in §5 to `**Verified (empirical)**` / `**Verified live (empirical)**`.
    - [doc 259-hybrid](259-hybrid-native-controls-and-input-hardening.md): relabeled empirical/compile/sanitizer rows and noted current `850eee95` `hue2rgb`/Windows/iOS unrun status.
    - [doc 259-zero-friction](259-zero-friction-install-and-distribution.md): separated Lean-checked template law rows from empirical Wasm/diff/packaging/syntax rows (`L98-115`).
    - [doc 262-vite](262-vite-pipeline-tailwind-v4.md): relabeled empirical CLI build/unit/ASan/e2e receipts (`L90`).
  - **Standalone docs hygiene checker & fixture tests delivered (ready for CI agent consumption):**
    - `scripts/check-docs-hygiene.py` (stdlib-only Python 3; validates relative links with `?query`, `#fragment`, percent-decoding, `<spaces>`, code fences/inline code, and repo-root boundary checks; enforces exact `scripts/docs-hygiene-baseline.json`; rejects new missing links, extra occurrences, out-of-repo paths, and new duplicate numbered prefixes without trusting vague `"archived"` text; keeps known archived baseline visibly reported).
    - `scripts/docs-hygiene-baseline.json` (explicit exact inventory of 162 unique / 165 total historical missing/external links and 7 historical duplicate prefixes).
    - `scripts/test-check-docs-hygiene.py` (7 temporary-fixture + live-repo tests proving valid relative links pass, new invalid links fail even inside `"archived"` prose, out-of-repo paths fail, extra occurrences of baselined links fail, new/extended duplicate prefixes fail, and known archived baseline stays visible).
    - **CI consumption command (no workflow edits in this branch):** `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments && python3 scripts/test-check-docs-hygiene.py`
  - **Remaining dead/stale code artifacts observed in source (outside docs scope):**
    - `packages/lakeport-cli/web-runtime/boot.mjs:2061` allocates `session.hydrationScheduler = new HydrationScheduler()` with zero `registerRoot()` callers anywhere in `packages/`.
    - `packages/lakeport-cli/src/LakeportCli/TestMcp.lean:772` hardcodes `240000` instead of `devReadyTimeoutMs`.
    - Legacy Swift files remaining in `packages/lakeport-ios/` excluded from `Package.swift` ([doc 254](254-hmr-input-handoff-and-apple-package.md)).
    - Misleading CI job name `C FFI & Native Motion ASan/UBSan` (`.github/workflows/ci.yml:62`).
- **Status per Host:** Docs hygiene tooling & `Proved` cleanup **Runtime-Verified** locally; CI wiring (Area 9) and orphan Swift/CLI cleanups remain open.
- **Smallest Next Implementation Tranche:**
  1. Wire `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments && python3 scripts/test-check-docs-hygiene.py` into `.github/workflows/ci.yml` (separate CI agent).
  2. Prune unused excluded legacy Swift files in `packages/lakeport-ios/` once verified unreferenced by Xcode/SwiftPM/tests.
- **Dependencies:** Separate CI agent for workflow edit; macOS Xcode/SwiftPM build check before pruning legacy Swift files.
- **Proof Opportunities over Executed Code:** N/A (documentation/repository lint; mechanical Python/CI verification).
- **Measurable Gates:**
  - `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` exits `0` (0 new missing links, 0 new duplicate prefixes, 165 historical baseline links & 7 historical duplicate prefixes visibly reported).
  - `python3 scripts/test-check-docs-hygiene.py` exits `0` (`7/7` tests pass).
  - Zero excluded orphan Swift files in `packages/lakeport-ios/` with `swift build -Xswiftc -warnings-as-errors` green.
- **Estimated Operational Cost (rough unmeasured planning estimate, not a budget or guarantee):** Minimal (RAM: `< 512 MiB`; Disk: `0`; CPU: 1 job; Wall time: `< 5 s` for docs hygiene; Host: local Linux VM).

---

## 4. Automatic No-App-Change Compiler & Runtime Optimizations (Landed vs. Proposed)

This register strictly separates **automatic optimizations that require zero application source changes** (build/link/runtime/render efficiency) from **developer compile/HMR edit-to-present latency** (Section 5 below). Proposals are never counted as measured wins.

| Optimization (Zero App Source Changes) | Layer | Status (Landed vs. Proposal) | Source Evidence (`850eee95`) | Proof / Correspondence Boundary | Next Verification Gate |
|---|---|---|---|---|---|
| Transitive Lean build cache v3 (`lakeport-lean-stamp/3`) | Compiler / Build | **Landed (Empirical Win)** | `Build/LeanCompile.lean:850-931`, [doc 253](253-transitive-native-cache-identity.md) | Empirical (`transitive_ownership_cache_test.py`); stamp-key injectivity proof proposed | Keep cache test in CI; prove `computeDagWaves` & stamp injectivity |
| Persistent Emscripten sysroot warm-cache seeding (`ensureWarmEmCache`) | Compiler / Wasm | **Landed (Observed; Systematic Matrix Open)** | `WasmCache.lean:107-136`, `WebBuild.lean:593, 704` | Empirical build-cache reuse (not Lean-proved) | Record cold vs warm `phaseTimings` baseline JSON |
| Wasm L1/L2 content-addressed `.o` cache (`compileObjectsFast`) | Compiler / Wasm | **Landed (Concurrency Cap Fix Open)** | `WasmCache.lean:289-537`, `WebBuild.lean:20, 615` | Empirical header-verified object cache (`parallelism := 8` overshoots 4-job guard) | Clamp via `LAKEPORT_JOBS <= 4`; measure hit/miss baseline |
| Link-time `Init`/`Std`/`Closure` initializer tree-shaker (`computeTreeshakePlan`) | Linker / Wasm | **Landed (Unproved; Differential Gate Open)** | `WasmCache.lean:657-878`, `WebBuild.lean:618` | No formal proof against indirect/weak/reflection calls yet; graph-BFS proof proposed | Run differential test (`LAKEPORT_NO_INIT_TREESHAKE=1` vs default) across apps |
| Post-link Binaryen `wasm-opt` + gzip-9 / Brotli asset pre-compression | Linker / Web Dist | **Landed (Release/Web Build)** | `WebBuild.lean:669-709, 896-963` | Empirical post-`wasm-opt` export survival audit (`L698`) | Record uncompressed/gzip/Brotli byte baseline per pinned app |
| Tailwind v4.3.5 content-addressed CSS cache (`.lakeport/cache/tailwind/`) | Compiler / CSS | **Landed (Empirical Win)** | `Tailwind.lean`, [doc 262](262-vite-pipeline-tailwind-v4.md) | Empirical unit + e2e verified | Record warm/cold CSS cache timing in Section 5 baseline |
| Reactive memoization & bounded cache retention (`lakeport-memo`, `lakeport-app-memo`) | Runtime / Lean Signals | **Landed (Kernel Refinement Proved in Closure; Runtime Benchmark Open)** | `packages/lakeport-memo`, `packages/lakeport-app-memo` (131 static theorems in 219-module closure; [doc 44](44-signal-memo-review.md), [doc 49](49-bounded-cache-review.md), [doc 62](62-memo-app-review.md)) | Lean refinement theorems over exact recursive memo definitions; end-to-end target latency unmeasured | Replay axiom closure at `850eee95`; benchmark real app reactive traces |
| Intra-frame layout intrinsic caches (`min/max_content_cache`) & Pango 0.25px width-bucket LRU | Native Render / C11 | **Landed (Empirical; Unprofiled vs No-Cache)** | `packages/lakeport-desktop/linux/layout_native.c`, `lakeport_linux_host.c:1988-1992` | Empirical (C11 ASan/UBSan + layout suite) | Capture per-stage `lp_native_frame_build` microsecond breakdown |
| Cross-frame scroll/hover computed-style reuse, dirty-subtree & damage-rect tracking | Native Render / C11 | **Proposal (Not Implemented)** | `packages/lakeport-host/native/native_style_engine.c:2320-2465` (currently full mirror clone + full rebuild every frame) | Differential oracle vs full rebuild (empirical correspondence, not a refinement theorem) | Profile 500-node fixture; gate on byte-identical `LpNativeFrame` + measured p50/p95 drop |
| Compiled-Lean Wasm multi-chunk progressive splitting (`--split`) | Linker + Web Boot | **Proposal / Scaffolding Only (Not Executed on Real Lean App)** | `WasmSplit.lean`, `hydration-scheduler.mjs`, `boot.mjs:2044` (still loads monolithic Wasm) | Zero Lean proofs; stripped-binary upper-half heuristic must be removed/fail-closed | Bounded 2-route compiled-Lean spike + byte/startup/long-task table vs `--no-split` |
| Native C/C++ cross-target object caching & memory-aware `LAKEPORT_JOBS` clamping | Compiler / Native | **Proposal (Not Implemented)** | `LeanCompile.lean:722`, `WebBuild.lean:20`, `WasmCache.lean:289` | Operational resource/build guard | Implement shared `LAKEPORT_JOBS <= 4` clamp + baseline RSS/timing capture |

---

## 5. Baseline p50/p95 Edit-to-Present Measurement Plan (Compile & HMR Latency)

Developer edit-to-present latency is measured **separately** from Section 4's automatic runtime/artifact optimizations. No numeric latency threshold is adopted prior to capturing reproducible baselines; every benchmark records **raw sample logs, p50, and p95** (separate cold-cache and warm-cache series, `>= 10` warm iterations after warmup) under operational guards (`MemAvailable >= 16 GiB`, `LAKEPORT_JOBS <= 4`, disk-backed `/home/ubuntu/.cache/lakeport/tasks`).

### 5.1 Edit-Class & Target Measurement Matrix

| Edit Class | Representative Change | Expected Pipeline Path | Target Coverage & Current Baseline Status (`850eee95`) |
|---|---|---|---|
| **E1: CSS-only (Plain & Tailwind v4)** | Add/modify CSS rule or Tailwind utility class in `.css` / `@import "tailwindcss"` | `handleHotUpdate` -> `.cssOnly` -> `rebundleCssDetailed` -> SSE/IPC stylesheet swap (0 Lean recompile) | **Web / Linux:** harnessable locally (**baseline p50/p95 unrecorded**); **macOS / iOS / Windows / Android:** separate host runs (**Unrun**) |
| **E2: View / `.lp` Template Edit** | Edit `.lp` text, attribute, class, or keyed child order without changing domain state schema | `.lp` lowering -> incremental Lean compile/check -> candidate module/Wasm emit -> host swap | **Web / Linux:** harnessable locally (**baseline p50/p95 unrecorded**); **macOS / iOS / Windows / Android:** separate host runs (**Unrun**) |
| **E3: Lean Behavior / Signal / State-Schema Edit** | (a) Compatible event-handler or derived-signal edit; (b) Incompatible state schema / failing proof negative case | Full affected Lean DAG wave + strict proof/receipt check -> isolated candidate activation + checkpoint/restore (or fail-closed rejection keeping prior epoch) | **Web / Linux:** harnessable locally (**baseline p50/p95 unrecorded**); **macOS / iOS / Windows / Android:** separate host runs (**Unrun**) |
| **E4: Target Host / Capability / Native ABI Edit** | Change host adapter, native capability declaration, or packaging manifest | Disclosed labeled rebuild/restart fallback with validated state retention where supported (never mislabeled as live HMR) | Per-target cold/warm rebuild baseline (**Unrecorded**) |

### 5.2 Per-Run Stage Breakdown & Mandatory Preservation Assertions

Every edit-to-present run records both **stage timings** and **hard pass/fail correctness invariants** (a fast reload that violates state, focus, IME, or effect invariants is a **FAIL**, never a latency win):

1. **Recorded Stage Timings (milliseconds, raw + p50 + p95):**
   - `t_detect`: file write timestamp -> dev watcher/pipeline dispatch.
   - `t_compile`: CSS/Tailwind compile, `.lp` lowering, Lean check/compile, and strict receipt check.
   - `t_link`: Wasm/shared-library link or `.lpcss` bundle emission.
   - `t_transport`: SSE (`/__lakeport_hmr`) or native dev-IPC artifact transfer.
   - `t_apply_present`: candidate admission, checkpoint/restore, layout/paint, and first presented frame observation (`requestAnimationFrame` / host paint callback).
   - `t_total`: end-to-end wall clock from source file write to observed presented frame.
2. **Mandatory Preservation & Failure Assertions (Recorded Per Run):**
   - **Authoritative State:** Compatible E1/E2/E3a edits preserve domain state identically across generations; E3b failed-proof/compile or rejected schema migration keeps the previous active generation serving with zero partial commit and explicit diagnostics.
   - **Focus, Selection, Caret & Scroll:** Active keyed control retains focus, text selection/caret offsets, and scroll-container offsets before and after presentation.
   - **IME Composition:** Injecting E1/E2/E3a while an IME composing span is active defers commit (`deferOnComposition` / `host_hmr_ime_active` / `onCompositionEnd` / `hasActiveComposingSpan`), drops `0` characters, and delivers the update upon composition end.
   - **Effects & Stale Callbacks:** Superseded generation timers, in-flight HTTP/WS streams, and plugin subscriptions are cancelled (`reconcileEffects` / `host_cancel_generation_effects`), `0` stale-generation callbacks are admitted post-commit, candidate startup effects bind exactly once, and unknown-outcome write journals remain preserved.
3. **Non-Regression Rule:** Once a pinned baseline JSON receipt is recorded per `(target, edit_class)`, subsequent compiler/runtime/HMR tranches gate on **non-regression** of p50/p95 timings and `100%` pass on all four preservation assertions — with zero cross-target extrapolation (Linux/Web measurements never certify macOS/iOS/Windows/Android).

---

## 6. Prioritized Next-Tasks Execution Order

Execute in small, independently verifiable tranches respecting `MemAvailable >= 16 GiB`, `<= 4` compiler jobs, and `/home/ubuntu/.cache/lakeport/tasks` scratch storage (no wall-clock proof claims; numeric budgets derived only from recorded baselines):

| Priority | Tranche | Area(s) | Host Required | Gate (Baseline + Non-Regression / Correctness) |
|---|---|---|---|---|
| **P0** | Bounded `LAKEPORT_JOBS <= 4` cap (`LeanCompile`, `WebBuild`, `WasmCache`) + `TestMcp.lean:772` timeout fix + tree-shaker differential test | 1, 10 | Local Linux VM | Cache tests + tree-shaker differential pass + recorded cold/warm `phaseTimings` & peak RSS baseline under `LAKEPORT_JOBS <= 4` and `MemAvailable >= 16 GiB` |
| **P0** | Fix `_MSC_VER` `lp_atomic_int` (`lakeport_runtime.c:58-67`), pin `web_codec_runtime.inc`, guard Emscripten pthreads | 3 | Local Linux VM + Windows runner | Linux ASan+TSan & Win32 `thread_and_quarantine` pass (`0` races, `0` leaks) |
| **P0** | Wire `scripts/check-docs-hygiene.py` into CI + fix CI sanitizer job (`ci.yml:61-79` executes real ASan/UBSan/LSan tests) + add macOS Swift / Windows MSVC / Android DEX CI checks | 9, 10 | GitHub Actions | Green CI run executing docs hygiene + real sanitizer binaries & host builds + recorded per-job wall-time baseline |
| **P1** | Capture Web & Linux baseline p50/p95 edit-to-present latency receipts across E1–E3 (CSS, `.lp` view, Lean logic/schema) with state/focus/IME/effects assertions | 1, 5, §5 | Local Linux VM | Raw JSON samples + p50/p95 baseline receipt + `100%` pass on state, focus/caret/scroll, IME defer, and effect cancel-and-rebind |
| **P1** | Re-run post-fix iOS interactive touch/VoiceOver/screenshot verification on `iPhone 17e` (once device hub recovers) | 4 | `macos-vm` (T3 device tools) | `agent-device` fill/a11y/screenshot receipt |
| **P1** | Execute real interactive Windows Win32/D2D + IME + UIA `WM_GETOBJECT` + 2-gen DLL HMR test binary | 4, 5 | `windows-dev` / `windows-2022` | Live Win32/D2D + UIA + DLL HMR receipt |
| **P1** | Android HMR effect cancel-and-rebind + IME composing-span defer + scroll-root a11y label fix | 4, 5 | Local Linux VM (JDK/NDK) | `HmrDeliveryTest` + `test-owning-frames.sh` pass |
| **P2** | Release signing opt-in + fail-closed `--release` in `ApkPackager` / `DesktopPackager` / `IosPackager` + CLI install/rollback test + Harbor Chat N/N-1 skew test | 8 | Local Linux VM | `apksigner` non-debug verify + rollback test + `workerd` skew pass |
| **P2** | Compiled-Lean Wasm split spike (remove stripped-binary upper-half heuristic, execute real `core.wasm` + `chunk-deferred.wasm` in Node/Chromium, measure vs `--no-split`) | 6, §4 | Local Linux VM | `0` ABI5 diffs + measured byte/startup/long-task baseline table vs `--no-split` |
| **P2** | `lp_native_frame_build` stage profiling + scroll/hover computed-style reuse fast path with full-rebuild differential oracle | 2, §4 | Local Linux VM | Byte-identical `LpNativeFrame` + 546 OOM ASan + recorded 500-node p50/p95 baseline with measurable reduction & non-regression on full rebuild |
| **P3** | Cross-plugin fail-closed capability audit matrix + legacy iOS Swift file prune (docs `Proved` cleanup & `scripts/check-docs-hygiene.py` already completed) | 7, 10 | Local Linux VM + `macos-vm` | Zero silent fallbacks + `swift build -Xswiftc -warnings-as-errors` green with 0 orphan Swift files |
