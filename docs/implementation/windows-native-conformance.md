# Windows Native Host Conformance Execution, Repairs & Evidence Report

- **Date (UTC):** 2026-11-23
- **Branch & Commit Structure:** `t3/windows-runtime-conformance`
  - **Prepared review base:** `9e46a7d9` (containing audited `ff7f3381`, `2e9434b6`, `9e46a7d9`)
  - **Adopted external dependency commit (reported separately from owned Windows fixes):** `ba46f039` — clean cherry-pick of accepted shared-layout commit `a5a12da1b2dd36ff56d62d998e17e6d18dae19d3` (canonical `packages/lakeport-desktop/linux/layout_native.c` SHA-256 `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37`, preserving styled input validation-error flow without shrinking the CSS control box and excluding the error band from hit-testing).
  - **Owned Windows execution/repair commit:** strictly confined to `packages/lakeport-desktop/windows/**`, `packages/lakeport-desktop/tests/windows-compiled-conformance/**`, and `docs/implementation/windows-native-conformance.md`. Zero edits to shared canonical layout C (`layout_native.c`), CLI packagers, framework Lean modules, examples, other hosts, workflows, plugin `Windows.cpp`, proof-audit tools, or `/home/ubuntu/.t3/projects/lakeport/.lakeport/toolchain.json`.
- **Target Windows Environment:** `windows-dev` (T3 environment `261050c8-148c-493c-a247-46bb37c356e1`, authorized SSH alias `windows-dev`)
- **Execution Verdict:** **PASS across Gates 1, `GATE1_ERR`, 2, 3, 4 (Lean 4.35.0 kernel-check + strict `#print axioms` allowlist + compiled-Lean PE DLLs + Win32/D2D/UIA/HMR driver + `run_hmr_win_test.sh` + MSVC plain & `/fsanitize=address` paint and command-admission suites), and Gate 5**, subject to the explicit Session 0, compiled-Lean loader-pinning, `run_windows_config_refusals.py` (`UNRUN`), Windows TSan (`UNAVAILABLE`), and cache-managed non-final timing boundaries documented below.

---

## 1. Per-Gate Status Matrix (Strict Truth Boundary)

