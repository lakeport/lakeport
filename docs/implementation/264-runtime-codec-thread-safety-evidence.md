# 264 — C Runtime & Web Codec Thread-Safety Hardening Evidence

- **Branch / Worktree**: `t3/runtime-codec-thread-safety`
- **Baseline**: docs audit baseline `7ee7fd2d`, source baseline `850eee95`
- **Scope**: Bounded C runtime, web codec shim, header contract, instance concurrency/codec regression tests, and whitebox CLI test harness compatibility (`packages/lakeport-web/host/lakeport_runtime.c`, `packages/lakeport-web/host/web_codec_runtime.inc`, `packages/lakeport-web/host/lakeport.h`, `packages/lakeport-web/tests-instance/thread_and_quarantine.c`, `packages/lakeport-web/tests-instance/codec_thread_safety.c`, `packages/lakeport-web/tests-instance/run.sh`, `packages/lakeport-cli/tests/web_codec_runtime_test.c`, `packages/lakeport-cli/tests/web_projection_runtime_test.c`).
- **Untouched surfaces**: Web boot/hydration JS (`packages/lakeport-cli/web-runtime/*.mjs`), CLI scheduler/budget files, `.github/workflows/*`, Apple source, brand assets, and `docs/implementation/README.md`.

---

## 1. Verified P0 Trust-Boundary Defects Fixed

### P0-1: Non-atomic `volatile int` fallback under `_MSC_VER` / no-C11-atomics
- **Previous defect**: `packages/lakeport-web/host/lakeport_runtime.c` (previously lines 58–67) fell back to `typedef volatile int lp_atomic_int` with plain `*p` / `*p = v` reads/writes whenever `_MSC_VER` or `__STDC_NO_ATOMICS__` was defined. `volatile` is not cross-thread atomic in C11 and emits no memory barrier on ARM64 or cross-thread synchronization guarantees under MSVC.
- **Fix** (`packages/lakeport-web/host/lakeport_runtime.c:62-80`):
  1. C11 `<stdatomic.h>` (`atomic_load_explicit(..., memory_order_acquire)` / `atomic_store_explicit(..., memory_order_release)`) when `!defined(__STDC_NO_ATOMICS__) && !defined(_MSC_VER)`.
  2. `_WIN32` native interlocked primitives (`typedef volatile LONG lp_atomic_int`, `InterlockedCompareExchange(p, 0, 0)` for load, `InterlockedExchange(p, (LONG)v)` for store — full `seq_cst` barriers, strictly satisfying acquire/release on x86, x64, and ARM64) when `_MSC_VER` or non-C11-atomics Windows toolchains are used.
  3. GCC/Clang `__atomic_load_n(..., __ATOMIC_ACQUIRE)` / `__atomic_store_n(..., __ATOMIC_RELEASE)` when `__ATOMIC_ACQUIRE` and `__ATOMIC_RELEASE` are defined without `<stdatomic.h>`.
  4. **Fail closed**: `#error` rejecting compilation if none of the above real atomic primitives exist; non-atomic `volatile` fallback is removed permanently.
- **Disassembly verification (Windows x64 MSVC 19.44.35229)**: `dumpbin /disasm standalone.obj` confirmed hardware-interlocked `lock cmpxchg dword ptr [...]` and `xchg ..., dword ptr [...]` emitted for `s->busy` accesses under `_MSC_VER`.

