# Variable substitution token boundaries

These 43 independent browser-backed cases exercise token preservation through
`var()` substitution. `cases.css` is the authoritative stylesheet;
`cases.json` fixes intended native assertions and separate categories.
They must not be regenerated from evaluator output.

The fixture covers adjacent variables and literal suffix/prefix joins, number
plus identifier/percent, identifier pairs, hash fragments, exponent joins,
delimiter plus number, identifier followed by `(`, empty variables, nested
chains/fallbacks, mixed-case function names, quoted text, and limited UTF8/escaped
identifier probes. It includes positive complete dimension/percentage values,
signed numbers, valid calc math, spacing math, a gradient and a shadow.

CSS variable replacement preserves token identity; it is not string macro
concatenation. A serializer may insert `/**/` where required to prevent retokenizing
two tokens into one. Normative references:
[CSS Syntax3 serialization](https://www.w3.org/TR/css-syntax-3/#serialization) and
[CSS Variables1](https://www.w3.org/TR/css-variables-1/#substitute-a-var).
Successful barrier insertion does not imply that the native value parser correctly
interprets comments or every original token. The three `math-*` invalid controls
are explicitly `math-whitespace-inventory`; accepting missing whitespace around
binary plus/minus is a separate value-grammar gap, not proof of a join bug.

## Frozen reference and baseline

The pre-change managed T3 preview browser capture is
`/home/ubuntu/.cache/lakeport/tasks/css-variable-tokens/frontend/browser-reference.json`:
Chrome156/Linux, DPR2, viewport1280×800, sRGB true/P3false. All43 independently
specified expectations agree with browser CSSOM values. SHA256:
`fd4f67ef9ce435a23b2ead833ad3956a42ace44c3b2be7cffed3e6563b9ea2c6`.
The browser tab was closed and owned server18744 stopped.

The frozen CSS SHA256 is
`b3d59ba6c176ae49699f4feda6414599d8828bc13c2ad57f9734ab4ef07fee2c`.
Immutable Lean compiler5363f7d42f67 produced45rules,4278bytes and zero warnings.
Actual LPCS and JSON are in the task directory. The C baseline uses immutable
`421b07d7042b2b1665ee0361d3874d045c73cce32a0bd066e49f971e160a08c7`
from tasks/css-variable-winners/parent/final-source and its prior DTO closure.
No active schema3 decoder or production implementation was edited or needed.

`packages/lakeport-desktop/linux/tests/variable_token_test.c` loads this actual
LPCS. Baseline ASan/UBSan and-Werror compilation succeeds. The baseline has
**44checks,23failures,exit1**, with empty stderr and no sanitizer errors:
20 token-boundary cases and3 separately inventoried math-whitespace cases.
Full original results are `baseline.tap` and `baseline-result.json`; preserve them.
All positive controls pass, including complete dimensions/percentages, signed
math, quoted content, spacing calc, gradient presence and shadow count.
Exact commands, hashes and closure are in task `receipt.json`.

Build the C test with the shared CSS evaluator/helpers and
`-I packages/lakeport-desktop/linux`; pass the compiled cases.lpcss path. The
browser capture function `captureVariableTokens()` requires a page loading
cases.css and capture.js and serving cases.json from the same directory.

## Assertion scope

The browser reports used width320px for AUTO inside the fixed320px parent. The C
test asserts `LP_LEN_AUTO`; it does not claim native used-width layout equality.
Percentage50 is asserted as a native percentage, while CSSOM reports160px here.
Fixed lengths compare native numeric lengths with browser CSSOM pixels. Root
font-size16px fixes the `.25rem*4` spacing control at16px; the parent font is20px.

Color controls use simple sRGB8 values; gradient asserts presence only, and the
shadow asserts one parsed shadow. Neither tests sampling, glyphs or pixels.
Content assertions decode quoted CSSOM string components and compare their
concatenated native text. No painter, layout, motion or cross-target parity
follows. Escaped/UTF8 probes are bounded invalid-value controls, not complete
identifier grammar conformance. Some negative cases can produce the same final
value through another unsupported path (e.g opacity clamping); passing such a
case alone does not establish token preservation. The overall failure matrix,
positive controls and exact raw inputs must remain available together.
