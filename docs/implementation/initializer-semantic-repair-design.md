# Initializer Semantic Repair — Implementable Design, Prototype Evidence & Compiled Acceptance Plan

- **Status**: Research & interface stabilization from parent `4a337e3f` — **NOT** permission to promote rejected CLI candidate `9ce1362ee2b50735ab03dff64e8be73f3eba4c7a`.
- **Authority & Boundaries**: Preserves `observable semantics before optimization`, compiled Lean Wasm as primary web route (no JS or remote execution fallback), no global ban on user `initialize`, and all six host/platform boundaries (`docs/architecture.md`, `docs/implementation-roadmap.md`, `docs/research/08-decisions-and-counsel.md`).
- **Execution Boundary**: Pure Python prototype + read-only source/C-corpus inspection ONLY. **ZERO** Lean/C/C++/`clang`/`emcc`/CLI compilations or runs, **ZERO** `nm`/archive scans, **ZERO** Wasm/Node/browser/device/remote runs, **ZERO** `/dev/shm` usage, **ZERO** uncompiled `.lean`/`.c` edits in git. Prototype results are explicitly **NOT** production CLI evidence.

Parent source follow-up: the initial C generator omitted runtime bootstrap when
its insertion boundary followed the last retained child call, although the trace
model correctly retained that step. The generator now emits this terminal step
and rejects malformed bootstrap indices. A before/after Python control confirms
zero versus one emitted call for that case. A second parent challenge found the
recognizer accepted external, exported, initially true, shared or otherwise
observed guards as removable bookkeeping. Parser version 2 now requires a private,
zero-initialized guard with only its declaration/test/set references. All 46
combined prototype/control/harness tests pass, including four added boundary and
guard-storage tests. This is generated
source evidence only, with no C/Lean/CLI execution. The control is retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/initializer-terminal-bootstrap-control.json`.
The private-guard before/after control and fresh read-only parser-v2 scan are in
the adjacent `initializer-private-guard-control-and-corpus.json`. The scan retains
the historical 221-file classification counts (204/17/2); historical parser-v1
artifacts remain unchanged. Neither classification count proves semantic safety.

---

## 1. Pinned-Code Diagnosis: Why Symbol Graphs & Flattening Fail

Independent review (`docs/implementation/combined-cli-candidate-independent-review.md`, `docs/implementation/combined-cli-parent-admission-review.md`, `review-controls.json`) plus direct inspection of pinned Lean 4.35 sources (`/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/src/lean/`) and 221 retained generated C closure files (`/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/`) establish six concrete defects that any repair must resolve simultaneously:

1. **No executed production refusal (P0)**: Candidate `WasmCache.computeTreeshakePlanStrict` (`WasmCache.lean:3051-3054`) checks only graph integrity and C identifiers, then unconditionally stubs dead initializers with `lp_ts_noop`. `initializer_cache_fixtures.py:1228-1263` hardcoded `optimization_admitted = False` from test-category metadata on Scenarios `02` (`TRACE:boundary:side_effect_only_init` dropped) and `07` (`HOOK:1 -> HOOK:0`).
2. **Real `Init` has observable IO `initialize`**: Pinned Lean 4.35 `Init/Data/Random.lean:124-126` defines `initialize IO.stdGenRef : IO.Ref StdGen ← ... IO.getRandomBytes 8 ...`. Symbol-liveness pruning silently drops this IO action whenever `IO.stdGenRef` is not directly referenced by `app`.
3. **Lexicographic reordering breaks independent siblings & first-error short-circuit (P0)**: `Lean/Compiler/LCNF/EmitC.lean:1043-1049, 1071-1080` executes imports strictly in `env.imports` order and local decls in `localDecls` order, short-circuiting on the first `lean_io_result_is_error(res)`. Candidate `WasmCache.topoSortInitTargets` (`:2754-2806`) and Apple AWK `topo_sort_targets` (`NativeOpt.lean:453-500`) break independent-sibling ties lexicographically, reversing `[Z_First, A_Second]` (CX-C) and running `A_SideEffect` before failing `Z_Fail` (CX-D).
4. **Flattening breaks shared-aggregator guard semantics (newly identified formal bug)**: In `EmitC.lean:1038-1039, 1068-1069`, `_G_<prefix>initialized = true` is set **before** invoking children. If dead guarded aggregator `D_shared` calls `[L1_fail, L2_after]` and both `D1` and `D2` call `D_shared`, then calling `D1` (fails in `L1_fail`, setting `_G_D_shared = true`) followed by `D2` must return `ok` immediately without running `L2_after`. Flattening `D1`/`D2` directly to `[L1_fail, L2_after]` bypasses `_G_D_shared` and erroneously executes `L2_after` on call 2 (and similarly re-runs unguarded callees twice).
5. **Cross-phase `meta -> runtime` edge drop & 4-phase mismatch**: In pinned `EmitC.lean:1015`, for `phases == .comptime` (`meta_initialize_M`) and any `meta import imp`, Lean emits `runtime_initialize_<imp>(builtin)` (confirmed in `Init.lean:46` `public meta import Init.Try`, plus 29+ other `Init`/`Std` `meta import`s). Candidate `WasmCache.lean:2928` and `NativeOpt.lean:623` whitelisted **only** `u == "runtime_initialize_Init"`, dropping every other `meta -> runtime` edge.
6. **Cross-planner ownership divergence (P1)**: Candidate `WasmCache.lean:2823-2831` sorts object keys lexicographically as strings (`Init@0#10:` before `Init@0#2:`) with last-wins across all tags; Apple AWK (`NativeOpt.lean:542-545`) applies first-wins for `Init` and last-wins for `Std`/`fw`/`app` (CX-E). Neither matches static-linker first-member strong-over-weak resolution.