### P0-2: Unpinned & unlocked `web_codec_runtime.inc` exports
- **Previous defect**: `packages/lakeport-web/host/web_codec_runtime.inc` (previously lines 17–24) looked up `Instance *` via unpinned `lookup(h)` (which dropped `g_registry_lock` without incrementing `s->refs`), never acquired `s->lock`, and mutated shared codec state (`s->codec`) and read `s->input_buf` concurrently with `lp_reserve`, `lp_dispatch`, `lp_dispose`, and `lp_release`.
- **Fix**:
  - Removed unpinned `static Instance *lookup(uint32_t id)` and unlocked `static int32_t lp_reentered(Instance *s)` from `packages/lakeport-web/host/lakeport_runtime.c` (added 1-line local single-threaded whitebox `lookup()` wrappers strictly inside `packages/lakeport-cli/tests/web_codec_runtime_test.c` and `packages/lakeport-cli/tests/web_projection_runtime_test.c`, which directly `#include` `lakeport_runtime.c` to inspect test-only struct fields).
  - Added `if (s->unlinking)` guards under `s->lock` in `lp_init` (`lakeport_runtime.c:371-375`) and `lp_reserve` (`lakeport_runtime.c:906-910`) so `LP_UNINIT` handles being unlinked by `lp_release` cannot race into `LP_READY` or reallocate buffers.
  - Replaced `codec_instance`/`codec_input` in `packages/lakeport-web/host/web_codec_runtime.inc` with `CodecGuard codec_enter(uint32_t h, int create_codec)` / `codec_leave(&g)` / `codec_input_locked(g.s, off, len)`:
    - Pins the `Instance` via `lp_acquire(h)` (drops `g_registry_lock` before locking `s->lock` — preserving the strict `g_registry_lock` ⊥ `s->lock` lock-ordering discipline).
    - Acquires `s->lock` for the entire codec operation.
    - Rejects `s->unlinking`, retires reentrant calls while `lp_atomic_load_int(&s->busy)` via `lp_reentered_locked(s)`, rejects lifecycles other than `LP_UNINIT` / `LP_READY`, and lazily allocates `s->codec` only when `create_codec != 0`.
    - Updated all 15 `lp_codec_*` exports while preserving ABI-5 signatures, wire format, invalid/retired/reentrant semantics, and the `LP_EXPORT <type> lp_codec_<name>(` declaration pattern parsed by `packages/lakeport-cli/tests/run_web_codec_runtime.sh`.
    - Added explicit `size_t` overflow guard in `codec_add` and `lp_buf_free(&out)` cleanup on `lp_data_encode` error path.
  - **Raw-pointer borrowing contract** (`packages/lakeport-web/host/lakeport.h:69-81`, `web_codec_runtime.inc:1-15`): Explicitly documented that `lp_in_buf`, `lp_public_buf`, `lp_held_buf`, `lp_web_json_ptr`, and `lp_codec_ptr` return **unleased borrowed addresses** after releasing `s->lock` and the instance pin. Returned pointers are NOT guaranteed to survive concurrent mutation (`lp_reserve`, `lp_dispatch`, codec reset/publish, web projection/accept), retirement, `lp_dispose`, or `lp_release` on the same handle; callers dereferencing a returned pointer must externally serialize handle access (as single-threaded Wasm does).

### P0-3: Silent no-op locks in threaded / shared-memory Emscripten builds
- **Previous defect**: `packages/lakeport-web/host/lakeport_runtime.c` compiled no-op mutex/cond/init-once stubs whenever `__EMSCRIPTEN__` was defined, even if `-pthread`, `-sWASM_WORKERS=1`, or `-sSHARED_MEMORY=1` enabled concurrent Wasm execution.
- **Fix** (`packages/lakeport-web/host/lakeport_runtime.c:18-22`): Added an explicit compile-time `#error` rejecting `__EMSCRIPTEN_PTHREADS__`, `__EMSCRIPTEN_WASM_WORKERS__`, and `__EMSCRIPTEN_SHARED_MEMORY__`, while preserving the selected threadless compiled Lean Wasm route.

---

## 2. Trust Boundary & Proof Classification

