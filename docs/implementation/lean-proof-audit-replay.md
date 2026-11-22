# Lean 4.35.0 Proof Audit & Independent Kernel Replay

**Date:** 2026-11-22  
**Branch / Base Commit:** `t3/lean-proof-audit` based on `549b951692103e63a450c636dbf82fa7d8f0237e`  
**Toolchain:** Pinned Lean `4.35.0` (`commit eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Lake `5.0.0-src+eb6cafb`)  
**Tooling & Evidence Root:** [`tools/proof-audit/`](../../tools/proof-audit/README.md)

## 1. Scope & Trust Boundary

This note records the implementation and first-wave execution of Lakeport's source-bound Lean 4.35.0 proof audit and independent multi-kernel replay harness, following [Doc 15 Section 7](../research/15-compiler-runtime-wasm-performance.md) and the package baseline in [Doc 263](263-completion-register-and-plan.md).

**Distinction of guarantees (critical):**

- **What independent logical replay verifies:** Every audited theorem elaborates cleanly under pinned Lean `4.35.0`, its proof term and type are accepted by up to **6 independent kernel checkers** (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`), its transitive axiom closure is strictly a subset of `[propext, Quot.sound, Classical.choice]` (verified by both `inspect_module` with `loadExts := false` and independent pure-Python NDJSON traversal), and its alpha-invariant statement digest (`type_sha256`) and source-closure SHA-256 hashes bind the receipt to exact repository sources.
- **What this audit does NOT verify:** C/Wasm runtime conformance, `@[extern]` / `@[implemented_by]` native code, Wasm ABI/glue lowering, or cross-platform Web / Desktop / iOS / Android runtime behavior. Those remain separate runtime/platform gates.
- **Model vs. executed definitions:**
  - `LakeportCli.Build.LeanScheduler` ([`LeanScheduler.lean`](../../packages/lakeport-cli/src/LakeportCli/Build/LeanScheduler.lean)) proves invariants directly over the executed pure Lean scheduler definitions (`resolveWorkerBudget`, `planNextWave`, etc.), which have zero M7 FFI/unsafe markers.
  - `LakeportHost.Renderer.Diff.FastPlacement` / `FastPlacementProof` / `Placement` / `CompleteDiff` ([Doc 264](265-keyed-placement-optimization.md)) prove placement validation, fallback, and diff refinement over the pure Lean renderer definitions; host-side DOM/native application of emitted ops remains a runtime conformance boundary.

## 2. Architecture & Tooling Delivered

All new scripts and compact evidence live under [`tools/proof-audit/`](../../tools/proof-audit/README.md) with zero modifications to framework proofs, CLI sources, C/Wasm, mobile/desktop hosts, workflows, or existing docs:

| File | Role |
|---|---|
| [`tools/proof-audit/inventory.py`](../../tools/proof-audit/inventory.py) | Pre-check inventory across all 30 Lean packages, pre-classified file categories, M7 trust/metaprogram/FFI scan, pinned Lean 4.35.0 & `bwrap` probes, and 1,004-file SHA-256 `source-manifest.json`. |
| [`tools/proof-audit/inspect_module.lean`](../../tools/proof-audit/inspect_module.lean) | Strictly `loadExts := false` (zero initializer execution) memoized body-walking kernel axiom inspector, compiled once to disk-backed native binary under `/home/ubuntu/.cache/lakeport/tasks/proof-audit/bin/inspect_module`. |
| [`tools/proof-audit/ndjson_axioms.py`](../../tools/proof-audit/ndjson_axioms.py) | Independent pure-Python `lean4export 3.1.0` NDJSON parser, transitive axiom closure checker, and alpha-invariant Merkle `type_sha256` statement digest calculator. |
| [`tools/proof-audit/audit.py`](../../tools/proof-audit/audit.py) | Sequential, single-process (`lean -j1`, `--jobs=1`, `num_threads=1`), `flock`-respecting (`pure-compile.lock` then `lean-build.lock`), fail-closed 16 GiB resource-guarded (host `MemAvailable` **and** raw cgroup headroom, zero wait loops) 6-kernel replay runner with disk-backed stdout/stderr and 64 MiB soft `RLIMIT_STACK`. |
| [`tools/proof-audit/verify_receipt.py`](../../tools/proof-audit/verify_receipt.py) | Offline receipt verifier checking source-closure SHA-256s, NDJSON export SHA-256, alpha-invariant subject `type_sha256` digests, axiom policy, and fail-closed `--require-sandbox`. |
| [`tools/proof-audit/run_canaries.py`](../../tools/proof-audit/run_canaries.py) | 6-case rejecting canary suite (`--offline-only` or full Lean + `nanoda_bin`). |
| [`tools/proof-audit/summarize.py`](../../tools/proof-audit/summarize.py) | Aggregates all receipts into [`evidence/audit-summary.json`](../../tools/proof-audit/evidence/audit-summary.json) with a full receipt SHA-256 index. |

