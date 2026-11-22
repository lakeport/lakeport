# Computed custom-property dependencies

Status: 2026-11-17. Bounded shared-C variable-resolution correction, following
[240](240-native-absolute-length-units.md). Public headers, checked cascade and
sampler signatures, and LPCS encoding are unchanged.

The previous pass substituted each winning custom property against a merged map
of raw declarations. A reference to another property could therefore see its raw
`inherit` or `initial` token, or abort before using a fallback for that property's
invalid computed value. The same compiled fixture has nine failing expectations
on the240 source.

The resolver now computes referenced custom properties on demand and memoizes
their computed tokens within the element's evaluation. Explicit inherit/unset
uses the parent's computed value. An invalid own value does not revive the
parent's value. Dependents can use their own fallback for a guaranteed-invalid
reference. Inherited computed tokens remain fixed when the child changes a
property on which they originally depended. Existing cascade winners, layers,
token boundaries, custom-property case sensitivity and registered initial seeding
are retained.

Active substitution contexts identify actual cycle participants. A context known
to be cyclic stops before evaluating a fallback that could incorrectly mark its
caller as cyclic. A dependent outside the cycle can still use a fallback.
Quoted/comment text does not create references. No resolver state is global or
thread-local: a private hook belongs to the per-call evaluation context and is
restored before leaving custom-property computation, including on failure.

## Standards and browser correction

The initial task candidate followed the2022 published CSS Variables1 dependency
graph, which includes references in unused fallbacks. Before publication, actual
Chromium checks disagreed on two cases. The
[October2026 editor's draft](https://drafts.csswg.org/css-variables-1/#cycles)
uses substitution contexts and evaluates a fallback only when needed. The
[CSSWG resolution](https://github.com/w3c/csswg-drafts/issues/11500) and current
browser behavior supersede that old graph rule for this implementation.

The task retains the first candidate, original expectations and browser results;
no historical receipt was rewritten. After changing to lazy resolution, a
deterministic256-subject browser comparison found one further subject with two
mismatches: a self-cyclic property evaluated a fallback that referenced its
caller. The final candidate stops the cyclic context and matches all256 subjects.

## Source and evidence

Frozen source:
`/home/ubuntu/.cache/lakeport/tasks/css-custom-property-graph/candidate-v3/source`.
Receipt: `candidate-v3/seal-receipt.json`, SHA-256
`6a54f939c4486c69c959ad76455ed94239b78cccddd82a555fbd61015aab3f64`.

| File | SHA-256 |
|---|---|
| `lpcss_native.c` | `03e6bf786feba51f460b477421833b343ffc344f831b14aa5d33c7d298754b0b` |
| unchanged public header | `7b4a90281383d98905da1a5c8f49b6452345292794cbbbf36e888d84bf7d20cc` |

Only C advanced live, by checked atomic replacement at14:11:34 UTC. No shared
CLI, Core, layout, frame, host or app source changed in this module.

- Actual isolated CLI fixture:21 rules, zero compiler warnings. All55 focused
  assertions pass under ASan/UBSan, leaks and stack-use-after-return checks.
  Fixture: `tests/fixtures/css-variable-winners/dependency-graph.css`.
- Actual Chrome156/DPR2 oracle:256 deterministic generated subjects,1794 native
  comparisons pass for computed custom-property tokens and widths. AUTO is
  compared with the browser's used width in a known200px containing block;
  native AUTO is not relabeled a computed200px value. This is metadata evidence,
  not whole-image or glyph parity. Both owned browser tabs were closed.
- New graph allocation audit:836 fault positions across18 families;895 checks
  pass, including reentrant diagnostic isolation, exact destination/parent graph
  retention, no leaks, depth boundaries and aggregate work refusal.
  `linux/tests/run_css_custom_property_graph_test.sh` durably builds and runs
  both the focused test and this allocation audit against a copied source closure.
- Limits are explicit resource gates:25 active custom-property contexts,
  65536 dependency lookups per element's custom-property evaluation, and the
  existing1MiB raw/expanded-value bounds. Allocation and bound failure preserve
  the checked destination. A semantic cycle is not reported as resource failure.
- All19 ordinary and seven existing resource suites pass. Resource assertions
  number1148 compute,233 sampling,8 provenance,14/9 budgets,1634 CSS-wide and2875
  transitions. Font tests pass377 primary,577 supplemental and1703 allocation
  assertions. Counts decreased because the old raw merged map and repeated
  expansion allocations were removed; test sources and assertions were retained,
  and fault sweeps derive the reachable positions.
- Further source-bound suites pass131 easing,297 absolute lengths and272 font
  matrix assertions. Fresh native runs pass492 real-Tailwind font metadata
  comparisons against the previously pinned browser captures; this does not claim
  a new execution of those font browser states.
- Strict GCC/Clang and NDK28.2.13676358/API24 arm64/x86-64 object builds pass.
  Production owning-frame lifetime, all-eight-property transitions, FLIP,
  refusal and paint-fact suites pass plain and sanitized:
  `frame-boundary/run-20261117T140523-265889/`.

Registered-property syntax validation and computed-value canonicalization remain
incomplete; retained registration metadata is not a typing conformance claim.
Animation taint, escaped identifiers, dynamic variable-name/substitution functions
and broader CSS processing remain gates. NDK objects are not a device execution
receipt. Windows rendering failures, Android physical UI unknown and deferred
Apple adoption remain open. Complete Tailwind and cross-platform CSS parity is
not established by this checkpoint.
