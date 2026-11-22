# Shared native polar gradient interpolation

Status: 2026-11-17. The shared C precision gradient core now parses Oklch and LCH
interpolation with `shorter`, `longer`, `increasing` and `decreasing` hue paths.
The method survives immutable parsing, used-box preparation and sampling. Linear
and the existing centred radial geometries use it. Rectangular spaces reject a
hue modifier; incomplete, invented and duplicate hue syntax is invalid. Conic,
repeating and HSL/HWB interpolation remain held features, not silent fallbacks.
No LPCS fields, public C function signatures or platform gradient brushes change.

The implementation follows the hue paths and premultiplication distinctions in
[CSS Color4 §13](https://www.w3.org/TR/css-color-4/#interpolation). Hue is not
premultiplied; lightness and chroma are. Explicit missing components carry before
interpolation. For conversion-produced polar colours, powerless thresholds are
4e-6 for Oklch and .0015 for LCH. Manually authored powerless hues remain explicit
when interpolation stays in that space, as required by
[§4.4.1](https://www.w3.org/TR/css-color-4/#powerless).

An initial implementation incorrectly applied those thresholds unconditionally.
That failed source and its28/306 browser mismatches remain preserved. The
corrected implementation distinguishes authored values from conversion and has
57 independently specified numeric/grammar checks, including both behaviours.
The previous84 numerical,21 Linux ownership/fault,30 updated support/admission
and55 existing colour/real-sample checks pass under ASan/UBSan. Held conic syntax
remains UNKNOWN under negated supports; implemented polar queries become TRUE.

## Independent browser and actual producer evidence

Before production changes,18 cases ×17 probes were captured from the actual
Chrome browser at DPR2. Original1280×960 PNGs, metadata, exact used boxes and
fractional phases are retained at
`/home/ubuntu/.cache/lakeport/tasks/css-polar-gradients/browser-dpr2/receipt.json`
(SHA256 `369b51de6d301caba04028871a86fce75abd6b20acf9cf3269c013a77bfee937`).
Four malformed declaration controls are false; valid conic syntax is true in the
browser and remains an explicit unimplemented native gate. The whole18-case
fixture compiles through the real LPCS producer with18 rules and zero warnings.

Every actual LPCS→C raster and production Cairo probe was executed. The corrected
implementation matches276/306 at the frozen maximum-channel tolerance1. All30
failures are in the two authored near-achromatic cases, with maximum delta24.
The other16 cases match all their probes. No case was excluded, input replaced or
tolerance relaxed. The exact cause of the browser differences remains unproved;
the numeric test passing is not proof that the browser is wrong. The original
544-probe rectangular control still matches526, retaining18 failures/max102.
DPR1 and transformed/nonuniform sampling remain unknown.

Real Tailwind4.3.5 also emitted all five modifiers `/oklch`, `/shorter`, `/longer`,
`/increasing` and `/decreasing`. Its unoptimised output, including Lab support
guards and registered-variable chains, compiled to38 rules with65 inventoried
baseline/preflight diagnostics. The native actual-binary test computes document
and leaf styles and checks all five hue paths against independent teal/sky
palette midpoint coordinates. Both nested and optimized output pass all five
checks on Linux C and actual Windows execution; optimized output also has38
rules and65 baseline diagnostics, with no utility-section diagnostics. These are value-consumption checks,
not whole-utility paint or zero-warning Preflight conformance.

Windows repeats the57 polar,84 numeric,8 portable ownership and30 support checks,
and compiles the production D2D translation unit strictly. Its C and actual D2D
paint paths each match276/306, failing the same30 probes/max24 as Cairo. Both
old control paths retain18/544 failures/max102. The corrected Windows receipt is
`css-polar-gradients/windows-corrected/receipt.json`, SHA256
`c91d5a729a49a34c0d0a161c11e72431b72be1cc0858d871c0416470d1508003`.
Optimized-input checks use the unchanged frozen executable and a separate receipt
at `windows-optimized-supplement/receipt.json`, SHA256
`1970830916ca6633de4e82f29b0a28173085891af94bcc2dcc11a753c1b09767`.

## Ownership and integration limits

This work changes only CSS-owned C value algorithms and tests. Parser-produced
gradients remain immutable owning allocations, and the existing clone/free path
owns them. Cairo/Direct2D continue to consume one shared raster. Mobile ports and
Mac work remain held/deferred under the schema3/shared-core coordination.

Because canonical transport/decoder replacement is active in the shared checkout,
these tests use current CSS files over the earlier pinned DTO/transport closure.
That is a kernel/paint compatibility seam, **not** a current complete-element
schema3 host verification. No active transport or semantic decoder files were
edited. Full host/application consumers must be recompiled and verified after
the canonical projection lands. Earlier sample33/33 and CLI35/35 receipts retain
their own subjects and are not automatically transferred to this tranche.
At this earlier checkpoint, cross-space analogous-set missing-component behaviour beyond the tested hue and
lightness cases, and inherited/animated currentColor rebinding, still require
further implementation/verification; this is not complete CSS Color4 acceptance.
The subsequent [missing-component correction](223-native-missing-colour-components.md)
adds residual-set/alpha tests and isolates a same-browser gradient versus flat
mix difference, while retaining every failed polar probe.

The parent aggregate is
`/home/ubuntu/.cache/lakeport/tasks/css-polar-gradients/receipt.json`, SHA256
`236ef0d4e7a8c00d60f7daa37f326501317a4f689681b597af55211bbe8527a8`.
It pins560 artifacts, verifies58 nested corrected-Windows bindings and preserves
both the initial faulty and corrected source/result subjects. Current CSS-owned
kernel/test files match the corrected snapshot; the earlier transport closure is
explicitly retained as a compatibility test input, not a current host receipt.
