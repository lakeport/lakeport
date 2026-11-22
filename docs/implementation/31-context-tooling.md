# M7 reusable context tooling — source-bound handoff

2026-11-10. The preserved final5 implementation and source-bound gates below
received final Fable review. Its pin-free evidence was not undermined, but pin/cut
and wire-contract findings required corrections. The distinct final7 candidate
has passed targeted native and final independent-consumer checks; final5 does not imply
acceptance of that corrected interface. See the [exact review](../../packages/lakeport-context/receipts/fable-final5-review.md)
and [per-finding disposition](../../packages/lakeport-context/receipts/postreview-disposition.md).
This is bounded tooling evidence, not full
AI-primary success. The frozen cold run failed its premise-interpretation
criterion. No agent-advantage claim or rescue rerun is made.

Scope is only new `packages/lakeport-context/`, new `examples/context-consumer/`
and this document. Core/signals/renderer and historical discovery experiments
remain read-only. No commits, downloads, global tool installation, shared-core
rebuild, host/device/remote work or runtime-package import was introduced.

## Corrected final7 candidate

The final review's four groups of objections and each subfinding are tracked in
[the disposition](../../packages/lakeport-context/receipts/postreview-disposition.md).
Changes are confined to producer Export/Bundle validation, the independent
consumer, specifications and tests. Canon, Codec, Record, Graph, Import and the
CLI implementation remain byte-identical to the reviewed final5 source.

The native six-root Core rerun published with environment ID
`75491927518f9d452526fe7e068519201b87113980ac0595870d7333c543201f`
and manifest SHA-256
`26cb4574e0697e52d4d01b908c2d26bfd96edf689135f24a344ea94b741a1877`.
All 1,860 record files are byte-identical to final5. Package verification and
actual present/missing theorem queries pass; the exact premise DAG is unchanged.
The full fixture also passes its frozen hand oracle and package verifier; all
428 record files match final5 exactly. Its environment ID is
`da387429612190e4923fc5a7ee741623381277c70b4e3719a4139f44eda6cd55`
and manifest SHA-256 is
`8d4222640b4b4971c2d90cbf938afbbe7fa7c482f01f2b1c7eec0aa1ac829342`.
The final corrected consumer independently accepts both bundles, all seven
native pin cases, and two unknown/stub frontier positives; twelve fully resealed
semantic forgeries are rejected. See [final subjects](../../packages/lakeport-context/receipts/final7/subjects.json)
and the [receipt index](../../packages/lakeport-context/receipts/final7/receipt-index.json).
This is a new subject, not implicit acceptance inherited from final5.

## Delivered interface

[The specification](../../packages/lakeport-context/SPEC.md) and
[concrete wire contract](../../packages/lakeport-context/SPEC-import.md) define
canonical JSON, pure Lean SHA-256, lossless Name/Level/Expr/MData/Syntax encoding,
complete ConstantInfo records, exact IDs, categorized edges, independent graph
dimensions, trusted import modes, attempt linkage and offline validation.

| Module | Responsibility |
| --- | --- |
| Canon / Codec | Canonical bytes and hashes; full content DAG and decoder; source string table |
| Record | Complete declarations, identities and intrinsic type/body/structural edges |
| Graph | Deterministic bounded dimension traversal, pins, frontiers and execution evidence |
| Import | Separate private restricted/recorded workers, provider checks, axiom comparison inputs |
| Export | Immutable staging, trusted worker supervision, self-verification and atomic publication |
| Bundle / OfflineMain | Offline file/record/closure verification and exact Name query |
| Cli | Public dispatcher; relative export paths normalized; child environment not inherited |

Build and check with stock 4.35, without downloads:

```sh
LAKEPORT_CONTEXT_BUILD=/dev/shm/lakeport-context-build bash packages/lakeport-context/build.sh
LAKEPORT_CONTEXT_BUILD=/dev/shm/lakeport-context-build bash packages/lakeport-context/check.sh
/dev/shm/lakeport-context-build/bin/lakeport-context export --request export.json --out bundle
/dev/shm/lakeport-context-build/bin/lakeport-context verify --bundle bundle --expect expected.json
/dev/shm/lakeport-context-build/bin/lakeport-context query --bundle bundle --request query.json
```

