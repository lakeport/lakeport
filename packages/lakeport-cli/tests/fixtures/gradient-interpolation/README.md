# Frozen gradient interpolation browser inputs

Preimplementation matrix: 32 cases, 17 probes each (544 per actual DPR).
The source covers explicit sRGB, linear sRGB, Oklab and Lab, legacy/default
selection, premultiplied alpha, modern and extended colour values, stop fixup,
dual-position hard edges, transition hints, currentColor, nested color-mix,
custom property chains and the real Tailwind Lab-supports/Oklab enhancement.
Missing components, gamut mapping, hard edges and hints remain required probes;
unsupported native features must be explicit gates, never removed samples.
Eight separate declaration queries include malformed and valid 65-stop resource
controls. Browser results are observations, not native capability assertions.

Evaluate `capture.js` with `{fixture,caseIds,expectedDpr:2}` in an actual browser.
Use two-case batches, frameColumns 1, viewport 640 by 480 CSS pixels. Each frame
is 320 by 320; at DPR2 the original screenshot is 1280 by 960 and safely below
the browser image downscaling limit. DPR1 requires an actual DPR1 environment;
do not synthesize it. Record the returned metadata and original PNG, then run:

```
python3 sample_reference.py batch.capture.json batch.png batch.expected.json
```

The sampler rejects screenshots too small to contain the physical frame. It
samples original screenshot RGBA directly. Computed colour strings and CSS
supports observations are diagnostic; they do not replace painted pixels.
Native harnesses must use captured used box dimensions and exact device phase,
not authored dimensions or integer-truncated origins. The probes are interior
and do not mix border/shadow/font AA into the colour interpolation comparison.
The fractional-origin and diagonal cases still require real coordinate mapping.

Tolerance is frozen at one absolute RGBA channel unit and 1e-6 for independent
scalar tests. Every case/probe is required, without fitting expected values,
removing gamut cases or relaxing tolerances. Full-image diagnostics may be
reported separately. This finite matrix is not full CSS, gradient or layout
conformance. Input hashes and a preimplementation snapshot live in task
`css-gradients/desktop/reference-input-v1`.

`generate_native_fixture.py cases.json OUTPUT` emits every case as an ordinary
CSS class and an identity/class map, including enhancement guards. Compile that
CSS with the real `compile-lpcss` producer for cascade/currentColor/variable tests.
It generates inputs only; expected pixels remain the independent browser data.

The native harnesses are `lakeport-desktop/linux/tests/gradient_cascade_test.c`
and `gradient_cairo_test.c`, with the Direct2D counterpart under the Windows
tests. `linux/tests/generate_gradient_cases.py CASES REFERENCES OUTPUT` converts
the captured expected JSON into the required matrix include, retaining used
boxes and device phases. The Cairo harness includes production paint helpers
extracted from `cairo_set_argb` through the function before `paint_pango_text`;
it does not maintain a second interpolation implementation. Core numeric,
ownership and support-query tests are separate from strict pixel parity.

Current implementation, bounds and failed gates are recorded in
[implementation 221](../../../../../docs/implementation/221-native-precision-gradients.md).
