# Independent Source & Fixture Review: Python Proof-Audit Cache and Renderer Stress Runner

**Reviewed parent commits:** `98a7d9b548373e7ea03c27bd19f1699820bb0722` (Scope A: proof-audit companion cache admission) and `4116efa95bbf01460260722410937fc50262685b` (Scope B: renderer tail-recursion stress runner admission).  
**Review mode:** Source inspection and lightweight Python unittest/fixture verification only. Zero Lean, C, C++, Emscripten, CLI, Node, browser, device, or remote compilation/execution; zero full-archive `nm` scans; zero compile locks; zero `/dev/shm` usage; zero historical caches, receipts, exports, or Lean patches modified.

## Disposition by Scope

| Scope | Files Reviewed | Initial Verdict at `98a7d9b5` | Disposition After Python-Only Repairs | Remaining Gate |
| --- | --- | --- | --- | --- |
| **Scope A** (`tools/proof-audit`) | `tools/proof-audit/audit.py`, `tools/proof-audit/test_module_cache.py`, `tools/proof-audit/README.md`, `docs/implementation/proof-audit-companion-cache-admission.md` | **Changes required** (3 P1, 1 P2 confirmed by before-controls) | **Python admission checks repaired & passing** (25/25 unittest, 4/4 before-controls now fail closed) | **UNRUN:** Lean 4.35 cold/warm/tamper split compilation, fresh writable cache replay, 6-kernel replay; separate header/source-binding finding remains OPEN |
| **Scope B** (`tools/benchmarks`) | `tools/benchmarks/run-renderer-tailrec-stress.py`, `tools/benchmarks/test_renderer_tailrec_runner.py`, `docs/implementation/renderer-tailrec-stress-runner-admission.md` vs. `docs/implementation/renderer-tailrec-independent-source-review.md` and two unapplied Lean patches | **Changes required** (2 P1, 1 P2 confirmed by before-controls & patch comparison) | **Python admission checks repaired & passing** (10/10 unittest, `--dry-run` exit 0, 2/2 before-controls now fail closed) | **UNRUN:** Applying & compiling both Lean patches, C codegen/tail-loop/RC verification, 6-kernel replay, 84/221 closure rebuild, actual `-O3` Wasm `__stack_low`/`__stack_high` exports & `*Loop` symbols, native + 1 MiB Wasm stress, browser acceptance |

## Scope A Findings & Repairs (`tools/proof-audit/audit.py`)

### Confirmed Defects at `98a7d9b5` and Fixes Applied

1. **A1 [P1] Transitive build-identity false cache hit (`ProofAuditor.compile_module`)**
   - **Defect:** `expected_key` hashed only direct dependencies' `dep_olean_sha256` and `dep_artifacts_sha256`, omitting each dependency's `build_key`. In a 3-module chain `Parent -> Mid -> Base`, editing `Base` forced `Mid` to recompile; when `Mid` produced byte-identical outputs (realistic for barrel/re-export or split modules), `Parent` recorded a false cache hit (`rebuilt_modules: ["Base", "Mid"]`, `parent_cached_false_hit: true`).
   - **Fix:** Bind `dep_build_keys` into `expected_key` and `lakeport.proof-audit.module-cache/2` metadata, and propagate each dependency's `build_key` from `compile_module`. Re-running the before-control now rebuilds `["Base", "Mid", "Parent"]` (`parent_cached_false_hit: false`).

2. **A2 [P1] Same-run memo skipped transitive dependencies and source drift (`ProofAuditor.compile_module`)**
   - **Defect:** When `mod in self.compiled_ok`, `98a7d9b5` rechecked only `mod`'s own `module_artifact_digests`, skipping `mod`'s source file and all transitive dependencies (e.g., tampering `Base.olean` after `Mid` was memoized was silently accepted when `Parent` imported `Mid`).
   - **Fix:** Added `_verify_memoized(mod, seen)` checking `mod`'s live source SHA-256, full on-disk artifact digests, and recursively all repo-internal dependencies (DAG-safe via `seen`). Re-running the before-control now raises `RuntimeError`.

