# Windows Native Host Conformance Review, Repairs & Evidence Report

- **Date (UTC):** 2026-11-22
- **Review Branch / Base Revision:** `t3/review-windows-conformance` on base `15a22d6f` (cherry-picked only `0968f6e3` -> `b49e1c26` and `689b06b6` -> `019ed882` from `t3/windows-lean-conformance`, plus independent review repairs)
- **Independent Review Disposition:**
  - **Original uncompiled commits (`0968f6e3`, `689b06b6`):** **REJECTED** for promotion (7 hard compile/staging errors, runtime/UIA/security/HMR bugs, manifest-only cache verification, premature "11 machine-checked" claim, and unproven external-process causation).
  - **Repaired review branch (`t3/review-windows-conformance`):** **REPAIRED, KEPT UNPROMOTED — ALL WINDOWS COMPILE, LEAN KERNEL-CHECK & RUNTIME GATES REMAIN EXPLICITLY `UNRUN`**.
- **Target Windows Environment:** `windows-dev` (T3 environment `261050c8-148c-493c-a247-46bb37c356e1`, authorized SSH alias `windows-dev`)
- **Strict Ownership Scope:** `packages/lakeport-desktop/windows/**`, `packages/lakeport-desktop/tests/windows-compiled-conformance/**`, and `docs/implementation/windows-native-conformance.md` ONLY. Zero edits to shared canonical layout C (`layout_native.c`), CLI packagers, benchmarks, proof-audit scripts, Android, Apple, or other host files.

---

## 1. Per-Gate Status Matrix (Strict Truth Boundary: Authoring vs Executed vs `UNRUN`)

| Gate | Scope | Execution Status | Basis, Evidence & Exact Blocker |
| --- | --- | --- | --- |
| **Gate 1** | Real Win32/D2D/DirectWrite window boot with compiled-Lean Gen-1 (`lakeport.h` + `lakeport_runtime.c`), enabled/disabled click, Tab/Enter/FocusCommand, `readOnly`, password isolation, multiline/selection/caret, synthetic `WM_IME_*`, resize/own-window DPI/scroll clip/`<native-view>` identity, explicit unsupported native CSS diagnostics | **`UNRUN`** (compile + runtime blocked) | Host repairs and conformance driver were statically audited and repaired for hard compile errors and runtime routing bugs, but **ZERO Windows compilers were launched**: remote `windows-dev` `MemFree=834 MiB < 3072 MiB` safety floor (`2026-11-22T22:19:48Z`), remote Windows COFF archive is stale (`167` modules from `2026-11-17` vs `177` HEAD modules + stale `lakeport.h`/`lakeport_runtime.c` pins), and local `closure/c/` emitted C is not retained on disk. |
| **Gate 2** | Real `WM_GETOBJECT(UiaRootObjectId)` + COM `IUIAutomation::ElementFromHandle` on own Win32 window (roles, names, enabled/disabled, focusable, bounds, `Value`/`IsReadOnly`/`IsPassword` masking, `Invoke`, `ScrollPattern` + `E_INVALIDARG`, native Win32 `EDIT` `TextPattern`) | **`UNRUN`** (same blockers) | Host UIA provider (`host_uia.inc`) and live COM `IUIAutomation` client (`win32_conformance_driver.cpp`) were statically audited and repaired (`LP_ELEMENT_NONE`, password masking across `Name`/`Description`/`ariaLabelledBy`/`ariaDescribedBy`, `HOST_READ` release before relayout, `SetScrollPercent` `E_INVALIDARG`, `WM_GETOBJECT(LPW_UiaRootObjectId)`). Compilation and execution remain `UNRUN`. **Never claims Narrator/NVDA spoken usability or Apple AX transfer.** |
| **Gate 3** | Two actual compiled-Lean PE DLL generations (`Gen1 +1`, `Gen2 +2`) + `BadRestore` + `BadAbi` in ONE host PID through `dev_watch.inc` / `dev_hmr.inc` / `module_loader.c` (`FreeLibrary` + `DeleteFileW`, stale epoch `RejectX`, IME deferral, `<native-view>` refusal, bad SHA-256 refusal, focus remap) | **`UNRUN`** (same blockers) | Host HMR (`dev_hmr.inc`) and one-PID driver were statically audited and repaired (canonical `a11y.id` remap, slot dedup, `css_diag_logged_sheet` pointer-ABA reset, focus restoration). Compilation and execution remain `UNRUN`. |
| **Gate 4 (Local non-compiler)** | Local syntax (`bash -n`, `py_compile`), `windows_metadata.py` positive/negative CLI refusals, dynamic local closure provenance (`verify_windows_provenance.py`), deterministic `.lpcss` v1 generation + verification, positive + 34 negative canary unit tests (`test_windows_provenance.py`) | **`PASS` (local non-compiler only)** | Executed locally on Linux using `bash` + `python3` only (**ZERO local compilers/browsers/heavy workloads**; local cgroup headroom observed `< 16 GiB` safety floor). All local non-compiler checks exited `0` and all negative canaries failed closed as designed. |
| **Gate 4 (Windows compile / Lean kernel-check + `#print axioms` / existing Windows tests / MSVC ASan)** | Windows `lean.exe` compilation & kernel checking of all 11 authored theorems in `WindowsConformanceShared.lean`, `#print axioms` allowlist audit via `WindowsConformanceProofAudit.lean`, `clang.exe`/`cl.exe` build, `run_hmr_win_test.sh`, `run_windows_config_refusals.py`, MSVC `/fsanitize=address` | **`UNRUN`** (compile + proof-audit blocked) | **ZERO Windows compilers launched.** The 11 Lean 4 theorems in `WindowsConformanceShared.lean` are **authored and uncompiled — NOT kernel-checked and NOT axiom-audited**. Do NOT cite them as machine-checked until `lean.exe` and `verify_windows_provenance.py verify-axiom-audit` actually execute on a clean Windows host. |
| **Gate 5** | Independent review verdict, exact observed hardware/OS/session/RAM/process-parentage telemetry, SHA-256 bindings, explicit `UNRUN` gates, scratch cleanup, owned vs cross-owner blockers & unblock plan | **`PASS` (documentation & provenance audit)** | Recorded in this document; zero owned scratch directories or `__pycache__` artifacts left behind locally; zero remote writes or process kills performed on `windows-dev`. |

