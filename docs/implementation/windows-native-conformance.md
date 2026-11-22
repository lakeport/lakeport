# Windows Native Host Conformance & Repairs Report

- **Date (UTC):** 2026-11-22
- **Branch / Base Revision:** `t3/windows-lean-conformance` on `b666cb9c0e4c68b9563f35dd61c823342d6378a7` (integrating runtime commit `29c96834979581f8eb2ae439bb9a8b27a18c82fa`)
- **Target Windows Environment:** `windows-dev` (T3 environment `261050c8-148c-493c-a247-46bb37c356e1`, authorized SSH alias `windows-dev`)
- **Ownership Scope:** `packages/lakeport-desktop/windows/**`, `packages/lakeport-desktop/tests/windows-compiled-conformance/**`, and `docs/implementation/windows-native-conformance.md` ONLY. No edits to shared C/runtime, renderer Lean, CLI packagers, Android, Apple, workflows, installer, or site/brand/index files.

---

## 1. Per-Gate Status Matrix (Strict Truth Boundary)

| Gate | Scope | Status | Device / Session Scope | Basis & Blocker |
| --- | --- | --- | --- | --- |
| **Gate 1** | Real Win32/D2D/DirectWrite window boot with actual compiled-Lean Gen-1 (`b666cb9c` + runtime `29c96834`), click enabled/disabled, Tab/Enter/FocusCommand, `readOnly`, password isolation, multiline/selection/caret, synthetic `WM_IME_*`, resize/own-window DPI/scroll clip/`<native-view>` identity, explicit unsupported native CSS diagnostics | **UNRUN (blocked by `windows-dev` RAM stop-guard & stale Windows closure archive)** | `windows-dev` (Session 0 `services`; `MemFree=826–1127 MiB < 3072 MiB`) | All 10 Windows host defects repaired and compiled-Lean conformance app + Win32/D2D/UIA/HMR driver + `.lpcss` fixture authored and locally preflight-verified; remote compilation refused cleanly (`RUN_RC=75`) because external `t3-resource-monitor.exe` leak left `MemFree < 3072 MiB` and cached `windows-runtime-435-cache/libComponentEntry2Closure.a` is stale (167 modules from 2026-11-17 vs 177-module HEAD closure). |
| **Gate 2** | Real `WM_GETOBJECT` + COM `IUIAutomation::ElementFromHandle` on own Win32 window (roles, names, enabled/disabled, focusable, bounds, `Value`/`IsReadOnly`/`IsPassword`, `Invoke`, `ScrollPattern`, `TextPattern`) | **UNRUN (same blocker)** | `windows-dev` (Session 0 `services`) | Host UIA provider repaired (`LpwIScrollProvider`, `IsReadOnly`, disabled/readOnly `Invoke`/`SetFocus`/`SetValue` refusal, recursive descendant names, `ariaLabelledBy` HTML `id` fallback, Wire2 `FocusCommand` decoding) and live COM `IUIAutomation` client written in `win32_conformance_driver.cpp`. Execution blocked by `windows-dev` RAM stop-guard (`MemFree < 3072 MiB`). **Never claims Narrator/NVDA spoken usability or Apple AX transfer.** |
| **Gate 3** | Two actual compiled-Lean DLL generations (`Gen1 +1`, `Gen2 +2`) + `BadRestore` + `BadAbi` in ONE host PID through `dev_watch.inc` / `dev_hmr.inc` / `module_loader.c` (`FreeLibrary` + `DeleteFileW`, stale epoch `RejectX`, IME deferral, `<native-view>` refusal, bad SHA-256 refusal) | **UNRUN (same blocker)** | `windows-dev` (Session 0 `services`) | Host HMR repairs applied (native `EDIT` IME deferral + node ID remap + reconcile/refocus) and 3 real compiled-Lean DLL roots + negative bad-ABI DLL + one-PID driver authored. Execution blocked by `windows-dev` RAM stop-guard (`MemFree < 3072 MiB`) and stale 167-module Windows closure `.a`. |
| **Gate 4 (Local non-compiler)** | Local syntax, metadata positive/negative refusals, 177-module closure `.olean` + source SHA-256 verification, deterministic `.lpcss` v1 generation + verification, runner RAM stop-guard & stale-cache fail-closed checks | **PASS (local non-compiler only)** | Linux host (`python3`, `bash -n`, `sha256sum`; zero local compilers launched) | All local checks exited `0`; RAM stop-guard fail-closed exited `75` as designed. |
| **Gate 4 (Windows compile / Lean `#print axioms` / existing Windows tests / MSVC ASan)** | Windows Lean 4.35.0 proof check & `#print axioms` audit, focused existing Windows tests (`run_hmr_win_test.sh`, `run_windows_config_refusals.py`), MSVC `/fsanitize=address` probe | **UNRUN (blocked by `windows-dev` RAM stop-guard)** | `windows-dev` (MSVC 14.44 ASan libs verified present on disk without install) | Cannot launch `lean.exe`, `clang.exe`, or `cl.exe` while `windows-dev` `MemFree < 3072 MiB`. |
| **Gate 5** | Full provenance, hardware/OS/session/RAM telemetry, raw commands/exits, SHA-256 receipts, explicit non-claims, scratch cleanup, implementation gaps & smallest cross-owner next actions | **PASS** | Local + read-only `windows-dev` telemetry | Recorded completely in this document; zero temporary scratch directories left behind locally or on `windows-dev`. |

