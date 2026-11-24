# Browser SQLite OPFS hosted acceptance

[PR #6](https://github.com/lakeport/lakeport/pull/6) merged as
`402fd7db65943958fc16f794ef70de041c328c7e` after all nine checks passed in
[hosted run 45128900418](https://github.com/lakeport/lakeport/actions/runs/45128900418).
The shared main checkout fast-forwarded from `4cf66f38`; all 63 unrelated modified
or untracked paths retained their exact status, content hashes and staged/unstaged
binary diffs.

The parent downloaded artifact `storage-component-45128900418-1`
(ID `14796788100`) and verified all 46 source hashes, all 577 output hashes,
the pinned official provider SHA-512 and four browser/Node/Wasm/proxy file hashes.
The receipt SHA-256 is
`3a3e2de355652e708b0d6bbc62d69b8ff3c8aee67c8395e48243d5d10eee5d27`.
Its original source is GitHub test merge
`9ec9fe94d2213f71816406fdfed7ac48fbb5fb6c`, whose parents are precisely
`4cf66f38d79575ca38b08e2cdb27f486a60feb79` and PR head
`ed18a9a63dfa4c3ee83f00bcd21f915954dbf316`. The receipt was not relabeled as the
later merge commit. All 46 source files were checked again against merged main.

## Executed component result

Headless Chrome `157.0.8103.78` on hosted Linux executed both Dedicated Worker
phases against official SQLite-Wasm `3.54.1`. Worker 1 opened an explicitly
registered OPFS SAHPool VFS, consumed Lean-emitted query/transaction fixtures,
wrote exact int64/REAL/BLOB/null sentinel data and migrations, closed handles,
and paused/unregistered its VFS. A separately created Worker 2 initialized a
fresh SQLite module, observed the existing file before opening SQLite, and
verified persisted sentinel/Lean rows, migration version, read-only refusals,
V1 safe53 refusal and transaction rollback. It removed its own OPFS directory.
Both phases passed with zero skips, warnings, page errors, console errors or
worker errors. The page was cross-origin isolated.

The parent reran the pure report-admission validator against the retained report
and raw output file: two capability, two query, one transaction and one migration
line matched. Hosted Lean decoded all six browser lines exactly. The same hosted
step passed real Linux SQLite plus five exact Lean decodes, real Node SQLite-Wasm
12/12 with zero skips plus four exact Lean decodes, nine controlled VFS/capability
groups, six browser-report controls and the printed 55-subject standard-axiom
policy. The parent independently replayed the printed-axiom policy parser;
that parser is not another kernel replay.

## Scope and retained evidence

This closes the exercised browser OPFS/Dedicated Worker close/reopen component
gate. It does not establish process-crash durability, WAL support, storage
persistence permission grants, Safari/Firefox behavior, physical devices or full
application integration. VFS selection alone still does not raise capability
claims; persistence remains explicitly configured with driver-declared provenance,
and this OPFS SAHPool test reports WAL false.

Lean proves its executed pure codecs/admission contracts. Browser JavaScript,
SQLite-Wasm/OPFS, compilers, browser/OS and hosted CI remain trusted empirical
boundaries; receipts are unsigned local JSON.

Raw artifact, parent hash verification and main preservation receipts are retained
under `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/storage-browser-opfs-promotion/`.
The [preparation note](storage-browser-opfs-worker-acceptance-prep.md) remains a
historical source/lightweight checkpoint; its original unrun status is superseded
only for the specific hosted gate documented here.
