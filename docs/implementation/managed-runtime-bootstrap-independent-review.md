# Managed-Runtime Bootstrap & Embedded-Contract Build — Independent Review

## 1. Executive Disposition & Review Scope

| Target | Commit(s) | Disposition | Summary |
| --- | --- | --- | --- |
| Embedded-contract incremental-build fix | `d0337a3b` | **APPROVED** | `test_embedded_contract_build.py` passes (`0.351s`); `build.sh` byte-digest stamp (`Setup.contract.sha256`), downstream/`Main` invalidation, and build receipt source-closure hashing are sound. Native Windows `build.ps1` execution remains **UNRUN**. |
| Managed-runtime bootstrap candidate | `9f809d65` (root cherry `e2666298`) | **FIX REQUIRED — DO NOT PROMOTE AS-IS** | All 6 parent review challenges are confirmed (5 critical/high defects in `Setup.lean` / `runtime-bundle-contract.json` + empirically reproduced archive-magic bypass and `/dev/shm` symlink bypass in `scripts/release/package-cli.sh`). |

### Bounded Review Scope
This review is strictly a **source and lightweight operational review** conducted in isolated worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-60bcaac1` (branch `t3/review-runtime-bootstrap`, base HEAD `d0337a3b`). Per task constraints:
- **Executed**: source audit of owned files, `bash -n`, `python3 -m py_compile`, `test_embedded_contract_build.py`, controlled Python archive and `/dev/shm` fixture reproduction against `scripts/release/package-cli.sh --runtime-only`, new pure-Python/bash packager regression suite (`test_runtime_bundle_packager.py`), and `git apply --check` verification of proposed repair patches.
- **NOT Executed (intentionally excluded from this wave)**: Lean compiler / Lake / `lakeport-cli/build.sh` compilation, C compilers, `emcc`, SDK builds, kernel proof checks on `setup_admission_proofs.lean`, `setup_managed_runtime_test.py` CLI execution, browser/device jobs, or waiting on renderer task `29757aef-d005-4181-b8c6-64905cb8561f`.
- **Commit discipline**: Zero uncompiled Lean edits (`Setup.lean`, `runtime-bundle-contract.json`, `setup_admission_proofs.lean`) are committed. Proposed Lean/contract/proof repairs and companion CLI test repairs are preserved as validated patch files under `/home/ubuntu/.cache/lakeport/tasks/review-runtime-bootstrap-20261123/patches/`. Only independently verified lightweight operational/test fixes (`scripts/release/package-cli.sh`, `packages/lakeport-cli/tests/test_runtime_bundle_packager.py`) and this review note are committed.

---

## 2. Reviewed Artifacts, Digests & Environment Provenance

### Reviewed Source Files (at base HEAD `d0337a3b`, prior to operational fixes)
- `packages/lakeport-cli/src/LakeportCli/Setup.lean` (2,323 lines) — SHA-256: `50227205d525b5c296f853ca94aa8cf3f0e59a0b8455f6369b4e21f1e106ffd9`
- `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json` — SHA-256: `238e7da41ffee08a762a8dda17b837cdfcaf428653317b3cdf4152ba76d91f13`
- `packages/lakeport-cli/tests/setup_admission_proofs.lean` (364 lines) — SHA-256: `a32bd3d8687fab5896ae4df1fe2e8b56204f189bd2f37856daf1902dd2e37a63`
- `packages/lakeport-cli/tests/setup_managed_runtime_test.py` (823 lines) — SHA-256: `05ba30579c6505c4d631ad677cb749544c6f919eb591e2deec79d8ed36455ff8`
- `packages/lakeport-cli/build.sh` — SHA-256: `400a72fbc14af131e3cacbcc0f5c55070e8319b09a568dbf827832dfcb213e31`
- `packages/lakeport-cli/build.ps1` — SHA-256: `777ab4f34af821c7528d863fbccbb167f200d93237c553fd622942467515d7ad`
- `scripts/release/package-cli.sh` (post-fix committed version) — SHA-256: `52e24b1053a270e5b2f4cfa10a9179ac27290f7eaefa60eb8fdda38d2021827c`

### Prebuilt Binary & Historical 220 Artifact Verification
1. **Prebuilt author binary MISSING**: `/home/ubuntu/.cache/lakeport/tasks/setup-bootstrap-repair-20261123/bin/lakeport` (reported SHA `74c48f348b6b991fc153240dd5f360610667f556dc04e9ce7c90a53979780773`) does **not exist on disk**. Only `fast-summary.json` (SHA-256 `cba3c0ff6b89b884cb88be88950d26685bdaacf7dbfac3b8d9dfce4d571f5d6f`) remains, recording pre-pure-kernel-reduction `--skip-full-build` Tests 1–5 only. No CLI execution claims are inherited from that historical artifact.
2. **Historical 220 closure & SDK source (read-only)**:
   - Closure receipt `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/receipt.json`: verified intact, `1,671,344` bytes, SHA-256 `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8`.
   - Read-only matching 220 SDK worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-aad236e4`: clean at `44145305e15bea4507df7af2e970fccc84f2b3db`. Does **not** match current renderer 221 root sources; used strictly for packager fixture testing.
   - Real 220 Wasm archive census (empirically inspected directly from the read-only 220 closure/webrt/em-cache overlay): all **9** required `.a` archives contain **2,695** object members in total, **100%** of which begin with WebAssembly v1 magic `\x00asm\x01\x00\x00\x00`:
     - `libComponentEntry2Closure.a`: `220` Wasm v1 members (exact 1:1 bijection with `receipt["modules"]` `<mod>.o`)
     - `libStd.a`: `494` | `libInit.a`: `653` | `libleanrt.a`: `34` | `libuv.a`: `31`
     - `libc.a`: `1023` | `libc++-noexcept.a`: `49` | `libc++abi-noexcept.a`: `16` | `libcompiler_rt.a`: `175`
   - `closure/lib/` contains `.olean` (220), `.olean.private` (1), `.olean.server` (1), `.ir` (1), `.ir.sig` (1).
