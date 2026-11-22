# Signal activation and recursive reference

## Cleanup stop order — supersedes reproduction instructions

Russell stopped shared-memory build/check/evidence usage after OOM kills. Cleanup only: no build, checker, product work or reviewer was run for this update. Active script defaults now use the disk-backed toolchain and explicit `/home/ubuntu/.cache/lakeport-signals-tasks` temporary directories; `/dev/shm` paths are rejected. Do not resume checks without parent coordination. Sources, accepted evidence and compiled dependencies are retained. The prior success receipts and handoff hashes describe the pre-cleanup scripts, not these unexecuted tooling edits.


Status: the complete integrated checker passed on installed stock Lean 4.35.0. This activation/reference increment is handed off for the parent-owned independent build/evidence review; that review has not run here. This is not completion of transactional M2 or the full framework.

This increment implements executable registry/node activation, an independent recursive graph reference, and a non-memo fuel evaluator with genuine refinement proofs. M1 transaction integration, memoization/M3, atomic publication, edge replacement, HMR, byte codecs and target runtime conformance remain full-framework future gates. This reference is a prerequisite for those proofs, not their substitute.

## Preservation and public interfaces

The pre-change foundation sources, checker scripts and receipts are preserved under `packages/lakeport-signals/evidence/historical/pre-reference-activation/`. Its preservation manifest verifies all 20 copied files. Earlier `historical/pre-checker-hardening/` evidence remains intact. Reports 24 and 26 describe the preceding foundation and its limits. No other package is changed by this module.

The executable interfaces live in `packages/lakeport-signals`. `Interfaces.lean` emits the public types and new theorem statements to `evidence/interfaces.txt`; source hashes identify their precise definitions.

| Module | Public interface and meaning |
|---|---|
| `Read` | Existing `ReadM`, `Snapshot`, `Run`, `replay`, `CodeSpec`, `Registry`; retained `NodeInstance` now includes `moduleEpoch`. `InstanceMatches` is explicitly historical and weaker than activation. |
| `Activation` | `CheckedRegistry ds ep`, `checkRegistry`, `checkNodeParameters`, `Activates`, `activate`, `ActivationErr`. A registry fixes one checked declaration universe and module epoch, unique code IDs and known parameter/output type references. |
| `Graph` | `Cell ds` is `.source (Option Term)` or `.node (NodeInstance ds)`; `Graph ds` retains an authority and finite full-handle-keyed cells. `Graph.lookup`, `keys`, `remaining`, `WF`. |
| `Semantics` | `Fault`, `Outcome α`, `DirectObs`, one inductive `Ev g R stack judgment`, and aliases `ValOf`, `EvNode`, `RunBody`. `ActivatedGraph` and `FrameOn` describe distinct compatibility/frame obligations. |
| `Metatheory` | Reference totality/functionality, successful stack weakening, frame, `CoherentSnapshot`, logical `coherentSnapshot`, successful `Run`/replay bridge and compatible-graph activation-fault exclusion. |
| `Fuel` | `Res α budget = done outcome direct footprint remainder bound` or `outOfFuel`; `runBody`, `runNode`, `valAt`, `evalFuel`, `evalBodyFuel`, with soundness/completeness/monotonicity theorems. |

`checkRegistry` rejects malformed declarations, duplicate code IDs and unknown references in parameter/output codes. `checkNodeParameters` checks raw parameter typing and pins the retained epoch **only**; it does not validate the code ID/signature or establish `ActivatedGraph`. `activate` checks node epoch, handle epoch, owner, generation, checked code lookup, parameter code and output code in that order. The output code comes from the typed graph handle and matching registry spec, never a separately unchecked retained copy. `Activates` independently states membership and these agreements; it is not defined as executable success.

Parameters may contain runtime handles. Those handles resolve when demanded by a body. Durable checkpoint restrictions remain a separate boundary; handle-bearing parameters require rebuilding rather than durable restoration. Activated bodies are transient `ReadM` computations, never retained graph/checkpoint data. Public proof-carrying constructors do not establish runtime sealing, owner-global revocation, unforgeability or no rollback.

## Independent reference and invariants

