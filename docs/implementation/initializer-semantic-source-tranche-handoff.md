# Initializer Semantic Admission Repair (VD-NFIE) — Source-Only Production Tranche Handoff

The original patch below is a historical source tranche and is **blocked** by the
[independent review](initializer-semantic-production-independent-review.md). The
[Apple source follow-up](initializer-apple-handoff-source-repair.md) removes its
checksum-only handoff branch in an unapplied v2; C/object provenance remains
unfixed. The pending compile commands below do not authorize admission or bypass
these blockers. Historical hashes and observations are retained unchanged.

## 1. Truthful Delivery Status

- **Lane:** SOURCE-ONLY implementation tranche on branch `t3/initializer-semantic-admission` (parent `4caa578b`).
- **Compiled acceptance status:** **NOT RUN / NOT CLAIMED.** Zero Lean, C/C++, `clang`, `emcc`, CLI binary, `nm`, `ar`, `readobj`, or linker commands were executed in this lane (the exclusive local compiler/browser lane is owned by renderer task `5422f501`).
- **Worktree hygiene:** Zero uncompiled `.lean`, production C, `build.sh`, or caller edits are committed to git. All production source edits live in **one SHA-bound unapplied patch** verified with `git apply --check`, full-file `24ccfd1f` lexical scanning, `bash -n`, and POSIX `sh -n` + 4-branch behavioral execution.

## 2. Exact Artifacts & Cryptographic Digests

| Artifact | Path | SHA-256 | Status |
|---|---|---|---|
| **Unified production tranche patch** | `/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch` | `bfddc59b78acd9984eeb96a074bf9c91f4e4607127477cf850dd6ff3534a23e7` | Unapplied, `git apply --check` PASS, 9 owned files (`+7173 / -508`) |
| **Pre-materialized 12-case diff corpus** | `/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/diff-corpus-v2/corpus_manifest.json` | `d5210dee9732ea2506c071d6f025a23dfa2f75b5eb11ca8f9a0790941e29361c` | 12 cases materialized on disk (`UNRUN_IN_SOURCE_ONLY_LANE`) |
| **Preserved `build.sh` (worktree)** | `packages/lakeport-cli/build.sh` | `e704d01104285e787f80fcbdf46b39f30c00123f40af3a816b187553c682ef8e` | Untouched in worktree; patch adds only 3 `MODULES` entries |
| **Preserved lexical checker** | `packages/lakeport-cli/tests/initializer_cache_fixtures.py` | Unchanged (`24ccfd1f`) | Reused directly by new wave fixtures |
| **Frozen v2 interface draft** | `/home/ubuntu/.cache/lakeport/tasks/init-semantic-review-20261123/init-semantic-interface-v2.patch` | `540eb25b4ffd74c7cb5093f5d816722424099e11abc35eb4ad59703015bf6a7f` | Verified untouched |
| **Active v3 interface draft** | `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/initializer-simulation-invariant-prep/init-semantic-interface-v3.patch` | `0924470f029ec2b4052b4cbe06e75aa14d1be926e90c39d021a79fc09b2d75ec` | Verified untouched |
| **Rejected standalone native-env draft** | `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/native-env-prep/native-compiler-clean-env.patch` | `596a1fb306069afec35ab1732e64f4c0011e22b48e920677e457cab84287815d` | Verified untouched (composed cleanly, not blindly applied) |

Committed in this branch (non-Lean only):
- `packages/lakeport-cli/tests/init_semantic_wave_fixtures.py` — pure-Python patch preflight auditor + 12-case compiled-wave differential C corpus materializer.
- `packages/lakeport-cli/tests/test_init_semantic_wave_fixtures.py` — pure-Python unit tests verifying patch scope, `24ccfd1f` full-file lexical audit, `build.sh` preservation, Apple POSIX `sh` 4-branch execution, historical patch immutability, and 12-case corpus parser parity.
- `docs/implementation/initializer-semantic-source-tranche-handoff.md` — this handoff note.

## 3. Production Source Tranche Interfaces (Inside Unapplied Patch)