## 3. Pinned Toolchain, Checker Identities & Sandbox Probe

All artifacts were produced strictly with pinned Lean `4.35.0` (no `4.36` upgrade, no mixed `.olean` trees):

| Binary / Library | Bytes | SHA-256 |
|---|---:|---|
| `bin/lean` | 9,024 | `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38` |
| `bin/lake` | 13,416 | `8ba83c98f76562d03b8dbc33f1057151ba6cbb121679dde76b2260ccc90495e1` |
| `bin/leanexport` | 700,728 | `f6a6483d518a11b323c28b9bac176d2220df0e9fc3230833815db9586669c074` |
| `bin/leanchecker` | 59,656 | `12c38901cdbfab178f1bf6145dd30012e9a3b2c11ca695292a5884fa3cbaddb6` |
| `bin/leanchecker-paranoid` | 8,858,080 | `ca74d1e9a856149ed05acb600d8931a574dd9f465745beeaf93e3de7b7cbe274` |
| `bin/lean4lean` | 36,897,680 | `baaec030a70c78562ced2c75866ab0d2410e81ce680b835179ed16570ad5ef97` |
| `bin/nanoda_bin` | 1,339,280 | `cbf13950fc4a48f635a0beceeb5ed32dd82568b870cfd081b6391c1f2cf02ba5` |
| `bin/con-leche` | 17,613,744 | `23a32522ea2c79f4ec8b48916272b37a423bda171e57cd83cfcf142eec50e621` |
| `bin/con-ron` | 2,945,520 | `60f4ca9fb9436c323789fa49aae33af6dcd1b9b54b43a66b461779ce79fd8eec` |
| `lib/lean/libleanshared.so` | 231,113,560 | `efef27df56f2197139afe12f1a2b63913a05f1aba81ce88824c44100431ed8c4` |

### `bwrap` Sandbox Status (Honest Host Limitation)

`/usr/bin/bwrap` (`bubblewrap 0.9.0`, mode `0755`, SHA-256 `e318903862396f96de3df57264e0158682b952fd3fb53ac23d876413e7b30f71`) is installed on this VM, but unprivileged user namespaces are blocked by `/proc/sys/kernel/apparmor_restrict_unprivileged_userns = 1`:

- `bwrap --unshare-user ...` exits `1`: `bwrap: setting up uid map: Permission denied`
- `bwrap --unshare-net ...` exits `1`: `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`

