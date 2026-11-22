# Placeholder utility verification and independent colour references

This module rechecks the concrete 291-class gap found in the original
[finite Tailwind default census](216-tailwind-default-utility-census.md). It does
not replace the native declaration-consumption or platform painter gates.
[134](134-cross-platform-css-cascade-and-native-styling-design.md),
[136](136-lpcss-v1-and-styled-wire-contract.md), and
[213](213-tailwind-v4-native-coverage.md) retain their architectural and execution
boundaries.

## Exact fixture and real compiler

`tests/prepare_placeholder_reference.py` re-enumerates the installed official
Tailwind 4.3.5 default suggestion API, selects its 291 `placeholder-*` candidates,
and checks that they equal the original census's missing-reference set. Both
nested and optimized CSS come from the official CLI, using:

```css
@import "tailwindcss" source(none);
@source "./candidates.txt";
```

The task directory `/home/ubuntu/.cache/lakeport/tasks/css-placeholder/census`
contains explicit candidate input, both CSS outputs, original logs, default API
inventory and a manifest of candidate/source/installed-package/output hashes.
The internal design-system API trust remains the bounded, unstable enumeration
trust described in 216. Modifiers, variants and infinite arbitrary/numeric
families are separate scopes. No handcrafted replacement CSS is used to produce
the colour expectations.

The new isolated CLI compiles both targeted outputs into **305 rules**, each with
**65 diagnostics**. All 291 candidates have a native rule class reference in each
mode. The files set header flags 15, including the placeholder capability bit;
the placeholder pseudo bit is 0x40. A class reference and an accepted binary are
not evidence that any platform input actually painted its placeholder correctly.

## Independent browser expected values

The HTTP fixture was opened in an owned T3 preview tab after checking preview
status. HTTP preview worked; no alternate browser or automation fallback was
used. The tab was closed after capture, and the owned fixture HTTP server was
stopped. The managed browser identified itself as **Chrome 156**, running at
**1280×800**, **DPR 2**, light colour scheme, with sRGB gamut reported and P3/
Rec.2020 not reported. Its executable hash was unavailable, which remains a trust
boundary rather than an invented exact browser identity.

`fixtures/placeholder-reference/reference.js` reads actual browser
`getComputedStyle(element, '::placeholder')` colour and opacity for every class on
both an input and a textarea. The originating element has explicit colour
`rgb(18, 52, 86)`. It converts the computed colour through a **one-pixel Canvas2D
sRGB/unorm8** fill and records RGBA, plus an opacity-applied fill. The result is
**582 rows per CSS mode**. All rows agree exactly between nested and optimized
output, and input/textarea values agree for all 291 candidates.

Controls include:

| Class | Expected RGBA, input and textarea |
|---|---|
| `placeholder-current` | 18, 52, 86, 255 |
| `placeholder-inherit` | 18, 52, 86, 255 |
| `placeholder-transparent` | 0, 0, 0, 0 |
| `placeholder-black` | 0, 0, 0, 255 |
| `placeholder-white` | 255, 255, 255, 255 |
| `placeholder-red-500` | 251, 44, 54, 255 |
| `placeholder-gray-500` | 106, 114, 130, 255 |

Pseudo opacity was 1 for all captured rows. The expected fixture preserves the
computed colour string, owner colour, browser Canvas serialization, RGBA,
capability metadata and exact CSS/fixture hashes. It is saved durably as
`tests/fixtures/placeholder-reference/expected-chromium156-srgb.json`, accompanied
by the exact candidate list and checksum manifest. Task storage retains separate
nested/optimized browser-reference files.

These are independent **colour-conversion** expectations. Canvas does not sample
placeholder glyph pixels; this does not test native widget painting, hint
visibility, text metrics, selection, focus, disabled state, IME, caret or
accessibility. DPR 2 describes the captured browser; the one-pixel colour sample
is not a glyph antialiasing comparison. Clipped-sRGB native algorithms can differ
from the browser's gamut handling. Preserve such numerical differences and their
source/target subjects; do not change independent expected values merely to make
a native implementation pass. Wider-gamut devices and other browser engines are
unverified by this capture.

Four fixture checks pass for exact 291×2 coverage and checksums, inherited/current
and alpha controls, input/textarea agreement and byte ranges, and the explicit
sRGB/DPR/evidence boundary:

```sh
python3 packages/lakeport-cli/tests/placeholder_reference_test.py
```

No native implementation file was changed and no evolving native source was
compiled by this verification module. Native workers consume these expectations
only after stabilizing and snapshotting their own implementation contracts.

## Full finite census recheck

