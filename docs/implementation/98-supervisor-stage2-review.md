# 98 — Independent supervisor Stage2 review

Recommendation: accept the bounded Stage2 pure-protocol checkpoint. No blocking, high, or medium issue was found in the reviewed scope. Acceptance is the parent’s decision. Full M1, the autonomous driver, adapter contracts and physical/runtime conformance remain incomplete.

## Frozen subject and independence

The owner receipt is `packages/lakeport-session/supervisor/evidence/checks.json`, SHA-256 `72b9257a108ce41e131907ce9facd2b9e0af3bc7777d487f5976bf0416e89a90`. The retained checkpoint is `supervisor/evidence/checkpoints/stage2-reservation-copy-activation/4701696c1659f088-1794324388019945727` within that package; its manifest hashes to `8be1e70d06a1070aacbed5db290bc71ee7a6dc78cf274270bbe92e602996e0f1`.

No production source, owner checker, receipt or checkpoint was modified. Review work is under `experiments/supervisor-stage2-review`. No subagent was used. Compilation waited for the parent’s scheduling disposition and acquired `/dev/shm/lakeport-pure-compile.lock` per invocation, with `-j1`, a 600-second process timeout, and unchanged source budgets. No limit was raised.

## Independent results

| Check | Result |
|---|---|
| Retained snapshot | All 244 files rehashed, including sizes and exact file set; no mismatch |
| Current inputs | All 48 source/tooling bindings, three frozen dependencies and explicit compiler/standard pins match |
| Stage1 continuity | All 11 prior modules and their artifacts unchanged; first 67 observations and 172 audit entries identical |
| Isolated baseline | All 38 modules rebuilt; every olean byte-identical to owner |
| Model observations | All 92 pass in exact owner order |
| Axiom audit | All 205 subject names, order and closures match raw owner output exactly |
| Statements | Full retained 205-subject statement transcript reproduced byte-for-byte |
| Additional cases | 38 reviewer cases pass |
| New mutants | All eight compile and reproduce exact owner failure sets; compiled Kernel hashes match owner |
| Proof corollary | Actual ordered checkpoint/validation-message corollary compiles with only P/C/Q |
| Diagnostic controls | Both positive controls compile; both false propositions fail with the expected proposition and diagnostic |
| Parser controls | All 16 retained controls rejected; same-parser consistency only |

The 30 new guarantee closures comprise 22 using `propext`/`Quot.sound` and eight also using `Classical.choice`. The three selected new witnesses use `propext`/`Quot.sound`. All 20 mutant edits were independently reconstructed from their recorded replacements and occurrence counts. The preceding 12 mutants’ sources, artifacts and failure sets were identical to Stage1 and were not rerun.

## Meaning of the guarantees

The reservation result is on actual supervisor transitions and arbitrary bootstrap message traces. `SupervisorReserve` connects owned allowances, actual broker records and the surviving Flight reservation to the three configured budgets. Missing command/completion credit is replaced by actual bounded payload, including intervening completions. The public attempted-batch theorem derives absence of frozen `resourceLimit` before `publishActions` succeeds, using reachable reservation plus actual command/freshness guards. It assumes no external capacity or successful-publication oracle. Semantic eligibility remains necessary: it does not prove absence of `restartNeeded` for arbitrary completions.

Copy invariants tie retained Copy to actual broker lookup. Every actual `dispatchGo` is connected to a matching `copied` input, current Copy, origin, nonce, binding and exact payload lookup. This proves model provenance, not successful physical copying.

Activation admission combines current total/functional/no-extra disposition coverage with historical successful validation of the full retained Reload, and an actual earlier checkpoint event with exact Checkpoint/header/bytes and candidate Flight input. The checkpoint precedes validation within the trace. Policy checks are established at the admitted validation source; neither external receipt truth nor checkpoint decoder/export correctness follows. The reviewer-owned `activated_has_ordered_messages` corollary concludes literal checkpoint and validate messages in order, with no premise beyond successful activation after an arbitrary bootstrap trace.

Actual activation checks the retained cut, binding, watermark, open set, patch buffer, candidate, seam flags and fresh CAS key. Successful activation advances route/frontier and appends one CAS. Old-instance call exclusion covers actual final outputs for all messages in cut/checkpointed/validated phases; the cut-defining checkpoint call is distinguished. Paused states emit no app calls. Reachable paused health allows faults to clear a Flight and does not freeze host-idle/composition flags.

The paused frame fixes budget, table, released, handed-out, withdrawn and deliveries while allowing unknown/completion facts to append. Revert and the checked recovery wrappers preserve the entire immediate pre-step broker. There is no switch-relative unknown equality. Seal actions are precisely the eligible explicit-orphan withdrawals; handed-out origins are not withdrawn. Other journals, payloads and budget remain exact, and metadata/claim provenance is established. A validated rebind is not a theorem of future delivery or revival.

## Behavioral discrimination

| New mutant | Reproduced owner failures |
|---|---|
| reserve-five-records | precall-exact-fit; precall-record-one-short |
| omit-completion-byte-credit | precall-exact-fit; precall-byte-one-short |
| completion-clears-pending | completion-preserves-pending-loan-token; pending-loan-accepted-batch |
| revert-erases-new-unknown | paused-unknown-survives-revert; switch-relative-unknown-equality-false |
| withdraw-handed-orphan | handed-orphan-seal-visible-known; known-orphan-rebind-delivery-denied |
| retain-cut-on-active-input | postcut-input-invalidates-before-nocommit |
| omit-schema-replacement-check | schema-replacement-offer-denied |
| omit-abi-replacement-check | abi-replacement-offer-denied |

