# Current Web consumer integration checkpoint

At this historical checkpoint, the current workspace-board application was not yet accepted against fresh CLI
`caba6ed9` and the insertion/detach SDK. Its two build attempts were resource-guard
halts, not passing builds or demonstrated application defects. No browser,
post-link callgraph or host acceptance is inferred.

The prior [reference-preflight acceptance](initializer-reference-preflight-acceptance.md)
remains passing: a fresh observed CLI, 28 productive initializer cases with
identical C/object bytes, 14 recovery faults and the identical installed-project
Wasm with actual Node checks. Its recorded warm command takes 13.713 seconds,
with initializer analysis 0.365 seconds.

## Actual consumer attempts

Task root: `/home/ubuntu/.cache/lakeport/tasks/current-web-consumers-20261123`.
Both runs invoked the committed `bootstrap_workspace_board_dist.mjs` against
separately staged workspace-board/ui-kit sources, a private Emscripten cache,
the actual new CLI and current 221-module archive. Manual initializer disabling
was removed from the environment. The outer watchdog used 3072 MiB RSS, raw
ancestor resource checks, disk-backed scratch and a 10 GiB projected disk floor.
The CLI acquired its own canonical compile locks.

| Attempt | Observed halt |
| --- | --- |
| `workspace` | Task output reached 336,310,272 bytes against its 335,544,320-byte cap. CLI terminated by the guard; no accepted output |
| `workspace-v2` | Larger 402,653,184-byte allowance; output was 315,662,336 bytes, but free disk 10,809,499,648 bytes minus the remaining reservation fell below 10 GiB. The guard terminated App emcc, reported by the child as exit 143 |

Maximum observed RSS was 1,257.2 MiB. The OOM maximum stayed 11. No compiler error
independent of the guard kill has been established. `checkpoint.json` binds
both result/refusal files; `final-resources.json` records released locks.
Failed receipts and logs remain failed and preserved.

## Preservation and next work

Hash-bound retirement journals under
`initializer-reference-preflight-20261123` preserve exact provider paths and
modes before removing duplicate generated files. `superseded-cli-duplicates-v6`
retires 187 files (286,429,184 allocated bytes) from the predecessor CLI build,
only where identical to the new accepted build. `completed-isolated-sdk-duplicates-v8`
retires 224 generated framework artifacts (205,332,480 allocated bytes) from the
finished comparison project, after its exact Wasm and Node checks.
`interrupted-workspace-sdk-duplicates-v9` similarly retires 224 SDK duplicates
from the first failed workspace attempt. Installed SDK/configuration, project
sources, app outputs, original receipts, distinct predecessor artifacts and the
new accepted CLI build remain. Historical replay or another warm build requires
restoring recorded paths, following any earlier provider chain, and verifying
all digests first. The attempted v7 cleanup used a nonexistent directory,
retired zero files and failed before writing its notice; v8 records the actual
corrected cleanup. Obsolete unique compiler artifacts have separate lossless
gzip preservation with stream-verified original hashes.

Next gates remain the actual workspace/benchmark/keyed applications, strict
bootstrap receipt and repository parity, linked current renderer inspection,
serialized Node/Chrome/Firefox suites, cross-host consumers and main integration.
The conservative disk guard remains unchanged; unowned processes, VM resources
and bare-metal host access were not used to work around the halt.

## Subsequent scoped acceptance

The [current Web acceptance](current-web-cli-sdk-acceptance.md) records the later successful source-verified reused build, actual Node/browser suites and SSG/chunk checks. Original failed attempts above retain their own status and digests.
