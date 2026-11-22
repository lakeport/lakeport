# Shared native precision gradients

Status: 2026-11-17. This is bounded C value/paint progress toward the
[standards target](css-standards-target.md), with a **failed strict browser paint
gate**. It does not establish full CSS, application or platform conformance.

## Shared implementation and ownership

`linux/lp_color_gradient.h` exposes checked colour parsing/conversion, immutable
gradient parsing, preparation against a used box, precise sampling and bounded
premultiplied sRGB raster output. Its private implementation is compiled once
through `lpcss_native.c`. Cairo and Direct2D upload these pixels without asking
their gradient brushes to interpolate packed endpoint colours again. This is
paint callback work; it introduces no Windows cascade/layout port.

Parsed colours retain double coordinates, source space, missing-component mask,
alpha and legacy-sRGB provenance. Conversion, nested `color-mix`, stop fixup and
premultiplied interpolation precede the single output gamut mapping and packing.
The implemented output mapper is CSS Color 4 local-MINDE. The relevant normative
algorithms and permitted alternatives are described in
[CSS Color 4](https://www.w3.org/TR/css-color-4/#gamut-mapping); a browser mismatch
does not by itself identify which implementation is wrong.

Supported interpolation methods are encoded sRGB, linear sRGB, Oklab and Lab,
plus the subsequently verified [Oklch/LCH hue methods](222-native-polar-gradients.md).
Omitted methods distinguish legacy colours from modern colour syntax. Linear
directions, centred radial circle/ellipse extents, omitted/outside/decreasing
positions, dual positions, hard edges, transition hints and single-stop gradients
use the same prepared ramp. Input colour spaces additionally include Oklch, LCH
and Display P3. HSL/HWB interpolation, repeating/conic gradients, noncentral radial
geometry and relative colour syntax remain explicit unsupported gates.

`LpComputedStyle.precise_gradient` owns one immutable sparse allocation with no
borrowed CSS. Precise inherited foreground colour is stored by value so that
`currentColor` does not round through ARGB8 before interpolation. The former
16-stop packed gradient field and platform interpolation paths were removed;
there is no truncated inspection copy masquerading as the authoritative value.
Computed styles are currently 18,760 bytes on the measured Linux ABI.

`lp_computed_style_free` frees ownership; checked `lp_computed_style_clone`
deep-copies every owned field and preserves the initialized destination on
failure. Existing pseudo-layout assignments are moves and temporary paint
copies are borrows. This audit and allocation-fault testing do not prove atomic
whole-document installation. Dynamic gradient re-resolution during foreground
animation and `currentColor` rebinding inside an explicitly inherited gradient
remain unverified; a resolved-colour clone does not establish those semantics.

## Bounds and diagnostics

Checked status values distinguish invalid syntax, unsupported features, resource
limits and allocation failure. Limits include 64 KiB input spans, recursion 16,
64 expanded stops, scale at most 8, 4096 pixels per axis, 4M pixels and 128M
logical work units. The original conservative accounting charged128 units per
pixel, imposing a tighter effective one-million-pixel budget. The subsequent
[actual-work correction](224-native-gradient-work-budget.md) admits cheap rasters
up to the4M-pixel memory cap without raising the work limit. There is no cache
or demonstrated frame-rate guarantee. Invalid stops and over-limit tails do not
silently disappear. Paint allocation/resource failures produce diagnostics.

The C `background-image` support query now uses checked parse and prepare:
success is TRUE, invalid syntax FALSE, and unsupported/resource/OOM UNKNOWN.
This enables the actual Tailwind Lab-gradient enhancement after both callbacks
were exercised. UNKNOWN remains UNKNOWN under negation. A supported query is
not a promise that every browser pixel comparison passes.

## Evidence and remaining gates

Before implementation, 32 cases with 17 probes each were captured from the real
Chrome 156 browser at DPR2. The fixture, original 1280×960 screenshots, used
boxes, fractional phases and expected pixels are retained under
`/home/ubuntu/.cache/lakeport/tasks/css-gradients/browser-dpr2/`; its receipt SHA256
is `320f615a816ded2f512023fb029df9e26de931af94b3cb87be03dbdfae4476ff`.
All 32 ordinary CSS cases passed through the immutable real LPCS compiler:
33 rules, zero warnings. Native probes decode those actual bytes and compute
styles, rather than injecting prepared gradient structs.

At the fixed maximum-channel tolerance of 1, direct C raster, production Cairo
and production Direct2D each match 526 of 544 browser probes. The same 18 probes
fail, with maximum delta 102. They occur in mixed defaults, omitted positions,
transition hints, extended sRGB and Display P3 cases. No exclusions or tolerance
changes were applied. There is no additional backend upload discrepancy in this
matrix. Current Chromium/Skia source inspection is not proof of the captured
binary's flags, output profile or exact gamut algorithm; that investigation and
the strict failed gate remain open. DPR1 and transformed/nonuniform sampling
remain unverified.

The final frozen Linux callback closure is retained at
`/home/ubuntu/.cache/lakeport/tasks/css-gradients/cairo-closed/receipt.json`
(SHA256 `ffc79050dbe6a19016e500b15781cc8a1611b39c69128697c86d71a718daff50`).
It pins 28 source files, exact extracted production helpers, binaries, commands,
all 32 output PNGs and the failed matrix log. Strict whole-Linux-host syntax and
ASan/UBSan callback execution pass, with no observed source drift. Separate C
tests pass 79 numeric, 21 ownership/allocation-fault and 28 support/admission
checks. Those checks do not turn the 18 pixel failures into passes.

The native C/Windows receipt is
`/home/ubuntu/.cache/lakeport/tasks/css-gradients/desktop/native-receipt.json`
(SHA256 `119104daec9e27ed30e5684d12e88037b8696c988a20f861f564bdca46fff982`).
The parent verified 122 nested artifact bindings with zero mismatches; aggregate
`css-gradients/receipt.json` has SHA256
`62028d23c92f0241ce870dc1f11a728f1bb3b59f546933c8be35b1c2e79af26c`.
Concurrent Linux scripted-action handling edits occurred after the frozen Cairo
closure. They do not change the extracted gradient helper, but the earlier
whole-host syntax receipt is not transferred to that newer host source.

The earlier isolated Tailwind sample CSS probe traverses document/ancestor/leaf cascade and
the production Cairo background helper. Its three independently captured browser
gradient interior probes now match exactly, including the former delta-2
midpoint. This is an isolated CSS/paint observation, **not a fresh application
build or layout pass**. That earlier CLI could not resolve
`Lakeport.Core.Presentation`; its failure remains retained. A subsequent current
CLI build now succeeds, as described below, without relinking historical Lean
objects as a substitute.

## Original-clip correction and fresh application evidence

A later normative audit found that local-MINDE skipped the original-to-clipped
deltaEOK test before binary search (Color4 §14.2.2 steps12–14). It now returns the
original clip when that difference is below .02, preserving near-gamut chroma.
Four independently evaluated near-boundary vectors and a far-outside control
were added before the fix; one regression failed before and all pass after.
The numerical suite now passes84 checks, plus21 Linux owning-clone/fault checks,
28 support/admission checks and55 colour/actual-sample LPCS checks. Windows
passes84 numeric,8 portable ownership and28 support checks; strict D2D builds.
All earlier receipts describe their original source subjects.

This corrects the chosen algorithm but does **not** reduce browser failures:
all three544-probe paths still match526, with18 failures and maximum delta102.
Two failed transition-hint pixels change slightly; their probe IDs remain failed.
There is no blanket channel-clipping substitution or fitted tolerance.

Using current CLI SHA256
`293a02d79ae802bfc2287502f18453a604c34fb27f6efb6df9be0c8caa535df9`, fresh
official Linux and compiled-Lean-Wasm web builds of `tailwind-parity` now pass.
The real browser loads the2,560,270-byte Wasm and actual clicks toggle light →
dark → light with no refusals. At640×640, original DPR2 browser screenshots and
DPR1 native renders agree at all33 predetermined paint probes, including the
former shadow and gradient sample failures. Native pointer/media/theme actions
pass: hover changes14622 pixels; pointer leave, non-hover media at the same
pointer and two theme clicks each restore the initial PNG exactly.
The current CLI's full suite also passes35/35. Normal build-cache use is recorded;
this is not a complete source reconstruction of every cached SDK/toolchain input.

The reusable `examples/tailwind-parity/oracle/compare_png.py` rejects unexpected
dimensions and tests all33 fixed samples without embedded native-derived expected
pixels. Broader strict paint failures, unknown glyph/full-image parity, mobile
migration and the deferred Mac scope remain unchanged.

This correction/application checkpoint is sealed at
`/home/ubuntu/.cache/lakeport/tasks/css-gradients/gamut-v2/receipt.json`
(SHA256 `8132d1c8d39c490a3f9b92812d2299ad13eb5d0e184693026c3ee2f75b7ec071`).
It retains before/after regression output, frozen source, Windows verification,
both official application bundles, original browser screenshots, all native
states and the33-probe oracle report. Concurrent canonical-codec consolidation
changed `lp2_wire_native.h` after these test subjects were captured; that change
is inventoried, and passes are not transferred to the newer header closure.

Java/Swift and further Windows cascade/layout ports remain held for the shared
C core boundary. Mac work is deferred. Existing mobile receipts describe older
subjects and do not verify this precision module. Full Windows host compilation
still has the separate retired-header integration gate. All native C remains
trusted implementation code, distinct from Lean proofs.
