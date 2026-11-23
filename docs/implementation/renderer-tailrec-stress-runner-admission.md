# Renderer tail-recursion stress runner admission

This parent follow-up repairs the Python runner gaps identified in the
[independent source review](renderer-tailrec-independent-source-review.md).
It does not apply or compile either queued Lean patch and does not close the
observed 10,000-sibling Wasm stack failure.

`tools/benchmarks/run-renderer-tailrec-stress.py` now copies the Emscripten cache
into its new owned task directory under the canonical compile locks. It refuses
symlink/special entries, verifies source/copy snapshots, and reserves at least
10 GiB free disk after the copy. Compiler invocations use the private cache;
the shared source snapshot must remain unchanged through execution.

Before and after execution, the runner hashes selected direct tools, Lean
headers, the lowering source, CLI olean tree, cflags and linked runtime archives.
It hashes required generated C/olean/object/native/Wasm/loader/symbol-map files
before running them and verifies those products afterwards. Raw stdout/stderr
logs are retained and hashed. These are unsigned consistency snapshots, not a
complete compiler, system-header, environment or OS attestation. In particular,
snapshotting borrowed CLI oleans does not prove their source-to-binary binding;
the later wave still needs its accepted CLI build receipt.

The link explicitly exports `__stack_low` and `__stack_high`. A bounded-format
Wasm section reader checks their actual linked constant values and exact
difference before reporting a 1 MiB stack. Missing bounds, imported globals,
unsupported global initializers and malformed/truncated sections refuse
acceptance. This is a targeted standalone-output check, not a general Wasm
validator. The required post-GC symbol map must include `updatePropsLoop` and
`trimCheckedLoop`. Symbol presence does not establish callgraph edges, tail-loop
code generation, erased termination measures or bounded reference-count teardown.

Timed modes require each expected workload exactly once. Comparison mode
requires all 22 cases, the requested raw sample counts, finite nonnegative
samples, matching upper medians and the companion harness's operation-count
checksum. Truncated/duplicated records or a completion marker alone fail.
Adversarial mode still uses its throwing assertions and unique completion marker
because its current Lean harness emits no individual case records.

Verification: nine Python fixture groups pass, including private-cache mutation
isolation, low-disk refusal, missing/mismatched Wasm bounds, absent/invalid symbol
maps, input snapshot mutation, incomplete workloads and inconsistent raw results.
The full command plan passes `--dry-run` without creating the planned output
directory or launching compilers, Node, browsers or devices. The plan is retained
at `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/renderer-tailrec-runner-dryrun.json`.

Actual exports/symbol names and runner compatibility remain untested against a
fresh build. The next serialized renderer wave must compile the original and
companion Lean patches, verify codegen and six-kernel replay, rebuild the 84 dirty
SDK modules, and run native plus actual 1 MiB Wasm stress and browser acceptance.
Mode 5 input-construction timing and unowned recursive forest operations remain
separate boundaries recorded in the source review. Historical SDK receipts,
patches and exports are unchanged.