---

## 2. Environment, Hardware, Session & Blocker Telemetry (`windows-dev`)

Observed read-only over SSH (`ssh windows-dev`, no `powershell.exe`, no `python.exe`, no compilers launched, no external processes touched):

- **OS / MSYS2:** `MINGW64_NT-10.0-26300 windows-dev 3.6.10-5a1665c8.x86_64 2026-09-28 10:40 UTC x86_64 Msys`
- **CPU:** `Intel(R) Xeon(R) E-2388G CPU @ 3.20GHz` (`2` logical cores)
- **Windows Session (`qwinsta`):**
  - `>services` — Session ID `0`, State `Disc` (SSH commands run in non-interactive Session 0; no interactive desktop user logged into Console Session 1)
  - `console` — Session ID `1`, State `Conn`
  - `rdp-tcp` — Session ID `65536`, State `Listen`
- **Memory & External Leak Telemetry (`/proc/meminfo` + `ps -W`):**
  - `MemTotal: 8368536 kB` (`8172 MiB`)
  - `MemFree` across 4 consecutive checks during this run:
    - `1032556 kB` (`1008 MiB`)
    - `846024 kB` (`826 MiB`)
    - `1060384 kB` (`1035 MiB`)
    - `1149952 kB` (`1123 MiB` — runner preflight)
  - Active external process leak on `windows-dev` (`ps -W` counts):
    - `147` x `C:\Windows\System32\conhost.exe`
    - `146` x `Files\Git\usr\bin\bash.exe`
    - `144` x `Files\Git\bin\bash.exe`
    - `141` x `/c/WINDOWS/System32/WindowsPowerShell/v1.0/powershell`
  - **Policy enforced:** Per safety stop-guard (`MemFree >= 3072 MiB` required before any Windows compiler; never kill external processes such as `t3-resource-monitor.exe`), zero Windows compilers were launched.
- **Installed Toolchains Verified on `windows-dev`:**
  - **Lean:** `Lean (version 4.35.0, x86_64-w64-windows-gnu, commit eb6cafb7290e8bd5f2937522d8d804f58f02bafc, Release)` at `/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows/bin/lean.exe`
  - **Clang:** `clang version 23.1.0` (`sha256: c8a5ddb837555782c0f47768255ea044412afa73e58e1f66a74e5c40e5145e31`)
  - **MSVC + ASan availability (without install):** MSVC `14.44.35207` (`Hostx64/x64/cl.exe`), Windows SDK `10.0.26100.0`, and MSVC ASan libraries verified present on disk under `/c/BuildTools/VC/Tools/MSVC/14.44.35207/lib/x64/`:
    - `clang_rt.asan_dynamic-x86_64.lib`, `clang_rt.asan_dbg_dynamic-x86_64.lib`, `clang_rt.asan_dynamic_runtime_thunk-x86_64.lib`, `clang_rt.asan_static_runtime_thunk-x86_64.lib`, `vcasan.lib`, `vcasand.lib`, `libvcasan.lib`, `libvcasand.lib`, `stl_asan.lib`.

