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
Wasm section reader checks their actual linked immutable constant values and
exact positive difference before reporting a 1 MiB stack. Missing bounds,
mutable stack bounds, imported globals, unsupported global initializers, invalid
32-bit LEB128 encodings, unknown section IDs (`> 13`), invalid table import
element types/limits, invalid export kinds, and malformed/truncated/duplicate
sections refuse acceptance. This is a targeted standalone-output check, not a
general Wasm validator. The required post-GC symbol map must be a non-symlink
regular file with unique numeric indices containing `updatePropsLoop` and
`trimCheckedLoop`. Symbol presence does not establish callgraph edges, tail-loop
code generation, erased termination measures or bounded reference-count teardown.

Timed modes require each expected workload exactly once with zero spurious lines
and the unique completion marker as the final line. Mode 5 (`flat-baseindex`)
requires all four `STRESS_FLAT|...|bi-*` rows followed by `STRESS_BASEINDEX` and
its trailing marker, matching the patched Lean harness. Comparison mode requires
all 22 cases, the requested raw sample counts, nonnegative integer samples,
matching upper medians and the companion harness's operation-count checksum
`2 * (samples + 1) * (ops + 1)`. Truncated/duplicated/extra records or a
completion marker alone fail. Adversarial mode still uses its throwing
assertions and unique trailing completion marker with zero extra lines because
its current Lean harness emits no individual case records.

`build_execution_env` strips compiler, linker, loader, Emscripten, Lean, and
Node override variables (22 keys including `CPATH`, `C_INCLUDE_PATH`,
`LIBRARY_PATH`, `LD_PRELOAD`, `LD_LIBRARY_PATH`, `EM_LLVM_ROOT`, `EM_CONFIG`,
`LEAN_PATH`, `LEAN_CC`, and `NODE_OPTIONS`), `execution_inputs` records
`resolved_commands`, and `copy_private_cache` enforces disk-backed destinations
with `symlinks=True`.

Verification: ten Python fixture groups pass, including private-cache mutation
and `/dev/shm` destination isolation, low-disk refusal, expanded environment
sanitization, immutable/mutable/malformed Wasm stack bounds, absent/symlink/invalid
symbol maps, input snapshot mutation, Mode 5 `bi-*` and spurious-stdout refusal,
incomplete workloads and inconsistent raw results. The full command plan passes
`--dry-run` without creating the planned output directory or launching compilers,
Node, browsers or devices. The updated plan is retained at
`/home/ubuntu/.cache/lakeport/tasks/review-python-evidence-cache-20261123/dryrun-plan.json`
(original parent plan at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/renderer-tailrec-runner-dryrun.json`).

Actual exports/symbol names (including whether `-O3` minifies explicit
`-Wl,--export=__stack_low,--export=__stack_high` or inlines `*Loop` symbols) and
runner compatibility remain untested against a fresh build. The next serialized
renderer wave must compile both unapplied Lean patches (`renderer_tailrec_repair.patch`
and `renderer_tailrec_review_fixes.patch`), verify codegen and six-kernel replay,
rebuild the 84 dirty SDK modules, and run native plus actual 1 MiB Wasm stress
and browser acceptance. Mode 5 input-construction timing and unowned recursive
forest operations remain separate boundaries recorded in the source review.
Historical SDK receipts, patches and exports are unchanged. See also the
[independent review](python-evidence-cache-independent-review.md).
