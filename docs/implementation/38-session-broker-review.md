# Independent session broker review

2026-11-10. **No blocking or high/medium severity finding. Ready for supervisor interface planning**, limited to the pure session-volatile kernel in report 37. This is neither a coordinator implementation nor ABI, HTTP, persistence, browser, native, Wasm or HMR evidence. Production files and original receipts were read only. Review artifacts are in `experiments/session-broker-review/`.

## Scope and result

Read AGENTS, architecture, roadmap, final counsel, report 35 including parent disposition, report 37, all package Lean sources, README, lakefile, checker and receipts. The review stayed local: no downloads, network, host, device, browser, commits or upstream builds. One compiler process at a time used the pinned stock Lean 4.35 executable. Full checker ran **once**, in an owned package copy, with its own temporary build directories; targeted checks used separate owned scratch oleans. Original evidence remained intact.

The public definitions implement the intended bounded journal contract. Origin equality is derived across session, route, presentation and index. Enrollment compares exact schema/body ByteArrays; lookup retains the first original entry, and enrollment never overwrites it. All seven Action constructors dispatch to actual guards. Release requires enrollment and rejects handout/withdrawal; peek requires eligibility; commitBegin requires eligibility and record capacity; withdrawal rejects any handout; unknown requires handout and no known completion; completion requires handout; delivery requires completion. Exact duplicate enrollment/completion/delivery is idempotent, conflicting duplicates reject. Go contains only OriginId, no payload. Unknown history survives subsequent completion and remains distinct from known completion and delivery.

The once-only result is substantive: `goIds` extracts actual `Reply.go` values, `handout_delta` connects them to actual state updates, and arbitrary-list induction plus handout Nodup proves emitted IDs Nodup. It does not assume a desired-output oracle. Monotone handout/withdrawal facts cover re-enrollment, unknown, completion and delivery. No hidden premise grants world exactly-once, host acknowledgement, authenticity, durability, progress or finite memory.

## Exact sixteen audited statements

All names below are in `LakeportSession`; formal binders and definitions were inspected directly. P/Q means propext/Quot.sound; C means Classical.choice. These are the exact closures reproduced by the audit, not a claim about all upstream executable declarations.

| Subject | Adequacy / premise boundary | Axioms |
|---|---|---|
| incrementWord_bound | A successful optional increment is below caller-selected 2^bits. | none |
| origin_full_match | Equality implies all four field equalities; full comparison itself comes from inspected derived DecidableEq. | P |
| rejection_exact_old | Any Action error retains exact input Broker and emits no Go. | P,Q |
| unique_origins_trace | Arbitrary Action trace preserves table-origin Nodup given initial Nodup; initialization separately establishes it. | P,Q |
| immutable_payload_trace | Every existing successful lookup survives every arbitrary trace with identical full payload. | P,Q |
| emitted_go_ids_nodup | Actual emitted origin sequence is Nodup given initial handout Nodup. | P,Q |
| already_handed_never_go | Any existing handout remains blocked after arbitrary actions. | P,Q |
| no_eligibility_restoration | Same trace scope, directly excludes restored eligibility. | P,Q |
| withdrawal_after_handout | Handed-out origin withdrawal retains exact state and reports an error. | P |
| unknown_no_resend | markUnknown cannot restore eligibility of a handed-out ID, including resource failure. | P,Q |
| completed_no_new_unknown | Known completion forces markUnknown to retain exact state; rejection/error is additionally established by the inspected guard and targeted test. | P |
| budget_trace | Arbitrary trace preserves WithinBudget given WithinBudget initially; init separately establishes it. | P,C,Q |
| withdrawn_trace_blocks | Existing withdrawal remains ineligible after arbitrary actions. | P,Q |
| go_requires_eligible | A successful commitBegin Go has the requested full origin and prior eligibility. | P |
| successful_withdrawal_not_handed | Successful withdrawal excludes preexisting handout. | P |
| incrementWord_no_wrap | Successful increment is exactly value+1. | none |

The resource theorem bounds entry count, declared record count and retained schema/body bytes, including completion payload bytes. It does not bound arbitrary Nat representation, origin field widths, list/allocator/transient memory, execution time or serialized Go size. The public constructors permit malformed histories and budgets; these are data, not security capabilities. Trace theorems have their stated local premises, not an omnibus reachable-state premise. In particular malformed initial handout duplicates are excluded by the Nodup premise and over-budget states by WithinBudget. No theorem asserts every public Broker is valid.

