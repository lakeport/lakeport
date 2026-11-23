# Independent Source & Lightweight Review: Initializer Cache & Treeshake Repair Recipe

- **Review scope**: Independent source and lightweight Python/shell/AWK fixture review ONLY.
- **Worktree / Base**: Branch `t3/review-initializer-cache` at parent commit `9c7d690b` (`/home/ubuntu/.t3/worktrees/lakeport/t3-64d0df17`).
- **Reviewed historical patch (unapplied, untouched)**:
  - Path: `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch`
  - Lines: `3,710`
  - SHA-256 (verified): `a41d96a655d582987979816a7078b73a57fb85f51ade34a8dd79a26daf6be574`
  - Patched targets: `packages/lakeport-cli/src/LakeportCli/WasmCache.lean`, `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean`, `packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean`, `packages/lakeport-cli/tests/initializer_cache_runtime_test.lean`.
- **Reviewed committed files**:
  - `packages/lakeport-cli/tests/initializer_cache_fixtures.py`
  - `packages/lakeport-cli/tests/run_initializer_cache_wave.sh`
  - `packages/lakeport-cli/tests/initializer_cache_postbuild.py`
  - `packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs`
  - `packages/lakeport-cli/tests/test_initializer_postbuild.py`
  - `packages/lakeport-cli/tests/test_initializer_cache_harness.py`
  - `docs/implementation/initializer-cache-repair-handoff.md`
  - Callers & build glue (read-only): `packages/lakeport-cli/build.sh`, `packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean`, `DesktopPackager.lean`, `ApkPackager.lean`, `IosPackager.lean`, `Toolchain.lean`, `Ffi.lean`, `Build/LeanScheduler.lean`.
  - Retained Lean 4.35 generated C (read-only): `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/LakeportWeb.Wire.UInt32.c`.
- **Execution boundary**: ZERO Lean/C/Swift/Java/`emcc`/CLI builds, ZERO full-archive `nm` scans, ZERO browser/GUI/device/remote commands, ZERO compile locks, ZERO `/dev/shm` usage, ZERO live source/patch/fixture mutations. All reconstructions were performed in a disk-backed scratch directory under `/home/ubuntu/.cache/lakeport/tasks/` and cleaned afterward.

---

## Executive Verdict

The unapplied patch makes real structural progress over the legacy cache (full 64-hex SHA-256 preimages with bijective escaping and sentinel framing, strict `lakeport-symgraph/3` body-digest validation, `-MD -MF` transitive header receipts, ELF/Wasm object-header checks, deterministic sorting, and fail-closed Apple shell `nm` handling), and preserves all existing public CLI caller signatures and `LAKEPORT_NO_INIT_TREESHAKE=1`.

However, this review identifies **8 principal findings** (4 P0 promotion blockers, 3 P1 correctness/concurrency/admission defects, 1 P2 proof-coverage/audit-boundary finding) across the unapplied Lean patch and the committed post-build/fixture harness. **Neither the unapplied recipe nor the current post-build/differential harness is promotion-ready without fixing P0–P1 defects and executing all deferred compiled/runtime gates.**

---

## Prioritized Findings

### Finding 1 [P0 — CONFIRMED Patch Source Defect]: Native Target/Arch Validation Bypass & Android `x86` Inversion + Incomplete Compiler/Env Identity

- **Locations**:
  - Patch lines `1124–1139` (`inferNativeExpectedTarget`, reconstructed `WasmCache.lean:1357–1368`)
  - Patch lines `1846–1861` (`resolveNativeCompilerToolFiles`, `WasmCache.lean:2053–2068`)
  - Patch lines `74–90` (`buildNativeInitTreeshakeDetailed`, `NativeOpt.lean:227–260`)
  - Live callers: `DesktopPackager.lean:1119–1122,1279–1281`; `ApkPackager.lean:546,553–558,628–630`.
