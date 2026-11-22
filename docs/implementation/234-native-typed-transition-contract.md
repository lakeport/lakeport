# Shared computed transition data and frame ownership

Implemented-source checkpoint: [235](235-native-typed-transition-verification.md)
records the sealed implementation and separate consumption gates. The original
contract publication below remains the design history.

Status: 2026-11-17. Concrete implementation contract, published before adding the
transition fields to the shared CSS header. This is not an implemented transition
or platform-adoption receipt. The coordinator owns214/230 and cross-frame clocks,
interpolation, restart/reversal state and paint projection. CSS owns declaration
parsing, cascade resolution, typed values, allocation diagnostics and value
lifetimes. No host re-queries declarations or installs a private CSS parser.

## Feature preservation

The historical Windows source under
`/home/ubuntu/.cache/lakeport/tasks/css-structural/windows-final2/source/packages/lakeport-desktop/windows/render_d2d.cpp`
contains actual opacity, background-colour, transform, foreground-colour and
four-border-colour transitions. Its masks, parser and visual interpolation are
source evidence of existing behavior, not permission to restore the duplicate
engine. Tests and behavior in all five categories remain adoption gates.

The typed mask uses eight atomic bits: opacity 1, transform 2, background-colour 4,
foreground-colour 8, and top/right/bottom/left border colours 16/32/64/128. Aggregate
border colours are 240; the currently represented native mask is 255. Separate side
bits allow different border-side timings and correct last-match selection.
`all` and `none` have distinct kinds. Other property names remain explicit
unsupported entries with diagnostics; they are not silently filtered out.

## Exact C blueprint

`/home/ubuntu/.cache/lakeport/tasks/css-transitions/transition_contract.h` contains
the exact types and signatures. It passes standalone C11 and C++17 syntax checks
against the frozen CSS-wide header. Production implementation follows this
contract; changes require another published snapshot, not a mixed header/object
ABI.

`LpComputedStyle` gains `LpCssTransitions transitions`. It owns separate dynamic
computed lists of property descriptors, durations, delays and `LpTimingFn` values.
A property descriptor contains kind, mask and an owned property-name token.
Zero count denotes the initial singleton for a resolved longhand: all, 0ms, 0ms, ease.
This keeps an ordinary style allocation-free for unused transition data. Authored
nonempty lists retain their entire lengths; no eight-item or fixed-name buffer
is retained.

Separate computed lists are necessary. For example, a parent with one property
and two durations still has two computed durations. A child inheriting those
durations while declaring two properties must receive both values. A flattened
parent-only effective list would lose the second duration.

The allocation-free read seam is:

```c
uint32_t lpcss_transition_unresolved_components(const LpComputedStyle *);
size_t lpcss_transition_item_count(const LpComputedStyle *);
bool lpcss_transition_item_at(const LpComputedStyle *, size_t,
                            LpCssTransitionItem *out);
bool lpcss_transition_for_property(const LpComputedStyle *,
                                  uint32_t single_property_bit,
                                  LpCssTransitionItem *out);
```

`LpCssTransitionItem` contains kind, mask, borrowed property name, duration/delay
in milliseconds, timing function and property-list index. Shorter timing lists
cycle when producing the view. Property selection returns the last matching
entry, including `all`; a later zero-duration match remains a match. `none` has
zero mask. Failed lookup preserves the destination. No accessor performs parsing,
allocation, timing advancement or interpolation.

The revised blueprint adds `unresolved_components` with property/duration/delay/
timing/behavior bits. A valid native-unimplemented timing function such as
`linear(...)` must not become active `ease`. Such a component emits a diagnostic,
sets its gate and withholds active typed lookup. Item and selection accessors
return false without changing output while any component is unresolved. A
property-list gate makes item count unknown/zero; other gates preserve its count.
Unknown individual property entries retain names and zero masks, allowing known
sibling entries to remain usable. Reset clears only that component's gate;
inheritance copies it. Zero count under a set gate is unavailable, not an initial
value. Raw declarations and diagnostics preserve the unsupported source.
The prior blueprint is retained as `transition_contract-v1.h`.

## Cascade, failure and lifetime rules

The shared lowering path expands transition shorthand into its component
longhands before ordinary winner resolution. Layers, importance, variables,
shorthand/longhand order and original diagnostic references use the same cascade
as other CSS. Explicit defaulting copies or resets each computed list separately.
Known-invalid literals must not erase a lower valid declaration; invalid variable
results must retain the winning declaration's unset behavior. Negative delays
are valid; negative durations are invalid.

All list/name storage and cloning use the call-local checked resource context.
Overflow or allocation failure rejects the complete candidate and preserves prior
output and borrowed parent data. Free and clone operations cover every owned
list and property name. No allocator context escapes into styles or views.
Unsupported properties/timing forms/behaviors remain diagnosed and inventoried;
recognizing the transition property is not a support badge for every CSS value.

Returned views borrow from a retained style/frame. A parent storing a property
name beyond that lifetime must copy it or retain its owner; temporal state can
instead copy the mask/timing POD values. Clocks, prior values, cancellation,
negative-delay progression, reversal and atomic frame publication remain the
coordinator's responsibility. This CSS module never mutates a published frame.

The [Transitions specification](https://www.w3.org/TR/css-transitions-1/) informs
the computed-list, shorthand and selection tests. Acceptance requires actual
compiled fixtures, malformed/IACVT/defaulting cases, lists beyond eight items,
exact names, allocator sweeps and current-source consumer recompilation. Parsed
metadata alone does not establish running transitions or preserve Windows paint
behavior. Those parent and platform gates stay explicit until executed.