`Graph.WF` supplies full key uniqueness, source/node disjointness through the single cell sum, `Authority.Valid`, issued membership and graph/module/namespace coherence, and typing of available sources. Disposed issued cells may remain retained. Registry/parameter/owner/generation/output activation compatibility is separate: `ActivatedGraph` fixes the authority's module epoch and supplies an `Activates` witness for every looked-up node. Structural well-formedness alone does not exclude activation faults. Issued handles may have no cell, so even compatible well-formed graphs are not claimed free of missing-cell faults.

The reference relation consults the full identity stack, authority resolution, full-key lookup, source typing and propositional activation. It never consults the fuel evaluator, cache or snapshot. Check order is stack reentry, resolution, lookup, then source typing or activation. A source can be explicitly unavailable. A malformed source or incompatible node faults rather than fabricating a value. Domain errors represented in ordinary sum/data types remain successful typed values. `ReadM` cannot catch aborts.

Only demanded reads discover stale identities or cycles. Direct body traces contain the successful prefix and faulting read, with the unchanged root fault. Transitive footprints retain demanded handles, duplicates and the faulting handle. `FrameOn` requires both full cell lookup and authority-resolution agreement for every footprint handle. The declaration universe and registry are fixed in the theorem; this preserves code, schema and activation dependencies, while cell agreement preserves parameters and source contents. This is sufficient agreement, not a minimal dependency claim or a theorem about changing registries.

`valAt` and `evalFuel` deliberately discard node direct traces and return `direct = []`: their semantic target is `ValOf`, which has no direct-trace field. This does **not** mean there are no dependencies. Value evaluation exposes the transitive footprint. `runNode` with the graph read interpreter exposes direct reads, and `runNode_sound` connects them to `EvNode`; `runBody_sound` does the same for `RunBody`. Future per-node edge replacement must use `EvNode` direct traces, never flattened root footprints. No memo or edge collector is implemented here.

## General proofs

| Obligation | Checked declaration(s) and exact scope |
|---|---|
| Registry/parameter validation | `checkRegistry_success_iff`, `checkNodeParameters_sound`, `checkNodeParameters_complete`, `checked_lookup_sound`, `checked_lookup_unique`. |
| Activation correspondence | `activate_sound`, `activate_complete`, `activates_unique`; independent membership/agreement relation, not assumed laws. |
| Finite recursive totality | `Graph.remaining_lt`, `val_total`, `node_total`, `body_total`. Strong induction on finite remaining keys and structural `ReadM` induction construct real derivations. No `Graph.WF` premise is needed: malformed cases produce faults. |
| Functionality | `val_functional`, `node_functional`, `body_functional`: fixed graph, registry and stack determine outcome, direct trace where applicable, and footprint. Proved from derivations, independently of the evaluator. |
| Success stack weakening | `val_success_weaken`, `body_success_weaken`: successful derivations survive replacing the entry stack with any subset, including empty. No converse is claimed. |
| Frame | `ev_frame`, `val_frame`, `body_frame`, including aborts and faulting handles, under `FrameOn` and fixed registry/schema. |
| Snapshot bridge | `coherentSnapshot_iff`, `coherent_snapshot_exists`, `body_coherent_run`, `body_coherent_replay`, `body_success_only_saw`. Coherence is proved, not an oracle assumption. |
| Activation fault exclusion | `val_no_activation_fault`, `body_no_activation_fault` require `ActivatedGraph`; no invalid claim for standalone arbitrary `EvNode` data. |
| Evaluator soundness | `runBody_sound`, `runNode_sound`, `valAt_sound`, `evalFuel_sound`, `evalBodyFuel_sound`. Completed results imply the independent relation; value-level direct traces are proved empty. |
| Exact-cost/existential completeness | `ev_complete` supplies sufficient depth and an exact budget cost for every derivation, with arbitrary extra budget returned as the remainder. `evalFuel_complete` and `evalBodyFuel_complete` give public evaluator completion witnesses. |
| Done monotonicity | `runBody_more`, `runNode_more`, `valAt_more`, `evalFuel_monotone`, `evalBodyFuel_monotone`: independent depth growth and additional budget preserve outcome/traces/footprint and increase remainder by exactly the additional budget. Applies to completed successes and semantic faults. |

