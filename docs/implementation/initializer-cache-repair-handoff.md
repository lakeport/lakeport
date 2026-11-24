# Initializer-Cache Identity, Corruption & Planner Boundary Repair Handoff

- **Base commit**: `3b103ac8` (isolated worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-50b71de1`)
- **Mode**: **SOURCE IMPLEMENTATION + LIGHTWEIGHT FIXTURE PREPARATION ONLY** (zero Lean/C/`emcc`/full-CLI builds, zero browser/device/remote compilers, zero full-archive `llvm-nm` scans, zero `/dev/shm` usage; strictly non-overlapping with the active Linux compiler/GUI wave `8a0b010b-bb87-4e05-b187-f8cc95bdb4cf`).
- **Commit discipline**: Zero uncompiled Lean edits are committed to git. All Lean implementation, proof, and Lean runtime test edits are preserved in a verified `git apply --check` unified patch under disk-backed `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/`. Only verified lightweight Python/shell fixtures and this unnumbered handoff note are committed.
- **Boundary context**: P0 correctness work outside `lakeport-proof-admission/2` (see `docs/implementation/initializer-cache-review-boundary.md`). Proof admission covers Lean declarations, not native C/linker initializer overrides; this tranche does not claim proof admission is broken or claim unexecuted miscompiles.

---

## 1. Deliverable Inventory & Patch Integrity

### Unapplied Lean Source + Proof + Runtime Test Patch (Disk-Backed)

| Artifact | Files Covered | SHA-256 | Status |
|---|---|---|---|
| `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch` (3,710 lines) | `packages/lakeport-cli/src/LakeportCli/WasmCache.lean`, `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean`, `packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean`, `packages/lakeport-cli/tests/initializer_cache_runtime_test.lean` | `a41d96a655d582987979816a7078b73a57fb85f51ade34a8dd79a26daf6be574` | **UNAPPLIED / UNCOMPILED** (`git apply --check` PASS on base `3b103ac8` and on committed HEAD) |

### Committed Non-Lean Deliverables (Worktree)

- `packages/lakeport-cli/tests/initializer_cache_fixtures.py`: Lightweight patch/ownership/shortcut audit, in-memory extraction + standalone Linux `sh -n` / POSIX `awk` verification of patched `appleInitTreeshakeShellLines`, 7-scenario differential C fixture corpus generator, 10-fixture cache-tamper corpus generator, and future guarded `--run-differential` runner.
- `packages/lakeport-cli/tests/run_initializer_cache_wave.sh`: Disk-backed (`never /dev/shm`) runner supporting lightweight `--mode self-test` and the source-bound post-build `full-wave` entry described in Section 6.
- `docs/implementation/initializer-cache-repair-handoff.md`: This handoff note.

### Preserved Public APIs (Zero Caller Edits Required)

All existing public call sites (`WebBuild.lean`, `DesktopPackager.lean`, `IosPackager.lean`, `ApkPackager.lean`, `TestCompiler.lean`, and `build.sh`) require **zero changes**:

- `WasmCache.loadCachedArchiveSymGraph` (delegates to new `loadCachedArchiveSymGraphDetailed`)
- `WasmCache.scanPathsWithNm` (delegates to new `scanPathsWithNmAt`)
- `WasmCache.computeTreeshakePlan` (paired with new fail-closed `computeTreeshakePlanStrict`)
- `WasmCache.buildWasmInitTreeshake` (delegates to new injectable `buildWasmInitTreeshakeWith`)
- `NativeOpt.buildNativeInitTreeshake` (delegates to new `buildNativeInitTreeshakeDetailed`)
- `NativeOpt.appleFwCacheShellLines` and `NativeOpt.appleInitTreeshakeShellLines`
- `NativeOpt.compileNativeCachedBatch` and `WasmCache.compileObjectsFast` scheduling/atomic-settle code were **not** rewritten.

---

## 2. Proposed Source Repairs in the Uncompiled Lean Patch

### A. Strict Versioned Symbol-Graph Cache (`lakeport-symgraph/3` + `lakeport-symgraph-receipt/3`)
- **Key identity (`SymGraphKeyInput` -> `computeSymGraphKey`)**: Canonical bijectively escaped, sentinel-delimited key preimage hashed to full 64-hex SHA-256 (no 24-char truncation). Binds schema, requested + `realPath`-resolved `nm` binary path, actual `nm` executable SHA-256 bytes, `nm` arguments (`-g -P`), `LC_ALL`, and ordered canonical `(tag, realPath, sha256)` archive specs.
- **Strict payload & receipt admission (`validateSymGraphV3Lines`, `validateSymGraphV3Pure`, `parseSymGraphReceiptJson`)**:
  - Rejects legacy `lakeport-symgraph/2`, empty files, header-only files, missing trailing newline, malformed or unknown TSV rows (no silent skipping), malformed escapes, archive inventory/order/SHA-256 mismatches, duplicate/out-of-order `O`/`D`/`U` records, dangling `D`/`U` records, missing objects for any declared archive tag, mismatched `END` counts, and mismatched `body_sha256` or `payload_sha256`.
  - Refuses unreceipted payloads or mismatched receipts and rebuilds via the actual `nm` scanner.
  - Self-validates freshly scanned graphs via `validateSymGraphV3Pure` before atomic staged publication (`payload` published first, `receipt` published second via `atomicWriteTextVerified`).
- **Fresh scanner hardening (`parseNmPosixStrict`)**:
  - Validates POSIX `nm -g -P` output strictly (2..4 whitespace tokens, valid single-char symbol type, non-empty member header, non-zero object count, zero control characters) and fails closed on bad scanner output without publishing.
  - Fixes a real multi-archive same-tag object-key collision bug (`ApkPackager.lean` passes two `"Std"` archives; old code reset `idx := 0` per archive, colliding `Std#1:...` keys) by keying objects as `{tag}@{archIdx}#{objIdx}:{member}`.

### B. Strict Wasm & Native Initializer Stub Cache (`lakeport-init-stub/2`)
- **Shared admission core (`StubCacheKeyInput`, `tryVerifiedStubHit`, `validateAndPublishStubObject`, `validateStubReceiptPure`, `validateObjectHeaderBytes`)**:
  - Full 64-hex SHA-256 key binding `targetTag`, `targetTriple` (`wasm32-unknown-emscripten` or inferred native triple), generated C SHA-256, full flags list, resolved compiler/tool executable files + SHA-256 bytes (`emcc`, `emcc.py`, `clang`, optional `.emscripten` for Wasm; `realPath(cc)` + `-print-prog-name=cc1` backend probe for native), and relevant environment boundary (`EMSDK`, `EM_CACHE`, `EM_CONFIG`, `LC_ALL`, `WEBRT_DIR` / `LC_ALL`).
  - Compiles with `-MD -MF` into private staged temporary files (`stageC`, `stageO`, `stageDep`) and strictly parses + hashes all transitive headers (`parseMakeDepfileStrict`, `hashDepfileHeadersStrict`).
  - Validates on-disk object header format & target (`validateObjectHeaderBytes`: `\0asm\1\0\0\0` for Wasm32, `BC\xc0\xde` for `-flto` LLVM bitcode, ELF magic + `ET_REL=1` + inferred class/machine for Linux/Android x86_64/aarch64/armv7/x86).
  - Self-validates via `validateStubReceiptPure` before atomic publish (`finalO` first, `finalReceipt` second) and cleans up all staged files on failure so interrupted/failed compiles never publish partial artifacts.
  - On hit, re-hashes all declared transitive headers on disk, verifies current `toolFiles` digests, validates on-disk `.o` header bytes + SHA-256 + non-zero byte size, and requires `validateStubReceiptPure == .ok ()`; any tamper, target swap, compiler byte change, or header byte change at the same path rejects the hit and triggers a clean rebuild.
  - Preserves `LAKEPORT_NO_INIT_TREESHAKE=1` disable switch and `Toolchain.runEm` coordination locks.

### C. Deterministic Planner & Lean 4.35 `module`-System Repair
- **Determinism**: Eliminated `Std.HashMap.toArray` / `Std.HashSet.toArray` iteration-order nondeterminism by sorting objects, symbols, dead stubs, and forwarded live targets in canonical codepoint/UTF-8 byte order (`strCodepointLt`).
- **Lean 4.35 `module`-system `runtime_initialize_*` / `meta_initialize_*` gap repaired**: Inspected generated C under `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/LakeportWeb.Wire.UInt32.c`: Lean 4.35 `module` files emit `runtime_initialize_*` / `meta_initialize_*` with the same `lean_object* (uint8_t builtin)` signature. The previous planner skipped all 4 `isModInitSym` prefixes during BFS and stubbed dead ones as `lp_ts_noop`, yet only recorded edges and forwarded for `initialize_*`. `WasmCache.computeTreeshakePlan` (and `NativeOpt.appleInitTreeshakeShellLines`) now track edges and forward across all 4 prefixes, including `runtime_initialize_Init` and `runtime_initialize_Std` plus mandatory core `runtime_initialize_Init_{Core,Prelude,System_IO}`.
- **Fail-closed C-identifier & referential integrity check (`validateGraphForTreeshake`, `computeTreeshakePlanStrict`)**: Rejects any graph with dangling `defs`/`undefs` object keys or non-C-identifier initializer symbol names before emitting C.

### D. Separate Apple POSIX `sh` + `awk` Boundary (`NativeOpt.appleInitTreeshakeShellLines`)
- Removed silent `2>/dev/null || true` failure swallowing on all 5 `$NM -g -P` scans and added explicit `[ -s "$TS_DIR/<tag>.nm" ]` non-empty assertions.
- Added fail-closed POSIX AWK validation (strict 2..4 tokens, `/^[A-Za-z?]$/` symbol type, non-empty member header, non-zero object count per tag, C-identifier validation via `/^[A-Za-z_][A-Za-z0-9_]*$/`).
- Mirrored 4-prefix `is_init` forwarding + `runtime_initialize_Init`/`runtime_initialize_Std` retention and added deterministic POSIX AWK insertion sort (`sort_arr`) so emitted `init_treeshake.c` is deterministic across AWK implementations.
- Compiled to staged `init_treeshake.tmp.o`, asserted non-empty, then `mv -f` to `init_treeshake.o`.

### E. Unsupported Comment & Docstring Corrections
- Removed unsupported `>50%`, `~8-minute`, `"slashes"`, and `"Sound"` claims from `WasmCache.lean` module docstrings, `NativeOpt.lean` module docstrings, `computeTreeshakePlan` generated C header comment, and `appleInitTreeshakeShellLines` shell + generated C header comments.

---

## 3. Formal Scope, Proof Obligations & Explicit Trust Boundaries

### Proposed Theorem Subjects (Kernel Checking Remains UNRUN)
The source-only shortcut scan detects no `sorry`, `admit`, `native_decide`, `implemented_by`, `Lean.ofReduceBool`, `Lean.trustCompiler`. This is not a kernel or axiom-closure result. Intended subjects:
1. **Bijective escaping & canonical key-preimage injectivity**:
   - `unescapeChars_escapeChars`, `unescapeField_escapeField`, `escapeChars_injective`, `escapeField_injective`, `escapeChars_no_delim`
   - `encodeKeyFieldsChars_injective`, `encodeKeyFields_injective`
   - `symGraphKeyFields_injective`, `encodeSymGraphKeyPreimage_injective`
   - `stubCacheKeyFields_injective`, `encodeStubCacheKeyPreimage_injective`
2. **Strict `lakeport-symgraph/3` rejection & admission**:
   - Universal theorems: `validateSymGraphV3Lines_rejects_bad_header`, `validateSymGraphV3Pure_rejects_empty`, `validateSymGraphV3Pure_rejects_header_only`, `validateSymGraphV3Lines_rejects_header_and_meta_only`, `validateSymGraphV3Lines_rejects_missing_trailing_nl`
   - Concrete `rfl` witnesses: valid v3 admission, legacy v2 rejection, bad digest, `nm_sha256` mismatch, archive `sha256` mismatch, unknown TSV row, dangling `D` record, out-of-order `D` records, `END` count mismatch, empty object inventory for non-empty archive.
3. **Strict object-header & stub-receipt admission**:
   - Universal theorems: `validateObjectHeaderBytes_wasm_rejects_elf`, `validateObjectHeaderBytes_elf_rejects_wasm`, `validateStubReceiptPure_sound`, `validateStubReceiptPure_rejects_obj_tamper`, `validateStubReceiptPure_rejects_compiler_change`, `validateStubReceiptPure_rejects_header_change`
   - Concrete `rfl` witnesses: Wasm32, LLVM bitcode, ELF64 x86_64/AArch64 `ET_REL`, wrong `e_type` (`ET_EXEC`), wrong machine/class, truncation, stub receipt schema/key/target/hash/tool/header/flags/env/zero-sha rejections, and `parseMakeDepfileStrict` witnesses.

### Explicit Trust Boundaries (NOT Proved by Kernel Theorems)
1. **SHA-256 collision resistance**: Proposed theorem statements concern collision-freedom of structured key preimage strings (kernel checking remains unrun); collision resistance of finite 256-bit SHA-256 digests is an explicit cryptographic assumption, never asserted as injectivity.
2. **Unsigned local receipts**: Local `.receipt.json` files detect corruption, truncation, stale artifacts, target mismatches, and compiler/header drift; they do **not** cryptographically authenticate against hostile same-UID rewrites of both artifact and receipt.
3. **External tools & C/linker/FFI semantics**: `llvm-nm`/`nm`, `emcc`/`clang`/`gcc`, linker archive resolution, and runtime initializer equivalence for arbitrary C/FFI side effects, initializer-only dependencies (scenario `02_initializer_only_dep_boundary`), source sibling order inside pruned aggregators (`03_sibling_order_and_reentrancy`), and opaque FFI hooks (`07_opaque_ffi_ctor_boundary`) are empirical boundaries gated by differential testing against `LAKEPORT_NO_INIT_TREESHAKE=1`.
4. **Apple Mach-O boundary**: `appleInitTreeshakeShellLines` is a separate POSIX `sh` + `awk` implementation. Linux `sh -n` + POSIX `awk` verification checks syntax, determinism, and synthetic `.nm` fail-closed handling only — it is **not** macOS/Mach-O acceptance.

---

## 4. Verification Summary (Executed vs. Explicitly UNRUN)

### Executed Lightweight Checks (PASS)
- `python3 -m py_compile packages/lakeport-cli/tests/initializer_cache_fixtures.py` -> **PASS**
- `bash -n packages/lakeport-cli/tests/run_initializer_cache_wave.sh` -> **PASS**
- `packages/lakeport-cli/tests/run_initializer_cache_wave.sh --mode self-test --patch /home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch --task-dir /home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123` -> **PASS** (receipt: `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/self-test-receipt.json`):
  - `git apply --check` PASS, ownership boundary verified, 0 forbidden proof shortcuts, 0 `/dev/shm` references.
  - Extracted patched `appleInitTreeshakeShellLines`: `sh -n` PASS, valid 4-prefix + dead-cycle fixture PASS, byte-identical repeat determinism PASS (`generated_c_sha256: 8078d1289527e51094366af8e82364235defe22c62f78d1b254e6655b1db09d6`), all 5 negative fail-closed cases exited `1`.
  - Materialized 7 differential C scenarios (`differential-corpus/`, **UNCOMPILED**) and 10 cache-tamper fixtures (`cache-tamper-corpus/`).

### Explicitly UNRUN Gates (Deferred to Parent's Guarded Combined Compile/Test Wave)
- **UNRUN**: `packages/lakeport-cli/build.sh` compilation of patched `WasmCache.lean` + `NativeOpt.lean` (combined with pending `Setup` review repairs).
- **UNRUN**: Lean 4.35 kernel proof typechecking & `#print axioms` audit on `packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean`.
- **UNRUN**: Compilation and execution of `packages/lakeport-cli/tests/initializer_cache_runtime_test.lean`.
- **UNRUN**: Execution of the 7-case differential C corpus (`--run-differential`) and Wasm/native CLI differential comparison against `LAKEPORT_NO_INIT_TREESHAKE=1`.
- **UNRUN**: macOS/iOS Mach-O acceptance on a macOS host.

---

## 5. Parent Harness Review and Next Compiled Wave

Parent integrated the non-Lean handoff as `664dca97`; the Lean patch remains
unapplied. The original `full-wave` driver was not a verified compile driver:
it redirected `XDG_CACHE_HOME` (and therefore compile-lock identity), referenced
nonexistent `.build/lib` artifacts, had no per-launch resource admission, and
checked only a forbidden-axiom denylist. That implementation was removed. The replacement described in Section 6 never
applies patches or builds the CLI; it consumes the actual retained `LAKEPORT_CLI_BUILD_DIR/olean` and `obj` outputs,
canonical non-blocking compile locks, per-launch resource checks, strict complete
axiom-subject/allowlist checking, and an observed source-bound CLI receipt.
Neither that future build nor the proposed proofs are accepted by this handoff.

The differential runner also previously allowed a PASS without `--awk-script`,
compared only return codes for one category, and ignored trace differences in
order/reentrancy and boundary scenarios. Parent repaired these paths: an existing
planner is mandatory before outputs/compilers; exit status, stdout and stderr
must match for all seven scenarios, and each reference fixture must exit zero; mismatch receipts say `ok: false` and return
nonzero. A boundary label explains uncertainty and cannot exempt a mismatch.
Direct C-corpus execution now uses the existing proof-audit resource guard,
canonical non-blocking lock pair, bounded process-group execution, and a 2 GiB
RSS limit before each subprocess. Nested output aliases cannot escape the owned
task directory or resolve into shared memory.

Parent executed seven non-compiler regression groups in
`packages/lakeport-cli/tests/test_initializer_cache_harness.py`, including missing
planner rejection, equal-exit trace/order/stderr mismatches, all corpus categories,
missing guarded entry, nested output escape, symlinked shared-memory scratch and
full-wave refusal before mutation. Recording tool doubles are used for the corpus
loop test; that test is not actual C or production planner execution.

The lightweight self-test remains runnable:

```sh
packages/lakeport-cli/tests/run_initializer_cache_wave.sh \
  --mode self-test \
  --patch /home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch \
  --task-dir /home/ubuntu/.cache/lakeport/tasks/initializer-parent-selftest
python3 -m unittest discover -s packages/lakeport-cli/tests -p test_initializer_cache_harness.py -v
```

Parent's actual self-test receipt is retained under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/initializer-parent-selftest/`.
It verifies extracted Linux shell/AWK handling and materializes uncompiled
corpora. It does not execute the new Lean planner, test the real cache-hit paths,
prove initializer-effect equivalence, or establish macOS/Wasm acceptance.

After Linux releases its compiler wave, the required work remains: apply the
non-overlapping Setup/cache patches in a prepared build checkout, compile/fix the
actual CLI, kernel-check the proof subjects, run the production tamper/differential
paths against the unpruned oracle, then capture the clean combined build and run
isolated managed-SDK setup Tests 1–6. Preserve every refusal/mismatch and all
historical receipts; do not turn boundary failures into optimization passes.

## 6. Prepared Post-Build Driver (Compiled Path Still UNRUN)

`initializer_cache_postbuild.py`, reached through `--mode full-wave`, consumes a
previously captured CLI build instead of rebuilding it or applying source patches.
It requires explicit CLI binary, observed v2 receipt, exact toolchain manifest,
retained build directory and a planner file matching current NativeOpt source.
The read-only Node preflight checks live binary bytes, current CLI input closure,
current runtime assets and manifest bytes through the benchmark receipt validator
with final/observed/log-integrity requirements. Parent tested a positive original
`5038da19` checkout and a negative current-Setup checkout: the older binary passes
only its matching component binding and is rejected for the newer Setup inputs.

The prepared driver selects objects from build.sh's module inventory, excludes
Main.o and stray objects, checks generated-C stamps and host ELF64 relocatable
headers, and records source/C/object/olean digests. It checks pinned observed
Lean/leanc tool hashes, complete fresh `#print axioms` subjects with the standard
three-axiom allowlist, and revalidates inputs before reporting success. Each Lean,
link and runtime step uses canonical non-blocking locks and bounded execution.
The separate C-corpus child acquires those locks itself. No XDG cache-root override
changes shared lock identity. Compiler-output policy checks remain distinct from
independent kernel replay, and unsigned local receipts are not attestations.

A prepared invocation after the combined build has been captured is:

```sh
packages/lakeport-cli/tests/run_initializer_cache_wave.sh \
  --mode full-wave --task-dir /home/ubuntu/.cache/lakeport/tasks/combined-cli/postbuild \
  --cli-build-dir /home/ubuntu/.cache/lakeport/tasks/combined-cli/build \
  --cli-bin packages/lakeport-cli/bin/lakeport \
  --cli-receipt /home/ubuntu/.cache/lakeport/tasks/combined-cli/cli-build-receipt-v2.json \
  --toolchain-config /home/ubuntu/.cache/lakeport/tasks/combined-cli/toolchain.json \
  --awk-script /home/ubuntu/.cache/lakeport/tasks/combined-cli/current-treeshake.awk
```

Those combined-build paths are planned outputs, not existing accepted artifacts.
Thirteen lightweight test groups pass, covering proof-log completeness and custom
axioms, missing inputs before mutation, object format/target/stamp checks, module
inventory selection, trace comparison and safe entry. The actual patched Lean
proof compilation, runtime test link/execution, synthetic C corpus execution and
real production Wasm/native/Mach-O differential gates remain **UNRUN**. The cache
IO test uses compiler/nm doubles; the extracted-AWK C corpus does not establish
production Lean-planner equivalence. A post-build component PASS explicitly keeps
those broader differential gates open.
