# Context importer/exporter concrete schema

This is the current native integration shape for `lakeport.context.export.v1`.
The normative guarantees and limits remain in `SPEC.md`; any untested item here
is a pending gate, not evidence of completion.

## Request

Exact top-level fields: `schema`, `modules`, `artifacts`, `roots`,
`dimensions`, `limits`, `backend`, `policyId`, `expectedEnv`, `metadataMode`.
Optional fields are `edgeKinds` and `pinnedBoundaries`. `edgeKinds` is a sorted
unique array of supported kinds and must include every kind required by the
selected dimensions. Each pin is `{name,artifactHash,statementId}`.
Pin shapes and hashes are checked before staging. A pin applies only when its
record is admitted and traversal stops at that record. A node or depth cut can
hide a declared pin; the cut result includes no boundary claim and needs no
record or artifact match for the hidden pin. Applied pins bind the exact
statement ID and the SHA-256 of any declared part of the record's provider
module, including `ir.sig` and `ir`. `visibility.loadedParts` describes olean
visibility and does not restrict eligible pin artifacts. A pin unused across
all requested dimensions is rejected when those dimensions all finish as
complete or complete modulo pins. When a cut makes a dimension incomplete,
an unapplied pin carries no boundary claim. The bundle contains exactly the
union of records reached by its stored dimension closures.
`expectedEnv` may be null for a first export; a nonnull string must equal the
computed environment identity.
Names use the canonical Name JSON codec. `modules` are root imports. `artifacts`
is the complete effective module list, ordered as Lean imports it. Each entry is
`{module:Name,moduleSystem:bool,parts:[{kind,path,sha256}]}`. Closed part kinds
are `olean`, `olean.server`, `olean.private`, `ir.sig`, `ir`. Module-system
imports carry all three olean parts in that order; nonmodule imports carry one.
All hashes are lowercase raw SHA-256. Dimensions are selected in fixed order
`meaning`, `axioms`, `proofAudit`, `execution`. Limits are all required decimal
strings: `nodes`, `edges`, `depth`, `inputBytes`, `outputBytes`,
`wallMilliseconds`. Backend is exactly `c` or `llvm`. Metadata mode is
`restricted` or `recorded`.

## Bundle

`manifest.json` is canonical JSON with exact fields `schema`, `envID`,
`requestId`, `exporter`, `runs`, `files`, `roots`, `dimensions`.
`schema="lakeport.context.bundle.v1"`; `requestId=hashJson("request",request)`.
`exporter` is `{tool,schema,toolchain,environmentIdentity}` where
`environmentIdentity` is the exact payload hashed with domain `environment`
for `envID`. `runs` contains deterministic restricted and optionally recorded
run summaries. Each run summary includes schema, mode, moduleOrder,
recordIds (sorted `[Name,recordId]` pairs), recordedAxioms (null when not
collected), ownCollectorAxioms (uncached restricted walk or empty),
axiomComparison (per-root equal/notCompared or null), duplicateProviders,
missingRoots, ambiguousNames, structuralProviderMismatch, observedFiles (null),
inventoryCoverage (`unknown`), loadExts, initializerEnable, trustLevel,
plugins, dynamicLibraries, sourceBinding (`unknown`). `files` is sorted
by path, each `{path,sha256,bytes}`; manifest is excluded. Paths are
`records/<nameId>.json`, `strings/<rawSha256>`,
`dimensions/<label>.json`, `ext/execution.v1.json`.

`environmentIdentity` contains `modules`, original `artifacts`,
`backend`, `policyId`, `importMode`, `effectiveOrder`, `trustLevel`,
`toolchain`, `toolBinaries:{lean,lake,leanShared,export,import,kill}` (raw SHA-256 of
native binaries, `libleanshared.so`, and the pinned `/usr/bin/kill` timeout
utility), `leanCommit`, `exporterSchema`,
`sourceBinding`. Each run summary's `dynamicLibraries` contains the actual
`/proc/self/maps` mapped `libleanshared.so` path and hash when observed, or
null; it must match the pinned declared library hash when present. Other
dynamic dependencies remain unknown. Opened-file observation is not
included in deterministic IDs; no supervisor tracing is available in this
environment, so coverage remains unknown.

## External attempt sidecars

