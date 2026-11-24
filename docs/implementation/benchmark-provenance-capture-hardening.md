# Benchmark Provenance Capture & Admission Hardening

- **Date:** 2026-11-22
- **Base Checkout:** `fac4ab5d` (following independent review commit `bf4edd25` / audit `109b9c1b`)
- **Branch:** `t3/benchmark-provenance-capture`
- **Scope:** `tools/benchmarks/**` and this unnumbered evidence note only. Zero changes to `packages/**`, `examples/benchmark-conformance/**`, `scripts/**`, `.github/**`, site, brand, or numbered docs.
- **Execution Scope:** Pure Node.js unit/negative/CLI tests and tiny synthetic scripts only. No real Lean, C, Emscripten (`emcc`), app compilation, or headless browser/device execution occurred in this tranche.

---

## 1. Residual Provenance Admission Defects Closed

Auditing `109b9c1b` / `fac4ab5d` exposed four concrete provenance admission gaps (plus one latent key-mismatch bug in `runner.mjs`):

1. **Unobserved `record-receipt` & implicit success defaults:**
   - `tools/benchmarks/run-benchmark.mjs` `record-receipt` never executed `buildCommand`, unconditionally hardcoded `buildOutput.exitCode: 0`, fabricated `summary: Built <cliPath>`, silently set `stdoutSha256: null` when `--build-log` did not exist, and never checked `--source-sha` against actual git `HEAD`.
   - `createCliBuildReceipt` defaulted `sourceTreeDirty = false`, `buildOutput.exitCode = 0`, and `sourceTreeSha256 = null`. An unsigned operator statement could therefore be accepted as valid build provenance without any build having occurred.
2. **Missing manifest digest bypass & weak final-mode toolchain check:**
   - `validateCliBuildReceipt` previously gated manifest checking on `expectedToolchainManifestSha256 && receipt.toolchain.manifestSha256 && mismatch`, allowing `receipt.toolchain.manifestSha256: null` to pass even when `expectedToolchainManifestSha256` was explicitly supplied.
   - Final mode only required a non-empty `toolchain.compiler` string rather than real observed toolchain manifest and compiler executable identities.
   - Additionally, `runner.mjs` passed `{ toolchainManifestSha256 }` to `verifyCliBinding`, which previously destructured only `{ toolchainManifest }`, causing `expectedToolchainManifestSha256` to be silently `null` during live runs.
3. **Exact negative fixture from `109b9c1b` previously passed:**
   - Calling `createCliBuildReceipt({ cliPath: '/usr/bin/true', sourceSha: '0123456789012345678901234567890123456789', toolchain: { compiler: 'synthetic-receipt-review' }, buildCommand: ['false'], buildOutput: { summary: 'No build was executed by this capture helper' } })` followed by `validateCliBuildReceipt(receipt, { ..., expectedToolchainManifestSha256: 'a'.repeat(64) })` previously returned `{ ok: true, errors: [] }` with `exitCode: 0` and `manifestSha256: null`.
4. **Leftover toolchain pin reference:**
   - `tools/benchmarks/tests/validator_negative.test.mjs` still referenced `lean 4.35.0-rc2`; updated to preserve the pinned stable toolchain (**Lean `4.35.0` + `emcc 3.1.44`**) without any automatic toolchain upgrade.

---

## 2. Implemented Changes

### A. Schema v2 & Explicit Capture / Binding Modes (`tools/benchmarks/lib/schema.mjs`)
- Bumped `CLI_RECEIPT_SCHEMA_VERSION` to `'lakeport-cli-build-receipt/2'` and recorded `LEGACY_CLI_RECEIPT_SCHEMA_VERSIONS = ['lakeport-cli-build-receipt/1']`.
- Added explicit enums:
  - `RECEIPT_CAPTURE_MODES`: `'observed-build-capture'` vs `'operator-asserted-manual'`.
  - `SOURCE_BINDING_MODES`: `'exact-commit'`, `'exact-input-closure-reuse'`, `'protocol-fixture'`.
  - `KNOWN_CLI_BUILD_RECIPES`: `'lakeport-cli-sh'` (`packages/lakeport-cli/build.sh` -> `packages/lakeport-cli/bin/lakeport`) and `'lakeport-cli-ps1'` (`packages/lakeport-cli/build.ps1` -> `packages/lakeport-cli/bin/lakeport.exe`), each declaring its CLI input closure (`build.sh`/`build.ps1`, `packages/lakeport-cli/c`, `packages/lakeport-cli/src`).
  - `TRUST_BOUNDARY_KINDS`: `'observed-local-build-receipt'`, `'operator-asserted-local-receipt'`, `'local-unsigned-build-receipt'` (legacy, rejected with migration guidance), and `'protocol-fixture-not-lakeport'`.