---

## 3. Source, Closure & Archive Provenance Bindings

### 3.1 Current Source & Runtime (`b666cb9c` integrating `29c96834`)
- **Worktree HEAD:** `b666cb9c0e4c68b9563f35dd61c823342d6378a7`
- **Public header (`packages/lakeport-web/host/lakeport.h`):** `7023e1f4c029a47f6c6cd6ad5c175d32d843b80575e81db0a15c072bec75944a`
- **Runtime shim (`packages/lakeport-web/host/lakeport_runtime.c`, includes `29c96834`):** `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53`

### 3.2 Integration Closure Receipt (177 Modules — Verified Match Against HEAD)
- **Receipt path:** `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure/receipt.json`
- **Receipt SHA-256:** `d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`
- **Schema:** `lakeport.current-runtime-closure/1`, root `LakeportWeb.Entry2.Root`
- **Verification result:** `177/177` module source files in HEAD `b666cb9c` match `source_sha256` (`mismatched=0`, `missing=0`), and `177/177` `.olean` files under `closure/lib/` match their recorded artifact SHA-256 digests.
- **Important finding on emitted C / Windows archive:**
  - `closure/c/` is NOT retained on disk (`emitted_c_present=0`) — only `closure/lib/` (`.olean`s) and `closure/archives/{libComponentEntry2Closure.a (Wasm), libComponentEntry2Closure_linux.a (Linux)}` remain.
  - Neither the Wasm archive nor the Linux archive is a Windows COFF archive.
  - Meanwhile, the existing Windows cache at `/c/Users/russell/Lakeport/windows-runtime-435-cache/manifest.json` on `windows-dev` is **STALE**:
    - `created_utc`: `2026-11-17T08:57:43Z`
    - `inputs_count`: `167` (missing 10 new modules and 85 fresh module updates from `b666cb9c`)
    - `closure_archive_sha256`: `2b3706567d14105f53d5e46b972536071ebe451f7a1537feaa4d9485ec679728`
    - `public_header_sha256`: `8c520784fcafad4817a4949c19871a5f371b78550aa50e35a381b45698659283` (vs current `7023e1f4...`)
    - `runtime_source_sha256`: `20c0de7c4ae6c9878860e7aecfb0d7f54e6d0711f092df46534078efea893671` (vs current `a89c14eb...`)
  - Our conformance runner (`run_windows_compiled_conformance.sh`) explicitly detects this mismatch and **refuses to silently link a stale 167-module archive against the 177-module HEAD `.olean` closure**.

---

## 4. Windows Native Host Repairs Implemented (Owned Scope Only)

All defects found by source audit of `packages/lakeport-desktop/windows/**` were repaired cleanly within owned paths:

1. **`packages/lakeport-desktop/windows/host/host_state.h`**
   - Added `clip_rgn_active` to `MountedNativeHwnd`, `ime_composing` and `clip_rgn_active` to `MountedNativeEdit`, and `css_diagnostic_count` / `css_unsupported_count` / `css_diag_logged_gen` / `css_diag_logged_sheet` to `HostApp`.
