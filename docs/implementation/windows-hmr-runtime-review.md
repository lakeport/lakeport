# Independent Review, Architectural Repair & Negative Acceptance: Windows Native HMR Runtime (`4e4c2e4a` -> `t3/windows-hmr-runtime-review`)

- **Date (UTC):** 2026-11-23
- **Reviewed Candidate:** `4e4c2e4a` on `t3/windows-runtime-conformance` (root candidate `5bc53ed8`, prepared parent `d6f3058b`)
- **Review Branch (local only; unpromoted):** `t3/windows-hmr-runtime-review` (based on `d6f3058b`)
- **Owned Scope Enforced:** Strictly `packages/lakeport-desktop/windows/**`, `packages/lakeport-desktop/tests/windows-compiled-conformance/**`, `docs/implementation/windows-hmr-runtime-review.md`, and factual corrections in `docs/implementation/windows-native-conformance.md`. Zero modifications to shared canonical C (`layout_native.c`, `module_loader.c`, `lakeport.h`, `lakeport_runtime.c`), CLI, Lean renderer/SDK, JS, storage, other hosts, workflows, research docs, protected toolchains, or retained caches/receipts.
- **Target Windows Host:** `windows-dev` (Session `0`, `MemTotal = 8,368,536 kB`; pre-launch guard `MemFree >= 3,072 MiB` and `--jobs 1` enforced before every compile/test).

---

## Executive Disposition

1. **Verdict on original candidate `4e4c2e4a` as submitted:** **REFUSE FOR PROMOTION.**
   - Independent binary disassembly and PE inspection of the pinned Lean 4.35.0 static runtime (`libleanrt.a`, `sha256 = 4551b9485d6d2fdd9d06d48222f035ed4cc212963feb8edd670679445a7bc07f`) proved that `4e4c2e4a`'s `4 KiB` slot-0 TLS reserve + alternating worker-thread workaround is **not sound** as a general ABI5 Windows DLL loader contract:
     - `libleanrt.a` emits **83** local-exec `gs:[58h][0]` TLS sites (`0` `_tls_index` references) **and 2 `.tls$` base relocations** (`_ZL18__mi_thread_locals -> &mi_thread_locals_empty`, `lean_g_tls+8 -> &_mi_theap_empty`). A zero-filled host slot-0 reserve leaves relocated initializers `NULL`, causing deterministic NULL dereference in `_ZL27mi_thread_local_get_regulary`.
     - Host EXE `lpw_dev_tls_slot0_reserve[4096]` actually landed at `.tls` offset **`0x10`** (not `0x00`).
     - Static `libc++.a` (`FlsAlloc` without `FlsFree` on DLL detach) unconditionally pinned every retired compiled-Lean `.lpdev.dll` after `FreeLibrary`, leaving `120` C-DLL swaps non-transferable to compiled-Lean unloading.
     - `dev_hmr.inc` lacked pre-`LoadLibraryExW` PE/TLS/import/host-layout inspection, performed unchecked `SetEvent` + unbounded `WaitForSingleObject(done, INFINITE)`, lacked single-UI-thread and reentrancy guards, and used raw-path `GetModuleHandleW` pin accounting.
2. **Verdict on repaired branch `t3/windows-hmr-runtime-review`:** **CONDITIONAL PASS (READY FOR ORCHESTRATOR PROMOTION REVIEW; REMAINS UNPROMOTED).**
   - Switched Windows `--dev-module` `.lpdev.dll` linking to the **exact same pinned Lean 4.35.0 Windows toolchain's official shared runtime** (`bin/libInit_shared.dll` + `lib/lean/libInit_shared.dll.a` — zero Lean upgrade, zero protected toolchain edits). `libInit_shared.dll` uses proper Windows `_tls_index` TLS (**85/85** sites, **0** local-exec `gs:[58h][0]`) and eliminates per-DLL static `libc++.a` `FlsAlloc` pinning: compiled-Lean `.lpdev.dll` generations now genuinely unmap (`GetModuleHandleExW == NULL`) and unlock (`DeleteFileW` succeeds immediately, `pinned = 0`) across 20 consecutive compiled-Lean swaps and all Gate 3 retirements.
   - Added a strict fail-closed pre-`LoadLibraryExW` PE64/TLS/import/fingerprint/host-layout inspector and hardened the worker proxy, canonicalized pin accounting, and cap-16 pre-check in `dev_hmr.inc`.
   - Verified end-to-end on `windows-dev` across **141/141** compiled-Lean conformance checks, **271/271** negative acceptance checks (Groups A–F), standalone host-TLS-offset-mismatch probe (`0x810`), Lean 4.35.0 strict axiom audit (`11` theorems, standard 3 axioms), and MSVC `-W4` plain + `/fsanitize=address` compilation and execution (`owning_frame_dwrite_test`, `owning_host_frame_test`, `released_command_transaction_test`, `plugin_instances_test`, `lakeport_windows_host.cpp` production + `LP_NATIVE_DEV=1`, and 120-swap `hmr_reclamation_win_test`).
   - **Promotion prerequisite on `d6f3058b`:** `d6f3058b` advances framework Lean sources beyond the cached 177-module closure (`b8f5dd65...` / `a0a4d327...`, bound to `4e4c2e4a`). `verify_windows_provenance.py` (`4ad3898b...`) remains strictly unmodified and correctly flags `closure source drift: missing=0 mismatched=1` against `d6f3058b`. Full conformance was executed against the exact source-bound 177-module closure via `--closure-source-root /home/ubuntu/.t3/worktrees/lakeport/t3-4a53839b`; orchestrator promotion onto `d6f3058b` should rebuild the local+remote closure for `d6f3058b`'s SDK sources if a `d6f3058b`-bound closure receipt is required.