The script builds sequentially with native O2; no more than two compile jobs were
used during implementation. The offline binary uses the checked minimal runtime
startup/link recipe, not the broad default Lean frontend startup. Native companion
invocations use absolute paths. Lake configuration supports component work;
`build.sh` produces the complete CLI set.

Export requests select trusted artifact manifests, exact roots, dimensions,
budgets, backend, metadata mode and expected environment. Query requests are
separate `lakeport.context.query-request.v1` objects with required `expectedEnv`,
exact `roots`, selected `dimensions` and explicit `limits`. Query validates the
stored export/attempt first, then recomputes unpinned closure over present records.
Missing records return `retrievalMissing` / `unknown`, not an invented theorem or
empty axiom set. Found is evidence availability, not activation permission.
`verify` accepts an expected environment and optional supplied current manifest;
internal integrity alone does not establish current-worktree freshness.

## Final subjects and actual integration

[subjects.json](../../packages/lakeport-context/receipts/final5/subjects.json)
contains every root statement/body/declaration ID, closure ID, bundle size and
binary hash. The tooling-only source manifest SHA-256 is
`01a362056537c6516fa45b1124c569348c215f50e5ea3f94c11946c3df45db64`.
It does not bind core source correspondence.

| Subject | Exact identity |
| --- | --- |
| Core environment | `e49d369b0178112cd7c0e0a17a4bf991b2134461469f03bbf460477ecedf9b26` |
| Core manifest SHA-256 | `97337ecab53711bf5cdd31ea6ac6b1c68c2115de8fc6b82ce8ce7e9cd9ff1d22` |
| Full fixture environment | `9266c4613e6750af4895465fd602434f7055ac4806bb364102bf8b8351033701` |
| Full fixture manifest SHA-256 | `fd88b47cc78fd2823cec370db1e75f3a73f1d788a3c9982e2806c60a9fc5ce6f` |
| Export binary | `69c23ee72431f2ab19c4021382c69ee95c65b2d6241935177f93e6bfb88618e7` |
| Import binary | `a916cc5f6a70e16a5f3768508d18de21ff9a07fca26fe07e15e0e7235c05110b` |
| Offline binary | `1e78094a9b2d40fed08ac931ce37c0688a2ed68a545d44e5228e706ec10bed40` |
| Dispatcher | `17d59ec48b2cd32ff249b3bc744a909be08e93191fd9955203737720cc68861d` |
| Independent consumer | `c92ff6a3fea2788e8cafa5aa8dc3954a4515d4a8306c2ac3e57c28fa3cbd074a` |

Both the package and the independent consumer accepted the unmodified final5
core and full fixture bundles. Core coverage is exactly `Lakeport.publishChecked`,
`Lakeport.publish_rejected_atomic`, `Lakeport.publish_accepted_valid`,
`Lakeport.publish_accepted_exact_tree`, `Lakeport.receiveDecoded`, and
`ViewApi.View.valid`. Two ephemeral app roots remain unknown. A query for
`Lakeport.transaction_glitch_free` returns missing/unknown; no eight-root claim.

| Dimension | Core records / status | Fixture records / status |
| --- | --- | --- |
| Meaning | 438 / complete | 260 / complete |
| Axioms | 1,826 / complete; `propext`, `Quot.sound` | 380 / complete; four axioms |
| Proof audit | 1,826 / complete | 380 / complete |
| Execution | 1,818 / incomplete; six uncertainty frontiers | 428 / incomplete; eleven uncertainty frontiers |

These are full dimension measurements, not six-root record-size estimates.
Core meaning records occupy 1,582,408 bytes; its axiom/proof records occupy
10,267,320 bytes. Those counts exclude string/dimension/manifest files and overlap
across dimensions. Total bundle bytes are 13,607,416 for core and 5,686,023 for the
full fixture. No default budgets are inferred: callers supply every limit.
The measured native runs took about 389 seconds and 998 seconds respectively,
under explicit 1,800,000 ms and 3,600,000 ms requests. Full artifact hashing is
intentionally conservative and costly.

## Gates and review dispositions