| Gate | Scope | Execution Status | Command / Authoritative Receipt & Exact Result |
| --- | --- | --- | --- |
| **Gate 1** | Real Win32 HWND + D2D DC-target Session 0 fallback + DirectWrite with compiled-Lean Gen-1 (`lakeport.h` + `lakeport_runtime.c`), unsupported native CSS diagnostics, enabled/disabled clicks, mounted native Win32 `EDIT` (`VK_TAB`, `VK_RETURN` -> `submitEnter`), Wire2 `FocusCommand`, `ES_READONLY` refusal, `ES_PASSWORD` masking & clipboard isolation, WIC PNG capture (`900x700`, `painted=25 culled=2`), synthetic `WM_IME_START/ENDCOMPOSITION`, single-line & multiline `ES_MULTILINE` `EM_SETSEL/EM_GETSEL`, `<native-view>` child HWND identity & ancestor scroll-clip region, own-window `WM_DPICHANGED` (`dpi=120 scale=1.25`) | **`PASS`** (Session 0 automated Win32/D2D) | Run 20 (`conformance-run-20-final.log`, receipt `/home/ubuntu/.cache/lakeport/tasks/windows-conformance/receipts/run-20261123T002501Z-1109249.log`, exit `0`): `PASS [ALL] windows_compiled_conformance checks=140 pid=20348 session=0`, `INFO [PNG] conformance_frame.png bytes=18967 sha256=aaab0b72a9ccc32b3781cdbe4c2b04f56fc766c2d7b6a4ab27bd9644d43a6456`. |
| **`GATE1_ERR`** | Shared-layout validation-error consumer alignment on Windows (`layout_native.c` `95d6ffed...` + `render_d2d.cpp` `4b1bcd26...`): show/clear error, `error_height == 0` baseline -> positive `error_height`, CSS control box height preserved (`total = field + error`), Win32 `EDIT` HWND height preserved, next sibling (`ro-input`) pushed down with zero overlap, `lp_styled_doc_hit_test` excludes error band, clicking error band does NOT focus `text-input`, clicking `ro-input` focuses it cleanly, `scroll-err-input` inside `.scroll-pane` clipped by ancestor scroll region and hidden (`WS_VISIBLE` cleared) when scrolled out of view, clearing error restores exact baseline height & sibling Y | **`PASS`** (live Windows native fixture; no cross-host claim) | Run 20 (`conformance-run-20-final.log`, exit `0`): all 24 `PASS [GATE1_ERR]` assertions passed against canonical `layout_native.c` (`95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37`) and aligned `render_d2d.cpp` (`4b1bcd269fa9ef913d66a65db8212870dd2672c0d128c14bf4a7e07ec7c90487`). |
| **Gate 2** | Real `WM_GETOBJECT(UiaRootObjectId)` + live COM `CoCreateInstance(CLSID_CUIAutomation)` + `IUIAutomation::ElementFromHandle` on own Win32 window and mounted child `EDIT` HWND (`btn-inc` `Invoke` `1->2`, `btn-disabled` `IsEnabled=FALSE` + `Invoke` refused, `secret-input` `IsPassword=TRUE` + non-leaking `Name` + empty `Value`, `ro-input` `Value.IsReadOnly=TRUE` + `SetValue` refused, `scroll-pane` `VerticallyScrollable=TRUE` + `SetScrollPercent(150%) == E_INVALIDARG` + `SetScrollPercent(50%)` ok, child `EDIT` OS `UIA_EditControlTypeId` + live `ValuePattern`) | **`PASS`** (Session 0 live COM UIA; OS `EDIT` `TextPattern` quirk logged) | Run 20 (`conformance-run-20-final.log`, exit `0`). Honestly logs `INFO [GATE2] OS user32 EDIT TextPattern probe: single_hr=0x0 single_tp=0000000000000000 multi_hr=0x0 multi_tp=0000000000000000` (OS `user32` `EDIT` exposes `UIA_EditControlTypeId` + `ValuePattern` in Session 0, not `TextPattern`). **Never claims Narrator/NVDA spoken usability or Apple AX transfer.** |
| **Gate 3** | One-PID two-generation compiled-Lean PE DLL HMR (`Gen1 +1`, `Gen2 +2`, `BadRestore`, plain-C `bad_abi_module.dll`) through `dev_watch.inc` / `dev_hmr.inc` / `module_loader.c` (`<native-view>` mounted refused, unmount allowed, active synthetic IME deferred, tampered SHA-256 refused, `bad_abi_module.dll` refused + `DeleteFileA` succeeded, compiled-Lean `BadRestore` refused preserving Gen1 `c=2`, `Gen1 -> Gen2` swap incremented reload `1->2` + preserved Lean state + remapped focus to new `text-input` NodeId, live Gen2 transition `+2` (`2->4`), stale Gen1 epoch refused `RejectX(kind=0, code=1)`, `Gen2 -> Gen1` rebound preserved `c=4` at `reload=3`) | **`PASS`** (Run 20 static-`libleanrt.a` baseline superseded by review repair `run11` with `libInit_shared.dll`, `pinned=0/16`) | Run 20 (`conformance-run-20-final.log`, exit `0`, PID `20348`) recorded static-`libleanrt.a` + `libc++.a` FLS pinning (`pinned=1/16..4/16`). **Factual review correction (`docs/implementation/windows-hmr-runtime-review.md`, `run11`, `checks=141` + `271` negative acceptance):** static `libleanrt.a` was proven unsafe (83 local-exec `gs:[58h][0]` sites + 2 `.tls$` relocations) and replaced for `--dev-module` builds with the pinned Lean 4.35.0 shared runtime `libInit_shared.dll` (`da779e21...`); all Gate 3 compiled-Lean retirements (`BadRestore`, `Gen1`, `Gen2`) and 20 consecutive compiled-Lean swaps now genuinely unmap and delete (`unmapped=1 deleted=1 pinned=0/16`) with pre-`LoadLibraryExW` PE64/TLS/import/fingerprint guards and bounded worker waits. |
| **Gate 4 (Lean kernel-check + `#print axioms`)** | Real Windows `lean.exe` 4.35.0 compilation & kernel checking of `WindowsConformanceShared.lean`, `WindowsConformanceGen1.lean`, `WindowsConformanceGen2.lean`, `WindowsConformanceBadRestore.lean`, and `WindowsConformanceProofAudit.lean` + local strict allowlist verification | **`PASS`** | Run 20 (`conformance-run-20-final.log`, exit `0`): `PASS axiom-audit: theorems=11 allowed_axioms=['Classical.choice', 'Quot.sound', 'propext']`. All 11 theorems compiled & kernel-checked by `lean.exe` 4.35.0 (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) with zero `sorryAx`, `ofReduceBool`, `trustCompiler`, or custom axioms. |
| **Gate 4 (Existing Windows HMR compile + 120-swap soak)** | `packages/lakeport-desktop/windows/run_hmr_win_test.sh`: MSVC compilation of `lakeport_windows_host.cpp` in both production and `LP_NATIVE_DEV=1` modes + 120-swap C PE DLL `FreeLibrary` + `DeleteFile` soak test | **`PASS`** | `/home/ubuntu/.cache/lakeport/tasks/windows-conformance-20261122/hmr-win-test-final.log` (exit `0`): `PASS windows lakeport_windows_host.cpp production compile`, `PASS windows lakeport_windows_host.cpp LP_NATIVE_DEV=1 HMR compile`, `PASS windows-hmr-soak: swaps=120 deleted_all_dlls=true ws@20=4816KB ws@120=4828KB`. |
| **Gate 4 (Remote MSVC plain + `/fsanitize=address`)** | `run_frame_motion_paint_test.sh` (`frame_motion_paint_test.exe` plain + ASan) and `run_command_admission_native_test.sh` (`-W4`, 4 executables: `owning_frame_dwrite_test.exe`, `owning_host_frame_test.exe`, `released_command_transaction_test.exe`, `plugin_instances_test.exe`, plain + ASan) | **`PASS`** (ASan passed; Windows TSan `UNAVAILABLE`) | `msvc-paint-final/paint-{plain,asan}.log` (exit `0`) & `msvc-admission/msvc-{plain,asan}.log` (exit `0`): all 5 native Windows test executables compiled & passed under both plain and `-fsanitize=address -Zi -MD` with zero ASan violations. Windows ThreadSanitizer is unavailable (not shipped by MSVC on Windows). |
| **Gate 4 (`run_windows_config_refusals.py`)** | Production `lakeport-chat.exe` CLI & malformed `lakeport-app.json` startup refusals | **`UNRUN`** (no fresh `lakeport-chat.exe` receipt) | Requires a fresh source-built `examples/lakeport-chat` Windows `.exe` receipt via `lakeport prepare-native` (non-owned example app; not built in this worktree). The exact underlying host `parse_app_metadata()` / CLI ownership & refusal logic in `host_cli_headless.inc` was compiled & passed under MSVC plain + ASan in `released_command_transaction_test.exe` (`PASS strict exact Windows metadata and action ownership, Unicode, duplicates, NUL keys, numeric bounds`). |
| **Gate 4 (Local non-compiler & provenance canaries)** | `bash -n`, `py_compile`, `test_windows_provenance.py` (7 test suites including real GNU `ar` + ELF `crt1.o`, Wasm, LLVM bitcode, Mach-O, wrong COFF machine, mixed, corrupt, unbound-report negative canaries, and external inspector parser tests) | **`PASS`** | `PYTHONDONTWRITEBYTECODE=1 python3 packages/lakeport-desktop/tests/windows-compiled-conformance/test_windows_provenance.py -v` -> exit `0` (`Ran 7 tests in 1.758s — OK`). |
| **Gate 5** | Full provenance bindings, `windows-dev` RAM cleanup receipt, remote scratch cleanup, cache-managed window note, dependency separation, truthful non-claims | **`PASS`** | Documented below; all owned remote scratch directories removed while preserving the valid rebuilt 177-module Windows COFF cache (`MemFree = 5,570,160 kB` post-cleanup). |