---

## 1. Forensic Findings on `4e4c2e4a` (Pinned Binary & Source Proof)

| # | Question / Risk | Machine-Verified Finding in `4e4c2e4a` | Severity |
| --- | --- | --- | --- |
| 1 | Static `libleanrt.a` TLS model & `.tls$` template | `llvm-objdump` / PE inspection of pinned `libleanrt.a` (`sha256 = 4551b9485d6d2fdd9d06d48222f035ed4cc212963feb8edd670679445a7bc07f`) proved **83** local-exec `gs:[58h][0]` TLS accesses (`0` `_tls_index` refs) and **2 `.tls$` base relocations** (`_ZL18__mi_thread_locals -> &mi_thread_locals_empty`, `lean_g_tls+8 -> &_mi_theap_empty`). Under a zero-filled host slot-0 reserve, relocated template pointers remain `NULL`, causing deterministic NULL dereference in `_ZL27mi_thread_local_get_regulary`. | **Blocker** |
| 2 | Host EXE TLS slot-0 reserve offset | Host EXE PE `.tls` inspection showed `lpw_dev_tls_slot0_reserve[4096]` landed at `.tls` offset **`0x10`** (after CRT/compiler TLS slots), not `0x00`. Assuming `offset == 0` silently misaligned slot-0 offsets. | **Blocker** |
| 3 | Static `libc++.a` `FlsAlloc` loader pinning | Linking compiled-Lean `.lpdev.dll` against static `libleanrt.a` + `libc++.a` embedded `FlsAlloc(callback)` without `FlsFree` on DLL detach, unconditionally pinning every retired compiled-Lean DLL after `FreeLibrary` (`DeleteFileW` failed with `ERROR_ACCESS_DENIED`). | **Blocker** |
| 4 | Unbounded worker wait & unchecked `SetEvent` | `lpw_dev_worker_call` ignored `SetEvent` errors and called `WaitForSingleObject(done, INFINITE)`. A dying (`ExitThread`/crash) or hanging worker froze the host UI thread permanently; `lpw_dev_worker_stop_and_unload` had no bounded wait or safe leak-without-`TerminateThread` path. | **High** |
| 5 | Caller serialization & reentrancy | Worker request/reply fields (`op`, `a0..a3`, `r_*`) had no single-UI-thread owner check and no atomic in-call / in-admit reentrancy guard. | **High** |
| 6 | Path-dependent pin accounting | `GetModuleHandleW` was queried only with the raw caller path; mixed separators (`/` vs `\`), `..` segments, or alternate path spellings could undercount pinned generations. | **Medium** |
| 7 | Missing pre-`LoadLibraryExW` admission guards | `dev_hmr.inc` invoked `lp_dev_module_load` (`LoadLibraryExW`) directly without checking PE64 TLS size, nonzero `.tls` template bytes, `.tls` base relocations, TLS callbacks/dynamic ctors, local-exec `gs:[58h][0]` opcodes, direct `FlsAlloc` imports, unknown runtime DLL imports, pinned `libInit_shared.dll` SHA-256, or host EXE TLS reserve layout. | **Blocker** |

---

## 2. Architectural Repair & Exact Pinned Runtime Receipts

### 2.1 Switch to Pinned Lean 4.35.0 Shared Runtime (`libInit_shared.dll`)

Rather than patching the protected toolchain or maintaining an unsound static local-exec TLS workaround, Windows `--dev-module` `.lpdev.dll` builds (`build_windows_app.sh`, `stage_msvc_runtime.sh`, `run_windows_compiled_conformance.sh`) now link against the **exact same pinned Lean 4.35.0 Windows toolchain's** official DLL-TLS runtime:

| Artifact | Path in Pinned Toolchain (`/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows`) | Bytes | SHA-256 | Verified Binary Properties |
| --- | --- | ---: | --- | --- |
| Shared runtime DLL | `bin/libInit_shared.dll` | `28,150,272` | `da779e21c05a2dc4518eb03e62b7319cc03e813a5abe9aa56607b8f974f8c6b7` | **85/85** `_tls_index` TLS sites, **0** local-exec `gs:[58h][0]`, system DLL imports only (`KERNEL32`, `USER32`, `ADVAPI32`, `WS2_32`, `SHELL32`, `OLE32`, `BCRYPT`, `MPR`, `USERENV`, `DBGHELP`, `PSAPI`, `UCRTBASE` / `API-MS-WIN-*`). |
| Import library | `lib/lean/libInit_shared.dll.a` | `19,211,890` | `786510539ec81894ceb9ad7e05f40b2526c4b76f5b8a0323248a79c78313a5b6` | Import archive for `libInit_shared.dll` (exact Lean 4.35.0 commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`). |
| Cached 177-module COFF closure | `/c/Users/russell/Lakeport/windows-runtime-435-cache/libComponentEntry2Closure.a` | `11,965,232` | `a0a4d327a70d2d27167a63f33418682cf1363e60485fbc9a3f9f20b41cd8b3e7` | Unmodified; `177/177` AMD64 COFF (`0x8664`) members verified by `verify_windows_provenance.py` (`4ad3898b...`). |

