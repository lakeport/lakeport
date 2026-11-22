# Native bounded Gaussian box shadows

The Linux Cairo and Windows Direct2D painters consume the same colour-free A8
mask implementation in `linux/lp_shadow_native_impl.h`, compiled once through
`lp_native_pure.c`. This replaces their expanding opaque-ring approximation.
Public paint function signatures and CSS shadow order remain unchanged. This is
one bounded native paint implementation, not a standards-wide CSS acceptance.

## Geometry and composition

`LpShadowRequest` specifies the border-box, elliptical TL/TR/BR/BL radii,
T/R/B/L border widths, offset, spread, blur, inset, raster scale and fractional
physical origin. `lp_shadow_mask_build` returns an owned mask, CSS origin and
scale; `lp_shadow_mask_free` clears it. Colour and element opacity remain painter
responsibilities. The painters process the last listed shadow first.

The implementation follows CSS Backgrounds 3 section 6.1:
<https://www.w3.org/TR/css-backgrounds-3/#shadow-blur>.
The source shape is opaque regardless of the element background. Spread grows or
shrinks its box and adjusts corner radii, including the specified small-radius
positive-spread correction. Overlapping radii normalize proportionally. Inset
shadows use the padding box; its horizontal and vertical corner radii subtract
the respective border widths separately. A collapsed outer shape is empty;
a collapsed inset hole shadows the padding box.

Gaussian sigma is CSS blur divided by two, scaled to physical pixels. The
separable kernel uses integrated Gaussian weights and a four-sigma cutoff,
normalized to unity. Source coverage uses vertical elliptical intervals and
16-point Gauss-Legendre integration. After blur, outer masks exclude the
border box and inset masks clip to the padding box. Zero-blur masks integrate
the actual geometric difference, avoiding products of coincident edge coverage.
The A8 mask then receives shadow colour/alpha exactly once in the backend.
Outer/background/inset/border paint ordering remains the existing ordering.

## Explicit bounds and errors

Inputs must be finite, dimensions/blur/radii/borders nonnegative, phase in
[0,1), raster scale positive and at most eight. Maximum mask dimension is 4096
physical pixels, total pixels four mebipixels, and separable convolution work
128 million multiply-adds. Two float scratch planes and one A8 output require
at most 36 MiB plus a bounded kernel; painters allocate their platform surface
or tinted BGRA bitmap separately after float scratch is released.

Statuses distinguish OK, EMPTY, INVALID, RESOURCE and OOM. Nonempty failures
emit `Lakeport.shadow.*` diagnostics and omit that shadow; there is no ring
fallback. Cairo surface and Direct2D bitmap allocation failures also diagnose.
This does not prove whole-frame allocation atomicity or expose a negotiated
application capability. Axis-aligned uniform transforms are the verified raster
coordinate case; nonuniform scale, rotation, shear and transformed AA remain
unverified. No caching or GPU convolution is implemented. Five release builds
of a 256 by 96 CSS-pixel shadow at DPR2 took approximately 63–69 ms per mask on
t3-dev; sanitizer builds took approximately 254 ms. These are local CPU costs,
not frame-rate guarantees.

## Independent evidence and remaining gates

Frozen input: `tests/fixtures/box-shadows/cases.json` under lakeport-cli,
25 cases with 57 probes each and fixed absolute RGBA tolerance one. The parent
captured actual Chromium156 DPR2 original PNGs before native implementation.
The packing-only capture v2 uses one column and two-case batches. Its receipt
is in task `css-shadows/browser-dpr2-v2/receipt.json`; resized v1 screenshots
were rejected and retained. DPR1 remains unknown.

The exact production Cairo helper bodies, including background and border
painters, are extracted for `shadow_cairo_test.c`. Every case and probe is
required; PNGs and individual failures are retained. The first complete run
had 35 failures out of 1425 samples, maximum delta 27: fractional offsets
included differences up to seven, and the largest difference occurred at an
existing nonuniform-border corner. No tolerance or expected pixels were changed.
This is a failed strict browser parity gate, even though the mathematical core
matches its Gaussian reference and removes the earlier ring approximation.
The final Cairo run retained those 35 failures; Direct2D retained 33 failures
out of the same 1425 probes, also maximum delta 27. Both platforms passed
21 independent mathematical/resource checks; Linux used ASan and UBSan. The
final receipt records these failures and exact source hashes.
End-to-end application paint, native hardware targets, print placement and
platform-specific AA require their own evidence. Gradient interpolation is a
separate open module and is not enabled by this shadow change.

## Follow-up: paint-input fidelity and solid borders

The sealed initial receipt remains unchanged. Later inspection found that its
native harness omitted the frozen fractional origin, and the generator used
authored dimensions instead of the used border-box. Both harnesses now preserve
the captured device phase and supply independently recorded used geometry to
the paint callbacks. These corrections do not change expected pixels, tolerance
or case membership, and do not establish native layout conformance.

A separate12-case/684-probe border matrix was captured before further paint
changes. Same-colour solid borders now paint a single even-odd outer-minus-inner
ring, including nonuniform widths; its padding corners subtract horizontal and
vertical border widths separately after outer-radius normalization. This avoids
seams between independently antialiased sides. Different-colour and patterned
borders retain their existing paths and need separate coverage.

Strict new border results are682/684 per backend: Cairo maximum delta13 and
Direct2D15, with two corner probes still failing. The original shadow matrix
also remains a failed strict browser gate after phase correction and the border
change. No remaining failure is relabelled a pass merely because it may involve
rasterization. Windows follow-up evidence is in
`/home/ubuntu/.cache/lakeport/tasks/css-border-rings/windows-native-receipt.json`
(SHA256 `ac191eb656fac92bef732c0423626a71b072f67f21a82738f5cabf8857c48be5`).
The parent follow-up receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-border-rings/receipt.json`. Its frozen
Cairo source closure passes strict whole-host syntax and ASan/UBSan execution,
with682/684 border and1391/1425 shadow probes passing. Windows has682/684 and
1393/1425 respectively. Both strict pixel gates still fail at fixed tolerance1.
Earlier receipt bytes and failed runs are preserved.