---

## 2. Observed Environment, `windows-dev` Memory Unblock & Cache-Managed Window Telemetry

### 2.1 `windows-dev` RAM Unblock & Cleanup Receipt
- **OS / Hardware:** `MINGW64_NT-10.0-26300 windows-dev 3.6.10-5a1665c8.x86_64`, 2-vCPU `Intel(R) Xeon(R) E-2388G CPU @ 3.20GHz`, `8,172 MiB` RAM (`MemTotal: 8368536 kB`).
- **Session (`qwinsta`):** SSH executes in non-interactive Session `0` (`>services`, `Disc`); `console` is Session `1` (`Conn`).
- **Root Cause & Surgical Cleanup (`/home/ubuntu/.cache/lakeport/tasks/windows-conformance-20261122/windows-cleanup-receipt.json`):**
  - **Before (`2026-11-22T22:45:05Z`):** `MemFree = 661,824 kB` (`646 MiB < 3,072 MiB` safety floor), `total_procs = 804`, with `510` processes (`170` dead-parent process trees) matching the read-only T3 resource-probe command line (`cmd_sha256 = ee2e6a7cf8f5e2bef4b91b8635c19f2a48e9fd9ed4d6f395f0a8941c01ba1311`).
  - **Action:** Stopped only the `170` dead-parent abandoned read-only T3 probe trees (`510` processes; `mismatch = 0`), preserving every active service/daemon (`sshd.exe` PIDs `3664/14956/35308`, `t3.exe` PID `4632`, `t3-resource-monitor.exe` PID `4596`, `Runner.Listener.exe` PID `2104`, startup `powershell.exe` PID `2904`).
  - **After (`2026-11-22T22:47:55Z`):** `MemFree = 5,882,596 kB` (`5,745 MiB`), `total_procs = 134`.
  - **Pre-launch guards enforced before every single remote compiler:** `MemFree` verified `>= 3,072 MiB` before every run (`5,486 MiB` Run 19, `5,494 MiB` HMR soak, `5,490 MiB` MSVC paint plain+ASan, `5,514 MiB` MSVC admission plain+ASan, `5,475 MiB` Run 20), `--jobs 1`, one remote compiler at a time.
  - **Post-cleanup state (`2026-11-23T00:27:15Z`):** `MemFree = 5,570,160 kB` (`5,440 MiB`), `/c` disk `84 GiB` available (`59%` used), all owned remote scratch (`~/win-hmr.tar.gz`, `~/run_hmr_win_test.sh`, `~/lakeport-hmr-verify`, `/c/Users/russell/.cache/lakeport/tasks/windows-conformance-asan-paint`, `/c/Users/russell/.cache/lakeport/tasks/windows-conformance-asan-admission`, `/c/Users/russell/Lakeport/win-conformance/run-*`) cleanly removed while preserving the valid rebuilt `/c/Users/russell/Lakeport/windows-runtime-435-cache`.

### 2.2 Local Host Cache-Managed Window Note (Non-Final Timings)
- On the Linux orchestrator host, a root 8G bounded `memory.reclaim` at `22:54:20` restored local cgroup headroom (`12.98 -> 21 GiB`; file reclaimed `7.14 GiB`, anon `0.82 GiB`, swap `+0.89 GiB`, limits and OOM count `11` unchanged).
- All execution timings recorded in this cache-managed window are **non-final** (not benchmark numbers). Local `16 GiB` and remote `3,072 MiB` pre-launch guards remained enforced throughout.

---

## 3. Provenance, Object-Format Inspection & Trust-Boundary Fixes

