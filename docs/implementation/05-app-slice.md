# Bounded integrated app slice

2026-11-10. `experiments/app-slice/App.lean` composes the typed-view counter,
form and keyed list with one app-owned asynchronous read resource and a checked
snapshot migration. This is an executable pure Lean model, not a renderer,
scheduler, native/Wasm delivery, working HMR, or completed pre-fanout gate.

Run from the repository root:

```sh
python3 experiments/app-slice/check.py
```

The checker defaults to stock Lean 4.35.0 at
`/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean`;
`LEAN=/absolute/path/to/lean` overrides it. It compiles the existing
`experiments/view-api/ViewApi.lean` dependency into the slice's local `.build`,
then the app, audits and negative fixtures. It does not modify dependency sources,
download tools or change global configuration. Local `.olean` files are build
products, not deployed runtime receipts.

## Public interfaces and authority

All symbols below are in `AppSlice` unless qualified otherwise.

| Interface | Contract and limits |
| --- | --- |
| `State`, `initial` | One canonical first-order store: counter, form, rows, uniqueness proof, `nextKey` frontier and proof that every live key is below it, epoch, resource serial/pending/answer. No retained closures, host handles or IO. |
| `Epoch`, `Ticket`, `current` | Owner/lifetime/reload plus request serial identify the app-owned resource. A request increments serial, clears the answer and emits `Command.fetch ticket query`; a reply needs the current ticket and `pending = true`. |
| `Action`, `Event`, `Field`, `route` | Named counter/form/rows/request/reply/reload actions. Events and form fields carry the epoch of the view that created them; field routing preserves it. |
| `prepareRows`, `prepareAction`, `prepare`, `commit`, `step`, `send` | Pure candidate construction and local commit. `prepare` checks event epoch; errors retain the entire input state and issue no commands. `send` stamps the current epoch for model examples; it must not replace stale host-event admission. |
| `listState`, `view`, `checkedView` | Reconstruct adapter state and semantic tree from canonical state. List ownership comes from the app epoch. `checkedView` returns a proof-carrying tree only after recursive validation; it can return `none`. |
| `hostStep` | Required publication gate: rejected transitions remain rejected; otherwise validate the candidate view. Invalid view restores the entire original state, suppresses commands and returns `viewInvalid`. Internal `step` alone does not enforce this gate. |
| `Snapshot`, `snapshot`, `migrate`, `restore` | Schema-1 plain-data snapshot preserves count, form, rows and allocator frontier. Migration validates count ≤10, unique keys, live keys below frontier and nonempty submitted name. Restore uses the current owner/lifetime and increments reload epoch, clears pending/answer/serial, validates the view and retains old state on failure. |
| `Wire`, `decode`, `receive`, `Boundary` | Exact tag/arity and natural-number parsing of an already structured transport record, then `hostStep`. Decode failure preserves state and emits no commands. This is not a byte codec, authentication or secure host protocol. |

Wire tags are `counter.increment`, `form.edit`, `form.submit`, `rows.reverse`,
`rows.remove`, `rows.append`, `resource.request`, `resource.reply` and
`lifecycle.reload`. `Command.fetch` is the only command. It describes a read;
there is no interpreter or actual external request. Command values cannot be
used as actions (the `WrongAction` negative fixture checks this distinction).

Rows append only at exactly `nextKey`, advancing it by one; removal and reversal
retain the frontier. This rejects deletion followed by re-adding an old key.
Snapshot retention of the frontier prevents its accidental reset on normal
snapshot/restore. Migration validates the supplied frontier, but cannot prove the
historical provenance of an arbitrary externally supplied snapshot. Neither the
current rows nor this invariant stores a history of every allocated key.

## Checked behavior and trace boundary

The source contains kernel-checked examples and `#eval` outputs for this coherent
scenario: initial epoch `(7,0,0)`, keys `[1,2]`, frontier 3; route/edit the name to
`Ada`, submit it, increment count to 1, request a read with query `Ada`, then
accept its current ticket with answer 42. A second request uses serial 2 and
rejects the first ticket. Reload schema 1 advances reload epoch and rejects the
old ticket; events carrying the old epoch are rejected independently. Schema 2
is rejected. Counter increment at 10 and empty form submission preserve state.

