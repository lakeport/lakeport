# Independent bounded fixed-graph memo review

Disposition: PASS for the bounded fixed-graph proof/fixture promotion gate at the
hashes below. No high or medium findings. This is not full M3 completion or App,
transaction, eviction, delta, run-once, asymptotic, native or Wasm conformance.

## Evidence and isolation

The owned experiment/report paths were absent before review. The original current
receipt was `attempt-e65b2lum`. Before execution I verified every bound source and
artifact against it, every frozen upstream source/artifact manifest entry, and
the actual Lean binary. The signals source manifest is
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.
The pinned Lean 4.35 binary SHA-256 is
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.
Exact original artifacts and both upstream manifest identities are preserved in
`experiments/signal-memo-review/verification.json`; original receipt is copied
alongside it. No implementation source/evidence or upstream cache was written.
No downloads, network, hosts, devices or commits were used.

One fresh checker ran serially from a copied source snapshot, with only SIGNALS'
absolute root adapted (PROJECT/ROOT resolve naturally into the snapshot). Its
output lives under snapshot/packages/lakeport-memo/evidence/attempt-td7g0lb3;
checker.log reports 24 theorem audits, 19 runtime oracles, four audit canaries,
and all eight named mutant kills. Upstream cached imports were read only.
Original current sources were rehashed after checking: no drift.

## Theorem and executable adequacy

`ValueCorrect` requires exact dependent `Res` equality with reference `valAt`,
including outcome, direct evidence, repeated footprint and remainder, for all
fixed g/R, depths, arbitrary stacks, typed handles, budgets and valid caches.
Its cache-validity conjunct is unconditional, covering faults and exhaustion;
its success conjunct constructs the certificate actually stored by `value`.
`value_correct` proves the actual recursive evaluator: the smaller-depth induction
hypothesis discharges every recursive callback premise of `node_correct`, whose
body recursion is proved by strictly decreasing budget in `body_correct`.
This is not a theorem merely about an unused callback wrapper.

`Cert` refers only to reference `valAt`. Its premises are finite sufficient
cost/depth and footprint-disjoint stacks, satisfiable at empty stack and their
stored bounds. Costs compose by read1+child+tail and node1; need composes by max
then node increment, independent of caller depth. `node_cert` obtains root
absence from reference successful semantics, not an assumed optimizer equation.
Full typed key equality and full transitive ordered footprint disjointness guard
hits; unsuccessful guards execute the ordinary miss path. A hit preceding explicit
cycle/resolution checks is safe under this invariant and the checked certificate.
Only successful derived nodes insert; sources, faults and exhaustion do not.
Entries contain first-order typed handles/values/lists/naturals, no retained
ReadM trees or continuations. All audited axiom closures match the exact inventory;
no proof escapes, native_decide or BV/native axioms were found.

`targets_correct` proves equality to the independent ordered reference fold,
threading exact remaining fuel and preserving prefix footprint on a later fault.
It also preserves cache validity on every result. Arbitrary cache removal is
semantically permitted, so retention is a separate behavior test, not an alleged
consequence of the equality theorem.

## Independent executable checks and findings

Low coverage observation, remedied in review evidence: the implementation's 19
runtime fixtures did not exercise the ordered-target fold directly. Before
execution, review expected.md froze three additional discriminators: [C,C,stale]
produces exact late fault, repeated footprint and remainder8 at budget10 with one
actual hit; [stale,C] faults immediately with remainder10; [C,C] at budget1
exhausts while retaining C. Ordered.lean executes all three against the reviewed
snapshot; ordered.log records three PASS lines. An initial review-only missing
GraphExamples namespace import caused setup errors, preserved separately in
ordered-setup-failure.log; this was corrected before semantic execution and is
not counted as a test result. Minimal optional remedy: include these three
ordered-fold checks in the package's future fixture inventory. No implementation
fix is needed for promotion.

I independently recounted chain5, seeded C4/B2, two reads4, reuse7, diamond9,
conditional2, list5 and nested-fault6 charges, agreeing with exact fixture tuples.
Root value direct evidence is []; repeated diamond/list footprints remain intact.
The disclosed initial diamond/list corrections are arithmetic repairs, not
runtime changes. Earlier attempt-79wlg002's original faulting-child-discard log
indeed contains 17 PASS lines; the current nested fault/exhaustion tests address
that prior coverage gap. The original logs remain untouched.

The five guard/key/resource source mutations fail their named proof declarations
(eligible_iff, lookup_handle, value_correct). The three cache-discard mutations
compile the executable modules and fail named late/nested fault or exhaustion
oracles. Fresh diagnostics reproduce this; import failures are not counted as
kills. The checker deletes the current status before work, writes it only after
all proof/oracle/mutant/rehash checks, and does not accept old attempt success as
current evidence. Historical attempt directories and loose old artifacts are
not promoted into the receipt.

## Exact reviewed source identities

- `packages/lakeport-memo/LakeportMemo/Certificate.lean`: `02642b7f482bc4792fb218758650083379bfb8164d3ef31d8d63a05f8df18f66`
- `packages/lakeport-memo/LakeportMemo/Evaluator.lean`: `994d91cf878b4ccd74f5ebba834c7680f97631425ec0cdf91378d7d18a74eb25`
- `packages/lakeport-memo/LakeportMemo/Composition.lean`: `babe25eebd1dce08987f5efd10299f83d79ab3afdcbbedc94cd987e1f2547976`
- `packages/lakeport-memo/LakeportMemo/Footprint.lean`: `c1187e21ad7c70b15b8a469ec83fb55d46aa8d2a4330edf3731c7e143f46b1ea`
- `packages/lakeport-memo/LakeportMemo/Refinement.lean`: `35e37bf4a0de02360f65b9894b88e1b756ea81be3ea5fead06872cbfafd46992`
- `packages/lakeport-memo/LakeportMemo/Targets.lean`: `1905cc9403368228c2b8ccd7ff84323f9993566f7ee8116dd0c95e88a48fa1c6`
- `packages/lakeport-memo/LakeportMemo.lean`: `692ab43c2874efeb33f7f28e765d35ee4788f9dcd19d1ff10ea3faf79766dc0b`
- `packages/lakeport-memo/lakefile.lean`: `5593c815b6350ad5394b5f359f91afc652028e7c9683456e32d4bb897f2c4035`
- `packages/lakeport-memo/lean-toolchain`: `ca5f1f601d34c49079e38d7e7041eb0f2a9c227fbc1df0f404820069a052330c`
- `packages/lakeport-memo/Audit.lean`: `2d3ac0f0d5a8dbe6a6d67fbbbef240679677195adeeb9e37b1c1ff16837cce05`
- `packages/lakeport-memo/scripts/check.py`: `0199bc2822deedbd44f7865dec9e3fc044e998e178ff55b92d1f7c7a927b8c7c`
- `packages/lakeport-memo/scripts/mutants.py`: `cc9d0abcd97085cbcf3c0dfa07939fc7f5e64d7c7093dd7e6cb1c3a3a6601f81`
- `examples/signal-memo/Fixtures.lean`: `d0e90b977a0782fa01023abec390d29aba8df3b46280120004e37a21ca9c0057`
- `examples/signal-memo/expected.md`: `8ff5c863bd46e9b999dbe47f93b1729205075752dfbfe3d343c89c32c020eccc`
