# 131 — Supervisor `Driver` + `DriverAdvance` Pure Model Acceptance with Explicit Qualifications

**Date:** 2026-11-11  
**Status:** Pure Lean model accepted with explicit qualifications (NOT runtime/bridge/host conformance)  
**Predecessors:** [39-session-coordinator.md](file:///home/ubuntu/.t3/projects/lakeport/docs/implementation/39-session-coordinator.md), [driver-advance-and-campaign-v3-verification-v1.json](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/driver-advance-and-campaign-v3-verification-v1.json) (`3d93907a...`), [REVIEW.md](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/REVIEW.md) (`38c8632d...`), [review-receipt-v1.json](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/review-receipt-v1.json) (`6ee41e61...`)

---

## 1. Acceptance Decision

Following parent verification (`1,535` unique files re-hashed with `0` mismatches) and independent adversarial review by `claude-opus-5-5` (`0` P0, `0` P1, `2` P2, `9` notes; verdict `recommend-pure-driver-model-acceptance-with-qualifications`), the **pure Lean Supervisor `Driver` + `DriverAdvance` composition** (`packages/lakeport-session/LakeportSession/Supervisor/Driver*.lean`, 334 modules, 2,732 `Driver*` theorems) is **accepted as a bounded pure state-machine model** subject to the preserved qualifications in §§3–4.

---

## 2. Independently Verified Evidence Base

1. **8 Runtime Modules (`DriverTypes`, `DriverQueries`, `DriverProfile`, `DriverCore`, `DriverState`, `DriverCalls`, `DriverReceive`, `DriverAdvance`):**
   - Independently diffed against the v3 campaign runtime extract (`DriverState`, `DriverCalls`, `DriverReceive`, `DriverAdvance` byte-identical; `DriverTypes`, `DriverQueries`, `DriverProfile`, `DriverCore` identical after deleting only their 6 pure theorem blocks).
2. **Independent From-Source Rebuild & Axiom Closure:**
   - All **334** `Driver*` modules were independently rebuilt from source serially (`lean -j1` under `flock /dev/shm/lakeport-pure-compile.lock`, binding all 5 toolchain hashes before and after every invocation) on top of the hash-verified Stage 2 base (`accepted-stage2-report100`, `c75e8589...`), exiting `0` (`325/334` `.olean`s byte-identical; the `9` non-identical `.olean`s occur only in historical warning-emitting modules).
   - Both [driver-public-audit-v3.json](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/supervisor/evidence/driver-public-audit-v3.json) (`199c4021...`, 449 subjects) and the reviewer's independent [ReviewAxiomProbe.lean](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/supplementary/probes/ReviewAxiomProbe.lean) (`c062026a...`, 233 subjects imported from the reviewer's own from-source build) confirm axiom union `{propext, Classical.choice, Quot.sound}` (`whole_advance_productive`, `selection_sound`, `internal_run_bounded`, `internal_settles_false`, `automatic_seam_activation`, `automatic_seam_cut`, and `drive_eq_trace` use only `{propext, Quot.sound}`), with **zero** `sorryAx`, **zero** `Lean.ofReduceBool`, and **zero** custom axioms.