**Changed Trust Boundary (Explicit):**
- **Production EXEs (`build_windows_app.sh` without `--dev-module`, `stage_msvc_runtime.sh` 4-arg mode):** Unchanged — remain statically linked and strictly fail-closed on non-system DLL imports.
- **Dev HMR `.lpdev.dll` modules (`--dev-module`):** Now depend on app-local `libInit_shared.dll` (staged beside the `.lpdev.dll` and `VCRUNTIME140.dll`, audited by `stage_msvc_runtime.sh` 5-arg mode, and recorded in `module-runtime-link.json`). Before `LoadLibraryExW`, `dev_hmr.inc` verifies the exact SHA-256 (`da779e21...`) of app-local `libInit_shared.dll` beside the candidate `.lpdev.dll` (or host EXE directory). Individual compiled-Lean `.lpdev.dll` modules drop from `~6.27 MiB` to `~2.28 MiB`, export only `lp_dev_module_api`, carry zero local-exec TLS and zero direct `FlsAlloc`, and unmap/delete cleanly on `FreeLibrary` (`pinned = 0`). One shared `libInit_shared.dll` instance stays loaded for the dev host process lifetime.

### 2.2 Fail-Closed PE64/TLS/Import/Host-Layout Inspector & Hardened Worker Proxy (`dev_hmr.inc`)

Implemented in [`packages/lakeport-desktop/windows/dev_hmr.inc`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-449bea60/packages/lakeport-desktop/windows/dev_hmr.inc):
1. **Pre-`LoadLibraryExW` candidate inspection (`lpw_dev_inspect_candidate_pe_tls`, `lpw_dev_load_module_checked`):**
   - Verifies host EXE TLS slot-0 reserve offset (`<= g_dev_host_tls_max_offset`, default `0x40`) via PE64 TLS directory parsing (`lpw_dev_verify_host_tls_layout`).
   - Parses candidate PE64 headers, section table, import table, `.reloc` base relocation table, TLS directory (`IMAGE_TLS_DIRECTORY64`), and executable sections.
   - **Refuses before `LoadLibraryExW`** on:
     - Local-exec TLS (`gs:[58h][0]` instruction sequences in executable sections).
     - Direct `FlsAlloc` imports.
     - Unknown / unapproved non-system runtime DLL imports (only standard Windows system DLLs, `VCRUNTIME140*.dll`, `MSVCP140*.dll`, and pinned `libInit_shared.dll` admitted).
     - Missing or SHA-256-mismatched app-local `libInit_shared.dll` (`lpw_dev_verify_pinned_init_shared_beside` using built-in pure-C SHA-256).
     - Oversized TLS footprint (`raw_len + zero_fill > 4096` bytes).
     - Base relocations targeting the TLS template range (`StartAddressOfRawData..EndAddressOfRawData`).
     - Nonzero initial bytes in the TLS template.
     - Unsupported TLS callbacks / dynamic TLS initializers (only admitting the exact MinGW `dllcrt2.o` empty TLS stub on `libInit_shared.dll`-linked DLLs: `raw_len == 8`, `zero_fill == 0`, `gs58 == 0`, `cb_count == 2`, zero relocs, all-zero template).
