# Operations core acceptance — halted, not accepted

2026-11-23, parent `ef79ce290e1c0aa37dbbc1fc80c7a8a8f49398c3`.
Overall **NOT PASS**. Lean checkout restored to parent; this commit contains only
proof-bundle wiring/tests and this handoff. Historical evidence is unchanged.

Artifacts: `/home/ubuntu/.cache/lakeport/tasks/renderer-operations-core-20261123`.
`handoff.json` records exact source/output hashes, guard observations and gates.
The prior patch `7efabe39c50134b723614e75077885d13a32dda760a12c4a7dbe69381c438e2c`
was verified and applied locally. Its fresh Operations compile and 96-case runtime
regression passed. Generated C and olean match the prior digests exactly:

- C: `1a02b627799dcedf40be5879b52ecf5929fdb62106d4fa0d25d164571d43b590`
- olean: `9bcec83843f559e32ac3ab5b0ea80bcc03a473521609a5eca67c7504c9299323`

The proof build exposed a real downstream compile failure in
`Diff.Forest.kidsOf_insertSibling_inside`: `simp [insertSibling, hi]` no longer
reduces the tail case with the optimized wrapper. A first Operations-only simp
attribute experiment compiled Operations but still failed that downstream proof.
A subsequent private equation lemma preserves the original structural equation
with recursive calls expressed through the public operation; it is **UNCOMPILED**.
No downstream source was edited. All original theorem signatures remain intact
(83 declarations including private theorems; the prior public inventory was 80).

The unaccepted follow-up is preserved as `operations-core-unaccepted.patch`, SHA-256
`f9f837764c6335cfbd56383ab65a209ec7072d9bb16618656922e3c8aba29b8e`.
Its Operations source SHA-256 is
`6ca673355706223608a17a23a62f2c9909279eec93b38be4cc7e454b89264f1a`.
Do not confuse it with the compiled original candidate. Neither is accepted.

## Disk halt and execution limits

The initial 856 MiB staged projection fitted: 11667447808 bytes free, 10 GiB
floor. Before the next launch, the disk guard recorded 11578130432 bytes free
and 846196736 projected bytes remaining: projected free 10731933696, short of
the floor by 5484544 bytes. No compiler was launched after this halt. No pruning,
relocation, cache mutation or retry after the halt was used to bypass the budget.
The guarded script retains actual per-stage allocated-byte allowances and checks
disk/host/raw finite-ancestor/OOM during owned children, with canonical nonblocking
locks, j1/thread limits and 3072 MiB PGID RSS limits.

Harness setup failures remain in the logs. An initial proof invocation used
`runpy` and therefore did not install the intended in-process guard override;
it ended with the downstream compile failure. The corrected invocation imports
the maintained auditor and installs the guard on its actual runner. Thus this
wave does not claim every launch met the intended continuous staged watchdog.
No evidence is promoted from that invocation. No stack increase was used by
the corrected task wrapper. No remote/device/browser/app/CLI work was launched.

Final handoff observation: disk 11574464512 bytes free, host MemAvailable
51681517568 bytes, raw finite-ancestor headroom 32008572928 bytes; ancestor OOM
counts unchanged at 11 (leaf scope 0). All owned children finished; both canonical
locks were acquired nonblocking in order for cleanup verification and released.

## Gates and next step

The maintained indexed bundle now explicitly includes Operations alongside its
existing seven modules. Its inspector selects all non-helper Operations theorems
and retains transitive-source/export binding. Six plumbing tests pass using doubles;
these are **not** kernel replay. Actual subject count/export remains UNRUN; the
historical 264 subjects are not relabeled as current acceptance.

Gate 1 is incomplete: original candidate compile/96 cases PASS; downstream proof
compilation FAIL; six kernels, FI62/FP48 and current generated/linked code inspection
UNRUN. Gate 2 coherent current 221-module SDK and verifier UNRUN. Gate 3 linked
1 MiB Wasm/native stress, flat-10000 all seven cases, bounded deep/branch/adversarial,
direct invalids and RC teardown UNRUN. Sandbox-required remains unavailable/failclosed.
App/browser acceptance remains required in its later stage, outside this budget.

Next: restore sufficient disk margin without touching protected/historical/leased
inputs; recompute actual output plus remaining allowances before launching. Apply
the preserved follow-up only to a fresh authorized checkout, regenerate current
proof inventory, compile Operations and `Diff.Forest` first, and resolve any proof
compatibility failure within Operations. Then run the complete six-kernel indexed
bundle with source/export verification, FI62/FP48, coherent 221 SDK verification,
and linked native/Wasm stress under the original stack limits. No core acceptance
or repair commit is authorized by the partial results in this record.