---

## 2. Empirical Grounding on Pinned Lean 4.35 Generated C (221 Closure Files)

Running the strict prototype C recognizer (`packages/lakeport-cli/tests/init_semantic_repair_prototype.py`, `lean435-init-c-parser/1`) read-only over all `221` retained generated `.c` files in `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/c/` (`corpus-audit.json`, SHA-256 `837fe85875e13536232335d2e7aa6f053000e9458c28555fbfa50b95371b5179`) yields:

| Metric | Observed Count | Notes |
| --- | ---: | --- |
| Closure `.c` files scanned | `221` | Zero `__attribute__`, `#pragma init`, `asm`, or `.init_array` |
| Initializer functions parsed | `223` | `221` `initialize_*`, `1` `runtime_initialize_*`, `1` `meta_initialize_*` (`LakeportWeb.Wire.UInt32.c`) |
| Ordered init call edges extracted | `828` | Exact source call order preserved from `EmitC.lean` output |
| Positively verified `pure_no_local` | `204` (`91.5%`) | Guarded, optional `lean_initialize_runtime_module()`, ordered init calls only, `return ok` or `emitLegacyInitFn` self-tail-return |
| Positively verified `pure_local_consts` | `17` (`7.6%`) | Guarded, local `l_X = _init_l_X(); [lean_mark_persistent(l_X);]` where `l_X` is TU-defined (non-`extern`) and `_init_l_X` (plus transitive `lean_obj_once` callees) uses only whitelisted pure scalar/box/ctor primitives |
| Honestly classified `effectful_or_unknown` | `2` (`0.9%`) | `Lakeport.Core.Element.c` (`initialize_Lakeport_Core_Element`) and `LakeportStyle.StyledView.Elements.c` (`initialize_LakeportStyle_StyledView_Elements`): 13 levels inside `lean_obj_once`, both call external `l_Lean_mkAtom(...)`, outside the primitive C runtime whitelist -> automatically promoted to LIVE |

This confirms that **99.1% (`221/223`)** of real Lakeport closure initializers are positively recognizable by a tiny deterministic C grammar without trusting hand-authored inert flags, while the **0.9% (`2/223`)** invoking external Lean functions stay conservatively live.

---

## 3. Smallest Stable Interface & Production Decision Variants

Unapplied Lean interface draft (NOT in git, UNCOMPILED, zero `sorry`/`axiom`/`native_decide`/`unsafe`/`partial`):
`/home/ubuntu/.cache/lakeport/tasks/initializer-semantic-repair-20261123/init-semantic-interface-v1.patch` (base `4a337e3f`, SHA-256 `f43cba66283e3b235c8039e58904e638a066fd2fc56e7bf959beaa929190dc40`).

### Core Types

