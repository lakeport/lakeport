# Additive bounded signal-cache retention

Status: implementation and kernel proof for bounded retained logical cache data,
under the adopted R1 resource contract. Independent review, App integration,
platform conformance and actual memory/cost claims remain separate gates. This
follows report40's final parent disposition after independent reviews44/46.
Accepted memo/rebase sources, fixtures, checkers, umbrella, Lake configuration
and both receipts are unchanged.

## Concrete admission and measurement

`BoundedWeight.lean` defines exact structural units, not heap or encoded bytes.
A Nat weighs 1+Nat.log2 n; Int uses natAbs. String payload uses UTF8 byte length;
bytes use list length. DataCode charges its constructor, both recursive children
where present, and named IDs by numeric magnitude. RawHandle charges its record,
all six numeric fields, and recursive output code. Every Term constructor is
charged, including nested payloads, handle data and named constructor ID/tag.
Repeated footprint occurrences are charged separately, including list structure.
Entry weight is two units (entry record plus containing cache cons), key handle,
value Term, complete footprint and cost/need magnitudes. Empty cache has weight0;
aggregate cache weight sums retained entry weights.

Constructor-first budgeted code/handle/Term/footprint/entry checks return unspent
measurement budget or rejection. Bytes and footprint lengths also have bounded
structural checks; they do not compute an entire large list length before
rejecting. Theorems prove exact agreement with mathematical charge/weight,
positive entry weight, and footprint-length domination. The defining program
short-circuits structural descent through Option continuations. Scalar log2 and
UTF8-size primitive complexity, deep-code traversal cost and compiled performance
are explicitly unproved. No bound on heap bytes, sharing, peak allocation,
evaluator stack, result traces or serialized bytes follows.

`BoundedData.lean` contains executable `Limits`, `fits`, `eraseKey`, `takePrefix`,
`admit` and `clamp`. Limits separately bound entry count, each repeated footprint
length, each value Term's structural payload, and aggregate retained weight.
Admission first checks the new entry and positive entry capacity. If oversized,
it returns the ENTIRE old cache, including old same-key entries, unchanged.
Otherwise it removes every matching full raw handle, prepends the new entry,
and keeps the longest fitting prefix of the remainder. It stops at the first
nonfit; it does not skip a heavy old entry to keep a later light entry. Full raw
key equality includes output code, generation, every epoch, owner and index.
Hits preserve order.

`BoundedPolicy.lean` proves executable fit/metric agreement; membership and
rejection; new-head lookup and full-key erasure; count/footprint/payload/weight
bounds; uniqueness and conditional CacheValid preservation. The actual prefix
is a prefix, has the bounds, and has maximal length among fitting prefixes with
the same count/weight allowances. Room conditions imply no eviction. No ordering
or semantic normalization of duplicate typed entries is silently introduced.

`clamp L C` is foldr admit [], total on arbitrary lists. Its output is bounded,
unique and a subset of supplied entries; already bounded unique input is fixed
exactly. Semantic CacheValid is preserved only when supplied for the input.
Clamp is not a decoder or semantic validator. Since oversized insertion preserves
old data, raw bvalue bounds require a bounded starting cache; callers can use
clamp as the boundary and supply CacheValid separately. The implementation does
not claim arbitrary unbounded input becomes bounded merely by one rejected insert.

## Actual recursive evaluators and general proofs

`BoundedEvaluator.lean` defines actual `pvalue insert g R depth stack handle budget
cache`. It reuses accepted callback-parametric body/node evaluation; its one
successful-derived insertion site calls insert. Sources, failed entries and
exhausted entries are not admitted. Hits still retain exact logical reference
charges, stack guards and sufficient-depth guards. Eviction occurs during the
recursive evaluation, including inside ordered target demands.

`pvalue_correct` proves full ValueCorrect with the generic conservative-membership
premise for insertion: returned members are either the candidate or old members.
The candidate's actual reference-only certificate is constructed by the accepted
body/node induction. Concrete `bvalue L` instantiates pvalue with admit and
DISCHARGES the premise using admit_member. This is an actual recursive evaluator
proof, not a law-field kernel shell or equality to an unused model wrapper.

`body_preserves`, `node_preserves` and `pvalue_preserves` prove unconditional
all-result cache-invariant preservation from the starting invariant and the
concrete insertion preservation theorem. Their concrete corollaries establish
Within and KeysUnique on every recursive return, including faults/exhaustion.
Successful nested cache entries survive later failures when the concrete limits
retain them. Full reference Res equality preserves fault identity, outOfFuel,
direct evidence, ordered repeated footprint and exact remainder.

`BoundedTargetData.lean` and `BoundedTargets.lean` implement/prove actual ordered
ptargets/btargets, threading exact remainder and stopping on first fault or
exhaustion. They prove full referenceTargets equality, CacheValid, Within and
KeysUnique; targets were not omitted as an easier subtask. Accepted rebase is a
sublist, so bounds and uniqueness survive it. General rebase_bvalue_exact and
rebase_btargets_exact combine accepted certificate transfer with the actual
bounded evaluator refinement, for exact same ds and exact same R.

