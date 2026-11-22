# M3 fixed-graph sufficient-certificate memo refinement

Status: implementation and kernel proof for a private fixed-graph demand session;
App integration and independent review remain pending. This implements report40's
parent disposition, R1 with sufficient certificates. It does not implement the
broader historical dynamic invalidation/publication milestone.

## Implemented behavior and proof

`packages/lakeport-memo/LakeportMemo/Evaluator.lean` contains the actual recursive
value/body/node interpreter. Entries are typed sigma association-list records:
full typed handle, typed closed Term value, ordered repeated footprint, exact
logical cost and sufficient depth. There are no retained ReadM programs or
continuations in entries. Sources and failed/incomplete results are never inserted.
The cache belongs to one fixed g/R session; no graph change/rebase is admitted.

`Certificate.lean` defines the concrete erased Res projection and external Cert:
for every footprint-disjoint stack and sufficient depth/budget, reference valAt
returns the stored value, empty root direct trace, exact repeated footprint and
budget minus stored cost. CacheValid only mentions this reference certificate
and derived-node admission; it does not mention the optimized interpreter.
Lookup checks full typed key equality with dependent equality transport. A hit
requires footprint disjointness, sufficient depth and sufficient logical budget.
Any failed guard replays ordinary reference recursion. Hits retain reference
logical charges and decrement budget by the entire cached subevaluation cost.

`Refinement.value_correct` is universally quantified over fixed g/R, depth,
arbitrary stack, typed handle, budget and valid starting cache. It proves:

- Exact Res equality to valAt, including faults, exhaustion, direct trace,
  ordered repeated footprint and remainder (stronger than just erased equality).
- CacheValid for every returned cache, including fault/exhaustion returns.
- On success, construction of the external Cert with cost budget minus remainder
  and the evaluator's compositionally computed sufficient depth.

`body_correct` and `node_correct` supply the recursive proof. Body read depth is
max(child need, continuation need); node depth is body need plus one. The stored
need is not the caller's depth. `Footprint.success_disjoint`, proved by induction
on actual Ev derivations, establishes that a successful node body excludes its
own active root. `Composition.node_cert` uses this to transport the body to
h::newStack. Source need/cost are zero; each demanded read and node entry costs
one. No minimum-depth threshold is claimed.

`value_erased` and `value_sound` connect the actual interpreter to existing
reference semantics. `removal_same_result` proves arbitrary cache removal changes
no logical result. `Targets.targets_correct` proves exact ordered multi-target
fold equality and validity, threading the exact remainder and stopping at the
first fault/exhaustion. This fold adds no free-tree read charge of its own.

The callback assumptions in the generic body/node lemmas are discharged by the
actual recursive value_correct induction. There is no abstract ReferenceKernel
record substituted for implementation and no project admission or proof escape.

## Concrete acceptance evidence

Run `python3 packages/lakeport-memo/scripts/check.py` from the project. It invokes
only the pinned stock Lean 4.35 executable, serially, without downloads or shared
cache writes. Fresh artifacts and logs live under a unique task-local
`evidence/attempt-*` directory. `evidence/check-result.json` exists only after all
checks and mutants pass in the current attempt; failure removes the prior status.
The receipt binds sources, artifacts, toolchain binary/version, frozen upstream
source/artifact manifests, exact theorem inventory and runtime fixtures.

Before imports, all frozen signal source/artifact checksums were verified read
only. Source manifest SHA256 is
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.
The stock executable SHA256 is
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.
Upstream and task sources are rechecked before recording success.

The exact ordered 24-theorem axiom audit admits only the actually observed
standard propext, Classical.choice and Quot.sound closures. Four parser canaries
reject truncation, extra declarations, reordered declarations and an altered
axiom. The checker also rejects source theorem-inventory drift and prohibited
proof/execution escapes. See the current receipt and its attempt's `axioms.txt`
for each declaration's exact closure rather than inferring a uniform closure.

The 19 independent executable Bool oracles are frozen in
`examples/signal-memo/expected.md` and `Fixtures.lean`. They cover chain seeded
stacks [B]/[C] and exact cycle identity/prefix, pure-node two-read budget4 versus
budget3, depth rejection, compositional depth3 at caller depth10, actual B reuse,
late and nested fault/exhaustion retention followed by a hit, real GraphExamples
diamond/conditional/handle-list, stale generation and wrong output beside live
cached identity, uncached sources, and work change after removal. The diamond
has one actual cache hit while preserving its repeated expanded footprint.
These execute with Lean `--run`; they are complementary executable evidence,
not native/Wasm conformance or a replacement for the universal proof. The mutual
well-founded interpreter did not reduce through decide's kernel computation in
these concrete oracle attempts; no native_decide was introduced to work around it.

Actual source mutants target root-only and direct-prefix-only footprint guards,
omitted depth guard, omitted full key equality, a logically free hit, discarded
faulting-child cache, discarded exhausting-child cache, and discarded enclosing
successful-prefix cache. Guard/key/budget mutants must fail their named theorem;
retention mutants must fail the independent named runtime oracle. Import/setup
failure is not accepted as a kill. Exact edits and diagnostics are retained under
the attempt's `mutants/`, with dispositions in `mutants.json`.

An initial faulting-child cache-discard mutant survived the original 17 runtime
oracles: those tested a completed sibling before later fault, not success inside
a child that subsequently faults. This was a coverage gap, not evidence that
cache retention followed from semantic equality. The original surviving runtime
log is preserved under the earlier attempt. Before rerunning that original
mutant, the independent nested fixture was frozen: A reads B, B computes N then
faults; N must survive and hit afterward. A separate nested exhaustion fixture
was added. The current attempt tests both original child retention and the
distinct enclosing-prefix mutant. Initial diamond/list handwritten remainders
were also corrected by independent charge recount, recorded in expected.md.

## Scope and remaining gates

The proved result is for immutable g/R and valid private caches. Flat footprints
still incur linear scans/appends and duplicate metadata. Only named actual body
savings are demonstrated; there is no asymptotic speed, wall-clock or run-once
claim. No cache-size policy is implemented. Arbitrary-removal correctness does
not itself prove a bounded eviction implementation.

No App, renderer, session or context package was changed. No reverse edges,
dirty states, retained direct-edge cache metadata, graph delta projection,
transaction rebase/publication, typed fault caching, codecs, native/Wasm runtime
or HMR integration is delivered here. Earlier successful cache entries may
survive a failed private demand; this authorizes no App transaction publication.
Compiler/runtime and Lean --run execution remain trusted boundaries. Independent
review, target conformance, full M3 dynamic runtime and G-F/G-P remain open.
