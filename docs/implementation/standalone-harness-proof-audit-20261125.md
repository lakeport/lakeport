# Standalone harness elaboration, checker-limit investigation, and required-split 6-kernel replay (2026-11-25)

This record covers three proof-audit deliverables executed against source baseline `e12752dcaaa2c37da0639f2a4b633e4ba163fa80` (Lean 4.35.0 Linux toolchain, 3,072 MiB enforced RSS cap, no `/dev/shm` scratch, original historical receipts under `tools/proof-audit/evidence/current-framework-ec6a2731/` untouched):

1. **126 standalone Lean test harnesses**: **120 pass**, **6 `compile_failed`** across all 24 harness-bearing packages (including 8/8 `lakeport-desktop` harnesses).
2. **Five open library checker limits** (follow-up to [current framework library proof coverage](current-framework-library-proof-matrix.md)): wired explicit finite `FuelConfig` bounds for `lean4lean` in [audit.py](../../tools/proof-audit/audit.py), raising `lakeport-web` from **4/6 to 5/6** passing kernels (bringing the 29 library-bearing packages from 168/174 to **169/174** passing kernel executions), and pinned all five remaining `nanoda_bin` limits as structural heap/stack scaling limits under the 3,072 MiB RSS cap.
3. **Required-split guard terms**: **6/6 independent kernels pass** on both the dedicated `required_split_guards` bundle (`LakeportCli.WasmSplit`, 4 subjects) and the full `lakeport-cli` package (64 modules, 640 subjects), with strict offline receipt verification (`verified=true`, `export_reverified=true`, `error_count=0`).

These receipts certify Lean elaboration (part 1) and exported Lean kernel replay with standard-axiom closures (parts 2–3). They do not certify native `main` execution, FFI/C implementations, browser/device runtime behavior, or production release gates.

---

## 1. Standalone Lean test harnesses (126 files)

Evidence bundle: [manifest.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/manifest.json) · [summary.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/summary.json) · [results.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/results.json) · [failure-diagnostics.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/failure-diagnostics.json) · [source-producers.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/source-producers.json) · [cli-provider-provenance.json](../../tools/proof-audit/evidence/current-standalone-harnesses-20261125/cli-provider-provenance.json).

All 126 `current_test_harness` files in the source inventory (`inventory_sha256=98baa784f0470c8e82eb406e05c8a884daf774fa51595be9c7cc5403485343be`) were planned and elaborated via [harness_audit.py](../../tools/proof-audit/harness_audit.py) and [harness_plan.py](../../tools/proof-audit/harness_plan.py) against hash-bound verified library artifacts (`e12752dc` CLI build + verified library cache).

- **Scope boundary**: Lean 4.35.0 elaboration (`lean -j1`) only. Embedded `#guard` / `#eval` directives execute during elaboration; `main` functions are not invoked, and standalone harnesses are not subjected to 6-kernel NDJSON replay.
- **Outcome**: **120 / 126 pass**, **6 / 126 `compile_failed`**. Nineteen of 24 harness-bearing packages pass 100%, including all 8 `lakeport-desktop` harnesses (`WindowsConformanceShared`, `WindowsConformanceProofAudit`, `WindowsConformanceBadRestore`, `WindowsConformanceGen1`, `WindowsConformanceGen2`, `HttpSpanConsumer`, `SpanConsumer`, `NativeEventVectors`), all 7 `lakeport-plugin-transport` harnesses, all 4 `lakeport-style` and `lakeport-context` harnesses, and all 3 `lakeport-codec` and `lakeport-signals` harnesses.
- **Resource bounds**: Peak RSS across passing harnesses was 1,603.4 MiB (max passing walltime 47.455s); overall peak RSS was 3,093.8 MiB on the refused `lakeport-virtual` harness. Hierarchical cgroup OOM counter remained unchanged at 11 throughout.

### Harness runner and non-library fixture repairs

Two defects discovered during planning and elaboration were fixed without weakening policies or touching pinned library modules:

