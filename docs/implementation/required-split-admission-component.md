# Required split admission — component acceptance

An explicit split request now fails when no actual split result is produced.
`admitSplitOutcome` checks the executed emitter's outcome, and WebBuild propagates
manifest errors as build errors instead of converting them into JSON `null`.
Automatic/no-split behavior remains separately exercised. Production progressive
split loading is still unimplemented; this repair does not enable it.

## Executed before-control and repaired component

The same native-C test driver linked against the retained pre-repair objects
reproduces the failure: a required request with Binaryen unavailable returns a
successful `eager-core` manifest. The control asserts that exact manifest mode
and its expected test failure; an arbitrary nonzero exit is insufficient.
Those old objects match the source at integrated main `0db984c6` and their
original retained-build manifest. The tested driver calls the real emitted
`WasmSplit.emitHydrationManifest` symbol, not a mirrored algorithm.

With the changed emitter, all seven cases pass through both `lean --run` and a
C-compiled native driver:

| Case | Required result |
| --- | --- |
| Required, missing Binaryen | Refuse; no fresh manifest |
| Automatic, missing Binaryen | Admit eager core |
| Explicit no-split | Admit eager core |
| Required, malformed Wasm | Refuse inspection failure |
| Required, no splittable functions | Refuse empty target set |
| Required, Binaryen exits 47 | Refuse tool failure |
| Required, real Binaryen split | Admit deferred split manifest |

WasmSplit, WebBuild and Cli compile with warnings as errors. Three guard theorems
name the executed pure admission decision and report `propext` only. The native
driver freshly compiles those three modules and explicitly reuses unchanged-source
objects from the prior observed CLI. This is isolated component execution, not
an assertion that every CLI consumer was rebuilt. The version text changes from
`native ELF` to `native`; its final executable output remains a separate gate.

The durable [driver](../../packages/lakeport-cli/tests/RequiredSplitRuntime.lean)
has identical bytes to the executed task-local driver. The
[fixture materializer](../../packages/lakeport-cli/tests/required_split_fixtures.py)
reproduces the tested WAT, failing-tool bytes and all seven expectations. It
creates fresh disk-backed cases but does not compile them or claim acceptance.
Assemble the marked productive cases with the configured real `wasm-as`, then
run the compiled driver with each case's `web_dir`, `request`, and `expected`,
setting `LAKEPORT_TOOLCHAIN_CONFIG` to its `config` before each process.

## Evidence and remaining gates

Raw source/tool pins, commands, outputs, object provenance and before-control are
under `/home/ubuntu/.cache/lakeport/tasks/split-required-admission-20261124`:
`component-v1`, `driver-v2`, `runtime-v1`, `native-v1`, `native-driver-v2`, and
`baseline-v1`. Initial harness map-type and C-source-root errors are retained;
only the corrected stages passed. The native driver SHA-256 is
`7c192db2a8e47b764ce65442caafba47aa36d1fe571d1921dda69bbc4829889a`.

Every compiler/process launch used canonical nonblocking locks, sequential jobs,
a 3072 MiB sampled RSS watchdog, host/raw-cgroup memory floors, a disk floor and
a projected 256 MiB output cap. Existing CLI/build providers were not overwritten.
No hosted CI, publication, deployment or claim of physical cancellation is added.

## Coherent CLI acceptance (24 November)

The coherent incremental CLI build at `6aabe20a` passed through the maintained
observed-capture runner and `build.sh`. The build regenerated downstream Lean
consumers, reused C objects only when their generated-C hashes matched, linked
`Main`, and bound the retained object manifest into the new receipt. It took
411.864 seconds with peak child RSS 1916.1 MiB. This is one observed build,
not a statistical benchmark.

| Artifact | SHA-256 |
| --- | --- |
| Linux CLI (90,580,856 bytes) | `eefe5409c7d35cc53eb3c5eb8d485448e0bf00b51b82b465b51b6a7a398e78a3` |
| Observed build receipt | `184ee663b68f7dbb97143f48af15848d6c1b11b9eba8980922e4e390705b2024` |
| Retained build manifest | `a780d7f3c4bed4a568d6c742891d28ffa00577f11c260d76f94f3be27b9df857` |
| Full-CLI acceptance summary | `2a651051bcec7d914fbc3a01b9d149eb2f845b2e1f4e9e22282296e465595332` |

Strict receipt validation passed with exact commit/input closure and exact
runtime assets. `--version` prints `lakeport 1.0.0 (Lean 4.35.0 native)`.
The rebuilt CLI's real Binaryen framework test passes. Against a fresh copy of
`examples/benchmark-conformance` and the current 221-module SDK, actual CLI
commands verify:

- `build web --no-split`: success, eager-core manifest.
- `build web --split` with real Binaryen: success, split artifact manifest.
- `build web --split` with a private SDK facade whose `wasm-split` exits 47:
  nonzero exit containing the propagated hydration-manifest error, with no fresh
  hydration manifest.
- Project `split = true` with that same controlled failure: the same refusal.
- Explicit `--no-split` overriding that project setting: success, eager core.

The facade links the other tools read-only; the installed SDK is not modified.
These tests prove command admission and artifact generation. They do not prove
joint instantiation of the split modules or production progressive loading.
An initial harness incorrectly expected an application without deferred-route
settings to have no split targets; forced splitting selects fallback targets.
The successful split and that harness failure remain recorded in
`cli-acceptance-v1`; the corrected fault-injection suite is `cli-acceptance-v2`.

The parameterized [full-CLI runner](../../packages/lakeport-cli/tests/required_split_cli_test.py)
retains the exact executed v2 case commands and assertions; its setup accepts
explicit receipt, retained manifest, toolchain and private work-directory paths.
Help/syntax and case-body identity checks pass. It has not been rerun as a second
full suite merely to repeat the same cases.

Evidence is under the task root above: `cli-capture-v1` and `cli-acceptance-v2`.
The old CLI capture remains historical and is not relabeled. Completed native
component executables and obsolete compiler outputs were retired with hashes in
`task-cache-cleanup-20261124/retired-generated-artifacts.json`; replaying those
older executable stages now requires rebuilding from retained sources.

All launches retained the 3072 MiB RSS bound, canonical compile locks, memory
floors and projected disk allowances. Final acceptance observed 39.03 GiB host
available RAM, 22.58 GiB raw cgroup headroom, 10.35 GiB disk free and unchanged
ancestor OOM maximum 11. No hosted CI was used for this acceptance.

Independent six-kernel replay of the three new guard terms, native cross-host
rebuilds, browser split activation and production progressive delivery remain
separate unrun gates. The new Linux CLI result does not certify them.
