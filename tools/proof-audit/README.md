# Lakeport Proof Audit & Multi-Kernel Independent Replay (`tools/proof-audit/`)

Pinned Lean `4.35.0` (commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) source-closure inventory, exact kernel axiom closure audit, independent multi-kernel NDJSON replay, offline receipt verification, and rejecting canary suite.

> **Scope & Trust Boundary:** Independent logical kernel replay checks Lean proof terms and exact transitive axiom closures (`["propext", "Quot.sound", "Classical.choice"]`) against exported `lean4export 3.1.0` NDJSON files. It does **not** prove C/Wasm runtime conformance, native/iOS/Android/Web runtime behavior, or the soundness of `@[extern]` / `@[implemented_by]` / `unsafe` / `partial` runtime code. Those remain separate verification gates. `ndjson_axioms.py` is a pure-Python policy, closure, and statement-digest analyzer — **not** an independent type-checking kernel.

## Scripts

1. [`inventory.py`](inventory.py) — Pre-check static inventory and classification of all 30 Lean packages under `packages/` (including the 28 historical packages from Doc 263 plus `lakeport-cli` and `lakeport-shadcn`), M7 initializer/metaprogram/FFI scan, pinned toolchain & `bwrap` probe, and full `SHA-256` source manifest (`inventory.json`, `source-manifest.json`). Supports `--out-dir` so continuation runs preserve historical `549b9516` evidence untouched.
   - Classification of public/runtime/proof targets vs deliberate negative/canary fixtures is locked **before** running any compiler or checker; failing current proofs are never reclassified as archived.
2. [`inspect_module.lean`](inspect_module.lean) — Lean 4.35.0 module inspector using `Lean.importModules ... (trustLevel := 0) (loadExts := false)` (never calls `enableInitializersExecution` and does not load environment extensions) to enumerate every elaborated `thmInfo`, classify pure-kernel `helper_kind` (`user_theorem`, `ctor_inj`, `struct_prop_proj`, `compiler_helper`), list local `axiom`/`opaque`/non-safe defs, and compute exact body-walked transitive axiom closures per module.
3. [`ndjson_axioms.py`](ndjson_axioms.py) — Pure-Python policy & statement-digest analyzer for `lean4export 3.1.0` NDJSON exports (zero Lean runtime or `.olean` execution; **not** an independent kernel). Strictly rejects malformed/corrupt NDJSON (`MalformedExportError`), detects dangling constant references, recomputes exact transitive axiom closures directly from exported proof/type expressions, computes alpha-invariant `type_sha256` and universe-alpha `type_alpha_u_sha256` digests for every theorem statement, and enforces the strict permitted-axiom policy.
4. [`audit.py`](audit.py) — Sequential, lock-respecting, resource-guarded runner emitting schema `/2` receipts:
   - Acquires `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` then `/home/ubuntu/.cache/lakeport/locks/lean-build.lock` in exact protocol order via **non-blocking** `flock(2)` (`LOCK_EX | LOCK_NB` per bundle/package/harness unit, releasing cleanly between units; fallback `/usr/bin/flock -E 75 -n`). Contention exits cleanly with code `3` (`LOCK_BUSY_REFUSAL`, zero wait/poll loops).
   - Runs strictly **one** Lean compiler, inspector, exporter, or external checker process at a time (`lean -j1`, `con-leche --verified --jobs=1`, `con-ron --verified --jobs=1`, `nanoda_bin` with `num_threads: 1` and `unpermitted_axiom_hard_error: true`).
   - Enforces BOTH host `MemAvailable >= 16 GiB` AND the minimum raw `memory.max - memory.current >= 16 GiB` across the current unified cgroup and every finite ancestor, unchanged hierarchical cgroup `oom_kill`, and disk free `>= 10 GiB` before every heavy launch (fail-closed `ResourceGuardHalt`, exit code `2`, zero polling loops).
   - Enforces a **process-group** RSS watchdog (`--rss-limit-mb`, default `3072 MiB`, summing `VmRSS` across child processes under `flock`) and walltime timeout; records `budget_refused` explicitly and never claims PASS on refusal, timeout, or upstream checker crash.
   - Rejects a recorded `wait4` peak above the cap even if live sampling missed it. When supplied, the continuous resource callback is checked again after child exit; a late refusal or unreadable resource state cannot produce an accepted result. This is a sampled watchdog with recorded-peak validation, not an OS hard memory limit.
   - All caches/oleans/exports/logs/`TMPDIR` live disk-backed under `/home/ubuntu/.cache/lakeport/tasks/...` (never `/dev/shm`). Supports `--borrow-olean-dir` for hash-verified read-only borrowing from a prior cache without mutating it.
   - Emits `transitive_source_files`, `toolchain.checker_binaries`, per-kernel `binary_sha256`/`cmd`/`status`/`log_path`, and explicit package `coverage_scope` (`complete_library`, `complete_library_excl_example_bound`, `selected_proof_module_only`, `no_library_modules_test_only`).
   - Replays exported NDJSON sequentially through all 6 bundled Lean 4.35.0 independent kernels:
     1. `leanchecker --silent --from-export <export.ndjson>`
     2. `leanchecker-paranoid --silent --from-export <export.ndjson>`
     3. `lean4lean --import <export.ndjson>`
     4. `nanoda_bin <config.json>` (`permitted_axioms: ["propext", "Quot.sound", "Classical.choice"]`, `unpermitted_axiom_hard_error: true`, `num_threads: 1`)
     5. `con-leche --verified --jobs=1 <export.ndjson>`
     6. `con-ron --verified --jobs=1 <export.ndjson>`
   - Validates target/kernel names, duplicate/empty selectors, positive timeouts and finite RSS limits before initialization. Supported `--bundle` names are exactly `scheduler`, `renderer_fast_placement`, `renderer_indexed_base_diff` and `initializer_semantics`; receipt filenames do not automatically register new command selectors. The indexed bundle includes six renderer library modules plus `FastInitialRegression`, requiring all 48 placement subjects. Its Python admission fixtures pass; actual post-change Lean/export/kernel execution remains a separate gate. `--packages all` includes every package in the supplied inventory, using the established priority order first.
   - Returns `1` when a requested compilation, axiom/export policy, harness or independent kernel fails (including upstream checker limits). It no longer treats normal control-flow completion as success. `run-result.json` records individual unit outcomes, requested/executed kernels, coverage scope and runner/inventory digests. `--kernels none` is honored for bundles as well as packages; this is **not** independent replay. No-theorem/test-only packages record zero executed kernels explicitly. Usage errors return `2`; resource refusal also returns `2` with its resource diagnostic, and lock refusal remains `3`.
   - `--require-sandbox` fails closed if `bwrap` user/net namespace isolation is unavailable on the host (never silently downgrades).