### 3.1 Parent Review Finding Resolved (`verify_windows_provenance.py` & `run_windows_compiled_conformance.sh`)
- **Finding:** Prior `verify_windows_provenance.py` checked `clang_target` only from `manifest.json` and only checked the `ar` container magic `!<arch>\n`, archive hash/size, and member names — NOT actual per-member COFF headers or machine type. A root canary (`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/windows-object-format-canary.json`, archive `5ade59e4...`, ELF magic `7f454c46`) demonstrated that a real GNU `ar` archive of ELF `crt1.o` objects passed with `status=CURRENT` and falsely claimed `x86_64-w64-windows-gnu` and `"COFF ar magic"`.
- **Trust Boundary & Wording Fix:**
  - The `ar` container magic `!<arch>\n` (`213c617263683e0a`) is a generic archive container header shared by ELF, COFF, and Wasm archives; it does **NOT** prove COFF format, compiler execution, or object target architecture by itself.
  - Likewise, an archive container SHA-256 alone does **NOT** prove compiler execution or object target without inspecting the actual member object headers and binding the inspection report to both the archive SHA-256 and the inspector binary SHA-256.
- **Code Implementation (`verify_windows_provenance.py` `4ad3898b2fb4c58ecb37901aa744d5368be182c4dfd7b68cb3ebc550386543c2`):**
  - Added `inspect_ar_archive()` / `inspect-archive` subcommand that parses the real `ar` container (supporting GNU `/` and `//` long-name tables, BSD `#1/<len>` extended names, and symbol tables `/` / `//` / `__.SYMDEF`), extracts every object member's raw payload, and inspects its actual binary header:
    - Accepts standard COFF (`Machine == 0x8664` AMD64, valid section count) and Windows COFF bigobj (`Sig1 == 0x0000`, `Sig2 == 0xFFFF`, `Version >= 2`, `Machine == 0x8664`, `ANON_OBJECT_HEADER_BIGOBJ` UUID `d1baa1c7-baee-4ba9-af20-faf66aa4dcb8`).
    - Explicitly rejects ELF (`\x7fELF`), WebAssembly (`\x00asm`), LLVM bitcode (`BC\xc0\xde` / `0x0b17c0de`), Mach-O, wrong COFF machine (`0x014c` i386, `0xaa64` ARM64, etc.), mixed COFF+non-COFF archives, truncated/corrupt members, and unexpected/missing members.
  - Binds every `lakeport.archive-member-inspection/1` report to `archive_sha256`, `archive_bytes`, `inspector_binary`, and `inspector_sha256`; `verify-remote-cache` rejects any missing, unbound, or mismatched inspection report.
  - `run_windows_compiled_conformance.sh` fetches the actual remote `libComponentEntry2Closure.a` bytes to local disk-backed staging and runs `verify_windows_provenance.py inspect-archive` before trusting the cache.
- **Negative & Positive Canaries Verified (`test_windows_provenance.py`, `Ran 7 tests in 1.758s — OK`):**
  - Real GNU `ar` archive built from actual host ELF `crt1.o` files named as expected closure members with matching manifest hash/size/`clang_target`: **rejected** (`ELF`).
  - Wasm, LLVM bitcode (raw + wrapper), Mach-O, COFF ARM64 (`0xaa64`), COFF i386 (`0x014c`), mixed COFF+ELF, truncated/corrupt COFF, and unbound inspection reports (wrong archive SHA-256 or wrong inspector SHA-256): **all rejected**.
  - Valid COFF AMD64 + COFF bigobj AMD64 + external `llvm-readobj`/`llvm-objdump` parser fixtures: **accepted**.

### 3.2 Rebuilt 177-Module Local Closure & Windows COFF Archive Provenance
- **Canonical shared sources & pins:**
  - `packages/lakeport-desktop/linux/layout_native.c`: `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` (from accepted dependency commit `ba46f039` / `a5a12da1b2dd36ff56d62d998e17e6d18dae19d3`)
  - `packages/lakeport-web/host/lakeport.h`: `7023e1f4c029a47f6c6cd6ad5c175d32d843b80575e81db0a15c072bec75944a`
  - `packages/lakeport-web/host/lakeport_runtime.c`: `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53`
- **Local closure receipts:**
  - Owned rebuilt emitted-C closure: `/home/ubuntu/.cache/lakeport/tasks/windows-conformance-20261122/closure/receipt.json` (`receipt_sha256 = b8f5dd65848c3050e87934ca99d15b99ab8789c63d1d0bca57489e1c9f7b8e96`, `modules = 177`, `olean_checked = 177`, `emitted_c_on_disk = 177`, `tools_checked = 53`, `upstream_oleans_checked = 6882`; 177/177 emitted-C and `.olean` digests match `integration-validation-20261122/closure/receipt.json` `d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`).