### B. Observed Build Capture & Provenance Module (`tools/benchmarks/lib/provenance.mjs`)
- **`captureCliBuild` (`run-benchmark.mjs capture-build`):**
  - Executes structured `argv` directly with `spawn(..., { shell: false })` — shell string commands (`--build-cmd`) are rejected to eliminate shell interpolation.
  - Inspects actual git `HEAD`, top-level path, and dirty files via `inspectGitState` (stripping ambient `GIT_DIR`/`GIT_WORK_TREE`/`GIT_INDEX_FILE`/`GIT_COMMON_DIR` and using `git status --porcelain=v1 -z -uall`).
  - Hashes the declared CLI input closure (`hashInputClosure`, symlink-escape safe) **before and after** build execution (`sourceInputs.before`, `sourceInputs.after`, `changedDuringBuild`).
  - Records start/end ISO timestamps, monotonic duration, exact exit code, signal, timeout, spawn error, byte counts, and SHA-256 digests of `stdout.log`, `stderr.log`, and `combined.log` stored in a disk-backed `--task-dir` (rejecting `/dev/shm`).
  - Captures `outputBefore` and `outputAfter` binary snapshots plus `--version` probe.
  - Requires `--toolchain-manifest` (valid JSON object, hashed) and at least one probed compiler executable identity (`probeToolchainCompilers` hashing real executable bytes, size, realpath, and `--version` output).
  - Fails closed before writing `--out` on non-zero exit, signal/timeout/spawn error, missing declared output binary, `--version` failure, mismatched `--source-sha`, or `changedDuringBuild === true` (optionally writing `<out>.failed.json` when `--write-failed-receipt` is set).
  - Explicitly permits incremental exit-0 builds whose output digest is unchanged (`outputDigestChanged: false`) when declared inputs and toolchain are unchanged — timestamp freshness or a changed binary digest is **not** treated as universal build-correctness proof.
- **Hardened Manual Receipts (`createCliBuildReceipt` / `run-benchmark.mjs record-receipt`):**
  - Requires explicit integer `--exit-code` (no implicit `0`), explicit boolean `sourceTreeDirty`, structured `argv` (no `--build-cmd` shell string), real git `HEAD` verified against `--source-sha` at `--repo-dir`, explicit `--input-path` or `--recipe`, and verified existing `--build-log` via `importBuildLog` (fails closed on missing file or corrupt `.json` log) or explicit `--build-output` (no fabricated default).
  - Always stamped `captureMode: 'operator-asserted-manual'`, `trustBoundary.kind: 'operator-asserted-local-receipt'`, `trustBoundary.eligibleForFinal: false`. Rejected by `--require-final` and `--require-observed-receipt`.
- **Strict v2 Validator (`validateCliBuildReceipt`):**
  - Emits actionable migration diagnostics for legacy `lakeport-cli-build-receipt/1` receipts pointing operators to `capture-build`.
  - Fails closed whenever `expectedToolchainManifestSha256` is supplied and `receipt.toolchain.manifestSha256` is missing, malformed, or mismatched.
  - Under `requireFinal` / `requireObservedCapture`, requires `captureMode === 'observed-build-capture'`, clean source tree & closure, valid 64-hex `manifestSha256`, non-empty `compilerExecutables` with valid digests/sizes/versions, `changedDuringBuild === false`, `buildObservation.observedByHarness === true`, `shellInterpolationUsed === false`, exit code `0`, and valid log digests (and verifies live log files on disk when `verifyLogFiles: true`).