- **What IS and IS NOT formally proved**:
  - **No Lean admission or transition definitions were modified** in this change. No disconnected Lean model was added or claimed as a runtime concurrency proof.
  - C/OS locking (`pthread_mutex_t`, `SRWLOCK`, `InitOnceExecuteOnce`, `lp_acquire`/`lp_unpin`, `CodecGuard`), Win32 `Interlocked*` atomics, C11 `<stdatomic.h>`, and C buffer lifetime guards are **trusted C glue**, validated empirically via adversarial multi-threaded stress tests, sanitizers (ASan/UBSan/LSan, TSan), fail-closed negative compilation checks, and real Windows MSVC disassembly + execution — **not** Lean-proved theorems.
- **Test root classification**:
  - **Synthetic C test roots linked against the real Lean 4.35 runtime library (`libleanshared.so` on Linux; `libInit_shared.dll` + `libleanshared{,_1,_2}.dll` on Windows)**:
    - `packages/lakeport-web/tests-instance/boundary.c`
    - `packages/lakeport-web/tests-instance/thread_and_quarantine.c` (extended with portable Win32/POSIX threads and same-handle `LP_UNINIT` + `LP_READY` adversarial races)
    - `packages/lakeport-web/tests-instance/codec_thread_safety.c` (new portable Win32/POSIX test covering 8-thread multi-instance codec round-trips, stale IDs/nonces/cross-handle/released/retired handles across all 15 exports, busy reentry across sites 2..7, and 4-thread same-handle codec + lifecycle + dispose/release races)
    - `packages/lakeport-cli/tests/web_codec_runtime_test.c` & `web_codec_runtime_wasm_fixture.c` (native, ASan, and threadless Emscripten Wasm + Node)
    - `packages/lakeport-cli/tests/web_projection_runtime_test.c` & `web_projection_wasm_fixture.c` + Node `RuntimeClient` tests
  - **Actual compiled Lean application roots** (`HeapStabilityLean`, full `app_lp2.wasm` CLI/web bundle, `canonical_codec_actual.test.mjs`, `production_codec_actual.test.mjs`): **Not rebuilt/rerun** in this bounded lane (see Section 4).

---

## 3. Commands & Observed Verification Results

All disk-backed temporary artifacts used `/home/ubuntu/.cache/lakeport/tasks/runtime-codec-thread-safety-20261122` on Linux and `%USERPROFILE%\lakeport-tasks\runtime-codec-thread-safety-20261122` on `windows-dev` (never `/dev/shm`). Local compiler jobs stayed `<= 2` (sequential); remote Windows compiler jobs stayed `<= 1` (sequential).

### 3.1 Linux (`x86_64`, GCC 13.3.0, Clang 18.1.3, Lean 4.35.0, Emscripten 3.1.44)

