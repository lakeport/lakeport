# Lakeport Proof Audit & Multi-Kernel Independent Replay (`tools/proof-audit/`)

Pinned Lean `4.35.0` (commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) source-closure inventory, exact kernel axiom closure audit, independent multi-kernel NDJSON replay, offline receipt verification, and rejecting canary suite.

> **Scope & Trust Boundary:** Independent logical kernel replay checks Lean proof terms and exact transitive axiom closures (`["propext", "Quot.sound", "Classical.choice"]`) against exported `lean4export 3.1.0` NDJSON files. It does **not** prove C/Wasm runtime conformance, native/iOS/Android/Web runtime behavior, or the soundness of `@[extern]` / `@[implemented_by]` / `unsafe` / `partial` runtime code. Those remain separate verification gates.

## Scripts

1. [`inventory.py`](inventory.py) — Pre-check static inventory and classification of all 30 Lean packages under `packages/` (including the 28 historical packages from Doc 263 plus `lakeport-cli` and `lakeport-shadcn`), M7 initializer/metaprogram/FFI scan, pinned toolchain & `bwrap` probe, and full `SHA-256` source manifest (`evidence/inventory.json`, `evidence/source-manifest.json`).
   - Classification of public/runtime/proof targets vs deliberate negative/canary fixtures is locked **before** running any compiler or checker; failing current proofs are never reclassified as archived.
2. [`inspect_module.lean`](inspect_module.lean) — Lean 4.35.0 module inspector using `Lean.importModules ... (trustLevel := 0) (loadExts := false)` (does not execute module environment extension initializers) to enumerate every elaborated `thmInfo`, local `axiom`/`opaque`/non-safe def, and exact body-walked transitive axiom closure per module.
3. [`ndjson_axioms.py`](ndjson_axioms.py) — Pure-Python independent parser for `lean4export 3.1.0` NDJSON exports (zero Lean runtime or `.olean` execution). Recomputes exact transitive axiom closures directly from exported proof/type expressions, computes alpha-invariant Merkle `type_sha256` digests for every theorem statement, and enforces the strict permitted-axiom policy.
4. [`audit.py`](audit.py) — Sequential, lock-respecting, resource-guarded runner:
   - Acquires `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` then `/home/ubuntu/.cache/lakeport/locks/lean-build.lock` in exact protocol order for every `lean -j1` compilation.
   - Runs strictly **one** Lean compiler or external checker process at a time (`lean -j1`, `con-leche --verified --jobs=1`, `con-ron --verified --jobs=1`, `nanoda_bin` with `num_threads: 1` and `unpermitted_axiom_hard_error: true`).
   - Enforces host `MemAvailable >= 16 GiB`, cgroup headroom `>= 16 GiB`, unchanged cgroup `oom_kill`, and disk free `>= 10 GiB` before every step. All caches/oleans/exports/`TMPDIR` live disk-backed under `/home/ubuntu/.cache/lakeport/tasks/proof-audit` (never `/dev/shm`).
   - Replays exported NDJSON sequentially through all 6 bundled Lean 4.35.0 independent kernels:
     1. `leanchecker --silent --from-export <export.ndjson>`
     2. `leanchecker-paranoid --silent --from-export <export.ndjson>`
     3. `lean4lean --import <export.ndjson>`
     4. `nanoda_bin <config.json>` (`permitted_axioms: ["propext", "Quot.sound", "Classical.choice"]`, `unpermitted_axiom_hard_error: true`, `num_threads: 1`)
     5. `con-leche --verified --jobs=1 <export.ndjson>`
     6. `con-ron --verified --jobs=1 <export.ndjson>`
   - `--require-sandbox` fails closed if `bwrap` user/net namespace isolation is unavailable on the host (never silently downgrades).
5. [`verify_receipt.py`](verify_receipt.py) — Offline verifier that re-hashes toolchain binaries, `.lean` source files, and `.ndjson` exports, re-parses the NDJSON to check every subject's `type_sha256` and exact axiom closure, checks kernel outcomes, and fails closed on `--require-sandbox`.
6. [`run_canaries.py`](run_canaries.py) — Runs 6 rejecting canaries (`stale_export`, `wrong_subject`, `tampered_manifest`, `forbidden_axiom_sorry`, `forbidden_axiom_custom`, `sandbox_fail_closed`) in an isolated scratch directory and records structured evidence in `evidence/canaries.json`.
7. [`summarize.py`](summarize.py) — Aggregates all receipts into `evidence/audit-summary.json` with a complete `SHA-256` receipt index.

## Usage

```bash
# 1. Pre-check inventory & source hash manifest
python3 tools/proof-audit/inventory.py

# 2. Priority Tier 1 bundles + test harnesses + core/host/cli packages (6 independent kernels)
python3 tools/proof-audit/audit.py --priority-bundles --test-harnesses --packages lakeport-cli,lakeport-core,lakeport-host

# 3. Audit remaining packages sequentially (one compiler/checker at a time)
python3 tools/proof-audit/audit.py --packages lakeport-codec,lakeport-signals,lakeport-data-codec,lakeport-memo,lakeport-app,lakeport-app-memo,lakeport-producer,lakeport-command-bytes

# 4. Run rejecting canary suite
python3 tools/proof-audit/run_canaries.py

# 5. Offline verify a kept bundle receipt
python3 tools/proof-audit/verify_receipt.py tools/proof-audit/evidence/bundles/scheduler.json
python3 tools/proof-audit/verify_receipt.py tools/proof-audit/evidence/bundles/renderer_fast_placement.json

# 6. Aggregate summary & receipt SHA-256 index
python3 tools/proof-audit/summarize.py
```

## Sandbox Status (`bwrap`)

On this Ubuntu host, `/proc/sys/kernel/apparmor_restrict_unprivileged_userns=1` and `/usr/bin/bwrap` (`0.9.0`, mode `0755`) cannot create unprivileged user or network namespaces (`bwrap: setting up uid map: Permission denied`; `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`). Every receipt records `sandbox.sandbox_usable: false` and the exact probe stderr; `--require-sandbox` fails closed. Do **not** feed unknown external `.olean` or `.ndjson` artifacts into this pipeline without a working host sandbox.
