# Lakeport context v1 implementation contract

2026-11-10 historical integration contract. The codec subinterface described below is mutable before 1.0 under the unfreeze plan;
import/publication evidence must be re-established for the actual changed sources.
This is tooling, never a runtime dependency. Evidence is not policy acceptance.

## Canonical bytes and identity

UTF-8 JSON without whitespace or trailing newline. Object keys are unique ASCII,
sorted by byte order. Strings escape quote and backslash; all U+0000–U+001F use
lowercase `\u00xx` (no short escapes). All other Unicode scalar values are raw
UTF-8, without normalization, including DEL. Reject invalid UTF-8, lone surrogate,
duplicate keys, numbers, unknown fields at typed boundaries, trailing input.
Values are objects, arrays, strings, bool or null; no JSON numbers. Nat uses
`0` or `[1-9][0-9]*` strings. Signed integer adds `-[1-9][0-9]*`; no negative zero.
Array order is identity. Parsing may accept whitespace/alternative valid escapes
for requests; stored canonical files must byte-equal their canonical reencoding.

SHA-256 lowercase hex. `id(tag,j) = SHA256(UTF8("lakeport.context.v1/" ++ tag ++
"\n") ++ canonical(j))`. Raw file hashes use SHA256(bytes) with no domain.
String-table keys use raw UTF-8 SHA256; contents are raw UTF-8, not quoted JSON.
File names are validated lowercase 64-hex IDs, never supplied arbitrary paths.
Hash equality is byte identity, not equivalence, authentication or kernel replay.

## Lossless codec

Name is `["anonymous"]`, `["str",parent,string]`, `["num",parent,nat]`.
No splitting dots, stripping private/macro components or sorting universes.

An expression encoding is `{ "levels": [...], "nodes": [...], "root": nat }`.
Level table nodes: `["zero"]`, `["succ",ref]`, `["max",ref,ref]`,
`["imax",ref,ref]`, `["param",Name]`. Expression nodes:

- `["bvar",nat]`, `["sort",levelRef]`, `["const",Name,[levelRef,...]]`
- `["app",exprRef,exprRef]`
- `["lam",Name,typeRef,bodyRef,binder]`, `["forall",Name,typeRef,bodyRef,binder]`
- `["let",Name,typeRef,valueRef,bodyRef,nondepBool]`
- `["nat",nat]`, `["string",string]`
- `["mdata",[[Name,DataValue],...],exprRef]`
- `["proj",Name,nat,exprRef]`

Binder is `default`, `implicit`, `strictImplicit`, `instImplicit`.
Each expression field (type, value, each recursor RHS) has its own tables.
Each table is interned by exact canonical node content, deterministic depth-first
left-to-right first-visit postorder. No pointer-based identity, unordered hash
iteration or Expr equality that ignores metadata. A pointer-address cache may
only map an already visited object to an already content-interned index; it must
not affect output. Tests compare cache-enabled/disabled output. References are decimal indices strictly
less than the referencing node index. Reject fvars, mvars and level mvars.
Root is last node. Reject duplicate nodes, unreachable nodes/levels and any
noncanonical traversal order by content-preserving reencoding. Validate binder
scope for every occurrence using bottom-up loose-bvar range: bvar i has i+1;
lam/forall max(type,body-1); let max(type,value,body-1); others max(children).
Require root range zero. A node-OK cache at one depth is unsound. DAG validation
must not expand the tree; encode/decode/reencode need shared-subgraph memoisation
and bounded work, measured in table nodes and canonical bytes. No unmeasured
linear-time claim is an implementation receipt.
Level parameters must belong to the declaration's ordered universe list when
validating a declaration, in type/value/every rule RHS. Codec standalone accepts declared parameter list.

DataValue tags: `["string",s]`, `["bool",b]`, `["name",Name]`, `["nat",n]`,
`["int",i]`, `["syntax",Syntax]`. Preserve KVMap entry order and duplicate names:
it is a list, not a JSON object. Every value constructor is implemented.

