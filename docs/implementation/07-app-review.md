# Independent bounded app review

2026-11-10. Sol review/test implementation, no children. Originals and historical
receipts were read without modification. Owned output is `experiments/app-review/`
and this document. Reproduce from repository root:

```sh
python3 experiments/app-review/check.py
```

Stock Lean 4.35.0 from
`/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin` was used.
No downloads, global changes, host access, commits or PRs. Local `.olean` files
are elaboration products, not target-runtime receipts. The directory occupies
approximately 11 MB including five isolated source-copy mutants and local builds.

## Executed independent oracle

[Trace.lean](../../experiments/app-review/Trace.lean) is one sequential state-threaded
trace. All domain transitions enter `receive`, hence `Wire → decode → hostStep →
step → view`. Expectations are literal requirements (not calls to `send`,
`prepare`, or the app's demonstration states). `accepted` checks both recursive
view validity and existence of a checked view. Each of nine denials checks its
exact error, zero commands, and the entire state's derived representation against
the prior state. This compares every stored data field; proof fields have no
runtime content. It is an executable finite oracle, not a general equality theorem.

Sequence: empty submit denial; edit Ada and successful submit; ten wire increments;
cap denial at 10; reverse to [2,1]; delete 1 with frontier 3 retained; reject reuse
of 1; append 3 with frontier 4; issue ticket ((7,0,0),1), query Ada; remove row 3
while the request remains pending and its ticket unchanged; reload to (7,0,1);
reject the old ticket in a current-epoch envelope; reject old-epoch increment;
route an old field and reject its epoch through wire edit; issue new ticket
((7,0,1),2); accept current reply 42; reject malformed natural, wrong arity and
unknown tag. The old-field check uses `route` to obtain the epoch and encodes its
known edit payload; this is not a general Event-to-Wire codec test.

[trace.log](../../experiments/app-review/evidence/trace.log) records the successful
trace. [checks.json](../../experiments/app-review/evidence/checks.json) records
exits, exact diagnostic requirements and hashes of the app, view dependency,
original checker/audit, independent runner and oracle. It does not hash the
compiler binary or certify execution correspondence of Lean's evaluator.

## Five isolated mutation challenges

Copies preserve original proofs/examples, with exactly one changed source span
per mutant. No mutation touches the original sources. The runner rejects missing
modules, unknown identifiers and syntax failures; it requires the property-specific
diagnostics below. Compiler recovery messages mentioning `sorry` in failed copies
are not admitted proof receipts.

| Seed | Actual kill and intended property |
| --- | --- |
| bound11 | ViewApi line 55 cannot put evidence `count + 1 ≤ 11` into `Counter.State.bounded : count + 1 ≤ 10`. The cap-at-10 example also fails. Strengthened state type prevents construction of the bad candidate. |
| rollbackcommandsleak | App line 117, `rejection_atomic`, reduces to False under `prepare s e = error err`; adding fetch to error commit contradicts zero-command equality. `stale_epoch`, `stale_ticket` and concrete denial examples also fail. |
| staleepochaccept | App line 120, `stale_epoch`, cannot establish the stale rejection under `e.epoch ≠ s.epoch` when preparation ignores the epoch. The concrete old-epoch example also fails. |
| rawkeyedduplicates | Mutated app and dependency compile successfully. A nested raw keyed list has duplicate identity (7,0,99); the host gate rejects the otherwise productive Ada edit. Independent trace fails precisely `edit: rejected`. This checks validation below Group, not only root keys. |
| emptyformaccepted | ViewApi line 78 has `draft = "" ⊢ False` when constructing `Name.nonempty`; the empty-submit denial example also fails. The type prevents producing an accepted empty name. |

All five logs are under
[evidence](../../experiments/app-review/evidence/checks.json), named after each
seed. Four kills are proof/type protection, one is executable behavioral failure;
this is not five compiled runtime mutants or an exhaustive mutation score.

## Proof and checker review

The independently rerun audit matches exactly, in order:
`initial_keys`, `initial_bound`, `preserved_keys`, `preserved_bound`,
`rejection_atomic`, `stale_epoch`, `stale_ticket`, `adapter_keys`, `adapter_owner`,
`adapter_counter`, `identity_stable`, `migration_keys`, `migration_bound`,
`host_rejection_atomic`, `accepted_view_valid`, `restore_rejected`, `decode_atomic`,
`allocated_row`. All are qualified by `AppSlice`. The runner enforces the exact
list and transitive axiom allowlist `{propext, Quot.sound, Classical.choice}`.
[audit.log](../../experiments/app-review/evidence/audit.log) contains the actual
closures: Classical.choice occurs only in decode_atomic; no sorryAx or native
axiom is admitted. view_keys is outside the 18-name audit.

No high-severity bounded behavior defect was found. Actual limits:

- Preservation and migration uniqueness/bound statements project proof fields of
  an already well-formed State. Migration premises are unused in those statements;
  they are not independent validation-adequacy proofs.
- `rejection_atomic` and `host_rejection_atomic` require preparation to fail.
  `accepted_view_valid` requires host acceptance. They neither prove every view
  valid nor guarantee productive success. The independent productive trace and
  duplicate-view mutation challenge those vacuity risks for this finite scenario.
- Invalid-view rollback has explicit whole-state/zero-command code but no separate
  general audited atomicity theorem. The duplicate mutation establishes rejection
  of a productive step; it does not separately test a command-producing candidate
  with invalid view.
- `stale_ticket` assumes unequal current ticket; it does not itself prove reload
  makes every old ticket unequal. Identity stability assumes equal owner/lifetime.
  Resource ownership here is app ownership; deletion does not revoke the app
  request. No independently owned row resource/lifetime or disposal is modeled.
- `allocated_row` proves live keys lie below frontier. No general accepted-step
  frontier monotonicity/history theorem exists, and supplied snapshots cannot
  attest historical allocation provenance.
- The original checker checks 18 audit lines and absence of sorryAx, rather than
  exact names/allowlist. This review adds those checks locally without modifying
  that checker. This is a tooling-hardening opportunity, not evidence that its
  actual current 18 closures contain forbidden axioms.

## Gate disposition

The bounded pure app slice is ready for a separate cold AUTHORING exercise.
The independent coherent oracle and five seeded challenges are complete.
Pure-core library extraction remains provisional and should follow successful
cold authoring and architectural integration review. This review does not freeze
interfaces or pass the full framework/pre-fanout gates. No browser, native,
Wasm delivery, scheduler, HMR, renderer, external request interpreter or runtime
conformance result is claimed.