---

## 2. Observed Environment, Session, RAM & Process-Parentage Telemetry (`windows-dev`)

Observed in ONE bounded read-only SSH probe (`2026-11-22T22:19:48Z`, zero processes killed, zero services restarted, zero remote files modified, zero compilers launched):

- **OS / MSYS2:** `MINGW64_NT-10.0-26300 windows-dev 3.6.10-5a1665c8.x86_64` (2-vCPU `Intel(R) Xeon(R) E-2388G CPU @ 3.20GHz`)
- **Windows Session (`qwinsta`):**
  - `>services` — Session ID `0`, State `Disc` (SSH runs in non-interactive Session 0)
  - `console` — Session ID `1`, State `Conn`
  - `rdp-tcp` — Session ID `65536`, State `Listen`
- **Memory (`/proc/meminfo`):**
  - `MemTotal: 8368536 kB` (`8172 MiB`)
  - `MemFree: 854580 kB` (**`834 MiB`**, well below the `3072 MiB` compiler stop-guard)
- **Observed Process Inventory & Parentage (`TOTAL_PROCS=731`):**
  - `309` x `bash.exe` (`2,202.9 MiB` total working set)
  - `156` x `conhost.exe` (`1,370.9 MiB` total working set)
  - `153` x `powershell.exe` (`11,483.8 MiB` total working set; ~`87.8 MiB` each)
  - `70` x `svchost.exe` (`454.2 MiB`), `MsMpEng.exe` (`308.1 MiB`), `Memory Compression` (`284.7 MiB`), `5` x `sshd.exe` (`25.9 MiB`)
  - **Parentage observation (strict truth boundary):**
    - `t3-resource-monitor.exe` was **NOT present** in the live process list.
    - Instead, ~`153` orphaned process trees were observed: outer `"c:\program files\git\bin\bash.exe" -c "powershell -NoProfile -NonInteractive -EncodedCommand JABFAHIAcgBvAHIAQQBjAHQAaQ..."` whose parent PIDs are already dead (`dead:11540`, `dead:9512`, `dead:37592`, `dead:18660`, etc.), each spawning inner `bash.exe`, `conhost.exe 0x4`, and `powershell.exe -NoProfile -NonInteractive -EncodedCommand ...`.
    - Attributing these orphaned `bash.exe -> powershell.exe -EncodedCommand` trees to `t3-resource-monitor.exe` is therefore an **unproven hypothesis**, not established causation; the proven observed blocker is physical RAM exhaustion (`MemFree = 834 MiB < 3072 MiB`) dominated by those `153` orphaned process trees (`~15.0 GiB` combined working set / pagefile pressure on an `8 GiB` VM).
    - Per safety rules, zero external processes were killed, zero services were restarted, and no VM resources were altered.
