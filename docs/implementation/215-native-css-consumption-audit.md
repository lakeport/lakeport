# Native CSS declaration consumption audit

This audit follows [134](134-cross-platform-css-cascade-and-native-styling-design.md),
[136](136-lpcss-v1-and-styled-wire-contract.md), and the real compiler receipts in
[213](213-tailwind-v4-native-coverage.md). It inventories a gap after successful
CSS parsing: a declaration can remain in LPCS while having no native consumer.
It does not change D13 or establish cross-target visual parity.

## Reproducible inventory and evidence boundary

Run the standard-library-only tool against a directory produced by the real
Tailwind audit:

```sh
python3 packages/lakeport-cli/tests/native_css_consumption_audit.py \
  --input-dir /home/ubuntu/.cache/lakeport/tasks/css-media-v2/broad \
  --output /home/ubuntu/.cache/lakeport/tasks/css-consumption-audit/inventory.json
python3 packages/lakeport-cli/tests/native_css_consumption_audit_test.py
```

The JSON enumerates every retained rule/declaration index, raw property/value,
selector chain, conditions, target classification, source evidence line/anchor,
and source/input hashes. Compiler `origin`, when available, is authoritative for
the rule. Declaration locations are token-pair candidates, explicitly ambiguous
when multiple source occurrences have the same tokens. This is necessary because
older compiler JSON has no origin, and even a rule origin is not a declaration
span. All declarations in the two inspected output modes have location candidates.
The tool never promotes a registry entry or a dispatch literal to proven support.

`--strict` fails on this unresolved inventory, including values whose consumer has
only static evidence. This audit is separate from the parser's skipped-rule gate.
A separate compiler build receipt must bind input JSON to compiler source; the
inventory does not infer that binding from a newer working tree. Hashes pin the
native sources actually inspected, which may change during ongoing implementation.

At the inspected 94-rule media-vector fixture, the counts are:

| Mode | Retained declarations | Custom-property storage | Linux: no C consumer found | Windows: no consumer found | Android / iOS / macOS: explicit no-effect | Android / iOS / macOS: absent registry |
|---|---:|---:|---:|---:|---:|---:|
| Nested | 206 | 65 | 38 | 30 | 16 | 16 |
| Optimized | 218 | 65 | 50 | 42 | 16 | 28 |

Counts are declaration instances, including repeated vendor forms. Remaining
instances have candidate-only static consumer evidence, with value, cascade,
layout, rendering and motion still unverified. Custom-property storage is not
rendering support: its value must reach an effective consuming property. The
older 86-rule fixture had 198/210 declarations; its separate inventory is retained
without rewriting those prior inputs.

Receipts are in `/home/ubuntu/.cache/lakeport/tasks/css-consumption-audit/`;
`media-v2-consumption.json` inventories the 94-rule inputs. The earlier inventory
is `/home/ubuntu/.cache/lakeport/tasks/css-tailwind-audit/native-consumption.json`.
Neither is a complete utility census: these are the actual broad specimen inputs.

A fresh audit of the 101-rule placeholder-era specimen is retained at
`/home/ubuntu/.cache/lakeport/tasks/css-color-validation/consumption.json`.
It maps all 220 nested / 232 optimized retained declarations to source candidates.
There are 67 custom-property storage entries per mode. The remaining static
classification still finds 38 / 50 instances without a shared-C consumer on
Linux, 30 / 42 on Windows, and 16 explicitly no-effect entries plus 16 / 28 absent
registry entries on each mobile/Apple target. These are refreshed static counts,
not executed declaration-support results. The runtime diagnostic follow-up below
changes reporting of the ignored-property registry, not these effect counts.

## Runtime diagnostic follow-up (2026-11-16)

Android and shared Apple resolvers now include recognized-but-no-effect
properties in `unsupportedProperties`, alongside unknown property names.
Resolver construction emits one sorted, deduplicated stderr warning for a
nonempty set. This makes stylesheet load and replacement expose missing effects
such as backdrop filters, perspective and font features; supported declarations
and custom-property storage alone do not cause a warning. The set inventories
all rules, including currently inactive conditions. Warnings describe missing
native property support, not whether a particular rule currently matches.

