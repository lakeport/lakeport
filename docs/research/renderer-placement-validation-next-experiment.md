# Next renderer placement-validation experiment

Research checkpoint: audit source `98a7d9b5`, 2026-11-23. This is a proposed
experiment after the queued stack repair, not an implemented optimization.
It extends [Track A2](15-compiler-runtime-wasm-performance.md) using the later
[221-module measured acceptance](../implementation/renderer-indexed-base-diff-replay-and-sdk-acceptance.md).
Compiled Lean remains authoritative; application APIs and host operation
semantics remain the compatibility boundary.

## Evidence that selects the next problem

`Diff/FastPlacement.lean:validatePlacement` checks place-only operations, executes
`runBatch base ops`, then checks the exact target skeleton. The active wrapper is
`Diff/Placement.lean:placeWithFallbackWith`; rejected candidates use
`placeReference`. `Operations.lean:runOp` handles a move by recursive `detach`,
cycle and parent checks, then recursive insertion at a **post-detach** index.
`CompleteDiff.lean:emit` invokes that placement path after base construction.
The indexed base-diff optimization therefore does not remove repeated forest
traversals from move-heavy validation.

The parent re-read all 44 retained native/Wasm comparison rows and recomputed
their upper medians from the ten raw samples in each row, checking each
`ops_eq=true` field. No compiler or runtime was launched. The derived receipt is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/placement-validator-research-derived.json`;
it binds the unchanged `gate4-results.json` by SHA-256. Those shared-host
diagnostics motivate a phase experiment; they do not measure the validator's
individual share, prove asymptotic bounds, or establish frame latency.

## Preferred first candidate: prove the planner's reorder case

Investigate a specialization for valid forests where every node retains its
parent, including the virtual root. Keep the currently executed planner and its
post-detach index convention. Prove the planner's existing prefix/suffix, LIS and
Fenwick calculations produce a `runBatch`-equivalent placement batch for that
case, then avoid replaying the full forest interpreter merely to validate it.
This is a proof-development hypothesis; no planner soundness theorem is claimed.

The executable eligibility check must certify unique IDs, the source/target ID
bijection and identical parent relations, not infer them from a typical app.
The optimized result must preserve base properties, epoch, allocation cursor
and capacity. Constructing the result from the target skeleton must look up
properties from the base; copying target properties would silently change the
current validator's behavior. The zero-move case should preserve the base
without needless reconstruction.

Required proof obligations include exact first lookup, parent membership,
subtree preservation, LIS order, Fenwick prefix counts, every post-detach index,
final sibling order and reconstruction. Prove that every optimized acceptance
equals an acceptance of the **executed** original validator with the same final
state and ordered operations. On unsupported/malformed inputs or unavailable
eligibility evidence, retain the original validator and reference path. No new
refusal or host-policy change is implied by this experiment.

Mixed-parent moves remain a separate problem. Parent-map lookup alone does not
make cycle detection constant-time; walking parent chains can still be linear
in depth. Likewise, a generic indexed sequence needs an efficient, proved way
to locate an ID's current rank after edits. Rebuilding rank maps or copying a
shared array on each move could retain quadratic work. Do not claim an overall
complexity improvement from the presence of a tree, Fenwick array or index.
Measure visits and allocation as well as wall time before choosing a more
general topology data structure.

## Falsifiable acceptance sequence

1. Close the queued tail-recursive helper repair and its real Wasm regression
   first. Preserve the accepted prior source/export/SDK identities.
2. Add bounded productive and negative Lean cases: root and nested sibling
   permutations, interleaved parents, repeated moves of one ID, both end indices,
   invalid indices, missing IDs/parents, duplicate IDs, void parents, ancestor
   moves and mixed semantic/physical properties. Unsupported fast-path cases
   must still follow the prior behavior. Exact ordered-operation and final-state
   equality precede timing.
3. Prove acceptance correspondence and unchanged error/fallback behavior over
   the actual definitions, audit the exact new subjects, and replay the affected
   closure in independent kernels. Tests alone do not replace these obligations.
4. Compile matched native/Wasm builds with source/artifact receipts and inspect
   the live post-GC callgraph. Measure planner, validator, result reconstruction
   and full emitter separately. Instrumented phase timings get their own build
   identity; do not compare them directly with old uninstrumented samples.
5. Use sizes 100/500/1000/2000 and zero, one, tenth-list and near-full moves;
   include reverse, multiple fixed random seeds, nested reorder and reparenting.
   Keep fresh input construction outside timing, consume checksums and retain
   raw samples. A final statistical claim requires the existing minimum sample
   policy and controlled host conditions, not the retained ten-sample diagnostic.
6. Rebuild the affected coherent SDK and run actual Wasm/Node/browser plus native
   host conformance. Measure DOM/native publication and interactive HMR
   separately; an emitter improvement does not transfer to those costs.

## Two stack limits must stay distinct

Emscripten documents its linear-memory data stack separately from the VM-managed
call stack. Its `STACK_SIZE` setting fixes the data-stack allocation; heap growth
does not establish recursive call-stack capacity. These are primary API/setting
semantics, not evidence that the currently pinned toolchain has been upgraded.
[Emscripten stack API](https://emscripten.org/docs/api_reference/stack.h.html),
[compiler settings](https://emscripten.org/docs/tools_reference/settings_reference.html#stack-size).

The retained 10,000-sibling failure includes repeated `updatePropsIndexed`
frames, but its saved stderr tail does not identify which stack exhausted.
Keep that result as a failure under a configured 1 MiB data stack; do not
diagnose it as precisely 1 MiB of control-stack consumption. The next wave must
verify linked stack bounds, preserve complete stderr, inspect generated tail
loops and erased measures, and test allocation/reference-count teardown too.
Increasing `STACK_SIZE` alone would not establish the requested algorithm repair.

No production Lean, C, JS or host interface changes were made for this research.
No new benchmark, proof replay, browser or device acceptance is claimed.
