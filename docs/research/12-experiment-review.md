# 12 — Independent bounded experiment review

Reviewed 2026-11-10 UTC, independently by Sol, without children. Scope: completed `experiments/contracts/` and `experiments/composition/` sources, READMEs, checkers, current evidence, and research reports 05/11. Architecture integration documents were neither reviewed nor edited. This review verifies bounded evidence only; it does not complete the architecture goal or establish all-platform feasibility, TSX tooling, HMR, or compiled Lean Wasm viability.

## Result and severity-ranked findings

No high- or medium-severity issue found in the reports' narrowly qualified claims. Both experiments freshly compile and the exact named audit and negative-fixture sets reproduce.

**Low — inaccurate old-schema source comment.** `experiments/composition/Model.lean`, immediately above `Old`, says the old schema accepts counts up to 20. The actual structure has only `count : Nat`, with no upper-bound evidence or decoder. Precise correction: “Old carries an unrestricted natural count; migration accepts only counts at most ten.” This does not invalidate `migration_success`, the eight/eleven witnesses, or report 11, which does not claim an enforced old bound of twenty. No source was changed.

No further factual correction to reports 05/11 is required within this scope. Historical failure/recovery timings are retained historical evidence, not independently reproduced edit-cost measurements; this rerun does not authenticate their chronology or claim a complete immutable baseline.

## Fresh reproduction

Used the already installed `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin` toolchain. Verified `lean --version`: **4.35.0**, commit **eb6cafb7290e8bd5f2937522d8d804f58f02bafc**, x86_64 Linux Release; `lake --version`: **5.0.0-src+eb6cafb**, Lean 4.35.0. Both `lean-toolchain` files pin `leanprover/lean4:v4.35.0`; both manifests contain zero external packages. No download/setup occurred.

Reproduce from repository root:

```sh
python3 experiments/review/verify.py
```

The small independent runner uses absolute binaries and puts that directory first on PATH for Lake's subprocesses. It runs version checks once, then, with each experiment as working directory, `lake clean`, `lake build`, `lake env lean Audit.lean`, and `lake env lean negative/<name>.lean` for every fixture listed below. This is equivalent verification without invoking the original scripts, which overwrite historical/current evidence. Only permitted `.lake` build products and review artifacts were generated. Fifteen commands completed: both builds and standalone audits exited zero; all seven invalid fixtures exited exactly one. [Fresh commands, return codes, timings and named closures](../../experiments/review/checks.json), [runner](../../experiments/review/verify.py), and adjacent small logs preserve the results. Timings are single observations, not benchmarks.

Contracts: **10 named axiom audits**, exactly `reserve`, `reserve_total`, `reserve_movement`, `stale_ignored`, `settled_ignored`, `current_settles`, `commit_coherent`, `observed_after_transaction`, `reserve_capped`, `observations_coherent` in namespace `Spike`. Closures match report 05: the four reserve declarations use `propext` and `Quot.sound`; the other six use `propext`.

Composition: **29 named axiom audits**, exactly `prepare`, `abort`, `preserved`, `projected`, `counter_projection`, `observational_consistency`, `stale_epoch`, `current_reply`, `branch_identity`, `migration_success`, `bounded_visits`, `inconsistent_rejected`, `initial`, `current`, `admitted`, `commit`, `transact`, `project`, `observe`, `migrate`, `resetOnError`, `projectionVisits`, `waiting`, `rebooted`, `disposed`, `inconsistent`, `refresh`, `refresh_correct`, `reachable_invariant` in namespace `Composition`. Closures are empty or use only `propext` / `Quot.sound`, matching report 11. These counts are separate named lists, not counts of all declarations or additional proof guarantees. Inspection of the current top-level Lean modules found no `sorry`, custom `axiom`, `unsafe`, or `native_decide` declarations.

## Statements, premises and nonvacuity

Contracts' wallet carries both conservation and reservation-cap evidence. `reserve` requires **both** `n ≤ available` and `reserved + n ≤ 6`; its returned conservation proof uses the input conservation and arithmetic. Movement and cap theorems expose the resulting fields; they do not prove that arbitrary requests are admissible. Successful examples reserve two and three from `(7,3)`, changing availability to five and reaching reserved six.

Effects' `stale_ignored` requires a different request ID; `settled_ignored` requires pending false; `current_settles` requires matching ID and pending true and proves stored typed result plus pending false. Start/fresh success/offline error/stale witnesses are productive. This is pure state manipulation and command description, without an interpreter, cancellation, timeout, progress or exactly-once execution.

