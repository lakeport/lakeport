# Official header source-binding repair preparation

This prepares the [header-scanner finding](proof-audit-header-source-binding-review.md)
for a later compiler wave. The live auditor still uses its existing scanner;
no Lean integration patch is applied or committed here.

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