2. **Hardened alternating worker proxy (`LpDevWorker *g_dev_workers[2]`):**
   - Heap-allocated per-generation worker control blocks; never freed while a wedged worker thread is still alive.
   - Strict single-UI-thread enforcement (`owner_thread_id == GetCurrentThreadId()`) for all API proxy calls and HMR admission.
   - Atomic non-reentrancy guards (`w->in_call` and `g_dev_admit_in_progress`).
   - Checked `SetEvent`; bounded `WaitForMultipleObjects(2, {done_ev, thread}, FALSE, g_dev_worker_call_timeout_ms)` returning `LP_E_RETIRED` (`-7`) / `0` on worker death, timeout, or handle fault.
   - Safe worker shutdown (`lpw_dev_worker_stop_and_unload`): bounded `g_dev_worker_stop_timeout_ms`; if a worker refuses to exit, **never calls `TerminateThread`**, **never forces `FreeLibrary` or `free(w)`**, leaves the generation pinned, and increments `dev_pinned_module_count`.
3. **Canonicalized pin accounting & cap-16 pre-check:**
   - Captures `orig_hmod` and canonical `GetModuleFileNameW` at load time; post-`FreeLibrary` checks `GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, orig_hmod, &probe)` (verifying `probe == orig_hmod`), canonical `GetModuleHandleW(module_file_path)`, and raw-path `GetModuleHandleW`.
   - Checks `dev_pinned_module_count >= LPW_DEV_MAX_PINNED_GENERATIONS (16)` **before** `hmr_save`, `LoadLibraryExW`, effect cancellation, or timer disposal so a cap-16 refusal leaves live generation state, focus, cursor/selection, scroll, and armed Win32 timers 100% intact.

### 2.3 Conformance Harness & Reliability Fixes

- [`packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-449bea60/packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh):
  - Fixed Windows OpenSSH/MSYS2 >8 KiB heredoc pipe deadlock by shipping `run_remote.sh` inside the staged `tar` archive and invoking `ssh -n ... bash run_remote.sh` with `sed -u`.
  - Added `--closure-source-root <dir>` (default `${REPO_ROOT}`) without weakening `verify_windows_provenance.py`.
  - Builds MSVC zero-TLS `bad_abi_module.dll` (so Gate 3d exercises `module_loader.c`'s ABI mismatch directly), legacy static-`libleanrt.a` negative fixture `neg_local_exec_static.lpdev.dll`, 10 MSVC negative/audit fixture DLLs, `win32_host_tls_mismatch_probe.exe`, and `win32_hmr_negative_acceptance.exe`.
- [`packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-449bea60/packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp):
  - Stages pinned `libInit_shared.dll`, boots via `lpw_dev_load_module_checked`, and tightens Gate 3 to assert genuine compiled-Lean unmapping (`unmapped=1 deleted=1 pinned=0/16`) on `BadRestore`, `Gen1`, and `Gen2`.

---

## 3. Authoritative Verification Evidence (Exact Executed Receipts)

### 3.1 Final Compiled-Lean Conformance & Negative Acceptance Run (`run11`)

- **Authoritative receipt log:** `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-review-20261123/run11/run-20261123T022307Z-1492849.log`
- **Closure & cache provenance:** `177/177` local closure receipt `b8f5dd65848c3050e87934ca99d15b99ab8789c63d1d0bca57489e1c9f7b8e96` (verified against `--closure-source-root /home/ubuntu/.t3/worktrees/lakeport/t3-4a53839b`), remote COFF archive `a0a4d327a70d2d27167a63f33418682cf1363e60485fbc9a3f9f20b41cd8b3e7` (`11,965,232` bytes, `177/177` AMD64 COFF `0x8664` members inspected by `verify_windows_provenance.py` `4ad3898b...`, `status=CURRENT`).
- **Lean 4.35.0 kernel axiom audit:** `PASS axiom-audit: theorems=11 allowed_axioms=['Classical.choice', 'Quot.sound', 'propext']`.
- **Built artifacts (all single-export `lp_dev_module_api`, `UNRESOLVED_IMPORTS 0`):**
  - `gen1.lpdev.dll`: `2,285,568` B, `sha256 = 2fa8c8396daadf391f7dfc7e9256f7f59d51f1987f58e3d8c272f20889a4775c` (`NONSYSTEM_IMPORTS 2`: `libInit_shared.dll` + `VCRUNTIME140.dll`)
  - `gen2.lpdev.dll`: `2,285,568` B, `sha256 = 3ffaae0061cb8a955b5d246a7c918f28d33a181b22b48e62424e047da55882ef`
  - `bad_restore.lpdev.dll`: `2,278,912` B, `sha256 = 1f48ca77d91cc1b58392a632094b5fce245be91671f99fc9dc88ac4e6943d146`
  - `win32_conformance_driver.exe`: `3,257,856` B, `sha256 = 0fab6179f50304c6a91ef9ac10cda714dc4f857b79176baf7cdf5b4e3a0407d2`
  - `win32_host_tls_mismatch_probe.exe`: `2,951,680` B, `sha256 = 8bda4eb023c34bf825ee8af0d8f0d559f16f1823e6fa317bade21fea391b6b64`
  - `win32_hmr_negative_acceptance.exe`: `3,229,696` B, `sha256 = 82105c63508717d823ba8ed2aa8878a4845e7fb19d24bf6c1504356af55812bd`
  - Rendered WIC PNG `conformance_frame.png`: `18,967` B, `sha256 = aaab0b72a9ccc32b3781cdbe4c2b04f56fc766c2d7b6a4ab27bd9644d43a6456`
