# Exact contract display handoff

2026-11-10. Adopted parent design after source-inspecting Fable counsel; no implementation acceptance. Bounded context tooling is accepted in report54. The original cold task remains failed and unchanged. This increment addresses practical agent use without making display authoritative.

## Representation and scope

Add an offline Lean-authored statement-view command in a separate package above the accepted context tools. Existing export/query schemas, exact IDs and bundle bytes remain unchanged. View only `statement.type` in the first command; do not expand proof bodies or infer propositions, projection declarations, implicit argument omission or natural-language hypotheses.

Render directly from the validated canonical node table, after the same load/attempt/stored-request/closure/expected-environment gates as Bundle.query. Bundle.load, checkAttempt, validateRequest and checkClosures are public. A new file reader may reuse Canon.parse rather than bypassing strict canonical/request validation. No artifact import, Meta, Elab, pretty-printer or evaluation of user declarations. Existing decode/validation trust remains explicit. Codec.decodeExpr currently re-encodes and requires exact canonical DAG equality, so unreachable nodes are not an accepted escape from complete reconstruction.

Use occurrence paths (child-slot sequences), node indices and binder depth. A shared node is not a variable identity: the frozen node22 bvar8 denotes different binders at depths9/10/11. Variable displays carry index, derived level, exact binder Name and binder occurrence path. Shadowing and hygienic names stay distinct.

Flatten only direct application spines, retaining the exact head and every ordered argument, including implicit arguments and universe levels. Preserve the source app-chain indices/paths so local checks can re-nest to identical source refs. Do not flatten through mdata or let wrappers. The failed cold premise is a curried constant application, not an Expr.proj node. Explicit proj has a distinct structure/index/argument shape.

Peel leading root forall nodes into a telescope, preserving exact binder Name, binder info and type view. Do not call a binder a hypothesis or infer Prop-ness. A usedInBody annotation is optional, never required for authority; if analysis is bounded/incomplete it must be unknown rather than false. All v1 expression tags get structural shapes. Keep mdata visible; omitted metadata/Syntax payload has an explicit anchored omission. Text is derived solely from the tree, fully bracketed, all arguments, escaped full Name components, and labelled notLeanSyntax.

## Budgets, identity and checks

Each omission has node index, full occurrence path and reason. Any omission sets status partial and is visible in text. DAG sharing may expand exponentially into occurrences; meter occurrence visits and output bytes, not merely distinct DAG nodes. Do not eagerly construct an unlimited occurrence tree and trim it afterward. Exact boundary and zero budgets are tested. Failure to fit even response metadata is an explicit bounded failure, never misleading complete output.

New request/response schemas bind expected envID, export requestId, exact Name, recordId, statementId, field, limits, retrieval and status. Return authority=displayOnly, claim=unknown, sourceBinding/freshness/kernelReplay as existing evidence allows. Define no view identity domain and write no view into the bundle. Raw exact DAG remains accessible through the existing query, including when display is partial. A display digest is never a statement ID or activation allowlist key.

The local correspondence checker verifies exact tags/payloads, child refs in order, app-chain re-nesting, path/depth and bvar-level equations against the verified source DAG. For complete views, reconstruction and canonical re-interning must reproduce the exact type object and statement ID; retain original levels/metadata/string references as needed. Distinguish this structural correspondence from theorem semantics or kernel replay. Do not accept a mere pretty-text comparison as the checker.

After the producer schema is concrete and compiled, a separate consumer implementation re-derives the display, including text, and compares canonical bytes. It must not share producer rendering/checking functions. Existing validator fixes from report54 are the baseline. Record shared JSON/runtime trust and any parent source-reading common-mode risk. An activation negative must show display files/hashes cannot replace canonical type/statement evidence.

## Delivery sequence

One serial Sol starts the new package, request schema, structural renderer/local checker and literal goldens. Report checked API and frozen schema before a separate consumer implementation. Keep accepted context sources and original cold artifacts read-only. Escalate an actual upstream API gap before editing accepted sources. All Lean compilation uses shared /dev/shm/lakeport-pure-compile.lock and -j1.

Goldens precede renderer output: the old premise as an application spine; three-depth shared bvar22; real proj; let/mdata; shadowed and hygienic names; universe head; bvar-headed application; zero/exact budget. Mutants swap function/argument and argument order, change level/proj index, drop implicit arguments or mdata, and omit partial status. Renaming display labels must not change binder identity; do not claim exact statement IDs survive actual source binder-name changes.

After structural/differential gates, freeze a new authoring-shaped cold task on a different theorem, with exact DAG/source-derived obligations and per-criterion rubric before generating its display. One run, publish success or failure, no rescue. Label it display-assisted only: statement-only presentation changes input size and rendering together, so there is no causal or comparative advantage claim.

Full agent-assisted application authoring, TSX diagnostics, current-source binding, activation policy, runtime proof correspondence and all-platform delivery remain separate work.
