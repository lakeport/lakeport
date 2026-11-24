# Select and typed-input handoff projection

The frontend candidate now detects uncommitted select state and browser-normalized
typed input without changing application decisions. The previous checkbox/file
candidate is preserved in the [initial review](web-nontext-input-handoff-review.md).
This work is trusted DOM-adapter code; it is not a Lean semantic fallback or a
kernel proof about browser behavior.

## Executed physical policy

Select value is insufficient for multiple selection: the first selected option
can remain unchanged while additional selections change. The renderer therefore
maintains detached select, option and optgroup projections. They receive the same
canonical property writes, placements, removals and final select-value flushes.
They receive no user input, copy no live selectedness and install no event
listeners. The handoff predicate compares value, option order/identity, each
selected flag and each option value. Foreign options and unacknowledged changes
refuse handoff. Empty commits and acknowledgements of one changed option cannot
acknowledge another changed option.

The projection preserves the existing renderer policy rather than introducing
an alternative meaning for the scalar select value. Native browser normalization
remains trusted. A real-browser control found that a canonical value write after
a user cleared a multiple-select must also execute on the projection, even if
its previous first value already matches. That intermediate false refusal was
reproduced, fixed and retained separately from the final passing result.

For ordinary inputs and textareas, a raw-string difference triggers a detached
clone with the committed value assigned to it. This invokes native value
sanitization without writing to the live control or changing its selection.
The [HTML input value rules](https://html.spec.whatwg.org/multipage/input.html#dom-input-value)
define that sanitization; cloning propagates physical state, so the clone's value
is explicitly overwritten before comparison. `validity.badInput` independently
refuses handoff when the browser retains an incomplete user edit that its public
value cannot represent. Other validation errors do not imply uncommitted input.
See the [constraint-validation rules](https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#dom-validitystate-badinput).

The detached tree is limited to select controls, options and optgroups. The
contract declares select children as options or optgroups. Unknown/foreign
physical option structure does not silently pass. This adds control-projection
work; no memory, latency or asymptotic improvement is claimed.

## Verification and exact bindings

Candidate `dom-renderer.mjs` SHA-256:
`3473c2c9db897a4dd951aadfc805b60a92a5e12a326b89c6827e12cdb035bac3`.

- Thirteen direct DTO/SSG tests pass. Seven fail against prior candidate runtime
  `407f6c22...`. These cover partial acknowledgements, unchanged select commits,
  option movement/removal/recreation, foreign options, a controlled sanitizer
  double, bad-input refusal and existing checkbox/file/text behavior.
- The selected Node run passes 42 tests with zero failures/skips. It includes
  actual retained C/Wasm packet admission for select/option updates and the
  prior text-preserve/IME supersession tests. This C fixture remains a borrowed
  component, not a new framework compilation.
- Fourteen native Chrome 156 direct-DOM cases pass through the shared T3 preview.
  They exercise checkbox activation, radio-group unchecking, a native FileList
  assigned via DataTransfer, number/date/range/email/textarea sanitization,
  partial multiple-selection acknowledgements, forced canonical value writes,
  missing single-select values, selected-option reorder/removal, cross-select
  optgroup movement and foreign selected options.
- A separate browser keyboard-automation control presses `-` in a number input:
  public value remains empty, native `badInput` is true and handoff refuses, even
  after an empty commit. Backspace clears badInput and permits handoff. This is
  browser automation, not a physical OS keyboard/IME test.

The reusable native fixture is
`packages/lakeport-cli/tests/nontext_input_handoff_browser_fixture.mjs`.
Raw controls/logs are retained under
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/`:
`select-input-projection-control.json`, `select-input-projection-before.log`,
`select-input-projection-node-final.log` and
`select-input-projection-native-browser.json`. The native-browser receipt SHA-256
is `488a4920b84fadbf9759c57f37aa35e145fcbba84f63b658f1a82d45b43185a5`.
It includes the intermediate failing control, final cases, keyboard observations
and exact source hashes. The owned preview tab was closed and bounded allowlist
loopback server stopped; no other tabs, devices or historical artifacts changed.

## Remaining acceptance

These are direct semantic DTO tests and browser-native policy checks. Fresh
compiled-Lean HMR scenarios, accepted/ignored application decisions across full
code replacement, new CLI/runtime-asset receipt capture, Firefox/WebKit,
physical IME, screen-reader usability and performance measurements remain open.
Historical `6bb71feb...` and `407f6c22...` receipts retain their original byte
identities. Neither the new source nor these component checks establish whole
framework acceptance or authorize promotion of the rejected initializer binary.