The unchanged 23,286-candidate universe and the same 188-shard plan were executed
again with the new CLI, in both modes. The plan hash remains
`7a600513f0c10e6158d0ac0de5330d448190e5f0a763bd793d065b9534ff5855`.
All **376 shard-modes** compiled without process failures/timeouts. Every candidate
emitted official CSS and now has a native rule class reference: **46,572 candidate-
mode references**, **zero missing references**, and **zero Tailwind non-emissions**.
Thus the earlier 291-placeholder reference gap closes for this exact CLI subject.

The new executable hash is
`495a4733f6cd3824ba081e2f5eecfe6db1c216d244be4b4dab5fa6526475eb4f`.
The separate content-addressed run report is:

`/home/ubuntu/.cache/lakeport/tasks/css-tailwind-census/runs/becaed474641b692ed658a3ff35e7e79ac585709c463afe9cbc5df2e7167a33e/report.json`

The original run remains at its original path and still records its original
582 missing candidate-mode references. No prior receipt was overwritten to make
it appear successful. Compiler and installed dependency bytes were stable across
the new invocation.

Every shard still has diagnostics; the empty-source controls now have 65 each.
All 376 strict coverage gates remain incomplete. Native property/value
consumption, full CSS/Tailwind support, per-platform placeholder painting and
rendered parity do not follow from the now-complete finite class-reference map.
The 312,799 modifier metadata pairs, 88 variant definitions and infinite
arbitrary/numeric scopes remain explicitly outside this base-class enumeration.
The separate Lean application/semantic-contract integration failures described in
213 are also not addressed or obscured by these isolated CSS results.

## Invalid computed-value and native-fixture edge references

A separate owned-preview capture at
`/home/ubuntu/.cache/lakeport/tasks/css-placeholder/edges` records 22 edge rows
(11 cases on both input and textarea), plus six states of the unchanged
`tests/fixtures/css/placeholder.css` fixture. Sources and expected values are
preserved durably under `tests/fixtures/placeholder-edges/`, with a checksum
manifest. The same managed Chrome 156, DPR 2, light/sRGB context was used. The owned
tab was closed and its HTTP server stopped; no native source was compiled.

[CSS Variables 1, invalid variables](https://www.w3.org/TR/css-variables-1/#invalid-variables)
distinguishes a syntactically accepted variable declaration that becomes invalid
after substitution from an ordinary parse-time syntax error. The former defaults
an inherited property to inheritance after its declaration has won; an earlier
cascaded value is not revived. A literal invalid declaration is discarded before
that decision. These semantics motivate separate tests rather than a shared
“bad colour” fallback.

With owner colour #123456, the browser observations were identical on input and
textarea:

| Author placeholder declaration case | Computed/Canvas RGBA |
|---|---|
| No author declaration |117,117,117,255(UA colour in this browser)|
| Explicit inherit or currentColor |18,52,86,255|
| Missing var with no fallback |18,52,86,255|
| Existing --bad:20px used as colour |18,52,86,255|
| Earlier blue, then missing/wrong variable winner |18,52,86,255|
| Earlier blue, then literal not-a-color |0,0,255,255|
| Literal not-a-color alone |117,117,117,255(UA)|
| Missing variable with blue fallback |0,0,255,255|
| Existing 20px variable with blue fallback |18,52,86,255|

The last row confirms that a fallback is not chosen merely because an existing
substitution has the wrong grammar for colour. Pseudo opacity was 1 throughout.

The actual native-fixture source retained its root palette and non-inheriting
registered --hint. A first-child `div.parent > input.hint`, empty with placeholder
Search, produced the following independent colour expectations:

| Fixture state | Raw RGBA |Opacity-applied RGBA|
|---|---|---|
| Hint unfocused |0,188,162,255|0,188,162,191|
| Same hint focused |140,83,162,255|140,83,162,191|
| Hint inline --hint:red, unfocused |0,188,162,255|0,188,162,191|
| Hint inline --hint:red, focused |140,83,162,255|140,83,162,191|
| Plain input without hint class |43,127,255,255|43,127,255,191|
| Textarea |171,205,239,255|171,205,239,128|

The input's own registered variable becomes red, while its placeholder's variable
remains the registered initial oklch colour. Hint weight 600, italic style and 1px
letter spacing were also observed. The ordinary input is italic at weight 400;
the textarea is normal at weight 400. Print media was false. These are computed
values/Canvas conversions, not glyph-pixel comparisons or a native widget receipt.

Four focused checks pass for source/expected checksums, IACVT versus parse-time
precedence, registered non-inheritance/focus winners, and fixture opacity/
typography/evidence boundaries. Run
`python3 packages/lakeport-cli/tests/placeholder_edge_reference_test.py`.
