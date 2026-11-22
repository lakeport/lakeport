# Bounded memo integration into App

2026-11-10. Parent disposition after Fable counsel; design, not implementation or acceptance. The App acceptance prerequisite is now satisfied by [review 51](51-app-final-review.md); parent has started one serial Sol implementation. This handoff remains a design record, not an optimized-module acceptance receipt. Accepted memo boundaries are [44](44-signal-memo-review.md), [46](46-signal-rebase-review.md) and [49](49-bounded-cache-review.md). The App reference remains unchanged.

## Integration choice

Add a package above App and Memo, with no host imports. Mirror the small executable transaction/view/settle/driver definitions and prove their erasure equal to the frozen reference definitions. Do not refactor the reference around the optimized interpreter in this increment. Do not execute the reference to obtain the answer and run memoization as a side calculation.

The concrete read adapter uses `Memo.body` with `Bounded.bvalue` as its callback. `body_correct` and the bounded evaluator's correctness supply exact `Res` equality, including direct trace, repeated transitive footprint, faults, exhaustion and remaining fuel. `body_preserves`, `bvalue_within` and `bvalue_unique` supply cache invariants. This covers arbitrary `ReadM` transaction and view bodies, not just lists of targets. Observer reads retain their outer read charge. All reads share the existing fixed depth and threaded step budget.

Use a cache wrapper indexed by the current canonical state:

```text
VCache limits schema canonical:
  entries
  CacheValid (graphOf schema canonical) schema.registry entries
  Within limits entries
  KeysUnique entries

OptimizedState:
  aggregate : Aggregate plan
  cache : VCache limits schema aggregate.staged.canonical
```

The fields above are schematic, not compiled signatures. Limits and executable schema/registry remain static. No separately authoritative graph is retained. Cache entries remain closed first-order data; their erased proof predicates do not validate arbitrary imported bytes. The cache never enters a checkpoint, ABI, decoder or portable domain store.

## Staging and publication

After an accepted domain action, rebase the cache from the preceding staged graph to the new staged graph before another demand. Subscribe/unsubscribe preserve the canonical state: transport the cache along that equality instead of rescanning an identical graph. Share the resulting cache through view preparation and the ordered observer settlement.

An accepted external or observer proposal installs its aggregate and final cache together. A denied, deferred, halted or host-rejected attempt returns the exact old optimized state, including entries. Discard caches computed during a failed attempt even though the standalone evaluator may retain useful successful prefixes internally.

For an accepted administrative queue consumption or defensive skip, retain the old cache unchanged: the popped base changes queue/observer metadata, not its canonical graph. Keep the existing `lastAttempted`, starvation, diagnostic sanitization, command and commit rules exactly. An in-schema graph-epoch reload rebases against the new authority. A code registry or declaration-schema change starts with an empty cache; do not cast across those indices or equate registries merely because numeric epochs match.

## Executable and proof boundary

Dependent reference matches feed equations into proof fields. Add branch-unfolding lemmas over frozen App definitions in the new package, then construct optimized results with equality evidence. Reference operations may occur in types/proofs only. Inspect generated executable IR/call closure from optimized entry points to ensure the reference `valAt`, `runBody`, transaction `run`, view preparation and settlement are not called to compute the answer. Distinguish executable reachability from incidental imported module initializers or symbol presence. Bind the exact shared Signals artifacts/toolchain on both paths.

The main result is full erased Driver `Report` equality, not merely equal final domain values. Include commands, disposition, diagnostic, input consumption, readiness and retained aggregate. Prove exact-old for nonaccepted outcomes, unchanged cache for administrative outcomes, and cache noninterference/drop soundness. Transfer existing reference laws through equality rather than restating weaker optimized laws.

Diagnostics are returned separately from state. Count body evaluations and hits by sum; depth need by maximum. Also report rebase entries scanned, defined as the number of entries examined by the full filter. This is not a count of handle comparisons, lookup steps, allocation or wall time. No work counter participates in admission, fuel or rollback authority.

## Build order and bounded first delivery

1. Concrete cache/read adapter and branch-unfolding lemmas.
2. Optimized transaction interpreter with exact reference erasure.
3. View, target read, observer collection and final settlement.
4. Optimized state/publication wrapper and external/queued/initialization entry points.
5. Named transaction wrappers needed by the concrete consumers, using unchanged activation.
6. Full report equality, exact-old, administrative-cache and noninterference theorems; concrete consumer execution and receipts.

An additional executable `drainAccepted` twin is deferred: the host drives the existing one-transaction queued entry, and trace/progress laws can transfer through its equality. This does not remove queued draining or its accepted-step bound from the framework. Start with one serial Sol implementer after the App acceptance gate; do not change frozen App or accepted Memo files for implementation convenience. Escalate an actual required API change with its exact affected proof/receipt closure before editing it.

## Acceptance corpus and exclusions

Freeze expected observations before mutation. Exercise staged read-after-write; conditional dependencies and diamonds; repeated derived-node reads with a genuine hit; node/owner disposal and epoch reload; nested abort; fuel immediately below/at the reference cost; shared view/observer budget; failed queued administrative consumption; host rejection; coalescing/ABA and zero cascade budget. Add zero cache limits, warm versus empty cache, eviction followed by re-demand, ineligible depth/stack hits, and subscribe-only transport. Replay retained entries against the reference at their certified need/cost to check value, footprint and zero remainder on concrete traces.

Run exact native/reference and coherent Wasm comparisons on the actual optimized entries. Bind source, generated code, artifacts and runner execution modes; no proof receipt becomes runtime conformance. Measure representative workloads afterward. No locality, early-cutoff, run-once, asymptotic speedup, byte/peak-memory bound or performance superiority is claimed by this integration. Rebase still scans the full retained cache, and retained logical weight is not heap size.

Counsel was source-inspecting design work, not a build or review receipt. Its limited inspections and the parent choices above do not certify unimplemented signatures or establish App final acceptance.