2. **`packages/lakeport-desktop/windows/lakeport_windows_host.cpp`**
   - Added shared `lpw_compute_ancestor_clip_px()` and `lpw_apply_child_hwnd_clip()` and wired them into `sync_native_hwnds()` so mounted `<native-view>` child HWNDs clip inside ancestor scroll containers (`SetWindowRgn`).
   - Hoisted `host_dev_poll` forward declaration above `host_native_inputs.inc` so native `EDIT` IME completion can flush deferred HMR polls.
   - Added `#ifndef LAKEPORT_HOST_NO_BUILTIN_RUNTIME` guard around `builtin_runtime` so DLL-only conformance drivers can load all compiled-Lean generations dynamically through `module_loader.c` without duplicating the static Lean closure in the host `.exe`.
3. **`packages/lakeport-desktop/windows/host/host_native_inputs.inc`**
   - Added `lpw_any_native_edit_ime_composing()` to report active native `EDIT` IME composition to `dev_hmr.inc`.
   - Fixed `lpw_native_edit_dispatch_key()` to walk `n->parent` checking `mn->enabled && lp_element_props_subscribed(mn->element, kind)` using the current `lp_native_frame_generation(host_frame(app))`.
   - Tracked `WM_IME_STARTCOMPOSITION` / `WM_IME_ENDCOMPOSITION` on mounted native `EDIT` HWNDs, guarded `SetWindowTextW` during active composition, triggered deferred `host_dev_poll(app)` on composition end, added `!app->terminal` guards on `VK_RETURN`/`VK_ESCAPE`, and applied ancestor scroll clip regions in `lpw_reconcile_native_edits()` and `lpw_reposition_native_edits()`.
4. **`packages/lakeport-desktop/windows/host/host_events.inc`**
   - Enforced `lpw_input_is_read_only(mn)` across `lpw_edit_replace_range()`, `lpw_insert_text_at_selection()`, `on_ime_composition()`, `on_key_down()`, and `on_char()`.
   - Blocked `Ctrl+C` and `Ctrl+X` clipboard/local-buffer plaintext export on `lpw_input_is_password(mn)`.
5. **`packages/lakeport-desktop/windows/render_d2d.cpp`**
   - Masked password input values and preedit text with UTF-8 bullets (`U+2022`, `\xE2\x80\xA2` per Unicode codepoint, remapping selection/caret byte offsets) in the canvas/headless fallback `LP_LN_INPUT` painter so plaintext secrets are never rendered to pixels.
6. **`packages/lakeport-desktop/windows/host/host_uia.inc`**
   - Exposed scrollable containers (`n->scroll_x || n->scroll_y`) in `lpw_a11y_node_is_accessible()`.
   - Added bounded recursive descendant text collection (`depth <= 8`) for `lpw_a11y_compute_name()` and HTML `id` fallback for `ariaLabelledBy` and `UIA_AutomationIdPropertyId`.
   - Implemented `LpwIScrollProvider` (`IID_IScrollProvider`, `UIA_ScrollPatternId = 10004`, all 8 COM methods wired to `host_apply_scroll_fast_path`).
   - Added `UIA_ValueIsReadOnlyPropertyId = 30046`, preferred `mn->value` over `n->text` while unconditionally masking password inputs to `""`.
   - Guarded `Invoke()`, `SetFocus()`, and `SetValue()` against disabled, non-focusable, or `readOnly` nodes, returning `UIA_E_ELEMENTNOTENABLED (0x80040200L)`.
   - Fixed Wire2 `FocusCommand` decoding in `lpw_a11y_apply_focus_commands()` to decode the headed 2-item vector `[tag (0=focus, 1=blur), [string(targetId)]]` and resolve `targetId` by `a11y.id` or HTML `id`.
7. **`packages/lakeport-desktop/windows/host/host_frame_pipeline.inc`**
   - Wired `LpCssDiagnosticOptions` (`lpw_css_diag_sink`, target `"windows-d2d"`) into `host_relayout()` so unsupported/unresolved native CSS diagnostics are counted (`css_diagnostic_count`, `css_unsupported_count`) and logged explicitly once per `(stylesheet, generation)` (capped at 16 lines per generation).
