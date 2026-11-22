# Native absolute length units

Status: 2026-11-17. Bounded shared-C value support, following the font source in
[239](239-native-font-shorthand-and-weight-verification.md). Public headers,
checked signatures and LPCS encoding are unchanged.

The common length parser now resolves all CSS absolute units: px, in, cm, mm, Q,
pt and pc, case-insensitively. Ratios follow
[CSS Values4](https://www.w3.org/TR/css-values-4/#absolute-lengths):1in=96px,
1cm=96px/2.54,1mm=96px/25.4,1Q=96px/101.6,1pt=96px/72 and1pc=16px.
Results remain CSS pixels. Native density is applied by the existing later
projection; this does not assert that a displayed CSS inch measures a physical
inch on a device.

All consumers of the existing common length parser receive these units,
including ordinary lengths, mixed calc/min/max/clamp expressions, substituted
custom properties and font shorthand. Capability evaluation uses the same
parser. Conversion of a finite parsed number beyond the native float range
produces checked resource refusal with original declaration provenance and
preserves the destination graph. This also checks overflow when the existing
relative-unit conversion multiplies a number by its resolved context.

## Source and verification

Frozen source:
`/home/ubuntu/.cache/lakeport/tasks/css-absolute-lengths/candidate-v1/source`.
Receipt: `candidate-v1/seal-receipt.json`, SHA-256
`61b15d75555c6cd6db03af9d26f7a0f6a601fa20bf8629c93ad8e0492350ea3c`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `cd910e35e368f80dfceba4d7715f5c6fef41f524e83e0a9c5a9227b5955c6286` |
| unchanged public header | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |

Only C advanced live, by checked atomic replacement at13:44:22 UTC. The source
includes239; its older source-bound receipts remain historical. No shared CLI,
Core, layout, frame, host or app file changed in this module.

- Actual isolated CLI output retains32 rules with zero compiler warnings.
  The independent fixture and durable runner are
  `tests/fixtures/css-values/absolute-lengths.css`,
  `linux/tests/css_absolute_lengths_test.c` and
  `linux/tests/run_css_absolute_lengths_test.sh`.
- All297 assertions pass under ASan/UBSan, leak and stack-use-after-return
  checks. The identical fixture/test has159 failures on the prior font source.
  Cases cover all units, uppercase units, calculations, variables, capability
  queries, font/margin/padding consumers, three density/font-scale settings,
  negative-literal admission and overflowing conversion preserving an owned
  destination.
- Strict GCC/Clang compilation passes. Both NDK28.2.13676358/API24 arm64/x86-64
  strict object builds pass; these are not linkage/JNI/device receipts.
- All19 ordinary CSS suites and seven resource suites pass, as do377 primary,
  577 supplemental and1725 allocation font assertions and131 easing assertions.
  Regression runs use freshly built current pure/wire objects. The initial
  source guard refused old cached objects. Ten subsequent test links required
  the parent's extracted `json_mini.c`; only those failed builds were repeated
  with that current module linked. Original refused/failed logs remain retained.
- Production owning-frame lifetime, all-eight-property transitions, FLIP,
  atomic refusal and paint facts pass plain and sanitized:
  `frame-boundary/run-20261117T134034-251820/`. Its full source manifest pins the
  current parent layout/frame/Core rather than transferring earlier results.

Glyph-relative ch/ex/cap/ic and related units still need actual font metrics;
this implementation does not substitute guessed pixel ratios. General math
grammar, nonfinite arithmetic beyond converted-unit overflow, media-query unit
parsing and all-target rendering are separate gates. Windows oracle failures,
Android physical UI unknown and deferred Apple adoption remain unchanged.