- **Exact CLI Input-Closure Reuse (`verifyCliBinding` in `workspace.mjs` + `validator.mjs`):**
  - When `--repo-dir` and `--allow-input-closure-reuse` are supplied, verifies live `HEAD === --source-sha`, verifies the live CLI input closure is clean (`closureDirty === false`), and verifies its SHA-256 matches the clean receipt closure identically.
  - Records `sourceBindingMode: 'exact-input-closure-reuse'` and preserves `cliSourceSha === receipt.sourceSha` (never silently relabeling the receipt's commit SHA). Any uncommitted or committed change inside the CLI input closure fails closed.
  - Also fixed the `verifyCliBinding` parameter bug so both `toolchainManifest` and `toolchainManifestSha256` enforce `expectedToolchainManifestSha256`.
- **Immutable Bound CLI Snapshot & Mid-Run Revalidation (`provenance.mjs`, `runner.mjs`, `validator.mjs`):**
  - Real Lakeport runs snapshot `--cli` into a read-only (`0o555`) executable copy under `--task-dir/bound-cli/...`, preserving sibling `web-runtime/boot.mjs` discovery via `LAKEPORT_CLI_DIR`, and clean it up via `cleanupRegistry`.
  - Revalidates both the snapshot and original `--cli` path pre-run, before each warmup/build repeat, before `dev` launch, and post-run (before snapshot cleanup), recording `manifest.cliIntegrity` and failing closed with `mid_run_cli_replacement` if the binary changes mid-run.

---

## 3. Explicit Trust Boundary (What Is Checked vs Not Proven)

Every v2 receipt and bound run manifest carries an explicit `trustBoundary` object (`cryptographicallySigned: false`):

- **Verified (accidental-drift & admission guards):**
  - Live `--cli` SHA-256 & byte size match receipt, and binary remained unmodified across the benchmark run.
  - Observed build command (`shell: false`) exited `0` without signal/timeout/spawn error and produced the declared output binary.
  - Captured stdout/stderr/combined log digests match live files on disk.
  - Actual git `HEAD` and declared CLI input closure SHA-256 matched before and after the build (and live at run time when `--repo-dir` is supplied).
  - Toolchain manifest JSON digest and compiler executable binaries were hashed and recorded.
- **Trusted assumptions:**
  - Trusted local OS, kernel, filesystem, process table, and SHA-256 implementation.
  - Trusted build recipe and completeness of the declared CLI input closure.
  - Trusted Lean/C/Emscripten compiler executables, linker, and host runtime libraries.
  - Honest local host operator (unsigned local JSON guards against stale binaries, failed builds, missing outputs, and accidental drift — not adversarial forgery by a host operator with local write access).
- **Explicitly NOT proven:**
  - Cryptographic authenticity or tamper resistance (no SLSA/Sigstore signature).
  - Compiler, linker, OS, or build-recipe semantic correctness.
  - Independent Lean kernel proof replay or formal verification of the compiled CLI binary.
  - Bit-for-bit reproducible builds across hosts or toolchains.

---

## 4. Verification Evidence (Lightweight Pure-Node Suite Only)

Executed in `/home/ubuntu/.t3/worktrees/lakeport/t3-7ca89d5a`:

1. `node --test --test-concurrency=1 tools/benchmarks/tests/validator_negative.test.mjs tools/benchmarks/tests/provenance_capture.test.mjs`
   - **Result:** `20/20` tests passed (`0` failed), covering:
     - Exact `109b9c1b` negative fixture (`createCliBuildReceipt` refusing implicit `exitCode`/`sourceTreeDirty`; `validateCliBuildReceipt` rejecting `manifestSha256: null` when expected manifest supplied and rejecting manual/placeholder compiler in final mode).
     - Observed `captureCliBuild` happy path with literal shell metacharacters in `argv` (zero shell execution).
     - Incremental exit-0 build with identical binary digest (`outputDigestChanged: false`) accepted.
     - Input-closure reuse across unrelated doc commit (`commitB` reusing clean `commitA` receipt while preserving `cliSourceSha === commitA`) and fail-closed rejection on uncommitted or committed CLI closure edits (`commitC`).
     - Failing build (`exit 7`), missing declared output binary, mismatched `--source-sha`, mid-build source mutation (`changedDuringBuild: true`), missing/corrupt `.json` build logs, and post-capture log tampering.
     - Read-only (`0o555`) immutable bound CLI snapshot, clean `cold_build` passing `validateRunDir(..., { requireFinal: true })`, manual receipt failing `--require-final`, and mid-run binary replacement failing closed with `mid_run_cli_replacement`.
     - End-to-end CLI entrypoint tests (`run-benchmark.mjs capture-build` and hardened `record-receipt`) and legacy `lakeport-cli-build-receipt/1` migration diagnostics.
2. `node tools/benchmarks/run-benchmark.mjs validate tools/benchmarks/fixtures/protocol-smoke-output --min-samples 3 --min-build-repeats 2`
   - **Result:** `ok: true` with `EVIDENCE_WARNING` (protocol fixture, NOT Lakeport timings).
3. `node tools/benchmarks/run-benchmark.mjs validate tools/benchmarks/fixtures/protocol-smoke-output --require-final --min-samples 3 --min-build-repeats 2`
   - **Result:** exits `1` (`ok: false`), failing closed on both `isLakeportTiming=false` and `n=3 < 100`.
4. Cleanup verification: zero leftover `bench-*` scratch directories in `/home/ubuntu/.cache/lakeport/tasks`.

---

## 5. Preserved Unknowns & Unrun Gates

- **Pinned toolchain preserved:** Lean `4.35.0` + `emcc 3.1.44` (no automatic toolchain upgrade).
- **`examples/benchmark-conformance` remains UNCOMPILED:** Its Lean proofs have **not** yet been compiled or kernel-replayed in this tranche; do not label kernel replay complete until the real CLI acceptance build executes `lakeport check examples/benchmark-conformance` and `lakeport build web examples/benchmark-conformance`.
- **Real Lakeport CLI build & receipt:** Owned by the active CLI acceptance lane (`fbc15fdd`). Ready-to-run `capture-build` and measurement invocations are documented in `tools/benchmarks/README.md`.
- **Real Lakeport timings:** Still unmeasured until the acceptance-built CLI and its observed v2 receipt run the conformance matrix and pass `validate --require-final`.
