# Driver public consequences, whole-driver audit and campaign preparation (Workstream 3)

Status: **focused development, unaccepted.** Model proofs plus one concrete
checked-boot trace witness. Nothing here is a runtime conformance receipt, a
whole acceptance, or evidence of host/application liveness. The mutation
campaign is **frozen, not executed**; it awaits parent disposition.

## 1. New additive modules (all `driver-focused-passed-unaccepted`, exit 0, empty `compile.log`)

No accepted Stage1/Stage2 core file, no existing `Driver*.lean`, no historical
receipt or checkpoint was modified. `supervisor/driver-check.py` changed only
by five new `DEPS` entries (pre-change backup sha256
`9e7dd344fd49f9a1a7650acb3e25761213335d48d12bce2df25ad0b79ab36eab`; current
`8e654498ab460a35c37ed25980eae0e532a957372fd6bcc8139bff06f26d2b54`).
No `sorry`, `native_decide`, `#eval` or `maxHeartbeats` in any new module.

| Module | Role | Source sha256 (prefix) | olean sha256 (prefix) |
|---|---|---|---|
| `DriverAckReadinessHistory` | ack analogue of managed readiness/bounds: attempt nonce < frontier, fresh reissue token, ready ⇒ actual scoped resume, repeated flying ⇒ fresh internal reissue after resume | ec498254564e2fb9 | 689ac898079584ff |
| `DriverPublicSlots` | `CheckedBoot`; non-barred targets for pending Flight and retained Copy; per-step directive target safety + broker replay; exact two-way slot ↔ kernel iff for ack/drain/delivery(+origin)/copy(+origin); idle records have no kernel call; exhausted records never waiting/resumable; resume port non-mutation; `peekCall` agreement (control ⇒ maxCommands = 0) | 2d2d637dffe2b1b5 | 5b4c0bcf94588b5c |
| `DriverPublicConsequences` | profile admission (boot/offer refuse zero ack/copy maxima and non-member grants) and health; duplicate hostAck / wrong remount leg exact stale; reservation availability; pause/cut/await/foreign/exclusive/candidate-slot; `invalidateCut` pre-cut survival vs cut drop; Go/commit/call/release lineage; full ack and managed retry history with bounds and provenance | 4487c22fb6d7b33b | 1a2f8938ce68fbbd |
| `DriverWholeWitness` | concrete `boot` → input → accepted → hostAck → rejected → resume → internal ack (nonce 2) → presented → copy → copyFailed → resume → copy (nonce 4) → copied/Go, plus zero-ack/zero-copy boot refusal and ack budget exhaustion; every check is `decide +kernel` over actual Driver functions; the public history/slot/Go theorems are instantiated on it (non-vacuity) | fd407269893c1628 | 6830882532783610 |
| `DriverWholeIntegration` | single root of the whole Driver DAG (only leaf in `DEPS`; 305 driver modules) + `whole_driver_productive` | 2ee79dd540f267fd | 6c37a0764e98487c |

Receipts: `supervisor/evidence/driver-<Module>.json` and the attempt named in
each (`supervisor/evidence/driver-attempts/<Module>/...`).

Interpretation limits: `Event.internal` intents are caller-chosen proof/model
inputs; `advance`/`nextInternal` do not exist (see B-01/B-02). Readiness
(`resume`) is a named external observation, not a capacity proof.

## 2. Axiom audit — `supervisor/evidence/driver-public-audit-v1.json`

Script `supervisor/driver-public-audit.py` (sha256
`ae6971f538703e13763f453ee73184ca0af0a0ec3355fd65064a3a2154d54729`) rebuilds the
pinned workspace exactly as `driver-check.py` (base manifest pin, every driver
receipt/edge/source/artifact hash), takes `/dev/shm/lakeport-pure-compile.lock`
then `supervisor/build.lock`, runs `lean -j1` with disk `TMPDIR`, and binds
`bin/lean` + 4 shared libraries before, after and before publish. It writes no
`driver-<Module>.json` (in particular not `driver-DriverWholeIntegration.json`).