`<out>.attempt-start.json` is overwritten before reading or parsing the
request or checking an existing destination. Its initial shape is
`{schema:"lakeport.context.attempt.v1",attemptId,rawRequestHash:null,
requestId:null,expectedEnv:null,status:"started"}`; after valid request parse
the same attempt ID is rewritten with rawRequestHash, requestId and expectedEnv.
`<out>.request.json` preserves the exact original request bytes, including
permitted whitespace and escape alternatives. A verifier checks its raw SHA-256
against `rawRequestHash`, parses it strictly, and hashes canonical JSON for
`requestId`. On success, `<out>.receipt.json` is
`{schema:"lakeport.context.receipt.v1",attemptId,requestId,manifestSha256,
envID,status:"complete"}`. On caught failure `<out>.failure.json` is
`{schema:"lakeport.context.failure.v1",attemptId,status:"failed",error}`.
A verifier must require start, request, receipt and bundle to agree on the
latest attempt ID and request ID; an older receipt cannot validate after a
new start. The exporter captures the old sidecar bytes, writes the new start,
then archives the captured bytes under `<out>.attempts/<oldAttemptId>/` before
removing a stale latest failure. If the archive directory already exists, it
uses a unique suffixed directory and fails the new attempt. Sidecar writes use a task-owned random
temporary file and atomic rename and reject symlinks. Process kill can leave
only the started sidecar.

## Worker boundary

The public `lakeport-context export` dispatcher resolves request and output
paths against the caller's current directory before invoking its companion.
Direct companion invocations use absolute request and output paths, because
worker execution changes to the task staging directory.

`lakeport-context-export --request FILE --out DIRECTORY` stages each original
artifact, verifies pre/post hashes, and runs the sibling native
`lakeport-context-import` executable once in restricted mode and once more in
recorded mode only when requested. The child inherits no environment and gets
controlled HOME, PATH, the pinned toolchain shared-library path, and an empty
LEAN_PATH. The importer passes explicit
`ImportArtifacts`, does not initialize Lean's search path, and checks effective
module order. Importing trusted artifacts may execute their code in recorded
mode. No full observed-file inventory is claimed. The execution extension has
fields `schema`, `coverage`, `unsupportedKinds`, `callbackTargets`,
`foreignCorrespondence`, `sourceBinding`, `freshness`, `kernelReplay`,
`logicalDependsOnExecution`, `sorry`, `records`. Each record is
`{name,replacement,externVariants,selectedExtern,producingRun,coveredKinds}`.
Replacement is a Name or null; externVariants preserves source order and is
empty when no metadata is present in the recorded run. `selectedExtern` uses
Lean's `getExternEntryFor` with the request backend Name, or is null when no
entry matches. Restricted mode has empty records and unknown coverage.

The exporter uses a pinned stock 4.35 sysroot path for tool hashes and worker
shared-library lookup; it does not derive that path from ambient PATH or
`findSysroot`. Before publication it calls the offline bundle validator on the
staged bundle. v1 outputBytes is a deterministic whole-bundle limit: if the
required total exceeds the request limit, export fails with the required byte
count; it does not emit a partial byte frontier.

The native export/import companions take absolute request and output paths.
The public `lakeport-context` dispatcher resolves relative CLI paths before
forwarding. The wall limit is a publication deadline checked between exporter
phases; a single file hash, traversal, or staged self-verification can run past
the deadline, followed by failure before publication. Imported workers are
supervised separately: after the deadline, the exporter sends TERM to their
dedicated process group, allows a short grace period, and sends KILL when the
group still exists. A worker exit racing with cleanup can surface the OS
`no such process` error in the failed attempt receipt. This does not claim a
hard host-level runtime bound.

## Offline query request

`lakeport-context-offline query --bundle DIRECTORY --request FILE` accepts
exactly `{schema,expectedEnv,roots,dimensions,limits}`, with schema
`lakeport.context.query-request.v1`. `expectedEnv` is a required environment
ID string. Names, dimensions, and limits use the export encodings. The query
request is independently hashed with domain `queryRequest`; it does not reuse
the export request ID. The verifier first validates the immutable bundle and
its latest attempt sidecars, then computes fresh closures for the query roots.
An absent root returns `retrievalMissing` and an unknown claim rather than
reusing the export's root list or claiming a complete result.

## Wire field supplement (post-review candidate)

