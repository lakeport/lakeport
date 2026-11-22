# Driver campaign v3 — behavioral mutation campaign + Phase B proof kills (Workstream 3)

Status: **complete-unexplained-survivors-0** — focused development evidence, unaccepted. Model/campaign evidence only; not a runtime conformance receipt or acceptance.

## Inputs

| Record | sha256 |
|---|---|
| `supervisor/evidence/driver-campaign-plan-v3.json` (plan, freeze 1) | `993d642bbbd4fc808f36d4701e17e96421484c74229597ae81e66ddf1d57d2db` |
| `supervisor/evidence/driver-campaign-v3-behavioral.json` | `5d105c510e4e86b7515114fdcb567f036228647fedde0f112b6888f8a506f867` |
| `supervisor/evidence/driver-campaign-v3-phase-b.json` | `04da90fcd3f21e5c9189281a2e7b1c55f146f4250aa674cb5af0560c64a18305` |
| `supervisor/evidence/driver-public-audit-v3.json` | `199c4021afb35481e062e345a044f4d22b8c99227e94546fe6cbcc0ad5ec105e` |

Runtime extract (theorems stripped, verified block-wise): DriverTypes (control_reply_no_effects), DriverQueries (pending_key_exact), DriverProfile (boot_profile_valid,offer_profile_exact), DriverCore (finish_broker,dispositions_admitted_old), DriverState (—), DriverCalls (—), DriverReceive (—), DriverAdvance (—).

## Baseline

61 rows (55 checked-boot, 6 raw-state unit), **61 PASS**, harness exit 0, failing none, missing none.

## Tallies (strictly separated)

| behavioral_kills | proved_equivalent_defense_in_depth | unexplained_survivors | total |
|---|---|---|---|
| 43 | 6 | **0** | 49 |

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
| M20-adopt-drops-fault-state | designated | D-EX3, D-AD9 | — |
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
| M09-resume-ignores-liveness | LakeportSession.Supervisor.Driver.boot_trace_pending_keys_exact | True | RU-M09 | DriverQueries (pending_key_exact) |
| M11-ack-reissue-ignores-budget | LakeportSession.Supervisor.Driver.ack_waiting_or_ready_below_max | True | RU-M11 | DriverAckRequests (retry_ack_call_request) |
| M15-copy-failure-token-unchecked | LakeportSession.Supervisor.Driver.public_copy_slot_exact | True | RU-M15 | DriverCopyKeepFailure (fail_other_copy_kept) |
| M26-accept-retains-delivery-record | LakeportSession.Supervisor.Driver.boot_trace_accept_delivery_filter_redundant | True | RU-M26 | DriverAdvanceAcceptDelivery (accept_call_drops_replied_delivery) |
| M35-stale-snapshot-activation | LakeportSession.Supervisor.Driver.boot_trace_snapshot_matches | True | RU-M35 | DriverAdvanceSelection (activate_target_some) |

### Unexplained survivors

None.


## Notes

- **M20-adopt-drops-fault-state** — v3 designated kills D-EX3 + D-AD9 (parent disposition); D-EX5 is blocked earlier by the stale input flight.

## Interpretation limits

- Expectations are hand-written protocol literals from the frozen plan; refinements of v1 to-confirm rows were derived by analysis before any baseline run (see plan `v2_refinement`). Raw-state unit rows are unreachable by checked boot and are never counted as protocol traces.
- Phase B rebuilds the real proof DAG against the mutated source in topological order and stops at the first failing module; it shows the cited proof closure cannot be typechecked with the mutation, not that every downstream module fails.
- No physical host/app liveness, runtime conformance or acceptance claim.

