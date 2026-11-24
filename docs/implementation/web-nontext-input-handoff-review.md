# Web non-text input handoff guard review

Source inspection of `DomRenderer.hasUnmigratedInputState` at runtime SHA-256
`6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19`
found that it checks composing/text values for content kind `input`, but neither
checkbox checked/indeterminate state nor `select` content. Its raw input-value
comparison also mismatches a normal checkbox with no authored submission value.
The HTML Standard gives checkbox/radio value the default/on mode and defines its
absent-value default as `on`. [HTML input APIs](https://html.spec.whatwg.org/multipage/input.html#dom-input-value),
[form submission rules](https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#constructing-the-entry-list).

Four controlled Node cases execute the actual guard with hand-constructed mirror
records and SSG elements. A changed checkbox checked flag, changed indeterminate
flag, and changed select value all return false when refusal is expected. A
checkbox with canonical empty value and physical value `on` returns true when
no uncommitted state is present. These reproduce predicate discrepancies; they
are **not** canonical C packet, compiled Lean or real-browser acceptance.

The retained control is
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/web-nontext-input-handoff-controls.json`.
At the initial review, no production runtime bytes changed. Historical browser receipts retain their
tested text/IME scenarios and do not close these newly identified cases.

The next focused frontend repair must compare each control's actual state fields
against the executed canonical physical policy, preserve the accepted
`valueWrite=[0]` text behavior, and cover checkbox/radio groups, indeterminate,
single/multiple select, file controls and browser-normalized typed values. A
scalar select value alone cannot establish unchanged multiple selection. Test
unreported and ignored edits as well as accepted commits, using canonical packets
and fresh compiled-Lean/browser fixtures before admitting the updated runtime.
Do not blanket-refuse otherwise valid controls or silently drop their live state.
The renderer compiler wave remains independent and was not polled or interrupted.

## Checkbox, radio and file candidate

The parent now implements the bounded checkbox/radio/file portion in the trusted
DOM adapter. Checkbox and radio checkedness are compared with committed semantic
properties; checkbox indeterminate state is checked independently. Submission
values use the renderer's default/on policy, including resetting a previously
authored nonempty value when it is cleared. Unreported submission-value changes
also block handoff. A file input refuses handoff while its FileList is nonempty
or its display filename is nonempty: a string in Lean state does not migrate
browser File objects. Composition remains a refusal condition for every input.

Six direct renderer/SSG tests cover productive defaults, explicit values,
checkbox/radio changes, indeterminate state, file lists, disabled controls,
empty/unrelated commits and accepted text preserve. Five of these groups fail
against the previous `6bb71feb...` runtime, while all six pass with the candidate.
A separate test in `elements_a11y.test.mjs` sends checkbox/radio/file properties
through the existing actual C/Wasm packet validator and then executes the DOM
guard. The complete selected Node run passes 34 tests, zero failures or skips,
including the prior text-preserve/IME supersession suite. The first broader
attempt had one missing standalone-fixture environment variable; that attempt is
retained and is not counted as a successful run.

Candidate `dom-renderer.mjs` SHA-256:
`407f6c220524ea835997d37d284fd0d37cdb4c9e292a82a202d50e46896d0ecc`.
Retained control and logs live under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/` as
`nontext-input-candidate-control.json`, `nontext-input-before.log`,
`nontext-input-candidate-node.log` and `nontext-input-candidate-node-final.log`.
The C fixture is borrowed read-only from the accepted renderer task; no C, Lean
or CLI compilation was performed in this follow-up.

This is a frontend source candidate with Node/SSG component evidence, not full
browser admission. Select/multiple-selection state and typed browser value
normalization remain unfixed. Actual radio-group side effects, File objects,
compiled-Lean state updates, browser HMR replacement and a fresh source-bound
CLI/runtime-asset receipt remain required. Historical browser receipts bind the
previous runtime bytes and must not be relabeled as evidence for this candidate.
The broader non-text handoff gate remains open.

The later [select and typed-input projection](web-select-input-handoff-projection.md)
implements the remaining frontend guard checks and passes 42 selected Node/C
packet tests, 14 native Chrome DTO cases and a native-browser badInput keyboard
control. Fresh compiled-Lean HMR, current CLI receipt and cross-browser acceptance
remain open; the historical candidate hashes above are unchanged.
