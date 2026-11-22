# Signal foundation independent review

2026-11-10. Reviewed document 24, all six signal modules, root import, Audit and checker against architecture/roadmap/counsel. **Disposition: substantive bounded model foundation; M2 interface freeze remains blocked.** No false theorem or hidden default value was found. Original package sources/receipts were not modified by this reviewer. Parent is independently repairing the checker findings below; those repairs are outside this frozen review.

## Reproduction and identity

An isolated copy under `experiments/signal-foundation-review/package` passed its complete checker using installed Lean 4.35, sequentially, without downloads or remote/host/device access. `baseline-evidence/` preserves six modules/root compilation, the 26 named reports and six rejected false claims. `source-identity.json` records all 12 original receipt hashes matching original files at review time. Subsequent parent checker edits will naturally change those identities.

Hashes bind project sources/checker/selector, not toolchain binaries, compiled artifact digests, elaborated statements, upstream executable dependencies or result files themselves. Local reproduction adds evidence beyond agreement with self-authored hashes. No native/Wasm runtime conformance follows.

Two deliberately invalid checker canaries ran only in the copy. `empty-audit-evidence/` preserves a complete successful checker run with Audit replaced by only `import LakeportSignals`, producing an empty axiom inventory. `import-failure-negative-canary.txt` preserves six REJECTED results from mutants.py with deliberately broken LEAN_PATH. The copy's Audit was restored afterwards; its `package/evidence/` still belongs to the empty-audit canary, **not** the valid baseline. Use `baseline-evidence/` for the valid reproduction.

## Findings

| Severity | Finding and minimum remedy |
|---|---|
| High: pre-freeze blocker | Registry activation/admission and recursive graph interpretation are absent. `Registry.valid` is ID uniqueness; `InstanceMatches` is existential matching only. Deliver executable admission and a concrete recursive evaluator interface before freezing M2. |
| Medium: checker | Empty Audit passes the full checker: axiom parsing checks allowed entries but not required theorem coverage. Require the exact expected set with one recognized closure report each and a removed-directive rejection canary. The real baseline does contain 26 valid reports. |
| Medium: checker | Negative fixtures accept any compiler error, including missing imports. Compile an identical-context positive control, validate intended proof diagnostics and retain errors. This defect does not make a baseline false theorem true. |
| Medium: integration | Authority validity supplies freshness/disposed membership, not sealed monotone authority, owner liveness, graph coherence or no rollback. Carry and preserve actual integration invariants in graph state/admission. |
| Low: trust inventory | Regex source scan is a small guard, not transitive execution-policy enforcement. It scans module files, uses nonnested comment stripping and excludes upstream execution inventory. Produce declaration/environment and executable dependency manifests when using receipts for activation. Current document 24 acknowledges limited trust scope. |

## Adequacy of the actual statements

`Term` is closed retained first-order syntax with structural recursive payloads. Independent `WT`/`FieldsWT` describe typing; the evidence-producing decision recurses on finite terms, not schema unfolding. `typed_iff` genuinely connects executable checking to that relation. `Witness.Tree` actually proves roundtrip and typing for a recursive datatype. Generic `UserTypeRepr` requires laws from its clients; it is not a universal derivation, byte codec or completeness theorem for arbitrary ofTerm. This is substantive evidence rather than law fields pretending to implement a datatype checker.

Typing does not imply schema validity: duplicate declarations have first-match fields? semantics, and arbitrary `Val`/nodes/registry do not require `CheckedDecls`. Activation must select one immutable checked schema environment. Empty/unknown named types have no invented inhabitant.

`resolve_ok_iff` states graph/module epoch, namespace, full issued record membership, nondisposal and expected output. Full equality includes owner/index/generation/output. Examples mutate each dimension. `TypedHandle` proves output equality alone, not issuance/liveness. `Authority.Valid` is sufficient for the actual freshness/issue theorems, but public constructors and authority rollback remain possible. Successful disposal denies reads in the resulting authority, not an old snapshot. Owner-global revocation and registry correspondence do not follow. `issue_resolves` and concrete successful reads defeat all-error interpretations.

Durability uses real schema reachability. `durableCheck_sound` proves the conservative helper implies the semantic relation. The global scan rejects unrelated handle declarations even for nat; the checked unrelated_is_durable witness proves semantic durability nevertheless. `DurableValue` accepts semantic evidence directly, avoiding a permanent helper restriction. Semantic durability alone can be vacuous for unknown names; checkpoint schema evidence and actual typed values are separate constraints. Neither serialized checkpoint correctness nor value-specific handle traversal is proved.

`ReadM` permits transient continuations while retained nodes contain no closures. `Snapshot` is a fixed pure partial typed function. `Run`, run_exact and replay_runs characterize replay success in both directions. Unavailable reads return explicit errors without a partial trace or default. Repeated dynamic list reads, empty success, stale failure and unavailable empty/unknown codes have compiled witnesses. Frame theorems require equal actual typed values at successful source observations; induction propagates agreement through value-dependent continuations. They establish conditional unread-branch independence, not arbitrary snapshot equality. The branch true example is small; the general frame theorem carries the substantive property. Coherent graph snapshots remain an unproved provider obligation.

The actual 26 named reports cover handle, typing, durability, recursive witness, monad and read theorems; closures contain only reported propext, Quot.sound and Classical.choice. Anonymous executable examples compile but have no separate enumerated axiom inventory. The six negative fixtures reject **false theorem claims**, not mutated implementations of resolve/issue/replay tested against an independent oracle. They provide no implementation mutation coverage or target runtime correspondence.

## Required next interfaces

1. Executable registry lookup/admission with missing/duplicate IDs, parameter mismatch, output mismatch and malformed schema errors. Return a checked activated node linking the exact CodeSpec, parameter and output; bind registry/code version to module epoch. Supply productive success and admissible-error witnesses.
2. Retained graph mapping full issued identities to canonical root projections or activated derived nodes. State authority/owner/generation/graph/schema/output/cache coherence. Integrate canonical M1 store; derived caches must not become a second domain store. Reuse M0 identities or prove their bridge.
3. Recursive EvNode/read semantics with explicit state and errors for stale/disposed/unknown identities, missing code, cycles, resources and derived failures. Choose cycle/resource policy; exhaustion must not fabricate a value. Terminating free-tree replay does not solve graph recursion.
4. Transaction base plus staged-root reading, observation-versus-dependency-set policy, duplicate read treatment, cache/version rules, successful atomic edge replacement and failure rollback. Specify invalidation of cached failures as well as values; prove snapshot coherence from this interpreter.
5. Atomic publication, observer congruence/equality and progress assumptions separately from read determinism. Exercise recursive diamond, dynamic branch switching, disposed children, nested abort and reentrant observation; demonstrate productive graph execution and no partial failed commit. Stable named slots remain a separate roadmap requirement.
6. Checker completeness and valid negative controls, then exact runtime artifact binding when making runtime claims. Actual implementation mutations require an independent conformance oracle.

These are implementation/proof obligations, not a recommendation to add law fields asserting an evaluator works. M3 refinement, scheduler/glitch freedom, codecs/checkpoints, HMR and native/Wasm conformance remain incomplete. No gate is promoted by this review.
