# Provisional typed-view API sample gate

2026-11-10. This bounded M4/pre-fanout experiment supplies Lean-authored semantic
views and checked counter, form, and dynamic keyed-list samples. It does not freeze
M0/M1/M2/M4 or establish a renderer, scheduler, platform support, or the complete
pre-fanout gate. It follows the architecture's pure named-event and first-order
canonical-state requirements and extends the earlier single Panel macro.

Run from the repository root:

```sh
python3 experiments/view-api/check.py
```

The default compiler is the existing stock Lean 4.35.0 installation under
`/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean`;
`LEAN=/absolute/path/to/lean` overrides it. No download, global toolchain mutation,
or historical contract/composition-suite rerun is needed. The checker emits
`experiments/view-api/evidence/checks.json`, exact source hashes, compiler version,
behavior/elaboration output, eight named axiom audits, and six negative logs.
The `.olean` is a local reproducible build product, not a runtime delivery receipt.

## Inspectable API and composition

`ViewApi.lean` defines `View Event Field`, typed `ButtonProps Event` and
`InputProps Field`, `Identity`, `KeyedChildren`, and `CheckedView`. Button bindings
store named event values. Inputs store named field values; a pure dispatcher maps
field plus incoming text to an event. No retained node or app state contains a
function, IO action, host handle, or foreign logic. `View.map` executes pure event
and field injection while building a tree; its mapping functions are not retained.
`app` composes all three sample trees into one `AppEvent`/`AppField` tree.
`checkedApp` proves the composed tree passes recursive identity validation.

The compiling surface includes `<Text value={...}/>`, `<Button props={...}/>`,
`<Input props={...}/>`, `<Group>{...}</Group>`, and
`<Keyed children={...} unique={...}/>`; these Lean macros expand to inspectable
constructors/smart constructors. This is intentionally a small TSX-like Lean
surface, not TypeScript parsing, general attribute elaboration, or finished IDE
source mapping/diagnostics.

Lean's nested-inductive restrictions rejected a direct dependent uniqueness proof
over recursive child pairs. The working representation keeps an inspectable
`rawKeyed` constructor and a separate proof-carrying `KeyedChildren` smart boundary.
`View.valid` recursively checks every raw keyed sibling list, including beneath
groups; `CheckedView` is the provisional renderer entry contract. A future renderer
must consume checked trees or perform the same validation, never assume arbitrary
raw constructors satisfy identity contracts. `keyed_unique` proves the smart
boundary's property, and `map_keys` proves event/field injection preserves root keys.
The invalid-tree fixture prevents treating nested unchecked duplicates as valid.

## Sample contracts and witnesses

| Sample | State, events, errors | Productive and adversarial evidence |
| --- | --- | --- |
| Counter | `count ≤ 10`; `increment`; `cap` | Increment 0→1; cap denies increment at 10; preservation theorem; invalid state 11 cannot elaborate. Button disabled state is presentation, while transition admission enforces the cap. |
| Form | String draft, optional proof-carrying nonempty submitted `Name`; `edit String`, `submit`; `required` | Field routing edits to Ada and submission succeeds; empty submit is denied; commit of any error returns the entire original state. A submitted empty `Name` cannot elaborate. |
| Keyed list | Canonical rows with unique natural keys, owner and lifetime; `remove key`, `reverse`, `append key label`; `duplicate` | Reorder [1,2]→[2,1], remove→[2], append→[1,2,3]; duplicate append denied. Child identity is `(owner,lifetime,key)` independent of position/label. `identity_stable` proves stability when owner/lifetime agree. Duplicate sibling identity proof fails. |

Wrong button props and a form event assigned to a counter button fail elaboration
with the expected type names in the diagnostics. Six failures are required,
not accepted merely because the compiler exited unsuccessfully. Inline kernel
examples establish sample behavior; `#eval` additionally emits 1, denied false,
submitted Ada, reordered [2,1], and duplicate false. The checker records eight exact
named audits and rejects `sorryAx`; emitted closures use only stock Lean logical
axioms (`propext`/`Quot.sound` where reported), with no user axioms or
`native_decide`. These are model checks, not compiled/native/Wasm conformance.

## Integration constraints still open

The reference composition model remains canonical: errors preserve the prior
store, views derive from committed state, and identity uses owner/lifetime context.
This standalone frontend deliberately does not import or replace that experiment's
runtime/state interfaces. Counter semantics are repeated narrowly to exercise the
new view contract; this is not an integration/refinement theorem against
`Composition.State`. A frozen read/event/owner interface is needed before merging
those models. App event injection demonstrates tree composition, not an integrated
app transaction machine or cross-module atomic publication.

Sibling uniqueness is local to a keyed group. Hierarchical parent paths, global
handle addressing, reuse after removal/reinsertion, incarnation allocation,
independently owned child stores, stale event admission, and disposal remain
integration obligations. Row keys must not be silently recycled for a distinct
logical child; this sample does not allocate keys or prove temporal non-reuse.
It retains no independent per-child mutable state. No scheduler, keyed diff,
backend patch protocol, or HMR mechanism is supplied.

Form validation means exactly nonempty string, not trimming, Unicode normalization,
length/business rules, or asynchronous submission. No backend I/O occurs. Draft
strings represent acknowledged model input only. Host-local draft/selection,
composition/IME sequencing, version acknowledgment, reconciliation, synchronous
feedback/default-action handling, focus, accessibility, and secure event decoding
remain explicit M5 obligations; round-trip or native/browser behavior is untested.
Typed event payloads alone do not validate untrusted host messages. Language-source
mapping, editable text conformance, cold-agent repair costs, async/migration/context
samples and other parent gate work remain separate evidence.