Syntax tags: `["missing"]`, `["node",SourceInfo,Name,[Syntax,...]]`,
`["atom",SourceInfo,string]`, `["ident",SourceInfo,RawSubstring,Name,[Preresolved,...]]`.
Preresolved is `["namespace",Name]` or `["decl",Name,[string,...]]`.
SourceInfo is `["none"]`, `["synthetic",pos,endPos,canonicalBool]`, or
`["original",RawSubstring,pos,RawSubstring,endPos]`.
RawSubstring is `[stringHash,startByte,stopByte]`; preserve original full string,
not sliced text. Raw positions are unvalidated Nat coordinates: no invented
Unicode boundary/order restriction. String hash resolution verifies full bytes
and UTF-8. Store each full source string once across the bundle. Decoder retains
exact raw fields even if synthetic positions do not describe valid source spans.
Syntax Name fields are metadata, not semantic constant dependency edges.

Statement/body identities transitively bind string-table bytes by their hashes.
Exact metadata can bind a statement to an entire source file; comment-only edits
can change such IDs. Embedded dependency text is redistributed. No metadata
erasure or unsupported marker is permitted to make a statement fit a budget.

## Record contract

Namespace `Lakeport.Context`. `Canon` owns bytes/hash/parser, `Codec` owns encoding.
`Record` consumes Codec and emits JSON records. All public fallible functions use
`Except String` (IO boundary may raise an IO error translated to failed attempt).
Codec returns expression JSON plus a map/list of `(hash, rawString)` entries;
consumers can union entries only if equal hashes have identical bytes.

Statement payload `{name, universes, type}`; `statementId=id("statement",payload)`.
Body payload `{kind, fields}` contains ALL non-ConstantVal fields.
The exact body `kind` tags are `axiom`, `def`, `theorem`, `opaque`, `inductive`,
`constructor`, `recursor`, `quotient`. The abbreviated declaration names below
describe Lean constructors; they are not alternate wire tags. Fields are:
axiom isUnsafe; def value/hints/safety/all; theorem value/all;
opaque value/isUnsafe/all; induct numParams/numIndices/all/ctors/numNested/
isRec/isUnsafe/isReflexive; ctor induct/cidx/numParams/numFields/isUnsafe;
rec all/numParams/numIndices/numMotives/numMinors/rules/k/isUnsafe, with ordered
rules `{ctor,nfields,rhs}`; quot kind (`type`, `ctor`, `lift`, or `ind`). Reducibility hints retain constructor and
regular height, safety retains safe/unsafe/partial. Expressions use codec above.
`bodyId=id("body",payload)` only if complete fields available.
`declId=id("declaration",{statementId,bodyId})` only if body identity available.
Genuine axiom/structural declarations have complete kind fields despite no value.
Unknown hidden kind/body has null bodyId/declId, never a hashed missing marker.

Record `{schema,name,statement,statementId,body,bodyId,declId,visibility,edges}`.
`schema="lakeport.context.record.v1"`; body null when unavailable.
visibility records run, module provider, module-system flag, loaded parts,
body availability and axiom classification (`genuine`, `stub`, `unknown`, `not_axiom`).
Inspect raw module constant arrays, not merged `const2ModIdx` attribution:
constNames/constants lengths must match and each key must equal ci.name, else
export fails. Providers are every (module index, constant index) occurrence.
Byte-equal duplicate (kind,statementId,bodyId) triples retain ordered providers.
Different triples make the Name ambiguous: if reached, export fails; unrelated
ambiguous names do not poison an otherwise valid export. Pretty display is separate.
`recordId=id("record",record)`; `nameId=id("name",Name)` determines record filename.
No recursive Merkle links between declarations. Mutual references are Names.

