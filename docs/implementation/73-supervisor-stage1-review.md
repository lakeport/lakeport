# Independent supervisor Stage1 review (calls, acknowledgment causality)

2026-11-10. **Recommend accepting the bounded Stage1 pure-protocol checkpoint. No blocking, high or medium finding in scope. Full M1 remains INCOMPLETE.** The parent decides promotion; nothing here is inferred from the owner's status. The disposition covers the frozen pure supervisor model and its proofs only, not an app, presenter, host, bridge, C, DOM, browser, native or Wasm implementation.

## Subject and bindings

| Item | SHA-256 |
|---|---|
| `packages/lakeport-session/supervisor/evidence/checks.json` | `804d04c03dd931dd2a07607ae4fa9f951211fc7a8355cc42fb89d27a251305fc` |
| Checkpoint `…/stage1-calls-ack-causality/51bbe0bf3887411e-1794300156544540563/manifest.json` | `4467495e3a0309afc3a6f7d05f7ef40b12dd33a2e045936b1265310374d4d1e1` |
| Pinned Lean 4.35.0 executable | `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38` |

Rehashed without Lean (`verify_bindings.py`, `results/bindings.json`), zero mismatches:

- all 115 manifest files (hash and size), with no extra or missing file on disk;
- all 19 current source/config bindings, and their copies in the checkpoint;
- the three frozen dependencies, 47 logs and 26 retained compiled artifacts (14 baseline, 12 mutant);
- every entry in the parent's `experiments/supervisor-stage1-parent/initial-bindings.json`;
- all 12 mutant Kernel sources, re-derived from the recorded replacements.

**Report52 identity is confirmed.** Types, Kernel, Targets, TargetPolicy, the existing Supervisor Proofs and Witnesses are byte-identical to both the report52 review receipt and the accepted-source copy in the `target-safety-report52` checkpoint (manifest `4d455a12…`). Their compiled artifacts are identical too. The first 145 audit subjects and closures, and the first 61 observations, are an exact ordered prefix of the report52 receipt. The nine earlier mutants have identical source, identical compiled artifact and identical failures on the old 61 observations; two of them additionally fail some of the six new observations, as expected. I therefore did not rerun those nine.

## What was rebuilt and tested

All Lean invocations used the pinned compiler with `-j1`, the 600-second limit and `/dev/shm/lakeport-pure-compile.lock`, in isolated copies under `experiments/supervisor-stage1-review/`. No owner script was run. No heartbeat, recursion or time limit was raised. Sources were re-verified before and after every stage.

| Stage | Result |
|---|---|
| Baseline rebuild | All 14 modules compiled from hash-verified sources; **every artifact hash equals the owner's receipt**. |
| Model observations | 67 rows in the owner's exact order, all PASS. |
| Axiom audit | All 172 subjects, ordered names and closures equal the receipt. The 18 guarantees and 9 helpers each depend only on `propext` and `Quot.sound`. |
| Statements | The elaborated statements of the 27 Stage1 names equal the owner's log text. |
| Three new mutants | Each compiled and failed its intended observation, which passes on the unmutated control. Mutant source, compiled artifact and full failure set equal the owner's. |
| Adversarial cases | 34 reviewer cases, all PASS on the baseline. |
| Reviewer corollary | Kernel-checked; depends only on `propext` and `Quot.sound`. |
| Proof sensitivity (supplementary) | The Stage1 proofs stop compiling against each mutated kernel. |

### The three new mutants

| Mutant | Runtime kill (model observation) | Proof stop (supplementary, not a kill) |
|---|---|---|
| `remove-call-copy-exclusion` | `copying-input-exact-old` | `CallProgress.lean:624` (exclusion lemma) |
| `reuse-call-token-frontier` | `sequential-call-nonces-fresh`, plus `failed-ack-fresh-nonce` | `CallProgress.lean:64` and `:307` |
| `remove-remount-token-correlation` | `wrong-remount-nonce-exact-old` | `Acknowledgments.lean:109` |

The older TargetPolicy and Proofs modules still compile against all three mutants, which is expected: they never claimed these properties. Each mutant is also caught by at least one of my adversarial cases.

One reviewer-harness setup failure is retained under `setup-failures/` and excluded from all outcomes: my first corollary proof used an ambiguous `reject` name. Only the reviewer file changed.

