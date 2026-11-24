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

## Final reverted wave and Apple source follow-up

Two further terminal, clean checkouts were retired after current T3 metadata
confirmed completion with no active run: `t3-61db9831` at `b91fe2f4` and
`t3-ceae28c3` at `d6f3058b`. Both had restored their candidate Lean sources.
The parent verified all 9,172 tracked files against their retained Git object
contents with SHA-256, retained branch refs and separately verified ignored-file
archives, then used standard worktree removal without force. The final-core
handoff and three historical indexed-renderer file links retain exact copies.
Their candidate sources, proof/SDK caches and command evidence remain untouched.
Per-file manifests and pre/post receipts are under
`polish-orchestration-ixh7p28u/final-reverted-wave-retirement-20261123/`.

The terminal Apple artifact-retention follow-up `t3-11c4e036` at `5c8430b7`
had halted before its heavy build. All 4,581 tracked files and stored Git blobs
were verified the same way, its seven owned harness/documentation paths remain
available, and the complete branch is retained. The actual accepted Apple SDK
producer checkout, archives, remote runtime caches and checkpoint evidence were
not removed. Receipts are under
`polish-orchestration-ixh7p28u/apple-source-followup-retirement-20261123/`.

Observed free-space deltas were 157,302,784 and 78,548,992 bytes respectively.
Concurrent activity contributes to those observations. These retained Git
source views and compatibility files are not complete runnable checkouts. No
historical receipt was rewritten, no main-worktree edit was touched, and no
toolchain, shared cache, host or VM resource was changed.

The completed pure-repair checkout `t3-fc478b14` at `aa55965a` was subsequently
retired after the same terminal/clean-tree checks and verification of all 4,675
tracked files and stored blobs. Its handoff remains at the original file link,
its branch is retained, and the Spec olean, source candidates and every command
receipt remain untouched in the separate task directory. Observed free space
increased by 81,854,464 bytes. The receipt is under
`polish-orchestration-ixh7p28u/completed-pure-wave-source-retirement-20261123/`.
The parent's later [pure component acceptance](initializer-pure-component-acceptance.md)
has its own sources and evidence; retirement does not relabel the preceding
incomplete wave.

Two completed documentation/CI source checkouts, `t3-b6f78cf3` at `39712a93` and
`t3-164168ae` at `7b0ab38a`, were also retired after terminal metadata, clean-tree
checks and verification of all 8,630 tracked files against stored Git blobs.
Their owned documentation/scripts/workflow files remain at historical paths,
complete branch refs and ignored-file archives survive, and no compiled SDK or
toolchain was removed. Observed free space increased by 133,988,352 bytes.
The full receipt and per-file inventories are under
`polish-orchestration-ixh7p28u/terminal-docs-checkout-retirement-20261123/`.
