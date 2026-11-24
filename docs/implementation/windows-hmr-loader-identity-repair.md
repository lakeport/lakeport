# Windows Dev-HMR Loader Identity Repair & 221-SDK Acceptance (`79bd36ad` -> `t3/windows-hmr-loader-identity`)

- **Date (UTC):** 2026-11-23
- **Base Commit:** `79bd36ad` (incorporating `639f0fc9` / `64c031c4`)
- **Review Branch (local only; unpromoted):** `t3/windows-hmr-loader-identity`
- **Owned Scope Enforced:** Strictly `packages/lakeport-desktop/windows/dev_hmr.inc`, `packages/lakeport-desktop/tests/windows-compiled-conformance/**`, this unnumbered note, and a factual addendum in `docs/implementation/windows-hmr-runtime-review.md`. Zero edits to C ABI, shared canonical C (`module_loader.c`, `lakeport.h`, `lakeport_runtime.c`), Lean renderer/SDK, CLI, storage, other hosts, workflows, root config, protected toolchains, old 177-module COFF cache, or prior receipts.
- **Target Windows Host:** `windows-dev` (Session `0`, `MemFree >= 3,072 MiB` checked before every remote compile/test; strictly sequential `--jobs 1` / `-P 1`).

---

## 1. Independent BEFORE-Fix Reproduction of Parent §5 Objections

Against unmodified `79bd36ad` `packages/lakeport-desktop/windows/dev_hmr.inc` (`sha256 = 35693dc0ff901c987e8b1b2fbbed9a2b888d81ed8f151c3be37e75685eed4b65`), all four failure modes were reproduced safely on `windows-dev` using owned environment-variable markers and intentionally invalid `module_abi` values (`0xBAD00001..0xBAD00004`) so `module_loader.c` refused before any candidate activation.

- **Retained BEFORE receipt log:** `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-loader-identity-20261123/before-repro/before-repro.log`

| Gap | Fixture | Exact BEFORE Outcome on `79bd36ad` |
| --- | --- | --- |
| **1A: Shape-only TLS callback check** | `neg_tls_callback_matching_shape.dll` (`cb_count=2`, `raw_len=8` all-zero bytes, `zero_fill=0`, `gs58=0`, imports `libInit_shared.dll`, `sha256 = dd37df192f2ade5d...`) | `inspect_admitted=1`, `cb1_fired=1`, `cb2_fired=1` (`LPW_NEG_MATCHING_SHAPE_CB1` and `CB2` both executed during `LoadLibraryExW` before `module_abi` refusal). |
| **1B: Real MinGW `tlssup.o` + `.CRT$XDB` dynamic TLS ctor** | `neg_mingw_xd_ctor.dll` (MinGW-linked with real `__dyn_tls_init`/`__dyn_tls_dtor` + `.CRT$XDB` entry, `sha256 = a0e90bf3ba3631bf...`) | `inspect_admitted=1`, `dll_loaded=1`, `xd_ctor_fired=1` (`LPW_NEG_MINGW_XD_CTOR` executed on thread attach). |
| **2A: Already-loaded wrong `libInit_shared.dll`** | Preloaded owned wrong `libInit_shared.dll` (`sha256 = 9542a58f5b483ff9...`) from a separate directory while real pinned `da779e21...` sat beside `neg_wrong_rt_consumer.dll` | `wrong_preloaded=1`, `inspect_admitted=1`, `wrong_rt_bound_and_called=1` (Windows loader bound imports to the already-loaded wrong DLL and executed `LPW_WRONG_INIT_SHARED_CALLED=1`). |
| **2B: Inspect-to-load TOCTOU replacement** | Valid candidate inspected (`lpw_dev_inspect_candidate_pe_tls` closed its handle), replaced via `MoveFileExW(..., MOVEFILE_REPLACE_EXISTING)` with `neg_toctou_marker.dll` before `lp_dev_module_load` | `inspect_admitted=1`, `replace_succeeded=1`, `replace_err=0`, `replaced_dll_executed=1` (`LPW_TOCTOU_REPLACED_LOADED=1` executed in `DllMain`). |