- Result sha256 `34ca18382c677b0c227bdb9327e2ddf3684824248507e3bec8865b888e22bd26`;
  attempt `supervisor/evidence/driver-public-audit-attempts/1794420317367915192`.
- `#print axioms`: **128 theorems** = 69 in the five new modules + 59
  checked-boot `boot*` theorems across the DAG. Closures: 72 `[propext, Quot.sound]`,
  51 `[propext, Classical.choice, Quot.sound]`, 2 `[propext]`, 3 none.
- Whole-DAG environment cross-check: 2285 theorems in namespace
  `LakeportSession.Supervisor.Driver` (1769 source-declared + 516 generated);
  every source theorem present; `#print axioms` and enumeration agree.
- Violations outside {propext, Quot.sound, Classical.choice}: **0**; `sorryAx`: **0**.
- Finding (pre-existing, not changed): 11 earlier passed modules have non-empty
  `compile.log` (linter warnings, mostly unused simp arguments):
  DriverAckPendingCore, DriverCallAbsenceCore, DriverDispositionEvents,
  DriverExportRequests, DriverPatchFreeCore, DriverPatchFreePrepare (78),
  DriverPublication, DriverRetryCountRecovery, DriverSlotCallFrames,
  DriverSlotRecovery, DriverSlotReplyFrames. `driver-check.py` gates on exit
  code and stderr only, not stdout, so the "empty log" gate is not enforced by
  the helper; the audit records this list explicitly.

## 3. Frozen campaign plan — `supervisor/evidence/driver-campaign-plan-v1.json`

sha256 `a65fceeac2015c5f937ca3e5f43463f66a217607a8818737dc0a91a8f9f2c296`;
generator `supervisor/driver-campaign-plan.py` (verifies each anchor occurs
exactly once in the current executable Driver sources and records their
hashes; do not rerun after freeze unless parent re-freezes). **Not executed.**

Rules: expectations are hand-written protocol projections over literal
fixtures (requirements: `docs/implementation/39-session-coordinator.md`,
"Parent disposition of driver counsel"); none is computed by the implementation.
Execution compiles a theorem-stripped *executable extract* of DriverTypes,
DriverQueries, DriverProfile, DriverCore, DriverState, DriverCalls,
DriverReceive (only 6 top-level theorems removed, verified syntactically) plus a
harness whose step clauses equal `eventStep`; one anchored replacement per
mutant; baseline must pass all *frozen* rows; a baseline FAIL stops the campaign
for disposition (expectations are never edited to fit). Survivors are never
counted as kills.

Totals: 43 discriminators (32 frozen, 11 `to-confirm-at-baseline` where
reload/remount/drain fixture details need baseline confirmation), 33 mutants
(29 behavioral; 4 expected survivors needing disposition: M05 peek control
guard dominated, M11 ack budget guard dominated by `afterRejection`, M15 copy
token check equivalent by `public_copy_slot_exact`, M30 abandon-cut guard may
be dominated by the kernel), 2 blocked surfaces.

