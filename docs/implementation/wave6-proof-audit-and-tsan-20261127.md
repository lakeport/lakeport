# Wave 6 standalone harness closure (126/126) and foreign-thread TSan resolution (2026-11-27)

This record closes the two verification items left open after [standalone-harness-proof-audit-20261125.md](standalone-harness-proof-audit-20261125.md), executed against implementation commit `b5c2afa1a30ab77d5fc1a6bfbc5b551432dbaf68` on branch `t3/fix-proof-harness-tsan-race` (Lean 4.35.0 Linux toolchain, 3,072 MiB enforced RSS cap, 420s per-target walltime cap, `--jobs 2` max, zero `/dev/shm` artifacts, historical receipts under `tools/proof-audit/evidence/` untouched):

1. **Standalone Lean test harnesses (`120/126` -> `126/126` pass)**: all six remaining non-passing harnesses now elaborate cleanly (`rc=0`) with **zero `sorry`**, **zero `native_decide`**, **zero RSS cap increases above 3,072 MiB**, and **zero reclassification as negative fixtures**. Re-running [harness_audit.py](../../tools/proof-audit/harness_audit.py) across the complete 126-harness inventory yields **126/126 `pass`** (`max_rss=1,618.7 MiB`, `max_wall=125.946s`, `cgroup_oom_kill=11` unchanged).
2. **Refreshed `lakeport-cli` 6-kernel library replay (`6/6` kernels pass)**: because [Setup.lean](../../packages/lakeport-cli/src/LakeportCli/Setup.lean) added ASCII byte-list reduction fast paths, the full `lakeport-cli` library (**64 modules, 654 non-helper theorem subjects**) was re-audited via [audit.py](../../tools/proof-audit/audit.py) and re-verified offline via [verify_receipt.py](../../tools/proof-audit/verify_receipt.py) (`verified=true`, `export_reverified=true`, `error_count=0`).
3. **`runtime.native_boundary` ThreadSanitizer mimalloc race (`codec-thread-safety-tsan`)**: diagnosed and fixed at the root in [lakeport_runtime.c](../../packages/lakeport-web/host/lakeport_runtime.c) with **zero TSan suppressions**, preserving full ThreadSanitizer instrumentation on project C code (verified with an injected-race negative canary exiting `rc=66`) while passing [run.sh](../../packages/lakeport-web/tests-instance/run.sh) and `lakeport test --framework -k runtime.native_boundary` end to end.

### Explicit trust and verification boundaries

- **Standalone harness elaboration** (`harness_audit.py`): certifies Lean 4.35.0 typechecking/elaboration (`lean -j1`), `#print axioms` checks, and embedded `#guard`/`#eval` directives. It does not invoke native `main` entrypoints or replay standalone harnesses across external kernels.
- **Library 6-kernel replay** (`audit.py` + `verify_receipt.py`): certifies exported Lean kernel declarations and standard-axiom closure (`propext`, `Quot.sound`, `Classical.choice`) across six independent checkers. It does not certify C/FFI runtime glue.
- **Native runtime boundary suite** (`tests-instance/run.sh` + `runtime.native_boundary`): certifies plain, ASan+UBSan+LSan, TSan, heap-stability, and threaded-Wasm fail-closed checks on the host C runtime and generated codec boundary under test workloads; it is dynamic sanitizer verification rather than a formal proof of C concurrency.

---

## 1. Standalone Lean test harness closure (`126 / 126 pass`)

Disk-backed evidence root: `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/`:

- Source inventory (`ecc847f13890207f014afd34ac1c7b2e2abe93a7a1605cdd74032e81d61d1183`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/inventory/inventory.json`
- Source manifest (`fd213d32067d24009f58ef1f8aa269fdfd07b2275894610e05cb43005a052432`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/inventory/source-manifest.json`
- Observed CLI build receipt (`9936fa7b01ac96844968e88498f5b80370a75ed7b1e9983bd67d772d6d25638c`, CLI `sha256=475ba1f12fe97b55f4a682a507105e9f58d42a8924d91d29a460d0ff83e98436`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/cli-out/observed-cli-receipt.json`
- Coverage matrix (`a01e76559fd70aed89918c71faeea010229c563860e1277ac7fffaaa9d24aa71`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/coverage-matrix.json`
- Standalone harness summary (`1f733b9d5b22a3db5fe921663bc0b7afee17e0d278ea7bf602b97be56fc0f068`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/standalone-harnesses-20261127/summary.json`
- Standalone harness per-file results (`9de0d5e2534d354d75860f95a7d8c87dbbb2d1879c94d6842b6d2d3b5f1fb9b4`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/standalone-harnesses-20261127/results.json`

### Six repaired standalone harnesses

| Harness | Package | Prior failure (2026-11-25) | Root-cause fix (proof-preserving, `0 sorry`, `0 native_decide`) | Status | Wall (s) | Peak RSS (MiB) |
| --- | --- | --- | --- | --- | ---: | ---: |
| [retention-audit.lean](../../packages/lakeport-app/scripts/retention-audit.lean) | `lakeport-app` | `rc=1` (`1,583.0 MiB`): unknown `ViewApi.InputProps` / `ViewApi.ButtonProps` | Updated `RetentionAudit.approved` whitelist to current first-order `ViewApi` definitions (`ElemTag`, `AttrValue`, `Attr`, `PropValue`, `PropPatch`, `EventKind`, `EventListener`, `TransitionConfig`, `StyleSheet`, `ViewChild`, `Role`, `LivePoliteness`, `AutoComplete`, `InputType`, `CheckedState`, `Orientation`, `AriaCurrent`, `PopupKind`, `InvalidState`, `SortDirection`, `KeyModifier`, `KeyTrigger`, `FocusTarget`, `FocusTrapSpec`, `LiveAnnouncement`, `A11yAttr`, `A11yProps`) | `pass` (`rc=0`) | 5.351 | 1,618.7 |
| [Schema3Admission.lean](../../packages/lakeport-web/tests/Schema3Admission.lean) | `lakeport-web` | `rc=1` (`848.8 MiB`): unknown `Wire2.Reply2.Header` | Updated `Wire2.Reply2.Header`, `Wire2.Reply2.Message`, and `Wire2.Reply2.Op.createElement` references to `Wire2.Reply2.Structural.*` | `pass` (`rc=0`) | 1.833 | 864.6 |
| [WirePhysical.lean](../../packages/lakeport-web/tests/WirePhysical.lean) | `lakeport-web` | `rc=1` (`775.8 MiB`): unknown `Refusal.legacyUnsupportedEvent` | Updated refusal constructor reference to `Lakeport.Web.Wire2.Reject.Refusal.unsupportedEvent` | `pass` (`rc=0`) | 1.360 | 792.1 |
| [RendererLayerB.lean](../../packages/lakeport-host/tests/RendererLayerB.lean) | `lakeport-host` | `rc=1` (`560.5 MiB`): `by decide` stuck on `HostForest.detach` | Proved private structural state equalities (`b4_eq`, `b5_eq`, `swapped_eq`) rewriting `HostForest.detach` to `HostForest.detachRef` via library theorem `HostForest.detach_eq_ref`, closing all 16 examples kernel-checked | `pass` (`rc=0`) | 4.997 | 589.4 |
| [Tests.lean](../../packages/lakeport-virtual/tests/Tests.lean) | `lakeport-virtual` | `rc=-15` (`3,093.8 MiB` > `3,072 MiB` cap) | Rewrote `FenwickTree` and `VirtualListState` concrete proofs via public equivalence theorems (`prefixSum_ofHeights_eq_spec`, `indexAtOffset_ofHeights_eq_spec`, `totalHeight_eq_spec`, `prefixSum_eq_spec`, `indexAtOffset_eq_spec`, `computeVariableRange_conservation`) to avoid kernel WHNF of `WellFounded.fix`; rewrote JSON string escape/parse proofs via `String.toList_ofList` + `rfl`; fixed latent `else pure ()` in `#eval` helper | `pass` (`rc=0`) | 6.674 | 528.1 |
| [setup_admission_proofs.lean](../../packages/lakeport-cli/tests/setup_admission_proofs.lean) | `lakeport-cli` | `rc=-15` (`423.261s` > `420s` cap) | Added ASCII byte-list fast paths (`bs.all (· < 128)`) in [Setup.lean](../../packages/lakeport-cli/src/LakeportCli/Setup.lean) (`pureBytesToStr`, `pureTrim`, `pureDrop`, `pureTake`, `pureCharLen`, `pureToLower`, `pureEndsWith`, `pureDropRightAsciiByte`, `isSafeRelPath`, `normalizeTarMemberPath`, `validateTarEntryPair`, `parseAsciiDecNat`) to bypass quadratic `ByteArray.utf8Decode?` proof reduction in Lean 4.35's kernel while preserving identical Unicode fallback semantics and all 34 theorem statements/standard-axiom closures | `pass` (`rc=0`) | 125.946 | 978.2 |

### Full 126-harness batch summary (`harness_audit.py --jobs 2 --timeout 420`)

- **Selected / Completed / Passing**: **126 / 126 / 126** (`complete=true`, `ok=true`, `status_counts={"pass": 126}`)
- **Max peak RSS across all 126 harnesses**: **1,618.7 MiB** ([retention-audit.lean](../../packages/lakeport-app/scripts/retention-audit.lean), within the 3,072 MiB cap)
- **Max walltime across all 126 harnesses**: **125.946 s** ([setup_admission_proofs.lean](../../packages/lakeport-cli/tests/setup_admission_proofs.lean), within the 420s cap)
- **Hierarchical cgroup OOM kills**: unchanged at `11` (`0` in agent scope)

### Refreshed `lakeport-cli` 6-kernel library replay receipt

Receipt path (`sha256=ca5a782ca2c7662d87aa502aa0ac1eacf211b7076f8b34728ffd2bc2f8e2e67c`): `/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/cli-library-evidence/packages/lakeport-cli.json`

| Package | Modules | Non-helper subjects | `leanchecker` | `leanchecker-paranoid` | `lean4lean` | `nanoda_bin` | `con-leche` | `con-ron` | Offline `verify_receipt.py` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `lakeport-cli` | 64 / 64 | 654 | 40.486s / 589.4M | 55.928s / 614.5M | 71.203s / 514.5M | 31.621s / 256.5M | 53.293s / 500.3M | 27.334s / 534.3M | `verified=true`, `export_reverified=true`, `error_count=0` |

---

## 2. `runtime.native_boundary` ThreadSanitizer mimalloc race (`codec-thread-safety-tsan`)

### Root-cause diagnosis

Comparing [codec_thread_safety.c](../../packages/lakeport-web/tests-instance/codec_thread_safety.c) against [thread_and_quarantine.c](../../packages/lakeport-web/tests-instance/thread_and_quarantine.c) and disassembling Lean 4.35.0's prebuilt uninstrumented `libleanshared.so` (`lean_initialize_runtime_module`, `lean_initialize_thread` -> `lean_mi_theap_cache_init`, `lean_finalize_thread`, `_mi_thread_done`, and `mi_pthread_done`) identified two coupled root causes in [lakeport_runtime.c](../../packages/lakeport-web/host/lakeport_runtime.c):

1. **Missing foreign-thread Lean TLS lifecycle**: [lakeport_runtime.c](../../packages/lakeport-web/host/lakeport_runtime.c) called `lean_initialize_runtime_module()` once in `lp_init()`, which initializes the calling thread's Lean state, but never called `lean_initialize_thread()` or `lean_finalize_thread()` on foreign worker threads spawned via `pthread_create` / `CreateThread`. Worker threads entered `lean_alloc_ctor` inside `lp_codec_decode_*` / `lp_codec_encode_*` with uninitialized Lean TLS small-object caches and never ran Lean thread finalizers on thread exit.
2. **Uninstrumented `libleanshared.so` mimalloc `mi_theap_s` metadata reuse across concurrent sibling thread exit/entry**:
   - `libleanshared.so` is compiled without `-fsanitize=thread` and embeds mimalloc using C++ `std::atomic` operations invisible to TSan, while still calling libc `memset`, `memcpy`, and `pthread_mutex_lock`, which TSan intercepts.
   - During shared-library `.init_array` startup (before `main()`), `libleanshared.so` registers `mi_pthread_done` at `pthread_key_t = 0`.
   - In [codec_thread_safety.c](../../packages/lakeport-web/tests-instance/codec_thread_safety.c) Phase 1, 8 sibling threads race into `lp_init()`. The winning thread completed all 40 short codec iterations and exited (`mi_pthread_done` -> `_mi_thread_done` -> `_mi_meta_free`, zeroing the `mi_theap_s` slot via TSan-intercepted `memset` and releasing the slot via uninstrumented `std::atomic`) while a sibling thread from the *same* `pthread_create` wave woke from `g_module_cond` and called `lean_alloc_ctor` -> `_mi_theap_init`, claiming that exact recycled `mi_theap_s` slot via uninstrumented `std::atomic` CAS and calling TSan-intercepted `pthread_mutex_lock` / `memcpy` on it without a TSan-visible happens-before edge.
   - Why [thread_and_quarantine.c](../../packages/lakeport-web/tests-instance/thread_and_quarantine.c) did not hit this: Phase 1 ran 500 dispatches per thread so all 8 sibling threads initialized their `mi_theap_s` long before any exited, and later multi-round phases (`worker_uninit_race`, `worker_ready_race`) separated waves with `pthread_join` + `pthread_create` on `main`, establishing a TSan happens-before edge across waves.
   - Note on `mi_thread_done()`: calling `mi_thread_done()` manually from an earlier destructor on POSIX is unsafe because `_mi_theap_empty.tld == NULL`, causing `_mi_thread_done` to skip `pthread_setspecific(_mi_heap_default_key, ...)` so `mi_pthread_done(void *val)` would subsequently pass a freed `mi_theap_s *` pointer.

### Zero-suppression fix in `lakeport_runtime.c`

In [lakeport_runtime.c](../../packages/lakeport-web/host/lakeport_runtime.c):

- Added `lp_lean_thread_ensure()` on non-Wasm entrypoints before calling into Lean (`lp_init` post-ready path, `lp_open`, and `lp_dispatch`, plus `lp_lean_mark_current_thread_initialized()` for the `lp_init` winner), invoking `lean_initialize_thread()` exactly once per foreign OS thread under `g_lean_thread_lock`.
- On Linux/glibc, registered a C++ TLS destructor via `__cxa_thread_atexit_impl` (`lp_lean_tls_pre_dtor`, which glibc `start_thread` invokes in `__call_tls_dtors` immediately *before* `__nptl_deallocate_tsd` runs `key 0` `mi_pthread_done`) paired with a `pthread_key_create` destructor (`lp_lean_tsd_post_dtor`, `key >= 1`, invoked immediately *after* `mi_pthread_done`):
  - For worker threads (`syscall(SYS_gettid) != getpid()`), `lp_lean_tls_pre_dtor` acquires `g_lean_thread_lock`, runs `lean_finalize_thread()`, and holds `g_lean_thread_lock` across `mi_pthread_done` (`_mi_meta_free`) until `lp_lean_tsd_post_dtor` unlocks it (`main` unlocks immediately because `exit()` does not run `pthread_key_create` destructors).
  - Non-glibc POSIX platforms fall back to `pthread_key_create` calling `lean_finalize_thread()` under `g_lean_thread_lock`; `_WIN32` uses `FlsAlloc(lp_lean_fls_dtor)`; single-threaded `__EMSCRIPTEN__` compiles to a zero-overhead no-op.
- **Zero TSan suppressions** (`TSAN_OPTIONS` / `__tsan_default_suppressions` untouched) were added anywhere in [lakeport_runtime.c](../../packages/lakeport-web/host/lakeport_runtime.c), `web_codec_runtime.inc`, [run.sh](../../packages/lakeport-web/tests-instance/run.sh), or [TestCompiler.lean](../../packages/lakeport-cli/src/LakeportCli/TestCompiler.lean).

### Verification logs and negative race-detection canary

1. **Stress & full native boundary script** ([run.sh](../../packages/lakeport-web/tests-instance/run.sh)):
   - `codec-thread-safety-tsan`: **10/10** consecutive stress runs exited `0` (`PASS codec_thread_safety (inits=1, live=0, created=560, finalized=560)`), zero TSan warnings.
   - `thread-quarantine-tsan`: **5/5** consecutive stress runs exited `0` (`PASS thread_and_quarantine (inits=1, live=0, created=544, finalized=544)`), zero TSan warnings.
   - Full `packages/lakeport-web/tests-instance/run.sh`: exited `0` across `boundary-plain`, `boundary-sanitized` (ASan+UBSan+LSan), `thread-quarantine-plain`, `thread-quarantine-sanitized`, `codec-thread-safety-plain`, `codec-thread-safety-sanitized`, `thread-quarantine-tsan`, `codec-thread-safety-tsan`, all three `emcc` threaded-Wasm fail-closed checks (`-pthread`, `-sWASM_WORKERS=1`, `-sSHARED_MEMORY=1`), `heap_stability_plain` (`delta=0`), and `heap_stability_asan` (`delta=0`).
2. **Negative TSan canary on project C code**:
   - Injecting an unsynchronized global increment (`g_injected_unsync_counter++`) into `lp_open()` in an isolated scratch copy of `lakeport_runtime.c` and compiling with the exact `codec-thread-safety-tsan` flags immediately failed closed (`rc=66`, `WARNING: ThreadSanitizer: data race ... Location is global 'g_injected_unsync_counter'`), confirming TSan race detection on our C runtime remains intact.
3. **End-to-end CLI test runner** (`/home/ubuntu/.cache/lakeport/tasks/wave6-proof-tsan-20261127/runtime-boundary/lakeport-test-native-boundary.log`):
   ```text
   PASS  runtime.native_boundary (306007 ms)

   lakeport test: 1/1 passed, 0 failed
   ```