Edges `{type:[Name],body:[Name],structural:[Name]}` are sorted unique Name sets
by canonical Name bytes. Independent direct Expr walk includes projection names,
does not treat binder names/metadata names as declarations. Structural includes
mutual all (including self), constructors, constructor induct, recursor all/rule
ctors/rule RHS constants. Nat/String literals in any expression add structural
dependencies on Nat/String respectively, including types and recursor RHS.
Quotient family is Quot/Quot.mk/Quot.lift/Quot.ind, each pointing to other three.
Induct I points to recursor R iff I occurs in R.all in the private map; require
same provider module for this association. Record the reverse index. Its unseen
completeness is exporter-attested: offline verification checks consistency among
present records, not fidelity to an environment it never imports.
Replacement and foreign edges live in execution extension, not statement/body IDs.

## Request and graph contract

Export request schema `lakeport.context.export.v1`: `{schema,modules,artifacts,
roots,dimensions,limits,backend,policyId,expectedEnv,metadataMode}` plus optional
`edgeKinds` and `pinnedBoundaries`. edgeKinds is a sorted unique list of type,
body, structural, replacement, foreign; absent means every rule-required kind.
Selecting fewer than a dimension's required kinds fails explicitly (it cannot
produce complete meaning/axiom evidence). Boundaries default empty, each binds
exact Name, statementId and module artifact hash. ExpectedEnv may be null only
for a fresh export; a supplied string always requires exact equality. Offline
verification requires a concrete expected environment string.
modules/roots use exact Names. artifacts is an ordered resolved manifest with
module Name, module-system flag and parts `{kind,path,sha256}`. Runtime/tool
identities are separately bound. dimensions selected from `meaning`, `axioms`,
`proofAudit`, `execution`. metadataMode `restricted` or `recorded` explicitly
authorizes its importer mode; no fallback. All limits explicit decimal strings:
nodes, edges, depth, inputBytes, outputBytes, wallMilliseconds. No defaults yet.
No plugins/requested Lean source/evalConst. Paths are input artifacts, never code
snippets. policyId is identity only; policy evaluation is external to exporter.
Backend is exactly `c` or `llvm`; `native` is not a Lean extern-selection backend.
Unknown backend requests fail before artifact work.

Exact root records are independently retrievable. Meaning follows type edges
always, definition bodies and structural edges, stops at theorem/opaque/axiom
bodies with declared rule (not missing). Proof audit and own axioms follow full
type/body/structural graph. Axioms are actual private declarations, not stubs.
Execution follows body/structural/replacement as a conservative inventory, never
claims executed-call completeness. Missing roots => retrievalMissing/claimUnknown.

