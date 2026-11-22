# Driver campaign v2 — behavioral mutation campaign + Phase B proof kills (Workstream 3)

Status: **BLOCKED-unexplained-survivors** — focused development evidence, unaccepted. Model/campaign evidence only; not a runtime conformance receipt or acceptance.

## Inputs

| Record | sha256 |
|---|---|
| `supervisor/evidence/driver-campaign-plan-v2.json` (plan, freeze 2) | `9be1f691ad91771bad0e05281ba947b5d105533c34a252f67aa7d0dc79e63d1f` |
| `supervisor/evidence/driver-campaign-v2-behavioral.json` | `a7d0dfe288485df2c2c92f8fee6aebbd840cff33b402daea22cb0a9a61d01dc0` |
| `supervisor/evidence/driver-campaign-v2-phase-b.json` | `ebd88236bcee0bd6ba941c64e44f62e53ed163a1fa3b342b67d25bb07e004e60` |
| `supervisor/evidence/driver-public-audit-v2.json` | `af640c169c21d8ae2e742e65167013a1eb29cf700e15074bb10777f77f9cbd40` |

Runtime extract (theorems stripped, verified block-wise): DriverTypes (control_reply_no_effects), DriverQueries (pending_key_exact), DriverProfile (boot_profile_valid,offer_profile_exact), DriverCore (finish_broker,dispositions_admitted_old), DriverState (—), DriverCalls (—), DriverReceive (—), DriverAdvance (—).

## Baseline

60 rows (55 checked-boot, 5 raw-state unit), **60 PASS**, harness exit 0, failing none, missing none.

## Tallies (strictly separated)

| behavioral_kills | proved_equivalent_defense_in_depth | unexplained_survivors | total |
|---|---|---|---|
| 43 | 4 | **2** | 49 |

Designation gaps (survived the designated row, killed only by other frozen checked-boot rows; counted as behavioral kills with `kill_basis` recorded, flagged for disposition): M20-adopt-drops-fault-state.

### Behavioral kills

| Mutant | Basis | Killed by | Other failing checked-boot rows |
|---|---|---|---|
| M01-zero-ack-admitted | designated | D-PA1 | — |
| M02-zero-copy-admitted | designated | D-PA2 | D-PA5 |
| M03-nonmember-input-admitted | designated | D-PA3 | — |
| M04-control-grant-effectful | designated | D-PA6 | — |
| M06-offer-profile-unchecked | designated | D-PA5 | — |
| M07-duplicate-host-ack-restarts | designated | D-AK2, D-AK4 | — |
| M08-resume-unscoped | designated | D-AK7, D-AK8, D-CP5 | D-AK12, D-EX1 |
| M10-ack-reissue-without-resume | designated | D-AK5 | — |
| M12-rejection-never-exhausts | designated | D-EX1, D-EX2 | — |
| M13-rejection-always-exhausts | designated | D-AK3, D-CP2 | D-AD11, D-AD3, D-AD4, D-AD5, D-AD8, D-AK10, D-AK11, D-AK4, D-AK5, D-AK6, D-AK8, D-AK9, D-CP1, D-CP10, D-CP3, D-CP4, D-CP5, D-CP6, D-CP7, D-DV1, D-DV2, D-DV3, D-EX1, D-EX2, D-EX4, D-PF1, D-PF2, D-PF3, D-SC3 |
| M14-copy-failure-immediately-ready | designated | D-CP2, D-CP4 | D-AD11, D-CP3, D-EX2 |
| M16-copy-reselect-other-origin | designated | D-CP10 | — |
| M17-trap-ignored | designated | D-EX3 | — |
| M18-remount-timeout-parks-refused | designated | D-EX4 | — |
| M19-contract-fault-as-rejection | designated | D-EX3, D-EX5 | D-AD9, D-EX4 |
| M20-adopt-drops-fault-state | non-designated frozen checked-boot rows | — | D-AD9, D-EX3 |
| M21-unpause-clears-unknown | designated | D-PF1 | — |
| M22-unpause-clears-completions | designated | D-PF2 | — |
| M23-revert-keeps-candidate-profile | designated | D-PF3 | — |
| M24-delivery-never-invalidates | designated | D-DV2 | D-AD5 |
| M25-delivery-always-drops-candidate | designated | D-DV1 | D-AD3 |
| M27-adopt-retains-stale-ack | designated | D-AK11 | D-AK12 |
| M28-drain-chain-unbounded | designated | D-SC1 | D-SC2 |
| M29-input-no-drain-refill | designated | D-SC2 | — |
| M30-abandon-cut-with-flight | designated | D-SC3 | — |
| M31-nonmember-observer-admitted | designated | D-PA4 | — |
| M32-ack-reissue-reuses-token | designated | D-AK9 | D-AK10, D-EX1 |
| M33-copy-reissue-reuses-token | designated | D-CP6 | D-EX2 |
| M34-selector-seam-skip | designated | D-AD1 | D-AD4, D-AD6, D-AD9 |
| M36-cut-preempts-ordinary | designated | D-AD3 | — |
| M37-ordinary-preempts-activation | designated | D-AD4 | — |
| M38-validated-hold | designated | D-AD5 | — |
| M39-revert-with-flight | designated | D-AD6 | D-AD1 |
| M40-abandon-with-flight | designated | D-AD7 | D-AD2 |
| M41-skip-dead-cut | designated | D-AD8 | — |
| M42-advance-two-steps | designated | D-AD8 | — |
| M43-measure-flat | designated | D-AD8 | D-AD9 |
| M44-abandon-noop | designated | D-AD8 | — |
| M45-skip-revert | designated | D-AD9 | — |
| M46-ignores-drain-budget | designated | D-AD10 | — |
| M47-ignores-backoff | designated | D-AD11 | — |
| M48-ignores-capacity | designated | D-AD12 | — |
| M49-stop-mutates | designated | D-AD11 | — |

