# Compile-lock fairness: proposal (DRAFT, needs every lock owner's agreement)

Status: draft, 2026-11-30. **WS1 agreed** (with additions 5–8 folded in); edit-loop thread and Russell pending. Authors: the agent-DX thread (WS2–WS4) and the release thread (WS1). Per AGENTS.md, the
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

5. **Non-flock hosts (macOS, Windows/Git Bash).** These hosts use mkdir lockdirs with the same identity and order:
   `pure-compile.lockdir`, then `lean-build.lockdir`, in the same locks dir. They are already in WS1's `lib.sh`/`build.sh`,
   and coming to `Toolchain.lean`.
   - The bounded wait is a poll loop (0.2–1 s sleeps) capped at the same timeout as `flock -w`.
   - Each lockdir holds an `owner` file with the PID and the process start time.
   - A waiter may remove a lockdir **only** when the recorded PID is dead, or its start time no longer matches. It never
     removes one held by a live process. That handles stale locks without breaking a live holder.
6. **Timeout per caller class.**
   - Interactive callers (build.sh, CLI `build`/`check`, test suites): `-w 900`.
   - Release pipeline drivers may use a longer bound, e.g. `-w 3600`, so a late timeout does not waste hours of earlier
     stages.
   - Either way, a timeout must surface as an explicit failure: exit 75 with `blocked: compile lock timeout`, and a stage
     receipt `blocked` for pipelines. It must never be a silent skip. The yield rule (2) applies to every class.
7. **flock is not FIFO.** A holder that re-acquires right after releasing can win the race against a waiter
   indefinitely. The ≥ 1 s unlocked yield every N commands is what guarantees progress; `-w` alone does not. The
   starvation test asserts this: while a holder re-acquires per command continuously, a `flock -w` (or lockdir) waiter
   must acquire within one yield interval plus ε.
8. **Call sites the rollout PR changes:**
   - `packages/lakeport-cli/build.sh` and `build.ps1`;
   - `Toolchain.lockedArgv` and `withCompileLocksUsing` (flock and lockdir paths);
   - `tools/build-runtime-closure.py` (used by hermetic stage 50 and the stage-80 strace replay);
   - test scripts that take the locks;
   - WS1's `scripts/release/hermetic/lib.sh` `with_compile_locks` and stage 40's build.sh invocation. WS1 is fine with the
     PR touching these, or with making the `lib.sh` change on its own branch once the policy is agreed.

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
  - the two-process starvation test from (7), for flock and lockdir;
  - a stale-lockdir test: a dead-PID owner is reclaimed and a live-PID owner never is;
  - a timeout test: exit 75 with the `blocked:` message.