- **`InitPhase`**: `all` (`initialize_`), `runtime` (`runtime_initialize_`), `meta` (`meta_initialize_`), `builtin` (`builtin_initialize_`).
- **`BootstrapKind`**: `none` | `runtimeModule` (`lean_initialize_runtime_module()`) | `fullLean` (`lean_initialize()`).
- **`LocalEffect`**:
  - `pureNoLocal` — positively verified empty local body.
  - `pureLocalConsts (localGlobals : List String)` — positively verified TU-defined non-`extern` local constant writes whose `_init_*` bodies (and acyclic transitive `lean_obj_once` targets) fall strictly inside the whitelisted pure C runtime constant fragment.
  - `effectfulOrUnknown (reason : String)` — any user/builtin IO `initialize`, `fullLean` bootstrap, FFI/unknown call, external global write, unguarded body, loop/branch/function pointer, `__attribute__`/`asm`/`#pragma init`, recursive `_init_*`, or unrecognized/trailing C syntax.
- **`InitDesc`**: `(sym, phase, guardVar : Option String, bootstrap, calls : List String, localEffect, selfTailReturn : Bool, sourceSha256)`.
- **`ObjLinkKey`**: `(groupRank : Nat, archiveIdx : Nat, memberIdx : Nat, memberName : String)` with `app=0, closure/fw=1, Std=2, Init=3, leanrt=4` and numeric ordering (eliminating string-sort `"10" < "2"`).
- **`SymDef`**: `(name : String, strong : Bool)` (`strong = true` for `T`/`D`/`B`/`R`/etc., `false` for `W`/`V`).
- **`InitStep`**: `call (sym : String)` | `runtimeBootstrap` | `fullLeanBootstrap`.
- **`StubEntry`**: `(sym, guarded : Bool, steps : List InitStep, isNoop : Bool)`.

### Production Admission Result (`InitTreeshakeDecision`)

```lean
inductive FallbackReason where
  | manualDisableEnv
  | missingSemanticDescriptor
  | descriptorNmMismatch (detail : String)
  | ambiguousDuplicateInitProvider (sym : String)
  | noPrunableInertInit (detail : String)
  | unsupportedTargetBridge (target : String)

inductive RejectReason where
  | duplicateObjectKey (key : String)
  | invalidObjectTag (tag : String)
  | invalidInitCIdent (sym : String)
  | malformedSymGraph (detail : String)

inductive InitTreeshakeDecision where
  | admittedPruned (plan : AdmittedPrunedPlan)
  | fallbackReference (reason : FallbackReason)
  | rejected (reason : RejectReason)
```

**Production caller contract (`WebBuild.lean`, `DesktopPackager.lean`, `ApkPackager.lean`, `IosPackager.lean`)**:
- `admittedPruned plan` -> compile/cache verified `plan.cSource` (`lakeport-init-stub/3`), link `stubObj` before archives, record `decision_kind = "admitted_pruned"`, `reason_code`, `desc_manifest_sha256`, `promoted_effectful_objs`, `pruned_inert_objs`.
- `fallbackReference reason` -> **actual production decision selecting the compiled Lean reference (`tsObjs := #[]`)** with structured telemetry (`decision_kind = "fallback_reference"`, `reason_code`). Never emits `lp_ts_noop`, never depends on `LAKEPORT_NO_INIT_TREESHAKE=1`, never relies on test-category metadata.
- `rejected reason` -> fail closed on structural corruption/injection (`invalidInitCIdent`, duplicate keys, malformed graph); never emit C code from untrusted/corrupted symbol names.

---

## 4. Pure Operational Trace Model & Theorem Statements

Defined in `InitSemanticSpec.lean` (unapplied draft) and executed in `init_semantic_repair_prototype.py`:

- **State**: `ExecState := { visited : List String, bootstrapped : Bool, traceRev : List TraceEvent }`.
- **Events**: `TraceEvent := runtimeBootstrap | fullLeanBootstrap | effect (label : String) | diverge (sym : String)`.
- **Operational semantics (`evalInitFuel prog fuel sym st`)**:
  1. Fuel `0` records `.diverge sym` and returns error `some 0`.
  2. If `node.guarded && sym ∈ st.visited`, returns `(st, none)` immediately (idempotence & reentrancy, including after prior partial error).
  3. If `node.guarded`, inserts `sym` into `st.visited` **before** running `node.steps`.
  4. Runs `node.steps` left-to-right:
     - `.runtimeBootstrap`: if `!st.bootstrapped`, sets `bootstrapped := true` and appends `.runtimeBootstrap`; otherwise no-op.
     - `.fullLeanBootstrap`: appends `.fullLeanBootstrap`.
     - `.call c`: evaluates `c` with `fuel - 1`; on `some err`, **immediately short-circuits** returning `(st', some err)`.
  5. After all steps succeed, appends `node.localEvents` in order and returns `node.errorCode`.
