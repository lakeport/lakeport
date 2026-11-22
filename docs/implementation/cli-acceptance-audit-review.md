# Independent P0 CLI Acceptance Audit & Hardening Review

**Date:** 2026-11-22 (UTC)  
**Worktree / Branch:** `/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4` (`t3/cli-acceptance-audit`)  
**Audited Base Commit:** `c735b84a` (parent commit integrating `d287d7ee` over CLI scheduling `3e`/`b0`)  
**Scope:** Fresh independent P0 acceptance review of `ProofAudit`, `LeanCompile`, local/shared build caches, `/dev/shm` containment, `build.sh`, focused tests, and observed `lakeport-cli-build-receipt/2` provenance capture. No renderer, C host, DOM, benchmark harness (`tools/benchmarks/**`), CI workflow, or shared `.lakeport/toolchain.json` sources were modified by this reviewer.

---

## 1. Commit Separation & SDK / Runtime Component Binding

All commits layered on top of `c735b84a` are explicitly separated between **accepted web runtime dependency cherry-picks** and **owned CLI repair commits**:

| Commit | Category | Summary |
|---|---|---|
| `02f99119` | Accepted dependency cherry-pick (`143ec4ce`) | Web DOM composition preflight, SSE HMR supersession, SSG bootstrap checks (`boot.mjs` -> `8e6d279f...`, `dom-renderer.mjs` -> `9005c615...`). |
| `73aea9c8` | **Owned CLI repair** | Bind `.olean.private`/companion & `.c` SHA-256 digests into `lakeport-proof-admission/2` + v5 local/shared caches, harden subprocess envelope/timeout/env, harden closure companion/transitive-dep verification, harden multi-hop dangling `/dev/shm` symlink detection, expand unit & integration tests. |
| `70f804cb` | **Owned CLI repair** | Unlink dangling symlinks before `pathExists` in `TestCompiler.removeDirIfExists` (fixing `ENOTEMPTY` teardown after `/dev/shm` dangling symlink test). |
| `b2ab69d1` | **Owned CLI repair** | Replace cycle-unmemoized DFS in `ProofAudit.collectConstSummary` with linear `O(V + E)` Tarjan SCC collapsing (`tarjanDfs`). |
| `fdaf681d` | **Owned CLI repair** | Add `scanLeanHeaderImports` in `Build/LeanCompile.lean` to parse Lean 4.35 `module`, `prelude`, `public import`, `meta import`, `public meta import`, and `import all` headers. |
| `6ad2a3c7` | Accepted dependency cherry-pick (`8f3dcaac`) | Web `valueWrite=[0]` HMR input handoff fix + real browser SSE/IME supersession tests (`dom-renderer.mjs` -> `6bb71feb...`; `boot.mjs` unchanged `8e6d279f...`). |
| *(docs commit)* | **Owned review note** | This unnumbered review note (`docs/implementation/cli-acceptance-audit-review.md`); outside `lakeport-cli-sh`'s input closure so `exact-input-closure-reuse` stays valid. |

### Explicit SDK / Runtime Closure Alignment
- **Renderer commit `1eff0fd4` (`newBaseIndex`/`CompleteDiff`) is intentionally NOT included** in this worktree so SDK Lean sources remain bit-for-bit matched to the active 220-module Entry2+Style runtime closure (`/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure`, receipt SHA-256 `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8`).
- Verified read-only across all 220 rows of `closure/receipt.json`: **`220/220` `source_sha256` entries match the worktree `packages/...` sources** (`0` mismatches; 219 single-`.olean` modules + 1 split module `LakeportWeb.Wire.UInt32` with `ir`, `ir.sig`, `olean.private`, `olean.server`).
- **Web runtime assets bound into final `6ad2a3c7` capture:**
  - `packages/lakeport-cli/web-runtime/boot.mjs`: `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1`
  - `packages/lakeport-cli/web-runtime/dom-renderer.mjs`: `6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19`
  - `runtimeAssets.treeSha256` (14 files across `packages/lakeport-cli/web-runtime` and `packages/lakeport-web/host`): `8038b91610bd539ecc0527da87d28c3bb4ea53d449fa6c1fc26d132ba7f0220e`

---