The warning does not implement those effects or prove every recognized
property/value has a working painter. Property-name warnings still omit original
source locations, raw values and conditions; the audit JSON preserves retained
declaration/rule references separately. Shared-C runtime diagnostics and broader
value-specific capability reporting remain open work.

Current-source frozen Android compilation passes `javac --release 11 -Werror`,
428 cascade checks, production D8 at min API 24 and the API compatibility check
(1,003 framework references; no reported problems). Captured stderr includes
the formerly suppressed no-effect names. The four consumption-audit tests pass
with refreshed evidence anchors. Receipts are under
`/home/ubuntu/.cache/lakeport/tasks/css-unsupported-diagnostics/`.

An executed Android probe also loads the actual nested and optimized 101-rule
Tailwind specimens. It reports 18 / 20 distinct unsupported names covering
32 / 44 retained declaration instances, respectively, in one warning line per
stylesheet. These instance counts agree with the static audit's no-effect plus
absent-registry entries. The probe preserves raw values and rule/declaration
indices in its JSON; it does not establish matching or painting support.

On linked `macos-vm` with Xcode 26.6, a fresh closure of 27 current production
CSS/Layout/SharedContracts Swift files passes 32 tests and an iOS 16 simulator
SDK compilation. This closure excludes Wire, Session, UI and CLakeportLP2; it
does not reuse the retired C shim. One combined document/Wire placeholder test
is explicitly omitted from the staged test copy, while the pure placeholder
tests and the new unsupported-property test run. Exact stderr probes confirm
one resolver produces one sorted warning, two resolvers produce two, and a
supported-only stylesheet produces none. Both actual Tailwind specimens match
Android's 101 rules, 18 / 20 unsupported names and 32 / 44 declaration instances,
with one exact sorted warning each. These are shared Apple resolver results,
not whole UIKit/AppKit renderer or application verification. The receipt records
the original and staged source closures separately.

The separate whole-application check finished with 74 StyledView Lean errors,
beginning with unknown `ViewApi.ElementProps`; waiting for the existing shared
compiler lock did not resolve the source/compiled-contract integration failure.
This remains distinct from the resolver and API compatibility results.

## Concrete native gaps

Android `css/CssProperties.java` and Apple `CSS/CssProperties.swift` have an
`IGNORED` registry explicitly described as “without native effect.” Actual
retained properties in it include `backdrop-filter`, `-webkit-backdrop-filter`,
`perspective`, `font-feature-settings`, `font-variation-settings`, `tab-size`,
`resize`, `-webkit-box-orient`, `-webkit-text-size-adjust`, and
`-webkit-tap-highlight-color`. The original `CssCascadeResolver` excluded these
entries from its unsupported-property set. The diagnostic follow-up below removes
that exclusion; it does not implement their effect.

Actual retained properties absent from those mobile/Apple registries include
`filter`, `mask-image`, `mask-composite` and vendor mask forms, `container-type`,
`field-sizing`, `text-wrap`, `transform-style`, and `font` shorthand. The native
resolver can report an unsupported-property name, but that set loses original
source locations, raw values and per-rule conditions. Compiler success does not
establish that these declarations were used.

Linux and Windows share `linux/lpcss_native.c`; their rendered behavior is still
separate. The shared source has no property consumer candidate for the filter,
mask, perspective, text-wrap, field-sizing and container-type families. Static
absence is conservatively marked as requiring runtime confirmation. Windows has
an independent transition metadata reader in `windows/render_d2d.cpp`; absence
from the C computed-style dispatch alone would falsely classify its transitions.
No corresponding `transition-*` reader was found in the Linux host/style source.
Apple and Android renderers explicitly select opacity, transform and background
color transitions. Individual `translate` / `rotate` / `scale` style parsing does
not demonstrate interpolation of each individual property. Clock-driven traces
and property-specific tests remain necessary.

There are also concrete value differences behind recognized properties:

- Shared C length parsing has no `ch` unit branch. `max-width:65ch` is retained but
  remains the default unconstrained maximum in the executed probe. Android and
  Swift implement `ch` as `0.5em`, which is an approximation to the actual font
  zero advance and is not equivalent to browser font metrics.
- C display dispatch does not consume `display:-webkit-box`. Android and Swift
  map it to ordinary block. Legacy line-clamp layout needs separate evidence;
  accepting the clamp property alone does not establish the combined behavior.
- The transform parsers implement a 2D operation set. `rotateX(12deg)` has no
  executed C transform, whereas the 2D rotate control does. Retaining
  `transform-style:preserve-3d` or a perspective token does not implement depth.
- Logical aliases are explicitly for `horizontal-tb` / LTR. A logical alias entry
  is not evidence for RTL or vertical-writing layout.

## Executed numerical probe

The durable `native_css_value_probe.c` checks the public C cascade API with
isolated values and the actual emitted optimized LPCS artifact. The runner copies
its source closure, records hashes, and compiles the copies with ASan/UBSan:

```sh
python3 packages/lakeport-cli/tests/run_native_css_value_probe.py \
  --lpcss /home/ubuntu/.cache/lakeport/tasks/css-tailwind-audit/broad/optimized.lpcss \
  --output /home/ubuntu/.cache/lakeport/tasks/css-consumption-audit/pinned
```

The first executed observation showed `max-w-prose` with maximum kind `NONE`,
`line-clamp-3` on a span still `INLINE`, and `rotate-x-12` with zero transforms.
The controls `max-width:65px` and `rotate(12deg)` produced a 65px maximum and one
transform. Actual emitted `rotate-6` also produced one transform. These are Linux
numeric observations; no Windows execution, text clipping or image parity follows.
The pinned runner receipt must be consulted for the current exact source subject.
The probe asserts positive controls and reports changing limitations rather than
asserting that missing features must remain missing.

## Proposed shared diagnostic contract

The minimal shared authority should live in
`packages/lakeport-style/LakeportStyle/NativeFeatures.lean`, with a generated,
versioned manifest consumed by the CLI and generated native lookup tables. This
is a proposal, not an implemented contract. Keep the following concepts separate:

1. **Normative feature definition:** stable feature ID, property/selector/condition
   grammar, CSS meaning, inheritance/initial behavior and dependent feature IDs.
2. **Per-target implementation capability:** engine version, accepted value
   grammar, known approximations, renderer/layout/motion consumers and capability
   negotiation ID. Platform inapplicability requires a written semantic reason;
   presence in today's ignored list is insufficient.
3. **Evidence:** exact source/build hashes and separate parser, evaluator, layout,
   motion and rendered-conformance receipts. A capability declaration does not
   automatically pass any evidence gate.

A compilation diagnostic should use a shared schema such as:

```json
{
  "schema": "lakeport.native-css-diagnostic.v1",
  "stage": "native-consumption",
  "code": "native.property.unimplemented",
  "target": "android",
  "ruleIndex": 42,
  "declarationIndex": 1,
  "ruleOrigin": {"path": "app.css", "line": 200, "column": 3},
  "declarationOrigin": {"path": "app.css", "line": 201, "column": 5},
  "property": "backdrop-filter",
  "rawValue": "blur(var(--blur-sm))",
  "disposition": "retained",
  "status": "specified-unimplemented",
  "requiredFeature": "css.paint.backdrop-filter.v1",
  "conditions": [],
  "evidence": []
}
```

Statuses must distinguish `specified-unimplemented`, `unsupported-value`,
`approximation`, `platform-inapplicable`, and `unknown`, alongside implemented
capabilities with their exact evidence status. Preserve `retained` separately
from actual `skipped-rule` or `skipped-condition` diagnostics. A property with a
consumer but an unimplemented value form must not disappear into a successful
property-name registry match.