- **Main conformance driver (`win32_conformance_driver.exe`, PID `19872`, Session `0`):**
  - `PASS [ALL] windows_compiled_conformance checks=141 pid=19872 session=0`
  - Gate 3 genuine compiled-Lean `FreeLibrary` unmapping:
    - `INFO [GATE3] BadRestore post-FreeLibrary: unmapped=1 deleted=1 unloaded=1 pinned=0/16`
    - `INFO [GATE3] Gen1 post-FreeLibrary: unmapped=1 deleted=1 unloaded=2 pinned=0/16`
    - `INFO [GATE3] Gen2 post-FreeLibrary: unmapped=1 deleted=1 unloaded=3 pinned=0/16`
- **Standalone host TLS offset mismatch probe (`win32_host_tls_mismatch_probe.exe`):**
  - `PASS [NEG_HOST_TLS] host EXE slot-0 TLS offset mismatch (0x810) refused before LoadLibraryExW: host EXE TLS reserve offset mismatch (offset=0x810 > max=0x40)`

### 3.2 Negative Acceptance Suite (`win32_hmr_negative_acceptance.exe`, `checks=271`, PID `34068`)

| Group | Scope | Exact Executed Result (`run11`) |
| --- | --- | --- |
| **Group A** | Complete `LpDevRuntimeApi` worker-thread dispatch audit (`neg_api_audit.dll`) | **PASS** — 23/23 `LpDevRuntimeApi` calls executed exclusively on worker thread (`0` on UI thread). |
| **Group B** | 9 pre-`LoadLibraryExW` admission refusals (live Gen1 state untouched, candidate never mapped) | **PASS** — all 9 refused before `LoadLibraryExW`: `neg_local_exec_static.lpdev.dll` (`83` `gs:[58h][0]` sites), `neg_oversized_tls.dll` (`8208 B > 4096`), `neg_nonzero_tls.dll` (`offset=0x4 val=0xef`), `neg_reloc_tls.dll` (`rva=0x2748`), `neg_dyn_tls_ctor.dll` (`callbacks=2 raw=304 gs58=6`), `neg_tls_callback.dll` (`callbacks=1 raw=1 gs58=0`), `neg_unknown_rt_client.dll` (`neg_unknown_rt_dep.dll`), mismatched `libInit_shared.dll` SHA-256 (`da779e21c05a2dc4 != 0a779e21c05a2dc4`), host EXE TLS offset threshold (`0x10 > 0x0`). |
| **Group C** | Worker death, hanging worker, and `SetEvent` handle failure | **PASS** — dying worker (`ExitThread`): `admitted=0 dt=547ms unmapped=1 deleted=1`; hanging worker: `admitted=0 dt=875ms still_mapped=1 pinned=1/1` (zero `TerminateThread`, zero forced `FreeLibrary`); `SetEvent(INVALID_HANDLE_VALUE)`: `call_ok=0 faulted=1 dt=0ms`. |
| **Group D** | Caller serialization & reentrancy | **PASS** — wrong-thread API/HMR callers and reentrant worker/HMR callers deterministically refused without corrupting worker request/reply state. |
| **Group E** | 20 consecutive compiled-Lean swaps across spaces + Unicode + mixed `/` vs `\` + `..` paths (`gen dir café-λ`) | **PASS** — `counter=31 reload=21 unloaded=23 pinned=0`; all 20 retired compiled-Lean `.lpdev.dll` generations unmapped and deleted immediately. |
| **Group F** | Cap-16 compiled-Lean exhaustion + 17th-generation pre-`hmr_save`/pre-`LoadLibraryExW` refusal | **PASS** — 16 pinned compiled-Lean generations accurately counted across spaces/Unicode/mixed paths via canonicalized address+path accounting; 17th refused before `hmr_save`/`LoadLibraryExW`/effect cancellation, 17th file immediately deletable, Gen16 counter/reload/focus/cursor/selection/scroll (`55`)/armed Win32 timer 100% preserved, and live Gen16 click transition still succeeds. |

### 3.3 MSVC `-W4` Plain & `/fsanitize=address` Host Verification

All runs executed sequentially on `windows-dev` with `MemFree >= 5,305 MiB` and remote scratch cleaned on exit:

| Suite | Receipt Log | Plain Result & Binary SHA-256 | ASan (`-fsanitize=address -Zi -MD`) Result & Binary SHA-256 |
| --- | --- | --- | --- |
| `run_command_admission_native_test.sh` | `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-review-20261123/msvc-admission/msvc-{plain,asan}.log` | **PASS** (`owning_frame_dwrite_test.exe` `eb52e063...`, `owning_host_frame_test.exe` `fb768caa...`, `released_command_transaction_test.exe` `6e4b6eb2...`, `plugin_instances_test.exe` `b0bebd35...`) | **PASS** (`owning_frame_dwrite_test.exe` `70243136...`, `owning_host_frame_test.exe` `d2aa5a16...`, `released_command_transaction_test.exe` `16437a3a...`, `plugin_instances_test.exe` `c9688fd4...`) |
| `lakeport_windows_host.cpp` (`prod` + `LP_NATIVE_DEV=1`) & 120-swap `hmr_reclamation_win_test.exe` | `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-review-20261123/msvc-hmr/hmr-msvc-plain-asan.log` | **PASS** (`host_prod_plain.obj` `fe70d4ba...`, `host_dev_plain.obj` `6a62de15...`, `hmr_reclamation_win_test_plain.exe` `de7b4b41...`: `swaps=120 deleted_all_dlls=true ws@20=5192KB ws@120=5264KB`) | **PASS** (`host_prod_asan.obj` `36a01286...`, `host_dev_asan.obj` `b5d426c6...`, `hmr_reclamation_win_test_asan.exe` `8746eb4f...`: `swaps=120 deleted_all_dlls=true ws@20=23524KB ws@120=55832KB`, zero ASan violations) |

### 3.4 Local Static & Provenance Checks

- `bash -n` on `build_windows_app.sh`, `stage_msvc_runtime.sh`, `run_windows_compiled_conformance.sh`: **PASS**.
- `python3 -m py_compile` on `verify_windows_provenance.py`, `test_windows_provenance.py`: **PASS**.
- `verify_windows_provenance.py` (`4ad3898b2fb4c58ecb37901aa744d5368be182c4dfd7b68cb3ebc550386543c2`): **unmodified**. Running `test_windows_provenance.py` on `d6f3058b` passes all 6 object-format/COFF/ELF/Wasm/bitcode/Mach-O/axiom/remote-cache/scratch-dir tests and strictly reports `ValueError: closure source drift: missing=0 mismatched=1` on the 7th test because `d6f3058b` has newer SDK source than the cached 177-module closure receipt.

### 3.5 Owned Source File SHA-256 Inventory (Bound to `run11` & MSVC Receipts)

| SHA-256 | File |
| --- | --- |
| `35693dc0ff901c987e8b1b2fbbed9a2b888d81ed8f151c3be37e75685eed4b65` | `packages/lakeport-desktop/windows/dev_hmr.inc` |
| `f4c94528a42976f845c94389a355157358ec11472e967e10226b3335b4d78cc0` | `packages/lakeport-desktop/windows/build_windows_app.sh` |
| `7aa12e1be979bece29f19e36a9a9b36e5bfcaf351e561c76575e29c8b61733df` | `packages/lakeport-desktop/windows/runtime/stage_msvc_runtime.sh` |
| `2fa7956930bdf485d7cb3a3abf11d05d8fa37e98cbb7c757160257f111986d41` | `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` |
| `4eefaa250f9fd96ebda16fd42d4fc1cf7b996180a3d6b0666d9181904722a7e1` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp` |
| `c9d87a85e48c8ffbb1445a949ce66ee181d5defd243723a793d2e6fab051fd54` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_host_tls_mismatch_probe.cpp` |
| `7ec82d7ab03f4f1dbfafa8e4721425ba9ac3d61ec6d2ca9952b31e7482b5e27a` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_hmr_negative_acceptance.cpp` |
| `5200d6b00a422e1237854be87001ae2af04593ec10eaa59a05251dda7393e05d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_stub.h` |
| `dacc4857f01dc4813efc0fbf61fa35593b82386692432c7542a948ffef2091f7` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_api_audit.c` |
| `77dec2664cf38f8dd03a6b82cec96da5d13ebea98dde5920e4dc2f9e1007487e` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_dying_worker.c` |
| `3c368b4455d0437e8b465cc3ebc8058f0107840ea9744373585cfdefd2aaef8a` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_dyn_tls_ctor.cpp` |
| `67697bca3d56b8aaf3127335e68bf596a4a0192dcd9528758fa980336621aaed` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_hanging_worker.c` |
| `e84f3513152492339a6e8911410661299a30bd95febef83d9e3cc4858cf073cd` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_nonzero_tls.c` |
| `85b12d5c54ef83b5bec2dcd70554f06b44da5e749ad5aed5cbf72c58c5546089` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_oversized_tls.c` |
| `5ae5579eb1536bfbb8afeb6cdbc8d0903d3cda0ec061032bbbf8f05e9a90bf85` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_reloc_tls.c` |
| `c10fbb74b36db4b05586ca4abdb57b54195c3815263ef83e3bdaa3787c7d834c` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_tls_callback.c` |
| `ef15583412aad3701354be2d5fa82651cd5437360110f6eda75058695d6d558c` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_unknown_rt_client.c` |
| `359fe4792e693c23b9b7593126e1e0f4bc081e6c08bfcb0d12ca77b4a22a2c89` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_unknown_rt_dep.c` |

