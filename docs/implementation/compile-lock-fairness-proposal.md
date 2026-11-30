# Compile-lock fairness: agreed wait policy

Status: agreed, 2026-11-30. **WS1 agreed** (additions 5–8). **Edit-loop thread (dev serve/HMR owner) agrees without qualification** (changes 9–12 folded in; dev serve/HMR does not rely on `flock -n` failing fast). These are policy agreements; none of the rollout tests exist yet. **Russell signed off on 2026-11-30**, so every owner has now agreed. The rollout PR below comes next. Authors: the agent-DX thread (WS2–WS4) and the release thread (WS1). Per AGENTS.md, the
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
   - for per-command acquisition (`build-runtime-closure.py`), sleeps ≥ 1 s unlocked after every N = 10 commands at a
     safe outer boundary, giving queued `flock -w` waiters an opportunity (see 10 and 11).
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
7. **flock is not FIFO and gives no fairness guarantee.** A holder that re-acquires right after releasing can win the
   race against a waiter. Timed unlocked gaps improve the observed opportunity to acquire. They do **not** prove bounded
   acquisition with several contenders or under OS scheduling. The starvation test is therefore a bounded *empirical*
   regression: with one per-command holder and one waiter, the waiter acquires within a generous bound. It is not a
   formal guarantee. Strict bounded fairness would need an explicit admission/queue design, agreed separately.
8. **Call sites the rollout PR changes:**
   - `packages/lakeport-cli/build.sh` and `build.ps1`;
   - `Toolchain.lockedArgv` and `withCompileLocksUsing` (flock and lockdir paths);
   - `tools/build-runtime-closure.py` (used by hermetic stage 50 and the stage-80 strace replay);
   - test scripts that take the locks;
   - WS1's `scripts/release/hermetic/lib.sh` `with_compile_locks` and stage 40's build.sh invocation. WS1 is fine with the
     PR touching these, or with making the `lib.sh` change on its own branch once the policy is agreed.

9. **One acquisition deadline for both locks.** The timeout bounds acquiring *both* locks together; it is not
   `-w 900` applied twice.
   - Waiting must stay observable: heartbeats are emitted **during** the wait. Today `withCompileLocksUsing` blocks on
     the holder's `stdout.getLine`, so the wait has to become pollable.
   - Cancellation and shutdown cleanup keep working: no orphan holder child, and no retained first lock.
   - A lock-wait timeout (exit 75, `blocked: compile lock timeout`) is distinct from a compiler failure and from a
     critical-section runtime timeout. The existing execution deadlines inside the critical section stay as they are,
     separately.
10. **Yield only at safe outer boundaries.** Yield at stage or batch boundaries, *after* releasing both locks.
    `withCompileLocks` holds the locks across atomic regions: Lean staging, check, audit and cache publication. No
    holder may release inside such a region, and "every 10 commands" applies only to loops whose iterations are
    independent, e.g. `build-runtime-closure.py`'s per-module compiles.
11. **Race-safe lockdir ownership** (refines 5).
    - The owner file is published atomically after `mkdir` succeeds.
    - A missing or unreadable owner file means *unknown*, not dead.
    - Reclaim requires a verified PID **and** start-time mismatch or death. It never happens on a permission error or a
      failed probe.
    - Reclaim and release use an ownership token, checked and removed atomically (e.g. rename-to-tombstone, then
      verify). A stale-reclaim or late release can therefore never remove a lockdir that a newer owner has just
      acquired. A race test covers this.
12. **HMR under contention** (test). While another process holds the locks during an edit:
    - the old app generation stays interactive, and no unproved generation is activated;
    - on a wait timeout, the current generation is retained and an explicit diagnostic is shown;
    - after the holder releases, the next edit recovers normally;
    - cancelling the dev server mid-wait leaves no holder child and no retained first lock.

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
  - a timeout test: exit 75 with the `blocked:` message, distinct from compiler failure;
  - lockdir race tests (11);
  - the HMR-under-contention test (12);
  - a cancellation test: no orphan holder and no retained first lock.

## Platform notes & Windows limitation

- **Linux (hard-kill scope):** `Toolchain.withCompileLocksUsing` acquires `flock(2)` directly in-process via C FFI (single deadline, pollable for heartbeats and cancellation) and clears `FD_CLOEXEC` on the locked fds in the spawned compiler group leader (`lp_run_cancellable_pgroup`, without `PR_SET_PDEATHSIG`).
  - **Covered:** `SIGKILL` of the CLI or dev server leaves the surviving synchronous holders (`timeout`, then the toolchain driver such as `emcc`, `lean`, or `cc`) running normally and holding the locked open file descriptions until the driver and its children finish. For Emscripten, Python's `subprocess` defaults to `close_fds=True`, so the lock fd stops at the `emcc` driver; because `timeout` and `emcc` are not prematurely killed on CLI death, both hold the lock fd synchronously until the compiler child exits.
  - **Boundary (same as `main` with `flock(1)`):** `SIGKILL` of the toolchain driver process itself (e.g. killing `emcc` directly) orphans its own children without the lock fd. Stronger containment against direct driver kills would require a cgroup or systemd scope and is out of scope for this rollout.
  - **Fail-closed undrained groups:** if `lp_run_cancellable_pgroup` cannot verify `ESRCH` for the owned process group on exit, it fails closed and deliberately retains the open flock fds for the life of the process rather than unlocking while writers may remain. Recovery: other builds stay blocked until that lakeport process exits (a long-running `lakeport dev` has to be restarted). Before restarting, check for leftover compiler processes and let them finish or stop them. A restart releases the lock but does not prove that every leftover writer has finished; the containment boundary below still applies.
- **macOS (darwin):** stays on `.lockdir` mkdir locks (`pure-compile.lockdir`, `lean-build.lockdir`) so lock identity stays unified with `build.sh` (where `/usr/bin/flock` is absent). Active compiler process-group IDs (`pgids=`) are published durably into both `owner` files before the parent writes an explicit ACK byte allowing compiler `execve()`; publication or registration failures abort before exec, and undrained groups retain both `pgids=` metadata and lockdirs rather than removing them. Contenders may reclaim only when the owner PID is verified dead **and** every recorded process group returns `ESRCH`.
- **Windows (explicit limitation):** Windows uses `.lockdir` locks, and `build.ps1` enforces single-deadline bounded waits. However, without a Windows host to implement and verify Win32 Job Objects (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`), `Toolchain.runCancellableProcess` on Windows falls back to blocking `IO.Process.output`. Active-compile cancellation and hard-kill lock retention while compiler descendants remain alive are therefore **not** supported on Windows in this rollout and are tracked as follow-up work on a Windows host.
