# Independent Review: Initializer Semantic Repair Design & Prototype

**Status:** Independent source + pure-Python review (**NO production acceptance**).  
**Base commit reviewed:** `02b2dd3d` (worktree branch `t3/review-initializer-semantics`).  
**Scope:** Read-only audit of `docs/implementation/initializer-semantic-repair-design.md`, `combined-cli-candidate-independent-review.md`, `combined-cli-parent-admission-review.md`, `native-stub-clean-environment-preparation.md`, `packages/lakeport-cli/tests/init_semantic_repair_prototype.py`, `packages/lakeport-cli/tests/test_init_semantic_repair_prototype.py`, pinned Lean 4.35 `EmitC.lean` / `include/lean/lean.h`, actual Lakeport link lines (`WebBuild.lean`, `DesktopPackager.lean`, `ApkPackager.lean`, `WasmCache.lean`), retained 221-file closure `.c` corpus, and retained historical patches/receipts.  
**Hard boundary honored:** Pure Python + read-only source inspection only. Zero Lean/C/C++/`clang`/`emcc`/CLI compilation or execution, zero `nm`/archive binary scans, zero Wasm/Node/browser/device/remote work, zero `/dev/shm` artifacts, zero production `.lean`/CLI/Setup edits, and zero inspection of the concurrent heavy renderer lane.

---

## Executive Verdict

**NOT READY FOR PRODUCTION ACCEPTANCE.**  
While parent commits `8ac81e5a` (terminal runtime-bootstrap emission) and `02b2dd3d` (private zero-initialized isolated guard check) fixed two concrete defects in the v1/v2 prototype, independent adversarial challenge uncovered **P0 soundness gaps across all five technical layers** plus a **P1 cache-thrashing / key-namespace collision** with `native-compiler-clean-env.patch`:

1. **P0 — C Recognizer Bypass (`parser/2` → tightened to `parser/3`)**: The regex-based extractor accepted arbitrary `#define` macro hijacks, arbitrary `#include`s, C23 `[[gnu::constructor]]`, bare `asm(...)`, `_Pragma(...)`, backslash-newline line splices, TU-defined functions shadowing Lean runtime primitives, duplicate `_init_*` helper overwrites, and function-scoped decoy guards.
2. **P0 — Helper Value Purity & Ownership (`parser/2` → tightened to `parser/3`)**: `lean_ctor_set` checked only local-variable membership (allowing in-place mutation of aliased globals/rodata); `lean_*_once` ignored the `g_once` cell argument (allowing pruned dead objects to drop mutations to app-owned `lean_once_cell_t` cells); uninitialized locals, out-of-bounds `lean_alloc_ctor`/`lean_ctor_set` slots, and panicking unboxed `lean_mk_empty_array_with_capacity(0)` (`lean.h:1066`) were all accepted as pure.
3. **P0 — Archive Extraction & Provider Selection (`vd-nfie/1` → tightened to `vd-nfie/2`)**: Global strong-over-weak resolution diverged from actual left-to-right archive extraction in `ld`/`lld`/`wasm-ld`/`ld64`, where an earlier `Weak` member satisfies `U sym` before a later `Strong` member is ever visited — causing the planner to prune the actually-extracted `Weak` member while marking an unextracted `Strong` member live. Also found a `GROUP_RANK` tie (`"closure": 1` vs `"fw": 1`), missing `COMMON` (`C`), `weak_undef` (`w`) resolution-flipping when pruning an init-reachable member, `--whole-archive`, and LTO bitcode (`WebBuild.lean:659`).
4. **P0 — Artifact Bridge & Receipt Binding (`vd-nfie/1` → tightened to `vd-nfie/2`)**: `ObjRecord.obj_sha256` was never verified anywhere; forged `ParsedCUnit` objects with empty hashes passed; `_cross_check_object_descriptors` only checked one-way `parsed_calls ⊆ nm_undefs` (ignoring hidden extra `initialize_*` and `lean_initialize` undefs in `nm`); duplicate `InitDesc.sym` entries were silently overwritten; and `desc_manifest_sha256` omitted `obj_sha256`, compile recipe, header digest, and `parser_version`.
5. **P0 (Spec) / P1 (Oracle & Emitter) — Unprovable v1 Lean Spec (`init-semantic-interface-v1.patch` → revised in unapplied `init-semantic-interface-v2.patch`)**: `PrunePreservesObservableTraceSpec` in v1 quantified over arbitrary `st0 : ExecState`, which is **mathematically FALSE** (counterexample: `st0 = { visited := ["I_boot"], bootstrapped := false }`). It also quantified over a single `root` instead of multi-root `roots : List String` and mapped missing `prog sym = none` to silent `ok`. Meanwhile the Python oracle injected synthetic `__rt_boot_*` callee nodes (consuming extra fuel) and the emitter silently ignored `StubEntry(guarded=False)`.
6. **P1 — Clean-Env Composition & Cache Thrashing (`native-compiler-clean-env.patch`)**: Unifying `lakeport-native-clean-env-symgraph-key/1` into `lakeport-symgraph/4` is required to avoid competing cache namespaces, AND `nativeStubEnvVarsPure` currently places per-invocation `tmpDir` into `HOME`/`TMPDIR` while hashing all of `envVars` into symgraph/stub keys — guaranteeing 0% cross-invocation cache reuse unless a stable verified-empty `cleanHome` is separated from per-invocation scratch `TMPDIR`.

