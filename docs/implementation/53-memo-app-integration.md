# Bounded memo integration into App

2026-11-10. Additive implementation above frozen App and Memo under handoff50.
The pure campaign passes; this report does not claim independent acceptance,
compiled native/Wasm conformance or full M3/G-F/G-P. App final-v5 remains attempt
`600af343-fb86-45b3-9bbc-60dad8658160`, accepted as a pure reference by review51.
No App/Memo/Signals/Core source, artifact, checker or accepted receipt was edited.

## Concrete execution and proof boundary

`packages/lakeport-app-memo/LakeportAppMemo.lean` exports fourteen implementation
modules. `VCache limits schema canonical` retains only closed Memo entries with
CacheValid on `graphOf schema canonical`, Within and KeysUnique. Graphs and the
static registry are not second authorities; no cache enters a checkpoint/ABI or
untrusted decoder. Imported arbitrary entries still require semantic evidence.

`readBody` actually executes Memo.body with Bounded.bvalue as its callback.
`readBody_exact` is full dependent Res equality for arbitrary ReadM, including
fault, exhaustion, direct evidence, repeated transitive footprint and remainder.
`orun` independently interprets TxnM and `orun_exact` erases its full Except
value/Scratch result to the unchanged reference. Fixed depth and remaining fuel
are threaded through every demand. An event rebases immediately before another
demand; scanned is the old entries.length. Subscribe/unsubscribe transport along
their proved canonical equality, with zero scans. Body/hit counters sum; need is
maximum. These output counters do not influence admission, fuel or publication.

Optimized view preparation, charged target reads, observer collection, settlement
and declaration lowering share the cache. Exact adapter equalities feed actual
reference preservation/meaning theorems only as erased proof evidence. Reference
operations never compute the optimized answer. `ostepExternal_exact` and
`orunQueued_exact` are full Driver Report equalities, including aggregate,
commands, disposition, diagnostic, input consumption and therefore readiness.
Initialization and named/Term transaction wrappers also erase exactly and retain
unchanged static activation. No additional drainAccepted executable was added.

`oapplyHost_exact_old` returns the exact old OptimizedState on rejected, deferred,
halted and hostRejected dispositions. Accepted administrative/skip constructors
retain the original entries; `queued_admin_cache` establishes this for the actual
public queued driver. This proof field is earned by each actual constructor:
admin is literal old cache, observer discharges impossible administrative kinds.
It is not an assumed evaluator/refinement law. Accepted observer/external
proposals install aggregate and final cache together. Rejected attempt-local
caches are discarded. `external_noninterference`, `queued_noninterference` and
both drop-soundness theorems quantify over arbitrary certified caches. Generic
full-report law transfer and concrete commit-once/publication-phase transfers
reuse reference laws through equality. PublicationTrace remains a pure protocol
trace, not physical host notification evidence.

## Canonical imports and failed preliminary work

Every one of final-v5's 3,546 bound paths was verified before importing. A
preliminary copier mistakenly selected every bound `/lib/` path, including frozen
campaign-control libraries, so later copies could overwrite canonical imports.
The first unchanged App consumer discriminator caught this: both reference and
optimized initialization unexpectedly schema-rejected. No success receipt was
published. `initial-contaminated-lib` under task-local `/dev/shm`, the 112-file
`evidence/rejected-broad-imports.tar.gz` archive and its per-file SHA ledger, and
preliminary logs remain rejected evidence. A full canonical rebuild subsequently rechecked
all own modules and the unchanged discriminator passed.

The corrected prepare.py never derives deploy imports from all bindings. It
explicitly selects final-v5's canonical library root, its exact core library
root, the accepted bounded Memo receipt's complete Memo artifact set and the
accepted Signals artifact manifest. Each installed destination records original
path, resolved path, digest, destination and selection rule. Any duplicate
destination rejects, even identical bytes. Original receipt verification and
import selection are distinct operations. Fresh checker builds use a new owned
library and serial `flock /dev/shm/lakeport-pure-compile.lock` plus `-j1` for every
Lean invocation, with no shared-cache rebuild. Initial available headroom was
29 GiB /dev/shm, 35 GiB workspace disk and approximately 22 GiB RAM.

Preliminary elaboration/setup errors and the consequent metavariable-associated
compiler panic are retained in own evidence logs. They are not semantic mutant
kills or successful build receipts. Early exploratory edits did not freeze a
complete source snapshot at every failed elaboration; those logs do not claim
full per-attempt source reconstruction. Campaign attempts freeze all inputs,
commands, generated artifacts, exact source changes and failures.

## Frozen behavior and executable closure

`examples/reactive-app-memo/expected.md` was frozen before mutation; its independent
literal expectations are never generated by the implementation. The own runner
executes 24 groups: cold/warm repeated diamond, all zero limits, capacity-one
recursive eviction, certified-entry replay at exact need/cost, depth/stack guards,
eager event rebase and subscribe transport, conditional cycle, actual warm App
entry retention, nested abort/fuel/host rollback, same-registry graph-epoch reload,
row-owned disposal, coalescing/ABA, accepted failed-callback admin and host retry,
zero cascade budget, warm admin retention, unrelated-event reuse, deferred/halted,
counter/form/key sequences and both demand/final-view observer shared budgets.
Full-report comparison inspects all retained non-proof fields; proofs are erased.

