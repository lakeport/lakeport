# Initializer physical observer IO checkpoint

The new Lean IO observer has executed physical C-to-object association checks,
but its latest candidate is **not accepted for production**. The final rerun
was refused before launch because disk free fell below 10 GiB. No compiler or
runtime retry was launched after that refusal. The compile reservation is
released, both canonical locks are free, and candidate source is preserved
outside the checkout.

## Implemented path and executed evidence

`InitArtifactBridge.observe` selects fixed Linux AMD64 `-O2 -fPIC` and Wasm
`-O3` producer recipes from framework-owned toolchain paths. Descriptor JSON
cannot provide flags, verification booleans or a recipe that skips compilation.
It parses exact C bytes before invoking the compiler, creates fresh disk-backed
work, clears the inherited compiler environment, acquires the canonical
nonblocking compile locks, probes the native target/backend, and observes full
pre/post dependency hashes and selected compiler/backend/header hashes. It
requires literal byte equality with the supplied archive member. Its result is
association evidence, not `VerifiedMemberReceipt` or planner admission.

An earlier candidate passed strict Lean 4.35 compilation and **12 actual IO
cases**: six current SDK member reproductions (three modules across native and
Wasm), two good fixture reproductions, two mismatched pure-looking-C/effectful-
object refusals, a forbidden macro refusal and a wrong-target refusal. The SDK
inputs are the separately verified literal member extractions from the current
221-module closure. Inherited `CPATH`, `GCC_EXEC_PREFIX` and `CFLAGS` were poisoned
in those runs; the observer's clean subprocess environment preserved results.
The borrowed cache was checked unchanged. Four dependency-parser controls ran
in each successful test process.

The latest module additionally requires absolute authority paths and writes
inspectable observation records containing the actual recipe, dependency/tool
hashes and depfile hashes. It passed strict compilation. The latest test driver
adds positive effectful-source classification checks; **that driver and the
new observation-record execution remain unrun**, because their launch admission
failed. The preceding twelve passing cases do not establish these later gates.

## Preserved candidate and diagnostics

Task directory:
`/home/ubuntu/.cache/lakeport/tasks/initializer-observer-io-20261123`

The unapplied `observer-candidate.patch` has SHA-256
`36d22bb06ca6376c6589faa8713cce6dfd71c6fd70f36f3d9d00a1148992bc3d`.
`git apply --check` passes against the clean checkout. `preserved-source/`,
`handoff.json`, source snapshots, fresh module output, pre/post depfiles, objects,
command logs and the earlier `test-summary.json` are retained. No historical
receipt is relabeled as a pass on the latest source.

Early diagnostics are retained: the first module search path lacked sibling
dependencies, `prefix` was a reserved Lean token, and the test initially used
unavailable `Except` equality/helpers. Those were corrected before the recorded
strict compilation and twelve-case execution. Maximum observed child RSS was
580.6 MiB, with 3072 MiB enforced caps. The OOM maximum remained 11.

After the halt, the owned private Emscripten cache was verified file-by-file
(bytes, SHA-256 and mode) against the retained prior probe cache, then retired.
`cache-retirement.json` records that explicit relocation of duplicate content;
all objects, dependency evidence and source snapshots remain. Disk free was
10,472,398,848 bytes after cleanup, still below the mandatory 10 GiB floor.

## Next acceptance

Re-admit in a fresh bounded compiler wave after disk headroom is restored; do
not reuse the refused launch as authority to retry. Apply the preserved patch,
recompile its exact sources and run the full final matrix with a newly verified
private cache. Check retained observation records and effectful classifications.
Then implement actual section inspection and symbol/descriptor bijection before
constructing planner receipts, wire the bridge into the queued production IO
callers, and capture a fresh CLI. Unsupported producers remain explicit until
their own observations pass. No optimizer, installer, full CLI, browser or host
acceptance follows from this checkpoint.