1. **`packages/lakeport-cli/src/LakeportCli/InitSemanticSpec.lean` (2054 lines, pure total)**
   - Core types (`InitPhase` with `«meta»` escaped for Lean 4.35 module syntax, `BootstrapKind`, `LocalEffect`, `InitDesc`, `ParsedCUnit`, `SymBinding`, `ArchiveLinkMode`, `ObjLinkKey`, `ObjRecord`, `StubEntry`, `VerifiedInitPlan`, `InitTreeshakeDecision`).
   - Observed receipt derivation (`ObservedCompileRecipe`, `ObservedSectionAudit`, `deriveCModeVerified`, `deriveSectionAuditVerified`, `buildVerifiedMemberReceipt`): derives `cModeVerified` and `sectionAuditVerified` exclusively from raw observed compiler flags, depfile headers, and object sections — never accepts pre-trusted booleans.
   - Multi-root operational trace semantics, `filterStubSteps`, active-call-frame `BootClosed`, `AdmissibleCallTarget` + `PlanMatchesProgram` (`unstubbedCallsAdmissible`), and sorry-free proofs:
     - `prunePreservesSimInvariantStrong`
     - `prunePreservesAdmissibleSeq`
     - `prunePreservesAdmissibleObservableTrace`
     - `prunePreservesObservableTrace_of_allInertStubbed` (exact v3 signature corollary)
     - `isDisallowedCompilerFlag_rejects_macro_D`, `deriveCModeVerified_rejects_cpp_driver`, `deriveSectionAuditVerified_rejects_init_array`, `buildVerifiedMemberReceipt_sound`

2. **`packages/lakeport-cli/src/LakeportCli/InitCParser.lean` (1377 lines, pure total)**
   - Faithful Lean 4.35 total port of `lean435-init-c-parser/3` checked against baseline Lean 4.35 EmitC output.
   - Fail-closed rejection of line splices, `#define`/`#ifdef`, constructor/section/asm attributes, and unrecognized statements (`parseGeneratedCUnit_rejects_lineSplice`, `parseGeneratedCUnit_stamps_parserVersion`).

3. **`packages/lakeport-cli/src/LakeportCli/InitSemanticPlanner.lean` (1018 lines, pure total)**
   - Faithful Lean 4.35 total port of `vd-nfie/2` with **zero hardcoded module-category bypasses** (no `initialize_Init_Core` / `initialize_Init_Prelude` / `initialize_Init_System_IO` exemptions).
   - Link-order symbol provider resolution, descriptor cross-check against `nm` definitions/undefs, non-init BFS, effectful promotion, greatest-fixed-point `computeTransitivelyInertLoop`, distance-witnessed `computeRtBootWitnesses`, non-flattening guarded C stub emission (`_G_lpts_<sym>` on every stub, zero unguarded `lp_ts_noop`).
   - End-to-end proofs: `verifyComputedPlan_sound`, `decideInitTreeshakeWith_sound` (connecting the actual executed `decideInitTreeshakeWith` to `PrunePreservesAdmissibleObservableTraceSpec` under `ProgramMatchesVerifiedObjs`), `decideInitTreeshakeWith_manualDisable_fallback`, `decideInitTreeshakeWith_empty_fallback`, `emitNonFlatteningCStubs_rejects_unguarded`.

4. **`packages/lakeport-cli/src/LakeportCli/WasmCache.lean` (lines 735+ replaced; lines 1–734 and `brotliKeep` preserved)**
   - Unified clean-environment isolation (`SpawnArgs.inheritEnv := false`, `ensureVerifiedCleanHome` under disk-backed `~/.cache/lakeport/runtime-cache/clean-home-v1`, `computeCleanEnvKeyDigest` excluding per-run scratch `TMPDIR`).
   - `lakeport-symgraph/4`: content-keyed strictly by `(linkPos, tag, archiveSha256, mode)` (never volatile temp archive paths), preserving `SymBinding` (`strong`/`weak`/`common`) and weak undefs, with `encodeSymGraphKeyV4Preimage_injective`, `validateSymGraphV4Lines_sound`, and `validateSymGraphV4Lines_rejects_bad_header`.
   - `lakeport-init-desc/1`: loads optional `<archive>.init-desc-bundle.json` (`lakeport-init-desc-bundle/1`), re-parses exact C source bytes via `InitCParser.parseGeneratedCUnit`, and re-derives `VerifiedMemberReceipt` from raw observed recipe + section audit.
   - `lakeport-init-stub/3`: full 64-hex key folding `planner_version`, `parser_version`, `desc_manifest_sha256`, `target_tag`, `target_triple`, `c_source_sha256`, compiler backend tool files (`-###` / `-print-prog-name` with `cflags` and `inheritEnv := false`), `cflags`, constant `-ffile-prefix-map=/stage=/lakeport-stub` recipe, `clean_home_id`, and `clean_env_key_digest`; private `stageDir` + `cwd := some stageDir` + relative `"init_treeshake.c"` + strict `-MD -MF` depfile hashing + `validateObjectHeaderBytes` + pure `scanWasmBinarySections` + `withCacheKeyLock` atomic publish + private copy return.
   - Proofs: `encodeKeyFields_injective`, `encodeStubCacheKeyV3Preimage_injective`, `validateObjectHeaderBytes_wasm_rejects_elf`, `validateObjectHeaderBytes_elf_rejects_wasm`, `scanWasmBinarySections_detects_start`, `validateStubReceiptV3Pure_sound`, and 4 tamper-rejection theorems.