3. **Host resource telemetry**: `MemAvailable` ~46.15 GiB, min finite-ancestor cgroup headroom 28.68 GiB (`app-t3code-agents.slice`), disk free 39.95 GiB on `/home/ubuntu/.cache/lakeport`, `/proc/vmstat` `oom_kill` = `11` (unchanged throughout review). Zero `/dev/shm` writes.

---

## 3. Audit of `d0337a3b` (Embedded-Contract Incremental-Build Fix)

- **Executed**:
  - `python3 -m unittest -v packages/lakeport-cli/tests/test_embedded_contract_build.py` — **PASS** (`0.351s`, recording-compiler test validates byte-digest invalidation even with preserved `mtime`).
  - `bash -n packages/lakeport-cli/build.sh` — **PASS** (exit `0`).
- **Source audit**:
  - `packages/lakeport-cli/build.sh`: computes SHA-256 of `src/LakeportCli/runtime-bundle-contract.json`, compares against `Setup.contract.sha256` stamp, forces `Setup.lean` recompile when the digest differs regardless of `mtime`, writes the stamp only **after** `lean` exits `0`, sets `any_rebuilt=1` to invalidate downstream modules + `Main`, and includes the JSON file in the native build receipt `source_closure_sha256`.
  - `packages/lakeport-cli/build.ps1`: unconditionally compiles all Lean modules on every invocation and hashes generated C files by SHA-256 (immune to stale `include_str` incremental builds, though actual Windows execution is **UNRUN**).
- **Verdict**: **APPROVED**. No edits needed to `build.sh` or `build.ps1`.

---

## 4. Challenge-by-Challenge Review Findings (`9f809d65` / `e2666298`)

### Challenge 1: Transaction Journal Recovery, Rollback Fidelity & Destructive Path Validation
**Status: CONFIRMED — CRITICAL (Source Audit)**

1. **Swallowed errors and unconditional journal deletion** (`Setup.lean:1343-1406`):
   - `recoverInterruptedTransaction` returns `IO Unit`, catches and discards all restoration exceptions (`catch _ => pure ()`), ignores `rm` process exit codes, and **unconditionally runs `rm -f .runtime-tx-journal.json` at line 1405** — even when the journal is malformed/unreadable JSON or when restoration of `runtime`, `repo`, or `toolchain.json` failed.
   - In `activateStagedRuntimeTransaction` (`Setup.lean:1557-1591`), the rollback `catch` block swallows restoration failures and unconditionally returns `"transactional runtime activation failed and was rolled back: ..."` even if rollback partially failed.
2. **Asymmetric prior-absent state restoration** (`Setup.lean:1357-1405`, `1557-1591`):
   - `prev_runtime_kind == "none"` is completely unhandled in `recoverInterruptedTransaction`: an interrupted fresh install leaves the uncommitted `runtime` symlink and `new_generation_dir` active, then deletes the journal.
   - Prior absent `repo` (`prev_repo_target == ""`) is never removed during journal recovery; and in rollback, `repo` is only removed when `prevRuntimeKind == "none"`, leaving a stale `repo` symlink when upgrading a legacy `runtime` directory/symlink that previously had no `repo` symlink.
   - Prior absent `toolchain.json` (`prev_config_backup == ""`) is never cleaned up when a crash happens at `repo_swapped` after `toolchain.json` was newly written.
