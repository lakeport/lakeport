# 77 — Bounded view authoring compatibility and tooling probe

The isolated prototype checks eleven literal constructor equalities and usable hover/definition locations. Compact bare tags fail with the actual legacy import chain. Its generated sample initializer calls the Syntax initializer, and the Syntax object defines eighteen macro helper symbols. Grammar selection and compile-time/runtime separation therefore remain parent decisions. This is the report76 first stop, not full M4 acceptance or a production frontend.

## Additive boundary and signatures

Only new `packages/lakeport-view`, `examples/view-authoring`, `experiments/view-authoring` and this report were authored. Existing Core, App, Signals, runtime, context tooling, markers and receipts remain unchanged. Governing docs and the source inventory are bound in `provenance.json`.

`Lakeport.View.Controls` imports Core.View only. Its checked functions are:

```lean
Text {E F : Type} (props : TextProps) : ViewApi.View E F
Button {E F : Type} (props : ViewApi.ButtonProps E) : ViewApi.View E F
Input {F E : Type} (props : ViewApi.InputProps F) : ViewApi.View E F
Group {E F : Type} (children : List (ViewApi.View E F)) : ViewApi.View E F
```

TextProps requires value:String; Button/Input use the actual frozen Core props. No semantic defaults were introduced. Four `_exact` theorems are rfl constructor equalities. Probe Card/Qualified.Card/TextField are ordinary props-taking typed functions, not descriptors or registry entries. Typing does not supply a behavioral component contract or child ownership.

`Lakeport.View.Syntax` uses Init macro_rules and Controls; it does not import Lean/Elab. The deliberately bounded grammar covers generic self-closing props-taking tags and nested Group with child tags, quoted strings and explicit splices. General nested custom children, keyed children and a final grammar are not implemented. `SIGNATURES.md` records the checked signatures and exact proposed Inputs/cell/pair/plan signatures separately. Inputs remains unimplemented and its proposed signatures are not claimed elaborated. Subsequent implementation must establish actual read/decode/product equations and left-to-right read correspondence, preserving the explicit read/pure-render boundary; no State sidecar, implicit reads or callback retention is added here.

## Frozen expansion and lexical evidence

`preregister-attempt1.json` and subsequent revision manifests preserve the literal expected terms, complete source bytes and authored negative expression/start sites before corresponding runs. `Probe.lean` contains eleven independently handwritten rfl equations: Text, Button, Input, custom and qualified components, TextField prefix, nested Group, empty Group, adjacent application, ordinary `<` comparison and a braced expression. The isolated sample compiles without diagnostics.

`LegacyProbe.lean` adds actual Core.Syntax; `ConsumerProbe.lean` instead imports the existing compiled ViewApi consumer, whose real source imports Core.Syntax. Both compact variants fail. The primary failures are Button/Input named props being parsed under legacy `props=` expectations, TextField being consumed through the legacy `<Text` prefix, and nested/empty Group encountering the compound legacy Group tokens. Their exact full diagnostics are retained. Secondary rfl errors arise from those preceding malformed definitions and are not independent semantic counterexamples.

At the parent's request, `lexical-control-preregister.json` freezes whitespace-only variants with `< TextField title = {...} />` and `< Group > ... </ Group >`. Both direct legacy and actual-consumer spaced variants pass the same eleven equations. This measures global compound-token behavior; it does not select required whitespace, a keyword, a separate category or a `view%` remedy. Original compact fixtures remain intact. No legacy source/token edit was made.

Seven negative fixtures reject missing enabled, duplicate label, unknown bogus, wrong event, wrong field, mismatched closing tag and raw unquoted text. These are parser/type/field diagnostics, not executable semantic mutant kills. Key uniqueness/default tactics and dynamic checked children are next-stage obligations, not covered by these seven fixtures.

## Real Lean LSP evidence

The pinned installed Lean4.35 server ran locally under the global lock with `-j1`. `lsp/raw.json` retains626 JSON-RPC request/response/notification messages, actual didOpen text, eight hover/definition responses and published diagnostics for eight documents. The final server shuts down with exit0.

The Text tag hovers as Controls.Text and defines at Controls.lean's Text declaration; the value attribute hovers as `value : String` and defines at the actual TextProps.value source name; Event.press and the custom Card tag likewise identify their actual declarations. The attribute result is established by its target file/name range, not by claiming the hover contains the qualified name TextProps.value. `lsp/checked.json` checks all eight actual results and all seven nonempty negative messages with exact source ranges.

Initial preregistration froze negative expression bytes and starting source locations, not every diagnostic endpoint. Closeout computes the intended token or whole-expression range independently from those frozen source bytes and checks the observed range; it does not claim a preregistered exact endpoint oracle. The final ranges select the second label, bogus, Field.name, Event.press, closing Input, unquoted, or the whole missing-enabled expression, respectively. The parent separately verified the raw didOpen text, eight response rows and seven authored ranges without rerunning the server; see `experiments/view-authoring-parent/observations.json`.

