# Exact contract display producer milestone

2026-11-10. Producer implementation of adopted handoff 55, above the accepted
context interface in reports 31/54. This is diagnostic structural display,
not activation evidence or a successful agent-authoring evaluation. Separate
consumer verification and a separately frozen cold task remain parent gates.
The original cold premise failure remains failed, unchanged and unrepeated.

The new package is `packages/lakeport-context-display/`; producer fixtures,
pre-render goldens and receipts are in `examples/context-display/`. Accepted
context/core/consumer source and the original cold artifacts were read only.
No downloads, host/device work, global cache changes, upstream compilation,
commits or PRs were performed. Resources at entry were about 21 GiB available RAM,
29 GiB free shared memory and 35 GiB workspace storage.

The concrete schema is frozen in [SPEC.md](../../packages/lakeport-context-display/SPEC.md),
SHA256 `e80f1a177c8dde7488c5722a063d831fca2a3575d95e08a0d6d0beeb123e4b6f`.
The stock 4.35 native producer executable is
`/dev/shm/lakeport-context-display/bin/context-display`, SHA256
`00878721a9d1f665aa61082435c6cdd9117a5e2225d5506e13fad0833ff2f830`.
The build uses existing accepted final7 oleans/native objects, with their hashes
inventoried, and task-local generated C/object/binary output. Every Lean compiler
and API-check invocation uses `flock /dev/shm/lakeport-pure-compile.lock` and `-j1`.
These are actual producer compilation receipts; they are not a fresh upstream
context build.

Request binds exact expectedEnv, export requestId, Name, recordId, statementId,
statement.type and explicit occurrence/input/output-byte limits. The loader calls
public Bundle.load/checkAttempt, validates and hashes the stored export request,
and calls validateRequest/checkClosures before display. Response retains exact
IDs, displayOnly authority, unknown claim/sourceBinding/freshness and
notPerformed kernelReplay. Missing retrieval remains missing/unknown with null
view and IDs. No view identity/domain, activation key or bundle mutation exists.

Display walks canonical table occurrences directly. Each occurrence preserves
node index, full child-slot path, depth, exact row, ordered children, optional
scoped bvar binding and direct application-spine annotation. Binder identity is
exact Name plus binder occurrence path; shared bvar nodes do not acquire global
labels. App steps retain every source app-chain index/path/function/argument,
and text flattens all direct arguments, stopping at every non-app wrapper.
Universe table and ordered refs, all Expr tags, metadata/Syntax, binder info and
let nondependency flags remain explicit. Leading forall occurrences form a
structural telescope. Text is fully bracketed, escaped exactJSON and explicitly
notLeanSyntax. It infers no hypotheses, Prop-ness or projection declarations.

Budgets are charged before descending, with full anchored omissions and sticky
partial status. The schema documents a conservative serialized-output upper
reservation including actual inherited binding bytes, full path costs, all
quadratic app-prefix annotations and their escaped text duplication. Source app
heights are computed bottom-up without occurrence expansion. Exact response
metadata and level-table reservations are charged before rendering/text work;
an unfit base reservation fails boundedly. Final canonical response byte size is
also checked. This is conservative admission, not maximal useful-output fitting
or a proof of host memory/time usage. Bundle loading and JSON/string ingestion
remain separate costs.

The local checker has its own occurrence walk. It validates anchors/depth,
exact tags/payloads/source refs, ordered child slots, bvar level and binder
identity, app re-nesting annotations, telescope, text, count and partial status.
It validates child arities before walking untrusted nested app annotations.
For complete views it reconstructs every source row in original canonical order,
requires exact reconstruction, decodes/re-interns through accepted Codec and
reproduces the original statement payload/statementId. This is executable
structural correspondence, not theorem semantics or kernel replay. Partial
checks permit anchored omissions; deterministic budget-choice validation belongs
to the independent rederivation gate.