3. **Unvalidated destructive paths in journal** (`Setup.lean:1394-1404`):
   - `recoverInterruptedTransaction` passes raw `new_generation_dir` directly to `rm -rf` (`Setup.lean:1399`) and raw `prev_config_backup` directly to `rm -f` (`Setup.lean:1404`) with **zero schema, phase, or `tcDir` confinement validation**. A corrupted or tampered journal can delete arbitrary paths outside `LAKEPORT_HOME/toolchains`.
   - When `runtime` is a dangling symlink pointing at `newGenDir`, `IO.FS.realPath runtimePath` throws (`activeReal? = none != newReal?`), permitting `rm -rf` of a still-referenced generation.
4. **Proposed repair** (in `setup-bootstrap-review-repairs.patch`):
   - Introduce schema `lakeport.runtime-tx-journal/2` storing only safe single-component child names (`new_generation_name`, `prev_runtime_backup_name`, `prev_config_backup_name`) and explicit prior-state fields (`prev_runtime_kind`, `prev_repo_kind`, `prev_config_existed`), with pure fail-closed validation (`validateTxJournalPure`) confining every path strictly inside `tcDir` / `runtime-generations`.
   - `recoverInterruptedTransaction` returns `IO (Except String Unit)`, restores all prior states symmetrically (including removing newly created `runtime`/`repo`/`toolchain.json` when previously absent), refuses to delete `newGenDir` if `runtime` still points into it (checking both `readlink` and `realPath`), and deletes `.runtime-tx-journal.json` **only** if every restoration step succeeds (preserving malformed/failed journals for inspection).
   - `activateStagedRuntimeTransaction` reports honest rollback failure if any rollback step fails, and leaves the journal intact on rollback failure.

---

### Challenge 2: Lock Ordering Race During Crash Recovery
**Status: CONFIRMED — CRITICAL (Source Audit)**

1. **Recovery mutates active prefix before acquiring compile locks** (`Setup.lean:2093-2095`, `1479-1480`):
   - `setupPrebuiltRuntime` acquires `.setup-runtime.lock` and immediately executes `recoverInterruptedTransaction tcDir` (`Setup.lean:2094`) **before** acquiring canonical `Toolchain.locks` (`pure-compile.lock` -> `lean-build.lock`), which are only acquired much later inside `activateStagedRuntimeTransaction` (`Setup.lean:1479-1480`).
   - Consequently, recovery can rewrite `runtime`, `repo`, and `toolchain.json` and delete `.runtime-tx-journal.json` **while a concurrent compiler holds a compile lock**, and before activation subsequently fails on compile-lock contention.
2. **Missing disk-backed guard on lock paths** (`Setup.lean:984-1012`):
   - `acquireFlockNonBlocking` calls `IO.FS.createDirAll` on lock parent directories without verifying `ensureDiskBacked`, allowing `XDG_CACHE_HOME=/dev/shm/...` to place locks in `/dev/shm`.
3. **Proposed repair** (in `setup-bootstrap-review-repairs.patch`):
   - Acquire canonical `Toolchain.locks` (non-blocking) **before** executing `recoverInterruptedTransaction tcDir` whenever `.runtime-tx-journal.json` is present (and keep compile locks around activation).
   - Enforce `ensureDiskBacked` on every lock path inside `acquireFlockNonBlocking` before directory creation.

---

### Challenge 3: Atomicity Boundaries, Config Parsing, `/dev/shm` & Symlink Escapes
**Status: CONFIRMED — HIGH (Empirically Reproduced in `package-cli.sh`; Source Audit in `Setup.lean`)**

1. **`/dev/shm` symlink bypass in `package-cli.sh`** (**EMPIRICALLY REPRODUCED & FIXED**):
   - Prior `package-cli.sh` performed only a lexical check `[[ "$OUT_DIR" == /dev/shm* ]]` before `mkdir -p "$OUT_DIR"`. Passing a symlink under `/home/ubuntu/.cache/...` pointing to `/dev/shm/...` bypassed the guard and created directories in `/dev/shm`.
   - **Fixed and verified**: `package-cli.sh` now resolves canonical paths (`canonicalize_path`) and enforces `assert_not_dev_shm` on both `--out-dir` and `--sdk-source-dir` **before** `mkdir -p`. Verified in `test_runtime_bundle_packager.py` for both direct `/dev/shm/...` paths and symlink-to-`/dev/shm` paths (zero target creation).