Every required failing observation passes on the baseline. These are executable Lean model discriminators, not C/Wasm tests or proof-sensitivity results. The 38 reviewer cases additionally catch four of these eight mutants; no claim is made that they catch all eight.

Reviewer cases cover entry/byte boundaries and intervening completions, Copy payload/origin/nonce/route substitution and replay, checkpoint correlation, missing/duplicate/extra dispositions and inadmissible grants, reseed budget, activation buffer, paused recovery/journal retention, post-cut control, seal and schema/ABI rejection. They reuse owner prefix constructors with new assertions and message variants; they are not an independent domain implementation.

## Preserved harness failures and expectation history

Three reviewer setup failures are retained under `setup-failures/` and excluded from semantic outcomes:

1. The initial adversarial source used an ambiguous imported `id`; elaboration stopped before model execution.
2. A broad qualification repair also rewrote a `candidate.id` field access; elaboration again stopped before execution.
3. The supplementary diagnostic harness expected the word `failed`; Lean correctly reported `Tactic decide proved … is false`. The harness was corrected to the exact diagnostic grammar.

The initial, v2 and v3 adversarial specifications remain preserved. All 38 names and expected PASS values are identical across them. The revisions are name-resolution repairs only; no behavioral expectation changed after seeing subject output. The final source hash is `6c928df76fb5612bda06aae184c272f4ef9fdae005a4d144050d5ea4c35699ce`. The first baseline process therefore exited unsuccessfully at reviewer harness setup after its 38-module/92-observation/205-audit work passed; `core-baseline-result.json` records that bounded success separately from the later adversarial pass. No failed attempt is relabelled a clean whole-run pass.

## Findings and limits

No new blocking, high or medium finding. The three already-disclosed model limitations remain material boundaries:

- Authentic conflicting or oversized completion can produce `restartNeeded` despite available capacity. The theorem excludes resource exhaustion, not semantic broker errors.
- Historical orphan metadata can continue blocking delivery after a later rebind is admitted. Current disposition adequacy does not revive an orphan.
- A first rollback-remount failure carrying its remount token is stale under the present Flight correlation, and late matching success may still be admitted. This remains a future versioned driver/port decision.

The review does not accept retry/backoff scheduling, autonomous progress, physical host-ack truth, copying, DOM effects, ABI correspondence, heap/time bounds or full M1. The old same-token acknowledgement theorem will need the already-planned explicit lineage delta for retry implementation.

The owner checker emits theorem text but does not itself compare it to a separately expected text copy; this review compared the retained transcript. Parser controls rerun AST-extracted owner parser functions and are not an independent parser implementation. Mutants exercise executable observations; this review did not run a separate proof-against-mutated-Kernel campaign.

Trust includes pinned Lean 4.35 and its installed stock Init/kernel/compiler, Python, flock, timeout and the filesystem. Explicit standard pins and inherited frozen dependencies were checked; there was no full stock toolchain rebuild. `tooling.json` records executable identities. Lean SHA-256 is `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.

## Inspection and reproduction

Read actual Types, Kernel, Broker and Stage2Fixtures, all 30 new guarantee statements, and the operational/invariant definitions needed to interpret them. Large tactic bodies were inspected selectively; proof validity rests on kernel rebuild and audited closures, not a claim of line-by-line review. Governing AGENTS, relevant architecture/roadmap/research-08 sections, reports 39/73/78/93 and the supervisor README informed scope. Parent inspection records were aids, not substitutes for the independent checks.

The review directory retains copied inputs, all scripts, compile/audit/statement/model logs, 38 baseline artifacts, eight mutant Kernel artifacts and the corollary artifact. `verify_bindings.py` reproduces bindings and Stage1 continuity; `rebuild.py` builds the isolated baseline; `adversarial_retry.py` checks corrected v3 and unchanged expectations; `mutants.py` reruns the eight new semantic mutants; `supplement.py` runs the corollary and diagnostic controls; `parser_controls.py` runs parser consistency controls. Their execution arguments and individual log hashes are retained. These scripts refer to the pinned toolchain and retained owner snapshot; paths and prerequisites are explicit rather than claiming a portable standalone build.

Inventory: `experiments/supervisor-stage2-review/inventory.json`, 253 files, SHA-256 `1a4c02a869d9f4c72819da22d804607ab91dedef661239955c92e8b337ad87f0`. The inventory excludes itself and this report to avoid a hash cycle.

Executed script hashes:

| Script | SHA-256 |
|---|---|
| `verify_bindings.py` | `35a39ca35ece2fbffcdc57c849f01c8dd708b09836601d9c3270431c04ff8072` |
| `rebuild.py` | `6061c693afef7ba37d8bee1ee8d259b09be4a989c55c4cba2e609426fd21f328` |
| `adversarial_retry.py` | `20ce0c5c292036c109e138d96a7d5222301fd89d0ef756ef683372620c0dd9db` |
| `mutants.py` | `d4b28cecc222d7da218adce4384e4560996fab6247341dcf3025a9eaeb27d829` |
| `supplement.py` | `4de2501c7fc49affaa48e5617aa2c02b65b7c5abc17900b192bcd5f05d0dd3bc` |
| `parser_controls.py` | `ee23161d273552bf85ae3bfea649e1727b7eb162980a13e1a1dcfcf58538a96e` |
