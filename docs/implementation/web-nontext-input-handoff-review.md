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
No production runtime bytes changed. Historical browser receipts retain their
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