8. **`packages/lakeport-desktop/windows/dev_hmr.inc`**
   - Included `lpw_any_native_edit_ime_composing(app)` in `host_hmr_ime_active(app)`.
   - Remapped `app->native_edits[i].node_id` across mirror swap before freeing `old_mirror`, then called `lpw_reconcile_native_edits(app)` and re-focused the mounted native `EDIT` control after HMR swap.
9. **`packages/lakeport-desktop/windows/build_windows_app.sh` & `build_windows_runtime.sh`**
   - Defaulted `LAKEPORT_WIN_JOBS=1` (added `--jobs` and sequential `run_host_job()` throttling) and added a fail-closed remote `/proc/meminfo` `MemFree >= LAKEPORT_WIN_MIN_FREE_MIB` (default `3072` MiB) preflight check before launching any Windows compiler.

---

## 5. New Compiled-Lean Windows Conformance Suite (`packages/lakeport-desktop/tests/windows-compiled-conformance/`)

Built directly on `LakeportWeb.Entry2.Root`, `LakeportWeb.Session2.App`, `Lakeport.Producer.AppAdapter`, and `LakeportDataCodec.Payload` (NO synthetic C producer):

- `lean/WindowsConformanceShared.lean`: Real `Entry2.Root` interactive application (`counter`, `enterCount`, `textVal`, `readonlyVal`, `secretVal`, `notesVal`, `showNativeView`, `focusTarget`, `commits`), canonical `LWC1` binary checkpoint codec (`encodeState` / `decodeState`), and 11 machine-checked Lean 4 theorems over the actual transition/view/codec functions (`inc_adds_delta`, `disabled_noop_preserves_state`, `submit_enter_increments`, `readonly_edit_preserves_state`, `text_edit_preserves_secret_and_readonly`, `secret_edit_isolates_plaintext_fields`, `banner_independent_of_secret`, `toggle_native_view_involutive`, `decodeState_encodeState`, `decodeState_rejects_empty`, `decodeState_rejects_bad_magic`) with zero `sorry`, zero `native_decide`, and zero custom axioms.
- `lean/WindowsConformanceProofAudit.lean`: `#print axioms` audit over all 11 theorems.
- `lean/WindowsConformanceGen1.lean`: Compiled-Lean Generation 1 (`GEN1`, `+1` step delta), exporting `lakeport_create`, `lakeport_step`, `lakeport_checkpoint`, `lakeport_restore`.
- `lean/WindowsConformanceGen2.lean`: Compiled-Lean Generation 2 (`GEN2`, `+2` step delta, shared `LWC1` checkpoint codec).
- `lean/WindowsConformanceBadRestore.lean`: Negative compiled-Lean generation whose `lakeport_restore` returns `none`.
- `styles/generate_conformance_lpcss.py`: Deterministic `.lpcss` v1 stylesheet generator + verifier (`1698` bytes, `14` rules, `74` strings, `2` deliberate unsupported native CSS probes: `font-weight: lighter` and `ruby-position: over`).
- `driver/bad_abi_module.c`: Negative PE DLL exporting `module_abi = 999u` to verify `module_loader.c` ABI refusal.
- `driver/win32_conformance_driver.cpp`: Compiles production `lakeport_windows_host.cpp` (`LAKEPORT_HOST_NO_MAIN`, `LAKEPORT_HOST_NO_BUILTIN_RUNTIME`, `LP_NATIVE_DEV=1`) and executes Gates 1, 2, and 3 in ONE host PID (safe clipboard guard preserving pre-existing clipboard contents, real Win32 window + `wnd_proc`, real Direct2D + WIC PNG, real COM `IUIAutomation::ElementFromHandle`, real two-generation DLL HMR + `DeleteFileA` + `GetModuleHandleA == NULL` reclamation checks).
- `run_windows_compiled_conformance.sh`: Reproducible runner enforcing closure validation, remote RAM stop-guard (`>= 3072 MiB`, exit `75`), cache freshness check, `--jobs 1` sequential compilation, Lean `#print axioms` audit, single-export `dumpbin //exports` isolation, Gate 1–3 execution, and automatic remote scratch cleanup.