### 3.6 Remote Hygiene & Resource Telemetry

- Post-run `windows-dev` state: `MemFree = 5,407,384 kB` (`5,281 MiB`), `/c` `84 GiB` available (`59%` used), `/c/Users/russell/Lakeport/win-conformance/` empty, `/c/Users/russell/Lakeport/win-hmr-review-msvc` and `/c/Users/russell/Lakeport/win-hmr-review-soak` deleted. Protected toolchain (`windows-runtime-435-20261110-a`), remote COFF cache (`windows-runtime-435-cache`), and retained local receipts (`windows-conformance-20261122`, `windows-conformance`) untouched. Zero unrelated processes touched.

---

## 4. Explicit Non-Claims & Preserved Boundaries

- **Lean proofs do not prove C++/PE/TLS/OS code:** The 11 kernel-checked Lean 4.35.0 theorems (`WindowsConformanceProofAudit.lean`) prove pure application state-transition and HMR codec properties only. They do **not** formally prove `dev_hmr.inc`, PE64 parsing, TLS relocation checks, worker synchronization, `LoadLibraryExW`/`FreeLibrary`, Direct2D, DirectWrite, or UI Automation.
- **Session 0 vs interactive desktop:** All `windows-dev` runs executed via SSH in non-interactive Session `0` with D2D DC-target software fallback. Physical monitor DPI hot-plug, hardware DXGI swapchain presentation, physical CJK IME candidate windows, and Narrator/NVDA spoken usability remain unverified by Session 0 automation.
- **OS `user32` `EDIT` `TextPattern`:** Returns `S_OK` with `NULL` interface pointer in Session 0 (`UIA_EditControlTypeId` + `ValuePattern` verified).
- **Windows TSan:** Unavailable on MSVC (not run; MSVC `/fsanitize=address` passed).
- **`run_windows_config_refusals.py`:** `UNRUN` (requires a fresh source-built `examples/lakeport-chat` Windows `.exe` receipt); underlying host metadata/CLI refusal logic passed in `released_command_transaction_test.exe` (plain + ASan).
- **Process-wide `libInit_shared.dll` lifetime:** While retired compiled-Lean `.lpdev.dll` modules now genuinely unmap and delete (`pinned = 0`), `libInit_shared.dll` remains mapped for the dev host process lifetime; any process-global allocations retained inside Lean's shared runtime across hundreds of reloads are reclaimed only on dev host process exit.
- **Closure drift on `d6f3058b`:** `run11` verified against the exact source-bound 177-module closure (`b8f5dd65...`, `a0a4d327...`, `--closure-source-root t3-4a53839b`). Rebuilding a fresh closure for `d6f3058b`'s expanded SDK sources is outside this review's owned paths.
- **No push, PR, merge, deploy, or publish:** All work remains committed locally on `t3/windows-hmr-runtime-review`.

