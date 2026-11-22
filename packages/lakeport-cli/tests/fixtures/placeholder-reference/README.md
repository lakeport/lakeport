`candidates-4.3.5.txt` is the exact set of 291 default placeholder suggestions that
had no native rule reference in the original finite census. The preparation tool
uses the real official Tailwind CLI with automatic scanning disabled and creates
both output modes in task storage.

`reference.js` evaluates the browser's actual `::placeholder` computed colour and
opacity on input/textarea elements. It converts that computed colour using a 1px
Canvas2D sRGB/unorm8 sample, with a #123456 originating-element colour for the
currentColor/inherit controls. This does not sample placeholder glyph pixels.

`expected-chromium156-srgb.json` captures all 291 candidates on both element kinds,
using the managed T3 preview browser. Nested and optimized output modes produced
identical rows. Browser metadata, DPR, gamut and fixture/CSS hash bindings remain
explicit. The managed browser binary hash was unavailable; its user agent is
recorded. The tab was closed after capture and no fallback browser was used.

`manifest.json` pins expected-file/candidate-file checksums and capture metadata.
Validate with `python3 packages/lakeport-cli/tests/placeholder_reference_test.py`.
Native workers may compare their colour results to these independent values;
gamut-mapping or rounding differences must be recorded, not erased by changing
expected values to match an implementation. No platform glyph/painter parity is
asserted by this colour-conversion fixture.