The boundary path is `Wire → decode → Event → hostStep → step → view validity →
Boundary`. Existing evaluations directly exercise `receive` for an accepted
`form.edit`, malformed natural input and wrong arity; transition examples exercise
the remaining scenario through `step`/`send`, and `hostStep` directly exercises
cap rejection, reused-key command suppression and the accepted answer. A reversed
list has keys `[2,1]` and a successful `checkedView`. These are checked constituent
witnesses, not a single end-to-end transport trace or implementation conformance
theorem. That distinction matters for the next independent trace oracle.

Deletion of key 1 then append at frontier 3 yields `[2,3]` and frontier 4;
re-adding key 1 rejects with `keyReuse`. Snapshot migration retains frontier 4.
Counter 11, duplicate snapshot keys, empty submitted name and invalid allocator
frontier reject. Restore of the valid snapshot advances reload and retains the
frontier. Identity `(owner,lifetime,key)` is stable across reversal under matching
owner/lifetime assumptions. Rows do not own independent local state, resource
tickets or lifetimes; no row-owned asynchronous guarantee follows.

## Evidence and proof scope

[checks.json](../../experiments/app-slice/evidence/checks.json) records successful
dependency/app/audit checks, seven intended negative exits and SHA-256 hashes of
all 11 source inputs including the checker and view dependency. During interrupted
task recovery all 11 current hashes matched; existing completed evidence was
preserved without rerunning or overwriting it. The receipt does not hash compiler
binaries, `.olean` output or logs and is not signed supply-chain attestation.

The [audit log](../../experiments/app-slice/evidence/audit.log) names exactly:
`initial_keys`, `initial_bound`, `preserved_keys`, `preserved_bound`,
`rejection_atomic`, `stale_epoch`, `stale_ticket`, `adapter_keys`, `adapter_owner`,
`adapter_counter`, `identity_stable`, `migration_keys`, `migration_bound`,
`host_rejection_atomic`, `accepted_view_valid`, `restore_rejected`, `decode_atomic`
and `allocated_row`. Their emitted transitive axiom closures contain only stock
Lean `propext`, `Quot.sound` and, for `decode_atomic`, `Classical.choice`; several
are axiom-free. No audited closure contains `sorryAx` or a native decision axiom.
`view_keys` is checked during app elaboration but is not one of the 18 audits.

The seven diagnostic-checked failures are `InvalidCount`, `DuplicateKeys`,
`InvalidAllocator`, `StaleReplyAccepted`, `ReusedKeyAccepted`, `WrongAction` and
`BadMigrationAccepted`. These discriminate specific bad claims, not all possible
mutations. The checker counts 18 audit lines and rejects `sorryAx`; it does not
itself compare the names against an independent expected list or enforce an axiom
allowlist. The exact names/closures above come from inspection of the saved log.

Preservation of bound and uniqueness uses the proof-carrying `State` type;
migration preservation theorems likewise project its fields. `allocated_row`
extracts the frontier invariant. There is no general temporal theorem that every
accepted transition monotonically advances the frontier, nor a general theorem
that every state produces a valid view. `accepted_view_valid` instead proves the
host gate's accepted-output property. `host_rejection_atomic` covers transition
rejection; invalid-view rollback is explicit in `hostStep` but has no separately
named audited atomicity theorem. No relation to the earlier composition model,
physical publication, external cancellation, fairness or progress is proved.

## Next bounded extraction candidates

After independent trace-oracle and seeded-mutant challenge, then cold app
authoring, candidates for pure-core extraction are epoch/ticket admission;
candidate/commit and checked-publication boundaries; first-order named
event/command types; allocator/snapshot validation; and adapters deriving typed
views from canonical state. These remain provisional interfaces. The app-specific
counter/form/list behavior should remain an example consumer. No extraction,
renderer, native/Wasm build, scheduler or HMR work is claimed by this slice.