- **Rebuilt remote Windows COFF cache (`/c/Users/russell/Lakeport/windows-runtime-435-cache`, built sequentially via `build_windows_runtime.sh --jobs 1`):**
  - `status`: `CURRENT`
  - `modules`: `177`
  - `cache_key`: `2f35beb32df0bd8932951671dc0a4c398e75278c001ba082d27496e0ef213962`
  - `libComponentEntry2Closure.a`: `11,965,232` bytes, `sha256 = a0a4d327a70d2d27167a63f33418682cf1363e60485fbc9a3f9f20b41cd8b3e7`
  - **Actual member inspection:** `formats = {'COFF': 177}` (all 177 members verified COFF AMD64 `0x8664`), `inspector = verify_windows_provenance.py`, `inspector_sha256 = 4ad3898b2fb4c58ecb37901aa744d5368be182c4dfd7b68cb3ebc550386543c2`, `target = x86_64-w64-windows-gnu`, `leanc_equivalence = identical`.
  - **Windows toolchain (`/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows`):** Lean `4.35.0` (`x86_64-w64-windows-gnu`, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Release), Clang `23.1.0` (`x86_64-w64-windows-gnu`).

---

## 4. Real Host, Toolchain & Consumer-Alignment Bugs Discovered & Fixed During Live Execution

1. **Shared-Layout Validation-Error Windows Consumer Alignment (`packages/lakeport-desktop/windows/render_d2d.cpp`):**
   - Adopted canonical shared layout `layout_native.c` (`95d6ffed...`) via separate dependency commit `ba46f039`.
   - Aligned Windows D2D validation-error rendering in `render_d2d.cpp`: `es->font_weight = 400` (was `500`), guarded base font size fallback, and bounded error text box height to `fmaxf_(0.0f, n->error_height - 3.0f)` at `y = box_h + 3.0f`.
   - Added live Windows `GATE1_ERR` conformance gate (`WindowsConformanceShared.lean`, `generate_conformance_lpcss.py`, `win32_conformance_driver.cpp`) exercising show/clear, non-shrinking CSS & Win32 `EDIT` height, zero sibling overlap, error-band hit-test exclusion, next-sibling focus, and scroll-pane clip/off-screen hide — all 24 assertions passed in Run 20.
2. **Session 0 `IsWindowVisible()` Quirk & `host_native_inputs.inc` Bug (`packages/lakeport-desktop/windows/host/host_native_inputs.inc`):**
   - In non-interactive Windows Session 0, Win32 `IsWindowVisible(hwnd)` returns `FALSE` even when both `app->hwnd` and child `EDIT` have `WS_VISIBLE` set (because the Session 0 desktop lacks `WS_VISIBLE`).
   - `host_native_inputs.inc` guarded hiding scrolled-out edits, focusing edits, and collecting D2D skip-rects on `IsWindowVisible(slot->hwnd)`, causing scrolled-out `EDIT` HWNDs to stay `WS_VISIBLE` and breaking focus in Session 0 / hidden-parent hosts. Fixed via `lpw_hwnd_has_visible_style(HWND)` checking `(GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_VISIBLE) != 0`.
3. **Lean 4.35.0 `libleanrt.a` `-ftls-model=local-exec` Cross-DLL TLS Slot-0 Collision (`packages/lakeport-desktop/windows/dev_hmr.inc`):**
   - Machine-verified via VEH crash capture + disassembly on pinned `libleanrt.a` (`sha256 = 4551b948...`): `libleanrt.a` contains `0xB8` bytes of `.tls$` (`lean_g_tls`, `lean::g_finalizers`, `lean::g_post_finalizers`, `lean::g_finalizing`) compiled with `-ftls-model=local-exec` (**83** `gs:[58h][0]` sites, **0** `_tls_index` references) **and 2 `.tls$` base relocations** (`_ZL18__mi_thread_locals -> &mi_thread_locals_empty`, `lean_g_tls+8 -> &_mi_theap_empty`).
   - Running two static-`libleanrt.a` PE DLLs (`gen1` + `bad_restore`) on the same OS thread corrupted `TEB->ThreadLocalStoragePointer[0]`, crashing `gen1_initial.lpdev.dll+0x234cd` reading `NULL + 0x90` (`0xC0000005`).
   - **Review correction (`docs/implementation/windows-hmr-runtime-review.md`):** The initial `4 KiB` host slot-0 reserve workaround in `4e4c2e4a` (where `lpw_dev_tls_slot0_reserve[4096]` landed at offset `0x10`, not `0x00`) left relocated `.tls$` pointers `NULL` and was proven unsafe for general ABI5 DLLs. Windows `--dev-module` `.lpdev.dll` builds were switched to the exact same pinned Lean 4.35.0 toolchain's official shared runtime `bin/libInit_shared.dll` (`da779e21...`, 85/85 `_tls_index` sites, 0 local-exec) + `lib/lean/libInit_shared.dll.a` (`78651053...`), and `dev_hmr.inc` now enforces pre-`LoadLibraryExW` PE64/TLS/import/fingerprint/host-layout inspection (refusing local-exec `gs:[58h][0]`, `.tls` relocations, nonzero templates, oversized TLS, unsupported callbacks, direct `FlsAlloc`, and unknown runtime DLLs) alongside hardened bounded-wait alternating workers.
