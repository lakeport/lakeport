# Apple Current-221 Artifact Retention & Live iOS Closeout Checkpoint

**Date:** 2026-11-23  
**Worktree / Branch / Base Commit:** `/home/ubuntu/.t3/worktrees/lakeport/t3-11c4e036` (`t3/apple-ios-artifact-retention`, base `483a9b8e`)  
**Remote Build & Device Host:** `macos-vm` (`x86_64`, Xcode 26.6 / `17F113`, Apple Swift `6.3.3`, 24.0 GiB RAM, 62 GiB free disk)  
**Owned Simulator Target:** `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`, iOS 26.5, `macos-vm`)  
**Checkpoint Status:** **PARTIAL / FAIL-CLOSED RESOURCE GUARD HALT** (`macos-vm` conservative free RAM `15.84 GiB` / `66% of 24.0 GiB < 16.00 GiB` floor)

> **Honest Scope & Gate Boundary:** This pass hardened the Apple standalone verifier/builder/conformance harness (fixing an undrained-`PIPE` watchdog deadlock, a Darwin `ps -e` RSS-monitor timeout under load, streaming `otool -tV` disassembly verification, strict new-`--out` enforcement, and per-step disk-spooled resource/RSS watchdogs), verified **20/20** pure-Python unit tests on both Linux and `macos-vm`, verified all 221 closure/archive/runtime/header/fixture hashes, and cleanly shut down the leftover owned `iPhone 17` simulator (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) via T3 `device_open` + `device_close(shutdown=true)` without touching the three unrelated booted simulators (`HA-Portfolio-20261119`, `iPhone 17 Pro`, `iPhone 17e`).
>
> Remote compilation, fresh post-link artifact retention (`executables`, `ld64` `.map`, `nm -gU`, raw `otool -tV` disassembly), local offline `verify-linked-binary` replay, and live iOS Simulator UI Steps 1–6 **did not run** because `macos-vm` remained at `66%` (`15.84 GiB < 16.00 GiB`) conservative available RAM after shutting down our own simulator, due to unowned host occupancy (three unrelated booted iOS 26.5 simulators plus active unowned Xcode `swift-frontend` jobs). Per policy, this pass did **not** poll/wait in a loop, lower/bypass the `16.00 GiB` floor, kill unrelated processes, or touch unrelated simulators; it halted fail-closed before creating any remote output directory and recorded this checkpoint.

---

## 1. Harness Hardening Completed (Owned Scope Only)

All code edits are restricted to `packages/lakeport-ios/Tests/Standalone/**` (zero edits to Swift/C host APIs, canonical shared C, Lean renderer, CLI, other hosts, or workflows):

