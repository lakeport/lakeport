# Independent conservative rebase review

Disposition: PASS for the additive conservative same-declaration-universe,
exact-same-registry rebase promotion gate at the source identities below.
No high or medium findings. App integration, bounded eviction, locality,
compiled Wasm/native conformance and full M3/G-F/G-P remain separate open gates.

## Isolation and reproducible evidence

Reviewed AGENTS.md, report40's final rebase disposition, reports42/44/45,
Rebase/RebaseData/RebaseFrame/RebaseCache/RebaseAudit, the checker, current
receipt and independent fixture/expectation files. Before execution,
`experiments/signal-rebase-review/snapshot.py` verified accepted receipt-bound
sources/artifacts, frozen signal manifest entries and new receipt bindings, then
hashed and copied 81 original inputs. Exact identities are in input-hashes.json.
All 81 originals, including both current receipts and accepted artifacts, were
rehashed unchanged after execution. No producer/upstream sources, receipts or
artifacts were written. No network, downloads, commits, hosts or devices used.

Reproduction from the project root:

```
python3 experiments/signal-rebase-review/snapshot.py
python3 experiments/signal-rebase-review/snapshot/packages/lakeport-memo/scripts/check-rebase.py
```

The completed fresh run is `snapshot/packages/lakeport-memo/evidence/rebase/attempt-2tzocz_s`
below the review experiment directory. Its receipt was preserved separately as
fresh-receipt.json before the deliberate failure-publication probe. checker.log
records PASS. There was one serial Lean compilation stream. The unchanged pinned
stock Lean 4.35 executable hash is
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`.
Accepted receipt hash remains
`831a3f50b4ebdba405daea8c2ade53d86a7338420e7f0b6ccc43f730380bdd10`;
signal source manifest remains
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.

## Universal proof audit

`resolve_via_own` unfolds the actual ordered admission checks. Equality of the
own-output result therefore implies equality for every requested output code,
even when an earlier authority fault preempts the output check. `agreeOn_sound`
combines this with exact finite lookup equality to produce the existing FrameOn.
Derived DecidableEq compares complete NodeInstance and Cell data, including
parameter code/value and identity metadata; it does not compare body closures
or infer code equivalence from a numeric epoch.

`runBody_success_frame` inducts on budget and transfers each successful child,
then its value-selected continuation at the actual remaining budget. Append
membership restricts the frame to the child and tail footprints. `runNode_success_frame`
keeps the identical registry, handle and node data, hence the same activation.
`valAt_success_frame` inducts on depth, uses root framing for lookup and resolution,
and supplies the smaller-depth hypothesis to the generic callbacks. It proves
actual reference operational successful Res equality at the same stack, depth
and budget, including typed value, direct trace, repeated ordered footprint and
remainder. No callback law remains assumed for the actual evaluator.

`cert_rebase` applies this result to every stack/depth/budget admitted by the
existing reference-only Cert. It retains stored cost and sufficient depth and
exact budget-minus-cost remainder. `entryValid_rebase` separately transfers the
existence of the derived root cell using the explicit root comparison.
`rebase_valid` therefore transfers every retained entry's external invariant.
The member-iff and sublist proofs apply to the actual List.filter; identity is
exact cache equality, preserving duplicates, all metadata and occurrence order.
`rebase_value_exact` and `rebase_targets_exact` apply accepted refinement of the
actual evaluators to the returned invariant-bearing cache. Their conclusions
are exact reference result equality, not equality to an unused model wrapper.
No registry change or App/runtime promotion is introduced.

## Executable checks and trust inventory

Fresh evidence reproduced all 14 independently specified oracle groups and all
nine real rawRebase executable mutants. Each mutant compiled before running the
unchanged oracles and failed the intended assertion: lookup_only→disposed_equal_cell;
resolve_only/any_not_all/head_only/short_footprint/compare_old_to_old→switched_trace;
ignore_node_cells→parameter_invalidates; invert_filter/always_empty→identity_retains.
Build/import failure was not accepted as a kill. The always-empty discriminator
requires genuine identity retention and hits. The duplicate tagged-entry probe
checks surviving need order [9,7,2]. New generation alongside a still-live old
handle correctly retains entries; explicit disposal/replacement drops dependents.
Omitting only a redundant root comparison is not claimed killed.

`expected.md` in the review directory froze three additional discriminators before
Probes.lean execution: seeded stack [X] rejects Q's hit and faults cycle X after
five logical charges with two bodies; seeded [P] faults cycle P after two charges
with one body; early graphEpoch failure remains identical across later authority
field differences and requested output mismatch. probes.log records all three PASS.
The first two confirm replay under intersecting stacks after identity rebase.

Exact ordered closures were independently matched for all 17 theorem declarations
and rawRebase/rebase. Let P=[propext], Q=[propext,Quot.sound], and
C=[propext,Classical.choice,Quot.sound]. P applies to resolve_via_own,
resolve_eq_all_of_eq_own, agreeOn_sound, agreeOn_refl, cellEq_sound, cellEq_refl,
rebase_member_iff, rebase_sublist and rawRebase. C applies only to
rebase_value_exact and rebase_targets_exact. Q applies to runBody_success_frame,
runNode_success_frame, valAt_success_frame, cert_rebase, entryValid_rebase,
rebase_valid, rebase_identity and rebase. No new admission or prohibited execution
escape was found. The four exact-audit canaries and corrupted-byte binding canary
passed. Exact audit output is retained in the fresh attempt's axioms.txt.

After preserving the fresh receipt, verify.py deliberately corrupted only the
snapshot's accepted receipt and reran the checker. It failed before Lean imports,
removed the previous current status, and retained attempt-f_pu59uw/failure.json
with bound-hash-mismatch diagnostics. failure-publication.log records the failure.
Fresh source/artifact bindings and original-byte preservation were independently
verified in verification.json. Review verifier initially assumed silent mutant
build logs; some builds emit harmless unused-variable warnings. That review-only
assertion was corrected to require successful generated artifacts and no errors;
no compilation was repeated and no semantic failure was hidden.

## Limits

This is conservative full-footprint scanning; no locality, run-once, asymptotic or
wall-clock improvement follows. ValidCache is a trusted typed Lean invariant with
erased proof, not untrusted decoder validation. Lean --run oracles and kernel
proofs do not establish compiled Lean Wasm/native runtime conformance. Successful
private caches retained after faults do not authorize App publication. The exact
registry and declaration universe remain fixed; changed code needs future explicit
revalidation/drop machinery. No architecture guarantee is downgraded.

## Reviewed additive source identities

- `examples/signal-memo/RebaseFixtures.lean`: `ff54ed93869ff1460feecc17663c614d31f6418d15d923f82cbac223876f7569`
- `examples/signal-memo/rebase-expected.md`: `263f144cbc53dc877e78ecf3fc33580fb69583dfdb077fd4c97ec0d7f0911e54`
- `packages/lakeport-memo/LakeportMemo/Rebase.lean`: `8c1651eea624c3e53cb0e211250ef277415606b2c0b15ceec8a46cfcb4c307dd`
- `packages/lakeport-memo/LakeportMemo/RebaseAudit.lean`: `cd54bfb92b860a06917f145c3f69954295d2901cd71aeb94055b7877ba345479`
- `packages/lakeport-memo/LakeportMemo/RebaseCache.lean`: `e75fdb944ccfdb11a1334afbcc2b8196340e83356197759e3759c9325e9fc949`
- `packages/lakeport-memo/LakeportMemo/RebaseData.lean`: `ad6b13dd3361bbe85dd7a5cc5c053a278458264d0a5142b2e8b3f4b3e4063682`
- `packages/lakeport-memo/LakeportMemo/RebaseFrame.lean`: `a2189d18b60e982095746c40b1eeb85802767d5f1d24da7b3d37ee816c1d3a8f`
- `packages/lakeport-memo/scripts/check-rebase.py`: `bfe3fc540cf42a76a0a634ece3b0474180c550735ef64afca29396ef30013f01`