1. **Multi-segment fixture namespace overlay** in [harness_audit.py](../../tools/proof-audit/harness_audit.py): compiling a multi-segment fixture such as `LakeportWeb.Entry` into an isolated context directory previously shadowed sibling library modules under `LakeportWeb.*` and hid `.ir.sig` files (such as `LakeportWeb.Wire.UInt32.ir.sig`) from Lean's interpreter. `prepare_namespace_overlay()` now symlinks sibling verified library artifacts (`.olean`, `.olean.private`, `.olean.server`, `.ilean`, `.ir`, `.ir.sig`) while unlinking any stale target-output symlinks prior to compilation. The runner also adds bounded `--jobs N` (`1..4`, `ProcessPoolExecutor` with per-PID isolated runtime directories), LPT scheduling, hash-verified `--resume`, soft `--time-budget`, and `--retry-timeouts`.
2. **Example fixture tactic drift** in [AppLifetime.lean](../../examples/reactive-app/AppLifetime.lean): this example module (outside the pinned library set) broke after `IdentityTable.prune` was added to `Lakeport.App.stage`. Adding `dsimp only at done` before `split at done` and rewriting with the library theorem `live_prune_iff` restored all 7 dependent harnesses (`packages/lakeport-app-memo/IRAudit.lean` and 6 `packages/lakeport-app/tests/*.lean`).

### Non-passing harnesses (6 files, preserved honestly)

No failing harness was reclassified as a negative/canary fixture, weakened with `sorry`/`native_decide`, or granted an RSS cap increase.

| Harness | Package | Classification | Exit / Limit | Wall (s) | Peak RSS (MiB) | Exact diagnostic |
| --- | --- | --- | --- | ---: | ---: | --- |
| `packages/lakeport-app/scripts/retention-audit.lean` | `lakeport-app` | `stale_api_constant_reference` | `rc=1` | 2.387 | 1,583.0 | Unknown constant `ViewApi.InputProps` (and removed `ViewApi.ButtonProps`) in retention whitelist |
| `packages/lakeport-cli/tests/setup_admission_proofs.lean` | `lakeport-cli` | `walltime_budget_refused_420s_host_contention` | `rc=-15`, `walltime_timeout_420s` | 423.261 | 893.1 | Exceeded 420s walltime budget under heavy shared-host CPU contention (load average ~40–52; ~17% CPU share to `lean -j1`); remains unaccepted |
| `packages/lakeport-host/tests/RendererLayerB.lean` | `lakeport-host` | `decide_reduction_stuck` | `rc=1` | 0.938 | 560.5 | Line 19: `by decide` stuck reducing `b5.forest.rootIds = [i0]` against pinned `LakeportHost.Renderer.Operations` |
| `packages/lakeport-virtual/tests/Tests.lean` | `lakeport-virtual` | `rss_budget_refused_3072mb` | `rc=-15`, `rss_limit_3072MB_exceeded_3088MB` | 18.056 | 3,093.8 | Exceeded enforced 3,072 MiB RSS cap during kernel `by decide` elaboration |
| `packages/lakeport-web/tests/Schema3Admission.lean` | `lakeport-web` | `stale_api_identifier_reference` | `rc=1` | 2.393 | 848.8 | Line 5: unknown identifier `Wire2.Reply2.Header` under `import LakeportWeb.Entry2.Projection` |
| `packages/lakeport-web/tests/WirePhysical.lean` | `lakeport-web` | `stale_api_constructor_reference` | `rc=1` | 6.692 | 775.8 | Line 11: unknown constant `Lakeport.Web.Wire2.Reject.Refusal.legacyUnsupportedEvent` |

---

## 2. Library proof-checker limits investigation

Evidence bundle: [manifest.json](../../tools/proof-audit/evidence/checker-limits-20261125/manifest.json) · [lean4lean-fuel-resolution.json](../../tools/proof-audit/evidence/checker-limits-20261125/lean4lean-fuel-resolution.json) · [nanoda-stack-probes.json](../../tools/proof-audit/evidence/checker-limits-20261125/nanoda-stack-probes.json) · [lakeport-web.json](../../tools/proof-audit/evidence/checker-limits-20261125/packages/lakeport-web.json) · [verification-summary.json](../../tools/proof-audit/evidence/checker-limits-20261125/verification-summary.json).

