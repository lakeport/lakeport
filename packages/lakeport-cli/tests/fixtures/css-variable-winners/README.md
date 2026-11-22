# CSS variable winner reference

These 52 independent controls cover missing/cyclic variables, invalid values after
substitution, literal invalid-value admission, nested/empty/cycle fallbacks,
ASCII case-insensitive `var()` function names and case-sensitive custom-property
names, quoted `var(...)` text, inherited values, shorthand/longhand ordering,
`!important`, and normal/important layer precedence.

`cases.css` is the authoritative source. Load it as a stylesheet; do not apply
`cases.json` declarations as inline styles (that changes layer priority).
The two `layer-*` controls are defined in the named layers at the end of CSS;
their JSON declaration strings describe the seed declaration, not their complete
multi-rule cascade. All other case declaration strings correspond directly to
their class rule. `expectedNative` is independently specified and was checked
against actual browser output before implementation changes. It must not be
regenerated from the native evaluator.

The parent is a div with width320px, font-size20px, font-weight600,
line-height30px and color#123456. Each child is a div with one case class.
No fallback uses a valid-but-native-unsupported function or unit as an invalid
control. Literal `not-a-length`, `not-a-number`, `not-a-size`, `not-a-color` and
`potato` deliberately do not match the relevant property grammar.

`capture.js` exports `captureVariableWinners()`; serve these three files with an
HTML page that loads cases.css and capture.js. The managed T3 preview capture is
preserved under `/home/ubuntu/.cache/lakeport/tasks/css-variable-winners/frontend/`:

- `browser-reference.json`: Chrome156 Linux, DPR2, viewport1280×800, sRGB gamut,
  no P3, 52rows. SHA256
  `c8fa6c4649c774b9cec06085cac07d715e92388925b350f7326391a87b847ac1`.
- `browser-expectation-check.json`: all52 manually specified target assertions
  agree with actual CSSOM resolved values.
- `cases.lpcss`/`cases.ir.json`: immutable compiler5363f7d42f67,55rules,
  4461bytes, zero compiler diagnostics.
- `baseline.tap`/`baseline-result.json`: pre-change evaluator91d083aaf74b...,53checks
  including parent positive control;25failures, exit1, no stderr/sanitizer errors.
- `receipt.json`: exact sources, compiler/input/browser/test hashes and commands.

Browser `getComputedStyle` reports used width320px for the AUTO width controls.
The C test asserts `LP_LEN_AUTO`; it does not compare a native used layout width
with320px. Fixed lengths compare native length values with CSSOM px. Color is an
exact sRGB8 control; content compares native unquoted text with the JSON-decoded
CSSOM string. Border widths assert used zero when style is none. No font-family
matching, text measurement, painter, pixel, clock, layout or cross-target parity
is established. The font-size shorthand controls check inheritance/order, not
full ordinary font shorthand expansion.

Build `packages/lakeport-desktop/linux/tests/variable_winner_test.c` with the
shared CSS evaluator/helpers and `-I packages/lakeport-desktop/linux`; pass the
actual compiled cases.lpcss path. Baseline compilation used a copied prior DTO
closure from tasks/css-gradient-work/source plus the frozen then-current evaluator,
ASan/UBSan and-Werror. No active schema3 decoder was needed. Exact reproducible
commands are in the task receipt; preserve baseline failures rather than weakening
assertions. The browser tab was closed and the owned reference server stopped.

Normative reference: [CSS Variables1 §3.1](https://www.w3.org/TR/css-variables-1/#invalid-variables)
requires an invalid-at-computed-value winning declaration to take unset behavior;
it must not restore a lower declaration. Literal invalid declarations instead
lose at syntax/admission time, allowing an earlier valid declaration to win.
