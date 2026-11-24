# Current CLI bounded framework acceptance and evidence custody

On 24 November the current observed CLI passed 36 bounded framework cases in
eight exact filters. This closes their previous older-binary-only scope; it is
not a full-framework, compiler, native-host, browser or performance acceptance.

## Observed binary and source binding

- CLI SHA-256: `caba6ed91c97f87c38b50279833227cabe64ef5ba696c3496d78227d81bed352`.
- Original captured build source: `7f43c8f17048fb4f111a904b62e5bdeafecdb004` (unchanged).
- Verification source: `a1eb6a77bd38de27e881e865c078723fdbff4d04`.
- Strict observed receipt verification: `ok: true`, `exact-input-closure-reuse`,
  runtime assets `exact-match`; retained build-object manifest supplied and verified.
- Acceptance JSON SHA-256: `fbf35981d03983d93c9a73ba7fe1219f36d83ebdefccd524994ede18456610e4`.

Raw commands, stdout/stderr, isolated per-filter JSON, source/binary pins and
resource observations are retained under
`/home/ubuntu/.cache/lakeport/tasks/current-cli-bounded-filters-20261124`.

## Executed scope

| Filter | Cases passed | Raw summary SHA-256 |
| --- | --- | --- |
| `tsx.` | 2 | `505645e097517191ae67c811f72592e11ced1496848ba024b0aca22bbc52efe7` |
| `css.` | 27 | `35c2f652bed2e742818e6dc3e0aa516037cf4a24ddb74df3f4667a42465a00fe` |
| `utilities.` | 2 | `6ecdbe793aae64639d58fb7136a491bdbc4dddeb884f792eb1a7f24ea8e14b2c` |
| `project.desktop_variant_normalization` | 1 | `223c48019c7380d60947927ac9c59fa834c3731b0e65b8e34ab55983e2226725` |
| `project.plugin_manifest_and_discovery` | 1 | `c1820d3d21695b0ae14c5cd62b18e5671e67ad9045b0f50f46b51414b0b92846` |
| `project.native_packaging_requires_app` | 1 | `027daddabc5fc27128b915ea7935804fcaf7ddeaeb60600d749c0c4fb551337b` |
| `project.plugin_web_staging` | 1 | `4c822381f849ba6ca8eba244a6149e0e7987b776876a5e05a4ddf1db206525a2` |
| `pipeline.vite_hooks_assets_env_tailwind_unit` | 1 | `373c6a56625e6132dec58417645ae99a6cce359e77bf407b6a8550f1e3a3c4e8` |

All eight launches exited zero; their JSON counts are checked against exact
expected counts, not just a zero exit code or a nonempty output. The CSS filter
also matches `lpcss.`. These cases exercise in-process lowering/encoding and
small project/file/Node plugin fixtures. They launch no Lean/C compiler. The
Android/iOS missing-application case verifies early refusal, not device packaging.

Canonical nonblocking compile locks were held for coordination. Admission and
per-command watchdogs enforced 16 GiB host/ancestor-cgroup headroom, 10 GiB disk
with a 16 MiB output reservation, a 3072 MiB sampled process-tree RSS limit and
120-second command deadline. Highest observed child RSS was 103.3 MiB. Source,
binary, config and retained-manifest hashes were checked after every command.
Task-local test project copies were removed by the runner; evidence remains.
These short single runs are functional evidence, not stable timing measurements.

The other framework filters remain separate: these 36 passes do not inherit
older scheduler/object-cache results as a new unfiltered current-binary pass.

## Historical export relocation

Before execution, local disk was below the build floor. Ten older proof exports
were streamed into a gzip tar archive on `windows-dev`, with no local archive
output. Every remote member and the archive SHA-256 were verified before local
copies were unlinked. Process file descriptors/maps were checked before transfer.
This was bounded storage maintenance; no compiler ran below the floor.

- Remote archive: `/c/Users/russell/Lakeport/historical-proof-export-retention-20261124-v37/artifacts.tar.gz`.
- Archive SHA-256: `14df4a3870a4be759834a17319ac30569dd4d93bd255922e00bdffe9a6b14f4f`.
- Journal SHA-256: `edc1e3989bebb0c86eecabd2be099f36b845cd6c4978632011284f70c02c356d`.
- Local plan/journal/completion: `initializer-reference-preflight-20261123/historical-proof-export-relocation-v37` under the task root.
- Allocated local bytes retired: `496304128`; remote archive bytes: `77010594`.

The source paths and SHA-256s of historical receipts are unchanged. To replay an
affected historical receipt, retrieve and verify the remote archive, restore its
recorded member to the journal's original source path/mode, then verify the raw
member SHA-256. Do not assume those raw paths remain present. Current Operations
and initializer raw exports, current module caches/SDK/CLI, toolchains, receipts,
source and logs were retained locally. Storage remains close to its floor; this
cleanup does not admit a broad build without a fresh projected-space check.
