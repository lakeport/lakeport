# Detach parent proof acceptance and SDK guard halt

**Core NOT PASS.** The corrected Operations candidate now passes the strict
compile/regression/codegen and ten-module proof gates. No current SDK or linked
Wasm runtime acceptance follows from these results. Candidate edits were preserved
and reverted; no candidate Lean is committed by this checkpoint.

## Completed proof and codegen scope

Input: corrected nine-file patch from the preceding recorded wave, SHA-256
`947dd9a07ff0a1ae58981f5801a89017b1f3061f382c5c669f79f1bd754ee0dd`.
The parent used a fresh immutable inventory and the maintained official Lean
header binding. Command results have separate filenames from inventory artifacts.
Forest's preserved proof-body lint fixes compile successfully. Operations,
Observations, Forest, RemoveCreate, FastPlacementProof, CompleteDiff, Correctness
and FastInitialRegression compile or reuse hash-verified matching artifacts.
Fresh compiler commands use `-j1 -DwarningAsError=true`.

OperationsSiblingRegression, OperationsDetachRegression, FastPlacementRegression,
FastInitialRegression and RendererTailRecStress compile strictly; all four runnable
regressions execute successfully. Printed-axiom admission resolves the exact FP48
and FI74 fixture subjects, including namespace-local names, `?` suffixes and private
Lean names. A separate kernel check audits the duplicate-child-before-sibling
witness. Only `propext`, `Classical.choice` and `Quot.sound` occur. This printed
policy is separate from independent replay.

Fresh Operations C is byte-identical to the strict preparation output:
`15ad72e69a16fb64df7902579da61ad2bd4d00d63350a018177d94c5895e3941`.
The exact `detachSearch`, `detachRebuild`, `insertSiblingLoop` and
`rebuildSiblingPrefix` entry bodies each contain a self-tail loop and no direct
self-call. No non-measure function references `detachWeight` or `detachPending`.
This is generated-C inspection; linked Wasm inspection remains unrun.

All **462 inspected non-helper theorem subjects** across the ten indexed renderer
modules replay successfully in all six independent kernels. The receipt covers
Operations (100), Forest (41), RemoveCreate (34), BaseIndex (96), FastPlacement
(18), FastPlacementProof (37), Placement (38), CompleteDiff (59), Correctness (7)
and FastInitialRegression (32). The FP48 and FI74 required subjects are included,
with private names resolved uniquely. Source-prefix preservation checks report no
changed original captured theorem headers; those lexical checks do not replace
kernel replay.

`verify_receipt.py --require-transitive-sources` verifies both source closure and
retained NDJSON export. `--require-sandbox` refuses as expected because host user
namespaces are unavailable. No sandbox success is claimed.

## SDK stage and resource stop

The adapted closure builder uses official Lean header observations instead of
its historical manual import scanner and derives a dirty/reuse plan before module
work. During capture of the explicit upstream source inputs, the staged disk
projection refused before the header inspector launched. The closure directory
contains preparation output only, not a built or accepted SDK.

At refusal, disk free was 11,353,956,352 bytes and remaining reservation was
643,858,432 bytes. Projected free space was **27,320,320 bytes below** the unchanged
10 GiB floor. Raw cgroup headroom was 32,924,958,720 bytes and host available RAM
54,394,486,784 bytes. No resource refusal was bypassed or retried. The maximum
observed child RSS was 1546.9 MiB under an enforced 3072 MiB cap. OOM stayed 11;
all children exited and canonical locks were checked free.

The initial source-copy preparation expected an added file to exist; no compiler
or production edit had occurred. An exclusive command-result write then refused a
filename collision with the completed inventory; its bytes were preserved and
reused. The host fixture policy could not express FI's local/private/question-mark
names, so a task-specific unique subject resolver was used without weakening that
host policy. A C-format inspection regex was corrected to accept the generated
opening-brace spacing; completed codegen output was reused. All diagnostic launcher
versions, logs and inventories remain preserved; no missing evidence is recreated.

## Custody and next gates

Task directory: `/home/ubuntu/.cache/lakeport/tasks/renderer-detach-parent-core-20261123`.

| Artifact | SHA-256 |
| --- | --- |
| Ten-module bundle receipt | `f03a69fbd45d615e903fe9a5547cbce3fad43cc39b7e35f23adf76399b41266f` |
| `core-receipt.json` | `f98acf19f014524835d18915b3af4fa0a337825d560cc6b6a5baa1b2e5df61f5` |

The bundle is under
`evidence/gate-b-496d3751a08148f3a9affedc003360a8/bundles/`.
Every candidate source, original source, unique command observation, output,
NDJSON export and partial capture remains at its retained task path. No historical
receipt or protected toolchain was modified. New source/receipt pins are not
relabelled as historical evidence.

Two terminal, clean, unpromoted source checkouts were retired after full tracked
file SHA-256/Git-blob/mode verification and independent stored-blob SHA-256 checks.
Their branch refs, owned compatibility files and ignored bytecode remain retained.
The receipt is under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/renderer-parent-wave-retirement-20261123/`.
Candidate compiler caches and accepted SDK producers were untouched. Concurrent
activity contributes to observed disk changes; no exact reclaimed-byte claim is
made here.

Next: freshly admit a separate SDK/stress phase after cleanup, budget complete
upstream-source capture explicitly, rebuild and verify the current 221 modules,
then run all unchanged flat workloads including 10,000-node deletion/prepend,
direct detach-tail equality, BaseIndex, deep, branching and adversarial stress
under the actually linked 1 MiB Wasm stack. Preserve compiled reference linking
with `LAKEPORT_NO_INIT_TREESHAKE=1`. App/browser, host, fresh CLI and final statistical
benchmark gates remain separate and open.