Together with SPEC.md's exact codec, declaration and query shapes, the following
fields define the v1 interchange. Object field sets are exact; unknown fields
and duplicate keys are rejected. Naturals are canonical decimal strings, never
JSON numbers. `Name`, ID domains and canonical ordering mean the SPEC.md codec;
`Hash` is 64 lowercase hexadecimal characters. Null means unavailable or not
computed, never an empty set.

### Visibility

Every record's `visibility` has exactly:
`{run,moduleProvider,moduleSystem,loadedParts,bodyAvailable,axiomClassification,structuralExtras}`.
`run` is `restricted` or `recorded`, a deterministic producing mode, not an
attempt identifier. `moduleProvider` is a Name; `moduleSystem` and
`bodyAvailable` are booleans. `loadedParts` is exactly `["olean"]` for a
nonmodule or `["olean","olean.server","olean.private"]` for a module.
This field does not enumerate IR files. `axiomClassification` is `genuine`,
`stub`, `unknown` or `not_axiom`; a bodyless record must be stub or unknown,
with null bodyId and declId. `structuralExtras` is a canonical sorted unique
Name array of reverse structural associations. Its completeness is exporter
attested; offline verification checks consistency among records present.

### Dimension files

Each dimension object has exactly
`{schema,dimension,roots,records,frontier,boundaries,axioms,foreign,status,closureId,visitedNodes,traversedEdges}`.
The schema is `lakeport.context.dimension.v1`; dimension is one of `meaning`,
`axioms`, `proofAudit`, `execution`. Roots are canonical sorted unique Names.
Records are sorted `[Name,recordId]` pairs. Frontier and boundaries are arrays
sorted by canonical encoded JSON bytes. A boundary has the request pin's exact
`{name,artifactHash,statementId}` fields and appears only if applied.
`visitedNodes` counts admitted records; `traversedEdges` counts charged edges,
including edges whose eventual target admission is cut, according to SPEC.md.

A frontier tuple is exactly `{from,kind,to,reason,depth}`. `from` is a Name;
`to` is a Name for an incoming edge and null for an unavailable local edge set.
`depth` is the source depth (zero for roots). Incoming kinds are `root`,
`type`, `body`, `structural`, `replacement`; local execution uncertainty uses
`execution`. Reasons are `node_limit`, `edge_limit`, `depth_limit`,
`missing_record`, `bodyUnavailable`, `axiom_classification_unknown`,
`executionExtensionUnavailable`, `executionMetadataMissing`,
`executionCoverageUnknown`, `executionUncertainty`. Unknown/stub classification
uses the existing incoming tuple, including root-to-self at depth zero;
bodyUnavailable uses kind body, null target and the admitted record's depth.
Execution local reasons use kind execution, null target and the record's depth;
executionUncertainty is emitted at every requested execution root at depth zero.
Budget precedence and sticky-cut behavior are defined in SPEC.md.

Status is derived in this priority: a missing root gives `retrievalMissing`;
a budget-blocked root gives `boundedFailure`; otherwise empty frontier with
nonempty boundaries gives `completeModuloPinnedBoundary`, empty frontier and
boundaries gives `complete`, and nonempty frontier gives `incomplete`.
`axioms` is a sorted Name array only for complete axioms/proofAudit results;
it is null for all other dimensions/statuses, including modulo pins.
`foreign` is a canonical sorted array of `[Name,externVariants,selectedExtern]`
for execution, and null otherwise. A foreign tuple reports metadata, not a
resolved runtime call target. `closureId` hashes domain `closure` over exactly
`{ruleVersion,dimension,roots,records,frontier,boundaries}` where ruleVersion is
`lakeport.context.graph.v1`. Counters and statuses are recomputed, not trusted.
Stored record files equal the union of recomputed stored dimension records;
the larger run recordIds inventory does not authorize unreachable record files.

### Execution metadata

The exact extension fields are listed above. Its schema is
`lakeport.context.execution.v1`; coverage is `recorded` or `unknown`, and
unknown coverage requires an empty records array. `unsupportedKinds` is exactly
`["sourcePartial","csimp","init","export","noncomputable","inline","specialize","builtins"]`.
`callbackTargets`, `foreignCorrespondence`, `sourceBinding`, `freshness`,
`logicalDependsOnExecution` and `sorry` are exactly `unknown`; kernelReplay is
exactly `notPerformed`. Each execution record has the six fields listed above,
a unique Name, producingRun `recorded`, and coveredKinds exactly
`["implementedBy","extern"]`. Replacement is a Name or null.

