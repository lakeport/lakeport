# Initializer pure model: first actual Lean typecheck

Production initializer admission remains **BLOCKED**. This checkpoint checks only
pure Lean sources privately; it neither compiles the production CLI nor executes
its C/object or Apple artifact-admission paths.

The three modules were materialized from the unapplied source tranche v2 at
`/home/ubuntu/.cache/lakeport/tasks/init-semantic-apple-repair-20261123/initializer-semantic-production-v2.patch`
(SHA-256 `fac7b04b81a50c6c22f8b748d1918b8ff3163d7104026c3856b14e099050116f`).
The task directory is
`/home/ubuntu/.cache/lakeport/tasks/init-semantic-pure-check-20261123`.
Original sources, failing attempts, successful prefix output, resource records
and exact digests are retained there in `manifest.json`.

## Observed results

Pinned Lean 4.35.0, `-j1 -DwarningAsError=true`, failed the original
`InitSemanticSpec.lean` (source SHA-256
`a3d75f7e03d0a56ea9ded016484c8f5e94413a69254fd5a76cf7e6df11f4171f`).
Errors included unreduced match/conditional targets, insufficient induction
hypotheses and a duplicate public/private theorem name. The original log is
`attempt-1/InitSemanticSpec.log`, SHA-256
`83aced95a104286442631f6f60edffd529c17dff06db9efcc2a4cb93c57af20e`.
Source-only lexical checks had not established Lean elaboration.

Small proof-body fixes reduce the evaluator targets explicitly and generalize
the event/node identifier in two induction hypotheses. A separate renamed
`InitSemanticPrefixCheck.lean` contains the unchanged definitions and repaired
proof prefix, ending before `InertPurePost` and the larger simulation proofs.
It **PASSES** the same compiler invocation (4.628 seconds, sampled process-group
peak 574.91 MiB). Its four explicit axiom reports for `evalInitFuel_trace_mono`,
`evalInitSeqFuel_trace_mono`, `evalInitFuel_boot_mono` and
`evalInitFuel_visited_mono` contain only `propext` and `Quot.sound`.
This is partial model checking, not a compiled replacement for the full module.
Prefix source SHA-256:
`cfbcbb04c70e4b86e8aaee38a01fb9a95233e67e3cb1949d4245aebbec198dda`;
log SHA-256:
`39582030cfbf3656dc6e5047c504e1007acdf48d6330b99226616fbae2ca1e9c`.

The private duplicate theorem was renamed `evalInitSeqFuel_trace_mono_aux`.
The full module still **FAILS** (56 diagnostics, 7.057 seconds, sampled peak
584.76 MiB), starting in `evalInitFuel_inert_core`. The log is
`final-InitSemanticSpec.log`, SHA-256
`20f29a4b3fc90089cfca632078453b1b97361564b57f42ba151e027d8ee405d1`.
The parser and planner typechecks remain **UNRUN** because their prerequisite
module failed. No semantic preservation theorem is admitted by this checkpoint.

The unapplied companion with those limited proof fixes is
`initializer-pure-proof-elaboration-companion.patch`, SHA-256
`d33916cb8b45fd961bfa5734ca673aba637c9b465938961f5efb354c94649019`.
Its full source remains unaccepted. No production Lean changes are committed.

## Boundaries and next work

Repair and typecheck the full pure specification, parser and planner without
weakening the theorem statements or executed definitions; report genuine
counterexamples if the statements require correction. Then kernel-check every
relevant public proof's axiom closure. Even successful pure checks would leave
the independently identified C-to-object provenance, native target selection,
actual-planner differential execution, compiler/cache identity and full CLI
acceptance gates open. Apple currently falls back to the reference route in the
unapplied v2 source; this does not establish productive safe pruning.

The parent used canonical nonblocking compile locks, disk-backed TMPDIR and an
independent 48 MiB output allowance above the 10 GiB floor. Per-launch and live
resource/OOM checks and a 3072 MiB process-group RSS limit were enforced. All
children finished and the locks were released. Historical patches and receipts
remain unchanged. No C/emcc/link/archive/browser/device or remote commands ran.

## Subsequent pure repair checkpoint

The dedicated follow-up retained another unapplied proof repair at
`/home/ubuntu/.cache/lakeport/tasks/init-semantic-pure-repair-20261123/`.
Parent verified all 23 artifacts listed in its manifest. The combined patch
SHA-256 is `f3d7f32b6f1390f5125d583c4791967f2351eac1736deb6587d0e68c4d035f3c`;
the final specification source is
`2eb7f02c8d337528fdfc2be6323bc30ef7b20ae2d3a16a4f306e8e890674137e`.
The final run still fails with **16 diagnostics**, starting at line 1554,
7.504 seconds and sampled process-group peak 594.83 MiB. Its log SHA-256 is
`0d1e17f1b1f4d5938e5409e1c7771623337d4d1966d4f8f0223f4640f73fdabc`.
No semantic counterexample was established. Parser/planner, complete axiom audit
and pure runtime harness remain unrun. Intermediate logs survive, but full
intermediate resource receipts were overwritten; only the retained final-run
resource evidence is available. This gap is explicit and not reconstructed.
The child made no checkout changes, finished its compiler children and released
the locks. Its source-only checkout was subsequently archived and retired under
the [verified retirement procedure](source-only-checkout-retirement-and-detach-budget.md);
all separate task artifacts remain untouched. Production remains blocked.