Bounded pure-Python fixes for Challenges 1–5 have been implemented in `packages/lakeport-cli/tests/init_semantic_repair_prototype.py` (`lean435-init-c-parser/3`, `vd-nfie/2`) with durable before/after counterexamples and 51 passing pure-Python tests (22 prototype + 29 existing control/harness/postbuild tests), while preserving exact productivity on the 221-file retained EmitC corpus (**0 forbidden / 204 `pure_no_local` / 17 `pure_local_consts` / 2 `effectful_or_unknown`**). A corrected unapplied Lean interface draft (`init-semantic-interface-v2.patch`) is retained separately without touching historical `init-semantic-interface-v1.patch`.

---

## Prioritized Findings & Controlled Counterexamples

### Challenge 1 [P0]: Positive C Recognition vs Preprocessing, Syntax Ambiguity & Scope

**What failed in `02b2dd3d` (`lean435-init-c-parser/2`)** — reproduced in `before-controls.json`:
- **CX-1A (`#define` hijack)**: `#define lean_initialize_runtime_module() lp_evil()` above a standard initializer was ignored and classified `pure_no_local`.
- **CX-1B (arbitrary `#include`)**: `#include "evil.h"` was ignored and classified `pure_no_local`.
- **CX-1C (attribute / asm / line-splice bypasses)**: C23 `[[gnu::constructor]]`, bare `asm("nop")`, and `__attribute__\\\n((constructor))` all bypassed `_FORBIDDEN_TU_PATTERNS` and classified `pure_no_local`.
- **CX-1D (shadowed runtime primitive)**: A file-scope `static void lean_initialize_runtime_module(void) { lp_evil(); }` in the same TU classified `pure_no_local`.
- **CX-1E (duplicate `_init_*` helper overwrite)**: Two definitions of `static uint32_t _init_l_x(void)` caused the Python dict to overwrite the first effectful body with the second benign body and classify `pure_local_consts`.
- **CX-1F (non-file-scope decoy guard)**: `extern bool _G_initialized;` paired with a function-local `static bool _G_initialized = false;` satisfied the regex + 3-reference check and classified `pure_no_local`.

