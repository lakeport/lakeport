# Initializer independent-kernel replay acceptance

All six independent kernels pass the initializer semantics bundle at source
`3055391e46d0f587c1e062f7fc205c4d7fc74f23`. This closes the independent logical
replay gate for the seven modules listed below. It does not establish whole-CLI,
C/compiler, native-host, browser, split-loader or release acceptance.

The [retained bundle receipt](../../tools/proof-audit/evidence/initializer-semantics-3055391e/bundles/initializer_semantics.json)
is an unchanged copy of the task receipt; its original source identity is retained.

## Compiled and replayed scope

Fresh Lean 4.35.0 compilation and official-header/import binding cover the seven
production initializer modules and their four repository dependencies (`Ffi`,
`Types`, `Toolchain`, `Build.LeanScheduler`). All inspected non-helper theorem
subjects, including private and compiler-generated injection/projection theorems,
were exported. The two mandatory subjects include the actual planner's
`decideInitTreeshakeWith_sound` and the spec's
`prunePreservesAdmissibleObservableTrace`; omission refuses the bundle.

| Target module | Replayed subjects |
| --- | ---: |
| `LakeportCli.InitSemanticSpec` | 94 |
| `LakeportCli.InitCParser` | 12 |
| `LakeportCli.InitSemanticPlanner` | 38 |
| `LakeportCli.InitObjectAudit` | 3 |
| `LakeportCli.InitArtifactBridge` | 2 |
| `LakeportCli.WasmCache` | 48 |
| `LakeportCli.NativeOpt` | 4 |

All 201 subjects passed the exported-term/type-digest and standard-axiom policy.
Only `propext`, `Classical.choice` and `Quot.sound` are permitted. This is not a
claim of 201 separately authored public semantic theorems: the inventory includes
private lemmas and generated structural theorems. ArtifactBridge's two generated
subjects do not prove its IO or physical C/object association.

| Independent checker | Exit | Wall seconds | Peak RSS MiB |
| --- | ---: | ---: | ---: |
| `leanchecker` | 0 | 9.9 | 566.5 |
| `leanchecker-paranoid` | 0 | 16.108 | 586.6 |
| `lean4lean` | 0 | 16.779 | 490.9 |
| `nanoda_bin` | 0 | 6.743 | 226.5 |
| `con-leche` | 0 | 13.177 | 473.1 |
| `con-ron` | 0 | 6.765 | 514.2 |

The retained NDJSON is 37,076,594 bytes, SHA-256
`809a2211aee3cd46d608585be3fb2b9f7b27bd43585d8e6b00601f114226bbf9`.
It is stored under the disk-backed task's `cache/exports/initializer_semantics.ndjson`.

`verify_receipt.py --require-transitive-sources` passed with `verified=true`,
`export_reverified=true`, six of six kernels and zero errors. Adding
`--require-sandbox` fails closed with exit 1 / `FAIL_CLOSED_SANDBOX_REQUIRED`:
the actual bwrap probe reports unavailable AppArmor/user-namespace support.
No host setting or sandbox requirement was bypassed to claim sandbox acceptance.

## Staged execution and resource limits

The first admitted wave compiled Spec, Parser, Planner, ObjectAudit and
ArtifactBridge, then halted during WasmCache compilation under its projected disk
reserve. The second wave freshly completed WasmCache/NativeOpt compilation,
inspection, root compilation and export, but stopped its first checker when the
disk reserve became unavailable. Both failed attempts and original receipts remain.
No semantic counterexample or proof rejection was established by either halt.

After further verified retirement/relocation, the final checker-only stage
revalidated current sources, import closure and module-cache artifacts, inspected
all seven modules again, and recompiled the synthetic import root. It reused the
successful exact-command export from the second wave after checking the complete
command/subject list and export checksum. `resume-v3/export-reuse.json` binds that
reuse; the receipt's export timing remains the original observation, not a new
export measurement. All six checkers then executed successfully in the final stage.

The compile/export waves reserved 192 MiB total task outputs. The final stage
reserved 4 MiB additional outputs because the compiled modules and export already
existed; it still ran all six checkers. Both stages enforced the original local
16 GiB host/raw-cgroup memory floors, 10 GiB disk floor, 3072 MiB owned-child RSS
limit and nonblocking canonical compile locks. Fresh compile/export peak observed
RSS was 1106.6 MiB. Detailed resource-refusal reasons were not retained by the
first wrapper; its command/failure receipt records the refusal. The second wrapper
adds the explicit resource record. Disk occupancy changed beyond this wave's
recorded allocations; the other writer was not identified. Final replay telemetry
records 47.42 GiB host availability, 25.98 GiB raw cgroup headroom, 10.13 GiB free
disk and OOM maximum 11, unchanged. These are observations, not isolated performance
or physical-memory guarantees.

## Owned cleanup and restoration

The task used exact-byte retirement and lossless remote relocation to regain
local space. Original historical receipts were not rewritten. No active toolchain,
current accepted CLI/SDK provider, raw proof export or unrelated cache was deleted.

| Cleanup journal | Result |
| --- | --- |
| v33 | 321 exact duplicate historical CLI compiler artifacts; 352,030,720 allocated bytes retired |
| v34 | 26 terminal compressed archives relocated unchanged; 725,241,856 allocated bytes retired |
| v35 | 66 exact duplicate terminal renderer compiler artifacts; 126,005,248 allocated bytes retired |
| v36 | 337 terminal compiler artifacts/rejected-build blobs relocated in a streamed archive; 249,536,512 allocated bytes retired |

Duplicate providers were checked before unlinking, with no mapped/open source
artifact observed. Restoration journals bind source/provider paths, bytes,
SHA-256 and modes. Archive relocation produced only small local journals: no
large local intermediate archive was created. Remote source archives and all v36
members were checksum-verified before local retirement. The existing `windows-dev`
VM had more than 80 GiB free; no VM resources or accounts were changed.

The v34 remote directory is
`/c/Users/russell/Lakeport/completed-audit-archive-retention-20261124-v34`.
Its journal lists the 26 checksum-named original `.gz` files. The v36 remote
archive is
`/c/Users/russell/Lakeport/completed-audit-compiler-retention-20261124-v36/artifacts.tar.gz`,
SHA-256 `4a993145e102d2194a861ac70b89a51eb5fa8d0a251855f3a1652620117e8788`.
Its 337 numbered members map to original paths in the journal. Retrieve and verify
the archive/member bytes and modes before historical replay or following an older
restoration-provider chain. Earlier retired-worktree archives and rejected-build
blob providers now require this relocation step; they are preserved remotely.

Task root:
`/home/ubuntu/.cache/lakeport/tasks/initializer-independent-replay-20261124`.
Cleanup journals and runner sources are under
`/home/ubuntu/.cache/lakeport/tasks/initializer-reference-preflight-20261123`.
The task `acceptance.json` binds all raw results, wrapper sources, auditor/verifier
and cleanup completion records. It does not claim one uninterrupted green run.

## Trust and remaining delivery gates

The semantic theorem retains its named program/verified-object, admissibility,
finite-execution and allocation assumptions. Logical replay validates the actual
proof terms, not C recognizer adequacy, compiler correctness, filesystem snapshots,
FFI, loader/OS behavior or arbitrary application effects. The separately recorded
production IO and native/Wasm differentials remain necessary evidence at their
original revisions. No application JS or remote execution fallback was introduced.

Production split loading, current Apple repaired-SDK host acceptance, remaining
native delivery/HMR cases, final statistical benchmarks and main/release integration
remain open. The audit PR remains draft; nothing was merged or published here.
