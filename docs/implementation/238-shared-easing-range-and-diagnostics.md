# Shared easing parser, integer limits and diagnostics

Status: 2026-11-17. Sealed native C checkpoint, not complete animation or
all-platform rendering conformance. This follows the media source in
[237](237-extended-media-verification.md). Public C structures, signatures and
the LPCS format are unchanged.

The old animation parser narrowed a positive CSS `steps(2147483648, end)` count
into negative int32 while checked compute and sampling returned success. The
reproduction also sampled opacity 0 at 500ms. Transitions already checked this
representation bound; animations and keyframes did not.

Animations, keyframe easing and transitions now use one token-aware easing value
parser. Literal counts accept a positive signed/unsigned decimal CSS integer
through INT32_MAX. Larger positive integers produce explicit checked resource
refusal before narrowing. This is a native representation limit, not an assertion
that the CSS syntax is invalid. Counts with fractions, exponents, suffix junk,
zero or a negative sign are invalid literals. The jump-none minimum remains2.
The grammar and output definitions come from [CSS Easing1](https://www.w3.org/TR/css-easing-1/#step-easing-functions)
and [CSS Values4 integers](https://www.w3.org/TR/css-values-4/#integers).

Literal animation easing uses the existing shared validator before winner
selection. Invalid literals leave earlier valid declarations in force; invalid
winning substitutions take unset semantics and do not revive lower values.
Comments around easing tokens and arguments remain trivia, while comments between
digit tokens do not join them. Runtime custom-property values are covered, not
only compiler-cleaned CSS. Known unmodeled functions such as linear() and timing
math emit source-linked unsupported diagnostics in the actual animation metadata
prepass or keyframe sampler. Their native fallback is still a fallback, not
implemented easing support. Generic variable allocation messages no longer
mislabel an already-reported range/resource refusal; legacy context-free failures
remain visible.

## Exact source and evidence

Frozen source: `/home/ubuntu/.cache/lakeport/tasks/css-animation-timing-safety/candidate-v5/source`.
Receipt: `candidate-v5/receipt.json`, SHA-256
`464731a0e432560e36367dfc0aabbd11d32addf06cf2d0568f3aeea7652289a2`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `9a386c795e8116019df9f24dbc8fe76554baf05a835d7544d24191bb5a29e956` |
| unchanged `lpcss_native.h` | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |
| unchanged precision kernel | `f067d001e194a02121603fb6c450a7a743a1f161e8d4e697481a3f848368bca7` |

Only the C implementation was advanced in the checkout, by atomic replacement
after checking its prior hash. `candidate-v5/live-binding.json` records that
installation. The media snapshot remains unchanged for earlier platform receipts.
No CLI binary, Core, semantic decoder, layout, frame, platform adapter or app
source was changed by this module.

- 131 focused assertions pass under GCC ASan/UBSan with leak and stack-use-after-return
 checking. They cover exact rule/keyframe references, preserved owning destination
 graphs, preserved sample/resolved outputs, INT32_MAX, large counts, literals,
 substitutions, comments and explicit unsupported easing diagnostics.
- The actual durable runner is `linux/tests/run_css_animation_timing_limits_test.sh`.
 `durable-final/` binds its copied source, actual LPCS input and commands; all 131
 assertions pass with empty stderr.
- All 19 unchanged ordinary CSS suites pass. The seven unchanged checked-resource
 suites pass 1252 compute, 233 sampling, 8 resource provenance, 14 compute-budget,
 9 sampling-budget, 1642 CSS-wide ownership and 2897 transition-allocation checks.
 Counts grew as the shared parser introduced additional reachable allocation
 positions; no assertions were removed. The receipt records the reused unchanged
 pure/wire objects and their pinned source hashes; the durable and frame runs
 compile their complete relevant C closures afresh.
- Strict GCC and Clang object compilation pass with `-Wall -Wextra -Werror`.
 Android NDK28.2.13676358/API24 strict object compilation passes for arm64 and
 x86-64. This is not an APK/JNI/device execution claim.
- Current production owning-frame lifetime, all-eight-property transitions, FLIP,
 at-rest, refusal and paint-fact tests pass plain and ASan/UBSan with this C source
 pinned: `frame-boundary-v5/run-20261117T121204-203191/`.

The original 47/107 failing baseline and the intermediate comment/prepass-warning
failures remain on disk. The focused source expanded to 131 assertions as those
cases were added; the final source and fixture are frozen by the durable runner.
An intermediate candidate passing older controls is not a final-source receipt.

## Remaining gates

Piecewise linear(), easing math, multiple-animation composition and broader
animation shorthand grammar remain incomplete. The scalar animation model still
needs a full list representation and owning-frame composition contract; this
checkpoint does not advertise list support. Unmodeled easing uses a diagnosed
native fallback, which callers may reject through their unresolved-CSS policy.
This is not a proof of every property/effect being sampled or painted.

Fresh target receipts must bind the new C source. Parent Android adoption and
older Linux/Windows paint receipts retain their own source boundaries. Android
physical UI is stopped/unknown after the reported device-helper failure; Apple
adoption remains deferred in the current coordination scope. The current Windows
oracle failures and the remaining Tailwind/CSS consumers remain open.