## Generated C and actual object boundary

Final C generation uses explicit module roots and isolated `/dev/shm/lakeport-view-probe-k1urnn8t` outputs. Three native objects were freshly compiled with the pinned stock leanc/clang, `-O2 -DNDEBUG -DLEAN_EXPORTING`, one command at a time under `/dev/shm/lakeport-pure-compile.lock`. Exact invocations, compiler expansion, header dependency lists, nm, readelf sections and relocations are retained. No native executable was linked and no Wasm/browser, section-GC or runtime performance claim follows.

| Module | Fresh object bytes | Generated initializer calls |
|---|---:|---|
| Controls | 4,672 | Init twice; Lakeport.Core.View |
| Syntax | 88,704 | Init three times; Lakeport.View.Controls |
| Probe | 13,056 | Init twice; Lakeport.View.Syntax |

Repeated Init calls are actual compiler-emitted import edges, including implicit/meta imports; they are not deduplicated in the evidence. Syntax's initializer initializes parser-category constants. The generated Syntax C has eighteen unique macroRules-containing function definitions, and the actual object has the same eighteen defined T symbols. A first declaration-inclusive scan counted36 textual prototype/definition occurrences; that raw list is retained separately and the36-unique-helper claim is withdrawn. `inventory-final.json`, nm and relocation outputs establish the corrected distinction. The sample's initializer relocation to Syntax means source Init-only imports cannot establish the architecture's runtime elaborator-exclusion gate. Helper presence is also not a proof of actual runtime invocation of every helper. Production frontend imports remain blocked pending separation disposition.

A separate Lean-importing tooling helper reads target headers with loadExts=false, private visibility and trustLevel0: Probe has657 modules (653 Init plus Core.View, Controls, Syntax and Probe); actual legacy ViewApi has656 (653 Init plus Core.View, Core.Syntax and ViewApi). Their union resolves2618 visible olean/private/server/IR parts. This is structural imported-header evidence with no registered target initializers run, not a sandbox, safe-ingestion result, kernel replay or universal execution-closure proof. Exact target artifacts, source imports and generated initializer/object evidence are recorded separately. Tooling's Lean import is not attributed to the semantic target closure.

`provenance.json` binds actual preprocessor dependencies, executables, ldd-resolved libraries, governing source and accepted source provenance. `target-artifacts.json` binds the target artifact union. Existing accepted local oleans were copied byte-for-byte for Core.View/Core.Syntax/ViewApi; no stock or upstream module was rebuilt. All Lean invocations, including the server/helper/audit, use the global lock and `-j1`. C preprocessing/compilation is likewise locked and serial. Capacity was approximately27GiB shared-memory space,32GiB disk and20GiB available RAM. No downloads, device/browser or host access occurred.

## Axioms, failed attempts and preserved artifacts

The literal named audit contains fifteen equalities: four Controls and eleven Probe subjects. Fourteen have empty transitive axiom sets. `ViewAuthoringProbe.once_exact` uses propext through the String-append definitions despite its rfl proof. The preregistered all-empty hypothesis is explicitly falsified and retained in `audit-observed.json`; it was not silently rewritten into a passing expectation. All observed subjects lie within the permitted P/C/Q policy (fourteen empty, one P). No semantic definition/theorem was changed to remove that dependency, and no sorry, project axiom, unsafe, partial, implemented_by or native_decide was added to semantic proofs. Init macro execution/compiler trust remains separate from those proof audits.

Preserved attempts include two macro quotation/category setup failures, the sample's reserved `prefix` identifier fixed to prefixTag, initial incorrect C module roots fixed through command roots, the first LSP collector taking early empty diagnostics plus shutdown EOF timeout, and a header-tool PATH failure corrected by pinning the toolchain bin directory. No failing compact compatibility result was repaired. `failed-attempt*` and `failed-inventory-tool` retain source/tool/output evidence; final successful artifacts are distinct. These are setup/tooling failures, not semantic mutant kills.

`probe-artifacts.tar` retains the exact current three objects, generated C and local oleans/import copies:2,846,720 bytes, SHA256 `cbe19842d1241bb1d78e375433701a11377842efbd6eb0145a47ab224cac8f03`. The source-bound receipt and read-only verifier bind retained evidence, current source, tools and resolved dependency parts. No production marker is replaced.

## Parent stopping point

Stop here for grammar and runtime-separation disposition. No full frontend, counter/form/keyed/routed ViewPlan consumers, new decoder API, context discovery or runtime deployment was implemented. Existing discovery supports exact-name/forward closure queries; the parent's separate measured report does not establish component-shape or general reverse-mention discovery. Stable source/declaration names are preserved for later M7 work. Full layout/styles/accessibility, owned slots, behavioral contracts, context usability and cold independent authoring remain open. The measured lexical obstruction and emitted initialization dependency require resolution before widening; neither is concealed by the passing isolated equations or IDE fixtures.
