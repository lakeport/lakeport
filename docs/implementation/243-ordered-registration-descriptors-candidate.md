# Ordered registration descriptors: task candidate

Status: 2026-11-17. **Task-only; not installed in the live parser, reader, header
or shared CLI.** This continues [242](242-registered-property-defaulting-and-typing-gates.md).
The full Tailwind and all-target CSS goal remains incomplete.

## Problem and behavior

The previous compiler selected the first descriptor and removed earlier
registrations before native admission. An invalid later registration could thus
replace a valid earlier one, and valid repeated descriptors could select the
wrong initial value. The candidate preserves both orders and performs admission
in the shared C engine. Invalid registrations do not replace earlier valid ones.
Invalid registered values still use the separate computed-value defaulting rules.

Admission validates represented syntax, initial-value type and computational
independence. Relative font units in typed initial values and variable references
are rejected; absolute math, viewport units and percentages are admitted where
applicable. Universal token streams retain their distinct behavior. Unsupported
valid types/functions remain explicit diagnostics, separate from invalid CSS.
Per-call admitted metadata is private, and resource failure preserves the
published destination and borrowed parent graphs.

The [published Properties and Values API draft](https://www.w3.org/TR/css-properties-values-api-1/#at-property-rule)
and the [October2026 editor's draft](https://drafts.css-houdini.org/css-properties-values-api/#at-property-rule)
differ on descriptor defaults. Actual Chrome156 still requires `syntax` and
`inherits`. The candidate follows that observed deployed behavior; the newer
optional-descriptor and shorthand forms remain an explicit future gate. Browser
vectors and CSSOM results are retained for42 cases. An invalid final initial-value
invalidates its registration, while invalid later syntax/inheritance descriptors
leave earlier valid descriptor values available in the tested cases.

## Reader-first candidate format

Task-only LPCS v1 flag128 adds an ordered descriptor table after the extended
media table. For every registration, encode `descriptorCount:u16 LE`; `0xffff`
means metadata-only, otherwise follow with that many records:

```
propertyStringIndex : u32 LE
rawValueStringIndex : u32 LE
important           : u8       // exactly 0 or 1
```

Empty descriptor blocks and absent descriptor metadata remain distinct. The
maximum descriptor count is65534. Repeated registration names require flag128;
registration order is retained. Flag128 requires flag1 and a nonempty registration
table. The candidate known-mask is255. Unknown bits, indices, counts, truncation
and trailing bytes refuse. Old readers explicitly reject the new flag. No new
writer is installed before consumer verification.

Task `LpCssPropertyDef` appends an owned descriptor array, a count and a presence
bit. Strings borrow the stylesheet table. The stylesheet frees the array; computed
styles retain no temporary metadata pointers. Public checked cascade/sampler
signatures, query DTOs, Core complete props, transport and owning-frame lifetime
contracts are unchanged. Compiler JSON exposes ordered descriptors. Existing
metadata fields remain fallback records, rather than the admitted result when
ordered descriptors are present.

The separate, unimplemented root-identity proposal now reserves flag256. It must
not reuse128. Native separate `html`/`body` semantics are still incomplete.

## Evidence and limits

Task: `/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/`.
Candidate: `candidate-v8/source`. No commits or shared binary replacement.

- Independent byte fixtures, isolated Lean output and the supplemental C reader
  each pass252 assertions for42 browser cases. The original v6 compiler/native
  path failed24 of210 assertions in the first35 cases. The intermediate admission
  change reduced that to16; preserving ordered descriptors closes those remaining
  cases in the expanded fixture.
- The C reader passes367 malformed-file/resource assertions, including every
  proper byte prefix and28 allocation faults. The isolated Lean decoder accepts
  the42 independent fixtures and rejects all nine malformed variants. The old
  reader rejects flag128 with `lpcss.badHeaderFields`.
- Descriptor compute allocation audit passes3093 assertions at2923 fault positions.
  Existing typing allocation audit independently passes41,700 assertions at41,436
  positions on the new source. Both use ASan/UBSan, leaks and stack-use-after-return
  checks; destinations, deep parent graphs and reentrant diagnostics are checked.
- All29 current regression/font suites pass. Defaulting passes674 assertions.
  The typing fixture remains696/697: the exact color-mix token difference recorded
  in242 persists, with no consumer failures in that fixture.
- Strict GCC, Clang and NDK API24 arm64/x86-64 object builds pass. NDK objects do
  not establish linking, APK or device behavior.
- Current owning-frame tests pass without audit/test substitutions, plain and
  ASan/UBSan, using the actual historical generic packet plus a flag128 stylesheet.
  The construction preserves original style rules/keyframes and adds one unused
  registered length to exercise descriptor storage lifetime. The separate42-case
  fixture checks value consumption. This is not a freshly compiled app or a pixel
  parity claim. Motion, FLIP, pinned frames and atomic refusal checks also run.

The first thin full CLI attempt passed28/38 because of two remaining flag
expectations and unavailable runtime/configuration inputs. After setup, a protected
full run passed35/39; its failures included stale SSG output, symlinked docs,
shared-cache write refusal and the MCP build. Its input inventory also detected
three parent-owned source changes. Those failed runs are preserved. Inputs are
being retained, shared-cache writes disabled, and a fresh SPA built against the
selected semantic runtime for a new full run. No full CLI pass is transferred
from the earlier source. The retained-input rerun subsequently passes39/39 with
zero drift across11,243 inventoried source inputs. A fresh SPA build produces a
2,824,847-byte Lean Wasm module. The task uses the current selected semantic
runtime; its derived receipt changes only source paths after verifying identical
source hashes, preserves the original receipt, and makes no new proof claim.

## Whitespace/escape follow-up, still task-only

An additional eight-case browser probe exposed seven failures in v8. Candidate-v9
fixes quoted universal-syntax whitespace, CSS string escapes before syntax
parsing, and boundary comments in initial values. It retains internal token
barriers and quoted content. Unicode replacement expansion, supplementary code
points, continuation handling and the decoding budget have focused checks.
Evaluation-context diagnostic pointers retain stylesheet sources after temporary
admitted values are freed.

V9 C SHA-256 is
`980ec83e55b5ed551545cc3e365d30dee2be10ec52426b3901a083903e99c11c`;
its unchanged descriptor header is
`13f622c04b79f6b2d4b41d85e0265cfcb92bac99210a24344864178083abc17b`.
`candidate-v9/working-receipt.json` binds its own runs:

- Fifty browser subjects:300 assertions pass;52 primitive assertions pass.
- Allocation audits:43,353 typing assertions at43,089 fault positions;
  3709 descriptor assertions at3507 positions;725 root assertions. All pass
  ASan/UBSan, leaks and stack-use-after-return checks.
- All29 regression/font suites and674 defaulting assertions pass. The697-assertion
  typing fixture retains its single exact color-mix token failure.
- Strict GCC/Clang and both NDK object builds pass. Production owning frames pass
  plain and ASan/UBSan on their new source snapshot; no prior frame pass is reused.
- Fresh Tailwind4.3.5 nested and minified output passes492 native comparisons
  against prior browser captures of byte-identical CSS. Actual non-minified
  `--optimize` output has an additional246 comparisons against fresh Chrome156
  captures, including actual hover and a viewport change. These are computed font
  metadata checks, with the existing explicit fractional-weight gate, not glyph
  or image parity. All owned browser tabs were closed.

The CLI writer component remains the v8 source that passed39/39. C9's private
value changes do not change the descriptor ABI, IR or that writer; the separate
C9 native tests are necessary and are not inferred from the CLI pass. Neither
candidate has replaced live source or the shared CLI.

Separate root/body cascade, animation-font dependency recomputation, remaining
registration grammar/trivia/locale cases, target adoption and the original broad
Tailwind diagnostics remain open. Android physical UI is stopped; Apple remains
deferred. Windows fidelity and Pango's320B Fontconfig leak retain their separate
failed gates. No all-platform rendering, full-image, font-face or glyph proof is
claimed by this candidate.

The task-only v10 checkpoint shares the existing animation-fill declaration
selection with the virtual font dependency graph. Registered `2em` now follows
an exact endpoint animation font of30px and computes to60px. Important font
winners, font shorthand, variable values/names, reverse/no-fill cases and font
cycles are included in twelve fresh Chrome156 subjects. Eleven match; fractional
font interpolation remains a failed gate (browser25px/50px, native20px/40px)
and now emits explicit keyframe diagnostics. Live font animation is not claimed.

V10 C SHA-256 is
`119071a9333711bc246b82dd51c236978b8edee7cdf65ca049bde5b5d2df6a1b`;
the descriptor header remains `13f622c…`. Its separate
`candidate-v10/working-receipt.json` records2801 new animation allocation checks,
43,353 typing allocation checks,3709 descriptor allocation checks and725 root
allocation checks, all passing with sanitizer/resource preservation checks.
All29 regression/font suites,674 defaulting checks, strict GCC/Clang and both
NDK object builds pass. The existing exact color-mix token failure remains.
Fresh production owning-frame plain/sanitized tests pass against their recorded
current Core/layout snapshot. Fresh real Tailwind4.3.5 nested/minified output
passes492 computed-font comparisons against byte-identical browser-pinned CSS.
This is neither a new glyph/image pass nor promotion of the candidate to live
source. V8 writer and v9 native receipts remain independently scoped.

Root identity has a separate task-only reader/matcher foundation at
`/home/ubuntu/.cache/lakeport/tasks/css-registration-grammar/root-reader-v1`.
Flag256 distinguishes HTML/body selector codes and CSS query roles without a
new Core transport tag or checked cascade signature.235 focused checks pass
under sanitizers and strict GCC/Clang; v10 fails12 of those same checks. This
does not yet implement root-unit/UA semantics, CLI emission/preflights, mixed
type/`:root` constraints, owning root boxes or rendering. Frame/layout owns root
construction/lifetime; CSS owns identity/matching/root units. Its recorded
receipt is a foundation gate, not an all-target adoption or production seal.
