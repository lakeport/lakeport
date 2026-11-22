# Lakeport core (pre-release)

This package supplies target-independent Lean views and transitions. Before 1.0,
its interfaces may change; kernel-checked guarantees must be re-established for
each design. Current integration, proof receipts and open runtime gates are
tracked in [the unfreeze plan](../../docs/implementation/214-pre-release-unfreeze-plan.md).
Use `lakeport test` for the CLI suite and the repository's
`tools/build-runtime-closure.py` for a fresh source-bound runtime closure.
Historical `evidence/` receipts retain their original source subjects. Build
outputs and `TMPDIR` belong in disk-backed Lakeport task directories.

## Import graph and public signatures

`import Lakeport` loads `Lakeport.Core.View` and
`Lakeport.Core.Transition`. `Lakeport.Core.Syntax` is an explicit separate
import for `<Text>`, `<Button>`, `<Input>`, `<Group>` and `<Keyed>` macros. The
default core import graph excludes those macros and tooling.

The principal callable shapes (with implicit type parameters omitted) are:

```lean
ViewApi.checkView : ViewApi.View E F → Option (ViewApi.CheckedView E F)
Lakeport.admitEpoch : Epoch → Epoch → Bool
Lakeport.admitTicket : Ticket → Ticket → Bool → Bool
Lakeport.commit : S → Except Error (Prepared S C) → Output S C Error
Lakeport.publishChecked : (S → ViewApi.View E F) → Error → S →
  Except Error (Prepared S C) → Output S C Error
Lakeport.receiveDecoded : (Wire → Except DecodeError Event) →
  (S → Event → Output S C Error) → S → Wire →
  Output S C (Sum DecodeError Error)
```

`E`, `F`, `S`, `C`, `Error`, `Wire`, `DecodeError` and `Event` are caller-chosen
types. The package's intended first-order use is exemplified by its consumers;
Lean's generic type parameters alone do not prohibit a caller from choosing a
function-valued type. Proof fields erase in compiled execution as Lean propositions.

| Module | Public surface and effect |
| --- | --- |
| `View` (`ViewApi` namespace) | `Identity`, `ChildAddress`, `ElementProps E F`, `View E F`, `KeyedChildren E F`, `CheckedChildren E F`, `keyed`, `View.map`, `rootKeys`, recursive `View.valid`, `CheckedView E F`, `checkView`. Pure data; builder functions are not retained in trees. |
| `Transition` (`Lakeport`) | `Epoch`, `Ticket`, `admitEpoch`, `admitTicket`; `Prepared S C`, `Output S C Error`, `commit`, `publishChecked`, `receiveDecoded`. Pure data and transition functions. `publishChecked` consumes an `Except Error (Prepared S C)` and suppresses commands on every rejected path. |
| `Syntax` | Compile-time syntax elaborating to view constructors. Explicitly imported by `examples/core-v0/ViewApi.lean`; not part of `import Lakeport`. |
| `tooling/Export.lean` | Compile-time `#contract` exporter adapted from M7 by removing its `Fixture` import. Compiled only by the checker; not imported by core or consumers at runtime. |

`publishChecked` checks the candidate tree recursively before publishing state
and commands. The theorem `publish_rejected_atomic` covers **all** rejected
results, including an otherwise successful candidate with an invalid tree and
proposed commands. `publish_accepted_valid` and
`publish_accepted_exact_tree` establish validity and the exact returned tree for
accepted output. `publish_checked_commit_equiv` proves equality to the original
commit-then-view-check expression. `commit_rejected_atomic` separately covers
all rejected commit results. Admission iff lemmas characterize exact epoch and
ticket equality; they do not prove temporal revocation by themselves.

`receiveDecoded` accepts a caller-supplied *typed* decoder and handler. Its
`decode_rejection_atomic` theorem means a decoder error retains the whole old
state and issues zero commands. Decoder completeness, transport authentication,
wire framing and input provenance are caller obligations.