| Gate | Command / Mode | Result |
| --- | --- | --- |
| Standalone native compile (no `LP_WEB_HOST`) | `cc -std=c11 -O2 -Wall -Wextra -Werror -c lakeport_runtime.c` + `nm -u` symbol leakage check | **PASS** (0 warnings, 0 `lp_web_`/`lp_codec_` symbols) |
| Standalone `LP_WEB_HOST` compile | `cc -std=c11 -O2 -Wall -Wextra -Werror -DLP_WEB_HOST -c lakeport_runtime.c` | **PASS** (0 warnings) |
| `tests-instance/run.sh` (`LAKEPORT_SKIP_HEAP_STABILITY=1`, `EMCC=...`) | Runs all 8 binaries below + 3 `emcc` fail-closed checks | **PASS** (exit 0) |
| `boundary.c` (plain + ASan/UBSan/LSan) | `detect_leaks=1` | **PASS** (plain & san) |
| `thread_and_quarantine.c` (plain) | GCC `-pthread`, real `libleanshared.so` | **PASS** (`inits=1 created=5046 finalized=5046 live=0`) |
| `thread_and_quarantine.c` (ASan/UBSan/LSan) | `ASAN_OPTIONS=detect_leaks=1:use_sigaltstack=0` | **PASS** (`inits=1 created=5242 finalized=5242 live=0`) |
| `thread_and_quarantine.c` (TSan) | `setarch x86_64 -R`, `-fsanitize=thread` | **PASS** (`inits=1 created=5028 finalized=5028 live=0`, 0 data races) |
| `codec_thread_safety.c` (plain) | GCC `-DLP_WEB_HOST -DLP_TEST_HOOKS -pthread`, real `libleanshared.so` | **PASS** (`inits=1 created=930 finalized=930 live=0`) |
| `codec_thread_safety.c` (ASan/UBSan/LSan) | `ASAN_OPTIONS=detect_leaks=1:use_sigaltstack=0` | **PASS** (`inits=1 created=1008 finalized=1008 live=0`) |
| `codec_thread_safety.c` (TSan) | `setarch x86_64 -R`, `-fsanitize=thread` | **PASS** (`inits=1 created=893 finalized=893 live=0`, 0 data races) |
| GCC `__atomic` builtin fallback positive | `cc -D__STDC_NO_ATOMICS__ -Wall -Wextra -Werror` on `codec_thread_safety.c` | **PASS** (`inits=1 created=1042 finalized=1042 live=0`) |
| No-atomics fail-closed negative | `clang -c -D__STDC_NO_ATOMICS__ -U__ATOMIC_ACQUIRE -U__ATOMIC_RELEASE` | **PASS** (failed closed with `#error` at `lakeport_runtime.c:79`) |
| Web codec runtime suite (native + ASan + threadless Emscripten Wasm + Node) | `LAKEPORT_CODEC_RUNTIME_TASK=... bash packages/lakeport-cli/tests/run_web_codec_runtime.sh` | **PASS** (`actual codec runtime exports PASS` × 3) |
| Emscripten fail-closed negative (`-pthread`) | `emcc -c -pthread -DLP_ROOT_INIT=initialize_Test -DLP_WEB_HOST lakeport_runtime.c` | **PASS** (failed closed with `#error` at `lakeport_runtime.c:20`) |
| Emscripten fail-closed negative (`-sWASM_WORKERS=1`) | `emcc -c -sWASM_WORKERS=1 -DLP_ROOT_INIT=initialize_Test -DLP_WEB_HOST lakeport_runtime.c` | **PASS** (failed closed with `#error` at `lakeport_runtime.c:20`) |
| Emscripten fail-closed negative (`-sSHARED_MEMORY=1`) | `emcc -c -sSHARED_MEMORY=1 -DLP_ROOT_INIT=initialize_Test -DLP_WEB_HOST lakeport_runtime.c` | **PASS** (failed closed with `#error` at `lakeport_runtime.c:20`) |
| Web projection runtime hooks + Wasm fixture + Node `RuntimeClient` | Native + ASan + `emcc` `runtime-fixture.cjs` + `node --test canonical_runtime_client.test.mjs canonical_runtime_wasm.test.mjs` | **PASS** (5/5 Node tests + native/ASan hooks pass) |

### 3.2 Windows x64 (`windows-dev`, MSVC `cl.exe 19.44.35229`, real Windows Lean 4.35.0 DLLs)