Traversal dimension order is meaning, axioms, proofAudit, execution; each is
multi-source level-synchronous BFS. Collect all targets at a depth, deduplicate,
sort by canonical Name and admit in that order. First failing admission stops
further admissions, without skipping to smaller records. Sorted roots and
per-dimension visited sets; nodes/edges/depth limits are per dimension.
Admit all same-depth candidates before expanding any of them. traversedEdges
counts successfully enqueued edges before a cut (including targets already
visited), never attempted edges after it. Roots have depth zero; a zero depth
limit admits roots and cuts outgoing targets. Missing target reason is
missing_record; retrievalMissing status is reserved for a missing requested root.
Nonroot count/depth cuts yield incomplete; blocked root yields boundedFailure.
At each depth incoming candidates sort by canonical target Name, canonical source
Name, then kind. An admitted target is visited once; cut/missing targets retain
each incoming frontier edge. Outgoing category order is type, structural, body
(when followed), replacement; each category's Names are canonical-sorted.
Cuts are deliberately conservative and sticky: after the first node/edge cut,
all queued but unadmitted targets receive that cut reason, even if their edge
was already counted. Current-depth admitted records remain. Subsequent outgoing
edges, including edges to visited targets, retain cut frontiers; a later admission
candidate for an already visited target is skipped. Thus a zero edge budget may
produce incomplete even for a self-edge. This is a traversal-work boundary, not
a claim that the omitted edge's target is absent. Independent consumers implement
this written rule, not a reconstruction from stored status flags.
Records atomic. Nodes/edges/depth limit expansion; output size includes all string
files and manifests. Root statement or required whole axiom set over budget =>
bounded failure, no successful partial statement. Missing/budget edges form full
frontier tuples `{from,kind,to,reason,depth}` sorted canonically; depth is source
depth and reason precedence nodes, edges, depth. Unavailable needed
body has kind body, to null, reason bodyUnavailable.
For admission with no earlier sticky cut, test nodes before depth: with one
admitted root, nodes="1" and depth="0", its new dependency gets node_limit,
not depth_limit. A prior sticky reason remains the reason for later cuts.
In axioms/proofAudit, an admitted record classified stub or unknown adds
axiom_classification_unknown using its incoming tuple: original source/kind/target
and parent depth. A requested root uses from=to=root, kind="root", depth="0".
It is not a new local kind="axiom", to=null tuple. Both classifications use this
rule. Such frontiers make the whole axiom array null.
Frontier is computed from
record edges and chosen rules, never trusted from complete booleans; edge fidelity
is a separate exporter/differential-oracle obligation. Bytes are cumulative across
dimensions and count shared files once. V1 uses exact whole-output byte admission
after node/edge/depth traversal: total includes records, strings, dimensions,
extensions and manifest. If too large, fail boundedly with required size; no
outputBytes frontier or iterative shrinking is implemented. This deliberately
avoids trusting byte-size claims for omitted records that cannot be recomputed
offline. Exact statements and axiom sets are never truncated to fit.
Wall timeout/process kill produces failed attempt only, never frontier success.
State complete iff no frontier/boundary; incomplete otherwise. Explicit pinned
boundary carries Name+artifact hash+statementId and yields distinct
completeModuloPinnedBoundary. No implicit Init/Std/Lean stop. No pagination v1.
Each dimension reports only applied pins; a pin need not be reachable in every
dimension. Global unused-pin rejection occurs only if all requested dimensions
are complete and no dimension applied it. A cut can prevent reaching a pin.
For this check, both complete and completeModuloPinnedBoundary count as complete.
A requested root may itself be pinned: its exact record is retained, expansion
stops, and the result is completeModuloPinnedBoundary. artifactHash means the raw
SHA-256 of any declared part of that Name's provider module, including IR parts (not only the
olean part); the enclosing envID still binds every declared artifact part.
Only applied pins assert an artifact/statement boundary. A pin not reached because
of a cut need not have a record in the bundle and makes no boundary claim. Its
Name/hash shapes are still checked; provider and statement binding are required
when applied. No extra record is retained merely to make an unused pin checkable.
The axioms field is null outside axioms/proofAudit, and null for an incomplete
axiom/proof audit. Only complete sets are arrays. Foreign is null outside
execution. Unsupported execution kinds or unknown callbacks/foreign
correspondence introduce an explicit uncertainty frontier; represented metadata
reachability alone never yields an execution-complete claim.
Execution frontier placement is exact: each admitted record without an extension
gets `{from:Name,kind:"execution",to:null,reason:"executionExtensionUnavailable",depth}`;
with an extension but no record metadata the reason is `executionMetadataMissing`.
Only a present metadata record under `coverage:"unknown"` gets the per-record
reason `executionCoverageUnknown`. The unsupported-kinds list and unknown
callbacks/foreign correspondence are global limitations: in v1 every requested
execution root gets one `executionUncertainty` tuple with that root as `from`,
kind `execution`, null `to`, depth `"0"`, when an execution extension is present.
They do not create an uncertainty tuple at every reached record. These tuples
do not increment traversedEdges; replacement edges do.
`closureId=id("closure",{ruleVersion,dimension,roots,records,frontier,boundaries})`
where records is sorted `[Name,recordId]` pairs. Full frontier retained in bundle;
query may emit count+digest and bounded prefix, never imply omitted edges absent.

## Import, inventory and publication