Every receipt records `"sandbox": {"sandbox_usable": false, "apparmor_restrict_unprivileged_userns": "1", ...}` transparently. Passing `--require-sandbox` to `audit.py` or `verify_receipt.py` fails closed (verified by canary #6 below).

## 4. Pre-Check Inventory & Classification

Generated before any checking in [`evidence/inventory.json`](../../tools/proof-audit/evidence/inventory.json) (`sha256=b26ed0ef7269a338f0fa2b5b44c743613c778b95a900a12e7fa8f5740a8d2d67`) and [`evidence/source-manifest.json`](../../tools/proof-audit/evidence/source-manifest.json) (`sha256=5a6b42e3d2ce494e00f58875e81554032d218dffc60f800ebf4cd3433236eaf9`, 1,004 files):

- **30 Lean packages total** = all **28 historical Doc 263 packages** (`6,646` static theorems, up from `6,536` as `lakeport-host` FastPlacement/CompleteDiff obligations were added) **plus** `lakeport-cli` (`59` static theorems, including `52` in `LeanScheduler.lean`: `39` public + `13` private) and `lakeport-shadcn` (`9` library modules, `0` theorems).
- **968 Lean files / 6,705 static theorems** pre-classified before any compilation:
  - `runtime_closure_library`: 220 files / 2,198 static theorems (2,139 pub, 59 priv)
  - `public_proof_library`: 604 files / 4,444 static theorems (4,360 pub, 84 priv)
  - `current_test_harness`: 99 files / 45 static theorems
  - `deliberate_negative_or_canary_fixture`: 33 files / 15 static theorems (pre-classified under `packages/lakeport-context/prefreeze/` and `packages/lakeport-context/tests/import-fixtures/`)
  - `example_bound_library`: 2 files / 3 static theorems (`lakeport-web` example entry bindings)
  - `build_config`: 10 `lakefile.lean` files
- **Static `sorry` / custom `axiom` / `native_decide` scan:** **0 hits** across all 935 non-fixture Lean files; all hits reside strictly inside the pre-classified `deliberate_negative_or_canary_fixture` directory trees.
- **Why default `lake build` / `lake check` cannot be used as a blanket pass:**
  - `lakeport-host`: default `LakeportHost` target imports only `Reference` + `Protocol` (**2/32** library modules), omitting all `Renderer` / `CompleteDiff` / `FastPlacement` / `FastPlacementProof` modules.
  - `lakeport-session`: default `LakeportSession` target imports only `Ids` / `Broker` / `Proofs` (**4/375** library modules), omitting all 369 `Supervisor/*` modules.
  - `lakeport-web`: default `LakeportWeb` target roots `LakeportWeb.Entry2.Root` only, omitting non-`Entry2` `Session`/`Wire`/`Guarantees`/`Entry`/`Oracle` modules.
  - 16 packages have `lakefile.toml` without `lake-manifest.json` (where `lake check` refuses to start); 3 packages (`lakeport-cli`, `lakeport-context-display`, `lakeport-desktop`) have no lakefile.
  - Therefore `audit.py` builds the **explicit source-module graph directly via `lean -j1`** into an isolated disk-backed `.olean` tree (`/home/ubuntu/.cache/lakeport/tasks/proof-audit/olean`), ensuring every targeted module is compiled, inspected, and exported without silent omission.

### M7 Trust, Metaprogram, Initializer & FFI Inventory

Across all 30 packages' library modules, **23 packages have zero M7 markers**; only 7 packages contain M7 markers:

- `lakeport-cli`: `import Lean` (48 files), `partial` (29), `@[extern]` (`Ffi.lean`), `initialize` (`Toolchain.lean`). **`LeanScheduler.lean` is completely M7-clean (0 markers).**
- `lakeport-context`: `unsafe` (8 files), `partial` (4), `import Lean` (4); kernel walk confirms `user_non_safe_defs` in 8 tooling modules, 0 local axioms, 3 local opaques.
- `lakeport-context-display`: `unsafe` (2 files); kernel walk confirms `user_non_safe_defs` in 2 tooling modules, 0 local axioms.
- `lakeport-json`: `@[implemented_by]` (5 files: `Monoid.lean`, `Parser.lean`, `Serializer.lean`, `Swar.lean`, `Tape.lean`; runtime optimization boundary, 0 local axioms).
- `lakeport-core`, `lakeport-view`, `lakeport-session`: `macro`/`elab` syntax files only (1, 1, and 2 files respectively).

`inspect_module` loads every `.olean` strictly with `loadExts := false`, preventing any `initialize` hook or environment extension code from executing during audit inspection.

## 5. Audited Results

### 5.1 Priority Bundles (6/6 Independent Kernels PASS, Offline Verified)

| Priority Bundle | Receipt | Subjects Audited | NDJSON Size & SHA-256 | Exact Axiom Closure | 6 Independent Kernels | Offline `verify_receipt.py` |
|---|---|---:|---|---|---|---|
| **Scheduler** (`LakeportCli.Build.LeanScheduler`) | [`bundles/scheduler.json`](../../tools/proof-audit/evidence/bundles/scheduler.json) (`f7f516df...`) | **81** non-helper (68 pub + 13 priv; covers all 39 user pub + 13 priv = 52 obligations) | 20.57 MB (`885d2210...`) | `[Classical.choice, Quot.sound, propext]` | **6/6 PASS** (`leanchecker` 7.3s, `leanchecker-paranoid` 9.5s, `lean4lean` 12.2s, `nanoda_bin` 5.4s, `con-leche` 11.3s, `con-ron` 6.2s) | **PASS** (`error_count: 0`) |
| **Renderer / FastPlacement** (`FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`) | [`bundles/renderer_fast_placement.json`](../../tools/proof-audit/evidence/bundles/renderer_fast_placement.json) (`bd77d5fd...`) | **127** non-helper including **48/48 `FastPlacementRegression` subjects** (`0` missing) | 55.35 MB (`f8385198...`) | `[Classical.choice, Quot.sound, propext]` | **6/6 PASS** (`leanchecker` 35.3s, `leanchecker-paranoid` 38.0s, `lean4lean` 39.8s, `nanoda_bin` 27.1s, `con-leche` 43.2s, `con-ron` 21.6s) | **PASS** (`error_count: 0`) |

Both priority NDJSON exports are retained on disk under `/home/ubuntu/.cache/lakeport/tasks/proof-audit/exports/` so `verify_receipt.py` can re-verify source hashes, export hashes, and per-theorem alpha-invariant `type_sha256` digests offline at any time.

### 5.2 Package-Level Audit Matrix (19/30 Audited, 0 Compile or Axiom Failures)

Across the **19 audited packages**:
- **322 / 322** targeted library modules compiled cleanly under pinned Lean `4.35.0` (`0` compile failures).
- **15,226** elaborated `thmInfo` declarations / **3,930** non-helper theorems audited.
- **0** local axioms declared; **0** extra/unpermitted axioms (`global_union_axioms = ["Classical.choice", "Quot.sound", "propext"]`).

| Package | Doc 263 | Targeted / Lib Mods | Non-Helper Thms (Elab) | Axioms | `leanchecker` | `paranoid` | `lean4lean` | `nanoda_bin` | `con-leche` | `con-ron` | Receipt |
|---|:---:|---:|---:|---|:---:|:---:|:---:|:---:|:---:|:---:|---|
| `lakeport-cli` (`LeanScheduler`) | No | 1 / 58 | 81 (224) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-cli.json`](../../tools/proof-audit/evidence/packages/lakeport-cli.json) |
| `lakeport-host` | Yes | 32 / 32 | 821 (2,104) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-host.json`](../../tools/proof-audit/evidence/packages/lakeport-host.json) |
| `lakeport-core` | Yes | 8 / 8 | 261 (1,494) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-core.json`](../../tools/proof-audit/evidence/packages/lakeport-core.json) |
| `lakeport-codec` | Yes | 3 / 3 | 30 (71) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-codec.json`](../../tools/proof-audit/evidence/packages/lakeport-codec.json) |
| `lakeport-signals` | Yes | 13 / 13 | 181 (1,715) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-signals.json`](../../tools/proof-audit/evidence/packages/lakeport-signals.json) |
| `lakeport-memo` | Yes | 21 / 21 | 112 (465) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-memo.json`](../../tools/proof-audit/evidence/packages/lakeport-memo.json) |
| `lakeport-app` | Yes | 13 / 13 | 277 (900) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-app.json`](../../tools/proof-audit/evidence/packages/lakeport-app.json) |
| `lakeport-app-memo` | Yes | 15 / 15 | 78 (297) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-app-memo.json`](../../tools/proof-audit/evidence/packages/lakeport-app-memo.json) |
| `lakeport-producer` | Yes | 3 / 3 | 78 (214) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-producer.json`](../../tools/proof-audit/evidence/packages/lakeport-producer.json) |
| `lakeport-view` | Yes | 2 / 2 | 5 (7) | `propext` | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-view.json`](../../tools/proof-audit/evidence/packages/lakeport-view.json) |
| `lakeport-json` | Yes | 10 / 10 | 160 (735) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-json.json`](../../tools/proof-audit/evidence/packages/lakeport-json.json) |
| `lakeport-xml` | Yes | 10 / 10 | 98 (564) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-xml.json`](../../tools/proof-audit/evidence/packages/lakeport-xml.json) |
| `lakeport-context` | Yes | 11 / 11 | 5 (19) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-context.json`](../../tools/proof-audit/evidence/packages/lakeport-context.json) |
| `lakeport-context-display` | Yes | 2 / 2 | 8 (29) | std3 | PASS | PASS | PASS | PASS | PASS | PASS | [`lakeport-context-display.json`](../../tools/proof-audit/evidence/packages/lakeport-context-display.json) |
| `lakeport-data-codec` | Yes | 7 / 7 | 121 (629) | std3 | PASS | PASS | PASS | LIMIT* | PASS | PASS | [`lakeport-data-codec.json`](../../tools/proof-audit/evidence/packages/lakeport-data-codec.json) |
| `lakeport-command-bytes` | Yes | 5 / 5 | 59 (225) | std3 | PASS | PASS | PASS | LIMIT* | PASS | PASS | [`lakeport-command-bytes.json`](../../tools/proof-audit/evidence/packages/lakeport-command-bytes.json) |
| `lakeport-style` | Yes | 12 / 12 | 171 (419) | std3 | PASS | PASS | PASS | LIMIT* | PASS | PASS | [`lakeport-style.json`](../../tools/proof-audit/evidence/packages/lakeport-style.json) |
| `lakeport-web` | Yes | 154 / 156† | 1,384 (5,115) | std3 | PASS | PASS | LIMIT** | LIMIT* | PASS | PASS | [`lakeport-web.json`](../../tools/proof-audit/evidence/packages/lakeport-web.json) |
| `lakeport-desktop` | Yes | 0 / 0 | 0 (0) | n/a | — | — | — | — | — | — | [`lakeport-desktop.json`](../../tools/proof-audit/evidence/packages/lakeport-desktop.json) |

`std3` = subset of `[Classical.choice, Quot.sound, propext]`.  
† `lakeport-web` omits the 2 pre-classified `example_bound_library` modules that import `examples/*` app modules.

#### Upstream Checker-Limit Findings (Transparently Recorded, Not Soundness Failures)

1. **\* `nanoda_bin` Rust stack overflow (`rc = -6`, `fatal runtime error: stack overflow, aborting`):** Occurs deterministically on `lakeport-data-codec` (13.3s, 870.9 MB RSS) and downstream packages importing it (`lakeport-command-bytes` 875.4 MB, `lakeport-style` 956.1 MB, `lakeport-web` 988.8 MB), even after raising soft `RLIMIT_STACK` to 64 MiB. All 4 packages still pass `leanchecker`, `leanchecker-paranoid`, `con-leche`, `con-ron`, and independent `ndjson_axioms` policy verification (`policy_ok = true`), and 3 of 4 also pass `lean4lean`.
2. **\*\* `lean4lean` default heartbeat timeout (`rc = 1`, 47.2s, 383.0 MB RSS):** Hits `(kernel) deterministic timeout` at `Lakeport.Web.Wire2.Reply2.Structural.op_tag` inside `lakeport-web` (154.86 MB NDJSON export). `lakeport-web` passes 4/6 independent kernels (`leanchecker`, `leanchecker-paranoid`, `con-leche`, `con-ron`) plus `ndjson_axioms` (`policy_ok = true`, zero extra axioms).

### 5.3 Rejecting Canary Suite (6/6 Rejected as Expected)

Recorded in [`evidence/canaries.json`](../../tools/proof-audit/evidence/canaries.json) (`sha256=8ee880430cb7cb08d2c69aac53a1997d0823b0bb2345a77d4d532e4d5514f61d`, `mode: "full_lean_and_nanoda"`):

1. `baseline_clean_control`: clean synthetic theorem passes `lean`, `leanexport`, `ndjson_axioms`, and `nanoda_bin` (`rc = 0`).
2. `stale_export`: mutating a source file after receipt generation is rejected with `STALE_SOURCE_SHA256`.
3. `wrong_subject`: missing subject and substituted statement type are rejected with `MISSING_SUBJECT` and `WRONG_SUBJECT_TYPE_DIGEST`.
4. `tampered_manifest`: single-nibble receipt `export_sha256` tamper is rejected with `MANIFEST_DIGEST_MISMATCH`.
5. `forbidden_axiom_sorry`: `sorry` proof is rejected by both `ndjson_axioms` (`extra_axioms: ["sorryAx"]`) and `nanoda_bin` (`rc = 1`, `Error: export file declares unpermitted axiom "sorryAx"`).
6. `forbidden_axiom_custom`: custom `axiom LakeportCanary.bogus : Prop` is rejected by both `ndjson_axioms` and `nanoda_bin` (`rc = 1`, `unpermitted axiom "LakeportCanary.bogus"`).
7. `sandbox_fail_closed`: `--require-sandbox` fails closed in both `audit.py` (`rc = 1`) and `verify_receipt.py` (`FAIL_CLOSED_SANDBOX_REQUIRED`).

### 5.4 Test Harnesses

Recorded in [`evidence/test-harnesses.json`](../../tools/proof-audit/evidence/test-harnesses.json) (`sha256=43d11238d256c1871581d37fb0d849171a4f5040c91bde3581be3ffffe71e4ec`):

- `packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean`: **PASS** (`rc = 0`, 26.8s, 488.0 MB RSS).
- `packages/lakeport-host/tests/RendererLayerB.lean`: **PASS** (`rc = 0`, 2.3s, 573.2 MB RSS).
- **Deferred for re-run (3 harnesses):** `FastPlacementRegression.lean` (its 48 proof subjects were already independently replayed 6/6 via `bundles/renderer_fast_placement.json`; the standalone harness check ran before `LakeportHost.Renderer.Correctness` was cached, which is now compiled), `HttpSpanConsumer.lean`, and `SpanConsumer.lean` (awaiting `LakeportEffects` compilation).

## 6. Unrun / Resource-Guard-Deferred Gates

During this wave, shared cgroup headroom (`memory.max - memory.current` in `app-t3code-agents.slice`) dropped below the strict **16 GiB** safety floor (`14.51 GiB` raw headroom at final check, `mem_available_gib = 32.96`, `cgroup_oom_kill = 11` unchanged). Per fail-closed resource safety policy, no further Lean/checker workloads were launched and no busy-wait loops were used.

**11 packages remain unrun (all remain in the eventual full-repo goal):**

| Package | Doc 263 | Lib Modules | Static Theorems | Status / Note |
|---|:---:|---:|---:|---|
| `lakeport-router` | Yes | 4 | 35 | Unrun (resource guard; `.olean`s already compiled as deps) |
| `lakeport-effects` | Yes | 6 | 88 | Unrun (resource guard; unblocks 2 desktop span harnesses) |
| `lakeport-virtual` | Yes | 7 | 78 | Unrun (resource guard) |
| `lakeport-primitives` | Yes | 15 | 41 | Unrun (resource guard) |
| `lakeport-shadcn` | No | 9 | 0 | Unrun (resource guard) |
| `lakeport-plugin-device-platform` | Yes | 9 | 17 | Unrun (resource guard) |
| `lakeport-plugin-media-device` | Yes | 6 | 22 | Unrun (resource guard) |
| `lakeport-plugin-on-device-ai` | Yes | 1 | 14 | Unrun (resource guard) |
| `lakeport-plugin-storage` | Yes | 3 | 21 | Unrun (resource guard) |
| `lakeport-plugin-transport` | Yes | 10 | 34 | Unrun (resource guard) |
| `lakeport-session` | Yes | 375 | 3,581 | Unrun (resource guard; largest proof package) |

### Resume Commands (when BOTH host `MemAvailable >= 16 GiB` and raw cgroup headroom `>= 16 GiB`)

```bash
# 1. Finish remaining non-session packages + re-run all 5 test harnesses
python3 tools/proof-audit/audit.py \
  --packages lakeport-router,lakeport-effects,lakeport-virtual,lakeport-primitives,lakeport-shadcn,lakeport-plugin-device-platform,lakeport-plugin-media-device,lakeport-plugin-on-device-ai,lakeport-plugin-storage,lakeport-plugin-transport \
  --test-harnesses --checker-timeout 180

# 2. Audit lakeport-session (375 modules, sequential lean -j1)
python3 tools/proof-audit/audit.py \
  --packages lakeport-session --checker-timeout 300

# 3. Refresh aggregated summary & verify all receipts offline
python3 tools/proof-audit/summarize.py
python3 tools/proof-audit/verify_receipt.py tools/proof-audit/evidence/bundles/scheduler.json
python3 tools/proof-audit/verify_receipt.py tools/proof-audit/evidence/bundles/renderer_fast_placement.json
```

## 7. Measured Resource & Disk Peaks

- **Peak `leanexport` RSS:** `1,244.9 MB` (`lakeport-web`, 154.86 MB NDJSON), `1,208.5 MB` (`lakeport-style`, 106.49 MB NDJSON).
- **Peak checker RSS (across all 19 packages & both bundles):** `nanoda_bin` `988.8 MB` (during stack overflow on `lakeport-web`), `con-ron` `721.4 MB`, `con-leche` `518.6 MB`, `leanchecker-paranoid` `503.8 MB`, `leanchecker` `501.5 MB`, `lean4lean` `383.0 MB`; all Tier 1 bundles (`scheduler`, `renderer_fast_placement`) stayed `<= 244.8 MB` RSS per checker.
- **Disk footprint:** `3.3 MB` committed under `tools/proof-audit/`; `468 MB` disk-backed cache under `/home/ubuntu/.cache/lakeport/tasks/proof-audit/` (`273 MB` `.olean`s + `194 MB` retained priority NDJSON exports + `300 KB` `inspect_module` binary; `/dev/shm` untouched).
- **Cgroup OOM kills:** remained `11` throughout (zero OOM kills caused by this audit).

## 8. Parent Integration Notes

- All changes are self-contained under `tools/proof-audit/` and this unnumbered note (`docs/implementation/lean-proof-audit-replay.md`), with zero edits to existing code, proofs, workflows, or numbered docs.
- Master summary receipt: [`tools/proof-audit/evidence/audit-summary.json`](../../tools/proof-audit/evidence/audit-summary.json) (`sha256=2b4af9edea800d6a465a67e8b5f0ac9715dd955eb819e0f38804fa4e11aed64b`).
- To enforce full sandboxed replay in CI, run on a runner where unprivileged user namespaces (`bwrap --unshare-user --unshare-net`) are permitted and pass `--require-sandbox` to both `audit.py` and `verify_receipt.py`.
