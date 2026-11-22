# Container size queries on native targets

Status: 2026-11-18. Implemented in the CSS parser, the `.lpcss` encoder/decoder,
the shared native C reader/cascade, and native layout. Verification evidence is
listed below. This is not a full CSS Conditional 5 conformance claim; the open
gates are listed at the end.

## What Tailwind v4 emits

`@container` sets `container-type: inline-size`. `@container/name` uses the
shorthand `container: name / inline-size`. Variants such as `@sm:`, `@md:`,
`@max-md:`, `@sm/name:` and arbitrary `@min-[…]:` emit
`@container [name] (width >= Nrem)` in unoptimised output. The optimised output
uses Lightning CSS spellings: `(min-width: Nrem)` and `not (min-width: Nrem)`.
Before this change, the native path skipped every such rule ("at-rule not modeled
natively"). Only the browser applied them.

## Parser and IR

`@container [<name>] <condition>` is parsed in both flattened and nested
(`.x { @container … { … } }`) input. The condition is a conjunction (`and`) of size
features, or `not` applied to one feature. Supported features:

| Feature | Axis | Container type required |
|---|---|---|
| `width`, `inline-size` (incl. `min-`/`max-`, range and double-range syntax) | 0 | `inline-size` or `size` |
| `height`, `block-size` | 1 | `size` |
| `aspect-ratio` (`a/b`) | 2 | `size` |
| `orientation: portrait \| landscape` | 3 | `size` |

Lengths keep their unit: px, rem (root font size) or em (the query container's
computed font size). Nested `@container` blocks conjoin, and each query selects
its own container (at most 8 queries per rule, 16 atoms per query).

These forms are explicit kept-for-web compiler diagnostics, never silent drops:

- `or`
- query lists (`a (…), b (…)`)
- `not` over more than one feature, or over a double range
- `style()` and `scroll-state()`
- other units (`vw`, `cqw`, `ch` and so on)
- reserved names (`none`, `and`, `or`, `not`, `default` and CSS-wide keywords)
- a name with no condition
- `@keyframes`, `@property` and `@layer` establishment inside a container query

`NativeRule.containers : Array ContainerQuery` holds the conjunction. Each atom has
an axis, an op (`>=`, `>`, `<=`, `<`; for orientation, portrait or landscape), a unit
and an f32 value.

## `.lpcss` extension: header flag 512

The flag is set only when at least one rule has container queries. Stylesheets
without them are byte-identical to before. The table follows every earlier
optional table, after flag 64 extended media. It also follows the decoder-only
flag 128 descriptors; a future writer that emits 128 must keep this order. There
is one record per rule:

```text
count:u8 (0..8)  then per query:
  nameIndex:u32LE (FFFFFFFF = unnamed)  atomCount:u8 (1..16)
  atomCount × { axis:u8 (0..3)  op:u8 (0..3)  unit:u8 (0..2)  value:f32LE }
```

The value must be finite. Aspect ratio and orientation use unit 0, and aspect
ratio is non-negative. Orientation uses op 0 or 1 and value 0. A name must be a
non-empty string-table entry. Both readers enforce the same rules and fail closed:
the Lean decoder (`LpCss.decode` and its round-trip verifier) and the shared C
`lpcss_parse`. Flag 1024 and above are still rejected.

`LpCss.nativeReaderFlags` (`0x027F`) is now the single definition of what the
native C reader admits. The Linux/desktop, iOS and Android packagers previously
each hard-coded `0xFF80`. They now all call `LpCss.nativeReaderAccepts`. The
decoder-only flags 128 and 256 are still refused at packaging.

## Native semantics

- **Properties.** `container-type` (`normal | inline-size | size`) and
  `container-name` (`none | <custom-ident>+`) are non-inherited computed fields.
  The shorthand `container: <name> [/ <type>]` expands to both. Names resolve to
  stylesheet-owned strings; a name absent from the string table can never be
  queried, so it is not stored. Other `container-type` values (for example
  `scroll-state`) produce an `unsupported-lowering` diagnostic.
- **Container selection.** For each query, the engine walks the element's
  inheritance-parent chain; a pseudo-element's chain starts at its originating
  element. It takes the nearest ancestor that is a query container, whose type
  covers every queried axis, and whose names include the query name if one is
  given. If no container is found, or it has no laid-out size yet, the query is
  unknown and the rule does not apply.
- **Containment.** For `inline-size` and `size`, intrinsic inline size is
  computed as if the container were empty. For `size`, the auto block size is
  also computed as if empty. Children still lay out and can overflow, as in
  browsers.
- **Layout passes** (`construct_with_containers` in `layout_native.c`). This
  applies only when the sheet has container rules. Silent probe passes run the
  full cascade and layout, starting from "no sizes known". After each pass the
  engine records every container's content box by mirror id. When a pass
  reproduces exactly the sizes it was given, a final reporting pass builds the
  published candidate. Diagnostics, frame report counts and strict-policy
  refusal therefore happen exactly once. Each pass is an independently owned
  candidate, so no layout ledger memory is reused. Probes always run checked
  with a silent sink. Containment keeps each container's size independent of its
  own descendants, so convergence normally takes nesting depth + 1 probes. After
  8 probes without convergence, every container receives an `approximation`
  diagnostic. Permissive mode publishes the last-pass sizes; strict mode refuses
  with `LP_NATIVE_CSS_POLICY_REJECTED` and leaves the destination unchanged.
- **Android projection.** The new `LpComputedStyle` fields are projected through
  JNI. `tools/generate-frame-projection.py` now handles fixed arrays of borrowed C
  strings as String-or-null arrays. Previously it emitted an invalid single-string
  copy for them.

Web is unchanged: the browser evaluates the same CSS.

## Verification (task `css-container-queries-v1`)

- Lean: new registered test `css.container_queries` covers parsing, unsupported
  forms, round trip, the byte-stable legacy header, truncation and an unknown
  flag. The CSS group passes 22/22; the LPCSS and utilities groups pass.
- Real Tailwind 4.3.5: the broad fixture compiles the container rule in both
  modes, and diagnostics drop from 69 to 68 per mode. The container specimen
  (`app/cq-parity`) yields 57 rules in both modes, every container rule is
  lowered, and there are no container diagnostics.
- Shared C: `tests/css_container_query_test.c` (101 checks) covers named and
  unnamed selection, ineligible axes, em/rem, `inline-size` and `size`
  containment, zero-height aspect/orientation, a three-level dependency chain,
  exactly-once diagnostics, forced non-convergence with strict refusal, the
  unchecked entry point, and reader truncation and flag rejection. It passes:
  - Linux gcc, plain and ASan/UBSan
  - Windows MSVC, plain and ASan
  - macOS arm64 `xcrun clang`, plain and ASan/UBSan (Xcode 26.6)
- Compile and link checks pass with warnings as errors: iOS device, iOS
  simulator and macOS arm64; Android NDK arm64 and x86_64 API 24 shared links
  with the regenerated JNI projection; the Linux host JNI library.
- Regressions: 33 registered Linux runners give identical results on the
  candidate overlay and the live tree (20 pass in both). The 13 failing in both
  have unchanged signatures: missing arguments or environment variables,
  existing link gaps, and the known Fontconfig leak.
- Web/native parity: the real app was built for Linux and for compiled-Lean Wasm
  web. The native headless PNG was compared with Chrome 158 at DPR 2,
  box-downsampled, full image, no exclusions, at 640×520 and at 360/640/900×700
  with a fluid container. Every image matches with max channel error 1 and 0
  pixels over tolerance 2.
- Full `lakeport test` with the candidate CLI on the overlay: 39/41.
  `mcp.protocol_docs_and_registry_unit` failed only because the overlay's
  symlinked `docs` lies outside the overlay root; it passes against the real repo
  root. `mcp.stdio_gateway_and_live_http_e2e` timed out waiting for its dev
  server in both runs. Another lane held the shared compile locks throughout, and
  this test launches the shared CLI rather than the candidate. It remains
  **unknown**, not a pass.
- Promoted to live (receipt `css-container-queries-v1/receipt.json`). On the live
  tree the registered runner passes 101/101 plain and sanitized, and
  `generate-frame-projection.py --check` passes. The shared CLI was then
  rebuilt from the current tree and published as `f424fb34`, replacing `e451`
  (receipt `css-shared-cli-publish-v1/receipt.json`, backup kept). That CLI
  passes 40/41 tests. The one failure is the MCP live e2e cold-cache timing gate,
  which `e451` fails the same way. The published CLI emits flag 512 for real
  Tailwind container utilities.

## Gates (open)

- Container query units (`cqw`, `cqh`, `cqi`, `cqb`, `cqmin`, `cqmax`), `style()`
  and `scroll-state()` queries, `or`, query lists, and compound `not`.
- Writing modes are not modeled: inline-size is treated as width and block-size as height.
- Size containment covers auto sizing in block, flex and grid as implemented by
  the shared engine. Other containment effects of `contain` are not modeled.
- The pass driver costs at least two probes plus one reporting pass whenever the
  sheet has container rules. No incremental invalidation yet.
- No Android device/APK, iOS/macOS app UI, or Windows HWND run of a
  container-query app. Those targets were verified by shared-C execution and
  compilation only. The Android Java owning-frame suite does not compile at
  present (`MirrorFixture` and the wider test tree, pre-existing in live) and
  could not be run.
