# Actual Session T7: bounded parent acceptance

2026-11-10. Accepted for the exported pure Session transition and the stated decoded Entry rejection lift. No C-copy, physical DOM, host scheduling, OS input method or whole-framework proof follows.

## Evidence checked

Parent inspected the predicates and exported statements in SessionProperties, including actual recursive `runTrace`, its installed-state rule, command-ID bounds, matching-ack evidence, envelope/phase admission and decoded Entry installation. The trace calls actual `Session.step` at each request, carries its returned state and includes preflight, rejected and internal-fault deliveries. It does not receive an external Machine trace, handler oracle or capacity-success premise.

The owner receipt is `packages/lakeport-web/evidence/session-properties.json`, SHA256 `18fff5cfd97497df1fdec3055ee060a34f8c88e69a5db308edcd1529012d1ae2`. Parent verified all116 recorded source/artifact/receipt bindings, independently rebuilt the exact proof source against verified retained dependencies, and reran the66 named builtin axiom audits. Every exact per-subject set matches the owner receipt and is a subset of propext/Classical.choice/Quot.sound. The rebuilt proof olean is byte-identical to the owner's (`50f70bc43cb7a1a09c9e193a4a04ef3fb7ee04c8beec2fee4e1892d309809b9e`). No upstream source, accepted checker, runtime artifact or owner receipt was changed.

Parent receipts and retained outputs are in `experiments/session-t7-parent-review/verification.json`; `check.py` reproduces the bounded verification. The owner rebuilt nine named modules; parent rebuilt only SessionProperties and copied the eight exact named dependency oleans and their available sidecars into an isolated namespace. Reused inherited artifact inventories are not a claim of a full dependency rebuild or a fully observed file-open closure. Parent additionally hashed five available visibility/IR sidecars; these were not bound in the owner's main-olean inventory. No source-correspondence theorem for the compiler/cache is claimed.

## Accepted claims

- Actual Session rejection preserves the entire prior state and returns zero operations and issued commands; preflight/internal faults retain prior state.
- NoCommit preserves domain and presentation commit ID and issues no commands, while permitted presentation/text protocol changes remain distinct.
- Retired states absorb requests; the release watermark is monotone.
- Nonempty issuance requires a matching admitted epoch/transport sequence, awaiting phase, generation/commit, and held batch. Issued commands are exactly its stamp; success clears held and enters Idle.
- Command IDs are unique over arbitrary recursively installed pure Session traces.
- A successfully decoded Entry request whose Session result is rejected installs the exact prior state when returning that reply. This is the stated decoded rejection theorem, not an unstated full raw-byte Entry trace theorem.

The model's `.copied` constructor denotes a prepared pure delivery that the trace installs. C publication iff complete positive copy remains a separate ABI/runtime obligation, with review57's bounded evidence. The two owner false-conclusion negatives were inspected, not rerun here; they are proof rejection checks, not executable semantic mutant kills. Production Session, Entry, C and browser sources are unchanged, so no new runtime evidence is inferred from the additive proof rebuild.

## Preserved setup failures

The first parent attempt failed before proof compilation because a newly created namespace root hid Entry in the later library root. A second failed because Lean4.35 required `.olean.server` alongside a copied `.olean`. Both scripts/logs are retained under `historical/`; neither receives theorem or mutant credit. The corrected run copies explicitly named dependency modules and available sidecars, validates hashes, compiles the proof and repeats the exact audits successfully.

Remaining framework gates include Session2/App producer publication and readiness, coordinator internal held-copy/Go integration, reload, raw-byte end-to-end trace correspondence beyond the stated lift, broad browser/platform coverage and OS input methods. Existing model/runtime trust inventories remain in force.