3. **A3 [P1] Stale pre-existing companions survived recompile -> Frankenstein v2 metadata & split-to-non-split crash (`ProofAuditor.compile_module`)**
   - **Defect:** `compile_module` did not remove pre-existing `[meta_path, *module_artifact_candidates(ole).values()]` before invoking `lean` or on failure. A partial recompile writing only `.olean` hashed the new `.olean` together with 4 stale companions from the previous build into a fresh `module-cache/2` metadata record (`reused_old_private_sha256: true`); a split-to-non-split transition crashed on leftover companions; failed compiles left partial files on `LEAN_PATH`.
   - **Fix:** Added `_clear_module_outputs` (refusing symlinks and non-regular entries before unlinking) ahead of `lean`, and `_cleanup_regular_outputs` on mid-compile source mutation, compile failure, or incomplete/unexpected output. Re-running the before-control now raises `ValueError` and leaves zero stale companions.

4. **A4 [P2] Borrow symlink ordering, partial-copy leftovers, non-regular destinations, self-borrow, and `/dev/shm` guard (`ProofAuditor._try_borrow_olean`, `ProofAuditor.__init__`, `main`)**
   - **Defect:** Destination symlinks were checked incrementally inside the copy loop and `dest_meta.is_symlink()` after copying, leaving partial files in `olean_dir` (`dest_olean_left_behind: true`); a directory at a destination path let `shutil.copy2` write inside it; self-borrow (`borrow_olean_dir == olean_dir`) was not guarded; destination naming used `dest_ole.parent / src.name` instead of canonical role mapping; `--borrow-olean-dir` did not pass through `require_disk_backed_path`.
   - **Fix:** Pre-validate every destination path (refusing symlinks, non-regular entries, and self-borrow), clear stale regular files, copy via canonical role map, clean up on any mismatch/error, and enforce `require_disk_backed_path(borrow_olean_dir)` in both `ProofAuditor.__init__` and `main`. Re-running the before-control leaves `dest_olean_left_behind: false`.

### Scope A Boundary Checks
- **Lean 4.35 artifact layout (read-only historical check):** Historical cache inspection confirmed that Lean 4.35 split module `LakeportWeb.Wire.UInt32` emits exactly `.olean`, `.olean.private`, `.olean.server`, `.ir`, and `.ir.sig`, while ordinary non-split modules emit only `.olean`. Legacy `audit_meta.json` lacks `schema` and `module_artifacts_sha256` and is rejected as a cache miss without upgrading or touching historical caches/receipts.
- **Open header/source-binding issue preserved:** `tools/proof-audit/inventory.py` header parsing remains separately OPEN per [proof-audit-header-source-binding-review.md](proof-audit-header-source-binding-review.md) (for example, `module prelude` on a single line would classify `is_split_module=False`, though `audit.py` now fails closed on stray companions). No second manual Lean parser was added and no claim is made that the header finding is closed.
- **Trust boundary:** `module-cache/2` guards against accidental corruption, stale artifacts, partial writes, and path/symlink footguns under local unsigned execution. It is **not** a same-UID hostile TOCTOU defense or a cryptographic build attestation.

## Scope B Findings & Repairs (`tools/benchmarks/run-renderer-tailrec-stress.py`)

### Comparison Against the Two Unapplied Read-Only Lean Patches

Both patches were inspected read-only (reconstructed only in scratch `/home/ubuntu/.cache/lakeport/tasks/review-python-evidence-cache-20261123/` for textual comparison; never applied to git or compiled):
- `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch`  
  SHA-256: `ead4b8fe3dd7715bddf6263f3882891b0b9e6dd982024a76ca354966d24923a8` (unchanged)
- `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-review-20261123/renderer_tailrec_review_fixes.patch`  
  SHA-256: `ec2c566b1380528f862af76b880d69808721048841eccc7fe8e3e21346ad6b5c` (unchanged)