Trusted artifact ingestion, not sandbox. Private/loadExts=false graph run;
private/loadExts=true extension run only in explicit recorded mode, separate
process. Each records trustLevel, visibility, initializerEnable, plugins,
dynamic libraries, toolchain, source binding and actual opened-file evidence.
False does not imply every extension is absent (probe replacement data survived);
coverage is per field/run, not inferred from global flag. Recorded collectAxioms
is artifact evidence, absent distinguishable from empty. Compare root sets where
both available and complete; disagreement fails export with diagnostic receipt.
Own walk is plain reachability, no memoized incomplete per-node axiom sets.
Metadata comparison uses a separately identified own walk matching the recorded
collector's type/value/inductive-constructor relation. It compares exact sets
and fails any disagreement; notCompared is explicit when incomplete/absent.
The full structural meaning/proof audit relation is broader and its additional
axioms are reported separately, not falsely compared as if the relations matched.

Use checked environment/skipRealize. Do not initialize worker searchPath; unset
LEAN_PATH so an absent arts entry fails in-process. Import flags pinned defaults.
Closed part-kind enum in load order: olean, olean.server, olean.private, ir.sig, ir.
Module-system imports require all three olean parts; non-module exactly olean.
All used IR parts must be declared. Explicit arts for transitive modules; exact
effective module order must match request. Stage artifact bytes locally, verify
pre/post hashes, fail mutation. Actual opened-file observation by supervisor
must detect lookup fallbacks; unavailable observation => inventory unknown and
no full-inventory claim. No inherited secret environment; controlled HOME/PATH
only as required (do not alter global configuration).
envID domain `environment` binds declared ordered resolved imports/parts,
flags, Lean/Lake binaries+commit, exporter source/schema/options,
backend and external policy identity. Source correspondence unknown without
validated build receipt. Full artifact hashing intentionally over-invalidates.
Observed inventory belongs to attempt receipt, never deterministic IDs; observed
mismatch fails. visibility.run and manifest runs contain deterministic mode
descriptors (visibility,loadExts,etc.), never attempt ID/PID/time.

Execution extension `lakeport.context.execution.v1` keeps per-record producing
run and ordered extern variants, backend selection, replacement, definition
safety, opaque flag, coveredKinds and explicit unknown unsupported kinds:
sourcePartial, csimp, init, export, noncomputable, inline, specialize, builtins.
Callback targets unknown; compiler/link/foreign/host correspondence unestablished.
sorry separate; actual native axiom Names retained; pattern-based annotations
do not prove origin. Tool dependency inventory separate from application.

Bundle manifest schema `lakeport.context.bundle.v1` binds envID, request ID,
exporter identity, runs, sorted files `{path,sha256,bytes}`, roots and dimensions.
Paths: `records/<nameId>.json`, `strings/<hash>`, `dimensions/<name>.json`,
`ext/execution.v1.json`. manifest excludes its own hash and volatile attempt time.
File set exact: reject extras, duplicates, symlinks/path traversal and missing data.
Record files equal exactly the union of record entries in the recomputed requested
dimensions. Unreached record files are rejected even if listed in a run's recordIds;
run inventories may describe the larger imported pool but do not authorize files.
Offline verify/query and staging verification recheck the stored request's whole
outputBytes limit against actual manifest plus declared-and-validated file bytes.
String files equal exactly the union of record references; empty string is legal.
Attempt start written before request parsing or other work outside immutable bundle;
it binds a unique attemptId, with raw request hash and parsed requestId initially null; both are populated after a valid parse. A malformed request leaves them null and cannot validate an older success.
Final receipt binds parsed requestId,
attemptId + manifest hash. Manifest last, directory rename publishes atomically
to new destination (no overwrite). Failure/timeout/kill never advances latest;
latest-attempt start remains failed/incomplete, cannot select old success.