Executable policy/evaluator modules are separate from proof modules so policy
mutants can compile and then be challenged by independent behavior oracles.
This separation does not remove any proof obligation from the baseline checker.

## Current evidence and failure handling

Run `python3 packages/lakeport-memo/scripts/check-bounded.py`. It verifies both
accepted receipt hashes, every bound source/artifact, the frozen signal manifests
and the actual stock Lean4.35 executable BEFORE imports, then copies verified
accepted artifacts into a new task-local import directory. It compiles serially
with one job; no downloads or shared-cache writes occur. Sources and immutable
accepted bindings are checked again before publication.

Pins: accepted fixed-graph receipt
`831a3f50b4ebdba405daea8c2ade53d86a7338420e7f0b6ccc43f730380bdd10`;
accepted rebase receipt
`830ce1a0060b77f5d6df5e5f7ac3fdfeef9e3e3f24c611e7f47e9025030ff4f0`;
frozen signals source manifest
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`;
Lean binary
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.

The separate `evidence/bounded/check-result.json` appears only after the complete
current attempt passes. Each successful attempt also retains receipt.json;
failed attempts retain failure.json/logs. No old success is promoted. The receipt
binds all new sources/artifacts, accepted receipts and actual toolchain, exact
ordered axiom inventory, oracle inventory, mutation edits/diffs/hashes and results.

There are 55 new theorem audits and eight executable audits. Every per-name
closure is matched exactly: only observed standard propext/Quot.sound, with
Classical.choice inherited by actual refinement corollaries. checkBytes has no
axioms. There are no project admissions, sorry/native decision/BV axioms,
unsafe/partial/implemented_by escapes. Four parser canaries reject truncation,
extras, reordered declarations and altered axioms; a fifth rejects corrupted
binding bytes.

The initial whole campaign `attempt-dhvky005` failed closed: its admission-fault
mutant also replaced EXISTING cycle faults, hence failed seeded_c_cycle before
the intended rejection oracle. It is preserved as a failed campaign, not counted
as an intended kill. The mutant was narrowed to successful admission rejection;
the actual implementation was unchanged. The next whole campaign
`attempt-k7vjex7a` passed. The final campaign additionally records exact baseline
and mutant source diffs, plus the broad-to-success-only historical diff, and
preserves each successful attempt receipt separately. The final completed current
attempt is `evidence/bounded/attempt-pl2x8_4q`:55 theorem audits,8 executable
audits,31 oracle groups,20 intended mutant kills and5 checker canaries all pass.

## Independent acceptance and mutation adequacy

`examples/signal-memo/bounded-expected.md` froze intended values, traces, weights,
logical remainders and actual body/hit counts before source mutation.
`BoundedFixtures.lean` runs31 oracle groups: adequate-limit versions of all19
accepted fixed-graph oracles, plus bounded policy/metric groups and review44's
three independent ordered-target observations.

The key recursion discriminator uses X pure7, Y reading a distinct pure7 Z,
ordered [X,Y,X]. Capacity1 gives footprint [X,Y,Z,X], cost5/remainder15 at
budget20, FOUR bodies and ZERO hits; adequate capacity gives three bodies/one
hit. Thus an unbounded execution followed by final trimming fails the oracle.
Weights are independently recounted: key handle16, nat7 payload4, singleton
footprint18, pure entry42; unit entry39; 20-ASCII-byte string entry59. At limit98,
inserting42 into [59,39] stops at the first old nonfit and keeps only the new42,
even though later39 would fit remaining56. Exact limits and minus/plus-one,
all four zero limits with valid data, oversized same-key preservation,
inflated-need replacement/front movement, full-key siblings and duplicate repair,
nested fault/exhaustion retention, clamp identity and malformed lists,
Nat/Int/UTF8/bytes/nested code/handle-field weights, and evict-rebase-refill are
also checked. These are Lean --run executions, not platform conformance.

Twenty real source mutants compile their actual executable modules and fail the
intended independent assertion: final trimming, always-empty, no erase, weak key,
in-place replacement, oversized wipe, reject-after-erasure, successful admission
rejection fabricated as fault, keep oldest, greedy skip, count off-by-one,
count-only/overaccepting fits, omitted payload/footprint limits, omitted
payload/footprint/magnitude weights, character-count instead of UTF8 weight,
omitted bytes weight, and clamp without deduplication. Count-only admission and
always-true overaccepting fits are the SAME concrete mutation here: the count
guard remains while all other limits are ignored, so they are explicitly
combined. Build/import/setup errors are not accepted as kills. The final receipt
contains each exact source diff and named runtime diagnostic.

## Remaining boundaries

This bounds retained logical cache data only. It adds no App publication,
transaction rebase adapter, reverse edges, dirty-state policy, early cutoff,
locality/run-once/asymptotic claim or platform codec. A future App adapter must
stage actual graph/cache together and preserve rollback; registry/schema changes
still require dropping or revalidating cache rather than trusting numeric epochs.
Full footprint scans/comparisons, scalar primitives, compiler/runtime behavior,
actual allocation/peak memory and native/Wasm whole-Res conformance remain gates.
Full M3, independent acceptance of this increment, App integration and G-F/G-P
remain open.
