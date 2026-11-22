# Provisional pure core v0 extraction

2026-11-10. This is a bounded source extraction under the existing Lakeport
architecture, not a framework or target-runtime gate. Reproduce from the
repository root:

```sh
python3 packages/lakeport-core/check.py
```

The completed checker reports: `PASS core-v0: Lake build, 4 example modules,
2 traces, 2 audits, 4 negatives, 7 mutants`. Its exact source and compiler
receipts are in
[checks.json](../../packages/lakeport-core/evidence/checks.json). The pinned
compiler is Lean 4.35.0, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`,
with binary SHA-256
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.
The Lake binary SHA-256 is
`8ba83c98f76562d03b8dbc33f1057151ba6cbb121679dde76b2260ccc90495e1`.
Lake builds the default `Lakeport` library from local source, with no fetched
dependencies; the checker also builds the optional syntax module. Scratch
`.olean` output is under `/dev/shm`, not a deployed artifact.

## Extraction and source adaptation

The [package README](../../packages/lakeport-core/README.md) is the public
signature/effect/proof manifest. `Lakeport.lean` imports only pure View and
Transition modules. The View module retains the `ViewApi` namespace for source
compatibility, but contains no counter, form or list domain. TSX-like macros are
in a separate `Syntax` import, so elaborator syntax is not in the default core
graph. `Transition` owns first-order epoch/ticket admission, generic prepared
candidates/outputs, commit, checked publication and a caller-supplied typed
decode boundary. The supplied example state, view and command types store no
functions, IO or backend values; generic type instantiations are not restricted
by the Lean type signatures alone. The syntax forms are explicitly unfrozen.

The new `examples/core-v0/ViewApi.lean` is the original counter/form/keyed-list
domain body with shared View, mapping, validation and syntax definitions moved
to package modules. `examples/core-v0/App.lean` is the original integrated app
with local Epoch/Ticket, Prepared/Output and publication implementations
replaced by the generic core. Its counter cap, name validation, key frontier,
app-owned resource, snapshot/restore policy and exact wire tags remain domain
code. Its `hostStep` now calls `publishChecked` directly from the `prepare`
result. The generic `publish_checked_commit_equiv` theorem establishes the
same commit-then-check expression as the original host gate. App public names
and the existing 18 theorem audit names remain available.

The second consumer is the authored row-resource extension. Its copied
`Interface.lean` changes `Output` to the generic type alias; `Candidate.lean`
changes its `publish` to generic checked publication. It still routes base
actions through `AppSlice.hostStep`, cleans row ticket/answer metadata on row
removal and reload, retains wrapper serial, and leaves app-owned requests
independent. Original experiment files were not edited. The copied independent
[base trace](../../examples/core-v0/BaseTrace.lean) and
[row trace](../../examples/core-v0/RowTrace.lean) are byte-identical to their
originals; the checker compares them before running them. Base trace output is
`PASS coherent Wire/decode/hostStep/view trace; 10 increments; 9 atomic
denials; app-owned resource`; row output is `PASS hidden authoring trace`.

## Proof and falsification record

The general gate theorem `publish_rejected_atomic` has no premise restricting
rejection to preparation failure: a rejected output always has the entire old
state and an empty command list. `publish_accepted_valid` and
`publish_accepted_exact_tree` prove recursive tree validity and exact checked
tree evidence for success. `commit_rejected_atomic` and
`decode_rejection_atomic` cover their respective boundaries. The app reexports
`host_all_rejections_atomic` and `host_accepted_exact_tree`. A small productive
model supplies an accepted tree, an all-error rejection, a nested duplicate
tree, and an invalid candidate proposing command `[41]`; the invalid candidate
returns the original state and no commands. These witnesses are in
`CoreProofs.lean`.

The checker validates the exact 16 new and 18 retained audit names and parses
their actual transitive `#print axioms` output. The only admitted names are
`propext`, `Quot.sound` and `Classical.choice`. The four negative fixtures fail
with targeted diagnostics for duplicate identity, invalid checked tree, wrong
event type and a stale-reply success claim. Five seeded historical intents are
reapplied: `bound11`, `rollbackcommandsleak`, `staleepochaccept` and
`emptyformaccepted` fail compilation/proof; `rawkeyedduplicates` compiles and
fails the independent trace at `edit: rejected`. Two additional generic
mutants fail compilation/proof: leaking a proposed command from an invalid view
leaves the goal `p.commands = []`, and an all-error gate breaks the proven
commit-equivalence/productive acceptance branch. The individual diagnostics
and actual compile-versus-evaluation kinds are recorded under
[evidence](../../packages/lakeport-core/evidence/checks.json).

Proof projection preservation remains limited: `preserved_keys`,
`preserved_bound`, `migration_keys` and `migration_bound` project fields of an
already well-formed `State`; they do not independently show that validation is
adequate to user intent. The checker, traces and mutants provide finite
independent challenges, not a universal adequacy theorem.

## Context and trust

The prior M7 exporter was inspected and adapted as tooling-only
`tooling/Export.lean` by dropping its fixture import. The checker compiles it
separately and attaches eight selected records in
[Context.json](../../packages/lakeport-core/evidence/Context.json). Each record
reports the elaborated signature text/structural expression, direct used
constants with a budget and cut edges, local flags and transitive axioms. Its
own fields explicitly say recursive dependency closure, exporter kernel replay,
source spans, environment digest and transitive executable trust are unknown
or incomplete. These records are useful for agent retrieval, not a replacement
for source review or a verified context pipeline.

The logical audit cannot certify execution. Stock Lean 4.35.0 compilation,
Std, native runtime and the host remain trusted. An inspection of installed
String/UTF-8 definitions finds representative stock `extern` paths (including
string-data/to-list style operations); this is not an exhaustive imported Std
execution closure. `String.toNat?` in the example decoder is whatever stock
Lean parsing semantics accepts, not a byte codec or authentication layer.
No Wasm/browser/native build or runtime conformance receipt exists here.

## Remaining gates

Core interfaces are provisional. The parent Wasm integration may import
`Lakeport` for pure runtime semantics and `Lakeport.Core.Syntax` only for
authoring. The concrete pure app handoff is `AppSlice.initial`, `receive`,
`hostStep` and `checkedView` with `AppSlice.Wire`, `Event`, `Command` and
`Boundary`; the row extension handoff is `AuthoringCandidate.initial`, `step`
and `checkedView` with `AuthoringTrial.Event`, `Command` and `Output`.
Target compilation and execution correspondence remain separate gates.
Scheduler, host ABI, renderer, effects execution, loader/schema
generalization and real reload activation are out of scope. Full owner/keypath
host addressing, external snapshot provenance, and general temporal child
guarantees remain unknown. No claim about G-F or G-P passing follows from this
extraction.

## Integration review

Astra inspected the extraction diffs and import graph, compared the original
input hashes, and found no prohibited constructs in the promoted source or
concrete consumers. This source inspection is not a universal verification
policy or an audit of all imported execution paths. An independent Sol review
found no blocking source or proof issue. Its one receipt-provenance finding was
resolved by recording the original independent oracle paths and hashes in
`checks.json`, in addition to checking byte equality with the copied traces.
The final checker run follows these documentation and receipt changes.
