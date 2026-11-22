# Independent bounded-cache acceptance review

Disposition: ACCEPT for bounded retained logical cache data under R1, with no
blocking or material correctness findings. This does not close App integration,
native/compiled-Wasm whole-result conformance, heap/peak-memory accounting,
run-once/locality, or full M3/G-F/G-P gates. Review performed 2026-11-10 against
report47 and frozen producer attempt-pl2x8_4q.

## Isolation and reproduction

Read AGENTS, report40's final disposition, accepted reports42/44/45/46, report47,
all nine Bounded modules, checker, fixtures and frozen expectations. Before any
execution, snapshot.py verified and copied 312 input files, including accepted
sources/artifacts/receipts, both signal manifests and all their entries, bounded
source/artifact/current-receipt identities, and the historical failed campaign.
Exact identities are in experiments/bounded-cache-review/input-hashes.json.
Every original file was rehashed unchanged after execution. No production,
upstream, accepted artifact or producer receipt was modified. No network,
download, host, device or commit operation occurred.

Reproduce from the project root:

```
python3 experiments/bounded-cache-review/snapshot.py
python3 experiments/bounded-cache-review/snapshot/packages/lakeport-memo/scripts/check-bounded.py
python3 experiments/bounded-cache-review/verify.py
```

The fresh serial checker reproduced 55 theorem audits, eight executable audits,
31 oracle groups, 20 intended real mutant kills and five canaries. checker.log
records the result; fresh-receipt.json preserves the success before the deliberate
failure-publication probe. Compilation used one serial stream, with the pinned
stock Lean4.35 executable, no shared-cache writes. The review's two additional
probes use those same fresh imports. Initial review-only probe elaboration failed
because anonymous dependent-pair literals lacked expected types; explicit typed
bindings corrected that harness without changing expectations or production.

## Proof and concrete-policy inspection

pvalue_correct quantifies over the actual recursive pvalue at arbitrary stack,
depth, budget and valid cache. Accepted node/body correctness is instantiated
with the actual smaller-depth callback. Its result is full ValueCorrect:
reference Res equality, CacheValid and successful reference-only certificate
construction. Fault/exhaustion paths preserve child caches. bvalue_correct
concretely discharges conservative insertion membership with admit_member; no
retained evaluator-law field or unused model wrapper substitutes for recursion.
ptargets/btargets thread exact remainder and ordered evidence, stopping on the
first fault/exhaustion. The generic all-result body/node/value/target preservation
induction establishes Within and KeysUnique at every recursive return, rather
than trimming only the final result.

admit checks positive capacity and all individual limits before altering the
old list. Rejection preserves the entire old cache, including same-key entries.
Successful insertion deletes every equal full raw key, prepends the candidate,
then takes a longest fitting prefix that stops on the first nonfit. Hits preserve
order. prefix_maximal, membership, bounds, uniqueness and conditional semantic
validity concern these actual functions. clamp foldr establishes bounds and
uniqueness on arbitrary lists, retains only supplied members and is exact identity
on bounded unique input. clamp_valid correctly requires supplied CacheValid.
Rebase is an ordered sublist, preserving bounds/uniqueness; the exact-result
composition fixes the same ds and R and transfers accepted certificates.

Weights cover every DataCode/Term constructor, numeric magnitude including Int
natAbs, UTF8 bytes, bytes, every raw-handle field, repeated footprint structure,
cost and need. Constructor-first Option.bind checks short-circuit recursive
structural descent; byte/footprint checks reject without traversing the entire
list. Mathematical equivalence theorems connect executable budget checks to exact
structural sums. Scalar log2/UTF8 primitive complexity is unproved; neither these
proofs nor short-circuit source inspection establish heap bytes, peak allocation,
stack bounds or runtime complexity.

## Behavioral and mutation evidence

Frozen expectations precede mutations. The X,Y,X capacity-one discriminator
requires four bodies/zero hits against ample three/one, with the same exact
footprint/cost/remainder; it kills final-trim-only behavior. Exact boundary
weights, aggregate prefix rejection, first-nonfit stopping, oversized same-key
preservation, inflated-need replacement/front movement, four zero limits, full
keys, nested fault/exhaustion retention, clamp, rebase/refill and ordered targets
all reproduced. Numeric/UTF8/bytes/recursive-constructor measurements are explicit.

verify.py independently checked every fresh source/artifact hash and all twenty
original/mutant byte hashes and exact unified diffs. Every mutant compiled the
actual four executable modules successfully before failing its named runtime
assertion; setup/import failure is excluded. The broad historical oversize-fault
campaign remains preserved and excluded: it changed existing cycle faults and
failed seeded_c_cycle. The narrowed current mutation only fabricates faults from
successful admissions, fails zero_limits, and carries a preserved broad-to-current
diff and prior hash. No hidden surviving mutation is promoted. Combining count-only
admission with overaccepting fits is justified for this concrete mutation: fits
becomes true while the count guard remains; it is one edit/campaign, not two
independent kills.

The independent expected.md froze two further probes. All six numeric full-key
siblings survive admission in order while both exact duplicate keys disappear.
A fabricated well-typed nat99 entry survives clamp and produces an eligible nat99
hit where the reference returns nat7. This deliberately violates CacheValid and
confirms the documented trust boundary: typed data and clamp do not validate
semantic certificates. Genuine malformed-key/proof safety at an untrusted decode
boundary is not established or assumed. probes.log records both PASS.

## Trust inventory and publication failure

The exact 63-declaration ordered inventory reproduced: 19 P=[propext], 37
Q=[propext,Quot.sound], six C=[propext,Classical.choice,Quot.sound], and checkBytes
with no axioms. C applies only to pvalue_correct, bvalue_correct,
ptargets_correct, btargets_correct, rebase_bvalue_exact and rebase_btargets_exact;
choice is inherited from accepted refinement. Per-name P/Q assignment is retained
in the fresh axioms.txt and checker exact parser. There are no new project
admissions or prohibited execution escapes. Four exact-audit parser canaries and
the corrupted-byte binding canary passed.

After preserving the fresh success, verify.py corrupted only a snapshot accepted
receipt and reran the checker. It failed before Lean compilation, cleared current
bounded status and retained failure.json with bound-byte diagnostics. Originals
were again verified unchanged. verification.json and failure-publication.log bind
this probe. The failure is deliberate review evidence, not the final disposition
of the original producer receipt, which remains accepted and byte-identical.

Private successful caches surviving later faults do not authorize App transaction
publication. Registry/schema changes require future explicit revalidation/drop
machinery. This review establishes source-bound Lean/kernel and executable-oracle
evidence within those limits; platform runtime and application gates remain open.
