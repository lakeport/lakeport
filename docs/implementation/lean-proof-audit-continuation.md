# Lean 4.35.0 Proof Audit Continuation & Harness Hardening (`7639fbb7`)

**Date:** 2026-11-22  
**Branch / Prepared Integration Base:** `t3/continue-proof-audit` at `7639fbb7e97fdd2e2a83a238cc2bbc0f401c40c3` (superseding prior `549b951692103e63a450c636dbf82fa7d8f0237e` proof-audit wave `3ac209c7` / `965edb2e`)  
**Toolchain:** Pinned Lean `4.35.0` (`commit eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Lake `5.0.0-src+eb6cafb`, untouched under `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux`)  
**Continuation Evidence Root:** [`tools/proof-audit/evidence/continuation-7639fbb7/`](../../tools/proof-audit/evidence/continuation-7639fbb7/audit-summary.json) (historical `549b9516` receipts under `tools/proof-audit/evidence/` preserved byte-for-byte untouched)

---

## 1. Root Integration Repro & Verifier Confirmation

Before modifying any audit tooling, the historical `549b9516` priority bundle receipts were independently verified against the prepared `7639fbb7` checkout:

| Historical Receipt (`549b9516`) | Exit Code | `verified` | Exact Verifier Outcome |
|---|---:|:---:|---|
| [`evidence/bundles/scheduler.json`](../../tools/proof-audit/evidence/bundles/scheduler.json) | `1` | `false` | `STALE_SOURCE_SHA256`: receipt `1bd2f72b...` (`549b9516`) vs disk `2b0b4a2413dc8a1db6284cdbd54fc11e2890a105ea53074ca3526d7141d437c1` (`LeanScheduler.lean` updated by CLI `3e`). |
| [`evidence/bundles/renderer_fast_placement.json`](../../tools/proof-audit/evidence/bundles/renderer_fast_placement.json) | `0` | `true` | Direct sources unchanged; `V1_NO_TRANSITIVE_SOURCE_CLOSURE` warning added by v2 verifier to highlight historical v1 transitive-source limitation. |

**Confirmation:** `verify_receipt.py` behaved **correctly** (there is no verifier exit-code bug; an earlier combined shell invocation merely masked the first exit code). Both historical receipts remain preserved untouched at `tools/proof-audit/evidence/bundles/`.

---

## 2. Exact `549b9516..7639fbb7` Lean Source Delta

Comparing [`evidence/source-manifest.json`](../../tools/proof-audit/evidence/source-manifest.json) (`549b9516`, 968 Lean files / 6,705 static theorems) against [`evidence/continuation-7639fbb7/source-manifest.json`](../../tools/proof-audit/evidence/continuation-7639fbb7/source-manifest.json) (`7639fbb7`, 969 Lean files / 6,728 static theorems, `sha256=7b85f5e565029647f36693bb89ba580020bb114563b8e40c71300f475820491a`):

- **Added (1 file):** `packages/lakeport-web/tests/KeyedReorderRoot.lean` (`current_test_harness`, 0 static theorems).
- **Removed (0 files).**
- **Changed (11 files):**
  - 1 proof library module: `packages/lakeport-cli/src/LakeportCli/Build/LeanScheduler.lean` (`1bd2f72b...` -> `2b0b4a24...`; `52` -> `72` static theorems: `59` public + `13` private).
  - 8 zero-theorem CLI application modules in `lakeport-cli` (`ApkPackager.lean`, `DesktopPackager.lean`, `IosPackager.lean`, `LeanCompile.lean`, `NativeOpt.lean`, `TestCompiler.lean`, `WasmCache.lean`, `WebBuild.lean`).
  - 2 standalone test harnesses: `packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean` (`7` -> `10` static local theorems; `66` `#print axioms` statements = `59` `LeanScheduler` public theorems + `7` validator-local theorems) and `packages/lakeport-host/tests/FastPlacementRegression.lean` (`0` static theorems, `48` `#print axioms` subjects unchanged).
- **Unchanged across all 18 other historically audited packages:** `0` stale or missing library modules (`18/19` historical packages verified byte-identical to `549b9516` sources; `lakeport-cli` alone became stale due to `LeanScheduler.lean`).

> **Pending CLI Review (`fbc`) Caveat:** Active CLI review `fbc` may still modify `LeanScheduler.lean` or CLI proof-admission paths before final merge. **This continuation report reconciles `7639fbb7` only** and does **not** claim preemptive verification of any post-`7639fbb7` `fbc` delta; any final post-merge `LeanScheduler.lean` change MUST be re-exported and re-audited across all 6 kernels before acceptance.

---

## 3. Audit Harness & Admission Hardening Review (`tools/proof-audit/**`)

Every script under `tools/proof-audit/` was reviewed and hardened (zero changes to framework, CLI, package, app sources, checker baseline, or workflows):

1. **Transitive Source Closure Binding (`audit.py`, `verify_receipt.py`, `summarize.py`):**
   - Schema `/2` receipts (`bundle-receipt/2`, `package-receipt/2`) now record `transitive_source_files` (every repo-internal transitive imported `.lean` file and `.olean` SHA-256) in addition to direct `source_files`.
   - `verify_receipt.py --require-transitive-sources` rejects any mutation in a transitive dependency with `STALE_TRANSITIVE_SOURCE_SHA256` (verified by Canary 7). Historical `/1` receipts stay verifiable with an explicit `V1_NO_TRANSITIVE_SOURCE_CLOSURE` warning.
2. **Exact Checker Binary Identity, Commands, Status & Logs (`audit.py`, `verify_receipt.py`):**
   - Schema `/2` receipts record `toolchain.checker_binaries` (SHA-256 of `leanexport` and all 6 kernel binaries) and per-kernel `binary_sha256`, `cmd`, `status` (`pass`, `checker_limit_stack_overflow`, `checker_limit_deterministic_timeout`, `budget_refused`, `fail`), `budget_refused`, and disk-backed `log_path`.
   - `verify_receipt.py` re-hashes every checker binary on disk (`CHECKER_BINARY_DIGEST_MISMATCH` on mismatch) and rejects any non-passing kernel (`KERNEL_REJECTED`).
3. **Malformed/Corrupt Exports, Dangling Refs, Universe-Alpha Digests & Pruned-Export Honesty (`ndjson_axioms.py`, `verify_receipt.py`):**
   - `ndjson_axioms.py` raises typed `MalformedExportError` (`CORRUPT_EXPORT_JSON`, `CORRUPT_EXPORT_SCHEMA`, etc.), checks `dangling_const_refs`, and records both `type_sha256` (binder-alpha-invariant) and `type_alpha_u_sha256` (binder + universe-parameter alpha-invariant).
   - `ndjson_axioms.py` is explicitly tagged `ndjson_analyzer_role: "policy_and_digest_analyzer_not_independent_kernel"` — it is **never** presented as an independent type-checking kernel.
   - `verify_receipt.py` **never** returns `verified: true` when the NDJSON export file is missing or pruned (`export_status: "missing_or_pruned"` -> `verified: false`, even with `--allow-pruned-export`).
4. **Pure-Kernel `helper_kind` Classification & Zero Initializer Execution (`inspect_module.lean`):**
   - Strictly uses `Lean.importModules ... (trustLevel := 0) (loadExts := false)` with zero `enableInitializersExecution` calls.
   - Classifies every `thmInfo` into `user_theorem`, `ctor_inj`, `struct_prop_proj`, or `compiler_helper`, reconciling exact public/private user counts vs compiler-generated `.inj`/structure `Prop`-projection theorems.
5. **Process-Group RSS Watchdog, Non-Blocking Lock Protocol & Read-Only Borrow (`audit.py`, `run_canaries.py`):**
   - Tracks total `VmRSS` across the entire subprocess group (`pgid`) so child processes under wrappers cannot bypass the 4,096 MiB RSS cap (`--rss-limit-mb 4096`).
   - Enforces BOTH host `MemAvailable >= 16 GiB` AND raw cgroup `memory.max - memory.current >= 16 GiB` plus unchanged `cgroup_oom_kill` before every heavy launch (`ResourceGuardHalt`, exit code `2`).
   - Acquires `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` then `/home/ubuntu/.cache/lakeport/locks/lean-build.lock` in exact protocol order via non-blocking `flock(2)` (`LOCK_EX | LOCK_NB`) per unit (bundle / package / harness / canary run), releasing between units and returning immediate `LOCK_BUSY_REFUSAL` (exit code `3`, zero wait/poll loops) when held by another process.
   - Supports `--borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean` for SHA-256-verified read-only borrowing without mutating prior cache artifacts.
6. **Refined `"Package Audited"` Semantics (`audit.py`, `summarize.py`):**
   - Every package receipt and summary row carries an explicit `coverage_scope`:
     - `complete_library`: all package library modules compiled, kernel-inspected, and replayed.
     - `complete_library_excl_example_bound`: all non-example library modules audited (`lakeport-web` omits 2 `example_bound_library` files importing `examples/*`).
     - `selected_proof_module_only`: only selected pure proof module audited (`lakeport-cli` audits `LakeportCli.Build.LeanScheduler`, explicitly excluding 57 zero-theorem CLI application modules).
     - `no_library_modules_test_only`: package has 0 library modules (`lakeport-desktop`).
   - `summarize.py --historical-dir` tags unchanged `549b9516` receipts explicitly as `historical_verified_unchanged_549b9516` after hash-checking every module — never renaming historical receipts as current.

---

## 4. Reconciled Priority Bundles at `7639fbb7` (6/6 Independent Kernels PASS)

Both priority bundles were freshly exported, replayed sequentially across all **6 independent Lean 4.35.0 kernels**, and offline-verified with `--require-transitive-sources`:

| Priority Bundle (`7639fbb7`) | Receipt (`continuation-7639fbb7/`) | Exact Subjects | Kept NDJSON Export & SHA-256 | Exact Axiom Closure | 6 Independent Kernels | Offline `verify_receipt.py --require-transitive-sources` |
|---|---|---|---|---|---|---|
| **Scheduler** (`LakeportCli.Build.LeanScheduler`, sha256 `2b0b4a24...`) | [`bundles/scheduler.json`](../../tools/proof-audit/evidence/continuation-7639fbb7/bundles/scheduler.json) (`0f17a22c...`) | **103** non-helper (`90` pub + `13` priv): **72** static declared (**59 pub + 13 priv**) + **26** `.inj`/struct-proj + **5** compiler aux; covers **59/59** `LeanScheduler` `#print axioms` subjects in `lean_scheduler_budget_validator.lean` | `21,227,395` B (`59cce9cb...`) at `/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/exports/priority_scheduler.ndjson` | `[Classical.choice, Quot.sound, propext]` (0 extra, 0 unsafe, 0 dangling) | **6/6 PASS**: `leanchecker` 6.35s / 141.2MB; `leanchecker-paranoid` 7.95s / 87.3MB; `lean4lean` 7.21s / 87.3MB; `nanoda_bin` 3.15s / 87.3MB; `con-leche` 7.12s / 97.4MB; `con-ron` 3.50s / 144.7MB | **PASS** (exit `0`, `verified: true`, `0` errors, `0` warnings) |
| **Renderer / FastPlacement** (`FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff` + **19** transitive repo sources) | [`bundles/renderer_fast_placement.json`](../../tools/proof-audit/evidence/continuation-7639fbb7/bundles/renderer_fast_placement.json) (`8b6b862d...`) | **127** non-helper including **48/48 `FastPlacementRegression` subjects** (`0` missing; all 127 `type_sha256` digests match `549b9516`) | `55,348,520` B (`f8385198...`, byte-identical to `549b9516`) at `/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/exports/priority_renderer_fast_placement.ndjson` | `[Classical.choice, Quot.sound, propext]` (0 extra, 0 unsafe, 0 dangling) | **6/6 PASS**: `leanchecker` 18.61s / 195.0MB; `leanchecker-paranoid` 23.83s / 187.3MB; `lean4lean` 24.08s / 187.3MB; `nanoda_bin` 12.10s / 187.3MB; `con-leche` 22.27s / 187.3MB; `con-ron` 12.22s / 225.0MB | **PASS** (exit `0`, `verified: true`, `0` errors, `0` warnings) |

**Exact `LeanScheduler` Delta Accounting (`81` -> `103` non-helper subjects):**
- All `81` historical subjects from `549b9516` remain present with **0** removed subjects and **0** changed `type_sha256` digests.
- **+22** new non-helper subjects were added in CLI `3e`: **20** new public user theorems (`ScopedWorkerBudget` resolution/bounds/override/rejection, `validateWorkerCount_*`, `chunkList_nonempty_of_nonempty`, `chunkArray_nonempty_of_nonempty`, `partitionJobsChecked_sound`, `partitionJobsChecked_rejects_zero`, `scoped_batches_bounded`) plus **2** compiler constructor injectivity theorems (`ScopedWorkerBudgetError.mk.inj`, `ScopedWorkerBudgetInput.mk.inj`).
- **5** compiler-generated auxiliary theorems (`WorkerBudgetSource.ofNat_ctorIdx`, `*_simp_*`, `*_sparseCasesOn_1.else_eq`) make up the difference between `72` static declared theorems (`59` pub + `13` priv) and `77` kernel `user_theorem` entries (`64` pub + `13` priv); together with `26` `ctor_inj`/`struct_prop_proj` entries, total non-helper exported subjects = `103` (`90` pub + `13` priv).

---

## 5. Rejecting Canary Suite (`canaries.json`)

Recorded in [`evidence/continuation-7639fbb7/canaries.json`](../../tools/proof-audit/evidence/continuation-7639fbb7/canaries.json) (`sha256=5eb384ba76c189d049bae30431af95a74f553933b18c3db06f9a5c4ed6317349`, `mode: "offline_pure_python_only"`, control: fresh v2 `bundles/renderer_fast_placement.json`, `all_canaries_rejected_as_expected: true`):

- **9/9 offline canaries PASS:** `baseline_clean_control`, `stale_export` (`STALE_SOURCE_SHA256`), `wrong_subject` (`MISSING_SUBJECT` + `WRONG_SUBJECT_TYPE_DIGEST`), `tampered_manifest` (`MANIFEST_DIGEST_MISMATCH`), `forbidden_axiom_sorry` (`sorryAx`), `forbidden_axiom_custom` (`LakeportCanary.bogus`), `sandbox_fail_closed` (`audit.py --require-sandbox` exit `1` + `verify_receipt.py --require-sandbox` `FAIL_CLOSED_SANDBOX_REQUIRED`), `transitive_import_stale` (`STALE_TRANSITIVE_SOURCE_SHA256`), `malformed_corrupt_export` (`CORRUPT_EXPORT_JSON` + `DANGLING_CONST_REF`), and `pruned_export_not_pass` (`MISSING_EXPORT_FILE` strict, and `verified: false` + `PRUNED_EXPORT_NOT_REVERIFIED` under `--allow-pruned-export`).
- **Deferred (lock-busy refusal, exit `3`):** Full live Lean + `nanoda_bin` + Canary 10 (`initializer_load_exts_boundary` testing both `initialize` and `module` `meta initialize`) returned `[LOCK_BUSY_REFUSAL] LOCK_BUSY_REFUSAL acquiring pure-compile.lock for canaries` (preserved unrun rather than polling).

---

## 6. Upstream Checker Limitation Investigation

Per first-party binary inspection and bounded testing (zero custom/unapproved replacement binaries):

1. **`nanoda_bin 0.4.19` (`sha256=cbf13950...`) — Rust Stack Overflow (`checker_limit_stack_overflow`):**
   - Verified directly with a bounded 256 MiB soft `RLIMIT_STACK` test on historical `lakeport-data-codec` NDJSON: `nanoda_bin` still aborts with `SIGABRT` (`rc = -6`, `fatal runtime error: stack overflow, aborting`) after `67.76s` (vs `13.28s` at 64 MiB stack). `RUST_MIN_STACK` is not honored by the bundled binary.
   - **Conclusion:** Genuine upstream recursion limit in `nanoda_bin 0.4.19`. Keep bounded 64 MiB stack, record as `checker_limit_stack_overflow` (neither PASS nor disprovability), and rely on the remaining independent kernels (`leanchecker`, `leanchecker-paranoid`, `con-leche`, `con-ron`, and `lean4lean` where passing).
2. **`lean4lean` (`sha256=baaec030...`) — Deterministic Timeout (`checker_limit_deterministic_timeout`):**
   - First-party binary flag inspection confirms `bin/lean4lean` exposes `--config:<field>=<value>` and `--config=<json-file>` for `Lean4Lean.FuelConfig` fields `{whnf, whnfEager, lazyDelta, etaExpand, recDepth, inductiveFuel}` (plus `--import`, `--fresh`, `--compare`, `--verbose`, `--print-prefix`), and exposes **no** `--maxHeartbeats` CLI flag.
   - Bounded `--config` probe on `Lakeport.Web.Wire2.Reply2.Structural.op_tag` was deferred due to host lock contention (`pure-compile.lock`); `lakeport-web` remains honestly recorded as `4/6` kernels passing (`leanchecker`, `leanchecker-paranoid`, `con-leche`, `con-ron`) + `lean4lean: checker_limit_deterministic_timeout` + `nanoda_bin: checker_limit_stack_overflow`.

---

## 7. Package & Test Harness Status (Honest Lock-Contention Accounting)

During continuation execution, host memory stayed healthy (`MemAvailable >= 42.5 GiB`, raw cgroup headroom `18.3–21.5 GiB >= 16 GiB`, `cgroup_oom_kill = 11` unchanged), and both v2 priority bundles completed **6/6 PASS**. Subsequently, sibling host acceptance jobs (`cli-acceptance-audit-20261122` compiling all 58 CLI modules, with `apple-acceptance-closeout-20261122` queued behind it) held `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` and `/home/ubuntu/.cache/lakeport/locks/lean-build.lock`.

Per strict non-blocking lock discipline (`if busy bounded refusal not poll/wait loops`), `audit.py` and `run_canaries.py` returned immediate exit code `3` (`LOCK_BUSY_REFUSAL`) without polling or interfering with any other process.

### Aggregated 30-Package Summary ([`continuation-7639fbb7/audit-summary.json`](../../tools/proof-audit/evidence/continuation-7639fbb7/audit-summary.json), `sha256=ca8a6951...`)

- **18/30 packages** verified unchanged from `549b9516` (`origin: historical_verified_unchanged_549b9516`, `0` compile/axiom failures, `321` modules, `3,849` non-helper theorems):
  - `16` `complete_library`, `1` `complete_library_excl_example_bound` (`lakeport-web`), `1` `no_library_modules_test_only` (`lakeport-desktop`).
  - `13` packages 6/6 kernel PASS; `4` packages (`lakeport-data-codec`, `lakeport-command-bytes`, `lakeport-style`, `lakeport-web`) have upstream checker limits only (never PASS, never soundness failure).
- **1/30 package (`lakeport-cli`):** Priority bundle `bundles/scheduler.json` (`LakeportCli.Build.LeanScheduler`, **103** subjects, **59** public + **13** private static theorems) is **freshly verified 6/6 PASS at `7639fbb7`**; the standalone `packages/lakeport-cli.json` wrapper receipt (`coverage_scope: selected_proof_module_only`) was deferred by `LOCK_BUSY_REFUSAL` (`status: stale_historical_unrun` in `audit-summary.json`).
- **11/30 remaining unrun packages** (static M7 pre-scan at `7639fbb7` confirms **0** `sorry`, `axiom`, `native_decide`, `unsafe`, `extern`, `implemented_by`, `initialize`, or `import Lean` across all 11; only 2 `macro_or_elab` markers in `lakeport-session`):
  - Non-session (10 packages, 70 lib modules, 350 static theorems): `lakeport-router` (4 / 35), `lakeport-effects` (6 / 88), `lakeport-virtual` (7 / 78), `lakeport-primitives` (15 / 41), `lakeport-shadcn` (9 / 0), `lakeport-plugin-device-platform` (9 / 17), `lakeport-plugin-media-device` (6 / 22), `lakeport-plugin-on-device-ai` (1 / 14), `lakeport-plugin-storage` (3 / 21), `lakeport-plugin-transport` (10 / 34).
  - Largest proof package: `lakeport-session` (375 lib modules, 3,581 static theorems).
- **9 standalone test harnesses** (imports verified statically against `audit_test_harnesses()`, deferred by `LOCK_BUSY_REFUSAL`):
  - `packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean` (`66` `#print axioms`, `10` local thms)
  - `packages/lakeport-host/tests/FastPlacementRegression.lean` (`48` `#print axioms`; all 48 subjects already 6/6 replayed in `bundles/renderer_fast_placement.json`)
  - `packages/lakeport-host/tests/RendererLayerB.lean` (`42` `#print axioms`)
  - `packages/lakeport-desktop/tests/http-spans/HttpSpanConsumer.lean` (`2` `#print axioms`, `2` thms)
  - `packages/lakeport-desktop/tests/ws-spans/SpanConsumer.lean` (`2` `#print axioms`, `2` thms)
  - `packages/lakeport-desktop/linux/tests/NativeEventVectors.lean`
  - `packages/lakeport-effects/tests/TypedOutcomes.lean`
  - `packages/lakeport-effects/tests/OutcomeCodecVectors.lean`
  - `packages/lakeport-web/tests/KeyedReorderRoot.lean` (added in `549b9516..7639fbb7`)

---

## 8. Trust Boundaries & Unsandboxed Execution Record

- **Unsandboxed host execution (`bwrap`):** `/usr/bin/bwrap` `0.9.0` remains unusable for unprivileged user/network namespaces on this VM (`/proc/sys/kernel/apparmor_restrict_unprivileged_userns = 1`, `bwrap: setting up uid map: Permission denied`). No `sudo`, `sysctl`, or host bypass was attempted. Every receipt records `sandbox.sandbox_usable: false`; `--require-sandbox` fails closed in both `audit.py` and `verify_receipt.py`.
- **Logical replay != runtime proof:** Independent 6-kernel replay verifies Lean 4.35.0 proof terms and exact axiom closures (`["Classical.choice", "Quot.sound", "propext"]`) only. It does **not** prove C/Wasm lowering, `@[extern]`/`@[implemented_by]` runtime implementations, or host platform behavior.
- **`ndjson_axioms.py` != independent kernel:** Pure-Python NDJSON analysis enforces axiom policy, detects dangling constant refs and corrupt JSON, and computes alpha-invariant statement digests (`type_sha256`, `type_alpha_u_sha256`); type-checking soundness comes strictly from the external kernel binaries (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`).

---

## 9. Exact Resume Commands (When `pure-compile.lock` Is Free & Both MemAvailable/Cgroup Headroom >= 16 GiB)

```bash
# 1. Complete lakeport-cli package receipt + 10 non-session unrun packages
python3 tools/proof-audit/audit.py \
  --cache-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit-cont \
  --borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --rss-limit-mb 4096 \
  --packages lakeport-cli,lakeport-router,lakeport-effects,lakeport-virtual,lakeport-primitives,lakeport-shadcn,lakeport-plugin-device-platform,lakeport-plugin-media-device,lakeport-plugin-on-device-ai,lakeport-plugin-storage,lakeport-plugin-transport

# 2. Typecheck all 9 standalone test harnesses
python3 tools/proof-audit/audit.py \
  --cache-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit-cont \
  --borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --rss-limit-mb 4096 \
  --test-harnesses

# 3. Audit lakeport-session (375 modules, 3,581 static theorems; 4 GiB RSS cap)
python3 tools/proof-audit/audit.py \
  --cache-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit-cont \
  --borrow-olean-dir /home/ubuntu/.cache/lakeport/tasks/proof-audit/olean \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --rss-limit-mb 4096 \
  --checker-timeout 300 \
  --packages lakeport-session

# 4. Run full 10-canary suite (live Lean + nanoda_bin + Canary 10 initializer boundary)
python3 tools/proof-audit/run_canaries.py \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7

# 5. Refresh aggregated summary & verify kept v2 priority bundles offline
python3 tools/proof-audit/summarize.py \
  --evidence-dir tools/proof-audit/evidence/continuation-7639fbb7 \
  --historical-dir tools/proof-audit/evidence
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources \
  tools/proof-audit/evidence/continuation-7639fbb7/bundles/scheduler.json
python3 tools/proof-audit/verify_receipt.py --require-transitive-sources \
  tools/proof-audit/evidence/continuation-7639fbb7/bundles/renderer_fast_placement.json
```

---

## 10. Measured Resource & Cache Hygiene Telemetry

- **Host & cgroup health throughout continuation:** `mem_available_gib`: `42.59–44.59 GiB`; raw `cgroup_headroom_gib`: `18.33–21.48 GiB` (always `>= 16 GiB` before every heavy launch); `cgroup_oom_kill = 11` (0 OOM kills added); `disk_free_gib >= 45.9 GiB`.
- **Measured continuation process peaks (all well within 4,096 MiB RSS cap):**
  - `priority_scheduler`: `leanexport` peak `<= 870 MB`, checkers peak `144.7 MB` (`con-ron`), wall `3.15–7.95s`.
  - `priority_renderer_fast_placement`: `leanexport` peak `867.5 MB`, checkers peak `225.0 MB` (`con-ron`), wall `12.10–24.08s`.
- **Disk & cache boundaries:** Temporary scratch under `/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/tmp` cleaned; kept priority exports retained under `/home/ubuntu/.cache/lakeport/tasks/proof-audit-cont/exports/`; zero files created under `/dev/shm`; historical `/home/ubuntu/.cache/lakeport/tasks/proof-audit/` and shared toolchain untouched.

## Parent resource-admission hardening after this historical wave

The historical runner inspected a fixed agents-cgroup path and rounded GiB values before comparison. Parent review changed [audit.py](../../tools/proof-audit/audit.py) to discover the current unified cgroup, read every ancestor, and enforce the minimum finite raw headroom without rounding. Unreadable membership/controller data now fails closed; any changed hierarchical OOM counter invalidates its baseline. Canonical `/dev/shm` cache/evidence paths are refused before directory creation, and read-only resource observations no longer create probe directories.

Five focused [resource-guard test groups](../../tools/proof-audit/test_resource_guard.py) pass without compilers or shared lock use. The offline canary suite also passes its clean scheduler control and all nine rejection cases. These are operational/Python checks only; no current renderer or remaining-package Lean/checker gate was run by this parent change, and historical proof receipts remain untouched. A live observation found the shared agents ancestor to be the finite limit on this host, while the new guard additionally covers tighter descendant or other ancestor limits.