5. [`verify_receipt.py`](verify_receipt.py) — Offline verifier supporting both historical `/1` and hardened `/2` receipts. Re-hashes toolchain & checker binaries, direct `.lean` sources, transitive import sources (`STALE_TRANSITIVE_SOURCE_SHA256`), and `.ndjson` exports; catches malformed/corrupt exports cleanly; re-verifies every subject's `type_sha256`, `type_alpha_u_sha256`, and axiom closure; checks kernel outcomes; never reports `verified: true` when the export file is missing/pruned; and fails closed on `--require-sandbox`.
6. [`run_canaries.py`](run_canaries.py) — Runs 10 rejecting canaries (`stale_export`, `wrong_subject`, `tampered_manifest`, `forbidden_axiom_sorry`, `forbidden_axiom_custom`, `sandbox_fail_closed`, `transitive_import_stale`, `malformed_corrupt_export`, `pruned_export_not_pass`, `initializer_load_exts_boundary`) in an isolated scratch directory and records structured evidence in `canaries.json`. The sandbox-refusal canary substitutes an unavailable capability probe while exercising the real admission guard, forbids child compiler/checker launches, and uses its own cache/evidence paths. This makes the negative test portable to hosts where `bwrap` works; it does not establish actual sandbox execution, which requires separate host receipts.
7. [`summarize.py`](summarize.py) — Aggregates receipts into `<evidence-dir>/audit-summary.json` with a complete `SHA-256` receipt index, explicit `coverage_scope` and `checker_limits` accounting, and optional `--historical-dir` reconciliation that tags unchanged historical receipts without ever renaming them as current.

## Package coverage interpretation

Current `--packages lakeport-cli` targets every CLI library module, using the same selection as other packages; it no longer silently selects Scheduler alone. Modules with zero explicit static theorem declarations remain targets because elaboration can generate theorem information. Standalone harnesses retain their separate classification and gates.

Historical `selected_proof_module_only` CLI receipts establish only their recorded Scheduler selection. Separate `initializer_semantics` bundle receipts do not widen those old package receipts. Static counts locate proof declarations; they do not establish successful elaboration or independent replay.