- **Target Theorems (for next compiled Lean proof wave; standard axioms only)**:
  1. **Exact fallback / rejection**:
     - `applyDecision_fallback_exact : applyDecision refProg (.fallbackReference r) = refProg`
     - `applyDecision_rejected_exact : applyDecision refProg (.rejected r) = refProg`
  2. **Non-flattening trace preservation (`PrunePreservesObservableTraceSpec`)**:
     Given an admitted VD-NFIE plan where every stubbed node satisfies `SemanticallyLocallyInert` (`guarded = true`, `fullLeanBootstrap ∉ steps`, `localEvents = []`, `errorCode = none`), every live or promoted-effectful node is untouched (`none` in stub map), and every stub preserves its guard, its exact ordered non-inert direct calls, and exact-position idempotent `runtimeBootstrap` from elided transitively-inert callees:
     ```lean
     ∀ (k : Nat) (root : String) (st0 : ExecState),
       let refOut := evalInitFuel refProg k root st0
       noDiverge refOut.1.traceRev →
       let prunedOut := evalInitFuel (applyDecision refProg (.admittedPruned plan)) k root st0
       prunedOut.1.traceRev = refOut.1.traceRev ∧
       prunedOut.1.bootstrapped = refOut.1.bootstrapped ∧
       prunedOut.2 = refOut.2
     ```
     *Proof strategy*: Strong induction on `k` with simulation invariant `SimState stRef stPruned`: `stPruned.traceRev = stRef.traceRev`, `stPruned.bootstrapped = stRef.bootstrapped`, and `∀ s, ¬ isTransitivelyInert s → (s ∈ stPruned.visited ↔ s ∈ stRef.visited)`. For any `transitivelyInert` callee `c`, a helper lemma shows `evalInitFuel refProg k c st` always returns `none` with zero `.effect`/`.fullLeanBootstrap` events and updates `bootstrapped` to `true` iff `needsRuntimeBootstrap c`, which matches the exact-position `.runtimeBootstrap` step in the caller stub.
  3. **Deterministic linker-order ownership**: `resolveSymbolOwners` is permutation-invariant over input object list order and strictly selects lowest numeric `ObjLinkKey` among `strong = true` definitions (falling back to lowest `ObjLinkKey` among `strong = false` only if no strong provider exists).
  4. **Cache key injectivity & receipt soundness**: Retain candidate `9ce1362e`'s `encodeSymGraphKeyPreimage_injective`, `encodeStubCacheKeyPreimage_injective`, `validateStubReceiptPure_sound`, and `validateSymGraphV3Lines_sound`, extended to `symgraph/4` (adding numeric `archIdx < archives.length`, `memberIdx`, and `strong` bit), `init-desc/1`, and `init-stub/3`.

---

## 5. Algorithm: Verified Descriptor-Driven Non-Flattening Inert Elimination (VD-NFIE)

1. **Validate inputs & resolve ownership**: Check unique object keys, valid tags, valid C identifiers (`rejected` on failure). Resolve symbol owners by numeric `ObjLinkKey` + strong-over-weak. If two distinct archive objects define the same initializer symbol, return `fallbackReference (.ambiguousDuplicateInitProvider sym)`.
2. **Initial non-init liveness BFS**: Seed `live` with all `app` objects and follow non-initializer `undefs` via `sym_owner`.
3. **Fixed-point descriptor verification & effectful promotion**:
   - Traverse all initializer symbols reachable from `live` (via parsed `calls` on verified objects, or raw `nm` `undefs` on live/unverified objects).
   - For any candidate dead archive object `O` reached: run the executed bridge cross-check (`!O.has_init_array`, valid `ParsedCUnit`, 1:1 bijection between `nm` defined init symbols and parsed `InitDesc`s, every parsed callee present in `O.undefs ∪ O.defs`, every `pureLocalConsts` global absent from `live_undefs`).
   - If verification fails (including `missing_semantic_descriptor`), OR the initializer is `effectfulOrUnknown`, OR `guardVar = none`: **promote `O` to `live`**, re-drain non-init BFS, and repeat until fixed point.
   - Note: `Init.Data.Random`, Scenarios `02`/`07`, external-call `_init_*` (`Lakeport.Core.Element`), and un-descriptored prebuilt archives are automatically promoted to `live` — never silently dropped.
   - If zero dead archive objects remain, return `fallbackReference` (`missingSemanticDescriptor` / `descriptorNmMismatch` / `noPrunableInertInit`).
