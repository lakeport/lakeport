# Frozen memo/App acceptance intent

Frozen before baseline consumer execution and before source mutation. Proof
maintenance failures are separate from executable semantic kills. The independent
App and Signals oracle definitions remain unchanged.

* `diamond`: two reads produce (3,3), exact repeated footprint
  [22,20,0,21,0,22,20,0,21,0], remainder0 at budget16; three bodies/one hit.
* `warm`: retained second demand produces (3,3), zero bodies/two hits, need2.
* `zero`: zero capacity retains no entries, six bodies/zero hits, same result.
* `eviction`: reads 20,21,20 give [1,2,1], remainder11 at budget20; capacity1
  has three bodies/zero hits, ample has two bodies/one hit.
* `guards`: cached entries cannot bypass stack intersection or depth0; stack
  [20] faults cycle20, depth0 exhausts, no eligible hits.
* `cert_replay`: each retained entry evaluated by the reference at its certified
  cost and depth gives the exact stored value/footprint and remainder0.
* `event_rebase`: accepted increment immediately scans all three retained entries,
  then staged diamond reads5. Reference and optimized Scratch agree.
* `subscribe_transport`: subscribe-only stage scans zero entries and the subsequent
  diamond demand is a genuine retained-cache hit yielding3.
* `branch`: untaken cycle produces0; increment then demanding it faults cycle23.
* `app_warm`: actual optimized initialization retains count-text; a pure accepted
  external step hits it, computes zero bodies, advances exactly one commit.
* `rollback`: tentative increment/read followed by reject preserves entire old
  wrapper/cache and emits no commands; fuel0 and host rejection do likewise.
* `reload`: accepted in-schema reload advances graph epoch1, scans old entries,
  discards old-epoch entries and retains only new-epoch keys.
* `row_disposal`: actual row-owned answer cache entries for removed owner9 disappear,
  callbacks prune, surviving owner10 entries remain.
* `observers`: 0→1→2 coalesces into one (0,2) attempt; ABA drops it. Failed callback
  accepted admin consumes once, advances attempted2, emits no commands. Host
  rejection retains old wrapper. Zero cascade budget skips without attempted advance.
* `shared_fuel`: repeated diamond at15 fails and at16 succeeds with exact remainder0;
  final view plus observer reads share one allowance (reference full Report equality).

Every full report comparison includes canonical domain/table, subscriptions,
observer values/queue, input, tree, commit/jobs/enabled/terminal, commands,
disposition, diagnostic, inputConsumed and readiness. Work is diagnostic only.
No benchmark, locality, run-once, heap bound or runtime target claim follows.

Additional frozen discriminators before any mutation: all four individually zero
limits preserve the same diamond result with no retained entries/six bodies;
an unrelated request keeps count-text (scan1/bodies0/hit1 and one command);
external input while pending defers without consuming, terminal queue halts;
actual optimized counter reaches10 in ten commits, cap rejects exact old, Ada
submits, blank rejects, reverse/remove/append keys are [2,3].
