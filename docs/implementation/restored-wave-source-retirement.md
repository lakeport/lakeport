# Retirement of terminal source-restored wave checkouts

The parent retired the completed OPFS source-preparation checkout `t3-57cce96f`
after verifying all 4,611 tracked files and their stored Git blobs byte-for-byte
with SHA-256. It had zero untracked or ignored files. Its complete Git tree
`e78ddc421e7144fbf59194373035b5953cb3464a` and branch at
`b943546b1ad8e020b4e002fe248ee90b1bab3040` remain retained. Exact copies of its nine
owned files remain at their historical paths for file links. This is preserved
Git source, not a new full-source archive or runnable complete checkout.
Observed free space increased by 79,269,888 bytes; concurrent activity contributes
to the delta. The receipt, per-file manifest and stored-object verification are
under `polish-orchestration-ixh7p28u/tracked-source-checkout-retirement-20261123/`
in `/home/ubuntu/.cache/lakeport/tasks/`.

The same verified Git-source retention was subsequently used for the terminal
source-restored failed-wave checkouts `t3-e63e9879` and `t3-424b6e50`, and the older
source-only renderer review `t3-5b4504d1`. Their complete tracked file contents and
stored Git blobs were checked with SHA-256 before standard `git worktree remove`.
Their branch refs survive, ignored bytecode was separately archived and every
archive member reverified, and owned historical file links retain compatibility
copies. They are not complete runnable trees. Their exact current commits,
manifests, bytecode archive hashes and observations are retained under
`polish-orchestration-ixh7p28u/restored-wave-retirement-20261123/` in the same task
root. No force, global Git GC/prune, main-worktree edits or shared cache/toolchain
removal was used.

The two failed-wave checkouts had already reverted candidate Lean. Their actual
candidate snapshots, patches and compiled proof/SDK/stress artifacts remain
untouched in their separate task directories. In particular the old insertion
SDK receipt remains candidate-only and requires its explicit preserved-source
mapping; source retirement does not make its restored checkout coherent. No
accepted current source-bound SDK checkout was retired, and no historical receipt
was rewritten. The [focused witness repair](renderer-detach-witness-transport.md)
is separately scoped; full renderer and initializer acceptance remain open.
