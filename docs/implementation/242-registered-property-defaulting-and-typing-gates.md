# Registered-property defaulting and typing gates

Status: 2026-11-17. Registered defaulting correction following
[241](241-computed-custom-property-dependencies.md). Full registered typing and
canonicalization remain a **failed** gate, not a completed feature.

Universal (`"*"`-syntax) registered properties compute like unregistered token
streams. Failed substitution or a cycle produces guaranteed-invalid even when
the registration has an initial value; a consuming `var()` may then use its own
fallback. The previous implementation incorrectly restored the registered
initial value. Explicit initial/unset still follow their normal defaulting rules.
Valid empty universal values remain present and do not trigger fallback.

For typed registrations, failed substitution/cycles default as unset: use the
parent's value for inherited properties and the registered initial value for
non-inherited properties. Empty typed token streams are invalid. An inherited
guaranteed-invalid universal value remains invalid through implicit inheritance
and explicit inherit; initial seeding must not resurrect it. The implementation
handles decoded LPCS syntax and the supplemental reader's quoted syntax equally.

This follows the [Properties and Values API draft](https://drafts.css-houdini.org/css-properties-values-api/#calculation-of-computed-values)
and actual browser observations. In particular, the browser keeps registered
`currentColor` as a keyword for later use: this module does not incorrectly freeze
it to the parent's foreground color.

## Exact source and passing evidence

Frozen source:
`/home/ubuntu/.cache/lakeport/tasks/css-registration-types/defaulting-candidate-v1/source`.
Receipt: `defaulting-candidate-v1/seal-receipt.json`, SHA-256
`e59cb7b17ed8597dff54d9c244836c138af2bca86498429abefb36a307fc5580`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `38581dd161880ace84847249fd09fa3970ae4aa9c779a8682f339acfcfdd9721` |
| unchanged public header | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |

Only C advanced live, by checked atomic replacement at14:40:22 UTC. Public
checked signatures, LPCS, shared CLI, Core, layout, frame and host source were not
changed by this module.

- Defaulting fixture:84 subjects,674 assertions pass; identical expectations
  have32 failures on the241 source. The browser fixture includes both valid
  parents and parents with guaranteed-invalid values.
- Allocation audit:84 families,3462 fault positions and3718 assertions pass
  with ASan/UBSan, leaks and stack-use-after-return checks. Destinations and deep
  parent graphs remain unchanged on refusal, candidates are freed and reentrant
  diagnostics remain isolated.
- Durable runner: `linux/tests/run_css_registration_defaulting_test.sh`. It
  builds the focused and allocation tests from copied current source. Actual
  compiler input is `tests/fixtures/css-registrations/defaulting.css`; pinned
  Chrome156/DPR2 vectors and provenance are in
  `linux/tests/fixtures/css-registrations/defaulting-chromium.{tsv,json}`.
  After adding a parent-selector alias used by the allocation harness, the exact
  revised CSS was rerun in the browser: all84 rows were byte-identical. Owned
  browser tabs were closed.
- All19 ordinary and seven resource suites pass, along with377/577 font
  semantic tests and1703 font allocation assertions. Source-bound further tests
  pass55 focused/1794 generated dependency checks,131 easing,297 absolute lengths
  and272 font matrix assertions. Native runs pass492 real-Tailwind font metadata
  comparisons against the prior pinned browser captures. These latter graph/font
  comparisons do not claim fresh browser executions.
- Strict GCC/Clang and both NDK28.2.13676358/API24 arm64/x86-64 object builds
  pass. Production owning-frame lifetime, eight-property transitions, FLIP,
  atomic refusal and paint facts pass plain and sanitized:
  `frame-boundary/run-20261117T143245-283217/`.

These results retain their full source manifests. The parent's subsequent
generic-only Core/Host interface consolidation deletes retired control/group
wire operations. Those newer sources need new bound tests after fixture
migration; old enums must not be restored to transfer these earlier passes.

## Full typing inventory: failed gate

The separate `tests/fixtures/css-registrations/typing.css` fixture has20
registrations and87 subjects. It covers primitive types, lists, alternatives,
invalid values, integer rounding, canonical units, inheritance and consuming
properties. The actual compiler retains88 rules with no compiler warnings.
`linux/tests/run_css_registration_types_test.sh` evaluates this inventory; it is
an intentionally failing conformance gate on the current source.

| Observed assertions |241 baseline failures|Current failures|
|---|---:|---:|
| Exact computed token serialization |59|57|
| Width consumer |14|7|
| Margin consumer |3|3|
| Quantized background consumer |2|2|
| Font-family consumer |1|1|
| Total, of697 assertions |79|70|

Token differences include formatting-equivalent spellings as well as missing
typed computation; they are not all rendering failures. Consumer differences
remain verified failures. They include invalid typed values not defaulting,
integer rounding, inherited registered em lengths being recomputed against the
child's font, and a registered color remaining an identifier when substituted
into font-family. Structured evidence:
`css-registration-types/typing-inventory-comparison.json`.

This inventory is distinct from the original81-diagnostic Tailwind fixture.
Neither tally replaces a retained-rule, complete utility or all-platform paint
inventory. Full registration grammar/canonicalization, other CSS consumers,
Windows rendering failures, Android physical UI unknown and deferred Apple
adoption remain open. No new full-CLI or all-target rendering pass is claimed.

## Task-only typing candidate checkpoint

The subsequent `css-registration-grammar` task has not advanced live source.
Its v5 candidate passes the current generic-only fixture helpers:19 ordinary,
seven resource and three font suites. Its corrected exhaustive typing allocation
audit passes22,821 assertions over22,557 injected failures across87 subjects,
with ASan/UBSan, leak and stack-use-after-return checks. The original eight
percentage-comparison harness failures remain preserved; v2 resolves percentage
lengths in the fixture's known200px box. Receipt:
`css-registration-grammar/typing-allocation-v2-receipt.json`.

Task-only v6 C is
`a24400960dcac1f2d766633e084ce19b253815808799a9bcc07d0c14e3afac24`.
It matches four isolated browser root-font/registered-em/rem/cycle probes and
passes655 root resource assertions at634 fault positions, plus strict GCC and
Clang. The87-subject typing fixture has696/697 passing assertions with no
consumer failures. The retained failure is an exact `color-mix` computed-token
difference; matching quantized color in that fixture does not erase the failure.

Two additional probes remain failed conformance gates. The current IR merges
`html` and `body`, so it cannot reproduce separate root/body font cascades.
Animation fill can change font-size after registered em values were computed;
v6 emits an explicit keyframe-linked unsupported-lowering diagnostic for this
case but does not yet recompute the dependency graph. The reader-first selector
identity proposal is not an implemented format change. Descriptor admission,
computationally independent initial values and last-valid duplicate registrations
also remain unfinished. See the task's `CURRENT.md`, `CONTRACT.md` and
`candidate-v6/working-receipt.json` for exact source and evidence.

V6 independently repeats all29 current regression/font suites,22,821 typing
allocation assertions and39 primitive assertions successfully. Its working
receipt binds those new runs; the v5 results are not transferred. No new public
header, checked signature, LPCS encoding, shared CLI, Core/Host operation,
layout/frame or target adapter was installed by this checkpoint. Candidate
owning-frame, NDK, app and all-target verification remain unpassed.

The later task-only descriptor extension, new source-bound checks and remaining
gates are recorded in [243](243-ordered-registration-descriptors-candidate.md).
Its results do not change the live source identified above.
