# Tab size: computed-value and shaping candidate

This is an incomplete task-only candidate, not a live native feature. Tailwind's
preflight `tab-size: 4` remains an explicit live consumption diagnostic. No shared
header, frame, JNI, CLI or platform source was changed by this experiment.

The retained snapshot is
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/tab-size-v1/`.
Its shared C computed style adds a scalar plus a number/length discriminator:
numbers stay space multiples; supported lengths compute to CSS pixels. The
property inherits, initially eight spaces. The normal checked cascade handles
CSS-wide keywords and invalid-literal versus invalid-after-substitution priority.
Clone copies these scalar fields. Existing checked cascade signatures and LPCS
encoding stay unchanged; no second declaration query or parser is introduced.

Eighteen focused cases pass ASan/UBSan with stock leak detection: numbers,
fractional values, zero, px/em/rem/vw, number/length arithmetic, negative math
clamping, inheritance, unset/initial, clone, invalid literal preservation and
invalid-variable defaulting. This is not a complete grammar or allocation audit.
Unsupported units/functions/escaped tokens remain further work.

Tab-bearing text bypasses the old measurement cache in this candidate because
that key does not carry tab settings. A checked callback test passes ASan/UBSan:
changing four to eight spaces causes another measurement; unchanged ordinary
text still hits the cache. This avoids certifying a stale cache result while the
shared measurement DTO and platform consumers are being extended.

The Pango prototype uses explicit fractional tab stops, measured space advance,
and zero-size shape attributes. Fresh Chrome 156 DOM widths were compared for
six tab settings, six strings (including ten consecutive tabs), and two spacing
settings. Only **33/72** cases agree within 1/64px. The remaining **39 fail**.
Fractional tabs near the next stop expose a minimum-advance difference;
letter-spacing and zero-size tabs expose further edge-spacing differences.
These failures are retained in `comparison.json`, not tolerated into a pass.
The Pango comparison is plain only; no sanitized Pango pass is claimed.

The [CSS Text specification](https://www.w3.org/TR/css-text-3/#tab-size-property)
also requires space-based sizing from the nearest block container's font and
spacing. Mixed inline content and whitespace collapsing therefore need an
actual paragraph-context solution. Merely setting a platform tab interval is
insufficient. [Pango's tab API](https://docs.gtk.org/Pango/method.Layout.set_tabs.html)
supplies positioning mechanics, not CSS conformance.

Promotion gates remain: paragraph-context and whitespace semantics, all 72
browser cases, checked platform allocation behavior, measurement/paint agreement,
Android/Windows/Apple consumers, current frame/header rebuilds and broader
regressions. Computed-value parsing alone must not remove live diagnostics or
advertise native `@supports` capability.

Receipt SHA-256:
`529ccf515f340bd7a819fe4f0a337f4f8edb0927d4ffd73ecc3d668ab2189bf9`.

## Minimum advance correction and portable seam

The earlier task's description of a minimum "half-space" advance was incorrect
for the normative rule. CSS Text phase II requires **0.5ch**, half the advance of
the zero glyph. The tab-size multiplier itself uses the space advance; these are
two different font facts. The historical v1 receipt and intermediate half-space
prototype are retained unchanged, with this correction recorded separately.

The v2 task-only native text candidate defines:

```c
bool lp_text_tab_advance(double position, double interval, double minimum,
                         double *advance);