### Lean4Lean deterministic timeout on `lakeport-web` — resolved

The prior `lakeport-web` receipt (`ff6d44f246e47e851296004286953e818c69063466541de1d90494119e56fec4`) passed 4/6 kernels and hit `checker_limit_deterministic_timeout` in `lean4lean` on `Lakeport.Web.Wire2.Reply2.Structural.op_tag`.

Probing the installed `lean4lean` binary (`sha256=baaec030a70c78562ced2c75866ab0d2410e81ce680b835179ed16570ad5ef97`) revealed six valid finite `--config` `FuelConfig` fields: `etaExpand`, `inductiveFuel`, `lazyDelta`, `recDepth`, `whnf`, and `whnfEager`. These are finite reduction-step budgets only; no soundness check, axiom restriction, or kernel invariant is weakened.

[audit.py](../../tools/proof-audit/audit.py) now passes explicit finite fuel bounds via `build_lean4lean_cmd()` (`whnf=1_000_000`, `whnfEager=1_000_000`, `lazyDelta=1_000_000`, `etaExpand=100_000`, `recDepth=100_000`, `inductiveFuel=100_000`). Re-running `lakeport-web` through `audit.py` produced receipt `95125e39ade03bdee734e3619e6b51cbfd5746f442fa76335619cc071d1c8105` with **5/6 kernels passing**:

| Kernel | Result | Wall (s) | Peak RSS (MiB) | Notes |
| --- | --- | ---: | ---: | --- |
| `leanchecker` | pass | 47.872 | 511.0 | — |
| `leanchecker-paranoid` | pass | 69.266 | 517.5 | — |
| `lean4lean` | **pass** | **94.368** | **425.6** | Checked all 15,228 exported declarations (`op_tag` completed in 3,940 ms) |
| `con-leche` | pass | 94.807 | 527.3 | — |
| `con-ron` | pass | 78.186 | 732.9 | — |
| `nanoda_bin` | `checker_limit_stack_overflow` | 33.663 | 998.1 | `rc=-6`; sole remaining error in strict offline verification |

Across the 29 library-bearing packages (combining this refreshed `lakeport-web` receipt with the retained 28 package receipts), kernel executions stand at **169 / 174 passing**. The only remaining failures across all 29 library-bearing packages are the five `nanoda_bin` stack/memory limits below.

### Nanoda stack-scaling probes across all 5 packages — pinned as structural limits

All five packages that failed `nanoda_bin` at the 64 MiB native stack baseline (`lakeport-command-bytes`, `lakeport-data-codec`, `lakeport-effects`, `lakeport-style`, `lakeport-web`) were probed under both `RLIMIT_STACK` and `RUST_MIN_STACK` at **256 MiB** and **512 MiB** while holding `num_threads=1`, strict standard-axiom flags (`Classical.choice`, `Quot.sound`, `propext`), `unpermitted_axiom_hard_error=true`, and the enforced **3,072 MiB** RSS cap constant (`nanoda_bin` `sha256=cbf13950fc4a48f635a0beceeb5ed32dd82568b870cfd081b6391c1f2cf02ba5`):

| Package | 64 MiB baseline | 256 MiB probe | 512 MiB probe |
| --- | --- | --- | --- |
| `lakeport-command-bytes` | stack overflow (`rc=-6`, 875.4 MiB) | stack overflow (`rc=-6`, 3,047.6 MiB) | `budget_refused` (`rc=-15`, 3,075.3 MiB) |
| `lakeport-data-codec` | stack overflow (`rc=-6`, 871.0 MiB; 128 MiB: 1,598.5 MiB) | stack overflow (`rc=-6`, 3,042.6 MiB) | `budget_refused` (`rc=-15`, 3,077.4 MiB) |
| `lakeport-effects` | stack overflow (`rc=-6`, 868.8 MiB) | stack overflow (`rc=-6`, 3,055.0 MiB) | `budget_refused` (`rc=-15`, 3,075.5 MiB) |
| `lakeport-style` | stack overflow (`rc=-6`, 966.7 MiB) | `budget_refused` (`rc=-15`, 3,079.3 MiB) | `budget_refused` (`rc=-15`, 3,074.3 MiB) |
| `lakeport-web` | stack overflow (`rc=-6`, 998.4 MiB) | `budget_refused` (`rc=-15`, 3,078.8 MiB) | `budget_refused` (`rc=-15`, 3,075.4 MiB) |

