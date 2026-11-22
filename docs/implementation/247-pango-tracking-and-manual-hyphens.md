# Pango tracking and manual hyphens

The Linux adapter now implements scoped manual hyphens and trailing-tracking
measurement/paint projection. The tracking promotion and actual-app receipts
below supersede the initial task-only status. Full Tailwind coverage and
rendering parity on Linux and other targets remain incomplete.

## Live manual-hyphen correction

The Pango adapter now suppresses fabricated hyphens at word-break and overflow
break opportunities, while enabling insertion at explicit U+00AD soft-hyphen
spans. Literal visible hyphen characters remain ordinary text. CSS defaults to
manual hyphens; a platform shaper's default insertion policy is not equivalent.
[Pango documents its insertion attribute here](https://docs.gtk.org/Pango/func.attr_insert_hyphens_new.html).

`pango_manual_hyphen_test.c` supplies an explicit Liberation Sans directory with
system font loading disabled. Two discretionary-hyphen paragraphs retain the
same explicit glyph widths as an insertion-enabled control. An unhyphenated
word omits the fabricated hyphen, and a literal hyphen remains visible. The old
adapter fails the regression assertion; the new adapter passes it. The runner
requires an explicit font file and preserves nonzero sanitizer exits.

GCC strict full compilation and Clang strict syntax checking pass. The first
runner passed linker options to Clang's syntax check and was rejected; the
corrected runner supplies compiler options without suppressing warnings.
Plain tests pass. Sanitized assertions pass, but the process still exits 1 for
the stock Fontconfig 320-byte leak in three allocations. This is a failed
sanitizer gate, not a sanitized pass.

The captured current layout suite passes **207/207**. Fifteen text extraction
vectors and retained-provider/callback/refusal/NUL assertions pass; three vectors
change from the pre-hyphen snapshot because the fabricated glyph is removed.
Earlier byte-identical font-family receipts remain historical and are not
transferred to this source. No fresh app rendering or device gate was executed.

Live Pango source SHA-256:
`7b923b358bed1ffede6c2ed208c408be7c90900bd88644dd8f7023a1364f78b9`.
Evidence: `css-registration-grammar/hyphen-live-v1/receipt.json`, SHA-256
`f36630c0cfbe8515476439d2a878c53dfb1b1e2ef14481cf712175eb239000fb`.
No shared CSS header, cascade, frame/layout, JNI, CLI or build-lock change was
made for this live correction.

## Initial task-only tracking measurement and paint projection

Pango trims tracking from its logical line edges. The candidate matches the
observed Chromium advance by adding one letter-spacing value to each nonempty line,
clamping negative resulting widths to zero. It leaves glyph shaping and wrap
constraints intact. Center/right paint origins receive the corresponding
half/full trailing-tracking offset. The staged GTK painter consumes that helper;
at that checkpoint, the live painter and measurement callback had not adopted
these changes.

An invisible-sentinel experiment was rejected: it changed caret ranges and
failed negative-spacing and multiline cases. Subtracting tracking from Pango's
wrap constraint was also rejected: Pango already accounts for tracking during
line breaking, even though its reported line width trims the edges.

Fresh Chrome 156 comparisons pass **20/20** no-tab unwrapped/multiline widths
with signed and fractional tracking. Sixty width/spacing/left-center-right
cases pass **1,296** checks of line count, start/count, horizontal origin and
CSS width within 1/64px. These are geometry checks against browser DOM ranges,
not screenshot or caret equivalence. Three tracked-tab cases remain failed
because tab spacing is a separate integration. See doc246 for that candidate.

Open tracking gates include sanitized candidate tests, actual GTK host build
and paint captures, headless app fidelity, clipping/caret behavior, ellipsis,
mixed inline/bidi paragraphs and platform adoption. No raw-Pango geometry or
isolated callback result alone proves end-to-end rendering support.

Task-only evidence: `css-registration-grammar/spacing-edges-v2/receipt.json`,
SHA-256 `56f33c55d83f7791bc25399b05094b13b0bb2a9983e422a0799a5b2cd7d83882`.

## Actual application and live tracking promotion

A retained Lean app uses real Tailwind 4.3.5 output for signed tracking,
preformatted wrapping, center/right alignment, soft hyphens and unhyphenated
word breaks. Both native builds use identical Lean/CSS/LPCS inputs and the same
task-only combined HTML/BODY/root/frame pipeline. The tracking adapter and its
matching paint call are the controlled difference. Both build and render at
640x640. A fresh compiled-Lean Wasm build executes in Chrome 156 at the same CSS
size, DPR2; exact 2x2 BOX averaging normalizes its 1280x1280 capture.

The first web attempt was rejected by the production symbol audit because the
older isolated CLI's expected exports disagreed with current HMR glue. Its
Init/Std member provenance was permitted; the export set was the blocking
mismatch. Failed artifacts/logs remain retained. A stable read-only copy of the
current shared CLI (`d3cf69e0...`) passes the unchanged audit and builds the
2,607,374-byte Wasm app. The manifest records zero forbidden symbols, exact
runtime bindings and P2.1 success. The app loads its Wasm over HTTP200 and renders
through the canonical runtime; no JavaScript application fallback is used.
The configured `cross-hmr/libStd.a` is present and checksum-valid. This lane did
not restore that archive, edit toolchain configuration or replace the shared CLI.

Both targets produce line groups 1/1/3/3/2/4. At the retained ink threshold, the
candidate matches browser horizontal bounds on all 14 glyph lines; six lines
differ with the old tracking behavior. Full pixel comparison still **FAILS**:
5,028 pixels exceed 2/255 before, 4,623 after, out of 409,600. Maximum channel
error is 200 after. Vertical ink edges differ by up to one pixel and raster
coverage still differs. No tolerance or region exclusion converts this to a pass.

Fresh sanitized callback outputs from the combined source are byte-identical to
the three checked plain geometry vectors; every process still fails the stock
Fontconfig leak. The owned browser tab and static server were closed. A recorded
HMR-poll 404 on the static server is not an HMR verification pass.

The tracking delta is now live in `text_pango_native.c/h` and the current GTK
paint call, applied without copying an older host file over concurrent changes.
The new explicit-font regression passes **995** assertions in plain execution;
all assertions also reach PASS under ASan/UBSan, followed by the failing
320-byte Fontconfig leak. The captured current GTK translation unit compiles
under GCC and Clang C11 `-Werror`; current layout passes **207/207** and all 15
extraction vectors are byte-identical to the preceding hyphen checkpoint.
No shared computed-style/cascade/layout/JNI signature changed. The broader root
pipeline used by the app remains task-only; its adoption is not implied here.

Actual-app receipt: `css-registration-grammar/tracking-app-v1/receipt.json`,
SHA-256 `c2fa02f2dec0266b287b1178e8dcb34c4aaf14b5eb36e1c6eb09d7b1c54c37ca`.
Live tracking receipt: `css-registration-grammar/tracking-live-v1/receipt.json`,
SHA-256 `51d3e771572af8011694356957056b927e16fdc3293fcc19a6550360e3901a82`.
Tracked tabs, ellipsis/justification, mixed/bidi/caret behavior, complete raster
parity and all-target typography remain explicit gates.

### Standards distinction (correction)

The earlier comments described Chromium-compatible trailing tracking as normative
CSS behavior. That was incorrect. [CSS Text 3 section 7.2](https://www.w3.org/TR/css-text-3/#letter-spacing-property)
specifies suppression of spacing at line edges. Chrome 156's measured advances
and center/right positions retain a trailing advance in these fixtures. The live
projection deliberately matches that web baseline for practical parity. Normative
line-edge suppression remains a separate conformance gate; the browser comparisons
do not certify it. Source comments now identify the compatibility behavior, with
no executable behavior change or rewriting of historical receipts.
