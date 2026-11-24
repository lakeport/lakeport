# Owned checkout retirement and Operations budget accounting

Three parent-created completed checkouts were retired after verifying terminal
T3 status, no active run, exact expected branch head, a clean index/worktree and
no active preservation lease. Their needed changes were already integrated in
the audit checkout; unaccepted candidate changes remain separate preserved
patches. This does not accept the Operations repair.

Before retirement, every tracked file and the small ignored Python bytecode
caches were archived. Every archived member was re-read and compared with its
original SHA-256. Complete member manifests, original commits/branches, task
links and archive digests are retained. Git branch refs remain intact. Standard
`git worktree remove` ran without force; no global GC/prune or shared cache,
toolchain, main-worktree or unrelated artifact deletion occurred.

The retired source trees are `t3-2c001ded`, `t3-dc1a9e6a` and `t3-9e508d2b`.
Their exact source archives are under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/retired-owned-checkouts-20261123/`.
`receipt.json` records the full verified mapping; each archive has a separate
member-hash manifest. Small compatibility copies of the owned review/doc files
remain at their original paths so historical file links still open. The source
archives and retained branch refs support restoring the retired full checkouts.
No historical receipt was rewritten. Observed filesystem free space increased by
196,296,704 bytes; unrelated concurrent activity can contribute to that delta.

## Preserve the original total budget

The [original staged recipe](renderer-operations-staged-acceptance-budget.md)
reserved 160 MiB for checkout and transient overhead. The child guard counted
that whole allowance inside its task directory after checkout creation had
already consumed disk outside that directory. This reserved the checkout again
as remaining task space. Current accounting separates 96 MiB for the new source
checkout from 64 MiB for in-task transient outputs. The original combined
856 MiB projection is unchanged, as are the 200 MiB proof, 400 MiB closure and
96 MiB stress allowances, 10 GiB disk floor, RAM/RSS/OOM gates and lock policy.

Before dispatch, free space must cover the complete 856 MiB increment plus the
floor. After checkout creation, its actual allocation must fit its 96 MiB limit;
current free space already reflects that allocation. The child then reserves
only the remaining 760 MiB task allowance, subtracting actual task outputs as
they accumulate. Unexpected growth outside the task must be included, not hidden
by rebaselining. Both per-stage bounds and actual free space remain fail-closed.
The corrected arithmetic and exact current observation are retained in
`operations-staged-disk-budget-v2.json` in the parent task directory.

The next wave uses the [compiled downstream proof-transport correction](renderer-operations-proof-transport.md),
SHA-256 `66ddcc0ed58ea8e88bbf69ad3ea4524e0ed9447888f1358cf3b5a9025b623ce8`.
Six-kernel replay, FI62/FP48, coherent current SDK and linked-Wasm stress remain
unrun on this correction. App/browser, fresh CLI, initializer semantic admission,
cross-host and final framework gates remain required afterwards.