2. **Non-object `toolchain.json` silently discarded** (`Setup.lean:1407-1413`):
   - `readExistingConfigJson` checks `Lean.Json.parse` success but does not require `.obj _`; a valid JSON array `[]` or scalar silently drops operator fields on merge instead of failing closed.
3. **Missing `ensureDiskBacked` coverage on read-only / prefix paths** (`Setup.lean:1970-2090`):
   - `setupPrebuiltRuntime` did not run `ensureDiskBacked` on `tcDir` before `--dry-run` / `--check`, nor on `runtime-generations`, `runtime`, `repo`, or `toolchain.json` symlinks.
4. **Structural atomicity limit**:
   - Replacing `runtime`, `repo`, and `toolchain.json` requires 3 separate `rename(2)` syscalls; POSIX cannot swap 3 paths in one kernel transaction. Additionally, `Toolchain.config` (`Toolchain.lean:77`) runs at module `initialize` time before lock acquisition. This is an inherent trust boundary documented in Section 7.
5. **Proposed repair** (in `setup-bootstrap-review-repairs.patch`):
   - Require `.obj _` in `readExistingConfigJson`.
   - Enforce `ensureDiskBacked` up front on `tcDir` (including `--dry-run`/`--check`) and on symlinked prefix subdirectories/files.

---

### Challenge 4: Container-Only `!<arch>\n` Magic Trap (Wasm Object Format Bypass)
**Status: CONFIRMED — CRITICAL (Empirically Reproduced & Fixed in `package-cli.sh`; Source Audit + Patch in `Setup.lean`)**

1. **Empirical reproduction against unpatched `package-cli.sh`**:
   - Prior `package-cli.sh` and `Setup.lean:965-977` (`verifyArArchiveMagic`) checked only the first 9 bytes (`!<arch>\n` + 1 arbitrary byte), and `runtime-bundle-contract.json` (`required_archive_files`) omitted the 4 `em-cache/sysroot/lib/wasm32-emscripten/*.a` archives (`libc.a`, `libc++-noexcept.a`, `libc++abi-noexcept.a`, `libcompiler_rt.a`).
   - Controlled fixture runs against the unpatched `scripts/release/package-cli.sh --runtime-only` **falsely admitted (`rc=0`) ALL 7 bogus archive payloads**:
     1. `elf_closure`: x86_64 ELF object inside `libComponentEntry2Closure.a`
     2. `coff_closure`: PE/COFF object inside `libComponentEntry2Closure.a`
     3. `bitcode_std`: LLVM bitcode (`BC\xc0\xde`) inside `libStd.a`
     4. `mixed_wasm_elf_leanrt`: Wasm v1 + ELF mixed archive in `libleanrt.a`
     5. `empty_symtab_only_std`: symbol-table-only `ar` archive with zero object members in `libStd.a`
     6. `truncated_9byte_std`: 9-byte `!<arch>\nX` in `libStd.a`
     7. `elf_libc_emcache`: ELF object inside `em-cache/sysroot/lib/wasm32-emscripten/libc.a`
2. **Test harness blind spot** (`packages/lakeport-cli/tests/setup_managed_runtime_test.py:171`):
   - `make_minimal_v2_files` itself wrote `b"!<arch>\nfake-ar-body"` for baseline valid archives and Test 3 only tested non-`!<arch>\n` magic, never testing ELF/COFF/bitcode/empty/truncated `ar` containers.
3. **Note on `libleanrt.a` pin**:
   - `runtime-bundle-contract.json` omits `webrt/build/leanrt/libleanrt.a` from `required_webrt_pins` (unlike `managed-runtime-bootstrap-repair.md:28` which falsely claims it is pinned), relying on manifest SHA-256 self-certification.
4. **Fixed & verified in `package-cli.sh`**:
   - Implemented full `ar` container + per-member WebAssembly v1 (`\x00asm\x01\x00\x00\x00`) parser across all 9 required `.a` archives (`required_archive_files` union `.a` entries in `required_files`), handling BSD `#1/<len>` and GNU/SysV `/<offset>` long member names, skipping symbol tables (`/`, `//`, `/SYM64/`, `__.SYMDEF*`), rejecting truncated headers/payloads, empty archives, and any non-Wasm object member, plus verifying 1:1 module `.o` coverage in `libComponentEntry2Closure.a` against `historical-receipt.json`.
   - Verified via `test_runtime_bundle_packager.py` (PASS, 2/2 tests, `26.041s`): rejects all **11** negative archive payloads (`elf_closure`, `coff_closure`, `coff_bigobj_std`, `bitcode_std`, `macho_leanrt`, `mixed_wasm_elf_leanrt`, `empty_symtab_only_std`, `truncated_9byte_std`, `truncated_payload_std`, `elf_libc_emcache`, `incomplete_wasm_closure`) and accepts the real 220 overlay (2,695 Wasm v1 members across 9 archives).
