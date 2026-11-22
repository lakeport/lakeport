# Native missing colour components and browser diagnostics

Status: 2026-11-17. This extends the shared C colour core while retaining the
strict paint failures and the schema3 integration boundary.

## Corrected semantics

The converter now carries individual analogous components and the complete
remaining analogous set. Thus missing Lab a/b become missing LCH chroma/hue,
and fully missing RGB components become fully missing Oklab components, rather
than introducing black into a gradient. Partial residual sets remain numeric
conversion inputs. Missing alpha is carried separately. These distinctions
follow [CSS Color4 §13.4](https://www.w3.org/TR/css-color-4/#interpolation-missing).

When both interpolated alphas are missing, the colour coordinates now remain
unpremultiplied. Previously they were multiplied by zero and erased before a
later nested mix or gradient could supply alpha. This follows the
[premultiplication rules](https://www.w3.org/TR/css-color-4/#interpolation-alpha).
No public API, LPCS encoding, property storage or transport schema changes.

The new20 numeric checks cover complete/partial residual sets, directly analogous
axes, alpha, nested colour mixing and prepared gradients. Thirteen fail before
the correction; all20 pass afterward. Linux also passes84 existing numerical,
57 polar,21 ownership/allocation-fault,30 support and55 actual-sample colour
checks under ASan/UBSan. Windows passes20/84/57/8 portable-ownership/30 support
checks and strictly compiles the production D2D translation unit.

## Independent paint evidence

Before implementation,12 cases ×17 probes were captured in the actual browser
at DPR2. Original1280×960 screenshots, used boxes and fractional phases are pinned
by `/home/ubuntu/.cache/lakeport/tasks/css-color-missing/browser-dpr2/receipt.json`,
SHA256 `fb44d4876399465c4bbf0094d3c831e312ac6160a3874b3bcf55c43c3938b2a5`.
All12 cases compile through the actual LPCS producer with12 rules and no warnings.

The before-kernel C and Cairo matrix fails146/204 probes, maximum delta255.
After correction, C, Cairo and actual D2D each fail34/204, maximum delta96:112
previously failed probes now pass at the unchanged maximum-channel tolerance1.
The remaining34 failures are all17 probes in each of two missing-alpha cases.
Those cases include out-of-gamut colours; the exact cause of every remaining
difference is not established. No case/input/expected pixel was replaced and no
tolerance was fitted. All other10 cases pass all their probes.

The existing polar matrix retains30/306 failures/max24; the rectangular matrix
retains18/544 failures/max102 on every tested raster/backend path. Their precise
failed rows match between direct C and D2D. DPR1 browser, transformed/nonuniform
sampling, full-image/glyph parity and complete CSS Colour conformance remain open.

Windows evidence is sealed at `css-color-missing/windows/receipt.json`, SHA256
`5f52a225448fb54047e712c4a7e2099e70ff08fddc48f913616270d796793e2e`.

## Browser gradient versus flat colour-mix diagnostic

A separate same-browser control compares each authored near-achromatic polar
gradient with the equivalent flat `color-mix()` at the exact sampled progress
128.75/256. This is diagnostic evidence captured after the polar implementation;
it never replaces the earlier frozen gradient references.

At Oklch's point, the browser paints gradient RGBA(130,148,138,255) but flat mix
(152,141,127,255), a maximum delta22. At LCH's point it paints gradient
(142,163,151,255) but mix (166,156,140,255), delta24. The prior native gradient
matches each browser flat-mix pixel exactly. Computed mix coordinates also retain
the manually authored hue. This isolates a difference between the browser's
rendering paths; it does not identify the exact Chromium/Skia defect or turn
strict gradient comparison failures into passes.

The reusable diagnostic is
`packages/lakeport-cli/tests/fixtures/polar-gradient-interpolation/diagnose_midpoint.js`;
original PNG, DOM metadata and sampled report are retained in `css-color-missing/`.
Nothing was submitted to an external issue tracker.

## Integration and ownership

Kernel/paint tests use current CSS-owned files over the earlier pinned query
DTO/transport closure, avoiding concurrent semantic decoder edits. They do not
verify the complete-element schema3 host migration. A separate read-only strict
syntax check of the current `lpcss_native.c` against the new canonical headers
passes with no observed input drift; that proves translation-unit compatibility,
not runtime codec/projection conformance or lifetime correctness.

No LPST transport, semantic decoder, Core or build-step files were edited.
Java/Swift/Windows cascade/layout ports remain held and Mac remains deferred.
Inherited/animated currentColor rebinding, unsupported colour spaces/functions
and whole-platform integration remain explicit incomplete work.

The parent aggregate is
`/home/ubuntu/.cache/lakeport/tasks/css-color-missing/receipt.json`, SHA256
`a61d8f99d0db52c98e7642783d1ca1ee81b4c9be717688f8d696fe21f880e680`.
It pins464 artifacts and verifies68 nested Windows bindings without mismatches,
including the before/after failures, all original browser references and the
separate same-browser diagnostic. CSS-owned changed files match the tested
snapshot; the prior transport closure remains an explicit test input.