**Low informational note:** nonaudited `peek_repeatable` is only the projection identity `(s, peek s id).1 = s`. It cannot by itself prove eligibility or payload adequacy. There is no blocker: peek is a pure expression with an explicit eligibility guard, its productive/blocked behavior is checked, and no stronger theorem is claimed in the sixteen audited subjects. Future exported contract prose should keep this distinction visible.

## Reproduction and independent challenges

`package/evidence/checks.json` is the independently regenerated full-check receipt. `check.stdout` reports 21 fixture observations, seven compiled runtime mutants, three false-claim rejections with compiling positive controls, and eight parser canaries. All passed. Each mutant's actual source mutation, successful compilation and failed observations were inspected; kills are not compiler errors. The source-wide duplicate-overwrite and reenroll-resurrect replacements also touch the corresponding matching completion branch; receipts correctly record the resulting extra failed observations. Frozen expected rows are literal, ordered names and observed Bool results rather than implementation-computed expected answers.

The exact ordered sixteen-subject axiom audit rejects missing, duplicate/reordered, unexpected and disallowed-axiom receipts. Fixture parsing rejects malformed/missing, extra and reordered rows. Negative claims require the single intended decide-false diagnostic and empty stderr, after independently compiling their opposite positive controls. Production source imports only Init/local pure declarations; no project axiom, sorry, unsafe, partial, native_decide, extern or implemented_by was found. Init/compiler/kernel/runtime remain trusted; the keyword check alone is not transitive executable-conformance evidence.

`receipt-verification.json` verifies every original and reproduced source/log digest and the actual compiler executable digest. Source maps, mutant outcomes/source digests and per-name axiom closures agree. The three negative logs legitimately contain different task-local temporary paths, so their byte hashes differ while each matches its own receipt. In separate owned failure copies, `python3 -O` refuses explicitly and removes seeded stale success; an early missing-compiler failure also removes seeded stale success. Source inspection confirms final publication uses sibling pending write followed by `os.replace`, after all gates. This establishes the local fail-closed publication protocol, not fsync durability or concurrent-run synchronization.

`targeted.lean` adds independent kernel-checked assertions for a **reachable** exactly-full record/payload boundary after handout (the frozen fixture instead lowers a budget on an existing state), all four independent origin-field differences, repeatable eligible peek and blocked sent peek, conflicting and duplicate completion/delivery, unknown→completion retention versus completion→unknown rejection, and malformed raw-state premise failures. All 23 assertions pass. Initial targeted compilation exposed only a review-harness missing Decidable unfolding for WithinBudget; adding `unfold WithinBudget` resolved it. Both failed and corrected diagnostics are preserved; production was unchanged. No full-check rerun occurred.

## Identity and trust receipts

Pinned executable SHA-256: `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.
Version: Lean 4.35.0, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, release Linux x86_64.

| Source | SHA-256 |
|---|---|
| Ids.lean | 4c6d2c5d33dd0bbfea6cc7d30e22acd1c8b042877bac687a7abcbae36d580560 |
| Broker.lean | 33746dc74ce640ae583a006ea5c1038511a6b5b9b0691d80d6f1f4771eed7140 |
| Proofs.lean | e432837f3dba7c89e8d0fb2dc6c827df4aee31fb15f344430e6c175875465bad |
| Fixtures.lean | 5b31ea15aa43fe504bb54ea96b61ccf7f2cf18ad84a6be49156306b716a3ec82 |
| Witnesses.lean | 9cb299ce67b07474e790ff1020660bd1a88a3da9dc107ba72006ee8f2b4bd030 |
| tooling/check.py | 1d20acb40e8ff448f0719e53d8dfb8eadf4351aba6b2a2e8866f3cabd3e21a70 |

`source-hashes.json` includes every package source/config/document identity; the original and reproduced checks.json bind logs individually. Raw targeted compile commands and outputs are in targeted receipt JSON files. Full checker invocation and verification commands are recorded in `commands.txt`.

## Supervisor obligations before integration acceptance

Bind releaseRecorded to an actual matching presentation acknowledgement and full origin ownership; authenticate session/principal/capability and enforce finite ID widths without wrapping. Preserve original IDs across route replacement. Serialize journal ownership and retain state across app-compartment replacement; public raw Broker constructors must not bypass admission. Copy peek payload successfully before commitBegin, and prove Go return/copy/trap correspondence while treating a missing result after handout as unknown. Implement an explicit completion/reconciliation admission and app-commit mapping policy; completion may remain an orphan and a cancellation cannot authorize retry. Specify journal capacity failure and session-loss recovery separately from page/process durability. Prove these adapter transitions against actual app/presenter interfaces and compiled Lean runtime artifacts. None of those gates is closed by this review.
