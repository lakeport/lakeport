# Source-only checkout retirement and next detach budget

Fourteen parent-owned terminal source preparation/review checkouts were retired
through standard `git worktree remove`, without force. Before each removal the
parent checked the terminal T3 run, no active run, exact expected branch/head,
clean worktree/index, absence of a Git worktree lock and the source-only task
scope. The only ignored files were small Python bytecode caches. No active
compiler task or accepted source-bound SDK checkout was retired.

Each entire source tree, including ignored bytecode, was archived first. Every
regular archive member was read back and compared with its original SHA-256,
size and mode; sources were checked again immediately before removal. All branch
refs remain intact. Owned historical document/code links retain exact small
compatibility copies at their original paths; these are not runnable complete
checkouts. The unchanged full archives and branch refs allow restoration.

The 14 trees are `t3-f3c716b0`, `t3-0ebd00d2`, `t3-7ef89120`, `t3-f91aa77a`,
`t3-64d0df17`, `t3-5bf51ebb`, `t3-a4e508e1`, `t3-50b71de1`, `t3-31ad7f22`,
`t3-057ca753`, `t3-322d0520`, `t3-60bcaac1`, `t3-ec0a23f2` and `t3-c472597f`.
The last pure-model task made no checkout edits, so it has no compatibility
files; its proposed sources and logs remain in its separate task directory.

Receipts, full member manifests, archive hashes, terminal-run records and scripts
are retained under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/source-only-checkout-retirement-20261123/`.
`summary.json` records 64,412 verified members in 218,677,523 archive bytes.
Observed free space increased from 10,869,030,912 to 11,715,522,560 bytes
(846,491,648 bytes, about 807 MiB). Concurrent filesystem activity contributes to
that delta. All branch refs and compatibility file hashes were checked again
after retirement. No historical receipt, source patch, shared build cache,
protected toolchain, unrelated checkout or main-worktree content was changed;
no global GC/prune or VM/host action occurred.

## Revised bounded renderer wave

The [previous insertion attempt](renderer-operations-final-core-acceptance.md)
passed its six kernels and candidate SDK but failed full-flat 10,000 in detach.
Its conservative retained closure continuation projection was 428,068,864 bytes,
8,638,464 bytes beyond the prior 400 MiB closure allowance. The new explicit
allowance is 440 MiB; no hidden overflow is treated as acceptable.

The new total projected increment is **896 MiB**: 96 MiB checkout, 200 MiB proof,
440 MiB coherent closure, 96 MiB stress and 64 MiB scratch. Before dispatch free
space must cover all 939,524,096 bytes above the unchanged 10 GiB floor. After
checkout creation its measured allocation must fit 96 MiB; current free space
already includes that allocation, so reserve only the remaining 800 MiB task
allowance, less actual task output already allocated. Unexpected outside-task
candidate growth must be charged too. Per-stage caps, actual disk free, RAM,
ancestor raw headroom, RSS, OOM and nonblocking canonical locks remain mandatory.
`renderer-next-wave-budget.json` records a passing launch projection with
38,576,128 bytes surplus at its observation time; every launch must recheck.

The next input is the [uncompiled combined detach candidate](renderer-detach-source-preparation.md),
SHA-256 `e93a14e296f2543c08ca36aa61db5ceb187412b37a25f63c8ee09c969ebe47bf`.
Python model comparisons do not admit it. Lean/refinement/downstream proofs,
FI62/FP48, direct Operations regressions, fresh six-kernel replay, coherent SDK,
generated/linked loops and unchanged linked-Wasm stress remain required.
The full flat run must complete all seven workloads at 10,000; raising engine
stack limits or accepting a partial completion marker would not close the gate.
App/browser, fresh CLI, initializer semantics, cross-host and final performance
acceptance remain separate downstream work.
