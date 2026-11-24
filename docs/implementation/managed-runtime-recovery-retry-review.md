# Managed-runtime recovery retry review

Status: source correction prepared; compiled CLI acceptance remains **UNRUN**. This supplements the [independent bootstrap review](managed-runtime-bootstrap-independent-review.md). It does not approve the managed-runtime installer for promotion.

The previously proposed repair restores `toolchain.json`, deletes its saved backup, then removes the uncommitted generation. If that removal fails, it preserves a `repo_swapped` journal whose config backup is now absent. The next recovery refuses that missing backup. Merely preserving a journal does not establish that recovery can resume.

There is also a confinement gap: validating a generation's basename and rejecting a symlink at that final child does not prevent deletion through a symlinked `runtime-generations` parent. These are source findings in the unapplied repair, not observations from a compiled candidate.

The additional unapplied correction is preserved at:

- `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/setup-recovery-retry-review/setup-recovery-retry-correction.patch`
- SHA-256: `e3be2d7e566f2c9036ab236bbfcf672f0ca5d5680a7d87c5436a68787852326c`
- Apply **after** the original repair patch (`b3536cee6627a4460c93c0cadef5b2b22942cde8a32d50c197a99f7d2191e0b4`). Original patch and receipts remain unchanged.

The correction retains the config backup throughout restoration and generation cleanup. After both succeed, it atomically writes a `rolled_back` journal before deleting the backup and journal. Repeated recovery of that phase performs cleanup only. This covers a crash after backup deletion but before journal removal without re-entering restoration with a missing backup. It also rejects a symlinked generation parent before any rollback mutation. These new Lean definitions still require compilation, kernel checks, operational fault execution and review; no IO atomicity or native filesystem behavior is proved by the source preparation.

The committed [fault harness](../../packages/lakeport-cli/tests/setup_recovery_faults.py) prepares 14 cases:

- Twelve combinations of prior runtime (`symlink`, legacy directory, absent), repo (symlink, absent) and config (present, absent). A narrowly scoped `rm` shim fails only removal of the exact owned uncommitted generation. The first invocation must refuse normally, preserve the original journal and config backup, and restore exact prior active state. A second invocation removes the fault and must finish recovery.
- A crash fixture with a `rolled_back` journal and already-deleted backup must clean up without restoring again.
- A symlinked generation parent must be rejected before changing the active prefix or the outside target.

Every invocation uses a deliberately missing local tarball so recovery is observed separately from a successful new install. Normal refusal must have exit code 1; crashes, timeouts and watchdog kills cannot count as expected rejection. The runner requires a current-source observed CLI build receipt, checks resources before each process, bounds child process groups to 120 seconds and 2048 MiB, uses disk-backed scratch and the canonical cache identity, and leaves compile-lock acquisition to the CLI recovery being tested. Do not wrap this suite in an outer compile lock.

Executed checks:

- `test_setup_recovery_faults.py`: **5/5 lightweight groups PASS**, including all twelve fixture-state oracles, rejection of a deleted backup, exact-command fault injection, retry execution of `/usr/bin/rm` on owned scratch, dangling-link snapshots, pre-output input refusal, and timeout/crash refusal.
- `--prepare-only`: fourteen fixtures materialized; receipt explicitly records `ok: false`, `cli_executed: false`, and all cases `UNRUN`.
- Additional patch `git apply --check`: PASS against the original patched source in an owned review directory. No uncompiled Lean edits were committed or applied to the active checkout.

Next compiler wave: apply both source corrections and the existing setup test patch, compile with pinned Lean 4.35.0, kernel-check `setup_admission_proofs.lean` (including the new phase's parse/serialization behavior), capture a clean observed CLI build receipt, and execute this fault harness alongside the full managed-runtime Tests 1–6 against the coherent 221-module SDK. Real installation, operational faults, kernel proofs and full acceptance remain unrun in this review.
