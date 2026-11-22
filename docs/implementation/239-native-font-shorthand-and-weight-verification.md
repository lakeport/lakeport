# Native font shorthand and represented weights

Status: 2026-11-17. Bounded shared-C implementation and verification, following
[238](238-shared-easing-range-and-diagnostics.md). This is not font-face,
glyph-rendering or all-target CSS conformance.

Ordinary `font` now participates in the existing cascade as five modeled
longhands: family, size, weight, style and line-height. Optional normal/italic
style and normal/bold/numeric/relative weight precede the required size, optional
slash line-height and family list. Quoted, multiword and comma-separated families
remain owned strings. Omitted modeled components reset to their initial values.
Source order, layers, important declarations, CSS-wide keywords, inheritance and
variable substitution use the same winner machinery as longhands. Invalid
literals leave earlier declarations in force; invalid winning substitutions take
unset semantics without reviving lower declarations.

Integer weights from1 through1000 are represented. Relative bolder/lighter use
the CSS Fonts4 inherited-weight table, including unchanged endpoint ranges.
Fractional weights are valid CSS but cannot be represented by the current integer
field: they produce an unsupported diagnostic and native inherited fallback,
never truncation. Valid unmodeled shorthand forms reserve all five modeled slots
at their actual cascade priority, with source-linked unsupported diagnostics.
Later longhands can replace individual components. A completely overwritten
unsupported shorthand produces no winning warning. System fonts, variant,
stretch, angled oblique, math and escaped forms remain explicit gates.

`@supports (font: ...)` uses this same parser: represented forms are true,
invalid forms false, and valid unmodeled forms unknown. Checked allocations own
tokens and strings. Limits of1MiB raw shorthand,64 nested functions and65536
top-level tokens cause resource refusal while preserving the destination graph.
These are implementation bounds, not CSS grammar restrictions.

## Source and evidence

Frozen source:
`/home/ubuntu/.cache/lakeport/tasks/css-font-shorthand/root-candidate-v1/source`.
Seal receipt: `root-candidate-v1/seal-receipt.json`, SHA-256
`1c73f8ad6590cd3e3b9a222c086f4a3904f44010c0281d4d726193abd4c2885c`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `4803478c724cfe3872381ce992eb882fec96e6ec3b15647a046ebc6beedb1714` |
| unchanged public header | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |
| unchanged precision kernel | `f067d001e194a02121603fb6c450a7a743a1f161e8d4e697481a3f848368bca7` |

Only the C implementation advanced live at13:33:33 UTC, after checking the prior
238 source hash. `live-binding.json` records the atomic replacement. No shared
CLI, Core, layout, frame, transport, host or app source changed in this module.

- Independent durable matrix:272 assertions, strict GCC/Clang compilation and
  ASan/UBSan with leaks and stack-use-after-return checks. Its old-source baseline
  has81 failures. Owner primary377 and supplemental577 checks also pass.
- Exhaustive allocation tests:1654 fault positions across22 families,1725
  assertions, preserved destinations/parents and no retained allocations.
- All19 ordinary and seven existing resource suites pass. Two obsolete tests
  requiring ordinary fonts to stay unsupported were replaced with exact positive
  computed-field assertions; their original sources and failures remain retained.
- The first aggregate accidentally supplied the smaller primary fixture to the
  supplement-family allocation test and records six failures. The same executable
  with the correct supplement input passes1725. The failed aggregate was retained;
  the seal links the corrected log instead of rewriting it.
- Strict GCC, Clang and Android NDK28.2.13676358/API24 arm64/x86-64 object builds
  pass with `-Wall -Wextra -Werror`. NDK object compilation is not APK/JNI/device
  execution.
- Production owning-frame lifetime, all-eight-property motion, FLIP, atomic
  refusal and paint-fact suites pass plain and sanitized against the current
  parent layout source `5b5865a3296b52d0ec66cd2c9afae5fe5e1c35f93975450043a81d12ee43552e`.
  Evidence: `root/frame-boundary/run-20261117T132458-241514/`.
- Real Tailwind4.3.5 nested and optimized font fixtures pass492 metadata checks
  against browser values over base, hover and narrow viewport states. Each mode
  retains33 rules,78 declarations and all11 requested utility references. The65
  preflight compiler warnings remain inventoried. Fractional450.5 differs from
  native inherited500 with exact unsupported provenance. Official Tailwind
  `font-[bolder]` emits a family, not a weight; the fixture preserves that behavior.
  Receipt: `/home/ubuntu/.cache/lakeport/tasks/tailwind-font-conformance/receipt.json`,
  SHA `8843e334f43c0d2f3de99874e3aee4d97495a9012b83afa405ab372c446d3a65`.

The original declaration audit in [225](225-native-declaration-admission-audit.md)
remains historical. Its ordinary-font gap is addressed by this checkpoint;
unrepresented reset-only font properties, font discovery, shaping, face selection,
variable fonts and actual glyph/layout/paint parity remain open. Android physical
UI remains stopped/unknown, Apple adoption deferred, and current Windows oracle
failures remain gates. Neither metadata agreement nor a parsed family string
establishes native face availability or complete Tailwind support.