Package theorem totals now count distinct declaration names. A shared elaborator-generated equation can appear in multiple module inventories: per-module counts retain those occurrences, while `non_helper_theorem_occurrences_total` and `duplicate_non_helper_subject_occurrences` explain their difference from the distinct package total. Deduplication retains every distinct export target; it does not change helper classification or proof policy.

A historical receipt with missing transitive bindings or a pruned export remains historical evidence. Do not relabel it as currently verified. Retain exports with `--keep-all-exports` when producing new independently verifiable package evidence.

Nanoda failure labeling requires an explicit Rust stack-overflow diagnostic. A bare abort or assertion panic is an ordinary checker failure; neither can produce an accepted proof result. Current package-wide execution and remaining limits are recorded in the [library coverage matrix](../../docs/implementation/current-framework-library-proof-matrix.md).

## Usage

```bash
# 1. Pre-check inventory & source hash manifest for a continuation revision
python3 tools/proof-audit/inventory.py --out-dir tools/proof-audit/evidence/continuation-7639fbb7

# 2. Priority bundles + test harnesses + packages (6 independent kernels, 3 GiB RSS cap, read-only borrow)
python3 tools/proof-audit/audit.py \
  --cache-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit-cont \
  --borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --rss-limit-mb 3072 \
  --priority-bundles --packages lakeport-cli

# 3. Audit remaining packages sequentially (one compiler/checker at a time)
python3 tools/proof-audit/audit.py \
  --cache-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit-cont \
  --borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --rss-limit-mb 3072 \
  --packages lakeport-router,lakeport-effects,lakeport-virtual,lakeport-primitives,lakeport-shadcn

# 4. Run rejecting canary suite
python3 tools/proof-audit/run_canaries.py --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7

# 5. Offline verify kept bundle receipts (enforce transitive source closure on v2)
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources \
  tools/proof-audit/evidence/continuation-7639fbb7/bundles/scheduler.json
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources \
  tools/proof-audit/evidence/continuation-7639fbb7/bundles/renderer_fast_placement.json

# 6. Aggregate summary & receipt SHA-256 index (preserving historical provenance)
python3 tools/proof-audit/summarize.py \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --historical-dir tools/proof-audit/evidence
```

## Sandbox Status (`bwrap`)

On this Ubuntu host, `/proc/sys/kernel/apparmor_restrict_unprivileged_userns=1` and `/usr/bin/bwrap` (`0.9.0`, mode `0755`) cannot create unprivileged user or network namespaces (`bwrap: setting up uid map: Permission denied`; `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`). Every receipt records `sandbox.sandbox_usable: false` and the exact probe stderr; `--require-sandbox` fails closed. Do **not** feed unknown external `.olean` or `.ndjson` artifacts into this pipeline without a working host sandbox.

## Resource admission regression checks

`PYTHONDONTWRITEBYTECODE=1 python3 -B tools/proof-audit/test_resource_guard.py` runs five lightweight groups without compilers, checkers or shared locks. The resource reader discovers the current cgroup hierarchy, rejects unreadable controller data, compares unrounded thresholds and refuses canonical `/dev/shm` cache/evidence paths before directory creation. Resource observation itself does not create a directory. Unknown or changed OOM counters cannot silently establish an unchanged baseline.

This operational repair does not rerun any logical kernel or relabel historical receipts. Earlier runs on this machine inspected the fixed agents cgroup; new runs also honor tighter descendants or other ancestors. Each receipt retains its original runner and source provenance.


## Command admission and failure propagation

`PYTHONDONTWRITEBYTECODE=1 python3 -B tools/proof-audit/test_audit_command.py` runs ten lightweight groups using recording auditor/resource/lock doubles. It does not launch Lean, exporters, checkers or sandbox probes. Cases cover unsupported selectors, empty/duplicate requests, non-finite budgets, omitted bundles, failed compilation/harnesses, export/policy failure and contradictory checker counters. An explicit zero-kernel request cannot silently launch the default six checkers.

Before this repair, controlled command-result tests returned exit zero for an unknown bundle and a failed package. Historical per-kernel receipt fields still retain their original evidence; they are not relabelled by the new exit policy. See the [command review](../../docs/implementation/proof-audit-command-admission.md). `run-result.json` is local command-status evidence, not a source certificate or replacement for `verify_receipt.py` source/export/tool verification. Generate a fresh inventory and use a new evidence directory for the current source revision.