## 2. Independent Audit Findings, Pre-Fix Empirical Reproductions & Repairs

### 2.1 Parent Static Concern CONFIRMED: `.olean.private` & Split-Companion Tamper Bypass (P0)
- **Pre-fix gap (`Build/ProofAudit.lean`, `Build/LeanCompile.lean` on `c735b84a`/`d287`):**
  - `ProofAudit` imported split modules (`importAll := true`, `setExporting false`), loading `.olean.private` during audit, **but** local stamp validation (`lakeport-lean-stamp/4`), shared cache validation (`lakeport-lean-cache/4`), admission receipts (`lakeport-proof-admission/1`), and `depPairs` hashed **only** `.olean` — never `.olean.private`, `.olean.server`, `.ir`, or `.ir.sig`.
- **Pre-fix empirical reproduction on `d287` binary** (`/home/ubuntu/.t3/worktrees/lakeport/t3-2449a4b1/packages/lakeport-cli/bin/lakeport`, SHA-256 `f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33`):
  - `[Repro A1]` Clean split-module `lakeport check`: `rc=0` (`16.16s`, `100.9 MiB`); stamp `admission` object contained only `olean_sha256` (no companion digests, no `c_sha256`, no `split_module` flag).
  - `[Repro A2]` Overwrote `PrivMod.olean.private` with `b"CORRUPTED_PRIVATE_COMPANION_BYTES"` while keeping `PrivMod.olean` untouched -> `d287` `lakeport check` returned **`rc=0`** (`38.83s`, `76.5 MiB`) via local stamp hit and **left `PrivMod.olean.private` corrupted on disk**.
- **Repair (`73aea9c8`):**
  - Added `ModuleArtifactDigests` and `collectModuleArtifactDigests` in `Build/ProofAudit.lean`: hashes `.olean`, enforces all-or-none companion presence across the 4 Lean 4.35 split artifacts (`ir`, `ir.sig`, `olean.private`, `olean.server`; partial 1..3 companion sets fail closed), and hashes `.c` whenever `!proofOnly`.
  - Bumped admission policy to `lakeport-proof-admission/2`, local stamps to `lakeport-lean-stamp/5`, and shared caches to `lakeport-lean-cache/5`; wired full `ModuleArtifactDigests` verification into BOTH local stamp hits and shared cache hits (removing any stray local companions before copy and re-validating after copy), added dependency companion digests to `depPairs`, cleaned all 4 companion extensions on miss/failure, and published `.admission.json` last in shared cache.

### 2.2 Generated `.c` Artifact Tamper Bypass (P0)
- **Pre-fix empirical reproduction on `d287` binary (`f042717e...`):**
  - `[Repro B]` Appended `/* TAMPERED_C_PAYLOAD */` to generated `App.c` while keeping `App.olean` untouched -> `d287` `lakeport check` returned **`rc=0`** (`7.98s`, `76.8 MiB`) via local stamp hit and **left `App.c` tampered on disk**.
- **Repair (`73aea9c8`):**
  - `mkAdmissionReceiptJson` and `validateAdmissionReceiptJson` now bind and verify `proof_only` and 64-hex `c_sha256` against the live `.c` file on disk on both local stamp and shared cache hit paths.

### 2.3 Transitive Axiom Traversal: Cycle-Poisoning Fix & Linear `O(V + E)` Tarjan SCC (P0)
- **Initial audit observation & live regression catch:**
  - `d287`'s `collectConstSummary` memoized nodes even when an in-stack cycle back-edge returned `{}` (potential memo poisoning in mutual-recursion/inductive cycles).
  - Our first fix (`73aea9c8`) skipped `memo.insert` whenever `hitCycle = true`. Live testing `__proof-audit` against `LakeportCli.Build.LeanScheduler` caught an immediate **180s timeout**: because Lean core inductives (`Nat`, `Eq`, `List`, etc.) are cyclic with their constructors, propagating `hitCycle = true` disabled memoization across nearly the entire environment graph.
