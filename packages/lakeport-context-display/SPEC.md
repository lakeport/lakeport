# Contract display v1 (producer schema)

2026-11-10. This diagnostic layer imports accepted context Bundle; no artifact
loader, Meta, Elab, proof-body expansion or declaration evaluation. No view ID.
All JSON follows context Canon; Nats are canonical decimal strings. Name is the
unchanged recursive exactJSON Name array. Every object below has exactly the
listed fields. Array order matters.

Command: `context-display display --bundle B --request Q`.

Request: `{schema,expectedEnv,requestId,name,recordId,statementId,field,limits}`.
Schema `lakeport.context.display-request.v1`; field `statement.type` only.
expectedEnv and requestId must equal the verified bundle environment/export
request. Exact selected recordId and statementId must match the record. A
missing name requires null recordId/statementId. Limits are
`{occurrences,outputBytes,inputBytes}`. inputBytes bounds request file bytes;
occurrences bounds admitted expression occurrences (not distinct DAG nodes).
No new hash domain or identity is defined.

Response: `{schema,envID,requestId,name,recordId,statementId,field,limits,retrieval,
status,authority,claim,sourceBinding,freshness,kernelReplay,view}`.
Schema `lakeport.context.display.v1`; authority `displayOnly`; claim/sourceBinding/
freshness `unknown`; kernelReplay `notPerformed`. Retrieval is found or
retrievalMissing; status is complete/partial/retrievalMissing. Missing view and
IDs are null. Limits echo the exact request limits.

View: `{status,tree,telescope,levels,text,textFormat,visits}`. Status complete or
partial; textFormat `notLeanSyntax`. Levels is the exact original level table,
including every ordered reference and exact Name. Text begins
`[notLeanSyntax levelsExactJSON=<canonical levels> <tree text>]`.

Full occurrence: `{node,path,depth,tag,exact,children,binding,application}`.
node is source node index; path is array of source **row slots** from root ([]).
Depth counts enclosing body binders. exact is the original canonical source
row with every payload and ordered ref retained, including full metadata/Syntax.
Children are ordered by ascending expression-child slot:
app 1,2; lam/forall 2,3; let 2,3,4; mdata 2; proj 3; others none.
Body slots 3 for lam/forall and 4 for let push binder identity; binder types and
let values do not. Tag is the original codec tag. binding is null except bvar,
where it is `{index,level,name,binderPath}`; level=depth-1-index, name and
binderPath identify the precise enclosing binder occurrence. No shared-node
binder cache or inferred hypothesis/Prop annotation exists.

Application is null except app, where it is `{head,steps}`. head is `{node,path}`;
steps are inner-to-outer `{node,path,function,argument,argumentPath}` preserving
every direct source app occurrence and all ordered arguments. App flattening
stops at all non-app tags, including mdata/let, and at anchored omitted heads.
Only already metered occurrences are traversed to form these annotations.
Text uses `[app <anchor> applicationExactJSON=<canonical application> head=<head
text> arguments=[<argument texts separated by one space>]]`. All other full
nodes use `[<tag> <anchor> exactJSON=<canonical source row><binding text><child
texts each prefixed by one space>]`. Binding text is empty or
` binding=<canonical binding>`. Anchor is `[node=<canonical node> path=<canonical
path> depth=<canonical depth>]`. All Names are escaped canonical exactJSON,
never notation or dot-split names. All universes are retained in the visible
levels table and ordered constant/sort refs. String literals use canonical JSON.

Omission: `{node,path,depth,tag:"omitted",reason}` with reason occurrence_limit
or byte_limit. Text is `[omitted <anchor> reason=<canonical reason>]`. Any omission
sets top view/response partial. Before display expansion, reserve the exact null-view response envelope canonical
byte length plus 16; this includes the request Name/IDs/limits. For the view,
reserve `4096 + 16*canonical(levels).utf8ByteSize`; fail boundedly before
text construction if this metadata reservation cannot fit. Compute source-table direct
application heights bottom-up, h(app f a)=h(f)+1 and h(other)=0, without occurrence
expansion. Let p be occurrence path length and d the decimal digit count of the
source table size. Per-node pre-descent reservation is:

```
4096 + 16*(canonical(row).utf8ByteSize + canonical(binding).utf8ByteSize)
  + 32*canonical(path).utf8ByteSize
  + (if h=0 then 0 else 8*(h+1)*(1024 + 16*(p+h+1) + 16*d))
```

The app term reserves all full prefix step/head/index/path fields, including
escaped-text duplication. Path slots are one-digit values 1–4. Inherited exact
binder Names are charged using actual binding bytes. This deliberately pays
quadratic annotation/path output before descending, even if a later subtree is
omitted. The first unreservable node becomes an omission, without descending. Occurrence
limit precedes byte reservation. This is intentionally conservative: the maximum
complete display need not be selected for a byte cap. Final exact response size
is separately checked; if even the bounded response does not fit, fail explicitly
with boundedFailure (no successful oversized or falsely complete response).
Original DAG remains available via existing query. This bounds display expansion,
not all bundle ingestion, JSON parsing or string decoding work. Metadata is
fully retained, never silently omitted; a node too large is an anchored omission.

Telescope is the maximal rendered leading forall chain. Entries are
`{node,path,depth,name,binderInfo,typePath,bodyPath}`. Omitted body stops the chain.
This is a structural telescope, never hypothesis inference.

The pure `canonicalEqualityGate_sound` theorem proves successful equality-gate
return entails equality of its two String inputs. It does not prove the complete
unsafe checker, the codec or compiled runtime correct.

Local checker independently walks view children against validated source slots,
anchors, tags, exact payloads, binding equations and source app chain refs. It
checks text from structural view, telescope, levels, count and partial status.
Complete views reconstruct all canonical rows in original index order, decode and
re-intern them using accepted Codec (including scoped validation and exact DAG
reencoding), then reproduce the original statement payload and statementId.
No theorem-semantic or kernel replay conclusion follows. This checker shares
primitive path/binding/spine/text helpers with producer and is not the separate
consumer. A separate consumer must rederive all response bytes without importing
these producer rendering/checking helpers. Shared JSON/runtime trust remains.