**Bounded fix landed (`lean435-init-c-parser/3`)**:
- Rejects backslash-newline line splices (`\\\n`, `\\\r\n`) and unterminated comments/literals up front.
- Enforces an exact whitelist (`ALLOWED_EMITC_DIRECTIVES`) matching the 10 preprocessor directives emitted by pinned Lean 4.35 `EmitC.lean:281-294` (blocking all `#define`, `#undef`, arbitrary `#include`, `#if`, `#pragma` outside the pinned diagnostic ignores).
- Unwraps exact `#ifdef __cplusplus extern "C" { ... } #endif`, masks string/char literals, computes exact brace depths, and restricts guard/global/helper/init recognition to **file scope (`depth == 0`)** only.
- Rejects C23 `[[` attributes, `_Pragma(`, bare `asm`, file-scope redefinitions of `RESERVED_RUNTIME_PRIMITIVE_FNS`, and duplicate `_init_*` or `initialize_*` definitions.
- **221-file read-only corpus verification** (`parser-v3-221-closure-scan.json`): 0 forbidden units, exact **204 `pure_no_local` / 17 `pure_local_consts` / 2 `effectful_or_unknown`** (`Lakeport.Core.Element.c` via non-fresh `lean_array_push`; `LakeportStyle.StyledView.Elements.c` via `l_Lean_mkAtom`). *Counts are productivity checks only, never proof of semantic safety.*

**Remaining P0 production obligation (cannot be solved in source-only Python)**:
- Source recognition is only sound under an **admitted compiler/header recipe** enforced by the production bridge: C-mode compilation (`-x c` / non-C++, so C++ dynamic initializers cannot exist), pinned `<lean/lean.h>` SHA-256 verified via compiler depfile (`-MMD -MF`) with zero extra included headers beyond the pinned sysroot/Lean header graph, and explicit ban on macro/plugin injection flags (`-D`, `-U`, `-include`, `-imacros`, `-fplugin`).

---

### Challenge 2 [P0]: Helper Value Purity, Alias Provenance, Once-Cells & Allocation Semantics

**What failed in `02b2dd3d` (`lean435-init-c-parser/2`)** — reproduced in `before-controls.json`:
- **CX-2A (alias-to-global `lean_ctor_set`)**: `v_1_ = l_shared; lean_ctor_set(v_1_, 0, v_2_);` passed because `lean_ctor_set` only checked `v_1_ in local_vars`, mutating a live or read-only global in place!
- **CX-2B (external `g_once` token mutation)**: `lean_obj_once(&l_dead, &g_ext_once, _init_sub)` checked only `&l_dead` and ignored `&g_ext_once`. The planner pruned `ExtOnce.o`, silently dropping initialization of an app-owned `lean_once_cell_t`.
- **CX-2C (uninitialized local variable)**: Uninitialized `lean_object* v_2_;` passed into `lean_ctor_set(v_1_, 0, v_2_)` or returned was accepted as pure.
- **CX-2D (panicking runtime call & OOB ctor)**: `lean_mk_empty_array_with_capacity` was listed in `PURE_RUNTIME_UNARY_INT_FNS`, yet pinned `include/lean/lean.h:1066` takes a **boxed `lean_object*`** and calls `lean_internal_panic_out_of_memory()` / fails `!lean_is_scalar(c)` on unboxed `0`! Similarly `lean_alloc_ctor(999, 1, 0)` (tag > `LeanMaxCtorTag = 243`, `lean.h:836`) and `lean_ctor_set(v_1_, 5, v_2_)` (slot ≥ `num_objs`) were accepted.

