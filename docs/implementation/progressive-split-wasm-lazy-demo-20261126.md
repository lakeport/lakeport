# True Progressive Lazy-Loading Split-Wasm on Compiled Lean (`progressive-deferred`, 2026-11-26)

## Executive Summary & Epistemic Status

This record documents the diagnosis, soundness proof, compiler/runtime implementation, and real-browser verification of **true lazy-loading progressive split-Wasm** (`splitting_mode: "wasm-split-deferred"`, `loading_mode: "progressive-deferred"`, `split_plan_admitted: true`) on a real compiled-Lean 4.35.0 multi-route WebAssembly application (`examples/progressive-split-demo`), while preserving `examples/workspace-board` as an honest fail-closed `verified-eager-joint` (`split_plan_admitted: false`) control when startup reachability touches deferred modules.

- **Formal proof & 6-kernel replay (`required_split_guards`):** All 11 required split-guard theorems in `LakeportCli.WasmSplit` (including the 6 `admitSplitPlan` startup-isolation theorems across direct calls and indirect table-slot escapes) compile with zero `sorry` and only standard Lean axioms (`propext`, `Quot.sound`, `Classical.choice`; the 5 core graph/disjointness/multi-step reachability theorems are completely axiom-free `[]`) and pass all **6/6 independent Lean kernels** (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`).
- **Build-time empirical V8 startup smoke gate (`verifyCoreOnlyStartupInNode`):** Even when `admitSplitPlan` returns `true`, `WasmSplit.executeSplit` boots the actual emitted `boot.mjs` `mount()` session in Node/V8 on `/` with trapping `lakeport_placeholders` and **without** loading `chunk-deferred.wasm`, verifying that `lp_init` + initial `/` Wire2 frame commit succeed with zero placeholder traps before `split_plan_admitted: true` is published.
- **Real compiled-Lean progressive bundles (`examples/progressive-split-demo`):**
  - `lakeport build web --split` (debug `-O1`): `loading_mode: "progressive-deferred"`, `split_plan_admitted: true`, `split_function_count: 152`, `placeholder_count: 138` (`Domain.Analytics`, `Components.AnalyticsStudio`). Initial `/` Wasm payload drops by **`-33,751` B raw** (`3,066,372` B vs `--no-split` `3,100,123` B), **`-7,096` B gzip** (`471,741` B vs `478,837` B in manifest; `-8,595` B at `zlib` level 9), and **`-6,428` B brotli** (`444,682` B vs `451,110` B in manifest; `-5,208` B at `brotli -q 11`).
  - `lakeport build web --release --split` (`-Oz -flto` + `wasm-opt -Oz`): `loading_mode: "progressive-deferred"`, `split_plan_admitted: true`, `split_function_count: 140`, `placeholder_count: 135`. Compressed initial `/` Wasm wire transfer drops by **`-3,864` B gzip-9** (`442,025` B vs `445,889` B) and **`-7,598` B brotli-11** (`308,500` B vs `316,098` B), while raw `core.wasm` (`2,365,412` B) is `+39,466` B larger than post-`wasm-opt` monolithic `app_lp2.wasm` (`2,325,946` B) due to Binaryen `wasm-split` cross-chunk `lp_split_*` export/import metadata entries.
- **End-to-end runtime verification (`progressive_split_lean_e2e.test.mjs`):** `4/4` PASS on both `--split` and `--release --split` across **Node + virtual DOM** (including exact DOM & interactive parity against monolithic `--no-split`), **real headless Chromium 159 (CDP)**, and **real headless Firefox 159 (Gecko WebDriver BiDi)**:
  - Boot at `/` fetches `core.wasm` (`1` request) and **`0` requests for `chunk-deferred.wasm`** (`isDeferredLoaded() === false`) and **`0` requests for `app_lp2.wasm`**, while `/` renders and processes live state mutations in Lean Wasm with zero traps.
  - Navigating to `/analytics` via UI click (`NavCmd`) fetches `chunk-deferred.wasm` on demand (`1` request), verifies its SHA-256 digest, instantiates and patches all indirect-table placeholders (`138` debug / `135` release), invokes `lp_activate_deferred`, and renders & mutates the compiled-Lean `/analytics` cohort studio identically to `--no-split`.
  - Negative fail-closed tests (`404` or 1-byte SHA-256 tamper on `chunk-deferred.wasm`) keep `/` live, then transition cleanly to terminal error (`#lakeport-status[data-state="error"]`, `session.terminal === true`) upon navigating to `/analytics` with **`0` fallback requests** to `app_lp2.wasm` and zero JS application fallback.
- **Non-vacuous `examples/workspace-board` control:** Rebuilding `examples/workspace-board` with `lakeport build web --ssg --split` continues to emit `loading_mode: "verified-eager-joint"`, `split_plan_admitted: false` (`80` split functions, `68` placeholders) and passes `split_wasm_mount_actual.test.mjs` (`1/1`), `wasm_startup_browser.test.mjs` (`11/11` in Chromium), and `firefox_cross_browser.test.mjs` (`5/5` in Firefox).

---

## 1. Root-Cause Diagnosis: Why Compiled Lean Wasm Previously Got `split_plan_admitted: false`

Inspecting `WasmSplit.lean` against actual compiled-Lean Wasm binaries (`examples/workspace-board` with `11,798` functions / `5,217` indirect-table entries, and `examples/progressive-split-demo` with `11,377` functions / `4,927` indirect-table entries) exposed five distinct root causes:

1. **Unconditional whole-table and whole-export seeding in `computeInitReachable`:**
   - Previously, `computeInitReachable` seeded **every** entry in `ft.elemFuncIdxs` (`5,217` indirect-table functions) and **every** export unconditionally. Because Lean 4.35 compiles closed constants as lazy `lean_obj_once` `_init_l_...___closed__k` thunks and closures stored in the Wasm indirect function table, seeding `elemFuncIdxs` immediately marked `11,797 / 11,798` functions (including all deferred module functions) as `initReachable`.
2. **Genuine startup coupling in `examples/workspace-board` (must remain `split_plan_admitted: false`):**
   - Even with precise root seeding, `examples/workspace-board` imports `Domain.Motion` and `Components.MotionLab` directly in `App.lp`: `App.initialState` eagerly evaluates `Domain.Motion.initial` during `lakeport_create`, and `l_App_app` embeds `.rodata` closure objects (`lean_closure_object` with `m_tag = 245`) pointing to `Components.MotionLab`. Booting `workspace-board` without `chunk-deferred.wasm` genuinely traps at `lp_init`; `admitSplitPlan` therefore rightly rejects progressive mode for `workspace-board` and selects `verified-eager-joint`.
3. **Binaryen `wasm-split` defined-function index offset:**
   - When a Wasm binary has no `name` custom section (standard Emscripten output unless `--profiling-funcs` is retained), Emscripten `.symbols` maps **Wasm function indices** (`numFuncImports + defIdx`), whereas Binaryen `wasm-split --split-funcs` and `--placeholdermap` use **defined-function indices** (`defIdx = funcIdx - numFuncImports`). Offsetting by `ft.numFuncImports` when `!ft.hasNameSection` aligns `--split-funcs` and placeholder-map resolution with the exact Wasm function indices.
4. **Post-link `wasm-opt` function-index skew in `--release`:**
   - In `WebBuild.lean`, `--release` ran `wasm-opt -Oz --strip-debug` after moving `app_lp2.js.symbols`. `wasm-opt` dead-code-eliminated and renumbered functions (`~11,377` down to `7,444`), leaving `app_lp2.js.symbols` out of sync so `wasm-split` split stale indices and trapped on startup. Passing `--profiling-funcs` to `em++` in `Toolchain.ldflagsWasmRelease` and `--symbolmap={symMoved}` to `wasm-opt` in `WebBuild.lean` writes synchronized post-optimization indices while `--strip-debug` still strips the `name` section from shipped `.wasm`.
5. **Clang `-O1` `GlobalOpt` static function-pointer devirtualization in C shim:**
   - In `lp_web_deferred_shim.c`, storing weak `lakeport_activate_deferred` in a non-`volatile` `static` pointer allowed Clang `-O1` to constant-fold an `if (g_lp_deferred_activator)` check inside `lp_web_root_step` into a direct `call $lakeport_activate_deferred`, pulling the deferred graph into `lp_step`'s static call closure in debug builds. Declaring `g_lp_deferred_activator` `static volatile` preserves the runtime indirection until `lp_activate_deferred` is explicitly called after `chunk-deferred.wasm` is instantiated.

---

## 2. Soundness Architecture & Multi-Kernel Formal Proofs

### 2.1 Escape-Closed Wasm Call & Indirect-Table Analysis (`WasmSplit.lean`)

To decide soundly whether `core.wasm` can execute startup and core `/` interactions while every deferred function slot holds a trapping placeholder (`lakeport_placeholders`), `WasmSplit.lean` now parses and verifies:

- **Section 6 (`Global`), Section 7 (`Export`), Section 8 (`Start`), Section 9 (`Element`), Section 10 (`Code`), and Section 11 (`Data`):**
  - Maps exact element-segment slot indices `slot ↦ funcIdx` (`elemSlotFuncs`).
  - Scans `.data` segments and `i32.const` globals for potential indirect-table slot references (`dataSlotFuncIdxs`) and specifically identifies static 32-bit `lean_closure_object` headers (`m_rc == 0`, `m_tag == 245`, `m_other <= arity <= 64`, `elemSlotFuncs[m_fun] = funcIdx` in `closureDataSlotFuncIdxs`).
  - Scans every defined function's Wasm bytecode (`parseCodeBodyCalls`) for both direct `call` targets (`directCalls`) and `i32.const <slot>` / `ref.func` materializations into `elemSlotFuncs` (`indirectSlotCalls`), failing closed (`callGraphComplete := false`) on any dynamic table mutation opcode (`table.set`, `table.copy`, `table.init`, `table.grow`, `table.fill`) or truncated/unknown instruction encoding.
  - Refines integer-constant slot collisions (`refineWasmTableByModuleGraph`) using the verified Lean module import DAG (`moduleOrder`, `moduleDeps`): internal Lean module symbols (`l_<Mod>_...`, `_init_l_<Mod>_...`) can only be referenced from callers whose reflexive-transitive module import closure contains `<Mod>` or from `.data` `lean_closure_object` headers (`m_tag == 245`).
- **`computeInitRoots` & `computeInitReachable`:**
  - Seeds `startFuncIdx`, all non-deferred Wasm exports (`coreExportedFuncIdxs`), `globalFuncRefs`, `dataSlotFuncIdxs`, and all `isProtectedSymbol` C/Lean runtime & `initialize_*` functions (excluding `lakeport_activate_deferred` / `lp_activate_deferred`), then computes the bounded transitive closure over `directCalls ∪ indirectSlotCalls`.
  - Crucially, Lean module initializers (`initialize_Domain_Analytics`, `initialize_Components_AnalyticsStudio`) remain **protected in `core.wasm`**: in Lean 4.35, `initialize_<Mod>` only registers `lean_obj_once` cells without calling `_init_l_<Mod>___closed__k` or `l_<Mod>_*` unless evaluated, and any eager top-level `init` effect inside `initialize_<DeferredMod>` appears as a direct call edge from `initialize_<DeferredMod>`, automatically pulling its callee into `initReachable` and causing `admitSplitPlan` to fail closed if deferred!

### 2.2 Six-Kernel Verified `admitSplitPlan` Theorems

`admitSplitPlan (plan : SplitPlanSpec) : Bool` checks 7 conjunctions (`callGraphComplete`, non-empty `deferredFuncs`, root coverage `initRoots ⊆ initReachable`, disjointness `deferredFuncs ∩ initReachable = ∅`, direct-edge closure, indirect-slot escape closure, and `placeholderTargets ⊆ deferredFuncs`), backed by 11 replayed theorems in `REQUIRED_SPLIT_GUARD_SUBJECTS`:

1. `admitSplitPlan_sound_roots_covered` (0 axioms)
2. `admitSplitPlan_sound_disjoint` (0 axioms)
3. `admitSplitPlan_sound_init_closed` (0 axioms)
4. `admitSplitPlan_sound_indirect_closed` (0 axioms)
5. `admitSplitPlan_sound_no_deferred_reachable` (0 axioms — proves over `inductive ReachableFromInit` that **no** arbitrary multi-step interleaving of direct calls and indirect-slot escapes from `initRoots` can ever reach `deferredFuncs`)
6. `admitSplitPlan_sound_placeholder_safe` (`Quot.sound`, `propext`)
7. `admitSplitOutcome_required_failure`, `admitSplitOutcome_required_success`, `admitSplitOutcome_auto` (`propext`)
8. `makeSplitStartupDescriptor_rejects_bad_digest`, `makeSplitStartupDescriptorForMode_rejects_bad_digest` (`Classical.choice`, `Quot.sound`, `propext`)

### 2.3 Definitional (`rfl`) Deferred Route Activation in Lean (`examples/progressive-split-demo`)

To keep `/` decoupled from `/analytics` in compiled Lean without any JS application logic or `sorry`:
- `Deferred.Surface` (core) defines the lightweight `DeferredSlot` view/summary record; `App.lp` (core) renders `/` directly from `Domain.Overview` and renders `s.deferred`'s `AttributeView` on `/analytics` when populated, issuing `NavCmd` on route links.
- `Domain.Analytics` and `Components.AnalyticsStudio.lp` (`chunk = "deferred"`) implement proved cohort retention/ARR forecasting math (`retentionPct_le_100`, `applyAnalyticsEvent_verified`, `initSlot`) and the `.lp` TSX Analytics Studio view.
- `Entry.lean` exports `@[export lakeport_activate_deferred] def activateDeferred`, which upgrades `Session2.Spec.producer.prepare` to `deferredPrepare` while preserving `(upgradeSpec base).producer.view = base.producer.view` (`rfl`) and `(upgradeSpec base).commandImage = base.commandImage` (`rfl`), transporting `Session2.State`'s dependent proof fields (`machineInvariant`, `viewCoherent`, `hostEpochCoherent`, `writeGenerationBound`, `heldEncodable`, `genesisAppCommit`) with zero axioms and zero `sorry`.
- In `boot.mjs`, `mount()` at `/` loads only `core.wasm`. When a `NavCmd`, `popstate`, or initial deep link targets `/analytics` (`routeRequiresDeferred(url) === true`), `#ensureRouteReady` calls `ensureDeferredLoaded()`, SHA-256 verifies and instantiates `chunk-deferred.wasm` (patching the shared `WebAssembly.Table`), invokes `lp_activate_deferred`, and dispatches the route change into Lean Wasm.

---

## 3. Observed Manifests & Transfer Size Comparison

All artifacts are preserved under `/home/ubuntu/.cache/lakeport/tasks/lazy-split-wasm-20261126` (built with `LAKEPORT_JOBS=2`, zero `/dev/shm` usage, `MemAvailable: 42–45 GiB >= 16 GiB`, disk free `59–60 GiB >= 10 GiB`).

### 3.1 Manifest Admission Summary

| Bundle | Build Flags | `splitting_mode` | `loading_mode` | `split_plan_admitted` | `split_function_count` | `placeholder_count` | `/analytics` (or `/motion`) `chunks` |
|---|---|---|---|---|---:|---:|---|
| `progressive-nosplit-dist` | `--no-split` | `"eager-core"` | `"eager-core"` | `false` | `0` | `0` | `["core"]` |
| `progressive-split-dist` | `--split` | `"wasm-split-deferred"` | **`"progressive-deferred"`** | **`true`** | **`152`** | **`138`** | `["core", "deferred"]` |
| `progressive-release-split-dist` | `--release --split` | `"wasm-split-deferred"` | **`"progressive-deferred"`** | **`true`** | **`140`** | **`135`** | `["core", "deferred"]` |
| `workspace-board-split-dist` *(control)* | `--ssg --split` | `"wasm-split-deferred"` | `"verified-eager-joint"` | `false` | `80` | `68` | `["core"]` |

### 3.2 Initial `/` Wasm Transfer vs Deferred Chunk Bytes (`examples/progressive-split-demo`)

Both CLI manifest byte counts (`SizeReport.lean`) and standardized Node `zlib` (`gzip` level 9, `brotli` quality 11) wire byte counts are reported below:

| Mode & Artifact | Raw Bytes | Manifest Gzip | `zlib` Gzip-9 | Manifest Brotli | `zlib` Brotli-11 | SHA-256 |
|---|---:|---:|---:|---:|---:|---|
| **Debug `--no-split` monolithic `app_lp2.wasm`** | `3,100,123` | `478,837` | `486,363` | `451,110` | `336,213` | `fb7855b9ff9c5b07a08b2914983ce6cb74325c7b2ebcbb6d2510c3e89241d901` |
| **Debug `--split` initial `core.wasm`** | `3,066,372` | `471,741` | `477,768` | `444,682` | `331,005` | `4c13cfd3e2886cc9ea3ef495a824f0e55e1cb713a4cf1141b0baa03c720c8304` |
| **Debug `--split` lazy `chunk-deferred.wasm`** | `38,525` | `8,808` | `9,029` | `8,631` | `6,757` | `6da0d4f867b7ad32d167c6d0211742da10ef312ee321b4fa154d69e772b83743` |
| **Debug `--split` `placeholders.map`** | `1,109` | — | `522` | — | `421` | `a9e7f00ead934ee1c58546e50091e25fb8fa757cf21a54a14d8f263da59a205c` |
| **Debug `--split` initial `/` Wasm delta vs `--no-split`** | **`-33,751`** | **`-7,096`** | **`-8,595`** | **`-6,428`** | **`-5,208`** | — |
| **Release `--release --split` monolithic `app_lp2.wasm`** | `2,325,946` | — | `445,889` | — | `316,098` | `f9d815184f6af50c3cad43ee235939225c164e44c2855ab37169e5d4fbfb3cf2` |
| **Release `--release --split` initial `core.wasm`** | `2,365,412` | `432,723` | `442,025` | `308,500` | `308,500` | `38da6320c47abdcbba318d7316b79ea5bc16db37dd95d04114f673cf8e509a44` |
| **Release `--release --split` lazy `chunk-deferred.wasm`** | `18,469` | `6,292` | `6,436` | `5,096` | `5,096` | `c85e09f442e66a102458820fb03ebb5f246b35b23a2729b29ab326a5876c96d6` |
| **Release `--release --split` `placeholders.map`** | `1,349` | — | `527` | — | `451` | `381ebf885e9f8c35ebe449be90265218378d2a2b0dc8408ea14406fca4ad3e84` |
| **Release `--release --split` initial `/` Wasm delta vs monolithic** | `+39,466` *(raw)* | — | **`-3,864`** | — | **`-7,598`** | — |

> **Honest note on `--release --split` raw vs compressed size:** In `--release`, `core.wasm` removes `140` deferred code bodies (`16,795` code bytes) while Binaryen `wasm-split` adds cross-module `lp_split_*` export/import descriptors so `chunk-deferred.wasm` can call shared Lean/runtime primitives in `core.wasm`. Those repetitive `lp_split_*` ASCII export strings add `+39,466` raw bytes vs post-`wasm-opt` monolithic `app_lp2.wasm`, but compress tightly under Deflate/Brotli, yielding a net **`-3,864` B gzip-9 / `-7,598` B brotli-11** reduction on initial `/` wire transfer (`-7,147` B brotli-11 even after including the `451` B `placeholders.map`).

---

## 4. Verification Matrix & Provenance Receipts

| Gate | Target / Suite | Result | Details |
|---|---|---|---|
| **6-kernel formal proof audit** | `tools/proof-audit/audit.py --bundle required_split_guards` | **6/6 PASS (`rc=0`)** | `leanchecker` (24.1s), `leanchecker-paranoid` (28.3s), `lean4lean` (42.0s), `nanoda_bin` (19.5s), `con-leche` (37.1s), `con-ron` (19.4s); 11/11 required subjects, 5,314 declarations, zero `sorryAx`, zero extra axioms. |
| **Node + virtual DOM + Chromium + Firefox (`--split`)** | `packages/lakeport-cli/tests/progressive_split_lean_e2e.test.mjs` | **4/4 PASS** | Boot at `/`: `1` `core.wasm` fetch, `0` `deferred` fetches, `0` `app_lp2.wasm` fetches; click `/analytics`: `1` `deferred` fetch, `138` placeholders patched, exact DOM/state parity vs `--no-split`; 404 & 1-byte tamper fail closed on `/analytics` with `0` monolithic fallback fetches. |
| **Node + virtual DOM + Chromium + Firefox (`--release --split`)** | `packages/lakeport-cli/tests/progressive_split_lean_e2e.test.mjs` | **4/4 PASS** | Same full Node + Chromium 159 (CDP) + Firefox 159 (WebDriver BiDi) lazy-load & fail-closed suite on optimized `-Oz -flto` release split (`140` split funcs, `135` placeholders). |
| **Synthetic & unit split-loader suite** | `packages/lakeport-cli/tests/progressive_split_wasm.test.mjs` | **7/7 PASS** | Placeholder trapping before load, lazy table patching, idempotent concurrent `ensureDeferredLoaded()`, SHA-256 mismatch rejection. |
| **Control (`workspace-board` Node)** | `packages/lakeport-cli/tests/split_wasm_mount_actual.test.mjs` | **1/1 PASS** | `verified-eager-joint` (`split_plan_admitted: false`), 5-state differential & fail-closed tamper checks (`ACTUAL_SPLIT_MOUNT_PASS`). |
| **Control (`workspace-board` Chromium 159)** | `packages/lakeport-web/tests/wasm_startup_browser.test.mjs` | **11/11 PASS** | Emitted split auto-boot, gzip/brotli streaming, CSP, Service Worker, remount cancellation (`EMITTED_SPLIT_BROWSER_AUTO_BOOT_PASS`). |
| **Control (`workspace-board` Firefox 159)** | `packages/lakeport-web/tests/firefox_cross_browser.test.mjs` | **5/5 PASS** | Gecko WebDriver BiDi verified eager split auto-boot, 5-state parity, tamper/CSP refusal, and remount abort (`FIREFOX_EMITTED_SPLIT_AUTO_BOOT_PASS`; 3 unrelated `KeyedReorderRoot` cases skipped). |

### Preserved Evidence Artifacts (`/home/ubuntu/.cache/lakeport/tasks/lazy-split-wasm-20261126`)

| Artifact | SHA-256 |
|---|---|
| Rebuilt CLI `packages/lakeport-cli/bin/lakeport` (`91,010,936` B) | `8e88d970a1c6f6a3f84c6fe61723ca1987f842214cae9e484b4fbff415927166` |
| `progressive-split-dist/hydration-manifest-2eb6eed032bf311d00c52b6a4d46a6f27200c795cb75671b3362ac7e23734510.json` | `2eb6eed032bf311d00c52b6a4d46a6f27200c795cb75671b3362ac7e23734510` |
| `progressive-release-split-dist/hydration-manifest-d00cefa2fcb369b57770f0df6537a88f8fa7fc106257609e9baed34f689fac90.json` | `d00cefa2fcb369b57770f0df6537a88f8fa7fc106257609e9baed34f689fac90` |
| `progressive-nosplit-dist/hydration-manifest.json` | `eccc58c65d442ecd18c5d4a0ead8f5ee68bc1688c07b36b74542d38f9df4c8b8` |
| `workspace-board-split-dist/hydration-manifest-e8366c14d81d8e772f792c87bd7b1cea9911c8590ea43942c70862877b78e772.json` | `e8366c14d81d8e772f792c87bd7b1cea9911c8590ea43942c70862877b78e772` |
| `proof-audit-evidence/bundles/required_split_guards.json` | `7b259b13bb055cbf11e5ab259a2e6d4ed6fbdbe4f94b205c2cf4eb5c758922cf` |
| `proof-audit-evidence/run-result.json` | `d1d25a2638d35f43f1757f6ebd30265ddbc7525734366c2a7bd5c35bc280d1cb` |

### Explicit Trust Boundary

1. `admitSplitPlan` formally proves startup isolation over the extracted `SplitPlanSpec` (`initRoots`, `callEdges`, `indirectEdges`, `deferredFuncs`, `placeholderTargets`); the Wasm binary section parser, Lean module-graph refinement (`refineWasmTableByModuleGraph`), Binaryen `wasm-split` binary emitter, Emscripten JS glue, and browser Wasm engines remain trusted toolchain/platform components, bounded empirically at build time by `verifyCoreOnlyStartupInNode` and at test time by real Chromium/Firefox e2e suites.
2. SHA-256 digests pin `core.wasm`, `chunk-deferred.wasm`, `placeholders.map`, and `factory.mjs` to the trusted emitted HTML descriptor and fail closed on network corruption or mismatch without falling back to monolithic Wasm or JS application logic.
