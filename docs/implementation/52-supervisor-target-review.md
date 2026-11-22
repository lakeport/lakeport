# Independent supervisor target-safety review

2026-11-10. **Accept the corrected bounded TARGET-SAFETY milestone. No blocking or high/medium finding within that scope. Full M1 remains INCOMPLETE.** This disposition covers the pure supervisor source and its logical directive admission, not an app, host, bridge, browser, native or Wasm implementation.

## Scope and preserved identities

Read AGENTS.md, architecture, implementation roadmap, final counsel, reports 37/38/39, actual Supervisor Types/Targets/Kernel/TargetPolicy/Proofs/Fixtures/Witnesses and checker. The frozen broker was reviewed against reports 37/38 and its actual source definitions. All work is owned by `experiments/supervisor-target-review/` and this report. No production sources, checker, original evidence, frozen dependencies or historical archive were changed; no downloads, host/device access, commits, PRs or additional reviewers were used.

The supplied original receipt `packages/lakeport-session/supervisor/evidence/checks.json` has SHA-256 `38e9432975ec5705e674ead60a9b5670131b53a4dcc6befec471f635871d1ca8`. Independently rehashed all 10 bound source/config entries, all 37 log entries, all three frozen sources and the actual compiler executable. Every entry matches. Original temporary oleans had not been retained: original artifact hashes alone were not independently inspectable evidence. This review regenerated and retained all ten baseline artifacts and all nine mutant Kernel artifacts; every fresh artifact hash also matches its original recorded hash.

Pinned compiler: Lean 4.35.0, executable SHA-256 `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`. Frozen Ids/Broker/Proofs hashes respectively:

- `4c6d2c5d33dd0bbfea6cc7d30e22acd1c8b042877bac687a7abcbae36d580560`
- `33746dc74ce640ae583a006ea5c1038511a6b5b9b0691d80d6f1f4771eed7140`
- `e432837f3dba7c89e8d0fb2dc6c827df4aee31fb15f344430e6c175875465bad`

Fresh reviewer receipt: `experiments/supervisor-target-review/snapshot/supervisor/evidence/checks.json`, SHA-256 `00afafd8c2c1396a046b4e59ad33ed72f415940222112850ef0724eea1de5288`. Its `independent_review: pending` field is inherited checker output; this report supplies the independent disposition without modifying that receipt.

## Actual safety argument

`Directive.targetClass` exhaustively matches all nine current constructors. Call/remount use their actual token bindings; patch uses its actual explicit binding; copy uses the embedded copy token binding. Copy bytes belong to the coordinator journal, so its binding is admission authority rather than a claim that app code supplies bytes. Quarantine/retire are typed fixed-host teardown. Go, unknown-outcome and target-refusal are journal/diagnostic outputs. Adding a constructor requires Lean to resolve this match; there is no operational wildcard silently granting permission.

`withRetirements` appends candidate cleanup and derives histories from typed teardown directives using **old histories plus emitted deltas**, overriding proposal histories. `admitProposal` checks every proposed directive against those finalized histories. Same-transition retirement/quarantine therefore bars an operational target regardless of directive order. On failure it invokes `fault old`, quarantines proposed authorities, finalizes again, and replaces the whole proposal. It does not retain a proposed binding, flight, nonce frontier, activation history or broker actions while merely dropping forbidden directives. `admitted_fields` exposes this actual branch distinction. Duplicate logical teardown entries are permitted; this is monotone membership, not uniqueness or physical reclamation.

The actual final `step` has two paths: ordinary rejection returns exact old state and no directives/actions; otherwise it admits the proposal, projects ordinary directives and derives Go from the frozen broker interpreter. `ordinaryDirectives` removes only staged Go; `journalDirectives` adds only Go. Neither can introduce a new instance authority after target admission. Broker replacement in final state changes only the broker field and cannot erase bars. Thus admission covers the actual final list rather than an intermediate candidate list.

`step_targets_allowed` proves the actual result for arbitrary State and Message. `step_no_barred_target` derives nonmembership in both final histories from actual directive membership and operational/copy binding extraction. `step_history_delta` equates both actual histories to previous history plus actual final teardown deltas; retention theorems prevent later state updates from forgetting a bar. `all_traces_safe` inducts over arbitrary incoming message lists from arbitrary initial state, and `bootstrap_trace_safe` specializes it to the actual constructor. These are substantive admission/history facts, not an assumed app contract. Safety concerns newly emitted directives; it does not retroactively retract already issued calls or establish physical cancellation.

Inspected every direct call/patch/remount/copy site, including offer, checkpoint, candidate rebuild, activation, revert, remount repair and both acknowledgement legs. Token destinations correspond to the emitted token; candidate checkpoint import targets candidate 11 while checkpoint export targets active old 10. Some direct paths rely on central admission, which is intentional and covered by the final-list theorem. Raw helper calls such as `reloadStep`, and raw State/Result constructors, are not exported runtime authority boundaries: the future bridge must consume `step` results and honor these actual bindings.

The historical reachable defect was loaded candidate → old input → correlated malformed Accepted → turnEnd. The correction faults old 10, retires loaded candidate 11 and clears reload; subsequent turnEnd emits no checkpoint. The direct turnEnd guard additionally checks both identities. Timeout/trap rollback retains candidate bars while remount and acknowledgement target live old state. Denied retry and late Presented cannot release through quarantined active state.

## Reproduction and independent challenges