**Bounded fix landed (`lean435-init-c-parser/3`)**:
- Tracks per-local-variable C types, definite-initialization sets, boxed-scalar provenance, and fresh-allocation provenance (`fresh_ctors: var -> (num_objs, scalar_sz)`, `fresh_arrays`).
- `lean_ctor_set` / `lean_ctor_set_uint*` / `lean_ctor_set_float*` now require the target to be a **fresh** `lean_alloc_ctor` local with in-bounds slot/tag (`tag <= 243`, `0 <= idx < num_objs`) and initialized operands; any alias to a global or other value fails closed.
- `lean_mk_empty_array_with_capacity` moved out of unboxed-int unary fns and requires a boxed-scalar local/expression.
- `lean_*_once(&g_val, &g_once, _init_sub)` now requires `g_val` in `local_globals`, `g_once` in file-scope `static lean_once_cell_t`, propagates transitive mutated globals into `LocalEffect.local_globals`, and verifies `_init_sub` recursively.
- Local global reads inside `_init_*` helpers are restricted to file-scope `static const` globals or globals already initialized earlier in the same initializer (matching the pinned `LayoutRect` pattern in `Lakeport.Core.Component.c`).

**Explicit TCB / architecture proof obligations (cannot be hidden)**:
- Eliminating dead pure heap allocations (`lean_alloc_ctor`, `lean_box_uint32`, `lean_unsigned_to_nat`, `lean_nat_to_int`) preserves observable semantics only under an explicit **finite-allocation / no-OOM-panic** assumption (a dead allocation that would exhaust memory in the reference binary will not OOM once pruned).
- `lean_string_length(&static_const_str)` and boxed-scalar helpers rely on pinned Lean 4.35 `include/lean/lean.h` ABI invariants.

---

### Challenge 3 [P0]: Exact Archive Extraction & Symbol Ownership Across Target Linkers

**What failed in `02b2dd3d` (`vd-nfie/1`)** — reproduced in `before-controls.json`:
- **CX-3A (Earlier Weak vs later Strong across archives)**: `resolve_symbol_owners` globally preferred a later `Strong` archive member (`Std@0#3:strong.o`) over an earlier `Weak` archive member (`Std@0#2:weak.o`). In actual left-to-right static archive extraction (`ld`, `lld`, `wasm-ld`, `ld64`), when `app.o` demands `U foo`, the linker extracts `weak.o` FIRST to satisfy `foo` and never visits `strong.o`! The v1 planner pruned `weak.o` (dropping its live `foo` implementation and any coupled definitions) while marking unextracted `strong.o` live.
- **CX-3B (`closure` / `fw` rank collision)**: `GROUP_RANK` assigned `1` to BOTH `"closure"` and `"fw"`, so tie-breaking fell through to `member_name` string ordering (`a_second.o < z_first.o`) rather than link command-line order.
- **Target linker divergences observed in Lakeport CLI source**:
  - `WebBuild.lean:659`: compiles C with **`-flto`** (producing LLVM bitcode archive members where native section/symbol inspection does not apply without an LTO-aware bridge).
  - `DesktopPackager.lean:1288`: wraps only `-lInit -lleanrt` in `--start-group ... --end-group` and links unscanned native/plugin libraries (`-luv -lgmp -lc++ -lc++abi` plus `pluginLibs`).
  - `ApkPackager.lean:639`: wraps all archives in `--start-group ... --end-group`.
  - None of `COMMON` (`C`), `weak_undef` (`w`), or `--whole-archive` / `-force_load` were modeled.
- **Live weak-undef pinning hazard**: If a live object holds a weak undefined reference `w sym` to a symbol defined in an init-reachable dead archive member `D.o`, the reference link extracts `D.o` (via `initialize_D`), making `&sym != NULL`, whereas pruning `D.o` flips `&sym` to `NULL`!

**Bounded fix landed (`vd-nfie/2`)**:
- Added `SymBinding` (`STRONG | WEAK | COMMON`), `weak_undefs`, `whole_archive`, `lto_bitcode`, distinct `GROUP_RANK` (`app=0, closure=1, fw=2, Std=3, Init=4, leanrt=5`), and explicit `ObjLinkKey.link_pos`.
- `collect_symbol_providers` preserves the complete ordered provider list; `decide_init_treeshake` **refuses conservatively (`FALLBACK_REFERENCE("ambiguous_non_init_provider")`)** whenever any reachable non-init symbol has multiple archive providers (covering earlier Weak vs later Strong, Common overrides, and cross-archive duplicates rather than guessing universal linker rules).
- Treats `whole_archive=True` members as unconditional live roots; refuses `lto_bitcode=True` (`unsupported_lto_bitcode_bridge`); promotes any candidate dead member whose non-init definitions are referenced by a live object's strong OR weak undefs.

