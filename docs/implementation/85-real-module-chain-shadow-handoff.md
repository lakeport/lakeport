# 85 — Real module-chain shadow conversion

Parent design disposition after Fable counsel bfa8244e-3b95-4ec5-838d-2988818572cd and bounded acceptance84. This authorizes an isolated experiment, not production conversion. Existing Sol owns `experiments/view-module-chain/` and report86 only. Preserve the exact accepted80/84 inputs before work. No accepted packages, examples, receipts, native/Wasm artifacts or checkers may be edited.

The roadmap still requires compile-time authoring dependencies to stay out of deployed apps. The public-meta sandbox is a mechanism witness; it does not discharge that requirement for Lakeport. The next executable must use the actual AppSchema, ReadM and ViewPlan preparation, not a replacement toy schema.

## Source conversion and serial checkpoints

Convert the actual 26-module AppRender closure recorded in80, in isolated output roots, bottom up: Core, Signals, App, reactive-app, then the frontend and authored entry. Retain import order and all executable/proof bodies. Default translation is `module`, `public import` for existing runtime imports, and `@[expose] public section`. This preserves the old transparent public surface; API sealing is outside this experiment. Record precise exceptions rather than calling a changed body identical.

Keep the five scoped legacy syntax declarations. Make legacy Syntax a module with the necessary public meta Init import; each actual legacy use site gets a private meta Syntax import and an explicit public runtime Core.View dependency where needed. New Controls publicly imports Core.View; new Syntax publicly imports Controls and uses meta Init. The authored real plan imports actual AppRender and Controls publicly and new Syntax as meta. Preserve report80's explicit View result annotation, props-only primitives and generic containers.

First test the complete frontend constructs, unchanged legacy tags and existing #eval commands. If evaluation/import phase restrictions fail, retain the exact failure and report it before moving #eval, changing bodies or altering the accepted traces. Do not silently delete commands, add fake imports or substitute runtime implementations. Small header/visibility fixes within this conversion may be made with recorded diffs; changes to computation require parent disposition.

## Real entry and independent expectations

Retain authored render/readInputs/plan-render equalities against frozen ReactiveApp definitions. Add actual prepareView equality over the chosen initial canonical state with the real depth/fuel parameters. Before executing the converted entry, freeze the observable tree and route output from a separate entry over the accepted non-module handwritten plan. Use a deterministic observable representation with explicit fields; a success banner alone is insufficient. Do not derive expectations by running the converted implementation.

The converted module entry must execute real prepareView and report that same output. Use its actual generated main and runtime initializer. No facade object, edited generated initializer or shim replacing semantics. Bind the compiler, accepted inputs, generated C, objects, selected archives, link command/map and executed binary. The current renderer builder's LP_MODULE_INIT binding is inspected separately in `experiments/view-authoring-parent/runtime-entry-sites.json`; do not modify that production builder here.

## Verification

- Machine-check unchanged bodies for all26 modules, with a literal exception list for headers/wrappers and scoped declarations. Compare each generated C with its accepted input and classify differences beyond initialization; do not assume C identity.
- Check required existing theorem names, exact elaborated statement identities and observed axiom sets. Compile a bounded representative set of unchanged proof consumers (AppReadProofs, AppProjectionProofs, ConsumerWitnesses, InterfaceChecks and WrongEvent) against the converted chain. Report any visibility or proof breakage.
- Run the real native entry against the frozen output. Inspect actual runtime initializer edges, link map and retained symbols. Inventory Syntax/meta/helper definitions present in objects separately from what the linker discards. Attempt the strongest native check with Syntax objects omitted; preserve failure if the linker requires them.
- Negative controls: non-module downstream entry, explicit combined legacy initializer, public non-meta Syntax import, and a macro referencing a runtime helper available only through a meta import. The first three must reveal retained authoring initialization; the last must test phase rejection. Module import of unchanged non-module Core remains a negative control.
- Re-measure wholesale ViewApi opening in module and non-module downstreams, the14 negative fixtures and30 LSP queries from80. Retain genuine JSON-RPC response correlation, pre-shutdown versioned diagnostics, closing-tag navigation limitations and whole-tag error ranges. WrongEvent's unchanged source/position remains a compatibility obligation.
- Inventory reverse consumers across Host, Web, Memo, AppMemo, DataCodec, Producer and CommandBytes. Their broad recompilation and runtime corpus reacceptance belong to the subsequent deployed-root checkpoint, not to this first shadow receipt. This explicitly defers counsel P7's broad build while retaining its requirement before adoption.

Std remains unchanged and separately reported. No import narrowing is bundled with module conversion. Use pinned4.35, the shared `/dev/shm/lakeport-pure-compile.lock`, single-job Lean/C/link work and unique attempt directories with pending-before-preflight status. Initial capacity observed by parent:21GiB available RAM,26GiB /dev/shm,31GiB root disk. Recheck before heavy work; no stock rebuild/download or concurrent compiler fanout.

## Stop and subsequent gates

Stop for parent review after the real native shadow receipt. Wasm of that same entry is a separate next gate, using the preserved coherent toolchain and explicit runtime initializer/export/retention inspection; native exclusion does not imply wasm-ld or other platform exclusion. No iOS execution is scheduled.

Then implement typed Inputs over the converted real chain, preserving actual read-program equality; expand keyed/routed consumers and contracts. Extend conversion to deployed AppMemo and Web roots and rerun their accepted corpora before any production adoption. Adopt production in one reviewed re-baseline after affected evidence is ready, avoiding repeated partial acceptance transfers. Shared-library/export roots and each platform linker remain explicit future checks. Owned slots, layout/styles/accessibility, component discovery and cold authoring remain required unfinished work.
