# Additive conservative fixed-registry cache rebase

Status: additive implementation and general proof of conservative cache rebase;
App integration, independent review and platform conformance remain separate
gates. This follows report40's new parent disposition after accepted reports42/44.
It retains R1 exact resource-result semantics and the existing Cert definition.
The historical alternate resource API called R2 is not selected.

## Operation and checked invariants

The new `Rebase.lean`, `RebaseData.lean`, `RebaseFrame.lean` and
`RebaseCache.lean` import accepted memo artifacts. No accepted source, receipt,
checker, audit, fixture, umbrella or Lake configuration was changed.

For one exact declaration universe ds and one exact CheckedRegistry R,
`agreeAt g g' h` compares both exact finite Cell lookup and authority resolution
at h.outputCode. `agreeOn` universally checks the finite list. Derived
NodeInstance/Cell equality compares the complete first-order data, including
parameter code/value and owner/generation/module metadata. Cell equality has
checked soundness and reflexivity. There is no body-closure comparison or code
identity inference from epoch numbers.

`resolve_via_own` unfolds actual resolve: output-code rejection occurs after the
shared graph/module/namespace/issued/disposed checks. The proved
`resolve_eq_all_of_eq_own` lifts own-output equality to every requested output
code. `agreeOn_sound` therefore bridges this finite executable check to the
existing all-code FrameOn; it does not introduce a competing semantic frame.

`keeps g g' e` checks agreement on e.handle.val :: e.footprint. `rawRebase`
filters each cache occurrence in order. It never executes reference evaluation
to validate an entry. Member iff, sublist and identity-rebase theorems are
checked; identity retains all metadata and duplicates, rather than merely
returning another semantically valid empty cache.

The operational proof is `runBody_success_frame`, then `runNode_success_frame`
and `valAt_success_frame`: a completed successful reference evaluation is
unchanged under footprint framing at the same stack, depth and budget, with
identical typed value, direct trace, ordered repeated footprint, remainder and
Res constructor. Body induction decreases budget; value induction decreases
depth. Successful reads supply successful children, equal typed values select
the same continuations, and append membership splits the old footprint. Existing
semantic Ev framing alone is not used as a resource-equality theorem.

`cert_rebase` applies that operational theorem pointwise to the existing Cert's
arbitrary disjoint stack and sufficient depth/budget. Logical cost, sufficient
depth and exact remainder remain unchanged. `entryValid_rebase` separately
transfers derived-node admission through root lookup agreement. `rebase_valid`
then preserves CacheValid for every retained entry. Explicit root checking means
this proof need not assume a root-membership lemma.

`ValidCache g R` is a subtype of the existing first-order Cache carrying the
external invariant as an erased proof. Its `rebase g'` returns ValidCache g' R.
It supports trusted typed Lean callers; this is not a decoder/security claim.
`rebase_value_exact` and `rebase_targets_exact` apply the accepted actual evaluator
refinement to prove exact target-graph reference results after rebase. The
callback frame hypotheses in the generic operational lemmas are discharged by
the actual smaller-depth valAt induction, not retained as evaluator law fields.

## Evidence and independent oracles

Run `python3 packages/lakeport-memo/scripts/check-rebase.py`. This is a separate
serial checker. It verifies the unchanged accepted receipt SHA256
`831a3f50b4ebdba405daea8c2ade53d86a7338420e7f0b6ccc43f730380bdd10`,
every bound accepted source/artifact, the frozen signal source/artifact manifests
and the pinned stock Lean 4.35 binary before importing anything. It copies
verified accepted .oleans into its unique task-local import directory, hashes
those copies, and compiles the four additive modules serially. It never invokes
or mutates the accepted checker/cache. Accepted bindings and new source hashes
are rechecked before status publication.

Each current attempt writes only below `evidence/rebase/attempt-*`. The separate
`evidence/rebase/check-result.json` is removed before work and appears only after
the whole current attempt passes. Failure diagnostics are retained in that
attempt's failure.json; no old status is promoted. Exact source/artifact hashes,
accepted receipt identity, toolchain, ordered theorem/axiom closure, fixture and
mutant inventories are recorded in the new receipt.

The 17 new theorem audits and two executable declaration audits have exact
per-name inventories. Most logical closures use propext alone or propext with
Quot.sound; the final actual memo/targets corollaries inherit Classical.choice
from the accepted refinement. There are no new project admissions or
unsafe/partial/implemented_by/native_decide/BV escapes. Four exact-audit canaries
reject truncation, extras, changed axioms and ordering; a fifth binding canary
rejects corrupted bytes.

Independent expected values, ordered footprints, resource remainders and actual
hit/body counts were frozen in `examples/signal-memo/rebase-expected.md` before
source mutation. Fourteen named executable oracle groups exercise identity and
unused-branch retention with genuine hits; active flag-switch trace replacement;
deep changed source and unchanged sibling; node parameter change; disposed
footprint with identical cells; graph epoch and namespace change; new generation
alongside a still-live old handle versus explicit disposal/replacement; wrong
output replacement; unrelated cells and first-match shadowing; duplicate-entry
order; failed nested and failed multi-target caches; unchanged roundtrip; exact
cost/depth boundaries and insufficient-guard replay. They also reproduce
review44's three independent ordered-target probes: repeated constant followed
by late fault, immediate first fault, and exhaustion retaining earlier success.
These run with Lean --run. They are not a Wasm/native platform conformance claim.

Nine real rawRebase predicate mutants compile the executable additive modules
then run the unchanged independent oracles: lookup-only, resolution-only,
any-not-all, root/head-only, short footprint, ignored node cells, inverted filter,
old-to-old comparison and always-empty. A kill requires the intended named
oracle failure, with no compilation/import/setup error accepted. In particular,
always-empty must fail identity/hit retention even though empty caches preserve
semantic safety. Each mutant's edited source, build and oracle logs are retained.
A root-comparison-only omission is deliberately not claimed killed: a valid
certificate already records its root in the actual footprint, so this mutation
may be redundant. New-generation tests likewise distinguish still-live unchanged
old handles from explicitly disposed/replaced ones.

## Boundary and next increment

The rebase checks the complete old transitive footprint. Changing an active
branch flag invalidates dependents; changing an untaken source retains them.
Node parameter changes invalidate parents whose footprints include that node.
This is conservative full scanning, with flat footprint/equality costs explicit;
there is no reverse-edge, delta-projection, dirty-state, early-cutoff, locality,
run-once or asymptotic performance claim.

Changing R or ds requires future drop/revalidation machinery. An equal numeric
epoch cannot authenticate changed code. A later App adapter must rebase from the
actual old graphOf to the actual candidate graphOf and stage graph/cache together;
rollback retains both old graph and old cache. No App import/write or publication
policy is introduced here. Bounded cache replacement/eviction remains the next
separate increment; accepted insertion is unchanged. Compiled Wasm whole-Res grid
comparison, native target conformance, App integration, independent review and
full M3/G-F/G-P completion remain open.