4. **Compute `isTransitivelyInert` (GFP) in $O(|V| + |E|)$**:
   - `candidateDeadInits := verifiedDescs \ liveDefinedInits` (live-over-dead duplicate protection: an `app`-defined initializer is never stubbed).
   - Reverse BFS from all nodes outside `candidateDeadInits` marks every node that can reach a live/effectful/external initializer as `nonInert`.
   - `transitivelyInert := candidateDeadInits \ nonInert` (soundly handles guarded dead cycles like `I1 <-> I2` while keeping unguarded cycles live because step 3 rejects `guardVar = none`).
   - A second $O(|V| + |E|)$ reverse BFS over `transitivelyInert` computes `inertNeedsRuntimeBootstrap`.
5. **Emit non-flattening guarded stubs**:
   - Walk only reachable dead inert initializers starting from `live_undefs`.
   - For each non-inert dead aggregator `D`: emit `_G_lpts_D` guard + exact-position `lean_initialize_runtime_module()` (if `D` or an elided inert callee needed it before the first non-inert call) + **direct non-inert callees in exact original parsed order**.
   - **No flattening, no `topoSortInitTargets`, no `liveInitList`/`liveStdList` alphabetical injection hack.**

### Comparison vs Baseline & Rejected Candidate

| Approach | Preserves IO/FFI, Order, First-Error, Shared Guards, 4 Phases? | Complexity | Structural Pruning (221-File Simulation, `Lakeport.App` Root) |
| --- | --- | --- | --- |
| **Baseline: Conservative Symbol-Reference Closure (incl. init edges)** | **Yes** (trivial: never stubs reachable inits; equivalent to unpruned static archive link) | $O(|V| + |E|)$ | `30 / 30` init-reachable objs kept live (`0` pruned) |
| **Rejected Candidate `9ce1362e` (nm-only BFS + flattening + lex topoSort)** | **No** (drops `02`/`07`/`Init.Data.Random`, reverses CX-C/CX-D, breaks shared guard Subcase 2b, drops non-`Init` `meta -> runtime`, Apple AWK ownership divergence) | $O(|V|^2(|V|+|E|))$ (per-aggregator DFS + Kahn sort) | Prunes aggressively but unsoundly |
| **Proposed VD-NFIE (Verified Descriptors + Non-Flattening Inert Elimination)** | **Yes** (under explicit TCB below; falls back to reference when evidence is absent/invalid) | $O(|V| + |E|)$ planning + $O(\text{C bytes})$ cached parse | `4 / 30` kept live (`app`, `Identity`, promoted un-descriptored `Init`, promoted `Lakeport.Core.Element`), `26` dead inert closure modules pruned (`closure-graph-simulation.json`, `5d9bd1d9...`; object counts only, no byte claims) |

---

## 6. Bridge Verification, Source/Artifact Binding & Explicit TCB Inventory

**Never trust a hand-authored `"inert": true` flag.** The executed production bridge enforces:
1. **Direct parse or hash-bound descriptor manifest (`lakeport-init-desc/1`)**:
   - At archive/bundle creation time (or directly from on-disk `.c` files for `closure/c` and `app`), the single Lean parser parses exact `.c` bytes and emits structured `InitDesc`s (never a boolean inert bit) bound to `(parser_version, archive_sha256, member_idx, member_name, member_sha256, c_sha256, compile_receipt_sha256, has_init_array)`.
   - At link time, the planner verifies `archive_sha256` against on-disk archive bytes, verifies 1:1 `(member_idx, member_name)` bijection with `symgraph/4`, verifies `parser_version == currentParserVersion`, re-checks `has_init_array == false` (rejecting `.init_array`/`.ctors`/`__mod_init_func`), and cross-checks every `InitDesc` against `nm -g -P` defs/undefs and `live_undefs`.
   - Any missing/stale/mismatched manifest promotes that archive to LIVE (or returns `fallbackReference .missingSemanticDescriptor` / `.descriptorNmMismatch` when nothing prunable remains).