## Theorem meaning against the actual definitions

I read the actual Types, Targets, Kernel and frozen Broker, the definitions and all 27 elaborated statements in the four new modules, and the composing proofs in `ReleaseCausality`. I did not read the roughly 4,300 lines of tactic proof bodies line by line; their validity rests on the Lean kernel and the axiom audit. The new modules contain no `sorry`, axiom, `opaque`, macro, attribute or instance, and the only option set is `autoImplicit false`.

- **Preserved-or-fresh flight token** (`step_progress`): for arbitrary state and message, a pending flight either keeps the previous token or carries the old frontier nonce with the frontier advanced by one. It compares tokens, not the rest of the flight record.
- **Emitted-call shape and binding** (`step_shape`, `step_call_binding`): the actual `step` emits no app call or exactly one, whose token equals the stored flight token at the old frontier. It does not claim every fresh flight has a call; activation mints a patch-response flight with no call, as documented.
- **Call-nonce uniqueness** (`trace_call_nonces_nodup`): no premise on the starting state; emitted app-call nonces never repeat within a trace.
- **Call/copy exclusion** (`bootstrap_exclusive`): unconditional from the named bootstrap; the step lemma carries the invariant as its only premise.
- **Admitted acknowledgment origin with exact Publication continuity** (`bootstrap_ack_publication`): a pending ack token was minted by a successful step that was either a `hostAck` of the then-awaited Publication or a `remounted` of the stored token under a barrier, and the Publication awaited at that mint equals the one awaited now. The continuity lemma `trace_old_token_awaiting` holds for arbitrary states.
- **Live-qualified remount coherence** (`bootstrap_remount_health`): under a barrier, either the current instance is barred or the stored remount token and awaited Publication agree on binding and nonce with empty origins.
- **Release causality** (`bootstrap_newly_released_host_ack`): the only hypotheses are that the origin is released after the step and was not before. There is no valid-port, well-formed-trace or supplied-machine premise. The conclusion ties the releasing message to a matching `presented`, the current awaited Publication with exact presentation, count and membership, and an earlier admitted `hostAck` of that same Publication which minted that same token.

To check that the existential history is not hollow, `IndependentProofs.lean` derives `Review.release_requires_prior_exact_hostAck` from it with no added premise. It shows the message list literally splits as `pre ++ hostAck p :: post`, that `p` was awaited both after `pre` and at release, and that the token was minted by that step at its nonce frontier.

**Rollback remounts cannot release.** In the proof, the `remounted` leg is excluded by liveness plus the empty-origins invariant. In the model, a rollback resume leaves the broker identical to its pre-revert state.

**The live qualification is necessary.** After revert → remounted → ack trap, the state has the barrier set, nothing awaited and the current instance barred, so an unconditional `remountBarrier → awaiting.isSome` is false. From that state `remounted`, `hostAck` and `presented` each leave the state exactly unchanged. The live counterpart (a normal negative ack) keeps the metadata and mints a fresh ack nonce.

## Adversarial cases (outside the owner's 67)

`Independent.lean` follows actual `step` results from the bootstrap fixture chain; these are model observations, not port conformance.

- **Same-publication correlation:** twelve single-field variants of the awaited Publication are each rejected stale with state unchanged. Duplicate `hostAck` while the ack is pending or after release changes nothing. Wrong count or commit on `presented` faults with no release.
- **Disappearance and remint:** a `presented` carrying an ack token that was cleared, or superseded by a fresh ack, changes nothing. After a repair remount rebinds the same command-bearing Publication, the old Publication and old ack token are both rejected, and release needs the rebound acknowledgment.
- **Rollback remount:** eight single-field variants of the remount token are rejected; the barrier blocks input, copy and repair calls; a `presented` with count one faults without release; replayed `remounted` after resume changes nothing.
- **Stale Presented:** on an input flight or a repair-remount flight it faults without release; with no flight it changes nothing.
- **Nonces and exclusion:** on one coherent path, call, copy, checkpoint, rebuild, activation-patch and remount tokens consume nonces 0–10 consecutively; no path state holds both a flight and a copy.

## Findings

No blocking, high or medium finding.

