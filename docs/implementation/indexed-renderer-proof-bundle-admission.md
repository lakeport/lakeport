# Indexed renderer proof bundle admission

The standard audit runner now accepts `--bundle renderer_indexed_base_diff`.
This replaces the need for a task-specific Python subclass to select the six
renderer library modules and compile `FastInitialRegression` as an inventoried
standalone module. All module compilation uses the existing source/artifact/
dependency cache admission path. Package library coverage remains unchanged:
the standalone test is not reclassified as a library.

The bundle requires the exact 48-subject placement inventory and verifies that
all subjects occur in the inspected seven-module theorem set. It exports all
non-helper theorems, including private witnesses, requests only the selected
kernels, retains the NDJSON, and refuses missing/extra export subjects. The v2
receipt names its source modules and per-module subjects; it makes no benchmark,
C/Wasm code generation or host-runtime claim.

Executed verification is **Python fixtures only**: 37 audit test groups pass,
including six new bundle groups for source/subject selection, missing inventory,
failed compilation, inspector omission/empty modules, missing placement subjects
and export mismatches. Compiler/inspector/export/checker and compile locks are
recording doubles in these tests. No Lean, C, real runtime or independent kernel
ran. Command `--help`, whitespace checks and scoped documentation hygiene pass.

The next renderer wave must apply and compile the original tail-recursion patch
and its independent companion, regenerate the inventory, and run this selector
with all six kernels under the usual resource/lock guards. The [official-header
source-binding repair preparation](proof-audit-official-header-repair-preparation.md)
remains separately unapplied/uncompiled; its reconciled patch still passes
`git apply --check` after this bundle change. A fresh writable cache is required;
legacy cache metadata is not upgraded by hash-only borrowing.

The [prior 221-module replay](renderer-indexed-base-diff-replay-and-sdk-acceptance.md)
retains its historical custom-runner receipt and source hashes. Adding this
selector does not rerun or relabel that evidence. `RendererTailRecStress` runtime
execution and physical host conformance remain separate gates.