### Exact Trusted Computing Base (TCB) Inventory

| Layer | Assurance Class | Explicit Scope & Limits |
| --- | --- | --- |
| `InitSemanticSpec` trace equivalence, fail-closed `fallbackReference`, linker-order ownership, key-preimage injectivity, receipt admission | **Lean Kernel-Proved** (next compiled wave; standard axioms only) | Proves properties of the pure Lean model and validators; **does NOT** prove arbitrary C semantics or compiler correctness |
| Deterministic C recognizer (`parseGeneratedCInitUnit`), `nm`-vs-descriptor bijection, dead-store check, `.init_array` absence check, SHA-256 chain (`.c` -> `.o` -> `.a` -> `desc/1` -> `symgraph/4` -> `stub/3`) | **Executed Production Bridge** (runtime/build enforcement) | Rejects unknown C syntax, FFI calls, external stores, attributes/asm, tampering, and missing evidence; parser correctness is audited + fuzz/negative-tested, not formalized over ISO C |
| Lean 4.35 `LCNF/EmitC.lean`, C compiler/assembler (`emcc`/`clang`/`gcc`/`as`), static linkers (`wasm-ld`/`ld`/`lld`/`ld64`), Lean 4.35 C runtime (`lean_initialize_runtime_module()` idempotency & whitelisted boxing/ctor helpers), POSIX `nm`/FS | **Explicitly Trusted** | Named dependencies; never claimed verified by Lean model theorems |

---

## 7. Cross-Target Parity (Wasm, Linux, Android, Apple) & Cache Versioning

### Eliminating Divergent Apple AWK
Replace the 260-line Apple AWK script in `NativeOpt.lean:439-704` with **one shared Lean planner**:
- **Wasm (`WebBuild.lean`), Linux (`DesktopPackager.lean`), Android (`ApkPackager.lean`)**: Invoke `LakeportCli.InitTreeshake.buildInitTreeshake` directly with target `nm`, `cc`, flags, and descriptor manifests.
- **macOS / iOS (`DesktopPackager.lean:583`, `IosPackager.lean:530`)**: Delete the AWK planner. Either (a) the Lean CLI fetches Mach-O `nm` output (scanning **all** roots: `$CORE_OBJS $GEN_OBJS`, Swift objects, SPM/XCFrameworks, `libuv.a`, `libgmp.a`, normalizing Mach-O leading `_` strictly on symbol names) + descriptor manifest digests and runs the **exact same Lean VD-NFIE planner** to emit verified `init_treeshake.c`, OR (b) when the remote shell script runs without CLI-planned verified `init_treeshake.c`, it emits `fallbackReference (.unsupportedTargetBridge "apple-shell-no-planner")` and sets `TS_OBJ=""` (cleanly linking the compiled Lean reference). Zero divergent AWK logic remains.