1. **Low — a second admitted leg through the rollback barrier.** An exact `hostAck` of the rollback Publication is admitted under the barrier and mints the ack call without any `remounted` message (observed by `observation-rollback-exact-hostack-alternate-leg`). It carries the same binding and nonce as the remount token, has empty origins and cannot release a command, so no Stage1 theorem is affected. But `bootstrap_admitted_remount_publication` constrains only the `remounted` message, and the `remove-remount-token-correlation` mutant guards only that path. The future driver's source-ack evidence should decide deliberately whether a plain `hostAck` may discharge a rollback barrier.
2. **Informational — scope of nonce uniqueness.** The theorem covers emitted app calls against each other. It does not state distinctness from copy, remount or activation-patch tokens, nor from a flight already present in an arbitrary starting state. The model observation above shows consecutive distinct nonces on one path; the owner's text already disclaims general nonce uniqueness.
3. **Informational — checker limits.** `check.py` audits exact ordered names and axioms but does not compare statement text to an expected copy; drift is prevented only by source hashes. Its forbidden-token scan does not list `opaque`, macros or attributes (none are present). Its mutants exercise fixtures only, not proof sensitivity; this review adds that. The diagnostic-negative harness raises `maxHeartbeats` and `maxRecDepth` for `decide`; that is inherited from report52 and is not in any proof source. A non-compiling mutant aborts as a setup failure rather than counting as a kill, which is correct.
4. **Informational — reading limits of this review.** Architecture, roadmap and research 08 were read selectively (session, HMR, activation and gate sections); report39 from its M1 discriminator table onward; report52 and the supervisor README in full.

## Not accepted and remaining gates

Unchanged and not reviewed as implemented: reservation availability; Copy exact lookup and payload; general checkpoint, disposition and activation adequacy; the Lean `nextInternal`/`advance` driver; actual App, Presenter, C and DOM runtime conformance. The adopted driver type and kernel extensions are deferred and were not reviewed. Physical `hostAck` truth is trusted port evidence; the theorems are pure protocol causality. Trust remains source-bound: Lean kernel, compiler and core libraries, the Python checker and the filesystem.

No check requested for this review was blocked by resources.

## Receipt

All review output is under `experiments/supervisor-stage1-review/`; `inventory.json` (163 files, SHA-256 `cb91e14ed18776b8ceef092b9a12fcfa64d8ec36a7bc22fb24e2073fe4279d32`) lists content hashes and sizes and excludes itself.

| File | SHA-256 |
|---|---|
| `review.py` (all Lean stages) | `9d7db86768585fdba4d5418c45105e5b731c69ccde792d1295862c5aebe5ed6c` |
| `verify_bindings.py` | `805092052901fc0acb2c38cf33185f3045be4f87c87b4cd5f60a4103c68d7ed7` |
| `Independent.lean` | `4d5c4c75f678a2d533e9996c03b141b1be52c0e925692e1be7636f56d6d9f2be` |
| `IndependentProofs.lean` | `2a68599ceda9c5ed95f29524e7dde78742726dd37fbbb2e4825187bc1fa32e4e` |
| `results/bindings.json` | `da03f58407f686300675653bcd72064d544fca54178533432942c5cc5b917403` |
| `results/baseline.json` | `2bbe2bf5bbe98c3f2ce930be0221ecb9baa42e23371babec460f49cd4189bf6b` |
| `results/audit.json` | `c8365f9bf49c8536de07d01600762e5fde8a4e0b4f3559ca95465e46bfb2d7e2` |
| `results/mutants.json` | `5f05ed6081c1dcf82494ecc94a01395220004532aeff8c58720d9baa5df733fb` |
| `results/independent.json` | `d21dd590156e70971995ec7b796401e29cd6d39493b442e07a10be3a98430b7d` |
| `results/proofstop.json` | `4d188396fc66ae573034c6ed558536be2d082fe3ff081a71d04a46966ce749d1` |

Also retained: `commands.txt`, the source copies and all compiled artifacts under `retained-build/`, per-mutant sources and artifacts under `mutants/`, all raw logs under `logs/`, the setup failure under `setup-failures/`, and `owner-receipt-copy.json`. No upstream source, receipt, checkpoint or checker was modified; no browser, device, SSH, download, PR or additional reviewer was used.