Extern entries preserve order and have one of these exact array shapes:
`["opaque"]`, `["adhoc",backendName]`, `["inline",backendName,text]`,
`["standard",backendName,symbol]`. Backend is a structural Name; opaque has
implicit backend `all`. `selectedExtern` is the first variant with backend
`all` or the requested `c`/`llvm`, otherwise null. `externVariants` may be null
for unavailable data (selectedExtern must then be null); the recorded producer
uses an empty array for known absent metadata. None of these values proves
foreign-function correspondence or executed-call closure.

### Run and identity details

Manifest exporter constants are tool `lakeport-context-export`, schema
`lakeport.context.exporter.v1`, toolchain `lean-4.35.0`. Run schema is
`lakeport.context.import-run.v1`; all run fields are enumerated above.
`moduleOrder` is the ordered effective Name array. `recordIds` is sorted
`[Name,recordId]`; `duplicateProviders` contains `[Name,[providerName,...]]`
with at least two ordered occurrences, including repeats in one module.
`ambiguousNames`, `missingRoots`, and `structuralProviderMismatch` are Name
arrays. Unreached ambiguity is diagnostic; a present record may not name an
ambiguous or structurally mismatched declaration.

`recordedAxioms` is null in restricted mode, otherwise an array of
`[rootName,NameArrayOrNull]`. `ownCollectorAxioms` uses that pair shape for the
restricted plain reachability walk and is empty in the recorded producer run.
These diagnostic per-root arrays preserve request root order; they are not
required to be sorted by canonical Name. The associated comparison array
follows the same root order. This differs from sorted recordIds and graph sets.
`axiomComparison` is null or an array of exactly `{root,status,own,recorded}`;
status `equal` requires equal available Name sets, while `notCompared` requires
at least one null set. Published recorded-mode bundles carry comparisons on
the restricted summary; the recorded summary has null comparison. A comparable
disagreement fails publication, including the retained mutual-inductive case.

`loadExts` and `initializerEnable` are both false in restricted mode and true
in recorded mode; trustLevel is `"0"`, plugins is `[]`, sourceBinding is
`unknown`, observedFiles is null and inventoryCoverage is `unknown`.
The import visibility level is always private under this v1 contract.
Dynamic-library evidence is null or the one observed `{path,sha256}` Lean
shared-library mapping described above. The environment identity retains
original artifact path strings as well as hashes: moving identical bytes to
a different original path changes envID. Tool binary keys are exactly lean,
lake, leanShared, export, import, kill. Environment exporterSchema is
`lakeport.context.exporter.v1`, trustLevel `"0"`, sourceBinding `unknown`.

The internal worker transport also uses the import-run schema tag, but is not
a bundle run summary: it has `records` and `executionRecords`, not recordIds
or axiomComparison. Each worker record is `{record,recordId,strings}`, where
strings contains `[rawSha256,rawString]` pairs. Internal requests may add
extraRoots to seed recorded replacement targets; this is not a public export
request field.

### Offline verification

`verify --bundle DIRECTORY --expect FILE` takes exactly required `expectedEnv`
and optional `requestId`, `currentManifest`. The first two are IDs and must
match. currentManifest, when supplied, is the caller's current environment
identity payload; its canonical environment-domain hash is compared with envID.
A mismatch reports freshness `stale`; absence reports `unknown`; equality
reports `matchesSuppliedManifest`. This does not inspect the current worktree.
The exact response is
`{schema,envID,requestId,manifestSha256,integrity,sourceBinding,freshness,kernelReplay}`
with schema `lakeport.context.verify.v1`, integrity `verified`, sourceBinding
`unknown`, and kernelReplay `notPerformed`. Query, verify and staged validation
recheck the stored request's whole outputBytes limit against the actual
canonical manifest bytes plus all validated declared file bytes. Attempt
sidecars and staged artifact copies are excluded from that total.

If request parsing fails, rawRequestHash and requestId in the new attempt start
remain null, and the request sidecar can still contain prior-attempt bytes;
the failed/latest attempt cannot validate an older success. Killing the
exporter can additionally leave staged artifact copies and an orphan worker
in its separate process group. Neither is a published successful bundle.
