# Compile-lock fairness: proposal (DRAFT, needs every lock owner's agreement)

Status: draft, 2026-11-30. Authors: the agent-DX thread (WS2–WS4) and the release thread (WS1). Per AGENTS.md, the
zero-byte compile locks stay coordination-only until all owners agree on a replacement. This draft changes **wait
policy only**. It keeps lock identity: the same two files, `~/.cache/lakeport/locks/{pure-compile,lean-build}.lock`, in
the same order.

## Problem (observed on t3-dev, 2026-11-29/30)

Callers use two incompatible styles:

| caller | style |
|---|---|
| `packages/lakeport-cli/build.sh` | `flock -n -E 75` on both locks; exits 75 if busy |
| CLI `Toolchain.lockedArgv` / `withCompileLocks` (emcc, em++, lean in `lakeport build/check`) | `flock -n` holder |
| `tools/build-runtime-closure.py`, WS1 hermetic stage driver | blocking `flock`, re-acquired around **every** compile command |
| test suites (`run_password_accessibility_tests.sh`, …) | `flock -n`; print `LOCK_BUSY_REFUSAL` |

A blocking holder that re-acquires per command wins every gap, so `-n` callers starve. Measured cases:
- a CLI rebuild waited **40 min** (246 retries) behind WS1 stages 20–60;
- `run_password_accessibility_tests.sh` failed to compile across 15 tries spanning 8 min during a stage-80 strace replay
  of `build-runtime-closure.py`.

## Proposal

1. **Bounded blocking waits everywhere.** Replace `flock -n` with `flock -w <timeout>`, keeping the same files and
   order:
   - build.sh: `-w 900`, still exiting 75 on timeout;
   - CLI holders: `-w 900`;
   - test suites: `-w 900`.
   
   The wait-then-fail contract stays explicit, and callers queue instead of polling.
2. **Yield in long loops.** A holder running many commands either:
   - acquires once per stage and sleeps ≥ 30 s unlocked between stages (WS1's driver already does this); or
   - for per-command acquisition (`build-runtime-closure.py`), sleeps ≥ 1 s unlocked after every N = 10 commands, so
     queued `flock -w` waiters get the lock (flock wakes waiters on release).
3. **Report waits.** A caller that waited more than 10 s prints `waited Ns for compile locks (holder: <pid cmdline>
   if readable)`. With `--progress=json` this is a `heartbeat` with `subprocess: "flock"`. Agents then see contention
   instead of silence.
4. **No identity change.** No new lock files, no per-user or per-XDG lock directories, and no change to the order
   (pure-compile, then lean-build). `XDG_CACHE_HOME`-relative lock dirs stay as they are. Consumer installs with their
   own cache home already have separate locks, so builds of the same toolchain can run in parallel there by design.

## Rollout

- Agreement first: WS1 (release), agent-DX (this thread), the edit-loop thread (`t3/optimize-edit-visible-loop`), and
  Russell.
- Then a single PR changes:
  - build.sh / build.ps1;
  - `Toolchain.lockedArgv` and `withCompileLocksUsing`;
  - `tools/build-runtime-closure.py`;
  - the lock-using test scripts.
- Tests:
  - an existing `build.scheduler_budget_settling_and_locks`-style test;
  - a two-process starvation test: a blocking per-command holder plus a `flock -w` waiter must acquire within one yield
    interval.
