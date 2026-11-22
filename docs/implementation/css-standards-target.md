# Cross-platform CSS standards target

Authority: Russell's request to broaden the CSS target, 2026-11-17.
Status: implementation objective; this document is not a support receipt.

Deliver a practical standards-based CSS engine for Lakeport on web, Linux,
Windows, Android, iOS and macOS. Real Tailwind CSS v4 is the minimum regression
suite. Coverage must extend to authored CSS independently of Tailwind's emitted
patterns. Preserve the architecture, roadmap, counsel and contracts in
[134](134-cross-platform-css-cascade-and-native-styling-design.md),
[136](136-lpcss-v1-and-styled-wire-contract.md) and the pre-release interface
authority in [214](214-pre-release-unfreeze-plan.md).

## Scope

- Syntax and stylesheet composition: tokenization, escapes, error recovery,
  nesting, layers, conditional rules, imports and source diagnostics.
- Selectors and cascade: logical and relational selectors, structural selectors,
  attributes, interaction states, generated content, specificity, inheritance,
  custom properties, registrations and cascade-wide keywords.
- Values: CSS math, units, percentages, logical directions, modern colour spaces,
  interpolation, gradients and values resolved through variable chains.
- Layout and text: block, flex and grid behavior; intrinsic sizing, positioning,
  overflow, scrolling, writing modes, logical properties and text measurement,
  wrapping, clipping and decoration.
- Painting: borders, backgrounds, shadows, rings, filters, masks, clipping,
  transforms, stacking and compositing.
- Adaptation and motion: media and container queries, user preferences,
  transitions, keyframes and animations, including invalidation after state,
  environment or tree changes.
- Native integration: real semantic metadata, native controls, input,
  accessibility, resource lifetime and safe stylesheet admission.

Prioritize interoperable features used in ordinary application interfaces, then
expand from a recorded specification and test inventory. Feature families above
are work scope, not assertions that every member is implemented. Browser-only
document services and features without a meaningful native counterpart require
an explicit disposition rather than an invented native approximation.

## Acceptance and evidence

Each inventoried feature needs separate status for parsing, binary preservation,
cascade matching, computed values, layout or paint consumption, interaction and
each target. Retaining a declaration does not establish rendering support.
Report supported, unsupported, failed or unknown with a reproducible subject and
reason; no silent native drops. Invalid CSS must follow documented error recovery
and remain distinguishable from valid CSS that a native target cannot implement.

Use independent standards-derived cases and browser references alongside real
Tailwind output in both optimized and nested forms. Pin compiler, fixtures,
binary artifacts, native source closures and expected results. Exercise both
positive and negative contexts, malformed inputs, resource bounds and state
changes. Set numeric and visual tolerances before inspecting native results.

Completion requires actual end-to-end applications and appropriate existing
suites, including web/Linux headless rendering and the strongest available
Windows, Android and Apple verification. A pure model, parser round trip,
translation-unit build or computed-value test establishes only its own layer.
Unrun platform and whole-application gates stay unknown. Expand the inventory
as new gaps are found; a finite utility census alone cannot close this target.

The separate project-owned Tailwind build step remains outside this work;
`stepLoadGlobals` and `/home/ubuntu/lakeport-www` remain owned by their existing
threads. Do not commit without Russell's request.