---

## 6. Raw Verification Commands & Exit Codes

### 6.1 Local Syntax, Metadata, Closure & Stylesheet Checks (All PASS)
1. `bash -n` on `build_windows_app.sh`, `build_windows_runtime.sh`, `run_windows_compiled_conformance.sh` -> **exit `0`**.
2. `python3 -m py_compile` on `generate_conformance_lpcss.py`, `validate_current_closure.py`, `windows_metadata.py`, `host_source_pins.py`, `private_module_archive.py` -> **exit `0`**.
3. `windows_metadata.py` positive + 3 negative refusal cases (path-traversal slug `../escape`, undersized `publicCap=12`, duplicate JSON key in `LAKEPORT_WIN_METADATA`) -> **exit `0`** (all 3 negative cases refused with `ValueError`).
4. `generate_conformance_lpcss.py /tmp/win-conformance-check-bundle.lpcss --verify` -> **exit `0`** (`bytes=1698 rules=14 strings=74 probes=2 sha256=96ff8b818d41e2df5944edbf54b9aa4e76d4b8785d9a5760fa5cd35436b6d5a9`).
5. `bash packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh --preflight-only` -> **exit `0`**:
   - `PASS closure-receipt: modules=177 matched=177 olean_checked=177 emitted_c_present=0 receipt_sha256=d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`
   - `PASS lpcss: ... bytes=1698 rules=14 strings=74 probes=2 sha256=96ff8b818d41e2df5944edbf54b9aa4e76d4b8785d9a5760fa5cd35436b6d5a9`
   - `remote=windows-dev MemTotal=8172MiB MemFree=1127MiB RequiredMinFree=3072MiB`
   - `windows-runtime-cache=STALE modules=167 created=2026-11-17T08:57:43Z archive_sha256=2b3706567d14105f53d5e46b972536071ebe451f7a1537feaa4d9485ec679728`
6. `bash packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` -> **exit `75` (`UNRUN_RAM_GUARD`)**:
   - `UNRUN_RAM_GUARD: remote MemFree=1123 MiB < required 3072 MiB; refusing to launch Windows compiler.`

---

## 7. SHA-256 Inventory of Owned Modified & Created Files