| Discriminator | Surface | Fixture | Required by mutants |
|---|---|---|---|
| D-00 | fixture | frozen | — |
| D-PA1 | profile-admission | frozen | M01 |
| D-PA2 | profile-admission | frozen | M02 |
| D-PA3 | profile-admission | frozen | M03 |
| D-PA4 | profile-admission | frozen | M31 |
| D-PA5 | profile-admission | frozen | M06 |
| D-PA6 | control-grant | frozen | M04 |
| D-PA7 | control-grant | frozen | — |
| D-AK1 | ack-retry | frozen | — |
| D-AK2 | ack-retry | frozen | M07 |
| D-AK3 | ack-retry | frozen | M13 |
| D-AK4 | ack-retry | frozen | M07 |
| D-AK5 | ack-retry | frozen | M10 |
| D-AK6 | ack-retry | frozen | — |
| D-AK7 | ack-retry | frozen | M08 |
| D-AK8 | ack-retry | frozen | M08 |
| D-AK9 | ack-retry | frozen | M32 |
| D-AK10 | ack-retry | frozen | — |
| D-AK11 | ack-retry | frozen | M27 |
| D-AK12 | ack-retry | to-confirm-at-baseline | M09 |
| D-CP1 | copy-retry | frozen | — |
| D-CP2 | copy-retry | frozen | M13, M14 |
| D-CP3 | copy-retry | frozen | — |
| D-CP4 | copy-retry | frozen | M14 |
| D-CP5 | copy-retry | frozen | M08 |
| D-CP6 | copy-retry | frozen | M33 |
| D-CP7 | copy-retry | frozen | — |
| D-CP8 | copy-retry | frozen | — |
| D-CP10 | copy-retry | to-confirm-at-baseline | M16 |
| D-EX1 | exhaustion | frozen | M12 |
| D-EX2 | exhaustion | frozen | M12 |
| D-EX3 | fault | frozen | M17, M19 |
| D-EX4 | fault | to-confirm-at-baseline | M18 |
| D-EX5 | fault | frozen | M19, M20 |
| D-PF1 | pause-frame | to-confirm-at-baseline | M21 |
| D-PF2 | pause-frame | to-confirm-at-baseline | M22 |
| D-PF3 | profile-swap | to-confirm-at-baseline | M23 |
| D-DV1 | delivery-cut | to-confirm-at-baseline | M25 |
| D-DV2 | delivery-cut | to-confirm-at-baseline | M24 |
| D-DV3 | delivery-cut | to-confirm-at-baseline | M26 |
| D-SC1 | cleanup | frozen | M28 |
| D-SC2 | cleanup | to-confirm-at-baseline | M29 |
| D-SC3 | cleanup | to-confirm-at-baseline | M30 |

Surface coverage requested by the workstream:
- Profile admission: D-PA1..PA7 / M01–M04, M06, M31 (zero ack, zero copy,
  non-member input/observer grant, effectful control grant, unchecked offer).
- Duplicate hostAck stale vs single-shot scoped resume (ack second leg and
  copyFailed backoff): D-AK2..AK12, D-CP2..CP6 / M07–M10, M13, M14, M16, M32, M33.
- Exhaustion parks visibly vs trap/timeout/malformed quarantine: D-EX1..EX5 /
  M12, M17–M20.
- Pause-frame preservation of appended unknown/completion across pending
  revert, and profile restore: D-PF1..PF3 / M21–M23.
- Delivery `invalidateCut` (loaded survives, cut invalidated) and delivery
  record cleanup: D-DV1..DV3 / M24–M26.
- Automatic seam activation and finite cleanup progression: **blocked —
  surface absent** (B-01, B-02: `advance`/`nextInternal` exist only as a
  comment in `DriverTypes.lean`). Present proxies: D-SC1..SC3 / M28–M30
  (zero drain chain parks `observerOverrun`, input refill, abandonCut guard).

## 4. Housekeeping

Three of my own failed-closed development attempts (one missing `open`, one
`#eval` probe used to observe the witness trace, one reserved-keyword error)
had their duplicated dependency copies pruned. Their `receipt.json`,
`compile.log`, `failure.log` and module source are kept unchanged, with a
`PRUNED.json` listing every removed file's sha256:
`driver-attempts/DriverPublicConsequences/0348b14f…-1794419773752418447`,
`driver-attempts/DriverWholeWitness/a791832c…-1794419977460148816`,
`driver-attempts/DriverWholeWitness/9363a83c…-1794420067734917277`.
Nothing was written to `/dev/shm` (only the existing lock was opened). No
bare-metal host access. No VM resource changes.
