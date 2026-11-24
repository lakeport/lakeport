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

Remaining: coherent rebuilt CLI and observed receipt, actual WebBuild/CLI error
propagation, final version output, consumer regressions and independent replay
of the new guard terms. Browser split activation and cross-host delivery remain
separate. The component result does not certify those unrun gates.
