# Managed runtime bootstrap findings

The repaired shell/PowerShell installer does not establish correctness of the
separate `lakeport setup` implementation. Parent execution of the observed CLI
`53e267fe...` reproduces two gaps in
[Setup.lean](../../packages/lakeport-cli/src/LakeportCli/Setup.lean).

In an isolated `LAKEPORT_HOME` with explicit empty toolchain configuration,
`setup --web --dry-run --force --json` exits zero and plans a download from
`github.com/lakeport-dev/lakeport/releases/download/latest/`. Both the repository
and latest-release route disagree with the reviewed standalone installer. The
[packager](../../scripts/release/package-cli.sh) also names runtime archives with
a version component; setup's latest branch expects an unversioned runtime asset.
No live-release download was attempted in this reproduction.

A second actual CLI run supplies a local tarball containing only an invalid
`manifest.json` and a text marker, together with the tarball's correct SHA-256.
`setup --web --offline --json` exits zero, reports `setup.runtime: installed`,
removes the previous managed-prefix sentinels and replaces its configuration.
Those previous sentinels are preservation fixtures, not a claim of a functioning
old SDK. Nevertheless, a bundle with no SDK archives and the wrong schema must
not be admitted as installed or replace existing state.

Source inspection shows name-only tar-member checks, direct extraction, no
complete runtime-manifest admission before activation, deletion of the old
runtime before rename, and no transaction lock or rollback in that path. The
optional runtime packager currently copies archives and limited runtime files;
its compatibility with current strict SDK receipt/source/IR requirements needs
an executable fresh-project check. Archive integrity alone does not establish a
complete, compatible SDK or independently authenticated publisher identity.

A dedicated repair must align URLs and actual versioned asset names, validate
archive entry types and all required manifest/file/pin/target bindings, stage and
validate a productive runtime candidate, then activate with coherent config,
locking and recovery while preserving prior state on failure. The consumer and
packager must share their versioned contract and retain frontend-first release
ordering. Local synthetic rejection fixtures must be accompanied by an actual
packaged SDK fresh-project build; no publication is authorized by this test.

Both reproductions used owned disk-backed scratch, removed afterward. No shared
prefix, user profile, protected toolchain, network resource or production release
was changed. Exact JSON outputs, before/after hashes and CLI digest remain in
`polish-orchestration-ixh7p28u/setup-release-route-reproducer.json` and
`setup-incomplete-runtime-reproducer.json` under the task evidence directory.
These are CLI execution findings; shell/PowerShell installer acceptance remains
separate and unchanged.