[The final receipt index](../../packages/lakeport-context/receipts/final5/receipt-index.json)
binds preserved test receipts. Original failures and earlier binaries remain in
the named task-local paths; earlier smoke results are not promoted to final5.

| Finding / gate | Disposition and evidence |
| --- | --- |
| Stale Graph tests and binaries | All seven focused tests rerun on final5; source/binary hashes in final-check receipt |
| Exporter/verifier provider disagreement | Equal duplicates accepted with ordered providers; reached ambiguity fails; unrelated ambiguity does not poison diagnostics |
| Unlike axiom relations compared | Expanded structural audit kept separate; plain collector-shaped walk compared per root to recorded claims; real cycle disagreement fails |
| Validation after path write | Closed part enum/order/hash and unique module validation runs before staging; final5 traversal/symlink sentinels unchanged |
| Pins and incomplete axiom sets | Final5 hand fixtures masked native hidden-pin failure with unvisited records. Final review corrections and final7 targeted receipts are tracked separately; incomplete/non-applicable axiom sets remain null |
| Undefined cuts / bytes | Frozen sticky BFS rules; exact zero/node/edge/depth frontier tests; whole-output byte admission: 7,796 fails, 7,797 succeeds on Tiny |
| Unsupported claims / backend selection | Strict v1 literals and ordered c/llvm extern selection; resealed unsupported claims rejected |
| Ambient tool identity | Pinned toolchain and kill utility; worker mapped Lean library checked; full open inventory still unknown |
| Attempt / staging failures | New start invalidates old success; archives preserve old bytes; collision, mutation, wrong expectedEnv and symlink failures tested |
| Offline importer exclusion | Source closure and native symbols checked for offline binary and dispatcher; no forbidden loader/environment/frontend symbols or shared Lean linkage |
| Independent quotient fidelity defect | Core3 exposed four self-edges contrary to frozen other-three rule; producer and validator repaired; actual final5 passes without adaptation |
| Independent consumer | No package code shared; actual final5 core/full pass; historical pin tests are superseded by corrected final7 checks; resealed malformed/tampered inputs reject |
| Exact codec / IDs | Cache-disabled equality, malformed DAG/scope, metadata goldens, actual compiled proof/statement/import/attribute/Syntax-comment mutation tests pass |
| Execution canaries | Actual 7-to-9 replacement, valid extern metadata, c/llvm ordered variants, sorry/private/opaque/partial and actual native axiom Name data checked |

The [consumer receipt](../../examples/context-consumer/TEST-RECEIPT.md) distinguishes
native data from synthetic adversarial adaptations and notes skipped mutations.
Activation with an explicit axiom Name/typeHash allowlist still refuses unknown
source evidence. There is no default aggregate approved status.

## Recorded axioms: preserved real failed comparison

The compiled mutual-inductive canary has an actual discrepancy for
`Lakeport.Context.ImportCanary.CycleRight`: the independent private reachability
walk finds `Lakeport.Context.ImportCanary.cycleAxiom`; recorded `collectAxioms`
returns an empty set. CycleLeft agrees. The exporter exited 1 with
`own/recorded axiom disagreement: Lakeport.Context.ImportCanary.CycleRight` and
published no bundle. It did not prefer one claim, turn the empty set into a
success, or silently fall back to another import mode.

[Exact structural Name/set excerpts](../../packages/lakeport-context/receipts/final5/collector-comparison-excerpt.json)
and [the failed attempt receipt](../../packages/lakeport-context/receipts/final5/collector-cycle-final5-failure-receipt.json)
are retained. Recorded extension data remains an artifact claim, not independent
kernel replay. The collector-shaped walk has separate reachability/control flow
but uses stock Expr.getUsedConstants/FoldConsts support; that shared helper and
its unsafe implementation boundary belong to tooling trust. Record edge
extraction and the external consumer provide additional independent walkers.

## Frozen cold run: premise criterion failed

The fresh Sol run received only [the frozen query output](../../packages/lakeport-context/receipts/cold-run/query-output.json),
verify output and four questions: 973,606 bytes total. Input hashes were frozen
before the run and checked unchanged afterward. The original
[answer](../../packages/lakeport-context/receipts/cold-run/answer.md) and
[assessment](../../packages/lakeport-context/receipts/cold-run/assessment.json)
are preserved. There was no rerun or rewritten answer.