Cycle faults depend on entry stack. The two-node fixture yields different reentered identities at empty versus seeded stacks; even a healthy source becomes a cycle hit if placed on an arbitrary entry stack. `cycle_empty_hy`, `cycle_seeded_hy`, `healthy_source_empty` and `healthy_source_seeded_cycle` are direct inductive witnesses, independent of evaluator reduction. Later memo work must prove its applicable stack conditions before caching faults. No arbitrary fault weakening/strengthening, nested-fault cacheability or abort-reason order invariance is claimed.

`coherentSnapshot` is a noncomputable logical construction using `Classical.choice`, justified by reference totality and functionality. The successful body bridge targets this coherent snapshot. Arbitrary snapshots satisfying local body equations are not asserted equal to it, and there is no arbitrary-stack fault-side replay bridge. This construction is proof infrastructure, not the executable evaluator.

## Fuel and execution

`valAt` has independent recursion-depth and threaded-budget arguments. Both limits produce only `Res.outOfFuel`, never a semantic `Fault`. `evalFuel` sets both initially to the supplied fuel; `evalBodyFuel` likewise supplies depth to its read interpreter. Each demanded read spends one budget unit and each node entry spends one, including activation rejection. Source and identity outcomes spend zero. Pure bodies spend no fuel; the count does not bound arbitrary pure computation, wall-clock time, or another evaluator's cost. Exhaustion is neither cached nor defaulted to a value.

The implementation is non-memoizing. Repeated diamond/list reads are re-evaluated and remain repeated in footprints. Later optimization must refine this independent reference, not redefine it around a cache.

## Fixtures and mutation evidence

`GraphExamples.graph_wf` and `graph_activated` jointly witness the graph containing a chain, diamond, conditional unread stale branch, retained dynamic handle-list parameter, ordinary domain-error value and consumer, self-cycle and two-node cycle. The taken-stale and unavailable-source variants separately prove both structural and activation invariants (`falseBranch_*`, `unavailableGraph_*`). Unrelated cycles do not affect successful demanded cones. `failed_read_prefix` independently proves a direct abort trace.

`ReferenceMain.lean` passes 48 executable checks, including exact direct prefix/footprint, cyclic stack dependence, each activation rejection branch, malformed graph activation rejection, zero-cost sources, read/node/rejected-node costs and depth/budget exhaustion. Incompatible/admission fixtures are separate from compatible-graph witnesses: an activation fault is impossible under the latter invariant.

The implementation mutation harness applies 14 actual source changes in isolated copies. Its matrix distinguishes runtime failures, theorem failures and static typing rejection. The original six foundation negative fixtures remain **false-claim** checks with same-expression positive controls and exact expected `rfl` diagnostics; they are not called implementation mutations.

| Source mutation | Oracle / observed rejection |
|---|---|
| Index-only lookup | `Graph.lookup_some_key` proof rejects losing the full-key agreement. |
| Omitted generation check | `activate_sound` rejects the resulting activation relation violation. |
| Omitted node epoch check | `activate_sound` rejects the resulting activation relation violation. |
| Omitted handle epoch check | `activate_sound` rejects the resulting activation relation violation. |
| Omitted output check | Static type rejection: the required output-code equality is absent. |
| Omitted parameter-code check | Static type rejection: the required parameter-code equality is absent. |
| Missing code-ID uniqueness check | Static type rejection: a `CheckedRegistry` requires the actual uniqueness proof. |
| Missing cycle check | Executable self-cycle oracle fails. |
| Omitted faulting read in trace | Executable exact direct abort-prefix oracle fails. |
| Fuel exhaustion returned as a semantic fault | Executable zero-node-budget oracle fails. |
| Node entry does not consume fuel | Executable node/read fuel oracle fails. |
| Domain error treated as abort | Executable domain-error consumer oracle fails. |
| Eager untaken read | Executable unread-stale-branch oracle fails; this mutates the specimen body to read stale data before the conditional, not a generic evaluator branch. |
| Default value for unavailable source | Executable unavailable-source oracle fails; the mutant supplies a well-typed natural default for natural-valued sources. |

