# Conservative rebase independent expectations

Frozen before rebase source mutation. Fixed ds=[] and one exact registry R.
Sources flag=true, X=10, Y=20; P reads flag then X when true, Y when false;
Q reads P; U is a zero-read constant77 node. Q has footprint [Q,P,flag,X],
logical cost5, sufficient depth2. U has [U], cost1, need1. Warm ordered [Q,U]
at depth10/budget30 executes three bodies and leaves24. Its cache order is U,Q,P.

Identity rebase retains every entry, exact order, cost and need; Q then hits once,
zero bodies, value10 and remainder25 from budget30. Changing untaken Y retains
Q/P/U and permits that same hit. Switching flag=false drops Q/P, retains U;
Q recomputes two bodies to value20, [Q,P,flag,Y], remainder25, and U still hits.
Changing X to11 drops Q/P and recomputes value11 with the old demand order;
U stays cached. Changing P's parameter0 to1 also drops Q/P even though this
fixture's body ignores that parameter and returns the same value.

Disposing X without changing its cell drops Q/P. Q then faults disposed(X)
with [Q,P,flag,X], remainder25. Changing graph epoch or namespace in authority
invalidates every old entry and the demanded root fails with zero charge.
Adding same-index new-generation X while old X stays live leaves old entries
valid and retained. If old X is disposed/replaced, Q/P drop. Replacing/disposal
by a same-index wrong-output handle likewise must not preserve old dependents.
A different same-index generation/output key does not match the old cached key.

Unrelated cell addition/removal retains Q/P/U. A shadowing duplicate X cell
inserted before the old first match changes lookup and drops Q/P; a duplicate
after the old first match does not change lookup. Repeating cache entries filters
each occurrence independently and preserves surviving order; no duplicate-key
normalization is permitted. Raw filter metadata-order probes do not claim that
arbitrary caller-created entries satisfy ValidCache.

A nested child that computes Q then faults retains P/Q, which can rebase across
an untaken-Y change and hit Q afterward. The analogous failed ordered-target
run [Q,stale] retains P/Q and reuses them after rebase. Unchanged entries retain
through g→g'→g. At sufficient Q depth2/budget5 a retained hit returns remainder0;
at depth1 or budget4 it must replay and match reference exhaustion, with no hit.

Review44 ordered-target probes are reproduced independently using constant U:
[U,U,stale] at budget10 faults stale after repeated [U,U,stale], remainder8,
one hit/one body; [stale,U] faults immediately with remainder10; [U,U] at
budget1 exhausts while retaining U. No platform conformance is inferred.

Mutants: lookup-only, resolution-only, any-not-all, head-only/short footprint,
ignore node cells, inverted filter, old-to-old comparison, always-empty. A
root-comparison-only removal may be redundant for valid entries (the certified
footprint already includes root); no false kill is required. Retention/hit
oracles must reject always-empty even though empty caches are semantically safe.

Additional exact expectations frozen before mutation: nested outer→bad→Q then
stale faults with [outer,bad,Q,P,flag,X,stale], remainder20 from budget30.
The raw duplicated-U order probe tags sufficient depths9,7,2 around a dropped Q;
its survivor metadata order must remain [9,7,2], not sorted or deduplicated.