Textual comparison against the patched `RendererTailRecStress.lean` confirmed:
- **Both patches are required** for `run-renderer-tailrec-stress.py`: the companion patch adds Mode 0 `samples=...`, `checksum=...`, `prior_us=[...]`, `opt_us=[...]`, upper median `sorted[size / 2]`, and the exact sink formula `2 * (samples + 1) * (ops + 1)` (`RendererTailRecStress.lean:201-258`).
- **Mode 1 (`flat`), Mode 2 (`deep`), Mode 3 (`branch`), and Mode 0 (`compare`):** Expected case sets (7 flat, 4 deep, 3 branch, 22 compare) and formats match the patched harness.
- **Mode 4 (`adversarial`):** Runs throwing assertions and prints only `MODE4_ADVERSARIAL_OK` with no per-case lines; the honest limitation is preserved in code and docs.
- **Mode 5 (`flat-baseindex`) mismatch found:** `runMode5BaseIndexFlat` (`RendererTailRecStress.lean:488-515`) emits **four** `STRESS_FLAT|n={n}|bi-*|ok|ops=...|us=...` lines (`bi-noop`, `bi-text-edit-10pct`, `bi-text-edit-100pct`, `bi-root-rem-cre-upd-10pct`) followed by one `STRESS_BASEINDEX|n={n}|upd_us=...|trim_us=...|abs_us=...|leaf_us=...|cat_us=...` line and `MODE5_BASEINDEX_OK|n={n}`. At `4116efa9`/`98a7d9b5`, `run_completed` ignored all four `bi-*` rows, and `test_renderer_tailrec_runner.py` mirrored that omission.

### Confirmed Defects at `4116efa9`/`98a7d9b5` and Fixes Applied

1. **B1 [P1] Mode 5 `bi-*` omission, spurious stdout acceptance, and non-integer sample acceptance (`run_completed`)**
   - **Defect:** `run_completed` accepted Mode 5 output missing all four `STRESS_FLAT|...|bi-*` rows, accepted arbitrary extra/spurious lines (including `FAIL: ...` before or after the completion marker across all modes including `adversarial`), did not require the completion marker to be the final line, and accepted JSON floats/booleans in `COMPARE` sample arrays (`formatUsSamples` emits `Nat` integers).
   - **Fix:** Require the unique completion marker as the exact final line and exact body line counts (zero spurious lines) across all 6 modes; require all 4 `bi-*` `STRESS_FLAT` rows followed by `STRESS_BASEINDEX` in `flat-baseindex`; require `type(x) is int and x >= 0` for `COMPARE` sample arrays.

2. **B2 [P1] Targeted Wasm stack-bound reader gaps (`verify_wasm_stack`)**
   - **Defect:** `verify_wasm_stack` accepted mutable `__stack_low`/`__stack_high` globals (`\x7f\x01\x41`), accepted out-of-range 5-byte u32/i32 LEB128 encodings (e.g., 5th byte `0x10` or `0x08` decoded as invalid 35-bit values), accepted unknown section IDs `> 13` (e.g., `200`), did not validate table import element types (`0x70`/`0x6f`) or table-only limit flags (`0`/`1`), and accepted export kinds outside `0..4` or non-positive `expected`.
   - **Fix:** Enforce immutable (`mut == 0`) globals for `__stack_low`/`__stack_high` while allowing mutable non-stack globals (e.g., `__stack_pointer`) and Section 13 (Tag); enforce exact 32-bit u32/i32 LEB128 5th-byte ranges; reject section IDs `> 13`; validate table import element types and limits; validate export kinds `0..4` and `expected > 0`.