Compiled with MSVC `/std:c11 /experimental:c11atomics /O2 /W4` (Note: `/experimental:c11atomics` is required by `lean/lean.h:27`'s `#include <stdatomic.h>`; `_MSC_VER` remains defined, so `lakeport_runtime.c` takes the `_WIN32` `InterlockedCompareExchange`/`InterlockedExchange` + `SRWLOCK` + `InitOnceExecuteOnce` branch). Linked against MSVC import libraries generated from the real Windows `libInit_shared.dll` and `libleanshared{,_1,_2}.dll`.

| Gate | Result |
| --- | --- |
| MSVC standalone compile (`lakeport_runtime.c`, `/W4 /WX`, `/external:I` for Lean headers) | **PASS** (0 warnings, 0 errors) |
| MSVC `LP_WEB_HOST` compile (`lakeport_runtime.c` + `web_codec_runtime.inc`, `/W4 /WX`) | **PASS** (0 warnings, 0 errors) |
| MSVC disassembly check (`dumpbin /disasm standalone.obj`) | **PASS** (`lock cmpxchg dword ptr [...]` and `xchg ..., dword ptr [...]` verified) |
| `boundary_msvc.exe` (native Windows x64 execution) | **PASS** (exit 0) |
| `thread_and_quarantine_msvc.exe` (Win32 `CreateThread` + `SRWLOCK` + `Interlocked*`) | **PASS** (`inits=1 created=5488 finalized=5488 live=0`, exit 0) |
| `codec_thread_safety_msvc.exe` (Win32 `CreateThread` + `SRWLOCK` + `Interlocked*` + full codec sources) | **PASS** (`inits=1 created=1061 finalized=1061 live=0`, exit 0) |

---

## 4. Unrun Gates & Honest Boundaries

- **Actual compiled Lean app Wasm bundle & full CLI closure build** (`canonical_codec_actual.test.mjs`, `production_codec_actual.test.mjs`, full `lake build` / `run_heap_stability.sh`): **Unrun** in this bounded lane per resource/scope constraints (`no full CLI/runtime closure build`, `<= 2` local C compiler jobs, no unbounded `lake -j`).
- **Windows TSan / ASan**: **Unrun** on `windows-dev` (Windows TSan is unavailable on MSVC; MSVC ASan vs Lean's `mimalloc` allocator was not exercised in this pass).
- **Windows interactive UI / Win32 desktop shell / macOS / iOS / Android**: **Unrun**; console C runtime/codec tests on `windows-dev` do **not** establish Windows interactive UI or non-tested platform conformance.
- **Browser hydration / live DOM E2E**: **Unrun** (web JS/hydration files were not modified).

---

## 5. Resource Measurements

- **Local Linux host**:
  - RAM available observed across runs: `42–50 GiB` free out of `59 GiB` total (always well above the `16 GiB` floor).
  - Shared agent cgroup (`app-t3code-agents.slice`): `memory.current` ranged `20.84 GB – 33.49 GB` out of `59.89 GB` max (`>= 26.4 GB` headroom throughout); `oom_kill` remained `11` (baseline `11`, **+0** increases).
  - Disk on `/`: `65–69 GiB` available (`85%` used).
- **`windows-dev` host**:
  - RAM free observed during MSVC build/run: `4.38–4.58 GB` free out of `8.37 GB` total (`<= 1` sequential `cl.exe` job used).
  - Disk on `C:`: `84 GiB` available (`59%` used). Temporary remote scratch directory `~/lakeport-tasks/runtime-codec-thread-safety-20261122` was cleaned after verification.

---

## 6. Integration Instructions

1. Cherry-pick or merge the commit from `t3/runtime-codec-thread-safety` onto the integration branch.
2. Run the full instance + heap stability gate when an integration lane allows `lake build`:
   ```bash
   LAKEPORT_LEAN_TC=<lean-4.35-prefix> EMCC=<emcc-path> bash packages/lakeport-web/tests-instance/run.sh
   ```
3. Run the web codec runtime and web projection suites (using a disk-backed `LAKEPORT_CODEC_RUNTIME_TASK` / task dir) and rebuild the actual compiled Lean Wasm application bundle before running `canonical_codec_actual.test.mjs` and `production_codec_actual.test.mjs`.
4. Note for MSVC consumers: compiling `lakeport_runtime.c` with `cl.exe` against Lean 4.35 `lean/lean.h` requires `/std:c11 /experimental:c11atomics` (due to `lean/lean.h:27`), while `lakeport_runtime.c` itself uses Win32 `InterlockedCompareExchange`/`InterlockedExchange` + `SRWLOCK` + `InitOnceExecuteOnce` under `_MSC_VER`.