5. **Proposed Lean/contract/test repair**:
   - `setup-bootstrap-review-repairs.patch`: expands `required_archive_files` in `runtime-bundle-contract.json` to all 9 `.a` archives and adds pure `validateWasmArArchiveBytes` in `Setup.lean` + closure `.o` coverage validation + universal proofs in `setup_admission_proofs.lean`.
   - `setup-managed-runtime-tests-post-repair.patch`: replaces `b"!<arch>\nfake-ar-body"` with a valid minimal Wasm v1 `ar` builder and adds 8 non-ar / non-Wasm archive rejection assertions in Test 3.

---

### Challenge 5: Edge Cases, Curl Flags, Tar Audits, Windows Mismatch, Doc Drift & Proof Coverage
**Status: CONFIRMED — MEDIUM to HIGH (Source Audit)**

1. **Dead-code URL validation bug (`Setup.lean:380-411`, line 396)**:
   - `stripTrailingSlashes "http://"` produces `"http:"`, so `if clean == "http://" || clean == "https://"` at line 396 is unreachable dead code. Both `"http://"` and `"https://"` are **falsely accepted** as `.httpMirror`.
2. **Missing `curl` flags vs false documentation claim (`Setup.lean:919-955` vs `managed-runtime-bootstrap-repair.md:35`)**:
   - `managed-runtime-bootstrap-repair.md:35` claims `curl` uses `--max-redirs 5` and `--max-time 600`, but `fetchToFile` in `Setup.lean` omits both flags.
   - Similarly, `managed-runtime-bootstrap-repair.md:28-31` misstates `required_webrt_pins`, `required_files`, and `required_non_empty_prefixes` relative to the actual `runtime-bundle-contract.json`.
3. **Fail-open post-extraction `find` checks (`Setup.lean:1077`, `1084`)**:
   - `if hardlinkOut.exitCode == 0 && ...` and `if suidOut.exitCode == 0 && ...` silently skip hardlink and setuid/setgid audits whenever `find` exits non-zero (e.g., BSD `find` rejecting GNU `-perm /6000`).
4. **Duplicate-key asymmetry in manifest check (`Setup.lean`)**:
   - `validateBundleManifestPure` checked for duplicate keys in `manifestSorted` but did not check `diskSorted`.
5. **Windows host detection & missing guard (`Setup.lean:1613, 1726, 1834, 1864, 1906, 1947`, `Doctor.lean:147`, `managed-runtime-bootstrap-repair.md:51, 131`)**:
   - `Doctor.detectHostOs` (`Doctor.lean:147`) returns `"windows"` on native Windows (`OS=Windows_NT`), whereas `Setup.lean` branches on `platformKey.startsWith "win32"`, which never matches `"windows-*"`.
   - Worse, `setupPrebuiltRuntime` (`Setup.lean:1947`) has **no Windows guard at all** and attempts POSIX `tar`/`find`/`ln -s`/`flock` despite `managed-runtime-bootstrap-repair.md:51, 131` claiming honest `os_action_required` guidance on `win32-*`.
6. **`setup_admission_proofs.lean` coverage audit (UNCOMPILED)**:
   - Only **3 of 18** theorems in `setup_admission_proofs.lean` are universally quantified (`version_non_alnum_leading_rejected`, `tar_non_regular_non_dir_always_rejected`, `mergeAssocList_preserves_unrelated`); the other 15 are concrete `by rfl` / `decide` examples.
   - `embedded_contract_is_json_object` (`setup_admission_proofs.lean:64`) only proves the embedded JSON string starts with `"{"`.
   - The file has never been compiled or axiom-checked against final `9f809d65` source.