## 5. Parent integration review and remaining loader checks

The parent integrated `639f0fc9` into the audit branch as `64c031c4`, without
promoting it to `main`. All 18 owned source hashes in the inventory above match
the reviewed files. Parent inspection of the retained run11 log confirms the
141 conformance and 271 negative-check completion lines and the three successful
compiled-Lean unmap/delete records. Six lightweight synthetic provenance test
groups and shell syntax checks pass after integration. The old real-closure test
was excluded from that six-group run because its source-bound archived closure
does not match the new SDK; it is not counted as a passing current-closure test.

Two source-review limits remain in addition to current-SDK rebuild acceptance:

- The TLS callback allowance checks the observed MinGW image **shape** (two
  callbacks, eight zero template bytes, no zero-fill or scanned GS access). It
  does not bind callback function bytes to the pinned CRT implementation. The
  existing dynamic-constructor/callback negative fixtures therefore do not prove
  rejection of a different callback that fits the admitted shape. A stronger
  callback identity check and a matching-shape negative fixture are still needed
  before describing this as exact CRT-stub admission.
- Hashing an app-local runtime file before loading does not by itself establish
  the identity of an already-loaded same-name DLL, or eliminate file replacement
  between inspection and loading. Loaded dependency identity and file lifetime
  need explicit verification. This native development loader is not a sandbox
  for hostile DLL code; the current finite PE checks do not establish one.