The [exact statement excerpt](../../packages/lakeport-context/receipts/cold-run/statement-excerpt.json)
is a verbatim 3,113-byte slice of the supplied query at byte offset 969,106,
SHA-256 `cff9f36f9f1c7de45561a39ae6b06d0343a9692be27dbcfcaf4159b9a0b1f592`.
Its statement ID is
`beda535d1fdc6f3a5042fd62ed27621e56365499de81de51b3ed5df886c9c4f2`.
Exact array entries from that DAG (indices added here for reference) include:

```text
nodes[21] = ["const",["str",["str",["str",["anonymous"],"Lakeport"],"Output"],"rejected"],[]]
nodes[38] = ["app","25","37"]
nodes[39] = ["app","20","38"]
nodes[40] = ["const",["str",["str",["anonymous"],"Option"],"none"],["0"]]
nodes[41] = ["app","40","18"]
nodes[42] = ["app","39","41"]
nodes[92] = ["forall",["str",["anonymous"],"h"],"42","91","default"]
```

Node 25 is the partially applied rejected-field projection; node 37 is the
publishChecked application. The actual premise is:

```lean
(publishChecked view invalid old result).rejected = none
```

The agent instead wrote, exactly: `publishChecked … = Output.rejected … none`.
It moved the projection out of the left-hand side of the equality. The premise
criterion is **failed**. The answer correctly identified the IDs and checked-tree
conclusion, missing-data limits, lack of runtime/activation assurance, and stale
or failed-attempt limitations; these do not erase the premise failure.

Exporter fidelity and author comprehension are separate: the exact type DAG was
retained and independently verified, while the author misinterpreted it. This is
bounded tooling evidence, not full AI-primary success. No advantage is inferred.
Any explicit projection/binder display is a separate future usability increment;
it must retain exact IDs and must not alter these frozen inputs or relabel this
run as successful.

## Trust and remaining limits

Private restricted and recorded imports ingest trusted compiled artifacts.
Neither mode is an untrusted-input sandbox; the no-user-code/no-initializer
promise is withdrawn. Registered initializer coverage beyond the probes is
unknown. Plugins/request Lean source/evalConst are not accepted. Exact visible
parts and mapped Lean library are checked, but observed opened-file inventory is
unknown; it is not inferred from the declared manifest.

Unsafe pointer caches only accelerate content-based encoding. Lean compiler,
runtime, library helpers, loader, OS/filesystem, kill utility and minimal C startup
are tool dependencies. The package offline binary still includes process-spawn,
fork/execvp and dlsym support; code exclusion is not host isolation. The separate
consumer uses unrelated sha256sum hashing and its own duplicate scanner/canonical
writer, but shares stock JSON string decoding and its default linked binary
retains frontend symbols. Only its source-module boundary is claimed.

Wall limits prevent publication after their deadline; exporter-local work checks
between phases and may overrun before failing. Workers have TERM/KILL supervision,
but a process-exit race may report an OS `no such process` failure. It still
publishes no bundle. Ingestion materializes available closure before applying
dimension budgets, so bounded output is not bounded ingestion work or a hard
host resource limit. A kill between final rename and receipt can leave an
unverifiable immutable directory; do not reuse it as success.

Reverse recursor completeness is exporter-attested; offline integrity cannot
find unseen omitted declarations. Exact source correspondence and current-worktree
freshness remain unknown without supplied receipts/manifests. Kernel replay is
not performed. Execution callbacks, compiler/foreign/host correspondence,
unsupported compiler metadata, and complete executed-call closure remain unknown.
The actual native axiom names are retained structurally, but the global execution
dependency classifier remains unknown. Identity is not logical equivalence or
authentication. No runtime conformance, effects/HMR/platform proof or framework
readiness claim follows.

Upstream signal report33 acceptance and the new session/transaction modules do
not expand these six roots. Session coordination still consumes external policy
verdicts as an explicit assumption until M7 binding is reviewed. The final source
review and parent acceptance are the remaining handoff steps.
