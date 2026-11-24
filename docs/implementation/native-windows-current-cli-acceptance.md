# Native Windows current-CLI component acceptance

The current implementation snapshot passes a native Windows CLI component gate
on the existing `windows-dev` VM. This is not Windows application packaging or a
release certificate. No hosted Actions job was used for this run.

## Bound inputs and executed stages

Consumed source snapshot: `89fa5a4c6dbce72516f298910a946dc433fe8ebb`, identical in
Git tree to integrated main `0db984c684db9563b3b39b80ca08d9532a0f8470`.
The consumed snapshot's full source manifest was reverified after execution.
Pinned Lean 4.35.0 compiled 64 modules to retained C/olean artifacts. The first C
attempt failed because the wrapper selected Lean's minimal clang headers; the
64 Lean results were retained. Resuming the original build script's C/link tail
produced 64 generated-code objects, then exposed the incomplete Windows intrinsic
header SDK in that wrapper. Those objects were also retained.

The final task-scoped portable LLVM/Clang 20.1.8 SDK came from the official LLVM
release asset, SHA-256
`f229769f11d6a6edc8ada599c0cda964b7dee6ab1a08c6cf9dd7f513e85b107f`.
The archive size and digest were checked before selective compiler/DLL/header
extraction; the downloaded archive was removed after extraction and inventory.
This is same-source integrity, not independent publisher attestation. The active
Lean toolchain was not modified. Generated Lean C uses leanc's default compiler;
the actual CLI I/O shim uses standalone clang with the build script's explicit
Windows GNU target and MinGW/zlib includes. The executed C-tail source, retained
Lean-stage hashes, compiler/header inventory and wrapper are retained.

Final executable: **127,308,288 bytes**, SHA-256
`ee32d3010df0150907b89e8dd4b90e7554ca4c71658f75d913df964dbdfa8fd9`.
Inspection checks all 65 actual object headers as AMD64 COFF and the executable's
MZ/PE signature, AMD64 machine and PE32+ optional header. This is a native Windows
component record, not a Linux `lakeport-cli-build-receipt/2` relabeled for Windows.

## Runtime results

| Current native CLI filter | Executed cases |
| --- | --- |
| `tsx.` | 2/2 PASS |
| `css.` (includes `lpcss.`) | 27/27 PASS |
| `utilities.` | 2/2 PASS |
| `project.desktop_variant_normalization` | 1/1 PASS |

Every result JSON is retained and its SHA-256 checked against the native summary.
`setup --web --dry-run --offline --json` exits zero with exactly one
`setup.runtime` step reporting **`os_action_required`**. The isolated operator
home remains absent. This proves the native POSIX-runtime refusal path, not a
working native Windows managed-runtime installation.

Known reporting defect: `--version` says `native ELF`, a hardcoded string in
`Cli.lean`. The inspected, executed image is AMD64 PE32+. Correcting the label
requires its own source-bound follow-up; this result retains the original bytes.

## Resource and preservation boundaries

The native Windows Job guard keeps the 3 GiB free-physical-RAM and 10 GiB disk
floors, a 3072 MiB sampled job RSS/private-commit ceiling, bounded deadlines,
ready gate and kill-on-close. The staged runs are separately recorded: the Lean
stage includes a later failed C attempt; the generated-C stage ends at the first
I/O-shim failure; the final provision/shim/link/test stage exits zero. Its raw
197.898 seconds and sampled peak RSS 924.6 MiB are not full-build timings or
statistical performance admission. Guardian bootstrap is outside the managed job.
Local orchestration only streamed existing sources and retained bounded records;
it ran no local compiler or full Wasm process during this native gate.

All raw attempts and current records live under
`/home/ubuntu/.cache/lakeport/tasks/current-windows-cli-20261124`, especially
`build-v3`, `resume-c-v1`, `resume-c-v2`, and `resume-c-v3`. The accepted snapshot,
executable, current reusable build and portable compiler remain task-owned on
Windows; obsolete archive downloads were removed. Source and artifacts were
hash-rechecked rather than inferred from successful logs.

Unrun: the remaining framework filters on this Windows binary, actual native
application packaging/configuration E2E, device/UI/physical IME, signing,
publication, and the newer required-split repair. Pure source proofs and earlier
host conformance remain their separately scoped evidence.
