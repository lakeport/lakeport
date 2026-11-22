# Standalone Lean verification and Python retirement

`build.sh` builds native `verify-packages` and `retire-python`. Select Lean with
`LAKEPORT_LEAN_TOOLCHAIN` (installation prefix), or put `lean` on PATH; discovery
uses `lean --print-prefix`. No workstation checkout or historical artifact path
is selected implicitly. `LAKEPORT_LEAN_VERIFY_OUT_DIR` selects the output directory.
`LAKEPORT_LEAN_VERIFY_SCRATCH_BASE` selects disk-backed scratch (default:
`$XDG_CACHE_HOME/lakeport/tasks/lean-verify`, or `$HOME/.cache/...`, for builds;
`$HOME/.cache/lakeport/tasks/lean-verify` for verification). Builds check
available disk space and preserve the existing shared compile lock identities.

The verifier accepts `--repo-root DIR` (otherwise `LAKEPORT_REPO_ROOT`, then cwd),
`--package NAME`, `--keep-olean`, `--help`, and read-only `--self-test`.
It checks five actual Lean binary/library SHA-256 pins before and after compilation;
Markdown/source-document hashes are not toolchain validation. It scans source,
compiles selected package sources into isolated scratch, and runs kernel
`#print axioms` checks with only `propext`, `Classical.choice`, and `Quot.sound`
allowed. Compilation or axiom failures remain failures.

Packages importing Entry2 require explicit `LAKEPORT_VERIFY_CLOSURE_LIB` and
`LAKEPORT_VERIFY_CLOSURE_RECEIPT`. The receipt uses
`lakeport.current-runtime-closure/1`, as produced by the current runtime closure
builder and checked by `tools/verify-runtime-closure.py`. Native Lean JSON parsing
checks all recorded source/artifact/archive/tool/upstream hashes, requires the
Entry2 root, checks import coverage, ties sources to the selected repository and
requires every module's selected-library `.olean` in its artifact map. The receipt
must describe current sources; an old historical library or a new unverified path
is insufficient. Receipt hashes establish byte identity, not an independent proof
of compiler correctness or receipt provenance. Source kernel checks still run.

Example (set absolute paths appropriate to this checkout/build):

```bash
export LAKEPORT_LEAN_TOOLCHAIN=/path/to/lean-installation
export LAKEPORT_VERIFY_CLOSURE_LIB=/path/to/current-closure/lib
export LAKEPORT_VERIFY_CLOSURE_RECEIPT=/path/to/current-closure/receipt.json
./tools/lean-verify/build.sh
./tools/lean-verify/bin/verify-packages --repo-root "$PWD"
```

`retire-python --help` and `retire-python --self-test` are read-only.
Other modes write the retirement manifest; default mode also deletes Phase 1
Python files, and `--sweep-remaining` deletes remaining Python files. Run those
only when explicitly authorized. `--manifest-only` writes the ledger without
deleting files. Repository selection follows `--repo-root`, `LAKEPORT_REPO_ROOT`,
then cwd. Historical snapshots are loaded only with explicit `--snapshot-dir`;
no author-specific baseline is loaded based on checkout spelling.

Inventory maintenance in this change preserves the Style AppLaws/KeyIndex/Memo/
StyleLaws mapping and adds actual import prerequisites: Core Presentation/Element,
Host PhysicalPolicy/CompleteDiff/Element.Target, and Effects Plugin/Outbox. Existing theorem and
boundary audits remain mandatory. The configured inventory currently includes
Effects as well as the fourteen core/SDK entries.

Read-only integration tests (Python is a test driver, not a verifier dependency):

```bash
python3 tools/lean-verify/test_portable.py BIN_DIR LEAN_PREFIX REPO TASK_DIR [RECEIPT]
```

Use a disk-backed TASK_DIR. Tests copy executables there, check help/self-tests,
toolchain and closure rejection, and compile/audit Codec across an unrelated
Markdown edit in an isolated checkout facade. They never run retirement modes.