Offline executable imports no Import/Environment code and never loads artifacts.
`query --bundle B --request Q`, `verify --bundle B --expect E`; export is separate
executable exposed by a thin launcher dispatch, Lean-authored production logic.
Verify recomputes canonical files/IDs/codec/edges/frontier, validates manifest and
attempt linkage, explicit expectedEnv, optional current manifest. Internal integrity
does not prove exporter fidelity, source freshness, authenticity or kernel replay.
Default sourceBinding/freshness unknown; kernelReplay notPerformed.
External policy may require known fields but cannot block valid diagnostics.

Offline lookup uses a distinct request with exact fields `schema`, `expectedEnv`,
`roots`, `dimensions`, `limits`. Schema is `lakeport.context.query-request.v1`;
expectedEnv is a required nonnull lowercase environment hash. Roots are sorted
unique exact Names; dimensions are a fixed-order subset as in export. Limits
have the same six required decimal-string fields as export. The query identity
uses domain `queryRequest`; it does not replace the bundle's export requestId.
First validate the immutable bundle, latest attempt, stored export request and
stored closures. Then retrieve any requested exact Name from present records and
derive fresh dimension results from those records with the query limits. No new
pins are assumed: omitted dependency records are frontier, even if the export
used pinned boundaries. A missing Name means retrievalMissing and claim unknown,
not proof that the declaration is absent from the imported environment. Missing
roots or bounded/incomplete closures do not suppress other exact-root diagnostics.
Response schema is `lakeport.context.query.v1`, with `envID`, export `requestId`,
`queryRequestId`, `rootRecords`, `dimensions`, `sourceBinding`, `freshness`,
`kernelReplay`, `logicalDependsOnExecution`. Each root result has exact fields
`name`, `retrieval`, `claim`, `recordId`, `record`; found results use retrieval
`found`, claim `unknown`, and the exact record and recordId. Missing results use
retrieval `retrievalMissing`, claim `unknown`, null recordId and null record.
Found is evidence availability, never policy acceptance. Whole-response byte
overflow fails with a bounded error; records are never truncated. Query clocks
may only cause failed attempts, never change deterministic closure frontiers.

Acceptance mechanically checks transitive offline imports exclude Environment,
LoadDynlib, Util.Path, Compiler, Elab, Meta and package Import/Export.
Stock Expr/Level/Hygiene/Format/Options transitively uses ImportingFlag. This
specific support module is allowed and inventoried: inspected 4.35 source stores
IO.Ref flags and has no artifact reader/loader. The exception does not permit
calling an importer or loading artifact data; its name alone is not that capability.
Static linking must exclude importer/readModuleData/Environment initializer
symbols. If only the module boundary is established, report that narrower result;
dynamic libleanshared linkage cannot support importer-code-excluded claims.

## Acceptance and release ledger

Prefreeze private false own walk and true recorded comparison first. Independent
hand edge oracle and separate Expr walker; module stub, mutual, duplicate theorem,
stray private lookup, private axiom, unrelated, type/body only, 7/9 valid extern,
sorry/native/opaque/partial. Codec all constructors, ordered duplicate metadata,
negative int, full source Syntax, huge Nat/Name/macro/private golden, malformed
DAG/scope/mvar rejection. Pure SHA256 standard vectors independently checked.
Fresh identical artifacts => identical semantic bytes. Statement/proof/import/
attribute/backend/comment-with-Syntax ID matrix. Independent consumer shares no
code and uses unrelated hash/parser, rejecting duplicate keys/IDs, missing/tamper,
forged complete, stale expectedEnv, old success after failure and unknown schema.
Zero/depth/bytes/frontier/timeout/kill tests. Six actual core roots only; ephemeral
two remain unknown. exact_tree hypotheses retrieved; missing transaction unknown.
Cold task/rubric frozen before any actual agent run; no advantage inference.

Unpassed until receipts exist: complete package integration, adversarial suite,
review, cold run. Always outside this module: kernel replay, runtime conformance,
authentication, platform/effects/HMR proofs and framework-wide readiness.