Signals' `commit_coherent` and `observed_after_transaction` construct the fixed diamond. `observations_coherent` explicitly requires old coherence for the before case. `observe` permits only the old or completed snapshot, excluding intermediate publication by definition. The sink-one/sink-sixteen and distinct-snapshot witnesses rule out a constant implementation; the staged `badPublish` example is incoherent. No scheduler or physical atomicity follows. The Panel macro expands to a typed `View.panel`; it is not a TSX parser or renderer.

Composition's `preserved` reads the output State's bound field, and `reachable_invariant` reads that same field without needing its reachability hypothesis. These are intentionally weak invariant facts, not evidence of sealed authority. `Reachable` defines traces from initial via `transact`; public `State` and `Prepared` constructors and public `commit` permit construction outside those traces. Increment success/cap rejection, exact projected total three, current reply 42 and stale reload/disposal examples prevent all-error behavior from satisfying the checked examples.

`counter_projection` needs the increment bound. `refresh_correct` needs **the old cache equal to `project old`**; it proves only this one count-equality reuse rule. It does not repair arbitrary incoherent caches or establish dynamic graph scheduling. `observational_consistency` pairs each permitted state directly with its own projection. `stale_epoch` assumes epoch inequality; `current_reply` assumes pending true and uses the current full ticket. Exact ticket equality includes owner, lifetime, reload and serial. The implementation also rejects repeated settled replies and earlier request serials, but these are not additional separately named theorem audits.

`branch_identity` assumes expanded true and identifies `(epoch,1)`. Toggle witnesses cover presence/absence, not an independently owned child with local state or late callbacks. `migration_success` requires successful migration and proves boundedness **and preservation of old count**. Eight succeeds, eleven fails; `resetOnError` is a separately chosen zero-reset policy. No theorem supplies a fresh target epoch or verifies actual code loading. `bounded_visits` bounds the defined logical expression `3 + visibleDetail` by four; it measures neither execution steps nor machine cost.

## Negative reasons and checker limits

| Experiment / fixture | Fresh rejection reason |
|---|---|
| contracts / InvalidWallet | `by decide` cannot establish `9 + 0 = 10`; cap proof is valid |
| contracts / Overdraw | `by decide` cannot establish `8 ≤ available` for available seven |
| contracts / OverCap | `by decide` cannot establish reserved three plus four at most six; availability is valid |
| contracts / WrongProps | numeric literal 42 requires unavailable `OfNat Props 42` through the macro |
| contracts / WrongReply | `Nat` 42 is supplied to `Except.error` where `Failure` is required |
| composition / Inconsistent | `by decide` rejects root one equal to canonical root zero |
| composition / StaleReload | `by decide` rejects admission of the old ticket after reload |

Overdraw is explicitly parameterized by an impossible cap premise (`3 + 8 ≤ 6`); it isolates failure of availability and is not a reachable successful call. OverCap independently isolates the new cap rejection. Composition's two negatives are false propositions checked by `decide`, not runtime loader/authority tests. Read source plus fresh diagnostics establishes the intended reason, rather than treating any nonzero exit as sufficient.

The contracts checker validates ten parsed axiom outputs and an allowlist, but does not assert the exact symbol set, pin executable identity/version itself, or implement adversarial source hardening. Its fixture-specific diagnostic markers and missing-import/name/object/constructor filters are useful bounded checks. Composition uses exact binary paths, a version substring check, a clean rebuild, and checks closures against the list extracted from Audit; it does not independently freeze that list to 29. Its negatives require `is false` and exclude some infrastructure errors, without fixture-specific propositions. Python assertions require ordinary execution without `-O`. These limitations do not defeat this inspected corpus: the independent runner freezes the current 10/29 names and five/two fixtures, checks diagnostics and exact return codes, and separately verifies the toolchain commit. Neither checker independently verifies Lean's compiler/kernel or establishes specification completeness.

## Explicit unproved boundaries

Physical publication and reentrant observation must refine the assumed old/new boundary. General scheduling, stabilization, dependency collection and resource/progress behavior remain unproved. Public constructor trace semantics must become an enforced API/store authority boundary; codecs, artifact/schema binding, handler identity and access control are absent. Mathematical `Nat` tickets do not settle finite wire overflow, owner uniqueness, stale handles or lifetime allocation. Dispose invalidates an epoch but is not a permanent tombstone. Detail disappearance does not prove host unmount cleanup or safe independent-child remount.

Migration/reset policy is not verified actual reload: freshness, atomic code/store activation, graph rebuild and rollback after activation failure remain open. Command descriptions do not prove physical issuance, external cancellation, remote ownership or uncertain-write reconciliation. Host/native text and IME deadlines, rendering, all-platform adapters, TSX proof/effect authoring, and the priority compiled Lean Wasm route have no new feasibility evidence here. Reports 05/11 explicitly preserve these limits. No architecture document, production source, historical log, PR or commit was changed; no host, native, browser or network work was performed.