Resource check found 22 GiB available and no competing Lean process. Ran one isolated full checker, with one Lean process at a time and `-j1` on every invocation. The owned copy changes only temporary-directory retention and imports contextlib; `checker-retention.diff` records this. Compiler flags, timeouts, source mutation anchors, discriminator names and checker logic are otherwise unchanged. A small noncompiler monitor retained Kernel artifacts by actual content hash before subsequent mutants overwrite them.

Fresh results: **61 ordered observations; nine compiled semantic mutants; 145 exact axiom subjects; two opposite-controlled diagnostic negatives; eight parser canaries**. Each mutant compiled and failed behavioral observations, rather than failing due to proof maintenance or setup. Original and fresh complete mutant outcome maps and exact ordered axiom closures agree.

| Mutant | Required semantic failure reproduced |
|---|---|
| all-error | serving-directed-call |
| early-release | positive-enroll-held |
| bypass-copy | omitted-copy-no-go |
| wrong-ack-generation | wrong-ack-generation |
| accept-wrong-payload | wrong-copy-exact-old |
| repeat-go-directive | productive-copy-go |
| reject-ack-reserve | zero-ack-reservation |
| bypass-target-admission-local-proposal | both central-quarantine-target-denied and central-retired-operations-denied |
| loaded-quarantine-through-all-guards | loaded-quarantine-turnend-no-call |

The last mutation removes loaded fault cleanup, direct turnEnd bars and central admission together. It reproduces the exact reachable discriminator. The local-admission mutant deliberately challenges `admitProposal` with an adversarial proposal on a reachable barred state; it is correctly labeled separately from actual Message traces. Its central retired test groups multiple constructors, so this review adds individual-constructor checks to avoid one correctly rejected member masking another classification defect.

`Independent.lean` adds seven separate grouped observations, **outside the original 61**: each operational/copy constructor against quarantine; each against retirement; same-proposal quarantine; same-proposal retirement; live different-binding positive controls; barred teardown positive control; and bars retained through unrelated messages after the reachable malformed-loaded fault. Each constructor is challenged separately, with destination 44 differing from current 10. Forged proposal metadata includes changed binding/nonce/app commit/activations and an enrollment action; rejection keeps old fault metadata/actions. All pass. These are deliberate local adversarial proposals, except the explicitly reachable final trace extension; they do not claim a runtime attack surface.

Two review-harness setup failures are retained and excluded from semantic outcomes: importing Fixtures already declares main; a subsequent unannotated #eval inferred Bool/Prop incorrectly. Switching to a typed IO #eval fixes only the reviewer harness. No production change or full-check rerun was needed.

## Evidence adequacy and remaining gates

The exact 145-name map is retained in `axiom-subject-map.json`, with raw `axioms.log` and elaborated `theorem-statements.log`. The checker requires the literal ordered names, exact single-line syntax and no unapproved axiom. Closures are identical to original and use only propext, Quot.sound and Classical.choice as applicable. This includes 29 listed main subjects, helpers and witness normal forms; it is not 145 independent guarantees. Statement/proof inspection confirms broker preservation and Go provenance, nonce monotonicity, FlightBound and activation Nodup have their actual stated premises. FlightBound is not nonce uniqueness; activation Nodup is not activation adequacy; Presented provenance is not hostAck-to-flight causality.

Both diagnostic negatives first compile their exact opposite, then require the specific decide-false diagnostic and empty stderr. Missing/truncated, duplicated, extra and reversed fixture/audit rows reject. Separate reviewer-owned -O and missing-compiler failure copies both remove a seeded stale success receipt before refusing. Source inspection confirms locks, beginning-of-run success deletion, source/snapshot/compiler checks, timeout failure logging, final source recheck and pending-file atomic replace. This establishes local fail-closed success publication, not fsync durability or protection from arbitrary concurrent filesystem attackers. General failure exceptions may have traceback diagnostics without a structured failure receipt; absence of current success remains decisive.

The preserved defective historical archive remains **known-defective-historical-unaccepted**. Its manifest hash is `09e7c153c495050d92192dff1e29f488789ab11929224ad88f638ac64453e8ef`; independently verified all eight archived source/config entries and 32 logs. Its negative-diagnostic mismatch was a failed gate, not acceptance, and no corrected receipt retroactively promotes it.

Trust remains source-bound: Lean kernel/compiler, installed core libraries/runtime, Python checker, OS/filesystem and executable/import behavior are trusted. Compiler executable hashing is not a complete toolchain-library closure audit. Reproduced source artifacts and tests do not prove actual runtime conformance, authenticated ports, physical quarantine, teardown without app callbacks, byte-copy correspondence or foreign execution safety. A host interpreting journal/teardown constructors as app calls would violate the boundary.

Full M1 still requires purpose-specific call minting and acknowledgement causality; call nonce uniqueness and simultaneous call/copy exclusion; reservation availability; reachable Copy=journal lookup; general checkpoint/disposition/activation adequacy; Lean-owned nextInternal/advance; and actual app/presenter/checkpoint/bridge/runtime adapters. No such missing gate is demanded as implemented by this bounded review, and bounded acceptance closes none of them. Compiled Wasm/browser HMR and Apple execution remain subsequent gates.

Artifact inventory: `commands.txt`, `checker-retention.diff`, source snapshot, retained baseline build, content-addressed mutant artifacts, original/fresh verification JSON, exact axiom map, raw checker/independent/setup/failure logs, `verify.py`, and `inventory.json` under the review experiment. The inventory records content SHA-256 and sizes; it excludes itself to avoid a recursive digest.
