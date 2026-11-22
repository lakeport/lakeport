# Typed view authoring: additive implementation handoff

Status: parent design disposition, not implementation or runtime acceptance.
Consumes the source inspection in `experiments/view-authoring-inventory` and
Fable counsel returned on this turn (task e8c22ff2-81cb-45b4-9d78-3eb0d3537d99).
Core, App, Signals, context tooling and all accepted runtime bytes stay frozen.

## Adopted boundary

Implement serially in a new `packages/lakeport-view` package, examples under
`examples/view-authoring`, and evidence under `experiments/view-authoring`.
Sol owns these paths and report 77; parent owns this handoff. No other package,
accepted checker, receipt or artifact may be edited. All Lean invocations use
`/dev/shm/lakeport-pure-compile.lock`, `-j1`, pinned stock Lean 4.35 and isolated
outputs. No agents, broad stock rebuild, downloads or device/browser work.

The semantic units are `Lakeport.View.Controls`, `Lakeport.View.Syntax` and
`Lakeport.Authoring.Inputs`. Controls imports Core.View only. Syntax is separate
and initially uses Init macro facilities, without Lean/Elab imports. Inputs
imports the existing App.ViewPlan. Module names are proposed; report any actual
namespace/type collision before freezing an interface.

Components are ordinary typed Lean functions taking a props structure and,
where appropriate, an explicit child or list of children. Built-ins lower to
the frozen constructors. No runtime component registry or authored descriptor
is introduced. Function typing establishes props/result compatibility, not a
complete behavioral component contract. Lifecycle-owned slots, invariants,
commands, compatibility and their discoverable evidence remain required later.
Nested content does not acquire a child owner or state merely by being nested.

Read authoring remains explicit: `Inputs s α` packages a fixed DataCode, actual
`Canonical s → ReadM ds (Val ds code)` and typed decode to α. A cell and a
left-to-right pair combinator feed an ordinary ViewPlan. Its pure render gets
only decoded inputs. No new implicit reads, sidecar State argument, retained
callback or ReadM-of-View prepare path. This API boundary does not prove that
arbitrary user-written Lean functions cannot capture other values. Retention
exclusion stays with the concrete App Term representation and audits.

## Decisions on the counsel's open choices

1. Test coexistence with the actual legacy Syntax import first, including its
   compound tokens, qualified custom tags and prefix names such as TextField.
   Do not edit legacy tokens or evade the real consumer import chain. If bare
   tags cannot coexist robustly, report exact lexer/parser evidence before
   selecting an entry keyword or a separate syntax category. A `view%` prefix
   alone is not assumed to fix globally registered compound tokens.
2. Compile-time helper presence must be inventoried. An object containing a
   macro helper is not evidence that it is dead or excluded at runtime. Probe
   source imports, generated initializer calls and emitted objects separately;
   do not claim architecture's elaborator-exclusion gate from an Init import
   count alone. Stop before any production app imports this frontend if that
   separation is unresolved. No new Lean.Elab dependency is authorized.
3. Literal keyed children may use kernel-checked `decide` and its ordinary
   diagnostic. Dynamic checked children require explicit uniqueness evidence;
   unchecked children use the visibly named KeyedUnchecked path and actual
   checkView rejection. No fallback, deduplication or source-position identity.
   Every identity remains the full authored owner/lifetime/key. Test the actual
   tactic/default mechanism rather than assuming the schematic signature works.
4. No new prop defaults at this checkpoint. Missing semantic props must fail.
5. Primitive typed decoders may be additive total projections only when their
   concrete WT elimination and exactness proofs compile; otherwise keep them
   per-example with explicit Except. Do not add a law-field mock to bypass this.
6. Component discovery remains a separate M7 integration obligation. Do not
   claim existing type-shape or reverse-mention queries without inspecting and
   exercising them. Preserve source names and exact elaborated declarations so
   subsequent discovery can derive evidence without runtime metadata authority.
7. Bare tags are the intended initial surface, subject to the coexistence and
   precedence probe. Attribute expressions occur once in expansion, custom
   identifiers resolve at use site, macro-generated framework references are
   hygienic. No raw free text: child tags, quoted strings and explicit splices.

## First stop: compatibility and tooling probe

Before implementing the full frontend, freeze small literal expected expansions
and source locations. Compile both isolated and actual legacy-import variants:
self-closing and nested tags, props structures, custom/qualified component,
TextField prefix, function application adjacent to tags, ordinary `<` comparison,
empty group, braces/strings and mismatched nesting. Use hand-written constructor
terms with `rfl`, not expected results produced by the macro under test.

Run the installed Lean server protocol locally and retain raw hover/definition
requests and responses for tag, attribute name and expression, plus diagnostic
ranges for missing/duplicate/unknown props and wrong event/field. Check actual
responses; a completed request or a compiled expansion is not a passing IDE
fixture. Record unsupported/failed cases explicitly. No extra server download.

Generate C and a bounded object probe for a frontend-using sample. Bind exact
source, imports, toolchain, commands, initializer references and object outputs.
No Wasm/browser or link-GC claim follows. Do not rebuild stock libraries merely
to acquire this evidence. Report concrete signatures and probe outcomes to the
parent before widening or freezing the grammar.

## Next serial implementation after probe disposition

Counter, form, dynamic keyed rows and a routed custom component must use real
ViewPlan reads. Controls have definitional constructor equalities. Inputs.plan
has exact readInputs/render equations; pair has the actual left-to-right read
program correspondence, with no duplicated reads hidden by syntax. Consumer
tree equality and productive prepareView witnesses reuse the existing concrete
soundness boundary. Static key conflicts, missing dynamic uniqueness, key in
the wrong context, mixed keyed/unkeyed content, malformed tags, wrong event or
field, ReadM-as-view and non-View component each need a diagnostic fixture.

Receipts must bind exact source/dependency artifacts, retained outputs and
literal required theorem names/axiom sets. P/C/Q only; no sorry, project axioms,
unsafe, partial, implemented_by or native_decide in semantic proofs. Macro
compiler/runtime trust is separately inventoried. Negative setup/type errors
are not executable semantic mutant kills. An independent cold authoring task
is preregistered only after this interface and evidence are stable.

Full M4 is not five tags: layout, styles, accessibility, owned slots, checked
behavioral component contracts and usable context discovery remain open.
All-platform adapters, services, persistent HMR and delivery tooling retain
their existing roadmap scope. This checkpoint advances authoring without
transferring proof receipts to compiler, editor or runtime behavior.