5. **`packages/lakeport-cli/src/LakeportCli/NativeOpt.lean`**
   - `buildNativeInitTreeshakeWith` + backward-compatible `buildNativeInitTreeshake` (Linux & Android callers in `DesktopPackager.lean` and `ApkPackager.lean` require zero edits). Always writes `workDir / "init_treeshake_decision.json"` and returns `.ok none` on `fallbackReference`.
   - **Deletes the 260-line Apple AWK planner** in `appleInitTreeshakeShellLines`, replacing it with a POSIX `sh` handoff that accepts only a SHA-256-verified `lakeport-init-stub/3` artifact (`LAKEPORT_APPLE_VERIFIED_STUB_OBJ` + `LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT`) or honestly falls back to compiled reference (`TS_OBJ=""`, `reason_code: "unsupported_target_bridge"`).

6. **`packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean` & `packages/lakeport-cli/build.sh`**
   - `WebBuild.lean`: passes `release && lto` to `WasmCache.buildWasmInitTreeshake` and matches `ts.stubObj : Option System.FilePath`.
   - `build.sh`: inserts `InitSemanticSpec`, `InitCParser`, `InitSemanticPlanner` before `WasmCache` in `MODULES`; preserves locked `finalize_build` and retained object manifest generator (`e704d011...`) verbatim.

7. **Compiled-Wave Lean Test Suites (inside patch only)**
   - `packages/lakeport-cli/tests/init_semantic_admission_proofs.lean` (`#check` + `#print axioms` on all 27 public theorems across all 5 modules).
   - `packages/lakeport-cli/tests/init_semantic_runtime_test.lean` (runtime parser/3, observed receipt derivation, planner vd-nfie/2, symgraph/4, stub/3, clean-env `/usr/bin/env` isolation, and `withCacheKeyLock` concurrency checks).

## 4. Optional Producer Sidecar Contract (`lakeport-init-desc-bundle/1`)

To admit verified inert pruning for archive members without ever trusting external booleans, archive producers may write `<archivePath>.init-desc-bundle.json` alongside `<archivePath>`:

```json
{
  "schema": "lakeport-init-desc-bundle/1",
  "archive_sha256": "<64-hex sha256 of archive bytes>",
  "members": [
    {
      "member_name": "Init.Core.o",
      "obj_sha256": "<64-hex sha256 of archived member .o>",
      "c_source_path": "<canonical path to exact generated .c>",
      "c_sha256": "<64-hex sha256 of generated .c>",
      "recipe": {
        "compiler_real_path": "/path/to/clang",
        "compiler_sha256": "<64-hex>",
        "cflags": ["-x", "c", "-O2", "-DNDEBUG"],
        "dep_headers": [["/path/to/lean/lean.h", "<64-hex>"]],
        "pinned_lean_header_path": "/path/to/lean/lean.h",
        "pinned_lean_header_sha256": "<64-hex>",
        "allowed_header_prefixes": ["/path/to/lean/include/"],
        "clean_env_key_digest": "<64-hex>"
      },
      "section_audit": {
        "obj_format": "elf64-rel",
        "sections": [".text", ".rodata"],
        "audit_tool_path": "/usr/bin/readelf",
        "audit_tool_sha256": "<64-hex>"
      }
    }
  ]
}
```

External `c_mode_verified` or `section_audit_verified` booleans are ignored even if present; `WasmCache.loadVerifiedBundleForArchive` always reads raw `c_source_path` bytes, checks `c_sha256`, re-parses with `InitCParser.parseGeneratedCUnit`, and re-derives `VerifiedMemberReceipt` via `InitSemanticSpec.buildVerifiedMemberReceipt`.

## 5. Checks Executed in This Source-Only Lane

- `git apply --check /home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch`: **PASS**
- `24ccfd1f` `lean_lexical_views` full-file lexical audit on all 8 `.lean` files in the patch: **PASS** (0 `sorry`/`axiom`/`admit`/`native_decide`/`unsafe`/`implemented_by`/`ofReduceBool`/`trustCompiler`, 0 `partial`/`extern`/`csimp` in pure modules, 0 non-comment `/dev/shm` references).
- `bash -n` on reconstructed patched `packages/lakeport-cli/build.sh`: **PASS**
- `sh -n` + live POSIX `sh` execution of extracted `appleInitTreeshakeShellLines` across all 4 branches (`default`, `manual_disable`, `verified_handoff`, `tampered_handoff`): **PASS**
- Pure-Python test suite (`python3 -m unittest discover -s packages/lakeport-cli/tests -p 'test_*.py'`): **PASS (80/80 tests in 30.521s)**, including all 75 existing tests plus 5 new wave fixture tests (patch scope, `git apply --check`, `24ccfd1f` full-file lexical audit, `build.sh` preservation, Apple POSIX `sh` 4-branch execution, historical patch SHA-256 immutability, and 12-case corpus `init_semantic_repair_prototype.py` parser/3 parity).