1. **[`packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/apple_archive_verifier.py):**
   - Added disk-spooled, bounded owned-process-group runner `run_bounded_child` and `run-bounded` CLI subcommand (eliminates undrained `subprocess.PIPE` deadlock on large compiler/disassembly output, enforces canonical disk-backed spool/output paths refusing `/dev/shm` and symlinks, rejects non-finite/out-of-range RSS/walltime bounds before spawn, runs `start_new_session=True`, and `SIGKILL`s only the un-reaped owned process group).
   - Fixed a real Darwin watchdog defect in `read_pgid_rss_mib`: replaced `ps -e -o pgid=,rss=` (which scanned 1,319 macOS processes and timed out under CPU load, causing RSS enforcement to return `0.0`) with targeted `ps -g <pgid> -o pgid=,rss=` (~0.016s on both Linux and `macos-vm`, accurately summing leader + children in the owned process group).
   - Added constant-memory streaming `verify_disasm_callchain_lines` and `--disasm-file` / `disasm_path` support in `verify_linked_binary` so multi-hundred-MiB raw `otool -tV` disassembly files verify offline on local Linux without high memory overhead.
2. **[`packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py`](../../packages/lakeport-ios/Tests/Standalone/build_apple_framework_archive.py):**
   - Replaced the undrained-`PIPE` `run_bounded_child` implementation with delegation to disk-spooled `apple_archive_verifier.run_bounded_child(..., spool_dir=out_dir / "logs")`.
3. **[`packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh`](../../packages/lakeport-ios/Tests/Standalone/run_apple_hybrid_conformance.sh):**
   - Requires `--out` to be a **new** directory (`[[ ! -e "$OUT_DIR" ]]`) after canonical disk-backed path validation.
   - Added `--rss-limit-mib`, `--expect-fw-macos-sha256`, `--expect-fw-ios-sha256`, and repeatable `--pin-runtime-sha256 <platform>/<file>=<hex>` (macOS bash 3.2 compatible).
   - Wrapped every heavy launch (`swift build`, `clang`, `swiftc`, unit/AppKit runs, `nm`, `otool`) in `run_bounded_step` (disk-spooled stdout/stderr + per-step pre-launch RAM/disk guard + owned-pgid RSS `<= 3072 MiB` watchdog + JSON step telemetry).
   - Retains raw `otool -tV` disassembly (`logs/{appkit,ios}-disasm.txt`) and passes `--disasm-file` to `verify-linked-binary`.
   - Enforces actual `^PASS:` counting + explicit completion markers (`ALL_UNIT_REGRESSION_CHECKS_PASSED`, `ALL_APPKIT_CONFORMANCE_CHECKS_PASSED`) and records full tool/flag/object/post-link artifact/step-watchdog telemetry in `receipt.json` (`lakeport.apple-conformance-receipt/3`).
4. **[`packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py`](../../packages/lakeport-ios/Tests/Standalone/test_apple_archive_verifier.py):**
   - Expanded from 14 to **20** pure-Python unit tests covering 512 KiB stdout+stderr spooling without pipe deadlock, owned-pgid walltime kill (verifying grandchild termination), owned-pgid RSS cap enforcement, `/dev/shm` and invalid-bound refusal, streaming `disasm_path` + offline remote canonical-path coherence, and runner refusal of existing `--out` and `/dev/shm`.

---

## 2. Gate Verification Matrix (PASS vs. HALTED / UNRUN)

| Gate | Status | Evidence / Exact Measurement |
| --- | --- | --- |
| Pure-Python verifier/runner unit suite on local Linux | **PASS (20/20)** | `Ran 20 tests in 1.127s — OK` (`test_apple_archive_verifier.py`) |
| Pure-Python verifier/runner unit suite on remote `macos-vm` (Darwin) | **PASS (20/20)** | `Ran 20 tests in 2.476s — OK` after targeted `ps -g <pgid>` fix |
| `run_apple_hybrid_conformance.sh` syntax (`bash -n`) | **PASS** | Zero syntax errors; bash 3.2 compatible |
| Current 221-module closure coherence vs. worktree `t3-11c4e036` | **PASS (221/221)** | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` (`7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd`), 0 source mismatches |
| Local & remote `fw-macos-221.a` & `fw-ios-221.a` Mach-O + 221 bijection | **PASS** | `fw-macos-221.a` `d61d1fea3129c9649570b8e3d91c193ec88dcf83d15a360d9005a6e05515ae8b` (32,647,808 B, 221/221 `x86_64 MACOS`); `fw-ios-221.a` `3cad62bf0529343c1d6e2dd86a7618465bf66ce22114a8581f78c3e3382ba2e7` (28,658,712 B, 221/221 `x86_64 IOSSIMULATOR`); exact parity between local cache and `macos-vm` |
| Pinned Lean 4.35.0 runtime archives (8) + headers + reused fixtures | **PASS** | All 4 macOS + 4 iOS Simulator runtime archives verified Mach-O `x86_64` (`libStd`/`libInit`/`libleanrt`/`libuv`), headers hashed, reused 219-era fixture `App.c` (`1247bc3d...`), `LakeportAppRoot.c` (`6603f074...`), `bundle.lpcss` (`b3330387...`), `Info.plist` (`83e1f108...`), `lakeport-app.json` (`479c5ad0...`) pinned in `checkpoint.json` |
| Owned leftover `iPhone 17` simulator cleanup (`B4DA3B89...`) | **PASS** | T3 `device_open` -> `device_close(shutdown=true)`; `macos-vm` free RAM rose `61%` (`14.64 GiB`) -> `66%` (`15.84 GiB`); `device_list` confirms `B4DA3B89...` `booted: false`, `open: []`, and 3 unrelated booted simulators untouched |
| Remote hardened conformance run (`--jobs 1 --ios-app`: 74 unit, 57 AppKit, iOS `.app`) | **HALTED (Fail-Closed)** | Halted before creating `conformance-out` or spawning any compiler: `Resource guard halt: macOS conservative available RAM 15.84 GiB (66% of 24.0 GiB) < 16.00 GiB` |
| Local post-link artifact retention (`executables`, `.map`, `nm -gU`, raw `otool -tV`) | **UNRUN** | Blocked by remote RAM guard halt (no fresh executables/maps/nm/disasm produced) |
| Local offline `verify-linked-binary` replay on retained post-link bytes | **UNRUN** | Blocked on retained fresh post-link artifacts |
| Fresh iOS `.app` install + live iOS Simulator UI Steps 1–6 on `iPhone 17` | **UNRUN** | Blocked on fresh ad-hoc signed `.app` build and `macos-vm >= 16.00 GiB` RAM headroom |

Structured local checkpoint record (disk-backed, zero `/dev/shm` usage):
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-retention-20261123/checkpoint.json` (`127,525` B, SHA-256 `a3776f5b962a337572c65dac32703fa618c49fd918dea306d5661f2859d84992`)
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-retention-20261123/remote-precheck.log`
- `/home/ubuntu/.cache/lakeport/tasks/apple-current221-retention-20261123/runner.log` & `runner-v2.log`

---

## 3. Resource Telemetry, Cleanup & Resume Preconditions

- **Remote `macos-vm` cleanup:** Removed only owned `~/lakeport-tasks/apple-current221-retention-20261123` (`conformance-out` was never created). Verified all protected directories remain intact: `~/lakeport-tasks/apple-current221-acceptance-20261123/{fw-macos-221,fw-ios-221}`, `~/lakeport-tasks/apple-conformance-20261122/build-ios/app/AppleHybridConformance.app/Info.plist`, `~/lakeport-macos-runtime/x86_64`, and `~/lakeport-ios-runtime/x86_64`.
- **Final remote state:** `memory_pressure -Q`: `66%` free (`15.84 GiB` of `24.0 GiB`), disk `62 GiB` free (`>= 10 GiB`), `device_list` `open: []`, owned `iPhone 17` (`B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351`) `booted: false`, unowned booted simulators (`HA-Portfolio-20261119`, `iPhone 17 Pro`, `iPhone 17e`) preserved untouched.
- **Final local state:** `/` and `/home/ubuntu/.cache/lakeport/tasks`: `17 GiB` free (`>= 10 GiB`), `42 GiB` MemAvailable, zero local Lean/C/emcc/CLI/browser builds executed, zero local compile locks touched, zero `/dev/shm` usage.
- **Resume precondition:** Once unowned `macos-vm` occupancy drops so `memory_pressure -Q` reports `>= 67%` (`>= 16.08 GiB` of `24.0 GiB`, clearing the `16.00 GiB` floor), re-run `run_apple_hybrid_conformance.sh --jobs 1 --ios-app` into a fresh remote output directory using the exact pinned archive/runtime/fixture digests in `checkpoint.json`, copy all post-link artifacts locally before remote cleanup, replay `apple_archive_verifier.py verify-linked-binary` offline on Linux, and execute live iOS Simulator Steps 1–6 on `B4DA3B89-AB5F-4DA0-9DC5-9F2977E1E351` via T3 `device_open` -> bound `agent-device` + `device_screenshot`.

---

## 4. Explicit Non-Claims

This checkpoint does **not** claim:
- completed post-link artifact retention or offline verifier replay on fresh current-221 executables/maps/nm/raw disassembly;
- completed live iOS Simulator Steps 1–6 against a fresh ad-hoc signed current-221 `.app`;
- physical ARM64 iOS hardware execution, production Apple code signing, spoken VoiceOver verification, or hardware/CJK IME;
- any fix to the separate open Wasm 1 MiB stack overflow on flat 10,000 `>4` `setProps`, or combined current-HEAD CLI acceptance;
- any modification to historical 219 or prior 221 receipts/archives.

## Parent integration review

The parent integrated the harness checkpoint as `cb60ef38` and reran all twenty
Python groups successfully on Linux. Source review then found invalid Python
quoting in the shell runner's bounded-step status message; `bash -n` alone had
not checked that embedded program. The parent replaced it with `str.format`
and added a regression check that parses every single-quoted inline Python
snippet. All twenty-one groups and shell syntax now pass locally. These are
harness checks, not a new macOS build or live iOS result. The original checkpoint
and its historical source digests remain unchanged.

### Parent watchdog failure-path repair

Review of `64fc3a16` reproduced five measurement failures that were silently
reported as zero RSS (failed `ps`, malformed rows, wrong-group rows and timeout).
A real short Python command that spawned a sleeping child and exited also
returned success, leaving that child outside supervision. Both counterexamples
were exercised locally; the controlled pre-fix child was explicitly cleaned up.

RSS observation now rejects errors and malformed data. A missing group is
accepted only when the command has also exited. A completed command with live
members in its owned process group is refused and those members are killed;
measurement exceptions also clean up the owned group. The two duplicated
supervision loops were consolidated without introducing stdout/stderr pipes.
Twenty-four local groups pass, including observation failure cleanup and the
real early-exit/descendant case. This count supersedes twenty-one for the current
Linux harness source, while the prior twenty-group Darwin result remains bound
to its original revision. These changes require a fresh Darwin check before
using the runner for a new Apple acceptance receipt. The watchdog covers the
created process group; it is not a sandbox for programs that deliberately escape
that group.

### Darwin watchdog follow-up

The parent ran the same twenty-four lightweight groups on linked `macos-vm`
without invoking Xcode builds, a simulator, or any GUI. The first run caught a
second cleanup attempt after an orphaned group had already been killed: Darwin
returned `PermissionError: [Errno 1] Operation not permitted`. Cleanup is now
attempted once, and an observed empty completed group is marked finished so
later error handling cannot signal it again. The orphan regression also asserts
exactly one group-cleanup call.

The final source passes all 24 groups on Linux (1.295 s) and Darwin (2.708 s).
Raw local/remote logs and remote source hashes are retained under the parent
orchestration task directory; only this new remote fixture directory was removed.
The original failed Darwin log is preserved. This closes the lightweight Darwin
watchdog rerun, not the outstanding actual post-link retention or live iOS gates;
no new compiled component or visual PASS is claimed.