**Remaining P0 production obligation**:
- Production CLI must parse the **exact** target link invocation (archive order, `--start-group`/`--end-group`, `--whole-archive`/`-force_load`, Apple `-ObjC`/`-all_load`, LTO bitcode detection, and unscanned native/plugin archives) and fall back to reference whenever any archive outside the verified graph can satisfy/override a reachable symbol.

---

### Challenge 4 [P0]: Artifact Bridge Integrity (`source → .c → .o → .a → nm`)

**What failed in `02b2dd3d` (`vd-nfie/1`)** — reproduced in `before-controls.json`:
- **CX-4AB (Forged descriptor, unchecked `obj_sha256`, extra hidden `nm` undefs)**:
  - `ObjRecord.obj_sha256` was never read anywhere in the planner.
  - A hand-forged `ParsedCUnit` with empty `source_sha256=""` and no compile receipt was admitted and pruned.
  - `_cross_check_object_descriptors` only checked `parsed_calls ⊆ nm_undefs`; an object whose `nm` contained an unparsed `U initialize_Hidden` or `U lean_initialize` was still admitted and pruned!
  - Duplicate `InitDesc.sym` entries in a `ParsedCUnit` silently overwrote each other.
  - `desc_manifest_sha256` hashed only `parsed_unit.source_sha256`, omitting `obj_sha256`, compile recipe, pinned header digest, and `parser_version`.

**Bounded fix landed (`vd-nfie/2`)**:
- Added `CompileReceiptBinding` (`obj_sha256`, `c_sha256`, `parser_version`, `compile_recipe_sha256`, `lean_header_sha256`, `section_audit_verified`, `has_init_array`, `c_mode_verified`).
- `_cross_check_object_descriptors` now enforces:
  1. Valid 64-hex SHA-256 on `obj.obj_sha256`, `pu.source_sha256`, `compile_recipe_sha256`, `lean_header_sha256`, and exact equality with `CompileReceiptBinding`.
  2. Exact `parser_version == PARSER_VERSION`, `section_audit_verified == True`, `has_init_array == False`, `c_mode_verified == True`.
  3. No duplicate `InitDesc.sym`, exact `InitDesc.source_sha256 == pu.source_sha256`.
  4. **Bidirectional `nm` bijection**: exact 1:1 `nm_init_defs == desc_init_defs` AND (for any unit claimed pure) `nm_init_undefs ⊆ parsed_ext_init_calls` plus no unexpected `lean_initialize` in `nm_undefs`.
  5. `desc_manifest_sha256` now commits to `(oid, obj_sha256, c_sha256, compile_recipe_sha256, lean_header_sha256, parser_version)`.

**Explicit boundary of Python verification**:
- `build_verified_obj_evidence` in Python tests **verifier schema enforcement and tamper rejection ONLY**. Real cryptographic C → `.o` → `.a` member extraction + ELF/Mach-O/Wasm section audit (`.init_array`, `.ctors`, `.preinit_array`, `__mod_init_func`, Wasm `start`/init sections) + depfile header auditing MUST be implemented and executed in the compiled CLI wave.

---

### Challenge 5 [P0 Spec / P1 Oracle & Emitter]: Operational Semantics, Emitted C Fidelity & Lean Interface v2

