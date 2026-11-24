# Detach witness proof transport — focused acceptance

The [detach core attempt](renderer-detach-core-acceptance.md) compiled Operations,
its downstream core proof modules and the sibling/detach regressions, then stopped
at concrete placement witness reduction. Its correction remains unapplied.
The parent has now repaired that witness blocker in a private source view;
**full renderer core acceptance is still NOT PASS**.

## Actual focused results

Pinned Lean 4.35.0 ran sequentially with `-j1 -DwarningAsError=true`:

- Canonical `LakeportHost.Renderer.Diff.FastPlacementProof`: compile PASS,
  37 exact axiom subjects (26 existing declarations plus 11 new private helpers).
- Unchanged `FastPlacementRegression`: compile and `--run` PASS, preserving all
  48 axiom subjects and its actual runtime checks.
- `FastInitialRegression`: compile and `--run` PASS, preserving the original
  62 axiom subjects and adding 12 private helper audits (74 total).

Every named axiom record was checked against the source inventory and allowed
set `{propext, Classical.choice, Quot.sound}`. No forbidden record, duplicate or
missing subject was accepted. These are compiler/kernel elaboration and printed
axiom-policy checks, **not six independent kernel replays**. The final five
commands use independently hash-verified regular input copies and preserve exact
source snapshots, unique full logs, commands and resource receipts. Maximum
sampled process-group RSS across those commands was 641.65 MiB.

## Preserve the actual witness meaning

Changing detach to well-founded tail loops prevents some concrete kernel
reductions from closing by bare `decide`/`rfl`. Placement fixtures still use their
original `runOp`/`runBatch` definitions. New private equality lemmas connect them
to explicit small forests using the proved unconditional `detach_eq_ref`;
private placement lemmas preserve the exact validated/reference operation lists.
Emitter witnesses then use their actual initial batches and those placement
results. The FI repair proves the generic prior-emitter equality by cases on the
actual batch and placement results. Its successful transition witnesses use
`placeFast_trace` / `placeReference_trace` to establish the actual batch outcome.
No hypothetical callback or weaker state model substitutes for executed decisions.

Textual signature checks preserve all 26 original placement-proof statements and
all 20 original FI witness statements byte for byte. The inherited core correction
preserves the earlier Operations/Forest/RemoveCreate statements as recorded by
its owner. Original fixture definitions remain unchanged; new concrete fixtures
and lemmas support proof reduction. CompleteDiff and BaseIndex executable source
remain unchanged. Full-file lexical checking across the combined Lean candidate
found zero forbidden proof/runtime escape tokens.

## Exact retained candidate

All focused outputs are disk-backed under
`/home/ubuntu/.cache/lakeport/tasks/detach-witness-transport-20261123/`.
The combined unapplied patch is `detach-with-witness-transport.patch`, SHA-256
`c6598f6d814047afa9f159e4b57d12317c3a7ce5e01dc2e58a500542ffd8e55b`.
It includes the prior corrected candidate SHA-256
`3924efbc4c4536710190fffd1d9810f68a949b6f949ecd7c6d8c6a4f574c0597`
and the matching proposed mode-6 runner launch wiring. `git apply --check` passes
against the audit checkout; no candidate Lean was applied or committed there.

Final placement-proof source SHA-256:
`056123bf0a02cc38361ff09eb5d647b109ac353b8d3c427ce4d28408809754ea`.
Final FI source SHA-256:
`56396b32d5b1e0960f9fb3d477664f902a2160f46c04800e04760b25aa3d4387`.
`candidate-source-sha256.json`, `source-invariants.json`,
`focused-acceptance.json` and the three axiom-policy records retain exact scope.
`regular-import-inputs.json` validates 29 module-cache artifact sets and 58
regular copied files. `available-import-source-bindings.json` binds their source
hashes to the preserved candidate or unchanged checkout; this conservative
available input set is not a claim that every available module was imported.
No imported cache metadata was invented or republished as a new cache hit.

Early diagnostic imports used read-only aliases. The final checks instead use
regular copies accepted by the maintained artifact-digest checks. Measured input
copies required 49,086,464 bytes; the parent explicitly admitted a new 80 MiB
focused phase budget before copying, replacing its 48 MiB diagnostic allowance.
The 10 GiB disk floor, host/ancestor memory, RSS, OOM and canonical nonblocking
lock guards were unchanged. Every command released its owned locks and children.
Some earliest diagnostic source versions retain hashes/logs/resources rather than
all intermediate source bytes; the final five commands retain full independent
source snapshots. No historical receipt was rewritten.

## Remaining gates

Fresh generated-C loop/measure-erasure inspection, the maintained six-kernel
replay, coherent current 221-module SDK verification and unchanged native/1 MiB
linked-Wasm stress are still required on this exact candidate. All seven full-flat
10,000 workloads and the direct detach mode must complete without raised engine
stack limits or weakened completion markers. App/browser, fresh CLI/initializer,
cross-host, physical device and final statistical benchmark admission remain open.
This focused proof repair neither relabels earlier SDKs nor accepts the initializer
artifact bridge or the native target caller.