## Module companion cache identity

Module cache metadata now uses `lakeport.proof-audit.module-cache/2`. A split
`module` requires all four companions (`.ir`, `.ir.sig`, `.olean.private`,
`.olean.server`); an ordinary module requires none. Every present artifact is
hashed on cache admission, and dependency `dep_build_keys` plus companion hashes
participate in the parent build key so transitive dependency edits invalidate
dependents even when an intermediate module produces byte-identical artifacts.
A memoized module's own source hash, artifact set, and transitive dependency
digests are rechecked on reuse. Pre-existing output artifacts are cleared before
compilation and cleaned up on failure or partial/unexpected compiler output.
Borrowing pre-validates all destination paths (refusing symlinks, non-regular
entries, `/dev/shm`, and self-borrow), copies via canonical artifact role
mapping, verifies the copied set, and cleans up partial copies on failure
without modifying the borrow source.

Legacy metadata is a cache miss, not automatically upgraded by hashing old
objects. Use a new writable cache and evidence directory for the next compiled
wave; retain historical caches read-only. All 61 proof-audit Python unit tests
(`python3 -B -m unittest discover -s tools/proof-audit -p 'test_*.py'`) pass
without invoking Lean or acquiring shared locks. Official-header source binding
(`inspect_module --headers` via `Lean.Parser.parseHeader`, compiled
`ModuleData.isModule`/`ModuleData.imports` comparison, split-module cold/warm/rebuild,
stale-cache invalidation, and ambient missing-import refusal) is applied in
`inspect_module.lean`, `audit.py`, and `header_binding.py`, and compiled-verified
under pinned Lean `4.35.0` (834 repository library modules bound with 0 diffs vs
`inventory.py`, 8/8 differential valid cases catching approximate-scanner bugs,
4/4 malformed/ambiguous header refusals, and compiled E2E stale-cache/mismatch
refusals). `inventory.py` intentionally keeps its zero-compiler line scanner for
fast static pre-check statistics, which `audit.py._bind_official_headers()`
unconditionally replaces before any build key or compilation runs. See the
[cache review](../../docs/implementation/proof-audit-companion-cache-admission.md),
the [independent review](../../docs/implementation/python-evidence-cache-independent-review.md),
and the [official-header repair record](../../docs/implementation/proof-audit-official-header-repair-preparation.md).

### Indexed renderer replay selector

`--bundle renderer_indexed_base_diff` compiles the inventoried `Operations`,
`Diff.Forest`, `Diff.RemoveCreate`, `BaseIndex`,
`FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`, `Correctness`
and standalone `FastInitialRegression` modules. It inspects all ten modules,
exports every non-helper theorem, requires the established 48 placement subjects,
retains the export and records direct/transitive source bindings in a v2 bundle
receipt. Missing modules, empty theorem modules, missing placement subjects or
an export subject mismatch fail closed. `--kernels none` explicitly skips
independent replay; it does not establish a six-kernel result.

Use a fresh inventory/cache/evidence directory for changed sources and the
current module-cache schema. Official-header source binding is applied and
compiled-verified in `audit.py` / `inspect_module.lean`; existing historical
receipts are not refreshed by adding a command selector. C/Wasm code generation,
the tail-recursion stress harness, benchmarks and host conformance remain
separate runtime gates.

### Initializer semantics replay selector

`--bundle initializer_semantics` compiles and inspects all seven production
initializer modules: `InitSemanticSpec`, `InitCParser`, `InitSemanticPlanner`,
`InitObjectAudit`, `InitArtifactBridge`, `WasmCache` and `NativeOpt` under
`LakeportCli`. It exports every inspected non-helper theorem, including private
subjects, and requires the actual planner soundness and observable-trace
preservation declarations. Missing inventory, failed compilation, an empty
semantic theorem inventory or an export subject mismatch refuses acceptance.
ArtifactBridge currently has no declared theorem; including its source/import
closure does not prove its IO. Export/checker results retain their standard
bundle-v2 source, tool and axiom bindings.

The new selector's Python admission tests use doubles only. Actual compilation,
export and six-kernel replay for this initializer bundle are **UNRUN**. Use a
fresh evidence/cache directory and source-bound inventory when resource guards
admit the wave. `--kernels none` is explicitly not independent replay. Compiler
correctness, generated-C recognition adequacy, physical object association and
native/Wasm execution retain their separate trust boundaries and runtime tests.