The three static rejections are not claimed as runnable mutant executions: deleting these checks loses evidence required to construct the typed result. No proof escape is inserted to make them compile. Runtime mutants use an explicitly identified derivative that removes the Fuel proof declarations while preserving executable definitions; both full-source and derivative baselines run the same corpus successfully before mutation. The reference relation and direct inductive witnesses remain unchanged. Exact edits, rejection diagnostics, failing oracle names and baseline logs are retained in `evidence/reference-mutations/`; the final integrated checker reproduced all 14 expected rejections (7 runtime, 4 named theorem, 3 static typing).

## Reproduction, trust and remaining gates

Run `cd packages/lakeport-signals && scripts/check.sh`. It uses the installed `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin` (explicit `LEAN_BIN` override only), compiles sequentially, validates the exact ordered theorem audit, runs the executable corpus and mutation oracles, and emits source/artifact/toolchain-binary hashes. It downloads nothing and changes no toolchain defaults. A rerun removes the previous success marker before work begins. The integrated run passed 82 exact theorem audits, 48 executable reference checks, 14 source-mutation oracles, 6 foundation false-claim controls and 9 checker controls/canaries. The canaries reject empty/missing/duplicate/unexpected/malformed/unapproved-axiom audits, reject broken-import negative controls, and verify failed runs clear old success markers.

The exact ordered manifest contains 82 named theorems, including all original 26. Their actual closures are recorded individually in `evidence/axioms.txt` and `evidence/axiom-manifest.json`: 2 have no axioms; 33 use only `propext`; 25 use `propext` and `Quot.sound`; 22 use those plus `Classical.choice`. No other axiom appears. These are the emitted closures, not merely the checker allowlist. No `sorry`, project axiom, `native_decide`, `unsafe`, `partial` definition or `implemented_by` is permitted in these modules.

Logical checking and executable conformance are distinct. Trust includes Lean's kernel and elaboration/tactic-to-kernel checking, the installed compiler/runtime and standard library, OS and hardware, plus eventual body compilation and FFI. The named axiom inventory is transitive for the listed declarations; the source scan is a guard, not a complete upstream execution-policy audit. Binary hashes do not prove compiler correctness. The executable fixtures use the installed Lean runner; no native/Wasm/browser/FFI conformance follows. Registry activation does not implement strict deployment receipt admission, loader isolation, checkpoints or reload.

Fable's focused design and frozen-interface reviews found no semantic blocker; both were read-only, not independent builds. Their clarifications are incorporated above: typing-only parameter checking is named accordingly, direct traces are exercised separately, snapshot/fault stack restrictions are explicit, and no-fault claims require activation compatibility. A fresh independent build/evidence review is parent-owned and has not run. No additional reviewer has started; the completed Fable reviews are not presented as fresh builds.

## Exact handoff identity

The checked source manifest is `packages/lakeport-signals/evidence/source-sha256.txt`, SHA-256 `c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`. Its entries were checked again against the handed-off files after the integrated run. `evidence/artifact-sha256.txt` binds the compiled project oleans; `evidence/toolchain-binary-sha256.txt` binds the installed Lean executable. This does not inventory every upstream runtime/library artifact.

`evidence/receipt-sha256.txt` binds the current run's receipts and mutation evidence; `evidence/handoff.json` records its digest, the source-manifest digest and this report's digest. Those two handoff files are generated after the checker and are not self-hashed or included circularly. Prior foundation `checker-hardening.json` is retained as historical evidence, not counted as a current canary run.

No new reviewer is running. The two completed Fable consultations were read-only design/interface reviews; the parent owns the fresh independent Sol build/evidence review. The module package is released for that handoff, with no further edits planned here.

Cleanup inventory: no private signal-reference `lakeport-*` paths were found in `/dev/shm` or `/home/ubuntu/shm-offload-20261110`. No deletion candidate was confirmed and no files were deleted. The shared toolchain target and its compatibility symlink remain required and protected; all other owners’ paths are left to parent coordination. Pre-cleanup source/evidence/report snapshot: `packages/lakeport-signals/evidence/historical/pre-disk-only-cleanup-1794337677894332973`.