4. **Compiled-Lean Static `libleanrt.a` + `libc++.a` Windows Loader Pinning After `FreeLibrary` (`packages/lakeport-desktop/windows/dev_hmr.inc`, `build_windows_app.sh`, `stage_msvc_runtime.sh`):**
   - Plain-C `bad_abi_module.dll` (Gate 3) and all 120 C DLL swaps (`run_hmr_win_test.sh`) unmap and release their file locks immediately on `FreeLibrary` (`DeleteFileA` succeeds, `GetModuleHandle == NULL`).
   - In Run 20 (`4e4c2e4a`), static `libleanrt.a` + `libc++.a` (`FlsAlloc` without `FlsFree` on DLL detach) unconditionally pinned retired compiled-Lean DLLs after `FreeLibrary` (`DeleteFile` failed with `ERROR_ACCESS_DENIED`).
   - **Review correction (`docs/implementation/windows-hmr-runtime-review.md`, `run11`):** Switching `--dev-module` `.lpdev.dll` builds to pinned `libInit_shared.dll` eliminated per-DLL static `libc++.a` `FlsAlloc` pinning: all Gate 3 compiled-Lean retirements (`BadRestore`, `Gen1`, `Gen2`) and 20 consecutive compiled-Lean swaps across Unicode/spaces/mixed paths now unmap and delete immediately (`pinned = 0`). `dev_hmr.inc` retains canonicalized address+path pin accounting and the fail-closed `LPW_DEV_MAX_PINNED_GENERATIONS (16)` pre-check (verified via forced-pin and hanging-worker negative tests in `win32_hmr_negative_acceptance.exe`).
5. **DirectWrite Long Font-Family Token Truncation (`packages/lakeport-desktop/windows/text_dwrite.cpp`):**
   - Caught live by MSVC `owning_frame_dwrite_test.exe` (`Assertion failed: fi.private_font, line 39`): `dw_resolve_face_for_cp()` and `resolve_font_impl()` used fixed `char tok_buf[160]` buffers, silently truncating the 200-byte private font stem.
   - Fixed to dynamically allocate `std::vector<char>(strlen(css) + 1, '\0')`; `owning_frame_dwrite_test.exe` then passed in both plain and `/fsanitize=address` modes.
6. **MSVC ASan Test Harness Staging & Link Fixes (`run_frame_motion_paint_test.sh`, `run_command_admission_native_test.sh`, `command_admission_msvc.sh`, `owning_host_frame_test.cpp`, `released_command_transaction_test.cpp`):**
   - Added missing `packages/lakeport-desktop/windows/*.inc`, `packages/lakeport-desktop/windows/host/*`, and `packages/lakeport-host/native/dev/*.h` to remote staging lists, added `LAKEPORT_CLI` fallback to `PATH`, added `gdi32.lib` for `lpw_apply_child_hwnd_clip`, and bound `LAKEPORT_HOST_NO_BUILTIN_RUNTIME` / `test_runtime_api` in the two no-runtime unit tests.

---

## 5. Kernel-Checked Lean 4.35.0 Theorems & Exact `#print axioms` Output