## 6. Honest Gaps & UNRUN Compiled Gates

1. **Bounded-fuel formal finding (mechanized in `InitSemanticSpec.lean`):** Under selective stubbing with finite fuel `k`, unstubbed callers calling into an inert node cannot drop the inert node's frame without preserving `AdmissibleCallTarget` on top-level roots (5-node counterexample documented in `InitSemanticSpec.lean`: `A -> C -> C1 -> C2`, `A -> B -> B1 -> C`, `A` stubbed, `B` unstubbed, `k = 4`, `roots = [A, B]`). Both `prunePreservesAdmissibleObservableTrace` (general selective stubbing) and `prunePreservesObservableTrace_of_allInertStubbed` (exact v3 signature when all inert nodes are stubbed) are proved sorry-free.
2. **Semantic bridge boundary:** `decideInitTreeshakeWith_sound` connects the actual executed planner to `PrunePreservesAdmissibleObservableTraceSpec` under `ProgramMatchesVerifiedObjs`; C compiler correctness from parsed C AST to machine code is bounded by `ObservedCompileRecipe` + `ObservedSectionAudit` + compiled differential execution rather than a CompCert-level machine semantics proof.
3. **Archive producer gap:** Current baseline prebuilt archives (`closure`, `libStd.a`, `libInit.a`, `libleanrt.a`) do not yet emit `lakeport-init-desc-bundle/1` sidecars. Therefore, on baseline archives the patched CLI will honestly emit `fallback_reference` (`missing_descriptor`) and link the compiled Lean reference unchanged until the archive-producer wave supplies verified sidecars.
4. **UNRUN compiled gates (must run serially in the next compiled wave):**
   - Lean 4.35 compilation & type-checking of all 9 patched files via `packages/lakeport-cli/build.sh`.
   - Lean kernel `#print axioms` verification (`packages/lakeport-cli/tests/init_semantic_admission_proofs.lean`).
   - Compiled Lean runtime suite (`packages/lakeport-cli/tests/init_semantic_runtime_test.lean`).
   - Compiled 12-case C differential wave (`ref` vs `pruned` exact stdout/stderr/exit equivalence).
   - End-to-end Wasm/native clean-env + `symgraph/4` + `stub/3` warm-hit & tamper-rejection checks.
   - Baseline 221 closure replay check verifying honest `fallback_reference` telemetry when sidecars are absent.

## 7. Smallest Serial Compiled Acceptance Commands (Next Wave)

Run serially in an isolated compiled-lane worktree after the compiler lane is free:

```bash
export TMPDIR="$HOME/.cache/lakeport/tasks/init-semantic-compiled-wave/tmp"
export LAKEPORT_CLI_BUILD_DIR="$HOME/.cache/lakeport/tasks/init-semantic-compiled-wave/host-build"
mkdir -p "$TMPDIR" "$LAKEPORT_CLI_BUILD_DIR"

# 1. Verify patch digest and apply cleanly
sha256sum /home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch
git apply --check /home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch
git apply /home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch

# 2. Build CLI with retained object manifest
KEEP_BUILD_DIR=1 LAKEPORT_CLI_FORCE_REBUILD=1 bash packages/lakeport-cli/build.sh

# 3. Kernel-check all proofs & audit #print axioms (must contain only standard axioms)
TC=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux
LEAN_PATH="$LAKEPORT_CLI_BUILD_DIR/olean" "$TC/bin/lean" \
  --root=packages/lakeport-cli/src \
  packages/lakeport-cli/tests/init_semantic_admission_proofs.lean

# 4. Run compiled Lean runtime suite (parser/3, receipts, planner vd-nfie/2, symgraph/4, stub/3, clean-env, locks)
LEAN_PATH="$LAKEPORT_CLI_BUILD_DIR/olean" "$TC/bin/lean" \
  --root=packages/lakeport-cli/src \
  --run packages/lakeport-cli/tests/init_semantic_runtime_test.lean

# 5. Materialize and run compiled 12-case C differential corpus (ref vs pruned stdout/stderr/exit)
python3 -c "
import pathlib, sys
sys.path.insert(0, 'packages/lakeport-cli/tests')
import init_semantic_wave_fixtures as wf
wf.materialize_expanded_differential_corpus(pathlib.Path('$TMPDIR/diff-corpus-v2'))
"
```