- **Defect**:
  1. **Linux ELF arch/class validation disabled in production**: `DesktopPackager.lean:1280` passes `targetTag = s!"linux-{linuxProfile}"` (`"linux-release"` or `"linux-debug"`) with `genFlags` containing no `--target=` flag. `inferNativeExpectedTarget` falls through to `.elfRel none none`, so `validateObjectHeaderBytes` accepts *any* ELF class/machine (e.g., an AArch64 or ARM32 `.o` in a Linux x86_64 cache). `inferNativeTargetTriple` likewise collapses to `"linux-release"` instead of the actual compiler target triple.
  2. **`-I` include paths corrupt target inference**: `inferNativeExpectedTarget` substring-scans `combined := targetTag ++ " " ++ " ".intercalate cflags` in fixed order `arm64|aarch64` → `armeabi-v7a|armv7` → `x86_64|amd64` → `android-x86|i686`. On Android `x86` (`targetTag = "android-x86"`), standard NDK sysroot include flags contain `.../prebuilt/linux-x86_64/...`; `"x86_64"` matches *before* `"android-x86"`, forcing `.elfRel (some 2) (some 62)` (ELF64 x86_64) and hard-rejecting every valid ELF32 `EM_386 (3)` object (silently degrading to unpruned `#[]` at `ApkPackager.lean:632`). The same inversion breaks `armeabi-v7a` or `x86_64` builds whenever any `-I` directory contains `arm64`/`aarch64`.
  3. **NDK/Clang wrapper blind spot**: `resolveNativeCompilerToolFiles` probes `ccReal -print-prog-name=cc1`. Clang has no standalone `cc1` binary and prints bare `"cc1"` (no `/`). When `cc` is an Android NDK wrapper script (`<triple><minSdk>-clang`, `ApkPackager.lean:546`), `toolFiles` hashes only the shell wrapper and **never hashes the actual `clang` executable**.
  4. **Unsanitized/unbound native compiler env & omitted `-w` flag**: `NativeOpt.lean:227–232,252` binds only `[("LC_ALL", "C")]` and does not unset or bind `CPATH`, `C_INCLUDE_PATH`, `COMPILER_PATH`, `GCC_EXEC_PREFIX`, `PATH`, `LD_PRELOAD`, or `LD_AUDIT` (unlike Wasm's `Toolchain.buildEnv`), and omits `"-w"` from `keyInput.flags` despite passing `"-w"` at `NativeOpt.lean:286`.
- **Minimal counterexample**:
  - Linux: `inferNativeExpectedTarget "linux-release" ["-Oz", "-fPIC", "-I", "/opt/lean/include"]` → `.elfRel none none` → admits `elf64Arm64RelHdr` (`class=2, mach=183`).
  - Android x86: `inferNativeExpectedTarget "android-x86" ["-I", "/ndk/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/include"]` → `.elfRel (some 2) (some 62)` → rejects valid ELF32 `EM_386` stub.
- **Promotion blocker**: **YES** — breaks target-architecture enforcement on Linux desktop and breaks Android `x86` stub admission.
- **Smallest acceptance case**: Query exact target triple from the compiler (`cc <target-flags> -dumpmachine`), parse target only from `targetTag` / `-target` / `--target=` / `-dumpmachine` (never `-I` paths), resolve the real Clang binary behind wrapper scripts (e.g., via `-###` or sibling `clang` resolution), sanitize native `envVars`, and test both counterexamples in `initializer_cache_runtime_test.lean`.

---

### Finding 2 [P0 — CONFIRMED Patch Source Defect]: Lean 4.35 Cross-Prefix Edge Conflation, Live/Dead Duplicate Init Hijack, and ELF `u`/`v` Symbol-Type Misclassification

- **Locations**:
  - Patch lines `1754–1762` (`parseNmPosixStrict`, `WasmCache.lean:1983–1990`)
  - Patch lines `2274–2450` (`computeTreeshakePlan`, `WasmCache.lean:2434–2587`)
  - Patch lines `286–302, 345–410` (`appleInitTreeshakeShellLines`, `NativeOpt.lean:454–468,505–582`)
  - Reference generated C: `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/LakeportWeb.Wire.UInt32.c:388–446`.
- **Defect (reproduced against extracted `treeshake.awk`)**:
  1. **Cross-prefix edge conflation (CX1)**: Real Lean 4.35 `module` objects define `initialize_M`, `runtime_initialize_M`, and `meta_initialize_M` in the same `.o` file (`LakeportWeb.Wire.UInt32.c:393,411,425`), where `runtime_initialize_M` calls only `runtime_initialize_*`, `meta_initialize_M` calls `runtime_initialize_Init`, and `initialize_M` calls `initialize_*` plus intra-object `runtime_initialize_M` and `meta_initialize_M`. Both planners attach the object's *entire* `undefs` init set to *every* defined init symbol (`WasmCache.lean:2500–2519`, `NativeOpt.lean:509–534`). Running extracted `treeshake.awk` on a single `DeadMod.o` defining all three prefixes with `undefs = [initialize_Std_Live, runtime_initialize_Std_Live]` emitted `runtime_initialize_DeadMod` and `meta_initialize_DeadMod` **calling `initialize_Std_Live`** (wrong phase/prefix!). Intra-object calls are also invisible to `undefs`, and root-aggregator fallback (`WasmCache.lean:2509–2514,2532,2559–2570`) handles only `initialize_`/`runtime_initialize_`, omitting `builtin_initialize_`/`meta_initialize_`.
  2. **Live + dead duplicate initializer definition hijack (CX2)**: Neither planner excludes `liveInitSet` (or `app` defs) from `deadInits`. When `LiveMod.o` (live) and `DeadMod.o` (dead) both define `initialize_Shared`, extracted `treeshake.awk` emitted `lean_object* initialize_Shared(uint8_t builtin) { return lp_ts_noop(builtin); }` — causing duplicate-symbol link failures or overriding the live initializer.
  3. **ELF symbol-type `u`/`v` misclassification (CX3)**: Both `parseNmPosixStrict` (`WasmCache.lean:1983`) and `treeshake.awk` (`NativeOpt.lean:454`) treat `u` (`STB_GNU_UNIQUE`, a GNU ELF **defined** global) as *undefined* and fall through `v` (ELF **weak undefined** object) into the `else` branch as a *definition*. Running extracted `treeshake.awk` on `Provider.o` (`_g_unique u 0 4`) and `Consumer.o` (`_weak_obj v`) + `RealWeakDef.o` (`_weak_obj V 0 4`) pruned **both** `initialize_Provider` and `initialize_RealWeakDef` to `lp_ts_noop`.
  4. **Lexicographic reordering & planner-parity / Apple-root gaps**:
     - `targets := dedupSortedStrs targets` (`WasmCache.lean:2571`, `NativeOpt.lean:569`) emits forwarded live initializers in alphabetical order, reversing any non-alphabetical source initialization order inside a pruned aggregator.
     - Symbol ownership tie-breaking diverges: Lean overwrites in lexicographic key order (`WasmCache.lean:2435–2440`); Apple AWK mixes last-wins (`app`/`fw`/`Std`) and first-wins (`Init`/`leanrt`) in `nm` order (`NativeOpt.lean:464–467`); real linkers resolve first-archive-member strong-over-weak.
     - Apple shell (`DesktopPackager.lean:583–592`, `IosPackager.lean:530–539`) scans only `$CORE_OBJS $GEN_OBJS` as `app.nm` and omits Swift objects (`$SWIFT_SRCS`, `$APP_MAIN`), SPM/XCFrameworks, and `libuv.a`/`libgmp.a`, so archive symbols referenced only from Swift/plugins/unscanned libs are invisible. Apple AWK also lacks Lean's `Init_Core.`/`Init_Prelude.`/`Init_System_IO.` filename fallback (`WasmCache.lean:2450–2452`) and strips a single leading `_` (`norm(s)`), which mutates legitimate `_`-prefixed symbols when run on ELF inputs.
- **Promotion blocker**: **YES** — unsound initializer forwarding/pruning under Lean 4.35 `module` objects and GNU/ELF `u`/`v` symbols.
- **Smallest acceptance case**: Treat `U`/`w`/`v` as undefined and `u` as defined; subtract `liveInitSet` and `app`-defined symbols from `deadInits`; restrict per-prefix edge propagation (or conservatively treat multi-prefix dead objects with mixed `undefs` as live); align `symToObj`/`sym_owner` precedence; pass real compiled Wasm + Linux enabled-vs-disabled differential tests including a Lean 4.35 `module` file.

---

### Finding 3 [P0 — CONFIRMED Committed Fixture & Driver Defect]: Differential Harness Guarantees Failure on Working Pruners, Masks Order Reversal, and Never Tests the Lean Planner

- **Locations**:
  - `packages/lakeport-cli/tests/initializer_cache_fixtures.py:504–668,751–785,917–920,957,1025–1029,1055`
  - `packages/lakeport-cli/tests/initializer_cache_postbuild.py:165–171`
- **Defect (reproduced in CX4)**:
  1. **Guaranteed self-failure (`ok: false`) on any functioning pruner**: Line `1055` requires `len(results) == 7 and all(r.get("trace_matches") is True for r in results)`, where `trace_matches` (`:919`) enforces exact `(returncode, stdout, stderr)` equality.
     - Scenarios `02_initializer_only_dep_boundary` (`:550–582`) and `07_opaque_ffi_ctor_boundary` (`:751–785`) are *deliberately constructed* to print `TRACE:boundary:side_effect_only_init` / `TRACE:ffi:hook_ran` + `HOOK:1` when unpruned and omit them when pruned.
     - Worse, even Scenario `01_live_closure_side_effect` (`category: must_match_pruned_vs_unpruned`, `:504–548`) puts `lp_trace("init:Std_Dead_SHOULD_BE_PRUNED")` inside `lib_dead.c`! Running extracted `treeshake.awk` on Scenario 01's `.nm` (CX4) generates `initialize_Std` forwarding only to `initialize_Std_Live` and stubbing `initialize_Std_Dead` as `lp_ts_noop`. Thus unpruned prints `TRACE:init:Std_Dead_SHOULD_BE_PRUNED` while pruned omits it — making Scenario 01 fail `trace_matches` **precisely when pruning works** (and pass only if pruning is a no-op!). Because `initializer_cache_postbuild.py:170–171` aborts when `--run-differential` returns non-zero, `full-wave` cannot pass on a working pruner.
  2. **False-pass ordering fixtures**: Scenario `03_sibling_order_and_reentrancy` (`:608–614`) calls `LiveA` before `LiveB`, and Scenario `04_init_error_propagation` (`:648–654`) calls `A_Fail` before `B_After`. Both already match alphabetical order, completely hiding the planner's lexicographic reordering (`LiveB` before `LiveA`, or `Z_Fail` before `A_After`, would reverse execution order!).
  3. **Production planner & tag paths unexercised; missing `LC_ALL=C`**: `_run_differential_locked` (`:1024–1028`) places every `lib_*.c` into `fw.nm` (never exercising `Init`/`Std` root-aggregator branches in `treeshake.awk:515–522,565–568`), omits `LC_ALL=C` in `_WAVE_ENV` (`:957`), and runs only the extracted Apple AWK script — never the compiled Lean `WasmCache.computeTreeshakePlan` or actual Wasm/Linux CLI builds.
- **Promotion blocker**: **YES** — makes `--mode full-wave` self-contradictory and leaves the actual Lean planner differentially untested.
- **Smallest acceptance case**: Remove observable stdout from `lib_dead.c` in Scenario 01 (verify pruning by archive/symbol check, not a dead-path `printf`); add reversed-alphabetical order & error-short-circuit fixtures (`LiveB -> LiveA`, `Z_Fail -> A_After`); classify boundary scenarios (`02`, `07`) as explicit divergence witnesses reported in `boundaries` without masking genuine equivalence failures; set `LC_ALL=C`; add a separate real compiled Lean-planner + Wasm/Linux CLI (`LAKEPORT_NO_INIT_TREESHAKE=1` vs enabled) differential gate.

---

### Finding 4 [P0 — CONFIRMED Committed Post-Build Driver & Runtime Test Defect]: `--cli-build-dir` Is Unbound to Observed CLI Provenance, and Runtime Test Pollutes the Global Cache

- **Locations**:
  - `packages/lakeport-cli/tests/initializer_cache_postbuild.py:57–85,108–138,155–180`
  - `packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs:6–25`
  - Patch lines `3511–3519, 3550–3557, 3650–3655` (`initializer_cache_runtime_test.lean:279–324,411–418`)
- **Defect (reproduced in CX6)**:
  1. **Unbound `--cli-build-dir` provenance gap (CX6)**: `check_initializer_cli_receipt.mjs` validates `--cli-bin` against `--cli-receipt` and current git source, but `--cli-bin` is never executed by `initializer_cache_postbuild.py`. Instead, `proof-axioms`, `runtime-lean`, and `runtime-link` consume `--cli-build-dir/{olean,c,obj}`. `build_objects()` checks only `obj/<mod>.sha == sha256(c/<mod>.c)` and host ELF64 headers, **never verifying** that `--cli-build-dir`'s `.olean`/`.c`/`.o` (or `cli_ffi.o`, which has no `.sha` stamp) were actually produced from the current `.lean`/`.c` sources or captured in `--cli-receipt`. Reproduced in CX6: `build_objects()` accepted a stale build directory (`WasmCache.c` v1 + matching `.sha` + stale `.olean`) against a newer `WasmCache.lean` v2 source tree.
  2. **Global `~/.cache/lakeport/runtime-cache` pollution**: `initializer_cache_postbuild.py:109,135` strips `LAKEPORT_*` and sets `LAKEPORT_TASK_DIR=str(out / 'runtime')`, omitting `LAKEPORT_RUNTIME_CACHE_DIR`. Consequently, `initializer_cache_runtime_test.lean:280` (`loadCachedArchiveSymGraphDetailed` → `runtimeCacheRoot`) writes synthetic `symgraph-v3-*.{tsv,receipt.json}` artifacts directly into the shared global `~/.cache/lakeport/runtime-cache/` and never cleans them up.
  3. **Missing non-publication assertions**: In `initializer_cache_runtime_test.lean`, test #7 (malformed fresh `nm`, `:313–321`) and test #8 (failing Wasm compile, `:411–418`) assert only that an error was returned — they never check that zero `.tsv`/`.o`/`.receipt.json`/`.stage-*` files were created on disk for the failed key.
- **Promotion blocker**: **YES** — allows stale/mismatched `.olean`/`.o` artifacts to pass post-build proof/runtime checks under a valid unrelated CLI receipt, and leaks test artifacts into the global cache.
- **Smallest acceptance case**: Record retained `build_dir` artifact digests (`olean`, `c`, `obj`, `cli_ffi.o`) in the observed CLI capture receipt and enforce exact equality in `initializer_cache_postbuild.py`; pass `LAKEPORT_RUNTIME_CACHE_DIR=str(out / 'runtime-cache')` in `postbuild.py` (and add `cacheDirOverride?` to `loadCachedArchiveSymGraphDetailed`); assert directory emptiness for failed scan/compile keys and clean owned test scratch at exit.

---

### Finding 5 [P1 — CONFIRMED Patch Source Defect]: `lakeport-symgraph/3` Multi-Archive Coverage Bypass, Unchecked Receipt Fields, and Unenforced `LC_ALL`

- **Locations**:
  - Patch lines `1581–1602` (`validateSymGraphV3Lines`, `WasmCache.lean:1811–1838`)
  - Patch lines `2021–2054` (`parseSymGraphReceiptJson`, `WasmCache.lean:2197–2228`)
  - Patch lines `2096–2100, 2175` (`loadCachedArchiveSymGraphDetailed`, `WasmCache.lean:2268,2347`)
- **Defect**:
  1. **Multi-archive same-tag missing-archive bypass**: `WasmCache.lean:1829` checks `expected.archives.all fun a => parsedObjs.any fun o => o.tag == a.tag`. When two archives share a tag (e.g., `ApkPackager.lean:622–623` passing multiple `"Std"` archives), a cached/poisoned symgraph that omits *all* `O`/`D`/`U` rows for the second archive (`Std@2#...`) while adjusting `END` counts and `body_sha256` passes admission because `Std@1#...` satisfies `o.tag == "Std"` for both entries. `parseSymGraphV3BodyLoop` also never checks that `O` object keys reference a valid declared `archIdx`.
  2. **Unchecked receipt JSON fields**: `mkSymGraphReceiptJson` writes `"nm_args"` and `"archives"` (`WasmCache.lean:2246,2252`), but `parseSymGraphReceiptJson` (`:2197–2228`) never reads or checks either field. A receipt with `"archives": []`, wrong archive hashes, or missing `"nm_args"` is silently admitted.
  3. **Keyed `LC_ALL` not enforced on scanner**: If a caller passes `envVars` without `"LC_ALL"`, `loadCachedArchiveSymGraphDetailed` records `lcAll = "C"` (`.getD "C"`, `:2268`), yet passes `envVars` unchanged to `scanPathsWithNmAt` (`:2347`), inheriting the ambient process locale.
- **Minimal counterexample**: Construct a v3 TSV with `A\t0\tStd\t/a1.a\t<sha1>` and `A\t1\tStd\t/a2.a\t<sha2>`, include only `O\tStd\tStd@0#1:x.o`, set `END\t2\t1\t0\t0\t<hash>`, and strip `"archives"` from `.receipt.json` → both `validateSymGraphV3Pure` and `parseSymGraphReceiptJson` return `.ok`.
- **Promotion blocker**: **YES** (for multi-archive Android builds and strict receipt verification).
- **Smallest acceptance case**: Require every archive index `i ∈ [0, expected.archives.length)` to have at least one `O` record with prefix `s!"{expected.archives[i].tag}@{i}#"`; validate `"nm_args"` and `"archives"` array equality in `parseSymGraphReceiptJson`; explicitly inject `("LC_ALL", some lcAll)` into `nm` subprocess `envVars`.

---

### Finding 6 [P1 — CONFIRMED Patch Source Defect]: `parseMakeDepfileStrict` Mishandles Realistic Make Escaping, Colons in Target Paths, `-MP` Rules, and Admits Zero-Header Depfiles

- **Locations**:
  - Patch lines `1863–1904` (`splitMakeDepTokensAux`, `parseMakeDepfileStrict`, `WasmCache.lean:2070–2110`)
  - Patch lines `1207–1211` (`validateStubReceiptPure`, `WasmCache.lean:1441–1444`)
- **Defect**:
  1. **First-colon split breaks colon-containing paths**: `cleaned.splitOn ":"` (`:2101`) splits on the first `:` anywhere in the target path (e.g., `/work/run:1/.stage.o: /work/run:1/.stage.c /inc/lean.h`), misparsing the rest of the `.o` path as a dependency and failing `hashDepfileHeadersStrict`.
  2. **Incomplete Make unescaping & `-MP` breakage**: `splitMakeDepTokensAux` (`:2070–2083`) handles only `\ ` and `\t`, failing to decode GCC/Clang Make escapes `$$` (literal `$`), `\#` (literal `#`), and `\\ ` (escaped backslash before delimiter). If user `cflags` include `-MP`, GCC/Clang appends phony rules `header.h:\n`, which `":".intercalate` turns into bogus `header.h:` header paths that fail `pathExists`.
  3. **Zero-header depfile silently admitted**: `rawToks.isEmpty` (`:2105`) is checked *before* filtering out `mainSrc`/`mainSrcReal` (`:2108`). A depfile containing only `"stub.o: stub.c\n"` returns `.ok []`, and `validateStubReceiptPure` (`:1441–1444`) permits `r.headers = []` even though every generated `init_treeshake.c` unconditionally `#include <lean/lean.h>`.
- **Minimal counterexample**:
  - `parseMakeDepfileStrict "stub.o: stub.c\n" "stub.c" "/abs/stub.c"` → `.ok []`.
  - `parseMakeDepfileStrict "/tmp/a:b/stub.o: /tmp/a:b/stub.c /inc/lean.h\n" "/tmp/a:b/stub.c" "/tmp/a:b/stub.c"` → `.ok ["/inc/lean.h", "b/stub.o:"]`.
  - `parseMakeDepfileStrict "stub.o: stub.c /dir/a$$b/lean.h\n" "stub.c" "/abs/stub.c"` → `.ok ["/dir/a$$b/lean.h"]` (fails on-disk lookup for `/dir/a$b/lean.h`).
- **Promotion blocker**: **YES** (for robust `-MD -MF` header admission across real paths and zero-header rejection).
- **Smallest acceptance case**: Parse only the first Make rule up to an unescaped `:` followed by whitespace/EOL, decode `$$`, `\#`, `\\`, `\ `, reject `filtered.isEmpty` (and `r.headers.isEmpty` in `validateStubReceiptPure`), and add positive/negative witnesses in `initializer_cache_admission_proofs.lean`.

---

### Finding 7 [P1 — CONFIRMED Patch Source Defect]: Non-Reproducible Staged `.c` Names Cause Concurrent Stub-Publish Races; Missing Native Compile Locks & Caller `/dev/shm` Guards

- **Locations**:
  - Patch lines `2674–2680, 2750–2772` (`validateAndPublishStubObject`, `buildWasmInitTreeshakeWith`, `WasmCache.lean:2821–2826,2881–2921`)
  - Patch lines `95–138` (`buildNativeInitTreeshakeDetailed`, `NativeOpt.lean:238–306`)
- **Defect**:
  1. **Concurrent publish race & `STT_FILE` digest divergence**: Both Wasm (`WasmCache.lean:2899`) and native (`NativeOpt.lean:279`) compile from `.stage-{pid}-{now}-{key12}.c`. Because C compilers embed the input `.c` filename in ELF `STT_FILE` / debug metadata, two concurrent builds compiling the same `stubKey` (e.g., cold miss race or simultaneous rebuild after `lean.h` changes, since headers are not part of `stubKey`) produce *distinct* `outSha256` digests (`sha_A != sha_B`). `validateAndPublishStubObject` performs two unlocked renames (`finalO`, then `finalReceipt`): if Writer B renames `finalO` (`sha_B`) after Writer A renames `finalO` (`sha_A`) and before Writer A renames `finalReceipt` (`sha_A`), disk state is permanently mismatched (`finalO = sha_B`, `finalReceipt = sha_A`), AND `NativeOpt.lean:306` (`atomicCopyFileVerified verified.objPath outO verified.outSha256`) throws `"source sha256 mismatch"` and fails Writer A.
  2. **Missing canonical compile locks on native stub compile**: `WasmCache.buildWasmInitTreeshake` compiles via `Toolchain.runEm` (holding canonical `pure-compile.lock` + `lean-build.lock`), whereas `NativeOpt.buildNativeInitTreeshakeDetailed` (`NativeOpt.lean:284–288`) runs `IO.Process.output { cmd := cc, ... }` directly without `Toolchain.withCompileLocks`.
  3. **Missing `/dev/shm` symlink refusal on caller-supplied paths**: `buildWasmInitTreeshakeWith` (`cacheDir`) and `buildNativeInitTreeshakeDetailed` (`workDir`, `tmpDir`, `cacheDirOverride?`) create directories without calling `Toolchain.assertNotDevShm` (unlike `runtimeCacheRoot`, `run_initializer_cache_wave.sh`, and `initializer_cache_postbuild.py`).
- **Promotion blocker**: **YES** (for concurrent multi-build cache safety and canonical compile-lock conformance).
- **Smallest acceptance case**: Compile from a deterministic filename inside a private per-attempt subdir (e.g. `.stage-{stageTag}/init_treeshake.c` with `-fdebug-prefix-map` / `-ffile-prefix-map`), copy `outO` directly from `stageO` before publishing to shared cache (or serialize stub publication per key), wrap native `cc` in `Toolchain.withCompileLocks`, and call `Toolchain.assertNotDevShm` on `cacheDir`/`workDir`/`tmpDir`/`cacheDirOverride?`.

---

### Finding 8 [P2 — CONFIRMED Coverage/Audit Gaps + UNRESOLVED Compiled Questions]: Proof Scope Asymmetry, Lightweight Shortcut-Scanner Bypass, and Untouched Legacy Caches

- **Locations**:
  - Patch lines `1621–1662` (`WasmCache.lean:1848–1889`)
  - Patch lines `2890–3230` (`initializer_cache_admission_proofs.lean:1–340`)
  - Committed `packages/lakeport-cli/tests/initializer_cache_fixtures.py:56–63,124–141`
  - Untouched live caches: `NativeOpt.lean:56–187,348–380`; `WasmCache.lean:450–650`.
- **Confirmed findings**:
  1. **Proof coverage asymmetry**: Key-preimage injectivity (`encodeSymGraphKeyPreimage_injective`, `encodeStubCacheKeyPreimage_injective`) and `validateStubReceiptPure_sound` are genuine universal theorems over the *actual executed* pure functions (zero `sorry`/`admit`/`native_decide`/`implemented_by`/`unsafe`/custom `axiom` found in the patch). However, `validateSymGraphV3Lines` has **no universal soundness theorem** proving that `.ok v` implies `v.archives = expected.archives`, `hashFn bodyText = v.bodySha256`, exact `END` counts, and strict `O`/`D`/`U` ordering — only 5 universal header/truncation rejection lemmas plus concrete `rfl` point witnesses. `validateObjectHeaderBytes`, `parseNmPosixStrict`, `parseMakeDepfileStrict`, `validateGraphForTreeshake`, and `computeTreeshakePlan` have zero universal soundness theorems. In `initializer_cache_admission_proofs.lean`, 5 of 11 local theorems (`escape_roundtrip_controls`, `zero_sha_rejected`, `c_ident_safety_witnesses`, `symgraph_key_separates_nm_bytes_and_archive_order`, `stub_key_separates_tool_bytes_flags_target_env`) are omitted from `#print axioms`.
  2. **Lightweight shortcut-audit bypass (CX5)**: In `initializer_cache_fixtures.py:129–134`, a single-line block comment `/- ok -/ theorem t : False := by sorry` sets `in_block_comment = False` and executes `continue`, skipping the entire code remainder on that line; `FORBIDDEN_PROOF_TOKENS` also omits `axiom` and `unsafe`. Verified in CX5: a synthetic patch containing `/- ok -/ ... sorry`, `axiom customAx : False`, and `unsafe def bad` produced `shortcut_hits = []`.
  3. **Untouched legacy caches (must not be conflated with repaired scope)**: `NativeOpt.compileNativeCachedBatch` (32-hex truncated key, unvalidated `.o`, no `cc1`/wrapper resolution), `NativeOpt.appleFwCacheShellLines` (24-hex hash, `clang --version | head -n 1`, no header/receipt checks), and `WasmCache.compileObjectsFast` remain outside this repair tranche.
- **Unresolved compiled questions (UNRUN under Lean 4.35)**:
  - Whether `rfl` proofs invoking `String.splitOn` / `String.replace` (`validateSymGraphV3Pure_rejects_empty`, `validateSymGraphV3Pure_rejects_header_only`, `parse_make_depfile_strict_witnesses`, and the multi-line TSV witnesses in `initializer_cache_admission_proofs.lean`) reduce definitionally in Lean 4.35 kernel without tactic adjustment.
  - Whether `String.ofList_toList`, `String.toList_ofList`, `beq_false_of_ne`, `bne_iff_ne`, and the 14-branch `split at h; rename_i ...` in `validateStubReceiptPure_sound` elaborate cleanly under Lean 4.35.
- **Promotion blocker**: **Partial** — kernel elaboration is a hard blocker for compiled promotion; universal `validateSymGraphV3Lines_sound` and fixed `audit_patch` comment/token scanning are recommended hardening before promotion.
- **Smallest acceptance case**: Compile `WasmCache.lean` + `initializer_cache_admission_proofs.lean` under Lean 4.35 with `#print axioms` covering all local and exported theorems; add a universal `validateSymGraphV3Lines_sound` theorem; strip `/- ... -/` inline spans (with nesting depth) and add `axiom`/`unsafe` to `audit_patch`.

---

## Classification Summary

| Category | Items |
|---|---|
| **CONFIRMED patch source defects** | Findings 1 (native target/arch bypass, Android `x86` `-I` inversion, NDK wrapper blind spot, unsanitized native env), 2 (Lean 4.35 cross-prefix conflation, live/dead duplicate init hijack, ELF `u`/`v` misclassification, lexicographic reordering & Apple/Lean parity), 5 (`symgraph/3` multi-archive same-tag bypass, unchecked `nm_args`/`archives` in receipt, ambient `LC_ALL`), 6 (`parseMakeDepfileStrict` colon/escaping/`-MP`/empty-headers), 7 (non-reproducible staged `.c` publish race, missing native compile locks, missing caller `/dev/shm` guards), 8a (no universal `validateSymGraphV3Lines_sound`, 5 omitted `#print axioms` subjects). |
| **CONFIRMED committed fixture/driver defects** | Findings 3 (`--run-differential` guaranteed self-failure on `01`/`02`/`07`, false-pass alphabetical order in `03`/`04`, missing `LC_ALL=C`, Apple-AWK-only coverage), 4 (`--cli-build-dir` unbound to observed CLI receipt, global `~/.cache/lakeport/runtime-cache` pollution, missing non-publication assertions), 8b (`audit_patch` single-line `/- ... -/` bypass & missing `axiom`/`unsafe`). |
| **UNRESOLVED compiled/runtime questions** | Lean 4.35 kernel typechecking and `rfl` reduction over `String.splitOn`/`String.replace` (Finding 8); real `llvm-nm`/`emcc`/`leanc`/`cc` behavior on full archives and LTO bitcode; actual Wasm, Linux, Android, and macOS/iOS enabled-vs-disabled runtime equivalence; managed-SDK Setup tests 1–6. |
| **DELIBERATE trust boundaries** | SHA-256 cryptographic collision resistance (explicit assumption, never proved); unsigned local receipts (tamper-detecting against drift/corruption, not hostile same-UID rewrites); OS, filesystem, C compiler/linker, `nm`, and dynamic-library (`libLLVM.so`, Python) semantics; `-MD` header-shadowing limitation; opaque C/FFI constructors, initializer-only side effects, and link-discovered unscanned-library edges (empirically gated against `LAKEPORT_NO_INIT_TREESHAKE=1`); Linux `mawk` checks are NOT macOS/Mach-O acceptance; untouched `compileObjectsFast`/`compileNativeCachedBatch`/`appleFwCacheShellLines`. |

---

## API, Lock, and Resource Preservation Audit

- **Public API signatures preserved (zero caller edits required)**: `WasmCache.loadCachedArchiveSymGraph`, `WasmCache.scanPathsWithNm`, `WasmCache.computeTreeshakePlan`, `WasmCache.buildWasmInitTreeshake`, `NativeOpt.buildNativeInitTreeshake`, `NativeOpt.appleFwCacheShellLines`, `NativeOpt.appleInitTreeshakeShellLines`.
- **Disable switch preserved**: `LAKEPORT_NO_INIT_TREESHAKE=1` disables pruning in Wasm (`WasmCache.lean:2860,2966`), native ELF (`NativeOpt.lean:224`), and Apple shell (`NativeOpt.lean:395`).
- **Batch settlement preserved**: `WasmCache.runBatchSettled`, `WasmCache.compileObjectsFast`, and `NativeOpt.compileNativeCachedBatch` are untouched by the patch.
- **Fallback boundary**: Callers (`WebBuild.lean:641–643`, `DesktopPackager.lean:1282–1283`, `ApkPackager.lean:631–632`) fall back to unpruned link (`#[]`) on `.error`, which avoids linking a corrupt stub, though `DesktopPackager`/`ApkPackager` discard the error string silently rather than logging it.
- **Lock & `/dev/shm` gaps**: See Finding 7 (missing `Toolchain.withCompileLocks` around native `cc`, missing `Toolchain.assertNotDevShm` on caller-supplied `cacheDir`/`workDir`/`tmpDir`/`cacheDirOverride?`).

---

## Lightweight Checks Executed vs. Explicitly UNRUN Gates

### Executed in This Review (Lightweight Only — Zero Compilers / Zero Full-Archive `nm`)

- `sha256sum` + `wc -l` on `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-repair-20261123/initializer-cache-lean-repair.patch`: **VERIFIED** (`a41d96a655d582987979816a7078b73a57fb85f51ade34a8dd79a26daf6be574`, `3,710` lines).
- Disk-backed scratch reconstruction (`patch -p1 --dry-run` + `patch -p1` in `/home/ubuntu/.cache/lakeport/tasks/initializer-cache-review-20261123/reconstructed`, cleaned after review): **PASS**.
- `python3 -m unittest discover -s packages/lakeport-cli/tests -p 'test_initializer_*.py' -v`: **13/13 PASS** (non-compiler unit harness only).
- Independent counterexample reproductions (`mawk 1.3.4` + Python, disk-backed scratch, cleaned after review):
  - **CX1**: Extracted `treeshake.awk` emitted `initialize_Std_Live` calls inside `runtime_initialize_DeadMod` and `meta_initialize_DeadMod`.
  - **CX2**: Extracted `treeshake.awk` emitted `initialize_Shared` `lp_ts_noop` stub despite live `LiveMod.o` defining `initialize_Shared`.
  - **CX3**: Extracted `treeshake.awk` pruned both `initialize_Provider` (`u` misclassified as undef) and `initialize_RealWeakDef` (`v` misclassified as def).
  - **CX4**: Extracted `treeshake.awk` on Scenario 01 pruned `initialize_Std_Dead`, confirming `pruned_stdout != unpruned_stdout` under `trace_matches`.
  - **CX5**: `initializer_cache_fixtures.py` `audit_patch` loop returned `shortcut_hits = []` on `/- ok -/ ... sorry`, `axiom`, and `unsafe`.
  - **CX6**: `initializer_cache_postbuild.build_objects()` accepted a stale build directory whose `WasmCache.c`/`.olean` mismatched live `WasmCache.lean`.

### Explicitly UNRUN Gates (All Compiler, Kernel, and Runtime Gates Remain UNRUN)

1. **UNRUN**: Combined CLI build (`packages/lakeport-cli/build.sh`) with patched `WasmCache.lean` + `NativeOpt.lean`.
2. **UNRUN**: Lean 4.35 kernel typechecking and `#print axioms` verification of `WasmCache.lean` and `packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean`.
3. **UNRUN**: Compilation, linking, and execution of `packages/lakeport-cli/tests/initializer_cache_runtime_test.lean`.
4. **UNRUN**: Execution of the 7-scenario synthetic C differential corpus (`initializer_cache_fixtures.py --run-differential`).
5. **UNRUN**: Post-build wave (`run_initializer_cache_wave.sh --mode full-wave` / `initializer_cache_postbuild.py`) against an observed v2 CLI receipt.
6. **UNRUN**: Actual production Wasm (`emcc`/`wasm-ld`) enabled-vs-`LAKEPORT_NO_INIT_TREESHAKE=1` differential runtime equivalence.
7. **UNRUN**: Actual production Linux native and Android ABI enabled-vs-`LAKEPORT_NO_INIT_TREESHAKE=1` differential runtime equivalence.
8. **UNRUN**: macOS / iOS Mach-O `nm` + BSD `awk` + `clang`/`swiftc` acceptance on a macOS host.
9. **UNRUN**: Isolated managed-SDK Setup tests 1–6 and final scheduling/admission promotion gates.

## Parent disposition and semantic-oracle qualification

The parent integrated this historical-recipe review as `85f829a1` and delivered
its cases to the existing combined CLI owner without restarting that task or
inspecting its active checkout. The review is bound to patch `a41d96a6`, not to
any later candidate assembled by that owner. Each finding must be reconciled
against the actual candidate before promotion; source-only findings do not
establish a compiled failure on a different revision.

Finding 3 needs an explicit qualification: a differential test that detects an
observable initializer effect being removed is a safety failure for supported
semantics. It cannot become an optimization PASS merely by relabeling the
observed divergence as expected. A fixture that claims its dead code has no
observable effect should not insert a stdout effect there; pruning can instead
be checked through retained symbols or artifact size. Genuine side-effect,
initializer-phase, ordering, reentrancy and failure-short-circuit canaries must
retain exact observable behavior, or the optimizer must decline that rewrite
and use the reference path. Boundary demonstrations may document unsupported
inputs but do not count as semantic-equivalence acceptance.

The promotion gates remain the compiled definitions, actual header/tool/cache
IO negatives, observed CLI and retained build-artifact binding, and real enabled
versus disabled Linux/Wasm execution. No code or fixture was weakened by this
review integration.

### Parent lexical-check follow-up

The parent repaired the source-lint part of Finding 8 without changing Lean/C
sources or the active compiler checkout. The checker now reconstructs complete
patched Lean files before scanning, preserving comment state across unchanged
context and hunks. It handles nested comments, ordinary/raw string literals,
characters and interpolation expressions; `axiom`, `unsafe` and direct `sorryAx`
use are included in the token list. Exact file ownership replaces accidental
filename-prefix permission. Symlinked sources, traversal, renames/copies and
unsupported quoted filename syntax are refused rather than silently omitted.
This scoped recipe tool does not restrict application project filenames.

Seven direct source/ownership counterexamples are actually admitted by the
previous checker in controlled tests and rejected after repair. All 24 current
initializer harness/post-build fixture groups pass; the historical recipe still
passes its lexical/applicability check. The new result includes an explicit
supplementary-lint scope: it is not Lean parsing, macro elaboration, or kernel
admission. The remaining proof-coverage, cache/planner, IO and compiled findings
are unchanged and remain open.