IRAudit traverses actual compiled IR fap/pap edges from optimized public entries
and closed concrete schema/plan/demand roots. It records dynamic applications and
primitive extern frontiers, rejects missing IR or traversal exhaustion and checks
that Memo.body/pvalue/rawRebase are reachable while reference valAt/runBody/App.run,
view/settle and reference drivers are not. Specialized pure lookup helpers can
carry a reference definition in their compiler-generated name; they are not calls
to that reference evaluator. Module initializers and mere symbol presence are not
entrypoint call reachability. Arbitrary caller-supplied closures are not sealed;
dynamic application sites remain explicit. This is compiler-IR evidence, not a
kernel theorem about the compiler or a substitute for platform execution.

## Trust, receipts and remaining gates

The exact ordered audit inventory has 69 named definitions/theorems: 41 C closures
`[propext,Classical.choice,Quot.sound]`, 27 Q `[propext,Quot.sound]` and Work.add
with no axioms. There are no P-only subjects; P would mean `[propext]`.
`axiom-expectations.json` records every exact assignment. Choice is inherited by
actual accepted Memo refinement and erased proof dependencies, not added as a
project axiom. Four exact-audit canaries reject truncated, extra, reordered and
altered closures. There is no project sorry/axiom/unsafe/partial/implemented_by/
native_decide/extern escape in the pure implementation. Builtin axiom extraction,
Lean kernel/compiler/runtime, the standard foundations, frozen dependency
provenance and Python checker remain trusted.

The completed pure attempt is `pure-attempt-_uxwrpal`. `PURE_SUCCESS.json` SHA256
is `35580424ecde370758b00471be5a5958b5f30a81d0af2d285a98411134b075c5`;
the bound receipt SHA256 is
`61d13455a87756bc3f924473d75651279253689588a7f11b0771b491af51c901`.
The fresh campaign compiled all 14 modules plus umbrella/consumer, checked 69 exact
subjects, 24 frozen groups, 4 audit canaries and 5 intended runtime mutant kills.
All 90 Lean commands carry the shared flock and -j1. There are 80 unique selected
import destinations. IR records 1,084 function bodies, 30 primitive externs and 51
dynamic application sites in 39 functions, with zero missing IR declarations.
No static forbidden reference evaluator is reachable from the 9 recorded roots.

| Actual executable mutation | Independent failed assertion | Proof maintenance, separately recorded |
|---|---|---|
| Drop the incoming read cache | warm | Instantiate readBody_exact at empty cache; erased semantic equality remains true. |
| Drop all entries after every domain event | unrelated_event_retains | None; semantic refinement remains true. |
| Rebase/rescan on subscribe | subscribe_transport | None; output work/transport contract discriminates it. |
| Report zero event scan count | event_rebase | None; this is diagnostic accounting evidence only. |
| Empty cache on host rejection | rollback | Remove the now-false exact-old theorem; every remaining package proof and full erased Report equality still compiles. |

Every mutant compiled the actual affected module and all remaining own consumers
through the full package before execution. Diffs, original/changed source hashes,
proof-maintenance edits, commands and named runtime failures are retained. Setup
failure and proof-script failure earn no semantic kill; no such failure is counted
among these five. Behavioral cache retention is stronger than erased result
refinement, which is why over-dropping mutants can preserve the latter. Their
runtime failures establish these concrete discriminators, not arbitrary stronger
performance or locality properties.

The checker is `python3 packages/lakeport-app-memo/scripts/check.py`. Its current
`PURE_SUCCESS.json` is created only after the complete current pure campaign;
begin/failure clears it, and each failed attempt retains failure.json and logs.
The final receipt binds frozen source, selected artifact provenance, fresh own
artifacts, raw audit/runtime/IR output, mutations and exact commands. A historical
attempt success is not current evidence. Runtime modes remain separate fields.
An additional isolated failure-publication probe copied only the own package,
seeded a copied success marker, then deliberately failed the production policy
scan before any imports or Lean compilation. The copied marker disappeared and
a failure receipt remained; the original success marker stayed byte-identical.
Its separate result is `evidence/publication-probe/result.json`; it is not an
additional baseline parser canary or semantic mutant kill.

The implementation, checker, oracle and original current marker are frozen for
parent-owned independent review. Parent will coordinate the runtime route after
that review; no runtime build is authorized in this delivery. The original pure
receipt binds baseline artifacts, exact mutation sources/diffs and execution logs,
but did not hash each mutant library at execution. All currently present baseline
and mutant build parts are retained in a separate post-campaign archive/inventory
(`evidence/pure-attempt-_uxwrpal-build-preservation.json`). This supplement does
not retroactively turn those hashes into execution-time bindings. Review should
assess that receipt limitation explicitly.

Compiled native/reference and coherent compiled Wasm execution have not yet been
run for this increment. Toolchain/runtime work is parent-coordinated. No silent
JavaScript or remote fallback is selected. No locality, early-cutoff, run-once,
asymptotic superiority, heap/peak-memory bound or performance claim follows.
Rebase scans the entire retained list; logical structural weight is not heap size.
Registry/declaration-schema changes require a freshly empty cache at the new
indices; no cross-index cast or numeric-epoch equivalence is provided.