- **Installed Windows Toolchain & Remote Cache Verified Read-Only:**
  - Toolchain at `/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows`: Lean `4.35.0` (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`), Clang `23.1.0` (`x86_64-w64-windows-gnu`, `clang.exe` `sha256=c8a5ddb837555782c0f47768255ea044412afa73e58e1f66a74e5c40e5145e31`, `llvm-ar.exe` `sha256=9d773f45fc70f7dbf831b797c0bf353921c6e4a320a832117bf3552cb64c98b0`).
  - No `/c/Users/russell/Lakeport/win-conformance` scratch directory or lock files exist.
  - Existing remote cache `/c/Users/russell/Lakeport/windows-runtime-435-cache/` is **STALE**:
    - `manifest.json`: `created_utc=2026-11-17T08:57:43Z`, `cache_key=83096e85d830aa2739de204c8ef725e48e08af9de6ab863ae3fcb598a421bf59`, `inputs_count=167`, `closure_archive_members=167` (verified on disk via `llvm-ar.exe t`).
    - `libComponentEntry2Closure.a`: `10114554` bytes, `sha256=2b3706567d14105f53d5e46b972536071ebe451f7a1537feaa4d9485ec679728` (matches stale manifest, but built from `167` old modules, not current HEAD).
    - `libStd.a`: `30155666` bytes, `sha256=d0371b1fdd5aee864b7eb9e13e1427f14a27fd5bcc51b65588bac333cd0210d2` (matches manifest & toolchain `lib/lean/libStd.a`).
    - `inputs.sha256`: `16194` bytes, `167` lines, `sha256=521234d3d39ddbf97d5cfd038300ea1187259bdd98a561c31caab0970da19b87`.
    - `public_header_sha256=8c520784fcafad4817a4949c19871a5f371b78550aa50e35a381b45698659283` (stale vs HEAD `7023e1f4...`).
    - `runtime_source_sha256=20c0de7c4ae6c9878860e7aecfb0d7f54e6d0711f092df46534078efea893671` (stale vs HEAD `a89c14eb...`).

---

## 3. Local Source & Closure Provenance Bindings

- **Public header (`packages/lakeport-web/host/lakeport.h`):** `7023e1f4c029a47f6c6cd6ad5c175d32d843b80575e81db0a15c072bec75944a`
- **Runtime shim (`packages/lakeport-web/host/lakeport_runtime.c`):** `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53`
- **Local integration closure receipt:** `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure/receipt.json`
  - `receipt_sha256`: `d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`
  - `schema`: `lakeport.current-runtime-closure/1`, `roots`: `["LakeportWeb.Entry2.Root"]`
  - Verified dynamically by `verify_windows_provenance.py verify-local-closure`: `177` modules (`177/177` source files match HEAD, `177/177` `.olean`s match on disk, `53/53` receipted tool/header digests match including executed `/bin/lean`, `6882/6882` upstream `.olean`s match).
  - **Emitted C gap (read-only verified across all `~/.cache/lakeport/tasks/*/closure/c` directories):** `closure/c/` is NOT retained in `integration-validation-20261122/closure` (`emitted_c_on_disk=0/177`; only `.olean`s and non-COFF Wasm/Linux archives remain), and no other cached `closure/c/` directory on disk matches all `177` receipted C hashes (`runtime-closure-20261122`: `170` match / `1` mismatch / `6` missing; `unify-history.drzeyr`: `174` match / `1` mismatch / `2` missing). Running `verify_windows_provenance.py verify-local-closure --require-emitted-c` explicitly **fails closed** (`0/177`), proving an `.olean`-only closure cannot claim emitted-C or Windows COFF readiness.

---

## 4. Independent Review Findings & Repairs Applied

### 4.1 Hard Compile & Staging Errors Found in Original Uncompiled Commits (`0968f6e3`, `689b06b6`) — Repaired
1. **`packages/lakeport-desktop/windows/host/host_state.h`:** Declared `const LpNativeStylesheet *css_diag_logged_sheet`, while `host_frame_pipeline.inc` assigns `const LpCssStylesheet *` (`app->stylesheet`). Fixed to `const LpCssStylesheet *css_diag_logged_sheet`.
2. **`packages/lakeport-desktop/windows/host/host_uia.inc`:** Used nonexistent enum `LP_ELEMENT_NULL` in `lpw_a11y_apply_focus_commands()`. Fixed to `LP_ELEMENT_NONE` and read `lp_native_frame_document(app->frame)` / `lp_native_frame_mirror(app->frame)` directly so outer `HOST_READ` cannot shadow updated frames.
3. **`packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp`:** Contained 5 distinct hard C++ compile errors against the actual host headers:
   - Referenced nonexistent `mn->a11y.id` and `mn->a11y.aria_label` on `LpMirrorNode` (repaired to use `lpw_a11y_for_mirror(read.mirror, mn)` and `lpw_a11y_opt_str`).
   - Called nonexistent `read.root()` on `HostRead`, took `&node->children[i]` (`LpLayoutNode **`), and accessed nonexistent `ln->w`/`ln->h`/`ln->x`/`ln->y` (repaired to use `lp_styled_doc_find_by_id(host_doc(app), ...)` + `lp_styled_doc_viewport_origin(...)` + `ln->width`/`ln->height`).
   - Referenced nonexistent `app->edit_clipboard` (actual field: `app->clipboard_buf`).
   - Referenced nonexistent `app->native_hwnds[0].hwnd` (actual field: `child_hwnd`).
4. **`packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh`:** Omitted staging `${STAGE}/lakeport-web/host/lakeport.h`, which `packages/lakeport-host/native/dev/runtime_module.c:3` includes via `#include "../../../lakeport-web/host/lakeport.h"`. Fixed to stage `${STAGE}/lakeport-web/host/lakeport.h`.

### 4.2 Runtime, UIA, Security, Input & HMR Defects Found — Repaired
1. **`HOST_READ` lifetime shadowing across relayout (`host_uia.inc`, `host_native_inputs.inc`):** `LpwUiaNode::Invoke()`, `LpwUiaNode::SetValue()`, `lpw_native_edit_dispatch_key()`, and `lpw_native_edit_dispatch_submit()` held `HOST_READ(app)` across `host_process_queued_work()` / `host_relayout_and_redraw()`, causing post-relayout reads (`lpw_a11y_apply_focus_commands`) to see stale frame pointers. Scoped `HOST_READ` tightly so it is released before any relayout/dispatch mutation.
2. **Password isolation hardening (`host_uia.inc`, `host_native_inputs.inc`):**
   - `lpw_a11y_compute_name()` and `lpw_a11y_compute_description()` could previously expose password text via `n->display_text` or `ariaLabelledBy` / `ariaDescribedBy` pointing at a password node. Hardened both to never emit plaintext password values.
   - `lpw_native_edit_subclass_proc()` hardened to explicitly refuse `WM_COPY`/`WM_CUT` on `slot->password` and `WM_CUT`/`WM_PASTE`/`WM_CLEAR` on `slot->read_only`, and guard `if (!IsWindow(hwnd)) return 0;` after key dispatch before calling `CallWindowProcW`.
3. **UIA `IScrollProvider::SetScrollPercent` contract (`host_uia.inc`):** Previously silently clamped out-of-range percentages instead of enforcing UIA's `E_INVALIDARG` contract for values `< 0` / `> 100` (other than `UIA_ScrollPatternNoScroll = -1.0`) or non-scrollable axes. Fixed to return `E_INVALIDARG`.
4. **HMR `<native-view>`, identity remap, pointer-ABA & focus restoration (`dev_hmr.inc`):**
   - `host_has_native_views()` updated to check both `LpElementContentKind == LP_CONTENT_NATIVE_VIEW` and `"viewType"` attribute.
   - Replaced `host_hmr_node_key()` with `host_hmr_copy_node_key()` prioritizing canonical `a11y.id` before HTML `id`/`name`/`aria-label`/`label`, and deduplicated remapped `native_edits[i].node_id` slots.
   - Reset `app->css_diag_logged_sheet = nullptr; app->css_diag_logged_gen = 0;` on HMR swap to prevent pointer-reuse ABA suppression of CSS diagnostics.
   - Restored top-level focus to `app->hwnd` if focus is no longer on a mounted native edit after HMR.
5. **Driver real-path fidelity (`win32_conformance_driver.cpp`):**
   - Repaired input, `readOnly`, password, multiline, and synthetic `WM_IME_*` tests to dispatch messages to the REAL mounted child Win32 `EDIT` HWNDs (`ES_READONLY`, `ES_PASSWORD`, `ES_MULTILINE`, `WM_KEYDOWN`/`WM_CHAR`/`WM_IME_*`/`WM_COPY`/`WM_CUT`/`EM_SETSEL`/`EM_GETSEL`) rather than parent `app->hwnd` (which `host_events.inc` no-ops whenever a native `EDIT` is mounted).
   - Repaired Gate 1 scroll clipping test to compute scroll offset from actual layout geometry so `<native-view>` (`native-probe`) is genuinely partially clipped (`clip_rgn_active == true`) rather than scrolled completely off-screen.
   - Repaired Gate 2 `WM_GETOBJECT` call from `OBJID_CLIENT` (ignored by `wnd_proc`) to `LPW_UiaRootObjectId` (`-25`), added explicit UIA password `Name`+`Value` masking checks, `SetScrollPercent(150.0) == E_INVALIDARG` check, and OS `TextPattern` verification on a mounted Win32 `EDIT` child HWND.
   - Added Gate 3 HMR focus remapping verification across Gen1 -> Gen2 swap.
6. **Pre-sync RAM stop-guard (`build_windows_runtime.sh`, `build_windows_app.sh`):** Added early remote `MemFree >= WIN_MIN_FREE_MIB` check exiting `75` BEFORE shipping source tarballs to `windows-dev`.

### 4.3 Provenance, Cache Integrity & Report Truthfulness Hardening
1. **New fail-closed verifier (`packages/lakeport-desktop/tests/windows-compiled-conformance/verify_windows_provenance.py`):**
   - **Dynamic local closure verification (`verify-local-closure`):** Removes the hardcoded `177`-module freeze; verifies schema, `LakeportWeb.Entry2.Root`, every source file hash, every `.olean` hash, every receipted tool & upstream `.olean` hash, emitted-C inventory, local `lakeport.h`/`lakeport_runtime.c`, and rejects application module leakage (`App`/`App.*`/`LakeportAppRoot`). Supports `--require-emitted-c` so an `.olean`-only closure can never claim emitted-C/COFF readiness.
   - **Actual on-disk remote Windows COFF cache verification (`verify-remote-cache`):** Never trusts `manifest.json` alone; verifies actual on-disk `libComponentEntry2Closure.a` (existence, COFF ar magic `!<arch>\n` = `213c617263683e0a`, exact byte size, SHA-256, and exact `llvm-ar t` member list matching the dynamic closure receipt), `libStd.a` bytes/SHA-256, `inputs.sha256` on-disk contents/SHA-256, live toolchain `clang.exe`/`llvm-ar.exe`/includes/9 archives, `clang_target == x86_64-w64-windows-gnu`, `compile_flags`, `leanc_equivalence == identical`, `public_header_sha256`, `runtime_source_sha256`, disallowed excluded stems, and exact `cache_key` recomputation matching `build_windows_runtime.sh`.
   - **Strict `#print axioms` allowlist audit (`verify-axiom-audit`):** Replaces blacklist-only grep with a strict allowlist (`{propext, Classical.choice, Quot.sound}`) requiring all 11 conformance theorems to be present with zero warnings, errors, `sorryAx`, `ofReduceBool`, `trustCompiler`, or custom axioms.
   - **Disk-backed scratch guard (`check-scratch-dir`):** Refuses `/dev/shm` for local scratch and receipt outputs; `run_windows_compiled_conformance.sh` now stages under disk-backed `${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/windows-conformance` instead of `/tmp`.
2. **Removed premature "machine-checked" claims (`WindowsConformanceShared.lean` & this report):** Clarified that the 11 Lean 4 theorems are authored and await `lean.exe` kernel-checking + `WindowsConformanceProofAudit.lean` execution.

---

## 5. Reproducible Local Checks Executed (Zero Local/Remote Compilers)

All commands executed locally on Linux (`bash` + `python3` only; disk-backed scratch under `/home/ubuntu/.cache/lakeport/tasks/...`, cleaned up immediately after):

1. `bash -n packages/lakeport-desktop/windows/build_windows_app.sh packages/lakeport-desktop/windows/build_windows_runtime.sh packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` -> **exit `0`**.
2. `python3 -m py_compile` on `verify_windows_provenance.py`, `test_windows_provenance.py`, `generate_conformance_lpcss.py`, `validate_current_closure.py`, `windows_metadata.py`, `host_source_pins.py`, `private_module_archive.py` -> **exit `0`**.
3. `python3 packages/lakeport-desktop/tests/windows-compiled-conformance/test_windows_provenance.py` -> **exit `0`** (`Ran 5 tests in 2.085s — OK`):
   - Real 177-module closure receipt passes `.olean`/source/tool/upstream checks and **fails closed** with `--require-emitted-c` (`0/177`).
   - Synthetic local closure positive + 6 negative canaries (emitted C drift, `.olean` drift, source drift, tool drift, upstream `.olean` drift, `App.Secret` leak).
   - Synthetic dynamic-count (3-module) remote Windows COFF cache positive + **21 negative canaries** (missing manifest, stale header/runtime, non-COFF target, disallowed exclude, stale module count, tampered `inputs.sha256`, missing `.a`, ELF/Wasm ar magic, tampered `.a` SHA-256, size mismatch, missing `.a` member, missing/tampered `libStd.a`, toolchain binary/include/lib drift, `compile_flags` drift, `leanc_equivalence != identical`, forged `cache_key`).
   - `#print axioms` allowlist positive (11 theorems) + **7 negative canaries** (`sorryAx`, `Lean.ofReduceBool`, `Lean.trustCompiler`, custom axiom, compiler error, missing theorem, stray stdout).
   - `/dev/shm` scratch guard positive + negative refusal.
4. `python3 packages/lakeport-desktop/tests/windows-compiled-conformance/styles/generate_conformance_lpcss.py <disk-scratch>/bundle.lpcss --verify` -> **exit `0`** (`bytes=1698 rules=14 strings=74 probes=2 sha256=96ff8b818d41e2df5944edbf54b9aa4e76d4b8785d9a5760fa5cd35436b6d5a9`).
5. `verify_windows_provenance.py verify-local-closure` CLI against real receipt -> **exit `0`** (`modules=177 olean_checked=177 emitted_c_on_disk=0 tools_checked=53 upstream_oleans_checked=6882 receipt_sha256=d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`); same command with `--require-emitted-c` -> **exit `1`** (expected fail-closed); `check-scratch-dir --path /dev/shm/bad` -> **exit `1`** (expected fail-closed).
6. `windows_metadata.py` CLI positive + 3 negative refusals (`../escape` slug, `publicCap=12 < 56`, duplicate JSON key in `LAKEPORT_WIN_METADATA`) -> **exit `0`** (all 3 negative cases refused with `ValueError`).

---

## 6. SHA-256 Inventory of Owned Code, Test & Script Files

| SHA-256 | File |
| --- | --- |
| `726ec93378af6f95d6e19bf8311c0ada89c174232518d22c83581294556bfd01` | `packages/lakeport-desktop/windows/host/host_state.h` |
| `85f15184b9c5cf8dce9f8670a2c114a997cc3af78943dff74462166268b5a682` | `packages/lakeport-desktop/windows/lakeport_windows_host.cpp` |
| `69b8eb64c74a1fe10c130e987705355aff7f79232518d22c83581294556bfd01` | `packages/lakeport-desktop/windows/host/host_native_inputs.inc` |
| `35fd03b2b9b720408a927e9bd9ec4d717e35fe08bfa8f8e2889da7f9b0ad52db` | `packages/lakeport-desktop/windows/host/host_events.inc` |
| `b226e6728fde48c828771f4ed7f0b5e298a21745a2065265e46c8750e377cf97` | `packages/lakeport-desktop/windows/render_d2d.cpp` |
| `43b7031b83f02a7c21eabd2eb526f2d9804956b81294e2900fbf05809e73c4b3` | `packages/lakeport-desktop/windows/host/host_uia.inc` |
| `8cf62f11eceaa12656ca0152c10b71bbc6a8e2a83e83aa57494da710cefb091f` | `packages/lakeport-desktop/windows/host/host_frame_pipeline.inc` |
| `36b6963b0948893a952fbaa155b4037279564d0c076ec7039d7f9030df279cc2` | `packages/lakeport-desktop/windows/dev_hmr.inc` |
| `71266d012ae6ef243d05f986b0bdf8c4639312f5d3da7bcfb1b261dd19b90f2c` | `packages/lakeport-desktop/windows/build_windows_app.sh` |
| `ec130509aaeb054d86aa314bf5dec92d2cb31856f7dc466002479ec077587f5a` | `packages/lakeport-desktop/windows/build_windows_runtime.sh` |
| `f48583f9552a4f64940a1a7ae1d987d87cf65fe76ffcc4da6f649676463ac54f` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceShared.lean` |
| `2d337d8a4f2cad0091c3a8a38615f69b9b822cb2f1251b9b0d47498f19bb3c7d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceProofAudit.lean` |
| `b0e98b23d7046fcc06fdad29cdbb91819d12054afc6e69d301e046e429a93b1f` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen1.lean` |
| `b2c8169fe479b44c9ae1cbebd5ed6a8cf00fea096be25bb88e437deb187c4984` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen2.lean` |
| `41d641f631075a694bf3cb59ad43982dc66da649c4ee0e31799fe71e93261d8e` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceBadRestore.lean` |
| `5839d4f6231cb8d42963b764d41936d3093bcc6afc5e36c86920adabd656102d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/styles/generate_conformance_lpcss.py` |
| `ff6d357acfa284275e35a30291949a5ab7213fe8e5988b136e36c65466f56e26` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/bad_abi_module.c` |
| `e302fad9127cdcd4bbdd4d0c891696d4f4965223323e4500c085065e012ff99e` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp` |
| `c47dda9023bd6cd246a1063d6f5e85b8394f96793a9e68c24b350cad640c336c` | `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` |
| `9ddd796f9d6a2c19ecde6dcbb2d12f6513b4780c59c8b3880af562e1e52710a9` | `packages/lakeport-desktop/tests/windows-compiled-conformance/verify_windows_provenance.py` |
| `de2839374f138279bd39abe1e05f4230b2148534d4e8a62c5ba9603502dff045` | `packages/lakeport-desktop/tests/windows-compiled-conformance/test_windows_provenance.py` |

---

## 7. Explicit Non-Claims & Concrete Unblock Plan

### 7.1 Explicit Non-Claims
- **No Windows compilation, Lean kernel proof-check, or runtime pass is claimed.** Gates 1, 2, 3, and the Windows-side portion of Gate 4 are strictly `UNRUN`.
- **No promotion to `main`:** Changes remain isolated and unpromoted on `t3/review-windows-conformance`.
- **Session 0 vs interactive desktop:** Even after `windows-dev` is unblocked, SSH runs in Session 0 (`services`), so physical monitor DPI switching, physical CJK IME candidate windows, and Narrator/NVDA spoken usability remain outside automated Session 0 evidence.

### 7.2 Exact Blockers & Smallest Safe Unblock Steps (By Owner)
1. **Windows host / infra owner (non-owned blocker):** Investigate and safely clean up the ~`153` orphaned `bash.exe -> bash.exe -> powershell.exe -EncodedCommand` (+ `conhost.exe`) process trees (dead parent PIDs) on `windows-dev` so `MemFree` recovers to `>= 3072 MiB` (and prevent recurrence of whatever spawned them).
2. **Closure / runtime owner (non-owned blocker):** Regenerate and retain the emitted `.c` closure directory (`closure/c/`) matching the current receipted HEAD closure (and refresh `.lakeport/toolchain.json` `closureReleaseDir` if applicable), since `integration-validation-20261122/closure/c/` was pruned and Wasm/Linux archives are not Windows COFF.
3. **Windows conformance execution (owned follow-up once blockers 1 & 2 clear and `MemFree >= 3072 MiB`):**
   1. Run `packages/lakeport-desktop/windows/build_windows_runtime.sh --jobs 1` sequentially to rebuild `/c/Users/russell/Lakeport/windows-runtime-435-cache/libComponentEntry2Closure.a` from the verified emitted-C closure.
   2. Run `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` sequentially (which will verify actual on-disk COFF archive/toolchain provenance, compile & kernel-check the 4 Lean modules + 11 theorems via `lean.exe`, run the strict allowlist `#print axioms` audit, build & export-verify the 3 compiled-Lean PE DLLs + bad-ABI DLL + `win32_conformance_driver.exe`, and execute Gates 1–3 in one PID).
   3. Run `packages/lakeport-desktop/windows/run_hmr_win_test.sh`, `packages/lakeport-desktop/windows/run_windows_config_refusals.py`, and an MSVC `/fsanitize=address` pass once `MemFree >= 3072 MiB`.