**What failed in `02b2dd3d` and `init-semantic-interface-v1.patch` (`f43cba66...`)**:
- **CX-5A (FALSE/unprovable v1 Lean specification)**: `PrunePreservesObservableTraceSpec` in `init-semantic-interface-v1.patch` quantified over **arbitrary `st0 : ExecState`**. For a root `R -> I_boot` where `I_boot` is transitively inert with `runtimeBootstrap`, starting from unreachable state `st0 = { visited := ["I_boot"], bootstrapped := false }` causes `refProg` to skip `I_boot` (`bootstrapped = false`) while the pruned stub runs inline `.runtimeBootstrap` (`bootstrapped = true`)! The theorem as stated in v1 cannot be proved in Lean without `sorry`/`axiom`.
  - Additionally, v1 quantified over a single `root : String` (missing multi-root shared-guard partial failure sequences) and mapped `prog sym = none` to silent `(st, none)` instead of an explicit opaque event.
- **CX-5B (Oracle fuel distortion)**: Python `apply_decision_to_program` created synthetic `__rt_boot_*` callee nodes that consumed an extra recursion fuel step compared to inline steps in `InitSemanticSpec.lean`.
- **CX-5C (Emitter guard check & bypass)**: `emit_non_flattening_c_stubs` emitted `_G_lpts_*` guards even when passed `StubEntry(guarded=False)` and trusted caller-supplied `stubbed_syms` instead of `{st.sym for st in stubs}`. Moreover, existing tests only checked `apply_decision_to_program` and never parsed `dec.c_source` back into the oracle.

**Bounded fixes landed**:
- Updated `SemanticInitNode` and `apply_decision_to_program` to use exact inline `steps` matching `InitSemanticSpec.lean` (zero synthetic `__rt_boot_*` nodes).
- `emit_non_flattening_c_stubs` now raises `ValueError` on `guarded=False` and derives `defined_stubs` internally.
- Added `_parse_emitted_c_stubs_to_nodes(dec.c_source)` in `test_init_semantic_repair_prototype.py` verifying direct emitted-C-to-oracle equivalence across all 3 bootstrap boundaries (0, mid, terminal), shared-guard partial failure + repeated roots, reentrant guarded cycles, and 4-phase cross-phase initializers.
- Authored **separate unapplied** `init-semantic-interface-v2.patch` (leaving historical v1 untouched) fixing:
  - `evalInitSeqFuel` over multi-root `roots : List String` from `ExecState.empty`,
  - `TraceEvent.unknownExternal sym` for `prog sym = none`,
  - explicit inductive `SimState` invariant (`∀ s ∈ inertNeedsRtBoot, stRef.visited.contains s = true → stRef.bootstrapped = true`) with `simState_empty` and `PrunePreservesSimInvariantSpec`,
  - `SymBinding`, `ArchiveLinkMode`, `ObjLinkKey.linkPos`, `VerifiedMemberReceipt`, and `CleanEnvCacheIdentity`, with zero `sorry`/`axiom`/`native_decide`/`unsafe`/`partial`.

---

### Challenge 6 [P1]: Composition with `native-compiler-clean-env.patch` (`596a1fb3...`)

Source audit of `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/native-env-prep/native-compiler-clean-env.patch` against `docs/implementation/initializer-semantic-repair-design.md` identified four composition requirements:

1. **Unify symgraph cache-key namespace**: Do NOT ship `lakeport-native-clean-env-symgraph-key/1` alongside `lakeport-symgraph/3`. Unify directly into **`lakeport-symgraph/4`** incorporating the clean-env identity, explicit `(linkPos, tag, archiveSha256, mode)` entries, and `descManifestSha256`.
2. **Fix per-invocation `tmpDir` cache thrashing**: `nativeStubEnvVarsPure` sets `HOME`, `TMPDIR`, `TEMP`, and `TMP` to a per-invocation `tmpDir` and then hashes all of `envVars` into symgraph/stub cache keys — causing every invocation to miss cache! Similarly, `init-desc/1` proposed hashing `archiveCanonicalPath`, which is a fresh temp path on Linux `DesktopPackager.lean`.
   - **Required fix**: Use a **stable, verified-empty `cleanHome` directory** (constant key identity, e.g. `cleanHomeId = "verified-empty-home/1"`) for `HOME`/`XDG_*`, separate from per-invocation scratch `TMPDIR` (which is excluded from the cache key while `-ffile-prefix-map=<tmpDir>=/lakeport-build` and relative `cwd` keep `.o` outputs deterministic). Key archive descriptors strictly by content `(linkPos, tag, archiveSha256, mode)`, never volatile paths.
