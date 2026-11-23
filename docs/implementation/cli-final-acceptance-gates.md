# Final-Binary CLI Acceptance Gates & Lean 4.35 Header Parser Verification

## 1. Executive Summary & Provenance

This note records the independent challenge of the `fdaf681d` Lean 4.35 header import scanner, the minimal official-parser repair, the observed final CLI build capture, and completion of the deferred **FINAL-BINARY** CLI acceptance gates on branch `t3/finish-cli-acceptance-gates` (worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3`, branched from prepared parent `aca21af8`).

### Owned Commits & Scope
| Commit | Category | Scope |
|---|---|---|
| `aca21af8` | Prepared parent | Integrates original `d287` plus reviewed CLI commits (`73aea9c8`, `70f804cb`, `b2ab69d1`, `fdaf681d`, `44145305`) and web `143ec4ce`/`8f3dcaac`. |
| `2fc63f99` | **Owned CLI parser repair + focused tests** | Replaces manual `scanLeanHeaderImports` and brittle `splitModule` line-trimming heuristics in `packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean` with official `Lean.Parser.parseHeader`; adds 39-case differential test `packages/lakeport-cli/tests/lean_header_import_scanner_test.lean`; extends `packages/lakeport-cli/tests/cli_scheduling_integration_test.py` with comment-split import, productive Lean 4.35 header, `dom-renderer.mjs`, `lakeport-proof-admission/2`, and v5 stamp checks. |
| *(follow-up test+docs commit)* | **Owned test isolation fix + this evidence note** | Isolates `InitProbeMod` leaf audit vs stock `lean` downstream import elaboration in `packages/lakeport-cli/tests/cli_scheduling_integration_test.py`, ensures `adm-batch-settle` runs at bounded `LAKEPORT_JOBS=2, LAKEPORT_LEAN_JOBS=2`, and adds this unnumbered evidence note (`docs/implementation/cli-final-acceptance-gates.md`). Both files are outside `lakeport-cli-sh`'s input closure (`build.sh`, `c/`, `src/`), so `exact-input-closure-reuse` stays valid without relabeling the binary's `sourceSha`. |

### Final CLI Binary & Observed Capture Provenance
- **Final CLI binary:** `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport`
  - **SHA-256:** `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`
  - **Size:** `89,433,912` bytes (`lakeport 1.0.0 (Lean 4.35.0 native ELF)`)
  - **Captured clean `sourceSha`:** `2fc63f994cee405019a9b581ee23be10899bfc10` (**preserved verbatim; never relabeled to any later test/docs commit**)
  - **CLI input closure (`lakeport-cli-recipe-v1`, 61 files under `packages/lakeport-cli/{build.sh,c,src}`):** `383d2d630701ccbfb5f6725ba8dfedeca5ecfe6f59f2a4b30e2dc6729a7a04c2` (`changedDuringBuild: false`, `closureDirty: false`)
  - **Web runtime assets (`packages/lakeport-cli/web-runtime` + `packages/lakeport-web/host`, 14 files):** `8038b91610bd539ecc0527da87d28c3bb4ea53d449fa6c1fc26d132ba7f0220e` (`changedDuringBuild: false`)
    - `boot.mjs`: `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1`
    - `dom-renderer.mjs`: `6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19`
    - `hydration-scheduler.mjs`: `24df5a195df34939ebe2aa1b4d19ee8ade85f1aafe51005081f2fa1c663270ba`
- **Observed build receipt (`lakeport-cli-build-receipt/2`):**
  - Path: `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build-receipt-v2.json`
  - SHA-256: `bd6a062c0b7293307fada42e70271df203d85f319957b85c1a00430119484fc7`
  - Capture: `exitCode=0`, `durationMs=547727.6` (`548.28s` wrapper wall), `peak_child_rss=1857.24 MiB`, logs preserved at `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/capture-work/build-capture-logs/capture-1795392403199-1095579-h8dpxi/{stdout,stderr,combined}.log`.
  - Preserved build/olean outputs: `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build`.
- **Toolchain overlay manifest (read-only reuse):**
  - Path: `/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json`
  - SHA-256: `299c6f296959c4d0a45b9a030edf6129695dfdb5cb82e225490159a36ef0c5ad`
  - Compiler executables: `lean` 4.35.0 (`bf8d54e4...`), `leanc` clang 23.1.0 (`1e0b0755...`).

### Explicit SDK / Renderer Boundary (Component-Level Acceptance Only)
- Prepared parent `aca21af8` includes newer renderer sources (`1eff0fd4` / `cfbd5b19`, `BaseIndex`), whereas the active prebuilt 220-module Entry2+Style SDK closure at `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure` (receipt SHA-256 `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8`) matches the clean reviewed tree `/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4` (`44145305`).
- To avoid mixing new renderer IR with the prior 220-module archive or bypassing strict source-hash matching, **every CLI integration and framework test below pins:**
  - `LAKEPORT_REPO=/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4` (read-only 220-module SDK source tree; never mutated)
  - `LAKEPORT_CLI_DIR=/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli` (current CLI web runtime, verified byte-for-byte identical to `t3-aad236e4`: `8038b916...`)
  - `LAKEPORT_TOOLCHAIN_CONFIG=/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json`
- **Honest scope statement:** These results prove **final-binary CLI component acceptance** against the prior 220-module Entry2+Style SDK closure. They do **NOT** constitute new-renderer (`1eff0fd4`/`cfbd5b19`) full-framework, Wasm, or browser acceptance, which is owned by the independent renderer lane.

---

## 2. Independent Challenge of `fdaf681d` Header Scanner & Official-Parser Repair

### 2.1 Empirical Failures Proven Against `fdaf681d`'s `scanLeanHeaderImports`
Before editing any code, 31+ Lean 4.35 source files were tested differentially across (1) `fdaf681d`'s hand-written `scanLeanHeaderImports`, (2) Lean 4.35's official `Lean.Parser.parseHeader`, and (3) actual `lean -j1` compilation.

**15 compiling valid Lean 4.35 programs failed under `fdaf681d`'s manual scanner** (while `Lean.Parser.parseHeader` matched `lean -j1` 100%):

| Failure Class | Count | Valid Compiling Lean 4.35 Examples | `fdaf681d` Output | Official `parseHeader` | Impact in `LeanCompile.lean` |
|---|---:|---|---|---|---|
| **Dropped dependencies** (comments or newlines between modifiers and `import` / module name) | 9 | `public /- comment -/ import ModA`, `public /- outer /- inner -/ outer -/ import ModA`, `public /- c1 -/ meta /- c2 -/ import /- c3 -/ ModA`, `public\nimport ModA`, `public\nmeta\nimport\nModA`, `meta\nimport ModA`, `public -- comment\nimport ModA`, `import\nDepA`, `import all\nModPriv` | `[]` | `["ModA"]` / `["DepA"]` / `["ModPriv"]` | Missing edge in DAG -> out-of-order wave scheduling, missing `depPairs` invalidation, and missed transitive proof/axiom propagation on split modules. |
| **Invented fake dependencies** (multiple imports or declarations on one line) | 4 | `import DepA import DepB`, `public import ModA public import ModB`, `import DepA def x := aVal`, `import DepA /-- doc -/ def x := aVal` | `["DepA","import","DepB"]`, `["ModA","import","ModB"]`, `["DepA","def","x",":=","aVal"]`, `["DepA","def","x",":=","aVal"]` | `["DepA","DepB"]`, `["ModA","ModB"]`, `["DepA"]`, `["DepA"]` | False missing-import rejection or bogus DAG edges on valid single-line Lean files. |
| **Unnormalized guillemet identifiers** | 2 | `import «DepA»`, `import Sub.«Mod»` | `["«DepA»"]`, `["Sub.«Mod»"]` | `["DepA"]`, `["Sub.Mod"]` | Fails lookup against normalized `allm` module names (`DepA`, `Sub.Mod`), causing false missing-import errors or dropped edges. |

Two additional defects were proven:
1. **Invalid header false acceptance:** `/--/\nimport DepA` fails to compile in Lean 4.35 (`official = []`), whereas `fdaf681d` falsely returned `["DepA"]`.
2. **Brittle `splitModule` heuristic in `LeanCompile.lean`:** `((stripLeanComments src).splitOn "\n").any (fun line => strTrim line == "module")` missed valid single-line `module public import ModA` (failing to prune/track split companions) and could false-positive on body lines containing `module`.

### 2.2 Narrow Repair (`2fc63f99`)
- **`packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean`:**
  - Added `import Lean.Parser.Module` and `LeanHeaderInfo` / `parseLeanHeaderInfo` delegating directly to Lean 4.35's official `Lean.Parser.parseHeader` (verified standalone with zero `LEAN_PATH` required; 250 calls in `58 ms`).
  - Extracts normalized module names via `id.toStringWithSep "." false` with exact 1-based `(pos.line, pos.column + 1)` source positions.
  - Replaced `scanLeanHeaderImports` in `stepGraph` and replaced both `splitModule` line-trimming heuristics in `pruneModuleArtifacts` and `stepCompileLean` with `(← parseLeanHeaderInfo ...).isModule`.
- **`packages/lakeport-cli/src/LakeportCli/Build/ProofAudit.lean`:**
  - Independently audited `tarjanDfs`, `collectModuleArtifactDigests`, `validateAdmissionReceiptJson`, and the `lakeport-proof-audit-response/2` envelope; no defects found, no edits required.
- **Focused Tests Added:**
  - `packages/lakeport-cli/tests/lean_header_import_scanner_test.lean`: 39-case differential test (positive Lean 4.35 modifier/comment/newline/guillemet/single-line forms + negative/boundary cases) plus exact 1-based line/column position assertions.
  - `packages/lakeport-cli/tests/cli_scheduling_integration_test.py`: Added `transitive_unused_private_axiom_comment_split_import` (rejects transitive unused private axiom imported via `public /- comment -/ import`), `productive_lean435_headers_cold_warm` (compiles and cold/warm caches real `module` + `public /- ... -/ import` + `public\nmeta\nimport` + guillemet `import «Dep»` + single-line `import ... def ...`), plus `dom-renderer.mjs`, `lakeport-proof-admission/2`, and `lakeport-lean-stamp/5` assertions.

---

## 3. Empirical Trust-Boundary Diagnosis (`ProofAudit` `loadExts=false` vs Stock `lean`)

During the initial Gate 1 run on final binary `5038da19...`, all 10 negative admission canaries passed (including `transitive_unused_private_axiom_comment_split_import`), while the previously-unrun assertion `assert not init_marker.exists()` in `harmless_and_legit_extern` tripped.

Isolated command-by-command diagnosis proved the exact boundary:
1. `lean InitProbeMod.lean` alone: `init_marker.exists() == False`.
2. `lakeport __proof-audit ... InitProbeMod` alone: `init_marker.exists() == False` (`ProofAudit` calls `importModules ... (loadExts := false)`, strictly NOT executing `initialize` hooks).
3. Stock `lean` compiling downstream non-`module` `App.lean` (`import InitProbeMod`) and `LakeportAppRoot.lean`: `init_marker.exists() == True` — stock Lean 4's frontend executes imported `initialize` hooks during elaboration of downstream non-`module` importers.

**Test fix & documented boundary:**
- `cli_scheduling_integration_test.py` now compiles and audits `InitProbeMod.lean` as a leaf module in `harmless_and_legit_extern` and also invokes `lakeport __proof-audit` directly on `InitProbeMod`, proving `ProofAudit` satisfies `loadExts=false` non-execution (`v2` envelope + `not init_marker.exists()`).
- Additionally, `adm-batch-settle` (same-batch proof failure + slow clean sibling settling) now explicitly runs with `LAKEPORT_JOBS=2, LAKEPORT_LEAN_JOBS=2` + lock release assertions even when `LAKEPORT_TEST_MAX_JOBS=1` caps the other suites.
- **Explicit trust boundary:** `ProofAudit` never runs `initialize` hooks when auditing compiled `.olean` artifacts, whereas stock `lean` compile-time elaboration of untrusted imported modules with `initialize` / metaprograms remains part of Lean's compiler trust boundary (outside `ProofAudit`).

---

## 4. Final-Binary Verification Matrix (Pass / Fail / UNRUN)

> **Timing & Statistical Honesty Note:** All durations and RSS figures below are **single-run raw observations** collected under live shared-host contention (`EMCC_CORES=1`, `LAKEPORT_JOBS=1` except where explicitly bounded to `2` for settling/precedence). They are **NOT** statistical `p50`/`p95` benchmarks. In particular, `build.object_cache_inputs_and_tamper` (`223.233s`) includes a cold single-core Emscripten `musl` libc sysroot cache build inside the isolated `LAKEPORT_TASK_DIR`.

### 4.1 Executed Gates (All PASS on Final Binary `5038da19...`)

| Gate / Check | Status | Pre-Launch Headroom (Host / Cgroup) | Single-Run Wall / Peak Child RSS | Receipt / Artifact Path & SHA-256 |
|---|---|---|---|---|
| **Observed CLI Build Capture** (`capture-build --recipe lakeport-cli-sh --source-sha 2fc63f99...`) | **PASS** | `45.87 GiB` / `25.06 GiB` | `548.28s` (`547727.6 ms`) / `1857.24 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build-receipt-v2.json` (`bd6a062c0b7293307fada42e70271df203d85f319957b85c1a00430119484fc7`) |
| **Unit 0a: Strict Receipt Validation** (`validateCliBuildReceipt`, `requireFinal+ObservedCapture+LiveBinary+LogFiles`) | **PASS** | N/A (lightweight) | `< 1s` | `exact-commit` on `2fc63f99`; re-validated as `exact-input-closure-reuse` + `exact-match` runtime assets (`runtimeAssetsDrift: false`) on final clean HEAD |
| **Unit 0b: Header Scanner Differential Test** (`lean -j1 --run packages/lakeport-cli/tests/lean_header_import_scanner_test.lean`) | **PASS** | `45.5+ GiB` / `24.0+ GiB` | `1.888s` / `1587.84 MiB` | 39/39 differential cases + exact 1-based line/col positions matched official `Lean.Parser.parseHeader` |
| **Unit 0c: Scheduler Budget Validator** (`lean -j1 --run packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean`) | **PASS** | `45.5+ GiB` / `24.0+ GiB` | `1.676s` / `492.85 MiB` | Executed against new `cli-build/olean` from `2fc63f99` |
| **Unit 0d: Direct `__proof-audit` Self-Check** (`lakeport __proof-audit ... LakeportCli.Build.LeanScheduler`) | **PASS** | `45.5+ GiB` / `24.0+ GiB` | `0.427s` / `420.70 MiB` | `695` constants, `0` violations, std axioms `['Classical.choice', 'Quot.sound', 'propext']` |
| **Unit 0e: Direct `__proof-audit` 220-Module Entry2+Style Closure** | **PASS** | `45.5+ GiB` / `24.0+ GiB` | `1.846s` / `862.95 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/closure-220-proof-audit-v2.json` (`be4c7307a82d4af768d4201d14c699805564c858b9f2b4ca8831a80d2aec6c35`); `220` modules, `25,742` constants, `0` violations, `0` missing |
| **Gate 1: `cli_scheduling_integration_test.py --only invalid,graph,settling,admission`** (`LAKEPORT_TEST_MAX_JOBS=1`, `EMCC_CORES=1`, `LAKEPORT_REPO=t3-aad236e4`) | **PASS** | `46.27 GiB` / `22.10 GiB` | `251.824s` / `899.19 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/integration-tests-gate1/sched-run-6jfp34_u/receipt.json` (`750c95a2e3257b7f205b9e78195ffc6b5dd6228925eb763e3df91ab8185392d7`) |
| **Gate 2: `cli_scheduling_integration_test.py --only web,precedence,linux`** (`LAKEPORT_TEST_MAX_JOBS=1`, `EMCC_CORES=1`, `LAKEPORT_REPO=t3-aad236e4`) | **PASS** | `46.45 GiB` / `18.95 GiB` | `109.450s` / `894.80 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/integration-tests-gate2/sched-run-f2qx38_y/receipt.json` (`857aa902b6d470646da8a5d8de52a485ae5453d0c3983da9678f6dd45b8081af`) |
| **Gate 3a: `lakeport test --framework -k scheduler`** (`LAKEPORT_JOBS=1`, `LAKEPORT_LEAN_JOBS=1`, `EMCC_CORES=1`) | **PASS** | `46.48 GiB` / `18.60 GiB` | `0.860s` (`789 ms`) / `72.44 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/framework-tests/scheduler/evidence/test_compiler.json` (`ec1b7fd91e3353ea343ae20f5ec9bb1bb16331c0624c19f9dc8a3f606e935786`) |
| **Gate 3b: `lakeport test --framework -k object_cache`** (`LAKEPORT_JOBS=1`, `LAKEPORT_LEAN_JOBS=1`, `EMCC_CORES=1`) | **PASS** | `46.37 GiB` / `18.47 GiB` | `223.233s` (`223174 ms`) / `152.66 MiB` | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/framework-tests/object_cache/evidence/test_compiler.json` (`4df2fd321dbd130b938cf388979777178ba8debc50c32cb2f87d37d2f7e6184f`) |

#### Gate 1 & Gate 2 Detailed Coverage Verified
- **Gate 1 (`invalid,graph,settling,admission`):**
  - `[1/7] invalid`: 11 invalid `LAKEPORT_JOBS` / `LAKEPORT_LEAN_JOBS` cases + `build.sh` `/dev/shm` symlink refused before disk mutation (`rc=2`).
  - `[2/7] graph`: `self-import`, `two-cycle`, `missing-import` rejected with `0` `lean` subprocesses (`rc=1`).
  - `[3/7] settling`: Failing-first / slow-second real Lean wave (`LAKEPORT_LEAN_JOBS=2`): `9.017s`, `491.69 MiB`; `BbbSlow` settled, batch 1 & `AaaMid` not launched, no partial stamps, locks released, `0` lingering processes.
  - `[7/7] admission`: 12 canaries (`direct_sorry_no_warn_err`, `direct_admit`, `hmr_law_sorry`, `imported_custom_axiom`, `native_decide`, `macro_sorry`, `split_module_private_sorry`, `split_module_unused_private_axiom`, `transitive_unused_private_axiom`, `transitive_unused_private_axiom_comment_split_import`, `harmless_and_legit_extern`, `productive_lean435_headers_cold_warm`), plus `build web` sorry rejection, `adm-batch-settle` (`LAKEPORT_JOBS=2, LAKEPORT_LEAN_JOBS=2`), local companion & `.c` tamper rejection, shared-cache companion tamper rejection, cached receipt tamper rejection, `ProofAudit` `initialize` non-execution (`loadExts=false`), and live HMR previous-epoch retention.
- **Gate 2 (`web,precedence,linux`):**
  - `[4/7] web`: `LAKEPORT_JOBS=1` cold (`25.446s` / `894.75 MiB`) + warm (`12.477s` / `117.18 MiB`), 3 waves (`[Hmr, UtilA, UtilB] -> [App] -> [LakeportAppRoot]`), `lakeport-proof-admission/2`, exact runtime SHA-256 matches (`boot.mjs`, `dom-renderer.mjs`, `hydration-scheduler.mjs`), warm-cache invalid-env refusal.
  - `[5/7] precedence`: `LAKEPORT_JOBS=2` + `LAKEPORT_LEAN_JOBS=1` (`13.800s` / `116.84 MiB`), confirmed `Lean=1 (env:LAKEPORT_LEAN_JOBS)` and `emcc=2 (env:LAKEPORT_JOBS)`.
  - `[6/7] linux`: `LAKEPORT_JOBS=1` cold (`45.347s` / `894.80 MiB`) + warm (`11.700s` / `132.50 MiB`), native executable `--smoke` pass, `lakeport-lean-stamp/5` and `lakeport-proof-admission/2`.

### 4.2 Original Run's UNRUN Scope (See Parent Follow-Up in Section 6)
1. **48 other `lakeport test --framework` filters (of 50 total in `LakeportCli.TestCompiler`):** Intentionally UNRUN per scoped verification policy (no unfiltered `lakeport test --framework`):
   - **45 unrun unit filters:** `integration.starter`, `css.specificity_w3c`, `css.layers_cascade5`, `css.media`, `css.extended_media`, `css.optimized_media_query_negation`, `css.local_scoping_and_hash`, `css.native_chain`, `css.logical_selectors_and_attributes`, `lpcss.selector_predicate_binary`, `css.important_and_custom_props`, `css.declaration_comment_trivia`, `css.parse_errors_have_positions`, `css.tailwind_nesting_and_registrations`, `css.media_environment_vector`, `css.structural_selectors`, `css.placeholder_selectors`, `css.supports_grammar_and_metadata`, `lpcss.supports_binary`, `css.container_queries`, `lpcss.byte_exact_tiny`, `lpcss.keyframes_and_calc_round_trip`, `lpcss.reader_rejects_corruption`, `lpcss.registration_descriptors`, `lpcss.root_identities`, `css.checked_and_dir_selectors`, `lpcss.all_eleven_flags_compose`, `css.view_transitions_and_lpcss`, `utilities.resolve_and_expanded`, `utilities.order_and_media`, `tsx.lowering_and_source_maps`, `tsx.svg_lowering_and_diagnostics`, `wasm.split_multi_chunk_binaryen`, `project.desktop_variant_normalization`, `project.plugin_manifest_and_discovery`, `project.native_inputs`, `project.native_packaging_requires_app`, `project.plugin_web_staging`, `web_runtime.transports_media_plugins`, `web_runtime.hmr_action_log_and_effects`, `web_runtime.ssg_hydration_svg_pointer_drag`, `runtime.native_boundary`, `runtime.cli_io_boundary`, `mcp.protocol_docs_and_registry_unit`, `pipeline.vite_hooks_assets_env_tailwind_unit`.
   - **3 unrun non-unit integration/E2E filters:** `integration.external_package_and_negatives`, `integration.tailwind_v4_pipeline_and_dev_hmr_e2e`, `mcp.stdio_gateway_and_live_http_e2e`.
2. **New-renderer (`1eff0fd4`/`cfbd5b19`) full-framework SDK closure / Wasm / browser acceptance:** UNRUN here (owned by the independent renderer lane).
3. **Android / Apple / Windows / bare-metal remote hosts:** UNRUN (out of scope for this Linux CLI gate lane).

---

## 5. Trust Boundaries & Operational Hygiene

- **Unsigned local receipts:** Both `lakeport-cli-build-receipt/2` and `lakeport-proof-admission/2` (local stamp v5 / shared cache v5) are **unsigned local JSON** artifacts, NOT cryptographic attestations (SLSA/Sigstore). A same-UID host actor with write access who rewrites both an artifact and its receipt sits outside the local cache trust boundary.
- **Opaque foreign/runtime boundary:** Proof admission verifies Lean 4 kernel axioms (`Classical.choice`, `Quot.sound`, `propext` only, no `sorryAx` / `Lean.ofReduceBool` / custom axioms) over compiled `.olean` + split companions + generated `.c` digests, and does not verify C/JS/OS/browser runtime glue behind `@[extern]` or stock `lean` compile-time metaprograms (`initialize` in downstream non-`module` compilation).
- **Hygiene & Safety Checks:**
  - All scratch/temp work kept under `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122` (zero `/dev/shm` usage).
  - Lock order preserved (`pure-compile.lock` -> `lean-build.lock`), released cleanly after every unit.
  - Per-process peak child RSS stayed well below the `3 GiB` cap (max `1857.24 MiB` during full CLI build; max `899.19 MiB` across all CLI integration/framework gates).
  - Cgroup `oom_kill` count remained unchanged at `11` throughout.
  - Read-only sibling tree `/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4` (`44145305`, retained binary `53e267fe...`), prior receipts (`/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/`), and shared 220-module closure (`/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure`) remain completely untouched.

## 6. Parent Follow-Up: 36 Bounded Unit Cases

On 23 November, the parent ran eight additional bounded filters using the same
observed binary `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`
and its original source checkout/toolchain overlay. The first three filters run
in-process lowering, CSS/LPCS and utility checks; the additional project/pipeline
filters use file fixtures and small Node helpers. None launch a Lean/C compiler.
Both `LpTsx.lean` and `TestCompiler.lean` remain byte-identical to `2fc63f99`.
The only current CLI source differences from that revision are the later Setup
module and its embedded contract; this run does not cover those changes.

| Filter | Executed result | Raw `test_compiler.json` SHA-256 |
| --- | --- | --- |
| `tsx.` | 2/2 PASS | `eb4d5e959bae41971cfa4fe6abb824b12fce501b033c4a5681c711d13cc70d51` |
| `css.` (also matches `lpcss.`) | 27/27 PASS | `6ab6a64b2a292be14cdbf613cf08819fa7ff345f83debfffeca49ebab458ce8a` |
| `utilities.` | 2/2 PASS | `cb131665bceeb2d122fbb321c23fe00e9171c2df9456e595d130526e022daf9d` |
| `project.desktop_variant_normalization` | 1/1 PASS | `3567ec594aed1ed41ff693983538b2fa2b884a7d5559d800164c7ef3c457bff2` |
| `project.plugin_manifest_and_discovery` | 1/1 PASS | `2402df6f2225a4b174b2683712ad894c907667e683f19d668a0ea5d0a4e14968` |
| `project.native_packaging_requires_app` | 1/1 PASS | `6d72b45da8471dc3c96fa0185ed83aa9c2b3a3007a2ed6f2f0c93976572c79ba` |
| `project.plugin_web_staging` | 1/1 PASS | `86ccd810c8a7c6563834e947ba80a2fcb1d594941bebcba1b30778f3ba1ed741` |
| `pipeline.vite_hooks_assets_env_tailwind_unit` | 1/1 PASS | `675df7d49976949eaccea4af475b70c6caf419399e6c936fd1ae68c6192bd01f` |

Raw stdout/stderr, per-filter JSON and the component provenance summary are kept
under `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/pure-cli-filter-acceptance/`.
Each launch passed the host/ancestor-cgroup/disk resource guard and used isolated
disk-backed task directories. An initial timing wrapper failed before child
launch because `/usr/bin/time` was absent; the direct bounded runs above passed.
Peak RSS was not measured, and these single runs are not performance benchmarks.

Together with the original scheduler and object-cache filters, this supplies
passing evidence for 38 of the original binary's 50 framework cases. Twelve
remain unrun on that binary. This is not an unfiltered framework pass, acceptance
of the unapplied site-link candidate, or a current combined Setup/cache CLI build
receipt. The later source/SDK combinations still require their own verification.

The remaining filter named `mcp.protocol_docs_and_registry_unit` calls
`Inspect.inspectReachability` with `ensureCompiled := true`. Its name does not
make it safe to run during another owner's compiler wave. It remains queued with
the other compiler/native/Binaryen/web/integration cases.