- **Final repair (`b2ab69d1`):**
  - Replaced `collectConstSummary` with linear `O(V + E)` **Tarjan SCC collapsing** (`TarjanState`, `tarjanDfs` in `Build/ProofAudit.lean`). Every strongly connected component merges all member local summaries at its root (`low == idx`) and memoizes the exact SCC summary for every member.
  - **Measured speedup:** `LakeportCli.Build.LeanScheduler` dropped from `>180s` timeout to **`0.46s`** (`695` constants, `0` violations, `422.11 MiB` child peak RSS); full 220-module Entry2+Style closure audited in **`3.33s`** (`25,742` constants, `0` violations, `860.64 MiB` child peak RSS).

### 2.4 Lean 4.35 Split-Module Header Import Scanning Bug (`module` / `public import` / `public meta import`) (P0)
- **Empirical catch during integration Batch A (`transitive_unused_private_axiom`):**
  - `MidPrivMod.lean` started with Lean 4.35 split-module syntax:
    ```lean
    module
    public import DeepPrivMod
    public def okVal : Nat := deepVal
    ```
  - `Project.leanHeaderImports` (called at `Build/LeanCompile.lean:750`) handled `prelude` but NOT `module`, so it immediately terminated scanning at line 1 (`kw == "module"`), completely dropping `DeepPrivMod` from `MidPrivMod`'s dependency graph and `depPairs` cache key. `MidPrivMod` was scheduled in wave 0 before `DeepPrivMod.olean` existed and failed with `unknown module prefix 'DeepPrivMod'`.
- **Repair (`fdaf681d`):**
  - Added `scanLeanHeaderImports` in `Build/LeanCompile.lean` supporting `module`, `prelude`, `[public] [meta] import [all] <Mod>`, line/block comments, and guillemet identifiers, while stopping cleanly at body tokens (`public def`, `meta def`, `def`, doc comments).
  - *(Note: `Project.leanHeaderImports` in `Project.lean` has no other callers; left untouched to keep our edit footprint strictly inside owned CLI build files.)*

### 2.5 Runtime Closure Verification, Subprocess Fail-Closed Hardening & `/dev/shm` Containment
- **Runtime closure verification (`Build/LeanCompile.lean`, `73aea9c8`):**
  - `matchRuntimeClosureSdkModules` now verifies `.olean` + all recorded split companions via `verifyClosureRowLibArtifacts`, rejects stray unrecorded companion files on disk in `oleanBaseSource`, fails closed on missing/invalid `imports` arrays, and memoized-verifies transitive closure dependencies in Pass 2.
- **Subprocess isolation & envelope validation (`Build/ProofAudit.lean`, `73aea9c8`):**
  - Added `auditSubprocessSchema := "lakeport-proof-audit-response/2"` with strict `parseAuditResponseEnvelope` validating schema, policy, import mode, allowed-axiom set, and exact 1-to-1 module set match.
  - Wrapped `IO.appPath` and `IO.Process.output` in `try ... catch`, sanitized child env, enforced `/usr/bin/timeout --kill-after=5s 180s` and disk-backed `TMPDIR`, and added explicit `trust_boundary := "unsigned_local_cache_receipt_not_cryptographic_certificate"` to every admission receipt.
- **Dangling & multi-hop `/dev/shm` symlinks (`Toolchain.lean`, `73aea9c8`; `TestCompiler.lean`, `70f804cb`):**
  - Hardened `Toolchain.isDevShmPath` with segment-by-segment multi-hop `Ffi.isSymlink` + `Ffi.readLink` expansion so dangling symlinks (`/tmp/link -> /dev/shm/missing`) and relative chained symlinks are rejected even when `IO.FS.realPath` fails.
  - Fixed `TestCompiler.removeDirIfExists` to check `Ffi.isSymlink` before `pathExists`, preventing `ENOTEMPTY` when cleaning dangling symlink test fixtures. *(Same pattern exists in `Build/Common.lean:74`, `TestMcp.lean:44`, `TestPipeline.lean:31` — non-blocking unless dangling symlinks are placed inside build/test dirs; flagged here for follow-up.)*

---

## 3. Observed CLI Build Provenance (`lakeport-cli-build-receipt/2`)

