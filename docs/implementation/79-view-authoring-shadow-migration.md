# M4 shadow migration and phase-separation experiment

Design authorization following the measured failures in report77 and Fable
counsel task 4c7686f1-49e4-4f42-ac27-17cb5f079926. No production migration,
grammar freeze or runtime-exclusion acceptance is implied.

## Scope and preservation

Existing Sol proceeds serially, owning only a new
`experiments/view-authoring-migration/` tree and report80. Preserve report77's
sources, receipt and outputs before starting. All source changes, including
Core.Syntax and the new Controls/Syntax revision, occur in shadow copies.
No accepted package, example, checker, receipt or archive is edited. Handoff76's
no-legacy-edit rule remains in force for the real tree; a shadow-only five-line
`syntax` to `scoped syntax` delta is authorized here.

Use pinned Lean4.35, isolated output roots, the shared pure compile lock and
`-j1`. No extra agents/reviewer, stock library rebuild, package download,
browser/device run, global tool change or runtime facade substitution. Bind
reused stock artifacts and tools, and record capacity/build scope before work.

## Lexical hypothesis to test

Keep the original namespace ViewApi and scope its five legacy syntax
declarations. Rebuild the unchanged legacy ViewApi and App sources and their
actual transitive local imports in the shadow. Test the unchanged WrongEvent
diagnostic against its existing source location. Then compile new compact tags
through the real reactive-app schema with selective `open ViewApi (View …)`;
no replacement schema merely to remove the problematic import.

Use generic paired tags rather than reserving Group as a token. The proposed
uniform component form is a props record and then a children list; Group gets
an explicit empty GroupProps. Closing-name mismatch must identify the closing
tag location. Try `noWs` after opening `<` and closing `</`, preserving existing
Lean expression behavior wherever possible. All these are probe hypotheses,
not accepted final signatures.

Signature clarification before the probe freeze: Text/Button/Input remain
props-only functions. Containers (Group and custom containers) take props then
children. Self-closing syntax applies only props; paired syntax applies props
and the explicit children list, under an expected View type. Paired primitive
controls, even with empty children, therefore fail ordinary typing. No ignored
children parameter or tag-name whitelist is allowed. A self-closing Group has
no implicit empty-list default. Test custom container success, paired primitive
rejection, props-only custom rejection and non-View result rejection.

Freeze expected constructor terms before evaluation. Cover compact Text,
Button, Input, nested/empty/custom/qualified containers, prefix names Texture,
TextField, ButtonRow, InputRow, KeyedList, and attributes value/props/children/
unique. Include bare `Group {} [...]`, use-site local component resolution and
once-only attribute expansion. Repeat the existing eleven equalities and the
seven negatives with meaningful expected diagnostics.

Comparison compatibility must use independently type-correct Lean controls,
including spaced and unspaced relational applications. Establish their validity
without the frontend first. Do not decree `a <f x = y` an expected failure solely
because the proposed parser consumes it. If a valid Lean comparison breaks,
record an unresolved grammar conflict rather than a passing negative test or
permanent product limitation. Test escaped Lean keyword attribute identifiers
as well as the expected failure for an unescaped keyword.

Wholesale `open ViewApi` is a deliberate contamination control: it should
reproduce the legacy token activation. Selective-open success and wholesale-open
failure must be explained as namespace behavior, not advertised as transparent
coexistence. Test namespace reopening and downstream imports too. A public API
whose normal use unexpectedly activates legacy tokens remains provisional.

Include one actual-schema ViewPlan render authored through tags and a separate
handwritten-constructor equality. Do not implement a new Inputs interpreter or
retain any callback. LSP records must include compact opening/closing names,
attribute names/expressions and mismatched closing-tag diagnostics.

## Runtime boundaries: measure separately, weaken neither

Report separate facts: presence of Lean/Elab-package code; presence of Std;
presence and initialization of syntax-specific parser descriptors/helpers;
actual entry initializer; symbols retained by a real link. No ordinal assurance
tiers or aggregate 'runtime safe' label. A no-Lean import result is not the full
roadmap guarantee that compile-time authoring dependencies are absent.

The frozen real schema currently inherits Signals' Std import. Do not narrow it
here or pretend an Init-only tiny frontend link certifies the schema closure.
Generate and compare affected local C against exact accepted inputs, recording
every executable difference. Do not predict that scoped syntax is C-identical.

For the tiny compact frontend sample, link and execute an actual native main
using only coherent installed/accepted runtime and stock archives; inspect the
link map/symbols and startup. Keep this separate from the real-schema compile
and import inventory. If scope or existing archives are insufficient, report
the concrete missing boundary before expanding the build. No GC effectiveness
claim without observed discarded sections.

In a separate sandbox with no Lakeport imports, probe three small `module`
files (Controls, Syntax, App) using public and meta import variants. Measure
which exports, syntax and equations remain accessible, generated runtime/meta/
combined initializers, actual main's call, object/link helper retention, startup
and relevant LSP behavior. Also test the proposed inability to import a frozen
non-module Core.View from a module file. A failed import is useful evidence,
not permission to convert the project. No same-named replacement object.

## Exit

Retain source/dependency/tool hashes, all commands/logs/failures, C diffs,
oleans/objects/executables, literal audits and editor protocol transcripts.
Use exact required theorem names and observed permitted axiom closures; preserve
any falsified preregistered hypothesis. Diagnostic/proof setup failures are not
semantic mutant kills. Reused compiler/library artifacts remain trusted.

Stop with concrete lexical and phase-separation outcomes before real edits or
full frontend expansion. A production syntax/import migration requires its own
affected-closure reacceptance: Core, actual consumers, App and downstream native/
Wasm evidence. An all-module conversion, if necessary, needs a subsequent plan;
this experiment cannot silently adopt it. Full contracts, owned slots, styles,
layout, accessibility, context discovery and platform delivery stay in scope.