3. **Campaign v3 + Reviewer Supplementary Formal & Fuzz Coverage:**
   - Frozen v3 campaign ([driver-campaign-results-v3.json](file:///home/ubuntu/.t3/projects/lakeport/packages/lakeport-session/supervisor/evidence/driver-campaign-results-v3.json) `acdce412...`): `61/61` baseline rows pass (`55` checked-boot + `6` raw-state unit), **43 designated behavioral kills**, **6 proved-equivalent defense-in-depth** (`M05`, `M09`, `M11`, `M15`, `M26`, `M35`), `0` designation gaps, and `0` unexplained survivors among `M01..M49`.
   - Reviewer formal function-level equivalence proofs ([ReviewEquivalenceProbe.lean](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/supplementary/probes/ReviewEquivalenceProbe.lean) `9fe20388...`): `rv_M05`, `rv_M09`, `rv_M11`, `rv_M15` (closing the previously prose-combined kernel `copyFailed` step formally), `rv_M26`, and `rv_M35` prove exact function-level equality on every `CheckedBoot` `trace initial events` state.
   - Reviewer `drive`-level equivalence proofs ([ReviewDriveEquivalence.lean](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/supplementary/probes/ReviewDriveEquivalence.lean) `bd41e6b2...`): `rv_drive_M10`, `rv_drive_M16`, `rv_drive_M28`, `rv_drive_M30` prove that those four direct `executeInternal` guards are redundant on all `nextInternal`-selected intents via `selection_sound`.
   - Reviewer supplementary scenarios & 16,400-state property fuzz ([ReviewScenarios.lean](file:///home/ubuntu/.t3/projects/lakeport/experiments/supervisor-stage2-parent/independent-review-driver-v3/supplementary/probes/ReviewScenarios.lean) `66840bf3...`): `7/7` new scenarios (`SC1`..`SC7`) pass and `400 boots × 40 steps = 16,400` states check 8 proved laws with **0 violations**.

---

## 3. Preserved Review Qualifications (Do Not Elide)

1. **`P2-1` — Behavioral Discriminator Completeness Beyond `M01..M49`:** `"0 unexplained survivors"` applies strictly to the frozen 49-mutant set `M01..M49`. Reviewer extra mutants `X1` (delivery rejection untracked — no delivery-rejection row existed in the 61-row plan), `X3` (`retryWaiting` park priority), `X4` (`deliveryLane` observer-queue gate), and `X8` (`cutTarget` `hostIdle` gate) survived the author's 61 rows and were killed only by reviewer `SC3`, `SC7`, `SC6`, and the 16,400-state fuzzer (`1,161` law violations on `X8`). Any future Supervisor campaign revision (`v4+`) MUST incorporate `SC3`/`SC6`/`SC7` + host-busy-at-loaded cut + full post-activation serving (`activationAck` → serving on new instance, `N6`) rows.
2. **`P2-2` — Semantic vs Tactic-Script Phase B Kills:** Phase B proof kills on `M09`, `M15`, and `M26` are semantic refutations (falsified by `RU-*` counterexamples), whereas `M05` (`split`), `M35` (`cases`), and `M11` (`retry_ack_call_request`) fail via proof-script fragility rather than falsifying the cited theorem statement. `proved_equivalent_defense_in_depth` credit rests on `rv_M05..rv_M35` + `RU-M05..RU-M35`, not on tactic-brittleness failures.
3. **`N2`–`N5` Operational & Host-Restart Semantics:**
   - Direct-API guards `M10`, `M16`, `M28`, `M30` are behavioral kills on raw `Event.internal` calls (`executeInternal`) and defense-in-depth under `drive`/`advance`.
   - Absorbing parks (`observerOverrun` with non-empty observer queue where input is denied, exhausted head-of-line delivery retry, exhausted drain/copy retries) cannot be cleared by external messages and MUST be treated by the outer runtime/host bridge as explicit restart signals; `Park.restartNeeded` coarsens multiple distinct restart conditions (`N4`).

---

## 4. Explicit Exclusions (Still Open Outside This Acceptance)

This acceptance covers **only** the pure Lean `Driver` + `DriverAdvance` state-machine and selector model. It explicitly **does NOT** close:
- Reachable-state `CutFrame` seam stability across intervening events (`D4` non-claim);
- The mechanical typed request/reply bridge connecting `Driver` to `Entry2` / `lp2_shim.c` / `Host2`, command dispatch gating on physical acknowledgment/`Go`, or readiness-port truth;
- Physical host presentation, failure isolation, restart policy after absorbing parks, or persistent-session restore;
- Compiled `Lean → C → Wasm` or browser runtime conformance.