**Never relabeled `lakeport.cli-build-receipt/1` as v2.** Both the final integrated capture (`6ad2a3c7`) and the preserved earlier-runtime capture (`b2ab69d1`, pre-`8f3dcaac`/pre-`fdaf681d`) were produced directly by `node tools/benchmarks/run-benchmark.mjs capture-build --recipe lakeport-cli-sh` using structured argv and overlay toolchain manifest `/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json` (SHA-256 `299c6f296959c4d0a45b9a030edf6129695dfdb5cb82e225490159a36ef0c5ad`).

### 3.1 Final Integrated Observed Capture (`6ad2a3c7` — Current Accepted Web Runtime)
- **Receipt path:** `/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/cli-build-receipt-v2.json`
- **Receipt SHA-256:** `63dd1b69cb8dd70de21610f9d7a0bc4f1d8120e1ae6c259b074237cd8fd5a6fc`
- **Schema / Capture Mode:** `lakeport-cli-build-receipt/2` / `observed-build-capture` (`eligibleForFinal: true`)
- **Captured Git HEAD (`sourceSha`):** `6ad2a3c7b85f9bb1d575766d501813ba1d4b6143` (`sourceTreeDirty: false`, `closureDirty: false`)
- **CLI binary path:** `/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4/packages/lakeport-cli/bin/lakeport`
- **CLI binary SHA-256 / size:** `53e267fe77ce183826e488cc376a37a0979f5291284575180066981d3a826844` (`89,442,104` bytes)
- **CLI input closure (`lakeport-cli-recipe-v1`, 61 files):** `10b5a1104a3d81e8b93b528c47fc21b501cd70e8879553b18d1f5b71e189605e` (`changedDuringBuild: false`)
- **Runtime assets closure (14 files, includes `143ec4ce` + `8f3dcaac`):** `8038b91610bd539ecc0527da87d28c3bb4ea53d449fa6c1fc26d132ba7f0220e` (`changedDuringBuild: false`)
- **Build observation:** `exitCode: 0`, `durationMs: 100207.563` (`101.00s` wrapper, `maxrss_mib=1857.54`, pre-launch `host_MemAvailable=45.16 GiB`, `strict_cgroup_headroom=16.22 GiB`), `cli-build/` preserved (`KEEP_BUILD_DIR=1`) at `/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/cli-build`.
- **Validator result (`validateCliBuildReceipt` with `requireFinal: true, requireObservedCapture: true, verifyLogFiles: true`):**
  - On `6ad2a3c7` (`allowInputClosureReuse: false`): `{"ok":true,"errors":[],"sourceBindingMode":"exact-commit","runtimeAssetBindingMode":"exact-match","runtimeAssetsDrift":false}`.
  - Post-docs-commit check (`allowInputClosureReuse: true`): verified immediately after committing this review note.

### 3.2 Preserved Earlier-Runtime Capture (`b2ab69d1` — Pre-`8f3dcaac` / Pre-`fdaf681d`)
- **Preserved receipt path:** `/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/cli-build-receipt-v2-b2ab69d1-pre-8f3dcaac.json` (SHA-256 `b2e4ffc3d3c2b89e6443d56c12313e95c709e8263cd1690139dce22565d893d3`)
- **Source / Binary:** `b2ab69d10fdbfff3e612d5fd913a88b86f9a0595`, binary SHA-256 `cefa8fa078bf166b4284fbb8dec77be2a604f35d61cf35566486cc7135f6d11b` (`89,446,200` bytes), `runtimeAssets.treeSha256` `5de848be609a89b80102f997b9421b571aa89ffb993451a825b83faebb24ff6d` (older `143ec4ce` `dom-renderer.mjs` `9005c615...`). Retained honestly as historical pre-`8f3dcaac` evidence; superseded by Section 3.1.

---

## 4. Verification Matrix, Resource Telemetry & UNRUN Inventory

> **Timing Censorship Note:** All durations below are **single-run raw observations**, NOT p50/p95 benchmarks. Concurrent agent activity and the 2026-11-22T22:54:20Z root bounded `memory.reclaim` (`8G`, `headroom 12.98 -> 21.00 GiB`, `file 30.32 -> 23.18`, `anon 9.49 -> 8.67`, `swap +~0.89 GiB`, `OOM=11` unchanged) censor concurrent timing claims.

### 4.1 Executed Checks (Passing)