The compiled signatures and exact axiom audit are in
[compiled-api.txt](../../examples/context-display/receipts/compiled-api.txt).
`canonicalEqualityGate_sound` proves successful pure String equality-gate return
entails equality of the strings and has no axioms. The separate narrow
`reconstructed_statement_identity` substitution lemma reports the standard
`propext`, `Classical.choice`, `Quot.sound` dependency set through Json/object
construction. There are no new axiom declarations, sorry or native_decide.
Neither lemma proves the whole renderer/checker, unsafe Codec calls, generated C,
compiler/runtime, hashes or OS correct. The producer and its local checker share
primitive path/binding/spine/text helpers; this is not the independent consumer.

Literal goldens were written before the first renderer execution, from the
preserved exact DAG and hand-authored structural shapes. They pin the old premise
as Eq applied to the curried Output.rejected application, its full ordered chain,
three bvar22 occurrences at depths 9/10/11 with different binder paths/Names,
real Expr.proj, let/mdata, shadowing/hygienic Names, universe heads, bvar-headed
application and zero/exact boundaries. No old cold answer was regenerated.

Producer tests pass four complete fixtures covering all Expr tags, all level
tags, exact escaped/hygienic Names and metadata. Twelve mutants reject swapped
function/argument, reordered app steps, changed universe/projection index,
dropped argument/metadata, incorrect bvar scope/path/name, changed source/text
and missing partial status. One early candidate rejection surfaced a Lean array
bounds diagnostic before returning an error; arity validation was moved ahead
of spine inspection and the final suite rejects cleanly. This failure is recorded
as a repaired producer-checker defect, not credited as the intended rejection.

Deep direct app spines explicitly measured the problematic prefix/path volume:

| Steps | Actual complete view bytes | Reserved bytes | Visits at 65,536-byte cap |
| --- | ---: | ---: | ---: |
|8|9,108|511,120|0|
|32|159,112|7,523,312|0|
|128|6,563,710|213,595,504|0|
|256|48,529,726|1,385,583,984|0|

At the small cap these omit the root before expanding and use 280–282 actual
view bytes. Exact leaf conservative admission boundary 8,528 succeeds complete;
8,527 yields anchored partial. Zero occurrences yields partial; zero bytes fails
boundedly. These are executable accounting regressions, not a formal all-input
allocation bound. Full results are in
[producer-test-results.json](../../examples/context-display/receipts/producer-test-results.json).

The actual unchanged native Core theorem display retains environment
`75491927518f9d452526fe7e068519201b87113980ac0595870d7333c543201f` and
statementId `beda535d1fdc6f3a5042fd62ed27621e56365499de81de51b3ed5df886c9c4f2`.
Complete output has 187 expression occurrence visits and 164,076 canonical response
bytes. The preserved original bundle manifest SHA256 is
`26cb4574e0697e52d4d01b908c2d26bfd96edf689135f24a344ea94b741a1877`.
Native integration covers complete/partial/missing retrieval, zero bytes,
stale env, wrong export/record/statement IDs and unsupported body field.
The stable-binary run is bound in
[integration-results.json](../../examples/context-display/receipts/integration-results.json).

The recursive source inventory audits 712 modules, with no Environment/Elab/Meta,
Compiler, loader or package Import/Export module in the offline closure.
Accepted Lean.Util.ImportingFlag is the inherited named support exception.
Minimal native startup reuses the accepted read-only initialization object;
forbidden importer/environment/frontend symbols and leanshared linkage are
absent. libc/libm/loader remain linked. Source/native object/toolchain hashes and
original cold artifact hashes are in
[producer-audit.json](../../examples/context-display/receipts/producer-audit.json).
This establishes the inspected source/symbol boundary, not a sandbox, complete
executed-call inventory or absence of all OS capabilities.

Separate consumer rederivation, activation substitution negatives, independent
challenge and a new one-run authoring task are not supplied by this producer.
Shared JSON/compiler/runtime and parent source-reading common-mode risks remain.
No independent export fidelity, authenticated/current-source binding, kernel
replay, causal agent advantage, runtime conformance, activation approval,
all-platform delivery or framework readiness follows from this milestone.
