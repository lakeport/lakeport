# Extended media conditions in LPCS

Status: 2026-11-17. Implementation contract, not a conformance receipt. The current
Windows oracle's seven media failures include real compiler warnings that omit
orientation, height and aspect queries. Shared C already has supplemental-media
fields, but the native binary cannot currently transport them. This work extends
the actual parser/IR/evaluator; it does not introduce a raw-CSS production fallback.

## Reader-first extension

Header flag64 adds a table **after** registrations, media requirements and supports
programs. There is one20-byte record per encoded rule, in array order, without an
extra count:

```text
mask:u32LE minHeight:f32LE maxHeight:f32LE minAspect:f32LE maxAspect:f32LE
```

The header known-mask becomes127. Existing streams without64 retain their layout.
The writer emits64 only if at least one rule needs these fields/strict comparisons.
Reader code and malformed-input tests land before enabling the isolated producer;
new flagged assets must not be served to clients without this reader. Legacy
native hosts awaiting shared-C adoption remain explicit target gates. No shared
CLI binary, deployment or installed-client compatibility claim follows from a
local probe build.

| Bit | Requirement |
|---:|---|
| 0 | minimum height present |
| 1 | maximum height present |
| 2 | portrait: height >= width |
| 3 | landscape: width > height |
| 4 | minimum aspect ratio present |
| 5 | maximum aspect ratio present |
| 6 | minimum legacy width comparison is strict |
| 7 | maximum legacy width comparison is strict |
| 8 | minimum height comparison is strict |
| 9 | maximum height comparison is strict |
| 10 | minimum aspect comparison is strict |
| 11 | maximum aspect comparison is strict |

Known table bits are0xfff. Width thresholds remain in the existing rule record.
Strict bits require their corresponding presence flags. Absent table values must
be zero; all present values must be finite. Height values may be negative, since
Media Queries4 defines comparisons in the negative range. Aspect bounds must be
nonnegative. Unknown bits, impossible strict/presence combinations, truncated
tables and trailing bytes are refused. Contradictory bounds/orientations remain
representable and match no viewport.

The native `ext_media_flags` storage widens to32 bits in the actual rule and
supplemental parser structures. Existing low bits keep their meanings. No layout,
frame, Core, Java, Swift or Windows host algorithm is edited by these owners.
Consumers recompile against the new header; pinned prior snapshots remain intact.

## Parser and evaluation semantics

Lean `MediaCond` gains height/aspect bounds, portrait/landscape and strictness for
width/height/aspect bounds. Conjunction selects the tighter bound and keeps strict
on equal bounds if either input is strict. Query alternatives remain separate
rules. Min/max prefixes, equality, one-sided and chained range syntax use the same
representation. Supported units retain the documented initial16px em/rem policy.
Unsupported units, math and Boolean combinations stay diagnosed, never dropped
without an inventory entry.

Strict comparisons use comparison bits rather than adding/subtracting0.02px.
Native aspect comparisons stop using a1e-5 expansion. Comparisons operate at the
existing f32 IR/native-viewport precision; this is not an arbitrary-precision CSS
claim. Single-bound and orientation negation can be represented directly; compound
negation/equality complement needs alternatives and remains diagnosed unless
implemented faithfully. Square viewports are portrait.

Finite ratios accept a nonnegative numerator and positive denominator (or an
omitted denominator of1). Ratios with a zero denominator remain an explicit
unmodeled gate unless represented separately. The zero-height viewport behavior
must be tested/documented rather than silently treating it as an unknown height.

For zero-height viewports, comparisons use the cross-product edge convention:
positive width exceeds every finite aspect bound; at0x0 inclusive finite aspect
comparisons hold and strict ones do not. Contradictory bounds fail to match before
this comparison; their stream remains valid. This is a documented native edge policy backed by Chromium's
[ratio evaluator](https://raw.githubusercontent.com/chromium/chromium/main/third_party/blink/renderer/core/css/media_query_evaluator.cc),
not a claim that MQ4 specifies a1/1 ratio for0x0. Normal positive-height comparisons
retain the represented f32 quotient policy above.

Independent acceptance includes actual compiled LPCS, decode/re-encode semantics,
malformed vectors, strict boundaries, equal-bound conjunction, negative heights,
square/portrait/landscape, ratio ranges, nested/alternative conditions and native
computed results for the seven failed gallery cases. GCC/Clang warnings are
errors. Existing CSS/resource suites retain exact-source receipts; no all-target
rendering pass follows from parser or computed-value tests.

The normative reference is [Media Queries4](https://www.w3.org/TR/mediaqueries-4/).
Current failure subjects are pinned by
`/home/ubuntu/.cache/lakeport/tasks/css-oracle-current-triage/triage.json`.