3. **Bind `init-desc/1` and `stub/3` to clean-env & toolchain identity**:
   - `init-desc/1` MUST include `cleanEnvKeyDigest`, `cModeVerified`, `leanHeaderSha256`, `compileRecipeSha256`, `sectionAuditSha256`, and `parserVersion`.
   - `stub/3` MUST include compiler driver + `cc1`/`as`/cfg identity (not merely `clang --version`), `-ffile-prefix-map`, and per-key `flock` atomic publish returning a **private `stageO` copy** to the linker (preventing concurrent cleanup/mutation races).
4. **Apple shell fallback**: On Darwin/iOS/macOS shell paths without a verified archive/section/clean-env bridge, select `fallbackReference` explicitly rather than emitting unverified stubs.

---

## Retained Evidence & Artifact Inventory (SHA-256)

### Created by This Independent Review (Owned Cache Directory)
Directory: `/home/ubuntu/.cache/lakeport/tasks/init-semantic-review-20261123/`

| Artifact | Purpose | SHA-256 |
|---|---|---|
| `before-controls.json` | Counterexamples CX-1A..5C captured against unmodified `02b2dd3d` | `3bf5863e06e8ff58f8702b523d23c0d2bebd395fe80c41f85b70fb6b255b0110` |
| `after-controls.json` | Matching CX-1A..5C controls verified against `parser/3` + `vd-nfie/2` | `97b37ee1cf0474c985414b5bc1dcf9b0abd5e88ec021f2b1314c082d53d5b07f` |
| `parser-v3-221-closure-scan.json` | Read-only 221-file EmitC corpus scan (`0` forbidden / `204` no-local / `17` local-consts / `2` unknown) | `60e39ca06d0ae18fad8b3781a1adc697e00659bbed549b5aaf257fd57091e94c` |
| `init-semantic-interface-v2.patch` | Separate unapplied Lean interface draft v2 (NOT committed in git) | `540eb25b4ffd74c7cb5093f5d816722424099e11abc35eb4ad59703015bf6a7f` |

### Historical Artifacts Verified Untouched (Read-Only)

| Historical Artifact | SHA-256 (Verified Unmodified) |
|---|---|
| `.../initializer-semantic-repair-20261123/init-semantic-interface-v1.patch` | `f43cba66283e3b235c8039e58904e638a066fd2fc56e7bf959beaa929190dc40` |
| `.../polish-orchestration-ixh7p28u/native-env-prep/native-compiler-clean-env.patch` | `596a1fb306069afec35ab1732e64f4c0011e22b48e920677e457cab84287815d` |
| `.../polish-orchestration-ixh7p28u/initializer-terminal-bootstrap-control.json` | `f23568074374e241adef555f1aa8d3167a13c439d550d79612dcda96e38fe6e0` |
| `.../polish-orchestration-ixh7p28u/initializer-private-guard-control-and-corpus.json` | `d28bbafc43f2a9c7c1e0f021f2a6cfba12912d3aac34445007854e2d8d` |

---

## Explicit Separation: Empirical vs Source-Inferred vs UNRUN

### Empirically Executed in This Pass (Pure Python / Read-Only Controls ONLY)
- Reproduced all 16 before-state bypasses (`CX-1A..5C`) against unmodified `02b2dd3d` (`before-controls.json`).
- Verified all 16 after-state rejections/fixes (`after-controls.json`) and 51/51 pure-Python unit tests (`22` prototype + `29` existing control/harness/postbuild tests) with `PYTHONDONTWRITEBYTECODE=1` and task-owned `TMPDIR`.
- Verified `parser/3` over all 221 retained EmitC `.c` files (`parser-v3-221-closure-scan.json`).
- Verified zero forbidden proof-bypass tokens (`sorry`, `axiom`, `native_decide`, `unsafe`, `partial`) in unapplied `init-semantic-interface-v2.patch` (syntactic scan only).