In every case, Nanoda's heap scales ~12–14x with stack depth (~870–998 MiB at 64 MiB stack, ~1,598 MiB at 128 MiB, ~3,042–3,079 MiB at 256 MiB), hitting the enforced 3,072 MiB RSS cap before deep recursive stack exhaustion resolves. All five packages already pass the other five independent kernels (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `con-leche`, `con-ron`). `audit.py` therefore retains the 64 MiB native stack and 3,072 MiB RSS cap; these five `nanoda_bin` limits are pinned as structural checker scaling limits rather than proof defects.

---

## 3. Independent 6-kernel replay of required-split guard terms

Evidence bundle: [manifest.json](../../tools/proof-audit/evidence/required-split-guards-20261125/manifest.json) · [required_split_guards.json](../../tools/proof-audit/evidence/required-split-guards-20261125/bundles/required_split_guards.json) · [lakeport-cli.json](../../tools/proof-audit/evidence/required-split-guards-20261125/packages/lakeport-cli.json) · [required-subjects.json](../../tools/proof-audit/evidence/required-split-guards-20261125/required-subjects.json) · [verification-summary.json](../../tools/proof-audit/evidence/required-split-guards-20261125/verification-summary.json).

Following [verified eager split startup](verified-eager-split-startup-acceptance.md), [audit.py](../../tools/proof-audit/audit.py) registers the `required_split_guards` bundle targeting `LakeportCli.WasmSplit`. Both the targeted bundle and the full `lakeport-cli` package (**64 modules, 640 subjects**) at `e12752dcaaa2c37da0639f2a4b633e4ba163fa80` were replayed across all six independent kernels:

| Target | Receipt SHA-256 | Kernels | `leanchecker` | `leanchecker-paranoid` | `lean4lean` | `nanoda_bin` | `con-leche` | `con-ron` | Offline verify |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `required_split_guards` bundle | `41209e22...c1dc8f` | **6/6** | 18.958s / 165.2M | 28.791s / 139.0M | 37.637s / 139.0M | 13.445s / 139.0M | 27.614s / 139.0M | 11.399s / 192.6M | `verified=true`, `export_reverified=true`, `error_count=0` |
| `lakeport-cli` package (64 mods / 640 subj) | `dc67248b...7bcb54` | **6/6** | 25.153s / 589.4M | 31.265s / 614.6M | 31.904s / 514.6M | 18.858s / 256.4M | 37.790s / 501.8M | 16.522s / 544.4M | `verified=true`, `export_reverified=true`, `error_count=0` |

### Verified guard theorem closures (identical in bundle and full CLI package exports)

| Theorem (`LakeportCli.WasmSplit.*`) | Axioms | Extra axioms | Transitive decls | `type_sha256` |
| --- | --- | --- | ---: | --- |
| `admitSplitOutcome_required_failure` | `propext` | none | 410 | `d613ddca1e037a0812ae85b3e766745ec13447c1e0c2521141eb9abae8b37231` |
| `admitSplitOutcome_required_success` | `propext` | none | 410 | `0da8c190bff3a2188dce87cef187984d26925dbd70839d8e4a49ad16298a717b` |
| `admitSplitOutcome_auto` | `propext` | none | 410 | `a69010b23709aab669d1755ffa64410cbc2b69aa89b7dae8aea74dcfb190cf7e` |
| `makeSplitStartupDescriptor_rejects_bad_digest` | `Classical.choice`, `Quot.sound`, `propext` | none | 5,245 | `2a58fca0a245486cf98cee54626458b1198a91ae25c6db1888a41a88a834161a` |

All four theorems pass with zero extra axioms (`extra_axioms=[]`) and identical `type_sha256` and `type_alpha_u_sha256` digests in both the dedicated bundle and the full `lakeport-cli` package export. As with all Lean kernel replay receipts, this certifies the Lean decision functions and descriptor validators, not Binaryen binary execution or browser streaming hydration.
