# 120 — Component table history and Domain frontier

Parent adopts the narrow history guard proposed by Fable counsel 11641e79, retained in `experiments/component-design-parent/history-frontier-counsel.json`. This is authorization for the new schema definitions and their proofs, not implementation acceptance. Accepted118 Domain and Registry sources, receipts and archives remain unchanged.

Parent inspected the actual Registry: successful mount uses the old frontier as incarnation and increments frontier; unmount and delivery preserve frontier. WF requires a live incarnation below frontier and excludes simultaneous live and parked state, but does not characterize reachable history. The existing concrete reconciliation source retains issued authority while disposing/replacing child bindings.

## Decision

Define the new `tableValid` as the existing planned live validation conjoined with a decidable history check: every handle in `table.authority.issued` whose owner equals this schema's child owner has generation strictly less than the Domain registry frontier. Use the actual derived child owner, not a duplicated literal or recipe classification. Do not filter by current incarnation, graph epoch or module epoch.

Issued history is the relevant authority: bindings may be dropped, and disposed entries are only a subset of issued handles. The conjunct rejects a Domain frontier behind its paired table even when the offending handle is unbound or has an unexpected recipe. Keep the existing classification and live-shape constraints live-only.

This narrowly supersedes report114's live-only `tableValid` proposal and the original EXPECTED sentence ignoring disposed history. Append a dated disposition addendum and revised expectations; preserve the original bytes and their provenance. Do not modify accepted Domain, ComponentReads or reconcile merely to implement this validation choice.

## Obligations on actual definitions

Earn history preservation through successful actual prepare and reconcile, then stage productivity from SchemaWF and prepare success. No reachability, fuel, read-depth or port-success premise may substitute for the real checks. Derive retired-incarnation preservation and rejection by Registry.admit using the full stamp.

For newly issued child handles after actual successful stage, prove generation equals the resulting current incarnation, is at least the old frontier and exceeds every previously issued child generation. Prove that a surviving incarnation does not issue new child handles, using the live-pair uniqueness checks. These are transition claims; arbitrary unrelated old/new Domains passed to reconciliation do not earn them.

Keep stronger reachable-shape facts separate. This guard does not establish that every disposed generation is retired, or that current incarnation plus one equals frontier. WF-admitted gaps and disposed history at the current incarnation remain possible. An empty table satisfies the history conjunct at an advanced frontier; that alone does not satisfy the full table validation or replace construction of the required parent/live bindings.

## Preregistered discriminators

Preserve the actual post-unmount table with generation-zero child history. Pairing it with absent current and frontier zero must fail projection with owner error; frontier one must pass and the next mount must issue generation one. Also require the advanced-frontier cold construction, owner-matched wrong-recipe disposed history, issued-but-unbound future generation, accepted gap state, and ignored unrelated owner controls. Record that accepted controls need not be reachable.

Freeze matched mutants dropping the conjunct, weakening strict less-than to less-than-or-equal, and classifying history by recipe instead of owner. Execute them only in the later authorized validation campaign; a planned discriminator is not a kill.

## Restore boundary and sequencing

The guard catches a rolled-back Domain paired with newer table history. It cannot detect a consistently rolled-back pair. Initializing with an existing live incarnation remains validated reconstruction under a named boundary assumption, not a proven safe restore. Restore still needs retained-predecessor history monotonicity, reload/epoch handling, pending-work reconciliation, FreshEpoch compatibility and migration obligations. No cold-reset substitute for surviving-incarnation restore is adopted.

The existing owner may now finish the held concrete tableValid/Schema signatures and focused compilation serially, instantiating the actual typed observer bodies. Preserve source/receipt boundaries and return the concrete signatures and proof dependencies before a larger proof or validation campaign. This adds no worker, reviewer, runtime work or acceptance claim.