3. **B3 [P2] Environment sanitization, private cache destination, tool bindings, and symbol map guards**
   - **Fix:** Extracted `build_execution_env` stripping 22 compiler/linker/loader/Emscripten/Lean/Node override variables (`CPATH`, `C_INCLUDE_PATH`, `CPLUS_INCLUDE_PATH`, `LIBRARY_PATH`, `COMPILER_PATH`, `GCC_EXEC_PREFIX`, `LD_LIBRARY_PATH`, `LD_PRELOAD`, `EM_LLVM_ROOT`, `EM_BINARYEN_ROOT`, `EM_PORTS`, `EMCC_FORCE_STDLIBS`, `EMSDK_NODE`, `EMSDK_PYTHON`, `LEAN_SRC_PATH`, `LEAN_CC`, plus the prior 6); enforced `disk_path(destination)` and `symlinks=True` in `copy_private_cache`; recorded `resolved_commands` in `execution_inputs`; refused symlinked `--out-dir` and symlinked symbol maps; deduplicated numeric symbol indices (`int(m[1])`) in `verify_repair_symbols`; updated the missing-source message to reference both patches; hashed `RendererTailRecStress.ir*` if present in `products`.

## Before/After Evidence & Test Receipts

All scratch artifacts are disk-backed under `/home/ubuntu/.cache/lakeport/tasks/review-python-evidence-cache-20261123/`:
- **Before-controls (at `98a7d9b5`):** `before-controls.json` (`sha256: c1e625089cdff765f005dad572f84a22e38a03ae29e3447e7ad73f7287d3fed0`) — all 6 control groups (`A1`, `A2`, `A3`, `A4`, `B1`, `B2`) confirmed `bug_confirmed: true`.
- **After-controls (repaired code):** `after-controls.json` (`sha256: 224dd52b6ad3547d4a187fa432b544397f030cea4e9dad84dc2920fc67c558fc`) — all 6 control groups confirmed `bug_confirmed: false`.
- **Scope A unit tests:** `python3 -B -m unittest discover -s tools/proof-audit -p 'test_*.py' -v` — **25 tests OK** (up from 22; synthetic doubles only).
- **Scope B unit tests:** `python3 -B -m unittest discover -s tools/benchmarks -p test_renderer_tailrec_runner.py -v` — **10 tests OK** (up from 9; synthetic fixtures only).
- **Bytecode syntax check:** `python3 -B -m py_compile` passed for all four modified Python files.
- **Scope B dry-run:** `tools/benchmarks/run-renderer-tailrec-stress.py --dry-run` exited `0`, did not create `--out-dir`, and wrote `dryrun-plan.json` (`sha256: f4e7dbccc16429f3d1f24fe0038b42b0279a7c100a1d21f204eb6ab421478877`).

## Explicit Unrun Compiled / Runtime / Browser Gates

None of the following were executed in this review and all remain **UNRUN** for the serialized compiler wave:
1. **Scope A compiled wave:** Real Lean 4.35 cold/warm/tamper split-module compilation in a fresh writable cache, real `lean4export` NDJSON export, and 6-kernel independent replay.
2. **Scope A separate open finding:** Header/source-closure scanner binding (`docs/implementation/proof-audit-header-source-binding-review.md`).
3. **Scope B compiled & runtime wave:** Applying both unapplied Lean patches (`renderer_tailrec_repair.patch` + `renderer_tailrec_review_fixes.patch`), Lean 4.35 compilation, C codegen/erasure/tail-loop/RC teardown inspection, 6-kernel proof replay, 84/221 runtime closure rebuild, native stress execution, 1 MiB Wasm execution, and browser acceptance.
4. **Scope B compiled-wave compatibility risks flagged from read-only historical artifact inspection:**
   - A historical `-O3` Emscripten Wasm binary (`bench_wasm.wasm`) had minified export names (`q`..`v`); whether `-Wl,--export=__stack_low,--export=__stack_high` under `-O3` preserves literal export names `__stack_low`/`__stack_high` in the linked `.wasm` binary is **UNRUN**.
   - In the same historical `.symbols` map, helper functions were inlined into `updatePropsIndexed`/`trimCheckedIndexed`; whether `updatePropsLoop` and `trimCheckedLoop` survive `-O3 -Wl,--gc-sections` as distinct symbol-map entries is **UNRUN**.