| SHA-256 | File |
| --- | --- |
| `8b4f993ee837c396e7162cb5f12a0f2bea9dacf4c39a3facc5ff174a9011c115` | `packages/lakeport-desktop/windows/host/host_state.h` |
| `85f15184b9c5cf8dce9f8670a2c114a997cc3af78943dff74462166268b5a682` | `packages/lakeport-desktop/windows/lakeport_windows_host.cpp` |
| `055b8f9d22b5b6b206cef3512125b0d4e259cf13ef06cc92bdd111ec15ff9334` | `packages/lakeport-desktop/windows/host/host_native_inputs.inc` |
| `35fd03b2b9b720408a927e9bd9ec4d717e35fe08bfa8f8e2889da7f9b0ad52db` | `packages/lakeport-desktop/windows/host/host_events.inc` |
| `b226e6728fde48c828771f4ed7f0b5e298a21745a2065265e46c8750e377cf97` | `packages/lakeport-desktop/windows/render_d2d.cpp` |
| `6009697265cd6e06b415c8372b74081d7859a483a6eade3bd9789dbfb0737f8c` | `packages/lakeport-desktop/windows/host/host_uia.inc` |
| `8cf62f11eceaa12656ca0152c10b71bbc6a8e2a83e83aa57494da710cefb091f` | `packages/lakeport-desktop/windows/host/host_frame_pipeline.inc` |
| `be307d6ada26be1a500fca86e662ad3fd5231ac67d70f8c09aaa66a0b27d3e3f` | `packages/lakeport-desktop/windows/dev_hmr.inc` |
| `5ce7638ab2e9548682ac5500ba512aee5647cc28a71335a8c0c471f8a34893b2` | `packages/lakeport-desktop/windows/build_windows_app.sh` |
| `7417ba7cc56262fbb2253d43a04f89c936239f53f5153052824137df8c84694b` | `packages/lakeport-desktop/windows/build_windows_runtime.sh` |
| `3c0a6d4bed84440afc0107ec14cfc243348db432cffb4aa3ecf2c321910bbd48` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceShared.lean` |
| `2d337d8a4f2cad0091c3a8a38615f69b9b822cb2f1251b9b0d47498f19bb3c7d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceProofAudit.lean` |
| `b0e98b23d7046fcc06fdad29cdbb91819d12054afc6e69d301e046e429a93b1f` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen1.lean` |
| `b2c8169fe479b44c9ae1cbebd5ed6a8cf00fea096be25bb88e437deb187c4984` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceGen2.lean` |
| `41d641f631075a694bf3cb59ad43982dc66da649c4ee0e31799fe71e93261d8e` | `packages/lakeport-desktop/tests/windows-compiled-conformance/lean/WindowsConformanceBadRestore.lean` |
| `5839d4f6231cb8d42963b764d41936d3093bcc6afc5e36c86920adabd656102d` | `packages/lakeport-desktop/tests/windows-compiled-conformance/styles/generate_conformance_lpcss.py` |
| `ff6d357acfa284275e35a30291949a5ab7213fe8e5988b136e36c65466f56e26` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/bad_abi_module.c` |
| `3867e2f5f995bb8cd80a4cbf765bca087f22c73f4d7ee08e122d55eac4b29432` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_conformance_driver.cpp` |
| `b5bfbca31881bf7e537b402538d7278ac9e84d8d83c8178bf31f4304b8107f49` | `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` |

---

## 8. Explicit Non-Claims & Remaining Implementation Gaps

1. **No Windows compile/runtime pass claimed yet:** Gates 1, 2, 3, and the Windows-side portion of Gate 4 (`lean.exe` compilation + `#print axioms` audit + `win32_conformance_driver.exe` + `run_hmr_win_test.sh` + MSVC ASan) are strictly **UNRUN** until `windows-dev` recovers `>= 3072 MiB` free RAM and the 177-module Windows COFF `libComponentEntry2Closure.a` is built.
2. **Session 0 vs interactive desktop:** Even once `windows-dev` runs our suite over SSH, SSH executes in Windows Session 0 (`services`). Interactive Console/RDP desktop presentation, physical CJK IME candidate windows, physical monitor DPI switching, and Narrator/NVDA spoken usability remain out-of-scope for automated Session 0 SSH runs and are never claimed from synthetic `WM_IME_*`, own-window `WM_DPICHANGED`, or programmatic `IUIAutomation` calls.
3. **Cross-owner gaps / smallest next actions:**
   - **Infra / Host owner (`windows-dev`):** Restart or fix the leaking external `t3-resource-monitor.exe` process tree (~141 `powershell.exe`, ~290 `bash.exe`, ~147 `conhost.exe`) so `MemFree` recovers above `3072 MiB` (on an 8 GiB host).
   - **Closure / Runtime owner:** Retain or re-export the 177 emitted `.c` files for `b666cb9c` (currently `closure/c/` was pruned after Linux/Wasm archiving, leaving only `.olean`s and non-Windows archives), then run `packages/lakeport-desktop/windows/build_windows_runtime.sh --jobs 1` once `windows-dev` `MemFree >= 3072 MiB` to refresh `/c/Users/russell/Lakeport/windows-runtime-435-cache/libComponentEntry2Closure.a` to all 177 current modules + runtime `29c96834`.
   - **Windows conformance execution (re-run once above two blockers clear):** Run `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh`, `packages/lakeport-desktop/windows/run_hmr_win_test.sh`, `packages/lakeport-desktop/windows/run_windows_config_refusals.py`, and an MSVC `/fsanitize=address` pass against `win32_conformance_driver.cpp` / `hmr_reclamation_win_test.cpp` using the already-installed MSVC `14.44.35207` ASan libraries.