| Check | Binary / Commit | Result | Single-Run Wall / Peak RSS | Pre-Launch Headroom (Host / Cgroup) |
|---|---|---|---|---|
| `validateCliBuildReceipt` (strict final, exact-commit) | `53e267fe...` (`6ad2a3c7`) | **PASS** (`ok: true`, `exact-commit`, `exact-match`) | `<1s` | N/A (Node hash check) |
| `lean -j1` type-check `Build/LeanCompile.lean` (`fdaf681d`) | `fdaf681d` | **PASS** (`exit=0`, 0 warnings) | `~15s` | `>= 16 GiB` |
| `lakeport test --framework -k scheduler` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`1/1 passed, 0 failed`) | `0.88s` / `72.10 MiB` | `45.21 GiB` / `17.77 GiB` |
| `lakeport test --framework -k object_cache` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`1/1 passed, 0 failed`) | `116.61s` / `73.95 MiB` | `45.21 GiB` / `17.77 GiB` |
| `lakeport __proof-audit ... LakeportCli.Build.LeanScheduler` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`695` consts, `0` violations, v2 schema) | `0.46s` / `422.11 MiB` | `44.94 GiB` / `17.51 GiB` |
| `lean -j1 tests/lean_scheduler_budget_validator.lean` | `cli-build/olean` (`b2ab69d1`) | **PASS** (`exit=0`, 3 std axioms only) | `1.93s` / `492.77 MiB` | `44.94 GiB` / `17.51 GiB` |
| `lakeport __proof-audit` 220-module Entry2+Style closure | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`220` mods, `25,742` consts, `0` viols, `0` missing; saved to `closure-220-proof-audit-v2.json` SHA `ea2d1d2a...`) | `3.33s` / `860.64 MiB` | `45.39 GiB` / `17.61 GiB` |
| `cli_scheduling_integration_test.py` `[1/7]` `invalid` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (11 invalid knob cases + `build.sh` `/dev/shm` symlink, 0 disk mutation) | part of Batch A | `44.84 GiB` / `17.07 GiB` |
| `cli_scheduling_integration_test.py` `[2/7]` `graph` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (self-import, 2-cycle, missing import rejected with 0 `lean` children) | part of Batch A | `44.84 GiB` / `17.07 GiB` |
| `cli_scheduling_integration_test.py` `[3/7]` `settling` | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`BbbSlow` settled, batch 1 & `AaaMid` not launched, locks released) | `8.79s` / `486.07 MiB` | `44.84 GiB` / `17.07 GiB` |
| `cli_scheduling_integration_test.py` `[7/7]` first 8 canaries | `cefa8fa0...` (`b2ab69d1`) | **PASS** (`sorry`, `admit`, `hmr_law_sorry`, `imported_custom_axiom`, `native_decide`, `macro_sorry`, `split_module_private_sorry`, `split_module_unused_private_axiom`) | part of Batch A (`899.11 MiB` peak) | `44.84 GiB` / `17.07 GiB` |

*(Note: between `b2ab69d1` and `6ad2a3c7`, `ProofAudit.lean`, `Toolchain.lean`, `LeanScheduler.lean`, and `TestCompiler.lean` were unchanged; only `Build/LeanCompile.lean` added `scanLeanHeaderImports` (`fdaf681d`) and web runtime assets received `8f3dcaac`.)*

### 4.2 Headroom-Gated UNRUN Post-`fdaf681d` Verification on Final Binary (`53e267fe...`)
Immediately after `capture-build` completed on `6ad2a3c7`, strict cgroup headroom in `app-t3code-agents.slice` measured **`15.08 GiB` (`< 16 GiB`)** (`host_MemAvailable=44.79 GiB`), so our pre-launch guard aborted launching new heavy Lean/compiler tests (and per policy we did not enter waiting/poll loops). The following targeted runs remain **UNRUN** on `53e267fe...` until strict cgroup headroom is `>= 16 GiB`:
1. `LAKEPORT_TOOLCHAIN_CONFIG=/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/toolchain.json LAKEPORT_SCHEDULING_TEST_ROOT=/home/ubuntu/.cache/lakeport/tasks/cli-acceptance-audit-20261122/integration-tests LAKEPORT_TEST_MAX_JOBS=1 python3 packages/lakeport-cli/tests/cli_scheduling_integration_test.py /home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4/packages/lakeport-cli/bin/lakeport --only invalid,graph,settling,admission` (verifies `fdaf681d` end-to-end on `transitive_unused_private_axiom` + `harmless_and_legit_extern` + post-fix local/shared `.olean.private` tamper rejection + local `.c` tamper rejection + imported `initialize` non-execution + HMR epoch retention).
2. `... --only web,precedence,linux` (real web cold/warm build with `8f3dcaac` assets, worker precedence, and real Linux native cold/warm build under v5 stamps/caches).
3. `lakeport test --framework -k scheduler` and `-k object_cache` re-confirmation on `53e267fe...`.

