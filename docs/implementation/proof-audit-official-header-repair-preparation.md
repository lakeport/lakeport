# Official header source-binding repair preparation and compiled verification

> **Current status (applied & compiled-verified):** The reconciled official-header
> source-binding patch was applied to `tools/proof-audit/inspect_module.lean`,
> `tools/proof-audit/audit.py`, `tools/proof-audit/header_binding.py`, and
> `tools/proof-audit/test_header_binding.py` in commit `058e6ae0`, and completed
> compiled Lean `4.35.0` verification on 25 November 2026 (see the
> [Compiled verification record](#compiled-verification-record) below). The
> original pre-application preparation notes are retained verbatim below for
> provenance.

This prepares the [header-scanner finding](proof-audit-header-source-binding-review.md)
for a later compiler wave. *(Historical note: at the time of preparation, the
live auditor still used its existing scanner and no Lean integration patch was
committed yet.)*

The separate disk-backed patch is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-header-repair-prep/official-header-source-binding.patch`,
SHA-256 `ec433f41fce1118e6ad13ffc8c351b1c09ee45972580100081dac0e4f1daa270`.
It changes `inspect_module.lean` and `audit.py`, based on audit `72176d4e`.
`git apply --check` and the prepared Python AST check pass. Lean compilation,
native inspector execution and logical replay are explicitly unrun.

The planned reporter uses the pinned `Lean.Parser.parseHeader` API already used
by the accepted CLI parser, with an additional `MessageLog.hasErrors` rejection.
Pinned Lean source confirms `ModuleData.isModule` and `ModuleData.imports` are
available for the independent compiled-import comparison. Header reporting only
parses source into an empty parser environment; it does not import project
modules. The normal declaration inspector retains `loadExts := false`.

Before any library cache key, the adapter would request complete official
header rows in bounded chunks, check source hashes before/after reporting and
replace the scheduling imports and split-module flag. A dependency absent from
both the repository module inventory and pinned toolchain must refuse rather
than resolve through an ambient old object cache. The inspector cache would also
check the actual native executable hash alongside source/toolchain hashes.
Declaration inspection would require the exact requested module set and compare
its repository imports and module-system flags with the declared graph before
receipts. No missing dependency is repaired merely by appending current source
hashes to old compiled evidence.

`header_binding.py` contains only pure JSON/metadata admission, not another Lean
parser. Five fixture groups reject missing/extra/duplicate rows and object keys,
malformed flags/names, path separators, incomplete inspection and repository
import mismatches. They preserve Unicode and normalized module names, and allow
repeated import declarations by deduplicating their graph edges. These tests
exercise controlled metadata, not actual Lean output.

The prepared reporter refuses quoted identifier segments containing literal
dots or path separators, and numeric Name segments, rather than flatten them
ambiguously into filesystem paths. Full support for such module/path naming
would require carrying Name components through inventory and object-path APIs;
it is not silently claimed here. The existing standalone inventory's statistics
also remain approximate until official-header generation is integrated there.

Next acceptance must first reconcile this patch with the independent cache
review, use a new writable cache and verify inspector executable binding. Then
compile with pinned Lean 4.35, replay the existing 39 header differential cases
through the new reporter, add malformed-header/ambiguous-name cases and check
cold/warm split dependencies. Exercise stale-cache missing-import and private
dependency canaries, source mutation, partial reporter output and compiled-import
mismatch before issuing new receipts. Recompute current inventory/closure
statistics with the admitted graph rather than relabeling historical summaries.
Finally replay affected proof subjects in the independent kernels. All of those
compiled gates remain pending; active CLI work and historical evidence are
untouched.

## Reconciliation after the independent cache review

The original patch above remains unchanged. After integrating review
`42c76f30` as `8229c1ba`, the reconciled candidate is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-header-repair-prep/official-header-source-binding-after-cache-review.patch`,
SHA-256 `b8f73ff190ba24349f7d4d273e9081460b9a0dd371202d79cf4d051b16593d6d`.
It retains the reviewed transitive build keys, memo checks and stale-output
cleanup. Early header binding holds the canonical locks around inspector
construction and reporting, including native linking, with a resource check
before the link launch.

Applicability and prepared Python AST checks pass. Three controlled reporter
tests exercise graph replacement, missing-row refusal and source-mutation
refusal without launching an inspector or acquiring real locks. The full parent
Python suites pass 30 proof-audit groups and 10 renderer-runner groups. These
results do not compile the new Lean reporter or close any logical/runtime gate.

## Compiled verification record

Applied in `058e6ae0` and compiled-verified under pinned Lean `4.35.0`
(`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, `bin/lean` SHA-256
`bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`) on 25
November 2026 under canonical nonblocking locks (`pure-compile.lock` ->
`lean-build.lock`) and disk-backed scratch
`/home/ubuntu/.cache/lakeport/tasks/wave1-subagent-d/proof-header-verify/`:

- **Python unit suite (`tools/proof-audit/`):** 61/61 tests PASS
  (`python3 -B -m unittest discover -s tools/proof-audit -p 'test_*.py' -v`).
- **Native inspector build:** `tools/proof-audit/inspect_module.lean`
  (`4f62ca17f5f1831f02068947e235f34846d5d6bb393e62502928ef2bd678f032`) compiled
  and linked to `inspect_module`
  (`cc6134635c7a288e2ada7e962702b854e4c3fec1dabac663d46361fcce9b5942`), bound by
  `inspect_module.meta.json`.
- **Repo-wide `--headers` binding:** All 834 inventoried library modules bound
  in bounded chunks of 80 (1 split module, 0 diffs vs `inventory.py`'s
  zero-compiler pre-check scanner). `inventory.py` intentionally keeps its
  zero-compiler line scanner for fast static pre-check statistics, while
  `audit.py._bind_official_headers()` unconditionally replaces those fields with
  compiled official headers before any cache key or compilation runs.
- **Real repository module compile + inspect:** `LakeportCli.Build.LeanScheduler`
  compiled (35.393s cold / 0.0s warm cache) and inspected (`270` theorems,
  `is_split_module: false`, compiled `ModuleData.imports` admitted via
  `admit_inspected_modules`).
- **Compiled header differential:** 8/8 valid cases passed (catching all 5
  approximate-scanner bugs: newline after `import`, newline after `public`,
  guillemet `«DepA»`, inline `import DepA def fake := 1`, Unicode `Sub.Dep_α`);
  4/4 invalid/ambiguous cases refused (malformed `import\n`, quoted dot `«A.B»`,
  quoted slash `«A/B»`, quoted backslash `«A\B»`), plus invalid `public meta import all`
  syntax rejected by `Lean.Parser.parseHeader`.
- **Compiled E2E stale-cache, split-module & refusal checks:** Cold/warm build
  and dependency-edit cache invalidation passed for both non-split newline-import
  (`ConsumerNewline` -> `DepA`) and split-module (`SplitUser` -> `SplitDep`, all
  5 companion artifacts `ir`, `ir.sig`, `olean`, `olean.private`, `olean.server`).
  An ambient unindexed `Ambient.olean` placed in `olean_dir` was refused
  (`Unaccounted header dependency: BadImporter imports Ambient`). Post-compile
  `admit_inspected_modules` refused both repository-import mismatch and
  `is_split_module` flag mismatch via `HeaderBindingError`.
- **Verification receipt:**
  `/home/ubuntu/.cache/lakeport/tasks/wave1-subagent-d/proof-header-verify/verification-receipt.json`,
  SHA-256 `1d30eb98236e95b96116aa9d8dbab7a4d7864f92224bc66eb240532545d27c2d`.