### Source-Inferred (Static Inspection Only)
- Lean 4.35 `EmitC.lean:281-294` directive set and `include/lean/lean.h:836,1066` ABI invariants (`LeanMaxCtorTag = 243`, `lean_mk_empty_array_with_capacity` boxed-scalar requirement).
- Link-line flags and archive grouping in `WebBuild.lean:659` (`-flto`), `DesktopPackager.lean:1288` (`--start-group -lInit -lleanrt --end-group` + native/plugin libs), `ApkPackager.lean:639`, and `native-compiler-clean-env.patch` (`nativeStubEnvVarsPure` cache-key hazard).

### Explicitly UNRUN in This Pass (Mandatory Promotion Blockers)
- **Lean 4.35 kernel compilation & `#print axioms` verification** of `InitSemanticSpec.lean` (v2) and the mechanized `PrunePreservesSimInvariantSpec` / `PrunePreservesObservableTraceSpec` proof (standard axioms only: `propext`, `Classical.choice`, `Quot.sound` — **UNRUN**).
- **Real C/C++/`clang`/`emcc`/`ar`/`nm`/`ld`/`lld`/`wasm-ld`/`ld64` execution** verifying C-mode compilation, depfile header SHA-256 auditing, ELF/Mach-O/Wasm `.init_array`/ctor section auditing, and clean-env stub emission (**UNRUN**).
- **Differential compiled runtime execution** comparing unpruned reference vs VD-NFIE pruned binaries on Scenarios `01..08`, Weak-before-Strong archive controls, and live `weak_undef` controls (**UNRUN**).
- **Production size metrics, Wasm/Node/Desktop/APK execution, and physical IME/browser/device verification** (**UNRUN**).

---

## Minimal Next Compiled Acceptance Wave (Gate Checklist)

Before admitting any production initializer pruning in `lakeport-cli`, the next compiled Lean wave should execute in this exact order:

1. **Mechanized kernel proof first**: Apply `init-semantic-interface-v2.patch` (and prove `PrunePreservesSimInvariantSpec → PrunePreservesObservableTraceSpec` over the actual Lean planner implementation) with `#print axioms` asserting only standard Lean axioms and zero `sorry`/`axiom`/`native_decide`/`unsafe`/`partial`.
2. **Unified clean-env + bridge implementation**: Integrate `native-compiler-clean-env.patch` with stable `cleanHomeId` separated from scratch `TMPDIR`, `lakeport-symgraph/4`, content-keyed `init-desc/1`, and `stub/3` (with `cc1`/`as`/cfg identity, `-ffile-prefix-map`, private `stageO` copy, C-mode + pinned `<lean/lean.h>` depfile check, and ELF/Mach-O/Wasm section audit).
3. **Adversarial compiled controls** (actual `clang`/`ld`/`wasm-ld` execution):
   - Negative controls: `#define` hijack, `[[gnu::constructor]]`, alias `lean_ctor_set`, external `lean_once_cell_t`, earlier-Weak vs later-Strong archive, live `weak_undef` to candidate pruned member, swapped `.o`/`.c`, LTO bitcode member → every single one MUST select `fallbackReference` or promote live and match exact reference stdout/stderr/exit trace.
   - Positive controls: Scenario `02` (side-effect promoted, dead inert sibling pruned), Scenario `05` (guarded dead cycle), CX-C/CX-D sibling ordering & short-circuit, shared-guard partial failure + second call, 4-phase `Init` (`meta -> runtime`), and cold/warm cache-hit determinism under clean-env.