---

## 2. Repair Architecture (`packages/lakeport-desktop/windows/dev_hmr.inc`)

### 2.1 Toolchain-Bound MinGW CRT TLS Callback & `.CRT$XD*` Table Classifier

Derived directly from read-only inspection of the pinned Lean 4.35.0 Windows toolchain archive `lib/libmingw32.a` (`sha256 = 0892dac181bb2c587ac8bfe34bdd0418074e07f997aa8807b1c22986d4baf71e`):

- `lib64_libmingw32_a-tlssup.o` (`sha256 = 0825c171522522552bda4ebed1190f20e309825050421494cfa5feb952cba57f`)
- `lib64_libmingw32_a-tlsthrd.o` (`sha256 = 9de3618092bf5ac4953c742e16636f6ac41eafe04ef670e6d446528ef15250cc`)

When `cb_count > 0`, `lpw_dev_inspect_and_lock_candidate` requires the structural pre-check (`imports_lean_init_shared && raw_len == 8 && zero_fill == 0 && gs58_total == 0 && cb_count == 2`) **and** invokes `lpw_dev_verify_pinned_mingw_crt_tls_callbacks`, which verifies:

1. **Callback table bounds & relocations:** Both callback VAs are inside the PE64 image and both callback table slots carry valid `IMAGE_REL_BASED_DIR64` base relocations (or match un-relocated bounds) with no malformed pointers.
2. **JMP-thunk unwrapping (`lpw_pe_unwrap_jmp_thunk`):** Follows up to 4 bounded relative `E9 rel32` thunks in executable non-relocated code (rejecting non-executable targets, cycles, or unexpected relocations).
3. **`cb[0]` == pinned `tlssup.o` `__dyn_tls_init`:** Exact `0x69` bytes with only its 5 known `REL32` displacement slots (`{0x09, 0x25, 0x2C, 0x53, 0x65}`) zero-masked hashing to SHA-256 `9cc80c4a60da2b901395a9bbab5301dcf42bf3f01406ae454a8d07e2c3254f01`, with zero unexpected `.reloc` entries overlapping its body.
4. **Empty `.CRT$XD*` table (`[__xd_a, __xd_z)`):** Resolves `__xd_z` (`disp32` at `+0x25`) and `__xd_a` (`disp32` at `+0x2C`). Requires `xd_a <= xd_z`, bounded 8-byte alignment, zero `.reloc` entries inside `[__xd_a, __xd_z)`, and all bytes zero (handling both ICF-merged `xd_a == xd_z` and unmerged zero-only tables while rejecting any `.CRT$XDB` dynamic TLS initializer).
5. **`cb[1]` == pinned `tlssup.o` `__dyn_tls_dtor`:** Exact `0x12` bytes with its 2 `REL32` slots (`{0x05, 0x0D}`) masked hashing to `9e30f6bb2c1b57817000e38893f86d82df55375d34a75eade335b96c680c40fe`, and both `je` targets resolving (through optional thunks) to the exact same `helper_rva` as `cb[0]`'s tail-jump at `+0x65`.
6. **Shared helper == pinned `tlsthrd.o` `__mingw_TLScallback`:** Exact `0x192` bytes with its 31 `REL32` slots masked hashing to `2c0a9909c1fb07945af34bbc7998bcd6fb88cee5fc3bb76ef9c4a1359ea6887b`, plus exact verification of its 4-entry `.rdata` switch jump table (`jt_rva + rel == helper_rva + {0x24, 0xFB, 0x8F, 0x99}`, zero relocs) and its `_fpreset` target (`DB E3 C3` = `fninit; ret`, zero relocs).