Executed on `windows-dev` by `lean.exe` `4.35.0` (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`) during Run 20 and audited locally by `verify_windows_provenance.py verify-axiom-audit` (allowlist `{propext, Classical.choice, Quot.sound}` only):

```text
'WindowsConformance.inc_adds_delta' depends on axioms: [propext]
'WindowsConformance.disabled_noop_preserves_state' does not depend on any axioms
'WindowsConformance.submit_enter_increments' depends on axioms: [propext]
'WindowsConformance.readonly_edit_preserves_state' does not depend on any axioms
'WindowsConformance.text_edit_preserves_secret_and_readonly' depends on axioms: [propext]
'WindowsConformance.secret_edit_isolates_plaintext_fields' depends on axioms: [propext]
'WindowsConformance.banner_independent_of_secret' depends on axioms: [propext]
'WindowsConformance.toggle_native_view_involutive' depends on axioms: [propext]
'WindowsConformance.decodeState_encodeState' depends on axioms: [propext, Classical.choice, Quot.sound]
'WindowsConformance.decodeState_rejects_empty' depends on axioms: [propext, Classical.choice, Quot.sound]
'WindowsConformance.decodeState_rejects_bad_magic' depends on axioms: [propext, Classical.choice, Quot.sound]
```

Result: `PASS axiom-audit: theorems=11 allowed_axioms=['Classical.choice', 'Quot.sound', 'propext']`.

---

## 6. Executed Commands, Binaries & Artifact SHA-256 Inventory

### 6.1 Authoritative Run 20 Compiled Artifacts & Receipts
- **Run 20 log:** `/home/ubuntu/.cache/lakeport/tasks/windows-conformance-20261122/conformance-run-20-final.log`
- **Run 20 receipt bundle:** `/home/ubuntu/.cache/lakeport/tasks/windows-conformance/receipts/run-20261123T002501Z-1109249.{log,local-provenance.json,remote-probe.json,member-inspection.json,axioms-audit.txt}`
- **Compiled `.lpcss` v1 bundle:** `bytes = 1721`, `rules = 14`, `strings = 74`, `probes = 2`, `sha256 = b5f3f1d0cbf2aebe3d4625440988df4f990bce83b0bf5d2544129126771fa66a`
- **Compiled-Lean PE DLLs (single-export `lp_dev_module_api` verified via `llvm-readobj --coff-exports`):**
  - `gen1.lpdev.dll`: `6,270,976` bytes, `sha256 = 159e7ba0fbcc0fedebe34a0bdb9f819beae1d3e188ba51f2dc9c92ab3e4c5473`
  - `gen2.lpdev.dll`: `6,270,976` bytes, `sha256 = e68055bb4428c594aecc59063be30fc10df51f822381806e559465fc4dc53f7f`
  - `bad_restore.lpdev.dll`: `6,264,320` bytes, `sha256 = da4e8452cd2b63e514ed7187120988344619f71d65062c5ccae3e66a69d30f68`
- **Host conformance driver (`win32_conformance_driver.exe`):** `3,227,136` bytes, `sha256 = 332873fe47a7322998ac5e5be883c25e331842866580d4c8315c3ce93178f814`
- **Rendered WIC PNG (`conformance_frame.png`):** `18,967` bytes, `sha256 = aaab0b72a9ccc32b3781cdbe4c2b04f56fc766c2d7b6a4ab27bd9644d43a6456`

### 6.2 MSVC Plain & `/fsanitize=address` Executables Verified on `windows-dev`
- **Paint suite (`msvc-paint-final`, exit `0` both modes):**
  - `frame_motion_paint_test.exe` (plain): `7df836f13ac63ff55128170006ab676bddc2603cd6841ae5341d4e52bd4a7acd`
  - `frame_motion_paint_test.exe` (ASan): `79785a5de4a34934b8a87e22309a1d0d8cdda2a78a3998bdb92ff82f5dfbab20`
- **Command-admission suite (`msvc-admission`, `-W4`, exit `0` both modes):**
  - `owning_frame_dwrite_test.exe`: plain `eaf27dd9a33511f78950e40f0d913e14bb6982b88a1c15c181065e179c1f5e83`, ASan `4189cdc65453550efb2fe3393e2009097be0e61ee3b8845e890bb01e8689f0f7`
  - `owning_host_frame_test.exe`: plain `bcf1ac64e4fe0c934572896cdd58fbafd89f7e1cb1f761e17704f8fc4242f794`, ASan `0a3daa79b8a59fc1c37904816bff19d12b8beaec5783745b8a7caeb64b90bf73`
  - `released_command_transaction_test.exe`: plain `50240d256b8e560ad8820f16a8817ebba86047b3d76536f5b96573a9341c6660`, ASan `013301d9def74c7524eb0ec64fee1e05ab59457a23fc228319f54c5e80cda61c`
  - `plugin_instances_test.exe`: plain `637a3f563aeb96c2ce4b60409c96ef1708a817832f328930df5f3759fd0bc4a1`, ASan `4bd67f092220f20cde01376d3e3ef70a3bcca263727f7119ff977e686083c321`

### 6.3 Final Source File SHA-256 Inventory (Bound to Run 20)

| SHA-256 | File | Ownership |
| --- | --- | --- |
| `95d6ffed1ed55edc75760a662abddbf55dd60ca79cd194b2f967fb917ee65f37` | `packages/lakeport-desktop/linux/layout_native.c` | Dependency commit `ba46f039` (`a5a12da1...`) |
| `7023e1f4c029a47f6c6cd6ad5c175d32d843b80575e81db0a15c072bec75944a` | `packages/lakeport-web/host/lakeport.h` | Shared ABI5 pin (unmodified) |
| `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53` | `packages/lakeport-web/host/lakeport_runtime.c` | Shared ABI5 pin (unmodified) |
| `693df2fce53155efdfa39665cb4e5962468efa7ce487905cf06111d9c8d4dda9` | `packages/lakeport-desktop/windows/host/host_state.h` | Owned |
| `f6d0d4460283d69538064c466ae67a06dfb699253430eca53ef3bfbca38d6499` | `packages/lakeport-desktop/windows/lakeport_windows_host.cpp` | Owned |
| `4e3c2a16b1cd97c2d58ab9032df63b48624b977c0142188cb00d2821d3ad5cdf` | `packages/lakeport-desktop/windows/host/host_native_inputs.inc` | Owned |
| `9805c473007c2568a64c8df73d5164e460a10edef5a6e162d357370daf6166dc` | `packages/lakeport-desktop/windows/host/host_events.inc` | Owned |
| `4b1bcd269fa9ef913d66a65db8212870dd2672c0d128c14bf4a7e07ec7c90487` | `packages/lakeport-desktop/windows/render_d2d.cpp` | Owned |
| `ecb4065c941d1d95ad489565e049f50394bfa138ce5bda869059f1580a47098e` | `packages/lakeport-desktop/windows/text_dwrite.cpp` | Owned |
| `43b7031b83f02a7c21eabd2eb526f2d9804956b81294e2900fbf05809e73c4b3` | `packages/lakeport-desktop/windows/host/host_uia.inc` | Owned |
| `8ccdffa32cd55691fccb3c66377318b38ca7bf5384eca638d0429a17633836a8` | `packages/lakeport-desktop/windows/host/host_frame_pipeline.inc` | Owned |
| `7e04fded6d54cff678d4c91b72d15d410bcda771e20dec57deb185959d95735a` | `packages/lakeport-desktop/windows/dev_hmr.inc` | Owned |
| `71266d012ae6ef243d05f986b0bdf8c4639312f5d3da7bcfb1b261dd19b90f2c` | `packages/lakeport-desktop/windows/build_windows_app.sh` | Owned |
| `ec130509aaeb054d86aa314bf5dec92d2cb31856f7dc466002479ec077587f5a` | `packages/lakeport-desktop/windows/build_windows_runtime.sh` | Owned |
| `48d9847e41b758bb142096c850f76344d793aaee5e41a99c0b80daf154388b8e` | `packages/lakeport-desktop/windows/command_admission_msvc.sh` | Owned |
| `50f1625f42f7d82a492a73ba07d14cf4e86a63c858b5c7b963003edbd7f6a4de` | `packages/lakeport-desktop/windows/run_command_admission_native_test.sh` | Owned |
| `3d8a1d7f91b924b92607cea44cef796dcca6ceb8d022b892489ecf7ba04e3002` | `packages/lakeport-desktop/windows/run_frame_motion_paint_test.sh` | Owned |
| `3b69aad28f2940bc694150738a307f41e861ec02adc13f0b736198df189d50b1` | `packages/lakeport-desktop/windows/owning_host_frame_test.cpp` | Owned |
| `2da47cf28a058101e54dcdef1fde696a25cf981b22db4116167974999f3b373e` | `packages/lakeport-desktop/windows/released_command_transaction_test.cpp` | Owned |
| `d9ace53161a01bb32f018b1fb028c90f29c58bcda7ffec64faabcc937b63a88a` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceShared.lean` | Owned |
| `2d337d8a4f2cad0091c3a8a38615f69b9b822cb2f1251b9b0d47498f19bb3c7d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceProofAudit.lean` | Owned |
| `b0e98b23d7046fcc06fdad29cdbb91819d12054afc6e69d301e046e429a93b1f` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen1.lean` | Owned |
| `b2c8169fe479b44c9ae1cbebd5ed6a8cf00fea096be25bb88e437deb187c4984` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen2.lean` | Owned |
| `41d641f631075a694bf3cb59ad43982dc66da649c4ee0e31799fe71e93261d8e` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceBadRestore.lean` | Owned |
| `d8470c5691fe097bee5ae06cc0a9984b5e19ac2b1642a925875f9d717dc2f64d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/styles/generate_conformance_lpcss.py` | Owned |
| `ff6d357acfa284275e35a30291949a5ab7213fe8e5988b136e36c65466f56e26` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/bad_abi_module.c` | Owned |
| `da496f3e01ab00627eabc363c80b021c014a70e199be485dd0b7cd0d850f03b1` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp` | Owned |
| `9140c43fc626f09b7d2941b31c56009a34a62280bd1b76fa92655a62412b91ae` | `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` | Owned |
| `4ad3898b2fb4c58ecb37901aa744d5368be182c4dfd7b68cb3ebc550386543c2` | `packages/lakeport-desktop/tests/windows-compiled-conformance/verify_windows_provenance.py` | Owned |
| `94ca255bbde1c48e896f25e5837e40c826de0823778d0e284968c264b04f0663` | `packages/lakeport-desktop/tests/windows-compiled-conformance/test_windows_provenance.py` | Owned |

---

## 7. Explicit Non-Claims & Scope Boundaries

- **Session 0 vs interactive desktop:** All automated `windows-dev` runs executed via SSH in Session `0` (`services`) using software D2D DC-target fallback. Physical monitor hot-plug DPI switching, physical hardware DXGI swapchain presentation, physical CJK IME candidate windows, and Narrator/NVDA spoken usability remain outside automated Session 0 evidence.
- **OS `user32` `EDIT` `TextPattern`:** In Session 0, `IUIAutomation::ElementFromHandle` on mounted Win32 `EDIT` child HWNDs verified `UIA_EditControlTypeId` and live `ValuePattern`, while `GetCurrentPatternAs(UIA_TextPatternId)` returned `S_OK` with `NULL` interface pointer on both single-line and multiline `EDIT`.
- **Compiled-Lean Windows HMR loader pinning & shared runtime boundary:** Run 20 (`4e4c2e4a`) used static `libleanrt.a` + `libc++.a` (`FlsAlloc`), which pinned retired compiled-Lean DLLs after `FreeLibrary`. In the subsequent independent review repair (`docs/implementation/windows-hmr-runtime-review.md`, `run11`), `--dev-module` builds were switched to the pinned Lean 4.35.0 shared runtime `libInit_shared.dll` (`da779e21...`): retired compiled-Lean `.lpdev.dll` modules now genuinely unmap and unlock (`pinned = 0`), while `libInit_shared.dll` itself remains loaded for the dev host process lifetime and `dev_hmr.inc` enforces pre-`LoadLibraryExW` PE64/TLS/import/fingerprint guards plus canonicalized pin accounting and a fail-closed `16`-generation cap.
- **Windows TSan:** Unavailable on Windows MSVC (not run).
- **`run_windows_config_refusals.py`:** Explicitly `UNRUN` (requires a fresh source-built `examples/lakeport-chat` Windows `.exe` receipt); underlying host metadata/CLI parser refusals passed under MSVC plain + ASan in `released_command_transaction_test.exe`.
- **No cross-host transfer claims:** Windows `GATE1_ERR` validates the Windows host consumer of canonical `layout_native.c` (`95d6ffed...`) only — never claims Apple or Android live visual conformance.
- **No promotion / push / PR:** All commits remain local on `t3/windows-runtime-conformance`.

The later [configuration-refusal controller hardening](windows-config-refusal-runner-hardening.md) passes six Linux controlled-fixture groups. Actual fresh-chat Windows refusal execution remains UNRUN; it does not extend the native results above.
