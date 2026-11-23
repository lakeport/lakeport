# Setup test workspace and evidence preservation

The managed-runtime test harness previously deleted an existing caller-supplied
`--work-dir` recursively before running its tests. This could destroy retained
evidence or unrelated files. It also overwrote an existing `--summary-out`.

The harness now requires a new explicit work directory and refuses existing
summary evidence. Summary preflight runs before workspace creation, and final
summary writing uses exclusive creation. Default temporary directories remain
uniquely allocated under the disk-backed Lakeport task root. Output destinations
resolve existing ancestors and dangling links before creation, rejecting symlink
destinations, canonical shared-memory paths and cycles. These are filesystem
preflight guards, not a hostile concurrent-filesystem sandbox.

Five lightweight test groups pass, covering existing evidence preservation at
the main entrypoint before any CLI launch, unique owned workspaces, direct and
multi-hop shared-memory escapes, symlink destinations, summary preservation and
symlink cycles. A controlled before/after run shows the old main deletes its
owned fixture marker and the repaired main refuses while retaining it. All
CLI/packaging stages in that control are mocked. No installer, compiler, tar/SDK
packaging, browser or device ran, and no compile lock was taken.

The control is retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/setup-workspace-preservation-control.json`.
Future selective Setup acceptance must preserve these guards when adopting the
reviewed candidate's newer test cases, use a new output directory per run, and
retain failed-run evidence for diagnosis rather than deleting it on retry.