```

`position` measures progress from the block's starting content edge; the paragraph
context supplies the resolved interval and zero-glyph minimum. The helper returns
the forward advance, applies one subsequent stop when required, and returns zero
for a zero interval. It owns no state or allocations. Invalid/nonfinite inputs or
overflow fail without modifying the destination. Negative positions support
content starting before the block edge. This is a proposed portable C seam, not
an adopted host ABI or a new independent cascade.

96,497 explicit and finite integer-grid checks pass GCC ASan/UBSan with stock
leak checking. The Pango prototype uses this helper when correcting an
insufficient unwrapped LTR tab advance. Repeated reshaping cost, wrapping, bidi,
alignment, mixed inline fonts and checked platform allocation behavior remain
open; the prototype is not suitable for production promotion yet.

An expanded 98-case Chrome comparison includes a three-space tab setting and a
prefix that distinguishes half-space from half-zero advance. A separate
FreeType/unscaled-font reference implements the normative rule. All 49
zero-spacing native cases match that reference within 1/64px, while Chrome 156
agrees in 46. Three retained cases differ by one tab interval. The native
candidate keeps the normative calculation; the browser discrepancy is an
explicit parity gate. All nonzero-spacing comparisons remain failed. No
all-target fidelity claim follows from the portable helper's arithmetic tests.

Final v2 plain Pango execution succeeds, and all 98 output rows are byte-identical
to the sanitized execution's flushed rows. The sanitized process still exits 1
with the stock Fontconfig 320-byte leak in three allocations. Its first buffered
capture was empty at LeakSanitizer exit and is retained separately; the harness
now flushes each row, without disabling leak detection. GCC strict compilation
and Clang strict syntax checking pass for the final helper/Pango source. These
are source-bound task-only checks, not production frame or platform adoption.

Evidence: `css-registration-grammar/tab-size-v2/receipt.json`, SHA-256
`96498bda683a1a901585a187a05dc09bf6532d0fc49a5acb5b41fa4e107b0b15`.
The retained `run-final.sh` preserves the sanitizer's failing exit. Live CSS,
native text headers/implementations, Pango adapter and the shared CLI remain
unchanged by this v2 experiment.

## Combined candidate and checked admission (2026-11-18)

The v3 task snapshot combines tab metadata and the portable helper with the
current Pango tracking, manual-hyphen and hinting changes. The comparison now
uses the actual measurement callback's projected CSS width rather than raw
Pango extents. Minimum-advance correction also handles the tested nonzero
spacing. **88/98** retained Chrome widths agree within 1/64px. The ten failures
remain explicit: seven zero-tab-size cases with spacing, and the three
zero-spacing browser-versus-normative minimum-advance cases described above.
All 49 zero-spacing cases still match the independent FreeType reference.
This supersedes the v2 nonzero-spacing result, not its retained evidence.

The final harness requires an explicit font directory, disables system fonts,
and requests Liberation Sans from the single pinned font file. All 98 outputs
are identical to the preceding system-font run. Plain execution passes; the
sanitized execution emits identical rows and then **fails** with the stock
Fontconfig 320-byte leak in three allocations. No leak suppression is used.
The browser measurements are retained Chrome 156 evidence, not a new browser
execution at this checkpoint.

Fresh GCC ASan/UBSan runs with stock leak detection pass 18 computed-value
cases, cache behavior, and 96,497 portable arithmetic checks. A further 108
injected allocation failures across variable substitution, length arithmetic,
inheritance, unset and initial preserve both destination and parent ownership,
with exactly one resource diagnostic on each failure. GCC strict builds and
Clang strict source checks pass for these harnesses.

Valid parsed tab declarations, including CSS-wide keyword paths, retain an
approximation diagnostic. A fixture using the actual checked cascade, layout
and owning-frame implementation verifies that strict admission refuses this
diagnostic without publishing a new frame or calling font/measurement callbacks.
Permissive admission retains the warning and typed value; a retained old frame
stays unchanged. Its deterministic metric callbacks test admission policy, not
platform shaping or paint. Computed metadata does not advertise a new native
`@supports` capability.

The entire tab candidate remains task-only. No live shared header, cascade,
measurement cache, frame, renderer, JNI, CLI or HMR integration is promoted.
Paragraph context, whitespace, mixed fonts, bidi/wrapping, repeated reshaping
cost, measurement/paint agreement, platform consumers and broader suites remain
promotion gates. These results do not close the original Tailwind strict gate.

Reproducible scripts and source-bound evidence are retained in
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/tab-size-v3/`:
`run-core.sh`, `run-helper.sh`, `run-pango-explicit.sh`, and `summarize.py`.
The Pango runner preserves its failing sanitizer exit. Receipt SHA-256:
`1c1007cae4429d4b19dedf476e13a6a3667390f8d4b0264f4528da9166203054`.