The CLI should report all requested target results; `compile-lpcss --target`
can scope the gate while a target-neutral compile emits the matrix. Native Build
must evaluate the selected target and return a separate `native_consumption`
record and gate, preserving existing `flat.skipped` counts for their actual
meaning. Stable rule/declaration source spans should be carried through
flattening and binary sidecars; deduplicate presentation by span/target/code,
not by property name. The manifest hash and engine capability version belong in
build receipts and native package metadata.

Unknown capability or specified-but-unimplemented behavior leaves the native
coverage gate incomplete/failed. An intentional platform-inapplicable feature
still emits an explicit record with its reason; suppressing diagnostic noise is
not a correctness argument. Whether an application accepts an inapplicable
browser-only decoration is an explicit target policy, not a global silent skip.
A dynamic `var()` is not intrinsically unsupported: the feature contract may
support deferred substitution, but the actual result must run through the same
value grammar with source-associated runtime rejection/invalid-value handling.
Do not replace CSS's specified invalid-at-computed-value behavior with an
unrelated “unsupported feature” classification.

## Next modules and stable boundaries

The highest-value independent modules, after agreeing their shared contracts,
are:

- **Consumption registry and diagnostics:** close the present silent-drop gap
  before claiming any broader utility success. Use the registry for both native
  admission and compiler diagnostics, with execution receipts tracked separately.
- **Value grammar and layout/typography:** font-metric `ch`, legacy line-clamp
  display interaction, logical direction/writing mode and `text-wrap` need
  computed-value and layout tests at controlled fonts and sizes.
- **Painting/compositing:** filters, backdrop sampling, masks and blend/composite
  semantics need renderer-specific surfaces, clipping, stacking and image tests.
- **3D transforms and motion:** preserve transform matrices/depth rather than
  degrading them to decomposed 2D values; define individual-property interpolation,
  clocks, reduced-motion behavior and geometry-dependent percentages together.

Selector/condition expansion needs a stable predicate AST and a separate
condition AST with evaluation context, not another set of lossy flag aliases.
Predicates need tag/class/attribute namespace and operators, combinators including
siblings, functional boolean/relational tests, structural position, state and
pseudo-element identity. Keep matching and specificity independent: `:where`
changes specificity without changing matches, and functional alternatives take
maximum argument specificity. Conditions need boolean structure and a versioned
runtime environment for media, primary/any input, accessibility preferences and
container identity/size. Container queries require the container selection and
layout invalidation contract; `@supports` requires property-and-value capability
semantics, not dispatch presence. Represent an unknown predicate/condition as an
explicit unsupported diagnostic and an unpassed gate. Ship all readers before
writers advertise new AST or environment capabilities under the frontend-first
release policy.

The bounded supports program in [218](218-native-supports-conditions.md) now
implements boolean property/value guards for style rules. The refreshed actual
108-rule specimen inventory at `css-supports/parent/consumption.json` retains
437 nested / 449 optimized declaration instances, including 217 guarded instances
per mode (notably Tailwind's fallback variable declarations). Every retained
instance has source token candidates. Each record preserves its supports program
and marks target capability evaluation as required. Counts include inactive
conditions and are not counts of active or rendered declarations. The native
probe's three-true/three-false/one-unknown guard results are separate execution
evidence. Remaining predicate/container/media extensions and property/value/paint
gates above are not discharged by this condition interface.

## Finite suggestion refresh after selector/media support (2026-11-17)

The source-bound full census refresh in [213](213-tailwind-v4-native-coverage.md)
uses producer `5363f7d42f6781e0dcde8dd87823b3e7768ecc1917ee63b9d2188b90064e6bbe`
and run subject `b221ba0bed737c47f95ac3f7e7c709e1e7cc6cde85d53b71015837f9c92e4500`.
All 376 shard/mode compilations retain 46,572 class references, with zero missing
or un-emitted suggestions. Strict exit1 remains required: 64 baseline diagnostics
per mode and the additional forced-colors condition diagnostic are explicit gates.
The census verifies references only; the per-target property/value consumption
registry and actual rendering receipts proposed above remain necessary. Existing
consumption specimens and their historical evidence have not been rewritten.