7. **Proposed repair** (in `setup-bootstrap-review-repairs.patch`):
   - Fix `normalizeReleaseBaseUrl` to extract and validate a non-empty host authority (rejecting `"http://"`, `"https://"`, `"http:///..."`, whitespace/control chars).
   - Add `--max-redirs 5` and `--max-time 600` to `fetchToFile`.
   - Fail closed if `find` exits non-zero in `safeExtractAndAuditTarGz`, and use POSIX-portable `-perm -4000 -o -perm -2000` instead of GNU-only `-perm /6000`.
   - Add duplicate-key check on `diskSorted` in `validateBundleManifestPure`.
   - Add an explicit `isWindowsPlatform platformKey` (`win32*` or `windows*`) guard returning `.os_action_required` in `setupPrebuiltRuntime` (and align Windows checks in `Setup.lean`).
   - Add universal theorems in `setup_admission_proofs.lean` for Wasm archive magic/truncation/empty rejection, hostless URL rejection, and journal path confinement/schema validation (**UNCOMPILED** until the Lean wave).
   - Update `docs/implementation/managed-runtime-bootstrap-repair.md` during the next compilation wave so documentation matches actual compiled code and contract.

---

### Challenge 6: `--check` / Cached Readiness Gaps & Ambient Checkout Fallback
**Status: CONFIRMED — CRITICAL (Source Audit)**

1. **Incomplete `validateInstalledRuntimeBundle` (`Setup.lean:1298-1320`)**:
   - Checks only `pathExists` on `closure/receipt.json` — never parses or verifies its schema, `relocation_provenance.historical_receipt_sha256`, active closure archive key/SHA-256, or relocated `.olean` entries. A truncated or tampered `closure/receipt.json` passes `--check` as `ready: true`.
   - Never checks absence of `.runtime-tx-journal.json` (an interrupted transaction can report `ready: true`).
   - Never verifies `toolchains/repo` symlink existence/target or `toolchains/toolchain.json` coherence against the active generation.
2. **Silent ambient developer checkout fallback (`Setup.lean:1986-2005`)**:
   - When `LAKEPORT_HOME/toolchains/runtime` does not exist, the `else` branch resolves an ambient checkout's `.lakeport/toolchain.json` (via `Toolchain.resolveToolchainConfigPath`) and returns `outcome := .cached` (`ready: true`) while validating **only** `closureArchive`, `stdArchive`, and `webrtPins` — completely bypassing `closure/receipt.json`, `oleanBaseSource`, `webrt/build/include/lean/lean.h`, `emCacheSource`, bundled SDK sources, and Wasm archive object validation.
3. **Hardcoded 220 receipt digest in test suite** (`packages/lakeport-cli/tests/setup_managed_runtime_test.py:584`):
   - Line 584 hardcodes the historical 220 SHA-256 (`84559092...`), which will break once coherent 221-SDK replaces 220; should compare dynamically against the source overlay receipt.
4. **Proposed repair** (in `setup-bootstrap-review-repairs.patch` & `setup-managed-runtime-tests-post-repair.patch`):
   - Extend `validateInstalledRuntimeBundle` to reject active `.runtime-tx-journal.json`, parse and verify derived `closure/receipt.json` (`relocation_provenance`, active closure archive key/digest, and every relocated `.olean` key/digest), verify `toolchains/repo` resolves to `runtime/sdk`, and verify `toolchains/toolchain.json` keys and `sha256` entries match the active runtime generation.
   - Remove the unvalidated ambient developer checkout fallback from `setupPrebuiltRuntime` so managed-runtime `--check` / `setup --web` validates the managed `LAKEPORT_HOME/toolchains` installation strictly.

---

## 5. Committed Operational Fixes & Verification Evidence

The following lightweight operational and test changes were applied and verified in this worktree (zero Lean files touched):

1. **`scripts/release/package-cli.sh`**:
   - Added `canonicalize_path` and `assert_not_dev_shm` on `--out-dir` and `--sdk-source-dir` **before** `mkdir -p "$OUT_DIR"`.
   - Replaced 9-byte `!<arch>\n` check with full `ar` container + per-member Wasm v1 (`\x00asm\x01\x00\x00\x00`) verification across all 9 required `.a` archives (`required_archive_files` union `.a` entries in `required_files`).
   - Added `libComponentEntry2Closure.a` module `.o` bijection/coverage verification against `historical-receipt.json`, receipt archive uniqueness, root-in-modules & `imports` checks, reserved `closure/receipt.json` / `allowed_top_level_dirs` checks, and honest `sdk_git_dirty` tracking.
2. **`packages/lakeport-cli/tests/test_runtime_bundle_packager.py`**:
   - Pure-Python/bash regression test covering direct & symlink `/dev/shm` refusal (verifying zero target creation), positive 220 overlay packaging (2,695 Wasm v1 members across 9 archives), and rejection of 11 negative archive mutations.