### Compatibility, Cache Versioning & Interaction with Finding 3 (Env/Tool/Stage Follow-up)
Preserve all proven cache-identity machinery from `9ce1362e` and bump versions cleanly so stale caches cold-rebuild automatically:
- `lakeport-symgraph/3` -> **`lakeport-symgraph/4`** (`lakeport-symgraph-key/4`, `lakeport-symgraph-receipt/4`): adds numeric `(archIdx, memberIdx)` with `archIdx < archives.length` bounds enforcement (closing P2 Finding 7) and per-definition `strong` bit (`T`/`D`/`B`/`R` vs `W`/`V`).
- New **`lakeport-init-desc/1`**: content-addressed descriptor manifest keyed by `(parserVersion, archiveTag, archiveCanonicalPath, archiveSha256, sourceClosureSha256)`.
- `lakeport-init-stub/2` -> **`lakeport-init-stub/3`** (`lakeport-init-stub-key/3`): adds `plannerVersion`, `parserVersion`, and sorted `descManifestShas`. Only `admittedPruned` ever writes a stub `.o` or receipt.
- **Interaction with separate mandatory Finding 3 follow-up**: Before Gate F promotion, `stub/3` compilation MUST compose with Finding 3's env/tool/stage fixes: unset `LD_PRELOAD`, `LD_AUDIT`, `GCC_EXEC_PREFIX`, `LD_LIBRARY_PATH`, `CLANG_CONFIG_FILE`, `CFLAGS`, `CPLUS_INCLUDE_PATH`, `OBJC_INCLUDE_PATH`, `LIBRARY_PATH`, `SOURCE_DATE_EPOCH` in `NativeOpt.lean` (and `EMCC_CFLAGS`/`CPATH`/`C_INCLUDE_PATH`/`COMPILER_PATH` in `WasmCache.lean`), hash `PATH`, pass `cflags` to `-###` and capture `as`, compile with `-ffile-prefix-map=<stageDir>=.` (or relative `cwd := some stageDir`), and publish atomically under a per-key lock returning a private copy of `stageO`.
- **Linux L3 same-key note**: `DesktopPackager.lean` currently stages `libComponentEntry2Closure_linux.a` under a per-invocation `tmpDir`, producing a new canonical-path symgraph key every run; pinning a stable archive path (or keying archive identity by `(tag, archiveSha256)` with canonical path recorded in receipt metadata) fixes cache accumulation and enables real same-key tamper tests.

---

## 8. Executed Lightweight Prototype Evidence vs. Explicitly UNRUN Gates

### Executed (Pure Python Prototype Only — `PROTOTYPE_NOT_PRODUCTION_CLI`)
1. `packages/lakeport-cli/tests/init_semantic_repair_prototype.py` + `packages/lakeport-cli/tests/test_init_semantic_repair_prototype.py` (13 new prototype tests) + `test_combined_cli_candidate_review_controls.py` (5 review-control tests): **`18/18` PASS (`0.033s`)**. Covers retained `02`/`07` (both missing-desc `fallback_reference` and parsed-desc effectful promotion + dead-sibling pruning), CX-C (`Z_First` before `A_Second`), CX-D (`Z_Fail` error short-circuit before `A_SideEffect`), Subcase 2a/2b shared-guard partial failure, Scenario 05 guarded cycle vs unguarded cycle refusal, live-over-dead duplicate & ambiguous archive duplicate providers, numeric same-tag strong-over-weak ownership, 4-phase Lean 4.35 (`meta_initialize_Init -> runtime_initialize_Init_Try`, `builtin_initialize_*`, `emitLegacyInitFn` self-tail-return), `Init.Data.Random` IO promotion, pinned real closure C snippets (`LakeportHost.Renderer.Diff.c`, `LakeportWeb.Wire2.Request2.c`), negative parser/bridge rejections, and baseline comparison.
2. Read-only 221-file closure C corpus audit -> `/home/ubuntu/.cache/lakeport/tasks/initializer-semantic-repair-20261123/corpus-audit.json` (SHA-256 `837fe85875e13536232335d2e7aa6f053000e9458c28555fbfa50b95371b5179`): `221` files, `223` init fns (`204` `pure_no_local`, `17` `pure_local_consts`, `2` `effectful_or_unknown` via `l_Lean_mkAtom`).
3. Read-only 221-file structural graph simulation -> `/home/ubuntu/.cache/lakeport/tasks/initializer-semantic-repair-20261123/closure-graph-simulation.json` (SHA-256 `5d9bd1d9ccacb60a3a1c7e8141ba48cea5413da3306fce8d59efa4304a2311fd`).

### Explicitly UNRUN (Zero Claims Made)
- **UNRUN**: Any Lean 4.35, C, C++, `clang`, `emcc`, or `packages/lakeport-cli/build.sh` compilation or execution.
- **UNRUN**: Kernel checking of `init-semantic-interface-v1.patch` or full Lean proof of `PrunePreservesObservableTraceSpec`.
- **UNRUN**: Any real Wasm/Node boot, Linux/Android/macOS/iOS linking or binary execution, browser/device runs, `nm`/archive scans, or size/latency measurements.

---

## 9. Exact Next Compiled Acceptance Plan

No promotion or "optimization complete" claim is admissible until **every** gate below passes on a freshly compiled CLI binary with zero hardcoded test-category labels:

1. **Gate A — Kernel Subject & Proof Audit**:
   - Implement `LakeportCli.InitSemanticSpec` + VD-NFIE planner + `parseGeneratedCInitUnit` + `symgraph/4` + `init-desc/1` + `stub/3` (preserving parent `24ccfd1f` 24-group full-file lexical checker).
   - Kernel-check all admission, ownership, key-injectivity, and `PrunePreservesObservableTraceSpec` theorems under `#print axioms` verifying **standard axioms only** (`propext`, `Classical.choice`, `Quot.sound`), zero `sorryAx`, zero `native_decide`, zero `Lean.trustCompiler`.
2. **Gate B — Actual Production Decision Trace & Refusal Suite (Compiled Lean Planner)**:
   - Execute the compiled Lean planner (NEVER Python/AWK substitutes) against synthetic + real-C fixtures and assert actual emitted `InitTreeshakeDecision` JSON (`decision_kind`, `reason_code`, `promoted_effectful_objs`, `pruned_inert_objs`):
     - Missing descriptors -> `fallback_reference` (`missing_semantic_descriptor`), linked binary matches reference.
     - `02_initializer_only_dep_boundary` & `07_opaque_ffi_ctor_boundary` -> either `fallback_reference` or `admitted_pruned` with side-effect/FFI object in `promoted_effectful_objs`; **pruned binary stdout/exit MUST equal unpruned reference directly (`HOOK:1`, `TRACE:boundary:side_effect_only_init`)** — delete `initializer_cache_fixtures.py:1228-1263`'s hardcoded refusal branch!
     - Independent siblings (`Z_First` / `A_Second`), first-error (`Z_Fail` / `A_SideEffect`), shared-guard partial failure (Subcase 2b), guarded cycle vs unguarded cycle, live-over-dead & ambiguous archive duplicate providers, numeric same-tag ownership (`#2` vs `#10`), and 4-phase `meta -> runtime` (`Init.Try`) -> exact stdout/stderr/exit match vs `LAKEPORT_NO_INIT_TREESHAKE=1`.
3. **Gate C — Canonical Multi-Target Semantic Differential Apps (NOT Pure Counter Only)**:
   - Build and run **both** default enabled and `LAKEPORT_NO_INIT_TREESHAKE=1` reference across Wasm (Node `boot.mjs`), Linux native (`--smoke` + `--headless-png`), and (when Apple runner is scheduled) macOS/iOS using a canonical semantic app suite containing:
     1. Pure counter app (verifying productive pruning of dead inert closure/`Init`/`Std` modules with actual measured post-link byte delta, never fabricated).
     2. User `initialize` IO + FFI hook app (registering observable state/trace at startup before `main`).
     3. Independent-sibling ordered `initialize` app (`Z_First` imported before `A_Second` with observable order log).
     4. Failing `initialize` app (`Z_Fail` imported before `A_SideEffect` — verifying exact error message/exit code and that `A_SideEffect` does not execute).
     5. `Init.Data.Random` (`IO.stdGenRef`) usage / non-direct-usage check and Lean 4.35 `module` 4-phase (`runtime`/`meta`/`initialize`) app.
   - Any target lacking verified descriptor bundles (e.g., stock prebuilt `libInit.a` prior to descriptor packaging) MUST emit honest `fallback_reference` or keep that archive live — never silently drop effects.
4. **Gate D — Tamper, Env Sanitization, Reproducibility & Concurrency Controls**:
   - Verify on-disk tamper rebuilds across `symgraph/4`, `init-desc/1` (including forged `"inert": true`, altered `c_sha256`, `nm`/desc mismatch, `.init_array` injection), and `stub/3` (on a stable Linux closure archive path so Linux `L3` actually tests same-key invalidation).
   - Verify Finding 3 env-drift (`LD_PRELOAD`, `LD_AUDIT`, `GCC_EXEC_PREFIX`, `PATH`), `-g` stage-path reproducibility (`-ffile-prefix-map` / relative `cwd`), and 2-process concurrent cache-publish race (zero `.stage-*` leftovers, zero torn reads).
5. **Gate E — Final Observed CLI Receipt Binding**:
   - Invoke `node packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs` **inside** the differential test runner itself, binding every test result to the exact observed CLI binary SHA-256, `cli-build-receipt-v2.json` (extended to hash `build-objects-receipt.json`), and coherent runtime bundle / Setup bijection receipt.