`View` has two constructors: anonymous `text` and `element` with complete typed
properties and addressed children. `ChildAddress.position` and `.keyed` have
disjoint identities. `View.group` and `keyed` author ordinary DIV elements;
buttons own ordinary children. Element properties carry typed events, input
enablement, images, SVG, native properties, router state and animation data.
The constructor, syntax and transition interfaces remain open before 1.0.

## Consumers and evidence

The following consumer notes describe the original milestone. Current consumer
migrations and source-bound validation are recorded in the unfreeze plan;
historical byte-equality claims below apply to their original receipt subjects.

`examples/core-v0/ViewApi.lean` contains the counter, form and keyed-list
domains extracted from the original view experiment.
`examples/core-v0/App.lean` contains the integrated app and uses core
`Prepared`, `Output`, `commit` and `publishChecked`. The row-resource extension
in `Interface.lean`/`Candidate.lean` uses generic `Output` and checked
publication while reusing `AppSlice.hostStep`. Counter bounds, form validation,
key allocation, snapshot/reload, event/command variants and wire tags remain
example policy. The independent `BaseTrace.lean` and `RowTrace.lean` are
byte-identical copies of their original oracle bodies.

For parent target integration, the pure app entrypoints are
`AppSlice.initial`, `AppSlice.receive`, `AppSlice.hostStep` and
`AppSlice.checkedView`. Their transport-facing types include `AppSlice.Wire`,
`AppSlice.Event`, `AppSlice.Command` and `AppSlice.Boundary`. The row extension
exposes `AuthoringCandidate.initial`, `AuthoringCandidate.step` and
`AuthoringCandidate.checkedView` with `AuthoringTrial.Event`,
`AuthoringTrial.Command` and `AuthoringTrial.Output`. These are pure model
entrypoints, not a target ABI. The checker compiles consumers in dependency
order `ViewApi → App → Interface → Candidate` with `LEAN_PATH` pointing to
Lake's core build and a temporary consumer output directory.

`evidence/checks.json` contains source hashes, original independent-oracle hashes,
pinned compiler and Lake binary hashes, exact check outcomes and mutation kinds. `CoreAudit.log` and
`BaseAudit.log` contain 16 new and 18 retained named theorem axiom closures.
The checker requires the exact name order and allows only `propext`,
`Quot.sound` and `Classical.choice`. `Context.json` contains eight selected M7
exporter records; inspect their `dependencyClosureComplete`,
`sourceSpanStatus`, `kernelReplayStatus`, `environmentDigestStatus` and
`executableTrustStatus` fields before using them as context. These are
attachments, not execution or conformance certificates.

The checker preserves four negative fixture diagnostics (duplicate identity,
invalid nested tree, wrong event type, stale reply claim). Five historical
mutant intents are re-applied to the extracted consumers: four are killed by
type/proof failures, while nested raw duplicate identity compiles and is killed
by the independent trace. Two generic gate mutants are proof-killed: command
leak on invalid view, and unconditional all-error publication. A productive
accepted witness plus a proposed command on the invalid-view candidate appear
in `CoreProofs.lean`.

## Limits

This is a pure model and source package. It provides no scheduler, renderer,
effect executor, host ABI, Wasm/browser/native artifact, loader, real reload
activation or target conformance proof. The sample snapshot frontier rejects
reused live keys but cannot attest historical provenance of externally supplied
snapshots. Row tickets in the extension have local semantics only; owner/keypath
host addressing and global temporal child guarantees remain open.

The proof audit is a logical axiom check. Lean compilation/evaluation also
depends on stock Lean compiler/runtime/Std, generated native code and the host.
Representative imported String operations have `extern`-backed stock
implementations (for example UTF-8/string data operations); no exhaustive
transitive execution-trust inventory is claimed. The example's `String.toNat?`
uses stock Lean parsing semantics and is not a decimal byte codec.
