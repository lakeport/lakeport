# Renderer Diff independent acceptance review

Reviewed frozen Layer B source on 2026-11-10. Bounded acceptance: the Lean reference model establishes general T1 for every `Compatible old new` and general T2 for accepted operations/batches. Browser, FFI, presenter, Session composition, compiled Wasm execution, and actual DOM conformance remain separate gates.

## Findings

- **Medium: mutation checker behavioral coverage mismatch.** `dropped_move` removes `rootOps`, but its behavioral fixture changes only children. That fixture survives the seeded semantic edit. The recorded rejection is a downstream proof failure, not a semantic test kill. Review adds an explicit compatible root permutation for which the exact seeded emitter returns `[]`, leaves different root order, and falsifies the `compatible_emit_correct` conclusion. Thus this is a checker coverage gap, not a flaw in the original universal theorem.
- **Low: dependency source binding is not established by the production checker alone.** It hashes Reference/Forest/Target sources and existing artifacts without rebuilding them; it also imports existing core artifacts. Review rebuilt core View/Syntax/Transition, Reference, Forest, Target, Operations, Observations and Diff serially from copied sources with only the isolated artifact directory in LEAN_PATH. All succeeded. Rebuilt artifact hashes differ from original artifacts; no byte-identity claim is made. The review demonstrates source-based checking independently of those caches.
- **Informational: failure publication.** Production checker publishes only after success, so a later failing invocation can leave an earlier success receipt in place. Its receipt contains hashes and commands but no invocation status journal. Consumers must match hashes and successful invocation output; receipt presence alone is insufficient.

## Proof adequacy

`Compatible` requires valid old/new states, equal epoch and capacity, monotone allocation frontier, unchanged parent and kind for retained IDs, and the exact contiguous fresh-ID serial list in target preorder. It contains no emitter-success or execution-equality oracle. This intentionally excludes retained-node reparenting and other targets outside the structural relation. It is inhabited: review proves compatibility of an actual nontrivial root permutation.

`compatible_emit_correct` has only that relation as its premise and concludes existence of emitted operations with both successful emission and exact successful `HState` execution. It constructively assembles removal/creation and property setters, placement invariants, child-list repair, accumulated preservation of already-fixed lists, final root repair, observation extensionality and exact state equality. The implementation has no literal `FixedMono` declaration; its corresponding preservation obligations are expressed by `fixList_preserves_exact_other_kids` and the `done` accumulator of `fixChildren_success_acc`. The theorem is stronger than conditional `emit_trace`.

T2 covers every accepted `runOp` constructor and every accepted batch, starting from valid state. Observation extensionality requires ID uniqueness and compares root order, all child lists and all properties. Source inspection and the isolated build found no added axiom or admission. The exact 42 named audit subjects match the original receipt, including their transitive axiom sets. Those sets contain only `propext`, `Classical.choice`, `Quot.sound`; individual exact sets are retained in the isolated checker receipt. Classical proof use is not an execution fallback.

## Independent execution and negative evidence

`experiments/renderer-diff-review/Cases.lean` freezes literal expected operations and explicit target constructors before execution. It checks root reorder, retained child reorder plus text change, nested new group/text allocation plus retained text change, and exact entire `HState` results by reduction. There are no admissions, downloaded tools, erased proof-dependent runtime branches, original-source edits or original-cache rebuilds. Host-state diff operates on stable NodeIds; keyed-identity production belongs to Layer A and is not established by these examples.

Three concrete negative distinctions are checked. Root omission violates exact target execution on the proved-compatible root example; echo-write introduces a setter where `propsDiff_refl` requires none; the exact mutated create branch accepts a removed historical ID where the original returns `nonFreshId`. The latter two witnesses establish actual changed behavior independently of tactic failures. Echo-write alone need not falsify exact-state T1, and reused-ID acceptance alone need not falsify validity T2; their discriminating properties are no redundant input write and monotone identity freshness respectively. The original source-seeded mutant builds still fail downstream proofs; those failures are not relabeled behavioral kills.

The copied checker completed successfully with task-local BASE/OVERLAY and output receipt. Its three false baseline propositions were rejected as false. Initial review dependency-order and compatibility-proof attempts failed; logs are retained and corrected checks pass. One Lean compilation ran at a time; subsequent checks used the shared compile lock.

## Evidence and drift

Original receipt SHA-256: `addcb917852ca5f293bab2793104214ee38198796759f647df26e0df205b7edb`.
Original checker SHA-256: `cad50a4271190961c016662603d798e9d1ad33db63f6a8a9b165e563e6886989`.
Frozen Diff: `7f631407f4cdd45604cb3eea6c3af0c71bbe40419a59609cc576e8b70f4e7892`.
Operations: `f206b1c7c0095a4160182edc0bf99a4c2841974884938095bee8cded69c9021f`.
Observations: `5b1064f958b24a5ab11b79252cf328f9ffe584783f566ac892bc430277edb6f7`.

`before.json` snapshots 147 source/artifact files before testing. `rebuild.json` binds copied sources to newly checked artifacts, `audit.log` records all 42 audits, `cases.log` records independent cases, and `source/lakeport-host/evidence/renderer-layer-b.json` is the isolated checker receipt. `review-receipt.json` records original hashes and final drift. Original frozen B sources, checker, receipt and dependency/cache artifacts did not drift. Concurrent additive `Correctness.lean` changed under its owner; it is outside the frozen reviewed import closure and was not edited by review.