### Proved-equivalent defense in depth (never counted as behavioral kills)

| Mutant | Checked-boot equivalence theorem | Survives boot rows | Raw unit kill | Phase B first failure |
|---|---|---|---|---|
| M05-peek-control-unchecked | LakeportSession.Supervisor.Driver.boot_trace_control_flight_zero | True | RU-M05 | DriverPublicSlots (public_peek_call) |
| M11-ack-reissue-ignores-budget | LakeportSession.Supervisor.Driver.ack_waiting_or_ready_below_max (DriverAdvanceAckBound) | True | RU-M11 | DriverAckRequests (retry_ack_call_request) |
| M15-copy-failure-token-unchecked | LakeportSession.Supervisor.Driver.public_copy_slot_exact (DriverPublicSlots) with the kernel copyFailed guard (copying token must equal the replied token) | True | RU-M15 | DriverCopyKeepFailure (fail_other_copy_kept) |
| M35-stale-snapshot-activation | LakeportSession.Supervisor.Driver.boot_trace_snapshot_matches (DriverAdvanceEquivalence) | True | RU-M35 | DriverAdvanceSelection (activate_target_some) |

### Unexplained survivors

- **M09-resume-ignores-liveness**: ['checked-boot equivalence theorem missing or partial']
  - survives checked-boot rows: True; raw unit RU-M09 killed: True; Phase B: proof-killed at DriverQueries
  - frozen equivalence citation: PENDING: boot_trace_pending_keys_exact (pendingRetryKeys = waitingKeys on every checked-boot trace); planned additive module. If not delivered, M09 is reported as an unexplained survivor.
- **M26-accept-retains-delivery-record**: no checked-boot row failed

## Survivor and gap analysis

- **M09-resume-ignores-liveness** — Pre-registered in plan v2 as proved-equivalent candidate with PENDING theorem. Survives all checked-boot rows, killed by RU-M09, Phase B kill at DriverQueries.pending_key_exact. Missing: a checked-boot theorem that every waiting retry key is live (pendingRetryKeys = waitingKeys); requires a new per-event invariant (record binding = core binding; records imply not barred/not paused; barrier implies only an evidenced ack record; a drain record implies a non-empty observer queue, no awaited publication and no input/delivery/ack flight). Not delivered.
- **M26-accept-retains-delivery-record** — Discovered at execution (not anticipated by v1/v2 plans): the designated row D-DV3 passes because adoptCore already drops the delivery record when the accepted delivery reply records the delivery (deliveryLive becomes false), so acceptCall's delivery filter is dominated on boot traces. Analysis says proved-equivalent candidate, but no frozen raw-state unit row, no Phase B run and no checked-boot theorem exist; it is NOT reclassified post hoc.
- **M20-adopt-drops-fault-state** — Designation gap: survives designated D-EX5 (the stale input flight still blocks the next input), killed by frozen checked-boot rows D-EX3 (ack evidence retained after trap fault) and D-AD9 (activation flight retained after patch fault).

## Interpretation limits

- Expectations are hand-written protocol literals from the frozen plan; refinements of v1 to-confirm rows were derived by analysis before any baseline run (see plan `v2_refinement`). Raw-state unit rows are unreachable by checked boot and are never counted as protocol traces.
- Phase B rebuilds the real proof DAG against the mutated source in topological order and stops at the first failing module; it shows the cited proof closure cannot be typechecked with the mutation, not that every downstream module fails.
- No physical host/app liveness, runtime conformance or acceptance claim.