### 4.3 Explicitly UNRUN `lakeport test --framework` Filters
Per resource safety policy, unfiltered `lakeport test --framework` was **NEVER** executed. Beyond `build.scheduler_budget_settling_and_locks` and `build.object_cache_inputs_and_tamper`, the following 47 framework test entries in `TestCompiler.lean` are **UNRUN**:
- `integration.starter`, `integration.external_package_and_negatives`, `integration.tailwind_v4_pipeline_and_dev_hmr_e2e`
- `css.*` (all 19 CSS/Tailwind/media/view-transition filters)
- `lpcss.*` (all 7 binary LPCS filters)
- `utilities.resolve_and_expanded`, `utilities.order_and_media`
- `tsx.lowering_and_source_maps`, `tsx.svg_lowering_and_diagnostics`
- `wasm.split_multi_chunk_binaryen`
- `project.desktop_variant_normalization`, `project.plugin_manifest_and_discovery`, `project.native_inputs`, `project.native_packaging_requires_app`, `project.plugin_web_staging`
- `web_runtime.transports_media_plugins`, `web_runtime.hmr_action_log_and_effects`, `web_runtime.ssg_hydration_svg_pointer_drag`
- `runtime.native_boundary`, `runtime.cli_io_boundary`
- `mcp.protocol_docs_and_registry_unit`, `mcp.stdio_gateway_and_live_http_e2e`
- `pipeline.vite_hooks_assets_env_tailwind_unit`

---

## 5. Honest Trust Boundaries

1. **Logical / Kernel Boundary (`ProofAudit`):** `lakeport-proof-admission/2` verifies in Lean 4.35's kernel environment (`env.checked.get`, `importAll=true,loadExts=false,setExporting=false`) that every constant in each compiled module (public and private, including `.olean.private`) transitively depends only on `#[propext, Classical.choice, Quot.sound]`, with zero missing-constant frontiers and zero execution of imported `initialize` hooks. It does **not** formally verify Lean's kernel, `.olean` serializer, or C/Wasm codegen.
2. **Opaque FFI Boundary:** Legitimate `@[extern ...]` declarations are `ConstantInfo.opaqueInfo` whose Lean bodies use only standard primitives (`Inhabited.default` / `Classical.choice` at most); behavioral correctness of the underlying C/JS/Swift/Kotlin implementations remains trusted and outside Lean kernel replay (the 220-module Entry2+Style closure itself has 0 `@[extern]` source attributes and 0 non-standard axioms across `25,742` constants; CLI host FFI in `LakeportCli/Ffi.lean` has 19 `@[extern]` bindings).
3. **Unsigned Local Cache & Build Receipts:** Both `lakeport-proof-admission/2` (explicitly marked `trust_boundary: "unsigned_local_cache_receipt_not_cryptographic_certificate"`) and `lakeport-cli-build-receipt/2` (`cryptographicallySigned: false`) detect accidental drift, stale binaries, failed builds, missing/stray companions, and corrupted `.olean`/`.olean.private`/`.c` files, but are **not** cryptographic attestations (SLSA/Sigstore) and cannot stop an adversarial host operator with write access to local caches or binaries.
4. **Host / OS Boundary:** Subprocess timeout (`/usr/bin/timeout`), `flock` serialization (`pure-compile.lock` -> `lean-build.lock`), `/proc/meminfo` / cgroup headroom probes, and SHA-256 collision resistance remain trusted host assumptions.
