# Real Tailwind selector variant references

`app.css` disables automatic scanning and explicitly names `utilities.html`.
`candidates.json` retains all requested candidates, including official compiler
non-emission and emitted-but-native-unsupported controls. Use the project's real
Tailwind v4 compiler, in both nested and optimized modes.

`scenarios.json` defines 23 independent positive/negative contexts over the
closed tree in the neighboring `selectors/cases.json`. Append `controls.css` to
each official output before compiling the controlled native artifacts.
`capture.js` captured `expected-chromium156.json` from both stylesheets in the
managed browser. Both browser modes agree on all 23 computed property values.
The fixture records node pseudo states and media environment explicitly.

Compare all 46 native results against these fixed references. Colour channels
allow absolute error at most1 in 8-bit sRGB; numeric values allow absolute error
at most0.000001. These tolerances were fixed before native scenario results.
Do not exclude failures, regenerate expectations from native output or infer
missing standard metadata. The complete standard-attribute maps are supplied
query context, not proof that production UI hosts provide those attributes.

This is actual compiler-output and native computed-value coverage. It does not
establish geometry, glyph rasterization, interactive device UI or application
rendering parity. Those remain separate acceptance gates.