### Executed Commands & Results

| Command | Result | Notes |
| --- | --- | --- |
| `python3 -m unittest -v packages/lakeport-cli/tests/test_embedded_contract_build.py` | **PASS** (`0.351s`) | Verifies `d0337a3b` byte-digest invalidation with preserved `mtime`. |
| Controlled pre-fix negative archive fixture run against original `package-cli.sh --runtime-only` | **REPRODUCED** (7/7 falsely exited `0`) | Confirmed ELF, COFF, bitcode, mixed Wasm+ELF, empty symtab-only, 9-byte truncated, and ELF `em-cache/libc.a` were all admitted pre-fix. |
| `python3 -m unittest -v packages/lakeport-cli/tests/test_runtime_bundle_packager.py` | **PASS** (2/2 tests, `26.041s`) | Confirms direct+symlink `/dev/shm` refusal, 220 positive packaging, and 11/11 negative archive rejections post-fix. |
| `bash -n packages/lakeport-cli/build.sh && bash -n scripts/release/package-cli.sh` | **PASS** (exit `0`) | Shell syntax clean. |
| `python3 -m py_compile packages/lakeport-cli/tests/setup_managed_runtime_test.py` | **PASS** (exit `0`) | Existing test harness syntax clean. |
| `git apply --check --verbose .../setup-bootstrap-review-repairs.patch` | **PASS** (exit `0`) | Clean applicability against HEAD `d0337a3b` (UNAPPLIED / UNCOMPILED). |
| `git apply --check --verbose .../setup-managed-runtime-tests-post-repair.patch` | **PASS** (exit `0`) | Clean applicability + `py_compile` verified on staged copy (UNAPPLIED). |

---

## 6. Preserved Uncompiled Repair Patches (Disk Task Directory)

| Patch File | Target Files | SHA-256 | Status |
| --- | --- | --- | --- |
| `/home/ubuntu/.cache/lakeport/tasks/review-runtime-bootstrap-20261123/patches/setup-bootstrap-review-repairs.patch` (66,863 bytes) | `runtime-bundle-contract.json`, `Setup.lean`, `setup_admission_proofs.lean` | `b3536cee6627a4460c93c0cadef5b2b22942cde8a32d50c197a99f7d2191e0b4` | **UNAPPLIED / UNCOMPILED** (`git apply --check` PASS) |
| `/home/ubuntu/.cache/lakeport/tasks/review-runtime-bootstrap-20261123/patches/setup-managed-runtime-tests-post-repair.patch` | `setup_managed_runtime_test.py` | `ec60c32f03a8c43866da9cefb249a615bef7057dc072ae6ad6aa348a341b688f` | **UNAPPLIED / UNRUN** (`git apply --check` + `py_compile` PASS) |

---

## 7. Explicit Trust Boundaries & Read-Only Observations

1. **Checksum integrity vs. publisher authenticity**: `SHA256SUMS.txt` + manifest digests verify transport/storage integrity against corruption and partial downloads, **not** cryptographic publisher authenticity (no detached Sigstore/PGP/minisign verification is implemented).
2. **POSIX multi-path activation vs. unlocked readers**: `runtime`, `repo`, and `toolchain.json` cannot be swapped in a single atomic kernel syscall, and `Toolchain.config` (`Toolchain.lean:77`) initializes before acquiring compile locks. An unlocked concurrent reader could observe a transiently torn pair during the microsecond window between renames (mitigated for builds by SHA-256 verification failing closed).
3. **Wasm v1 member inspection vs. linkability**: Validating `\x00asm\x01\x00\x00\x00` headers and closure `.o` names closes the non-Wasm/truncated/empty archive bypass, but does **not** prove symbol resolution, ABI compatibility, or end-to-end linkability. Fresh isolated `init -> check -> build web` remains mandatory.
4. **Proof scope**: Even after applying `setup-bootstrap-review-repairs.patch`, Lean proofs cover pure admission/normalization/journal/archive parsers only, not POSIX filesystem syscalls, `curl`, `tar`, or `flock` IO wrappers; and all proofs are **UNCOMPILED** in this review wave.
5. **Read-only observation outside owned paths**: `packages/lakeport-cli/src/LakeportCli/Doctor.lean:379-389` still checks bare `Toolchain.toolchainsDir / "runtime/manifest.json"` existence rather than calling full managed-runtime validation. Track for follow-up in a `Doctor.lean`-owning wave.

---

## 8. Explicit UNRUN Gates & Minimal Next Acceptance Wave