The shared-runtime repair and executed component tests remain useful evidence
within those limits. These follow-ups must not be hidden by the conditional-pass
label or by the unchanged old SDK receipt.

---

## 6. Follow-up Repair of §5 Loader Identity Gaps & 221-SDK Acceptance (`t3/windows-hmr-loader-identity`)

Both §5 loader-identity objections were independently reproduced against unmodified `79bd36ad` (`before-repro.log`), repaired in `packages/lakeport-desktop/windows/dev_hmr.inc` (`sha256 = 51b8f4ed...`), and verified with permanent negative fixtures, fresh-process probes, and current 221-module SDK component acceptance (full receipts and trust boundaries in [`docs/implementation/windows-hmr-loader-identity-repair.md`](windows-hmr-loader-identity-repair.md)):

- **TLS callback identity:** Replaced shape-only admission with a toolchain-bound structural + masked-instruction & table classifier (`lpw_dev_verify_pinned_mingw_crt_tls_callbacks`) pinned to Lean 4.35.0 `libmingw32.a` (`tlssup.o` `__dyn_tls_init` / `__dyn_tls_dtor`, empty `[__xd_a, __xd_z)` `.CRT$XD*` table, `tlsthrd.o` `__mingw_TLScallback` + 4-entry switch table + `fninit;ret` `_fpreset`, with bounded `E9 rel32` thunk unwrapping and relocation checks). Both `neg_tls_callback_matching_shape.dll` and `neg_mingw_xd_ctor.dll` are now refused before `LoadLibraryExW` with zero callback execution.
- **Already-loaded dependency identity & inspect-to-load lock:** Added pre-checkpoint/pre-load `GetModuleHandleExW` + `K32EnumProcessModules` + backing-file SHA-256 + in-memory PE64 header/`.text`/`.buildid` verification for already-loaded `libInit_shared.dll`, plus `FILE_SHARE_READ`-only handle locking across inspection, `hmr_save`, and `LoadLibraryExW` with post-load `BY_HANDLE_FILE_INFORMATION` and PE header checks. Verified via fresh-process `win32_hmr_loader_identity_probe.exe` (`wrong-preloaded` `21/21` checks, `fresh-unicode-and-reuse` `17/17` checks) and Group E2 deterministic TOCTOU lock checks (`9/9` replace/rename/write/delete attempts blocked with `ERROR_ACCESS_DENIED`/`ERROR_SHARING_VIOLATION`).
- **Executed verification receipts (preserving `run11` and old 177-module cache `a0a4d327...` untouched):**
  - Core 177-module closure (`core-run4`, `run-20261123T031106Z-1545640.log`): `141` conformance + `21` wrong-preloaded + `17` fresh-Unicode-reuse + `291` negative acceptance + `11` std-3-axiom theorems.
  - MSVC `-W4` plain + `/fsanitize=address` + 120-swap soak (`msvc-asan.log`): **PASS**.
  - Current 221-module SDK component acceptance (`t3-4d640d7a@22be75c7`, `receipt.json` `7c1c9858...`, new remote COFF cache `/c/Users/russell/Lakeport/windows-runtime-435-cache-221-t3-ef57bd45`, `archive_sha256 = 329f2a9d...`, `221/221` AMD64 COFF members verified by unmodified `verify_windows_provenance.py` `4ad3898b...`, `sdk221-run1` `run-20261123T032238Z-1557502.log`): `141` conformance + `21` wrong-preloaded + `17` fresh-Unicode-reuse + `291` negative acceptance + `11` std-3-axiom theorems.
- **Preserved non-claims:** Not a universal x86-64 proof or hostile-DLL sandbox; OS loader, NTFS handle semantics, admitted native DLLs, and host glue remain part of the explicit trusted boundary; Session 0 only; remains local/unpromoted.