**Classifier Boundary (Explicit):** This is a **toolchain-bound structural + masked-instruction & table classifier** for the pinned Lean 4.35.0 MinGW CRT runtime. It is **not** a universal x86-64 opcode proof, static analyzer, or hostile-DLL sandbox. Any unknown C++ dynamic TLS constructor, user `.CRT$XL*`/`.CRT$XD*` callback, or toolchain drift fails closed before `LoadLibraryExW`.

### 2.2 Already-Loaded `libInit_shared.dll` Identity & Locked Inspect-to-Load Lifetime

1. **Deny-write / deny-delete handle locking (`LpDevLockedModule`):**
   - `lpw_dev_inspect_and_lock_candidate` opens the candidate DLL (and, when `libInit_shared.dll` is imported, the sibling app-local `libInit_shared.dll`) with `CreateFileW(..., GENERIC_READ, FILE_SHARE_READ, ...)` — denying write, delete, and rename on both files (and blocking parent-directory rename on NTFS while open).
   - All PE64 inspection and SHA-256 hashing reads directly from those open handles (`lpw_dev_read_from_handle`).
   - Canonical final DOS paths are resolved from the open handles (`GetFinalPathNameByHandleW`, normalizing `\\?\` / `\\?\UNC\`, forward slashes, `..`, spaces, and Unicode such as `café-λ`) for `lp_dev_module_load`.
   - `host_admit_module_styled` holds `LpDevLockedModule` open across `old->hmr_save(...)` and `lpw_dev_load_locked_module(...)`, releasing handles on every refusal or completion path.
2. **Pre-checkpoint / pre-load already-loaded runtime mapping verification (`lpw_dev_verify_loaded_init_shared_mapping`):**
   - Before `hmr_save`, `LoadLibraryExW`, or effect cancellation, checks both `GetModuleHandleExW(0, L"libInit_shared.dll", ...)` and a full `K32EnumProcessModules` sweep across all process modules (no extra `psapi.lib` required; `PSAPI_VERSION=2` binds to `kernel32`).
   - Refuses if more than one `libInit_shared.dll` mapping exists, if loader handle disagrees with `K32EnumProcessModules`, if the loaded mapping's backing file fails to hash to the pinned SHA-256 (`da779e21...`), or if the in-memory PE64 DOS/NT/section headers or non-relocated executable (`.text`) / `.buildid` sections differ byte-for-byte from the verified pinned runtime bytes.
3. **Post-load identity verification (`lpw_dev_verify_post_load_identity`):**
   - Immediately after `LoadLibraryExW` (while the `FILE_SHARE_READ` handles are still held), verifies the loaded candidate's backing file `BY_HANDLE_FILE_INFORMATION` (`dwVolumeSerialNumber`, `nFileIndexHigh/Low`, `nFileSizeHigh/Low`) and in-memory PE64 header fields match the locked file, and verifies `libInit_shared.dll` either equals the verified preloaded `HMODULE` (reuse case) or matches the locked app-local `BY_HANDLE_FILE_INFORMATION` (fresh load case) + PE64 header fields. On mismatch, discards via `lp_dev_module_discard_uninitialized`.

**OS Loader / Path / Handle Trust Boundary (Explicit):** Windows `LoadLibraryExW` takes a filesystem path rather than a file handle (`CreateFileW`). Holding `FILE_SHARE_READ`-only handles across inspection, `hmr_save`, and `LoadLibraryExW` plus post-load `BY_HANDLE_FILE_INFORMATION` and PE header checks closes deterministic in-place overwrite, rename, delete, and parent-directory rename races on local NTFS volumes under ordinary user privilege. The Windows OS loader, NTFS share-mode enforcement, reparse/junction/admin filesystem privilege, admitted native DLL `DllMain`/code, and host C/C++ glue remain part of the explicit trusted boundary; this is **not** a native code sandbox.

---

## 3. Executed Verification Evidence

### 3.1 Core 177-Module Closure Run (`core-run4`)

- **Receipt log:** `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-loader-identity-20261123/core-run4/run-20261123T031106Z-1545640.log`
- **Closure/cache:** Unmodified 177-module COFF cache `a0a4d327...` (`--closure-source-root /home/ubuntu/.t3/worktrees/lakeport/t3-4a53839b`), `verify_windows_provenance.py` (`4ad3898b...`, unmodified).
- **Results:**
  - `PASS [ALL] windows_compiled_conformance checks=141 pid=33940 session=0` (`BadRestore`, `Gen1`, `Gen2` all `unmapped=1 deleted=1 pinned=0/16`)
  - `PASS [NEG_HOST_TLS]` (`offset=0x810 > max=0x40`)
  - `PASS [LOADER_IDENTITY_WRONG_PRELOADED] checks=21 pid=15412` (`gen2 admit=0 hmr_save_calls=0`, `consumer admit=0 hmr_save_calls=0 wrong_called=0`, timer/focus/cursor/scroll/epoch untouched, clean load succeeds after unloading wrong DLL)
  - `PASS [LOADER_IDENTITY_FRESH_UNICODE_REUSE] checks=17 pid=29428` (fresh load in `stage café λ 1` mixed-slash path -> swap to `stage café λ 2` reusing verified pinned `libInit_shared.dll`, Gen1 unmapped & deleted, `pinned=0`, `GEN2 c=3`)
  - `PASS [ALL_NEGATIVE_ACCEPTANCE] checks=291 pid=17852`:
    - Group B: `neg_tls_callback_matching_shape.dll` refused before `LoadLibraryExW` (`callback[0] does not match pinned MinGW CRT __dyn_tls_init identity`), `neg_mingw_xd_ctor.dll` refused before `LoadLibraryExW` (`dynamic TLS initializer in .CRT$XD* (reloc rva=0x3498)`), owned markers `CB1`/`CB2`/`XD_CTOR` never set, live Gen1 untouched.
    - Group E2 (deterministic TOCTOU): `hook_calls=1 errs=[5,32,32,32,5,32,32,32,5] replaced_loaded=0` — all 9 replace/rename/write/delete attempts on candidate, app-local `libInit_shared.dll`, and parent Unicode dir (`toctou dir café-λ`) deterministically blocked with `ERROR_ACCESS_DENIED (5)` / `ERROR_SHARING_VIOLATION (32)` while the inspected Gen2 swap succeeded and retired Gen1 cleanly (`pinned=0`).
  - `PASS axiom-audit: theorems=11 allowed_axioms=['Classical.choice', 'Quot.sound', 'propext']`

### 3.2 MSVC `-W4` Plain + `/fsanitize=address` & 120-Swap Soak

- **Receipt log:** `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-loader-identity-20261123/msvc-asan/msvc-asan.log`
- `lakeport_windows_host.cpp` (`prod` + `-W4 LP_NATIVE_DEV=1`): **PASS** (zero `-W4` warnings in `dev_hmr.inc` aside from 3 `C4505` unreferenced-internal-function notices for test-driver helpers).
- `lakeport_windows_host.cpp` (`-fsanitize=address -Zi` `prod` + `LP_NATIVE_DEV=1`): **PASS**.
- `hmr_reclamation_win_test.exe` 120-swap soak: plain **PASS** (`deleted_all_dlls=true ws@20=5196KB ws@120=5208KB`); ASan **PASS** (`deleted_all_dlls=true ws@20=24584KB ws@120=59700KB`).

### 3.3 Secondary Gate: Current 221-Module SDK Windows Component Acceptance

- **Read-only SDK inputs (unmodified):**
  - Source checkout: `/home/ubuntu/.t3/worktrees/lakeport/t3-4d640d7a` (`HEAD = 22be75c7907fe073af455c24bc2306361d1978e0`)
  - Closure receipt: `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` (`sha256 = 7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd`, `221` modules)
  - Toolchain overlay: `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board-task/toolchain.json` (`sha256 = 7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f`)
  - `validate_current_closure.py` validated all 221 sources, emitted C files, tools, and upstream `.olean`s with zero edits.
- **New task-owned remote COFF cache (preserving old 177 cache untouched):**
  - Path: `/c/Users/russell/Lakeport/windows-runtime-435-cache-221-t3-ef57bd45`
  - Build receipt: `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-loader-identity-20261123/sdk221-cache-build/build.log` & `manifest.json`
  - Compiled `221` objects sequentially (`-P 1` in `179s`), `leanc equivalence on Lakeport.App.Aggregate.c: identical`, `cache_key = b281626b342782a1fa52e896895f096a2f40182befe275daed95a0d185b36a4d`, `libComponentEntry2Closure.a` (`13,668,986` B, `sha256 = 329f2a9d887ff860079b88aee3724bdb2eb87b5bce659841f1c4c07fee3a17f4`, `221/221` AMD64 COFF `0x8664` members inspected by unmodified `verify_windows_provenance.py` `4ad3898b...`).
  - Old 177-module COFF cache `/c/Users/russell/Lakeport/windows-runtime-435-cache/libComponentEntry2Closure.a` confirmed untouched (`sha256 = a0a4d327a70d2d27167a63f33418682cf1363e60485fbc9a3f9f20b41cd8b3e7`).
- **221-SDK full conformance + loader-identity + negative acceptance receipt:**
  - Receipt log: `/home/ubuntu/.cache/lakeport/tasks/windows-hmr-loader-identity-20261123/sdk221-run1/run-20261123T032238Z-1557502.log`
  - `windows-runtime-cache=CURRENT modules=221 formats={'COFF': 221} inspector_sha256=4ad3898b2fb4c58e`
  - Built 221-SDK DLLs (all single-export `lp_dev_module_api`, `UNRESOLVED_IMPORTS 0`):
    - `gen1.lpdev.dll`: `2,319,872` B, `sha256 = 6c6a07407afedc10846ac7a87850c011b36f098424a85608866547b7ffe81ccc`
    - `gen2.lpdev.dll`: `2,319,872` B, `sha256 = 02010da132aaca1585a07daae31b16b306ce8351029495f5c20c2db462f9f8b5`
    - `bad_restore.lpdev.dll`: `2,313,728` B, `sha256 = 5e61ee37dd9898d80c021ea30e27ed8b2bf682a4d23aa450126a6083f081858e`
  - `PASS [ALL] windows_compiled_conformance checks=141 pid=28356 session=0` (`BadRestore`, `Gen1`, `Gen2` all `unmapped=1 deleted=1 pinned=0/16`)
  - `PASS [NEG_HOST_TLS]` (`offset=0x810 > max=0x40`)
  - `PASS [LOADER_IDENTITY_WRONG_PRELOADED] checks=21 pid=28840`
  - `PASS [LOADER_IDENTITY_FRESH_UNICODE_REUSE] checks=17 pid=36388`
  - `PASS [ALL_NEGATIVE_ACCEPTANCE] checks=291 pid=9192` (`Group E` 20 swaps `pinned=0`, `Group E2` TOCTOU `errs=[5,32,32,32,5,32,32,32,5] replaced_loaded=0`, `Group F` cap-16 pre-check)
  - `PASS axiom-audit: theorems=11 allowed_axioms=['Classical.choice', 'Quot.sound', 'propext']`
- **Post-run `windows-dev` state:** `MemFree = 5,333 MiB`, `/c` `84 GiB` free (`59%` used), `/c/Users/russell/Lakeport/win-conformance/` empty.

---

## 4. Owned Source File SHA-256 Inventory (Bound to Receipts)

| SHA-256 | File |
| --- | --- |
| `51b8f4ed32ad1889983bb2198edb92345d3f942269d4e21c7d8bef9133d8cd90` | `packages/lakeport-desktop/windows/dev_hmr.inc` |
| `23d0d73839f00355d07074c9aa361e4efaefaab5bc15b5b7bbf94ba7aede75fb` | `packages/lakeport-desktop/tests/windows-compiled-conformance/run_windows_compiled_conformance.sh` |
| `aa0a0f0c9f76e4a69016e7e80de5def80468c7e254f7f7b378f549f4e9e58639` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_hmr_negative_acceptance.cpp` |
| `3e36d3e78a73dc97800c3815fa66b0280cf09131ca9aabda33bf506cf4b4d5f1` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/win32_hmr_loader_identity_probe.cpp` |
| `d37dc3122f578a453467587ca86a1e64fa3dcd7f5200fec4290cf469cf22f6c2` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_tls_callback_matching_shape.c` |
| `85a92edf576f6e2f20262b3b45651f7fe44f1a7392b14c140a1c18bd73489ea9` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_mingw_xd_ctor.c` |
| `794c0159145627cbd11e036ff4f6fa567bcf633089c9d5bb95b05ef7310a122f` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_wrong_init_shared.c` |
| `96a694fdddc048d8db41ac4a77425139be75015512db6b97b50707e68fe744da` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_wrong_rt_consumer.c` |
| `c33ef7f6a0c2c1213c70c0395fefd8949c75948d030e021564985f03434ac746` | `packages/lakeport-desktop/tests/windows-compiled-conformance/driver/neg_fixtures/neg_toctou_marker.c` |
| `4ad3898b2fb4c58ecb37901aa744d5368be182c4dfd7b68cb3ebc550386543c2` | `packages/lakeport-desktop/tests/windows-compiled-conformance/verify_windows_provenance.py` (unmodified) |

---

## 5. Explicit Non-Claims & Preserved Boundaries

- **No hostile-DLL sandbox or universal x86-64 proof:** The callback verifier is a toolchain-bound structural + masked-instruction & table classifier for the pinned Lean 4.35.0 MinGW CRT (`tlssup.o` / `tlsthrd.o`). Admitted native DLL `DllMain` / exported runtime code, Windows OS loader internals, NTFS handle/share semantics, and host C/C++ glue remain part of the explicit trusted boundary.
- **Lean kernel proofs vs native runtime:** The 11 kernel-checked Lean 4.35.0 theorems (`propext`, `Classical.choice`, `Quot.sound`) prove pure application state-transition and HMR codec properties only, not `dev_hmr.inc`, PE parsing, Win32 file locking, or `LoadLibraryExW`/`FreeLibrary`.
- **Session 0 vs interactive desktop:** All `windows-dev` tests ran in non-interactive Session `0` with D2D DC-target software fallback; physical monitor DPI hot-plug, DXGI swapchain presentation, physical CJK IME candidate windows, and Narrator/NVDA usability remain unverified by Session 0 automation.
- **Production static-link policy & byte-only APIs preserved:** Unchanged.
- **No Main promotion authority / no push / no PR / no merge / no deploy:** Committed locally on `t3/windows-hmr-loader-identity` only.


## 6. Parent integration review

Integrated on the audit branch as `2251f400`. Parent checked all ten source digests above, the four explicit before-fix counterexamples, and completion markers in both the 177- and 221-module runs (141 conformance, 21 wrong-preloaded-runtime, 17 fresh Unicode/reuse, and 291 negative checks). The normal twenty-swap unload/delete and nine blocked replacement attempts are present in the raw logs. Parent revalidated the recorded current-221 remote provenance JSON and eleven-subject axiom audit with the unchanged verifier, and reran six lightweight provenance/format/axiom negative groups plus shell syntax checks; all pass.

This parent pass did not run fresh Windows compilers or regenerate the remote probe. It verifies retained source and operational evidence; Session 0, admitted native code, NTFS/loader semantics and the non-sandbox classifier boundary remain as stated above. The cache and source identities still precede the separately prepared tail-recursive renderer patch.