The following gates remain **UNRUN** and block promotion of `9f809d65` / `e2666298`:

1. **UNRUN — Lean compilation & link**: Applying `setup-bootstrap-review-repairs.patch` and running `packages/lakeport-cli/build.sh` to compile `Setup.lean` + embedded `runtime-bundle-contract.json` + link the final `lakeport` CLI binary.
2. **UNRUN — Kernel proof & axiom verification**: Compiling `packages/lakeport-cli/tests/setup_admission_proofs.lean` against the patched `Setup.lean` and verifying `#print axioms` reports only standard Lean axioms (`propext`, `Quot.sound`, `Classical.choice` as applicable; zero `sorryAx` / custom axioms).
3. **UNRUN — Full CLI operational & fault-injection suite (Tests 1–5 + new Challenge 1–6 tests)**: Running patched `setup_managed_runtime_test.py` against the compiled binary (including hostless URL rejection, 8 Wasm/non-Wasm archive rejections, compile-lock-before-recovery, malformed/escaped/prior-absent journal recovery, derived receipt tamper, and ambient checkout fallback rejection).
4. **UNRUN — Coherent 221-SDK packaging & Test 6 (`init -> check -> build web`)**: Packaging the coherent 221-SDK closure (once renderer task `29757aef-d005-4181-b8c6-64905cb8561f` completes) and executing isolated fresh-project `lakeport init`, `lakeport check`, and `lakeport build web` with zero ambient repo/toolchain env vars.
5. **UNRUN — Non-Linux / non-x64 hosts**: Native Windows `packages/lakeport-cli/build.ps1` and `win32`/`windows` `setup --web` (`os_action_required`) execution; `darwin-arm64`, `darwin-x64`, and `linux-arm64` packaging and bootstrap.

### Minimal Next Acceptance Wave (Once Coherent 221-SDK Closure Is Ready)
```bash
# 1. Apply the two review repair patches on the combined acceptance branch
git apply /home/ubuntu/.cache/lakeport/tasks/review-runtime-bootstrap-20261123/patches/setup-bootstrap-review-repairs.patch
git apply /home/ubuntu/.cache/lakeport/tasks/review-runtime-bootstrap-20261123/patches/setup-managed-runtime-tests-post-repair.patch

# 2. Rebuild CLI + verify embedded contract incremental-build & packager unit suites
bash packages/lakeport-cli/build.sh
python3 -m unittest -v packages/lakeport-cli/tests/test_embedded_contract_build.py \
                       packages/lakeport-cli/tests/test_runtime_bundle_packager.py

# 3. Kernel-check proofs + inspect #print axioms output (no sorryAx)
#    (using the repo's pinned Lean toolchain & packages/lakeport-cli build olean path)
lake env lean packages/lakeport-cli/tests/setup_admission_proofs.lean

# 4. Run full end-to-end Tests 1-6 (including isolated init -> check -> build web) against coherent 221-SDK
python3 packages/lakeport-cli/tests/setup_managed_runtime_test.py \
  --cli-bin packages/lakeport-cli/bin/lakeport \
  --overlay-config <COHERENT_221_TOOLCHAIN_JSON> \
  --sdk-source-dir <COHERENT_221_SDK_CHECKOUT>

# 5. Update docs/implementation/managed-runtime-bootstrap-repair.md to remove doc drift (lines 28, 35, 51, 131)
```

## Parent integration follow-up

The packager-only repair is integrated into the audit branch as `5cee6f14`. The Lean, contract and companion test patches remain unapplied and uncompiled; their exact hashes are retained in the parent handoff. The earlier `74c48f34` binary is missing, so its historical summary cannot be used for another executable challenge.

Parent review tightened closure member coverage from subset inclusion to exact equality: duplicate receipt module rows, duplicate archive member names, missing members and extra Wasm members are rejected. Canonical path checking now fails closed when neither supported canonicalizer is available. Four focused test groups pass, including execution of the production archive inspector/coverage loop, path refusal and termination/reaping of a timed-out owned subprocess group. The original full positive SDK package rerun timed out at its former 60-second deadline under shared load; that censored result is retained as incomplete, not passed. The test now uses a bounded 120-second package deadline and checks raw ancestor headroom before every SDK-staging case. The updated full positive/13-negative SDK matrix remains pending.

These checks establish container/member-format and name-coverage properties, not the validity of every Wasm section, compiler correctness or isolated app linkability. Final patched-source CLI compilation, kernel proof audit, transaction fault injection, active readiness coherence and the current coherent-SDK `init -> check -> build web` gate remain required before promotion.
